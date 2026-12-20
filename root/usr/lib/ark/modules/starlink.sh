#!/bin/sh
# /usr/lib/ark/modules/starlink.sh - ARK Router Starlink Telemetry & Policy Routing Module
# Strict POSIX BusyBox ash compliant module for Starlink telemetry, dish communication and routing.

[ -z "${_ARK_STARLINK_SH_LOADED:-}" ] || return 0
_ARK_STARLINK_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/network.sh" ] && . "${ARK_LIB_DIR}/modules/network.sh"

starlink_cgnat_ipv4() {
	printf '%s' "$1" | awk -F. 'NF==4 && $1==100 && $2>=64 && $2<=127 {ok=1} END{exit !ok}'
}

starlink_active_wan_get() {
	local active cur_dev w dev
	active="$(uci -q get equipe_dashboard.starlink.active_wan || true)"
	if [ -z "$active" ]; then
		cur_dev="$(ip -4 route show exact 192.168.100.1/32 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' || true)"
		if [ -n "$cur_dev" ]; then
			for w in $(active_wan_networks); do
				dev="$(sqm_device_for_network "$w")"
				if [ "$dev" = "$cur_dev" ]; then
					active="$w"
					break
				fi
			done
		fi
	fi
	[ -n "$active" ] || active="wan"
	printf '%s' "$active"
}

starlink_active_wan_set() {
	local wan status_json device gateway
	wan="$1"
	printf '%s' "$wan" | grep -Eq '^wan([0-9]+)?$' || { echo 'WAN invalida' >&2; exit 2; }
	[ "$(uci -q get "network.$wan")" = interface ] || { echo 'WAN nao encontrada' >&2; exit 3; }
	uci -q set equipe_dashboard.starlink=starlink
	uci -q set "equipe_dashboard.starlink.active_wan=$wan"
	uci commit equipe_dashboard

	status_json="$(ubus call "network.interface.$wan" status 2>/dev/null)"
	device="$(printf '%s' "$status_json" | jsonfilter -e '@.l3_device' 2>/dev/null)"
	[ -n "$device" ] || device="$(uci -q get "network.$wan.device")"
	[ -n "$device" ] || device="$wan"
	gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"

	if [ -n "$device" ]; then
		if [ -n "$gateway" ] && [ "$gateway" != "0.0.0.0" ]; then
			ip -4 route replace 192.168.100.1/32 via "$gateway" dev "$device" metric 1 2>/dev/null || true
		else
			ip -4 route replace 192.168.100.1/32 dev "$device" metric 1 2>/dev/null || true
		fi
	fi
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
	echo ok
}

starlink_wan_port() {
	local num
	case "$1" in
		wan|wan1) echo 9201 ;;
		wan2) echo 9202 ;;
		wan3) echo 9203 ;;
		wan4) echo 9204 ;;
		wan[0-9]*)
			num="${1#wan}"
			echo "$((9200 + num))"
			;;
		*) echo 9201 ;;
	esac
}

starlink_wan_table() {
	local num
	case "$1" in
		wan|wan1) echo 5101 ;;
		wan2) echo 5102 ;;
		wan3) echo 5103 ;;
		wan4) echo 5104 ;;
		wan[0-9]*)
			num="${1#wan}"
			echo "$((5100 + num))"
			;;
		*) echo 5101 ;;
	esac
}

