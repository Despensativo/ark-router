#!/bin/sh
# /usr/lib/ark/common.sh - ARK Router Common Runtime & Environment Helper
# Compatible with BusyBox /bin/ash, OpenWrt 19.07-25.12, and sandbox test harnesses.

[ -z "${_ARK_COMMON_SH_LOADED:-}" ] || return 0
_ARK_COMMON_SH_LOADED=1

ARK_ROUTER_VERSION="2.2.48"
ARK_UPDATE_REPO_DEFAULT="Despensativo/ark-router"
ARK_ROOT="${ARK_ROOT:-}"

# Resolução de caminho de bibliotecas:
# Permite rodar nativamente em /usr/lib/ark ou em sandboxes/testes locais
if [ -z "${ARK_LIB_DIR:-}" ]; then
	if [ -n "$ARK_ROOT" ] && [ -d "${ARK_ROOT}/usr/lib/ark" ]; then ARK_LIB_DIR="${ARK_ROOT}/usr/lib/ark"
	elif [ -d "/usr/lib/ark" ]; then ARK_LIB_DIR="/usr/lib/ark"
	else
		_script_dir="$(dirname "$0")"
		[ -d "${_script_dir}/../lib/ark" ] && ARK_LIB_DIR="${_script_dir}/../lib/ark" || ARK_LIB_DIR="/usr/lib/ark"
		unset _script_dir
	fi
fi

# Boolean formatting helpers
bool() { case "${1:-}" in 1|true|yes|on) printf true ;; *) printf false ;; esac; }
ez_bool() { case "$1" in 1|true|yes|on|enabled) echo 1 ;; *) echo 0 ;; esac; }

_ARK_JSON_CR=$(printf '\r')
_ARK_JSON_LF='
'
_ARK_JSON_TAB='	'

json_escape() {
	case "$1" in
		*[\"\\$_ARK_JSON_CR$_ARK_JSON_LF$_ARK_JSON_TAB]*)
			printf '%s' "$1" | awk 'BEGIN{ORS=""}{if(NR>1)printf "%s","\\n";len=length($0);for(i=1;i<=len;i++){c=substr($0,i,1);if(c=="\"")printf "%s","\\\"";else if(c=="\\")printf "%s","\\\\";else if(c=="\r")printf "%s","\\r";else if(c=="\t")printf "%s","\\t";else printf "%s",c}}'
			;;
		*)
			printf '%s' "$1"
			;;
	esac
}

json_bool_value() {
	[ "$1" = 1 ] || [ "$1" = true ] || [ "$1" = yes ] || [ "$1" = on ] && printf true || printf false
}

# Platform and OS Detection
ark_has_apk() {
	command -v apk >/dev/null 2>&1
}

ark_has_opkg() {
	command -v opkg >/dev/null 2>&1
}

_ark_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then uci -q -c "${ARK_ROOT}/etc/config" "$@"; else uci -q "$@"; fi
}

_ark_file_mtime() {
	local m=""
	[ -e "$1" ] || return 1
	m="$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || date -r "$1" +%s 2>/dev/null || true)"
	case "$m" in ''|*[!0-9]*) return 1 ;; esac
	printf '%s' "$m"
}

ark_current_pid() {
	local _out_var="${1:-}" _self="" _ppid="" _line="" _after=""
	if [ -r /proc/self/stat ]; then
		_line=""
		IFS= read -r _line < /proc/self/stat 2>/dev/null || true
		_self="${_line%% *}"; _after="${_line##*) }"; _after="${_after#* }"; _ppid="${_after%% *}"
	else
		_self="$(exec sh -c 'printf %s "$PPID"' 2>/dev/null || printf '%s' "$$")"
		[ -z "$_out_var" ] && [ "$_self" != "$$" ] && _ppid="$(ps -o ppid= -p "$_self" 2>/dev/null | tr -d ' \t\r\n' || true)"
	fi
	case "$_self" in ''|*[!0-9]*) _self="$$" ;; esac
	case "$_ppid" in ''|*[!0-9]*) _ppid="" ;; esac
	if [ -n "$_out_var" ]; then
		case "$_out_var" in [A-Za-z_]*) eval "$_out_var=\"\$_self\""; return 0 ;; esac
	fi
	if [ "$_self" != "$$" ] && [ -n "$_ppid" ] && { [ -p /proc/self/fd/1 ] || [ -p /dev/fd/1 ]; }; then
		printf '%s' "$_ppid"
	else
		printf '%s' "$_self"
	fi
}

ark_doctor_lock_dir() {
	if [ -n "${ARK_LOCK_DIR:-}" ]; then printf '%s' "$ARK_LOCK_DIR"
	elif [ -d "${ARK_ROOT}/var/lock" ]; then printf '%s' "${ARK_ROOT}/var/lock"
	else printf '%s' "${ARK_ROOT}/tmp"; fi
}

ark_adguard_config_path() {
	local root_prefix="${ARK_ROOT:-}" cfg=""
	cfg="$(_ark_uci get adguardhome.config.config 2>/dev/null || _ark_uci get adguardhome.config.config_file 2>/dev/null || true)"
	if [ -n "$cfg" ]; then
		if [ -n "$root_prefix" ]; then
			case "$cfg" in
				"${root_prefix}"*) printf '%s' "$cfg" ;;
				/*) printf '%s' "${root_prefix}${cfg}" ;;
				*) printf '%s' "${root_prefix}/${cfg}" ;;
			esac
		else printf '%s' "$cfg"; fi
		return 0
	fi
	if [ -f "${root_prefix}/etc/adguardhome/adguardhome.yaml" ]; then printf '%s' "${root_prefix}/etc/adguardhome/adguardhome.yaml"
	elif [ -f "${root_prefix}/etc/adguardhome.yaml" ]; then printf '%s' "${root_prefix}/etc/adguardhome.yaml"
	else printf '%s' "${root_prefix}/etc/adguardhome/adguardhome.yaml"; fi
}

ark_is_legacy_owrt() {
	local root_prefix="${ARK_ROOT:-}" rel=""
	if [ -r "${root_prefix}/etc/openwrt_release" ]; then
		rel="$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" "${root_prefix}/etc/openwrt_release" 2>/dev/null | head -n 1)"
		case "$rel" in 18.*|19.*) return 0 ;; 2[1-9].*|3[0-9].*) return 1 ;; esac
	fi
	[ -f "${root_prefix}/etc/config/network" ] && grep -q "^config device" "${root_prefix}/etc/config/network" 2>/dev/null && return 1
	command -v is_fw3 >/dev/null 2>&1 && is_fw3 && return 0
	return 1
}

# Detecta se o roteador utiliza o driver proprietário Qualcomm QSDK (qcawificfg80211 / qca-hostapd-11be, ex: Acer Predator Connect T7)
ark_has_qca_wifi() {
	local root_p="${ARK_ROOT:-}"
	grep -q "qcawificfg80211" "${root_p}/etc/config/wireless" 2>/dev/null || \
	uci -q ${root_p:+-c "$root_p/etc/config"} show wireless 2>/dev/null | grep -q "qcawificfg80211" || \
	[ -x "${root_p}/usr/sbin/cfg80211tool" ] || \
	{ [ -z "$root_p" ] && command -v cfg80211tool >/dev/null 2>&1; }
}

# Detecta especificamente o Acer Predator Connect T7 (IPQ5332 + QCN9224, QSDK SPF-12.2)
ark_is_predator_t7() {
	local root_p="${ARK_ROOT:-}"
	if grep -qiE 'predator[- ]connect[- ]t7|predator.*t7' \
		"${root_p}/tmp/sysinfo/model" "${root_p}/tmp/sysinfo/board_name" "${root_p}/tmp/model" 2>/dev/null; then
		return 0
	fi
	if [ -f "${root_p}/etc/version" ] && grep -q '^T7_' "${root_p}/etc/version" 2>/dev/null; then
		return 0
	fi
	return 1
}

# Detecta se o driver Qualcomm QCA ainda está na janela crítica de coldboot (insmod wifi_3_0 / probe lock, DNR-03).
# Evita chamadas iw/iwinfo/cfg80211tool/wifi reload que causam deadlock State D + watchdog reset de 30s no IPQ5332.
ark_qca_coldboot_busy() {
	local root_p="${ARK_ROOT:-}" up_sec=""
	ark_has_qca_wifi || return 1
	[ "${ARK_TEST_QCA_COLDBOOT_BUSY:-0}" = "1" ] && return 0
	[ -f "${root_p}/tmp/ark-qca-coldboot.lock" ] && return 0
	if [ -z "$root_p" ]; then
		if ps -w 2>/dev/null | grep -Eq '[i]nsmod.*(wifi_3_0|qca_ol|qca_da|ath_pktlog)'; then
			return 0
		fi
		if [ -r /proc/uptime ]; then
			up_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null || true)"
			if [ -n "$up_sec" ] && [ "$up_sec" -lt 95 ] 2>/dev/null; then
				return 0
			fi
		fi
	elif [ -r "${root_p}/proc/uptime" ]; then
		up_sec="$(awk '{print int($1)}' "${root_p}/proc/uptime" 2>/dev/null || true)"
		if [ -n "$up_sec" ] && [ "$up_sec" -lt 95 ] 2>/dev/null; then
			return 0
		fi
	fi
	return 1
}

# Detecta se o binário hostapd/wpad em execução suporta 802.11v WNM (bss_transition)
# No OpenWrt, imagens geradas com wpad-basic / hostapd-basic não compilam CONFIG_WNM e quebram se bss_transition for configurado.
# No Qualcomm QSDK (qcawificfg80211), o qca-hostapd-11be já vem compilado nativamente com OpenSSL e 802.11k/v/RNR/FILS completos.
ark_hostapd_has_wnm() {
	local root_p="${ARK_ROOT:-}"
	ark_has_qca_wifi && return 0
	if [ -f "${root_p}/lib/apk/db/installed" ]; then
		grep -E '^P:(wpad|hostapd)' "${root_p}/lib/apk/db/installed" 2>/dev/null | grep -Eq 'basic|mini' && return 1
		return 0
	fi
	if [ -f "${root_p}/usr/lib/opkg/status" ]; then
		grep -E '^Package:[[:space:]]*(wpad|hostapd)' "${root_p}/usr/lib/opkg/status" 2>/dev/null | grep -Eq 'basic|mini' && return 1
		return 0
	fi
	[ -n "$root_p" ] && return 0
	if ark_has_apk; then
		apk list -I 2>/dev/null | grep -E '^(wpad|hostapd)' | grep -Eq 'basic|mini' && return 1
	elif ark_has_opkg; then
		opkg list-installed 2>/dev/null | grep -E '^(wpad|hostapd)' | grep -Eq 'basic|mini' && return 1
	fi
	return 0
}

# Detecta se o roteador roda drivers e daemons proprietários Qualcomm QSDK / Wi-Fi SON (qcawificfg80211 / IPQ5332 / Predator T7)
# Nesses ambientes, o qca-hostapd não expõe objetos no ubus (usa /var/run/hostapd-wifiX + cfg80211tool) e o steering ocorre em silício (RNR Co-located + FILS + 802.11k/v ou hyd/PPE); usteer deve ser estritamente bloqueado
ark_has_qualcomm_son() {
	ark_has_qca_wifi || \
	lsmod 2>/dev/null | grep -qE 'hyfi_bridging|qca_mcs|qca_ssdk' || \
	[ -d /sys/module/hyfi_bridging ] || \
	pgrep -x hyd >/dev/null 2>&1 || \
	[ -x /etc/init.d/hyd ]
}

ark_ensure_working_distfeeds() {
	local root_p="${ARK_ROOT:-}" distfeeds status_file info_dir krel pkg_arch is_qsdk_armv7=0
	distfeeds="${root_p}/etc/opkg/distfeeds.conf"
	status_file="${root_p}/usr/lib/opkg/status"
	info_dir="${root_p}/usr/lib/opkg/info"
	if [ -f "$distfeeds" ]; then
		if grep -q "19.07-SNAPSHOT" "$distfeeds" 2>/dev/null; then
			case "$(uname -m 2>/dev/null || true)" in
				armv7*) is_qsdk_armv7=1 ;;
				*) grep -q "arm_cortex-a7_neon-vfpv4" "$distfeeds" "$status_file" 2>/dev/null && is_qsdk_armv7=1 ;;
			esac
			if [ "$is_qsdk_armv7" = "1" ]; then
				[ -f "${distfeeds}.orig" ] || cp "$distfeeds" "${distfeeds}.orig" 2>/dev/null || true
				# Protecao ABI QSDK: mantem openwrt_base (Linux 4.14) desativado para impedir que opkg
				# sobrescreva bibliotecas/daemons patchados pela Qualcomm (libubox, libuci, wpad, uhttpd, procd).
				cat << 'EOF' > "$distfeeds"
# QSDK ABI protection: openwrt_base (19.07.10 / Linux 4.14) disabled to protect vendor core libs/daemons
# src/gz openwrt_base http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/base
src/gz openwrt_packages http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/packages
src/gz openwrt_luci http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/luci
src/gz openwrt_routing http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/routing
src/gz openwrt_telephony http://archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4/telephony
EOF
			fi
		fi
		# OpenWrt EOL 19.07.x moved from downloads.openwrt.org (HTTP 503) to archive.openwrt.org (HTTP 200)
		if grep -q "downloads\.openwrt\.org/releases/19\.07\." "$distfeeds" 2>/dev/null; then
			[ -f "${distfeeds}.orig" ] || cp "$distfeeds" "${distfeeds}.orig" 2>/dev/null || true
			sed 's|downloads\.openwrt\.org/releases/19\.07\.|archive.openwrt.org/releases/19.07.|g' "$distfeeds" > "${distfeeds}.tmp" 2>/dev/null && mv -f "${distfeeds}.tmp" "$distfeeds" 2>/dev/null || rm -f "${distfeeds}.tmp" 2>/dev/null || true
		fi
	fi
	# Compatibility stub: when kernel has built-in or pre-installed sch_cake.ko (e.g. Acer T7 with kernel 5.4 on 19.07 base)
	krel="$(uname -r 2>/dev/null || true)"
	if [ -n "$krel" ] && [ -f "${root_p}/lib/modules/${krel}/sch_cake.ko" ] && [ -f "$status_file" ]; then
		if ! grep -q "^Package: kmod-sched-cake$" "$status_file" 2>/dev/null; then
			pkg_arch="$(awk '/^Architecture: / && $2 != "all" {print $2; exit}' "$status_file" 2>/dev/null || true)"
			[ -n "$pkg_arch" ] || pkg_arch="arm_cortex-a7_neon-vfpv4"
			cat << EOF >> "$status_file"

Package: kmod-sched-cake
Version: ${krel}-1
Depends: kmod-sched
Status: install user installed
Architecture: ${pkg_arch}
Installed-Time: 1741683461
EOF
			mkdir -p "$info_dir" 2>/dev/null || true
			touch "${info_dir}/kmod-sched-cake.list" 2>/dev/null || true
		fi
	fi
}

ark_has_fw4() {
	command -v fw4 >/dev/null 2>&1 || [ -x "${ARK_ROOT}/sbin/fw4" ] || [ -x "/sbin/fw4" ]
}

ark_has_nftables() {
	command -v nft >/dev/null 2>&1 || [ -x "${ARK_ROOT}/usr/sbin/nft" ] || [ -x "/usr/sbin/nft" ]
}

ark_firewall_engine() {
	if ark_has_fw4 || { ark_has_nftables && nft list table inet fw4 >/dev/null 2>&1; }; then
		printf 'fw4'
	else
		printf 'fw3'
	fi
}

is_fw4() {
	[ "$(ark_firewall_engine)" = "fw4" ]
}

is_fw3() {
	[ "$(ark_firewall_engine)" = "fw3" ]
}

is_swconfig() {
	command -v swconfig >/dev/null 2>&1 && swconfig dev switch0 show >/dev/null 2>&1
}

ark_cpu_cores() {
	local cores
	if [ -r "${ARK_ROOT:-}/proc/cpuinfo" ]; then
		cores="$(grep -c '^processor' "${ARK_ROOT:-}/proc/cpuinfo" 2>/dev/null || echo 1)"
	else
		cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	fi
	[ "$cores" -ge 1 ] 2>/dev/null || cores=1
	printf '%s' "$cores"
}

ark_has_native_hw_queues() {
	local rx_q rp dt_comp dist_target q_cnt
	rp="${ARK_ROOT:-}"
	if [ -r "${rp}/proc/interrupts" ] && grep -Eq 'edma_rxdesc|wlan_grp_dp|qca-nss|mtk_soc_eth|mtk-wed|qdma|mvneta|mvpp2|dpaa|runner' "${rp}/proc/interrupts" 2>/dev/null; then
		return 0
	fi
	if [ -d "${rp}/proc/device-tree" ]; then
		dt_comp="$(cat "${rp}/proc/device-tree/compatible" 2>/dev/null | tr '\0' ' ' || true)"
		case "$dt_comp" in
			*qcom,ipq*|*qcom,nss*|*qcom,appe*|*qcom,edma*|*mediatek,mt798*|*mediatek,mt79*|*mediatek,mt7622*|*mediatek,mt7623*|*mediatek,filogic*|*marvell,armada*|*fsl,ls*|*fsl,dpaa*|*brcm,bcm49*|*cavium,octeon*) return 0 ;;
		esac
	fi
	dist_target="$(grep 'DISTRIB_TARGET' "${rp}/etc/openwrt_release" 2>/dev/null | cut -d"'" -f2 || true)"
	[ -n "$dist_target" ] || [ -n "$rp" ] || dist_target="$(ubus call system board 2>/dev/null | grep -o '"target":"[^"]*"' | cut -d'"' -f4 || true)"
	case "$dist_target" in
		mediatek/filogic*|mediatek/mt7622*|mediatek/mt7623*|ipq*|qualcommax*|qca*|mvebu*|layerscape*|qoriq*|bcm4908*|octeon*|realtek/rtl93*) return 0 ;;
	esac
	q_cnt=0
	for rx_q in "${rp}"/sys/class/net/*/queues/rx-1; do
		[ -d "$rx_q" ] && q_cnt=$((q_cnt + 1))
	done
	[ "$q_cnt" -gt 0 ] && [ "$(ark_cpu_cores)" -gt 1 ] && return 0
	return 1
}

ark_is_hub_mode() {
	local role="$(uci -q get equipe_dashboard.general.role || uci -q get equipe_dashboard.mesh.role || true)"
	[ "$role" = "hub" ] && return 0
	local net_mode="$(uci -q get equipe_dashboard.main.network_mode || uci -q get equipe_dashboard.general.network_mode || true)"
	[ "$net_mode" = "hub" ] && return 0
	return 1
}

ark_is_satellite_or_ap() {
	local net_mode role dhcp_ignore lan_gw lan_proto
	net_mode="$(uci -q get equipe_dashboard.main.network_mode || uci -q get equipe_dashboard.general.network_mode || true)"
	case "$net_mode" in ap|hub|satellite|secondary) return 0 ;; esac
	role="$(uci -q get equipe_dashboard.general.role || uci -q get equipe_dashboard.mesh.role || true)"
	case "$role" in
		secondary|satellite|ap|hub) return 0 ;;
		master|primary|gateway) return 1 ;;
	esac
	[ "$net_mode" = "router" ] && return 1
	dhcp_ignore="$(uci -q get dhcp.lan.ignore || echo 0)"
	lan_gw="$(uci -q get network.lan.gateway || true)"
	lan_proto="$(uci -q get network.lan.proto || true)"
	[ "$dhcp_ignore" = "1" ] && { [ -n "$lan_gw" ] || [ "$lan_proto" = "dhcp" ]; } && return 0
	return 1
}

ark_ap_uplink_dev() {
	local cached='' cache_f="${ARK_ROOT:-}/tmp/ark-ap-uplink"
	if [ -f "$cache_f" ]; then
		cached="$(cat "$cache_f" 2>/dev/null)"
		[ -n "$cached" ] && [ -d "/sys/class/net/$cached" ] && { printf '%s' "$cached"; return 0; }
	fi
	local gw_ip gw_mac uplink=''
	gw_ip="$(ip route show default 2>/dev/null | awk '/default/ {print $3}' | head -n 1)"
	[ -n "$gw_ip" ] || gw_ip="$(uci -q get network.lan.gateway)"
	if [ -n "$gw_ip" ]; then
		gw_mac="$(ip neigh show "$gw_ip" 2>/dev/null | awk '{print $5}' | head -n 1)"
		[ -n "$gw_mac" ] || gw_mac="$(grep "$gw_ip " /proc/net/arp 2>/dev/null | awk '{print $4}' | head -n 1)"
		[ -n "$gw_mac" ] && uplink="$(bridge fdb show 2>/dev/null | grep -i "$gw_mac" | awk '{print $3}' | head -n 1)"
	fi
	if [ -z "$uplink" ] || [ ! -d "/sys/class/net/$uplink" ]; then
		local wan_dev="$(uci -q get network.wan.ark_phys_port || uci -q get network.wan.device || echo eth0)"
		[ -n "$wan_dev" ] && [ -d "/sys/class/net/$wan_dev" ] && uplink="$wan_dev" || uplink='br-lan'
	fi
	[ -n "$uplink" ] && printf '%s' "$uplink" > "$cache_f" 2>/dev/null
	printf '%s' "$uplink"
}

ark_language() {
	local lang luci_lang mapped_luci sys_lang accept_lang
	lang="$(uci -q get equipe_dashboard.main.language 2>/dev/null || true)"
	luci_lang="$(uci -q get luci.main.lang 2>/dev/null || true)"
	mapped_luci=""
	case "$luci_lang" in en*) mapped_luci="en" ;; es*) mapped_luci="es" ;; pt*) mapped_luci="pt-br" ;; esac
	if [ -n "$mapped_luci" ]; then
		{ [ -z "$lang" ] || [ "$lang" = "auto" ] || [ "$lang" != "$mapped_luci" ]; } && lang="$mapped_luci"
	elif [ -z "$lang" ] || [ "$lang" = "auto" ]; then
		if [ -n "${HTTP_ACCEPT_LANGUAGE:-}" ]; then
			accept_lang="$(printf '%s' "$HTTP_ACCEPT_LANGUAGE" | awk -F',' '{
				bq=-1; bt="";
				for(i=1;i<=NF;i++){
					s=$i; gsub(/^[[:space:]]+|[[:space:]]+$/,"",s); if(s=="") continue;
					q=1.0; if(match(s,/;[[:space:]]*q=[0-9.]+/)){qs=substr(s,RSTART,RLENGTH); sub(/^;[[:space:]]*q=/,"",qs); q=qs+0.0;}
					sub(/;.*$/,"",s); gsub(/^[[:space:]]+|[[:space:]]+$/,"",s); t=tolower(s);
					if(t!="" && t!="*" && q>bq){bq=q; bt=t;}
				} print bt;
			}' 2>/dev/null || true)"
			case "$accept_lang" in pt*) lang="pt-br" ;; es*) lang="es" ;; "") lang="" ;; *) lang="en" ;; esac
		fi
		if [ -z "$lang" ] || [ "$lang" = "auto" ]; then
			sys_lang="${LANG:-${LC_ALL:-}}"
			case "$sys_lang" in en*) lang="en" ;; es*) lang="es" ;; *) lang="pt-br" ;; esac
		fi
	fi
	printf '%s' "${lang:-pt-br}"
}

# Package and service status queries
installed() {
	local _feat_key="" _sp_ext=""
	case "$1" in
		luci-app-sqm|sqm-scripts) _feat_key="sqm" ;;
		luci-app-mwan3|mwan3) _feat_key="mwan3" ;;
		luci-app-nlbwmon|nlbwmon) _feat_key="nlbwmon" ;;
		luci-app-upnp|miniupnpd*) _feat_key="upnp" ;;
		zerotier) _feat_key="zerotier" ;;
		wireguard|wireguard-tools|luci-proto-wireguard) _feat_key="wireguard" ;;
		irqbalance) _feat_key="irqbalance" ;;
		bridger) _feat_key="bridger" ;;
		speedify|luci-app-speedify) _feat_key="speedify" ;;
		adblock|luci-app-adblock|adguardhome) _feat_key="adblock" ;;
		usteer|luci-app-usteer) _feat_key="usteer" ;;
		htop) _feat_key="htop" ;;
		kmod-zram|zram-swap) _feat_key="zram" ;;
		ksmbd|ksmbd-server) _feat_key="ksmbd" ;;
		wol|etherwake) _feat_key="wol" ;;
		ark-hardware-tune|hardware_tune) _feat_key="hardware_tune" ;;
		ark-firewall-guard|firewall_guard) _feat_key="firewall_guard" ;;
		ark-autowan|autowan) _feat_key="autowan" ;;
		ark-clock-preserver|clock_preserver) _feat_key="clock_preserver" ;;
		ark-safe-shutdown|safe_shutdown) _feat_key="safe_shutdown" ;;
		equipe-traffic-history|history) _feat_key="history" ;;
	esac
	if [ -n "$_feat_key" ] && [ "$(uci -q get "equipe_dashboard.${_feat_key}.user_removed" 2>/dev/null)" = "1" ]; then
		return 1
	fi
	case "$1" in
		ark-hardware-tune|ark-firewall-guard|ark-autowan|ark-clock-preserver|ark-safe-shutdown|equipe-traffic-history)
			([ -f "${ARK_ROOT}/etc/init.d/$1" ] || [ -f "/etc/init.d/$1" ]) && return 0
			return 1
			;;
		luci-app-sqm) ([ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || [ -f /usr/share/luci/menu.d/luci-app-sqm.json ]) && return 0 ;;
		luci-app-mwan3) ([ -f "${ARK_ROOT}/etc/config/mwan3" ] || [ -f /etc/config/mwan3 ] || [ -f /usr/share/luci/menu.d/luci-app-mwan3.json ]) && return 0 ;;
		luci-app-nlbwmon) ([ -f "${ARK_ROOT}/etc/config/nlbwmon" ] || [ -f /etc/config/nlbwmon ] || [ -f /usr/share/luci/menu.d/luci-app-nlbwmon.json ]) && return 0 ;;
		luci-app-upnp) ([ -f "${ARK_ROOT}/etc/config/upnpd" ] || [ -f /etc/config/upnpd ] || [ -f /usr/share/luci/menu.d/luci-app-upnp.json ]) && return 0 ;;
		luci-app-uhttpd) ([ -f "${ARK_ROOT}/usr/share/luci/menu.d/luci-app-uhttpd.json" ] || [ -f /usr/share/luci/menu.d/luci-app-uhttpd.json ]) && return 0 ;;
		zerotier) ([ -x "${ARK_ROOT}/usr/sbin/zerotier-one" ] || [ -f "${ARK_ROOT}/etc/init.d/zerotier" ] || [ -x /usr/sbin/zerotier-one ] || [ -f /etc/init.d/zerotier ]) && return 0 ;;
		wireguard|wireguard-tools) ([ -x "${ARK_ROOT}/usr/bin/wg" ] || [ -x /usr/bin/wg ] || [ -f /lib/netifd/proto/wireguard.sh ]) && return 0 ;;
		irqbalance) ([ -x "${ARK_ROOT}/usr/sbin/irqbalance" ] || [ -f "${ARK_ROOT}/etc/init.d/irqbalance" ] || [ -x /usr/sbin/irqbalance ] || [ -f /etc/init.d/irqbalance ]) && return 0 ;;
		bridger) ([ -x "${ARK_ROOT}/usr/sbin/bridger" ] || [ -f "${ARK_ROOT}/etc/init.d/bridger" ] || [ -x /usr/sbin/bridger ] || [ -f /etc/init.d/bridger ]) && return 0 ;;
		speedify)
			_sp_ext="$(uci -q get equipe_dashboard.speedify.external_target 2>/dev/null || true)"
			([ -x "${ARK_ROOT}/usr/share/speedify/speedify" ] || [ -x /usr/share/speedify/speedify ] || [ -x /usr/bin/speedify ] || [ -x "${ARK_ROOT}/tmp/ark-speedify-root/usr/share/speedify/speedify" ] || [ -x /tmp/ark-speedify-root/usr/share/speedify/speedify ] || { [ -n "$_sp_ext" ] && [ -x "$_sp_ext/ark-router/speedify-root/usr/share/speedify/speedify" ]; }) && return 0 ;;
		luci-app-speedify) ([ -f /usr/share/luci/menu.d/luci-app-speedify.json ] || [ -f /usr/lib/lua/luci/controller/speedify.lua ]) && return 0 ;;
		history) ([ -x "${ARK_ROOT}/usr/sbin/equipe-traffic-history" ] || [ -f "${ARK_ROOT}/etc/init.d/equipe-traffic-history" ] || [ -f "${ARK_ROOT}/tmp/equipe-traffic-history.csv" ] || [ -x /usr/sbin/equipe-traffic-history ] || [ -f /etc/init.d/equipe-traffic-history ]) && return 0 ;;
		custom_qos) (command -v tc >/dev/null 2>&1 || [ -f "${ARK_ROOT}/etc/config/qos_equipe" ] || [ -f /etc/config/qos_equipe ]) && return 0 ;;
		usteer|luci-app-usteer) ([ -x "${ARK_ROOT}/usr/sbin/usteerd" ] || [ -x /sbin/usteerd ] || [ -x /usr/sbin/usteerd ] || [ -f "${ARK_ROOT}/etc/init.d/usteer" ] || [ -f /etc/init.d/usteer ] || [ -f /usr/lib/opkg/info/usteer.control ]) && return 0 ;;
		htop) ([ -x "${ARK_ROOT}/usr/bin/htop" ] || [ -x /usr/bin/htop ] || [ -x /usr/sbin/htop ]) && return 0 ;;
		ksmbd|ksmbd-server) ([ -x "${ARK_ROOT}/etc/init.d/ksmbd" ] || [ -x /etc/init.d/ksmbd ] || [ -x /usr/sbin/ksmbd.mountd ]) && return 0 ;;
		wol|etherwake) ([ -x "${ARK_ROOT}/usr/bin/etherwake" ] || [ -x /usr/bin/etherwake ] || [ -x /usr/sbin/etherwake ] || command -v etherwake >/dev/null 2>&1) && return 0 ;;
		adblock|luci-app-adblock|adguardhome) ([ -x "${ARK_ROOT}/etc/init.d/adblock" ] || [ -f "${ARK_ROOT}/etc/config/adblock" ] || [ -x /etc/init.d/adblock ] || [ -x /usr/bin/AdGuardHome ] || [ -x /etc/init.d/adguardhome ]) && return 0 ;;
	esac
	if ark_has_apk; then
		apk info -e "$1" >/dev/null 2>&1
	elif [ -d /usr/lib/opkg/info ]; then
		[ -f "/usr/lib/opkg/info/$1.control" ] || [ -f "/usr/lib/opkg/info/$1.list" ]
	else
		opkg status "$1" 2>/dev/null | grep -q '^Status:.* installed$'
	fi
}

