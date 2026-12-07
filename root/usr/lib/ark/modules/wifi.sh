#!/bin/sh
# /usr/lib/ark/modules/wifi.sh - ARK Router Wi-Fi & Radio Management Module
# Strict POSIX BusyBox ash compliant module for Wi-Fi radios, channels, SSIDs, DFS and WED.

[ -z "${_ARK_WIFI_SH_LOADED:-}" ] || return 0
_ARK_WIFI_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/roaming.sh" ] && . "${ARK_LIB_DIR}/roaming.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/network.sh" ] && . "${ARK_LIB_DIR}/modules/network.sh"
[ -f "${ARK_LIB_DIR}/modules/sqm.sh" ] && . "${ARK_LIB_DIR}/modules/sqm.sh"

_ark_wifi_resync_aql() {
	local sqm_mode="restore"
	uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_mode="sqm"
	if ! command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
	fi
	command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && ark_hw_apply_wifi_aql "$sqm_mode" >/dev/null 2>&1 || true
}

ark_wifi_publish_usteer_epoch() {
	local epoch_ts
	command -v ubus >/dev/null 2>&1 || return 0
	pidof usteerd >/dev/null 2>&1 || return 0
	epoch_ts="$(date +%s 2>/dev/null || echo '1')"
	ubus -t 2 call usteer set_node_data "{\"node\":\"*\",\"data\":{\"ark_wifi_epoch\":\"${epoch_ts}\"}}" >/dev/null 2>&1 || true
}

_wifi_radio_band_safe() {
	local dev="${1:-}"
	if command -v _ark_roaming_radio_band >/dev/null 2>&1; then
		_ark_roaming_radio_band "$dev"
		return 0
	fi
	case "$dev" in
		radio2|wifi2|*6g) printf '6g\n' ;;
		radio1|wifi1|*5g) printf '5g\n' ;;
		*) printf '2g\n' ;;
	esac
}

_wifi_target_max_inactivity() {
	local band="${1:-2g}" lm="${2:-}"
	if command -v ark_roaming_target_max_inactivity >/dev/null 2>&1; then
		if [ -n "$lm" ]; then
			ark_roaming_target_max_inactivity "$band" "$lm"
		else
			ark_roaming_target_max_inactivity "$band"
		fi
		return 0
	fi
	if [ "$lm" = "0" ]; then
		case "$band" in 5g|6g|5G|6G) printf '60\n' ;; *) printf '120\n' ;; esac
	else
		printf '600\n'
	fi
}

_wifi_roam_rebind_bin() {
	local p
	if [ -n "${ARK_ROOT:-}" ]; then
		if [ -x "${ARK_ROOT}/usr/sbin/ark-roam-rebind" ]; then
			printf '%s\n' "${ARK_ROOT}/usr/sbin/ark-roam-rebind"
			return 0
		fi
		p="$(command -v ark-roam-rebind 2>/dev/null || true)"
		if [ -n "$p" ] && [ -x "$p" ]; then
			printf '%s\n' "$p"
			return 0
		fi
		return 1
	fi
	if [ -x /usr/sbin/ark-roam-rebind ]; then
		printf '/usr/sbin/ark-roam-rebind\n'
		return 0
	fi
	return 1
}

wifi_radio_by_band() {
	local wanted section value r b hw ht
	wanted="$1"
	uci -q show wireless 2>/dev/null | awk -F= -v wanted="$wanted" '
		/^[^.]+\.[^.]+=wifi-device/ { section=$1; sub(/^wireless\./, "", section); radios[++count]=section }
		/\.band=/ {
			section=$1; sub(/^wireless\./, "", section); sub(/\.band$/, "", section)
			value=$2; gsub(/^\047|\047$/, "", value)
			band[section]=tolower(value)
		}
		/\.hwmode=/ {
			section=$1; sub(/^wireless\./, "", section); sub(/\.hwmode$/, "", section)
			value=$2; gsub(/^\047|\047$/, "", value)
			hwmode[section]=tolower(value)
		}
		/\.htmode=/ {
			section=$1; sub(/^wireless\./, "", section); sub(/\.htmode$/, "", section)
			value=$2; gsub(/^\047|\047$/, "", value)
			htmode[section]=tolower(value)
		}
		END {
			for (i=1; i<=count; i++) {
				r=radios[i];
				b=band[r]; hw=hwmode[r]; ht=htmode[r];
				if (b ~ /^60/ || hw ~ /11ad/) {
					is_60g[r]=1;
				} else if (b ~ /^6/ || b=="3" || hw ~ /6g/ || ht ~ /320/ || r ~ /6g$/) {
					is_6g[r]=1;
				} else if (b ~ /^2/ || b=="1" || hw=="11g" || hw=="11b" || hw ~ /beg/ || hw ~ /axg/ || r ~ /2g$/) {
					is_2g[r]=1;
				} else if (b ~ /^5/ || b=="2" || hw=="11a" || hw ~ /bea/ || hw ~ /axa/ || hw ~ /11ac/ || ht ~ /80/ || ht ~ /160/ || r ~ /5g$/) {
					is_5g[r]=1;
				}
			}
			for (i=1; i<=count; i++) {
				r=radios[i];
				if (!is_60g[r] && !is_6g[r] && !is_2g[r] && !is_5g[r]) {
					if (r=="radio0" || r=="wifi0") is_2g[r]=1;
					else if (r=="radio1" || r=="wifi1") is_5g[r]=1;
					else if (r=="radio2" || r=="wifi2") is_6g[r]=1;
				}
			}
			if (wanted=="2g") {
				for (i=1; i<=count; i++) { if (is_2g[radios[i]]) { print radios[i]; exit; } }
				if (count >= 1) { print radios[1]; exit; }
			} else if (wanted=="5g") {
				for (i=1; i<=count; i++) { if (is_5g[radios[i]]) { print radios[i]; exit; } }
				if (count >= 2) { print radios[2]; exit; }
			} else if (wanted=="6g") {
				for (i=1; i<=count; i++) { if (is_6g[radios[i]]) { print radios[i]; exit; } }
				if (count >= 3) { print radios[3]; exit; }
			} else if (wanted=="60g") {
				for (i=1; i<=count; i++) { if (is_60g[radios[i]]) { print radios[i]; exit; } }
			}
		}'
}

wifi_radio_2g() { wifi_radio_by_band 2g; }

wifi_radio_5g() { wifi_radio_by_band 5g; }

wifi_radio_6g() { wifi_radio_by_band 6g; }

wifi_known_radios() {
	local rads
	rads="$(uci -q show wireless 2>/dev/null | awk -F= '/^[^.]+\.[^.]+=wifi-device/ { sub(/^wireless\./, "", $1); print $1 }')"
	if [ -n "$rads" ]; then
		printf '%s\n' "$rads"
	else
		local r2 r5 r6
		r2="$(wifi_radio_2g)"; r5="$(wifi_radio_5g)"; r6="$(wifi_radio_6g)"
		[ -n "$r2" ] && printf '%s\n' "$r2"
		[ -n "$r5" ] && [ "$r5" != "$r2" ] && printf '%s\n' "$r5"
		[ -n "$r6" ] && [ "$r6" != "$r5" ] && [ "$r6" != "$r2" ] && printf '%s\n' "$r6"
	fi
}

wifi_auto_enable_mesh_optimizations() {
	# 1. Potência Balanceada Anti-Sobreposição (Anti-Sticky Client: 2.4G 15 dBm / 5G 20 dBm)
	local cur_tx_mode="$(uci -q get equipe_dashboard.wifi.txpower_mode || echo '')"
	if [ "$cur_tx_mode" != "low" ] && [ "$cur_tx_mode" != "max" ]; then
		if [ "$(uci -q get equipe_dashboard.wifi.txpower_balanced)" != "1" ]; then
			handle_wifi "wifi-txbalance-toggle" "1" >/dev/null 2>&1 || true
		fi
	fi

	# 2. Aceleração Completa Wi-Fi 6 / 7 (se suportado pelo hardware)
	local iw_cache="/tmp/ark-iw-info.cache"
	[ -s "$iw_cache" ] || iw list 2>/dev/null > "$iw_cache" || true
	if grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null || grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes' "$iw_cache" 2>/dev/null; then
		if [ "$(uci -q get equipe_dashboard.wifi.wifi6_accel)" != "1" ]; then
			handle_wifi "wifi-wifi6-toggle" "1" >/dev/null 2>&1 || true
		fi
	fi

	# 3. Roaming Rápido Inteligente 802.11k/v/r
	handle_wifi "wifi-roaming-toggle" "1" >/dev/null 2>&1 || true

	# 4. Assistente de Roaming e Band Steering (usteer)
	handle_wifi "wifi-usteer-toggle" "1" >/dev/null 2>&1 || true
}

_ark_sat_apply_ap_iface() {
	local sec="$1" dev="$2" band="$3" ssid="$4" key="$5" enc="$6" pmf="$7" iso="$8" md="$9" is_air="${10:-0}"
	local eff_enc="" target_inact=""
	[ -n "$sec" ] && [ -n "$dev" ] && [ -n "$ssid" ] || return 0
	uci -q set "wireless.$sec=wifi-iface"
	uci -q set "wireless.$sec.device=$dev"
	uci -q set "wireless.$sec.network=lan"
	uci -q set "wireless.$sec.mode=ap"
	uci -q set "wireless.$sec.disabled=0"
	uci -q set "wireless.$sec.ssid=$ssid"
	[ -n "$key" ] && uci -q set "wireless.$sec.key=$key"
	if [ -n "$enc" ]; then
		eff_enc="$enc"
		case "$eff_enc" in
			*sae*)
				if ! ark_wifi_supports_sae; then
					eff_enc="psk2"
				fi
				;;
		esac
		uci -q set "wireless.$sec.encryption=$eff_enc"
	else
		eff_enc="$(uci -q get "wireless.$sec.encryption" || echo 'psk2')"
	fi
	if [ -n "$pmf" ]; then
		uci -q set "wireless.$sec.ieee80211w=$pmf"
	fi
	if [ -n "$iso" ]; then
		uci -q set "wireless.$sec.isolate=$iso"
	fi
	uci -q set "wireless.$sec.dtim_period=1"
	uci -q set "wireless.$sec.disassoc_low_ack=0"
	_wifi_save_and_set_rekey "$sec"
	uci -q set "wireless.$sec.skip_inactivity_poll=0"
	target_inact="$(_wifi_target_max_inactivity "$band" 0)"
	uci -q set "wireless.$sec.max_inactivity=$target_inact"
	uci -q set "wireless.$sec.rrm=1"
	uci -q set "wireless.$sec.ieee80211k=1"
	uci -q set "wireless.$sec.rrm_neighbor_report=1"
	uci -q set "wireless.$sec.rrm_beacon_report=0"
	uci -q set "wireless.$sec.rnr=1"
	[ "$eff_enc" != "none" ] && uci -q set "wireless.$sec.auth_cache=1"
	if [ "$is_air" != "1" ]; then
		uci -q set "wireless.$sec.wds=0"
	fi
	if [ "$band" = "5g" ] || [ "$band" = "6g" ]; then
		uci -q set "wireless.$sec.uapsd=0"
		uci -q set "wireless.$sec.multicast_to_unicast=1"
	else
		uci -q set "wireless.$sec.multicast_to_unicast=0"
	fi
	if ark_hostapd_has_wnm; then
		uci -q set "wireless.$sec.ieee80211v=1"
		uci -q set "wireless.$sec.bss_transition=1"
	else
		uci -q delete "wireless.$sec.ieee80211v" 2>/dev/null || true
		uci -q delete "wireless.$sec.bss_transition" 2>/dev/null || true
	fi
	uci -q delete "wireless.$sec.wnm_sleep_mode" 2>/dev/null || true
	case "$eff_enc" in
		psk*)
			if [ "$band" = "5g" ] || [ "$band" = "6g" ]; then
				uci -q set "wireless.$sec.ieee80211r=1"
				uci -q set "wireless.$sec.ft_over_ds=0"
				uci -q set "wireless.$sec.ft_psk_generate_local=1"
				uci -q set "wireless.$sec.reassociation_deadline=20000"
				uci -q set "wireless.$sec.mobility_domain=${md:-a1b2}"
			else
				uci -q delete "wireless.$sec.ieee80211r" 2>/dev/null || true
				uci -q delete "wireless.$sec.ft_over_ds" 2>/dev/null || true
				uci -q delete "wireless.$sec.ft_psk_generate_local" 2>/dev/null || true
				uci -q delete "wireless.$sec.reassociation_deadline" 2>/dev/null || true
				uci -q delete "wireless.$sec.mobility_domain" 2>/dev/null || true
			fi
			;;
		*)
			uci -q delete "wireless.$sec.ieee80211r" 2>/dev/null || true
			uci -q delete "wireless.$sec.ft_over_ds" 2>/dev/null || true
			uci -q delete "wireless.$sec.ft_psk_generate_local" 2>/dev/null || true
			uci -q delete "wireless.$sec.reassociation_deadline" 2>/dev/null || true
			uci -q delete "wireless.$sec.mobility_domain" 2>/dev/null || true
			;;
	esac
}

_ark_sat_parse_lan_ssids() {
	local import_file="$1" jf_out=""
	[ -s "$import_file" ] || return 1
	if command -v jsonfilter >/dev/null 2>&1; then
		local entry b s k e p iso m
		jf_out="$(jsonfilter -i "$import_file" -e '@.lan_ssids[*]' 2>/dev/null | while IFS= read -r entry; do
			[ -n "$entry" ] || continue
			b="$(printf '%s' "$entry" | jsonfilter -e '@.band' 2>/dev/null || true)"
			s="$(printf '%s' "$entry" | jsonfilter -e '@.ssid' 2>/dev/null || true)"
			k="$(printf '%s' "$entry" | jsonfilter -e '@.key' 2>/dev/null || true)"
			e="$(printf '%s' "$entry" | jsonfilter -e '@.enc' 2>/dev/null || true)"
			p="$(printf '%s' "$entry" | jsonfilter -e '@.ieee80211w' 2>/dev/null || true)"
			iso="$(printf '%s' "$entry" | jsonfilter -e '@.isolate' 2>/dev/null || true)"
			m="$(printf '%s' "$entry" | jsonfilter -e '@.mobility_domain' 2>/dev/null || true)"
			[ -n "$b" ] && [ -n "$s" ] && printf '%s\037%s\037%s\037%s\037%s\037%s\037%s\n' "$b" "$s" "$k" "$e" "$p" "$iso" "$m"
		done)"
		if [ -n "$jf_out" ]; then
			printf '%s\n' "$jf_out"
			return 0
		fi
	fi
	awk '
		function jget(obj, key,    pat, s, i, c, esc, val) {
			pat = "\"" key "\":\""
			i = index(obj, pat)
			if (i == 0) return ""
			s = substr(obj, i + length(pat))
			val = ""; esc = 0
			for (i = 1; i <= length(s); i++) {
				c = substr(s, i, 1)
				if (esc) { val = val c; esc = 0; continue }
				if (c == "\\") { esc = 1; continue }
				if (c == "\"") break
				val = val c
			}
			return val
		}
		{
			raw = raw $0
		}
		END {
			p = index(raw, "\"lan_ssids\":[")
			if (p == 0) exit 0
			s = substr(raw, p + 13)
			depth = 0; in_str = 0; esc = 0; start = 0
			for (i = 1; i <= length(s); i++) {
				c = substr(s, i, 1)
				if (esc) { esc = 0; continue }
				if (in_str) {
					if (c == "\\") esc = 1
					else if (c == "\"") in_str = 0
					continue
				}
				if (c == "\"") { in_str = 1; continue }
				if (c == "]") { if (depth == 0) break }
				if (c == "{") { if (depth == 0) start = i; depth++ }
				else if (c == "}") {
					depth--
					if (depth == 0 && start > 0) {
						obj = substr(s, start, i - start + 1)
						b = jget(obj, "band"); ss = jget(obj, "ssid")
						if (b != "" && ss != "") {
							printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\n", b, ss, jget(obj, "key"), jget(obj, "enc"), jget(obj, "ieee80211w"), jget(obj, "isolate"), jget(obj, "mobility_domain")
						}
						start = 0
					}
				}
			}
		}
	' "$import_file" 2>/dev/null
}

wifi_cleanup_mesh_interfaces() {
	local iface sec mesh_ifaces uci_mesh_ifaces all_mesh sys_net_root
	sys_net_root="${ARK_ROOT:-}/sys/class/net"

	# 1. Encontra interfaces IEEE 802.11s reais ('type mesh point') ativas no kernel via iw dev
	mesh_ifaces="$(iw dev 2>/dev/null | awk '/^[[:space:]]*Interface[[:space:]]+/ {i=$2} /type mesh point/ {if (i != "") print i}')"

	# 2. Encontra ifnames explicitamente declarados em secoes UCI wireless com mode='mesh'
	uci_mesh_ifaces=""
	for sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		if [ "$(uci -q get "wireless.$sec.mode" 2>/dev/null || true)" = "mesh" ]; then
			iface="$(uci -q get "wireless.$sec.ifname" 2>/dev/null || true)"
			if [ -n "$iface" ]; then
				uci_mesh_ifaces="${uci_mesh_ifaces}${uci_mesh_ifaces:+
}${iface}"
			fi
		fi
	done

	all_mesh="$(printf '%s\n%s\n' "$mesh_ifaces" "$uci_mesh_ifaces" | awk 'NF' | sort -u)"

	# 3. Purga ativa apenas de interfaces 802.11s/ARK mesh validadas (L4-P1-06: NUNCA netdevs arbitrarios contendo "mesh")
	for iface in $all_mesh; do
		[ -n "$iface" ] || continue
		case "$iface" in
			*[!A-Za-z0-9_.-]*) continue ;;
		esac
		if ! printf '%s\n' "$mesh_ifaces" | grep -Fxq "$iface" && [ ! -d "${sys_net_root}/${iface}/phy80211" ]; then
			case "$iface" in
				mesh*|ark_mesh*) ;;
				*) continue ;;
			esac
		fi
		# Desvincula imediatamente da bridge para cessar vazamento L2
		ip link set dev "$iface" nomaster >/dev/null 2>&1 || true
		# Desliga a interface
		ip link set dev "$iface" down >/dev/null 2>&1 || true
		# Destroi no subsistema mac80211
		iw dev "$iface" del >/dev/null 2>&1 || true
		# Fallback de exclusao netdev apenas para interfaces 802.11s confirmadas
		if printf '%s\n' "$mesh_ifaces" | grep -Fxq "$iface" || [ -d "${sys_net_root}/${iface}/phy80211" ]; then
			ip link delete dev "$iface" >/dev/null 2>&1 || true
		fi
	done

	# 4. Remove dinamicamente qualquer secao UCI com mode='mesh'
	for sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		if [ "$(uci -q get "wireless.$sec.mode" 2>/dev/null || true)" = "mesh" ]; then
			uci -q delete "wireless.$sec"
		fi
	done
	uci commit wireless
}

# L4-P1-03: Deteccao dual apk (OpenWrt 25.12+) + opkg de suporte WPA3/SAE
ark_wifi_supports_sae() {
	local pkgs=""
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		return 0
	fi
	if command -v apk >/dev/null 2>&1; then
		pkgs="$(apk info 2>/dev/null || true)"
		if [ -z "$pkgs" ]; then
			pkgs="$(apk list -I 2>/dev/null | awk '{print $1}' || true)"
		fi
		if printf '%s\n' "$pkgs" | grep -Eq '^(wpad|hostapd)((-basic|-mesh)?-(mbedtls|openssl|wolfssl))($|-[0-9])'; then
			return 0
		fi
		if printf '%s\n' "$pkgs" | grep -Eq '^(wpad|hostapd)-(basic|mini)($|-[0-9])'; then
			return 1
		fi
		return 0
	elif command -v opkg >/dev/null 2>&1; then
		pkgs="$(opkg list-installed 2>/dev/null | awk '{print $1}' || true)"
		if printf '%s\n' "$pkgs" | grep -Eq '^(wpad|hostapd)((-basic|-mesh)?-(mbedtls|openssl|wolfssl))$'; then
			return 0
		fi
		if printf '%s\n' "$pkgs" | grep -Eq '^(wpad|hostapd)-(basic|mini)$'; then
			return 1
		fi
		return 0
	fi
	return 0
}

# L4-P1-04: Snapshot reversivel para wifi-iot-optimize (Preservacao de Estado)
_ark_wifi_iot_save_opt() {
	local snap_key="$1" target_uci="$2" cur_val
	if [ -z "$(uci -q get "equipe_dashboard.wifi.${snap_key}" 2>/dev/null || true)" ]; then
		cur_val="$(uci -q get "$target_uci" 2>/dev/null || true)"
		uci -q set "equipe_dashboard.wifi.${snap_key}=${cur_val:-__unset__}"
	fi
}

_ark_wifi_iot_restore_opt() {
	local snap_key="$1" target_uci="$2" saved_val
	saved_val="$(uci -q get "equipe_dashboard.wifi.${snap_key}" 2>/dev/null || true)"
	[ -n "$saved_val" ] || return 1
	if [ "$saved_val" = "__unset__" ]; then
		uci -q delete "$target_uci" 2>/dev/null || true
	else
		uci -q set "${target_uci}=${saved_val}"
	fi
	uci -q delete "equipe_dashboard.wifi.${snap_key}" 2>/dev/null || true
	return 0
}
 
wifi_get_ap_sections() {
	local net mode s ifaces
	local kind="${1:-main}"
	local sections=""
	local r2="$(wifi_radio_2g)"
	local r5="$(wifi_radio_5g)"
	local r6="$(wifi_radio_6g)"

	ifaces="$(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1)"
	if [ "$kind" = "main" ]; then
		for s in $ifaces; do
			case "$s" in *guest*) continue ;; esac
			net="$(uci -q get "wireless.$s.network")"
			mode="$(uci -q get "wireless.$s.mode" || echo ap)"
			if [ "$mode" = "ap" ] && { [ "$net" = "lan" ] || [ -z "$net" ]; }; then
				sections="${sections:+$sections }$s"
			fi
		done
		if [ -z "$sections" ]; then
			if uci -q get wireless.wifi0_ap >/dev/null || uci -q get wireless.wifi0 >/dev/null; then
				[ -n "$r2" ] || [ -z "$r5" ] && sections="wifi0_ap"
				[ -n "$r5" ] && [ "$r5" != "$r2" ] && sections="${sections:+$sections }wifi1_ap"
				[ -n "$r6" ] && sections="${sections:+$sections }wifi2_ap"
			else
				[ -n "$r2" ] || [ -z "$r5" ] && sections="default_radio0"
				[ -n "$r5" ] && [ "$r5" != "$r2" ] && sections="${sections:+$sections }default_radio1"
				[ -n "$r6" ] && sections="${sections:+$sections }default_radio2"
			fi
		fi
	elif [ "$kind" = "guest" ]; then
		for s in $ifaces; do
			net="$(uci -q get "wireless.$s.network")"
			[ "$net" = "guest" ] && sections="${sections:+$sections }$s"
		done
		if [ -z "$sections" ]; then
			if uci -q get wireless.wifi0_guest >/dev/null || uci -q get wireless.wifi0 >/dev/null; then
				[ -n "$r2" ] || [ -z "$r5" ] && sections="wifi0_guest"
				[ -n "$r5" ] && [ "$r5" != "$r2" ] && sections="${sections:+$sections }wifi1_guest"
				[ -n "$r6" ] && sections="${sections:+$sections }wifi2_guest"
			else
				[ -n "$r2" ] || [ -z "$r5" ] && sections="guest_radio0"
				[ -n "$r5" ] && [ "$r5" != "$r2" ] && sections="${sections:+$sections }guest_radio1"
				[ -n "$r6" ] && sections="${sections:+$sections }guest_radio2"
			fi
		fi
	fi
	printf '%s\n' "$sections"
}

