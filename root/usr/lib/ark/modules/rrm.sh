#!/bin/sh
# /usr/lib/ark/modules/rrm.sh - ARK Router Smart RRM, Cluster Secret, 6 GHz PSC & TX Profile Primitives
# Strict POSIX BusyBox /bin/ash compliant for OpenWrt 19.07-25.12 and Qualcomm QSDK.

[ -z "${_ARK_RRM_SH_LOADED:-}" ] || return 0
_ARK_RRM_SH_LOADED=1

if [ -z "${_ARK_COMMON_SH_LOADED:-}" ]; then
	if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh"
	elif [ -f "/usr/lib/ark/common.sh" ]; then
		. "/usr/lib/ark/common.sh"
	fi
fi

_ark_rrm_uci() {
	local rc=0 cfg_d
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@" || rc=$?
	else
		uci -q "$@" || rc=$?
	fi
	if [ "$rc" -eq 0 ] && [ "${1:-}" = "commit" ] && [ "${2:-}" = "wireless" ]; then
		cfg_d="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
		if [ -f "${cfg_d}/wireless" ] && [ -n "$(_ark_rrm_uci get equipe_dashboard.roaming.ft_sae_key 2>/dev/null || true)" ]; then
			chmod 600 "${cfg_d}/wireless" 2>/dev/null || true
		fi
	fi
	return "$rc"
}

_ark_rrm_reset_subshell_lock() {
	_ark_has_mut_lock=0
	export ARK_MUTATION_LOCK_HELD=0
	export ARK_MUTATION_LOCK_PID=""
	trap - EXIT INT TERM
	trap '' HUP
}

_ark_rrm_with_mut_lock() {
	local tag="${1:-rrm_async}" rc=0
	shift 2>/dev/null || true
	if [ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ]; then
		"$@"
		return $?
	fi
	if command -v ark_acquire_mutation_lock >/dev/null 2>&1 && ark_acquire_mutation_lock "$tag" >/dev/null 2>&1; then
		_ark_has_mut_lock=1
		"$@" || rc=$?
		ark_release_mutation_lock 2>/dev/null || true
		trap '' HUP
		return "$rc"
	fi
	"$@"
}

_ark_cluster_resolve_master_ip() {
	local mip
	mip="$(_ark_rrm_uci get equipe_dashboard.mesh.master_ip 2>/dev/null || true)"
	_ark_cluster_valid_ip "$mip" || mip="$(_ark_rrm_uci get equipe_dashboard.general.master_ip 2>/dev/null || true)"
	_ark_cluster_valid_ip "$mip" || mip="$(_ark_rrm_uci get network.lan.gateway 2>/dev/null || true)"
	_ark_cluster_valid_ip "$mip" && printf '%s\n' "$mip" || return 1
}

_ark_rrm_protect_dashboard_cfg() {
	local cfg_file tok
	cfg_file="${ARK_ROOT:-}/etc/config/equipe_dashboard"
	tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null || true)"
	if [ -n "$tok" ] && [ -f "$cfg_file" ]; then
		chmod 600 "$cfg_file" 2>/dev/null || true
	fi
}

# Garante segredo persistente de 256 bits em equipe_dashboard.mesh.cluster_token e protege /etc/config/equipe_dashboard com chmod 600.
ark_cluster_commit_secret() {
	local explicit_tok cfg_dir cfg_file cur_tok new_tok
	explicit_tok="$(printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9_-')"
	cfg_dir="${ARK_ROOT:-}/etc/config"
	cfg_file="${cfg_dir}/equipe_dashboard"
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_file" ] || touch "$cfg_file" 2>/dev/null || true
	_ark_rrm_uci set equipe_dashboard.mesh=mesh 2>/dev/null || true

	if [ -n "$explicit_tok" ] && [ "${#explicit_tok}" -ge 12 ]; then
		_ark_rrm_uci set "equipe_dashboard.mesh.cluster_token=${explicit_tok}"
	else
		cur_tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"
		if [ "${#cur_tok}" -lt 32 ]; then
			new_tok=""
			if [ -r /dev/urandom ]; then
				new_tok="$(head -c 32 /dev/urandom 2>/dev/null | hexdump -ve '1/1 "%.2x"' 2>/dev/null || true)"
				if [ "${#new_tok}" -lt 64 ] && command -v od >/dev/null 2>&1; then
					new_tok="$(head -c 32 /dev/urandom 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \t\r\n' || true)"
				fi
			fi
			new_tok="$(printf '%s' "$new_tok" | tr -cd '0-9a-fA-F' | head -c 64)"
			if [ "${#new_tok}" -lt 32 ]; then
				new_tok="$(printf '%s%s%s' "$$" "$(date +%s 2>/dev/null || echo 1)" "arkcluster" | sha256sum 2>/dev/null | awk '{print $1}' || printf 'arkcluster%016d%016d' "$$" "$(date +%s 2>/dev/null || echo 1)")"
			fi
			_ark_rrm_uci set "equipe_dashboard.mesh.cluster_token=${new_tok}"
		fi
	fi
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	chmod 600 "$cfg_file" 2>/dev/null || true
	return 0
}

# Normaliza stepdown de htmode preservando a geracao PHY (EHT/HE/VHT/HT) — fix B7.
ark_rrm_normalize_htmode_stepdown() {
	local cur_ht target_w pfx
	cur_ht="${1:-}"
	target_w="${2:-}"
	case "$cur_ht" in
		EHT*) pfx="EHT" ;;
		HE*) pfx="HE" ;;
		VHT*) pfx="VHT" ;;
		HT*) pfx="HT" ;;
		*) pfx="HE" ;;
	esac
	if [ -n "$target_w" ]; then
		printf '%s%s\n' "$pfx" "$target_w"
		return 0
	fi
	case "$cur_ht" in
		*320*) printf '%s160\n' "$pfx" ;;
		*160*) printf '%s80\n' "$pfx" ;;
		*80*) printf '%s40\n' "$pfx" ;;
		*40*) printf '%s20\n' "$pfx" ;;
		*20*) printf '%s20\n' "$pfx" ;;
		*) printf '%s80\n' "$pfx" ;;
	esac
}

# Retorna 0 se o pais opera em Lower 6 GHz (5925-6425 MHz, Anatel Ato 10.400 / ETSI EU).
ark_rrm_6g_is_lower_only_country() {
	local cc allow_br_upper
	cc="$(printf '%s' "${1:-00}" | tr 'a-z' 'A-Z')"
	case "$cc" in
		BR)
			allow_br_upper="$(_ark_rrm_uci get equipe_dashboard.rrm.allow_upper_6g_br 2>/dev/null || echo '0')"
			[ "$allow_br_upper" = "1" ] && return 1
			return 0
			;;
		US|CA|KR|SA|CL|CO|PE|GT|HN|CR|DO|EC)
			return 1
			;;
		*)
			return 0
			;;
	esac
}

# Calcula pool dinamico 6 GHz PSC = PSC_valid cap Mask_reg_policy(country) cap LiveFreqs(sem NO-IR) + fallback seguro 37.
ark_rrm_6g_psc_pool() {
	local radio cc reg_pscs freq_out sec dev live_chans pool ch
	radio="${1:-}"
	cc="${2:-}"
	if [ -z "$cc" ] && [ -n "$radio" ]; then
		cc="$(_ark_rrm_uci get "wireless.${radio}.country" 2>/dev/null || true)"
	fi
	cc="$(printf '%s' "${cc:-00}" | tr 'a-z' 'A-Z')"

	if ark_rrm_6g_is_lower_only_country "$cc"; then
		reg_pscs="5 21 37 53 69 85"
	else
		reg_pscs="5 21 37 53 69 85 101 117 133 149 165 181 197 213"
	fi

	freq_out=""
	if command -v iwinfo >/dev/null 2>&1 && [ -n "$radio" ]; then
		freq_out="$(iwinfo "$radio" freqlist 2>/dev/null || true)"
		if [ -z "$freq_out" ]; then
			for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
				dev="$(_ark_rrm_uci get "wireless.${sec}.device" 2>/dev/null || true)"
				[ "$dev" = "$radio" ] || continue
				dev="$(_ark_rrm_uci get "wireless.${sec}.ifname" 2>/dev/null || true)"
				if [ -n "$dev" ]; then
					freq_out="$(iwinfo "$dev" freqlist 2>/dev/null || true)"
					[ -n "$freq_out" ] && break
				fi
			done
		fi
	fi

	live_chans=""
	if [ -n "$freq_out" ]; then
		live_chans="$(printf '%s\n' "$freq_out" | awk '
			{
				lo = tolower($0)
				if (lo ~ /no[- ]ir|disabled|restricted/) next
				freq_ok = 0
				if (match(lo, /[567]\.[0-9]+[[:space:]]*ghz/)) {
					fv = substr(lo, RSTART, RLENGTH)
					sub(/[^0-9.].*$/, "", fv)
					if ((fv + 0) >= 5.925) freq_ok = 1
				} else if (match(lo, /[567][0-9][0-9][0-9][[:space:]]*mhz/)) {
					fv = substr(lo, RSTART, 4) + 0
					if (fv >= 5925) freq_ok = 1
				}
				if (!freq_ok) next
				if (match(lo, /\(channel[[:space:]]+[0-9]+\)/)) {
					c = substr(lo, RSTART, RLENGTH)
					gsub(/[^0-9]/, "", c)
					if (c != "") print c
				}
			}' | sort -nu | tr '\n' ' ')"
	fi

	if [ -z "$live_chans" ]; then
		printf '%s\n' "$reg_pscs"
		return 0
	fi

	pool=""
	for ch in $reg_pscs; do
		case " $live_chans " in
			*" $ch "*) pool="${pool}${pool:+ }${ch}" ;;
		esac
	done

	if [ -n "$pool" ]; then
		printf '%s\n' "$pool"
	else
		printf '37\n'
	fi
	return 0
}

# Configura canal automatico seguro em 6 GHz (B1 mac80211 PSC pool + B2 QSDK channel=auto antes de cfg80211tool).
ark_rrm_apply_6g_auto() {
	local radio cur_ht cur_cc pool eff_pool ch
	radio="${1:-}"
	[ -n "$radio" ] || return 0

	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		_ark_rrm_uci set "wireless.${radio}.channel=auto"
		_ark_rrm_uci delete "wireless.${radio}.channels" 2>/dev/null || true
		command -v cfg80211tool >/dev/null 2>&1 && cfg80211tool "$radio" acs_6g_only_psc 1 >/dev/null 2>&1 || true
		return 0
	fi

	cur_ht="$(_ark_rrm_uci get "wireless.${radio}.htmode" 2>/dev/null || echo '')"
	cur_cc="$(_ark_rrm_uci get "wireless.${radio}.country" 2>/dev/null || echo '00')"
	pool="$(ark_rrm_6g_psc_pool "$radio" "$cur_cc")"
	eff_pool="$pool"

	# OpenWrt Issue #25019: em Lower 6 GHz (BR/EU) com EHT320, ancorar ACS no bloco 320-1 (PSC 5/21/37/53)
	case "$cur_ht" in
		*320*)
			if ark_rrm_6g_is_lower_only_country "$cur_cc"; then
				eff_pool=""
				for ch in $pool; do
					case "$ch" in
						5|21|37|53) eff_pool="${eff_pool}${eff_pool:+ }${ch}" ;;
					esac
				done
				[ -n "$eff_pool" ] || eff_pool="37"
			fi
			;;
	esac

	_ark_rrm_uci set "wireless.${radio}.channel=auto"
	_ark_rrm_uci delete "wireless.${radio}.channels" 2>/dev/null || true
	for ch in $eff_pool; do
		_ark_rrm_uci add_list "wireless.${radio}.channels=${ch}"
	done
	_ark_rrm_uci del_list "wireless.${radio}.hostapd_options=acs_exclude_6ghz_non_psc=1" 2>/dev/null || true
	_ark_rrm_uci add_list "wireless.${radio}.hostapd_options=acs_exclude_6ghz_non_psc=1"
	return 0
}

# Extrai potencia maxima inteira (dBm) da saida do iwinfo (aceita "dBm" e OpenWrt 25.12 "dbm").
_ark_rrm_parse_txpower_max() {
	awk '
		tolower($0) ~ /dbm/ {
			for (i = 1; i <= NF; i++) {
				if (tolower($i) == "dbm" && i > 1) {
					v = $(i - 1)
					gsub(/[^0-9]/, "", v)
					if (v != "" && v + 0 > m) m = v + 0
				}
			}
		}
		END { if (m > 0) print m }
	'
}

# Clampa potencia TX conduzida ao txpowerlist real e teto LPI 6 GHz, respeitando piso >= 1 dBm (Issue #22855).
ark_rrm_clamp_txpower() {
	local radio band val cc ht lpi_cap tx_out max_dbm sec dev ifn
	radio="${1:-}"
	band="${2:-2g}"
	val="${3:-17}"
	case "$val" in ''|*[!0-9]*) val=17 ;; esac
	[ "$val" -lt 1 ] && val=1

	if [ "$band" = "6g" ] && [ -n "$radio" ]; then
		cc="$(_ark_rrm_uci get "wireless.${radio}.country" 2>/dev/null || echo '00')"
		cc="$(printf '%s' "$cc" | tr 'a-z' 'A-Z')"
		ht="$(_ark_rrm_uci get "wireless.${radio}.htmode" 2>/dev/null || echo 'EHT160')"
		case "$cc" in
			EU|DE|FR|GB|UK|ES|IT|PT|NL|BE|AT|CH|PL|SE|NO|DK|FI|IE|CZ|GR|HU|RO|BG|HR|SK|SI|LT|LV|EE|LU|MT|CY)
				lpi_cap=23
				;;
			*)
				case "$ht" in
					*320*) lpi_cap=30 ;;
					*160*) lpi_cap=27 ;;
					*80*) lpi_cap=24 ;;
					*40*) lpi_cap=21 ;;
					*20*) lpi_cap=18 ;;
					*) lpi_cap=24 ;;
				esac
				;;
		esac
		[ "$val" -gt "$lpi_cap" ] && val="$lpi_cap"
	fi

	if [ -n "$radio" ] && command -v iwinfo >/dev/null 2>&1; then
		tx_out="$(iwinfo "$radio" txpowerlist 2>/dev/null || true)"
		if [ -z "$tx_out" ]; then
			for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
				dev="$(_ark_rrm_uci get "wireless.${sec}.device" 2>/dev/null || true)"
				[ "$dev" = "$radio" ] || continue
				ifn="$(_ark_rrm_uci get "wireless.${sec}.ifname" 2>/dev/null || true)"
				if [ -n "$ifn" ]; then
					tx_out="$(iwinfo "$ifn" txpowerlist 2>/dev/null || true)"
					[ -n "$tx_out" ] && break
				fi
			done
		fi
		if [ -n "$tx_out" ]; then
			max_dbm="$(printf '%s\n' "$tx_out" | _ark_rrm_parse_txpower_max)"
			case "$max_dbm" in
				''|*[!0-9]*) ;;
				*)
					if [ "$max_dbm" -ge 1 ] && [ "$val" -gt "$max_dbm" ]; then
						val="$max_dbm"
					fi
					;;
			esac
		fi
	fi

	[ "$val" -lt 1 ] && val=1
	printf '%s\n' "$val"
}

# Fonte unica de presets estaticos de potencia TX: balanced (17/20/23), low (12/16/18), max (delete), restore.
ark_wifi_txpower_profile() {
	local mode r2 r5 r6 cur_tx2 cur_tx5 cur_tx6 sv2 sv5 sv6 tx2 tx5 tx6
	mode="${1:-balanced}"
	r2="${2:-}"
	r5="${3:-}"
	r6="${4:-}"

	if [ -z "$r2" ] && [ -z "$r5" ] && [ -z "$r6" ]; then
		command -v wifi_radio_2g >/dev/null 2>&1 && r2="$(wifi_radio_2g)"
		command -v wifi_radio_5g >/dev/null 2>&1 && r5="$(wifi_radio_5g)"
		command -v wifi_radio_6g >/dev/null 2>&1 && r6="$(wifi_radio_6g)"
	fi

	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_rrm_uci set equipe_dashboard.wifi=settings 2>/dev/null || true

	case "$mode" in
		restore|off|disable|0)
			sv2="$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_2g 2>/dev/null || true)"
			sv5="$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_5g 2>/dev/null || true)"
			sv6="$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_6g 2>/dev/null || true)"
			if [ -n "$r2" ]; then
				if [ -n "$sv2" ] && [ "$sv2" != "__unset__" ] && [ "$sv2" != "0" ]; then
					_ark_rrm_uci set "wireless.${r2}.txpower=${sv2}"
				else
					_ark_rrm_uci delete "wireless.${r2}.txpower" 2>/dev/null || true
				fi
			fi
			if [ -n "$r5" ]; then
				if [ -n "$sv5" ] && [ "$sv5" != "__unset__" ] && [ "$sv5" != "0" ]; then
					_ark_rrm_uci set "wireless.${r5}.txpower=${sv5}"
				else
					_ark_rrm_uci delete "wireless.${r5}.txpower" 2>/dev/null || true
				fi
			fi
			if [ -n "$r6" ]; then
				if [ -n "$sv6" ] && [ "$sv6" != "__unset__" ] && [ "$sv6" != "0" ]; then
					_ark_rrm_uci set "wireless.${r6}.txpower=${sv6}"
				else
					_ark_rrm_uci delete "wireless.${r6}.txpower" 2>/dev/null || true
				fi
			fi
			_ark_rrm_uci set equipe_dashboard.wifi.txpower_balanced='0'
			_ark_rrm_uci set equipe_dashboard.wifi.txbalance_enabled='0'
			_ark_rrm_uci delete equipe_dashboard.wifi.txpower_mode 2>/dev/null || true
			_ark_rrm_uci delete equipe_dashboard.wifi.saved_txpower_2g 2>/dev/null || true
			_ark_rrm_uci delete equipe_dashboard.wifi.saved_txpower_5g 2>/dev/null || true
			_ark_rrm_uci delete equipe_dashboard.wifi.saved_txpower_6g 2>/dev/null || true
			;;
		*)
			if [ -n "$r2" ] && [ -z "$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_2g 2>/dev/null || true)" ]; then
				cur_tx2="$(_ark_rrm_uci get "wireless.${r2}.txpower" 2>/dev/null || true)"
				_ark_rrm_uci set "equipe_dashboard.wifi.saved_txpower_2g=${cur_tx2:-__unset__}"
			fi
			if [ -n "$r5" ] && [ -z "$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_5g 2>/dev/null || true)" ]; then
				cur_tx5="$(_ark_rrm_uci get "wireless.${r5}.txpower" 2>/dev/null || true)"
				_ark_rrm_uci set "equipe_dashboard.wifi.saved_txpower_5g=${cur_tx5:-__unset__}"
			fi
			if [ -n "$r6" ] && [ -z "$(_ark_rrm_uci get equipe_dashboard.wifi.saved_txpower_6g 2>/dev/null || true)" ]; then
				cur_tx6="$(_ark_rrm_uci get "wireless.${r6}.txpower" 2>/dev/null || true)"
				_ark_rrm_uci set "equipe_dashboard.wifi.saved_txpower_6g=${cur_tx6:-__unset__}"
			fi

			case "$mode" in
				low|quarto|fundo)
					if [ -n "$r2" ]; then
						tx2="$(ark_rrm_clamp_txpower "$r2" 2g 12)"
						_ark_rrm_uci set "wireless.${r2}.txpower=${tx2}"
					fi
					if [ -n "$r5" ]; then
						tx5="$(ark_rrm_clamp_txpower "$r5" 5g 16)"
						_ark_rrm_uci set "wireless.${r5}.txpower=${tx5}"
					fi
					if [ -n "$r6" ]; then
						tx6="$(ark_rrm_clamp_txpower "$r6" 6g 18)"
						_ark_rrm_uci set "wireless.${r6}.txpower=${tx6}"
					fi
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_mode='low'
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_balanced='0'
					_ark_rrm_uci set equipe_dashboard.wifi.txbalance_enabled='0'
					;;
				max|alta|full)
					[ -n "$r2" ] && _ark_rrm_uci delete "wireless.${r2}.txpower" 2>/dev/null || true
					[ -n "$r5" ] && _ark_rrm_uci delete "wireless.${r5}.txpower" 2>/dev/null || true
					[ -n "$r6" ] && _ark_rrm_uci delete "wireless.${r6}.txpower" 2>/dev/null || true
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_mode='max'
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_balanced='0'
					_ark_rrm_uci set equipe_dashboard.wifi.txbalance_enabled='0'
					;;
				balanced|1|on|enable|*)
					if [ -n "$r2" ]; then
						tx2="$(ark_rrm_clamp_txpower "$r2" 2g 17)"
						_ark_rrm_uci set "wireless.${r2}.txpower=${tx2}"
					fi
					if [ -n "$r5" ]; then
						tx5="$(ark_rrm_clamp_txpower "$r5" 5g 20)"
						_ark_rrm_uci set "wireless.${r5}.txpower=${tx5}"
					fi
					if [ -n "$r6" ]; then
						tx6="$(ark_rrm_clamp_txpower "$r6" 6g 23)"
						_ark_rrm_uci set "wireless.${r6}.txpower=${tx6}"
					fi
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_mode='balanced'
					_ark_rrm_uci set equipe_dashboard.wifi.txpower_balanced='1'
					_ark_rrm_uci set equipe_dashboard.wifi.txbalance_enabled='1'
					;;
			esac
			;;
	esac

	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg
	_ark_rrm_uci commit wireless 2>/dev/null || true
	return 0
}

