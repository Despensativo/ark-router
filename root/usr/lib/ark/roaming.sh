#!/bin/sh
# /usr/lib/ark/roaming.sh - ARK Router Single Source of Truth for Wi-Fi Roaming & usteer Calibration
# Strict POSIX BusyBox /bin/ash compliant for OpenWrt 19.07-25.12 and sandbox test harnesses.

[ -z "${_ARK_ROAMING_SH_LOADED:-}" ] || return 0
_ARK_ROAMING_SH_LOADED=1

if [ -z "${_ARK_COMMON_SH_LOADED:-}" ]; then
	if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh"
	elif [ -f "/usr/lib/ark/common.sh" ]; then
		. "/usr/lib/ark/common.sh"
	fi
fi

_ark_roaming_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@"
	else
		uci -q "$@"
	fi
}

_ark_roaming_radio_band() {
	local dev band hw ht ch
	dev="${1:-}"
	case "$dev" in
		2g|2.4g|2G|2.4G) printf '2g\n'; return 0 ;;
		5g|5G) printf '5g\n'; return 0 ;;
		6g|6G) printf '6g\n'; return 0 ;;
	esac
	[ -n "$dev" ] || { printf '2g\n'; return 0; }
	band="$(_ark_roaming_uci get "wireless.${dev}.band" 2>/dev/null || echo '')"
	case "$band" in
		2g|2.4g|2G|2.4G|1) printf '2g\n'; return 0 ;;
		5g|5G|2) printf '5g\n'; return 0 ;;
		6g|6G|3) printf '6g\n'; return 0 ;;
	esac
	hw="$(_ark_roaming_uci get "wireless.${dev}.hwmode" 2>/dev/null || echo '')"
	ht="$(_ark_roaming_uci get "wireless.${dev}.htmode" 2>/dev/null || echo '')"
	case "$hw" in
		*6g*) printf '6g\n'; return 0 ;;
		11g|11b|*beg*|*axg*) printf '2g\n'; return 0 ;;
		11a|*bea*|*axa*|*11ac*)
			case "$ht" in
				*320*) printf '6g\n' ;;
				*) printf '5g\n' ;;
			esac
			return 0
			;;
	esac
	ch="$(_ark_roaming_uci get "wireless.${dev}.channel" 2>/dev/null || echo '')"
	case "$ch" in
		''|*[!0-9]*) ;;
		*)
			if [ "$ch" -ge 1 ] && [ "$ch" -le 14 ]; then
				printf '2g\n'; return 0
			elif [ "$ch" -ge 32 ]; then
				printf '5g\n'; return 0
			fi
			;;
	esac
	case "$dev" in
		radio2|wifi2|*6g) printf '6g\n' ;;
		radio1|wifi1|*5g) printf '5g\n' ;;
		*) printf '2g\n' ;;
	esac
}

# Determina local_mode esperado do usteer: 0 (Multi-AP em rede) em satelite/AP ou mestre pareado; 1 (Solo) em roteador isolado
ark_usteer_expected_local_mode() {
	if command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap 2>/dev/null; then
		printf '0\n'
		return 0
	fi
	if [ "$(_ark_roaming_uci get equipe_dashboard.mesh.multi_ap 2>/dev/null || echo '0')" = "1" ] || \
	   [ "$(_ark_roaming_uci get wireless.extra_mesh_r1.disabled 2>/dev/null || echo '1')" = "0" ]; then
		printf '0\n'
		return 0
	fi
	printf '1\n'
}