starlink_setup_policy_routing() {
	local nft_file tmp_nft prerouting_rules mangle_pre_rules output_nat_rules mangle_out_rules network_section status_json device gateway port table
	local mark mark_idx rule_prio apply_sh fw3_tmp
	# P2-NET-05 / L5B-P0-309: Never enable route_localnet on WANs or bridges (CVE-2020-8558); scope strictly to loopback.
	sysctl -w net.ipv4.conf.all.route_localnet=0 >/dev/null 2>&1 || true
	sysctl -w net.ipv4.conf.default.route_localnet=0 >/dev/null 2>&1 || true
	sysctl -w net.ipv4.conf.lo.route_localnet=1 >/dev/null 2>&1 || true

	mkdir -p /etc/ark
	apply_sh="/etc/ark/apply_starlink.sh"

	if is_fw4; then
		nft_file="/etc/ark/ark_starlink.nft"
		tmp_nft="$(umask 077; mktemp /tmp/ark_starlink.nft.XXXXXX 2>/dev/null || printf '/tmp/ark_starlink.nft.%s' "$$")"

		( umask 077; printf 'table inet ark_starlink\ndelete table inet ark_starlink\ntable inet ark_starlink {\n' > "$tmp_nft" )
		printf '\tchain prerouting {\n\t\ttype nat hook prerouting priority dstnat; policy accept;\n' >> "$tmp_nft"
		prerouting_rules=""
		mangle_pre_rules=""
		output_nat_rules=""
		mangle_out_rules=""

		for network_section in $(active_wan_networks); do
			status_json="$(ubus call "network.interface.$network_section" status 2>/dev/null)"
			[ -n "$status_json" ] || continue
			device="$(printf '%s' "$status_json" | jsonfilter -e '@.l3_device' 2>/dev/null)"
			[ -n "$device" ] || device="$(printf '%s' "$status_json" | jsonfilter -e '@.device' 2>/dev/null)"
			[ -n "$device" ] || device="$(uci -q get "network.$network_section.device")"
			[ -n "$device" ] || continue
			gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"

			port="$(starlink_wan_port "$network_section")"
			table="$(starlink_wan_table "$network_section")"
			mark_idx="$((table - 5100))"
			[ "$mark_idx" -ge 1 ] && [ "$mark_idx" -le 250 ] || mark_idx=1
			# Mask 0x00ff00ff (0x00400001..0x004000fa): zero overlap with mwan3 0x3F00 mask.
			mark="$(printf '0x0040%04x' "$mark_idx")"
			rule_prio="$((table - 4200))"

			if [ -n "$gateway" ] && [ "$gateway" != "0.0.0.0" ]; then
				ip -4 route replace 192.168.100.1/32 via "$gateway" dev "$device" table "$table" 2>/dev/null || true
			else
				ip -4 route replace 192.168.100.1/32 dev "$device" table "$table" 2>/dev/null || true
			fi

			if ! ip rule show 2>/dev/null | grep -Eq "lookup[[:space:]]+${table}([[:space:]]|$)"; then
				ip rule add fwmark "${mark}/0x00ff00ff" lookup "$table" priority "$rule_prio" 2>/dev/null || true
			fi

			prerouting_rules="${prerouting_rules}\t\tiifname { \"lo\", \"br-lan\" } fib daddr type local tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
			prerouting_rules="${prerouting_rules}\t\tiifname \"wg*\" fib daddr type local tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
			prerouting_rules="${prerouting_rules}\t\tiifname \"zt*\" fib daddr type local tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
			mangle_pre_rules="${mangle_pre_rules}\t\tiifname { \"lo\", \"br-lan\" } fib daddr type local tcp dport $port counter meta mark set meta mark & 0xff00ff00 | $mark\n"
			mangle_pre_rules="${mangle_pre_rules}\t\tiifname \"wg*\" fib daddr type local tcp dport $port counter meta mark set meta mark & 0xff00ff00 | $mark\n"
			mangle_pre_rules="${mangle_pre_rules}\t\tiifname \"zt*\" fib daddr type local tcp dport $port counter meta mark set meta mark & 0xff00ff00 | $mark\n"
			output_nat_rules="${output_nat_rules}\t\tip daddr 127.0.0.1 tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
			mangle_out_rules="${mangle_out_rules}\t\tip daddr 127.0.0.1 tcp dport $port counter meta mark set meta mark & 0xff00ff00 | $mark\n"
		done

		printf '%b\t}\n' "$prerouting_rules" >> "$tmp_nft"
		printf '\tchain prerouting_mangle {\n\t\ttype filter hook prerouting priority mangle; policy accept;\n%b\t}\n' "$mangle_pre_rules" >> "$tmp_nft"
		printf '\tchain output_nat {\n\t\ttype nat hook output priority dstnat; policy accept;\n%b\t}\n' "$output_nat_rules" >> "$tmp_nft"
		printf '\tchain output_mangle {\n\t\ttype filter hook output priority mangle; policy accept;\n%b\t}\n' "$mangle_out_rules" >> "$tmp_nft"
		printf '\tchain postrouting {\n\t\ttype nat hook postrouting priority srcnat; policy accept;\n\t\tip daddr 192.168.100.1 counter masquerade\n\t}\n}\n' >> "$tmp_nft"

		if nft -f "$tmp_nft" 2>/dev/null; then
			chmod 600 "$tmp_nft" 2>/dev/null || true
			mv -f "$tmp_nft" "$nft_file"
			cat <<'EOF_SL' > "$apply_sh"
#!/bin/sh
sysctl -w net.ipv4.conf.all.route_localnet=0 >/dev/null 2>&1 || true
sysctl -w net.ipv4.conf.default.route_localnet=0 >/dev/null 2>&1 || true
sysctl -w net.ipv4.conf.lo.route_localnet=1 >/dev/null 2>&1 || true
[ -f /etc/ark/ark_starlink.nft ] && [ ! -L /etc/ark/ark_starlink.nft ] && command -v nft >/dev/null 2>&1 && nft -f /etc/ark/ark_starlink.nft 2>/dev/null || true
for _w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
	_st="$(ubus call "network.interface.$_w" status 2>/dev/null || true)"
	[ -n "$_st" ] || continue
	_dev="$(printf '%s' "$_st" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
	[ -n "$_dev" ] || _dev="$(printf '%s' "$_st" | jsonfilter -e '@.device' 2>/dev/null || true)"
	[ -n "$_dev" ] || _dev="$(uci -q get "network.$_w.device" 2>/dev/null || true)"
	[ -n "$_dev" ] || continue
	_gw="$(printf '%s' "$_st" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1 || true)"
	case "$_w" in wan|wan1) _idx=1 ;; wan[0-9]*) _idx="${_w#wan}" ;; *) _idx=1 ;; esac
	[ "$_idx" -ge 1 ] && [ "$_idx" -le 250 ] 2>/dev/null || _idx=1
	_tbl=$((5100 + _idx))
	_prio=$((900 + _idx))
	_mk="$(printf '0x0040%04x' "$_idx")"
	if [ -n "$_gw" ] && [ "$_gw" != "0.0.0.0" ]; then
		ip -4 route replace 192.168.100.1/32 via "$_gw" dev "$_dev" table "$_tbl" 2>/dev/null || true
	else
		ip -4 route replace 192.168.100.1/32 dev "$_dev" table "$_tbl" 2>/dev/null || true
	fi
	if ! ip rule show 2>/dev/null | grep -Eq "lookup[[:space:]]+${_tbl}([[:space:]]|$)"; then
		ip rule add fwmark "${_mk}/0x00ff00ff" lookup "$_tbl" priority "$_prio" 2>/dev/null || true
	fi
