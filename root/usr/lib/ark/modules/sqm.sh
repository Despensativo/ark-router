#!/bin/sh
# /usr/lib/ark/modules/sqm.sh - ARK Router SQM / CAKE Quality of Service Module
# Strict POSIX BusyBox ash compliant module for Bufferbloat mitigation, CAKE, and IRQ Balance.

[ -z "${_ARK_SQM_SH_LOADED:-}" ] || return 0
_ARK_SQM_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/network.sh" ] && . "${ARK_LIB_DIR}/modules/network.sh"
[ -f "${ARK_LIB_DIR}/qos-resources.sh" ] && . "${ARK_LIB_DIR}/qos-resources.sh"

ark_has_cake_mq() {
	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
	ark_qos_mq_candidate
}

ark_has_auto_dscp() {
	if [ -f "${ARK_ROOT:-}/etc/nftables.d/15-ark-dscp-priority.nft" ] || \
	   [ -f "/etc/nftables.d/15-ark-dscp-priority.nft" ] || \
	   [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/../../../etc/nftables.d/15-ark-dscp-priority.nft" ]; then
		return 0
	fi
	command -v is_fw3 >/dev/null 2>&1 && is_fw3 && return 0
	return 1
}

ark_has_ctinfo() {
	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
	[ ! -f "${ARK_ROOT:-}/sys/kernel/debug/ctinfo_capable" ] || return 0
	ark_qos_module_present act_ctinfo
}

ark_has_l4s_dscp() {
	local nft_path="${ARK_ROOT:-}/etc/nftables.d/15-ark-dscp-priority.nft"
	[ -f "$nft_path" ] || nft_path="/etc/nftables.d/15-ark-dscp-priority.nft"
	[ -f "$nft_path" ] || nft_path="${ARK_LIB_DIR:-/usr/lib/ark}/../../../etc/nftables.d/15-ark-dscp-priority.nft"
	if [ -f "$nft_path" ] && grep -q "ecn == ect1" "$nft_path" 2>/dev/null; then
		return 0
	fi
	return 1
}

_ark_sqm_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@"
	else
		uci -q "$@"
	fi
}

_ark_opt_has() {
	case " ${1:-} " in *" ${2:-} "*) return 0 ;; *) return 1 ;; esac
}

ark_apply_ingress_voice_tin_filters() {
	local iface="$1"
	local root_p="${ARK_ROOT:-}"
	[ -z "$root_p" ] || [ "${ARK_SQM_TEST_TC:-0}" = "1" ] || return 0
	[ -n "$iface" ] && [ -d "${root_p}/sys/class/net/$iface" ] || return 0
	local ifb_dev="ifb4${iface}"
	[ -d "${root_p}/sys/class/net/$ifb_dev" ] || return 0

	local cake_line cake_kind cake_handle rc=0 qdisc_dump="" skip_tin=0
	local qdisc_opts_line="" _sec="" _sq_if="" _sq_iq="" _sq_dl="" _has_diffserv=0
	local _fshow="" _pref=""
	qdisc_dump="$(tc qdisc show dev "$ifb_dev" 2>/dev/null || true)"
	cake_line="$(printf '%s\n' "$qdisc_dump" | awk '/^qdisc cake(_mq)? / {print $2, $3; exit}')"
	[ -n "$cake_line" ] || return 0
	cake_kind="${cake_line%% *}"
	cake_handle="${cake_line#* }"
	# Em cake_mq, sub-instancias filhas sao criadas por qdisc_create_dflt() com sch->handle == 0;
	# skbedit priority 8001:2 nunca casa nas filhas, enquanto 0:2 (e DSCP+ctinfo nativo) casa corretamente (L2-P0-209).
	[ "$cake_kind" = "cake_mq" ] && cake_handle="0:"

	# Garante qdisc ingress ffff: ANTES da politica de ingress e autocura mirred (L2-P0-209)
	if ! tc qdisc show dev "$iface" 2>/dev/null | grep -q '^qdisc ingress '; then
		tc qdisc add dev "$iface" handle ffff: ingress 2>/dev/null || return 1
	fi

	# Em CAKE ingress besteffort, todos os pacotes vao para Tin 0 ignorando DSCP e tc priority;
	# pular skbedit + pedit + csum ip4h + ctinfo economiza CPU por pacote (wash/restore ocorre em nftables).
	qdisc_opts_line="$(printf '%s\n' "$qdisc_dump" | awk '/^qdisc cake(_mq)? / {print; exit}')"
	case " $qdisc_opts_line " in
		*" diffserv3 "*|*" diffserv4 "*|*" diffserv8 "*|*" precedence "*)
			_has_diffserv=1
			;;
	esac
	if [ "$_has_diffserv" = "0" ]; then
		case " $qdisc_opts_line " in
			*" besteffort "*)
				case " $qdisc_opts_line " in
					*" wash "*) skip_tin=1 ;;
				esac
				;;
		esac
		if [ "$skip_tin" = "0" ]; then
			for _sec in $(_ark_sqm_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
				[ "$(_ark_sqm_uci get "sqm.${_sec}.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
				_sq_if="$(_ark_sqm_uci get "sqm.${_sec}.interface" 2>/dev/null || true)"
				[ "$_sq_if" = "$iface" ] || continue
				_sq_iq="$(_ark_sqm_uci get "sqm.${_sec}.iqdisc_opts" 2>/dev/null || true)"
				_sq_dl="$(_ark_sqm_uci get "sqm.${_sec}.download" 2>/dev/null || echo 0)"
				case "$_sq_dl" in ''|*[!0-9]*) _sq_dl=0 ;; esac
				if _ark_opt_has "$_sq_iq" "besteffort" || ark_cake_use_besteffort_ingress "$_sec" "$_sq_dl"; then
					skip_tin=1
				fi
				break
			done
		fi
	fi

	_fshow="$(tc filter show dev "$iface" parent ffff: 2>/dev/null || true)"
	if [ "$skip_tin" = "1" ]; then
		if printf '%s\n' "$_fshow" | grep -Eq 'pref [1-9]( |$)|pedit|ctinfo|skbedit'; then
			for _pref in 1 2 3 4 5 6 7 8 9; do
				SILENT=1 tc filter del dev "$iface" parent ffff: pref "$_pref" 2>/dev/null || true
			done
			SILENT=0
		fi
	else
		. "${ARK_LIB_DIR}/qos-ingress.sh" || return 1
		ark_qos_ingress_policy "$iface" "${cake_handle}2" tc || rc=$?
	fi

	# Autocura do redirecionamento prio 10 (mirred egress redirect dev ifb4*) executa mesmo se ingress recem-criado
	if ! printf '%s\n' "$_fshow" | grep -Fq "to device ${ifb_dev})"; then
		tc filter del dev "$iface" parent ffff: pref 10 2>/dev/null || true
		tc filter del dev "$iface" parent ffff: pref 11 2>/dev/null || true
		tc filter add dev "$iface" parent ffff: protocol all prio 10 u32 \
			match u32 0 0 flowid 1:1 action mirred egress redirect dev "$ifb_dev" 2>/dev/null || rc=1
	fi
	return "$rc"
}

ark_restore_sqm_gaming_dns() {
	[ "$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot 2>/dev/null || true)" = "state" ] || return 0
	[ "$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.ready 2>/dev/null || echo 0)" = "1" ] || return 0
	local saved_doh saved_doh_run saved_srvs saved_noresolv saved_allservers s
	saved_doh="$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.saved_doh_enabled 2>/dev/null || printf '__unset__')"
	saved_doh_run="$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.saved_doh_running 2>/dev/null || echo 0)"
	saved_srvs="$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.saved_dns_servers 2>/dev/null || printf '__unset__')"
	saved_noresolv="$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.saved_noresolv 2>/dev/null || printf '__unset__')"
	saved_allservers="$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.saved_allservers 2>/dev/null || printf '__unset__')"

	if [ "$saved_doh" = "1" ] || [ "$saved_doh_run" = "1" ]; then
		if command -v ark_has_doh_proxy >/dev/null 2>&1 && ark_has_doh_proxy && command -v ark_sync_doh_proxy >/dev/null 2>&1; then
			ark_sync_doh_proxy "enable" >/dev/null 2>&1 || true
		fi
		if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/https-dns-proxy ]; then
			/etc/init.d/https-dns-proxy enable >/dev/null 2>&1 || true
			/etc/init.d/https-dns-proxy start >/dev/null 2>&1 || true
		fi
	fi

	if [ "$saved_doh" = "__unset__" ]; then
		_ark_sqm_uci delete equipe_perf.settings.dns_doh_enabled 2>/dev/null || true
	else
		_ark_sqm_uci set equipe_perf.settings=performance 2>/dev/null || true
		_ark_sqm_uci set "equipe_perf.settings.dns_doh_enabled=$saved_doh" 2>/dev/null || true
	fi
	_ark_sqm_uci delete dhcp.@dnsmasq[0].server 2>/dev/null || true
	if [ "$saved_srvs" != "__unset__" ] && [ -n "$saved_srvs" ]; then
		for s in $saved_srvs; do
			_ark_sqm_uci add_list "dhcp.@dnsmasq[0].server=$s" 2>/dev/null || true
		done
	fi
	if [ "$saved_noresolv" = "__unset__" ]; then
		_ark_sqm_uci delete dhcp.@dnsmasq[0].noresolv 2>/dev/null || true
	else
		_ark_sqm_uci set "dhcp.@dnsmasq[0].noresolv=$saved_noresolv" 2>/dev/null || true
	fi
	if [ "$saved_allservers" = "__unset__" ]; then
		_ark_sqm_uci delete dhcp.@dnsmasq[0].allservers 2>/dev/null || true
	else
		_ark_sqm_uci set "dhcp.@dnsmasq[0].allservers=$saved_allservers" 2>/dev/null || true
	fi
	_ark_sqm_uci delete equipe_perf.sqm_dns_snapshot 2>/dev/null || true
	_ark_sqm_uci commit equipe_perf 2>/dev/null || true
	_ark_sqm_uci commit dhcp 2>/dev/null || true

	if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ]; then
		/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	fi
	return 0
}

ark_sync_sqm_gaming_dns() {
	local action="${1:-sync}"
	if [ "$action" = "restore" ]; then
		ark_restore_sqm_gaming_dns
		return $?
	fi
	local bypass_opt doh_pref doh_running=0 dnsmasq_restart=0 cloud_en agh_en agh_ab agh_running=0
	local cur_srvs cur_noresolv cur_allservers cur_doh
	# L2-P0-207: Nunca desligar Dual-DoH nem apagar DNS do usuario automaticamente quando SQM liga.
	# So atua com consentimento explicito (sqm_gaming_dns_bypass='1') E gaming_ports ativo.
	bypass_opt="$(_ark_sqm_uci get equipe_perf.settings.sqm_gaming_dns_bypass 2>/dev/null || echo 0)"
	if [ "$bypass_opt" != "1" ] || ! ark_is_gaming_ports_enabled; then
		ark_restore_sqm_gaming_dns
		return 0
	fi
	doh_pref="$(_ark_sqm_uci get equipe_perf.settings.dns_doh_enabled 2>/dev/null || echo 0)"
	cloud_en="$(_ark_sqm_uci get equipe_perf.settings.adblock_cloud 2>/dev/null || echo 0)"
	agh_ab="$(_ark_sqm_uci get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)"
	agh_en="$(_ark_sqm_uci get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)"
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/adguardhome ] && pidof AdGuardHome >/dev/null 2>&1 && agh_running=1
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/https-dns-proxy ] && pidof https-dns-proxy >/dev/null 2>&1 && doh_running=1

	# Preserva AdBlock Cloud (DoH de filtragem) e AdGuard Home: nunca sobrescrever dnsmasq com 1.1.1.1/8.8.8.8 nesses modos
	if { [ -n "$cloud_en" ] && [ "$cloud_en" != "0" ] && [ "$cloud_en" != "off" ]; } || \
	   { [ "$agh_ab" = "1" ] && [ "$agh_en" = "1" ]; } || \
	   [ "$agh_running" = "1" ]; then
		logger -t ark-sqm "QoS/Gaming ativo: AdBlock Cloud ou AdGuard Home detectado; politica DNS preservada."
		return 0
	fi

	# Com consentimento explicito + gaming_ports=1, captura snapshot reversivel saved_* antes de alternar Dual-DoH -> Anycast direto
	if [ "$doh_pref" = "1" ] || [ "$doh_running" = "1" ] || _ark_sqm_uci get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '5053'; then
		if [ "$(_ark_sqm_uci get equipe_perf.sqm_dns_snapshot.ready 2>/dev/null || echo 0)" != "1" ]; then
			cur_doh="$(_ark_sqm_uci get equipe_perf.settings.dns_doh_enabled 2>/dev/null || printf '__unset__')"
			cur_srvs="$(_ark_sqm_uci get dhcp.@dnsmasq[0].server 2>/dev/null || printf '__unset__')"
			cur_noresolv="$(_ark_sqm_uci get dhcp.@dnsmasq[0].noresolv 2>/dev/null || printf '__unset__')"
			cur_allservers="$(_ark_sqm_uci get dhcp.@dnsmasq[0].allservers 2>/dev/null || printf '__unset__')"
			_ark_sqm_uci set equipe_perf.sqm_dns_snapshot=state
			_ark_sqm_uci set "equipe_perf.sqm_dns_snapshot.saved_doh_enabled=$cur_doh"
			_ark_sqm_uci set "equipe_perf.sqm_dns_snapshot.saved_doh_running=$doh_running"
			_ark_sqm_uci set "equipe_perf.sqm_dns_snapshot.saved_dns_servers=$cur_srvs"
			_ark_sqm_uci set "equipe_perf.sqm_dns_snapshot.saved_noresolv=$cur_noresolv"
			_ark_sqm_uci set "equipe_perf.sqm_dns_snapshot.saved_allservers=$cur_allservers"
			_ark_sqm_uci set equipe_perf.sqm_dns_snapshot.ready='1'
		fi
		_ark_sqm_uci set equipe_perf.settings=performance
		_ark_sqm_uci set equipe_perf.settings.dns_doh_enabled='0'
		_ark_sqm_uci commit equipe_perf 2>/dev/null || true

		if command -v ark_sync_doh_proxy >/dev/null 2>&1; then
			ark_sync_doh_proxy "disable" >/dev/null 2>&1 || true
		fi
		if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/https-dns-proxy ]; then
			/etc/init.d/https-dns-proxy stop >/dev/null 2>&1 || true
			/etc/init.d/https-dns-proxy disable >/dev/null 2>&1 || true
		fi

		# Anycast de baixa latencia direto no dnsmasq (2 provedores distintos, allservers='0' sem rajada duplicada)
		_ark_sqm_uci delete dhcp.@dnsmasq[0].server 2>/dev/null || true
		_ark_sqm_uci add_list dhcp.@dnsmasq[0].server='1.1.1.1'
		if [ "$(_ark_sqm_uci get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)" = "ipv4_only" ]; then
			_ark_sqm_uci add_list dhcp.@dnsmasq[0].server='8.8.8.8'
		else
			_ark_sqm_uci add_list dhcp.@dnsmasq[0].server='2001:4860:4860::8888'
		fi
		_ark_sqm_uci set dhcp.@dnsmasq[0].noresolv='1'
		_ark_sqm_uci set dhcp.@dnsmasq[0].allservers='0'
		_ark_sqm_uci commit dhcp 2>/dev/null || true

		dnsmasq_restart=1
		logger -t ark-sqm "QoS/Gaming DNS bypass (opt-in) aplicado com snapshot reversivel em equipe_perf.sqm_dns_snapshot."
	fi

	if [ "$dnsmasq_restart" = "1" ] && [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ]; then
		/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
	fi
}

ark_sqm_apply_link_caps() {
	local dev="$1" gro_sz="${2:-}" gso_sz="${3:-8192}" txq="${4:-1000}"
	[ -n "$dev" ] || return 0
	case "$dev" in
		pppoe*) gro_sz="" ;;
	esac
	if ! command -v ark_hw_apply_gso_gro_caps >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	if command -v ark_hw_apply_gso_gro_caps >/dev/null 2>&1; then
		ark_hw_apply_gso_gro_caps "$dev" "$gro_sz" "$gso_sz" "$txq"
		return 0
	fi
	if [ -n "$txq" ]; then
		ip link set dev "$dev" txqueuelen "$txq" 2>/dev/null || true
	fi
	if [ -n "$gso_sz" ]; then
		ip link set dev "$dev" gso_max_size "$gso_sz" 2>/dev/null || true
		ip link set dev "$dev" gso_ipv4_max_size "$gso_sz" 2>/dev/null || true
	fi
	if [ -n "$gro_sz" ]; then
		ip link set dev "$dev" gro_max_size "$gro_sz" 2>/dev/null || true
		ip link set dev "$dev" gro_ipv4_max_size "$gro_sz" 2>/dev/null || true
	fi
	return 0
}

ark_promote_cake_mq() {
	local state_file="${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state"
	local ifb_q ndev pppoe_phys cpu_cores rps_mask
	mkdir -p "$(dirname "$state_file")" 2>/dev/null || true
	rm -f "$state_file" 2>/dev/null || true

	if [ -z "${ARK_ROOT:-}" ]; then
		if ! command -v ark_hw_compute_rps_target >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
			. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
		fi
		if command -v ark_hw_apply_rps_all >/dev/null 2>&1; then
			ark_hw_apply_rps_all
		elif command -v ark_hw_compute_rps_target >/dev/null 2>&1; then
			local _wifi_on=0 _wan_devs="" _ifd _ifn _rps_v
			cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
			ark_hw_detect_wifi_active && _wifi_on=1
			command -v ark_hw_list_wan_phys_devs >/dev/null 2>&1 && _wan_devs="$(ark_hw_list_wan_phys_devs)"
			for _ifd in /sys/class/net/*; do
				[ -d "$_ifd" ] || continue
				_ifn="${_ifd##*/}"
				[ "$_ifn" = "lo" ] && continue
				_rps_v="$(ark_hw_compute_rps_target "$_ifn" "$cpu_cores" "$_wifi_on" "$_wan_devs")"
				for ifb_q in "$_ifd"/queues/rx-*/rps_cpus; do
					[ -w "$ifb_q" ] && echo "$_rps_v" > "$ifb_q" 2>/dev/null || true
				done
			done
		else
			for ifb_q in /sys/class/net/ifb*/queues/rx-*/rps_cpus /sys/class/net/br-*/queues/rx-*/rps_cpus /sys/class/net/eth*/queues/rx-*/rps_cpus; do
				[ -w "$ifb_q" ] && echo 0 > "$ifb_q" 2>/dev/null || true
			done
		fi
		if command -v ethtool >/dev/null 2>&1; then
			for ndev in /sys/class/net/*; do
				ndev="${ndev##*/}"
				[ "$ndev" = "lo" ] && continue
				ethtool -K "$ndev" rx-gro-list off 2>/dev/null || true
			done
		fi
	fi

	if ! command -v ark_sync_packet_steering >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	command -v ark_sync_packet_steering >/dev/null 2>&1 && ark_sync_packet_steering

	if ! uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		ark_sync_sqm_gaming_dns "restore"
		ark_sync_gaming_ports_and_bql
		return 0
	fi

	ark_sync_sqm_gaming_dns

	local sec enabled qdisc iface upload download linklayer overhead mpu eq_opts iq_opts promoted=0 cores ifb_queues mlim_mq ecm_ifb_qt _ifb_mq_min
	local _prev_in_promote="${ARK_IN_SQM_PROMOTE:-0}"
	ARK_IN_SQM_PROMOTE=1
	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		enabled="$(uci -q get "sqm.$sec.enabled" || echo 0)"
		[ "$enabled" = "1" ] || continue
		iface="$(uci -q get "sqm.$sec.interface")"
		[ -n "$iface" ] || continue
		if [ -z "${ARK_ROOT:-}" ]; then
			local _sqm_dl_val _sqm_ul_val _rx_gro_sz=65536 _tx_gso_sz=8192 _ifb_gro_sz=8192
			_sqm_dl_val="$(uci -q get "sqm.$sec.download" || echo 0)"
			_sqm_ul_val="$(uci -q get "sqm.$sec.upload" || echo 0)"
			case "$_sqm_dl_val" in ''|*[!0-9]*) _sqm_dl_val=0 ;; esac
			case "$_sqm_ul_val" in ''|*[!0-9]*) _sqm_ul_val=0 ;; esac
			if [ "$_sqm_dl_val" -ge 1200000 ] 2>/dev/null; then
				_rx_gro_sz=32768
			elif [ "$_sqm_dl_val" -ge 300000 ] 2>/dev/null; then
				_rx_gro_sz=16384
			elif [ "$_sqm_dl_val" -gt 0 ] 2>/dev/null; then
				_rx_gro_sz=8192
			else
				_rx_gro_sz=65536
			fi
			if [ "$_sqm_ul_val" -ge 1200000 ] 2>/dev/null; then
				_tx_gso_sz=32768
			elif [ "$_sqm_ul_val" -ge 300000 ] 2>/dev/null; then
				_tx_gso_sz=16384
			else
				_tx_gso_sz=8192
			fi
			_ifb_gro_sz="$_rx_gro_sz"
			[ "$_sqm_dl_val" -eq 0 ] 2>/dev/null && _ifb_gro_sz=8192
			case "$iface" in
				pppoe*)
					ark_sqm_apply_link_caps "$iface" "" "$_tx_gso_sz" 128
					;;
				*)
					ark_sqm_apply_link_caps "$iface" "$_rx_gro_sz" "$_tx_gso_sz" 1000
					;;
			esac
			ark_sqm_apply_link_caps "ifb4${iface}" "$_ifb_gro_sz" "$_ifb_gro_sz" 1000
		fi
		qdisc="$(uci -q get "sqm.$sec.qdisc" || echo cake)"
		[ "$qdisc" = "cake" ] || [ "$qdisc" = "cake_mq" ] || continue
		if [ -z "${ARK_ROOT:-}" ] && command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
			ecm_ifb_qt="cake"
			tc qdisc show dev "ifb4${iface}" 2>/dev/null | grep -q "cake_mq" && ecm_ifb_qt="cake_mq"
			tc qdisc change dev "$iface" root cake no-split-gso 2>/dev/null || true
			tc qdisc change dev "ifb4${iface}" root "$ecm_ifb_qt" no-split-gso 2>/dev/null || true
		fi
		ark_apply_ingress_voice_tin_filters "$iface" || { ARK_IN_SQM_PROMOTE="$_prev_in_promote"; return 1; }
		ark_has_cake_mq || continue

		upload="$(uci -q get "sqm.$sec.upload" || echo 0)"
		case "$upload" in ''|*[!0-9]*) upload=0 ;; esac
		download="$(uci -q get "sqm.$sec.download" || echo 0)"
		case "$download" in ''|*[!0-9]*) download=0 ;; esac

		local lla_opts
		linklayer="$(uci -q get "sqm.$sec.linklayer" || echo ethernet)"
		eq_opts="$(uci -q get "sqm.$sec.eqdisc_opts")"
		iq_opts="$(uci -q get "sqm.$sec.iqdisc_opts")"
		if [ "$linklayer" = "none" ] || [ -z "$linklayer" ]; then
			lla_opts="raw"
		elif [ "$linklayer" = "atm" ]; then
			overhead="$(uci -q get "sqm.$sec.overhead" || echo 44)"
			lla_opts="atm overhead $overhead"
		else
			overhead="$(uci -q get "sqm.$sec.overhead" || echo 18)"
			mpu="$(uci -q get "sqm.$sec.tcMPU" || uci -q get "sqm.$sec.mpu" || echo 64)"
			lla_opts="$linklayer overhead $overhead mpu $mpu"
		fi

		# Bloco 1 (Egress $iface): promover apenas NICs fisicas multi-fila elegiveis (exclui PPPoE/IFB/VLAN/DSA e SoCs QDMA como mtk_soc_eth)
		if [ "$upload" -gt 0 ] && ark_qos_egress_mq_eligible "$iface" "$sec"; then
			if [ -n "${ARK_ROOT:-}" ]; then
				printf '%s\n' "$iface" >> "$state_file"
				promoted=$((promoted + 1))
			else
				# shellcheck disable=SC2086
				if tc qdisc replace dev "$iface" root cake_mq bandwidth "${upload}kbit" $lla_opts $eq_opts 2>/dev/null; then
					printf '%s\n' "$iface" >> "$state_file"
					promoted=$((promoted + 1))
				fi
			fi
		elif [ "$upload" -gt 0 ] && [ "$qdisc" = "cake" ] && [ -z "${ARK_ROOT:-}" ] && tc qdisc show dev "$iface" 2>/dev/null | grep -q '^qdisc cake_mq '; then
			# Autocura Egress: rebaixa cake_mq residual em interfaces virtuais/DSA/SoCs bloqueados
			# shellcheck disable=SC2086
			tc qdisc replace dev "$iface" root cake bandwidth "${upload}kbit" $lla_opts $eq_opts 2>/dev/null || \
				ark_sqm_restart_with_accel >/dev/null 2>&1 || true
		fi

		# Bloco 2 (Ingress ifb4$iface): desativado por padrao (0) em todas as arquiteturas para evitar lock contention e
		# quebra de dual-dsthost em IFB virtual; mantem opt-in explicito via sqm.<sec>.ark_ifb_mq_min_kbps > 0.
		cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || true)"
		case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
		[ "$cores" -ge 1 ] 2>/dev/null || cores=1
		_ifb_mq_min="$(ark_sqm_ifb_cake_mq_min_kbps "$sec")"
		if [ "$_ifb_mq_min" -gt 0 ] 2>/dev/null && [ "$download" -ge "$_ifb_mq_min" ] && [ "$cores" -ge 2 ]; then
			if [ -n "${ARK_ROOT:-}" ]; then
				if [ -d "${ARK_ROOT}/sys/class/net/ifb4${iface}/queues/tx-1" ]; then
					printf 'ifb4%s\n' "$iface" >> "$state_file"
					promoted=$((promoted + 1))
				fi
			elif [ -d "/sys/class/net/$iface" ]; then
				ifb_queues="$cores"
				if [ "$ifb_queues" -gt 8 ]; then
					if [ -r /sys/devices/system/cpu/cpu0/cache/index3/shared_cpu_list ]; then
						local _ccd0_q=0 _c _sib
						for _c in $(awk -F',' '{for(i=1;i<=NF;i++){if($i~/-/){split($i,a,"-");for(k=a[1]+0;k<=a[2]+0;k++)print k}else print $i+0}}' /sys/devices/system/cpu/cpu0/cache/index3/shared_cpu_list 2>/dev/null); do
							_sib="/sys/devices/system/cpu/cpu${_c}/topology/thread_siblings_list"
							if [ -r "$_sib" ]; then
								[ "$_c" -eq "$(awk -F'[-,]' '{print $1+0; exit}' "$_sib" 2>/dev/null || echo -1)" ] 2>/dev/null && _ccd0_q=$((_ccd0_q + 1))
							else
								_ccd0_q=$((_ccd0_q + 1))
							fi
						done
						[ "$_ccd0_q" -ge 4 ] && ifb_queues="$_ccd0_q"
					fi
					[ "$ifb_queues" -gt 8 ] && ifb_queues=8
					[ "$ifb_queues" -lt 4 ] && ifb_queues=4
				fi

				local _ifb_ok=1
				if [ ! -d "/sys/class/net/ifb4${iface}/queues/tx-1" ]; then
					tc filter del dev "$iface" parent ffff: pref 10 2>/dev/null || true
					ip link set dev "ifb4${iface}" down 2>/dev/null || true
					ip link del dev "ifb4${iface}" 2>/dev/null || true
					if ip link add name "ifb4${iface}" numtxqueues "$ifb_queues" numrxqueues "$ifb_queues" type ifb 2>/dev/null && \
					   ip link set dev "ifb4${iface}" up 2>/dev/null; then
						ark_sqm_apply_link_caps "ifb4${iface}" "${_ifb_gro_sz:-8192}" "${_ifb_gro_sz:-8192}" 1000
						command -v ethtool >/dev/null 2>&1 && ethtool -K "ifb4${iface}" rx-gro-list off 2>/dev/null || true
						tc qdisc show dev "$iface" 2>/dev/null | grep -q "qdisc ingress" || tc qdisc add dev "$iface" handle ffff: ingress 2>/dev/null || true
						tc filter add dev "$iface" parent ffff: protocol all prio 10 u32 \
							match u32 0 0 flowid 1:1 action mirred egress redirect dev "ifb4${iface}" 2>/dev/null || _ifb_ok=0
					else
						_ifb_ok=0
					fi
				fi

				if [ "$_ifb_ok" = "1" ] && [ -d "/sys/class/net/ifb4${iface}/queues/tx-1" ]; then
					mlim_mq="$(ark_cake_memlimit 2>/dev/null || echo 16M)"
					if printf '%s' "$iq_opts" | grep -q 'memlimit'; then
						iq_opts="$(printf '%s' "$iq_opts" | sed "s/memlimit [0-9][0-9]*[kKmMgGbB]*/memlimit $mlim_mq/g")"
					else
						iq_opts="${iq_opts:+$iq_opts }memlimit $mlim_mq"
					fi
					# shellcheck disable=SC2086
					if tc qdisc replace dev "ifb4${iface}" root cake_mq bandwidth "${download}kbit" $lla_opts $iq_opts 2>/dev/null; then
						ark_apply_ingress_voice_tin_filters "$iface" || true
						command -v ark_hw_apply_xps_all >/dev/null 2>&1 && ark_hw_apply_xps_all
						printf 'ifb4%s\n' "$iface" >> "$state_file"
						promoted=$((promoted + 1))
					else
						ark_sqm_restart_with_accel >/dev/null 2>&1 || true
					fi
				else
					ark_sqm_restart_with_accel >/dev/null 2>&1 || true
				fi
			fi
		elif [ "$download" -gt 0 ] && [ -z "${ARK_ROOT:-}" ] && \
		     { [ "$_ifb_mq_min" -eq 0 ] 2>/dev/null || [ "$download" -lt "$_ifb_mq_min" ] 2>/dev/null; } && \
		     { [ -d "/sys/class/net/ifb4${iface}/queues/tx-1" ] || tc qdisc show dev "ifb4${iface}" 2>/dev/null | grep -q '^qdisc cake_mq '; }; then
			# Autocura: se a interface IFB ainda estiver multi-fila ou com cake_mq ativo, recriar mono-fila com cake unico
			tc filter del dev "$iface" parent ffff: pref 10 2>/dev/null || true
			ip link set dev "ifb4${iface}" down 2>/dev/null || true
			ip link del dev "ifb4${iface}" 2>/dev/null || true
			ark_sqm_restart_with_accel >/dev/null 2>&1 || true
		fi
	done
	ARK_IN_SQM_PROMOTE="$_prev_in_promote"
	ark_sync_gaming_ports_and_bql
	command -v ark_sync_hybrid_wifi_cake_rate >/dev/null 2>&1 && ark_sync_hybrid_wifi_cake_rate
	return 0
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
						for bql_f in "${ARK_ROOT:-}/sys/class/net/eth0"/queues/tx-*/byte_queue_limits/limit_max; do
							[ -w "$bql_f" ] && echo 262144 > "$bql_f" 2>/dev/null || true
						done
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
						sysctl -w net.core.dev_weight=256 net.core.netdev_budget=1200 >/dev/null 2>&1 || true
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

