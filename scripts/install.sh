#!/bin/sh
set -eu

REPO="${ARK_ROUTER_REPO:-${ARC_ROUTER_REPO:-Despensativo/ark-router}}"
BRANCH="${ARK_ROUTER_BRANCH:-main}"
MODE="${ARK_ROUTER_INSTALL_MODE:-${INSTALL_MODE:-auto}}"
PROFILE="${ARK_ROUTER_PROFILE:-auto}"
TMP_DIR="${TMPDIR:-/tmp}"
ARK_ROOT="${ARK_ROOT:-}"
DRY_RUN="${DRY_RUN:-0}"
FULL_MIN_RAM_KB="${ARK_ROUTER_FULL_MIN_RAM_KB:-480000}"
FULL_MIN_OVERLAY_KB="${ARK_ROUTER_FULL_MIN_OVERLAY_KB:-35000}"
LITE_MIN_OVERLAY_KB="${ARK_ROUTER_LITE_MIN_OVERLAY_KB:-3500}"
LITE_WARN_OVERLAY_KB="${ARK_ROUTER_LITE_WARN_OVERLAY_KB:-6000}"
BASE_URL="${ARK_ROUTER_BASE_URL:-https://github.com/$REPO/releases/latest/download}"
SOURCE_URL="${ARK_ROUTER_SOURCE_URL:-https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH}"

if [ "$(id -u 2>/dev/null || echo 1)" != 0 ]; then
	echo "ARK Router installer must run as root on the OpenWrt router." >&2
	exit 1
fi

run() {
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: $*"
	else
		"$@"
	fi
}

manager() {
	case "${ARK_ROUTER_PACKAGE_MANAGER:-}" in
		apk|opkg) echo "$ARK_ROUTER_PACKAGE_MANAGER"; return 0 ;;
		"") ;;
		*) echo "Invalid ARK_ROUTER_PACKAGE_MANAGER: $ARK_ROUTER_PACKAGE_MANAGER. Use apk or opkg." >&2; return 2 ;;
	esac
	if command -v apk >/dev/null 2>&1; then echo apk
	elif command -v opkg >/dev/null 2>&1; then echo opkg
	else echo none
	fi
}

cpu_arch() {
	v="$(uname -m 2>/dev/null || true)"
	[ -n "$v" ] && echo "$v" || echo "unknown"
}

cpu_bitness() {
	case "$(cpu_arch)" in
		aarch64*|arm64*|x86_64*|amd64*|mips64*|riscv64*|ppc64*) echo "64" ;;
		*) echo "32" ;;
	esac
}

can_run_aarch64() {
	case "$(cpu_arch)" in
		aarch64*|arm64*) return 0 ;;
		*) return 1 ;;
	esac
}

mem_total_kb() {
	v="$(awk '/^MemTotal:/ {print $2; exit}' "$ARK_ROOT/proc/meminfo" 2>/dev/null || true)"
	[ -n "$v" ] && echo "$v" || echo 0
}

overlay_avail_kb() {
	v="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4; exit}' || true)"
	[ -n "$v" ] && echo "$v" || echo 0
}

check_storage_safety() {
	target="$1"
	avail="$(overlay_avail_kb)"
	[ -n "$avail" ] || avail=0
	# If /overlay is not mounted or returns 0, df might be in a rootfs-only or ramfs environment (e.g. x86 full disk)
	[ "$avail" -gt 0 ] || return 0

	case "$target" in
		full)
			if ! can_run_aarch64; then
				echo "WARNING: CPU architecture is $(cpu_arch) ($(cpu_bitness)-bit), not AArch64 64-bit." >&2
				echo "The Full profile contains pre-bundled 64-bit AArch64 binaries which cannot run on this CPU." >&2
				echo "Recommend using the Lite profile instead: ARK_ROUTER_PROFILE=lite" >&2
			fi
			if [ "$avail" -lt "$FULL_MIN_OVERLAY_KB" ]; then
				echo "ERROR: Insufficient /overlay space for Full profile." >&2
				echo "Required: at least $((FULL_MIN_OVERLAY_KB / 1024)) MB free. Available: $((avail / 1024)) MB." >&2
				echo "ARK Router Full includes heavy binaries (like speedtest-go and zerotier) which will exhaust your storage." >&2
				echo "Please use the Lite profile instead: ARK_ROUTER_PROFILE=lite" >&2
				return 1
			fi
			;;
		lite)
			if [ "$avail" -lt "$LITE_MIN_OVERLAY_KB" ]; then
				echo "ERROR: Insufficient /overlay space for ARK Router Lite." >&2
				echo "Required: at least $((LITE_MIN_OVERLAY_KB / 1024)) MB free. Available: $((avail / 1024)) MB." >&2
				echo "Installing now would exhaust flash storage and risk corrupting LuCI and UCI settings." >&2
				echo "Please remove unused packages or free up space before installing." >&2
				return 1
			fi
			if [ "$avail" -lt "$LITE_WARN_OVERLAY_KB" ]; then
				echo "WARNING: Limited /overlay space detected ($((avail / 1024)) MB free)." >&2
				echo "This is typical for 16MB SPI flash routers (e.g. Cudy WR3000, D-Link DGL-5500)." >&2
				echo "ARK Router Lite will install (~1.8 MB), but avoid installing heavy optional packages afterwards." >&2
			fi
			;;
	esac
	return 0
}

