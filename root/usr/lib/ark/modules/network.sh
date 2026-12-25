#!/bin/sh
# /usr/lib/ark/modules/network.sh - ARK Router Unified Networking Module
# Strict POSIX BusyBox ash compliant module for WAN, LAN, Multi-WAN (mwan3),
# AutoWAN, PPPoE profiles, MTU 1508 Baby Jumbo, TCP Turbo and IPv6 dual-stack.

[ -z "${_ARK_NETWORK_SH_LOADED:-}" ] || return 0
_ARK_NETWORK_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/sqm.sh" ] && . "${ARK_LIB_DIR}/modules/sqm.sh"
[ -f "${ARK_LIB_DIR}/modules/starlink.sh" ] && . "${ARK_LIB_DIR}/modules/starlink.sh"
[ -f "${ARK_LIB_DIR}/modules/port_topology.sh" ] && . "${ARK_LIB_DIR}/modules/port_topology.sh"

[ -f "${ARK_LIB_DIR}/modules/network_ipv6_mwan.sh" ] && . "${ARK_LIB_DIR}/modules/network_ipv6_mwan.sh"
[ -f "${ARK_LIB_DIR}/pppoe-turbo.sh" ] && . "${ARK_LIB_DIR}/pppoe-turbo.sh"

_ark_check_lan_lockout() {
	local iface="$1" old_phys="$2" new_phys="$3" wan1_was_disabled="$4"
	local wifi_active=0 rem_lan=0 br_ports p v1_sec v1_ports p_num new_p old_p
	ark_net_has_active_wifi_ssid && wifi_active=1
	[ "$wifi_active" = "1" ] && return 0

	if is_swconfig; then
		v1_sec="$(find_switch_vlan 1 2>/dev/null || true)"
		[ -n "$v1_sec" ] || return 0
		v1_ports="$(uci -q get "network.$v1_sec.ports" 2>/dev/null || true)"
		[ -n "$v1_ports" ] || return 0
		new_p="$(swconfig_port_num "$new_phys" 2>/dev/null || true)"
		old_p="$(swconfig_port_num "$old_phys" 2>/dev/null || true)"
		for p in $v1_ports; do
			case "$p" in
				*t) continue ;;
			esac
			[ -n "$new_p" ] && [ "$p" = "$new_p" ] && continue
			rem_lan=$((rem_lan + 1))
		done
		if [ "$iface" = "wan" ] && [ "$wan1_was_disabled" != "1" ] && [ -n "$old_p" ] && [ "$old_p" != "$new_p" ]; then
			rem_lan=$((rem_lan + 1))
		fi
		[ "$rem_lan" -ge 1 ] && return 0
		return 1
	fi

	br_ports="$(uci -q get "network.$(lan_bridge_section).ports" 2>/dev/null || uci -q get network.lan.ifname 2>/dev/null || true)"
	[ -n "$br_ports" ] || return 0
	for p in $br_ports; do
		[ "$p" = "$new_phys" ] && continue
		rem_lan=$((rem_lan + 1))
	done
	if [ "$iface" = "wan" ] && [ "$wan1_was_disabled" != "1" ] && [ -n "$old_phys" ] && [ "$old_phys" != "$new_phys" ]; then
		rem_lan=$((rem_lan + 1))
	fi
	[ "$rem_lan" -ge 1 ] && return 0
	return 1
}

_ark_pppoe_profiles_json() {
	local first=1 sec pname puser ppass pmac pmodem_ip pvlan pvlan_mode pvlan_saved pdl pul
	printf '{"profiles":['
	for sec in $(uci -q show equipe_dashboard 2>/dev/null | grep '=pppoe_profile$' | cut -d. -f2 | cut -d= -f1); do
		pname="$(uci -q get "equipe_dashboard.$sec.name" || printf '%s' "$sec")"
		puser="$(uci -q get "equipe_dashboard.$sec.username" || printf '')"
		ppass="$(uci -q get "equipe_dashboard.$sec.password" || printf '')"
		pmac="$(uci -q get "equipe_dashboard.$sec.macaddr" || printf '')"
		pmodem_ip="$(uci -q get "equipe_dashboard.$sec.modem_ip" || printf '')"
		pvlan="$(uci -q get "equipe_dashboard.$sec.vlan" || printf '')"
		pvlan_mode="$(uci -q get "equipe_dashboard.$sec.vlan_mode" || printf '')"
		pdl="$(uci -q get "equipe_dashboard.$sec.plan_dl" || printf '')"
		pul="$(uci -q get "equipe_dashboard.$sec.plan_ul" || printf '')"
		pvlan_saved="false"
		if [ -n "$pvlan" ] || [ "$pvlan_mode" = "none" ] || [ "$pvlan_mode" = "custom" ]; then
			pvlan_saved="true"
		fi
		[ "$first" = 1 ] && first=0 || printf ','
		printf '{"id":"%s","name":"%s","username":"%s","password":"%s","macaddr":"%s","modem_ip":"%s","vlan":"%s","vlan_saved":%s,"plan_dl":"%s","plan_ul":"%s"}' \
			"$(json_escape "$sec")" "$(json_escape "$pname")" "$(json_escape "$puser")" "$(json_escape "$ppass")" "$(json_escape "$pmac")" "$(json_escape "$pmodem_ip")" "$(json_escape "$pvlan")" "$pvlan_saved" "$(json_escape "$pdl")" "$(json_escape "$pul")"
	done
	printf ']}\n'
}

_ark_sqm_set_ptm_opt() {
	local sqm_sec="$1" want_ptm="$2" key cur out tok has=0
	for key in eqdisc_opts iqdisc_opts; do
		cur="$(uci -q get "sqm.${sqm_sec}.${key}" 2>/dev/null || true)"
		out=""
		has=0
		for tok in $cur; do
			if [ "$tok" = "ptm" ]; then
				[ "$want_ptm" = "1" ] && { has=1; out="${out:+$out }ptm"; }
				continue
			fi
			out="${out:+$out }$tok"
		done
		if [ "$want_ptm" = "1" ] && [ "$has" = "0" ]; then
			out="${out:+$out }ptm"
		fi
		if [ -n "$out" ]; then
			uci -q set "sqm.${sqm_sec}.${key}=$out"
		fi
	done
}

_ark_apply_sqm_framing_to_section() {
	local s="$1" ll="$2" ov="$3" mpu="$4" kw="${5:-none}"
	case "$ll" in
		none)
			uci -q set "sqm.$s.linklayer=none"
			uci -q delete "sqm.$s.linklayer_advanced"
			uci -q delete "sqm.$s.overhead"
			uci -q delete "sqm.$s.tcMPU"
			uci -q delete "sqm.$s.mpu"
			_ark_sqm_set_ptm_opt "$s" 0
			;;
		atm)
			uci -q set "sqm.$s.linklayer=atm"
			uci -q set "sqm.$s.overhead=${ov:-44}"
			uci -q delete "sqm.$s.tcMPU"
			uci -q delete "sqm.$s.mpu"
			_ark_sqm_set_ptm_opt "$s" 0
			;;
		*)
			uci -q set "sqm.$s.linklayer=ethernet"
			uci -q set "sqm.$s.linklayer_advanced=1"
			uci -q set "sqm.$s.overhead=${ov:-18}"
			uci -q set "sqm.$s.tcMTU=2047"
			uci -q set "sqm.$s.tcTSIZE=512"
			uci -q set "sqm.$s.tcMPU=${mpu:-64}"
			uci -q set "sqm.$s.mpu=${mpu:-64}"
			uci -q set "sqm.$s.linklayer_adaptation_mechanism=default"
			if [ "$kw" = "ptm" ]; then
				_ark_sqm_set_ptm_opt "$s" 1
			else
				_ark_sqm_set_ptm_opt "$s" 0
			fi
			;;
	esac
}

ark_encode_dhcp_clientid() {
	local raw="$1" cleaned hval
	[ -n "$raw" ] || { printf '\n'; return 0; }
	cleaned="$(printf '%s' "$raw" | tr -cd '\040-\176')"
	if [ "$cleaned" != "$raw" ] || [ "${#raw}" -gt 128 ]; then
		echo 'Client ID (Option 61) invalido' >&2
		return 2
	fi
	case "$raw" in
		hex:*|HEX:*)
			hval="$(printf '%s' "${raw#*:}" | tr -d ':' | tr 'A-F' 'a-f')"
			if [ "${#hval}" -lt 2 ] || [ "${#hval}" -gt 256 ] || [ $(( ${#hval} % 2 )) -ne 0 ] || ! printf '%s' "$hval" | grep -Eq '^[0-9a-f]+$'; then
				echo 'Client ID (Option 61) invalido' >&2
				return 2
			fi
			printf '%s\n' "$hval"
			return 0
			;;
		0x*|0X*)
			hval="$(printf '%s' "${raw#??}" | tr -d ':' | tr 'A-F' 'a-f')"
			if [ "${#hval}" -lt 2 ] || [ "${#hval}" -gt 256 ] || [ $(( ${#hval} % 2 )) -ne 0 ] || ! printf '%s' "$hval" | grep -Eq '^[0-9a-f]+$'; then
				echo 'Client ID (Option 61) invalido' >&2
				return 2
			fi
			printf '%s\n' "$hval"
			return 0
			;;
	esac
	if printf '%s' "$raw" | grep -Eq '^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2})+$'; then
		printf '%s\n' "$(printf '%s' "$raw" | tr -d ':' | tr 'A-F' 'a-f')"
		return 0
	fi
	if [ "${#raw}" -ge 12 ] && [ $(( ${#raw} % 2 )) -eq 0 ] && printf '%s' "$raw" | grep -Eq '^[0-9A-Fa-f]+$'; then
		printf '%s\n' "$(printf '%s' "$raw" | tr 'A-F' 'a-f')"
		return 0
	fi
	if command -v hexdump >/dev/null 2>&1; then
		hval="$(printf '%s' "$raw" | hexdump -ve '1/1 "%02x"' 2>/dev/null || true)"
	elif command -v od >/dev/null 2>&1; then
		hval="$(printf '%s' "$raw" | od -An -tx1 2>/dev/null | tr -d ' \t\r\n' | tr 'A-F' 'a-f')"
	else
		hval="$(printf '%s' "$raw" | awk 'BEGIN{for(i=32;i<=126;i++) ord[sprintf("%c",i)]=i} {for(i=1;i<=length($0);i++) printf "%02x", ord[substr($0,i,1)]}' 2>/dev/null || true)"
	fi
	[ -n "$hval" ] || { echo 'Client ID (Option 61) invalido' >&2; return 2; }
	printf '%s\n' "$hval"
	return 0
}

apply_wan_proto() {
	local iface proto username password ipaddr netmask gateway dns macaddr server
	local host_uniq ac service host_uniq_set ac_set service_set peeraddr tunlink wan_media wan_media_set clientid clientid_set
	local cur_dev_mtu wan_phys_dev wan_base_phys ipv6_mode_cfg cur_ka cur_pppd_opts clean_pppd_opts opt_tok has_holdoff cur_v6 cur_mtu norm_media tl_dev
	iface="$1"; proto="$2"; username="$3"; password="$4"; ipaddr="$5"; netmask="$6"; gateway="$7"; dns="$8"; macaddr="$9"
	host_uniq="${10:-}"; ac="${11:-}"; service="${12:-}"
	host_uniq_set="${13:-0}"; ac_set="${14:-0}"; service_set="${15:-0}"
	peeraddr="${16:-}"; tunlink="${17:-}"; wan_media="${18:-}"; wan_media_set="${19:-0}"
	clientid="${20:-}"; clientid_set="${21:-0}"

	# Validacao completa de todos os inputs ANTES de qualquer mutacao UCI (L3-P0-201)
	case "$proto" in
		dhcp) ;;
		pppoe)
			[ -n "$username" ] || { echo 'Usuario PPPoE obrigatorio' >&2; return 2; }
			;;
		static)
			valid_ipv4 "$ipaddr" && valid_ipv4 "$netmask" || { echo 'IPv4 estatico invalido' >&2; return 2; }
			[ -z "$gateway" ] || valid_ipv4 "$gateway" || { echo 'Gateway invalido' >&2; return 2; }
			;;
		dslite)
			if [ -n "$peeraddr" ]; then
				valid_ipv6 "$peeraddr" || printf '%s' "$peeraddr" | grep -Eq '^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$' || { echo 'Servidor AFTR DS-Lite invalido' >&2; return 2; }
			fi
			if [ -n "$tunlink" ]; then
				printf '%s' "$tunlink" | grep -Eq '^[a-zA-Z0-9_]{1,32}$' || { echo 'Interface IPv6 (tunlink) invalida' >&2; return 2; }
			fi
			;;
		map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa) ;;
		*)
			echo 'Protocolo WAN invalido' >&2
			return 2
			;;
	esac
	if [ -n "$dns" ]; then
		for server in $dns; do
			valid_ip "$server" || { echo "DNS WAN invalido: $server" >&2; return 2; }
		done
	fi
	if [ -n "$macaddr" ]; then
		valid_mac_anycase "$macaddr" || { echo "MAC WAN invalido: $macaddr" >&2; return 2; }
	fi

	uci -q set "network.$iface=interface"
	uci -q set "network.$iface.proto=$proto"
	if [ "$wan_media_set" = "1" ]; then
		norm_media="$(ark_wan_media_normalize "$wan_media")"
		uci -q set "network.$iface.ark_wan_media=$norm_media"
	fi
	uci -q delete "network.$iface.macaddr"
	case "$proto" in
		dhcp|pppoe|static|dslite)
			uci -q delete "network.$iface.username"
			uci -q delete "network.$iface.ipaddr"
			uci -q delete "network.$iface.netmask"
			uci -q delete "network.$iface.gateway"
			;;
	esac
	cur_dev_mtu="$(uci -q get "network.$iface.device_mtu")"
	wan_phys_dev="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname" || uci -q get "network.$iface.ark_phys_port" || echo "$iface")"
	case "$wan_phys_dev" in
		@*) wan_phys_dev="$(uci -q get "network.${wan_phys_dev#@}.device" || echo "$wan_phys_dev")" ;;
	esac
	wan_base_phys="$(ark_wan_base_phys_dev "$wan_phys_dev")"
	ipv6_mode_cfg="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)"
	if [ "$proto" = pppoe ]; then
		uci -q delete "network.$iface.peeraddr" 2>/dev/null || true
		uci -q delete "network.$iface.tunlink" 2>/dev/null || true
		[ -n "$password" ] || password="$(uci -q get "network.$iface.password" || true)"
		uci -q set "network.$iface.username=$username"
		uci -q delete "network.$iface.password"
		[ -n "$password" ] && uci -q set "network.$iface.password=$password"

		# Estabilidade de Fibra Optica (Keepalive 4x5s=20s + keepalive_adaptive nativo + holdoff 5)
		cur_ka="$(uci -q get "network.$iface.keepalive" || true)"
		if [ -z "$cur_ka" ] || [ "$cur_ka" = "5 10" ]; then
			uci -q set "network.$iface.keepalive=4 5"
		fi
		uci -q set "network.$iface.keepalive_adaptive=1"
		cur_pppd_opts="$(uci -q get "network.$iface.pppd_options" || true)"
		clean_pppd_opts=""
		has_holdoff=0
		for opt_tok in $cur_pppd_opts; do
			[ "$opt_tok" = "lcp-echo-adaptive" ] && continue
			[ "$opt_tok" = "holdoff" ] && has_holdoff=1
			clean_pppd_opts="${clean_pppd_opts:+${clean_pppd_opts} }${opt_tok}"
		done
		if [ "$has_holdoff" = "0" ]; then
			clean_pppd_opts="${clean_pppd_opts:+${clean_pppd_opts} }holdoff 5"
		fi
		uci -q set "network.$iface.pppd_options=$clean_pppd_opts"

		cur_v6="$(uci -q get "network.$iface.ipv6" 2>/dev/null || true)"
		if [ "$ipv6_mode_cfg" = "ipv4_only" ]; then
			uci -q set "network.$iface.ipv6=0"
		elif [ -z "$cur_v6" ]; then
			if [ "$iface" = "wan" ]; then
				# Se network.wan6 estatico ja existe, usar ipv6=1 para evitar duplo odhcp6c (wan6 + wan_6)
				if [ "$(uci -q get network.wan6 2>/dev/null || true)" = "interface" ]; then
					uci -q set "network.$iface.ipv6=1"
				else
					uci -q set "network.$iface.ipv6=auto"
				fi
			else
				uci -q set "network.$iface.ipv6=0"
			fi
		fi

		if [ "$host_uniq_set" = "1" ]; then
			if [ -n "$host_uniq" ]; then
				uci -q set "network.$iface.host_uniq=$host_uniq"
			else
				uci -q delete "network.$iface.host_uniq"
			fi
		fi
		if [ "$ac_set" = "1" ]; then
			if [ -n "$ac" ]; then
				uci -q set "network.$iface.ac=$ac"
			else
				uci -q delete "network.$iface.ac"
			fi
		fi
		if [ "$service_set" = "1" ]; then
			if [ -n "$service" ]; then
				uci -q set "network.$iface.service=$service"
			else
				uci -q delete "network.$iface.service"
			fi
		fi

		cur_mtu="$(uci -q get "network.$iface.mtu")"
		if [ "$cur_dev_mtu" = "1508" ]; then
			if [ -n "$wan_phys_dev" ] && ! ark_ensure_phys_device_mtu "$wan_phys_dev" 1508; then
				uci -q delete "network.$iface.device_mtu"
				if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
					uci -q delete "network.$iface.mtu"
				else
					uci -q set "network.$iface.mtu=1492"
				fi
			else
				[ -z "$cur_mtu" ] && uci -q set "network.$iface.mtu=1500"
			fi
		elif [ -z "$cur_mtu" ] || [ "$cur_mtu" = "1500" ]; then
			if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
				uci -q delete "network.$iface.mtu"
			else
				uci -q set "network.$iface.mtu=1492"
			fi
			[ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mtu "$wan_phys_dev" 1500 >/dev/null 2>&1 || true
		else
			# Garante que a porta fisica pai do PPPoE tenha MTU >= 1500 (evita herdar 1492 de DHCP anterior)
			[ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mtu "$wan_phys_dev" 1500 >/dev/null 2>&1 || true
		fi
	elif [ "$proto" = static ]; then
		uci -q delete "network.$iface.peeraddr" 2>/dev/null || true
		uci -q delete "network.$iface.tunlink" 2>/dev/null || true
		uci -q delete "network.$iface.password"
		uci -q delete "network.$iface.keepalive"
		uci -q delete "network.$iface.keepalive_adaptive"
		uci -q delete "network.$iface.pppd_options"
		uci -q delete "network.$iface.host_uniq"
		uci -q delete "network.$iface.ac"
		uci -q delete "network.$iface.service"
		uci -q set "network.$iface.ipaddr=$ipaddr"
		uci -q set "network.$iface.netmask=$netmask"
		[ -z "$gateway" ] || uci -q set "network.$iface.gateway=$gateway"
		[ "$(uci -q get "network.$iface.mtu")" = "1492" ] && uci -q delete "network.$iface.mtu"
		uci -q delete "network.$iface.device_mtu"
		rm -f "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
		[ "$cur_dev_mtu" = "1508" ] && [ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mtu "$wan_phys_dev" 1500
		if [ -z "${ARK_ROOT:-}" ] && [ "$ipv6_mode_cfg" != "ipv4_only" ]; then
			[ -n "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_phys_dev}.disable_ipv6=0" 2>/dev/null || true
			[ -n "$wan_base_phys" ] && [ "$wan_base_phys" != "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_base_phys}.disable_ipv6=0" 2>/dev/null || true
		fi
	elif [ "$proto" = dhcp ]; then
		uci -q delete "network.$iface.peeraddr" 2>/dev/null || true
		uci -q delete "network.$iface.tunlink" 2>/dev/null || true
		uci -q delete "network.$iface.password"
		uci -q delete "network.$iface.keepalive"
		uci -q delete "network.$iface.keepalive_adaptive"
		uci -q delete "network.$iface.pppd_options"
		uci -q delete "network.$iface.host_uniq"
		uci -q delete "network.$iface.ac"
		uci -q delete "network.$iface.service"
		if [ "$clientid_set" = "1" ]; then
			if [ -n "$clientid" ]; then
				uci -q set "network.$iface.clientid=$clientid"
			else
				uci -q delete "network.$iface.clientid" 2>/dev/null || true
			fi
		fi
		[ "$(uci -q get "network.$iface.mtu")" = "1492" ] && uci -q delete "network.$iface.mtu"
		uci -q delete "network.$iface.device_mtu"
		rm -f "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
		[ "$cur_dev_mtu" = "1508" ] && [ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mtu "$wan_phys_dev" 1500
		if [ -z "${ARK_ROOT:-}" ] && [ "$ipv6_mode_cfg" != "ipv4_only" ]; then
			[ -n "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_phys_dev}.disable_ipv6=0" 2>/dev/null || true
			[ -n "$wan_base_phys" ] && [ "$wan_base_phys" != "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_base_phys}.disable_ipv6=0" 2>/dev/null || true
		fi
	elif [ "$proto" = dslite ]; then
		uci -q delete "network.$iface.password"
		uci -q delete "network.$iface.keepalive"
		uci -q delete "network.$iface.keepalive_adaptive"
		uci -q delete "network.$iface.pppd_options"
		uci -q delete "network.$iface.host_uniq"
		uci -q delete "network.$iface.ac"
		uci -q delete "network.$iface.service"
		uci -q delete "network.$iface.device_mtu"
		uci -q delete "network.$iface.ipv6" 2>/dev/null || true
		uci -q delete "network.$iface.delegate" 2>/dev/null || true
		[ -n "$tunlink" ] || { [ "$iface" = "wan" ] && tunlink="wan6" || tunlink="${iface}_6"; }
		uci -q set "network.$iface.tunlink=$tunlink"
		if [ -n "$peeraddr" ]; then
			uci -q set "network.$iface.peeraddr=$peeraddr"
		else
			uci -q delete "network.$iface.peeraddr" 2>/dev/null || true
		fi
		cur_mtu="$(uci -q get "network.$iface.mtu" 2>/dev/null || true)"
		if [ -z "$cur_mtu" ] || [ "$cur_mtu" = "1492" ] || [ "$cur_mtu" = "1500" ]; then
			uci -q set "network.$iface.mtu=1460"
		fi
		# Garante que a portadora IPv6 (ex: wan6) use o device fisico (jamais loop circular @wan)
		tl_dev="$(uci -q get "network.$tunlink.device" 2>/dev/null || uci -q get "network.$tunlink.ifname" 2>/dev/null || true)"
		if [ -z "$(uci -q get "network.$tunlink" 2>/dev/null || true)" ]; then
			uci -q set "network.$tunlink=interface"
			uci -q set "network.$tunlink.proto=dhcpv6"
			uci -q set "network.$tunlink.reqaddress=try"
			uci -q set "network.$tunlink.reqprefix=auto"
			uci -q set "network.$tunlink.norelease=1"
		fi
		if [ -n "$wan_phys_dev" ] && { [ -z "$tl_dev" ] || [ "$tl_dev" = "@$iface" ]; }; then
			if ark_is_legacy_owrt; then
				uci -q set "network.$tunlink.ifname=$wan_phys_dev"
			else
				uci -q set "network.$tunlink.device=$wan_phys_dev"
				uci -q delete "network.$tunlink.ifname" 2>/dev/null || true
			fi
		fi
		if [ -z "${ARK_ROOT:-}" ]; then
			[ -n "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_phys_dev}.disable_ipv6=0" 2>/dev/null || true
			[ -n "$wan_base_phys" ] && [ "$wan_base_phys" != "$wan_phys_dev" ] && sysctl -q -w "net.ipv6.conf.${wan_base_phys}.disable_ipv6=0" 2>/dev/null || true
		fi
	fi
	command -v ark_ensure_wan_mtu_fix >/dev/null 2>&1 && ark_ensure_wan_mtu_fix
	command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 && ark_sync_lan_ipv6_ra_mtu
	uci -q delete "network.$iface.dns"
	if [ -n "$dns" ]; then
		uci -q set "network.$iface.peerdns=0"
		for server in $dns; do uci -q add_list "network.$iface.dns=$server"; done
	else
		uci -q set "network.$iface.peerdns=1"
	fi
	if [ -n "$macaddr" ]; then
		uci -q set "network.$iface.macaddr=$macaddr"
		if ! is_swconfig && [ -n "$wan_base_phys" ] && [ "$wan_base_phys" != "$wan_phys_dev" ]; then
			ark_ensure_phys_device_mac "$wan_base_phys" "$macaddr"
		fi
		[ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mac "$wan_phys_dev" "$macaddr"
	else
		uci -q delete "network.$iface.macaddr"
		[ -n "$wan_phys_dev" ] && ark_ensure_phys_device_mac "$wan_phys_dev" ""
		if ! is_swconfig && [ -n "$wan_base_phys" ] && [ "$wan_base_phys" != "$wan_phys_dev" ]; then
			ark_ensure_phys_device_mac "$wan_base_phys" ""
		fi
	fi
}

apply_wan_modem_access() {
	local iface="$1"
	local proto="$2"
	local modem_ip="$3"
	local effective_dev="$4"
	local zone lan_ip p1 p2 p3 p4 router_modem_ip cur_mdev cur_v6_mode base_mdev
	local _old_mip _rsec _rname _rdest _rdip _match_modem _fw_dirty=0
	zone="$(firewall_wan_zone_section 2>/dev/null || true)"
	_old_mip="$(uci -q get "network.$iface.modem_ip" 2>/dev/null || true)"

	if [ "$proto" != "none" ] && [ -n "$modem_ip" ]; then
		valid_ipv4 "$modem_ip" || { echo "IP da ONU/Modem invalido: $modem_ip" >&2; return 2; }
		lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
		if [ "$(ipv4_prefix24 "$lan_ip")" = "$(ipv4_prefix24 "$modem_ip")" ]; then
			echo "O IP da ONU ($modem_ip) nao pode estar na mesma faixa da rede local LAN ($lan_ip)" >&2
			return 2
		fi
		p1="$(printf '%s' "$modem_ip" | cut -d. -f1)"
		p2="$(printf '%s' "$modem_ip" | cut -d. -f2)"
		p3="$(printf '%s' "$modem_ip" | cut -d. -f3)"
		p4="$(printf '%s' "$modem_ip" | cut -d. -f4)"
		if [ "$p4" = 254 ]; then
			router_modem_ip="${p1}.${p2}.${p3}.253"
		else
			router_modem_ip="${p1}.${p2}.${p3}.254"
		fi
		uci -q set "network.$iface.modem_ip=$modem_ip"
		uci -q set "network.${iface}_modem=interface"
		uci -q set "network.${iface}_modem.proto=static"
		if [ -z "${ARK_ROOT:-}" ] && ark_board_uses_legacy_ifname; then
			uci -q delete "network.${iface}_modem.device"
		else
			uci -q set "network.${iface}_modem.device=$effective_dev"
		fi
		uci -q set "network.${iface}_modem.ifname=$effective_dev"
		uci -q set "network.${iface}_modem.ipaddr=$router_modem_ip"
		uci -q set "network.${iface}_modem.netmask=255.255.255.0"
		uci -q set "network.${iface}_modem.defaultroute=0"
		uci -q set "network.${iface}_modem.delegate=0"
		uci -q set "network.${iface}_modem.peerdns=0"
		uci -q set "network.${iface}_modem.ipv6=0"
		# Nao aplicar sysctl disable_ipv6=1 no netdev fisico/VLAN compartilhado da WAN (L3-P0-202):
		# option ipv6 '0' + delegate '0' na interface _modem ja impedem IPv6 nesta interface sem quebrar a WAN/VLAN pai.
		if [ -n "$zone" ]; then
			firewall_zone_has_network "$zone" "${iface}_modem" || { uci -q add_list "firewall.$zone.network=${iface}_modem"; _fw_dirty=1; }
		fi
		for _rsec in $(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=redirect$/\1/p'); do
			_rname="$(uci -q get "firewall.$_rsec.name" 2>/dev/null || true)"
			_rdest="$(uci -q get "firewall.$_rsec.dest" 2>/dev/null || true)"
			_rdip="$(uci -q get "firewall.$_rsec.dest_ip" 2>/dev/null || true)"
			_match_modem=0
			if [ "$iface" = "wan" ]; then
				case "$_rsec" in modem_gui|modem_telnet|wan_modem_gui|wan_modem_telnet) _match_modem=1 ;; esac
				case "$_rname" in modem_gui|modem_telnet|wan_modem_gui|wan_modem_telnet) _match_modem=1 ;; esac
				case "$_rdest" in wan2*|wan[3-9]*) _match_modem=0 ;; esac
			else
				case "$_rsec" in "${iface}_modem_gui"|"${iface}_modem_telnet") _match_modem=1 ;; esac
				case "$_rname" in "${iface}_modem_gui"|"${iface}_modem_telnet") _match_modem=1 ;; esac
				if [ "$_match_modem" = "0" ]; then
					case "$_rsec:$_rname" in
						modem_gui:*|modem_telnet:*|*:modem_gui|*:modem_telnet)
							if [ "$_rdest" = "$iface" ] || [ "$_rdest" = "${iface}_modem" ] || { [ -n "$_old_mip" ] && [ "$_rdip" = "$_old_mip" ]; }; then
								_match_modem=1
							fi
							;;
					esac
				fi
			fi
			if [ "$_match_modem" = "1" ] && [ "$_rdip" != "$modem_ip" ]; then
				uci -q set "firewall.$_rsec.dest_ip=$modem_ip"
				_fw_dirty=1
			fi
		done
		[ "$_fw_dirty" = "1" ] && uci commit firewall 2>/dev/null || true
	else
		cur_mdev="$effective_dev"
		[ -n "$cur_mdev" ] || cur_mdev="$(uci -q get "network.${iface}_modem.device" 2>/dev/null || uci -q get "network.${iface}_modem.ifname" 2>/dev/null || true)"
		uci -q delete "network.$iface.modem_ip"
		if [ "$(uci -q get "network.${iface}_modem")" = interface ]; then
			uci -q delete "network.${iface}_modem"
			[ -n "$zone" ] && uci -q del_list "firewall.$zone.network=${iface}_modem" 2>/dev/null || true
		fi
		# Restaura disable_ipv6=0 quando modem_ip e removido/desativado (guardado por ARK_ROOT e ipv4_only)
		cur_v6_mode="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)"
		if [ -z "${ARK_ROOT:-}" ] && [ "$cur_v6_mode" != "ipv4_only" ] && [ -n "$cur_mdev" ]; then
			sysctl -q -w "net.ipv6.conf.${cur_mdev}.disable_ipv6=0" 2>/dev/null || true
			base_mdev="$(ark_wan_base_phys_dev "$cur_mdev")"
			[ -n "$base_mdev" ] && [ "$base_mdev" != "$cur_mdev" ] && sysctl -q -w "net.ipv6.conf.${base_mdev}.disable_ipv6=0" 2>/dev/null || true
		fi
	fi
}

# ark_wan_base_phys_dev() reside em /usr/lib/ark/common.sh (compartilhado com netwatch.sh)

ark_cleanup_wan_vlan_device() {
	local iface="$1" old_vlan_dev="$2" new_effective_dev="$3" prev_created="$4" prev_ark_vlan="$5" prev_phys_raw="$6"
	local s s_dev s_ifname ds managed owner can_delete found_one pass=0

	[ -n "$old_vlan_dev" ] || return 0
	[ "$old_vlan_dev" = "$new_effective_dev" ] && return 0
	is_swconfig && return 0
	case "$old_vlan_dev" in
		*.[0-9]*) ;;
		*) return 0 ;;
	esac

	for s in $(uci -q show network 2>/dev/null | grep '=interface$' | cut -d. -f2 | cut -d= -f1); do
		[ "$s" != "$iface" ] && [ "$s" != "${iface}_modem" ] || continue
		s_dev="$(uci -q get "network.$s.device" || true)"
		s_ifname="$(uci -q get "network.$s.ifname" || true)"
		if [ "$s_dev" = "$old_vlan_dev" ] || [ "$s_ifname" = "$old_vlan_dev" ]; then
			return 0
		fi
	done

	for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		[ "$(uci -q get "network.$ds.type" || true)" = "bridge" ] || continue
		if bridge_has_port "$ds" "$old_vlan_dev"; then
			return 0
		fi
	done

	while [ "$pass" -lt 8 ]; do
		pass=$((pass + 1))
		found_one=0
		for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
			[ "$(uci -q get "network.$ds.name" || true)" = "$old_vlan_dev" ] || continue
			[ "$(uci -q get "network.$ds.type" || true)" = "8021q" ] || continue
			managed="$(uci -q get "network.$ds.ark_managed" || true)"
			owner="$(uci -q get "network.$ds.ark_owner" || true)"
			can_delete=0
			if [ "$managed" = "1" ]; then
				if [ -z "$owner" ] || [ "$owner" = "$iface" ]; then
					can_delete=1
				fi
			elif [ "$prev_created" != "0" ]; then
				if [ -n "$prev_ark_vlan" ] || [ "$prev_phys_raw" = "$old_vlan_dev" ]; then
					case "$ds" in
						cfg*|@device\[*\]) can_delete=1 ;;
					esac
				fi
			fi
			if [ "$can_delete" = "1" ]; then
				uci -q delete "network.$ds" 2>/dev/null || true
				ARK_CLEANED_VLAN_DEV="$old_vlan_dev"
				found_one=1
				break
			fi
		done
		[ "$found_one" = "1" ] || break
	done
	return 0
}

bind_uhttpd_to_lan_ip() {
	configure_uhttpd_listeners
	return 0
}

_ark_write_mwan_pbr_rule() {
	local sid="$1" p="$2" r_name="$3" r_policy="$4" r_ip="$5" port_spec="$6"
	uci -q set "mwan3.$sid=rule"
	uci -q set "mwan3.$sid.description=$r_name"
	uci -q set "mwan3.$sid.family=ipv4"
	uci -q set "mwan3.$sid.proto=$p"
	uci -q set "mwan3.$sid.use_policy=$r_policy"
	uci -q delete "mwan3.$sid.saved_use_policy" 2>/dev/null || true
	uci -q set "mwan3.$sid.sticky=0"
	uci -q set "mwan3.$sid.enabled=1"
	if [ -n "$r_ip" ]; then
		uci -q set "mwan3.$sid.src_ip=$r_ip"
	else
		uci -q delete "mwan3.$sid.src_ip" 2>/dev/null || true
	fi
	if [ -n "$port_spec" ]; then
		uci -q set "mwan3.$sid.dest_port=$port_spec"
	else
		uci -q delete "mwan3.$sid.dest_port" 2>/dev/null || true
	fi
}

mwan3_toggle() {
	local desired wan_count ifc auto disabled_f dev mwan3_init
	case "$1" in 1|on|true|enabled) desired=1 ;; 0|off|false|disabled) desired=0 ;; *) echo 'Estado do Multi-WAN invalido' >&2; return 2 ;; esac
	mwan3_init="/etc/init.d/mwan3"
	if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/etc/init.d/mwan3" ]; then
		mwan3_init="${ARK_ROOT}/etc/init.d/mwan3"
	fi
	if [ ! -x "$mwan3_init" ]; then
		echo 'O pacote Multi-WAN (mwan3) não está instalado neste roteador.' >&2
		return 3
	fi
	if [ "$(uci -q get equipe_dashboard.speedify.desired_state || true)" = connected ]; then
		uci -q set equipe_dashboard.speedify.mwan3_previous="$desired"
		uci -q set equipe_dashboard.speedify.mwan3_state_saved=1
		uci -q commit equipe_dashboard
		"$mwan3_init" stop >/dev/null 2>&1 || true
		echo paused
		return 0
	fi
	if [ "$desired" = 1 ]; then
		wan_count=0
		for ifc in $(active_wan_networks); do
			auto="$(uci -q get "network.$ifc.auto" 2>/dev/null || echo 1)"
			disabled_f="$(uci -q get "network.$ifc.disabled" 2>/dev/null || echo 0)"
			dev="$(uci -q get "network.$ifc.device" 2>/dev/null || uci -q get "network.$ifc.ifname" 2>/dev/null || true)"
			[ "$auto" != "0" ] && [ "$disabled_f" != "1" ] && [ -n "$dev" ] && wan_count=$((wan_count + 1))
		done
		if [ "$wan_count" -lt 2 ]; then
			echo 'Multi-WAN requer pelo menos 2 conexões WAN configuradas para operar.' >&2
			return 4
		fi
		# Gravar user_disabled=0 ANTES de subir daemon / rodar ensure_mwan3_ark_config (AL-ARK-021)
		uci -q set equipe_dashboard.mwan3=feature
		uci -q set equipe_dashboard.mwan3.user_disabled=0
		uci -q set equipe_dashboard.mwan3.enabled=1
		uci -q commit equipe_dashboard 2>/dev/null || true
		ark_clear_feature_user_disabled mwan3 || true
		ensure_mwan3_ark_config
		uci commit mwan3 >/dev/null 2>&1 || true
		"$mwan3_init" enable >/dev/null 2>&1 || true
		"$mwan3_init" restart >/dev/null 2>&1 || true
	else
		uci -q set equipe_dashboard.mwan3=feature
		uci -q set equipe_dashboard.mwan3.user_disabled=1
		uci -q set equipe_dashboard.mwan3.enabled=0
		uci -q commit equipe_dashboard 2>/dev/null || true
		"$mwan3_init" stop >/dev/null 2>&1 || true
		"$mwan3_init" disable >/dev/null 2>&1 || true
		if is_fw4 && [ -z "${ARK_ROOT:-}" ]; then
			/sbin/fw4 reload >/dev/null 2>&1 || true
		fi
	fi
	echo "$desired"
}

mwan_status_fast() {
	local iface tf
	local mwan_cache="${ARK_ROOT}/tmp/ark-mwan-cache.json"
	local mwan_ts="${ARK_ROOT}/tmp/ark-mwan-cache.ts"
	local now cache_time

	now="$(date +%s 2>/dev/null || echo 0)"
	if [ -s "$mwan_cache" ] && [ -f "$mwan_ts" ]; then
		cache_time="$(head -n 1 "$mwan_ts" 2>/dev/null || echo 0)"
		case "$cache_time" in ''|*[!0-9]*) cache_time=0 ;; esac
		if [ "$now" -gt 0 ] && [ "$cache_time" -gt 0 ] && [ "$now" -ge "$cache_time" ] && [ $((now - cache_time)) -lt 3 ]; then
			cat "$mwan_cache"
			return 0
		fi
	fi

	local mwan_track_dir="/var/run/mwan3track"
	local ifaces=""
	ifaces="$(uci -q show mwan3 2>/dev/null | grep '=interface$' | cut -d. -f2 | cut -d= -f1)"
	[ -n "$ifaces" ] || ifaces="wan wan2"

	local first_if=1
	{
		printf '{"interfaces":{'
		for iface in $ifaces; do
			[ -n "$iface" ] || continue
			local idir="$mwan_track_dir/$iface"
			local status="unknown"
			local score=0 lost=0 turn=0
			local running=false enabled=true up=false

			pgrep -f "mwan3track $iface" >/dev/null 2>&1 && running=true
			if [ -f "$idir/STATUS" ]; then
				status="$(cat "$idir/STATUS" 2>/dev/null || echo offline)"
			elif [ "$running" = "true" ]; then
				status="offline"
			fi
			[ -f "$idir/SCORE" ] && score="$(cat "$idir/SCORE" 2>/dev/null || echo 0)"
			[ -f "$idir/LOST" ] && lost="$(cat "$idir/LOST" 2>/dev/null || echo 0)"
			[ -f "$idir/TURN" ] && turn="$(cat "$idir/TURN" 2>/dev/null || echo 0)"

			case "$score" in ''|*[!0-9]*) score=0 ;; esac
			case "$lost" in ''|*[!0-9]*) lost=0 ;; esac
			case "$turn" in ''|*[!0-9]*) turn=0 ;; esac

			[ "$status" = "online" ] && up=true

			local track_json=""
			local first_tr=1
			if [ -d "$idir" ]; then
				for tf in "$idir"/TRACK_*; do
					[ -f "$tf" ] || continue
					local tip="${tf##*TRACK_}"
					[ -n "$tip" ] || continue
					local tstatus="$(cat "$tf" 2>/dev/null || echo down)"
					local tlatency=0 tloss=0
					[ -f "$idir/LATENCY_$tip" ] && tlatency="$(cat "$idir/LATENCY_$tip" 2>/dev/null || echo 0)"
					[ -f "$idir/LOSS_$tip" ] && tloss="$(cat "$idir/LOSS_$tip" 2>/dev/null || echo 0)"
					case "$tlatency" in ''|*[!0-9]*) tlatency=0 ;; esac
					case "$tloss" in ''|*[!0-9]*) tloss=0 ;; esac

					[ "$first_tr" = 1 ] && first_tr=0 || track_json="${track_json},"
					track_json="${track_json}{\"ip\":\"$tip\",\"status\":\"$tstatus\",\"latency\":$tlatency,\"packetloss\":$tloss}"
				done
			fi

			[ "$first_if" = 1 ] && first_if=0 || printf ','
			printf '"%s":{"status":"%s","running":%s,"enabled":%s,"up":%s,"score":%s,"lost":%s,"turn":%s,"track_ip":[%s]}' \
				"$iface" "$status" "$running" "$enabled" "$up" "$score" "$lost" "$turn" "$track_json"
		done
		printf '},"connected":{"ipv4":[],"ipv6":[]},"policies":{"ipv4":{},"ipv6":{}}}\n'
	} > "$mwan_cache.$$.tmp"
	mv -f "$mwan_cache.$$.tmp" "$mwan_cache"
	printf '%s\n' "$now" > "$mwan_ts.$$.tmp"
	mv -f "$mwan_ts.$$.tmp" "$mwan_ts"
	cat "$mwan_cache"
}

