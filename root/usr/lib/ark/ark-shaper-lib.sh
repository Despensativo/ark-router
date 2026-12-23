#!/bin/sh
# /usr/lib/ark/ark-shaper-lib.sh - ARK Shaper v2 & Gaming/BQL companion library for sqm.sh
# Strict POSIX BusyBox ash compliant.

[ -z "${_ARK_SHAPER_LIB_LOADED:-}" ] || return 0
_ARK_SHAPER_LIB_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"

_ark_sqm_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@"
	else
		uci -q "$@"
	fi
}


ark_is_gaming_ports_enabled() {
	local gp
	gp="$(uci -q get equipe_dashboard.settings.sqm_gaming_ports 2>/dev/null || echo '')"
	if [ "$gp" = "0" ]; then
		return 1
	elif [ "$gp" = "1" ]; then
		return 0
	fi
	if uci -q show sqm 2>/dev/null | grep -q "\.gaming_ports='0'"; then
		return 1
	fi
	return 0
}

_ark_sqm_is_high_band() {
	local phy_name="$1" radio_idx band
	radio_idx="${phy_name#phy}"
	band="$(uci -q get "wireless.radio${radio_idx}.band" 2>/dev/null || echo '')"
	case "$band" in
		5g|6g|5G|6G) return 0 ;;
		2g|2G) return 1 ;;
	esac
	if command -v iw >/dev/null 2>&1 && \
	   iw phy "$phy_name" info 2>/dev/null | grep -qE "Band [24]:|5[1-8][0-9]{2}\.0 MHz|59[0-9]{2}\.0 MHz|6[0-9]{3}\.0 MHz"; then
		return 0
	fi
	return 1
}

_ark_sqm_apply_wifi_aql() {
	local mode="${1:-sqm}"
	if ! command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && ark_hw_apply_wifi_aql "$mode"
}

_ark_sqm_lan_iif_nft_expr() {
	local wan_devs="" w dev lan_devs="" net zsec zname znet out="" cnt=0
	if ! command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	if command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1; then
		wan_devs="$(ark_hw_list_wan_phys_devs 2>/dev/null || true)"
	fi
	for w in $(_ark_sqm_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
		case "$w" in
			wan|wan[0-9]*|wwan*)
				dev="$(_ark_sqm_uci get "network.${w}.device" 2>/dev/null || _ark_sqm_uci get "network.${w}.ifname" 2>/dev/null || true)"
				case "$dev" in ''|@*) continue ;; esac
				case " $wan_devs " in *" $dev "*) ;; *) wan_devs="${wan_devs:+$wan_devs }$dev" ;; esac
				case "$dev" in *.*) case " $wan_devs " in *" ${dev%%.*} "*) ;; *) wan_devs="${wan_devs:+$wan_devs }${dev%%.*}" ;; esac ;; esac
				;;
		esac
	done
	for zsec in $(_ark_sqm_uci show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=zone$/\1/p'); do
		zname="$(_ark_sqm_uci get "firewall.${zsec}.name" 2>/dev/null || true)"
		case "$zname" in
			lan|lan_*|guest|iot) ;;
			*) continue ;;
		esac
		for znet in $(_ark_sqm_uci get "firewall.${zsec}.network" 2>/dev/null || true); do
			dev="$(_ark_sqm_uci get "network.${znet}.device" 2>/dev/null || _ark_sqm_uci get "network.${znet}.ifname" 2>/dev/null || true)"
			[ -n "$dev" ] || continue
			case "$dev" in @*|lo|pppoe*) continue ;; esac
			case " $wan_devs " in *" $dev "*) continue ;; esac
			case " $lan_devs " in *" $dev "*) ;; *) lan_devs="${lan_devs:+$lan_devs }$dev" ;; esac
		done
	done
	for net in "${ARK_ROOT:-}/sys/class/net"/br-*; do
		[ -d "$net" ] || continue
		dev="${net##*/}"
		case " $wan_devs " in *" $dev "*) continue ;; esac
		case " $lan_devs " in *" $dev "*) ;; *) lan_devs="${lan_devs:+$lan_devs }$dev" ;; esac
	done
	[ -n "$lan_devs" ] || lan_devs="br-lan"
	for dev in $lan_devs; do
		case "$dev" in *[!a-zA-Z0-9_.:@-]*) continue ;; esac
		out="${out:+${out}, }\"${dev}\""
		cnt=$((cnt + 1))
	done
	if [ "$cnt" -le 1 ]; then
		printf 'iifname != %s' "${out:-\"br-lan\"}"
	else
		printf 'iifname != { %s }' "$out"
	fi
}