ark_get_sqm_engine() {
	local eng
	eng="$(uci -q get equipe_dashboard.settings.sqm_engine 2>/dev/null || echo '')"
	if [ "$eng" = "hfsc_fq_codel" ] || [ "$eng" = "cake" ]; then
		printf '%s' "$eng"
		return 0
	fi
	if uci -q show sqm 2>/dev/null | grep -qE "\.(ark_engine='hfsc_fq_codel'|script='ark_hfsc_fqcodel\.qos')"; then
		printf 'hfsc_fq_codel'
		return 0
	fi
	printf 'cake'
}

ark_apply_sqm_engine_to_section() {
	local sec="$1"
	local eng="${2:-cake}"
	[ -n "$sec" ] || return 0
	if [ "$eng" = "hfsc_fq_codel" ]; then
		uci -q set "sqm.$sec.ark_engine=hfsc_fq_codel"
		uci -q set "sqm.$sec.qdisc=fq_codel"
		uci -q set "sqm.$sec.script=ark_hfsc_fqcodel.qos"
	else
		uci -q set "sqm.$sec.ark_engine=cake"
		uci -q set "sqm.$sec.qdisc=cake"
		uci -q set "sqm.$sec.script=layer_cake.qos"
	fi
}

get_system_hardware_sqm_audit() {
	local cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	[ "$cpu_cores" -ge 1 ] 2>/dev/null || cpu_cores=1
	local cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
	local is_mips=0
	case "$cpu_arch" in
		mips*) is_mips=1 ;;
	esac
	local is_low_end_mips=0
	local suggested_cut_off_mbps=850
	if [ "$is_mips" -eq 1 ] && [ "$cpu_cores" -le 1 ]; then
		is_low_end_mips=1
		suggested_cut_off_mbps=100
	elif [ "$is_mips" -eq 1 ]; then
		suggested_cut_off_mbps=250
	elif [ "$cpu_cores" -le 2 ]; then
		suggested_cut_off_mbps=350
	fi

	local fastpath_active="false"
	if [ "$(uci -q get firewall.@defaults[0].flow_offloading || echo 0)" = "1" ]; then
		fastpath_active="true"
	fi

	local hw_flowoffload_capable=0 _ppe_dir
	if [ -d /sys/kernel/debug/ppe0 ] || [ -d /sys/kernel/debug/ppe1 ] || [ -f /sys/kernel/debug/ppe/offload_stats ]; then
		hw_flowoffload_capable=1
	else
		for _ppe_dir in /sys/devices/platform/soc/*ppe*; do
			if [ -d "$_ppe_dir" ]; then
				hw_flowoffload_capable=1
				break
			fi
		done
	fi

	local hw_flowoffload_active=0
	if [ "$(uci -q get firewall.@defaults[0].flow_offloading_hw || echo 0)" = "1" ]; then
		hw_flowoffload_active=1
	fi

	local cpu_model="$(awk -F': ' '/model name|machine|Hardware|Processor/{print $2; exit}' /proc/cpuinfo 2>/dev/null || echo '')"
	[ -n "$cpu_model" ] || cpu_model="$(cat /proc/device-tree/model 2>/dev/null | tr -d '\0' || cat /tmp/sysinfo/model 2>/dev/null || echo 'MIPS Processor')"
	local cake_memlimit="$(ark_cake_memlimit)"
	local waveform_aplus=1
	if [ "$(uci -q get equipe_dashboard.settings.waveform_aplus_mode)" = "0" ]; then
		waveform_aplus=0
	elif uci -q show sqm 2>/dev/null | grep -q "\.waveform_aplus='0'"; then
		waveform_aplus=0
	fi

	local cake_mq_capable=0
	ark_has_cake_mq && cake_mq_capable=1
	local cake_mq_active=0
	if [ -s "${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state" ]; then
		cake_mq_active=1
	fi
	local auto_dscp_active=0
	ark_has_auto_dscp && auto_dscp_active=1
	local ctinfo_capable=0
	ark_has_ctinfo && ctinfo_capable=1
	local l4s_active=0
	ark_has_l4s_dscp && l4s_active=1
	local autorate_enabled=0
	[ "$(uci -q get equipe_dashboard.settings.sqm_autorate 2>/dev/null || echo 0)" = "1" ] && autorate_enabled=1
	local sqm_engine="$(ark_get_sqm_engine)"
	local gaming_ports_enabled=0
	ark_is_gaming_ports_enabled && gaming_ports_enabled=1
	local gaming_ports_active=0
	if [ -s "${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state" ]; then
		gaming_ports_active=1
	fi
	if ! command -v ark_is_packet_steering_enabled >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	local packet_steering_enabled=0
	command -v ark_is_packet_steering_enabled >/dev/null 2>&1 && ark_is_packet_steering_enabled && packet_steering_enabled=1
	local packet_steering_active=0 _rps_f _rps_v _rps_seen=0
	if [ "$cpu_cores" -gt 1 ]; then
		if [ "$(uci -q get network.globals.packet_steering 2>/dev/null || echo 0)" = "1" ]; then
			packet_steering_active=1
		elif [ -x "${ARK_ROOT:-}/etc/init.d/ark-hardware-tune" ] || [ -x /etc/init.d/ark-hardware-tune ]; then
			for _rps_f in "${ARK_ROOT:-}"/sys/class/net/*/queues/rx-*/rps_cpus; do
				[ -r "$_rps_f" ] || continue
				_rps_seen=1
				read -r _rps_v < "$_rps_f" 2>/dev/null || continue
				case "$_rps_v" in
					*[1-9a-fA-F]*) packet_steering_active=1; break ;;
				esac
			done
			if [ "$packet_steering_active" = "0" ] && [ "$_rps_seen" = "0" ] && [ -n "${ARK_ROOT:-}" ] && [ "$packet_steering_enabled" = "1" ]; then
				packet_steering_active=1
			fi
		fi
	fi
	local bql_tuned=0
	if [ -s "${ARK_ROOT:-}/tmp/ark_sqm_bql.state" ]; then
		bql_tuned=1
	fi
	local ipv6_mode="$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo 'dual_stack')"
	local cake_ingress_mode="$(ark_get_cake_ingress_mode wan1)"
	local cake_ingress_cutoff_kbps="$(ark_sqm_ingress_diffserv_cutoff_kbps wan1)"
	case "$cake_ingress_cutoff_kbps" in ''|*[!0-9]*) cake_ingress_cutoff_kbps=330000 ;; esac
	local cake_ingress_cutoff_mbps=$(( cake_ingress_cutoff_kbps / 1000 ))
	local hybrid_cutoff_kbps=0 hybrid_cutoff_mbps=0
	if command -v ark_sqm_hybrid_cutoff_kbps >/dev/null 2>&1; then
		hybrid_cutoff_kbps="$(ark_sqm_hybrid_cutoff_kbps 2>/dev/null || echo 0)"
	fi
	case "$hybrid_cutoff_kbps" in ''|*[!0-9]*) hybrid_cutoff_kbps=0 ;; esac
	hybrid_cutoff_mbps=$(( hybrid_cutoff_kbps / 1000 ))

	local primary_wan="wan" _w_cand
	if [ "$(uci -q get network.wan 2>/dev/null || true)" != "interface" ]; then
		for _w_cand in $(active_wan_networks 2>/dev/null); do
			primary_wan="$_w_cand"
			break
		done
	fi
	local wan_media tunnel_type shape_dev cpu_cake_ceiling_kbps hybrid_raw hybrid_flow_offload hybrid_wifi_mode hybrid_wifi_dl_kbps upload_only_recommended=0
	local max_plan_dl=0 _chk_w _chk_s _chk_pdl _chk_sdl docsis_lld_compat=0 sqm_local_low_rtt=0
	wan_media="$(_ark_sqm_wan_media "$primary_wan")"
	tunnel_type="none"
	if command -v ark_wan_detect_tunnel >/dev/null 2>&1; then
		tunnel_type="$(ark_wan_detect_tunnel "$primary_wan" 2>/dev/null || printf 'none')"
	fi
	shape_dev="$(sqm_device_for_network "$primary_wan" 2>/dev/null || uci -q get "network.${primary_wan}.device" 2>/dev/null || printf '%s' "$primary_wan")"
	cpu_cake_ceiling_kbps="$(ark_sqm_cpu_cake_ceiling_kbps)"
	case "$cpu_cake_ceiling_kbps" in ''|*[!0-9]*) cpu_cake_ceiling_kbps=550000 ;; esac
	hybrid_raw="$(uci -q get equipe_perf.settings.hybrid_flow_offload 2>/dev/null || true)"
	if [ -z "$hybrid_raw" ]; then
		ark_kernel_caps_load 2>/dev/null || true
		[ "${ARK_KCAP_SFO_POST_IFB:-0}" = "1" ] && hybrid_raw="auto" || hybrid_raw="0"
	fi
	case "$hybrid_raw" in
		1|auto) hybrid_flow_offload="auto" ;;
		2|force) hybrid_flow_offload="force" ;;
		*) hybrid_flow_offload="0" ;;
	esac
	hybrid_wifi_mode="$(uci -q get equipe_perf.settings.hybrid_wifi_mode 2>/dev/null || echo fast)"
	[ "$hybrid_wifi_mode" = "sqm" ] || hybrid_wifi_mode="fast"
	hybrid_wifi_dl_kbps="$(uci -q get equipe_perf.settings.hybrid_wifi_dl_kbps 2>/dev/null || echo 0)"
	case "$hybrid_wifi_dl_kbps" in ''|*[!0-9]*) hybrid_wifi_dl_kbps=0 ;; esac
	for _chk_w in $(active_wan_networks 2>/dev/null); do
		_chk_pdl="$(uci -q get "network.${_chk_w}.ark_plan_dl_kbps" 2>/dev/null || echo 0)"
		case "$_chk_pdl" in ''|*[!0-9]*) _chk_pdl=0 ;; esac
		[ "$_chk_pdl" -gt "$max_plan_dl" ] 2>/dev/null && max_plan_dl="$_chk_pdl"
		_chk_s="$(sqm_section_for_network "$_chk_w" 2>/dev/null || true)"
		if [ -n "$_chk_s" ]; then
			_chk_sdl="$(uci -q get "sqm.${_chk_s}.download" 2>/dev/null || echo 0)"
			case "$_chk_sdl" in ''|*[!0-9]*) _chk_sdl=0 ;; esac
			[ "$_chk_sdl" -gt "$max_plan_dl" ] 2>/dev/null && max_plan_dl="$_chk_sdl"
		fi
	done
	if [ "$max_plan_dl" -gt "$cpu_cake_ceiling_kbps" ] 2>/dev/null; then
		upload_only_recommended=1
	fi
	[ "$(uci -q get equipe_dashboard.main.docsis_lld_compat 2>/dev/null || uci -q get equipe_dashboard.settings.docsis_lld_compat 2>/dev/null || echo 0)" = "1" ] && docsis_lld_compat=1
	[ "$(uci -q get equipe_dashboard.main.sqm_local_low_rtt 2>/dev/null || uci -q get equipe_dashboard.settings.sqm_local_low_rtt 2>/dev/null || echo 0)" = "1" ] && sqm_local_low_rtt=1
	local k_custom=0 k_accel="auto" k_sfo=0 k_cmq=0 k_mtk_tx=0 k_prof="stock"
	if command -v ark_kernel_caps_load >/dev/null 2>&1; then
		ark_kernel_caps_load
		k_custom="${ARK_KCAP_RAW_CUSTOM:-0}"
		k_accel="${ARK_KCAP_ACCEL_MODE:-auto}"
		k_sfo="${ARK_KCAP_SFO_POST_IFB:-0}"
		k_cmq="${ARK_KCAP_CAKE_MQ_SAFE:-0}"
		k_mtk_tx="${ARK_KCAP_MTK_WAN_TX_MQ:-0}"
		k_prof="${ARK_KCAP_PROFILE:-stock}"
	fi

	printf '{"is_low_end_mips":%s,"cpu_arch":"%s","cpu_cores":%d,"cpu_model":"%s","suggested_cut_off_mbps":%d,"fastpath_active":%s,"hw_flowoffload_capable":%s,"hw_flowoffload_active":%s,"cake_memlimit":"%s","waveform_aplus_mode":%s,"cake_mq_capable":%s,"cake_mq_active":%s,"auto_dscp_active":%s,"ctinfo_capable":%s,"l4s_active":%s,"autorate_enabled":%s,"sqm_engine":"%s","cake_ingress_mode":"%s","cake_ingress_cutoff_mbps":%d,"hybrid_cutoff_mbps":%d,"gaming_ports_enabled":%s,"gaming_ports_active":%s,"packet_steering_enabled":%s,"packet_steering_active":%s,"bql_tuned":%s,"ipv6_mode":"%s","ark_wan_media":"%s","tunnel_type":"%s","shape_dev":"%s","cpu_cake_ceiling_kbps":%d,"hybrid_flow_offload":"%s","hybrid_wifi_mode":"%s","hybrid_wifi_dl_kbps":%d,"upload_only_recommended":%s,"docsis_lld_compat":%s,"sqm_local_low_rtt":%s,"ark_kernel_custom":%s,"ark_kernel_accel":"%s","ark_kernel_sfo_post_ifb":%s,"ark_kernel_cake_mq_safe":%s,"ark_kernel_mtk_wan_tx_mq":%s,"ark_kernel_profile":"%s"}\n' \
		"$(bool "$is_low_end_mips")" "$cpu_arch" "$cpu_cores" "$(json_escape "$cpu_model")" "$suggested_cut_off_mbps" "$fastpath_active" "$(bool "$hw_flowoffload_capable")" "$(bool "$hw_flowoffload_active")" "$cake_memlimit" "$(bool "$waveform_aplus")" "$(bool "$cake_mq_capable")" "$(bool "$cake_mq_active")" "$(bool "$auto_dscp_active")" "$(bool "$ctinfo_capable")" "$(bool "$l4s_active")" "$(bool "$autorate_enabled")" "$sqm_engine" "$(json_escape "$cake_ingress_mode")" "$cake_ingress_cutoff_mbps" "$hybrid_cutoff_mbps" "$(bool "$gaming_ports_enabled")" "$(bool "$gaming_ports_active")" "$(bool "$packet_steering_enabled")" "$(bool "$packet_steering_active")" "$(bool "$bql_tuned")" "$(json_escape "$ipv6_mode")" "$(json_escape "$wan_media")" "$(json_escape "$tunnel_type")" "$(json_escape "$shape_dev")" "$cpu_cake_ceiling_kbps" "$(json_escape "$hybrid_flow_offload")" "$(json_escape "$hybrid_wifi_mode")" "$hybrid_wifi_dl_kbps" "$(bool "$upload_only_recommended")" "$(bool "$docsis_lld_compat")" "$(bool "$sqm_local_low_rtt")" "$(bool "$k_custom")" "$(json_escape "$k_accel")" "$(bool "$k_sfo")" "$(bool "$k_cmq")" "$(bool "$k_mtk_tx")" "$(json_escape "$k_prof")"
}

sqm_apply_upload_only() {
	local s saved_sec wan_dev
	if ark_is_satellite_or_ap; then
		echo "O controle de Bufferbloat (SQM/CAKE) é exclusivo do Roteador Mestre (Gateway). Desativado em modo Ponto de Acesso (AP)." >&2
		exit 2
	fi
	local wan="${1:-wan}"
	local up_kbps="${2:-0}"
	[ -n "$up_kbps" ] && [ "$up_kbps" -gt 0 ] 2>/dev/null || { echo 'Velocidade de upload invalida' >&2; exit 2; }
	saved_sec="$(sqm_section_for_network "$wan" 2>/dev/null || echo '')"
	wan_dev="$(sqm_device_for_network "$wan" 2>/dev/null || echo "$wan")"
	local sec="$saved_sec"
	if [ -z "$sec" ]; then
		for s in $(uci -q show sqm | grep '=queue' | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get "sqm.$s.interface")" = "$wan_dev" ] || [ "$(uci -q get "sqm.$s.interface")" = "$wan" ]; then
				sec="$s"
				break
			fi
		done
	fi
	[ -n "$sec" ] || sec="wan1"
	uci -q get "sqm.$sec" >/dev/null 2>&1 || uci -q set "sqm.$sec=queue"
	uci -q set "sqm.$sec.download=0"
	uci -q set "sqm.$sec.upload=$up_kbps"
	uci -q set "sqm.$sec.ark_dl_unlimited=1"
	ensure_sqm_section "$sec" "$wan_dev"
	uci -q set "sqm.$sec.enabled=1"
	uci commit sqm || return 1
	ark_sqm_sync_feature_state 1 || return 1
	"${ARK_ROOT:-}/etc/init.d/sqm" enable >/dev/null 2>&1 || return 1
	ark_sqm_restart_checked >/dev/null 2>&1 || return 1
	sync_sqm_flow_offload || return 1
	ark_promote_cake_mq
	echo 'ok'
}

ensure_qos_equipe() {
	local qos_cfg="${ARK_ROOT:-}/etc/config/qos_equipe"
	[ -f "$qos_cfg" ] && return 0
	mkdir -p "$(dirname "$qos_cfg")" 2>/dev/null || true
	{
		echo "config guest_limit 'guest'"
		echo "	option enabled '1'"
		echo "	option upload_kbps '1500'"
		echo "	option download_kbps '0'"
	} >"$qos_cfg"
}

_ark_sqm_media_norm_fallback() {
	local raw
	raw="$(printf '%s' "${1:-}" | tr 'A-Z' 'a-z' | tr -d ' \t\r\n')"
	if command -v ark_wan_media_normalize >/dev/null 2>&1; then
		ark_wan_media_normalize "$raw"
		return 0
	fi
	case "$raw" in
		ftth_pon|xpon_bridge|xpon_vlan|ftth|fiber) printf 'ftth_pon' ;;
		docsis|dhcp_cable|cable|hfc) printf 'docsis' ;;
		vdsl_ptm|vdsl|vdsl2|gfast|ptm) printf 'vdsl_ptm' ;;
		adsl_atm|adsl|adsl2|atm) printf 'adsl_atm' ;;
		starlink_leo|mobile_starlink|starlink) printf 'starlink_leo' ;;
		lte_5g_fwa|lte|5g|4g|cellular|fwa|mobile) printf 'lte_5g_fwa' ;;
		wisp_radio|wisp|radio) printf 'wisp_radio' ;;
		ethernet_direct|ethernet|direct) printf 'ethernet_direct' ;;
		*) printf 'auto' ;;
	esac
}

_ark_sqm_wan_media() {
	local net_sec="${1:-wan}" val="" preset=""
	case "$net_sec" in wan1) net_sec="wan" ;; esac
	if command -v ark_wan_get_media >/dev/null 2>&1; then
		val="$(ark_wan_get_media "$net_sec" 2>/dev/null || printf 'auto')"
		[ -n "$val" ] && { printf '%s' "$val"; return 0; }
	fi
	val="$(uci -q get "network.$net_sec.ark_wan_media" 2>/dev/null || echo '')"
	if [ -n "$val" ]; then
		_ark_sqm_media_norm_fallback "$val"
		return 0
	fi
	if [ "$(uci -q get "equipe_dashboard.main.starlink_mode" 2>/dev/null || echo 0)" = "1" ] || \
	   [ "$(uci -q get "equipe_dashboard.settings.starlink_mode" 2>/dev/null || echo 0)" = "1" ] || \
	   [ "$(uci -q get "starlink_telemetry.global.enabled" 2>/dev/null || echo 0)" = "1" ]; then
		printf 'starlink_leo'
		return 0
	fi
	preset="$(uci -q get "equipe_dashboard.wan_profiles.$net_sec" 2>/dev/null || uci -q get "equipe_dashboard.${net_sec}.preset" 2>/dev/null || uci -q get "equipe_dashboard.main.wan_profile" 2>/dev/null || echo '')"
	if [ -n "$preset" ]; then
		_ark_sqm_media_norm_fallback "$preset"
		return 0
	fi
	printf 'auto'
}

