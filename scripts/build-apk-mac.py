import os
import sys
import tarfile
import time
import shutil
import tempfile
import io
from qos_package_deps import augment_qos_dependencies

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
VERSION_FILE = os.path.join(REPO_DIR, "VERSION")

LITE_DEPENDS = "ca-bundle curl iwinfo kmod-ifb kmod-sched kmod-sched-act-police kmod-sched-bpf kmod-sched-cake kmod-tun luci-app-package-manager luci-app-sqm luci-app-uhttpd luci-app-upnp luci-base miniupnpd-nftables rpcd tc-full"
FULL_DEPENDS = "ca-bundle curl irqbalance iwinfo jool-tools-netfilter kmod-ifb kmod-jool-netfilter kmod-sched-act-police kmod-sched-bpf kmod-sched-cake kmod-tun luci-app-mwan3 luci-app-nlbwmon luci-app-package-manager luci-app-sqm luci-app-uhttpd luci-app-upnp luci-base miniupnpd-nftables nlbwmon rpcd tc-full zerotier"
AP_DEPENDS = "iwinfo luci-app-package-manager luci-app-uhttpd luci-base luci-i18n-uhttpd-pt-br rpcd"
ALL_VARIANTS = ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap")

AP_SKIP_INIT_SERVICES = ("ark-zerotier-ram", "ark-firewall-guard", "ark-pppoe-early", "ark-cone", "ark-shaper")


def _filter_ap_postinst(script_text):
    return "\n".join(
        line for line in script_text.splitlines()
        if not any(f"/etc/init.d/{svc} " in line for svc in AP_SKIP_INIT_SERVICES)
    ) + "\n"


