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
	local rc=0 cfg_d
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@" || rc=$?
	else
		uci -q "$@" || rc=$?
	fi
	if [ "$rc" -eq 0 ] && [ "${1:-}" = "commit" ] && [ "${2:-}" = "wireless" ]; then
		cfg_d="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
		if [ -f "${cfg_d}/wireless" ] && [ -n "$(_ark_roaming_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null || true)" ]; then
			chmod 600 "${cfg_d}/wireless" 2>/dev/null || true
		fi
	fi
	return "$rc"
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

# Retorna 0 quando todos os radios Wi-Fi estao desativados (ou wifi_user_disabled=1 sem radios ativos)
_ark_roaming_all_radios_disabled() {
	local total=0 dis=0 dev
	if [ "$(_ark_roaming_uci get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo '0')" = "1" ]; then
		for dev in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
			total=$((total + 1))
			[ "$(_ark_roaming_uci get "wireless.$dev.disabled" 2>/dev/null || echo '0')" = "1" ] && dis=$((dis + 1))
		done
		[ "$total" -eq 0 ] || [ "$total" -eq "$dis" ] && return 0
		return 1
	fi
	for dev in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		total=$((total + 1))
		[ "$(_ark_roaming_uci get "wireless.$dev.disabled" 2>/dev/null || echo '0')" = "1" ] && dis=$((dis + 1))
	done
	[ "$total" -gt 0 ] && [ "$total" -eq "$dis" ]
}

# Determina local_mode esperado do usteer: 0 (Multi-AP em rede) em satelite/AP ou mestre pareado; 1 (Solo) em roteador isolado ou HUB com Wi-Fi desligado
ark_usteer_expected_local_mode() {
	if command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode 2>/dev/null && _ark_roaming_all_radios_disabled; then
		printf '1\n'
		return 0
	fi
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

# Sentinela nao-correspondente usada quando exp_ssids e vazio (impede wildcard NULL do usteer sobre IoT/Guest)
_ARK_USTEER_NO_SSID='__ark_usteer_none__'

# Lista SSIDs de interfaces AP LAN ativas elegiveis para o usteer (1 por linha, ordenado).
# Exclui Guest sempre; em local_mode=1 (Solo), exclui tambem isolate=1 e inclui apenas SSIDs multi-banda (>= 2 radios locais ativos, AL-ARK-004).
ark_usteer_expected_ssids() {
	local local_mode all_pairs all_ssids multi_ssids sec dev dev_dis mode dis net iso ssid
	local_mode="${1:-$(_ark_roaming_uci get usteer.@usteer[0].local_mode 2>/dev/null || echo '1')}"
	all_pairs="$(
		for sec in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			[ "${sec#*guest}" != "$sec" ] && continue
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
			if [ "$local_mode" != "0" ]; then
				iso="$(_ark_roaming_uci get "wireless.$sec.isolate" 2>/dev/null || echo '0')"
				[ "$iso" = "1" ] && continue
			fi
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
			s = $0
			while (length(s) > 0) {
				sub(/^[ \t]+/, "", s)
				if (length(s) == 0) break
				if (substr(s, 1, 1) == "\047") {
					s = substr(s, 2)
					val = ""
					while (length(s) > 0) {
						idx = index(s, "\047")
						if (idx == 0) {
							val = val s
							s = ""
							break
						}
						val = val substr(s, 1, idx - 1)
						if (substr(s, idx, 4) == "\047\\\047\047") {
							val = val "\047"
							s = substr(s, idx + 4)
						} else if (idx == length(s) || substr(s, idx + 1, 1) ~ /[ \t]/) {
							s = substr(s, idx + 1)
							break
						} else {
							val = val "\047"
							s = substr(s, idx + 1)
						}
					}
					if (val != "") print val
				} else {
					n = match(s, /[ \t]/)
					if (n > 0) {
						val = substr(s, 1, n - 1)
						if (val != "") print val
						s = substr(s, n + 1)
					} else {
						print s
						break
					}
				}
			}
		}
	' | sort -u
}

