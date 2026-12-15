#!/bin/sh
# /usr/lib/ark/modules/rrm_adv.sh - ARK Router Smart RRM Phase 4 Opt-In Controls
# Lazy-sourced by rrm.sh: FT-SAE Centralized (8 gates), Preamble Puncturing (6 gates),
# AFC 6 GHz Readiness & LPI Fallback Watchdog (5 gates), and 802.11k Table E-4 Toggle.
# Strict POSIX BusyBox /bin/ash compliant for OpenWrt 19.07-25.12 and Qualcomm QSDK.

[ -z "${_ARK_RRM_ADV_SH_LOADED:-}" ] || return 0
_ARK_RRM_ADV_SH_LOADED=1

if [ -z "${_ARK_COMMON_SH_LOADED:-}" ]; then
	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" || . "/usr/lib/ark/common.sh"
fi
if [ -z "${_ARK_RRM_SH_LOADED:-}" ]; then
	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm.sh" || . "/usr/lib/ark/modules/rrm.sh"
fi

# --- Probes deterministicos & helpers comuns ---
_ark_adv_is_qsdk() {
	{ command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; } || \
	{ command -v ark_has_qualcomm_son >/dev/null 2>&1 && ark_has_qualcomm_son; }
}

_ark_adv_init_cfg() {
	local cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "${cfg_dir}/equipe_dashboard" ] || touch "${cfg_dir}/equipe_dashboard" 2>/dev/null || true
}

_ark_adv_protect_secrets() {
	local cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	_ark_rrm_protect_dashboard_cfg
	if [ -n "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null || true)" ]; then
		[ -f "${cfg_dir}/equipe_dashboard" ] && chmod 600 "${cfg_dir}/equipe_dashboard" 2>/dev/null || true
		[ -f "${cfg_dir}/wireless" ] && chmod 600 "${cfg_dir}/wireless" 2>/dev/null || true
	fi
}

_ark_adv_wpad_bin() {
	local root_p="${ARK_ROOT:-}" cand res
	if [ -n "${ARK_TEST_WPAD_BIN:-}" ] && [ -r "$ARK_TEST_WPAD_BIN" ]; then printf '%s\n' "$ARK_TEST_WPAD_BIN"; return 0; fi
	for cand in "${root_p}/usr/sbin/wpad" "${root_p}/usr/sbin/hostapd"; do
		[ -r "$cand" ] || continue
		res="$(readlink -f "$cand" 2>/dev/null || printf '%s' "$cand")"
		[ -r "$res" ] && printf '%s\n' "$res" || printf '%s\n' "$cand"
		return 0
	done
	return 1
}

_ark_adv_bin_strings() {
	local bin="${1:-}"
	[ -r "$bin" ] || return 1
	command -v strings >/dev/null 2>&1 && strings "$bin" 2>/dev/null || LC_ALL=C tr '\0' '\n' < "$bin" 2>/dev/null
}

# Valida pacote wpad/hostapd completo: aceita (wpad|hostapd)(-mesh)?-(mbedtls|openssl|wolfssl); rejeita mini/basic/internal.
_ark_adv_wpad_pkg_full() {
	local root_p="${ARK_ROOT:-}" pkgs=""
	if [ -f "${root_p}/lib/apk/db/installed" ]; then
		pkgs="$(awk '/^P:(wpad|hostapd)/{sub(/^P:/,"");print $1}' "${root_p}/lib/apk/db/installed" 2>/dev/null || true)"
	elif [ -f "${root_p}/usr/lib/opkg/status" ]; then
		pkgs="$(awk '/^Package:[[:space:]]*(wpad|hostapd)/{print $2}' "${root_p}/usr/lib/opkg/status" 2>/dev/null || true)"
	elif [ -z "$root_p" ]; then
		if command -v apk >/dev/null 2>&1; then pkgs="$(apk list -I 2>/dev/null | awk '/^(wpad|hostapd)/{sub(/-[0-9].*/,"",$1);print $1}')"
		elif command -v opkg >/dev/null 2>&1; then pkgs="$(opkg list-installed 2>/dev/null | awk '/^(wpad|hostapd)/{print $1}')"; fi
	fi
	[ -n "$pkgs" ] || return 1
	printf '%s\n' "$pkgs" | grep -Eq 'basic|mini' && return 1
	printf '%s\n' "$pkgs" | grep -Eq '^(wpad|hostapd)(-mesh)?-(mbedtls|openssl|wolfssl)$'
}

# Retorna: wpad_ft_sae|wpad_wnm|wpad_afc|wpad_punct (0|1 cada) via prova binaria NUL-delimitada (com cache RAM invalidado por stat/cksum).
ark_adv_wpad_caps() {
	local root_p="${ARK_ROOT:-}" bin str_out pkg_full=0 bin_ftsae=0 bin_wnm=0 bin_afc=0 bin_punct=0 out_ft=0 out_wnm=0
	local cache_f db_f db_sig bin_sig stamp cached_line res
	_ark_adv_is_qsdk && { printf '0|0|0|0\n'; return 0; }
	_ark_adv_wpad_pkg_full && pkg_full=1
	bin="$(_ark_adv_wpad_bin 2>/dev/null || true)"
	cache_f="${root_p}/tmp/ark-wpad-caps.cache"
	db_f="${root_p}/lib/apk/db/installed"
	[ -f "$db_f" ] || db_f="${root_p}/usr/lib/opkg/status"
	db_sig="${pkg_full}"
	[ -f "$db_f" ] && db_sig="${pkg_full}:$(wc -c < "$db_f" 2>/dev/null | tr -d ' '):$(date -r "$db_f" +%s 2>/dev/null || stat -c %Y "$db_f" 2>/dev/null || echo 0)"
	bin_sig="none"
	if [ -n "$bin" ] && [ -r "$bin" ]; then
		bin_sig="${bin}:$(wc -c < "$bin" 2>/dev/null | tr -d ' '):$(date -r "$bin" +%s 2>/dev/null || stat -c %Y "$bin" 2>/dev/null || echo 0):$(head -c 512 "$bin" 2>/dev/null | cksum 2>/dev/null | awk '{print $1}')"
	fi
	stamp="${db_sig}|${bin_sig}"
	if [ -r "$cache_f" ]; then
		IFS= read -r cached_line < "$cache_f" 2>/dev/null || cached_line=""
		case "$cached_line" in
			"${stamp}="*)
				res="${cached_line#"${stamp}="}"
				case "$res" in [01]\|[01]\|[01]\|[01]) printf '%s\n' "$res"; return 0 ;; esac
				;;
		esac
	fi
	if [ -n "$bin" ]; then
		str_out="$(_ark_adv_bin_strings "$bin" | LC_ALL=C grep -aF -e 'r0kh' -e 'r1kh' -e 'ft_psk_generate_local' -e 'sae_groups' -e 'bss_transition' -e 'afcd_sock' -e 'afc_cert_ids' -e 'punct_acs_threshold' 2>/dev/null || true)"
		printf '%s\n' "$str_out" | grep -aFqx 'r0kh' && printf '%s\n' "$str_out" | grep -aFqx 'r1kh' && \
		printf '%s\n' "$str_out" | grep -aFqx 'ft_psk_generate_local' && printf '%s\n' "$str_out" | grep -aFqx 'sae_groups' && bin_ftsae=1
		printf '%s\n' "$str_out" | grep -aFqx 'bss_transition' && bin_wnm=1
		printf '%s\n' "$str_out" | grep -aFqx 'afcd_sock' && printf '%s\n' "$str_out" | grep -aFqx 'afc_cert_ids' && bin_afc=1
		printf '%s\n' "$str_out" | grep -aFqx 'punct_acs_threshold' && bin_punct=1
	fi
	if [ "$pkg_full" = "1" ] && [ "$bin_wnm" = "1" ]; then
		out_wnm=1; [ "$bin_ftsae" = "1" ] && out_ft=1
	fi
	res="${out_ft}|${out_wnm}|${bin_afc}|${bin_punct}"
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	printf '%s=%s\n' "$stamp" "$res" > "${cache_f}.tmp.$$" 2>/dev/null && mv -f "${cache_f}.tmp.$$" "$cache_f" 2>/dev/null || rm -f "${cache_f}.tmp.$$" 2>/dev/null
	printf '%s\n' "$res"
}

_ark_adv_has_blocked_ftsae_driver() {
	local root_p="${ARK_ROOT:-}"
	case "${ARK_TEST_WIFI_DRIVER:-}" in brcmfmac|ath10k_ct|ath10k-ct) return 0 ;; esac
	[ -d "${root_p}/sys/module/brcmfmac" ] || [ -d "${root_p}/sys/module/ath10k_ct" ] && return 0
	[ -z "$root_p" ] && command -v lsmod >/dev/null 2>&1 && lsmod 2>/dev/null | grep -Eq '^(brcmfmac|ath10k_ct)[[:space:]]' && return 0
	return 1
}