_ark_sqm_wan_framing() {
	local net_sec="${1:-wan}" media proto dev vlan_add=0 ov=18 ll="ethernet" mpu=64 kw="none" encaps=""
	case "$net_sec" in wan1) net_sec="wan" ;; esac
	if command -v ark_wan_recommended_framing >/dev/null 2>&1; then
		ark_wan_recommended_framing "$net_sec"
		return 0
	fi
	media="$(_ark_sqm_wan_media "$net_sec")"
	proto="$(uci -q get "network.$net_sec.proto" 2>/dev/null || echo '')"
	dev="$(uci -q get "network.$net_sec.device" 2>/dev/null || uci -q get "network.$net_sec.ifname" 2>/dev/null || echo '')"
	case "$dev" in
		*.*.*) vlan_add=8 ;;
		*.*) vlan_add=4 ;;
	esac
	case "$media" in
		docsis)
			ll="ethernet"; ov=$((18 + vlan_add)); mpu=64; kw="none"
			[ "$proto" = "pppoe" ] && ov=$((ov + 8))
			;;
		ftth_pon)
			ll="ethernet"; mpu=84; kw="none"
			if [ "$proto" = "pppoe" ]; then
				ov=$((44 + vlan_add))
			else
				ov=$((38 + vlan_add))
			fi
			;;
		vdsl_ptm)
			ll="ethernet"; mpu=64; kw="ptm"
			if [ "$proto" = "pppoe" ]; then
				ov=$((30 + vlan_add))
			else
				ov=$((22 + vlan_add))
			fi
			;;
		adsl_atm)
			ll="atm"; mpu=0; kw="none"
			if [ "$proto" = "pppoa" ]; then
				encaps="$(uci -q get "network.$net_sec.encaps" 2>/dev/null || echo 'vc')"
				case "$encaps" in llc*) ov=14 ;; *) ov=10 ;; esac
			elif [ "$proto" = "pppoe" ]; then
				ov=44
			else
				ov=32
			fi
			;;
		starlink_leo|lte_5g_fwa|wisp_radio)
			ll="ethernet"; ov=$((18 + vlan_add)); mpu=64; kw="none"
			[ "$proto" = "pppoe" ] && ov=$((ov + 8))
			;;
		ethernet_direct)
			ll="ethernet"; ov=$((38 + vlan_add)); mpu=84; kw="none"
			[ "$proto" = "pppoe" ] && ov=$((ov + 8))
			;;
		*)
			ll="ethernet"; kw="none"
			if [ "$proto" = "pppoe" ]; then
				ov=$((44 + vlan_add)); mpu=84
			else
				ov=$((18 + vlan_add)); mpu=64
			fi
			;;
	esac
	printf '%s %s %s %s\n' "$ll" "$ov" "$mpu" "$kw"
}

ark_sqm_cpu_cake_ceiling_kbps() {
	local arch cores=1 cpu_part=""
	arch="${ARK_TEST_ARCH:-$(uname -m 2>/dev/null || echo unknown)}"
	case "$arch" in
		x86_64|amd64) printf '2500000'; return 0 ;;
	esac
	if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || true)"
		cpu_part="$(awk -F': ' '/^CPU part[[:space:]]*:/ {print tolower($2); exit}' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null | tr -d ' \t\r' || true)"
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
	if [ "$cores" -ge 8 ] 2>/dev/null; then
		printf '2500000'
		return 0
	fi
	case "$arch" in
		mips*)
			if [ "$cores" -le 1 ] 2>/dev/null; then printf '80000'; else printf '180000'; fi
			;;
		aarch64|arm64)
			if [ "$cores" -le 2 ] 2>/dev/null; then
				printf '250000'
			else
				case "$cpu_part" in
					0xd07|0xd08|0xd09|0xd0a|0xd0b|0xd0d|0xd4*) printf '900000' ;;
					*) printf '550000' ;;
				esac
			fi
			;;
		arm*)
			if [ "$cores" -le 1 ] 2>/dev/null; then printf '100000'
			elif [ "$cores" -le 2 ] 2>/dev/null; then printf '220000'
			else printf '300000'
			fi
			;;
		*)
			printf '550000'
			;;
	esac
}

ark_sqm_gso_opt() {
	local dir_kbps="${1:-0}"
	if command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
		printf 'no-split-gso'
		return 0
	fi
	case "$dir_kbps" in ''|*[!0-9]*) dir_kbps=0 ;; esac
	if [ "$dir_kbps" -ge 150000 ] 2>/dev/null; then
		printf 'no-split-gso'
	else
		printf 'split-gso'
	fi
}

ark_sqm_egress_wash_opt() {
	local net_sec="${1:-wan}" media lld
	case "$net_sec" in wan1) net_sec="wan" ;; esac
	media="$(_ark_sqm_wan_media "$net_sec")"
	lld="$(uci -q get equipe_dashboard.main.docsis_lld_compat 2>/dev/null || uci -q get equipe_dashboard.settings.docsis_lld_compat 2>/dev/null || echo 0)"
	if [ "$media" = "docsis" ] && [ "$lld" = "1" ]; then
		printf 'nowash'
	else
		printf 'wash'
	fi
}

ark_sqm_ack_filter_opt() {
	local down_kbps="${1:-0}"
	local up_kbps="${2:-0}"
	local net_sec="${3:-wan}"
	local media
	case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	case "$up_kbps" in ''|*[!0-9]*) up_kbps=0 ;; esac
	media="$(_ark_sqm_wan_media "$net_sec")"
	if [ "$up_kbps" -gt 0 ] 2>/dev/null; then
		case "$media" in
			docsis|adsl_atm|vdsl_ptm)
				if [ "$down_kbps" -ge $((up_kbps * 4)) ] 2>/dev/null; then
					printf 'ack-filter'
					return 0
				fi
				;;
		esac
		if [ "$down_kbps" -ge $((up_kbps * 5)) ] 2>/dev/null; then
			printf 'ack-filter'
			return 0
		fi
	fi
	printf 'no-ack-filter'
}

ark_sqm_ingress_rtt_opt() {
	local arg1="${1:-}" arg2="${2:-}" net_sec="wan" down_kbps="0" sqm_sec media local_low_rtt
	case "$arg1" in
		'' ) net_sec="wan"; down_kbps="0" ;;
		*[!0-9]*) net_sec="$arg1"; down_kbps="${arg2:-0}" ;;
		*) down_kbps="$arg1"; net_sec="${arg2:-wan}" ;;
	esac
	case "$net_sec" in wan1) net_sec="wan" ;; esac
	case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	if [ "$down_kbps" -eq 0 ]; then
		sqm_sec="$(sqm_section_for_network "$net_sec" 2>/dev/null || printf '%s' "$net_sec")"
		down_kbps="$(uci -q get "sqm.$sqm_sec.download" 2>/dev/null || uci -q get "sqm.$net_sec.download" 2>/dev/null || uci -q get "sqm.wan1.download" 2>/dev/null || echo 0)"
		case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	fi
	media="$(_ark_sqm_wan_media "$net_sec")"
	local_low_rtt="$(uci -q get equipe_dashboard.main.sqm_local_low_rtt 2>/dev/null || uci -q get equipe_dashboard.settings.sqm_local_low_rtt 2>/dev/null || echo 0)"
	case "$media" in
		starlink_leo|lte_5g_fwa)
			printf 'rtt 150ms'
			;;
		ftth_pon|ethernet_direct)
			if [ "$down_kbps" -gt 500000 ] 2>/dev/null && [ "$local_low_rtt" = "1" ]; then
				printf 'rtt 30ms'
			else
				printf 'rtt 100ms'
			fi
			;;
		*)
			printf 'rtt 100ms'
			;;
	esac
}

ark_sqm_ingress_mode_opt() {
	local arg1="${1:-}" arg2="${2:-}" net_sec="wan" down_kbps="0" sqm_sec media local_low_rtt
	case "$arg1" in
		'' ) net_sec="wan"; down_kbps="0" ;;
		*[!0-9]*) net_sec="$arg1"; down_kbps="${arg2:-0}" ;;
		*) down_kbps="$arg1"; net_sec="${arg2:-wan}" ;;
	esac
	case "$net_sec" in wan1) net_sec="wan" ;; esac
	case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	if [ "$down_kbps" -eq 0 ]; then
		sqm_sec="$(sqm_section_for_network "$net_sec" 2>/dev/null || printf '%s' "$net_sec")"
		down_kbps="$(uci -q get "sqm.$sqm_sec.download" 2>/dev/null || uci -q get "sqm.$net_sec.download" 2>/dev/null || uci -q get "sqm.wan1.download" 2>/dev/null || echo 0)"
		case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	fi
	media="$(_ark_sqm_wan_media "$net_sec")"
	local_low_rtt="$(uci -q get equipe_dashboard.main.sqm_local_low_rtt 2>/dev/null || uci -q get equipe_dashboard.settings.sqm_local_low_rtt 2>/dev/null || echo 0)"
	case "$media" in
		ftth_pon|ethernet_direct)
			if [ "$down_kbps" -gt 500000 ] 2>/dev/null && [ "$local_low_rtt" = "1" ]; then
				printf ''
			else
				printf 'ingress'
			fi
			;;
		*)
			printf 'ingress'
			;;
	esac
}

ark_sqm_ifb_cake_mq_min_kbps() {
	local net_sec="${1:-wan1}" override cores=1 iface=""
	if [ -n "$net_sec" ]; then
		override="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$net_sec.ark_ifb_mq_min_kbps" 2>/dev/null || true)"
		case "$override" in
			0) printf '0\n'; return 0 ;;
			''|*[!0-9]*) ;;
			*) [ "$override" -gt 0 ] 2>/dev/null && { printf '%s\n' "$override"; return 0; } ;;
		esac
	fi
	# WireGuard/AmneziaWG/L3 tunnel WAN shares a single outer UDP/IP tuple: ifb4* cake_mq collapses
	# onto 1 of N queues and worsens latency (pesa1234 9314674d) -> keep single-queue CAKE.
	if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
		printf '0\n'
		return 0
	fi
	# [AL-ARK-024][AL-ARK-035] Stock OpenWrt 25.12 (Linux 6.12) lacks Linux 7.2 fix 701-03 (a3729e0df005);
	# auto-unlock ONLY when Linux >= 7.2 OR ARK Custom Kernel advertises 701-03 (and accel != off).
	if command -v ark_kernel_caps_load >/dev/null 2>&1; then
		ark_kernel_caps_load
	else
		ARK_KCAP_CAKE_MQ_SAFE=0
		ARK_KCAP_RAW_CUSTOM=0
	fi
	if [ "${ARK_KCAP_CAKE_MQ_SAFE:-0}" = "1" ] && ark_has_cake_mq; then
		if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
			cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || echo 1)"
			case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
		fi
		[ -n "$net_sec" ] && iface="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$net_sec.interface" 2>/dev/null || true)"
		if [ "$cores" -ge 4 ] 2>/dev/null; then
			case "$iface" in
				pppoe*|ppp*) printf '500000\n'; return 0 ;;
				*) printf '1000000\n'; return 0 ;;
			esac
		elif [ "$cores" -ge 2 ] 2>/dev/null && [ "${ARK_KCAP_RAW_CUSTOM:-0}" = "1" ]; then
			# 2-core Filogic 820 (MT7981B) main router on ARK Custom Kernel scales CAKE across both cores
			case "$iface" in
				pppoe*|ppp*) printf '250000\n'; return 0 ;;
				*) printf '350000\n'; return 0 ;;
			esac
		fi
	fi
	printf '0\n'
}

ark_get_cake_ingress_mode() {
	local sec="${1:-}" mode=""
	if [ -n "$sec" ]; then
		mode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$sec.cake_ingress_mode" 2>/dev/null || true)"
	fi
	case "$mode" in
		auto|turbo|full) printf '%s\n' "$mode"; return 0 ;;
	esac
	mode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_dashboard.settings.cake_ingress_mode" 2>/dev/null || true)"
	case "$mode" in
		auto|turbo|full) printf '%s\n' "$mode"; return 0 ;;
	esac
	printf 'auto\n'
}

ark_sqm_ingress_diffserv_cutoff_kbps() {
	local net_sec="${1:-wan1}" override cores=4 arch ifb_min iface="" cpu_part=""
	if [ -n "$net_sec" ]; then
		override="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$net_sec.ark_ingress_diffserv_cutoff_kbps" 2>/dev/null || true)"
		case "$override" in
			''|*[!0-9]*) ;;
			*) [ "$override" -gt 0 ] 2>/dev/null && { printf '%s' "$override"; return 0; } ;;
		esac
	fi
	arch="${ARK_TEST_ARCH:-$(uname -m 2>/dev/null || echo unknown)}"
	case "$arch" in
		x86_64|amd64) printf '2500000'; return 0 ;;
	esac
	if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || true)"
		cpu_part="$(awk -F': ' '/^CPU part[[:space:]]*:/ {print tolower($2); exit}' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null | tr -d ' \t\r' || true)"
	fi
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
	if [ "$cores" -ge 8 ] 2>/dev/null; then
		printf '2500000'
		return 0
	fi
	if ark_has_cake_mq; then
		ifb_min="$(ark_sqm_ifb_cake_mq_min_kbps "$net_sec" 2>/dev/null || echo 0)"
		case "$ifb_min" in ''|*[!0-9]*) ifb_min=0 ;; esac
		[ -n "$net_sec" ] && iface="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$net_sec.interface" 2>/dev/null || true)"
		if [ "$ifb_min" -gt 0 ] 2>/dev/null || { [ -n "$iface" ] && [ -d "${ARK_ROOT:-}/sys/class/net/ifb4${iface}/queues/tx-1" ]; }; then
			printf '2500000'
			return 0
		fi
	fi
	case "$arch" in
		mips*)
			if [ "$cores" -le 1 ] 2>/dev/null; then
				printf '60000'
			else
				printf '150000'
			fi
			;;
		aarch64|arm64)
			if [ "$cores" -le 2 ] 2>/dev/null; then
				printf '250000'
			else
				case "$cpu_part" in
					0xd07|0xd08|0xd09|0xd0a|0xd0b|0xd0d|0xd4*) printf '650000' ;;
					*) printf '330000' ;;
				esac
			fi
			;;
		arm*)
			if [ "$cores" -le 1 ] 2>/dev/null; then
				printf '80000'
			elif [ "$cores" -le 2 ] 2>/dev/null; then
				printf '200000'
			else
				printf '250000'
			fi
			;;
		*)
			printf '330000'
			;;
	esac
}

ark_cake_use_besteffort_ingress() {
	local net_sec="${1:-wan1}" down_kbps="${2:-0}" mode dscp_cut
	case "$down_kbps" in ''|*[!0-9]*) down_kbps=0 ;; esac
	mode="$(ark_get_cake_ingress_mode "$net_sec")"
	case "$mode" in
		turbo) return 0 ;;
		full) return 1 ;;
	esac
	dscp_cut="$(ark_sqm_ingress_diffserv_cutoff_kbps "$net_sec")"
	[ "$down_kbps" -gt "$dscp_cut" ] 2>/dev/null && return 0
	return 1
}

ark_qdisc_opt_swap() {
	printf '%s\n' "$1" | awk -v o="$2" -v n="$3" '
	{
		out = ""
		pair = 0
		for (i = 1; i <= NF; i++) {
			tok = $i
			if (pair) {
				out = (out == "" ? tok : out " " tok)
				pair = 0
				continue
			}
			if (o != "" && tok == o) tok = n
			if (tok == "") continue
			if (tok == "rtt" || tok == "memlimit" || tok == "overhead" || tok == "mpu" || tok == "target" || tok == "interval") {
				pair = 1
				out = (out == "" ? tok : out " " tok)
				continue
			}
			if (!seen[tok]) {
				seen[tok] = 1
				out = (out == "" ? tok : out " " tok)
			}
		}
		print out
	}'
}

ensure_sqm_section() {
	local section device mlim down_k up_k ack_opt irtt_opt imode_opt cur_eng cur_script
	local net_sec egso_opt igso_opt ewash_opt media wf_aplus need_ptm=0
	local _framing _f_rest rec_ll rec_ov rec_mpu rec_kw cur_ll cur_ov
	section="$1"; device="$2"
	net_sec="$(ark_network_for_sqm_section "$section" 2>/dev/null || printf '%s' "$section")"
	mlim="$(ark_cake_memlimit)"
	down_k="$(uci -q get "sqm.$section.download" || echo 0)"
	up_k="$(uci -q get "sqm.$section.upload" || echo 0)"
	case "$down_k" in ''|*[!0-9]*) down_k=0 ;; esac
	case "$up_k" in ''|*[!0-9]*) up_k=0 ;; esac
	media="$(_ark_sqm_wan_media "$net_sec")"
	_framing="$(_ark_sqm_wan_framing "$net_sec")"
	rec_ll="${_framing%% *}"; _f_rest="${_framing#* }"
	rec_ov="${_f_rest%% *}"; _f_rest="${_f_rest#* }"
	rec_mpu="${_f_rest%% *}"; rec_kw="${_f_rest#* }"
	ack_opt="$(ark_sqm_ack_filter_opt "$down_k" "$up_k" "$net_sec")"
	irtt_opt="$(ark_sqm_ingress_rtt_opt "$down_k" "$net_sec")"
	imode_opt="$(ark_sqm_ingress_mode_opt "$down_k" "$net_sec")"
	egso_opt="$(ark_sqm_gso_opt "$up_k")"
	igso_opt="$(ark_sqm_gso_opt "$down_k")"
	ewash_opt="$(ark_sqm_egress_wash_opt "$net_sec")"
	uci -q get "sqm.$section" >/dev/null 2>&1 || uci -q set "sqm.$section=queue"
	uci -q set "sqm.$section.interface=$device"
	cur_eng="$(uci -q get "sqm.$section.ark_engine" || echo '')"
	[ -n "$cur_eng" ] || cur_eng="$(ark_get_sqm_engine)"
	cur_script="$(uci -q get "sqm.$section.script")"
	if [ "$cur_eng" = "hfsc_fq_codel" ]; then
		ark_apply_sqm_engine_to_section "$section" "hfsc_fq_codel"
	else
		uci -q set "sqm.$section.ark_engine=cake"
		if [ -z "$(uci -q get "sqm.$section.qdisc")" ] || [ "$cur_script" = "ark_hfsc_fqcodel.qos" ]; then
			uci -q set "sqm.$section.qdisc=cake"
		fi
		if [ -z "$cur_script" ] || [ "$cur_script" = "piece_of_cake.qos" ] || [ "$cur_script" = "ark_hfsc_fqcodel.qos" ]; then
			uci -q set "sqm.$section.script=layer_cake.qos"
		fi
	fi
	uci -q set "sqm.$section.qdisc_advanced=1"
	uci -q set "sqm.$section.qdisc_really_really_advanced=1"
	[ -n "$(uci -q get "sqm.$section.waveform_aplus")" ] || uci -q set "sqm.$section.waveform_aplus=1"
	wf_aplus="$(uci -q get "sqm.$section.waveform_aplus" 2>/dev/null || uci -q get equipe_dashboard.settings.waveform_aplus_mode 2>/dev/null || echo 1)"
	[ -n "$(uci -q get "sqm.$section.cake_ingress_mode")" ] || uci -q set "sqm.$section.cake_ingress_mode=$(ark_get_cake_ingress_mode "$section")"
	[ -n "$(uci -q get "sqm.$section.gaming_ports")" ] || uci -q set "sqm.$section.gaming_ports=1"
	[ -n "$(uci -q get "sqm.$section.packet_steering")" ] || uci -q set "sqm.$section.packet_steering=1"
	[ -n "$(uci -q get "sqm.$section.squash_dscp")" ] || uci -q set "sqm.$section.squash_dscp=1"
	[ -n "$(uci -q get "sqm.$section.squash_ingress")" ] || uci -q set "sqm.$section.squash_ingress=1"
	[ -n "$(uci -q get "sqm.$section.ingress_ecn")" ] || uci -q set "sqm.$section.ingress_ecn=ECN"
	[ -n "$(uci -q get "sqm.$section.egress_ecn")" ] || uci -q set "sqm.$section.egress_ecn=NOECN"
	# Mantem use_mq=0 para evitar que create_ifb() instancie cake_mq na interface virtual ifb4* (ingress),
	# preservando a criacao mono-fila estavel compativel com o script de SQM padrao.
	uci -q set "sqm.$section.use_mq=0"
	local cur_eq cur_iq
	cur_eq="$(uci -q get "sqm.$section.eqdisc_opts")"
	cur_iq="$(uci -q get "sqm.$section.iqdisc_opts")"
	if [ "$rec_kw" = "ptm" ] || [ "$media" = "vdsl_ptm" ]; then
		need_ptm=1
	elif [ "$media" = "auto" ] && { _ark_opt_has "$cur_eq" "ptm" || _ark_opt_has "$cur_iq" "ptm"; }; then
		need_ptm=1
	fi
	local ptm_tok=""
	[ "$need_ptm" = "1" ] && ptm_tok="ptm"
	if [ -z "$cur_eq" ]; then
		cur_eq="$(printf 'diffserv4 nat dual-srchost %s %s %s %s memlimit %s' "$ewash_opt" "$ack_opt" "$egso_opt" "$ptm_tok" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
		uci -q set "sqm.$section.eqdisc_opts=$cur_eq"
	else
		local eq_changed=0
		if [ "$ewash_opt" = "nowash" ]; then
			if _ark_opt_has "$cur_eq" "wash"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'wash' 'nowash')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "nowash"; then
				cur_eq="$cur_eq nowash"
				eq_changed=1
			fi
		else
			if _ark_opt_has "$cur_eq" "nowash"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'nowash' 'wash')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "wash"; then
				cur_eq="$cur_eq wash"
				eq_changed=1
			fi
		fi
		# Ensure egress uses standard RTT (target 5ms) for TCP upload slow-start; strip rtt 50ms
		if printf '%s' "$cur_eq" | grep -q 'rtt 50ms'; then
			cur_eq="$(printf '%s' "$cur_eq" | sed 's/ *rtt 50ms//g')"
			eq_changed=1
		fi
		if _ark_opt_has "$cur_eq" "no-no-ack-filter"; then
			cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'no-no-ack-filter' "$ack_opt")"
			eq_changed=1
		fi
		if [ "$ack_opt" = "ack-filter" ]; then
			if _ark_opt_has "$cur_eq" "no-ack-filter"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'no-ack-filter' 'ack-filter')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "ack-filter"; then
				cur_eq="$cur_eq ack-filter"
				eq_changed=1
			fi
		else
			if _ark_opt_has "$cur_eq" "ack-filter"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'ack-filter' 'no-ack-filter')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "no-ack-filter"; then
				cur_eq="$cur_eq no-ack-filter"
				eq_changed=1
			fi
		fi
		if [ "$egso_opt" = "no-split-gso" ]; then
			if _ark_opt_has "$cur_eq" "split-gso"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'split-gso' 'no-split-gso')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "no-split-gso"; then
				cur_eq="$cur_eq no-split-gso"
				eq_changed=1
			fi
		else
			if _ark_opt_has "$cur_eq" "no-split-gso"; then
				cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'no-split-gso' 'split-gso')"
				eq_changed=1
			elif ! _ark_opt_has "$cur_eq" "split-gso"; then
				cur_eq="$cur_eq split-gso"
				eq_changed=1
			fi
		fi
		if [ "$need_ptm" = "1" ] && ! _ark_opt_has "$cur_eq" "ptm"; then
			cur_eq="$cur_eq ptm"
			eq_changed=1
		elif [ "$need_ptm" = "0" ] && [ "$media" != "auto" ] && _ark_opt_has "$cur_eq" "ptm"; then
			cur_eq="$(ark_qdisc_opt_swap "$cur_eq" 'ptm' '')"
			eq_changed=1
		fi
		if ! _ark_opt_has "$cur_eq" "memlimit"; then
			cur_eq="$cur_eq memlimit $mlim"
			eq_changed=1
		elif ! printf '%s' "$cur_eq" | grep -q "memlimit $mlim"; then
			cur_eq="$(printf '%s' "$cur_eq" | sed "s/memlimit [0-9][0-9]*[kKmMgGbB]*/memlimit $mlim/g")"
			eq_changed=1
		fi
		local norm_eq
		norm_eq="$(ark_qdisc_opt_swap "$cur_eq" '' '')"
		if [ "$norm_eq" != "$cur_eq" ]; then
			cur_eq="$norm_eq"
			eq_changed=1
		fi
		[ "$eq_changed" = "1" ] && uci -q set "sqm.$section.eqdisc_opts=$(printf '%s' "$cur_eq" | tr -s ' ' | sed 's/^ //; s/ $//')"
	fi
	if [ -z "$cur_iq" ]; then
		if ark_cake_use_besteffort_ingress "$section" "$down_k"; then
			cur_iq="$(printf 'besteffort flows nonat wash %s %s %s %s memlimit %s' "$igso_opt" "$imode_opt" "$irtt_opt" "$ptm_tok" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
		else
			cur_iq="$(printf 'diffserv4 nat dual-dsthost wash %s %s %s %s memlimit %s' "$igso_opt" "$imode_opt" "$irtt_opt" "$ptm_tok" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
		fi
		uci -q set "sqm.$section.iqdisc_opts=$cur_iq"
	elif [ "$(uci -q get "sqm.$section.squash_ingress" || echo 1)" = "1" ]; then
		local iq_changed=0
		if ark_cake_use_besteffort_ingress "$section" "$down_k"; then
			if _ark_opt_has "$cur_iq" "diffserv4"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'diffserv4' 'besteffort')"
				iq_changed=1
			fi
			if _ark_opt_has "$cur_iq" "dual-dsthost"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'dual-dsthost' 'flows')"
				iq_changed=1
			fi
			if _ark_opt_has "$cur_iq" "nat"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'nat' 'nonat')"
				iq_changed=1
			elif ! _ark_opt_has "$cur_iq" "nonat"; then
				cur_iq="$cur_iq nonat"
				iq_changed=1
			fi
		else
			if _ark_opt_has "$cur_iq" "besteffort"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'besteffort' 'diffserv4')"
				iq_changed=1
			fi
			if _ark_opt_has "$cur_iq" "flows"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'flows' 'dual-dsthost')"
				iq_changed=1
			fi
			if _ark_opt_has "$cur_iq" "nonat"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'nonat' 'nat')"
				iq_changed=1
			elif ! _ark_opt_has "$cur_iq" "nat"; then
				cur_iq="$cur_iq nat"
				iq_changed=1
			fi
		fi
		if _ark_opt_has "$cur_iq" "nowash"; then
			cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'nowash' 'wash')"
			iq_changed=1
		elif ! _ark_opt_has "$cur_iq" "wash"; then
			cur_iq="$cur_iq wash"
			iq_changed=1
		fi
		if [ "$igso_opt" = "split-gso" ]; then
			if _ark_opt_has "$cur_iq" "no-split-gso"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'no-split-gso' 'split-gso')"
				iq_changed=1
			elif ! _ark_opt_has "$cur_iq" "split-gso"; then
				cur_iq="$cur_iq split-gso"
				iq_changed=1
			fi
		else
			if _ark_opt_has "$cur_iq" "split-gso"; then
				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'split-gso' 'no-split-gso')"
				iq_changed=1
			elif ! _ark_opt_has "$cur_iq" "no-split-gso"; then
				cur_iq="$cur_iq no-split-gso"
				iq_changed=1
			fi
		fi
		if [ "$wf_aplus" != "0" ]; then
			if printf '%s' "$cur_iq" | grep -qE '(^| )rtt [0-9]+ms( |$)'; then
				local _next_iq
				_next_iq="$(printf '%s' "$cur_iq" | sed -E "s/rtt [0-9]+ms/$irtt_opt/g")"
				if [ "$_next_iq" != "$cur_iq" ]; then
					cur_iq="$_next_iq"
					iq_changed=1
				fi
			elif ! printf '%s' "$cur_iq" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
				cur_iq="$cur_iq $irtt_opt"
				iq_changed=1
			fi
		elif ! printf '%s' "$cur_iq" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
			cur_iq="$cur_iq $irtt_opt"
			iq_changed=1
		fi
		if [ -z "$imode_opt" ] && _ark_opt_has "$cur_iq" "ingress"; then
			cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'ingress' '')"
			iq_changed=1
		elif [ -n "$imode_opt" ] && ! _ark_opt_has "$cur_iq" "ingress"; then
			cur_iq="$cur_iq ingress"
			iq_changed=1
		fi
		if [ "$need_ptm" = "1" ] && ! _ark_opt_has "$cur_iq" "ptm"; then
			cur_iq="$cur_iq ptm"
			iq_changed=1
		elif [ "$need_ptm" = "0" ] && [ "$media" != "auto" ] && _ark_opt_has "$cur_iq" "ptm"; then
			cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'ptm' '')"
			iq_changed=1
		fi
		if ! _ark_opt_has "$cur_iq" "memlimit"; then
			cur_iq="$cur_iq memlimit $mlim"
			iq_changed=1
		elif ! printf '%s' "$cur_iq" | grep -q "memlimit $mlim"; then
			cur_iq="$(printf '%s' "$cur_iq" | sed "s/memlimit [0-9][0-9]*[kKmMgGbB]*/memlimit $mlim/g")"
			iq_changed=1
		fi
		local norm_iq
		norm_iq="$(ark_qdisc_opt_swap "$cur_iq" '' '')"
		if [ "$norm_iq" != "$cur_iq" ]; then
			cur_iq="$norm_iq"
			iq_changed=1
		fi
		[ "$iq_changed" = "1" ] && uci -q set "sqm.$section.iqdisc_opts=$(printf '%s' "$cur_iq" | tr -s ' ' | sed 's/^ //; s/ $//')"
	fi
	cur_ll="$(uci -q get "sqm.$section.linklayer" 2>/dev/null || echo '')"
	cur_ov="$(uci -q get "sqm.$section.overhead" 2>/dev/null || echo '')"
	if [ "$cur_ll" = "atm" ] || [ "$rec_ll" = "atm" ]; then
		uci -q set "sqm.$section.linklayer=atm"
		if [ -z "$cur_ov" ] || [ "$cur_ov" = "0" ]; then
			uci -q set "sqm.$section.overhead=${rec_ov:-44}"
		fi
		uci -q delete "sqm.$section.tcMPU"
		uci -q delete "sqm.$section.mpu"
	elif [ "$cur_ll" = "none" ]; then
		:
	else
		if [ -z "$cur_ll" ]; then
			uci -q set "sqm.$section.linklayer=${rec_ll:-ethernet}"
			cur_ll="${rec_ll:-ethernet}"
		fi
		if [ "$cur_ll" = "ethernet" ]; then
			if [ -z "$cur_ov" ] || [ "$cur_ov" = "0" ] || [ "$wf_aplus" != "0" ]; then
				uci -q set "sqm.$section.overhead=${rec_ov:-18}"
			fi
			local eff_mpu="${rec_mpu:-64}"
			case "$eff_mpu" in ''|0|*[!0-9]*) eff_mpu=64 ;; esac
			uci -q set "sqm.$section.linklayer_advanced=1"
			uci -q set "sqm.$section.tcMTU=2047"
			uci -q set "sqm.$section.tcTSIZE=512"
			uci -q set "sqm.$section.tcMPU=$eff_mpu"
			uci -q set "sqm.$section.mpu=$eff_mpu"
			uci -q set "sqm.$section.linklayer_adaptation_mechanism=default"
		fi
	fi
}

