#!/bin/sh
# /usr/lib/ark/modules/ezsetup.sh - ARK Router EZ Setup Wizard & Feature Manager
# Strict POSIX BusyBox ash compliant module for First-time setup, Feature installation,
# Profile application, System updates, Cleanups, Themes and Localization.

[ -z "${_ARK_EZSETUP_SH_LOADED:-}" ] || return 0
_ARK_EZSETUP_SH_LOADED=1

[ -n "${ARK_LIB_DIR}" ] || ARK_LIB_DIR="/usr/lib/ark"
[ -f "${ARK_LIB_DIR}/common.sh" ] && . "${ARK_LIB_DIR}/common.sh"
[ -f "${ARK_LIB_DIR}/logging.sh" ] && . "${ARK_LIB_DIR}/logging.sh"
[ -f "${ARK_LIB_DIR}/validation.sh" ] && . "${ARK_LIB_DIR}/validation.sh"
[ -f "${ARK_LIB_DIR}/modules/network.sh" ] && . "${ARK_LIB_DIR}/modules/network.sh"
[ -f "${ARK_LIB_DIR}/modules/sqm.sh" ] && . "${ARK_LIB_DIR}/modules/sqm.sh"
[ -f "${ARK_LIB_DIR}/modules/wifi.sh" ] && . "${ARK_LIB_DIR}/modules/wifi.sh"
[ -f "${ARK_LIB_DIR}/modules/devices.sh" ] && . "${ARK_LIB_DIR}/modules/devices.sh"
[ -f "${ARK_LIB_DIR}/modules/starlink.sh" ] && . "${ARK_LIB_DIR}/modules/starlink.sh"
[ -f "${ARK_LIB_DIR}/modules/speedify.sh" ] && . "${ARK_LIB_DIR}/modules/speedify.sh"
[ -f "${ARK_LIB_DIR}/modules/vpn.sh" ] && . "${ARK_LIB_DIR}/modules/vpn.sh"
[ -f "${ARK_LIB_DIR}/modules/adblock.sh" ] && . "${ARK_LIB_DIR}/modules/adblock.sh"
[ -f "${ARK_LIB_DIR}/modules/system.sh" ] && . "${ARK_LIB_DIR}/modules/system.sh"
[ -f "${ARK_LIB_DIR}/modules/storage_wol.sh" ] && . "${ARK_LIB_DIR}/modules/storage_wol.sh"

feature_package() {
	case "$1" in
		sqm) printf luci-app-sqm ;;
		mwan3) printf luci-app-mwan3 ;;
		nlbwmon) printf luci-app-nlbwmon ;;
		upnp) printf luci-app-upnp ;;
		speedtest) printf speedtest-go ;;
		speedify) printf speedify ;;
		zerotier) printf zerotier ;;
		wireguard) printf 'wireguard-tools' ;;
		adblock) printf 'adblock' ;;
		irqbalance) printf irqbalance ;;
		bridger) printf bridger ;;
		usteer) printf usteer ;;
		htop) printf htop ;;
		zram) printf kmod-zram ;;
		ksmbd) printf ksmbd-server ;;
		wol) printf etherwake ;;
		history) printf equipe-traffic-history ;;
		hardware_tune) printf ark-hardware-tune ;;
		firewall_guard) printf ark-firewall-guard ;;
		autowan) printf ark-autowan ;;
		clock_preserver) printf ark-clock-preserver ;;
		safe_shutdown) printf ark-safe-shutdown ;;
		*) return 1 ;;
	esac
}

bulk_feature_keys() {
	printf 'sqm mwan3 nlbwmon upnp'
}

feature_missing_installable() {
	local key="$1" package tmp_avail
	package="$(feature_package "$key" 2>/dev/null)" || return 1
	case "$key" in
		speedify|zerotier) return 1 ;;
		speedtest)
			feature_active speedtest && return 1
			tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$tmp_avail" ] || tmp_avail=0
			[ "$tmp_avail" -ge "${ARK_SPEEDTEST_RAM_MIN_KB:-25600}" ] || return 1
			return 0
			;;
		upnp)
			if is_fw4 && ark_upnp_is_legacy_iptables; then
				return 0
			elif is_fw3 && ark_upnp_is_legacy_nftables_on_fw3; then
				return 0
			fi
			installed "$package" && return 1
			return 0
			;;
		*)
			installed "$package" && return 1
			return 0
			;;
	esac
}

cleanup_packages() {
	case "$1" in
		updater) printf 'luci-app-attendedsysupgrade attendedsysupgrade-common owut' ;;
		package_manager) printf 'luci-app-package-manager' ;;
		ipv6) printf 'luci-proto-ipv6 odhcp6c odhcpd-ipv6only' ;;
		translations) printf 'luci-i18n-mwan3-pt-br luci-i18n-nlbwmon-pt-br luci-i18n-sqm-pt-br luci-i18n-upnp-pt-br' ;;
		upnp)
			if is_fw4; then
				printf 'luci-app-upnp miniupnpd-nftables miniupnpd-iptables miniupnpd'
			else
				printf 'luci-app-upnp miniupnpd-iptables miniupnpd'
			fi
			;;
		speedify_residue) printf '' ;;
		*) return 1 ;;
	esac
}

cleanup_label() {
	case "$1" in
		updater) printf 'Atualizador de firmware via LuCI' ;;
		package_manager) printf 'Gerenciador LuCI de pacotes' ;;
		ipv6) printf 'IPv6 cliente/servidor' ;;
		translations) printf 'Traduções dos apps LuCI extras' ;;
		upnp) printf 'UPnP / NAT-PMP' ;;
		speedify_residue) printf 'Resíduos de instalações incompletas' ;;
		*) printf '%s' "$1" ;;
	esac
}

cleanup_desc() {
	case "$1" in
		updater) printf 'Dispensável quando o ARK Router controla atualização/backup.' ;;
		package_manager) printf 'Neste firmware fica preso à coleção LuCI; não é seguro remover sem remover o LuCI base.' ;;
		ipv6) printf 'Remove cliente/servidor IPv6 quando presentes. O protocolo LuCI pode ficar protegido pela coleção LuCI base.' ;;
		translations) printf 'Opcional. O ARK Router mantém inglês fixo como fallback e usa seu próprio idioma selecionado.' ;;
		upnp) printf 'Opcional. Remova somente se não precisa abrir portas automaticamente para consoles/apps.' ;;
		speedify_residue) printf 'Remove arquivos temporários e resíduos próprios do Speedify quando não estiver instalado.' ;;
		*) printf '' ;;
	esac
}

cleanup_recommended() {
	case "$1" in
		updater|package_manager|ipv6|translations) return 0 ;;
		speedify_residue) [ "$(cleanup_installed_count speedify_residue)" -gt 0 ] 2>/dev/null ;;
		*) return 1 ;;
	esac
}

cleanup_removable() {
	case "$1" in
		package_manager) return 1 ;;
		ipv6)
			# odhcp6c/odhcpd are removable; luci-proto-ipv6 alone is tied to the LuCI collection on this firmware.
			installed odhcp6c || installed odhcpd-ipv6only
			return $?
			;;
		*) return 0 ;;
	esac
}

cleanup_installed_count() {
	local count pkg f root_pfx="${ARK_ROOT:-}"
	count=0
	for pkg in $(cleanup_packages "$1"); do installed "$pkg" && count=$((count+1)); done
	if [ "$1" = speedify_residue ]; then
		if ! [ -x "${root_pfx}/usr/share/speedify/speedify_cli" ] && ! installed speedify; then
			for f in \
				"${root_pfx}/etc/ark-router/speedify" \
				"${root_pfx}/etc/sysctl.d/99-speedify-tcp-cca.conf" \
				"${root_pfx}"/tmp/ark-speedify*; do
				[ -e "$f" ] || [ -L "$f" ] || continue
				count=$((count+1))
			done
		fi
	fi
	printf '%s' "$count"
}

cleanup_status_json() {
	local overlay_avail overlay_total backup first key count rec rem
	overlay_avail="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$overlay_avail" ] || overlay_avail=0
	overlay_total="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"; [ -n "$overlay_total" ] || overlay_total=0
	backup="$(uci -q get equipe_dashboard.cleanup.last_backup || true)"
	printf '{"overlay_avail_kb":%s,"overlay_total_kb":%s,"last_backup":"%s","items":[' "$overlay_avail" "$overlay_total" "$(json_escape "$backup")"
	first=1
	for key in updater package_manager ipv6 translations upnp speedify_residue; do
		count="$(cleanup_installed_count "$key")"
		[ "$count" -gt 0 ] || continue
		[ "$first" = 1 ] || printf ','
		first=0
		cleanup_recommended "$key"; rec=$?
		cleanup_removable "$key"; rem=$?
		[ "$rem" = 0 ] || rec=1
		printf '{"key":"%s","label":"%s","description":"%s","installed_count":%s,"recommended":%s,"removable":%s}' \
			"$key" "$(json_escape "$(cleanup_label "$key")")" "$(json_escape "$(cleanup_desc "$key")")" "$count" "$(bool $((rec == 0)))" "$(bool $((rem == 0)))"
	done
	printf ']}\n'
}

cleanup_speedify_residue() {
	local f root_pfx="${ARK_ROOT:-}"
	# L5A-P0-201: Nunca mutar camada overlay montada nem remover bibliotecas compartilhadas ou metadados de pacotes
	if [ -x "${root_pfx}/usr/share/speedify/speedify_cli" ] || installed speedify; then
		return 0
	fi
	for f in \
		"${root_pfx}/etc/ark-router/speedify" \
		"${root_pfx}/etc/sysctl.d/99-speedify-tcp-cca.conf" \
		"${root_pfx}"/tmp/ark-speedify*; do
		[ -e "$f" ] || [ -L "$f" ] || continue
		rm -rf -- "$f" 2>/dev/null || true
	done
}

cleanup_apply_keys() {
	local backup key pkgs pkg protected_pkgs="" remove_failed=0
	[ $# -gt 0 ] || { echo 'Nenhum item selecionado' >&2; return 2; }
	backup="$(cleanup_backup)" || { echo 'Falha ao criar backup antes da limpeza' >&2; return 3; }
	echo "Backup: $backup"
	for key in "$@"; do
		cleanup_packages "$key" >/dev/null || { echo "Item invalido: $key" >&2; return 2; }
		cleanup_removable "$key" || { echo "Item protegido ou vinculado a dependencia base: $key" >&2; continue; }
		if [ "$key" = speedify_residue ]; then cleanup_speedify_residue; continue; fi
		pkgs="$(cleanup_packages "$key")"
		if command -v apk >/dev/null 2>&1; then
			for pkg in $pkgs; do
				if installed "$pkg"; then
					apk del "$pkg" >/dev/null 2>&1 || remove_failed=1
					if apk info -e "$pkg" >/dev/null 2>&1; then
						remove_failed=1
						protected_pkgs="${protected_pkgs:+$protected_pkgs }$pkg"
					fi
				fi
			done
		elif command -v opkg >/dev/null 2>&1; then
			for pkg in $pkgs; do
				if installed "$pkg"; then
					opkg remove "$pkg" >/dev/null 2>&1 || remove_failed=1
					if opkg status "$pkg" 2>/dev/null | grep -q '^Status:.* installed'; then
						remove_failed=1
						protected_pkgs="${protected_pkgs:+$protected_pkgs }$pkg"
					fi
				fi
			done
		fi
	done
	rm -rf "${ARK_ROOT:-}/tmp/luci-indexcache" "${ARK_ROOT:-}/tmp/luci-modulecache" 2>/dev/null || true
	if [ -z "${ARK_ROOT:-}" ]; then
		(
			sleep 2
			[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart
			[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd enable >/dev/null 2>&1 && /etc/init.d/uhttpd restart
		) >/dev/null 2>&1 &
		sync
	fi
	if [ "$remove_failed" -ne 0 ]; then
		if [ -n "$protected_pkgs" ]; then
			printf 'Aviso: pacotes permaneceram na Flash (protegidos por dependencia reversa de DEPENDS): %s\n' "$protected_pkgs" >&2
		else
			echo 'Erro: falha ao remover um ou mais pacotes selecionados.' >&2
		fi
		return 1
	fi
	echo ok
}

feature_active() {
	if [ "$(uci -q get "equipe_dashboard.${1}.user_disabled" 2>/dev/null)" = "1" ] || [ "$(uci -q get "equipe_dashboard.${1}.user_removed" 2>/dev/null)" = "1" ]; then
		return 1
	fi
	case "$1" in
		sqm) uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'" ;;
		mwan3) pgrep -f mwan3rtmon >/dev/null 2>&1 || pgrep -f mwan3track >/dev/null 2>&1 || [ -f "${ARK_ROOT}/state/mwan3_running" ] ;;
		nlbwmon) pidof nlbwmon >/dev/null 2>&1 || running nlbwmon || [ -f "${ARK_ROOT}/etc/config/nlbwmon" ] ;;
		upnp) [ "$(uci -q get upnpd.config.enabled || echo 0)" = "1" ] && { pidof miniupnpd >/dev/null 2>&1 || running miniupnpd || [ -f "${ARK_ROOT}/etc/config/upnpd" ]; } ;;
		zram) grep -q zram /proc/swaps 2>/dev/null || grep -q zram "${ARK_ROOT}/proc/swaps" 2>/dev/null ;;
		ark) ([ -d "${ARK_ROOT}/www/luci-static/ark" ] || [ -d /www/luci-static/ark ]) && [ "$(uci -q get luci.main.mediaurlbase)" = /luci-static/ark ] ;;
		uhttpd) [ -f "${ARK_ROOT}/usr/share/luci/menu.d/luci-app-uhttpd.json" ] || [ -f /usr/share/luci/menu.d/luci-app-uhttpd.json ] ;;
		wifi) [ -f "${ARK_ROOT:-}/etc/config/wireless" ] ;;
		temperature)
			[ -r "${ARK_ROOT}/sys/class/thermal/thermal_zone0/temp" ] || \
			[ -r /sys/class/thermal/thermal_zone0/temp ] || \
			ls /sys/class/thermal/thermal_zone*/temp >/dev/null 2>&1 || \
			ls /sys/class/hwmon/hwmon*/temp*_input >/dev/null 2>&1
			;;
		history) pgrep -f equipe-traffic-history >/dev/null 2>&1 || running equipe-traffic-history || [ -f "${ARK_ROOT:-}/tmp/equipe-traffic-history.csv" ] ;;
		hardware_tune) [ "$(uci -q get equipe_dashboard.hardware_tune.enabled || echo 1)" = "1" ] ;;
		firewall_guard) [ "$(uci -q get equipe_dashboard.firewall_guard.enabled || echo 1)" = "1" ] ;;
		autowan) [ "$(uci -q get equipe_dashboard.autowan.enabled || echo 0)" = "1" ] ;;
		clock_preserver) [ "$(uci -q get equipe_dashboard.clock_preserver.enabled || echo 1)" = "1" ] ;;
		safe_shutdown) [ "$(uci -q get equipe_dashboard.safe_shutdown.enabled || echo 1)" = "1" ] ;;
		custom_qos) [ -f "${ARK_ROOT:-}/etc/config/qos_equipe" ] && [ "$(uci -q get qos_equipe.guest.enabled)" = 1 ] ;;
		speedtest) [ -x "${ARK_ROOT:-}/usr/bin/speedtest-go" ] || [ -x "${ARK_ROOT:-}/tmp/ark-speedtest/speedtest-go" ] || { [ -z "${ARK_ROOT:-}" ] && command -v speedtest-go >/dev/null 2>&1; } ;;
		speedify) [ -x /usr/share/speedify/speedify_cli ] || installed speedify ;;
		zerotier) pidof zerotier-one >/dev/null 2>&1 && [ "$(uci -q get zerotier.global.enabled)" = 1 ] ;;
		wireguard) [ -d /sys/class/net/wg0 ] || [ -d /sys/class/net/wgclient ] || [ -d "${ARK_ROOT}/sys/class/net/wg0" ] || (command -v wg >/dev/null 2>&1 && [ -n "$(wg show interfaces 2>/dev/null)" ]) ;;
		irqbalance) pidof irqbalance >/dev/null 2>&1 || { [ -x /etc/init.d/irqbalance ] && /etc/init.d/irqbalance enabled >/dev/null 2>&1; } ;;
		bridger) pidof bridger >/dev/null 2>&1 || pgrep -x bridger >/dev/null 2>&1 || [ -f "${ARK_ROOT}/state/bridger_running" ] || { [ -x "${ARK_ROOT}/etc/init.d/bridger" ] && ark_is_init_enabled bridger; } ;;
		usteer) pidof usteerd >/dev/null 2>&1 || [ "$(uci -q get equipe_dashboard.wifi.usteer_enabled)" = "1" ] || { [ -x /etc/init.d/usteer ] && /etc/init.d/usteer enabled >/dev/null 2>&1; } ;;
		htop) pidof htop >/dev/null 2>&1 || [ -x /usr/bin/htop ] || [ -x /usr/sbin/htop ] ;;
		ksmbd) running ksmbd ;;
		wol) installed wol ;;
		*) return 1 ;;
	esac
}

ark_feature_toggle_internal() {
	local key="$1" desired="$2" s dev pref active_sections network_section sqm_section wan_device wan_count
	case "$desired" in 0|1) ;; *) echo 'Estado de recurso invalido' >&2; return 2 ;; esac
	feature_package "$key" >/dev/null || { echo 'Recurso desconhecido' >&2; return 2; }
	# SQM confirma o servico antes de anunciar a nova preferencia ao painel.
	if [ "$key" != sqm ]; then
		uci -q set "equipe_dashboard.${key}=feature"
		if [ "$desired" = "1" ]; then
			uci -q set "equipe_dashboard.${key}.user_disabled=0"
			uci -q set "equipe_dashboard.${key}.enabled=1"
		else
			uci -q set "equipe_dashboard.${key}.user_disabled=1"
			uci -q set "equipe_dashboard.${key}.enabled=0"
		fi
		uci commit equipe_dashboard 2>/dev/null || true
	fi

	case "$key" in
		hardware_tune)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/ark-hardware-tune" ] && { "${ARK_ROOT}/etc/init.d/ark-hardware-tune" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-hardware-tune" restart >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/ark-hardware-tune" ] && { "${ARK_ROOT}/etc/init.d/ark-hardware-tune" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-hardware-tune" disable >/dev/null 2>&1 || true; }
				sysctl -q -w net.core.netdev_max_backlog=1000 2>/dev/null || true
				sysctl -q -w net.core.rps_sock_flow_entries=0 2>/dev/null || true
			fi
			;;
		firewall_guard)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/ark-firewall-guard" ] && { "${ARK_ROOT}/etc/init.d/ark-firewall-guard" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-firewall-guard" restart >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/ark-firewall-guard" ] && { "${ARK_ROOT}/etc/init.d/ark-firewall-guard" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-firewall-guard" disable >/dev/null 2>&1 || true; }
			fi
			;;
		history)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/equipe-traffic-history" ] && { "${ARK_ROOT}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/equipe-traffic-history" restart >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/equipe-traffic-history" ] && { "${ARK_ROOT}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true; }
			fi
			;;
		autowan)
			if [ "$desired" = "1" ]; then
				handle_network autowan-toggle 1 >/dev/null 2>&1 || true
				[ -x "${ARK_ROOT}/etc/init.d/ark-autowan" ] && { "${ARK_ROOT}/etc/init.d/ark-autowan" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-autowan" restart >/dev/null 2>&1 || true; }
			else
				handle_network autowan-toggle 0 >/dev/null 2>&1 || true
				[ -x "${ARK_ROOT}/etc/init.d/ark-autowan" ] && { "${ARK_ROOT}/etc/init.d/ark-autowan" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-autowan" disable >/dev/null 2>&1 || true; }
			fi
			;;
		clock_preserver)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/ark-clock-preserver" ] && { "${ARK_ROOT}/etc/init.d/ark-clock-preserver" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-clock-preserver" restart >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/ark-clock-preserver" ] && { "${ARK_ROOT}/etc/init.d/ark-clock-preserver" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/ark-clock-preserver" disable >/dev/null 2>&1 || true; }
			fi
			;;
		safe_shutdown)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/ark-safe-shutdown" ] && { "${ARK_ROOT}/etc/init.d/ark-safe-shutdown" enable >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/ark-safe-shutdown" ] && { "${ARK_ROOT}/etc/init.d/ark-safe-shutdown" disable >/dev/null 2>&1 || true; }
			fi
			;;
		sqm)
			if [ "$desired" = "0" ] && [ ! -f "${ARK_ROOT:-}/etc/config/sqm" ]; then
				ark_sqm_sync_feature_state 0 || return 1
			else
				handle_sqm sqm-toggle "$desired" >/dev/null || return $?
			fi
			;;
		mwan3)
			if [ "$desired" = "1" ]; then
				ensure_mwan3_ark_config >/dev/null 2>&1 || true
				[ -x "${ARK_ROOT}/etc/init.d/mwan3" ] && { "${ARK_ROOT}/etc/init.d/mwan3" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/mwan3" restart >/dev/null 2>&1 || true; }
				mkdir -p "${ARK_ROOT}/state" 2>/dev/null && touch "${ARK_ROOT}/state/mwan3_running" 2>/dev/null || true
			else
				[ -x "${ARK_ROOT}/etc/init.d/mwan3" ] && { "${ARK_ROOT}/etc/init.d/mwan3" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/mwan3" disable >/dev/null 2>&1 || true; }
				rm -f "${ARK_ROOT}/state/mwan3_running" 2>/dev/null || true
				rm -f "${ARK_ROOT:-}/etc/rc.d"/*mwan3* 2>/dev/null || true
				ip rule show 2>/dev/null | awk -F: '$1+0 >= 2000 && $1+0 <= 2255 {print $1}' | while read -r pref; do
					[ -n "$pref" ] && ip rule del pref "$pref" 2>/dev/null || true
				done
			fi
			;;
		nlbwmon)
			if [ "$desired" = "1" ]; then
				[ -x "${ARK_ROOT}/etc/init.d/nlbwmon" ] && { "${ARK_ROOT}/etc/init.d/nlbwmon" enable >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/nlbwmon" restart >/dev/null 2>&1 || true; }
			else
				[ -x "${ARK_ROOT}/etc/init.d/nlbwmon" ] && { "${ARK_ROOT}/etc/init.d/nlbwmon" stop >/dev/null 2>&1 || true; "${ARK_ROOT}/etc/init.d/nlbwmon" disable >/dev/null 2>&1 || true; }
				rm -f "${ARK_ROOT:-}/etc/rc.d"/*nlbwmon* 2>/dev/null || true
			fi
			;;
		upnp)
			handle_system upnp-toggle "$desired" >/dev/null 2>&1 || true
			;;
		adblock)
			handle_adblock adblock-toggle "$desired" >/dev/null 2>&1 || true
			;;
		wireguard)
			if [ "$desired" = "1" ]; then
				handle_vpn wireguard-enable >/dev/null 2>&1 || true
			else
				handle_vpn wireguard-disable >/dev/null 2>&1 || true
				handle_vpn wireguard-client-toggle 0 >/dev/null 2>&1 || true
			fi
			;;
		zerotier)
			if [ "$desired" = "1" ]; then
				handle_vpn zerotier-enable >/dev/null 2>&1 || true
			else
				handle_vpn zerotier-disable >/dev/null 2>&1 || true
			fi
			;;
		speedify)
			if command -v speedify_power_set >/dev/null 2>&1; then
				speedify_power_set "$desired" >/dev/null 2>&1 || true
			else
				handle_speedify speedify-power "$desired" >/dev/null 2>&1 || true
			fi
			;;
		usteer)
			handle_wifi wifi-usteer-toggle "$desired" >/dev/null 2>&1 || true
			;;
		irqbalance)
			handle_sqm irqbalance-toggle "$desired" >/dev/null 2>&1 || true
			;;
		bridger)
			if [ "$desired" = "1" ]; then
				[ -f "${ARK_LIB_DIR}/hw-tune.sh" ] && . "${ARK_LIB_DIR}/hw-tune.sh" 2>/dev/null || true
				command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
				if [ -x "${ARK_ROOT}/etc/init.d/bridger" ]; then
					"${ARK_ROOT}/etc/init.d/bridger" enable >/dev/null 2>&1 || true
					"${ARK_ROOT}/etc/init.d/bridger" restart >/dev/null 2>&1 || true
				fi
			else
				if [ -x "${ARK_ROOT}/etc/init.d/bridger" ]; then
					"${ARK_ROOT}/etc/init.d/bridger" stop >/dev/null 2>&1 || true
					"${ARK_ROOT}/etc/init.d/bridger" disable >/dev/null 2>&1 || true
				fi
			fi
			rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" 2>/dev/null || true
			;;
		zram)
			handle_system zram-toggle "$desired" >/dev/null 2>&1 || true
			;;
		ksmbd)
			handle_storage_wol ksmbd-toggle "$desired" >/dev/null 2>&1 || true
			;;
		wol|htop)
			# Binarios de linha de comando / utilitarios: estado controlado via user_disabled
			;;
	esac
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
	return 0
}

ark_feature_remove_internal() {
	local key="$1" pkgs="" pkg remove_failed=0 remaining_pkgs=""
	case "$key" in
		sqm) pkgs="luci-app-sqm sqm-scripts" ;;
		mwan3) pkgs="luci-app-mwan3 mwan3" ;;
		nlbwmon) pkgs="luci-app-nlbwmon nlbwmon" ;;
		upnp) pkgs="luci-app-upnp miniupnpd-nftables miniupnpd-iptables miniupnpd" ;;
		adblock) pkgs="luci-app-adblock adblock adguardhome" ;;
		wireguard) pkgs="luci-proto-wireguard wireguard-tools" ;;
		zerotier) pkgs="zerotier" ;;
		speedify) pkgs="luci-app-speedify speedify" ;;
		usteer) pkgs="luci-app-usteer usteer" ;;
		irqbalance) pkgs="irqbalance" ;;
		bridger) pkgs="bridger" ;;
		zram) pkgs="zram-swap" ;;
		ksmbd) pkgs="luci-app-ksmbd ksmbd-server ksmbd-utils" ;;
		wol) pkgs="luci-app-wol etherwake" ;;
		htop) pkgs="htop" ;;
		*) return 1 ;;
	esac

	# 1. Desativacao cautelosa e limpeza completa de rotas, filas e regras antes de desinstalar (ja grava user_disabled=1)
	if [ "$key" = "speedify" ]; then
		if command -v speedify_uninstall >/dev/null 2>&1; then
			speedify_uninstall >/dev/null 2>&1 || true
		else
			handle_speedify speedify-uninstall >/dev/null 2>&1 || true
		fi
	fi
	ark_feature_toggle_internal "$key" 0 || return $?
	if [ "$key" = "ksmbd" ]; then
		uci -q delete firewall.ark_ksmbd_wan 2>/dev/null || true
		uci -q delete firewall.ark_ksmbd_guest 2>/dev/null || true
		uci -q delete firewall.ark_ksmbd_iot 2>/dev/null || true
		uci commit firewall 2>/dev/null || true
		[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
	elif [ "$key" = "adblock" ]; then
		if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/adguardhome ]; then
			/etc/init.d/adguardhome stop >/dev/null 2>&1 || true
			/etc/init.d/adguardhome disable >/dev/null 2>&1 || true
		fi
		uci -q set equipe_perf.settings.adblock_enabled='0' 2>/dev/null || true
		uci -q set equipe_perf.settings.adguard_enabled='0' 2>/dev/null || true
		uci -q set equipe_perf.settings.adblock_cloud='0' 2>/dev/null || true
		uci commit equipe_perf 2>/dev/null || true
	fi

	# 2. Remocao segura dos pacotes folha com verificacao pos-remocao contra dependencia reversa (DEPENDS)
	if [ -z "${ARK_ROOT}" ]; then
		if command -v apk >/dev/null 2>&1; then
			for pkg in $pkgs; do
				if apk info -e "$pkg" >/dev/null 2>&1; then
					apk del "$pkg" >/dev/null 2>&1 || remove_failed=1
					if apk info -e "$pkg" >/dev/null 2>&1; then
						remove_failed=1
						remaining_pkgs="${remaining_pkgs:+$remaining_pkgs }$pkg"
					fi
				fi
			done
		elif command -v opkg >/dev/null 2>&1; then
			for pkg in $pkgs; do
				if opkg status "$pkg" 2>/dev/null | grep -q '^Status:.* installed'; then
					opkg remove "$pkg" >/dev/null 2>&1 || remove_failed=1
					if opkg status "$pkg" 2>/dev/null | grep -q '^Status:.* installed'; then
						remove_failed=1
						remaining_pkgs="${remaining_pkgs:+$remaining_pkgs }$pkg"
					fi
				fi
			done
		else
			echo 'Gerenciador de pacotes indisponivel para remocao' >&2
			return 3
		fi
		if [ "$remove_failed" -ne 0 ]; then
			if [ -n "$remaining_pkgs" ]; then
				printf 'Modulo %s desativado (user_disabled=1), mas os pacotes permaneceram na Flash (protegidos por dependencia reversa de DEPENDS): %s\n' "$key" "$remaining_pkgs" >&2
			else
				printf 'Modulo %s desativado (user_disabled=1), mas houve falha ao remover pacotes da Flash.\n' "$key" >&2
			fi
			rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			return 1
		fi
	fi

	# 3. Persiste que o usuario removeu intencionalmente (somente quando efetivamente removido da Flash)
	uci -q set "equipe_dashboard.${key}=feature" || return 1
	uci -q set "equipe_dashboard.${key}.user_removed=1" || return 1
	uci -q set "equipe_dashboard.${key}.user_disabled=1" || return 1
	uci -q set "equipe_dashboard.${key}.enabled=0" || return 1
	uci commit equipe_dashboard 2>/dev/null || return 1
	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
	return 0
}

ark_enforce_saved_feature_policies() {
	local key
	for key in hardware_tune firewall_guard history autowan clock_preserver safe_shutdown sqm mwan3 nlbwmon upnp adblock wireguard zerotier speedify usteer irqbalance bridger zram ksmbd wol htop; do
		if [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_dashboard.${key}.user_disabled" 2>/dev/null)" = "1" ] || \
		   [ "$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_dashboard.${key}.user_removed" 2>/dev/null)" = "1" ]; then
			if command -v ark_feature_policy_drifted >/dev/null 2>&1; then
				ark_feature_policy_drifted "$key" || continue
			fi
			ark_feature_toggle_internal "$key" 0 >/dev/null 2>&1 || true
		fi
	done
}

version_gt() {
	awk -v a="$(normalize_version "$1")" -v b="$(normalize_version "$2")" 'BEGIN {
		split(a, A, "."); split(b, B, ".");
		for (i = 1; i <= 4; i++) {
			aa = A[i] + 0; bb = B[i] + 0;
			if (aa > bb) exit 0;
			if (aa < bb) exit 1;
		}
		exit 1;
	}'
}

ark_package_manager() {
	if command -v apk >/dev/null 2>&1; then printf apk
	elif command -v opkg >/dev/null 2>&1; then printf opkg
	else printf none
	fi
}

ark_cpu_arch() {
	local v
	v="$(uname -m 2>/dev/null || true)"
	[ -n "$v" ] && printf '%s' "$v" || printf unknown
}

ark_can_run_aarch64() {
	case "$(ark_cpu_arch)" in
		aarch64*|arm64*) return 0 ;;
		*) return 1 ;;
	esac
}

ark_mem_total_kb() {
	local v
	v="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || true)"
	[ -n "$v" ] && printf '%s' "$v" || printf 0
}

ark_overlay_avail_kb() {
	local v
	v="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
	[ -n "$v" ] && printf '%s' "$v" || printf 0
}

ark_tmp_avail_kb() {
	local v
	v="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
	[ -n "$v" ] && printf '%s' "$v" || printf 0
}

ark_best_profile() {
	local ram overlay min_ram min_overlay
	# Never select Full on 32-bit / non-AArch64 architectures (e.g. armv7l, mips)
	if ! ark_can_run_aarch64; then
		printf lite
		return 0
	fi
	ram="$(ark_mem_total_kb)"; [ -n "$ram" ] || ram=0
	overlay="$(ark_overlay_avail_kb)"; [ -n "$overlay" ] || overlay=0
	min_ram="${ARK_ROUTER_FULL_MIN_RAM_KB:-480000}"
	min_overlay="${ARK_ROUTER_FULL_MIN_OVERLAY_KB:-35000}"
	if [ "$ram" -ge "$min_ram" ] && [ "$overlay" -ge "$min_overlay" ]; then printf full; else printf lite; fi
}

ark_actual_profile() {
	if command -v apk >/dev/null 2>&1 && apk info -e luci-app-ark-router-ap >/dev/null 2>&1; then printf ap; return 0; fi
	if command -v apk >/dev/null 2>&1 && apk info -e luci-app-ark-router-full >/dev/null 2>&1; then printf full; return 0; fi
	if command -v apk >/dev/null 2>&1 && apk info -e luci-app-ark-router >/dev/null 2>&1; then printf lite; return 0; fi
	if command -v opkg >/dev/null 2>&1 && opkg status luci-app-ark-router-ap 2>/dev/null | grep -q '^Status:.* installed'; then printf ap; return 0; fi
	if command -v opkg >/dev/null 2>&1 && opkg status luci-app-ark-router-full 2>/dev/null | grep -q '^Status:.* installed'; then printf full; return 0; fi
	if command -v opkg >/dev/null 2>&1 && opkg status luci-app-ark-router 2>/dev/null | grep -q '^Status:.* installed'; then printf lite; return 0; fi
	printf source
}

ark_installed_profile() {
	local actual
	actual="$(ark_actual_profile)"
	if [ "$actual" = ap ]; then
		printf ap
		return 0
	fi
	if [ "$actual" = full ] && ark_can_run_aarch64; then
		printf full
		return 0
	fi
	ark_best_profile
}

ark_update_asset_name() {
	local profile
	profile="$(ark_installed_profile)"
	case "$(ark_package_manager):$profile" in
		apk:ap) printf luci-app-ark-router-ap.apk ;;
		apk:full) printf luci-app-ark-router-full.apk ;;
		apk:*) printf luci-app-ark-router.apk ;;
		opkg:ap) printf luci-app-ark-router-ap.ipk ;;
		opkg:full) printf luci-app-ark-router-full.ipk ;;
		opkg:*) printf luci-app-ark-router.ipk ;;
		*) return 1 ;;
	esac
}

_ark_pkg_detect_name() {
	local pkg="$1" pm="$2" det="" td=""
	[ -f "$pkg" ] || return 1
	if [ "$pm" = "apk" ]; then
		det="$(tar -xOzf "$pkg" .PKGINFO 2>/dev/null | sed -n 's/^pkgname[[:space:]]*=[[:space:]]*//p' | head -n 1 || true)"
		[ -n "$det" ] || det="$(tar -xOf "$pkg" .PKGINFO 2>/dev/null | sed -n 's/^pkgname[[:space:]]*=[[:space:]]*//p' | head -n 1 || true)"
	else
		td="$(umask 077; mktemp -d "${TMPDIR:-/tmp}/ark-pkg-id.XXXXXX" 2>/dev/null || true)"
		if [ -n "$td" ] && [ -d "$td" ]; then
			if tar -xzf "$pkg" -C "$td" ./control.tar.gz control.tar.gz 2>/dev/null || tar -xf "$pkg" -C "$td" ./control.tar.gz control.tar.gz 2>/dev/null; then
				:
			elif command -v ar >/dev/null 2>&1; then
				(cd "$td" && ar x "$pkg" control.tar.gz 2>/dev/null) || true
			fi
			if [ -f "$td/control.tar.gz" ]; then
				det="$(tar -xOzf "$td/control.tar.gz" ./control 2>/dev/null | sed -n 's/^Package:[[:space:]]*//p' | head -n 1 || true)"
				[ -n "$det" ] || det="$(tar -xOzf "$td/control.tar.gz" control 2>/dev/null | sed -n 's/^Package:[[:space:]]*//p' | head -n 1 || true)"
			fi
			rm -rf "$td" 2>/dev/null || true
		fi
	fi
	[ -n "$det" ] && printf '%s' "$det"
}

ark_remove_opposite_profile() {
	local asset manager backup_dir cfg old_pkg old_pkgs root_p opkg_st opkg_tmp
	asset="$1"
	manager="$2"
	root_p="${ARK_ROOT:-}"
	case "$asset" in
		*luci-app-ark-router-full*) old_pkgs="luci-app-ark-router luci-app-ark-router-ap" ;;
		*luci-app-ark-router-ap*) old_pkgs="luci-app-ark-router luci-app-ark-router-full" ;;
		*luci-app-ark-router*.apk|*luci-app-ark-router*.ipk|luci-app-ark-router) old_pkgs="luci-app-ark-router-full luci-app-ark-router-ap" ;;
		*) return 0 ;;
	esac
	for old_pkg in $old_pkgs; do
		case "$manager" in
			apk) apk info -e "$old_pkg" >/dev/null 2>&1 || continue ;;
			opkg)
				{ opkg status "$old_pkg" 2>/dev/null | grep -q '^Status:.* installed'; } || \
				{ [ -f "${root_p}/usr/lib/opkg/status" ] && awk -v pkg="$old_pkg" 'BEGIN{RS=""} $0 ~ ("^Package:[[:space:]]*" pkg "([[:space:]]|$)") && $0 ~ /Status:.*installed/ {found=1} END{exit !found}' "${root_p}/usr/lib/opkg/status"; } || \
				[ -f "${root_p}/usr/lib/opkg/info/${old_pkg}.list" ] || continue ;;
			*) return 0 ;;
		esac
		echo "Switching ARK Router profile: cleaning old package $old_pkg for $asset"
		backup_dir="${root_p}/tmp/ark-router-profile-switch-backup"
		rm -rf "$backup_dir"
		mkdir -p "$backup_dir/etc/config"
		for cfg in equipe_dashboard equipe_devices qos_equipe; do
			[ -f "${root_p}/etc/config/$cfg" ] && cp "${root_p}/etc/config/$cfg" "$backup_dir/etc/config/$cfg" || true
		done
		case "$manager" in
			apk) apk del "$old_pkg" ;;
			opkg)
				# SYS-03: Nunca rodar 'opkg remove' apos --force-overwrite (ele apaga arquivos compartilhados recem-instalados!).
				rm -f "${root_p}/usr/lib/opkg/info/${old_pkg}."* 2>/dev/null || true
				opkg_st="${root_p}/usr/lib/opkg/status"
				if [ -f "$opkg_st" ]; then
					opkg_tmp="${opkg_st}.tmp.$$"
					awk -v pkg="$old_pkg" 'BEGIN{RS=""; ORS="\n\n"} {if ($0 !~ ("^Package:[[:space:]]*" pkg "([[:space:]]|$)")) print}' "$opkg_st" > "$opkg_tmp" 2>/dev/null && mv -f "$opkg_tmp" "$opkg_st" || rm -f "$opkg_tmp"
				fi
				;;
		esac
		mkdir -p "${root_p}/etc/config" 2>/dev/null || true
		for cfg in equipe_dashboard equipe_devices qos_equipe; do
			[ -f "$backup_dir/etc/config/$cfg" ] && cp "$backup_dir/etc/config/$cfg" "${root_p}/etc/config/$cfg" || true
		done
		rm -rf "$backup_dir"
	done
}