hidden() {
	[ "$(uci -q get equipe_dashboard.$1.hidden)" = 1 ]
}

_ark_init_status_running() {
	local _init_script="${ARK_ROOT}/etc/init.d/$1" _st=""
	[ -x "$_init_script" ] || return 1
	_st="$("$_init_script" status 2>/dev/null || true)"
	[ -n "$_st" ] || return 1
	printf '%s\n' "$_st" | grep -E -qi 'not[[:space:]]+running|no[[:space:]]+instances|inactive|stopped|dead' && return 1
	printf '%s\n' "$_st" | grep -E -qi '(^|[[:space:]])(running|active)($|[[:space:]])'
}

running() {
	case "$1" in
		mwan3) pgrep -f mwan3rtmon >/dev/null 2>&1 || pgrep -f mwan3track >/dev/null 2>&1 ;;
		history|equipe-traffic-history) pidof equipe-traffic-history >/dev/null 2>&1 || pgrep -f equipe-traffic-history >/dev/null 2>&1 ;;
		upnp) pidof miniupnpd >/dev/null 2>&1 ;;
		usteer) pidof usteerd >/dev/null 2>&1 ;;
		irqbalance) pidof irqbalance >/dev/null 2>&1 ;;
		bridger) pidof bridger >/dev/null 2>&1 || pgrep -x bridger >/dev/null 2>&1 ;;
		nlbwmon) pidof nlbwmon >/dev/null 2>&1 ;;
		ksmbd|ksmbd-server) pidof ksmbd.mountd >/dev/null 2>&1 || pgrep -x ksmbd.mountd >/dev/null 2>&1 || _ark_init_status_running ksmbd ;;
		wol|etherwake) installed wol ;;
		*)
			pidof "$1" >/dev/null 2>&1 || pgrep -x "$1" >/dev/null 2>&1 || _ark_init_status_running "$1"
			;;
	esac
}

ark_is_init_enabled() {
	local svc="$1"
	[ -n "$svc" ] || return 1
	if [ -n "${ARK_ROOT:-}" ]; then
		ls -1 "${ARK_ROOT}/etc/rc.d"/S[0-9][0-9]"${svc}" >/dev/null 2>&1 && return 0
		return 1
	fi
	ls -1 /etc/rc.d/S[0-9][0-9]"${svc}" >/dev/null 2>&1 && return 0
	[ -x "/etc/init.d/${svc}" ] && "/etc/init.d/${svc}" enabled >/dev/null 2>&1 && return 0
	return 1
}

# Limpa atomicamente user_disabled/user_removed ANTES de iniciar serviços pelos cards dedicados,
# impedindo que ark_post_upgrade_hygiene desligue o recurso em CPUs multi-core ou no cron do ark-doctor.
ark_clear_feature_user_disabled() {
	local key="$1"
	[ -n "$key" ] || return 0
	_ark_uci set "equipe_dashboard.${key}=feature" || return 1
	_ark_uci set "equipe_dashboard.${key}.user_disabled=0" || return 1
	_ark_uci set "equipe_dashboard.${key}.enabled=1" || return 1
	_ark_uci delete "equipe_dashboard.${key}.user_removed" 2>/dev/null || true
	_ark_uci commit equipe_dashboard || return 1
	return 0
}

ark_feature_policy_drifted() {
	local key="$1" u_dis u_rem
	u_dis="$(_ark_uci get "equipe_dashboard.${key}.user_disabled" 2>/dev/null || echo 0)"
	u_rem="$(_ark_uci get "equipe_dashboard.${key}.user_removed" 2>/dev/null || echo 0)"
	[ "$u_dis" != "1" ] && [ "$u_rem" != "1" ] && return 1
	case "$key" in
		sqm) _ark_uci show sqm 2>/dev/null | grep -q "\.enabled='1'" && return 0; ark_is_init_enabled sqm && return 0 ;;
		mwan3) { running mwan3 || [ -f "${ARK_ROOT}/state/mwan3_running" ] || ark_is_init_enabled mwan3; } && return 0 ;;
		nlbwmon) { running nlbwmon || ark_is_init_enabled nlbwmon; } && return 0 ;;
		upnp) { [ "$(_ark_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] || running upnp || ark_is_init_enabled miniupnpd; } && return 0 ;;
		adblock)
			{ pgrep -f 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1; } && return 0
			{ [ "$(_ark_uci get equipe_perf.settings.adblock_enabled 2>/dev/null || echo 0)" = "1" ] || [ "$(_ark_uci get equipe_perf.settings.adguard_enabled 2>/dev/null || echo 0)" = "1" ]; } && return 0
			{ ark_is_init_enabled adguardhome || ark_is_init_enabled adblock; } && return 0 ;;
		wireguard)
			{ [ -d "${ARK_ROOT}/sys/class/net/wg0" ] || [ -d /sys/class/net/wg0 ]; } && return 0
			[ "$(_ark_uci get network.wg0.disabled 2>/dev/null || echo 0)" = "0" ] && _ark_uci get network.wg0 >/dev/null 2>&1 && return 0 ;;
		zerotier) { running zerotier || _ark_uci show zerotier 2>/dev/null | grep -q "\.enabled='1'" || ark_is_init_enabled zerotier; } && return 0 ;;
		speedify) { running speedify || ark_is_init_enabled ark-speedify; } && return 0 ;;
		usteer) { running usteer || [ "$(_ark_uci get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo 0)" = "1" ] || ark_is_init_enabled usteer; } && return 0 ;;
		irqbalance) { running irqbalance || ark_is_init_enabled irqbalance; } && return 0 ;;
		bridger) { running bridger || ark_is_init_enabled bridger; } && return 0 ;;
		zram) { grep -q zram /proc/swaps 2>/dev/null || grep -q zram "${ARK_ROOT}/proc/swaps" 2>/dev/null || ark_is_init_enabled zram; } && return 0 ;;
		ksmbd) { running ksmbd || ark_is_init_enabled ksmbd; } && return 0 ;;
		hardware_tune) ark_is_init_enabled ark-hardware-tune && return 0 ;;
		firewall_guard) ark_is_init_enabled ark-firewall-guard && return 0 ;;
		history) { running history || ark_is_init_enabled equipe-traffic-history; } && return 0 ;;
		autowan) ark_is_init_enabled ark-autowan && return 0 ;;
		clock_preserver) ark_is_init_enabled ark-clock-preserver && return 0 ;;
		safe_shutdown) ark_is_init_enabled ark-safe-shutdown && return 0 ;;
	esac
	return 1
}

ark_get_drifted_features() {
	local key drifted=""
	for key in hardware_tune firewall_guard history autowan clock_preserver safe_shutdown sqm mwan3 nlbwmon upnp adblock wireguard zerotier speedify usteer irqbalance bridger zram ksmbd wol htop; do
		ark_feature_policy_drifted "$key" && drifted="${drifted:+$drifted, }$key"
	done
	printf '%s' "$drifted"
}

ark_ensure_adguardhome_circuit_breaker() {
	local adg_init="${ARK_ROOT}/etc/init.d/adguardhome"
	[ -f "$adg_init" ] || return 0
	if ! grep -q 'ARK Router Circuit Breaker' "$adg_init" 2>/dev/null; then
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
		' "$adg_init" > "${adg_init}.tmp" && mv -f "${adg_init}.tmp" "$adg_init"
		chmod 755 "$adg_init" 2>/dev/null || true
		return 0
	fi
	return 0
}

_ark_feature_init_scripts() {
	case "$1" in
		sqm|mwan3|nlbwmon|zerotier|usteer|irqbalance|bridger|zram|ksmbd) echo "$1" ;;
		upnp) echo "miniupnpd" ;;
		adblock) echo "adblock adguardhome" ;;
		speedify) echo "ark-speedify speedify" ;;
		hardware_tune) echo "ark-hardware-tune" ;;
		firewall_guard) echo "ark-firewall-guard" ;;
		history) echo "equipe-traffic-history" ;;
		autowan) echo "ark-autowan" ;;
		clock_preserver) echo "ark-clock-preserver" ;;
		safe_shutdown) echo "ark-safe-shutdown" ;;
		*) echo "" ;;
	esac
}

ark_check_post_upgrade_drift() {
	local _out_var="$1" _drift="" _drifted_svcs has_lua=0 orphan_lua=0 adg_init ark_theme rf res_files=""
	_drifted_svcs="$(ark_get_drifted_features)"
	[ -n "$_drifted_svcs" ] && _drift="serviço(s) desativado(s) reativado(s): ${_drifted_svcs}"
	[ -x "${ARK_ROOT}/usr/bin/lua" ] && has_lua=1
	[ -f "${ARK_ROOT}/usr/lib/lua/luci/controller/mwan3.lua" ] && orphan_lua=1
	if [ "$has_lua" = "0" ] && [ "$orphan_lua" = "1" ]; then
		_drift="${_drift:+${_drift}; }controller Lua órfão em sistema ucode (mwan3.lua)"
	fi
	adg_init="${ARK_ROOT}/etc/init.d/adguardhome"
	if [ -f "$adg_init" ] && ! grep -q 'ARK Router Circuit Breaker' "$adg_init" 2>/dev/null; then
		_drift="${_drift:+${_drift}; }Circuit Breaker ausente em /etc/init.d/adguardhome"
	fi
	ark_theme="$(_ark_uci get luci.themes.ARK 2>/dev/null || echo '')"
	if [ -f "${ARK_ROOT}/etc/config/luci" ] && [ "$ark_theme" != "/luci-static/ark" ]; then
		_drift="${_drift:+${_drift}; }registro do tema ARK ausente em /etc/config/luci"
	fi
	for rf in "${ARK_ROOT}/etc/config/luci.apk-new" "${ARK_ROOT}/etc/config/luci-opkg" \
	          "${ARK_ROOT}/etc/config/uhttpd.apk-new" "${ARK_ROOT}/etc/config/uhttpd-opkg" \
	          "${ARK_ROOT}/etc/config/dhcp.apk-new" "${ARK_ROOT}/etc/config/dhcp-opkg" \
	          "${ARK_ROOT}/etc/config"/equipe_*.apk-new "${ARK_ROOT}/etc/config"/equipe_*-opkg \
	          "${ARK_ROOT}/etc/config/qos_equipe.apk-new" "${ARK_ROOT}/etc/config/qos_equipe-opkg" \
	          "${ARK_ROOT}/etc/config/starlink_telemetry.apk-new" "${ARK_ROOT}/etc/config/starlink_telemetry-opkg" \
	          "${ARK_ROOT}/etc/init.d/adguardhome.apk-new" "${ARK_ROOT}/etc/init.d/adguardhome-opkg" \
	          "${ARK_ROOT}/etc/hotplug.d"/*/*-ark-*.apk-new "${ARK_ROOT}/etc/hotplug.d"/*/30-wireguard-wan.apk-new \
	          "${ARK_ROOT}/etc/init.d"/ark-*.apk-new "${ARK_ROOT}/etc/init.d"/equipe-*.apk-new "${ARK_ROOT}/etc/init.d"/starlink-*.apk-new \
	          "${ARK_ROOT}/etc/ppp/ip-up.d"/*-ark-*.apk-new "${ARK_ROOT}/etc/odhcp6c.user.d"/*-ark-*.apk-new \
	          "${ARK_ROOT}/etc/sysctl.d"/99-ark-*.apk-new \
	          "${ARK_ROOT}/etc/config"/*.tar.gz "${ARK_ROOT}/etc/config"/*.bak* "${ARK_ROOT}/etc/config"/*.before_* \
	          "${ARK_ROOT}/root"/luci-app-ark-router*.apk "${ARK_ROOT}/root"/luci-app-ark-router*.ipk; do
		[ -f "$rf" ] && res_files="${res_files} $(basename "$rf")"
	done
	[ -n "$res_files" ] && _drift="${_drift:+${_drift}; }resíduo de pacotes:${res_files}"
	[ -n "$_out_var" ] && eval "$_out_var=\"\$_drift\""
	[ -z "$_drift" ]
}

ark_post_upgrade_hygiene() {
	local mode="${1:-fix}" _d_feat _svc has_lua=0 mwan3_lua adb_en agh_en cur_th rf _base _saved_ct_max=""
	if [ "$mode" = "check" ]; then
		local dummy=""; ark_check_post_upgrade_drift dummy; return $?
	fi
	if [ ! -d "${ARK_ROOT}/tmp/ark_mutation.lock" ] || ark_mutation_lock_is_held; then
		for _d_feat in $(ark_get_drifted_features | tr ',' ' '); do
			[ -n "$_d_feat" ] || continue
			[ -x "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" ] && "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" feature-toggle "$_d_feat" 0 >/dev/null 2>&1 || true
			for _svc in $(_ark_feature_init_scripts "$_d_feat"); do
				[ -n "$_svc" ] || continue
				if [ -x "${ARK_ROOT}/etc/init.d/${_svc}" ]; then
					"${ARK_ROOT}/etc/init.d/${_svc}" stop >/dev/null 2>&1 || true
					"${ARK_ROOT}/etc/init.d/${_svc}" disable >/dev/null 2>&1 || true
				fi
				rm -f "${ARK_ROOT}/etc/rc.d"/S[0-9][0-9]"${_svc}" "${ARK_ROOT}/etc/rc.d"/K[0-9][0-9]"${_svc}" 2>/dev/null || true
			done
		done
	fi
	[ -x "${ARK_ROOT}/usr/bin/lua" ] && has_lua=1
	if [ "$has_lua" = "0" ]; then
		mwan3_lua="${ARK_ROOT}/usr/lib/lua/luci/controller/mwan3.lua"
		if [ -f "$mwan3_lua" ]; then
			rm -f "$mwan3_lua" "${ARK_ROOT}/tmp/luci-indexcache" 2>/dev/null || true
			rm -rf "${ARK_ROOT}/tmp/luci-modulecache" 2>/dev/null || true
		fi
	fi
	ark_ensure_adguardhome_circuit_breaker
	adb_en="$(_ark_uci get equipe_perf.settings.adblock_enabled || echo 1)"
	agh_en="$(_ark_uci get equipe_perf.settings.adguard_enabled || echo 1)"
	if [ "$adb_en" = "0" ] || [ "$agh_en" = "0" ]; then
		if [ -x "${ARK_ROOT}/etc/init.d/adguardhome" ]; then
			"${ARK_ROOT}/etc/init.d/adguardhome" stop >/dev/null 2>&1 || true
			"${ARK_ROOT}/etc/init.d/adguardhome" disable >/dev/null 2>&1 || true
		fi
		rm -f "${ARK_ROOT}/etc/rc.d"/S[0-9][0-9]adguardhome "${ARK_ROOT}/etc/rc.d"/K[0-9][0-9]adguardhome 2>/dev/null || true
	fi
	if [ -f "${ARK_ROOT}/etc/config/luci" ]; then
		cur_th="$(_ark_uci get luci.themes.ARK 2>/dev/null || echo '')"
		if [ "$cur_th" != "/luci-static/ark" ]; then
			_ark_uci set luci.themes.ARK='/luci-static/ark'
			_ark_uci commit luci 2>/dev/null || true
		fi
	fi
	for rf in "${ARK_ROOT}/etc/config/luci.apk-new" "${ARK_ROOT}/etc/config/luci-opkg" \
	          "${ARK_ROOT}/etc/config/uhttpd.apk-new" "${ARK_ROOT}/etc/config/uhttpd-opkg" \
	          "${ARK_ROOT}/etc/config/dhcp.apk-new" "${ARK_ROOT}/etc/config/dhcp-opkg" \
	          "${ARK_ROOT}/etc/config"/equipe_*.apk-new "${ARK_ROOT}/etc/config"/equipe_*-opkg \
	          "${ARK_ROOT}/etc/config/qos_equipe.apk-new" "${ARK_ROOT}/etc/config/qos_equipe-opkg" \
	          "${ARK_ROOT}/etc/config/starlink_telemetry.apk-new" "${ARK_ROOT}/etc/config/starlink_telemetry-opkg"; do
		[ -f "$rf" ] || continue
		_base="${rf%.apk-new}"; _base="${_base%-opkg}"
		if [ -f "$_base" ]; then rm -f "$rf" 2>/dev/null || true; else mv -f "$rf" "$_base" 2>/dev/null || true; fi
	done
	for rf in "${ARK_ROOT}/etc/init.d/adguardhome.apk-new" "${ARK_ROOT}/etc/init.d/adguardhome-opkg"; do
		[ -f "$rf" ] && [ -f "${ARK_ROOT}/etc/init.d/adguardhome" ] && grep -q 'ARK Router Circuit Breaker' "${ARK_ROOT}/etc/init.d/adguardhome" 2>/dev/null && rm -f "$rf" 2>/dev/null || true
	done
	for rf in "${ARK_ROOT}/etc/hotplug.d"/*/*-ark-*.apk-new "${ARK_ROOT}/etc/hotplug.d"/*/30-wireguard-wan.apk-new \
	          "${ARK_ROOT}/etc/init.d"/ark-*.apk-new "${ARK_ROOT}/etc/init.d"/equipe-*.apk-new "${ARK_ROOT}/etc/init.d"/starlink-*.apk-new \
	          "${ARK_ROOT}/etc/ppp/ip-up.d"/*-ark-*.apk-new "${ARK_ROOT}/etc/odhcp6c.user.d"/*-ark-*.apk-new; do
		[ -f "$rf" ] || continue
		_base="${rf%.apk-new}"; mv -f "$rf" "$_base" 2>/dev/null && chmod 0755 "$_base" 2>/dev/null || true
	done
	for rf in "${ARK_ROOT}/etc/sysctl.d"/99-ark-*.apk-new; do
		[ -f "$rf" ] || continue
		_base="${rf%.apk-new}"; mv -f "$rf" "$_base" 2>/dev/null && chmod 0644 "$_base" 2>/dev/null || true
	done
	_saved_ct_max="$(_ark_uci get equipe_perf.settings.conntrack_max 2>/dev/null || true)"
	[ -z "$_saved_ct_max" ] && rm -f "${ARK_ROOT}/etc/sysctl.d/99-ark-conntrack-max.conf" 2>/dev/null || true
	if [ -f "${ARK_ROOT}/etc/config/ark_last_profile_backup.tar.gz" ]; then
		mkdir -p "${ARK_ROOT}/etc/ark-router" 2>/dev/null || true
		if [ ! -f "${ARK_ROOT}/etc/ark-router/ark_last_profile_backup.tar.gz" ]; then
			mv -f "${ARK_ROOT}/etc/config/ark_last_profile_backup.tar.gz" "${ARK_ROOT}/etc/ark-router/ark_last_profile_backup.tar.gz" 2>/dev/null && \
				chmod 600 "${ARK_ROOT}/etc/ark-router/ark_last_profile_backup.tar.gz" 2>/dev/null || true
		else
			rm -f "${ARK_ROOT}/etc/config/ark_last_profile_backup.tar.gz" 2>/dev/null || true
		fi
	fi
	for rf in "${ARK_ROOT}/etc/config"/*.tar.gz "${ARK_ROOT}/etc/config"/*.bak* "${ARK_ROOT}/etc/config"/*.before_* \
	          "${ARK_ROOT}/root"/luci-app-ark-router*.apk "${ARK_ROOT}/root"/luci-app-ark-router*.ipk; do
		[ -f "$rf" ] && rm -f "$rf" 2>/dev/null || true
	done
	return 0
}

# Version and identity helpers
ark_current_version() {
	if [ -f "${ARK_ROOT}/usr/share/ark-router/VERSION" ]; then
		cat "${ARK_ROOT}/usr/share/ark-router/VERSION" 2>/dev/null
	elif [ -f "/usr/share/ark-router/VERSION" ]; then
		cat /usr/share/ark-router/VERSION 2>/dev/null
	else
		printf '%s' "$ARK_ROUTER_VERSION"
	fi
}

ark_update_repo() {
	uci -q get equipe_dashboard.update.repo 2>/dev/null || printf '%s' "$ARK_UPDATE_REPO_DEFAULT"
}

normalize_version() {
	printf '%s' "$1" | sed 's/^v//; s/[^0-9.].*$//'
}

# Safe concurrency locking for BusyBox ash
ark_acquire_lock() {
	local _lockname="${1:-ark_operation}" _lockbase _lockdir _tries=0
	case "$_lockname" in
		''|*/*|*..*|*[!A-Za-z0-9._-]*) return 1 ;;
	esac
	_lockbase="$(ark_doctor_lock_dir)"
	mkdir -p "$_lockbase" 2>/dev/null || true
	_lockdir="${_lockbase}/${_lockname}.lock.d"
	while [ "$_tries" -lt 15 ]; do
		if ark_try_lock_dir "$_lockdir"; then
			return 0
		fi
		sleep 1
		_tries=$((_tries + 1))
	done
	return 1
}