ark_sync_gaming_ports_and_bql() {
	local sqm_on=0 gaming_on=0 pdev bql_f fq_parent pppoe_dev phy_d ifb_dev lan_q
	local gp_state="${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state"
	local bql_state="${ARK_ROOT:-}/tmp/ark_sqm_bql.state"
	mkdir -p "$(dirname "$gp_state")" 2>/dev/null || true

	if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		sqm_on=1
	fi
	if ark_is_gaming_ports_enabled; then
		gaming_on=1
	fi

	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	if command -v ark_hw_latency_profile >/dev/null 2>&1; then
		ark_hw_latency_profile
	else
		ARK_GRO_CAP=65536; ARK_GRO_TO=20000; ARK_NAPI_DEF=2; ARK_BUDGET_USECS=8000
		[ "$sqm_on" = "1" ] && { ARK_GRO_CAP=8192; ARK_BUDGET_USECS=4000; }
	fi

	# Always synchronize NAPI/GRO/GSO/budget using the unified profile whenever SQM state changes,
	# regardless of gaming_ports, so disabling SQM restores 64KB GRO/GSO and enabling SQM never leaves 250ms coalescing.
	if [ -z "${ARK_ROOT:-}" ]; then
		if command -v ark_hw_apply_budget_usecs >/dev/null 2>&1; then
			ark_hw_apply_budget_usecs "${ARK_BUDGET_USECS}" >/dev/null 2>&1 || true
		else
			sysctl -w "net.core.netdev_budget_usecs=${ARK_BUDGET_USECS}" >/dev/null 2>&1 || true
		fi
		local _wan_list="" _pdev
		command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && _wan_list="$(ark_hw_list_wan_phys_devs)"
		for _pdev in eth0 eth1 wan $_wan_list; do
			[ -d "/sys/class/net/$_pdev" ] || continue
			command -v ark_hw_apply_iface_latency >/dev/null 2>&1 && ark_hw_apply_iface_latency "$_pdev"
		done
		for pppoe_dev in /sys/class/net/pppoe-*; do
			[ -e "$pppoe_dev" ] || continue
			command -v ark_hw_apply_iface_latency >/dev/null 2>&1 && ark_hw_apply_iface_latency "${pppoe_dev##*/}"
		done
		for ifb_dev in /sys/class/net/ifb*; do
			[ -e "$ifb_dev" ] || continue
			command -v ark_hw_apply_iface_latency >/dev/null 2>&1 && ark_hw_apply_iface_latency "${ifb_dev##*/}"
		done
	fi

	if [ "$sqm_on" = "1" ]; then
		if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_BQL:-0}" = "1" ]; then
			local _p_wan_list=""
			command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && _p_wan_list="$(ark_hw_list_wan_phys_devs)"
			for pdev in wan $_p_wan_list; do
				[ -d "${ARK_ROOT:-}/sys/class/net/$pdev" ] || continue
				command -v ethtool >/dev/null 2>&1 && ethtool -A "$pdev" autoneg off rx off tx off 2>/dev/null || true
			done

			# LAN switch master (eth0 when not WAN): keep tight 5ms fq_codel + 256KB BQL ceiling + PAUSE off
			# whenever SQM is active (independent of gaming_ports) so 2.5G/Wi-Fi->1G bursts cannot build LAN queue latency.
			case " $_p_wan_list " in
				*" eth0 "*) ;;
				*)
					if [ -d "${ARK_ROOT:-}/sys/class/net/eth0" ]; then
						command -v ethtool >/dev/null 2>&1 && ethtool -A eth0 autoneg off rx off tx off 2>/dev/null || true
						local _mtk_bql_auto="N" _mtk_bql_max="0"
						if [ -r "${ARK_ROOT:-}/sys/module/mtk_eth/parameters/dsa_bql_auto" ]; then
							read -r _mtk_bql_auto < "${ARK_ROOT:-}/sys/module/mtk_eth/parameters/dsa_bql_auto" 2>/dev/null || true
						fi
						if [ -r "${ARK_ROOT:-}/sys/module/mtk_eth/parameters/dsa_bql_max_bytes" ]; then
							read -r _mtk_bql_max < "${ARK_ROOT:-}/sys/module/mtk_eth/parameters/dsa_bql_max_bytes" 2>/dev/null || true
						fi
						case "$_mtk_bql_max" in ''|*[!0-9]*) _mtk_bql_max=0 ;; esac
						if [ "$_mtk_bql_auto" != "Y" ] && [ "$_mtk_bql_auto" != "1" ] && [ "$_mtk_bql_max" -eq 0 ]; then
							for bql_f in "${ARK_ROOT:-}/sys/class/net/eth0"/queues/tx-*/byte_queue_limits/limit_max; do
								[ -w "$bql_f" ] && echo 262144 > "$bql_f" 2>/dev/null || true
							done
						fi
						for bql_f in "${ARK_ROOT:-}/sys/class/net/eth0"/queues/tx-*/byte_queue_limits/limit_min; do
							[ -w "$bql_f" ] && echo 0 > "$bql_f" 2>/dev/null || true
						done
						if [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev eth0 2>/dev/null | grep -q "qdisc mq"; then
							local _e0_mkb _e0_c _e0_st _e0_qm="16Mb" _e0_ql="10240" _e0_qe="ecn" _e0_txq=1 _e0_mb _e0_pq
							_e0_mkb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 524288)"
							_e0_c="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 2)"
							_e0_st="$(_ark_sqm_uci get equipe_perf.settings.ram_tier 2>/dev/null || true)"
							if command -v ark_hw_compute_ram_tier_params >/dev/null 2>&1; then
								ark_hw_compute_ram_tier_params "$_e0_mkb" "$_e0_c" "$_e0_st"
								_e0_qm="${ARK_QDISC_MEM:-16Mb}"; _e0_ql="${ARK_QDISC_LIMIT:-10240}"; _e0_qe="${ARK_QDISC_ECN:-ecn}"
							fi
							[ "$_e0_qe" = "ecn" ] || _e0_qe="noecn"
							command -v ark_hw_netdev_tx_queues >/dev/null 2>&1 && _e0_txq="$(ark_hw_netdev_tx_queues eth0)"
							case "$_e0_txq" in ''|0|*[!0-9]*) _e0_txq=1 ;; esac
							_e0_mb="${_e0_qm%%[!0-9]*}"
							case "$_e0_mb" in ''|*[!0-9]*) _e0_mb=16 ;; esac
							_e0_pq=$((_e0_mb / _e0_txq))
							[ "$_e0_pq" -lt 4 ] && _e0_pq=4
							for fq_parent in $(tc qdisc show dev eth0 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
								tc qdisc replace dev eth0 parent "$fq_parent" fq_codel memory_limit "${_e0_pq}Mb" limit "$_e0_ql" quantum 1514 target 5ms interval 100ms "$_e0_qe" 2>/dev/null || true
							done
						fi
					fi
					;;
			esac

			if [ "$gaming_on" = "1" ]; then
				local has_ul_sqm=0 _ul_sec _ul_val
				for _ul_sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
					[ "$(uci -q get "sqm.$_ul_sec.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
					_ul_val="$(uci -q get "sqm.$_ul_sec.upload" 2>/dev/null || echo 0)"
					case "$_ul_val" in ''|*[!0-9]*) _ul_val=0 ;; esac
					[ "$_ul_val" -gt 0 ] 2>/dev/null && { has_ul_sqm=1; break; }
				done
				# F0-P1-09: Condicionar dev_weight=256 / netdev_budget=1200 apenas a tiers high-speed multi-core (nunca Low-Spec)
				if command -v ark_hw_apply_gaming_napi_budget >/dev/null 2>&1; then
					ark_hw_apply_gaming_napi_budget || true
				else
					local _g_mem_kb _g_cores
					_g_mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "${ARK_ROOT:-}/proc/meminfo" 2>/dev/null || echo 0)"
					_g_cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || echo 1)"
					case "$_g_mem_kb" in ''|*[!0-9]*) _g_mem_kb=0 ;; esac
					case "$_g_cores" in ''|*[!0-9]*) _g_cores=1 ;; esac
					if [ -z "${ARK_ROOT:-}" ] && [ "$_g_mem_kb" -gt 524288 ] && [ "$_g_cores" -ge 2 ]; then
						sysctl -w net.core.dev_weight=64 net.core.netdev_budget=300 >/dev/null 2>&1 || true
					fi
				fi
				for pdev in wan $_p_wan_list; do
					[ -d "${ARK_ROOT:-}/sys/class/net/$pdev" ] || continue
					if [ "$has_ul_sqm" = "1" ]; then
						for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_max; do
							[ -w "$bql_f" ] && echo 1879048192 > "$bql_f" 2>/dev/null || true
						done
						for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_min; do
							[ -w "$bql_f" ] && echo 16384 > "$bql_f" 2>/dev/null || true
						done
						if [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev "$pdev" 2>/dev/null | grep -q "qdisc mq"; then
							for fq_parent in $(tc qdisc show dev "$pdev" 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
								tc qdisc replace dev "$pdev" parent "$fq_parent" fq_codel limit 10240 quantum 1514 target 50ms interval 500ms ecn 2>/dev/null || true
							done
						fi
					else
						for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_min; do
							[ -w "$bql_f" ] && echo 0 > "$bql_f" 2>/dev/null || true
						done
						if [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev "$pdev" 2>/dev/null | grep -q "qdisc mq"; then
							for fq_parent in $(tc qdisc show dev "$pdev" 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
								tc qdisc replace dev "$pdev" parent "$fq_parent" fq_codel limit 10240 quantum 1514 target 5ms interval 100ms ecn 2>/dev/null || true
							done
						fi
					fi
				done
			else
				# gaming_ports=0 com SQM ativo: restaura apenas BQL minimo da WAN fisica (preserva LAN eth0 256KB BQL + PAUSE off + AQL)
				for pdev in wan $_p_wan_list; do
					[ -d "${ARK_ROOT:-}/sys/class/net/$pdev" ] || continue
					for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_max; do
						[ -w "$bql_f" ] && echo 1879048192 > "$bql_f" 2>/dev/null || true
					done
					for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_min; do
						[ -w "$bql_f" ] && echo 0 > "$bql_f" 2>/dev/null || true
					done
					if [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev "$pdev" 2>/dev/null | grep -q "qdisc mq"; then
						for fq_parent in $(tc qdisc show dev "$pdev" 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
							tc qdisc replace dev "$pdev" parent "$fq_parent" fq_codel limit 10240 quantum 1514 target 5ms interval 100ms ecn 2>/dev/null || true
						done
					fi
				done
			fi

			# Re-sync decoupled RPS topology (preserves wired-only 4-core CPU2 unlock & multi-queue RSS, zeroes eth*/ifb*)
			if [ -z "${ARK_ROOT:-}" ]; then
				if command -v ark_hw_apply_rps_all >/dev/null 2>&1; then
					ark_hw_apply_rps_all
				elif command -v ark_hw_compute_rps_target >/dev/null 2>&1; then
					local _cores _wifi_on=0 _ifd _ifn _rps_v _rq
					_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
					ark_hw_detect_wifi_active && _wifi_on=1
					for _ifd in /sys/class/net/pppoe* /sys/class/net/phy* /sys/class/net/wlan* /sys/class/net/lan[0-9]*; do
						[ -d "$_ifd" ] || continue
						_ifn="${_ifd##*/}"
						_rps_v="$(ark_hw_compute_rps_target "$_ifn" "$_cores" "$_wifi_on" "$_p_wan_list")"
						for _rq in "$_ifd"/queues/rx-*/rps_cpus; do
							[ -w "$_rq" ] && echo "$_rps_v" > "$_rq" 2>/dev/null || true
						done
					done
				fi
			fi
			_ark_sqm_apply_wifi_aql sqm
		fi
		printf 'active\n' > "$bql_state" 2>/dev/null || true
	else
		if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_BQL:-0}" = "1" ]; then
			local _r_wan_list=""
			command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && _r_wan_list="$(ark_hw_list_wan_phys_devs)"
			for pdev in eth0 eth1 wan $_r_wan_list; do
				[ -d "${ARK_ROOT:-}/sys/class/net/$pdev" ] || continue
				for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_max; do
					[ -w "$bql_f" ] && echo 1879048192 > "$bql_f" 2>/dev/null || true
				done
				for bql_f in "${ARK_ROOT:-}/sys/class/net/$pdev"/queues/tx-*/byte_queue_limits/limit_min; do
					[ -w "$bql_f" ] && echo 0 > "$bql_f" 2>/dev/null || true
				done
				if [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev "$pdev" 2>/dev/null | grep -q "qdisc mq"; then
					for fq_parent in $(tc qdisc show dev "$pdev" 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
						tc qdisc replace dev "$pdev" parent "$fq_parent" fq_codel limit 10240 quantum 1514 target 5ms interval 100ms ecn 2>/dev/null || true
					done
				fi
			done
			if { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_BQL:-0}" = "1" ]; } && [ -f "$bql_state" ] && [ "${ARK_IN_HARDWARE_TUNE:-0}" != "1" ]; then
				if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-hardware-tune ]; then
					/etc/init.d/ark-hardware-tune reload >/dev/null 2>&1 || true
				else
					_ark_sqm_apply_wifi_aql restore
				fi
			fi
		fi
		rm -f "$bql_state" 2>/dev/null || true
	fi

	if [ "$sqm_on" = "1" ] && [ "$gaming_on" = "1" ]; then
		if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_GAMING_NFT:-0}" = "1" ]; then
			local _fw_run_dir _lan_guard
			_fw_run_dir="$(ark_fw_runtime_dir)"
			if is_fw4; then
				if [ -z "${ARK_ROOT:-}" ]; then
					nft flush chain inet fw4 ark_gaming_ports 2>/dev/null || true
					nft delete chain inet fw4 ark_gaming_ports 2>/dev/null || true
					nft flush chain inet fw4 ark_gaming_forward 2>/dev/null || true
					nft delete chain inet fw4 ark_gaming_forward 2>/dev/null || true
				fi
				_lan_guard="$(_ark_sqm_lan_iif_nft_expr)"
				mkdir -p "$_fw_run_dir" 2>/dev/null || true
				(umask 077; cat << EOF > "${_fw_run_dir}/ark_gaming_ports.nft"
table inet fw4 {
	chain ark_gaming_ports {
		type filter hook prerouting priority mangle - 4; policy accept;
		${_lan_guard} return comment "ARK: Restrict gaming chain strictly to verified LAN interfaces (excludes WAN2/DSA)"
		meta length > 512 return comment "ARK: Skip bulk packets > 512B"
		ct mark & 0x00000080 != 0x00000000 return comment "ARK: Fast-path already-classified flow"
		ct bytes > 33554432 return comment "ARK: Never promote elephant flows > 32MB to Voice Tin"
		udp dport { 3074-3079, 3658-3659, 4379-4380, 5000-5500, 5060-5062, 6112-6120, 6672, 7000-8100, 9000-9100, 9295-9308, 9987, 19132, 27015-27050 } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: BufferSpeed Games UDP IPv4 Priority"
		udp dport { 3074-3079, 3658-3659, 4379-4380, 5000-5500, 5060-5062, 6112-6120, 6672, 7000-8100, 9000-9100, 9295-9308, 9987, 19132, 27015-27050 } meta length <= 512 ip6 dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: BufferSpeed Games UDP IPv6 Priority"
		udp dport { 10000-10612, 11000-11500, 12000-14100 } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: Competitive Relay UDP Gaming IPv4 Priority"
		udp dport { 10000-10612, 11000-11500, 12000-14100 } meta length <= 512 ip6 dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: Competitive Relay UDP Gaming IPv6 Priority"
		tcp dport { 3074, 3659, 6112-6120, 7889, 8013, 8088, 8393-8400, 10000-10500, 11920, 13004, 14000, 15692, 18081, 19132, 20000-20400, 25565, 27014-27050 } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: BufferSpeed Games TCP Control IPv4"
		tcp dport { 3074, 3659, 6112-6120, 7889, 8013, 8088, 8393-8400, 10000-10500, 11920, 13004, 14000, 15692, 18081, 19132, 20000-20400, 25565, 27014-27050 } meta length <= 512 ip6 dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 meta mark set meta mark | 0x01000000 comment "ARK: BufferSpeed Games TCP Control IPv6"
	}
}
EOF
				)
				[ -z "${ARK_ROOT:-}" ] && nft -f "${_fw_run_dir}/ark_gaming_ports.nft" 2>/dev/null || true
				# F0-P1-01: Sob fw4, nao gravar option reload '1' (UNSUPPORTED em fw4.uc:L3214)
				if [ -z "${ARK_ROOT:-}" ] && [ -f /etc/config/firewall ] && { [ "$(uci -q get firewall.ark_upnp_resync.path 2>/dev/null || true)" != "/usr/lib/ark/fw4-upnp-resync.sh" ] || [ -n "$(uci -q get firewall.ark_upnp_resync.reload 2>/dev/null || true)" ]; }; then
					uci -q set firewall.ark_upnp_resync='include'
					uci -q set firewall.ark_upnp_resync.type='script'
					uci -q set firewall.ark_upnp_resync.path='/usr/lib/ark/fw4-upnp-resync.sh'
					uci -q set firewall.ark_upnp_resync.fw4_compatible='1'
					uci -q delete firewall.ark_upnp_resync.reload 2>/dev/null || true
					uci commit firewall 2>/dev/null || true
				fi
			elif is_fw3; then
				mkdir -p "$_fw_run_dir" 2>/dev/null || true
				(umask 077; cat << 'EOF' > "${_fw_run_dir}/ark_gaming_ports_fw3.sh"
#!/bin/sh
# ARK Router - Gaming Ports DSCP + CONNMARK (fw3 / iptables & ip6tables parity)
[ -x /sbin/fw4 ] && exit 0
command -v iptables >/dev/null 2>&1 || exit 0
for _t in iptables ip6tables; do
	command -v "$_t" >/dev/null 2>&1 || continue
	"$_t" -t mangle -D PREROUTING -j ARK_GAMING_PORTS 2>/dev/null || true
	"$_t" -t mangle -N ARK_GAMING_PORTS 2>/dev/null || "$_t" -t mangle -F ARK_GAMING_PORTS 2>/dev/null || true
	"$_t" -t mangle -A PREROUTING -j ARK_GAMING_PORTS 2>/dev/null || true
	"$_t" -t mangle -A ARK_GAMING_PORTS ! -i br-+ -j RETURN 2>/dev/null || true
	"$_t" -t mangle -A ARK_GAMING_PORTS -m connmark ! --mark 0x0/0x00000080 -j RETURN 2>/dev/null || true
	"$_t" -t mangle -A ARK_GAMING_PORTS -m connbytes --connbytes 33554433: --connbytes-dir both --connbytes-mode bytes -j RETURN 2>/dev/null || true
	for _pr in \
		"3074:3079,3658:3659,4379:4380,5000:5500,5060:5062,6112:6120,6672" \
		"7000:8100,9000:9100,9295:9308,9987,10000:10612,11000:11500,12000:14100" \
		"19132,27015:27050"; do
		"$_t" -t mangle -A ARK_GAMING_PORTS -p udp -m multiport --dports "$_pr" -m length --length 0:512 -j DSCP --set-dscp-class CS4 2>/dev/null || true
		"$_t" -t mangle -A ARK_GAMING_PORTS -p udp -m multiport --dports "$_pr" -m length --length 0:512 -j CONNMARK --set-xmark 0x000000a0/0x000000ff 2>/dev/null || true
	done
	for _pr in \
		"3074,3659,6112:6120,7889,8013,8088,8393:8400,10000:10500,11920,13004" \
		"14000,15692,18081,19132,20000:20400,25565,27014:27050"; do
		"$_t" -t mangle -A ARK_GAMING_PORTS -p tcp -m multiport --dports "$_pr" -m length --length 0:512 -j DSCP --set-dscp-class CS4 2>/dev/null || true
		"$_t" -t mangle -A ARK_GAMING_PORTS -p tcp -m multiport --dports "$_pr" -m length --length 0:512 -j CONNMARK --set-xmark 0x000000a0/0x000000ff 2>/dev/null || true
	done
done
EOF
				)
				chmod 0700 "${_fw_run_dir}/ark_gaming_ports_fw3.sh" 2>/dev/null || true
				[ -z "${ARK_ROOT:-}" ] && /bin/sh "${_fw_run_dir}/ark_gaming_ports_fw3.sh" >/dev/null 2>&1 || true
				if [ -z "${ARK_ROOT:-}" ] && [ -f /etc/config/firewall ] && [ "$(uci -q get firewall.ark_fw3_resync.path 2>/dev/null || true)" != "/usr/lib/ark/fw3-resync.sh" ]; then
					uci -q set firewall.ark_fw3_resync='include'
					uci -q set firewall.ark_fw3_resync.type='script'
					uci -q set firewall.ark_fw3_resync.path='/usr/lib/ark/fw3-resync.sh'
					uci -q set firewall.ark_fw3_resync.reload='1'
					uci commit firewall 2>/dev/null || true
				fi
			fi
			if [ -z "${ARK_ROOT:-}" ]; then
				sysctl -w net.netfilter.nf_conntrack_udp_timeout=60 >/dev/null 2>&1 || true
				sysctl -w net.netfilter.nf_conntrack_udp_timeout_stream=240 >/dev/null 2>&1 || true
				# WAN-24: salvar snapshot antes de alterar nlbwmon.refresh_interval para 5m
				local _cur_nlbw_ri
				_cur_nlbw_ri="$(uci -q get nlbwmon.@nlbwmon[0].refresh_interval 2>/dev/null || true)"
				if [ "$_cur_nlbw_ri" = "30s" ]; then
					if [ -z "$(uci -q get equipe_dashboard.settings.saved_nlbwmon_refresh 2>/dev/null || true)" ]; then
						uci -q set equipe_dashboard.settings=dashboard
						uci -q set "equipe_dashboard.settings.saved_nlbwmon_refresh=$_cur_nlbw_ri"
						uci commit equipe_dashboard 2>/dev/null || true
					fi
					uci -q set nlbwmon.@nlbwmon[0].refresh_interval='5m'
					uci commit nlbwmon 2>/dev/null || true
					if [ -x /etc/init.d/nlbwmon ] && [ "$(uci -q get equipe_dashboard.nlbwmon.user_disabled 2>/dev/null || echo 0)" != "1" ] && pidof nlbwmon >/dev/null 2>&1; then
						/etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
					fi
				fi
			fi
		fi
		printf 'active\n' > "$gp_state" 2>/dev/null || true
	else
		if [ -z "${ARK_ROOT:-}" ]; then
			if is_fw4; then
				nft flush chain inet fw4 ark_gaming_ports 2>/dev/null || true
				nft delete chain inet fw4 ark_gaming_ports 2>/dev/null || true
				nft flush chain inet fw4 ark_gaming_forward 2>/dev/null || true
				nft delete chain inet fw4 ark_gaming_forward 2>/dev/null || true
				rm -f /var/run/ark-fw/ark_gaming_ports.nft /tmp/ark_gaming_ports.nft 2>/dev/null || true
			elif is_fw3; then
				local _gt
				rm -f /var/run/ark-fw/ark_gaming_ports_fw3.sh /tmp/ark_gaming_ports_fw3.sh 2>/dev/null || true
				for _gt in iptables ip6tables; do
					command -v "$_gt" >/dev/null 2>&1 || continue
					"$_gt" -t mangle -D PREROUTING -j ARK_GAMING_PORTS 2>/dev/null || true
					"$_gt" -t mangle -F ARK_GAMING_PORTS 2>/dev/null || true
					"$_gt" -t mangle -X ARK_GAMING_PORTS 2>/dev/null || true
				done
			fi
			sysctl -w net.netfilter.nf_conntrack_udp_timeout=30 >/dev/null 2>&1 || true
			sysctl -w net.netfilter.nf_conntrack_udp_timeout_stream=120 >/dev/null 2>&1 || true
			# WAN-24: restaurar nlbwmon.refresh_interval original ao desativar Gaming Ports / SQM
			local _sv_nlbw_ri
			_sv_nlbw_ri="$(uci -q get equipe_dashboard.settings.saved_nlbwmon_refresh 2>/dev/null || true)"
			if [ -n "$_sv_nlbw_ri" ]; then
				if [ "$(uci -q get nlbwmon.@nlbwmon[0].refresh_interval 2>/dev/null || true)" = "5m" ]; then
					uci -q set "nlbwmon.@nlbwmon[0].refresh_interval=$_sv_nlbw_ri"
					uci commit nlbwmon 2>/dev/null || true
					if [ -x /etc/init.d/nlbwmon ] && [ "$(uci -q get equipe_dashboard.nlbwmon.user_disabled 2>/dev/null || echo 0)" != "1" ] && pidof nlbwmon >/dev/null 2>&1; then
						/etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
					fi
				fi
				uci -q delete equipe_dashboard.settings.saved_nlbwmon_refresh 2>/dev/null || true
				uci commit equipe_dashboard 2>/dev/null || true
			fi
		fi
		rm -f "$gp_state" 2>/dev/null || true
	fi
}

_ark_kbit_to_mbps_str() {
	awk -v k="${1:-0}" 'BEGIN {
		if ((k + 0) <= 0) { printf ""; exit; }
		m = (k + 0) / 1000.0;
		if (m == int(m)) printf "%d", int(m);
		else {
			s = sprintf("%.3f", m);
			sub(/0+$/, "", s);
			sub(/\.$/, "", s);
			printf "%s", s;
		}
	}'
}

ark_shaper_missing_deps() {
	local rp="${ARK_ROOT:-}" miss="" krel="" kmaj=0 kmin=0
	if [ ! -x "${rp}/usr/sbin/ark-shaperd" ]; then
		miss="${miss:+$miss, }ark-shaperd"
	fi
	if [ ! -x "${rp}/usr/sbin/ark-shaper-ui-ctl" ]; then
		miss="${miss:+$miss, }ark-shaper-ui-ctl"
	fi
	if [ -n "$rp" ]; then
		printf '%s' "$miss"
		return 0
	fi
	command -v tc >/dev/null 2>&1 || miss="${miss:+$miss, }tc-full"
	[ -d /sys/fs/bpf ] || miss="${miss:+$miss, }kernel-ebpf"
	krel="$(uname -r 2>/dev/null || echo 0.0)"
	if [ ! -d /sys/module/sch_fq ] && ! grep -qw '^sch_fq' /proc/modules 2>/dev/null && \
	   ! ls "/lib/modules/${krel}/sch_fq.ko"* "/lib/modules/${krel}/kernel/net/sched/sch_fq.ko"* >/dev/null 2>&1 && \
	   ! modprobe sch_fq >/dev/null 2>&1; then
		miss="${miss:+$miss, }kmod-sched"
	fi
	kmaj="$(printf '%s' "$krel" | awk -F'[.-]' '{print $1+0}')"
	kmin="$(printf '%s' "$krel" | awk -F'[.-]' '{print $2+0}')"
	if [ "$kmaj" -lt 6 ] || { [ "$kmaj" -eq 6 ] && [ "$kmin" -lt 6 ]; }; then
		if [ ! -d /sys/module/cls_bpf ] && ! grep -qw '^cls_bpf' /proc/modules 2>/dev/null && \
		   ! ls "/lib/modules/${krel}/cls_bpf.ko"* "/lib/modules/${krel}/kernel/net/sched/cls_bpf.ko"* >/dev/null 2>&1 && \
		   ! modprobe cls_bpf >/dev/null 2>&1; then
			miss="${miss:+$miss, }kmod-sched-bpf"
		fi
	fi
	if [ ! -d /sys/module/ifb ] && ! grep -qw '^ifb' /proc/modules 2>/dev/null && \
	   ! ls "/lib/modules/${krel}/ifb.ko"* "/lib/modules/${krel}/kernel/drivers/net/ifb.ko"* >/dev/null 2>&1 && \
	   ! modprobe ifb >/dev/null 2>&1; then
		miss="${miss:+$miss, }kmod-ifb"
	fi
	if [ ! -d /sys/module/sch_cake ] && ! grep -qw '^sch_cake' /proc/modules 2>/dev/null && \
	   ! ls "/lib/modules/${krel}/sch_cake.ko"* "/lib/modules/${krel}/kernel/net/sched/sch_cake.ko"* >/dev/null 2>&1 && \
	   ! modprobe sch_cake >/dev/null 2>&1; then
		miss="${miss:+$miss, }kmod-sched-cake"
	fi
	printf '%s' "$miss"
}

ark_shaper_deps_ok() {
	[ -z "$(ark_shaper_missing_deps)" ]
}