# Retorna 0 quando usteer.ssid_list diverge dos SSIDs LAN ativos (desincronizado)
ark_usteer_ssids_dirty() {
	local exp_ssids target_ssids cur_ssids
	exp_ssids="$(ark_usteer_expected_ssids "${1:-}")"
	target_ssids="${exp_ssids:-$_ARK_USTEER_NO_SSID}"
	cur_ssids="$(ark_usteer_configured_ssids)"
	[ "$cur_ssids" != "$target_ssids" ]
}

# Sincroniza usteer.@usteer[0].ssid_list com os SSIDs LAN ativos sem duplicar entradas
# V-P0-9 / AL-ARK-004: se exp_ssids for vazio (local_mode=1 sem SSID multi-banda), grava sentinela nao-correspondente
# em vez de apagar ssid_list (lista vazia faz usteer assumir wildcard sobre TODOS os SSIDs, incl. IoT/Guest).
ark_usteer_sync_ssids() {
	local force_sync exp_ssids s_item
	force_sync="${1:-0}"
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0] 2>/dev/null)" ] || return 0
	if [ "$force_sync" != "1" ]; then
		[ "$(_ark_roaming_uci get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '1')" != "0" ] || return 0
	fi
	exp_ssids="$(ark_usteer_expected_ssids)"
	if ark_usteer_ssids_dirty; then
		_ark_roaming_uci delete usteer.@usteer[0].ssid_list 2>/dev/null || true
		if [ -n "$exp_ssids" ]; then
			while IFS= read -r s_item; do
				[ -n "$s_item" ] && _ark_roaming_uci add_list "usteer.@usteer[0].ssid_list=$s_item"
			done <<EOF
$exp_ssids
EOF
		else
			_ark_roaming_uci add_list "usteer.@usteer[0].ssid_list=${_ARK_USTEER_NO_SSID}"
		fi
		_ark_roaming_uci commit usteer 2>/dev/null || true
	fi
	return 0
}

# Retorna 0 em ambientes Qualcomm QSDK / Wi-Fi SON (qcawificfg80211)
_ark_roaming_is_qsdk() {
	local root_prefix
	root_prefix="${ARK_ROOT:-}"
	if { command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; } || \
	   { command -v ark_has_qualcomm_son >/dev/null 2>&1 && ark_has_qualcomm_son; } || \
	   grep -q "qcawificfg80211" "${root_prefix}/etc/config/wireless" 2>/dev/null; then
		return 0
	fi
	return 1
}

# Perfil ativo de roaming (fonte unica): conservative | residential | dense (default: residential)
ark_roaming_profile() {
	local prof
	prof="$(_ark_roaming_uci get equipe_dashboard.roaming.profile 2>/dev/null || echo 'residential')"
	case "$prof" in
		conservative|residential|dense) printf '%s\n' "$prof" ;;
		*) printf 'residential\n' ;;
	esac
}

# Valor esperado de rrm_beacon_report: '0' em mac80211 (todos os 3 perfis; evita Table E-1 do usteer), '1' apenas em QSDK
ark_roaming_expected_beacon_report() {
	if _ark_roaming_is_qsdk; then
		printf '1\n'
	else
		printf '0\n'
	fi
}

# Politica canonica de wpa_group_rekey por interface:
# '0' em 2.4 GHz com isolate='1' (protege IoTs mfp=False em conservative/residential); '86400' em redes modernas / 5G / 6G / dense (L4-P0-48).
ark_roaming_target_rekey() {
	local sec prof dev band iso
	sec="${1:-}"
	prof="${2:-$(ark_roaming_profile)}"
	[ -n "$sec" ] || { printf '86400\n'; return 0; }
	dev="$(_ark_roaming_uci get "wireless.${sec}.device" 2>/dev/null || echo '')"
	band="$(_ark_roaming_radio_band "$dev")"
	iso="$(_ark_roaming_uci get "wireless.${sec}.isolate" 2>/dev/null || echo '0')"
	if [ "$prof" != "dense" ] && [ "$band" = "2g" ] && [ "$iso" = "1" ]; then
		printf '0\n'
	else
		printf '86400\n'
	fi
}