# Sanitiza dhcp.lan em modo AP/Satelite salvando snapshots em equipe_dashboard.<sec>.saved_dhcp_* com sentinela __unset__.
ark_ap_sanitize_dhcp_lan() {
	local snap_sec cur_ign cur_ra cur_v6 cur_v4 cur_ndp cur_opt cur_dns
	snap_sec="${1:-mesh}"
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_rrm_uci set "equipe_dashboard.${snap_sec}=${snap_sec}" 2>/dev/null || true

	cur_ign="$(_ark_rrm_uci get dhcp.lan.ignore 2>/dev/null || true)"
	cur_ra="$(_ark_rrm_uci get dhcp.lan.ra 2>/dev/null || true)"
	cur_v6="$(_ark_rrm_uci get dhcp.lan.dhcpv6 2>/dev/null || true)"
	cur_v4="$(_ark_rrm_uci get dhcp.lan.dhcpv4 2>/dev/null || true)"
	cur_ndp="$(_ark_rrm_uci get dhcp.lan.ndp 2>/dev/null || true)"
	cur_opt="$(_ark_rrm_uci get dhcp.lan.dhcp_option 2>/dev/null || true)"
	cur_dns="$(_ark_rrm_uci get dhcp.lan.dns 2>/dev/null || true)"

	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ignore" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_ignore=${cur_ign:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ra" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_ra=${cur_ra:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcpv6" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcpv6=${cur_v6:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv6" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv6=${cur_v6:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv4" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv4=${cur_v4:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ndp" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_ndp=${cur_ndp:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_option" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_option=${cur_opt:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dns" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dhcp_dns=${cur_dns:-__unset__}"

	_ark_rrm_uci set dhcp.lan.ignore='1'
	_ark_rrm_uci set dhcp.lan.dhcpv4='disabled'
	_ark_rrm_uci set dhcp.lan.dhcpv6='disabled'
	_ark_rrm_uci set dhcp.lan.ra='disabled'
	_ark_rrm_uci set dhcp.lan.ndp='disabled'
	_ark_rrm_uci delete dhcp.lan.dhcp_option 2>/dev/null || true
	_ark_rrm_uci delete dhcp.lan.dns 2>/dev/null || true
	_ark_rrm_uci commit dhcp 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg
	rm -f "${ARK_ROOT:-}/tmp/dhcp.leases" 2>/dev/null || true
	return 0
}

# Restaura dhcp.lan a partir dos snapshots saved_dhcp_* em equipe_dashboard.<sec>.
ark_ap_restore_dhcp_lan() {
	local snap_sec sv_ign sv_ra sv_v6 sv_v4 sv_ndp sv_opt sv_dns tok v6_mode
	snap_sec="${1:-mesh}"
	v6_mode="$(_ark_rrm_uci get equipe_dashboard.ipv6.mode 2>/dev/null || echo 'dual_stack')"

	sv_ign="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ignore" 2>/dev/null || true)"
	if [ "$sv_ign" = "1" ]; then
		_ark_rrm_uci set dhcp.lan.ignore='1'
	else
		_ark_rrm_uci delete dhcp.lan.ignore 2>/dev/null || true
	fi

	sv_ra="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ra" 2>/dev/null || true)"
	if [ "$sv_ra" = "__unset__" ]; then
		_ark_rrm_uci delete dhcp.lan.ra 2>/dev/null || true
	elif [ -n "$sv_ra" ]; then
		_ark_rrm_uci set "dhcp.lan.ra=${sv_ra}"
	elif [ "$v6_mode" != "ipv4_only" ]; then
		_ark_rrm_uci set dhcp.lan.ra='server'
	else
		_ark_rrm_uci delete dhcp.lan.ra 2>/dev/null || true
	fi

	sv_v6="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcpv6" 2>/dev/null || _ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv6" 2>/dev/null || true)"
	if [ "$sv_v6" = "__unset__" ]; then
		_ark_rrm_uci delete dhcp.lan.dhcpv6 2>/dev/null || true
	elif [ -n "$sv_v6" ]; then
		_ark_rrm_uci set "dhcp.lan.dhcpv6=${sv_v6}"
	elif [ "$v6_mode" != "ipv4_only" ]; then
		_ark_rrm_uci set dhcp.lan.dhcpv6='server'
	else
		_ark_rrm_uci delete dhcp.lan.dhcpv6 2>/dev/null || true
	fi

	sv_v4="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dhcpv4" 2>/dev/null || true)"
	if [ "$sv_v4" = "__unset__" ] || [ -z "$sv_v4" ]; then
		_ark_rrm_uci delete dhcp.lan.dhcpv4 2>/dev/null || true
	elif [ "$sv_v4" = "disabled" ] && [ "$sv_ign" != "1" ] && [ "$v6_mode" != "ipv6_only" ]; then
		_ark_rrm_uci delete dhcp.lan.dhcpv4 2>/dev/null || true
	else
		_ark_rrm_uci set "dhcp.lan.dhcpv4=${sv_v4}"
	fi

	sv_ndp="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_ndp" 2>/dev/null || true)"
	if [ "$sv_ndp" = "__unset__" ] || [ -z "$sv_ndp" ]; then
		_ark_rrm_uci delete dhcp.lan.ndp 2>/dev/null || true
	else
		_ark_rrm_uci set "dhcp.lan.ndp=${sv_ndp}"
	fi

	sv_opt="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_option" 2>/dev/null || true)"
	_ark_rrm_uci delete dhcp.lan.dhcp_option 2>/dev/null || true
	if [ -n "$sv_opt" ] && [ "$sv_opt" != "__unset__" ]; then
		set -f
		for tok in $sv_opt; do
			[ -n "$tok" ] && _ark_rrm_uci add_list "dhcp.lan.dhcp_option=${tok}"
		done
		set +f
	fi

	sv_dns="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dhcp_dns" 2>/dev/null || true)"
	_ark_rrm_uci delete dhcp.lan.dns 2>/dev/null || true
	if [ -n "$sv_dns" ] && [ "$sv_dns" != "__unset__" ]; then
		set -f
		for tok in $sv_dns; do
			[ -n "$tok" ] && _ark_rrm_uci add_list "dhcp.lan.dns=${tok}"
		done
		set +f
	fi

	_ark_rrm_uci commit dhcp 2>/dev/null || true
	return 0
}

# Suspende sqm e mwan3 no UCI ao entrar em Modo AP/HUB/Satelite, salvando snapshot para restauracao simetrica.
ark_ap_suspend_l3_uci() {
	local snap_sec _sq_s _mw_s _val _sqm_dirty=0 _mwan_dirty=0
	snap_sec="${1:-mesh}"
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_rrm_uci set "equipe_dashboard.${snap_sec}=${snap_sec}" 2>/dev/null || true

	if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/sqm ]; then
		/etc/init.d/sqm stop >/dev/null 2>&1 || true
		/etc/init.d/sqm disable >/dev/null 2>&1 || true
	fi

	if _ark_rrm_uci get equipe_dashboard.sqm >/dev/null 2>&1; then
		_val="$(_ark_rrm_uci get equipe_dashboard.sqm.enabled 2>/dev/null || true)"
		[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dash_sqm_enabled" 2>/dev/null || true)" ] && \
			_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_dash_sqm_enabled=${_val:-__unset__}"
		_ark_rrm_uci set equipe_dashboard.sqm.enabled='0'
	fi

	for _sq_s in $(_ark_rrm_uci show sqm 2>/dev/null | sed -n 's/^sqm\.\([a-zA-Z0-9_]*\)=queue$/\1/p'); do
		_val="$(_ark_rrm_uci get "sqm.${_sq_s}.enabled" 2>/dev/null || true)"
		[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_sqm_q_${_sq_s}" 2>/dev/null || true)" ] && \
			_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_sqm_q_${_sq_s}=${_val:-__unset__}"
		_ark_rrm_uci set "sqm.${_sq_s}.enabled=0"
		_sqm_dirty=1
	done

	for _mw_s in $(_ark_rrm_uci show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		_val="$(_ark_rrm_uci get "mwan3.${_mw_s}.enabled" 2>/dev/null || true)"
		[ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_mwan_if_${_mw_s}" 2>/dev/null || true)" ] && \
			_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_mwan_if_${_mw_s}=${_val:-__unset__}"
		_ark_rrm_uci set "mwan3.${_mw_s}.enabled=0"
		_mwan_dirty=1
	done

	[ "$_sqm_dirty" = "1" ] && _ark_rrm_uci commit sqm 2>/dev/null || true
	[ "$_mwan_dirty" = "1" ] && _ark_rrm_uci commit mwan3 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg
	return 0
}

# Restaura sqm e mwan3 no UCI a partir dos snapshots saved_* ao retornar para Modo Roteador.
ark_ap_restore_l3_uci() {
	local snap_sec _line _opt _sec _val _sqm_dirty=0 _mwan_dirty=0
	snap_sec="${1:-mesh}"

	_val="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_dash_sqm_enabled" 2>/dev/null || true)"
	if [ -n "$_val" ]; then
		if [ "$_val" = "__unset__" ]; then
			_ark_rrm_uci delete equipe_dashboard.sqm.enabled 2>/dev/null || true
		elif _ark_rrm_uci get equipe_dashboard.sqm >/dev/null 2>&1; then
			_ark_rrm_uci set "equipe_dashboard.sqm.enabled=${_val}"
		fi
		_ark_rrm_uci delete "equipe_dashboard.${snap_sec}.saved_dash_sqm_enabled" 2>/dev/null || true
	fi

	for _line in $(_ark_rrm_uci show equipe_dashboard 2>/dev/null | sed -n "s/^equipe_dashboard\.${snap_sec}\.\(saved_sqm_q_[a-zA-Z0-9_]*\)=/\1=/p"); do
		_opt="${_line%%=*}"
		_sec="${_opt#saved_sqm_q_}"
		_val="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.${_opt}" 2>/dev/null || true)"
		if _ark_rrm_uci get "sqm.${_sec}" >/dev/null 2>&1; then
			if [ "$_val" = "__unset__" ]; then
				_ark_rrm_uci delete "sqm.${_sec}.enabled" 2>/dev/null || true
			elif [ -n "$_val" ]; then
				_ark_rrm_uci set "sqm.${_sec}.enabled=${_val}"
			fi
			_sqm_dirty=1
		fi
		_ark_rrm_uci delete "equipe_dashboard.${snap_sec}.${_opt}" 2>/dev/null || true
	done

	for _line in $(_ark_rrm_uci show equipe_dashboard 2>/dev/null | sed -n "s/^equipe_dashboard\.${snap_sec}\.\(saved_mwan_if_[a-zA-Z0-9_]*\)=/\1=/p"); do
		_opt="${_line%%=*}"
		_sec="${_opt#saved_mwan_if_}"
		_val="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.${_opt}" 2>/dev/null || true)"
		if _ark_rrm_uci get "mwan3.${_sec}" >/dev/null 2>&1; then
			if [ "$_val" = "__unset__" ]; then
				_ark_rrm_uci delete "mwan3.${_sec}.enabled" 2>/dev/null || true
			elif [ -n "$_val" ]; then
				_ark_rrm_uci set "mwan3.${_sec}.enabled=${_val}"
			fi
			_mwan_dirty=1
		fi
		_ark_rrm_uci delete "equipe_dashboard.${snap_sec}.${_opt}" 2>/dev/null || true
	done

	[ "$_sqm_dirty" = "1" ] && _ark_rrm_uci commit sqm 2>/dev/null || true
	[ "$_mwan_dirty" = "1" ] && _ark_rrm_uci commit mwan3 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg
	return 0
}

# Eleva system.@system[0].log_size para 512 KiB em APs com RAM >= 256 MB (salvando saved_log_size).
ark_ap_ensure_log_size() {
	local snap_sec meminfo_f mem_kb cur_ls
	snap_sec="${1:-mesh}"
	meminfo_f="${ARK_ROOT:-}/proc/meminfo"
	[ -r "$meminfo_f" ] || [ -n "${ARK_ROOT:-}" ] || meminfo_f="/proc/meminfo"
	mem_kb=0
	if [ -r "$meminfo_f" ]; then
		mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' "$meminfo_f" 2>/dev/null || echo 0)"
	fi
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
	[ "$mem_kb" -ge 220000 ] || return 0

	cur_ls="$(_ark_rrm_uci get system.@system[0].log_size 2>/dev/null || true)"
	if [ -z "$cur_ls" ] || { case "$cur_ls" in ''|*[!0-9]*) false ;; *) [ "$cur_ls" -le 64 ] ;; esac; }; then
		mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
		[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
		_ark_rrm_uci set "equipe_dashboard.${snap_sec}=${snap_sec}" 2>/dev/null || true
		if [ -z "$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_log_size" 2>/dev/null || true)" ]; then
			_ark_rrm_uci set "equipe_dashboard.${snap_sec}.saved_log_size=${cur_ls:-__unset__}"
		fi
		_ark_rrm_uci set system.@system[0].log_size='512'
		_ark_rrm_uci commit system 2>/dev/null || true
		_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
		_ark_rrm_protect_dashboard_cfg
	fi
	return 0
}

# Restaura system.@system[0].log_size a partir de saved_log_size.
ark_ap_restore_log_size() {
	local snap_sec saved_ls
	snap_sec="${1:-mesh}"
	saved_ls="$(_ark_rrm_uci get "equipe_dashboard.${snap_sec}.saved_log_size" 2>/dev/null || true)"
	[ -n "$saved_ls" ] || return 0
	if [ "$saved_ls" = "__unset__" ]; then
		_ark_rrm_uci delete system.@system[0].log_size 2>/dev/null || true
	else
		_ark_rrm_uci set "system.@system[0].log_size=${saved_ls}"
	fi
	_ark_rrm_uci commit system 2>/dev/null || true
	return 0
}

# ==============================================================================
# FASE 1 & 2 — CRIPTOGRAFIA POSIX (RFC 2104 HMAC-SHA256) & TRANSPORTE CLUSTER
# ==============================================================================

# SHA-256 portavel (BusyBox sha256sum -> shasum -a 256 -> openssl) sobre stdin (64 hex minusculos).
_ark_cluster_sha256_stdin() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum | awk '{print tolower($1)}'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 | awk '{print tolower($1)}'
	elif command -v openssl >/dev/null 2>&1; then
		openssl dgst -sha256 | awk '{print tolower($NF)}'
	else
		return 1
	fi
}

# Converte bytes de stdin em hex minusculo sem espacos (BusyBox hexdump -> od).
_ark_cluster_str_to_hex() {
	if command -v hexdump >/dev/null 2>&1; then
		hexdump -ve '1/1 "%.2x"' 2>/dev/null
	elif command -v od >/dev/null 2>&1; then
		od -An -tx1 2>/dev/null | tr -d ' \t\r\n'
	else
		return 1
	fi
}

# Converte hex (pares [0-9a-f]) em string octal POSIX \0NNN para printf '%b'.
_ark_cluster_hex_to_oct() {
	local hex_in
	hex_in="${1:-}"
	awk -v h="$hex_in" '
		BEGIN {
			hx = "0123456789abcdef"
			h = tolower(h)
			n = length(h)
			out = ""
			for (i = 1; i + 1 <= n; i += 2) {
				hi = index(hx, substr(h, i, 1)) - 1
				lo = index(hx, substr(h, i + 1, 1)) - 1
				if (hi < 0) hi = 0
				if (lo < 0) lo = 0
				out = out sprintf("\\0%03o", hi * 16 + lo)
			}
			printf "%s", out
		}'
}

# RFC 2104 HMAC-SHA256 em POSIX puro (BusyBox sha256sum + awk + printf \0NNN octal).
# Aceita chave como string UTF-8/ASCII (padrao compativel com openssl -hmac) ou prefixo "hex:<bytes>".
# Fast-path opcional via openssl quando disponivel e ARK_CLUSTER_HMAC_PURE!=1.
ark_cluster_hmac_sha256() {
	local key msg use_stdin fast_out key_hex key_oct pads ipad_oct opad_oct inner_hex inner_oct
	key="${1:-}"
	use_stdin=0
	if [ "$#" -ge 2 ]; then
		msg="$2"
	else
		msg=""
		use_stdin=1
	fi

	# Fast-path opcional com openssl para chaves string nao-vazias
	if [ "${ARK_CLUSTER_HMAC_PURE:-0}" != "1" ] && [ -n "$key" ]; then
		case "$key" in
			hex:*) ;;
			*)
				if command -v openssl >/dev/null 2>&1; then
					if [ "$use_stdin" = "1" ]; then
						fast_out="$(openssl dgst -sha256 -hmac "$key" 2>/dev/null | awk '{print tolower($NF)}')"
					else
						fast_out="$(printf '%s' "$msg" | openssl dgst -sha256 -hmac "$key" 2>/dev/null | awk '{print tolower($NF)}')"
					fi
					if [ "${#fast_out}" -eq 64 ]; then
						case "$fast_out" in *[!0-9a-f]*) ;; *) printf '%s\n' "$fast_out"; return 0 ;; esac
					fi
				fi
				;;
		esac
	fi

	case "$key" in
		hex:*) key_hex="$(printf '%s' "${key#hex:}" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')" ;;
		*) key_hex="$(printf '%s' "$key" | _ark_cluster_str_to_hex)" ;;
	esac
	if [ "${#key_hex}" -gt 128 ]; then
		key_oct="$(_ark_cluster_hex_to_oct "$key_hex")"
		key_hex="$(printf '%b' "$key_oct" | _ark_cluster_sha256_stdin)"
	fi

	pads="$(awk -v kh="$key_hex" '
		function bxor(a,b, r,bit){ r=0; bit=1; while(a>0||b>0){ if((a%2)!=(b%2)) r+=bit; a=int(a/2); b=int(b/2); bit*=2 } return r }
		BEGIN {
			hx="0123456789abcdef"; kh=tolower(kh); klen=length(kh); ipad=""; opad=""
			for(i=0;i<64;i++){
				p=i*2+1
				if(p+1<=klen){ hi=index(hx,substr(kh,p,1))-1; lo=index(hx,substr(kh,p+1,1))-1; b=(hi>=0?hi:0)*16+(lo>=0?lo:0) } else b=0
				ipad=ipad sprintf("\\0%03o",bxor(b,54)); opad=opad sprintf("\\0%03o",bxor(b,92))
			}
			printf "%s %s", ipad, opad
		}')"
	ipad_oct="${pads%% *}"
	opad_oct="${pads#* }"
	if [ "$use_stdin" = "1" ]; then
		inner_hex="$({ printf '%b' "$ipad_oct"; cat; } | _ark_cluster_sha256_stdin)"
	else
		inner_hex="$({ printf '%b' "$ipad_oct"; printf '%s' "$msg"; } | _ark_cluster_sha256_stdin)"
	fi
	[ -n "$inner_hex" ] || return 1
	inner_oct="$(_ark_cluster_hex_to_oct "$inner_hex")"
	{ printf '%b' "$opad_oct"; printf '%b' "$inner_oct"; } | _ark_cluster_sha256_stdin
}

# Comparacao em tempo constante (acumulador XOR sobre todos os >= 64 caracteres sem short-circuit).
ark_cluster_const_eq() {
	local a b
	a="${1:-}"
	b="${2:-}"
	awk -v a="$a" -v b="$b" '
		function bxor(x, y,   r, bit) {
			r = 0; bit = 1
			while (x > 0 || y > 0) {
				if ((x % 2) != (y % 2)) r += bit
				x = int(x / 2); y = int(y / 2); bit *= 2
			}
			return r
		}
		BEGIN {
			for (k = 1; k < 128; k++) ord[sprintf("%c", k)] = k
			la = length(a); lb = length(b)
			n = (la > lb) ? la : lb
			if (n < 64) n = 64
			acc = bxor(la, lb)
			for (i = 1; i <= n; i++) {
				ca = (i <= la) ? (ord[substr(a, i, 1)] + 0) : 0
				cb = (i <= lb) ? (ord[substr(b, i, 1)] + 0) : 0
				acc += bxor(ca, cb)
			}
			exit (acc == 0 && la > 0) ? 0 : 1
		}'
}

# Retorna o node_id (MAC LAN normalizado em minusculo) deste roteador/AP.
ark_cluster_node_id() {
	local root_p id f
	if [ -n "${ARK_CLUSTER_NODE_ID:-}" ]; then
		printf '%s\n' "$ARK_CLUSTER_NODE_ID" | tr 'A-F' 'a-f' | tr -cd '0-9a-f:_-'
		return 0
	fi
	root_p="${ARK_ROOT:-}"
	id="$(_ark_rrm_uci get equipe_dashboard.mesh.node_id 2>/dev/null || true)"
	if [ -z "$id" ]; then
		for f in "${root_p}/sys/class/net/br-lan/address" "${root_p}/sys/class/net/eth0/address" "${root_p}/sys/class/net/lan/address"; do
			if [ -r "$f" ]; then
				read -r id < "$f" 2>/dev/null || id=""
				[ -n "$id" ] && break
			fi
		done
	fi
	[ -n "$id" ] || id="$(_ark_rrm_uci get network.lan.macaddr 2>/dev/null || true)"
	id="$(printf '%s' "${id:-00:00:00:00:00:00}" | tr 'A-F' 'a-f' | tr -cd '0-9a-f:_-')"
	[ -n "$id" ] || id="00:00:00:00:00:00"
	printf '%s\n' "$id"
}