ark_release_lock() {
	local _lockname="${1:-ark_operation}" _lockbase _lockdir _holder="" _my_pid=""
	case "$_lockname" in
		''|*/*|*..*|*[!A-Za-z0-9._-]*) return 1 ;;
	esac
	_lockbase="$(ark_doctor_lock_dir)"
	_lockdir="${_lockbase}/${_lockname}.lock.d"
	[ -d "$_lockdir" ] || return 0
	ark_current_pid _my_pid
	_holder=""
	[ -r "$_lockdir/pid" ] && read -r _holder < "$_lockdir/pid" 2>/dev/null || true
	if [ "$_holder" = "$_my_pid" ]; then
		rm -f "$_lockdir/pid" "$_lockdir/ts" "$_lockdir/cmd" 2>/dev/null || true
		rmdir "$_lockdir" 2>/dev/null || true
	fi
}

ez_backup() {
	local stamp file _cfg_dir _tmp_base
	stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)-$$"
	_tmp_base="${ARK_ROOT}/tmp"
	[ -d "$_tmp_base" ] || _tmp_base="/tmp"
	file="$_tmp_base/ark-router-ezsetup-backup-$stamp.tar.gz"
	_cfg_dir="${ARK_ROOT}/etc/config"
	[ -d "$_cfg_dir" ] || _cfg_dir="/etc/config"
	(
		umask 077
		local stage cfg _old
		stage="$(mktemp -d "$_tmp_base/ark-router-ezsetup-backup.XXXXXX" 2>/dev/null)" || exit 1
		trap 'rm -rf "$stage"' EXIT INT TERM
		mkdir -p "$stage/etc/config" "$stage/metadata" || exit 1
		for cfg in network wireless dhcp firewall sqm mwan3 uhttpd luci equipe_dashboard equipe_devices qos_equipe; do
			[ -f "$_cfg_dir/$cfg" ] && cp "$_cfg_dir/$cfg" "$stage/etc/config/$cfg"
		done
		if [ -f "$stage/etc/config/equipe_dashboard" ]; then
			awk '!/^[[:space:]]*option[[:space:]]+(admin_password|wan1_password|wan2_password)[[:space:]]/' \
				"$stage/etc/config/equipe_dashboard" > "$stage/etc/config/equipe_dashboard.redacted" \
				&& mv -f "$stage/etc/config/equipe_dashboard.redacted" "$stage/etc/config/equipe_dashboard"
		fi
		{
			echo "ARK Router EZ Setup backup"
			echo "Created: $(date 2>/dev/null || true)"
			echo "Restore command:"
			echo "  tar -xzf $file -C /"
			echo "  /etc/init.d/network reload"
			echo "  /etc/init.d/dnsmasq restart"
			echo "  /etc/init.d/firewall restart"
		} > "$stage/metadata/README.txt"
		tar -czf "$file" -C "$stage" . || exit 1
		chmod 600 "$file" 2>/dev/null || true
	) || return 1
	ls -1t "$_tmp_base"/ark-router-ezsetup-backup-*.tar.gz 2>/dev/null | tail -n +4 | while IFS= read -r _old; do
		[ -n "$_old" ] && rm -f -- "$_old" 2>/dev/null || true
	done
	ls -1t "$_tmp_base"/ark-profile-backup-*.tar.gz 2>/dev/null | tail -n +4 | while IFS= read -r _old; do
		[ -n "$_old" ] && rm -f -- "$_old" 2>/dev/null || true
	done
	command -v ez_set >/dev/null 2>&1 && ez_set backup "$file"
	printf '%s' "$file"
}

_ark_local_port_5335_listening() {
	local root_p="${ARK_ROOT:-}" pf
	for pf in "${root_p}/proc/net/tcp" "${root_p}/proc/net/tcp6" "${root_p}/proc/net/udp" "${root_p}/proc/net/udp6"; do
		[ -r "$pf" ] || continue
		awk 'NR>1 && toupper($2) ~ /:14D7$/ && ($4=="0A" || $4=="07") { f=1; exit } END { exit !f }' "$pf" 2>/dev/null && return 0
	done
	[ -z "$root_p" ] && { ss -ln 2>/dev/null | grep -Eq ':5335([[:space:]]|$)' || netstat -ln 2>/dev/null | grep -Eq ':5335([[:space:]]|$)'; } && return 0
	return 1
}

detect_dns_blocker() {
	local _adb_en _agh_en _ab_st _abf_st cur_dns
	_adb_en="$(_ark_uci get equipe_perf.settings.adblock_enabled || echo 1)"
	_agh_en="$(_ark_uci get equipe_perf.settings.adguard_enabled || echo 1)"
	if [ "$_adb_en" != "0" ] && [ "$_agh_en" != "0" ]; then
		if pgrep -x 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1 || _ark_init_status_running adguardhome; then
			if _ark_local_port_5335_listening || { [ -n "${ARK_ROOT:-}" ] && { pgrep -x 'AdGuardHome' >/dev/null 2>&1 || pgrep -x 'adguardhome' >/dev/null 2>&1; }; }; then
				echo "AdGuard Home"; return 0
			fi
		fi
	fi
	if [ "$(_ark_uci get equipe_perf.settings.adblock_cloud || printf 0)" = "1" ]; then
		cur_dns="$(_ark_uci get dhcp.@dnsmasq[0].server 2>/dev/null || true)"
		case " $cur_dns " in
			*" 127.0.0.1#5053"*|*" 127.0.0.1#5054"*|*" 1.1.1.2 "*|*" 1.0.0.2 "*|*" 1.1.1.3 "*|*" 1.0.0.3 "*|*" 94.140.14."* |*" 94.140.15."* |*" 208.67.222.123 "*|*" 208.67.220.123 "*|*" 185.228.168."* |*" 185.228.169."* |*" 9.9.9.9 "*|*" 149.112.112.112 "*|*" 76.76.2."* |*" 76.76.10."* |*" 45.90.28."* |*" 45.90.30."* )
				echo "Bloqueador em Nuvem"; return 0 ;;
		esac
	fi
	if [ -x "${ARK_ROOT}/etc/init.d/adblock-fast" ]; then
		_abf_st="$("${ARK_ROOT}/etc/init.d/adblock-fast" status 2>/dev/null || true)"
		printf '%s\n' "$_abf_st" | grep -E -qi 'is blocking|(^|[[:space:]])(running|active|enabled)($|[[:space:]])' && \
		! printf '%s\n' "$_abf_st" | grep -E -qi 'not[[:space:]]+running|stopped|disabled|inactive|no[[:space:]]+instances' && { echo "Adblock Fast"; return 0; }
	fi
	[ "$(_ark_uci get adblock-fast.config.enabled 2>/dev/null || echo 0)" = "1" ] && { echo "Adblock Fast"; return 0; }
	if [ -x "${ARK_ROOT}/etc/init.d/adblock" ]; then
		_ab_st="$("${ARK_ROOT}/etc/init.d/adblock" status_service 2>/dev/null || "${ARK_ROOT}/etc/init.d/adblock" status 2>/dev/null || true)"
		printf '%s\n' "$_ab_st" | grep -E -qi 'status[[:space:]]*:[[:space:]]*(enabled|active)|(^|[[:space:]])(running|active|enabled)($|[[:space:]])' && \
		! printf '%s\n' "$_ab_st" | grep -E -qi 'not[[:space:]]+running|disabled|paused|stopped|inactive|no[[:space:]]+instances' && { echo "Adblock"; return 0; }
	fi
	[ "$(_ark_uci get adblock.global.adb_enabled 2>/dev/null || echo 0)" = "1" ] && { echo "Adblock"; return 0; }
	pgrep -x 'pihole-FTL' >/dev/null 2>&1 && { echo "Pi-hole"; return 0; }
	return 1
}

ark_calculate_rps_mask() {
	local cores="${1:-1}" rem nibbles chunk out=""
	case "$cores" in ''|*[!0-9]*) cores=1 ;; esac
	[ "$cores" -ge 1 ] || cores=1
	while [ "$cores" -gt 0 ]; do
		if [ "$cores" -ge 32 ]; then
			chunk="ffffffff"
			cores=$((cores - 32))
		else
			nibbles=$((cores / 4))
			rem=$((cores % 4))
			case "$rem" in
				1) chunk="1" ;; 2) chunk="3" ;; 3) chunk="7" ;; *) chunk="" ;;
			esac
			while [ "$nibbles" -gt 0 ]; do
				chunk="${chunk}f"
				nibbles=$((nibbles - 1))
			done
			cores=0
		fi
		out="${chunk}${out:+,$out}"
	done
	printf '%s\n' "${out:-1}"
}

ark_sqm_owns_device() {
	local wanted="$1" sec dev
	[ -n "$wanted" ] || return 1
	for sec in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
		[ "$(uci -q get "sqm.$sec.enabled")" = "1" ] || continue
		dev="$(uci -q get "sqm.$sec.interface")"
		[ -n "$dev" ] || continue
		if [ "$wanted" = "$dev" ] || [ "$wanted" = "ifb4$dev" ]; then
			return 0
		fi
	done
	return 1
}

ark_cake_memlimit() {
	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
	ark_qos_cake_memlimit
}


# Firewall-aware Addon Reconcilers and Variant Migration (fw4 vs fw3)
ark_upnp_is_legacy_iptables() {
	local opkg_info="/usr/lib/opkg/info"
	local upnp_bin="/usr/sbin/miniupnpd"
	[ -n "${ARK_ROOT}" ] && {
		opkg_info="${ARK_ROOT}/usr/lib/opkg/info"
		upnp_bin="${ARK_ROOT}/usr/sbin/miniupnpd"
	}
	if ark_has_apk; then
		apk info -e miniupnpd-iptables >/dev/null 2>&1 && return 0
	elif [ -f "${opkg_info}/miniupnpd-iptables.control" ] || [ -f "${opkg_info}/miniupnpd-iptables.list" ]; then
		return 0
	fi
	if [ -x "$upnp_bin" ]; then
		if command -v readelf >/dev/null 2>&1; then
			readelf -d "$upnp_bin" 2>/dev/null | grep -q 'libip4tc' && return 0
		elif command -v strings >/dev/null 2>&1; then
			strings "$upnp_bin" 2>/dev/null | grep -q 'libip4tc' && return 0
		fi
	fi
	if is_fw4; then
		if ark_has_apk; then
			apk info -e miniupnpd >/dev/null 2>&1 && ! apk info -e miniupnpd-nftables >/dev/null 2>&1 && return 0
		elif [ -f "${opkg_info}/miniupnpd.control" ] && [ ! -f "${opkg_info}/miniupnpd-nftables.control" ]; then
			return 0
		fi
	fi
	return 1
}

ark_upnp_is_legacy_nftables_on_fw3() {
	is_fw3 || return 1
	local opkg_info="/usr/lib/opkg/info"
	local upnp_bin="/usr/sbin/miniupnpd"
	[ -n "${ARK_ROOT}" ] && {
		opkg_info="${ARK_ROOT}/usr/lib/opkg/info"
		upnp_bin="${ARK_ROOT}/usr/sbin/miniupnpd"
	}
	if ark_has_apk; then
		apk info -e miniupnpd-nftables >/dev/null 2>&1 && return 0
	elif [ -f "${opkg_info}/miniupnpd-nftables.control" ] || [ -f "${opkg_info}/miniupnpd-nftables.list" ]; then
		return 0
	fi
	if [ -x "$upnp_bin" ]; then
		if command -v readelf >/dev/null 2>&1; then
			readelf -d "$upnp_bin" 2>/dev/null | grep -q 'libnftnl' && return 0
		elif command -v strings >/dev/null 2>&1; then
			strings "$upnp_bin" 2>/dev/null | grep -q 'libnftnl' && return 0
		fi
	fi
	return 1
}

ark_migrate_upnp_variant() {
	local root_prefix="${ARK_ROOT:-}"
	[ -z "$root_prefix" ] || [ "${ARK_UPNP_MIGRATE_TEST:-0}" = "1" ] || return 0
	local target_engine cfg_file init_script fw_reload bak_file was_enabled=0 ok=0
	target_engine="$(ark_firewall_engine)"
	cfg_file="${root_prefix}/etc/config/upnpd"
	init_script="${root_prefix}/etc/init.d/miniupnpd"
	bak_file="${root_prefix}/tmp/upnpd.conf.bak.$$"
	[ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] && \
		[ "$(_ark_nat_uci get equipe_dashboard.upnp.user_disabled 2>/dev/null || echo 0)" != "1" ] && was_enabled=1
	if [ "$target_engine" = "fw4" ]; then
		ark_upnp_is_legacy_iptables || return 0
		logger -t ark-reconcile "Detectado miniupnpd legado (iptables) em motor fw4. Migrando para miniupnpd-nftables puro..."
		# 1. Validar conectividade/feed ANTES de remover o pacote existente
		if ark_has_apk; then
			apk update >/dev/null 2>&1 || return 1
		else
			opkg update >/dev/null 2>&1 || return 1
		fi
		[ -x "$init_script" ] && "$init_script" stop >/dev/null 2>&1 || true
		[ -z "$root_prefix" ] && killall miniupnpd 2>/dev/null || true
		mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
		[ -f "$cfg_file" ] && (umask 077; cp -p "$cfg_file" "$bak_file" 2>/dev/null) || true
		if ark_has_apk; then
			apk del miniupnpd-iptables miniupnpd >/dev/null 2>&1 || true
			apk add luci-app-upnp miniupnpd-nftables >/dev/null 2>&1 && ok=1
		else
			opkg remove --force-depends miniupnpd-iptables miniupnpd >/dev/null 2>&1 || true
			opkg install luci-app-upnp miniupnpd-nftables >/dev/null 2>&1 && ok=1
		fi
		if [ -f "$bak_file" ]; then
			cp -f "$bak_file" "$cfg_file" 2>/dev/null || true
			rm -f "$bak_file" 2>/dev/null || true
		fi
		[ "$ok" = "1" ] || { logger -t ark-reconcile "Falha ao instalar miniupnpd-nftables; migracao abortada."; return 1; }
		fw_reload="${root_prefix}/sbin/fw4"
		[ -x "$fw_reload" ] && "$fw_reload" reload >/dev/null 2>&1 || true
		if [ "$was_enabled" = "1" ] && [ -x "$init_script" ]; then
			"$init_script" enable >/dev/null 2>&1 || true
			"$init_script" start >/dev/null 2>&1 || true
		fi
		logger -t ark-reconcile "Migracao UPnP concluida: miniupnpd-nftables ativo no fw4."
		return 0
	elif [ "$target_engine" = "fw3" ]; then
		ark_upnp_is_legacy_nftables_on_fw3 || return 0
		logger -t ark-reconcile "Detectado miniupnpd-nftables em motor fw3 legado. Restaurando versao iptables retrocompativel..."
		if ark_has_apk; then
			apk update >/dev/null 2>&1 || return 1
		else
			opkg update >/dev/null 2>&1 || return 1
		fi
		[ -x "$init_script" ] && "$init_script" stop >/dev/null 2>&1 || true
		[ -z "$root_prefix" ] && killall miniupnpd 2>/dev/null || true
		mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
		[ -f "$cfg_file" ] && (umask 077; cp -p "$cfg_file" "$bak_file" 2>/dev/null) || true
		if ark_has_apk; then
			apk del miniupnpd-nftables >/dev/null 2>&1 || true
			{ apk add luci-app-upnp miniupnpd-iptables >/dev/null 2>&1 || apk add luci-app-upnp miniupnpd >/dev/null 2>&1; } && ok=1
		else
			opkg remove --force-depends miniupnpd-nftables >/dev/null 2>&1 || true
			{ opkg install luci-app-upnp miniupnpd-iptables >/dev/null 2>&1 || opkg install luci-app-upnp miniupnpd >/dev/null 2>&1; } && ok=1
		fi
		if [ -f "$bak_file" ]; then
			cp -f "$bak_file" "$cfg_file" 2>/dev/null || true
			rm -f "$bak_file" 2>/dev/null || true
		fi
		[ "$ok" = "1" ] || { logger -t ark-reconcile "Falha ao instalar miniupnpd para fw3; migracao abortada."; return 1; }
		[ -x "${root_prefix}/etc/init.d/firewall" ] && "${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
		if [ "$was_enabled" = "1" ] && [ -x "$init_script" ]; then
			"$init_script" enable >/dev/null 2>&1 || true
			"$init_script" start >/dev/null 2>&1 || true
		fi
		logger -t ark-reconcile "Restauracao UPnP concluida: miniupnpd compativel ativo no fw3."
		return 0
	fi
	return 1
}

ark_sanitize_upnp_config() {
	local root_prefix="${ARK_ROOT:-}"
	local cfg="${root_prefix}/etc/config/upnpd"
	[ -f "$cfg" ] || return 0
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local changed=0
	if ! ark_is_satellite_or_ap; then
		local enabled="$($uci_cmd get upnpd.config.enabled || echo 0)"
		local wan_proto="$($uci_cmd get network.wan.proto || echo '')"
		local wan1_dis="$($uci_cmd get network.ark_ports.wan1_disabled || echo 0)"
		local cur_ext="$($uci_cmd get upnpd.config.external_iface || echo '')"
		if [ "$wan1_dis" != "1" ] && [ -n "$wan_proto" ] && [ "$wan_proto" != "none" ] && [ "$wan_proto" != "dhcpv6" ]; then
			if [ -z "$cur_ext" ] || [ "$cur_ext" = "ark_clat6" ]; then
				$uci_cmd set upnpd.config.external_iface='wan'; changed=1
			fi
		fi
		if [ "$enabled" = "1" ]; then
			local cur_stun="$($uci_cmd get upnpd.config.use_stun 2>/dev/null || echo '')"
			if [ "$cur_stun" = "1" ]; then
				[ -n "$($uci_cmd get upnpd.config.stun_host 2>/dev/null || echo '')" ] || { $uci_cmd set upnpd.config.stun_host='stun.cloudflare.com'; changed=1; }
				[ -n "$($uci_cmd get upnpd.config.stun_port 2>/dev/null || echo '')" ] || { $uci_cmd set upnpd.config.stun_port='3478'; changed=1; }
			fi
		fi
	fi
	if [ "$changed" = "1" ]; then
		$uci_cmd commit upnpd
		if [ "$($uci_cmd get upnpd.config.enabled || echo 0)" = "1" ]; then
			[ -z "$root_prefix" ] && [ -x /etc/init.d/miniupnpd ] && /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
		else
			[ -z "$root_prefix" ] && [ -x /etc/init.d/miniupnpd ] && /etc/init.d/miniupnpd stop >/dev/null 2>&1 || true
		fi
	fi
	return 0
}

# Helper interno seguro para chamadas UCI respeitando ARK_ROOT mesmo com espaços no caminho.
_ark_nat_uci() {
	if [ -n "${ARK_ROOT:-}" ]; then
		uci -q -c "${ARK_ROOT}/etc/config" "$@"
	else
		uci -q "$@"
	fi
}

# Obtém o IPv4 atual da WAN primária (ubus wan -> wan1 -> uci fallback).
ark_wan_ipv4_get() {
	local ip=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		ip="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		[ -n "$ip" ] || ip="$(ubus call network.interface.wan1 status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
	fi
	[ -n "$ip" ] || ip="$(_ark_nat_uci get network.wan.ipaddr 2>/dev/null || true)"
	[ -n "$ip" ] || ip="$(_ark_nat_uci get network.wan1.ipaddr 2>/dev/null || true)"
	printf '%s' "$ip"
}

# Classifica o escopo de um endereço IPv4 WAN em: public | cgnat | private | none.
ark_classify_ipv4_scope() {
	local ip="${1:-}"
	local old_ifs o1 o2 o3 o4 _oct
	[ -n "$ip" ] || { printf 'none'; return 0; }
	case "$ip" in
		*[!0-9.]*|.*|*.|*..*)
			printf 'none'
			return 0
			;;
	esac
	old_ifs="$IFS"
	IFS='.'
	set -- $ip
	IFS="$old_ifs"
	[ "$#" -eq 4 ] || { printf 'none'; return 0; }
	o1="$1"; o2="$2"; o3="$3"; o4="$4"
	for _oct in "$o1" "$o2" "$o3" "$o4"; do
		case "$_oct" in ''|*[!0-9]*) printf 'none'; return 0 ;; esac
		[ "$_oct" -le 255 ] 2>/dev/null || { printf 'none'; return 0; }
	done
	if [ "$o1" -eq 0 ] || [ "$o1" -eq 127 ] || { [ "$o1" -eq 169 ] && [ "$o2" -eq 254 ]; }; then
		printf 'none'
	elif [ "$o1" -eq 100 ] && [ "$o2" -ge 64 ] && [ "$o2" -le 127 ]; then
		printf 'cgnat'
	elif [ "$o1" -eq 10 ] || { [ "$o1" -eq 192 ] && [ "$o2" -eq 168 ]; } || { [ "$o1" -eq 172 ] && [ "$o2" -ge 16 ] && [ "$o2" -le 31 ]; }; then
		printf 'private'
	else
		printf 'public'
	fi
}

ark_has_kernel_btf() {
	local rp="${ARK_ROOT:-}"
	[ -r "${rp}/sys/kernel/btf/vmlinux" ] || { [ -r "${rp}/sys/kernel/ark_caps" ] && grep -qx 'btf=1' "${rp}/sys/kernel/ark_caps" 2>/dev/null; }
}

ark_has_einat_ebpf() {
	local rp="${ARK_ROOT:-}"
	if [ -n "$rp" ]; then
		[ -x "${rp}/etc/init.d/einat" ] && [ ! -x "${rp}/usr/bin/einat" ] && return 0
		[ -x "${rp}/usr/bin/einat" ] && ark_has_kernel_btf
		return $?
	fi
	{ command -v einat >/dev/null 2>&1 || [ -x /usr/bin/einat ] || [ -x /etc/init.d/einat ]; } && ark_has_kernel_btf
}

ark_einat_configured() {
	[ "$(_ark_nat_uci get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ] || [ "$(_ark_nat_uci get einat.global.enabled 2>/dev/null || echo 0)" = "1" ]
}
ark_einat_running() {
	local rp="${ARK_ROOT:-}"
	[ -z "$rp" ] && { pidof einat >/dev/null 2>&1; return $?; }
	[ -f "${rp}/tmp/ark-einat.dead" ] && return 1
	[ -f "${rp}/tmp/ark-einat.pid" ] && return 0
	ark_einat_configured
}
ark_einat_active() { ark_einat_running; }

ark_einat_mode() {
	local _m
	if [ "$(_ark_nat_uci get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ]; then
		_m="$(_ark_nat_uci get equipe_dashboard.nat.einat_mode 2>/dev/null || _ark_nat_uci get equipe_dashboard.nat.fullcone_mode 2>/dev/null || echo hybrid)"
		case "$_m" in 2|full) printf 'full\n' ;; *) printf 'hybrid\n' ;; esac
		return 0
	fi
	ark_einat_running && printf 'external\n' || printf 'off\n'
}

ark_einat_sfo_compatible() {
	local rp="${ARK_ROOT:-}"
	[ "$(_ark_nat_uci get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ] || return 1
	{ [ -r "${rp}/sys/module/nf_flow_table/parameters/sqm_compat" ] && [ -r "${rp}/sys/module/ifb/parameters/nf_ingress" ]; } && return 0
	[ -r "${rp}/sys/kernel/ark_caps" ] && grep -qx 'sfo_post_ifb=1' "${rp}/sys/kernel/ark_caps" 2>/dev/null
}

ark_has_fw4_fullcone_support() {
	is_fw4 || return 1
	local root_prefix="${ARK_ROOT:-}"
	local has_kmod=0 has_tpl=0 f
	if [ -d "${root_prefix}/sys/module/nft_fullcone" ]; then
		has_kmod=1
	elif [ -r "${root_prefix}/proc/modules" ] && grep -q '^nft_fullcone ' "${root_prefix}/proc/modules" 2>/dev/null; then
		has_kmod=1
	elif [ -d "${root_prefix}/lib/modules" ] && find "${root_prefix}/lib/modules" -name 'nft_fullcone.ko*' 2>/dev/null | grep -q .; then
		has_kmod=1
	elif [ -f "${root_prefix}/usr/lib/opkg/info/kmod-nft-fullcone.control" ]; then
		has_kmod=1
	elif [ -z "$root_prefix" ] && command -v apk >/dev/null 2>&1 && apk info -e kmod-nft-fullcone >/dev/null 2>&1; then
		has_kmod=1
	fi
	[ "$has_kmod" = "1" ] || return 1
	for f in \
		"${root_prefix}/usr/share/ucode/fw4.uc" \
		"${root_prefix}/usr/share/firewall4/templates/ruleset.uc" \
		"${root_prefix}/usr/share/firewall4/templates/zone-masq.uc" \
		"${root_prefix}/usr/share/firewall4/templates/zone-fullcone.uc"; do
		if [ -f "$f" ] && grep -q 'fullcone' "$f" 2>/dev/null; then
			has_tpl=1
			break
		fi
	done
	[ "$has_tpl" = "1" ]
}

ark_has_fw3_fullcone_support() {
	is_fw3 || return 1
	local root_prefix="${ARK_ROOT:-}"
	[ -d "${root_prefix}/sys/module/xt_FULLCONENAT" ] && return 0
	[ -r "${root_prefix}/proc/modules" ] && grep -q '^xt_FULLCONENAT ' "${root_prefix}/proc/modules" 2>/dev/null && return 0
	[ -d "${root_prefix}/lib/modules" ] && find "${root_prefix}/lib/modules" -name 'xt_FULLCONENAT.ko*' 2>/dev/null | grep -q . && return 0
	[ -f "${root_prefix}/usr/lib/opkg/info/kmod-ipt-fullconenat.control" ] && return 0
	[ -f "${root_prefix}/usr/lib/opkg/info/iptables-mod-fullconenat.control" ] && return 0
	return 1
}

# Coleta capacidades e topologia reais de NAT (read-only) em formato KEY=VALUE.
ark_nat_detect_capabilities() {
	local root_prefix="${ARK_ROOT:-}"
	local fw_eng kernel_fc_engine kernel_fc_supported kernel_fc_active fw4_fc_mode
	local eim_persistent upnp_active igdv1_enabled ipv6_pinholes dmz_active dmz_dest_ip dmz_enabled
	local dmz_upnp_conflict flow_offload flow_offload_hw offload_conflict
	local wan_ip wan_scope wan_ipv6 wan_v6_addr local_nat_mode effective_nat_grade wan_zone
	local einat_mode="off" kernel_btf=0 einat_bin=0 einat_sfo_coexist=0
	ark_has_kernel_btf && kernel_btf=1
	if [ -n "$root_prefix" ]; then
		[ -x "${root_prefix}/usr/bin/einat" ] && einat_bin=1
	else
		{ command -v einat >/dev/null 2>&1 || [ -x /usr/bin/einat ]; } && einat_bin=1
	fi
	einat_mode="$(ark_einat_mode)"
	fw_eng="$(ark_firewall_engine)"
	kernel_fc_engine="none"
	kernel_fc_supported=0
	kernel_fc_active=0
	fw4_fc_mode=0
	if [ "$fw_eng" = "fw4" ]; then
		fw4_fc_mode="$(_ark_nat_uci get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)"
		case "$fw4_fc_mode" in 1|2) ;; *) fw4_fc_mode=0 ;; esac
		if ark_has_einat_ebpf && ark_einat_active; then
			kernel_fc_engine="einat_ebpf"
			kernel_fc_supported=1
			kernel_fc_active=1
			case "$einat_mode" in
				full) fw4_fc_mode=2 ;;
				*) fw4_fc_mode=1 ;;
			esac
			if ark_einat_sfo_compatible; then
				if [ -f "${root_prefix}/tmp/ark-hybrid-offload.nft" ] || { [ -z "$root_prefix" ] && command -v nft >/dev/null 2>&1 && nft list table inet ark_hybrid_ft >/dev/null 2>&1; }; then
					einat_sfo_coexist=1
				fi
			fi
		elif ark_has_fw4_fullcone_support; then
			kernel_fc_engine="nft_fullcone"
			kernel_fc_supported=1
			[ "$fw4_fc_mode" = "1" ] || [ "$fw4_fc_mode" = "2" ] && kernel_fc_active=1
		elif ark_has_einat_ebpf; then
			kernel_fc_engine="einat_ebpf"
			kernel_fc_supported=1
			kernel_fc_active=0
		fi
	else
		wan_zone="$(firewall_wan_zone_section 2>/dev/null || echo '')"
		if [ -n "$wan_zone" ]; then
			fw4_fc_mode="$(_ark_nat_uci get "firewall.${wan_zone}.fullcone" 2>/dev/null || echo 0)"
			[ "$fw4_fc_mode" = "1" ] || fw4_fc_mode=0
		fi
		if ark_has_fw3_fullcone_support; then
			kernel_fc_engine="xt_fullconenat"
			kernel_fc_supported=1
			[ "$fw4_fc_mode" = "1" ] && kernel_fc_active=1
		fi
	fi
	eim_persistent=0
	if [ "$fw_eng" = "fw4" ] && [ -f "${root_prefix}/etc/nftables.d/15-ark-dscp-priority.nft" ] && \
		grep -Eq '^[[:space:]]*[^#].*masquerade persistent' "${root_prefix}/etc/nftables.d/15-ark-dscp-priority.nft" 2>/dev/null; then
		eim_persistent=1
	fi
	upnp_active=0
	if ! ark_is_satellite_or_ap && ! ark_is_hub_mode && [ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ]; then
		if [ -z "$root_prefix" ]; then pidof miniupnpd >/dev/null 2>&1 && upnp_active=1; elif [ ! -f "${root_prefix}/tmp/ark-miniupnpd.dead" ]; then upnp_active=1; fi
	fi
	igdv1_enabled=0
	[ "$(_ark_nat_uci get upnpd.config.igdv1 2>/dev/null || echo 0)" = "1" ] && igdv1_enabled=1
	ipv6_pinholes=1
	[ "$(_ark_nat_uci get upnpd.config.ipv6_disable 2>/dev/null || echo 0)" = "1" ] && ipv6_pinholes=0
	dmz_active=0
	dmz_dest_ip="$(_ark_nat_uci get firewall.ark_dmz.dest_ip 2>/dev/null || true)"
	dmz_enabled="$(_ark_nat_uci get firewall.ark_dmz.enabled 2>/dev/null || echo 1)"
	if [ -n "$dmz_dest_ip" ] && [ "$dmz_enabled" != "0" ]; then
		dmz_active=1
	else
		dmz_dest_ip=""
	fi
	dmz_upnp_conflict=0
	[ "$dmz_active" = "1" ] && [ "$upnp_active" = "1" ] && dmz_upnp_conflict=1
	flow_offload=0
	[ "$(_ark_nat_uci get firewall.@defaults[0].flow_offloading 2>/dev/null || echo 0)" = "1" ] && flow_offload=1
	flow_offload_hw=0
	[ "$(_ark_nat_uci get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo 0)" = "1" ] && flow_offload_hw=1
	offload_conflict=0
	if [ "$kernel_fc_active" = "1" ] && { [ "$flow_offload" = "1" ] || [ "$flow_offload_hw" = "1" ]; }; then
		offload_conflict=1
	fi
	wan_ip="$(ark_wan_ipv4_get)"
	wan_scope="$(ark_classify_ipv4_scope "$wan_ip")"
	wan_ipv6=0
	wan_v6_addr=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		wan_v6_addr="$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null || true)"
	fi
	if [ -z "$wan_v6_addr" ] && [ -z "$root_prefix" ] && command -v ip >/dev/null 2>&1; then
		wan_v6_addr="$(ip -6 addr show scope global 2>/dev/null | awk '/inet6 [23]/ {print $2; exit}')"
	fi
	[ -n "$wan_v6_addr" ] && wan_ipv6=1
	if [ "$kernel_fc_active" = "1" ]; then
		local_nat_mode="FULL_CONE_KERNEL"
	elif [ "$upnp_active" = "1" ] || [ "$dmz_active" = "1" ]; then
		local_nat_mode="OPEN_NAT_DYNAMIC"
	elif [ "$eim_persistent" = "1" ]; then
		local_nat_mode="EIM_CONE_STABLE"
	else
		local_nat_mode="STANDARD_STRICT"
	fi
	case "$wan_scope" in
		cgnat) effective_nat_grade="CGNAT" ;;
		private) effective_nat_grade="DOUBLE_NAT" ;;
		none) effective_nat_grade="NO_WAN" ;;
		public)
			case "$local_nat_mode" in
				FULL_CONE_KERNEL) effective_nat_grade="FULL_CONE_NAT1" ;;
				OPEN_NAT_DYNAMIC) effective_nat_grade="OPEN_NAT" ;;
				EIM_CONE_STABLE) effective_nat_grade="MODERATE_CONE" ;;
				*) effective_nat_grade="RESTRICTED" ;;
			esac
			;;
	esac
	printf 'FW_ENGINE=%s\n' "$fw_eng"
	printf 'KERNEL_FC_ENGINE=%s\n' "$kernel_fc_engine"
	printf 'KERNEL_FC_SUPPORTED=%s\n' "$kernel_fc_supported"
	printf 'KERNEL_FC_ACTIVE=%s\n' "$kernel_fc_active"
	printf 'FW4_FC_MODE=%s\n' "$fw4_fc_mode"
	printf 'EIM_PERSISTENT_ACTIVE=%s\n' "$eim_persistent"
	printf 'UPNP_ACTIVE=%s\n' "$upnp_active"
	printf 'IGDV1_ENABLED=%s\n' "$igdv1_enabled"
	printf 'IPV6_PINHOLES=%s\n' "$ipv6_pinholes"
	printf 'DMZ_ACTIVE=%s\n' "$dmz_active"
	printf 'DMZ_DEST_IP=%s\n' "$dmz_dest_ip"
	printf 'DMZ_UPNP_CONFLICT=%s\n' "$dmz_upnp_conflict"
	printf 'FLOW_OFFLOAD=%s\n' "$flow_offload"
	printf 'FLOW_OFFLOAD_HW=%s\n' "$flow_offload_hw"
	printf 'OFFLOAD_CONFLICT=%s\n' "$offload_conflict"
	printf 'WAN_IP=%s\n' "$wan_ip"
	printf 'WAN_SCOPE=%s\n' "$wan_scope"
	printf 'WAN_IPV6=%s\n' "$wan_ipv6"
	printf 'LOCAL_NAT_MODE=%s\n' "$local_nat_mode"
	printf 'EFFECTIVE_NAT_GRADE=%s\n' "$effective_nat_grade"
	printf 'EINAT_MODE=%s\n' "$einat_mode"
	printf 'KERNEL_BTF=%s\n' "$kernel_btf"
	printf 'EINAT_BIN=%s\n' "$einat_bin"
	printf 'EINAT_SFO_COEXIST=%s\n' "$einat_sfo_coexist"
}

# Recarrega fw4 preservando mapeamentos dinâmicos do miniupnpd (fw4 reload zera upnp_prerouting/upnp_forward).
ark_fw4_reload_preserving_upnp() {
	local root_prefix="${ARK_ROOT:-}"
	if [ -x "${root_prefix}/sbin/fw4" ]; then
		"${root_prefix}/sbin/fw4" reload >/dev/null 2>&1 || true
	elif [ -z "$root_prefix" ] && command -v fw4 >/dev/null 2>&1; then
		fw4 reload >/dev/null 2>&1 || true
	elif [ -x "${root_prefix}/etc/init.d/firewall" ]; then
		"${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
	elif [ -z "$root_prefix" ] && [ -x /etc/init.d/firewall ]; then
		/etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
	if [ -z "$root_prefix" ] && [ "$(_ark_nat_uci get upnpd.config.enabled 2>/dev/null || echo 0)" = "1" ] && \
		pidof miniupnpd >/dev/null 2>&1 && [ -x /etc/init.d/miniupnpd ]; then
		/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
	fi
}

# Reconciliação segura de NAT Endpoint-Independent / Full-Cone:
# - fw4: EIM declarativo via /etc/nftables.d/15-ark-dscp-priority.nft (restaura zone-masq.uc de /rom caso haja drift legado);
#   aplica firewall.@defaults[0].fullcone somente quando configurado e kmod-nft-fullcone estiver disponível.
# - fw3: aplica option fullcone 1 na zona WAN somente se xt_FULLCONENAT estiver disponível.
ark_optimize_nat_endpoint_independent() {
	local root_prefix="${ARK_ROOT:-}"
	local pref_mode=""
	local need_fw4_reload=0
	local rom_tpl="${root_prefix}/rom/usr/share/firewall4/templates/zone-masq.uc"
	local cur_tpl="${root_prefix}/usr/share/firewall4/templates/zone-masq.uc"
	pref_mode="$(_ark_nat_uci get equipe_dashboard.nat.fullcone_mode 2>/dev/null || true)"
	if is_fw4; then
		if [ -f "$rom_tpl" ] && [ -f "$cur_tpl" ] && \
			grep -q 'masquerade persistent comment' "$cur_tpl" 2>/dev/null && \
			! grep -q 'masquerade persistent comment' "$rom_tpl" 2>/dev/null; then
			cp -f "$rom_tpl" "$cur_tpl" 2>/dev/null || true
			need_fw4_reload=1
		fi
		if { [ "$pref_mode" = "1" ] || [ "$pref_mode" = "2" ]; } && ark_has_fw4_fullcone_support && ! ark_einat_configured; then
			if [ "$(_ark_nat_uci get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" != "$pref_mode" ]; then
				_ark_nat_uci set "firewall.@defaults[0].fullcone=$pref_mode"
				_ark_nat_uci commit firewall 2>/dev/null || true
				need_fw4_reload=1
			fi
		fi
		if [ "$need_fw4_reload" = "1" ]; then
			ark_fw4_reload_preserving_upnp
		fi
	elif is_fw3; then
		local z
		if [ "$pref_mode" != "0" ] && ark_has_fw3_fullcone_support; then
			z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
			if [ -n "$z" ]; then
				if [ "$(_ark_nat_uci get "firewall.$z.fullcone" 2>/dev/null || echo 0)" != "1" ]; then
					_ark_nat_uci set "firewall.$z.fullcone=1"
					_ark_nat_uci commit firewall 2>/dev/null || true
					[ -x "${root_prefix}/etc/init.d/firewall" ] && "${root_prefix}/etc/init.d/firewall" reload >/dev/null 2>&1 || true
				fi
			fi
		fi
	fi
	return 0
}

# Smart Split-CLAT: Sincroniza a tabela de roteamento 5200 (fwmark 0x4000/0x4000)
# para que pacotes UDP de STUN/WebRTC/Jogos e sondagens locais saiam pela WAN nativa
# (Cone NAT / IP fixo) enquanto TCP e QUIC 443 permanecem no Cloudflare Anycast (ark_clat6).
ark_sync_clat_p2p_routes() {
	local root_prefix="${ARK_ROOT:-}"
	[ -z "$root_prefix" ] || return 0
	command -v ip >/dev/null 2>&1 || return 0
	local uci_cmd="uci -q"
	local clat_if="$($uci_cmd get network.ark_clat6 || echo '')"
	local clat_eng="$($uci_cmd get equipe_dashboard.ipv6.clat_engine || echo '')"
	if [ "$clat_if" != "interface" ] || [ "$clat_eng" != "cloudflare_anycast" ]; then
		while ip -4 rule del priority 895 2>/dev/null; do :; done
		while ip -4 rule del priority 900 2>/dev/null; do :; done
		while ip -4 rule del priority 902 2>/dev/null; do :; done
		ip -4 route flush table 5200 2>/dev/null || true
		return 0
	fi
	local status_json="" wan_dev="" wan_ip="" wan_gw=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		status_json="$(ubus call network.interface.wan status 2>/dev/null || echo '')"
		if [ -n "$status_json" ]; then
			wan_dev="$(printf '%s' "$status_json" | jsonfilter -e '@.l3_device' 2>/dev/null || echo '')"
			[ -n "$wan_dev" ] || wan_dev="$(printf '%s' "$status_json" | jsonfilter -e '@.device' 2>/dev/null || echo '')"
			wan_ip="$(printf '%s' "$status_json" | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || echo '')"
			wan_gw="$(printf '%s' "$status_json" | jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop' 2>/dev/null | head -n 1)"
		fi
	fi
	if [ -n "$wan_dev" ] && [ -n "$wan_ip" ]; then
		if [ -n "$wan_gw" ] && [ "$wan_gw" != "0.0.0.0" ]; then
			ip -4 route replace default via "$wan_gw" dev "$wan_dev" table 5200 2>/dev/null || true
		else
			ip -4 route replace default dev "$wan_dev" table 5200 2>/dev/null || true
		fi
		while ip -4 rule del priority 895 2>/dev/null; do :; done
		while ip -4 rule del priority 900 2>/dev/null; do :; done
		while ip -4 rule del priority 902 2>/dev/null; do :; done
		ip -4 rule add fwmark 0x4000/0x4000 lookup main suppress_prefixlength 0 priority 895 2>/dev/null || true
		ip -4 rule add from "$wan_ip" lookup 5200 priority 900 2>/dev/null || true
		ip -4 rule add fwmark 0x4000/0x4000 lookup 5200 priority 902 2>/dev/null || true
	else
		while ip -4 rule del priority 900 2>/dev/null; do :; done
		ip -4 route flush table 5200 2>/dev/null || true
	fi
	return 0
}


# Encerramento gracioso de sessoes PPPoE antes de reboot/shutdown para garantir envio de PADT ao BRAS
ark_graceful_pppoe_teardown() {
	local root_prefix="${ARK_ROOT:-}"
	[ -z "$root_prefix" ] || return 0
	local w proto pppoe_wans="" wait_cnt=0 alive=0
	for w in $(active_wan_networks 2>/dev/null); do
		proto="$(uci -q get "network.${w}.proto" 2>/dev/null || true)"
		if [ "$proto" = "pppoe" ] && [ -d "/sys/class/net/pppoe-${w}" ]; then
			logger -t ark-safe-storage "Encerrando sessao PPPoE (${w}) para envio de PADT..."
			ifdown "$w" >/dev/null 2>&1 &
			pppoe_wans="${pppoe_wans} ${w}"
		fi
	done
	[ -n "$pppoe_wans" ] || return 0
	while [ "$wait_cnt" -lt 7 ]; do
		alive=0
		for w in $pppoe_wans; do
			if [ -d "/sys/class/net/pppoe-${w}" ]; then
				alive=1
				break
			fi
		done
		[ "$alive" = "0" ] && break
		usleep 500000 2>/dev/null || sleep 1
		wait_cnt=$((wait_cnt + 1))
	done
	return 0
}

# Safe Storage & Service Shutdown before Reboot
# Interrompe graciosamente servicos que gravam em midias externas (servidores web,
# bancos de dados, downloads, compartilhamentos de arquivos e midia),
# e descarrega todos os buffers de RAM do kernel de forma segura antes do reinicio.
ark_safe_storage_reboot() {
	local srv
	local root_prefix="${ARK_ROOT:-}"
	logger -t ark-safe-storage "Iniciando sequencia de encerramento seguro e protecao de armazenamento..."
	[ -z "$root_prefix" ] && ark_graceful_pppoe_teardown
	# 1. Pausa graciosa e encerramento de downloads (Transmission, Aria2)
	if pidof transmission-daemon >/dev/null 2>&1; then
		logger -t ark-safe-storage "Transmission ativo: pausando downloads e salvando metadados..."
		if command -v transmission-remote >/dev/null 2>&1; then
			local t_port t_auth_req t_user t_pass t_netrc=""
			t_port="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].rpc_port 2>/dev/null || echo 9091)"
			case "$t_port" in ''|*[!0-9]*) t_port=9091 ;; esac
			t_auth_req="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].rpc_authentication_required 2>/dev/null || echo 0)"
			if [ "$t_auth_req" = "1" ] || [ "$t_auth_req" = "true" ]; then
				t_user="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].rpc_username 2>/dev/null || echo '')"
				t_pass="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].rpc_password 2>/dev/null || echo '')"
				if [ -n "$t_user" ]; then
					t_netrc="$(umask 077; mktemp "${root_prefix}/tmp/.ark-tr-netrc.XXXXXX" 2>/dev/null || printf '%s' "${root_prefix}/tmp/.ark-tr-netrc.$$")"
					(umask 077; printf 'default login %s password %s\n' "$t_user" "$t_pass" > "$t_netrc") && chmod 600 "$t_netrc" 2>/dev/null || true
				fi
			fi
			if [ -n "$t_netrc" ] && [ -f "$t_netrc" ]; then
				transmission-remote "$t_port" --netrc="$t_netrc" -t all --stop >/dev/null 2>&1 || true
				rm -f "$t_netrc" 2>/dev/null || true
			else
				transmission-remote "$t_port" -t all --stop >/dev/null 2>&1 || true
			fi
		fi
		if [ -x "${root_prefix}/etc/init.d/transmission" ]; then
			"${root_prefix}/etc/init.d/transmission" stop >/dev/null 2>&1 || true
		else
			killall -TERM transmission-daemon 2>/dev/null || true
		fi
		local wait_cnt=0
		while pidof transmission-daemon >/dev/null 2>&1 && [ "$wait_cnt" -lt 6 ]; do
			usleep 500000 2>/dev/null || sleep 1
			wait_cnt=$((wait_cnt + 1))
		done
		if pidof transmission-daemon >/dev/null 2>&1; then
			killall -9 transmission-daemon 2>/dev/null || true
		fi
	fi
	if pidof aria2c >/dev/null 2>&1; then
		logger -t ark-safe-storage "Aria2 ativo: salvando sessao e encerrando downloads..."
		if [ -x "${root_prefix}/etc/init.d/aria2" ]; then
			"${root_prefix}/etc/init.d/aria2" stop >/dev/null 2>&1 || true
		else
			killall -TERM aria2c 2>/dev/null || true
		fi
		local wait_cnt=0
		while pidof aria2c >/dev/null 2>&1 && [ "$wait_cnt" -lt 6 ]; do
			usleep 500000 2>/dev/null || sleep 1
			wait_cnt=$((wait_cnt + 1))
		done
		if pidof aria2c >/dev/null 2>&1; then
			killall -9 aria2c 2>/dev/null || true
		fi
	fi
	# 2. Interromper daemons de servidores web e bancos de dados (fechar conexoes e locks)
	for srv in nginx lighttpd apache2 mysqld mariadb uwsgi php-fpm; do
		if [ -x "${root_prefix}/etc/init.d/$srv" ]; then
			"${root_prefix}/etc/init.d/$srv" stop >/dev/null 2>&1 || true
		fi
	done
	# 3. Flush de telemetria Starlink, NetWatch e parada de daemons de rede com escrita em disco (ksmbd, Samba, FTP, DLNA)
	if [ -z "$root_prefix" ] && [ -x /usr/sbin/starlink-telemetry-daemon ]; then
		/usr/sbin/starlink-telemetry-daemon flush >/dev/null 2>&1 || true
	fi
	if [ -z "$root_prefix" ] && [ -x /usr/sbin/ark-netwatchd ]; then
		/usr/sbin/ark-netwatchd flush >/dev/null 2>&1 || true
	fi
	for srv in ksmbd smbd nmbd samba samba4 vsftpd minidlna gerbera starlink-telemetry ark-netwatch; do
		if [ -x "${root_prefix}/etc/init.d/$srv" ]; then
			"${root_prefix}/etc/init.d/$srv" stop >/dev/null 2>&1 || true
		fi
	done
	# 4. Forcar nlbwmon a gravar estatisticas de trafego acumuladas
	if pidof nlbwmon >/dev/null 2>&1; then
		killall -USR1 nlbwmon 2>/dev/null || true
	fi
	# 5. Sincronizacao de memoria RAM para os discos fisicos (sync multiplo)
	sync
	sync
	sync
	# 6. Remonta unidades USB/armazenamento como somente-leitura (ro), suportando espacos e caminhos fora de /mnt
	if [ -z "$root_prefix" ] && [ -r /proc/mounts ]; then
		local _mdev _mp _mfs _mopts _rest _dec_mp
		while IFS=' ' read -r _mdev _mp _mfs _mopts _rest; do
			case "$_mp" in ''|'/'|/rom|/overlay|/boot|/boot/*|/tmp|/tmp/*|/dev|/dev/*|/proc|/proc/*|/sys|/sys/*) continue ;; esac
			case "$_mdev:$_mp" in /dev/sd*:*|/dev/mmcblk*:*|/dev/nvme*:*|*:/mnt/*) ;; *) continue ;; esac
			_dec_mp="$(printf '%b' "$_mp")"
			mount -o remount,ro "$_dec_mp" >/dev/null 2>&1 || true
		done < /proc/mounts
	fi
	logger -t ark-safe-storage "Protecao de armazenamento concluida. Buffers descarregados com sucesso."
	return 0
}

# Auditoria e endurecimento do Transmission contra vazamentos de protocolo
ark_harden_transmission_config() {
	local root_prefix="${ARK_ROOT:-}"
	local cfg="${root_prefix}/etc/config/transmission"
	[ -f "$cfg" ] || return 0
	local changed=0
	# 1. UPnP: desativar para evitar chamadas de miniupnpd/iptables no fw4
	if [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].port_forwarding_enabled)" != "0" ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].port_forwarding_enabled='0'
		changed=1
	fi
	# 2. Criptografia: forcar criptografia (1=prefer, 2=require) para eliminar vazamento em texto claro
	local enc="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].encryption)"
	if [ "$enc" = "0" ] || [ -z "$enc" ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].encryption='1'
		changed=1
	fi
	# 3. LPD: desativar multicast local na LAN para evitar vazamento de hashes e acordar Wi-Fi
	if [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].lpd_enabled)" != "0" ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].lpd_enabled='0'
		changed=1
	fi
	# 4. Desativar uTP (LEDBAT) para evitar estrangulamento de banda e tempestade UDP em userspace
	if [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].utp_enabled)" != "false" ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].utp_enabled='false'
		changed=1
	fi
	local p_torrent="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].peer_limit_per_torrent)"
	case "$p_torrent" in ''|*[!0-9]*) p_torrent="" ;; esac
	if [ -z "$p_torrent" ] || [ "$p_torrent" -gt 80 ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].peer_limit_per_torrent='60'; changed=1
	fi
	local p_global="$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].peer_limit_global)"
	case "$p_global" in ''|*[!0-9]*) p_global="" ;; esac
	if [ -z "$p_global" ] || [ "$p_global" -gt 250 ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].peer_limit_global='180'; changed=1
	fi
	if [ "$(uci -q ${root_prefix:+-c "$root_prefix/etc/config"} get transmission.@transmission[0].nice)" = "10" ]; then
		uci -q ${root_prefix:+-c "$root_prefix/etc/config"} set transmission.@transmission[0].nice='0'; changed=1
	fi
	if [ "$changed" -eq 1 ]; then
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit transmission 2>/dev/null || true
		[ -z "$root_prefix" ] && pidof transmission-daemon >/dev/null 2>&1 && [ -x /etc/init.d/transmission ] && /etc/init.d/transmission restart >/dev/null 2>&1 || true
		logger -t ark-transmission "Configuracoes de seguranca, desempenho Gigabit e blindagem uTP aplicadas no Transmission."
	fi
	return 0
}

# Limpeza de processos odhcp6c órfãos (PPID 1) para prevenir avalanches de recargas no netifd
ark_cleanup_dhcpv6_orphans() {
	[ -z "${ARK_ROOT:-}" ] || return 0
	local pid ppid="" cleaned=0
	for pid in $(pgrep -x odhcp6c 2>/dev/null || ps w 2>/dev/null | awk '/[o]dhcp6c/ {print $1}'); do
		case "$pid" in ''|*[!0-9]*) continue ;; esac
		ppid=""
		[ -f "/proc/$pid/status" ] && ppid="$(awk '/^PPid:/ {print $2; exit}' "/proc/$pid/status" 2>/dev/null || true)"
		if [ "$ppid" = "1" ]; then
			logger -t ark-anti-zombie "Encerrando processo odhcp6c orfao (PID $pid, PPID 1) para evitar loops de recarga..."
			kill -15 "$pid" 2>/dev/null || true
			sleep 1
			kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
			cleaned=$((cleaned + 1))
		fi
	done
	[ "$cleaned" -gt 0 ] && logger -t ark-anti-zombie "Total de processos odhcp6c orfaos encerrados: $cleaned"
	return 0
}

# Sanitizacao Canonica de Interfaces WAN6: so reescreve '@<parent>' quando pai e PPPoE e sem tunlink de tunel L3
ark_sanitize_wan6_config() {
	local sec="" claimed_parents="" proto parent_wan parent_proto z canonical_dev cur_dev cur_ifname reqaddr reqpfx norelease
	local root_prefix="${ARK_ROOT:-}" changed=0 fw_changed=0 is_leg=0 has_tunlink=0 tsec tproto parent_phys=""
	[ -f "${root_prefix}/etc/config/network" ] || return 0
	ark_is_satellite_or_ap && return 0
	ark_is_legacy_owrt && is_leg=1
	for sec in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		case "$sec" in wan6|wan_6|wan[0-9]*_6|wan[0-9]*6) ;; *) continue ;; esac
		proto="$(_ark_uci get "network.$sec.proto" || echo '')"
		[ "$proto" = "dhcpv6" ] || continue
		has_tunlink=0
		for tsec in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
			tproto="$(_ark_uci get "network.$tsec.proto" || echo '')"
			case "$tproto" in dslite|map|464xlat|6rd|6in4)
				[ "$(_ark_uci get "network.$tsec.tunlink" || echo '')" = "$sec" ] && { has_tunlink=1; break; } ;;
			esac
		done
		case "$sec" in
			wan6|wan_6) parent_wan="wan" ;;
			wan2*) parent_wan="wan2" ;;
			wan3*) parent_wan="wan3" ;;
			wan4*) parent_wan="wan4" ;;
			*) parent_wan="${sec%_6}"; parent_wan="${parent_wan%6}"; [ -n "$parent_wan" ] || parent_wan="wan" ;;
		esac
		if [ -z "$(_ark_uci get "network.$parent_wan")" ]; then
			[ "$parent_wan" = "wan" ] || [ "$has_tunlink" -eq 1 ] && continue
			_ark_uci delete "network.$sec"
			z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
			[ -n "$z" ] && { _ark_uci del_list "firewall.$z.network=$sec" 2>/dev/null || true; fw_changed=1; }
			changed=1; logger -t ark-network-sanitize "Interface IPv6 orfa $sec removida (WAN pai $parent_wan nao existe no network)."; continue
		fi
		case " $claimed_parents " in
			*" $parent_wan "*)
				[ "$has_tunlink" -eq 1 ] && continue
				_ark_uci delete "network.$sec"
				z="$(firewall_wan_zone_section 2>/dev/null || echo '')"
				[ -n "$z" ] && { _ark_uci del_list "firewall.$z.network=$sec" 2>/dev/null || true; fw_changed=1; }
				changed=1; logger -t ark-network-sanitize "Interface IPv6 duplicada $sec removida (dispositivo @$parent_wan ja reivindicado)."; continue ;;
			*) claimed_parents="$claimed_parents $parent_wan" ;;
		esac
		parent_proto="$(_ark_uci get "network.$parent_wan.proto" || echo '')"
		cur_dev="$(_ark_uci get "network.$sec.device" || echo '')"
		cur_ifname="$(_ark_uci get "network.$sec.ifname" || echo '')"
		if [ "$parent_proto" = "pppoe" ] && [ "$has_tunlink" -eq 0 ]; then
			canonical_dev="@${parent_wan}"
			if [ "$is_leg" = "1" ]; then
				[ "$cur_ifname" != "$canonical_dev" ] && { _ark_uci set "network.$sec.ifname=$canonical_dev"; changed=1; }
			elif [ "$cur_dev" != "$canonical_dev" ] || [ -n "$cur_ifname" ]; then
				_ark_uci set "network.$sec.device=$canonical_dev"
				_ark_uci delete "network.$sec.ifname" 2>/dev/null || true
				changed=1
			fi
		elif [ "$has_tunlink" -eq 1 ] || [ "$parent_proto" = "dslite" ] || [ "$parent_proto" = "map" ] || [ "$parent_proto" = "464xlat" ]; then
			if [ "$cur_dev" = "@${parent_wan}" ] || [ "$cur_ifname" = "@${parent_wan}" ]; then
				parent_phys="$(_ark_uci get "network.$parent_wan.ark_phys_port" || _ark_uci get "network.$parent_wan.device" || echo '')"
				case "$parent_phys" in ''|@*) [ -e "${root_prefix}/sys/class/net/wan" ] && parent_phys="wan" || { [ -e "${root_prefix}/sys/class/net/eth1" ] && parent_phys="eth1" || parent_phys=""; } ;; esac
				if [ -n "$parent_phys" ]; then
					[ "$is_leg" = "1" ] && _ark_uci set "network.$sec.ifname=$parent_phys" || { _ark_uci set "network.$sec.device=$parent_phys"; _ark_uci delete "network.$sec.ifname" 2>/dev/null || true; }
					changed=1
				fi
			fi
		fi
		reqaddr="$(_ark_uci get "network.$sec.reqaddress" || echo '')"
		[ -z "$reqaddr" ] && { _ark_uci set "network.$sec.reqaddress=try"; changed=1; }
		reqpfx="$(_ark_uci get "network.$sec.reqprefix" || echo '')"
		[ -z "$reqpfx" ] && { _ark_uci set "network.$sec.reqprefix=auto"; changed=1; }
		norelease="$(_ark_uci get "network.$sec.norelease" || echo '')"
		[ "$norelease" != "1" ] && { _ark_uci set "network.$sec.norelease=1"; changed=1; }
	done
	[ "$changed" -eq 1 ] && { _ark_uci commit network 2>/dev/null || true; logger -t ark-network-sanitize "Configuracao de rede WAN6 sanitizada com sucesso no UCI."; }
	[ "$fw_changed" -eq 1 ] && _ark_uci commit firewall 2>/dev/null || true
	return 0
}

ark_rfc9096_odhcpd_ok() {
	[ -z "$(_ark_uci get dhcp.lan.ra_prefer_old 2>/dev/null || true)" ] || return 1
	[ -z "$(_ark_uci get dhcp.lan.ra_useleasetime 2>/dev/null || true)" ] || return 1
	[ "$(_ark_uci get dhcp.odhcpd 2>/dev/null || true)" = "odhcpd" ] || return 1
	[ "$(_ark_uci get dhcp.odhcpd.piodir 2>/dev/null || true)" = "/tmp/odhcpd-piodir" ] || return 1
	[ "$(_ark_uci get dhcp.odhcpd.piofolder 2>/dev/null || true)" = "/tmp/odhcpd-piodir" ] || return 1
	[ "$(_ark_uci get dhcp.lan.max_preferred_lifetime 2>/dev/null || true)" = "45m" ] || return 1
	[ "$(_ark_uci get dhcp.lan.max_valid_lifetime 2>/dev/null || true)" = "90m" ] || return 1
	return 0
}

ark_sync_rfc9096_odhcpd() {
	_ark_uci delete dhcp.lan.ra_prefer_old 2>/dev/null || true
	_ark_uci delete dhcp.lan.ra_useleasetime 2>/dev/null || true
	_ark_uci set dhcp.odhcpd=odhcpd
	_ark_uci set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'
	_ark_uci set dhcp.odhcpd.piofolder='/tmp/odhcpd-piodir'
	_ark_uci set dhcp.lan.max_preferred_lifetime='45m'
	_ark_uci set dhcp.lan.max_valid_lifetime='90m'
	return 0
}

# Sanitizacao Canonica de IPv6 da LAN (compatibilidade Apple SLAAC e blindagem anti-colisao WAN)
ark_sanitize_lan_ipv6() {
	local flag pfx
	local root_prefix="${ARK_ROOT:-}"
	local dhcp_cfg="${root_prefix}/etc/config/dhcp"
	local net_cfg="${root_prefix}/etc/config/network"
	[ -f "$dhcp_cfg" ] || return 0
	ark_is_satellite_or_ap && return 0
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local changed_dhcp=0
	local changed_net=0
	# 1. Blindagem Apple iOS / SLAAC: apenas atua se o modo IPv6 estiver ativo como servidor de RA
	local cur_ra="$($uci_cmd get dhcp.lan.ra || echo 'disabled')"
	local ipv6_mode="$($uci_cmd get equipe_dashboard.ipv6.mode || echo '')"
	if [ "$cur_ra" = "server" ] && [ "$ipv6_mode" != "ipv4_only" ]; then
		for flag in $($uci_cmd get dhcp.lan.ra_flags); do
			if [ "$flag" = "managed-config" ]; then
				$uci_cmd del_list dhcp.lan.ra_flags='managed-config'
				changed_dhcp=1
			fi
		done
		if ! $uci_cmd get dhcp.lan.ra_flags | grep -q 'other-config'; then
			$uci_cmd add_list dhcp.lan.ra_flags='other-config'
			changed_dhcp=1
		fi
		if [ "$($uci_cmd get dhcp.lan.ra_slaac)" != "1" ]; then
			$uci_cmd set dhcp.lan.ra_slaac='1'
			changed_dhcp=1
		fi
		if [ "$($uci_cmd get dhcp.lan.ra_default)" != "1" ]; then
			$uci_cmd set dhcp.lan.ra_default='1'
			changed_dhcp=1
		fi
		if ! ark_rfc9096_odhcpd_ok; then
			ark_sync_rfc9096_odhcpd
			changed_dhcp=1
		fi
		if [ "$($uci_cmd get dhcp.lan.ra_mininterval)" != "20" ] || [ "$($uci_cmd get dhcp.lan.ra_maxinterval)" != "60" ]; then
			$uci_cmd set dhcp.lan.ra_mininterval='20'
			$uci_cmd set dhcp.lan.ra_maxinterval='60'
			changed_dhcp=1
		fi
	fi
	# 2. Expurga prefixos estaticos de WAN PPPoE indevidamente atribuidos a bridge LAN
	if [ -f "$net_cfg" ]; then
		local lan_ip6_entries="$($uci_cmd get network.lan.ip6addr || true)"
		for pfx in $lan_ip6_entries; do
			case "$pfx" in
				*feca:e2a2*|*FECA:E2A2*)
					$uci_cmd del_list network.lan.ip6addr="$pfx" 2>/dev/null || true
					if [ "$($uci_cmd get network.lan.ip6addr 2>/dev/null)" = "$pfx" ]; then
						$uci_cmd delete network.lan.ip6addr 2>/dev/null || true
					fi
					changed_net=1
					logger -t ark-ipv6-sanitize "Prefixo de WAN '$pfx' removido da interface LAN para evitar blackhole."
					;;
			esac
		done
	fi
	if [ "$changed_dhcp" -eq 1 ]; then
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
		[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
		logger -t ark-ipv6-sanitize "Flags de Router Advertisement (SLAAC) sanitizadas para compatibilidade Apple iOS/macOS."
	fi
	if [ "$changed_net" -eq 1 ]; then
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
	fi
	return 0
}

# Normaliza enderecos/prefixos IPv6 GUA (inclusive comprimidos com '::', ex: 2001:db8::1) para os 4 primeiros hextetos canonicos (xxxx:xxxx:xxxx:xxxx)
ark_ipv6_expand_prefix64() {
	awk '
	{
		addr = tolower($0)
		sub(/\/.*/, "", addr)
		sub(/%.*/, "", addr)
		if (addr !~ /^[23][0-9a-f]*:/) next
		if (index(addr, "::") > 0) {
			pos = index(addr, "::")
			left = substr(addr, 1, pos - 1)
			right = substr(addr, pos + 2)
			nl = (left == "") ? 0 : split(left, L, ":")
			nr = (right == "") ? 0 : split(right, R, ":")
			missing = 8 - (nl + nr)
			if (missing < 0) next
			k = 0
			for (i = 1; i <= nl; i++) H[++k] = L[i]
			for (i = 1; i <= missing; i++) H[++k] = "0"
			for (i = 1; i <= nr; i++) H[++k] = R[i]
		} else {
			k = split(addr, H, ":")
		}
		if (k < 4) next
		for (i = 1; i <= 4; i++) {
			h = H[i]
			while (length(h) < 4) h = "0" h
			H[i] = h
		}
		print H[1] ":" H[2] ":" H[3] ":" H[4]
	}'
}

