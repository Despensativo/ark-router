#!/bin/sh
# /usr/lib/ark/modules/adblock.sh - AdBlock DNS Blocker & Filter Module
# Compatible with BusyBox /bin/ash, OpenWrt 19.07 to 25.12

[ -z "${_ARK_ADBLOCK_SH_LOADED:-}" ] || return 0
_ARK_ADBLOCK_SH_LOADED=1

[ -n "${ARK_LIB_DIR:-}" ] || ARK_LIB_DIR="/usr/lib/ark"
. "${ARK_LIB_DIR}/common.sh"
. "${ARK_LIB_DIR}/logging.sh"
. "${ARK_LIB_DIR}/validation.sh"

_adblock_pass_file() {
	printf '%s/etc/ark/adguard.pass' "${ARK_ROOT:-}"
}

_adblock_write_pass() {
	local pw="$1" pfile pdir tmp
	pfile="$(_adblock_pass_file)"
	pdir="$(dirname "$pfile")"
	( umask 077; mkdir -p "$pdir" 2>/dev/null && chmod 700 "$pdir" 2>/dev/null || true )
	tmp="$(umask 077; mktemp "${pfile}.XXXXXX" 2>/dev/null || printf '%s' "${pfile}.tmp.$$")"
	( umask 077; printf '%s\n' "$pw" > "$tmp" ) && chmod 600 "$tmp" 2>/dev/null && mv -f "$tmp" "$pfile" || rm -f "$tmp"
	uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete equipe_perf.settings.adguard_pass 2>/dev/null || true
	uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit equipe_perf 2>/dev/null || true
}

_adblock_scrub_legacy_pass() {
	local mode="${1:-}" pfile legacy has_hash
	legacy="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_pass 2>/dev/null || true)"
	[ -n "$legacy" ] || return 0
	pfile="$(_adblock_pass_file)"
	has_hash="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_pass_hash 2>/dev/null || true)"
	if [ "$mode" = "force" ] || [ -n "$has_hash" ] || { [ -f "$pfile" ] && [ ! -L "$pfile" ]; }; then
		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete equipe_perf.settings.adguard_pass 2>/dev/null || true
		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} commit equipe_perf 2>/dev/null || true
	fi
}

_adblock_read_pass() {
	local pfile legacy has_hash
	pfile="$(_adblock_pass_file)"
	if [ -f "$pfile" ] && [ ! -L "$pfile" ]; then
		_adblock_scrub_legacy_pass force
		head -n 1 "$pfile" 2>/dev/null || true
		return 0
	fi
	has_hash="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_pass_hash 2>/dev/null || true)"
	legacy="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_pass 2>/dev/null || true)"
	if [ -n "$has_hash" ] && [ -n "$legacy" ]; then
		_adblock_scrub_legacy_pass force
		return 0
	fi
	if [ -n "$legacy" ]; then
		_adblock_write_pass "$legacy"
		printf '%s' "$legacy"
	fi
}

_adblock_basic_auth_b64() {
	local cred="admin:$1"
	if command -v base64 >/dev/null 2>&1; then
		printf '%s' "$cred" | base64 2>/dev/null | tr -d '\r\n'
	elif command -v openssl >/dev/null 2>&1; then
		printf '%s' "$cred" | openssl base64 -A 2>/dev/null | tr -d '\r\n'
	elif command -v python3 >/dev/null 2>&1; then
		python3 -c 'import base64, sys; sys.stdout.write(base64.b64encode(sys.stdin.buffer.read()).decode("ascii"))' <<EOF_CRED
$cred
EOF_CRED
	fi
}

_adblock_fix_yaml_perms() {
	local y="$1" ydir
	[ -n "$y" ] && [ -f "$y" ] || return 0
	if [ -z "${ARK_ROOT:-}" ]; then
		ydir="$(dirname "$y")"
		chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
		chown adguardhome:adguardhome "$y" 2>/dev/null || true
		if [ "$ydir" != "/etc" ] && [ "$ydir" != "/" ]; then
			chown adguardhome:adguardhome "$ydir" 2>/dev/null || true
		fi
	fi
	chmod 600 "$y" 2>/dev/null || true
}

_adblock_gen_random_pass() {
	local pw=""
	if [ -r /dev/urandom ]; then
		pw="$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | head -c 20 || true)"
	fi
	if [ "${#pw}" -lt 12 ] && command -v openssl >/dev/null 2>&1; then
		pw="$(openssl rand -base64 24 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c 20 || true)"
	fi
	if [ "${#pw}" -lt 12 ] && [ -r /proc/sys/kernel/random/uuid ]; then
		pw="$(cat /proc/sys/kernel/random/uuid /proc/sys/kernel/random/uuid 2>/dev/null | tr -dc 'A-Za-z0-9' | head -c 20 || true)"
	fi
	printf '%s' "$pw"
}