# Lista SSIDs de interfaces AP LAN ativas elegiveis para o usteer (1 por linha, ordenado).
# Em local_mode=1 (Solo), inclui apenas SSIDs multi-banda (>= 2 radios locais ativos) para preservar rrm_nr_set estatico (AL-ARK-004).
ark_usteer_expected_ssids() {
	local local_mode all_pairs all_ssids multi_ssids sec dev dev_dis mode dis net ssid
	local_mode="${1:-$(_ark_roaming_uci get usteer.@usteer[0].local_mode 2>/dev/null || echo '1')}"
	all_pairs="$(
		for sec in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
			mode="$(_ark_roaming_uci get "wireless.$sec.mode" 2>/dev/null || echo 'ap')"
			[ "$mode" = "ap" ] || continue
			dis="$(_ark_roaming_uci get "wireless.$sec.disabled" 2>/dev/null || echo '0')"
			[ "$dis" = "1" ] && continue
			dev="$(_ark_roaming_uci get "wireless.$sec.device" 2>/dev/null || echo '')"
			if [ -n "$dev" ]; then
				dev_dis="$(_ark_roaming_uci get "wireless.$dev.disabled" 2>/dev/null || echo '0')"
				[ "$dev_dis" = "1" ] && continue
			fi
			net="$(_ark_roaming_uci get "wireless.$sec.network" 2>/dev/null || echo 'lan')"
			[ -n "$net" ] || net='lan'
			[ "$net" = "lan" ] || continue
			ssid="$(_ark_roaming_uci get "wireless.$sec.ssid" 2>/dev/null || echo '')"
			[ -n "$ssid" ] && printf '%s|%s\n' "${dev:-unknown}" "$ssid"
		done
	)"
	[ -n "$all_pairs" ] || return 0
	all_ssids="$(printf '%s\n' "$all_pairs" | cut -d'|' -f2-)"
	if [ "$local_mode" = "0" ]; then
		printf '%s\n' "$all_ssids" | sort -u
	else
		multi_ssids="$(printf '%s\n' "$all_pairs" | sort -u | cut -d'|' -f2- | sort | uniq -d)"
		[ -n "$multi_ssids" ] && printf '%s\n' "$multi_ssids"
	fi
	return 0
}

# Lista SSIDs configurados atualmente em usteer.@usteer[0].ssid_list (1 por linha, ordenado)
ark_usteer_configured_ssids() {
	_ark_roaming_uci show usteer 2>/dev/null | awk '
		/^usteer\.[^.]+\.ssid_list=/ {
			sub(/^[^=]*=/, "")
			while (length($0) > 0) {
				sub(/^[ \t]+/, "")
				if (length($0) == 0) break
				if (substr($0, 1, 1) == "\047") {
					rest = substr($0, 2)
					idx = index(rest, "\047")
					if (idx > 0) {
						val = substr(rest, 1, idx - 1)
						if (val != "") print val
						$0 = substr(rest, idx + 1)
					} else {
						if (rest != "") print rest
						break
					}
				} else {
					n = match($0, /[ \t]/)
					if (n > 0) {
						val = substr($0, 1, n - 1)
						if (val != "") print val
						$0 = substr($0, n + 1)
					} else {
						print $0
						break
					}
				}
			}
		}
	' | sort -u
}

# Retorna 0 quando usteer.ssid_list diverge dos SSIDs LAN ativos (desincronizado)
ark_usteer_ssids_dirty() {
	local exp_ssids cur_ssids
	exp_ssids="$(ark_usteer_expected_ssids "${1:-}")"
	[ -n "$exp_ssids" ] || return 1
	cur_ssids="$(ark_usteer_configured_ssids)"
	[ "$cur_ssids" != "$exp_ssids" ]
}

# Sincroniza usteer.@usteer[0].ssid_list com os SSIDs LAN ativos sem duplicar entradas
ark_usteer_sync_ssids() {
	local force_sync exp_ssids s_item
	force_sync="${1:-0}"
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0] 2>/dev/null)" ] || return 0
	if [ "$force_sync" != "1" ]; then
		[ "$(_ark_roaming_uci get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '1')" != "0" ] || return 0
	fi
	exp_ssids="$(ark_usteer_expected_ssids)"
	[ -n "$exp_ssids" ] || return 0
	if ark_usteer_ssids_dirty; then
		_ark_roaming_uci delete usteer.@usteer[0].ssid_list 2>/dev/null || true
		while IFS= read -r s_item; do
			[ -n "$s_item" ] && _ark_roaming_uci add_list "usteer.@usteer[0].ssid_list=$s_item"
		done <<EOF
$exp_ssids
EOF
		_ark_roaming_uci commit usteer 2>/dev/null || true
	fi
	return 0
}