# Gera valor do header Authorization: ARK-HMAC-SHA256 node=...,ts=...,nonce=...,sig=...
ark_cluster_sign_auth_header() {
	local method op node_id ts nonce body_sha tok canonical sig
	method="${1:-POST}"
	op="${2:-}"
	node_id="${3:-}"
	ts="${4:-0}"
	nonce="${5:-}"
	body_sha="${6:-}"
	tok="${7:-}"
	canonical="${method}|${op}|${node_id}|${ts}|${nonce}|${body_sha}"
	sig="$(ark_cluster_hmac_sha256 "$tok" "$canonical")" || return 1
	[ "${#sig}" -eq 64 ] || return 1
	printf 'ARK-HMAC-SHA256 node=%s,ts=%s,nonce=%s,sig=%s\n' "$node_id" "$ts" "$nonce" "$sig"
}

# Valida IP literal (IPv4 ou IPv6) sem metacaracteres para transporte LAN do cluster.
_ark_cluster_valid_ip() {
	local ip
	ip="${1:-}"
	[ -n "$ip" ] || return 1
	case "$ip" in
		*[!0-9A-Fa-f:.]*) return 1 ;;
	esac
	printf '%s\n' "$ip" | awk -F. 'NF == 4 { for (i=1;i<=4;i++) if ($i !~ /^[0-9]+$/ || $i+0 < 0 || $i+0 > 255) exit 1; exit 0 } { exit 1 }' && return 0
	printf '%s' "$ip" | grep -Eq '^([0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}$' && return 0
	return 1
}

# Extrai campo string simples de JSON (usa jsonfilter se disponivel, com fallback awk POSIX).
_ark_rrm_json_get_str() {
	local json key val
	json="${1:-}"
	key="${2:-}"
	[ -n "$json" ] && [ -n "$key" ] || return 0
	if command -v jsonfilter >/dev/null 2>&1; then
		val="$(printf '%s' "$json" | jsonfilter -e "@.${key}" 2>/dev/null || true)"
		if [ -n "$val" ]; then
			case "$val" in True) val="true" ;; False) val="false" ;; esac
			printf '%s' "$val"
			return 0
		fi
	fi
	printf '%s' "$json" | awk -v k="$key" '
		{
			pat = "\"" k "\"[[:space:]]*:[[:space:]]*\""
			if (match($0, pat)) {
				rest = substr($0, RSTART + RLENGTH)
				out = ""
				esc = 0
				for (i = 1; i <= length(rest); i++) {
					c = substr(rest, i, 1)
					if (esc) { out = out ((c == "n") ? "\n" : (c == "r") ? "\r" : (c == "t") ? "\t" : c); esc = 0 }
					else if (c == "\\") { esc = 1 }
					else if (c == "\"") { break }
					else { out = out c }
				}
				printf "%s", out
				exit
			}
		}'
}

# Extrai campo numerico ou booleano simples de JSON.
_ark_rrm_json_get_scalar() {
	local json key val
	json="${1:-}"
	key="${2:-}"
	[ -n "$json" ] && [ -n "$key" ] || return 0
	if command -v jsonfilter >/dev/null 2>&1; then
		val="$(printf '%s' "$json" | jsonfilter -e "@.${key}" 2>/dev/null || true)"
		if [ -n "$val" ]; then
			case "$val" in True) val="true" ;; False) val="false" ;; esac
			case "$val" in *[!A-Za-z0-9_.-]*) return 0 ;; esac
			printf '%s' "$val"
			return 0
		fi
	fi
	printf '%s' "$json" | awk -v k="$key" '
		{
			pat = "\"" k "\"[[:space:]]*:[[:space:]]*\"?[-A-Za-z0-9_.]+\"?"
			if (match($0, pat)) {
				s = substr($0, RSTART, RLENGTH)
				sub(/^[^:]*:[[:space:]]*/, "", s)
				gsub(/^"|"$/, "", s)
				printf "%s", s
				exit
			}
		}'
}

_ark_cluster_ca_bundle() {
	local root_p="${ARK_ROOT:-}" m_crt l_crt comb
	m_crt="${root_p}/etc/ark-router/cluster-master.crt"
	l_crt="${root_p}/etc/ark-router/ark-router-ca.crt"
	if [ -s "$m_crt" ] && [ -s "$l_crt" ]; then
		mkdir -p "${root_p}/tmp" 2>/dev/null || true
		comb="${root_p}/tmp/ark-cluster-ca-bundle.pem"
		cat "$m_crt" "$l_crt" > "$comb" 2>/dev/null && printf '%s\n' "$comb" && return 0
	fi
	[ -s "$m_crt" ] && { printf '%s\n' "$m_crt"; return 0; }
	[ -s "$l_crt" ] && { printf '%s\n' "$l_crt"; return 0; }
	return 1
}

ark_cluster_save_master_cert() {
	local raw_pem="${1:-}" root_p="${ARK_ROOT:-}" dst clean_pem
	[ -n "$raw_pem" ] || return 1
	clean_pem="$(printf '%s\n' "$raw_pem" | awk '{gsub(/\\n/,"\n");gsub(/\\r/,"");print}' | awk '
		/-----BEGIN CERTIFICATE-----/ { p=1; print; next }
		/-----END CERTIFICATE-----/   { if(p){ print; got=1 }; p=0; next }
		p && /^[A-Za-z0-9+\/=[:space:]]+$/ { print }
		END { if(!got) exit 1 }' 2>/dev/null || true)"
	printf '%s' "$clean_pem" | grep -q 'BEGIN CERTIFICATE' || return 1
	mkdir -p "${root_p}/etc/ark-router" 2>/dev/null || true
	dst="${root_p}/etc/ark-router/cluster-master.crt"
	printf '%s\n' "$clean_pem" > "${dst}.tmp.$$" 2>/dev/null && chmod 644 "${dst}.tmp.$$" 2>/dev/null && mv -f "${dst}.tmp.$$" "$dst" 2>/dev/null || {
		rm -f "${dst}.tmp.$$" 2>/dev/null || true
		return 1
	}
	return 0
}

# Helper interno HTTP/HTTPS seguro (AUD-003): usa sempre ark_curl_tls / ark_uclient_tls / ark_wget_tls
# com suporte ao CA do cluster (/etc/ark-router/cluster-master.crt + ark-router-ca.crt) sob redirect_https=1.
_ark_cluster_fetch_raw() {
	local scheme url method auth_hdr body_file timeout_s ca_file out rc
	scheme="${1:-http}"; url="${2:-}"; method="${3:-GET}"; auth_hdr="${4:-}"; body_file="${5:-}"; timeout_s="${6:-6}"
	ca_file="$(_ark_cluster_ca_bundle 2>/dev/null || true)"
	out=""; rc=1

	if command -v curl >/dev/null 2>&1; then
		set -- -fsS -m "$timeout_s"
		[ "$scheme" = "https" ] && [ -n "$ca_file" ] && [ -r "$ca_file" ] && set -- --cacert "$ca_file" "$@"
		[ -n "$auth_hdr" ] && set -- "$@" -H "Authorization: ${auth_hdr}"
		[ "$method" = "POST" ] && set -- "$@" -X POST -H "Content-Type: application/json" --data-binary "@${body_file}"
		set -- "$@" "$url"
		if [ "$scheme" = "https" ]; then out="$(ark_curl_tls "$@" 2>/dev/null)" && rc=0
		else out="$(curl "$@" 2>/dev/null)" && rc=0; fi
	elif command -v uclient-fetch >/dev/null 2>&1; then
		set -- -q -T "$timeout_s"
		[ "$scheme" = "https" ] && [ -n "$ca_file" ] && [ -r "$ca_file" ] && set -- --ca-certificate="$ca_file" "$@"
		[ -n "$auth_hdr" ] && set -- "$@" --header="Authorization: ${auth_hdr}"
		[ "$method" = "POST" ] && set -- "$@" --header="Content-Type: application/json" --post-file="$body_file"
		set -- "$@" -O - "$url"
		if [ "$scheme" = "https" ]; then out="$(ark_uclient_tls "$@" 2>/dev/null)" && rc=0
		else out="$(uclient-fetch "$@" 2>/dev/null)" && rc=0; fi
	elif command -v wget >/dev/null 2>&1; then
		set -- -q -T "$timeout_s"
		[ "$scheme" = "https" ] && [ -n "$ca_file" ] && [ -r "$ca_file" ] && set -- --ca-certificate="$ca_file" "$@"
		[ -n "$auth_hdr" ] && set -- "$@" --header="Authorization: ${auth_hdr}"
		[ "$method" = "POST" ] && set -- "$@" --header="Content-Type: application/json" --post-file="$body_file"
		set -- "$@" -O - "$url"
		if [ "$scheme" = "https" ]; then out="$(ark_wget_tls "$@" 2>/dev/null)" && rc=0
		else out="$(wget "$@" 2>/dev/null)" && rc=0; fi
	fi

	[ "$rc" = "0" ] || return 1
	printf '%s\n' "$out"
	return 0
}

# Transporte cliente autenticado ARK-HMAC-SHA256:
# 1) GET ?op=nonce -> 2) assina Authorization: ARK-HMAC-SHA256 -> 3) POST ?op=<op>.
ark_cluster_http_call() {
	local peer_ip method op body_json tok host_url redir_https schemes sc nonce_res nonce chosen_sc
	local body_file body_sha node_id ts auth_hdr resp rc
	peer_ip="${1:-}"
	method="${2:-POST}"
	op="${3:-}"
	body_json="${4:-{}}"

	_ark_cluster_valid_ip "$peer_ip" || return 1
	case "$op" in
		nonce|heartbeat|telemetry|plan_apply|plan_stage|plan_ack|ftsae_sync) ;;
		*) return 1 ;;
	esac
	case "$method" in
		GET|POST) ;;
		*) return 1 ;;
	esac

	case "$peer_ip" in
		*:*) host_url="[${peer_ip}]" ;;
		*) host_url="$peer_ip" ;;
	esac

	redir_https="$(_ark_rrm_uci get uhttpd.main.redirect_https 2>/dev/null || echo '0')"
	if [ "${ARK_CLUSTER_SCHEME:-}" = "https" ] || [ "$redir_https" = "1" ] || [ -s "${ARK_ROOT:-}/etc/ark-router/cluster-master.crt" ]; then
		schemes="https http"
	else
		schemes="http https"
	fi

	nonce_res=""
	nonce=""
	chosen_sc=""
	for sc in $schemes; do
		nonce_res="$(_ark_cluster_fetch_raw "$sc" "${sc}://${host_url}/cgi-bin/ark-cluster-api?op=nonce" "GET" "" "" 5 2>/dev/null || true)"
		nonce="$(_ark_rrm_json_get_str "$nonce_res" "nonce" | tr -cd '0-9a-fA-F')"
		if [ "${#nonce}" -ge 16 ]; then
			chosen_sc="$sc"
			break
		fi
	done

	if [ "$op" = "nonce" ] && [ "$method" = "GET" ]; then
		[ -n "$nonce" ] || return 1
		printf '%s\n' "$nonce_res"
		return 0
	fi
	[ -n "$nonce" ] && [ -n "$chosen_sc" ] || return 1

	tok="${ARK_CLUSTER_TOKEN:-$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)}"
	[ "${#tok}" -ge 12 ] || return 1

	mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
	body_file="${ARK_ROOT:-}/tmp/ark-cluster-req.$$.json"
	( umask 077; printf '%s' "$body_json" > "$body_file" ) || return 1
	body_sha="$(_ark_cluster_sha256_stdin < "$body_file")"
	node_id="$(ark_cluster_node_id)"
	ts="$(date +%s 2>/dev/null || echo 0)"
	auth_hdr="$(ark_cluster_sign_auth_header "$method" "$op" "$node_id" "$ts" "$nonce" "$body_sha" "$tok")" || {
		rm -f "$body_file" 2>/dev/null || true
		return 1
	}

	resp=""
	rc=1
	resp="$(_ark_cluster_fetch_raw "$chosen_sc" "${chosen_sc}://${host_url}/cgi-bin/ark-cluster-api?op=${op}" "$method" "$auth_hdr" "$body_file" 8 2>/dev/null)" && rc=0
	case "$resp" in \{*\}) ;; *) rc=1 ;; esac
	if [ "$rc" != "0" ] && [ "$chosen_sc" = "http" ]; then
		resp="$(_ark_cluster_fetch_raw "https" "https://${host_url}/cgi-bin/ark-cluster-api?op=${op}" "$method" "$auth_hdr" "$body_file" 8 2>/dev/null)" && rc=0
	fi
	rm -f "$body_file" 2>/dev/null || true
	[ "$rc" = "0" ] && [ -n "$resp" ] || return 1
	printf '%s\n' "$resp"
	return 0
}

# ==============================================================================
# REGISTRO DE PEERS (RAM /tmp/ark-cluster-peers.json + UCI OPCIONAL) & HEARTBEAT
# ==============================================================================

_ark_rrm_radio_by_band() {
	local want dev b
	want="${1:-2g}"
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		b="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"
		if [ "$b" = "$want" ]; then
			printf '%s\n' "$dev"
			return 0
		fi
	done
	return 1
}

_ark_rrm_width_from_htmode() {
	case "${1:-}" in
		*320*) printf '320\n' ;;
		*160*) printf '160\n' ;;
		*80*)  printf '80\n' ;;
		*40*)  printf '40\n' ;;
		*)     printf '20\n' ;;
	esac
}

_ark_rrm_radio_ap_ifnames() {
	local radio="${1:-}" ub_w found="" sec dev mode dis ifn seen=" "
	[ -n "$radio" ] || return 1
	if command -v ubus >/dev/null 2>&1; then
		ub_w="$(ubus call network.wireless status 2>/dev/null || true)"
		if [ -n "$ub_w" ]; then
			found="$(printf '%s' "$ub_w" | tr '\n' ' ' | awk -v r="$radio" '{
				s = $0
				pat = "\"" r "\"[[:space:]]*:[[:space:]]*\\{"
				if (!match(s, pat)) exit
				rest = substr(s, RSTART + RLENGTH - 1)
				rd = 0; rblk = ""; in_s = 0; esc = 0
				for (i = 1; i <= length(rest); i++) {
					c = substr(rest, i, 1); rblk = rblk c
					if (esc) { esc = 0; continue }
					if (c == "\\" && in_s) { esc = 1; continue }
					if (c == "\"") { in_s = !in_s; continue }
					if (in_s) continue
					if (c == "{") rd++
					else if (c == "}") { rd--; if (rd == 0) break }
				}
				if (!match(rblk, /"interfaces"[[:space:]]*:[[:space:]]*\[/)) exit
				irest = substr(rblk, RSTART + RLENGTH)
				ad = 1; od = 0; obj = ""; in_s = 0; esc = 0
				for (i = 1; i <= length(irest); i++) {
					c = substr(irest, i, 1)
					if (od > 0) obj = obj c
					if (esc) { esc = 0; continue }
					if (c == "\\" && in_s) { esc = 1; continue }
					if (c == "\"") { in_s = !in_s; continue }
					if (in_s) continue
					if (c == "[" && od == 0) ad++
					else if (c == "]" && od == 0) { ad--; if (ad == 0) break }
					else if (c == "{") { if (od == 0) obj = "{"; od++ }
					else if (c == "}") {
						od--
						if (od == 0) {
							if (obj !~ /"mode"[[:space:]]*:[[:space:]]*"(mesh|sta|adhoc|monitor|wds)"/ && match(obj, /"ifname"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
								fn = substr(obj, RSTART, RLENGTH); sub(/^[^:]*:[[:space:]]*"/, "", fn); sub(/"$/, "", fn)
								if (fn != "") print fn
							}
							obj = ""
						}
					}
				}
			}')"
		fi
	fi
	for ifn in $found; do
		case "$seen" in *" ${ifn} "*) continue ;; esac
		seen="${seen}${ifn} "
		printf '%s\n' "$ifn"
	done
	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		dev="$(_ark_rrm_uci get "wireless.${sec}.device" 2>/dev/null || true)"
		[ "$dev" = "$radio" ] || continue
		dis="$(_ark_rrm_uci get "wireless.${sec}.disabled" 2>/dev/null || echo '0')"
		[ "$dis" = "1" ] && continue
		mode="$(_ark_rrm_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"
		[ "$mode" = "ap" ] || continue
		ifn="$(_ark_rrm_uci get "wireless.${sec}.ifname" 2>/dev/null || true)"
		if [ -n "$ifn" ]; then
			case "$seen" in *" ${ifn} "*) continue ;; esac
			seen="${seen}${ifn} "
			printf '%s\n' "$ifn"
		fi
	done
}

_ark_rrm_radio_ifname() {
	local radio="${1:-}" first_if
	[ -n "$radio" ] || return 1
	first_if="$(_ark_rrm_radio_ap_ifnames "$radio" | head -n 1)"
	[ -n "$first_if" ] && printf '%s\n' "$first_if" || printf '%s\n' "$radio"
	return 0
}

_ark_rrm_detect_backhaul() {
	local sec mode dis dev band
	for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		mode="$(_ark_rrm_uci get "wireless.${sec}.mode" 2>/dev/null || echo 'ap')"
		[ "$mode" = "mesh" ] || continue
		dis="$(_ark_rrm_uci get "wireless.${sec}.disabled" 2>/dev/null || echo '0')"
		[ "$dis" = "1" ] && continue
		dev="$(_ark_rrm_uci get "wireless.${sec}.device" 2>/dev/null || true)"
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '5g')"
		printf 'mesh_80211s|%s\n' "$band"
		return 0
	done
	printf 'wired|\n'
}