done
EOF_SL
			chmod 755 "$apply_sh" 2>/dev/null || true
			uci -q set firewall.ark_starlink=include
			uci -q set firewall.ark_starlink.type='script'
			uci -q set firewall.ark_starlink.path="$apply_sh"
			uci -q set firewall.ark_starlink.fw4_compatible='1'
			uci -q delete firewall.ark_starlink.reload 2>/dev/null || true
			uci -q commit firewall 2>/dev/null || true
		else
			rm -f "$tmp_nft" 2>/dev/null || true
		fi
	elif is_fw3; then
		fw3_tmp="$(umask 077; mktemp /tmp/ark_starlink_fw3.XXXXXX 2>/dev/null || printf '/tmp/ark_starlink_fw3.%s' "$$")"
		( umask 077; cat <<'EOF_SL3' > "$fw3_tmp"
#!/bin/sh
[ -x /sbin/fw4 ] && exit 0
command -v iptables >/dev/null 2>&1 || exit 0
sysctl -w net.ipv4.conf.all.route_localnet=0 >/dev/null 2>&1 || true
sysctl -w net.ipv4.conf.default.route_localnet=0 >/dev/null 2>&1 || true
sysctl -w net.ipv4.conf.lo.route_localnet=1 >/dev/null 2>&1 || true
for _w in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
	_st="$(ubus call "network.interface.$_w" status 2>/dev/null || true)"
	[ -n "$_st" ] || continue
	_dev="$(printf '%s' "$_st" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
	[ -n "$_dev" ] || _dev="$(printf '%s' "$_st" | jsonfilter -e '@.device' 2>/dev/null || true)"
	[ -n "$_dev" ] || _dev="$(uci -q get "network.$_w.device" 2>/dev/null || true)"
	[ -n "$_dev" ] || continue
	_gw="$(printf '%s' "$_st" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1 || true)"
	case "$_w" in wan|wan1) _idx=1 ;; wan[0-9]*) _idx="${_w#wan}" ;; *) _idx=1 ;; esac
	[ "$_idx" -ge 1 ] && [ "$_idx" -le 250 ] 2>/dev/null || _idx=1
	_tbl=$((5100 + _idx))
	_prio=$((900 + _idx))
	_mk="$(printf '0x0040%04x' "$_idx")"
	if [ -n "$_gw" ] && [ "$_gw" != "0.0.0.0" ]; then
		ip -4 route replace 192.168.100.1/32 via "$_gw" dev "$_dev" table "$_tbl" 2>/dev/null || true
	else
		ip -4 route replace 192.168.100.1/32 dev "$_dev" table "$_tbl" 2>/dev/null || true
	fi
	if ! ip rule show 2>/dev/null | grep -Eq "lookup[[:space:]]+${_tbl}([[:space:]]|$)"; then
		ip rule add fwmark "${_mk}/0x00ff00ff" lookup "$_tbl" priority "$_prio" 2>/dev/null || true
	fi