_ark_adv_get_hostapd_opts() {
	_ark_rrm_uci show wireless 2>/dev/null | awk -v p="wireless.${1:-}.hostapd_options=" 'index($0,p)==1{s=substr($0,length(p)+1);gsub(/^\047|\047$/,"",s);gsub(/\047 \047/,"\n",s);print s}'
}

_ark_adv_replace_hostapd_opts_filtered() {
	local radio="${1:-}" drop_re="${2:-}" extra="${3:-}" keep_lines line
	keep_lines="$(_ark_adv_get_hostapd_opts "$radio" | grep -Ev "$drop_re" 2>/dev/null || true)"
	_ark_rrm_uci delete "wireless.${radio}.hostapd_options" 2>/dev/null || true
	if [ -n "$keep_lines" ]; then
		while IFS= read -r line; do [ -n "$line" ] && _ark_rrm_uci add_list "wireless.${radio}.hostapd_options=${line}"; done <<EOF
$keep_lines
EOF
	fi
	if [ -n "$extra" ]; then
		while IFS= read -r line; do [ -n "$line" ] && _ark_rrm_uci add_list "wireless.${radio}.hostapd_options=${line}"; done <<EOF
$extra
EOF
	fi
}

# ==============================================================================
# 1. FT-SAE CENTRALIZADO (8 PORTOES DE #74 — OPT-IN DEFAULT '0')
# ==============================================================================

_ark_ftsae_ssid_has_isolate() {
	local target_ssid="${1:-}" sec mode dis net ssid
	[ -n "$target_ssid" ] || return 1
	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		case "$sec" in *guest*) continue ;; esac
		mode="$(_ark_rrm_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"; [ "$mode" = "ap" ] || continue
		dis="$(_ark_rrm_uci get "wireless.${sec}.disabled" 2>/dev/null || echo '0')"; [ "$dis" = "1" ] && continue
		net="$(_ark_rrm_uci get "wireless.${sec}.network" 2>/dev/null || echo 'lan')"; [ -z "$net" ] || [ "$net" = "lan" ] || continue
		ssid="$(_ark_rrm_uci get "wireless.${sec}.ssid" 2>/dev/null || echo '')"; [ "$ssid" = "$target_ssid" ] || continue
		[ "$(_ark_rrm_uci get "wireless.${sec}.isolate" 2>/dev/null || echo '0')" = "1" ] && return 0
	done
	return 1
}

_ark_ftsae_eligible_ifaces() {
	local sec mode dis net enc ssid mlo mld dev
	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		case "$sec" in *guest*) continue ;; esac
		mode="$(_ark_rrm_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"; [ "$mode" = "ap" ] || continue
		dis="$(_ark_rrm_uci get "wireless.${sec}.disabled" 2>/dev/null || echo '0')"; [ "$dis" = "1" ] && continue
		dev="$(_ark_rrm_uci get "wireless.${sec}.device" 2>/dev/null || echo '')"
		[ -n "$dev" ] && [ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		net="$(_ark_rrm_uci get "wireless.${sec}.network" 2>/dev/null || echo 'lan')"; [ -z "$net" ] || [ "$net" = "lan" ] || continue
		enc="$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo 'none')"
		case "$enc" in sae|sae-mixed) ;; *) continue ;; esac
		mlo="$(_ark_rrm_uci get "wireless.${sec}.mlo" 2>/dev/null || echo '0')"
		mld="$(_ark_rrm_uci get "wireless.${sec}.mld" 2>/dev/null || echo '')"
		[ "$mlo" = "1" ] || [ -n "$mld" ] && continue
		ssid="$(_ark_rrm_uci get "wireless.${sec}.ssid" 2>/dev/null || echo '')"; [ -n "$ssid" ] || continue
		_ark_ftsae_ssid_has_isolate "$ssid" && continue
		printf '%s\n' "$sec"
	done
}

_ark_ftsae_peer_summary() {
	local peers_raw now_ts
	peers_raw="$(ark_cluster_peers_json)"
	now_ts="${ARK_CLUSTER_NOW_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	case "$now_ts" in ''|*[!0-9]*) now_ts=0 ;; esac
	printf '%s' "$peers_raw" | tr '\n' ' ' | awk -v now="$now_ts" '{
		s=$0; on=0; cap=0
		while (match(s, /\{"node_id"[[:space:]]*:/)) {
			rest=substr(s,RSTART); d=0; obj=""
			for (i=1;i<=length(rest);i++) { c=substr(rest,i,1); obj=obj c; if (c=="{") d++; else if (c=="}") { d--; if (d==0) break } }
			s=substr(rest,length(obj)+1)
			ok=(obj ~ /"online"[[:space:]]*:[[:space:]]*true/)
			if (ok && now>0 && match(obj,/"last_seen"[[:space:]]*:[[:space:]]*[0-9]+/)) { ls=substr(obj,RSTART,RLENGTH); sub(/^[^:]*:[[:space:]]*/,"",ls); ls+=0; if (ls>0 && (now-ls)>180) ok=0 }
			if (ok) { on++; if (obj ~ /"wpad_ft_sae"[[:space:]]*:[[:space:]]*true/ && obj ~ /"wpad_wnm"[[:space:]]*:[[:space:]]*true/) cap++ }
		}
		printf "%d|%d\n", on, cap
	}'
}

ark_ftsae_probe() {
	local enabled prof caps w_ft w_wnm tok peer_sum p_on p_cap elig_ifs sec enc sae_cnt=0 has_mixed="false" has_mlo=0 mlo mld eligible="true" reason="ready" role sat_linked=0 u_as u_ps
	[ "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ] && enabled="true" || enabled="false"
	prof="$(ark_roaming_profile 2>/dev/null || echo 'residential')"
	caps="$(ark_adv_wpad_caps)"; w_ft="$(printf '%s' "$caps" | cut -d'|' -f1)"; w_wnm="$(printf '%s' "$caps" | cut -d'|' -f2)"
	tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"
	peer_sum="$(_ark_ftsae_peer_summary)"; p_on="${peer_sum%%|*}"; p_cap="${peer_sum#*|}"
	role="$(_ark_rrm_detect_role 2>/dev/null || echo 'master')"
	if [ "$role" = "secondary" ] && [ "${#tok}" -ge 12 ]; then
		if _ark_cluster_resolve_master_ip >/dev/null 2>&1 || [ "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_synced_from_master 2>/dev/null || echo '0')" = "1" ]; then
			sat_linked=1
		fi
	fi
	u_as="$(_ark_rrm_uci get usteer.@usteer[0].assoc_steering 2>/dev/null || echo '0')"
	u_ps="$(_ark_rrm_uci get usteer.@usteer[0].probe_steering 2>/dev/null || echo '0')"

	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		enc="$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo '')"
		case "$enc" in sae|sae-mixed)
			mlo="$(_ark_rrm_uci get "wireless.${sec}.mlo" 2>/dev/null || echo '0')"
			mld="$(_ark_rrm_uci get "wireless.${sec}.mld" 2>/dev/null || echo '')"
			[ "$mlo" = "1" ] || [ -n "$mld" ] && has_mlo=1
		;; esac
	done
	elig_ifs="$(_ark_ftsae_eligible_ifaces)"
	for sec in $elig_ifs; do
		sae_cnt=$((sae_cnt + 1))
		[ "$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo '')" = "sae-mixed" ] && has_mixed="true"
	done

	if _ark_adv_is_qsdk; then eligible="false"; reason="qsdk_forbidden"
	elif _ark_adv_has_blocked_ftsae_driver; then eligible="false"; reason="driver_blocked"
	elif [ "$prof" = "conservative" ]; then eligible="false"; reason="profile_conservative"
	elif [ "$w_ft" != "1" ] || [ "$w_wnm" != "1" ]; then eligible="false"; reason="wpad_basic_or_missing"
	elif [ "$u_as" = "1" ] || [ "$u_ps" = "1" ]; then eligible="false"; reason="usteer_active_steering"
	elif [ "${#tok}" -lt 12 ] || { [ "${p_on:-0}" -lt 1 ] && [ "$sat_linked" != "1" ]; }; then eligible="false"; reason="requires_multi_ap_cluster"
	elif [ "${p_on:-0}" -gt 0 ] && [ "${p_cap:-0}" -lt "${p_on:-0}" ]; then eligible="false"; reason="peer_wpad_not_full"
	elif [ "$sae_cnt" -lt 1 ]; then eligible="false"; [ "$has_mlo" = "1" ] && reason="mlo_active_blocked" || reason="no_eligible_sae_ssid"
	fi

	printf '{"enabled":%s,"eligible":%s,"reason":"%s","wpad_full":%s,"wpad_ft_sae":%s,"wpad_wnm":%s,"peers_online":%s,"peers_capable":%s,"sae_ssids":%s,"has_sae_mixed":%s}\n' \
		"$enabled" "$eligible" "$reason" "$([ "$w_ft" = "1" ] && [ "$w_wnm" = "1" ] && echo true || echo false)" \
		"$([ "$w_ft" = "1" ] && echo true || echo false)" "$([ "$w_wnm" = "1" ] && echo true || echo false)" \
		"${p_on:-0}" "${p_cap:-0}" "$sae_cnt" "$has_mixed"
}

