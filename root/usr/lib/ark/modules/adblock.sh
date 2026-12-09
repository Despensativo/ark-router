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
	uci -q delete equipe_perf.settings.adguard_pass 2>/dev/null || true
	uci commit equipe_perf 2>/dev/null || true
}

_adblock_read_pass() {
	local pfile legacy
	pfile="$(_adblock_pass_file)"
	if [ -f "$pfile" ] && [ ! -L "$pfile" ]; then
		head -n 1 "$pfile" 2>/dev/null || true
		return 0
	fi
	legacy="$(uci -q get equipe_perf.settings.adguard_pass 2>/dev/null || true)"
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

adblock_status_json() {
	local mem_total_kb overlay_free_kb mem_total_mb recommended_cache_mb local_installed local_active overlay_free_mb supported_profile cloud_active active mode rules_count
	local cache_size_mb parental_enabled protection_enabled safesearch_enabled cloud_cache web_port raw_bytes raw_port lan_ip web_url stat_queries stat_blocked
	local stat_blocked_pct stat_avg_ms stat_running stats_raw agh_auth_arg stored_pass stat_time zt_access zt_web_url zt_dev zt_ip cloud_provider
	local custom_blacklist custom_whitelist nextdns_id doh_installed doh_active user_disabled user_removed feature_hidden agh_yaml agh_api_host raw_addr
	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	overlay_free_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb="$(df -k / 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb=0

	mem_total_mb=$((mem_total_kb / 1024))
	recommended_cache_mb=16
	if [ "$mem_total_mb" -ge 700 ]; then
		recommended_cache_mb=64
	elif [ "$mem_total_mb" -ge 380 ]; then
		recommended_cache_mb=32
	fi

	local_installed=false
	if [ -x /usr/bin/AdGuardHome ] || [ -x /usr/bin/adguardhome ] || [ -x /etc/init.d/adguardhome ] || [ -f /etc/adguardhome/adguardhome.yaml ] || [ -d /tmp/adguardhome ] || installed adguardhome || installed adblock; then
		local_installed=true
	fi
	if [ "$(uci -q get equipe_dashboard.adblock.user_removed 2>/dev/null)" = "1" ]; then
		local_installed=false
	fi
	local_active=false
	([ "$(uci -q get adblock.global.adb_enabled 2>/dev/null)" = "1" ] || pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -f 'adguardhome' >/dev/null 2>&1) && local_active=true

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
	if [ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ] || [ "$local_installed" = "false" ] && [ "$cloud_active" = "false" ]; then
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

	agh_yaml="$(_adblock_yaml_path)"
	agh_api_host="127.0.0.1"
	if [ -f "$agh_yaml" ]; then
		if [ "$mode" = "local" ]; then
			rules_count="$(find "${ARK_ROOT:-}/tmp/lib/adguardhome" "${ARK_ROOT:-}/var/lib/adguardhome" -name "*.txt" 2>/dev/null | xargs wc -l 2>/dev/null | awk '/total$/ {print $1}')"
			[ -n "$rules_count" ] && [ "$rules_count" -gt 0 ] 2>/dev/null || rules_count=107575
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
		[ "$(awk '/^  safe_search:/ {getline; if ($1=="enabled:" && $2=="true") print "true"}' "$agh_yaml" 2>/dev/null)" = "true" ] && safesearch_enabled=true
	elif [ "$mode" = "cloud" ]; then
		rules_count=450000
	fi

	lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
	lan_ip="${lan_ip%%/*}"
	web_url="http://${lan_ip}:${web_port}"

	stat_queries=0
	stat_blocked=0
	stat_blocked_pct=0
	stat_avg_ms="0.0"
	stat_running=false
	if $local_active; then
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
					stats_raw="$(printf 'GET /control/stats HTTP/1.1\r\nHost: %s:%s\r\nAuthorization: Basic %s\r\nConnection: close\r\n\r\n' "$agh_api_host" "$web_port" "$_b64" | nc "$agh_api_host" "$web_port" 2>/dev/null | awk 'body{print} /^\r?$/{body=1}' || true)"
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

	zt_access=true
	if [ "$(uci -q get equipe_perf.settings.adblock_zerotier_access)" = "0" ]; then
		zt_access=false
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

	local agh_yaml="${ARK_ROOT:-}/etc/adguardhome/adguardhome.yaml"
	if [ -f "$agh_yaml" ] && command -v python3 >/dev/null 2>&1; then
		agh_rules="$(python3 -c "
import re, sys
try:
    with open(sys.argv[1], 'r', encoding='utf-8') as f:
        content = f.read()
    lines = content.splitlines()
    idx_ur = -1
    for i, l in enumerate(lines):
        if re.match(r'^user_rules:', l):
            idx_ur = i; break
    bl, wl = [], []
    if idx_ur != -1:
        for l in lines[idx_ur + 1:]:
            if re.match(r'^[a-z0-9_-]+:', l): break
            s = l.strip()
            m = re.search(r'''^-\s*['\"]?(.*?)['\"]?\s*$''', s)
            r = m.group(1) if m else s
            wm = re.search(r'''^@@\|\|([a-z0-9.-]+)\^?(?:[$]important)?$''', r.lower())
            if wm:
                d = wm.group(1)
                if d not in wl: wl.append(d)
                continue
            bm = re.search(r'''^\|\|([a-z0-9.-]+)\^?$''', r.lower())
            if bm:
                d = bm.group(1)
                if d not in bl: bl.append(d)
    print(','.join(bl) + '|' + ','.join(wl))
except Exception:
    print('|')
" "$agh_yaml")"
		agh_bl="${agh_rules%|*}"
		agh_wl="${agh_rules#*|}"
		[ -n "$agh_bl" ] && custom_blacklist="$agh_bl"
		[ -n "$agh_wl" ] && custom_whitelist="$agh_wl"
	fi
	dns_intercept=false
	if [ "$(uci -q get equipe_perf.settings.dns_intercept || printf 1)" = "1" ] && [ "$(uci -q get firewall.dns_intercept_udp.enabled || printf 0)" = "1" ]; then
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
			doh_active=true
		fi
	fi

	user_disabled=false; user_removed=false; feature_hidden=false
	[ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = 1 ] && user_disabled=true
	[ "$(uci -q get equipe_dashboard.adblock.user_removed 2>/dev/null)" = 1 ] && user_removed=true
	[ "$(uci -q get equipe_dashboard.adblock.hidden 2>/dev/null)" = 1 ] && feature_hidden=true
	printf '{"installed":%s,"active":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"reason":"%s","mode":"%s","supported_profile":"%s","local_installed":%s,"local_active":%s,"cloud_active":%s,"cloud_provider":"%s","rules_count":%s,"web_url":"%s","mem_total_mb":%d,"overlay_free_mb":%d,"overlay_free_kb":%d,"cache_size_mb":%d,"recommended_cache_mb":%d,"parental_enabled":%s,"protection_enabled":%s,"safesearch_enabled":%s,"cloud_cache":%s,"web_port":%d,"zerotier_access":%s,"zt_web_url":"%s","custom_blacklist":"%s","custom_whitelist":"%s","nextdns_id":"%s","dns_intercept":%s,"doh_installed":%s,"doh_active":%s,"stat_queries":%d,"stat_blocked":%d,"stat_blocked_pct":%d,"stat_avg_ms":"%s","stat_running":%s}\n' \
		"$local_installed" "$active" "$feature_hidden" "$user_disabled" "$user_removed" "$adblock_installable" "$(json_escape "$adblock_reason")" "$mode" "$supported_profile" "$local_installed" "$local_active" "$cloud_active" "$cloud_provider" "$rules_count" "$web_url" "$mem_total_mb" "$overlay_free_mb" "$overlay_free_kb" "$cache_size_mb" "$recommended_cache_mb" "$parental_enabled" "$protection_enabled" "$safesearch_enabled" "$cloud_cache" "$web_port" "$zt_access" "$zt_web_url" "$(json_escape "$custom_blacklist")" "$(json_escape "$custom_whitelist")" "$(json_escape "$nextdns_id")" "$dns_intercept" "$doh_installed" "$doh_active" "$stat_queries" "$stat_blocked" "$stat_blocked_pct" "$stat_avg_ms" "$stat_running"
}

_adblock_dnsmasq_supports_null_hash() {
	local ver major minor rel_file="${ARK_ROOT:-}/etc/openwrt_release" owrt_ver=""
	if command -v dnsmasq >/dev/null 2>&1; then
		ver="$(dnsmasq --version 2>/dev/null | awk 'NR==1{for(i=1;i<=NF;i++) if ($i ~ /^[0-9]+\.[0-9]+/) {print $i; exit}}')"
		if [ -n "$ver" ]; then
			major="${ver%%.*}"
			minor="${ver#*.}"; minor="${minor%%[!0-9]*}"
			case "$major:$minor" in
				''|*[!0-9:]*) ;;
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

	local _skip_plain_wl=0
	if [ "$_is_local_agh" = "1" ] || \
	   [ "$(uci -q get equipe_perf.settings.dns_doh_enabled || echo 0)" = "1" ] || \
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
			/*/1.1.1.1) uci -q del_list "dhcp.@dnsmasq[0].server=$s" 2>/dev/null || true ;;
		esac
	done
	if [ "$_skip_plain_wl" = "0" ]; then
		for d in $(printf '%s' "$clean_wl" | tr ',' ' '); do
			uci -q add_list "dhcp.@dnsmasq[0].server=/$d/1.1.1.1"
		done
	fi
	uci commit dhcp >/dev/null 2>&1 || true
	uci commit equipe_perf >/dev/null 2>&1 || true
	set +f

	# 4. Sincronizar user_rules no AdGuard Home (somente dominios sanitizados + validacao --check-config com rollback)
	local py_bl_arg="$clean_bl" py_wl_arg="$clean_wl"
	[ "$raw_blacklist" = "__KEEP_EXISTING__" ] && py_bl_arg="__KEEP_EXISTING__"
	[ "$raw_whitelist" = "__KEEP_EXISTING__" ] && py_wl_arg="__KEEP_EXISTING__"
	if [ -f "$agh_yaml" ] && command -v python3 >/dev/null 2>&1; then
		cp -f "$agh_yaml" "${agh_yaml}.ark.bak" 2>/dev/null || true
		python3 -c "
import sys, re

yaml_path = sys.argv[3] if len(sys.argv) > 3 else '/etc/adguardhome/adguardhome.yaml'
raw_bl = sys.argv[1] if len(sys.argv) > 1 else ''
raw_wl = sys.argv[2] if len(sys.argv) > 2 else ''
has_bl_arg = len(sys.argv) > 1 and sys.argv[1] != '__KEEP_EXISTING__'
has_wl_arg = len(sys.argv) > 2 and sys.argv[2] != '__KEEP_EXISTING__'

dom_re = re.compile(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.[a-z]{2,}$')
new_bl_domains = [d.strip().lower() for d in raw_bl.split(',') if dom_re.match(d.strip().lower())]
new_wl_domains = [d.strip().lower() for d in raw_wl.split(',') if dom_re.match(d.strip().lower())]

try:
    with open(yaml_path, 'r', encoding='utf-8') as f:
        content = f.read()

    lines = content.splitlines()
    idx_ur = -1
    for i, l in enumerate(lines):
        if re.match(r'^user_rules:', l):
            idx_ur = i
            break

    if idx_ur != -1:
        end_idx = len(lines)
        for j in range(idx_ur + 1, len(lines)):
            if re.match(r'^[a-z0-9_-]+:', lines[j]):
                end_idx = j
                break

        existing_other = []
        existing_wl = []
        existing_bl = []
        for l in lines[idx_ur + 1:end_idx]:
            s = l.strip()
            if not s:
                continue
            m = re.search(r'''^-\s*['\"]?(.*?)['\"]?\s*$''', s)
            r = m.group(1) if m else s
            wm = re.search(r'''^@@\|\|([a-z0-9.-]+)\^?(?:[$]important)?$''', r.lower())
            if wm:
                d = wm.group(1)
                if d not in existing_wl: existing_wl.append(d)
                continue
            bm = re.search(r'''^\|\|([a-z0-9.-]+)\^?$''', r.lower())
            if bm:
                d = bm.group(1)
                if d not in existing_bl: existing_bl.append(d)
                continue
            existing_other.append(r)

        target_wl = new_wl_domains if has_wl_arg else existing_wl
        target_bl = new_bl_domains if has_bl_arg else existing_bl

        final_rules = []
        for d in target_wl:
            final_rules.append(f\"  - '@@||{d}^\$important'\")
        for d in target_bl:
            final_rules.append(f\"  - '||{d}^'\")
        for r in existing_other:
            final_rules.append(f\"  - '{r}'\")

        new_block = ['user_rules:'] + final_rules if final_rules else ['user_rules: []']
        new_content = '\\n'.join(lines[:idx_ur] + new_block + lines[end_idx:]) + '\\n'

        with open(yaml_path, 'w', encoding='utf-8') as f:
            f.write(new_content)
except Exception:
    pass
" "$py_bl_arg" "$py_wl_arg" "$agh_yaml"
		if command -v AdGuardHome >/dev/null 2>&1; then
			if ! AdGuardHome --check-config -c "$agh_yaml" >/dev/null 2>&1; then
				[ -f "${agh_yaml}.ark.bak" ] && mv -f "${agh_yaml}.ark.bak" "$agh_yaml" 2>/dev/null || true
				logger -t ark-adblock "AdGuardHome --check-config falhou apos escrita de user_rules; backup restaurado."
			else
				rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
			fi
		else
			rm -f "${agh_yaml}.ark.bak" 2>/dev/null || true
		fi
		[ -z "${ARK_ROOT:-}" ] && chown -R adguardhome:adguardhome /etc/adguardhome 2>/dev/null || true
		chmod 600 "$agh_yaml" 2>/dev/null || true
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
	if [ -f /etc/adguardhome/adguardhome.yaml ] && command -v python3 >/dev/null 2>&1; then
		python3 -c "
import re, json, sys

yaml_path = '/etc/adguardhome/adguardhome.yaml'

OFFICIAL_BLACKLIST = [
    # Bets & Cassinos BR
    'bet365.com', 'blaze.com', 'blaze-1.com', '1xbet.com', '1x-bet.com', 'betano.com',
    'betano.bet.br', 'sportingbet.com', 'sportingbet.com.br', 'betfair.com', 'pixbet.com',
    'pixbet.org.br', 'estrelabet.com', 'kto.com', 'f12.bet', 'novibet.com',
    'parimatch.com', 'betsson.com', 'apostaganha.bet', 'superbet.com', 'rivalo.com',
    'galera.bet', 'vaidebet.com', 'betnacional.com', 'pagbet.com', 'mrjack.bet',
    'esportesdasorte.com', 'casaapostas.com', 'stake.com', 'bc.game', 'betmotion.com',
    'playpix.com', 'cassino.com', 'betbry.com', 'tigrinho.vip', 'fortune-tiger.com', 'fortuneox.com',
    # Bets & Cassinos Internacionais
    'kubet.ac', 'fabet.com', 'dafabet.com', 'bet88.com', '777pub.com', 'betway.com',
    'bodog.com', 'williamhill.com', 'bwin.com', 'melbet.com',
    # Phishing & Golpes BR
    'rastrearpedido.com', 'rastreamentocorreios.info', 'correios-taxa.com',
    'consulta-cpf-regularize.com', 'regularizacao-cpf.org', 'resgate-valores.com',
    # Cryptojacking & In-Browser Miners
    'coinhive.com', 'coin-hive.com', 'cryptoloot.pro', 'crypto-loot.com', 'minr.pw', 'webminepool.com',
    # Malware & Infostealers C2
    'advertipros.com', 'topendpower.top', 'anondns.net'
]

try:
    with open(yaml_path, 'r', encoding='utf-8') as f:
        content = f.read()

    lines = content.splitlines()
    idx_ur = -1
    for i, l in enumerate(lines):
        if re.match(r'^user_rules:', l):
            idx_ur = i
            break

    if idx_ur == -1:
        print(json.dumps({'status': 'error', 'message': 'user_rules nao encontrado no yaml', 'added': 0, 'total': 0}))
        sys.exit(0)

    end_idx = len(lines)
    for j in range(idx_ur + 1, len(lines)):
        if re.match(r'^[a-z0-9_-]+:', lines[j]):
            end_idx = j
            break

    existing_lines = lines[idx_ur + 1:end_idx]
    existing_rules_cleaned = []
    seen = set()
    existing_bl_domains = set()
    all_bl_list = []

    for l in existing_lines:
        s = l.strip()
        if not s:
            continue
        m = re.search(r'''^-\s*['\"]?(.*?)['\"]?\s*$''', s)
        rule_val = m.group(1) if m else s
        if rule_val in seen:
            continue
        seen.add(rule_val)
        existing_rules_cleaned.append(f\"  - '{rule_val}'\")
        bm = re.search(r'''^\|\|([a-z0-9.-]+)\^?$''', rule_val.lower())
        if bm:
            d = bm.group(1)
            existing_bl_domains.add(d)
            if d not in all_bl_list:
                all_bl_list.append(d)

    new_rules = []
    added_count = 0
    for d in OFFICIAL_BLACKLIST:
        d_lower = d.lower().strip()
        if d_lower not in existing_bl_domains:
            new_rules.append(f\"  - '||{d_lower}^'\")
            existing_bl_domains.add(d_lower)
            all_bl_list.append(d_lower)
            added_count += 1

    final_rules = existing_rules_cleaned + new_rules
    new_block = ['user_rules:'] + final_rules if final_rules else ['user_rules: []']
    new_content = '\\n'.join(lines[:idx_ur] + new_block + lines[end_idx:]) + '\\n'

    if new_rules or len(existing_rules_cleaned) != len(existing_lines):
        with open(yaml_path, 'w', encoding='utf-8') as f:
            f.write(new_content)

    print(json.dumps({
        'status': 'ok',
        'added': added_count,
        'total': len(existing_bl_domains),
        'preserved': len(existing_rules_cleaned),
        'source': 'ARK Curated Bets, Cassinos & Phishing BR',
        'blacklist': ','.join(all_bl_list)
    }))
except Exception as e:
    print(json.dumps({'status': 'error', 'message': str(e), 'added': 0, 'total': 0}))
"
		# Sincronizar domínios bloqueados com Dnsmasq e UCI
		bl_list="$(python3 -c "
import re
try:
    with open('/etc/adguardhome/adguardhome.yaml', 'r', encoding='utf-8') as f:
        c = f.read()
    bl = []
    for l in c.splitlines():
        bm = re.search(r'''^-\s*['\"]?\|\|([a-z0-9.-]+)\^?['\"]?\s*$''', l.strip())
        if bm and bm.group(1) not in bl:
            bl.append(bm.group(1))
    print(','.join(bl))
except Exception:
    pass
")"
		if [ -n "$bl_list" ]; then
			adblock_apply_rules "$bl_list" "__KEEP_EXISTING__"
		fi

		chown -R adguardhome:adguardhome /etc/adguardhome 2>/dev/null || true
		if pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			/etc/init.d/adguardhome reload >/dev/null 2>&1 || /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
		fi
		/etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
		return 0
	fi

	# Fallback nativo POSIX ash (Modo Nuvem / dnsmasq / Roteadores 16MB)
	OFFICIAL_BLACKLIST="bet365.com blaze.com blaze-1.com 1xbet.com 1x-bet.com betano.com betano.bet.br sportingbet.com sportingbet.com.br betfair.com pixbet.com pixbet.org.br estrelabet.com kto.com f12.bet novibet.com parimatch.com betsson.com apostaganha.bet superbet.com rivalo.com galera.bet vaidebet.com betnacional.com pagbet.com mrjack.bet esportesdasorte.com casaapostas.com stake.com bc.game betmotion.com playpix.com cassino.com betbry.com tigrinho.vip fortune-tiger.com fortuneox.com kubet.ac fabet.com dafabet.com bet88.com 777pub.com betway.com bodog.com williamhill.com bwin.com melbet.com rastrearpedido.com rastreamentocorreios.info correios-taxa.com consulta-cpf-regularize.com regularizacao-cpf.org resgate-valores.com coinhive.com coin-hive.com cryptoloot.pro crypto-loot.com minr.pw webminepool.com advertipros.com topendpower.top anondns.net"

	cur_bl="$(uci -q get equipe_perf.settings.custom_blacklist || true)"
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
	if [ -f /etc/adguardhome/adguardhome.yaml ] && command -v python3 >/dev/null 2>&1; then
		python3 -c "
import re, json, sys

yaml_path = '/etc/adguardhome/adguardhome.yaml'

OFFICIAL_WHITELIST = [
    # Apple Ecosystem, Store, CDN & Time
    'apple.com', 'itunes.com', 'itunes-apple.com', 'mzstatic.com', 'aaplimg.com',
    'icloud.com', 'apple-dns.net', 'cdn-apple.com', 'swcdn.apple.com', 'updates.cdn-apple.com',
    'time-ios.apple.com', 'time.apple.com',
    # Google, Android, Play Integrity & Firebase
    'play.google.com', 'android.clients.google.com', 'gvt1.com', 'gstatic.com', 'googleapis.com',
    'deviceintegritytokens.googleapis.com', 'fcm.googleapis.com',
    # Development, Git & Repos
    'github.com', 'githubassets.com', 'githubusercontent.com', 'github.io', 'githubstatus.com',
    # Global CDNs
    'edgekey.net', 'akamaiedge.net', 'fastly.net', 'jsdelivr.net',
    # Messaging & Social
    'whatsapp.com', 'whatsapp.net', 'cdn.whatsapp.net', 'fbcdn.net',
    # Governo & Serviços Públicos
    'gov.br', 'acesso.gov.br', 'serpro.gov.br', 'dataprev.gov.br',
    'receita.fazenda.gov.br', 'fazenda.gov.br', 'conectividade.caixa.gov.br', 'caixa.gov.br',
    # Bancos & Finanças BR
    'bb.com.br', 'itau.com.br', 'bradesco.com.br', 'santander.com.br',
    'nubank.com.br', 'inter.co', 'bancointer.com.br', 'c6bank.com.br',
    'mercadopago.com.br', 'pagseguro.uol.com.br', 'picpay.com',
    # Mídia, Streaming & Entregas
    'globo.com', 'globoplay.com.br', 'mercadolivre.com.br', 'ifood.com.br', 'clarotvmais.com.br',
    'steamcommunity.com', 'steampowered.com', 'epicgames.com', 'netflix.com', 'nflxvideo.net',
    # Telecomunicações & Operadoras BR (Minha Claro, Meu Vivo, TIM)
    'claro.com.br', 'clarobrasil.mobi', 'clarotvmais.com.br',
    'clarosa.us-5.evergage.com', 'cdn.evergage.com',
    'vivo.com.br', 'meuvivo.com.br', 'tim.com.br', 'meutim.com.br',
    # Gaming & Smart Home
    'accounts.nintendo.com', 'plex.tv', 'roborock.com',
    # Amazon & Alexa Ecosystem (AVS, Echo Voice, Audio Streaming, Device Cloud)
    'amazon.com', 'amazonalexa.com', 'alexa.amazon.com', 'a2z.com', 'devices.a2z.com',
    'amazon.dev', 'aws.dev', 'apl-alexa.com',
    'd3p8zr0ffa9t17.cloudfront.net',
    'amazonaws.com', 's3.amazonaws.com', 'media-amazon.com', 'm.media-amazon.com',
    'avs-alexa-na.amazon.com', 'avs-alexa-eu.amazon.com', 'avs-alexa-fe.amazon.com',
    'ntp-g7g.amazon.com',
    'alexa-hybrid-interaction-log-config-prod-na.s3.amazonaws.com',
    'device-metrics-us.amazon.com', 'device-metrics-us-2.amazon.com',
    # Smart TVs & Dongles (Samsung, LG, Roku)
    'samsungcloudsolution.com', 'samsungcloudsolution.net', 'samsungqbe.com',
    'lgtvcommon.com', 'lgtvsdp.com', 'lgappstv.com',
    'roku.com'
]

try:
    with open(yaml_path, 'r', encoding='utf-8') as f:
        content = f.read()

    lines = content.splitlines()
    idx_ur = -1
    for i, l in enumerate(lines):
        if re.match(r'^user_rules:', l):
            idx_ur = i
            break

    if idx_ur == -1:
        print(json.dumps({'status': 'error', 'message': 'user_rules nao encontrado no yaml', 'added': 0, 'total': 0}))
        sys.exit(0)

    end_idx = len(lines)
    for j in range(idx_ur + 1, len(lines)):
        if re.match(r'^[a-z0-9_-]+:', lines[j]):
            end_idx = j
            break

    existing_lines = lines[idx_ur + 1:end_idx]
    existing_rules_cleaned = []
    seen = set()
    existing_whitelist_domains = set()
    all_wl_list = []

    for l in existing_lines:
        s = l.strip()
        if not s:
            continue
        m = re.search(r'''^-\s*['\"]?(.*?)['\"]?\s*$''', s)
        rule_val = m.group(1) if m else s
        if rule_val in seen:
            continue
        seen.add(rule_val)
        existing_rules_cleaned.append(f\"  - '{rule_val}'\")
        wm = re.search(r'''@@\|\|([a-z0-9.-]+)\^?''', rule_val.lower())
        if wm:
            d = wm.group(1)
            existing_whitelist_domains.add(d)
            if d not in all_wl_list:
                all_wl_list.append(d)

    new_rules = []
    added_count = 0
    for d in OFFICIAL_WHITELIST:
        d_lower = d.lower().strip()
        if d_lower not in existing_whitelist_domains:
            new_rules.append(f'@@||{d_lower}^\$important')
            existing_whitelist_domains.add(d_lower)
            all_wl_list.append(d_lower)
            added_count += 1

    final_rules = existing_rules_cleaned + [f\"  - '{r}'\" for r in new_rules]
    new_block = ['user_rules:'] + final_rules if final_rules else ['user_rules: []']
    new_content = '\\n'.join(lines[:idx_ur] + new_block + lines[end_idx:]) + '\\n'

    if new_rules or len(existing_rules_cleaned) != len(existing_lines):
        with open(yaml_path, 'w', encoding='utf-8') as f:
            f.write(new_content)

    print(json.dumps({
        'status': 'ok',
        'added': added_count,
        'total': len(existing_whitelist_domains),
        'preserved': len(existing_rules_cleaned),
        'source': 'Anudeep Global + Brasil Oficial',
        'whitelist': ','.join(all_wl_list)
    }))
except Exception as e:
    print(json.dumps({'status': 'error', 'message': str(e), 'added': 0, 'total': 0}))
"
		# Sincronizar domínios com UCI e dnsmasq
		wl_list="$(python3 -c "
import re
try:
    with open('/etc/adguardhome/adguardhome.yaml', 'r', encoding='utf-8') as f:
        c = f.read()
    wl = []
    for l in c.splitlines():
        wm = re.search(r'''^-\s*['\"]?@@\|\|([a-z0-9.-]+)\^?(?:[$]important)?['\"]?\s*$''', l.strip(), re.I)
        if wm and wm.group(1).lower() not in wl:
            wl.append(wm.group(1).lower())
    print(','.join(wl))
except Exception:
    pass
")"
		if [ -n "$wl_list" ]; then
			adblock_apply_rules "__KEEP_EXISTING__" "$wl_list"
		fi

		chown -R adguardhome:adguardhome /etc/adguardhome 2>/dev/null || true
		if pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(uci -q get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
			/etc/init.d/adguardhome reload >/dev/null 2>&1 || /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
		fi
		/etc/init.d/dnsmasq reload >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
		return 0
	fi

	# Fallback nativo POSIX ash para modo Cloud DNS ou roteadores sem Python/AdGuard (16MB Flash)
	OFFICIAL_WHITELIST="apple.com itunes.com itunes-apple.com mzstatic.com aaplimg.com icloud.com apple-dns.net cdn-apple.com swcdn.apple.com updates.cdn-apple.com time-ios.apple.com time.apple.com play.google.com android.clients.google.com gvt1.com gstatic.com googleapis.com deviceintegritytokens.googleapis.com fcm.googleapis.com github.com githubassets.com githubusercontent.com github.io githubstatus.com edgekey.net akamaiedge.net fastly.net jsdelivr.net whatsapp.com whatsapp.net cdn.whatsapp.net fbcdn.net gov.br acesso.gov.br serpro.gov.br dataprev.gov.br receita.fazenda.gov.br fazenda.gov.br conectividade.caixa.gov.br caixa.gov.br bb.com.br itau.com.br bradesco.com.br santander.com.br nubank.com.br inter.co bancointer.com.br c6bank.com.br mercadopago.com.br pagseguro.uol.com.br picpay.com globo.com globoplay.com.br mercadolivre.com.br ifood.com.br clarotvmais.com.br claro.com.br clarobrasil.mobi clarosa.us-5.evergage.com cdn.evergage.com vivo.com.br meuvivo.com.br tim.com.br meutim.com.br steamcommunity.com steampowered.com epicgames.com netflix.com nflxvideo.net accounts.nintendo.com plex.tv roborock.com amazon.com amazonalexa.com alexa.amazon.com a2z.com devices.a2z.com amazon.dev aws.dev apl-alexa.com d3p8zr0ffa9t17.cloudfront.net amazonaws.com s3.amazonaws.com media-amazon.com m.media-amazon.com avs-alexa-na.amazon.com avs-alexa-eu.amazon.com avs-alexa-fe.amazon.com ntp-g7g.amazon.com alexa-hybrid-interaction-log-config-prod-na.s3.amazonaws.com device-metrics-us.amazon.com device-metrics-us-2.amazon.com samsungcloudsolution.com samsungcloudsolution.net samsungqbe.com lgtvcommon.com lgtvsdp.com lgappstv.com roku.com"

	cur_wl="$(uci -q get equipe_perf.settings.custom_whitelist || true)"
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

sync_dns_intercept() {
	local enabled="${1:-1}"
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
		uci -q delete firewall.dns_intercept_udp
		uci -q delete firewall.dns_intercept_tcp
		uci -q delete firewall.dns_intercept_v6_reject
		uci -q delete firewall.ark_dot_reject
	fi
	uci commit firewall
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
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
	local dns_intercept cache_bytes yaml cur_zt_http new_zt_http cfg_dir http_bind_ip root_pfx
	local protection_bool parental_bool safesearch_bool zt_access_val dns_intercept_val agh_init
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
	case "$parental" in 1|true) parental_bool="true" ;; *) parental_bool="false" ;; esac
	case "$safesearch" in 1|true) safesearch_bool="true" ;; *) safesearch_bool="false" ;; esac
	case "$zt_access" in 0|false) zt_access_val="0" ;; *) zt_access_val="1" ;; esac
	case "$dns_intercept" in 0|false) dns_intercept_val="0" ;; *) dns_intercept_val="1" ;; esac

	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set "equipe_perf.settings.dns_intercept=$dns_intercept_val"
	uci commit equipe_perf
	sync_dns_intercept "$dns_intercept_val"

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
		cache_bytes=$((cache_mb * 1048576))
		http_bind_ip="$(_adblock_http_bind_ip)"
		if [ -f "$yaml" ]; then
			(
				umask 077
				cp -f "$yaml" "${yaml}.bak" 2>/dev/null || true
				awk \
					-v cbytes="$cache_bytes" \
					-v prot="$protection_bool" \
					-v par="$parental_bool" \
					-v ss="$safesearch_bool" \
					-v bind_addr="${http_bind_ip}:${web_port}" '
				/^[^[:space:]#][^:]*:/ {
					sec = $1
					sub(/:.*/, "", sec)
					in_ss = 0
					if (sec == "filtering") flt_line = nr + 1
				}
				sec == "http" && /^  address:[[:space:]]*/ {
					lines[++nr] = "  address: " bind_addr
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
				/^  cache_size:[[:space:]]*/ { lines[++nr] = "  cache_size: " cbytes; next }
				/^  safebrowsing_cache_size:[[:space:]]*/ { lines[++nr] = "  safebrowsing_cache_size: " cbytes; next }
				/^  safesearch_cache_size:[[:space:]]*/ { lines[++nr] = "  safesearch_cache_size: " cbytes; next }
				/^  parental_cache_size:[[:space:]]*/ { lines[++nr] = "  parental_cache_size: " cbytes; next }
				/^  safebrowsing_enabled:[[:space:]]*/ { lines[++nr] = "  safebrowsing_enabled: " prot; next }
				/^  parental_enabled:[[:space:]]*/ { lines[++nr] = "  parental_enabled: " par; next }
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
				/^  safe_search:/ { in_ss = 1; lines[++nr] = $0; next }
				in_ss && /^    enabled:/ { lines[++nr] = "    enabled: " ss; in_ss = 0; next }
				{ lines[++nr] = $0 }
				END {
					for (i = 1; i <= nr; i++) {
						print lines[i]
						if (saw_dns_fe && !has_flt_fe && i == flt_line) {
							print "  filtering_enabled: true"
						}
					}
					if (saw_dns_fe && !has_flt_fe && flt_line == 0) {
						print "filtering:"
						print "  filtering_enabled: true"
					}
				}
				' "$yaml" > "${yaml}.tmp" && mv -f "${yaml}.tmp" "$yaml"
			)
			[ -z "$root_pfx" ] && chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
			chmod 600 "$yaml" 2>/dev/null || true

			if [ -z "$root_pfx" ] && [ -x /usr/bin/AdGuardHome ]; then
				if ! (/usr/bin/AdGuardHome --config "$yaml" --check-config >/dev/null 2>&1 || /usr/bin/AdGuardHome --check-config -c "$yaml" >/dev/null 2>&1); then
					logger -t ark-adguard "Configuracao YAML do AdGuard Home corrompida. Revertendo backup de seguranca."
					cp -f "${yaml}.bak" "$yaml" 2>/dev/null || true
				fi
			fi
			[ -z "$root_pfx" ] && chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
			chmod 600 "$yaml" 2>/dev/null || true
			rm -f "${yaml}.bak" 2>/dev/null || true
			sync_adguard_ipv6
			chmod 600 "$yaml" 2>/dev/null || true

			# Gerenciamento de Firewall ZeroTier para porta do AdGuard
			cur_zt_http="$(uci -q get firewall.zt_http.dest_port || echo '80 443')"
			new_zt_http="$(printf '%s' "$cur_zt_http" | sed -E 's/\b(3000|[0-9]{4,5})\b//g' | tr -s ' ' | sed 's/^ //;s/ $//')"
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
			else
				uci -q set firewall.zt_adguard=rule
				uci -q set firewall.zt_adguard.name='Allow-ZeroTier-AdGuard'
				uci -q set firewall.zt_adguard.enabled='0'
			fi
			uci commit firewall
			[ -x "${root_pfx}/etc/init.d/firewall" ] && "${root_pfx}/etc/init.d/firewall" reload >/dev/null 2>&1 || true

			if pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -f 'adguardhome' >/dev/null 2>&1 || grep -qi ':14D7 ' "${root_pfx}/proc/net/tcp" "${root_pfx}/proc/net/udp" 2>/dev/null; then
				command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" || true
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

		# Troca Local -> Cloud: para/desabilita AdGuard Home e alterna flags de estado antes de atualizar dnsmasq
		agh_init="${root_pfx}/etc/init.d/adguardhome"
		if [ -x "$agh_init" ]; then
			"$agh_init" stop >/dev/null 2>&1 || true
			"$agh_init" disable >/dev/null 2>&1 || true
		fi
		if [ -z "$root_pfx" ]; then
			ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
		fi

		uci -q set equipe_perf.settings=performance
		uci -q set equipe_perf.settings.adblock_cloud='1'
		uci -q set equipe_perf.settings.adblock_enabled='1'
		uci -q set equipe_perf.settings.adguard_enabled='0'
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
		esac
	fi
	[ "$custom_blacklist" = "__CLEAR__" ] && custom_blacklist=""
	[ "$custom_whitelist" = "__CLEAR__" ] && custom_whitelist=""

	case "$web_port" in ''|*[!0-9]*) web_port=3000 ;; esac
	case "$web_port" in 22|53|80|443|5335|5353) web_port=3000 ;; esac
	[ "$web_port" -lt 80 ] && web_port=3000
	[ "$web_port" -gt 65535 ] && web_port=3000

	mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' "${root_pfx}/proc/meminfo" 2>/dev/null || awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
	overlay_free_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb="$(df -k / 2>/dev/null | awk 'NR==2{print $4}')"
	[ -n "$overlay_free_kb" ] || overlay_free_kb=0

	if [ "$chosen_mode" = "auto" ]; then
		if [ "$mem_total_kb" -ge 300000 ] && [ "$overlay_free_kb" -ge 15000 ]; then
			chosen_mode="local"
		else
			chosen_mode="cloud"
		fi
	fi

	# Salva configuracao previa de DNS e All-Servers se ainda nao salva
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
	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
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

	if [ "$chosen_mode" = "local" ]; then
		if [ ! -x "${root_pfx}/usr/bin/AdGuardHome" ] && [ ! -x "${root_pfx}/usr/bin/adguardhome" ]; then
			if [ -z "$root_pfx" ]; then
				if command -v apk >/dev/null 2>&1; then
					apk add adguardhome >/dev/null 2>&1 || true
				elif command -v opkg >/dev/null 2>&1; then
					opkg update >/dev/null 2>&1 || true
					opkg install adguardhome >/dev/null 2>&1 || true
				fi
			fi
		fi

		# Circuito de proteção: se o binário não existe, aborta sem quebrar DNS
		if [ ! -x "${root_pfx}/usr/bin/AdGuardHome" ] && [ ! -x "${root_pfx}/usr/bin/adguardhome" ]; then
			logger -t ark-adguard "Circuit Breaker: Binario do AdGuard Home nao encontrado. Abortando ativacao para evitar queda de DNS."
			adblock_disable >/dev/null 2>&1 || true
			echo 'Erro: AdGuard Home nao pode ser instalado. O pacote nao esta disponivel nos repositorios. O DNS padrao foi mantido.' >&2
			return 1
		fi

		# Sincroniza UCI adguardhome.config.config (OpenWrt 24.10 usa /etc/adguardhome.yaml por padrao; 25.12 usa /etc/adguardhome/adguardhome.yaml)
		mkdir -p "$cfg_dir"
		[ -f "$cfg_dir/adguardhome" ] || touch "$cfg_dir/adguardhome"
		uci -q get adguardhome.config >/dev/null 2>&1 || uci -q set adguardhome.config=adguardhome
		uci -q set adguardhome.config.config='/etc/adguardhome/adguardhome.yaml'
		uci commit adguardhome 2>/dev/null || true

		# Garante arquivo de configuracao inicial com porta 5335 e painel restrito a LAN/loopback (nunca 0.0.0.0 aberto na WAN)
		agh_dir="${root_pfx}/etc/adguardhome"
		agh_var_dir="${root_pfx}/var/lib/adguardhome"
		agh_yaml="${agh_dir}/adguardhome.yaml"
		agh_init="${root_pfx}/etc/init.d/adguardhome"
		http_bind_ip="$(_adblock_http_bind_ip)"

		mkdir -p "$agh_dir" "$agh_var_dir"
		if [ ! -f "$agh_yaml" ]; then
			(
				umask 077
				cat <<EOF > "$agh_yaml"
schema_version: 29
http:
  address: ${http_bind_ip}:${web_port}
users: []
dns:
  bind_hosts:
    - 127.0.0.1
  port: 5335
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
  cache_size: 67108864
  cache_ttl_min: 0
  cache_ttl_max: 0
  cache_optimistic: true
filtering:
  filtering_enabled: true
  protection_enabled: true
EOF
			)
			[ -z "$root_pfx" ] && chown -R adguardhome:adguardhome "$agh_dir" "$agh_var_dir" 2>/dev/null || true
			chmod 600 "$agh_yaml" 2>/dev/null || true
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
					if (sec == "filtering") flt_line = nr + 1
				}
				sec == "http" && /^  address:[[:space:]]*0\.0\.0\.0:[0-9]+/ {
					p = $2
					sub(/^0\.0\.0\.0:/, "", p)
					if (p == "") p = wport
					lines[++nr] = "  address: " bind_ip ":" p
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
				/^[[:space:]]*(upstream_dns_file|ipset_file|dnscrypt_config_file):/ {
					lines[++nr] = "  " $1 " \"\""
					next
				}
				{ lines[++nr] = $0 }
				END {
					for (i = 1; i <= nr; i++) {
						print lines[i]
						if (saw_dns_fe && !has_flt_fe && i == flt_line) {
							print "  filtering_enabled: true"
						}
					}
					if (saw_dns_fe && !has_flt_fe && flt_line == 0) {
						print "filtering:"
						print "  filtering_enabled: true"
					}
				}
				' "$agh_yaml" > "${agh_yaml}.tmp" && mv -f "${agh_yaml}.tmp" "$agh_yaml"
			)
			[ -z "$root_pfx" ] && chown -R adguardhome:adguardhome "$agh_dir" "$agh_var_dir" 2>/dev/null || true
			chmod 600 "$agh_yaml" 2>/dev/null || true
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
				   nc -z 127.0.0.1 5335 >/dev/null 2>&1; then
					agh_ready=1
					break
				fi
			fi
			sleep 1
		done

		if [ "$agh_ready" = "0" ]; then
			logger -t ark-adguard "Circuit Breaker: AdGuard Home nao respondeu na porta 5335. Cancelando redirecionamento de DNS."
			adblock_disable >/dev/null 2>&1 || true
			echo 'Erro: AdGuard Home falhou ao iniciar na porta 5335. O DNS padrao foi mantido para evitar queda de conexao.' >&2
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

		_ADBLOCK_FROM_ENABLE=1 adblock_configure local "$cache_mb" "$protection" "$parental" "$safesearch" "$provider" "$cloud_cache" "$web_port" "$zt_access" "$custom_blacklist" "$nextdns_id" "$custom_whitelist" "$dns_intercept" >/dev/null 2>&1 || true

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