ark_has_active_device_limits() {
	local sec en dl ul
	for sec in $(_ark_nat_uci show equipe_devices 2>/dev/null | sed -n 's/^equipe_devices\.\([^.=]*\)=device$/\1/p'); do
		en="$(_ark_nat_uci get "equipe_devices.$sec.limit_enabled" 2>/dev/null || echo 0)"
		[ "$en" = "1" ] || continue
		dl="$(_ark_nat_uci get "equipe_devices.$sec.limit_down" 2>/dev/null || echo 0)"
		ul="$(_ark_nat_uci get "equipe_devices.$sec.limit_up" 2>/dev/null || echo 0)"
		case "$dl" in ''|*[!0-9]*) dl=0 ;; esac
		case "$ul" in ''|*[!0-9]*) ul=0 ;; esac
		if [ "$dl" -gt 0 ] || [ "$ul" -gt 0 ]; then
			return 0
		fi
	done
	return 1
}

# Autolimpeza inteligente e blindagem contra prefixos IPv6 antigos presos na br-lan a cada rediscagem PPPoE
ark_ipv6_prefix_hygiene() {
	local root_prefix="${ARK_ROOT:-}"
	[ -z "$root_prefix" ] || [ "${ARK_IPV6_HYGIENE_TEST:-0}" = "1" ] || return 0
	ark_is_satellite_or_ap && return 0
	local ts_file="${root_prefix}/tmp/ark-ipv6-hygiene-core.ts" now_s prev_s
	local force_run=0
	[ "${ARK_IPV6_HYGIENE_FORCE:-0}" = "1" ] && force_run=1
	[ "${1:-}" = "--force" ] && force_run=1
	now_s="$(date +%s 2>/dev/null || echo 0)"
	prev_s="$(cat "$ts_file" 2>/dev/null || echo 0)"
	case "$now_s" in ''|*[!0-9]*) now_s=0 ;; esac
	case "$prev_s" in ''|*[!0-9]*) prev_s=0 ;; esac
	if [ "$force_run" != "1" ] && [ "$now_s" -gt 0 ] && [ "$prev_s" -gt 0 ] && [ "$((now_s - prev_s))" -ge 0 ] && [ "$((now_s - prev_s))" -lt 3 ]; then
		return 0
	fi
	printf '%s\n' "$now_s" > "$ts_file" 2>/dev/null || true
	local purged=0
	local b_dev ppp_path ppp_dev gw StaticHasRoutes
	# 1. Blinda bridges LAN/Guest contra Router Advertisements externos (ex: Smart TV / Thread Border Router)
	for b_dev in br-lan br-guest; do
		if [ -f "${root_prefix}/proc/sys/net/ipv6/conf/$b_dev/accept_ra" ]; then
			echo 0 > "${root_prefix}/proc/sys/net/ipv6/conf/$b_dev/accept_ra" 2>/dev/null || true
		fi
	done
	# 2. Blinda interfaces PPPoE contra rota default 'proto ra' sem filtro de origem na tabela main
	for ppp_path in "${root_prefix}/sys/class/net"/pppoe-*; do
		[ -e "$ppp_path" ] || continue
		ppp_dev="${ppp_path##*/}"
		if [ -f "${root_prefix}/proc/sys/net/ipv6/conf/$ppp_dev/accept_ra" ]; then
			echo 0 > "${root_prefix}/proc/sys/net/ipv6/conf/$ppp_dev/accept_ra" 2>/dev/null || true
		fi
		StaticHasRoutes="$(ip -6 route show default dev "$ppp_dev" proto static 2>/dev/null | head -n 1)"
		if [ -n "$StaticHasRoutes" ]; then
			gw="$(printf '%s\n' "$StaticHasRoutes" | awk '/via / {for(i=1;i<=NF;i++) if($i=="via") {print $(i+1); exit}}')"
			if [ -n "$gw" ]; then
				ip -6 route replace default via "$gw" dev "$ppp_dev" table 253 2>/dev/null || true
				if ! ip -6 rule show 2>/dev/null | grep -q '^32767:.*iif lo'; then
					ip -6 rule del prio 32767 2>/dev/null || true
					ip -6 rule add iif lo lookup 253 prio 32767 2>/dev/null || true
				fi
			fi
			if ip -6 route show default dev "$ppp_dev" proto ra 2>/dev/null | grep -q 'default'; then
				ip -6 route del default dev "$ppp_dev" proto ra 2>/dev/null || true
				purged=1
			fi
		fi
	done
	# 3. Coleta os prefixos GUA /64 legitimamente ativos na interface lan (via netifd ubus)
	local active_gua_pfxs=""
	if command -v ubus >/dev/null 2>&1 && command -v jsonfilter >/dev/null 2>&1; then
		active_gua_pfxs="$(ubus call network.interface.lan status 2>/dev/null \
			| jsonfilter -e '@["ipv6-prefix-assignment"][*].address' -e '@["ipv6-address"][*].address' 2>/dev/null \
			| ark_ipv6_expand_prefix64 | sort -u | tr '\n' ' ' | sed 's/ $//')"
	fi
	# 4. Remove imediatamente qualquer endereco IPv6 GUA 'deprecated' na br-lan
	local dep_ip
	for dep_ip in $(ip -6 -o addr show dev br-lan scope global deprecated 2>/dev/null | awk '{print $4}'); do
		[ -n "$dep_ip" ] || continue
		ip -6 addr del "$dep_ip" dev br-lan 2>/dev/null || true
		purged=1
	done
	# 5. Se ha prefixo GUA ativo na LAN, expurga enderecos, rotas e vizinhos (neigh) de sessoes PPPoE antigas
	if [ -n "$active_gua_pfxs" ]; then
		local addr_cidr addr_p4 pfx_ok a_p4 rt_pfx n_ip
		for addr_cidr in $(ip -6 -o addr show dev br-lan scope global 2>/dev/null | awk '{print $4}' | grep -iE '^[23][0-9a-f]*:'); do
			addr_p4="$(printf '%s\n' "$addr_cidr" | ark_ipv6_expand_prefix64)"
			[ -n "$addr_p4" ] || continue
			pfx_ok=0
			for a_p4 in $active_gua_pfxs; do
				[ "$addr_p4" = "$a_p4" ] && { pfx_ok=1; break; }
			done
			if [ "$pfx_ok" -eq 0 ]; then
				ip -6 addr del "$addr_cidr" dev br-lan 2>/dev/null || true
				purged=1
			fi
		done
		for rt_pfx in $(ip -6 route show dev br-lan 2>/dev/null | awk '/^[23][0-9a-fA-F]*:/ {print $1}'); do
			addr_p4="$(printf '%s\n' "$rt_pfx" | ark_ipv6_expand_prefix64)"
			[ -n "$addr_p4" ] || continue
			pfx_ok=0
			for a_p4 in $active_gua_pfxs; do
				[ "$addr_p4" = "$a_p4" ] && { pfx_ok=1; break; }
			done
			if [ "$pfx_ok" -eq 0 ]; then
				ip -6 route del "$rt_pfx" dev br-lan 2>/dev/null || true
				purged=1
			fi
		done
		for n_ip in $(ip -6 neigh show dev br-lan 2>/dev/null | awk '/^[23][0-9a-fA-F]*:/ {print $1}'); do
			addr_p4="$(printf '%s\n' "$n_ip" | ark_ipv6_expand_prefix64)"
			[ -n "$addr_p4" ] || continue
			pfx_ok=0
			for a_p4 in $active_gua_pfxs; do
				[ "$addr_p4" = "$a_p4" ] && { pfx_ok=1; break; }
			done
			if [ "$pfx_ok" -eq 0 ]; then
				ip -6 neigh del "$n_ip" dev br-lan 2>/dev/null || true
				purged=1
			fi
		done
		# 5b. RFC 9096 §3.5: NUNCA apagar /tmp/odhcpd-piodir/*; ignorar PIOs expirados (time <= now)
		# e deduplicar recargas pela assinatura deterministica de PIOs obsoletos ativos.
		local pio_dir="${root_prefix}/tmp/odhcpd-piodir"
		local stale_sig_file="${root_prefix}/tmp/ark-ipv6-stale-pios.sig"
		if [ -d "$pio_dir" ]; then
			local pio_file pio_pfx stale_list="" stale_sig="" prev_stale_sig=""
			for pio_file in "$pio_dir"/*; do
				[ -f "$pio_file" ] || continue
				for pio_pfx in $(awk -v now="$now_s" 'BEGIN{RS="}"}
					match($0, /"prefix"[ \t\r\n]*:[ \t\r\n]*"[^"]+"/) {
						s = substr($0, RSTART, RLENGTH)
						sub(/^"prefix"[ \t\r\n]*:[ \t\r\n]*"/, "", s); sub(/"$/, "", s)
						t = -1
						if (match($0, /(^|[^a-zA-Z0-9_])"?time"?[ \t\r\n]*[:=][ \t\r\n]*"?[0-9]+"?/)) {
							ts = substr($0, RSTART, RLENGTH)
							sub(/^.*[:=][ \t\r\n]*"?/, "", ts); sub(/"$/, "", ts)
							t = ts + 0
						}
						if (t < 0 || now <= 0 || t > now) print s
					}' "$pio_file" 2>/dev/null | ark_ipv6_expand_prefix64); do
					local pio_match=0
					for a_p4 in $active_gua_pfxs; do
						[ "$pio_pfx" = "$a_p4" ] && { pio_match=1; break; }
					done
					[ "$pio_match" -eq 0 ] && stale_list="${stale_list}${stale_list:+ }${pio_pfx}"
				done
			done
			stale_sig="$(printf '%s\n' "$stale_list" | tr ' ' '\n' | grep ':' | sort -u | tr '\n' ' ' | sed 's/ $//')"
			prev_stale_sig="$(cat "$stale_sig_file" 2>/dev/null || true)"
			if [ -n "$stale_sig" ]; then
				if [ "$stale_sig" != "$prev_stale_sig" ] || [ "$force_run" = "1" ]; then
					printf '%s\n' "$stale_sig" > "$stale_sig_file" 2>/dev/null || true
					purged=1
				fi
			elif [ -f "$stale_sig_file" ]; then
				rm -f "$stale_sig_file" 2>/dev/null || true
			fi
		fi
	fi
	local prev_pfxs="$(cat "${root_prefix}/tmp/ark-active-lan-v6pfx" 2>/dev/null || true)"
	if [ -n "$active_gua_pfxs" ] && [ "$active_gua_pfxs" != "$prev_pfxs" ]; then
		printf '%s\n' "$active_gua_pfxs" > "${root_prefix}/tmp/ark-active-lan-v6pfx" 2>/dev/null || true
		purged=1
	fi
	if [ "$purged" -eq 1 ]; then
		if [ -x "${root_prefix}/etc/init.d/odhcpd" ]; then
			"${root_prefix}/etc/init.d/odhcpd" reload >/dev/null 2>&1 || true
		elif [ -z "$root_prefix" ]; then
			killall -HUP odhcpd >/dev/null 2>&1 || true
		fi
		logger -t ark-ipv6-hygiene "Autolimpeza IPv6 executada na br-lan com preservacao RFC 9096 de odhcpd-piodir (prefixo ativo: ${active_gua_pfxs:-nenhum})."
	fi
	return 0
}


# Auto-ativacao inteligente de radios Wi-Fi de fabrica com preservacao estrita de escolha do usuario
ark_auto_enable_factory_wifi() {
	local r
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local user_disabled="$($uci_cmd get equipe_dashboard.main.wifi_user_disabled 2>/dev/null || echo 0)"
	if [ "$user_disabled" = "1" ]; then
		return 0
	fi
	local w_cfg="${root_prefix}/etc/config/wireless"
	[ -f "$w_cfg" ] || return 0
	local total_radios=0
	local disabled_radios=0
	for r in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-device$/\1/p'); do
		total_radios=$((total_radios + 1))
		local dis="$($uci_cmd get "wireless.$r.disabled" || echo 0)"
		[ "$dis" = "1" ] && disabled_radios=$((disabled_radios + 1))
	done
	if [ "$total_radios" -gt 0 ] && [ "$total_radios" -eq "$disabled_radios" ]; then
		for r in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-device$/\1/p'); do
			$uci_cmd set "wireless.$r.disabled=0"
		done
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit wireless 2>/dev/null || true
		logger -t ark-wifi-guard "Radios Wi-Fi ativados do padrao virgem de fabrica do OpenWrt ($total_radios radios habilitados)."
		if [ -z "$root_prefix" ] && ! ark_qca_coldboot_busy; then
			(sleep 1; wifi reload >/dev/null 2>&1 || wifi up >/dev/null 2>&1 || true; rm -f "${ARK_ROOT}/tmp"/ark-stations-cache.* "${ARK_ROOT}/tmp"/ark-hw-cache.* 2>/dev/null || true) </dev/null >/dev/null 2>&1 &
		fi
		return 0
	fi
	return 1
}

# Verifica se o driver Ethernet do kernel suporta o MTU solicitado (ex: Baby Jumbo 1508 vs ag71xx hw max 1500)
ark_dev_supports_mtu() {
	local dev_name="$1"
	local req_mtu="${2:-1508}"
	local root_prefix="${ARK_ROOT:-}"
	[ -n "$dev_name" ] || return 1
	[ -n "$root_prefix" ] && [ "${ARK_TEST_DEV_MTU:-0}" != "1" ] && return 0
	[ "$req_mtu" -le 1500 ] 2>/dev/null && return 0
	local base_dev="${dev_name%%.*}"
	local net_sys="${root_prefix}/sys/class/net/$base_dev"
	[ -d "$net_sys" ] || return 0
	if [ -r "$net_sys/device/uevent" ]; then
		if grep -qE '^DRIVER=(ag71xx|fec)$' "$net_sys/device/uevent" 2>/dev/null; then
			return 1
		fi
	fi
	local max_k_mtu="$(ip -d link show "$base_dev" 2>/dev/null | sed -n 's/.*maxmtu \([0-9][0-9]*\).*/\1/p' | head -n 1)"
	if [ -n "$max_k_mtu" ] && [ "$req_mtu" -gt "$max_k_mtu" ] 2>/dev/null; then
		return 1
	fi
	local orig_mtu="$(cat "$net_sys/mtu" 2>/dev/null || echo 1500)"
	if [ -n "$orig_mtu" ] && [ "$orig_mtu" -ge "$req_mtu" ] 2>/dev/null; then
		return 0
	fi
	if ip link set "$base_dev" mtu "$req_mtu" 2>/dev/null; then
		if [ -n "$orig_mtu" ] && [ "$orig_mtu" != "$req_mtu" ]; then
			ip link set "$base_dev" mtu "$orig_mtu" 2>/dev/null || true
		fi
		return 0
	fi
	[ -n "$orig_mtu" ] && ip link set "$base_dev" mtu "$orig_mtu" 2>/dev/null || true
	return 1
}