_adblock_gen_bcrypt_hash() {
	# Reads plaintext password from stdin (never argv) and prints a valid $2a$/$2b$/$2y$ bcrypt hash.
	local pw="" h="" tmp_dir="" agh_bin="" agh_pid="" esc_pw="" body="" i=""
	IFS= read -r pw || true
	[ -n "$pw" ] || return 1

	if command -v htpasswd >/dev/null 2>&1; then
		h="$(printf '%s\n' "$pw" | htpasswd -niB -C 10 admin 2>/dev/null | awk -F: 'NR==1{print $2; exit}' || true)"
	fi

	if [ -z "$h" ] && command -v python3 >/dev/null 2>&1; then
		h="$(printf '%s' "$pw" | python3 -c '
import sys
pw = sys.stdin.read().encode("utf-8")
try:
    import bcrypt
    print(bcrypt.hashpw(pw, bcrypt.gensalt(rounds=10)).decode("ascii"))
except Exception:
    sys.exit(1)
' 2>/dev/null || true)"
	fi

	if [ -z "$h" ] && [ -z "${ARK_ROOT:-}" ]; then
		[ -x /usr/bin/AdGuardHome ] && agh_bin="/usr/bin/AdGuardHome"
		[ -z "$agh_bin" ] && [ -x /usr/bin/adguardhome ] && agh_bin="/usr/bin/adguardhome"
		if [ -n "$agh_bin" ] && { command -v curl >/dev/null 2>&1 || command -v nc >/dev/null 2>&1; }; then
			tmp_dir="$(umask 077; mktemp -d /tmp/ark-agh-init.XXXXXX 2>/dev/null || true)"
			if [ -n "$tmp_dir" ] && [ -d "$tmp_dir" ]; then
				"$agh_bin" --no-check-update -c "${tmp_dir}/init.yaml" -w "$tmp_dir" --web-addr "127.0.0.1:39471" >/dev/null 2>&1 &
				agh_pid=$!
				esc_pw="$(printf '%s' "$pw" | sed 's/\\/\\\\/g; s/"/\\"/g')"
				body="{\"web\":{\"ip\":\"127.0.0.1\",\"port\":39471,\"status\":\"\"},\"dns\":{\"ip\":\"127.0.0.1\",\"port\":53971,\"status\":\"\"},\"username\":\"admin\",\"password\":\"${esc_pw}\"}"
				i=0
				while [ "$i" -lt 6 ]; do
					if command -v curl >/dev/null 2>&1; then
						if printf '%s' "$body" | curl -sS --max-time 2 -X POST -H 'Content-Type: application/json' --data-binary @- 'http://127.0.0.1:39471/control/install/configure' >/dev/null 2>&1; then
							[ -s "${tmp_dir}/init.yaml" ] && break
						fi
					elif command -v nc >/dev/null 2>&1; then
						printf 'POST /control/install/configure HTTP/1.1\r\nHost: 127.0.0.1:39471\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s' "${#body}" "$body" | nc -w 2 127.0.0.1 39471 >/dev/null 2>&1 || true
						[ -s "${tmp_dir}/init.yaml" ] && break
					fi
					sleep 1
					i=$((i + 1))
				done
				[ -n "$agh_pid" ] && kill "$agh_pid" >/dev/null 2>&1 || true
				wait "$agh_pid" 2>/dev/null || true
				if [ -s "${tmp_dir}/init.yaml" ]; then
					h="$(awk '
						/^users:/ { in_u=1; next }
						in_u && /^[^[:space:]#]/ { in_u=0 }
						in_u && /^[[:space:]]*password:[[:space:]]*/ {
							v = $0
							sub(/^[[:space:]]*password:[[:space:]]*/, "", v)
							gsub(/^[\x27"]|[\x27"][[:space:]]*$/, "", v)
							print v
							exit
						}
					' "${tmp_dir}/init.yaml" 2>/dev/null || true)"
				fi
				rm -rf "$tmp_dir" 2>/dev/null || true
			fi
		fi
	fi

	if printf '%s\n' "$h" | grep -Eq '^\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}$'; then
		printf '%s' "$h"
		return 0
	fi
	return 1
}

_adblock_yaml_read_user_rules() {
	local y="$1"
	[ -n "$y" ] && [ -f "$y" ] || { printf '|'; return 0; }
	LC_ALL=C awk '
	BEGIN { in_ur = 0; bl = ""; wl = "" }
	/^user_rules:/ {
		in_ur = 1
		next
	}
	in_ur && /^[A-Za-z0-9_-]+:/ {
		in_ur = 0
	}
	in_ur {
		s = $0
		sub(/\r$/, "", s)
		sub(/^[[:space:]]+/, "", s)
		sub(/[[:space:]]+$/, "", s)
		if (s == "" || substr(s, 1, 1) == "#") next
		if (substr(s, 1, 1) == "-") {
			sub(/^-[[:space:]]*/, "", s)
		}
		if ((substr(s, 1, 1) == "\047" && substr(s, length(s), 1) == "\047") || (substr(s, 1, 1) == "\"" && substr(s, length(s), 1) == "\"")) {
			s = substr(s, 2, length(s) - 2)
		}
		low = tolower(s)
		if (low ~ /^@@\|\|[a-z0-9.-]+\^?(\$important)?$/) {
			d = low
			sub(/^@@\|\|/, "", d)
			sub(/\^?(\$important)?$/, "", d)
			if (d != "" && !(d in seen_wl)) {
				seen_wl[d] = 1
				wl = (wl == "" ? d : wl "," d)
			}
		} else if (low ~ /^\|\|[a-z0-9.-]+\^?$/) {
			d = low
			sub(/^\|\|/, "", d)
			sub(/\^$/, "", d)
			if (d != "" && !(d in seen_bl)) {
				seen_bl[d] = 1
				bl = (bl == "" ? d : bl "," d)
			}
		}
	}
	END { printf "%s|%s", bl, wl }
	' "$y" 2>/dev/null || printf '|'
}

_adblock_yaml_write_user_rules() {
	local y="$1" bl_arg="$2" wl_arg="$3"
	[ -n "$y" ] && [ -f "$y" ] || return 1
	(
		umask 077
		LC_ALL=C awk -v raw_bl="$bl_arg" -v raw_wl="$wl_arg" '
		function valid_dom(d) {
			return (d ~ /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$/)
		}
		BEGIN {
			has_bl = (raw_bl != "__KEEP_EXISTING__")
			has_wl = (raw_wl != "__KEEP_EXISTING__")
			n_nbl = 0; n_nwl = 0
			if (has_bl && raw_bl != "") {
				c = split(raw_bl, arr, ",")
				for (i = 1; i <= c; i++) {
					d = tolower(arr[i])
					gsub(/^[[:space:]]+|[[:space:]]+$/, "", d)
					if (valid_dom(d) && !(d in seen_nbl)) {
						seen_nbl[d] = 1
						nbl[++n_nbl] = d
					}
				}
			}
			if (has_wl && raw_wl != "") {
				c = split(raw_wl, arr, ",")
				for (i = 1; i <= c; i++) {
					d = tolower(arr[i])
					gsub(/^[[:space:]]+|[[:space:]]+$/, "", d)
					if (valid_dom(d) && !(d in seen_nwl)) {
						seen_nwl[d] = 1
						nwl[++n_nwl] = d
					}
				}
			}
			idx_ur = 0; end_ur = 0; in_ur = 0; nr = 0
			n_ebl = 0; n_ewl = 0; n_eoth = 0
		}
		{
			sub(/\r$/, "")
			lines[++nr] = $0
			if (idx_ur == 0 && /^user_rules:/) {
				idx_ur = nr
				in_ur = 1
				next
			}
			if (in_ur && /^[A-Za-z0-9_-]+:/) {
				end_ur = nr
				in_ur = 0
			}
			if (in_ur) {
				s = $0
				sub(/^[[:space:]]+/, "", s)
				sub(/[[:space:]]+$/, "", s)
				if (s == "") next
				if (substr(s, 1, 1) == "-") {
					sub(/^-[[:space:]]*/, "", s)
				}
				if ((substr(s, 1, 1) == "\047" && substr(s, length(s), 1) == "\047") || (substr(s, 1, 1) == "\"" && substr(s, length(s), 1) == "\"")) {
					s = substr(s, 2, length(s) - 2)
				}
				low = tolower(s)
				if (low ~ /^@@\|\|[a-z0-9.-]+\^?(\$important)?$/) {
					d = low
					sub(/^@@\|\|/, "", d)
					sub(/\^?(\$important)?$/, "", d)
					if (valid_dom(d) && !(d in seen_ewl)) {
						seen_ewl[d] = 1
						ewl[++n_ewl] = d
					}
				} else if (low ~ /^\|\|[a-z0-9.-]+\^?$/) {
					d = low
					sub(/^\|\|/, "", d)
					sub(/\^$/, "", d)
					if (valid_dom(d) && !(d in seen_ebl)) {
						seen_ebl[d] = 1
						ebl[++n_ebl] = d
					}
				} else if (s != "" && !(s in seen_eoth)) {
					seen_eoth[s] = 1
					eoth[++n_eoth] = s
				}
			}
		}
		function print_ur(   i, cnt, r) {
			cnt = 0
			if (has_wl) {
				for (i = 1; i <= n_nwl; i++) out[++cnt] = "  - \047@@||" nwl[i] "^$important\047"
			} else {
				for (i = 1; i <= n_ewl; i++) out[++cnt] = "  - \047@@||" ewl[i] "^$important\047"
			}
			if (has_bl) {
				for (i = 1; i <= n_nbl; i++) out[++cnt] = "  - \047||" nbl[i] "^\047"
			} else {
				for (i = 1; i <= n_ebl; i++) out[++cnt] = "  - \047||" ebl[i] "^\047"
			}
			for (i = 1; i <= n_eoth; i++) {
				r = eoth[i]
				gsub(/\047/, "\047\047", r)
				out[++cnt] = "  - \047" r "\047"
			}
			if (cnt == 0) {
				print "user_rules: []"
			} else {
				print "user_rules:"
				for (i = 1; i <= cnt; i++) print out[i]
			}
		}
		END {
			if (idx_ur > 0) {
				if (end_ur == 0) end_ur = nr + 1
				for (i = 1; i < idx_ur; i++) print lines[i]
				print_ur()
				for (i = end_ur; i <= nr; i++) print lines[i]
			} else {
				for (i = 1; i <= nr; i++) print lines[i]
				print_ur()
			}
		}
		' "$y" > "${y}.tmp" && mv -f "${y}.tmp" "$y"
	)
}

_adblock_sync_cloud_wl_doh() {
	local want="${1:-0}" root_p="${ARK_ROOT:-}" cfg_f
	cfg_f="${UCI_CONFIG_DIR:-${root_p}/etc/config}/https-dns-proxy"
	if [ "$want" != "1" ]; then
		if [ -f "$cfg_f" ] && uci -q get https-dns-proxy.ark_doh_wl >/dev/null 2>&1; then
			uci -q delete https-dns-proxy.ark_doh_wl 2>/dev/null || true
			uci commit https-dns-proxy 2>/dev/null || true
			[ -z "$root_p" ] && [ -x /etc/init.d/https-dns-proxy ] && /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
		fi
		return 0
	fi
	if ! command -v ark_has_doh_proxy >/dev/null 2>&1 || ! ark_has_doh_proxy; then
		return 1
	fi
	mkdir -p "$(dirname "$cfg_f")" 2>/dev/null || true
	[ -f "$cfg_f" ] || touch "$cfg_f" 2>/dev/null || true
	uci -q set https-dns-proxy.ark_doh_wl=https-dns-proxy
	uci -q set https-dns-proxy.ark_doh_wl.bootstrap_dns='1.1.1.1,1.0.0.1'
	uci -q set https-dns-proxy.ark_doh_wl.resolver_url='https://cloudflare-dns.com/dns-query'
	uci -q set https-dns-proxy.ark_doh_wl.listen_addr='127.0.0.1'
	uci -q set https-dns-proxy.ark_doh_wl.listen_port='5055'
	uci -q set https-dns-proxy.ark_doh_wl.user='nobody'
	uci -q set https-dns-proxy.ark_doh_wl.group='nogroup'
	uci commit https-dns-proxy 2>/dev/null || true
	if [ -z "$root_p" ]; then
		if [ -x /etc/init.d/https-dns-proxy ]; then
			/etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
		fi
		local _wi=0 _ok5055=0
		while [ "$_wi" -lt 3 ]; do
			if grep -qi ':13BF ' /proc/net/udp /proc/net/tcp 2>/dev/null || \
			   ss -lnu 2>/dev/null | grep -Eq ':5055([[:space:]]|$)' || \
			   netstat -lnu 2>/dev/null | grep -Eq ':5055([[:space:]]|$)'; then
				_ok5055=1
				break
			fi
			sleep 1
			_wi=$((_wi + 1))
		done
		if [ "$_ok5055" != "1" ]; then
			uci -q delete https-dns-proxy.ark_doh_wl 2>/dev/null || true
			uci commit https-dns-proxy 2>/dev/null || true
			return 1
		fi
	fi
	return 0
}

adblock_status_json() {
	local mem_total_kb overlay_free_kb mem_total_mb recommended_cache_mb local_installed adguard_installed local_active adguard_running overlay_free_mb supported_profile cloud_active active mode rules_count
	local cache_size_mb parental_enabled protection_enabled safesearch_enabled cloud_cache web_port raw_bytes raw_port lan_ip web_url stat_queries stat_blocked
	local stat_blocked_pct stat_avg_ms stat_running stats_raw stored_pass stat_time zt_access zt_web_url zt_dev zt_ip cloud_provider
	local custom_blacklist custom_whitelist nextdns_id doh_installed doh_active user_disabled user_removed feature_hidden agh_yaml agh_api_host raw_addr
	local auth_configured dns_intercept dns_intercept_pref agh_rules agh_bl agh_wl adblock_installable adblock_reason
	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	overlay_free_kb="$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb="$(df -Pk / 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb=0

	mem_total_mb=$((mem_total_kb / 1024))
	recommended_cache_mb=16
	if [ "$mem_total_mb" -ge 700 ]; then
		recommended_cache_mb=64
	elif [ "$mem_total_mb" -ge 380 ]; then
		recommended_cache_mb=32
	fi

	agh_yaml="$(_adblock_yaml_path)"
	adguard_installed=false
	if [ -x "${ARK_ROOT:-}/usr/bin/AdGuardHome" ] || [ -x "${ARK_ROOT:-}/usr/bin/adguardhome" ] || [ -x "${ARK_ROOT:-}/etc/init.d/adguardhome" ] || [ -f "$agh_yaml" ] || [ -d "${ARK_ROOT:-}/tmp/adguardhome" ] || installed adguardhome; then
		adguard_installed=true
	fi
	local_installed="$adguard_installed"
	if [ "$local_installed" = "false" ] && installed adblock; then
		local_installed=true
	fi
	if [ "$(uci -q get equipe_dashboard.adblock.user_removed 2>/dev/null)" = "1" ]; then
		local_installed=false
		adguard_installed=false
	fi

	adguard_running=false
	if { pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -f 'adguardhome' >/dev/null 2>&1; } && _ark_local_port_5335_listening; then
		adguard_running=true
	fi
	local_active=false
	if [ "$adguard_running" = "true" ] || [ "$(uci -q get adblock.global.adb_enabled 2>/dev/null)" = "1" ]; then
		local_active=true
	fi

	overlay_free_mb=$((overlay_free_kb / 1024))
	supported_profile="full"
	if [ "$mem_total_kb" -lt 300000 ] || { ! $local_installed && [ "$overlay_free_kb" -lt 15000 ]; }; then
		supported_profile="lite"
	fi

	cloud_active=false
	[ "$(uci -q get equipe_perf.settings.adblock_cloud || printf 0)" = 1 ] && cloud_active=true

	active=false
	mode="none"
	if $local_active; then
		active=true
		mode="local"
	elif $cloud_active; then
		active=true
		mode="cloud"
	fi
	if [ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ] || { [ "$local_installed" = "false" ] && [ "$cloud_active" = "false" ]; }; then
		[ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ] && active=false
	fi

	rules_count=0
	cache_size_mb="$recommended_cache_mb"
	parental_enabled=false
	protection_enabled=true
	safesearch_enabled=false
	cloud_cache="$(uci -q get dhcp.@dnsmasq[0].cachesize || printf 25000)"
	[ "$cloud_cache" -gt 0 ] 2>/dev/null || cloud_cache=25000
	web_port=3000
	auth_configured=false

	agh_api_host="127.0.0.1"
	if [ -f "$agh_yaml" ]; then
		if [ "$mode" = "local" ] && [ "$adguard_running" = "true" ]; then
			rules_count="$(find "${ARK_ROOT:-}/tmp/lib/adguardhome" "${ARK_ROOT:-}/var/lib/adguardhome" -type f -name '*.txt' -exec cat {} + 2>/dev/null | wc -l | tr -d ' ')"
			case "$rules_count" in ''|*[!0-9]*) rules_count=0 ;; esac
		fi

		raw_bytes="$(awk '/^  cache_size:/ {print $2; exit}' "$agh_yaml" 2>/dev/null)"
		if [ -n "$raw_bytes" ] && [ "$raw_bytes" -gt 0 ] 2>/dev/null; then
			cache_size_mb=$((raw_bytes / 1048576))
		fi

		raw_addr="$(awk '/^[[:space:]]*address:[[:space:]]*[0-9.]+:[0-9]+/ {print $2; exit}' "$agh_yaml" 2>/dev/null | tr -d ' ')"
		raw_port="${raw_addr##*:}"
		case "$raw_port" in
			''|*[!0-9]*) ;;
			*) [ "$raw_port" -ge 1 ] && [ "$raw_port" -le 65535 ] && web_port="$raw_port" ;;
		esac
		case "${raw_addr%:*}" in
			''|0.0.0.0) agh_api_host="127.0.0.1" ;;
			*) agh_api_host="${raw_addr%:*}" ;;
		esac

		[ "$(awk '/^  parental_enabled:/ {print $2; exit}' "$agh_yaml" 2>/dev/null)" = "true" ] && parental_enabled=true
		[ "$(awk '/^  safebrowsing_enabled:/ {print $2; exit}' "$agh_yaml" 2>/dev/null)" = "false" ] && protection_enabled=false
		[ "$(awk '/^  safe_search:/ {in_ss=1; next} in_ss && /^  [^[:space:]]/ {in_ss=0} in_ss && /^    enabled:/ {print $2; exit}' "$agh_yaml" 2>/dev/null)" = "true" ] && safesearch_enabled=true
		if awk '
			/^users:/ { in_u = 1; next }
			in_u && /^[^[:space:]#]/ { in_u = 0 }
			in_u && /^[[:space:]]*-[[:space:]]*name:/ { found = 1; exit }
			END { exit !found }
		' "$agh_yaml" 2>/dev/null; then
			auth_configured=true
		fi
	fi
	if [ "$mode" = "cloud" ]; then
		rules_count=450000
		parental_enabled=false
		[ "$(uci -q get equipe_perf.settings.adblock_parental 2>/dev/null || echo 0)" = "1" ] && parental_enabled=true
	fi

	lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
	lan_ip="${lan_ip%%/*}"
	web_url="http://${lan_ip}:${web_port}"

	stat_queries=0
	stat_blocked=0
	stat_blocked_pct=0
	stat_avg_ms="0.0"
	stat_running=false
	if [ "$adguard_running" = "true" ]; then
		stat_running=true
		stats_raw=""
		stored_pass="$(_adblock_read_pass)"
		if [ -n "$stored_pass" ]; then
			if command -v curl >/dev/null 2>&1; then
				local _c_pass
				_c_pass="$(printf '%s' "$stored_pass" | sed 's/\\/\\\\/g; s/"/\\"/g')"
				stats_raw="$(printf 'user = "admin:%s"\n' "$_c_pass" | curl -sS --max-time 2 -K - "http://${agh_api_host}:${web_port}/control/stats" 2>/dev/null || true)"
			elif command -v nc >/dev/null 2>&1; then
				local _b64
				_b64="$(_adblock_basic_auth_b64 "$stored_pass")"
				if [ -n "$_b64" ]; then
					stats_raw="$(printf 'GET /control/stats HTTP/1.1\r\nHost: %s:%s\r\nAuthorization: Basic %s\r\nConnection: close\r\n\r\n' "$agh_api_host" "$web_port" "$_b64" | nc -w 3 "$agh_api_host" "$web_port" 2>/dev/null | awk 'body{print} /^\r?$/{body=1}' || true)"
				fi
			fi
		elif command -v uclient-fetch >/dev/null 2>&1; then
			stats_raw="$(uclient-fetch -q -O - --timeout=2 "http://${agh_api_host}:${web_port}/control/stats" 2>/dev/null || true)"
		elif command -v wget >/dev/null 2>&1; then
			stats_raw="$(wget -q -O - -T 2 "http://${agh_api_host}:${web_port}/control/stats" 2>/dev/null || true)"
		fi
		if [ -n "$stats_raw" ]; then
			stat_queries="$(printf '%s' "$stats_raw" | awk -F'"num_dns_queries":' '{print $2}' | awk -F'[,}]' '{print $1}' | tr -d ' ')"
			stat_blocked="$(printf '%s' "$stats_raw" | awk -F'"num_blocked_filtering":' '{print $2}' | awk -F'[,}]' '{print $1}' | tr -d ' ')"
			stat_time="$(printf '%s' "$stats_raw" | awk -F'"avg_processing_time":' '{print $2}' | awk -F'[,}]' '{print $1}' | tr -d ' ')"
			case "$stat_queries" in ''|*[!0-9]*) stat_queries=0 ;; esac
			case "$stat_blocked" in ''|*[!0-9]*) stat_blocked=0 ;; esac
			if [ "$stat_queries" -gt 0 ] && [ "$stat_blocked" -gt 0 ]; then
				stat_blocked_pct=$(( (stat_blocked * 100) / stat_queries ))
			fi
			if [ -n "$stat_time" ]; then
				stat_avg_ms="$(awk -v t="$stat_time" 'BEGIN { printf "%.1f", (t * 1000) }' 2>/dev/null || echo "0.0")"
			fi
		fi
	fi

	zt_access=false
	if [ "$(uci -q get equipe_perf.settings.adblock_zerotier_access 2>/dev/null || echo 0)" = "1" ]; then
		zt_access=true
	fi

	zt_web_url=""
	zt_dev="$(uci -q get firewall.zerotier.device || ip -4 -o link show 2>/dev/null | awk -F': ' '/: zt/{print $2; exit}' || true)"
	if [ -n "$zt_dev" ]; then
		zt_ip="$(ip -4 addr show dev "$zt_dev" 2>/dev/null | awk '/inet / {split($2,a,"/"); print a[1]; exit}')"
		if [ -n "$zt_ip" ] && [ "$zt_access" = "true" ]; then
			zt_web_url="http://${zt_ip}:${web_port}"
		fi
	fi

	cloud_provider="$(uci -q get equipe_perf.settings.adblock_cloud_provider || printf 'adguard_dns')"
	custom_blacklist="$(uci -q get equipe_perf.settings.custom_blacklist || true)"
	custom_whitelist="$(uci -q get equipe_perf.settings.custom_whitelist || true)"
	nextdns_id="$(uci -q get equipe_perf.settings.nextdns_id || true)"

	if [ -f "$agh_yaml" ]; then
		agh_rules="$(_adblock_yaml_read_user_rules "$agh_yaml")"
		agh_bl="${agh_rules%|*}"
		agh_wl="${agh_rules#*|}"
		[ -n "$agh_bl" ] && custom_blacklist="$agh_bl"
		[ -n "$agh_wl" ] && custom_whitelist="$agh_wl"
	fi

	dns_intercept_pref=true
	[ "$(uci -q get equipe_perf.settings.dns_intercept || printf 1)" = "0" ] && dns_intercept_pref=false
	dns_intercept=false
	if [ "$dns_intercept_pref" = "true" ] && [ "$(uci -q get firewall.dns_intercept_udp.enabled || printf 0)" = "1" ]; then
		dns_intercept=true
	fi

	adblock_installable=true
	adblock_reason=""
	if ark_is_satellite_or_ap 2>/dev/null; then
		adblock_installable=false
		adblock_reason="Exclusivo do Roteador Mestre (onde roda o servidor DNS local). No modo Ponto de Acesso, os clientes consultam diretamente o DNS do Mestre."
	elif [ "$mem_total_mb" -lt 64 ] 2>/dev/null; then
		adblock_installable=false
		adblock_reason="Memória RAM insuficiente (< 64 MB). Listas de bloqueio de anúncios podem esgotar a RAM do roteador."
	fi

	doh_installed=false
	doh_active=false
	if command -v ark_has_doh_proxy >/dev/null 2>&1 && ark_has_doh_proxy; then
		doh_installed=true
		if uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5053'; then
			if [ -n "${ARK_ROOT:-}" ] || pgrep -x https-dns-proxy >/dev/null 2>&1 || pgrep -f 'https-dns-proxy' >/dev/null 2>&1; then
				doh_active=true
			fi
		fi
	fi

	user_disabled=false; user_removed=false; feature_hidden=false
	[ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = 1 ] && user_disabled=true
	[ "$(uci -q get equipe_dashboard.adblock.user_removed 2>/dev/null)" = 1 ] && user_removed=true
	[ "$(uci -q get equipe_dashboard.adblock.hidden 2>/dev/null)" = 1 ] && feature_hidden=true
	printf '{"installed":%s,"active":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"reason":"%s","mode":"%s","supported_profile":"%s","local_installed":%s,"adguard_installed":%s,"auth_configured":%s,"local_active":%s,"cloud_active":%s,"cloud_provider":"%s","rules_count":%s,"web_url":"%s","mem_total_mb":%d,"overlay_free_mb":%d,"overlay_free_kb":%d,"cache_size_mb":%d,"recommended_cache_mb":%d,"parental_enabled":%s,"protection_enabled":%s,"safesearch_enabled":%s,"cloud_cache":%s,"web_port":%d,"zerotier_access":%s,"zt_web_url":"%s","custom_blacklist":"%s","custom_whitelist":"%s","nextdns_id":"%s","dns_intercept":%s,"dns_intercept_pref":%s,"doh_installed":%s,"doh_active":%s,"stat_queries":%d,"stat_blocked":%d,"stat_blocked_pct":%d,"stat_avg_ms":"%s","stat_running":%s}\n' \
		"$local_installed" "$active" "$feature_hidden" "$user_disabled" "$user_removed" "$adblock_installable" "$(json_escape "$adblock_reason")" "$mode" "$supported_profile" "$local_installed" "$adguard_installed" "$auth_configured" "$local_active" "$cloud_active" "$cloud_provider" "$rules_count" "$web_url" "$mem_total_mb" "$overlay_free_mb" "$overlay_free_kb" "$cache_size_mb" "$recommended_cache_mb" "$parental_enabled" "$protection_enabled" "$safesearch_enabled" "$cloud_cache" "$web_port" "$zt_access" "$zt_web_url" "$(json_escape "$custom_blacklist")" "$(json_escape "$custom_whitelist")" "$(json_escape "$nextdns_id")" "$dns_intercept" "$dns_intercept_pref" "$doh_installed" "$doh_active" "$stat_queries" "$stat_blocked" "$stat_blocked_pct" "$stat_avg_ms" "$stat_running"
}

_adblock_dnsmasq_supports_null_hash() {
	local ver major minor rel_file="${ARK_ROOT:-}/etc/openwrt_release" owrt_ver=""
	if command -v dnsmasq >/dev/null 2>&1; then
		ver="$(dnsmasq --version 2>/dev/null | awk 'NR==1{for(i=1;i<=NF;i++) if ($i ~ /^[0-9]+\.[0-9]+/) {print $i; exit}}')"
		if [ -n "$ver" ]; then
			major="${ver%%.*}"
			minor="${ver#*.}"; minor="${minor%%[!0-9]*}"
			case "$major:$minor" in
				:|:*|*:|*[!0-9:]*) ;;
				*)
					[ "$major" -gt 2 ] && return 0
					[ "$major" -eq 2 ] && [ "${minor:-0}" -ge 86 ] && return 0
					return 1
					;;
			esac
		fi
	fi
	if [ -r "$rel_file" ]; then
		owrt_ver="$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" "$rel_file" 2>/dev/null | head -n 1)"
		case "$owrt_ver" in
			18.*|19.*|21.*) return 1 ;;
			22.*|23.*|24.*|25.*|[3-9][0-9].*|SNAPSHOT*) return 0 ;;
		esac
	fi
	if command -v is_fw3 >/dev/null 2>&1 && is_fw3; then
		return 1
	fi
	return 0
}