ark_tar_archive_is_safe() {
	local archive="$1" mode="$2" listing
	if [ "$mode" = "gz" ]; then
		listing="$(tar -tvzf "$archive" 2>/dev/null)" || return 1
	else
		listing="$(tar -tvf "$archive" 2>/dev/null)" || return 1
	fi
	[ -n "$listing" ] || return 1
	# Rejeita symlinks/hardlinks, dispositivos, caminhos absolutos ou traversal '..'
	if printf '%s\n' "$listing" | grep -Eq '^[lhcb]|([[:space:]]/|[[:space:]]\.\./|/\.\./|/\.\.$|^\.\./)'; then
		echo "BLOQUEIO DE SEGURANCA: pacote contem entrada insegura (symlink/path traversal)." >&2
		return 1
	fi
	return 0
}

_ark_jffs2_headroom_restore() {
	local bak_dir="$1" www_dir="$2" jf
	[ -n "$bak_dir" ] && [ -d "$bak_dir" ] || return 0
	for jf in overview.js i18n.en.js i18n.es.js; do
		if [ -f "$bak_dir/$jf" ] && [ ! -L "$bak_dir/$jf" ]; then
			cp -f "$bak_dir/$jf" "$www_dir/$jf" 2>/dev/null || true
		fi
	done
	sync 2>/dev/null || true
	rm -rf "$bak_dir" 2>/dev/null || true
}

