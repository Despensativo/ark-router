#!/bin/sh
# /usr/lib/ark/modules/vpn.sh - WireGuard & ZeroTier VPN Module
# Compatible with BusyBox /bin/ash, OpenWrt 19.07 to 25.12

[ -z "${_ARK_VPN_SH_LOADED:-}" ] || return 0
_ARK_VPN_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
. "${ARK_LIB_DIR}/common.sh"
. "${ARK_LIB_DIR}/logging.sh"
. "${ARK_LIB_DIR}/validation.sh"

json_text_escape() {
	sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g' | tr '\r' ' ' | awk '{ if (NR>1) printf "\\n"; printf "%s", $0 }'
}

ark_vpn_lan_cidr() {
	local ipaddr netmask cidr
	ipaddr="$(uci -q get network.lan.ipaddr || true)"
	netmask="$(uci -q get network.lan.netmask || printf 255.255.255.0)"
	valid_ipv4 "$ipaddr" && valid_ipv4 "$netmask" || return 1
	cidr="$(awk -v ip="$ipaddr" -v nm="$netmask" '
		function bit_and(a, b,   res, bit) {
			res = 0
			for (bit = 128; bit >= 1; bit = int(bit / 2)) {
				if (int(a / bit) % 2 == 1 && int(b / bit) % 2 == 1) res += bit
			}
			return res
		}
		BEGIN {
			split(ip, ia, ".")
			split(nm, na, ".")
			prefix = 0
			zero_seen = 0
			for (i = 1; i <= 4; i++) {
				v = na[i] + 0
				for (bit = 128; bit >= 1; bit = int(bit / 2)) {
					if (int(v / bit) % 2 == 1) {
						if (zero_seen) exit 1
						prefix++
					} else {
						zero_seen = 1
					}
				}
				net[i] = bit_and(ia[i] + 0, v)
			}
			if (prefix < 1 || prefix > 32) exit 1
			printf "%d.%d.%d.%d/%d", net[1], net[2], net[3], net[4], prefix
		}
	')" || return 1
	[ -n "$cidr" ] || return 1
	printf '%s' "$cidr"
}

zerotier_device_name() {
	local ztdev
	ztdev=""
	if command -v zerotier-cli >/dev/null 2>&1; then
		ztdev="$(zerotier-cli -j listnetworks 2>/dev/null | jsonfilter -e '@[0].portDeviceName' 2>/dev/null)"
	fi
	if [ -z "$ztdev" ] || [ "$ztdev" = "-" ]; then
		ztdev="$(ip -o link show 2>/dev/null | awk -F': ' '/: zt/{print $2; exit}' | cut -d@ -f1)"
	fi
	if [ -z "$ztdev" ] || [ "$ztdev" = "-" ]; then
		ztdev="$(zerotier-cli listnetworks 2>/dev/null | awk 'NR>1 {for(i=1;i<=NF;i++) if($i ~ /^zt/) {print $i; exit}}')"
	fi
	case "$ztdev" in ''|'-') ztdev='' ;; esac
	printf '%s' "$ztdev"
}

zerotier_firewall_prepare() {
	local ztdev
	ztdev="$(zerotier_device_name)"
	uci -q delete network.zerotier
	uci commit network
	uci -q set firewall.zerotier=zone
	uci -q set firewall.zerotier.name=zerotier
	uci -q set firewall.zerotier.input=REJECT
	uci -q set firewall.zerotier.output=ACCEPT
	uci -q set firewall.zerotier.forward=ACCEPT
	uci -q set firewall.zerotier.mtu_fix=1
	uci -q delete firewall.zerotier.device
	uci -q delete firewall.zerotier.network
	[ -n "$ztdev" ] && uci -q add_list "firewall.zerotier.device=$ztdev"
	uci -q set firewall.zt_to_lan=forwarding
	uci -q set firewall.zt_to_lan.src=zerotier
	uci -q set firewall.zt_to_lan.dest=lan

	uci -q set firewall.zt_ssh=rule
	uci -q set firewall.zt_ssh.name='Allow-ZeroTier-SSH'
	uci -q set firewall.zt_ssh.src=zerotier
	uci -q set firewall.zt_ssh.proto=tcp
	uci -q set firewall.zt_ssh.dest_port='22'
	uci -q set firewall.zt_ssh.target=ACCEPT

	uci -q set firewall.zt_http=rule
	uci -q set firewall.zt_http.name='Allow-ZeroTier-HTTP-HTTPS'
	uci -q set firewall.zt_http.src=zerotier
	uci -q set firewall.zt_http.proto=tcp
	uci -q set firewall.zt_http.dest_port='80 443'
	uci -q set firewall.zt_http.target=ACCEPT

	uci -q set firewall.zt_ping=rule
	uci -q set firewall.zt_ping.name='Allow-ZeroTier-Ping'
	uci -q set firewall.zt_ping.src=zerotier
	uci -q set firewall.zt_ping.proto=icmp
	uci -q set firewall.zt_ping.target=ACCEPT

	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
}

zerotier_current_ip() {
	zerotier-cli listnetworks 2>/dev/null | awk 'NR>1 {for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/[0-9]+$/) {split($i,a,"/"); print a[1]; exit}}'
}

zerotier_configure_access() {
	local sec defer_uhttpd="${1:-0}"
	configure_uhttpd_listeners
	for sec in $(uci -q show dropbear 2>/dev/null | grep '=dropbear$' | cut -d. -f2 | cut -d= -f1); do
		uci -q delete "dropbear.$sec.Interface" 2>/dev/null || true
	done
	uci commit dropbear 2>/dev/null || true
	/etc/init.d/dropbear restart >/dev/null 2>&1 || true
	if [ "$defer_uhttpd" != "1" ]; then
		/etc/init.d/uhttpd restart >/dev/null 2>&1 || true
	fi
}

zerotier_bind_uhttpd() {
	zerotier_configure_access
}

zerotier_late_bind_uhttpd() {
	local delay
	[ -n "${ARK_ROOT:-}" ] && return 0
	(
		for delay in 3 8 15; do
			sleep "$delay"
			_ark_has_mut_lock=0
			ARK_MUTATION_LOCK_HELD=0
			ARK_MUTATION_LOCK_PID=""
			export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
			if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "zerotier-late-bind" >/dev/null 2>&1; then
				_ark_has_mut_lock=1
				ARK_MUTATION_LOCK_HELD=1
				if command -v ark_current_pid >/dev/null 2>&1; then
					ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
				else
					ARK_MUTATION_LOCK_PID="$$"
				fi
				export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
				zerotier_firewall_prepare >/dev/null 2>&1 || true
				ark_release_mutation_lock
			else
				zerotier_firewall_prepare >/dev/null 2>&1 || true
			fi
		done
	) </dev/null >/dev/null 2>&1 &
}

zerotier_install() {
	command -v zerotier-cli >/dev/null 2>&1 && { zerotier_ram_compress; return 0; }
	command -v apk >/dev/null 2>&1 || command -v opkg >/dev/null 2>&1 || { echo 'Gerenciador de pacotes indisponivel' >&2; return 3; }
	if command -v apk >/dev/null 2>&1; then
		apk update && apk add zerotier
	else
		opkg update && opkg install zerotier
	fi
	zerotier_ram_compress
	command -v zerotier-cli >/dev/null 2>&1 || { echo 'ZeroTier indisponivel neste firmware.' >&2; return 1; }
}

zerotier_enable() {
	local sec s zt_auto i _j _opt _val root_pfx="${ARK_ROOT:-}"
	zerotier_install || return $?
	zerotier_ram_compress
	# L5A-P0-08: OpenWrt 24.10/25.12 exige secao 'global' (e <=23.05 tambem aceita 'global').
	# Migra opcoes/redes de secoes legadas (ex.: sample_config) para 'global' sem jamais deletar 'global'.
	sec="global"
	uci -q set "zerotier.$sec=zerotier"
	for s in $(uci -q show zerotier 2>/dev/null | grep '=zerotier$' | cut -d. -f2 | cut -d= -f1); do
		[ "$s" = "$sec" ] && continue
		for _opt in secret port config_path; do
			if [ -z "$(uci -q get "zerotier.$sec.$_opt" 2>/dev/null || true)" ]; then
				_val="$(uci -q get "zerotier.$s.$_opt" 2>/dev/null || true)"
				[ -n "$_val" ] && uci -q set "zerotier.$sec.$_opt=$_val"
			fi
		done
		for _j in $(uci -q get "zerotier.$s.join" 2>/dev/null || true); do
			case " $(uci -q get "zerotier.$sec.join" 2>/dev/null || true) " in
				*" $_j "*) ;;
				*) uci -q add_list "zerotier.$sec.join=$_j" ;;
			esac
		done
		uci -q delete "zerotier.$s"
	done
	uci -q set "zerotier.$sec.enabled=1"
	uci commit zerotier
	ark_clear_feature_user_disabled zerotier || true
	zerotier_firewall_prepare
	zt_auto="$(uci -q get equipe_dashboard.zerotier.autostart || true)"
	if [ "$zt_auto" != "0" ]; then
		[ -x "${root_pfx}/etc/init.d/ark-zerotier-ram" ] && { "${root_pfx}/etc/init.d/ark-zerotier-ram" enable >/dev/null 2>&1 || true; }
		[ -x "${root_pfx}/etc/init.d/zerotier" ] && { "${root_pfx}/etc/init.d/zerotier" enable >/dev/null 2>&1 || true; }
	else
		[ -x "${root_pfx}/etc/init.d/zerotier" ] && "${root_pfx}/etc/init.d/zerotier" disable >/dev/null 2>&1 || true
		[ -x "${root_pfx}/etc/init.d/ark-zerotier-ram" ] && "${root_pfx}/etc/init.d/ark-zerotier-ram" disable >/dev/null 2>&1 || true
		rm -f "${root_pfx}"/etc/rc.d/S*zerotier* "${root_pfx}"/etc/rc.d/K*zerotier* 2>/dev/null || true
	fi
	[ -x "${root_pfx}/etc/init.d/ark-zerotier-ram" ] && { "${root_pfx}/etc/init.d/ark-zerotier-ram" start >/dev/null 2>&1 || true; }
	[ -z "$root_pfx" ] && { killall -9 zerotier-one 2>/dev/null || true; }
	[ -x "${root_pfx}/etc/init.d/zerotier" ] && { "${root_pfx}/etc/init.d/zerotier" restart >/dev/null 2>&1 || true; }
	i=0
	while [ "$i" -lt 8 ]; do
		pidof zerotier-one >/dev/null 2>&1 && break
		sleep 1
		i=$((i+1))
	done
	zerotier_late_bind_uhttpd
	echo ok
}

