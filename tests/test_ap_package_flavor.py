#!/usr/bin/env python3
"""
Fase 0A — Comprehensive Regression Suite for the 3rd Official Flavor `luci-app-ark-router-ap`.

Verifies end-to-end:
- Makefile lean DEPENDS (zero mwan3/sqm/tc-full/upnp/nlbwmon/irqbalance/kmod-tun/QoS),
  triple mutual CONFLICTS, preinst >= 1500 KB execution, lean postinst (no edge-router daemons).
- Real APK and IPK builds (`build-apk-mac.py`, `build-ipk-mac.py`) + `build-apk-manual-wsl.sh`
  without `augment_qos_dependencies()` for `-ap`, triple mutual exclusion, lean postinst.
- Real POSIX `/bin/sh` execution of `ezsetup.sh` (`ark_actual_profile`, `ark_installed_profile`,
  `ark_update_asset_name`, `ark_remove_opposite_profile`, `ark_install_package_file` `det_pkg`)
  preserving `ap` on auto-updates even on high-RAM AArch64 hardware.
- Real POSIX `/bin/sh` execution of `scripts/install.sh` and `scripts/uninstall.sh` for `ap` flavor.
- Real Node.js execution of `src/modules/system.js` preserving `ap` assets and labels in UI.
- Documentation promotion and freshness (`ARK_SMART_RRM_AND_ROAMING_PLAN.md`, `README.md`, `WPAD_UPGRADE_AND_WIFI6_ROAMING.md`).
"""

import io
import os
import re
import shutil
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
TESTS_DIR = REPO / "tests"
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

import test_harness  # noqa: E402

EXPECTED_AP_DEPENDS = {
    "luci-base",
    "rpcd",
    "iwinfo",
    "luci-app-package-manager",
    "luci-app-uhttpd",
    "luci-i18n-uhttpd-pt-br",
}

FORBIDDEN_AP_DEPENDS = {
    "luci-app-attendedsysupgrade",
    "attendedsysupgrade-common",
    "owut",
    "mwan3",
    "luci-app-mwan3",
    "sqm-scripts",
    "luci-app-sqm",
    "tc-full",
    "kmod-ifb",
    "kmod-sched",
    "kmod-sched-core",
    "kmod-sched-cake",
    "kmod-sched-ctinfo",
    "kmod-sched-act-police",
    "miniupnpd-nftables",
    "luci-app-upnp",
    "nlbwmon",
    "luci-app-nlbwmon",
    "irqbalance",
    "kmod-tun",
    "zerotier",
    "kmod-jool-netfilter",
    "jool-tools-netfilter",
    "afcd",
    "libcurl",
}

FORBIDDEN_PHASE4_ALL_FLAVORS = ("afcd", "libcurl")

AP_SKIPPED_INIT_SERVICES = ("ark-pppoe-early", "ark-zerotier-ram", "ark-firewall-guard", "ark-cone", "ark-shaper")


def _find_apk_bin():
    return shutil.which("apk") or (
        "/Users/user/.antigravity-tools-env/bin/apk"
        if os.path.isfile("/Users/user/.antigravity-tools-env/bin/apk")
        else None
    )


def _make_exec(path: Path, body: str):
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