adblock_restore_dns() {
	local target_servers clean_restore_servers s clean_s target_allservers target_dhcp_fallback lan_ip old_addrs a target_noresolv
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
	uci -q delete dhcp.@dnsmasq[0].server
	if [ "$_restore_doh" = "1" ] && [ "$_restore_sqm" = "0" ] && command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "turbo" "$clean_restore_servers"; then
		uci -q set dhcp.@dnsmasq[0].allservers='1'
	else
		command -v ark_sync_doh_proxy >/dev/null 2>&1 && ark_sync_doh_proxy "disable" >/dev/null 2>&1 || true
		for s in $clean_restore_servers; do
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
	local root_pfx="${ARK_ROOT:-}" cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
	mkdir -p "$cfg_dir"
	[ -f "$cfg_dir/equipe_perf" ] || touch "$cfg_dir/equipe_perf"
	uci -q set equipe_perf.settings=performance
	uci -q set equipe_perf.settings.adblock_enabled='0'
	uci -q set equipe_perf.settings.adguard_enabled='0'
	uci commit equipe_perf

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
	rm -f "${root_pfx}"/etc/rc.d/*adguardhome* 2>/dev/null || true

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
	echo ok
}

adblock_uninstall() {
	# 1. Encerrar processos, desabilitar servico e remover do procd
	killall -9 AdGuardHome 2>/dev/null || true
	killall -9 adguardhome 2>/dev/null || true
	pkill -9 -f 'AdGuardHome' 2>/dev/null || true
	pkill -9 -f 'adguardhome' 2>/dev/null || true
	ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true

	if [ -x /etc/init.d/adguardhome ]; then
		/etc/init.d/adguardhome stop >/dev/null 2>&1 || true
		/etc/init.d/adguardhome disable >/dev/null 2>&1 || true
	fi
	rm -f /etc/rc.d/*adguardhome* 2>/dev/null || true

	# 2. Desinstalar pacote se instalado via gerenciador (apk/opkg)
	if command -v apk >/dev/null 2>&1; then
		apk del adguardhome >/dev/null 2>&1 || true
	elif command -v opkg >/dev/null 2>&1; then
		opkg remove adguardhome --force-removal-of-dependent-packages >/dev/null 2>&1 || true
	fi

	# 3. Remover binarios e estruturas de dados residuais em Flash e RAM
	rm -f /usr/bin/AdGuardHome /usr/bin/adguardhome
	rm -f /etc/init.d/adguardhome
	rm -f /etc/config/adguardhome
	rm -rf /etc/adguardhome /var/lib/adguardhome /tmp/adguardhome /tmp/lib/adguardhome /var/run/adguardhome* /etc/adguardhome.yaml*

	# 4. Restaurar DNS consultando a configuracao salva do usuario
	adblock_restore_dns

	# 5. Limpar chaves residuais do AdGuard em equipe_perf e arquivo 0600
	rm -f "$(_adblock_pass_file)" 2>/dev/null || true
	if [ -f /etc/config/equipe_perf ]; then
		uci -q delete equipe_perf.settings.adguard_pass
		uci -q delete equipe_perf.settings.custom_blacklist
		uci -q delete equipe_perf.settings.custom_whitelist
		uci commit equipe_perf
	fi

	# 6. Limpar regra de firewall ZeroTier para AdGuard
	uci -q delete firewall.zt_adguard
	uci commit firewall

	# 7. Reiniciar servicos de rede e limpar caches do LuCI em segundo plano
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
	(
		sleep 2
		rm -f /tmp/luci-indexcache
		rm -rf /tmp/luci-modulecache/*
		[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
		[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart
	) >/dev/null 2>&1 &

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
	local user_pass stored_pass pass web_port raw_port raw_addr agh_api_host agh_yaml has_users esc_pass json_body body_len resp token
	user_pass="$1"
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

	has_users=1
	if [ -f "$agh_yaml" ]; then
		if grep -q '^users:[[:space:]]*\[\]' "$agh_yaml" 2>/dev/null; then
			has_users=0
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

	resp="$(printf "POST /control/login HTTP/1.1\r\nHost: %s:%s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" \
		"$agh_api_host" "$web_port" "$body_len" "$json_body" | nc "$agh_api_host" "$web_port" 2>/dev/null)"

	token="$(printf '%s' "$resp" | awk -F"agh_session=" '/agh_session=/ {split($2, a, ";"); print a[1]; exit}' | tr -d '\r\n ')"

	if [ -n "$token" ]; then
		if [ -n "$user_pass" ]; then
			_adblock_write_pass "$user_pass"
		fi
		printf '{"status":"ok","token":"%s"}\n' "$(json_escape "$token")"
		return 0
	fi

	if printf '%s' "$resp" | grep -Eq 'HTTP/1\.[01] 403'; then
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