# Retorna 0 SOMENTE quando uma interface SAE possui FT-SAE centralizado valido (doctor.sh 12b T-039 e roaming.sh).
ark_ftsae_iface_is_valid() {
	local sec="${1:-}" enc r11 ft_loc r0 r1 p_json
	[ -n "$sec" ] && [ "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ] || return 1
	enc="$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo '')"
	case "$enc" in sae|sae-mixed) ;; *) return 1 ;; esac
	r11="$(_ark_rrm_uci get "wireless.${sec}.ieee80211r" 2>/dev/null || echo '0')"
	ft_loc="$(_ark_rrm_uci get "wireless.${sec}.ft_psk_generate_local" 2>/dev/null || echo '1')"
	r0="$(_ark_rrm_uci get "wireless.${sec}.r0kh" 2>/dev/null || true)"
	r1="$(_ark_rrm_uci get "wireless.${sec}.r1kh" 2>/dev/null || true)"
	[ "$r11" = "1" ] && [ "$ft_loc" = "0" ] && [ -n "$r0" ] && [ -n "$r1" ] || return 1
	p_json="$(ark_ftsae_probe)"
	[ "$(_ark_rrm_json_get_scalar "$p_json" "eligible")" = "true" ]
}

_ark_ftsae_ensure_key() {
	local cur_k c_tok w_keys new_k="" tries=0
	cur_k="$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null | tr 'A-F' 'a-f' | tr -cd '0-9a-f' || true)"
	c_tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr 'A-F' 'a-f' | tr -cd '0-9a-f' || true)"
	if [ "${#cur_k}" -eq 64 ] && [ "$cur_k" != "$c_tok" ]; then _ark_adv_protect_secrets; return 0; fi
	w_keys="$(_ark_rrm_uci show wireless 2>/dev/null | sed -n "s/^wireless\.[^.]*\.key='\([^']*\)'$/\1/p")"
	while [ "$tries" -lt 4 ]; do
		tries=$((tries + 1))
		[ -r /dev/urandom ] && new_k="$(head -c 32 /dev/urandom 2>/dev/null | _ark_cluster_str_to_hex | tr 'A-F' 'a-f' | tr -cd '0-9a-f' | head -c 64)"
		[ "${#new_k}" -eq 64 ] || new_k="$(printf '%s:%s:%s:ftsae' "$$" "$(date +%s 2>/dev/null || echo 1)" "$tries" | _ark_cluster_sha256_stdin)"
		[ "$new_k" = "$c_tok" ] && continue
		case " $w_keys " in *" $new_k "*) continue ;; esac
		break
	done
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.roaming=roaming
	_ark_rrm_uci set "equipe_dashboard.roaming.ft_sae_key=${new_k}"
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
}

_ark_ftsae_ubus_ifname_for_sec() {
	local sec="${1:-}" ub_w
	[ -n "$sec" ] && command -v ubus >/dev/null 2>&1 || return 1
	ub_w="$(ubus call network.wireless status 2>/dev/null || true)"
	[ -n "$ub_w" ] || return 1
	printf '%s' "$ub_w" | tr '\n' ' ' | awk -v s="$sec" '{
		t = $0
		while (match(t, /"interfaces"[[:space:]]*:[[:space:]]*\[/)) {
			rest = substr(t, RSTART + RLENGTH)
			ad = 1; od = 0; obj = ""; in_s = 0; esc = 0
			for (i = 1; i <= length(rest); i++) {
				c = substr(rest, i, 1)
				if (od > 0) obj = obj c
				if (esc) { esc = 0; continue }
				if (c == "\\" && in_s) { esc = 1; continue }
				if (c == "\"") { in_s = !in_s; continue }
				if (in_s) continue
				if (c == "[" && od == 0) ad++
				else if (c == "]" && od == 0) { ad--; if (ad == 0) { rest = substr(rest, i + 1); break } }
				else if (c == "{") { if (od == 0) obj = "{"; od++ }
				else if (c == "}") {
					od--
					if (od == 0) {
						if (obj ~ ("\"section\"[[:space:]]*:[[:space:]]*\"" s "\"") && match(obj, /"ifname"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
							fn = substr(obj, RSTART, RLENGTH); sub(/^[^:]*:[[:space:]]*"/, "", fn); sub(/"$/, "", fn)
							if (fn != "") { print fn; exit }
						}
						obj = ""
					}
				}
			}
			t = rest
		}
	}'
}

_ark_ftsae_bssid_for_iface() {
	local sec="${1:-}" idx="${2:-1}" ifn mac nid h2
	mac="$(_ark_rrm_uci get "wireless.${sec}.macaddr" 2>/dev/null | tr 'A-F' 'a-f' || true)"
	if ! printf '%s' "$mac" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; then
		ifn="$(_ark_rrm_uci get "wireless.${sec}.ifname" 2>/dev/null || true)"
		[ -n "$ifn" ] || ifn="$(_ark_ftsae_ubus_ifname_for_sec "$sec" 2>/dev/null || true)"
		[ -n "$ifn" ] && [ -r "${ARK_ROOT:-}/sys/class/net/${ifn}/address" ] && read -r mac < "${ARK_ROOT:-}/sys/class/net/${ifn}/address" 2>/dev/null || true
		mac="$(printf '%s' "$mac" | tr 'A-F' 'a-f')"
		if ! printf '%s' "$mac" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' && [ -n "$ifn" ] && command -v iwinfo >/dev/null 2>&1; then
			mac="$(iwinfo "$ifn" info 2>/dev/null | _ark_rrm_parse_iwinfo | cut -d'|' -f5)"
		fi
	fi
	if ! printf '%s' "$mac" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; then
		nid="$(ark_cluster_node_id)"; h2="$(printf '%02x' $(( (idx % 250) + 1 )))"
		printf '%s' "$nid" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' && mac="${nid%:*}:${h2}" || mac="02:aa:bb:cc:dd:${h2}"
	fi
	printf '%s\n' "$mac"
}

_ark_ftsae_parse_entries_json() {
	printf '%s' "${1:-}" | tr '\n' ' ' | awk '{
		s=$0
		while (match(s, /\{[^{}]*"bssid"[^{}]*\}/)) {
			o=substr(s,RSTART,RLENGTH); s=substr(s,RSTART+RLENGTH)
			b=""; n=""; d=""
			if (match(o,/"bssid"[[:space:]]*:[[:space:]]*"[^"]*"/)) { b=substr(o,RSTART,RLENGTH); sub(/^[^:]*:[[:space:]]*"/,"",b); sub(/"$/,"",b) }
			if (match(o,/"nasid"[[:space:]]*:[[:space:]]*"[^"]*"/)) { n=substr(o,RSTART,RLENGTH); sub(/^[^:]*:[[:space:]]*"/,"",n); sub(/"$/,"",n) }
			if (match(o,/"ssid"[[:space:]]*:[[:space:]]*"[^"]*"/))  { d=substr(o,RSTART,RLENGTH); sub(/^[^:]*:[[:space:]]*"/,"",d); sub(/"$/,"",d) }
			b=tolower(b); t=b
			if (gsub(/:/,"",t)==5 && length(t)==12 && t~/^[0-9a-f]+$/) {
				n=tolower(n); if (length(n)!=12 || n!~/^[0-9a-f]+$/) n=t
				if (!seen[b "|" d]++) printf "%s|%s|%s\n", b, n, d
			}
		}
	}'
}

_ark_ftsae_local_entries_lines() {
	local elig_ifs sec idx=0 bssid nasid ssid
	elig_ifs="$(_ark_ftsae_eligible_ifaces)"
	for sec in $elig_ifs; do
		idx=$((idx + 1)); bssid="$(_ark_ftsae_bssid_for_iface "$sec" "$idx")"; nasid="$(printf '%s' "$bssid" | tr -d ':')"
		ssid="$(_ark_rrm_uci get "wireless.${sec}.ssid" 2>/dev/null || echo '')"
		printf '%s|%s|%s\n' "$bssid" "$nasid" "$ssid"
	done
}

_ark_ftsae_entries_lines_to_json() {
	local lines="${1:-}" out="[" first=1 b n s seen=" "
	while IFS='|' read -r b n s; do
		[ -n "$b" ] && [ -n "$n" ] || continue
		case "$seen" in *" ${b}|${s} "*) continue ;; esac
		seen="${seen}${b}|${s} "
		[ "$first" = "1" ] && first=0 || out="${out},"
		out="${out}$(printf '{"bssid":"%s","nasid":"%s","ssid":"%s"}' "$b" "$n" "$(json_escape "$s")")"
	done <<EOF
$lines
EOF
	printf '%s]\n' "$out"
}

_ark_ftsae_usteer_remote_entries() {
	local out
	command -v ubus >/dev/null 2>&1 || return 0
	out="$(ubus call usteer remote_info 2>/dev/null || true)"
	[ -n "$out" ] && _ark_ftsae_parse_entries_json "$out"
}

_ark_ftsae_write_vaps() {
	local fkey="${1:-}" extra_entries="${2:-}" elig_ifs md_base sec idx=0 bssid nasid ssid enc w11 all_entries spec_bssids e_bssid e_nas e_ssid cur_v seen_b
	elig_ifs="$(_ark_ftsae_eligible_ifaces)"; [ -n "$elig_ifs" ] || return 1
	md_base="$(_ark_rrm_uci get equipe_dashboard.mesh.mobility_domain 2>/dev/null || true)"
	printf '%s' "$md_base" | grep -Eq '^[0-9A-Fa-f]{4}$' || md_base="a1b2"
	all_entries="$(_ark_ftsae_local_entries_lines)"
	[ -n "$extra_entries" ] && all_entries="${all_entries}${all_entries:+
}${extra_entries}"
	spec_bssids=" "
	while IFS='|' read -r e_bssid e_nas e_ssid; do
		[ -n "$e_bssid" ] && [ -n "$e_ssid" ] && spec_bssids="${spec_bssids}${e_bssid} "
	done <<EOF
$all_entries
EOF

	idx=0
	for sec in $elig_ifs; do
		idx=$((idx + 1)); bssid="$(_ark_ftsae_bssid_for_iface "$sec" "$idx")"; nasid="$(printf '%s' "$bssid" | tr -d ':')"
		ssid="$(_ark_rrm_uci get "wireless.${sec}.ssid" 2>/dev/null || echo '')"
		enc="$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo 'sae')"
		[ "$enc" = "sae" ] && w11="2" || w11="1"
		if [ -z "$(_ark_rrm_uci get "equipe_dashboard.roaming.saved_ftsae_r11_${sec}" 2>/dev/null || true)" ]; then
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.ieee80211r" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_r11_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.ft_psk_generate_local" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_ftlocal_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.ft_over_ds" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_ftods_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.reassociation_deadline" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_rdl_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.mobility_domain" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_md_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.nasid" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_nasid_${sec}=${cur_v:-__unset__}"
			cur_v="$(_ark_rrm_uci get "wireless.${sec}.ieee80211w" 2>/dev/null || true)"; _ark_rrm_uci set "equipe_dashboard.roaming.saved_ftsae_11w_${sec}=${cur_v:-__unset__}"
		fi
		_ark_rrm_uci set "wireless.${sec}.ieee80211r=1"
		_ark_rrm_uci set "wireless.${sec}.ft_psk_generate_local=0"
		_ark_rrm_uci set "wireless.${sec}.ft_over_ds=0"
		_ark_rrm_uci set "wireless.${sec}.reassociation_deadline=20000"
		_ark_rrm_uci set "wireless.${sec}.pmk_r1_push=1"
		_ark_rrm_uci set "wireless.${sec}.r0_key_lifetime=10000"
		_ark_rrm_uci set "wireless.${sec}.nasid=${nasid}"
		_ark_rrm_uci set "wireless.${sec}.mobility_domain=${md_base}"
		_ark_rrm_uci set "wireless.${sec}.ieee80211w=${w11}"
		_ark_rrm_uci delete "wireless.${sec}.r0kh" 2>/dev/null || true
		_ark_rrm_uci delete "wireless.${sec}.r1kh" 2>/dev/null || true
		seen_b=" "
		while IFS='|' read -r e_bssid e_nas e_ssid; do
			[ -n "$e_bssid" ] && [ -n "$e_nas" ] || continue
			if [ -z "$e_ssid" ]; then
				case "$spec_bssids" in *" ${e_bssid} "*) continue ;; esac
			elif [ "$e_ssid" != "$ssid" ]; then
				continue
			fi
			case "$seen_b" in *" ${e_bssid} "*) continue ;; esac
			seen_b="${seen_b}${e_bssid} "
			_ark_rrm_uci add_list "wireless.${sec}.r0kh=${e_bssid},${e_nas},${fkey}"
			_ark_rrm_uci add_list "wireless.${sec}.r1kh=${e_bssid},${e_bssid},${fkey}"
		done <<EOF