wifi_enhancer_status() {
	local mem_total_kb=0
	[ -f /proc/meminfo ] && mem_total_kb="$(awk '/MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
	local ram_mb=$((mem_total_kb / 1024))

	local flash_free_kb=0
	flash_free_kb="$(df -k /overlay 2>/dev/null | awk 'NR>1 {print $4}')"
	[ -n "$flash_free_kb" ] || flash_free_kb="$(df -k / 2>/dev/null | awk 'NR>1 {print $4}')"
	[ -n "$flash_free_kb" ] || flash_free_kb=0
	local flash_mb=$((flash_free_kb / 1024))

	local capable=0
	if [ "$ram_mb" -ge 256 ] && [ "$flash_free_kb" -ge 4096 ]; then
		capable=1
	fi

	local is_qca=0
	ark_has_qca_wifi && is_qca=1

	local current_pkg=""
	if [ "$is_qca" = "1" ]; then
		current_pkg="qca-hostapd-11be (Qualcomm QSDK)"
	elif ark_has_apk; then
		current_pkg="$(apk list -I 2>/dev/null | grep -E '^wpad' | head -n 1 | awk '{print $1}')"
		[ -n "$current_pkg" ] || current_pkg="$(apk list -I 2>/dev/null | grep -E '^hostapd' | head -n 1 | awk '{print $1}')"
	elif ark_has_opkg; then
		current_pkg="$(opkg list-installed 2>/dev/null | grep -E '^wpad' | head -n 1 | awk '{print $1}')"
		[ -n "$current_pkg" ] || current_pkg="$(opkg list-installed 2>/dev/null | grep -E '^hostapd' | head -n 1 | awk '{print $1}')"
	fi
	[ -n "$current_pkg" ] || current_pkg="wpad"

	local has_wnm=0
	ark_hostapd_has_wnm && has_wnm=1

	local status_file="/tmp/ark_wifi_enhancer.status"
	local state="idle"
	local stage="IDLE"
	local stage_num=0
	local total_stages=7
	local progress=0
	local message=""
	local error=""

	if [ -f "$status_file" ]; then
		state="$(grep -o '"state": *"[^"]*"' "$status_file" | cut -d'"' -f4)"
		stage="$(grep -o '"stage": *"[^"]*"' "$status_file" | cut -d'"' -f4)"
		stage_num="$(grep -o '"stage_num": *[0-9]*' "$status_file" | tr -dc '0-9')"
		progress="$(grep -o '"progress": *[0-9]*' "$status_file" | tr -dc '0-9')"
		message="$(grep -o '"message": *"[^"]*"' "$status_file" | cut -d'"' -f4)"
		error="$(grep -o '"error": *"[^"]*"' "$status_file" | cut -d'"' -f4)"
	fi
	[ -n "$state" ] || state="idle"
	[ -n "$stage" ] || stage="IDLE"
	[ -n "$stage_num" ] || stage_num=0
	[ -n "$progress" ] || progress=0

	if [ "$is_qca" = "1" ] && [ "$state" = "idle" ]; then
		message="Motor nativo Qualcomm QSDK (qca-hostapd-11be) com 802.11k/v, RNR Co-located (1 7) e FILS (20 ms) em silicio."
	elif [ "$has_wnm" = "1" ] && [ "$state" = "idle" ]; then
		message="Motor Pro wpad-mbedtls com 802.11v WNM e BSS Transition totalmente ativo."
	elif [ "$has_wnm" = "0" ] && [ "$state" = "idle" ]; then
		if [ "$capable" = "1" ]; then
			message="Motor compacto wpad-basic ativo. Hardware potente elegivel para upgrade com 1 clique."
		else
			message="Motor compacto wpad-basic ativo. Preservado para protecao de memoria e estabilidade."
		fi
	fi

	cat <<EOF
{
  "capable": $([ "$capable" = "1" ] && echo "true" || echo "false"),
  "ram_total_mb": $ram_mb,
  "flash_free_mb": $flash_mb,
  "current_pkg": "$current_pkg",
  "has_wnm": $([ "$has_wnm" = "1" ] && echo "true" || echo "false"),
  "is_qca": $([ "$is_qca" = "1" ] && echo "true" || echo "false"),
  "state": "$state",
  "stage": "$stage",
  "stage_num": $stage_num,
  "total_stages": $total_stages,
  "progress": $progress,
  "message": "$message",
  "error": "$error"
}
EOF
}

wifi_enhancer_update_status() {
	local state="$1" stage="$2" num="$3" pct="$4" msg="$5" err="$6"
	local status_file="${ARK_ROOT:-}/tmp/ark_wifi_enhancer.status"
	mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
	cat <<EOF > "$status_file"
{
  "state": "$state",
  "stage": "$stage",
  "stage_num": $num,
  "total_stages": 7,
  "progress": $pct,
  "message": "$msg",
  "error": "$err",
  "timestamp": $(date +%s)
}
EOF
}

wifi_qca_apply_roaming_tuning() {
	local iface vap6
	for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
		[ "$(uci -q get "wireless.$iface.mode" || echo ap)" = "ap" ] || continue
		uci -q set "wireless.$iface.rrm=1"
		uci -q set "wireless.$iface.ieee80211k=1"
		uci -q set "wireless.$iface.rrm_neighbor_report=1"
		uci -q set "wireless.$iface.rrm_beacon_report=1"
		uci -q set "wireless.$iface.bss_transition=1"
		uci -q delete "wireless.$iface.wnm_sleep_mode" 2>/dev/null || true
		uci -q set "wireless.$iface.rnr=1"
		uci -q set "wireless.$iface.disassoc_low_ack=0"
		uci -q set "wireless.$iface.wpa_group_rekey=0"
		uci -q set "wireless.$iface.skip_inactivity_poll=0"
		uci -q set "wireless.$iface.max_inactivity=600"
		uci -q delete "wireless.$iface.ieee80211r" 2>/dev/null || true
		uci -q delete "wireless.$iface.ft_over_ds" 2>/dev/null || true
		uci -q delete "wireless.$iface.ft_psk_generate_local" 2>/dev/null || true
		uci -q delete "wireless.$iface.mobility_domain" 2>/dev/null || true
	done
	uci commit wireless 2>/dev/null || true

	if command -v cfg80211tool >/dev/null 2>&1 && { ! command -v ark_qca_coldboot_busy >/dev/null 2>&1 || ! ark_qca_coldboot_busy; }; then
		local r6="$(wifi_radio_6g)"
		[ -n "$r6" ] || r6="wifi2"
		if [ -d "/sys/class/net/$r6" ]; then
			cfg80211tool "$r6" rnr_6ghz_colocated 1 7 >/dev/null 2>&1 || true
			cfg80211tool "$r6" acs_6g_only_psc 1 >/dev/null 2>&1 || true
		fi
		# Aplica enable_fils 1 20 na interface AP 6 GHz ativa (ex: ath2 / wifi2)
		for vap6 in ath2 wifi2_ap; do
			if [ -d "/sys/class/net/$vap6" ]; then
				cfg80211tool "$vap6" enable_fils 1 20 >/dev/null 2>&1 || true
			fi
		done
	fi
}

wifi_enhancer_cleanup_lock() {
	local lock_dir="${ARK_ROOT:-}/tmp/ark_wifi_enhancer.lockdir"
	local my_pid owner_pid
	if command -v ark_current_pid >/dev/null 2>&1; then
		my_pid="$(ark_current_pid)"
	else
		my_pid="$$"
	fi
	owner_pid="$(cat "$lock_dir/pid" 2>/dev/null || true)"
	if [ "$owner_pid" = "$my_pid" ]; then
		rm -f "$lock_dir/pid" "$lock_dir/ts" "$lock_dir/cmd" 2>/dev/null || true
		rmdir "$lock_dir" 2>/dev/null || true
	fi
	rm -f "${ARK_ROOT:-}/tmp/ark_wifi_enhancer.lock" 2>/dev/null || true
	if [ "${_ark_has_mut_lock:-0}" = "1" ] && command -v ark_restore_mutation_trap >/dev/null 2>&1; then
		ark_restore_mutation_trap
	else
		trap - EXIT INT TERM HUP
	fi
}

wifi_enhancer_run_upgrade() {
	local root_prefix="${ARK_ROOT:-}"
	local lock_dir="${root_prefix}/tmp/ark_wifi_enhancer.lockdir"
	local apk_log="${root_prefix}/tmp/ark_enhancer_apk.log"
	local opkg_log="${root_prefix}/tmp/ark_enhancer_opkg.log"
	local world_file="${root_prefix}/etc/apk/world"
	local world_bak="" opkg_dl_dir="" old_wpad="" dl_ipk="" old_ipk="" my_pid=""

	# L4-P0-05: lock atomico via ark_try_lock_dir com PID real (nunca herdando _ark_has_mut_lock de pai morto)
	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
	if command -v ark_try_lock_dir >/dev/null 2>&1; then
		ark_try_lock_dir "$lock_dir" || return 1
	else
		mkdir "$lock_dir" 2>/dev/null || return 1
		if command -v ark_current_pid >/dev/null 2>&1; then
			my_pid="$(ark_current_pid)"
		else
			my_pid="$$"
		fi
		if ! printf '%s\n' "$my_pid" > "$lock_dir/pid" 2>/dev/null; then
			rmdir "$lock_dir" 2>/dev/null || true
			return 1
		fi
	fi
	trap 'wifi_enhancer_cleanup_lock' EXIT
	trap 'wifi_enhancer_cleanup_lock; exit 130' INT TERM HUP

	# Blindagem Crítica Qualcomm QSDK (qcawificfg80211 / Acer Predator Connect T7):
	# NUNCA substituir qca-hostapd-11be por wpad-mbedtls (quebraria os 3 rádios Wi-Fi 7, 320 MHz e MLO).
	# Em QSDK, apenas sincroniza rrm=1, bss_transition=1, rnr_6ghz_colocated 1 7 e enable_fils 1 20.
	if ark_has_qca_wifi; then
		wifi_enhancer_update_status "running" "CONFIGURING" 6 90 "Detectado driver Qualcomm QSDK (qcawificfg80211): preservando qca-hostapd-11be e calibrando 802.11k/v, RNR 6GHz (1 7) e FILS (20 ms)..." ""
		wifi_qca_apply_roaming_tuning
		wifi_enhancer_update_status "completed" "COMPLETED" 7 100 "Calibracao Qualcomm QSDK concluida! qca-hostapd-11be preservado com 802.11k/v, RNR Co-located (1 7) e FILS (20 ms) ativos." ""
		wifi_enhancer_cleanup_lock
		return 0
	fi

	# Etapa 1 / 7: PREFLIGHT
	wifi_enhancer_update_status "running" "PREFLIGHT" 1 15 "Validando elegibilidade de hardware (RAM e armazenamento Flash)..." ""
	[ -z "$root_prefix" ] && sleep 1

	local meminfo_file="/proc/meminfo"
	[ -n "$root_prefix" ] && [ -f "${root_prefix}/proc/meminfo" ] && meminfo_file="${root_prefix}/proc/meminfo"
	local mem_total_kb=0
	[ -f "$meminfo_file" ] && mem_total_kb="$(awk '/MemTotal:/ {print $2}' "$meminfo_file" 2>/dev/null || echo 0)"
	local ram_mb=$((mem_total_kb / 1024))
	local flash_free_kb=0
	flash_free_kb="$(df -k /overlay 2>/dev/null | awk 'NR>1 {print $4}')"
	[ -n "$flash_free_kb" ] || flash_free_kb="$(df -k / 2>/dev/null | awk 'NR>1 {print $4}')"
	[ -n "$flash_free_kb" ] || flash_free_kb=0

	if [ "$ram_mb" -lt 256 ]; then
		wifi_enhancer_update_status "failed" "PREFLIGHT" 1 15 "Falha na Etapa 1: Memória RAM insuficiente (< 256 MB)." "ram_low"
		wifi_enhancer_cleanup_lock
		return 1
	fi
	if [ "$flash_free_kb" -lt 4096 ]; then
		wifi_enhancer_update_status "failed" "PREFLIGHT" 1 15 "Falha na Etapa 1: Armazenamento Flash insuficiente (< 4 MB livres em /overlay)." "flash_low"
		wifi_enhancer_cleanup_lock
		return 1
	fi

	# Etapa 2 / 7: CONNECTIVITY
	wifi_enhancer_update_status "running" "CONNECTIVITY" 2 30 "Testando conexao com os repositorios oficiais do OpenWrt..." ""
	[ -z "$root_prefix" ] && sleep 1

	local ping_ok=0
	if ping -c 1 -W 3 1.1.1.1 >/dev/null 2>&1 || ping -c 1 -W 3 8.8.8.8 >/dev/null 2>&1; then
		ping_ok=1
	elif nslookup downloads.openwrt.org >/dev/null 2>&1; then
		ping_ok=1
	fi

	if [ "$ping_ok" = "0" ]; then
		wifi_enhancer_update_status "failed" "CONNECTIVITY" 2 30 "Falha na Etapa 2: Sem conexao de internet para baixar o pacote. Verifique a WAN." "no_internet"
		wifi_enhancer_cleanup_lock
		return 1
	fi

	# Etapa 3 / 7: PREPARING
	wifi_enhancer_update_status "running" "PREPARING" 3 45 "Atualizando listas de pacotes e preparando remocao de restricoes virtuais..." ""
	[ -z "$root_prefix" ] && sleep 1

	if ark_has_apk; then
		old_wpad="$(apk info 2>/dev/null | grep -E '^(wpad|hostapd)-(basic|mini)' | head -n 1)"
		[ -n "$old_wpad" ] || old_wpad="wpad-basic-mbedtls"
		# L4-P0-05: rodar apk update ANTES de editar /etc/apk/world (jamais corromper world em falha de rede)
		if ! apk update >"$apk_log" 2>&1; then
			wifi_enhancer_update_status "failed" "PREPARING" 3 45 "Falha na Etapa 3: Nao foi possivel atualizar o catalogo de pacotes (apk update)." "repo_update_error"
			wifi_enhancer_cleanup_lock
			return 1
		fi
	elif ark_has_opkg; then
		old_wpad="$(opkg list-installed 2>/dev/null | awk '/^(wpad|hostapd)-(basic|mini)/ {print $1; exit}')"
		[ -n "$old_wpad" ] || old_wpad="wpad-basic-mbedtls"
		if ! opkg update >"$opkg_log" 2>&1; then
			wifi_enhancer_update_status "failed" "PREPARING" 3 45 "Falha na Etapa 3: Nao foi possivel atualizar o catalogo de pacotes (opkg update)." "repo_update_error"
			wifi_enhancer_cleanup_lock
			return 1
		fi
	fi

	# Etapa 4 / 7: INSTALLING
	wifi_enhancer_update_status "running" "INSTALLING" 4 65 "Baixando e instalando pacote completo wpad-mbedtls com 802.11v nativo..." ""

	local install_ok=0 target_wpad="wpad-mbedtls"
	if ark_has_apk; then
		if ! apk add --simulate wpad-mbedtls >>"$apk_log" 2>&1 && apk add --simulate wpad-openssl >>"$apk_log" 2>&1; then
			target_wpad="wpad-openssl"
		fi
		if apk add --simulate "$target_wpad" >>"$apk_log" 2>&1; then
			if apk add "$target_wpad" >>"$apk_log" 2>&1; then
				install_ok=1
			fi
		else
			# Backup de /etc/apk/world antes de remover entrada conflitante wpad-basic/mini
			if [ -f "$world_file" ]; then
				world_bak="${root_prefix}/tmp/ark_apk_world.bak.$$"
				cp -p "$world_file" "$world_bak" 2>/dev/null || world_bak=""
				awk '!/^(wpad|hostapd)-(basic|mini)/ { print }' "$world_file" > "${world_file}.arktmp.$$" 2>/dev/null && \
					mv -f "${world_file}.arktmp.$$" "$world_file" 2>/dev/null || rm -f "${world_file}.arktmp.$$" 2>/dev/null || true
			fi
			if apk del "$old_wpad" >>"$apk_log" 2>&1 && { apk add "$target_wpad" >>"$apk_log" 2>&1 || apk add wpad-openssl >>"$apk_log" 2>&1; }; then
				install_ok=1
			elif apk add "$target_wpad" >>"$apk_log" 2>&1 || apk add wpad-openssl >>"$apk_log" 2>&1; then
				install_ok=1
			fi
		fi
	elif ark_has_opkg; then
		opkg_dl_dir="${root_prefix}/tmp/ark_wpad_dl.$$"
		mkdir -p "$opkg_dl_dir" 2>/dev/null || true
		if (cd "$opkg_dl_dir" && opkg download wpad-mbedtls >>"$opkg_log" 2>&1); then
			dl_ipk="$(ls "$opkg_dl_dir"/wpad-mbedtls*.ipk 2>/dev/null | head -n 1)"
		fi
		if [ -n "$dl_ipk" ] && [ -f "$dl_ipk" ]; then
			[ -n "$old_wpad" ] && (cd "$opkg_dl_dir" && opkg download "$old_wpad" >>"$opkg_log" 2>&1) || true
			[ -n "$old_wpad" ] && opkg remove "$old_wpad" >>"$opkg_log" 2>&1 || true
			if opkg install "$dl_ipk" >>"$opkg_log" 2>&1; then
				install_ok=1
			fi
		else
			if opkg install wpad-mbedtls >>"$opkg_log" 2>&1; then
				install_ok=1
			elif [ -n "$old_wpad" ]; then
				if opkg remove "$old_wpad" >>"$opkg_log" 2>&1 && opkg install wpad-mbedtls >>"$opkg_log" 2>&1; then
					install_ok=1
				fi
			fi
		fi
	fi

	if [ "$install_ok" = "0" ]; then
		if ark_has_apk; then
			[ -n "$world_bak" ] && [ -f "$world_bak" ] && mv -f "$world_bak" "$world_file" 2>/dev/null || true
			apk add "$old_wpad" >/dev/null 2>&1 || true
		elif ark_has_opkg; then
			old_ipk="$(ls "$opkg_dl_dir"/"${old_wpad}"*.ipk 2>/dev/null | head -n 1)"
			if [ -n "$old_ipk" ] && [ -f "$old_ipk" ]; then
				opkg install "$old_ipk" >>"$opkg_log" 2>&1 || opkg install "$old_wpad" >>"$opkg_log" 2>&1 || true
			else
				opkg install "$old_wpad" >>"$opkg_log" 2>&1 || true
			fi
		fi
		[ -n "$opkg_dl_dir" ] && rm -rf "$opkg_dl_dir" 2>/dev/null || true
		[ -n "$world_bak" ] && rm -f "$world_bak" 2>/dev/null || true
		wifi_enhancer_update_status "failed" "INSTALLING" 4 65 "Falha na Etapa 4: Erro ao instalar wpad-mbedtls. Rollback de protecao executado." "install_error"
		wifi_enhancer_cleanup_lock
		return 1
	fi

	# Etapa 5 / 7: VERIFYING
	wifi_enhancer_update_status "running" "VERIFYING" 5 80 "Validando integridade do binario hostapd e suporte a WNM..." ""
	[ -z "$root_prefix" ] && sleep 1

	local hostapd_bin="/usr/sbin/hostapd"
	[ -n "$root_prefix" ] && hostapd_bin="${root_prefix}/usr/sbin/hostapd"
	local wnm_ok=1
	if command -v ark_hostapd_has_wnm >/dev/null 2>&1; then
		ark_hostapd_has_wnm || wnm_ok=0
	fi
	if [ ! -x "$hostapd_bin" ] || [ "$wnm_ok" = "0" ]; then
		if ark_has_apk; then
			[ -n "$world_bak" ] && [ -f "$world_bak" ] && mv -f "$world_bak" "$world_file" 2>/dev/null || true
			apk add "$old_wpad" >/dev/null 2>&1 || true
		elif ark_has_opkg; then
			old_ipk="$(ls "$opkg_dl_dir"/"${old_wpad}"*.ipk 2>/dev/null | head -n 1)"
			if [ -n "$old_ipk" ] && [ -f "$old_ipk" ]; then
				opkg install "$old_ipk" >>"$opkg_log" 2>&1 || opkg install "$old_wpad" >>"$opkg_log" 2>&1 || true
			else
				opkg install "$old_wpad" >>"$opkg_log" 2>&1 || true
			fi
		fi
		[ -n "$opkg_dl_dir" ] && rm -rf "$opkg_dl_dir" 2>/dev/null || true
		[ -n "$world_bak" ] && rm -f "$world_bak" 2>/dev/null || true
		wifi_enhancer_update_status "failed" "VERIFYING" 5 80 "Falha na Etapa 5: Binario hostapd ausente ou sem suporte a WNM (802.11v) apos instalacao. Rollback executado." "wnm_verify_failed"
		wifi_enhancer_cleanup_lock
		return 1
	fi
	[ -n "$opkg_dl_dir" ] && rm -rf "$opkg_dl_dir" 2>/dev/null || true
	[ -n "$world_bak" ] && rm -f "$world_bak" 2>/dev/null || true

	# Etapa 6 / 7: CONFIGURING
	wifi_enhancer_update_status "running" "CONFIGURING" 6 90 "Sincronizando 802.11v BSS Transition, anti-queda (disassoc_low_ack=0) e reiniciando daemons..." ""

	if [ -z "$root_prefix" ]; then
		/etc/init.d/wpad restart >/dev/null 2>&1 || true
		handle_wifi "wifi-roaming-toggle" "1" >/dev/null 2>&1 || true
	fi

	# Etapa 7 / 7: COMPLETED
	wifi_enhancer_update_status "completed" "COMPLETED" 7 100 "Upgrade concluido com sucesso! Motor Pro wpad-mbedtls 100% ativo e operacional." ""

	[ -z "$root_prefix" ] && (sleep 2; wifi reload) </dev/null >/dev/null 2>&1 &
	wifi_enhancer_cleanup_lock
	return 0
}

_wifi_save_and_set_rekey() {
	local iface="$1" net cur_rk
	[ -n "$iface" ] || return 0
	# L4-P0-48: nunca desabilitar rotacao GTK na rede Guest nem forcar wpa_group_rekey=0
	case "$iface" in
		*guest*) return 0 ;;
	esac
	net="$(uci -q get "wireless.$iface.network" 2>/dev/null || echo lan)"
	[ -z "$net" ] || [ "$net" = "lan" ] || return 0
	uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
	if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_wpa_group_rekey_${iface}" 2>/dev/null || true)" ]; then
		cur_rk="$(uci -q get "wireless.$iface.wpa_group_rekey" 2>/dev/null || true)"
		uci -q set "equipe_dashboard.wifi.saved_wpa_group_rekey_${iface}=${cur_rk:-__unset__}"
	fi
	uci -q set "wireless.$iface.wpa_group_rekey=86400"
}

_wifi_restore_rekey() {
	local iface="$1" saved_rk
	[ -n "$iface" ] || return 0
	saved_rk="$(uci -q get "equipe_dashboard.wifi.saved_wpa_group_rekey_${iface}" 2>/dev/null || true)"
	[ -n "$saved_rk" ] || return 0
	if [ "$saved_rk" = "__unset__" ]; then
		uci -q delete "wireless.$iface.wpa_group_rekey" 2>/dev/null || true
	else
		uci -q set "wireless.$iface.wpa_group_rekey=$saved_rk"
	fi
	uci -q delete "equipe_dashboard.wifi.saved_wpa_group_rekey_${iface}" 2>/dev/null || true
}

_wifi_usteer_apply_wireless_kv() {
	local iface enc dev band target_inact
	for iface in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
		[ "$(uci -q get "wireless.$iface.mode" 2>/dev/null || echo ap)" = "ap" ] || continue
		dev="$(uci -q get "wireless.$iface.device" 2>/dev/null || echo '')"
		band="$(_wifi_radio_band_safe "$dev")"
		target_inact="$(_wifi_target_max_inactivity "$band")"
		uci -q set "wireless.$iface.disassoc_low_ack=0"
		_wifi_save_and_set_rekey "$iface"
		uci -q set "wireless.$iface.skip_inactivity_poll=0"
		uci -q set "wireless.$iface.max_inactivity=$target_inact"
		uci -q delete "wireless.$iface.wnm_sleep_mode" 2>/dev/null || true
		if [ "$(uci -q get "wireless.$iface.network" 2>/dev/null || echo lan)" = "lan" ]; then
			uci -q set "wireless.$iface.ieee80211k=1"
			uci -q set "wireless.$iface.rrm_neighbor_report=1"
			uci -q set "wireless.$iface.rrm_beacon_report=0"
			uci -q set "wireless.$iface.rnr=1"
			enc="$(uci -q get "wireless.$iface.encryption" 2>/dev/null || echo '')"
			[ "$enc" != "none" ] && uci -q set "wireless.$iface.auth_cache=1"
			if ark_hostapd_has_wnm; then
				uci -q set "wireless.$iface.ieee80211v=1"
				uci -q set "wireless.$iface.bss_transition=1"
			else
				uci -q delete "wireless.$iface.ieee80211v" 2>/dev/null || true
				uci -q delete "wireless.$iface.bss_transition" 2>/dev/null || true
			fi
		else
			uci -q delete "wireless.$iface.ieee80211k" 2>/dev/null || true
			uci -q delete "wireless.$iface.rrm_neighbor_report" 2>/dev/null || true
			uci -q delete "wireless.$iface.rrm_beacon_report" 2>/dev/null || true
			uci -q delete "wireless.$iface.ieee80211v" 2>/dev/null || true
			uci -q delete "wireless.$iface.bss_transition" 2>/dev/null || true
		fi
	done
	uci commit equipe_dashboard 2>/dev/null || true
	uci commit wireless 2>/dev/null || true
}

wifi_mlo_status() {
	local sup_mlo=0 en_mlo=0 mlo_ssid="" mlo_mode="ap" mlo_enc="sae" s
	local iw_cache="${ARK_ROOT:-}/tmp/ark-iw-info.cache"
	local w_cfg="${ARK_ROOT:-}/etc/config/wireless"
	[ -s "$iw_cache" ] || iw list 2>/dev/null > "$iw_cache" || true

	if grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes' "$iw_cache" 2>/dev/null || \
	   grep -q '"mlo":true' "${ARK_ROOT:-}/usr/share/wifi-features-"* 2>/dev/null || \
	   grep -qE '^[[:space:]]*config[[:space:]]+wifi-mld([[:space:]]|$)' "$w_cfg" 2>/dev/null || \
	   uci -q show wireless 2>/dev/null | grep -qE '=wifi-mld$|\.mlo=.1.'; then
		sup_mlo=1
	fi

	# Esquema QSDK (config wifi-mld)
	for s in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-mld$/\1/p'); do
		if [ "$(uci -q get "wireless.$s.disabled" 2>/dev/null || echo 0)" != "1" ]; then
			en_mlo=1
			mlo_ssid="$(uci -q get "wireless.$s.ssid" 2>/dev/null || true)"
			mlo_mode="$(uci -q get "wireless.$s.mode" 2>/dev/null || echo ap)"
			mlo_enc="$(uci -q get "wireless.$s.encryption" 2>/dev/null || echo sae)"
			break
		fi
	done

	# Esquema OpenWrt 25.12 mainline (option mlo '1' em wifi-iface)
	if [ "$en_mlo" = "0" ]; then
		for s in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			if [ "$(uci -q get "wireless.$s.mlo" 2>/dev/null || echo 0)" = "1" ] && \
			   [ "$(uci -q get "wireless.$s.disabled" 2>/dev/null || echo 0)" != "1" ]; then
				en_mlo=1
				mlo_ssid="$(uci -q get "wireless.$s.ssid" 2>/dev/null || true)"
				mlo_mode="$(uci -q get "wireless.$s.mode" 2>/dev/null || echo ap)"
				mlo_enc="$(uci -q get "wireless.$s.encryption" 2>/dev/null || echo sae)"
				break
			fi
		done
	fi

	printf '{"supported":%s,"enabled":%s,"ssid":"%s","mode":"%s","encryption":"%s"}\n' \
		"$([ "$sup_mlo" = 1 ] && echo true || echo false)" \
		"$([ "$en_mlo" = 1 ] && echo true || echo false)" \
		"$(json_escape "$mlo_ssid")" \
		"$(json_escape "$mlo_mode")" \
		"$(json_escape "$mlo_enc")"
}

wifi_mlo_toggle() {
	local target mld_sec iface mode is_qca=0
	target="${1:-1}"
	mld_sec="mld0"
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		is_qca=1
	fi

	if [ "$target" = "1" ] || [ "$target" = "on" ] || [ "$target" = "enable" ]; then
		# Blindagem Qualcomm QSDK (DNR-05: mlo_mbssid=0): ativar MLO quando ja existem multiplos VAPs
		# ativos no mesmo radio QCA causa 'MLO peer create failed' / kernel panic no QCN9224.
		if [ "$is_qca" = "1" ]; then
			local _q_rad _q_cnt _q_if _q_dev _q_dis _mld_key="" _k_if
			for _q_rad in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
				_q_cnt=0
				for _q_if in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
					_q_dev="$(uci -q get "wireless.$_q_if.device" 2>/dev/null || true)"
					[ "$_q_dev" = "$_q_rad" ] || continue
					[ "$(uci -q get "wireless.$_q_if.mode" 2>/dev/null || echo ap)" = "ap" ] || continue
					_q_dis="$(uci -q get "wireless.$_q_if.disabled" 2>/dev/null || echo 0)"
					[ "$_q_dis" = "1" ] && continue
					_q_cnt=$((_q_cnt + 1))
				done
				if [ "$_q_cnt" -gt 1 ]; then
					echo "MLO bloqueado em Qualcomm QSDK (mlo_mbssid=0): radio $_q_rad possui $_q_cnt VAPs ativos; desative VAPs secundarios antes de habilitar MLO." >&2
					return 2
				fi
			done
			_mld_key="$(uci -q get "wireless.$mld_sec.key" 2>/dev/null || true)"
			if [ -z "$_mld_key" ]; then
				for _k_if in wifi0_ap wifi1_ap wifi2_ap default_radio0 default_radio1 default_radio2; do
					_mld_key="$(uci -q get "wireless.${_k_if}.key" 2>/dev/null || true)"
					[ -n "$_mld_key" ] && break
				done
			fi
			if [ -z "$_mld_key" ]; then
				for _k_if in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
					[ "$(uci -q get "wireless.${_k_if}.mode" 2>/dev/null || echo ap)" = "ap" ] || continue
					_mld_key="$(uci -q get "wireless.${_k_if}.key" 2>/dev/null || true)"
					[ -n "$_mld_key" ] && break
				done
			fi
			if [ -z "$_mld_key" ]; then
				echo "Defina uma senha Wi-Fi antes de ativar MLO em Qualcomm QSDK." >&2
				return 2
			fi
			if [ "$(uci -q get "wireless.$mld_sec" 2>/dev/null || true)" != "wifi-mld" ]; then
				uci -q set "wireless.$mld_sec=wifi-mld"
				uci -q set "wireless.$mld_sec.mode=ap"
				uci -q set "wireless.$mld_sec.encryption=sae"
				uci -q set "wireless.$mld_sec.eht_t2lmnegosupport=1"
				uci -q set "wireless.$mld_sec.ssid=ARK_MLO_$(uci -q get system.@system[0].hostname 2>/dev/null || echo 7)"
			fi
			uci -q set "wireless.$mld_sec.key=$_mld_key"
			uci -q set "wireless.$mld_sec.disabled=0"
		fi
		uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
		local _if_dev _if_htmode _if_enc _if_11w
		for iface in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			mode="$(uci -q get "wireless.$iface.mode" 2>/dev/null || echo ap)"
			[ "$mode" = "ap" ] || continue
			[ "$(uci -q get "wireless.$iface.isolate" 2>/dev/null || echo 0)" = "1" ] && continue
			_if_dev="$(uci -q get "wireless.$iface.device" 2>/dev/null || true)"
			_if_htmode="$(uci -q get "wireless.${_if_dev}.htmode" 2>/dev/null || true)"
			case "$_if_htmode" in
				EHT*)
					_if_enc="$(uci -q get "wireless.$iface.encryption" 2>/dev/null || true)"
					_if_11w="$(uci -q get "wireless.$iface.ieee80211w" 2>/dev/null || true)"
					if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_mlo_enc_${iface}" 2>/dev/null || true)" ]; then
						uci -q set "equipe_dashboard.wifi.saved_mlo_enc_${iface}=${_if_enc:-__unset__}"
					fi
					if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_mlo_11w_${iface}" 2>/dev/null || true)" ]; then
						uci -q set "equipe_dashboard.wifi.saved_mlo_11w_${iface}=${_if_11w:-__unset__}"
					fi
					if [ "$is_qca" = "1" ]; then
						uci -q set "wireless.$iface.mld=$mld_sec"
					else
						uci -q set "wireless.$iface.mlo=1"
					fi
					case "$_if_enc" in
						sae|sae-ext*) ;;
						*)
							uci -q set "wireless.$iface.encryption=sae"
							uci -q set "wireless.$iface.ieee80211w=2"
							;;
					esac
					;;
			esac
		done
		uci commit equipe_dashboard 2>/dev/null || true
		uci commit wireless
		if ! command -v ark_qca_coldboot_busy >/dev/null 2>&1 || ! ark_qca_coldboot_busy; then
			(sleep 1; wifi reload; _ark_wifi_resync_aql; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		fi
		echo 'enabled'
	else
		local _sv_enc _sv_11w
		if [ "$(uci -q get "wireless.$mld_sec" 2>/dev/null || true)" = "wifi-mld" ]; then
			uci -q set "wireless.$mld_sec.disabled=1"
		fi
		for iface in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			[ "$(uci -q get "wireless.$iface.mld" 2>/dev/null || true)" = "$mld_sec" ] && uci -q delete "wireless.$iface.mld"
			[ -n "$(uci -q get "wireless.$iface.mlo" 2>/dev/null || true)" ] && uci -q delete "wireless.$iface.mlo"
			_sv_enc="$(uci -q get "equipe_dashboard.wifi.saved_mlo_enc_${iface}" 2>/dev/null || true)"
			if [ -n "$_sv_enc" ]; then
				if [ "$_sv_enc" = "__unset__" ]; then
					uci -q delete "wireless.$iface.encryption" 2>/dev/null || true
				else
					uci -q set "wireless.$iface.encryption=$_sv_enc"
				fi
				uci -q delete "equipe_dashboard.wifi.saved_mlo_enc_${iface}" 2>/dev/null || true
			fi
			_sv_11w="$(uci -q get "equipe_dashboard.wifi.saved_mlo_11w_${iface}" 2>/dev/null || true)"
			if [ -n "$_sv_11w" ]; then
				if [ "$_sv_11w" = "__unset__" ]; then
					uci -q delete "wireless.$iface.ieee80211w" 2>/dev/null || true
				else
					uci -q set "wireless.$iface.ieee80211w=$_sv_11w"
				fi
				uci -q delete "equipe_dashboard.wifi.saved_mlo_11w_${iface}" 2>/dev/null || true
			fi
		done
		uci commit equipe_dashboard 2>/dev/null || true
		uci commit wireless
		if ! command -v ark_qca_coldboot_busy >/dev/null 2>&1 || ! ark_qca_coldboot_busy; then
			(sleep 1; wifi reload; _ark_wifi_resync_aql; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		fi
		echo 'disabled'
	fi
}

handle_wifi() {
	case "$1" in
	wifi)
		case "$2" in
			main|guest) sections="$(wifi_get_ap_sections "$2")" ;;
			*) echo 'Rede invalida' >&2; exit 2 ;;
		esac
		password="$3"
		length="${#password}"
		[ "$length" -ge 8 ] && [ "$length" -le 63 ] || { echo 'A senha deve ter entre 8 e 63 caracteres' >&2; exit 2; }
		printf '%s' "$password" | grep -q '[[:cntrl:]]' && { echo 'A senha contem caracteres de controle invalidos' >&2; exit 2; }
		for section in $sections; do
			uci -q set "wireless.$section.key=$password"
		done
		uci commit wireless
		(sleep 2; wifi reload) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-toggle)
		wifi_kind="$2"
		desired_state="${3:-1}"
		case "$wifi_kind" in
			main|guest)
				sections="$(wifi_get_ap_sections "$wifi_kind")"
				;;
			*)
				clean_prefix="$(printf '%s' "$wifi_kind" | sed 's/^extra_//')"
				printf '%s' "$clean_prefix" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'Identificador de rede invalido' >&2; exit 2; }
				sections="$(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1 | awk -v p="$clean_prefix" '$0 == p || index($0, p "_") == 1 || $0 == ("extra_" p) || index($0, "extra_" p "_") == 1')"
				[ -n "$sections" ] || { echo 'Rede nao encontrada' >&2; exit 2; }
				;;
		esac

		has_sae=1
		ark_wifi_supports_sae || has_sae=0
		radio6="$(wifi_radio_6g)"

		if [ "$desired_state" = "1" ]; then
			[ "$wifi_kind" = "main" ] && {
				uci -q set equipe_dashboard.main.wifi_user_disabled='0'
				uci commit equipe_dashboard 2>/dev/null || true
			}
			for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
				[ "$(uci -q get "wireless.$r.disabled")" = "1" ] && uci -q set "wireless.$r.disabled=0"
			done

			for section in $sections; do
				if [ "$has_sae" = "0" ]; then
					sec_dev="$(uci -q get "wireless.$section.device" 2>/dev/null || true)"
					cur_enc="$(uci -q get "wireless.$section.encryption" 2>/dev/null || true)"
					if { [ -z "$radio6" ] || [ "$sec_dev" != "$radio6" ]; } && { [ "$cur_enc" = "sae" ] || [ "$cur_enc" = "sae-mixed" ]; }; then
						uci -q set "wireless.$section.encryption=psk2"
					fi
				fi
				uci -q set "wireless.$section.disabled=0"
			done
			[ "$wifi_kind" = "guest" ] && uci -q delete dhcp.guest.ignore && uci commit dhcp 2>/dev/null || true
		else
			[ "$wifi_kind" = "main" ] && {
				uci -q set equipe_dashboard.main.wifi_user_disabled='1'
				uci commit equipe_dashboard 2>/dev/null || true
				for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
					uci -q set "wireless.$r.disabled=1"
				done
			}
			for section in $sections; do
				uci -q set "wireless.$section.disabled=1"
			done
			[ "$wifi_kind" = "guest" ] && uci -q set dhcp.guest.ignore=1 && uci commit dhcp 2>/dev/null || true
		fi
		uci commit wireless
		(sleep 1; wifi reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		echo "ok"
		;;
	wifi-settings)
		wifi_kind="$2"
		radio2="$(wifi_radio_2g)"; radio5="$(wifi_radio_5g)"; radio6="$(wifi_radio_6g)"
		[ -n "$radio2" ] || [ -n "$radio5" ] || [ -n "$radio6" ] || radio2='radio0'
		[ "$radio5" != "$radio2" ] || radio5=''
		case "$2" in
			main)
				sections="$(wifi_get_ap_sections main)"
				allow_toggle=0
				;;
			guest)
				sections="$(wifi_get_ap_sections guest)"
				allow_toggle=1
				;;
			*)
				clean_prefix="$(printf '%s' "$wifi_kind" | sed 's/^extra_//')"
				printf '%s' "$clean_prefix" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'Identificador de rede adicional invalido' >&2; exit 2; }
				sections="$(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1 | awk -v p="$clean_prefix" '$0 == p || index($0, p "_") == 1 || $0 == ("extra_" p) || index($0, "extra_" p "_") == 1')"
				[ -n "$sections" ] || { echo 'Rede adicional nao encontrada' >&2; exit 2; }
				case "$wifi_kind" in
					extra_*)
						[ -n "$radio2" ] && case " $sections " in *" extra_${clean_prefix}_r0 "*) ;; *) sections="$sections extra_${clean_prefix}_r0" ;; esac
						[ -n "$radio5" ] && case " $sections " in *" extra_${clean_prefix}_r1 "*) ;; *) sections="$sections extra_${clean_prefix}_r1" ;; esac
						[ -n "$radio6" ] && case " $sections " in *" extra_${clean_prefix}_r2 "*) ;; *) sections="$sections extra_${clean_prefix}_r2" ;; esac
						;;
				esac
				allow_toggle=1
				;;
		esac
		ssid=''; ssid2=''; ssid5=''; ssid6=''; password=''; enabled='keep'; hidden='keep'; split='0'; split_enc='0'; guest_download=''; guest_upload=''; encryption=''; encryption2=''; encryption5=''; encryption6=''
		enable_2g='keep'; enable_5g='keep'; enable_6g='keep'
		shift 2
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				ssid) ssid="$value" ;;
				ssid2) ssid2="$value" ;;
				ssid5) ssid5="$value" ;;
				ssid6) ssid6="$value" ;;
				password) password="$value" ;;
				encryption) case "$value" in psk2|sae-mixed|sae|none) encryption="$value" ;; esac ;;
				encryption2) case "$value" in psk2|sae-mixed|sae|none) encryption2="$value" ;; esac ;;
				encryption5) case "$value" in psk2|sae-mixed|sae|none) encryption5="$value" ;; esac ;;
				encryption6) case "$value" in psk2|sae-mixed|sae|none) encryption6="$value" ;; esac ;;
				split_enc) case "$value" in 0|1) split_enc="$value" ;; esac ;;
				enabled) case "$value" in 0|1|keep) enabled="$value" ;; *) echo 'Estado da rede invalido' >&2; exit 2 ;; esac ;;
				hidden) case "$value" in 0|1|keep) hidden="$value" ;; *) echo 'Estado do SSID oculto invalido' >&2; exit 2 ;; esac ;;
				enable_2g) case "$value" in 0|1|keep) enable_2g="$value" ;; *) echo 'Estado 2,4 GHz invalido' >&2; exit 2 ;; esac ;;
				enable_5g) case "$value" in 0|1|keep) enable_5g="$value" ;; *) echo 'Estado 5 GHz invalido' >&2; exit 2 ;; esac ;;
				enable_6g) case "$value" in 0|1|keep) enable_6g="$value" ;; *) echo 'Estado 6 GHz invalido' >&2; exit 2 ;; esac ;;
				split) case "$value" in 0|1) split="$value" ;; *) echo 'Modo Wi-Fi invalido' >&2; exit 2 ;; esac ;;
				guest_download) guest_download="$value" ;;
				guest_upload) guest_upload="$value" ;;
				*) echo "Campo Wi-Fi invalido: $key" >&2; exit 2 ;;
			esac
		done
		if [ "$enable_2g" = 0 ] && [ "$enable_5g" = 0 ]; then
			if [ -z "$radio6" ] || [ "$enable_6g" = 0 ]; then
				echo 'Ao menos uma frequencia de Wi-Fi deve permanecer ativa' >&2
				exit 2
			fi
		fi
		active_bands=0
		[ -n "$radio2" ] && [ "$enable_2g" != 0 ] && active_bands=$((active_bands + 1))
		[ -n "$radio5" ] && [ "$enable_5g" != 0 ] && active_bands=$((active_bands + 1))
		[ -n "$radio6" ] && [ "$enable_6g" != 0 ] && active_bands=$((active_bands + 1))
		if [ "$active_bands" = 0 ]; then
			echo 'Ao menos uma frequencia de Wi-Fi deve permanecer ativa' >&2
			exit 2
		fi
		if [ "$split" = 1 ]; then
			[ -n "$ssid2" ] || ssid2="$ssid"
			[ -n "$ssid5" ] || ssid5="$ssid"
			[ -n "$ssid6" ] || ssid6="$ssid5"
			[ -z "$radio2" ] || valid_ssid "$ssid2" || { echo 'Os nomes das redes 2,4 GHz e 5 GHz devem ter entre 1 e 32 caracteres' >&2; exit 2; }
			[ -z "$radio5" ] || valid_ssid "$ssid5" || { echo 'Os nomes das redes 2,4 GHz e 5 GHz devem ter entre 1 e 32 caracteres' >&2; exit 2; }
			[ -z "$radio6" ] || valid_ssid "$ssid6" || { echo 'O nome da rede 6 GHz deve ter entre 1 e 32 caracteres' >&2; exit 2; }
		else
			valid_ssid "$ssid" || { echo 'O nome da rede deve ter entre 1 e 32 caracteres' >&2; exit 2; }
			ssid2="$ssid"; ssid5="$ssid"; ssid6="$ssid"
		fi
		if [ "$encryption" != none ] && [ -n "$password" ]; then
			valid_wifi_password "$password" || { echo 'A senha deve ter entre 8 e 63 caracteres' >&2; exit 2; }
		fi
		[ "$allow_toggle" = 1 ] || [ "$enabled" = keep ] || { echo 'A rede principal nao pode ser desligada por este atalho' >&2; exit 2; }
		[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
		ez_backup >/dev/null || { echo 'Falha ao criar backup antes da alteracao do Wi-Fi' >&2; exit 3; }
		[ -n "$radio2" ] && [ "$enable_2g" = 1 ] && uci -q set "wireless.$radio2.disabled=0"
		[ -n "$radio5" ] && [ "$enable_5g" = 1 ] && uci -q set "wireless.$radio5.disabled=0"
		[ -n "$radio6" ] && [ "$enable_6g" = 1 ] && uci -q set "wireless.$radio6.disabled=0"
		[ "$wifi_kind" = main ] && uci -q set equipe_dashboard.main.wifi_user_disabled='0'
		if [ "$wifi_kind" = guest ]; then
			ez_apply_guest_network 1
		fi
		for section in $sections; do
			uci -q get "wireless.$section" >/dev/null 2>&1 && continue
			sec_dev="$(uci -q get "wireless.$section.device")"
			if [ -n "$radio2" ] && [ "$sec_dev" = "$radio2" ]; then
				device="$radio2"; section_ssid="$ssid2"
			elif [ -n "$radio5" ] && [ "$sec_dev" = "$radio5" ]; then
				device="$radio5"; section_ssid="$ssid5"
			elif [ -n "$radio6" ] && [ "$sec_dev" = "$radio6" ]; then
				device="$radio6"; section_ssid="$ssid6"
			else
				case "$section" in
					*radio0|*_r0|*wifi0*|*2g*) [ -n "$radio2" ] || continue; device="$radio2"; section_ssid="$ssid2" ;;
					*radio1|*_r1|*wifi1*|*5g*) [ -n "$radio5" ] || continue; device="$radio5"; section_ssid="$ssid5" ;;
					*radio2|*_r2|*wifi2*|*6g*) [ -n "$radio6" ] || continue; device="$radio6"; section_ssid="$ssid6" ;;
					*) device="${radio2:-${radio5:-$radio6}}"; section_ssid="$ssid" ;;
				esac
			fi
			[ -n "$device" ] || continue
			network='lan'; [ "$wifi_kind" = guest ] && network='guest'
			section_key="$password"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.guest_radio0.key)"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.guest_radio1.key)"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.wifi0_guest.key)"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.default_radio0.key)"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.default_radio1.key)"
			[ -n "$section_key" ] || section_key="$(uci -q get wireless.wifi0_ap.key)"
			[ -n "$section_key" ] || section_key='arkrouter0100'
			section_disabled='0'
			[ "$enabled" = 0 ] && section_disabled='1'
			ez_apply_wifi_iface "$section" "$device" "$network" "$section_ssid" "$section_key" "$section_disabled"
		done
		for section in $sections; do
			uci -q get "wireless.$section" >/dev/null 2>&1 || continue
			sec_dev="$(uci -q get "wireless.$section.device")"
			if [ -n "$radio2" ] && [ "$sec_dev" = "$radio2" ]; then
				uci -q set "wireless.$section.ssid=$ssid2"
			elif [ -n "$radio5" ] && [ "$sec_dev" = "$radio5" ]; then
				uci -q set "wireless.$section.ssid=$ssid5"
			elif [ -n "$radio6" ] && [ "$sec_dev" = "$radio6" ]; then
				uci -q set "wireless.$section.ssid=$ssid6"
			else
				case "$section" in
					*radio0|*_r0|*wifi0*|*2g*) uci -q set "wireless.$section.ssid=$ssid2" ;;
					*radio1|*_r1|*wifi1*|*5g*) uci -q set "wireless.$section.ssid=$ssid5" ;;
					*radio2|*_r2|*wifi2*|*6g*) uci -q set "wireless.$section.ssid=$ssid6" ;;
					*) uci -q set "wireless.$section.ssid=$ssid" ;;
				esac
			fi
			is_sec_6g=0
			if { [ -n "$radio6" ] && [ "$sec_dev" = "$radio6" ]; } || { [ -z "$sec_dev" ] && case "$section" in *radio2|*_r2|*wifi2*|*6g*) true;; *) false;; esac; }; then
				is_sec_6g=1
			fi

			sec_enc="$encryption"
			if [ "$split_enc" = "1" ]; then
				if [ -n "$radio2" ] && [ "$sec_dev" = "$radio2" ]; then
					sec_enc="${encryption2:-$encryption}"
				elif [ -n "$radio5" ] && [ "$sec_dev" = "$radio5" ]; then
					sec_enc="${encryption5:-$encryption}"
				elif [ -n "$radio6" ] && [ "$sec_dev" = "$radio6" ]; then
					sec_enc="${encryption6:-sae}"
				else
					case "$section" in
						*radio0|*_r0|*wifi0*|*2g*) sec_enc="${encryption2:-$encryption}" ;;
						*radio1|*_r1|*wifi1*|*5g*) sec_enc="${encryption5:-$encryption}" ;;
						*radio2|*_r2|*wifi2*|*6g*) sec_enc="${encryption6:-sae}" ;;
						*) sec_enc="$encryption" ;;
					esac
				fi
			fi

			force_disable_sec=0
			if [ "$sec_enc" = none ]; then
				if [ "$is_sec_6g" = 1 ]; then
					# L4-P0-03: Banda de 6 GHz NÃO suporta rede aberta sem OWE; manter disabled=1 para não quebrar o hostapd (SAE_NO_PASSWORD)
					uci -q set "wireless.$section.disabled=1"
					uci -q delete "wireless.$section.key"
					uci -q delete "wireless.$section.sae_password" 2>/dev/null || true
					force_disable_sec=1
					logger -t equipe-dashboard-control "Aviso: Banda 6 GHz desativada na rede aberta pois padrao Wi-Fi 6E/7 exige WPA3/OWE."
				else
					uci -q set "wireless.$section.encryption=none"
					uci -q delete "wireless.$section.key"
					uci -q delete "wireless.$section.sae_password" 2>/dev/null || true
				fi
			elif [ -n "$sec_enc" ]; then
				if ! ark_wifi_supports_sae; then
					if [ "$sec_enc" = "sae" ] || [ "$sec_enc" = "sae-mixed" ]; then
						sec_enc="psk2"
					fi
				fi
				if [ "$is_sec_6g" = 1 ]; then
					sec_enc="sae"
					uci -q set "wireless.$section.ieee80211w=2"
				fi
				uci -q set "wireless.$section.encryption=$sec_enc"
				[ -n "$password" ] && uci -q set "wireless.$section.key=$password"
				[ -n "$password" ] && [ -n "$(uci -q get "wireless.$section.sae_password")" ] && uci -q set "wireless.$section.sae_password=$password"
			elif [ -n "$password" ]; then
				if [ "$is_sec_6g" = 1 ]; then
					uci -q set "wireless.$section.encryption=sae"
					uci -q set "wireless.$section.ieee80211w=2"
				fi
				uci -q set "wireless.$section.key=$password"
				[ -n "$(uci -q get "wireless.$section.sae_password")" ] && uci -q set "wireless.$section.sae_password=$password"
			fi
			if [ "$force_disable_sec" = 1 ]; then
				uci -q set "wireless.$section.disabled=1"
			elif [ "$enabled" = 0 ]; then
				uci -q set "wireless.$section.disabled=1"
			elif [ "$enabled" = 1 ] && [ "$enable_2g" = keep ] && [ "$enable_5g" = keep ] && [ "$enable_6g" = keep ]; then
				uci -q set "wireless.$section.disabled=0"
			else
				if { [ -n "$radio2" ] && [ "$sec_dev" = "$radio2" ]; } || { [ -z "$sec_dev" ] && case "$section" in *radio0|*_r0) true;; *) false;; esac; }; then
					if [ "$enable_2g" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					elif [ "$enable_2g" = 0 ]; then
						uci -q set "wireless.$section.disabled=1"
					elif [ "$enabled" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					fi
				elif { [ -n "$radio5" ] && [ "$sec_dev" = "$radio5" ]; } || { [ -z "$sec_dev" ] && case "$section" in *radio1|*_r1) true;; *) false;; esac; }; then
					if [ "$enable_5g" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					elif [ "$enable_5g" = 0 ]; then
						uci -q set "wireless.$section.disabled=1"
					elif [ "$enabled" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					fi
				elif { [ -n "$radio6" ] && [ "$sec_dev" = "$radio6" ]; } || { [ -z "$sec_dev" ] && case "$section" in *radio2|*_r2) true;; *) false;; esac; }; then
					if [ "$enable_6g" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					elif [ "$enable_6g" = 0 ]; then
						uci -q set "wireless.$section.disabled=1"
					elif [ "$enabled" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					fi
				elif [ "$enabled" != keep ]; then
					if [ "$enabled" = 1 ]; then
						uci -q set "wireless.$section.disabled=0"
					else
						uci -q set "wireless.$section.disabled=1"
					fi
				fi
			fi
			if [ "$hidden" = 1 ]; then
				uci -q set "wireless.$section.hidden=1"
			elif [ "$hidden" = 0 ]; then
				uci -q delete "wireless.$section.hidden"
			fi
		done
		uci commit wireless
		[ "$wifi_kind" = main ] && uci commit equipe_dashboard 2>/dev/null || true
		ark_usteer_sync_ssids 0
		uci commit network 2>/dev/null || true
		uci commit dhcp 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
		# L4-P0-04: somente mutar dhcp.guest.ignore quando a rede editada for efetivamente guest (nunca extra_*)
		if [ "$wifi_kind" = guest ] && [ "$enabled" = 0 ]; then
			uci -q set dhcp.guest.ignore=1
			uci commit dhcp 2>/dev/null || true
		elif [ "$wifi_kind" = guest ] && [ "$enabled" = 1 ]; then
			uci -q delete dhcp.guest.ignore
			uci commit dhcp 2>/dev/null || true
		fi
		if [ "$wifi_kind" = guest ] && { [ -n "$guest_download" ] || [ -n "$guest_upload" ]; }; then
			ez_apply_guest_limit 1 "${guest_upload:-0}" "${guest_download:-0}"
			uci commit qos_equipe 2>/dev/null || true
			apply_guest_tc_limit >/dev/null 2>&1 || true
		fi
		if [ "$wifi_kind" = guest ]; then
			(sleep 2; /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true; /etc/init.d/firewall reload >/dev/null 2>&1 || true; wifi reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		else
			(sleep 1; wifi reload >/dev/null 2>&1 || true; [ -x /etc/init.d/usteer ] && pidof usteerd >/dev/null 2>&1 && /etc/init.d/usteer reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		fi
		echo 'ok'
		;;
	wifi-add)
		new_ssid="$2"; new_password="$3"; target_network="${4:-lan}"; band_mode="${5:-both}"; new_encryption="${6:-sae-mixed}"; new_hidden="${7:-0}"
		valid_ssid "$new_ssid" || { echo 'O nome da rede deve ter entre 1 e 32 caracteres' >&2; exit 2; }
		[ "$new_encryption" = none ] || [ -z "$new_password" ] || valid_wifi_password "$new_password" || { echo 'A senha deve ter entre 8 e 63 caracteres' >&2; exit 2; }
		case "$target_network" in lan|guest) ;; *) target_network='lan' ;; esac
		case "$band_mode" in both|2g|5g|6g) ;; *) band_mode='both' ;; esac
		case "$new_encryption" in psk2|sae-mixed|sae|none) ;; *) new_encryption='sae-mixed' ;; esac
		case "$new_hidden" in 0|1) ;; *) new_hidden='0' ;; esac
		if ! ark_wifi_supports_sae && { [ "$new_encryption" = "sae" ] || [ "$new_encryption" = "sae-mixed" ]; }; then
			new_encryption="psk2"
		fi
		radio2="$(wifi_radio_2g)"; radio5="$(wifi_radio_5g)"; radio6="$(wifi_radio_6g)"
		[ -n "$radio2" ] || [ -n "$radio5" ] || [ -n "$radio6" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; exit 3; }
		[ "$radio5" != "$radio2" ] || radio5=''
		[ "$band_mode" = "2g" ] && [ -z "$radio2" ] && { echo 'Radio 2,4 GHz nao encontrado' >&2; exit 3; }
		[ "$band_mode" = "5g" ] && [ -z "$radio5" ] && { echo 'Radio 5 GHz nao encontrado' >&2; exit 3; }
		[ "$band_mode" = "6g" ] && [ -z "$radio6" ] && { echo 'Radio 6 GHz nao encontrado' >&2; exit 3; }
		id="$(printf '%s' "$new_ssid" | tr -dc '0-9a-zA-Z' | head -c 8 | tr 'A-Z' 'a-z')"
		[ -n "$id" ] || id="$(date +%s | head -c 8)"
		if [ "$target_network" = guest ]; then
			[ -f "${ARK_LIB_DIR}/modules/ezsetup.sh" ] && . "${ARK_LIB_DIR}/modules/ezsetup.sh"
			ez_apply_guest_network 1
		fi
		if [ -n "$radio2" ] && { [ "$band_mode" = both ] || [ "$band_mode" = 2g ]; }; then
			sec="extra_${id}_r0"
			uci -q set "wireless.$sec=wifi-iface"
			uci -q set "wireless.$sec.device=$radio2"
			uci -q set "wireless.$sec.network=$target_network"
			uci -q set "wireless.$sec.mode=ap"
			uci -q set "wireless.$sec.ssid=$new_ssid"
			if [ "$new_encryption" = none ]; then
				uci -q set "wireless.$sec.encryption=none"
				uci -q delete "wireless.$sec.key"
			else
				uci -q set "wireless.$sec.encryption=$new_encryption"
				[ -n "$new_password" ] && uci -q set "wireless.$sec.key=$new_password"
			fi
			[ "$target_network" = guest ] && uci -q set "wireless.$sec.isolate=1"
			[ "$new_hidden" = 1 ] && uci -q set "wireless.$sec.hidden=1"
			uci -q set "wireless.$sec.disabled=0"
		fi
		if [ -n "$radio5" ] && { [ "$band_mode" = both ] || [ "$band_mode" = 5g ]; }; then
			sec="extra_${id}_r1"
				uci -q set "wireless.$sec=wifi-iface"
				uci -q set "wireless.$sec.device=$radio5"
				uci -q set "wireless.$sec.network=$target_network"
				uci -q set "wireless.$sec.mode=ap"
				uci -q set "wireless.$sec.ssid=$new_ssid"
				if [ "$new_encryption" = none ]; then
					uci -q set "wireless.$sec.encryption=none"
					uci -q delete "wireless.$sec.key"
				else
					uci -q set "wireless.$sec.encryption=$new_encryption"
					[ -n "$new_password" ] && uci -q set "wireless.$sec.key=$new_password"
				fi
				[ "$target_network" = guest ] && uci -q set "wireless.$sec.isolate=1"
			[ "$new_hidden" = 1 ] && uci -q set "wireless.$sec.hidden=1"
			uci -q set "wireless.$sec.disabled=0"
		fi
		if [ "$band_mode" = both ] || [ "$band_mode" = 6g ]; then
			if [ -n "$radio6" ] && { [ "$band_mode" = 6g ] || { [ "$radio6" != "$radio2" ] && [ "$radio6" != "$radio5" ]; }; }; then
				sec="extra_${id}_r2"
				uci -q set "wireless.$sec=wifi-iface"
				uci -q set "wireless.$sec.device=$radio6"
				uci -q set "wireless.$sec.network=$target_network"
				uci -q set "wireless.$sec.mode=ap"
				uci -q set "wireless.$sec.ssid=$new_ssid"
				if [ "$new_encryption" = none ]; then
					# Em 6 GHz rede aberta exige OWE; desativa interface 6G para evitar crash do hostapd
					uci -q set "wireless.$sec.disabled=1"
					uci -q delete "wireless.$sec.key"
					logger -t equipe-dashboard-control "Aviso: 6 GHz desativado na nova rede aberta pois padrao exige WPA3/OWE."
				else
					# Em 6 GHz, WPA3-SAE e PMF (ieee80211w=2) sao mandatorios pelo padrao Wi-Fi 6E/7
					uci -q set "wireless.$sec.encryption=sae"
					uci -q set "wireless.$sec.ieee80211w=2"
					[ -n "$new_password" ] && uci -q set "wireless.$sec.key=$new_password"
					[ "$new_hidden" = 1 ] && uci -q set "wireless.$sec.hidden=1"
					uci -q set "wireless.$sec.disabled=0"
				fi
				[ "$target_network" = guest ] && uci -q set "wireless.$sec.isolate=1"
			fi
		fi
		uci commit wireless
		ark_usteer_sync_ssids 0
		uci commit network 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
		(sleep 2; wifi reload >/dev/null 2>&1 || true; [ -x /etc/init.d/usteer ] && pidof usteerd >/dev/null 2>&1 && /etc/init.d/usteer reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-delete)
		sec_prefix="$2"
		printf '%s' "$sec_prefix" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'Identificador invalido' >&2; exit 2; }
		clean_prefix="$(printf '%s' "$sec_prefix" | sed 's/^extra_//')"
		printf '%s' "$clean_prefix" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'Identificador invalido' >&2; exit 2; }
		case "$clean_prefix" in
			main|guest|default|default_radio*) echo 'Identificador protegido' >&2; exit 2 ;;
		esac
		for s in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1 | awk -v sp="$sec_prefix" -v cp="$clean_prefix" '$0 == sp || index($0, sp "_") == 1 || $0 == ("extra_" sp) || index($0, "extra_" sp "_") == 1 || $0 == ("extra_" cp) || index($0, "extra_" cp "_") == 1'); do
			case "$s" in
				default_radio*|guest*|wifinet*) continue ;;
			esac
			uci -q delete "wireless.$s"
		done
		uci commit wireless
		ark_usteer_sync_ssids 0
		(sleep 2; wifi reload >/dev/null 2>&1 || true; [ -x /etc/init.d/usteer ] && pidof usteerd >/dev/null 2>&1 && /etc/init.d/usteer reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	channels)
		radio2="$(wifi_radio_2g)"; radio5="$(wifi_radio_5g)"; radio6="$(wifi_radio_6g)"
		[ -n "$radio2" ] || [ -n "$radio5" ] || [ -n "$radio6" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; exit 3; }
		[ "$radio5" != "$radio2" ] || radio5=''
		case "$2" in
			fixed|set)
				channel2="$3"
				channel5="$4"
				channel6="$5"
				if [ -n "$radio2" ] && [ "$channel2" = auto ]; then
					uci -q set "wireless.$radio2.channel=auto"
					uci -q delete "wireless.$radio2.channels"
					uci -q add_list "wireless.$radio2.channels=1"
					uci -q add_list "wireless.$radio2.channels=6"
					uci -q add_list "wireless.$radio2.channels=11"
				elif [ -n "$radio2" ] && [ -n "$channel2" ]; then
					uci -q set "wireless.$radio2.channel=$channel2"
					uci -q delete "wireless.$radio2.channels"
				fi
				if [ -n "$radio5" ] && [ "$channel5" = auto ]; then
					cur_ht5="$(uci -q get "wireless.$radio5.htmode" || echo VHT80)"
					case "$cur_ht5" in
						*160)
							case "$cur_ht5" in
								HE160) uci -q set "wireless.$radio5.htmode=HE80" ;;
								VHT160) uci -q set "wireless.$radio5.htmode=VHT80" ;;
							esac
							logger -t equipe-dashboard-control "Auto Inteligente 5 GHz: htmode ajustado para 80 MHz para operacao 100% livre de DFS/radares."
							;;
					esac
					uci -q set "wireless.$radio5.channel=auto"
					uci -q set "wireless.$radio5.acs_exclude_dfs=1"
					uci -q set "wireless.$radio5.ieee80211h=1"
					uci -q delete "wireless.$radio5.channels"
					for ch in 36 40 44 48 149 153 157 161; do
						uci -q add_list "wireless.$radio5.channels=$ch"
					done
				elif [ -n "$radio5" ] && [ -n "$channel5" ]; then
					uci -q set "wireless.$radio5.channel=$channel5"
					uci -q delete "wireless.$radio5.channels"
					uci -q delete "wireless.$radio5.acs_exclude_dfs"
					# Validacao de compatibilidade: canais >= 132 (UNII-3: 149-165) nao comportam 160 MHz
					# devido a restricao do kernel/regulamentacao. Se htmode for 160 MHz, hostapd trava em AP-DISABLED.
					# Ajusta automaticamente para 80 MHz para garantir que o radio suba estavel.
					if [ "$channel5" != auto ] && [ "$channel5" -ge 132 ] 2>/dev/null; then
						cur_ht5="$(uci -q get "wireless.$radio5.htmode" || echo HE80)"
						case "$cur_ht5" in
							EHT160)
								uci -q set "wireless.$radio5.htmode=EHT80"
								logger -t equipe-dashboard-control "Aviso: canal $channel5 nao suporta 160 MHz; htmode ajustado para EHT80."
								;;
							HE160)
								uci -q set "wireless.$radio5.htmode=HE80"
								logger -t equipe-dashboard-control "Aviso: canal $channel5 nao suporta 160 MHz; htmode ajustado para HE80."
								;;
							VHT160)
								uci -q set "wireless.$radio5.htmode=VHT80"
								logger -t equipe-dashboard-control "Aviso: canal $channel5 nao suporta 160 MHz; htmode ajustado para VHT80."
								;;
						esac
					fi
				fi
				if [ -n "$radio6" ] && [ -n "$channel6" ]; then
					if [ "$channel6" = auto ]; then
						uci -q set "wireless.$radio6.channel=37"
						uci -q delete "wireless.$radio6.channels"
					else
						uci -q set "wireless.$radio6.channel=$channel6"
						uci -q delete "wireless.$radio6.channels"
					fi
				fi
				;;
			auto)
				# 2.4 GHz: Auto Inteligente limitado estritamente a 1, 6 e 11 (sem sobreposicao espectral)
				if [ -n "$radio2" ]; then
					uci -q set "wireless.$radio2.channel=auto"
					uci -q delete "wireless.$radio2.channels"
					uci -q add_list "wireless.$radio2.channels=1"
					uci -q add_list "wireless.$radio2.channels=6"
					uci -q add_list "wireless.$radio2.channels=11"
				fi

				# 5 GHz: Auto Inteligente limitado a UNII-1 (36-48) e UNII-3 (149-161)
				# Sem radar DFS (zero espera CAC de 60s/10min, sem quedas e total compatibilidade com Smart TVs)
				if [ -n "$radio5" ]; then
					cur_ht5="$(uci -q get "wireless.$radio5.htmode" || echo VHT80)"
					case "$cur_ht5" in
						*160)
							case "$cur_ht5" in
								EHT160) uci -q set "wireless.$radio5.htmode=EHT80" ;;
								HE160) uci -q set "wireless.$radio5.htmode=HE80" ;;
								VHT160) uci -q set "wireless.$radio5.htmode=VHT80" ;;
							esac
							logger -t equipe-dashboard-control "Auto Inteligente 5 GHz: htmode ajustado para 80 MHz para operacao 100% livre de DFS/radares."
							;;
					esac
					uci -q set "wireless.$radio5.channel=auto"
					uci -q set "wireless.$radio5.acs_exclude_dfs=1"
					uci -q set "wireless.$radio5.ieee80211h=1"
					uci -q delete "wireless.$radio5.channels"
					for ch in 36 40 44 48 149 153 157 161; do
						uci -q add_list "wireless.$radio5.channels=$ch"
					done
				fi
				if [ -n "$radio6" ]; then
					if ark_has_qca_wifi; then
						command -v cfg80211tool >/dev/null 2>&1 && cfg80211tool "$radio6" acs_6g_only_psc 1 >/dev/null 2>&1 || true
					else
						# OpenWrt mac80211 / mt76: evita falha de ACS em 6 GHz ('No available channels found')
						# fixando no canal PSC 37 (6135 MHz, centro do 1o bloco de 160/320 MHz na UNII-5 Anatel Ato 1306)
						uci -q set "wireless.$radio6.channel=37"
						uci -q delete "wireless.$radio6.channels"
					fi
				fi
				;;
			*) echo 'Modo de canal invalido' >&2; exit 2 ;;
		esac
		uci commit wireless
		(
			sleep 2
			wifi reload >/dev/null 2>&1 || true
			# Watchdog resiliente a DFS / CAC (Channel Availability Check):
			# Canais DFS ou 160 MHz exigem escuta regulatoria de radar por 60s (cac_time=60s).
			# Polling inteligente a cada 3s por ate 75s. Sai imediatamente assim que os radios subirem.
			max_wait=75
			waited=0
			is_dfs_waiting=0
			while [ "$waited" -lt "$max_wait" ]; do
				sleep 3
				waited=$((waited + 3))
				if logread 2>/dev/null | tail -n 30 | grep -q "DFS-CAC-START"; then
					is_dfs_waiting=1
				fi
				if ! iwinfo 2>/dev/null | grep -q "Channel: 0 (unknown GHz)"; then
					is_dfs_waiting=0
					break
				fi
				if [ "$waited" -ge 15 ] && [ "$is_dfs_waiting" -eq 0 ]; then
					break
				fi
			done
			if iwinfo 2>/dev/null | grep -q "Channel: 0 (unknown GHz)"; then
				logger -t equipe-dashboard-control "ALERTA: Interface Wi-Fi desabilitada detectada apos troca de canal. Aplicando correcao segura..."
				for r in "$radio2" "$radio5"; do
					[ -n "$r" ] || continue
					cur_ht="$(uci -q get "wireless.$r.htmode")"
					case "$cur_ht" in
						*160) uci -q set "wireless.$r.htmode=HE80" ;;
					esac
				done
				uci commit wireless
				wifi reload >/dev/null 2>&1 || true
				sleep 3
			fi
			_ark_wifi_resync_aql
		) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-width)
		radio2="$(wifi_radio_2g)"; radio5="$(wifi_radio_5g)"; radio6="$(wifi_radio_6g)"
		[ -n "$radio2" ] || [ -n "$radio5" ] || [ -n "$radio6" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; exit 3; }
		[ "$radio5" != "$radio2" ] || radio5=''
		width2="$2"; width5="$3"; width6="$4"
		changed2=0
		changed5=0
		changed6=0
		if [ -n "$radio2" ] && [ -n "$width2" ]; then
			current_ht2="$(uci -q get "wireless.$radio2.htmode" || echo HT20)"
			case "$current_ht2" in
				EHT*) pfx2="EHT" ;;
				HE*) pfx2="HE" ;;
				VHT*) pfx2="VHT" ;;
				*) pfx2="HT" ;;
			esac
			case "$width2" in 20|40) ht2="${pfx2}${width2}" ;; *) echo 'Largura 2,4 GHz invalida' >&2; exit 2 ;; esac
			[ "$ht2" != "$current_ht2" ] && changed2=1
			[ "$changed2" = 1 ] && uci set "wireless.$radio2.htmode=$ht2"
			if [ "$width2" = 40 ]; then
				uci -q set "wireless.$radio2.noscan=1"
				uci -q set "wireless.$radio2.ht_coex=0"
				if ark_has_qca_wifi; then
					uci -q set "wireless.$radio2.disablecoext=1"
				fi
				changed2=1
			else
				uci -q delete "wireless.$radio2.noscan"
				uci -q delete "wireless.$radio2.ht_coex"
				uci -q delete "wireless.$radio2.disablecoext"
			fi
		fi
		if [ -n "$radio5" ] && [ -n "$width5" ]; then
			current_ht5="$(uci -q get "wireless.$radio5.htmode" || echo VHT80)"
			case "$current_ht5" in
				EHT*) pfx5="EHT" ;;
				HE*) pfx5="HE" ;;
				VHT*) pfx5="VHT" ;;
				*) pfx5="HT" ;;
			esac
			case "$width5" in 20|40|80|160) ht5="${pfx5}${width5}" ;; *) echo 'Largura 5 GHz invalida' >&2; exit 2 ;; esac
			[ "$ht5" != "$current_ht5" ] && changed5=1
			[ "$changed5" = 1 ] && uci set "wireless.$radio5.htmode=$ht5"

			# Se a largura de 5 GHz for colocada em 160 MHz, garantir que o canal seja compativel (< 132 e nao auto)
			# No OpenWrt mt76/mac80211, channel=auto com 160 MHz falha no ACS (Automatic Channel Selection)
			if [ "$width5" = 160 ]; then
				cur_ch5="$(uci -q get "wireless.$radio5.channel" || echo auto)"
				if [ "$cur_ch5" = auto ] || ([ "$cur_ch5" -ge 132 ] 2>/dev/null); then
					uci -q set "wireless.$radio5.channel=36"
					changed5=1
					logger -t equipe-dashboard-control "Aviso: canal $cur_ch5 incompativel com 160 MHz (requer canal base não-DFS); fixado no canal 36."
				fi
			fi
		fi
		if [ -n "$radio6" ] && [ -n "$width6" ]; then
			current_ht6="$(uci -q get "wireless.$radio6.htmode" || echo HE160)"
			case "$current_ht6" in
				EHT*) pfx6="EHT" ;;
				HT320*) pfx6="HT" ;;
				HE*) pfx6="HE" ;;
				*) pfx6="HE" ;;
			esac
			case "$width6" in
				320)
					case "$current_ht6" in
						HT320*) ht6="HT320" ;;
						*) ht6="EHT320" ;;
					esac
					;;
				20|40|80|160)
					ht6="${pfx6}${width6}"
					;;
				*)
					ht6="HE160"
					;;
			esac
			if [ "$ht6" != "$current_ht6" ]; then
				uci set "wireless.$radio6.htmode=$ht6"
				changed6=1
			fi
		fi
		uci commit wireless
		(
			sleep 1
			if [ "$changed2" = 0 ] && [ "$changed5" = 0 ] && [ "$changed6" = 0 ]; then
				:
			elif [ "$changed2" = 0 ] && [ "$changed5" = 1 ] && [ "$changed6" = 0 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 5 GHz ($radio5)..."
				wifi reconf "$radio5" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			elif [ "$changed2" = 1 ] && [ "$changed5" = 0 ] && [ "$changed6" = 0 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 2,4 GHz ($radio2)..."
				wifi reconf "$radio2" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			elif [ "$changed2" = 0 ] && [ "$changed5" = 0 ] && [ "$changed6" = 1 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 6 GHz ($radio6)..."
				wifi reconf "$radio6" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			else
				logger -t equipe-dashboard-control "Reiniciando os radios Wi-Fi..."
				wifi reload >/dev/null 2>&1 || true
			fi
			# Watchdog resiliente a DFS / CAC (Channel Availability Check):
			# Canais DFS ou 160 MHz exigem escuta regulatoria de radar por 60s (cac_time=60s).
			# Polling inteligente a cada 3s por ate 75s. Sai imediatamente assim que os radios subirem.
			if [ -n "$radio5" ]; then
				max_wait=75
				waited=0
				is_dfs_waiting=0
				while [ "$waited" -lt "$max_wait" ]; do
					sleep 3
					waited=$((waited + 3))
					if logread 2>/dev/null | tail -n 30 | grep -q "DFS-CAC-START"; then
						is_dfs_waiting=1
					fi
					if ! iwinfo 2>/dev/null | grep -q "Channel: 0 (unknown GHz)"; then
						is_dfs_waiting=0
						break
					fi
					if [ "$waited" -ge 15 ] && [ "$is_dfs_waiting" -eq 0 ]; then
						break
					fi
				done
				if iwinfo 2>/dev/null | grep -q "Channel: 0 (unknown GHz)"; then
					logger -t equipe-dashboard-control "ALERTA: Interface Wi-Fi desabilitada detectada apos troca de largura. Revertendo 5 GHz para HE80..."
					uci -q set "wireless.$radio5.htmode=HE80"
					uci commit wireless
					wifi reload >/dev/null 2>&1 || true
					sleep 3
				fi
			else
				sleep 2
			fi
			_ark_wifi_resync_aql
		) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-txpower|wifi-txpower-set)
		radio2="$(wifi_radio_2g)"
		radio5="$(wifi_radio_5g)"
		radio6="$(wifi_radio_6g)"
		[ -n "$radio2" ] || [ -n "$radio5" ] || { echo 'Nenhum radio Wi-Fi encontrado' >&2; exit 3; }
		tx2="$2"
		tx5="$3"
		tx6="$4"
		changed2=0
		changed5=0
		changed6=0

		if [ -n "$radio2" ] && [ -n "$tx2" ]; then
			cur_tx2="$(uci -q get "wireless.$radio2.txpower" || echo auto)"
			if [ "$tx2" = "auto" ] || [ "$tx2" = "0" ] || [ "$tx2" = "max" ]; then
				if [ -n "$(uci -q get "wireless.$radio2.txpower")" ]; then
					uci -q delete "wireless.$radio2.txpower"
					changed2=1
				fi
			elif [ "$tx2" != "$cur_tx2" ]; then
				uci -q set "wireless.$radio2.txpower=$tx2"
				changed2=1
			fi
		fi

		if [ -n "$radio5" ] && [ -n "$tx5" ]; then
			cur_tx5="$(uci -q get "wireless.$radio5.txpower" || echo auto)"
			if [ "$tx5" = "auto" ] || [ "$tx5" = "0" ] || [ "$tx5" = "max" ]; then
				if [ -n "$(uci -q get "wireless.$radio5.txpower")" ]; then
					uci -q delete "wireless.$radio5.txpower"
					changed5=1
				fi
			elif [ "$tx5" != "$cur_tx5" ]; then
				uci -q set "wireless.$radio5.txpower=$tx5"
				changed5=1
			fi
		fi

		if [ -n "$radio6" ] && [ -n "$tx6" ]; then
			cur_tx6="$(uci -q get "wireless.$radio6.txpower" || echo auto)"
			if [ "$tx6" = "auto" ] || [ "$tx6" = "0" ] || [ "$tx6" = "max" ]; then
				if [ -n "$(uci -q get "wireless.$radio6.txpower")" ]; then
					uci -q delete "wireless.$radio6.txpower"
					changed6=1
				fi
			elif [ "$tx6" != "$cur_tx6" ]; then
				uci -q set "wireless.$radio6.txpower=$tx6"
				changed6=1
			fi
		fi

		if [ "$tx2" = "15" ] && [ "$tx5" = "20" ]; then
			uci -q set equipe_dashboard.wifi.txpower_balanced=1
		else
			uci -q set equipe_dashboard.wifi.txpower_balanced=0
		fi
		uci commit equipe_dashboard 2>/dev/null || true
		uci commit wireless

		(
			sleep 1
			if [ "$changed2" = 0 ] && [ "$changed5" = 1 ] && [ "$changed6" = 0 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 5 GHz ($radio5)..."
				wifi reconf "$radio5" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			elif [ "$changed2" = 1 ] && [ "$changed5" = 0 ] && [ "$changed6" = 0 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 2,4 GHz ($radio2)..."
				wifi reconf "$radio2" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			elif [ "$changed2" = 0 ] && [ "$changed5" = 0 ] && [ "$changed6" = 1 ]; then
				logger -t equipe-dashboard-control "Reiniciando seletivamente apenas o radio 6 GHz ($radio6)..."
				wifi reconf "$radio6" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
			elif [ "$changed2" = 1 ] || [ "$changed5" = 1 ] || [ "$changed6" = 1 ]; then
				logger -t equipe-dashboard-control "Reiniciando os radios Wi-Fi..."
				wifi reload >/dev/null 2>&1 || true
			fi
			if [ "$changed2" = 1 ] || [ "$changed5" = 1 ] || [ "$changed6" = 1 ]; then
				sleep 2
				_ark_wifi_resync_aql
			fi
		) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-iot-optimize)
		radio2="$(wifi_radio_2g)"
		radio5="$(wifi_radio_5g)"
		[ -n "$radio2" ] || { echo 'Radio 2,4 GHz nao encontrado' >&2; exit 3; }
		state="${2:-1}"
		_iot_cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
		_iot_ifaces="$(uci -q show wireless 2>/dev/null | awk -v r="$radio2" -F= '$1 ~ /^wireless\.[^.]+\.device$/ { val=$2; gsub(/^'\''|'\''$/, "", val); if (val == r) { sec=$1; sub(/^wireless\./, "", sec); sub(/\.device$/, "", sec); print sec } }')"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			# L4-P1-04: Salvar snapshot completo antes de mutar wireless/mwan3 (Preservacao de Estado)
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			_ark_wifi_iot_save_opt "saved_iot_r_vendor_vht" "wireless.${radio2}.vendor_vht"
			_ark_wifi_iot_save_opt "saved_iot_r_txpower" "wireless.${radio2}.txpower"
			_ark_wifi_iot_save_opt "saved_iot_r_legacy_rates" "wireless.${radio2}.legacy_rates"
			_ark_wifi_iot_save_opt "saved_iot_r_beacon_rate" "wireless.${radio2}.beacon_rate"
			_ark_wifi_iot_save_opt "saved_iot_r_basic_rate" "wireless.${radio2}.basic_rate"

			uci -q set "wireless.$radio2.iot_stability=1"
			uci -q set "wireless.$radio2.vendor_vht=1"
			if [ -n "$radio5" ] && [ "$radio5" != "$radio2" ]; then
				cur_tx2="$(uci -q get "wireless.$radio2.txpower" || true)"
				if [ -z "$cur_tx2" ] || [ "$cur_tx2" -gt 20 ] 2>/dev/null; then
					uci -q set "wireless.$radio2.txpower=16"
				fi
			fi
			# Piso minimo de 6 Mbps para dados, eliminando 802.11b lento sem derrubar Alexas
			uci -q set "wireless.$radio2.legacy_rates=0"
			uci -q delete "wireless.$radio2.beacon_rate"
			uci -q delete "wireless.$radio2.basic_rate"
			# Aplica protecao anti-desconexao disassoc_low_ack=0, dtim_period=1, multicast_to_unicast=0 e sono blindado em todas as interfaces AP 2.4G
			for iface in $_iot_ifaces; do
				mode="$(uci -q get "wireless.$iface.mode" || echo ap)"
				if [ "$mode" = "ap" ]; then
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_disassoc_low_ack" "wireless.${iface}.disassoc_low_ack"
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_dtim_period" "wireless.${iface}.dtim_period"
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_wpa_group_rekey" "wireless.${iface}.wpa_group_rekey"
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_skip_inactivity_poll" "wireless.${iface}.skip_inactivity_poll"
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_max_inactivity" "wireless.${iface}.max_inactivity"
					_ark_wifi_iot_save_opt "saved_iot_if_${iface}_multicast_to_unicast" "wireless.${iface}.multicast_to_unicast"
					uci -q set "wireless.$iface.disassoc_low_ack=0"
					uci -q set "wireless.$iface.dtim_period=1"
					uci -q set "wireless.$iface.wpa_group_rekey=0"
					uci -q set "wireless.$iface.skip_inactivity_poll=0"
					_iot_inact="$(_wifi_target_max_inactivity 2g)"
					uci -q set "wireless.$iface.max_inactivity=$_iot_inact"
					uci -q set "wireless.$iface.multicast_to_unicast=0"
				fi
			done
			uci commit wireless
			# Regra de persistencia MQTT para Alexa e Casa Inteligente (portas 8883/8886 no Multi-WAN)
			if [ -f "${_iot_cfg_dir}/mwan3" ]; then
				if ! uci -q get mwan3.iot_alexa_mqtt >/dev/null 2>&1; then
					policy="$(uci -q get mwan3.wan_then_wan2 >/dev/null 2>&1 && echo 'wan_then_wan2' || echo 'balanced')"
					uci -q batch <<-EOF
						set mwan3.iot_alexa_mqtt=rule
						set mwan3.iot_alexa_mqtt.family='ipv4'
						set mwan3.iot_alexa_mqtt.proto='tcp'
						set mwan3.iot_alexa_mqtt.dest_port='8883,8886'
						set mwan3.iot_alexa_mqtt.use_policy='$policy'
						set mwan3.iot_alexa_mqtt.sticky='1'
						set mwan3.iot_alexa_mqtt.timeout='3600'
						commit mwan3
EOF
					uci -q set equipe_dashboard.wifi.saved_iot_created_mwan_mqtt=1
					[ -z "${ARK_ROOT:-}" ] && (sleep 2; /etc/init.d/mwan3 restart; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
				fi
			fi
			uci commit equipe_dashboard 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; wifi reload; sleep 2; _ark_wifi_resync_aql; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			# L4-P1-04: Restaurar snapshot saved_* ao desativar wifi-iot-optimize
			uci -q set "wireless.$radio2.iot_stability=0"
			_ark_wifi_iot_restore_opt "saved_iot_r_vendor_vht" "wireless.${radio2}.vendor_vht" || true
			_ark_wifi_iot_restore_opt "saved_iot_r_txpower" "wireless.${radio2}.txpower" || true
			_ark_wifi_iot_restore_opt "saved_iot_r_legacy_rates" "wireless.${radio2}.legacy_rates" || true
			_ark_wifi_iot_restore_opt "saved_iot_r_beacon_rate" "wireless.${radio2}.beacon_rate" || true
			_ark_wifi_iot_restore_opt "saved_iot_r_basic_rate" "wireless.${radio2}.basic_rate" || true
			for iface in $_iot_ifaces; do
				_iot_saved_dl="$(uci -q get "equipe_dashboard.wifi.saved_iot_if_${iface}_disassoc_low_ack" 2>/dev/null || true)"
				if [ -n "$_iot_saved_dl" ]; then
					if [ "$_iot_saved_dl" = "__unset__" ]; then
						if [ "$(uci -q get equipe_dashboard.wifi.wifi6_accel 2>/dev/null || echo 0)" != "1" ] && \
						   [ "$(uci -q get "wireless.$iface.bss_transition" 2>/dev/null || echo 0)" != "1" ] && \
						   [ "$(uci -q get "wireless.$iface.ieee80211k" 2>/dev/null || echo 0)" != "1" ]; then
							uci -q delete "wireless.$iface.disassoc_low_ack" 2>/dev/null || true
						fi
					else
						uci -q set "wireless.$iface.disassoc_low_ack=$_iot_saved_dl"
					fi
					uci -q delete "equipe_dashboard.wifi.saved_iot_if_${iface}_disassoc_low_ack" 2>/dev/null || true
				elif [ "$(uci -q get equipe_dashboard.wifi.wifi6_accel 2>/dev/null || echo 0)" != "1" ] && \
				     [ "$(uci -q get "wireless.$iface.bss_transition" 2>/dev/null || echo 0)" != "1" ] && \
				     [ "$(uci -q get "wireless.$iface.ieee80211k" 2>/dev/null || echo 0)" != "1" ]; then
					uci -q delete "wireless.$iface.disassoc_low_ack" 2>/dev/null || true
				fi
				_ark_wifi_iot_restore_opt "saved_iot_if_${iface}_dtim_period" "wireless.${iface}.dtim_period" || true
				_ark_wifi_iot_restore_opt "saved_iot_if_${iface}_wpa_group_rekey" "wireless.${iface}.wpa_group_rekey" || true
				_ark_wifi_iot_restore_opt "saved_iot_if_${iface}_skip_inactivity_poll" "wireless.${iface}.skip_inactivity_poll" || true
				_ark_wifi_iot_restore_opt "saved_iot_if_${iface}_max_inactivity" "wireless.${iface}.max_inactivity" || true
				_ark_wifi_iot_restore_opt "saved_iot_if_${iface}_multicast_to_unicast" "wireless.${iface}.multicast_to_unicast" || true
			done
			if [ "$(uci -q get equipe_dashboard.wifi.saved_iot_created_mwan_mqtt 2>/dev/null || true)" = "1" ]; then
				if [ -f "${_iot_cfg_dir}/mwan3" ]; then
					uci -q delete mwan3.iot_alexa_mqtt 2>/dev/null || true
					uci commit mwan3 2>/dev/null || true
					[ -z "${ARK_ROOT:-}" ] && (sleep 2; /etc/init.d/mwan3 restart; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
				fi
				uci -q delete equipe_dashboard.wifi.saved_iot_created_mwan_mqtt 2>/dev/null || true
			fi
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			[ -z "${ARK_ROOT:-}" ] && (sleep 1; wifi reload; sleep 2; _ark_wifi_resync_aql; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-dfs-optimize)
		radio5="$(wifi_radio_5g)"
		[ -n "$radio5" ] || { echo 'Radio 5 GHz nao encontrado' >&2; exit 3; }
		state="${2:-1}"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			# L4-P0-07: doth (OpenWrt 19.07-24.10) + ieee80211h (OpenWrt 25.12+)
			uci -q set "wireless.$radio5.doth=1"
			uci -q set "wireless.$radio5.ieee80211h=1"
			iw list 2>/dev/null | grep -q 'RADAR_BACKGROUND' && uci -q set "wireless.$radio5.background_radar=1"
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			cur_ch5="$(uci -q get "wireless.$radio5.channel" 2>/dev/null || echo auto)"
			if [ "$cur_ch5" != "auto" ] && [ "$cur_ch5" -ge 52 ] 2>/dev/null && [ "$cur_ch5" -le 144 ] 2>/dev/null; then
				echo "802.11h e obrigatorio no canal DFS $cur_ch5; altere para um canal nao-DFS antes de desativar." >&2
				exit 2
			fi
			# L4-P0-07: gravar '0' explicito (deletar ieee80211h reverte para default=true no OpenWrt 25.12)
			uci -q set "wireless.$radio5.doth=0"
			uci -q set "wireless.$radio5.ieee80211h=0"
			uci -q delete "wireless.$radio5.background_radar" 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-maxpower-toggle)
		state="${2:-1}"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			# L4-P0-42: country=PA nao autoriza 6 GHz no wireless-regdb; usar US (6 GHz-safe) em tri-band/6 GHz
			radio6="$(wifi_radio_6g)"
			if [ -n "$radio6" ]; then
				target_country='US'
			else
				target_country='PA'
			fi
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			old_country="$(uci -q get wireless.radio0.country 2>/dev/null || uci -q get wireless.radio1.country 2>/dev/null || echo 'BR')"
			if [ -z "$(uci -q get equipe_dashboard.wifi.previous_country 2>/dev/null || true)" ] && [ "$old_country" != "PA" ] && [ "$old_country" != "$target_country" ]; then
				uci -q set "equipe_dashboard.wifi.previous_country=$old_country"
			fi
			for r in $(wifi_known_radios); do
				cur_c="$(uci -q get "wireless.$r.country" 2>/dev/null || true)"
				if [ -z "$(uci -q get "equipe_dashboard.wifi.saved_country_$r" 2>/dev/null || true)" ] && [ "$cur_c" != "PA" ] && [ "$cur_c" != "$target_country" ]; then
					uci -q set "equipe_dashboard.wifi.saved_country_$r=${cur_c:-__unset__}"
				fi
				uci -q set "wireless.$r.country=$target_country"
			done
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			restore_country="$(uci -q get equipe_dashboard.wifi.previous_country 2>/dev/null || echo 'BR')"
			[ -n "$restore_country" ] || restore_country='BR'
			for r in $(wifi_known_radios); do
				saved_c="$(uci -q get "equipe_dashboard.wifi.saved_country_$r" 2>/dev/null || true)"
				if [ "$saved_c" = "__unset__" ]; then
					uci -q delete "wireless.$r.country" 2>/dev/null || true
				elif [ -n "$saved_c" ]; then
					uci -q set "wireless.$r.country=$saved_c"
				else
					uci -q set "wireless.$r.country=$restore_country"
				fi
				uci -q delete "equipe_dashboard.wifi.saved_country_$r" 2>/dev/null || true
			done
			uci -q delete equipe_dashboard.wifi.previous_country 2>/dev/null || true
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-wed-toggle)
		state="${2:-1}"
		local root_p="${ARK_ROOT:-}"
		local mod_d="${root_p}/etc/modules.d"
		local mod_conf="${root_p}/etc/modules.conf"
		local runtime_val="N" target_val="N" reboot_needed=0 sqm_conflict=0 hw_offload_missing=0 found_mod=0
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			target_val="Y"
		fi
		mkdir -p "$mod_d"
		touch "$mod_conf"
		for mod in mt7915e mt7996e mt7921e; do
			if [ -e "${root_p}/sys/module/$mod/parameters/wed_enable" ] || { [ -z "$root_p" ] && lsmod 2>/dev/null | grep -q "$mod"; }; then
				found_mod=1
				if [ -r "${root_p}/sys/module/$mod/parameters/wed_enable" ]; then
					runtime_val="$(cat "${root_p}/sys/module/$mod/parameters/wed_enable" 2>/dev/null || echo 'N')"
				fi
				# Note: mt7915e/mt7996e read wed_enable ONLY at module probe (boot).
				# Never write to /sys/module/*/parameters/wed_enable to fabricate a false runtime state.
				if [ "$target_val" = "Y" ]; then
					grep -q "options $mod wed_enable=Y" "$mod_conf" 2>/dev/null || echo "options $mod wed_enable=Y" >> "$mod_conf"
					echo "$mod wed_enable=Y" > "${mod_d}/$mod"
					[ "$runtime_val" != "Y" ] && [ "$runtime_val" != "1" ] && reboot_needed=1
				else
					sed -i "/options $mod wed_enable/d" "$mod_conf" 2>/dev/null || true
					echo "$mod wed_enable=N" > "${mod_d}/$mod"
					if [ "$runtime_val" = "Y" ] || [ "$runtime_val" = "1" ]; then
						reboot_needed=1
					fi
				fi
			fi
		done
		if [ "$found_mod" -eq 0 ] && [ "$target_val" = "N" ]; then
			for mod in mt7915e mt7996e mt7921e; do
				sed -i "/options $mod wed_enable/d" "$mod_conf" 2>/dev/null || true
				[ -f "${mod_d}/$mod" ] && echo "$mod wed_enable=N" > "${mod_d}/$mod"
			done
		fi
		local bridger_missing=0
		if [ "$target_val" = "Y" ]; then
			uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" && sqm_conflict=1
			if command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap; then
				if [ -x "${root_p}/usr/sbin/bridger" ] || [ -f "${root_p}/etc/init.d/bridger" ]; then
					[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
					command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
					command -v ark_clear_feature_user_disabled >/dev/null 2>&1 && ark_clear_feature_user_disabled bridger 2>/dev/null || true
					if [ -z "$root_p" ] && [ -x /etc/init.d/bridger ]; then
						/etc/init.d/bridger enable >/dev/null 2>&1 || true
						/etc/init.d/bridger restart >/dev/null 2>&1 || true
					fi
				else
					bridger_missing=1
				fi
			else
				[ "$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo '0')" != "1" ] && hw_offload_missing=1
			fi
		fi
		rm -f "${root_p}/tmp/ark-features.cache" "${root_p}/tmp/ark-router-features.json" "${root_p}/tmp/ark-hw-cache.json" "${root_p}/tmp/ark-hw-cache.ts"
		if [ "$target_val" = "Y" ]; then
			if [ "$reboot_needed" -eq 1 ]; then
				echo "enabled_reboot_required"
			else
				echo "enabled"
			fi
			[ "$sqm_conflict" -eq 1 ] && logger -t ark-wifi "WED habilitado no boot, porem SQM esta ativo (PPE/WED contornam SQM)." || true
			[ "$hw_offload_missing" -eq 1 ] && logger -t ark-wifi "WED habilitado no boot, porem flow_offloading_hw=0 (WED exige Hardware Flow Offloading)." || true
			[ "$bridger_missing" -eq 1 ] && logger -t ark-wifi "WED habilitado em modo AP sem o pacote bridger instalado (~200 KB); instale bridger para acelerar a bridge L2." || true
		else
			if [ "$reboot_needed" -eq 1 ]; then
				echo "disabled_reboot_required"
			else
				echo "disabled"
			fi
		fi
		;;
	wifi-wps-status)
		wps_en=0
		for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			[ "$(uci -q get "wireless.$iface.wps_pushbutton")" = "1" ] && { wps_en=1; break; }
		done
		pbc_active=0; remaining=0
		pbc_file="${ARK_ROOT:-}/tmp/ark-wps-pbc.state"
		if [ -f "$pbc_file" ] && [ ! -L "$pbc_file" ]; then
			pbc_time="$(cat "$pbc_file" 2>/dev/null || echo 0)"
			now="$(date +%s)"
			elapsed=$((now - pbc_time))
			if [ "$elapsed" -lt 120 ] 2>/dev/null; then
				pbc_active=1
				remaining=$((120 - elapsed))
			else
				rm -f "$pbc_file"
			fi
		fi
		printf '{"enabled":%s,"pbc_active":%s,"remaining_seconds":%d}\n' \
			"$([ "$wps_en" = 1 ] && echo true || echo false)" \
			"$([ "$pbc_active" = 1 ] && echo true || echo false)" \
			"$remaining"
		;;
	wifi-wps-toggle)
		state="${2:-1}"
		radio2="$(wifi_radio_2g)"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				mode="$(uci -q get "wireless.$iface.mode" || echo ap)"
				[ "$mode" = "ap" ] || continue
				dev="$(uci -q get "wireless.$iface.device" || echo '')"
				enc="$(uci -q get "wireless.$iface.encryption" || echo '')"
				# WPS só é seguro e suportado no 2.4 GHz sem SAE (incompatível com WPA3-SAE e 6 GHz)
				if { [ -z "$radio2" ] || [ "$dev" = "$radio2" ]; } && [ "$enc" != "sae" ] && [ "$enc" != "none" ]; then
					uci -q set "wireless.$iface.wps_pushbutton=1"
					uci -q set "wireless.$iface.wps_label=0"
				else
					uci -q set "wireless.$iface.wps_pushbutton=0"
					uci -q set "wireless.$iface.wps_label=0"
				fi
			done
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				uci -q set "wireless.$iface.wps_pushbutton=0"
				uci -q set "wireless.$iface.wps_label=0"
			done
			rm -f "${ARK_ROOT:-}/tmp/ark-wps-pbc.state"
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-wps-pbc)
		# L4-P0-40: descobrir objetos reais hostapd.<netdev> via ubus list hostapd.* e retornar erro honesto se nenhum AP aceitar wps_start
		local wps_now wps_done=0 wps_obj wps_dev wps_pbc_file
		wps_pbc_file="${ARK_ROOT:-}/tmp/ark-wps-pbc.state"
		if command -v ubus >/dev/null 2>&1; then
			for wps_obj in $(ubus -S list 'hostapd.*' 2>/dev/null); do
				[ -n "$wps_obj" ] || continue
				if ubus -S call "$wps_obj" wps_start '{}' >/dev/null 2>&1; then
					wps_done=1
				fi
			done
		fi
		if [ "$wps_done" = "0" ] && command -v hostapd_cli >/dev/null 2>&1; then
			for wps_dev in $(iw dev 2>/dev/null | awk '$1 == "Interface" { print $2 }'); do
				[ -n "$wps_dev" ] || continue
				if hostapd_cli -i "$wps_dev" wps_pbc 2>/dev/null | grep -q '^OK'; then
					wps_done=1
				fi
			done
		fi
		if [ "$wps_done" = "1" ]; then
			wps_now="$(date +%s)"
			mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
			rm -f "$wps_pbc_file" 2>/dev/null || true
			( umask 077; printf '%s\n' "$wps_now" > "$wps_pbc_file" )
			printf '{"ok":true,"remaining_seconds":120}\n'
		else
			printf '{"ok":false,"error":"WPS PBC indisponivel (nenhum AP ativo aceitou wps_start; verifique wpad completo e WPS habilitado)"}\n'
			return 1
		fi
		;;
	wifi-roaming-status)
		r_en=0
		for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get wireless.$iface.ieee80211r)" = "1" ] || [ "$(uci -q get wireless.$iface.ieee80211k)" = "1" ]; then
				r_en=1
				break
			fi
		done
		ust_inst=0; ust_run=0; ust_installing=0
		{ [ -x /sbin/usteerd ] || [ -x /usr/sbin/usteerd ] || [ -x /etc/init.d/usteer ]; } && ust_inst=1
		{ pidof usteerd >/dev/null 2>&1 || [ "$(uci -q get equipe_dashboard.wifi.usteer_enabled)" = "1" ] || { [ -x /etc/init.d/usteer ] && /etc/init.d/usteer enabled >/dev/null 2>&1; }; } && ust_run=1
		[ "$(uci -q get equipe_dashboard.wifi.usteer_installing)" = "1" ] && ust_installing=1
		txbal=0
		[ "$(uci -q get equipe_dashboard.wifi.txpower_balanced)" = "1" ] && txbal=1
		mesh_act=0; mesh_id=""
		for sec in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get wireless.$sec.mode)" = "mesh" ]; then
				mesh_act=1
				mesh_id="$(uci -q get wireless.$sec.mesh_id)"
				break
			fi
		done
		printf '{"roaming_enabled":%s,"usteer_installed":%s,"usteer_running":%s,"usteer_installing":%s,"txbalance_enabled":%s,"mesh_active":%s,"mesh_id":"%s"}\n' \
			"$([ "$r_en" = 1 ] && echo true || echo false)" \
			"$([ "$ust_inst" = 1 ] && echo true || echo false)" \
			"$([ "$ust_run" = 1 ] && echo true || echo false)" \
			"$([ "$ust_installing" = 1 ] && echo true || echo false)" \
			"$([ "$txbal" = 1 ] && echo true || echo false)" \
			"$([ "$mesh_act" = 1 ] && echo true || echo false)" \
			"$(json_escape "$mesh_id")"
		;;
	wifi-roaming-toggle)
		state="${2:-1}"
		mob_dom="$(uci -q get equipe_dashboard.mesh.mobility_domain 2>/dev/null || true)"
		printf '%s' "$mob_dom" | grep -Eq '^[0-9A-Fa-f]{4}$' || mob_dom="a1b2"
		radio5="$(wifi_radio_5g)"
		radio6="$(wifi_radio_6g)"
		[ -n "$radio5" ] || radio5='radio1'
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				mode="$(uci -q get wireless.$iface.mode || echo ap)"
				[ "$mode" = "ap" ] || continue
				dev="$(uci -q get wireless.$iface.device || echo '')"

				# 802.11k, 802.11v (bss_transition), disassoc_low_ack=0 e RNR operam em todos os rádios (2.4G, 5G e 6G)
				# Orientam celulares na troca de nós e frequências sem quedas bruscas por atenuação de parede
				uci -q set "wireless.$iface.rrm=1"
				uci -q set "wireless.$iface.ieee80211k=1"
				uci -q set "wireless.$iface.rrm_neighbor_report=1"
				uci -q set "wireless.$iface.rrm_beacon_report=0"
				uci -q set "wireless.$iface.rnr=1"
				uci -q set "wireless.$iface.disassoc_low_ack=0"
				_wifi_save_and_set_rekey "$iface"
				uci -q set "wireless.$iface.skip_inactivity_poll=0"
				_roam_band="$(_wifi_radio_band_safe "$dev")"
				_roam_inact="$(_wifi_target_max_inactivity "$_roam_band")"
				uci -q set "wireless.$iface.max_inactivity=$_roam_inact"
				[ "$(uci -q get wireless.$iface.encryption 2>/dev/null || echo '')" != "none" ] && \
					[ "$(uci -q get wireless.$iface.network || echo lan)" = "lan" ] && \
					uci -q set "wireless.$iface.auth_cache=1"

				if ark_hostapd_has_wnm; then
					uci -q set "wireless.$iface.ieee80211v=1"
					uci -q set "wireless.$iface.bss_transition=1"
				else
					uci -q delete "wireless.$iface.ieee80211v" 2>/dev/null || true
					uci -q delete "wireless.$iface.bss_transition" 2>/dev/null || true
				fi
				uci -q delete "wireless.$iface.wnm_sleep_mode" 2>/dev/null || true

				# 802.11r (Fast Transition):
				# ATENÇÃO CRÍTICA: Em redes WPA3 (sae ou sae-mixed), ft_psk_generate_local=1 quebra clientes
				# modernos (FT-SAE), gerando "deauthenticated due to local deauth request".
				# A transição moderna em WPA3 é governada por 802.11k + 802.11v (WNM) + RNR.
				# 802.11r só é aplicável em redes puras legadas WPA2-PSK (psk/psk2) em 5/6 GHz.
				local iface_enc="$(uci -q get "wireless.$iface.encryption" || echo '')"
				case "$iface_enc" in
					*sae*|*owe*|none|'')
						uci -q delete "wireless.$iface.ieee80211r" 2>/dev/null || true
						uci -q delete "wireless.$iface.ft_over_ds" 2>/dev/null || true
						uci -q delete "wireless.$iface.ft_psk_generate_local" 2>/dev/null || true
						uci -q delete "wireless.$iface.reassociation_deadline" 2>/dev/null || true
						uci -q delete "wireless.$iface.mobility_domain" 2>/dev/null || true
						;;
					psk*)
						if [ "$dev" = "$radio5" ] || [ "$dev" = "radio1" ] || { [ -n "$radio6" ] && [ "$dev" = "$radio6" ]; } || [ "$dev" = "radio2" ]; then
							uci -q set "wireless.$iface.ieee80211r=1"
							uci -q set "wireless.$iface.ft_over_ds=0"
							uci -q set "wireless.$iface.ft_psk_generate_local=1"
							uci -q set "wireless.$iface.reassociation_deadline=20000"
							uci -q set "wireless.$iface.mobility_domain=$mob_dom"
						else
							uci -q delete "wireless.$iface.ieee80211r" 2>/dev/null || true
							uci -q delete "wireless.$iface.ft_over_ds" 2>/dev/null || true
							uci -q delete "wireless.$iface.ft_psk_generate_local" 2>/dev/null || true
							uci -q delete "wireless.$iface.reassociation_deadline" 2>/dev/null || true
							uci -q delete "wireless.$iface.mobility_domain" 2>/dev/null || true
						fi
						;;
					*)
						uci -q delete "wireless.$iface.ieee80211r" 2>/dev/null || true
						uci -q delete "wireless.$iface.ft_over_ds" 2>/dev/null || true
						uci -q delete "wireless.$iface.ft_psk_generate_local" 2>/dev/null || true
						uci -q delete "wireless.$iface.reassociation_deadline" 2>/dev/null || true
						uci -q delete "wireless.$iface.mobility_domain" 2>/dev/null || true
						;;
				esac
			done
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			if ark_has_qca_wifi; then
				wifi_qca_apply_roaming_tuning
			fi
			(sleep 1; wifi reload; ark_wifi_publish_usteer_epoch; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				uci -q delete "wireless.$iface.ieee80211r"
				uci -q delete "wireless.$iface.ft_over_ds"
				uci -q delete "wireless.$iface.ft_psk_generate_local"
				uci -q delete "wireless.$iface.reassociation_deadline" 2>/dev/null || true
				uci -q delete "wireless.$iface.mobility_domain"
				uci -q delete "wireless.$iface.ieee80211k"
				uci -q delete "wireless.$iface.rrm_neighbor_report"
				uci -q delete "wireless.$iface.rrm_beacon_report"
				uci -q delete "wireless.$iface.bss_transition"
				uci -q delete "wireless.$iface.wnm_sleep_mode"
				uci -q delete "wireless.$iface.rnr"
				uci -q delete "wireless.$iface.ieee80211v"
				_wifi_restore_rekey "$iface"
			done
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_wifi_publish_usteer_epoch; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-usteer-toggle)
		state="${2:-1}"
		if ark_has_qualcomm_son; then
			echo 'qualcomm_son_active'
			return 0
		fi
		local ust_init="${ARK_ROOT:-}/etc/init.d/usteer"
		local ust_present=0
		if [ -x "${ARK_ROOT:-}/sbin/usteerd" ] || [ -x "${ARK_ROOT:-}/usr/sbin/usteerd" ] || [ -x "$ust_init" ] || \
		   { [ -z "${ARK_ROOT:-}" ] && { [ -x /sbin/usteerd ] || [ -x /usr/sbin/usteerd ] || [ -x /etc/init.d/usteer ]; }; }; then
			ust_present=1
		fi
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			uci -q set equipe_dashboard.wifi.usteer_enabled=1
			uci commit equipe_dashboard 2>/dev/null || true

			# Se usteer não estiver instalado, inicia processo de auto-download em segundo plano
			if [ "$ust_present" = "0" ]; then
				uci -q set equipe_dashboard.wifi.usteer_installing=1
				uci commit equipe_dashboard 2>/dev/null || true
				(
					# Aguarda conexão com a rede/internet (máximo 30 segundos)
					_i=1
					while [ "$_i" -le 15 ]; do
						ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1 && break
						ping -c 1 -W 2 8.8.8.8 >/dev/null 2>&1 && break
						sleep 2
						_i=$((_i + 1))
					done

					inst_ok=0
					if command -v apk >/dev/null 2>&1; then
						apk add usteer >/dev/null 2>&1 || {
							apk update >/dev/null 2>&1
							apk add usteer >/dev/null 2>&1
						}
						[ -x "$ust_init" ] && inst_ok=1
					elif command -v opkg >/dev/null 2>&1; then
						opkg install usteer >/dev/null 2>&1 || {
							opkg update >/dev/null 2>&1
							opkg install usteer >/dev/null 2>&1
						}
						[ -x "$ust_init" ] && inst_ok=1
					fi

					uci -q set equipe_dashboard.wifi.usteer_installing=0
					if [ -x "$ust_init" ] || [ "$inst_ok" = "1" ]; then
						# L4-P0-46: aplicar 802.11k/v tambem no caminho de auto-install, limpar user_disabled antes de subir e chamar wifi reload
						ark_clear_feature_user_disabled usteer || true
						uci -q set equipe_dashboard.wifi.usteer_enabled=1
						uci commit equipe_dashboard 2>/dev/null || true
						_wifi_usteer_apply_wireless_kv
						ark_usteer_apply_defaults
						[ -x "$ust_init" ] && {
							"$ust_init" enable >/dev/null 2>&1 || true
							"$ust_init" restart >/dev/null 2>&1 || true
						}
						wifi reload >/dev/null 2>&1 || true
						ark_wifi_publish_usteer_epoch
					else
						# L4-P0-46: rollback de usteer_enabled se auto-install falhar
						uci -q set equipe_dashboard.wifi.usteer_enabled=0
						uci commit equipe_dashboard 2>/dev/null || true
					fi
					ark_invalidate_caches >/dev/null 2>&1 || true
				) </dev/null >/dev/null 2>&1 &
			else
				# L4-P0-46 + AL-ARK-021: gravar user_disabled=0 ANTES de subir o daemon, aplicar 802.11k/v e disparar wifi reload
				ark_clear_feature_user_disabled usteer || true
				uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
				uci -q set equipe_dashboard.wifi.usteer_enabled=1
				uci -q set equipe_dashboard.wifi.usteer_installing=0
				uci commit equipe_dashboard 2>/dev/null || true
				_wifi_usteer_apply_wireless_kv
				ark_usteer_apply_defaults
				[ -x "$ust_init" ] && {
					"$ust_init" enable >/dev/null 2>&1 || true
					"$ust_init" restart >/dev/null 2>&1 || true
				}
				if [ -n "${ARK_ROOT:-}" ]; then
					wifi reload >/dev/null 2>&1 || true
					ark_wifi_publish_usteer_epoch
					ark_invalidate_caches >/dev/null 2>&1 || true
				else
					(sleep 1; wifi reload; ark_wifi_publish_usteer_epoch; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
				fi
			fi
			echo 'enabled'
		else
			[ -x "$ust_init" ] && {
				"$ust_init" stop >/dev/null 2>&1 || true
				"$ust_init" disable >/dev/null 2>&1 || true
			}
			# L4-P0-46 + AL-ARK-021: registrar user_disabled=1 no disable para que Doctor/hygiene respeite a decisao
			uci -q set equipe_dashboard.usteer=feature 2>/dev/null || true
			uci -q set equipe_dashboard.usteer.user_disabled='1'
			uci -q set equipe_dashboard.usteer.enabled='0'
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			uci -q set equipe_dashboard.wifi.usteer_enabled=0
			uci -q set equipe_dashboard.wifi.usteer_installing=0
			for iface in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				_wifi_restore_rekey "$iface"
			done
			uci commit wireless 2>/dev/null || true
			uci commit equipe_dashboard 2>/dev/null || true
			ark_invalidate_caches >/dev/null 2>&1 || true
			echo 'disabled'
		fi
		;;
	wifi-txbalance-toggle)
		state="${2:-1}"
		radio2="$(wifi_radio_2g)"
		radio5="$(wifi_radio_5g)"
		radio6="$(wifi_radio_6g)"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			mkdir -p /etc/config
			[ -f /etc/config/equipe_dashboard ] || touch /etc/config/equipe_dashboard
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			# Snapshot prévio das potências personalizadas do usuário
			if [ -z "$(uci -q get equipe_dashboard.wifi.saved_txpower_2g)" ]; then
				cur_tx2="$(uci -q get "wireless.$radio2.txpower" || true)"
				[ -n "$cur_tx2" ] && uci -q set "equipe_dashboard.wifi.saved_txpower_2g=$cur_tx2"
			fi
			if [ -z "$(uci -q get equipe_dashboard.wifi.saved_txpower_5g)" ]; then
				cur_tx5="$(uci -q get "wireless.$radio5.txpower" || true)"
				[ -n "$cur_tx5" ] && uci -q set "equipe_dashboard.wifi.saved_txpower_5g=$cur_tx5"
			fi
			if [ -n "$radio6" ] && [ -z "$(uci -q get equipe_dashboard.wifi.saved_txpower_6g)" ]; then
				cur_tx6="$(uci -q get "wireless.$radio6.txpower" || true)"
				[ -n "$cur_tx6" ] && uci -q set "equipe_dashboard.wifi.saved_txpower_6g=$cur_tx6"
			fi
			[ -n "$radio2" ] && uci -q set "wireless.$radio2.txpower=15"
			[ -n "$radio5" ] && uci -q set "wireless.$radio5.txpower=20"
			[ -n "$radio6" ] && uci -q set "wireless.$radio6.txpower=23"
			uci -q set equipe_dashboard.wifi.txpower_balanced=1
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			# Restaura potências originais salvas do usuário; se clean slate (sem valor anterior), apaga para auto
			saved_tx2="$(uci -q get equipe_dashboard.wifi.saved_txpower_2g || true)"
			saved_tx5="$(uci -q get equipe_dashboard.wifi.saved_txpower_5g || true)"
			saved_tx6="$(uci -q get equipe_dashboard.wifi.saved_txpower_6g || true)"
			if [ -n "$saved_tx2" ] && [ -n "$radio2" ]; then
				uci -q set "wireless.$radio2.txpower=$saved_tx2"
			elif [ -n "$radio2" ]; then
				uci -q delete "wireless.$radio2.txpower"
			fi
			if [ -n "$saved_tx5" ] && [ -n "$radio5" ]; then
				uci -q set "wireless.$radio5.txpower=$saved_tx5"
			elif [ -n "$radio5" ]; then
				uci -q delete "wireless.$radio5.txpower"
			fi
			if [ -n "$saved_tx6" ] && [ -n "$radio6" ]; then
				uci -q set "wireless.$radio6.txpower=$saved_tx6"
			elif [ -n "$radio6" ]; then
				uci -q delete "wireless.$radio6.txpower"
			fi
			uci -q set equipe_dashboard.wifi.txpower_balanced=0
			uci -q delete equipe_dashboard.wifi.saved_txpower_2g
			uci -q delete equipe_dashboard.wifi.saved_txpower_5g
			uci -q delete equipe_dashboard.wifi.saved_txpower_6g
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-mesh-pair-open)
		pair_tok="$(tr -dc 'A-HJ-NP-Za-km-z2-9' < /dev/urandom 2>/dev/null | head -c 12)"
		[ "${#pair_tok}" -ge 8 ] || pair_tok="$(hexdump -n 8 -e '8/1 "%02x"' /dev/urandom 2>/dev/null || date +%s)"
		exp_ts=$(( $(date +%s) + 180 ))
		rm -f "${ARK_ROOT}/tmp/ark-mesh-pair.token" 2>/dev/null || true
		( umask 077; printf '%s %s\n' "$pair_tok" "$exp_ts" > "${ARK_ROOT}/tmp/ark-mesh-pair.token" )
		# Prepara o Roteador Mestre para topologia Multi-AP: 802.11r em redes psk/psk2 (nunca SAE),
		# rrm_beacon_report=0 e usteer em local_mode=0 (troca de vizinhos via LAN com o satelite).
		mkdir -p "${ARK_ROOT:-}/etc/config"
		[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard"
		uci -q set equipe_dashboard.mesh=mesh
		uci -q set equipe_dashboard.mesh.multi_ap='1'
		pair_md="$(uci -q get equipe_dashboard.mesh.mobility_domain 2>/dev/null || true)"
		printf '%s' "$pair_md" | grep -Eq '^[0-9A-Fa-f]{4}$' || pair_md="a1b2"
		uci -q set "equipe_dashboard.mesh.mobility_domain=$pair_md"
		uci commit equipe_dashboard 2>/dev/null || true
		pair_r5="$(wifi_radio_5g)"; pair_r6="$(wifi_radio_6g)"
		pair_wifi_dirty=0
		for pair_if in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			[ "$(uci -q get "wireless.$pair_if.disabled" || echo '0')" = "0" ] || continue
			[ "$(uci -q get "wireless.$pair_if.mode" || echo 'ap')" = "ap" ] || continue
			pair_net="$(uci -q get "wireless.$pair_if.network" || echo 'lan')"
			[ "$pair_net" = "lan" ] || [ -z "$pair_net" ] || continue
			pair_dev="$(uci -q get "wireless.$pair_if.device" || true)"
			pair_band="$(_wifi_radio_band_safe "$pair_dev")"
			pair_inact="$(_wifi_target_max_inactivity "$pair_band" 0)"
			if [ "$(uci -q get "wireless.$pair_if.rrm_beacon_report" || echo '')" != "0" ]; then
				uci -q set "wireless.$pair_if.rrm_beacon_report=0"
				pair_wifi_dirty=1
			fi
			if [ "$(uci -q get "wireless.$pair_if.max_inactivity" || echo '')" != "$pair_inact" ]; then
				uci -q set "wireless.$pair_if.max_inactivity=$pair_inact"
				pair_wifi_dirty=1
			fi
			if [ "$pair_dev" = "$pair_r5" ] || { [ -n "$pair_r6" ] && [ "$pair_dev" = "$pair_r6" ]; }; then
				pair_enc="$(uci -q get "wireless.$pair_if.encryption" || echo '')"
				case "$pair_enc" in
					psk*)
						if [ "$(uci -q get "wireless.$pair_if.ieee80211r" || echo '0')" != "1" ] || \
						   [ "$(uci -q get "wireless.$pair_if.mobility_domain" || true)" != "$pair_md" ] || \
						   [ "$(uci -q get "wireless.$pair_if.reassociation_deadline" || true)" != "20000" ]; then
							uci -q set "wireless.$pair_if.ieee80211r=1"
							uci -q set "wireless.$pair_if.ft_over_ds=0"
							uci -q set "wireless.$pair_if.ft_psk_generate_local=1"
							uci -q set "wireless.$pair_if.reassociation_deadline=20000"
							uci -q set "wireless.$pair_if.mobility_domain=$pair_md"
							uci -q set "wireless.$pair_if.rrm_beacon_report=0"
							pair_wifi_dirty=1
						fi
						;;
				esac
			fi
		done
		[ "$pair_wifi_dirty" = "1" ] && uci commit wireless 2>/dev/null || true
		pair_usteer_dirty=0
		if [ -f "${ARK_ROOT:-}/etc/config/usteer" ] && [ "$(uci -q get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '1')" != "0" ]; then
			if [ "$(uci -q get usteer.@usteer[0].local_mode 2>/dev/null || echo '1')" != "0" ] || \
			   { command -v ark_usteer_needs_calibration >/dev/null 2>&1 && ark_usteer_needs_calibration 0; } || \
			   { command -v ark_usteer_ssids_dirty >/dev/null 2>&1 && ark_usteer_ssids_dirty 0; }; then
				ark_usteer_apply_defaults 2>/dev/null || true
				pair_usteer_dirty=1
			fi
		fi
		if [ -z "${ARK_ROOT:-}" ] && [ "$pair_usteer_dirty" = "1" ]; then
			[ -x /etc/init.d/usteer ] && /etc/init.d/usteer restart >/dev/null 2>&1 || true
		fi
		if [ -z "${ARK_ROOT:-}" ] && [ "$pair_wifi_dirty" = "1" ]; then
			(
				trap '' HUP
				sleep 1
				wifi reload >/dev/null 2>&1 || true
				[ -x /etc/init.d/usteer ] && /etc/init.d/usteer reload >/dev/null 2>&1 || true
				ark_wifi_publish_usteer_epoch
			) </dev/null >/dev/null 2>&1 &
		fi
		printf '{"ok":true,"token":"%s","expires_in":180,"mobility_domain":"%s"}\n' "$(json_escape "$pair_tok")" "$(json_escape "$pair_md")"
		;;
	wifi-mesh-set)
		state="${2:-0}"; mesh_id="${3:-ark-mesh}"; mesh_key="${4:-}"
		radio5="$(wifi_radio_5g)"; [ -n "$radio5" ] || radio5="$(wifi_radio_2g)"; [ -n "$radio5" ] || radio5="radio0"
		if [ "$state" = "1" ] || [ "$state" = "enable" ]; then
			valid_ssid "$mesh_id" || { echo 'Mesh ID invalido (1 a 32 caracteres sem controle)' >&2; exit 2; }
			if [ -z "$mesh_key" ]; then
				mesh_key="$(uci -q get wireless.extra_mesh_r1.key 2>/dev/null || true)"
			fi
			case "$mesh_key" in
				''|arkmeshkey'123')
					mesh_key="$(tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 24)"
					;;
			esac
			valid_wifi_password "$mesh_key" || { echo 'Chave Mesh WPA3 invalida (8 a 63 caracteres)' >&2; exit 2; }
			uci -q set wireless.extra_mesh_r1=wifi-iface
			uci -q set wireless.extra_mesh_r1.device="$radio5"
			uci -q set wireless.extra_mesh_r1.network='lan'
			uci -q set wireless.extra_mesh_r1.mode='mesh'
			uci -q set wireless.extra_mesh_r1.mesh_id="$mesh_id"
			uci -q set wireless.extra_mesh_r1.encryption='sae'
			uci -q set wireless.extra_mesh_r1.key="$mesh_key"
			uci -q set wireless.extra_mesh_r1.disabled='0'
			uci commit wireless
			wifi_auto_enable_mesh_optimizations
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			wifi_cleanup_mesh_interfaces
			(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	wifi-mesh-cleanup|wifi-cleanup-mesh)
		wifi_cleanup_mesh_interfaces
		(sleep 1; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-mesh-satellite-discover)
		gw="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' | head -n 1)"
		if [ -z "$gw" ]; then
			gw="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
		fi
		[ -n "$gw" ] || gw="192.168.1.1"

		reachable=false
		if ping -c 1 -W 1 "$gw" >/dev/null 2>&1; then
			reachable=true
		fi

		my_lan_ip="$(uci -q get network.lan.ipaddr || printf '192.168.1.1')"
		subnet="${gw%.*}"
		sat_ip="${subnet}.2"
		[ "$sat_ip" != "$gw" ] || sat_ip="${subnet}.3"

		cur_role="$(uci -q get equipe_dashboard.general.role || printf 'master')"

		r2="$(wifi_radio_2g)"
		r5="$(wifi_radio_5g)"
		ssid_2g="" key_2g="" ssid_5g="" key_5g="" mob_domain=""
		for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			dev="$(uci -q get wireless.$iface.device)"
			mode="$(uci -q get wireless.$iface.mode || printf 'ap')"
			net="$(uci -q get wireless.$iface.network)"
			if [ "$mode" = "ap" ] && { [ "$net" = "lan" ] || [ -z "$net" ]; }; then
				if [ "$dev" = "$r2" ] && [ -z "$ssid_2g" ]; then
					ssid_2g="$(uci -q get wireless.$iface.ssid || true)"
					key_2g="$(uci -q get wireless.$iface.key || true)"
				fi
				if [ "$dev" = "$r5" ] && [ -z "$ssid_5g" ]; then
					ssid_5g="$(uci -q get wireless.$iface.ssid || true)"
					key_5g="$(uci -q get wireless.$iface.key || true)"
					mob_domain="$(uci -q get wireless.$iface.mobility_domain || true)"
				fi
			fi
		done

		local_mac="$(cat /sys/class/net/br-lan/address 2>/dev/null || cat /sys/class/net/eth0/address 2>/dev/null || ip link show br-lan 2>/dev/null | awk '/ether/ {print $2}')"
		local_mac="$(printf '%s' "$local_mac" | tr 'a-f' 'A-F')"

		mesh_disabled="$(uci -q get wireless.extra_mesh_r1.disabled || echo '1')"
		cur_mesh_id="$(uci -q get wireless.extra_mesh_r1.mesh_id || echo 'ark-mesh')"
		cur_mesh_key="$(uci -q get wireless.extra_mesh_r1.key 2>/dev/null || true)"
		cur_chan_5g="$(uci -q get wireless.$r5.channel || echo '')"
		cur_chan_2g="$(uci -q get wireless.$r2.channel || echo '')"
		cur_proto="$(uci -q get network.lan.proto || echo 'static')"
		cur_netmask="$(uci -q get network.lan.netmask || echo '255.255.255.0')"
		cur_dns="$(uci -q get network.lan.dns || echo '')"

		cur_backhaul="cable"
		if [ "$mesh_disabled" = "0" ] && [ -n "$cur_mesh_id" ]; then
			cur_backhaul="air"
		fi

		cur_tx_mode="$(uci -q get equipe_dashboard.wifi.txpower_mode || echo '')"
		[ -n "$cur_tx_mode" ] || {
			if [ "$(uci -q get equipe_dashboard.wifi.txpower_balanced)" = "1" ]; then
				cur_tx_mode="balanced"
			else
				cur_tx_mode="balanced"
			fi
		}

		printf '{"ok":true,"gateway":"%s","reachable":%s,"current_lan_ip":"%s","suggested_sat_ip":"%s","local_mac":"%s","current_role":"%s","ssid_2g":"%s","key_2g":"%s","ssid_5g":"%s","key_5g":"%s","mobility_domain":"%s","backhaul":"%s","mesh_id":"%s","mesh_key":"%s","channel_5g":"%s","channel_2g":"%s","ip_mode":"%s","netmask":"%s","dns":"%s","txpower_mode":"%s"}\n' \
			"$(json_escape "$gw")" \
			"$reachable" \
			"$(json_escape "$my_lan_ip")" \
			"$(json_escape "$sat_ip")" \
			"$(json_escape "$local_mac")" \
			"$(json_escape "$cur_role")" \
			"$(json_escape "$ssid_2g")" \
			"$(json_escape "$key_2g")" \
			"$(json_escape "$ssid_5g")" \
			"$(json_escape "$key_5g")" \
			"$(json_escape "$mob_domain")" \
			"$(json_escape "$cur_backhaul")" \
			"$(json_escape "$cur_mesh_id")" \
			"$(json_escape "$cur_mesh_key")" \
			"$(json_escape "$cur_chan_5g")" \
			"$(json_escape "$cur_chan_2g")" \
			"$(json_escape "$cur_proto")" \
			"$(json_escape "$cur_netmask")" \
			"$(json_escape "$cur_dns")" \
			"$(json_escape "$cur_tx_mode")"
		;;
	wifi-mesh-satellite-pull-master)
		master_ip="${2:-}"
		pair_token="${3:-}"
		[ -n "$master_ip" ] || master_ip="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' | head -n 1)"
		[ -n "$master_ip" ] || master_ip="192.168.1.1"
		if ! valid_ipv4 "$master_ip" || printf '%s' "$master_ip" | grep -Eq '^127\.'; then
			printf '{"ok":false,"error":"Endereço IPv4 do Roteador Mestre inválido: %s"}\n' "$(json_escape "$master_ip")"
			exit 2
		fi
		pair_token="$(printf '%s' "$pair_token" | tr -cd 'A-Za-z0-9_-')"
		[ -n "$pair_token" ] || pair_token="$(uci -q get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"

		res=""
		# L4-P0-41 + L5B-P0-304: uclient-fetch aceita --header= (nao -H) e uhttpd so exporta Authorization na whitelist de 16 headers
		if command -v uclient-fetch >/dev/null 2>&1; then
			if [ -n "$pair_token" ]; then
				res="$(uclient-fetch -q -T 2 --header="Authorization: Bearer ${pair_token}" -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			else
				res="$(uclient-fetch -q -T 2 -O - "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			fi
		elif command -v wget >/dev/null 2>&1; then
			if [ -n "$pair_token" ]; then
				res="$(wget -qO- -T 2 --header="Authorization: Bearer ${pair_token}" "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			else
				res="$(wget -qO- -T 2 "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			fi
		elif command -v curl >/dev/null 2>&1; then
			if [ -n "$pair_token" ]; then
				res="$(curl -s -m 2 -H "Authorization: Bearer ${pair_token}" "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			else
				res="$(curl -s -m 2 "http://${master_ip}/cgi-bin/ark-mesh-export" 2>/dev/null || true)"
			fi
		fi

		if printf '%s' "$res" | grep -Eq '"ok"[[:space:]]*:[[:space:]]*true'; then
			mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
			rm -f "${ARK_ROOT:-}/tmp/ark-mesh-import.json" 2>/dev/null || true
			( umask 077; printf '%s\n' "$res" > "${ARK_ROOT:-}/tmp/ark-mesh-import.json" ) 2>/dev/null || true
			printf '%s\n' "$res"
		elif printf '%s' "$res" | grep -q '"Pareamento bloqueado'; then
			printf '%s\n' "$res"
		else
			printf '{"ok":false,"error":"Roteador Mestre em %s não respondeu ou recusou o código de pareamento"}\n' "$(json_escape "$master_ip")"
		fi
		;;
	wifi-mesh-satellite-apply)
		master_ip="${2:-192.168.1.1}"
		ip_mode="${3:-static}"
		sat_ip="${4:-192.168.1.2}"
		enable_wireless_mesh="${5:-0}"
		mesh_id="${6:-ark-mesh}"
		mesh_key="${7:-}"
		ssid_2g="${8:-}"
		key_2g="${9:-}"
		ssid_5g="${10:-}"
		key_5g="${11:-}"
		mobility_domain="${12:-a1b2}"
		sat_netmask="${13:-255.255.255.0}"
		sat_dns="${14:-}"
		target_channel_5g="${15:-}"
		target_channel_2g="${16:-}"
		tx_power_mode="${17:-balanced}"
		enc_2g="${18:-}"
		enc_5g="${19:-}"
		pmf_2g="${20:-}"
		pmf_5g="${21:-}"
		sync_all_lan="${22:-0}"

		valid_ipv4 "$master_ip" || { echo 'IP do mestre invalido' >&2; exit 2; }
		case "$ip_mode" in static|dhcp) ;; *) echo 'Modo de IP invalido' >&2; exit 2 ;; esac
		if [ "$ip_mode" = "static" ] || [ -n "$sat_ip" ]; then
			valid_ipv4 "$sat_ip" || { echo 'IP do satelite invalido' >&2; exit 2; }
		fi
		case "$enable_wireless_mesh" in 0|1) ;; *) echo 'Estado de mesh sem fio invalido' >&2; exit 2 ;; esac
		[ -z "$mesh_id" ] || valid_plain "$mesh_id" 32 || { echo 'Mesh ID invalido' >&2; exit 2; }
		if [ "$enable_wireless_mesh" = "1" ]; then
			valid_wifi_password "$mesh_key" || { echo 'Chave mesh invalida (8-63 caracteres)' >&2; exit 2; }
		elif [ -n "$mesh_key" ]; then
			valid_plain "$mesh_key" 63 || { echo 'Chave mesh invalida' >&2; exit 2; }
		fi
		[ -z "$ssid_2g" ] || valid_ssid "$ssid_2g" || { echo 'SSID 2.4G invalido' >&2; exit 2; }
		[ -z "$key_2g" ] || valid_wifi_password "$key_2g" || { echo 'Senha Wi-Fi 2.4G invalida' >&2; exit 2; }
		[ -z "$ssid_5g" ] || valid_ssid "$ssid_5g" || { echo 'SSID 5G invalido' >&2; exit 2; }
		[ -z "$key_5g" ] || valid_wifi_password "$key_5g" || { echo 'Senha Wi-Fi 5G invalida' >&2; exit 2; }
		printf '%s' "$mobility_domain" | grep -Eq '^[0-9A-Fa-f]{4}$' || { echo 'Dominio de mobilidade invalido' >&2; exit 2; }
		[ -z "$sat_netmask" ] || valid_ipv4 "$sat_netmask" || { echo 'Mascara de rede invalida' >&2; exit 2; }
		case "$target_channel_5g" in ''|0|auto) ;; *) valid_uint_range "$target_channel_5g" 1 233 || { echo 'Canal 5G invalido' >&2; exit 2; } ;; esac
		case "$target_channel_2g" in ''|0|auto) ;; *) valid_uint_range "$target_channel_2g" 1 14 || { echo 'Canal 2.4G invalido' >&2; exit 2; } ;; esac
		case "$tx_power_mode" in low|quarto|fundo|max|alta|full|balanced) ;; *) echo 'Modo de potencia TX invalido' >&2; exit 2 ;; esac
		case "$enc_2g" in ''|none|psk|psk2|psk2+ccmp|psk-mixed|sae|sae-mixed|owe) ;; *) echo 'Criptografia 2.4G invalida' >&2; exit 2 ;; esac
		case "$enc_5g" in ''|none|psk|psk2|psk2+ccmp|psk-mixed|sae|sae-mixed|owe) ;; *) echo 'Criptografia 5G invalida' >&2; exit 2 ;; esac
		case "$pmf_2g" in ''|0|1|2) ;; *) echo 'PMF 2.4G invalido' >&2; exit 2 ;; esac
		case "$pmf_5g" in ''|0|1|2) ;; *) echo 'PMF 5G invalido' >&2; exit 2 ;; esac
		case "$sync_all_lan" in ''|0|1) ;; *) echo 'Flag sync_all_lan invalida' >&2; exit 2 ;; esac
		validated_sat_dns=""
		if [ -n "$sat_dns" ]; then
			valid_plain "$sat_dns" 128 || { echo 'DNS do satelite invalido' >&2; exit 2; }
			_old_ifs="$IFS"
			IFS=', '
			set -f
			for d in $sat_dns; do
				[ -n "$d" ] || continue
				if ! valid_ip "$d"; then
					set +f
					IFS="$_old_ifs"
					echo "DNS do satelite invalido: $d" >&2
					exit 2
				fi
				validated_sat_dns="${validated_sat_dns}${validated_sat_dns:+ }$d"
			done
			set +f
			IFS="$_old_ifs"
		fi

		# 0. Snapshot de segurança do estado original de rede antes da conversão
		cur_proto="$(uci -q get network.lan.proto || echo static)"
		cur_ipaddr="$(uci -q get network.lan.ipaddr || true)"
		cur_netmask="$(uci -q get network.lan.netmask || echo 255.255.255.0)"
		cur_gateway="$(uci -q get network.lan.gateway || true)"
		cur_dns="$(uci -q get network.lan.dns || true)"
		cur_dhcp_ignore="$(uci -q get dhcp.lan.ignore || echo 0)"
		cur_dhcp_ra="$(uci -q get dhcp.lan.ra || true)"
		cur_dhcpv6="$(uci -q get dhcp.lan.dhcpv6 || true)"

		mkdir -p "${ARK_ROOT:-}/etc/config"
		[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard"
		uci -q set equipe_dashboard.mesh=mesh
		[ -n "$cur_ipaddr" ] && [ -z "$(uci -q get equipe_dashboard.mesh.saved_lan_ipaddr)" ] && uci -q set "equipe_dashboard.mesh.saved_lan_ipaddr=$cur_ipaddr"
		[ -n "$cur_netmask" ] && [ -z "$(uci -q get equipe_dashboard.mesh.saved_lan_netmask)" ] && uci -q set "equipe_dashboard.mesh.saved_lan_netmask=$cur_netmask"
		[ -n "$cur_proto" ] && [ -z "$(uci -q get equipe_dashboard.mesh.saved_lan_proto)" ] && uci -q set "equipe_dashboard.mesh.saved_lan_proto=$cur_proto"
		[ -n "$cur_gateway" ] && [ -z "$(uci -q get equipe_dashboard.mesh.saved_lan_gateway)" ] && uci -q set "equipe_dashboard.mesh.saved_lan_gateway=$cur_gateway"
		[ -n "$cur_dns" ] && [ -z "$(uci -q get equipe_dashboard.mesh.saved_lan_dns)" ] && uci -q set "equipe_dashboard.mesh.saved_lan_dns=$cur_dns"
		# L4-P0-44: preservar snapshots saved_dhcp_* sem sobrescrever em reaplicacao
		[ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcp_ignore)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcp_ignore=${cur_dhcp_ignore:-__unset__}"
		[ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcp_ra)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcp_ra=${cur_dhcp_ra:-__unset__}"
		[ -z "$(uci -q get equipe_dashboard.mesh.saved_dhcpv6)" ] && uci -q set "equipe_dashboard.mesh.saved_dhcpv6=${cur_dhcpv6:-__unset__}"
		uci commit equipe_dashboard

		# 1. Desativa DHCP Server local (evita conflito e NAT duplo)
		uci -q set dhcp.lan.ignore='1'
		uci -q set dhcp.lan.ra='disabled'
		uci -q set dhcp.lan.dhcpv6='disabled'
		uci commit dhcp

		# 2. Configura IP da interface LAN
		if [ "$ip_mode" = "dhcp" ]; then
			uci -q set network.lan.proto='dhcp'
			uci -q delete network.lan.ipaddr
			uci -q delete network.lan.netmask
			uci -q delete network.lan.gateway
			uci -q delete network.lan.dns
		else
			uci -q set network.lan.proto='static'
			uci -q set network.lan.ipaddr="$sat_ip"
			uci -q set network.lan.netmask="${sat_netmask:-255.255.255.0}"
			uci -q set network.lan.gateway="$master_ip"
			uci -q delete network.lan.dns
			if [ -n "$validated_sat_dns" ]; then
				set -f
				for d in $validated_sat_dns; do
					[ -n "$d" ] && uci -q add_list network.lan.dns="$d"
				done
				set +f
			else
				uci -q add_list network.lan.dns="$master_ip"
				uci -q add_list network.lan.dns='1.1.1.1'
			fi
		fi

		# 3. Transforma porta WAN em porta LAN (Bridge Ethernet)
		wan_dev="$(uci -q get network.wan.device || true)"
		if [ -n "$wan_dev" ]; then
			uci -q set network.wan.disabled='1'
			for s in $(uci -q show network | grep -E "=device$" | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get network.$s.name)" = "br-lan" ]; then
					if ! uci -q get "network.$s.ports" | grep -qw "$wan_dev"; then
						uci -q add_list "network.$s.ports=$wan_dev"
					fi
					break
				fi
			done
		fi
		uci commit network

		# 4. Sincroniza redes Wi-Fi (SSIDs, criptografia fiel, PMF, baixa latencia e Roaming 802.11k/v/r)
		r2="$(wifi_radio_2g)"
		r5="$(wifi_radio_5g)"
		r6="$(wifi_radio_6g)"
		[ -n "$r2" ] || r2="radio0"
		[ -n "$r5" ] || r5="radio1"
		uci -q set "equipe_dashboard.mesh=mesh"
		uci -q set "equipe_dashboard.mesh.multi_ap=1"
		uci -q set "equipe_dashboard.mesh.mobility_domain=${mobility_domain:-a1b2}"
		uci commit equipe_dashboard 2>/dev/null || true

		import_file="${ARK_ROOT:-}/tmp/ark-mesh-import.json"
		cloned_multi=0
		if [ "$sync_all_lan" = "1" ] && [ -s "$import_file" ]; then
			parsed_lan="$(_ark_sat_parse_lan_ssids "$import_file" || true)"
			if [ -n "$parsed_lan" ]; then
				# Remove secoes antigas de clonagem e desativa extras LAN residuais (ex.: SSIDs de teste antigos)
				for old_if in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
					case "$old_if" in
						ark_clone_*) uci -q delete "wireless.$old_if" ;;
						default_radio0|default_radio1|default_radio2|*guest*|extra_mesh_*) ;;
						*)
							old_net="$(uci -q get "wireless.$old_if.network" || echo 'lan')"
							old_mode="$(uci -q get "wireless.$old_if.mode" || echo 'ap')"
							if [ "$old_mode" = "ap" ] && { [ "$old_net" = "lan" ] || [ -z "$old_net" ]; }; then
								uci -q set "wireless.$old_if.disabled=1"
							fi
							;;
					esac
				done
				c2=0; c5=0; c6=0
				old_ifs_sat="$IFS"
				while IFS="$(printf '\037')" read -r p_band p_ssid p_key p_enc p_pmf p_iso p_md; do
					[ -n "$p_band" ] && [ -n "$p_ssid" ] || continue
					valid_ssid "$p_ssid" || continue
					[ -z "$p_key" ] || valid_wifi_password "$p_key" || continue
					case "$p_enc" in ''|none|psk|psk2|psk2+ccmp|psk-mixed|sae|sae-mixed|owe) ;; *) p_enc="psk2" ;; esac
					case "$p_pmf" in ''|0|1|2) ;; *) p_pmf="" ;; esac
					case "$p_iso" in ''|0|1) ;; *) p_iso="0" ;; esac
					eff_md="${mobility_domain:-${p_md:-a1b2}}"
					if [ "$p_band" = "2g" ] && [ -n "$r2" ]; then
						c2=$((c2 + 1))
						t_sec="default_radio0"
						[ "$c2" -gt 1 ] && t_sec="ark_clone_2g_${c2}"
						if [ "$c2" -eq 1 ]; then
							[ -n "$ssid_2g" ] && p_ssid="$ssid_2g"
							[ -n "$key_2g" ] && p_key="$key_2g"
							[ -n "$enc_2g" ] && p_enc="$enc_2g"
							[ -n "$pmf_2g" ] && p_pmf="$pmf_2g"
						fi
						_ark_sat_apply_ap_iface "$t_sec" "$r2" "2g" "$p_ssid" "$p_key" "$p_enc" "$p_pmf" "$p_iso" "$eff_md" "$enable_wireless_mesh"
						cloned_multi=1
					elif [ "$p_band" = "5g" ] && [ -n "$r5" ]; then
						c5=$((c5 + 1))
						t_sec="default_radio1"
						[ "$c5" -gt 1 ] && t_sec="ark_clone_5g_${c5}"
						if [ "$c5" -eq 1 ]; then
							[ -n "$ssid_5g" ] && p_ssid="$ssid_5g"
							[ -n "$key_5g" ] && p_key="$key_5g"
							[ -n "$enc_5g" ] && p_enc="$enc_5g"
							[ -n "$pmf_5g" ] && p_pmf="$pmf_5g"
						fi
						_ark_sat_apply_ap_iface "$t_sec" "$r5" "5g" "$p_ssid" "$p_key" "$p_enc" "$p_pmf" "$p_iso" "$eff_md" "$enable_wireless_mesh"
						cloned_multi=1
					elif [ "$p_band" = "6g" ] && [ -n "$r6" ]; then
						c6=$((c6 + 1))
						t_sec="default_radio2"
						[ "$c6" -gt 1 ] && t_sec="ark_clone_6g_${c6}"
						_ark_sat_apply_ap_iface "$t_sec" "$r6" "6g" "$p_ssid" "$p_key" "$p_enc" "$p_pmf" "$p_iso" "$eff_md" "$enable_wireless_mesh"
						cloned_multi=1
					fi
				done <<EOF