adblock_apply_rules() {
	local raw_blacklist raw_whitelist old_addrs old_servers prev_bl clean_bl item dom clean_wl a d s sinkhole_suffix agh_yaml _is_local_agh=0
	raw_blacklist="$1"
	raw_whitelist="${2-}"
	[ "$raw_blacklist" = "__CLEAR__" ] && raw_blacklist=""
	[ "$raw_whitelist" = "__CLEAR__" ] && raw_whitelist=""
	mkdir -p "${ARK_ROOT:-}/etc/config" 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/equipe_perf" ] || touch "${ARK_ROOT:-}/etc/config/equipe_perf" 2>/dev/null || true
	uci -q set equipe_perf.settings=performance

	old_addrs="$(uci -q get dhcp.@dnsmasq[0].address || true)"
	old_servers="$(uci -q get dhcp.@dnsmasq[0].server || true)"
	prev_bl="$(uci -q get equipe_perf.settings.custom_blacklist || true)"

	# 2. Sanitizar blacklist
	set -f
	if [ "$raw_blacklist" = "__KEEP_EXISTING__" ]; then
		clean_bl="$prev_bl"
	else
		clean_bl=""
		for item in $(printf '%s' "$raw_blacklist" | tr ',;\n\r\t' ' '); do
			dom="$(printf '%s' "$item" | sed -E 's#^@@\|\|##; s#^\|\|##; s#\^.*$##; s#^https?://##; s#/.*$##' | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9.-')"
			if printf '%s' "$dom" | grep -Eq '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$'; then
				case ",$clean_bl," in
					*,"$dom",*) ;;
					*)
						[ -z "$clean_bl" ] && clean_bl="$dom" || clean_bl="$clean_bl,$dom"
						;;
				esac
			fi
		done
	fi

	# 3. Sanitizar whitelist
	if [ "$raw_whitelist" = "__KEEP_EXISTING__" ]; then
		clean_wl="$(uci -q get equipe_perf.settings.custom_whitelist || true)"
	else
		clean_wl=""
		for item in $(printf '%s' "$raw_whitelist" | tr ',;\n\r\t' ' '); do
			dom="$(printf '%s' "$item" | sed -E 's#^@@\|\|##; s#^\|\|##; s#\^.*$##; s#^https?://##; s#/.*$##' | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9.-')"
			if printf '%s' "$dom" | grep -Eq '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$'; then
				case ",$clean_wl," in
					*,"$dom",*) ;;
					*)
						[ -z "$clean_wl" ] && clean_wl="$dom" || clean_wl="$clean_wl,$dom"
						;;
				esac
			fi
		done
	fi

	agh_yaml="$(_adblock_yaml_path)"
	if [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && \
	   [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ] && \
	   [ "$(uci -q get equipe_perf.settings.adblock_cloud || echo 0)" != "1" ]; then
		_is_local_agh=1
	fi

	local _skip_plain_wl=0 _is_cloud_ab=0 _wl_upstream="1.1.1.1"
	[ "$(uci -q get equipe_perf.settings.adblock_cloud || echo 0)" = "1" ] && _is_cloud_ab=1
	if [ "$_is_local_agh" = "1" ]; then
		_skip_plain_wl=1
	elif [ "$_is_cloud_ab" = "1" ] && printf '%s' "$old_servers" | grep -qE '127\.0\.0\.1#(5053|5054)'; then
		if [ -n "$clean_wl" ]; then
			if _adblock_sync_cloud_wl_doh 1; then
				_wl_upstream="127.0.0.1#5055"
			else
				_wl_upstream="1.1.1.1"
			fi
			_skip_plain_wl=0
		else
			_adblock_sync_cloud_wl_doh 0
			_skip_plain_wl=1
		fi
	elif [ "$(uci -q get equipe_perf.settings.dns_doh_enabled || echo 0)" = "1" ] || \
	   printf '%s' "$old_servers" | grep -qE '127\.0\.0\.1#(5335|5053|5054)'; then
		_skip_plain_wl=1
	fi

	sinkhole_suffix=""
	if _adblock_dnsmasq_supports_null_hash; then
		sinkhole_suffix="#"
	fi

	if [ "$raw_blacklist" != "__KEEP_EXISTING__" ]; then
		if [ -n "$clean_bl" ]; then
			uci -q set "equipe_perf.settings.custom_blacklist=$clean_bl"
		else
			uci -q delete equipe_perf.settings.custom_blacklist 2>/dev/null || true
		fi
	fi
	if [ "$raw_whitelist" != "__KEEP_EXISTING__" ]; then
		if [ -n "$clean_wl" ]; then
			uci -q set "equipe_perf.settings.custom_whitelist=$clean_wl"
		else
			uci -q delete equipe_perf.settings.custom_whitelist 2>/dev/null || true
		fi
	fi
	for a in $old_addrs; do
		case "$a" in
			*/0.0.0.0|*/#)
				uci -q del_list "dhcp.@dnsmasq[0].address=$a" 2>/dev/null || true
				[ "$(uci -q get dhcp.@dnsmasq[0].address 2>/dev/null || true)" = "$a" ] && uci -q delete dhcp.@dnsmasq[0].address 2>/dev/null || true
				;;
			/*/)
				dom="${a#/}"; dom="${dom%/}"
				case ",$prev_bl," in
					*,"$dom",*)
						uci -q del_list "dhcp.@dnsmasq[0].address=$a" 2>/dev/null || true
						[ "$(uci -q get dhcp.@dnsmasq[0].address 2>/dev/null || true)" = "$a" ] && uci -q delete dhcp.@dnsmasq[0].address 2>/dev/null || true
						;;
				esac
				;;
		esac
	done
	if [ "$_is_local_agh" = "0" ] || [ ! -f "$agh_yaml" ]; then
		for d in $(printf '%s' "$clean_bl" | tr ',' ' '); do
			# Se o domínio estiver na lista branca, a lista branca tem precedência (não bloqueia)
			case ",$clean_wl," in
				*,"$d",*) ;;
				*) uci -q add_list "dhcp.@dnsmasq[0].address=/$d/$sinkhole_suffix" ;;
			esac
		done
	fi
	for s in $old_servers; do
		case "$s" in
			/*/1.1.1.1|/*/127.0.0.1#5055) uci -q del_list "dhcp.@dnsmasq[0].server=$s" 2>/dev/null || true ;;
		esac
	done
	if [ "$_skip_plain_wl" = "0" ]; then
		for d in $(printf '%s' "$clean_wl" | tr ',' ' '); do
			uci -q add_list "dhcp.@dnsmasq[0].server=/$d/$_wl_upstream"
		done
	fi
	uci commit dhcp >/dev/null 2>&1 || true
	uci commit equipe_perf >/dev/null 2>&1 || true
	set +f

	# 4. Sincronizar user_rules no AdGuard Home em POSIX awk (sem depender de python3; validacao --check-config com rollback)
	local py_bl_arg="$clean_bl" py_wl_arg="$clean_wl"
	[ "$raw_blacklist" = "__KEEP_EXISTING__" ] && py_bl_arg="__KEEP_EXISTING__"
	[ "$raw_whitelist" = "__KEEP_EXISTING__" ] && py_wl_arg="__KEEP_EXISTING__"
	if [ -f "$agh_yaml" ]; then
		cp -f "$agh_yaml" "${agh_yaml}.ark.bak" 2>/dev/null || true
		if ! _adblock_yaml_write_user_rules "$agh_yaml" "$py_bl_arg" "$py_wl_arg"; then
			[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
			logger -t ark-adblock "Falha ao atualizar user_rules no YAML; backup restaurado."
		elif command -v AdGuardHome >/dev/null 2>&1; then
			if ! (AdGuardHome --config "$agh_yaml" --check-config >/dev/null 2>&1 || AdGuardHome --check-config -c "$agh_yaml" >/dev/null 2>&1); then
				[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
				logger -t ark-adblock "AdGuardHome --check-config falhou apos escrita de user_rules; backup restaurado."
			else
				rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
			fi
		else
			rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
		fi
		_adblock_fix_yaml_perms "$agh_yaml"
		if [ -z "${ARK_ROOT:-}" ] && pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			/etc/init.d/adguardhome restart >/dev/null 2>&1 || true
		fi
	fi

	/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
}

adblock_apply_blacklist() {
	adblock_apply_rules "$1" "${2:-__KEEP_EXISTING__}"
}

adblock_sync_blacklist() {
	local agh_yaml agh_rules agh_bl cur_bl all_bl added_count total_count d OFFICIAL_BLACKLIST
	OFFICIAL_BLACKLIST="bet365.com blaze.com blaze-1.com 1xbet.com 1x-bet.com betano.com betano.bet.br sportingbet.com sportingbet.com.br betfair.com pixbet.com pixbet.org.br estrelabet.com kto.com f12.bet novibet.com parimatch.com betsson.com apostaganha.bet superbet.com rivalo.com galera.bet vaidebet.com betnacional.com pagbet.com mrjack.bet esportesdasorte.com casaapostas.com stake.com bc.game betmotion.com playpix.com cassino.com betbry.com tigrinho.vip fortune-tiger.com fortuneox.com kubet.ac fabet.com dafabet.com bet88.com 777pub.com betway.com bodog.com williamhill.com bwin.com melbet.com rastrearpedido.com rastreamentocorreios.info correios-taxa.com consulta-cpf-regularize.com regularizacao-cpf.org resgate-valores.com coinhive.com coin-hive.com cryptoloot.pro crypto-loot.com minr.pw webminepool.com advertipros.com topendpower.top anondns.net"

	agh_yaml="$(_adblock_yaml_path)"
	cur_bl="$(uci -q get equipe_perf.settings.custom_blacklist || true)"
	if [ -f "$agh_yaml" ]; then
		agh_rules="$(_adblock_yaml_read_user_rules "$agh_yaml")"
		agh_bl="${agh_rules%|*}"
		[ -n "$agh_bl" ] && cur_bl="${cur_bl:+$cur_bl,}$agh_bl"
	fi

	all_bl=""
	added_count=0
	total_count=0

	for d in $(printf '%s' "$cur_bl" | tr ',; \n\r\t' ' '); do
		[ -z "$d" ] && continue
		d="$(printf '%s' "$d" | tr 'A-Z' 'a-z')"
		case ",$all_bl," in
			*,"$d",*) ;;
			*)
				[ -z "$all_bl" ] && all_bl="$d" || all_bl="$all_bl,$d"
				total_count=$((total_count + 1))
				;;
		esac
	done

	for d in $OFFICIAL_BLACKLIST; do
		[ -z "$d" ] && continue
		d="$(printf '%s' "$d" | tr 'A-Z' 'a-z')"
		case ",$all_bl," in
			*,"$d",*) ;;
			*)
				[ -z "$all_bl" ] && all_bl="$d" || all_bl="$all_bl,$d"
				added_count=$((added_count + 1))
				total_count=$((total_count + 1))
				;;
		esac
	done

	adblock_apply_rules "$all_bl" "__KEEP_EXISTING__"
	/etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true

	printf '{"status":"ok","added":%d,"total":%d,"source":"ARK Curated Bets, Cassinos & Phishing BR","blacklist":"%s"}\n' \
		"$added_count" "$total_count" "$all_bl"
}

adblock_sync_whitelist() {
	local agh_yaml agh_rules agh_wl cur_wl all_wl added_count total_count d OFFICIAL_WHITELIST
	OFFICIAL_WHITELIST="apple.com itunes.com itunes-apple.com mzstatic.com aaplimg.com icloud.com apple-dns.net cdn-apple.com swcdn.apple.com updates.cdn-apple.com time-ios.apple.com time.apple.com play.google.com android.clients.google.com gvt1.com gstatic.com googleapis.com deviceintegritytokens.googleapis.com fcm.googleapis.com github.com githubassets.com githubusercontent.com github.io githubstatus.com edgekey.net akamaiedge.net fastly.net jsdelivr.net whatsapp.com whatsapp.net cdn.whatsapp.net fbcdn.net gov.br acesso.gov.br serpro.gov.br dataprev.gov.br receita.fazenda.gov.br fazenda.gov.br conectividade.caixa.gov.br caixa.gov.br bb.com.br itau.com.br bradesco.com.br santander.com.br nubank.com.br inter.co bancointer.com.br c6bank.com.br mercadopago.com.br pagseguro.uol.com.br picpay.com globo.com globoplay.com.br mercadolivre.com.br ifood.com.br clarotvmais.com.br claro.com.br clarobrasil.mobi clarosa.us-5.evergage.com cdn.evergage.com vivo.com.br meuvivo.com.br tim.com.br meutim.com.br steamcommunity.com steampowered.com epicgames.com netflix.com nflxvideo.net accounts.nintendo.com plex.tv roborock.com amazon.com amazonalexa.com alexa.amazon.com a2z.com devices.a2z.com amazon.dev aws.dev apl-alexa.com d3p8zr0ffa9t17.cloudfront.net amazonaws.com s3.amazonaws.com media-amazon.com m.media-amazon.com avs-alexa-na.amazon.com avs-alexa-eu.amazon.com avs-alexa-fe.amazon.com ntp-g7g.amazon.com alexa-hybrid-interaction-log-config-prod-na.s3.amazonaws.com device-metrics-us.amazon.com device-metrics-us-2.amazon.com samsungcloudsolution.com samsungcloudsolution.net samsungqbe.com lgtvcommon.com lgtvsdp.com lgappstv.com roku.com"

	agh_yaml="$(_adblock_yaml_path)"
	cur_wl="$(uci -q get equipe_perf.settings.custom_whitelist || true)"
	if [ -f "$agh_yaml" ]; then
		agh_rules="$(_adblock_yaml_read_user_rules "$agh_yaml")"
		agh_wl="${agh_rules#*|}"
		[ -n "$agh_wl" ] && cur_wl="${cur_wl:+$cur_wl,}$agh_wl"
	fi

	all_wl=""
	added_count=0
	total_count=0

	for d in $(printf '%s' "$cur_wl" | tr ',; \n\r\t' ' '); do
		[ -z "$d" ] && continue
		d="$(printf '%s' "$d" | tr 'A-Z' 'a-z')"
		case ",$all_wl," in
			*,"$d",*) ;;
			*)
				[ -z "$all_wl" ] && all_wl="$d" || all_wl="$all_wl,$d"
				total_count=$((total_count + 1))
				;;
		esac
	done

	for d in $OFFICIAL_WHITELIST; do
		[ -z "$d" ] && continue
		d="$(printf '%s' "$d" | tr 'A-Z' 'a-z')"
		case ",$all_wl," in
			*,"$d",*) ;;
			*)
				[ -z "$all_wl" ] && all_wl="$d" || all_wl="$all_wl,$d"
				added_count=$((added_count + 1))
				total_count=$((total_count + 1))
				;;
		esac
	done

	adblock_apply_rules "__KEEP_EXISTING__" "$all_wl"
	/etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true

	printf '{"status":"ok","added":%d,"total":%d,"source":"Anudeep Global + Brasil Oficial","whitelist":"%s"}\n' \
		"$added_count" "$total_count" "$all_wl"
}

_adblock_fw3_clean_bypass_chains() {
	is_fw4 && return 0
	[ -z "${ARK_ROOT:-}" ] || return 0
	# fw3: limpa cadeias iptables/ip6tables de bypass DNS-Intercept/DoT
	if command -v iptables >/dev/null 2>&1; then
		while iptables -t nat -D zone_lan_prerouting -j ARK_DNS_BYPASS 2>/dev/null; do :; done
		iptables -t nat -F ARK_DNS_BYPASS 2>/dev/null || true
		iptables -t nat -X ARK_DNS_BYPASS 2>/dev/null || true
		while iptables -D zone_lan_forward -j ARK_DOT_BYPASS 2>/dev/null; do :; done
		iptables -F ARK_DOT_BYPASS 2>/dev/null || true
		iptables -X ARK_DOT_BYPASS 2>/dev/null || true
	fi
	if command -v ip6tables >/dev/null 2>&1; then
		while ip6tables -D zone_lan_forward -j ARK_DNS_BYPASS6 2>/dev/null; do :; done
		ip6tables -F ARK_DNS_BYPASS6 2>/dev/null || true
		ip6tables -X ARK_DNS_BYPASS6 2>/dev/null || true
	fi
}

# WIF-13: Coordena bypass do DNS-Intercept/DoT global (fw4 drop-in + fw3 include)
# para dispositivos com custom_dns ou parental_mode=bypass (quando sem AdGuard local).
_adblock_sync_dns_bypass() {
	local enabled="${1:-1}"
	local mode_hint="${2:-}"
	local root_p="${ARK_ROOT:-}" dst_dir fwd_dir dst_f fwd_f fw3_dir fw3_sh
	local macs="" mac_list="" seen_macs="" sec dmac cdns pmode agh_local=0 agh_y m

	dst_dir="${root_p}/usr/share/nftables.d/chain-pre/dstnat_lan"
	fwd_dir="${root_p}/usr/share/nftables.d/chain-pre/forward_lan"
	dst_f="${dst_dir}/10-ark-dns-bypass.nft"
	fwd_f="${fwd_dir}/10-ark-dns-bypass.nft"
	fw3_dir="${root_p}/etc/ark"
	fw3_sh="${fw3_dir}/ark_dns_bypass_fw3.sh"

	if [ "$enabled" != "1" ]; then
		rm -f "$dst_f" "$fwd_f" "$fw3_sh" 2>/dev/null || true
		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete firewall.ark_dns_bypass_fw3 2>/dev/null || true
		_adblock_fw3_clean_bypass_chains
		return 0
	fi

	agh_y="$(_adblock_yaml_path 2>/dev/null || true)"
	if [ "$mode_hint" = "cloud" ]; then
		agh_local=0
	elif [ "$mode_hint" = "local" ]; then
		[ -n "$agh_y" ] && [ -f "$agh_y" ] && agh_local=1
	elif [ -n "$agh_y" ] && [ -f "$agh_y" ] && \
	     [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adblock_cloud 2>/dev/null || printf '0')" != "1" ] && \
	     [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_perf.settings.adguard_enabled 2>/dev/null || printf '0')" = "1" ]; then
		agh_local=1
	fi

	for sec in $(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
		dmac="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_devices.$sec.mac" 2>/dev/null | tr 'A-F' 'a-f' | tr -d ' \t\r\n')"
		printf '%s\n' "$dmac" | grep -Eq '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || continue
		cdns="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_devices.$sec.custom_dns" 2>/dev/null | tr -d ' \t\r\n' || true)"
		pmode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_devices.$sec.parental_mode" 2>/dev/null | tr -d ' \t\r\n' || true)"
		if [ -n "$cdns" ] || { [ "$pmode" = "bypass" ] && [ "$agh_local" = "0" ]; }; then
			case " $seen_macs " in
				*" $dmac "*) continue ;;
			esac
			seen_macs="${seen_macs:+${seen_macs} }${dmac}"
			macs="${macs:+${macs}, }${dmac}"
			mac_list="${mac_list:+${mac_list} }${dmac}"
		fi
	done

	if is_fw4; then
		rm -f "$fw3_sh" 2>/dev/null || true
		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete firewall.ark_dns_bypass_fw3 2>/dev/null || true
		if [ -n "$macs" ]; then
			mkdir -p "$dst_dir" "$fwd_dir" 2>/dev/null || true
			printf 'ether saddr { %s } meta l4proto { tcp, udp } th dport 53 return comment "ARK: DNS-Intercept bypass (custom_dns/parental_bypass)"\n' "$macs" > "$dst_f" 2>/dev/null || true
			printf 'ether saddr { %s } meta l4proto { tcp, udp } th dport 853 accept comment "ARK: DoT bypass (custom_dns/parental_bypass)"\n' "$macs" > "$fwd_f" 2>/dev/null || true
		else
			rm -f "$dst_f" "$fwd_f" 2>/dev/null || true
		fi
	else
		rm -f "$dst_f" "$fwd_f" 2>/dev/null || true
		if [ -n "$mac_list" ]; then
			mkdir -p "$fw3_dir" 2>/dev/null || true
			{
				printf '#!/bin/sh\n'
				printf '# ARK Router fw3 DNS-Intercept & DoT bypass (custom_dns / parental_mode=bypass)\n'
				printf 'if command -v iptables >/dev/null 2>&1; then\n'
				printf '\tiptables -t nat -N ARK_DNS_BYPASS 2>/dev/null || true\n'
				printf '\tiptables -t nat -F ARK_DNS_BYPASS 2>/dev/null || true\n'
				printf '\twhile iptables -t nat -D zone_lan_prerouting -j ARK_DNS_BYPASS 2>/dev/null; do :; done\n'
				printf '\tiptables -t nat -n -L zone_lan_prerouting >/dev/null 2>&1 && iptables -t nat -I zone_lan_prerouting 1 -j ARK_DNS_BYPASS 2>/dev/null || true\n'
				printf '\tiptables -N ARK_DOT_BYPASS 2>/dev/null || true\n'
				printf '\tiptables -F ARK_DOT_BYPASS 2>/dev/null || true\n'
				printf '\twhile iptables -D zone_lan_forward -j ARK_DOT_BYPASS 2>/dev/null; do :; done\n'
				printf '\tiptables -n -L zone_lan_forward >/dev/null 2>&1 && iptables -I zone_lan_forward 1 -j ARK_DOT_BYPASS 2>/dev/null || true\n'
				for m in $mac_list; do
					printf '\tiptables -t nat -A ARK_DNS_BYPASS -m mac --mac-source %s -p udp --dport 53 -j ACCEPT\n' "$m"
					printf '\tiptables -t nat -A ARK_DNS_BYPASS -m mac --mac-source %s -p tcp --dport 53 -j ACCEPT\n' "$m"
					printf '\tiptables -A ARK_DOT_BYPASS -m mac --mac-source %s -p tcp --dport 853 -j ACCEPT\n' "$m"
					printf '\tiptables -A ARK_DOT_BYPASS -m mac --mac-source %s -p udp --dport 853 -j ACCEPT\n' "$m"
				done
				printf 'fi\n'
				printf 'if command -v ip6tables >/dev/null 2>&1; then\n'
				printf '\tip6tables -N ARK_DNS_BYPASS6 2>/dev/null || true\n'
				printf '\tip6tables -F ARK_DNS_BYPASS6 2>/dev/null || true\n'
				printf '\twhile ip6tables -D zone_lan_forward -j ARK_DNS_BYPASS6 2>/dev/null; do :; done\n'
				printf '\tip6tables -n -L zone_lan_forward >/dev/null 2>&1 && ip6tables -I zone_lan_forward 1 -j ARK_DNS_BYPASS6 2>/dev/null || true\n'
				for m in $mac_list; do
					printf '\tip6tables -A ARK_DNS_BYPASS6 -m mac --mac-source %s -p udp --dport 53 -j ACCEPT\n' "$m"
					printf '\tip6tables -A ARK_DNS_BYPASS6 -m mac --mac-source %s -p tcp --dport 53 -j ACCEPT\n' "$m"
					printf '\tip6tables -A ARK_DNS_BYPASS6 -m mac --mac-source %s -p tcp --dport 853 -j ACCEPT\n' "$m"
					printf '\tip6tables -A ARK_DNS_BYPASS6 -m mac --mac-source %s -p udp --dport 853 -j ACCEPT\n' "$m"
				done
				printf 'fi\n'
			} > "$fw3_sh" 2>/dev/null || true
			chmod 755 "$fw3_sh" 2>/dev/null || true
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set firewall.ark_dns_bypass_fw3=include
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set firewall.ark_dns_bypass_fw3.type='script'
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set firewall.ark_dns_bypass_fw3.path='/etc/ark/ark_dns_bypass_fw3.sh'
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set firewall.ark_dns_bypass_fw3.reload='1'
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set firewall.ark_dns_bypass_fw3.fw4_compatible='0'
		else
			rm -f "$fw3_sh" 2>/dev/null || true
			uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete firewall.ark_dns_bypass_fw3 2>/dev/null || true
			_adblock_fw3_clean_bypass_chains
		fi
	fi
}

sync_dns_intercept() {
	local enabled="${1:-1}"
	local mode_hint="${2:-}"
	local redir_family="ipv4"
	case "$enabled" in 1|true) enabled=1 ;; *) enabled=0 ;; esac

	if [ "$enabled" = "1" ]; then
		if is_fw4; then
			# L5A-P1-07: Em fw4 (nftables inet), omitir dest_ip + family='any' gera
			# `redirect to :53` dinamico para IPv4 e IPv6 sem depender de IP fixo da LAN.
			redir_family="any"
			uci -q delete firewall.dns_intercept_v6_reject 2>/dev/null || true
		else
			# Em fw3 (iptables), redirect e IPv4 (sem dest_ip -> -j REDIRECT --to-ports 53);
			# bloqueamos lan->wan:53 IPv6 via regra ip6tables para impedir vazamento DNS IPv6 sem kmod-ipt-nat6.
			redir_family="ipv4"
			uci -q set firewall.dns_intercept_v6_reject=rule
			uci -q set firewall.dns_intercept_v6_reject.name='DNS-Intercept-IPv6-Reject'
			uci -q set firewall.dns_intercept_v6_reject.family='ipv6'
			uci -q set firewall.dns_intercept_v6_reject.src='lan'
			uci -q set firewall.dns_intercept_v6_reject.dest='wan'
			uci -q set firewall.dns_intercept_v6_reject.proto='tcp udp'
			uci -q set firewall.dns_intercept_v6_reject.dest_port='53'
			uci -q set firewall.dns_intercept_v6_reject.target='REJECT'
			uci -q set firewall.dns_intercept_v6_reject.enabled='1'
		fi

		uci -q set firewall.dns_intercept_udp=redirect
		uci -q set firewall.dns_intercept_udp.name='DNS-Intercept-UDP'
		uci -q set "firewall.dns_intercept_udp.family=$redir_family"
		uci -q set firewall.dns_intercept_udp.src='lan'
		uci -q set firewall.dns_intercept_udp.proto='udp'
		uci -q set firewall.dns_intercept_udp.src_dport='53'
		uci -q delete firewall.dns_intercept_udp.dest_ip 2>/dev/null || true
		uci -q set firewall.dns_intercept_udp.dest_port='53'
		uci -q set firewall.dns_intercept_udp.target='DNAT'
		uci -q set firewall.dns_intercept_udp.enabled='1'

		uci -q set firewall.dns_intercept_tcp=redirect
		uci -q set firewall.dns_intercept_tcp.name='DNS-Intercept-TCP'
		uci -q set "firewall.dns_intercept_tcp.family=$redir_family"
		uci -q set firewall.dns_intercept_tcp.src='lan'
		uci -q set firewall.dns_intercept_tcp.proto='tcp'
		uci -q set firewall.dns_intercept_tcp.src_dport='53'
		uci -q delete firewall.dns_intercept_tcp.dest_ip 2>/dev/null || true
		uci -q set firewall.dns_intercept_tcp.dest_port='53'
		uci -q set firewall.dns_intercept_tcp.target='DNAT'
		uci -q set firewall.dns_intercept_tcp.enabled='1'

		# Regra companheira oficial do Manual de DNS Hijacking do OpenWrt:
		# Rejeita DNS-over-TLS (DoT porta 853 TCP/UDP) na zona lan->wan com REJECT imediato
		# para que o Private DNS oportunista do Android/Smart TVs faca fallback instantaneo para a porta 53 local.
		uci -q set firewall.ark_dot_reject=rule
		uci -q set firewall.ark_dot_reject.name='ARK-Reject-DoT-853'
		uci -q set firewall.ark_dot_reject.family='any'
		uci -q set firewall.ark_dot_reject.src='lan'
		uci -q set firewall.ark_dot_reject.dest='wan'
		uci -q set firewall.ark_dot_reject.proto='tcp udp'
		uci -q set firewall.ark_dot_reject.dest_port='853'
		uci -q set firewall.ark_dot_reject.target='REJECT'
		uci -q set firewall.ark_dot_reject.enabled='1'
	else
		uci -q delete firewall.dns_intercept_udp 2>/dev/null || true
		uci -q delete firewall.dns_intercept_tcp 2>/dev/null || true
		uci -q delete firewall.dns_intercept_v6_reject 2>/dev/null || true
		uci -q delete firewall.ark_dot_reject 2>/dev/null || true
	fi
	_adblock_sync_dns_bypass "$enabled" "$mode_hint"
	# Canary DoH/iCloud Private Relay (RFC/Apple/Mozilla): garante que Firefox e iOS/Safari respeitem
	# o bloqueio/controle parental local quando a interceptacao DNS estiver ativa (opt-out: dns_canary_block=0).
	local _canary_en=0 _canary_dom _canary_dirty=0 _cur_addrs
	if [ "$enabled" = "1" ] && [ "$(uci -q get equipe_perf.settings.dns_canary_block 2>/dev/null || printf '1')" != "0" ]; then
		_canary_en=1
	fi
	if [ -f "${ARK_ROOT:-}/etc/config/dhcp" ] || [ -n "${UCI_CONFIG_DIR:-}" -a -f "${UCI_CONFIG_DIR}/dhcp" ]; then
		_cur_addrs="$(uci -q get dhcp.@dnsmasq[0].address 2>/dev/null || true)"
		for _canary_dom in '/use-application-dns.net/' '/mask.icloud.com/' '/mask-h2.icloud.com/'; do
			if [ "$_canary_en" = "1" ]; then
				case " $_cur_addrs " in
					*" $_canary_dom "*) ;;
					*)
						uci -q add_list "dhcp.@dnsmasq[0].address=$_canary_dom" 2>/dev/null || true
						_canary_dirty=1
						;;
				esac
			else
				case " $_cur_addrs " in
					*" $_canary_dom "*)
						uci -q del_list "dhcp.@dnsmasq[0].address=$_canary_dom" 2>/dev/null || true
						_canary_dirty=1
						;;
				esac
			fi
		done
		if [ "$_canary_dirty" = "1" ]; then
			uci commit dhcp 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
		fi
	fi
	uci commit firewall
	[ -x "${ARK_ROOT:-}/etc/init.d/firewall" ] && "${ARK_ROOT:-}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
}

_adblock_http_bind_ip() {
	local lan_ip
	lan_ip="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
	lan_ip="${lan_ip%%/*}"
	if valid_ipv4 "$lan_ip"; then
		printf '%s' "$lan_ip"
	else
		printf '127.0.0.1'
	fi
}

_adblock_yaml_path() {
	local p=""
	if command -v ark_adguard_config_path >/dev/null 2>&1; then
		p="$(ark_adguard_config_path 2>/dev/null || true)"
	fi
	if [ -z "$p" ]; then
		p="$(uci -q get adguardhome.config.config 2>/dev/null || true)"
	fi
	[ -n "$p" ] || p="/etc/adguardhome/adguardhome.yaml"
	if [ -n "${ARK_ROOT:-}" ]; then
		case "$p" in
			"${ARK_ROOT}"*) ;;
			/*) p="${ARK_ROOT}${p}" ;;
		esac
	fi
	printf '%s' "$p"
}

adblock_configure() {
	local mode cache_mb protection parental safesearch provider cloud_cache web_port zt_access custom_blacklist nextdns_id custom_whitelist
	local dns_intercept cache_bytes sub_cache_bytes yaml cur_zt_http new_zt_http cfg_dir http_bind_ip root_pfx
	local protection_bool parental_bool safesearch_bool zt_access_val dns_intercept_val agh_init prev_web_port _zp parental_num
	root_pfx="${ARK_ROOT:-}"
	cfg_dir="${UCI_CONFIG_DIR:-${root_pfx}/etc/config}"
	mode="${1:-local}"
	cache_mb="${2:-64}"
	protection="${3:-1}"
	parental="${4:-0}"
	safesearch="${5:-0}"
	provider="${6:-adguard_dns}"
	cloud_cache="${7:-25000}"
	web_port="${8:-3000}"
	zt_access="${9:-0}"
	custom_blacklist="${10-__KEEP_EXISTING__}"
	nextdns_id="$(printf '%s' "${11:-}" | tr -cd 'a-zA-Z0-9_-')"
	custom_whitelist="${12-__KEEP_EXISTING__}"
	dns_intercept="${13:-1}"
	[ "$custom_blacklist" = "__CLEAR__" ] && custom_blacklist=""
	[ "$custom_whitelist" = "__CLEAR__" ] && custom_whitelist=""

	case "$provider" in
		adguard_dns|cloudflare_family|cloudflare_security|quad9|opendns_family|cleanbrowsing_adult|cleanbrowsing_family|controld_full|nextdns) ;;
		*) provider="adguard_dns" ;;
	esac

	case "$cache_mb" in ''|*[!0-9]*) cache_mb=64 ;; esac
	[ "$cache_mb" -lt 4 ] && cache_mb=4
	[ "$cache_mb" -gt 256 ] && cache_mb=256

	case "$web_port" in ''|*[!0-9]*) web_port=3000 ;; esac
	case "$web_port" in 22|53|80|443|5335|5353) web_port=3000 ;; esac
	[ "$web_port" -lt 80 ] && web_port=3000
	[ "$web_port" -gt 65535 ] && web_port=3000

	case "$protection" in 1|true) protection_bool="true" ;; *) protection_bool="false" ;; esac
	case "$parental" in 1|true) parental_bool="true"; parental_num="1" ;; *) parental_bool="false"; parental_num="0" ;; esac
	case "$safesearch" in 1|true) safesearch_bool="true" ;; *) safesearch_bool="false" ;; esac
	case "$zt_access" in 0|false) zt_access_val="0" ;; *) zt_access_val="1" ;; esac
	case "$dns_intercept" in 0|false) dns_intercept_val="0" ;; *) dns_intercept_val="1" ;; esac

	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.dns_intercept=$dns_intercept_val"
	uci -q set "equipe_perf.settings.adblock_parental=$parental_num"
	uci commit equipe_perf
	_adblock_scrub_legacy_pass
	sync_dns_intercept "$dns_intercept_val" "$mode"

	if [ "$mode" = "local" ]; then
		yaml="$(_adblock_yaml_path)"
		# Troca de modo Cloud -> Local (ou daemon local parado/nao provisionado): delega para transicao completa
		if [ "${_ADBLOCK_FROM_ENABLE:-0}" != "1" ]; then
			if [ "$(uci -q get equipe_perf.settings.adblock_cloud || echo 0)" = "1" ] || \
			   [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" != "1" ] || \
			   [ ! -f "$yaml" ] || \
			   { ! pgrep -f 'AdGuardHome' >/dev/null 2>&1 && ! pgrep -f 'adguardhome' >/dev/null 2>&1 && ! grep -qi ':14D7 ' "${root_pfx}/proc/net/tcp" "${root_pfx}/proc/net/udp" 2>/dev/null; }; then
				adblock_enable local "$cache_mb" "$protection" "$parental" "$safesearch" "$provider" "$cloud_cache" "$web_port" "$zt_access" "$custom_blacklist" "$nextdns_id" "$custom_whitelist" "$dns_intercept"
				return $?
			fi
		fi
		prev_web_port="$(uci -q get firewall.zt_adguard.dest_port 2>/dev/null || true)"
		if [ -z "$prev_web_port" ] && [ -f "$yaml" ]; then
			prev_web_port="$(awk '/^[[:space:]]*address:[[:space:]]*[0-9.]+:[0-9]+/ {split($2,a,":"); print a[2]; exit}' "$yaml" 2>/dev/null | tr -d ' ')"
		fi
		case "$prev_web_port" in ''|*[!0-9]*) prev_web_port="3000" ;; esac

		cache_bytes=$((cache_mb * 1048576))
		sub_cache_bytes="$cache_bytes"
		[ "$sub_cache_bytes" -gt 16777216 ] && sub_cache_bytes=16777216
		http_bind_ip="$(_adblock_http_bind_ip)"
		if [ -f "$yaml" ]; then
			(
				umask 077
				cp -f "$yaml" "${yaml}.bak" 2>/dev/null || true
				awk \
					-v cbytes="$cache_bytes" \
					-v sub_cbytes="$sub_cache_bytes" \
					-v prot="$protection_bool" \
					-v par="$parental_bool" \
					-v ss="$safesearch_bool" \
					-v bind_addr="${http_bind_ip}:${web_port}" '
				/^[^[:space:]#][^:]*:/ {
					sec = $1
					sub(/:.*/, "", sec)
					in_ss = 0
					in_bh = 0
					if (sec == "dns") dns_line = nr + 1
					if (sec == "filtering") flt_line = nr + 1
					if (sec == "querylog") {
						qlog_line = nr + 1
						if (/^querylog:[[:space:]]*\{\}[[:space:]]*$/) {
							lines[++nr] = "querylog:"
							next
						}
					}
					if (sec == "user_rules") has_ur = 1
				}
				in_bh {
					if (/^    -[[:space:]]*/ || /^[[:space:]]*$/) next
					in_bh = 0
				}
				sec == "http" && /^  address:[[:space:]]*/ {
					lines[++nr] = "  address: " bind_addr
					next
				}
				sec == "dns" && /^  port:[[:space:]]*/ {
					has_dns_port = 1
					lines[++nr] = "  port: 5335"
					next
				}
				sec == "dns" && /^  bind_hosts:/ {
					has_bh = 1
					in_bh = 1
					lines[++nr] = "  bind_hosts:"
					lines[++nr] = "    - 127.0.0.1"
					next
				}
				sec == "dns" && /^  aaaa_disabled:[[:space:]]*/ {
					has_aaaa = 1
					lines[++nr] = $0
					next
				}
				sec == "dns" && /^  filtering_enabled:[[:space:]]*/ {
					saw_dns_fe = 1
					next
				}
				sec == "filtering" && /^  filtering_enabled:[[:space:]]*/ {
					has_flt_fe = 1
					lines[++nr] = $0
					next
				}
				sec == "querylog" && /^  file_enabled:[[:space:]]*/ {
					has_ql_fe = 1
					lines[++nr] = "  file_enabled: false"
					next
				}
				/^  cache_size:[[:space:]]*/ { lines[++nr] = "  cache_size: " cbytes; next }
				/^  safebrowsing_cache_size:[[:space:]]*/ { has_sb_c = 1; lines[++nr] = "  safebrowsing_cache_size: " sub_cbytes; next }
				/^  safesearch_cache_size:[[:space:]]*/ { has_ss_c = 1; lines[++nr] = "  safesearch_cache_size: " sub_cbytes; next }
				/^  parental_cache_size:[[:space:]]*/ { has_par_c = 1; lines[++nr] = "  parental_cache_size: " sub_cbytes; next }
				/^  safebrowsing_enabled:[[:space:]]*/ { has_sb = 1; lines[++nr] = "  safebrowsing_enabled: " prot; next }
				/^  parental_enabled:[[:space:]]*/ { has_par = 1; lines[++nr] = "  parental_enabled: " par; next }
				/^[[:space:]]*(upstream_dns_file|ipset_file|dnscrypt_config_file):/ {
					lines[++nr] = "  " $1 " \"\""
					next
				}
				/^[[:space:]]*file: ""/ {
					sub(/file: ""/, "file: \"/var/lib/adguardhome/adguardhome.log\"")
					lines[++nr] = $0
					next
				}
				/^[[:space:]]*max_size: 100$/ { lines[++nr] = "  max_size: 1"; next }
				/^[[:space:]]*max_backups: 0$/ { lines[++nr] = "  max_backups: 1"; next }
				/^  safe_search:/ { has_ss = 1; in_ss = 1; lines[++nr] = $0; next }
				in_ss && /^    enabled:/ { lines[++nr] = "    enabled: " ss; in_ss = 0; next }
				{ lines[++nr] = $0 }
				END {
					for (i = 1; i <= nr; i++) {
						print lines[i]
						if (dns_line > 0 && i == dns_line) {
							if (!has_dns_port) print "  port: 5335"
							if (!has_bh) { print "  bind_hosts:"; print "    - 127.0.0.1" }
							if (!has_aaaa) print "  aaaa_disabled: false"
						}
						if (flt_line > 0 && i == flt_line) {
							if (saw_dns_fe && !has_flt_fe) print "  filtering_enabled: true"
							if (!has_sb) print "  safebrowsing_enabled: " prot
							if (!has_sb_c) print "  safebrowsing_cache_size: " sub_cbytes
							if (!has_par) print "  parental_enabled: " par
							if (!has_par_c) print "  parental_cache_size: " sub_cbytes
							if (!has_ss) { print "  safe_search:"; print "    enabled: " ss }
							if (!has_ss_c) print "  safesearch_cache_size: " sub_cbytes
						}
						if (qlog_line > 0 && i == qlog_line && !has_ql_fe) {
							print "  file_enabled: false"
						}
					}
					if (flt_line == 0 && (saw_dns_fe || !has_sb || !has_par || !has_ss)) {
						print "filtering:"
						print "  filtering_enabled: true"
						print "  protection_enabled: true"
						print "  safebrowsing_enabled: " prot
						print "  safebrowsing_cache_size: " sub_cbytes
						print "  parental_enabled: " par
						print "  parental_cache_size: " sub_cbytes
						print "  safe_search:"
						print "    enabled: " ss
						print "  safesearch_cache_size: " sub_cbytes
					}
					if (qlog_line == 0) {
						print "querylog:"
						print "  enabled: true"
						print "  file_enabled: false"
					}
					if (!has_ur) print "user_rules: []"
				}
				' "$yaml" > "${yaml}.tmp" && mv -f "${yaml}.tmp" "$yaml"
			)
			_adblock_fix_yaml_perms "$yaml"

			if [ -z "$root_pfx" ] && [ -x /usr/bin/AdGuardHome ]; then
				if ! (/usr/bin/AdGuardHome --config "$yaml" --check-config >/dev/null 2>&1 || /usr/bin/AdGuardHome --check-config -c "$yaml" >/dev/null 2>&1); then
					logger -t ark-adguard "Configuracao YAML do AdGuard Home corrompida. Revertendo backup de seguranca."
					cp -f "${yaml}.bak" "$yaml" 2>/dev/null || true
				fi
			fi
			[ -z "$root_pfx" ] && chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
			_adblock_fix_yaml_perms "$yaml"
			rm -f "${yaml}.bak" 2>/dev/null || true
			sync_adguard_ipv6
			_adblock_fix_yaml_perms "$yaml"

			# Gerenciamento de Firewall ZeroTier para porta do AdGuard (POSIX puro, preserva portas customizadas)
			cur_zt_http="$(uci -q get firewall.zt_http.dest_port || echo '80 443')"
			new_zt_http=""
			for _zp in $cur_zt_http; do
				case "$_zp" in
					3000|"$web_port"|"$prev_web_port") continue ;;
				esac
				new_zt_http="${new_zt_http:+$new_zt_http }$_zp"
			done
			[ -n "$new_zt_http" ] || new_zt_http="80 443"
			uci -q set "firewall.zt_http.dest_port=$new_zt_http"

			mkdir -p "$cfg_dir"
			[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
			uci -q set equipe_perf.settings=performance
			uci -q set "equipe_perf.settings.adblock_zerotier_access=$zt_access_val"
			uci -q set equipe_perf.settings.adblock_enabled='1'
			uci -q set equipe_perf.settings.adguard_enabled='1'
			uci -q set equipe_perf.settings.adblock_cloud='0'
			uci commit equipe_perf
			adblock_mark_enabled || true
			ark_clear_feature_user_disabled adblock || true
			[ -x "${root_pfx}/etc/init.d/adguardhome" ] && "${root_pfx}/etc/init.d/adguardhome" enable >/dev/null 2>&1 || true

			if [ "$zt_access_val" = "1" ]; then
				uci -q set firewall.zt_adguard=rule
				uci -q set firewall.zt_adguard.name='Allow-ZeroTier-AdGuard'
				uci -q set firewall.zt_adguard.src='zerotier'
				uci -q set firewall.zt_adguard.proto='tcp'
				uci -q set "firewall.zt_adguard.dest_port=$web_port"
				uci -q set firewall.zt_adguard.target='ACCEPT'
				uci -q set firewall.zt_adguard.enabled='1'
				case "$http_bind_ip" in
					''|127.*)
						uci -q delete firewall.zt_adguard_dnat 2>/dev/null || true
						;;
					*)
						if valid_ipv4 "$http_bind_ip"; then
							uci -q set firewall.zt_adguard_dnat=redirect
							uci -q set firewall.zt_adguard_dnat.name='DNAT-ZeroTier-AdGuard'
							uci -q set firewall.zt_adguard_dnat.family='ipv4'
							uci -q set firewall.zt_adguard_dnat.src='zerotier'
							uci -q set firewall.zt_adguard_dnat.dest='lan'
							uci -q set firewall.zt_adguard_dnat.proto='tcp'
							uci -q set "firewall.zt_adguard_dnat.src_dport=$web_port"
							uci -q set "firewall.zt_adguard_dnat.dest_ip=$http_bind_ip"
							uci -q set "firewall.zt_adguard_dnat.dest_port=$web_port"
							uci -q set firewall.zt_adguard_dnat.target='DNAT'
							uci -q set firewall.zt_adguard_dnat.reflection='0'
							uci -q set firewall.zt_adguard_dnat.enabled='1'
						fi
						;;
				esac
			else
				uci -q set firewall.zt_adguard=rule
				uci -q set firewall.zt_adguard.name='Allow-ZeroTier-AdGuard'
				uci -q set firewall.zt_adguard.enabled='0'
				uci -q delete firewall.zt_adguard_dnat 2>/dev/null || true
			fi
			uci commit firewall
			[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true

			if pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -f 'adguardhome' >/dev/null 2>&1 || grep -qi ':14D7 ' "${root_pfx}/proc/net/tcp" "${root_pfx}/proc/net/udp" 2>/dev/null; then
				command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" || true
				_adblock_sync_cloud_wl_doh 0
				uci -q delete dhcp.@dnsmasq[0].server
				uci -q add_list dhcp.@dnsmasq[0].server='127.0.0.1#5335'
				uci -q set dhcp.@dnsmasq[0].noresolv='1'
				uci commit dhcp
				[ -x "${root_pfx}/etc/init.d/adguardhome" ] && "${root_pfx}/etc/init.d/adguardhome" restart >/dev/null 2>&1 || true
				[ -x "${root_pfx}/etc/init.d/dnsmasq" ] && "${root_pfx}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
			fi
		fi
		adblock_apply_rules "$custom_blacklist" "$custom_whitelist"
		echo ok
		return 0
	elif [ "$mode" = "cloud" ]; then
		case "$cloud_cache" in ''|*[!0-9]*) cloud_cache=25000 ;; esac
		[ "$cloud_cache" -lt 1000 ] && cloud_cache=1000
		[ "$cloud_cache" -gt 100000 ] && cloud_cache=100000

		# Troca Local -> Cloud: para/desabilita AdGuard Home, adblock OpenWrt e regras ZeroTier AdGuard
		agh_init="${root_pfx}/etc/init.d/adguardhome"
		if [ -x "$agh_init" ]; then
			"$agh_init" stop >/dev/null 2>&1 || true
			"$agh_init" disable >/dev/null 2>&1 || true
		fi
		if [ -x "${root_pfx}/etc/init.d/adblock" ]; then
			"${root_pfx}/etc/init.d/adblock" stop >/dev/null 2>&1 || true
			"${root_pfx}/etc/init.d/adblock" disable >/dev/null 2>&1 || true
		fi
		if uci -q get adblock.global >/dev/null 2>&1; then
			uci -q set adblock.global.adb_enabled='0'
			uci commit adblock 2>/dev/null || true
		fi
		if [ -z "$root_pfx" ]; then
			ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
		fi
		if uci -q get firewall.zt_adguard >/dev/null 2>&1 || uci -q get firewall.zt_adguard_dnat >/dev/null 2>&1; then
			uci -q set firewall.zt_adguard.enabled='0' 2>/dev/null || true
			uci -q delete firewall.zt_adguard_dnat 2>/dev/null || true
			uci commit firewall 2>/dev/null || true
			[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
		fi

		uci -q set equipe_perf.settings=performance
		uci -q set equipe_perf.settings.adblock_cloud='1'
		uci -q set equipe_perf.settings.adblock_enabled='1'
		uci -q set equipe_perf.settings.adguard_enabled='0'
		uci -q delete equipe_perf.settings.adguard_pass 2>/dev/null || true
		uci -q set "equipe_perf.settings.adblock_cloud_provider=$provider"
		if [ "$provider" = "nextdns" ] && [ -n "$nextdns_id" ]; then
			uci -q set "equipe_perf.settings.nextdns_id=$nextdns_id"
		fi
		uci commit equipe_perf
		adblock_mark_enabled || true
		ark_clear_feature_user_disabled adblock || true

		uci -q delete dhcp.@dnsmasq[0].server
		uci -q set dhcp.@dnsmasq[0].noresolv='1'
		uci -q set dhcp.@dnsmasq[0].allservers='0'
		if command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "cloud" "$provider" "$parental_bool" "$nextdns_id"; then
			uci -q set dhcp.@dnsmasq[0].allservers='1'
		else
			case "$provider" in
				cloudflare_family)
					uci -q add_list dhcp.@dnsmasq[0].server='1.1.1.3'
					uci -q add_list dhcp.@dnsmasq[0].server='1.0.0.3'
					;;
				cloudflare_security)
					uci -q add_list dhcp.@dnsmasq[0].server='1.1.1.2'
					uci -q add_list dhcp.@dnsmasq[0].server='1.0.0.2'
					;;
				quad9)
					uci -q add_list dhcp.@dnsmasq[0].server='9.9.9.9'
					uci -q add_list dhcp.@dnsmasq[0].server='149.112.112.112'
					;;
				opendns_family)
					uci -q add_list dhcp.@dnsmasq[0].server='208.67.222.123'
					uci -q add_list dhcp.@dnsmasq[0].server='208.67.220.123'
					;;
				cleanbrowsing_adult)
					uci -q add_list dhcp.@dnsmasq[0].server='185.228.168.10'
					uci -q add_list dhcp.@dnsmasq[0].server='185.228.169.11'
					;;
				cleanbrowsing_family)
					uci -q add_list dhcp.@dnsmasq[0].server='185.228.168.168'
					uci -q add_list dhcp.@dnsmasq[0].server='185.228.169.168'
					;;
				controld_full)
					uci -q add_list dhcp.@dnsmasq[0].server='76.76.2.2'
					uci -q add_list dhcp.@dnsmasq[0].server='76.76.10.2'
					;;
				nextdns)
					uci -q add_list dhcp.@dnsmasq[0].server='45.90.28.0'
					uci -q add_list dhcp.@dnsmasq[0].server='45.90.30.0'
					;;
				adguard_dns|*)
					if [ "$parental_bool" = "true" ]; then
						uci -q add_list dhcp.@dnsmasq[0].server='94.140.14.15'
						uci -q add_list dhcp.@dnsmasq[0].server='94.140.15.16'
					else
						uci -q add_list dhcp.@dnsmasq[0].server='94.140.14.14'
						uci -q add_list dhcp.@dnsmasq[0].server='94.140.15.15'
					fi
					;;
			esac
		fi

		uci -q set "dhcp.@dnsmasq[0].cachesize=$cloud_cache"
		uci commit dhcp
		[ -x "${root_pfx}/etc/init.d/dnsmasq" ] && "${root_pfx}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
		adblock_apply_rules "$custom_blacklist" "$custom_whitelist"
		echo ok
		return 0
	fi

	echo "Modo invalido" >&2
	return 2
}