$all_entries
EOF
	done
	_ark_rrm_uci commit wireless 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
}

ark_ftsae_disable() {
	local reason="${1:-user_disabled}" async_reload="${2:-0}" sec enc sv k
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.roaming=roaming
	_ark_rrm_uci set equipe_dashboard.roaming.ft_sae_enabled='0'
	_ark_rrm_uci delete equipe_dashboard.roaming.ft_sae_synced_from_master 2>/dev/null || true
	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		sv="$(_ark_rrm_uci get "equipe_dashboard.roaming.saved_ftsae_r11_${sec}" 2>/dev/null || true)"
		enc="$(_ark_rrm_uci get "wireless.${sec}.encryption" 2>/dev/null || echo '')"
		if [ -n "$sv" ] || { case "$enc" in *sae*) [ "$(_ark_rrm_uci get "wireless.${sec}.ieee80211r" 2>/dev/null || echo '0')" = "1" ] ;; *) false ;; esac; }; then
			_ark_rrm_uci delete "wireless.${sec}.ieee80211r" 2>/dev/null || true
			for k in ft_psk_generate_local ft_over_ds reassociation_deadline mobility_domain pmk_r1_push r0_key_lifetime nasid r1_key_holder ft_iface rxkh_file r0kh r1kh; do
				_ark_rrm_uci delete "wireless.${sec}.${k}" 2>/dev/null || true
			done
			sv="$(_ark_rrm_uci get "equipe_dashboard.roaming.saved_ftsae_11w_${sec}" 2>/dev/null || true)"
			if [ "$sv" = "__unset__" ]; then _ark_rrm_uci delete "wireless.${sec}.ieee80211w" 2>/dev/null || true
			elif [ -n "$sv" ]; then _ark_rrm_uci set "wireless.${sec}.ieee80211w=${sv}"; fi
			for k in r11 ftlocal ftods rdl md nasid 11w; do _ark_rrm_uci delete "equipe_dashboard.roaming.saved_ftsae_${k}_${sec}" 2>/dev/null || true; done
		fi
	done
	_ark_rrm_uci commit wireless 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	if { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_TEST_FTSAE_REMOTE_RELOAD:-0}" = "1" ]; } && command -v wifi >/dev/null 2>&1 && ! { command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; }; then
		if [ "$async_reload" = "1" ]; then
			( _ark_rrm_reset_subshell_lock; sleep 1; _ark_rrm_with_mut_lock "ftsae_async_dis" wifi reload >/dev/null 2>&1 || true ) </dev/null >/dev/null 2>&1 &
		else
			wifi reload >/dev/null 2>&1 || true
		fi
	fi
	printf '{"ok":true,"enabled":false,"reason":"%s"}\n' "$(json_escape "$reason")"
}

ark_ftsae_sync_cluster() {
	local action="${1:-sync}" extra_lines="${2:-}" out_file="${3:-}" fkey all_lines entries_json peers_raw peer_ips ip synced=0 failed=0 payload ep resp parsed_resp
	fkey="$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null | tr 'A-F' 'a-f' | tr -cd '0-9a-f' || true)"
	if [ "$action" = "sync" ] && [ "${#fkey}" -ne 64 ]; then echo "Chave ft_sae_key ausente para sincronizacao." >&2; return 1; fi
	all_lines="$(_ark_ftsae_local_entries_lines)"
	[ -n "$extra_lines" ] && all_lines="${all_lines}${all_lines:+
}${extra_lines}"
	entries_json="$(_ark_ftsae_entries_lines_to_json "$all_lines")"; ep="$(date +%s 2>/dev/null || echo 1)"
	[ "$action" = "disable" ] && payload="$(printf '{"action":"disable","plan_epoch":%s}' "$ep")" || \
		payload="$(printf '{"action":"sync","plan_epoch":%s,"ft_sae_key":"%s","entries":%s}' "$ep" "$fkey" "$entries_json")"
	peers_raw="$(ark_cluster_peers_json)"
	peer_ips="$(printf '%s' "$peers_raw" | tr '\n' ' ' | awk '{s=$0;while(match(s,/"ip"[[:space:]]*:[[:space:]]*"[^"]+"/)){ip=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH);sub(/^"ip"[[:space:]]*:[[:space:]]*"/,"",ip);sub(/"$/,"",ip);if(ip!="")print ip}}')"
	[ -n "$out_file" ] && : > "$out_file" 2>/dev/null || true
	for ip in $peer_ips; do
		_ark_cluster_valid_ip "$ip" || continue
		if resp="$(ark_cluster_http_call "$ip" "POST" "ftsae_sync" "$payload" 2>/dev/null)"; then
			synced=$((synced + 1))
			if [ -n "$out_file" ] && [ -n "$resp" ]; then
				parsed_resp="$(_ark_ftsae_parse_entries_json "$resp")"
				[ -n "$parsed_resp" ] && printf '%s\n' "$parsed_resp" >> "$out_file"
			fi
		else
			failed=$((failed + 1))
		fi
	done
	printf '{"ok":true,"action":"%s","synced":%s,"failed":%s}\n' "$(json_escape "$action")" "$synced" "$failed"
}