zerotier_disable() {
	local sec ztdev root_pfx="${ARK_ROOT:-}" fw_sec cur_zt_fw fw_changed=0
	if [ "$(uci -q get zerotier.global 2>/dev/null || true)" = "zerotier" ]; then
		sec="global"
	else
		sec="$(uci -q show zerotier 2>/dev/null | grep '=zerotier$' | head -n1 | cut -d. -f2 | cut -d= -f1)"
		[ -n "$sec" ] || sec="global"
	fi
	uci -q set "zerotier.$sec=zerotier"
	uci -q set "zerotier.$sec.enabled=0"
	uci commit zerotier
	uci -q set equipe_dashboard.zerotier=feature
	uci -q set equipe_dashboard.zerotier.enabled='0'
	uci -q set equipe_dashboard.zerotier.user_disabled='1'
	uci commit equipe_dashboard 2>/dev/null || true

	[ -x "${root_pfx}/etc/init.d/zerotier" ] && {
		"${root_pfx}/etc/init.d/zerotier" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/zerotier" disable >/dev/null 2>&1 || true
	}
	[ -z "$root_pfx" ] && { killall -9 zerotier-one 2>/dev/null || true; }
	[ -x "${root_pfx}/etc/init.d/ark-zerotier-ram" ] && "${root_pfx}/etc/init.d/ark-zerotier-ram" disable >/dev/null 2>&1 || true
	rm -f "${root_pfx}"/etc/rc.d/S*zerotier* "${root_pfx}"/etc/rc.d/K*zerotier* 2>/dev/null || true
	ztdev="$(zerotier_device_name 2>/dev/null || true)"
	[ -n "$ztdev" ] && ip link set "$ztdev" down 2>/dev/null || true

	for fw_sec in zt_adguard_dnat zt_adguard zt_ping zt_http zt_ssh zt_to_lan zerotier; do
		cur_zt_fw="$(uci -q get "firewall.$fw_sec" 2>/dev/null || true)"
		if [ -n "$cur_zt_fw" ]; then
			uci -q delete "firewall.$fw_sec" 2>/dev/null || true
			fw_changed=1
		fi
	done
	if [ "$fw_changed" -eq 1 ]; then
		uci commit firewall 2>/dev/null || true
		[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
	fi
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	echo ok
}

valid_zerotier_network_id() { printf '%s' "$1" | grep -Eq '^[0-9a-fA-F]{16}$'; }

zerotier_join_network() {
	local netid sec i out rc root_pfx="${ARK_ROOT:-}"
	netid="$1"
	valid_zerotier_network_id "$netid" || { echo 'Network ID ZeroTier invalido. Use 16 caracteres hexadecimais.' >&2; return 2; }
	zerotier_enable || return $?
	if [ "$(uci -q get zerotier.global 2>/dev/null || true)" = "zerotier" ]; then
		sec="global"
	else
		sec="$(uci -q show zerotier 2>/dev/null | grep '=zerotier$' | head -n1 | cut -d. -f2 | cut -d= -f1)"
		[ -n "$sec" ] || sec="global"
	fi
	uci -q add_list "zerotier.$sec.join=$netid"
	uci -q set zerotier.ark=network
	uci -q set "zerotier.ark.id=$netid"
	uci -q set zerotier.ark.allow_managed=1
	uci -q set zerotier.ark.allow_global=0
	uci -q set zerotier.ark.allow_default=0
	uci -q set zerotier.ark.allow_dns=0
	uci commit zerotier
	if command -v zerotier-cli >/dev/null 2>&1; then
		zerotier-cli join "$netid" >/dev/null 2>&1 || true
	fi
	mkdir -p /var/lib/zerotier-one/networks.d 2>/dev/null || true
	touch "/var/lib/zerotier-one/networks.d/$netid.conf" 2>/dev/null || true
	[ -x /etc/init.d/zerotier ] && /etc/init.d/zerotier restart >/dev/null 2>&1 || true
	i=0
	while [ "$i" -lt 15 ]; do
		zerotier_current_ip >/dev/null 2>&1 && [ -n "$(zerotier_current_ip)" ] && break
		sleep 1
		i=$((i+1))
	done
	zerotier_firewall_prepare
	zerotier_configure_access 1
	zerotier_late_bind_uhttpd
	out="$(zerotier-cli listnetworks 2>&1 || true)"
	rc=0
	uci -q set equipe_dashboard.zerotier=feature
	uci -q set "equipe_dashboard.zerotier.network_id=$netid"
	uci commit equipe_dashboard
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	[ "$rc" -eq 0 ] || { printf '%s\n' "$out" >&2; return "$rc"; }
	printf '{"network_id":"%s","message":"%s"}\n' "$(json_escape "$netid")" "$(json_escape "$out")"
	if [ -z "$root_pfx" ] && [ -x /etc/init.d/uhttpd ]; then
		( sleep 1; /etc/init.d/uhttpd restart ) </dev/null >/dev/null 2>&1 &
	fi
}

zerotier_leave_network() {
	local netid sec root_pfx="${ARK_ROOT:-}"
	netid="$1"
	[ -n "$netid" ] || netid="$(uci -q get equipe_dashboard.zerotier.network_id || true)"
	valid_zerotier_network_id "$netid" || { echo 'Network ID ZeroTier invalido ou ausente.' >&2; return 2; }
	for sec in $(uci -q show zerotier 2>/dev/null | grep '=zerotier$' | cut -d. -f2 | cut -d= -f1); do
		uci -q del_list "zerotier.$sec.join=$netid" 2>/dev/null || true
	done
	uci -q delete zerotier.ark 2>/dev/null || true
	uci commit zerotier
	if pidof zerotier-one >/dev/null 2>&1; then
		command -v zerotier-cli >/dev/null 2>&1 && zerotier-cli leave "$netid" >/dev/null 2>&1 || true
	fi
	rm -f "${root_pfx}/var/lib/zerotier-one/networks.d/$netid.conf" 2>/dev/null || true
	if pidof zerotier-one >/dev/null 2>&1 && [ -x "${root_pfx}/etc/init.d/zerotier" ]; then
		"${root_pfx}/etc/init.d/zerotier" restart >/dev/null 2>&1 || true
	fi
	uci -q delete equipe_dashboard.zerotier.network_id 2>/dev/null || true
	uci commit equipe_dashboard
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	echo ok
}

zerotier_status_json() {
	local installed_zt autostart zt_auto active node online info cli_node idf sec netid line
	local nstatus
	installed_zt=false; [ -x /usr/sbin/zerotier-one ] || [ -x /usr/bin/zerotier-one ] || command -v zerotier-cli >/dev/null 2>&1 && installed_zt=true
	autostart=false
	zt_auto="$(uci -q get equipe_dashboard.zerotier.autostart || true)"
	if [ "$zt_auto" = "1" ]; then
		autostart=true
	elif [ "$zt_auto" = "0" ]; then
		autostart=false
	elif [ -x /etc/init.d/zerotier ] && /etc/init.d/zerotier enabled >/dev/null 2>&1; then
		autostart=true
	fi
	if ! $installed_zt; then
		printf '{"installed":false,"active":false,"online":false,"autostart":false,"node_id":"—","network_id":"","network_status":"—","ip":"—","lan_cidr":"—"}\n'
		return 0
	fi
	active=false
	pidof zerotier-one >/dev/null 2>&1 && active=true
	node=""
	online=false
	if command -v zerotier-cli >/dev/null 2>&1; then
		info="$(zerotier-cli info 2>/dev/null || true)"
		cli_node="$(printf '%s' "$info" | awk '{print $3}')"
		[ -n "$cli_node" ] && [ "$cli_node" != "—" ] && [ "$cli_node" != "{}" ] && node="$cli_node"
		printf '%s' "$info" | grep -q 'ONLINE' && online=true
	fi
	if [ -z "$node" ] || [ "$node" = "{}" ]; then
		for idf in /var/lib/zerotier-one/identity.public /var/lib/zerotier-one_*/identity.public /var/lib/zerotier-one/identity.secret /var/lib/zerotier-one_*/identity.secret; do
			[ -f "$idf" ] || continue
			node="$(cat "$idf" 2>/dev/null | cut -d: -f1)"
			[ -n "$node" ] && [ "$node" != "{}" ] && break
		done
	fi
	if [ -z "$node" ] || [ "$node" = "{}" ]; then
		sec="$(uci -q show zerotier | grep '=zerotier' | head -n1 | cut -d. -f2 | cut -d= -f1)"
		[ -n "$sec" ] && node="$(uci -q get "zerotier.$sec.secret" | cut -d: -f1 2>/dev/null || true)"
		[ -z "$node" ] && node="$(uci -q get zerotier.global.secret | cut -d: -f1 2>/dev/null || true)"
	fi
	[ -n "$node" ] && [ "$node" != "{}" ] || node="—"
	netid="$(uci -q get equipe_dashboard.zerotier.network_id || uci -q get zerotier.ark.id || true)"
	line=''
	if $active && command -v zerotier-cli >/dev/null 2>&1; then
		[ -n "$netid" ] && line="$(zerotier-cli listnetworks 2>/dev/null | awk -v n="$netid" '$3==n {print; exit}')"
		[ -z "$line" ] && line="$(zerotier-cli listnetworks 2>/dev/null | awk 'NR>1 {print; exit}')"
	fi
	if [ -n "$line" ]; then
		netid="$(printf '%s' "$line" | awk '{print $3}')"
		nstatus="$(printf '%s' "$line" | awk '{for(i=1;i<=NF;i++) if($i=="OK"||$i=="ACCESS_DENIED"||$i=="NOT_FOUND"||$i=="REQUESTING_CONFIGURATION"||$i=="PORT_ERROR") {print $i; exit}}')"
		ip="$(printf '%s' "$line" | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]+' | head -n1)"
	else
		if $active; then nstatus='ONLINE (SEM REDE)'; else nstatus='DESLIGADO'; fi
		ip='—'
	fi
	printf '{"installed":true,"active":%s,"online":%s,"autostart":%s,"node_id":"%s","network_id":"%s","network_status":"%s","ip":"%s","lan_cidr":"%s"}\n' \
		"$active" "$online" "$autostart" "$(json_escape "${node:-—}")" "$(json_escape "$netid")" "$(json_escape "${nstatus:-—}")" "$(json_escape "${ip:-—}")" "$(json_escape "$(ark_vpn_lan_cidr 2>/dev/null || true)")"
}

zerotier_autostart_toggle() {
	local val
	val="${1:-1}"
	case "$val" in
		1|true|on)
			ark_clear_feature_user_disabled zerotier || true
			[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable >/dev/null 2>&1 || true
			[ -x /etc/init.d/zerotier ] && /etc/init.d/zerotier enable >/dev/null 2>&1 || true
			uci -q set equipe_dashboard.zerotier=feature
			uci -q set equipe_dashboard.zerotier.autostart='1'
			uci commit equipe_dashboard
			echo ok
			;;
		0|false|off)
			[ -x /etc/init.d/zerotier ] && /etc/init.d/zerotier disable >/dev/null 2>&1 || true
			[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram disable >/dev/null 2>&1 || true
			rm -f /etc/rc.d/S*zerotier* /etc/rc.d/K*zerotier* 2>/dev/null || true
			uci -q set equipe_dashboard.zerotier=feature
			uci -q set equipe_dashboard.zerotier.autostart='0'
			uci commit equipe_dashboard
			echo ok
			;;
	esac
}

_wg_is_cgnat_or_private() {
	case "${1:-}" in
		100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*|10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*)
			return 0 ;;
		*)
			return 1 ;;
	esac
}

_wg_reject_ap_or_hub() {
	if command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; then
		echo 'WireGuard indisponivel no modo Ponto de Acesso / Satelite / HUB (exclusivo do Roteador Mestre para evitar perda de acesso de gestao).' >&2
		return 2
	fi
	return 0
}

_wg_ipv4_in_cidr() {
	local ip="$1" net_ip="$2" cidr="${3:-24}"
	awk -v ip="$ip" -v net="$net_ip" -v plen="$cidr" '
		function ip2int(s,   a) {
			if (split(s, a, ".") != 4) return -1
			return (((a[1] * 256) + a[2]) * 256 + a[3]) * 256 + a[4]
		}
		BEGIN {
			p = plen + 0
			if (p < 8 || p > 30) exit 1
			v1 = ip2int(ip); v2 = ip2int(net)
			if (v1 < 0 || v2 < 0) exit 1
			div = 1
			for (i = 0; i < (32 - p); i++) div *= 2
			exit (int(v1 / div) == int(v2 / div)) ? 0 : 1
		}
	'
}

_wg0_next_free_ip() {
	local wg0_addrs addr wg_v4_ip="10.14.0.1" wg_v4_prefix used_hosts sec aip h next_host
	wg0_addrs="$(uci -q get network.wg0.addresses 2>/dev/null || uci -q get network.wg0.ipaddr 2>/dev/null || true)"
	for addr in $wg0_addrs; do
		case "$addr" in
			*:*) ;;
			*.*)
				if valid_ipv4 "${addr%%/*}"; then
					wg_v4_ip="${addr%%/*}"
				fi
				;;
		esac
	done
	wg_v4_prefix="${wg_v4_ip%.*}"
	used_hosts=" ${wg_v4_ip##*.} "
	for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
		for aip in $(uci -q get "network.$sec.allowed_ips" 2>/dev/null || true); do
			case "$aip" in
				"${wg_v4_prefix}".*)
					h="${aip#"${wg_v4_prefix}".}"
					h="${h%%/*}"
					case "$h" in
						''|*[!0-9]*) ;;
						*) used_hosts="${used_hosts}${h} " ;;
					esac
					;;
			esac
		done
	done
	next_host=2
	while [ "$next_host" -le 254 ]; do
		case "$used_hosts" in
			*" $next_host "*) ;;
			*) printf '%s.%d' "$wg_v4_prefix" "$next_host"; return 0 ;;
		esac
		next_host=$((next_host + 1))
	done
	return 1
}

_wgclient_has_v4_default() {
	local s aip
	for s in $(uci -q show network 2>/dev/null | grep -E '=(wireguard|amneziawg)_wgclient$' | cut -d. -f2 | cut -d= -f1); do
		for aip in $(uci -q get "network.$s.allowed_ips" 2>/dev/null || true); do
			[ "$aip" = "0.0.0.0/0" ] && return 0
		done
	done
	return 1
}

_wgclient_has_v6_default() {
	local s aip
	for s in $(uci -q show network 2>/dev/null | grep -E '=(wireguard|amneziawg)_wgclient$' | cut -d. -f2 | cut -d= -f1); do
		for aip in $(uci -q get "network.$s.allowed_ips" 2>/dev/null || true); do
			[ "$aip" = "::/0" ] && return 0
		done
	done
	return 1
}

_wgclient_is_full_tunnel() {
	_wgclient_has_v4_default || _wgclient_has_v6_default
}