done
iptables -t nat -N ARK_STARLINK_PRE 2>/dev/null || iptables -t nat -F ARK_STARLINK_PRE 2>/dev/null || true
iptables -t nat -C PREROUTING -j ARK_STARLINK_PRE 2>/dev/null || iptables -t nat -I PREROUTING 1 -j ARK_STARLINK_PRE 2>/dev/null || true
iptables -t nat -N ARK_STARLINK_OUT 2>/dev/null || iptables -t nat -F ARK_STARLINK_OUT 2>/dev/null || true
iptables -t nat -C OUTPUT -j ARK_STARLINK_OUT 2>/dev/null || iptables -t nat -I OUTPUT 1 -j ARK_STARLINK_OUT 2>/dev/null || true
iptables -t mangle -N ARK_STARLINK_MPRE 2>/dev/null || iptables -t mangle -F ARK_STARLINK_MPRE 2>/dev/null || true
iptables -t mangle -C PREROUTING -j ARK_STARLINK_MPRE 2>/dev/null || iptables -t mangle -I PREROUTING 1 -j ARK_STARLINK_MPRE 2>/dev/null || true
iptables -t mangle -N ARK_STARLINK_MOUT 2>/dev/null || iptables -t mangle -F ARK_STARLINK_MOUT 2>/dev/null || true
iptables -t mangle -C OUTPUT -j ARK_STARLINK_MOUT 2>/dev/null || iptables -t mangle -I OUTPUT 1 -j ARK_STARLINK_MOUT 2>/dev/null || true
iptables -t nat -C POSTROUTING -d 192.168.100.1/32 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -d 192.168.100.1/32 -j MASQUERADE 2>/dev/null || true
EOF_SL3
		)
		for network_section in $(active_wan_networks); do
			status_json="$(ubus call "network.interface.$network_section" status 2>/dev/null)"
			[ -n "$status_json" ] || continue
			device="$(printf '%s' "$status_json" | jsonfilter -e '@.l3_device' 2>/dev/null)"
			[ -n "$device" ] || device="$(printf '%s' "$status_json" | jsonfilter -e '@.device' 2>/dev/null)"
			[ -n "$device" ] || device="$(uci -q get "network.$network_section.device")"
			[ -n "$device" ] || continue
			gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
			port="$(starlink_wan_port "$network_section")"
			table="$(starlink_wan_table "$network_section")"
			mark_idx="$((table - 5100))"
			[ "$mark_idx" -ge 1 ] && [ "$mark_idx" -le 250 ] || mark_idx=1
			mark="$(printf '0x0040%04x' "$mark_idx")"
			rule_prio="$((table - 4200))"
			if [ -n "$gateway" ] && [ "$gateway" != "0.0.0.0" ]; then
				ip -4 route replace 192.168.100.1/32 via "$gateway" dev "$device" table "$table" 2>/dev/null || true
			else
				ip -4 route replace 192.168.100.1/32 dev "$device" table "$table" 2>/dev/null || true
			fi
			if ! ip rule show 2>/dev/null | grep -Eq "lookup[[:space:]]+${table}([[:space:]]|$)"; then
				ip rule add fwmark "${mark}/0x00ff00ff" lookup "$table" priority "$rule_prio" 2>/dev/null || true
			fi
			for _in_if in lo br-lan wg+ zt+; do
				printf 'iptables -t nat -A ARK_STARLINK_PRE -i %s -m addrtype --dst-type LOCAL -p tcp --dport %s -j DNAT --to-destination 192.168.100.1:9200\n' "$_in_if" "$port" >> "$fw3_tmp"
				printf 'iptables -t mangle -A ARK_STARLINK_MPRE -i %s -m addrtype --dst-type LOCAL -p tcp --dport %s -j MARK --set-xmark %s/0x00ff00ff\n' "$_in_if" "$port" "$mark" >> "$fw3_tmp"
			done
			printf 'iptables -t nat -A ARK_STARLINK_OUT -d 127.0.0.1/32 -p tcp --dport %s -j DNAT --to-destination 192.168.100.1:9200\n' "$port" >> "$fw3_tmp"
			printf 'iptables -t mangle -A ARK_STARLINK_MOUT -d 127.0.0.1/32 -p tcp --dport %s -j MARK --set-xmark %s/0x00ff00ff\n' "$port" "$mark" >> "$fw3_tmp"
		done
		chmod 755 "$fw3_tmp" 2>/dev/null || true
		mv -f "$fw3_tmp" "$apply_sh"
		/bin/sh "$apply_sh" >/dev/null 2>&1 || true
		uci -q set firewall.ark_starlink=include
		uci -q set firewall.ark_starlink.type='script'
		uci -q set firewall.ark_starlink.path="$apply_sh"
		uci -q set firewall.ark_starlink.fw4_compatible='0'
		uci -q set firewall.ark_starlink.reload='1'
		uci -q commit firewall 2>/dev/null || true
	fi
}