ark_ftsae_apply() {
	local p_json elig reason fkey peers_raw usteer_entries peer_radio_entries remote_entries tmp_resp sync_res synced_cnt resp_entries merged_remote
	p_json="$(ark_ftsae_probe)"; elig="$(_ark_rrm_json_get_scalar "$p_json" "eligible")"; reason="$(_ark_rrm_json_get_str "$p_json" "reason")"
	if [ "$elig" != "true" ]; then
		[ "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ] && ark_ftsae_disable "rollback_${reason}" >/dev/null 2>&1 || true
		printf '{"ok":false,"enabled":false,"reason":"%s"}\n' "$(json_escape "$reason")"
		printf 'FT-SAE bloqueado pelo portao: %s\n' "$reason" >&2
		return 1
	fi
	_ark_ftsae_ensure_key
	fkey="$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null | tr 'A-F' 'a-f' | tr -cd '0-9a-f' || true)"
	peers_raw="$(ark_cluster_peers_json)"
	usteer_entries="$(_ark_ftsae_usteer_remote_entries)"
	peer_radio_entries="$(_ark_ftsae_parse_entries_json "$peers_raw")"
	remote_entries="${usteer_entries}${usteer_entries:+
}${peer_radio_entries}"
	_ark_rrm_uci set equipe_dashboard.roaming=roaming
	_ark_rrm_uci set equipe_dashboard.roaming.ft_sae_enabled='1'
	_ark_ftsae_write_vaps "$fkey" "$remote_entries" || { ark_ftsae_disable "write_failed" >/dev/null 2>&1 || true; return 1; }
	tmp_resp="${ARK_ROOT:-}/tmp/ark-ftsae-sync-entries.$$"
	mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
	sync_res="$(ark_ftsae_sync_cluster sync "$remote_entries" "$tmp_resp" 2>/dev/null || true)"
	synced_cnt="$(_ark_rrm_json_get_scalar "$sync_res" "synced")"; case "$synced_cnt" in ''|*[!0-9]*) synced_cnt=0 ;; esac
	resp_entries="$( [ -s "$tmp_resp" ] && cat "$tmp_resp" 2>/dev/null || true )"
	rm -f "$tmp_resp" 2>/dev/null || true
	if [ -n "$resp_entries" ]; then
		merged_remote="${resp_entries}${usteer_entries:+
}${usteer_entries}${peer_radio_entries:+
}${peer_radio_entries}"
		_ark_ftsae_write_vaps "$fkey" "$merged_remote" || true
		[ "$synced_cnt" -gt 1 ] && ark_ftsae_sync_cluster sync "$merged_remote" >/dev/null 2>&1 || true
	fi
	[ -z "${ARK_ROOT:-}" ] && command -v wifi >/dev/null 2>&1 && ! { command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; } && wifi reload >/dev/null 2>&1 || true
	printf '{"ok":true,"enabled":true,"reason":"applied"}\n'
}

ark_ftsae_apply_remote_sync() {
	local body_json="${1:-}" action ep fkey caps w_ft w_wnm entries local_json
	action="$(_ark_rrm_json_get_str "$body_json" "action")"; [ -n "$action" ] || action="sync"
	ep="$(_ark_rrm_json_get_scalar "$body_json" "plan_epoch")"; case "$ep" in ''|*[!0-9]*) ep="$(date +%s 2>/dev/null || echo 1)" ;; esac
	[ "$action" = "disable" ] && { ark_ftsae_disable "remote_sync_disable" 1; return 0; }
	if _ark_adv_is_qsdk || _ark_adv_has_blocked_ftsae_driver; then printf '{"ok":false,"error":"platform_or_driver_blocked"}\n'; return 1; fi
	caps="$(ark_adv_wpad_caps)"; w_ft="$(printf '%s' "$caps" | cut -d'|' -f1)"; w_wnm="$(printf '%s' "$caps" | cut -d'|' -f2)"
	[ "$w_ft" = "1" ] && [ "$w_wnm" = "1" ] || { printf '{"ok":false,"error":"wpad_not_full"}\n'; return 1; }
	fkey="$(_ark_rrm_json_get_str "$body_json" "ft_sae_key" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')"
	[ "${#fkey}" -eq 64 ] || { printf '{"ok":false,"error":"invalid_ft_sae_key"}\n'; return 1; }
	[ -n "$(_ark_ftsae_eligible_ifaces)" ] || { printf '{"ok":false,"error":"no_eligible_sae_ssid"}\n'; return 1; }
	entries="$(_ark_ftsae_parse_entries_json "$body_json")"
	ark_rrm_save_rollback_snapshot "$ep"
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.roaming=roaming
	_ark_rrm_uci set "equipe_dashboard.roaming.ft_sae_key=${fkey}"
	_ark_rrm_uci set equipe_dashboard.roaming.ft_sae_enabled='1'
	_ark_rrm_uci set equipe_dashboard.roaming.ft_sae_synced_from_master='1'
	_ark_ftsae_write_vaps "$fkey" "$entries" || return 1
	local_json="$(_ark_ftsae_entries_lines_to_json "$(_ark_ftsae_local_entries_lines)")"
	if { [ -z "${ARK_ROOT:-}" ] || [ "${ARK_TEST_FTSAE_REMOTE_RELOAD:-0}" = "1" ]; } && ! { command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; }; then
		(
			_ark_rrm_reset_subshell_lock
			sleep 1
			command -v wifi >/dev/null 2>&1 && _ark_rrm_with_mut_lock "ftsae_async_reload" wifi reload >/dev/null 2>&1 || true
			ark_rrm_schedule_rollback "$ep" "${ARK_TEST_FTSAE_RB_SEC:-60}" 0 1 local_master >/dev/null 2>&1 || true
			[ -f "${ARK_ROOT:-}/tmp/ark-rrm-ack.${ep}" ] || _ark_rrm_with_mut_lock "ftsae_async_rb" ark_ftsae_disable "remote_sync_rollback" 0 >/dev/null 2>&1 || true
		) </dev/null >/dev/null 2>&1 &
	fi
	printf '{"ok":true,"op":"ftsae_sync","plan_epoch":%s,"applied":true,"entries":%s}\n' "$ep" "$local_json"
}

# ==============================================================================
# 2. PREAMBLE PUNCTURING (6 GATES AND DE #73 — DEFAULT OFF, OPT-IN 75 [50..90])
# ==============================================================================

ark_punct_probe() {
	local enabled thr caps w_punct iw_txt phy_punct="false" has_eht="false" is_auto="false" eligible="false" reason="unsupported" dev band ht ch elig_radios=""
	[ "$(_ark_rrm_uci get equipe_dashboard.rrm_adv.punct_enabled 2>/dev/null || echo '0')" = "1" ] && enabled="true" || enabled="false"
	thr="$(_ark_rrm_uci get equipe_dashboard.rrm_adv.punct_threshold 2>/dev/null || echo '0')"
	case "$thr" in ''|*[!0-9]*) thr=0 ;; esac
	if _ark_adv_is_qsdk; then
		printf '{"enabled":%s,"threshold":%s,"eligible":false,"reason":"qsdk_blocked","phy_punct":false,"is_auto":false,"has_eht":false}\n' "$enabled" "$thr"
		return 0
	fi
	caps="$(ark_adv_wpad_caps)"; w_punct="$(printf '%s' "$caps" | cut -d'|' -f4)"
	iw_txt="$( [ -r "${ARK_ROOT:-}/tmp/ark-iw-info.cache" ] && cat "${ARK_ROOT:-}/tmp/ark-iw-info.cache" 2>/dev/null || { command -v iw >/dev/null 2>&1 && iw list 2>/dev/null || true; } )"
	printf '%s' "$iw_txt" | grep -q '\[ PUNCT \]' && phy_punct="true"
	printf '%s' "$iw_txt" | grep -q 'EHT' && has_eht="true"
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"; case "$band" in 5g|6g) ;; *) continue ;; esac
		ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || echo '')"; case "$ht" in EHT80|EHT160|EHT320) ;; *) continue ;; esac
		ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || echo 'auto')"
		[ "$ch" = "auto" ] || [ "$ch" = "0" ] && { is_auto="true"; elig_radios="${elig_radios}${elig_radios:+ }${dev}"; }
	done
	if [ "$w_punct" != "1" ]; then reason="wpad_no_ieee80211be"
	elif [ "$phy_punct" != "true" ]; then reason="driver_no_punct_feature"
	elif [ "$has_eht" != "true" ]; then reason="no_eht_capability"
	elif [ -z "$elig_radios" ]; then reason="requires_eht_5g_6g_auto_channel"
	else eligible="true"; reason="ready"; fi
	printf '{"enabled":%s,"threshold":%s,"eligible":%s,"reason":"%s","phy_punct":%s,"is_auto":%s,"has_eht":%s}\n' \
		"$enabled" "$thr" "$eligible" "$reason" "$phy_punct" "$is_auto" "$has_eht"
}

