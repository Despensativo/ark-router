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

POSTINST_SCRIPT = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
chmod +x /usr/sbin/equipe-dashboard-control 2>/dev/null || true
chmod +x /usr/sbin/ark-doctor 2>/dev/null || true
chmod +x /usr/sbin/equipe-traffic-history 2>/dev/null || true
chmod +x /usr/sbin/ark-autowan-daemon 2>/dev/null || true
chmod +x /usr/sbin/ark-port-ledd /usr/sbin/ark-rainbowd /usr/sbin/ark-* /usr/sbin/starlink-* 2>/dev/null || true
chmod +x /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/ark-control 2>/dev/null || true
chmod +x /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/ppp/ip-up.d/* /etc/odhcp6c.user.d/* /lib/netifd/proto/*.sh 2>/dev/null || true
chmod +x /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /usr/libexec/ark-theme-led 2>/dev/null || true
chmod 0600 /etc/config/starlink_telemetry 2>/dev/null || true
chmod +x /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export /www/cgi-bin/ark-cluster-api 2>/dev/null || true
chmod +x /etc/init.d/ark-* /etc/init.d/equipe-* /etc/init.d/starlink-* 2>/dev/null || true
chmod +x /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* 2>/dev/null || true
rm -f /etc/rc.d/K98ark-safe-shutdown /etc/rc.d/S22ark-firewall-guard 2>/dev/null || true
_ark_pi_rp="${ARK_ROOT:-}"
for _ucid in 99-ark-cone-rom 99-ark-router-dhcp-sanitize 99-ark-router-doctor 99-ark-router-leds 99-ark-router-mwan3 99-ark-router-ntp-clock 99-ark-router-theme 99-ark-router-uhttpd 99-ark-router-upnp 99-ark-router-wifi 99-ark-shaper-rom 99-ark-uhttpd-turbo; do
	[ -f "/etc/uci-defaults/$_ucid" ] && /bin/sh "/etc/uci-defaults/$_ucid" >/dev/null 2>&1 && rm -f "/etc/uci-defaults/$_ucid" 2>/dev/null || true
done
[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable >/dev/null 2>&1 || true
[ -x /etc/init.d/ark-safe-shutdown ] && /etc/init.d/ark-safe-shutdown enable >/dev/null 2>&1 || true
chmod +x /etc/init.d/equipe-traffic-history 2>/dev/null || true
chmod +x /etc/init.d/ark-speedify 2>/dev/null || true
chmod +x /etc/init.d/ark-zerotier-ram 2>/dev/null || true
chmod +x /etc/init.d/ark-firewall-guard 2>/dev/null || true
chmod +x /etc/init.d/ark-autowan 2>/dev/null || true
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
(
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

PRERM_SCRIPT = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
case "${1:-}:${2:-}" in *upgrade*) exit 0 ;; esac
for svc in ark-cone ark-shaper ark-clock-preserver ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch ark-roam-rebind ark-rrmd ark-einat; do
	[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" stop >/dev/null 2>&1 || true
	[ -x "/etc/init.d/$svc" ] && "/etc/init.d/$svc" disable >/dev/null 2>&1 || true
done
rm -f /usr/share/nftables.d/chain-pre/*/10-ark-einat.nft /usr/share/nftables.d/chain-pre/*/10-ark-dns-bypass.nft /tmp/ark-einat.toml /tmp/ark-einat.status 2>/dev/null || true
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
rm -f /etc/ark/apply_starlink.sh /etc/ark/ark_starlink.nft /etc/msmtprc 2>/dev/null || true
[ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
exit 0
"""

POSTRM_SCRIPT = """#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0
[ "${IPKG_NO_SCRIPT}" = "1" ] && exit 0
rm -f /tmp/luci-indexcache /tmp/ark-*.cache /tmp/ark-*-cache.json /tmp/ark-*-cache.ts 2>/dev/null || true
rm -rf /tmp/luci-modulecache/* 2>/dev/null || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
"""

CONFFILES_CONTENT = """/etc/config/equipe_dashboard
/etc/config/equipe_devices
/etc/config/qos_equipe
/etc/config/equipe_perf
/etc/config/starlink_telemetry
/etc/config/ark_shaper
/etc/config/ark_cone
"""

ALL_VARIANTS = ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap")
AP_SKIP_INIT_SERVICES = ("ark-zerotier-ram", "ark-firewall-guard", "ark-pppoe-early", "ark-cone", "ark-shaper")


def _make_preinst_script(is_full=False, is_ap=False):
    fresh_min_kb = 1500 if is_ap else (35000 if is_full else 2500)
    return f"""#!/bin/sh
[ -n "${{IPKG_INSTROOT}}" ] && exit 0
[ "${{IPKG_NO_SCRIPT}}" = "1" ] && exit 0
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
exit 0
"""


def _filter_ap_postinst(script_text):
    return "\n".join(
        line for line in script_text.splitlines()
        if not any(f"/etc/init.d/{svc} " in line for svc in AP_SKIP_INIT_SERVICES)
    ) + "\n"


def build_ipk_variant(pkg_name, pkg_version, depends, description, is_full=False, is_ap=False):
    is_ap = is_ap or (pkg_name == "luci-app-ark-router-ap")
    if not is_ap:
        depends = augment_qos_dependencies(depends, "opkg")
    out_dir = os.environ.get("ARK_PACKAGE_OUTPUT_DIR", os.path.join(REPO_DIR, "dist", "sdk"))
    os.makedirs(out_dir, exist_ok=True)
    out_file = os.path.join(out_dir, f"{pkg_name}-{pkg_version}.ipk")

    now = int(time.time())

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

        # 3. Clean up non-package artifacts and v2 staging
        for dead_path in [
            os.path.join(payload_dir, "etc", "etc"),
            os.path.join(payload_dir, "usr", "usr"),
            os.path.join(payload_dir, "www", "www"),
            os.path.join(payload_dir, "etc", "mwan3.user"),
        ]:
            if os.path.exists(dead_path):
                if os.path.isdir(dead_path):
                    shutil.rmtree(dead_path)
                else:
                    os.remove(dead_path)

        for dirpath, _, filenames in os.walk(payload_dir):
            for fname in filenames:
                if "_v2." in fname or fname.endswith("-v2.json") or fname.startswith("._") or fname == ".DS_Store":
                    try:
                        os.remove(os.path.join(dirpath, fname))
                    except OSError:
                        pass

        # 4. Set version file
        ver_dir = os.path.join(payload_dir, "usr", "share", "ark-router")
        os.makedirs(ver_dir, exist_ok=True)
        version_num = pkg_version.split("-")[0]
        with open(os.path.join(ver_dir, "VERSION"), "w", encoding="utf-8") as f:
            f.write(f"{version_num}\n")

        # 5. L7-P0-03: Keep both Lite and Full strictly Architecture: all (never embed aarch64 ELF starlink-dish).
        # root/usr/bin/starlink-dish stays intact in Git as an official release asset fetched on demand on aarch64.
        starlink_bin = os.path.join(payload_dir, "usr", "bin", "starlink-dish")
        if os.path.exists(starlink_bin):
            os.remove(starlink_bin)
        usr_bin_dir = os.path.join(payload_dir, "usr", "bin")
        if os.path.isdir(usr_bin_dir) and not os.listdir(usr_bin_dir):
            os.rmdir(usr_bin_dir)

        # 6. Build data.tar.gz in memory
        data_buf = io.BytesIO()
        with tarfile.open(fileobj=data_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
            # Add root dir entry "."
            root_info = tarfile.TarInfo(name=".")
            root_info.type = tarfile.DIRTYPE
            root_info.mode = 0o755
            root_info.mtime = now
            root_info.uid = 0
            root_info.gid = 0
            root_info.uname = "root"
            root_info.gname = "root"
            root_info.pax_headers = {}
            tar.addfile(root_info)

            for dirpath, dirnames, filenames in os.walk(payload_dir):
                dirnames.sort()
                filenames.sort()
                rel_dir = os.path.relpath(dirpath, payload_dir)
                arc_dir = "." if rel_dir == "." else f"./{rel_dir}"

                if rel_dir != ".":
                    d_info = tar.gettarinfo(dirpath, arcname=arc_dir)
                    d_info.uid = 0
                    d_info.gid = 0
                    d_info.uname = "root"
                    d_info.gname = "root"
                    d_info.mode = 0o755
                    d_info.mtime = now
                    d_info.pax_headers = {}
                    tar.addfile(d_info)

                for f in filenames:
                    if f.startswith("._") or f == ".DS_Store":
                        continue
                    file_path = os.path.join(dirpath, f)
                    arc_path = f"{arc_dir}/{f}"

                    f_info = tar.gettarinfo(file_path, arcname=arc_path)
                    f_info.uid = 0
                    f_info.gid = 0
                    f_info.uname = "root"
                    f_info.gname = "root"
                    f_info.mtime = now
                    f_info.pax_headers = {}

                    is_exec = (
                        arc_path not in ("./usr/lib/ark/modules/rrm.sh", "./usr/lib/ark/modules/rrm_adv.sh")
                        and (
                            arc_path.startswith("./usr/sbin/")
                            or arc_path.startswith("./usr/bin/")
                            or arc_path.startswith("./usr/libexec/")
                            or arc_path.startswith("./www/cgi-bin/")
                            or arc_path.startswith("./etc/init.d/")
                            or arc_path.startswith("./etc/uci-defaults/")
                            or arc_path.startswith("./etc/hotplug.d/")
                            or arc_path.startswith("./etc/ppp/ip-up.d/")
                            or arc_path.startswith("./etc/odhcp6c.user.d/")
                            or arc_path.startswith("./lib/netifd/proto/")
                            or arc_path == "./usr/lib/ark/ark-control"
                            or arc_path.endswith(".sh")
                            or arc_path.endswith(".uc")
                            or arc_path.endswith(".qos")
                        )
                    )
                    f_info.mode = 0o755 if is_exec else 0o644

                    with open(file_path, "rb") as fh:
                        tar.addfile(f_info, fh)

        data_bytes = data_buf.getvalue()

        # 7. Build control.tar.gz in memory
        conflict_pkgs = ", ".join(p for p in ALL_VARIANTS if p != pkg_name)
        control_content = f"""Package: {pkg_name}
Version: {pkg_version}
Depends: {depends}
Conflicts: {conflict_pkgs}
Replaces: {conflict_pkgs}
Section: luci
Architecture: all
Maintainer: ARK Router contributors
License: MIT
Description: {description}
"""

        control_buf = io.BytesIO()
        with tarfile.open(fileobj=control_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
            # Entry: .
            root_info = tarfile.TarInfo(name=".")
            root_info.type = tarfile.DIRTYPE
            root_info.mode = 0o755
            root_info.mtime = now
            root_info.uid = 0
            root_info.gid = 0
            root_info.uname = "root"
            root_info.gname = "root"
            root_info.pax_headers = {}
            tar.addfile(root_info)

            # File: ./control
            c_info = tarfile.TarInfo(name="./control")
            c_data = control_content.encode("utf-8")
            c_info.size = len(c_data)
            c_info.mode = 0o644
            c_info.mtime = now
            c_info.uid = 0
            c_info.gid = 0
            c_info.uname = "root"
            c_info.gname = "root"
            c_info.pax_headers = {}
            tar.addfile(c_info, io.BytesIO(c_data))

            # File: ./conffiles
            cf_info = tarfile.TarInfo(name="./conffiles")
            cf_data = CONFFILES_CONTENT.encode("utf-8")
            cf_info.size = len(cf_data)
            cf_info.mode = 0o644
            cf_info.mtime = now
            cf_info.uid = 0
            cf_info.gid = 0
            cf_info.uname = "root"
            cf_info.gname = "root"
            cf_info.pax_headers = {}
            tar.addfile(cf_info, io.BytesIO(cf_data))

            # File: ./preinst
            pre_in_info = tarfile.TarInfo(name="./preinst")
            pre_in_data = _make_preinst_script(is_full=is_full, is_ap=is_ap).encode("utf-8")
            pre_in_info.size = len(pre_in_data)
            pre_in_info.mode = 0o755
            pre_in_info.mtime = now
            pre_in_info.uid = 0
            pre_in_info.gid = 0
            pre_in_info.uname = "root"
            pre_in_info.gname = "root"
            pre_in_info.pax_headers = {}
            tar.addfile(pre_in_info, io.BytesIO(pre_in_data))

            # File: ./postinst
            p_info = tarfile.TarInfo(name="./postinst")
            postinst_body = _filter_ap_postinst(POSTINST_SCRIPT) if is_ap else POSTINST_SCRIPT
            p_data = postinst_body.encode("utf-8")
            p_info.size = len(p_data)
            p_info.mode = 0o755
            p_info.mtime = now
            p_info.uid = 0
            p_info.gid = 0
            p_info.uname = "root"
            p_info.gname = "root"
            p_info.pax_headers = {}
            tar.addfile(p_info, io.BytesIO(p_data))

            # File: ./prerm
            pre_rm_info = tarfile.TarInfo(name="./prerm")
            pre_rm_data = PRERM_SCRIPT.encode("utf-8")
            pre_rm_info.size = len(pre_rm_data)
            pre_rm_info.mode = 0o755
            pre_rm_info.mtime = now
            pre_rm_info.uid = 0
            pre_rm_info.gid = 0
            pre_rm_info.uname = "root"
            pre_rm_info.gname = "root"
            pre_rm_info.pax_headers = {}
            tar.addfile(pre_rm_info, io.BytesIO(pre_rm_data))

            # File: ./postrm
            pr_info = tarfile.TarInfo(name="./postrm")
            pr_data = POSTRM_SCRIPT.encode("utf-8")
            pr_info.size = len(pr_data)
            pr_info.mode = 0o755
            pr_info.mtime = now
            pr_info.uid = 0
            pr_info.gid = 0
            pr_info.uname = "root"
            pr_info.gname = "root"
            pr_info.pax_headers = {}
            tar.addfile(pr_info, io.BytesIO(pr_data))

        control_bytes = control_buf.getvalue()

        # 8. Create debian-binary content
        debian_binary = b"2.0\n"

        # 9. Pack final .ipk archive (tar.gz container)
        with tarfile.open(out_file, mode="w:gz", format=tarfile.GNU_FORMAT) as tar:
            # ./debian-binary
            db_info = tarfile.TarInfo(name="./debian-binary")
            db_info.size = len(debian_binary)
            db_info.mode = 0o644
            db_info.mtime = now
            db_info.uid = 0
            db_info.gid = 0
            db_info.uname = "root"
            db_info.gname = "root"
            db_info.pax_headers = {}
            tar.addfile(db_info, io.BytesIO(debian_binary))

            # ./data.tar.gz
            dt_info = tarfile.TarInfo(name="./data.tar.gz")
            dt_info.size = len(data_bytes)
            dt_info.mode = 0o644
            dt_info.mtime = now
            dt_info.uid = 0
            dt_info.gid = 0
            dt_info.uname = "root"
            dt_info.gname = "root"
            dt_info.pax_headers = {}
            tar.addfile(dt_info, io.BytesIO(data_bytes))

            # ./control.tar.gz
            ct_info = tarfile.TarInfo(name="./control.tar.gz")
            ct_info.size = len(control_bytes)
            ct_info.mode = 0o644
            ct_info.mtime = now
            ct_info.uid = 0
            ct_info.gid = 0
            ct_info.uname = "root"
            ct_info.gname = "root"
            ct_info.pax_headers = {}
            tar.addfile(ct_info, io.BytesIO(control_bytes))

    print(f"  [OK] Criado: {out_file}")
    return out_file

def main():
    if not os.path.isfile(VERSION_FILE):
        print(f"ERRO: {VERSION_FILE} não encontrado.", file=sys.stderr)
        sys.exit(1)

    with open(VERSION_FILE, "r", encoding="utf-8") as f:
        version = f.read().strip()

    pkg_release = "1"
    makefile_path = os.path.join(REPO_DIR, "Makefile")
    if os.path.isfile(makefile_path):
        import re
        with open(makefile_path, "r", encoding="utf-8") as f:
            m = re.search(r"PKG_RELEASE\s*:=\s*([0-9]+)", f.read())
            if m:
                pkg_release = m.group(1).strip()
    if os.environ.get("ARK_PKG_RELEASE"):
        pkg_release = os.environ.get("ARK_PKG_RELEASE")
    if len(sys.argv) > 1 and sys.argv[1].isdigit():
        pkg_release = sys.argv[1]

    pkg_version = f"{version}-r{pkg_release}"
    out_dir = os.environ.get("ARK_PACKAGE_OUTPUT_DIR", os.path.join(REPO_DIR, "dist", "sdk"))
    os.makedirs(out_dir, exist_ok=True)

    print("=" * 60)
    print(f"ARK ROUTER: COMPILAÇÃO LOCAL DE PACOTES IPK (MAC) v{pkg_version}")
    print("=" * 60)

    lite_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci, ca-bundle, curl"
    full_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci, ca-bundle, curl"
    ap_depends = "luci-base, rpcd, rpcd-mod-file, rpcd-mod-luci, iwinfo"

    # 1. Build Lite IPK
    lite_desc = "Executive Control & Operational Dashboard for OpenWrt / LuCI (Lite)"
    lite_file = build_ipk_variant("luci-app-ark-router", pkg_version, lite_depends, lite_desc, is_full=False)

    # Aliases
    shutil.copyfile(lite_file, os.path.join(out_dir, f"luci-app-ark-router-lite-{pkg_version}.ipk"))
    shutil.copyfile(lite_file, os.path.join(out_dir, "luci-app-ark-router-lite.ipk"))
    shutil.copyfile(lite_file, os.path.join(out_dir, "luci-app-ark-router.ipk"))

    # 2. Build Full IPK
    full_desc = "Executive Control & Operational Dashboard for OpenWrt / LuCI (Full)"
    full_file = build_ipk_variant("luci-app-ark-router-full", pkg_version, full_depends, full_desc, is_full=True)

    # Aliases
    shutil.copyfile(full_file, os.path.join(out_dir, "luci-app-ark-router-full.ipk"))

    # 3. Build AP Satellite IPK (lean 16 MB Flash flavor without edge-router/QoS deps)
    ap_desc = "Executive Control & Operational Dashboard for OpenWrt / LuCI (AP Satellite)"
    ap_file = build_ipk_variant("luci-app-ark-router-ap", pkg_version, ap_depends, ap_desc, is_full=False, is_ap=True)

    # Aliases
    shutil.copyfile(ap_file, os.path.join(out_dir, "luci-app-ark-router-ap.ipk"))

    print("=" * 60)
    print("Todos os pacotes IPK foram construídos com sucesso:")
    for f in sorted(os.listdir(out_dir)):
        if f.endswith(".ipk") and not f.startswith("._") and version in f:
            p = os.path.join(out_dir, f)
            sz = os.path.getsize(p) / 1024
            print(f"  • {f:<42} ({sz:.1f} KB)")
    print("=" * 60)

if __name__ == "__main__":
    main()