# Consolidacao e Blindagem de MTU em secoes config device (Baby Jumbo 1508 / Padrao 1500)
# Elimina secoes duplicadas para a mesma porta fisica (e sub-interface VLAN 802.1Q se houver) e garante aplicacao no kernel e UCI.
_ark_set_single_device_mtu() {
	local s
	local dev_name="$1"
	local target_mtu="${2:-1508}"
	[ -n "$dev_name" ] || return 1
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local matched_sections=""
	local mac_to_keep=""
	local primary_sec=""
	for s in $($uci_cmd show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$($uci_cmd get "network.$s.name")" = "$dev_name" ]; then
			matched_sections="$matched_sections $s"
			local m="$($uci_cmd get "network.$s.macaddr")"
			[ -n "$m" ] && [ -z "$mac_to_keep" ] && mac_to_keep="$m"
		fi
	done
	# Em OpenWrt legado swconfig (ex: 19.07 ag71xx), secoes config device com type=8021q para eth0/eth0.X
	# conflitam com a VLAN implicita do switch0 no netifd e impedem o pppd de subir.
	if [ -z "$root_prefix" ] && is_swconfig; then
		case "$dev_name" in
			eth0|eth0.*)
				for s in $matched_sections; do
					$uci_cmd delete "network.$s"
				done
				uci commit network 2>/dev/null || true
				if [ "$(cat "/sys/class/net/$dev_name/mtu" 2>/dev/null)" != "$target_mtu" ]; then
					ip link set "$dev_name" mtu "$target_mtu" 2>/dev/null || true
				fi
				return 0
				;;
		esac
	fi
	if [ -n "$matched_sections" ]; then
		local is_first=1
		for s in $matched_sections; do
			if [ "$is_first" = 1 ]; then
				primary_sec="$s"
				is_first=0
			else
				$uci_cmd delete "network.$s"
			fi
		done
	else
		$uci_cmd add network device >/dev/null 2>&1
		primary_sec="@device[-1]"
		$uci_cmd set "network.$primary_sec.name=$dev_name"
	fi
	$uci_cmd set "network.$primary_sec.name=$dev_name"
	$uci_cmd set "network.$primary_sec.mtu=$target_mtu"
	case "$dev_name" in
		*.*)
			local base_if="${dev_name%%.*}"
			local vid_id="${dev_name#*.}"
			case "$vid_id" in
				''|*[!0-9]*) ;;
				*)
					[ -n "$($uci_cmd get "network.$primary_sec.type")" ] || $uci_cmd set "network.$primary_sec.type=8021q"
					[ -n "$($uci_cmd get "network.$primary_sec.ifname")" ] || $uci_cmd set "network.$primary_sec.ifname=$base_if"
					[ -n "$($uci_cmd get "network.$primary_sec.vid")" ] || $uci_cmd set "network.$primary_sec.vid=$vid_id"
					;;
			esac
			;;
	esac
	[ -n "$mac_to_keep" ] && $uci_cmd set "network.$primary_sec.macaddr=$mac_to_keep"
	uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
	if [ -n "$root_prefix" ] && [ -f "$root_prefix/sys/class/net/$dev_name/mtu" ]; then
		printf '%s\n' "$target_mtu" > "$root_prefix/sys/class/net/$dev_name/mtu" 2>/dev/null || true
	elif [ -z "$root_prefix" ] && [ "$(cat "/sys/class/net/$dev_name/mtu" 2>/dev/null)" != "$target_mtu" ]; then
		ip link set "$dev_name" mtu "$target_mtu" 2>/dev/null || true
	fi
}

ark_ensure_phys_device_mtu() {
	local s
	local phys_dev="$1"
	local target_mtu="${2:-1508}"
	[ -n "$phys_dev" ] || return 1
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	# Se phys_dev for uma VLAN 802.1Q (ex: eth1.10 ou device com option ifname), aplica na porta fisica pai primeiro e depois na VLAN (manual netifd OpenWrt)
	local parent_dev=""
	case "$phys_dev" in
		*.*) parent_dev="${phys_dev%%.*}" ;;
		*)
			for s in $($uci_cmd show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
				if [ "$($uci_cmd get "network.$s.name")" = "$phys_dev" ]; then
					parent_dev="$($uci_cmd get "network.$s.ifname")"
					break
				fi
			done
			;;
	esac
	if [ "$target_mtu" -gt 1500 ] 2>/dev/null && ! ark_dev_supports_mtu "${parent_dev:-$phys_dev}" "$target_mtu"; then
		[ -n "$parent_dev" ] && [ "$parent_dev" != "$phys_dev" ] && _ark_set_single_device_mtu "$parent_dev" 1500
		_ark_set_single_device_mtu "$phys_dev" 1500
		return 1
	fi
	if [ -n "$parent_dev" ] && [ "$parent_dev" != "$phys_dev" ]; then
		_ark_set_single_device_mtu "$parent_dev" "$target_mtu"
	fi
	_ark_set_single_device_mtu "$phys_dev" "$target_mtu"
}

# Garante TCP MSS Clamping dinamico por rota (mtu_fix=1) nas zonas WAN e VPN (wireguard, zerotier, tailscale)
ark_ensure_wan_mtu_fix() {
	local z z_name
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local changed=0
	for z in $($uci_cmd show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)=zone$/\1/p'); do
		z_name="$($uci_cmd get "firewall.$z.name" 2>/dev/null || echo '')"
		case "$z_name" in
			wan*|wireguard|zerotier|tailscale|amneziawg*|clat*|vpn*)
				if [ "$($uci_cmd get "firewall.$z.mtu_fix" 2>/dev/null || echo '')" != "1" ]; then
					$uci_cmd set "firewall.$z.mtu_fix=1"
					changed=1
				fi
				;;
		esac
	done
	if [ "$changed" = 1 ]; then
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit firewall 2>/dev/null || true
		[ -z "$root_prefix" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	fi
}

# Sondagem ativa de Path MTU (PMTUD) com pacote Don't Fragment (DF) em IPv4 e IPv6
# Descobre o teto exato da conexao (1500, 1492, 1480, 1460, 1428, 1420, 1380, 1280 ou ate 2000)
ark_probe_path_mtu() {
	local iface="${1:-wan}" custom_target="${2:-}" root_prefix="${ARK_ROOT:-}"
	local dev="" proto if_mtu target h has_ping_df=0 has_tr=0 cand out extracted best_mtu="" test_candidates cache_f
	case "$iface" in ''|*[!A-Za-z0-9_.-]*|..*|*-*) [ "${iface#-}" = "$iface" ] || return 1; case "$iface" in ''|*[!A-Za-z0-9_.-]*|*..*) return 1 ;; esac ;; esac
	proto="$(_ark_nat_uci get "network.$iface.proto" 2>/dev/null || true)"
	local def_mtu=1500
	case "$proto" in pppoe|pppoa) def_mtu=1492 ;; dslite|map) def_mtu=1460 ;; 464xlat|6rd|6in4) def_mtu=1480 ;; esac
	if [ -n "$root_prefix" ] && [ "${ARK_MTU_PROBE_TEST:-0}" != "1" ] && [ ! -d "/sys/class/net" ]; then
		local cached_mtu
		cached_mtu="$(cat "${root_prefix}/tmp/ark-mtu-probed-$iface" 2>/dev/null || echo '')"
		[ -n "$cached_mtu" ] && { printf '%s' "$cached_mtu"; return 0; }
		printf '%s' "$def_mtu"
		return 0
	fi
	case "$proto" in
		pppoe) dev="pppoe-$iface" ;;
		dslite) dev="ds-$iface" ;;
		map) dev="map-$iface" ;;
		464xlat) dev="464-$iface" ;;
		6rd) dev="6rd-$iface" ;;
		6in4) dev="6in4-$iface" ;;
		*) dev="$(_ark_nat_uci get "network.$iface.device" 2>/dev/null || _ark_nat_uci get "network.$iface.ifname" 2>/dev/null || true)" ;;
	esac
	[ -n "$dev" ] || dev="$iface"
	if_mtu="$(cat "${root_prefix}/sys/class/net/$dev/mtu" 2>/dev/null || cat "/sys/class/net/$dev/mtu" 2>/dev/null || echo "$def_mtu")"
	case "$if_mtu" in ''|*[!0-9]*) if_mtu="$def_mtu" ;; esac
	if command -v ping >/dev/null 2>&1 && ping -4 -M do -c 1 -W 1 127.0.0.1 >/dev/null 2>&1; then has_ping_df=1; fi
	command -v traceroute >/dev/null 2>&1 && has_tr=1
	target="$custom_target"
	if [ -z "$target" ]; then
		for h in 1.1.1.1 8.8.8.8 9.9.9.9; do
			if [ "$has_ping_df" = "1" ]; then
				ping -4 -M do -I "$dev" -c 1 -W 1 "$h" >/dev/null 2>&1 && { target="$h"; break; }
			elif [ "$has_tr" = "1" ]; then
				out="$(traceroute -4 -i "$dev" -n -q 1 -w 1 -m 2 "$h" 64 2>&1)"
				if printf '%s\n' "$out" | grep -E '^[[:space:]]*[12][[:space:]]+' | grep -Eq '[0-9]+(\.[0-9]+)?[[:space:]]*ms'; then target="$h"; break; fi
			fi
		done
	fi
	cache_f="${root_prefix}/tmp/ark-mtu-probed-$iface"
	mkdir -p "${root_prefix}/tmp" 2>/dev/null || true
	if [ -z "$target" ] || { [ "$has_ping_df" = "0" ] && [ "$has_tr" = "0" ]; }; then
		best_mtu="$def_mtu"
		printf '%s\n' "$best_mtu" > "${cache_f}.$$.tmp" 2>/dev/null && mv -f "${cache_f}.$$.tmp" "$cache_f" 2>/dev/null || true
		printf '%s' "$best_mtu"
		return 0
	fi
	test_candidates="1500 1492 1480 1460 1428 1420 1380 1280"
	[ "$if_mtu" -ge 2000 ] 2>/dev/null && test_candidates="2000 $test_candidates"
	for cand in $test_candidates; do
		[ "$cand" -le "$if_mtu" ] 2>/dev/null || continue
		if [ "$has_ping_df" = "1" ]; then
			if ping -4 -M do -I "$dev" -s "$((cand - 28))" -c 1 -W 1 "$target" >/dev/null 2>&1; then best_mtu="$cand"; break; fi
			continue
		fi
		out="$(traceroute -4 -i "$dev" -F -n -q 1 -w 1 -m 2 "$target" "$cand" 2>&1)"
		extracted="$(printf '%s\n' "$out" | sed -n 's/.*!F-\([0-9][0-9]*\).*/\1/p' | head -n 1)"
		if [ -n "$extracted" ] && [ "$extracted" -ge 1280 ] && [ "$extracted" -le "$if_mtu" ] 2>/dev/null; then best_mtu="$extracted"; break; fi
		printf '%s\n' "$out" | grep -q '!F' && continue
		if printf '%s\n' "$out" | grep -E '^[[:space:]]*[12][[:space:]]+' | grep -v '!F' | grep -Eq '[0-9]+(\.[0-9]+)?[[:space:]]*ms'; then best_mtu="$cand"; break; fi
	done
	[ -n "$best_mtu" ] || best_mtu="$def_mtu"
	printf '%s\n' "$best_mtu" > "${cache_f}.$$.tmp" 2>/dev/null && mv -f "${cache_f}.$$.tmp" "$cache_f" 2>/dev/null || true
	printf '%s' "$best_mtu"
	return 0
}
ark_get_min_wan_mtu() {
	local mode="${1:-all}" root_prefix="${ARK_ROOT:-}" min_wan_mtu="" w proto w_mtu u_mtu man_mtu w_dev k_mtu p_mtu map_type
	for w in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		case "$w" in *_modem|*_mgmt|loopback|lan|guest) continue ;; esac
		proto="$(_ark_uci get "network.$w.proto" 2>/dev/null || true)"
		case "$w" in
			wan6|wan_6|wan[0-9]*6|wan[0-9]*_6) [ "$mode" = "ipv6_ra" ] || continue ;;
			wan|wan[0-9]*|wan_4|wan[0-9]*_4|wwan|wwan[0-9]*|ark_clat*) ;;
			*) case "$proto" in dslite|map|464xlat|6rd|6in4) ;; *) continue ;; esac ;;
		esac
		[ "$(_ark_uci get "network.$w.auto" 2>/dev/null || echo 1)" = "0" ] && continue
		[ "$(_ark_uci get "network.$w.disabled" 2>/dev/null || echo 0)" = "1" ] && continue
		if [ "$mode" = "ipv6_ra" ]; then
			case "$proto" in dslite|map|464xlat) continue ;; esac
		fi
		w_mtu=""
		u_mtu="$(_ark_uci get "network.$w.mtu" 2>/dev/null || true)"
		man_mtu="$(_ark_uci get "equipe_dashboard.wan_profiles.${w}_manual_mtu" 2>/dev/null || true)"
		[ -n "$man_mtu" ] && u_mtu="$man_mtu"
		case "$proto" in
			pppoe|pppoa)
				[ -f "${root_prefix}/sys/class/net/${proto}-$w/mtu" ] && w_mtu="$(cat "${root_prefix}/sys/class/net/${proto}-$w/mtu" 2>/dev/null)" || { [ -f "${root_prefix}/tmp/ark-mtu-probed-$w" ] && w_mtu="$(cat "${root_prefix}/tmp/ark-mtu-probed-$w" 2>/dev/null)"; }
				case "$u_mtu" in ''|*[!0-9]*) ;; *) case "$w_mtu" in ''|*[!0-9]*) w_mtu="$u_mtu" ;; *) [ "$u_mtu" -lt "$w_mtu" ] && w_mtu="$u_mtu" ;; esac ;; esac
				[ -n "$w_mtu" ] || w_mtu=1492 ;;
			dslite)
				case "$u_mtu" in ''|*[!0-9]*) ;; *) [ "$u_mtu" -lt 1500 ] && w_mtu="$u_mtu" ;; esac
				[ -n "$w_mtu" ] || [ ! -f "${root_prefix}/sys/class/net/ds-$w/mtu" ] || w_mtu="$(cat "${root_prefix}/sys/class/net/ds-$w/mtu" 2>/dev/null)"
				[ -n "$w_mtu" ] || w_mtu=1460 ;;
			map)
				case "$u_mtu" in ''|*[!0-9]*) ;; *) [ "$u_mtu" -lt 1500 ] && w_mtu="$u_mtu" ;; esac
				if [ -z "$w_mtu" ]; then
					map_type="$(_ark_uci get "network.$w.type" 2>/dev/null | tr 'A-Z' 'a-z')"
					case "$map_type" in map-t|mapt) w_mtu=1480 ;; *) w_mtu=1460 ;; esac
				fi ;;
			464xlat|6rd|6in4)
				case "$u_mtu" in ''|*[!0-9]*) ;; *) [ "$u_mtu" -lt 1500 ] && w_mtu="$u_mtu" ;; esac
				[ -n "$w_mtu" ] || w_mtu=1480 ;;
			dhcp|dhcpv6|static|qmi|mbim|ncm|wwan|3g|modemmanager)
				w_mtu="$u_mtu"
				[ -z "$w_mtu" ] && [ -f "${root_prefix}/tmp/ark-mtu-probed-$w" ] && { p_mtu="$(cat "${root_prefix}/tmp/ark-mtu-probed-$w" 2>/dev/null)"; [ -n "$p_mtu" ] && [ "$p_mtu" -ge 1280 ] 2>/dev/null && w_mtu="$p_mtu"; }
				if [ -z "$w_mtu" ]; then
					w_dev="$(_ark_uci get "network.$w.device" || _ark_uci get "network.$w.ifname")"
					case "$w_dev" in @*) w_dev="$(_ark_uci get "network.${w_dev#@}.device" || _ark_uci get "network.${w_dev#@}.ifname" || true)" ;; esac
					[ -n "$w_dev" ] && [ -f "${root_prefix}/sys/class/net/$w_dev/mtu" ] && { k_mtu="$(cat "${root_prefix}/sys/class/net/$w_dev/mtu" 2>/dev/null)"; case "$k_mtu" in ''|*[!0-9]*) ;; *) [ "$k_mtu" -ge 1280 ] && [ "$k_mtu" -lt 1500 ] && w_mtu="$k_mtu" ;; esac; }
				fi
				[ -n "$w_mtu" ] || w_mtu=1500 ;;
			*) continue ;;
		esac
		case "$w_mtu" in ''|*[!0-9]*) w_mtu=1500 ;; esac
		[ "$w_mtu" -ge 1280 ] 2>/dev/null && { [ -z "$min_wan_mtu" ] || [ "$w_mtu" -lt "$min_wan_mtu" ]; } && min_wan_mtu="$w_mtu"
	done
	printf '%s' "${min_wan_mtu:-1500}"
}
ark_optimal_wg_mtu() {
	local min_wan_mtu w prof media opt_mtu
	min_wan_mtu="$(ark_get_min_wan_mtu)"
	for w in wan wan1 wan2 wwan; do
		prof="$(_ark_uci get "equipe_dashboard.wan_profiles.$w" 2>/dev/null || true)"
		media="$(ark_wan_get_media "$w" 2>/dev/null || echo auto)"
		case "$prof" in mobile_starlink|starlink|lte|5g) printf '1380'; return 0 ;; esac
		case "$media" in starlink_leo|lte_5g_fwa) printf '1380'; return 0 ;; esac
	done
	if [ "$(_ark_uci get equipe_dashboard.main.starlink_mode 2>/dev/null)" = "1" ] || \
	   [ "$(_ark_uci get starlink_telemetry.global.enabled 2>/dev/null)" = "1" ] || \
	   [ "$min_wan_mtu" -le 1460 ] 2>/dev/null; then printf '1380'; return 0; fi
	opt_mtu=$((min_wan_mtu - 80))
	[ "$opt_mtu" -gt 1420 ] && opt_mtu=1420
	[ "$opt_mtu" -lt 1280 ] && opt_mtu=1280
	printf '%s' "$opt_mtu"
}
ark_sync_lan_ipv6_ra_mtu() {
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	[ -f "${root_prefix}/etc/config/dhcp" ] || [ -f /etc/config/dhcp ] || return 0
	ark_is_satellite_or_ap && return 0
	local min_wan_mtu opt_wg_mtu cur_ra_mtu wg_if cur_wg_mtu net_changed=0 lan_ra lan_ign
	min_wan_mtu="$(ark_get_min_wan_mtu ipv6_ra)"
	local ra_target="$min_wan_mtu"
	[ "$ra_target" -gt 1500 ] 2>/dev/null && ra_target=1500
	lan_ra="$($uci_cmd get dhcp.lan.ra 2>/dev/null || echo server)"
	lan_ign="$($uci_cmd get dhcp.lan.ignore 2>/dev/null || echo 0)"
	if [ "$lan_ra" != "disabled" ] && [ "$lan_ign" != "1" ]; then
		cur_ra_mtu="$($uci_cmd get dhcp.lan.ra_mtu 2>/dev/null)"
		if [ "$cur_ra_mtu" != "$ra_target" ]; then
			$uci_cmd set "dhcp.lan.ra_mtu=$ra_target"
			uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
			[ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
		fi
	fi
	opt_wg_mtu="$(ark_optimal_wg_mtu)"
	for wg_if in wg0 wgclient; do
		if [ "$($uci_cmd get "network.$wg_if" 2>/dev/null)" = "interface" ]; then
			cur_wg_mtu="$($uci_cmd get "network.$wg_if.mtu" 2>/dev/null)"
			if [ -z "$cur_wg_mtu" ] || [ "$cur_wg_mtu" = "1420" ] || [ "$cur_wg_mtu" = "1412" ] || [ "$cur_wg_mtu" = "1380" ]; then
				if [ "$cur_wg_mtu" != "$opt_wg_mtu" ]; then
					$uci_cmd set "network.$wg_if.mtu=$opt_wg_mtu"
					net_changed=1
				fi
				if [ -z "$root_prefix" ] && [ -d "/sys/class/net/$wg_if" ]; then
					ip link set dev "$wg_if" mtu "$opt_wg_mtu" 2>/dev/null || true
				fi
			fi
		fi
	done
	if [ "$net_changed" = 1 ]; then
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
	fi
}

# Consolidacao e Blindagem de MAC Clonado em secoes config device e porta fisica
# Garante aplicacao 100% confiavel em PPPoE, DHCP, DSA switch e camada 2.
# Quando target_mac estiver vazio, remove clonagem e restaura MAC nativo de fabrica.
ark_ensure_phys_device_mac() {
	local s
	local phys_dev="$1"
	local target_mac="$2"
	[ -n "$phys_dev" ] || return 1
	local root_prefix="${ARK_ROOT:-}"
	local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	local matched_sections=""
	local primary_sec=""
	for s in $($uci_cmd show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
		if [ "$($uci_cmd get "network.$s.name")" = "$phys_dev" ]; then
			matched_sections="$matched_sections $s"
		fi
	done
	# Em OpenWrt legado swconfig (ex: 19.07), network.<wan>.macaddr ja aplica o MAC na VLAN eth0.X nativamente;
	# criar config device para eth0.X conflita com a VLAN implicita do switch0 no netifd.
	if [ -z "$root_prefix" ] && is_swconfig; then
		case "$phys_dev" in
			eth0|eth0.*)
				for s in $matched_sections; do
					$uci_cmd delete "network.$s"
				done
				uci commit network 2>/dev/null || true
				if [ -n "$target_mac" ]; then
					target_mac="$(printf '%s' "$target_mac" | tr 'a-f' 'A-F')"
					ip link set dev "$phys_dev" address "$target_mac" 2>/dev/null || true
				fi
				return 0
				;;
		esac
	fi
	if [ -n "$matched_sections" ]; then
		local is_first=1
		for s in $matched_sections; do
			if [ "$is_first" = 1 ]; then
				primary_sec="$s"
				is_first=0
			else
				$uci_cmd delete "network.$s"
			fi
		done
	fi
	if [ -n "$target_mac" ]; then
		# Normaliza para letras maiusculas
		target_mac="$(printf '%s' "$target_mac" | tr 'a-f' 'A-F')"
		if [ -z "$primary_sec" ]; then
			$uci_cmd add network device >/dev/null 2>&1
			primary_sec="@device[-1]"
		fi
		$uci_cmd set "network.$primary_sec.name=$phys_dev"
		$uci_cmd set "network.$primary_sec.macaddr=$target_mac"
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
		if [ -z "$root_prefix" ]; then
			ip link set dev "$phys_dev" address "$target_mac" 2>/dev/null || true
		fi
	else
		# Clonagem DESATIVADA / VAZIA: restaura MAC nativo de fabrica
		if [ -n "$primary_sec" ]; then
			$uci_cmd delete "network.$primary_sec.macaddr"
			# Se a secao device nao tiver outras configuracoes alem de name, limpa secao orfa
			local dev_mtu="$($uci_cmd get "network.$primary_sec.mtu")"
			local dev_ports="$($uci_cmd get "network.$primary_sec.ports")"
			local dev_type="$($uci_cmd get "network.$primary_sec.type")"
			local dev_vid="$($uci_cmd get "network.$primary_sec.vid")"
			if [ -z "$dev_mtu" ] && [ -z "$dev_ports" ] && [ -z "$dev_type" ] && [ -z "$dev_vid" ]; then
				$uci_cmd delete "network.$primary_sec"
			fi
		fi
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit network 2>/dev/null || true
		if [ -z "$root_prefix" ]; then
			local perm_mac="" b_wan_dev=""
			command -v ethtool >/dev/null 2>&1 && perm_mac="$(ethtool -P "$phys_dev" 2>/dev/null | awk '{print $NF}')"
			case "$perm_mac" in ''|00:00:00:00:00:00|*[!0-9a-fA-F:]*) perm_mac="" ;; esac
			if [ -z "$perm_mac" ] && [ -f "/sys/class/net/$phys_dev/perm_addr" ]; then
				perm_mac="$(cat "/sys/class/net/$phys_dev/perm_addr" 2>/dev/null || true)"
				case "$perm_mac" in ''|00:00:00:00:00:00|*[!0-9a-fA-F:]*) perm_mac="" ;; esac
			fi
			if [ -z "$perm_mac" ]; then
				perm_mac="$(ip -d link show "$phys_dev" 2>/dev/null | grep -o 'permaddr [0-9a-fA-F:]*' | awk '{print $2}' || true)"
				case "$perm_mac" in ''|00:00:00:00:00:00|*[!0-9a-fA-F:]*) perm_mac="" ;; esac
			fi
			if [ -z "$perm_mac" ] && [ -f /etc/board.json ] && command -v jsonfilter >/dev/null 2>&1; then
				perm_mac="$(jsonfilter -i /etc/board.json -e "@.network.$phys_dev.macaddr" 2>/dev/null || true)"
				if [ -z "$perm_mac" ]; then
					b_wan_dev="$(jsonfilter -i /etc/board.json -e '@.network.wan.device' 2>/dev/null || jsonfilter -i /etc/board.json -e '@.network.wan.ports[0]' 2>/dev/null || true)"
					if [ "$phys_dev" = "$b_wan_dev" ] || [ "$phys_dev" = "wan" ]; then
						perm_mac="$(jsonfilter -i /etc/board.json -e '@.network.wan.macaddr' 2>/dev/null || jsonfilter -i /etc/board.json -e '@.network.lan.macaddr' 2>/dev/null || true)"
					else
						perm_mac="$(jsonfilter -i /etc/board.json -e '@.network.lan.macaddr' 2>/dev/null || jsonfilter -i /etc/board.json -e '@.network.wan.macaddr' 2>/dev/null || true)"
					fi
				fi
			fi
			if [ -n "$perm_mac" ] && [ "$perm_mac" != "00:00:00:00:00:00" ]; then
				ip link set dev "$phys_dev" address "$perm_mac" 2>/dev/null || true
			fi
		fi
	fi
}

