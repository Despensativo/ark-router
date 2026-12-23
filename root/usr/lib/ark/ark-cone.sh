#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# ARK Cone v1.0 — POSIX library for BTF=n eBPF Full Cone NAT1 + Anti-Port-Sweep Shield.
# BusyBox ash safe: zero bashisms, zero eval, fail-closed fw4 validation & rollback.

ARK_CONE_DROPIN_NAME="10-ark-cone.nft"
ARK_CONE_SENSITIVE_PORTS="53, 67, 68, 123, 137-139, 161, 162, 500, 554, 1900, 3702, 4500, 5353, 37777"

_ark_cone_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -c "${ARK_ROOT}/etc/config" -q "$@"
	else
		uci -q "$@"
	fi
}

ark_cone_is_router_mode() {
	_m="$(_ark_cone_uci get equipe_dashboard.main.network_mode 2>/dev/null || true)"
	_r="$(_ark_cone_uci get equipe_dashboard.general.role 2>/dev/null || true)"
	case "$_m:$_r" in
		ap:*|hub:*|*:secondary|*:hub) return 1 ;;
		*) return 0 ;;
	esac
}

ark_cone_wan_zone() {
	_z=""
	if command -v firewall_wan_zone_section >/dev/null 2>&1; then
		_z="$(firewall_wan_zone_section 2>/dev/null || true)"
	fi
	if [ -n "$_z" ]; then
		_zn="$(_ark_cone_uci get "firewall.${_z}.name" 2>/dev/null || true)"
	else
		_zn="wan"
	fi
	case "$_zn" in
		''|*[!a-zA-Z0-9_-]*) _zn="wan" ;;
	esac
	printf '%s\n' "$_zn"
}

ark_cone_wan_l3_dev() {
	_dev=""
	if [ -z "${ARK_ROOT:-}" ] && command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		for _ifc in wan wan2 wan3 wan4; do
			_d="$(ubus call "network.interface.${_ifc}" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
			if [ -n "$_d" ] && [ -d "/sys/class/net/${_d}" ]; then
				_dev="$_d"
				break
			fi
		done
	fi
	if [ -z "$_dev" ] && [ -z "${ARK_ROOT:-}" ] && command -v ip >/dev/null 2>&1; then
		_dev="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev" && $(i+1)!="") {print $(i+1); exit}}')"
	fi
	if [ -z "$_dev" ]; then
		_p="$(_ark_cone_uci get network.wan.proto 2>/dev/null || true)"
		if [ "$_p" = "pppoe" ]; then
			_dev="pppoe-wan"
		else
			_dev="$(_ark_cone_uci get network.wan.device 2>/dev/null || true)"
		fi
	fi
	case "$_dev" in
		''|*[!a-zA-Z0-9._:-]*) _dev="" ;;
	esac
	printf '%s\n' "$_dev"
}

ark_cone_wan_scope_ok() {
	[ "${ARK_CONE_ALLOW_DOUBLE_NAT:-0}" = "1" ] && return 0
	if command -v ark_wan_ipv4_get >/dev/null 2>&1 && command -v ark_classify_ipv4_scope >/dev/null 2>&1; then
		_wip="$(ark_wan_ipv4_get 2>/dev/null || true)"
		_wsc="$(ark_classify_ipv4_scope "$_wip" 2>/dev/null || echo none)"
		[ "$_wsc" = "private" ] && return 1
	fi
	return 0
}

ark_cone_lan_cidrs_csv() {
	_cidrs=""
	if [ -z "${ARK_ROOT:-}" ] && command -v ip >/dev/null 2>&1; then
		for _c in $(ip -4 route show proto kernel scope link 2>/dev/null | awk '$2=="dev" && ($3 ~ /^br-/ || $3 == "wg0") && $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/[0-9]+$/ {print $1}'); do
			case ",$_cidrs," in
				*",$_c,"*) ;;
				*) _cidrs="${_cidrs:+${_cidrs},}${_c}" ;;
			esac
		done
	fi
	[ -n "$_cidrs" ] || _cidrs="192.168.0.0/16,10.0.0.0/8,172.16.0.0/12"
	printf '%s\n' "$_cidrs"
}

ark_cone_excluded_ips_nft() {
	_raw="$(_ark_cone_uci get ark_cone.main.excluded_ips 2>/dev/null || true)"
	_out=""
	for _ip in $(printf '%s' "$_raw" | tr ',' ' '); do
		case "$_ip" in
			[0-9]*.[0-9]*.[0-9]*.[0-9]*)
				case "$_ip" in
					*[!0-9./]*) continue ;;
					*) _out="${_out:+${_out}, }${_ip}" ;;
				esac
				;;
		esac
	done
	printf '%s\n' "$_out"
}