def build_apk_variant(pkg_name, pkg_version, depends, description, is_full=False, is_ap=False):
    is_ap = is_ap or (pkg_name == "luci-app-ark-router-ap")
    if not is_ap:
        depends = augment_qos_dependencies(depends, "apk")
    out_dir = os.environ.get("ARK_PACKAGE_OUTPUT_DIR", os.path.join(REPO_DIR, "dist", "sdk"))
    os.makedirs(out_dir, exist_ok=True)
    out_file = os.path.join(out_dir, f"{pkg_name}-{pkg_version}.apk")

    # Create temporary packaging tree
    with tempfile.TemporaryDirectory() as temp_dir:
        payload_dir = os.path.join(temp_dir, "payload")
        os.makedirs(payload_dir, exist_ok=True)

        # 1. Copy root payload
        root_dir = os.path.join(REPO_DIR, "root")
        shutil.copytree(root_dir, payload_dir, dirs_exist_ok=True)

        # 2. Overlay minified assets if present
        minified_dir = os.path.join(REPO_DIR, "dist", "minified")
        if os.path.isdir(minified_dir):
            shutil.copytree(minified_dir, payload_dir, dirs_exist_ok=True)

        # 3. Set version file
        ver_dir = os.path.join(payload_dir, "usr", "share", "ark-router")
        os.makedirs(ver_dir, exist_ok=True)
        version_num = pkg_version.split("-")[0]
        with open(os.path.join(ver_dir, "VERSION"), "w", encoding="utf-8") as f:
            f.write(f"{version_num}\n")

        # 4. Filter out staging / v2 and unwanted files
        for dirpath, _, filenames in os.walk(payload_dir):
            for fname in filenames:
                if "_v2." in fname or fname.endswith("-v2.json") or fname.startswith("._") or fname == ".DS_Store":
                    try:
                        os.remove(os.path.join(dirpath, fname))
                    except OSError:
                        pass

        # 5. L7-P0-03: Keep both Lite and Full strictly arch:noarch (never embed aarch64 ELF starlink-dish).
        # root/usr/bin/starlink-dish remains intact in Git as an official release asset fetched on demand on aarch64.
        starlink_bin = os.path.join(payload_dir, "usr", "bin", "starlink-dish")
        if os.path.exists(starlink_bin):
            os.remove(starlink_bin)
        usr_bin_dir = os.path.join(payload_dir, "usr", "bin")
        if os.path.isdir(usr_bin_dir) and not os.listdir(usr_bin_dir):
            os.rmdir(usr_bin_dir)
        if sys.platform == "darwin" and shutil.which("xattr"):
            import subprocess as _sp
            _sp.run(["xattr", "-cr", payload_dir], check=False, stdout=_sp.DEVNULL, stderr=_sp.DEVNULL)

        apk_bin = shutil.which("apk") or "/Users/user/.antigravity-tools-env/bin/apk" if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk") else (shutil.which("apk") or "/home/user/.local/bin/apk")
        if not os.path.isfile(apk_bin):
            print(f"ERRO: Binário apk não encontrado em {apk_bin}", file=sys.stderr)
            sys.exit(2)

        # 5. Criar scripts de pre-install e post-install oficiais
        fresh_min_kb = 1500 if is_ap else (35000 if is_full else 2500)
        pre_install = os.path.join(temp_dir, "pre-install")
        with open(pre_install, "w", encoding="utf-8") as f:
            f.write(f"""#!/bin/sh
[ -n "${{IPKG_INSTROOT:-}}" ] || [ "${{IPKG_NO_SCRIPT:-0}}" = "1" ] && exit 0
_ark_rp="${{ARK_ROOT:-}}"
avail="$(df -Pk /overlay 2>/dev/null | awk 'NR==2{{print $4; exit}}')"
if [ -n "$avail" ] && [ "$avail" -gt 0 ]; then
	if [ -f "${{_ark_rp}}/usr/share/ark-router/VERSION" ]; then
		if [ "$avail" -lt 650 ]; then
			echo "ARK Router (upgrade): Insufficient /overlay space (${{avail}} KB available, >= 650 KB required)." >&2
			exit 1
		fi
	elif [ "$avail" -lt {fresh_min_kb} ]; then
		echo "ARK Router: Insufficient /overlay space (${{avail}} KB available, >= {fresh_min_kb} KB required)." >&2
		exit 1
	fi
fi
mkdir -p /tmp/ark-cfg-preserve 2>/dev/null || true
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
	[ -f "/etc/config/$cfg" ] && cp -af "/etc/config/$cfg" "/tmp/ark-cfg-preserve/$cfg" 2>/dev/null || true
done
rm -f /etc/init.d/ark-*.apk-new /etc/init.d/equipe-*.apk-new /etc/init.d/starlink-*.apk-new /etc/hotplug.d/iface/*ark*.apk-new /etc/hotplug.d/iface/30-wireguard-wan.apk-new /etc/hotplug.d/net/*ark*.apk-new /etc/hotplug.d/firewall/*ark*.apk-new /etc/nftables.d/*ark*.apk-new /etc/uci-defaults/*ark*.apk-new /etc/ppp/ip-up.d/*ark*.apk-new /etc/odhcp6c.user.d/*ark*.apk-new /etc/sysctl.d/*ark*.apk-new /etc/nginx/conf.d/*ark*.apk-new /etc/config/equipe_*.apk-new /etc/config/qos_equipe.apk-new /etc/config/starlink_telemetry.apk-new /etc/config/ark_shaper.apk-new /etc/config/ark_cone.apk-new 2>/dev/null || true
exit 0
""")
        os.chmod(pre_install, 0o755)

        post_install = os.path.join(temp_dir, "post-install")
        post_install_body = """#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
_ark_pi_rp="${ARK_ROOT:-}"
for cfg in equipe_dashboard equipe_devices qos_equipe equipe_perf starlink_telemetry ark_shaper ark_cone; do
	[ -f "${_ark_pi_rp}/tmp/ark-cfg-preserve/$cfg" ] && cp -af "${_ark_pi_rp}/tmp/ark-cfg-preserve/$cfg" "${_ark_pi_rp}/etc/config/$cfg" 2>/dev/null || true
	rm -f "${_ark_pi_rp}/etc/config/$cfg.apk-new" "${_ark_pi_rp}/etc/config/$cfg-opkg" 2>/dev/null || true
done
rm -rf "${_ark_pi_rp}/tmp/ark-cfg-preserve" 2>/dev/null || true
for apknew in "${_ark_pi_rp}/etc/init.d/"ark-*.apk-new "${_ark_pi_rp}/etc/init.d/"equipe-*.apk-new "${_ark_pi_rp}/etc/init.d/"starlink-*.apk-new "${_ark_pi_rp}/etc/hotplug.d/iface/"*ark*.apk-new "${_ark_pi_rp}/etc/hotplug.d/iface/30-wireguard-wan.apk-new" "${_ark_pi_rp}/etc/hotplug.d/net/"*ark*.apk-new "${_ark_pi_rp}/etc/hotplug.d/firewall/"*ark*.apk-new "${_ark_pi_rp}/etc/nftables.d/"*ark*.apk-new "${_ark_pi_rp}/etc/uci-defaults/"*ark*.apk-new "${_ark_pi_rp}/etc/ppp/ip-up.d/"*ark*.apk-new "${_ark_pi_rp}/etc/odhcp6c.user.d/"*ark*.apk-new "${_ark_pi_rp}/etc/sysctl.d/"*ark*.apk-new "${_ark_pi_rp}/etc/nginx/conf.d/"*ark*.apk-new; do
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
chown -R root:root /www/luci-static/ark /www/luci-static/resources/view/equipe-dashboard /usr/lib/ark /usr/sbin/equipe-dashboard-control 2>/dev/null || true
chmod -R a+rX /www/luci-static/ark /www/luci-static/resources/view/equipe-dashboard /usr/share/luci/menu.d /usr/share/rpcd/acl.d 2>/dev/null || true
rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
for _ucid in 99-ark-cone-rom 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi 99-ark-shaper-rom 99-ark-uhttpd-turbo; do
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
[ -x /usr/sbin/ark-doctor ] && (/usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &) || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
[ -z "$_ark_pi_rp" ] && (
	sleep 6
	_is_qsdk=0
	if [ -d /sys/module/qca_nss_ecm ] || [ -d /sys/kernel/debug/ecm ] || grep -q "qcawificfg80211" /etc/config/wireless 2>/dev/null || grep -q "QSDK ABI protection" /etc/opkg/distfeeds.conf /etc/apk/repositories.d/* /etc/apk/repositories 2>/dev/null; then
		_is_qsdk=1
	fi
	_wait_pm_lock() {
		_w=0
		while [ "$_w" -lt 30 ]; do
			_busy=0
			[ -f /var/lock/opkg.lock ] && _busy=1
			if [ "$_busy" -eq 0 ] && [ -e /lib/apk/db/lock ] && command -v flock >/dev/null 2>&1; then
				flock -n /lib/apk/db/lock true 2>/dev/null || _busy=1
			fi
			if [ "$_busy" -eq 0 ] && command -v pidof >/dev/null 2>&1; then
				pidof apk opkg >/dev/null 2>&1 && _busy=1
			fi
			[ "$_busy" -eq 0 ] && return 0
			sleep 2
			_w=$((_w + 1))
		done
		return 1
	}
	avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4; exit}' || echo 0)"
	case "$avail_kb" in ''|*[!0-9]*) avail_kb=0 ;; esac
	if [ "$_is_qsdk" -eq 0 ] && [ "$avail_kb" -gt 10000 ] && _wait_pm_lock; then
		if command -v apk >/dev/null 2>&1; then
			if ! (apk info -e kmod-tcp-bbr >/dev/null 2>&1 && apk info -e ethtool >/dev/null 2>&1); then
				apk add kmod-tcp-bbr ethtool >/dev/null 2>&1 && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
			fi
			if [ -x /usr/bin/ucode ] && ! apk info -e ucode-mod-socket >/dev/null 2>&1; then
				apk add ucode-mod-socket >/dev/null 2>&1 || true
			fi
		elif command -v opkg >/dev/null 2>&1; then
			opkg install kmod-tcp-bbr ethtool >/dev/null 2>&1 && /etc/init.d/ark-hardware-tune restart >/dev/null 2>&1 || true
			[ -x /usr/bin/ucode ] && opkg install ucode-mod-socket >/dev/null 2>&1 || true
		fi
	fi
) </dev/null >/dev/null 2>&1 &
exit 0
"""
        with open(post_install, "w", encoding="utf-8") as f:
            f.write(_filter_ap_postinst(post_install_body) if is_ap else post_install_body)
        os.chmod(post_install, 0o755)

        pre_deinstall = os.path.join(temp_dir, "pre-deinstall")
        with open(pre_deinstall, "w", encoding="utf-8") as f:
            f.write("""#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
for svc in ark-cone ark-shaper ark-clock-preserver ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch ark-roam-rebind ark-rrmd ark-einat; do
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
""")
        os.chmod(pre_deinstall, 0o755)

        post_deinstall = os.path.join(temp_dir, "post-deinstall")
        with open(post_deinstall, "w", encoding="utf-8") as f:
            f.write("""#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
""")
        os.chmod(post_deinstall, 0o755)

        # 6. Limpar arquivos temporários do macOS e definir permissões corretas
        os.chmod(payload_dir, 0o755)
        for dirpath, dirnames, filenames in os.walk(payload_dir):
            os.chmod(dirpath, 0o755)
            for f in filenames:
                file_path = os.path.join(dirpath, f)
                if f.startswith("._") or f == ".DS_Store":
                    os.remove(file_path)
                    continue
                rel_path = os.path.relpath(file_path, payload_dir).replace(os.sep, "/")
                is_exec = (
                    rel_path not in ("usr/lib/ark/modules/rrm.sh", "usr/lib/ark/modules/rrm_adv.sh")
                    and (
                        rel_path.startswith("usr/sbin/")
                        or rel_path.startswith("usr/bin/")
                        or rel_path.startswith("usr/libexec/")
                        or rel_path.startswith("www/cgi-bin/")
                        or rel_path.startswith("etc/init.d/")
                        or rel_path.startswith("etc/uci-defaults/")
                        or rel_path.startswith("etc/hotplug.d/")
                        or rel_path.startswith("etc/ppp/ip-up.d/")
                        or rel_path.startswith("etc/odhcp6c.user.d/")
                        or rel_path.startswith("lib/netifd/proto/")
                        or rel_path == "usr/lib/ark/ark-control"
                        or rel_path.endswith(".sh")
                        or rel_path.endswith(".uc")
                        or rel_path.endswith(".qos")
                    )
                )
                os.chmod(file_path, 0o755 if is_exec else 0o644)

        # 6b. Emit OpenWrt /lib/apk/packages/<pkg>.{conffiles,list} metadata (sysupgrade -c/-o/-u parity)
        pkg_files = []
        for dirpath, _, filenames in os.walk(payload_dir):
            for fname in filenames:
                fpath = os.path.join(dirpath, fname)
                rel = os.path.relpath(fpath, payload_dir).replace(os.sep, "/")
                pkg_files.append(f"/{rel}")
        apk_pkg_meta_dir = os.path.join(payload_dir, "lib", "apk", "packages")
        os.makedirs(apk_pkg_meta_dir, exist_ok=True)
        for pdir in (os.path.join(payload_dir, "lib"), os.path.join(payload_dir, "lib", "apk"), apk_pkg_meta_dir):
            os.chmod(pdir, 0o755)
        conffiles_path = os.path.join(apk_pkg_meta_dir, f"{pkg_name}.conffiles")
        with open(conffiles_path, "w", encoding="utf-8") as cf:
            cf.write(
                "/etc/config/equipe_dashboard\n"
                "/etc/config/equipe_devices\n"
                "/etc/config/qos_equipe\n"
                "/etc/config/equipe_perf\n"
                "/etc/config/starlink_telemetry\n"
                "/etc/config/ark_shaper\n"
                "/etc/config/ark_cone\n"
            )
        os.chmod(conffiles_path, 0o644)
        list_path = os.path.join(apk_pkg_meta_dir, f"{pkg_name}.list")
        with open(list_path, "w", encoding="utf-8") as lf:
            lf.write("\n".join(sorted(set(pkg_files))) + "\n")
        os.chmod(list_path, 0o644)

        # 7. Executar apk mkpkg nativo gerando pacote oficial ADB (sem xattrs do macOS)
        import grp
        import pwd
        import struct
        import subprocess
        import zlib
        if sys.platform == "darwin" and shutil.which("xattr"):
            subprocess.run(["xattr", "-cr", payload_dir], capture_output=True)
        env = os.environ.copy()
        env["COPYFILE_DISABLE"] = "1"
        conflict_pkgs = [p for p in ALL_VARIANTS if p != pkg_name]
        neg_deps = " ".join(f"!{p}" for p in conflict_pkgs)
        replaces_val = " ".join(conflict_pkgs)
        apk_depends = f"{depends} {neg_deps}".strip()
        mkpkg_prefix = []
        if sys.platform.startswith("linux") and hasattr(os, "geteuid") and os.geteuid() != 0 and shutil.which("unshare"):
            if subprocess.run(["unshare", "-r", "true"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                mkpkg_prefix = ["unshare", "-r"]
        cmd = mkpkg_prefix + [
            apk_bin, "mkpkg", "--xattrs=no",
            "-I", f"name:{pkg_name}",
            "-I", f"version:{pkg_version}",
            "-I", "arch:noarch",
            "-I", f"description:{description}",
            "-I", "url:https://github.com/Despensativo/ark-router",
            "-I", "license:MIT",
            "-I", f"depends:{apk_depends}",
            "-I", "provides:luci-app-ark-router-any=1",
            "-I", f"replaces:{replaces_val}",
            "-I", "tags:openwrt:section=luci",
            "-s", f"pre-install:{pre_install}",
            "-s", f"pre-upgrade:{pre_install}",
            "-s", f"post-install:{post_install}",
            "-s", f"post-upgrade:{post_install}",
            "-s", f"pre-deinstall:{pre_deinstall}",
            "-s", f"post-deinstall:{post_deinstall}",
            "-F", payload_dir,
            "-o", out_file
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, env=env)
        if res.returncode != 0:
            print(f"ERRO ao gerar pacote {pkg_name}: {res.stderr}", file=sys.stderr)
            sys.exit(res.returncode)

        # Normalizar user: root / group: root no bloco ADB 0 preservando scripts integrais
        with open(out_file, "rb") as fh:
            raw_apk = fh.read()
        if raw_apk.startswith(b"ADBd"):
            dec_apk = zlib.decompress(raw_apk[4:], -15)
            hdr0 = struct.unpack_from("<I", dec_apk, 8)[0]
            bsize0 = hdr0 & 0x3fffffff
            blk0 = dec_apk[8:8 + bsize0]
            st_p = os.stat(payload_dir)
            u_name = pwd.getpwuid(st_p.st_uid).pw_name.encode("utf-8")
            g_name = grp.getgrgid(st_p.st_gid).gr_name.encode("utf-8")
            if u_name != b"root" or g_name != b"root":
                u_tok = bytes([len(u_name)]) + u_name
                g_tok = bytes([len(g_name)]) + g_name
                pair = u_tok + g_tok
                if blk0.count(pair) == 1 and len(u_name) >= 4 and len(g_name) >= 4:
                    repl = (
                        b"\x04root" + (b"\x00" * (len(u_name) - 4))
                        + b"\x04root" + (b"\x00" * (len(g_name) - 4))
                    )
                    new_blk0 = blk0.replace(pair, repl, 1)
                    dec_apk = dec_apk[:8] + new_blk0 + dec_apk[8 + bsize0:]
                    comp = zlib.compressobj(9, zlib.DEFLATED, -15)
                    with open(out_file, "wb") as fh:
                        fh.write(b"ADBd" + comp.compress(dec_apk) + comp.flush())
            subprocess.run([apk_bin, "verify", "--allow-untrusted", out_file], check=True, capture_output=True, env=env)

    print(f"  [OK] Criado pacote oficial nativo (ADB): {out_file}")
    return out_file


def build_ebpf_engines_apk(pkg_version, out_dir):
    import subprocess
    bin_dir_env = os.environ.get("ARK_EBPF_BIN_DIR", "")
    shaper_candidates = [
        os.path.join(bin_dir_env, "ark-shaperd") if bin_dir_env else "",
        os.path.join(REPO_DIR, "..", "..", "ARK-Lab", "02-ark-shaper-ebpf-rust", "build", "ark-shaperd"),
    ]
    cone_candidates = [
        os.path.join(bin_dir_env, "ark-coned") if bin_dir_env else "",
        os.path.join(REPO_DIR, "..", "..", "ARK-Lab", "07-ark-cone-ebpf-rust", "build", "ark-coned"),
    ]
    shaper_bin = next((p for p in shaper_candidates if p and os.path.isfile(p)), "")
    cone_bin = next((p for p in cone_candidates if p and os.path.isfile(p)), "")
    if not shaper_bin or not cone_bin:
        print("  [SKIP] ark-ebpf-engines-aarch64: prebuilt binaries not found (set ARK_EBPF_BIN_DIR to include).")
        return None

    apk_bin = shutil.which("apk") or "/Users/user/.antigravity-tools-env/bin/apk" if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk") else (shutil.which("apk") or "/home/user/.local/bin/apk")
    out_file = os.path.join(out_dir, f"ark-ebpf-engines-aarch64-{pkg_version}.apk")
    with tempfile.TemporaryDirectory() as temp_dir:
        payload_dir = os.path.join(temp_dir, "payload")
        sbin_dir = os.path.join(payload_dir, "usr", "sbin")
        os.makedirs(sbin_dir, exist_ok=True)
        shutil.copy2(shaper_bin, os.path.join(sbin_dir, "ark-shaperd"))
        shutil.copy2(cone_bin, os.path.join(sbin_dir, "ark-coned"))
        os.chmod(payload_dir, 0o755)
        os.chmod(os.path.join(payload_dir, "usr"), 0o755)
        os.chmod(sbin_dir, 0o755)
        os.chmod(os.path.join(sbin_dir, "ark-shaperd"), 0o755)
        os.chmod(os.path.join(sbin_dir, "ark-coned"), 0o755)
        pre_install = os.path.join(temp_dir, "pre-install")
        with open(pre_install, "w", encoding="utf-8") as f:
            f.write("""#!/bin/sh
[ -n "${IPKG_INSTROOT:-}" ] || [ "${IPKG_NO_SCRIPT:-0}" = "1" ] && exit 0
case "$(uname -m 2>/dev/null || true)" in
    aarch64*|arm64*) exit 0 ;;
    *) echo "ERROR: ark-ebpf-engines-aarch64 requires 64-bit ARM (aarch64)." >&2; exit 1 ;;
esac
""")
        os.chmod(pre_install, 0o755)
        mkpkg_prefix = []
        if sys.platform.startswith("linux") and hasattr(os, "geteuid") and os.geteuid() != 0 and shutil.which("unshare"):
            if subprocess.run(["unshare", "-r", "true"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                mkpkg_prefix = ["unshare", "-r"]
        cmd = mkpkg_prefix + [
            apk_bin, "mkpkg", "--xattrs=no",
            "-I", "name:ark-ebpf-engines-aarch64",
            "-I", f"version:{pkg_version}",
            "-I", "arch:noarch",
            "-I", "description:ARK Router eBPF Engines (ARK Shaper v2 + ARK Cone v1.0, aarch64 static)",
            "-I", "url:https://github.com/Despensativo/ark-router",
            "-I", "license:GPL-2.0-only",
            "-I", "depends:kmod-sched kmod-sched-bpf tc-full",
            "-s", f"pre-install:{pre_install}",
            "-F", payload_dir,
            "-o", out_file,
        ]
        subprocess.run(cmd, check=True)
        shutil.copyfile(out_file, os.path.join(out_dir, "ark-ebpf-engines-aarch64.apk"))
        print(f"  [OK] Criado pacote complementar eBPF: {out_file}")
    return out_file

def main():
    if not os.path.isfile(VERSION_FILE):
        print(f"ERRO: {VERSION_FILE} não encontrado.", file=sys.stderr)
        sys.exit(1)

    # 0. Explicit SemVer bump only when --bump or ARK_BUMP=1 is requested (prevents accidental working-tree mutations)
    should_bump = ("--bump" in sys.argv or os.environ.get("ARK_BUMP") == "1") and "--no-bump" not in sys.argv and os.environ.get("ARK_NO_BUMP") != "1"
    note = None
    for i, arg in enumerate(sys.argv):
        if arg in ("--note", "-m") and i + 1 < len(sys.argv):
            note = sys.argv[i + 1]
            break

    if should_bump:
        from bump_version import bump_and_sync
        version, old_version, updated = bump_and_sync(note)
        print("=" * 60)
        print(f"ARK ROUTER: AUTO-INCREMENTO DE VERSÃO SemVer: v{old_version} -> v{version}")
        print("=" * 60)
    else:
        with open(VERSION_FILE, "r", encoding="utf-8") as f:
            version = f.read().strip()

    # Versão SemVer pura sem dependência obrigatória de sufixo -r
    pkg_version = version
    if os.environ.get("ARK_PKG_RELEASE"):
        pkg_version = f"{version}-r{os.environ.get('ARK_PKG_RELEASE')}"

    out_dir = os.environ.get("ARK_PACKAGE_OUTPUT_DIR", os.path.join(REPO_DIR, "dist", "sdk"))
    os.makedirs(out_dir, exist_ok=True)

    print("=" * 60)
    print(f"ARK ROUTER: COMPILAÇÃO LOCAL DE PACOTES APK (MAC) v{pkg_version}")
    print("=" * 60)

    # 1. Build Lite APK
    lite_desc = "ARK Router Lite dashboard for OpenWrt (Mac Native Build)"
    lite_file = build_apk_variant("luci-app-ark-router", pkg_version, LITE_DEPENDS, lite_desc, is_full=False)

    def _safe_copy(src, dst):
        if os.path.abspath(src) != os.path.abspath(dst):
            shutil.copyfile(src, dst)

    # Create Lite aliases
    _safe_copy(lite_file, os.path.join(out_dir, f"luci-app-ark-router-lite-{pkg_version}.apk"))
    _safe_copy(lite_file, os.path.join(out_dir, f"luci-app-ark-router-{version}-mac.apk"))
    _safe_copy(lite_file, os.path.join(out_dir, f"luci-app-ark-router-{version}-r1.apk"))
    _safe_copy(lite_file, os.path.join(out_dir, "luci-app-ark-router-lite.apk"))
    _safe_copy(lite_file, os.path.join(out_dir, "luci-app-ark-router.apk"))

    # 2. Build Full APK
    full_desc = "ARK Router Full dashboard for OpenWrt (Mac Native Build)"
    full_file = build_apk_variant("luci-app-ark-router-full", pkg_version, FULL_DEPENDS, full_desc, is_full=True)

    # Create Full aliases
    _safe_copy(full_file, os.path.join(out_dir, f"luci-app-ark-router-full-{version}-r1.apk"))
    _safe_copy(full_file, os.path.join(out_dir, "luci-app-ark-router-full.apk"))

    # 3. Build AP Satellite APK (lean 16 MB Flash flavor without edge-router deps)
    ap_desc = "ARK Router AP Satellite dashboard for OpenWrt (16 MB Flash, Mac Native Build)"
    ap_file = build_apk_variant("luci-app-ark-router-ap", pkg_version, AP_DEPENDS, ap_desc, is_full=False, is_ap=True)

    # Create AP aliases
    _safe_copy(ap_file, os.path.join(out_dir, f"luci-app-ark-router-ap-{version}-r1.apk"))
    _safe_copy(ap_file, os.path.join(out_dir, "luci-app-ark-router-ap.apk"))

    # 4. Build companion eBPF engines APK (aarch64 static ark-shaperd + ark-coned)
    build_ebpf_engines_apk(pkg_version, out_dir)

    print("=" * 60)
    print("Todos os pacotes APK foram construídos com sucesso:")
    for f in sorted(os.listdir(out_dir)):
        if f.endswith(".apk") and not f.startswith("._") and version in f:
            p = os.path.join(out_dir, f)
            sz = os.path.getsize(p) / 1024
            print(f"  • {f:<42} ({sz:.1f} KB)")
    print("=" * 60)

if __name__ == "__main__":
    main()