best_profile() {
	ram="$(mem_total_kb)"; [ -n "$ram" ] || ram=0
	overlay="$(overlay_avail_kb)"; [ -n "$overlay" ] || overlay=0

	# Never auto-select Full profile on 32-bit or non-AArch64 CPU,
	# even if the router has massive RAM/storage, because Full bundles 64-bit AArch64 binaries.
	if ! can_run_aarch64; then
		echo lite
		return 0
	fi

	if [ "$ram" -ge "$FULL_MIN_RAM_KB" ] && [ "$overlay" -ge "$FULL_MIN_OVERLAY_KB" ]; then
		echo full
	else
		echo lite
	fi
}

installed_profile() {
	pm="$(manager)"
	case "$pm" in
		apk)
			apk info -e luci-app-ark-router-full >/dev/null 2>&1 && { echo full; return 0; }
			apk info -e luci-app-ark-router >/dev/null 2>&1 && { echo lite; return 0; }
			;;
		opkg)
			opkg status luci-app-ark-router-full 2>/dev/null | grep -q '^Status:.* installed' && { echo full; return 0; }
			opkg status luci-app-ark-router 2>/dev/null | grep -q '^Status:.* installed' && { echo lite; return 0; }
			;;
	esac
	return 1
}

restart_luci() {
	[ "$DRY_RUN" = 1 ] && return 0
	rm -f "$ARK_ROOT/tmp/luci-indexcache" "$ARK_ROOT/tmp/ark-"*.cache "$ARK_ROOT/tmp/ark-"*-cache.json "$ARK_ROOT/tmp/ark-"*-cache.ts 2>/dev/null || true
	rm -rf "$ARK_ROOT/tmp/luci-modulecache" 2>/dev/null || true
	[ -n "$ARK_ROOT" ] && return 0
	if [ "$(uci -q get equipe_dashboard.history.user_disabled 2>/dev/null || echo 0)" != "1" ] && [ "$(uci -q get equipe_dashboard.history.user_removed 2>/dev/null || echo 0)" != "1" ]; then
		[ -x /etc/init.d/equipe-traffic-history ] && /etc/init.d/equipe-traffic-history enable >/dev/null 2>&1 || true
		[ -x /etc/init.d/equipe-traffic-history ] && /etc/init.d/equipe-traffic-history restart >/dev/null 2>&1 || true
	fi
	[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control feature-enforce-policies >/dev/null 2>&1 || true
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart >/dev/null 2>&1 || true
	[ -x /etc/init.d/uhttpd ] && /etc/init.d/uhttpd restart >/dev/null 2>&1 || true
}

verify_ark_installed() {
	[ -x "$ARK_ROOT/usr/sbin/equipe-dashboard-control" ] && \
	[ -f "$ARK_ROOT/usr/lib/ark/common.sh" ] && \
	[ -f "$ARK_ROOT/usr/share/ark-router/VERSION" ]
}

cleanup_stale_ipk_root_artifacts() {
	if [ -f "$ARK_ROOT/debian-binary" ] && [ -f "$ARK_ROOT/data.tar.gz" ] && [ -f "$ARK_ROOT/control.tar.gz" ]; then
		rm -f "$ARK_ROOT/debian-binary" "$ARK_ROOT/data.tar.gz" "$ARK_ROOT/control.tar.gz" 2>/dev/null || true
	fi
}

is_qsdk_hybrid() {
	[ -d "$ARK_ROOT/sys/module/qca_nss_ecm" ] && return 0
	[ -d "$ARK_ROOT/sys/kernel/debug/ecm" ] && return 0
	grep -q "qcawificfg80211" "$ARK_ROOT/etc/config/wireless" 2>/dev/null && return 0
	if grep -q "QSDK ABI protection" "$ARK_ROOT/etc/opkg/distfeeds.conf" 2>/dev/null; then
		return 0
	fi
	if grep -q "19.07-SNAPSHOT" "$ARK_ROOT/etc/opkg/distfeeds.conf" "$ARK_ROOT/etc/opkg/distfeeds.conf.orig" 2>/dev/null; then
		case "$(uname -r 2>/dev/null || true)" in
			5.*|6.*) return 0 ;;
		esac
	fi
	if [ -f "$ARK_ROOT/etc/version" ] && grep -q '^T7_' "$ARK_ROOT/etc/version" 2>/dev/null; then
		return 0
	fi
	return 1
}

warn_qsdk_t7_preflight() {
	is_qsdk_hybrid || return 0
	if [ -f "$ARK_ROOT/ini/internal/QCN9224_i.ini" ] && grep -Eq '^[[:space:]]*dp_mlo_reo_rings_map[[:space:]]*=[[:space:]]*0x7' "$ARK_ROOT/ini/internal/QCN9224_i.ini" 2>/dev/null; then
		echo "Aviso QSDK/T7: dp_mlo_reo_rings_map=0x7 detectado em /ini/internal/QCN9224_i.ini (recomendado =0 para prevenir panic MLO/Q6 no boot)." >&2
	fi
	if [ -f "$ARK_ROOT/etc/sysctl.conf" ] && ! grep -Eq '^[[:space:]]*kernel\.panic[[:space:]]*=[[:space:]]*0' "$ARK_ROOT/etc/sysctl.conf" 2>/dev/null; then
		echo "Aviso QSDK/T7: kernel.panic=0 nao encontrado em /etc/sysctl.conf (recomendado para conter panics sem boot loop)." >&2
	fi
	if [ -x "$ARK_ROOT/etc/init.d/lighttpd" ] && ls "$ARK_ROOT"/etc/rc.d/S*lighttpd >/dev/null 2>&1; then
		echo "Aviso QSDK/T7: lighttpd OEM habilitado nas portas 80/443; desative lighttpd/monitord antes de expor uhttpd na porta 80." >&2
	fi
	if [ -x "$ARK_ROOT/etc/init.d/predator_dev" ] && ls "$ARK_ROOT"/etc/rc.d/S*predator_dev >/dev/null 2>&1; then
		echo "Aviso QSDK/T7: predator_dev ativo (dual-boot failsafe <75s pode alternar slots A/B se ocorrer queda no boot)." >&2
	fi
}