# Tabela canonica de parametros do usteer: Solo (local_mode=1) vs Multi-AP (local_mode=0)
ark_usteer_expected_param() {
	local key lm
	key="${1:-}"
	lm="${2:-$(ark_usteer_expected_local_mode)}"
	case "$key" in
		local_mode) printf '%s\n' "$lm" ;;
		network) printf 'lan\n' ;;
		ipv6) printf '0\n' ;;
		syslog) printf '1\n' ;;
		debug_level) printf '1\n' ;;
		roam_scan_tries) printf '3\n' ;;
		roam_scan_timeout) printf '0\n' ;;
		assoc_steering) printf '0\n' ;;
		probe_steering) printf '0\n' ;;
		min_connect_snr) printf '0\n' ;;
		min_snr) printf '0\n' ;;
		max_retry_band) printf '5\n' ;;
		band_steering_threshold) printf '5\n' ;;
		load_balancing_threshold) printf '0\n' ;;
		load_kick_enabled) printf '0\n' ;;
		link_measurement_interval) printf '0\n' ;;
		max_neighbor_reports) printf '8\n' ;;
		roam_scan_snr) [ "$lm" = "0" ] && printf '%s\n' '-68' || printf '%s\n' '-74' ;;
		roam_trigger_snr) [ "$lm" = "0" ] && printf '%s\n' '-75' || printf '%s\n' '-78' ;;
		signal_diff_threshold) [ "$lm" = "0" ] && printf '7\n' || printf '8\n' ;;
		roam_scan_interval) [ "$lm" = "0" ] && printf '3000\n' || printf '10000\n' ;;
		roam_trigger_interval) [ "$lm" = "0" ] && printf '15000\n' || printf '30000\n' ;;
		roam_kick_delay) [ "$lm" = "0" ] && printf '10000\n' || printf '15000\n' ;;
		steer_reject_timeout) [ "$lm" = "0" ] && printf '15000\n' || printf '60000\n' ;;
		local_sta_timeout) [ "$lm" = "0" ] && printf '60000\n' || printf '120000\n' ;;
		seen_policy_timeout) [ "$lm" = "0" ] && printf '15000\n' || printf '30000\n' ;;
		band_steering_interval) [ "$lm" = "0" ] && printf '60000\n' || printf '120000\n' ;;
		band_steering_min_snr) [ "$lm" = "0" ] && printf '%s\n' '-68' || printf '%s\n' '-70' ;;
		*) return 1 ;;
	esac
}

# Retorna 0 se qualquer parametro calibrado do usteer divergir do perfil Solo/Multi-AP ou houver opcoes legadas
ark_usteer_needs_calibration() {
	local lm k cur exp
	lm="${1:-$(ark_usteer_expected_local_mode)}"
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0] 2>/dev/null)" ] || return 0
	for k in local_mode band_steering_min_snr min_snr min_connect_snr \
	         roam_scan_snr roam_trigger_snr signal_diff_threshold \
	         roam_scan_interval roam_trigger_interval roam_kick_delay \
	         steer_reject_timeout local_sta_timeout seen_policy_timeout \
	         band_steering_interval load_kick_enabled load_balancing_threshold \
	         link_measurement_interval max_retry_band assoc_steering \
	         probe_steering max_neighbor_reports; do
		cur="$(_ark_roaming_uci get "usteer.@usteer[0].${k}" 2>/dev/null || echo '')"
		exp="$(ark_usteer_expected_param "$k" "$lm")"
		[ "$cur" = "$exp" ] || return 0
	done
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0].max_retries 2>/dev/null || echo '')" ] && return 0
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0].kick_threshold 2>/dev/null || echo '')" ] && return 0
	return 1
}