_ark_cluster_peers_rebuild_locked() {
	local root_p peers_dir peers_file tmp_f now first f line sec nid hname ip plat bh_t bh_b seen_list safe_id
	root_p="${ARK_ROOT:-}"
	peers_dir="${root_p}/tmp/ark-cluster-peers.d"
	peers_file="${root_p}/tmp/ark-cluster-peers.json"
	tmp_f="${peers_file}.tmp.$$"
	now="$(date +%s 2>/dev/null || echo 0)"
	case "$now" in ''|*[!0-9]*) now=0 ;; esac

	mkdir -p "${root_p}/tmp" "$peers_dir" 2>/dev/null || true
	first=1
	seen_list=" "
	{
		printf '{"ok":true,"updated_at":%s,"peers":[' "$now"
		for f in "${peers_dir}"/*.json; do
			[ -f "$f" ] || continue
			line="$(cat "$f" 2>/dev/null || true)"
			[ -n "$line" ] || continue
			nid="$(_ark_rrm_json_get_str "$line" "node_id")"
			safe_id="$(printf '%s' "$nid" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')"
			[ -n "$safe_id" ] && seen_list="${seen_list}${safe_id} "
			[ "$first" = "1" ] && first=0 || printf ','
			printf '%s' "$line"
		done
		for sec in $(_ark_rrm_uci show equipe_dashboard 2>/dev/null | sed -n 's/^equipe_dashboard\.\([^.=]*\)=cluster_peer$/\1/p'); do
			nid="$(_ark_rrm_uci get "equipe_dashboard.${sec}.node_id" 2>/dev/null || true)"
			[ -n "$nid" ] || continue
			safe_id="$(printf '%s' "$nid" | tr 'A-F' 'a-f' | tr -cd '0-9a-f')"
			case "$seen_list" in
				*" ${safe_id} "*) continue ;;
			esac
			ip="$(_ark_rrm_uci get "equipe_dashboard.${sec}.ip" 2>/dev/null || true)"
			hname="$(_ark_rrm_uci get "equipe_dashboard.${sec}.hostname" 2>/dev/null || echo "$sec")"
			plat="$(_ark_rrm_uci get "equipe_dashboard.${sec}.platform" 2>/dev/null || echo 'mac80211')"
			bh_t="$(_ark_rrm_uci get "equipe_dashboard.${sec}.backhaul_type" 2>/dev/null || echo 'wired')"
			bh_b="$(_ark_rrm_uci get "equipe_dashboard.${sec}.backhaul_band" 2>/dev/null || echo '')"
			[ "$first" = "1" ] && first=0 || printf ','
			printf '{"node_id":"%s","ip":"%s","hostname":"%s","platform":"%s","backhaul_type":"%s","backhaul_band":"%s","uptime":0,"coldboot_busy":false,"plan_epoch":0,"last_seen":0,"online":false,"radios":[]}' \
				"$(json_escape "$nid")" "$(json_escape "$ip")" "$(json_escape "$hname")" \
				"$(json_escape "$plat")" "$(json_escape "$bh_t")" "$(json_escape "$bh_b")"
		done
		printf ']}\n'
	} > "$tmp_f" 2>/dev/null && mv -f "$tmp_f" "$peers_file" 2>/dev/null || rm -f "$tmp_f" 2>/dev/null
}

# Atualiza peer em RAM (/tmp/ark-cluster-peers.json, 0 B Flash). Se persist_uci=1, grava config cluster_peer em UCI.
ark_cluster_peer_upsert() {
	local node_id ip hostname plat bh_type bh_band uptime coldboot plan_epoch radios_json persist_uci w_ft w_wnm
	local root_p lock_dir peers_dir safe_id rec_file tmp_rec now tries uci_sec has_uc
	node_id="$(printf '%s' "${1:-}" | tr 'A-F' 'a-f' | tr -cd '0-9a-f:_-')"
	ip="${2:-}"
	hostname="${3:-}"
	plat="${4:-mac80211}"
	bh_type="${5:-wired}"
	bh_band="${6:-}"
	uptime="${7:-0}"
	coldboot="${8:-false}"
	plan_epoch="${9:-0}"
	radios_json="${10:-[]}"
	persist_uci="${11:-0}"
	case "${12:-false}" in true|1) w_ft="true" ;; *) w_ft="false" ;; esac
	case "${13:-false}" in true|1) w_wnm="true" ;; *) w_wnm="false" ;; esac

	[ -n "$node_id" ] || return 1
	case "$uptime" in ''|*[!0-9]*) uptime=0 ;; esac
	case "$plan_epoch" in ''|*[!0-9]*) plan_epoch=0 ;; esac
	case "$coldboot" in true|1) coldboot="true" ;; *) coldboot="false" ;; esac
	case "$radios_json" in \[*\]) ;; *) radios_json="[]" ;; esac
	[ -n "$hostname" ] || hostname="sat-${node_id}"

	root_p="${ARK_ROOT:-}"
	lock_dir="${root_p}/tmp/ark-cluster-peers.lock"
	peers_dir="${root_p}/tmp/ark-cluster-peers.d"
	safe_id="$(printf '%s' "$node_id" | tr -cd '0-9a-f_-')"
	[ -n "$safe_id" ] || safe_id="peer"
	now="$(date +%s 2>/dev/null || echo 0)"
	case "$now" in ''|*[!0-9]*) now=0 ;; esac

	mkdir -p "${root_p}/tmp" "$peers_dir" 2>/dev/null || true
	tries=0
	while ! ark_try_lock_dir "$lock_dir"; do
		tries=$((tries + 1))
		[ "$tries" -ge 15 ] && return 1
		sleep 1
	done

	rec_file="${peers_dir}/${safe_id}.json"
	tmp_rec="${rec_file}.tmp.$$"
	printf '{"node_id":"%s","ip":"%s","hostname":"%s","platform":"%s","backhaul_type":"%s","backhaul_band":"%s","uptime":%s,"coldboot_busy":%s,"plan_epoch":%s,"last_seen":%s,"online":true,"wpad_ft_sae":%s,"wpad_wnm":%s,"radios":%s}' \
		"$(json_escape "$node_id")" "$(json_escape "$ip")" "$(json_escape "$hostname")" "$(json_escape "$plat")" \
		"$(json_escape "$bh_type")" "$(json_escape "$bh_band")" "$uptime" "$coldboot" "$plan_epoch" "$now" \
		"$w_ft" "$w_wnm" "$radios_json" > "$tmp_rec" 2>/dev/null && mv -f "$tmp_rec" "$rec_file" 2>/dev/null || rm -f "$tmp_rec" 2>/dev/null

	_ark_cluster_peers_rebuild_locked
	rm -f "$lock_dir/pid" 2>/dev/null || true
	rmdir "$lock_dir" 2>/dev/null || rm -rf "$lock_dir" 2>/dev/null || true

	if [ "$persist_uci" = "1" ]; then
		uci_sec="sat_$(printf '%s' "$node_id" | tr -cd '0-9a-f' | head -c 16)"
		mkdir -p "${root_p}/etc/config" 2>/dev/null || true
		[ -f "${root_p}/etc/config/equipe_dashboard" ] || touch "${root_p}/etc/config/equipe_dashboard" 2>/dev/null || true
		has_uc=0
		command -v ucode >/dev/null 2>&1 && has_uc=1
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}=cluster_peer"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.node_id=${node_id}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.hostname=${hostname}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.ip=${ip}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.platform=${plat}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.backhaul_type=${bh_type}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.backhaul_band=${bh_band}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.has_ucode=${has_uc}"
		_ark_rrm_uci set "equipe_dashboard.${uci_sec}.paired_at=${now}"
		_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
		_ark_rrm_protect_dashboard_cfg
	fi
	return 0
}

# Imprime JSON atualizado dos peers do cluster a partir de RAM (/tmp/ark-cluster-peers.json).
ark_cluster_peers_json() {
	local root_p peers_file raw
	root_p="${ARK_ROOT:-}"
	peers_file="${root_p}/tmp/ark-cluster-peers.json"
	if [ -s "$peers_file" ]; then
		raw="$(cat "$peers_file" 2>/dev/null || true)"
		case "$raw" in
			\{*\"peers\"*\})
				printf '%s\n' "$raw"
				return 0
				;;
		esac
	fi
	printf '{"ok":true,"updated_at":0,"peers":[]}\n'
	return 0
}

_ark_rrm_wpad_caps_bool() {
	local caps f w
	[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm_adv.sh" ] || { printf 'false|false\n'; return 0; }
	. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm_adv.sh"
	caps="$(ark_adv_wpad_caps)"; f="$(printf '%s' "$caps" | cut -d'|' -f1)"; w="$(printf '%s' "$caps" | cut -d'|' -f2)"
	printf '%s|%s\n' "$([ "$f" = "1" ] && echo true || echo false)" "$([ "$w" = "1" ] && echo true || echo false)"
}

# Envia heartbeat autenticado (ARK-HMAC-SHA256) deste no para o Roteador Mestre.
ark_cluster_send_heartbeat() {
	local master_ip node_id hname up_sec plat coldboot bh bh_type bh_band plan_epoch radios_json payload wcaps w_ft w_wnm
	master_ip="${1:-$(_ark_cluster_resolve_master_ip 2>/dev/null || true)}"
	_ark_cluster_valid_ip "$master_ip" || return 1

	node_id="$(ark_cluster_node_id)"
	hname="$(_ark_rrm_uci get system.@system[0].hostname 2>/dev/null || hostname 2>/dev/null || echo 'ARK-AP')"
	up_sec=0
	if [ -r "${ARK_ROOT:-}/proc/uptime" ]; then
		up_sec="$(awk '{print int($1)}' "${ARK_ROOT:-}/proc/uptime" 2>/dev/null || echo 0)"
	elif [ -r /proc/uptime ]; then
		up_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)"
	fi
	case "$up_sec" in ''|*[!0-9]*) up_sec=0 ;; esac

	plat="mac80211"
	coldboot="false"
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		plat="qsdk"
		if command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; then
			coldboot="true"
		fi
	fi
	bh="$(_ark_rrm_detect_backhaul)"
	bh_type="${bh%%|*}"
	bh_band="${bh#*|}"
	plan_epoch="$(cat "${ARK_ROOT:-}/tmp/ark-rrm-plan.epoch" 2>/dev/null || echo 0)"
	case "$plan_epoch" in ''|*[!0-9]*) plan_epoch=0 ;; esac

	wcaps="$(_ark_rrm_wpad_caps_bool)"; w_ft="${wcaps%%|*}"; w_wnm="${wcaps#*|}"
	radios_json="$(_ark_rrm_local_radios_compact_json "$coldboot")"
	payload="$(printf '{"node_id":"%s","hostname":"%s","platform":"%s","backhaul_type":"%s","backhaul_band":"%s","uptime":%s,"coldboot_busy":%s,"plan_epoch":%s,"wpad_ft_sae":%s,"wpad_wnm":%s,"radios":%s}' \
		"$(json_escape "$node_id")" "$(json_escape "$hname")" "$(json_escape "$plat")" \
		"$(json_escape "$bh_type")" "$(json_escape "$bh_band")" "$up_sec" "$coldboot" "$plan_epoch" "$w_ft" "$w_wnm" "$radios_json")"

	ark_cluster_http_call "$master_ip" "POST" "heartbeat" "$payload"
}

# ==============================================================================
# COLETA DE TELEMETRIA RF LOCAL (mac80211 + Ultra-Lite + QSDK com guarda coldboot)
# ==============================================================================

# Parser compartilhado de iwinfo info -> ch|freq|tx|noise|bssid|ht
_ark_rrm_parse_iwinfo() {
	awk '
		/Channel:/ {
			if (match($0,/Channel:[[:space:]]*[0-9]+/)) { v=substr($0,RSTART,RLENGTH); sub(/^Channel:[[:space:]]*/,"",v); if (v+0>0) ch=v }
			if (match($0,/[0-9]+\.[0-9]+[[:space:]]*GHz/)) { f=substr($0,RSTART,RLENGTH); sub(/[^0-9.].*$/,"",f); fq=int((f+0)*1000+0.5) }
		}
		/Tx-Power:/ { if (match($0,/Tx-Power:[[:space:]]*[0-9]+/)) { v=substr($0,RSTART,RLENGTH); sub(/^Tx-Power:[[:space:]]*/,"",v); tx=v } }
		/Noise:/ { if (match($0,/Noise:[[:space:]]*-[0-9]+/)) { v=substr($0,RSTART,RLENGTH); sub(/^Noise:[[:space:]]*/,"",v); ns=v } }
		/Access Point:/ { bssid=tolower($3) }
		/HT Mode:/ { if (match($0,/HT Mode:[[:space:]]*[A-Za-z0-9_+-]+/)) { v=substr($0,RSTART,RLENGTH); sub(/^HT Mode:[[:space:]]*/,"",v); if (v!="NOHT"&&v!="unknown") ht=v } }
		END { printf "%s|%d|%s|%s|%s|%s\n", ch, fq+0, tx, ns, bssid, ht }'
}

# Parser compartilhado de iw station dump -> linha 1: stations JSON; linha 2: chd JSON
_ark_rrm_parse_stations_and_chd() {
	awk '
		function flush(   s, fpct, rpct, risk) {
			if (mac == "") return
			cnt++
			s = (sig_avg != 0) ? sig_avg : sig
			if (s != 0 && (min_s == 0 || s < min_s)) min_s = s
			fpct = (txp > 0) ? (txf * 100.0 / txp) : 0
			rpct = (txp > 0) ? (txr * 100.0 / txp) : 0
			if (txp >= 50 && fpct > max_f) max_f = fpct
			risk = 0
			if (s != 0 && s < -75) { risk=1; veto=1; if (rsn=="") rsn="STA " mac " RSSI " s " dBm" }
			else if (txp >= 50 && fpct >= 5.0) { risk=1; veto=1; if (rsn=="") rsn=sprintf("STA %s tx_failed %.1f%%", mac, fpct) }
			else if (txp >= 50 && rpct >= 15.0) { risk=1; veto=1; if (rsn=="") rsn=sprintf("STA %s retries %.1f%%", mac, rpct) }
			else if (mcs >= 0 && mcs <= 4) { risk=1; veto=1; if (rsn=="") rsn="STA " mac " MCS " mcs }
			if (!first) stas = stas ","; first = 0
			stas = stas sprintf("{\"mac\":\"%s\",\"signal_dbm\":%d,\"signal_avg\":%d,\"tx_packets\":%.0f,\"tx_retries\":%.0f,\"tx_failed\":%.0f,\"tx_bitrate\":%.1f,\"mcs\":%d,\"chd_risk\":%s}", mac, sig, s, txp, txr, txf, br, mcs, (risk ? "true" : "false"))
		}
		BEGIN { stas="["; first=1; mac=""; cnt=0; min_s=0; max_f=0; veto=0; rsn="" }
		/^Station / { flush(); mac=tolower($2); sig=0; sig_avg=0; txp=0; txr=0; txf=0; br=0; mcs=-1; next }
		/signal avg:/ { sig_avg = $3 + 0 }
		/signal:/ && !/signal avg:/ { sig = $2 + 0 }
		/tx packets:/ { txp = $3 + 0 }
		/tx retries:/ { txr = $3 + 0 }
		/tx failed:/ { txf = $3 + 0 }
		/tx bitrate:/ {
			br = $3 + 0
			if (match($0, /MCS[[:space:]]+[0-9]+/)) { m=substr($0,RSTART,RLENGTH); sub(/^MCS[[:space:]]+/,"",m); mcs=m+0 }
		}
		END {
			flush(); gsub(/"/, "", rsn)
			printf "%s]\n{\"sta_count\":%d,\"min_signal_avg\":%d,\"max_tx_failed_pct\":%.1f,\"chd_veto\":%s,\"chd_reason\":\"%s\"}\n", stas, cnt, min_s, max_f, (veto ? "true" : "false"), rsn
		}'
}

# Coleta compacta dos radios locais (para status RPC e heartbeat; nunca roda scan ativo).
_ark_rrm_local_radios_compact_json() {
	local coldboot_flag dev band ifn uci_ch uci_ht uci_tx width info_out parsed live_ch live_tx live_ht live_bssid eirp
	local first_r chd_veto chd_reason sta_out parsed_sta chd_line ap_ifs ap_if
	coldboot_flag="${1:-false}"
	first_r=1
	printf '['
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"
		ifn="$(_ark_rrm_radio_ifname "$dev" 2>/dev/null || echo "$dev")"
		uci_ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || echo '0')"
		uci_ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || echo 'HE20')"
		uci_tx="$(_ark_rrm_uci get "wireless.${dev}.txpower" 2>/dev/null || echo '')"
		live_ch="$uci_ch"; live_ht="$uci_ht"; live_tx="$uci_tx"; live_bssid=""; chd_veto="false"; chd_reason=""

		if [ "$coldboot_flag" != "true" ] && command -v iwinfo >/dev/null 2>&1; then
			info_out="$(iwinfo "$ifn" info 2>/dev/null || iwinfo "$dev" info 2>/dev/null || true)"
			if [ -n "$info_out" ]; then
				parsed="$(printf '%s\n' "$info_out" | _ark_rrm_parse_iwinfo)"
				[ -n "$(printf '%s' "$parsed" | cut -d'|' -f1)" ] && live_ch="$(printf '%s' "$parsed" | cut -d'|' -f1)"
				[ -n "$(printf '%s' "$parsed" | cut -d'|' -f3)" ] && live_tx="$(printf '%s' "$parsed" | cut -d'|' -f3)"
				[ -n "$(printf '%s' "$parsed" | cut -d'|' -f5)" ] && live_bssid="$(printf '%s' "$parsed" | cut -d'|' -f5)"
				[ -n "$(printf '%s' "$parsed" | cut -d'|' -f6)" ] && live_ht="$(printf '%s' "$parsed" | cut -d'|' -f6)"
			fi
		fi
		[ -z "$live_bssid" ] && [ -r "${ARK_ROOT:-}/sys/class/net/${ifn}/address" ] && read -r live_bssid < "${ARK_ROOT:-}/sys/class/net/${ifn}/address" 2>/dev/null || true
		live_bssid="$(printf '%s' "$live_bssid" | tr 'A-F' 'a-f')"
		if [ "$coldboot_flag" != "true" ] && command -v iw >/dev/null 2>&1 && ! { command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; }; then
			ap_ifs="$(_ark_rrm_radio_ap_ifnames "$dev")"; [ -n "$ap_ifs" ] || ap_ifs="$ifn"
			sta_out=""
			for ap_if in $ap_ifs; do
				sta_out="${sta_out}${sta_out:+
}$(iw dev "$ap_if" station dump 2>/dev/null || true)"
			done
			if [ -n "$sta_out" ]; then
				parsed_sta="$(printf '%s\n' "$sta_out" | _ark_rrm_parse_stations_and_chd)"
				chd_line="$(printf '%s\n' "$parsed_sta" | sed -n '2p')"
				[ "$(_ark_rrm_json_get_scalar "$chd_line" "chd_veto")" = "true" ] && chd_veto="true"
				chd_reason="$(_ark_rrm_json_get_str "$chd_line" "chd_reason")"
			fi
		fi

		case "$live_ch" in ''|*[!0-9]*) live_ch=0 ;; esac
		width="$(_ark_rrm_width_from_htmode "$live_ht")"
		case "$live_tx" in ''|*[!0-9]*) case "$band" in 2g) live_tx=17 ;; 5g) live_tx=20 ;; *) live_tx=23 ;; esac ;; esac
		eirp=$((live_tx + 3))
		[ "$first_r" = "1" ] && first_r=0 || printf ','
		printf '{"band":"%s","uci_radio":"%s","ifname":"%s","bssid":"%s","channel":%s,"width":%s,"htmode":"%s","txpower":%s,"eirp":%s,"chd_veto":%s,"chd_reason":"%s"}' \
			"$band" "$(json_escape "$dev")" "$(json_escape "$ifn")" "$(json_escape "$live_bssid")" "$live_ch" "$width" \
			"$(json_escape "$live_ht")" "$live_tx" "$eirp" "$chd_veto" "$(json_escape "$chd_reason")"
	done
	printf ']'
}

# Coleta telemetria RF completa local (survey busy/tx/active, freqlist, txpowerlist, station dump/CHD, scan opcional).
# Respeita estritamente ark_qca_coldboot_busy() em Qualcomm QSDK.
ark_rrm_collect_local_telemetry() {
	local scan_mode node_id hname up_sec plat coldboot bh bh_type bh_band wcaps w_ft w_wnm
	local dev band ifn cc uci_ch uci_ht uci_tx width live_ch live_freq live_tx live_noise live_bssid live_ht
	local info_out parsed freq_out tx_out survey_out sta_out parsed_sta scan_out assoc_out ap_ifs ap_if
	local freq_json tx_max tx_parsed survey_json sta_json chd_json scan_json first_r
	scan_mode="${1:-none}"
	node_id="$(ark_cluster_node_id)"
	hname="$(_ark_rrm_uci get system.@system[0].hostname 2>/dev/null || hostname 2>/dev/null || echo 'ARK-Router')"
	up_sec=0
	if [ -r "${ARK_ROOT:-}/proc/uptime" ]; then up_sec="$(awk '{print int($1)}' "${ARK_ROOT:-}/proc/uptime" 2>/dev/null || echo 0)"
	elif [ -r /proc/uptime ]; then up_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || echo 0)"; fi
	case "$up_sec" in ''|*[!0-9]*) up_sec=0 ;; esac

	plat="mac80211"; coldboot="false"
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		plat="qsdk"
		command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy && coldboot="true"
	fi
	bh="$(_ark_rrm_detect_backhaul)"; bh_type="${bh%%|*}"; bh_band="${bh#*|}"
	wcaps="$(_ark_rrm_wpad_caps_bool)"; w_ft="${wcaps%%|*}"; w_wnm="${wcaps#*|}"

	printf '{"ok":true,"node_id":"%s","hostname":"%s","platform":"%s","coldboot_busy":%s,"uptime":%s,"backhaul_type":"%s","backhaul_band":"%s","wpad_ft_sae":%s,"wpad_wnm":%s,"radios":[' \
		"$(json_escape "$node_id")" "$(json_escape "$hname")" "$plat" "$coldboot" "$up_sec" \
		"$(json_escape "$bh_type")" "$(json_escape "$bh_band")" "$w_ft" "$w_wnm"

	first_r=1
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"
		case "$band" in 2g) tx_max=20 ;; *) tx_max=24 ;; esac
		ifn="$(_ark_rrm_radio_ifname "$dev" 2>/dev/null || echo "$dev")"
		cc="$(_ark_rrm_uci get "wireless.${dev}.country" 2>/dev/null || echo 'BR')"
		uci_ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || echo '0')"
		uci_ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || echo 'HE20')"
		uci_tx="$(_ark_rrm_uci get "wireless.${dev}.txpower" 2>/dev/null || echo '')"
		live_ch="$uci_ch"; live_ht="$uci_ht"; live_tx="$uci_tx"; live_freq=0; live_noise=-95; live_bssid=""
		freq_json="[]"; survey_json='{"active_ms":0,"busy_ms":0,"tx_ms":0,"rx_ms":0,"noise_dbm":-95}'
		sta_json="[]"; chd_json='{"sta_count":0,"chd_veto":false,"chd_reason":""}'; scan_json="[]"

		if [ "$coldboot" != "true" ]; then
			if command -v iwinfo >/dev/null 2>&1; then
				info_out="$(iwinfo "$ifn" info 2>/dev/null || iwinfo "$dev" info 2>/dev/null || true)"
				if [ -n "$info_out" ]; then
					parsed="$(printf '%s\n' "$info_out" | _ark_rrm_parse_iwinfo)"
					[ -n "$(printf '%s' "$parsed" | cut -d'|' -f1)" ] && live_ch="$(printf '%s' "$parsed" | cut -d'|' -f1)"
					live_freq="$(printf '%s' "$parsed" | cut -d'|' -f2)"
					[ -n "$(printf '%s' "$parsed" | cut -d'|' -f3)" ] && live_tx="$(printf '%s' "$parsed" | cut -d'|' -f3)"
					[ -n "$(printf '%s' "$parsed" | cut -d'|' -f4)" ] && live_noise="$(printf '%s' "$parsed" | cut -d'|' -f4)"
					live_bssid="$(printf '%s' "$parsed" | cut -d'|' -f5)"
					[ -n "$(printf '%s' "$parsed" | cut -d'|' -f6)" ] && live_ht="$(printf '%s' "$parsed" | cut -d'|' -f6)"
				fi
				freq_out="$(iwinfo "$ifn" freqlist 2>/dev/null || iwinfo "$dev" freqlist 2>/dev/null || true)"
				[ -n "$freq_out" ] && freq_json="$(printf '%s\n' "$freq_out" | awk 'BEGIN{printf"[";f=1}{l=tolower($0);if(l~/no[- ]ir|disabled|restricted/)next;if(match(l,/\(channel[[:space:]]+[0-9]+\)/)){c=substr(l,RSTART,RLENGTH);gsub(/[^0-9]/,"",c);if(c!=""&&!s[c]++){if(!f)printf",";f=0;printf"%d",c+0}}}END{printf"]"}')"
				tx_out="$(iwinfo "$ifn" txpowerlist 2>/dev/null || iwinfo "$dev" txpowerlist 2>/dev/null || true)"
				if [ -n "$tx_out" ]; then
					tx_parsed="$(printf '%s\n' "$tx_out" | _ark_rrm_parse_txpower_max)"
					case "$tx_parsed" in ''|*[!0-9]*) ;; *) [ "$tx_parsed" -gt 0 ] && tx_max="$tx_parsed" ;; esac
				fi
			fi

			if [ "$plat" = "mac80211" ] && command -v iw >/dev/null 2>&1; then
				survey_out="$(iw dev "$ifn" survey dump 2>/dev/null || true)"
				[ -n "$survey_out" ] && survey_json="$(printf '%s\n' "$survey_out" | awk '/Survey data/{u=0;a=0;b=0;t=0;r=0;n=-95}/\[in use\]/{u=1}/noise:/&&u{n=$2+0}/channel active time:/&&u{a=$4+0}/channel busy time:/&&u{b=$4+0}/channel transmit time:/&&u{t=$4+0}/channel receive time:/&&u{r=$4+0}END{printf"{\"active_ms\":%.0f,\"busy_ms\":%.0f,\"tx_ms\":%.0f,\"rx_ms\":%.0f,\"noise_dbm\":%d}",a+0,b+0,t+0,r+0,n+0}')"
				ap_ifs="$(_ark_rrm_radio_ap_ifnames "$dev")"; [ -n "$ap_ifs" ] || ap_ifs="$ifn"
				sta_out=""
				for ap_if in $ap_ifs; do
					sta_out="${sta_out}${sta_out:+
}$(iw dev "$ap_if" station dump 2>/dev/null || true)"
				done
				if [ -n "$sta_out" ]; then
					parsed_sta="$(printf '%s\n' "$sta_out" | _ark_rrm_parse_stations_and_chd)"
					sta_json="$(printf '%s\n' "$parsed_sta" | sed -n '1p')"
					chd_json="$(printf '%s\n' "$parsed_sta" | sed -n '2p')"
				fi
				scan_out=""
				[ "$scan_mode" = "passive" ] && scan_out="$(iw dev "$ifn" scan dump 2>/dev/null || true)"
				[ "$scan_mode" = "active" ] && scan_out="$(iw dev "$ifn" scan ap-force 2>/dev/null || iw dev "$ifn" scan dump 2>/dev/null || true)"
				[ -n "$scan_out" ] && scan_json="$(printf '%s\n' "$scan_out" | awk 'function e(){if(b=="")return;gsub(/["\\]/,"",s);if(!f)printf",";f=0;printf"{\"bssid\":\"%s\",\"freq\":%d,\"signal_dbm\":%d,\"ssid\":\"%s\"}",b,q,g,s}BEGIN{printf"[";f=1;b=""}/^BSS /{e();b=tolower($2);sub(/\(.*/,"",b);q=0;g=-95;s="";next}/^[[:space:]]*freq:/{q=$2+0}/^[[:space:]]*signal:/{g=int($2+0)}/^[[:space:]]*SSID:/{s=$0;sub(/^[[:space:]]*SSID:[[:space:]]*/,"",s)}END{e();printf"]"}')"
			elif command -v iwinfo >/dev/null 2>&1; then
				ap_ifs="$(_ark_rrm_radio_ap_ifnames "$dev")"; [ -n "$ap_ifs" ] || ap_ifs="$ifn"
				assoc_out=""
				for ap_if in $ap_ifs; do
					assoc_out="${assoc_out}${assoc_out:+
}$(iwinfo "$ap_if" assoclist 2>/dev/null || true)"
				done
				[ -n "$assoc_out" ] && sta_json="$(printf '%s\n' "$assoc_out" | awk 'BEGIN{printf"[";f=1}/^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}/{m=tolower($1);s=$2+0;if(!f)printf",";f=0;printf"{\"mac\":\"%s\",\"signal_dbm\":%d,\"signal_avg\":%d,\"tx_packets\":0,\"tx_retries\":0,\"tx_failed\":0,\"tx_bitrate\":0.0,\"mcs\":-1,\"chd_risk\":%s}",m,s,s,(s< -75?"true":"false")}END{printf"]"}')"
			fi
		fi

		case "$live_ch" in ''|*[!0-9]*) live_ch=0 ;; esac
		case "$live_freq" in ''|*[!0-9]*) live_freq=0 ;; esac
		case "$live_noise" in ''|*[!0-9-]*) live_noise=-95 ;; esac
		case "$live_tx" in ''|*[!0-9]*) case "$band" in 2g) live_tx=17 ;; 5g) live_tx=20 ;; *) live_tx=23 ;; esac ;; esac
		width="$(_ark_rrm_width_from_htmode "$live_ht")"

		[ "$first_r" = "1" ] && first_r=0 || printf ','
		printf '{"uci_radio":"%s","ifname":"%s","band":"%s","country":"%s","bssid":"%s","channel":%s,"freq_mhz":%s,"htmode":"%s","width_mhz":%s,"txpower":%s,"eirp":%s,"txpower_max":%s,"noise_dbm":%s,"freqlist":%s,"survey":%s,"stations":%s,"chd":%s,"scan":%s}' \
			"$(json_escape "$dev")" "$(json_escape "$ifn")" "$band" "$(json_escape "$cc")" \
			"$(json_escape "$live_bssid")" "$live_ch" "$live_freq" "$(json_escape "$live_ht")" \
			"$width" "$live_tx" "$((live_tx + 3))" "$tx_max" "$live_noise" \
			"$freq_json" "$survey_json" "$sta_json" "$chd_json" "$scan_json"
	done
	printf ']}\n'
}