ark_punct_disable() {
	local dev sv_opts
	_ark_adv_init_cfg
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		sv_opts="$(_ark_rrm_uci get "equipe_dashboard.rrm_adv.saved_punct_opts_${dev}" 2>/dev/null || true)"
		if [ -n "$sv_opts" ] || _ark_adv_get_hostapd_opts "$dev" | grep -q '^punct_acs_threshold='; then
			_ark_adv_replace_hostapd_opts_filtered "$dev" '^punct_acs_threshold=' ""
			_ark_rrm_uci delete "equipe_dashboard.rrm_adv.saved_punct_opts_${dev}" 2>/dev/null || true
		fi
	done
	_ark_rrm_uci set equipe_dashboard.rrm_adv=rrm_adv
	_ark_rrm_uci set equipe_dashboard.rrm_adv.punct_enabled='0'
	_ark_rrm_uci set equipe_dashboard.rrm_adv.punct_threshold='0'
	_ark_rrm_uci commit wireless 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	printf '{"ok":true,"enabled":false,"threshold":0}\n'
}

ark_punct_apply() {
	local thr="${1:-75}" p_json elig reason dev band ht ch cur_opts
	case "$thr" in
		0|off|disable) ark_punct_disable; return $? ;;
		''|*[!0-9]*) echo "Limiar punct_acs_threshold invalido: $thr (use 0 ou 50..90; padrao 75)" >&2; return 2 ;;
	esac
	if [ "$thr" -lt 50 ] || [ "$thr" -gt 90 ]; then
		echo "Limiar punct_acs_threshold fora da faixa segura (50..90; recomendado 75, nunca 20): $thr" >&2; return 2
	fi
	p_json="$(ark_punct_probe)"; elig="$(_ark_rrm_json_get_scalar "$p_json" "eligible")"; reason="$(_ark_rrm_json_get_str "$p_json" "reason")"
	if [ "$elig" != "true" ]; then
		printf '{"ok":false,"enabled":false,"threshold":0,"reason":"%s"}\n' "$(json_escape "$reason")"
		printf 'Preamble Puncturing bloqueado: %s\n' "$reason" >&2; return 1
	fi
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.rrm_adv=rrm_adv
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"; case "$band" in 5g|6g) ;; *) continue ;; esac
		ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || echo '')"; case "$ht" in EHT80|EHT160|EHT320) ;; *) continue ;; esac
		ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || echo 'auto')"; [ "$ch" = "auto" ] || [ "$ch" = "0" ] || continue
		if [ -z "$(_ark_rrm_uci get "equipe_dashboard.rrm_adv.saved_punct_opts_${dev}" 2>/dev/null || true)" ]; then
			cur_opts="$(_ark_adv_get_hostapd_opts "$dev" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
			_ark_rrm_uci set "equipe_dashboard.rrm_adv.saved_punct_opts_${dev}=${cur_opts:-__unset__}"
		fi
		_ark_adv_replace_hostapd_opts_filtered "$dev" '^punct_acs_threshold=' "punct_acs_threshold=${thr}"
	done
	_ark_rrm_uci set equipe_dashboard.rrm_adv.punct_enabled='1'
	_ark_rrm_uci set "equipe_dashboard.rrm_adv.punct_threshold=${thr}"
	_ark_rrm_uci commit wireless 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	[ -z "${ARK_ROOT:-}" ] && command -v wifi >/dev/null 2>&1 && wifi reload >/dev/null 2>&1 || true
	printf '{"ok":true,"enabled":true,"threshold":%s}\n' "$thr"
}

# ==============================================================================
# 3. AFC 6 GHz READINESS & OPT-IN GUARDADO (5 GATES DE #72 + WATCHDOG LPI)
# ==============================================================================

_ark_afc_country_policy() {
	case "$(printf '%s' "${1:-00}" | tr 'a-z' 'A-Z')" in
		US|CA) printf 'eligible_commercial|5925-6425,6525-6875\n' ;;
		BR)    printf 'regulatory_pending|5925-6425\n' ;;
		EU|DE|FR|ES|IT|PT|NL|BE|AT|CH|PL|SE|NO|DK|FI|IE|CZ|GR|HU|RO|BG|HR|SK|SI|LT|LV|EE|LU|MT|CY|GB|UK) printf 'not_permitted|5945-6425\n' ;;
		*)     printf 'unknown_lpi_only|5925-6425\n' ;;
	esac
}

ark_afc_probe() {
	local root_p="${ARK_ROOT:-}" r6 has_6g="false" cc pol_pair c_pol freq_rng is_qsdk=0 driver_sp="false"
	local caps w_afc="false" afcd_sock afcd_bin=0 afcd_ready="false" enabled cfg_state last_fb serial cert_id lat lon height_m fb_lpi rpt state reason
	r6="$(_ark_rrm_radio_by_band 6g 2>/dev/null || true)"; [ -n "$r6" ] && has_6g="true"
	[ -n "$r6" ] && cc="$(_ark_rrm_uci get "wireless.${r6}.country" 2>/dev/null || echo 'BR')" || \
		cc="$(_ark_rrm_uci get wireless.radio1.country 2>/dev/null || _ark_rrm_uci get wireless.radio0.country 2>/dev/null || echo 'BR')"
	cc="$(printf '%s' "$cc" | tr 'a-z' 'A-Z')"
	pol_pair="$(_ark_afc_country_policy "$cc")"; c_pol="${pol_pair%%|*}"; freq_rng="${pol_pair#*|}"
	_ark_adv_is_qsdk && is_qsdk=1
	caps="$(ark_adv_wpad_caps)"; [ "$(printf '%s' "$caps" | cut -d'|' -f3)" = "1" ] && w_afc="true"
	afcd_sock="$(_ark_rrm_uci get equipe_dashboard.afc.afcd_sock 2>/dev/null || echo '/var/run/afcd.sock')"
	[ -x "${root_p}/usr/sbin/afcd" ] || [ -x "${root_p}/usr/bin/afcd" ] && afcd_bin=1
	[ "$afcd_bin" = "0" ] && [ -z "$root_p" ] && command -v afcd >/dev/null 2>&1 && afcd_bin=1
	[ "$afcd_bin" = "1" ] && [ -S "$afcd_sock" ] && afcd_ready="true"
	[ "$has_6g" = "true" ] && [ "$is_qsdk" = "0" ] && driver_sp="true"

	[ "$(_ark_rrm_uci get equipe_dashboard.afc.enabled 2>/dev/null || echo '0')" = "1" ] && enabled="true" || enabled="false"
	cfg_state="$(_ark_rrm_uci get equipe_dashboard.afc.state 2>/dev/null || true)"
	last_fb="$(_ark_rrm_uci get equipe_dashboard.afc.last_fallback_reason 2>/dev/null || true)"
	serial="$(_ark_rrm_uci get equipe_dashboard.afc.serial_number 2>/dev/null || true)"
	cert_id="$(_ark_rrm_uci get equipe_dashboard.afc.cert_id 2>/dev/null || true)"
	lat="$(_ark_rrm_uci get equipe_dashboard.afc.lat 2>/dev/null || true)"
	lon="$(_ark_rrm_uci get equipe_dashboard.afc.lon 2>/dev/null || true)"
	height_m="$(_ark_rrm_uci get equipe_dashboard.afc.height_m 2>/dev/null || echo '3.0')"
	[ "$(_ark_rrm_uci get equipe_dashboard.afc.fallback_lpi 2>/dev/null || echo '1')" = "0" ] && fb_lpi="false" || fb_lpi="true"
	rpt="$( [ -n "$r6" ] && _ark_rrm_uci get "wireless.${r6}.reg_power_type" 2>/dev/null || echo '0' )"

	if [ "$has_6g" != "true" ]; then state="unavailable"; reason="no_6g_radio"
	elif [ "$is_qsdk" = "1" ]; then state="unavailable"; reason="qsdk_vendor_managed"
	elif [ "$cfg_state" = "fallback_lpi" ]; then state="fallback_lpi"; reason="${last_fb:-fallback_lpi}"
	elif [ "$c_pol" = "not_permitted" ]; then state="unavailable"; reason="country_not_permitted"
	elif [ "$c_pol" = "regulatory_pending" ]; then state="regulatory_pending"; reason="regulatory_pending_br"
	elif [ "$c_pol" != "eligible_commercial" ]; then state="unavailable"; reason="country_not_eligible"
	elif [ "$w_afc" != "true" ]; then state="unavailable"; reason="wpad_no_config_afc"
	elif [ "$afcd_ready" != "true" ]; then state="ready_pending"; reason="afcd_missing_or_stopped"
	elif [ "$enabled" = "true" ] && { [ "$rpt" = "1" ] || [ "$rpt" = "4" ]; }; then state="active_sp"; reason="active_standard_power"
	else state="ready_pending"; reason="ready_opt_in"; fi

	printf '{"enabled":%s,"state":"%s","reason":"%s","country":"%s","country_policy":"%s","has_6g":%s,"driver_sp_capable":%s,"wpad_has_afc":%s,"afcd_ready":%s,"freq_range":"%s","fallback_lpi":%s,"last_fallback_reason":"%s","serial_number":"%s","cert_id":"%s","lat":"%s","lon":"%s","height_m":"%s","afcd_sock":"%s"}\n' \
		"$enabled" "$state" "$reason" "$(json_escape "$cc")" "$c_pol" "$has_6g" "$driver_sp" "$w_afc" "$afcd_ready" \
		"$freq_rng" "$fb_lpi" "$(json_escape "$last_fb")" "$(json_escape "$serial")" "$(json_escape "$cert_id")" \
		"$(json_escape "$lat")" "$(json_escape "$lon")" "$(json_escape "$height_m")" "$(json_escape "$afcd_sock")"
}