# ============================================================================
# PRIMITIVAS COMPARTILHADAS ENTRE MODULOS (ISOLAMENTO DE ESCOPO 'local')
# Centralizadas em common.sh para evitar cross-sourcing circular de modulos
# inteiros e falhas de 'command not found' entre dominios.
# ============================================================================

ez_get() { uci -q get "equipe_dashboard.setup.$1" 2>/dev/null || printf '%s' "$2"; }

ez_set() { uci -q set equipe_dashboard.setup=ezsetup; uci -q set "equipe_dashboard.setup.$1=$2"; }

cleanup_backup() {
	local stamp file _tmp_base
	stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)-$$"
	_tmp_base="${ARK_ROOT}/tmp"
	[ -d "$_tmp_base" ] || _tmp_base="/tmp"
	file="$_tmp_base/ark-router-before-cleanup-$stamp.tar.gz"
	if command -v sysupgrade >/dev/null 2>&1; then sysupgrade -b "$file" >/dev/null 2>&1 || return 1
	else ez_backup >/dev/null || return 1; file="$(ez_get backup '')"
	fi
	uci -q set equipe_dashboard.cleanup=cleanup
	uci -q set equipe_dashboard.cleanup.last_backup="$file"
	uci commit equipe_dashboard
	printf '%s' "$file"
}

ark_kill_package_fetchers() {
	local pid
	ps w 2>/dev/null | awk '/downloads\.openwrt\.org|packages\.adb|APKINDEX|apk update|apk fetch/ && !/awk/ {print $1}' | while read -r pid; do
		[ -n "$pid" ] && kill "$pid" 2>/dev/null || true
	done
}

ark_run_limited() {
	local seconds="$1" pid i=0
	shift
	"$@" &
	pid="$!"
	while kill -0 "$pid" 2>/dev/null; do
		[ "$i" -ge "$seconds" ] && {
			kill "$pid" 2>/dev/null || true
			ark_kill_package_fetchers
			sleep 2
			kill -9 "$pid" 2>/dev/null || true
			ark_kill_package_fetchers
			wait "$pid" 2>/dev/null
			return 124
		}
		sleep 1
		i=$((i+1))
	done
	wait "$pid"
}

guest_l3_device() {
	local dev
	dev="$(ubus call network.interface.guest status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
	[ -n "$dev" ] || dev="$(ubus call network.interface.guest status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null || true)"
	valid_net_device "$dev" && printf '%s' "$dev"
}

active_wan_networks() {
	local network_section proto found=0
	for network_section in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		case "$network_section" in
			wan6|wan_6|wan[0-9]*6|wan[0-9]*_6|*_modem|*_mgmt) continue ;;
			wan|wan[0-9]*|wan_4|wan[0-9]*_4|wwan|wwan[0-9]*) ;;
			*) continue ;;
		esac
		proto="$(_ark_uci get "network.$network_section.proto" 2>/dev/null || true)"
		case "$proto" in
			dhcp|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa)
				printf '%s\n' "$network_section"; found=1 ;;
		esac
	done
	if [ "$found" -eq 0 ]; then
		case "$(_ark_uci get network.wan6.proto 2>/dev/null || true)" in dhcpv6|static|pppoe) printf 'wan6\n' ;; esac
	fi
	return 0
}

# Resolve a porta fisica base subjacente a uma interface ou subinterface VLAN 802.1Q
ark_wan_base_phys_dev() {
	local dev_name="$1" ds d_name d_type d_ifname
	[ -n "$dev_name" ] || return 0
	if ! is_swconfig; then
		case "$dev_name" in
			*.*)
				for ds in $(uci -q show network 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
					d_name="$(uci -q get "network.$ds.name" || true)"
					d_type="$(uci -q get "network.$ds.type" || true)"
					if [ "$d_name" = "$dev_name" ] && [ "$d_type" = "8021q" ]; then
						d_ifname="$(uci -q get "network.$ds.ifname" || true)"
						if [ -n "$d_ifname" ]; then
							printf '%s' "$d_ifname"
							return 0
						fi
					fi
				done
				printf '%s' "${dev_name%%.*}"
				return 0
				;;
		esac
	fi
	printf '%s' "$dev_name"
}

# Detecta aceleracao de hardware PPE/NSS/ECM com evidencia real em kernel/debugfs para Qualcomm IPQ
ark_has_ppe_offload() {
	local root_prefix="${ARK_ROOT:-}" ppe_node
	for ppe_node in "${root_prefix}/sys/kernel/debug/ppe"*; do
		[ -e "$ppe_node" ] && return 0
	done
	if [ -e "${root_prefix}/sys/kernel/debug/mtk_ppe" ] || \
	   [ -d "${root_prefix}/sys/devices/platform/soc/15010000.wed" ] || \
	   [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || \
	   [ -d "${root_prefix}/sys/module/qca_nss_ppe" ] || \
	   [ -e "${root_prefix}/sys/kernel/debug/ecm" ]; then
		return 0
	fi
	if grep -qiE 'mt7981|mt7986|mt7988|mt7621|mt7622|filogic' /tmp/sysinfo/board_name /tmp/sysinfo/model "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/sysinfo/model" 2>/dev/null; then
		return 0
	fi
	return 1
}

sqm_device_for_network() {
	local network_section="$1" proto device tunlink tl_proto tl_dev
	proto="$(_ark_uci get "network.$network_section.proto" 2>/dev/null || true)"
	case "$proto" in
		pppoe) printf 'pppoe-%s' "$network_section"; return 0 ;;
		pppoa)
			device="$(ubus call "network.interface.$network_section" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
			printf '%s' "${device:-pppoa-$network_section}"; return 0 ;;
		dslite|map|464xlat|6rd|6in4)
			tunlink="$(_ark_uci get "network.$network_section.tunlink" 2>/dev/null || echo wan6)"
			tl_proto="$(_ark_uci get "network.$tunlink.proto" 2>/dev/null || true)"
			tl_dev="$(_ark_uci get "network.$tunlink.device" 2>/dev/null || _ark_uci get "network.$tunlink.ifname" 2>/dev/null || true)"
			case "$tl_dev" in @*)
				tunlink="${tl_dev#@}"
				tl_proto="$(_ark_uci get "network.$tunlink.proto" 2>/dev/null || true)"
				tl_dev="$(_ark_uci get "network.$tunlink.device" 2>/dev/null || _ark_uci get "network.$tunlink.ifname" 2>/dev/null || true)" ;;
			esac
			[ "$tl_proto" = "pppoe" ] && { printf 'pppoe-%s' "$tunlink"; return 0; }
			device="$(ubus call "network.interface.$tunlink" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
			case "$device" in ds-*|map-*|464-*|6rd-*|6in4-*) device="" ;; esac
			[ -n "$device" ] || device="$(ubus call "network.interface.$tunlink" status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null || true)"
			[ -n "$device" ] || device="$tl_dev"
			[ -n "$device" ] || device="$(_ark_uci get "network.$network_section.device" 2>/dev/null || _ark_uci get "network.$network_section.ifname" 2>/dev/null || true)"
			case "$device" in @*) device="${device#@}" ;; esac
			printf '%s' "${device:-$network_section}"; return 0 ;;
		qmi|mbim|ncm|modemmanager|wwan|3g)
			device="$(ubus call "network.interface.$network_section" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
			[ -n "$device" ] || device="$(ubus call "network.interface.$network_section" status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null || true)"
			[ -n "$device" ] || device="$(_ark_uci get "network.$network_section.device" 2>/dev/null || _ark_uci get "network.$network_section.ifname" 2>/dev/null || true)"
			case "$device" in /dev/*) [ -d "${ARK_ROOT:-}/sys/class/net/usb0" ] && [ ! -d "${ARK_ROOT:-}/sys/class/net/wwan0" ] && device="usb0" || device="wwan0" ;; esac
			printf '%s' "${device:-$network_section}"; return 0 ;;
	esac
	device="$(ubus call "network.interface.$network_section" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
	case "$device" in pppoe-*) [ "$proto" = pppoe ] || device="" ;; esac
	[ -n "$device" ] || device="$(_ark_uci get "network.$network_section.device" 2>/dev/null || _ark_uci get "network.$network_section.ifname" 2>/dev/null || true)"
	case "$device" in @*)
		tunlink="${device#@}"
		if [ "$(_ark_uci get "network.$tunlink.proto" 2>/dev/null || true)" = "pppoe" ]; then device="pppoe-$tunlink"
		else device="$(_ark_uci get "network.$tunlink.device" 2>/dev/null || _ark_uci get "network.$tunlink.ifname" 2>/dev/null || printf '%s' "$tunlink")"; fi ;;
	esac
	printf '%s' "${device:-$network_section}"
}

find_dhcp_host() {
	local value key
	uci -q show dhcp 2>/dev/null | awk -F= -v wanted="$1" '
		/\.mac=/ {
			value=$2; gsub(/^\047|\047$/, "", value)
			if (toupper(value) == wanted) {
				key=$1; sub(/^dhcp\./, "", key); sub(/\.mac$/, "", key); print key; exit
			}
		}'
}

sanitize_dhcp_hostnames() {
	local changed=0 h cur_name clean_name
	for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.name=' | cut -d. -f2 | cut -d= -f1 | sort -u); do
		cur_name="$(uci -q get "dhcp.$h.name" || true)"
		[ -n "$cur_name" ] || continue
		clean_name="$(printf '%s' "$cur_name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
		[ -n "$clean_name" ] || clean_name="ark-$h"
		if [ "$cur_name" != "$clean_name" ]; then
			uci -q set "dhcp.$h.name=$clean_name"
			changed=1
		fi
	done
	[ "$changed" = 1 ] && uci commit dhcp || true
}

apply_lan_dhcp_dns() {
	local dns="$1" old_options opt
	old_options="$(uci -q get dhcp.lan.dhcp_option 2>/dev/null || true)"
	uci -q delete dhcp.lan.dhcp_option
	for opt in $old_options; do
		[ -n "$opt" ] || continue
		case "$opt" in
			6,*) ;;
			*) uci -q add_list dhcp.lan.dhcp_option="$opt" ;;
		esac
	done
	[ -n "$dns" ] && uci -q add_list dhcp.lan.dhcp_option="6,$(printf '%s' "$dns" | tr ' ' ',')"
}

same_managed_subnet() {
	local candidate="$1" managed managed_ip prefix netmask network candidate_network
	for managed in lan guest; do
		managed_ip="$(ubus call "network.interface.$managed" status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		prefix="$(ubus call "network.interface.$managed" status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].mask' 2>/dev/null || true)"
		if [ -z "$managed_ip" ]; then
			managed_ip="$(uci -q get "network.$managed.ipaddr" 2>/dev/null || true)"
		fi
		if [ -z "$prefix" ]; then
			netmask="$(uci -q get "network.$managed.netmask" 2>/dev/null || echo 255.255.255.0)"
			case "$netmask" in
				255.255.255.0) prefix=24 ;;
				255.255.0.0)   prefix=16 ;;
				255.0.0.0)     prefix=8 ;;
				*)             prefix=24 ;;
			esac
		fi
		[ -n "$managed_ip" ] && [ -n "$prefix" ] || continue
		[ "$candidate" != "$managed_ip" ] || return 1
		if command -v ipcalc.sh >/dev/null 2>&1; then
			network="$(ipcalc.sh "$managed_ip/$prefix" 2>/dev/null | sed -n 's/^NETWORK=//p')"
			candidate_network="$(ipcalc.sh "$candidate/$prefix" 2>/dev/null | sed -n 's/^NETWORK=//p')"
			[ -n "$network" ] && [ "$network" = "$candidate_network" ] && return 0
		else
			[ "${managed_ip%.*}" = "${candidate%.*}" ] && return 0
		fi
	done
	return 1
}

sync_adguard_ipv6() {
	local enable_ipv6="${1:-}" cur_mode yaml tmp_yaml has_aaaa=0 has_bs=0 has_fb=0 agh_bin
	yaml="$(ark_adguard_config_path 2>/dev/null || printf '%s' "${ARK_ROOT:-}/etc/adguardhome/adguardhome.yaml")"
	if [ -z "$enable_ipv6" ]; then
		cur_mode="$(_ark_uci get equipe_dashboard.ipv6.mode || echo dual_stack)"
		[ "$cur_mode" != "ipv4_only" ] && enable_ipv6=1 || enable_ipv6=0
	fi
	[ -f "$yaml" ] || return 0
	grep -q '^[[:space:]]*aaaa_disabled:' "$yaml" 2>/dev/null && has_aaaa=1
	( umask 077; cp -f "$yaml" "${yaml}.bak_ipv6" 2>/dev/null ) || true
	chmod 600 "${yaml}.bak_ipv6" 2>/dev/null || true
	tmp_yaml="$(umask 077; mktemp "${yaml}.tmp.XXXXXX" 2>/dev/null || printf '%s' "${yaml}.tmp.$$")"
	if [ "$enable_ipv6" = "1" ] || [ "$enable_ipv6" = "true" ]; then
		sed -n '/^[[:space:]]*bootstrap_dns:/,/^[[:space:]]*[a-z_]*:/p' "$yaml" | grep -q "2606:4700:4700::1111" && has_bs=1
		sed -n '/^[[:space:]]*fallback_dns:/,/^[[:space:]]*[a-z_]*:/p' "$yaml" | grep -q "2606:4700:4700::1111" && has_fb=1
		( umask 077; awk -v has_bs="$has_bs" -v has_fb="$has_fb" -v has_aaaa="$has_aaaa" '
			/^dns:[[:space:]]*$/ && !has_aaaa { print; print "  aaaa_disabled: false"; has_aaaa=1; next }
			/^[[:space:]]*aaaa_disabled:/ { print "  aaaa_disabled: false"; next }
			/^[ \t]*bootstrap_dns:[ \t]*\[[ \t]*\][ \t]*$/ && !has_bs {
				ind = $0; sub(/bootstrap_dns:.*$/, "", ind)
				print ind "bootstrap_dns:"; print ind "  - 2606:4700:4700::1111"; print ind "  - 2001:4860:4860::8888"; next
			}
			/^[ \t]*bootstrap_dns:[ \t]*$/ && !has_bs {
				ind = $0; sub(/bootstrap_dns:.*$/, "", ind)
				print; print ind "  - 2606:4700:4700::1111"; print ind "  - 2001:4860:4860::8888"; next
			}
			/^[ \t]*fallback_dns:[ \t]*\[[ \t]*\][ \t]*$/ { print; next }
			/^[ \t]*fallback_dns:[ \t]*$/ && !has_fb {
				ind = $0; sub(/fallback_dns:.*$/, "", ind)
				print; print ind "  - 2606:4700:4700::1111"; print ind "  - 2001:4860:4860::8888"; next
			}
			{ print }
		' "$yaml" > "$tmp_yaml" ) && mv -f "$tmp_yaml" "$yaml" || rm -f "$tmp_yaml"
	else
		( umask 077; awk -v has_aaaa="$has_aaaa" '
			/^dns:[[:space:]]*$/ && !has_aaaa { print; print "  aaaa_disabled: true"; has_aaaa=1; next }
			/^[[:space:]]*aaaa_disabled:/ { print "  aaaa_disabled: true"; next }
			/2606:4700:4700::1111/ || /2001:4860:4860::8888/ { next }
			{ print }
		' "$yaml" > "$tmp_yaml" ) && mv -f "$tmp_yaml" "$yaml" || rm -f "$tmp_yaml"
	fi
	[ -z "${ARK_ROOT:-}" ] && { chown adguardhome:adguardhome "$yaml" 2>/dev/null || true; chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true; }
	chmod 600 "$yaml" 2>/dev/null || true
	agh_bin="${ARK_ROOT:-}/usr/bin/AdGuardHome"
	if [ -x "$agh_bin" ]; then
		if "$agh_bin" --config "$yaml" --check-config >/dev/null 2>&1; then
			if [ -z "${ARK_ROOT:-}" ]; then
				chown adguardhome:adguardhome "$yaml" 2>/dev/null || true
				chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
				chmod 600 "$yaml" 2>/dev/null || true
				if pgrep -f 'AdGuardHome' >/dev/null 2>&1 && [ "$(_ark_uci get equipe_perf.settings.adblock_enabled || echo 0)" = "1" ] && [ "$(_ark_uci get equipe_perf.settings.adguard_enabled || echo 0)" = "1" ]; then
					/etc/init.d/adguardhome reload >/dev/null 2>&1 || /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
				fi
			fi
		else
			logger -t ark-adguard "Configuracao YAML do AdGuard corrompida ao sincronizar IPv6. Revertendo." 2>/dev/null || true
			mv -f "${yaml}.bak_ipv6" "$yaml" 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && { chown adguardhome:adguardhome "$yaml" 2>/dev/null || true; chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true; }
			chmod 600 "$yaml" 2>/dev/null || true
		fi
	fi
	rm -f "${yaml}.bak_ipv6" 2>/dev/null || true
}

firewall_wan_zone_section() {
	uci -q show firewall 2>/dev/null | awk -F= '
		/\.name='\''wan'\''$/ { s=$1; sub(/^firewall\./, "", s); sub(/\.name$/, "", s); print s; exit }
	'
}

firewall_zone_has_network() {
	local section="$1" network="$2"
	uci -q get "firewall.$section.network" 2>/dev/null | tr ' ' '\n' | grep -qx "$network"
}

lan_bridge_section() {
	uci -q show network | awk -F= '/\.name=.br-lan./ { key=$1; sub(/^network\./, "", key); sub(/\.name$/, "", key); print key; exit }'
}

lan_bridge_port_count() {
	local br="$(lan_bridge_section)"
	[ -n "$br" ] || { printf 0; return 0; }
	uci -q get "network.$br.ports" 2>/dev/null | wc -w
}

find_switch_vlan() {
	local target_vlan="$1" idx=0 v
	while true; do
		v="$(uci -q get "network.@switch_vlan[$idx].vlan")"
		[ -z "$v" ] && break
		if [ "$v" = "$target_vlan" ]; then
			echo "@switch_vlan[$idx]"
			return 0
		fi
		idx=$((idx + 1))
	done
	return 1
}

swconfig_remove_port_from_vlan() {
	local p="$1" target_vlan="${2:-1}" sec cur_ports new_ports="" item
	sec="$(find_switch_vlan "$target_vlan")"
	[ -n "$sec" ] || return 0
	cur_ports="$(uci -q get "network.$sec.ports")"
	for item in $cur_ports; do
		case "$item" in
			"$p"|"$p"t) continue ;;
			*) new_ports="$new_ports $item" ;;
		esac
	done
	new_ports="$(printf '%s' "$new_ports" | awk '{$1=$1};1')"
	uci -q set "network.$sec.ports=$new_ports"
}

swconfig_add_port_to_vlan() {
	local p="$1" target_vlan="${2:-1}" sec cur_ports item new_ports="" added=0
	sec="$(find_switch_vlan "$target_vlan")"
	[ -n "$sec" ] || return 0
	cur_ports="$(uci -q get "network.$sec.ports")"
	for item in $cur_ports; do
		if [ "$item" = "$p" ] || [ "$item" = "${p}t" ]; then
			return 0
		fi
	done
	for item in $cur_ports; do
		if [ "$item" = "0t" ] && [ "$added" = 0 ]; then
			new_ports="$new_ports $p $item"
			added=1
		else
			new_ports="$new_ports $item"
		fi
	done
	[ "$added" = 1 ] || new_ports="$new_ports $p"
	new_ports="$(printf '%s' "$new_ports" | awk '{$1=$1};1')"
	uci -q set "network.$sec.ports=$new_ports"
}

# Leitura canonica do /etc/board.json (Manual Oficial OpenWrt) para topologia swconfig e geracao netifd
ark_board_switch_role_ports() {
	local role="${1:-wan}"
	local bfile="${ARK_ROOT:-}/etc/board.json"
	[ -f "$bfile" ] || bfile="/etc/board.json"
	local ports=""
	if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
		ports="$(jsonfilter -i "$bfile" -e "@.switch.*.roles[@.role=\"$role\"].ports" 2>/dev/null | head -n 1 || true)"
	fi
	if [ -z "$ports" ]; then
		if [ "$role" = "wan" ]; then
			ports="5 0t"
		else
			ports="1 2 3 4 0t"
		fi
	fi
	printf '%s' "$ports"
}

ark_board_switch_wan_port() {
	local bfile="${ARK_ROOT:-}/etc/board.json"
	[ -f "$bfile" ] || bfile="/etc/board.json"
	local p=""
	if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
		p="$(jsonfilter -i "$bfile" -e '@.switch.*.ports[@.role="wan"].num' 2>/dev/null | head -n 1 || true)"
	fi
	if [ -z "$p" ]; then
		local item
		for item in $(ark_board_switch_role_ports wan); do
			case "$item" in
				*t) ;;
				[0-9]*) p="$item"; break ;;
			esac
		done
	fi
	printf '%s' "${p:-5}"
}

ark_board_switch_cpu_tag() {
	local item
	for item in $(ark_board_switch_role_ports wan); do
		case "$item" in
			*t) printf '%s' "$item"; return 0 ;;
		esac
	done
	printf '0t'
}

ark_board_uses_legacy_ifname() {
	is_swconfig && return 0
	local bfile="${ARK_ROOT:-}/etc/board.json"
	[ -f "$bfile" ] || bfile="/etc/board.json"
	if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
		local has_ifname="$(jsonfilter -i "$bfile" -e '@.network.wan.ifname' 2>/dev/null || true)"
		local has_device="$(jsonfilter -i "$bfile" -e '@.network.wan.device' 2>/dev/null || true)"
		[ -n "$has_ifname" ] && [ -z "$has_device" ] && return 0
	fi
	return 1
}

swconfig_port_num() {
	case "$1" in
		eth*.*|eth*|br-*|wlan*|phy*|pppoe-*|@*)
			return 1
			;;
		wan)
			ark_board_switch_wan_port
			return 0
			;;
		lan[0-9]|lan[1-2][0-9]|port[0-9]|port[1-2][0-9]|[0-9]|[1-2][0-9])
			printf '%s' "$1" | tr -cd '0-9'
			return 0
			;;
	esac
	return 1
}

bridge_has_port() {
	local br="$1" port="$2"
	uci -q get "network.$br.ports" 2>/dev/null | tr ' ' '\n' | grep -qx "$port"
}

add_lan_port() {
	local port="$1" allow_native_wan="${2:-0}" p br wan_p
	if is_swconfig; then
		p="$(swconfig_port_num "$port" 2>/dev/null || true)"
		wan_p="$(ark_board_switch_wan_port)"
		if [ -n "$p" ] && { [ "$p" != "$wan_p" ] || [ "$allow_native_wan" = "1" ]; }; then
			swconfig_add_port_to_vlan "$p" 1
		fi
		return 0
	fi
	br="$(lan_bridge_section)"
	[ -n "$br" ] || return 0
	bridge_has_port "$br" "$port" || uci -q add_list "network.$br.ports=$port"
	ark_ensure_phys_device_mac "$port" ""
}

remove_lan_port() {
	local port="$1" p br
	if is_swconfig; then
		p="$(swconfig_port_num "$port" 2>/dev/null || true)"
		[ -n "$p" ] && swconfig_remove_port_from_vlan "$p" 1
		return 0
	fi
	br="$(lan_bridge_section)"
	[ -n "$br" ] || return 0
	uci -q del_list "network.$br.ports=$port" 2>/dev/null || true
}

configure_uhttpd_listeners() {
	uci -q delete uhttpd.main.listen_http
	uci -q delete uhttpd.main.listen_https
	uci -q add_list "uhttpd.main.listen_http=0.0.0.0:80"
	uci -q add_list "uhttpd.main.listen_https=0.0.0.0:443"
	uci -q add_list "uhttpd.main.listen_http=[::]:80" 2>/dev/null || true
	uci -q add_list "uhttpd.main.listen_https=[::]:443" 2>/dev/null || true
	uci -q set uhttpd.main.rfc1918_filter=0
	uci commit uhttpd
}

zerotier_ram_compress() {
	local rp="${ARK_ROOT:-}" overlay_total rom_lib usr_lib tmp_lib lib_base pkg_tmp zt_bin pkg_gz
	if [ -n "$rp" ] && [ -n "${ARK_ZT_TEST_OVERLAY_KB:-}" ]; then
		overlay_total="$ARK_ZT_TEST_OVERLAY_KB"
	else
		overlay_total="$(df -Pk "${rp}/overlay" 2>/dev/null | awk 'NR==2{print $2}')"
	fi
	case "$overlay_total" in ''|*[!0-9]*) overlay_total=65536 ;; esac
	[ "$overlay_total" -le 16384 ] || return 0
	rom_lib="$(find "${rp}/rom/usr/lib" -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
	if [ -n "$rom_lib" ] || [ -f "${rp}/rom/usr/bin/zerotier-one" ]; then
		rm -f "${rp}/etc/ark-router/zerotier-pkg.tar.gz" "${rp}/etc/ark-router/zerotier-libs.tar.gz" 2>/dev/null || true
		return 0
	fi
	zt_bin="${rp}/usr/bin/zerotier-one"
	pkg_gz="${rp}/etc/ark-router/zerotier-pkg.tar.gz"
	if [ -f "$pkg_gz" ]; then
		tmp_lib="$(find "${rp}/tmp/usr/lib" -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
		if [ -z "$tmp_lib" ] || [ ! -s "${rp}/tmp/usr/bin/zerotier-one" ]; then
			mkdir -p "${rp}/tmp" || return 1
			tar -xzf "$pkg_gz" -C "${rp}/tmp/" 2>/dev/null || return 1
			tmp_lib="$(find "${rp}/tmp/usr/lib" -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
		fi
		[ -n "$tmp_lib" ] && [ -s "$tmp_lib" ] && [ -s "${rp}/tmp/usr/bin/zerotier-one" ] || return 1
		lib_base="$(basename "$tmp_lib")"
		[ -e "${rp}/usr/lib/$lib_base" ] || ln -sf "${rp}/tmp/usr/lib/$lib_base" "${rp}/usr/lib/$lib_base"
		[ -e "${rp}/usr/lib/libstdc++.so.6" ] || ln -sf "$lib_base" "${rp}/usr/lib/libstdc++.so.6"
		[ -e "$zt_bin" ] || ln -sf "${rp}/tmp/usr/bin/zerotier-one" "$zt_bin"
		chmod +x "${rp}/tmp/usr/bin/zerotier-one" 2>/dev/null || true
		return 0
	fi
	usr_lib="$(find "${rp}/usr/lib" -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
	if [ -n "$usr_lib" ] && [ ! -L "$usr_lib" ] && [ -f "$zt_bin" ] && [ ! -L "$zt_bin" ]; then
		lib_base="$(basename "$usr_lib")"
		pkg_tmp="${pkg_gz}.tmp.$$"
		mkdir -p "${rp}/etc/ark-router" "${rp}/tmp" || return 1
		if tar -czf "$pkg_tmp" -C "${rp:-/}" "usr/lib/$lib_base" "usr/bin/zerotier-one" 2>/dev/null \
			&& tar -xzf "$pkg_tmp" -C "${rp}/tmp/" 2>/dev/null \
			&& [ -s "${rp}/tmp/usr/lib/$lib_base" ] && [ -s "${rp}/tmp/usr/bin/zerotier-one" ] \
			&& mv -f "$pkg_tmp" "$pkg_gz"; then
			rm -f "$usr_lib" "$zt_bin" "${rp}/etc/ark-router/zerotier-libs.tar.gz" 2>/dev/null || true
			ln -sf "${rp}/tmp/usr/lib/$lib_base" "${rp}/usr/lib/$lib_base"
			ln -sf "$lib_base" "${rp}/usr/lib/libstdc++.so.6"
			ln -sf "${rp}/tmp/usr/bin/zerotier-one" "$zt_bin"
			chmod +x "${rp}/tmp/usr/bin/zerotier-one" 2>/dev/null || true
			[ -z "$rp" ] && [ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable >/dev/null 2>&1 || true
		else
			rm -f "$pkg_tmp" 2>/dev/null || true
			return 1
		fi
	fi
}

get_primary_wan_dev() {
	local dev="$(uci -q get network.wan.device || true)"
	[ -z "$dev" ] && dev="$(uci -q get network.wan.ifname || true)"
	[ -z "$dev" ] && dev="$(uci -q get network.wan1.device || true)"
	[ -z "$dev" ] && dev="$(uci -q get network.wan1.ifname || true)"
	if [ -z "$dev" ]; then
		dev="$(ubus call network.interface.wan status 2>/dev/null | grep -o '"l3_device": "[^"]*"' | cut -d'"' -f4 || true)"
	fi
	if [ -z "$dev" ]; then
		dev="$(ubus call network.interface.wan status 2>/dev/null | grep -o '"device": "[^"]*"' | cut -d'"' -f4 || true)"
	fi
	if [ -z "$dev" ]; then
		dev="$(uci -q get network.wan2.device || uci -q get network.wan2.ifname || true)"
	fi
	if [ -z "$dev" ]; then
		if [ -e /sys/class/net/wan ]; then
			dev="wan"
		elif [ -e /sys/class/net/eth1 ]; then
			dev="eth1"
		elif [ -e /sys/class/net/eth0.2 ]; then
			dev="eth0.2"
		else
			dev="eth0.2"
		fi
	fi
	printf '%s' "$dev"
}

get_active_online_wan_dev() {
	if [ "$(uci -q get dhcp.lan.ignore || echo 0)" = "1" ] || [ "$(uci -q get network.lan.proto || echo static)" = "dhcp" ]; then
		printf 'br-lan'
		return 0
	fi
	local def_dev="$(ip route show default 2>/dev/null | awk '/default/{print $5; exit}')"
	if [ -n "$def_dev" ] && [ -e "/sys/class/net/$def_dev" ]; then
		printf '%s' "$def_dev"
		return 0
	fi
	local iface auto status d
	for iface in wan wan2 wan1 wan3 wan4; do
		auto="$(uci -q get "network.$iface.auto" || echo 1)"
		[ "$auto" != "0" ] || continue
		status="$(ubus call "network.interface.$iface" status 2>/dev/null || true)"
		if echo "$status" | grep -q '"up": true'; then
			d="$(echo "$status" | grep -o '"l3_device": "[^"]*"' | cut -d'"' -f4)"
			[ -z "$d" ] && d="$(echo "$status" | grep -o '"device": "[^"]*"' | cut -d'"' -f4)"
			[ -z "$d" ] && d="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname" || echo "")"
			if [ -n "$d" ] && [ -e "/sys/class/net/$d" ]; then
				printf '%s' "$d"
				return 0
			fi
		fi
	done
	for iface in wan wan2 wan1; do
		auto="$(uci -q get "network.$iface.auto" || echo 1)"
		[ "$auto" != "0" ] || continue
		d="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname" || echo "")"
		if [ -n "$d" ] && [ -e "/sys/class/net/$d" ]; then
			if [ "$(cat "/sys/class/net/$d/carrier" 2>/dev/null || echo 0)" = "1" ]; then
				printf '%s' "$d"
				return 0
			fi
		fi
	done
	if [ "$(uci -q get network.ark_ports.wan1_disabled || echo 0)" = "1" ]; then
		return 0
	fi
	get_primary_wan_dev
}

get_internet_led_sysfs() {
	local cand p b
	for cand in \
		"d-link:green:planet" \
		"blue:internet" "green:internet" "white:internet" \
		"blue:wan" "green:wan" "white:wan" \
		"planet" "internet" "wan"; do
		if [ -e "/sys/class/leds/$cand" ]; then
			printf '%s' "$cand"
			return 0
		fi
	done
	for p in /sys/class/leds/*planet* /sys/class/leds/*internet* /sys/class/leds/*wan* /sys/class/leds/*broadband* /sys/class/leds/*online* /sys/class/leds/*modem* /sys/class/leds/*dsl*; do
		[ -e "$p" ] || continue
		b="$(basename "$p")"
		case "$b" in
			*orange*|*red*|*amber*) continue ;;
			*) printf '%s' "$b"; return 0 ;;
		esac
	done
	for p in /sys/class/leds/*/multi_intensity; do
		if [ -e "$p" ]; then
			printf '%s' "$(basename "$(dirname "$p")")"
			return 0
		fi
	done
	if [ -e /sys/class/leds/rgb:status ]; then
		printf 'rgb:status'
		return 0
	fi
	return 1
}

