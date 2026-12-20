#!/bin/sh
set -eu
export COPYFILE_DISABLE=1

SDK_LINK="${SDK_LINK:-$HOME/openwrt-sdk-filogic}"
SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
SRC_DIR="${SRC_DIR:-$(cd "$SCRIPT_DIR/.." && pwd)}"
PKG_BASE_NAME="luci-app-ark-router"
PKG_RELEASE="${PKG_RELEASE:-r1}"

if [ ! -x "$SDK_LINK/staging_dir/host/bin/apk" ]; then
	echo "OpenWrt SDK apk tool not found at $SDK_LINK/staging_dir/host/bin/apk" >&2
	exit 2
fi
if [ ! -f "$SRC_DIR/VERSION" ] || [ ! -d "$SRC_DIR/root" ]; then
	echo "Source not found at $SRC_DIR" >&2
	exit 2
fi

version="$(tr -d ' \t\r\n' < "$SRC_DIR/VERSION")"
pkg_version="${version}-${PKG_RELEASE}"
work_dir="$(mktemp -d)"
pkg_root="$work_dir/root"
post_install="$work_dir/post-install"
post_install_ap="$work_dir/post-install-ap"
pre_deinstall="$work_dir/pre-deinstall"
post_deinstall="$work_dir/post-deinstall"
sign_key="${ARK_APK_SIGN_KEY:-$SDK_LINK/private-key.pem}"
out_dir="${ARK_PACKAGE_OUTPUT_DIR:-$SRC_DIR/dist/sdk}"

cleanup() {
	rm -rf "$work_dir"
}
trap cleanup EXIT

mkdir -p "$pkg_root" "$out_dir" "$pkg_root/usr/share/ark-router"
cp -a "$SRC_DIR/root/." "$pkg_root/"
if [ -d "$SRC_DIR/dist/minified" ]; then
	echo "Embedding minified assets from $SRC_DIR/dist/minified..."
	cp -a "$SRC_DIR/dist/minified/." "$pkg_root/"
fi
printf '%s\n' "$version" > "$pkg_root/usr/share/ark-router/VERSION"
printf '%s\n' "$version" > "$SRC_DIR/root/usr/share/ark-router/VERSION"
rm -rf "$pkg_root/etc/etc" "$pkg_root/usr/usr" "$pkg_root/www/www" "$pkg_root/etc/mwan3.user"
rm -f "$pkg_root/www/luci-static/resources/view/equipe-dashboard/overview_v2."* \
      "$pkg_root/usr/bin/starlink-dish"
rmdir "$pkg_root/usr/bin" 2>/dev/null || true
find "$pkg_root" \( -name "._*" -o -name ".DS_Store" -o -name "*_v2.*" -o -name "*-v2.json" \) -delete 2>/dev/null || true

if [ ! -s "$sign_key" ]; then
	sign_key="$work_dir/ark-router-apk-private-key.pem"
	if [ ! -x "$SDK_LINK/staging_dir/host/bin/openssl" ]; then
		echo "OpenSSL tool not found in SDK; cannot create temporary APK signing key." >&2
		exit 2
	fi
	"$SDK_LINK/staging_dir/host/bin/openssl" genrsa -out "$sign_key" 2048 >/dev/null 2>&1
fi