_wgclient_offload_guard_apply() {
	local cur_fo cur_fo_hw cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	_wgclient_is_full_tunnel || return 0
	cur_fo="$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)"
	cur_fo_hw="$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)"
	if [ "$cur_fo" = "1" ] || [ "$cur_fo_hw" = "1" ]; then
		mkdir -p "$cfg_dir" 2>/dev/null || true
		[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
		uci -q set equipe_dashboard.vpn=vpn
		if [ -z "$(uci -q get equipe_dashboard.vpn.saved_flow_offloading 2>/dev/null || true)" ]; then
			uci -q set "equipe_dashboard.vpn.saved_flow_offloading=$cur_fo"
			uci -q set "equipe_dashboard.vpn.saved_flow_offloading_hw=$cur_fo_hw"
			uci commit equipe_dashboard 2>/dev/null || true
		fi
		uci -q set firewall.@defaults[0].flow_offloading='0'
		uci -q set firewall.@defaults[0].flow_offloading_hw='0'
		uci commit firewall 2>/dev/null || true
		logger -t ark-wireguard "Flow Offloading SW/HW desativado temporariamente por compatibilidade com WireGuard full-tunnel (snapshot salvo)."
	fi
}

_wgclient_offload_guard_restore() {
	local saved_fo saved_fo_hw _can_res=0
	saved_fo="$(uci -q get equipe_dashboard.vpn.saved_flow_offloading 2>/dev/null || true)"
	saved_fo_hw="$(uci -q get equipe_dashboard.vpn.saved_flow_offloading_hw 2>/dev/null || true)"
	[ -n "$saved_fo" ] || [ -n "$saved_fo_hw" ] || return 0
	if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
		ark_can_restore_fw4_offload && _can_res=1
	elif ! uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && \
	     ! { command -v ark_qsdk_ecm_owns_offload >/dev/null 2>&1 && ark_qsdk_ecm_owns_offload; }; then
		_can_res=1
	fi
	if [ "$_can_res" = "1" ]; then
		[ -n "$saved_fo" ] && uci -q set "firewall.@defaults[0].flow_offloading=$saved_fo"
		[ -n "$saved_fo_hw" ] && uci -q set "firewall.@defaults[0].flow_offloading_hw=$saved_fo_hw"
		uci commit firewall 2>/dev/null || true
	fi
	uci -q delete equipe_dashboard.vpn.saved_flow_offloading 2>/dev/null || true
	uci -q delete equipe_dashboard.vpn.saved_flow_offloading_hw 2>/dev/null || true
	uci commit equipe_dashboard 2>/dev/null || true
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
}

_wgclient_dns_apply() {
	local wg_dns ab_en ag_en ab_cl cur_srvs cur_all cur_nores d cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	_wgclient_is_full_tunnel || return 0
	wg_dns="$(uci -q get network.wgclient.dns 2>/dev/null || true)"
	[ -n "$wg_dns" ] || return 0
	ab_en="$(uci -q get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)"
	ag_en="$(uci -q get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)"
	ab_cl="$(uci -q get equipe_perf.settings.adblock_cloud 2>/dev/null || echo 0)"
	if [ "$ab_en" = "1" ] || [ "$ag_en" = "1" ] || [ "$ab_cl" = "1" ]; then
		return 0
	fi
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
	uci -q set equipe_dashboard.vpn=vpn
	if [ "$(uci -q get equipe_dashboard.vpn.saved_dns_active 2>/dev/null || echo 0)" != "1" ]; then
		cur_srvs="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//' || true)"
		cur_all="$(uci -q get dhcp.@dnsmasq[0].allservers 2>/dev/null || echo 0)"
		cur_nores="$(uci -q get dhcp.@dnsmasq[0].noresolv 2>/dev/null || echo 0)"
		uci -q set "equipe_dashboard.vpn.saved_dns_servers=$cur_srvs"
		uci -q set "equipe_dashboard.vpn.saved_dns_allservers=$cur_all"
		uci -q set "equipe_dashboard.vpn.saved_dns_noresolv=$cur_nores"
		uci -q set equipe_dashboard.vpn.saved_dns_active='1'
		uci commit equipe_dashboard 2>/dev/null || true
	fi
	uci -q delete dhcp.@dnsmasq[0].server 2>/dev/null || true
	for d in $wg_dns; do
		valid_ip "$d" && uci -q add_list "dhcp.@dnsmasq[0].server=$d"
	done
	uci -q set dhcp.@dnsmasq[0].allservers='0'
	uci -q set dhcp.@dnsmasq[0].noresolv='1'
	uci commit dhcp 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
}

_wgclient_dns_restore() {
	local saved_srvs saved_all saved_nores s
	[ "$(uci -q get equipe_dashboard.vpn.saved_dns_active 2>/dev/null || echo 0)" = "1" ] || return 0
	saved_srvs="$(uci -q get equipe_dashboard.vpn.saved_dns_servers 2>/dev/null || true)"
	saved_all="$(uci -q get equipe_dashboard.vpn.saved_dns_allservers 2>/dev/null || echo 0)"
	saved_nores="$(uci -q get equipe_dashboard.vpn.saved_dns_noresolv 2>/dev/null || echo 0)"
	uci -q delete dhcp.@dnsmasq[0].server 2>/dev/null || true
	for s in $saved_srvs; do
		[ -n "$s" ] && uci -q add_list "dhcp.@dnsmasq[0].server=$s"
	done
	uci -q set "dhcp.@dnsmasq[0].allservers=$saved_all"
	uci -q set "dhcp.@dnsmasq[0].noresolv=$saved_nores"
	uci commit dhcp 2>/dev/null || true
	uci -q delete equipe_dashboard.vpn.saved_dns_servers 2>/dev/null || true
	uci -q delete equipe_dashboard.vpn.saved_dns_allservers 2>/dev/null || true
	uci -q delete equipe_dashboard.vpn.saved_dns_noresolv 2>/dev/null || true
	uci -q delete equipe_dashboard.vpn.saved_dns_active 2>/dev/null || true
	uci commit equipe_dashboard 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
}

wireguard_status_json() {
	local installed_wg autostart_wg configured_wg active_wg listen_port wg_ip pubkey wan_ip wan_ipv6 is_cgnat custom_endpoint endpoint
	local dump_file peers_count peers_active now first_peer sec pk desc aips hs rx tx next_ip
	local ep line peer_online diff has_cfg
	installed_wg=false; ([ -x /usr/bin/wg ] || [ -f /lib/netifd/proto/wireguard.sh ]) && installed_wg=true
	configured_wg=false; [ -n "$(uci -q get network.wg0.proto)" ] && configured_wg=true
	active_wg=false; [ -d /sys/class/net/wg0 ] && active_wg=true
	autostart_wg=false
	if [ -n "$(uci -q get network.wg0.proto 2>/dev/null || true)" ] && [ "$(uci -q get network.wg0.auto 2>/dev/null || echo 1)" != "0" ]; then
		autostart_wg=true
	elif [ -n "$(uci -q get network.wgclient.proto 2>/dev/null || true)" ] && [ "$(uci -q get network.wgclient.auto 2>/dev/null || echo 1)" != "0" ]; then
		autostart_wg=true
	elif [ "$(uci -q get equipe_dashboard.wireguard.autostart 2>/dev/null || true)" = "1" ]; then
		autostart_wg=true
	fi

	listen_port="$(uci -q get network.wg0.listen_port || printf '51820')"
	wg_ip="$(uci -q get network.wg0.addresses 2>/dev/null || uci -q get network.wg0.ipaddr 2>/dev/null || printf '10.14.0.1/24')"
	next_ip="$(_wg0_next_free_ip 2>/dev/null || printf '10.14.0.2')"
	pubkey=""
	if [ -f /etc/wireguard/server_public.key ]; then
		pubkey="$(cat /etc/wireguard/server_public.key 2>/dev/null || true)"
	fi
	if [ -z "$pubkey" ] && command -v wg >/dev/null 2>&1 && $active_wg; then
		pubkey="$(wg show wg0 public-key 2>/dev/null || true)"
	fi

	wan_ip="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
	[ -n "$wan_ip" ] || wan_ip="$(uci -q get network.wan.ipaddr 2>/dev/null || true)"
	[ -n "$wan_ip" ] || wan_ip="$(uci -q get network.wan1.ipaddr 2>/dev/null || true)"

	wan_ipv6="$(ip -6 addr show scope global 2>/dev/null | awk '/inet6 2/ {print $2}' | cut -d/ -f1 | head -n 1)"
	[ -n "$wan_ipv6" ] || wan_ipv6="$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"

	is_cgnat=false
	_wg_is_cgnat_or_private "$wan_ip" && is_cgnat=true

	custom_endpoint="$(uci -q get equipe_dashboard.wireguard.endpoint 2>/dev/null || true)"
	if [ -n "$custom_endpoint" ]; then
		endpoint="$custom_endpoint"
	elif [ "$is_cgnat" = true ] && [ -n "$wan_ipv6" ]; then
		endpoint="$wan_ipv6"
	else
		endpoint="${wan_ip:-$wan_ipv6}"
	fi

	dump_file=""
	if $active_wg && command -v wg >/dev/null 2>&1; then
		dump_file="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/ark-wg0-dump.XXXXXX" 2>/dev/null || true)"
		if [ -n "$dump_file" ]; then
			( umask 077; wg show wg0 dump 2>/dev/null | awk 'NR>1 {print $1, $3, $5, $6, $7}' > "$dump_file" ) 2>/dev/null || true
		fi
	fi

	peers_count=0
	peers_active=0
	now="$(date +%s)"

	printf '{"installed":%s,"active":%s,"configured":%s,"autostart":%s,"ip":"%s","next_ip":"%s","listen_port":"%s","public_key":"%s","endpoint":"%s","endpoint_ipv4":"%s","endpoint_ipv6":"%s","is_cgnat":%s,"has_qrencode":%s,"peers":[' \
		"$installed_wg" "$active_wg" "$configured_wg" "$autostart_wg" "$(json_escape "$wg_ip")" "$(json_escape "$next_ip")" "$(json_escape "$listen_port")" "$(json_escape "$pubkey")" "$(json_escape "$endpoint")" "$(json_escape "$wan_ip")" "$(json_escape "$wan_ipv6")" "$is_cgnat" "$([ -x /usr/bin/qrencode ] && printf true || printf false)"

	first_peer=1
	for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
		pk="$(uci -q get "network.$sec.public_key" || true)"
		[ -n "$pk" ] || continue
		desc="$(uci -q get "network.$sec.description" || printf '%s' "$sec")"
		aips="$(uci -q get "network.$sec.allowed_ips" || true)"

		hs=0; rx=0; tx=0; ep=''
		if [ -n "$dump_file" ] && [ -f "$dump_file" ]; then
			line="$(awk -v k="$pk" '$1==k {print; exit}' "$dump_file" 2>/dev/null || true)"
			if [ -n "$line" ]; then
				ep="$(printf '%s' "$line" | awk '{print $2}')"
				hs="$(printf '%s' "$line" | awk '{print $3}')"
				rx="$(printf '%s' "$line" | awk '{print $4}')"
				tx="$(printf '%s' "$line" | awk '{print $5}')"
			fi
		fi
		[ "$ep" = "(none)" ] && ep=""
		[ -n "$hs" ] || hs=0
		[ -n "$rx" ] || rx=0
		[ -n "$tx" ] || tx=0

		peer_online=false
		if [ "$hs" -gt 0 ]; then
			diff=$((now - hs))
			if [ "$diff" -le 180 ]; then
				peer_online=true
				peers_active=$((peers_active + 1))
			fi
		fi
		peers_count=$((peers_count + 1))

		has_cfg=false
		[ -f "/etc/wireguard/clients/$desc.conf" ] && has_cfg=true

		[ "$first_peer" = 1 ] && first_peer=0 || printf ','
		printf '{"name":"%s","public_key":"%s","allowed_ips":"%s","endpoint":"%s","latest_handshake":%d,"rx_bytes":%s,"tx_bytes":%s,"online":%s,"has_config":%s}' \
			"$(json_escape "$desc")" "$(json_escape "$pk")" "$(json_escape "$aips")" "$(json_escape "$ep")" "$hs" "$rx" "$tx" "$peer_online" "$has_cfg"
	done

	[ -n "$dump_file" ] && rm -f "$dump_file" 2>/dev/null || true
	printf '],"peers_count":%d,"peers_active":%d}\n' "$peers_count" "$peers_active"
}

wireguard_firewall_setup() {
	local port no_reload changed zg nets fw_wan sec f fw_lan fw_lan_wg rule_wg r
	local cur_port
	port="${1:-51820}"
	no_reload="${2:-0}"
	changed=0

	zg="$(uci -q show firewall 2>/dev/null | grep -E "\\.name='wireguard'" | head -n1 | cut -d. -f2)"
	if [ -z "$zg" ]; then
		zg="$(uci add firewall zone)"
		uci -q set "firewall.$zg.name=wireguard"
		uci -q set "firewall.$zg.input=ACCEPT"
		uci -q set "firewall.$zg.output=ACCEPT"
		uci -q set "firewall.$zg.forward=ACCEPT"
		uci -q set "firewall.$zg.masq=1"
		uci -q set "firewall.$zg.masq6=1"
		uci -q set "firewall.$zg.mtu_fix=1"
		uci -q add_list "firewall.$zg.network=wg0"
		changed=1
	else
		nets="$(uci -q get "firewall.$zg.network" || true)"
		case " $nets " in
			*" wg0 "*) ;;
			*)
				uci -q add_list "firewall.$zg.network=wg0"
				changed=1
				;;
		esac
		case " $nets " in
			*" wgclient "*)
				uci -q del_list "firewall.$zg.network=wgclient" 2>/dev/null || true
				changed=1
				;;
		esac
		if [ -n "$(uci -q get "firewall.$zg.device" 2>/dev/null || true)" ]; then
			uci -q delete "firewall.$zg.device" 2>/dev/null || true
			changed=1
		fi
		if [ "$(uci -q get "firewall.$zg.masq")" != "1" ]; then
			uci -q set "firewall.$zg.masq=1"
			changed=1
		fi
		if [ "$(uci -q get "firewall.$zg.masq6")" != "1" ]; then
			uci -q set "firewall.$zg.masq6=1"
			changed=1
		fi
		if [ "$(uci -q get "firewall.$zg.mtu_fix")" != "1" ]; then
			uci -q set "firewall.$zg.mtu_fix=1"
			changed=1
		fi
	fi

	fw_wan=""
	for sec in $(uci -q show firewall | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "firewall.$sec.src")" = "wireguard" ] && [ "$(uci -q get "firewall.$sec.dest")" = "wan" ]; then
			fw_wan="$sec"; break
		fi
	done
	if [ -z "$fw_wan" ]; then
		f="$(uci add firewall forwarding)"
		uci -q set "firewall.$f.src=wireguard"
		uci -q set "firewall.$f.dest=wan"
		changed=1
	fi

	fw_lan=""
	for sec in $(uci -q show firewall | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "firewall.$sec.src")" = "wireguard" ] && [ "$(uci -q get "firewall.$sec.dest")" = "lan" ]; then
			fw_lan="$sec"; break
		fi
	done
	if [ -z "$fw_lan" ]; then
		f="$(uci add firewall forwarding)"
		uci -q set "firewall.$f.src=wireguard"
		uci -q set "firewall.$f.dest=lan"
		changed=1
	fi

	fw_lan_wg=""
	for sec in $(uci -q show firewall | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "firewall.$sec.src")" = "lan" ] && [ "$(uci -q get "firewall.$sec.dest")" = "wireguard" ]; then
			fw_lan_wg="$sec"; break
		fi
	done
	if [ -z "$fw_lan_wg" ]; then
		f="$(uci add firewall forwarding)"
		uci -q set "firewall.$f.src=lan"
		uci -q set "firewall.$f.dest=wireguard"
		changed=1
	fi

	rule_wg=""
	for sec in $(uci -q show firewall | grep -E '=rule$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$(uci -q get "firewall.$sec.name")" = "Allow-WireGuard-Inbound" ]; then
			rule_wg="$sec"; break
		fi
	done
	if [ -z "$rule_wg" ]; then
		r="$(uci add firewall rule)"
		uci -q set "firewall.$r.name=Allow-WireGuard-Inbound"
		uci -q set "firewall.$r.src=wan"
		uci -q set "firewall.$r.proto=udp"
		uci -q set "firewall.$r.dest_port=$port"
		uci -q set "firewall.$r.target=ACCEPT"
		changed=1
	else
		cur_port="$(uci -q get "firewall.$rule_wg.dest_port" || true)"
		if [ "$cur_port" != "$port" ]; then
			uci -q set "firewall.$rule_wg.dest_port=$port"
			changed=1
		fi
	fi

	# Explicit WireGuard Access Rules (identical to ZeroTier)
	# 1. HTTP / HTTPS (LuCI Web UI)
	if ! uci -q show firewall | grep -q "name='Allow-WireGuard-HTTP-HTTPS'"; then
		r="$(uci add firewall rule)"
		uci -q set "firewall.$r.name=Allow-WireGuard-HTTP-HTTPS"
		uci -q set "firewall.$r.src=wireguard"
		uci -q set "firewall.$r.proto=tcp"
		uci -q set "firewall.$r.dest_port=80 443"
		uci -q set "firewall.$r.target=ACCEPT"
		changed=1
	fi

	# 2. SSH
	if ! uci -q show firewall | grep -q "name='Allow-WireGuard-SSH'"; then
		r="$(uci add firewall rule)"
		uci -q set "firewall.$r.name=Allow-WireGuard-SSH"
		uci -q set "firewall.$r.src=wireguard"
		uci -q set "firewall.$r.proto=tcp"
		uci -q set "firewall.$r.dest_port=22"
		uci -q set "firewall.$r.target=ACCEPT"
		changed=1
	fi

	# 3. Ping (ICMP)
	if ! uci -q show firewall | grep -q "name='Allow-WireGuard-Ping'"; then
		r="$(uci add firewall rule)"
		uci -q set "firewall.$r.name=Allow-WireGuard-Ping"
		uci -q set "firewall.$r.src=wireguard"
		uci -q set "firewall.$r.proto=icmp"
		uci -q set "firewall.$r.target=ACCEPT"
		changed=1
	fi

	# 4. AdGuard Home
	if ! uci -q show firewall | grep -q "name='Allow-WireGuard-AdGuard'"; then
		r="$(uci add firewall rule)"
		uci -q set "firewall.$r.name=Allow-WireGuard-AdGuard"
		uci -q set "firewall.$r.src=wireguard"
		uci -q set "firewall.$r.proto=tcp"
		uci -q set "firewall.$r.dest_port=3000"
		uci -q set "firewall.$r.target=ACCEPT"
		changed=1
	fi

	if [ "$changed" = 1 ]; then
		uci commit firewall
		if [ "$no_reload" != "1" ]; then
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
		fi
	fi
}

wireguard_client_detect_admin_ports() {
	local ports="" ssh_p tok p seen="" u_http u_https
	ssh_p="$(uci -q get dropbear.@dropbear[0].Port 2>/dev/null | awk '{print $1}')"
	case "$ssh_p" in ''|*[!0-9]*) ssh_p="22" ;; esac
	ports="$ssh_p"
	u_http="$(uci -q get uhttpd.main.listen_http 2>/dev/null || true)"
	[ -n "$u_http" ] || u_http="0.0.0.0:80"
	u_https="$(uci -q get uhttpd.main.listen_https 2>/dev/null || true)"
	[ -n "$u_https" ] || u_https="0.0.0.0:443"
	for tok in $u_http $u_https; do
		p="${tok##*:}"
		case "$p" in ''|*[!0-9]*) continue ;; esac
		ports="$ports $p"
	done
	for p in $ports; do
		case "$p" in ''|*[!0-9]*) continue ;; esac
		case " $seen " in
			*" $p "*) ;;
			*) seen="${seen:+$seen }$p" ;;
		esac
	done
	[ -n "$seen" ] || seen="22 80 443"
	printf '%s' "$seen"
}