ark_afc_disable() {
	local reason="${1:-user_disabled}" mode_state="${2:-disabled}" r6 sv_rpt
	r6="$(_ark_rrm_radio_by_band 6g 2>/dev/null || true)"
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.afc=afc
	if [ -n "$r6" ]; then
		sv_rpt="$(_ark_rrm_uci get equipe_dashboard.afc.saved_reg_power_type 2>/dev/null || true)"
		if [ "$sv_rpt" = "__unset__" ]; then _ark_rrm_uci delete "wireless.${r6}.reg_power_type" 2>/dev/null || true
		elif [ -n "$sv_rpt" ] && [ "$sv_rpt" != "1" ] && [ "$sv_rpt" != "4" ]; then _ark_rrm_uci set "wireless.${r6}.reg_power_type=${sv_rpt}"
		else _ark_rrm_uci set "wireless.${r6}.reg_power_type=0"; fi
		_ark_adv_replace_hostapd_opts_filtered "$r6" '^(afcd_sock|afc_[a-z_]+)=' ""
		_ark_rrm_uci commit wireless 2>/dev/null || true
	fi
	_ark_rrm_uci delete equipe_dashboard.afc.saved_reg_power_type 2>/dev/null || true
	_ark_rrm_uci delete equipe_dashboard.afc.saved_hostapd_options 2>/dev/null || true
	if [ "$mode_state" = "fallback_lpi" ]; then
		_ark_rrm_uci set equipe_dashboard.afc.enabled='0'
		_ark_rrm_uci set equipe_dashboard.afc.state='fallback_lpi'
		_ark_rrm_uci set "equipe_dashboard.afc.last_fallback_reason=${reason}"
	else
		_ark_rrm_uci set equipe_dashboard.afc.enabled='0'
		_ark_rrm_uci set equipe_dashboard.afc.state='disabled'
		_ark_rrm_uci set equipe_dashboard.afc.last_fallback_reason=''
	fi
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	[ -z "${ARK_ROOT:-}" ] && [ -n "$r6" ] && command -v wifi >/dev/null 2>&1 && wifi reload "$r6" >/dev/null 2>&1 || true
	printf '{"ok":true,"enabled":false,"state":"%s","reason":"%s"}\n' "$mode_state" "$(json_escape "$reason")"
}

ark_afc_apply() {
	local en="${1:-0}" serial="${2:-}" cert_id="${3:-}" lat="${4:-}" lon="${5:-}" height_m="${6:-3.0}" sock="${7:-/var/run/afcd.sock}"
	local r6 p_json c_pol has_6g w_afc a_rdy freq_rng reason cur_rpt cur_opts afc_lines
	[ -n "$serial" ] && ! printf '%s' "$serial" | grep -Eq '^[A-Za-z0-9._-]{1,64}$' && { echo "Serial AFC invalido" >&2; return 2; }
	[ -n "$cert_id" ] && ! printf '%s' "$cert_id" | grep -Eq '^[A-Za-z0-9._:-]{3,96}$' && { echo "Cert ID AFC invalido" >&2; return 2; }
	[ -n "$lat" ] && ! printf '%s' "$lat" | grep -Eq '^-?[0-9]+(\.[0-9]+)?$' && { echo "Latitude AFC invalida" >&2; return 2; }
	[ -n "$lon" ] && ! printf '%s' "$lon" | grep -Eq '^-?[0-9]+(\.[0-9]+)?$' && { echo "Longitude AFC invalida" >&2; return 2; }
	[ -n "$height_m" ] && ! printf '%s' "$height_m" | grep -Eq '^[0-9]+(\.[0-9]+)?$' && { echo "Altura AFC invalida" >&2; return 2; }
	case "$sock" in *..*) echo "Socket afcd invalido" >&2; return 2 ;; esac
	printf '%s' "$sock" | grep -Eq '^/[A-Za-z0-9._/-]+$' || { echo "Socket afcd invalido" >&2; return 2; }

	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.afc=afc
	[ -n "$serial" ] && _ark_rrm_uci set "equipe_dashboard.afc.serial_number=${serial}"
	[ -n "$cert_id" ] && _ark_rrm_uci set "equipe_dashboard.afc.cert_id=${cert_id}"
	[ -n "$lat" ] && _ark_rrm_uci set "equipe_dashboard.afc.lat=${lat}"
	[ -n "$lon" ] && _ark_rrm_uci set "equipe_dashboard.afc.lon=${lon}"
	_ark_rrm_uci set "equipe_dashboard.afc.height_m=${height_m}"
	_ark_rrm_uci set "equipe_dashboard.afc.afcd_sock=${sock}"
	_ark_rrm_uci set equipe_dashboard.afc.fallback_lpi='1'
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	case "$en" in 0|false|off) ark_afc_disable "user_disabled" "disabled"; return $? ;; esac

	p_json="$(ark_afc_probe)"
	has_6g="$(_ark_rrm_json_get_scalar "$p_json" "has_6g")"; w_afc="$(_ark_rrm_json_get_scalar "$p_json" "wpad_has_afc")"
	a_rdy="$(_ark_rrm_json_get_scalar "$p_json" "afcd_ready")"; c_pol="$(_ark_rrm_json_get_str "$p_json" "country_policy")"
	freq_rng="$(_ark_rrm_json_get_str "$p_json" "freq_range")"; reason="$(_ark_rrm_json_get_str "$p_json" "reason")"
	if [ "$has_6g" != "true" ] || [ "$w_afc" != "true" ] || [ "$a_rdy" != "true" ] || [ "$c_pol" != "eligible_commercial" ]; then
		_ark_rrm_uci set equipe_dashboard.afc.enabled='0'; _ark_rrm_uci commit equipe_dashboard 2>/dev/null || true; _ark_adv_protect_secrets
		printf '{"ok":false,"enabled":false,"state":"%s","reason":"%s"}\n' "$(_ark_rrm_json_get_str "$p_json" "state")" "$(json_escape "$reason")"
		printf 'AFC Standard Power bloqueado: %s (%s)\n' "$reason" "$c_pol" >&2; return 1
	fi
	[ -n "$serial" ] && [ -n "$cert_id" ] && [ -n "$lat" ] && [ -n "$lon" ] || { echo "Campos obrigatorios AFC ausentes." >&2; return 2; }
	r6="$(_ark_rrm_radio_by_band 6g 2>/dev/null || true)"; [ -n "$r6" ] || return 1
	if [ -z "$(_ark_rrm_uci get equipe_dashboard.afc.saved_reg_power_type 2>/dev/null || true)" ]; then
		cur_rpt="$(_ark_rrm_uci get "wireless.${r6}.reg_power_type" 2>/dev/null || true)"
		_ark_rrm_uci set "equipe_dashboard.afc.saved_reg_power_type=${cur_rpt:-__unset__}"
	fi
	if [ -z "$(_ark_rrm_uci get equipe_dashboard.afc.saved_hostapd_options 2>/dev/null || true)" ]; then
		cur_opts="$(_ark_adv_get_hostapd_opts "$r6" | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
		_ark_rrm_uci set "equipe_dashboard.afc.saved_hostapd_options=${cur_opts:-__unset__}"
	fi
	# NUNCA emitir afc_request_id (gerado internamente em src/ap/afc.c; crasha config_file.c!)
	afc_lines="afcd_sock=${sock}
afc_request_version=1.4
afc_serial_number=${serial}
afc_cert_ids=${cert_id}
afc_location_type=0
afc_linear_polygon=${lon}:${lat}
afc_major_axis=50
afc_minor_axis=50
afc_orientation=0
afc_height=${height_m}
afc_height_type=AGL
afc_vertical_tolerance=5
afc_min_power=24
afc_freq_range=${freq_rng}
afc_op_class=131,132,133,134,137"
	_ark_rrm_uci set "wireless.${r6}.reg_power_type=1"
	_ark_adv_replace_hostapd_opts_filtered "$r6" '^(afcd_sock|afc_[a-z_]+)=' "$afc_lines"
	_ark_rrm_uci set equipe_dashboard.afc.enabled='1'
	_ark_rrm_uci set equipe_dashboard.afc.state='active_sp'
	_ark_rrm_uci set equipe_dashboard.afc.last_fallback_reason=''
	_ark_rrm_uci commit wireless 2>/dev/null || true; _ark_rrm_uci commit equipe_dashboard 2>/dev/null || true; _ark_adv_protect_secrets
	[ -z "${ARK_ROOT:-}" ] && command -v wifi >/dev/null 2>&1 && wifi reload "$r6" >/dev/null 2>&1 || true
	printf '{"ok":true,"enabled":true,"state":"active_sp","freq_range":"%s"}\n' "$freq_rng"
}