find "$pkg_root" -type d -exec chmod 0755 {} +
find "$pkg_root" -type f -exec chmod 0644 {} +
chmod 0755 "$pkg_root/usr/sbin/"* 2>/dev/null || true
chmod 0755 "$pkg_root/usr/libexec/"* 2>/dev/null || true
chmod 0755 "$pkg_root/www/cgi-bin/"* 2>/dev/null || true
chmod 0755 "$pkg_root/etc/init.d/"* 2>/dev/null || true
chmod 0755 "$pkg_root/etc/uci-defaults/"* 2>/dev/null || true
chmod 0755 "$pkg_root/etc/hotplug.d/"*/* 2>/dev/null || true
chmod 0755 "$pkg_root/etc/ppp/ip-up.d/"* 2>/dev/null || true
chmod 0755 "$pkg_root/etc/odhcp6c.user.d/"* 2>/dev/null || true
chmod 0755 "$pkg_root/lib/netifd/proto/"* 2>/dev/null || true
chmod 0755 "$pkg_root/usr/lib/ark/ark-control" 2>/dev/null || true
chmod 0755 "$pkg_root/usr/lib/ark/"*.sh 2>/dev/null || true
chmod 0755 "$pkg_root/usr/lib/ark/"*.uc 2>/dev/null || true
chmod 0755 "$pkg_root/usr/lib/ark/modules/"*.sh 2>/dev/null || true
chmod 0755 "$pkg_root/usr/lib/sqm/"*.qos 2>/dev/null || true
chmod 0644 "$pkg_root/usr/lib/ark/modules/rrm.sh" "$pkg_root/usr/lib/ark/modules/rrm_adv.sh" 2>/dev/null || true

mkdir -p "$pkg_root/lib/apk/packages"

cat > "$post_install" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
_ark_pi_rp="${ARK_ROOT:-}"
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
	[ -f "${_ark_pi_rp}/tmp/ark-cfg-preserve/$cfg" ] && cp -af "${_ark_pi_rp}/tmp/ark-cfg-preserve/$cfg" "${_ark_pi_rp}/etc/config/$cfg" 2>/dev/null || true
	rm -f "${_ark_pi_rp}/etc/config/$cfg.apk-new" "${_ark_pi_rp}/etc/config/$cfg-opkg" 2>/dev/null || true
done
rm -rf "${_ark_pi_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
for apknew in \
	"${_ark_pi_rp}/etc/init.d/"ark-*.apk-new \
	"${_ark_pi_rp}/etc/init.d/"equipe-*.apk-new \
	"${_ark_pi_rp}/etc/init.d/"starlink-*.apk-new \
	"${_ark_pi_rp}/etc/hotplug.d/iface/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/hotplug.d/iface/30-wireguard-wan.apk-new" \
	"${_ark_pi_rp}/etc/hotplug.d/net/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/hotplug.d/firewall/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/nftables.d/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/uci-defaults/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/ppp/ip-up.d/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/odhcp6c.user.d/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/sysctl.d/"*ark*.apk-new \
	"${_ark_pi_rp}/etc/nginx/conf.d/"*ark*.apk-new; do
	[ -f "$apknew" ] || continue
	target="${apknew%.apk-new}"
	mv -f "$apknew" "$target" 2>/dev/null || true
done
chmod 0644 /usr/share/ark-router/VERSION 2>/dev/null || true
chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* 2>/dev/null || true
chmod +x /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/odhcp6c.user.d/* /lib/netifd/proto/*.sh 2>/dev/null || true
chmod +x /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led 2>/dev/null || true
chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
chmod +x /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /www/cgi-bin/ark-cluster-api 2>/dev/null || true
chmod +x /etc/init.d/ark-* /etc/init.d/equipe-* /etc/init.d/starlink-* 2>/dev/null || true
chmod +x /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* 2>/dev/null || true
rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
for _ucid in 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi; do
	[ -f "/etc/uci-defaults/$_ucid" ] && /bin/sh "/etc/uci-defaults/$_ucid" >/dev/null 2>&1 && rm -f "/etc/uci-defaults/$_ucid" 2>/dev/null || true
done
[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-safe-shutdown ] && /etc/init.d/ark-safe-shutdown enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram start >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-firewall-guard ] && /etc/init.d/ark-firewall-guard enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-firewall-guard ] && /etc/init.d/ark-firewall-guard start >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune start >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-pppoe-early ] && /etc/init.d/ark-pppoe-early enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-port-ledd ] && /etc/init.d/ark-port-ledd restart >/dev/null 2>&1 || true
if [ "$(uci -q get network.autowan.enabled || echo 0)" = "1" ]; then
	[ -x /etc/init.d/ark-autowan ] && /etc/init.d/ark-autowan enable >/dev/null 2>&1 || true
	[ -x /etc/init.d/ark-autowan ] && /etc/init.d/ark-autowan restart >/dev/null 2>&1 || true
fi
if [ "$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get equipe_dashboard.nat.einat_enabled 2>/dev/null || echo 0)" = "1" ]; then
	[ -x "${_ark_pi_rp}/etc/init.d/ark-einat" ] && "${_ark_pi_rp}/etc/init.d/ark-einat" enable >/dev/null 2>&1 || true
	[ -x "${_ark_pi_rp}/etc/init.d/ark-einat" ] && "${_ark_pi_rp}/etc/init.d/ark-einat" restart >/dev/null 2>&1 || true
fi
chown -R root:root /usr/share/luci/ /usr/share/rpcd/ 2>/dev/null || true
chmod 0644 /usr/share/luci/menu.d/*.json /usr/share/rpcd/acl.d/*.json 2>/dev/null || true
if [ -f /etc/config/attendedsysupgrade ]; then
	[ -z "$(uci -q get attendedsysupgrade.client.login_check_for_upgrades)" ] && uci -q set attendedsysupgrade.client.login_check_for_upgrades='0' && uci commit attendedsysupgrade 2>/dev/null || true
fi
rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
_ark_pi_ap=0
if [ -z "$_ark_pi_rp" ] && [ -f /usr/lib/ark/common.sh ] && (. /usr/lib/ark/common.sh >/dev/null 2>&1 && { ark_is_satellite_or_ap || ark_is_hub_mode; }); then
	_ark_pi_ap=1
else
	_pi_nm="$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get equipe_dashboard.main.network_mode 2>/dev/null || uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.network_mode 2>/dev/null || true)"
	_pi_rl="$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get equipe_dashboard.general.role 2>/dev/null || uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get equipe_dashboard.mesh.role 2>/dev/null || true)"
	case "${_pi_nm}:${_pi_rl}" in
		ap:*|hub:*|satellite:*|secondary:*|*:ap|*:hub|*:satellite|*:secondary) _ark_pi_ap=1 ;;
		router:*|*:master|*:primary|*:gateway) _ark_pi_ap=0 ;;
		*)
			_pi_ign="$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get dhcp.lan.ignore 2>/dev/null || echo 0)"
			_pi_gw="$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get network.lan.gateway 2>/dev/null || true)"
			_pi_lp="$(uci -q ${_ark_pi_rp:+-c "${_ark_pi_rp}/etc/config"} get network.lan.proto 2>/dev/null || true)"
			[ "$_pi_ign" = "1" ] && { [ -n "$_pi_gw" ] || [ "$_pi_lp" = "dhcp" ]; } && _ark_pi_ap=1
			;;
	esac
fi
if [ -x "${_ark_pi_rp}/etc/init.d/equipe-traffic-history" ]; then
	if [ "$_ark_pi_ap" = "1" ]; then
		"${_ark_pi_rp}/etc/init.d/equipe-traffic-history" stop >/dev/null 2>&1 || true
		"${_ark_pi_rp}/etc/init.d/equipe-traffic-history" disable >/dev/null 2>&1 || true
	else
		"${_ark_pi_rp}/etc/init.d/equipe-traffic-history" enable >/dev/null 2>&1 || true
		"${_ark_pi_rp}/etc/init.d/equipe-traffic-history" restart >/dev/null 2>&1 || true
	fi
fi
[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable >/dev/null 2>&1 || true
chmod 0755 /usr/lib/ark/roaming.sh /usr/lib/ark/ark-roam-rebind.uc /usr/sbin/ark-roam-rebind /etc/init.d/ark-roam-rebind /usr/lib/ark/ark-rrmd.uc /usr/lib/ark/ark-rrmd-11k.uc /usr/lib/ark/ark-rrmd-btm.uc /etc/init.d/ark-rrmd /www/cgi-bin/ark-cluster-api 2>/dev/null || true
chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh 2>/dev/null || true
[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-roam-rebind ] && /etc/init.d/ark-roam-rebind restart >/dev/null 2>&1 || true
_rrm_rp="${ARK_ROOT:-}"
if [ -x "${_rrm_rp}/etc/init.d/ark-rrmd" ] && command -v ucode >/dev/null 2>&1; then
	_rrm_qca=0
	if [ -f "${_rrm_rp}/usr/lib/ark/common.sh" ] && (. "${_rrm_rp}/usr/lib/ark/common.sh" >/dev/null 2>&1 && ark_has_qca_wifi); then
		_rrm_qca=1
	elif [ -d "${_rrm_rp}/sys/module/qca_nss_ecm" ] || [ -d "${_rrm_rp}/sys/kernel/debug/ecm" ] || [ -x "${_rrm_rp}/usr/sbin/cfg80211tool" ] || grep -q "qcawificfg80211" "${_rrm_rp}/etc/config/wireless" 2>/dev/null; then
		_rrm_qca=1
	fi
	_rrm_mem_kb="$(awk '/MemTotal:/ {print $2; exit}' "${_rrm_rp}/proc/meminfo" 2>/dev/null || echo 0)"
	case "$_rrm_mem_kb" in ''|*[!0-9]*) _rrm_mem_kb=0 ;; esac
	if [ -n "$_rrm_rp" ]; then
		_rrm_udis="$(uci -q -c "${_rrm_rp}/etc/config" get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
		_rrm_en="$(uci -q -c "${_rrm_rp}/etc/config" get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
	else
		_rrm_udis="$(uci -q get equipe_dashboard.rrm.user_disabled 2>/dev/null || echo 0)"
		_rrm_en="$(uci -q get equipe_dashboard.rrm.enabled 2>/dev/null || echo 1)"
	fi
	if [ "$_rrm_qca" -eq 0 ] && [ "$((_rrm_mem_kb / 1024))" -ge 192 ] && [ "$_rrm_udis" != "1" ] && [ "$_rrm_en" != "0" ]; then
		"${_rrm_rp}/etc/init.d/ark-rrmd" enable >/dev/null 2>&1 || true
		"${_rrm_rp}/etc/init.d/ark-rrmd" restart >/dev/null 2>&1 || true
	fi
fi
[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control netwatch-status >/dev/null 2>&1 || true
[ -x /usr/sbin/equipe-dashboard-control ] && /usr/sbin/equipe-dashboard-control feature-enforce-policies >/dev/null 2>&1 || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
EOF

cat > "$pre_deinstall" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
for svc in ark-clock-preserver ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch ark-roam-rebind ark-rrmd ark-einat; do
	[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" stop >/dev/null 2>&1 || true
	[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" disable >/dev/null 2>&1 || true
done
rm -f /etc/ark/apply_starlink.sh /etc/ark/ark_starlink.nft /etc/msmtprc /usr/share/nftables.d/chain-pre/*/10-ark-einat.nft /usr/share/nftables.d/chain-pre/*/10-ark-dns-bypass.nft /tmp/ark-einat.toml /tmp/ark-einat.status 2>/dev/null || true
if [ "$(uci -q get luci.main.mediaurlbase 2>/dev/null)" = "/luci-static/ark" ]; then
	if [ -d /www/luci-static/bootstrap ]; then
		uci -q set luci.main.mediaurlbase='/luci-static/bootstrap'
	else
		uci -q delete luci.main.mediaurlbase
	fi
fi
uci -q delete luci.themes.ARK 2>/dev/null || true
uci -q commit luci 2>/dev/null || true
uci -q delete firewall.ark_upnp_resync 2>/dev/null || true
uci -q delete firewall.ark_fw3_resync 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_wan 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_guest 2>/dev/null || true
uci -q delete firewall.ark_ksmbd_iot 2>/dev/null || true
uci -q delete firewall.ark_starlink 2>/dev/null || true
uci -q commit firewall 2>/dev/null || true
[ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
exit 0
EOF

cat > "$post_deinstall" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
EOF

grep -Ev '/etc/init\.d/(ark-zerotier-ram|ark-firewall-guard|ark-pppoe-early) ' "$post_install" > "$post_install_ap"
chmod 0755 "$post_install" "$post_install_ap" "$pre_deinstall" "$post_deinstall"

build_variant() {
	pkg_name="$1"
	depends="$2"
	description="$3"
	out_file="$out_dir/${pkg_name}-${pkg_version}.apk"
	variant_post_install="$post_install"
	variant_fresh_kb=2500
	case "$pkg_name" in
		"${PKG_BASE_NAME}-ap")
			conflict_pkgs="${PKG_BASE_NAME} ${PKG_BASE_NAME}-full"
			neg_deps="!${PKG_BASE_NAME} !${PKG_BASE_NAME}-full"
			variant_post_install="$post_install_ap"
			variant_fresh_kb=1500
			;;
		"${PKG_BASE_NAME}-full")
			depends="$(python3 "$SRC_DIR/scripts/qos_package_deps.py" --format apk --base "$depends")"
			conflict_pkgs="${PKG_BASE_NAME} ${PKG_BASE_NAME}-ap"
			neg_deps="!${PKG_BASE_NAME} !${PKG_BASE_NAME}-ap"
			variant_fresh_kb=35000
			;;
		*)
			depends="$(python3 "$SRC_DIR/scripts/qos_package_deps.py" --format apk --base "$depends")"
			conflict_pkgs="${PKG_BASE_NAME}-full ${PKG_BASE_NAME}-ap"
			neg_deps="!${PKG_BASE_NAME}-full !${PKG_BASE_NAME}-ap"
			variant_fresh_kb=2500
			;;
	esac
	apk_depends="${depends} ${neg_deps}"

	variant_pre_install="$work_dir/pre-install-${pkg_name}"
	cat > "$variant_pre_install" <<EOF
#!/bin/sh
[ -n "\${IPKG_INSTROOT:-}" ] || [ "\${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
_ark_rp="\${ARK_ROOT:-}"
avail="\$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print \$4; exit}')"
if [ -n "\$avail" ] && [ "\$avail" -gt 0 ]; then
	if [ -f "\${_ark_rp}/usr/share/ark-router/VERSION" ]; then
		if [ "\$avail" -lt 650 ]; then
			echo "ARK Router (upgrade): Insufficient /overlay space (\${avail} KB available, >= 650 KB required)." >&2
			exit 1
		fi
	elif [ "\$avail" -lt ${variant_fresh_kb} ]; then
		echo "ARK Router: Insufficient /overlay space (\${avail} KB available, >= ${variant_fresh_kb} KB required)." >&2
		exit 1
	fi
fi
mkdir -p /tmp/ark-cfg-preserve 2>/dev/null || true
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry; do
	[ -f "/etc/config/\$cfg" ] && cp -af "/etc/config/\$cfg" "/tmp/ark-cfg-preserve/\$cfg" 2>/dev/null || true
done
exit 0
EOF
	chmod 0755 "$variant_pre_install"

	# Keep all arch:noarch packages strictly architecture-independent (never embed aarch64 ELF starlink-dish).
	rm -f "$pkg_root/usr/bin/starlink-dish"
	rmdir "$pkg_root/usr/bin" 2>/dev/null || true

	rm -f "$pkg_root/lib/apk/packages"/luci-app-ark-router*.conffiles
	rm -f "$pkg_root/lib/apk/packages"/luci-app-ark-router*.list
	cat > "$pkg_root/lib/apk/packages/${pkg_name}.conffiles" <<'EOF'
/etc/config/equipe_dashboard
/etc/config/equipe_devices
/etc/config/qos_equipe
/etc/config/equipe_perf
/etc/config/starlink_telemetry
EOF
	( cd "$pkg_root" && find . -type f,l -printf "/%P\n" | sort ) > "$pkg_root/lib/apk/packages/${pkg_name}.list"

	"$SDK_LINK/staging_dir/host/bin/apk" mkpkg \
		--info "name:${pkg_name}" \
		--info "version:${pkg_version}" \
		--info "arch:noarch" \
		--info "license:MIT" \
		--info "origin:/feed/${pkg_name}" \
		--info "url:https://github.com/Despensativo/ark-router" \
		--info "maintainer:ARK Router contributors" \
		--info "description:${description}" \
		--info "depends:${apk_depends}" \
		--info "provides:${PKG_BASE_NAME}-any=1" \
		--info "replaces:${conflict_pkgs}" \
		--info "tags:openwrt:section=luci" \
		--script "pre-install:${variant_pre_install}" \
		--script "pre-upgrade:${variant_pre_install}" \
		--script "post-install:${variant_post_install}" \
		--script "post-upgrade:${variant_post_install}" \
		--script "pre-deinstall:${pre_deinstall}" \
		--script "post-deinstall:${post_deinstall}" \
		--files "$pkg_root" \
		--sign-key "$sign_key" \
		--output "$out_file"
	cp -f "$out_file" "$out_dir/${pkg_name}.apk"
}

lite_depends="attendedsysupgrade-common ca-bundle curl irqbalance iwinfo kmod-ifb kmod-sched-act-police kmod-sched-cake kmod-tun luci-app-attendedsysupgrade luci-app-mwan3 luci-app-nlbwmon luci-app-package-manager luci-app-sqm luci-app-uhttpd luci-app-upnp luci-base miniupnpd-nftables nlbwmon owut rpcd tc-full"
full_depends="attendedsysupgrade-common ca-bundle curl irqbalance iwinfo jool-tools-netfilter kmod-ifb kmod-jool-netfilter kmod-sched-act-police kmod-sched-cake kmod-tun luci-app-attendedsysupgrade luci-app-mwan3 luci-app-nlbwmon luci-app-package-manager luci-app-sqm luci-app-uhttpd luci-app-upnp luci-base miniupnpd-nftables nlbwmon owut rpcd tc-full zerotier"
ap_depends="attendedsysupgrade-common iwinfo luci-app-attendedsysupgrade luci-app-package-manager luci-app-uhttpd luci-base luci-i18n-uhttpd-pt-br owut rpcd"

build_variant "${PKG_BASE_NAME}" "$lite_depends" "ARK Router Lite dashboard for OpenWrt with per-device traffic and complete guest upload/download limiting. Heavy modules remain optional from the panel."
build_variant "${PKG_BASE_NAME}-full" "$full_depends" "ARK Router Full dashboard for OpenWrt with traffic, guest limiting, SQM/CAKE, Multi-WAN, UPnP, uHTTPd, ZeroTier and VPN tunnel support."
build_variant "${PKG_BASE_NAME}-ap" "$ap_depends" "ARK Router AP Satellite dashboard for OpenWrt (16 MB Flash, lean L2/Wi-Fi profile without edge-router dependencies)."

cp -f "$out_dir/${PKG_BASE_NAME}-${pkg_version}.apk" "$out_dir/${PKG_BASE_NAME}-lite-${pkg_version}.apk"
cp -f "$out_dir/${PKG_BASE_NAME}.apk" "$out_dir/${PKG_BASE_NAME}-lite.apk"
echo "Built manual packages:"
ls -lh "$out_dir"/*.apk