wireguard_client_firewall_setup() {
	local no_reload="${1:-0}"
	local mode ranges zc sec f r item idx fam admin_ports want_in want_fwd nets killswitch cur_disabled
	mode="$(uci -q get equipe_dashboard.vpn.wgclient_access_mode 2>/dev/null || printf 'admin')"
	case "$mode" in
		isolated|admin|ranges|full_lan) ;;
		*) mode="admin" ;;
	esac
	ranges="$(uci -q get equipe_dashboard.vpn.wgclient_allowed_ranges 2>/dev/null || true)"
	killswitch="$(uci -q get equipe_dashboard.vpn.wgclient_killswitch 2>/dev/null || printf '0')"
	cur_disabled="$(uci -q get network.wgclient.disabled 2>/dev/null || printf '0')"
	admin_ports="$(wireguard_client_detect_admin_ports)"

	# Remove wgclient de zonas alheias (wireguard server / wan)
	for sec in $(uci -q show firewall 2>/dev/null | grep '=zone$' | cut -d. -f2 | cut -d= -f1); do
		local zname="$(uci -q get "firewall.$sec.name" 2>/dev/null || true)"
		if [ "$zname" = "wireguard" ] || [ "$zname" = "wan" ]; then
			uci -q del_list "firewall.$sec.network=wgclient" 2>/dev/null || true
			if [ "$zname" = "wireguard" ] && [ -n "$(uci -q get "firewall.$sec.device" 2>/dev/null || true)" ]; then
				uci -q delete "firewall.$sec.device" 2>/dev/null || true
			fi
		fi
	done

	# Limpa regras e forwardings anteriores de wgclient_vpn (nomeados e legados anonimos) de forma deterministica
	uci -q delete firewall.wgclient_fwd_out 2>/dev/null || true
	uci -q delete firewall.wgclient_fwd_lan 2>/dev/null || true
	uci -q delete firewall.wgclient_admin_tcp 2>/dev/null || true
	uci -q delete firewall.wgclient_admin_icmp 2>/dev/null || true
	uci -q delete firewall.wgclient_killswitch_wan 2>/dev/null || true
	for r in $(uci -q show firewall 2>/dev/null | grep -E '^firewall\.wgclient_range_[0-9]+=rule$' | cut -d. -f2 | cut -d= -f1); do
		uci -q delete "firewall.$r" 2>/dev/null || true
	done
	while true; do
		r="$(uci -q show firewall 2>/dev/null | grep -E '\.name=.Allow-WGClient-' | head -n1 | cut -d. -f2 | cut -d= -f1)"
		[ -n "$r" ] || break
		uci -q delete "firewall.$r" 2>/dev/null || break
	done
	while true; do
		f=""
		for sec in $(uci -q show firewall 2>/dev/null | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
			local fsrc="$(uci -q get "firewall.$sec.src" 2>/dev/null || true)"
			local fdst="$(uci -q get "firewall.$sec.dest" 2>/dev/null || true)"
			if [ "$fsrc" = "wgclient_vpn" ] || [ "$fdst" = "wgclient_vpn" ]; then
				f="$sec"
				break
			fi
		done
		[ -n "$f" ] || break
		uci -q delete "firewall.$f" 2>/dev/null || break
	done

	want_in="REJECT"
	want_fwd="REJECT"
	if [ "$mode" = "full_lan" ]; then
		want_in="ACCEPT"
		want_fwd="ACCEPT"
	fi

	zc="$(uci -q show firewall 2>/dev/null | grep -E "\\.name='wgclient_vpn'" | head -n1 | cut -d. -f2)"
	if [ -z "$zc" ]; then
		zc="wgclient_zone"
		uci -q set "firewall.$zc=zone"
	fi
	uci -q set "firewall.$zc.name=wgclient_vpn"
	uci -q set "firewall.$zc.input=$want_in"
	uci -q set "firewall.$zc.output=ACCEPT"
	uci -q set "firewall.$zc.forward=$want_fwd"
	uci -q set "firewall.$zc.masq=1"
	uci -q set "firewall.$zc.masq6=1"
	uci -q set "firewall.$zc.mtu_fix=1"
	nets="$(uci -q get "firewall.$zc.network" 2>/dev/null || true)"
	case " $nets " in
		*" wgclient "*) ;;
		*) uci -q add_list "firewall.$zc.network=wgclient" ;;
	esac

	# Saida da LAN/Roteador pelo tunel wgclient sempre habilitada
	uci -q set firewall.wgclient_fwd_out=forwarding
	uci -q set firewall.wgclient_fwd_out.src='lan'
	uci -q set firewall.wgclient_fwd_out.dest='wgclient_vpn'

	# Kill-Switch opcional: bloqueia vazamento LAN->WAN (IPv4 e IPv6) quando tunel cair/nao cobrir ::/0
	if [ "$killswitch" = "1" ] && [ "$cur_disabled" != "1" ]; then
		uci -q set firewall.wgclient_killswitch_wan=rule
		uci -q set firewall.wgclient_killswitch_wan.name='ARK-WGClient-KillSwitch-WAN'
		uci -q set firewall.wgclient_killswitch_wan.family='any'
		uci -q set firewall.wgclient_killswitch_wan.src='lan'
		uci -q set firewall.wgclient_killswitch_wan.dest='wan'
		uci -q set firewall.wgclient_killswitch_wan.proto='all'
		uci -q set firewall.wgclient_killswitch_wan.target='REJECT'
		uci -q set firewall.wgclient_killswitch_wan.enabled='1'
	fi

	if [ "$mode" = "full_lan" ]; then
		uci -q set firewall.wgclient_fwd_lan=forwarding
		uci -q set firewall.wgclient_fwd_lan.src='wgclient_vpn'
		uci -q set firewall.wgclient_fwd_lan.dest='lan'
	fi

	if [ "$mode" = "admin" ] || [ "$mode" = "ranges" ] || [ "$mode" = "full_lan" ]; then
		uci -q set firewall.wgclient_admin_tcp=rule
		uci -q set firewall.wgclient_admin_tcp.name='Allow-WGClient-Admin-TCP'
		uci -q set firewall.wgclient_admin_tcp.src='wgclient_vpn'
		uci -q set firewall.wgclient_admin_tcp.proto='tcp'
		uci -q set "firewall.wgclient_admin_tcp.dest_port=$admin_ports"
		uci -q set firewall.wgclient_admin_tcp.target='ACCEPT'

		uci -q set firewall.wgclient_admin_icmp=rule
		uci -q set firewall.wgclient_admin_icmp.name='Allow-WGClient-Ping'
		uci -q set firewall.wgclient_admin_icmp.src='wgclient_vpn'
		uci -q set firewall.wgclient_admin_icmp.proto='icmp'
		uci -q set firewall.wgclient_admin_icmp.target='ACCEPT'
	fi

	if [ "$mode" = "ranges" ] && [ -n "$ranges" ]; then
		idx=0
		for item in $(printf '%s' "$ranges" | tr ',;' '  '); do
			[ -n "$item" ] || continue
			fam=""
			if valid_cidr4_or_ipv4 "$item"; then
				fam="ipv4"
			elif valid_cidr6_or_ipv6 "$item"; then
				fam="ipv6"
			else
				continue
			fi
			idx=$((idx + 1))
			r="wgclient_range_${idx}"
			uci -q set "firewall.$r=rule"
			uci -q set "firewall.$r.name=Allow-WGClient-Range-${idx}"
			uci -q set "firewall.$r.src=wgclient_vpn"
			uci -q set "firewall.$r.dest=lan"
			uci -q set "firewall.$r.family=$fam"
			uci -q set "firewall.$r.proto=all"
			uci -q set "firewall.$r.dest_ip=$item"
			uci -q set "firewall.$r.target=ACCEPT"
		done
	fi

	uci commit firewall
	if [ "$no_reload" != "1" ]; then
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

wireguard_firewall_cleanup() {
	local sec
	local wg0_enabled=0
	local wgclient_enabled=0
	local changed=0

	[ "$(uci -q get network.wg0.disabled)" != "1" ] && [ "$(uci -q get network.wg0.auto)" != "0" ] && [ -n "$(uci -q get network.wg0.proto)" ] && wg0_enabled=1
	[ "$(uci -q get network.wgclient.disabled)" != "1" ] && [ "$(uci -q get network.wgclient.auto)" != "0" ] && [ -n "$(uci -q get network.wgclient.proto)" ] && wgclient_enabled=1

	if [ "$wg0_enabled" -eq 0 ]; then
		while true; do
			local r="$(uci -q show firewall 2>/dev/null | grep -E '\.name=.Allow-WireGuard-' | head -n1 | cut -d. -f2 | cut -d= -f1)"
			[ -n "$r" ] || break
			uci -q delete "firewall.$r" 2>/dev/null || break
			changed=1
		done
		while true; do
			local fw_match=""
			for sec in $(uci -q show firewall 2>/dev/null | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
				local s="$(uci -q get "firewall.$sec.src")"
				local d="$(uci -q get "firewall.$sec.dest")"
				if [ "$s" = "wireguard" ] || [ "$d" = "wireguard" ]; then
					fw_match="$sec"
					break
				fi
			done
			[ -n "$fw_match" ] || break
			uci -q delete "firewall.$fw_match" 2>/dev/null || break
			changed=1
		done
		while true; do
			local z="$(uci -q show firewall 2>/dev/null | grep -E '=zone$' | cut -d. -f2 | cut -d= -f1 | while read -r zsec; do
				if [ "$(uci -q get "firewall.$zsec.name")" = "wireguard" ]; then
					echo "$zsec"
					break
				fi
			done)"
			[ -n "$z" ] || break
			uci -q delete "firewall.$z" 2>/dev/null || break
			changed=1
		done
	fi

	if [ "$wgclient_enabled" -eq 0 ]; then
		for sec in wgclient_fwd_out wgclient_fwd_lan wgclient_admin_tcp wgclient_admin_icmp wgclient_killswitch_wan wgclient_zone; do
			if uci -q get "firewall.$sec" >/dev/null 2>&1; then
				uci -q delete "firewall.$sec" 2>/dev/null || true
				changed=1
			fi
		done
		for sec in $(uci -q show firewall 2>/dev/null | grep -E '^firewall\.wgclient_range_[0-9]+=rule$' | cut -d. -f2 | cut -d= -f1); do
			uci -q delete "firewall.$sec" 2>/dev/null || true
			changed=1
		done
		while true; do
			local rc="$(uci -q show firewall 2>/dev/null | grep -E '\.name=.Allow-WGClient-' | head -n1 | cut -d. -f2 | cut -d= -f1)"
			[ -n "$rc" ] || break
			uci -q delete "firewall.$rc" 2>/dev/null || break
			changed=1
		done
		while true; do
			local fwc=""
			for sec in $(uci -q show firewall 2>/dev/null | grep -E '=forwarding$' | cut -d. -f2 | cut -d= -f1); do
				local sc="$(uci -q get "firewall.$sec.src")"
				local dc="$(uci -q get "firewall.$sec.dest")"
				if [ "$sc" = "wgclient_vpn" ] || [ "$dc" = "wgclient_vpn" ]; then
					fwc="$sec"
					break
				fi
			done
			[ -n "$fwc" ] || break
			uci -q delete "firewall.$fwc" 2>/dev/null || break
			changed=1
		done
		while true; do
			local zc="$(uci -q show firewall 2>/dev/null | grep -E '=zone$' | cut -d. -f2 | cut -d= -f1 | while read -r zsec; do
				if [ "$(uci -q get "firewall.$zsec.name")" = "wgclient_vpn" ]; then
					echo "$zsec"
					break
				fi
			done)"
			[ -n "$zc" ] || break
			uci -q delete "firewall.$zc" 2>/dev/null || break
			changed=1
		done
	fi

	if [ "$wg0_enabled" -eq 0 ] && [ "$wgclient_enabled" -eq 0 ]; then
		if uci -q get mwan3.wireguard_udp >/dev/null 2>&1; then
			uci -q delete mwan3.wireguard_udp
			uci commit mwan3 2>/dev/null || true
			[ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
		fi
	fi

	if [ "$changed" -eq 1 ]; then
		uci commit firewall
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

wireguard_server_setup() {
	local port ip privkey wg_mtu cur_wg_proto
	_wg_reject_ap_or_hub || return 2
	port="${1:-51820}"
	ip="${2:-10.14.0.1/24}"

	case "$port" in ''|*[!0-9]*) port=51820 ;; esac
	[ "$port" -ge 1 ] && [ "$port" -le 65535 ] || port=51820

	mkdir -p /etc/wireguard/clients
	chmod 700 /etc/wireguard

	if [ ! -s /etc/wireguard/server_private.key ]; then
		( umask 077 && wg genkey > /etc/wireguard/server_private.key )
		chmod 600 /etc/wireguard/server_private.key
		wg pubkey < /etc/wireguard/server_private.key > /etc/wireguard/server_public.key
		chmod 644 /etc/wireguard/server_public.key
	fi
	privkey="$(cat /etc/wireguard/server_private.key)"
	wg_mtu="$(ark_optimal_wg_mtu 2>/dev/null || echo 1412)"
	cur_wg_proto="$(uci -q get network.wg0.proto 2>/dev/null || true)"

	uci -q set network.wg0=interface
	uci -q set network.wg0.proto='wireguard'
	uci -q set network.wg0.private_key="$privkey"
	uci -q set network.wg0.listen_port="$port"
	uci -q set network.wg0.addresses="$ip"
	uci -q set network.wg0.mtu="$wg_mtu"
	uci -q set network.wg0.auto='1'
	uci -q set network.wg0.disabled='0'
	uci commit network
	ark_clear_feature_user_disabled wireguard || true
	uci -q set equipe_dashboard.wireguard=feature
	uci -q set equipe_dashboard.wireguard.server_enabled='1'
	uci commit equipe_dashboard 2>/dev/null || true
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true

	wireguard_firewall_setup "$port"
	ifup wg0 >/dev/null 2>&1 || true
	sleep 1

	wireguard_status_json
}

wireguard_enable() {
	local port
	_wg_reject_ap_or_hub || return 2
	if [ -z "$(uci -q get network.wg0.proto)" ]; then
		wireguard_server_setup "51820" "10.14.0.1/24"
		return 0
	fi
	uci -q set network.wg0.disabled='0'
	uci -q set network.wg0.auto='1'
	uci commit network
	ark_clear_feature_user_disabled wireguard || true
	uci -q set equipe_dashboard.wireguard=feature
	uci -q set equipe_dashboard.wireguard.server_enabled='1'
	uci commit equipe_dashboard 2>/dev/null || true
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
	port="$(uci -q get network.wg0.listen_port || printf '51820')"
	wireguard_firewall_setup "$port"
	ifup wg0 >/dev/null 2>&1 || true
	sleep 1
	wireguard_status_json
}

wireguard_disable() {
	local cur_wgc_proto cur_wgc_dis
	cur_wgc_proto="$(uci -q get network.wgclient.proto 2>/dev/null || true)"
	cur_wgc_dis="$(uci -q get network.wgclient.disabled 2>/dev/null || echo 0)"
	if [ -n "$(uci -q get network.wg0.proto 2>/dev/null || true)" ] || uci -q get network.wg0 >/dev/null 2>&1; then
		uci -q set network.wg0.auto='0'
		uci -q set network.wg0.disabled='1'
		uci commit network
	fi
	uci -q set equipe_dashboard.wireguard=feature
	uci -q set equipe_dashboard.wireguard.server_enabled='0'
	if [ -z "$cur_wgc_proto" ] || [ "$cur_wgc_dis" = "1" ]; then
		uci -q set equipe_dashboard.wireguard.enabled='0'
	fi
	uci commit equipe_dashboard 2>/dev/null || true
	/sbin/ifdown wg0 >/dev/null 2>&1 || true
	ip route flush dev wg0 2>/dev/null || true
	ip link delete dev wg0 2>/dev/null || true
	wireguard_firewall_cleanup
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
	sleep 1
	wireguard_status_json
}

wireguard_autostart_toggle() {
	local val target_val changed=0
	val="${1:-1}"
	case "$val" in
		1|true|on)
			target_val='1'
			ark_clear_feature_user_disabled wireguard || true
			;;
		*)
			target_val='0'
			;;
	esac
	if [ -n "$(uci -q get network.wg0.proto 2>/dev/null || true)" ] || uci -q get network.wg0 >/dev/null 2>&1; then
		uci -q set "network.wg0.auto=$target_val"
		changed=1
	fi
	if [ -n "$(uci -q get network.wgclient.proto 2>/dev/null || true)" ] || uci -q get network.wgclient >/dev/null 2>&1; then
		uci -q set "network.wgclient.auto=$target_val"
		changed=1
	fi
	uci -q set equipe_dashboard.wireguard=feature
	uci -q set "equipe_dashboard.wireguard.autostart=$target_val"
	uci commit equipe_dashboard 2>/dev/null || true
	[ "$changed" -eq 1 ] && uci commit network
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
	echo ok
}