get_internet_alert_led_sysfs() {
	local cand
	for cand in \
		"d-link:orange:planet" \
		"orange:internet" "red:internet" "amber:internet" \
		"orange:wan" "red:wan" "amber:wan"; do
		if [ -e "/sys/class/leds/$cand" ]; then
			printf '%s' "$cand"
			return 0
		fi
	done
	return 1
}

# Detecta se o kernel executa sob arquitetura Qualcomm QSDK / NSS / ECM (Kernel 5.4 QCA)
# Utilizado para isolar estritamente o workaround 'no-split-gso' do sch_cake (bug skb_gso_segment 0x8864)
# e a coordenacao de front_end_ipv4_stop no qca-nss-ecm sem afetar MediaTek Filogic (mt76 / PPE).
ark_has_qsdk_ecm() {
	local root_prefix="${ARK_ROOT:-}"
	if [ -n "$root_prefix" ]; then
		[ -d "$root_prefix/sys/kernel/debug/ecm" ] && return 0
		[ -d "$root_prefix/sys/module/qca_nss_ecm" ] && return 0
	else
		[ -d /sys/kernel/debug/ecm ] && return 0
		[ -d /sys/module/qca_nss_ecm ] && return 0
	fi
	ark_has_qca_wifi
}

# Em Qualcomm QSDK com qca-nss-ecm (ex: Acer Predator Connect T7 / fw3), o motor proprietário ECM/PPE já faz
# aceleração em silício sobre netfilter; ativar flow_offloading/xt_FLOWOFFLOAD em paralelo gera conflito de conntrack/oops.
ark_qsdk_ecm_owns_offload() {
	ark_has_qsdk_ecm
}

# Detecta se o daemon leve de DNS-over-HTTPS (https-dns-proxy em C/libcurl HTTP/2) esta instalado
ark_has_doh_proxy() {
	local root_prefix="${ARK_ROOT:-}"
	if [ -n "$root_prefix" ]; then
		[ -x "$root_prefix/usr/sbin/https-dns-proxy" ]
	else
		[ -x /usr/sbin/https-dns-proxy ] || command -v https-dns-proxy >/dev/null 2>&1
	fi
}

# Sincroniza o https-dns-proxy (Dual-DoH RFC 8484 em 127.0.0.1:5053 e 127.0.0.1:5054) com blindagem UCI:
# - dnsmasq_config_update='-' (impede que o procd do pacote sobrescreva dhcp.@dnsmasq[0].server)
# - force_dns='0' (impede colisao com a regra ark_dns_intercept do ARK Router)
# Retorna 0 se o proxy DoH foi ativado e vinculado ao dnsmasq; retorna 1 para fallback UDP/TCP padrao.
ark_sync_doh_proxy() {
	local mode="${1:-disable}" arg1="${2:-}" arg2="${3:-}" arg3="${4:-}"
	local root_prefix="${ARK_ROOT:-}" uci_cmd cfg_file s b1 b2 u1 u2 nd_path ip1 ip2
	uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
	cfg_file="${root_prefix}/etc/config/https-dns-proxy"
	if [ "$mode" = "disable" ] || ! ark_has_doh_proxy; then
		if [ -f "$cfg_file" ]; then
			while $uci_cmd delete "https-dns-proxy.@https-dns-proxy[0]" 2>/dev/null; do :; done
			for s in $($uci_cmd show https-dns-proxy 2>/dev/null | sed -n 's/^https-dns-proxy\.\([^.=@]*\)=https-dns-proxy$/\1/p'); do
				$uci_cmd delete "https-dns-proxy.$s" 2>/dev/null || true
			done
			$uci_cmd set https-dns-proxy.config=main 2>/dev/null || true
			$uci_cmd set https-dns-proxy.config.dnsmasq_config_update='-' 2>/dev/null || true
			$uci_cmd set https-dns-proxy.config.update_dnsmasq_config='-' 2>/dev/null || true
			$uci_cmd set https-dns-proxy.config.force_dns='0' 2>/dev/null || true
			$uci_cmd set https-dns-proxy.config.notrack_dns='0' 2>/dev/null || true
			uci ${root_prefix:+-c "$root_prefix/etc/config"} commit https-dns-proxy 2>/dev/null || true
		fi
		$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_server 2>/dev/null || true
		$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_noresolv 2>/dev/null || true
		$uci_cmd delete dhcp.@dnsmasq[0].doh_server 2>/dev/null || true
		$uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5053' 2>/dev/null || true
		$uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5054' 2>/dev/null || true
		uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
		if [ -z "$root_prefix" ] && [ -x /etc/init.d/https-dns-proxy ]; then
			/etc/init.d/https-dns-proxy stop >/dev/null 2>&1 || true
			/etc/init.d/https-dns-proxy disable >/dev/null 2>&1 || true
			killall -9 https-dns-proxy >/dev/null 2>&1 || true
		fi
		return 1
	fi
	mkdir -p "${root_prefix}/etc/config" 2>/dev/null || true
	[ -f "$cfg_file" ] || touch "$cfg_file"
	while $uci_cmd delete "https-dns-proxy.@https-dns-proxy[0]" 2>/dev/null; do :; done
	for s in $($uci_cmd show https-dns-proxy 2>/dev/null | sed -n 's/^https-dns-proxy\.\([^.=@]*\)=https-dns-proxy$/\1/p'); do
		$uci_cmd delete "https-dns-proxy.$s" 2>/dev/null || true
	done
	$uci_cmd set https-dns-proxy.config=main
	$uci_cmd set https-dns-proxy.config.dnsmasq_config_update='-'
	$uci_cmd set https-dns-proxy.config.update_dnsmasq_config='-'
	$uci_cmd set https-dns-proxy.config.force_dns='0'
	$uci_cmd set https-dns-proxy.config.notrack_dns='0'
	$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_server 2>/dev/null || true
	$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_noresolv 2>/dev/null || true
	$uci_cmd delete dhcp.@dnsmasq[0].doh_server 2>/dev/null || true
	uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
	b1="1.1.1.1,1.0.0.1"
	u1="https://cloudflare-dns.com/dns-query"
	b2="8.8.8.8,8.8.4.4"
	u2="https://dns.google/dns-query"
	if [ "$mode" = "turbo" ]; then
		ip1="$(printf '%s' "$arg1" | awk '{print $1}')"
		ip2="$(printf '%s' "$arg1" | awk '{print $2}')"
		case "$ip1" in
			9.9.9.9|149.112.*) b1="9.9.9.9,149.112.112.112"; u1="https://dns.quad9.net/dns-query" ;;
			94.140.*) b1="94.140.14.14,94.140.15.15"; u1="https://dns.adguard-dns.com/dns-query" ;;
			8.8.8.8|8.8.4.4) b1="8.8.8.8,8.8.4.4"; u1="https://dns.google/dns-query"; b2="1.1.1.1,1.0.0.1"; u2="https://cloudflare-dns.com/dns-query" ;;
		esac
		case "$ip2" in
			9.9.9.9|149.112.*) b2="9.9.9.9,149.112.112.112"; u2="https://dns.quad9.net/dns-query" ;;
			94.140.*) b2="94.140.14.14,94.140.15.15"; u2="https://dns.adguard-dns.com/dns-query" ;;
		esac
	elif [ "$mode" = "cloud" ]; then
		case "$arg1" in
			cloudflare_family)
				b1="1.1.1.3,1.0.0.3"; u1="https://family.cloudflare-dns.com/dns-query"
				b2="1.0.0.3,1.1.1.3"; u2="https://family.cloudflare-dns.com/dns-query"
				;;
			cloudflare_security)
				b1="1.1.1.2,1.0.0.2"; u1="https://security.cloudflare-dns.com/dns-query"
				b2="1.0.0.2,1.1.1.2"; u2="https://security.cloudflare-dns.com/dns-query"
				;;
			quad9)
				b1="9.9.9.9,149.112.112.112"; u1="https://dns.quad9.net/dns-query"
				b2="149.112.112.112,9.9.9.9"; u2="https://dns.quad9.net/dns-query"
				;;
			opendns_family)
				b1="208.67.222.123,208.67.220.123"; u1="https://doh.familyshield.opendns.com/dns-query"
				b2="208.67.220.123,208.67.222.123"; u2="https://doh.familyshield.opendns.com/dns-query"
				;;
			cleanbrowsing_adult)
				b1="185.228.168.10,185.228.169.11"; u1="https://doh.cleanbrowsing.org/doh/adult-filter/"
				b2="185.228.169.11,185.228.168.10"; u2="https://doh.cleanbrowsing.org/doh/adult-filter/"
				;;
			cleanbrowsing_family)
				b1="185.228.168.168,185.228.169.168"; u1="https://doh.cleanbrowsing.org/doh/family-filter/"
				b2="185.228.169.168,185.228.168.168"; u2="https://doh.cleanbrowsing.org/doh/family-filter/"
				;;
			controld_full)
				b1="76.76.2.2,76.76.10.2"; u1="https://freedns.controld.com/p2"
				b2="76.76.10.2,76.76.2.2"; u2="https://freedns.controld.com/p2"
				;;
			nextdns)
				nd_path="/dns-query"
				local clean_nd_id
				clean_nd_id="$(printf '%s' "$arg3" | tr -cd 'a-zA-Z0-9_-')"
				[ -n "$clean_nd_id" ] && nd_path="/$clean_nd_id"
				b1="45.90.28.0,45.90.30.0"; u1="https://dns.nextdns.io${nd_path}"
				b2="45.90.30.0,45.90.28.0"; u2="https://dns.nextdns.io${nd_path}"
				;;
			adguard_dns|*)
				if [ "$arg2" = "true" ] || [ "$arg2" = "1" ]; then
					b1="94.140.14.15,94.140.15.16"; u1="https://family.adguard-dns.com/dns-query"
					b2="94.140.15.16,94.140.14.15"; u2="https://family.adguard-dns.com/dns-query"
				else
					b1="94.140.14.14,94.140.15.15"; u1="https://dns.adguard-dns.com/dns-query"
					b2="94.140.15.15,94.140.14.14"; u2="https://dns.adguard-dns.com/dns-query"
				fi
				;;
		esac
	fi
	$uci_cmd set https-dns-proxy.ark_doh1=https-dns-proxy
	$uci_cmd set "https-dns-proxy.ark_doh1.bootstrap_dns=$b1"
	$uci_cmd set "https-dns-proxy.ark_doh1.resolver_url=$u1"
	$uci_cmd set https-dns-proxy.ark_doh1.listen_addr='127.0.0.1'
	$uci_cmd set https-dns-proxy.ark_doh1.listen_port='5053'
	$uci_cmd set https-dns-proxy.ark_doh1.user='nobody'
	$uci_cmd set https-dns-proxy.ark_doh1.group='nogroup'
	$uci_cmd set https-dns-proxy.ark_doh2=https-dns-proxy
	$uci_cmd set "https-dns-proxy.ark_doh2.bootstrap_dns=$b2"
	$uci_cmd set "https-dns-proxy.ark_doh2.resolver_url=$u2"
	$uci_cmd set https-dns-proxy.ark_doh2.listen_addr='127.0.0.1'
	$uci_cmd set https-dns-proxy.ark_doh2.listen_port='5054'
	$uci_cmd set https-dns-proxy.ark_doh2.user='nobody'
	$uci_cmd set https-dns-proxy.ark_doh2.group='nogroup'
	uci ${root_prefix:+-c "$root_prefix/etc/config"} commit https-dns-proxy 2>/dev/null || true
	if [ -z "$root_prefix" ]; then
		[ -x /etc/init.d/https-dns-proxy ] || return 1
		/etc/init.d/https-dns-proxy enable >/dev/null 2>&1 || true
		/etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true
		local _doh_try=0 _doh_ok=0
		while [ "$_doh_try" -lt 6 ]; do
			if pgrep -f 'https-dns-proxy' >/dev/null 2>&1 && {
				awk 'NR>1 {split($2,a,":"); if (toupper(a[2])=="13BD" || toupper(a[2])=="13BE") ok=1} END {exit !ok}' /proc/net/udp 2>/dev/null || \
				netstat -uln 2>/dev/null | grep -Eq ':505[34]([[:space:]]|$)'
			}; then _doh_ok=1; break; fi
			usleep 350000 2>/dev/null || sleep 1
			_doh_try=$((_doh_try + 1))
		done
		if [ "$_doh_ok" -ne 1 ]; then
			logger -t ark-doh "Circuit Breaker: https-dns-proxy nao respondeu em 5053/5054; mantendo DNS sem redirecionamento DoH."
			/etc/init.d/https-dns-proxy stop >/dev/null 2>&1 || true
			return 1
		fi
	fi
	$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_server 2>/dev/null || true
	$uci_cmd delete dhcp.@dnsmasq[0].doh_backup_noresolv 2>/dev/null || true
	$uci_cmd delete dhcp.@dnsmasq[0].doh_server 2>/dev/null || true
	$uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5053' 2>/dev/null || true
	$uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5054' 2>/dev/null || true
	$uci_cmd add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'
	$uci_cmd add_list dhcp.@dnsmasq[0].server='127.0.0.1#5054'
	$uci_cmd set dhcp.@dnsmasq[0].noresolv='1'
	uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
	return 0
}

# ---------------------------------------------------------------------------
# Transactional Mutation Guard (prevents concurrent UCI commits / service reloads
# while guaranteeing zero ghost locks via kill -0 PID check + 25s stale TTL)
# ---------------------------------------------------------------------------
ark_is_readonly_action() {
	local act="${1:-}"
	local sub="${2:-}"
	case "$act" in
		audit-system|ark-doctor)
			shift
			local _arg
			for _arg in "$@"; do
				case "$_arg" in --auto|auto) return 0 ;; esac
			done
			for _arg in "$@"; do
				case "$_arg" in
					--fix|fix|fix-run|doctor-fix|fix=1) return 1 ;;
				esac
			done
			return 0
			;;
		doctor-fix|fix-run)
			return 1
			;;
		doctor-run|doctor-status|doctor-log|update-wan-led|update-led-alert|led-detect-topology|led-calibrate-curves)
			return 0
			;;
		rrm-simulate|cluster-peers|sqm-resource-plan|pppoe-xray|dns-turbo-benchmark|wireguard-client-conf-get|netwatch-history|netwatch-export|netwatch-probe-once|nat-stun-probe|rpc-disconnect-test|*-stage|*-status|*-status-*|*-get|*-list|*-check|*-audit|*-info|*-discover|*-fingerprints|*-stations|*-processes|*-logs|*-log|*-telemetry|*-qr|features|fast-targets|speedtest-result|autowan-can-convert|autowan-can-convert-wan|speedify-user)
			return 0
			;;
		ksmbd-disk-action)
			case "$sub" in
				format-prepare|benchmark|status|get|list|check|scan|discover|audit|info)
					return 0
					;;
			esac
			;;
		profile|feature-dev-mode|feature-menu-policy|ksmbd-control|nlbwmon-action)
			case "$sub" in
				status|get|list|check|scan|discover|audit|info)
					return 0
					;;
			esac
			;;
	esac
	return 1
}

# Aquisição não bloqueante com PID real de subshell e recuperação segura por TTL (pós-SIGKILL/ENOSPC).
ark_try_lock_dir() {
	local lock_path="$1" owner_pid="" current_pid="" my_pid="" lock_mtime="" now_ts="" ttl="${ARK_LOCK_ORPHAN_TTL:-30}"
	case "$ttl" in ''|*[!0-9]*) ttl=30 ;; esac
	ark_current_pid my_pid
	if ! mkdir "$lock_path" 2>/dev/null; then
		owner_pid=""
		[ -r "$lock_path/pid" ] && read -r owner_pid < "$lock_path/pid" 2>/dev/null || true
		case "$owner_pid" in
			''|0|*[!0-9]*)
				lock_mtime="$(_ark_file_mtime "$lock_path" || true)"
				now_ts="$(date +%s 2>/dev/null || echo 0)"
				case "$now_ts" in ''|*[!0-9]*) now_ts=0 ;; esac
				if [ -z "$lock_mtime" ] || [ "$now_ts" -le 0 ] || [ $((now_ts - lock_mtime)) -lt "$ttl" ]; then return 1; fi
				owner_pid=""
				;;
			*)
				kill -0 "$owner_pid" 2>/dev/null && return 1
				;;
		esac
		mkdir "$lock_path/reap" 2>/dev/null || return 1
		current_pid=""
		[ -r "$lock_path/pid" ] && read -r current_pid < "$lock_path/pid" 2>/dev/null || true
		case "$current_pid" in
			''|0|*[!0-9]*) [ -z "$owner_pid" ] || { rmdir "$lock_path/reap" 2>/dev/null || true; return 1; } ;;
			*)
				if { [ -n "$owner_pid" ] && [ "$current_pid" != "$owner_pid" ]; } || kill -0 "$current_pid" 2>/dev/null; then
					rmdir "$lock_path/reap" 2>/dev/null || true; return 1
				fi
				;;
		esac
		rm -f "$lock_path/pid" "$lock_path/ts" "$lock_path/cmd" 2>/dev/null || true
		rmdir "$lock_path/reap" 2>/dev/null || return 1
		rmdir "$lock_path" 2>/dev/null || return 1
		mkdir "$lock_path" 2>/dev/null || return 1
	fi
	if ! printf '%s\n' "$my_pid" > "$lock_path/pid"; then
		rm -f "$lock_path/pid" 2>/dev/null || true
		rmdir "$lock_path" 2>/dev/null || true
		return 1
	fi
	return 0
}

ark_mutation_lock_is_held() {
	local _my_pid="" _lock_dir="${ARK_ROOT}/tmp/ark_mutation.lock" _disk_pid=""
	[ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ] || return 1
	case "${ARK_MUTATION_LOCK_PID:-}" in
		''|0|*[!0-9]*) return 1 ;;
	esac
	kill -0 "$ARK_MUTATION_LOCK_PID" 2>/dev/null || return 1
	ark_current_pid _my_pid
	if [ "$ARK_MUTATION_LOCK_PID" = "$_my_pid" ]; then
		if [ -f "$_lock_dir/pid" ]; then
			_disk_pid=""
			read -r _disk_pid < "$_lock_dir/pid" 2>/dev/null || true
			[ "$_disk_pid" = "$_my_pid" ] || return 1
		fi
		return 0
	fi
	[ -f "$_lock_dir/pid" ] || return 1
	_disk_pid=""
	read -r _disk_pid < "$_lock_dir/pid" 2>/dev/null || true
	[ "$_disk_pid" = "$ARK_MUTATION_LOCK_PID" ] || return 1
	return 0
}

ark_acquire_mutation_lock() {
	local cmd_name="${1:-unknown}"
	local lock_dir="${ARK_ROOT}/tmp/ark_mutation.lock"
	local wait_ticks=0 max_wait_ticks=12 _my_pid=""
	mkdir -p "${ARK_ROOT}/tmp" 2>/dev/null || true
	while ! ark_try_lock_dir "$lock_dir"; do
		wait_ticks=$((wait_ticks + 1))
		if [ "$wait_ticks" -ge "$max_wait_ticks" ]; then
			echo "Outra alteração ainda está sendo aplicada no roteador. Aguarde concluir." >&2
			return 1
		fi
		sleep 1
	done
	ark_current_pid _my_pid
	printf '%s\n' "$_my_pid" > "$lock_dir/pid" 2>/dev/null || true
	date +%s > "$lock_dir/ts" 2>/dev/null || true
	printf '%s\n' "$cmd_name" > "$lock_dir/cmd" 2>/dev/null || true
	export ARK_MUTATION_LOCK_HELD=1
	export ARK_MUTATION_LOCK_PID="$_my_pid"
	return 0
}

ark_release_mutation_lock() {
	[ "${_ark_has_mut_lock:-0}" = "1" ] || return 0
	_ark_has_mut_lock=0
	export ARK_MUTATION_LOCK_HELD=0
	export ARK_MUTATION_LOCK_PID=""
	trap - EXIT INT TERM HUP
	ark_invalidate_caches
	local lock_dir="${ARK_ROOT}/tmp/ark_mutation.lock"
	local owner_pid="" _my_pid=""
	ark_current_pid _my_pid
	owner_pid=""
	[ -f "$lock_dir/pid" ] && read -r owner_pid < "$lock_dir/pid" 2>/dev/null || true
	if [ "$owner_pid" = "$_my_pid" ]; then
		rm -f "$lock_dir/pid" "$lock_dir/ts" "$lock_dir/cmd" 2>/dev/null || true
		rmdir "$lock_dir" 2>/dev/null || rm -rf "$lock_dir" 2>/dev/null || true
	fi
}

ark_invalidate_caches() {
	local pfx="${ARK_ROOT:-}"
	rm -f \
		"${pfx}/tmp/ark-hw-cache.ts" "${pfx}/tmp/ark-hw-cache.json" "${pfx}/tmp/ark-hw-info-cache.ts" \
		"${pfx}/tmp/ark-perf-cache.ts" "${pfx}/tmp/ark-perf-cache.json" "${pfx}/tmp/ark-perf-status-cache.ts" \
		"${pfx}/tmp/ark-stations-cache.ts" "${pfx}/tmp/ark-stations-cache.json" \
		"${pfx}/tmp/ark-mwan-cache.ts" "${pfx}/tmp/ark-mwan-cache.json" \
		"${pfx}/tmp/ark-lan-cache.ts" "${pfx}/tmp/ark-lan-cache.json" \
		"${pfx}/tmp/ark-features.cache" "${pfx}/tmp/ark-router-features.json" \
		"${pfx}/tmp/ark_dashboard_cache.json" "${pfx}/tmp/ark-ap-uplink" \
		2>/dev/null || true
}

ark_restore_mutation_trap() {
	if [ "${_ark_has_mut_lock:-0}" = "1" ]; then
		trap 'ark_release_mutation_lock' EXIT
		trap 'ark_release_mutation_lock; exit 130' INT TERM HUP
	else
		trap - EXIT INT TERM HUP
	fi
}