_ark_lan_status_raw() {
	local lan_ip netmask start limit prefix start_host end_host dns_values ipv6_mode ipv6_relay ipv6_label
	local ula_prefix prefix_delegated first server dhcp_disabled op_mode ap_uplink igmp_snoop_val
	lan_ip="$(uci -q get network.lan.ipaddr || printf 192.168.1.1)"
	netmask="$(uci -q get network.lan.netmask || printf 255.255.255.0)"
	start="$(uci -q get dhcp.lan.start || printf 100)"
	limit="$(uci -q get dhcp.lan.limit || printf 150)"
	prefix="$(ipv4_prefix24 "$lan_ip")"
	start_host="$start"
	end_host=$((start + limit - 1))
	[ "$end_host" -le 254 ] || end_host=254
	dns_values="$(lan_dhcp_dns_values | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
	ipv6_mode="$(uci -q get equipe_dashboard.ipv6.mode || printf dual_stack)"
	ipv6_relay="$(uci -q get equipe_dashboard.ipv6.relay || printf 0)"
	ipv6_label="Pilha Dupla Global"
	case "$ipv6_mode" in
		ipv4_only) ipv6_label="Desativado (IPv4 Puro)" ;;
		selective) ipv6_label="Seletivo por MAC" ;;
		ipv6_only) ipv6_label="IPv6-Only" ;;
		nptv6) ipv6_label="NPTv6 Inteligente (Multi-WAN)" ;;
		ipv6_clat) ipv6_label="WAN 100% IPv6 + LAN IPv4 (Anycast)" ;;
		*)
			if [ "$ipv6_relay" = "1" ] || [ "$(uci -q get dhcp.lan.ndp)" = "relay" ]; then
				ipv6_label="Cascata (NDP Relay)"
			else
				ipv6_label="Pilha Dupla Global"
			fi
			;;
	esac
	ula_prefix="$(uci -q get network.globals.ula_prefix || echo '')"
	prefix_delegated="$(ip -6 route show 2>/dev/null | grep -E 'proto (kernel|ra|static)' | grep -E '^[23]' | head -n 1 | awk '{print $1}')"
	[ -n "$prefix_delegated" ] || prefix_delegated="$(uci -q get network.wan6.ip6prefix || echo '')"
	printf '{"ipaddr":"%s","netmask":"%s","dhcp_start":"%s.%s","dhcp_end":"%s.%s","start":"%s","limit":"%s","preset":"%s","supported":%s,"ipv6_mode":"%s","ipv6_relay":"%s","ipv6_label":"%s","ula_prefix":"%s","prefix_delegated":"%s","dns":[' \
		"$(json_escape "$lan_ip")" "$(json_escape "$netmask")" "$prefix" "$start_host" "$prefix" "$end_host" "$start" "$limit" \
		"$(case "$lan_ip" in 192.168.*) printf 192 ;; 10.0.*) printf 10 ;; *) printf manual ;; esac)" \
		"$( [ "$netmask" = 255.255.255.0 ] && printf true || printf false )" \
		"$(json_escape "$ipv6_mode")" "$(json_escape "$ipv6_relay")" "$(json_escape "$ipv6_label")" \
		"$(json_escape "$ula_prefix")" "$(json_escape "$prefix_delegated")"
	first=1
	for server in $dns_values; do
		[ "$first" = 1 ] || printf ','
		first=0
		printf '"%s"' "$(json_escape "$server")"
	done
	dhcp_disabled="$(uci -q get dhcp.lan.ignore || echo '0')"
	op_mode="$(uci -q get equipe_dashboard.main.network_mode || echo 'router')"
	ap_uplink="$(ark_ap_uplink_dev 2>/dev/null || echo br-lan)"
	igmp_snoop_val=0
	[ "$(uci -q get network.lan.igmp_snooping)" = "1" ] && igmp_snoop_val=1
	[ -f /sys/class/net/br-lan/bridge/multicast_snooping ] && [ "$(cat /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null)" = "1" ] && igmp_snoop_val=1
	printf '],"dhcp_enabled":%s,"network_mode":"%s","uplink_dev":"%s","igmp_snooping":%s}\n' "$([ "$dhcp_disabled" = "1" ] && echo false || echo true)" "$op_mode" "$ap_uplink" "$([ "$igmp_snoop_val" = "1" ] && echo true || echo false)"
}

lan_status_fast() {
	if [ -n "${ARK_ROOT:-}" ]; then
		_ark_lan_status_raw
		return $?
	fi
	local lan_cache="/tmp/ark-lan-cache.json"
	local lan_ts="/tmp/ark-lan-cache.ts"
	local now
	now="$(date +%s 2>/dev/null || echo 0)"
	_ark_lan_status_raw > "$lan_cache.$$.tmp"
	mv -f "$lan_cache.$$.tmp" "$lan_cache"
	printf '%s\n' "$now" > "$lan_ts.$$.tmp"
	mv -f "$lan_ts.$$.tmp" "$lan_ts"
	cat "$lan_cache"
}