ark_afc_watchdog() {
	local en cfg_st sock r6 if6 out ch
	en="$(_ark_rrm_uci get equipe_dashboard.afc.enabled 2>/dev/null || echo '0')"
	cfg_st="$(_ark_rrm_uci get equipe_dashboard.afc.state 2>/dev/null || echo 'disabled')"
	[ "$en" = "1" ] || { printf '{"ok":true,"action":"noop","state":"%s"}\n' "$(json_escape "${cfg_st:-disabled}")"; return 0; }
	sock="$(_ark_rrm_uci get equipe_dashboard.afc.afcd_sock 2>/dev/null || echo '/var/run/afcd.sock')"
	[ -S "$sock" ] || { ark_afc_disable "afcd_sock_down" "fallback_lpi"; return 0; }
	r6="$(_ark_rrm_radio_by_band 6g 2>/dev/null || true)"
	if [ -n "$r6" ] && command -v iwinfo >/dev/null 2>&1; then
		if6="$(_ark_rrm_radio_ifname "$r6" 2>/dev/null || echo "$r6")"
		out="$(iwinfo "$if6" info 2>/dev/null || true)"
		if [ -n "$out" ]; then
			ch="$(printf '%s\n' "$out" | _ark_rrm_parse_iwinfo | cut -d'|' -f1)"
			[ "$ch" = "0" ] || [ -z "$ch" ] && { ark_afc_disable "radio_6g_channel_zero" "fallback_lpi"; return 0; }
		fi
	fi
	printf '{"ok":true,"action":"healthy","state":"active_sp"}\n'
}

# ==============================================================================
# 4. COLETA 802.11k TABELA E-4 (OPT-IN TOGGLE — MANTEM UCI rrm_beacon_report='0')
# ==============================================================================

ark_11k_probe() {
	local enabled eligible="false" reason="unsupported" ub_out state_f cnt=0
	[ "$(_ark_rrm_uci get equipe_dashboard.rrm.beacon_11k_enabled 2>/dev/null || echo '0')" = "1" ] && enabled="true" || enabled="false"
	if _ark_adv_is_qsdk; then reason="qsdk_blocked"
	elif ! command -v ucode >/dev/null 2>&1; then reason="ucode_missing"
	elif ! command -v ubus >/dev/null 2>&1; then reason="ubus_missing"
	else
		ub_out="$(ubus -v list 'hostapd.*' 2>/dev/null || true)"
		printf '%s' "$ub_out" | grep -q '"rrm_beacon_req"' && { eligible="true"; reason="ready"; } || reason="hostapd_no_rrm_beacon_req"
	fi
	state_f="${ARK_ROOT:-}/tmp/ark-rrm-state.json"
	if [ -s "$state_f" ]; then
		cnt="$(tr '\n' ' ' < "$state_f" 2>/dev/null | awk '{if(match($0,/"beacon_11k":[[:space:]]*\{[^}]*"count":[[:space:]]*[0-9]+/)){s=substr($0,RSTART,RLENGTH);sub(/^.*"count":[[:space:]]*/,"",s);print s;exit}}' 2>/dev/null || echo 0)"
		case "$cnt" in ''|*[!0-9]*) cnt=0 ;; esac
	fi
	printf '{"enabled":%s,"eligible":%s,"reason":"%s","count":%s,"entries":[]}\n' "$enabled" "$eligible" "$reason" "$cnt"
}

ark_11k_toggle() {
	local en="${1:-0}" p_json elig reason
	case "$en" in 0|1) ;; *) echo "Valor invalido para rrm-11k-toggle (use 0 ou 1)" >&2; return 2 ;; esac
	if [ "$en" = "1" ]; then
		p_json="$(ark_11k_probe)"; elig="$(_ark_rrm_json_get_scalar "$p_json" "eligible")"; reason="$(_ark_rrm_json_get_str "$p_json" "reason")"
		if [ "$elig" != "true" ]; then
			printf '{"ok":false,"enabled":false,"reason":"%s"}\n' "$(json_escape "$reason")"
			printf 'Coleta 802.11k E-4 bloqueada: %s\n' "$reason" >&2; return 1
		fi
	fi
	_ark_adv_init_cfg
	_ark_rrm_uci set equipe_dashboard.rrm=rrm
	_ark_rrm_uci set "equipe_dashboard.rrm.beacon_11k_enabled=${en}"
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_adv_protect_secrets
	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-rrmd ] && /etc/init.d/ark-rrmd reload >/dev/null 2>&1 || true
	printf '{"ok":true,"enabled":%s}\n' "$([ "$en" = "1" ] && echo true || echo false)"
}

# ==============================================================================
# 5. HOOK DOCTOR & DISPATCHER RPC (handle_rrm_adv)
# ==============================================================================

ark_rrm_adv_doctor_check() {
	local auto_fix="${1:-0}" p_ft p_pu p_afc st_afc
	if [ "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_enabled 2>/dev/null || echo '0')" = "1" ]; then
		p_ft="$(ark_ftsae_probe)"
		if [ "$(_ark_rrm_json_get_scalar "$p_ft" "eligible")" != "true" ]; then
			if [ "$auto_fix" = "1" ]; then
				ark_ftsae_disable "doctor_gate_drift" >/dev/null 2>&1 || true
				command -v add_check >/dev/null 2>&1 && add_check "FT-SAE Centralizado" "FIXED" "Portoes FT-SAE degradados; revertido com seguranca para 802.11r desligado em WPA3."
			else
				command -v add_check >/dev/null 2>&1 && add_check "FT-SAE Centralizado" "WARN" "FT-SAE ativo com portao violado ($(_ark_rrm_json_get_str "$p_ft" "reason"))."
			fi
		fi
	fi
	if [ "$(_ark_rrm_uci get equipe_dashboard.rrm_adv.punct_enabled 2>/dev/null || echo '0')" = "1" ]; then
		p_pu="$(ark_punct_probe)"
		if [ "$(_ark_rrm_json_get_scalar "$p_pu" "eligible")" != "true" ]; then
			if [ "$auto_fix" = "1" ]; then
				ark_punct_disable >/dev/null 2>&1 || true
				command -v add_check >/dev/null 2>&1 && add_check "Preamble Puncturing" "FIXED" "Puncturing removido por incompatibilidade atual ($(_ark_rrm_json_get_str "$p_pu" "reason"))."
			else
				command -v add_check >/dev/null 2>&1 && add_check "Preamble Puncturing" "WARN" "Puncturing ativo fora das precondicoes ($(_ark_rrm_json_get_str "$p_pu" "reason"))."
			fi
		fi
	fi
	if [ "$(_ark_rrm_uci get equipe_dashboard.afc.enabled 2>/dev/null || echo '0')" = "1" ]; then
		p_afc="$(ark_afc_probe)"; st_afc="$(_ark_rrm_json_get_str "$p_afc" "state")"
		if [ "$st_afc" != "active_sp" ]; then
			[ "$auto_fix" = "1" ] && ark_afc_watchdog >/dev/null 2>&1 || true
			command -v add_check >/dev/null 2>&1 && add_check "AFC 6 GHz" "WARN" "AFC nao ativo em SP (estado: ${st_afc}). Radio protegido em LPI."
		fi
	fi
	return 0
}

handle_rrm_adv() {
	local cmd="${1:-}" ft_j pu_j b11k_j afc_j
	shift 2>/dev/null || true
	case "$cmd" in
		rrm-adv-status)
			ft_j="$(ark_ftsae_probe)"; pu_j="$(ark_punct_probe)"; b11k_j="$(ark_11k_probe)"; afc_j="$(ark_afc_probe)"
			printf '{"ok":true,"ft_sae":%s,"puncturing":%s,"beacon_11k":%s,"afc":%s}\n' "$ft_j" "$pu_j" "$b11k_j" "$afc_j"
			;;
		rrm-ftsae-toggle)
			case "${1:-0}" in
				1|true|on|enable) ark_ftsae_apply ;;
				0|false|off|disable) ark_ftsae_sync_cluster disable >/dev/null 2>&1 || true; ark_ftsae_disable "user_disabled" ;;
				*) echo "Uso: rrm-ftsae-toggle <0|1>" >&2; return 2 ;;
			esac ;;
		rrm-ftsae-sync) ark_ftsae_sync_cluster "${1:-sync}" ;;
		rrm-punct-set) ark_punct_apply "${1:-75}" ;;
		rrm-11k-toggle) ark_11k_toggle "${1:-0}" ;;
		rrm-afc-status) printf '{"ok":true,"afc":%s}\n' "$(ark_afc_probe)" ;;
		rrm-afc-set) ark_afc_apply "$@" ;;
		rrm-afc-watchdog) ark_afc_watchdog ;;
		*) echo "Comando RRM Fase 4 desconhecido: $cmd" >&2; return 1 ;;
	esac
}