prepare_opkg_environment() {
	[ "$DRY_RUN" = 1 ] && return 0
	distfeeds="$ARK_ROOT/etc/opkg/distfeeds.conf"
	status_file="$ARK_ROOT/usr/lib/opkg/status"
	info_dir="$ARK_ROOT/usr/lib/opkg/info"

	# Heal broken 19.07-SNAPSHOT feeds on ARMv7 Qualcomm QSDK routers (e.g. Acer Predator Connect T7)
	# Protecao ABI QSDK: mantem openwrt_base (Linux 4.14) comentado para impedir sobrescrita de libubox/libuci/wpad/uhttpd/procd.
	if [ -f "$distfeeds" ] && grep -q "19.07-SNAPSHOT" "$distfeeds" 2>/dev/null; then
		is_qsdk_armv7=0
		case "$(cpu_arch)" in
			armv7*) is_qsdk_armv7=1 ;;
			*) grep -q "arm_cortex-a7_neon-vfpv4" "$distfeeds" "$status_file" 2>/dev/null && is_qsdk_armv7=1 ;;
		esac
		if [ "$is_qsdk_armv7" = 1 ]; then
			[ -f "${distfeeds}.orig" ] || cp "$distfeeds" "${distfeeds}.orig" 2>/dev/null || true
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
	warn_qsdk_t7_preflight
	# Migrate dead EOL 19.07.x downloads.openwrt.org (HTTP 503) to archive.openwrt.org (HTTP 200)
	if [ -f "$distfeeds" ] && grep -q "downloads\.openwrt\.org/releases/19\.07\." "$distfeeds" 2>/dev/null; then
		[ -f "${distfeeds}.orig" ] || cp "$distfeeds" "${distfeeds}.orig" 2>/dev/null || true
		sed 's|downloads\.openwrt\.org/releases/19\.07\.|archive.openwrt.org/releases/19.07.|g' "$distfeeds" > "${distfeeds}.tmp" 2>/dev/null && mv -f "${distfeeds}.tmp" "$distfeeds" 2>/dev/null || rm -f "${distfeeds}.tmp" 2>/dev/null || true
	fi

	# Compatibility stub when sch_cake.ko is prebuilt in vendor kernel rootfs (e.g. Acer T7 QSDK Kernel 5.4)
	krel="$(uname -r 2>/dev/null || true)"
	if [ -n "$krel" ] && [ -f "$ARK_ROOT/lib/modules/$krel/sch_cake.ko" ] && [ -f "$status_file" ]; then
		if ! grep -q "^Package: kmod-sched-cake$" "$status_file" 2>/dev/null; then
			pkg_arch="$(awk '/^Architecture: / && $2 != "all" {print $2; exit}' "$status_file" 2>/dev/null || true)"
			[ -n "$pkg_arch" ] || pkg_arch="arm_cortex-a7_neon-vfpv4"
			cat << EOF >> "$status_file"

Package: kmod-sched-cake
Version: ${krel}-1
Depends: kmod-sched
Status: install user installed
Architecture: ${pkg_arch}
Installed-Time: $(date +%s 2>/dev/null || echo 1741683461)
EOF
			mkdir -p "$info_dir" 2>/dev/null || true
			touch "$info_dir/kmod-sched-cake.list" 2>/dev/null || true
		fi
	fi
}

ensure_ark_exec_perms() {
	for p in \
		"$ARK_ROOT/usr/sbin/equipe-dashboard-control" \
		"$ARK_ROOT/usr/sbin/ark-doctor" \
		"$ARK_ROOT/usr/sbin/equipe-traffic-history" \
		"$ARK_ROOT/usr/sbin/ark-autowan-daemon" \
		"$ARK_ROOT/usr/sbin/ark-"* \
		"$ARK_ROOT/usr/sbin/starlink-"* \
		"$ARK_ROOT/usr/lib/ark/ark-control" \
		"$ARK_ROOT/usr/lib/ark/"*.sh \
		"$ARK_ROOT/usr/lib/ark/"*.uc \
		"$ARK_ROOT/usr/lib/ark/modules/"*.sh \
		"$ARK_ROOT/usr/lib/sqm/"*.qos \
		"$ARK_ROOT/etc/ppp/ip-up.d/"* \
		"$ARK_ROOT/usr/libexec/ark-"* \
		"$ARK_ROOT/www/cgi-bin/ark-"* \
		"$ARK_ROOT/etc/init.d/equipe-"* \
		"$ARK_ROOT/etc/init.d/ark-"* \
		"$ARK_ROOT/etc/init.d/starlink-"* \
		"$ARK_ROOT/etc/hotplug.d/iface/"* \
		"$ARK_ROOT/etc/hotplug.d/net/"* \
		"$ARK_ROOT/etc/hotplug.d/firewall/"* \
		"$ARK_ROOT/etc/uci-defaults/99-ark-router-"* \
		"$ARK_ROOT/lib/netifd/proto/"*.sh; do
		[ -f "$p" ] && chmod 0755 "$p" 2>/dev/null || true
	done
	for p in \
		"$ARK_ROOT/usr/share/ark-router/VERSION" \
		"$ARK_ROOT/usr/share/luci/menu.d/"*.json \
		"$ARK_ROOT/usr/share/rpcd/acl.d/"*.json; do
		[ -f "$p" ] && chmod 0644 "$p" 2>/dev/null || true
	done
	if [ -z "$ARK_ROOT" ]; then
		chown -R root:root /usr/share/luci/ /usr/share/rpcd/ /www/luci-static/ark /www/luci-static/resources/view/equipe-dashboard /usr/lib/ark /usr/sbin/equipe-dashboard-control 2>/dev/null || true
		chmod -R a+rX /www/luci-static/ark /www/luci-static/resources/view/equipe-dashboard /usr/share/luci/menu.d /usr/share/rpcd/acl.d 2>/dev/null || true
	fi
}