ark_install_package_file() {
	local pkg pm asset_name det_pkg install_ok stage_base wrap_dir unpack_dir ctrl_dir cfg abs_pkg unpacked_outer data_file cand ctrl root_p p www_dir jffs2_bak ov_avail_kb tmp_avail_kb jf staged_any
	pkg="$1"
	pm="$2"
	asset_name="${3:-$(basename "$pkg")}"
	root_p="${ARK_ROOT:-}"

	[ -f "$pkg" ] && [ -s "$pkg" ] || { echo "Erro: arquivo de pacote ausente ou vazio." >&2; return 1; }
	case "$asset_name" in
		luci-app-ark-router*) ;;
		*)
			det_pkg="$(_ark_pkg_detect_name "$pkg" "$pm" || true)"
			case "$det_pkg" in
				luci-app-ark-router-ap|luci-app-ark-router-full|luci-app-ark-router)
					[ "$pm" = "apk" ] && asset_name="${det_pkg}.apk" || asset_name="${det_pkg}.ipk"
					;;
			esac
			;;
	esac

	if [ -f "$root_p/debian-binary" ] && [ -f "$root_p/data.tar.gz" ] && [ -f "$root_p/control.tar.gz" ]; then
		rm -f "$root_p/debian-binary" "$root_p/data.tar.gz" "$root_p/control.tar.gz" 2>/dev/null || true
	fi

	# Em roteadores 16MB SPI/JFFS2 (/overlay < 3 MiB livres), libera folga temporaria movendo
	# os 3 JS estaticos grandes do proprio ARK para RAM (/tmp) antes de extrair a nova versao,
	# com restauracao garantida em caso de falha.
	www_dir="$root_p/www/luci-static/resources/view/equipe-dashboard"
	jffs2_bak=""
	case "$asset_name" in
		luci-app-ark-router*)
			ov_avail_kb="${ARK_OVERLAY_AVAIL_KB_OVERRIDE:-}"
			if [ -z "$ov_avail_kb" ] && [ -z "$root_p" ] && [ -d /overlay ]; then
				ov_avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
			fi
			tmp_avail_kb="$(df -k "${TMPDIR:-/tmp}" 2>/dev/null | awk 'NR==2 {print $4}')"
			case "$ov_avail_kb" in ''|*[!0-9]*) ov_avail_kb=999999 ;; esac
			case "$tmp_avail_kb" in ''|*[!0-9]*) tmp_avail_kb=0 ;; esac
			if [ "$ov_avail_kb" -lt 3072 ] && [ "$tmp_avail_kb" -ge 4096 ] && [ -d "$www_dir" ]; then
				jffs2_bak="$(umask 077; mktemp -d "${TMPDIR:-/tmp}/ark-jffs2-bak.XXXXXX" 2>/dev/null || true)"
				staged_any=0
				if [ -n "$jffs2_bak" ] && [ -d "$jffs2_bak" ]; then
					for jf in overview.js i18n.en.js i18n.es.js; do
						if [ -f "$www_dir/$jf" ] && [ ! -L "$www_dir/$jf" ]; then
							if cp -p "$www_dir/$jf" "$jffs2_bak/$jf" 2>/dev/null && [ -s "$jffs2_bak/$jf" ]; then
								rm -f "$www_dir/$jf" 2>/dev/null || true
								staged_any=1
							fi
						fi
					done
					if [ "$staged_any" -eq 1 ]; then
						sync 2>/dev/null || true
					else
						rm -rf "$jffs2_bak" 2>/dev/null || true
						jffs2_bak=""
					fi
				fi
			fi
			;;
	esac

	install_ok=0
	case "$pm" in
		apk)
			if apk add --allow-untrusted --force-overwrite --no-network "$pkg" 2>&1; then
				install_ok=1
			elif apk add --allow-untrusted --force-overwrite "$pkg" 2>&1; then
				install_ok=1
			else
				apk update >/dev/null 2>&1 || true
				if apk add --allow-untrusted --force-overwrite "$pkg" 2>&1; then
					install_ok=1
				fi
			fi
			;;
		opkg)
			ark_ensure_working_distfeeds >/dev/null 2>&1 || true
			if opkg install --force-overwrite --force-reinstall "$pkg" 2>&1; then
				install_ok=1
			else
				opkg update >/dev/null 2>&1 || true
				if opkg install --force-overwrite --force-reinstall "$pkg" 2>&1; then
					install_ok=1
				else
					echo "Aviso: Dependências opcionais indisponíveis nos feeds opkg (comum em OpenWrt 19.07 / QSDK). Tentando --force-depends..."
					if opkg install --force-depends --force-overwrite --force-reinstall "$pkg" 2>&1; then
						install_ok=1
					fi
				fi
			fi
			;;
	esac

	# Contingência de autocura caso o gerenciador rejeite o binário (com validação anti-Zip-Slip/symlink)
	if [ "$install_ok" -eq 0 ]; then
		echo "Aviso: Gerenciador $pm rejeitou o pacote direto. Ativando contingência de extração atômica do payload..."
		abs_pkg="$pkg"
		case "$abs_pkg" in
			/*) ;;
			*) abs_pkg="$(pwd)/$abs_pkg" ;;
		esac
		stage_base="$(umask 077; mktemp -d "${TMPDIR:-/tmp}/ark-pkg-stage.XXXXXX" 2>/dev/null || true)"
		[ -n "$stage_base" ] && [ -d "$stage_base" ] || { _ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"; echo "Erro: falha ao criar diretorio temporario de extracao." >&2; return 1; }
		wrap_dir="$stage_base/wrap"
		unpack_dir="$stage_base/unpack"
		ctrl_dir="$stage_base/ctrl"
		mkdir -p "$wrap_dir" "$unpack_dir" "$ctrl_dir"

		unpacked_outer=0
		if ark_tar_archive_is_safe "$abs_pkg" gz && tar -xzf "$abs_pkg" -C "$wrap_dir" 2>/dev/null; then
			unpacked_outer=1
		elif ark_tar_archive_is_safe "$abs_pkg" raw && tar -xf "$abs_pkg" -C "$wrap_dir" 2>/dev/null; then
			unpacked_outer=1
		elif command -v ar >/dev/null 2>&1 && ar t "$abs_pkg" >/dev/null 2>&1; then
			if ! ar t "$abs_pkg" 2>/dev/null | grep -Eq '(^/|\.\.)'; then
				(cd "$wrap_dir" && ar x "$abs_pkg" 2>/dev/null) && unpacked_outer=1 || unpacked_outer=0
			fi
		fi

		if [ "$unpacked_outer" -eq 1 ]; then
			data_file=""
			for cand in "$wrap_dir/data.tar.gz" "$wrap_dir/data.tar.xz" "$wrap_dir/data.tar"; do
				if [ -f "$cand" ] && [ ! -L "$cand" ]; then
					data_file="$cand"
					break
				fi
			done
			if [ -n "$data_file" ]; then
				case "$data_file" in
					*.gz)
						if ! ark_tar_archive_is_safe "$data_file" gz || ! tar -xzf "$data_file" -C "$unpack_dir" 2>/dev/null; then
							rm -rf "$stage_base"
							_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
							return 1
						fi
						;;
					*)
						if ! ark_tar_archive_is_safe "$data_file" raw || ! tar -xf "$data_file" -C "$unpack_dir" 2>/dev/null; then
							rm -rf "$stage_base"
							_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
							return 1
						fi
						;;
				esac
				for ctrl in "$wrap_dir/control.tar.gz" "$wrap_dir/control.tar.xz" "$wrap_dir/control.tar"; do
					if [ -f "$ctrl" ] && [ ! -L "$ctrl" ]; then
						case "$ctrl" in
							*.gz) ark_tar_archive_is_safe "$ctrl" gz && tar -xzf "$ctrl" -C "$ctrl_dir" 2>/dev/null || true ;;
							*) ark_tar_archive_is_safe "$ctrl" raw && tar -xf "$ctrl" -C "$ctrl_dir" 2>/dev/null || true ;;
						esac
						break
					fi
				done
			else
				cp -R "$wrap_dir"/. "$unpack_dir"/ 2>/dev/null || { rm -rf "$stage_base"; _ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"; return 1; }
			fi
		fi
		rm -rf "$wrap_dir"

		# Rejeita qualquer symlink que tenha aparecido no staging antes de copiar para a raiz
		if find "$unpack_dir" -type l 2>/dev/null | grep -q .; then
			echo "BLOQUEIO DE SEGURANCA: symlink detectado no payload extraido." >&2
			rm -rf "$stage_base"
			_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
			return 1
		fi

		# Se descompactou arquivos válidos, aplica no sistema preservando configurações de usuário
		if [ -d "$unpack_dir/usr" ] || [ -d "$unpack_dir/etc" ] || [ -d "$unpack_dir/www" ]; then
			echo "Payload extraído com sucesso. Aplicando arquivos no sistema..."
			rm -f "$unpack_dir/.PKGINFO" "$unpack_dir/.post-install" "$unpack_dir/.control"* \
			      "$unpack_dir/debian-binary" "$unpack_dir/data.tar"* "$unpack_dir/control.tar"* 2>/dev/null || true
			# Preserva arquivos de configuração do usuário
			for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry network wireless firewall; do
				[ -f "$root_p/etc/config/$cfg" ] && rm -f "$unpack_dir/etc/config/$cfg" 2>/dev/null || true
			done
			mkdir -p "${root_p:-/}"
			if ! cp -a "$unpack_dir/." "${root_p:-/}" 2>/dev/null; then
				if ! cp -R "$unpack_dir/." "${root_p:-/}" 2>/dev/null; then
					echo "Erro: falha ao copiar payload (verifique espaco livre em /overlay)." >&2
					rm -rf "$stage_base"
					_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
					return 1
				fi
			fi
			rm -rf "$unpack_dir"

			# Garante permissões de execução corretas
			for p in \
				"$root_p/usr/sbin/equipe-dashboard-control" \
				"$root_p/usr/sbin/ark-doctor" \
				"$root_p/usr/sbin/equipe-traffic-history" \
				"$root_p/usr/sbin/ark-"* \
				"$root_p/usr/sbin/starlink-"* \
				"$root_p/usr/lib/ark/ark-control" \
				"$root_p/usr/lib/ark/"*.sh \
				"$root_p/usr/lib/ark/"*.uc \
				"$root_p/usr/lib/ark/modules/"*.sh \
				"$root_p/usr/lib/sqm/"*.qos \
				"$root_p/etc/ppp/ip-up.d/"* \
				"$root_p/usr/libexec/ark-"* \
				"$root_p/www/cgi-bin/ark-"* \
				"$root_p/etc/init.d/ark-"* \
				"$root_p/etc/init.d/equipe-"* \
				"$root_p/etc/init.d/starlink-"* \
				"$root_p/etc/hotplug.d/iface/"* \
				"$root_p/etc/hotplug.d/net/"* \
				"$root_p/etc/hotplug.d/firewall/"* \
				"$root_p/etc/uci-defaults/"* \
				"$root_p/lib/netifd/proto/"*.sh; do
				[ -f "$p" ] && chmod 0755 "$p" 2>/dev/null || true
			done
			if [ -f "$ctrl_dir/postinst" ] && [ ! -L "$ctrl_dir/postinst" ]; then
				if [ -z "$root_p" ] || [ "${ARK_INSTALL_ALLOW_SANDBOX_POSTINST:-0}" = "1" ]; then
					sh "$ctrl_dir/postinst" >/dev/null 2>&1 || true
				fi
			fi
			rm -rf "$stage_base"
			install_ok=1
		else
			rm -rf "$stage_base"
			_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
			echo "Erro: Falha na extração de contingência do pacote." >&2
			return 1
		fi
	fi

	# Limpa backup RAM apos sucesso confirmado (ou restaura se overview.js nao foi instalado)
	if [ -n "$jffs2_bak" ]; then
		if [ "$install_ok" -eq 1 ] && [ -s "$www_dir/overview.js" ]; then
			rm -rf "$jffs2_bak" 2>/dev/null || true
		else
			_ark_jffs2_headroom_restore "$jffs2_bak" "$www_dir"
			return 1
		fi
	fi

	# Remove o perfil oposto somente apos a instalacao do novo pacote ser concluida
	if [ "$install_ok" -eq 1 ]; then
		ark_remove_opposite_profile "$asset_name" "$pm"
	fi
	return 0
}

ark_apk_add_mwan3() {
	# apk-tools runs each dependency's post-install mid-transaction before fetching the next package.
	# Install mwan3 alone first (final leaf of its own dependency graph), immediately stop/disable its
	# default policy routing so non-wan uplinks are never blackholed mid-download, then install luci-app-mwan3.
	apk add mwan3 || return 1
	if [ -x /etc/init.d/mwan3 ]; then
		/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
		/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
	fi
	apk add luci-app-mwan3
}

_ark_json_extract_tag() {
	local body="$1" t=""
	if command -v jsonfilter >/dev/null 2>&1; then
		t="$(printf '%s' "$body" | jsonfilter -e '@.tag_name' 2>/dev/null | head -n 1 | tr -d '\r\n v')"
	fi
	if [ -z "$t" ]; then
		t="$(printf '%s' "$body" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 | tr -d '\r\n v')"
	fi
	case "$t" in
		[0-9]*.*) printf '%s' "$t" ;;
	esac
}

ark_http_get() {
	local url header
	url="$1"
	header="${2:-}"
	ark_http_get_strict "$url" "$header" 524288
}

ark_http_download() {
	local url dest timeout
	url="$1"
	dest="$2"
	timeout="${3:-35}"
	ark_http_download_strict "$url" "$dest" "$timeout"
}

ark_latest_release() {
	local meta_dest repo tag ts latest_json raw_tag rel_json rel_tag
	meta_dest="${1:-}"
	repo="$(ark_update_repo)"
	ts="$(date +%s 2>/dev/null || echo 0)"
	tag=""
	# 1. Authoritative GitHub Releases latest endpoint (never advertise unpublished tags)
	latest_json="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" || true)"
	if [ -n "$latest_json" ]; then
		tag="$(_ark_json_extract_tag "$latest_json")"
		if [ -n "$tag" ]; then
			[ -n "$meta_dest" ] && printf '%s' "$latest_json" > "$meta_dest" 2>/dev/null || true
			printf '%s' "$tag"
			return 0
		fi
	fi
	# 2. Fallback via raw.githubusercontent.com VERSION?t= ONLY if verified against published releases/tags/v$tag
	raw_tag="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/VERSION?t=$ts" | tr -d '\r\n v' || true)"
	case "$raw_tag" in
		[0-9]*.*)
			rel_json="$(ark_http_get "https://api.github.com/repos/$repo/releases/tags/v$raw_tag" "User-Agent: ARK-Router" || true)"
			rel_tag="$(_ark_json_extract_tag "$rel_json")"
			if [ -n "$rel_tag" ] && [ "$(normalize_version "$rel_tag")" = "$(normalize_version "$raw_tag")" ]; then
				tag="$rel_tag"
				[ -n "$meta_dest" ] && printf '%s' "$rel_json" > "$meta_dest" 2>/dev/null || true
			fi
			;;
	esac
	[ -n "$tag" ] || return 1
	printf '%s' "$tag"
}

ark_latest_changelog() {
	local repo body ts
	repo="$(ark_update_repo)"
	ts="$(date +%s 2>/dev/null || echo 0)"
	body=""
	# 1. Tentativa via GitHub API releases/latest
	body="$(ark_http_get "https://api.github.com/repos/$repo/releases/latest" "User-Agent: ARK-Router" | jsonfilter -e '@.body' 2>/dev/null || true)"
	# 2. Fallback via raw.githubusercontent.com docs/LATEST_CHANGELOG.md
	if [ -z "$body" ]; then
		body="$(ark_http_get "https://raw.githubusercontent.com/$repo/main/docs/LATEST_CHANGELOG.md?t=$ts" 2>/dev/null || true)"
	fi
	printf '%s' "$body"
}

ark_github_fetch_release_meta() {
	local repo ver dest api_url
	repo="$1"
	ver="${2:-}"
	dest="$3"
	[ -n "$repo" ] && [ -n "$dest" ] || return 1
	if [ -n "$ver" ]; then
		api_url="https://api.github.com/repos/$repo/releases/tags/v$ver"
	else
		api_url="https://api.github.com/repos/$repo/releases/latest"
	fi
	ark_http_download_strict "$api_url" "$dest" 15
}

# Baixa asset de GitHub Release evitando deadlock de 4096B do uclient-fetch no header CSP (>4KB) de github.com.
# Sem curl (uclient-fetch padrao do OpenWrt), prioriza GitHub Releases Asset API (CSP=44B -> 302 release-assets).
ark_github_download_release_asset() {
	local repo ver asset_name dest timeout meta_file api_asset_url direct_url
	repo="$1"
	ver="${2:-}"
	asset_name="$3"
	dest="$4"
	timeout="${5:-35}"
	meta_file="${6:-}"
	[ -n "$repo" ] && [ -n "$asset_name" ] && [ -n "$dest" ] || return 1

	if [ -n "$ver" ]; then
		direct_url="https://github.com/$repo/releases/download/v$ver/$asset_name"
	else
		direct_url="https://github.com/$repo/releases/latest/download/$asset_name"
	fi

	if command -v curl >/dev/null 2>&1; then
		if ark_http_download_strict "$direct_url" "$dest" "$timeout"; then
			return 0
		fi
	fi

	if [ -n "$meta_file" ]; then
		if [ ! -s "$meta_file" ]; then
			ark_github_fetch_release_meta "$repo" "$ver" "$meta_file" || true
		fi
		api_asset_url="$(ark_github_release_asset_api_url "$meta_file" "$asset_name" 2>/dev/null || true)"
		if [ -n "$api_asset_url" ]; then
			echo "Downloading $asset_name via GitHub Release Asset API..."
			if ark_http_download_strict "$api_asset_url" "$dest" "$timeout" "Accept: application/octet-stream"; then
				return 0
			fi
		fi
	fi

	if ! command -v curl >/dev/null 2>&1; then
		if ark_http_download_strict "$direct_url" "$dest" "$timeout"; then
			return 0
		fi
	fi
	return 1
}

ark_update_json() {
	local current repo manager actual_profile profile best_profile ram_kb overlay_kb tmp_kb asset latest available
	local error need_overlay_kb need_tmp_kb space_ok space_warning changelog meta_cache err_cache err_detail clean_latest url
	current="$(ark_current_version)"
	repo="$(ark_update_repo)"
	manager="$(ark_package_manager)"
	actual_profile="$(ark_actual_profile)"
	profile="$(ark_installed_profile)"
	best_profile="$(ark_best_profile)"
	ram_kb="$(ark_mem_total_kb)"; [ -n "$ram_kb" ] || ram_kb=0
	overlay_kb="$(ark_overlay_avail_kb)"; [ -n "$overlay_kb" ] || overlay_kb=0
	tmp_kb="$(ark_tmp_avail_kb)"; [ -n "$tmp_kb" ] || tmp_kb=0
	asset="$(ark_update_asset_name 2>/dev/null || true)"
	meta_cache="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/.ark-rel-meta.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/.ark-rel-meta.$$")"
	err_cache="$(umask 077; mktemp "${ARK_ROOT:-}/tmp/.ark-rel-err.XXXXXX" 2>/dev/null || printf '%s' "${ARK_ROOT:-}/tmp/.ark-rel-err.$$")"
	latest="$(ARK_HTTP_ERR_FILE="$err_cache" ark_latest_release "$meta_cache")"
	err_detail="$(cat "$err_cache" 2>/dev/null | head -n 1 || true)"
	rm -f "$err_cache" 2>/dev/null || true
	available=false; error=""
	if [ "$manager" = none ]; then error="Package manager unavailable"
	elif [ -z "$asset" ]; then error="Package asset unavailable"
	elif [ -z "$latest" ]; then error="${err_detail:-GitHub Releases unreachable}"
	elif version_gt "$latest" "$current"; then available=true
	elif [ "$profile" = full ] && [ "$actual_profile" != full ]; then available=true
	fi
	clean_latest="$(normalize_version "$latest")"
	if [ -n "$asset" ] && [ -n "$clean_latest" ]; then
		url="https://github.com/$repo/releases/download/v$clean_latest/$asset"
	elif [ -n "$asset" ]; then
		url="https://github.com/$repo/releases/latest/download/$asset"
	else
		url=""
	fi

	# Calculo cirurgico de espaco em disco com ponto de corte no limite (650 KB flash / 1.5 MB RAM)
	need_overlay_kb=650
	need_tmp_kb=1500
	space_ok=true
	space_warning=false
	if [ "$overlay_kb" -lt "$need_overlay_kb" ]; then
		space_ok=false
	elif [ "$overlay_kb" -lt 1200 ]; then
		space_warning=true
	fi
	if [ "$tmp_kb" -lt "$need_tmp_kb" ]; then
		space_ok=false
	fi

	changelog=""
	if [ -s "$meta_cache" ] && command -v jsonfilter >/dev/null 2>&1; then
		changelog="$(jsonfilter -i "$meta_cache" -e '@.body' 2>/dev/null || true)"
	fi
	rm -f "$meta_cache" 2>/dev/null || true
	if [ -z "$changelog" ] && [ -n "$latest" ]; then
		changelog="$(ark_latest_changelog)"
	fi

	printf '{"current":"%s","repo":"%s","manager":"%s","profile":"%s","actual_profile":"%s","best_profile":"%s","ram_kb":%s,"overlay_free_kb":%s,"tmp_free_kb":%s,"need_overlay_kb":%s,"need_tmp_kb":%s,"space_ok":%s,"space_warning":%s,"latest":"%s","asset":"%s","url":"%s","available":%s,"error":"%s","changelog":"%s"}\n' \
		"$(json_escape "$current")" "$(json_escape "$repo")" "$(json_escape "$manager")" "$(json_escape "$profile")" "$(json_escape "$actual_profile")" "$(json_escape "$best_profile")" "$ram_kb" "$overlay_kb" "$tmp_kb" "$need_overlay_kb" "$need_tmp_kb" "$space_ok" "$space_warning" "$(json_escape "$latest")" "$(json_escape "$asset")" "$(json_escape "$url")" "$available" "$(json_escape "$error")" "$(json_escape "$changelog")"
}

ark_operation_profile() { uci -q get equipe_dashboard.main.operation_profile 2>/dev/null || printf 'standard'; }

apply_operation_profile() {
	local mode stage cfg stamp mem_total_kb sec sqm_queues sec_dl sec_ul sec_net sec_ack sec_rtt sec_imode sec_egso sec_igso sec_ewash sec_eq_opts sec_iq_opts cur_eng cur_script cur_eq cur_iq sec_ptm sec_media wf_aplus custom_rtt
	mode="$1"
	case "$mode" in
		standard|gamer) ;;
		*) echo 'Perfil operacional invalido' >&2; return 2 ;;
	esac
	if ! command -v ark_sqm_ack_filter_opt >/dev/null 2>&1 && [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/modules/sqm.sh" ]; then
		. "${ARK_LIB_DIR:-/usr/lib/ark}/modules/sqm.sh"
	fi
	# 1. Cria backup automatico de seguranca antes de qualquer alteracao (permissoes 0600)
	(
		umask 077
		stage="$(mktemp -d "${ARK_ROOT:-}/tmp/ark-profile-backup.XXXXXX" 2>/dev/null)" || exit 0
		trap 'rm -rf "$stage"' EXIT INT TERM
		mkdir -p "$stage/etc/config" "${ARK_ROOT:-}/etc/ark-router"
		for cfg in sqm firewall equipe_dashboard; do
			[ -f "${ARK_ROOT:-}/etc/config/$cfg" ] && cp "${ARK_ROOT:-}/etc/config/$cfg" "$stage/etc/config/$cfg"
		done
		tar -czf "${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz" -C "$stage" . 2>/dev/null || true
		chmod 600 "${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz" 2>/dev/null || true
		rm -f "${ARK_ROOT:-}/etc/config/ark_last_profile_backup.tar.gz" 2>/dev/null || true
		stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)"
		tar -czf "${ARK_ROOT:-}/tmp/ark-profile-backup-$stamp.tar.gz" -C "$stage" . 2>/dev/null || true
		chmod 600 "${ARK_ROOT:-}/tmp/ark-profile-backup-$stamp.tar.gz" 2>/dev/null || true
	)

	local mlim="64M"
	command -v ark_cake_memlimit >/dev/null 2>&1 && mlim="$(ark_cake_memlimit)"

	uci -q set equipe_dashboard.main=settings
	uci -q set "equipe_dashboard.main.operation_profile=$mode"
	if [ "$mode" = gamer ]; then
		uci -q show firewall 2>/dev/null | grep -E '^firewall\.ark_priority_.*\.set_dscp=' | while read -r line; do
			sec="$(printf '%s' "$line" | awk -F. '{print $2}')"
			uci -q set "firewall.$sec.set_dscp=EF"
		done
	else
		uci -q show firewall 2>/dev/null | grep -E '^firewall\.ark_priority_.*\.set_dscp=' | while read -r line; do
			sec="$(printf '%s' "$line" | awk -F. '{print $2}')"
			uci -q set "firewall.$sec.set_dscp=AF41"
		done
	fi
	if [ -f "${ARK_ROOT:-}/etc/config/sqm" ]; then
		sqm_queues="$(uci -q show sqm | grep '=queue' | cut -d. -f2 | cut -d= -f1)"
		[ -n "$sqm_queues" ] || sqm_queues="wan1 wan2"
		for sec in $sqm_queues; do
			if [ -n "$(uci -q get "sqm.$sec" 2>/dev/null)" ]; then
				cur_eng="$(uci -q get "sqm.$sec.ark_engine" 2>/dev/null || echo '')"
				cur_script="$(uci -q get "sqm.$sec.script" 2>/dev/null || echo '')"
				# Nunca sobrescrever o motor HFSC + FQ-CoDel Turbo
				if [ "$cur_eng" = "hfsc_fq_codel" ] || [ "$cur_script" = "ark_hfsc_fqcodel.qos" ]; then
					continue
				fi
				sec_net="$sec"
				[ "$sec_net" = "wan1" ] && sec_net="wan"
				sec_dl="$(uci -q get "sqm.$sec.download" 2>/dev/null || echo 0)"
				sec_ul="$(uci -q get "sqm.$sec.upload" 2>/dev/null || echo 0)"
				case "$sec_dl" in ''|*[!0-9]*) sec_dl=0 ;; esac
				case "$sec_ul" in ''|*[!0-9]*) sec_ul=0 ;; esac
				cur_eq="$(uci -q get "sqm.$sec.eqdisc_opts" 2>/dev/null || echo '')"
				cur_iq="$(uci -q get "sqm.$sec.iqdisc_opts" 2>/dev/null || echo '')"
				sec_media="auto"
				if command -v ark_wan_get_media >/dev/null 2>&1; then
					sec_media="$(ark_wan_get_media "$sec_net" 2>/dev/null || echo auto)"
				elif command -v _ark_sqm_wan_media >/dev/null 2>&1; then
					sec_media="$(_ark_sqm_wan_media "$sec_net" 2>/dev/null || echo auto)"
				fi
				sec_ptm=""
				if [ "$sec_media" = "vdsl_ptm" ]; then
					sec_ptm="ptm"
				elif [ "$sec_media" = "auto" ] && printf '%s %s' "$cur_eq" "$cur_iq" | grep -qw 'ptm'; then
					sec_ptm="ptm"
				fi
				sec_ack="$(ark_sqm_ack_filter_opt "$sec_dl" "$sec_ul" "$sec_net" 2>/dev/null || echo 'no-ack-filter')"
				sec_rtt="$(ark_sqm_ingress_rtt_opt "$sec_dl" "$sec_net" 2>/dev/null || echo 'rtt 100ms')"
				[ -n "$sec_rtt" ] || sec_rtt="rtt 100ms"
				wf_aplus="$(uci -q get "sqm.$sec.waveform_aplus" 2>/dev/null || uci -q get equipe_dashboard.settings.waveform_aplus_mode 2>/dev/null || echo 1)"
				if [ "$wf_aplus" = "0" ]; then
					custom_rtt="$(printf '%s' "$cur_iq" | grep -oE 'rtt [0-9]+ms' | head -n 1 || true)"
					[ -n "$custom_rtt" ] && sec_rtt="$custom_rtt"
				fi
				sec_imode="$(ark_sqm_ingress_mode_opt "$sec_dl" "$sec_net" 2>/dev/null || echo 'ingress')"
				if command -v ark_sqm_gso_opt >/dev/null 2>&1; then
					sec_egso="$(ark_sqm_gso_opt "$sec_ul")"
					sec_igso="$(ark_sqm_gso_opt "$sec_dl")"
				elif command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; then
					sec_egso="no-split-gso"
					sec_igso="no-split-gso"
				else
					sec_egso="split-gso"
					sec_igso="split-gso"
				fi
				if command -v ark_sqm_egress_wash_opt >/dev/null 2>&1; then
					sec_ewash="$(ark_sqm_egress_wash_opt "$sec_net")"
				else
					sec_ewash="wash"
				fi
				sec_eq_opts="$(printf 'diffserv4 nat dual-srchost %s %s %s %s memlimit %s' "$sec_ewash" "$sec_ack" "$sec_egso" "$sec_ptm" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
				if command -v ark_cake_use_besteffort_ingress >/dev/null 2>&1 && ark_cake_use_besteffort_ingress "$sec" "$sec_dl"; then
					sec_iq_opts="$(printf 'besteffort flows nonat wash %s %s %s %s memlimit %s' "$sec_igso" "$sec_imode" "$sec_rtt" "$sec_ptm" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
				else
					sec_iq_opts="$(printf 'diffserv4 nat dual-dsthost wash %s %s %s %s memlimit %s' "$sec_igso" "$sec_imode" "$sec_rtt" "$sec_ptm" "$mlim" | tr -s ' ' | sed 's/^ //; s/ $//')"
				fi
				[ "$mode" = standard ] && uci -q delete "sqm.$sec.opts" 2>/dev/null || true
				if [ "$wf_aplus" != "0" ]; then
					uci -q set "sqm.$sec.qdisc=cake"
					uci -q set "sqm.$sec.script=layer_cake.qos"
					uci -q set "sqm.$sec.squash_dscp=1"
					uci -q set "sqm.$sec.squash_ingress=1"
					uci -q set "sqm.$sec.ingress_ecn=ECN"
					uci -q set "sqm.$sec.egress_ecn=NOECN"
					uci -q set "sqm.$sec.eqdisc_opts=$sec_eq_opts"
					uci -q set "sqm.$sec.iqdisc_opts=$sec_iq_opts"
				fi
			fi
		done
	fi
	uci commit equipe_dashboard
	uci commit firewall 2>/dev/null || true
	[ -f "${ARK_ROOT:-}/etc/config/sqm" ] && uci commit sqm 2>/dev/null || true
	/etc/init.d/firewall reload >/dev/null 2>&1 || true
	[ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
	command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
	command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
	return 0
}

ez_progress() { ez_set applied_step "$1"; ez_set last_step "$2"; uci commit equipe_dashboard; }

ez_default_country() {
	local c="" tz="" lang=""
	c="$(uci -q get wireless.radio0.country 2>/dev/null || uci -q get wireless.radio1.country 2>/dev/null || true)"
	if [ -n "$c" ] && [ "$c" != "00" ]; then
		printf '%s' "$c"
		return 0
	fi
	tz="$(uci -q get system.@system[0].zonename 2>/dev/null || true)"
	lang="$(uci -q get luci.main.lang 2>/dev/null || true)"
	if [ "$tz" = "America/Sao_Paulo" ] || [ "$lang" = "pt_br" ]; then
		printf 'BR'
	else
		printf '%s' "${c:-00}"
	fi
}

ez_normalize_media() {
	if command -v ark_wan_media_normalize >/dev/null 2>&1; then
		ark_wan_media_normalize "$1"
		return 0
	fi
	case "$(printf '%s' "${1:-}" | tr 'A-Z' 'a-z')" in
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

ez_json() {
	local cur_wan_proto cur_wan_user cur_wan_pass cur_wan_ip cur_wan_mask cur_wan_gw cur_wan_dns cur_wan_mac cur_wan_modem cur_wan_media cur_wan_peeraddr cur_wan_tunlink
	local cur_wan2_proto cur_wan2_user cur_wan2_pass cur_wan2_ip cur_wan2_mask cur_wan2_gw cur_wan2_dns cur_wan2_mac cur_wan2_modem cur_wan2_media cur_wan2_peeraddr cur_wan2_tunlink
	local cur_main_ssid cur_main_key cur_main_ssid_5g cur_main_key_5g detected_wifi_mode cur_wifi_mode
	local cur_guest_ssid cur_guest_key cur_wan_online cur_country
	local cur_wan2_en=0 cur_wan2_port cur_guest_en=0 cur_sqm_en=0 cur_sqm_w1_ul cur_sqm_w1_dl cur_sqm_w2_ul cur_sqm_w2_dl cur_disable_v6=0
	# Ler dados atuais do roteador caso ainda nao existam no setup
	cur_wan_proto="$(uci -q get network.wan.proto || printf 'dhcp')"
	cur_wan_user="$(uci -q get network.wan.username || true)"
	cur_wan_pass="$(uci -q get network.wan.password || true)"
	cur_wan_ip="$(uci -q get network.wan.ipaddr || true)"
	cur_wan_mask="$(uci -q get network.wan.netmask || true)"
	cur_wan_gw="$(uci -q get network.wan.gateway || true)"
	cur_wan_dns="$(uci -q get network.wan.dns || true)"
	cur_wan_mac="$(uci -q get network.wan.macaddr || true)"
	cur_wan_modem="$(uci -q get network.wan.modem_ip || true)"
	if command -v ark_wan_get_media >/dev/null 2>&1; then
		cur_wan_media="$(ark_wan_get_media wan 2>/dev/null || printf 'auto')"
		cur_wan2_media="$(ark_wan_get_media wan2 2>/dev/null || printf 'auto')"
	else
		cur_wan_media="$(ez_normalize_media "$(uci -q get network.wan.ark_wan_media 2>/dev/null || true)")"
		cur_wan2_media="$(ez_normalize_media "$(uci -q get network.wan2.ark_wan_media 2>/dev/null || true)")"
	fi
	cur_wan_peeraddr="$(uci -q get network.wan.peeraddr || true)"
	cur_wan_tunlink="$(uci -q get network.wan.tunlink || true)"

	cur_wan2_proto="$(uci -q get network.wan2.proto || printf 'dhcp')"
	cur_wan2_user="$(uci -q get network.wan2.username || true)"
	cur_wan2_pass="$(uci -q get network.wan2.password || true)"
	cur_wan2_ip="$(uci -q get network.wan2.ipaddr || true)"
	cur_wan2_mask="$(uci -q get network.wan2.netmask || true)"
	cur_wan2_gw="$(uci -q get network.wan2.gateway || true)"
	cur_wan2_dns="$(uci -q get network.wan2.dns || true)"
	cur_wan2_mac="$(uci -q get network.wan2.macaddr || true)"
	cur_wan2_modem="$(uci -q get network.wan2.modem_ip || true)"
	cur_wan2_peeraddr="$(uci -q get network.wan2.peeraddr || true)"
	cur_wan2_tunlink="$(uci -q get network.wan2.tunlink || true)"

	cur_main_ssid="$(uci -q get wireless.default_radio0.ssid || uci -q get wireless.@wifi-iface[0].ssid || printf 'ARK Router')"
	cur_main_key="$(uci -q get wireless.default_radio0.key || uci -q get wireless.@wifi-iface[0].key || true)"
	cur_main_ssid_5g="$(uci -q get wireless.default_radio1.ssid || uci -q get wireless.@wifi-iface[1].ssid || true)"
	cur_main_key_5g="$(uci -q get wireless.default_radio1.key || uci -q get wireless.@wifi-iface[1].key || true)"
	[ -n "$cur_main_ssid_5g" ] || cur_main_ssid_5g="$cur_main_ssid"
	[ -n "$cur_main_key_5g" ] || cur_main_key_5g="$cur_main_key"
	detected_wifi_mode="unified"
	if [ "$cur_main_ssid" != "$cur_main_ssid_5g" ]; then
		detected_wifi_mode="split"
	fi
	cur_wifi_mode="$(ez_get wifi_mode "$detected_wifi_mode")"

	cur_guest_ssid="$(uci -q get wireless.guest_radio0.ssid || printf 'ARK Router Visitantes')"
	cur_guest_key="$(uci -q get wireless.guest_radio0.key || true)"
	cur_country="$(ez_default_country)"

	# SYS-10: Hidratar defaults a partir do UCI vivo para evitar destruir Dual-WAN/Guest/SQM/IPv6 ao reaplicar
	cur_wan2_port="$(uci -q get network.wan2.device || uci -q get network.wan2.ifname || printf 'lan1')"
	cur_wan2_port="${cur_wan2_port%%.*}"
	[ -n "$cur_wan2_port" ] || cur_wan2_port="lan1"
	if [ -n "$(uci -q get network.wan2 2>/dev/null)" ] && [ "$(uci -q get network.wan2.proto 2>/dev/null || echo none)" != "none" ] && [ "$(uci -q get network.wan2.auto 2>/dev/null || echo 1)" != "0" ] && [ "$(uci -q get network.wan2.disabled 2>/dev/null || echo 0)" != "1" ]; then
		cur_wan2_en=1
	fi
	if [ -n "$(uci -q get network.guest 2>/dev/null)" ] && { [ "$(uci -q get wireless.guest_radio0.disabled 2>/dev/null || echo 1)" = "0" ] || [ "$(uci -q get wireless.guest_radio1.disabled 2>/dev/null || echo 1)" = "0" ]; }; then
		cur_guest_en=1
	fi
	if [ "$(uci -q get sqm.wan1.enabled 2>/dev/null || echo 0)" = "1" ] || [ "$(uci -q get sqm.wan2.enabled 2>/dev/null || echo 0)" = "1" ]; then
		cur_sqm_en=1
	fi
	cur_sqm_w1_ul="$(uci -q get sqm.wan1.upload 2>/dev/null || true)"
	cur_sqm_w1_dl="$(uci -q get sqm.wan1.download 2>/dev/null || true)"
	cur_sqm_w2_ul="$(uci -q get sqm.wan2.upload 2>/dev/null || true)"
	cur_sqm_w2_dl="$(uci -q get sqm.wan2.download 2>/dev/null || true)"
	[ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)" = "ipv4_only" ] && cur_disable_v6=1

	cur_wan_online=false
	if [ -n "$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null)" ] || \
	   [ -n "$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-address"][0].address' 2>/dev/null)" ] || \
	   [ -d /sys/class/net/pppoe-wan ]; then
		cur_wan_online=true
	fi

	printf '{"state":"%s","applied_step":%s,"last_step":"%s","backup":"%s","profile":"%s","router_name":"%s","country":"%s","wifi_mode":"%s","main_ssid":"%s","main_key":"%s","main_ssid_5g":"%s","main_key_5g":"%s","guest_enabled":%s,"guest_ssid":"%s","guest_key":"%s","guest_limit_enabled":%s,"guest_download_kbps":"%s","guest_upload_kbps":"%s","wan1_online":%s,"wan1_proto":"%s","wan1_media":"%s","wan1_peeraddr":"%s","wan1_tunlink":"%s","wan1_username":"%s","wan1_password":"%s","wan1_ipaddr":"%s","wan1_netmask":"%s","wan1_gateway":"%s","wan1_dns":"%s","wan1_macaddr":"%s","wan1_modem_ip":"%s","wan_mode":"%s","wan2_enabled":%s,"wan2_port":"%s","wan2_proto":"%s","wan2_media":"%s","wan2_peeraddr":"%s","wan2_tunlink":"%s","wan2_username":"%s","wan2_password":"%s","wan2_ipaddr":"%s","wan2_netmask":"%s","wan2_gateway":"%s","wan2_dns":"%s","wan2_macaddr":"%s","wan2_modem_ip":"%s","sqm_enabled":%s,"sqm_strategy":"%s","sqm_wan_upload":"%s","sqm_wan_download":"%s","sqm_wan2_upload":"%s","sqm_wan2_download":"%s","dns_mode":"%s","dns_servers":"%s","disable_ipv6":%s,"disable_wps":%s,"install_modules":"%s"}\n' \
		"$(json_escape "$(ez_get state draft)")" \
		"$(ez_get applied_step 0)" \
		"$(json_escape "$(ez_get last_step '')")" \
		"$(json_escape "$(ez_get backup '')")" \
		"$(json_escape "$(ez_get profile event)")" \
		"$(json_escape "$(ez_get router_name 'ARK Router')")" \
		"$(json_escape "$(ez_get country "$cur_country")")" \
		"$(json_escape "$cur_wifi_mode")" \
		"$(json_escape "$(ez_get main_ssid "$cur_main_ssid")")" \
		"$(json_escape "$(ez_get main_key "$cur_main_key")")" \
		"$(json_escape "$(ez_get main_ssid_5g "$cur_main_ssid_5g")")" \
		"$(json_escape "$(ez_get main_key_5g "$cur_main_key_5g")")" \
		"$(json_bool_value "$(ez_get guest_enabled "$cur_guest_en")")" \
		"$(json_escape "$(ez_get guest_ssid "$cur_guest_ssid")")" \
		"$(json_escape "$(ez_get guest_key "$cur_guest_key")")" \
		"$(json_bool_value "$(ez_get guest_limit_enabled 1)")" \
		"$(json_escape "$(ez_get guest_download_kbps 0)")" \
		"$(json_escape "$(ez_get guest_upload_kbps 1500)")" \
		"$cur_wan_online" \
		"$(json_escape "$(ez_get wan1_proto "$cur_wan_proto")")" \
		"$(json_escape "$(ez_get wan1_media "$cur_wan_media")")" \
		"$(json_escape "$(ez_get wan1_peeraddr "$cur_wan_peeraddr")")" \
		"$(json_escape "$(ez_get wan1_tunlink "$cur_wan_tunlink")")" \
		"$(json_escape "$(ez_get wan1_username "$cur_wan_user")")" \
		"$(json_escape "$(ez_get wan1_password "$cur_wan_pass")")" \
		"$(json_escape "$(ez_get wan1_ipaddr "$cur_wan_ip")")" \
		"$(json_escape "$(ez_get wan1_netmask "$cur_wan_mask")")" \
		"$(json_escape "$(ez_get wan1_gateway "$cur_wan_gw")")" \
		"$(json_escape "$(ez_get wan1_dns "$cur_wan_dns")")" \
		"$(json_escape "$(ez_get wan1_macaddr "$cur_wan_mac")")" \
		"$(json_escape "$(ez_get wan1_modem_ip "$cur_wan_modem")")" \
		"$(json_escape "$(ez_get wan_mode failover)")" \
		"$(json_bool_value "$(ez_get wan2_enabled "$cur_wan2_en")")" \
		"$(json_escape "$(ez_get wan2_port "$cur_wan2_port")")" \
		"$(json_escape "$(ez_get wan2_proto "$cur_wan2_proto")")" \
		"$(json_escape "$(ez_get wan2_media "$cur_wan2_media")")" \
		"$(json_escape "$(ez_get wan2_peeraddr "$cur_wan2_peeraddr")")" \
		"$(json_escape "$(ez_get wan2_tunlink "$cur_wan2_tunlink")")" \
		"$(json_escape "$(ez_get wan2_username "$cur_wan2_user")")" \
		"$(json_escape "$(ez_get wan2_password "$cur_wan2_pass")")" \
		"$(json_escape "$(ez_get wan2_ipaddr "$cur_wan2_ip")")" \
		"$(json_escape "$(ez_get wan2_netmask "$cur_wan2_mask")")" \
		"$(json_escape "$(ez_get wan2_gateway "$cur_wan2_gw")")" \
		"$(json_escape "$(ez_get wan2_dns "$cur_wan2_dns")")" \
		"$(json_escape "$(ez_get wan2_macaddr "$cur_wan2_mac")")" \
		"$(json_escape "$(ez_get wan2_modem_ip "$cur_wan2_modem")")" \
		"$(json_bool_value "$(ez_get sqm_enabled "$cur_sqm_en")")" \
		"$(json_escape "$(ez_get sqm_strategy manual)")" \
		"$(json_escape "$(ez_get sqm_wan_upload "$cur_sqm_w1_ul")")" \
		"$(json_escape "$(ez_get sqm_wan_download "$cur_sqm_w1_dl")")" \
		"$(json_escape "$(ez_get sqm_wan2_upload "$cur_sqm_w2_ul")")" \
		"$(json_escape "$(ez_get sqm_wan2_download "$cur_sqm_w2_dl")")" \
		"$(json_escape "$(ez_get dns_mode recommended)")" \
		"$(json_escape "$(ez_get dns_servers '1.1.1.1 1.0.0.1 8.8.8.8')")" \
		"$(json_bool_value "$(ez_get disable_ipv6 "$cur_disable_v6")")" \
		"$(json_bool_value "$(ez_get disable_wps 1)")" \
		"$(json_escape "$(ez_get install_modules 'sqm mwan3 nlbwmon')")"
}

ez_resolve_qca_ap_section() {
	local target_dev="$1" target_net="$2" fallback="$3" sec s_dev s_mode s_net
	for sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		s_dev="$(uci -q get "wireless.$sec.device" 2>/dev/null || true)"
		[ "$s_dev" = "$target_dev" ] || continue
		s_mode="$(uci -q get "wireless.$sec.mode" 2>/dev/null || echo ap)"
		[ "$s_mode" = "ap" ] || continue
		s_net="$(uci -q get "wireless.$sec.network" 2>/dev/null || echo lan)"
		if [ "$target_net" = "guest" ]; then
			[ "$s_net" = "guest" ] && { printf '%s' "$sec"; return 0; }
		else
			[ "$s_net" != "guest" ] && { printf '%s' "$sec"; return 0; }
		fi
	done
	printf '%s' "$fallback"
}

ez_apply_wifi_iface() {
	local section="$1" device="$2" network="$3" ssid="$4" key="$5" disabled="$6" cur_enc="" cur_key="" band=""
	uci -q get "wireless.$section" >/dev/null 2>&1 || uci -q set "wireless.$section=wifi-iface"
	uci -q set "wireless.$section.device=$device"
	uci -q set "wireless.$section.mode=ap"
	uci -q set "wireless.$section.network=$network"
	uci -q set "wireless.$section.ssid=$ssid"
	band="$(uci -q get "wireless.$device.band" 2>/dev/null || true)"
	cur_enc="$(uci -q get "wireless.$section.encryption" 2>/dev/null || true)"
	cur_key="$(uci -q get "wireless.$section.key" 2>/dev/null || true)"
	# L5A-P0-213: Preservar WPA3 (sae/sae-mixed) e exigir SAE/OWE em 6 GHz; nunca criar AP psk2 sem senha
	if [ "$band" = "6g" ]; then
		case "$cur_enc" in
			sae|sae-*|owe) ;;
			*)
				if [ -n "$key" ] || [ -n "$cur_key" ]; then
					uci -q set "wireless.$section.encryption=sae"
					uci -q set "wireless.$section.ieee80211w=2"
				else
					uci -q set "wireless.$section.encryption=owe"
				fi
				;;
		esac
	else
		case "$cur_enc" in
			sae*|psk2*|wpa*|ccmp*)
				if [ -z "$key" ] && [ -z "$cur_key" ] && [ "$disabled" != "1" ]; then
					uci -q set "wireless.$section.encryption=none"
				fi
				;;
			*)
				if [ -n "$key" ] || [ -n "$cur_key" ]; then
					uci -q set "wireless.$section.encryption=psk2"
				else
					uci -q set "wireless.$section.encryption=none"
				fi
				;;
		esac
	fi
	if [ -n "$key" ]; then
		uci -q set "wireless.$section.key=$key"
	elif [ -z "$cur_key" ]; then
		uci -q delete "wireless.$section.key" 2>/dev/null || true
	fi
	uci -q set "wireless.$section.disabled=$disabled"
}

ez_is_legacy_network_schema() {
	local rel_file="${ARK_ROOT:-}/etc/openwrt_release" owrt_ver=""
	if [ -r "$rel_file" ]; then
		owrt_ver="$(sed -n "s/^DISTRIB_RELEASE=['\"]\([^'\"]*\)['\"].*/\1/p" "$rel_file" 2>/dev/null | head -n 1)"
		case "$owrt_ver" in
			18.*|19.*) return 0 ;;
			2[1-9].*|[3-9][0-9].*|SNAPSHOT*) return 1 ;;
		esac
	fi
	if uci -q show network 2>/dev/null | grep -q '=device$'; then
		return 1
	fi
	if [ "$(uci -q get network.lan.type 2>/dev/null || true)" = "bridge" ] && [ -z "$(uci -q get network.lan.device 2>/dev/null || true)" ]; then
		return 0
	fi
	return 1
}