sqm_section_for_network() {
	case "$1" in
		wan) printf wan1 ;;
		wan[0-9]*) printf '%s' "$1" ;;
		wwan|wwan[0-9]*|wan_*) printf '%s' "$1" ;;
		*) return 1 ;;
	esac
}

ark_network_for_sqm_section() {
	case "$1" in
		wan1) printf wan ;;
		wan[0-9]*) printf '%s' "$1" ;;
		wwan|wwan[0-9]*|wan_*) printf '%s' "$1" ;;
		*) return 1 ;;
	esac
}

_ark_valid_margin_pct() {
	case "${1:-}" in
		[0-9]|[1-4][0-9]|50) return 0 ;;
		*) return 1 ;;
	esac
}

ark_valid_margin_mode() {
	local mode="${1:-}" rest dl ul
	case "$mode" in
		auto|conservative|exact|custom) return 0 ;;
		pct_*_*)
			rest="${mode#pct_}"
			dl="${rest%%_*}"
			ul="${rest#*_}"
			case "$ul" in *_*) return 1 ;; esac
			_ark_valid_margin_pct "$dl" && _ark_valid_margin_pct "$ul"
			return $?
			;;
		pct_*)
			_ark_valid_margin_pct "${mode#pct_}"
			return $?
			;;
		*) return 1 ;;
	esac
}

ark_sqm_calc_rate_with_margin() {
	local plan_kbps="${1:-0}" dir="${2:-download}" mode="${3:-auto}"
	local rest dl ul pct
	case "$plan_kbps" in ''|*[!0-9]*) return 1 ;; esac
	[ "$plan_kbps" -gt 0 ] 2>/dev/null || { printf '0\n'; return 0; }
	case "$mode" in
		exact) printf '%d\n' "$plan_kbps" ;;
		pct_*_*)
			rest="${mode#pct_}"
			dl="${rest%%_*}"
			ul="${rest#*_}"
			case "$ul" in *_*) return 1 ;; esac
			_ark_valid_margin_pct "$dl" && _ark_valid_margin_pct "$ul" || return 1
			if [ "$dir" = "upload" ]; then
				pct="$ul"
			else
				pct="$dl"
			fi
			printf '%d\n' "$(( (plan_kbps * (100 - pct) + 50) / 100 ))"
			;;
		pct_[0-9]|pct_[1-4][0-9]|pct_50)
			pct="${mode#pct_}"
			printf '%d\n' "$(( (plan_kbps * (100 - pct) + 50) / 100 ))"
			;;
		conservative)
			if [ "$dir" = "upload" ]; then
				printf '%d\n' "$(( (plan_kbps * 930 + 500) / 1000 ))"
			else
				printf '%d\n' "$(( (plan_kbps * 875 + 500) / 1000 ))"
			fi
			;;
		auto)
			if [ "$dir" = "upload" ]; then
				printf '%d\n' "$(( (plan_kbps * 930 + 500) / 1000 ))"
			else
				printf '%d\n' "$(( (plan_kbps * 900 + 500) / 1000 ))"
			fi
			;;
		*) return 1 ;;
	esac
}

ark_wan_sqm_sync_from_plan() {
	local net_iface="${1:-wan}" mode_override="${2:-}"
	local sqm_sec sqm_dev plan_dl plan_ul margin_mode cur_dl cur_ul eff_dl="" eff_ul="" dl_unlim="0" proto cur_ov
	[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || return 0
	sqm_sec="$(sqm_section_for_network "$net_iface" 2>/dev/null || true)"
	[ -n "$sqm_sec" ] || return 0

	plan_dl="$(uci -q get "network.${net_iface}.ark_plan_dl_kbps" 2>/dev/null || echo 0)"
	plan_ul="$(uci -q get "network.${net_iface}.ark_plan_ul_kbps" 2>/dev/null || echo 0)"
	case "$plan_dl" in ''|*[!0-9]*) plan_dl=0 ;; esac
	case "$plan_ul" in ''|*[!0-9]*) plan_ul=0 ;; esac
	[ "$plan_dl" -gt 0 ] || [ "$plan_ul" -gt 0 ] || return 0

	margin_mode="$mode_override"
	if [ -z "$margin_mode" ]; then
		margin_mode="$(uci -q get "sqm.${sqm_sec}.ark_margin_mode" 2>/dev/null || echo 'auto')"
	fi
	ark_valid_margin_mode "$margin_mode" || margin_mode="pct_10"

	sqm_dev="$(sqm_device_for_network "$net_iface" 2>/dev/null || uci -q get "network.${net_iface}.device" 2>/dev/null || printf '%s' "$net_iface")"
	ensure_sqm_section "$sqm_sec" "$sqm_dev"

	cur_dl="$(uci -q get "sqm.${sqm_sec}.download" 2>/dev/null || echo 0)"
	cur_ul="$(uci -q get "sqm.${sqm_sec}.upload" 2>/dev/null || echo 0)"
	case "$cur_dl" in ''|*[!0-9]*) cur_dl=0 ;; esac
	case "$cur_ul" in ''|*[!0-9]*) cur_ul=0 ;; esac
	dl_unlim="$(uci -q get "sqm.${sqm_sec}.ark_dl_unlimited" 2>/dev/null || echo 0)"

	uci -q set "sqm.${sqm_sec}.ark_margin_mode=${margin_mode}"
	if [ "$margin_mode" = "custom" ]; then
		if [ "$cur_dl" -eq 0 ] && [ "$dl_unlim" != "1" ] && [ "$plan_dl" -gt 0 ]; then
			eff_dl="$(ark_sqm_calc_rate_with_margin "$plan_dl" download auto)"
			uci -q set "sqm.${sqm_sec}.download=${eff_dl}"
		fi
		if [ "$cur_ul" -eq 0 ] && [ "$plan_ul" -gt 0 ]; then
			eff_ul="$(ark_sqm_calc_rate_with_margin "$plan_ul" upload auto)"
			uci -q set "sqm.${sqm_sec}.upload=${eff_ul}"
		fi
	else
		if [ "$dl_unlim" = "1" ]; then
			uci -q set "sqm.${sqm_sec}.download=0"
		elif [ "$plan_dl" -gt 0 ]; then
			eff_dl="$(ark_sqm_calc_rate_with_margin "$plan_dl" download "$margin_mode")"
			uci -q set "sqm.${sqm_sec}.download=${eff_dl}"
		fi
		if [ "$plan_ul" -gt 0 ]; then
			eff_ul="$(ark_sqm_calc_rate_with_margin "$plan_ul" upload "$margin_mode")"
			uci -q set "sqm.${sqm_sec}.upload=${eff_ul}"
		fi
	fi

	local _f_plan _f_rest _r_ll _r_ov _r_mpu _r_kw _cur_ll
	_f_plan="$(_ark_sqm_wan_framing "$net_iface")"
	_r_ll="${_f_plan%% *}"; _f_rest="${_f_plan#* }"
	_r_ov="${_f_rest%% *}"; _f_rest="${_f_rest#* }"
	_r_mpu="${_f_rest%% *}"; _r_kw="${_f_rest#* }"
	_cur_ll="$(uci -q get "sqm.${sqm_sec}.linklayer" 2>/dev/null || echo '')"
	cur_ov="$(uci -q get "sqm.${sqm_sec}.overhead" 2>/dev/null || echo 0)"
	if [ "$_cur_ll" = "atm" ] || [ "$_r_ll" = "atm" ]; then
		uci -q set "sqm.${sqm_sec}.linklayer=atm"
		if [ -z "$cur_ov" ] || [ "$cur_ov" = "0" ]; then
			uci -q set "sqm.${sqm_sec}.overhead=${_r_ov:-44}"
		fi
		uci -q delete "sqm.${sqm_sec}.tcMPU"
		uci -q delete "sqm.${sqm_sec}.mpu"
	elif [ "$_cur_ll" != "none" ]; then
		uci -q set "sqm.${sqm_sec}.linklayer=${_r_ll:-ethernet}"
		if [ -z "$cur_ov" ] || [ "$cur_ov" = "0" ] || [ "$(uci -q get "sqm.${sqm_sec}.waveform_aplus" 2>/dev/null || echo 1)" != "0" ]; then
			uci -q set "sqm.${sqm_sec}.overhead=${_r_ov:-18}"
		fi
		case "$_r_mpu" in ''|0|*[!0-9]*) _r_mpu=64 ;; esac
		uci -q set "sqm.${sqm_sec}.tcMPU=$_r_mpu"
		uci -q set "sqm.${sqm_sec}.mpu=$_r_mpu"
	fi
	ensure_sqm_section "$sqm_sec" "$sqm_dev"
	uci commit sqm 2>/dev/null || true
}

ark_wan_plan_sync_from_sqm() {
	local sqm_sec="${1:-wan1}" plan_dl="${2:-}" plan_ul="${3:-}" margin_mode="${4:-}" net_iface changed=0
	net_iface="$(ark_network_for_sqm_section "$sqm_sec" 2>/dev/null || true)"
	[ -n "$net_iface" ] || return 0
	[ "$(uci -q get "network.${net_iface}" 2>/dev/null || true)" = "interface" ] || return 0

	case "$plan_dl" in
		''|*[!0-9]*) ;;
		*) uci -q set "network.${net_iface}.ark_plan_dl_kbps=${plan_dl}"; changed=1 ;;
	esac
	case "$plan_ul" in
		''|*[!0-9]*) ;;
		*) uci -q set "network.${net_iface}.ark_plan_ul_kbps=${plan_ul}"; changed=1 ;;
	esac
	if [ "$changed" = "1" ]; then
		uci commit network 2>/dev/null || true
	fi
	if { [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && uci -q get "sqm.${sqm_sec}" >/dev/null 2>&1; then
		if ark_valid_margin_mode "$margin_mode"; then
			uci -q set "sqm.${sqm_sec}.ark_margin_mode=${margin_mode}"
		fi
	fi
}

_ark_sync_guest_qos_enabled() {
	local g_dl g_ul
	g_dl="$(uci -q get qos_equipe.guest.download_kbps 2>/dev/null || echo 0)"
	g_ul="$(uci -q get qos_equipe.guest.upload_kbps 2>/dev/null || echo 0)"
	case "$g_dl" in ''|*[!0-9]*) g_dl=0 ;; esac
	case "$g_ul" in ''|*[!0-9]*) g_ul=0 ;; esac
	if [ "$g_dl" -gt 0 ] || [ "$g_ul" -gt 0 ]; then
		uci -q set qos_equipe.guest.enabled='1'
	else
		uci -q set qos_equipe.guest.enabled='0'
	fi
}

apply_guest_tc_limit() {
	[ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_TC:-0}" = "1" ] || return 0
	local dev upload download tc_err
	dev="$(guest_l3_device || true)"
	[ -n "$dev" ] || { echo 'Interface da rede visitante nao encontrada para aplicar limite.' >&2; return 1; }
	tc qdisc del dev "$dev" root 2>/dev/null || true
	tc qdisc del dev "$dev" ingress 2>/dev/null || true
	if [ "$(_ark_sqm_uci get qos_equipe.guest.enabled || printf 0)" != 1 ]; then
		command -v ethtool >/dev/null 2>&1 && ethtool -K "$dev" gro on 2>/dev/null || true
		return 0
	fi
	upload="$(_ark_sqm_uci get qos_equipe.guest.upload_kbps || printf 0)"
	download="$(_ark_sqm_uci get qos_equipe.guest.download_kbps || printf 0)"
	valid_sqm_rate "$upload" || upload=0
	valid_sqm_rate "$download" || download=0
	# L2-P0-202 + P1-6: Desativa GRO na bridge visitante apenas quando limite > 0; restaura gro on em 0/0
	if [ "$upload" -gt 0 ] || [ "$download" -gt 0 ]; then
		command -v ethtool >/dev/null 2>&1 && ethtool -K "$dev" gro off 2>/dev/null || true
	else
		command -v ethtool >/dev/null 2>&1 && ethtool -K "$dev" gro on 2>/dev/null || true
		return 0
	fi
	if [ "$download" -gt 0 ]; then
		if ! tc_err="$(tc qdisc replace dev "$dev" root cake bandwidth "${download}kbit" besteffort dual-dsthost nonat 2>&1)"; then
			tc_err="$(tc qdisc replace dev "$dev" root tbf rate "${download}kbit" burst 64kb latency 50ms 2>&1)" || {
				printf '%s\n' "$tc_err" >&2
				return 1
			}
		fi
	fi
	if [ "$upload" -gt 0 ]; then
		tc qdisc add dev "$dev" ingress 2>/dev/null || true
		# Policer unico protocol all (fecha bypass 2x IPv4+IPv6) com burst 128kb (> 64 KiB GRO)
		tc_err="$(tc filter add dev "$dev" parent ffff: protocol all prio 10 u32 match u32 0 0 police rate "${upload}kbit" burst 128kb drop flowid :1 2>&1)" || {
			printf '%s\n' "$tc_err" >&2
			return 1
		}
	fi
	echo "guest-limit-applied dev=$dev download=${download}kbit upload=${upload}kbit"
}

ark_sqm_save_offload_state() {
	local opt val stop_file snapshot_changed=0
	if [ "$(uci -q get sqm.ark_offload_snapshot)" = "state" ]; then
		[ "$(uci -q get sqm.ark_offload_snapshot.ready)" = "1" ] || return 1
		if [ "$(uci -q get sqm.ark_offload_snapshot.enabled)" != "0" ]; then
			uci -q set sqm.ark_offload_snapshot.enabled=0 || return 1
			snapshot_changed=1
		fi
		for opt in flow_offloading flow_offloading_hw ecm_ipv4 ecm_ipv6; do
			val="$(uci -q get "sqm.ark_offload_snapshot.saved_$opt")"
			if [ -z "$val" ]; then
				case "$opt" in
					ecm_*)
						val=__unset__
						uci -q set "sqm.ark_offload_snapshot.saved_$opt=$val" || return 1
						snapshot_changed=1
						;;
				esac
			fi
			case "$val" in 0|1|__unset__) ;; *) return 1 ;; esac
			case "$opt:$val" in
				ecm_*:__unset__)
					# ECM pode carregar depois do primeiro snapshot; salvar antes da primeira escrita.
					stop_file="${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_${opt#ecm_}_stop"
					if [ -f "$stop_file" ]; then
						read -r val < "$stop_file" || return 1
						case "$val" in 0|1) ;; *) return 1 ;; esac
						uci -q set "sqm.ark_offload_snapshot.saved_$opt=$val" || return 1
						snapshot_changed=1
					fi
					;;
			esac
		done
		[ "$snapshot_changed" = "0" ] || uci commit sqm || return 1
		return 0
	fi
	uci -q set sqm.ark_offload_snapshot=state || return 1
	uci -q set sqm.ark_offload_snapshot.enabled=0 || return 1
	for opt in flow_offloading flow_offloading_hw; do
		val="$(uci -q get "firewall.@defaults[0].$opt" || printf '__unset__')"
		case "$val" in 0|1|__unset__) ;; *) return 1 ;; esac
		uci -q set "sqm.ark_offload_snapshot.saved_$opt=$val" || return 1
	done
	for opt in ipv4 ipv6; do
		stop_file="${ARK_ROOT:-}/sys/kernel/debug/ecm/front_end_${opt}_stop"
		val=__unset__
		[ ! -f "$stop_file" ] || read -r val < "$stop_file"
		case "$val" in 0|1|__unset__) ;; *) return 1 ;; esac
		uci -q set "sqm.ark_offload_snapshot.saved_ecm_$opt=$val" || return 1
	done
	uci -q set sqm.ark_offload_snapshot.ready=1 || return 1
	uci commit sqm || return 1
}

sync_sqm_flow_offload() {
	local w opt current target saved=0 changed=0 sqm_active=0 user_disabled=0 mwan_count=0 dev_limits=0 tunnel_wan=0 need_offload_off=0 fw4_restore_blocked=0
	local ecm_dir="${ARK_ROOT:-}/sys/kernel/debug/ecm" stop_file
	local firewall_init="${ARK_ROOT:-}/etc/init.d/firewall"
	local mwan_init="${ARK_ROOT:-}/etc/init.d/mwan3"
	uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_active=1
	[ "$(uci -q get equipe_perf.settings.flow_offload_user_disabled)" != "1" ] || user_disabled=1
	[ "$(uci -q get sqm.ark_offload_snapshot)" != "state" ] || saved=1
	if command -v ark_has_active_device_limits >/dev/null 2>&1 && ark_has_active_device_limits; then
		dev_limits=1
	fi
	if command -v ark_has_tunnel_wan >/dev/null 2>&1 && ark_has_tunnel_wan; then
		tunnel_wan=1
	fi
	# WIF-06: coordenar SQM e limites por dispositivo (dev_limits=1 tambem exige snapshot + offload=0)
	if [ "$sqm_active" = "1" ] || [ "$dev_limits" = "1" ]; then
		need_offload_off=1
	fi
	if [ "$need_offload_off" = "1" ]; then
		ark_sqm_save_offload_state || return 1
		saved=1
	elif [ "$user_disabled" != "1" ]; then
		# V-P0-3: Verify centralized fw4 offload restore guard (einat, fullcone, Jool, Speedify, mwan3, tunnels, dev_limits, ECM)
		if command -v ark_can_restore_fw4_offload >/dev/null 2>&1; then
			ark_can_restore_fw4_offload || fw4_restore_blocked=1
		else
			if [ "$(uci -q get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ] || \
			   [ "$(uci -q get einat.global.enabled 2>/dev/null || echo 0)" = "1" ] || \
			   [ "$(uci -q get speedify.config.enabled 2>/dev/null || echo 0)" = "1" ] || \
			   [ -d "${ARK_ROOT:-}/sys/class/net/connectify0" ] || \
			   [ "$(uci -q get jool.general.enabled 2>/dev/null || echo 0)" = "1" ] || \
			   [ "$(uci -q get network.wan.ark_wan_mode 2>/dev/null || echo '')" = "ipv6_only" ] || \
			   [ "$(uci -q get equipe_dashboard.wan_profiles.wan_mode 2>/dev/null || echo '')" = "ipv6_only" ] || \
			   { command -v ark_jool_instance_running >/dev/null 2>&1 && ark_jool_instance_running; }; then
				fw4_restore_blocked=1
			else
				case "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0):$(uci -q get equipe_dashboard.nat.fullcone_mode 2>/dev/null || echo 0)" in
					1:*|2:*|*:1|*:2) fw4_restore_blocked=1 ;;
				esac
			fi
		fi
		# Sem histórico não inventa que o usuário desejava aceleração ligada, salvo OOTB adiado no boot.
		if [ "$saved" != "1" ]; then
			if [ "$fw4_restore_blocked" = "0" ] && [ "$(uci -q get equipe_dashboard.main.ootb_offload_deferred 2>/dev/null || echo 0)" = "1" ]; then
				if ! command -v ark_hw_maybe_enable_ootb_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
					. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
				fi
				command -v ark_hw_maybe_enable_ootb_offload >/dev/null 2>&1 && ark_hw_maybe_enable_ootb_offload || true
			fi
			return 0
		fi
		ark_sqm_save_offload_state || return 1
		if [ -f "${ARK_ROOT:-}/etc/config/mwan3" ] && [ -x "$mwan_init" ] && "$mwan_init" enabled >/dev/null 2>&1; then
			for w in $(active_wan_networks); do
				[ "$(uci -q get "mwan3.$w.enabled")" != "1" ] || mwan_count=$((mwan_count + 1))
			done
		fi
		# Mantém snapshot para restauração futura quando a restrição deixar de existir.
		[ "$mwan_count" -lt 2 ] || return 0
	fi

	for opt in flow_offloading flow_offloading_hw; do
		target=0
		if [ "$need_offload_off" = "0" ] && [ "$user_disabled" = "0" ]; then
			target="$(uci -q get "sqm.ark_offload_snapshot.saved_$opt")"
			if { [ "$tunnel_wan" = "1" ] || [ "$fw4_restore_blocked" = "1" ]; } && [ "$target" = "1" ]; then
				target=0
			fi
		fi
		case "$target" in 0|1|__unset__) ;; *) echo 'Snapshot de offload invalido' >&2; return 1 ;; esac
		current="$(uci -q get "firewall.@defaults[0].$opt" || printf '__unset__')"
		[ "$current" != "$target" ] || continue
		if [ "$target" = "__unset__" ]; then
			uci -q delete "firewall.@defaults[0].$opt" || return 1
		else
			uci -q set "firewall.@defaults[0].$opt=$target" || return 1
		fi
		changed=1
	done
	if [ "$changed" = "1" ]; then
		uci commit firewall || return 1
		"$firewall_init" reload >/dev/null 2>&1 || return 1
	fi
	# L2-P0-205: Recarrega fw4 para soltar referencia @ft em chain forward (evita -EBUSY) e nunca aborta antes de ECM/LAN offload
	if [ "$need_offload_off" = "1" ] && { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_NFT:-0}" = "1" ]; } && is_fw4; then
		if nft list flowtable inet fw4 ft >/dev/null 2>&1; then
			[ -x "$firewall_init" ] && "$firewall_init" reload >/dev/null 2>&1 || true
			if nft list flowtable inet fw4 ft >/dev/null 2>&1; then
				nft delete flowtable inet fw4 ft 2>/dev/null || \
					logger -t ark-sqm "Aviso: flowtable inet fw4 ft ainda referenciada apos reload; prosseguindo com desativacao de ECM e LAN offload."
			fi
		fi
	fi
	for opt in ipv4 ipv6; do
		stop_file="$ecm_dir/front_end_${opt}_stop"
		[ -f "$stop_file" ] || continue
		target=1
		if [ "$need_offload_off" = "0" ] && [ "$user_disabled" = "0" ]; then
			target="$(uci -q get "sqm.ark_offload_snapshot.saved_ecm_$opt")"
		fi
		case "$target" in
			0|1) printf '%s\n' "$target" > "$stop_file" || return 1 ;;
			__unset__) ;;
			*) return 1 ;;
		esac
	done
	if [ "$need_offload_off" = "1" ]; then
		if [ -f "$ecm_dir/ecm_db/defunct_all" ]; then
			printf '1\n' > "$ecm_dir/ecm_db/defunct_all" || return 1
		fi
		[ "$sqm_active" = "1" ] && ark_sync_lan_selective_offload
	elif [ "$saved" = "1" ] && { [ "$user_disabled" = "1" ] || { [ "$tunnel_wan" = "0" ] && [ "$fw4_restore_blocked" = "0" ]; }; }; then
		uci -q delete sqm.ark_offload_snapshot || return 1
		uci commit sqm || return 1
	fi
	if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
	fi
	command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
	command -v ark_sync_priority_devices_nft >/dev/null 2>&1 && ark_sync_priority_devices_nft >/dev/null 2>&1 || true
	return 0
}