_wg_valid_endpoint() {
	local ep="$1" host="" port=""
	[ -n "$ep" ] || return 1
	case "$ep" in
		*[!A-Za-z0-9.:\[\]-]*) return 1 ;;
	esac
	case "$ep" in
		\[*\]:*)
			host="${ep#\[}"; host="${host%%\]:*}"
			port="${ep##*\]:}"
			valid_ipv6 "$host" || return 1
			valid_uint_range "$port" 1 65535 || return 1
			return 0
			;;
		\[*\])
			host="${ep#\[}"; host="${host%\]}"
			valid_ipv6 "$host" || return 1
			return 0
			;;
		*:*:*)
			valid_ipv6 "$ep" || return 1
			return 0
			;;
		*:*)
			host="${ep%:*}"
			port="${ep##*:}"
			valid_uint_range "$port" 1 65535 || return 1
			;;
		*)
			host="$ep"
			;;
	esac
	if valid_ipv4 "$host"; then
		return 0
	fi
	printf '%s' "$host" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$'
}

wireguard_peer_add() {
	local name req_ip custom_endpoint tunnel_mode clean_name server_pub server_port client_ip aip h client_priv
	local client_pub client_psk sec cur_desc cur_pk psec wan_ip wan_ipv6 is_cgnat endpoint full_endpoint host_num lan_net
	local lan_prefix client_allowed_ips cfg_file psk_tmp conf_txt qr_svg wg_mtu root_pfx wg_dir
	local wg0_addrs addr wg_v4_ip wg_v4_prefix wg_v4_cidr wg_has_v6 wg_v6_prefix wg_v6_cidr
	local used_hosts next_host client_v6_ip client_addr_line client_dns_line wg_live_allowed old_replaced_pks
	root_pfx="${ARK_ROOT:-}"
	wg_dir="${root_pfx}/etc/wireguard"
	name="$1"
	req_ip="$2"
	custom_endpoint="$3"
	tunnel_mode="${4:-full}"

	[ -n "$name" ] || { echo 'Nome do cliente obrigatorio' >&2; return 2; }
	clean_name="$(printf '%s' "$name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
	[ -n "$clean_name" ] || clean_name="cliente-$(date +%s)"

	if [ -n "$req_ip" ]; then
		valid_ipv4 "$req_ip" || { echo 'IP do cliente invalido' >&2; return 2; }
		case "${req_ip##*.}" in
			0|255) echo 'IP do cliente invalido' >&2; return 2 ;;
		esac
	fi

	if [ -n "$custom_endpoint" ]; then
		_wg_valid_endpoint "$custom_endpoint" || { echo 'Endpoint personalizado invalido' >&2; return 2; }
	fi

	if [ ! -s "${wg_dir}/server_private.key" ] || [ -z "$(uci -q get network.wg0.proto)" ]; then
		wireguard_server_setup "51820" "10.14.0.1/24" >/dev/null 2>&1 || true
	fi
	server_pub="$(cat "${wg_dir}/server_public.key" 2>/dev/null || true)"
	server_port="$(uci -q get network.wg0.listen_port || printf '51820')"

	wg_v4_ip="10.14.0.1"
	wg_v4_cidr="24"
	wg_has_v6=0
	wg_v6_prefix=""
	wg_v6_cidr="64"
	wg0_addrs="$(uci -q get network.wg0.addresses 2>/dev/null || true)"
	for addr in $wg0_addrs; do
		case "$addr" in
			*:*)
				if valid_ipv6 "${addr%%/*}"; then
					wg_has_v6=1
					wg_v6_prefix="${addr%%::*}"
					case "$addr" in
						*/*) wg_v6_cidr="${addr##*/}" ;;
					esac
				fi
				;;
			*.*)
				if valid_ipv4 "${addr%%/*}"; then
					wg_v4_ip="${addr%%/*}"
					case "$addr" in
						*/*) wg_v4_cidr="${addr##*/}" ;;
					esac
				fi
				;;
		esac
	done
	wg_v4_prefix="${wg_v4_ip%.*}"

	client_ip="$req_ip"
	if [ -n "$client_ip" ]; then
		if [ "$client_ip" = "$wg_v4_ip" ]; then
			echo "IP do cliente conflita com o endereco do servidor WireGuard ($wg_v4_ip)" >&2
			return 2
		fi
		if ! _wg_ipv4_in_cidr "$client_ip" "$wg_v4_ip" "$wg_v4_cidr"; then
			echo "IP $client_ip esta fora da sub-rede do servidor WireGuard (${wg_v4_ip}/${wg_v4_cidr})" >&2
			return 2
		fi
		for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
			cur_desc="$(uci -q get "network.$sec.description" 2>/dev/null || printf '%s' "$sec")"
			[ "$cur_desc" = "$clean_name" ] && continue
			for aip in $(uci -q get "network.$sec.allowed_ips" 2>/dev/null || true); do
				if [ "${aip%%/*}" = "$client_ip" ]; then
					echo "IP $client_ip ja esta em uso pelo dispositivo '$cur_desc'. Escolha outro IP ou deixe vazio para alocacao automatica." >&2
					return 2
				fi
			done
		done
	else
		used_hosts=" ${wg_v4_ip##*.} "
		for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
			for aip in $(uci -q get "network.$sec.allowed_ips" 2>/dev/null || true); do
				case "$aip" in
					"${wg_v4_prefix}".*)
						h="${aip#"${wg_v4_prefix}".}"
						h="${h%%/*}"
						case "$h" in
							''|*[!0-9]*) ;;
							*) used_hosts="${used_hosts}${h} " ;;
						esac
						;;
				esac
			done
		done
		next_host=2
		client_ip=""
		while [ "$next_host" -le 254 ]; do
			case "$used_hosts" in
				*" $next_host "*) ;;
				*) client_ip="${wg_v4_prefix}.${next_host}"; break ;;
			esac
			next_host=$((next_host + 1))
		done
		if [ -z "$client_ip" ]; then
			echo 'Sub-rede WireGuard esgotada (maximo de 253 clientes na faixa /24)' >&2
			return 2
		fi
	fi

	client_priv="$(wg genkey)"
	client_pub="$(printf '%s' "$client_priv" | wg pubkey)"
	client_psk="$(wg genpsk 2>/dev/null || true)"

	old_replaced_pks=""
	for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
		cur_desc="$(uci -q get "network.$sec.description" || true)"
		cur_pk="$(uci -q get "network.$sec.public_key" || true)"
		if [ "$cur_desc" = "$clean_name" ] || [ "$cur_pk" = "$client_pub" ]; then
			[ -n "$cur_pk" ] && old_replaced_pks="${old_replaced_pks:+${old_replaced_pks} }${cur_pk}"
			uci -q delete "network.$sec"
		fi
	done

	host_num="${client_ip##*.}"
	[ -n "$host_num" ] || host_num=2
	client_v6_ip=""
	if [ "$wg_has_v6" = "1" ] && [ -n "$wg_v6_prefix" ]; then
		client_v6_ip="${wg_v6_prefix}::${host_num}"
	fi

	psec="$(uci add network wireguard_wg0)"
	uci -q set "network.$psec.description=$clean_name"
	uci -q set "network.$psec.public_key=$client_pub"
	[ -n "$client_psk" ] && uci -q set "network.$psec.preshared_key=$client_psk"
	uci -q add_list "network.$psec.allowed_ips=$client_ip/32"
	[ -n "$client_v6_ip" ] && uci -q add_list "network.$psec.allowed_ips=$client_v6_ip/128"
	uci -q set "network.$psec.route_allowed_ips=1"
	uci commit network

	wan_ip="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
	[ -n "$wan_ip" ] || wan_ip="$(uci -q get network.wan.ipaddr 2>/dev/null || true)"
	[ -n "$wan_ip" ] || wan_ip="$(uci -q get network.wan1.ipaddr 2>/dev/null || true)"
	wan_ipv6="$(ip -6 addr show scope global 2>/dev/null | awk '/inet6 2/ {print $2}' | cut -d/ -f1 | head -n 1)"
	[ -n "$wan_ipv6" ] || wan_ipv6="$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"

	is_cgnat=false
	_wg_is_cgnat_or_private "$wan_ip" && is_cgnat=true

	if [ -z "$custom_endpoint" ]; then
		custom_endpoint="$(uci -q get equipe_dashboard.wireguard.endpoint 2>/dev/null || true)"
		[ -n "$custom_endpoint" ] && ! _wg_valid_endpoint "$custom_endpoint" && custom_endpoint=""
	fi
	if [ -n "$custom_endpoint" ]; then
		endpoint="$custom_endpoint"
	elif [ "$is_cgnat" = true ] && [ -n "$wan_ipv6" ]; then
		endpoint="$wan_ipv6"
	else
		endpoint="${wan_ip:-$wan_ipv6}"
	fi
	[ -n "$endpoint" ] || endpoint="192.168.73.1"

	if [ "$tunnel_mode" = "split" ]; then
		lan_net="$(uci -q get network.lan.ipaddr || printf '192.168.1.1')"
		lan_prefix="$(ipv4_prefix24 "$lan_net")"
		if [ -n "$client_v6_ip" ]; then
			client_allowed_ips="$lan_prefix.0/24, ${wg_v4_prefix}.0/${wg_v4_cidr}, ${wg_v6_prefix}::/${wg_v6_cidr}"
		else
			client_allowed_ips="$lan_prefix.0/24, ${wg_v4_prefix}.0/${wg_v4_cidr}"
		fi
	else
		if [ -n "$client_v6_ip" ]; then
			client_allowed_ips="0.0.0.0/0, ::/0"
		else
			client_allowed_ips="0.0.0.0/0"
		fi
	fi

	client_ip="$(printf '%s' "$client_ip" | tr -d '\r\n ')"
	endpoint="$(printf '%s' "$endpoint" | tr -d '\r\n ')"
	server_port="$(printf '%s' "$server_port" | tr -d '\r\n ')"

	case "$endpoint" in
		\[*\]:*) full_endpoint="$endpoint" ;;
		\[*\]) full_endpoint="$endpoint:$server_port" ;;
		*:*:*) full_endpoint="[$endpoint]:$server_port" ;;
		*:*) full_endpoint="$endpoint" ;;
		*) full_endpoint="$endpoint:$server_port" ;;
	esac

	if [ -n "$client_v6_ip" ]; then
		client_addr_line="${client_ip}/${wg_v4_cidr}, ${client_v6_ip}/${wg_v6_cidr}"
		client_dns_line="${wg_v4_ip}, 1.1.1.1, 2606:4700:4700::1111"
		wg_live_allowed="${client_ip}/32,${client_v6_ip}/128"
	else
		client_addr_line="${client_ip}/${wg_v4_cidr}"
		client_dns_line="${wg_v4_ip}, 1.1.1.1"
		wg_live_allowed="${client_ip}/32"
	fi

	mkdir -p "${wg_dir}/clients"
	chmod 700 "${wg_dir}/clients"
	cfg_file="${wg_dir}/clients/$clean_name.conf"
	wg_mtu="$(ark_optimal_wg_mtu 2>/dev/null || uci -q get network.wg0.mtu 2>/dev/null || echo 1412)"
	case "$wg_mtu" in ''|*[!0-9]*) wg_mtu=1412 ;; esac

	(
		umask 077
		cat > "$cfg_file" <<EOF
[Interface]
PrivateKey = $client_priv
Address = $client_addr_line
DNS = $client_dns_line
MTU = $wg_mtu

[Peer]
PublicKey = $server_pub
$( [ -n "$client_psk" ] && printf 'PresharedKey = %s\n' "$client_psk" )
Endpoint = $full_endpoint
AllowedIPs = $client_allowed_ips
PersistentKeepalive = 25
EOF
	)
	chmod 600 "$cfg_file"

	if [ -d "${root_pfx}/sys/class/net/wg0" ] && command -v wg >/dev/null 2>&1; then
		for cur_pk in $old_replaced_pks; do
			wg set wg0 peer "$cur_pk" remove 2>/dev/null || true
		done
		if [ -n "$client_psk" ]; then
			psk_tmp="${root_pfx}/tmp/ark-wg-psk.$$"
			rm -f "$psk_tmp" 2>/dev/null || true
			( umask 077 && printf '%s' "$client_psk" > "$psk_tmp" )
			wg set wg0 peer "$client_pub" preshared-key "$psk_tmp" allowed-ips "$wg_live_allowed" 2>/dev/null || true
			rm -f "$psk_tmp" 2>/dev/null || true
		else
			wg set wg0 peer "$client_pub" allowed-ips "$wg_live_allowed" 2>/dev/null || true
		fi
		ip route replace "$client_ip/32" dev wg0 2>/dev/null || true
		[ -n "$client_v6_ip" ] && ip -6 route replace "$client_v6_ip/128" dev wg0 2>/dev/null || true
	else
		ifup wg0 >/dev/null 2>&1 || true
	fi

	conf_txt="$(cat "$cfg_file" | json_text_escape)"
	qr_svg=""
	if command -v qrencode >/dev/null 2>&1; then
		qr_svg="$(qrencode -t SVG --svg-path --inline -o - < "$cfg_file" 2>/dev/null | json_text_escape || true)"
	fi

	printf '{"ok":true,"name":"%s","clean_name":"%s","public_key":"%s","ip":"%s","endpoint":"%s","conf":"%s","qr_svg":"%s"}\n' \
		"$(json_escape "$name")" "$(json_escape "$clean_name")" "$(json_escape "$client_pub")" "$(json_escape "$client_ip")" "$(json_escape "$full_endpoint")" "$conf_txt" "$qr_svg"
}

wireguard_peer_delete() {
	local target deleted_pk deleted_ips sec pk nm aip root_pfx="${ARK_ROOT:-}"
	target="$1"
	[ -n "$target" ] || { echo 'Chave ou nome do peer obrigatorio' >&2; return 2; }
	# L5A-P0-15: Aceitar chave publica Base64 valida (RFC 4648 §4, permite '/') OU nome/secao seguro sem '/' nem '..'
	if ! printf '%s' "$target" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; then
		case "$target" in
			*/*|*..*|*[!A-Za-z0-9_.-]*) echo 'Identificador de peer invalido' >&2; return 2 ;;
		esac
	fi

	deleted_pk=""
	deleted_ips=""
	for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
		pk="$(uci -q get "network.$sec.public_key" || true)"
		nm="$(uci -q get "network.$sec.description" || true)"
		if [ "$pk" = "$target" ] || [ "$nm" = "$target" ] || [ "$sec" = "$target" ]; then
			deleted_pk="$pk"
			deleted_ips="$(uci -q get "network.$sec.allowed_ips" 2>/dev/null || true)"
			uci -q delete "network.$sec"
			case "$nm" in
				''|*/*|*..*|*[!A-Za-z0-9_.-]*) ;;
				*) rm -f "${root_pfx}/etc/wireguard/clients/$nm.conf" 2>/dev/null || true ;;
			esac
		fi
	done
	uci commit network

	if [ -n "$deleted_pk" ] && [ -d "${root_pfx}/sys/class/net/wg0" ] && command -v wg >/dev/null 2>&1; then
		wg set wg0 peer "$deleted_pk" remove 2>/dev/null || true
		for aip in $deleted_ips; do
			case "$aip" in
				*:*) ip -6 route del "$aip" dev wg0 2>/dev/null || true ;;
				*.*) ip route del "$aip" dev wg0 2>/dev/null || true ;;
			esac
		done
	fi

	wireguard_status_json
}