$parsed_lan
EOF
				IFS="$old_ifs_sat"
			fi
		fi
		rm -f "$import_file" 2>/dev/null || true

		if [ "$cloned_multi" = "0" ]; then
			if [ -n "$ssid_2g" ]; then
				found_2g=0
				for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
					dev="$(uci -q get wireless.$iface.device)"
					mode="$(uci -q get wireless.$iface.mode || printf 'ap')"
					net="$(uci -q get wireless.$iface.network)"
					if [ "$mode" = "ap" ] && { [ "$net" = "lan" ] || [ -z "$net" ]; } && [ "$dev" = "$r2" ]; then
						_ark_sat_apply_ap_iface "$iface" "$r2" "2g" "$ssid_2g" "$key_2g" "$enc_2g" "$pmf_2g" "" "${mobility_domain:-a1b2}" "$enable_wireless_mesh"
						found_2g=1
					fi
				done
				[ "$found_2g" = "0" ] && _ark_sat_apply_ap_iface "default_radio0" "$r2" "2g" "$ssid_2g" "$key_2g" "$enc_2g" "$pmf_2g" "" "${mobility_domain:-a1b2}" "$enable_wireless_mesh"
			fi

			if [ -n "$ssid_5g" ]; then
				found_5g=0
				for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
					dev="$(uci -q get wireless.$iface.device)"
					mode="$(uci -q get wireless.$iface.mode || printf 'ap')"
					net="$(uci -q get wireless.$iface.network)"
					if [ "$mode" = "ap" ] && { [ "$net" = "lan" ] || [ -z "$net" ]; } && [ "$dev" = "$r5" ]; then
						_ark_sat_apply_ap_iface "$iface" "$r5" "5g" "$ssid_5g" "$key_5g" "$enc_5g" "$pmf_5g" "" "${mobility_domain:-a1b2}" "$enable_wireless_mesh"
						found_5g=1
					fi
				done
				[ "$found_5g" = "0" ] && _ark_sat_apply_ap_iface "default_radio1" "$r5" "5g" "$ssid_5g" "$key_5g" "$enc_5g" "$pmf_5g" "" "${mobility_domain:-a1b2}" "$enable_wireless_mesh"
			fi
		fi

		# 4.1 Sintoniza canais e larguras seguras (no cabo: canal nao-sobreposto + HE80 em 149-165 e HE20 no 2.4G)
		if [ -n "$target_channel_5g" ] && [ "$target_channel_5g" != "0" ] && [ "$target_channel_5g" != "auto" ]; then
			[ -n "$r5" ] && uci -q set "wireless.$r5.channel=$target_channel_5g"
			if [ "$enable_wireless_mesh" != "1" ]; then
				case "$target_channel_5g" in
					149|153|157|161|165)
						cur_ht5="$(uci -q get "wireless.$r5.htmode" || echo 'HE80')"
						case "$cur_ht5" in
							EHT160|HE160) uci -q set "wireless.$r5.htmode=HE80" ;;
							VHT160) uci -q set "wireless.$r5.htmode=VHT80" ;;
						esac
						;;
				esac
			fi
		fi
		if [ -n "$target_channel_2g" ] && [ "$target_channel_2g" != "0" ] && [ "$target_channel_2g" != "auto" ]; then
			[ -n "$r2" ] && uci -q set "wireless.$r2.channel=$target_channel_2g"
			cur_ht2="$(uci -q get "wireless.$r2.htmode" || echo 'HE20')"
			case "$cur_ht2" in
				HE40*) uci -q set "wireless.$r2.htmode=HE20" ;;
				HT40*) uci -q set "wireless.$r2.htmode=HT20" ;;
			esac
		fi

		# 4.2 Ajusta potência de transmissão das antenas (Anti-Sobreposição / Fundo da Casa)
		case "$tx_power_mode" in
			low|quarto|fundo)
				# Baixa potência: ideal para cobrir cômodo isolado ou fundo da casa sem vazar para a sala
				[ -n "$r2" ] && uci -q set "wireless.$r2.txpower=12"
				[ -n "$r5" ] && uci -q set "wireless.$r5.txpower=14"
				[ -n "$r6" ] && uci -q set "wireless.$r6.txpower=15"
				uci -q set equipe_dashboard.wifi.txpower_mode="low"
				uci -q set equipe_dashboard.wifi.txpower_balanced="0"
				;;
			max|alta|full)
				# Máxima potência: alcance irrestrito das antenas
				[ -n "$r2" ] && uci -q delete "wireless.$r2.txpower"
				[ -n "$r5" ] && uci -q delete "wireless.$r5.txpower"
				[ -n "$r6" ] && uci -q delete "wireless.$r6.txpower"
				uci -q set equipe_dashboard.wifi.txpower_mode="max"
				uci -q set equipe_dashboard.wifi.txpower_balanced="0"
				;;
			balanced|*)
				# Balanceada: 2.4 GHz moderado (17 dBm) e 5 GHz forte (24 dBm) — incentiva 5G sem perder alcance longe do mestre
				[ -n "$r2" ] && uci -q set "wireless.$r2.txpower=17"
				[ -n "$r5" ] && uci -q set "wireless.$r5.txpower=24"
				[ -n "$r6" ] && uci -q set "wireless.$r6.txpower=24"
				uci -q set equipe_dashboard.wifi.txpower_mode="balanced"
				uci -q set equipe_dashboard.wifi.txpower_balanced="1"
				;;
		esac

		# 5. Enlace Mesh sem fio 802.11s (se selecionado)
		if [ "$enable_wireless_mesh" = "1" ]; then
			mesh_radio="$r5"
			[ -n "$mesh_radio" ] || mesh_radio="$r2"
			[ -n "$mesh_radio" ] || mesh_radio="radio0"
			uci -q set wireless.extra_mesh_r1=wifi-iface
			uci -q set wireless.extra_mesh_r1.device="$mesh_radio"
			uci -q set wireless.extra_mesh_r1.network='lan'
			uci -q set wireless.extra_mesh_r1.mode='mesh'
			uci -q set wireless.extra_mesh_r1.mesh_id="$mesh_id"
			uci -q set wireless.extra_mesh_r1.encryption='sae'
			uci -q set wireless.extra_mesh_r1.key="$mesh_key"
			uci -q set wireless.extra_mesh_r1.disabled='0'
		else
			uci -q delete wireless.extra_mesh_r1
		fi
		uci commit wireless

		# 6. Registra papel de roteador secundario e define hostname descritivo
		local_mac="$(cat /sys/class/net/br-lan/address 2>/dev/null || cat /sys/class/net/eth0/address 2>/dev/null || ip link show br-lan 2>/dev/null | awk '/ether/ {print $2}')"
		local_mac="$(printf '%s' "$local_mac" | tr 'a-f' 'A-F')"
		clean_mac="$(printf '%s' "$local_mac" | tr -d ':')"
		mac_suffix="$(printf '%s' "$clean_mac" | tail -c 4)"
		sec_name="ARK-Secundario-${mac_suffix:-01}"
		uci -q set system.@system[0].hostname="$sec_name"
		uci commit system

		uci -q set equipe_dashboard.main=settings
		uci -q set equipe_dashboard.main.network_mode='ap'
		uci -q set equipe_dashboard.general=general
		uci -q set equipe_dashboard.general.role='secondary'
		uci -q set equipe_dashboard.general.master_ip="$master_ip"
		uci -q set equipe_dashboard.mesh=mesh
		uci -q set equipe_dashboard.mesh.multi_ap='1'
		uci commit equipe_dashboard
		wifi_auto_enable_mesh_optimizations
		# Acopla bridger (se instalado em MediaTek AP) e garante limpeza da blacklist wan
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/hw-tune.sh" 2>/dev/null || true
		command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true

		# 7. Reinicia serviços de rede, hardware-tune (split IRQ AP), bridger e wifi em segundo plano
		if [ -z "${ARK_ROOT:-}" ]; then
			(
				trap '' HUP
				sleep 2
				/etc/init.d/network restart
				sleep 2
				for ap_svc in dnsmasq odhcpd mwan3; do
					[ -x "/etc/init.d/$ap_svc" ] && {
						"/etc/init.d/$ap_svc" stop >/dev/null 2>&1 || true
						"/etc/init.d/$ap_svc" disable >/dev/null 2>&1 || true
					}
				done
				wifi reload
				[ -x /etc/init.d/usteer ] && /etc/init.d/usteer restart >/dev/null 2>&1 || true
				ark_wifi_publish_usteer_epoch
				if [ -x /etc/init.d/ark-roam-rebind ] && \
				   [ "$(uci -q get equipe_dashboard.wifi.iot_rebind_enabled 2>/dev/null || echo '1')" != "0" ] && \
				   [ "$(uci -q get equipe_dashboard.roam_rebind.user_disabled 2>/dev/null || echo '0')" != "1" ]; then
					/etc/init.d/ark-roam-rebind enable >/dev/null 2>&1 || true
					/etc/init.d/ark-roam-rebind restart >/dev/null 2>&1 || true
				fi
				if [ -x /etc/init.d/bridger ] && [ "$(uci -q get equipe_dashboard.bridger.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
					/etc/init.d/bridger enable >/dev/null 2>&1 || true
					/etc/init.d/bridger restart >/dev/null 2>&1 || true
				fi
				[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
				ark_invalidate_caches >/dev/null 2>&1 || true
			) </dev/null >/dev/null 2>&1 &
		fi

		printf '{"ok":true,"new_ip":"%s","ip_mode":"%s"}\n' "$(json_escape "$sat_ip")" "$(json_escape "$ip_mode")"
		;;
	wifi-mesh-satellite-revert)
		# 1. Restaura DHCP local com base no snapshot prévio
		saved_ignore="$(uci -q get equipe_dashboard.mesh.saved_dhcp_ignore || true)"
		if [ "$saved_ignore" = "1" ]; then
			uci -q set dhcp.lan.ignore='1'
		else
			uci -q delete dhcp.lan.ignore
		fi
		saved_ra="$(uci -q get equipe_dashboard.mesh.saved_dhcp_ra || true)"
		if [ "$saved_ra" = "__unset__" ]; then
			uci -q delete dhcp.lan.ra
		elif [ -n "$saved_ra" ]; then
			uci -q set "dhcp.lan.ra=$saved_ra"
		elif [ "$(uci -q get equipe_dashboard.ipv6.mode)" != "ipv4_only" ]; then
			uci -q set dhcp.lan.ra='server'
		else
			uci -q delete dhcp.lan.ra
		fi
		saved_v6="$(uci -q get equipe_dashboard.mesh.saved_dhcpv6 || true)"
		if [ "$saved_v6" = "__unset__" ]; then
			uci -q delete dhcp.lan.dhcpv6
		elif [ -n "$saved_v6" ]; then
			uci -q set "dhcp.lan.dhcpv6=$saved_v6"
		elif [ "$(uci -q get equipe_dashboard.ipv6.mode)" != "ipv4_only" ]; then
			uci -q set dhcp.lan.dhcpv6='server'
		else
			uci -q delete dhcp.lan.dhcpv6
		fi
		uci commit dhcp

		# 2. Restaura IP e máscara da LAN do snapshot; se clean slate, usa perfil do roteador
		target_proto="$(uci -q get equipe_dashboard.mesh.saved_lan_proto || echo 'static')"
		target_ip="$(uci -q get equipe_dashboard.mesh.saved_lan_ipaddr || true)"
		target_mask="$(uci -q get equipe_dashboard.mesh.saved_lan_netmask || echo '255.255.255.0')"
		saved_gw="$(uci -q get equipe_dashboard.mesh.saved_lan_gateway || true)"
		saved_dns="$(uci -q get equipe_dashboard.mesh.saved_lan_dns || true)"

		if [ "$target_proto" = "static" ] && [ -z "$target_ip" ]; then
			# L4-P0-45: Clean slate inteligente — ler /rom/etc/config/network em formato UCI real (nunca awk '/\.lan\.ipaddr=/')
			target_ip="$(uci -q get equipe_dashboard.general.default_lan_ip || true)"
			if [ -z "$target_ip" ]; then
				rom_net="${ARK_ROOT:-}/rom/etc/config/network"
				if [ -f "$rom_net" ]; then
					target_ip="$(uci -c "${ARK_ROOT:-}/rom/etc/config" -q get network.lan.ipaddr 2>/dev/null || true)"
					if [ -z "$target_ip" ]; then
						target_ip="$(awk '
							/^[[:space:]]*config[[:space:]]+interface[[:space:]]+/ {
								in_lan = ($3 == "\047lan\047" || $3 == "\"lan\"" || $3 == "lan")
								next
							}
							/^[[:space:]]*config[[:space:]]+/ { in_lan = 0; next }
							in_lan && /^[[:space:]]*option[[:space:]]+ipaddr[[:space:]]+/ {
								v = $3
								gsub(/^[\047"]|[\047"]$/, "", v)
								print v
								exit
							}
						' "$rom_net" 2>/dev/null || true)"
					fi
				fi
			fi
			valid_ipv4 "$target_ip" || target_ip='192.168.73.1'
		fi

		uci -q set "network.lan.proto=$target_proto"
		if [ "$target_proto" = "static" ]; then
			uci -q set "network.lan.ipaddr=$target_ip"
			uci -q set "network.lan.netmask=$target_mask"
		else
			# L4-P0-45: nunca gravar ipaddr/netmask quando proto=dhcp
			uci -q delete network.lan.ipaddr
			uci -q delete network.lan.netmask
		fi
		if [ -n "$saved_gw" ]; then
			uci -q set "network.lan.gateway=$saved_gw"
		else
			uci -q delete network.lan.gateway
		fi
		uci -q delete network.lan.dns
		if [ -n "$saved_dns" ]; then
			# L4-P0-45: restaurar lista network.lan.dns via uci add_list preservando multiplos DNS
			set -f
			for d in $saved_dns; do
				[ -n "$d" ] && valid_ip "$d" && uci -q add_list "network.lan.dns=$d"
			done
			set +f
		fi
		uci -q delete network.wan.disabled
		wan_dev="$(uci -q get network.wan.device || true)"
		if [ -n "$wan_dev" ]; then
			for s in $(uci -q show network | grep -E "=device$" | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get "network.$s.name")" = "br-lan" ]; then
					uci -q del_list "network.$s.ports=$wan_dev"
					break
				fi
			done
		fi
		uci commit network

		wifi_cleanup_mesh_interfaces
		for cl_if in $(uci -q show wireless 2>/dev/null | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			case "$cl_if" in
				ark_clone_*) uci -q delete "wireless.$cl_if" ;;
			esac
		done
		uci commit wireless 2>/dev/null || true

		uci -q set equipe_dashboard.main=settings
		uci -q set equipe_dashboard.main.network_mode='router'
		uci -q set equipe_dashboard.general.role='master'
		uci -q delete equipe_dashboard.general.master_ip
		uci -q delete equipe_dashboard.mesh
		uci commit equipe_dashboard

		if [ -z "${ARK_ROOT:-}" ]; then
			(
				sleep 2
				for rt_svc in dnsmasq odhcpd; do
					[ -x "/etc/init.d/$rt_svc" ] && {
						"/etc/init.d/$rt_svc" enable >/dev/null 2>&1 || true
						"/etc/init.d/$rt_svc" restart >/dev/null 2>&1 || true
					}
				done
				/etc/init.d/network restart
				[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
				ark_invalidate_caches
			) </dev/null >/dev/null 2>&1 &
		fi

		echo ok
		;;
	wifi-wifi6-status)
		iw_cache="${ARK_ROOT:-}/tmp/ark-iw-info.cache"
		[ -s "$iw_cache" ] || iw list 2>/dev/null > "$iw_cache" || true
		sup_ax=0; sup_be=0; sup_6g=0
		grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null && sup_ax=1
		grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes' "$iw_cache" 2>/dev/null && sup_be=1
		grep -qE 'Band 4:|Band 6GHz|/6GHz|5955 MHz' "$iw_cache" 2>/dev/null && sup_6g=1
		
		is_sup=0
		[ "$sup_ax" = 1 ] || [ "$sup_be" = 1 ] && is_sup=1
		
		accel_en=0
		[ "$(uci -q get equipe_dashboard.wifi.wifi6_accel)" = "1" ] && accel_en=1
		if [ "$accel_en" = 0 ]; then
			for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
				if [ "$(uci -q get wireless.$r.he_bss_color_enabled)" = "1" ] || [ "$(uci -q get wireless.$r.he_su_beamformer)" = "1" ] || [ "$(uci -q get wireless.$r.bss_color)" = "auto" ]; then
					accel_en=1
					break
				fi
			done
		fi
		bss_col=0; twt_val=0; spr_val=0; su_bf=0; atf_val=0; pmf_val=0
		for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
			if [ "$(uci -q get wireless.$r.he_bss_color_enabled)" = "1" ] || [ -n "$(uci -q get wireless.$r.he_bss_color)" ]; then
				bss_col=1
			fi
			if [ "$(uci -q get wireless.$r.he_twt_required)" = "1" ] || [ "$(uci -q get wireless.$r.he_twt_responder)" = "1" ] || [ "$(uci -q get wireless.$r.twt_responder)" = "1" ]; then
				twt_val=1
			fi
			spr_raw="$(uci -q get wireless.$r.he_spr_sr_control 2>/dev/null || echo '')"
			case "$spr_raw" in
				''|*[!0-9]*) ;;
				*) [ $((spr_raw & 3)) -ne 3 ] && spr_val=1 ;;
			esac
			[ "$(uci -q get wireless.$r.he_su_beamformer)" = "1" ] && su_bf=1
		done
		if ls /var/run/hostapd-phy*.conf >/dev/null 2>&1; then
			grep -q "^he_bss_color=" /var/run/hostapd-phy*.conf 2>/dev/null && bss_col=1 || bss_col=0
			spr_val=0
			for spr_raw in $(sed -n 's/^he_spr_sr_control=\([0-9][0-9]*\).*/\1/p' /var/run/hostapd-phy*.conf 2>/dev/null); do
				[ $((spr_raw & 3)) -ne 3 ] && spr_val=1
			done
			grep -q "^he_su_beamformer=1" /var/run/hostapd-phy*.conf 2>/dev/null && su_bf=1 || su_bf=0
			grep -qE "^he_twt_required=1|^he_twt_responder=1|^twt_responder=1" /var/run/hostapd-phy*.conf 2>/dev/null && twt_val=1 || twt_val=0
		fi
		for phy in /sys/kernel/debug/ieee80211/phy*; do
			[ -r "$phy/airtime_flags" ] || continue
			atf_raw="$(cat "$phy/airtime_flags" 2>/dev/null || true)"
			if [ -n "$atf_raw" ] && [ "$atf_raw" != "0" ] && [ "$(cat "$phy/aql_enable" 2>/dev/null)" = "1" ]; then
				atf_val=1
			fi
		done
		for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
			# L4-P0-50: considerar ieee80211w=1 (opcional) OU 2 (obrigatorio em WPA3-SAE/OWE) como pmf=true
			pmf_raw="$(uci -q get "wireless.$iface.ieee80211w" 2>/dev/null || echo 0)"
			if [ "$pmf_raw" = "1" ] || [ "$pmf_raw" = "2" ]; then
				pmf_val=1
			fi
		done
		printf '{"supported":%s,"enabled":%s,"is_wifi7":%s,"has_6g":%s,"bss_color":%s,"spatial_reuse":%s,"su_beamformer":%s,"airtime_fairness":%s,"twt":%s,"pmf":%s}\n' \
			"$([ "$is_sup" = 1 ] && echo true || echo false)" \
			"$([ "$is_sup" = 1 ] && [ "$accel_en" = 1 ] && echo true || echo false)" \
			"$([ "$sup_be" = 1 ] && echo true || echo false)" \
			"$([ "$sup_6g" = 1 ] && echo true || echo false)" \
			"$([ "$bss_col" = 1 ] && echo true || echo false)" \
			"$([ "$spr_val" = 1 ] && echo true || echo false)" \
			"$([ "$su_bf" = 1 ] && echo true || echo false)" \
			"$([ "$atf_val" = 1 ] && echo true || echo false)" \
			"$([ "$twt_val" = 1 ] && echo true || echo false)" \
			"$([ "$pmf_val" = 1 ] && echo true || echo false)"
		;;
	wifi-wifi6-toggle)
		iw_cache="${ARK_ROOT:-}/tmp/ark-iw-info.cache"
		[ -s "$iw_cache" ] || iw list 2>/dev/null > "$iw_cache" || true
		sup_ax=0; sup_be=0
		grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null && sup_ax=1
		grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes' "$iw_cache" 2>/dev/null && sup_be=1
		if [ "$sup_ax" != 1 ] && [ "$sup_be" != 1 ]; then
			echo 'Hardware não suporta Wi-Fi 6 ou Wi-Fi 7' >&2
			exit 2
		fi
		state="${2:-1}"
		if [ "$state" = "1" ] || [ "$state" = "on" ] || [ "$state" = "enable" ]; then
			radio2="$(wifi_radio_2g)"
			radio5="$(wifi_radio_5g)"
			if [ -n "$radio2" ]; then
				uci -q set "wireless.$radio2.vendor_vht=1"
				if [ -n "$radio5" ] && [ "$radio5" != "$radio2" ]; then
					cur_tx2="$(uci -q get "wireless.$radio2.txpower" || true)"
					if [ -z "$cur_tx2" ] || [ "$cur_tx2" -gt 20 ] 2>/dev/null; then
						uci -q set "wireless.$radio2.txpower=16"
					fi
				fi
			fi
			for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
				# Remove chaves legadas nao reconhecidas pelo hostapd.uc / mac80211.sh
				uci -q delete "wireless.$r.bss_color" 2>/dev/null || true
				uci -q delete "wireless.$r.he_spatial_reuse" 2>/dev/null || true
				uci -q delete "wireless.$r.twt_responder" 2>/dev/null || true
				uci -q delete "wireless.$r.he_ul_mumimo" 2>/dev/null || true
				uci -q delete "wireless.$r.he_ul_ofdma" 2>/dev/null || true
				uci -q delete "wireless.$r.he_puncturing" 2>/dev/null || true
				uci -q delete "wireless.$r.eht_puncturing" 2>/dev/null || true
				uci -q delete "wireless.$r.airtime_mode" 2>/dev/null || true
				uci -q delete "wireless.$r.airtime_fairness" 2>/dev/null || true
				# Chaves oficiais do schema OpenWrt (wireless.wifi-device.json / hostapd.uc)
				uci -q set "wireless.$r.he_bss_color_enabled=1"
				uci -q set "wireless.$r.he_bss_color=128"
				uci -q set "wireless.$r.he_spr_sr_control=3"
				uci -q set "wireless.$r.he_spr_psr_enabled=0"
				uci -q set "wireless.$r.he_twt_required=0"
				uci -q set "wireless.$r.he_twt_responder=0"
				uci -q set "wireless.$r.he_su_beamformer=1"
				uci -q set "wireless.$r.he_su_beamformee=1"
				uci -q set "wireless.$r.he_mu_beamformer=0"
				uci -q set "wireless.$r.mu_beamformer=0"
				if [ "$sup_be" = 1 ]; then
					uci -q set "wireless.$r.eht_puncturing=1"
				fi
			done
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				mode="$(uci -q get wireless.$iface.mode || echo ap)"
				[ "$mode" = "ap" ] || continue
				enc="$(uci -q get wireless.$iface.encryption || echo '')"
				# PMF adaptativo (opcional para WPA2/sae-mixed, obrigatório ieee80211w=2 para WPA3 sae/owe puro)
				case "$enc" in
					sae|owe) uci -q set "wireless.$iface.ieee80211w=2" ;;
					*) uci -q set "wireless.$iface.ieee80211w=1" ;;
				esac
				uci -q set "wireless.$iface.disassoc_low_ack=0"
				_wifi_save_and_set_rekey "$iface"
				uci -q set "wireless.$iface.skip_inactivity_poll=0"
				uci -q set "wireless.$iface.max_inactivity=600"
				uci -q set "wireless.$iface.iw_qos_map_set=0,0,8,1,48,0,56,0,2,16,1,1,255,255,18,22,24,38,40,40,44,46,255,255"
				[ "$(uci -q get "wireless.$iface.encryption" 2>/dev/null || echo '')" != "none" ] && \
					[ "$(uci -q get "wireless.$iface.network" 2>/dev/null || echo lan)" = "lan" ] && \
					uci -q set "wireless.$iface.auth_cache=1"
			done
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			uci -q set equipe_dashboard.wifi.wifi6_accel=1
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			for phy in /sys/kernel/debug/ieee80211/phy*; do
				[ -w "$phy/aql_enable" ] && echo 1 > "$phy/aql_enable" 2>/dev/null || true
				[ -w "$phy/airtime_flags" ] && echo 3 > "$phy/airtime_flags" 2>/dev/null || true
			done
			(sleep 1; wifi reload; sleep 3; /etc/init.d/ark-hardware-tune reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'enabled'
		else
			for r in $(uci -q show wireless | grep -E "=wifi-device$" | cut -d. -f2 | cut -d= -f1); do
				uci -q delete "wireless.$r.bss_color" 2>/dev/null || true
				uci -q set "wireless.$r.he_bss_color_enabled=0"
				uci -q delete "wireless.$r.he_bss_color" 2>/dev/null || true
				uci -q delete "wireless.$r.he_spr_sr_control" 2>/dev/null || true
				uci -q delete "wireless.$r.he_spr_psr_enabled" 2>/dev/null || true
				uci -q delete "wireless.$r.he_spatial_reuse" 2>/dev/null || true
				uci -q delete "wireless.$r.twt_responder" 2>/dev/null || true
				uci -q delete "wireless.$r.he_twt_required" 2>/dev/null || true
				uci -q delete "wireless.$r.airtime_mode" 2>/dev/null || true
				uci -q set "wireless.$r.airtime_fairness=0"
				uci -q set "wireless.$r.he_su_beamformer=0"
				uci -q set "wireless.$r.he_su_beamformee=0"
				uci -q delete "wireless.$r.he_ul_mumimo" 2>/dev/null || true
				uci -q delete "wireless.$r.he_ul_ofdma" 2>/dev/null || true
				uci -q delete "wireless.$r.he_puncturing" 2>/dev/null || true
				uci -q delete "wireless.$r.eht_puncturing" 2>/dev/null || true
			done
			for iface in $(uci -q show wireless | grep -E "=wifi-iface$" | cut -d. -f2 | cut -d= -f1); do
				enc="$(uci -q get "wireless.$iface.encryption" || echo '')"
				if [ "$enc" != "sae" ] && [ "$enc" != "sae-mixed" ]; then
					uci -q delete "wireless.$iface.ieee80211w"
				fi
				_wifi_restore_rekey "$iface"
			done
			uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
			uci -q set equipe_dashboard.wifi.wifi6_accel=0
			uci commit equipe_dashboard 2>/dev/null || true
			uci commit wireless
			for phy in /sys/kernel/debug/ieee80211/phy*; do
				[ -w "$phy/airtime_flags" ] && echo 0 > "$phy/airtime_flags" 2>/dev/null || true
			done
			(sleep 1; wifi reload; sleep 3; /etc/init.d/ark-hardware-tune reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
			echo 'disabled'
		fi
		;;
	country)
		country="$(printf '%s' "$2" | tr 'a-z' 'A-Z')"
		printf '%s' "$country" | grep -Eq '^([A-Z]{2}|00)$' || { echo 'Codigo de pais invalido' >&2; exit 2; }
		for radio in $(wifi_known_radios); do
			uci set "wireless.$radio.country=$country"
			uci set "wireless.$radio.channel=auto"
		done
		uci commit wireless
		(sleep 2; wifi reload; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
		echo 'ok'
		;;
	wifi-enhancer-status)
		wifi_enhancer_status
		;;
	wifi-enhancer-upgrade)
		# L4-P0-05: processo proprio com PID real e sem herdar _ark_has_mut_lock do pai
		_ark_has_mut_lock=0 ARK_MUTATION_LOCK_HELD=0 ARK_MUTATION_LOCK_PID="" \
			sh -c '. "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh"; . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/wifi.sh"; wifi_enhancer_run_upgrade' \
			</dev/null >/dev/null 2>&1 &
		echo 'started'
		;;
	wifi-mlo-status)
		wifi_mlo_status
		;;
	wifi-mlo-toggle)
		case "${2:-1}" in
			1|on|enable|0|off|disable) wifi_mlo_toggle "${2:-1}" ;;
			*) echo 'Estado MLO invalido (use 1 ou 0)' >&2; exit 2 ;;
		esac
		;;
	wifi-roam-rebind-status)
		_rb_bin="$(_wifi_roam_rebind_bin || true)"
		_rb_out=""
		if [ -n "$_rb_bin" ]; then
			_rb_out="$("$_rb_bin" status 2>/dev/null || true)"
		fi
		case "$_rb_out" in
			\{*\})
				printf '%s\n' "$_rb_out"
				;;
			*)
				_rb_en=1
				[ "$(uci -q get equipe_dashboard.wifi.iot_rebind_enabled 2>/dev/null || echo '1')" = "0" ] && _rb_en=0
				_rb_lm="$(uci -q get usteer.@usteer[0].local_mode 2>/dev/null || ark_usteer_expected_local_mode)"
				_rb_mode="solo"
				[ "$_rb_lm" = "0" ] && _rb_mode="multi_ap"
				_rb_sup=0
				if ! ark_has_qualcomm_son && [ -n "$_rb_bin" ]; then
					_rb_sup=1
				fi
				printf '{"supported":%s,"enabled":%s,"iot_rebind_enabled":%s,"running":false,"active":false,"mode":"%s","local_mode":"%s","peers_seen":0,"zombies_purged":0,"iot_rebinds":0,"quarantined_count":0}\n' \
					"$([ "$_rb_sup" = "1" ] && echo true || echo false)" \
					"$([ "$_rb_en" = "1" ] && echo true || echo false)" \
					"$([ "$_rb_en" = "1" ] && echo true || echo false)" \
					"$_rb_mode" "$_rb_lm"
				;;
		esac
		;;
	wifi-roam-rebind-toggle)
		state="${2:-1}"
		_rb_init="${ARK_ROOT:-}/etc/init.d/ark-roam-rebind"
		uci -q set equipe_dashboard.wifi=settings 2>/dev/null || true
		uci -q set equipe_dashboard.roam_rebind=feature 2>/dev/null || true
		case "$state" in
			1|on|enable|true)
				uci -q set equipe_dashboard.wifi.iot_rebind_enabled='1'
				uci -q set equipe_dashboard.roam_rebind.user_disabled='0'
				uci commit equipe_dashboard 2>/dev/null || true
				if [ -x "$_rb_init" ]; then
					"$_rb_init" enable >/dev/null 2>&1 || true
					"$_rb_init" restart >/dev/null 2>&1 || true
				fi
				echo 'enabled'
				;;
			0|off|disable|false)
				uci -q set equipe_dashboard.wifi.iot_rebind_enabled='0'
				uci -q set equipe_dashboard.roam_rebind.user_disabled='1'
				uci commit equipe_dashboard 2>/dev/null || true
				if [ -x "$_rb_init" ]; then
					"$_rb_init" stop >/dev/null 2>&1 || true
					"$_rb_init" disable >/dev/null 2>&1 || true
				fi
				echo 'disabled'
				;;
			*)
				echo 'Estado invalido para wifi-roam-rebind-toggle (use 1 ou 0)' >&2
				exit 2
				;;
		esac
		;;
	wifi-roam-rebind-trigger)
		_rb_bin="$(_wifi_roam_rebind_bin || true)"
		if [ -n "$_rb_bin" ]; then
			_rb_out="$("$_rb_bin" trigger 2>/dev/null || true)"
			if [ -n "$_rb_out" ]; then
				printf '%s\n' "$_rb_out"
			else
				printf '{"ok":true,"triggered":true}\n'
			fi
		else
			_rb_dir="${ARK_REBIND_STATE_DIR:-${ARK_ROOT:-}/tmp/ark-roam-rebind}"
			mkdir -p "$_rb_dir" 2>/dev/null || true
			date +%s > "${_rb_dir}/trigger.req" 2>/dev/null || true
			printf '{"ok":true,"triggered":true}\n'
		fi
		;;
	wifi-roam-rebind-reset)
		_rb_bin="$(_wifi_roam_rebind_bin || true)"
		if [ -n "$_rb_bin" ]; then
			_rb_out="$("$_rb_bin" reset-quarantine 2>/dev/null || true)"
			if [ -n "$_rb_out" ]; then
				printf '%s\n' "$_rb_out"
			else
				printf '{"ok":true,"reset":true}\n'
			fi
		else
			_rb_dir="${ARK_REBIND_STATE_DIR:-${ARK_ROOT:-}/tmp/ark-roam-rebind}"
			rm -f "${_rb_dir}/state.json" 2>/dev/null || true
			printf '{"ok":true,"reset":true}\n'
		fi
		;;
	esac
}