ark_sqm_purge_dev_runtime() {
	local dev="$1" ifb_dev
	[ -n "$dev" ] || return 0
	[ -z "${ARK_ROOT:-}" ] || return 0
	tc qdisc del dev "$dev" root 2>/dev/null || true
	tc qdisc del dev "$dev" ingress 2>/dev/null || true
	ifb_dev="ifb4${dev}"
	if [ -d "/sys/class/net/${ifb_dev}" ]; then
		tc qdisc del dev "$ifb_dev" root 2>/dev/null || true
		ip link set dev "$ifb_dev" down 2>/dev/null || true
		ip link del dev "$ifb_dev" 2>/dev/null || true
	fi
	if [ -d "/sys/class/net/${dev}" ]; then
		command -v ethtool >/dev/null 2>&1 && ethtool -K "$dev" gro on gso on tso on 2>/dev/null || true
		ark_sqm_apply_link_caps "$dev" 65536 65536 1000
	fi
	return 0
}

ark_sync_lan_selective_offload() {
	local br_dev br_name seen=" " sys_net="${ARK_ROOT:-}/sys/class/net" guest_en=0 guest_dev="br-guest" _g_dl _g_ul
	local _lan_mkb=524288 _lan_c=2 _lan_st _lan_tier="high" _lan_qm="64Mb" _lan_ql="10240" _lan_qe="ecn" _lan_mb _lan_txq _lan_pq _lan_cmem
	[ -z "${ARK_ROOT:-}" ] || [ "${ARK_SQM_TEST_TC:-0}" = "1" ] || return 0
	if ! command -v ark_hw_compute_ram_tier_params >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	if [ -r "${ARK_ROOT:-}/proc/meminfo" ]; then
		_lan_mkb="$(awk '/^MemTotal:/ {print $2; exit}' "${ARK_ROOT:-}/proc/meminfo" 2>/dev/null || echo 524288)"
	fi
	if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
		_lan_c="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || echo 2)"
	fi
	_lan_st="$(_ark_sqm_uci get equipe_perf.settings.ram_tier 2>/dev/null || true)"
	if command -v ark_hw_compute_ram_tier_params >/dev/null 2>&1; then
		ark_hw_compute_ram_tier_params "$_lan_mkb" "$_lan_c" "$_lan_st"
		_lan_tier="${ARK_RAM_TIER:-high}"; _lan_qm="${ARK_QDISC_MEM:-64Mb}"; _lan_ql="${ARK_QDISC_LIMIT:-10240}"; _lan_qe="${ARK_QDISC_ECN:-ecn}"
	fi
	[ "$_lan_qe" = "ecn" ] || _lan_qe="noecn"
	_lan_mb="${_lan_qm%%[!0-9]*}"
	case "$_lan_mb" in ''|*[!0-9]*) _lan_mb=16 ;; esac
	if [ "$(_ark_sqm_uci get qos_equipe.guest.enabled 2>/dev/null || echo 0)" = "1" ]; then
		_g_dl="$(_ark_sqm_uci get qos_equipe.guest.download_kbps 2>/dev/null || echo 0)"
		_g_ul="$(_ark_sqm_uci get qos_equipe.guest.upload_kbps 2>/dev/null || echo 0)"
		case "$_g_dl" in ''|*[!0-9]*) _g_dl=0 ;; esac
		case "$_g_ul" in ''|*[!0-9]*) _g_ul=0 ;; esac
		if [ "$_g_dl" -gt 0 ] || [ "$_g_ul" -gt 0 ]; then
			guest_en=1
		fi
	fi
	if [ "$guest_en" = "1" ] && command -v guest_l3_device >/dev/null 2>&1; then
		guest_dev="$(guest_l3_device 2>/dev/null || echo br-guest)"
		[ -n "$guest_dev" ] || guest_dev="br-guest"
	fi
	for br_dev in "${sys_net}"/br-* "${sys_net}"/phy* "${sys_net}"/*; do
		[ -d "$br_dev" ] || continue
		br_name="${br_dev##*/}"
		case " $seen " in *" $br_name "*) continue ;; esac
		case "$br_name" in
			br-*|phy*)
				seen="$seen$br_name "
				# L2-P0-202: Nao forcar GRO/gro_max_size 65536 na bridge visitante quando limite guest estiver ativo
				if [ "$guest_en" = "1" ] && { [ "$br_name" = "$guest_dev" ] || [ "$br_name" = "br-guest" ]; }; then
					command -v ethtool >/dev/null 2>&1 && ethtool -K "$br_name" gro off 2>/dev/null || true
					continue
				fi
				command -v ethtool >/dev/null 2>&1 && ethtool -K "$br_name" gro on gso on tso on 2>/dev/null || true
				ark_sqm_apply_link_caps "$br_name" 65536 65536 1000
				;;
			lo|ifb*|wlan*|wg*|tun*|tap*|zt*|tailscale*|docker*|veth*|sit*|gre*|pppoe-*|bonding_masters|bond*)
				continue
				;;
			*)
				# Applies to physical LAN ports enslaved to br-lan (eth1, wan, lan*, enp*, sfp*, etc.)
				[ -L "$br_dev/master" ] || [ -e "$br_dev/master" ] || continue
				if [ -L "$br_dev/master" ]; then
					case "$(basename "$(readlink "$br_dev/master" 2>/dev/null || true)")" in
						br-lan) ;;
						*) continue ;;
					esac
				fi
				command -v ark_sqm_owns_device >/dev/null 2>&1 && ark_sqm_owns_device "$br_name" && continue
				seen="$seen$br_name "
				command -v ethtool >/dev/null 2>&1 && ethtool -K "$br_name" gro on gso on tso on 2>/dev/null || true
				ark_sqm_apply_link_caps "$br_name" 65536 65536 1000
				command -v ethtool >/dev/null 2>&1 && ethtool -A "$br_name" autoneg off rx off tx off 2>/dev/null || true
				# L2-P0-204 / V-P1-7: Preserva root mq em NICs LAN multi-fila (pula mq em low/ultra_low) e preserva memory_limit/limit/ecn do tier RAM
				if [ "$_lan_tier" != "low" ] && [ "$_lan_tier" != "ultra_low" ] && [ -d "$br_dev/queues/tx-1" ]; then
					local _mq_root _txq_dir _txq_idx _txq_hex _mq_done=0
					_lan_txq=0
					for _txq_dir in "$br_dev"/queues/tx-*; do
						[ -d "$_txq_dir" ] && _lan_txq=$((_lan_txq + 1))
					done
					[ "$_lan_txq" -gt 0 ] || _lan_txq=1
					_lan_pq=$((_lan_mb / _lan_txq))
					[ "$_lan_pq" -lt 4 ] && _lan_pq=4
					_lan_cmem="${_lan_pq}Mb"
					_mq_root="$(tc qdisc show dev "$br_name" 2>/dev/null | awk '/^qdisc mq / {print $3; exit}')"
					if [ -z "$_mq_root" ] && tc qdisc replace dev "$br_name" root handle 1: mq 2>/dev/null; then
						_mq_root="1:"
					fi
					if [ -n "$_mq_root" ]; then
						for _txq_dir in "$br_dev"/queues/tx-*; do
							[ -d "$_txq_dir" ] || continue
							_txq_idx="${_txq_dir##*/tx-}"
							case "$_txq_idx" in ''|*[!0-9]*) continue ;; esac
							_txq_hex="$(printf '%x' "$((_txq_idx + 1))")"
							tc qdisc replace dev "$br_name" parent "${_mq_root}${_txq_hex}" fq_codel memory_limit "$_lan_cmem" limit "$_lan_ql" quantum 1514 target 5ms interval 100ms "$_lan_qe" 2>/dev/null || true
							_mq_done=1
						done
						[ "$_mq_done" = "1" ] || tc qdisc replace dev "$br_name" parent "${_mq_root}1" fq_codel memory_limit "$_lan_cmem" limit "$_lan_ql" quantum 1514 target 5ms interval 100ms "$_lan_qe" 2>/dev/null || true
					else
						tc qdisc replace dev "$br_name" root fq_codel memory_limit "$_lan_qm" limit "$_lan_ql" quantum 1514 target 5ms interval 100ms "$_lan_qe" 2>/dev/null || true
					fi
				else
					tc qdisc replace dev "$br_name" root fq_codel memory_limit "$_lan_qm" limit "$_lan_ql" quantum 1514 target 5ms interval 100ms "$_lan_qe" 2>/dev/null || true
				fi
				;;
		esac
	done
	return 0
}

ark_sqm_autorate_toggle() {
	local state="${1:-0}"
	case "$state" in 0|1) ;; *) echo 'Estado Autorate invalido' >&2; exit 2 ;; esac
	uci -q set equipe_dashboard.settings=dashboard || return 1
	uci -q set "equipe_dashboard.settings.sqm_autorate=$state" || return 1
	uci commit equipe_dashboard 2>/dev/null || return 1
	if [ "$state" = "0" ]; then
		local state_file
		for state_file in "${ARK_ROOT:-}/tmp"/ark_autorate_*.state; do
			[ -f "$state_file" ] || continue
			# Restore configured rates before discarding the record of runtime changes.
			ark_sqm_restart_checked || return 1
			ark_promote_cake_mq || return 1
			rm -f "${ARK_ROOT:-}/tmp"/ark_autorate_*.state || return 1
			break
		done
	fi
	echo ok
}

ark_sqm_autorate_step() {
	local arg key val override_load="" override_delay="" override_loss_pct="" override_blackout_sec="" override_confirm_ticks="1" thr_ms=15
	[ "$(uci -q get equipe_dashboard.settings.sqm_autorate 2>/dev/null)" = "1" ] || {
		echo 'Autorate desligado' >&2; return 1
	}
	for arg in "$@"; do
		key="${arg%%=*}"
		val="${arg#*=}"
		case "$key" in
			load_pct) override_load="$val" ;;
			delay_ms) override_delay="$val" ;;
			loss_pct) override_loss_pct="$val" ;;
			blackout_sec) override_blackout_sec="$val" ;;
			confirm_ticks) override_confirm_ticks="$val" ;;
		esac
	done

	# No collector is wired to this API: never invent a latency/load sample.
	for val in "$override_load" "$override_delay"; do
		case "$val" in
			''|*[!0-9]*|0[0-9]*|????????*) echo 'Amostra Autorate invalida' >&2; return 2 ;;
		esac
	done
	[ "$override_load" -le 100 ] && [ "$override_delay" -le 60000 ] || {
		echo 'Amostra Autorate fora do intervalo' >&2; return 2
	}
	if [ -n "$override_loss_pct" ]; then
		case "$override_loss_pct" in
			*[!0-9]*|0[0-9]*|????*) echo 'Amostra loss_pct invalida' >&2; return 2 ;;
		esac
		[ "$override_loss_pct" -le 100 ] || { echo 'Amostra loss_pct fora do intervalo' >&2; return 2; }
	else
		override_loss_pct="0"
	fi
	if [ -n "$override_blackout_sec" ]; then
		case "$override_blackout_sec" in
			*[!0-9]*|0[0-9]*|????*) echo 'Amostra blackout_sec invalida' >&2; return 2 ;;
		esac
		[ "$override_blackout_sec" -le 60 ] || { echo 'Amostra blackout_sec fora do intervalo' >&2; return 2; }
	else
		override_blackout_sec="0"
	fi
	case "$override_confirm_ticks" in
		1|2|3|4|5) ;;
		*) echo 'Parametro confirm_ticks invalido' >&2; return 2 ;;
	esac

	if [ "$(uci -q get equipe_dashboard.main.starlink_mode 2>/dev/null)" = "1" ] || \
	   [ "$(uci -q get equipe_dashboard.settings.starlink_mode 2>/dev/null)" = "1" ]; then
		thr_ms=35
	fi

	local sec enabled iface base_dl base_ul state_file cur_dl cur_ul saved_base_dl saved_base_ul saved_high_streak high_streak=0
	local last_action="steady" load_dl_pct=0 load_ul_pct=0 delay_dl_ms=0 delay_ul_ms=0
	local min_dl max_dl min_ul max_ul new_dl new_ul step_dl step_ul qdisc_type
	local out_sec="wan1" out_dl=0 out_ul=0 out_base_dl=0 out_base_ul=0 out_action="steady" out_delay=0 out_load=0 out_streak=0 out_thr="$thr_ms"
	local sec_net sec_media sec_thr_ms

	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		enabled="$(uci -q get "sqm.$sec.enabled" || echo 0)"
		[ "$enabled" = "1" ] || continue
		iface="$(uci -q get "sqm.$sec.interface" || echo wan)"
		# WAN-24: respeitar ark_wan_media por WAN (Starlink/LTE/WISP usam limiar 35ms)
		sec_net="$(ark_network_for_sqm_section "$sec" 2>/dev/null || printf '%s' "$sec")"
		sec_media="$(_ark_sqm_wan_media "$sec_net" 2>/dev/null || echo auto)"
		sec_thr_ms="$thr_ms"
		case "$sec_media" in
			starlink_leo|lte_5g_fwa|wisp_radio) [ "$sec_thr_ms" -lt 35 ] && sec_thr_ms=35 ;;
		esac
		base_dl="$(uci -q get "sqm.$sec.download" || echo 0)"
		base_ul="$(uci -q get "sqm.$sec.upload" || echo 0)"
		[ "$base_dl" -gt 0 ] 2>/dev/null || base_dl=0
		[ "$base_ul" -gt 0 ] 2>/dev/null || base_ul=0
		[ "$base_dl" -gt 0 ] || [ "$base_ul" -gt 0 ] || continue

		state_file="${ARK_ROOT:-}/tmp/ark_autorate_${sec}.state"
		mkdir -p "$(dirname "$state_file")" 2>/dev/null || true
		cur_dl="$base_dl"
		cur_ul="$base_ul"
		saved_base_dl="$base_dl"
		saved_base_ul="$base_ul"
		saved_high_streak=0

		if [ -f "$state_file" ]; then
			saved_base_dl="$(awk -F= '/^base_dl=/{print $2}' "$state_file" 2>/dev/null || echo "$base_dl")"
			saved_base_ul="$(awk -F= '/^base_ul=/{print $2}' "$state_file" 2>/dev/null || echo "$base_ul")"
			if [ "$saved_base_dl" = "$base_dl" ] && [ "$saved_base_ul" = "$base_ul" ]; then
				cur_dl="$(awk -F= '/^cur_dl=/{print $2}' "$state_file" 2>/dev/null || echo "$base_dl")"
				cur_ul="$(awk -F= '/^cur_ul=/{print $2}' "$state_file" 2>/dev/null || echo "$base_ul")"
				saved_high_streak="$(awk -F= '/^high_streak=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
			fi
		fi
		case "$saved_high_streak" in ''|*[!0-9]*) saved_high_streak=0 ;; esac
		[ -n "$cur_dl" ] && [ "$cur_dl" -gt 0 ] 2>/dev/null || cur_dl="$base_dl"
		[ -n "$cur_ul" ] && [ "$cur_ul" -gt 0 ] 2>/dev/null || cur_ul="$base_ul"

		load_dl_pct="$override_load"
		load_ul_pct="$override_load"
		delay_dl_ms="$override_delay"
		delay_ul_ms="$override_delay"

		min_dl=$((base_dl * 35 / 100))
		[ "$min_dl" -lt 1000 ] && [ "$base_dl" -ge 1000 ] && min_dl=1000
		max_dl="$base_dl"
		min_ul=$((base_ul * 35 / 100))
		[ "$min_ul" -lt 500 ] && [ "$base_ul" -ge 500 ] && min_ul=500
		max_ul="$base_ul"

		new_dl="$cur_dl"
		new_ul="$cur_ul"
		high_streak="$saved_high_streak"
		last_action="steady"

		# 0. Escudo anti-apagao curto L2/OLT (ex: blackout periodico 93s <= 3s com 100% perda)
		if [ "$override_loss_pct" -eq 100 ] 2>/dev/null && [ "$override_blackout_sec" -le 3 ] 2>/dev/null; then
			last_action="hold_blackout"
		else
			local delay_exceeded=0 allow_down_cut=1
			if [ "$delay_dl_ms" -gt "$sec_thr_ms" ] 2>/dev/null || [ "$delay_ul_ms" -gt "$sec_thr_ms" ] 2>/dev/null; then
				delay_exceeded=1
				high_streak=$((saved_high_streak + 1))
				if [ "$high_streak" -lt "$override_confirm_ticks" ] 2>/dev/null; then
					allow_down_cut=0
					last_action="confirming_delay"
				fi
			else
				high_streak=0
			fi

			if [ "$delay_exceeded" = "0" ] || [ "$allow_down_cut" = "1" ]; then
				# 1. Bufferbloat / Congestion detected (delay > threshold): Multiplicative Decrease (-12%)
				if [ "$delay_dl_ms" -gt "$sec_thr_ms" ] 2>/dev/null; then
					new_dl=$((cur_dl * 88 / 100))
					[ "$new_dl" -lt "$min_dl" ] && new_dl="$min_dl"
					last_action="shaping_down"
				# 2. Motor 1 — Sondagem Ativa (Active Probing under high load >= 70% with clean latency): +5% step up
				elif [ "$load_dl_pct" -ge 70 ] 2>/dev/null && [ "$cur_dl" -lt "$max_dl" ]; then
					step_dl=$((cur_dl * 5 / 100))
					[ "$step_dl" -lt 500 ] && step_dl=500
					new_dl=$((cur_dl + step_dl))
					[ "$new_dl" -gt "$max_dl" ] && new_dl="$max_dl"
					last_action="probing_up"
				# 3. Motor 2 — Retorno Elastico Silencioso (Elastic Idle Recovery when load < 50%): +15% of base toward base_dl
				elif [ "$load_dl_pct" -lt 50 ] 2>/dev/null && [ "$cur_dl" -lt "$base_dl" ]; then
					step_dl=$((base_dl * 15 / 100))
					[ "$step_dl" -lt 1000 ] && step_dl=1000
					new_dl=$((cur_dl + step_dl))
					[ "$new_dl" -gt "$base_dl" ] && new_dl="$base_dl"
					last_action="elastic_recovery"
				fi

				if [ "$delay_ul_ms" -gt "$sec_thr_ms" ] 2>/dev/null; then
					new_ul=$((cur_ul * 88 / 100))
					[ "$new_ul" -lt "$min_ul" ] && new_ul="$min_ul"
					last_action="shaping_down"
				elif [ "$load_ul_pct" -ge 70 ] 2>/dev/null && [ "$cur_ul" -lt "$max_ul" ]; then
					step_ul=$((cur_ul * 5 / 100))
					[ "$step_ul" -lt 250 ] && step_ul=250
					new_ul=$((cur_ul + step_ul))
					[ "$new_ul" -gt "$max_ul" ] && new_ul="$max_ul"
					[ "$last_action" = "steady" ] && last_action="probing_up"
				elif [ "$load_ul_pct" -lt 50 ] 2>/dev/null && [ "$cur_ul" -lt "$base_ul" ]; then
					step_ul=$((base_ul * 15 / 100))
					[ "$step_ul" -lt 500 ] && step_ul=500
					new_ul=$((cur_ul + step_ul))
					[ "$new_ul" -gt "$base_ul" ] && new_ul="$base_ul"
					[ "$last_action" = "steady" ] && last_action="elastic_recovery"
				fi
			fi
		fi

		if [ -z "${ARK_ROOT:-}" ]; then
			local hfsc_scale=955 hfsc_rt_d="1ms"
			case "$iface" in pppoe*) hfsc_scale=940 ;; esac
			case "$sec_media" in
				starlink_leo|lte_5g_fwa|wisp_radio) hfsc_scale=920; hfsc_rt_d="3ms" ;;
				docsis) hfsc_scale=950; hfsc_rt_d="2ms" ;;
			esac
			if [ "$new_ul" != "$cur_ul" ] && [ "$new_ul" -gt 0 ]; then
				if tc qdisc show dev "$iface" 2>/dev/null | grep -q "hfsc"; then
					local eff_ul="$new_ul"
					[ "$new_ul" -ge 20000 ] && eff_ul=$((new_ul * hfsc_scale / 1000))
					tc class change dev "$iface" parent 1: classid 1:1 hfsc sc rate "${eff_ul}kbit" ul rate "${eff_ul}kbit" 2>/dev/null || true
					tc class change dev "$iface" parent 1:1 classid 1:10 hfsc rt m1 "$((eff_ul * 40 / 100))kbit" d "$hfsc_rt_d" m2 "$((eff_ul * 20 / 100))kbit" ls m2 "$((eff_ul * 20 / 100))kbit" ul rate "${eff_ul}kbit" 2>/dev/null || true
					tc class change dev "$iface" parent 1:1 classid 1:20 hfsc ls m2 "$((eff_ul * 70 / 100))kbit" ul rate "${eff_ul}kbit" 2>/dev/null || true
					tc class change dev "$iface" parent 1:1 classid 1:30 hfsc ls m2 "$((eff_ul * 10 / 100))kbit" ul rate "${eff_ul}kbit" 2>/dev/null || true
				else
					qdisc_type="cake"
					tc qdisc show dev "$iface" 2>/dev/null | grep -q "cake_mq" && qdisc_type="cake_mq"
					tc qdisc change dev "$iface" root "$qdisc_type" bandwidth "${new_ul}kbit" 2>/dev/null || true
				fi
			fi
			if [ "$new_dl" != "$cur_dl" ] && [ "$new_dl" -gt 0 ]; then
				if tc qdisc show dev "ifb4${iface}" 2>/dev/null | grep -q "hfsc"; then
					local eff_dl="$new_dl"
					[ "$new_dl" -ge 20000 ] && eff_dl=$((new_dl * hfsc_scale / 1000))
					tc class change dev "ifb4${iface}" parent 1: classid 1:1 hfsc sc rate "${eff_dl}kbit" ul rate "${eff_dl}kbit" 2>/dev/null || true
					tc class change dev "ifb4${iface}" parent 1:1 classid 1:10 hfsc rt m1 "$((eff_dl * 40 / 100))kbit" d "$hfsc_rt_d" m2 "$((eff_dl * 20 / 100))kbit" ls m2 "$((eff_dl * 20 / 100))kbit" ul rate "${eff_dl}kbit" 2>/dev/null || true
					tc class change dev "ifb4${iface}" parent 1:1 classid 1:20 hfsc ls m2 "$((eff_dl * 70 / 100))kbit" ul rate "${eff_dl}kbit" 2>/dev/null || true
					tc class change dev "ifb4${iface}" parent 1:1 classid 1:30 hfsc ls m2 "$((eff_dl * 10 / 100))kbit" ul rate "${eff_dl}kbit" 2>/dev/null || true
				else
					local ifb_qtype="cake"
					tc qdisc show dev "ifb4${iface}" 2>/dev/null | grep -q "cake_mq" && ifb_qtype="cake_mq"
					tc qdisc change dev "ifb4${iface}" root "$ifb_qtype" bandwidth "${new_dl}kbit" 2>/dev/null || true
				fi
			fi
		fi

		{
			printf 'sec=%s\n' "$sec"
			printf 'iface=%s\n' "$iface"
			printf 'base_dl=%d\n' "$base_dl"
			printf 'base_ul=%d\n' "$base_ul"
			printf 'cur_dl=%d\n' "$new_dl"
			printf 'cur_ul=%d\n' "$new_ul"
			printf 'last_action=%s\n' "$last_action"
			printf 'delay_ms=%d\n' "$delay_dl_ms"
			printf 'load_pct=%d\n' "$load_dl_pct"
			printf 'high_streak=%d\n' "$high_streak"
		} > "$state_file"

		out_sec="$sec"
		out_dl="$new_dl"
		out_ul="$new_ul"
		out_base_dl="$base_dl"
		out_base_ul="$base_ul"
		out_action="$last_action"
		out_delay="$delay_dl_ms"
		out_load="$load_dl_pct"
		out_streak="$high_streak"
		out_thr="$sec_thr_ms"
	done

	printf '{"ok":true,"section":"%s","cur_dl_kbps":%d,"cur_ul_kbps":%d,"base_dl_kbps":%d,"base_ul_kbps":%d,"action":"%s","delay_ms":%d,"load_pct":%d,"threshold_ms":%d,"high_streak":%d}\n' \
		"$out_sec" "$out_dl" "$out_ul" "$out_base_dl" "$out_base_ul" "$out_action" "$out_delay" "$out_load" "$out_thr" "$out_streak"
}