# Determina se a interface AP LAN deve receber 802.11r (FT local):
# - Preserva T-039 ('0' em sae/sae-mixed/owe/none/QSDK) e '0' em conservative ou isolate='1'
# - Simetrico por SSID (2.4G + 5G): se qualquer VAP LAN ativo do mesmo SSID tiver isolate='1', retorna '0' para o SSID todo
ark_roaming_iface_wants_11r() {
	local sec prof mode net enc iso ssid sib s_mode s_dis s_net s_ssid s_iso
	sec="${1:-}"
	prof="${2:-$(ark_roaming_profile)}"
	[ -n "$sec" ] || { printf '0\n'; return 0; }
	if _ark_roaming_is_qsdk || [ "$prof" = "conservative" ]; then
		printf '0\n'
		return 0
	fi
	case "$sec" in *guest*) printf '0\n'; return 0 ;; esac
	mode="$(_ark_roaming_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"
	[ "$mode" = "ap" ] || { printf '0\n'; return 0; }
	net="$(_ark_roaming_uci get "wireless.${sec}.network" 2>/dev/null || echo 'lan')"
	[ -z "$net" ] || [ "$net" = "lan" ] || { printf '0\n'; return 0; }
	enc="$(_ark_roaming_uci get "wireless.${sec}.encryption" 2>/dev/null || echo 'none')"
	case "$enc" in
		psk2*) ;;
		*) printf '0\n'; return 0 ;;
	esac
	iso="$(_ark_roaming_uci get "wireless.${sec}.isolate" 2>/dev/null || echo '0')"
	[ "$iso" = "1" ] && { printf '0\n'; return 0; }

	ssid="$(_ark_roaming_uci get "wireless.${sec}.ssid" 2>/dev/null || echo '')"
	if [ -n "$ssid" ]; then
		for sib in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			[ "$sib" = "$sec" ] && continue
			case "$sib" in *guest*) continue ;; esac
			s_mode="$(_ark_roaming_uci get "wireless.${sib}.mode" 2>/dev/null || echo 'ap')"
			[ "$s_mode" = "ap" ] || continue
			s_dis="$(_ark_roaming_uci get "wireless.${sib}.disabled" 2>/dev/null || echo '0')"
			[ "$s_dis" = "1" ] && continue
			s_net="$(_ark_roaming_uci get "wireless.${sib}.network" 2>/dev/null || echo 'lan')"
			[ -z "$s_net" ] || [ "$s_net" = "lan" ] || continue
			s_ssid="$(_ark_roaming_uci get "wireless.${sib}.ssid" 2>/dev/null || echo '')"
			[ "$s_ssid" = "$ssid" ] || continue
			s_iso="$(_ark_roaming_uci get "wireless.${sib}.isolate" 2>/dev/null || echo '0')"
			if [ "$s_iso" = "1" ]; then
				printf '0\n'
				return 0
			fi
		done
	fi
	printf '1\n'
}

# Paridade de descoberta 6 GHz em mac80211 (FILS 20ms + Unsolicited Broadcast Probe Response 20ms + RNR)
ark_roaming_apply_6g_discovery() {
	local sec dev band mode net chg=0
	sec="${1:-}"
	[ -n "$sec" ] || return 1
	_ark_roaming_is_qsdk && return 1
	mode="$(_ark_roaming_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"
	[ "$mode" = "ap" ] || return 1
	net="$(_ark_roaming_uci get "wireless.${sec}.network" 2>/dev/null || echo 'lan')"
	[ -z "$net" ] || [ "$net" = "lan" ] || return 1
	dev="$(_ark_roaming_uci get "wireless.${sec}.device" 2>/dev/null || echo '')"
	band="$(_ark_roaming_radio_band "$dev")"
	[ "$band" = "6g" ] || return 1
	_ark_roaming_uci_set_if_diff "wireless.${sec}.fils_discovery_max_interval" "20" && chg=1
	_ark_roaming_uci_set_if_diff "wireless.${sec}.unsol_bcast_probe_resp_interval" "20" && chg=1
	_ark_roaming_uci_set_if_diff "wireless.${sec}.rnr" "1" && chg=1
	[ "$chg" = "1" ] && return 0 || return 1
}