# ==============================================================================
# APLICACAO AO VIVO: TX POWER (ISSUE #22855 + THROTTLE FLASH >= 6h), CSA & ROLLBACK
# ==============================================================================

# Registra snapshot saved_txpower_<band> antes de alterar TX via rrm/ark-rrmd (se ainda nao existir).
ark_rrm_snap_tx() {
	local uci_radio band root_p saved_key cur_tx do_commit
	uci_radio="${1:-}"
	band="${2:-}"
	do_commit="${3:-1}"
	[ -n "$uci_radio" ] || return 1
	[ -n "$band" ] || band="$(_ark_roaming_radio_band "$uci_radio" 2>/dev/null || echo '2g')"
	case "$band" in 2g|5g|6g) ;; *) return 0 ;; esac
	root_p="${ARK_ROOT:-}"
	mkdir -p "${root_p}/etc/config" 2>/dev/null || true
	[ -f "${root_p}/etc/config/equipe_dashboard" ] || touch "${root_p}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_rrm_uci set equipe_dashboard.wifi=settings 2>/dev/null || true
	saved_key="equipe_dashboard.wifi.saved_txpower_${band}"
	if [ -z "$(_ark_rrm_uci get "$saved_key" 2>/dev/null || true)" ]; then
		cur_tx="$(_ark_rrm_uci get "wireless.${uci_radio}.txpower" 2>/dev/null || true)"
		_ark_rrm_uci set "${saved_key}=${cur_tx:-__unset__}"
		if [ "$do_commit" = "1" ]; then
			_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
			_ark_rrm_protect_dashboard_cfg
		fi
	fi
}

# Aplica potencia TX ao vivo sem queda (iw mBm em mac80211, iwconfig/cfg80211tool em QSDK).
# Garante piso >= 1 dBm (Issue #22855), snapshot saved_txpower_* e throttle de escrita Flash >= 6h.
ark_rrm_apply_live_txpower() {
	local uci_radio ifname req_dbm force_commit band clamped_dbm cur_tx saved_key
	local root_p ts_file min_sec now last_ts cur_hr q_hr should_commit is_qsdk
	uci_radio="${1:-}"
	ifname="${2:-}"
	req_dbm="${3:-17}"
	force_commit="${4:-0}"

	[ -n "$uci_radio" ] || return 1
	[ -n "$ifname" ] || ifname="$(_ark_rrm_radio_ifname "$uci_radio" 2>/dev/null || echo "$uci_radio")"

	is_qsdk=0
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		is_qsdk=1
		if command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; then
			return 2
		fi
	fi

	band="$(_ark_roaming_radio_band "$uci_radio" 2>/dev/null || echo '2g')"
	clamped_dbm="$(ark_rrm_clamp_txpower "$uci_radio" "$band" "$req_dbm")"
	[ "$clamped_dbm" -lt 1 ] && clamped_dbm=1

	# 1. Aplicacao ao vivo sem derrubar clientes
	if [ "$is_qsdk" = "1" ]; then
		if command -v iwconfig >/dev/null 2>&1; then
			iwconfig "$ifname" txpower "$clamped_dbm" >/dev/null 2>&1 || true
		elif command -v cfg80211tool >/dev/null 2>&1; then
			cfg80211tool "$uci_radio" txpow "$clamped_dbm" >/dev/null 2>&1 || true
		fi
	else
		if command -v iw >/dev/null 2>&1; then
			iw dev "$ifname" set txpower fixed "$((clamped_dbm * 100))" >/dev/null 2>&1 || return 1
		fi
	fi

	# 2. Throttle de escrita em Flash (>= 6h = 21600s, ou force_commit=1, ou janela quiet_hour)
	root_p="${ARK_ROOT:-}"
	ts_file="${root_p}/tmp/ark-rrm-txcommit.ts"
	min_sec="${ARK_RRM_TXCOMMIT_MIN_SEC:-21600}"
	case "$min_sec" in ''|*[!0-9]*) min_sec=21600 ;; esac
	now="${ARK_RRM_NOW_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	case "$now" in ''|*[!0-9]*) now=0 ;; esac
	last_ts=0
	[ -r "$ts_file" ] && read -r last_ts < "$ts_file" 2>/dev/null || last_ts=0
	case "$last_ts" in ''|*[!0-9]*) last_ts=0 ;; esac

	cur_hr="$(date +%H 2>/dev/null || echo '99')"
	q_hr="$(_ark_rrm_uci get equipe_dashboard.rrm.quiet_hour 2>/dev/null || echo '03:00')"
	q_hr="${q_hr%%:*}"

	should_commit=0
	if [ "$force_commit" = "1" ] || [ "$last_ts" -eq 0 ] || [ "$cur_hr" = "$q_hr" ]; then
		should_commit=1
	elif [ "$now" -ge "$last_ts" ] && [ $((now - last_ts)) -ge "$min_sec" ]; then
		should_commit=1
	fi

	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	if [ "$should_commit" = "1" ]; then
		ark_rrm_snap_tx "$uci_radio" "$band" 0
		_ark_rrm_uci set "wireless.${uci_radio}.txpower=${clamped_dbm}"
		_ark_rrm_uci commit wireless 2>/dev/null || true
		_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
		_ark_rrm_protect_dashboard_cfg
		printf '%s\n' "$now" > "$ts_file" 2>/dev/null || true
		rm -f "${root_p}/tmp/ark-rrm-txpending.${uci_radio}" 2>/dev/null || true
	else
		printf '%s\n' "$clamped_dbm" > "${root_p}/tmp/ark-rrm-txpending.${uci_radio}" 2>/dev/null || true
	fi
	return 0
}

# Calcula center_freq1 (MHz) e sec_channel_offset para CSA ubus hostapd.switch_chan.
_ark_rrm_csa_center_freq() {
	local ch freq width cf1 sec_off base
	ch="${1:-36}"; freq="${2:-5180}"; width="${3:-80}"; cf1="$freq"; sec_off=0
	if [ "$freq" -lt 3000 ]; then
		if [ "$width" -ge 40 ]; then
			[ "$ch" -le 7 ] && { sec_off=1; cf1=$((freq + 10)); } || { sec_off=-1; cf1=$((freq - 10)); }
		fi
	elif [ "$freq" -lt 5900 ]; then
		case "$ch" in 36|44|52|60|100|108|116|124|132|140|149|157) sec_off=1 ;; *) sec_off=-1 ;; esac
		case "$width" in
			40) [ "$sec_off" = "1" ] && cf1=$((freq + 10)) || cf1=$((freq - 10)) ;;
			80) case "$ch" in 36|40|44|48) cf1=5210 ;; 52|56|60|64) cf1=5290 ;; 100|104|108|112) cf1=5530 ;; 116|120|124|128) cf1=5610 ;; 132|136|140|144) cf1=5690 ;; 149|153|157|161) cf1=5775 ;; esac ;;
			160) case "$ch" in 36|40|44|48|52|56|60|64) cf1=5250 ;; 100|104|108|112|116|120|124|128) cf1=5570 ;; esac ;;
			*) sec_off=0 ;;
		esac
	else
		sec_off=1
		case "$width" in
			40)  base=$(( ((ch - 1) / 8) * 8 + 3 )); cf1=$((5950 + base * 5)); [ "$ch" -ge "$base" ] && sec_off=-1 ;;
			80)  base=$(( ((ch - 1) / 16) * 16 + 7 )); cf1=$((5950 + base * 5)) ;;
			160) base=$(( ((ch - 1) / 32) * 32 + 15 )); cf1=$((5950 + base * 5)) ;;
			320) base=$(( ((ch - 1) / 64) * 64 + 31 )); cf1=$((5950 + base * 5)) ;;
			*)   sec_off=0 ;;
		esac
	fi
	printf '%s|%s\n' "$cf1" "$sec_off"
}

# Aplica troca de canal via CSA sem queda (ubus hostapd.<if> switch_chan, bcn_count=5),
# valida via iwinfo e persiste UCI SEM wifi reload; recua com seguranca para wifi reconf/reload se necessario.
ark_rrm_apply_csa() {
	local ifname uci_radio channel freq_mhz width_mhz bcn_count
	local cur_ch cur_ht cur_w new_ht ubus_sig cf_pair cf1 sec_off payload csa_ok live_out live_ch is_qsdk csa_blocked hopts
	ifname="${1:-}"; uci_radio="${2:-}"; channel="${3:-}"; freq_mhz="${4:-0}"; width_mhz="${5:-80}"; bcn_count="${6:-5}"
	[ -n "$uci_radio" ] || return 1
	[ -n "$ifname" ] || ifname="$(_ark_rrm_radio_ifname "$uci_radio" 2>/dev/null || echo "$uci_radio")"
	case "$channel" in ''|*[!0-9]*) return 1 ;; esac
	case "$freq_mhz" in ''|*[!0-9]*) freq_mhz=0 ;; esac
	case "$width_mhz" in ''|*[!0-9]*) width_mhz=80 ;; esac
	case "$bcn_count" in ''|*[!0-9]*) bcn_count=5 ;; esac

	is_qsdk=0
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		is_qsdk=1
		command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy && return 2
	fi
	if [ "$freq_mhz" -eq 0 ]; then
		if [ "$channel" -ge 1 ] && [ "$channel" -le 13 ]; then freq_mhz=$((2407 + channel * 5))
		elif [ "$channel" -eq 14 ]; then freq_mhz=2484
		elif [ "$(_ark_roaming_radio_band "$uci_radio" 2>/dev/null || echo '5g')" = "6g" ]; then freq_mhz=$((5950 + channel * 5))
		else freq_mhz=$((5000 + channel * 5)); fi
	fi

	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_dashboard" ] || touch "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
	_ark_rrm_uci set equipe_dashboard.rrm=rrm 2>/dev/null || true
	cur_ch="$(_ark_rrm_uci get "wireless.${uci_radio}.channel" 2>/dev/null || true)"
	cur_ht="$(_ark_rrm_uci get "wireless.${uci_radio}.htmode" 2>/dev/null || true)"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.rrm.saved_channel_${uci_radio}" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.rrm.saved_channel_${uci_radio}=${cur_ch:-__unset__}"
	[ -z "$(_ark_rrm_uci get "equipe_dashboard.rrm.saved_htmode_${uci_radio}" 2>/dev/null || true)" ] && \
		_ark_rrm_uci set "equipe_dashboard.rrm.saved_htmode_${uci_radio}=${cur_ht:-__unset__}"

	if [ -n "$cur_ht" ]; then cur_w="$(_ark_rrm_width_from_htmode "$cur_ht")"; else cur_w="$width_mhz"; fi
	# Fase 4 (#73): hostapd ubus switch_chan rebaixa eht_enabled=0 e reaproveita punct_bitmap antigo -> forcar reload
	csa_blocked=0; hopts="$(_ark_rrm_uci get "wireless.${uci_radio}.hostapd_options" 2>/dev/null || true)"
	case "$cur_ht" in EHT*) csa_blocked=1 ;; esac
	case "$hopts" in *punct_acs_threshold*|*punct_bitmap*) csa_blocked=1 ;; esac
	csa_ok=0
	if [ "$is_qsdk" = "0" ] && [ "$csa_blocked" = "0" ] && [ "$cur_w" = "$width_mhz" ] && command -v ubus >/dev/null 2>&1; then
		ubus_sig="$(ubus -v list "hostapd.${ifname}" 2>/dev/null || true)"
		if printf '%s' "$ubus_sig" | grep -q '"switch_chan"'; then
			cf_pair="$(_ark_rrm_csa_center_freq "$channel" "$freq_mhz" "$width_mhz")"
			cf1="${cf_pair%%|*}"; sec_off="${cf_pair#*|}"
			payload="{\"freq\":${freq_mhz},\"bcn_count\":${bcn_count}"
			printf '%s' "$ubus_sig" | grep -q '"bandwidth"' && payload="${payload},\"bandwidth\":${width_mhz}"
			[ "$width_mhz" -ge 40 ] && printf '%s' "$ubus_sig" | grep -q '"sec_channel_offset"' && payload="${payload},\"sec_channel_offset\":${sec_off}"
			[ "$width_mhz" -ge 80 ] && printf '%s' "$ubus_sig" | grep -q '"center_freq1"' && payload="${payload},\"center_freq1\":${cf1}"
			printf '%s' "$ubus_sig" | grep -q '"ht"' && payload="${payload},\"ht\":true"
			[ "$freq_mhz" -ge 5000 ] && [ "$freq_mhz" -lt 5900 ] && printf '%s' "$ubus_sig" | grep -q '"vht"' && payload="${payload},\"vht\":true"
			case "$cur_ht" in HE*|EHT*) printf '%s' "$ubus_sig" | grep -q '"he"' && payload="${payload},\"he\":true" ;; esac
			case "$cur_ht" in EHT*) printf '%s' "$ubus_sig" | grep -q '"eht"' && payload="${payload},\"eht\":true" ;; esac
			payload="${payload}}"
			if ubus call "hostapd.${ifname}" switch_chan "$payload" >/dev/null 2>&1; then
				sleep 1
				if command -v iwinfo >/dev/null 2>&1; then
					live_out="$(iwinfo "$ifname" info 2>/dev/null || true)"
					live_ch="$(printf '%s\n' "$live_out" | _ark_rrm_parse_iwinfo | cut -d'|' -f1)"
					if [ "$live_ch" = "$channel" ] || [ -z "$live_out" ]; then csa_ok=1; fi
				else
					csa_ok=1
				fi
			fi
		fi
	elif [ "$is_qsdk" = "1" ] && [ "$cur_w" = "$width_mhz" ] && command -v hostapd_cli >/dev/null 2>&1; then
		hostapd_cli -i "$ifname" chan_switch "$bcn_count" "$freq_mhz" >/dev/null 2>&1 && csa_ok=1
	fi

	_ark_rrm_uci set "wireless.${uci_radio}.channel=${channel}"
	if [ "$cur_w" != "$width_mhz" ] && [ -n "$cur_ht" ]; then
		new_ht="$(ark_rrm_normalize_htmode_stepdown "$cur_ht" "$width_mhz")"
		_ark_rrm_uci set "wireless.${uci_radio}.htmode=${new_ht}"
	fi
	_ark_rrm_uci commit wireless 2>/dev/null || true
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg

	if [ "$csa_ok" = "1" ]; then
		printf 'csa\n'
		return 0
	fi
	if command -v wifi >/dev/null 2>&1; then
		wifi reconf "$uci_radio" >/dev/null 2>&1 || wifi reload "$uci_radio" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
	fi
	printf 'reload\n'
	return 0
}