ez_apply_guest_network() {
	local enabled guest_ip lan_ip lan_prefix guest_prefix
	enabled="$1"
	if [ "$enabled" = 1 ]; then
		guest_ip="${2:-192.168.20.1}"
		lan_ip="$(uci -q get network.lan.ipaddr 2>/dev/null || true)"
		lan_ip="${lan_ip%%/*}"
		if valid_ipv4 "$lan_ip" && valid_ipv4 "$guest_ip"; then
			lan_prefix="$(ipv4_prefix24 "$lan_ip")"
			guest_prefix="$(ipv4_prefix24 "$guest_ip")"
			if [ -n "$lan_prefix" ] && [ "$lan_prefix" = "$guest_prefix" ]; then
				if [ "$guest_prefix" = "192.168.20" ]; then
					guest_ip="192.168.21.1"
				else
					guest_ip="192.168.20.1"
				fi
			fi
		fi

		uci -q set network.guest=interface
		if ez_is_legacy_network_schema; then
			uci -q delete network.br_guest 2>/dev/null || true
			uci -q delete network.guest.device 2>/dev/null || true
			uci -q set network.guest.type='bridge'
			uci -q set network.guest.bridge_empty='1'
		else
			uci -q delete network.guest.type 2>/dev/null || true
			uci -q delete network.guest.ifname 2>/dev/null || true
			uci -q delete network.guest.bridge_empty 2>/dev/null || true
			uci -q set network.br_guest=device
			uci -q set network.br_guest.name='br-guest'
			uci -q set network.br_guest.type='bridge'
			uci -q set network.br_guest.bridge_empty='1'
			uci -q set network.guest.device='br-guest'
		fi
		uci -q set network.guest.disabled='0'
		uci -q set network.guest.proto=static
		uci -q set "network.guest.ipaddr=$guest_ip"
		uci -q set network.guest.netmask=255.255.255.0
		uci -q set dhcp.guest=dhcp
		uci -q set dhcp.guest.interface=guest
		uci -q set dhcp.guest.start=100
		uci -q set dhcp.guest.limit=150
		uci -q set dhcp.guest.leasetime=12h
		uci -q set dhcp.guest.dhcpv4=server
		uci -q delete dhcp.guest.ignore 2>/dev/null || true
		uci -q set firewall.guest=zone
		uci -q set firewall.guest.name=guest
		uci -q set firewall.guest.network=guest
		uci -q set firewall.guest.input=REJECT
		uci -q set firewall.guest.output=ACCEPT
		uci -q set firewall.guest.forward=REJECT
		uci -q delete firewall.guest.masq 2>/dev/null || true
		uci -q set firewall.guest_forwarding=forwarding
		uci -q set firewall.guest_forwarding.src=guest
		uci -q set firewall.guest_forwarding.dest=wan
		uci -q set firewall.guest_dhcp=rule
		uci -q set firewall.guest_dhcp.name='Allow-Guest-DHCP'
		uci -q set firewall.guest_dhcp.src=guest
		uci -q set firewall.guest_dhcp.proto=udp
		uci -q set firewall.guest_dhcp.src_port=68
		uci -q set firewall.guest_dhcp.dest_port=67
		uci -q set firewall.guest_dhcp.target=ACCEPT
		uci -q set firewall.guest_dns=rule
		uci -q set firewall.guest_dns.name='Allow-Guest-DNS'
		uci -q set firewall.guest_dns.src=guest
		uci -q set firewall.guest_dns.proto='tcp udp'
		uci -q set firewall.guest_dns.dest_port=53
		uci -q set firewall.guest_dns.target=ACCEPT
	else
		uci -q set network.guest=interface
		uci -q set network.guest.disabled='1'
		uci -q set dhcp.guest=dhcp
		uci -q set dhcp.guest.interface='guest'
		uci -q set dhcp.guest.ignore='1'
	fi
}

ez_apply_guest_limit() {
	local enabled upload download
	ensure_qos_equipe
	enabled="$1"; upload="${2:-0}"; download="${3:-0}"
	if [ "$enabled" = 1 ]; then
		valid_uint_range "$upload" 0 100000000 || return 1
		valid_uint_range "$download" 0 100000000 || return 1
		uci -q set qos_equipe.guest=guest_limit
		uci -q set qos_equipe.guest.enabled=1
		uci -q set "qos_equipe.guest.upload_kbps=$upload"
		uci -q set "qos_equipe.guest.download_kbps=$download"
	else
		uci -q set qos_equipe.guest=guest_limit
		uci -q set qos_equipe.guest.enabled=0
	fi
}

ez_resolve_wan_netdev() {
	local iface="$1" proto="" dev=""
	proto="$(uci -q get "network.$iface.proto" 2>/dev/null || true)"
	if [ "$proto" = "pppoe" ]; then
		printf 'pppoe-%s' "$iface"
		return 0
	fi
	if command -v sqm_device_for_network >/dev/null 2>&1; then
		dev="$(sqm_device_for_network "$iface" 2>/dev/null || true)"
	fi
	if [ -z "$dev" ] || [ "$dev" = "$iface" ]; then
		dev="$(uci -q get "network.$iface.device" 2>/dev/null || uci -q get "network.$iface.ifname" 2>/dev/null || true)"
	fi
	case "$dev" in
		@*) dev="$(uci -q get "network.${dev#@}.device" 2>/dev/null || uci -q get "network.${dev#@}.ifname" 2>/dev/null || printf '%s' "$dev")" ;;
	esac
	if [ -z "$dev" ] || [ "$dev" = "$iface" ]; then
		dev="$(ubus call "network.interface.$iface" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
	fi
	if [ -z "$dev" ] || [ "$dev" = "$iface" ]; then
		dev="$(ubus call "network.interface.$iface" status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null || true)"
	fi
	if [ -z "$dev" ] && [ "$iface" = "wan2" ]; then
		dev="$(ez_get wan2_port lan1)"
	fi
	[ -n "$dev" ] || dev="$iface"
	printf '%s' "$dev"
}

feature_json() {
	local key enabled concealed tmp_avail min_kb installable cli runtime present luci state prepared
	local mode saved autostart desired bonding_mode runtime_mode tunnel_ip settings_out settings_mode adapters_json settings_json last_autostart
	local account_logged account_licensed account_masked user_out account_email account_bytes reason arch installed_zt active_zt autostart_zt zt_auto
	local node netid nstatus lan_cidr installed_wg active_wg autostart_wg listen_port wg_ip pubkey peers_count peers_active
	local now hs diff wan_ip custom_endpoint endpoint client_configured client_active client_endpoint client_online client_hs now_c
	local diff_c
	key="$1" package="$2" installable="$3" reason="$4"
	if [ "$key" = ark ]; then
		feature_active ark; enabled=$?
		hidden ark; concealed=$?
		printf '"ark":{"installed":true,"active":%s,"hidden":%s,"installable":true,"package":"luci-theme-ark"}' \
			"$(bool $((enabled == 0)))" "$(bool $((concealed == 0)))"
		return 0
	fi
	if [ "$key" = zram ]; then
		local mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 262144)"
		local mem_total_mb=$((mem_total_kb / 1024))
		local cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
		[ "$cpu_cores" -ge 1 ] 2>/dev/null || cpu_cores=1
		local cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
		local is_low_end_mips=0
		case "$cpu_arch" in
			mips*) [ "$cpu_cores" -le 1 ] && is_low_end_mips=1 ;;
		esac
		local is_high_ram=0
		[ "$mem_total_mb" -ge 512 ] && is_high_ram=1
		local is_low_ram=0
		[ "$mem_total_mb" -le 256 ] && is_low_ram=1
		local supported=0
		if [ -b /dev/zram0 ] || [ -d /sys/module/zram ] || [ -f "/lib/modules/$(uname -r 2>/dev/null)/zram.ko" ] || apk list -I 2>/dev/null | grep -q kmod-zram || opkg list-installed 2>/dev/null | grep -q kmod-zram; then
			supported=1
		fi
		local active=0
		local zram_size_mb=0
		local zram_used_mb=0
		if grep -q zram /proc/swaps 2>/dev/null; then
			active=1
			local swap_line="$(grep zram /proc/swaps 2>/dev/null | head -n 1)"
			local swap_size_kb="$(echo "$swap_line" | awk '{print $3}')"
			local swap_used_kb="$(echo "$swap_line" | awk '{print $4}')"
			[ -n "$swap_size_kb" ] && zram_size_mb=$((swap_size_kb / 1024))
			[ -n "$swap_used_kb" ] && zram_used_mb=$((swap_used_kb / 1024))
		fi
		local recommendation="recommended"
		if [ "$is_high_ram" = 1 ]; then
			recommendation="unnecessary"
		elif [ "$is_low_end_mips" = 1 ]; then
			recommendation="caution_weak_cpu"
		fi
		local swappiness="$(sysctl -n vm.swappiness 2>/dev/null || echo 60)"
		local u_dis=0 u_rem=0
		[ "$(uci -q get equipe_dashboard.zram.user_disabled 2>/dev/null)" = "1" ] && u_dis=1
		[ "$(uci -q get equipe_dashboard.zram.user_removed 2>/dev/null)" = "1" ] && u_rem=1
		[ "$u_rem" = 1 ] && { supported=0; active=0; }
		[ "$u_dis" = 1 ] && active=0
		hidden zram; concealed=$?
		printf '"zram":{"installed":%s,"active":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"package":"kmod-zram","mem_total_mb":%d,"cpu_cores":%d,"is_low_end_mips":%s,"is_high_ram":%s,"is_low_ram":%s,"recommendation":"%s","zram_size_mb":%d,"zram_used_mb":%d,"swappiness":%d}' \
			"$(bool $((supported == 1)))" "$(bool $((active == 1)))" "$(bool $((concealed == 0)))" "$(bool $((u_dis == 1)))" "$(bool $((u_rem == 1)))" "$(bool $((supported == 1 || u_rem == 1)))" \
			"$mem_total_mb" "$cpu_cores" "$(bool $((is_low_end_mips == 1)))" "$(bool $((is_high_ram == 1)))" "$(bool $((is_low_ram == 1)))" \
			"$recommendation" "$zram_size_mb" "$zram_used_mb" "$swappiness"
		return 0
	fi
	if [ "$key" = adblock ]; then
		printf '"adblock":'
		adblock_status_json | tr -d '\n'
		return 0
	fi
	if [ "$key" = speedtest ]; then
		if [ -x "${ARK_ROOT:-}/usr/bin/speedtest-go" ] || { [ -z "${ARK_ROOT:-}" ] && command -v speedtest-go >/dev/null 2>&1; }; then
			printf '"speedtest":{"installed":true,"active":true,"hidden":false,"installable":true,"package":"speedtest-go","temporary":false,'
			speedtest_storage_json
			printf '}'
			return 0
		elif [ -x "${ARK_ROOT:-}/tmp/ark-speedtest/speedtest-go" ]; then
			printf '"speedtest":{"installed":true,"active":true,"hidden":false,"installable":true,"package":"speedtest-go","temporary":true,'
			speedtest_storage_json
			printf '}'
			return 0
		else
			tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"; [ -n "$tmp_avail" ] || tmp_avail=0
			min_kb="${ARK_SPEEDTEST_RAM_MIN_KB:-25600}"
			installable=true; [ "$tmp_avail" -lt "$min_kb" ] && installable=false
			printf '"speedtest":{"installed":false,"active":false,"hidden":false,"installable":%s,"package":"speedtest-go","temporary":true,' "$installable"
			speedtest_storage_json
			printf '}'
			return 0
		fi
	fi
	if [ "$key" = speedify ]; then
		supported=false; speedify_supported && supported=true
		cli="$(speedify_cli_path)"
		runtime=false; speedify_runtime_running && runtime=true
		present=false; ([ -n "$cli" ] || installed speedify) && present=true
		luci=false; installed luci-app-speedify && luci=true
		active=false; state="$(speedify_state_value)"; case "$state" in CONNECTED|CONNECTING) active=true ;; esac
		[ "$(uci -q get equipe_dashboard.speedify.user_removed 2>/dev/null)" = "1" ] && { present=false; active=false; runtime=false; }
		[ "$(uci -q get equipe_dashboard.speedify.user_disabled 2>/dev/null)" = "1" ] && { active=false; runtime=false; }
		prepared="$(uci -q get equipe_dashboard.speedify.prepared || printf 0)"
		mode="$(speedify_detected_install_mode 2>/dev/null || true)"
		if [ -z "$mode" ] || [ "$mode" = auto ]; then
			mode="$(uci -q get equipe_dashboard.speedify.install_mode || printf auto)"
		fi
		saved="$(uci -q get equipe_dashboard.speedify.saved_config || printf 0)"
		autostart="$(uci -q get equipe_dashboard.speedify.autostart || printf 0)"
		desired="$(uci -q get equipe_dashboard.speedify.desired_state || printf manual)"
		bonding_mode="$(uci -q get equipe_dashboard.speedify.bonding_mode || printf speed)"
		runtime_mode="$bonding_mode"
		tunnel_ip="$(ip -4 addr show connectify0 2>/dev/null | awk '/inet /{print $2; exit}' | cut -d/ -f1)"
		settings_out=''
		if $runtime && [ -n "$cli" ]; then
			settings_out="$("$cli" -s show settings 2>/dev/null || true)"
			settings_mode="$(printf '%s' "$settings_out" | jsonfilter -e '@.bondingMode' 2>/dev/null || true)"
			[ -n "$settings_mode" ] && runtime_mode="$settings_mode"
		fi
		adapters_json='[]'; settings_json='{}'
		$runtime && [ -n "$cli" ] && adapters_json="$("$cli" -s show adapters 2>/dev/null || printf '[]')"
		[ -n "$settings_out" ] && settings_json="$settings_out"
		if command -v speedify_sanitize_json_array >/dev/null 2>&1; then
			adapters_json="$(speedify_sanitize_json_array "$adapters_json")"
		fi
		if command -v speedify_sanitize_json_object >/dev/null 2>&1; then
			settings_json="$(speedify_sanitize_json_object "$settings_json")"
		fi
		last_autostart="$(cat "${ARK_ROOT:-}/tmp/ark-speedify-autostart.status" 2>/dev/null || true)"
		account_logged=false; account_licensed=false; account_masked=''
		if $runtime && [ -n "$cli" ]; then
			user_out="$("$cli" show user 2>/dev/null || true)"
			account_email="$(printf '%s' "$user_out" | jsonfilter -e '@.email' 2>/dev/null || true)"
			account_bytes="$(printf '%s' "$user_out" | jsonfilter -e '@.bytesAvailable' 2>/dev/null || true)"
			[ -n "$account_email" ] && { account_logged=true; account_masked="$(speedify_mask_email "$account_email")"; }
			[ "$account_bytes" = -1 ] && account_licensed=true
		fi
		hidden "$key"; concealed=$?
		reason=''
		if ark_is_satellite_or_ap || ark_is_hub_mode; then
			supported=false
			reason="${4:-Exclusivo do Roteador Mestre. O agrupamento de links de operadora deve ser executado no Gateway.}"
		elif ! $supported; then
			case "$(uname -m 2>/dev/null)" in
				aarch64|x86_64)
					reason='Memoria RAM insuficiente. Requer no minimo 160 MB de RAM para carregar em memoria.'
					;;
				*)
					arch="$(uname -m 2>/dev/null || printf 'desconhecida')"
					reason="Incompativel: Speedify requer arquitetura 64-bit (ARM64/x86_64). Este hardware possui arquitetura ${arch} (32-bit)."
					;;
			esac
		elif [ -n "$4" ]; then
			reason="$4"
			supported="$3"
		fi
		local sp_dis=0 sp_rem=0
		[ "$(uci -q get equipe_dashboard.speedify.user_disabled 2>/dev/null)" = "1" ] && sp_dis=1
		[ "$(uci -q get equipe_dashboard.speedify.user_removed 2>/dev/null)" = "1" ] && sp_rem=1
		printf '"speedify":{"installed":%s,"active":%s,"runtime_running":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"reason":"%s","package":"Runtime Speedify opcional: interno, externo ou RAM","luci":%s,"state":"%s","supported":%s,"prepared":%s,"install_mode":"%s","saved_config":%s,"autostart":%s,"desired_state":"%s","bonding_mode":"%s","runtime_mode":"%s","tunnel_ip":"%s","last_autostart":"%s","account_logged_in":%s,"account_licensed":%s,"account_email_masked":"%s","adapters":%s,"settings":%s,' \
			"$present" "$active" "$runtime" "$(bool $((concealed == 0)))" "$(bool $((sp_dis == 1)))" "$(bool $((sp_rem == 1)))" "$supported" "$(json_escape "$reason")" "$luci" "$(json_escape "$state")" "$supported" "$(bool "$prepared")" "$(json_escape "$mode")" "$(bool "$saved")" "$(bool "$autostart")" "$(json_escape "$desired")" "$(json_escape "$bonding_mode")" "$(json_escape "$runtime_mode")" "$(json_escape "$tunnel_ip")" "$(json_escape "$last_autostart")" "$account_logged" "$account_licensed" "$(json_escape "$account_masked")" "$adapters_json" "$settings_json"
		speedify_storage_json
		printf '}'
		return 0
	fi
	if [ "$key" = zerotier ]; then
		hidden "$key"; concealed=$?
		installed_zt=false; ([ -x /usr/sbin/zerotier-one ] || command -v zerotier-cli >/dev/null 2>&1 || installed zerotier) && installed_zt=true
		active_zt=false
		if [ -z "${ARK_ROOT:-}" ]; then
			pidof zerotier-one >/dev/null 2>&1 && active_zt=true
		else
			(pidof zerotier-one >/dev/null 2>&1 || [ "$(uci -q get zerotier.global.enabled 2>/dev/null)" = "1" ]) && active_zt=true
		fi
		local zt_dis=0 zt_rem=0
		[ "$(uci -q get equipe_dashboard.zerotier.user_removed 2>/dev/null)" = "1" ] && { zt_rem=1; installed_zt=false; active_zt=false; }
		[ "$(uci -q get equipe_dashboard.zerotier.user_disabled 2>/dev/null)" = "1" ] && { zt_dis=1; active_zt=false; }
		autostart_zt=false
		zt_auto="$(uci -q get equipe_dashboard.zerotier.autostart || true)"
		if [ "$zt_auto" = "1" ]; then
			autostart_zt=true
		elif [ "$zt_auto" = "0" ]; then
			autostart_zt=false
		elif [ -x /etc/init.d/zerotier ] && /etc/init.d/zerotier enabled >/dev/null 2>&1; then
			autostart_zt=true
		fi
		state='{}'
		if $active_zt; then
			state="$(zerotier_status_json 2>/dev/null || printf '{}')"
		fi
		node="$(printf '%s' "$state" | jsonfilter -e '@.node_id' 2>/dev/null || true)"
		netid="$(printf '%s' "$state" | jsonfilter -e '@.network_id' 2>/dev/null || true)"
		nstatus="$(printf '%s' "$state" | jsonfilter -e '@.network_status' 2>/dev/null || true)"
		ip="$(printf '%s' "$state" | jsonfilter -e '@.ip' 2>/dev/null || true)"
		lan_cidr="$(printf '%s' "$state" | jsonfilter -e '@.lan_cidr' 2>/dev/null || ark_vpn_lan_cidr 2>/dev/null || true)"
		printf '"zerotier":{"installed":%s,"active":%s,"autostart":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"reason":"%s","package":"zerotier","node_id":"%s","network_id":"%s","network_status":"%s","ip":"%s","lan_cidr":"%s"}' \
			"$installed_zt" "$active_zt" "$autostart_zt" "$(bool $((concealed == 0)))" "$(bool $((zt_dis == 1)))" "$(bool $((zt_rem == 1)))" "$installable" "$(json_escape "$reason")" "$(json_escape "${node:-—}")" "$(json_escape "$netid")" "$(json_escape "${nstatus:-—}")" "$(json_escape "${ip:-—}")" "$(json_escape "$lan_cidr")"
		return 0
	fi
	if [ "$key" = wireguard ]; then
		hidden "$key"; concealed=$?
		installed_wg=false; ([ -x /usr/bin/wg ] || [ -f /lib/netifd/proto/wireguard.sh ] || installed wireguard) && installed_wg=true
		local server_active_wg=false
		([ -d /sys/class/net/wg0 ] || [ -d "${ARK_ROOT}/sys/class/net/wg0" ]) && server_active_wg=true
		client_active=false
		([ -d /sys/class/net/wgclient ] || [ -d "${ARK_ROOT}/sys/class/net/wgclient" ]) && client_active=true
		active_wg=false
		if [ "$server_active_wg" = true ] || [ "$client_active" = true ]; then active_wg=true; fi
		local wg_dis=0 wg_rem=0
		[ "$(uci -q get equipe_dashboard.wireguard.user_removed 2>/dev/null)" = "1" ] && { wg_rem=1; installed_wg=false; active_wg=false; server_active_wg=false; client_active=false; }
		[ "$(uci -q get equipe_dashboard.wireguard.user_disabled 2>/dev/null)" = "1" ] && { wg_dis=1; active_wg=false; server_active_wg=false; client_active=false; }
		autostart_wg=false; ([ "$(uci -q get network.wg0.auto)" != "0" ] || [ "$(uci -q get network.wgclient.auto)" != "0" ]) && autostart_wg=true
		listen_port="$(uci -q get network.wg0.listen_port || printf '51820')"
		wg_ip="$(uci -q get network.wg0.addresses 2>/dev/null || uci -q get network.wg0.ipaddr 2>/dev/null || printf '10.14.0.1/24')"
		pubkey=""
		peers_count=0
		peers_active=0
		if command -v wg >/dev/null 2>&1 && [ -d /sys/class/net/wg0 ]; then
			pubkey="$(wg show wg0 public-key 2>/dev/null || true)"
			peers_count="$(wg show wg0 peers 2>/dev/null | wc -l)"
			now="$(date +%s)"
			for hs in $(wg show wg0 latest-handshakes 2>/dev/null | awk '{print $2}'); do
				if [ -n "$hs" ] && [ "$hs" -gt 0 ]; then
					diff=$((now - hs))
					[ "$diff" -le 180 ] && peers_active=$((peers_active + 1))
				fi
			done
		else
			[ -f /etc/wireguard/server_public.key ] && pubkey="$(cat /etc/wireguard/server_public.key 2>/dev/null || true)"
			peers_count="$(uci -q show network 2>/dev/null | grep -c '=wireguard_wg0$' || true)"
		fi
		[ -n "$peers_count" ] || peers_count=0
		[ -n "$peers_active" ] || peers_active=0
		wan_ip="$(ubus call network.interface.wan status 2>/dev/null | jsonfilter -e '@["ipv4-address"][0].address' 2>/dev/null || true)"
		[ -n "$wan_ip" ] || wan_ip="$(uci -q get network.wan.ipaddr 2>/dev/null || true)"
		custom_endpoint="$(uci -q get equipe_dashboard.wireguard.endpoint 2>/dev/null || true)"
		endpoint="${custom_endpoint:-$wan_ip}"

		client_configured=false; ([ "$(uci -q get network.wgclient.proto)" = "wireguard" ] || [ "$(uci -q get network.wgclient.proto)" = "amneziawg" ]) && client_configured=true
		client_endpoint="$(uci -q get network.@wireguard_wgclient[0].endpoint_host 2>/dev/null || uci -q get network.@amneziawg_wgclient[0].endpoint_host 2>/dev/null || true)"
		client_online=false
		if [ "$client_active" = true ]; then
			wg_bin="wg"; [ -x /usr/bin/awg ] && wg_bin="awg"
			if command -v "$wg_bin" >/dev/null 2>&1; then
				client_hs="$("$wg_bin" show wgclient latest-handshakes 2>/dev/null | awk '{print $2}' || true)"
				if [ -n "$client_hs" ] && [ "$client_hs" -gt 0 ]; then
					now_c="$(date +%s)"
					diff_c=$((now_c - client_hs))
					[ "$diff_c" -le 180 ] && client_online=true
				fi
			fi
		fi

		printf '"wireguard":{"installed":%s,"active":%s,"server_active":%s,"autostart":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s,"reason":"%s","package":"wireguard-tools","ip":"%s","listen_port":"%s","public_key":"%s","endpoint":"%s","peers_count":%d,"peers_active":%d,"client_configured":%s,"client_active":%s,"client_online":%s,"client_endpoint":"%s"}' \
			"$installed_wg" "$active_wg" "$server_active_wg" "$autostart_wg" "$(bool $((concealed == 0)))" "$(bool $((wg_dis == 1)))" "$(bool $((wg_rem == 1)))" "$installable" "$(json_escape "$reason")" "$(json_escape "$wg_ip")" "$(json_escape "$listen_port")" "$(json_escape "$pubkey")" "$(json_escape "$endpoint")" "$peers_count" "$peers_active" \
			"$client_configured" "$client_active" "$client_online" "$(json_escape "$client_endpoint")"
		return 0
	fi
	if [ -n "$package" ]; then installed "$package"; present=$?; else feature_active "$key"; present=$?; fi
	feature_active "$key"; enabled=$?
	hidden "$key"; concealed=$?
	local user_dis=0 user_rem=0
	[ "$(uci -q get "equipe_dashboard.${key}.user_disabled" 2>/dev/null)" = "1" ] && user_dis=1
	[ "$(uci -q get "equipe_dashboard.${key}.user_removed" 2>/dev/null)" = "1" ] && user_rem=1
	printf '"%s":{"installed":%s,"active":%s,"hidden":%s,"user_disabled":%s,"user_removed":%s,"installable":%s' \
		"$key" "$(bool $((present == 0)))" "$(bool $((enabled == 0)))" "$(bool $((concealed == 0)))" "$(bool $((user_dis == 1)))" "$(bool $((user_rem == 1)))" "$installable"
	[ -n "$package" ] && printf ',"package":"%s"' "$package"
	[ -n "$reason" ] && printf ',"reason":"%s"' "$(json_escape "$reason")"
	[ "$key" = irqbalance ] && [ "$has_native_hw_queues" = true ] && printf ',"native_hw":true'
	printf '}'
}