# Calibracao canonica de roaming/usteer e migracao versionada (fonte unica: /usr/lib/ark/roaming.sh)
if [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/roaming.sh" ]; then
	. "${ARK_LIB_DIR:-/usr/lib/ark}/roaming.sh"
elif [ -f "/usr/lib/ark/roaming.sh" ]; then
	. "/usr/lib/ark/roaming.sh"
fi

# Verifica bundle de CAs TLS (suporta ARK_ROOT/ARK_TLS_CA_FILE em testes)
ark_tls_ca_available() {
	local root_prefix f
	root_prefix="${ARK_ROOT:-}"
	[ -n "${ARK_TLS_CA_FILE:-}" ] && { [ -s "$ARK_TLS_CA_FILE" ]; return $?; }
	[ -s "${root_prefix}/etc/ssl/certs/ca-certificates.crt" ] || [ -s "${root_prefix}/etc/ssl/cert.pem" ] && return 0
	for f in "${root_prefix}/etc/ssl/certs/"*.crt "${root_prefix}/etc/ssl/certs/"*.pem; do
		[ -s "$f" ] && return 0
	done
	return 1
}
# Retorna 0 quando validacao TLS estrita pode ser exigida (CA presente + relogio >= 2024-01-01)
ark_tls_verify_ready() {
	local epoch
	[ "${ARK_TLS_STRICT:-0}" = "1" ] && return 0
	ark_tls_ca_available || return 1
	epoch="${ARK_TLS_CLOCK_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	case "$epoch" in ''|*[!0-9]*) epoch=0 ;; esac
	[ "$epoch" -ge 1704067200 ] 2>/dev/null
}
ark_wget_tls() { if ark_tls_verify_ready; then wget "$@"; else wget --no-check-certificate "$@"; fi; }
ark_curl_tls() { if ark_tls_verify_ready; then curl "$@"; else curl -k "$@"; fi; }
ark_uclient_tls() { if ark_tls_verify_ready; then uclient-fetch "$@"; else uclient-fetch --no-check-certificate "$@"; fi; }
# Diretorio runtime privado (0700) para artefatos executaveis de firewall (evita /tmp 1777 em producao)
ark_fw_runtime_dir() {
	local d
	if [ -n "${ARK_ROOT:-}" ]; then d="${ARK_ROOT}/tmp"; else d="/var/run/ark-fw"; fi
	[ -d "$d" ] || (umask 077; mkdir -p "$d" 2>/dev/null || true)
	[ -z "${ARK_ROOT:-}" ] && chmod 0700 "$d" 2>/dev/null || true
	printf '%s' "$d"
}
_ark_http_emit_err() {
	local token="$1" detail="${2:-}" msg
	detail="$(printf '%s' "$detail" | tr '\r\n\t' '   ' | tr -cd '\040-\176' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' | cut -c1-180)"
	[ -n "$detail" ] && msg="${token}: ${detail}" || msg="$token"
	printf '%s\n' "$msg" >&2
	[ -n "${ARK_HTTP_ERR_FILE:-}" ] && printf '%s\n' "$msg" > "$ARK_HTTP_ERR_FILE" 2>/dev/null || true
}
_ark_http_check_ready() {
	local epoch
	[ "${ARK_TLS_STRICT:-0}" = "1" ] && return 0
	if ! ark_tls_ca_available; then
		_ark_http_emit_err "TLS_NO_CA" "CA certificate bundle missing (/etc/ssl/certs/ca-certificates.crt). Install ca-bundle."
		return 1
	fi
	epoch="${ARK_TLS_CLOCK_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	case "$epoch" in ''|*[!0-9]*) epoch=0 ;; esac
	if [ "$epoch" -lt 1704067200 ] 2>/dev/null; then
		_ark_http_emit_err "TLS_CLOCK" "System clock unsynchronized (epoch=$epoch). Synchronize NTP before downloading."
		return 1
	fi
	return 0
}
_ark_http_classify_failure() {
	local url="$1" client="$2" rc="$3" raw_err="$4" epoch is_uclient=0
	[ "$client" = "uclient-fetch" ] && is_uclient=1
	if [ "$client" = "wget" ]; then
		case "$(readlink -f "$(command -v wget 2>/dev/null)" 2>/dev/null || true)" in *uclient-fetch*) is_uclient=1 ;; esac
		[ "$is_uclient" -eq 0 ] && wget --help 2>&1 | grep -qi "uclient" && is_uclient=1
	fi
	epoch="${ARK_TLS_CLOCK_EPOCH:-$(date +%s 2>/dev/null || echo 0)}"
	case "$epoch" in ''|*[!0-9]*) epoch=0 ;; esac
	printf '%s' "$raw_err" | grep -qiE 'not yet valid|not valid yet|ASN_BEFORE_DATE|ASN_AFTER_DATE|BADCERT_FUTURE|BADCERT_EXPIRED|certificate has expired' && { _ark_http_emit_err "TLS_CLOCK" "$raw_err"; return 0; }
	if printf '%s' "$raw_err" | grep -qiE 'ca-certificates|CAfile|CApath|local issuer|unknown issuer|certificate verify failed|SSL certificate problem|no CA|self[- ]signed'; then
		if [ "$epoch" -lt 1797206400 ] 2>/dev/null && [ -z "${ARK_TLS_CLOCK_EPOCH:-}" ]; then
			_ark_http_emit_err "TLS_CLOCK" "TLS verification failed with clock behind build baseline (epoch=$epoch): $raw_err"
		else
			_ark_http_emit_err "TLS_NO_CA" "$raw_err"
		fi
		return 0
	fi
	printf '%s' "$raw_err" | grep -qiE 'error: 404|HTTP[^0-9]*404|404 Not Found' && { _ark_http_emit_err "HTTP_404" "$raw_err"; return 0; }
	printf '%s' "$raw_err" | grep -qiE 'error: 403|HTTP[^0-9]*403|403 Forbidden|rate limit|error: 429|HTTP[^0-9]*429' && { _ark_http_emit_err "HTTP_403_RATELIMIT" "$raw_err"; return 0; }
	if [ "$is_uclient" -eq 1 ]; then
		case "$url" in https://github.com/*)
			if [ -z "$raw_err" ] || printf '%s' "$raw_err" | grep -qiE 'timed out|timeout|4096|header|Download failed|Connection|HTTP error|Failed'; then
				_ark_http_emit_err "UCLIENT_CSP_TIMEOUT" "${raw_err:-uclient-fetch failed/timed out on github.com >4KB CSP header}"; return 0
			fi ;;
		esac
	fi
	{ [ "$rc" -eq 28 ] || printf '%s' "$raw_err" | grep -qiE 'timed out|timeout'; } && { _ark_http_emit_err "NET_TIMEOUT" "${raw_err:-Request timed out (exit $rc)}"; return 0; }
	_ark_http_emit_err "NET_ERROR" "${raw_err:-Download failed (client=$client exit=$rc)}"
}
_ark_http_should_retry_v4() {
	local rc="$1" raw_err="$2"
	printf '%s' "$raw_err" | grep -qiE 'error: 404|HTTP[^0-9]*404|404 Not Found|error: 403|HTTP[^0-9]*403|403 Forbidden|rate limit|not yet valid|expired|local issuer|CAfile|CApath|certificate verify failed' && return 1
	case "$rc" in 6|7|28|52|56) return 0 ;; esac
	[ -z "$raw_err" ] || printf '%s' "$raw_err" | grep -qiE 'timed out|timeout|Could not resolve|Failed to connect|Network is unreachable|Connection refused|Connection reset|Failed to establish|Download failed'
}
_ark_http_run_wget_like() {
	local client="$1" timeout="$2" ua_hdr="$3" extra_header="$4" tmp_dest="$5" url="$6" err_file="$7"
	local rc=0 raw_err="" retry_rc=0 retry_err _uchlp
	set -- -T "$timeout" -q
	[ -n "$ua_hdr" ] && set -- "$@" --header="$ua_hdr"
	[ -n "$extra_header" ] && set -- "$@" --header="$extra_header"
	"$client" "$@" -O "$tmp_dest" -- "$url" 2>"$err_file" || rc=$?
	[ "$rc" -eq 0 ] && return 0
	raw_err="$(cat "$err_file" 2>/dev/null || true)"
	if [ "$client" = "uclient-fetch" ] && { [ -n "$ua_hdr" ] || [ -n "$extra_header" ]; }; then
		_uchlp="$(uclient-fetch --help 2>&1 || true)"
		if [ -n "$_uchlp" ] && ! printf '%s' "$_uchlp" | grep -q -- '--header'; then
			[ -n "$extra_header" ] && return 125
			rc=0; uclient-fetch -T "$timeout" -q -O "$tmp_dest" -- "$url" 2>"$err_file" || rc=$?
			[ "$rc" -eq 0 ] && return 0
			raw_err="$(cat "$err_file" 2>/dev/null || true)"
		fi
	fi
	if _ark_http_should_retry_v4 "$rc" "$raw_err"; then
		"$client" -4 "$@" -O "$tmp_dest" -- "$url" 2>"$err_file" || retry_rc=$?
		[ "$retry_rc" -eq 0 ] && return 0
		retry_err="$(cat "$err_file" 2>/dev/null || true)"
		if printf '%s' "$retry_err" | grep -qiE 'unrecognized option|invalid option|unknown option'; then
			printf '%s' "$raw_err" > "$err_file" 2>/dev/null || true
		else
			rc="$retry_rc"
		fi
	fi
	return "$rc"
}
_ark_http_exec_strict() {
	local url="$1" tmp_dest="$2" timeout="${3:-35}" extra_header="${4:-}" max_bytes="${5:-}"
	local ua_hdr="" dest_dir err_file rc=1 client="none" raw_err="" retry_err
	case "$url" in https://*) ;; *) _ark_http_emit_err "TLS_POLICY" "Only https:// URLs are permitted."; return 1 ;; esac
	case "$url" in *[[:space:]]*) _ark_http_emit_err "TLS_POLICY" "Invalid URL containing whitespace."; return 1 ;; esac
	[ -n "$extra_header" ] && [ "$(printf '%s' "$extra_header" | tr -d '\r\n')" != "$extra_header" ] && { _ark_http_emit_err "TLS_POLICY" "Invalid HTTP header."; return 1; }
	_ark_http_check_ready || return 1
	case "$url" in https://api.github.com/*) case "$extra_header" in User-Agent:*|user-agent:*) ;; *) ua_hdr="User-Agent: ARK-Router" ;; esac ;; esac
	dest_dir="$(dirname "$tmp_dest")"; mkdir -p "$dest_dir" 2>/dev/null || true
	err_file="$(umask 077; mktemp "${dest_dir}/.ark-err.XXXXXX" 2>/dev/null || printf '%s/.ark-err.%s' "$dest_dir" "$$")"
	if command -v curl >/dev/null 2>&1; then
		client="curl"; rc=0
		set -- -fsSL --proto =https --proto-redir =https -m "$timeout"
		[ -n "$max_bytes" ] && set -- "$@" --max-filesize "$max_bytes"
		[ -n "$ua_hdr" ] && set -- "$@" -H "$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" -H "$extra_header"
		curl "$@" -o "$tmp_dest" -- "$url" 2>"$err_file" || rc=$?
		if [ "$rc" -ne 0 ]; then
			raw_err="$(cat "$err_file" 2>/dev/null || true)"
			if _ark_http_should_retry_v4 "$rc" "$raw_err"; then
				rc=0; curl -4 "$@" -o "$tmp_dest" -- "$url" 2>"$err_file" || rc=$?
				[ "$rc" -ne 0 ] && { retry_err="$(cat "$err_file" 2>/dev/null || true)"; [ -n "$retry_err" ] && raw_err="$retry_err"; }
			fi
		fi
	elif command -v wget >/dev/null 2>&1; then
		client="wget"; rc=0
		_ark_http_run_wget_like wget "$timeout" "$ua_hdr" "$extra_header" "$tmp_dest" "$url" "$err_file" || rc=$?
		[ "$rc" -ne 0 ] && raw_err="$(cat "$err_file" 2>/dev/null || true)"
	elif command -v uclient-fetch >/dev/null 2>&1; then
		client="uclient-fetch"; rc=0
		_ark_http_run_wget_like uclient-fetch "$timeout" "$ua_hdr" "$extra_header" "$tmp_dest" "$url" "$err_file" || rc=$?
		if [ "$rc" -eq 125 ]; then
			rm -f "$err_file" 2>/dev/null || true
			_ark_http_emit_err "HTTP_CLIENT_UNSUPPORTED" "Legacy uclient-fetch lacks --header support; install curl or wget-ssl."; return 1
		fi
		[ "$rc" -ne 0 ] && raw_err="$(cat "$err_file" 2>/dev/null || true)"
	else
		rm -f "$err_file" 2>/dev/null || true
		_ark_http_emit_err "HTTP_CLIENT_MISSING" "No HTTPS download client (curl, wget, uclient-fetch) available."; return 1
	fi
	rm -f "$err_file" 2>/dev/null || true
	[ "$rc" -eq 0 ] && { [ -n "${ARK_HTTP_ERR_FILE:-}" ] && rm -f "$ARK_HTTP_ERR_FILE" 2>/dev/null || true; return 0; }
	_ark_http_classify_failure "$url" "$client" "$rc" "$raw_err"; return 1
}
# Download HTTPS estrito para pacotes/binarios executaveis (proibe http://, redirect downgrade, --no-check-certificate / -k)
ark_http_download_strict() {
	local url="$1" dest="$2" timeout="${3:-35}" extra_header="${4:-}" dest_dir tmp_dest
	rm -f "$dest" 2>/dev/null || true
	dest_dir="$(dirname "$dest")"; mkdir -p "$dest_dir" 2>/dev/null || true
	tmp_dest="$(umask 077; mktemp "${dest_dir}/.ark-dl.XXXXXX" 2>/dev/null || printf '%s/.ark-dl.%s' "$dest_dir" "$$")"
	if _ark_http_exec_strict "$url" "$tmp_dest" "$timeout" "$extra_header" "" && [ -s "$tmp_dest" ] && [ ! -L "$tmp_dest" ]; then
		mv -f "$tmp_dest" "$dest" 2>/dev/null && return 0
	fi
	rm -f "$tmp_dest" "$dest" 2>/dev/null || true
	return 1
}
ark_http_get_strict() {
	local url="$1" header="${2:-}" max_bytes="${3:-524288}" tmp_get rc=1
	tmp_get="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/.ark-get.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/.ark-get.$$")"
	if _ark_http_exec_strict "$url" "$tmp_get" 10 "$header" "$max_bytes" && [ -f "$tmp_get" ] && [ ! -L "$tmp_get" ]; then
		head -c "$max_bytes" "$tmp_get"; rc=0
	fi
	rm -f "$tmp_get" 2>/dev/null || true
	return "$rc"
}
ark_github_release_asset_api_url() {
	local release_json="$1" asset_name="$2" api_url=""
	[ -s "$release_json" ] && [ -n "$asset_name" ] || return 1
	case "$asset_name" in *[!A-Za-z0-9._-]*) return 1 ;; esac
	command -v jsonfilter >/dev/null 2>&1 && api_url="$(jsonfilter -i "$release_json" -e "@.assets[@.name=\"$asset_name\"].url" 2>/dev/null | head -n 1 | tr -d '\r\n')"
	if [ -z "$api_url" ]; then
		api_url="$(awk -v target="$asset_name" '
			BEGIN { RS="{" }
			index($0, "/releases/assets/") {
				if (match($0, /"name"[ \t\r\n]*:[ \t\r\n]*"[^"]+"/)) {
					nm = substr($0, RSTART, RLENGTH); sub(/^"name"[ \t\r\n]*:[ \t\r\n]*"/, "", nm); sub(/"$/, "", nm)
					if (nm == target && match($0, /https:\/\/api\.github\.com\/repos\/[^"]+\/releases\/assets\/[0-9]+/)) { print substr($0, RSTART, RLENGTH); exit }
				}
			}
		' "$release_json" 2>/dev/null | head -n 1 | tr -d '\r\n')"
	fi
	case "$api_url" in https://api.github.com/repos/*/releases/assets/[0-9]*) printf '%s' "$api_url"; return 0 ;; esac
	return 1
}
# Verifica se instancia Jool NAT64 esta realmente ativa (jool status retorna 0 mesmo quando imprime "Dead")
ark_jool_instance_running() {
	local inst="${1:-ark_nat64}"
	command -v jool >/dev/null 2>&1 || return 1
	jool -i "$inst" instance status 2>/dev/null | grep -Eq '^[[:space:]]*Running[[:space:]]*$'
}

# --- Camada 1 (Midia WAN) & Camada 2 (Topologia/Tunel/VLAN/Framing) ---
ark_wan_media_normalize() {
	local v
	v="$(printf '%s' "${1:-}" | tr 'A-Z' 'a-z' | tr -d ' \t\r\n')"
	case "$v" in
		ftth_pon|xpon_bridge|xpon_vlan|ftth|fiber|gpon|xgs_pon|xgspon|epon|pon) printf 'ftth_pon\n' ;;
		docsis|dhcp_cable|cable|hfc|coax|coaxial) printf 'docsis\n' ;;
		vdsl_ptm|vdsl|vdsl2|gfast|g_fast|ptm) printf 'vdsl_ptm\n' ;;
		adsl_atm|adsl|adsl2|adsl2+|atm) printf 'adsl_atm\n' ;;
		starlink_leo|mobile_starlink|starlink|leo) printf 'starlink_leo\n' ;;
		lte_5g_fwa|lte|5g|4g|4g_5g|cellular|fwa|mobile|wwan) printf 'lte_5g_fwa\n' ;;
		wisp_radio|wisp|radio|ptmp) printf 'wisp_radio\n' ;;
		ethernet_direct|ethernet|direct|dedicated_static|dedicated) printf 'ethernet_direct\n' ;;
		*) printf 'auto\n' ;;
	esac
}

ark_wan_get_media() {
	local iface="${1:-wan}" raw wp proto sl_wan
	raw="$(_ark_uci get "network.${iface}.ark_wan_media" 2>/dev/null || true)"
	[ -n "$raw" ] && { ark_wan_media_normalize "$raw"; return 0; }
	if [ "$iface" = "wan" ] && [ "$(_ark_uci get equipe_dashboard.main.starlink_mode 2>/dev/null || true)" = "1" ]; then
		sl_wan="$(_ark_uci get equipe_dashboard.starlink.active_wan 2>/dev/null || echo wan)"
		[ -z "$sl_wan" ] || [ "$sl_wan" = "wan" ] && { printf 'starlink_leo\n'; return 0; }
	fi
	wp="$(_ark_uci get "equipe_dashboard.wan_profiles.${iface}" 2>/dev/null || true)"
	[ -n "$wp" ] && { ark_wan_media_normalize "$wp"; return 0; }
	if [ "$iface" = "wan" ]; then
		wp="$(_ark_uci get equipe_dashboard.main.wan_profile 2>/dev/null || true)"
		[ -n "$wp" ] && { ark_wan_media_normalize "$wp"; return 0; }
	fi
	if [ "$(_ark_uci get starlink_telemetry.global.enabled 2>/dev/null || true)" = "1" ]; then
		sl_wan="$(_ark_uci get equipe_dashboard.starlink.active_wan 2>/dev/null || echo wan)"
		[ "$sl_wan" = "$iface" ] && { printf 'starlink_leo\n'; return 0; }
	fi
	proto="$(_ark_uci get "network.${iface}.proto" 2>/dev/null || true)"
	case "$proto" in qmi|mbim|ncm|modemmanager|wwan|3g) printf 'lte_5g_fwa\n' ;; pppoa) printf 'adsl_atm\n' ;; *) printf 'auto\n' ;; esac
}

_ark_wg_iface_is_default_wan() {
	local wgif="$1" psec raips aips defr
	defr="$(_ark_uci get "network.${wgif}.defaultroute" 2>/dev/null || echo 0)"
	for psec in $(_ark_uci show network 2>/dev/null | sed -nE "s/^network\.([^.=]*)=(wireguard|amneziawg)_${wgif}$/\1/p"); do
		raips="$(_ark_uci get "network.${psec}.route_allowed_ips" 2>/dev/null || echo 0)"
		aips="$(_ark_uci get "network.${psec}.allowed_ips" 2>/dev/null || true)"
		if [ "$raips" = "1" ] || [ "$defr" = "1" ]; then
			case " $aips " in *"0.0.0.0/0"*|*"::/0"*) return 0 ;; esac
		fi
	done
	return 1
}

ark_wan_detect_tunnel() {
	local iface="${1:-wan}" proto s sp tl mtype has_wg=0
	proto="$(_ark_uci get "network.${iface}.proto" 2>/dev/null || true)"
	case "$proto" in
		dslite|464xlat|6rd|6in4) printf '%s\n' "$proto"; return 0 ;;
		map) mtype="$(_ark_uci get "network.${iface}.type" 2>/dev/null | tr 'A-Z' 'a-z')"; case "$mtype" in map-t|mapt) printf 'mapt\n' ;; *) printf 'mape\n' ;; esac; return 0 ;;
		wireguard|amneziawg) printf 'wireguard_wan\n'; return 0 ;;
	esac
	for s in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		[ "$(_ark_uci get "network.${s}.auto" 2>/dev/null || echo 1)" = "0" ] && continue
		[ "$(_ark_uci get "network.${s}.disabled" 2>/dev/null || echo 0)" = "1" ] && continue
		sp="$(_ark_uci get "network.${s}.proto" 2>/dev/null || true)"
		case "$sp" in
			dslite|map|464xlat|6rd|6in4)
				tl="$(_ark_uci get "network.${s}.tunlink" 2>/dev/null || true)"
				if [ "$tl" = "$iface" ] || [ "$tl" = "${iface}6" ] || [ "$tl" = "${iface}_6" ] || \
				   { [ "$iface" = "wan" ] && { [ "$tl" = "wan6" ] || [ "$tl" = "wan_6" ]; }; } || \
				   { [ -z "$tl" ] && { [ "$iface" = "wan" ] || [ "$iface" = "wan6" ]; } && { [ "$s" = "ark_clat6" ] || [ "$s" = "${iface}_4" ]; }; }; then
					if [ "$sp" = "map" ]; then
						mtype="$(_ark_uci get "network.${s}.type" 2>/dev/null | tr 'A-Z' 'a-z')"
						case "$mtype" in map-t|mapt) printf 'mapt\n' ;; *) printf 'mape\n' ;; esac
					else
						printf '%s\n' "$sp"
					fi
					return 0
				fi ;;
			wireguard|amneziawg) _ark_wg_iface_is_default_wan "$s" && has_wg=1 ;;
		esac
	done
	[ "$has_wg" -eq 1 ] && printf 'wireguard_wan\n' || printf 'none\n'
}

ark_has_tunnel_wan() {
	local s sp wan1_dis
	{ [ "$(_ark_uci get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" = "connected" ] || [ -d "${ARK_ROOT:-}/sys/class/net/connectify0" ]; } && return 0
	wan1_dis="$(_ark_uci get network.ark_ports.wan1_disabled 2>/dev/null || echo 0)"
	for s in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do
		[ "$s" = "wan" ] && [ "$wan1_dis" = "1" ] && continue
		[ "$(_ark_uci get "network.${s}.auto" 2>/dev/null || echo 1)" = "0" ] && continue
		[ "$(_ark_uci get "network.${s}.disabled" 2>/dev/null || echo 0)" = "1" ] && continue
		sp="$(_ark_uci get "network.${s}.proto" 2>/dev/null || true)"
		case "$sp" in
			dslite|map|464xlat|6rd|6in4) return 0 ;;
			wireguard|amneziawg) _ark_wg_iface_is_default_wan "$s" && return 0 ;;
		esac
	done
	return 1
}

ark_can_restore_fw4_offload() {
	local _fc _z _mw=0 _s _mi="${ARK_ROOT:-}/etc/init.d/mwan3"
	{ ark_is_satellite_or_ap || ark_is_hub_mode || ark_has_active_device_limits || ark_has_tunnel_wan || ark_einat_configured || ark_qsdk_ecm_owns_offload; } && return 1
	[ "$(_ark_uci get equipe_perf.settings.flow_offload_user_disabled 2>/dev/null || echo 0)" = "1" ] && return 1
	_ark_uci show sqm 2>/dev/null | grep -q "\.enabled='1'" && return 1
	_fc="$(_ark_uci get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)"; case "$_fc" in 1|2) return 1 ;; esac
	is_fw3 && { _z="$(firewall_wan_zone_section 2>/dev/null || true)"; [ -n "$_z" ] && [ "$(_ark_uci get "firewall.${_z}.fullcone" 2>/dev/null || echo 0)" = "1" ] && return 1; }
	case "$(_ark_uci get equipe_dashboard.ipv6.mode 2>/dev/null || true)" in ipv6_only|ipv6_clat) return 1 ;; esac
	ark_jool_instance_running 2>/dev/null && return 1
	if [ -f "${ARK_ROOT:-}/etc/config/mwan3" ] && [ "$(_ark_uci get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && { [ -n "${ARK_ROOT:-}" ] || { [ -x "$_mi" ] && "$_mi" enabled >/dev/null 2>&1; }; }; then
		for _s in $(_ark_uci show mwan3 2>/dev/null | sed -n 's/^mwan3\.\([a-zA-Z0-9_]*\)=interface$/\1/p'); do [ "$(_ark_uci get "mwan3.${_s}.enabled" 2>/dev/null || echo 0)" = "1" ] && _mw=$((_mw + 1)); done; [ "$_mw" -ge 2 ] && return 1
	fi
	return 0
}

ark_wan_has_vlan() {
	local iface="${1:-wan}" proto tl dev ds d_type d_ifn ark_v
	proto="$(_ark_uci get "network.${iface}.proto" 2>/dev/null || true)"
	case "$proto" in
		dslite|map|464xlat|6rd|6in4) tl="$(_ark_uci get "network.${iface}.tunlink" 2>/dev/null || echo wan6)"; dev="$(_ark_uci get "network.${tl}.device" 2>/dev/null || _ark_uci get "network.${tl}.ifname" 2>/dev/null || true)" ;;
		*) dev="$(_ark_uci get "network.${iface}.device" 2>/dev/null || _ark_uci get "network.${iface}.ifname" 2>/dev/null || true)" ;;
	esac
	case "$dev" in @*) dev="$(_ark_uci get "network.${dev#@}.device" 2>/dev/null || _ark_uci get "network.${dev#@}.ifname" 2>/dev/null || true)" ;; esac
	ark_v="$(_ark_uci get "network.${iface}.ark_vlan" 2>/dev/null || true)"
	if [ -n "$dev" ]; then
		for ds in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
			[ "$(_ark_uci get "network.${ds}.name" 2>/dev/null || true)" = "$dev" ] || continue
			d_type="$(_ark_uci get "network.${ds}.type" 2>/dev/null || true)"
			case "$d_type" in
				8021ad) printf 'qinq\n'; return 0 ;;
				8021q) d_ifn="$(_ark_uci get "network.${ds}.ifname" 2>/dev/null || true)"; case "$d_ifn" in *.[0-9]*) printf 'qinq\n'; return 0 ;; esac; printf 'vlan\n'; return 0 ;;
			esac
		done
		if ! is_swconfig || [ -n "$ark_v" ]; then
			case "$dev" in *.*.*) printf 'qinq\n'; return 0 ;; *.[0-9]*) printf 'vlan\n'; return 0 ;; esac
		fi
	fi
	[ -n "$ark_v" ] && [ "$ark_v" != "0" ] && { printf 'vlan\n'; return 0; }
	printf 'none\n'
}

ark_wan_recommended_framing() {
	local iface="${1:-wan}" media_ov="${2:-}" media proto tl tl_dev encaps vadd=0 ll="ethernet" ov=18 mpu=64 kw="none"
	[ -n "$media_ov" ] && media="$(ark_wan_media_normalize "$media_ov")" || media="$(ark_wan_get_media "$iface")"
	proto="$(_ark_uci get "network.${iface}.proto" 2>/dev/null || true)"
	case "$proto" in
		dslite|map|464xlat|6rd|6in4)
			tl="$(_ark_uci get "network.${iface}.tunlink" 2>/dev/null || echo wan6)"
			proto="$(_ark_uci get "network.${tl}.proto" 2>/dev/null || true)"
			tl_dev="$(_ark_uci get "network.${tl}.device" 2>/dev/null || _ark_uci get "network.${tl}.ifname" 2>/dev/null || true)"
			case "$tl_dev" in @*) proto="$(_ark_uci get "network.${tl_dev#@}.proto" 2>/dev/null || echo "$proto")" ;; esac ;;
	esac
	case "$(ark_wan_has_vlan "$iface")" in vlan) vadd=4 ;; qinq) vadd=8 ;; esac
	case "$media" in
		docsis|starlink_leo|lte_5g_fwa|wisp_radio) ov=18; [ "$proto" = "pppoe" ] && ov=26; ov=$((ov + vadd)) ;;
		ftth_pon) mpu=84; [ "$proto" = "pppoe" ] && ov=44 || ov=38; ov=$((ov + vadd)) ;;
		vdsl_ptm) kw="ptm"; [ "$proto" = "pppoe" ] && ov=30 || ov=22; ov=$((ov + vadd)) ;;
		adsl_atm) ll="atm"; mpu=0
			if [ "$proto" = "pppoa" ]; then encaps="$(_ark_uci get "network.${iface}.encaps" 2>/dev/null | tr 'A-Z' 'a-z')"; [ "$encaps" = "llc" ] && ov=14 || ov=10
			elif [ "$proto" = "pppoe" ]; then ov=44; else ov=32; fi ;;
		ethernet_direct) mpu=84; [ "$proto" = "pppoe" ] && ov=46 || ov=38; ov=$((ov + vadd)) ;;
		*) if [ "$proto" = "pppoe" ]; then ov=44; mpu=84; else ov=18; mpu=64; fi; ov=$((ov + vadd)) ;;
	esac
	printf '%s %s %s %s\n' "$ll" "$ov" "$mpu" "$kw"
}
ark_wifi_acs5_channels_for_country() {
	case "$(printf '%s' "${1:-00}" | tr 'a-z' 'A-Z')" in
		BR|US|CA|AU|MX|AR|CL|CO|PE|NZ|TW|IN|SG|PA) printf '36 40 44 48 149 153 157 161' ;;
		*) printf '36 40 44 48' ;;
	esac
}
ark_wifi_sync_5g_channels_for_country() {
	local radio="$1" cc="${2:-00}" band hwmode cur_ch cur_ht cur_acs cur_list allowed _ch
	[ -n "$radio" ] || return 0
	band="$(_ark_uci get "wireless.$radio.band" 2>/dev/null || true)"
	hwmode="$(_ark_uci get "wireless.$radio.hwmode" 2>/dev/null || true)"
	[ "$band" = "5g" ] || { [ -z "$band" ] && [ "$hwmode" = "11a" ]; } || return 0
	cur_ch="$(_ark_uci get "wireless.$radio.channel" 2>/dev/null || true)"
	cur_ht="$(_ark_uci get "wireless.$radio.htmode" 2>/dev/null || true)"
	cur_acs="$(_ark_uci get "wireless.$radio.acs_exclude_dfs" 2>/dev/null || echo 0)"
	cur_list="$(_ark_uci get "wireless.$radio.channels" 2>/dev/null | tr '\n' ' ' | awk '{$1=$1;print}')"
	allowed="$(ark_wifi_acs5_channels_for_country "$cc")"
	case "$cur_ht" in
		*160)
			if [ "$allowed" = "36 40 44 48" ] && [ -n "$cur_ch" ] && [ "$cur_ch" != "auto" ] && [ "$cur_ch" -ge 149 ] 2>/dev/null; then
				_ark_uci set "wireless.$radio.channel=36"; _ark_uci set "wireless.$radio.ieee80211h=1"; _ark_uci set "wireless.$radio.doth=1"; _ark_uci set "wireless.$radio.acs_exclude_dfs=0"
			fi
			return 0 ;;
	esac
	if [ "$allowed" = "36 40 44 48" ] && [ -n "$cur_ch" ] && [ "$cur_ch" != "auto" ] && [ "$cur_ch" -ge 149 ] 2>/dev/null; then
		_ark_uci set "wireless.$radio.channel=auto"; _ark_uci set "wireless.$radio.acs_exclude_dfs=1"; cur_ch="auto"; cur_acs="1"
	fi
	if { [ -z "$cur_ch" ] || [ "$cur_ch" = "auto" ]; } && { [ "$cur_acs" = "1" ] || [ "$cur_list" = "36 40 44 48" ] || [ "$cur_list" = "36 40 44 48 149 153 157 161" ]; }; then
		_ark_uci delete "wireless.$radio.channels" 2>/dev/null || true
		for _ch in $allowed; do _ark_uci add_list "wireless.$radio.channels=$_ch"; done
	fi
}
ark_set_igmp_snooping() {
	local val="${1:-0}" br_dev sec dname wsec wdev wband wmode target_m2u wchg=0
	[ "$val" = "1" ] && val="1" || val="0"
	br_dev="$(_ark_uci get network.lan.device 2>/dev/null || echo br-lan)"
	[ -n "$br_dev" ] || br_dev="br-lan"
	_ark_uci set "network.lan.igmp_snooping=$val"
	for sec in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
		dname="$(_ark_uci get "network.${sec}.name" 2>/dev/null || true)"
		if [ "$dname" = "$br_dev" ] || [ "$dname" = "br-lan" ]; then _ark_uci set "network.${sec}.igmp_snooping=$val"; fi
	done
	_ark_uci commit network 2>/dev/null || true
	[ -z "${ARK_ROOT:-}" ] && [ -w "/sys/class/net/${br_dev}/bridge/multicast_snooping" ] && printf '%s' "$val" > "/sys/class/net/${br_dev}/bridge/multicast_snooping" 2>/dev/null || true
	if [ -f "${ARK_ROOT:-}/etc/config/wireless" ]; then
		for wsec in $(_ark_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
			wmode="$(_ark_uci get "wireless.${wsec}.mode" 2>/dev/null || echo ap)"
			[ "$wmode" = "ap" ] || continue
			wdev="$(_ark_uci get "wireless.${wsec}.device" 2>/dev/null || true)"
			wband="$(_ark_uci get "wireless.${wdev}.band" 2>/dev/null || true)"
			[ -z "$wband" ] && case "$(_ark_uci get "wireless.${wdev}.hwmode" 2>/dev/null || true)" in 11a) wband="5g" ;; *) wband="2g" ;; esac
			if [ "$val" = "1" ] && { [ "$wband" = "5g" ] || [ "$wband" = "6g" ]; }; then target_m2u="1"; else target_m2u="0"; fi
			if [ "$(_ark_uci get "wireless.${wsec}.multicast_to_unicast" 2>/dev/null || echo '')" != "$target_m2u" ]; then
				_ark_uci set "wireless.${wsec}.multicast_to_unicast=$target_m2u"; wchg=1
			fi
		done
		[ "$wchg" -eq 1 ] && _ark_uci commit wireless 2>/dev/null || true
	fi
}