# Aplica ou limpa opcoes 802.11r em uma interface AP LAN conforme ark_roaming_iface_wants_11r (retorna 0 se alterou UCI)
ark_roaming_apply_11r_iface() {
	local sec fallback_md prof wants cur_md eff_md chg=0 _rk _enc
	sec="${1:-}"
	fallback_md="${2:-}"
	prof="${3:-$(ark_roaming_profile)}"
	[ -n "$sec" ] || return 1
	wants="$(ark_roaming_iface_wants_11r "$sec" "$prof")"
	if [ "$wants" = "1" ]; then
		cur_md="$(_ark_roaming_uci get "wireless.${sec}.mobility_domain" 2>/dev/null || echo '')"
		if printf '%s' "$cur_md" | grep -Eq '^[0-9A-Fa-f]{4}$'; then
			eff_md="$cur_md"
		elif printf '%s' "$fallback_md" | grep -Eq '^[0-9A-Fa-f]{4}$'; then
			eff_md="$fallback_md"
		else
			eff_md="$(_ark_roaming_uci get equipe_dashboard.mesh.mobility_domain 2>/dev/null || echo '')"
			printf '%s' "$eff_md" | grep -Eq '^[0-9A-Fa-f]{4}$' || eff_md="a1b2"
		fi
		_ark_roaming_uci_set_if_diff "wireless.${sec}.ieee80211r" "1" && chg=1
		_ark_roaming_uci_set_if_diff "wireless.${sec}.ft_over_ds" "0" && chg=1
		_ark_roaming_uci_set_if_diff "wireless.${sec}.ft_psk_generate_local" "1" && chg=1
		_ark_roaming_uci_set_if_diff "wireless.${sec}.reassociation_deadline" "20000" && chg=1
		_ark_roaming_uci_set_if_diff "wireless.${sec}.mobility_domain" "$eff_md" && chg=1
	else
		# Fase 4 opt-in: preserva FT-SAE centralizado valido (default ft_sae_enabled=0 permanece 100% inalterado)
		if [ "$(_ark_roaming_uci get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ] && \
		   [ "$prof" != "conservative" ] && ! _ark_roaming_is_qsdk; then
			_enc="$(_ark_roaming_uci get "wireless.${sec}.encryption" 2>/dev/null || echo '')"
			case "$_enc" in
				sae|sae-mixed)
					if [ "$(_ark_roaming_uci get "wireless.${sec}.ieee80211r" 2>/dev/null || echo '0')" = "1" ] && \
					   [ "$(_ark_roaming_uci get "wireless.${sec}.ft_psk_generate_local" 2>/dev/null || echo '1')" = "0" ] && \
					   [ -n "$(_ark_roaming_uci get "wireless.${sec}.r0kh" 2>/dev/null || true)" ] && \
					   [ -n "$(_ark_roaming_uci get "wireless.${sec}.r1kh" 2>/dev/null || true)" ]; then
						return 1
					fi
					;;
			esac
		fi
		for _rk in ieee80211r ft_over_ds ft_psk_generate_local reassociation_deadline mobility_domain r0kh r1kh pmk_r1_push r0_key_lifetime nasid r1_key_holder ft_iface rxkh_file; do
			_ark_roaming_uci_del_if_set "wireless.${sec}.${_rk}" && chg=1
		done
	fi
	[ "$chg" = "1" ] && return 0 || return 1
}