# Aplica um payload JSON recebido via ark-cluster-api (?op=plan_apply ou ?op=plan_stage).
ark_rrm_apply_plan_payload() {
	local body_json mode uci_radio ifname ch freq width txp bcn force_c cur_ch cur_ht new_ht res_method
	body_json="${1:-}"
	mode="$(_ark_rrm_json_get_str "$body_json" "mode")"
	[ -n "$mode" ] || mode="$(_ark_rrm_json_get_str "$body_json" "method")"
	uci_radio="$(_ark_rrm_json_get_str "$body_json" "uci_radio")"
	[ -n "$uci_radio" ] || uci_radio="$(_ark_rrm_json_get_str "$body_json" "radio")"
	ifname="$(_ark_rrm_json_get_str "$body_json" "ifname")"
	ch="$(_ark_rrm_json_get_scalar "$body_json" "channel")"
	[ -n "$ch" ] || ch="$(_ark_rrm_json_get_scalar "$body_json" "new_channel")"
	[ -n "$ch" ] || ch="$(_ark_rrm_json_get_str "$body_json" "channel")"
	[ -n "$ch" ] || ch="$(_ark_rrm_json_get_str "$body_json" "new_channel")"
	freq="$(_ark_rrm_json_get_scalar "$body_json" "freq_mhz")"
	width="$(_ark_rrm_json_get_scalar "$body_json" "width_mhz")"
	[ -n "$width" ] || width="$(_ark_rrm_json_get_scalar "$body_json" "new_width")"
	[ -n "$width" ] || width="$(_ark_rrm_json_get_str "$body_json" "width_mhz")"
	[ -n "$width" ] || width="$(_ark_rrm_json_get_str "$body_json" "new_width")"
	txp="$(_ark_rrm_json_get_scalar "$body_json" "txpower")"
	[ -n "$txp" ] || txp="$(_ark_rrm_json_get_scalar "$body_json" "new_txpower")"
	[ -n "$txp" ] || txp="$(_ark_rrm_json_get_str "$body_json" "txpower")"
	[ -n "$txp" ] || txp="$(_ark_rrm_json_get_str "$body_json" "new_txpower")"
	bcn="$(_ark_rrm_json_get_scalar "$body_json" "bcn_count")"
	force_c="$(_ark_rrm_json_get_scalar "$body_json" "force_commit")"
	[ -n "$uci_radio" ] || return 0
	case "$uci_radio" in ''|*[!A-Za-z0-9_]*) return 1 ;; esac
	[ "$(_ark_rrm_uci get "wireless.${uci_radio}" 2>/dev/null || true)" = "wifi-device" ] || return 1
	[ -n "$ifname" ] || ifname="$(_ark_rrm_radio_ifname "$uci_radio" 2>/dev/null || echo "$uci_radio")"
	case "$ifname" in ''|-*|*[!A-Za-z0-9._-]*) return 1 ;; esac
	[ -n "$ch" ] || [ -n "$width" ] || [ -n "$txp" ] || return 1
	if [ -n "$ch" ]; then
		case "$ch" in *[!0-9]*|0) return 1 ;; esac
		[ "$ch" -ge 1 ] && [ "$ch" -le 233 ] || return 1
	fi
	if [ -n "$width" ]; then
		case "$width" in 20|40|80|160|320) ;; *) return 1 ;; esac
	fi
	if [ -n "$txp" ]; then
		case "$txp" in *[!0-9]*) return 1 ;; esac
	fi
	case "$freq" in ''|*[!0-9]*) freq=0 ;; esac
	case "$bcn" in ''|*[!0-9]*) bcn=5 ;; esac
	case "$force_c" in 0|1) ;; *) force_c="" ;; esac

	res_method="${mode:-none}"
	case "$mode" in
		live_tx)
			[ -n "$txp" ] && ark_rrm_apply_live_txpower "$uci_radio" "$ifname" "$txp" "${force_c:-0}" || return $?
			res_method="live_tx"
			;;
		csa)
			if [ -n "$ch" ]; then
				res_method="$(ark_rrm_apply_csa "$ifname" "$uci_radio" "$ch" "${freq:-0}" "${width:-80}" "${bcn:-5}")" || return $?
			fi
			[ -n "$txp" ] && ark_rrm_apply_live_txpower "$uci_radio" "$ifname" "$txp" "${force_c:-0}" >/dev/null 2>&1 || true
			;;
		reconf|reload|stage|*)
			cur_ch="$(_ark_rrm_uci get "wireless.${uci_radio}.channel" 2>/dev/null || true)"
			cur_ht="$(_ark_rrm_uci get "wireless.${uci_radio}.htmode" 2>/dev/null || true)"
			_ark_rrm_uci set equipe_dashboard.rrm=rrm 2>/dev/null || true
			[ -z "$(_ark_rrm_uci get "equipe_dashboard.rrm.saved_channel_${uci_radio}" 2>/dev/null || true)" ] && \
				_ark_rrm_uci set "equipe_dashboard.rrm.saved_channel_${uci_radio}=${cur_ch:-__unset__}"
			[ -z "$(_ark_rrm_uci get "equipe_dashboard.rrm.saved_htmode_${uci_radio}" 2>/dev/null || true)" ] && \
				_ark_rrm_uci set "equipe_dashboard.rrm.saved_htmode_${uci_radio}=${cur_ht:-__unset__}"
			[ -n "$ch" ] && _ark_rrm_uci set "wireless.${uci_radio}.channel=${ch}"
			if [ -n "$width" ] && [ -n "$cur_ht" ]; then
				new_ht="$(ark_rrm_normalize_htmode_stepdown "$cur_ht" "$width")"
				_ark_rrm_uci set "wireless.${uci_radio}.htmode=${new_ht}"
			fi
			_ark_rrm_uci commit wireless 2>/dev/null || true
			_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
			_ark_rrm_protect_dashboard_cfg
			[ -n "$txp" ] && ark_rrm_apply_live_txpower "$uci_radio" "$ifname" "$txp" "${force_c:-1}" >/dev/null 2>&1 || true
			if command -v wifi >/dev/null 2>&1; then
				if [ "$mode" = "reconf" ]; then
					wifi reconf "$uci_radio" >/dev/null 2>&1 || wifi reload "$uci_radio" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
				else
					wifi reload "$uci_radio" >/dev/null 2>&1 || wifi reload >/dev/null 2>&1 || true
				fi
			fi
			res_method="${mode:-reload}"
			;;
	esac
	printf '%s\n' "$res_method"
	return 0
}

# Salva snapshot de rollback em RAM (/tmp/ark-rrm-rollback.json) antes de aplicar plano RRM.
ark_rrm_save_rollback_snapshot() {
	local plan_epoch root_p rb_file tmp_f now first dev ch ht tx
	plan_epoch="${1:-$(date +%s 2>/dev/null || echo 1)}"
	root_p="${ARK_ROOT:-}"
	rb_file="${root_p}/tmp/ark-rrm-rollback.json"
	tmp_f="${rb_file}.tmp.$$"
	now="$(date +%s 2>/dev/null || echo 0)"
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	rm -f "${root_p}/tmp/ark-rrm-ack.${plan_epoch}" 2>/dev/null || true

	first=1
	{
		printf '{"plan_epoch":%s,"ts":%s,"radios":[' "$plan_epoch" "$now"
		for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
			ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || true)"
			ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || true)"
			tx="$(_ark_rrm_uci get "wireless.${dev}.txpower" 2>/dev/null || true)"
			[ "$first" = "1" ] && first=0 || printf ','
			printf '{"radio":"%s","channel":"%s","htmode":"%s","txpower":"%s"}' \
				"$(json_escape "$dev")" \
				"$(json_escape "${ch:-__unset__}")" \
				"$(json_escape "${ht:-__unset__}")" \
				"$(json_escape "${tx:-__unset__}")"
		done
		printf ']}\n'
	} > "$tmp_f" 2>/dev/null && mv -f "$tmp_f" "$rb_file" 2>/dev/null || rm -f "$tmp_f" 2>/dev/null
	return 0
}

# Restaura radios a partir do snapshot RAM /tmp/ark-rrm-rollback.json (preservando __unset__).
_ark_rrm_restore_rollback_snapshot_unlocked() {
	local root_p rb_file raw entries entry r_dev saved_ch saved_ht saved_tx dirty
	root_p="${ARK_ROOT:-}"
	rb_file="${root_p}/tmp/ark-rrm-rollback.json"
	[ -s "$rb_file" ] || return 1
	raw="$(cat "$rb_file" 2>/dev/null || true)"
	[ -n "$raw" ] || return 1

	entries="$(printf '%s' "$raw" | awk '
		{
			s = $0
			while (match(s, /\{"radio":"[^"]*","channel":"[^"]*","htmode":"[^"]*","txpower":"[^"]*"\}/)) {
				obj = substr(s, RSTART, RLENGTH)
				s = substr(s, RSTART + RLENGTH)
				r = obj; sub(/^.*"radio":"/, "", r); sub(/".*$/, "", r)
				c = obj; sub(/^.*"channel":"/, "", c); sub(/".*$/, "", c)
				h = obj; sub(/^.*"htmode":"/, "", h); sub(/".*$/, "", h)
				t = obj; sub(/^.*"txpower":"/, "", t); sub(/".*$/, "", t)
				printf "%s|%s|%s|%s\n", r, c, h, t
			}
		}')"

	dirty=0
	while IFS='|' read -r r_dev saved_ch saved_ht saved_tx; do
		[ -n "$r_dev" ] || continue
		if [ "$saved_ch" = "__unset__" ] || [ -z "$saved_ch" ]; then
			_ark_rrm_uci delete "wireless.${r_dev}.channel" 2>/dev/null || true
		else
			_ark_rrm_uci set "wireless.${r_dev}.channel=${saved_ch}"
		fi
		if [ "$saved_ht" = "__unset__" ] || [ -z "$saved_ht" ]; then
			_ark_rrm_uci delete "wireless.${r_dev}.htmode" 2>/dev/null || true
		else
			_ark_rrm_uci set "wireless.${r_dev}.htmode=${saved_ht}"
		fi
		if [ "$saved_tx" = "__unset__" ] || [ -z "$saved_tx" ]; then
			_ark_rrm_uci delete "wireless.${r_dev}.txpower" 2>/dev/null || true
		else
			_ark_rrm_uci set "wireless.${r_dev}.txpower=${saved_tx}"
		fi
		dirty=1
	done <<EOF
$entries
EOF

	if [ "$dirty" = "1" ]; then
		_ark_rrm_uci commit wireless 2>/dev/null || true
		if ! { command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; }; then
			command -v wifi >/dev/null 2>&1 && wifi reload >/dev/null 2>&1 || true
		fi
	fi
	printf 'rolled_back\n' > "${root_p}/tmp/ark-rrm-rollback.last" 2>/dev/null || true
	return 0
}

ark_rrm_restore_rollback_snapshot() {
	_ark_rrm_with_mut_lock "rrm_rollback" _ark_rrm_restore_rollback_snapshot_unlocked
}

# Retorna 0 se houver DFS-CAC-START ativo sem DFS-CAC-COMPLETED / DFS-RADAR-DETECTED posterior.
_ark_rrm_dfs_cac_in_progress() {
	local root_p log_txt
	root_p="${ARK_ROOT:-}"
	log_txt=""
	if [ -r "${root_p}/tmp/ark-test-logread.log" ]; then
		log_txt="$(cat "${root_p}/tmp/ark-test-logread.log" 2>/dev/null || true)"
	elif command -v logread >/dev/null 2>&1; then
		log_txt="$(logread -l 60 2>/dev/null || true)"
	fi
	[ -n "$log_txt" ] || return 1
	printf '%s\n' "$log_txt" | awk '
		/DFS-CAC-START/ { active = 1 }
		/DFS-CAC-COMPLETED|DFS-RADAR-DETECTED|DFS-CAC-ABORT/ { active = 0 }
		END { exit (active == 1) ? 0 : 1 }'
}

# Verifica se algum radio ativo caiu para Channel: 0 (falha DFS / driver).
_ark_rrm_any_radio_channel_zero() {
	local dev ifn out ch
	command -v iwinfo >/dev/null 2>&1 || return 1
	if command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; then
		return 1
	fi
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		ifn="$(_ark_rrm_radio_ifname "$dev" 2>/dev/null || echo "$dev")"
		out="$(iwinfo "$ifn" info 2>/dev/null || true)"
		[ -n "$out" ] || continue
		ch="$(printf '%s\n' "$out" | awk '/Channel:/{if(match($0,/Channel:[[:space:]]*[0-9]+/)){v=substr($0,RSTART,RLENGTH);sub(/^Channel:[[:space:]]*/,"",v);print v;exit}}')"
		if [ "$ch" = "0" ]; then
			return 0
		fi
	done
	return 1
}

# Loop interno do watchdog adaptativo de rollback (pausa em DFS-CAC-START).
# watch_mode=require_ack (padrao Satelites): exige plan_ack; local_master/auto_ack (Mestre): auto-verifica Channel!=0.
_ark_rrm_rollback_watchdog_loop() {
	local plan_epoch rollback_sec is_dfs watch_mode root_p ack_file pid_file rb_file rb_epoch step elapsed cac_waited max_cac_wait
	plan_epoch="$1"; rollback_sec="$2"; is_dfs="$3"; watch_mode="${4:-require_ack}"
	root_p="${ARK_ROOT:-}"
	ack_file="${root_p}/tmp/ark-rrm-ack.${plan_epoch}"
	pid_file="${root_p}/tmp/ark-rrm-watchdog.${plan_epoch}.pid"
	rb_file="${root_p}/tmp/ark-rrm-rollback.json"
	step="${ARK_RRM_WATCHDOG_STEP:-5}"
	case "$step" in ''|*[!0-9]*|0) step=5 ;; esac
	max_cac_wait="${ARK_RRM_MAX_CAC_WAIT:-660}"
	case "$max_cac_wait" in ''|*[!0-9]*) max_cac_wait=660 ;; esac
	elapsed=0; cac_waited=0
	while [ "$elapsed" -lt "$rollback_sec" ]; do
		[ -f "$ack_file" ] && { rm -f "$pid_file" 2>/dev/null || true; return 0; }
		sleep "$step"
		[ -f "$ack_file" ] && { rm -f "$pid_file" 2>/dev/null || true; return 0; }
		if _ark_rrm_dfs_cac_in_progress && [ "$cac_waited" -lt "$max_cac_wait" ]; then
			cac_waited=$((cac_waited + step))
			printf '%s\n' "$cac_waited" > "${root_p}/tmp/ark-rrm-cac-paused.${plan_epoch}" 2>/dev/null || true
			continue
		fi
		elapsed=$((elapsed + step))
	done
	if [ -f "$ack_file" ]; then
		rm -f "$pid_file" 2>/dev/null || true
		return 0
	fi
	if [ "$watch_mode" = "local_master" ] || [ "$watch_mode" = "auto_ack" ]; then
		if _ark_rrm_any_radio_channel_zero; then
			ark_rrm_restore_rollback_snapshot >/dev/null 2>&1 || true
		else
			date +%s > "$ack_file" 2>/dev/null || true
			printf '%s\n' "$plan_epoch" > "${root_p}/tmp/ark-rrm-plan.epoch" 2>/dev/null || true
			if [ -s "$rb_file" ]; then
				rb_epoch="$(_ark_rrm_json_get_scalar "$(cat "$rb_file" 2>/dev/null || true)" "plan_epoch")"
				[ "$rb_epoch" = "$plan_epoch" ] && rm -f "$rb_file" 2>/dev/null || true
			fi
		fi
	else
		ark_rrm_restore_rollback_snapshot >/dev/null 2>&1 || true
	fi
	rm -f "$pid_file" 2>/dev/null || true
	return 0
}

# Dispara watchdog de rollback adaptativo (60s nao-DFS / >=90s DFS; pausa em DFS-CAC-START).
# Aceita watch_mode=require_ack (padrao Satelite) ou local_master|auto_ack (Mestre local) no 5o (ou 4o) arg.
ark_rrm_schedule_rollback() {
	local plan_epoch rollback_sec is_dfs fg_mode watch_mode root_p pid_file
	plan_epoch="${1:-0}"; rollback_sec="${2:-60}"; is_dfs="${3:-0}"
	fg_mode="${4:-${ARK_RRM_WATCHDOG_SYNC:-0}}"; watch_mode="${5:-require_ack}"
	case "$fg_mode" in
		local_master|auto_ack) watch_mode="$fg_mode"; fg_mode="${ARK_RRM_WATCHDOG_SYNC:-0}" ;;
	esac
	root_p="${ARK_ROOT:-}"
	case "$plan_epoch" in ''|*[!0-9]*) plan_epoch=1 ;; esac
	case "$rollback_sec" in ''|*[!0-9]*) rollback_sec=60 ;; esac
	[ "$is_dfs" = "1" ] && [ "$rollback_sec" -lt 90 ] && [ "${ARK_RRM_WATCHDOG_ALLOW_SHORT:-0}" != "1" ] && rollback_sec=90
	[ "$is_dfs" != "1" ] && [ "$rollback_sec" -lt 1 ] && rollback_sec=60
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	pid_file="${root_p}/tmp/ark-rrm-watchdog.${plan_epoch}.pid"
	if [ "$fg_mode" = "1" ]; then
		_ark_rrm_rollback_watchdog_loop "$plan_epoch" "$rollback_sec" "$is_dfs" "$watch_mode"
		return $?
	fi
	(
		_ark_rrm_reset_subshell_lock
		_ark_rrm_rollback_watchdog_loop "$plan_epoch" "$rollback_sec" "$is_dfs" "$watch_mode"
	) </dev/null >/dev/null 2>&1 &
	printf '%s\n' "$!" > "$pid_file" 2>/dev/null || true
	return 0
}

# Registra ACK do plan_epoch e cancela watchdog de rollback.
ark_rrm_ack_plan() {
	local plan_epoch root_p ack_file pid_file wpid rb_file rb_epoch
	plan_epoch="${1:-}"
	case "$plan_epoch" in ''|*[!0-9]*) return 1 ;; esac
	root_p="${ARK_ROOT:-}"
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	ack_file="${root_p}/tmp/ark-rrm-ack.${plan_epoch}"
	pid_file="${root_p}/tmp/ark-rrm-watchdog.${plan_epoch}.pid"
	rb_file="${root_p}/tmp/ark-rrm-rollback.json"

	date +%s > "$ack_file" 2>/dev/null || true
	printf '%s\n' "$plan_epoch" > "${root_p}/tmp/ark-rrm-plan.epoch" 2>/dev/null || true

	if [ -r "$pid_file" ]; then
		read -r wpid < "$pid_file" 2>/dev/null || wpid=""
		case "$wpid" in ''|*[!0-9]*) wpid="" ;; esac
		[ -n "$wpid" ] && kill "$wpid" 2>/dev/null || true
		rm -f "$pid_file" 2>/dev/null || true
	fi

	if [ -s "$rb_file" ]; then
		rb_epoch="$(_ark_rrm_json_get_scalar "$(cat "$rb_file" 2>/dev/null || true)" "plan_epoch")"
		[ "$rb_epoch" = "$plan_epoch" ] && rm -f "$rb_file" 2>/dev/null || true
	fi
	return 0
}

# ==============================================================================
# JANELA SILENCIOSA (GATE < 2 Mbps) & FALLBACK SOLVER POSIX (ULTRA-LITE / QSDK)
# ==============================================================================

_ark_rrm_sample_net_bytes() {
	local dev_file
	dev_file="${ARK_ROOT:-}/proc/net/dev"
	[ -r "$dev_file" ] || [ -n "${ARK_ROOT:-}" ] || dev_file="/proc/net/dev"
	[ -r "$dev_file" ] || { printf '0\n'; return 0; }
	awk -F'[: ]+' '
		NR > 2 {
			iface = $1
			if (iface == "") iface = $2
			if (iface ~ /^(br-lan|wlan|phy|ath|ra|wl)/) {
				if ($1 == "") sum += ($3 + 0) + ($11 + 0)
				else sum += ($2 + 0) + ($10 + 0)
			}
		}
		END { printf "%.0f\n", sum + 0 }' "$dev_file" 2>/dev/null || printf '0\n'
}

# Gate de trafego < 2 Mbps para cron 03:00 (adia ate 05:00) + fallback POSIX.
ark_rrm_quiet_window_tick() {
	local root_p sample_sec b1 b2 diff bps cur_hr state_file
	root_p="${ARK_ROOT:-}"
	state_file="${root_p}/tmp/ark-rrm-state.json"
	sample_sec="${ARK_RRM_TRAFFIC_SAMPLE_SEC:-2}"
	case "$sample_sec" in ''|*[!0-9]*) sample_sec=2 ;; esac

	if [ -n "${ARK_RRM_MOCK_MBPS:-}" ]; then
		bps=$((ARK_RRM_MOCK_MBPS * 1000000))
	else
		b1="$(_ark_rrm_sample_net_bytes)"
		[ "$sample_sec" -gt 0 ] && sleep "$sample_sec"
		b2="$(_ark_rrm_sample_net_bytes)"
		diff=$((b2 - b1))
		[ "$diff" -lt 0 ] && diff=0
		if [ "$sample_sec" -gt 0 ]; then
			bps=$(( (diff * 8) / sample_sec ))
		else
			bps=0
		fi
	fi

	# 2 Mbps = 2.000.000 bits/s
	if [ "$bps" -ge 2000000 ]; then
		cur_hr="$(date +%H 2>/dev/null || echo '03')"
		case "$cur_hr" in ''|*[!0-9]*) cur_hr=3 ;; esac
		mkdir -p "${root_p}/tmp" 2>/dev/null || true
		printf '{"ok":true,"status":"deferred_busy","bps":%s,"hour":%s,"ts":%s}\n' \
			"$bps" "$cur_hr" "$(date +%s 2>/dev/null || echo 0)" > "$state_file" 2>/dev/null || true
		printf '{"ok":true,"status":"deferred_busy","bps":%s}\n' "$bps"
		return 0
	fi

	rm -f "${root_p}/tmp/ark-rrm-pending-apply" 2>/dev/null || true
	if [ "$(_ark_rrm_uci get equipe_dashboard.rrm.pending_apply 2>/dev/null || echo '0')" = "1" ]; then
		_ark_rrm_uci set equipe_dashboard.rrm.pending_apply='0'
		_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
		_ark_rrm_protect_dashboard_cfg
	fi
	ark_rrm_rpc_apply now
}