wireguard_peer_qr() {
	local target cfg_file peer_name sec pk nm conf_txt qr_svg is_b64_pk=0 root_pfx="${ARK_ROOT:-}"
	target="$1"
	[ -n "$target" ] || { echo 'Nome ou chave do peer obrigatorio' >&2; return 2; }
	if printf '%s' "$target" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; then
		is_b64_pk=1
	else
		case "$target" in
			*/*|*..*|*[!A-Za-z0-9_.-]*)
				printf '{"ok":false,"error":"Identificador de peer invalido"}\n'
				return 2
				;;
		esac
	fi

	cfg_file=""
	peer_name="$target"
	if [ "$is_b64_pk" = "0" ] && [ -f "${root_pfx}/etc/wireguard/clients/$target.conf" ] && [ ! -L "${root_pfx}/etc/wireguard/clients/$target.conf" ]; then
		cfg_file="${root_pfx}/etc/wireguard/clients/$target.conf"
	else
		for sec in $(uci -q show network 2>/dev/null | grep '=wireguard_wg0$' | cut -d. -f2 | cut -d= -f1); do
			pk="$(uci -q get "network.$sec.public_key" || true)"
			nm="$(uci -q get "network.$sec.description" || true)"
			if [ "$pk" = "$target" ] || [ "$nm" = "$target" ]; then
				case "$nm" in
					''|*/*|*..*|*[!A-Za-z0-9_.-]*) ;;
					*)
						peer_name="$nm"
						[ -f "${root_pfx}/etc/wireguard/clients/$nm.conf" ] && [ ! -L "${root_pfx}/etc/wireguard/clients/$nm.conf" ] && cfg_file="${root_pfx}/etc/wireguard/clients/$nm.conf"
						;;
				esac
				break
			fi
		done
	fi

	if [ -z "$cfg_file" ] || [ ! -f "$cfg_file" ]; then
		printf '{"ok":false,"error":"Arquivo de configuracao .conf nao encontrado para este cliente"}\n'
		return 1
	fi

	conf_txt="$(cat "$cfg_file" | json_text_escape)"
	qr_svg=""
	if command -v qrencode >/dev/null 2>&1; then
		qr_svg="$(qrencode -t SVG --svg-path --inline -o - < "$cfg_file" 2>/dev/null | json_text_escape || true)"
	fi

	printf '{"ok":true,"name":"%s","conf":"%s","qr_svg":"%s"}\n' \
		"$(json_escape "$peer_name")" "$conf_txt" "$qr_svg"
}

b64_decode_str() {
	local raw_input clean_b64
	raw_input="${1:-}"
	if [ -z "$raw_input" ]; then
		raw_input="$(cat)"
	fi
	[ -n "$raw_input" ] || return 1

	case "$raw_input" in
		*"[Interface]"*|*"[Peer]"*)
			printf '%s\n' "$raw_input"
			return 0
			;;
	esac

	clean_b64="$(printf '%s' "$raw_input" | tr -d '\r\n ')"

	# Sempre passa payload via STDIN (nunca via ARGV/sys.argv) para nao expor PrivateKey em ps / /proc/<pid>/cmdline
	if command -v ucode >/dev/null 2>&1 && printf '%s' "$clean_b64" | ucode -e 'let fs = require("fs"); let s = fs.stdin.read("all"); if (!s) exit(1); let d = b64dec(s); if (d == null) exit(1); printf("%s", d);' 2>/dev/null; then
		return 0
	elif command -v lua >/dev/null 2>&1 && printf '%s' "$clean_b64" | lua -e 'local ok,nx=pcall(require,"nixio"); if not (ok and nx and nx.bin and nx.bin.b64decode) then os.exit(1) end; local s=io.read("*all"); io.write(nx.bin.b64decode(s) or "")' 2>/dev/null; then
		return 0
	elif command -v python3 >/dev/null 2>&1; then
		printf '%s' "$clean_b64" | python3 -c "import sys, base64; sys.stdout.write(base64.b64decode(sys.stdin.read()).decode('utf-8', errors='replace'))"
	elif command -v python >/dev/null 2>&1; then
		printf '%s' "$clean_b64" | python -c "import sys, base64; sys.stdout.write(base64.b64decode(sys.stdin.read()).decode('utf-8', errors='replace'))"
	elif command -v base64 >/dev/null 2>&1; then
		printf '%s' "$clean_b64" | base64 -d 2>/dev/null || printf '%s' "$clean_b64" | base64 -D 2>/dev/null
	elif command -v openssl >/dev/null 2>&1; then
		printf '%s' "$clean_b64" | openssl base64 -d 2>/dev/null
	fi
}

b64_encode_file() {
	local file
	file="$1"
	[ -s "$file" ] || return 0
	if command -v ucode >/dev/null 2>&1 && ucode -e 'let fs = require("fs"); let c = fs.readfile(ARGV[0]); if (!c) exit(1); print(b64enc(c));' -- "$file" 2>/dev/null; then
		return 0
	elif command -v lua >/dev/null 2>&1 && cat "$file" 2>/dev/null | lua -e 'local ok,nx=pcall(require,"nixio"); if not (ok and nx and nx.bin and nx.bin.b64encode) then os.exit(1) end; local s=io.read("*all"); io.write(nx.bin.b64encode(s) or "")' 2>/dev/null; then
		return 0
	elif command -v python3 >/dev/null 2>&1; then
		python3 -c "import sys, base64; sys.stdout.write(base64.b64encode(open(sys.argv[1], 'rb').read()).decode('ascii'))" "$file"
	elif command -v python >/dev/null 2>&1; then
		python -c "import sys, base64; sys.stdout.write(base64.b64encode(open(sys.argv[1], 'rb').read()).decode('ascii'))" "$file"
	elif command -v base64 >/dev/null 2>&1; then
		base64 "$file" 2>/dev/null | tr -d '\r\n'
	fi
}

wireguard_client_validate_ranges() {
	local raw="$1" item clean=""
	for item in $(printf '%s' "$raw" | tr ',;' '  '); do
		[ -n "$item" ] || continue
		if valid_cidr4_or_ipv4 "$item" || valid_cidr6_or_ipv6 "$item"; then
			clean="${clean:+$clean, }$item"
		else
			echo "IP ou faixa CIDR invalida: $item" >&2
			return 1
		fi
	done
	printf '%s' "$clean"
	return 0
}

wireguard_client_access_set() {
	local mode="${1:-admin}" raw_ranges="${2:-}" in_ks="${3:-}" clean_ranges="" ks_val=""
	case "$mode" in
		isolated|admin|ranges|full_lan) ;;
		*) echo "Modo de acesso VPN invalido: $mode" >&2; exit 2 ;;
	esac
	if [ "$mode" = "ranges" ]; then
		clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || exit 2
		[ -n "$clean_ranges" ] || { echo "Informe pelo menos um IP ou faixa CIDR valida (ex: 192.168.73.10 ou 192.168.73.0/24)" >&2; exit 2; }
	elif [ -n "$raw_ranges" ]; then
		clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || exit 2
	fi

	local cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
	uci -q set equipe_dashboard.vpn=vpn
	uci -q set "equipe_dashboard.vpn.wgclient_access_mode=$mode"
	uci -q set "equipe_dashboard.vpn.wgclient_allowed_ranges=$clean_ranges"
	if [ -n "$in_ks" ]; then
		case "$in_ks" in 1|true|on) ks_val="1" ;; *) ks_val="0" ;; esac
		uci -q set "equipe_dashboard.vpn.wgclient_killswitch=$ks_val"
	else
		ks_val="$(uci -q get equipe_dashboard.vpn.wgclient_killswitch 2>/dev/null || echo 0)"
	fi
	uci commit equipe_dashboard

	if [ -n "$(uci -q get network.wgclient.proto 2>/dev/null || true)" ]; then
		wireguard_client_firewall_setup "0"
	fi
	printf '{"ok":true,"access_mode":"%s","allowed_ranges":"%s","killswitch":%s,"admin_ports":"%s"}\n' \
		"$(json_escape "$mode")" "$(json_escape "$clean_ranges")" "$([ "$ks_val" = "1" ] && printf true || printf false)" "$(json_escape "$(wireguard_client_detect_admin_ports)")"
}

wireguard_client_killswitch_set() {
	local val="${1:-0}" ks_val="0" cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	case "$val" in 1|true|on) ks_val="1" ;; *) ks_val="0" ;; esac
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
	uci -q set equipe_dashboard.vpn=vpn
	uci -q set "equipe_dashboard.vpn.wgclient_killswitch=$ks_val"
	uci commit equipe_dashboard
	if [ -n "$(uci -q get network.wgclient.proto 2>/dev/null || true)" ]; then
		wireguard_client_firewall_setup "0"
	fi
	printf '{"ok":true,"killswitch":%s}\n' "$([ "$ks_val" = "1" ] && printf true || printf false)"
}

_wg_conf_get_val() {
	local conf="$1" key="$2"
	awk -v k="$(printf '%s' "$key" | tr 'A-Z' 'a-z')" '
		{
			sub(/\r$/, "")
			sub(/^[[:space:]]+/, "")
			sub(/[[:space:]]+$/, "")
			if ($0 == "" || substr($0, 1, 1) == "#" || substr($0, 1, 1) == ";") next
			eq = index($0, "=")
			if (eq <= 1) next
			lhs = substr($0, 1, eq - 1)
			sub(/[[:space:]]+$/, "", lhs)
			if (tolower(lhs) == k) {
				rhs = substr($0, eq + 1)
				sub(/^[[:space:]]+/, "", rhs)
				sub(/[[:space:]]+$/, "", rhs)
				print rhs
				exit
			}
		}
	' "$conf"
}

_wg_conf_get_all_vals() {
	local conf="$1" key="$2"
	awk -v k="$(printf '%s' "$key" | tr 'A-Z' 'a-z')" '
		{
			sub(/\r$/, "")
			sub(/^[[:space:]]+/, "")
			sub(/[[:space:]]+$/, "")
			if ($0 == "" || substr($0, 1, 1) == "#" || substr($0, 1, 1) == ";") next
			eq = index($0, "=")
			if (eq <= 1) next
			lhs = substr($0, 1, eq - 1)
			sub(/[[:space:]]+$/, "", lhs)
			if (tolower(lhs) == k) {
				rhs = substr($0, eq + 1)
				n = split(rhs, parts, ",")
				for (i = 1; i <= n; i++) {
					v = parts[i]
					sub(/^[[:space:]]+/, "", v)
					sub(/[[:space:]]+$/, "", v)
					if (v != "") print v
				}
			}
		}
	' "$conf"
}

_wg_valid_key() {
	local k="$1"
	_ark_val_no_crlf "$k" || return 1
	[ "${#k}" -eq 44 ] || return 1
	printf '%s\n' "$k" | grep -Eq '^[A-Za-z0-9+/]{43}=$'
}

_wg_valid_cidr() {
	local val="$1" ip mask
	_ark_val_no_crlf "$val" || return 1
	case "$val" in
		''|*/*/*) return 1 ;;
		*/*)
			ip="${val%/*}"
			mask="${val#*/}"
			if valid_ipv4 "$ip"; then
				valid_uint_range "$mask" 0 32
			elif valid_ipv6 "$ip"; then
				valid_uint_range "$mask" 0 128
			else
				return 1
			fi
			;;
		*)
			valid_ipv4 "$val" || valid_ipv6 "$val"
			;;
	esac
}

_wg_valid_hostname() {
	local h="$1"
	_ark_val_no_crlf "$h" || return 1
	[ -n "$h" ] && [ "${#h}" -le 253 ] || return 1
	case "$h" in
		-*|*-|.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;;
	esac
	case "$h" in
		*[!0-9.]*)
			printf '%s\n' "$h" | grep -Eq '^([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)*[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$'
			;;
		*)
			valid_ipv4 "$h"
			;;
	esac
}

_wg_valid_awg_h() {
	local v="$1"
	_ark_val_no_crlf "$v" || return 1
	awk -v s="$v" '
		BEGIN {
			if (s ~ /^[0-9]+$/) {
				n = s + 0
				exit (n >= 0 && n <= 4294967295) ? 0 : 1
			}
			if (s ~ /^[0-9]+-[0-9]+$/) {
				split(s, a, "-")
				lo = a[1] + 0; hi = a[2] + 0
				exit (lo >= 0 && hi <= 4294967295 && lo <= hi) ? 0 : 1
			}
			exit 1
		}
	'
}