ark_sqm_autorate_status() {
	local req_sec="${1:-}" enabled=0 state_file="" cand_sec
	local cur_dl=0 cur_ul=0 base_dl=0 base_ul=0 last_action="idle" delay_ms=0 load_pct=0
	[ "$(uci -q get equipe_dashboard.settings.sqm_autorate 2>/dev/null || echo 0)" = "1" ] && enabled=1
	if [ -n "$req_sec" ]; then
		state_file="${ARK_ROOT:-}/tmp/ark_autorate_${req_sec}.state"
	else
		for cand_sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
			[ "$(uci -q get "sqm.$cand_sec.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
			if [ -f "${ARK_ROOT:-}/tmp/ark_autorate_${cand_sec}.state" ]; then
				state_file="${ARK_ROOT:-}/tmp/ark_autorate_${cand_sec}.state"
				break
			fi
		done
		[ -n "$state_file" ] || state_file="${ARK_ROOT:-}/tmp/ark_autorate_wan1.state"
	fi
	if [ -f "$state_file" ]; then
		cur_dl="$(awk -F= '/^cur_dl=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
		cur_ul="$(awk -F= '/^cur_ul=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
		base_dl="$(awk -F= '/^base_dl=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
		base_ul="$(awk -F= '/^base_ul=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
		last_action="$(awk -F= '/^last_action=/{print $2}' "$state_file" 2>/dev/null || echo idle)"
		delay_ms="$(awk -F= '/^delay_ms=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
		load_pct="$(awk -F= '/^load_pct=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
	fi
	printf '{"enabled":%s,"cur_dl_kbps":%d,"cur_ul_kbps":%d,"base_dl_kbps":%d,"base_ul_kbps":%d,"action":"%s","delay_ms":%d,"load_pct":%d}\n' \
		"$(bool "$enabled")" "$cur_dl" "$cur_ul" "$base_dl" "$base_ul" "$last_action" "$delay_ms" "$load_pct"
}

ark_sqm_verify_device() {
	local dev="$1" kind="$2" dump classes id
	dump="$(tc qdisc show dev "$dev" 2>/dev/null)" || return 1
	printf '%s\n' "$dump" | grep -Eq "^qdisc $kind .* root( |$)" || {
		echo "Raiz SQM ausente ou inesperada em $dev" >&2
		return 1
	}
	if [ "$kind" = "hfsc" ]; then
		for id in 10 20 30; do
			printf '%s\n' "$dump" | grep -Eq "^qdisc fq_codel .* parent 1:$id( |$)" || {
				echo "Folha FQ-CoDel ausente na classe 1:$id de $dev" >&2
				return 1
			}
		done
		classes="$(tc class show dev "$dev" 2>/dev/null)" || return 1
		for id in 1 10 20 30; do
			printf '%s\n' "$classes" | grep -Eq "^class hfsc 1:$id( |$)" || {
				echo "Classe HFSC 1:$id ausente em $dev" >&2
				return 1
			}
		done
	fi
	return 0
}

ark_sqm_verify_queues() {
	local sec dev kind script rate redirect ifb
	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		[ "$(uci -q get "sqm.$sec.enabled")" = "1" ] || continue
		dev="$(uci -q get "sqm.$sec.interface")"
		script="$(uci -q get "sqm.$sec.script")"
		case "$script" in
			ark_hfsc_fqcodel.qos) kind=hfsc ;;
			layer_cake.qos|piece_of_cake.qos) kind='(cake|cake_mq)' ;;
			*) continue ;; # Scripts externos possuem seu próprio contrato de validação.
		esac
		case "$dev" in
			pppoe-*) [ -d "${ARK_ROOT:-}/sys/class/net/$dev" ] || continue ;;
		esac
		rate="$(uci -q get "sqm.$sec.upload" || echo 0)"
		if [ "$rate" -gt 0 ] 2>/dev/null; then
			ark_sqm_verify_device "$dev" "$kind" || return 1
		fi
		rate="$(uci -q get "sqm.$sec.download" || echo 0)"
		if [ "$rate" -gt 0 ] 2>/dev/null; then
			redirect="$(tc filter show dev "$dev" parent ffff: 2>/dev/null)" || return 1
			ifb="$(printf '%s\n' "$redirect" | awk '/mirred/ {for(i=1;i<NF;i++) if($i=="device") {v=$(i+1); sub(/\).*/, "", v); print v; exit}}')"
			valid_net_device "$ifb" || { echo "Redirecionamento IFB ausente em $dev" >&2; return 1; }
			ark_sqm_verify_device "$ifb" "$kind" || return 1
		fi
	done
	return 0
}

ark_sqm_sync_memory_limits() {
	local sec script engine option current updated limit changed=0
	if [ "$(uci -q get sqm.ark_offload_snapshot)" = "state" ] && [ "$(uci -q get sqm.ark_offload_snapshot.enabled)" != "0" ]; then
		uci -q set sqm.ark_offload_snapshot.enabled=0 || return 1
		changed=1
	fi
	limit="$(ark_cake_memlimit)" || return 1
	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		[ "$(uci -q get "sqm.$sec.enabled")" = "1" ] || continue
		engine="$(uci -q get "sqm.$sec.ark_engine" || true)"
		[ "$engine" = "cake" ] || continue
		script="$(uci -q get "sqm.$sec.script" || true)"
		case "$script" in layer_cake.qos|piece_of_cake.qos) ;; *) continue ;; esac
		for option in eqdisc_opts iqdisc_opts; do
			current="$(uci -q get "sqm.$sec.$option" || true)"
			if printf '%s\n' "$current" | awk -v wanted="$limit" '
				{ for (i=1; i<=NF; i++) if ($i == "memlimit") { count++; if ($(i+1) == wanted) valid++; } }
				END { exit !(count == 1 && valid == 1) }'; then
				continue
			fi
			updated="$(printf '%s' "$current" | sed -E 's/(^|[[:space:]])memlimit[[:space:]]+[^[:space:]]+//g; s/[[:space:]]+$//')"
			updated="${updated:+$updated }memlimit $limit"
			uci -q set "sqm.$sec.$option=$updated" || return 1
			changed=1
		done
	done
	[ "$changed" = 0 ] || uci commit sqm || return 1
	return 0
}

_ark_sqm_sync_memlimit_after_promote() {
	local _ml_prev _ml_next
	_ml_prev="$(uci -q show sqm 2>/dev/null | grep -E '\.(e|i)qdisc_opts=' || true)"
	ark_sqm_sync_memory_limits >/dev/null 2>&1 || true
	_ml_next="$(uci -q show sqm 2>/dev/null | grep -E '\.(e|i)qdisc_opts=' || true)"
	if [ "$_ml_prev" != "$_ml_next" ] && uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		"${ARK_ROOT:-}/etc/init.d/sqm" restart >/dev/null 2>&1 || true
		ark_promote_cake_mq
	fi
}

get_sqm_resource_plan() {
	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
	local cores bytes ctinfo=0 mq=0
	cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || true)"
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -gt 0 ] || cores=1
	bytes="$(ark_qos_direction_budget_bytes)" || return 1
	ark_qos_module_present act_ctinfo && ctinfo=1
	ark_qos_mq_candidate && mq=1
	printf '{"cpu_cores":%s,"memory_total_kib":%s,"qos_total_ceiling_kib":%s,"shaper_units":%s,"per_instance_ceiling_bytes":%s,"cake_memlimit":"%s","hfsc_rt_bytes":%s,"hfsc_be_bytes":%s,"hfsc_bulk_bytes":%s,"capacity_measured":false,"ctinfo_module_present":%s,"cake_mq_candidate_present":%s,"capabilities_validated":false}\n' \
		"$cores" "$(ark_qos_memory_kb)" "$(ark_qos_total_budget_kb)" "$(ark_qos_shaper_units)" \
		"$bytes" "$(ark_qos_cake_memlimit)" "$((bytes / 4))" "$((bytes / 2))" "$((bytes / 4))" "$(bool "$ctinfo")" "$(bool "$mq")"
}

ark_sqm_restart_checked() {
	ark_sqm_sync_memory_limits || return 1
	"${ARK_ROOT:-}/etc/init.d/sqm" restart || return 1
	# O sandbox não instala qdiscs; o verificador é exercitado com saídas TC isoladas.
	[ -n "${ARK_ROOT:-}" ] || ark_sqm_verify_queues
}

ark_sqm_select_engine() {
	local engine="$1" stage old_engine network_section sqm_section wan_device count=0 failed=0
	stage="$(mktemp -d "${ARK_ROOT:-}/tmp/ark-sqm-select.XXXXXX")" || return 1
	if ! cp "${ARK_ROOT:-}/etc/config/sqm" "$stage/sqm"; then
		rmdir "$stage" 2>/dev/null || true
		return 1
	fi
	old_engine="$(uci -q get equipe_dashboard.settings.sqm_engine || printf '__unset__')"
	uci -q set equipe_dashboard.settings=dashboard || failed=1
	uci -q set "equipe_dashboard.settings.sqm_engine=$engine" || failed=1
	for network_section in $(active_wan_networks); do
		sqm_section="$(sqm_section_for_network "$network_section")" || continue
		wan_device="$(sqm_device_for_network "$network_section")"
		valid_net_device "$wan_device" || { failed=1; break; }
		ensure_sqm_section "$sqm_section" "$wan_device" || { failed=1; break; }
		ark_apply_sqm_engine_to_section "$sqm_section" "$engine" || { failed=1; break; }
		count=$((count + 1))
	done
	[ "$count" -gt 0 ] || failed=1
	[ "$failed" = "1" ] || uci commit sqm || failed=1
	if [ "$failed" = "0" ] && uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		ark_sqm_restart_checked >/dev/null 2>&1 || failed=1
	fi
	if [ "$failed" = "0" ]; then
		uci commit equipe_dashboard || failed=1
	fi
	if [ "$failed" = "1" ]; then
		# Reconstrói o estado anterior pelo serviço; não tenta executar dumps de TC.
		uci -q revert sqm 2>/dev/null || true
		cp "$stage/sqm" "${ARK_ROOT:-}/etc/config/sqm" || {
			echo "Falha ao restaurar SQM; snapshot preservado em $stage" >&2
			return 1
		}
		if [ "$old_engine" = "__unset__" ]; then
			uci -q delete equipe_dashboard.settings.sqm_engine 2>/dev/null || true
		else
			uci -q set "equipe_dashboard.settings.sqm_engine=$old_engine" || return 1
		fi
		uci commit equipe_dashboard || return 1
		if ark_sqm_restart_checked >/dev/null 2>&1; then
			ark_promote_cake_mq >/dev/null 2>&1 || true
			! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true; command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		else
			echo 'Falha tambem ao reconstruir o motor SQM anterior' >&2
		fi
		rm -f "$stage/sqm"; rmdir "$stage" 2>/dev/null || true
		echo 'Falha ao aplicar motor SQM; configuracao anterior restaurada' >&2
		return 1
	fi
	rm -f "$stage/sqm"; rmdir "$stage" 2>/dev/null || true
	ark_promote_cake_mq || return 1
	echo ok
}

ark_sqm_set_cake_ingress_mode() {
	local mode="$1" stage old_mode network_section sqm_section wan_device count=0 failed=0
	stage="$(mktemp -d "${ARK_ROOT:-}/tmp/ark-sqm-ingmode.XXXXXX")" || return 1
	if ! cp "${ARK_ROOT:-}/etc/config/sqm" "$stage/sqm"; then
		rmdir "$stage" 2>/dev/null || true
		return 1
	fi
	old_mode="$(uci -q get equipe_dashboard.settings.cake_ingress_mode || printf '__unset__')"
	uci -q set equipe_dashboard.settings=dashboard || failed=1
	uci -q set "equipe_dashboard.settings.cake_ingress_mode=$mode" || failed=1
	for network_section in $(active_wan_networks); do
		sqm_section="$(sqm_section_for_network "$network_section")" || continue
		wan_device="$(sqm_device_for_network "$network_section")"
		valid_net_device "$wan_device" || { failed=1; break; }
		uci -q get "sqm.$sqm_section" >/dev/null 2>&1 || uci -q set "sqm.$sqm_section=queue"
		uci -q set "sqm.$sqm_section.cake_ingress_mode=$mode" || { failed=1; break; }
		ensure_sqm_section "$sqm_section" "$wan_device" || { failed=1; break; }
		count=$((count + 1))
	done
	[ "$count" -gt 0 ] || failed=1
	[ "$failed" = "1" ] || uci commit sqm || failed=1
	if [ "$failed" = "0" ] && uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		ark_sqm_restart_checked >/dev/null 2>&1 || failed=1
	fi
	if [ "$failed" = "0" ]; then
		uci commit equipe_dashboard || failed=1
	fi
	if [ "$failed" = "1" ]; then
		uci -q revert sqm 2>/dev/null || true
		cp "$stage/sqm" "${ARK_ROOT:-}/etc/config/sqm" || {
			echo "Falha ao restaurar SQM; snapshot preservado em $stage" >&2
			return 1
		}
		if [ "$old_mode" = "__unset__" ]; then
			uci -q delete equipe_dashboard.settings.cake_ingress_mode 2>/dev/null || true
		else
			uci -q set "equipe_dashboard.settings.cake_ingress_mode=$old_mode" || return 1
		fi
		uci commit equipe_dashboard || return 1
		if ark_sqm_restart_checked >/dev/null 2>&1; then
			ark_promote_cake_mq >/dev/null 2>&1 || true
			! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true; command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		else
			echo 'Falha tambem ao reconstruir modo Ingress anterior' >&2
		fi
		rm -f "$stage/sqm"; rmdir "$stage" 2>/dev/null || true
		echo 'Falha ao aplicar modo de Download CAKE; configuracao anterior restaurada' >&2
		return 1
	fi
	rm -f "$stage/sqm"; rmdir "$stage" 2>/dev/null || true
	ark_promote_cake_mq || return 1
	echo ok
}

ark_sqm_disable_stale_queues() {
	local active_sections=" $1 " existing_section
	for existing_section in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		case "$active_sections" in
			*" $existing_section "*) ;;
			*) uci -q set "sqm.$existing_section.enabled=0" ;;
		esac
	done
}

ark_sqm_sync_feature_state() {
	local desired="$1"
	case "$desired" in 0|1) ;; *) return 1 ;; esac
	uci -q set equipe_dashboard.sqm=feature || return 1
	uci -q set "equipe_dashboard.sqm.enabled=$desired" || return 1
	uci -q set "equipe_dashboard.sqm.user_disabled=$((1 - desired))" || return 1
	uci commit equipe_dashboard || return 1
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
}