# Tabela canonica reconciliada de parametros do usteer (Perfis conservative | residential | dense + guarda !ark_hostapd_has_wnm)
ark_usteer_expected_param() {
	local key lm prof wnm_ok
	key="${1:-}"
	lm="${2:-$(ark_usteer_expected_local_mode)}"
	prof="${3:-$(ark_roaming_profile)}"
	wnm_ok=1
	if command -v ark_hostapd_has_wnm >/dev/null 2>&1; then
		ark_hostapd_has_wnm || wnm_ok=0
	fi
	case "$key" in
		local_mode) printf '%s\n' "$lm" ;;
		network) printf 'lan\n' ;;
		ipv6) printf '0\n' ;;
		syslog) printf '1\n' ;;
		debug_level) printf '1\n' ;;
		roam_scan_snr)
			if [ "$wnm_ok" = "0" ]; then printf '0\n'; else printf '0\n'; fi ;;
		roam_trigger_snr)
			if [ "$wnm_ok" = "0" ]; then printf '0\n'; else printf '0\n'; fi ;;
		signal_diff_threshold)
			case "$prof" in dense) printf '8\n' ;; *) printf '10\n' ;; esac ;;
		roam_kick_delay) printf '15000\n' ;;
		steer_reject_timeout)
			case "$prof" in dense) printf '180000\n' ;; *) printf '300000\n' ;; esac ;;
		roam_trigger_interval)
			case "$prof" in dense) printf '45000\n' ;; *) printf '60000\n' ;; esac ;;
		roam_scan_interval) printf '10000\n' ;;
		roam_scan_timeout) printf '60000\n' ;;
		roam_scan_tries) printf '2\n' ;;
		band_steering_interval)
			case "$prof" in
				conservative) printf '0\n' ;;
				dense) printf '90000\n' ;;
				*) printf '120000\n' ;;
			esac ;;
		band_steering_min_snr) printf '%s\n' '-58' ;;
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
		local_sta_timeout) [ "$lm" = "0" ] && printf '60000\n' || printf '120000\n' ;;
		seen_policy_timeout) [ "$lm" = "0" ] && printf '15000\n' || printf '30000\n' ;;
		*) return 1 ;;
	esac
}

# Retorna 0 se qualquer parametro calibrado do usteer divergir do perfil ativo ou houver opcoes legadas
ark_usteer_needs_calibration() {
	local lm prof k cur exp
	lm="${1:-$(ark_usteer_expected_local_mode)}"
	prof="${2:-$(ark_roaming_profile)}"
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0] 2>/dev/null)" ] || return 0
	for k in local_mode band_steering_min_snr min_snr min_connect_snr \
	         roam_scan_snr roam_trigger_snr signal_diff_threshold \
	         roam_scan_interval roam_scan_timeout roam_scan_tries \
	         roam_trigger_interval roam_kick_delay \
	         steer_reject_timeout local_sta_timeout seen_policy_timeout \
	         band_steering_interval load_kick_enabled load_balancing_threshold \
	         link_measurement_interval max_retry_band assoc_steering \
	         probe_steering max_neighbor_reports; do
		cur="$(_ark_roaming_uci get "usteer.@usteer[0].${k}" 2>/dev/null || echo '')"
		exp="$(ark_usteer_expected_param "$k" "$lm" "$prof")"
		[ "$cur" = "$exp" ] || return 0
	done
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0].max_retries 2>/dev/null || echo '')" ] && return 0
	[ -n "$(_ark_roaming_uci get usteer.@usteer[0].kick_threshold 2>/dev/null || echo '')" ] && return 0
	return 1
}