# Aplica calibracao canonica Solo vs Multi-AP do usteer (OpenWrt 23.05-25.12) e sincroniza ssid_list
ark_usteer_apply_defaults() {
	local root_prefix usteer_cfg exp_lm k val
	root_prefix="${ARK_ROOT:-}"
	usteer_cfg="${root_prefix}/etc/config/usteer"
	exp_lm="$(ark_usteer_expected_local_mode)"
	[ -n "$root_prefix" ] || mkdir -p /etc/config 2>/dev/null || true
	[ -f "$usteer_cfg" ] || touch "$usteer_cfg" 2>/dev/null || true
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0] 2>/dev/null)" ] || _ark_roaming_uci add usteer usteer >/dev/null 2>&1 || true
	for k in network ipv6 syslog debug_level local_mode \
	         roam_scan_tries roam_scan_timeout assoc_steering probe_steering \
	         min_connect_snr min_snr max_retry_band band_steering_threshold \
	         load_balancing_threshold load_kick_enabled link_measurement_interval \
	         max_neighbor_reports roam_scan_snr roam_trigger_snr signal_diff_threshold \
	         roam_scan_interval roam_trigger_interval roam_kick_delay \
	         steer_reject_timeout local_sta_timeout seen_policy_timeout \
	         band_steering_interval band_steering_min_snr; do
		val="$(ark_usteer_expected_param "$k" "$exp_lm")"
		_ark_roaming_uci set "usteer.@usteer[0].${k}=${val}"
	done
	_ark_roaming_uci delete usteer.@usteer[0].event_log_types 2>/dev/null || true
	_ark_roaming_uci delete usteer.@usteer[0].max_retries 2>/dev/null || true
	_ark_roaming_uci delete usteer.@usteer[0].kick_threshold 2>/dev/null || true
	_ark_roaming_uci commit usteer 2>/dev/null || true
	ark_usteer_sync_ssids 1
}

# Retorna max_inactivity alvo por banda: Multi-AP -> 60s (5/6G) ou 120s (2.4G); Solo -> 600s
ark_roaming_target_max_inactivity() {
	local band lm
	band="$(_ark_roaming_radio_band "${1:-2g}")"
	lm="${2:-$(ark_usteer_expected_local_mode)}"
	if [ "$lm" = "0" ]; then
		case "$band" in
			5g|6g) printf '60\n' ;;
			*) printf '120\n' ;;
		esac
	else
		printf '600\n'
	fi
}

_ark_roaming_uci_set_if_diff() {
	local key val cur
	key="$1"; val="$2"
	cur="$(_ark_roaming_uci get "$key" 2>/dev/null || echo '')"
	if [ "$cur" != "$val" ]; then
		_ark_roaming_uci set "${key}=${val}"
		return 0
	fi
	return 1
}

_ark_roaming_uci_del_if_set() {
	local key cur
	key="$1"
	cur="$(_ark_roaming_uci get "$key" 2>/dev/null || echo '')"
	if [ -n "$cur" ]; then
		_ark_roaming_uci delete "$key" 2>/dev/null || true
		return 0
	fi
	return 1
}