starlink_public_list_json() {
	local active_wan first network_section status_json up ipaddr gateway dns device port likely cgnat_ip label
	# SL-02: Endpoint publico GET e estritamente readonly (nunca muta firewall/UCI sem lock)
	active_wan="$(starlink_active_wan_get)"
	printf '{"ok":true,"enabled":true,"active_wan":"%s","wans":[' "$(json_escape "$active_wan")"
	first=1
	for network_section in $(active_wan_networks); do
		status_json="$(ubus call "network.interface.$network_section" status 2>/dev/null)"
		[ -n "$status_json" ] || continue
		up="$(printf '%s' "$status_json" | jsonfilter -e '@.up' 2>/dev/null)"
		ipaddr="$(printf '%s' "$status_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)"
		gateway="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
		dns="$(printf '%s' "$status_json" | jsonfilter -e '@["dns-server"][@]' 2>/dev/null | tr '\n' ' ')"
		device="$(sqm_device_for_network "$network_section")"
		port="$(starlink_wan_port "$network_section")"
		likely=false
		cgnat_ip=false
		starlink_cgnat_ipv4 "$ipaddr" && cgnat_ip=true
		[ "$cgnat_ip" = true ] && [ "$gateway" = 100.64.0.1 ] && likely=true
		printf '%s' "$dns" | grep -Eq '(^|[[:space:]])198\.54\.100\.' && likely=true
		if [ "$likely" = false ] && [ "$up" = true ]; then
			case "$gateway" in
				192.168.1.1) likely=true ;;
			esac
		fi
		[ "$first" = 1 ] || printf ','; first=0
		if [ "$network_section" = wan ]; then label=WAN1; else label="WAN${network_section#wan}"; fi
		printf '{"name":"%s","label":"%s","device":"%s","port":%d,"up":%s,"ip":"%s","gateway":"%s","likely_starlink":%s,"is_active_route":%s}' \
			"$(json_escape "$network_section")" "$(json_escape "$label")" "$(json_escape "$device")" "$port" "$(bool "$up")" "$(json_escape "$ipaddr")" "$(json_escape "$gateway")" "$likely" "$([ "$network_section" = "$active_wan" ] && printf true || printf false)"
	done
	printf ']}\n'
}