apply_ark_postinstall_setup() {
	ensure_ark_exec_perms
	[ -n "$ARK_ROOT" ] && return 0
	rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
	for svc in ark-safe-shutdown ark-zerotier-ram ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-port-ledd equipe-traffic-history ark-netwatch; do
		[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" enable >/dev/null 2>&1 || true
	done
	for svc in ark-zerotier-ram ark-firewall-guard ark-hardware-tune; do
		[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" start >/dev/null 2>&1 || true
	done
	[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd restart >/dev/null 2>&1 || true
	for uci_def in 99-ark-router-theme 99-ark-router-upnp 99-ark-router-leds 99-ark-router-uhttpd 99-ark-router-dhcp-sanitize; do
		[ -f "/etc/uci-defaults/$uci_def" ] && /bin/sh "/etc/uci-defaults/$uci_def" >/dev/null 2>&1 || true
	done
}

extract_and_install_package() {
	pkg_file="$1"
	abs_pkg="$pkg_file"
	case "$abs_pkg" in
		/*) ;;
		*) abs_pkg="$(pwd)/$abs_pkg" ;;
	esac
	stage_wrap="$TMP_DIR/ark-install-wrap"
	stage_unpack="$TMP_DIR/ark-install-unpack"
	stage_control="$TMP_DIR/ark-install-control"
	rm -rf "$stage_wrap" "$stage_unpack" "$stage_control"
	mkdir -p "$stage_wrap" "$stage_unpack" "$stage_control"

	cleanup_stale_ipk_root_artifacts

	unpacked_outer=0
	if tar -xzf "$abs_pkg" -C "$stage_wrap" 2>/dev/null; then
		unpacked_outer=1
	elif tar -xf "$abs_pkg" -C "$stage_wrap" 2>/dev/null; then
		unpacked_outer=1
	elif command -v ar >/dev/null 2>&1 && ar t "$abs_pkg" >/dev/null 2>&1; then
		(cd "$stage_wrap" && ar x "$abs_pkg" 2>/dev/null) && unpacked_outer=1 || unpacked_outer=0
	fi

	if [ "$unpacked_outer" -ne 1 ]; then
		rm -rf "$stage_wrap" "$stage_unpack" "$stage_control"
		return 1
	fi

	data_file=""
	for cand in "$stage_wrap/data.tar.gz" "$stage_wrap/data.tar.xz" "$stage_wrap/data.tar"; do
		if [ -f "$cand" ]; then
			data_file="$cand"
			break
		fi
	done

	if [ -n "$data_file" ]; then
		tar -xzf "$data_file" -C "$stage_unpack" 2>/dev/null || \
		tar -xf "$data_file" -C "$stage_unpack" 2>/dev/null || {
			rm -rf "$stage_wrap" "$stage_unpack" "$stage_control"
			return 1
		}
		for ctrl in "$stage_wrap/control.tar.gz" "$stage_wrap/control.tar.xz" "$stage_wrap/control.tar"; do
			if [ -f "$ctrl" ]; then
				tar -xzf "$ctrl" -C "$stage_control" 2>/dev/null || \
				tar -xf "$ctrl" -C "$stage_control" 2>/dev/null || true
				break
			fi
		done
	else
		cp -R "$stage_wrap"/. "$stage_unpack"/ 2>/dev/null || {
			rm -rf "$stage_wrap" "$stage_unpack" "$stage_control"
			return 1
		}
	fi
	rm -rf "$stage_wrap"

	if [ ! -d "$stage_unpack/usr" ] && [ ! -d "$stage_unpack/etc" ] && [ ! -d "$stage_unpack/www" ]; then
		echo "Error: Package archive did not contain a valid ARK Router rootfs payload." >&2
		rm -rf "$stage_unpack" "$stage_control"
		return 1
	fi

	rm -f "$stage_unpack/.PKGINFO" "$stage_unpack/.post-install" "$stage_unpack/.control"* \
	      "$stage_unpack/debian-binary" "$stage_unpack/data.tar"* "$stage_unpack/control.tar"* 2>/dev/null || true
	preserve_existing_configs "$stage_unpack"
	copy_tree "$stage_unpack" "${ARK_ROOT:-/}"
	ensure_ark_exec_perms

	if [ -f "$stage_control/postinst" ]; then
		if [ -z "$ARK_ROOT" ] || [ "${ARK_INSTALL_ALLOW_SANDBOX_POSTINST:-0}" = "1" ]; then
			sh "$stage_control/postinst" >/dev/null 2>&1 || true
		fi
	else
		apply_ark_postinstall_setup
	fi
	rm -rf "$stage_unpack" "$stage_control"

	if ! verify_ark_installed; then
		echo "Error: Extracted package failed post-install verification." >&2
		return 1
	fi
	return 0
}

can_download_https() {
	# 1. Test wget (uclient-fetch or GNU wget)
	if command -v wget >/dev/null 2>&1; then
		err="$(wget --no-check-certificate -q -O /dev/null -T 2 https://127.0.0.1 2>&1 || true)"
		case "$err" in
			*"SSL support not available"*|*"not supported"*) ;;
			*) return 0 ;;
		esac
	fi
	# 2. Test curl
	if command -v curl >/dev/null 2>&1; then
		if curl -V 2>/dev/null | grep -qi "https"; then
			return 0
		fi
	fi
	# 3. Test uclient-fetch directly
	if command -v uclient-fetch >/dev/null 2>&1; then
		err="$(uclient-fetch --no-check-certificate -q -O /dev/null -T 2 https://127.0.0.1 2>&1 || true)"
		case "$err" in
			*"SSL support not available"*|*"not supported"*) ;;
			*) return 0 ;;
		esac
	fi
	return 1
}

preflight_check_and_fix() {
	[ "$DRY_RUN" = 1 ] && return 0

	# 1. Clock sanity check (RTC check)
	# Router hardware lacks RTC battery. If year < 2024 (e.g. 1970), TLS handshake fails
	# because GitHub's certificate validity period appears to be in the distant future.
	curr_year="$(date +%Y 2>/dev/null || echo 1970)"
	case "$curr_year" in
		""|*[!0-9]*) curr_year=1970 ;;
	esac
	if [ "$curr_year" -lt 2024 ]; then
		echo "[Pre-flight] Router clock uninitialized (year $curr_year). Attempting NTP synchronization..."
		if command -v ntpd >/dev/null 2>&1; then
			ntpd -q -n -p pool.ntp.org -p time.google.com -p time.cloudflare.com 2>/dev/null || true
		fi
		curr_year="$(date +%Y 2>/dev/null || echo 1970)"
		case "$curr_year" in
			""|*[!0-9]*) curr_year=1970 ;;
		esac
		if [ "$curr_year" -lt 2024 ]; then
			echo "[Pre-flight] NTP unreachable. Setting provisional clock baseline (2026-01-01) for SSL compatibility..."
			date -s "2026-01-01 00:00:00" >/dev/null 2>&1 || true
		else
			echo "[Pre-flight] Clock synchronized: $(date 2>/dev/null || true)"
		fi
	fi

	# 2. Check if a working HTTPS download client exists (wget with SSL backend or curl)
	pm="$(manager)"
	if ! can_download_https; then
		echo "[Pre-flight] Wget lacks SSL support and curl is unavailable. Installing SSL prerequisites..."
		case "$pm" in
			apk)
				apk update >/dev/null 2>&1 || true
				apk add ca-bundle libustream-mbedtls curl >/dev/null 2>&1 || true
				;;
			opkg)
				opkg update >/dev/null 2>&1 || true
				opkg install ca-bundle libustream-mbedtls curl >/dev/null 2>&1 || true
				;;
		esac
	fi
}

download_file() {
	url="$1"
	dest="$2"
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: would download $url to $dest"
		return 0
	fi
	extra_header="${3:-}"
	ua_hdr=""
	case "$url" in
		https://api.github.com/*) ua_hdr="User-Agent: ARK-Router" ;;
	esac
	rm -f "$dest"

	# 1. Prefer curl when available (handles >4KB GitHub CSP headers cleanly)
	if command -v curl >/dev/null 2>&1; then
		set -- -kfsSL -m 35
		[ -n "$ua_hdr" ] && set -- "$@" -H "$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" -H "$extra_header"
		if curl "$@" "$url" -o "$dest" 2>/dev/null; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi

	# 2. Try wget with --no-check-certificate and timeout (standard OpenWrt default)
	if command -v wget >/dev/null 2>&1; then
		set -- --no-check-certificate -T 35 -q
		[ -n "$ua_hdr" ] && set -- "$@" --header="$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" --header="$extra_header"
		if wget "$@" -O "$dest" "$url" 2>/dev/null; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi

	# 3. Fallback to uclient-fetch directly
	if command -v uclient-fetch >/dev/null 2>&1; then
		set -- --no-check-certificate -T 35 -q
		[ -n "$ua_hdr" ] && set -- "$@" --header="$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" --header="$extra_header"
		if uclient-fetch "$@" -O "$dest" "$url" 2>/dev/null; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi

	# If all quiet attempts failed, try auto-healing SSL support via opkg/apk
	pm="$(manager)"
	echo "[Download] Initial download failed. Attempting to install SSL prerequisites..." >&2
	case "$pm" in
		apk)
			apk update >/dev/null 2>&1 || true
			apk add ca-bundle libustream-mbedtls curl >/dev/null 2>&1 || true
			;;
		opkg)
			opkg update >/dev/null 2>&1 || true
			opkg install ca-bundle libustream-mbedtls curl >/dev/null 2>&1 || true
			;;
	esac

	# Retry with visible output for full debugging
	echo "Retrying download with visible output..." >&2
	if command -v curl >/dev/null 2>&1; then
		set -- -kfsSL -m 35
		[ -n "$ua_hdr" ] && set -- "$@" -H "$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" -H "$extra_header"
		if curl "$@" "$url" -o "$dest"; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi
	if command -v wget >/dev/null 2>&1; then
		set -- --no-check-certificate -T 35
		[ -n "$ua_hdr" ] && set -- "$@" --header="$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" --header="$extra_header"
		if wget "$@" -O "$dest" "$url"; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi
	if command -v uclient-fetch >/dev/null 2>&1; then
		set -- --no-check-certificate -T 35
		[ -n "$ua_hdr" ] && set -- "$@" --header="$ua_hdr"
		[ -n "$extra_header" ] && set -- "$@" --header="$extra_header"
		if uclient-fetch "$@" -O "$dest" "$url"; then
			[ -s "$dest" ] && return 0
			rm -f "$dest"
		fi
	fi

	echo "Error: Failed to download $url using wget, curl or uclient-fetch." >&2
	return 1
}

resolve_github_release_asset_api_url() {
	asset_name="$1"
	meta_tmp="$TMP_DIR/ark-install-release-meta.$$.json"
	api_url=""
	[ -n "$asset_name" ] || return 1
	case "$asset_name" in
		*[!A-Za-z0-9._-]*) return 1 ;;
	esac
	rm -f "$meta_tmp" 2>/dev/null || true
	if command -v curl >/dev/null 2>&1; then
		curl -kfsSL -m 15 -H "User-Agent: ARK-Router" "https://api.github.com/repos/$REPO/releases/latest" -o "$meta_tmp" 2>/dev/null || true
	elif command -v wget >/dev/null 2>&1; then
		wget --no-check-certificate -T 15 -q --header="User-Agent: ARK-Router" -O "$meta_tmp" "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null || true
	elif command -v uclient-fetch >/dev/null 2>&1; then
		uclient-fetch --no-check-certificate -T 15 -q --header="User-Agent: ARK-Router" -O "$meta_tmp" "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null || true
	fi
	if [ -s "$meta_tmp" ]; then
		if command -v jsonfilter >/dev/null 2>&1; then
			api_url="$(jsonfilter -i "$meta_tmp" -e "@.assets[@.name=\"$asset_name\"].url" 2>/dev/null | head -n 1 | tr -d '\r\n')"
		fi
		if [ -z "$api_url" ]; then
			api_url="$(awk -v target="$asset_name" '
				BEGIN { RS="{" }
				index($0, "/releases/assets/") {
					if (match($0, /"name"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
						nm = substr($0, RSTART, RLENGTH)
						sub(/^"name"[[:space:]]*:[[:space:]]*"/, "", nm)
						sub(/"$/, "", nm)
						if (nm == target && match($0, /https:\/\/api\.github\.com\/repos\/[^"]+\/releases\/assets\/[0-9]+/)) {
							print substr($0, RSTART, RLENGTH)
							exit
						}
					}
				}
			' "$meta_tmp" 2>/dev/null | head -n 1 | tr -d '\r\n')"
		fi
	fi
	rm -f "$meta_tmp" 2>/dev/null || true
	case "$api_url" in
		https://api.github.com/repos/*/releases/assets/[0-9]*)
			printf '%s' "$api_url"
			return 0
			;;
	esac
	return 1
}

remove_opposite_profile() {
	pm="$1"
	pkg_base="$2"
	case "$pkg_base" in
		luci-app-ark-router-full) old_pkg="luci-app-ark-router" ;;
		luci-app-ark-router) old_pkg="luci-app-ark-router-full" ;;
		*) return 0 ;;
	esac
	case "$pm" in
		apk) apk info -e "$old_pkg" >/dev/null 2>&1 || return 0 ;;
		opkg) opkg status "$old_pkg" 2>/dev/null | grep -q '^Status:.* installed' || return 0 ;;
		*) return 0 ;;
	esac
	echo "Switching ARK Router profile: removing old package $old_pkg before installing $pkg_base"
	backup_dir="$TMP_DIR/ark-router-profile-switch-backup"
	rm -rf "$backup_dir"
	mkdir -p "$backup_dir/etc/config"
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
		[ -f "$ARK_ROOT/etc/config/$cfg" ] && cp "$ARK_ROOT/etc/config/$cfg" "$backup_dir/etc/config/$cfg" || true
	done
	case "$pm" in
		apk) apk del "$old_pkg" || return 1 ;;
		opkg) opkg remove "$old_pkg" || return 1 ;;
	esac
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
		[ -f "$backup_dir/etc/config/$cfg" ] && cp "$backup_dir/etc/config/$cfg" "$ARK_ROOT/etc/config/$cfg" || true
	done
	rm -rf "$backup_dir"
}