class TestApPackageFlavor(unittest.TestCase):
    def test_01_makefile_ap_preinst_1500kb_and_postinst_lean(self):
        """Makefile -ap preinst enforces >= 1500 KB in real /bin/sh and postinst skips edge-router init scripts."""
        mk = (REPO / "Makefile").read_text(encoding="utf-8")
        m_pre = re.search(r"define Package/luci-app-ark-router-ap/preinst\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_pre, "Missing Package/luci-app-ark-router-ap/preinst")
        # Unescape Make's $$ -> $
        preinst_sh = m_pre.group(1).replace("$$", "$")

        with tempfile.TemporaryDirectory(prefix="ark_ap_preinst_") as td:
            td_p = Path(td)
            sc = td_p / "preinst.sh"
            _make_exec(sc, preinst_sh)
            fake_bin = td_p / "bin"
            fake_bin.mkdir()

            # 1200 KB free -> MUST reject (exit 1)
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'Filesystem 1024-blocks Used Available Capacity Mounted on'\necho 'overlayfs 6080 4880 1200 80% /overlay'\n")
            env = os.environ.copy()
            env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
            env.pop("IPKG_INSTROOT", None)
            r_low = subprocess.run(["sh", str(sc)], env=env, capture_output=True, text=True)
            self.assertNotEqual(r_low.returncode, 0, "AP preinst must reject 1200 KB < 1500 KB")
            self.assertIn("1.5 MB", r_low.stderr)

            # 1800 KB free -> MUST accept (exit 0)
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'Filesystem 1024-blocks Used Available Capacity Mounted on'\necho 'overlayfs 6080 4280 1800 70% /overlay'\n")
            r_ok = subprocess.run(["sh", str(sc)], env=env, capture_output=True, text=True)
            self.assertEqual(r_ok.returncode, 0, f"AP preinst must accept 1800 KB >= 1500 KB: {r_ok.stderr}")

            # Upgrade / flavor migration (usr/share/ark-router/VERSION present, like live 73.10 with 1356 KB free):
            # 1356 KB >= 650 KB -> MUST accept; 500 KB < 650 KB -> MUST reject
            froot = td_p / "upg_root"
            ver_p = froot / "usr" / "share" / "ark-router" / "VERSION"
            ver_p.parent.mkdir(parents=True)
            ver_p.write_text("2.2.37\n", encoding="utf-8")
            env_upg = dict(env, ARK_ROOT=str(froot))
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'Filesystem 1024-blocks Used Available Capacity Mounted on'\necho 'overlayfs 6080 4724 1356 78% /overlay'\n")
            r_upg_ok = subprocess.run(["sh", str(sc)], env=env_upg, capture_output=True, text=True)
            self.assertEqual(r_upg_ok.returncode, 0, f"AP preinst upgrade must accept 1356 KB >= 650 KB: {r_upg_ok.stderr}")
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'Filesystem 1024-blocks Used Available Capacity Mounted on'\necho 'overlayfs 6080 5580 500 92% /overlay'\n")
            r_upg_low = subprocess.run(["sh", str(sc)], env=env_upg, capture_output=True, text=True)
            self.assertNotEqual(r_upg_low.returncode, 0, "AP preinst upgrade must reject 500 KB < 650 KB")
            self.assertIn("650 KB", r_upg_low.stderr)

        m_post = re.search(r"define Package/luci-app-ark-router-ap/postinst\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_post, "Missing Package/luci-app-ark-router-ap/postinst")
        post_body = m_post.group(1)
        for svc in AP_SKIPPED_INIT_SERVICES:
            self.assertNotIn(f"/etc/init.d/{svc} enable", post_body, f"AP postinst must not enable {svc}")
        for svc in ("ark-clock-preserver", "ark-safe-shutdown", "ark-hardware-tune", "ark-roam-rebind"):
            self.assertIn(f"/etc/init.d/{svc} enable", post_body, f"AP postinst must still enable {svc}")

        # Phase 4: rrm_adv.sh (0644), ark-rrmd-11k.uc (0755), and ZERO afcd/libcurl in DEPENDS across all 3 flavors
        m_ep = re.search(r"define ArkEnsureExecPerms\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m_ep, "Missing ArkEnsureExecPerms in Makefile")
        self.assertIn("ark-rrmd-11k.uc", m_ep.group(1))
        self.assertIn("chmod 0644 $(1)/usr/lib/ark/modules/rrm.sh $(1)/usr/lib/ark/modules/rrm_adv.sh", m_ep.group(1))
        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_pkg = re.search(rf"define Package/{re.escape(pkg)}\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_pkg, f"Missing Package/{pkg} block in Makefile")
            m_deps = re.search(r"DEPENDS:=([^\n]+)", m_pkg.group(1))
            self.assertIsNotNone(m_deps, f"Missing DEPENDS in {pkg}")
            for forb in FORBIDDEN_PHASE4_ALL_FLAVORS:
                self.assertNotIn(forb, m_deps.group(1), f"Makefile {pkg} DEPENDS must NEVER pull {forb}")
            m_p = re.search(rf"define Package/{re.escape(pkg)}/postinst\n(.*?)endef", mk, re.S)
            self.assertIsNotNone(m_p)
            self.assertIn("/usr/lib/ark/ark-rrmd-11k.uc", m_p.group(1))
            self.assertIn("chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh", m_p.group(1))

    def test_02_real_apk_and_ipk_ap_dependencies_and_wsl_builder(self):
        """Real APK & IPK builds for -ap omit QoS/edge-router deps and edge-router postinst services."""
        with tempfile.TemporaryDirectory(prefix="ark_ap_build_") as td:
            env = os.environ.copy()
            env["COPYFILE_DISABLE"] = "1"
            env["ARK_PACKAGE_OUTPUT_DIR"] = td

            # IPK
            r_ipk = subprocess.run(
                [sys.executable, str(REPO / "scripts" / "build-ipk-mac.py"), "--no-bump"],
                cwd=str(REPO),
                env=env,
                capture_output=True,
                text=True,
                timeout=60,
            )
            self.assertEqual(r_ipk.returncode, 0, r_ipk.stderr)
            with tarfile.open(Path(td) / "luci-app-ark-router-ap.ipk", "r:gz") as outer:
                ctrl_raw = outer.extractfile("./control.tar.gz").read()
            with tarfile.open(fileobj=io.BytesIO(ctrl_raw), mode="r:gz") as ctar:
                ctrl_txt = ctar.extractfile("./control").read().decode("utf-8")
                postinst_txt = ctar.extractfile("./postinst").read().decode("utf-8")

            m_dep = re.search(r"^Depends:\s*(.+)$", ctrl_txt, re.M)
            self.assertIsNotNone(m_dep)
            ipk_deps = {d.strip() for d in m_dep.group(1).split(",") if d.strip()}
            self.assertFalse(ipk_deps & FORBIDDEN_AP_DEPENDS, f"AP IPK pulled forbidden deps: {ipk_deps & FORBIDDEN_AP_DEPENDS}")
            for svc in AP_SKIPPED_INIT_SERVICES:
                self.assertNotIn(f"/etc/init.d/{svc} ", postinst_txt, f"AP IPK postinst must skip {svc}")

            # Verify Phase 4 permissions & zero afcd/libcurl DEPENDS across all 3 real IPK flavors
            for ipk_alias in ("luci-app-ark-router.ipk", "luci-app-ark-router-full.ipk", "luci-app-ark-router-ap.ipk"):
                with tarfile.open(Path(td) / ipk_alias, "r:gz") as outer:
                    c_raw = outer.extractfile("./control.tar.gz").read()
                    d_raw = outer.extractfile("./data.tar.gz").read()
                with tarfile.open(fileobj=io.BytesIO(c_raw), mode="r:gz") as ctar:
                    c_txt = ctar.extractfile("./control").read().decode("utf-8")
                    p_txt = ctar.extractfile("./postinst").read().decode("utf-8")
                    pre_txt = ctar.extractfile("./preinst").read().decode("utf-8")
                self.assertIn("-lt 650", pre_txt, f"{ipk_alias} preinst must support 650 KB upgrade threshold")
                m_d = re.search(r"^Depends:\s*(.+)$", c_txt, re.M)
                self.assertIsNotNone(m_d)
                for forb in FORBIDDEN_PHASE4_ALL_FLAVORS:
                    self.assertNotIn(forb, m_d.group(1), f"{ipk_alias} Depends must NEVER include {forb}")
                self.assertIn("/usr/lib/ark/ark-rrmd-11k.uc", p_txt)
                self.assertIn("chmod 0644 /usr/lib/ark/modules/rrm.sh /usr/lib/ark/modules/rrm_adv.sh", p_txt)
                d_modes = {}
                with tarfile.open(fileobj=io.BytesIO(d_raw), mode="r:gz") as dtar:
                    for m in dtar.getmembers():
                        d_modes[m.name.lstrip("./")] = m.mode & 0o777
                if (REPO / "root/usr/lib/ark/modules/rrm_adv.sh").is_file():
                    self.assertEqual(d_modes.get("usr/lib/ark/modules/rrm_adv.sh"), 0o644, f"{ipk_alias} rrm_adv.sh must be 0644")
                if (REPO / "root/usr/lib/ark/ark-rrmd-11k.uc").is_file():
                    self.assertEqual(d_modes.get("usr/lib/ark/ark-rrmd-11k.uc"), 0o755, f"{ipk_alias} ark-rrmd-11k.uc must be 0755")

            # APK
            apk_bin = _find_apk_bin()
            if apk_bin:
                r_apk = subprocess.run(
                    [sys.executable, str(REPO / "scripts" / "build-apk-mac.py"), "--no-bump"],
                    cwd=str(REPO),
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=60,
                )
                self.assertEqual(r_apk.returncode, 0, r_apk.stderr)
                dump = subprocess.run(
                    [apk_bin, "adbdump", str(Path(td) / "luci-app-ark-router-ap.apk")],
                    capture_output=True,
                    text=True,
                    env=env,
                )
                self.assertEqual(dump.returncode, 0, dump.stderr)
                m_deps_sec = re.search(r"  depends:.*?\n((?:    - .*\n)+)", dump.stdout)
                self.assertIsNotNone(m_deps_sec, "Could not parse depends from APK adbdump")
                apk_deps = {line.strip().lstrip("- ").strip("'\"") for line in m_deps_sec.group(1).splitlines()}
                pos_deps = {d for d in apk_deps if not d.startswith("!")}
                neg_deps = {d for d in apk_deps if d.startswith("!")}
                self.assertEqual(pos_deps, EXPECTED_AP_DEPENDS, f"AP APK positive deps mismatch: {pos_deps}")
                self.assertEqual(neg_deps, {"!luci-app-ark-router", "!luci-app-ark-router-full"})
                self.assertFalse(pos_deps & FORBIDDEN_AP_DEPENDS)

                # Verify zero afcd/libcurl in DEPENDS across all 3 real APK flavors
                for apk_alias in ("luci-app-ark-router.apk", "luci-app-ark-router-full.apk", "luci-app-ark-router-ap.apk"):
                    d_all = subprocess.run(
                        [apk_bin, "adbdump", str(Path(td) / apk_alias)],
                        capture_output=True, text=True, env=env,
                    )
                    self.assertEqual(d_all.returncode, 0, d_all.stderr)
                    m_ds = re.search(r"  depends:.*?\n((?:    - .*\n)+)", d_all.stdout)
                    self.assertIsNotNone(m_ds)
                    all_deps = {line.strip().lstrip("- ").strip("'\"") for line in m_ds.group(1).splitlines()}
                    for forb in FORBIDDEN_PHASE4_ALL_FLAVORS:
                        self.assertNotIn(forb, all_deps, f"{apk_alias} depends must NEVER include {forb}")

        # WSL manual APK builder checks (full parity with build-apk-mac.py)
        wsl_path = REPO / "scripts" / "build-apk-manual-wsl.sh"
        wsl_sh = wsl_path.read_text(encoding="utf-8")
        chk = subprocess.run(["sh", "-n", str(wsl_path)], capture_output=True, text=True)
        self.assertEqual(chk.returncode, 0, chk.stderr)
        if shutil.which("shellcheck"):
            sc_wsl = subprocess.run(["shellcheck", "-s", "sh", "-S", "error", str(wsl_path)], capture_output=True, text=True)
            self.assertEqual(sc_wsl.returncode, 0, sc_wsl.stdout + sc_wsl.stderr)
        self.assertIn('build_variant "${PKG_BASE_NAME}-ap"', wsl_sh)
        self.assertIn('provides:${PKG_BASE_NAME}-any=1', wsl_sh)
        self.assertIn('replaces:${conflict_pkgs}', wsl_sh)
        self.assertIn('rm -f "$pkg_root/www/luci-static/resources/view/equipe-dashboard/overview_v2."*', wsl_sh)
        self.assertIn('"$pkg_root/usr/bin/starlink-dish"', wsl_sh)
        self.assertIn("/etc/init.d/ark-roam-rebind enable", wsl_sh)
        self.assertIn("/etc/init.d/ark-rrmd", wsl_sh)
        self.assertIn("-lt 650", wsl_sh)
        m_ap_case = re.search(r'"\$\{PKG_BASE_NAME\}-ap"\)(.*?);;', wsl_sh, re.S)
        self.assertIsNotNone(m_ap_case, "build-apk-manual-wsl.sh missing -ap case")
        self.assertNotIn("qos_package_deps.py", m_ap_case.group(1), "build-apk-manual-wsl.sh must not augment QoS deps for -ap")

        # Execute the real staging permission block from build-apk-manual-wsl.sh on a temp tree
        m_perm_blk = re.search(
            r'(find "\$pkg_root" -type d -exec chmod 0755 \{\} \+.*?chmod 0644 "\$pkg_root/usr/lib/ark/modules/rrm\.sh" "\$pkg_root/usr/lib/ark/modules/rrm_adv\.sh"[^\n]*)',
            wsl_sh,
            re.S,
        )
        self.assertIsNotNone(m_perm_blk, "Missing permission parity block in build-apk-manual-wsl.sh")
        with tempfile.TemporaryDirectory(prefix="ark_wsl_perms_") as wtd:
            wroot = Path(wtd) / "root"
            wsl_targets = {
                "www/cgi-bin/ark-cluster-api": 0o755,
                "usr/lib/ark/ark-rrmd.uc": 0o755,
                "usr/lib/ark/ark-rrmd-11k.uc": 0o755,
                "usr/lib/ark/ark-roam-rebind.uc": 0o755,
                "etc/init.d/ark-rrmd": 0o755,
                "etc/ppp/ip-up.d/10-ark": 0o755,
                "lib/netifd/proto/amneziawg.sh": 0o755,
                "usr/lib/ark/modules/rrm.sh": 0o644,
                "usr/lib/ark/modules/rrm_adv.sh": 0o644,
            }
            for rel in wsl_targets:
                fp = wroot / rel
                fp.parent.mkdir(parents=True, exist_ok=True)
                fp.write_text("#!/bin/sh\n", encoding="utf-8")
                fp.chmod(0o600)
            r_wp = subprocess.run(
                ["sh", "-c", f'pkg_root="{wroot}"\n' + m_perm_blk.group(1)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(r_wp.returncode, 0, r_wp.stderr)
            for rel, exp_m in wsl_targets.items():
                got_m = stat.S_IMODE(os.stat(wroot / rel).st_mode)
                self.assertEqual(got_m, exp_m, f"WSL builder {rel}: expected {oct(exp_m)}, got {oct(got_m)}")

    def test_03_ezsetup_preserves_ap_profile_and_switches_triply(self):
        """ezsetup.sh detects/preserves `ap` across apk & opkg even on high-RAM AArch64 hardware and removes opposite flavors."""
        sb = test_harness.RouterSandbox()
        try:
            # Mock high-spec AArch64 hardware (1 GB RAM, 50 MB overlay) to prove `ap` is NEVER promoted to `full`
            _make_exec(Path(sb.bin_dir) / "uname", "#!/bin/sh\necho aarch64\n")
            (Path(sb.temp_dir) / "proc").mkdir(parents=True, exist_ok=True)
            (Path(sb.temp_dir) / "proc/meminfo").write_text("MemTotal:       1024000 kB\n", encoding="utf-8")
            _make_exec(Path(sb.bin_dir) / "df", "#!/bin/sh\necho 'FS 1K Used Avail Use% Mnt'\necho 'ov 100000 10000 90000 10% /overlay'\n")

            # 1. APK with luci-app-ark-router-ap installed
            apk_log = Path(sb.temp_dir) / "tmp/apk.log"
            _make_exec(
                Path(sb.bin_dir) / "apk",
                f'#!/bin/sh\n'
                f'printf "%s\\n" "$*" >> "{apk_log}"\n'
                f'if [ "$1" = "info" ] && [ "$2" = "-e" ] && [ "$3" = "luci-app-ark-router-ap" ]; then exit 0; fi\n'
                f'if [ "$1" = "del" ]; then exit 0; fi\n'
                f'exit 1\n',
            )
            r = sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'printf "actual=%s\\ninstalled=%s\\nasset=%s\\n" "$(ark_actual_profile)" "$(ark_installed_profile)" "$(ark_update_asset_name)"\n'
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("actual=ap", r.stdout)
            self.assertIn("installed=ap", r.stdout)
            self.assertIn("asset=luci-app-ark-router-ap.apk", r.stdout)

            # Switching from ap -> full must `apk del luci-app-ark-router-ap`
            r_sw = sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'ark_remove_opposite_profile "luci-app-ark-router-full.apk" "apk"\n'
            )
            self.assertEqual(r_sw.returncode, 0, r_sw.stderr)
            self.assertIn("del luci-app-ark-router-ap", apk_log.read_text(encoding="utf-8"))

            # Switching from lite -> ap must `apk del luci-app-ark-router`
            apk_log.unlink()
            _make_exec(
                Path(sb.bin_dir) / "apk",
                f'#!/bin/sh\n'
                f'printf "%s\\n" "$*" >> "{apk_log}"\n'
                f'if [ "$1" = "info" ] && [ "$2" = "-e" ] && [ "$3" = "luci-app-ark-router" ]; then exit 0; fi\n'
                f'if [ "$1" = "del" ]; then exit 0; fi\n'
                f'exit 1\n',
            )
            r_sw2 = sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'ark_remove_opposite_profile "luci-app-ark-router-ap.apk" "apk"\n'
            )
            self.assertEqual(r_sw2.returncode, 0, r_sw2.stderr)
            self.assertIn("del luci-app-ark-router", apk_log.read_text(encoding="utf-8"))

            # 2. OPKG with luci-app-ark-router-ap installed (remove apk mock first)
            (Path(sb.bin_dir) / "apk").unlink()
            _make_exec(
                Path(sb.bin_dir) / "opkg",
                '#!/bin/sh\n'
                'if [ "$1" = "status" ] && [ "$2" = "luci-app-ark-router-ap" ]; then echo "Status: install user installed"; exit 0; fi\n'
                'exit 1\n',
            )
            r_opkg = sb.run_sh(
                f'PATH="{sb.bin_dir}:/usr/bin:/bin"\n'
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'printf "actual=%s\\ninstalled=%s\\nasset=%s\\n" "$(ark_actual_profile)" "$(ark_installed_profile)" "$(ark_update_asset_name)"\n'
            )
            self.assertEqual(r_opkg.returncode, 0, r_opkg.stderr)
            self.assertIn("actual=ap", r_opkg.stdout)
            self.assertIn("installed=ap", r_opkg.stdout)
            self.assertIn("asset=luci-app-ark-router-ap.ipk", r_opkg.stdout)

            # 3. _ark_pkg_detect_name + ark_install_package_file det_pkg handles renamed AP .ipk
            with tempfile.TemporaryDirectory(prefix="ark_ap_det_") as td:
                env = os.environ.copy()
                env["COPYFILE_DISABLE"] = "1"
                env["ARK_PACKAGE_OUTPUT_DIR"] = td
                subprocess.run(
                    [sys.executable, str(REPO / "scripts" / "build-ipk-mac.py"), "--no-bump"],
                    cwd=str(REPO),
                    env=env,
                    check=True,
                    capture_output=True,
                )
                renamed = Path(td) / "manual-upload.ipk"
                shutil.copyfile(Path(td) / "luci-app-ark-router-ap.ipk", renamed)
                r_det = sb.run_sh(
                    '. "$ARK_LIB_DIR/common.sh"\n'
                    '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                    f'_ark_pkg_detect_name "{renamed}" "opkg"\n'
                )
                self.assertEqual(r_det.returncode, 0, r_det.stderr)
                self.assertEqual(r_det.stdout.strip(), "luci-app-ark-router-ap")
        finally:
            sb.cleanup()

    def test_04_install_and_uninstall_scripts_support_ap_flavor(self):
        """scripts/install.sh and scripts/uninstall.sh select, guard (>=1500KB), preserve, and remove `ap`."""
        with tempfile.TemporaryDirectory(prefix="ark_inst_ap_") as td:
            td_p = Path(td)
            fake_bin = td_p / "bin"
            fake_bin.mkdir()
            fake_root = td_p / "root"
            (fake_root / "proc").mkdir(parents=True)
            (fake_root / "proc/meminfo").write_text("MemTotal:       256000 kB\n", encoding="utf-8")

            _make_exec(fake_bin / "id", "#!/bin/sh\necho 0\n")
            _make_exec(fake_bin / "uname", "#!/bin/sh\necho aarch64\n")
            _make_exec(
                fake_bin / "apk",
                '#!/bin/sh\n'
                'if [ "$1" = "info" ] && [ "$2" = "-e" ] && [ "$3" = "luci-app-ark-router-ap" ]; then exit 0; fi\n'
                'exit 1\n',
            )
            # 1800 KB free: valid for AP (>= 1500 KB), too small for Lite (< 3500 KB)
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'FS 1K Used Avail Use% Mnt'\necho 'ov 6080 4280 1800 70% /overlay'\n")

            env = os.environ.copy()
            env["PATH"] = f"{fake_bin}:/usr/bin:/bin"
            env["ARK_ROOT"] = str(fake_root)
            env["DRY_RUN"] = "1"
            env["ARK_ROUTER_INSTALL_MODE"] = "release"
            env["ARK_ROUTER_PACKAGE_MANAGER"] = "apk"

            # Explicit ARK_ROUTER_PROFILE=ap succeeds with 1800 KB
            env_ap = dict(env, ARK_ROUTER_PROFILE="ap")
            r_ap = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_ap, capture_output=True, text=True)
            self.assertEqual(r_ap.returncode, 0, r_ap.stderr + r_ap.stdout)
            self.assertIn("luci-app-ark-router-ap.apk", r_ap.stdout)

            # ARK_ROUTER_PROFILE=auto preserves installed `ap`
            env_auto = dict(env, ARK_ROUTER_PROFILE="auto")
            r_auto = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_auto, capture_output=True, text=True)
            self.assertEqual(r_auto.returncode, 0, r_auto.stderr + r_auto.stdout)
            self.assertIn("Auto profile selected: ap", r_auto.stdout)
            self.assertIn("luci-app-ark-router-ap.apk", r_auto.stdout)

            # 1200 KB free rejects fresh `ap` (when usr/share/ark-router/VERSION is absent)
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'FS 1K Used Avail Use% Mnt'\necho 'ov 6080 4880 1200 80% /overlay'\n")
            r_low = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_ap, capture_output=True, text=True)
            self.assertNotEqual(r_low.returncode, 0, "install.sh must reject fresh ap when overlay < 1500 KB")
            self.assertIn("1500 KB", r_low.stderr)

            # In-place upgrade / flavor switch (usr/share/ark-router/VERSION exists, e.g. 73.10 with 1356 KB free):
            # 1356 KB >= 650 KB succeeds for `ap` AND `lite`, while 500 KB < 650 KB rejects with 650 KB
            ver_file = fake_root / "usr" / "share" / "ark-router" / "VERSION"
            ver_file.parent.mkdir(parents=True, exist_ok=True)
            ver_file.write_text("2.2.37\n", encoding="utf-8")
            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'FS 1K Used Avail Use% Mnt'\necho 'ov 6080 4724 1356 78% /overlay'\n")
            r_upg_ap = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_ap, capture_output=True, text=True)
            self.assertEqual(r_upg_ap.returncode, 0, f"install.sh upgrade must accept 1356 KB >= 650 KB: {r_upg_ap.stderr}")
            env_lite = dict(env, ARK_ROUTER_PROFILE="lite")
            r_upg_lite = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_lite, capture_output=True, text=True)
            self.assertEqual(r_upg_lite.returncode, 0, f"install.sh lite upgrade must accept 1356 KB >= 650 KB: {r_upg_lite.stderr}")

            _make_exec(fake_bin / "df", "#!/bin/sh\necho 'FS 1K Used Avail Use% Mnt'\necho 'ov 6080 5580 500 92% /overlay'\n")
            r_upg_fail = subprocess.run(["sh", str(REPO / "scripts" / "install.sh")], env=env_ap, capture_output=True, text=True)
            self.assertNotEqual(r_upg_fail.returncode, 0, "install.sh upgrade must reject 500 KB < 650 KB")
            self.assertIn("650 KB", r_upg_fail.stderr)

            # uninstall.sh auto-detects and removes luci-app-ark-router-ap without ARK_ROUTER_PACKAGE
            env_un = {k: v for k, v in env.items() if not k.startswith("ARK_ROUTER_PACKAGE")}
            r_un = subprocess.run(["sh", str(REPO / "scripts" / "uninstall.sh")], env=env_un, capture_output=True, text=True)
            self.assertEqual(r_un.returncode, 0, r_un.stderr + r_un.stdout)
            self.assertIn("Removing luci-app-ark-router-ap with apk", r_un.stdout)
            self.assertIn("apk del luci-app-ark-router-ap", r_un.stdout)

    def test_05_system_js_preserves_ap_profile_in_updater_and_hardware_card(self):
        """src/modules/system.js preserves `ap` asset name in error fallback, confirm modal, manual modal, and hardware card."""
        sys_js = str(REPO / "src" / "modules" / "system.js")
        node_script = f"""
const fs = require('fs');
const vm = require('vm');
const code = fs.readFileSync({sys_js!r}, 'utf8');

function mkEl(tag, attrs, children) {{
  return {{
    tag,
    attrs: attrs || {{}},
    children: Array.isArray(children) ? children : (children != null ? [children] : []),
    toString() {{
      const ch = this.children.map(c => (c && typeof c === 'object' && c.toString) ? c.toString() : String(c == null ? '' : c)).join(' ');
      const href = this.attrs.href ? ' href="' + this.attrs.href + '"' : '';
      return '<' + tag + href + '>' + ch + '</' + tag + '>';
    }}
  }};
}}

let lastModalTitle = null;
let lastModalHtml = '';
let resultNodeHtml = '';

const ctx = {{
  console,
  E: mkEl,
  _t: (s) => s,
  translateTree: () => {{}},
  closeModal: () => {{}},
  L: {{ bind: (fn, self, ...args) => fn.bind(self, ...args) }},
  document: {{
    body: {{}},
    querySelector: () => null,
    getElementById(id) {{
      if (id === 'ex-self-update-result') {{
        return {{ replaceChildren(el) {{ resultNodeHtml = el.toString(); }} }};
      }}
      return null;
    }}
  }},
  ui: {{
    showModal(title, body) {{
      lastModalTitle = title;
      lastModalHtml = body.map(b => b && b.toString ? b.toString() : String(b || '')).join(' ');
    }},
    hideModal() {{}},
    addNotification() {{}}
  }},
  fs: {{ exec: () => Promise.resolve({{ code: 0, stdout: '{{}}' }}) }},
  window: {{}},
  setTimeout, clearTimeout,
}};

vm.runInNewContext(code + '\\nthis.__sys = systemMethods;', ctx);
const m = Object.assign({{}}, ctx.__sys, {{
  capabilities: {{ actual_profile: 'ap', profile: 'ap', package_manager: 'apk', update: {{ manager: 'apk', current: '2.2.37' }} }},
  board: {{ model: 'Cudy WR3000 v1', board_name: 'cudy,wr3000-v1', kernel: '6.12' }},
  currentData: {{}}
}});

// 1. renderSelfUpdateResult with error and no asset -> MUST fallback to luci-app-ark-router-ap.apk
m.renderSelfUpdateResult({{ error: 'offline', current: '2.2.37', latest: '2.2.38', manager: 'apk', actual_profile: 'ap', profile: 'ap' }});
if (!resultNodeHtml.includes('luci-app-ark-router-ap.apk')) {{
  throw new Error('renderSelfUpdateResult fallback lost -ap asset: ' + resultNodeHtml);
}}
if (resultNodeHtml.includes('luci-app-ark-router-full.apk')) {{
  throw new Error('renderSelfUpdateResult leaked -full asset for ap profile!');
}}

// 2. renderSelfUpdateResult must never show "Upgrade para Full" when actual_profile=ap
m.renderSelfUpdateResult({{ available: true, current: '2.2.37', latest: '2.2.37', manager: 'apk', actual_profile: 'ap', profile: 'full' }});
if (resultNodeHtml.includes('Upgrade para Full')) {{
  throw new Error('renderSelfUpdateResult must not propose Upgrade para Full for ap profile!');
}}

// 3. openManualUpdateModal without explicit info.asset -> MUST propose luci-app-ark-router-ap.apk
m.openManualUpdateModal({{ manager: 'apk' }});
if (!lastModalHtml.includes('luci-app-ark-router-ap.apk')) {{
  throw new Error('openManualUpdateModal lost -ap asset: ' + lastModalHtml);
}}

// 4. openManualUpdateModal under opkg -> MUST propose luci-app-ark-router-ap.ipk
m.openManualUpdateModal({{ manager: 'opkg' }});
if (!lastModalHtml.includes('luci-app-ark-router-ap.ipk')) {{
  throw new Error('openManualUpdateModal lost -ap ipk asset: ' + lastModalHtml);
}}

// 5. showUpdateConfirmModal without explicit info.asset -> MUST use luci-app-ark-router-ap.apk
m.showUpdateConfirmModal({{ current: '2.2.37', latest: '2.2.38', manager: 'apk', overlay_free_kb: 2800, tmp_free_kb: 64000 }});
if (!lastModalHtml.includes('luci-app-ark-router-ap.apk')) {{
  throw new Error('showUpdateConfirmModal lost -ap asset: ' + lastModalHtml);
}}

console.log('SYSTEM_JS_AP_OK');
"""
        proc = subprocess.run(["node", "-e", node_script], capture_output=True, text=True, timeout=15)
        self.assertEqual(proc.returncode, 0, f"system.js AP test failed:\n{proc.stderr}\n{proc.stdout}")
        self.assertIn("SYSTEM_JS_AP_OK", proc.stdout)

    def test_06_docs_promoted_and_fresh(self):
        """Master plan promoted without absolute /Users paths, cataloged in docs/README.md, and WPAD doc updated."""
        plan = REPO / "docs" / "ARK_SMART_RRM_AND_ROAMING_PLAN.md"
        self.assertTrue(plan.is_file(), "docs/ARK_SMART_RRM_AND_ROAMING_PLAN.md missing")
        plan_txt = plan.read_text(encoding="utf-8")
        self.assertNotIn("/Users/user/", plan_txt, "Promoted plan must not contain absolute /Users/user/ paths")
        self.assertIn("luci-app-ark-router-ap", plan_txt)
        self.assertNotIn("Fase 0 em implementação", plan_txt, "Plan header must reflect Phases 0-4 completion")
        self.assertIn("apk del luci-app-ark-router", plan_txt, "Marco M1 must document safe 16 MB lite->ap switch")

        readme_txt = (REPO / "docs" / "README.md").read_text(encoding="utf-8")
        self.assertIn("ARK_SMART_RRM_AND_ROAMING_PLAN.md", readme_txt)
        self.assertIn("Fase 4 Opt-In", readme_txt)
        self.assertNotIn("(5.064 chaves)", readme_txt)

        wpad_txt = (REPO / "docs" / "WPAD_UPGRADE_AND_WIFI6_ROAMING.md").read_text(encoding="utf-8")
        self.assertIn("ark-roam-rebind.uc", wpad_txt)
        self.assertIn("ARK_SMART_RRM_AND_ROAMING_PLAN.md", wpad_txt)
        self.assertNotIn("O daemon `ark-wifi-roam-guard` mantém", wpad_txt)

        for doc_name in ("PACKAGE_PROFILES.md", "RELEASES.md", "INSTALL.md", "ARCHITECTURE.md", "hardware-budget.md"):
            txt = (REPO / "docs" / doc_name).read_text(encoding="utf-8")
            self.assertIn("luci-app-ark-router-ap", txt, f"docs/{doc_name} missing luci-app-ark-router-ap")


if __name__ == "__main__":
    unittest.main(verbosity=2)