# Solver fallback POSIX para Ultra-Lite (sem ucode) e Qualcomm QSDK.
ark_rrm_posix_fallback_simulate() {
	local plan_epoch node_id hname plat bh bh_type ch_mode tpc_mode allow_dfs pol_6g
	local peers_raw peer_used_2g peer_used_5g peer_used_6g local_radios_json r_rec
	local dev band ifn cc cur_ch cur_ht cur_w cur_tx cur_eirp new_ch new_w new_tx new_eirp
	local gain_db gain_pct method chd_veto chd_reason pool_6g c first_c nodes_json changes_json coldboot_flag
	plan_epoch="$(date +%s 2>/dev/null || echo 1)"
	node_id="$(ark_cluster_node_id)"
	hname="$(_ark_rrm_uci get system.@system[0].hostname 2>/dev/null || hostname 2>/dev/null || echo 'ARK-Router')"
	plat="mac80211"; coldboot_flag="false"
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		plat="qsdk"
		command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy && coldboot_flag="true"
	fi
	bh="$(_ark_rrm_detect_backhaul)"; bh_type="${bh%%|*}"
	ch_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.channel_mode 2>/dev/null || echo 'local_auto')"
	tpc_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.tpc_mode 2>/dev/null || echo 'balanced')"
	allow_dfs="$(_ark_rrm_uci get equipe_dashboard.rrm.allow_dfs_160 2>/dev/null || echo '0')"
	pol_6g="$(_ark_rrm_uci get equipe_dashboard.rrm.policy_6g_2ap 2>/dev/null || echo 'asymmetric')"

	peers_raw="$(ark_cluster_peers_json)"
	peer_used_2g="$(printf '%s' "$peers_raw" | awk '{s=$0;while(match(s,/"band":"2g"[^}]*"channel":[0-9]+/)){m=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH);sub(/^.*"channel":/,"",m);printf" %s",m}}')"
	peer_used_5g="$(printf '%s' "$peers_raw" | awk '{s=$0;while(match(s,/"band":"5g"[^}]*"channel":[0-9]+/)){m=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH);sub(/^.*"channel":/,"",m);printf" %s",m}}')"
	peer_used_6g="$(printf '%s' "$peers_raw" | awk '{s=$0;while(match(s,/"band":"6g"[^}]*"channel":[0-9]+/)){m=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH);sub(/^.*"channel":/,"",m);printf" %s",m}}')"
	local_radios_json="$(_ark_rrm_local_radios_compact_json "$coldboot_flag")"
	nodes_json="$(printf '[{"node_id":"%s","hostname":"%s","role":"master","online":true,"platform":"%s","backhaul_type":"%s"}]' \
		"$(json_escape "$node_id")" "$(json_escape "$hname")" "$plat" "$(json_escape "$bh_type")")"

	changes_json="["; first_c=1
	for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
		[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
		band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"
		ifn="$(_ark_rrm_radio_ifname "$dev" 2>/dev/null || echo "$dev")"
		cc="$(_ark_rrm_uci get "wireless.${dev}.country" 2>/dev/null || echo 'BR' | tr 'a-z' 'A-Z')"
		cc="$(printf '%s' "$cc" | tr 'a-z' 'A-Z')"
		cur_ch="$(_ark_rrm_uci get "wireless.${dev}.channel" 2>/dev/null || echo '0')"
		case "$cur_ch" in ''|*[!0-9]*) cur_ch=0 ;; esac
		cur_ht="$(_ark_rrm_uci get "wireless.${dev}.htmode" 2>/dev/null || echo 'HE20')"
		cur_w="$(_ark_rrm_width_from_htmode "$cur_ht")"
		cur_tx="$(_ark_rrm_uci get "wireless.${dev}.txpower" 2>/dev/null || echo '')"
		case "$cur_tx" in ''|*[!0-9]*) case "$band" in 2g) cur_tx=17 ;; 5g) cur_tx=20 ;; *) cur_tx=23 ;; esac ;; esac
		cur_eirp=$((cur_tx + 3))

		r_rec="$(printf '%s' "$local_radios_json" | awk -v rad="$dev" '{s=$0;while(match(s,/\{[^{}]*\}/)){o=substr(s,RSTART,RLENGTH);s=substr(s,RSTART+RLENGTH);if(index(o,"\"uci_radio\":\"" rad "\"")>0){print o;exit}}}')"
		chd_veto="$(_ark_rrm_json_get_scalar "$r_rec" "chd_veto")"; [ "$chd_veto" = "true" ] || chd_veto="false"
		chd_reason="$(_ark_rrm_json_get_str "$r_rec" "chd_reason")"

		new_ch="$cur_ch"; new_w="$cur_w"
		if [ "$ch_mode" != "manual" ]; then
			case "$band" in
				2g)
					new_w=20
					case "$cur_ch" in
						1|6|11)
							case " ${peer_used_2g} " in *" ${cur_ch} "*) new_ch="" ;; *) new_ch="$cur_ch" ;; esac ;;
						*) new_ch="" ;;
					esac
					if [ -z "$new_ch" ]; then
						for c in 1 6 11; do case " ${peer_used_2g} " in *" ${c} "*) ;; *) new_ch="$c"; break ;; esac; done
						[ -n "$new_ch" ] || new_ch=1
					fi
					;;
				5g)
					if [ "$allow_dfs" = "1" ]; then
						new_w=160; case " ${peer_used_5g} " in *" 36 "*) new_ch=100 ;; *) new_ch=36 ;; esac
					elif [ "$cur_w" = "160" ]; then
						new_w=160; new_ch="$cur_ch"
					else
						[ "$cur_w" -gt 0 ] 2>/dev/null && new_w="$cur_w" || new_w=80
						_c5_valid=0; _c5_coll=0; _c5_u3=0
						case "$cc" in BR|US|CA|AU|MX|AR|CL|CO|PE|NZ|TW|IN|SG|PA) _c5_u3=1 ;; esac
						case "$cur_ch:$_c5_u3" in
							36:*|40:*|44:*|48:*|52:*|56:*|60:*|64:*|100:*|104:*|108:*|112:*|116:*|120:*|124:*|128:*|132:*|136:*|140:*|144:*|149:1|153:1|157:1|161:1|165:1) _c5_valid=1 ;;
						esac
						if [ "$_c5_valid" = "1" ]; then
							if [ "$cur_ch" -le 144 ]; then _c5_blk=$(( (cur_ch - 36) / 16 )); else _c5_blk=9; fi
							for _pc5 in $peer_used_5g; do
								case "$_pc5" in ''|*[!0-9]*) continue ;; esac
								if [ "$_pc5" -le 144 ]; then _p5_blk=$(( (_pc5 - 36) / 16 )); else _p5_blk=9; fi
								if [ "$_pc5" = "$cur_ch" ] || [ "$_p5_blk" = "$_c5_blk" ]; then _c5_coll=1; break; fi
							done
						fi
						if [ "$_c5_valid" = "1" ] && [ "$_c5_coll" = "0" ]; then
							new_ch="$cur_ch"
						else
							new_w=80
							case "$cc" in
								BR|US|CA|AU|MX|AR|CL|CO|PE) case " ${peer_used_5g} " in *" 36 "*) new_ch=149 ;; *) new_ch=36 ;; esac ;;
								*) case " ${peer_used_5g} " in *" 36 "*) new_ch=100 ;; *) new_ch=36 ;; esac ;;
							esac
						fi
					fi
					;;
				6g)
					pool_6g="$(ark_rrm_6g_psc_pool "$dev" "$cc")"
					[ "$pol_6g" = "symmetric" ] && new_w=160 || new_w="$cur_w"
					new_ch=""
					case " ${pool_6g} " in
						*" ${cur_ch} "*) case " ${peer_used_6g} " in *" ${cur_ch} "*) ;; *) new_ch="$cur_ch" ;; esac ;;
					esac
					if [ -z "$new_ch" ]; then
						for c in 37 69 5 21 53 85 $pool_6g; do
							case " ${pool_6g} " in *" ${c} "*) case " ${peer_used_6g} " in *" ${c} "*) ;; *) new_ch="$c"; break ;; esac ;; esac
						done
						[ -n "$new_ch" ] || new_ch=37
					fi
					;;
			esac
		fi
		[ "$new_ch" -eq 0 ] 2>/dev/null && case "$band" in 2g) new_ch=1 ;; 5g) new_ch=36 ;; *) new_ch=37 ;; esac

		new_tx="$cur_tx"
		if [ "$tpc_mode" = "balanced" ]; then
			case "$band" in 2g) new_tx="$(ark_rrm_clamp_txpower "$dev" 2g 17)" ;; 5g) new_tx="$(ark_rrm_clamp_txpower "$dev" 5g 20)" ;; 6g) new_tx="$(ark_rrm_clamp_txpower "$dev" 6g 23)" ;; esac
		elif [ "$tpc_mode" = "auto_tpc" ]; then
			case "$band" in 2g) new_tx="$(ark_rrm_clamp_txpower "$dev" 2g 14)" ;; 5g) new_tx="$(ark_rrm_clamp_txpower "$dev" 5g 20)" ;; 6g) new_tx="$(ark_rrm_clamp_txpower "$dev" 6g 21)" ;; esac
		fi
		[ "$chd_veto" = "true" ] && [ "$new_tx" -lt "$cur_tx" ] && new_tx="$cur_tx"
		[ "$new_tx" -lt 1 ] && new_tx=1
		new_eirp=$((new_tx + 3))

		method="none"; gain_db=0; gain_pct=0
		if [ "$new_ch" != "$cur_ch" ] || [ "$new_w" != "$cur_w" ]; then
			gain_db=12; gain_pct=18
			if [ "$plat" = "mac80211" ] && [ "$new_w" = "$cur_w" ] && [ "$bh_type" != "mesh_80211s" ]; then
				case "$cur_ht:$(_ark_rrm_uci get "wireless.${dev}.hostapd_options" 2>/dev/null || true)" in
					EHT*|*punct_acs_threshold*|*punct_bitmap*) method="reload" ;;
					*) method="csa" ;;
				esac
			else
				method="reload"
			fi
		elif [ "$new_tx" != "$cur_tx" ]; then
			method="live_tx"; gain_db=3; gain_pct=8
		fi

		[ "$first_c" = "1" ] && first_c=0 || changes_json="${changes_json},"
		changes_json="${changes_json}$(printf '{"node_id":"%s","hostname":"%s","band":"%s","uci_radio":"%s","ifname":"%s","cur_channel":%s,"new_channel":%s,"cur_width":%s,"new_width":%s,"cur_txpower":%s,"new_txpower":%s,"cur_eirp":%s,"new_eirp":%s,"gain_db":%s,"gain_pct":%s,"method":"%s","chd_veto":%s,"chd_reason":"%s"}' \
			"$(json_escape "$node_id")" "$(json_escape "$hname")" "$band" "$(json_escape "$dev")" "$(json_escape "$ifn")" \
			"$cur_ch" "$new_ch" "$cur_w" "$new_w" "$cur_tx" "$new_tx" "$cur_eirp" "$new_eirp" \
			"$gain_db" "$gain_pct" "$method" "$chd_veto" "$(json_escape "$chd_reason")")"
	done
	printf '{"ok":true,"engine":"posix","plan_epoch":%s,"nodes":%s,"changes":%s],"links":[]}\n' "$plan_epoch" "$nodes_json" "$changes_json"
}

# Aplica plano calculado pelo fallback POSIX (CSA / live TX / reload + rollback snapshot + estado RAM).
ark_rrm_posix_fallback_apply() {
	local root_p sim_json plan_epoch applied items item dev ifn new_ch new_w new_tx method is_dfs rb_sec
	root_p="${ARK_ROOT:-}"
	if command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; then
		printf '{"ok":false,"error":"QSDK coldboot busy","coldboot_busy":true}\n'
		return 1
	fi
	sim_json="$(ark_rrm_posix_fallback_simulate)" || return 1
	plan_epoch="$(_ark_rrm_json_get_scalar "$sim_json" "plan_epoch")"
	case "$plan_epoch" in ''|*[!0-9]*) plan_epoch="$(date +%s 2>/dev/null || echo 1)" ;; esac

	ark_rrm_save_rollback_snapshot "$plan_epoch"
	items="$(printf '%s' "$sim_json" | awk '
		{
			s = $0
			while (match(s, /\{"node_id":[^}]*\}/)) {
				o = substr(s, RSTART, RLENGTH)
				s = substr(s, RSTART + RLENGTH)
				if (index(o, "\"uci_radio\":") == 0) continue
				rad = o; sub(/^.*"uci_radio":"/, "", rad); sub(/".*$/, "", rad)
				ifn = o; sub(/^.*"ifname":"/, "", ifn); sub(/".*$/, "", ifn)
				nch = o; sub(/^.*"new_channel":/, "", nch); sub(/[,}].*$/, "", nch)
				nw  = o; sub(/^.*"new_width":/, "", nw); sub(/[,}].*$/, "", nw)
				ntx = o; sub(/^.*"new_txpower":/, "", ntx); sub(/[,}].*$/, "", ntx)
				mth = o; sub(/^.*"method":"/, "", mth); sub(/".*$/, "", mth)
				printf "%s|%s|%s|%s|%s|%s\n", rad, ifn, nch, nw, ntx, mth
			}
		}')"

	applied=0
	is_dfs=0
	while IFS='|' read -r dev ifn new_ch new_w new_tx method; do
		[ -n "$dev" ] || continue
		case "$method" in
			csa|reload)
				case "$new_ch" in
					52|56|60|64|100|104|108|112|116|120|124|128|132|136|140|144) is_dfs=1 ;;
				esac
				ark_rrm_apply_csa "$ifn" "$dev" "$new_ch" 0 "$new_w" 5 >/dev/null 2>&1 || true
				[ -n "$new_tx" ] && ark_rrm_apply_live_txpower "$dev" "$ifn" "$new_tx" 1 >/dev/null 2>&1 || true
				applied=$((applied + 1))
				;;
			live_tx)
				ark_rrm_apply_live_txpower "$dev" "$ifn" "$new_tx" 1 >/dev/null 2>&1 || true
				applied=$((applied + 1))
				;;
		esac
	done <<EOF
$items
EOF

	if [ "$applied" -gt 0 ]; then
		rb_sec=60
		[ "$is_dfs" = "1" ] && rb_sec=90
		ark_rrm_schedule_rollback "$plan_epoch" "$rb_sec" "$is_dfs" "${ARK_RRM_WATCHDOG_SYNC:-0}" local_master
	fi
	mkdir -p "${root_p}/tmp" 2>/dev/null || true
	printf '%s\n' "$plan_epoch" > "${root_p}/tmp/ark-rrm-plan.epoch" 2>/dev/null || true
	printf '{"ok":true,"engine":"posix","plan_epoch":%s,"last_applied_ts":%s,"applied":%s}\n' \
		"$plan_epoch" "$(date +%s 2>/dev/null || echo 0)" "$applied" > "${root_p}/tmp/ark-rrm-state.json" 2>/dev/null || true
	printf '{"ok":true,"mode":"now","engine":"posix","plan_epoch":%s,"applied":%s}\n' "$plan_epoch" "$applied"
	return 0
}

# ==============================================================================
# HANDLERS RPC (equipe-dashboard-control -> src/modules/rrm.js)
# ==============================================================================

_ark_rrm_normalize_quiet_hour() {
	local raw hh mm
	raw="${1:-03:00}"
	case "$raw" in
		[0-9])
			printf '0%s:00\n' "$raw"
			return 0
			;;
		[0-1][0-9]|2[0-3])
			printf '%s:00\n' "$raw"
			return 0
			;;
		[0-1][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9])
			printf '%s\n' "$raw"
			return 0
			;;
		[0-9]:[0-5][0-9])
			hh="${raw%%:*}"; mm="${raw#*:}"
			printf '0%s:%s\n' "$hh" "$mm"
			return 0
			;;
		*)
			return 1
			;;
	esac
}

_ark_rrm_sync_quiet_cron() {
	local ch_mode tpc_mode quiet_hour root_p cron_file tmp_c hh mm h1 h2
	ch_mode="${1:-local_auto}"
	tpc_mode="${2:-balanced}"
	quiet_hour="${3:-03:00}"
	root_p="${ARK_ROOT:-}"
	cron_file="${root_p}/etc/crontabs/root"
	tmp_c="${root_p}/tmp/ark-rrm-cron.$$"
	mkdir -p "${root_p}/etc/crontabs" "${root_p}/tmp" 2>/dev/null || true
	[ -f "$cron_file" ] || touch "$cron_file" 2>/dev/null || true

	grep -v '# ark-rrm-quiet' "$cron_file" > "$tmp_c" 2>/dev/null || : > "$tmp_c"
	if [ "$ch_mode" != "manual" ] || [ "$tpc_mode" = "auto_tpc" ]; then
		hh="${quiet_hour%%:*}"
		mm="${quiet_hour#*:}"
		# Remove zeros a esquerda para aritmetica segura (evita octal em 08/09)
		hh="$(printf '%s' "$hh" | sed 's/^0*//')"
		mm="$(printf '%s' "$mm" | sed 's/^0*//')"
		[ -n "$hh" ] || hh=3
		[ -n "$mm" ] || mm=0
		h1=$(( (hh + 1) % 24 ))
		h2=$(( (hh + 2) % 24 ))
		printf '%s %s,%s,%s * * * /usr/sbin/equipe-dashboard-control rrm-quiet-tick >/dev/null 2>&1 # ark-rrm-quiet\n' \
			"$mm" "$hh" "$h1" "$h2" >> "$tmp_c"
	fi
	mv -f "$tmp_c" "$cron_file" 2>/dev/null || rm -f "$tmp_c" 2>/dev/null
	if [ -z "$root_p" ] && [ -x /etc/init.d/cron ]; then
		/etc/init.d/cron reload >/dev/null 2>&1 || true
	fi
	return 0
}

_ark_rrm_detect_role() {
	local mesh_role
	mesh_role="$(_ark_rrm_uci get equipe_dashboard.mesh.role 2>/dev/null || true)"
	case "$mesh_role" in
		secondary|satellite|ap) printf 'secondary\n'; return 0 ;;
	esac
	if command -v ark_is_satellite_or_ap >/dev/null 2>&1 && ark_is_satellite_or_ap 2>/dev/null; then
		printf 'secondary\n'
		return 0
	fi
	printf 'master\n'
}