handle_sqm() {
	local wan_count submitted_sections active_sections waveform_aplus_override sqm_engine_override cake_ingress_mode_override gaming_ports_override packet_steering_override hybrid_flow_offload_override upload_only_override docsis_lld_compat_override sqm_local_low_rtt_override key value pair has_wan2_arg sqm_any_on prev_feat_en prev_feat_udis
	local section network_section device enabled download upload linklayer overhead eqdisc_opts iqdisc_opts target_sqm_dev sqm_stage sqm_cfg
	case "$1" in
	sqm-toggle)
		case "$2" in 0|1) ;; *) echo 'Estado SQM invalido' >&2; exit 2 ;; esac
		if [ "$2" = "1" ] && { ark_is_satellite_or_ap || ark_is_hub_mode; }; then
			echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2
		fi
		sqm_cfg="${ARK_ROOT:-}/etc/config/sqm"
		[ -f "$sqm_cfg" ] || sqm_cfg="/etc/config/sqm"
		[ -f "$sqm_cfg" ] || { echo 'SQM nao instalado' >&2; exit 3; }
		if [ "$2" = "1" ] && [ ! -x "${ARK_ROOT:-}/etc/init.d/sqm" ] && [ ! -x /etc/init.d/sqm ]; then
			echo 'Servico SQM indisponivel' >&2; exit 3
		fi
		sqm_stage="$(mktemp -d "${ARK_ROOT:-}/tmp/ark-sqm-tog.XXXXXX")" || return 1
		if ! cp "$sqm_cfg" "$sqm_stage/sqm" 2>/dev/null; then
			rmdir "$sqm_stage" 2>/dev/null || true
			return 1
		fi
		wan_count=0
		local has_nonzero_rate=0
		active_sections=' '
		for network_section in $(active_wan_networks); do
			sqm_section="$(sqm_section_for_network "$network_section")" || continue
			wan_device="$(sqm_device_for_network "$network_section")"
			valid_net_device "$wan_device" || { rm -rf "$sqm_stage" 2>/dev/null || true; echo "Dispositivo SQM invalido para $network_section" >&2; exit 2; }
			if [ "$2" = "1" ]; then
				local _cur_dl_tog _cur_ul_tog
				_cur_dl_tog="$(uci -q get "sqm.$sqm_section.download" 2>/dev/null || echo 0)"
				_cur_ul_tog="$(uci -q get "sqm.$sqm_section.upload" 2>/dev/null || echo 0)"
				case "$_cur_dl_tog" in ''|*[!0-9]*) _cur_dl_tog=0 ;; esac
				case "$_cur_ul_tog" in ''|*[!0-9]*) _cur_ul_tog=0 ;; esac
				if [ "$_cur_dl_tog" -eq 0 ] || [ "$_cur_ul_tog" -eq 0 ]; then
					ark_wan_sqm_sync_from_plan "$network_section"
					_cur_dl_tog="$(uci -q get "sqm.$sqm_section.download" 2>/dev/null || echo 0)"
					_cur_ul_tog="$(uci -q get "sqm.$sqm_section.upload" 2>/dev/null || echo 0)"
					case "$_cur_dl_tog" in ''|*[!0-9]*) _cur_dl_tog=0 ;; esac
					case "$_cur_ul_tog" in ''|*[!0-9]*) _cur_ul_tog=0 ;; esac
				fi
				if [ "$_cur_dl_tog" -gt 0 ] || [ "$_cur_ul_tog" -gt 0 ]; then
					has_nonzero_rate=1
				fi
			fi
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.enabled=$2"
			active_sections="${active_sections}${sqm_section} "
			wan_count=$((wan_count + 1))
		done
		if [ "$2" = "1" ] && [ "$wan_count" -eq 0 ]; then
			uci -q revert sqm 2>/dev/null || true
			cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
			rm -rf "$sqm_stage" 2>/dev/null || true
			echo 'Nenhuma WAN ativa encontrada' >&2; exit 3
		fi
		if [ "$2" = "1" ] && [ "$has_nonzero_rate" -eq 0 ]; then
			uci -q revert sqm 2>/dev/null || true
			cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
			rm -rf "$sqm_stage" 2>/dev/null || true
			printf '{"ok":false,"needs_rates":true,"error":"Defina a velocidade do seu plano antes de ativar o SQM."}\n'
			echo 'Defina a velocidade do seu plano antes de ativar o SQM.' >&2
			exit 2
		fi
		if [ "$2" = "0" ]; then
			ark_sqm_disable_stale_queues ' '
		else
			ark_sqm_disable_stale_queues "$active_sections"
		fi
		if ! uci commit sqm; then
			uci -q revert sqm 2>/dev/null || true
			cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
			rm -rf "$sqm_stage" 2>/dev/null || true
			return 1
		fi
		prev_feat_en="$(uci -q get equipe_dashboard.sqm.enabled 2>/dev/null || printf '__unset__')"
		prev_feat_udis="$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || printf '__unset__')"
		if ! ark_sqm_sync_feature_state "$2"; then
			uci -q revert sqm 2>/dev/null || true
			cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
			rm -rf "$sqm_stage" 2>/dev/null || true
			return 1
		fi
		if [ "$2" = 1 ]; then
			if ! "${ARK_ROOT:-}/etc/init.d/sqm" enable >/dev/null 2>&1 || ! ark_sqm_restart_checked; then
				uci -q revert sqm 2>/dev/null || true
				cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
				[ "$prev_feat_en" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.enabled || uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"
				[ "$prev_feat_udis" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.user_disabled || uci -q set "equipe_dashboard.sqm.user_disabled=$prev_feat_udis"
				uci -q commit equipe_dashboard 2>/dev/null || true
				rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
				rm -rf "$sqm_stage" 2>/dev/null || true
				return 1
			fi
		else
			if [ -x "${ARK_ROOT:-}/etc/init.d/sqm" ] || [ -x /etc/init.d/sqm ]; then
				if ! "${ARK_ROOT:-}/etc/init.d/sqm" stop >/dev/null 2>&1 || ! "${ARK_ROOT:-}/etc/init.d/sqm" disable >/dev/null 2>&1; then
					uci -q revert sqm 2>/dev/null || true
					cp "$sqm_stage/sqm" "$sqm_cfg" 2>/dev/null || true
					[ "$prev_feat_en" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.enabled || uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"
					[ "$prev_feat_udis" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.user_disabled || uci -q set "equipe_dashboard.sqm.user_disabled=$prev_feat_udis"
					uci -q commit equipe_dashboard 2>/dev/null || true
					rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
					rm -rf "$sqm_stage" 2>/dev/null || true
					return 1
				fi
			fi
		fi
		rm -rf "$sqm_stage" 2>/dev/null || true
		sync_sqm_flow_offload || return 1
		ark_promote_cake_mq
		echo ok
		;;
	sqm-engine-select)
		case "$2" in cake|hfsc_fq_codel) ;; *) echo 'Motor SQM invalido' >&2; exit 2 ;; esac
		if ark_is_satellite_or_ap || ark_is_hub_mode; then echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2; fi
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		ark_sqm_select_engine "$2"
		;;
	sqm-cake-ingress-mode)
		case "$2" in auto|turbo|full) ;; *) echo 'Modo de Download CAKE invalido' >&2; exit 2 ;; esac
		if ark_is_satellite_or_ap || ark_is_hub_mode; then echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2; fi
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		ark_sqm_set_cake_ingress_mode "$2"
		;;
	irqbalance-toggle)
		case "$2" in 0|1) ;; *) echo 'Estado do irqbalance invalido' >&2; exit 2 ;; esac
		installed irqbalance || { echo 'irqbalance nao instalado' >&2; exit 3; }
		if [ "$2" = 1 ] && ark_has_native_hw_queues; then
			echo 'IRQ Balance desnecessario e contraindicado neste hardware: a distribuicao de interrupcoes e aneis de DMA ja e realizada nativamente pelo silicio.' >&2
			exit 4
		fi
		uci -q set "irqbalance.irqbalance.enabled=$2"
		uci commit irqbalance
		if [ "$2" = 1 ]; then
			ark_clear_feature_user_disabled irqbalance || true
			/etc/init.d/irqbalance enable
			/etc/init.d/irqbalance restart
		else
			# SYS-20: marcar user_disabled ao desativar irqbalance
			ark_mark_feature_user_disabled irqbalance || true
			/etc/init.d/irqbalance stop
			/etc/init.d/irqbalance disable
		fi
		echo ok
		;;
	sqm-waveform-aplus)
		case "$2" in 0|1) ;; *) echo 'Estado Waveform A+ invalido' >&2; exit 2 ;; esac
		if ark_is_satellite_or_ap || ark_is_hub_mode; then echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2; fi
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		uci -q set equipe_dashboard.settings=dashboard
		uci -q set "equipe_dashboard.settings.waveform_aplus_mode=$2"
		uci commit equipe_dashboard 2>/dev/null || return 1
		mlim_aplus="$(ark_cake_memlimit)"
		for network_section in $(active_wan_networks); do
			sqm_section="$(sqm_section_for_network "$network_section")" || continue
			wan_device="$(sqm_device_for_network "$network_section")"
			valid_net_device "$wan_device" || continue
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.waveform_aplus=$2"
			if [ "$2" = "1" ]; then
				local cur_ll_ap cur_ov_ap cur_eq_ap cur_iq_ap media_ap _f_ap _fr_ap rec_ll_ap rec_ov_ap rec_mpu_ap rec_kw_ap ptm_ap=""
				cur_ll_ap="$(uci -q get "sqm.$sqm_section.linklayer" 2>/dev/null || echo '')"
				cur_ov_ap="$(uci -q get "sqm.$sqm_section.overhead" 2>/dev/null || echo '')"
				cur_eq_ap="$(uci -q get "sqm.$sqm_section.eqdisc_opts" 2>/dev/null || echo '')"
				cur_iq_ap="$(uci -q get "sqm.$sqm_section.iqdisc_opts" 2>/dev/null || echo '')"
				media_ap="$(_ark_sqm_wan_media "$network_section")"
				_f_ap="$(_ark_sqm_wan_framing "$network_section")"
				rec_ll_ap="${_f_ap%% *}"; _fr_ap="${_f_ap#* }"
				rec_ov_ap="${_fr_ap%% *}"; _fr_ap="${_fr_ap#* }"
				rec_mpu_ap="${_fr_ap%% *}"; rec_kw_ap="${_fr_ap#* }"
				ark_apply_sqm_engine_to_section "$sqm_section" "$(ark_get_sqm_engine)"
				uci -q set "sqm.$sqm_section.qdisc_advanced=1"
				uci -q set "sqm.$sqm_section.qdisc_really_really_advanced=1"
				uci -q set "sqm.$sqm_section.squash_dscp=1"
				uci -q set "sqm.$sqm_section.squash_ingress=1"
				uci -q set "sqm.$sqm_section.ingress_ecn=ECN"
				uci -q set "sqm.$sqm_section.egress_ecn=NOECN"
				if [ "$cur_ll_ap" = "atm" ] || [ "$rec_ll_ap" = "atm" ]; then
					uci -q set "sqm.$sqm_section.linklayer=atm"
					if [ -n "$cur_ov_ap" ] && [ "$cur_ov_ap" != "0" ]; then
						uci -q set "sqm.$sqm_section.overhead=$cur_ov_ap"
					else
						uci -q set "sqm.$sqm_section.overhead=${rec_ov_ap:-44}"
					fi
					uci -q delete "sqm.$sqm_section.tcMPU"
					uci -q delete "sqm.$sqm_section.mpu"
				else
					local eff_mpu_ap="${rec_mpu_ap:-64}"
					case "$eff_mpu_ap" in ''|0|*[!0-9]*) eff_mpu_ap=64 ;; esac
					uci -q set "sqm.$sqm_section.linklayer=${rec_ll_ap:-ethernet}"
					uci -q set "sqm.$sqm_section.overhead=${rec_ov_ap:-18}"
					uci -q set "sqm.$sqm_section.linklayer_advanced=1"
					uci -q set "sqm.$sqm_section.tcMTU=2047"
					uci -q set "sqm.$sqm_section.tcTSIZE=512"
					uci -q set "sqm.$sqm_section.tcMPU=$eff_mpu_ap"
					uci -q set "sqm.$sqm_section.mpu=$eff_mpu_ap"
					uci -q set "sqm.$sqm_section.linklayer_adaptation_mechanism=default"
				fi
				if [ "$rec_kw_ap" = "ptm" ] || [ "$media_ap" = "vdsl_ptm" ] || { [ "$media_ap" = "auto" ] && { _ark_opt_has "$cur_eq_ap" "ptm" || _ark_opt_has "$cur_iq_ap" "ptm"; }; }; then
					ptm_ap="ptm"
				fi
				down_aplus="$(uci -q get "sqm.$sqm_section.download" || echo 0)"
				up_aplus="$(uci -q get "sqm.$sqm_section.upload" || echo 0)"
				ack_aplus="$(ark_sqm_ack_filter_opt "$down_aplus" "$up_aplus" "$network_section")"
				irtt_aplus="$(ark_sqm_ingress_rtt_opt "$down_aplus" "$network_section")"
				imode_aplus="$(ark_sqm_ingress_mode_opt "$down_aplus" "$network_section")"
				local egso_ap igso_ap ewash_ap
				egso_ap="$(ark_sqm_gso_opt "$up_aplus")"
				igso_ap="$(ark_sqm_gso_opt "$down_aplus")"
				ewash_ap="$(ark_sqm_egress_wash_opt "$network_section")"
				eq_aplus="$(printf 'diffserv4 nat dual-srchost %s %s %s %s memlimit %s' "$ack_aplus" "$ewash_ap" "$egso_ap" "$ptm_ap" "$mlim_aplus" | tr -s ' ' | sed 's/^ //; s/ $//')"
				if ark_cake_use_besteffort_ingress "$sqm_section" "$down_aplus"; then
					iq_aplus="$(printf 'besteffort flows nonat wash %s %s %s %s memlimit %s' "$igso_ap" "$imode_aplus" "$irtt_aplus" "$ptm_ap" "$mlim_aplus" | tr -s ' ' | sed 's/^ //; s/ $//')"
				else
					iq_aplus="$(printf 'diffserv4 nat dual-dsthost wash %s %s %s %s memlimit %s' "$igso_ap" "$imode_aplus" "$irtt_aplus" "$ptm_ap" "$mlim_aplus" | tr -s ' ' | sed 's/^ //; s/ $//')"
				fi
				uci -q set "sqm.$sqm_section.eqdisc_opts=$eq_aplus"
				uci -q set "sqm.$sqm_section.iqdisc_opts=$iq_aplus"
			fi
		done
		uci commit sqm || return 1
		if [ "$2" = "1" ] && [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-hardware-tune ]; then
			rm -f /tmp/ark-hardware-tune.ts 2>/dev/null || true
			/etc/init.d/ark-hardware-tune reload >/dev/null 2>&1 || true
		fi
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
			ark_sqm_restart_checked >/dev/null 2>&1 || return 1
		fi
		ark_promote_cake_mq
		echo ok
		;;
	sqm-gaming-ports)
		case "$2" in 0|1) ;; *) echo 'Estado Gaming Ports invalido' >&2; exit 2 ;; esac
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		uci -q set equipe_dashboard.settings=dashboard
		uci -q set "equipe_dashboard.settings.sqm_gaming_ports=$2"
		uci commit equipe_dashboard 2>/dev/null || return 1
		for network_section in $(active_wan_networks); do
			sqm_section="$(sqm_section_for_network "$network_section")" || continue
			wan_device="$(sqm_device_for_network "$network_section")"
			valid_net_device "$wan_device" || continue
			ensure_sqm_section "$sqm_section" "$wan_device"
			uci -q set "sqm.$sqm_section.gaming_ports=$2"
		done
		for existing_section in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\(wan[0-9]*\)=queue$/\1/p'); do
			uci -q set "sqm.$existing_section.gaming_ports=$2"
		done
		uci commit sqm 2>/dev/null || true
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
			ark_sync_gaming_ports_and_bql "1"
		else
			ark_sync_gaming_ports_and_bql "0"
		fi
		echo ok
		;;
	sqm-packet-steering)
		case "$2" in 0|1) ;; *) echo 'Estado Packet Steering invalido' >&2; exit 2 ;; esac
		uci -q set equipe_dashboard.settings=dashboard
		uci -q set "equipe_dashboard.settings.sqm_packet_steering=$2"
		uci commit equipe_dashboard 2>/dev/null || return 1
		if [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; then
			for network_section in $(active_wan_networks); do
				sqm_section="$(sqm_section_for_network "$network_section")" || continue
				wan_device="$(sqm_device_for_network "$network_section")"
				valid_net_device "$wan_device" || continue
				ensure_sqm_section "$sqm_section" "$wan_device"
				uci -q set "sqm.$sqm_section.packet_steering=$2"
			done
			for existing_section in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\(wan[0-9]*\)=queue$/\1/p'); do
				uci -q set "sqm.$existing_section.packet_steering=$2"
			done
			uci commit sqm 2>/dev/null || true
		fi
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
		command -v ark_sync_packet_steering >/dev/null 2>&1 && ark_sync_packet_steering
		ark_sync_gaming_ports_and_bql
		echo ok
		;;
	sqm-save-v2)
		if ark_is_satellite_or_ap || ark_is_hub_mode; then echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2; fi
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		shift
		wan_count=0
		submitted_sections=' '
		waveform_aplus_override=""
		sqm_engine_override=""
		cake_ingress_mode_override=""
		gaming_ports_override=""
		packet_steering_override=""
		hybrid_flow_offload_override=""
		hybrid_wifi_mode_override=""
		hybrid_wifi_dl_kbps_override=""
		ark_kernel_accel_override=""
		upload_only_override=""
		docsis_lld_compat_override=""
		sqm_local_low_rtt_override=""
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				wan)
					wan_fields="$(printf '%s' "$value" | awk -F'|' '{print NF}')"
					[ "$wan_fields" -ge 6 ] && [ "$wan_fields" -le 10 ] || { echo 'Perfil WAN SQM invalido' >&2; exit 2; }
					section="$(printf '%s' "$value" | cut -d '|' -f1)"; network_section="$(printf '%s' "$value" | cut -d '|' -f2)"; device="$(printf '%s' "$value" | cut -d '|' -f3)"; enabled="$(printf '%s' "$value" | cut -d '|' -f4)"; download="$(printf '%s' "$value" | cut -d '|' -f5)"; upload="$(printf '%s' "$value" | cut -d '|' -f6)"
					val_linklayer="$(printf '%s' "$value" | cut -d '|' -f7)"
					val_overhead="$(printf '%s' "$value" | cut -d '|' -f8)"
					val_eqdisc="$(printf '%s' "$value" | cut -d '|' -f9)"
					val_iqdisc="$(printf '%s' "$value" | cut -d '|' -f10)"
					[ -n "$download" ] || download=0
					[ -n "$upload" ] || upload=0
					printf '%s' "$section" | grep -Eq '^(wan[0-9]+|wwan[0-9]*|wan_[0-9]+)$' || { echo 'Secao SQM WAN invalida' >&2; exit 2; }
					printf '%s' "$network_section" | grep -Eq '^(wan[0-9]*|wwan[0-9]*|wan_[0-9]+)$' || { echo 'Interface logica WAN invalida' >&2; exit 2; }
					expected_section="$(sqm_section_for_network "$network_section")" || { echo 'Mapeamento SQM invalido' >&2; exit 2; }
					[ "$section" = "$expected_section" ] || { echo 'Secao SQM nao corresponde a WAN' >&2; exit 2; }
					[ "$(uci -q get "network.$network_section")" = interface ] || { echo "WAN $network_section nao configurada" >&2; exit 2; }
					case "$(uci -q get "network.$network_section.proto")" in dhcp|dhcpv6|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa) ;; *) echo "WAN $network_section inativa" >&2; exit 2 ;; esac
					valid_net_device "$device" || { echo "Dispositivo SQM invalido para $network_section" >&2; exit 2; }
					expected_device="$(sqm_device_for_network "$network_section")"
					network_device="$(uci -q get "network.$network_section.device")"
					[ "$device" = "$expected_device" ] || [ "$device" = "$network_device" ] || [ "$device" = "$network_section" ] || { echo "Dispositivo SQM nao corresponde a $network_section" >&2; exit 2; }
					case "$enabled" in 0|1) ;; *) echo 'Estado SQM invalido' >&2; exit 2 ;; esac
					valid_sqm_rate "$download" && valid_sqm_rate "$upload" || { echo 'Velocidade SQM invalida' >&2; exit 2; }
					# WAN-09: rejeitar fila SQM ativada com download=0 e upload=0 (evita desligar PPE sem qdisc ativo)
					if [ "$enabled" = "1" ] && [ "$download" -eq 0 ] 2>/dev/null && [ "$upload" -eq 0 ] 2>/dev/null; then
						echo 'Defina a velocidade de download ou upload antes de ativar o SQM.' >&2
						exit 2
					fi
					case "$val_linklayer" in ''|none|ethernet|atm) ;; *) echo 'Camada de enlace SQM invalida' >&2; exit 2 ;; esac
					if [ -n "$val_overhead" ]; then
						valid_int_range "$val_overhead" -64 256 || { echo 'Overhead SQM invalido' >&2; exit 2; }
					fi
					valid_sqm_opts "$val_eqdisc" || { echo 'Opcoes qdisc egress SQM invalidas' >&2; exit 2; }
					valid_sqm_opts "$val_iqdisc" || { echo 'Opcoes qdisc ingress SQM invalidas' >&2; exit 2; }
					wan_count=$((wan_count + 1))
					case "$submitted_sections" in
						*" $section "*) ;;
						*) submitted_sections="${submitted_sections}${section} " ;;
					esac
					;;
				guest_download|guest_upload)
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade visitante invalida' >&2; exit 2; }
					;;
				waveform_aplus)
					case "$value" in 0|1) waveform_aplus_override="$value" ;; *) echo 'Estado Waveform A+ invalido' >&2; exit 2 ;; esac
					;;
				sqm_engine)
					case "$value" in cake|hfsc_fq_codel) sqm_engine_override="$value" ;; *) echo 'Motor SQM invalido' >&2; exit 2 ;; esac
					;;
				cake_ingress_mode)
					case "$value" in auto|turbo|full) cake_ingress_mode_override="$value" ;; *) echo 'Modo de Download CAKE invalido' >&2; exit 2 ;; esac
					;;
				gaming_ports)
					case "$value" in 0|1) gaming_ports_override="$value" ;; *) echo 'Estado Gaming Ports invalido' >&2; exit 2 ;; esac
					;;
				packet_steering)
					case "$value" in 0|1) packet_steering_override="$value" ;; *) echo 'Estado Packet Steering invalido' >&2; exit 2 ;; esac
					;;
				hybrid_flow_offload)
					case "$value" in
						0) hybrid_flow_offload_override="0" ;;
						1|auto) hybrid_flow_offload_override="auto" ;;
						2|force) hybrid_flow_offload_override="force" ;;
						*) echo 'Estado Hybrid Flow Offload invalido' >&2; exit 2 ;;
					esac
					;;
				hybrid_wifi_mode)
					case "$value" in
						fast|sqm) hybrid_wifi_mode_override="$value" ;;
						*) echo 'Modo Wi-Fi Hibrido invalido' >&2; exit 2 ;;
					esac
					;;
				hybrid_wifi_dl_kbps)
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade Wi-Fi SQM invalida' >&2; exit 2; }
					hybrid_wifi_dl_kbps_override="$value"
					;;
				ark_kernel_accel)
					case "$value" in
						auto|1) ark_kernel_accel_override="auto" ;;
						off|0) ark_kernel_accel_override="off" ;;
						*) echo 'Modo Kernel ARK invalido' >&2; exit 2 ;;
					esac
					;;
				upload_only)
					case "$value" in 0|1) upload_only_override="$value" ;; *) echo 'Estado Upload-Only invalido' >&2; exit 2 ;; esac
					;;
				docsis_lld_compat)
					case "$value" in 0|1) docsis_lld_compat_override="$value" ;; *) echo 'Estado DOCSIS LLD invalido' >&2; exit 2 ;; esac
					;;
				sqm_local_low_rtt)
					case "$value" in 0|1) sqm_local_low_rtt_override="$value" ;; *) echo 'Estado Local Low RTT invalido' >&2; exit 2 ;; esac
					;;
				plan)
					local p_fields p_sec p_dl p_ul p_mode
					p_fields="$(printf '%s' "$value" | awk -F'|' '{print NF}')"
					[ "$p_fields" -eq 4 ] || { echo 'Perfil de plano WAN SQM invalido' >&2; exit 2; }
					p_sec="$(printf '%s' "$value" | cut -d '|' -f1)"
					p_dl="$(printf '%s' "$value" | cut -d '|' -f2)"
					p_ul="$(printf '%s' "$value" | cut -d '|' -f3)"
					p_mode="$(printf '%s' "$value" | cut -d '|' -f4)"
					[ -n "$p_dl" ] || p_dl=0
					[ -n "$p_ul" ] || p_ul=0
					case "$p_sec" in wan[0-9]*|wwan*|wan_*) ;; *) echo 'Secao de plano SQM invalida' >&2; exit 2 ;; esac
					valid_sqm_rate "$p_dl" && valid_sqm_rate "$p_ul" || { echo 'Velocidade de plano SQM invalida' >&2; exit 2; }
					ark_valid_margin_mode "$p_mode" || { echo 'Modo de margem SQM invalido' >&2; exit 2; }
					;;
				*) echo "Campo SQM invalido: $key" >&2; exit 2 ;;
			esac
		done
		if [ "$wan_count" -eq 0 ] && [ -z "$hybrid_flow_offload_override" ] && [ -z "$hybrid_wifi_mode_override" ] && [ -z "$hybrid_wifi_dl_kbps_override" ] && [ -z "$ark_kernel_accel_override" ] && [ -z "$upload_only_override" ] && [ -z "$docsis_lld_compat_override" ] && [ -z "$sqm_local_low_rtt_override" ]; then
			echo 'Nenhuma WAN enviada para o SQM' >&2; exit 2
		fi
		# WAN-09: validar tambem upload_only=1 com upload=0 em fila ativa
		if [ "$upload_only_override" = "1" ] && [ "$wan_count" -gt 0 ]; then
			for pair in "$@"; do
				key="${pair%%=*}"; value="${pair#*=}"
				if [ "$key" = "wan" ]; then
					_chk_en="$(printf '%s' "$value" | cut -d '|' -f4)"
					_chk_ul="$(printf '%s' "$value" | cut -d '|' -f6)"
					[ -n "$_chk_ul" ] || _chk_ul=0
					if [ "$_chk_en" = "1" ] && [ "$_chk_ul" -eq 0 ] 2>/dev/null; then
						echo 'Defina a velocidade de upload antes de ativar o SQM Upload-Only.' >&2
						exit 2
					fi
				fi
			done
		fi
		if [ -n "$waveform_aplus_override" ]; then
			uci -q set equipe_dashboard.settings=dashboard
			uci -q set "equipe_dashboard.settings.waveform_aplus_mode=$waveform_aplus_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$sqm_engine_override" ]; then
			uci -q set equipe_dashboard.settings=dashboard
			uci -q set "equipe_dashboard.settings.sqm_engine=$sqm_engine_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$cake_ingress_mode_override" ]; then
			uci -q set equipe_dashboard.settings=dashboard
			uci -q set "equipe_dashboard.settings.cake_ingress_mode=$cake_ingress_mode_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$gaming_ports_override" ]; then
			uci -q set equipe_dashboard.settings=dashboard
			uci -q set "equipe_dashboard.settings.sqm_gaming_ports=$gaming_ports_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$packet_steering_override" ]; then
			uci -q set equipe_dashboard.settings=dashboard
			uci -q set "equipe_dashboard.settings.sqm_packet_steering=$packet_steering_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$docsis_lld_compat_override" ]; then
			uci -q set equipe_dashboard.main=settings
			uci -q set "equipe_dashboard.main.docsis_lld_compat=$docsis_lld_compat_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$sqm_local_low_rtt_override" ]; then
			uci -q set equipe_dashboard.main=settings
			uci -q set "equipe_dashboard.main.sqm_local_low_rtt=$sqm_local_low_rtt_override"
			uci commit equipe_dashboard 2>/dev/null || return 1
		fi
		if [ -n "$hybrid_flow_offload_override" ] || [ -n "$hybrid_wifi_mode_override" ] || [ -n "$hybrid_wifi_dl_kbps_override" ] || [ -n "$ark_kernel_accel_override" ]; then
			[ -f "${ARK_ROOT:-}/etc/config/equipe_perf" ] || touch "${ARK_ROOT:-}/etc/config/equipe_perf" 2>/dev/null || true
			uci -q set equipe_perf.settings=settings
			[ -n "$hybrid_flow_offload_override" ] && uci -q set "equipe_perf.settings.hybrid_flow_offload=$hybrid_flow_offload_override"
			[ -n "$hybrid_wifi_mode_override" ] && uci -q set "equipe_perf.settings.hybrid_wifi_mode=$hybrid_wifi_mode_override"
			[ -n "$hybrid_wifi_dl_kbps_override" ] && uci -q set "equipe_perf.settings.hybrid_wifi_dl_kbps=$hybrid_wifi_dl_kbps_override"
			[ -n "$ark_kernel_accel_override" ] && uci -q set "equipe_perf.settings.ark_kernel_accel=$ark_kernel_accel_override"
			uci commit equipe_perf 2>/dev/null || return 1
			if [ -n "$ark_kernel_accel_override" ]; then
				[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" ] && ! command -v ark_kernel_mtk_sysfs_sync >/dev/null 2>&1 && . "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" 2>/dev/null || true
				command -v ark_kernel_mtk_sysfs_sync >/dev/null 2>&1 && ark_kernel_mtk_sysfs_sync
				rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" 2>/dev/null || true
			fi
		fi
		if [ "$wan_count" -eq 0 ]; then
			if [ -n "$upload_only_override" ]; then
				local _uo_w _uo_s _uo_d
				for _uo_w in $(active_wan_networks 2>/dev/null); do
					_uo_s="$(sqm_section_for_network "$_uo_w" 2>/dev/null || true)"
					[ -n "$_uo_s" ] && uci -q get "sqm.$_uo_s" >/dev/null 2>&1 || continue
					_uo_d="$(sqm_device_for_network "$_uo_w" 2>/dev/null || uci -q get "sqm.$_uo_s.interface" 2>/dev/null || true)"
					if [ "$upload_only_override" = "1" ]; then
						uci -q set "sqm.$_uo_s.download=0"
						uci -q set "sqm.$_uo_s.ark_dl_unlimited=1"
					else
						uci -q set "sqm.$_uo_s.ark_dl_unlimited=0"
					fi
					[ -n "$_uo_d" ] && ensure_sqm_section "$_uo_s" "$_uo_d"
				done
				uci commit sqm 2>/dev/null || true
				if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
					ark_sqm_restart_checked >/dev/null 2>&1 || true
				fi
			fi
			if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
			fi
			command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
			ark_promote_cake_mq
			if [ -n "$ark_kernel_accel_override" ] || [ -n "$upload_only_override" ]; then
				_ark_sqm_sync_memlimit_after_promote
			fi
			echo ok
			return 0
		fi
		local _sqm_cfg_path="${ARK_ROOT:-}/etc/config/sqm"
		local _sqm_bak=""
		if [ -f "$_sqm_cfg_path" ]; then
			_sqm_bak="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/ark-sqm-save.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/ark-sqm-save.$$")"
			( umask 077; cp -f "$_sqm_cfg_path" "$_sqm_bak" 2>/dev/null ) || _sqm_bak=""
		fi
		# Disable stale queues that belonged to WANs removed or converted back
		# to LAN. Otherwise SQM could keep shaping an old physical LAN device.
		for existing_section in $(uci -q show sqm 2>/dev/null | sed -En 's/^sqm\.(wan[0-9]*|wwan[0-9]*|wan_[0-9]*)=queue$/\1/p'); do
			case "$submitted_sections" in
				*" $existing_section "*) ;;
				*) uci -q set "sqm.$existing_section.enabled=0" ;;
			esac
		done
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				wan)
					section="$(printf '%s' "$value" | cut -d '|' -f1)"
					net_name="$(printf '%s' "$value" | cut -d '|' -f2)"
					device="$(printf '%s' "$value" | cut -d '|' -f3)"
					enabled="$(printf '%s' "$value" | cut -d '|' -f4)"
					download="$(printf '%s' "$value" | cut -d '|' -f5)"
					upload="$(printf '%s' "$value" | cut -d '|' -f6)"
					linklayer="$(printf '%s' "$value" | cut -d '|' -f7)"
					overhead="$(printf '%s' "$value" | cut -d '|' -f8)"
					eqdisc_opts="$(printf '%s' "$value" | cut -d '|' -f9)"
					iqdisc_opts="$(printf '%s' "$value" | cut -d '|' -f10)"
					[ -n "$download" ] || download=0
					[ -n "$upload" ] || upload=0
					if [ "$upload_only_override" = "1" ]; then
						download=0
					fi
					if [ -n "$net_name" ]; then
						target_sqm_dev="$(sqm_device_for_network "$net_name" 2>/dev/null || true)"
						[ -n "$target_sqm_dev" ] && device="$target_sqm_dev"
					fi
					local cur_ll_pre cur_ov_pre cur_eq_pre cur_iq_pre media_sv _f_sv _fr_sv rec_ll_sv rec_ov_sv rec_mpu_sv rec_kw_sv ptm_sv="" eff_wf_sv
					cur_ll_pre="$(uci -q get "sqm.$section.linklayer" 2>/dev/null || echo '')"
					cur_ov_pre="$(uci -q get "sqm.$section.overhead" 2>/dev/null || echo '')"
					cur_eq_pre="$(uci -q get "sqm.$section.eqdisc_opts" 2>/dev/null || echo '')"
					cur_iq_pre="$(uci -q get "sqm.$section.iqdisc_opts" 2>/dev/null || echo '')"
					media_sv="$(_ark_sqm_wan_media "${net_name:-$section}")"
					_f_sv="$(_ark_sqm_wan_framing "${net_name:-$section}")"
					rec_ll_sv="${_f_sv%% *}"; _fr_sv="${_f_sv#* }"
					rec_ov_sv="${_fr_sv%% *}"; _fr_sv="${_fr_sv#* }"
					rec_mpu_sv="${_fr_sv%% *}"; rec_kw_sv="${_fr_sv#* }"
					# WAN-09: nao reutilizar ptm antigo do UCI (evita armadilha ptm pegajosa ao mudar para ethernet)
					if [ "$rec_kw_sv" = "ptm" ] || [ "$media_sv" = "vdsl_ptm" ] || _ark_opt_has "$eqdisc_opts" "ptm" || _ark_opt_has "$iqdisc_opts" "ptm"; then
						ptm_sv="ptm"
					fi
					uci -q get "sqm.$section" >/dev/null 2>&1 || uci -q set "sqm.$section=queue"
					uci -q set "sqm.$section.download=$download"
					uci -q set "sqm.$section.upload=$upload"
					if [ "$upload_only_override" = "1" ]; then
						uci -q set "sqm.$section.ark_dl_unlimited=1"
					elif [ "$upload_only_override" = "0" ] || [ "${download:-0}" -gt 0 ] 2>/dev/null; then
						uci -q set "sqm.$section.ark_dl_unlimited=0"
					fi
					if [ -n "$waveform_aplus_override" ]; then
						uci -q set "sqm.$section.waveform_aplus=$waveform_aplus_override"
					fi
					eff_wf_sv="${waveform_aplus_override:-$(uci -q get "sqm.$section.waveform_aplus" 2>/dev/null || uci -q get equipe_dashboard.settings.waveform_aplus_mode 2>/dev/null || echo 1)}"
					if [ -n "$sqm_engine_override" ]; then
						ark_apply_sqm_engine_to_section "$section" "$sqm_engine_override"
					fi
					if [ -n "$cake_ingress_mode_override" ]; then
						uci -q set "sqm.$section.cake_ingress_mode=$cake_ingress_mode_override"
					fi
					ensure_sqm_section "$section" "$device"
					uci -q set "sqm.$section.enabled=$enabled"
					local ack_save irtt_save imode_save egso_save igso_save ewash_save
					ack_save="$(ark_sqm_ack_filter_opt "$download" "$upload" "${net_name:-$section}")"
					irtt_save="$(ark_sqm_ingress_rtt_opt "$download" "${net_name:-$section}")"
					imode_save="$(ark_sqm_ingress_mode_opt "$download" "${net_name:-$section}")"
					egso_save="$(ark_sqm_gso_opt "$upload")"
					igso_save="$(ark_sqm_gso_opt "$download")"
					ewash_save="$(ark_sqm_egress_wash_opt "${net_name:-$section}")"
					if [ -n "$gaming_ports_override" ]; then
						uci -q set "sqm.$section.gaming_ports=$gaming_ports_override"
					fi
					if [ -n "$packet_steering_override" ]; then
						uci -q set "sqm.$section.packet_steering=$packet_steering_override"
					fi
					if [ "$waveform_aplus_override" = "1" ]; then
						local mlim_save="$(ark_cake_memlimit)"
						ark_apply_sqm_engine_to_section "$section" "${sqm_engine_override:-$(ark_get_sqm_engine)}"
						uci -q set "sqm.$section.qdisc_advanced=1"
						uci -q set "sqm.$section.qdisc_really_really_advanced=1"
						uci -q set "sqm.$section.squash_dscp=1"
						uci -q set "sqm.$section.squash_ingress=1"
						uci -q set "sqm.$section.ingress_ecn=ECN"
						uci -q set "sqm.$section.egress_ecn=NOECN"
						if [ "$linklayer" = "atm" ] || [ "$cur_ll_pre" = "atm" ] || [ "$rec_ll_sv" = "atm" ]; then
							uci -q set "sqm.$section.linklayer=atm"
							if [ -n "$overhead" ] && [ "$overhead" != "0" ]; then
								uci -q set "sqm.$section.overhead=$overhead"
							elif [ -n "$cur_ov_pre" ] && [ "$cur_ov_pre" != "0" ]; then
								uci -q set "sqm.$section.overhead=$cur_ov_pre"
							else
								uci -q set "sqm.$section.overhead=${rec_ov_sv:-44}"
							fi
							uci -q delete "sqm.$section.tcMPU"
							uci -q delete "sqm.$section.mpu"
						else
							local eff_mpu_sv="${rec_mpu_sv:-64}" eff_ov_sv="${rec_ov_sv:-18}"
							case "$eff_mpu_sv" in ''|0|*[!0-9]*) eff_mpu_sv=64 ;; esac
							# WAN-09: preservar overhead escolhido explicitamente pelo usuario para PTM
							if [ "$ptm_sv" = "ptm" ] && [ -n "$overhead" ] && [ "$overhead" != "0" ]; then
								eff_ov_sv="$overhead"
							fi
							uci -q set "sqm.$section.linklayer=${rec_ll_sv:-ethernet}"
							uci -q set "sqm.$section.overhead=$eff_ov_sv"
							uci -q set "sqm.$section.linklayer_advanced=1"
							uci -q set "sqm.$section.tcMTU=2047"
							uci -q set "sqm.$section.tcTSIZE=512"
							uci -q set "sqm.$section.tcMPU=$eff_mpu_sv"
							uci -q set "sqm.$section.mpu=$eff_mpu_sv"
							uci -q set "sqm.$section.linklayer_adaptation_mechanism=default"
						fi
						eqdisc_opts="$(printf 'diffserv4 nat dual-srchost %s %s %s %s memlimit %s' "$ack_save" "$ewash_save" "$egso_save" "$ptm_sv" "$mlim_save" | tr -s ' ' | sed 's/^ //; s/ $//')"
						if ark_cake_use_besteffort_ingress "$section" "$download"; then
							iqdisc_opts="$(printf 'besteffort flows nonat wash %s %s %s %s memlimit %s' "$igso_save" "$imode_save" "$irtt_save" "$ptm_sv" "$mlim_save" | tr -s ' ' | sed 's/^ //; s/ $//')"
						else
							iqdisc_opts="$(printf 'diffserv4 nat dual-dsthost wash %s %s %s %s memlimit %s' "$igso_save" "$imode_save" "$irtt_save" "$ptm_sv" "$mlim_save" | tr -s ' ' | sed 's/^ //; s/ $//')"
						fi
						uci -q set "sqm.$section.eqdisc_opts=$eqdisc_opts"
						uci -q set "sqm.$section.iqdisc_opts=$iqdisc_opts"
					else
						if [ "$linklayer" = "none" ] || [ -z "$linklayer" ]; then
							if [ "$rec_ll_sv" = "atm" ] && [ -z "$linklayer" ]; then
								uci -q set "sqm.$section.linklayer=atm"
								uci -q set "sqm.$section.overhead=${rec_ov_sv:-44}"
								uci -q delete "sqm.$section.tcMPU"
								uci -q delete "sqm.$section.mpu"
							else
								uci -q set "sqm.$section.linklayer=none"
								uci -q delete "sqm.$section.linklayer_advanced"
								uci -q delete "sqm.$section.overhead"
								uci -q delete "sqm.$section.tcMPU"
								uci -q delete "sqm.$section.mpu"
							fi
						else
							uci -q set "sqm.$section.linklayer=$linklayer"
							[ -n "$overhead" ] && uci -q set "sqm.$section.overhead=$overhead"
							if [ "$linklayer" = "ethernet" ]; then
								local eff_mpu_m="${rec_mpu_sv:-64}"
								case "$eff_mpu_m" in ''|0|*[!0-9]*) eff_mpu_m=64 ;; esac
								uci -q set "sqm.$section.linklayer_advanced=1"
								uci -q set "sqm.$section.tcMTU=2047"
								uci -q set "sqm.$section.tcTSIZE=512"
								uci -q set "sqm.$section.tcMPU=$eff_mpu_m"
								uci -q set "sqm.$section.mpu=$eff_mpu_m"
								uci -q set "sqm.$section.linklayer_adaptation_mechanism=default"
							else
								uci -q delete "sqm.$section.tcMPU"
								uci -q delete "sqm.$section.mpu"
							fi
						fi
						if [ -n "$eqdisc_opts" ] || [ -n "$iqdisc_opts" ]; then
							local mlim_save="$(ark_cake_memlimit)"
							uci -q set "sqm.$section.qdisc_advanced=1"
							uci -q set "sqm.$section.qdisc_really_really_advanced=1"
							if [ "$eff_wf_sv" = "0" ]; then
								# WAN-09: em modo Manual (waveform_aplus=0), respeitar eqdisc_opts/iqdisc_opts do usuario (preserva besteffort/nonat/nowash/rtt)
								# mantendo apenas saneamento de typo e protecao anti-starvation ack-filter em links muito assimetricos (>=8:1)
								if [ -n "$eqdisc_opts" ]; then
									_ark_opt_has "$eqdisc_opts" "no-no-ack-filter" && eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'no-no-ack-filter' "$ack_save")"
									if [ "$ack_save" = "ack-filter" ] && _ark_opt_has "$eqdisc_opts" "no-ack-filter"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'no-ack-filter' 'ack-filter')"
									fi
									uci -q set "sqm.$section.eqdisc_opts=$(printf '%s' "$eqdisc_opts" | tr -s ' ' | sed 's/^ //; s/ $//')"
								fi
								if [ -n "$iqdisc_opts" ]; then
									uci -q set "sqm.$section.iqdisc_opts=$(printf '%s' "$iqdisc_opts" | tr -s ' ' | sed 's/^ //; s/ $//')"
								fi
							else
							if [ -n "$eqdisc_opts" ]; then
								# Strip rtt 50ms from egress (upload uses standard 100ms / 5ms target)
								eqdisc_opts="$(printf '%s' "$eqdisc_opts" | sed 's/ *rtt 50ms//g')"
								_ark_opt_has "$eqdisc_opts" "no-no-ack-filter" && eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'no-no-ack-filter' "$ack_save")"
								if [ "$ack_save" = "ack-filter" ]; then
									if _ark_opt_has "$eqdisc_opts" "no-ack-filter"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'no-ack-filter' 'ack-filter')"
									elif ! _ark_opt_has "$eqdisc_opts" "ack-filter"; then
										eqdisc_opts="$eqdisc_opts ack-filter"
									fi
								else
									if _ark_opt_has "$eqdisc_opts" "ack-filter"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'ack-filter' 'no-ack-filter')"
									elif ! _ark_opt_has "$eqdisc_opts" "no-ack-filter"; then
										eqdisc_opts="$eqdisc_opts no-ack-filter"
									fi
								fi
								if [ "$ewash_save" = "nowash" ]; then
									if _ark_opt_has "$eqdisc_opts" "wash"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'wash' 'nowash')"
									elif ! _ark_opt_has "$eqdisc_opts" "nowash"; then
										eqdisc_opts="$eqdisc_opts nowash"
									fi
								fi
								if _ark_opt_has "$eqdisc_opts" "memlimit"; then
									eqdisc_opts="$(printf '%s' "$eqdisc_opts" | sed "s/memlimit [0-9][0-9]*[kKmMgGbB]*/memlimit $mlim_save/g")"
								else
									eqdisc_opts="$eqdisc_opts memlimit $mlim_save"
								fi
								if [ "$egso_save" = "no-split-gso" ]; then
									if _ark_opt_has "$eqdisc_opts" "split-gso"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'split-gso' 'no-split-gso')"
									elif ! _ark_opt_has "$eqdisc_opts" "no-split-gso"; then
										eqdisc_opts="$eqdisc_opts no-split-gso"
									fi
								else
									if _ark_opt_has "$eqdisc_opts" "no-split-gso"; then
										eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" 'no-split-gso' 'split-gso')"
									elif ! _ark_opt_has "$eqdisc_opts" "split-gso"; then
										eqdisc_opts="$eqdisc_opts split-gso"
									fi
								fi
								if [ -n "$ptm_sv" ] && ! _ark_opt_has "$eqdisc_opts" "ptm"; then
									eqdisc_opts="$eqdisc_opts ptm"
								fi
								eqdisc_opts="$(ark_qdisc_opt_swap "$eqdisc_opts" '' '')"
								uci -q set "sqm.$section.eqdisc_opts=$(printf '%s' "$eqdisc_opts" | tr -s ' ' | sed 's/^ //; s/ $//')"
							fi
							if [ -n "$iqdisc_opts" ]; then
								if ark_cake_use_besteffort_ingress "$section" "$download"; then
									_ark_opt_has "$iqdisc_opts" "diffserv4" && iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'diffserv4' 'besteffort')"
									_ark_opt_has "$iqdisc_opts" "dual-dsthost" && iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'dual-dsthost' 'flows')"
									if _ark_opt_has "$iqdisc_opts" "nat"; then
										iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'nat' 'nonat')"
									elif ! _ark_opt_has "$iqdisc_opts" "nonat"; then
										iqdisc_opts="$iqdisc_opts nonat"
									fi
								elif [ "$(uci -q get "sqm.$section.squash_ingress" || echo 1)" = "1" ]; then
									_ark_opt_has "$iqdisc_opts" "besteffort" && iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'besteffort' 'diffserv4')"
									_ark_opt_has "$iqdisc_opts" "flows" && iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'flows' 'dual-dsthost')"
									if _ark_opt_has "$iqdisc_opts" "nonat"; then
										iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'nonat' 'nat')"
									elif ! _ark_opt_has "$iqdisc_opts" "nat"; then
										iqdisc_opts="$iqdisc_opts nat"
									fi
								fi
								if _ark_opt_has "$iqdisc_opts" "nowash"; then
									iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'nowash' 'wash')"
								elif ! _ark_opt_has "$iqdisc_opts" "wash"; then
									iqdisc_opts="$iqdisc_opts wash"
								fi
								if [ "$igso_save" = "split-gso" ]; then
									if _ark_opt_has "$iqdisc_opts" "no-split-gso"; then
										iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'no-split-gso' 'split-gso')"
									elif ! _ark_opt_has "$iqdisc_opts" "split-gso"; then
										iqdisc_opts="$iqdisc_opts split-gso"
									fi
								else
									if _ark_opt_has "$iqdisc_opts" "split-gso"; then
										iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'split-gso' 'no-split-gso')"
									elif ! _ark_opt_has "$iqdisc_opts" "no-split-gso"; then
										iqdisc_opts="$iqdisc_opts no-split-gso"
									fi
								fi
								if printf '%s' "$iqdisc_opts" | grep -qE '(^| )rtt [0-9]+ms( |$)'; then
									iqdisc_opts="$(printf '%s' "$iqdisc_opts" | sed -E "s/rtt [0-9]+ms/$irtt_save/g")"
								elif ! printf '%s' "$iqdisc_opts" | grep -qE '(^| )(rtt|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)( |$)'; then
									iqdisc_opts="$iqdisc_opts $irtt_save"
								fi
								if [ -z "$imode_save" ] && _ark_opt_has "$iqdisc_opts" "ingress"; then
									iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" 'ingress' '')"
								elif [ -n "$imode_save" ] && ! _ark_opt_has "$iqdisc_opts" "ingress"; then
									iqdisc_opts="$iqdisc_opts ingress"
								fi
								if [ -n "$ptm_sv" ] && ! _ark_opt_has "$iqdisc_opts" "ptm"; then
									iqdisc_opts="$iqdisc_opts ptm"
								fi
								if _ark_opt_has "$iqdisc_opts" "memlimit"; then
									iqdisc_opts="$(printf '%s' "$iqdisc_opts" | sed "s/memlimit [0-9][0-9]*[kKmMgGbB]*/memlimit $mlim_save/g")"
								else
									iqdisc_opts="$iqdisc_opts memlimit $mlim_save"
								fi
								iqdisc_opts="$(ark_qdisc_opt_swap "$iqdisc_opts" '' '')"
								uci -q set "sqm.$section.iqdisc_opts=$(printf '%s' "$iqdisc_opts" | tr -s ' ' | sed 's/^ //; s/ $//')"
							fi
							fi
						fi
					fi
					;;
				guest_upload)
					ensure_qos_equipe; uci -q set qos_equipe.guest=guest_limit; [ -n "$value" ] || value=0; uci -q set "qos_equipe.guest.upload_kbps=$value"; _ark_sync_guest_qos_enabled
					;;
				guest_download)
					ensure_qos_equipe; uci -q set qos_equipe.guest=guest_limit; [ -n "$value" ] || value=0; uci -q set "qos_equipe.guest.download_kbps=$value"; _ark_sync_guest_qos_enabled
					;;
			esac
		done
		# WAN-09: processar plan= DEPOIS de wan= e ANTES de uci commit sqm (zero perda de ark_margin_mode e zero leak em /tmp/.uci/sqm)
		local submitted_plan_sections=' '
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			if [ "$key" = "plan" ]; then
				local ps_sec ps_dl ps_ul ps_mode
				ps_sec="$(printf '%s' "$value" | cut -d '|' -f1)"
				ps_dl="$(printf '%s' "$value" | cut -d '|' -f2)"
				ps_ul="$(printf '%s' "$value" | cut -d '|' -f3)"
				ps_mode="$(printf '%s' "$value" | cut -d '|' -f4)"
				[ -n "$ps_dl" ] || ps_dl=0
				[ -n "$ps_ul" ] || ps_ul=0
				submitted_plan_sections="${submitted_plan_sections}${ps_sec} "
				ark_wan_plan_sync_from_sqm "$ps_sec" "$ps_dl" "$ps_ul" "$ps_mode"
			fi
		done
		local _leg_sec _leg_net _leg_dl _leg_ul _leg_pdl _leg_pul
		for _leg_sec in $submitted_sections; do
			case "$submitted_plan_sections" in
				*" ${_leg_sec} "*) continue ;;
			esac
			uci -q get "sqm.${_leg_sec}" >/dev/null 2>&1 || continue
			_leg_net="$(ark_network_for_sqm_section "$_leg_sec" 2>/dev/null || true)"
			[ -n "$_leg_net" ] || continue
			[ "$(uci -q get "network.${_leg_net}" 2>/dev/null || true)" = "interface" ] || continue
			_leg_dl="$(uci -q get "sqm.${_leg_sec}.download" 2>/dev/null || echo 0)"
			_leg_ul="$(uci -q get "sqm.${_leg_sec}.upload" 2>/dev/null || echo 0)"
			_leg_pdl="$(uci -q get "network.${_leg_net}.ark_plan_dl_kbps" 2>/dev/null || echo 0)"
			_leg_pul="$(uci -q get "network.${_leg_net}.ark_plan_ul_kbps" 2>/dev/null || echo 0)"
			case "$_leg_pdl" in ''|*[!0-9]*) _leg_pdl=0 ;; esac
			case "$_leg_pul" in ''|*[!0-9]*) _leg_pul=0 ;; esac
			if [ "$_leg_pdl" -eq 0 ] && [ "$_leg_pul" -eq 0 ] && { [ "${_leg_dl:-0}" -gt 0 ] || [ "${_leg_ul:-0}" -gt 0 ]; } 2>/dev/null; then
				ark_wan_plan_sync_from_sqm "$_leg_sec" "${_leg_dl:-0}" "${_leg_ul:-0}" "exact"
			fi
		done
		if ! uci commit sqm; then
			[ -n "$_sqm_bak" ] && [ -f "$_sqm_bak" ] && cp -f "$_sqm_bak" "$_sqm_cfg_path" 2>/dev/null || true
			[ -n "$_sqm_bak" ] && rm -f "$_sqm_bak" 2>/dev/null || true
			return 1
		fi
		if [ -f "${ARK_ROOT:-}/etc/config/qos_equipe" ]; then
			uci commit qos_equipe || return 1
		fi
		prev_feat_en="$(uci -q get equipe_dashboard.sqm.enabled 2>/dev/null || printf '__unset__')"
		prev_feat_udis="$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || printf '__unset__')"
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
			sqm_any_on=1
			ark_sqm_sync_feature_state 1 || return 1
			if ! "${ARK_ROOT:-}/etc/init.d/sqm" enable >/dev/null 2>&1 || ! ark_sqm_restart_checked; then
				if [ -n "$_sqm_bak" ] && [ -f "$_sqm_bak" ]; then
					cp -f "$_sqm_bak" "$_sqm_cfg_path" 2>/dev/null || true
					rm -f "$_sqm_bak" 2>/dev/null || true
				fi
				[ "$prev_feat_en" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.enabled || uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"
				[ "$prev_feat_udis" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.user_disabled || uci -q set "equipe_dashboard.sqm.user_disabled=$prev_feat_udis"
				uci -q commit equipe_dashboard 2>/dev/null || true
				rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
				# WAN-09 / V-P1-13: restaurar qdiscs + cake_mq + ark_hybrid_ft em runtime apos rollback
				[ -z "${ARK_ROOT:-}" ] && ark_sqm_restart_with_accel >/dev/null 2>&1 || true
				return 1
			fi
		else
			sqm_any_on=0
			ark_sqm_sync_feature_state 0 || { [ -n "$_sqm_bak" ] && rm -f "$_sqm_bak" 2>/dev/null || true; return 1; }
			"${ARK_ROOT:-}/etc/init.d/sqm" stop >/dev/null 2>&1 || { [ -n "$_sqm_bak" ] && rm -f "$_sqm_bak" 2>/dev/null || true; return 1; }
			"${ARK_ROOT:-}/etc/init.d/sqm" disable >/dev/null 2>&1 || { [ -n "$_sqm_bak" ] && rm -f "$_sqm_bak" 2>/dev/null || true; return 1; }
		fi
		[ -n "$_sqm_bak" ] && rm -f "$_sqm_bak" 2>/dev/null || true
		sync_sqm_flow_offload || return 1
		if [ -n "$hybrid_flow_offload_override" ] || [ -n "$hybrid_wifi_mode_override" ] || [ -n "$hybrid_wifi_dl_kbps_override" ] || [ -n "$ark_kernel_accel_override" ]; then
			if ! command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
				. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh"
			fi
			command -v ark_sync_hybrid_flow_offload >/dev/null 2>&1 && ark_sync_hybrid_flow_offload >/dev/null 2>&1 || true
		fi
		ark_promote_cake_mq
		_ark_sqm_sync_memlimit_after_promote
		apply_guest_tc_limit >/dev/null 2>&1 || true
		echo ok
		;;
	sqm-save)
		if ark_is_satellite_or_ap || ark_is_hub_mode; then echo 'SQM indisponivel em Modo AP/HUB/Satelite' >&2; exit 2; fi
		[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || { echo 'SQM nao instalado' >&2; exit 3; }
		shift
		has_wan2_arg=0
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				wan1_enabled) case "$value" in 0|1) ;; *) echo 'Estado SQM invalido' >&2; exit 2 ;; esac ;;
				wan2_enabled) has_wan2_arg=1; case "$value" in 0|1) ;; *) echo 'Estado SQM invalido' >&2; exit 2 ;; esac ;;
				wan1_download|wan1_upload|guest_download|guest_upload)
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade SQM invalida' >&2; exit 2; }
					;;
				wan2_download|wan2_upload)
					has_wan2_arg=1
					[ -n "$value" ] || value=0
					valid_sqm_rate "$value" || { echo 'Velocidade SQM invalida' >&2; exit 2; }
					;;
				*) echo "Campo SQM invalido: $key" >&2; exit 2 ;;
			esac
		done
		wan1_dev="$(sqm_device_for_network wan 2>/dev/null || printf wan)"
		ensure_sqm_section wan1 "$wan1_dev"
		if [ "$has_wan2_arg" = "1" ] || [ "$(uci -q get network.wan2 2>/dev/null || true)" = "interface" ]; then
			wan2_dev="$(sqm_device_for_network wan2 2>/dev/null || uci -q get network.wan2.device || printf lan1)"
			ensure_sqm_section wan2 "$wan2_dev"
		fi
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				wan1_enabled) uci -q set "sqm.wan1.enabled=$value" ;;
				wan2_enabled) uci -q set "sqm.wan2.enabled=$value" ;;
				wan1_download) [ -n "$value" ] || value=0; uci -q set "sqm.wan1.download=$value" ;;
				wan1_upload) [ -n "$value" ] || value=0; uci -q set "sqm.wan1.upload=$value" ;;
				wan2_download) [ -n "$value" ] || value=0; uci -q set "sqm.wan2.download=$value" ;;
				wan2_upload) [ -n "$value" ] || value=0; uci -q set "sqm.wan2.upload=$value" ;;
				guest_upload)
					ensure_qos_equipe
					uci -q set qos_equipe.guest=guest_limit
					uci -q set "qos_equipe.guest.upload_kbps=$value"
					_ark_sync_guest_qos_enabled
					;;
				guest_download)
					ensure_qos_equipe
					uci -q set qos_equipe.guest=guest_limit
					uci -q set "qos_equipe.guest.download_kbps=$value"
					_ark_sync_guest_qos_enabled
					;;
			esac
		done
		local _leg_sec _leg_net _leg_dl _leg_ul _leg_pdl _leg_pul
		for _leg_sec in wan1 wan2; do
			uci -q get "sqm.${_leg_sec}" >/dev/null 2>&1 || continue
			_leg_net="$(ark_network_for_sqm_section "$_leg_sec" 2>/dev/null || true)"
			[ -n "$_leg_net" ] || continue
			[ "$(uci -q get "network.${_leg_net}" 2>/dev/null || true)" = "interface" ] || continue
			_leg_dl="$(uci -q get "sqm.${_leg_sec}.download" 2>/dev/null || echo 0)"
			_leg_ul="$(uci -q get "sqm.${_leg_sec}.upload" 2>/dev/null || echo 0)"
			_leg_pdl="$(uci -q get "network.${_leg_net}.ark_plan_dl_kbps" 2>/dev/null || echo 0)"
			_leg_pul="$(uci -q get "network.${_leg_net}.ark_plan_ul_kbps" 2>/dev/null || echo 0)"
			case "$_leg_pdl" in ''|*[!0-9]*) _leg_pdl=0 ;; esac
			case "$_leg_pul" in ''|*[!0-9]*) _leg_pul=0 ;; esac
			if [ "$_leg_pdl" -eq 0 ] && [ "$_leg_pul" -eq 0 ] && { [ "${_leg_dl:-0}" -gt 0 ] || [ "${_leg_ul:-0}" -gt 0 ]; } 2>/dev/null; then
				ark_wan_plan_sync_from_sqm "$_leg_sec" "${_leg_dl:-0}" "${_leg_ul:-0}" "exact"
			fi
		done
		uci commit sqm || return 1
		if [ -f "${ARK_ROOT:-}/etc/config/qos_equipe" ]; then
			uci commit qos_equipe || return 1
		fi
		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
			ark_sqm_sync_feature_state 1 || return 1
		else
			ark_sqm_sync_feature_state 0 || return 1
		fi
		ark_sqm_restart_checked || return 1
		sync_sqm_flow_offload || return 1
		ark_promote_cake_mq
		_ark_sqm_sync_memlimit_after_promote
		apply_guest_tc_limit >/dev/null 2>&1 || true
		echo ok
		;;
	system-hardware-sqm-audit|sqm-status)
		get_system_hardware_sqm_audit
		;;
	sqm-apply-upload-only)
		shift
		sqm_apply_upload_only "$@"
		;;
	sqm-autorate-toggle)
		shift
		ark_sqm_autorate_toggle "$@"
		;;
	sqm-autorate-step)
		shift
		ark_sqm_autorate_step "$@"
		;;
	sqm-resource-plan)
		get_sqm_resource_plan
		;;
	sqm-autorate-status)
		shift
		ark_sqm_autorate_status "${1:-}"
		;;
	esac
}