# Migracao idempotente de upgrade (roam_calib_ver < 2):
# - Sai imediatamente em QSDK (ark_has_qca_wifi / ark_has_qualcomm_son)
# - Nunca ignora por wifi_user_disabled=1 legado; nunca toca disabled/dtim/channel/txpower/wpa_group_rekey/Guest
# - Respeita opt-out usteer (user_disabled/user_removed/usteer_enabled=0)
ark_roaming_upgrade_migrate() {
	local root_prefix cur_ver exp_lm wifi_changed usteer_changed
	local sec mode dis dev dev_dis net band target_inact enc cur_11r cur_md mesh_md
	local u_init u_inst u_en rebind_init
	root_prefix="${ARK_ROOT:-}"

	if { command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; } || \
	   { command -v ark_has_qualcomm_son >/dev/null 2>&1 && ark_has_qualcomm_son; } || \
	   grep -q "qcawificfg80211" "${root_prefix}/etc/config/wireless" 2>/dev/null; then
		return 0
	fi

	cur_ver="$(_ark_roaming_uci get equipe_dashboard.wifi.roam_calib_ver 2>/dev/null || echo '0')"
	case "$cur_ver" in ''|*[!0-9]*) cur_ver=0 ;; esac
	[ "$cur_ver" -ge 2 ] 2>/dev/null && return 0

	exp_lm="$(ark_usteer_expected_local_mode)"
	wifi_changed=0
	usteer_changed=0
	mesh_md="$(_ark_roaming_uci get equipe_dashboard.mesh.mobility_domain 2>/dev/null || echo '')"
	printf '%s' "$mesh_md" | grep -Eq '^[0-9A-Fa-f]{4}$' || mesh_md="a1b2"

	if [ -f "${root_prefix}/etc/config/wireless" ]; then
		for sec in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
			case "$sec" in *guest*) continue ;; esac
			mode="$(_ark_roaming_uci get "wireless.$sec.mode" 2>/dev/null || echo 'ap')"
			[ "$mode" = "ap" ] || continue
			dis="$(_ark_roaming_uci get "wireless.$sec.disabled" 2>/dev/null || echo '0')"
			[ "$dis" = "1" ] && continue
			net="$(_ark_roaming_uci get "wireless.$sec.network" 2>/dev/null || echo 'lan')"
			[ -z "$net" ] || [ "$net" = "lan" ] || continue
			dev="$(_ark_roaming_uci get "wireless.$sec.device" 2>/dev/null || echo '')"
			if [ -n "$dev" ]; then
				dev_dis="$(_ark_roaming_uci get "wireless.$dev.disabled" 2>/dev/null || echo '0')"
				[ "$dev_dis" = "1" ] && continue
			fi

			band="$(_ark_roaming_radio_band "$dev")"
			target_inact="$(ark_roaming_target_max_inactivity "$band" "$exp_lm")"
			enc="$(_ark_roaming_uci get "wireless.$sec.encryption" 2>/dev/null || echo 'none')"
			[ -n "$enc" ] || enc='none'

			_ark_roaming_uci_set_if_diff "wireless.$sec.rrm_beacon_report" "0" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.max_inactivity" "$target_inact" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.skip_inactivity_poll" "0" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.disassoc_low_ack" "0" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.ieee80211k" "1" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.rrm_neighbor_report" "1" && wifi_changed=1
			_ark_roaming_uci_set_if_diff "wireless.$sec.rnr" "1" && wifi_changed=1
			if [ "$enc" != "none" ]; then
				_ark_roaming_uci_set_if_diff "wireless.$sec.auth_cache" "1" && wifi_changed=1
			fi
			_ark_roaming_uci_del_if_set "wireless.$sec.wnm_sleep_mode" && wifi_changed=1

			if command -v ark_hostapd_has_wnm >/dev/null 2>&1 && ark_hostapd_has_wnm; then
				_ark_roaming_uci_set_if_diff "wireless.$sec.ieee80211v" "1" && wifi_changed=1
				_ark_roaming_uci_set_if_diff "wireless.$sec.bss_transition" "1" && wifi_changed=1
			else
				_ark_roaming_uci_del_if_set "wireless.$sec.ieee80211v" && wifi_changed=1
				_ark_roaming_uci_del_if_set "wireless.$sec.bss_transition" && wifi_changed=1
			fi

			cur_11r="$(_ark_roaming_uci get "wireless.$sec.ieee80211r" 2>/dev/null || echo '0')"
			case "$enc" in
				psk*)
					if [ "$band" = "5g" ] || [ "$band" = "6g" ]; then
						if [ "$cur_11r" = "1" ] || [ "$exp_lm" = "0" ]; then
							cur_md="$(_ark_roaming_uci get "wireless.$sec.mobility_domain" 2>/dev/null || echo '')"
							printf '%s' "$cur_md" | grep -Eq '^[0-9A-Fa-f]{4}$' || cur_md="$mesh_md"
							_ark_roaming_uci_set_if_diff "wireless.$sec.ieee80211r" "1" && wifi_changed=1
							_ark_roaming_uci_set_if_diff "wireless.$sec.ft_over_ds" "0" && wifi_changed=1
							_ark_roaming_uci_set_if_diff "wireless.$sec.ft_psk_generate_local" "1" && wifi_changed=1
							_ark_roaming_uci_set_if_diff "wireless.$sec.reassociation_deadline" "20000" && wifi_changed=1
							_ark_roaming_uci_set_if_diff "wireless.$sec.mobility_domain" "$cur_md" && wifi_changed=1
						fi
					elif [ "$cur_11r" = "1" ]; then
						_ark_roaming_uci_del_if_set "wireless.$sec.ieee80211r" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.ft_over_ds" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.ft_psk_generate_local" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.reassociation_deadline" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.mobility_domain" && wifi_changed=1
					fi
					;;
				*)
					if [ "$cur_11r" = "1" ]; then
						_ark_roaming_uci_del_if_set "wireless.$sec.ieee80211r" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.ft_over_ds" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.ft_psk_generate_local" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.reassociation_deadline" && wifi_changed=1
						_ark_roaming_uci_del_if_set "wireless.$sec.mobility_domain" && wifi_changed=1
					fi
					;;
			esac
		done
		[ "$wifi_changed" = "1" ] && _ark_roaming_uci commit wireless 2>/dev/null || true
	fi

	if [ "$(_ark_roaming_uci get equipe_dashboard.usteer.user_disabled 2>/dev/null || echo '0')" != "1" ] && \
	   [ "$(_ark_roaming_uci get equipe_dashboard.usteer.user_removed 2>/dev/null || echo '0')" != "1" ] && \
	   [ "$(_ark_roaming_uci get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '1')" != "0" ]; then
		u_init="${root_prefix}/etc/init.d/usteer"
		u_inst=0
		u_en=0
		if [ -n "$root_prefix" ]; then
			if [ -x "$u_init" ]; then
				u_inst=1
				"$u_init" enabled >/dev/null 2>&1 && u_en=1
			elif [ -f "${root_prefix}/etc/config/usteer" ] && \
			     [ "$(_ark_roaming_uci get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '0')" = "1" ]; then
				u_inst=1
				u_en=1
			fi
		else
			if [ -x /sbin/usteerd ] || [ -x /usr/sbin/usteerd ] || [ -x /etc/init.d/usteer ]; then
				u_inst=1
				if pgrep -x usteerd >/dev/null 2>&1 || { [ -x /etc/init.d/usteer ] && /etc/init.d/usteer enabled >/dev/null 2>&1; }; then
					u_en=1
				fi
			fi
		fi
		if [ "$u_inst" = "1" ] && [ "$u_en" = "1" ]; then
			if ark_usteer_needs_calibration "$exp_lm" || ark_usteer_ssids_dirty "$exp_lm"; then
				ark_usteer_apply_defaults
				usteer_changed=1
			fi
		fi
	fi

	[ -n "$root_prefix" ] || mkdir -p /etc/config 2>/dev/null || true
	[ -f "${root_prefix}/etc/config/equipe_dashboard" ] || touch "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_roaming_uci set equipe_dashboard.wifi=settings 2>/dev/null || true
	_ark_roaming_uci set equipe_dashboard.wifi.roam_calib_ver='2'
	_ark_roaming_uci commit equipe_dashboard 2>/dev/null || true

	if [ "$exp_lm" = "0" ] && \
	   [ "$(_ark_roaming_uci get equipe_dashboard.wifi.iot_rebind_enabled 2>/dev/null || echo '1')" != "0" ] && \
	   [ "$(_ark_roaming_uci get equipe_dashboard.roam_rebind.user_disabled 2>/dev/null || echo '0')" != "1" ]; then
		rebind_init="${root_prefix}/etc/init.d/ark-roam-rebind"
		if [ -x "$rebind_init" ]; then
			"$rebind_init" enable >/dev/null 2>&1 || true
			[ -z "$root_prefix" ] && "$rebind_init" restart >/dev/null 2>&1 || true
		fi
	fi

	if [ -z "$root_prefix" ] && { [ "$wifi_changed" = "1" ] || [ "$usteer_changed" = "1" ]; }; then
		(
			trap '' HUP
			sleep 2
			if [ "$wifi_changed" = "1" ]; then
				wifi reload >/dev/null 2>&1 || true
				# Aguarda netifd/hostapd concluirem teardown/recreate de BSS antes de reiniciar usteer (evita SIGSEGV 139 no usteerd)
				sleep 6
			fi
			if [ "$usteer_changed" = "1" ] && [ -x /etc/init.d/usteer ]; then
				/etc/init.d/usteer restart >/dev/null 2>&1 || true
				sleep 3
				if ! pidof usteerd >/dev/null 2>&1; then
					/etc/init.d/usteer restart >/dev/null 2>&1 || true
				fi
			elif [ "$wifi_changed" = "1" ] && [ -x /etc/init.d/usteer ]; then
				if pidof usteerd >/dev/null 2>&1; then
					/etc/init.d/usteer reload >/dev/null 2>&1 || true
				elif /etc/init.d/usteer enabled >/dev/null 2>&1; then
					/etc/init.d/usteer restart >/dev/null 2>&1 || true
				fi
				sleep 3
				if ! pidof usteerd >/dev/null 2>&1 && /etc/init.d/usteer enabled >/dev/null 2>&1; then
					/etc/init.d/usteer restart >/dev/null 2>&1 || true
				fi
			fi
		) </dev/null >/dev/null 2>&1 &
	fi
	return 0
}