# Aplica calibracao canonica do perfil ativo do usteer (OpenWrt 23.05-25.12) e sincroniza ssid_list
ark_usteer_apply_defaults() {
	local root_prefix usteer_cfg exp_lm prof k val
	root_prefix="${ARK_ROOT:-}"
	usteer_cfg="${root_prefix}/etc/config/usteer"
	exp_lm="$(ark_usteer_expected_local_mode)"
	prof="${1:-$(ark_roaming_profile)}"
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
		val="$(ark_usteer_expected_param "$k" "$exp_lm" "$prof")"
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

# Migracao idempotente de upgrade (roam_calib_ver < 3):
# - Sai imediatamente em QSDK (ark_has_qca_wifi / ark_has_qualcomm_son)
# - Nunca ignora por wifi_user_disabled=1 legado; nunca toca disabled/dtim/channel/txpower/wpa_group_rekey/Guest
# - Respeita opt-out usteer (user_disabled/user_removed/usteer_enabled=0)
ark_roaming_upgrade_migrate() {
	local root_prefix cur_ver exp_lm wifi_changed usteer_changed
	local sec mode dis dev dev_dis net band target_inact enc mesh_md exp_br prof
	local u_init u_inst u_en rebind_init
	root_prefix="${ARK_ROOT:-}"

	if _ark_roaming_is_qsdk; then
		return 0
	fi

	cur_ver="$(_ark_roaming_uci get equipe_dashboard.wifi.roam_calib_ver 2>/dev/null || echo '0')"
	case "$cur_ver" in ''|*[!0-9]*) cur_ver=0 ;; esac
	[ "$cur_ver" -ge 3 ] 2>/dev/null && return 0

	exp_lm="$(ark_usteer_expected_local_mode)"
	exp_br="$(ark_roaming_expected_beacon_report)"
	prof="$(ark_roaming_profile)"
	wifi_changed=0
	usteer_changed=0
	mesh_md="$(_ark_roaming_uci get equipe_dashboard.mesh.mobility_domain 2>/dev/null || echo '')"
	printf '%s' "$mesh_md" | grep -Eq '^[0-9A-Fa-f]{4}$' || mesh_md="a1b2"

	if [ -f "${root_prefix}/etc/config/wireless" ]; then
		for sec in $(_ark_roaming_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			[ "${sec#*guest}" != "$sec" ] && continue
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

			_ark_roaming_uci_set_if_diff "wireless.$sec.rrm_beacon_report" "$exp_br" && wifi_changed=1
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

			ark_roaming_apply_6g_discovery "$sec" && wifi_changed=1
			ark_roaming_apply_11r_iface "$sec" "$mesh_md" "$prof" && wifi_changed=1
		done
		[ "$wifi_changed" = "1" ] && _ark_roaming_uci commit wireless 2>/dev/null || true
	fi

	if ! { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode 2>/dev/null && _ark_roaming_all_radios_disabled; } && \
	   [ "$(_ark_roaming_uci get equipe_dashboard.usteer.user_disabled 2>/dev/null || echo '0')" != "1" ] && \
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
				if pidof usteerd >/dev/null 2>&1 || pgrep -x usteerd >/dev/null 2>&1 || { [ -x /etc/init.d/usteer ] && /etc/init.d/usteer enabled >/dev/null 2>&1; }; then
					u_en=1
				fi
			fi
		fi
		if [ "$u_inst" = "1" ] && [ "$u_en" = "1" ]; then
			if ark_usteer_needs_calibration "$exp_lm" "$prof" || ark_usteer_ssids_dirty "$exp_lm"; then
				ark_usteer_apply_defaults "$prof"
				usteer_changed=1
			fi
		fi
	fi

	[ -n "$root_prefix" ] || mkdir -p /etc/config 2>/dev/null || true
	[ -f "${root_prefix}/etc/config/equipe_dashboard" ] || touch "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_roaming_uci set equipe_dashboard.wifi=settings 2>/dev/null || true
	_ark_roaming_uci set equipe_dashboard.wifi.roam_calib_ver='3'
	_ark_roaming_uci commit equipe_dashboard 2>/dev/null || true
	[ -n "$(_ark_roaming_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null || true)" ] && \
		chmod 600 "${root_prefix}/etc/config/equipe_dashboard" 2>/dev/null || true

	if [ "$exp_lm" = "0" ] && \
	   ! { command -v ark_is_hub_mode >/dev/null 2>&1 && ark_is_hub_mode 2>/dev/null && _ark_roaming_all_radios_disabled; } && \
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