handle_starlink() {
	case "$1" in
	starlink-telemetry)
		[ -x /usr/libexec/ark-starlink-telemetry ] || { echo 'Módulo Starlink do ARK não instalado.' >&2; exit 1; }
		exec /usr/libexec/ark-starlink-telemetry query "${2:-wan}"
		;;
	starlink-public-list)
		starlink_public_list_json
		;;
	starlink-setup-ports)
		starlink_setup_policy_routing
		echo ok
		;;
	starlink-active-wan-get)
		starlink_active_wan_get
		;;
	starlink-active-wan-set)
		starlink_active_wan_set "$2"
		;;
	starlink-public-toggle)
		case "$2" in 0|1) ;; *) echo 'Estado da visualização Starlink inválido' >&2; exit 2 ;; esac
		uci -q set equipe_dashboard.starlink=starlink
		uci -q set "equipe_dashboard.starlink.public_view=$2"
		uci commit equipe_dashboard
		if [ "$2" = "1" ] && [ -z "${ARK_ROOT:-}" ]; then
			starlink_setup_policy_routing >/dev/null 2>&1 || true
		fi
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
		echo ok
		;;
	starlink-telemetry-status)
		if [ -x /usr/sbin/starlink-telemetry-daemon ]; then
			exec /usr/sbin/starlink-telemetry-daemon status
		else
			echo '{"enabled":false,"running":false,"error":"daemon_not_found"}'
		fi
		;;
	starlink-telemetry-toggle)
		val="${2:-}"
		case "$val" in 0|1) ;; *) echo 'Estado invalido (0 ou 1)' >&2; exit 2 ;; esac
		( umask 077; touch "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true )
		uci -q set starlink_telemetry.global=starlink_telemetry
		uci -q set starlink_telemetry.global.enabled="$val"
		uci commit starlink_telemetry
		chmod 600 "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
		if [ -z "${ARK_ROOT:-}" ]; then
			if [ "$val" = "1" ]; then
				/etc/init.d/starlink-telemetry enable 2>/dev/null || true
				/etc/init.d/starlink-telemetry restart 2>/dev/null || true
			else
				/etc/init.d/starlink-telemetry stop 2>/dev/null || true
				/etc/init.d/starlink-telemetry disable 2>/dev/null || true
				if [ -f /var/run/starlink-telemetry.pid ]; then
					pid="$(cat /var/run/starlink-telemetry.pid 2>/dev/null || true)"
					case "$pid" in ''|0|*[!0-9]*) ;; *)
						if [ -r "/proc/$pid/cmdline" ] && tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -qi 'starlink-telemetry'; then
							kill "$pid" 2>/dev/null || true
						fi
						;;
					esac
				fi
			fi
		fi
		echo ok
		;;
	starlink-always-show-toggle)
		val="${2:-}"
		case "$val" in 0|1) ;; *) echo 'Estado invalido (0 ou 1)' >&2; exit 2 ;; esac
		( umask 077; touch "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true )
		uci -q set starlink_telemetry.global=starlink_telemetry
		uci -q set "starlink_telemetry.global.always_show=$val"
		uci commit starlink_telemetry
		chmod 600 "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
		echo ok
		;;
	starlink-telemetry-config-get)
		always_show="$(uci -q get starlink_telemetry.global.always_show || printf 0)"
		enabled="$(uci -q get starlink_telemetry.global.enabled || printf 0)"
		sample_mode="$(uci -q get starlink_telemetry.global.sample_mode || printf 'auto')"
		max_history_hours="$(uci -q get starlink_telemetry.global.max_history_hours || printf 25)"
		case "$max_history_hours" in ''|*[!0-9]*) max_history_hours=25 ;; esac
		purge_boot_email="$(uci -q get starlink_telemetry.global.purge_boot_email || printf 1)"
		email_enabled="$(uci -q get starlink_telemetry.email.enabled || printf 0)"
		provider="$(uci -q get starlink_telemetry.email.provider || printf 'resend')"
		resend_api_key_set=false; [ -n "$(uci -q get starlink_telemetry.email.resend_api_key || true)" ] && resend_api_key_set=true
		email_from="$(uci -q get starlink_telemetry.email.email_from || printf 'onboarding@resend.dev')"
		email_to="$(uci -q get starlink_telemetry.email.email_to || true)"
		attach_csv="$(uci -q get starlink_telemetry.email.attach_csv || printf 1)"
		smtp_server="$(uci -q get starlink_telemetry.email.smtp_server || printf 'smtp.gmail.com')"
		smtp_port="$(uci -q get starlink_telemetry.email.smtp_port || printf '587')"
		smtp_tls="$(uci -q get starlink_telemetry.email.smtp_tls || printf '1')"
		smtp_user="$(uci -q get starlink_telemetry.email.smtp_user || true)"
		smtp_pass_set=false; [ -n "$(uci -q get starlink_telemetry.email.smtp_pass || true)" ] && smtp_pass_set=true
		email_interval="$(uci -q get starlink_telemetry.email.email_interval || printf 24)"
		case "$email_interval" in ''|*[!0-9]*) email_interval=24 ;; esac
		printf '{"always_show":%s,"enabled":%s,"sample_mode":"%s","max_history_hours":%s,"purge_boot_email":%s,"email_enabled":%s,"provider":"%s","resend_api_key_configured":%s,"email_from":"%s","email_to":"%s","attach_csv":%s,"smtp_server":"%s","smtp_port":"%s","smtp_tls":%s,"smtp_user":"%s","smtp_pass_configured":%s,"email_interval":%s}\n' \
			"$([ "$always_show" = "1" ] && echo true || echo false)" \
			"$([ "$enabled" = "1" ] && echo true || echo false)" \
			"$(json_escape "$sample_mode")" \
			"$max_history_hours" \
			"$([ "$purge_boot_email" = "1" ] && echo true || echo false)" \
			"$([ "$email_enabled" = "1" ] && echo true || echo false)" \
			"$(json_escape "$provider")" \
			"$resend_api_key_set" \
			"$(json_escape "$email_from")" \
			"$(json_escape "$email_to")" \
			"$([ "$attach_csv" = "1" ] && echo true || echo false)" \
			"$(json_escape "$smtp_server")" \
			"$(json_escape "$smtp_port")" \
			"$([ "$smtp_tls" = "1" ] && echo true || echo false)" \
			"$(json_escape "$smtp_user")" \
			"$smtp_pass_set" \
			"$email_interval"
		;;
	starlink-telemetry-config-set)
		shift
		( umask 077; touch "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true )
		chmod 600 "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true
		uci -q set starlink_telemetry.global=starlink_telemetry
		uci -q set starlink_telemetry.email=email
		old_enabled="$(uci -q get starlink_telemetry.global.enabled || printf 0)"
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			valid_plain "$value" 256 || { echo "Valor invalido (caracteres de controle bloqueados) para $key" >&2; exit 2; }
			case "$key" in
				always_show)
					case "$value" in 0|1) uci -q set "starlink_telemetry.global.always_show=$value" ;; *) echo "Valor invalido para always_show" >&2; exit 2 ;; esac ;;
				enabled)
					case "$value" in 0|1) uci -q set "starlink_telemetry.global.enabled=$value" ;; *) echo "Valor invalido para enabled" >&2; exit 2 ;; esac ;;
				sample_mode)
					printf '%s' "$value" | grep -Eq '^[a-zA-Z0-9_-]{1,24}$' || { echo "Modo de telemetria invalido" >&2; exit 2; }
					uci -q set "starlink_telemetry.global.sample_mode=$value" ;;
				max_history_hours)
					valid_uint_range "$value" 1 720 || { echo "Retencao invalida (1-720 horas)" >&2; exit 2; }
					uci -q set "starlink_telemetry.global.max_history_hours=$value" ;;
				purge_boot_email)
					case "$value" in 0|1) uci -q set "starlink_telemetry.global.purge_boot_email=$value" ;; *) echo "Valor invalido para purge_boot_email" >&2; exit 2 ;; esac ;;
				email_enabled)
					case "$value" in 0|1) uci -q set "starlink_telemetry.email.enabled=$value" ;; *) echo "Valor invalido para email_enabled" >&2; exit 2 ;; esac ;;
				provider)
					case "$value" in smtp|resend) uci -q set "starlink_telemetry.email.provider=$value" ;; *) echo "Provedor de email invalido" >&2; exit 2 ;; esac ;;
				resend_api_key)
					case "$value" in *[[:space:]]*) echo "resend_api_key invalida" >&2; exit 2 ;; esac
					if [ "$value" = "__CLEAR__" ]; then
						uci -q delete starlink_telemetry.email.resend_api_key 2>/dev/null || true
					elif [ -n "$value" ]; then
						uci -q set "starlink_telemetry.email.resend_api_key=$value"
					fi ;;
				email_to)
					if [ -n "$value" ]; then
						case "$value" in -*|*[[:space:]]*) echo "email_to invalido" >&2; exit 2 ;; esac
						printf '%s' "$value" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' || { echo "Formato de email_to invalido" >&2; exit 2; }
					fi
					uci -q set "starlink_telemetry.email.email_to=$value" ;;
				email_from)
					if [ -n "$value" ]; then
						case "$value" in -*|*,*|*\;*) echo "email_from invalido" >&2; exit 2 ;; esac
						if ! printf '%s' "$value" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$' && \
						   ! printf '%s' "$value" | grep -Eq '^[A-Za-z0-9 ._()"\\+-]{1,80}[[:space:]]*<[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}>$'; then
							echo "Formato de email_from invalido" >&2
							exit 2
						fi
					fi
					uci -q set "starlink_telemetry.email.email_from=$value" ;;
				attach_csv)
					case "$value" in 0|1) uci -q set "starlink_telemetry.email.attach_csv=$value" ;; *) echo "Valor invalido para attach_csv" >&2; exit 2 ;; esac ;;
				smtp_server)
					if [ -n "$value" ]; then
						printf '%s' "$value" | grep -Eq '^[A-Za-z0-9.-]{1,253}$' || { echo "Servidor SMTP invalido" >&2; exit 2; }
					fi
					uci -q set "starlink_telemetry.email.smtp_server=$value" ;;
				smtp_port)
					if [ -n "$value" ]; then
						valid_uint_range "$value" 1 65535 || { echo "Porta SMTP invalida" >&2; exit 2; }
					fi
					uci -q set "starlink_telemetry.email.smtp_port=$value" ;;
				smtp_tls)
					case "$value" in 0|1) uci -q set "starlink_telemetry.email.smtp_tls=$value" ;; *) echo "Valor invalido para smtp_tls" >&2; exit 2 ;; esac ;;
				smtp_user)
					case "$value" in *[[:space:]]*) echo "smtp_user nao pode conter espacos" >&2; exit 2 ;; esac
					uci -q set "starlink_telemetry.email.smtp_user=$value" ;;
				smtp_pass)
					if [ "$value" = "__CLEAR__" ]; then
						uci -q delete starlink_telemetry.email.smtp_pass 2>/dev/null || true
					elif [ -n "$value" ]; then
						uci -q set "starlink_telemetry.email.smtp_pass=$value"
					fi ;;
				email_interval)
					valid_uint_range "$value" 0 10080 || { echo "Intervalo de email invalido (0-10080)" >&2; exit 2; }
					uci -q set "starlink_telemetry.email.email_interval=$value" ;;
				*)
					echo "Parametro desconhecido: $key" >&2
					exit 2 ;;
			esac
		done
		uci commit starlink_telemetry
		chmod 600 "${ARK_ROOT:-}/etc/config/starlink_telemetry" 2>/dev/null || true
		# Sincroniza agendamento cron do mailer (remove quando email_interval=0 ou email desativado; garante quando ativo >0)
		_sl_cur_int="$(uci -q get starlink_telemetry.email.email_interval 2>/dev/null || printf '24')"
		_sl_cur_em="$(uci -q get starlink_telemetry.email.enabled 2>/dev/null || printf '0')"
		_sl_cron="${ARK_ROOT:-}/etc/crontabs/root"
		if [ "$_sl_cur_int" = "0" ] || [ "$_sl_cur_em" != "1" ]; then
			if [ -f "$_sl_cron" ] && grep -q 'starlink-telemetry-mailer' "$_sl_cron" 2>/dev/null; then
				_sl_cron_tmp="${ARK_ROOT:-}/etc/crontabs/.root.starlink.$$"
				grep -v 'starlink-telemetry-mailer' "$_sl_cron" > "$_sl_cron_tmp" 2>/dev/null || true
				mv -f "$_sl_cron_tmp" "$_sl_cron" 2>/dev/null || rm -f "$_sl_cron_tmp"
				[ -n "${ARK_ROOT:-}" ] || { [ -x /etc/init.d/cron ] && /etc/init.d/cron reload >/dev/null 2>&1 || true; }
			fi
		elif [ "$_sl_cur_int" -gt 0 ] 2>/dev/null && [ -z "${ARK_ROOT:-}" ]; then
			mkdir -p "${ARK_ROOT:-}/etc/crontabs" 2>/dev/null || true
			if ! grep -q 'starlink-telemetry-mailer' "$_sl_cron" 2>/dev/null; then
				printf '0 * * * * /usr/sbin/starlink-telemetry-mailer check-and-send\n' >> "$_sl_cron" 2>/dev/null || true
				[ -x /etc/init.d/cron ] && /etc/init.d/cron reload >/dev/null 2>&1 || true
			fi
		fi
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
		new_enabled="$(uci -q get starlink_telemetry.global.enabled || printf 0)"
		if [ -z "${ARK_ROOT:-}" ]; then
			if [ "$new_enabled" = "1" ]; then
				/etc/init.d/starlink-telemetry enable 2>/dev/null || true
				/etc/init.d/starlink-telemetry restart 2>/dev/null || true
			elif [ "$old_enabled" = "1" ] && [ "$new_enabled" = "0" ]; then
				/etc/init.d/starlink-telemetry stop 2>/dev/null || true
				/etc/init.d/starlink-telemetry disable 2>/dev/null || true
			fi
		fi
		echo ok
		;;
	starlink-telemetry-send-test)
		_sl_test_status="${ARK_ROOT:-}/tmp/starlink-telemetry-test.status"
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		if [ -x /usr/sbin/starlink-telemetry-mailer ]; then
			_sl_run_id="$(date +%s 2>/dev/null || echo 0)_$$"
			if [ "${2:-}" = "--sync" ] || [ "${2:-}" = "sync" ]; then
				if out="$(/usr/sbin/starlink-telemetry-mailer send-test 2>&1)"; then
					id="$(printf '%s' "$out" | grep -o 'ID: [^ ]*' | head -n 1 || printf 'ok')"
					printf '{"success":true,"run_id":"%s","message":"Relatório executivo enviado com sucesso! %s","output":"%s"}\n' \
						"$(json_escape "$_sl_run_id")" "$(json_escape "$id")" "$(json_escape "$out")"
				else
					printf '{"success":false,"run_id":"%s","message":"Falha no envio do relatório por e-mail","output":"%s"}\n' \
						"$(json_escape "$_sl_run_id")" "$(json_escape "$out")"
					exit 1
				fi
				return 0
			fi

			_sl_tmp_st="$(umask 077; mktemp "${_sl_test_status}.tmp.XXXXXX" 2>/dev/null || printf '%s.tmp.%s' "$_sl_test_status" "$$")"
			( umask 077; printf '{"status":"running","run_id":"%s","stage":"iniciando","message":"Disparo de e-mail de teste iniciado..."}\n' "$(json_escape "$_sl_run_id")" > "$_sl_tmp_st" )
			chmod 600 "$_sl_tmp_st" 2>/dev/null || true
			mv -f "$_sl_tmp_st" "$_sl_test_status" 2>/dev/null || rm -f "$_sl_tmp_st" 2>/dev/null || true
			(
				_bg_tmp="$(umask 077; mktemp "${_sl_test_status}.tmp.XXXXXX" 2>/dev/null || printf '%s.bg.%s' "$_sl_test_status" "$$")"
				if out="$(/usr/sbin/starlink-telemetry-mailer send-test 2>&1)"; then
					id="$(printf '%s' "$out" | grep -o 'ID: [^ ]*' | head -n 1 || printf 'ok')"
					( umask 077; printf '{"status":"done","run_id":"%s","success":true,"message":"Relatório executivo enviado com sucesso! %s","output":"%s"}\n' \
						"$(json_escape "$_sl_run_id")" "$(json_escape "$id")" "$(json_escape "$out")" > "$_bg_tmp" )
				else
					( umask 077; printf '{"status":"done","run_id":"%s","success":false,"message":"Falha no envio do relatório por e-mail","output":"%s"}\n' \
						"$(json_escape "$_sl_run_id")" "$(json_escape "$out")" > "$_bg_tmp" )
				fi
				chmod 600 "$_bg_tmp" 2>/dev/null || true
				mv -f "$_bg_tmp" "$_sl_test_status" 2>/dev/null || rm -f "$_bg_tmp" 2>/dev/null || true
			) >/dev/null 2>&1 &
			printf '{"started":true,"status":"running","run_id":"%s","message":"Envio de e-mail de teste iniciado em segundo plano"}\n' "$(json_escape "$_sl_run_id")"
		else
			printf '{"success":false,"message":"Mailer nao encontrado"}\n'
			echo 'Mailer nao encontrado' >&2
			exit 1
		fi
		;;
	starlink-telemetry-test-status)
		_sl_test_status="${ARK_ROOT:-}/tmp/starlink-telemetry-test.status"
		if [ -f "$_sl_test_status" ]; then
			cat "$_sl_test_status"
		else
			printf '{"status":"idle","message":"Nenhum teste recente"}\n'
		fi
		;;
	starlink-telemetry-flush)
		if [ -x /usr/sbin/starlink-telemetry-daemon ]; then
			/usr/sbin/starlink-telemetry-daemon flush
			echo ok
		else
			echo 'Daemon nao encontrado' >&2; exit 1
		fi
		;;
	*)
		echo "Acao Starlink desconhecida: ${1:-}" >&2
		exit 1
		;;
	esac
}