install_release() {
	pm="$(manager)"
	case "$PROFILE" in
		lite|default|"") pkg_base="luci-app-ark-router"; PROFILE=lite ;;
		full) pkg_base="luci-app-ark-router-full" ;;
		auto)
			PROFILE="$(installed_profile 2>/dev/null || best_profile)"
			bits="$(cpu_bitness)"
			arch="$(cpu_arch)"
			if [ "$PROFILE" = full ] && ! can_run_aarch64; then
				echo "Notice: Non-AArch64 CPU detected ($arch, ${bits}-bit). Full profile contains 64-bit AArch64 binaries."
				echo "Selecting Lite profile for optimal CPU compatibility and zero wasted storage."
				PROFILE=lite
			fi
			if [ "$PROFILE" = full ]; then pkg_base="luci-app-ark-router-full"; else pkg_base="luci-app-ark-router"; fi
			echo "Auto profile selected: $PROFILE (CPU $arch ${bits}-bit, RAM $(mem_total_kb) KB, overlay free $(overlay_avail_kb) KB)"
			;;
		*) echo "Invalid ARK_ROUTER_PROFILE: $PROFILE. Use auto, lite or full." >&2; return 2 ;;
	esac
	check_storage_safety "$PROFILE" || return 1
	case "$pm" in
		apk)
			pkg_asset="$pkg_base.apk"
			pkg_url="$BASE_URL/$pkg_asset"
			pkg_file="$TMP_DIR/$pkg_asset"
			install_cmd="apk add --allow-untrusted --force-overwrite"
			;;
		opkg)
			pkg_asset="$pkg_base.ipk"
			pkg_url="$BASE_URL/$pkg_asset"
			pkg_file="$TMP_DIR/$pkg_asset"
			install_cmd="opkg install --force-reinstall --force-overwrite"
			;;
		*)
			echo "No supported OpenWrt package manager found. Expected apk or opkg." >&2
			return 1
			;;
	esac

	echo "Downloading ARK Router $PROFILE package from $pkg_url"
	dl_ok=0
	if [ "$DRY_RUN" != 1 ] && [ -z "${ARK_ROUTER_BASE_URL:-}" ] && ! command -v curl >/dev/null 2>&1; then
		api_asset_url="$(resolve_github_release_asset_api_url "$pkg_asset" 2>/dev/null || true)"
		if [ -n "$api_asset_url" ]; then
			echo "Using GitHub Release Asset API (uclient-fetch safe): $api_asset_url"
			download_file "$api_asset_url" "$pkg_file" "Accept: application/octet-stream" && dl_ok=1 || dl_ok=0
		fi
	fi
	if [ "$dl_ok" -ne 1 ]; then
		if download_file "$pkg_url" "$pkg_file"; then
			dl_ok=1
		elif [ "$DRY_RUN" != 1 ] && [ -z "${ARK_ROUTER_BASE_URL:-}" ]; then
			api_asset_url="$(resolve_github_release_asset_api_url "$pkg_asset" 2>/dev/null || true)"
			if [ -n "$api_asset_url" ]; then
				echo "Retrying via GitHub Release Asset API: $api_asset_url"
				download_file "$api_asset_url" "$pkg_file" "Accept: application/octet-stream" && dl_ok=1 || dl_ok=0
			fi
		fi
	fi
	[ "$dl_ok" -eq 1 ] || return 1

	backup_ark_configs

	echo "Installing ARK Router $PROFILE package"
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: would remove opposite ARK Router profile if installed"
		echo "DRY_RUN=1: would run: $install_cmd $pkg_file"
	else
		cleanup_stale_ipk_root_artifacts
		remove_opposite_profile "$pm" "$pkg_base" || return 1
		install_ok=0
		case "$pm" in
			opkg)
				prepare_opkg_environment
				# Refresh RAM opkg lists up front if empty after reboot to avoid a noisy guaranteed-fail first pass
				if [ ! -d "$ARK_ROOT/var/opkg-lists" ] || [ -z "$(ls -A "$ARK_ROOT/var/opkg-lists" 2>/dev/null || true)" ]; then
					opkg update >/dev/null 2>&1 || true
				fi
				# shellcheck disable=SC2086
				if $install_cmd "$pkg_file" && verify_ark_installed; then
					install_ok=1
				else
					echo "Notice: Initial opkg install failed. Refreshing package lists (opkg update) and retrying..."
					opkg update >/dev/null 2>&1 || true
					# shellcheck disable=SC2086
					if $install_cmd "$pkg_file" && verify_ark_installed; then
						install_ok=1
					else
						echo "Notice: Optional QoS/kernel dependencies could not be satisfied by opkg feeds (common on OpenWrt 19.07 / QSDK custom kernels such as Acer Predator Connect T7). Retrying with --force-depends..."
						if opkg install --force-depends --force-reinstall --force-overwrite "$pkg_file" && verify_ark_installed; then
							echo "[OK] ARK Router installed via opkg (--force-depends)."
							install_ok=1
						fi
					fi
				fi
				;;
			apk)
				# shellcheck disable=SC2086
				if $install_cmd "$pkg_file" && verify_ark_installed; then
					install_ok=1
				else
					echo "Notice: Initial apk install failed. Refreshing package indexes (apk update) and retrying..."
					apk update >/dev/null 2>&1 || true
					# shellcheck disable=SC2086
					if $install_cmd "$pkg_file" && verify_ark_installed; then
						install_ok=1
					fi
				fi
				;;
		esac
		if [ "$install_ok" -ne 1 ]; then
			echo "Aviso: '$install_cmd' falhou. Aplicando extração direta e segura do payload do pacote..."
			extract_and_install_package "$pkg_file" || return 1
			echo "[OK] ARK Router payload extracted and verified."
		fi
	fi
	restart_luci
}