# V-P1-18: Enriquece peers online no rrm-status com rssi_dbm/band (preferindo 5g) via state.links ou cache passivo iw scan dump
_ark_rrm_enrich_peers_rssi() {
	local peers_arr="$1" state_json="$2" coldboot="$3" scan_map="" dev band ifn enriched=""
	[ "$peers_arr" = "[]" ] && { printf '%s' "$peers_arr"; return 0; }
	if [ "$coldboot" != "true" ] && command -v iw >/dev/null 2>&1 && ! { command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; }; then
		for dev in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p'); do
			[ "$(_ark_rrm_uci get "wireless.${dev}.disabled" 2>/dev/null || echo '0')" = "1" ] && continue
			band="$(_ark_roaming_radio_band "$dev" 2>/dev/null || echo '2g')"
			ifn="$(_ark_rrm_radio_ifname "$dev" 2>/dev/null || echo "$dev")"
			scan_map="${scan_map}$(iw dev "$ifn" scan dump 2>/dev/null | awk -v bnd="$band" '
				function emit(){ if (mac != "" && sig > -120) printf "%s|%s|%d\n", mac, bnd, sig }
				/^BSS /{ emit(); mac=tolower($2); sub(/\(.*/, "", mac); sig=-999; next }
				/^[[:space:]]*signal:/{ sig=int($2+0) }
				END{ emit() }
			')
"
		done
	fi
	enriched="$(awk -v st="$state_json" -v sm="$scan_map" '
		function add_link(id, bnd, rssi, pl,   k) {
			if (id == "" || rssi == "") return
			id = tolower(id)
			if (bnd == "") bnd = "5g"
			k = id "|" bnd
			if (!(k in lr) || (rssi + 0) > (lr[k] + 0)) {
				lr[k] = rssi + 0
				if (pl != "") lp[k] = pl + 0
			}
		}
		BEGIN {
			n = split(sm, sl, "\n")
			for (i = 1; i <= n; i++) {
				if (split(sl[i], p, "|") == 3) {
					bm = tolower(p[1]); bb = p[2]; bs = p[3] + 0
					if (!(bm in bsig) || bs > bsig[bm]) { bsig[bm] = bs; bband[bm] = bb }
				}
			}
			s = st
			if (match(s, /"links"[[:space:]]*:[[:space:]]*\[/)) {
				s = substr(s, RSTART + RLENGTH)
				while (match(s, /\{[^{}]*\}/)) {
					o = substr(s, RSTART, RLENGTH)
					s = substr(s, RSTART + RLENGTH)
					fr = ""; to = ""; bn = ""; rs = ""; pl = ""
					if (match(o, /"from"[[:space:]]*:[[:space:]]*"[^"]*"/)) { fr = substr(o, RSTART, RLENGTH); sub(/^.*"from"[[:space:]]*:[[:space:]]*"/, "", fr); sub(/"$/, "", fr) }
					if (match(o, /"to"[[:space:]]*:[[:space:]]*"[^"]*"/)) { to = substr(o, RSTART, RLENGTH); sub(/^.*"to"[[:space:]]*:[[:space:]]*"/, "", to); sub(/"$/, "", to) }
					if (match(o, /"band"[[:space:]]*:[[:space:]]*"[^"]*"/)) { bn = substr(o, RSTART, RLENGTH); sub(/^.*"band"[[:space:]]*:[[:space:]]*"/, "", bn); sub(/"$/, "", bn) }
					if (match(o, /"rssi_dbm"[[:space:]]*:[[:space:]]*-?[0-9]+(\.[0-9]+)?/)) { rs = substr(o, RSTART, RLENGTH); sub(/^.*:[[:space:]]*/, "", rs) }
					if (match(o, /"pathloss_db"[[:space:]]*:[[:space:]]*[0-9]+(\.[0-9]+)?/)) { pl = substr(o, RSTART, RLENGTH); sub(/^.*:[[:space:]]*/, "", pl) }
					if (rs != "") { add_link(fr, bn, rs, pl); add_link(to, bn, rs, pl) }
				}
			}
		}
		{ raw = raw $0 }
		END {
			len = length(raw); out = "["; first = 1
			in_str = 0; esc = 0; depth = 0; obj_start = 0
			for (i = 1; i <= len; i++) {
				ch = substr(raw, i, 1)
				if (in_str) {
					if (esc) { esc = 0 }
					else if (ch == "\\") { esc = 1 }
					else if (ch == "\"") { in_str = 0 }
					continue
				}
				if (ch == "\"") { in_str = 1; continue }
				if (ch == "{") {
					if (depth == 0) obj_start = i
					depth++
				} else if (ch == "}") {
					depth--
					if (depth == 0 && obj_start > 0) {
						obj = substr(raw, obj_start, i - obj_start + 1)
						obj_start = 0
						if (obj ~ /"online"[[:space:]]*:[[:space:]]*true/ && obj !~ /"rssi_dbm"[[:space:]]*:/) {
							nid = ""; pip = ""
							if (match(obj, /"node_id"[[:space:]]*:[[:space:]]*"[^"]*"/)) { nid = tolower(substr(obj, RSTART, RLENGTH)); sub(/^.*"node_id"[[:space:]]*:[[:space:]]*"/, "", nid); sub(/"$/, "", nid) }
							if (match(obj, /"ip"[[:space:]]*:[[:space:]]*"[^"]*"/)) { pip = tolower(substr(obj, RSTART, RLENGTH)); sub(/^.*"ip"[[:space:]]*:[[:space:]]*"/, "", pip); sub(/"$/, "", pip) }
							found = 0; f_rs = -999; f_bn = ""; f_pl = ""
							for (bi = 1; bi <= 3 && !found; bi++) {
								tb = (bi == 1 ? "5g" : (bi == 2 ? "6g" : "2g"))
								if ((nid "|" tb) in lr) { found = 1; f_rs = lr[nid "|" tb]; f_bn = tb; if ((nid "|" tb) in lp) f_pl = lp[nid "|" tb] }
								else if (pip != "" && (pip "|" tb) in lr) { found = 1; f_rs = lr[pip "|" tb]; f_bn = tb; if ((pip "|" tb) in lp) f_pl = lp[pip "|" tb] }
							}
							if (!found) {
								tmp = obj
								while (match(tmp, /"bssid"[[:space:]]*:[[:space:]]*"[0-9A-Fa-f:]+"/)) {
									mb = tolower(substr(tmp, RSTART, RLENGTH))
									tmp = substr(tmp, RSTART + RLENGTH)
									sub(/^.*"bssid"[[:space:]]*:[[:space:]]*"/, "", mb); sub(/"$/, "", mb)
									if (mb in bsig) {
										if (!found || (bband[mb] == "5g" && f_bn != "5g") || (bband[mb] == f_bn && bsig[mb] > f_rs)) {
											found = 1; f_rs = bsig[mb]; f_bn = bband[mb]
										}
									}
								}
							}
							if (found) {
								ins = ",\"rssi_dbm\":" f_rs ",\"band\":\"" f_bn "\""
								if (f_pl != "" && obj !~ /"pathloss_db"[[:space:]]*:/) ins = ins ",\"pathloss_db\":" f_pl
								obj = substr(obj, 1, length(obj) - 1) ins "}"
							}
						}
						if (!first) out = out ","
						first = 0
						out = out obj
					}
				}
			}
			print out "]"
		}
	' <<EOF
$peers_arr
EOF
	)"
	case "$enriched" in \[*\]) printf '%s' "$enriched" ;; *) printf '%s' "$peers_arr" ;; esac
}

# RPC: rrm-status
ark_rrm_rpc_status() {
	local root_p ch_mode tpc_mode roam_prof q_hr allow_dfs pol_6g role tok has_tok
	local has_uc plat coldboot peers_raw peers_arr state_file state_json radios_json
	root_p="${ARK_ROOT:-}"
	ch_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.channel_mode 2>/dev/null || echo 'local_auto')"
	case "$ch_mode" in manual|local_auto|multi_ap) ;; *) ch_mode="local_auto" ;; esac
	tpc_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.tpc_mode 2>/dev/null || echo 'balanced')"
	case "$tpc_mode" in manual|balanced|auto_tpc) ;; *) tpc_mode="balanced" ;; esac
	roam_prof="$(ark_roaming_profile 2>/dev/null || echo 'residential')"
	q_hr="$(_ark_rrm_uci get equipe_dashboard.rrm.quiet_hour 2>/dev/null || echo '03:00')"
	q_hr="$(_ark_rrm_normalize_quiet_hour "$q_hr" 2>/dev/null || echo '03:00')"
	allow_dfs="$(_ark_rrm_uci get equipe_dashboard.rrm.allow_dfs_160 2>/dev/null || echo '0')"
	[ "$allow_dfs" = "1" ] && allow_dfs="true" || allow_dfs="false"
	pol_6g="$(_ark_rrm_uci get equipe_dashboard.rrm.policy_6g_2ap 2>/dev/null || echo 'asymmetric')"
	case "$pol_6g" in asymmetric|symmetric) ;; *) pol_6g="asymmetric" ;; esac

	role="$(_ark_rrm_detect_role)"
	tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"
	[ "${#tok}" -ge 12 ] && has_tok="true" || has_tok="false"

	has_uc="false"
	command -v ucode >/dev/null 2>&1 && has_uc="true"
	plat="mac80211"
	coldboot="false"
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
		plat="qsdk"
		if command -v ark_qca_coldboot_busy >/dev/null 2>&1 && ark_qca_coldboot_busy; then
			coldboot="true"
		fi
	fi

	peers_raw="$(ark_cluster_peers_json)"
	peers_arr="$(printf '%s' "$peers_raw" | awk '{ s=$0; if (match(s, /"peers"[[:space:]]*:[[:space:]]*\[.*\]/)) { m=substr(s,RSTART,RLENGTH); sub(/^"peers"[[:space:]]*:[[:space:]]*/, "", m); print m; exit } }')"
	case "$peers_arr" in \[*\]) ;; *) peers_arr="[]" ;; esac

	state_file="${root_p}/tmp/ark-rrm-state.json"
	state_json="{}"
	if [ -s "$state_file" ]; then
		state_json="$(cat "$state_file" 2>/dev/null || echo '{}')"
		case "$state_json" in \{*\}) ;; *) state_json="{}" ;; esac
	fi
	peers_arr="$(_ark_rrm_enrich_peers_rssi "$peers_arr" "$state_json" "$coldboot")"
	radios_json="$(_ark_rrm_local_radios_compact_json "$coldboot")"

	printf '{"ok":true,"channel_mode":"%s","tpc_mode":"%s","roaming_profile":"%s","quiet_hour":"%s","allow_dfs_160":%s,"policy_6g_2ap":"%s","role":"%s","has_cluster_token":%s,"has_ucode":%s,"platform":"%s","coldboot_busy":%s,"peers":%s,"local_radios":%s,"state":%s}\n' \
		"$ch_mode" "$tpc_mode" "$roam_prof" "$q_hr" "$allow_dfs" "$pol_6g" "$role" \
		"$has_tok" "$has_uc" "$plat" "$coldboot" "$peers_arr" "$radios_json" "$state_json"
}

# RPC: rrm-config-set <channel_mode> <tpc_mode> <roaming_profile> <quiet_hour> <allow_dfs_160> <policy_6g_2ap>
ark_rrm_rpc_config_set() {
	local ch_mode tpc_mode roam_prof q_raw q_hr allow_dfs pol_6g root_p r2 r5 r6 sec wifi_dirty
	ch_mode="${1:-}"
	tpc_mode="${2:-}"
	roam_prof="${3:-}"
	q_raw="${4:-03:00}"
	allow_dfs="${5:-0}"
	pol_6g="${6:-asymmetric}"

	case "$ch_mode" in
		manual|local_auto|multi_ap) ;;
		*) echo "Modo de canais RRM invalido: $ch_mode" >&2; return 2 ;;
	esac
	case "$tpc_mode" in
		manual|balanced|auto_tpc) ;;
		*) echo "Modo de potencia TX invalido: $tpc_mode" >&2; return 2 ;;
	esac
	case "$roam_prof" in
		conservative|residential|dense) ;;
		*) echo "Perfil de roaming invalido: $roam_prof" >&2; return 2 ;;
	esac
	q_hr="$(_ark_rrm_normalize_quiet_hour "$q_raw")" || {
		echo "Janela silenciosa invalida: $q_raw" >&2
		return 2
	}
	case "$allow_dfs" in
		1|true|yes|on) allow_dfs="1" ;;
		0|false|no|off) allow_dfs="0" ;;
		*) echo "Parametro allow_dfs_160 invalido: $allow_dfs" >&2; return 2 ;;
	esac
	case "$pol_6g" in
		asymmetric|symmetric) ;;
		*) echo "Politica 6 GHz 2-AP invalida: $pol_6g" >&2; return 2 ;;
	esac

	root_p="${ARK_ROOT:-}"
	mkdir -p "${root_p}/etc/config" 2>/dev/null || true
	[ -f "${root_p}/etc/config/equipe_dashboard" ] || touch "${root_p}/etc/config/equipe_dashboard" 2>/dev/null || true

	_ark_rrm_uci set equipe_dashboard.rrm=rrm
	if [ "$ch_mode" = "manual" ] && [ "$tpc_mode" = "manual" ] && [ "$roam_prof" = "conservative" ]; then
		_ark_rrm_uci set equipe_dashboard.rrm.enabled='0'
	else
		_ark_rrm_uci set equipe_dashboard.rrm.enabled='1'
	fi
	_ark_rrm_uci set "equipe_dashboard.rrm.channel_mode=${ch_mode}"
	_ark_rrm_uci set "equipe_dashboard.rrm.tpc_mode=${tpc_mode}"
	_ark_rrm_uci set "equipe_dashboard.rrm.quiet_hour=${q_hr}"
	_ark_rrm_uci set "equipe_dashboard.rrm.allow_dfs_160=${allow_dfs}"
	_ark_rrm_uci set "equipe_dashboard.rrm.policy_6g_2ap=${pol_6g}"
	_ark_rrm_uci set equipe_dashboard.roaming=roaming
	_ark_rrm_uci set "equipe_dashboard.roaming.profile=${roam_prof}"
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg

	# Aplica preset estatico se tpc_mode=balanced
	wifi_dirty=0
	if [ "$tpc_mode" = "balanced" ]; then
		r2="$(_ark_rrm_radio_by_band 2g 2>/dev/null || true)"
		r5="$(_ark_rrm_radio_by_band 5g 2>/dev/null || true)"
		r6="$(_ark_rrm_radio_by_band 6g 2>/dev/null || true)"
		ark_wifi_txpower_profile balanced "$r2" "$r5" "$r6"
		wifi_dirty=1
	fi

	# Aplica calibracao de roaming (usteer + 802.11r simetrico por SSID)
	if ! { command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; }; then
		if [ -f "${root_p}/etc/config/usteer" ] || [ -x "${root_p}/etc/init.d/usteer" ]; then
			ark_usteer_apply_defaults "$roam_prof" 2>/dev/null || true
		fi
		for sec in $(_ark_rrm_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			ark_roaming_apply_11r_iface "$sec" "" "$roam_prof" && wifi_dirty=1
		done
		[ "$wifi_dirty" = "1" ] && _ark_rrm_uci commit wireless 2>/dev/null || true
	fi

	_ark_rrm_sync_quiet_cron "$ch_mode" "$tpc_mode" "$q_hr"

	if [ -z "$root_p" ]; then
		if [ "$wifi_dirty" = "1" ]; then
			(
				trap '' HUP
				sleep 1
				wifi reload >/dev/null 2>&1 || true
				sleep 4
				[ -x /etc/init.d/ark-rrmd ] && /etc/init.d/ark-rrmd reload >/dev/null 2>&1 || true
				[ -x /etc/init.d/usteer ] && /etc/init.d/usteer reload >/dev/null 2>&1 || true
				[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind reload >/dev/null 2>&1 || true
			) </dev/null >/dev/null 2>&1 &
		else
			[ -x /etc/init.d/ark-rrmd ] && /etc/init.d/ark-rrmd reload >/dev/null 2>&1 || true
			[ -x /etc/init.d/usteer ] && /etc/init.d/usteer reload >/dev/null 2>&1 || true
			[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind reload >/dev/null 2>&1 || true
		fi
	fi

	printf '{"ok":true,"channel_mode":"%s","tpc_mode":"%s","roaming_profile":"%s","quiet_hour":"%s","allow_dfs_160":%s,"policy_6g_2ap":"%s"}\n' \
		"$ch_mode" "$tpc_mode" "$roam_prof" "$q_hr" "$([ "$allow_dfs" = "1" ] && echo true || echo false)" "$pol_6g"
}

# Executa ark-rrmd.uc preservando codigo de erro/stderr quando ok=false (retorna 127 se indisponivel -> fallback POSIX).
_ark_rrm_run_ucode() {
	local subcmd rrmd_uc out rc err_msg
	subcmd="${1:-simulate}"
	rrmd_uc="${ARK_LIB_DIR:-/usr/lib/ark}/ark-rrmd.uc"
	[ "${ARK_RRM_FORCE_POSIX:-0}" != "1" ] && [ -f "$rrmd_uc" ] && command -v ucode >/dev/null 2>&1 || return 127
	if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then return 127; fi
	rc=0
	out="$(ucode "$rrmd_uc" "$subcmd" 2>/dev/null)" || rc=$?
	case "$out" in
		*\"ok\":false*|*\"ok\":\ false*)
			err_msg="$(_ark_rrm_json_get_str "$out" "error")"
			printf '%s\n' "$out"
			printf '%s\n' "${err_msg:-Falha ao executar ark-rrmd ($subcmd)}" >&2
			[ "$rc" -ne 0 ] && return "$rc"
			return 1
			;;
		\{*\"ok\":true*\}|\{*\"ok\":\ true*\})
			printf '%s\n' "$out"
			return "$rc"
			;;
	esac
	return 127
}

# RPC: rrm-simulate
ark_rrm_rpc_simulate() {
	local rc=0
	_ark_rrm_run_ucode simulate || rc=$?
	[ "$rc" -ne 127 ] && return "$rc"
	ark_rrm_posix_fallback_simulate
}

# RPC: rrm-apply [now|schedule]
ark_rrm_rpc_apply() {
	local mode root_p q_hr ch_mode tpc_mode rc
	mode="${1:-now}"; root_p="${ARK_ROOT:-}"
	case "$mode" in
		schedule|sched|quiet)
			q_hr="$(_ark_rrm_uci get equipe_dashboard.rrm.quiet_hour 2>/dev/null || echo '03:00')"
			q_hr="$(_ark_rrm_normalize_quiet_hour "$q_hr" 2>/dev/null || echo '03:00')"
			ch_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.channel_mode 2>/dev/null || echo 'local_auto')"
			tpc_mode="$(_ark_rrm_uci get equipe_dashboard.rrm.tpc_mode 2>/dev/null || echo 'balanced')"
			mkdir -p "${root_p}/etc/config" "${root_p}/tmp" 2>/dev/null || true
			[ -f "${root_p}/etc/config/equipe_dashboard" ] || touch "${root_p}/etc/config/equipe_dashboard" 2>/dev/null || true
			_ark_rrm_uci set equipe_dashboard.rrm=rrm
			_ark_rrm_uci set equipe_dashboard.rrm.pending_apply='1'
			_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
			_ark_rrm_protect_dashboard_cfg
			date +%s > "${root_p}/tmp/ark-rrm-pending-apply" 2>/dev/null || true
			_ark_rrm_sync_quiet_cron "$ch_mode" "$tpc_mode" "$q_hr"
			printf '{"ok":true,"mode":"schedule","quiet_hour":"%s","pending_apply":true}\n' "$q_hr"
			return 0
			;;
		now|"")
			rc=0
			_ark_rrm_run_ucode apply || rc=$?
			[ "$rc" -ne 127 ] && return "$rc"
			ark_rrm_posix_fallback_apply
			;;
		*)
			echo "Modo rrm-apply invalido: $mode (use now ou schedule)" >&2
			return 2
			;;
	esac
}

# RPC: cluster-reconnect [pair_token] [master_ip]
# No Mestre: garante cluster_token (0600) e abre janela de 180s.
# No Satelite: sincroniza apenas cluster_token do master_ip sem refazer bridge/SSIDs.
ark_cluster_rpc_reconnect() {
	local role root_p pair_tok exp_ts req_tok master_ip host_url redir_https schemes sc resp pulled_tok pulled_ca
	role="$(_ark_rrm_detect_role)"
	root_p="${ARK_ROOT:-}"

	if [ "$role" != "secondary" ]; then
		ark_cluster_commit_secret
		pair_tok=""
		if [ -r /dev/urandom ]; then
			pair_tok="$(head -c 24 /dev/urandom 2>/dev/null | tr -dc 'A-HJ-NP-Za-km-z2-9' 2>/dev/null | head -c 12 || true)"
		fi
		[ "${#pair_tok}" -ge 8 ] || pair_tok="$(printf '%s%s' "$$" "$(date +%s 2>/dev/null || echo 1)" | _ark_cluster_sha256_stdin | head -c 12)"
		exp_ts=$(( $(date +%s 2>/dev/null || echo 0) + 180 ))
		mkdir -p "${root_p}/tmp" 2>/dev/null || true
		rm -f "${root_p}/tmp/ark-mesh-pair.token" 2>/dev/null || true
		( umask 077; printf '%s %s\n' "$pair_tok" "$exp_ts" > "${root_p}/tmp/ark-mesh-pair.token" )
		printf '{"ok":true,"role":"master","token":"%s","expires_in":180,"has_cluster_token":true}\n' "$(json_escape "$pair_tok")"
		return 0
	fi

	# Modo Satelite / Secundario: busca apenas cluster_token do master_ip sem tocar bridge/SSIDs
	req_tok="$(printf '%s' "${1:-}" | tr -cd 'A-Za-z0-9_-')"
	master_ip="${2:-$(_ark_cluster_resolve_master_ip 2>/dev/null || true)}"
	if ! _ark_cluster_valid_ip "$master_ip"; then
		echo "IP do Roteador Mestre nao configurado para reconexao do cluster." >&2
		return 1
	fi
	[ -n "$req_tok" ] || req_tok="$(_ark_rrm_uci get equipe_dashboard.mesh.cluster_token 2>/dev/null | tr -cd 'A-Za-z0-9_-' || true)"

	case "$master_ip" in *:*) host_url="[${master_ip}]" ;; *) host_url="$master_ip" ;; esac
	redir_https="$(_ark_rrm_uci get uhttpd.main.redirect_https 2>/dev/null || echo '0')"
	if [ "$redir_https" = "1" ] || [ -s "${root_p}/etc/ark-router/cluster-master.crt" ]; then
		schemes="https http"
	else
		schemes="http https"
	fi

	resp=""
	pulled_tok=""
	pulled_ca=""
	for sc in $schemes; do
		if [ -n "$req_tok" ]; then
			resp="$(_ark_cluster_fetch_raw "$sc" "${sc}://${host_url}/cgi-bin/ark-mesh-export" "GET" "Bearer ${req_tok}" "" 5 2>/dev/null || true)"
		else
			resp="$(_ark_cluster_fetch_raw "$sc" "${sc}://${host_url}/cgi-bin/ark-mesh-export" "GET" "" "" 5 2>/dev/null || true)"
		fi
		pulled_tok="$(_ark_rrm_json_get_str "$resp" "cluster_token" | tr -cd 'A-Za-z0-9_-')"
		if [ "${#pulled_tok}" -ge 12 ]; then
			pulled_ca="$(_ark_rrm_json_get_str "$resp" "cluster_ca_pem")"
			break
		fi
	done

	if [ "${#pulled_tok}" -lt 12 ]; then
		echo "Falha ao sincronizar cluster_token do Mestre (${master_ip}): abra a janela de 180s no Mestre e informe o codigo." >&2
		return 1
	fi

	[ -n "$pulled_ca" ] && ark_cluster_save_master_cert "$pulled_ca" >/dev/null 2>&1 || true
	ark_cluster_commit_secret "$pulled_tok"
	_ark_rrm_uci set equipe_dashboard.general=general 2>/dev/null || true
	_ark_rrm_uci set "equipe_dashboard.mesh.master_ip=${master_ip}"
	_ark_rrm_uci set "equipe_dashboard.general.master_ip=${master_ip}"
	_ark_rrm_uci commit equipe_dashboard 2>/dev/null || true
	_ark_rrm_protect_dashboard_cfg
	ark_cluster_send_heartbeat "$master_ip" >/dev/null 2>&1 || true

	printf '{"ok":true,"role":"secondary","master_ip":"%s","synced":true,"has_cluster_token":true}\n' "$(json_escape "$master_ip")"
	return 0
}

# RPC: cluster-peers
ark_cluster_rpc_peers() {
	ark_cluster_peers_json
}

# Dispatcher principal do modulo RRM / Cluster
handle_rrm() {
	local cmd
	cmd="${1:-}"
	shift 2>/dev/null || true
	case "$cmd" in
		rrm-status) ark_rrm_rpc_status "$@" ;;
		rrm-config-set) ark_rrm_rpc_config_set "$@" ;;
		rrm-simulate) ark_rrm_rpc_simulate "$@" ;;
		rrm-apply) ark_rrm_rpc_apply "$@" ;;
		rrm-quiet-tick) ark_rrm_quiet_window_tick "$@" ;;
		cluster-reconnect) ark_cluster_rpc_reconnect "$@" ;;
		cluster-peers) ark_cluster_rpc_peers "$@" ;;
		rrm-adv-*|rrm-ftsae-*|rrm-punct-*|rrm-11k-*|rrm-afc-*) . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/rrm_adv.sh"; handle_rrm_adv "$cmd" "$@" ;;
		*)
			echo "Comando RRM/Cluster desconhecido: $cmd" >&2
			return 1
			;;
	esac
}