handle_network() {
	local iface mode device proto username password ipaddr netmask gateway dns macaddr modem_ip metric ipv6 delegate key value pair
	local ark_wan_media ark_wan_media_set peeraddr tunlink clean_peer prev_wan_media prev_proto_saved target_sqm_dev
	local fr_line fr_ll fr_ov fr_mpu fr_kw framing_locked cur_ll _auto_media _tun_tl _is_tun_proto=0 _tun_ppe_off=0
	case "$1" in
	mwan-status-fast|mwan-status)
		mwan_status_fast
		;;
	wan-save)
		iface='' mode='wan' device='' proto='dhcp' username='' password='' ipaddr='' netmask='' gateway='' dns='' macaddr='' modem_ip='' metric='' ipv6='' delegate='' vlan=''
		dns_set=0 macaddr_set=0 modem_ip_set=0
		host_uniq='' ac='' service='' host_uniq_set=0 ac_set=0 service_set=0
		clientid='' clientid_set=0
		ark_wan_media='' ark_wan_media_set=0 peeraddr='' tunlink=''
		plan_dl='' plan_ul='' margin_mode='' plan_dl_set=0 plan_ul_set=0 margin_mode_set=0
		vlan_specified=0
		ARK_CLEANED_VLAN_DEV=''
		shift
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				vlan)
					case "$value" in
						''|0|none|off|disabled) vlan=''; vlan_specified=1 ;;
						[1-9]|[1-9][0-9]|[1-9][0-9][0-9]|[1-3][0-9][0-9][0-9]|40[0-8][0-9]|409[0-4])
							vlan="$value"
							vlan_specified=1
							;;
						*) echo 'VLAN ID invalido (deve ser entre 1 e 4094)' >&2; exit 2 ;;
					esac
					;;
				delegate) case "$value" in 1|true|yes) delegate=1 ;; 0|false|no) delegate=0 ;; *) echo 'Delegate IPv6 invalido' >&2; exit 2 ;; esac ;;
				ipv6) case "$value" in 1|true|yes) ipv6=1 ;; 0|false|no) ipv6=0 ;; *) echo 'IPv6 WAN invalido' >&2; exit 2 ;; esac ;;
				metric)
					case "$value" in
						[1-9]|[1-9][0-9]|[1-9][0-9][0-9])
							if [ "$value" -ge 1 ] && [ "$value" -le 255 ]; then
								metric="$value"
							else
								echo 'Metrica WAN deve estar entre 1 e 255' >&2
								exit 2
							fi
							;;
						*) echo 'Metrica WAN invalida' >&2; exit 2 ;;
					esac
					;;
				iface) case "$value" in wan|wan[2-9]|wan[1-9][0-9]|wwan|wwan[0-9]*) iface="$value" ;; *) echo 'WAN invalida' >&2; exit 2 ;; esac ;;
				mode) case "$value" in wan|lan|all_lan) mode="$value" ;; *) echo 'Modo da porta invalido' >&2; exit 2 ;; esac ;;
				device) valid_net_device "$value" || { echo 'Porta fisica invalida' >&2; exit 2; }; device="$value" ;;
				proto) case "$value" in dhcp|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa) proto="$value" ;; *) echo 'Protocolo invalido' >&2; exit 2 ;; esac ;;
				ark_wan_media|wan_media)
					ark_wan_media="$(ark_wan_media_normalize "$value")"
					ark_wan_media_set=1
					;;
				peeraddr)
					if [ -n "$value" ]; then
						clean_peer="$(printf '%s' "$value" | tr -d ' \t\r\n')"
						valid_ipv6 "$clean_peer" || printf '%s' "$clean_peer" | grep -Eq '^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$' || { echo 'Servidor AFTR DS-Lite invalido' >&2; exit 2; }
						peeraddr="$clean_peer"
					else
						peeraddr=''
					fi
					;;
				tunlink)
					if [ -n "$value" ]; then
						printf '%s' "$value" | grep -Eq '^[a-zA-Z0-9_]{1,32}$' || { echo 'Interface IPv6 (tunlink) invalida' >&2; exit 2; }
						tunlink="$value"
					else
						tunlink=''
					fi
					;;
				username) valid_plain "$value" 96 || { echo 'Usuario PPPoE invalido' >&2; exit 2; }; username="$value" ;;
				password) valid_plain "$value" 128 || { echo 'Senha PPPoE invalida' >&2; exit 2; }; password="$value" ;;
				ipaddr) [ -z "$value" ] || { clean_ip="$(printf '%s' "$value" | tr -d ' ,;\t\r\n')"; valid_ipv4 "$clean_ip" || { echo 'IP estatico invalido' >&2; exit 2; }; ipaddr="$clean_ip"; } ;;
				netmask) [ -z "$value" ] || { clean_nm="$(printf '%s' "$value" | tr -d ' ,;\t\r\n')"; valid_ipv4 "$clean_nm" || { echo 'Mascara invalida' >&2; exit 2; }; netmask="$clean_nm"; } ;;
				gateway) [ -z "$value" ] || { clean_gw="$(printf '%s' "$value" | tr -d ' ,;\t\r\n')"; valid_ipv4 "$clean_gw" || { echo 'Gateway invalido' >&2; exit 2; }; gateway="$clean_gw"; } ;;
				dns)
					dns_set=1
					val="$(printf '%s' "$value" | tr ',;\t' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
					valid_plain "$val" 120 || { echo 'DNS invalido' >&2; exit 2; }
					dns="$val"
					for server in $dns; do valid_ip "$server" || { echo "DNS WAN invalido: $server" >&2; exit 2; }; done
					;;
				macaddr)
					macaddr_set=1
					if [ -n "$value" ]; then
						clean_mac="$(printf '%s' "$value" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
						valid_mac_anycase "$clean_mac" || { echo 'MAC WAN invalido' >&2; exit 2; }
						macaddr="$clean_mac"
					else
						macaddr=''
					fi
					;;
				modem_ip)
					modem_ip_set=1
					if [ -n "$value" ]; then
						clean_mip="$(printf '%s' "$value" | tr -d ' ,;\t\r\n')"
						valid_ipv4 "$clean_mip" || { echo 'IP da ONU/Modem invalido' >&2; exit 2; }
						p4="$(printf '%s' "$clean_mip" | cut -d. -f4)"
						[ "$p4" -ge 1 ] && [ "$p4" -le 254 ] || { echo 'IP da ONU/Modem deve ser um endereco de host valido (1-254)' >&2; exit 2; }
						modem_ip="$clean_mip"
					else
						modem_ip=''
					fi
					;;
				host_uniq)
					host_uniq_set=1
					if [ -n "$value" ]; then
						printf '%s' "$value" | grep -Eq '^[0-9A-Fa-f]{2,64}$' || { echo 'Host-Uniq invalido (informe hexadecimal)' >&2; exit 2; }
						host_uniq="$value"
					else
						host_uniq=''
					fi
					;;
				ac)
					ac_set=1
					if [ -n "$value" ]; then
						valid_plain "$value" 64 || { echo 'AC-Name invalido' >&2; exit 2; }
						ac="$value"
					else
						ac=''
					fi
					;;
				service)
					service_set=1
					if [ -n "$value" ]; then
						valid_plain "$value" 64 || { echo 'Service-Name invalido' >&2; exit 2; }
						service="$value"
					else
						service=''
					fi
					;;
				clientid)
					clientid_set=1
					if [ -n "$value" ]; then
						clientid="$(ark_encode_dhcp_clientid "$value")" || exit 2
					else
						clientid=''
					fi
					;;
				plan_dl)
					plan_dl_set=1
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade de download contratada invalida' >&2; exit 2; }
					plan_dl="$value"
					;;
				plan_ul)
					plan_ul_set=1
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade de upload contratada invalida' >&2; exit 2; }
					plan_ul="$value"
					;;
				margin_mode)
					margin_mode_set=1
					if [ -z "$value" ] || ark_valid_margin_mode "$value"; then
						margin_mode="$value"
					else
						echo 'Modo de margem SQM invalido' >&2; exit 2
					fi
					;;
				*) echo "Campo WAN invalido: $key" >&2; exit 2 ;;
			esac
		done
		[ -n "$iface" ] || { echo 'WAN ausente' >&2; exit 2; }
		prev_dev="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname" || true)"
		prev_phys_raw="$(uci -q get "network.$iface.ark_phys_port" || printf '%s' "$prev_dev")"
		prev_ark_vlan="$(uci -q get "network.$iface.ark_vlan" || true)"
		prev_ark_vlan_dev="$(uci -q get "network.$iface.ark_vlan_device" || true)"
		prev_ark_vlan_created="$(uci -q get "network.$iface.ark_vlan_created" || true)"
		prev_saved_base="$(uci -q get "network.$iface.saved_vlan_base_dev" || true)"
		old_vlan_dev="$prev_ark_vlan_dev"
		if [ -z "$old_vlan_dev" ] && ! is_swconfig; then
			case "$prev_dev" in
				*.[0-9]*) old_vlan_dev="$prev_dev" ;;
			esac
		fi
		[ -n "$device" ] || device="$prev_dev"
		wan1_was_disabled="$(uci -q get network.ark_ports.wan1_disabled || echo 0)"
		_sys_net="/sys/class/net"
		[ -n "${ARK_ROOT:-}" ] && _sys_net="${ARK_ROOT}/sys/class/net"

		if [ "$iface" = wan ] && [ "$mode" = all_lan ]; then
			ez_backup >/dev/null || { echo 'Falha ao criar backup antes da alteracao WAN' >&2; exit 3; }
			command -v ark_port_capture_baseline >/dev/null 2>&1 && ark_port_capture_baseline
			old_phys="$(ark_wan_base_phys_dev "$prev_phys_raw")"
			uci -q set network.ark_ports=ark_ports
			[ -n "$old_phys" ] && uci -q set "network.ark_ports.saved_wan_dev=$old_phys"
			cur_wan_auto="$(uci -q get network.wan.auto || echo 1)"
			uci -q set "network.ark_ports.saved_wan_auto=$cur_wan_auto"
			[ -n "$(uci -q get network.wan6)" ] && uci -q set "network.ark_ports.saved_wan6_auto=$(uci -q get network.wan6.auto || echo 1)"
			[ -n "$(uci -q get network.wan_modem)" ] && uci -q set "network.ark_ports.saved_wan_modem_auto=$(uci -q get network.wan_modem.auto || echo 1)"
			[ -n "$(uci -q get network.wan_mgmt)" ] && uci -q set "network.ark_ports.saved_wan_mgmt_auto=$(uci -q get network.wan_mgmt.auto || echo 1)"

			if [ -n "$old_phys" ]; then
				if is_swconfig; then
					old_p="$(swconfig_port_num "$old_phys" 2>/dev/null || true)"
					[ -z "$old_p" ] && [ "$old_phys" = "eth0.2" ] && old_p="$(ark_board_switch_wan_port)"
					[ -n "$old_p" ] || old_p="$(ark_board_switch_wan_port)"
					add_lan_port "$old_p" 1
					swconfig_remove_port_from_vlan "$old_p" 2
					if [ -z "${ARK_ROOT:-}" ]; then
						swconfig dev switch0 port "$old_p" set pvid 1 >/dev/null 2>&1 || true
						v1_sec="$(find_switch_vlan 1 2>/dev/null || true)"
						[ -n "$v1_sec" ] && swconfig dev switch0 vlan 1 set ports "$(uci -q get "network.$v1_sec.ports")" >/dev/null 2>&1 || true
						swconfig dev switch0 vlan 2 set ports "$(ark_board_switch_cpu_tag)" >/dev/null 2>&1 || true
						swconfig dev switch0 set apply >/dev/null 2>&1 || true
					fi
				else
					ark_ensure_phys_device_mtu "$old_phys" 1500 >/dev/null 2>&1 || true
					ark_ensure_phys_device_mac "$old_phys" "" >/dev/null 2>&1 || true
					if [ -n "$prev_dev" ] && [ "$prev_dev" != "$old_phys" ]; then
						ark_ensure_phys_device_mac "$prev_dev" "" >/dev/null 2>&1 || true
						[ -z "${ARK_ROOT:-}" ] && ip link set "$prev_dev" down >/dev/null 2>&1 || true
					fi
					add_lan_port "$old_phys" 1
					if [ -z "${ARK_ROOT:-}" ]; then
						ip link set "$old_phys" up >/dev/null 2>&1 || true
						brctl addif br-lan "$old_phys" >/dev/null 2>&1 || ip link set "$old_phys" master br-lan >/dev/null 2>&1 || true
					fi
				fi
			fi

			uci -q set network.wan.auto='0'
			[ -z "$(uci -q get network.wan6)" ] || uci -q set network.wan6.auto='0'
			[ -z "$(uci -q get network.wan_modem)" ] || uci -q set network.wan_modem.auto='0'
			[ -z "$(uci -q get network.wan_mgmt)" ] || uci -q set network.wan_mgmt.auto='0'
			uci -q set network.ark_ports.wan1_disabled='1'
			sqm_all_lan_sec="$(sqm_section_for_network wan 2>/dev/null || printf wan1)"
			if uci -q get "sqm.$sqm_all_lan_sec" >/dev/null 2>&1; then
				prev_sqm_en="$(uci -q get "sqm.$sqm_all_lan_sec.enabled" || echo 0)"
				uci -q set "network.ark_ports.saved_wan1_sqm_enabled=$prev_sqm_en"
				if [ "$prev_sqm_en" = "1" ]; then
					uci -q set "sqm.$sqm_all_lan_sec.enabled=0"
					uci commit sqm 2>/dev/null || true
				fi
			fi
			uci commit network
			rm -f "${ARK_ROOT}/tmp/ark-hw-cache.json" "${ARK_ROOT}/tmp/ark-hw-cache.ts" "${ARK_ROOT}/tmp/ark-hw-static-v3.json" "${ARK_ROOT}/tmp/ark-features.cache" 2>/dev/null || true
			ifdown wan >/dev/null 2>&1 || true
			if [ -z "${ARK_ROOT:-}" ] && command -v ark_sqm_purge_dev_runtime >/dev/null 2>&1; then
				ark_sqm_purge_dev_runtime "$old_phys"
				[ -n "$prev_dev" ] && [ "$prev_dev" != "$old_phys" ] && ark_sqm_purge_dev_runtime "$prev_dev"
				ark_sqm_purge_dev_runtime "pppoe-wan"
			fi
			/etc/init.d/network reload >/dev/null 2>&1 || true
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
			if [ -z "${ARK_ROOT:-}" ]; then
				command -v ark_sync_lan_selective_offload >/dev/null 2>&1 && ark_sync_lan_selective_offload || true
				(
					if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
						if command -v ark_sqm_restart_with_accel >/dev/null 2>&1; then
							ark_sqm_restart_with_accel >/dev/null 2>&1 || true
						elif [ -x /etc/init.d/sqm ]; then
							/etc/init.d/sqm restart >/dev/null 2>&1 || true
						fi
					else
						[ -x /etc/init.d/sqm ] && /etc/init.d/sqm stop >/dev/null 2>&1 || true
						ark_sqm_purge_dev_runtime "$old_phys"
					fi
					/usr/sbin/equipe-dashboard-control system-hardware-auto-tune >/dev/null 2>&1 || true
				) </dev/null >/dev/null 2>&1 &
			fi
			echo ok
			exit 0
		fi

		if [ "$iface" = wan ] && [ "$mode" = lan ]; then
			native_wan_dev="$(get_physical_wan_dev)"
			[ "$native_wan_dev" = "5" ] && native_wan_dev="eth0.2"
			cur_wan_dev="$(ark_wan_base_phys_dev "$prev_phys_raw")"
			if [ "$wan1_was_disabled" != "1" ] && [ -n "$cur_wan_dev" ] && [ "$cur_wan_dev" != "$native_wan_dev" ] && [ "$cur_wan_dev" != "wan" ] && [ "$cur_wan_dev" != "eth0.2" ]; then
				mode=wan
				device="$native_wan_dev"
			else
				echo 'Use mode=all_lan para desativar a WAN1 fisica e manter todas as portas em LAN' >&2
				exit 2
			fi
		fi
		ez_backup >/dev/null || { echo 'Falha ao criar backup antes da alteracao WAN' >&2; exit 3; }
		if [ "$iface" != wan ] && [ "$mode" = lan ]; then
			old_phys="$(ark_wan_base_phys_dev "$prev_phys_raw")"
			if [ -n "$old_phys" ] && [ "$old_phys" != wan ] && [ "$old_phys" != "eth0.2" ]; then
				ark_ensure_phys_device_mtu "$old_phys" 1500 >/dev/null 2>&1 || true
				ark_ensure_phys_device_mac "$old_phys" "" >/dev/null 2>&1 || true
				add_lan_port "$old_phys"
			fi
			if is_swconfig; then
				sw_ifname="$(uci -q get "network.$iface.ifname")"
				case "$sw_ifname" in
					eth0.[0-9]*)
						vlan_id="${sw_ifname#eth0.}"
						vsec="$(find_switch_vlan "$vlan_id")"
						[ -n "$vsec" ] && uci -q delete "network.$vsec"
						;;
				esac
			fi
			uci -q delete "network.${iface}_modem" 2>/dev/null || true
			uci -q delete "network.${iface}_6" 2>/dev/null || true
			uci -q delete "network.${iface}6" 2>/dev/null || true
			uci -q delete "network.$iface"
			ark_cleanup_wan_vlan_device "$iface" "$old_vlan_dev" "" "$prev_ark_vlan_created" "$prev_ark_vlan" "$prev_phys_raw"
			sqm_del_sec="$(sqm_section_for_network "$iface" 2>/dev/null || printf '%s' "$iface")"
			uci -q set "sqm.$sqm_del_sec.enabled=0" 2>/dev/null || true
			uci -q delete "sqm.$sqm_del_sec" 2>/dev/null || true
			zone="$(firewall_wan_zone_section)"
			if [ -n "$zone" ]; then
				uci -q del_list "firewall.$zone.network=$iface" 2>/dev/null || true
				uci -q del_list "firewall.$zone.network=${iface}_modem" 2>/dev/null || true
				uci -q del_list "firewall.$zone.network=${iface}_6" 2>/dev/null || true
				uci -q del_list "firewall.$zone.network=${iface}6" 2>/dev/null || true
			fi
			[ -f /etc/config/mwan3 ] && {
				uci -q delete "mwan3.$iface" 2>/dev/null || true
				ensure_mwan3_ark_config
			}
			uci commit network
			uci commit firewall 2>/dev/null || true
			uci commit sqm 2>/dev/null || true
			uci commit mwan3 2>/dev/null || true
			/etc/init.d/network reload >/dev/null 2>&1 || true
			if [ -n "$ARK_CLEANED_VLAN_DEV" ] && [ -z "${ARK_ROOT:-}" ] && [ -e "/sys/class/net/$ARK_CLEANED_VLAN_DEV" ]; then
				ip link del "$ARK_CLEANED_VLAN_DEV" 2>/dev/null || true
			fi
			if [ -z "${ARK_ROOT:-}" ] && command -v ark_sqm_purge_dev_runtime >/dev/null 2>&1; then
				[ -n "$old_phys" ] && ark_sqm_purge_dev_runtime "$old_phys"
				[ -n "$prev_dev" ] && [ "$prev_dev" != "$old_phys" ] && ark_sqm_purge_dev_runtime "$prev_dev"
				ark_sqm_purge_dev_runtime "pppoe-${iface}"
				command -v ark_sync_lan_selective_offload >/dev/null 2>&1 && ark_sync_lan_selective_offload || true
			fi
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
			if [ -z "${ARK_ROOT:-}" ]; then
				(
					if command -v ark_sqm_restart_with_accel >/dev/null 2>&1; then
						ark_sqm_restart_with_accel >/dev/null 2>&1 || true
					elif [ -x /etc/init.d/sqm ]; then
						/etc/init.d/sqm restart >/dev/null 2>&1 || true
					fi
				) </dev/null >/dev/null 2>&1 &
			fi
			mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
			starlink_setup_policy_routing >/dev/null 2>&1 || true
			echo ok
			exit 0
		fi

		old_phys="$(ark_wan_base_phys_dev "$prev_phys_raw")"
		new_phys="$(ark_wan_base_phys_dev "$device")"
		if [ "$vlan_specified" = "1" ] && [ -z "$vlan" ] && [ -n "$prev_saved_base" ]; then
			if [ "$device" = "$prev_dev" ] || [ "$new_phys" = "$prev_saved_base" ]; then
				new_phys="$prev_saved_base"
			fi
		fi
		if ! is_swconfig; then
			if [ "$new_phys" = "wan" ] && [ ! -e "${_sys_net}/wan" ]; then
				if [ -e "${_sys_net}/eth1" ]; then
					new_phys="eth1"
				fi
			fi
			if [ "$old_phys" = "wan" ] && [ ! -e "${_sys_net}/wan" ] && [ -e "${_sys_net}/eth1" ]; then
				old_phys="eth1"
			fi
		fi
		if ! is_swconfig && command -v ark_port_is_dsa_conduit >/dev/null 2>&1 && ark_port_is_dsa_conduit "$new_phys"; then
			echo 'A porta selecionada e um barramento interno do switch (CPU) e nao pode ser usada como WAN.' >&2
			exit 2
		fi
		if command -v ark_port_owner_wan >/dev/null 2>&1; then
			conflict_wan="$(ark_port_owner_wan "$new_phys" 2>/dev/null || true)"
			if [ -n "$conflict_wan" ] && [ "$conflict_wan" != "$iface" ]; then
				echo "A porta $new_phys ja esta em uso pela interface $conflict_wan. Libere-a primeiro." >&2
				exit 2
			fi
		fi
		if ! _ark_check_lan_lockout "$iface" "$old_phys" "$new_phys" "$wan1_was_disabled"; then
			echo 'Bloqueado por protecao anti-lockout: o roteador ficaria sem nenhuma porta LAN acessivel.' >&2
			exit 2
		fi

		# Validacao de prioridade/metrica duplicada ANTES de remover porta de br-lan ou aplicar swconfig (L3-P0-204)
		idx="$(printf '%s' "$iface" | sed 's/[^0-9]//g')"
		[ -n "$idx" ] || idx=1
		default_metric=$((idx * 10))
		[ -n "$metric" ] || metric="$default_metric"
		for other_wan in $(uci -q show network 2>/dev/null | grep -E '^network\.wan[0-9]*=interface' | cut -d. -f2 | cut -d= -f1); do
			[ "$other_wan" != "$iface" ] && [ "$other_wan" != "wan6" ] || continue
			other_proto="$(uci -q get "network.$other_wan.proto")"
			[ -n "$other_proto" ] && [ "$other_proto" != "none" ] || continue
			other_m="$(uci -q get "network.$other_wan.metric")"
			if [ -n "$other_m" ] && [ "$other_m" -eq "$metric" ] 2>/dev/null; then
				echo "Conflito de prioridade: A interface $other_wan ja utiliza a metrica $metric. Cada WAN deve ter um peso exclusivo para evitar instabilidade de rotas." >&2
				exit 2
			fi
		done
		# Pre-validacao de parametros de protocolo antes de qualquer mutacao fisica
		case "$proto" in
			pppoe) [ -n "$username" ] || { echo 'Usuario PPPoE obrigatorio' >&2; exit 2; } ;;
			static)
				valid_ipv4 "$ipaddr" && valid_ipv4 "$netmask" || { echo 'IPv4 estatico invalido' >&2; exit 2; }
				[ -z "$gateway" ] || valid_ipv4 "$gateway" || { echo 'Gateway invalido' >&2; exit 2; }
				;;
		esac
		if [ "$proto" != "none" ] && [ -n "$modem_ip" ]; then
			lan_ip_chk="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
			if [ "$(ipv4_prefix24 "$lan_ip_chk")" = "$(ipv4_prefix24 "$modem_ip")" ]; then
				echo "O IP da ONU ($modem_ip) nao pode estar na mesma faixa da rede local LAN ($lan_ip_chk)" >&2
				exit 2
			fi
		fi

		if [ "$iface" = wan ]; then
			command -v ark_port_capture_baseline >/dev/null 2>&1 && ark_port_capture_baseline
			native_wan_dev="$(ark_port_native_wan_dev 2>/dev/null || get_physical_wan_dev)"
		fi
		if [ -n "$old_phys" ] && [ "$old_phys" != "$new_phys" ]; then
			if [ "$iface" = wan ] && [ "$wan1_was_disabled" != "1" ]; then
				if is_swconfig; then
					old_p="$(swconfig_port_num "$old_phys" 2>/dev/null || true)"
					[ -z "$old_p" ] && [ "$old_phys" = "eth0.2" ] && old_p="$(ark_board_switch_wan_port)"
					if [ -n "$old_p" ]; then
						swconfig_remove_port_from_vlan "$old_p" 2
						add_lan_port "$old_p" 1
						if [ -z "${ARK_ROOT:-}" ]; then
							swconfig dev switch0 port "$old_p" set pvid 1 >/dev/null 2>&1 || true
						fi
					fi
				else
					ark_ensure_phys_device_mtu "$old_phys" 1500 >/dev/null 2>&1 || true
					ark_ensure_phys_device_mac "$old_phys" "" >/dev/null 2>&1 || true
					if [ -n "$prev_dev" ] && [ "$prev_dev" != "$old_phys" ]; then
						ark_ensure_phys_device_mac "$prev_dev" "" >/dev/null 2>&1 || true
						[ -z "${ARK_ROOT:-}" ] && ip link set "$prev_dev" down >/dev/null 2>&1 || true
					fi
					add_lan_port "$old_phys" 1
					if [ -z "${ARK_ROOT:-}" ]; then
						ip link set "$old_phys" up >/dev/null 2>&1 || true
						brctl addif br-lan "$old_phys" >/dev/null 2>&1 || ip link set "$old_phys" master br-lan >/dev/null 2>&1 || true
					fi
				fi
			elif [ "$iface" != wan ] && [ "$old_phys" != wan ] && [ "$old_phys" != "eth0.2" ]; then
				ark_ensure_phys_device_mtu "$old_phys" 1500 >/dev/null 2>&1 || true
				ark_ensure_phys_device_mac "$old_phys" "" >/dev/null 2>&1 || true
				add_lan_port "$old_phys"
			fi
		fi
		[ -n "$new_phys" ] && remove_lan_port "$new_phys"
		if ! is_swconfig && [ -z "${ARK_ROOT:-}" ] && [ -n "$new_phys" ]; then
			brctl delif br-lan "$new_phys" >/dev/null 2>&1 || ip link set "$new_phys" nomaster >/dev/null 2>&1 || true
		fi

		effective_dev="$device"
		if is_swconfig; then
			p_num="$(swconfig_port_num "$device" 2>/dev/null || true)"
			if [ -z "$p_num" ] && [ "$iface" = wan ] && { [ "$device" = "eth0.2" ] || [ -z "$device" ]; }; then
				p_num="$(ark_board_switch_wan_port)"
			fi
			if [ -n "$p_num" ] && [ "$p_num" -ge 0 ] && [ "$p_num" -le 24 ]; then
				if [ "$iface" = wan ]; then
					vlan_id=2
				else
					idx="$(printf '%s' "$iface" | sed 's/[^0-9]//g')"
					[ -n "$idx" ] || idx=2
					vlan_id=$((idx + 1))
				fi
				vsec="$(find_switch_vlan "$vlan_id")"
				if [ -z "$vsec" ]; then
					vsec="$(uci -q add network switch_vlan)"
					uci -q set "network.$vsec.device=switch0"
					uci -q set "network.$vsec.vlan=$vlan_id"
				fi
				uci -q set "network.$vsec.ports=$p_num $(ark_board_switch_cpu_tag)"
				effective_dev="eth0.$vlan_id"
				if [ -z "${ARK_ROOT:-}" ]; then
					swconfig dev switch0 port "$p_num" set pvid "$vlan_id" >/dev/null 2>&1 || true
					swconfig dev switch0 vlan "$vlan_id" set ports "$p_num $(ark_board_switch_cpu_tag)" >/dev/null 2>&1 || true
					swconfig dev switch0 set apply >/dev/null 2>&1 || true
				fi
			fi
		else
			if [ "$effective_dev" = "wan" ] && [ ! -e "${_sys_net}/wan" ]; then
				if [ -e "${_sys_net}/eth1" ]; then
					effective_dev="eth1"
				fi
			fi
			if [ "$vlan_specified" = "0" ] && [ -n "$prev_ark_vlan" ]; then
				vlan="$prev_ark_vlan"
				vlan_specified=1
			fi
			if [ "$vlan_specified" = "1" ]; then
				if [ -n "$vlan" ] && [ "$vlan" -ge 1 ] && [ "$vlan" -le 4094 ] 2>/dev/null; then
					base_phys="$new_phys"
					effective_dev="${base_phys}.${vlan}"
					uci -q set "network.$iface.saved_vlan_base_dev=$base_phys"
					existing_vlan_sec=""
					for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
						if [ "$(uci -q get "network.$ds.name")" = "$effective_dev" ]; then
							existing_vlan_sec="$ds"
							break
						fi
					done
					if [ -z "$existing_vlan_sec" ]; then
						new_dev_sec="$(uci -q add network device)"
						uci -q set "network.$new_dev_sec.type=8021q"
						uci -q set "network.$new_dev_sec.ifname=$base_phys"
						uci -q set "network.$new_dev_sec.vid=$vlan"
						uci -q set "network.$new_dev_sec.name=$effective_dev"
						uci -q set "network.$new_dev_sec.ark_managed=1"
						uci -q set "network.$new_dev_sec.ark_owner=$iface"
						uci -q set "network.$iface.ark_vlan_created=1"
					else
						[ -n "$(uci -q get "network.$existing_vlan_sec.type" || true)" ] || uci -q set "network.$existing_vlan_sec.type=8021q"
						[ -n "$(uci -q get "network.$existing_vlan_sec.ifname" || true)" ] || uci -q set "network.$existing_vlan_sec.ifname=$base_phys"
						[ -n "$(uci -q get "network.$existing_vlan_sec.vid" || true)" ] || uci -q set "network.$existing_vlan_sec.vid=$vlan"
						if [ "$(uci -q get "network.$existing_vlan_sec.ark_managed" || true)" = "1" ]; then
							uci -q set "network.$iface.ark_vlan_created=1"
						else
							uci -q set "network.$iface.ark_vlan_created=0"
						fi
					fi
					uci -q set "network.$iface.ark_vlan=$vlan"
					uci -q set "network.$iface.ark_vlan_device=$effective_dev"
				else
					effective_dev="$new_phys"
					uci -q delete "network.$iface.ark_vlan" 2>/dev/null || true
					uci -q delete "network.$iface.ark_vlan_device" 2>/dev/null || true
					uci -q delete "network.$iface.ark_vlan_created" 2>/dev/null || true
					uci -q delete "network.$iface.saved_vlan_base_dev" 2>/dev/null || true
				fi
			fi
		fi

		if { [ -n "$old_vlan_dev" ] && [ "$old_vlan_dev" != "$effective_dev" ]; } || { [ -n "$prev_dev" ] && [ "$prev_dev" != "$effective_dev" ]; }; then
			for comp_v6 in $([ "$iface" = wan ] && printf 'wan6 ') "${iface}6" "${iface}_6"; do
				[ "$(uci -q get "network.$comp_v6")" = "interface" ] || continue
				comp_dev="$(uci -q get "network.$comp_v6.device" || true)"
				comp_ifn="$(uci -q get "network.$comp_v6.ifname" || true)"
				case "$comp_dev" in @*) comp_dev="" ;; esac
				case "$comp_ifn" in @*) comp_ifn="" ;; esac
				if { [ -n "$old_vlan_dev" ] && { [ "$comp_dev" = "$old_vlan_dev" ] || [ "$comp_ifn" = "$old_vlan_dev" ]; }; } || \
				   { [ -n "$prev_dev" ] && { [ "$comp_dev" = "$prev_dev" ] || [ "$comp_ifn" = "$prev_dev" ]; }; }; then
					[ -n "$comp_dev" ] && uci -q set "network.$comp_v6.device=$effective_dev"
					[ -n "$comp_ifn" ] && uci -q set "network.$comp_v6.ifname=$effective_dev"
				fi
			done
		fi

		uci -q set "network.$iface=interface"
		if [ -z "${ARK_ROOT:-}" ] && ark_board_uses_legacy_ifname; then
			uci -q delete "network.$iface.device"
		else
			uci -q set "network.$iface.device=$effective_dev"
		fi
		uci -q set "network.$iface.ifname=$effective_dev"
		if is_swconfig; then
			if [ "$iface" = wan ] && [ -n "$p_num" ]; then
				if [ "$p_num" = "$(ark_board_switch_wan_port)" ]; then
					uci -q set "network.$iface.ark_phys_port=wan"
				else
					uci -q set "network.$iface.ark_phys_port=lan${p_num}"
				fi
			elif [ -n "$device" ]; then
				uci -q set "network.$iface.ark_phys_port=$device"
			fi
		else
			[ -n "$new_phys" ] && uci -q set "network.$iface.ark_phys_port=$new_phys"
		fi
		if [ "$iface" = wan ]; then
			uci -q set network.ark_ports=ark_ports
			if [ "$wan1_was_disabled" = "1" ]; then
				uci -q set "network.wan.auto=$(uci -q get network.ark_ports.saved_wan_auto || echo 1)"
				if [ -n "$(uci -q get network.wan6)" ] && [ -n "$(uci -q get network.ark_ports.saved_wan6_auto)" ]; then
					uci -q set "network.wan6.auto=$(uci -q get network.ark_ports.saved_wan6_auto)"
				fi
				if [ -n "$(uci -q get network.wan_modem)" ] && [ -n "$(uci -q get network.ark_ports.saved_wan_modem_auto)" ]; then
					uci -q set "network.wan_modem.auto=$(uci -q get network.ark_ports.saved_wan_modem_auto)"
				fi
				if [ -n "$(uci -q get network.wan_mgmt)" ]; then
					uci -q set "network.wan_mgmt.auto=$(uci -q get network.ark_ports.saved_wan_mgmt_auto || echo 1)"
				fi
				uci -q delete network.ark_ports.wan1_disabled 2>/dev/null || true
				uci -q delete network.ark_ports.saved_wan_auto 2>/dev/null || true
				uci -q delete network.ark_ports.saved_wan6_auto 2>/dev/null || true
				uci -q delete network.ark_ports.saved_wan_modem_auto 2>/dev/null || true
				uci -q delete network.ark_ports.saved_wan_mgmt_auto 2>/dev/null || true
				saved_sqm_en="$(uci -q get network.ark_ports.saved_wan1_sqm_enabled || true)"
				if [ -n "$saved_sqm_en" ]; then
					sqm_rec_sec="$(sqm_section_for_network wan 2>/dev/null || printf wan1)"
					if uci -q get "sqm.$sqm_rec_sec" >/dev/null 2>&1; then
						uci -q set "sqm.$sqm_rec_sec.enabled=$saved_sqm_en"
						uci commit sqm 2>/dev/null || true
					fi
					uci -q delete network.ark_ports.saved_wan1_sqm_enabled 2>/dev/null || true
				fi
			fi
			if is_swconfig; then
				if [ -n "$p_num" ] && [ "$p_num" != "$(ark_board_switch_wan_port)" ]; then
					uci -q set network.ark_ports.wan1_remapped='1'
				else
					uci -q set network.ark_ports.wan1_remapped='0'
					[ "$(uci -q get network.autowan.wan_to_lan)" = "1" ] && {
						uci -q set network.autowan.wan_to_lan='0'
						uci -q delete network.autowan.wan_promoted 2>/dev/null || true
					}
				fi
			else
				if [ -n "$native_wan_dev" ] && [ "$new_phys" != "$native_wan_dev" ]; then
					uci -q set network.ark_ports.wan1_remapped='1'
				else
					uci -q set network.ark_ports.wan1_remapped='0'
					[ "$(uci -q get network.autowan.wan_to_lan)" = "1" ] && {
						uci -q set network.autowan.wan_to_lan='0'
						uci -q delete network.autowan.wan_promoted 2>/dev/null || true
					}
				fi
			fi
		fi

		uci -q set "network.$iface.metric=$metric"
		uci -q set "network.$iface.ip6metric=$metric"
		prev_wan_media="$(ark_wan_get_media "$iface" 2>/dev/null || echo auto)"
		prev_proto_saved="$(uci -q get "network.$iface.proto" 2>/dev/null || true)"
		# WAN-03: preservar DNS/MAC/ONU atuais quando parametro nao foi enviado explicitamente
		if [ "$dns_set" = "0" ]; then
			dns="$(uci -q get "network.$iface.dns" 2>/dev/null || true)"
		fi
		if [ "$macaddr_set" = "0" ]; then
			macaddr="$(uci -q get "network.$iface.macaddr" 2>/dev/null || true)"
		fi
		apply_wan_proto "$iface" "$proto" "$username" "$password" "$ipaddr" "$netmask" "$gateway" "$dns" "$macaddr" "$host_uniq" "$ac" "$service" "$host_uniq_set" "$ac_set" "$service_set" "$peeraddr" "$tunlink" "$ark_wan_media" "$ark_wan_media_set" "$clientid" "$clientid_set" || exit $?
		_is_tun_proto=0
		case "$proto" in dslite|map|464xlat|6rd|6in4) _is_tun_proto=1 ;; esac
		if [ "$_is_tun_proto" = "1" ]; then
			uci -q delete "network.$iface.ipv6" 2>/dev/null || true
			uci -q delete "network.$iface.delegate" 2>/dev/null || true
		elif [ -n "$ipv6" ]; then
			uci -q set "network.$iface.ipv6=$ipv6"
			if [ "$ipv6" = "1" ]; then
				uci -q delete "network.$iface.accept_ra" 2>/dev/null || true
				uci -q delete "network.$iface.send_rs" 2>/dev/null || true
			else
				uci -q set "network.$iface.accept_ra=0"
				uci -q set "network.$iface.send_rs=0"
			fi
		fi
		if [ -n "$delegate" ]; then
			_tun_tl="${tunlink:-$(uci -q get "network.$iface.tunlink" 2>/dev/null || true)}"
			[ -n "$_tun_tl" ] || { [ "$iface" = "wan" ] && _tun_tl="wan6" || _tun_tl="${iface}_6"; }
			if [ "$delegate" = "1" ]; then
				[ "$_is_tun_proto" = "0" ] && uci -q set "network.$iface.delegate=1"
				[ -n "$(uci -q get "network.${_tun_tl}")" ] && uci -q set "network.${_tun_tl}.delegate=1"
				[ -n "$(uci -q get "network.${iface}6")" ] && uci -q set "network.${iface}6.delegate=1"
				[ -n "$(uci -q get "network.${iface}_6")" ] && uci -q set "network.${iface}_6.delegate=1"
				# Exclusividade mutua: apenas uma WAN distribui bloco IPv6 para a LAN por vez
				for other_w in $(uci -q show network 2>/dev/null | grep -E '^network\.wan[0-9_]*=interface' | cut -d. -f2 | cut -d= -f1); do
					case "$other_w" in
						"$iface"|"$_tun_tl"|"${iface}6"|"${iface}_6") ;;
						*)
							uci -q set "network.$other_w.delegate=0"
							;;
					esac
				done
			else
				[ "$_is_tun_proto" = "0" ] && uci -q set "network.$iface.delegate=0"
				[ -n "$(uci -q get "network.${_tun_tl}")" ] && uci -q set "network.${_tun_tl}.delegate=0"
				[ -n "$(uci -q get "network.${iface}6")" ] && uci -q set "network.${iface}6.delegate=0"
				[ -n "$(uci -q get "network.${iface}_6")" ] && uci -q set "network.${iface}_6.delegate=0"
			fi
		fi
		if [ "$plan_dl_set" = "1" ]; then
			uci -q set "network.$iface.ark_plan_dl_kbps=$plan_dl"
		fi
		if [ "$plan_ul_set" = "1" ]; then
			uci -q set "network.$iface.ark_plan_ul_kbps=$plan_ul"
		fi

		zone="$(firewall_wan_zone_section)"
		if [ "$modem_ip_set" = "0" ]; then
			modem_ip="$(uci -q get "network.$iface.modem_ip" 2>/dev/null || true)"
		fi
		apply_wan_modem_access "$iface" "$proto" "$modem_ip" "$effective_dev" || exit $?

		# Atualiza SQM apenas apos validacao bem-sucedida de proto e modem_access
		local sqm_plan_rate_changed=0 _old_sq_dl=0 _old_sq_ul=0 _new_sq_dl=0 _new_sq_ul=0
		sqm_sec="$(sqm_section_for_network "$iface" 2>/dev/null || true)"
		if [ -n "$sqm_sec" ] && uci -q get "sqm.$sqm_sec" >/dev/null 2>&1; then
			_old_sq_dl="$(uci -q get "sqm.$sqm_sec.download" 2>/dev/null || echo 0)"
			_old_sq_ul="$(uci -q get "sqm.$sqm_sec.upload" 2>/dev/null || echo 0)"
			target_sqm_dev="$(sqm_device_for_network "$iface" 2>/dev/null || printf '%s' "$effective_dev")"
			ensure_sqm_section "$sqm_sec" "$target_sqm_dev"
			cur_ov="$(uci -q get "sqm.$sqm_sec.overhead" || echo '')"
			cur_ll="$(uci -q get "sqm.$sqm_sec.linklayer" || echo '')"
			framing_locked="$(uci -q get "sqm.$sqm_sec.ark_framing_locked" 2>/dev/null || echo 0)"
			if [ "$framing_locked" != "1" ] && { \
				{ [ "$ark_wan_media_set" = "1" ] && [ "$ark_wan_media" != "$prev_wan_media" ]; } || \
				[ "$proto" != "$prev_proto_saved" ] || \
				[ -z "$cur_ov" ] || [ "$cur_ov" = "0" ] || [ "$cur_ll" = "none" ]; }; then
				fr_line="$(ark_wan_recommended_framing "$iface")"
				set -- $fr_line
				fr_ll="${1:-ethernet}"; fr_ov="${2:-18}"; fr_mpu="${3:-64}"; fr_kw="${4:-none}"
				_ark_apply_sqm_framing_to_section "$sqm_sec" "$fr_ll" "$fr_ov" "$fr_mpu" "$fr_kw"
				[ "$(uci -q get "sqm.$sqm_sec.enabled" 2>/dev/null || echo 0)" = "1" ] && sqm_plan_rate_changed=1
			fi
			uci commit sqm 2>/dev/null || true
		fi
		if [ "$plan_dl_set" = "1" ] || [ "$plan_ul_set" = "1" ] || [ "$margin_mode_set" = "1" ]; then
			ark_wan_sqm_sync_from_plan "$iface" "$margin_mode"
			if [ -n "$sqm_sec" ] && uci -q get "sqm.$sqm_sec" >/dev/null 2>&1; then
				_new_sq_dl="$(uci -q get "sqm.$sqm_sec.download" 2>/dev/null || echo 0)"
				_new_sq_ul="$(uci -q get "sqm.$sqm_sec.upload" 2>/dev/null || echo 0)"
				if [ "$_old_sq_dl" != "$_new_sq_dl" ] || [ "$_old_sq_ul" != "$_new_sq_ul" ]; then
					[ "$(uci -q get "sqm.$sqm_sec.enabled" 2>/dev/null || echo 0)" = "1" ] && sqm_plan_rate_changed=1
				fi
			fi
		fi

		if [ -n "$zone" ]; then
			firewall_zone_has_network "$zone" "$iface" || uci -q add_list "firewall.$zone.network=$iface"
			if [ "$proto" = "dslite" ]; then
				local _ds_tl
				_ds_tl="$(uci -q get "network.$iface.tunlink" 2>/dev/null || echo wan6)"
				[ -n "$_ds_tl" ] && { firewall_zone_has_network "$zone" "$_ds_tl" || uci -q add_list "firewall.$zone.network=$_ds_tl"; }
			fi
			uci commit firewall
		fi
		[ -f /etc/config/mwan3 ] && {
			ensure_mwan3_ark_config
			uci commit mwan3
		}
		if [ "$vlan_specified" = "1" ] || [ "$old_phys" != "$new_phys" ]; then
			ark_cleanup_wan_vlan_device "$iface" "$old_vlan_dev" "$effective_dev" "$prev_ark_vlan_created" "$prev_ark_vlan" "$prev_phys_raw"
		fi
		uci commit network
		_tun_ppe_off=0
		if ark_has_tunnel_wan; then
			cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
			cur_fo_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
			if [ "$cur_fo" = "1" ] || [ "$cur_fo_hw" = "1" ]; then
				touch "${ARK_ROOT}/etc/config/equipe_perf" 2>/dev/null || true
				if [ -z "$(uci -q get equipe_perf.tunnel_offload_snapshot 2>/dev/null || true)" ]; then
					uci -q set equipe_perf.tunnel_offload_snapshot=state
					uci -q set "equipe_perf.tunnel_offload_snapshot.saved_flow_offloading=$cur_fo"
					uci -q set "equipe_perf.tunnel_offload_snapshot.saved_flow_offloading_hw=$cur_fo_hw"
					uci commit equipe_perf 2>/dev/null || true
				fi
				uci -q set firewall.@defaults[0].flow_offloading=0
				uci -q set firewall.@defaults[0].flow_offloading_hw=0
				uci commit firewall 2>/dev/null || true
				_tun_ppe_off=1
			fi
		elif [ -n "$(uci -q get equipe_perf.tunnel_offload_snapshot 2>/dev/null || true)" ]; then
			saved_fo="$(uci -q get equipe_perf.tunnel_offload_snapshot.saved_flow_offloading 2>/dev/null || echo 0)"
			saved_fo_hw="$(uci -q get equipe_perf.tunnel_offload_snapshot.saved_flow_offloading_hw 2>/dev/null || echo 0)"
			_tun_restore_ok=0
			_tun_user_off=0
			_tun_sqm_on=0
			[ "$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" = "1" ] && _tun_user_off=1
			uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && _tun_sqm_on=1
			if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
				ark_can_restore_fw4_offload && _tun_restore_ok=1
			else
				_tun_restore_ok=1
				[ "$_tun_user_off" = "1" ] && _tun_restore_ok=0
				[ "$_tun_sqm_on" = "1" ] && _tun_restore_ok=0
				{ command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; } && _tun_restore_ok=0
				case "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" in 1|2) _tun_restore_ok=0 ;; esac
				{ command -v ark_einat_configured >/dev/null 2>&1 && ark_einat_configured; } && _tun_restore_ok=0
				case "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" in ipv6_only|ipv6_clat) _tun_restore_ok=0 ;; esac
				{ command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running 2>/dev/null; } && _tun_restore_ok=0
				{ command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; } && _tun_restore_ok=0
			fi
			if [ "$_tun_restore_ok" = "1" ]; then
				if [ "$saved_fo" = "1" ]; then
					uci -q set firewall.@defaults[0].flow_offloading=1
					if [ "$saved_fo_hw" = "1" ] && command -v ark_has_ppe_offload >/dev/null 2>&1 && ark_has_ppe_offload; then
						uci -q set firewall.@defaults[0].flow_offloading_hw=1
					else
						uci -q set firewall.@defaults[0].flow_offloading_hw=0
					fi
					uci commit firewall 2>/dev/null || true
					_tun_ppe_off=1
				fi
				uci -q delete equipe_perf.tunnel_offload_snapshot 2>/dev/null || true
				uci commit equipe_perf 2>/dev/null || true
			elif [ "$_tun_user_off" = "1" ] || [ "$saved_fo" != "1" ]; then
				uci -q delete equipe_perf.tunnel_offload_snapshot 2>/dev/null || true
				uci commit equipe_perf 2>/dev/null || true
			elif [ "$_tun_sqm_on" = "1" ] && [ -z "$(uci -q get sqm.ark_offload_snapshot 2>/dev/null || true)" ]; then
				# WAN-19: migra snapshot para sqm.ark_offload_snapshot (AL-ARK-017) se SQM bloqueou restauracao imediata
				uci -q set sqm.ark_offload_snapshot=state
				uci -q set sqm.ark_offload_snapshot.enabled='0'
				uci -q set "sqm.ark_offload_snapshot.saved_flow_offloading=$saved_fo"
				uci -q set "sqm.ark_offload_snapshot.saved_flow_offloading_hw=$saved_fo_hw"
				uci -q set sqm.ark_offload_snapshot.saved_ecm_ipv4='__unset__'
				uci -q set sqm.ark_offload_snapshot.saved_ecm_ipv6='__unset__'
				uci -q set sqm.ark_offload_snapshot.ready='1'
				uci commit sqm 2>/dev/null || true
			fi
		elif [ "$(uci -q get equipe_dashboard.main.ootb_offload_deferred 2>/dev/null || echo 0)" = "1" ]; then
			[ -f "${ARK_LIB_DIR}/hw-tune.sh" ] && ! command -v ark_hw_maybe_enable_ootb_offload >/dev/null 2>&1 && . "${ARK_LIB_DIR}/hw-tune.sh" 2>/dev/null || true
			command -v ark_hw_maybe_enable_ootb_offload >/dev/null 2>&1 && ark_hw_maybe_enable_ootb_offload || true
		fi
		rm -f "${ARK_ROOT}/tmp/ark-hw-cache.json" "${ARK_ROOT}/tmp/ark-hw-cache.ts" "${ARK_ROOT}/tmp/ark-hw-static-v3.json" "${ARK_ROOT}/tmp/ark-features.cache" 2>/dev/null || true
		/etc/init.d/network reload >/dev/null 2>&1 || true
		if [ -n "$ARK_CLEANED_VLAN_DEV" ] && [ -z "${ARK_ROOT:-}" ] && [ -e "/sys/class/net/$ARK_CLEANED_VLAN_DEV" ]; then
			ip link del "$ARK_CLEANED_VLAN_DEV" 2>/dev/null || true
		fi
		if [ -z "${ARK_ROOT:-}" ] && { [ "$old_phys" != "$new_phys" ] || [ "$prev_dev" != "$effective_dev" ]; } && command -v ark_sqm_purge_dev_runtime >/dev/null 2>&1; then
			[ -n "$old_phys" ] && [ "$old_phys" != "$new_phys" ] && ark_sqm_purge_dev_runtime "$old_phys"
			if [ -n "$prev_dev" ] && [ "$prev_dev" != "$old_phys" ] && [ "$prev_dev" != "$effective_dev" ]; then
				ark_sqm_purge_dev_runtime "$prev_dev"
			fi
			command -v ark_sync_lan_selective_offload >/dev/null 2>&1 && ark_sync_lan_selective_offload || true
		fi
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
		if [ "$_tun_ppe_off" = "1" ] || ark_has_tunnel_wan; then
			[ -f "${ARK_LIB_DIR}/hw-tune.sh" ] && . "${ARK_LIB_DIR}/hw-tune.sh" 2>/dev/null || true
			command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		fi
		if [ "$sqm_plan_rate_changed" = "1" ]; then
			command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload >/dev/null 2>&1 || true
		fi
		if [ -z "${ARK_ROOT:-}" ]; then
			local _need_hw_tune=0 _need_sqm_rst=0
			[ "$sqm_plan_rate_changed" = "1" ] && _need_sqm_rst=1
			if [ "$old_phys" != "$new_phys" ] || [ "$prev_dev" != "$effective_dev" ] || [ "$wan1_was_disabled" = "1" ]; then
				_need_hw_tune=1
				_need_sqm_rst=1
			fi
			if [ "$_need_sqm_rst" = "1" ] || [ "$_need_hw_tune" = "1" ]; then
				(
					if [ "$_need_sqm_rst" = "1" ]; then
						if command -v ark_sqm_restart_with_accel >/dev/null 2>&1; then
							ark_sqm_restart_with_accel >/dev/null 2>&1 || true
						elif [ -x /etc/init.d/sqm ]; then
							/etc/init.d/sqm restart >/dev/null 2>&1 || true
							command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq >/dev/null 2>&1 || true
						fi
					fi
					if [ "$_need_hw_tune" = "1" ]; then
						/usr/sbin/equipe-dashboard-control system-hardware-auto-tune >/dev/null 2>&1 || true
					fi
				) </dev/null >/dev/null 2>&1 &
			fi
		elif [ "$sqm_plan_rate_changed" = "1" ]; then
			command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq >/dev/null 2>&1 || true
		fi
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		starlink_setup_policy_routing >/dev/null 2>&1 || true
		echo ok
		;;
	lan-status)
		lan_status_fast
		;;
	lan-igmp-toggle)
		shift
		val="$1"
		if [ -z "$val" ]; then
			cur="$(uci -q get network.lan.igmp_snooping || echo 0)"
			[ "$cur" = "1" ] && val=0 || val=1
		fi
		case "$val" in
			1|true|on|enable) val=1 ;;
			*) val=0 ;;
		esac
		uci -q set "network.lan.igmp_snooping=$val"
		uci -q set "network.lan.multicast_querier=$val"
		dev_name="$(uci -q get network.lan.device || echo 'br-lan')"
		[ -n "$dev_name" ] || dev_name="br-lan"
		# WAN-20 / SYS-17: suporta secoes config device nomeadas e anonimas
		for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "network.$s.name")" = "$dev_name" ]; then
				uci -q set "network.$s.igmp_snooping=$val"
			fi
		done
		uci commit network 2>/dev/null || true
		if [ -f /sys/class/net/br-lan/bridge/multicast_snooping ]; then
			echo "$val" > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
			[ -f /sys/class/net/br-lan/bridge/multicast_querier ] && echo "$val" > /sys/class/net/br-lan/bridge/multicast_querier 2>/dev/null || true
		fi
		# WAN-20 / SYS-17: multicast_to_unicast=1 apenas em VAPs mode='ap' da rede lan em 5G/6G, com snapshot saved_multicast_to_unicast_*
		local _w_igmp_dirty=0 _eq_igmp_dirty=0 _w_mode _w_net _w_sk _cur_m2u _sv_m2u w_sec _w_dev _w_band _w_ch _is_2g
		for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			case "$w_sec" in *guest*) continue ;; esac
			_w_mode="$(uci -q get "wireless.$w_sec.mode" 2>/dev/null || echo ap)"
			[ "$_w_mode" = "ap" ] || continue
			_w_net="$(uci -q get "wireless.$w_sec.network" 2>/dev/null || echo lan)"
			[ -z "$_w_net" ] || [ "$_w_net" = "lan" ] || continue
			_w_sk="$(printf '%s' "$w_sec" | sed 's/[^A-Za-z0-9_]/_/g')"
			if [ "$val" = "1" ]; then
				if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_multicast_to_unicast_${_w_sk}" 2>/dev/null || true)" ]; then
					_cur_m2u="$(uci -q get "wireless.$w_sec.multicast_to_unicast" 2>/dev/null || true)"
					uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
					uci -q set "equipe_dashboard.wifi.saved_multicast_to_unicast_${_w_sk}=${_cur_m2u:-__unset__}"
					_eq_igmp_dirty=1
				fi
				_w_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || true)"
				_w_band="$( [ -n "$_w_dev" ] && uci -q get "wireless.${_w_dev}.band" 2>/dev/null || true )"
				_w_ch="$( [ -n "$_w_dev" ] && uci -q get "wireless.${_w_dev}.channel" 2>/dev/null || true )"
				_is_2g=0
				if [ "$_w_band" = "2g" ]; then
					_is_2g=1
				elif [ -z "$_w_band" ] && printf '%s' "$_w_ch" | grep -Eq '^[0-9]+$' && [ "$_w_ch" -le 14 ]; then
					_is_2g=1
				fi
				if [ "$_is_2g" = "1" ]; then
					uci -q set "wireless.$w_sec.multicast_to_unicast=0"
				else
					uci -q set "wireless.$w_sec.multicast_to_unicast=1"
				fi
			else
				_sv_m2u="$(uci -q get "equipe_dashboard.wifi.saved_multicast_to_unicast_${_w_sk}" 2>/dev/null || true)"
				if [ -n "$_sv_m2u" ]; then
					if [ "$_sv_m2u" = "__unset__" ]; then
						uci -q delete "wireless.$w_sec.multicast_to_unicast" 2>/dev/null || true
					else
						uci -q set "wireless.$w_sec.multicast_to_unicast=$_sv_m2u"
					fi
					uci -q delete "equipe_dashboard.wifi.saved_multicast_to_unicast_${_w_sk}" 2>/dev/null || true
					_eq_igmp_dirty=1
				else
					uci -q delete "wireless.$w_sec.multicast_to_unicast" 2>/dev/null || true
				fi
			fi
			_w_igmp_dirty=1
		done
		[ "$_eq_igmp_dirty" = "1" ] && uci commit equipe_dashboard 2>/dev/null || true
		if [ "$_w_igmp_dirty" = "1" ]; then
			uci commit wireless 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && (wifi reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		fi
		rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
		printf '{"success":true,"igmp_snooping":%s}\n' "$val"
		;;
	lan-save)
		mode='manual'; router_ip=''; start_ip=''; end_ip=''; netmask='255.255.255.0'; dns=''; dhcp_enabled=''; igmp_snooping=''
		shift
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				mode) case "$value" in preset192|preset10|manual) mode="$value" ;; *) echo 'Modo LAN invalido' >&2; exit 2 ;; esac ;;
				router_ip) router_ip="$value" ;;
				start_ip) start_ip="$value" ;;
				end_ip) end_ip="$value" ;;
				netmask) netmask="$value" ;;
				dns) dns="$(printf '%s' "$value" | tr ',' ' ')" ;;
				dhcp_enabled) case "$value" in 1|true|yes) dhcp_enabled='1' ;; 0|false|no) dhcp_enabled='0' ;; esac ;;
				igmp_snooping) case "$value" in 1|true|yes) igmp_snooping='1' ;; 0|false|no) igmp_snooping='0' ;; esac ;;
				*) echo "Campo LAN invalido: $key" >&2; exit 2 ;;
			esac
		done
		case "$mode" in
			preset192)
				[ -n "$router_ip" ] || router_ip='192.168.1.1'
				[ -n "$start_ip" ] || start_ip='192.168.1.10'
				[ -n "$end_ip" ] || end_ip='192.168.1.254'
				;;
			preset10)
				[ -n "$router_ip" ] || router_ip='10.0.0.1'
				[ -n "$start_ip" ] || start_ip='10.0.0.10'
				[ -n "$end_ip" ] || end_ip='10.0.0.254'
				;;
		esac
		# WAN-20: quando dhcp_enabled=0 (ex.: AP/HUB), pular validacao de faixa DHCP para nao bloquear troca de IP
		_lan_dhcp_range_ok=0
		if [ "$dhcp_enabled" = "0" ]; then
			valid_ipv4 "$router_ip" && valid_ipv4 "$netmask" || { echo 'Use IP e mascara IPv4 validos para a LAN.' >&2; exit 2; }
			if [ -n "$start_ip" ] && [ -n "$end_ip" ] && valid_lan_dhcp_range "$router_ip" "$netmask" "$start_ip" "$end_ip" 2>/dev/null; then
				_lan_dhcp_range_ok=1
			fi
		else
			valid_lan_dhcp_range "$router_ip" "$netmask" "$start_ip" "$end_ip" || { echo 'Use IPs validos na mesma rede /24. O DHCP deve comecar antes de terminar e nao pode incluir o IP do roteador.' >&2; exit 2; }
			_lan_dhcp_range_ok=1
		fi
		validate_dns_list "$dns" || { echo 'DNS DHCP invalido. Use ate 3 enderecos IPv4 validos ou deixe vazio para nao enviar DNS fixo.' >&2; exit 2; }
		if [ -n "$(uci -q get network.guest.ipaddr)" ] && [ "$(ipv4_prefix24 "$(uci -q get network.guest.ipaddr)")" = "$(ipv4_prefix24 "$router_ip")" ]; then
			echo 'A LAN principal nao pode usar a mesma rede da visitante.' >&2
			exit 2
		fi
		for iface_check in wan wan2 wan_modem wan2_modem; do
			other_ip="$(uci -q get "network.$iface_check.ipaddr" || true)"
			if [ -n "$other_ip" ] && [ "$(ipv4_prefix24 "$other_ip")" = "$(ipv4_prefix24 "$router_ip")" ]; then
				echo "A rede LAN ($router_ip) nao pode usar a mesma faixa da interface $iface_check ($other_ip)." >&2
				exit 2
			fi
		done
		ez_backup >/dev/null || { echo 'Falha ao criar backup antes da alteracao da LAN' >&2; exit 3; }
		if [ "$_lan_dhcp_range_ok" = "1" ]; then
			start_host="$(ipv4_host "$start_ip")"; end_host="$(ipv4_host "$end_ip")"; limit=$((end_host - start_host + 1))
		fi
		old_ip="$(uci -q get network.lan.ipaddr || true)"
		if [ -n "$old_ip" ] && [ "$old_ip" != "$router_ip" ]; then
			new_dns=""
			for s in $dns; do
				if [ "$s" = "$old_ip" ]; then
					new_dns="${new_dns:+${new_dns} }$router_ip"
				else
					new_dns="${new_dns:+${new_dns} }$s"
				fi
			done
			dns="$new_dns"
		fi
		uci -q set network.lan.ipaddr="$router_ip"
		uci -q set network.lan.netmask="$netmask"
		if [ -n "$igmp_snooping" ]; then
			uci -q set network.lan.igmp_snooping="$igmp_snooping"
			uci -q set network.lan.multicast_querier="$igmp_snooping"
			for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get "network.$s.name")" = "br-lan" ]; then
					uci -q set "network.$s.igmp_snooping=$igmp_snooping"
				fi
			done
			if [ -f /sys/class/net/br-lan/bridge/multicast_snooping ]; then
				echo "$igmp_snooping" > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
				echo "$igmp_snooping" > /sys/class/net/br-lan/bridge/multicast_querier 2>/dev/null || true
			fi
		fi
		cur_leasetime="$(uci -q get dhcp.lan.leasetime 2>/dev/null || echo 12h)"
		uci -q set dhcp.lan=dhcp
		uci -q set dhcp.lan.interface=lan
		if [ "$_lan_dhcp_range_ok" = "1" ]; then
			uci -q set dhcp.lan.start="$start_host"
			uci -q set dhcp.lan.limit="$limit"
		fi
		uci -q set dhcp.lan.leasetime="${DHCP_LEASETIME:-$cur_leasetime}"
		if [ "$dhcp_enabled" = "0" ]; then
			uci -q set dhcp.lan.ignore='1'
			uci -q delete dhcp.lan.force
		else
			uci -q delete dhcp.lan.ignore
			uci -q set dhcp.lan.force='1'
		fi
		if [ -z "$dns" ] && [ "$(uci -q get dhcp.@dnsmasq[0].allservers)" = 1 ]; then
			apply_lan_dhcp_dns "$router_ip"
		else
			apply_lan_dhcp_dns "$dns"
		fi
		bind_uhttpd_to_lan_ip "$router_ip" || { echo 'Falha ao ajustar uHTTPd para o novo IP LAN' >&2; exit 3; }
		sanitize_dhcp_hostnames
		uci commit network
		uci commit dhcp
		rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
		(sleep 2; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true; /etc/init.d/network reload >/dev/null 2>&1 || true; ark_invalidate_caches; /etc/init.d/uhttpd restart >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		printf '{"old_ip":"%s","new_ip":"%s","url":"http://%s/cgi-bin/luci/admin/equipe-dashboard"}\n' "$(json_escape "$old_ip")" "$(json_escape "$router_ip")" "$(json_escape "$router_ip")"
		;;
	mwan)
		device_mode=0
		uci -q set equipe_dashboard.mwan=config
		case "$2" in
			balanced_devices|balanced_device|devices)
				policy='wan_then_wan2'
				device_mode=1
				uci -q set equipe_dashboard.mwan.mode=balanced_devices
				;;
			failover|wan_then_wan2)
				policy='wan_then_wan2'
				uci -q set equipe_dashboard.mwan.mode=failover
				;;
			failover_wan2|wan2_then_wan)
				policy='wan2_then_wan'
				uci -q set equipe_dashboard.mwan.mode=failover_wan2
				;;
			balanced)
				policy='balanced'
				uci -q set equipe_dashboard.mwan.mode=balanced
				;;
			wan1|wan)
				policy='wan_only'
				uci -q set equipe_dashboard.mwan.mode=wan1
				;;
			wan2)
				policy='wan2_only'
				uci -q set equipe_dashboard.mwan.mode=wan2
				;;
			wan3)
				policy='wan3_only'
				uci -q set equipe_dashboard.mwan.mode=wan3
				;;
			wan4)
				policy='wan4_only'
				uci -q set equipe_dashboard.mwan.mode=wan4
				;;
			wan[0-9]*)
				policy="${2}_only"
				uci -q set equipe_dashboard.mwan.mode="$2"
				;;
			*) echo 'Modo invalido' >&2; exit 2 ;;
		esac
		uci commit equipe_dashboard
		ensure_mwan3_ark_config
		if [ "$device_mode" = "1" ]; then
			uci -q set mwan3.dev_pool1.enabled=1
			uci -q set mwan3.dev_pool2.enabled=1
		else
			uci -q delete mwan3.dev_pool1
			uci -q delete mwan3.dev_pool2
		fi
		uci -q set mwan3.dns_udp.use_policy="$policy"
		uci -q set mwan3.dns_udp.sticky=0
		uci -q set mwan3.dns_tcp.use_policy="$policy"
		uci -q set mwan3.dns_tcp.sticky=0
		uci -q set mwan3.wireguard_udp.use_policy="$policy"
		uci -q set mwan3.wireguard_udp.sticky=0
		uci -q set mwan3.ssh.use_policy="$policy"
		uci -q set mwan3.whatsapp_tcp.use_policy="$policy"
		uci -q set mwan3.whatsapp_udp.use_policy="$policy"
		uci -q set mwan3.https.use_policy="$policy"
		uci -q set mwan3.https_quic.use_policy="$policy"
		uci -q set mwan3.http.use_policy="$policy"
		uci -q set mwan3.iot_alexa_mqtt.use_policy="$policy"
		for r in safe_iot safe_voip_udp safe_voip_tcp safe_gaming_udp safe_gaming_tcp safe_remote_tcp safe_remote_udp; do
			uci -q set "mwan3.$r.use_policy=$policy"
		done
		for r in $(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^safe_'); do
			uci -q set "mwan3.$r.use_policy=$policy"
		done
		uci -q set mwan3.default_rule_v4.use_policy="$policy"
		mwan3_reorder_rules
		uci commit mwan3
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		echo "$2"
		;;
	mwan-rule-add)
		shift
		r_name=''; r_ip=''; r_proto='tcp udp'; r_pstart=''; r_pend=''; r_policy='balanced'
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				name) r_name="$value" ;;
				src_ip) r_ip="$value" ;;
				proto) r_proto="$value" ;;
				port_start) r_pstart="$value" ;;
				port_end) r_pend="$value" ;;
				policy) r_policy="$value" ;;
			esac
		done
		# Validacao estrita backend antes de mutar mwan3 (L3-P0-206)
		[ -n "$r_name" ] && valid_plain "$r_name" 64 || { echo 'Nome da regra obrigatorio ou invalido' >&2; exit 2; }
		[ -z "$r_ip" ] || valid_cidr4_or_ipv4 "$r_ip" || { echo 'IP/CIDR de origem invalido' >&2; exit 2; }
		case "$r_proto" in
			tcp|udp|all|'tcp udp'|both|'') ;;
			*) echo 'Protocolo da regra invalido' >&2; exit 2 ;;
		esac
		[ -z "$r_pstart" ] || valid_uint_range "$r_pstart" 1 65535 || { echo 'Porta inicial invalida (1..65535)' >&2; exit 2; }
		[ -z "$r_pend" ] || valid_uint_range "$r_pend" 1 65535 || { echo 'Porta final invalida (1..65535)' >&2; exit 2; }
		if [ -n "$r_pstart" ] && [ -n "$r_pend" ] && [ "$r_pend" -lt "$r_pstart" ] 2>/dev/null; then
			echo 'Porta final deve ser maior ou igual a porta inicial' >&2
			exit 2
		fi
		if [ -z "$r_pstart" ] && [ -n "$r_pend" ]; then
			echo 'Porta inicial obrigatoria quando porta final for informada' >&2
			exit 2
		fi
		case "$r_policy" in
			default|unreachable|blackhole) ;;
			*)
				printf '%s' "$r_policy" | grep -Eq '^[A-Za-z0-9_]{1,15}$' || { echo 'Politica mwan3 invalida' >&2; exit 2; }
				[ "$(uci -q get "mwan3.$r_policy" 2>/dev/null || true)" = "policy" ] || { echo 'Politica mwan3 nao encontrada' >&2; exit 2; }
				;;
		esac

		raw_slug="$(printf '%s' "$r_name" | tr -c 'a-zA-Z0-9' '_' | tr 'A-Z' 'a-z' | sed 's/^_*//; s/_*$//' | cut -c1-8)"
		[ -n "$raw_slug" ] || raw_slug="$(date +%s | cut -c5-10)"
		sec_base="pbr_${raw_slug}"
		# Evita colisao silenciosa de slug de 8 chars mantendo <= 13 chars (+ _t/_u <= 15 chars do mwan3)
		if [ -n "$(uci -q get "mwan3.$sec_base" 2>/dev/null)$(uci -q get "mwan3.${sec_base}_t" 2>/dev/null)$(uci -q get "mwan3.${sec_base}_u" 2>/dev/null)" ]; then
			_slug_i=2
			_slug_short="$(printf '%s' "$raw_slug" | cut -c1-5)"
			[ -n "$_slug_short" ] || _slug_short="r"
			while [ "$_slug_i" -lt 999 ]; do
				_cand_base="pbr_${_slug_short}_${_slug_i}"
				if [ -z "$(uci -q get "mwan3.$_cand_base" 2>/dev/null)$(uci -q get "mwan3.${_cand_base}_t" 2>/dev/null)$(uci -q get "mwan3.${_cand_base}_u" 2>/dev/null)" ]; then
					sec_base="$_cand_base"
					break
				fi
				_slug_i=$((_slug_i + 1))
			done
		fi

		port_spec=""
		if [ -n "$r_pstart" ] && [ -n "$r_pend" ] && [ "$r_pend" -gt "$r_pstart" ] 2>/dev/null; then
			port_spec="$r_pstart:$r_pend"
		elif [ -n "$r_pstart" ]; then
			port_spec="$r_pstart"
		fi

		if [ -n "$port_spec" ]; then
			case "$r_proto" in
				tcp)
					_ark_write_mwan_pbr_rule "$sec_base" "tcp" "$r_name" "$r_policy" "$r_ip" "$port_spec"
					;;
				udp)
					_ark_write_mwan_pbr_rule "$sec_base" "udp" "$r_name" "$r_policy" "$r_ip" "$port_spec"
					;;
				*)
					_ark_write_mwan_pbr_rule "${sec_base}_t" "tcp" "$r_name" "$r_policy" "$r_ip" "$port_spec"
					_ark_write_mwan_pbr_rule "${sec_base}_u" "udp" "$r_name" "$r_policy" "$r_ip" "$port_spec"
					;;
			esac
		else
			case "$r_proto" in
				tcp) _ark_write_mwan_pbr_rule "$sec_base" "tcp" "$r_name" "$r_policy" "$r_ip" "$port_spec" ;;
				udp) _ark_write_mwan_pbr_rule "$sec_base" "udp" "$r_name" "$r_policy" "$r_ip" "$port_spec" ;;
				*) _ark_write_mwan_pbr_rule "$sec_base" "all" "$r_name" "$r_policy" "$r_ip" "$port_spec" ;;
			esac
		fi

		mwan3_reorder_rules
		uci commit mwan3
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		printf '{"status":"ok","id":"%s"}\n' "$sec_base"
		;;
	mwan-rule-delete)
		sec_id="$2"
		[ -n "$sec_id" ] || { echo 'ID da regra obrigatorio' >&2; exit 2; }
		base_id="$(printf '%s' "$sec_id" | sed 's/_[tu]$//')"
		uci -q delete "mwan3.$sec_id"
		uci -q delete "mwan3.$base_id"
		uci -q delete "mwan3.${base_id}_t"
		uci -q delete "mwan3.${base_id}_u"
		mwan3_reorder_rules
		uci commit mwan3
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	mwan-rule-toggle)
		sec_id="$2"
		state="${3:-1}"
		[ -n "$sec_id" ] || { echo 'ID da regra obrigatorio' >&2; exit 2; }
		printf '%s' "$sec_id" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'ID da regra invalido' >&2; exit 2; }
		case "$state" in 0|1) ;; *) echo 'Estado da regra invalido (0 ou 1)' >&2; exit 2 ;; esac
		base_id="$(printf '%s' "$sec_id" | sed 's/_[tu]$//')"
		# mwan3 upstream ignora option enabled em config rule; desativacao real remove use_policy preservando em saved_use_policy (L3-P0-205)
		_toggled_seen=""
		for _sid in "$sec_id" "$base_id" "${base_id}_t" "${base_id}_u"; do
			case " $_toggled_seen " in *" $_sid "*) continue ;; esac
			_toggled_seen="$_toggled_seen $_sid"
			[ "$(uci -q get "mwan3.$_sid" 2>/dev/null || true)" = "rule" ] || continue
			if [ "$state" = "0" ]; then
				_cur_pol="$(uci -q get "mwan3.$_sid.use_policy" 2>/dev/null || true)"
				[ -n "$_cur_pol" ] && uci -q set "mwan3.$_sid.saved_use_policy=$_cur_pol"
				uci -q delete "mwan3.$_sid.use_policy" 2>/dev/null || true
				uci -q set "mwan3.$_sid.enabled=0"
			else
				_cur_pol="$(uci -q get "mwan3.$_sid.use_policy" 2>/dev/null || true)"
				_sv_pol="$(uci -q get "mwan3.$_sid.saved_use_policy" 2>/dev/null || true)"
				if [ -z "$_cur_pol" ] && [ -n "$_sv_pol" ]; then
					uci -q set "mwan3.$_sid.use_policy=$_sv_pol"
				fi
				uci -q delete "mwan3.$_sid.saved_use_policy" 2>/dev/null || true
				uci -q set "mwan3.$_sid.enabled=1"
			fi
		done
		uci commit mwan3
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	mwan-torrent-toggle)
		state="${2:-1}"
		ports="${3:-}"
		target_ip="${4:-}"
		if [ "$state" = "1" ]; then
			if [ -z "$ports" ]; then
				ports="$(uci -q get mwan3.globals.torrent_ports || uci -q get mwan3.tor_dst_tcp.dest_port || printf '1024:8079,8081:8442,8444:65535')"
			fi
			[ -n "$ports" ] || ports="1024:8079,8081:8442,8444:65535"

			# Sanitizar portas (apenas digitos, virgulas e dois-pontos)
			ports="$(printf '%s' "$ports" | tr -cd '0-9,:-')"
			ports="$(printf '%s' "$ports" | tr '-' ':')"

			# Se target_ip nao foi informado na chamada, tentar recuperar do uci existente
			if [ -z "$target_ip" ]; then
				target_ip="$(uci -q get mwan3.globals.torrent_ip || uci -q get mwan3.tor_dst_tcp.src_ip || printf '0.0.0.0')"
			fi
			# Sanitizar e validar target_ip
			target_ip="$(printf '%s' "$target_ip" | tr -cd '0-9./')"
			[ -n "$target_ip" ] || target_ip="0.0.0.0"
			if [ "$target_ip" != "0.0.0.0" ] && [ "$target_ip" != "0.0.0.0/0" ]; then
				valid_cidr4_or_ipv4 "$target_ip" || { echo 'IP/CIDR de destino torrent invalido' >&2; exit 2; }
			fi

			[ -n "$(uci -q get mwan3.globals)" ] || uci -q set mwan3.globals=globals
			uci -q set "mwan3.globals.torrent_ports=$ports"
			uci -q set "mwan3.globals.torrent_ip=$target_ip"

			# Se toda a rede (0.0.0.0) em modo amplo, as portas de escuta de entrada (src_port) sao 51413,6881:6999
			# evitando capturar portas efemeras (>1024) de outros clientes na LAN
			src_ports="$ports"
			if [ "$target_ip" = "0.0.0.0" ] || [ "$target_ip" = "0.0.0.0/0" ]; then
				case "$ports" in
					*1024*65535*) src_ports="51413,6881:6999" ;;
				esac
			fi

			uci -q set mwan3.tor_src_tcp=rule
			uci -q set mwan3.tor_src_tcp.family=ipv4
			uci -q set mwan3.tor_src_tcp.proto=tcp
			uci -q set "mwan3.tor_src_tcp.src_port=$src_ports"
			uci -q set mwan3.tor_src_tcp.use_policy=balanced
			uci -q delete mwan3.tor_src_tcp.saved_use_policy 2>/dev/null || true
			uci -q set mwan3.tor_src_tcp.sticky=0
			uci -q set mwan3.tor_src_tcp.enabled=1

			uci -q set mwan3.tor_src_udp=rule
			uci -q set mwan3.tor_src_udp.family=ipv4
			uci -q set mwan3.tor_src_udp.proto=udp
			uci -q set "mwan3.tor_src_udp.src_port=$src_ports"
			uci -q set mwan3.tor_src_udp.use_policy=balanced
			uci -q delete mwan3.tor_src_udp.saved_use_policy 2>/dev/null || true
			uci -q set mwan3.tor_src_udp.sticky=0
			uci -q set mwan3.tor_src_udp.enabled=1

			uci -q set mwan3.tor_dst_tcp=rule
			uci -q set mwan3.tor_dst_tcp.family=ipv4
			uci -q set mwan3.tor_dst_tcp.proto=tcp
			uci -q set "mwan3.tor_dst_tcp.dest_port=$ports"
			uci -q set mwan3.tor_dst_tcp.use_policy=balanced
			uci -q delete mwan3.tor_dst_tcp.saved_use_policy 2>/dev/null || true
			uci -q set mwan3.tor_dst_tcp.sticky=0
			uci -q set mwan3.tor_dst_tcp.enabled=1

			uci -q set mwan3.tor_dst_udp=rule
			uci -q set mwan3.tor_dst_udp.family=ipv4
			uci -q set mwan3.tor_dst_udp.proto=udp
			uci -q set "mwan3.tor_dst_udp.dest_port=$ports"
			uci -q set mwan3.tor_dst_udp.use_policy=balanced
			uci -q delete mwan3.tor_dst_udp.saved_use_policy 2>/dev/null || true
			uci -q set mwan3.tor_dst_udp.sticky=0
			uci -q set mwan3.tor_dst_udp.enabled=1

			if [ "$target_ip" = "0.0.0.0" ] || [ "$target_ip" = "0.0.0.0/0" ]; then
				uci -q delete mwan3.tor_src_tcp.src_ip 2>/dev/null || true
				uci -q delete mwan3.tor_src_udp.src_ip 2>/dev/null || true
				uci -q delete mwan3.tor_dst_tcp.src_ip 2>/dev/null || true
				uci -q delete mwan3.tor_dst_udp.src_ip 2>/dev/null || true
			else
				uci -q set "mwan3.tor_src_tcp.src_ip=$target_ip"
				uci -q set "mwan3.tor_src_udp.src_ip=$target_ip"
				uci -q set "mwan3.tor_dst_tcp.src_ip=$target_ip"
				uci -q set "mwan3.tor_dst_udp.src_ip=$target_ip"
			fi

			uci -q delete mwan3.torrent_rule
			uci -q delete mwan3.torrent_dest_rule
		else
			# mwan3 upstream ignora enabled=0 em config rule: remover use_policy desativa efetivamente no kernel (L3-P0-205)
			for _tr in tor_src_tcp tor_src_udp tor_dst_tcp tor_dst_udp; do
				if [ "$(uci -q get "mwan3.$_tr" 2>/dev/null || true)" = "rule" ]; then
					_cur_tr_pol="$(uci -q get "mwan3.$_tr.use_policy" 2>/dev/null || true)"
					[ -n "$_cur_tr_pol" ] && uci -q set "mwan3.$_tr.saved_use_policy=$_cur_tr_pol"
					uci -q delete "mwan3.$_tr.use_policy" 2>/dev/null || true
					uci -q set "mwan3.$_tr.enabled=0"
				fi
			done
			uci -q delete mwan3.torrent_rule
			uci -q delete mwan3.torrent_dest_rule
		fi
		mwan3_reorder_rules
		uci commit mwan3
		mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	mwan3-toggle)
		mwan3_toggle "$2"
		;;
	mwan3-ensure|ensure_mwan3_ark_config)
		ensure_mwan3_ark_config
		echo ok
		;;
	autowan-toggle)
		state="${2:-0}"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			mkdir -p /etc/ark-router
			if [ ! -f /etc/ark-router/autowan-baseline.uci ]; then
				uci export network > /etc/ark-router/autowan-baseline.uci 2>/dev/null || true
			fi
			if is_swconfig; then
				v1_sec="$(find_switch_vlan 1)"
				if [ -n "$v1_sec" ] && [ -z "$(uci -q get network.autowan.saved_v1_ports)" ]; then
					orig_v1="$(uci -q get "network.$v1_sec.ports" || true)"
					[ -n "$orig_v1" ] && uci -q set "network.autowan.saved_v1_ports=$orig_v1"
				fi
			fi
			cur_policy="$(uci -q get network.autowan.policy || true)"
			uci -q set network.autowan=config
			[ -n "$cur_policy" ] && [ -z "$(uci -q get network.autowan.saved_policy)" ] && uci -q set "network.autowan.saved_policy=$cur_policy"
			if [ -z "$(uci -q get network.autowan.saved_mwan_mode 2>/dev/null || true)" ]; then
				local _cur_mm
				_cur_mm="$(uci -q get equipe_dashboard.mwan.mode 2>/dev/null || true)"
				uci -q set "network.autowan.saved_mwan_mode=${_cur_mm:-__unset__}"
			fi
			if [ -z "$(uci -q get network.autowan.saved_mwan_use_policy 2>/dev/null || true)" ]; then
				local _cur_mp _r_it _r_pol _rmap=""
				_cur_mp="$(uci -q get mwan3.default_rule_v4.use_policy 2>/dev/null || true)"
				for _r_it in dns_udp dns_tcp wireguard_udp ssh whatsapp_tcp whatsapp_udp https https_quic http iot_alexa_mqtt default_rule_v4 \
					$(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^safe_'); do
					uci -q get "mwan3.$_r_it" >/dev/null 2>&1 || continue
					_r_pol="$(uci -q get "mwan3.$_r_it.use_policy" 2>/dev/null || true)"
					[ -n "$_cur_mp" ] || _cur_mp="$_r_pol"
					_rmap="${_rmap:+$_rmap }${_r_it}:${_r_pol:-__unset__}"
				done
				uci -q set "network.autowan.saved_mwan_use_policy=${_cur_mp:-__unset__}"
				[ -n "$_rmap" ] && uci -q set "network.autowan.saved_mwan_rule_policies=$_rmap"
			fi
			uci -q set network.autowan.enabled='1'
			[ -n "$(uci -q get network.autowan.policy)" ] || uci -q set network.autowan.policy='balanced'
			uci commit network
			if [ -x /etc/init.d/ark-autowan ]; then
				/etc/init.d/ark-autowan enable >/dev/null 2>&1 || true
				/etc/init.d/ark-autowan restart >/dev/null 2>&1 || true
			fi
			echo 'enabled'
		else
			saved_dyn_list="$(cat /var/run/ark-autowan-dynamic.list 2>/dev/null || echo '')"
			if [ -x /etc/init.d/ark-autowan ]; then
				/etc/init.d/ark-autowan stop >/dev/null 2>&1 || true
				/etc/init.d/ark-autowan disable >/dev/null 2>&1 || true
			fi
			pkill -9 -f ark-autowan-daemon 2>/dev/null || true
			rm -f /var/run/ark-autowan.state /var/run/ark-autowan-dynamic.list /var/run/ark-autowan.lock 2>/dev/null || true

			# Se a porta WAN estava operando como LAN, restaura para WAN fisica padrao
			if [ "$(uci -q get network.autowan.wan_to_lan)" = "1" ]; then
				"$0" autowan-wan-to-lan 0 >/dev/null 2>&1 || true
			fi

			# Reverte WANs dinamicas criadas de volta para LAN
			if [ -n "$saved_dyn_list" ]; then
				for entry in $saved_dyn_list; do
					dyn_wan="${entry#*=}"
					[ -n "$dyn_wan" ] && [ "$dyn_wan" != "wan" ] && "$0" wan-save iface="$dyn_wan" mode=lan >/dev/null 2>&1 || true
				done
			fi

			# Limpa VLAN de quarentena (99) e restaura portas LAN no swconfig lendo /etc/board.json
			# NUNCA apagar switch_vlan de WAN2/WAN3/ISP configuradas manualmente (L3-P0-207)
			if is_swconfig; then
				local _wan_p _cpu_t _sw_name _def_v1=""
				_sw_name="$(uci -q get network.@switch[0].name 2>/dev/null || echo switch0)"
				_wan_p="$(ark_board_switch_wan_port)"
				_cpu_t="$(ark_board_switch_cpu_tag)"
				for p in 1 2 3 4 5; do
					[ "$p" = "$_wan_p" ] && continue
					_def_v1="${_def_v1:+$_def_v1 }$p"
				done
				_def_v1="${_def_v1:+$_def_v1 }$_cpu_t"
				saved_v1="$(uci -q get network.autowan.saved_v1_ports || printf '%s' "$_def_v1")"
				if [ -z "${ARK_ROOT:-}" ]; then
					swconfig dev "$_sw_name" vlan 99 set ports "" >/dev/null 2>&1 || true
					swconfig dev "$_sw_name" vlan 1 set ports "$saved_v1" >/dev/null 2>&1 || true
					for p in $saved_v1; do
						case "$p" in *[!0-9]*) continue ;; esac
						swconfig dev "$_sw_name" port "$p" set pvid 1 >/dev/null 2>&1 || true
					done
					[ -n "$_wan_p" ] && swconfig dev "$_sw_name" port "$_wan_p" set pvid 2 >/dev/null 2>&1 || true
					swconfig dev "$_sw_name" set apply >/dev/null 2>&1 || true
				fi
				v1_sec="$(find_switch_vlan 1)"
				[ -n "$v1_sec" ] && uci -q set "network.$v1_sec.ports=$saved_v1"
				for idx in $(uci -q show network | grep '=switch_vlan' | cut -d. -f2 | cut -d= -f1); do
					v="$(uci -q get "network.$idx.vlan")"
					_aw_tag="$(uci -q get "network.$idx.ark_autowan_vlan" 2>/dev/null || echo 0)"
					if [ "$v" = "99" ] || [ "$_aw_tag" = "1" ]; then
						uci -q delete "network.$idx"
					fi
				done
			fi

			# Em DSA, garante que portas LAN livres estejam vinculadas a br-lan (NUNCA capturar portas de wan/wan2/wan3/wan4+)
			_all_wan_devs=""
			for _wsec in $(uci -q show network 2>/dev/null | grep '=interface$' | cut -d. -f2 | cut -d= -f1 | grep -E '^wan([0-9]+)?$' | grep -v '^wan6$'); do
				_wauto="$(uci -q get "network.$_wsec.auto" 2>/dev/null || echo 1)"
				_wdis="$(uci -q get "network.$_wsec.disabled" 2>/dev/null || echo 0)"
				_wproto="$(uci -q get "network.$_wsec.proto" 2>/dev/null || echo none)"
				[ "$_wauto" != "0" ] && [ "$_wdis" != "1" ] && [ "$_wproto" != "none" ] && [ "$_wproto" != "dhcpv6" ] || continue
				_wd="$(uci -q get "network.$_wsec.device" 2>/dev/null || uci -q get "network.$_wsec.ifname" 2>/dev/null || true)"
				if [ -n "$_wd" ]; then
					_all_wan_devs="${_all_wan_devs} ${_wd} ${_wd%%.*}"
				fi
			done
			_sys_root="${ARK_ROOT:-}/sys/class/net"
			if [ -d "${_sys_root}/lan1" ] || [ -d "${_sys_root}/lan2" ]; then
				_dsa_cands="lan1 lan2 lan3 lan4"
				if command -v ark_port_discover_all >/dev/null 2>&1; then
					_disc_p="$(ark_port_discover_all 2>/dev/null | tr '\n' ' ' || true)"
					[ -n "$_disc_p" ] && _dsa_cands="$_disc_p"
				fi
				for p in $_dsa_cands; do
					[ -d "${_sys_root}/$p" ] || continue
					case " $_all_wan_devs " in *" $p "*) continue ;; esac
					if command -v ark_port_owner_wan >/dev/null 2>&1 && [ -n "$(ark_port_owner_wan "$p" 2>/dev/null || true)" ]; then
						continue
					fi
					if [ -z "${ARK_ROOT:-}" ]; then
						brctl addif br-lan "$p" >/dev/null 2>&1 || ip link set "$p" master br-lan >/dev/null 2>&1 || true
					fi
				done
				if [ -z "${ARK_ROOT:-}" ]; then
					for _wd in $_all_wan_devs; do
						[ -d "/sys/class/net/$_wd" ] && ip link set "$_wd" nomaster >/dev/null 2>&1 || true
					done
				fi
			fi

			rm -f /etc/ark-router/autowan-baseline.uci 2>/dev/null || true

			local _sv_mm _sv_mp _sv_rmap _rp_tok _rp_k _rp_v _rest_pol
			saved_policy="$(uci -q get network.autowan.saved_policy || echo 'failover')"
			_sv_mm="$(uci -q get network.autowan.saved_mwan_mode 2>/dev/null || true)"
			_sv_mp="$(uci -q get network.autowan.saved_mwan_use_policy 2>/dev/null || true)"
			_sv_rmap="$(uci -q get network.autowan.saved_mwan_rule_policies 2>/dev/null || true)"
			uci -q set network.autowan=config
			uci -q set network.autowan.enabled='0'
			uci -q set "network.autowan.policy=$saved_policy"
			uci -q delete network.autowan.saved_v1_ports
			uci -q delete network.autowan.saved_policy
			uci -q delete network.autowan.saved_mwan_mode 2>/dev/null || true
			uci -q delete network.autowan.saved_mwan_use_policy 2>/dev/null || true
			uci -q delete network.autowan.saved_mwan_rule_policies 2>/dev/null || true
			uci commit network

			if [ "$_sv_mm" != "balanced_devices" ]; then
				uci -q delete mwan3.dev_pool1 2>/dev/null || true
				uci -q delete mwan3.dev_pool2 2>/dev/null || true
			fi
			if [ "$_sv_mm" = "__unset__" ]; then
				uci -q delete equipe_dashboard.mwan.mode 2>/dev/null || true
			elif [ -n "$_sv_mm" ]; then
				uci -q set equipe_dashboard.mwan=config
				uci -q set "equipe_dashboard.mwan.mode=$_sv_mm"
			elif [ -z "$(uci -q get equipe_dashboard.mwan.mode 2>/dev/null || true)" ]; then
				uci -q set equipe_dashboard.mwan=config
				uci -q set equipe_dashboard.mwan.mode=failover
			fi
			uci commit equipe_dashboard 2>/dev/null || true
			if [ -n "$_sv_rmap" ]; then
				for _rp_tok in $_sv_rmap; do
					_rp_k="${_rp_tok%%:*}"
					_rp_v="${_rp_tok#*:}"
					[ -n "$_rp_k" ] && uci -q get "mwan3.$_rp_k" >/dev/null 2>&1 || continue
					if [ "$_rp_v" = "__unset__" ]; then
						uci -q delete "mwan3.$_rp_k.use_policy" 2>/dev/null || true
					else
						uci -q set "mwan3.$_rp_k.use_policy=$_rp_v"
					fi
				done
			else
				_rest_pol="${_sv_mp:-wan_then_wan2}"
				if [ "$_rest_pol" != "__unset__" ]; then
					for r in dns_udp dns_tcp wireguard_udp ssh whatsapp_tcp whatsapp_udp https https_quic http iot_alexa_mqtt default_rule_v4 \
						$(uci -q show mwan3 2>/dev/null | grep '=rule$' | cut -d. -f2 | cut -d= -f1 | grep -E '^safe_'); do
						uci -q get "mwan3.$r" >/dev/null 2>&1 && uci -q set "mwan3.$r.use_policy=$_rest_pol"
					done
				fi
			fi
			mwan3_reorder_rules
			uci commit mwan3 2>/dev/null || true

			/etc/init.d/network reload >/dev/null 2>&1 || true
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
			# WAN-13: delega lifecycle ao mwan3_sync_lifecycle (respeita Single-WAN, Speedify e user_disabled)
			mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &

			echo 'disabled'
		fi
		;;
	autowan-policy-get)
		pol="$(uci -q get network.autowan.policy || echo balanced)"
		echo "$pol"
		;;
	autowan-policy-set)
		pol="$2"
		case "$pol" in
			balanced|failover) ;;
			*) echo 'Politica Auto-WAN invalida (use balanced ou failover)' >&2; exit 2 ;;
		esac
		uci -q set network.autowan=config
		uci -q set network.autowan.policy="$pol"
		uci commit network
		# Sincroniza com o mwan3 APENAS se Auto-WAN estiver efetivamente ATIVADO
		if [ "$(uci -q get network.autowan.enabled)" = "1" ]; then
			active_wans_cnt=0
			for w in $(_ark_mwan3_active_wans); do
				active_wans_cnt=$((active_wans_cnt + 1))
			done
			if [ "$active_wans_cnt" -ge 2 ]; then
				/usr/sbin/equipe-dashboard-control mwan "$pol" >/dev/null 2>&1 || true
			else
				/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
				/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
			fi
		fi
		echo "$pol"
		;;
	autowan-can-convert)
		port="$2"
		if autowan_can_convert "$port"; then
			echo 'allowed'
			exit 0
		else
			echo 'protected'
			exit 1
		fi
		;;
	autowan-can-convert-wan)
		autowan_can_convert_wan_json
		;;
	autowan-wan-to-lan)
		state="${2:-0}"
		wan_dev="$(get_physical_wan_dev)"
		_aw_sw="$(uci -q get network.@switch[0].name 2>/dev/null || echo switch0)"
		_aw_wp="$(ark_board_switch_wan_port)"
		_aw_ct="$(ark_board_switch_cpu_tag)"
		case "$state" in
			promote)
				# Promocao automatica pelo daemon: cabo upstream com DHCP detectado na porta WAN
				if is_swconfig; then
					swconfig_remove_port_from_vlan "$_aw_wp" 1
					swconfig_add_port_to_vlan "$_aw_wp" 2
					if [ -z "${ARK_ROOT:-}" ]; then
						swconfig dev "$_aw_sw" port "$_aw_wp" set pvid 2 >/dev/null 2>&1 || true
						v1_ports="$(swconfig dev "$_aw_sw" vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
						new_v1=""
						for item in $v1_ports; do
							[ "$item" != "$_aw_wp" ] && [ "$item" != "${_aw_wp}t" ] && new_v1="${new_v1:+$new_v1 }$item"
						done
						[ -n "$new_v1" ] && swconfig dev "$_aw_sw" vlan 1 set ports "$new_v1" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" vlan 2 set ports "$_aw_wp $_aw_ct" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" set apply >/dev/null 2>&1 || true
					fi
				else
					remove_lan_port "$wan_dev"
					if [ -z "${ARK_ROOT:-}" ]; then
						brctl delif br-lan "$wan_dev" >/dev/null 2>&1 || ip link set "$wan_dev" nomaster >/dev/null 2>&1 || true
					fi
				fi
				cur_wan_auto="$(uci -q get network.wan.auto || echo 0)"
				[ -z "$(uci -q get network.autowan.saved_wan_auto)" ] && uci -q set "network.autowan.saved_wan_auto=$cur_wan_auto"
				uci -q set network.wan.auto='1'
				uci -q set network.autowan.wan_promoted='1'
				uci commit network
				[ -z "${ARK_ROOT:-}" ] && (sleep 1; ifup wan >/dev/null 2>&1; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
				echo 'promoted'
				;;
			revert)
				# Reversao automatica pelo daemon: cabo desconectado da porta WAN, retorna para LAN
				if is_swconfig; then
					swconfig_add_port_to_vlan "$_aw_wp" 1
					swconfig_remove_port_from_vlan "$_aw_wp" 2
					if [ -z "${ARK_ROOT:-}" ]; then
						swconfig dev "$_aw_sw" port "$_aw_wp" set pvid 1 >/dev/null 2>&1 || true
						v1_ports="$(swconfig dev "$_aw_sw" vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
						if [ -n "$v1_ports" ]; then
							has_wp=0
							for item in $v1_ports; do [ "$item" = "$_aw_wp" ] && has_wp=1; done
							[ "$has_wp" = 1 ] || v1_ports="$v1_ports $_aw_wp"
							swconfig dev "$_aw_sw" vlan 1 set ports "$v1_ports" >/dev/null 2>&1 || true
						fi
						swconfig dev "$_aw_sw" vlan 2 set ports "$_aw_ct" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" set apply >/dev/null 2>&1 || true
					fi
				else
					add_lan_port "$wan_dev" 1
					if [ -z "${ARK_ROOT:-}" ]; then
						ip link set "$wan_dev" up >/dev/null 2>&1 || true
						brctl addif br-lan "$wan_dev" >/dev/null 2>&1 || ip link set "$wan_dev" master br-lan >/dev/null 2>&1 || true
					fi
				fi
				[ -z "${ARK_ROOT:-}" ] && { ifdown wan >/dev/null 2>&1 || true; }
				if [ "$(uci -q get network.autowan.wan_to_lan 2>/dev/null || echo 0)" = "1" ]; then
					uci -q set network.wan.auto='0'
				else
					saved_wan_auto="$(uci -q get network.autowan.saved_wan_auto || echo 0)"
					uci -q set "network.wan.auto=$saved_wan_auto"
					uci -q delete network.autowan.saved_wan_auto
				fi
				uci -q delete network.autowan.wan_promoted
				uci commit network
				echo 'reverted'
				;;
			1|on|enable)
				[ "$(uci -q get network.autowan.enabled)" = "1" ] || { echo 'Auto-WAN deve estar ativado primeiro' >&2; exit 2; }
				[ "$(uci -q get network.autowan.wan_to_lan)" != "1" ] || { echo 'enabled'; exit 0; }

				# swconfig (porta WAN e CPU tag dinamicas de /etc/board.json - L3-P0-208)
				if is_swconfig; then
					swconfig_add_port_to_vlan "$_aw_wp" 1
					swconfig_remove_port_from_vlan "$_aw_wp" 2
					if [ -z "${ARK_ROOT:-}" ]; then
						swconfig dev "$_aw_sw" port "$_aw_wp" set pvid 1 >/dev/null 2>&1 || true
						v1_ports="$(swconfig dev "$_aw_sw" vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
						if [ -n "$v1_ports" ]; then
							has_wp=0
							for item in $v1_ports; do [ "$item" = "$_aw_wp" ] && has_wp=1; done
							[ "$has_wp" = 1 ] || v1_ports="$v1_ports $_aw_wp"
							swconfig dev "$_aw_sw" vlan 1 set ports "$v1_ports" >/dev/null 2>&1 || true
						fi
						swconfig dev "$_aw_sw" vlan 2 set ports "$_aw_ct" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" set apply >/dev/null 2>&1 || true
					fi
				else
					add_lan_port "$wan_dev" 1
					if [ -z "${ARK_ROOT:-}" ]; then
						ip link set "$wan_dev" up >/dev/null 2>&1 || true
						brctl addif br-lan "$wan_dev" >/dev/null 2>&1 || ip link set "$wan_dev" master br-lan >/dev/null 2>&1 || true
					fi
				fi

				cur_w_auto="$(uci -q get network.wan.auto 2>/dev/null || echo 1)"
				[ -z "$(uci -q get network.autowan.saved_wan_auto)" ] && uci -q set "network.autowan.saved_wan_auto=$cur_w_auto"
				uci -q set network.wan.auto='0'
				if [ -n "$(uci -q get network.wan_modem)" ]; then
					cur_wm_auto="$(uci -q get network.wan_modem.auto 2>/dev/null || echo 1)"
					[ -z "$(uci -q get network.autowan.saved_wan_modem_auto)" ] && uci -q set "network.autowan.saved_wan_modem_auto=$cur_wm_auto"
					uci -q set network.wan_modem.auto='0'
				fi
				if [ -n "$(uci -q get network.wan_mgmt)" ]; then
					cur_wmg_auto="$(uci -q get network.wan_mgmt.auto 2>/dev/null || echo 1)"
					[ -z "$(uci -q get network.autowan.saved_wan_mgmt_auto)" ] && uci -q set "network.autowan.saved_wan_mgmt_auto=$cur_wmg_auto"
					uci -q set network.wan_mgmt.auto='0'
				fi
				uci -q set network.autowan.wan_to_lan='1'
				uci -q delete network.autowan.wan_promoted
				uci commit network

				if [ -z "${ARK_ROOT:-}" ]; then
					ifdown wan >/dev/null 2>&1 || true
					/etc/init.d/network reload >/dev/null 2>&1 || true
					/etc/init.d/firewall reload >/dev/null 2>&1 || true
					rm -f /var/run/ark-autowan-retry-* 2>/dev/null || true
					sed -i "/^port${_aw_wp}=/d; /^wan=/d; /^eth1=/d; /^lan[1-4]=/d" /var/run/ark-autowan.state 2>/dev/null || true
				fi

				echo 'enabled'
				;;
			*)
				old_wan_dev="$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.device || uci -q get network.wan.ifname || true)"
				effective_wan_dev="$wan_dev"
				is_swconfig && effective_wan_dev="eth0.2"

				# swconfig (porta WAN e CPU tag dinamicas de /etc/board.json - L3-P0-208)
				if is_swconfig; then
					swconfig_remove_port_from_vlan "$_aw_wp" 1
					swconfig_add_port_to_vlan "$_aw_wp" 2
					if [ -z "${ARK_ROOT:-}" ]; then
						swconfig dev "$_aw_sw" port "$_aw_wp" set pvid 2 >/dev/null 2>&1 || true
						v1_ports="$(swconfig dev "$_aw_sw" vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
						new_v1=""
						for item in $v1_ports; do
							[ "$item" != "$_aw_wp" ] && [ "$item" != "${_aw_wp}t" ] && new_v1="${new_v1:+$new_v1 }$item"
						done
						[ -n "$new_v1" ] && swconfig dev "$_aw_sw" vlan 1 set ports "$new_v1" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" vlan 2 set ports "$_aw_wp $_aw_ct" >/dev/null 2>&1 || true
						swconfig dev "$_aw_sw" set apply >/dev/null 2>&1 || true
					fi
				else
					remove_lan_port "$wan_dev"
					if [ -z "${ARK_ROOT:-}" ]; then
						brctl delif br-lan "$wan_dev" >/dev/null 2>&1 || ip link set "$wan_dev" nomaster >/dev/null 2>&1 || true
					fi
					if [ -n "$old_wan_dev" ] && [ "$old_wan_dev" != "$wan_dev" ] && [ "$old_wan_dev" != "$effective_wan_dev" ] && [ "$old_wan_dev" != "wan" ] && [ "$old_wan_dev" != "eth0.2" ]; then
						ark_ensure_phys_device_mtu "$old_wan_dev" 1500 >/dev/null 2>&1 || true
						ark_ensure_phys_device_mac "$old_wan_dev" "" >/dev/null 2>&1 || true
						add_lan_port "$old_wan_dev"
						if [ -z "${ARK_ROOT:-}" ]; then
							ip link set "$old_wan_dev" up >/dev/null 2>&1 || true
							brctl addif br-lan "$old_wan_dev" >/dev/null 2>&1 || ip link set "$old_wan_dev" master br-lan >/dev/null 2>&1 || true
						fi
					fi
				fi

				if [ -z "${ARK_ROOT:-}" ] && ark_board_uses_legacy_ifname; then
					uci -q delete network.wan.device
				else
					uci -q set "network.wan.device=$effective_wan_dev"
				fi
				uci -q set "network.wan.ifname=$effective_wan_dev"
				uci -q set "network.wan.ark_phys_port=$effective_wan_dev"
				saved_w_auto="$(uci -q get network.autowan.saved_wan_auto 2>/dev/null || echo 1)"
				uci -q set "network.wan.auto=$saved_w_auto"
				if [ -n "$(uci -q get network.wan_modem)" ]; then
					uci -q set "network.wan_modem.device=$effective_wan_dev"
					uci -q set "network.wan_modem.ifname=$effective_wan_dev"
					saved_wm_auto="$(uci -q get network.autowan.saved_wan_modem_auto 2>/dev/null || echo 1)"
					uci -q set "network.wan_modem.auto=$saved_wm_auto"
				fi
				if [ -n "$(uci -q get network.wan_mgmt)" ]; then
					saved_wmg_auto="$(uci -q get network.autowan.saved_wan_mgmt_auto 2>/dev/null || echo 1)"
					uci -q set "network.wan_mgmt.auto=$saved_wmg_auto"
				fi

				wan_mac="$(uci -q get network.wan.macaddr || true)"
				if [ -n "$wan_mac" ]; then
					ark_ensure_phys_device_mac "$effective_wan_dev" "$wan_mac" >/dev/null 2>&1 || true
				fi
				if [ "$(uci -q get network.wan.device_mtu)" = "1508" ] || { [ "$(uci -q get network.wan.proto)" = "pppoe" ] && [ "$(uci -q get network.wan.mtu)" = "1500" ]; }; then
					if ark_ensure_phys_device_mtu "$effective_wan_dev" 1508 >/dev/null 2>&1; then
						uci -q set network.wan.device_mtu='1508'
					else
						uci -q delete network.wan.device_mtu
					fi
				fi
				_sqm_w1="$(sqm_section_for_network wan 2>/dev/null || printf 'wan1')"
				if [ -n "$(uci -q get "sqm.$_sqm_w1")" ] && [ "$(uci -q get network.wan.proto)" != "pppoe" ]; then
					uci -q set "sqm.$_sqm_w1.interface=$effective_wan_dev" 2>/dev/null || true
					uci commit sqm 2>/dev/null || true
				fi

				uci -q delete network.autowan.wan_to_lan
				uci -q delete network.autowan.wan_promoted
				uci -q delete network.autowan.saved_wan_auto
				uci -q delete network.autowan.saved_wan_modem_auto
				uci -q delete network.autowan.saved_wan_mgmt_auto
				uci commit network

				if [ -z "${ARK_ROOT:-}" ]; then
					/etc/init.d/network reload >/dev/null 2>&1 || true
					/etc/init.d/firewall reload >/dev/null 2>&1 || true
					(sleep 1; ifup wan >/dev/null 2>&1; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
					rm -f /var/run/ark-autowan-retry-* 2>/dev/null || true
					sed -i "/^port${_aw_wp}=/d; /^wan=/d; /^eth1=/d; /^lan[1-4]=/d" /var/run/ark-autowan.state 2>/dev/null || true
				fi

				echo 'disabled'
				;;
		esac
		;;
	system-network-mode-get)
		system_network_mode_get
		;;
	system-network-mode-set)
		shift
		system_network_mode_set "$@"
		_snm_rc=$?
		rm -f "${ARK_ROOT:-}/tmp/ark-lan-cache"* 2>/dev/null || true
		return "$_snm_rc"
		;;
	wan-probe-mtu)
		shift
		iface='wan'
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			[ "$key" = iface ] && iface="$value"
		done
		printf '%s' "$iface" | grep -Eq '^wan([0-9]+)?$' || { echo 'Interface WAN invalida' >&2; exit 2; }
		[ "$(uci -q get "network.$iface")" = interface ] || { echo 'Interface WAN nao encontrada' >&2; exit 3; }
		detected_mtu="$(ark_probe_path_mtu "$iface")"
		case "$detected_mtu" in ''|*[!0-9]*) detected_mtu=1492 ;; esac
		printf '{"status":"ok","iface":"%s","mtu":%s}\n' "$(json_escape "$iface")" "$detected_mtu"
		;;
	wan-optimize-status)
		shift
		iface='wan'
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			[ "$key" = iface ] && iface="$value"
		done
		printf '%s' "$iface" | grep -Eq '^(wan([0-9]+)?|wan[0-9]*_4|wwan([0-9]+)?)$' || { echo 'Interface WAN invalida' >&2; exit 2; }
		[ "$(uci -q get "network.$iface")" = interface ] || { echo 'Interface WAN nao encontrada' >&2; exit 3; }
		if [ "$iface" = wan ]; then wan_label='WAN1'; else wan_label="WAN${iface#wan}"; fi
		proto="$(uci -q get "network.$iface.proto")"
		wan_dev="$(uci -q get "network.$iface.device")"
		wan_l3_dev="$(sqm_device_for_network "$iface")"
		[ -n "$wan_dev" ] || wan_dev="$wan_l3_dev"
		status_json="$(ubus call "network.interface.$iface" status 2>/dev/null || true)"
		wan_ip="$(printf '%s' "$status_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)"
		wan_gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
		wan_dns="$(printf '%s' "$status_json" | jsonfilter -e '@["dns-server"][@]' 2>/dev/null | tr '\n' ' ')"
		starlink=false
		starlink_cgnat_ipv4 "$wan_ip" && [ "$wan_gateway" = 100.64.0.1 ] && starlink=true
		printf '%s' "$wan_dns" | grep -Eq '(^|[[:space:]])198\.54\.100\.' && starlink=true
		case "$proto" in
			pppoe) case "$wan_dev" in *.*) detected_profile='xpon_vlan' ;; *) detected_profile='xpon_bridge' ;; esac ;;
			dhcp) [ "$starlink" = true ] && detected_profile='mobile_starlink' || detected_profile='dhcp_cable' ;;
			static) detected_profile='dedicated_static' ;;
			*) detected_profile='custom' ;;
		esac
		saved_profile="$(uci -q get "equipe_dashboard.wan_profiles.$iface")"
		case "$saved_profile" in auto|xpon_bridge|xpon_vlan|dhcp_cable|mobile_starlink|dedicated_static|ftth_pon|docsis|vdsl_ptm|adsl_atm|starlink_leo|lte_5g_fwa|wisp_radio|ethernet_direct|custom) ;; *) saved_profile='auto' ;; esac
		if [ "$proto" != pppoe ] && { [ "$saved_profile" = xpon_bridge ] || [ "$saved_profile" = xpon_vlan ]; }; then
			saved_profile='auto'
		elif [ "$proto" = pppoe ] && [ "$saved_profile" = dhcp_cable ]; then
			saved_profile='auto'
		fi
		mwan_active_wans=0
		if [ -f /etc/config/mwan3 ]; then
			for w in $(active_wan_networks); do
				[ "$(uci -q get "mwan3.$w.enabled")" = 1 ] && mwan_active_wans=$((mwan_active_wans + 1))
			done
		fi
		tcp_turbo=0
		sysctl_perf_conf="/etc/sysctl.d/99-ark-performance.conf"
		[ -n "${ARK_ROOT}" ] && sysctl_perf_conf="${ARK_ROOT}/etc/sysctl.d/99-ark-performance.conf"
		[ -f "$sysctl_perf_conf" ] && [ "$(sysctl -n net.core.rmem_max 2>/dev/null)" -ge 4194304 ] 2>/dev/null && tcp_turbo=1
		flow_offload=0
		[ "$(uci -q get firewall.@defaults[0].flow_offloading)" = "1" ] && flow_offload=1
		sqm_installed=0
		sqm_active=0
		sqm_any_active=0
		sqm_wan_count=0
		sqm_section="$(sqm_section_for_network "$iface" 2>/dev/null || printf '%s' "$iface")"
		if { [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && { [ -x "${ARK_ROOT}/etc/init.d/sqm" ] || [ -x /etc/init.d/sqm ]; }; then
			sqm_installed=1
			for network_section in $(active_wan_networks); do
				check_section="$(sqm_section_for_network "$network_section" 2>/dev/null || true)"
				[ -n "$check_section" ] || continue
				sqm_wan_count=$((sqm_wan_count + 1))
				[ "$(uci -q get "sqm.$check_section.enabled")" = 1 ] && sqm_any_active=1
			done
			[ "$(uci -q get "sqm.$sqm_section.enabled")" = 1 ] && sqm_active=1
		fi
		sqm_ll="$(uci -q get "sqm.$sqm_section.linklayer")"
		sqm_ov="$(uci -q get "sqm.$sqm_section.overhead")"
		local sqm_eq_opts sqm_iq_opts sqm_has_ptm=0
		sqm_eq_opts="$(uci -q get "sqm.$sqm_section.eqdisc_opts" 2>/dev/null || true)"
		sqm_iq_opts="$(uci -q get "sqm.$sqm_section.iqdisc_opts" 2>/dev/null || true)"
		case " $sqm_eq_opts $sqm_iq_opts " in *" ptm "*) sqm_has_ptm=1 ;; esac
		case "$sqm_ll" in
			ethernet)
				if [ "$sqm_has_ptm" = "1" ]; then
					case "$sqm_ov" in
						22) linklayer_profile='ptm_22' ;;
						30) linklayer_profile='ptm_30' ;;
						34) linklayer_profile='ptm_34' ;;
						*) linklayer_profile="ptm_${sqm_ov:-30}" ;;
					esac
				else
					case "$sqm_ov" in
						18) linklayer_profile='docsis_18' ;;
						28) linklayer_profile='pppoe_28' ;;
						34) linklayer_profile='vlan_34' ;;
						38) linklayer_profile='ftth_38' ;;
						42) linklayer_profile='ftth_42' ;;
						44|40) linklayer_profile='vdsl_44' ;;
						48) linklayer_profile='ftth_48' ;;
						52) linklayer_profile='ftth_52' ;;
						*) linklayer_profile="ethernet_${sqm_ov}" ;;
					esac
				fi
				;;
			atm)
				case "$sqm_ov" in
					10) linklayer_profile='atm_10' ;;
					14) linklayer_profile='atm_14' ;;
					32) linklayer_profile='atm_32' ;;
					*) linklayer_profile='atm' ;;
				esac
				;;
			*) linklayer_profile='none' ;;
		esac
		local opt_wan_media opt_tunnel opt_vlan_mode opt_rec_line opt_rec_ll opt_rec_ov opt_rec_mpu opt_rec_kw opt_ppe_reason=""
		opt_wan_media="$(ark_wan_get_media "$iface")"
		opt_tunnel="$(ark_wan_detect_tunnel "$iface")"
		opt_vlan_mode="$(ark_wan_has_vlan "$iface")"
		opt_rec_line="$(ark_wan_recommended_framing "$iface")"
		set -- $opt_rec_line
		opt_rec_ll="${1:-ethernet}"; opt_rec_ov="${2:-18}"; opt_rec_mpu="${3:-64}"; opt_rec_kw="${4:-none}"
		if ark_is_hub_mode 2>/dev/null || ark_is_satellite_or_ap 2>/dev/null; then
			opt_ppe_reason="ap_mode"
		elif [ "$sqm_any_active" = "1" ]; then
			opt_ppe_reason="sqm_active"
		elif [ "$mwan_active_wans" -ge 2 ]; then
			opt_ppe_reason="mwan3_active"
		elif [ "$opt_tunnel" != "none" ]; then
			opt_ppe_reason="tunnel_${opt_tunnel}"
		elif ark_has_tunnel_wan; then
			opt_ppe_reason="tunnel_wan"
		elif command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; then
			opt_ppe_reason="qsdk_ecm"
		elif command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; then
			opt_ppe_reason="device_limits"
		elif [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_only" ] || [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_clat" ] || { command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running 2>/dev/null; }; then
			opt_ppe_reason="nat64_jool"
		elif ark_einat_configured 2>/dev/null || [ "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" = "1" ] || [ "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" = "2" ]; then
			opt_ppe_reason="fullcone_nat"
		elif [ "$(uci -q get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" = "1" ]; then
			opt_ppe_reason="user_disabled"
		elif ! ark_has_ppe_offload; then
			opt_ppe_reason="no_ppe_hardware"
		fi
		local opt_sfo_post_ifb=0 opt_hybrid_ft=0 _sf_sqm="" _sf_ifb=""
		if [ -z "${ARK_ROOT:-}" ]; then
			if command -v nft >/dev/null 2>&1 && nft list table inet ark_hybrid_ft >/dev/null 2>&1; then
				opt_hybrid_ft=1
			fi
		else
			[ -f "${ARK_ROOT}/tmp/ark-hybrid-offload.nft" ] && opt_hybrid_ft=1
		fi
		_sf_sqm="$(cat "${ARK_ROOT:-}/sys/module/nf_flow_table/parameters/sqm_compat" 2>/dev/null || true)"
		_sf_ifb="$(cat "${ARK_ROOT:-}/sys/module/ifb/parameters/nf_ingress" 2>/dev/null || true)"
		case "$_sf_sqm" in
			1|Y|y)
				case "$_sf_ifb" in
					1|Y|y) [ "$opt_hybrid_ft" = "1" ] && opt_sfo_post_ifb=1 ;;
				esac
				;;
		esac
		sqm_download="$(uci -q get "sqm.$sqm_section.download" 2>/dev/null || echo 0)"
		sqm_upload="$(uci -q get "sqm.$sqm_section.upload" 2>/dev/null || echo 0)"
		printf '%s' "$sqm_download" | grep -Eq '^[0-9]+$' || sqm_download=0
		printf '%s' "$sqm_upload" | grep -Eq '^[0-9]+$' || sqm_upload=0
		baby_jumbo=0
		cur_mtu="$(cat "${ARK_ROOT}/sys/class/net/$wan_dev/mtu" 2>/dev/null || cat /sys/class/net/$wan_dev/mtu 2>/dev/null || echo 1500)"
		l3_mtu="$(cat "${ARK_ROOT}/sys/class/net/$wan_l3_dev/mtu" 2>/dev/null || cat /sys/class/net/$wan_l3_dev/mtu 2>/dev/null || echo 0)"
		probed_mtu="$(cat "${ARK_ROOT}/tmp/ark-mtu-probed-$iface" 2>/dev/null || cat "/tmp/ark-mtu-probed-$iface" 2>/dev/null || echo 0)"
		cur_speed="$(cat "${ARK_ROOT}/sys/class/net/$wan_dev/speed" 2>/dev/null || cat /sys/class/net/$wan_dev/speed 2>/dev/null || echo 0)"
		cur_duplex="$(cat "${ARK_ROOT}/sys/class/net/$wan_dev/duplex" 2>/dev/null || cat /sys/class/net/$wan_dev/duplex 2>/dev/null || true)"
		printf '%s' "$cur_speed" | grep -Eq '^[0-9]+$' || cur_speed=0
		printf '%s' "$l3_mtu" | grep -Eq '^[0-9]+$' || l3_mtu=0
		printf '%s' "$probed_mtu" | grep -Eq '^[0-9]+$' || probed_mtu=0
		[ "$cur_mtu" -ge 1508 ] 2>/dev/null && baby_jumbo=1
		[ "$(uci -q get "network.$iface.device_mtu")" = "1508" ] && baby_jumbo=1
		irq_installed=0; irq_active=0; irq_native=0
		if ark_has_native_hw_queues; then
			irq_native=1
		fi
		{ [ -x "${ARK_ROOT}/etc/init.d/irqbalance" ] || [ -x /etc/init.d/irqbalance ]; } && irq_installed=1
		[ "$irq_installed" = 1 ] && { pidof irqbalance >/dev/null 2>&1 || { [ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance enabled >/dev/null 2>&1; }; } && irq_active=1
		igmp_snooping=0
		[ "$(uci -q get network.lan.igmp_snooping)" = "1" ] && igmp_snooping=1
		[ -f /sys/class/net/br-lan/bridge/multicast_snooping ] && [ "$(cat /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null)" = "1" ] && igmp_snooping=1
		saved_mtu_mode="$(uci -q get "equipe_dashboard.wan_profiles.${iface}_mtu_mode" || echo 'auto')"
		[ "$saved_mtu_mode" = "manual" ] || saved_mtu_mode='auto'
		saved_manual_mtu="$(uci -q get "equipe_dashboard.wan_profiles.${iface}_manual_mtu" 2>/dev/null || uci -q get "network.$iface.mtu" 2>/dev/null || echo 0)"
		printf '%s' "$saved_manual_mtu" | grep -Eq '^[0-9]+$' || saved_manual_mtu=0
		printf '{"iface":"%s","label":"%s","proto":"%s","wan_dev":"%s","l3_device":"%s","shape_dev":"%s","ark_wan_media":"%s","tunnel_type":"%s","vlan_mode":"%s","recommended_framing":{"linklayer":"%s","overhead":%s,"mpu":%s,"extra_keyword":"%s"},"ppe_blocked_reason":"%s","sfo_post_ifb_active":%s,"ark_hybrid_ft_active":%s,"link_speed_mbps":%s,"duplex":"%s","ip":"%s","gateway":"%s","starlink":%s,"detected_profile":"%s","saved_profile":"%s","tcp_turbo":%s,"flow_offloading":%s,"linklayer_profile":"%s","baby_jumbo":%s,"mtu_mode":"%s","manual_mtu":%s,"current_mtu":%s,"l3_mtu":%s,"probed_mtu":%s,"sqm_section":"%s","sqm_installed":%s,"sqm_active":%s,"sqm_any_active":%s,"sqm_wan_count":%s,"sqm_download":%s,"sqm_upload":%s,"irqbalance_installed":%s,"irqbalance_active":%s,"irqbalance_native":%s,"mwan_active_wans":%s,"igmp_snooping":%s}\n' \
			"$(json_escape "$iface")" "$(json_escape "$wan_label")" "$(json_escape "$proto")" "$(json_escape "$wan_dev")" "$(json_escape "$wan_l3_dev")" "$(json_escape "$wan_l3_dev")" "$(json_escape "$opt_wan_media")" "$(json_escape "$opt_tunnel")" "$(json_escape "$opt_vlan_mode")" "$(json_escape "$opt_rec_ll")" "$opt_rec_ov" "$opt_rec_mpu" "$(json_escape "$opt_rec_kw")" "$(json_escape "$opt_ppe_reason")" "$([ "$opt_sfo_post_ifb" = "1" ] && printf true || printf false)" "$([ "$opt_hybrid_ft" = "1" ] && printf true || printf false)" "$cur_speed" "$(json_escape "$cur_duplex")" "$(json_escape "$wan_ip")" "$(json_escape "$wan_gateway")" "$starlink" "$(json_escape "$detected_profile")" "$(json_escape "$saved_profile")" "$tcp_turbo" "$flow_offload" "$(json_escape "$linklayer_profile")" "$baby_jumbo" "$(json_escape "$saved_mtu_mode")" "$saved_manual_mtu" "$cur_mtu" "$l3_mtu" "$probed_mtu" "$(json_escape "$sqm_section")" "$sqm_installed" "$sqm_active" "$sqm_any_active" "$sqm_wan_count" "$sqm_download" "$sqm_upload" "$irq_installed" "$irq_active" "$irq_native" "$mwan_active_wans" "$igmp_snooping"
		;;
	wan-optimize-set)
		shift
		iface='wan' preset='' tcp_turbo='' flow_offload='' linklayer_profile='' baby_jumbo='' enable_sqm='' irqbalance='' sqm_upload='' sqm_download='' igmp_snooping='' mtu_mode='' manual_mtu=''
		ark_wan_media='' ark_wan_media_set=0
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				iface) iface="$value" ;;
				preset) preset="$value" ;;
				ark_wan_media|wan_media) ark_wan_media="$(ark_wan_media_normalize "$value")"; ark_wan_media_set=1 ;;
				tcp_turbo) tcp_turbo="$value" ;;
				flow_offload) flow_offload="$value" ;;
				linklayer_profile) linklayer_profile="$value" ;;
				baby_jumbo) baby_jumbo="$value" ;;
				mtu_mode) mtu_mode="$value" ;;
				manual_mtu) manual_mtu="$value" ;;
				enable_sqm) enable_sqm="$value" ;;
				irqbalance) irqbalance="$value" ;;
				sqm_upload) sqm_upload="$value" ;;
				sqm_download) sqm_download="$value" ;;
				igmp_snooping) igmp_snooping="$value" ;;
			esac
		done
		printf '%s' "$iface" | grep -Eq '^(wan([0-9]+)?|wan[0-9]*_4|wwan([0-9]+)?)$' || { echo 'Interface WAN invalida' >&2; exit 2; }
		[ "$(uci -q get "network.$iface")" = interface ] || { echo 'Interface WAN nao encontrada' >&2; exit 3; }
		case "$enable_sqm" in ''|0|1) ;; *) echo 'Estado SQM invalido' >&2; exit 2 ;; esac
		case "$irqbalance" in ''|0|1) ;; *) echo 'Estado IRQ Balance invalido' >&2; exit 2 ;; esac
		if [ "$ark_wan_media_set" = "1" ]; then
			uci -q set "network.$iface.ark_wan_media=$ark_wan_media"
			uci commit network 2>/dev/null || true
		fi
		if [ -n "$preset" ]; then
			if [ "$preset" = auto ]; then
				_auto_media="$(ark_wan_get_media "$iface" 2>/dev/null || echo auto)"
				if [ -n "$_auto_media" ] && [ "$_auto_media" != "auto" ]; then
					effective_preset="$_auto_media"
				else
					proto="$(uci -q get "network.$iface.proto")"
					wan_dev="$(uci -q get "network.$iface.device")"
					status_json="$(ubus call "network.interface.$iface" status 2>/dev/null || true)"
					wan_ip="$(printf '%s' "$status_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)"
					wan_gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
					wan_dns="$(printf '%s' "$status_json" | jsonfilter -e '@["dns-server"][@]' 2>/dev/null | tr '\n' ' ')"
					starlink=false
					starlink_cgnat_ipv4 "$wan_ip" && [ "$wan_gateway" = 100.64.0.1 ] && starlink=true
					printf '%s' "$wan_dns" | grep -Eq '(^|[[:space:]])198\.54\.100\.' && starlink=true
					case "$proto" in
						pppoe) case "$wan_dev" in *.*) effective_preset='xpon_vlan' ;; *) effective_preset='xpon_bridge' ;; esac ;;
						dhcp) [ "$starlink" = true ] && effective_preset='mobile_starlink' || effective_preset='dhcp_cable' ;;
						static) effective_preset='dedicated_static' ;;
						*) effective_preset='custom' ;;
					esac
				fi
			else
				effective_preset="$preset"
			fi
			local _opt_sqm_has=0
			{ [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && { [ -x "${ARK_ROOT}/etc/init.d/sqm" ] || [ -x /etc/init.d/sqm ]; } && _opt_sqm_has=1
			# WAN-02/WAN-06: preset nunca forca baby_jumbo=0 nem trava Lite sem SQM
			case "$effective_preset" in
				xpon_bridge) [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ] && linklayer_profile='vdsl_44' ;;
				xpon_vlan) [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ] && linklayer_profile='vlan_34' ;;
				dhcp_cable|docsis) [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ] && linklayer_profile='docsis_18' ;;
				mobile_starlink|starlink_leo|lte_5g_fwa|wisp_radio) [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ] && linklayer_profile='docsis_18' ;;
				dedicated_static|ethernet_direct) [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ] && linklayer_profile='ftth_38' ;;
				ftth_pon|vdsl_ptm|adsl_atm)
					if [ "$_opt_sqm_has" = "1" ] && [ -z "$linklayer_profile" ]; then
						fr_line="$(ark_wan_recommended_framing "$iface" "$effective_preset")"
						set -- $fr_line
						fr_ll="${1:-ethernet}"; fr_ov="${2:-18}"; fr_mpu="${3:-64}"; fr_kw="${4:-none}"
						if [ "$fr_ll" = "atm" ]; then
							case "$fr_ov" in 10) linklayer_profile='atm_10' ;; 14) linklayer_profile='atm_14' ;; 32) linklayer_profile='atm_32' ;; *) linklayer_profile='atm' ;; esac
						elif [ "$fr_kw" = "ptm" ]; then
							case "$fr_ov" in 22) linklayer_profile='ptm_22' ;; 34) linklayer_profile='ptm_34' ;; *) linklayer_profile='ptm_30' ;; esac
						else
							case "$fr_ov" in 38) linklayer_profile='ftth_38' ;; 42) linklayer_profile='ftth_42' ;; 48) linklayer_profile='ftth_48' ;; 52) linklayer_profile='ftth_52' ;; *) linklayer_profile='vdsl_44' ;; esac
						fi
					fi
					;;
				custom) ;;
				*) echo 'Preset invalido' >&2; exit 2 ;;
			esac
			case "$preset" in
				xpon_bridge|xpon_vlan|ftth_pon)
					uci -q set "network.$iface.ark_wan_media=ftth_pon"
					uci commit network 2>/dev/null || true
					;;
				dhcp_cable|docsis)
					uci -q set "network.$iface.ark_wan_media=docsis"
					uci commit network 2>/dev/null || true
					;;
				mobile_starlink|starlink_leo)
					uci -q set "network.$iface.ark_wan_media=starlink_leo"
					uci commit network 2>/dev/null || true
					;;
				dedicated_static|ethernet_direct)
					uci -q set "network.$iface.ark_wan_media=ethernet_direct"
					uci commit network 2>/dev/null || true
					;;
				vdsl_ptm|adsl_atm|lte_5g_fwa|wisp_radio)
					uci -q set "network.$iface.ark_wan_media=$preset"
					uci commit network 2>/dev/null || true
					;;
			esac
		fi
		if [ "$flow_offload" != 1 ]; then
			case "$linklayer_profile" in
				docsis_18|ptm_22|ptm_30|ptm_34|ftth_38|ftth_42|ftth_48|ftth_52|pppoe_28|vlan_34|vdsl_44|atm|atm_32|atm_10|atm_14)
					{ [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && { [ -x "${ARK_ROOT}/etc/init.d/sqm" ] || [ -x /etc/init.d/sqm ]; } || { echo 'SQM / CAKE nao instalado. Instale o recurso antes de aplicar o perfil de overhead.' >&2; exit 3; }
					;;
			esac
		fi
		if ark_is_satellite_or_ap && [ "$enable_sqm" = 1 ]; then
			echo 'O controle de Bufferbloat (SQM/CAKE) é exclusivo do Roteador Mestre (Gateway). Desativado em modo Ponto de Acesso (AP).' >&2
			exit 2
		fi
		[ "$enable_sqm" != 1 ] || { { [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && { [ -x "${ARK_ROOT}/etc/init.d/sqm" ] || [ -x /etc/init.d/sqm ]; }; } || { echo 'SQM / CAKE nao instalado' >&2; exit 3; }
		# Modo Híbrido: Software Flow Offloading (Fastpath) acelera download no kernel;
		# SQM / CAKE gerencia o upload para blindar contra Bufferbloat sem gargalo de CPU.
		if [ "$flow_offload" = 1 ] && [ -z "$sqm_download" ]; then
			sqm_download=0
		fi
		if [ "$tcp_turbo" = 1 ]; then
			sysctl_conf="/etc/sysctl.d/99-ark-performance.conf"
			[ -n "${ARK_ROOT}" ] && sysctl_conf="${ARK_ROOT}/etc/sysctl.d/99-ark-performance.conf"
			mkdir -p "$(dirname "$sysctl_conf")"
			# Snapshot dos valores previos antes de aplicar TCP Turbo (preservacao de estado)
			if [ -z "$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_rmem_max 2>/dev/null)" ]; then
				touch "${ARK_ROOT:-}/etc/config/equipe_perf" 2>/dev/null || true
				uci -q set equipe_perf.tcp_turbo_snapshot=snapshot
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_rmem_max=$(cat "${ARK_ROOT:-}/proc/sys/net/core/rmem_max" 2>/dev/null || echo 212992)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_wmem_max=$(cat "${ARK_ROOT:-}/proc/sys/net/core/wmem_max" 2>/dev/null || echo 212992)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_tcp_rmem=$(tr '\t' ' ' < "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_rmem" 2>/dev/null || echo '4096 87380 212992')"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_tcp_wmem=$(tr '\t' ' ' < "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_wmem" 2>/dev/null || echo '4096 65536 212992')"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_backlog=$(cat "${ARK_ROOT:-}/proc/sys/net/core/netdev_max_backlog" 2>/dev/null || echo 1000)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_cca=$(cat "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_congestion_control" 2>/dev/null || echo cubic)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_ecn=$(cat "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_ecn" 2>/dev/null || echo 0)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_slow_start=$(cat "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_slow_start_after_idle" 2>/dev/null || echo 1)"
				uci -q set "equipe_perf.tcp_turbo_snapshot.saved_fastopen=$(cat "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_fastopen" 2>/dev/null || echo 1)"
				uci commit equipe_perf 2>/dev/null || true
			fi
			cca="cubic"
			if grep -qw bbr3 "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_available_congestion_control" 2>/dev/null; then
				cca="bbr3"
			elif grep -qw bbr "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_available_congestion_control" 2>/dev/null; then
				cca="bbr"
			fi
			local _tt_rmem=8388608 _tt_wmem=8388608 _tt_bklog=5000 _tt_ecn=1 _cur_v=""
			_cur_v="$(cat "${ARK_ROOT:-}/proc/sys/net/core/rmem_max" 2>/dev/null || echo 0)"
			case "$_cur_v" in ''|*[!0-9]*) _cur_v=0 ;; esac
			[ "$_cur_v" -gt "$_tt_rmem" ] && _tt_rmem="$_cur_v"
			_cur_v="$(cat "${ARK_ROOT:-}/proc/sys/net/core/wmem_max" 2>/dev/null || echo 0)"
			case "$_cur_v" in ''|*[!0-9]*) _cur_v=0 ;; esac
			[ "$_cur_v" -gt "$_tt_wmem" ] && _tt_wmem="$_cur_v"
			_cur_v="$(cat "${ARK_ROOT:-}/proc/sys/net/core/netdev_max_backlog" 2>/dev/null || echo 0)"
			case "$_cur_v" in ''|*[!0-9]*) _cur_v=0 ;; esac
			[ "$_cur_v" -gt "$_tt_bklog" ] && _tt_bklog="$_cur_v"
			_cur_v="$(cat "${ARK_ROOT:-}/proc/sys/net/ipv4/tcp_ecn" 2>/dev/null || echo 0)"
			case "$_cur_v" in ''|*[!0-9]*) _cur_v=0 ;; esac
			[ "$_cur_v" -gt "$_tt_ecn" ] && _tt_ecn="$_cur_v"
			cat <<EOF > "$sysctl_conf"