backup_ark_configs() {
	stamp="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo unknown)"
	backup="$TMP_DIR/ark-router-install-backup-$stamp.tar.gz"
	work="$TMP_DIR/ark-router-install-backup-$stamp"
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: would backup ARK Router configs to $backup"
		return 0
	fi
	mkdir -p "$work/etc/config"
	copied=0
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
		if [ -f "$ARK_ROOT/etc/config/$cfg" ]; then
			cp "$ARK_ROOT/etc/config/$cfg" "$work/etc/config/$cfg"
			copied=1
		fi
	done
	if [ "$copied" = 1 ]; then
		tar -czf "$backup" -C "$work" . && echo "Backup: $backup"
	fi
	rm -rf "$work"
}

preserve_existing_configs() {
	source_root="$1"
	[ -d "$source_root/etc/config" ] || return 0
	for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
		if [ -f "$ARK_ROOT/etc/config/$cfg" ] && [ -f "$source_root/etc/config/$cfg" ]; then
			echo "Preserving existing /etc/config/$cfg"
			rm -f "$source_root/etc/config/$cfg"
		fi
	done
}
copy_tree() {
	src="$1"
	dst="$2"
	[ -d "$src" ] || return 0
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: would copy $src/* to $dst/"
	else
		mkdir -p "$dst"
		cp -af "$src"/. "$dst"/ 2>/dev/null || cp -Rf "$src"/. "$dst"/
	fi
}

install_source() {
	if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1 && ! command -v uclient-fetch >/dev/null 2>&1; then
		echo "A download client (curl, wget or uclient-fetch) is required for source install." >&2
		return 1
	fi
	command -v tar >/dev/null 2>&1 || { echo "tar is required for source install." >&2; return 1; }
	[ -d "$ARK_ROOT/usr/share/luci" ] || echo "Warning: LuCI files were not detected. Install LuCI before using the dashboard." >&2
	work="$TMP_DIR/ark-router-source-install"
	archive="$TMP_DIR/ark-router-source.tar.gz"
	rootdir=""
	echo "Installing ARK Router from source: $REPO branch $BRANCH"
	if [ "$DRY_RUN" = 1 ]; then
		echo "DRY_RUN=1: would download $SOURCE_URL"
		return 0
	fi
	rm -rf "$work" "$archive"
	mkdir -p "$work"
	download_file "$SOURCE_URL" "$archive" || return 1
	tar -xzf "$archive" -C "$work"
	rootdir="$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
	[ -n "$rootdir" ] && [ -d "$rootdir/root" ] || { echo "Downloaded source does not contain root/" >&2; return 1; }
	backup_ark_configs
	preserve_existing_configs "$rootdir/root"

	# Source installs follow the same hardware profile policy as releases.
	# Keep the ~1.4 MiB client only on Full; Lite downloads it on demand.
	source_profile="$PROFILE"
	[ "$source_profile" = auto ] && source_profile="$(best_profile)"
	check_storage_safety "$source_profile" || return 1

	rm -f "$rootdir/root/www/luci-static/resources/view/equipe-dashboard/overview_v2.js" \
	      "$rootdir/root/www/luci-static/resources/view/equipe-dashboard/overview_v2.css" 2>/dev/null || true
	if [ -d "$rootdir/dist/minified" ]; then
		cp -R "$rootdir/dist/minified"/. "$rootdir/root"/ 2>/dev/null || true
	fi
	copy_tree "$rootdir/root" "${ARK_ROOT:-/}"
	if [ "$source_profile" != full ] || ! can_run_aarch64; then
		rm -f "$ARK_ROOT/usr/bin/starlink-dish" 2>/dev/null || true
	fi
	if [ -f "$rootdir/VERSION" ]; then
		mkdir -p "$ARK_ROOT/usr/share/ark-router"
		cp "$rootdir/VERSION" "$ARK_ROOT/usr/share/ark-router/VERSION"
	fi
	apply_ark_postinstall_setup
	rm -rf "$work" "$archive" 2>/dev/null || true
	verify_ark_installed || return 1
	restart_luci
}

preflight_check_and_fix

case "$MODE" in
	release)
		install_release
		;;
	source)
		install_source
		;;
	auto)
		install_release || {
			echo "Release package unavailable. Falling back to source install from $REPO/$BRANCH."
			install_source
		}
		;;
	*)
		echo "Invalid ARK_ROUTER_INSTALL_MODE: $MODE. Use release, source or auto." >&2
		exit 2
		;;
esac

if [ "$DRY_RUN" != 1 ] && [ -z "$ARK_ROOT" ] && [ -f /usr/lib/ark/common.sh ]; then
	. /usr/lib/ark/common.sh
	ark_ensure_working_distfeeds >/dev/null 2>&1 || true
	ark_migrate_upnp_variant >/dev/null 2>&1 || true
fi

if [ "$DRY_RUN" != 1 ] && [ -z "$ARK_ROOT" ]; then
	avail_kb="$(overlay_avail_kb)"
	if [ "$avail_kb" -gt 10000 ]; then
		pkg_mgr="$(manager)"
		case "$pkg_mgr" in
			apk)
				apk add kmod-tcp-bbr ethtool >/dev/null 2>&1 && [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
				;;
			opkg)
				if ! is_qsdk_hybrid; then
					opkg install kmod-tcp-bbr ethtool >/dev/null 2>&1 && [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
				fi
				if [ "$avail_kb" -gt 25000 ] && ! command -v ucode >/dev/null 2>&1 && ! command -v python3 >/dev/null 2>&1; then
					opkg install python3-light >/dev/null 2>&1 || true
				fi
				;;
		esac
	fi
fi

if [ "$DRY_RUN" = 1 ]; then
	echo "Dry run complete. No changes were made."
else
	echo "ARK Router installed/updated. Open LuCI and look for ARK Router in the menu."
fi