_wireguard_client_import_impl() {
	local b64 tmp_conf tmp_addrs tmp_dns tmp_aips privkey pubkey preshared_key endpoint keepalive mtu opt_mtu ep_host ep_port s a
	local d sec allowed_count aip in_mode in_ranges in_killswitch clean_ranges conf_path
	local awg_jc awg_jmin awg_jmax awg_s1 awg_s2 awg_h1 awg_h2 awg_h3 awg_h4 is_awg proto_client _awg_v _awg_h
	local root_pfx="${ARK_ROOT:-}" tmp_base cfg_dir wg_dir
	_wg_reject_ap_or_hub || return 2
	in_mode="${2:-}"
	in_ranges="${3:-}"
	in_killswitch="${4:-}"
	b64=""
	if [ -n "${ARK_WG_CLIENT_CONF_B64:-}" ]; then
		b64="$ARK_WG_CLIENT_CONF_B64"
		unset ARK_WG_CLIENT_CONF_B64
	elif [ "${1:-}" = "-" ]; then
		b64="$(cat)"
	elif [ "${1:-}" = "--env" ]; then
		b64=""
	else
		case "${1:-}" in
			file:*)
				conf_path="${1#file:}"
				if [ -f "$conf_path" ] && [ ! -L "$conf_path" ]; then
					b64="$(cat "$conf_path" 2>/dev/null || true)"
					case "$conf_path" in /tmp/*) rm -f "$conf_path" 2>/dev/null || true ;; esac
				fi
				;;
			*)
				b64="${1:-}"
				;;
		esac
	fi
	[ -n "$b64" ] || b64="$(cat)"
	[ -n "$b64" ] || { echo 'Conteudo da configuracao vazio' >&2; return 2; }

	if [ -n "$in_mode" ]; then
		case "$in_mode" in
			isolated|admin|ranges|full_lan) ;;
			*) echo "Modo de acesso VPN invalido: $in_mode" >&2; return 2 ;;
		esac
		if [ "$in_mode" = "ranges" ]; then
			clean_ranges="$(wireguard_client_validate_ranges "$in_ranges")" || return 2
			[ -n "$clean_ranges" ] || { echo "Informe pelo menos um IP ou faixa CIDR valida para o modo de faixas especificas" >&2; return 2; }
		elif [ -n "$in_ranges" ]; then
			clean_ranges="$(wireguard_client_validate_ranges "$in_ranges")" || return 2
		fi
	fi

	mkdir -p "${root_pfx}/tmp" 2>/dev/null || true
	tmp_base="${root_pfx}/tmp/ark_wg_client.$$"
	tmp_conf="${tmp_base}.conf"
	tmp_addrs="${tmp_base}.addrs"
	tmp_dns="${tmp_base}.dns"
	tmp_aips="${tmp_base}.aips"
	rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null || true
	( umask 077 && b64_decode_str "$b64" > "$tmp_conf" 2>/dev/null )
	[ -s "$tmp_conf" ] || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Falha ao decodificar arquivo .conf' >&2; return 2; }

	privkey="$(_wg_conf_get_val "$tmp_conf" 'PrivateKey')"
	pubkey="$(_wg_conf_get_val "$tmp_conf" 'PublicKey')"
	preshared_key="$(_wg_conf_get_val "$tmp_conf" 'PresharedKey')"
	endpoint="$(_wg_conf_get_val "$tmp_conf" 'Endpoint')"
	keepalive="$(_wg_conf_get_val "$tmp_conf" 'PersistentKeepalive')"
	mtu="$(_wg_conf_get_val "$tmp_conf" 'MTU')"
	opt_mtu="$(ark_optimal_wg_mtu 2>/dev/null || echo 1412)"
	case "$mtu" in
		''|*[!0-9]*) mtu="$opt_mtu" ;;
		*)
			[ "$mtu" -gt "$opt_mtu" ] && mtu="$opt_mtu"
			[ "$mtu" -lt 1280 ] && mtu=1280
			;;
	esac

	[ -n "$privkey" ] || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Chave Privada (PrivateKey) nao encontrada no .conf' >&2; return 2; }
	_wg_valid_key "$privkey" || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Chave Privada (PrivateKey) invalida no .conf (esperado Base64 de 44 caracteres)' >&2; return 2; }

	[ -n "$pubkey" ] || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Chave Publica do Servidor (PublicKey) nao encontrada no .conf' >&2; return 2; }
	_wg_valid_key "$pubkey" || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Chave Publica (PublicKey) invalida no .conf (esperado Base64 de 44 caracteres)' >&2; return 2; }

	if [ -n "$preshared_key" ]; then
		_wg_valid_key "$preshared_key" || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Chave PresharedKey invalida no .conf (esperado Base64 de 44 caracteres)' >&2; return 2; }
	fi

	[ -n "$endpoint" ] || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Endpoint do Servidor nao encontrado no .conf' >&2; return 2; }
	if [ -n "$keepalive" ]; then
		valid_uint_range "$keepalive" 0 65535 || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'PersistentKeepalive invalido no .conf' >&2; return 2; }
	fi

	case "$endpoint" in
		\[*\]:*)
			ep_host="${endpoint#\[}"
			ep_host="${ep_host%%\]*}"
			ep_port="${endpoint##*\]:}"
			if [ "$endpoint" != "[${ep_host}]:${ep_port}" ] || ! valid_ipv6 "$ep_host"; then
				rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
				echo 'Endpoint IPv6 invalido no .conf' >&2
				return 2
			fi
			;;
		\[*\])
			ep_host="${endpoint#\[}"
			ep_host="${ep_host%\]}"
			ep_port="51820"
			if [ "$endpoint" != "[${ep_host}]" ] || ! valid_ipv6 "$ep_host"; then
				rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
				echo 'Endpoint IPv6 invalido no .conf' >&2
				return 2
			fi
			;;
		*:*:*)
			if valid_ipv6 "$endpoint"; then
				ep_host="$endpoint"
				ep_port="51820"
			else
				rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
				echo 'Endpoint IPv6 invalido no .conf (use [ipv6]:porta)' >&2
				return 2
			fi
			;;
		*:*)
			ep_host="${endpoint%:*}"
			ep_port="${endpoint##*:}"
			if ! valid_ipv4 "$ep_host" && ! _wg_valid_hostname "$ep_host"; then
				rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
				echo 'Host do Endpoint invalido no .conf' >&2
				return 2
			fi
			;;
		*)
			ep_host="$endpoint"
			ep_port="51820"
			if ! valid_ipv4 "$ep_host" && ! _wg_valid_hostname "$ep_host"; then
				rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
				echo 'Host do Endpoint invalido no .conf' >&2
				return 2
			fi
			;;
	esac
	valid_uint_range "$ep_port" 1 65535 || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Porta do Endpoint invalida no .conf' >&2; return 2; }

	# Extração e validação de Parâmetros de Ofuscação Anti-DPI AmneziaWG
	awg_jc="$(_wg_conf_get_val "$tmp_conf" 'Jc')"
	awg_jmin="$(_wg_conf_get_val "$tmp_conf" 'Jmin')"
	awg_jmax="$(_wg_conf_get_val "$tmp_conf" 'Jmax')"
	awg_s1="$(_wg_conf_get_val "$tmp_conf" 'S1')"
	awg_s2="$(_wg_conf_get_val "$tmp_conf" 'S2')"
	awg_h1="$(_wg_conf_get_val "$tmp_conf" 'H1')"
	awg_h2="$(_wg_conf_get_val "$tmp_conf" 'H2')"
	awg_h3="$(_wg_conf_get_val "$tmp_conf" 'H3')"
	awg_h4="$(_wg_conf_get_val "$tmp_conf" 'H4')"

	for _awg_v in "$awg_jc" "$awg_jmin" "$awg_jmax" "$awg_s1" "$awg_s2"; do
		[ -z "$_awg_v" ] && continue
		valid_uint_range "$_awg_v" 0 65535 || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Parametro numerico AmneziaWG (Jc/Jmin/Jmax/S1/S2) invalido no .conf' >&2; return 2; }
	done
	for _awg_h in "$awg_h1" "$awg_h2" "$awg_h3" "$awg_h4"; do
		[ -z "$_awg_h" ] && continue
		_wg_valid_awg_h "$_awg_h" || { rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null; echo 'Parametro AmneziaWG H1..H4 invalido no .conf' >&2; return 2; }
	done

	is_awg=0
	if [ -n "$awg_jc" ] || [ -n "$awg_jmin" ] || [ -n "$awg_jmax" ] || \
	   [ -n "$awg_s1" ] || [ -n "$awg_s2" ] || \
	   [ -n "$awg_h1" ] || [ -n "$awg_h2" ] || [ -n "$awg_h3" ] || [ -n "$awg_h4" ]; then
		is_awg=1
	fi

	# SEC-10: exige /usr/bin/awg (pacote amneziawg-tools) para configuracoes AmneziaWG — nunca rebaixa silenciosamente!
	proto_client="wireguard"
	if [ "$is_awg" -eq 1 ]; then
		if [ -x "${root_pfx}/usr/bin/awg" ] || { [ -z "$root_pfx" ] && command -v awg >/dev/null 2>&1; }; then
			proto_client="amneziawg"
		else
			rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
			echo 'Configuracao AmneziaWG detectada, mas o binario /usr/bin/awg (pacote amneziawg-tools) nao esta instalado neste roteador. Instale amneziawg-tools para usar ofuscacao Anti-DPI.' >&2
			return 2
		fi
	fi

	# Extrai e valida Address, DNS e AllowedIPs sem glob expansion antes de modificar UCI
	( umask 077 && _wg_conf_get_all_vals "$tmp_conf" 'Address' > "$tmp_addrs" )
	( umask 077 && _wg_conf_get_all_vals "$tmp_conf" 'DNS' > "$tmp_dns" )
	( umask 077 && _wg_conf_get_all_vals "$tmp_conf" 'AllowedIPs' > "$tmp_aips" )

	while IFS= read -r a; do
		[ -n "$a" ] || continue
		if ! valid_cidr4_or_ipv4 "$a" && ! valid_cidr6_or_ipv6 "$a"; then
			rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
			echo "Endereco (Address) invalido no .conf: $a" >&2
			return 2
		fi
	done < "$tmp_addrs"

	while IFS= read -r d; do
		[ -n "$d" ] || continue
		if ! valid_ip "$d"; then
			rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
			echo "Servidor DNS invalido no .conf: $d" >&2
			return 2
		fi
	done < "$tmp_dns"

	while IFS= read -r aip; do
		[ -n "$aip" ] || continue
		if ! _wg_valid_cidr "$aip"; then
			rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null
			echo "Faixa AllowedIPs invalida no .conf: $aip" >&2
			return 2
		fi
	done < "$tmp_aips"

	# Cleanup old wgclient
	uci -q delete network.wgclient
	for s in $(uci -q show network | grep -E '=wireguard_wgclient$|=amneziawg_wgclient$' | cut -d. -f2 | cut -d= -f1); do
		uci -q delete "network.$s"
	done

	uci -q set network.wgclient=interface
	uci -q set network.wgclient.proto="$proto_client"
	uci -q set network.wgclient.private_key="$privkey"
	uci -q set network.wgclient.listen_port='51821'
	uci -q set network.wgclient.auto='1'
	uci -q set network.wgclient.mtu="$mtu"

	# Salva parâmetros Anti-DPI AmneziaWG se fornecidos
	if [ "$is_awg" -eq 1 ]; then
		[ -n "$awg_jc" ] && uci -q set network.wgclient.awg_jc="$awg_jc"
		[ -n "$awg_jmin" ] && uci -q set network.wgclient.awg_jmin="$awg_jmin"
		[ -n "$awg_jmax" ] && uci -q set network.wgclient.awg_jmax="$awg_jmax"
		[ -n "$awg_s1" ] && uci -q set network.wgclient.awg_s1="$awg_s1"
		[ -n "$awg_s2" ] && uci -q set network.wgclient.awg_s2="$awg_s2"
		[ -n "$awg_h1" ] && uci -q set network.wgclient.awg_h1="$awg_h1"
		[ -n "$awg_h2" ] && uci -q set network.wgclient.awg_h2="$awg_h2"
		[ -n "$awg_h3" ] && uci -q set network.wgclient.awg_h3="$awg_h3"
		[ -n "$awg_h4" ] && uci -q set network.wgclient.awg_h4="$awg_h4"
	fi

	while IFS= read -r a; do
		[ -n "$a" ] || continue
		uci -q add_list network.wgclient.addresses="$a"
	done < "$tmp_addrs"

	while IFS= read -r d; do
		[ -n "$d" ] || continue
		uci -q add_list network.wgclient.dns="$d"
	done < "$tmp_dns"

	if [ "$proto_client" = "amneziawg" ]; then
		sec="$(uci -q add network amneziawg_wgclient)"
	else
		sec="$(uci -q add network wireguard_wgclient)"
	fi
	uci -q set "network.$sec.public_key=$pubkey"
	[ -n "$preshared_key" ] && uci -q set "network.$sec.preshared_key=$preshared_key"
	uci -q set "network.$sec.endpoint_host=$ep_host"
	uci -q set "network.$sec.endpoint_port=$ep_port"
	uci -q set "network.$sec.persistent_keepalive=${keepalive:-25}"
	uci -q set "network.$sec.route_allowed_ips=1"

	allowed_count=0
	while IFS= read -r aip; do
		[ -n "$aip" ] || continue
		uci -q add_list "network.$sec.allowed_ips=$aip"
		allowed_count=$((allowed_count + 1))
	done < "$tmp_aips"
	if [ "$allowed_count" -eq 0 ]; then
		uci -q add_list "network.$sec.allowed_ips=0.0.0.0/0"
	fi

	cfg_dir="${UCI_CONFIG_DIR:-${root_pfx}/etc/config}"
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
	uci -q set equipe_dashboard.vpn=vpn
	if [ -n "$in_mode" ]; then
		uci -q set "equipe_dashboard.vpn.wgclient_access_mode=$in_mode"
		uci -q set "equipe_dashboard.vpn.wgclient_allowed_ranges=$clean_ranges"
	elif [ -z "$(uci -q get equipe_dashboard.vpn.wgclient_access_mode 2>/dev/null || true)" ]; then
		uci -q set equipe_dashboard.vpn.wgclient_access_mode='admin'
	fi
	if [ -n "$in_killswitch" ]; then
		case "$in_killswitch" in
			1|true|on) uci -q set equipe_dashboard.vpn.wgclient_killswitch='1' ;;
			*) uci -q set equipe_dashboard.vpn.wgclient_killswitch='0' ;;
		esac
	fi
	uci commit equipe_dashboard
	ark_clear_feature_user_disabled wireguard || true

	wireguard_client_firewall_setup "1"

	wg_dir="${root_pfx}/etc/wireguard"
	mkdir -p "$wg_dir" 2>/dev/null || true
	chmod 700 "$wg_dir" 2>/dev/null || true
	( umask 077 && cp -f "$tmp_conf" "$wg_dir/wgclient.conf" 2>/dev/null )
	chmod 600 "$wg_dir/wgclient.conf" 2>/dev/null || true
	rm -f "$tmp_conf" "$tmp_addrs" "$tmp_dns" "$tmp_aips" 2>/dev/null || true

	uci commit network
	uci commit firewall
	_wgclient_offload_guard_apply
	_wgclient_dns_apply
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true

	echo 'ok'

	if [ -z "$root_pfx" ]; then
		(
			_ark_has_mut_lock=0
			ARK_MUTATION_LOCK_HELD=0
			ARK_MUTATION_LOCK_PID=""
			export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
			if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "wireguard-client-import-apply" >/dev/null 2>&1; then
				_ark_has_mut_lock=1
				ARK_MUTATION_LOCK_HELD=1
				if command -v ark_current_pid >/dev/null 2>&1; then
					ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
				else
					ARK_MUTATION_LOCK_PID="$$"
				fi
				export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
				trap 'ark_release_mutation_lock' EXIT INT TERM HUP
			fi
			/etc/init.d/firewall reload >/dev/null 2>&1 || true
			/sbin/ifup wgclient >/dev/null 2>&1 || true
			/usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 || true
		) </dev/null >/dev/null 2>&1 &
	fi
	return 0
}

wireguard_client_import() {
	local own_mut_lock=0 rc=0 had_noglob=0
	if command -v ark_mutation_lock_is_held >/dev/null 2>&1 && command -v ark_acquire_mutation_lock >/dev/null 2>&1; then
		if ! ark_mutation_lock_is_held; then
			ark_acquire_mutation_lock "wireguard-client-import" || return 1
			own_mut_lock=1
			_ark_has_mut_lock=1
			export ARK_MUTATION_LOCK_HELD=1
			if command -v ark_current_pid >/dev/null 2>&1; then
				ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
			else
				ARK_MUTATION_LOCK_PID="$$"
			fi
			export ARK_MUTATION_LOCK_PID
		fi
	fi
	case "$-" in
		*f*) had_noglob=1 ;;
		*) set -f ;;
	esac
	_wireguard_client_import_impl "$@"
	rc=$?
	[ "$had_noglob" -eq 0 ] && set +f
	if [ "$own_mut_lock" -eq 1 ]; then
		ark_release_mutation_lock
	fi
	return "$rc"
}

wireguard_client_conf_get_json() {
	local conf_b64="" wg_conf="${ARK_ROOT:-}/etc/wireguard/wgclient.conf"
	if [ -f "$wg_conf" ] && [ ! -L "$wg_conf" ]; then
		conf_b64="$(b64_encode_file "$wg_conf")"
	fi
	printf '{"ok":true,"conf_b64":"%s"}\n' "$conf_b64"
}

wireguard_client_status_json() {
	local installed_wg configured active autostart client_ip ep_host ep_port pubkey endpoint hs rx tx
	local live_ep dump online now diff has_conf cur_proto is_awg has_awg wg_tool access_mode allowed_ranges admin_ports
	local awg_jc awg_jmin awg_jmax awg_s1 awg_s2 awg_h1 awg_h2 awg_h3 awg_h4
	local killswitch is_full_tunnel ipv6_leak_risk vpn_dns vpn_dns_applied dns_overridden_by_adblock sqm_conflict ap_mode
	installed_wg=false; ([ -x /usr/bin/wg ] || [ -x /usr/bin/awg ] || [ -f /lib/netifd/proto/wireguard.sh ] || [ -f /lib/netifd/proto/amneziawg.sh ]) && installed_wg=true
	cur_proto="$(uci -q get network.wgclient.proto 2>/dev/null || true)"
	configured=false; ([ "$cur_proto" = "wireguard" ] || [ "$cur_proto" = "amneziawg" ]) && configured=true
	active=false; [ -d /sys/class/net/wgclient ] && active=true
	autostart=false; [ "$(uci -q get network.wgclient.auto)" != "0" ] && autostart=true

	has_awg=false
	if [ -x "${ARK_ROOT:-}/usr/bin/awg" ] || { [ -z "${ARK_ROOT:-}" ] && command -v awg >/dev/null 2>&1; }; then
		has_awg=true
	fi
	is_awg=false
	if [ "$cur_proto" = "amneziawg" ] && [ "$has_awg" = "true" ]; then
		is_awg=true
	fi
	awg_jc="$(uci -q get network.wgclient.awg_jc 2>/dev/null || true)"
	awg_jmin="$(uci -q get network.wgclient.awg_jmin 2>/dev/null || true)"
	awg_jmax="$(uci -q get network.wgclient.awg_jmax 2>/dev/null || true)"
	awg_s1="$(uci -q get network.wgclient.awg_s1 2>/dev/null || true)"
	awg_s2="$(uci -q get network.wgclient.awg_s2 2>/dev/null || true)"
	awg_h1="$(uci -q get network.wgclient.awg_h1 2>/dev/null || true)"
	awg_h2="$(uci -q get network.wgclient.awg_h2 2>/dev/null || true)"
	awg_h3="$(uci -q get network.wgclient.awg_h3 2>/dev/null || true)"
	awg_h4="$(uci -q get network.wgclient.awg_h4 2>/dev/null || true)"

	client_ip="$(uci -q get network.wgclient.addresses 2>/dev/null || true)"
	ep_host="$(uci -q get network.@wireguard_wgclient[0].endpoint_host 2>/dev/null || uci -q get network.@amneziawg_wgclient[0].endpoint_host 2>/dev/null || true)"
	ep_port="$(uci -q get network.@wireguard_wgclient[0].endpoint_port 2>/dev/null || uci -q get network.@amneziawg_wgclient[0].endpoint_port 2>/dev/null || printf '51820')"
	pubkey="$(uci -q get network.@wireguard_wgclient[0].public_key 2>/dev/null || uci -q get network.@amneziawg_wgclient[0].public_key 2>/dev/null || true)"
	endpoint="${ep_host}:${ep_port}"
	[ -z "$ep_host" ] && endpoint=""

	hs=0; rx=0; tx=0; live_ep=""
	wg_tool="wg"
	[ "$is_awg" = "true" ] && [ -x /usr/bin/awg ] && wg_tool="awg"
	if $active && command -v "$wg_tool" >/dev/null 2>&1; then
		dump="$("$wg_tool" show wgclient dump 2>/dev/null | tail -n +2 | head -n 1 || true)"
		if [ -n "$dump" ]; then
			live_ep="$(echo "$dump" | awk '{print $3}')"
			hs="$(echo "$dump" | awk '{print $5}')"
			rx="$(echo "$dump" | awk '{print $6}')"
			tx="$(echo "$dump" | awk '{print $7}')"
		fi
	fi
	[ "$live_ep" = "(none)" ] && live_ep=""
	[ -n "$live_ep" ] && endpoint="$live_ep"
	[ -n "$hs" ] || hs=0
	[ -n "$rx" ] || rx=0
	[ -n "$tx" ] || tx=0

	online=false
	now="$(date +%s)"
	if [ "$hs" -gt 0 ]; then
		diff=$((now - hs))
		[ "$diff" -le 180 ] && online=true
	fi

	has_conf=false
	[ -f "${ARK_ROOT:-}/etc/wireguard/wgclient.conf" ] && has_conf=true
	access_mode="$(uci -q get equipe_dashboard.vpn.wgclient_access_mode 2>/dev/null || printf 'admin')"
	case "$access_mode" in isolated|admin|ranges|full_lan) ;; *) access_mode="admin" ;; esac
	allowed_ranges="$(uci -q get equipe_dashboard.vpn.wgclient_allowed_ranges 2>/dev/null || true)"
	admin_ports="$(wireguard_client_detect_admin_ports)"

	killswitch=false
	[ "$(uci -q get equipe_dashboard.vpn.wgclient_killswitch 2>/dev/null || echo 0)" = "1" ] && killswitch=true
	is_full_tunnel=false
	_wgclient_is_full_tunnel && is_full_tunnel=true
	ipv6_leak_risk=false
	if [ "$is_full_tunnel" = "true" ] && _wgclient_has_v4_default && ! _wgclient_has_v6_default && [ "$killswitch" = "false" ]; then
		if [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)" != "ipv4_only" ]; then
			ipv6_leak_risk=true
		fi
	fi
	vpn_dns="$(uci -q get network.wgclient.dns 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//' || true)"
	vpn_dns_applied=false
	[ "$(uci -q get equipe_dashboard.vpn.saved_dns_active 2>/dev/null || echo 0)" = "1" ] && vpn_dns_applied=true
	dns_overridden_by_adblock=false
	if [ -n "$vpn_dns" ] && [ "$vpn_dns_applied" = "false" ]; then
		if [ "$(uci -q get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)" = "1" ] || \
		   [ "$(uci -q get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)" = "1" ] || \
		   [ "$(uci -q get equipe_perf.settings.adblock_cloud 2>/dev/null || echo 0)" = "1" ]; then
			dns_overridden_by_adblock=true
		fi
	fi
	sqm_conflict=false
	if [ "$is_full_tunnel" = "true" ] && uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		sqm_conflict=true
	fi
	ap_mode=false
	command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap && ap_mode=true

	printf '{"installed":%s,"configured":%s,"active":%s,"autostart":%s,"online":%s,"endpoint":"%s","public_key":"%s","client_ip":"%s","latest_handshake":%d,"rx_bytes":%s,"tx_bytes":%s,"has_conf":%s,"access_mode":"%s","allowed_ranges":"%s","admin_ports":"%s","killswitch":%s,"is_full_tunnel":%s,"ipv6_leak_risk":%s,"vpn_dns":"%s","vpn_dns_applied":%s,"dns_overridden_by_adblock":%s,"sqm_conflict":%s,"ap_mode":%s,"has_awg":%s,"proto":"%s","is_amneziawg":%s,"awg_jc":"%s","awg_jmin":"%s","awg_jmax":"%s","awg_s1":"%s","awg_s2":"%s","awg_h1":"%s","awg_h2":"%s","awg_h3":"%s","awg_h4":"%s"}\n' \
		"$installed_wg" "$configured" "$active" "$autostart" "$online" "$(json_escape "$endpoint")" "$(json_escape "$pubkey")" "$(json_escape "$client_ip")" "$hs" "$rx" "$tx" "$has_conf" \
		"$(json_escape "$access_mode")" "$(json_escape "$allowed_ranges")" "$(json_escape "$admin_ports")" \
		"$killswitch" "$is_full_tunnel" "$ipv6_leak_risk" "$(json_escape "$vpn_dns")" "$vpn_dns_applied" "$dns_overridden_by_adblock" "$sqm_conflict" "$ap_mode" "$has_awg" \
		"$cur_proto" "$is_awg" "$(json_escape "$awg_jc")" "$(json_escape "$awg_jmin")" "$(json_escape "$awg_jmax")" "$(json_escape "$awg_s1")" "$(json_escape "$awg_s2")" "$(json_escape "$awg_h1")" "$(json_escape "$awg_h2")" "$(json_escape "$awg_h3")" "$(json_escape "$awg_h4")"
}

wireguard_client_toggle() {
	local des root_pfx="${ARK_ROOT:-}" cur_wg0_proto cur_wg0_dis
	des="$1"
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	if [ "$des" = "1" ] || [ "$des" = "on" ] || [ "$des" = "start" ]; then
		_wg_reject_ap_or_hub || return 2
		uci -q set network.wgclient.disabled='0'
		uci -q set network.wgclient.auto='1'
		uci commit network
		ark_clear_feature_user_disabled wireguard || true
		wireguard_client_firewall_setup "1"
		_wgclient_offload_guard_apply
		_wgclient_dns_apply
		echo 'ok'
		if [ -z "$root_pfx" ]; then
			(
				_ark_has_mut_lock=0
				ARK_MUTATION_LOCK_HELD=0
				ARK_MUTATION_LOCK_PID=""
				export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
				if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "wireguard-client-toggle-start" >/dev/null 2>&1; then
					_ark_has_mut_lock=1
					ARK_MUTATION_LOCK_HELD=1
					if command -v ark_current_pid >/dev/null 2>&1; then
						ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
					else
						ARK_MUTATION_LOCK_PID="$$"
					fi
					export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
					trap 'ark_release_mutation_lock' EXIT INT TERM HUP
				fi
				/etc/init.d/firewall reload >/dev/null 2>&1 || true
				/sbin/ifup wgclient >/dev/null 2>&1 || true
				/usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 || true
			) </dev/null >/dev/null 2>&1 &
		fi
	else
		cur_wg0_proto="$(uci -q get network.wg0.proto 2>/dev/null || true)"
		cur_wg0_dis="$(uci -q get network.wg0.disabled 2>/dev/null || echo 0)"
		uci -q set network.wgclient.disabled='1'
		uci -q set network.wgclient.auto='0'
		uci commit network
		if [ -z "$cur_wg0_proto" ] || [ "$cur_wg0_dis" = "1" ]; then
			uci -q set equipe_dashboard.wireguard=feature
			uci -q set equipe_dashboard.wireguard.enabled='0'
			uci commit equipe_dashboard 2>/dev/null || true
		fi
		_wgclient_offload_guard_restore
		_wgclient_dns_restore
		echo 'ok'
		if [ -z "$root_pfx" ]; then
			(
				_ark_has_mut_lock=0
				ARK_MUTATION_LOCK_HELD=0
				ARK_MUTATION_LOCK_PID=""
				export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
				if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "wireguard-client-toggle-stop" >/dev/null 2>&1; then
					_ark_has_mut_lock=1
					ARK_MUTATION_LOCK_HELD=1
					if command -v ark_current_pid >/dev/null 2>&1; then
						ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
					else
						ARK_MUTATION_LOCK_PID="$$"
					fi
					export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
					trap 'ark_release_mutation_lock' EXIT INT TERM HUP
				fi
				/sbin/ifdown wgclient >/dev/null 2>&1 || true
				ip route flush dev wgclient 2>/dev/null || true
				ip link delete dev wgclient 2>/dev/null || true
				wireguard_firewall_cleanup
			) </dev/null >/dev/null 2>&1 &
		else
			wireguard_firewall_cleanup
		fi
	fi
}

wireguard_client_delete() {
	local s z zname cur_wg0_proto cur_wg0_dis root_pfx="${ARK_ROOT:-}"
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	cur_wg0_proto="$(uci -q get network.wg0.proto 2>/dev/null || true)"
	cur_wg0_dis="$(uci -q get network.wg0.disabled 2>/dev/null || echo 0)"
	uci -q delete network.wgclient
	for s in $(uci -q show network | grep -E '=(wireguard|amneziawg)_wgclient$' | cut -d. -f2 | cut -d= -f1); do
		uci -q delete "network.$s"
	done
	for z in $(uci -q show firewall | grep '=zone$' | cut -d. -f2 | cut -d= -f1); do
		zname="$(uci -q get "firewall.$z.name" 2>/dev/null || true)"
		if [ "$zname" = "wan" ] || [ "$zname" = "wireguard" ]; then
			uci -q del_list "firewall.$z.network=wgclient" 2>/dev/null || true
		fi
	done
	rm -f "${root_pfx}/etc/wireguard/wgclient.conf" 2>/dev/null || true
	uci commit network
	uci commit firewall
	if [ -z "$cur_wg0_proto" ] || [ "$cur_wg0_dis" = "1" ]; then
		uci -q set equipe_dashboard.wireguard=feature
		uci -q set equipe_dashboard.wireguard.enabled='0'
		uci commit equipe_dashboard 2>/dev/null || true
	fi
	_wgclient_offload_guard_restore
	_wgclient_dns_restore
	echo 'ok'
	if [ -z "$root_pfx" ]; then
		(
			_ark_has_mut_lock=0
			ARK_MUTATION_LOCK_HELD=0
			ARK_MUTATION_LOCK_PID=""
			export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
			if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "wireguard-client-delete-apply" >/dev/null 2>&1; then
				_ark_has_mut_lock=1
				ARK_MUTATION_LOCK_HELD=1
				if command -v ark_current_pid >/dev/null 2>&1; then
					ARK_MUTATION_LOCK_PID="$(ark_current_pid)"
				else
					ARK_MUTATION_LOCK_PID="$$"
				fi
				export ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID
				trap 'ark_release_mutation_lock' EXIT INT TERM HUP
			fi
			/sbin/ifdown wgclient >/dev/null 2>&1 || true
			ip route flush dev wgclient 2>/dev/null || true
			ip link delete dev wgclient 2>/dev/null || true
			wireguard_firewall_cleanup
		) </dev/null >/dev/null 2>&1 &
	else
		wireguard_firewall_cleanup
	fi
}



handle_vpn() {
	local action="$1"
	[ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; exit 1; }
	case "$action" in
	zerotier-status)
		zerotier_status_json
		;;
	zerotier-enable)
		zerotier_enable
		;;
	zerotier-disable)
		zerotier_disable
		;;
	zerotier-prepare-firewall)
		zerotier_firewall_prepare
		echo ok
		;;
	zerotier-configure-access)
		zerotier_configure_access
		echo ok
		;;
	zerotier-join)
		zerotier_join_network "$2"
		;;
	zerotier-leave)
		zerotier_leave_network "$2"
		;;
	zerotier-autostart-toggle)
		zerotier_autostart_toggle "$2"
		;;
	wireguard-status)
		wireguard_status_json
		;;
	wireguard-server-setup)
		wireguard_server_setup "$2" "$3"
		;;
	wireguard-enable)
		wireguard_enable
		;;
	wireguard-disable)
		wireguard_disable
		;;
	wireguard-autostart-toggle)
		wireguard_autostart_toggle "$2"
		;;
	wireguard-peer-add)
		wireguard_peer_add "$2" "$3" "$4" "$5"
		;;
	wireguard-peer-delete)
		wireguard_peer_delete "$2"
		;;
	wireguard-peer-qr)
		wireguard_peer_qr "$2"
		;;
	wireguard-client-import)
		wireguard_client_import "$2" "$3" "$4" "$5"
		;;
	wireguard-client-access-set)
		wireguard_client_access_set "$2" "$3" "$4"
		;;
	wireguard-client-killswitch-set)
		wireguard_client_killswitch_set "$2"
		;;
	wireguard-client-conf-get)
		wireguard_client_conf_get_json
		;;
	wireguard-client-status)
		wireguard_client_status_json
		;;
	wireguard-client-toggle)
		wireguard_client_toggle "$2"
		;;
	wireguard-client-delete)
		wireguard_client_delete
		;;

	*)
		echo "Acao VPN desconhecida: $action" >&2
		exit 1
		;;
	esac
}

if [ "$(basename "$0")" = "vpn.sh" ]; then
	handle_vpn "$@"
fi