adblock_mark_enabled() {
	uci -q set equipe_dashboard.adblock=feature || return 1
	uci -q set equipe_dashboard.adblock.enabled=1 || return 1
	uci -q set equipe_dashboard.adblock.user_disabled=0 || return 1
	uci -q set equipe_dashboard.adblock.user_removed=0 || return 1
	uci commit equipe_dashboard || return 1
}

adblock_enable() {
	local chosen_mode provider cache_mb protection parental safesearch cloud_cache web_port zt_access custom_blacklist nextdns_id custom_whitelist
	local dns_intercept mem_total_kb overlay_free_kb cur_servers clean_cur s clean_s cur_allservers cur_noresolv cur_cachesize cur_dhcp_fallback agh_ready _i
	local cur_ipv6 root_pfx cfg_dir agh_dir agh_var_dir agh_yaml agh_init http_bind_ip
	local was_adblock_enabled was_adblock_cloud was_adguard_enabled prev_cloud_provider init_pw init_hash users_yaml_block
	local _agh_mem_kb _agh_mem_mb _agh_c_mb _agh_sub_mb _agh_c_bytes _agh_sub_bytes _agh_qlog_mem _explicit_cache_mb=0
	root_pfx="${ARK_ROOT:-}"
	cfg_dir="${UCI_CONFIG_DIR:-${root_pfx}/etc/config}"
	chosen_mode="${1:-auto}"
	provider="${2:-adguard_dns}"
	cache_mb="${3:-64}"
	protection="${4:-1}"
	parental="${5:-0}"
	safesearch="${6:-0}"
	cloud_cache="${7:-25000}"
	web_port="${8:-3000}"
	zt_access="${9:-0}"
	custom_blacklist="${10-__KEEP_EXISTING__}"
	nextdns_id="${11:-}"
	custom_whitelist="${12-__KEEP_EXISTING__}"
	dns_intercept="${13:-1}"

	# Suporta chamada unificada do frontend com cache_mb numerico na segunda posicao (modos local e cloud)
	if [ -n "$2" ] && printf '%s' "$2" | grep -Eq '^[0-9]+$'; then
		cache_mb="$2"
		_explicit_cache_mb=1
		protection="${3:-1}"
		parental="${4:-0}"
		safesearch="${5:-0}"
		provider="${6:-adguard_dns}"
		cloud_cache="${7:-25000}"
		web_port="${8:-3000}"
		zt_access="${9:-0}"
		custom_blacklist="${10-__KEEP_EXISTING__}"
		nextdns_id="${11:-}"
		custom_whitelist="${12-__KEEP_EXISTING__}"
		dns_intercept="${13:-1}"
	elif [ "$#" -ge 4 ]; then
		case "$3" in
			0|1|true|false)
				# Compatibilidade com chamada legada Cloud: [cloud, prov, prot, par, ss, prov, cCache, webPort, ztAcc, ...]
				cache_mb="64"
				protection="${3:-1}"
				parental="${4:-0}"
				safesearch="${5:-0}"
				provider="${6:-$2}"
				;;
			*)
				printf '%s' "$3" | grep -Eq '^[0-9]+$' && _explicit_cache_mb=1
				;;
		esac
	elif [ -n "${3:-}" ] && printf '%s' "$3" | grep -Eq '^[0-9]+$'; then
		_explicit_cache_mb=1
	fi
	[ "$custom_blacklist" = "__CLEAR__" ] && custom_blacklist=""
	[ "$custom_whitelist" = "__CLEAR__" ] && custom_whitelist=""

	case "$web_port" in ''|*[!0-9]*) web_port=3000 ;; esac
	case "$web_port" in 22|53|80|443|5335|5353) web_port=3000 ;; esac
	[ "$web_port" -lt 80 ] && web_port=3000
	[ "$web_port" -gt 65535 ] && web_port=3000

	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' "${root_pfx}/proc/meminfo" 2>/dev/null || awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	overlay_free_kb="$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb="$(df -Pk / 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb=0

	if [ "$chosen_mode" = "auto" ]; then
		if [ "$mem_total_kb" -ge 300000 ] && [ "$overlay_free_kb" -ge 15000 ]; then
			chosen_mode="local"
		else
			chosen_mode="cloud"
		fi
	fi

	# Snapshot do estado anterior ANTES de qualquer alteracao (nunca sobrescreve backup se AdBlock ja estava ativo!)
	was_adblock_enabled="$(uci -q get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)"
	was_adblock_cloud="$(uci -q get equipe_perf.settings.adblock_cloud 2>/dev/null || echo 0)"
	was_adguard_enabled="$(uci -q get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)"
	prev_cloud_provider="$(uci -q get equipe_perf.settings.adblock_cloud_provider 2>/dev/null || printf 'adguard_dns')"

	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance

	if [ "$was_adblock_enabled" != "1" ] && [ "$was_adblock_cloud" != "1" ] && [ "$was_adguard_enabled" != "1" ]; then
		cur_servers="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/ $//' || true)"
		clean_cur=""
		for s in $cur_servers; do
			case "$s" in
				/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
			esac
			clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
			valid_ip "$clean_s" || continue
			clean_cur="${clean_cur:+$clean_cur }$s"
		done
		if [ -n "$clean_cur" ]; then
			if [ -z "$(uci -q get equipe_perf.settings.dns_servers)" ]; then
				uci -q set "equipe_perf.settings.dns_servers=$clean_cur"
			fi
			uci -q set "equipe_perf.settings.saved_dns_servers=$clean_cur"
		fi
		cur_allservers="$(uci -q get dhcp.@dnsmasq[0].allservers || echo 1)"
		if [ -z "$(uci -q get equipe_perf.settings.dns_allservers)" ]; then
			uci -q set "equipe_perf.settings.dns_allservers=$cur_allservers"
		fi
		uci -q set "equipe_perf.settings.saved_dns_allservers=$cur_allservers"
		cur_noresolv="$(uci -q get dhcp.@dnsmasq[0].noresolv || echo 0)"
		uci -q set "equipe_perf.settings.saved_noresolv=$cur_noresolv"
		cur_cachesize="$(uci -q get dhcp.@dnsmasq[0].cachesize || true)"
		case "$cur_cachesize" in
			''|0|*[!0-9]*) ;;
			*)
				if [ -z "$(uci -q get equipe_perf.settings.saved_dns_cachesize || true)" ]; then
					uci -q set "equipe_perf.settings.saved_dns_cachesize=$cur_cachesize"
				fi
				;;
		esac
		cur_dhcp_fallback=0
		case "$(uci -q get dhcp.lan.dhcp_option || true)" in
			*1.1.1.1*) cur_dhcp_fallback=1 ;;
		esac
		if [ -z "$(uci -q get equipe_perf.settings.dns_dhcp_fallback)" ]; then
			uci -q set "equipe_perf.settings.dns_dhcp_fallback=$cur_dhcp_fallback"
		fi
		uci -q set "equipe_perf.settings.saved_dhcp_fallback=$cur_dhcp_fallback"
		uci commit equipe_perf
	fi

	if [ "$chosen_mode" = "local" ]; then
		if [ ! -x "${root_pfx}/usr/bin/AdGuardHome" ] && [ ! -x "${root_pfx}/usr/bin/adguardhome" ]; then
			if [ -z "$root_pfx" ]; then
				if command -v apk >/dev/null 2>&1; then
					apk update >/dev/null 2>&1 || true
					apk add adguardhome >/dev/null 2>&1 || true
				elif command -v opkg >/dev/null 2>&1; then
					opkg update >/dev/null 2>&1 || true
					opkg install adguardhome >/dev/null 2>&1 || true
				fi
			fi
		fi

		# Circuito de proteção: se o binário não existe, aborta sem quebrar DNS (e preserva Cloud se já estava ativo)
		if [ ! -x "${root_pfx}/usr/bin/AdGuardHome" ] && [ ! -x "${root_pfx}/usr/bin/adguardhome" ]; then
			logger -t ark-adguard "Circuit Breaker: Binario do AdGuard Home nao encontrado. Abortando ativacao para evitar queda de DNS."
			if [ "$was_adblock_cloud" = "1" ]; then
				_ADBLOCK_FROM_ENABLE=1 adblock_configure cloud "$cache_mb" "$protection" "$parental" "$safesearch" "$prev_cloud_provider" "$cloud_cache" "$web_port" "$zt_access" "__KEEP_EXISTING__" "$nextdns_id" "__KEEP_EXISTING__" "$dns_intercept" >/dev/null 2>&1 || true
				echo 'Erro: AdGuard Home nao pode ser instalado nos repositorios. O modo Nuvem anterior foi preservado.' >&2
			else
				adblock_disable >/dev/null 2>&1 || true
				echo 'Erro: AdGuard Home nao pode ser instalado. O pacote nao esta disponivel nos repositorios. O DNS padrao foi mantido.' >&2
			fi
			return 1
		fi

		# Sincroniza UCI adguardhome.config.config (OpenWrt 24.10 usa /etc/adguardhome.yaml por padrao; 25.12 usa /etc/adguardhome/adguardhome.yaml)
		mkdir -p "$cfg_dir"
		[ -f "$cfg_dir/adguardhome" ] || touch "$cfg_dir/adguardhome"
		uci -q get adguardhome.config >/dev/null 2>&1 || uci -q set adguardhome.config=adguardhome
		uci -q set adguardhome.config.config='/etc/adguardhome/adguardhome.yaml'
		uci commit adguardhome 2>/dev/null || true

		# Garante arquivo de configuracao inicial completo com porta 5335, listas, user_rules, protecoes e auth admin
		agh_dir="${root_pfx}/etc/adguardhome"
		agh_var_dir="${root_pfx}/var/lib/adguardhome"
		agh_yaml="${agh_dir}/adguardhome.yaml"
		agh_init="${root_pfx}/etc/init.d/adguardhome"
		http_bind_ip="$(_adblock_http_bind_ip)"

		mkdir -p "$agh_dir" "$agh_var_dir"
		_adblock_scrub_legacy_pass
		_agh_mem_kb="$(awk '/MemTotal:/ {print $2; exit}' "${root_pfx}/proc/meminfo" 2>/dev/null || echo 524288)"
		case "$_agh_mem_kb" in ''|*[!0-9]*) _agh_mem_kb=524288 ;; esac
		_agh_mem_mb=$((_agh_mem_kb / 1024))
		_agh_c_mb=16; _agh_qlog_mem=1000
		if [ "$_agh_mem_mb" -ge 700 ]; then
			_agh_c_mb=64; _agh_qlog_mem=5000
		elif [ "$_agh_mem_mb" -ge 380 ]; then
			_agh_c_mb=32; _agh_qlog_mem=2000
		fi
		if [ "$_explicit_cache_mb" = "1" ]; then
			case "$cache_mb" in ''|*[!0-9]*) ;; *)
				if [ "$cache_mb" -ge 4 ] && [ "$cache_mb" -lt "$_agh_c_mb" ]; then
					_agh_c_mb="$cache_mb"
				fi
				;;
			esac
		fi
		_agh_sub_mb="$_agh_c_mb"
		[ "$_agh_sub_mb" -gt 16 ] && _agh_sub_mb=16
		_agh_c_bytes=$((_agh_c_mb * 1048576))
		_agh_sub_bytes=$((_agh_sub_mb * 1048576))
		if [ ! -f "$agh_yaml" ]; then
			init_pw="$(_adblock_read_pass)"
			[ -n "$init_pw" ] || init_pw="$(_adblock_gen_random_pass)"
			init_hash=""
			if [ -n "$init_pw" ]; then
				init_hash="$(printf '%s\n' "$init_pw" | _adblock_gen_bcrypt_hash 2>/dev/null || true)"
			fi
			if [ -n "$init_hash" ]; then
				_adblock_write_pass "$init_pw"
				users_yaml_block="$(printf 'users:\n  - name: admin\n    password: "%s"' "$init_hash")"
			else
				users_yaml_block="users: []"
			fi
			(
				umask 077
				cat <<EOF > "$agh_yaml"
schema_version: 29
http:
  address: ${http_bind_ip}:${web_port}
${users_yaml_block}
dns:
  bind_hosts:
    - 127.0.0.1
  port: 5335
  aaaa_disabled: false
  upstream_dns:
    - h3://dns.cloudflare.com/dns-query
    - h3://dns.google/dns-query
    - https://dns.quad9.net/dns-query
  bootstrap_dns:
    - 1.1.1.1
    - 8.8.8.8
    - 9.9.9.9
  fallback_dns:
    - 1.1.1.1
    - 8.8.8.8
    - 9.9.9.9
  upstream_mode: parallel
  fastest_addr: false
  cache_size: ${_agh_c_bytes}
  cache_ttl_min: 0
  cache_ttl_max: 0
  cache_optimistic: true
filtering:
  filtering_enabled: true
  protection_enabled: true
  safebrowsing_enabled: true
  safebrowsing_cache_size: ${_agh_sub_bytes}
  parental_enabled: false
  parental_cache_size: ${_agh_sub_bytes}
  safe_search:
    enabled: false
    bing: true
    duckduckgo: true
    ecosia: true
    google: true
    pixabay: true
    yandex: true
    youtube: true
  safesearch_cache_size: ${_agh_sub_bytes}
querylog:
  enabled: true
  file_enabled: false
  interval: 24h
  size_memory: ${_agh_qlog_mem}
  ignored: []
filters:
  - enabled: true
    id: 1
    name: AdGuard DNS filter
    url: https://adguardteam.github.io/HostlistsRegistry/assets/filter_1.txt
  - enabled: true
    id: 2
    name: OISD Blocklist Big (Anti-Adblock Safe)
    url: https://big.oisd.nl
  - enabled: true
    id: 3
    name: AdGuard Tracking Protection
    url: https://adguardteam.github.io/HostlistsRegistry/assets/filter_2.txt
  - enabled: true
    id: 4
    name: AdGuard Filtro Portugues (Sites e Portais BR)
    url: https://adguardteam.github.io/HostlistsRegistry/assets/filter_8.txt
  - enabled: true
    id: 5
    name: Smart TV & Game Console Adblock
    url: https://adguardteam.github.io/HostlistsRegistry/assets/filter_41.txt
user_rules: []
EOF
			)
			_adblock_fix_yaml_perms "$agh_yaml"
		else
			if ! grep -q '^users:' "$agh_yaml" 2>/dev/null; then
				( umask 077 && printf '\nusers: []\n' >> "$agh_yaml" )
			fi
			(
				umask 077
				awk -v bind_ip="$http_bind_ip" -v wport="$web_port" '
				/^[^[:space:]#][^:]*:/ {
					sec = $1
					sub(/:.*/, "", sec)
					in_bh = 0
					if (sec == "dns") dns_line = nr + 1
					if (sec == "filtering") flt_line = nr + 1
					if (sec == "querylog") {
						qlog_line = nr + 1
						if (/^querylog:[[:space:]]*\{\}[[:space:]]*$/) {
							lines[++nr] = "querylog:"
							next
						}
					}
					if (sec == "user_rules") has_ur = 1
					if (sec == "filters") has_flts = 1
				}
				in_bh {
					if (/^    -[[:space:]]*/ || /^[[:space:]]*$/) next
					in_bh = 0
				}
				sec == "http" && /^  address:[[:space:]]*0\.0\.0\.0:[0-9]+/ {
					p = $2
					sub(/^0\.0\.0\.0:/, "", p)
					if (p == "") p = wport
					lines[++nr] = "  address: " bind_ip ":" p
					next
				}
				sec == "dns" && /^  port:[[:space:]]*/ {
					has_dns_port = 1
					lines[++nr] = "  port: 5335"
					next
				}
				sec == "dns" && /^  bind_hosts:/ {
					has_bh = 1
					in_bh = 1
					lines[++nr] = "  bind_hosts:"
					lines[++nr] = "    - 127.0.0.1"
					next
				}
				sec == "dns" && /^  aaaa_disabled:[[:space:]]*/ {
					has_aaaa = 1
					lines[++nr] = $0
					next
				}
				sec == "dns" && /^  filtering_enabled:[[:space:]]*/ {
					saw_dns_fe = 1
					next
				}
				sec == "filtering" && /^  filtering_enabled:[[:space:]]*/ {
					has_flt_fe = 1
					lines[++nr] = $0
					next
				}
				sec == "querylog" && /^  file_enabled:[[:space:]]*/ {
					has_ql_fe = 1
					lines[++nr] = "  file_enabled: false"
					next
				}
				/^[[:space:]]*(upstream_dns_file|ipset_file|dnscrypt_config_file):/ {
					lines[++nr] = "  " $1 " \"\""
					next
				}
				{ lines[++nr] = $0 }
				END {
					for (i = 1; i <= nr; i++) {
						print lines[i]
						if (dns_line > 0 && i == dns_line) {
							if (!has_dns_port) print "  port: 5335"
							if (!has_bh) { print "  bind_hosts:"; print "    - 127.0.0.1" }
							if (!has_aaaa) print "  aaaa_disabled: false"
						}
						if (saw_dns_fe && !has_flt_fe && i == flt_line) {
							print "  filtering_enabled: true"
						}
						if (qlog_line > 0 && i == qlog_line && !has_ql_fe) {
							print "  file_enabled: false"
						}
					}
					if (saw_dns_fe && !has_flt_fe && flt_line == 0) {
						print "filtering:"
						print "  filtering_enabled: true"
					}
					if (qlog_line == 0) {
						print "querylog:"
						print "  enabled: true"
						print "  file_enabled: false"
					}
					if (!has_ur) print "user_rules: []"
				}
				' "$agh_yaml" > "${agh_yaml}.tmp" && mv -f "${agh_yaml}.tmp" "$agh_yaml"
			)
			_adblock_fix_yaml_perms "$agh_yaml"
		fi

		if [ -z "$root_pfx" ] && [ -f "$agh_init" ] && ! grep -qE -- '(--logfile|[[:space:]]-l[[:space:]])' "$agh_init" && grep -q -- 'procd_append_param command --config' "$agh_init"; then
			sed -i '/procd_append_param command --config/a \	procd_append_param command --logfile /var/lib/adguardhome/adguardhome.log' "$agh_init"
		fi
		# AL-ARK-021 / L5A-P0-04: commitar adblock_enabled=1, adguard_enabled=1 e user_disabled=0 ANTES de subir o daemon
		mkdir -p "$cfg_dir"
		[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
		uci -q set equipe_perf.settings=performance
		uci -q set equipe_perf.settings.adblock_enabled='1'
		uci -q set equipe_perf.settings.adguard_enabled='1'
		uci -q set equipe_perf.settings.adblock_cloud='0'
		uci commit equipe_perf
		adblock_mark_enabled || true
		ark_clear_feature_user_disabled adblock || true
		[ -x "$agh_init" ] && "$agh_init" enable >/dev/null 2>&1 || true
		[ -x "$agh_init" ] && "$agh_init" restart >/dev/null 2>&1 || true

		# Circuito de validação: verifica se AdGuard Home subiu e responde na porta 5335
		agh_ready=0
		for _i in 1 2 3 4 5; do
			if (pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -f 'adguardhome' >/dev/null 2>&1); then
				if grep -qi ':14D7 ' "${root_pfx}/proc/net/tcp" "${root_pfx}/proc/net/udp" 2>/dev/null || \
				   netstat -ln 2>/dev/null | grep -q ':5335 ' || \
				   nc -w 2 -z 127.0.0.1 5335 >/dev/null 2>&1; then
					agh_ready=1
					break
				fi
			fi
			sleep 1
		done

		if [ "$agh_ready" = "0" ]; then
			logger -t ark-adguard "Circuit Breaker: AdGuard Home nao respondeu na porta 5335. Cancelando redirecionamento de DNS."
			if [ "$was_adblock_cloud" = "1" ]; then
				_ADBLOCK_FROM_ENABLE=1 adblock_configure cloud "$cache_mb" "$protection" "$parental" "$safesearch" "$prev_cloud_provider" "$cloud_cache" "$web_port" "$zt_access" "__KEEP_EXISTING__" "$nextdns_id" "__KEEP_EXISTING__" "$dns_intercept" >/dev/null 2>&1 || true
				echo 'Erro: AdGuard Home falhou ao iniciar na porta 5335. O modo Nuvem anterior foi preservado.' >&2
			else
				adblock_disable >/dev/null 2>&1 || true
				echo 'Erro: AdGuard Home falhou ao iniciar na porta 5335. O DNS padrao foi mantido para evitar queda de conexao.' >&2
			fi
			return 1
		fi

		uci -q set equipe_perf.settings.adblock_enabled='1'
		uci -q set equipe_perf.settings.adguard_enabled='1'
		uci -q set equipe_perf.settings.adblock_cloud='0'
		uci commit equipe_perf

		uci -q delete dhcp.@dnsmasq[0].server
		uci -q add_list dhcp.@dnsmasq[0].server='127.0.0.1#5335'
		uci -q set dhcp.@dnsmasq[0].noresolv='1'
		uci -q set dhcp.@dnsmasq[0].allservers='0'
		uci -q set dhcp.@dnsmasq[0].cachesize='0'
		cur_ipv6="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
		if [ "$cur_ipv6" = "ipv4_only" ]; then
			uci -q set dhcp.@dnsmasq[0].filter_aaaa='1'
		else
			uci -q delete dhcp.@dnsmasq[0].filter_aaaa
		fi
		uci commit dhcp

		mkdir -p "$cfg_dir"
		[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
		uci -q set equipe_perf.settings=performance
		uci -q set equipe_perf.settings.adblock_cloud='0'
		uci commit equipe_perf

		_ADBLOCK_FROM_ENABLE=1 adblock_configure local "$_agh_c_mb" "$protection" "$parental" "$safesearch" "$provider" "$cloud_cache" "$web_port" "$zt_access" "$custom_blacklist" "$nextdns_id" "$custom_whitelist" "$dns_intercept" >/dev/null 2>&1 || true

		[ -x "${root_pfx}/etc/init.d/dnsmasq" ] && "${root_pfx}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
		adblock_mark_enabled || return 1
		echo ok
		return 0
	fi

	# Modo Nuvem (Lite)
	if [ -x "${root_pfx}/etc/init.d/adguardhome" ]; then
		"${root_pfx}/etc/init.d/adguardhome" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/adguardhome" disable >/dev/null 2>&1 || true
	fi

	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set equipe_perf.settings.adblock_cloud='1'
	uci -q set equipe_perf.settings.adblock_enabled='1'
	uci -q set equipe_perf.settings.adguard_enabled='0'
	uci -q delete equipe_perf.settings.adguard_pass 2>/dev/null || true
	uci -q set "equipe_perf.settings.adblock_cloud_provider=$provider"
	uci commit equipe_perf

	uci -q set dhcp.@dnsmasq[0].allservers='0'
	uci -q set dhcp.@dnsmasq[0].noresolv='1'
	cur_ipv6="$(uci -q get equipe_dashboard.ipv6.mode || echo dual_stack)"
	if [ "$cur_ipv6" = "ipv4_only" ]; then
		uci -q set dhcp.@dnsmasq[0].filter_aaaa='1'
	else
		uci -q delete dhcp.@dnsmasq[0].filter_aaaa
	fi
	uci commit dhcp

	_ADBLOCK_FROM_ENABLE=1 adblock_configure cloud "$cache_mb" "$protection" "$parental" "$safesearch" "$provider" "$cloud_cache" "$web_port" "$zt_access" "$custom_blacklist" "$nextdns_id" "$custom_whitelist" "$dns_intercept" || return 1
	adblock_mark_enabled || return 1
	return 0
}

_adblock_proc_ipv6_has_default() {
	local rt_file="$1"
	[ -r "$rt_file" ] || return 1
	awk '
	function hex2int(h,   i, n, c, v) {
		n = 0; h = tolower(h)
		for (i = 1; i <= length(h); i++) {
			c = substr(h, i, 1)
			v = index("0123456789abcdef", c) - 1
			if (v < 0) break
			n = n * 16 + v
		}
		return n
	}
	$1 == "00000000000000000000000000000000" && $2 == "00" && $10 != "" && $10 != "lo" {
		fl = hex2int($9)
		if ((fl % 2) == 1 && (int(fl / 512) % 2) == 0) { found = 1; exit }
	}
	END { exit !found }
	' "$rt_file" 2>/dev/null
}

_adblock_has_global_ipv6_default_route() {
	local v6_mode ip_out
	v6_mode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)"
	[ "$v6_mode" = "ipv4_only" ] && return 1
	[ "${ARK_IPV6_DEFAULT_ROUTE:-}" = "0" ] && return 1
	[ "${ARK_IPV6_DEFAULT_ROUTE:-}" = "1" ] && return 0
	if [ -n "${ARK_ROOT:-}" ]; then
		if [ -f "${ARK_ROOT}/proc/net/ipv6_route" ]; then
			_adblock_proc_ipv6_has_default "${ARK_ROOT}/proc/net/ipv6_route"
			return $?
		fi
		if command -v ip >/dev/null 2>&1; then
			ip_out="$(ip -6 route show default 2>/dev/null || true)"
			if [ -n "$ip_out" ]; then
				printf '%s\n' "$ip_out" | grep -Ev '^[[:space:]]*(unreachable|prohibit|blackhole|throw)([[:space:]]|$)|(^|[[:space:]])dev lo([[:space:]]|$)' | grep -q 'default'
				return $?
			fi
		fi
		return 0
	fi
	if command -v ip >/dev/null 2>&1; then
		if ip -6 route show default 2>/dev/null | grep -Ev '^[[:space:]]*(unreachable|prohibit|blackhole|throw)([[:space:]]|$)|(^|[[:space:]])dev lo([[:space:]]|$)' | grep -q 'default'; then
			return 0
		fi
	fi
	_adblock_proc_ipv6_has_default /proc/net/ipv6_route
}