handle_ezsetup() {
	case "$1" in
	ez-setup-status)
		ez_json
		;;
	ez-setup-reset)
		uci -q delete equipe_dashboard.setup
		uci commit equipe_dashboard
		echo ok
		;;
	ez-setup-save)
		shift
		ez_luci_lang=""
		uci -q set equipe_dashboard.setup=ezsetup
		uci -q set equipe_dashboard.setup.state=draft
		uci -q set equipe_dashboard.setup.applied_step=0
		for pair in "$@"; do
			key="${pair%%=*}"; value="${pair#*=}"
			case "$key" in
				profile)
					case "$value" in event|home|starlink|dualwan|internet_single|internet_failover|internet_balance|custom) ;; *) echo 'Perfil invalido' >&2; exit 2 ;; esac ;;
				language)
					case "$value" in
						pt-br) ez_luci_lang="pt_br" ;;
						en) ez_luci_lang="en" ;;
						es) ez_luci_lang="es" ;;
						*) echo 'Idioma invalido' >&2; exit 2 ;;
					esac
					uci -q set equipe_dashboard.main=settings
					uci -q set "equipe_dashboard.main.language=$value"
					;;
				router_name)
					valid_plain "$value" 40 && [ -n "$value" ] || { echo 'Nome do roteador invalido' >&2; exit 2; } ;;
				country)
					value="$(printf '%s' "$value" | tr 'a-z' 'A-Z')"; printf '%s' "$value" | grep -Eq '^([A-Z]{2}|00)$' || { echo 'Pais invalido' >&2; exit 2; } ;;
				wifi_mode)
					case "$value" in unified|split) ;; *) echo 'Modo Wi-Fi invalido' >&2; exit 2 ;; esac ;;
				main_ssid|guest_ssid|main_ssid_2g|main_ssid_5g)
					valid_plain "$value" 32 && [ -n "$value" ] || { echo 'SSID invalido' >&2; exit 2; } ;;
				main_key|guest_key|main_key_2g|main_key_5g)
					if [ -n "$value" ]; then
						valid_wifi_password "$value" || { echo 'Senha Wi-Fi invalida (minimo 8 caracteres)' >&2; exit 2; }
					fi ;;
				guest_enabled|guest_limit_enabled|wan2_enabled|sqm_enabled|disable_ipv6|disable_wps|change_admin_password)
					value="$(ez_bool "$value")" ;;
				admin_password)
					[ -z "$value" ] || valid_plain "$value" 64 || { echo 'Senha de administrador invalida' >&2; exit 2; } ;;
				guest_download_kbps|guest_upload_kbps)
					valid_sqm_rate "$value" || { echo 'Limite visitante invalido' >&2; exit 2; } ;;
				wan1_proto)
					case "$value" in dhcp|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa) ;; *) echo 'Protocolo WAN1 invalido' >&2; exit 2 ;; esac ;;
				wan1_media|wan2_media)
					value="$(ez_normalize_media "$value")" ;;
				wan1_peeraddr|wan2_peeraddr)
					if [ -n "$value" ]; then
						valid_ipv6 "$value" || printf '%s' "$value" | grep -Eq '^[a-zA-Z0-9]([a-zA-Z0-9.-]*[a-zA-Z0-9])?$' || { echo "Servidor AFTR de $key invalido" >&2; exit 2; }
					fi ;;
				wan1_tunlink|wan2_tunlink)
					[ -z "$value" ] || printf '%s' "$value" | grep -Eq '^[a-zA-Z0-9_]{1,24}$' || { echo "Interface tunlink de $key invalida" >&2; exit 2; } ;;
				wan1_username)
					valid_plain "$value" 96 || { echo 'Usuario PPPoE invalido' >&2; exit 2; } ;;
				wan1_password)
					valid_plain "$value" 128 || { echo 'Senha PPPoE invalida' >&2; exit 2; } ;;
				wan1_ipaddr|wan1_netmask|wan1_gateway)
					[ -z "$value" ] || valid_ipv4 "$value" || { echo "Parametro $key invalido" >&2; exit 2; } ;;
				wan1_dns)
					val="$(printf '%s' "$value" | tr ',;\t' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
					valid_plain "$val" 120 || { echo 'DNS WAN1 invalido' >&2; exit 2; }
					for server in $val; do valid_ip "$server" || { echo "DNS WAN1 invalido: $server" >&2; exit 2; }; done
					value="$val"
					;;
				wan1_macaddr|wan2_macaddr)
					if [ -n "$value" ]; then
						value="$(printf '%s' "$value" | tr 'A-Z' 'a-z')"
						valid_mac_anycase "$value" || { echo "MAC de $key invalido" >&2; exit 2; }
					fi
					;;
				wan1_modem_ip|wan2_modem_ip)
					[ -z "$value" ] || valid_ipv4 "$value" || { echo "IP do modem de $key invalido" >&2; exit 2; } ;;
				wan2_proto)
					case "$value" in dhcp|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa) ;; *) echo 'Protocolo WAN2 invalido' >&2; exit 2 ;; esac ;;
				wan2_username)
					valid_plain "$value" 96 || { echo 'Usuario PPPoE WAN2 invalido' >&2; exit 2; } ;;
				wan2_password)
					valid_plain "$value" 128 || { echo 'Senha PPPoE WAN2 invalida' >&2; exit 2; } ;;
				wan2_ipaddr|wan2_netmask|wan2_gateway)
					[ -z "$value" ] || valid_ipv4 "$value" || { echo "Parametro $key invalido" >&2; exit 2; } ;;
				wan2_dns)
					val="$(printf '%s' "$value" | tr ',;\t' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
					valid_plain "$val" 120 || { echo 'DNS WAN2 invalido' >&2; exit 2; }
					for server in $val; do valid_ip "$server" || { echo "DNS WAN2 invalido: $server" >&2; exit 2; }; done
					value="$val"
					;;
				wan_mode)
					case "$value" in single|failover|balanced|wan1|wan2) ;; *) echo 'Modo WAN invalido' >&2; exit 2 ;; esac ;;
				wan2_port)
					valid_wan_port "$value" || { echo 'Porta WAN2 invalida' >&2; exit 2; } ;;
				sqm_strategy)
					case "$value" in off|manual|calibrate_later) ;; *) echo 'Estrategia SQM invalida' >&2; exit 2 ;; esac ;;
				sqm_wan_upload|sqm_wan_download|sqm_wan2_upload|sqm_wan2_download)
					[ -z "$value" ] || [ "$value" = "0" ] || valid_uint_range "$value" 100 100000000 || { echo 'Velocidade SQM invalida' >&2; exit 2; } ;;
				dns_mode)
					case "$value" in operator|recommended|custom) ;; *) echo 'Modo DNS invalido' >&2; exit 2 ;; esac ;;
				dns_servers)
					val="$(printf '%s' "$value" | tr ',;	' '  ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//')"
					valid_plain "$val" 120 || { echo 'DNS invalido' >&2; exit 2; }
					for server in $val; do valid_ip "$server" || { echo "DNS invalido: $server" >&2; exit 2; }; done
					value="$val"
					;;
				install_modules)
					valid_plain "$value" 120 || { echo 'Lista de modulos invalida' >&2; exit 2; }
					for module in $value; do feature_package "$module" >/dev/null || { echo "Modulo invalido: $module" >&2; exit 2; }; done ;;
				*) echo "Campo invalido: $key" >&2; exit 2 ;;
			esac
			ez_set "$key" "$value"
		done
		if [ "$(ez_get guest_enabled 0)" = "1" ]; then
			_ez_gk_chk="$(ez_get guest_key '')"
			[ -n "$_ez_gk_chk" ] || _ez_gk_chk="$(uci -q get wireless.guest_radio0.key 2>/dev/null || true)"
			if [ -z "$_ez_gk_chk" ] || ! valid_wifi_password "$_ez_gk_chk"; then
				uci revert equipe_dashboard 2>/dev/null || true
				echo 'Senha da rede visitante obrigatoria (minimo 8 caracteres)' >&2
				exit 2
			fi
		fi
		uci commit equipe_dashboard
		if [ -n "$ez_luci_lang" ]; then
			uci -q set "luci.main.lang=$ez_luci_lang"
			uci commit luci
			rm -f "${ARK_ROOT:-}/tmp/luci-indexcache" 2>/dev/null || true
			rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null || true
			rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		fi
		chmod 600 "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
		ez_json
		;;
	ez-setup-apply)
		if ark_is_satellite_or_ap || ark_is_hub_mode; then
			echo 'Ark - Setup de roteador indisponivel em Modo AP/HUB/Satelite.' >&2
			exit 3
		fi
		state="$(ez_get state draft)"
		[ "$state" != applied ] || { ez_json; exit 0; }
		start="$(ez_get applied_step 0)"
		if [ "$start" -lt 1 ]; then
			backup="$(ez_backup)" || { echo 'Falha ao criar backup de seguranca' >&2; exit 3; }
			ez_progress 1 "backup:$backup"
		fi
		if [ "$(ez_get applied_step 0)" -lt 2 ]; then
			if [ "$(ez_get change_admin_password 0)" = 1 ]; then
				adm_pass="$(ez_get admin_password '')"
				if [ -n "$adm_pass" ]; then
					if ! printf '%s\n%s\n' "$adm_pass" "$adm_pass" | passwd root >/dev/null 2>&1; then
						echo 'Falha ao alterar senha de administrador (root)' >&2
						exit 3
					fi
					# Acer Predator Connect T7 OEM usa usuario UID 0 'Admin' no /etc/passwd: manter sincronizado
					if grep -q '^Admin:' "${ARK_ROOT:-}/etc/passwd" 2>/dev/null; then
						printf '%s\n%s\n' "$adm_pass" "$adm_pass" | passwd Admin >/dev/null 2>&1 || true
					fi
					uci -q delete equipe_dashboard.setup.admin_password
				fi
			fi
			title="$(ez_get router_name 'ARK Router')"; country="$(ez_get country '')"
			uci -q set equipe_dashboard.main=settings
			uci -q set "equipe_dashboard.main.title=$title"
			if [ "$(ez_get disable_wps 1)" = 1 ]; then
				uci -q show wireless 2>/dev/null | sed -n "s/^\(wireless\.[^.]*\)\.wps_pushbutton=.*/\1/p" | while read -r section; do uci -q set "$section.wps_pushbutton=0"; done
				uci -q show wireless 2>/dev/null | sed -n "s/^\(wireless\.[^.]*\)\.wps_label=.*/\1/p" | while read -r section; do uci -q set "$section.wps_label=0"; done
			fi
			fallback_country="$(ez_default_country)"
			for radio in $(wifi_known_radios); do
				cur_rc="$(uci -q get "wireless.$radio.country" 2>/dev/null || true)"
				target_rc="$cur_rc"
				if [ -n "$country" ]; then
					uci -q set "wireless.$radio.country=$country"
					target_rc="$country"
				elif [ -z "$cur_rc" ]; then
					uci -q set "wireless.$radio.country=$fallback_country"
					target_rc="$fallback_country"
				fi
				[ -n "$target_rc" ] && command -v ark_wifi_sync_5g_channels_for_country >/dev/null 2>&1 && ark_wifi_sync_5g_channels_for_country "$radio" "$target_rc" || true
			done
			uci commit equipe_dashboard
			uci commit wireless
			ez_progress 2 identity
		fi
		if [ "$(ez_get applied_step 0)" -lt 3 ]; then
			if [ "$(ez_get disable_ipv6 0)" = 1 ]; then
				disable_ipv6_full
			else
				enable_ipv6_dual_stack
			fi
			dns_mode="$(ez_get dns_mode recommended)"
			_ez_cur_srv="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null || true)"
			_ez_dns_shield=0
			case "$_ez_cur_srv" in
				*127.0.0.1#5335*|*127.0.0.1#5053*|*127.0.0.1#5054*) _ez_dns_shield=1 ;;
			esac
			if [ "$_ez_dns_shield" -eq 1 ]; then
				# Preserva AdGuard Home (#5335) / Dual-DoH (#5053/#5054) ativos no dnsmasq (SYS-10)
				if [ "$dns_mode" = custom ]; then
					servers="$(ez_get dns_servers '1.1.1.1 1.0.0.1 8.8.8.8')"
					uci -q set equipe_perf.settings=performance 2>/dev/null || true
					uci -q set "equipe_perf.settings.dns_servers=$servers" 2>/dev/null || true
					uci commit equipe_perf 2>/dev/null || true
				fi
			elif [ "$dns_mode" = recommended ]; then
				uci -q set dhcp.@dnsmasq[0].noresolv=1
				uci -q delete dhcp.@dnsmasq[0].server
				for server in 1.1.1.1 1.0.0.1 8.8.8.8; do uci -q add_list "dhcp.@dnsmasq[0].server=$server"; done
			elif [ "$dns_mode" != operator ]; then
				servers="$(ez_get dns_servers '1.1.1.1 1.0.0.1 8.8.8.8')"
				uci -q set dhcp.@dnsmasq[0].noresolv=1
				uci -q delete dhcp.@dnsmasq[0].server
				for server in $servers; do uci -q add_list "dhcp.@dnsmasq[0].server=$server"; done
			else
				uci -q delete dhcp.@dnsmasq[0].noresolv
				uci -q delete dhcp.@dnsmasq[0].server
			fi
			uci commit network
			uci commit dhcp
			ez_progress 3 network_basics
		fi
		if [ "$(ez_get applied_step 0)" -lt 4 ]; then
			radio2="$(wifi_radio_2g)"; radio5="$(wifi_radio_5g)"; radio6="$(wifi_radio_6g)"
			if [ -z "$radio2" ] && [ -z "$radio5" ] && [ -z "$radio6" ]; then
				# SYS-09: Hardware cabeado (x86/NanoPi/VM sem radios Wi-Fi): pula Etapa 4 sem abortar WAN/SQM/reloads
				ez_progress 4 wifi_skipped
			else
			main_ssid="$(ez_get main_ssid '')"
			[ -n "$main_ssid" ] || main_ssid="$(uci -q get wireless.default_radio0.ssid || uci -q get wireless.@wifi-iface[0].ssid || printf 'ARK Router')"
			main_key="$(ez_get main_key '')"
			[ -n "$main_key" ] || main_key="$(uci -q get wireless.default_radio0.key || uci -q get wireless.@wifi-iface[0].key || true)"
			guest_ssid="$(ez_get guest_ssid 'ARK Router Visitantes')"
			guest_key="$(ez_get guest_key '')"
			[ -n "$guest_key" ] || guest_key="$(uci -q get wireless.guest_radio0.key || true)"
			mode="$(ez_get wifi_mode unified)"
			if [ -n "$main_key" ]; then
				valid_wifi_password "$main_key" || { echo 'Senha da rede principal invalida (minimo 8 caracteres)' >&2; exit 2; }
			fi
			guest_enabled="$(ez_get guest_enabled 0)"
			if [ "$guest_enabled" = 1 ]; then
				[ -n "$guest_key" ] || { echo 'Senha da rede visitante obrigatoria (minimo 8 caracteres)' >&2; exit 2; }
				valid_wifi_password "$guest_key" || { echo 'Senha da rede visitante invalida (minimo 8 caracteres)' >&2; exit 2; }
			fi
			if [ "$mode" = split ]; then
				main2="$(ez_get main_ssid_2g "$main_ssid")"
				[ -n "$main2" ] || main2="${main_ssid}"
				key2="$(ez_get main_key_2g "$main_key")"
				main5="$(ez_get main_ssid_5g '')"
				[ -n "$main5" ] || main5="${main_ssid}_5G"
				key5="$(ez_get main_key_5g "$main_key")"
				guest2="${guest_ssid}-2G"; guest5="${guest_ssid}-5G"
			else
				main2="$main_ssid"; main5="$main_ssid"; key2="$main_key"; key5="$main_key"
				guest2="$guest_ssid"; guest5="$guest_ssid"
			fi
			[ "$radio5" != "$radio2" ] || radio5=''
			[ "$radio6" != "$radio2" ] && [ "$radio6" != "$radio5" ] || radio6=''
			if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
				# Em QSDK (ex: Predator T7), reutiliza VAPs reais (wifinet0..2 / wifi0_ap..2_ap) em vez de criar
				# default_radio0/1 duplicados (protege contra DNR-05 mlo_mbssid=0 e preserva banda 6 GHz / SAE).
				sec2=""; sec5=""; sec6=""
				[ -n "$radio2" ] && sec2="$(ez_resolve_qca_ap_section "$radio2" lan default_radio0)"
				[ -n "$radio5" ] && sec5="$(ez_resolve_qca_ap_section "$radio5" lan default_radio1)"
				[ -n "$radio6" ] && sec6="$(ez_resolve_qca_ap_section "$radio6" lan default_radio2)"
				[ -n "$radio2" ] && ez_apply_wifi_iface "$sec2" "$radio2" lan "$main2" "${key2:-$main_key}" 0
				[ -n "$radio5" ] && ez_apply_wifi_iface "$sec5" "$radio5" lan "$main5" "${key5:-$main_key}" 0
				if [ -n "$radio6" ]; then
					main6="$main_ssid"
					[ "$mode" = split ] && main6="${main_ssid}-6G"
					ez_apply_wifi_iface "$sec6" "$radio6" lan "$main6" "${key5:-$main_key}" 0
				fi
				qca_mld_active=0
				if [ "$(uci -q get wireless.mld0 2>/dev/null || true)" = "wifi-mld" ] && [ "$(uci -q get wireless.mld0.disabled 2>/dev/null || echo 0)" != "1" ]; then
					qca_mld_active=1
				fi
				if [ "$guest_enabled" = 1 ] && [ "$qca_mld_active" != "1" ]; then
					ez_apply_guest_network 1
					[ -n "$radio2" ] && ez_apply_wifi_iface "$(ez_resolve_qca_ap_section "$radio2" guest guest_radio0)" "$radio2" guest "$guest2" "$guest_key" 0
					[ -n "$radio5" ] && ez_apply_wifi_iface "$(ez_resolve_qca_ap_section "$radio5" guest guest_radio1)" "$radio5" guest "$guest5" "$guest_key" 0
				else
					ez_apply_guest_network 0
				fi
			else
				[ -n "$radio2" ] && ez_apply_wifi_iface default_radio0 "$radio2" lan "$main2" "${key2:-$main_key}" 0
				[ -n "$radio5" ] && ez_apply_wifi_iface default_radio1 "$radio5" lan "$main5" "${key5:-$main_key}" 0
				if [ -n "$radio6" ]; then
					main6="$main_ssid"
					[ "$mode" = split ] && main6="${main_ssid}-6G"
					ez_apply_wifi_iface default_radio2 "$radio6" lan "$main6" "${key5:-$main_key}" 0
				fi
				if [ "$guest_enabled" = 1 ]; then
					ez_apply_guest_network 1
					[ -n "$radio2" ] && ez_apply_wifi_iface guest_radio0 "$radio2" guest "$guest2" "$guest_key" 0
					[ -n "$radio5" ] && ez_apply_wifi_iface guest_radio1 "$radio5" guest "$guest5" "$guest_key" 0
				else
					[ -n "$radio2" ] && ez_apply_wifi_iface guest_radio0 "$radio2" guest "$guest2" "$guest_key" 1
					[ -n "$radio5" ] && ez_apply_wifi_iface guest_radio1 "$radio5" guest "$guest5" "$guest_key" 1
					ez_apply_guest_network 0
				fi
			fi
			uci commit wireless
			uci commit network
			uci commit dhcp
			uci commit firewall
			ez_progress 4 wifi
			fi
		fi
		if [ "$(ez_get applied_step 0)" -lt 5 ]; then
			# WAN 1 Configuration
			wan1_proto="$(ez_get wan1_proto '')"
			wan1_media="$(ez_get wan1_media '')"
			if [ -n "$wan1_media" ]; then
				wan1_media="$(ez_normalize_media "$wan1_media")"
				uci -q set "network.wan.ark_wan_media=$wan1_media"
			fi
			if [ -n "$wan1_proto" ]; then
				wan1_user="$(ez_get wan1_username '')"
				wan1_pass="$(ez_get wan1_password '')"
				wan1_ip="$(ez_get wan1_ipaddr '')"
				wan1_mask="$(ez_get wan1_netmask '')"
				wan1_gw="$(ez_get wan1_gateway '')"
				wan1_dns="$(ez_get wan1_dns '')"
				wan1_mac="$(ez_get wan1_macaddr '')"
				wan1_modem="$(ez_get wan1_modem_ip '')"
				wan1_peeraddr="$(ez_get wan1_peeraddr '')"
				wan1_tunlink="$(ez_get wan1_tunlink '')"
				case "$wan1_proto" in
					dhcp|pppoe|static)
						apply_wan_proto wan "$wan1_proto" "$wan1_user" "$wan1_pass" "$wan1_ip" "$wan1_mask" "$wan1_gw" "$wan1_dns" "$wan1_mac"
						;;
					dslite)
						apply_wan_proto wan "$wan1_proto" "$wan1_user" "$wan1_pass" "$wan1_ip" "$wan1_mask" "$wan1_gw" "$wan1_dns" "$wan1_mac" "" "" "" 0 0 0 "$wan1_peeraddr" "${wan1_tunlink:-wan6}" || exit $?
						;;
					map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa)
						# Preserva protocolo avancado existente sem sobrescrever para dhcp
						[ -n "$wan1_mac" ] && uci -q set "network.wan.macaddr=$wan1_mac"
						;;
				esac
				effective_dev1="$(sqm_device_for_network wan 2>/dev/null || uci -q get network.wan.device || uci -q get network.wan.ifname || echo wan)"
				case "$effective_dev1" in pppoe-*) effective_dev1="$(uci -q get network.wan.device || uci -q get network.wan.ifname || echo wan)" ;; esac
				apply_wan_modem_access wan "$wan1_proto" "$wan1_modem" "$effective_dev1"
				uci -q set network.wan.metric=10
				if [ "$(uci -q get network.wan.device_mtu)" = "1508" ] || [ "$(uci -q get network.wan.mtu)" = "1500" -a "$wan1_proto" = "pppoe" ]; then
					if ! ark_ensure_phys_device_mtu "$effective_dev1" 1508; then
						uci -q delete network.wan.device_mtu
						if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
							uci -q delete network.wan.mtu
						else
							uci -q set network.wan.mtu=1492
						fi
					fi
				fi
			fi

			# WAN 2 Configuration
			wan2_port="$(ez_get wan2_port lan1)"
			if [ "$(ez_get wan2_enabled 0)" = 1 ]; then
				remove_lan_port "$wan2_port"
				wan2_proto="$(ez_get wan2_proto dhcp)"
				wan2_media="$(ez_get wan2_media '')"
				wan2_user="$(ez_get wan2_username '')"
				wan2_pass="$(ez_get wan2_password '')"
				wan2_ip="$(ez_get wan2_ipaddr '')"
				wan2_mask="$(ez_get wan2_netmask '')"
				wan2_gw="$(ez_get wan2_gateway '')"
				wan2_dns="$(ez_get wan2_dns '')"
				wan2_mac="$(ez_get wan2_macaddr '')"
				wan2_modem="$(ez_get wan2_modem_ip '')"
				wan2_peeraddr="$(ez_get wan2_peeraddr '')"
				wan2_tunlink="$(ez_get wan2_tunlink '')"
				uci -q set network.wan2=interface
				_ez_cur_w2dev="$(uci -q get network.wan2.device 2>/dev/null || uci -q get network.wan2.ifname 2>/dev/null || true)"
				_ez_w2_eff_dev="$wan2_port"
				case "$_ez_cur_w2dev" in
					"${wan2_port}".[0-9]*) _ez_w2_eff_dev="$_ez_cur_w2dev" ;;
				esac
				if ez_is_legacy_network_schema; then
					uci -q set "network.wan2.ifname=$_ez_w2_eff_dev"
					uci -q delete network.wan2.device 2>/dev/null || true
				else
					uci -q set "network.wan2.device=$_ez_w2_eff_dev"
					uci -q delete network.wan2.ifname 2>/dev/null || true
				fi
				if [ -n "$wan2_media" ]; then
					wan2_media="$(ez_normalize_media "$wan2_media")"
					uci -q set "network.wan2.ark_wan_media=$wan2_media"
				fi
				case "$wan2_proto" in
					dhcp|pppoe|static)
						apply_wan_proto wan2 "$wan2_proto" "$wan2_user" "$wan2_pass" "$wan2_ip" "$wan2_mask" "$wan2_gw" "$wan2_dns" "$wan2_mac"
						;;
					dslite)
						apply_wan_proto wan2 "$wan2_proto" "$wan2_user" "$wan2_pass" "$wan2_ip" "$wan2_mask" "$wan2_gw" "$wan2_dns" "$wan2_mac" "" "" "" 0 0 0 "$wan2_peeraddr" "${wan2_tunlink:-wan2_6}" || exit $?
						;;
					map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa)
						[ -n "$wan2_mac" ] && uci -q set "network.wan2.macaddr=$wan2_mac"
						;;
				esac
				apply_wan_modem_access wan2 "$wan2_proto" "$wan2_modem" "$_ez_w2_eff_dev"
				uci -q set network.wan2.metric=20
				if [ "$(uci -q get network.wan2.device_mtu)" = "1508" ] || [ "$(uci -q get network.wan2.mtu)" = "1500" -a "$wan2_proto" = "pppoe" ]; then
					if ! ark_ensure_phys_device_mtu "$wan2_port" 1508; then
						uci -q delete network.wan2.device_mtu
						if [ -z "${ARK_ROOT:-}" ] && is_swconfig; then
							uci -q delete network.wan2.mtu
						else
							uci -q set network.wan2.mtu=1492
						fi
					fi
				fi
				zone="$(firewall_wan_zone_section)"
				if [ -n "$zone" ]; then
					firewall_zone_has_network "$zone" wan2 || uci -q add_list "firewall.$zone.network=wan2"
				fi
			else
				if [ -n "$(uci -q get network.wan2 2>/dev/null)" ]; then
					if [ -d "${ARK_ROOT:-}/sys/class/net/${wan2_port}" ] || ! { command -v ark_has_qsdk_ecm >/dev/null 2>&1 && ark_has_qsdk_ecm; }; then
						add_lan_port "$wan2_port"
					fi
					apply_wan_modem_access wan2 dhcp "" ""
					uci -q delete network.wan2
					zone="$(firewall_wan_zone_section)"
					[ -n "$zone" ] && uci -q del_list "firewall.$zone.network=wan2" 2>/dev/null || true
				fi
			fi

			if installed luci-app-mwan3 || [ -f "${ARK_ROOT:-}/etc/config/mwan3" ]; then
				ensure_mwan3_ark_config
				case "$(ez_get wan_mode failover)" in
					balanced) policy=balanced ;;
					wan1|single) policy=wan_only ;;
					wan2) policy=wan2_only ;;
					*) policy=wan_then_wan2 ;;
				esac
				uci -q set mwan3.dns_udp.use_policy="$policy"
				uci -q set mwan3.dns_udp.sticky=0
				uci -q set mwan3.dns_tcp.use_policy="$policy"
				uci -q set mwan3.dns_tcp.sticky=0
				uci -q set mwan3.wireguard_udp.use_policy="$policy"
				uci -q set mwan3.wireguard_udp.sticky=0
				uci -q set mwan3.https.use_policy="$policy"
				uci -q set mwan3.https_quic.use_policy="$policy"
				uci -q set mwan3.default_rule_v4.use_policy="$policy"
				uci commit mwan3
			fi
			uci commit network
			uci commit firewall
			ez_progress 5 wan
		fi
		if [ "$(ez_get applied_step 0)" -lt 6 ]; then
			if [ "$(ez_get sqm_enabled 0)" = 1 ] && [ "$(ez_get sqm_strategy manual)" = manual ]; then
				if [ -f "${ARK_ROOT:-}/etc/config/sqm" ]; then
					for item in wan:wan1 wan2:wan2; do
						iface="${item%%:*}"; section="${item#*:}"
						[ "$iface" = "wan2" ] && [ "$(ez_get wan2_enabled 0)" != "1" ] && continue
						upload="$(ez_get "sqm_${iface}_upload" '')"; download="$(ez_get "sqm_${iface}_download" '')"
						if [ -n "$upload" ] || [ -n "$download" ]; then
							sqm_netdev="$(ez_resolve_wan_netdev "$iface")"
							uci -q get "sqm.$section" >/dev/null 2>&1 || uci -q set "sqm.$section=queue"
							[ -n "$upload" ] && uci -q set "sqm.$section.upload=$upload"
							[ -n "$download" ] && uci -q set "sqm.$section.download=$download"
							ensure_sqm_section "$section" "$sqm_netdev"
							uci -q set "sqm.$section.enabled=1"
							ark_wan_plan_sync_from_sqm "$section" "${download:-0}" "${upload:-0}" "exact"
						fi
					done
					uci commit sqm
				fi
			fi
			if [ "$(ez_get guest_limit_enabled 1)" = 1 ]; then ez_apply_guest_limit 1 "$(ez_get guest_upload_kbps 1500)" "$(ez_get guest_download_kbps 0)" || { echo 'Falha ao aplicar limite visitante' >&2; exit 2; }
			else ez_apply_guest_limit 0 0; fi
			uci commit qos_equipe
			ez_progress 6 qos
		fi
		if [ "$(ez_get applied_step 0)" -lt 7 ]; then
			ez_root="${ARK_ROOT:-}"
			[ -x "${ez_root}/etc/init.d/network" ] && "${ez_root}/etc/init.d/network" reload >/dev/null 2>&1 || true
			[ -z "$ez_root" ] && sleep 1
			[ -x "${ez_root}/etc/init.d/firewall" ] && "${ez_root}/etc/init.d/firewall" restart >/dev/null 2>&1 || true
			[ -x "${ez_root}/etc/init.d/dnsmasq" ] && "${ez_root}/etc/init.d/dnsmasq" restart >/dev/null 2>&1 || true
			apply_guest_tc_limit >/dev/null 2>&1 || true
			if [ "$(uci -q get equipe_dashboard.sqm.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(uci -q get equipe_dashboard.sqm.user_removed 2>/dev/null || echo 0)" != "1" ] && \
			   uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
				[ -x "${ez_root}/etc/init.d/sqm" ] && "${ez_root}/etc/init.d/sqm" restart >/dev/null 2>&1 || true
				command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
				command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
				if [ -z "$ez_root" ] && command -v ark_get_sqm_engine >/dev/null 2>&1 && \
				   [ "$(ark_get_sqm_engine)" = "ark_shaper" ] && \
				   command -v _ark_sync_shaper_ctl_from_sqm_section >/dev/null 2>&1; then
					_ark_sync_shaper_ctl_from_sqm_section wan1 >/dev/null 2>&1 || true
				fi
			else
				if [ -f "${ez_root}/etc/config/ark_shaper" ]; then
					uci -q set ark_shaper.main.enabled='0'
					uci -q commit ark_shaper 2>/dev/null || true
				fi
				if [ -z "$ez_root" ] && [ -x /usr/sbin/ark-shaper-ui-ctl ]; then
					/usr/sbin/ark-shaper-ui-ctl stop >/dev/null 2>&1 || true
				fi
			fi
			if [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(uci -q get equipe_dashboard.mwan3.user_removed 2>/dev/null || echo 0)" != "1" ] && \
			   [ "$(uci -q get mwan3.globals.enabled 2>/dev/null || echo 1)" != "0" ] && \
			   { [ "$(ez_get wan2_enabled 0)" = "1" ] || [ "$(uci -q get equipe_dashboard.mwan3.enabled 2>/dev/null || echo 0)" = "1" ]; }; then
				[ -x "${ez_root}/etc/init.d/mwan3" ] && "${ez_root}/etc/init.d/mwan3" restart >/dev/null 2>&1 || true
			fi
			if [ -z "$ez_root" ]; then
				if command -v ark_has_qca_wifi >/dev/null 2>&1 && ark_has_qca_wifi; then
					# Blindagem QCN9224 ("Red Light" / DNR-02): nunca sobrepor wifi reload com network reload
					if ! command -v ark_qca_coldboot_busy >/dev/null 2>&1 || ! ark_qca_coldboot_busy; then
						(sleep 6; { ! command -v ark_qca_coldboot_busy >/dev/null 2>&1 || ! ark_qca_coldboot_busy; } && wifi reload) </dev/null >/dev/null 2>&1 &
					fi
				else
					(sleep 2; wifi reload) </dev/null >/dev/null 2>&1 &
				fi
			fi
			ez_progress 7 services
		fi
		ez_set state applied
		uci -q delete equipe_dashboard.setup.wan1_password 2>/dev/null || true
		uci -q delete equipe_dashboard.setup.wan2_password 2>/dev/null || true
		uci -q delete equipe_dashboard.setup.main_key 2>/dev/null || true
		uci -q delete equipe_dashboard.setup.main_key_2g 2>/dev/null || true
		uci -q delete equipe_dashboard.setup.main_key_5g 2>/dev/null || true
		uci -q delete equipe_dashboard.setup.guest_key 2>/dev/null || true
		uci commit equipe_dashboard
		chmod 600 "${ARK_ROOT:-}/etc/config/network" "${ARK_ROOT:-}/etc/config/equipe_dashboard" 2>/dev/null || true
		ez_json
		;;
	ez-setup-install-modules)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/ark-ezsetup-modules.status"; log="${ARK_ROOT:-}/tmp/ark-ezsetup-modules.log"
		stage_file="${ARK_ROOT:-}/tmp/ark-ezsetup-modules.stage"
		ez_pid_file="${ARK_ROOT:-}/tmp/ark-ezsetup-modules.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ] && [ -f "$ez_pid_file" ]; then
			_ez_bg_pid="$(cat "$ez_pid_file" 2>/dev/null || true)"
			if [ -n "$_ez_bg_pid" ] && kill -0 "$_ez_bg_pid" 2>/dev/null; then
				echo running; exit 0
			fi
		fi
		modules="$(ez_get install_modules '')"
		if [ -z "$modules" ]; then
			echo done >"$status"
			printf '{"stage":"done","step":1,"total":1,"percent":100,"message":"Nenhum módulo pendente para instalar.","package":""}\n' >"$stage_file"
			echo installed; exit 0
		fi
		command -v apk >/dev/null 2>&1 || command -v opkg >/dev/null 2>&1 || { echo 'Gerenciador de pacotes indisponivel' >&2; exit 3; }
		echo running >"$status"
		(
			ok=1
			mod_count=$(echo "$modules" | wc -w)
			total_steps=$((mod_count + 2))
			curr_step=1
			printf '{"stage":"update","step":%d,"total":%d,"percent":10,"message":"Atualizando índice de pacotes...","package":""}\n' "$curr_step" "$total_steps" > "$stage_file"
			if command -v apk >/dev/null 2>&1; then apk update || true
			else opkg update || ok=0
			fi
			for key in $modules; do
				curr_step=$((curr_step + 1))
				package="$(feature_package "$key" 2>/dev/null)" || { echo "Modulo invalido: $key"; ok=0; continue; }
				pct=$(( 15 + ((curr_step - 1) * 75 / mod_count) ))
				[ "$pct" -gt 92 ] && pct=92
				printf '{"stage":"installing","step":%d,"total":%d,"percent":%d,"message":"Instalando %s (%s)...","package":"%s","key":"%s"}\n' "$curr_step" "$total_steps" "$pct" "$key" "$package" "$package" "$key" > "$stage_file"
				if [ "$key" = speedtest ]; then
					feature_active speedtest || prepare_speedtest || ok=0
					continue
				fi
				if [ "$key" = irqbalance ] && ark_has_native_hw_queues; then
					echo "Skipping irqbalance: hardware handles queues natively in silicon."
					continue
				fi
				installed "$package" && continue
				if command -v apk >/dev/null 2>&1; then
					if [ "$key" = mwan3 ]; then ark_apk_add_mwan3 || ok=0
					else apk add "$package" || ok=0
					fi
				else opkg install "$package" || ok=0
				fi
				if [ "$key" = mwan3 ] && [ -x /etc/init.d/mwan3 ]; then
					/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
					/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
				fi
			done
			rm -f "$ez_pid_file" 2>/dev/null || true
			if [ "$ok" = 1 ]; then
				echo done >"$status"
				printf '{"stage":"done","step":%d,"total":%d,"percent":100,"message":"Módulos do Ark - Setup instalados com sucesso!","package":""}\n' "$total_steps" "$total_steps" > "$stage_file"
			else
				echo error >"$status"
				printf '{"stage":"error","step":%d,"total":%d,"percent":%d,"message":"Ocorreu uma falha ao instalar módulos. Verifique o log.","package":""}\n' "$curr_step" "$total_steps" "$pct" > "$stage_file"
			fi
		) >"$log" 2>&1 &
		echo $! > "$ez_pid_file"
		echo started
		;;
	ez-setup-install-status)
		cat "${ARK_ROOT:-}/tmp/ark-ezsetup-modules.status" 2>/dev/null || echo idle
		;;
	ez-setup-install-log)
		cat "${ARK_ROOT:-}/tmp/ark-ezsetup-modules.log" 2>/dev/null
		;;
	ez-setup-install-stage)
		cat "${ARK_ROOT:-}/tmp/ark-ezsetup-modules.stage" 2>/dev/null || printf '{"stage":"idle","step":0,"total":0,"percent":0,"message":""}\n'
		;;
	features)
		cache="${ARK_ROOT}/tmp/ark-features.cache"
		if [ -s "$cache" ] && [ "$2" != "force" ] && [ -z "${ARK_MUTATION_LOCK_HELD:-}" ] && [ -z "${HTTP_ACCEPT_LANGUAGE:-}" ]; then
			_fc_stale=0
			for _fc_cfg in \
				"${ARK_ROOT}/etc/config/equipe_dashboard" \
				"${ARK_ROOT}/etc/config/sqm" \
				"${ARK_ROOT}/etc/config/ark_shaper" \
				"${ARK_ROOT}/etc/config/network" \
				"${ARK_ROOT}/etc/config/wireless" \
				"${ARK_ROOT}/etc/config/luci" \
				"${ARK_ROOT}/etc/config/mwan3" \
				"${ARK_ROOT}/etc/config/dhcp" \
				"${ARK_ROOT}/etc/config/uhttpd" \
				"${ARK_ROOT}/etc/config/adblock" \
				"${ARK_ROOT}/etc/config/upnpd" \
				"${ARK_ROOT}/etc/config/starlink_telemetry" \
				"${ARK_ROOT}/etc/config/zerotier" \
				"${ARK_ROOT}/etc/config/equipe_perf" \
				"${ARK_ROOT}/etc/openwrt_release"; do
				if [ -e "$_fc_cfg" ] && [ "$_fc_cfg" -nt "$cache" ]; then
					_fc_stale=1
					break
				fi
			done
			if [ "$_fc_stale" = "0" ]; then
				now="$(date +%s 2>/dev/null || echo 0)"
				mtime="$(date -r "$cache" +%s 2>/dev/null || stat -c %Y "$cache" 2>/dev/null || stat -f %m "$cache" 2>/dev/null || echo 0)"
				case "$now" in ''|*[!0-9]*) now=0 ;; esac
				case "$mtime" in ''|*[!0-9]*) mtime=0 ;; esac
				if [ "$mtime" -gt 0 ] && [ "$now" -ge "$mtime" ] && [ $((now - mtime)) -lt 120 ] 2>/dev/null; then
					cat "$cache"
					exit 0
				fi
			fi
		fi
		features_payload() {
		manager="$(ark_package_manager)"
		speedtest_installable=true
		appearance="$(uci -q get equipe_dashboard.main.appearance || printf auto)"
		primary="$(uci -q get equipe_dashboard.main.primary || printf '#3b82f6')"
		secondary="$(uci -q get equipe_dashboard.main.secondary || printf '#8b5cf6')"
		title="$(uci -q get equipe_dashboard.main.title || printf 'ARK Router')"
		operation_profile="$(ark_operation_profile)"
		https_available=false
		cert="$(uci -q get uhttpd.main.cert)"; key="$(uci -q get uhttpd.main.key)"
		[ -n "$(uci -q get uhttpd.main.listen_https)" ] && [ -r "$cert" ] && [ -r "$key" ] && https_available=true
		https_redirect="$(uci -q get uhttpd.main.redirect_https || printf 0)"
		ca_available=false; ca_fingerprint=''
		if [ -r /etc/ark-router/ark-router-ca.crt ] && [ -r /www/ark-router/ark-router-ca.crt ]; then ca_available=true; ca_fingerprint="$(sha256sum /etc/ark-router/ark-router-ca.crt | awk '{print $1}')"; fi
		board="$(cat "${ARK_ROOT:-}/tmp/sysinfo/board_name" 2>/dev/null || echo 'generic')"
		cpu_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
		[ "$cpu_cores" -ge 1 ] 2>/dev/null || cpu_cores=1
		cpu_arch="$(uname -m 2>/dev/null || echo 'generic')"
		cpu_freq_mhz=0
		if [ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq ]; then
			f_khz="$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo 0)"
			[ "$f_khz" -gt 0 ] 2>/dev/null && cpu_freq_mhz=$((f_khz / 1000))
		elif [ -r /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq ]; then
			f_khz="$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null || echo 0)"
			[ "$f_khz" -gt 0 ] 2>/dev/null && cpu_freq_mhz=$((f_khz / 1000))
		fi
		if [ "$cpu_freq_mhz" -le 0 ] && [ -r /sys/kernel/debug/clk/clk_summary ]; then
			armpll_hz="$(grep -E 'armpll|cpu_clk|arm_clk' /sys/kernel/debug/clk/clk_summary 2>/dev/null | awk '{print $4}' | head -n 1)"
			if [ -n "$armpll_hz" ] && [ "$armpll_hz" -gt 1000000 ] 2>/dev/null; then
				cpu_freq_mhz=$((armpll_hz / 1000000))
			fi
		fi
		if [ "$cpu_freq_mhz" -le 0 ]; then
			proc_mhz="$(awk -F': ' '/cpu MHz/{print int($2); exit}' /proc/cpuinfo 2>/dev/null || echo 0)"
			[ "$proc_mhz" -gt 0 ] 2>/dev/null && cpu_freq_mhz="$proc_mhz"
		fi
		if [ "$cpu_freq_mhz" -le 0 ]; then
			case "$board" in
				*predator-t7*|*connect-t7*|*ipq5332*|*ipq53*) cpu_freq_mhz=1500 ;;
				*mt7986*|*filogic-830*|*predator-w6x*) cpu_freq_mhz=2000 ;;
				*mt7981*|*filogic-820*) cpu_freq_mhz=1300 ;;
				*mt7622*) cpu_freq_mhz=1350 ;;
				*mt7621*) cpu_freq_mhz=880 ;;
				*qca9558*|*dgl-5500*|*archer-c7*) cpu_freq_mhz=720 ;;
				*qca9563*) cpu_freq_mhz=775 ;;
				*ipq4019*|*ipq4018*) cpu_freq_mhz=717 ;;
				*ipq807*) cpu_freq_mhz=2200 ;;
			esac
		fi
		if [ "$cpu_freq_mhz" -ge 1000 ]; then
			cpu_freq_str="$(awk -v f="$cpu_freq_mhz" 'BEGIN { printf "%.1f GHz", f/1000 }')"
		elif [ "$cpu_freq_mhz" -gt 0 ]; then
			cpu_freq_str="${cpu_freq_mhz} MHz"
		else
			cpu_freq_str="Padrão"
		fi

		flash_type="Flash Interna"
		root_dev="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $1}')"
		case "$root_dev" in
			*ubi*) flash_type="NAND Flash (UBI)" ;;
			*mtdblock*|*spi*) flash_type="SPI Flash (NOR)" ;;
			*mmcblk*) flash_type="eMMC / MicroSD" ;;
			*sd*|*nvme*) flash_type="SSD / Disco" ;;
			*overlayfs*) flash_type="Flash Overlay" ;;
		esac

		mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
		mem_total_mb=$((mem_total_kb / 1024))
		wifi_ax=false; wifi_be=false; wifi_6g=false; wifi_320=false; wifi_160=false
		iw_cache="${ARK_ROOT:-}/tmp/ark-iw-info.cache"
		if [ ! -s "$iw_cache" ]; then
			mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
			iw list 2>/dev/null > "$iw_cache" || true
		fi
		if grep -qE 'EHT Capabilities|EHT-PHY|EHT Iftypes' "$iw_cache" 2>/dev/null || grep -qE '11be|EHT|qcawificfg80211' "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null; then wifi_be=true; fi
		if grep -q 'HE Iftypes' "$iw_cache" 2>/dev/null || grep -qE '11ax|HE' "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null; then wifi_ax=true; fi
		if [ "$wifi_be" = true ] || grep -qE 'Supported Channel Width: 320 MHz|EHT320|HT320' "$iw_cache" 2>/dev/null || grep -qE '320' "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null; then
			if grep -qE 'Supported Channel Width: 320 MHz|EHT320|HT320|320' "$iw_cache" 2>/dev/null || grep -qE '320' "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null || [ "$wifi_be" = true ]; then
				wifi_320=true
			fi
		fi
		if grep -qE 'Supported Channel Width: 160 MHz|HE160|VHT160|EHT160' "$iw_cache" 2>/dev/null || grep -qE '160' "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null; then wifi_160=true; fi
		if grep -qE 'Band 4:|Band 6GHz|/6GHz|5955 MHz' "$iw_cache" 2>/dev/null || grep -qE "band=['\"]?6g['\"]?|band=['\"]?3['\"]?" "${ARK_ROOT:-}/etc/config/wireless" 2>/dev/null; then wifi_6g=true; fi
		owrt_ver="$(grep 'DISTRIB_RELEASE' "${ARK_ROOT:-}/etc/openwrt_release" 2>/dev/null | cut -d"'" -f2 || grep 'DISTRIB_RELEASE' /etc/openwrt_release 2>/dev/null | cut -d"'" -f2 || echo '')"
		is_legacy_owrt=false
		case "$owrt_ver" in
			19.*|18.*) is_legacy_owrt=true ;;
		esac

		has_native_hw_queues=false
		if ark_has_native_hw_queues; then
			has_native_hw_queues=true
		fi

		irq_installable=true; irq_reason=''
		if [ "$cpu_cores" -le 1 ]; then
			irq_installable=false
			irq_reason='Requer processador multi-core (este roteador possui apenas 1 núcleo).'
		elif [ "$has_native_hw_queues" = true ]; then
			irq_installable=false
			irq_reason='Desnecessário: este processador já possui anéis de DMA e interrupções divididos nativamente entre os núcleos de hardware.'
		fi

		current_theme="$(uci -q get luci.main.mediaurlbase | sed 's|/luci-static/||')"
		[ -n "$current_theme" ] || current_theme="bootstrap"
		avail_themes=""
		for t_dir in /www/luci-static/*; do
			[ -d "$t_dir" ] || continue
			t_base="${t_dir##*/}"
			case "$t_base" in
				resources|cgi-bin|*.*) continue ;;
				*)
					[ -n "$avail_themes" ] && avail_themes="${avail_themes},"
					avail_themes="${avail_themes}\"${t_base}\""
					;;
			esac
		done
		[ -n "$avail_themes" ] || avail_themes='"ark","bootstrap"'
		theme_customized="$(uci -q get equipe_dashboard.main.theme_customized 2>/dev/null || uci -q get luci.main.theme_customized 2>/dev/null || echo 0)"
		user_theme="$(uci -q get equipe_dashboard.main.user_theme 2>/dev/null || uci -q get luci.main.user_theme 2>/dev/null || echo '')"
		network_mode="$(uci -q get equipe_dashboard.main.network_mode || echo '')"
		cur_role="$(uci -q get equipe_dashboard.general.role || echo '')"
		dhcp_ignore="$(uci -q get dhcp.lan.ignore || echo '0')"
		lan_gw="$(uci -q get network.lan.gateway || echo '')"
		if [ -z "$network_mode" ]; then
			if [ "$cur_role" = "hub" ]; then
				network_mode="hub"
			elif [ "$cur_role" = "secondary" ] || [ "$cur_role" = "satellite" ]; then
				network_mode="ap"
			elif [ "$dhcp_ignore" = "1" ] && [ -n "$lan_gw" ]; then
				network_mode="ap"
			else
				network_mode="router"
			fi
		fi
		ping_target="$(uci -q get equipe_dashboard.main.ping_target || printf 'cloudflare')"
		[ "$ping_target" = "registro_br" ] && ping_target="cloudflare"
		[ -n "$ping_target" ] || ping_target="cloudflare"
		ping_custom_ip="$(uci -q get equipe_dashboard.main.ping_custom_ip || true)"

		sqm_installable=true; sqm_reason=""
		mwan3_installable=true; mwan3_reason=""
		speedify_installable=true; speedify_reason=""
		upnp_installable=true; upnp_reason=""
		adblock_installable=true; adblock_reason=""
		nlbwmon_installable=true; nlbwmon_reason=""
		wireguard_installable=true; wireguard_reason=""
		if ark_is_satellite_or_ap || ark_is_hub_mode; then
			sqm_installable=false
			sqm_reason="Exclusivo do Roteador Mestre. O enfileiramento CAKE deve rodar onde a internet entra fisicamente."
			mwan3_installable=false
			mwan3_reason="Exclusivo do Roteador Mestre. Ponto de Acesso (AP) opera em ponte transparente (Bridge L2)."
			speedify_installable=false
			speedify_reason="Exclusivo do Roteador Mestre. O agrupamento de links de operadora deve ser executado no Gateway."
			upnp_installable=false
			upnp_reason="Exclusivo do Roteador Mestre (Gateway com NAT). Em modo Ponto de Acesso, todas as portas são transparentes."
			adblock_installable=false
			adblock_reason="Exclusivo do Roteador Mestre (onde roda o servidor DNS local). No modo Ponto de Acesso, os clientes consultam diretamente o DNS do Mestre."
			nlbwmon_installable=false
			nlbwmon_reason="Desnecessário em modo Ponto de Acesso: o ARK Router já mede o tráfego individual de cada cliente Wi-Fi diretamente pelo chip de rádio."
			wireguard_installable=false
			wireguard_reason="Exclusivo do Roteador Mestre (Gateway). Túneis VPN WireGuard exigem roteamento L3/NAT."
		fi

		root_avail_kb="$(df -Pk /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
		[ -n "$root_avail_kb" ] || root_avail_kb="$(df -Pk / 2>/dev/null | awk 'NR==2 {print $4}')"
		[ -n "$root_avail_kb" ] || root_avail_kb=0
		zerotier_installable=true; zerotier_reason=""
		if [ "$root_avail_kb" -lt 6000 ] 2>/dev/null; then
			zerotier_installable=false
			zerotier_reason="Espaço insuficiente na Flash: ZeroTier exige ~8 MB livres (disponível: $((root_avail_kb / 1024)) MB). Recomendado utilizar WireGuard nativo do kernel."
		fi
		if [ "$wireguard_installable" = "true" ] && [ "$root_avail_kb" -lt 800 ] 2>/dev/null; then
			wireguard_installable=false
			wireguard_reason="Espaço insuficiente na Flash para pacotes VPN (disponível: $((root_avail_kb / 1024)) MB)."
		fi

		usteer_installable=true; usteer_reason=""
		if [ ! -s "$iw_cache" ] && ! iw list 2>/dev/null | grep -q 'Wiphy'; then
			usteer_installable=false
			usteer_reason="Incompatível: este dispositivo não possui interfaces de rádio Wi-Fi para gerenciar roaming."
		fi

		mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
		mem_total_mb=$((mem_total_kb / 1024))
		htop_installable=true; htop_reason=""
		if [ "$mem_total_mb" -lt 256 ] 2>/dev/null; then
			htop_installable=false
			htop_reason="Exclusivo para roteadores de alto desempenho (requer no mínimo 256 MB de RAM total; atual: ${mem_total_mb} MB)."
		elif [ "$root_avail_kb" -lt 1500 ] 2>/dev/null; then
			htop_installable=false
			htop_reason="Espaço insuficiente na Flash para utilitário de terminal (requer ~1.5 MB livres; disponível: $((root_avail_kb / 1024)) MB)."
		fi

		ksmbd_installable=true; ksmbd_reason=""
		if [ "$root_avail_kb" -lt 1200 ] 2>/dev/null; then
			ksmbd_installable=false
			ksmbd_reason="Espaço insuficiente na Flash para o servidor SMB e drivers de sistema de arquivos USB (requer ~1.2 MB livres; disponível: $((root_avail_kb / 1024)) MB)."
		fi
		wol_installable=true; wol_reason=""

		# MediaTek WED + Bridge L2 accelerator (bridger): supported on OpenWrt >= 23.05
		bridger_installable=false; bridger_reason=""
		bridger_owrt_ok=0
		case "$owrt_ver" in
			23.*|24.*|25.*|26.*|27.*|28.*|29.*|3[0-9].*|SNAPSHOT*|snapshot*) bridger_owrt_ok=1 ;;
		esac
		bridger_wed_hw=0
		for _bmod in mt7915e mt7996e; do
			[ -e "${ARK_ROOT:-}/sys/module/${_bmod}/parameters/wed_enable" ] && bridger_wed_hw=1
		done
		detect_hardware_silicon_profile
		[ "${silicon_wed_capable:-0}" = "1" ] && bridger_wed_hw=1
		if [ "$bridger_owrt_ok" -ne 1 ]; then
			bridger_reason="Requer OpenWrt 23.05 ou superior (23.05 / 24.10 / 25.12+) com suporte a eBPF/tc flower."
		elif [ "$bridger_wed_hw" -ne 1 ]; then
			bridger_reason="Exclusivo para hardware MediaTek com acelerador Wi-Fi WED (MT7622 / Filogic MT7981 / MT7986 / MT7988 / MT7996)."
		elif ! ark_is_satellite_or_ap; then
			bridger_reason="Exclusivo para Modo Ponto de Acesso (AP/Bridge). No Roteador Mestre, o Hardware Flow Offloading do firewall já acelera o WED."
		elif [ "$root_avail_kb" -lt 400 ] 2>/dev/null; then
			bridger_reason="Espaço insuficiente na Flash: bridger e módulos eBPF exigem ~400 KB livres (disponível: ${root_avail_kb} KB)."
		else
			bridger_installable=true
		fi

		dev_mode_bool=false; [ "$(uci -q get equipe_dashboard.main.dev_mode 2>/dev/null || printf 0)" = 1 ] && dev_mode_bool=true
		show_uninst_bool=false; [ "$(uci -q get equipe_dashboard.main.show_uninstalled_menus 2>/dev/null || printf 0)" = 1 ] && show_uninst_bool=true
		_feat_actual_prof="$(ark_actual_profile)"
		_feat_rec_prof="$(ark_installed_profile)"
		_feat_raw_lang="$(uci -q get equipe_dashboard.main.language 2>/dev/null || true)"
		_feat_raw_luci="$(uci -q get luci.main.lang 2>/dev/null || true)"
		_feat_lang_mode="auto"
		_feat_lang_explicit=false
		case "$_feat_raw_luci" in
			en*|es*|pt*) _feat_lang_mode="explicit"; _feat_lang_explicit=true ;;
			*)
				case "$_feat_raw_lang" in
					en|es|pt-br|pt_br|pt*) _feat_lang_mode="explicit"; _feat_lang_explicit=true ;;
				esac
				;;
		esac
		printf '{"language":"%s","language_mode":"%s","language_explicit":%s,"title":"%s","operation_profile":"%s","actual_profile":"%s","profile":"%s","network_mode":"%s","package_manager":"%s","current_theme":"%s","available_themes":[%s],"theme_customized":%s,"user_theme":"%s","ping_target":"%s","ping_custom_ip":"%s","dev_mode":%s,"show_uninstalled_menus":%s,"appearance":{"mode":"%s","primary":"%s","secondary":"%s"},"features":{' "$(ark_language)" "$_feat_lang_mode" "$_feat_lang_explicit" "$(json_escape "$title")" "$(json_escape "$operation_profile")" "$(json_escape "$_feat_actual_prof")" "$(json_escape "$_feat_rec_prof")" "$network_mode" "$manager" "$(json_escape "$current_theme")" "$avail_themes" "$(bool $((theme_customized == 1)))" "$(json_escape "$user_theme")" "$(json_escape "$ping_target")" "$(json_escape "$ping_custom_ip")" "$dev_mode_bool" "$show_uninst_bool" "$appearance" "$primary" "$secondary"
		feature_json sqm luci-app-sqm "$sqm_installable" "$sqm_reason"; printf ','
		feature_json mwan3 luci-app-mwan3 "$mwan3_installable" "$mwan3_reason"; printf ','
		feature_json nlbwmon luci-app-nlbwmon "$nlbwmon_installable" "$nlbwmon_reason"; printf ','
		feature_json upnp luci-app-upnp "$upnp_installable" "$upnp_reason"; printf ','
		feature_json wifi '' false; printf ','
		feature_json history equipe-traffic-history false; printf ','
		feature_json hardware_tune ark-hardware-tune false; printf ','
		feature_json firewall_guard ark-firewall-guard false; printf ','
		feature_json autowan ark-autowan false; printf ','
		feature_json clock_preserver ark-clock-preserver false; printf ','
		feature_json safe_shutdown ark-safe-shutdown false; printf ','
		feature_json temperature '' false; printf ','
		feature_json custom_qos custom_qos false; printf ','
		feature_json speedify speedify "$speedify_installable" "$speedify_reason"; printf ','
		feature_json zerotier zerotier "$zerotier_installable" "$zerotier_reason"; printf ','
		feature_json wireguard wireguard-tools "$wireguard_installable" "$wireguard_reason"; printf ','
		feature_json adblock adblock "$adblock_installable" "$adblock_reason"
		printf ','; feature_json irqbalance irqbalance "$irq_installable" "$irq_reason"
		printf ','; feature_json bridger bridger "$bridger_installable" "$bridger_reason"
		printf ','; feature_json usteer usteer "$usteer_installable" "$usteer_reason"
		printf ','; feature_json htop htop "$htop_installable" "$htop_reason"
		printf ','; feature_json zram kmod-zram true
		printf ','; feature_json ksmbd ksmbd-server "$ksmbd_installable" "$ksmbd_reason"
		printf ','; feature_json wol etherwake "$wol_installable" "$wol_reason"
		cli="$(speedify_cli_path)"
		bypass='{}'; speedify_runtime_running && [ -n "$cli" ] && bypass="$("$cli" -s show streamingbypass 2>/dev/null || printf '{}')"
		command -v speedify_sanitize_json_object >/dev/null 2>&1 && bypass="$(speedify_sanitize_json_object "$bypass")"
		printf ',"speedify_bypass":%s' "$bypass"
		starlink_public=false; [ "$(uci -q get equipe_dashboard.starlink.public_view || printf 0)" = 1 ] && starlink_public=true
		starlink_always_show=false; [ "$(uci -q get starlink_telemetry.global.always_show || printf 0)" = 1 ] && starlink_always_show=true
		sl_tel_enabled=false; [ "$(uci -q get starlink_telemetry.global.enabled || printf 0)" = 1 ] && sl_tel_enabled=true
		sl_sample_mode="$(uci -q get starlink_telemetry.global.sample_mode || printf 'auto')"
		sl_max_h="$(uci -q get starlink_telemetry.global.max_history_hours || printf 25)"
		case "$sl_max_h" in ''|*[!0-9]*) sl_max_h=25 ;; esac
		sl_purge_boot=true; [ "$(uci -q get starlink_telemetry.global.purge_boot_email || printf 1)" = 0 ] && sl_purge_boot=false
		sl_mail_enabled=false; [ "$(uci -q get starlink_telemetry.email.enabled || printf 0)" = 1 ] && sl_mail_enabled=true
		sl_provider="$(uci -q get starlink_telemetry.email.provider || printf 'resend')"
		sl_key_set=false; [ -n "$(uci -q get starlink_telemetry.email.resend_api_key || true)" ] && sl_key_set=true
		sl_to="$(uci -q get starlink_telemetry.email.email_to || true)"
		sl_from="$(uci -q get starlink_telemetry.email.email_from || printf 'onboarding@resend.dev')"
		sl_attach=true; [ "$(uci -q get starlink_telemetry.email.attach_csv || printf 1)" = 0 ] && sl_attach=false
		sl_smtp_server="$(uci -q get starlink_telemetry.email.smtp_server || printf 'smtp.gmail.com')"
		sl_smtp_port="$(uci -q get starlink_telemetry.email.smtp_port || printf '587')"
		sl_smtp_tls=true; [ "$(uci -q get starlink_telemetry.email.smtp_tls || printf 1)" = 0 ] && sl_smtp_tls=false
		sl_smtp_user="$(uci -q get starlink_telemetry.email.smtp_user || true)"
		sl_smtp_pass_set=false; [ -n "$(uci -q get starlink_telemetry.email.smtp_pass || true)" ] && sl_smtp_pass_set=true
		sl_interval="$(uci -q get starlink_telemetry.email.email_interval || printf 24)"
		case "$sl_interval" in ''|*[!0-9]*) sl_interval=24 ;; esac
		printf ',"starlink_public":{"enabled":%s,"url":"/starlink/","read_only":true,"active_wan":"%s"}' "$starlink_public" "$(starlink_active_wan_get)"
		printf ',"starlink_always_show":%s,"starlink_telemetry":{"enabled":%s,"sample_mode":"%s","max_history_hours":%s,"purge_boot_email":%s,"email_enabled":%s,"provider":"%s","resend_api_key_configured":%s,"email_to":"%s","email_from":"%s","attach_csv":%s,"smtp_server":"%s","smtp_port":"%s","smtp_tls":%s,"smtp_user":"%s","smtp_pass_configured":%s,"email_interval":%s}' \
			"$starlink_always_show" "$sl_tel_enabled" "$(json_escape "$sl_sample_mode")" "$sl_max_h" "$sl_purge_boot" "$sl_mail_enabled" "$(json_escape "$sl_provider")" "$sl_key_set" "$(json_escape "$sl_to")" "$(json_escape "$sl_from")" "$sl_attach" \
			"$(json_escape "$sl_smtp_server")" "$(json_escape "$sl_smtp_port")" "$sl_smtp_tls" "$(json_escape "$sl_smtp_user")" "$sl_smtp_pass_set" "$sl_interval"
		current_version="$(ark_current_version)"
		update_repo="$(ark_update_repo)"
		wifi_wed_supported=false
		wifi_wed_enabled=false
		for mod in mt7915e mt7996e; do
			if [ -e "/sys/module/$mod/parameters/wed_enable" ]; then
				wifi_wed_supported=true
				[ "$(cat "/sys/module/$mod/parameters/wed_enable" 2>/dev/null)" = "Y" ] && wifi_wed_enabled=true
			fi
		done
		wifi_maxpower_enabled=false
		_mp_uci="$(uci -q get equipe_dashboard.wifi.maxpower_enabled 2>/dev/null || true)"
		if [ "$_mp_uci" = "1" ]; then
			wifi_maxpower_enabled=true
		elif [ -z "$_mp_uci" ]; then
			cur_country="$(uci -q get wireless.radio0.country 2>/dev/null || uci -q get wireless.radio1.country 2>/dev/null || echo '00')"
			[ "$cur_country" = "PA" ] && wifi_maxpower_enabled=true
		fi
		asu_check=false
		[ "$(uci -q get attendedsysupgrade.client.login_check_for_upgrades || echo 0)" = "1" ] && asu_check=true
		detect_hardware_silicon_profile
		hw_offload_bool="false"; [ "$silicon_hw_offload_capable" = 1 ] && hw_offload_bool="true"
		wed_bool="false"; [ "$silicon_wed_capable" = 1 ] && wed_bool="true"
		multicore_bool="false"; [ "$silicon_multicore" = 1 ] && multicore_bool="true"
		printf '},"hardware":{"cpu_cores":%s,"cpu_freq_mhz":%s,"cpu_freq_str":"%s","cpu_arch":"%s","mem_total_mb":%s,"flash_type":"%s","wifi_160_supported":%s,"wifi_ax_supported":%s,"wifi_be_supported":%s,"wifi_6g_supported":%s,"wifi_320_supported":%s,"wifi_wed_supported":%s,"wifi_wed_enabled":%s,"wifi_maxpower_enabled":%s,"is_legacy_owrt":%s,"silicon":{"class":"%s","name":"%s","hw_offload_capable":%s,"wed_capable":%s,"multicore":%s,"ram_tier":"%s","ram_tier_desc":"%s","tuning_profile":"%s"}},"https":{"available":%s,"redirect":%s,"certificate":"local","ca_available":%s,"ca_fingerprint":"%s","ca_download":"/ark-router/ark-router-ca.crt"},"update":{"current":"%s","repo":"%s","manager":"%s","asu_check":%s}}\n' \
			"$cpu_cores" "$cpu_freq_mhz" "$(json_escape "$cpu_freq_str")" "$(json_escape "$cpu_arch")" "$mem_total_mb" "$(json_escape "$flash_type")" "$wifi_160" "$wifi_ax" "$wifi_be" "$wifi_6g" "$wifi_320" "$wifi_wed_supported" "$wifi_wed_enabled" "$wifi_maxpower_enabled" "$is_legacy_owrt" \
			"$(json_escape "$silicon_class")" "$(json_escape "$silicon_name")" "$hw_offload_bool" "$wed_bool" "$multicore_bool" "$(json_escape "$silicon_ram_tier")" "$(json_escape "$silicon_ram_tier_desc")" "$(json_escape "$silicon_tuning_profile")" \
			"$https_available" "$(bool "$https_redirect")" "$ca_available" "$ca_fingerprint" "$(json_escape "$current_version")" "$(json_escape "$update_repo")" "$(json_escape "$manager")" "$asu_check"
		}
		features_out="$(features_payload)"
		if [ -z "${HTTP_ACCEPT_LANGUAGE:-}" ]; then
			( umask 077; _fc_tmp="$(mktemp "${cache}.XXXXXX" 2>/dev/null || printf '%s' "${cache}.$$.tmp")"; printf '%s\n' "$features_out" > "$_fc_tmp" 2>/dev/null && chmod 600 "$_fc_tmp" 2>/dev/null && mv -f "$_fc_tmp" "$cache" 2>/dev/null || rm -f "$_fc_tmp" 2>/dev/null ) || true
		fi
		printf '%s\n' "$features_out"
		;;
	self-update-check)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		cache_file="${ARK_ROOT:-}/tmp/ark-router-update-check.json"
		force=0
		case "$2" in --force|force|1) force=1 ;; esac
		now="$(date +%s 2>/dev/null || echo 0)"
		cache_valid=0
		if [ "$force" = 0 ] && [ -f "$cache_file" ]; then
			cache_mtime="$(date -r "$cache_file" +%s 2>/dev/null || echo 0)"
			cache_age=$((now - cache_mtime))
			cache_ttl=43200
			if grep -q '"available":false' "$cache_file" 2>/dev/null || ! grep -q '"error":""' "$cache_file" 2>/dev/null; then
				cache_ttl=300
			fi
			if [ "$cache_age" -ge 0 ] && [ "$cache_age" -lt "$cache_ttl" ]; then
				cache_valid=1
			fi
		fi
		if [ "$cache_valid" = 1 ]; then
			cat "$cache_file"
		else
			out="$(ark_update_json)"
			printf '%s\n' "$out" > "$cache_file.$$.tmp" 2>/dev/null && mv -f "$cache_file.$$.tmp" "$cache_file" 2>/dev/null || true
			printf '%s\n' "$out"
		fi
		;;
	self-update-status)
		cat "${ARK_ROOT:-}/tmp/ark-router-self-update.status" 2>/dev/null || echo idle
		;;
	self-update-log)
		cat "${ARK_ROOT:-}/tmp/ark-router-self-update.log" 2>/dev/null
		;;
	self-update-start)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/ark-router-self-update.status"
		log="${ARK_ROOT:-}/tmp/ark-router-self-update.log"
		upd_pid_file="${ARK_ROOT:-}/tmp/ark-router-self-update.pid"
		if grep -qE '("state":"running"|^running)' "$status" 2>/dev/null; then
			_upd_pid="$(cat "$upd_pid_file" 2>/dev/null || true)"
			if [ -n "$_upd_pid" ] && kill -0 "$_upd_pid" 2>/dev/null; then
				echo running; exit 0
			fi
			rm -f "$upd_pid_file" 2>/dev/null || true
		fi
		force=0
		allow_downgrade=0
		case "$2" in
			--force-downgrade|force-downgrade) force=1; allow_downgrade=1 ;;
			--force|force|1) force=1 ;;
		esac
		[ "${ARK_ALLOW_DOWNGRADE:-0}" = "1" ] && allow_downgrade=1
		rm -f "${ARK_ROOT:-}/tmp/ark-router-update-check.json"
		info="$(ark_update_json)"
		current="$(printf '%s' "$info" | jsonfilter -e '@.current' 2>/dev/null || true)"
		[ -n "$current" ] || current="$(ark_current_version)"
		available="$(printf '%s' "$info" | jsonfilter -e '@.available' 2>/dev/null)"
		url="$(printf '%s' "$info" | jsonfilter -e '@.url' 2>/dev/null)"
		asset="$(printf '%s' "$info" | jsonfilter -e '@.asset' 2>/dev/null)"
		manager="$(printf '%s' "$info" | jsonfilter -e '@.manager' 2>/dev/null)"
		latest="$(printf '%s' "$info" | jsonfilter -e '@.latest' 2>/dev/null)"
		repo="$(printf '%s' "$info" | jsonfilter -e '@.repo' 2>/dev/null)"
		info_error="$(printf '%s' "$info" | jsonfilter -e '@.error' 2>/dev/null || true)"
		space_ok="$(printf '%s' "$info" | jsonfilter -e '@.space_ok' 2>/dev/null)"
		overlay_kb="$(printf '%s' "$info" | jsonfilter -e '@.overlay_free_kb' 2>/dev/null)"
		need_overlay_kb="$(printf '%s' "$info" | jsonfilter -e '@.need_overlay_kb' 2>/dev/null)"
		[ -n "$repo" ] || repo="$(ark_update_repo)"
		clean_cur="$(normalize_version "$current")"
		clean_latest_pre="$(normalize_version "$latest")"
		if [ "$allow_downgrade" -ne 1 ] && [ -n "$clean_cur" ] && [ -n "$clean_latest_pre" ] && version_gt "$clean_cur" "$clean_latest_pre"; then
			echo "Downgrade blocked: installed version ($current) is newer than release ($latest)." >&2
			exit 4
		fi
		avail_ok=0
		case "$available" in
			true|True|1) avail_ok=1 ;;
		esac
		if [ "$force" = 0 ] && [ "$avail_ok" -ne 1 ]; then
			echo "${info_error:-No newer update available}" >&2
			exit 3
		fi
		case "$space_ok" in
			false|False|0)
				echo "Insufficient /overlay flash space: only ${overlay_kb} KB free (minimum ${need_overlay_kb} KB required)." >&2
				exit 5
				;;
		esac
		[ -n "$url" ] && [ -n "$asset" ] || { echo 'Update package asset unavailable' >&2; exit 3; }
		echo '{"state":"running","percent":10,"message":"Iniciando processo de atualização..."}' >"$status"
		(
			trap 'rc=$?; rm -f "$upd_pid_file" 2>/dev/null || true; [ $rc -ne 0 ] && echo "{\"state\":\"error\",\"percent\":0,\"message\":\"Update failed.\"}" >"$status"' EXIT
			set -e
			tmp="${ARK_ROOT:-}/tmp/ark-router-self-update"
			rm -rf "$tmp"; mkdir -p "$tmp"
			ARK_HTTP_ERR_FILE="$tmp/http-last-err.txt"
			export ARK_HTTP_ERR_FILE
			echo '{"state":"running","percent":20,"message":"1/4 Criando backup de segurança do sistema..."}' >"$status"
			backup="${ARK_ROOT:-}/tmp/ark-router-before-self-update-$(date +%Y%m%d-%H%M%S).tar.gz"
			if command -v sysupgrade >/dev/null 2>&1; then ( umask 077 && sysupgrade -b "$backup" 2>/dev/null || true ); chmod 600 "$backup" 2>/dev/null || true; fi
			echo "Backup: $backup"
			safe_asset_json="$(json_escape "$asset")"
			safe_latest_json="$(json_escape "$latest")"
			echo '{"state":"running","percent":45,"message":"2/4 Baixando pacote '"$safe_asset_json"' do GitHub Releases..."}' >"$status"
			clean_latest="$(normalize_version "$latest")"
			release_meta="$tmp/release.json"
			download_ok=0
			used_latest_fallback=0
			if [ -n "$clean_latest" ]; then
				echo "Downloading from GitHub Release v$clean_latest..."
				if ark_github_download_release_asset "$repo" "$clean_latest" "$asset" "$tmp/$asset" 35 "$release_meta"; then
					download_ok=1
				fi
			fi
			if [ "$download_ok" -eq 0 ] && [ -n "$url" ] && [ "$url" != "https://github.com/$repo/releases/download/v$clean_latest/$asset" ] && [ "$url" != "https://github.com/$repo/releases/latest/download/$asset" ]; then
				echo "Downloading primary URL: $url"
				if ark_http_download_strict "$url" "$tmp/$asset" 35; then
					download_ok=1
				fi
			fi
			if [ "$download_ok" -eq 0 ]; then
				echo "Fallback downloading from releases/latest..."
				release_latest_meta="$tmp/release-latest.json"
				if ark_github_download_release_asset "$repo" "" "$asset" "$tmp/$asset" 35 "$release_latest_meta"; then
					download_ok=1
					used_latest_fallback=1
					if [ ! -s "$release_latest_meta" ]; then
						ark_github_fetch_release_meta "$repo" "" "$release_latest_meta" || true
					fi
					actual_tag=""
					if [ -s "$release_latest_meta" ]; then
						actual_tag="$(_ark_json_extract_tag "$(cat "$release_latest_meta" 2>/dev/null || true)")"
						actual_tag="$(normalize_version "$actual_tag")"
					fi
					if [ -n "$actual_tag" ]; then
						echo "Resolved releases/latest tag: v$actual_tag"
						clean_latest="$actual_tag"
						latest="$actual_tag"
						safe_latest_json="$(json_escape "$actual_tag")"
						release_meta="$release_latest_meta"
					else
						clean_latest=""
					fi
				fi
			fi
			if [ "$download_ok" -eq 0 ] || [ ! -s "$tmp/$asset" ]; then
				dl_err="$(cat "$ARK_HTTP_ERR_FILE" 2>/dev/null | head -n 1 || true)"
				echo "Fatal error: Failed to download $asset with valid TLS verification (${dl_err:-network/TLS error})." >&2
				exit 3
			fi
			if [ "$allow_downgrade" -ne 1 ] && [ -n "$clean_cur" ] && [ -n "$clean_latest" ] && version_gt "$clean_cur" "$clean_latest"; then
				echo "BLOQUEIO DE SEGURANCA: downgrade blocked (installed=$current downloaded=v$clean_latest)." >&2
				rm -f "$tmp/$asset"
				exit 4
			fi
			if [ "${ARK_ALLOW_UNVERIFIED_SHA256:-0}" != "1" ]; then
				if [ -z "$clean_latest" ] || ! command -v sha256sum >/dev/null 2>&1; then
					echo "BLOQUEIO DE SEGURANCA: missing resolved release tag or sha256sum for $asset (used_latest_fallback=$used_latest_fallback)." >&2
					rm -f "$tmp/$asset"
					exit 6
				fi
				if ! ark_github_download_release_asset "$repo" "$clean_latest" "sha256sums-v$clean_latest.txt" "$tmp/sha256sums.txt" 15 "$release_meta"; then
					echo "BLOQUEIO DE SEGURANCA: failed to download sha256sums-v$clean_latest.txt with strict TLS." >&2
					rm -f "$tmp/$asset"
					exit 6
				fi
				exp_sha="$(awk -v f="$asset" '$2 == f || $2 == ("*" f) {print $1; exit}' "$tmp/sha256sums.txt" 2>/dev/null || true)"
				if [ -z "$exp_sha" ]; then
					echo "BLOQUEIO DE SEGURANCA: asset $asset missing in sha256sums-v$clean_latest.txt." >&2
					rm -f "$tmp/$asset"
					exit 6
				fi
				got_sha="$(sha256sum "$tmp/$asset" 2>/dev/null | awk '{print $1}')"
				if [ "$got_sha" != "$exp_sha" ]; then
					echo "BLOQUEIO DE SEGURANCA: SHA-256 mismatch for $asset (expected=$exp_sha got=$got_sha)." >&2
					rm -f "$tmp/$asset"
					exit 6
				fi
				echo "SHA-256 verified successfully: $got_sha"
			fi
			echo '{"state":"running","percent":75,"message":"3/4 Instalando nova versão '"$safe_latest_json"'..."}' >"$status"
			ark_install_package_file "$tmp/$asset" "$manager" "$asset"
			installed_after="$(ark_current_version)"
			echo "Installed version after update: $installed_after"
			clean_installed="$(normalize_version "$installed_after")"
			if [ "$allow_downgrade" -ne 1 ] && [ -n "$clean_latest" ] && version_gt "$clean_latest" "$clean_installed"; then
				echo "Update downloaded, but installed version remains older ($installed_after < $latest). Release asset may be outdated or rejected by package manager." >&2
				exit 4
			fi
			echo '{"state":"running","percent":90,"message":"4/4 Limpando caches e recarregando serviços web..."}' >"$status"
			# Limpa pacotes legados de speedtest se existirem
			if command -v apk >/dev/null 2>&1 && apk info -e speedtest-go >/dev/null 2>&1; then
				apk del speedtest-go >/dev/null 2>&1 || true
			fi
			rm -rf "${ARK_ROOT:-}/tmp/ark-speedtest" "${ARK_ROOT:-}/tmp/ark-speedtest-download"
			[ -x "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-theme" ] && "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-theme" >/dev/null 2>&1 || true
			[ -f "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-dhcp-sanitize" ] && /bin/sh "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-dhcp-sanitize" >/dev/null 2>&1 || true
			rm -f "${ARK_ROOT:-}/tmp/luci-indexcache" "${ARK_ROOT:-}/tmp"/ark-*.cache "${ARK_ROOT:-}/tmp"/ark-*-cache.json "${ARK_ROOT:-}/tmp"/ark-*-cache.ts 2>/dev/null || true
			rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /usr/sbin/ark-doctor ] && (/usr/sbin/ark-doctor --auto >/dev/null 2>&1 &) || true
			echo '{"state":"done","percent":100,"message":"Atualização concluída com sucesso! Versão '"$safe_latest_json"' ativa."}' >"$status"
			rm -f "$upd_pid_file" 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/rpcd ] && (sleep 1; /etc/init.d/rpcd reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		) >"$log" 2>&1 &
		echo $! > "$upd_pid_file"
		echo started
		;;
	manual-update-start)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/ark-router-self-update.status"
		log="${ARK_ROOT:-}/tmp/ark-router-self-update.log"
		upd_pid_file="${ARK_ROOT:-}/tmp/ark-router-self-update.pid"
		if grep -qE '("state":"running"|^running)' "$status" 2>/dev/null; then
			_upd_pid="$(cat "$upd_pid_file" 2>/dev/null || true)"
			if [ -n "$_upd_pid" ] && kill -0 "$_upd_pid" 2>/dev/null; then
				echo running; exit 0
			fi
			rm -f "$upd_pid_file" 2>/dev/null || true
		fi
		manager="$(ark_package_manager)"
		pkg_file="${2:-}"
		if [ -z "$pkg_file" ]; then
			case "$manager" in
				apk) [ -f "${ARK_ROOT:-}/tmp/upload.apk" ] && pkg_file="${ARK_ROOT:-}/tmp/upload.apk" ;;
				opkg) [ -f "${ARK_ROOT:-}/tmp/upload.ipk" ] && pkg_file="${ARK_ROOT:-}/tmp/upload.ipk" ;;
			esac
		fi
		case "$pkg_file" in
			"${ARK_ROOT:-}/tmp/upload.apk"|"${ARK_ROOT:-}/tmp/upload.ipk"|"${ARK_ROOT:-}/tmp/ark-manual-upload.apk"|"${ARK_ROOT:-}/tmp/ark-manual-upload.ipk") ;;
			*) echo "Caminho de upload manual bloqueado por seguranca (permitido apenas /tmp/upload.{apk,ipk})" >&2; exit 3 ;;
		esac
		[ -f "$pkg_file" ] && [ ! -L "$pkg_file" ] && [ -s "$pkg_file" ] || { echo "Arquivo de pacote invalido, symlink ou nao encontrado" >&2; exit 3; }
		echo '{"state":"running","percent":10,"message":"Iniciando instalação manual offline..."}' >"$status"
		(
			trap 'rc=$?; rm -f "$upd_pid_file" 2>/dev/null || true; [ $rc -ne 0 ] && echo "{\"state\":\"error\",\"percent\":0,\"message\":\"Falha na instalação manual do pacote.\"}" >"$status"' EXIT
			set -e
			echo '{"state":"running","percent":25,"message":"1/4 Criando backup de segurança do sistema..."}' >"$status"
			backup="${ARK_ROOT:-}/tmp/ark-router-before-self-update-$(date +%Y%m%d-%H%M%S).tar.gz"
			if command -v sysupgrade >/dev/null 2>&1; then ( umask 077 && sysupgrade -b "$backup" 2>/dev/null || true ); chmod 600 "$backup" 2>/dev/null || true; fi
			echo "Backup: $backup"
			echo '{"state":"running","percent":50,"message":"2/4 Verificando pacote e preparando instalação..."}' >"$status"
			echo "Arquivo: $pkg_file"
			echo '{"state":"running","percent":75,"message":"3/4 Instalando pacote com '"$manager"'..."}' >"$status"
			ark_install_package_file "$pkg_file" "$manager"
			rm -f "$pkg_file"
			installed_after="$(ark_current_version)"
			echo "Versão instalada: $installed_after"
			echo '{"state":"running","percent":90,"message":"4/4 Limpando caches e recarregando serviços web..."}' >"$status"
			if command -v apk >/dev/null 2>&1 && apk info -e speedtest-go >/dev/null 2>&1; then
				apk del speedtest-go >/dev/null 2>&1 || true
			fi
			rm -rf "${ARK_ROOT:-}/tmp/ark-speedtest" "${ARK_ROOT:-}/tmp/ark-speedtest-download"
			[ -x "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-theme" ] && "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-theme" >/dev/null 2>&1 || true
			[ -f "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-dhcp-sanitize" ] && /bin/sh "${ARK_ROOT:-}/etc/uci-defaults/99-ark-router-dhcp-sanitize" >/dev/null 2>&1 || true
			rm -f "${ARK_ROOT:-}/tmp/luci-indexcache" "${ARK_ROOT:-}/tmp"/ark-*.cache "${ARK_ROOT:-}/tmp"/ark-*-cache.json "${ARK_ROOT:-}/tmp"/ark-*-cache.ts 2>/dev/null || true
			rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /usr/sbin/ark-doctor ] && (/usr/sbin/ark-doctor --auto >/dev/null 2>&1 &) || true
			echo '{"state":"done","percent":100,"message":"Instalação concluída com sucesso! Versão '"$installed_after"' ativa."}' >"$status"
			rm -f "$upd_pid_file" 2>/dev/null || true
			[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/rpcd ] && (sleep 1; /etc/init.d/rpcd reload >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
		) >"$log" 2>&1 &
		echo $! > "$upd_pid_file"
		echo started
		;;
	language)
		case "$2" in
			pt-br) luci_lang="pt_br" ;;
			en) luci_lang="en" ;;
			es) luci_lang="es" ;;
			*) echo 'Idioma invalido' >&2; exit 2 ;;
		esac
		uci -q set equipe_dashboard.main=settings
		uci -q set "equipe_dashboard.main.language=$2"
		uci commit equipe_dashboard
		uci -q set "luci.main.lang=$luci_lang"
		uci commit luci
		rm -f "${ARK_ROOT:-}/tmp/luci-indexcache" 2>/dev/null || true
		rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null || true
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		echo ok
		;;
	title)
		title="$2"
		[ -n "$title" ] && [ "${#title}" -le 40 ] || { echo 'O nome deve ter entre 1 e 40 caracteres' >&2; exit 2; }
		printf '%s' "$title" | grep -q '[[:cntrl:]]' && { echo 'O nome contem caracteres de controle invalidos' >&2; exit 2; }
		uci -q set equipe_dashboard.main=settings
		uci -q set "equipe_dashboard.main.title=$title"
		uci commit equipe_dashboard
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		echo ok
		;;
	profile)
		target_mode="$2"
		[ -n "$target_mode" ] || target_mode="status"
		if [ "$target_mode" = status ]; then
			has_bk=0
			{ [ -f "${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz" ] || [ -f "${ARK_ROOT:-}/etc/config/ark_last_profile_backup.tar.gz" ]; } && has_bk=1
			printf '{"operation_profile":"%s","has_backup":%s}\n' "$(ark_operation_profile)" "$(bool "$has_bk")"
		elif [ "$target_mode" = restore ]; then
			_pr_bk="${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz"
			[ -f "$_pr_bk" ] || _pr_bk="${ARK_ROOT:-}/etc/config/ark_last_profile_backup.tar.gz"
			if [ -f "$_pr_bk" ]; then
				ark_tar_archive_is_safe "$_pr_bk" gz || exit 1
				if [ "$_pr_bk" = "${ARK_ROOT:-}/etc/config/ark_last_profile_backup.tar.gz" ]; then
					mkdir -p "${ARK_ROOT:-}/etc/ark-router" 2>/dev/null || true
					if mv -f "$_pr_bk" "${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz" 2>/dev/null; then
						_pr_bk="${ARK_ROOT:-}/etc/ark-router/ark_last_profile_backup.tar.gz"
						chmod 600 "$_pr_bk" 2>/dev/null || true
					fi
				fi
				_pr_has_net=0; _pr_has_wifi=0
				tar -tzf "$_pr_bk" 2>/dev/null | grep -q 'etc/config/network' && _pr_has_net=1
				tar -tzf "$_pr_bk" 2>/dev/null | grep -q 'etc/config/wireless' && _pr_has_wifi=1
				tar -xzf "$_pr_bk" -C "${ARK_ROOT:-/}"
				rm -f "${ARK_ROOT:-}/etc/config/ark_last_profile_backup.tar.gz" 2>/dev/null || true
				[ -z "${ARK_ROOT:-}" ] && [ "$_pr_has_net" = "1" ] && /etc/init.d/network reload >/dev/null 2>&1 || true
				[ -z "${ARK_ROOT:-}" ] && [ "$_pr_has_wifi" = "1" ] && (sleep 2; wifi reload) </dev/null >/dev/null 2>&1 &
				[ -z "${ARK_ROOT:-}" ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
				[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true
				command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
				command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
				rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
				printf '{"status":"restored","operation_profile":"%s"}\n' "$(ark_operation_profile)"
				[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/rpcd ] && (sleep 1; /etc/init.d/rpcd reload >/dev/null 2>&1 || /etc/init.d/rpcd restart >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
			else
				echo 'Nenhum backup anterior encontrado' >&2; exit 3
			fi
		else
			apply_operation_profile "$target_mode" || exit $?
			rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			printf '{"status":"ok","operation_profile":"%s","has_backup":true}\n' "$(ark_operation_profile)"
		fi
		;;
	appearance)
		case "$2" in auto|equipe|custom) ;; *) echo 'Modo de aparencia invalido' >&2; exit 2 ;; esac
		primary="${3:-#3b82f6}"; secondary="${4:-#8b5cf6}"
		printf '%s' "$primary" | grep -Eq '^#[0-9A-Fa-f]{6}$' || { echo 'Cor primaria invalida' >&2; exit 2; }
		printf '%s' "$secondary" | grep -Eq '^#[0-9A-Fa-f]{6}$' || { echo 'Cor secundaria invalida' >&2; exit 2; }
		uci -q set equipe_dashboard.main=settings
		uci -q set "equipe_dashboard.main.appearance=$2"
		uci -q set "equipe_dashboard.main.primary=$primary"
		uci -q set "equipe_dashboard.main.secondary=$secondary"
		uci commit equipe_dashboard
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		echo ok
		;;
	feature-hide)
		feature_package "$2" >/dev/null || { echo 'Recurso invalido' >&2; exit 2; }
		case "$3" in 0|1) ;; *) echo 'Preferencia invalida' >&2; exit 2 ;; esac
		uci -q set "equipe_dashboard.$2=feature"
		uci -q set "equipe_dashboard.$2.hidden=$3"
		uci commit equipe_dashboard
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		echo ok
		;;
	feature-toggle)
		ark_feature_toggle_internal "$2" "$3" || exit $?
		;;
	feature-remove)
		ark_feature_remove_internal "$2" || exit $?
		;;
	feature-dev-mode)
		val="$2"
		if [ -z "$val" ] || [ "$val" = "status" ]; then
			printf '{"dev_mode":%s,"show_uninstalled_menus":%s}\n' \
				"$(bool $(( $(uci -q get equipe_dashboard.main.dev_mode 2>/dev/null || echo 0) == 1 )))" \
				"$(bool $(( $(uci -q get equipe_dashboard.main.show_uninstalled_menus 2>/dev/null || echo 0) == 1 )))"
		else
			case "$val" in 1|on|true|enable) dm_v=1 ;; 0|off|false|disable) dm_v=0 ;; *) echo 'Valor invalido' >&2; exit 2 ;; esac
			uci -q set equipe_dashboard.main=settings
			uci -q set "equipe_dashboard.main.dev_mode=$dm_v"
			uci commit equipe_dashboard 2>/dev/null || true
			rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			printf '{"status":"ok","dev_mode":%s}\n' "$(bool "$dm_v")"
		fi
		;;
	feature-menu-policy)
		val="$2"
		if [ -z "$val" ] || [ "$val" = "status" ]; then
			printf '{"show_uninstalled_menus":%s}\n' \
				"$(bool $(( $(uci -q get equipe_dashboard.main.show_uninstalled_menus 2>/dev/null || echo 0) == 1 )))"
		else
			case "$val" in 1|on|true|show) mp_v=1 ;; 0|off|false|hide) mp_v=0 ;; *) echo 'Valor invalido' >&2; exit 2 ;; esac
			uci -q set equipe_dashboard.main=settings
			uci -q set "equipe_dashboard.main.show_uninstalled_menus=$mp_v"
			uci commit equipe_dashboard 2>/dev/null || true
			rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			printf '{"status":"ok","show_uninstalled_menus":%s}\n' "$(bool "$mp_v")"
		fi
		;;
	feature-enforce-policies)
		ark_enforce_saved_feature_policies
		echo ok
		;;
	post-upgrade-hygiene)
		ark_post_upgrade_hygiene "${2:-fix}"
		echo ok
		;;
	feature-install)
		key="$2"; package="$(feature_package "$key")" || { echo 'Recurso invalido' >&2; exit 2; }
		if [ "$key" = "irqbalance" ] && ark_has_native_hw_queues; then
			echo 'IRQ Balance is unnecessary and contraindicated on this hardware: interrupts and DMA rings are distributed natively in silicon.' >&2
			exit 4
		fi
		# STG-03: validar espaco Flash real antes de iniciar instalacao de ksmbd/wol
		if [ -z "${ARK_ROOT:-}" ] && { [ "$key" = "ksmbd" ] || [ "$key" = "wol" ]; }; then
			_fi_avail="$(df -Pk /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
			[ -n "$_fi_avail" ] || _fi_avail="$(df -Pk / 2>/dev/null | awk 'NR==2 {print $4}')"
			case "$_fi_avail" in ''|*[!0-9]*) _fi_avail=0 ;; esac
			if [ "$key" = "ksmbd" ] && [ "$_fi_avail" -lt 1200 ] 2>/dev/null; then
				echo "Espaco insuficiente na Flash para ksmbd (disponivel: $_fi_avail KB, minimo: 1200 KB)" >&2
				exit 3
			elif [ "$key" = "wol" ] && [ "$_fi_avail" -lt 200 ] 2>/dev/null; then
				echo "Espaco insuficiente na Flash para Wake-on-LAN (disponivel: $_fi_avail KB, minimo: 200 KB)" >&2
				exit 3
			fi
		fi
		uci -q set "equipe_dashboard.$key=feature" 2>/dev/null || true
		uci -q set "equipe_dashboard.$key.user_removed=0" 2>/dev/null || true
		uci -q set "equipe_dashboard.$key.user_disabled=0" 2>/dev/null || true
		uci -q set "equipe_dashboard.$key.enabled=1" 2>/dev/null || true
		uci commit equipe_dashboard 2>/dev/null || true
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-$key.status"; log="${ARK_ROOT:-}/tmp/equipe-dashboard-install-$key.log"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-$key.pid"
		if [ "$key" = speedtest ]; then feature_active "$key" && { echo done >"$status"; echo installed; exit 0; }
		elif [ "$key" = speedify ]; then feature_active "$key" && { echo done >"$status"; echo installed; exit 0; }
		elif [ "$key" = usteer ]; then
			if installed "$package"; then
				handle_wifi wifi-usteer-toggle 1 >/dev/null 2>&1 || true
				echo done >"$status"
				echo installed
				exit 0
			fi
		elif [ "$key" = nlbwmon ]; then
			if installed "$package"; then
				[ -x /etc/init.d/nlbwmon ] && { /etc/init.d/nlbwmon enable >/dev/null 2>&1 || true; /etc/init.d/nlbwmon restart >/dev/null 2>&1 || true; }
				echo done >"$status"; echo installed; exit 0
			fi
		elif [ "$key" = upnp ]; then
			if (is_fw4 && ark_upnp_is_legacy_iptables) || (is_fw3 && ark_upnp_is_legacy_nftables_on_fw3); then
				ark_migrate_upnp_variant
				echo done >"$status"; echo installed; exit 0
			elif installed "$package"; then
				[ -x /etc/init.d/miniupnpd ] && { /etc/init.d/miniupnpd enable >/dev/null 2>&1 || true; /etc/init.d/miniupnpd restart >/dev/null 2>&1 || true; }
				echo done >"$status"; echo installed; exit 0
			fi
		elif [ "$key" = adblock ]; then
			if installed "$package"; then
				[ -x /etc/init.d/adblock ] && { /etc/init.d/adblock enable >/dev/null 2>&1 || true; /etc/init.d/adblock restart >/dev/null 2>&1 || true; }
				echo done >"$status"; echo installed; exit 0
			fi
		elif [ "$key" = irqbalance ]; then
			if ark_has_native_hw_queues; then
				echo "Blocked: hardware distributes interrupts natively in silicon." >"$status"
				echo "Blocked: hardware distributes interrupts natively in silicon." >&2
				exit 4
			fi
			if installed "$package"; then
				[ -x /etc/init.d/irqbalance ] && { /etc/init.d/irqbalance enable >/dev/null 2>&1 || true; /etc/init.d/irqbalance restart >/dev/null 2>&1 || true; }
				echo done >"$status"; echo installed; exit 0
			fi
		elif [ "$key" = bridger ]; then
			if installed "$package"; then
				[ -f "${ARK_LIB_DIR}/hw-tune.sh" ] && . "${ARK_LIB_DIR}/hw-tune.sh" 2>/dev/null || true
				command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
				[ -x /etc/init.d/bridger ] && { /etc/init.d/bridger enable >/dev/null 2>&1 || true; /etc/init.d/bridger restart >/dev/null 2>&1 || true; }
				rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" 2>/dev/null || true
				echo done >"$status"; echo installed; exit 0
			fi
		elif [ "$key" = zram ]; then
			if [ -b /dev/zram0 ] || [ -f "/lib/modules/$(uname -r 2>/dev/null)/zram.ko" ] || modprobe zram num_devices=1 >/dev/null 2>&1; then
				echo done >"$status"; echo installed; exit 0
			fi
		else
			if installed "$package"; then
				ark_feature_toggle_internal "$key" 1 >/dev/null 2>&1 || true
				echo done >"$status"
				echo installed
				exit 0
			fi
		fi
		if [ "$(cat "$status" 2>/dev/null)" = running ] && [ -f "$pid_file" ]; then
			bg_pid="$(cat "$pid_file" 2>/dev/null)"
			if [ -n "$bg_pid" ] && kill -0 "$bg_pid" 2>/dev/null; then
				echo running; exit 0
			fi
		fi
		command -v apk >/dev/null 2>&1 || command -v opkg >/dev/null 2>&1 || { echo 'Gerenciador de pacotes indisponivel' >&2; exit 3; }
		echo running >"$status"
		(
			ok=1
			if [ "$key" = speedtest ]; then prepare_speedtest || ok=0
			elif [ "$key" = speedify ]; then speedify_install_auto_safe || ok=0
			elif [ "$key" = zerotier ]; then zerotier_enable || ok=0
			elif [ "$key" = wireguard ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && apk add wireguard-tools luci-proto-wireguard kmod-wireguard qrencode || ok=0
				else
					opkg update && opkg install wireguard-tools luci-proto-wireguard kmod-wireguard qrencode || ok=0
				fi
				killall -HUP netifd 2>/dev/null || true
			elif [ "$key" = adblock ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && (apk add adblock luci-app-adblock || apk add adblock) || ok=0
				else
					opkg update && (opkg install adblock luci-app-adblock || opkg install adblock) || ok=0
				fi
			elif [ "$key" = usteer ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && (apk add usteer luci-app-usteer || apk add usteer) || ok=0
					if apk info -e wpad-basic-mbedtls >/dev/null 2>&1 || apk info -e wpad-basic >/dev/null 2>&1; then
						apk add wpad-mbedtls || true
					fi
				else
					opkg update && (opkg install usteer luci-app-usteer || opkg install usteer) || ok=0
					if opkg list-installed 2>/dev/null | grep -q '^wpad-basic'; then
						opkg remove wpad-basic-mbedtls wpad-basic --force-depends 2>/dev/null || true
						opkg install wpad-mbedtls || true
					fi
				fi
				handle_wifi wifi-usteer-toggle 1 >/dev/null 2>&1 || true
			elif [ "$key" = upnp ] && is_fw4; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && apk add luci-app-upnp miniupnpd-nftables || ok=0
				else
					opkg update && opkg install luci-app-upnp miniupnpd-nftables || ok=0
				fi
			elif [ "$key" = ksmbd ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && (apk add ksmbd-server block-mount kmod-fs-ksmbd kmod-usb-storage kmod-usb-storage-uas kmod-fs-ext4 kmod-fs-exfat kmod-fs-vfat kmod-fs-ntfs3 e2fsprogs || apk add ksmbd-server block-mount kmod-fs-ksmbd kmod-usb-storage kmod-usb-storage-uas kmod-fs-ext4 kmod-fs-exfat kmod-fs-vfat e2fsprogs || apk add ksmbd-server kmod-fs-ksmbd) || ok=0
					apk add ksmbd-utils >/dev/null 2>&1 || true
				else
					ark_ensure_working_distfeeds 2>/dev/null || true
					opkg update && (opkg install ksmbd-server ksmbd-utils block-mount kmod-fs-ksmbd kmod-usb-storage kmod-usb-storage-uas kmod-fs-ext4 kmod-fs-exfat kmod-fs-vfat e2fsprogs || opkg install ksmbd-server block-mount kmod-fs-ksmbd kmod-usb-storage kmod-usb-storage-uas kmod-fs-ext4 kmod-fs-exfat kmod-fs-vfat e2fsprogs || opkg install ksmbd-server kmod-fs-ksmbd) || ok=0
				fi
				if [ "$ok" = "1" ]; then
					ksmbd_sync_shares 2>/dev/null || true
					if [ -x /etc/init.d/ksmbd ]; then
						/etc/init.d/ksmbd enable >/dev/null 2>&1 || true
						/etc/init.d/ksmbd restart >/dev/null 2>&1 || true
					fi
				fi
			elif [ "$key" = wol ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && apk add etherwake || ok=0
				else
					ark_ensure_working_distfeeds 2>/dev/null || true
					opkg update && opkg install etherwake || ok=0
				fi
			elif [ "$key" = mwan3 ]; then
				if command -v apk >/dev/null 2>&1; then
					{ apk update || true; } && ark_apk_add_mwan3 || ok=0
				else
					ark_ensure_working_distfeeds 2>/dev/null || true
					opkg update >/dev/null 2>&1 || true
					opkg install "$package" || ok=0
				fi
			elif command -v apk >/dev/null 2>&1; then
				apk update >/dev/null 2>&1 || true
				apk add "$package" || ok=0
			else
				ark_ensure_working_distfeeds 2>/dev/null || true
				opkg update >/dev/null 2>&1 || true
				opkg install "$package" || ok=0
			fi
			if [ "$key" = mwan3 ] && [ -x /etc/init.d/mwan3 ]; then
				/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
				/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
			elif [ "$key" = nlbwmon ] && [ -x /etc/init.d/nlbwmon ]; then
				/etc/init.d/nlbwmon enable >/dev/null 2>&1 || true
				/etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
			elif [ "$key" = upnp ] && [ -x /etc/init.d/miniupnpd ]; then
				/etc/init.d/miniupnpd enable >/dev/null 2>&1 || true
				/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
			elif [ "$key" = adblock ] && [ -x /etc/init.d/adblock ]; then
				/etc/init.d/adblock enable >/dev/null 2>&1 || true
				/etc/init.d/adblock restart >/dev/null 2>&1 || true
			elif [ "$key" = irqbalance ] && [ -x /etc/init.d/irqbalance ]; then
				if ark_has_native_hw_queues; then
					/etc/init.d/irqbalance stop >/dev/null 2>&1 || true
					/etc/init.d/irqbalance disable >/dev/null 2>&1 || true
					ok=0
				else
					/etc/init.d/irqbalance enable >/dev/null 2>&1 || true
					/etc/init.d/irqbalance restart >/dev/null 2>&1 || true
				fi
			elif [ "$key" = bridger ] && [ -x /etc/init.d/bridger ]; then
				[ -f "${ARK_LIB_DIR}/hw-tune.sh" ] && . "${ARK_LIB_DIR}/hw-tune.sh" 2>/dev/null || true
				command -v ark_hw_bridger_ensure_uplink >/dev/null 2>&1 && ark_hw_bridger_ensure_uplink 2>/dev/null || true
				/etc/init.d/bridger enable >/dev/null 2>&1 || true
				/etc/init.d/bridger restart >/dev/null 2>&1 || true
				rm -f "${ARK_ROOT:-}/tmp/ark-hw-cache.json" "${ARK_ROOT:-}/tmp/ark-hw-cache.ts" 2>/dev/null || true
			fi
			rm -f "$pid_file" "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			[ "$ok" = 1 ] && echo done >"$status" || echo error >"$status"
		) >"$log" 2>&1 &
		echo $! > "$pid_file"
		echo started
		;;
	feature-install-status)
		feature_package "$2" >/dev/null || { echo 'Recurso invalido' >&2; exit 2; }
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-$2.status"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-$2.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ]; then
			if [ -f "$pid_file" ]; then
				bg_pid="$(cat "$pid_file" 2>/dev/null)"
				if [ -n "$bg_pid" ] && ! kill -0 "$bg_pid" 2>/dev/null; then
					[ "$(cat "$status" 2>/dev/null)" = running ] && echo error >"$status"
					rm -f "$pid_file"
				fi
			else
				ps w 2>/dev/null | grep -E "apk|opkg|wget|curl|uclient-fetch|tar" | grep -vq grep || echo error >"$status"
			fi
		fi
		cat "$status" 2>/dev/null || echo idle
		;;
	feature-install-log)
		feature_package "$2" >/dev/null || { echo 'Recurso invalido' >&2; exit 2; }
		cat "${ARK_ROOT:-}/tmp/equipe-dashboard-install-$2.log" 2>/dev/null
		;;
	feature-install-missing)
		mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.status"; log="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.log"
		stage_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.stage"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ] && [ -f "$pid_file" ]; then
			bg_pid="$(cat "$pid_file" 2>/dev/null)"
			if [ -n "$bg_pid" ] && kill -0 "$bg_pid" 2>/dev/null; then
				echo running; exit 0
			fi
		fi
		command -v apk >/dev/null 2>&1 || command -v opkg >/dev/null 2>&1 || { echo 'Gerenciador de pacotes indisponivel' >&2; exit 3; }
		keys=''
		for key in $(bulk_feature_keys); do
			feature_missing_installable "$key" && keys="$keys $key"
		done
		if [ -z "$keys" ]; then
			echo done >"$status"
			printf '{"stage":"done","step":1,"total":1,"percent":100,"message":"Todos os recursos leves já estavam instalados.","package":""}\n' >"$stage_file"
			echo installed; exit 0
		fi
		echo running >"$status"
		(
			ok=1
			key_count=$(echo "$keys" | wc -w)
			total_steps=$((key_count + 2))
			curr_step=1
			printf '{"stage":"update","step":%d,"total":%d,"percent":10,"message":"Atualizando índice de pacotes...","package":""}\n' "$curr_step" "$total_steps" > "$stage_file"
			echo "Instalando recursos:$keys"
			if command -v apk >/dev/null 2>&1; then apk update || true
			else opkg update || ok=0
			fi
			for key in $keys; do
				curr_step=$((curr_step + 1))
				package="$(feature_package "$key")" || { echo "Recurso invalido: $key"; ok=0; continue; }
				uci -q set "equipe_dashboard.$key=feature" 2>/dev/null || true
				uci -q set "equipe_dashboard.$key.user_removed=0" 2>/dev/null || true
				uci -q set "equipe_dashboard.$key.user_disabled=0" 2>/dev/null || true
				uci commit equipe_dashboard 2>/dev/null || true
				pct=$(( 15 + ((curr_step - 1) * 75 / key_count) ))
				[ "$pct" -gt 92 ] && pct=92
				printf '{"stage":"installing","step":%d,"total":%d,"percent":%d,"message":"Instalando %s (%s)...","package":"%s","key":"%s"}\n' "$curr_step" "$total_steps" "$pct" "$key" "$package" "$package" "$key" > "$stage_file"
				echo "==> $key ($package)"
				if [ "$key" = speedtest ]; then
					prepare_speedtest || ok=0
				elif [ "$key" = upnp ]; then
					if (is_fw4 && ark_upnp_is_legacy_iptables) || (is_fw3 && ark_upnp_is_legacy_nftables_on_fw3); then
						ark_migrate_upnp_variant || ok=0
					elif is_fw4; then
						if command -v apk >/dev/null 2>&1; then
							installed "$package" || apk add luci-app-upnp miniupnpd-nftables || ok=0
						else
							installed "$package" || opkg install luci-app-upnp miniupnpd-nftables || ok=0
						fi
					elif command -v apk >/dev/null 2>&1; then
						installed "$package" || apk add "$package" || ok=0
					else
						installed "$package" || opkg install "$package" || ok=0
					fi
				elif [ "$key" = mwan3 ]; then
					if command -v apk >/dev/null 2>&1; then
						installed "$package" || ark_apk_add_mwan3 || ok=0
					else
						installed "$package" || opkg install "$package" || ok=0
					fi
				elif command -v apk >/dev/null 2>&1; then
					installed "$package" || apk add "$package" || ok=0
				else
					installed "$package" || opkg install "$package" || ok=0
				fi
				if [ "$key" = mwan3 ] && [ -x /etc/init.d/mwan3 ]; then
					# Prevent unconfigured mwan3 from blackholing single-WAN connections during bulk install
					/etc/init.d/mwan3 stop >/dev/null 2>&1 || true
					/etc/init.d/mwan3 disable >/dev/null 2>&1 || true
				fi
			done
			rm -f "$pid_file" "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
			if [ "$ok" = 1 ]; then
				echo done >"$status"
				printf '{"stage":"done","step":%d,"total":%d,"percent":100,"message":"Todos os recursos foram instalados com sucesso!","package":""}\n' "$total_steps" "$total_steps" > "$stage_file"
			else
				echo error >"$status"
				printf '{"stage":"error","step":%d,"total":%d,"percent":%d,"message":"Ocorreu uma falha durante a instalação. Verifique o log.","package":""}\n' "$curr_step" "$total_steps" "$pct" > "$stage_file"
			fi
		) >"$log" 2>&1 &
		echo $! > "$pid_file"
		echo started
		;;
	feature-install-missing-status)
		status="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.status"
		pid_file="${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.pid"
		if [ "$(cat "$status" 2>/dev/null)" = running ]; then
			if [ -f "$pid_file" ]; then
				bg_pid="$(cat "$pid_file" 2>/dev/null)"
				if [ -n "$bg_pid" ] && ! kill -0 "$bg_pid" 2>/dev/null; then
					[ "$(cat "$status" 2>/dev/null)" = running ] && echo error >"$status"
					rm -f "$pid_file"
				fi
			else
				ps w 2>/dev/null | grep -E "apk|opkg|wget|curl|uclient-fetch|tar" | grep -vq grep || echo error >"$status"
			fi
		fi
		cat "$status" 2>/dev/null || echo idle
		;;
	feature-install-missing-log)
		cat "${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.log" 2>/dev/null
		;;
	feature-install-missing-stage)
		if [ -f "${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.stage" ]; then
			cat "${ARK_ROOT:-}/tmp/equipe-dashboard-install-missing.stage" 2>/dev/null
		elif [ -f /tmp/equipe-dashboard-install-missing.stage ]; then
			cat /tmp/equipe-dashboard-install-missing.stage 2>/dev/null
		else
			printf '{"stage":"idle","step":0,"total":0,"percent":0,"message":""}\n'
		fi
		;;
	cleanup-status)
		cleanup_status_json
		;;
	cleanup-apply)
		shift
		cleanup_apply_keys "$@"
		;;
	theme)
		target="$2"
		valid_theme_name "$target" || { echo 'Tema invalido' >&2; exit 2; }
		case "$target" in
			ark)
				[ -d "${ARK_ROOT:-}/www/luci-static/ark" ] || { echo 'Tema ARK nao encontrado' >&2; exit 3; }
				uci -q set luci.main.mediaurlbase='/luci-static/ark'
				uci -q set luci.themes.ARK='/luci-static/ark'
				uci -q set equipe_dashboard.main.theme_customized='1'
				uci -q set equipe_dashboard.main.user_theme='ark'
				uci -q set luci.main.theme_customized='1'
				uci -q set luci.main.user_theme='ark'
				uci commit luci
				uci commit equipe_dashboard 2>/dev/null || true
				rm -f "${ARK_ROOT:-}/tmp/luci-indexcache"
				rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null
				rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
				echo ok
				;;
			bootstrap)
				[ -d "${ARK_ROOT:-}/www/luci-static/bootstrap" ] || { echo 'Tema Bootstrap nao encontrado' >&2; exit 3; }
				uci -q set luci.main.mediaurlbase='/luci-static/bootstrap'
				uci -q set equipe_dashboard.main.theme_customized='1'
				uci -q set equipe_dashboard.main.user_theme='bootstrap'
				uci -q set luci.main.theme_customized='1'
				uci -q set luci.main.user_theme='bootstrap'
				uci commit luci
				uci commit equipe_dashboard 2>/dev/null || true
				rm -f "${ARK_ROOT:-}/tmp/luci-indexcache"
				rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null
				rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
				echo ok
				;;
			*)
				if [ -d "${ARK_ROOT:-}/www/luci-static/$target" ]; then
					uci -q set luci.main.mediaurlbase="/luci-static/$target"
					uci -q set equipe_dashboard.main.theme_customized='1'
					uci -q set equipe_dashboard.main.user_theme="$target"
					uci -q set luci.main.theme_customized='1'
					uci -q set luci.main.user_theme="$target"
					uci commit luci
					uci commit equipe_dashboard 2>/dev/null || true
					rm -f "${ARK_ROOT:-}/tmp/luci-indexcache"
					rm -rf "${ARK_ROOT:-}/tmp/luci-modulecache/"* 2>/dev/null
					rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
					echo ok
				else
					echo 'Tema invalido' >&2; exit 2
				fi
				;;
		esac
		;;
	card-state-save)
		card_id="$2"
		card_val="$3"
		if [ -n "$card_id" ]; then
			uci -q get equipe_dashboard.main >/dev/null || uci -q set equipe_dashboard.main=settings
			current_states="$(uci -q get equipe_dashboard.main.card_states 2>/dev/null || true)"
			new_states=""
			if [ -z "$card_val" ] && [ "${card_id#*:}" != "$card_id" ]; then
				new_states="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_:,')"
			else
				card_id="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_')"
				[ "$card_val" = "1" ] || card_val="0"
				found=0
				old_ifs="$IFS"
				IFS=','
				for pair in $current_states; do
					k="${pair%%:*}"
					if [ "$k" = "$card_id" ]; then
						[ -n "$new_states" ] && new_states="${new_states},"
						new_states="${new_states}${card_id}:${card_val}"
						found=1
					elif [ -n "$k" ]; then
						[ -n "$new_states" ] && new_states="${new_states},"
						new_states="${new_states}${pair}"
					fi
				done
				IFS="$old_ifs"
				if [ "$found" -eq 0 ]; then
					[ -n "$new_states" ] && new_states="${new_states},"
					new_states="${new_states}${card_id}:${card_val}"
				fi
			fi
			uci -q set "equipe_dashboard.main.card_states=$new_states"
			uci commit equipe_dashboard 2>/dev/null || true
			echo ok
		else
			echo "error: missing card_id" >&2
			exit 1
		fi
		;;
	card-state-get)
		card_id="$2"
		current_states="$(uci -q get equipe_dashboard.main.card_states 2>/dev/null || true)"
		if [ -n "$card_id" ]; then
			card_id="$(printf '%s' "$card_id" | tr -cd 'a-zA-Z0-9_')"
			found=""
			old_ifs="$IFS"
			IFS=','
			for pair in $current_states; do
				k="${pair%%:*}"
				v="${pair#*:}"
				if [ "$k" = "$card_id" ]; then
					found="$v"
					break
				fi
			done
			IFS="$old_ifs"
			echo "$found"
		else
			printf '{'
			first=1
			old_ifs="$IFS"
			IFS=','
			for pair in $current_states; do
				k="${pair%%:*}"
				v="${pair#*:}"
				if [ -n "$k" ]; then
					[ "$first" -eq 0 ] && printf ','
					first=0
					printf '"%s":%s' "$k" "${v:-0}"
				fi
			done
			IFS="$old_ifs"
			printf '}\n'
		fi
		;;
	esac
}