ark_cone_collect_deny_ports_csv() {
	_raw="$(_ark_cone_uci get ark_cone.main.deny_ports 2>/dev/null || true)"
	_out=""
	for _p in $(printf '%s' "$_raw" | tr ',' ' '); do
		case "$_p" in
			''|*[!0-9-]*) continue ;;
			*) _out="${_out:+${_out},}${_p}" ;;
		esac
	done
	printf '%s\n' "$_out"
}

ark_cone_collect_reserve_ports_csv() {
	_out=""
	# Configured WireGuard listen ports
	for _wp in $(_ark_cone_uci show network 2>/dev/null | awk -F= '
		/\.proto=/ { rest=$1; sub(/^network\./,"",rest); sub(/\.proto$/,"",rest); v=$2; gsub(/[\047"]/,"",v); proto[rest]=v }
		/\.listen_port=/ { rest=$1; sub(/^network\./,"",rest); sub(/\.listen_port$/,"",rest); v=$2; gsub(/[\047"]/,"",v); lp[rest]=v }
		END { for (s in lp) if ((proto[s]=="wireguard" || proto[s]=="amneziawg") && lp[s] ~ /^[0-9]+$/) print lp[s] }
	'); do
		_out="${_out:+${_out},}${_wp}"
	done
	# Static UCI UDP DNAT redirect src_dport
	for _dp in $(_ark_cone_uci show firewall 2>/dev/null | awk '
		function unq(s) { gsub(/[\047"]/, "", s); gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
		/^firewall\.[^.=]+=redirect$/ { eq=index($0,"="); s=substr($0,10,eq-10); isr[s]=1; next }
		/^firewall\.[^.=]+\./ {
			r=substr($0,10); d=index(r,"."); s=substr(r,1,d-1); kv=substr(r,d+1); eq=index(kv,"="); k=substr(kv,1,eq-1); v=unq(substr(kv,eq+1))
			if (k=="enabled") en[s]=v
			else if (k=="proto") pr[s]=tolower(v)
			else if (k=="src_dport") sd[s]=v
			else if (k=="target") tg[s]=toupper(v)
		}
		END {
			for (s in isr) {
				if (en[s]=="0" || tg[s]=="SNAT" || sd[s]=="") continue
				if (pr[s]=="" || pr[s] ~ /udp|all|any/) print sd[s]
			}
		}
	' | tr ' :' ',-'); do
		case "$_dp" in
			''|*[!0-9,-]*) continue ;;
			*) _out="${_out:+${_out},}${_dp}" ;;
		esac
	done
	printf '%s\n' "$_out"
}

ark_cone_clean_fw4_dropins() {
	_rp="${ARK_ROOT:-}"
	for _f in "${_rp}/usr/share/nftables.d/chain-pre"/*/"${ARK_CONE_DROPIN_NAME}" \
	          "${_rp}/usr/share/nftables.d/chain-pre"/*/10-ark-einat.nft; do
		[ -f "$_f" ] && rm -f "$_f" 2>/dev/null || true
	done
}

ark_cone_write_fw4_dropins() {
	_mode="${1:-0}"
	_wan_dev="${2:-}"
	_rp="${ARK_ROOT:-}"

	ark_cone_clean_fw4_dropins
	[ "$_mode" = "1" ] || return 0
	[ -n "$_wan_dev" ] || _wan_dev="$(ark_cone_wan_l3_dev)"
	[ -n "$_wan_dev" ] || return 1

	_wz="$(ark_cone_wan_zone)"
	_cidrs_csv="$(ark_cone_lan_cidrs_csv | sed 's/,/, /g')"
	_excl_ips="$(ark_cone_excluded_ips_nft)"
	_extra_deny="$(ark_cone_collect_deny_ports_csv | sed 's/,/, /g')"
	_sens_ports="$ARK_CONE_SENSITIVE_PORTS"
	[ -n "$_extra_deny" ] && _sens_ports="${_sens_ports}, ${_extra_deny}"

	_srcnat_dir="${_rp}/usr/share/nftables.d/chain-pre/srcnat_${_wz}"
	_fwd_dir="${_rp}/usr/share/nftables.d/chain-pre/forward_${_wz}"
	mkdir -p "$_srcnat_dir" "$_fwd_dir" 2>/dev/null || return 1

	{
		if [ -n "$_excl_ips" ]; then
			printf 'meta nfproto ipv4 oifname "%s" ip saddr { %s } masquerade comment "!ark-cone: restrict camera/IoT IPs"\n' "$_wan_dev" "$_excl_ips"
		fi
		printf 'meta nfproto ipv4 oifname "%s" meta l4proto udp udp sport { %s } masquerade comment "!ark-cone: restrict sensitive sport"\n' "$_wan_dev" "$_sens_ports"
		printf 'meta nfproto ipv4 oifname "%s" meta l4proto udp udp dport { %s } masquerade comment "!ark-cone: restrict sensitive dport"\n' "$_wan_dev" "$_sens_ports"
		printf 'meta nfproto ipv4 oifname "%s" meta l4proto udp ip saddr { %s } accept comment "!ark-cone: delegate LAN UDP to ark-coned"\n' "$_wan_dev" "$_cidrs_csv"
	} > "${_srcnat_dir}/${ARK_CONE_DROPIN_NAME}"

	{
		if [ -n "$_excl_ips" ]; then
			printf 'meta nfproto ipv4 iifname "%s" meta l4proto udp ip daddr { %s } ct state != established,related ct status != dnat drop comment "!ark-cone: block unsolicited camera/IoT"\n' "$_wan_dev" "$_excl_ips"
		fi
		printf 'meta nfproto ipv4 iifname "%s" meta l4proto udp udp dport { %s } ct state != established,related ct status != dnat drop comment "!ark-cone: block unsolicited sensitive dport"\n' "$_wan_dev" "$_sens_ports"
		printf 'meta nfproto ipv4 iifname "%s" meta l4proto udp ip daddr { %s } accept comment "!ark-cone: allow ark-coned EIF inbound"\n' "$_wan_dev" "$_cidrs_csv"
	} > "${_fwd_dir}/${ARK_CONE_DROPIN_NAME}"
	return 0
}

ark_cone_sync_fw4_dropins_checked() {
	_mode="${1:-1}"
	_wan_dev="${2:-}"
	_rp="${ARK_ROOT:-}"
	_wz="$(ark_cone_wan_zone)"
	_src_f="${_rp}/usr/share/nftables.d/chain-pre/srcnat_${_wz}/${ARK_CONE_DROPIN_NAME}"
	_fwd_f="${_rp}/usr/share/nftables.d/chain-pre/forward_${_wz}/${ARK_CONE_DROPIN_NAME}"
	_old_src="${_rp}/tmp/ark-cone-srcnat.$$.prev"
	_old_fwd="${_rp}/tmp/ark-cone-fwd.$$.prev"
	mkdir -p "${_rp}/tmp" 2>/dev/null || true
	[ -f "$_src_f" ] && cp -f "$_src_f" "$_old_src" 2>/dev/null || rm -f "$_old_src" 2>/dev/null || true
	[ -f "$_fwd_f" ] && cp -f "$_fwd_f" "$_old_fwd" 2>/dev/null || rm -f "$_old_fwd" 2>/dev/null || true

	if ! ark_cone_write_fw4_dropins "$_mode" "$_wan_dev"; then
		[ -f "$_old_src" ] && mv -f "$_old_src" "$_src_f" 2>/dev/null || rm -f "$_src_f" 2>/dev/null || true
		[ -f "$_old_fwd" ] && mv -f "$_old_fwd" "$_fwd_f" 2>/dev/null || rm -f "$_fwd_f" 2>/dev/null || true
		rm -f "$_old_src" "$_old_fwd" 2>/dev/null || true
		return 1
	fi
	if [ -z "$_rp" ] && command -v fw4 >/dev/null 2>&1; then
		if ! fw4 check >/dev/null 2>&1; then
			[ -f "$_old_src" ] && mv -f "$_old_src" "$_src_f" 2>/dev/null || rm -f "$_src_f" 2>/dev/null || true
			[ -f "$_old_fwd" ] && mv -f "$_old_fwd" "$_fwd_f" 2>/dev/null || rm -f "$_fwd_f" 2>/dev/null || true
			rm -f "$_old_src" "$_old_fwd" 2>/dev/null || true
			return 1
		fi
	fi
	rm -f "$_old_src" "$_old_fwd" 2>/dev/null || true
	return 0
}

ark_cone_reload_fw4_safe() {
	[ -z "${ARK_ROOT:-}" ] || return 0
	if command -v ark_fw4_reload_preserving_upnp >/dev/null 2>&1; then
		ark_fw4_reload_preserving_upnp >/dev/null 2>&1 || true
	else
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

ark_cone_running() {
	[ -z "${ARK_ROOT:-}" ] || return 1
	pidof ark-coned >/dev/null 2>&1 || return 1
	[ -e /sys/fs/bpf/ark_cone ] || return 1
	return 0
}

ark_cone_apply() {
	_mode="${1:-0}"
	case "$_mode" in
		0|off) _mode="0" ;;
		1|hybrid|udp|on) _mode="1" ;;
		*) echo "Modo ARK Cone invalido: $_mode (use 0 ou 1)" >&2; return 2 ;;
	esac
	if [ "$_mode" = "0" ]; then
		_ark_cone_uci set ark_cone.main='ark_cone'
		_ark_cone_uci set ark_cone.main.enabled='0'
		_ark_cone_uci commit ark_cone 2>/dev/null || true
		_ark_cone_uci set equipe_dashboard.nat='nat'
		_ark_cone_uci set equipe_dashboard.nat.einat_enabled='0'
		_ark_cone_uci set equipe_dashboard.nat.einat_mode='off'
		_ark_cone_uci set equipe_dashboard.nat.fullcone_mode='0'
		_ark_cone_uci commit equipe_dashboard 2>/dev/null || true
		[ -x /etc/init.d/ark-cone ] && /etc/init.d/ark-cone stop >/dev/null 2>&1 || true
		[ -x /etc/init.d/ark-cone ] && /etc/init.d/ark-cone disable >/dev/null 2>&1 || true
		return 0
	fi
	# Fail-closed dependency guard: NEVER write enabled=1 if binary/fw4/eBPF TCX are unavailable.
	_miss=""
	[ -x "${ARK_ROOT:-}/usr/sbin/ark-coned" ] || _miss="${_miss:+$_miss, }ark-coned"
	if [ -z "${ARK_ROOT:-}" ]; then
		if ! command -v fw4 >/dev/null 2>&1 || ! command -v nft >/dev/null 2>&1; then
			_miss="${_miss:+$_miss, }firewall4/nftables"
		fi
		[ -d /sys/fs/bpf ] || _miss="${_miss:+$_miss, }kernel-ebpf"
		_kr="$(uname -r 2>/dev/null || echo 0.0)"
		_kmaj="$(printf '%s' "$_kr" | awk -F'[.-]' '{print $1+0}')"
		_kmin="$(printf '%s' "$_kr" | awk -F'[.-]' '{print $2+0}')"
		if [ "$_kmaj" -lt 6 ] || { [ "$_kmaj" -eq 6 ] && [ "$_kmin" -lt 6 ]; }; then
			_miss="${_miss:+$_miss, }kernel>=6.6-tcx"
		fi
	fi
	if [ -n "$_miss" ]; then
		echo "ARK Cone bloqueado — dependencias ausentes: $_miss" >&2
		return 1
	fi
	if [ -z "${ARK_ROOT:-}" ] && ! /usr/sbin/ark-coned self-test >/dev/null 2>&1; then
		echo "ARK Cone bloqueado — kernel recusou verificador eBPF TCX." >&2
		return 1
	fi
	if ! ark_cone_is_router_mode; then
		echo "ARK Cone permanece em modo dormencia enquanto o roteador estiver em Modo AP/Hub." >&2
		return 0
	fi
	_ark_cone_uci set ark_cone.main='ark_cone'
	_ark_cone_uci set ark_cone.main.enabled='1'
	_ark_cone_uci commit ark_cone 2>/dev/null || true
	_ark_cone_uci set equipe_dashboard.nat='nat'
	_ark_cone_uci set equipe_dashboard.nat.einat_enabled='0'
	_ark_cone_uci set equipe_dashboard.nat.einat_mode='ark_cone'
	_ark_cone_uci set equipe_dashboard.nat.fullcone_mode='1'
	_ark_cone_uci commit equipe_dashboard 2>/dev/null || true
	[ -x /etc/init.d/ark-cone ] && /etc/init.d/ark-cone enable >/dev/null 2>&1 || true
	if [ -x /etc/init.d/ark-cone ] && ! /etc/init.d/ark-cone restart >/dev/null 2>&1; then
		_ark_cone_uci set ark_cone.main.enabled='0'
		_ark_cone_uci commit ark_cone 2>/dev/null || true
		_ark_cone_uci set equipe_dashboard.nat.einat_mode='off'
		_ark_cone_uci set equipe_dashboard.nat.fullcone_mode='0'
		_ark_cone_uci commit equipe_dashboard 2>/dev/null || true
		return 1
	fi
	return 0
}