adblock_restore_dns() {
	local target_servers clean_restore_servers effective_servers v4_subs v4_sub v4_cnt s clean_s target_allservers target_dhcp_fallback lan_ip old_addrs a target_noresolv
	# 1. Consulta os servidores DNS configurados ou previamente salvos no equipe_perf
	target_servers="$(uci -q get equipe_perf.settings.dns_servers || true)"
	if [ -z "$target_servers" ]; then
		target_servers="$(uci -q get equipe_perf.settings.saved_dns_servers || true)"
	fi

	# Filtra entradas invalidas ou apontamentos locais de bloqueador
	clean_restore_servers=""
	for s in $target_servers; do
		case "$s" in
			/*|*/*|127.*|0.0.0.0*|::1*|localhost*) continue ;;
		esac
		clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
		valid_ip "$clean_s" || continue
		clean_restore_servers="${clean_restore_servers:+$clean_restore_servers }$s"
	done

	# 2. Regra inteligente: se o usuario nao tinha nenhum registro no passado (clean slate),
	# ativa automaticamente o DNS Turbo Paralelo (All-Servers) e carrega os servidores padrao de alta performance.
	# Se ja tinha servidores configurados previamente, respeita a escolha salva de allservers.
	if [ -z "$clean_restore_servers" ]; then
		clean_restore_servers="1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4"
		target_allservers="1"
	else
		target_allservers="$(uci -q get equipe_perf.settings.dns_allservers || true)"
		if [ -z "$target_allservers" ]; then
			target_allservers="$(uci -q get equipe_perf.settings.saved_dns_allservers || echo 1)"
		fi
		case "$target_allservers" in 1|true) target_allservers=1 ;; *) target_allservers=0 ;; esac
	fi

	# 3. Restaura Redundancia de Fallback DHCP (1.1.1.1) se configurado previamente
	target_dhcp_fallback="$(uci -q get equipe_perf.settings.dns_dhcp_fallback || true)"
	if [ -z "$target_dhcp_fallback" ]; then
		target_dhcp_fallback="$(uci -q get equipe_perf.settings.saved_dhcp_fallback || true)"
	fi
	lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
	lan_ip="${lan_ip%%/*}"
	if ! command -v apply_lan_dhcp_dns >/dev/null 2>&1; then
		[ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network.sh" ] && . "${ARK_LIB_DIR:-/usr/lib/ark}/modules/network.sh"
	fi
	if command -v apply_lan_dhcp_dns >/dev/null 2>&1; then
		if [ "$target_dhcp_fallback" = "1" ] || [ "$target_dhcp_fallback" = "true" ]; then
			apply_lan_dhcp_dns "$lan_ip 1.1.1.1"
		elif [ "$target_dhcp_fallback" = "0" ] || [ "$target_dhcp_fallback" = "false" ]; then
			apply_lan_dhcp_dns "$lan_ip"
		fi
	fi
	command -v sanitize_dhcp_hostnames >/dev/null 2>&1 && sanitize_dhcp_hostnames

	# Limpa regras de sinkhole antigas do dnsmasq
	local _rst_bl _rst_dom
	_rst_bl="$(uci -q get equipe_perf.settings.custom_blacklist || true)"
	old_addrs="$(uci -q get dhcp.@dnsmasq[0].address || true)"
	set -f
	for a in $old_addrs; do
		case "$a" in
			*/0.0.0.0|*/#) uci -q del_list dhcp.@dnsmasq[0].address="$a" ;;
			/*/)
				_rst_dom="${a#/}"; _rst_dom="${_rst_dom%/}"
				case ",$_rst_bl," in
					*,"$_rst_dom",*) uci -q del_list dhcp.@dnsmasq[0].address="$a" ;;
				esac
				;;
		esac
	done
	set +f

	target_noresolv="$(uci -q get equipe_perf.settings.saved_noresolv || echo 0)"

	# 4. Aplica restauracao no dnsmasq (respeita dns_doh_enabled e SQM ativo para nunca reativar DoH indevidamente)
	local _restore_doh _restore_sqm=0
	_restore_doh="$(uci -q get equipe_perf.settings.dns_doh_enabled || echo 0)"
	if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
		_restore_sqm=1
	fi
	_adblock_sync_cloud_wl_doh 0
	uci -q delete dhcp.@dnsmasq[0].server
	if [ "$_restore_doh" = "1" ] && [ "$_restore_sqm" = "0" ] && command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "turbo" "$clean_restore_servers"; then
		uci -q set dhcp.@dnsmasq[0].allservers='1'
	else
		command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" >/dev/null 2>&1 || true
		effective_servers="$clean_restore_servers"
		if [ "$target_allservers" = "1" ] && ! _adblock_has_global_ipv6_default_route; then
			effective_servers=""
			v4_subs=""
			v4_cnt=0
			for s in $clean_restore_servers; do
				clean_s="$(printf '%s' "$s" | sed -E 's/#[0-9]+$//')"
				case "$clean_s" in
					*:*)
						case "$clean_s" in
							2001:4860:*) v4_sub="8.8.8.8" ;;
							2620:fe:*|2620:0:fe:*) v4_sub="9.9.9.9" ;;
							2a10:50c0:*) v4_sub="94.140.14.14" ;;
							*) v4_sub="1.1.1.1" ;;
						esac
						case " $v4_subs " in *" $v4_sub "*) ;; *) v4_subs="${v4_subs:+$v4_subs }$v4_sub" ;; esac
						;;
					*)
						effective_servers="${effective_servers:+$effective_servers }$s"
						v4_cnt=$((v4_cnt + 1))
						;;
				esac
			done
			if [ "$v4_cnt" -lt 2 ]; then
				for v4_sub in $v4_subs 1.1.1.1 8.8.8.8; do
					[ "$v4_cnt" -ge 2 ] && break
					case " $effective_servers " in
						*" $v4_sub "*) ;;
						*)
							effective_servers="${effective_servers:+$effective_servers }$v4_sub"
							v4_cnt=$((v4_cnt + 1))
							;;
					esac
				done
			fi
		fi
		for s in $effective_servers; do
			uci -q add_list "dhcp.@dnsmasq[0].server=$s"
		done
		uci -q set "dhcp.@dnsmasq[0].allservers=$target_allservers"
		uci -q set "dhcp.@dnsmasq[0].noresolv=$target_noresolv"
	fi
	local target_cachesize
	target_cachesize="$(uci -q get equipe_perf.settings.saved_dns_cachesize || true)"
	case "$target_cachesize" in
		''|0|*[!0-9]*) target_cachesize="1000" ;;
	esac
	[ "$target_cachesize" -lt 150 ] && target_cachesize="150"
	[ "$target_cachesize" -gt 50000 ] && target_cachesize="50000"
	uci -q set "dhcp.@dnsmasq[0].cachesize=$target_cachesize"
	uci commit dhcp

	# 5. Mantem equipe_perf sincronizado com a configuracao real do usuario
	if [ -f /etc/config/equipe_perf ] || [ -n "${UCI_CONFIG_DIR:-}" -a -f "${UCI_CONFIG_DIR}/equipe_perf" ] || [ -n "${ARK_ROOT:-}" -a -f "${ARK_ROOT}/etc/config/equipe_perf" ]; then
		uci -q set equipe_perf.settings.adblock_cloud='0'
		uci -q set "equipe_perf.settings.dns_allservers=$target_allservers"
		uci -q set "equipe_perf.settings.dns_servers=$clean_restore_servers"
		[ -n "$target_dhcp_fallback" ] && uci -q set "equipe_perf.settings.dns_dhcp_fallback=$target_dhcp_fallback"
		uci -q delete equipe_perf.settings.saved_dns_servers
		uci -q delete equipe_perf.settings.saved_dns_allservers
		uci -q delete equipe_perf.settings.saved_noresolv
		uci -q delete equipe_perf.settings.saved_dhcp_fallback
		uci -q delete equipe_perf.settings.saved_dns_cachesize
		uci commit equipe_perf
	fi

	sync_dns_intercept 0
	[ -x "${ARK_ROOT:-}/etc/init.d/dnsmasq" ] && "${ARK_ROOT:-}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
}

adblock_disable() {
	local root_pfx="${ARK_ROOT:-}" cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}" cur_zt_ag cur_zt_dnat
	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set equipe_perf.settings.adblock_enabled='0'
	uci -q set equipe_perf.settings.adguard_enabled='0'
	uci -q set equipe_perf.settings.adblock_cloud='0'
	uci -q delete equipe_perf.settings.adguard_pass 2>/dev/null || true
	uci commit equipe_perf
	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard"
	uci -q set equipe_dashboard.adblock=feature
	uci -q set equipe_dashboard.adblock.enabled='0'
	uci commit equipe_dashboard 2>/dev/null || true

	if [ -z "$root_pfx" ]; then
		killall -9 AdGuardHome 2>/dev/null || true
		killall -9 adguardhome 2>/dev/null || true
		pkill -9 -f 'AdGuardHome' 2>/dev/null || true
		pkill -9 -f 'adguardhome' 2>/dev/null || true
		ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
	fi

	if [ -x "${root_pfx}/etc/init.d/adguardhome" ]; then
		"${root_pfx}/etc/init.d/adguardhome" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/adguardhome" disable >/dev/null 2>&1 || true
	fi
	if [ -x "${root_pfx}/etc/init.d/adblock" ]; then
		"${root_pfx}/etc/init.d/adblock" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/adblock" disable >/dev/null 2>&1 || true
	fi
	if uci -q get adblock.global >/dev/null 2>&1; then
		uci -q set adblock.global.adb_enabled='0'
		uci commit adblock 2>/dev/null || true
	fi
	rm -f "${root_pfx}"/etc/rc.d/*adguardhome* 2>/dev/null || true

	cur_zt_ag="$(uci -q get firewall.zt_adguard 2>/dev/null || true)"
	cur_zt_dnat="$(uci -q get firewall.zt_adguard_dnat 2>/dev/null || true)"
	if [ -n "$cur_zt_ag" ] || [ -n "$cur_zt_dnat" ]; then
		[ -n "$cur_zt_ag" ] && uci -q set firewall.zt_adguard.enabled='0' 2>/dev/null || true
		[ -n "$cur_zt_dnat" ] && uci -q delete firewall.zt_adguard_dnat 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
	fi

	# Aplicar trava de seguranca absoluta (Circuit Breaker) no /etc/init.d/adguardhome
	if [ -f "${root_pfx}/etc/init.d/adguardhome" ] && ! grep -q 'ARK Router Circuit Breaker' "${root_pfx}/etc/init.d/adguardhome"; then
		awk '
			/^start_service\(\) \{/ {
				print $0
				print "\t# ARK Router Circuit Breaker: Nunca iniciar se AdGuard/Adblock estiver desativado"
				print "\tif [ \"$(uci -q get equipe_perf.settings.adblock_enabled)\" = \"0\" ] || [ \"$(uci -q get equipe_perf.settings.adguard_enabled)\" = \"0\" ]; then"
				print "\t\treturn 0"
				print "\tfi"
				next
			}
			/^boot\(\) \{/ {
				print $0
				print "\t# ARK Router Circuit Breaker"
				print "\tif [ \"$(uci -q get equipe_perf.settings.adblock_enabled)\" = \"0\" ] || [ \"$(uci -q get equipe_perf.settings.adguard_enabled)\" = \"0\" ]; then"
				print "\t\treturn 0"
				print "\tfi"
				next
			}
			{ print }
		' "${root_pfx}/etc/init.d/adguardhome" > "${root_pfx}/etc/init.d/adguardhome.tmp" && mv -f "${root_pfx}/etc/init.d/adguardhome.tmp" "${root_pfx}/etc/init.d/adguardhome"
		chmod 755 "${root_pfx}/etc/init.d/adguardhome"
	fi

	# Sanitizar /etc/mwan3.user se existir para evitar religamento por hotplug
	if [ -f "${root_pfx}/etc/mwan3.user" ] && grep -q '/etc/init.d/adguardhome' "${root_pfx}/etc/mwan3.user" && ! grep -q 'equipe_perf.settings.adblock_enabled' "${root_pfx}/etc/mwan3.user"; then
		awk '
			/\/etc\/init\.d\/adguardhome restart/ {
				print "\t# Reinicia AdGuard Home APENAS se estiver explicitamente habilitado e ativo"
				print "\tif [ \"$(uci -q get equipe_perf.settings.adblock_enabled)\" != \"0\" ] && \\"
				print "\t   [ \"$(uci -q get equipe_perf.settings.adguard_enabled)\" != \"0\" ] && \\"
				print "\t   [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome enabled >/dev/null 2>&1 && \\"
				print "\t   pgrep -f \"AdGuardHome\" >/dev/null 2>&1; then"
				print "\t\t/etc/init.d/adguardhome restart >/dev/null 2>&1 &"
				print "\tfi"
				next
			}
			{ print }
		' "${root_pfx}/etc/mwan3.user" > "${root_pfx}/etc/mwan3.user.tmp" && mv -f "${root_pfx}/etc/mwan3.user.tmp" "${root_pfx}/etc/mwan3.user"
		chmod 755 "${root_pfx}/etc/mwan3.user"
	fi

	adblock_restore_dns
	[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true
	echo ok
}

adblock_uninstall() {
	local root_pfx="${ARK_ROOT:-}" cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}" cur_zt_ag cur_zt_dnat
	# 1. Encerrar processos, desabilitar servico e remover do procd
	if [ -z "$root_pfx" ]; then
		killall -9 AdGuardHome 2>/dev/null || true
		killall -9 adguardhome 2>/dev/null || true
		pkill -9 -f 'AdGuardHome' 2>/dev/null || true
		pkill -9 -f 'adguardhome' 2>/dev/null || true
		ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
	fi

	if [ -x "${root_pfx}/etc/init.d/adguardhome" ]; then
		"${root_pfx}/etc/init.d/adguardhome" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/adguardhome" disable >/dev/null 2>&1 || true
	fi
	if [ -x "${root_pfx}/etc/init.d/adblock" ]; then
		"${root_pfx}/etc/init.d/adblock" stop >/dev/null 2>&1 || true
		"${root_pfx}/etc/init.d/adblock" disable >/dev/null 2>&1 || true
	fi
	if uci -q get adblock.global >/dev/null 2>&1; then
		uci -q set adblock.global.adb_enabled='0'
		uci commit adblock 2>/dev/null || true
	fi
	rm -f "${root_pfx}"/etc/rc.d/*adguardhome* 2>/dev/null || true

	# 2. Desinstalar pacote se instalado via gerenciador (apk/opkg)
	if [ -z "$root_pfx" ]; then
		if command -v apk >/dev/null 2>&1; then
			apk del adguardhome >/dev/null 2>&1 || true
		elif command -v opkg >/dev/null 2>&1; then
			opkg remove adguardhome --force-removal-of-dependent-packages >/dev/null 2>&1 || true
		fi
	fi

	# 3. Remover binarios e estruturas de dados residuais em Flash e RAM
	rm -f "${root_pfx}/usr/bin/AdGuardHome" "${root_pfx}/usr/bin/adguardhome"
	rm -f "${root_pfx}/etc/init.d/adguardhome"
	rm -f "${root_pfx}/etc/config/adguardhome"
	rm -rf "${root_pfx}/etc/adguardhome" "${root_pfx}/var/lib/adguardhome" "${root_pfx}/tmp/adguardhome" "${root_pfx}/tmp/lib/adguardhome" "${root_pfx}"/var/run/adguardhome* "${root_pfx}"/etc/adguardhome.yaml*

	# 4. Zerar flags de estado e limpar chaves residuais em equipe_perf e equipe_dashboard
	rm -f "$(_adblock_pass_file)" 2>/dev/null || true
	mkdir -p "$cfg_dir" 2>/dev/null || true
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf" 2>/dev/null || true
	uci -q set equipe_perf.settings=performance
	uci -q set equipe_perf.settings.adblock_enabled='0'
	uci -q set equipe_perf.settings.adguard_enabled='0'
	uci -q set equipe_perf.settings.adblock_cloud='0'
	uci -q set equipe_perf.settings.adblock_parental='0'
	uci -q delete equipe_perf.settings.adguard_pass 2>/dev/null || true
	uci -q delete equipe_perf.settings.custom_blacklist 2>/dev/null || true
	uci -q delete equipe_perf.settings.custom_whitelist 2>/dev/null || true
	uci commit equipe_perf 2>/dev/null || true

	[ -f "$cfg_dir/equipe_dashboard" ] || touch "$cfg_dir/equipe_dashboard" 2>/dev/null || true
	uci -q set equipe_dashboard.adblock=feature
	uci -q set equipe_dashboard.adblock.enabled='0'
	uci -q set equipe_dashboard.adblock.user_disabled='1'
	uci -q set equipe_dashboard.adblock.user_removed='1'
	uci commit equipe_dashboard 2>/dev/null || true

	# 5. Restaurar DNS consultando a configuracao salva do usuario
	adblock_restore_dns

	# 6. Limpar regras de firewall ZeroTier para AdGuard
	cur_zt_ag="$(uci -q get firewall.zt_adguard 2>/dev/null || true)"
	cur_zt_dnat="$(uci -q get firewall.zt_adguard_dnat 2>/dev/null || true)"
	if [ -n "$cur_zt_ag" ] || [ -n "$cur_zt_dnat" ]; then
		[ -n "$cur_zt_ag" ] && uci -q delete firewall.zt_adguard 2>/dev/null || true
		[ -n "$cur_zt_dnat" ] && uci -q delete firewall.zt_adguard_dnat 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
	fi
	rm -f "${root_pfx}/tmp/ark-features.cache" 2>/dev/null || true

	# 7. Reiniciar servicos de rede e limpar caches do LuCI em segundo plano
	[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
	if [ -z "$root_pfx" ]; then
		(
			sleep 2
			rm -f /tmp/luci-indexcache
			rm -rf /tmp/luci-modulecache/*
			[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
			[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart
		) </dev/null >/dev/null 2>&1 &
	fi

	echo uninstalled
	return 0
}

adblock_toggle() {
	local desired
	desired="${1:-0}"
	case "$desired" in
		1|true)
			adblock_enable "$2" "$3"
			;;
		*)
			adblock_disable
			;;
	esac
}

adblock_sso_login() {
	local user_pass="" stored_pass pass web_port raw_port raw_addr agh_api_host agh_yaml has_users esc_pass json_body body_len resp token pass_path
	if [ -n "${ARK_ADGUARD_SSO_PASS:-}" ]; then
		user_pass="$ARK_ADGUARD_SSO_PASS"
		unset ARK_ADGUARD_SSO_PASS
	elif [ "${1:-}" = "-" ]; then
		IFS= read -r user_pass || true
	elif [ "${1:-}" = "--env" ]; then
		user_pass=""
	else
		case "${1:-}" in
			file:*)
				pass_path="${1#file:}"
				if [ -f "$pass_path" ] && [ ! -L "$pass_path" ]; then
					IFS= read -r user_pass < "$pass_path" 2>/dev/null || true
					case "$pass_path" in /tmp/*) rm -f "$pass_path" 2>/dev/null || true ;; esac
				fi
				;;
			*)
				user_pass="${1:-}"
				;;
		esac
	fi
	stored_pass="$(_adblock_read_pass)"
	pass="${user_pass:-$stored_pass}"

	if ! pgrep -f 'AdGuardHome' >/dev/null 2>&1 && ! pgrep -f 'adguardhome' >/dev/null 2>&1; then
		printf '{"status":"error","message":"AdGuard Home nao esta em execucao."}\n'
		return 1
	fi

	web_port="3000"
	agh_api_host="127.0.0.1"
	agh_yaml="$(_adblock_yaml_path)"
	if [ ! -f "$agh_yaml" ] && [ -f "${ARK_ROOT:-}/etc/adguardhome.yaml" ]; then
		agh_yaml="${ARK_ROOT:-}/etc/adguardhome.yaml"
	fi
	if [ -f "$agh_yaml" ]; then
		raw_addr="$(awk '/^[[:space:]]*address:[[:space:]]*[0-9.]+:[0-9]+/ {print $2; exit}' "$agh_yaml" 2>/dev/null | tr -d ' ')"
		raw_port="${raw_addr##*:}"
		[ -n "$raw_port" ] && [ "$raw_port" -gt 0 ] 2>/dev/null && web_port="$raw_port"
		case "${raw_addr%:*}" in
			''|0.0.0.0) agh_api_host="127.0.0.1" ;;
			*) agh_api_host="${raw_addr%:*}" ;;
		esac
	fi

	has_users=0
	if [ -f "$agh_yaml" ]; then
		if awk '
			/^users:/ { in_u = 1; next }
			in_u && /^[^[:space:]#]/ { in_u = 0 }
			in_u && /^[[:space:]]*-[[:space:]]*name:/ { found = 1; exit }
			END { exit !found }
		' "$agh_yaml" 2>/dev/null; then
			has_users=1
		fi
	fi
	if [ "$has_users" -eq 0 ]; then
		printf '{"status":"ok","token":"","no_auth":true}\n'
		return 0
	fi

	if [ -z "$pass" ]; then
		printf '{"status":"auth_required"}\n'
		return 0
	fi

	esc_pass="$(printf '%s' "$pass" | sed 's/\\/\\\\/g; s/"/\\"/g')"
	json_body="{\"name\":\"admin\",\"password\":\"$esc_pass\"}"
	body_len=${#json_body}

	resp=""
	if command -v curl >/dev/null 2>&1; then
		resp="$(printf '%s' "$json_body" | curl -sS --max-time 3 -i -X POST -H 'Content-Type: application/json' --data-binary @- "http://${agh_api_host}:${web_port}/control/login" 2>/dev/null || true)"
	elif command -v nc >/dev/null 2>&1; then
		resp="$(printf "POST /control/login HTTP/1.1\r\nHost: %s:%s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" \
			"$agh_api_host" "$web_port" "$body_len" "$json_body" | nc -w 3 "$agh_api_host" "$web_port" 2>/dev/null || true)"
	fi

	token="$(printf '%s' "$resp" | awk -F"agh_session=" '/agh_session=/ {split($2, a, ";"); print a[1]; exit}' | tr -d '\r\n ')"

	if [ -n "$token" ]; then
		if [ -n "$user_pass" ]; then
			_adblock_write_pass "$user_pass"
		fi
		printf '{"status":"ok","token":"%s"}\n' "$(json_escape "$token")"
		return 0
	fi

	if printf '%s' "$resp" | grep -Eq 'HTTP/[0-9.]+ 403'; then
		printf '{"status":"invalid_password","message":"Senha incorreta do AdGuard Home."}\n'
		return 1
	fi

	printf '{"status":"error","message":"Falha ao comunicar com a API do AdGuard Home."}\n'
	return 1
}

handle_adblock() {
	action="$1"
	[ -n "$action" ] || { echo "Uso: $0 <comando> [args...]" >&2; exit 1; }
	case "$action" in
	adblock-sso-login|sso-login)
		adblock_sso_login "$2"
		;;
	adblock-status)
		adblock_status_json
		;;
	adblock-enable)
		shift
		adblock_enable "$@"
		;;
	adblock-configure)
		shift
		adblock_configure "$@"
		;;
	adblock-blacklist)
		if [ "$#" -ge 2 ]; then
			adblock_apply_rules "$2" "${3:-__KEEP_EXISTING__}"
			echo ok
		else
			uci -q get equipe_perf.settings.custom_blacklist || true
		fi
		;;
	adblock-blacklist-sync)
		adblock_sync_blacklist
		;;
	adblock-whitelist-sync)
		adblock_sync_whitelist
		;;
	adblock-whitelist)
		if [ "$#" -ge 2 ]; then
			adblock_apply_rules "${3:-__KEEP_EXISTING__}" "$2"
			echo ok
		else
			uci -q get equipe_perf.settings.custom_whitelist || true
		fi
		;;
	adblock-disable)
		adblock_disable
		;;
	adblock-uninstall|uninstall)
		adblock_uninstall
		;;
	adblock-toggle)
		adblock_toggle "$2" "$3" "$4"
		;;

	*)
		echo "Acao Adblock desconhecida: $action" >&2
		exit 1
		;;
	esac
}

if [ "$(basename "$0")" = "adblock.sh" ]; then
	handle_adblock "$@"
fi