net.core.rmem_max=$_tt_rmem
net.core.wmem_max=$_tt_wmem
net.ipv4.tcp_rmem=4096 87380 $_tt_rmem
net.ipv4.tcp_wmem=4096 65536 $_tt_wmem
net.core.netdev_max_backlog=$_tt_bklog
net.ipv4.tcp_congestion_control=$cca
net.ipv4.tcp_ecn=$_tt_ecn
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_base_mss=1024
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.tcp_fastopen=3
EOF
			sysctl -p "$sysctl_conf" >/dev/null 2>&1 || true
		elif [ "$tcp_turbo" = 0 ]; then
			sysctl_conf="/etc/sysctl.d/99-ark-performance.conf"
			[ -n "${ARK_ROOT}" ] && sysctl_conf="${ARK_ROOT}/etc/sysctl.d/99-ark-performance.conf"
			rm -f "$sysctl_conf"
			local _sv_rmem _sv_wmem _sv_trmem _sv_twmem _sv_bklog _sv_cca _sv_ecn _sv_ss _sv_tfo
			_sv_rmem="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_rmem_max 2>/dev/null || echo 212992)"
			_sv_wmem="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_wmem_max 2>/dev/null || echo 212992)"
			_sv_trmem="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_tcp_rmem 2>/dev/null || echo '4096 87380 212992')"
			_sv_twmem="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_tcp_wmem 2>/dev/null || echo '4096 65536 212992')"
			_sv_bklog="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_backlog 2>/dev/null || echo 1000)"
			_sv_cca="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_cca 2>/dev/null || echo cubic)"
			_sv_ecn="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_ecn 2>/dev/null || echo 0)"
			_sv_ss="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_slow_start 2>/dev/null || echo 1)"
			_sv_tfo="$(uci -q get equipe_perf.tcp_turbo_snapshot.saved_fastopen 2>/dev/null || echo 1)"
			sysctl -w "net.core.rmem_max=$_sv_rmem" >/dev/null 2>&1 || true
			sysctl -w "net.core.wmem_max=$_sv_wmem" >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_rmem=$_sv_trmem" >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_wmem=$_sv_twmem" >/dev/null 2>&1 || true
			sysctl -w "net.core.netdev_max_backlog=$_sv_bklog" >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_congestion_control=$_sv_cca" >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_ecn=$_sv_ecn" >/dev/null 2>&1 || true
			sysctl -w net.ipv4.tcp_mtu_probing=1 >/dev/null 2>&1 || true
			sysctl -w net.ipv4.tcp_base_mss=1024 >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_slow_start_after_idle=$_sv_ss" >/dev/null 2>&1 || true
			sysctl -w "net.ipv4.tcp_fastopen=$_sv_tfo" >/dev/null 2>&1 || true
			uci -q delete equipe_perf.tcp_turbo_snapshot 2>/dev/null || true
			uci commit equipe_perf 2>/dev/null || true
			if [ "$(uci -q get nlbwmon.@nlbwmon[0].netlink_buffer_size 2>/dev/null || echo 0)" -ge 524288 ] 2>/dev/null && [ "${_sv_rmem:-0}" -lt 1048576 ] 2>/dev/null; then
				sysctl -w net.core.rmem_max=1048576 >/dev/null 2>&1 || true
			fi
		fi
		if [ "$flow_offload" = 1 ]; then
			local _fo_block="" _fw_z _fw_fc _fo_mw=0 _fo_ms _fo_mi="${ARK_ROOT:-}/etc/init.d/mwan3"
			if ark_einat_configured 2>/dev/null; then
				_fo_block="Full Cone NAT (einat-ebpf)"
			else
				_fw_fc="$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)"
				if [ "$_fw_fc" = "1" ] || [ "$_fw_fc" = "2" ]; then
					_fo_block="Full Cone NAT"
				elif is_fw3; then
					_fw_z="$(firewall_wan_zone_section 2>/dev/null || true)"
					[ -n "$_fw_z" ] && [ "$(uci -q get "firewall.${_fw_z}.fullcone" 2>/dev/null || echo 0)" = "1" ] && _fo_block="Full Cone NAT"
				fi
			fi
			if [ -z "$_fo_block" ]; then
				case "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" in
					ipv6_only) _fo_block="NAT64 Jool (IPv6-Only)" ;;
					ipv6_clat) _fo_block="IPv6 CLAT (464XLAT/WARP)" ;;
				esac
			fi
			if [ -z "$_fo_block" ] && command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running 2>/dev/null; then
				_fo_block="NAT64 Jool"
			fi
			if [ -z "$_fo_block" ] && command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
				_fo_block="Tunel WAN / Speedify / VPN"
			fi
			if [ -z "$_fo_block" ] && command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; then
				_fo_block="Limites de banda por dispositivo"
			fi
			if [ -z "$_fo_block" ] && [ -f "${ARK_ROOT:-}/etc/config/mwan3" ] && \
			   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   { [ -n "${ARK_ROOT:-}" ] || { [ -x "$_fo_mi" ] && "$_fo_mi" enabled >/dev/null 2>&1; }; }; then
				for _fo_ms in $(uci -q show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
					[ "$(uci -q get "mwan3.${_fo_ms}.enabled" 2>/dev/null || echo 0)" = "1" ] && _fo_mw=$((_fo_mw + 1))
				done
				[ "$_fo_mw" -ge 2 ] && _fo_block="Multi-WAN (mwan3)"
			fi

			if [ -n "$_fo_block" ]; then
				uci -q set firewall.@defaults[0].flow_offloading=0
				uci -q set firewall.@defaults[0].flow_offloading_hw=0
				uci commit firewall
				/etc/init.d/firewall reload >/dev/null 2>&1 || true
				[ -z "${ARK_ROOT:-}" ] && command -v nft >/dev/null 2>&1 && nft delete flowtable inet fw4 ft 2>/dev/null || true
				command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
				echo "WARN: Flow Offloading bloqueado enquanto ${_fo_block} esta ativo" >&2
			else
				# Trava de exclusao mutua: Fastpath/Flow Offloading desvia o trafego do kernel e quebra o SQM/CAKE.
				# Desativa SQM em todas as filas ativas e sincroniza user_disabled (AL-ARK-021 / WAN-06).
				local _had_sqm_on=0
				for s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.]*\)\.enabled=.1.$/\1/p'); do
					uci -q set "sqm.$s.enabled=0"
					_had_sqm_on=1
				done
				uci commit sqm 2>/dev/null || true
				if [ "$_had_sqm_on" = "1" ]; then
					command -v ark_sqm_sync_feature_state >/dev/null 2>&1 && ark_sqm_sync_feature_state 0 >/dev/null 2>&1 || true
					command -v ark_sync_gaming_ports_and_bql >/dev/null 2>&1 && ark_sync_gaming_ports_and_bql >/dev/null 2>&1 || true
				fi
				/etc/init.d/sqm stop >/dev/null 2>&1 || true
				enable_sqm=0

				touch "${ARK_ROOT}/etc/config/equipe_perf" 2>/dev/null || true
				uci -q set equipe_perf.settings=perf 2>/dev/null || true
				uci -q set equipe_perf.settings.flow_offload_user_disabled='0'
				uci -q commit equipe_perf 2>/dev/null || true

				if command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; then
					# Em Qualcomm QSDK (qca-nss-ecm / Predator T7), o motor nativo ECM/PPE ja acelera em silicio.
					# Manter flow_offloading=0/flow_offloading_hw=0 evita conflito xt_FLOWOFFLOAD vs qca-nss-ecm.
					uci -q set firewall.@defaults[0].flow_offloading=0
					uci -q set firewall.@defaults[0].flow_offloading_hw=0
				else
					uci -q set firewall.@defaults[0].flow_offloading=1
					# Detecta aceleracao em silicio MediaTek Filogic PPE / WED, MT7621 PPE ou Qualcomm IPQ NSS/PPE
					# Guard de tuneis: DS-Lite/MAP/464XLAT/WireGuard default-route bloqueiam PPE em hardware
					has_ppe=0
					ark_has_ppe_offload && ! ark_has_tunnel_wan && has_ppe=1
					if [ "$has_ppe" = 1 ]; then
						uci -q set firewall.@defaults[0].flow_offloading_hw=1
					else
						uci -q set firewall.@defaults[0].flow_offloading_hw=0
					fi
					if [ "$(uci -q get sqm.ark_offload_snapshot 2>/dev/null || true)" = "state" ]; then
						uci -q set sqm.ark_offload_snapshot.saved_flow_offloading=1
						uci -q set "sqm.ark_offload_snapshot.saved_flow_offloading_hw=$has_ppe"
						uci commit sqm 2>/dev/null || true
					fi
				fi
				uci commit firewall
				command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
				/etc/init.d/firewall reload >/dev/null 2>&1 || true
			fi
		elif [ "$flow_offload" = 0 ]; then
			touch "${ARK_ROOT}/etc/config/equipe_perf" 2>/dev/null || true
			uci -q set equipe_perf.settings=perf 2>/dev/null || true
			uci -q set equipe_perf.settings.flow_offload_user_disabled='1'
			uci -q commit equipe_perf 2>/dev/null || true

			uci -q set firewall.@defaults[0].flow_offloading=0
			uci -q set firewall.@defaults[0].flow_offloading_hw=0
			uci commit firewall
			[ -z "${ARK_ROOT:-}" ] && command -v nft >/dev/null 2>&1 && nft delete flowtable inet fw4 ft 2>/dev/null || true
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
		if [ "$irqbalance" = 1 ]; then
			if ark_has_native_hw_queues; then
				:
			else
				[ -x /etc/init.d/irqbalance ] || { echo 'IRQ Balance nao instalado' >&2; exit 3; }
				/etc/init.d/irqbalance enable >/dev/null 2>&1 || true
				/etc/init.d/irqbalance start >/dev/null 2>&1 || { echo 'Nao foi possivel iniciar IRQ Balance' >&2; exit 3; }
			fi
		elif [ "$irqbalance" = 0 ]; then
			[ ! -x /etc/init.d/irqbalance ] || { /etc/init.d/irqbalance stop >/dev/null 2>&1 || true; /etc/init.d/irqbalance disable >/dev/null 2>&1 || true; }
		fi
		sqm_changed=0
		sqm_section="$(sqm_section_for_network "$iface")" || { echo 'Mapeamento SQM invalido' >&2; exit 2; }
		wan_device="$(sqm_device_for_network "$iface")"
		valid_net_device "$wan_device" || { echo "Dispositivo SQM invalido para $iface" >&2; exit 2; }
		if [ "$enable_sqm" = 1 ]; then
			# AL-ARK-021 / WAN-06: gravar user_disabled=0 ANTES de subir daemon e salvar snapshot de offload
			command -v ark_sqm_sync_feature_state >/dev/null 2>&1 && ark_sqm_sync_feature_state 1 >/dev/null 2>&1 || true
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.enabled=1"
			sqm_changed=1
		elif [ "$enable_sqm" = 0 ] && uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
			# Honra enable_sqm=0 mesmo quando flow_offload=0 (L3-P0-209)
			uci -q set "sqm.$sqm_section.enabled=0"
			sqm_changed=1
		elif uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
			cur_sqm_dev="$(uci -q get "sqm.$sqm_section.interface")"
			if [ "$cur_sqm_dev" != "$wan_device" ]; then
				uci -q set "sqm.$sqm_section.interface=$wan_device"
				sqm_changed=1
			fi
		fi
		if [ -n "$sqm_upload" ] && uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.upload=$sqm_upload"
			sqm_changed=1
		fi
		if [ -n "$sqm_download" ] && uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.download=$sqm_download"
			sqm_changed=1
		fi
		if [ -n "$sqm_download" ] || [ -n "$sqm_upload" ]; then
			local _opt_pdl _opt_pul
			_opt_pdl="$(uci -q get "network.$iface.ark_plan_dl_kbps" 2>/dev/null || echo 0)"
			_opt_pul="$(uci -q get "network.$iface.ark_plan_ul_kbps" 2>/dev/null || echo 0)"
			if [ "${_opt_pdl:-0}" = "0" ] && [ "${_opt_pul:-0}" = "0" ]; then
				ark_wan_plan_sync_from_sqm "$sqm_section" "${sqm_download:-0}" "${sqm_upload:-0}" "exact"
			fi
		fi
		if [ -n "$linklayer_profile" ] && ! { [ "$flow_offload" = 1 ] && [ "$linklayer_profile" = "none" ]; }; then
			if uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
				s="$sqm_section"
				case "$linklayer_profile" in
					none) _ark_apply_sqm_framing_to_section "$s" none 0 0 none ;;
					docsis_18) _ark_apply_sqm_framing_to_section "$s" ethernet 18 64 none ;;
					ptm_22) _ark_apply_sqm_framing_to_section "$s" ethernet 22 64 ptm ;;
					ptm_30) _ark_apply_sqm_framing_to_section "$s" ethernet 30 64 ptm ;;
					ptm_34) _ark_apply_sqm_framing_to_section "$s" ethernet 34 64 ptm ;;
					ftth_38) _ark_apply_sqm_framing_to_section "$s" ethernet 38 84 none ;;
					ftth_42) _ark_apply_sqm_framing_to_section "$s" ethernet 42 84 none ;;
					ftth_48) _ark_apply_sqm_framing_to_section "$s" ethernet 48 84 none ;;
					ftth_52) _ark_apply_sqm_framing_to_section "$s" ethernet 52 84 none ;;
					pppoe_28) _ark_apply_sqm_framing_to_section "$s" ethernet 28 84 none ;;
					vlan_34) _ark_apply_sqm_framing_to_section "$s" ethernet 34 84 none ;;
					vdsl_44) _ark_apply_sqm_framing_to_section "$s" ethernet 44 84 none ;;
					atm) _ark_apply_sqm_framing_to_section "$s" atm 44 0 none ;;
					atm_32) _ark_apply_sqm_framing_to_section "$s" atm 32 0 none ;;
					atm_10) _ark_apply_sqm_framing_to_section "$s" atm 10 0 none ;;
					atm_14) _ark_apply_sqm_framing_to_section "$s" atm 14 0 none ;;
				esac
				sqm_changed=1
			fi
		fi
		uci -q get equipe_dashboard.wan_profiles >/dev/null 2>&1 || uci -q set equipe_dashboard.wan_profiles=wan_profiles
		if [ -n "$preset" ]; then
			uci -q set "equipe_dashboard.wan_profiles.$iface=$preset"
			[ "$(uci -q get "sqm.$sqm_section.enabled" 2>/dev/null)" = "1" ] && sqm_changed=1
		fi
		uci commit equipe_dashboard
		if [ "$sqm_changed" = 1 ]; then
			uci commit sqm
			# WAN-06: checar TODAS as filas SQM antes de chamar sqm stop (nao matar outras WANs em Multi-WAN)
			local _opt_any_sqm_left=0
			for s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
				[ "$(uci -q get "sqm.$s.enabled" 2>/dev/null || echo 0)" = "1" ] && { _opt_any_sqm_left=1; break; }
			done
			if [ "$_opt_any_sqm_left" = "1" ]; then
				command -v ark_sqm_sync_feature_state >/dev/null 2>&1 && ark_sqm_sync_feature_state 1 >/dev/null 2>&1 || true
				command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload >/dev/null 2>&1 || true
				if command -v ark_sqm_restart_with_accel >/dev/null 2>&1; then
					ark_sqm_restart_with_accel >/dev/null 2>&1 || true
				else
					/etc/init.d/sqm restart >/dev/null 2>&1 || true
					command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq >/dev/null 2>&1 || true
				fi
			else
				command -v ark_sqm_sync_feature_state >/dev/null 2>&1 && ark_sqm_sync_feature_state 0 >/dev/null 2>&1 || true
				[ -x /etc/init.d/sqm ] && /etc/init.d/sqm stop >/dev/null 2>&1 || true
				command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload >/dev/null 2>&1 || true
			fi
			command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
			command -v ark_sync_gaming_ports_and_bql >/dev/null 2>&1 && ark_sync_gaming_ports_and_bql >/dev/null 2>&1 || true
		fi
		wan_dev="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname")"
		wan_l3_dev="$(sqm_device_for_network "$iface")"
		[ -n "$wan_dev" ] || wan_dev="$wan_l3_dev"
		[ -n "$wan_l3_dev" ] || wan_l3_dev="$wan_dev"
		valid_net_device "$wan_dev" || { echo "Dispositivo fisico invalido para $iface" >&2; exit 2; }
		local cur_wan_proto="$(uci -q get "network.$iface.proto")"
		local prev_dev_mtu="$(uci -q get "network.$iface.device_mtu")"
		local prev_wan_mtu="$(uci -q get "network.$iface.mtu")"
		if [ "$mtu_mode" = "manual" ]; then
			case "$manual_mtu" in
				''|*[!0-9]*) echo 'MTU Manual invalido (informe entre 1280 e 2000)' >&2; exit 2 ;;
			esac
			if [ "$manual_mtu" -lt 1280 ] || [ "$manual_mtu" -gt 2000 ]; then
				echo 'MTU Manual fora do intervalo permitido (1280 a 2000)' >&2
				exit 2
			fi
			uci -q set "equipe_dashboard.wan_profiles.${iface}_mtu_mode=manual"
			uci -q set "equipe_dashboard.wan_profiles.${iface}_manual_mtu=$manual_mtu"
			uci -q set "network.$iface.mtu=$manual_mtu"
			# RFC 4638: em PPPoE com manual_mtu >= 1500, device_mtu fisico requer +8 bytes de overhead PPPoE (L3-P0-209)
			_need_phys_mtu="$manual_mtu"
			if [ "$cur_wan_proto" = pppoe ] && [ "$manual_mtu" -ge 1500 ]; then
				_need_phys_mtu=$((manual_mtu + 8))
			fi
			if [ "$_need_phys_mtu" -gt 1500 ]; then
				if ark_ensure_phys_device_mtu "$wan_dev" "$_need_phys_mtu"; then
					uci -q set "network.$iface.device_mtu=$_need_phys_mtu"
				else
					echo "Driver ou hardware nao suporta MTU $_need_phys_mtu na porta $wan_dev" >&2
					exit 2
				fi
			else
				uci -q delete "network.$iface.device_mtu"
				ark_ensure_phys_device_mtu "$wan_dev" 1500
			fi
			printf '%s\n' "$manual_mtu" > "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
			[ -n "${ARK_ROOT:-}" ] && printf '%s\n' "$manual_mtu" > "${ARK_ROOT}/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
			if [ -n "$wan_l3_dev" ]; then
				if [ -n "${ARK_ROOT:-}" ] && [ -d "${ARK_ROOT}/sys/class/net/$wan_l3_dev" ]; then
					printf '%s\n' "$manual_mtu" > "${ARK_ROOT}/sys/class/net/$wan_l3_dev/mtu" 2>/dev/null || true
				elif [ -z "${ARK_ROOT:-}" ] && [ -d "/sys/class/net/$wan_l3_dev" ]; then
					ip link set "$wan_l3_dev" mtu "$manual_mtu" 2>/dev/null || true
				fi
			fi
			uci commit network
		elif [ "$mtu_mode" = "auto" ] && { [ -z "$baby_jumbo" ] || [ "$baby_jumbo" = "probe" ]; }; then
			uci -q set "equipe_dashboard.wan_profiles.${iface}_mtu_mode=auto"
			uci -q delete "equipe_dashboard.wan_profiles.${iface}_manual_mtu"
			case "$cur_wan_proto" in
				dslite|map|464xlat|6rd|6in4)
					# WAN-02: preservar MTU de tuneis L3 (ex.: 1460/1480)
					uci -q delete "network.$iface.device_mtu"
					[ -n "$prev_wan_mtu" ] || uci -q set "network.$iface.mtu=1460"
					;;
				*)
					local detected_mtu=""
					detected_mtu="$(ark_probe_path_mtu "$iface")"
					case "$detected_mtu" in ''|*[!0-9]*) detected_mtu=1492 ;; esac
					if [ "$detected_mtu" -eq 1500 ] && [ "$cur_wan_proto" = pppoe ]; then
						if ark_ensure_phys_device_mtu "$wan_dev" 1508; then
							uci -q set "network.$iface.mtu=1500"
							uci -q set "network.$iface.device_mtu=1508"
						else
							detected_mtu=1492
							uci -q set "network.$iface.mtu=1492"
							uci -q delete "network.$iface.device_mtu"
							ark_ensure_phys_device_mtu "$wan_dev" 1500
						fi
					elif [ "$detected_mtu" -lt 1500 ]; then
						uci -q set "network.$iface.mtu=$detected_mtu"
						uci -q delete "network.$iface.device_mtu"
						ark_ensure_phys_device_mtu "$wan_dev" 1500
					else
						uci -q delete "network.$iface.device_mtu"
						ark_ensure_phys_device_mtu "$wan_dev" 1500
						[ "$cur_wan_proto" != pppoe ] && uci -q delete "network.$iface.mtu"
					fi
					printf '%s\n' "$detected_mtu" > "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
					[ -n "${ARK_ROOT:-}" ] && printf '%s\n' "$detected_mtu" > "${ARK_ROOT}/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
					;;
			esac
			uci commit network
		elif [ "$baby_jumbo" = 1 ]; then
			if [ "$mtu_mode" = "auto" ]; then
				uci -q set "equipe_dashboard.wan_profiles.${iface}_mtu_mode=auto"
				uci -q delete "equipe_dashboard.wan_profiles.${iface}_manual_mtu"
			fi
			if [ "$cur_wan_proto" = pppoe ]; then
				if ark_ensure_phys_device_mtu "$wan_dev" 1508; then
					uci -q set "network.$iface.mtu=1500"
					uci -q set "network.$iface.device_mtu=1508"
					uci commit network
					if [ -z "${ARK_ROOT:-}" ]; then
						if [ "$prev_dev_mtu" != "1508" ] || [ "$prev_wan_mtu" != "1500" ]; then
							ubus call network reload >/dev/null 2>&1 || true
						fi
					elif [ -d "${ARK_ROOT}/sys/class/net/pppoe-$iface" ]; then
						printf '1500\n' > "${ARK_ROOT}/sys/class/net/pppoe-$iface/mtu" 2>/dev/null || true
					fi
				else
					if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
						uci -q delete "network.$iface.mtu"
					else
						uci -q set "network.$iface.mtu=1492"
					fi
					uci -q delete "network.$iface.device_mtu"
					printf '1492\n' > "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
					uci commit network
				fi
			else
				ark_ensure_phys_device_mtu "$wan_dev" 1500
				uci -q delete "network.$iface.device_mtu"
				case "$cur_wan_proto" in
					dslite|map|464xlat|6rd|6in4) ;;
					*) [ "$(uci -q get "network.$iface.mtu")" = "1492" ] && uci -q delete "network.$iface.mtu" ;;
				esac
				rm -f "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
				uci commit network
			fi
		elif [ "$baby_jumbo" = 0 ]; then
			if [ "$mtu_mode" = "auto" ]; then
				uci -q set "equipe_dashboard.wan_profiles.${iface}_mtu_mode=auto"
				uci -q delete "equipe_dashboard.wan_profiles.${iface}_manual_mtu"
			fi
			if [ "$cur_wan_proto" = pppoe ]; then
				if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
					uci -q delete "network.$iface.mtu"
				else
					uci -q set "network.$iface.mtu=1492"
				fi
				if [ -z "${ARK_ROOT:-}" ]; then
					ip link set "pppoe-$iface" mtu 1492 >/dev/null 2>&1 || true
				elif [ -d "${ARK_ROOT}/sys/class/net/pppoe-$iface" ]; then
					printf '1492\n' > "${ARK_ROOT}/sys/class/net/pppoe-$iface/mtu" 2>/dev/null || true
				fi
			else
				case "$cur_wan_proto" in
					dslite|map|464xlat|6rd|6in4) ;;
					*) uci -q delete "network.$iface.mtu" ;;
				esac
			fi
			uci -q delete "network.$iface.device_mtu"
			ark_ensure_phys_device_mtu "$wan_dev" 1500
			rm -f "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
			uci commit network
			if [ -z "${ARK_ROOT:-}" ] && { [ "$prev_dev_mtu" = "1508" ] || [ "$prev_wan_mtu" = "1500" ]; }; then
				ubus call network reload >/dev/null 2>&1 || true
			fi
		fi
		command -v ark_ensure_wan_mtu_fix >/dev/null 2>&1 && ark_ensure_wan_mtu_fix
		command -v ark_sync_lan_ipv6_ra_mtu >/dev/null 2>&1 && ark_sync_lan_ipv6_ra_mtu
		if [ -n "$igmp_snooping" ]; then
			case "$igmp_snooping" in 1|true) igmp_val=1 ;; *) igmp_val=0 ;; esac
			uci -q set "network.lan.igmp_snooping=$igmp_val"
			uci -q set "network.lan.multicast_querier=$igmp_val"
			for s in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get "network.$s.name")" = "br-lan" ]; then
					uci -q set "network.$s.igmp_snooping=$igmp_val"
				fi
			done
			uci commit network 2>/dev/null || true
			if [ -f /sys/class/net/br-lan/bridge/multicast_snooping ]; then
				echo "$igmp_val" > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
			fi
		fi
		uci -q get equipe_dashboard.wan_profiles >/dev/null 2>&1 || uci -q set equipe_dashboard.wan_profiles=wan_profiles
		[ -n "$preset" ] && uci -q set "equipe_dashboard.wan_profiles.$iface=$preset"
		uci commit equipe_dashboard
		echo 'ok'
		;;
	pppoe-profiles-list)
		_ark_pppoe_profiles_json
		;;
	pppoe-profile-save)
		shift
		pname=""; puser=""; ppass=""; pmac=""; pmodem_ip=""
		pvlan=""; pvlan_set=0; pdl=""; pdl_set=0; pul=""; pul_set=0
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				name) valid_plain "$value" 48 || { echo 'Nome do perfil invalido' >&2; exit 2; }; pname="$value" ;;
				username) valid_plain "$value" 96 || { echo 'Usuario PPPoE invalido' >&2; exit 2; }; puser="$value" ;;
				password) valid_plain "$value" 128 || { echo 'Senha PPPoE invalida' >&2; exit 2; }; ppass="$value" ;;
				macaddr)
					if [ -n "$value" ]; then
						clean_mac="$(printf '%s' "$value" | tr '-' ':' | tr 'a-f' 'A-F' | tr -d ' ')"
						valid_mac_anycase "$clean_mac" || { echo 'MAC do perfil invalido' >&2; exit 2; }
						pmac="$clean_mac"
					fi
					;;
				modem_ip)
					if [ -n "$value" ]; then
						clean_mip="$(printf '%s' "$value" | tr -d ' ,;\t\r\n')"
						valid_ipv4 "$clean_mip" || { echo 'IP da ONU invalido' >&2; exit 2; }
						pmodem_ip="$clean_mip"
					fi
					;;
				vlan)
					case "$value" in
						''|0|none|off|disabled) pvlan=''; pvlan_set=1 ;;
						[1-9]|[1-9][0-9]|[1-9][0-9][0-9]|[1-3][0-9][0-9][0-9]|40[0-8][0-9]|409[0-4])
							pvlan="$value"
							pvlan_set=1
							;;
						*) echo 'VLAN ID invalido (deve ser entre 1 e 4094)' >&2; exit 2 ;;
					esac
					;;
				plan_dl)
					pdl_set=1
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade de download contratada invalida' >&2; exit 2; }
					pdl="$value"
					;;
				plan_ul)
					pul_set=1
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade de upload contratada invalida' >&2; exit 2; }
					pul="$value"
					;;
			esac
		done
		[ -n "$pname" ] || { echo 'Nome do perfil obrigatorio' >&2; exit 2; }
		sec_slug="$(printf '%s' "$pname" | tr -c 'a-zA-Z0-9_' '_' | tr 'A-Z' 'a-z' | sed 's/^_*//; s/_*$//')"
		[ -n "$sec_slug" ] || sec_slug="pppoe_$(date +%s)"
		sec_id="prof_${sec_slug}"
		if [ "$(uci -q get "equipe_dashboard.$sec_id" 2>/dev/null || true)" = "pppoe_profile" ]; then
			existing_pname="$(uci -q get "equipe_dashboard.$sec_id.name" 2>/dev/null || true)"
			if [ "$existing_pname" != "$pname" ]; then
				prof_idx=2
				while [ -n "$(uci -q get "equipe_dashboard.prof_${sec_slug}_${prof_idx}" 2>/dev/null || true)" ]; do
					existing_pname="$(uci -q get "equipe_dashboard.prof_${sec_slug}_${prof_idx}.name" 2>/dev/null || true)"
					[ "$existing_pname" = "$pname" ] && break
					prof_idx=$((prof_idx + 1))
				done
				sec_id="prof_${sec_slug}_${prof_idx}"
			fi
		fi
		uci -q set "equipe_dashboard.$sec_id=pppoe_profile"
		uci -q set "equipe_dashboard.$sec_id.name=$pname"
		uci -q set "equipe_dashboard.$sec_id.username=$puser"
		uci -q set "equipe_dashboard.$sec_id.password=$ppass"
		if [ -n "$pmac" ]; then
			uci -q set "equipe_dashboard.$sec_id.macaddr=$pmac"
		else
			uci -q delete "equipe_dashboard.$sec_id.macaddr" 2>/dev/null || true
		fi
		if [ -n "$pmodem_ip" ]; then
			uci -q set "equipe_dashboard.$sec_id.modem_ip=$pmodem_ip"
		else
			uci -q delete "equipe_dashboard.$sec_id.modem_ip" 2>/dev/null || true
		fi
		if [ "$pvlan_set" = 1 ]; then
			if [ -n "$pvlan" ]; then
				uci -q set "equipe_dashboard.$sec_id.vlan=$pvlan"
				uci -q set "equipe_dashboard.$sec_id.vlan_mode=custom"
			else
				uci -q delete "equipe_dashboard.$sec_id.vlan" 2>/dev/null || true
				uci -q set "equipe_dashboard.$sec_id.vlan_mode=none"
			fi
		fi
		if [ "$pdl_set" = 1 ]; then
			if [ "$pdl" -gt 0 ]; then
				uci -q set "equipe_dashboard.$sec_id.plan_dl=$pdl"
			else
				uci -q delete "equipe_dashboard.$sec_id.plan_dl" 2>/dev/null || true
			fi
		fi
		if [ "$pul_set" = 1 ]; then
			if [ "$pul" -gt 0 ]; then
				uci -q set "equipe_dashboard.$sec_id.plan_ul=$pul"
			else
				uci -q delete "equipe_dashboard.$sec_id.plan_ul" 2>/dev/null || true
			fi
		fi
		uci commit equipe_dashboard
		chmod 600 "${ARK_ROOT:-}/etc/config/network" "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
		_ark_pppoe_profiles_json
		;;
	pppoe-profile-delete)
		sec_id="$2"
		[ -n "$sec_id" ] || { echo 'ID do perfil obrigatorio' >&2; exit 2; }
		[ "$(uci -q get "equipe_dashboard.$sec_id")" = "pppoe_profile" ] || { echo 'Perfil invalido' >&2; exit 3; }
		uci -q delete "equipe_dashboard.$sec_id"
		uci commit equipe_dashboard
		_ark_pppoe_profiles_json
		;;
	pppoe-profile-apply)
		local _pa_id="" _pa_if="wan" _pa_pair _pa_k _pa_v _pa_u _pa_p _pa_mac _pa_mip _pa_vl _pa_vm _pa_dl _pa_ul _pa_dev
		shift
		for _pa_pair in "$@"; do
			case "$_pa_pair" in
				id=*) _pa_id="${_pa_pair#*=}" ;;
				iface=*) _pa_if="${_pa_pair#*=}" ;;
				*=*) ;;
				*) [ -z "$_pa_id" ] && _pa_id="$_pa_pair" || _pa_if="$_pa_pair" ;;
			esac
		done
		[ -n "$_pa_id" ] || { echo 'ID do perfil obrigatorio' >&2; exit 2; }
		[ "$(uci -q get "equipe_dashboard.$_pa_id")" = "pppoe_profile" ] || { echo 'Perfil invalido' >&2; exit 3; }
		_pa_u="$(uci -q get "equipe_dashboard.$_pa_id.username" 2>/dev/null || true)"
		_pa_p="$(uci -q get "equipe_dashboard.$_pa_id.password" 2>/dev/null || true)"
		_pa_mac="$(uci -q get "equipe_dashboard.$_pa_id.macaddr" 2>/dev/null || true)"
		_pa_mip="$(uci -q get "equipe_dashboard.$_pa_id.modem_ip" 2>/dev/null || true)"
		_pa_vl="$(uci -q get "equipe_dashboard.$_pa_id.vlan" 2>/dev/null || true)"
		_pa_vm="$(uci -q get "equipe_dashboard.$_pa_id.vlan_mode" 2>/dev/null || true)"
		_pa_dl="$(uci -q get "equipe_dashboard.$_pa_id.plan_dl" 2>/dev/null || true)"
		_pa_ul="$(uci -q get "equipe_dashboard.$_pa_id.plan_ul" 2>/dev/null || true)"
		_pa_dev="$(uci -q get "network.$_pa_if.ark_phys_port" || uci -q get "network.$_pa_if.device" || echo eth1)"
		set -- wan-save "iface=$_pa_if" mode=wan "device=$_pa_dev" proto=pppoe "username=$_pa_u" "password=$_pa_p" "macaddr=$_pa_mac" "modem_ip=$_pa_mip"
		if [ -n "$_pa_vl" ] || [ "$_pa_vm" = "none" ]; then
			set -- "$@" "vlan=$_pa_vl"
		fi
		[ -n "$_pa_dl" ] && set -- "$@" "plan_dl=$_pa_dl"
		[ -n "$_pa_ul" ] && set -- "$@" "plan_ul=$_pa_ul"
		handle_network "$@"
		;;
	pppoe-xray)
		shift
		ark_pppoe_xray_json "${1:-wan}"
		;;
	pppoe-log)
		shift
		req_if="all"
		case "${1:-}" in
			wan|wan[2-9]|wan[1-9][0-9]|all)
				req_if="$1"
				shift
				;;
		esac
		count="${1:-150}"
		case "$count" in ''|*[!0-9]*) count=150 ;; esac
		[ "$count" -ge 10 ] || count=10
		[ "$count" -le 500 ] || count=500
		raw_log=''
		if [ -n "${ARK_ROOT:-}" ] && [ -r "${ARK_ROOT}/var/log/messages" ]; then
			raw_log="$(grep -E "pppd|pppoe|Interface 'wan" "${ARK_ROOT}/var/log/messages" 2>/dev/null || true)"
		elif command -v logread >/dev/null 2>&1; then
			raw_log="$(logread 2>/dev/null | grep -E "pppd|pppoe|Interface 'wan" || true)"
		elif [ -r /var/log/messages ]; then
			raw_log="$(grep -E "pppd|pppoe|Interface 'wan" /var/log/messages 2>/dev/null || true)"
		else
			raw_log="$(dmesg 2>/dev/null | grep -E "pppd|pppoe" || true)"
		fi
		out=''
		if [ -n "$raw_log" ]; then
			if [ "$req_if" = "all" ]; then
				out="$(printf '%s\n' "$raw_log" | tail -n "$count")"
			else
				req_dev="$(uci -q get "network.${req_if}.device" || uci -q get "network.${req_if}.ifname" || true)"
				out="$(printf '%s\n' "$raw_log" | awk -v rif="$req_if" -v rdev="$req_dev" '
					function has_tok(line, tok,    pos, before, after, nxt) {
						if (tok == "") return 0
						pos = index(line, tok)
						while (pos > 0) {
							before = (pos > 1) ? substr(line, pos - 1, 1) : ""
							nxt = pos + length(tok)
							after = (nxt <= length(line)) ? substr(line, nxt, 1) : ""
							if ((before == "" || before ~ /[^A-Za-z0-9_.-]/) && (after == "" || after ~ /[^A-Za-z0-9_.-]/)) {
								return 1
							}
							line = substr(line, pos + 1)
							pos = index(line, tok)
						}
						return 0
					}
					{
						lines[NR] = $0
						pid = ""
						if (match($0, /pppd\[[0-9]+\]/)) {
							pid = substr($0, RSTART, RLENGTH)
						}
						if (has_tok($0, "pppoe-" rif) || has_tok($0, "ipparam " rif) || index($0, "Interface \047" rif "\047") || has_tok($0, rdev)) {
							match_line[NR] = 1
							if (pid != "") want_pid[pid] = 1
						} else if ($0 ~ /pppoe-wan[0-9]*/ || $0 ~ /ipparam wan[0-9]*/ || $0 ~ /Interface \047wan[0-9]*\047/) {
							if (pid != "") other_pid[pid] = 1
						}
					}
					END {
						has_want = 0
						for (p in want_pid) { has_want = 1; break }
						for (i = 1; i <= NR; i++) {
							l = lines[i]
							pid = ""
							if (match(l, /pppd\[[0-9]+\]/)) pid = substr(l, RSTART, RLENGTH)
							if (match_line[i]) {
								print l
							} else if (pid != "" && want_pid[pid]) {
								print l
							} else if (!has_want && pid != "" && !other_pid[pid] && rif == "wan") {
								print l
							}
						}
					}
				' | tail -n "$count")"
			fi
		fi
		if [ -z "$out" ]; then
			if { [ "$req_if" != "all" ] && [ -d "${ARK_ROOT:-}/sys/class/net/pppoe-${req_if}" ]; } || \
			   { [ "$req_if" = "all" ] && { [ -d "${ARK_ROOT:-}/sys/class/net/pppoe-wan" ] || [ -d "${ARK_ROOT:-}/sys/class/net/pppoe-wan2" ]; }; }; then
				echo "[Diagnostico ARK: SESSION_UP — Sessao PPPoE autenticada e operacional]"
				echo "(Nenhum evento PPPoE recente registrado no log do sistema — Conexão ativa e estável sem erros)"
			else
				echo "[Diagnostico ARK: UNKNOWN — Sem eventos PPPoE registrados no buffer de log]"
				echo "(Nenhum evento PPPoE recente registrado no log do sistema)"
			fi
		else
			diag="$(printf '%s\n' "$out" | ark_pppoe_classify_log)"
			diag_code="${diag%%|*}"
			diag_msg="${diag#*|}"
			printf '[Diagnostico ARK: %s — %s]\n%s\n' "$diag_code" "$diag_msg" "$out"
		fi
		;;
	ping-target-get)
		target="$(uci -q get equipe_dashboard.main.ping_target || printf 'cloudflare')"
		custom_ip="$(uci -q get equipe_dashboard.main.ping_custom_ip || true)"
		case "$target" in
			cloudflare)    resolved="1.1.1.1"; label="Cloudflare (1.1.1.1)" ;;
			google)        resolved="8.8.8.8"; label="Google (8.8.8.8)" ;;
			quad9)         resolved="9.9.9.9"; label="Quad9 (9.9.9.9)" ;;
			cloudflare_v6) resolved="2606:4700:4700::1111"; label="Cloudflare IPv6 (2606:4700:4700::1111)" ;;
			google_v6)     resolved="2001:4860:4860::8888"; label="Google IPv6 (2001:4860:4860::8888)" ;;
			quad9_v6)      resolved="2620:fe::fe"; label="Quad9 IPv6 (2620:fe::fe)" ;;
			custom)        resolved="${custom_ip:-1.1.1.1}"; label="Custom ($resolved)" ;;
			isp)
				resolved="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
				[ -n "$resolved" ] || resolved="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].ptpaddress' 2>/dev/null)"
				[ -n "$resolved" ] || resolved="$(uci -q get network.wan.gateway || true)"
				[ -n "$resolved" ] || resolved="dinamico"
				label="Gateway da Operadora ($resolved)"
				;;
			registro_br) target="cloudflare"; resolved="1.1.1.1"; label="Cloudflare (1.1.1.1)" ;;
			*) target="cloudflare"; resolved="1.1.1.1"; label="Cloudflare (1.1.1.1)" ;;
		esac
		printf '{"target":"%s","custom_ip":"%s","resolved_ip":"%s","label":"%s"}\n' \
			"$(json_escape "$target")" "$(json_escape "$custom_ip")" "$(json_escape "$resolved")" "$(json_escape "$label")"
		;;
	ping-target-set)
		target="$2"
		custom_ip="$3"
		case "$target" in
			cloudflare|google|quad9|cloudflare_v6|google_v6|quad9_v6|isp|custom) ;;
			registro_br) target="cloudflare" ;;
			*) target="cloudflare" ;;
		esac
		uci -q set equipe_dashboard.main=settings
		uci -q set equipe_dashboard.main.ping_target="$target"
		if [ "$target" = "custom" ] && [ -n "$custom_ip" ]; then
			# WAN-22: bloqueia '-' inicial (flag injection em /bin/ping e mwan3)
			printf '%s' "$custom_ip" | grep -Eq '^[a-zA-Z0-9][a-zA-Z0-9.:_-]{0,63}$' || { echo 'Alvo de ping personalizado invalido' >&2; exit 2; }
			clean_ip="$custom_ip"
			uci -q set equipe_dashboard.main.ping_custom_ip="$clean_ip"
		else
			uci -q delete equipe_dashboard.main.ping_custom_ip 2>/dev/null || true
		fi
		uci commit equipe_dashboard
		track_ips="$(get_configured_ping_track_ips)"
		if [ -f /etc/config/mwan3 ]; then
			for mw in $(uci -q show mwan3 2>/dev/null | grep '=interface' | cut -d. -f2 | cut -d= -f1); do
				_mw_fam="$(uci -q get "mwan3.$mw.family" 2>/dev/null || echo 'ipv4')"
				[ "$_mw_fam" = "ipv6" ] && continue
				uci -q delete "mwan3.$mw.track_ip" 2>/dev/null || true
				for tip in $track_ips; do
					valid_ipv4 "$tip" && uci -q add_list "mwan3.$mw.track_ip=$tip"
				done
			done
			uci commit mwan3 2>/dev/null || true
			# WAN-13: nunca religar mwan3 se Speedify conectado, user_disabled=1 ou modo AP/HUB
			if [ -z "${ARK_ROOT:-}" ] && ! ark_is_satellite_or_ap && ! ark_is_hub_mode && \
			   [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ] && \
			   [ -x /usr/sbin/mwan3 ] && [ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 enabled 2>/dev/null; then
				/usr/sbin/mwan3 restart >/dev/null 2>&1 || true
			fi
		fi
		printf '{"ok":true,"target":"%s","custom_ip":"%s","track_ips":"%s"}\n' \
			"$(json_escape "$target")" "$(json_escape "$custom_ip")" "$(json_escape "$track_ips")"
		;;
	sync-ipv6-firewall)
		sync_ipv6_selective_firewall
		echo ok
		;;
	ipv6-status)
		get_ipv6_status
		;;
	ipv6-mode-set)
		set_ipv6_mode "$2"
		rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
		;;
	ipv6-relay-toggle)
		set_ipv6_relay "${2:-0}"
		rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
		;;
	ipv6-device-toggle)
		toggle_ipv6_device "$2" "${3:-0}"
		;;
	ipv6-disable-full)
		backup="$(cleanup_backup)" || { echo 'Falha ao criar backup antes de desativar IPv6' >&2; exit 3; }
		set_ipv6_mode "ipv4_only" >/dev/null 2>&1
		rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
		printf '{"status":"ok","backup":"%s"}\n' "$(json_escape "$backup")"
		;;
	esac
}
