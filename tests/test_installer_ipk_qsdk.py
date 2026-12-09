#!/usr/bin/env python3
"""
Regression tests for scripts/install.sh and ezsetup.sh ark_install_package_file()
covering OpenWrt 19.07 / QSDK (Acer Predator Connect T7, Kernel 5.4 armv7l),
opkg --force-depends fallback, atomic .ipk data.tar.gz + postinst extraction,
zero-false-positive validation, and T7 documentation parity.
"""
import io
import os
import stat
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
INSTALL_SH = REPO / "scripts" / "install.sh"


def _add_tar_bytes(tar, name, data, mode=0o644):
    info = tarfile.TarInfo(name=name)
    info.size = len(data)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    tar.addfile(info, io.BytesIO(data))


def build_test_ipk(dest_path, version="2.2.30", postinst_body=None):
    """Build a genuine OpenWrt .ipk (tar.gz wrapping debian-binary, data.tar.gz, control.tar.gz)."""
    data_buf = io.BytesIO()
    with tarfile.open(fileobj=data_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as dtar:
        _add_tar_bytes(dtar, "./usr/sbin/equipe-dashboard-control", b"#!/bin/sh\necho ok\n", 0o644)
        _add_tar_bytes(dtar, "./usr/lib/ark/common.sh", b"# common\nARK_ROUTER_VERSION='2.2.30'\n", 0o644)
        _add_tar_bytes(dtar, "./usr/lib/ark/ark-netwatchd.uc", b"#!/usr/bin/ucode\n", 0o644)
        _add_tar_bytes(dtar, "./etc/ppp/ip-up.d/99-ark-pppoe", b"#!/bin/sh\nexit 0\n", 0o644)
        _add_tar_bytes(dtar, "./etc/config/equipe_dashboard", b"config settings 'main'\n\toption custom_keep '0'\n", 0o644)
        _add_tar_bytes(dtar, "./usr/share/ark-router/VERSION", f"{version}\n".encode("utf-8"), 0o644)

    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as ctar:
        ctrl_txt = (
            "Package: luci-app-ark-router\n"
            f"Version: {version}-r1\n"
            "Depends: luci-base, rpcd, tc-full, sqm-scripts, kmod-sched-cake, kmod-sched-ctinfo\n"
            "Architecture: all\n"
        ).encode("utf-8")
        _add_tar_bytes(ctar, "./control", ctrl_txt, 0o644)
        if postinst_body is None:
            postinst_body = "#!/bin/sh\nexit 0\n"
        _add_tar_bytes(ctar, "./postinst", postinst_body.encode("utf-8"), 0o755)

    with tarfile.open(dest_path, mode="w:gz", format=tarfile.GNU_FORMAT) as outer:
        _add_tar_bytes(outer, "./debian-binary", b"2.0\n", 0o644)
        _add_tar_bytes(outer, "./data.tar.gz", data_buf.getvalue(), 0o644)
        _add_tar_bytes(outer, "./control.tar.gz", ctrl_buf.getvalue(), 0o644)


class TestInstallerIpkQsdk(unittest.TestCase):
    def _make_sandbox_env(self, root_dir, bin_dir, tmp_dir, arch="armv7l", krel="5.4.213",
                          pkg_source=None, opkg_mode="force_depends_ok", pm="opkg"):
        os.makedirs(bin_dir, exist_ok=True)
        os.makedirs(tmp_dir, exist_ok=True)
        os.makedirs(os.path.join(root_dir, "proc"), exist_ok=True)
        os.makedirs(os.path.join(root_dir, "tmp"), exist_ok=True)
        with open(os.path.join(root_dir, "proc", "meminfo"), "w", encoding="utf-8") as fh:
            fh.write("MemTotal:        1048576 kB\n")

        def write_spy(name, body):
            p = os.path.join(bin_dir, name)
            with open(p, "w", encoding="utf-8") as f:
                f.write("#!/bin/sh\n" + body + "\n")
            os.chmod(p, 0o755)

        write_spy("id", 'if [ "${1:-}" = "-u" ]; then echo 0; else /usr/bin/id "$@"; fi')
        write_spy("uname", f'case "${{1:-}}" in -m) echo "{arch}" ;; -r) echo "{krel}" ;; *) echo "Linux" ;; esac')
        write_spy("df", 'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 200000 10000 190000 5%% /overlay\\n"')

        if pkg_source:
            write_spy(
                "wget",
                f"""dest=""
for a in "$@"; do :; done
while [ $# -gt 0 ]; do
    case "$1" in
        -O) dest="$2"; shift 2 ;;
        *) shift ;;
    esac
done
if [ "$dest" = "/dev/null" ]; then exit 0; fi
cp "{pkg_source}" "$dest"
exit 0
""",
            )
            write_spy("curl", "exit 1")
            write_spy("uclient-fetch", "exit 1")

        opkg_log = os.path.join(tmp_dir, "opkg.log")
        if pm == "opkg":
            write_spy(
                "opkg",
                f"""echo "$*" >> "{opkg_log}"
cmd="$1"
shift || true
case "$cmd" in
    status)
        exit 1
        ;;
    update)
        exit 0
        ;;
    install)
        has_force_depends=0
        pkg=""
        for arg in "$@"; do
            [ "$arg" = "--force-depends" ] && has_force_depends=1
            pkg="$arg"
        done
        if [ "{opkg_mode}" = "force_depends_ok" ] && [ "$has_force_depends" -eq 1 ]; then
            w="{tmp_dir}/opkg-spy-wrap"
            rm -rf "$w" && mkdir -p "$w"
            tar -xzf "$pkg" -C "$w"
            tar -xzf "$w/data.tar.gz" -C "{root_dir}"
            chmod 0755 "{root_dir}/usr/sbin/equipe-dashboard-control"
            rm -rf "$w"
            echo "Installing luci-app-ark-router via --force-depends"
            exit 0
        fi
        echo "Collected errors:" >&2
        echo " * satisfy_dependencies_for: Cannot satisfy tc-full sqm-scripts kmod-sched-cake kmod-sched-ctinfo" >&2
        exit 255
        ;;
esac
exit 0
""",
            )
        else:
            write_spy(
                "apk",
                f"""echo "$*" >> "{opkg_log}"
case "${{1:-}}" in
    info) exit 1 ;;
    update) exit 0 ;;
    add) echo "ERROR: unsatisfiable constraints" >&2; exit 1 ;;
esac
exit 0
""",
            )

        env = os.environ.copy()
        env["PATH"] = f"{bin_dir}:/usr/bin:/bin"
        env["ARK_ROOT"] = root_dir
        env["TMPDIR"] = tmp_dir
        env["ARK_ROUTER_PACKAGE_MANAGER"] = pm
        env["ARK_ROUTER_INSTALL_MODE"] = "release"
        env["ARK_ROUTER_PROFILE"] = "auto"
        return env, opkg_log

    def test_01_predator_t7_opkg_force_depends_and_qsdk_prep(self):
        with tempfile.TemporaryDirectory(prefix="ark_t7_install_") as td:
            root_dir = os.path.join(td, "root")
            bin_dir = os.path.join(td, "bin")
            tmp_dir = os.path.join(td, "tmp")
            ipk_path = os.path.join(td, "luci-app-ark-router.ipk")
            build_test_ipk(ipk_path, version="2.2.30")

            # Predator T7 OEM layout: 19.07-SNAPSHOT distfeeds, built-in sch_cake.ko, stale broken fallback residue
            os.makedirs(os.path.join(root_dir, "etc", "opkg"), exist_ok=True)
            distfeeds = os.path.join(root_dir, "etc", "opkg", "distfeeds.conf")
            with open(distfeeds, "w", encoding="utf-8") as fh:
                fh.write("src/gz openwrt_core http://downloads.openwrt.org/snapshots/19.07-SNAPSHOT/targets/ipq53xx\n")

            os.makedirs(os.path.join(root_dir, "lib", "modules", "5.4.213"), exist_ok=True)
            Path(root_dir, "lib", "modules", "5.4.213", "sch_cake.ko").write_bytes(b"ELF")

            os.makedirs(os.path.join(root_dir, "usr", "lib", "opkg"), exist_ok=True)
            status_file = os.path.join(root_dir, "usr", "lib", "opkg", "status")
            with open(status_file, "w", encoding="utf-8") as fh:
                fh.write("Package: luci-base\nVersion: 19.07\nArchitecture: arm_cortex-a7_neon-vfpv4\nStatus: install user installed\n")

            # Residue left by previous buggy tar fallback
            for stale in ("debian-binary", "data.tar.gz", "control.tar.gz"):
                Path(root_dir, stale).write_bytes(b"stale")

            env, opkg_log = self._make_sandbox_env(root_dir, bin_dir, tmp_dir, arch="armv7l", krel="5.4.213", pkg_source=ipk_path, opkg_mode="force_depends_ok")
            res = subprocess.run(["/bin/sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, timeout=30)

            self.assertEqual(res.returncode, 0, f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}")
            self.assertIn("Auto profile selected: lite (CPU armv7l 32-bit", res.stdout)
            self.assertIn("--force-depends", Path(opkg_log).read_text(encoding="utf-8"))
            self.assertIn("update", Path(opkg_log).read_text(encoding="utf-8"))

            # Distfeeds healed to archive.openwrt.org & original backed up
            self.assertIn("archive.openwrt.org/releases/19.07.10/packages/arm_cortex-a7_neon-vfpv4", Path(distfeeds).read_text(encoding="utf-8"))
            self.assertTrue(os.path.isfile(distfeeds + ".orig"))

            # Built-in sch_cake.ko stub registered with dynamic kernel version
            status_txt = Path(status_file).read_text(encoding="utf-8")
            self.assertIn("Package: kmod-sched-cake", status_txt)
            self.assertIn("Version: 5.4.213-1", status_txt)

            # Stale artifacts cleaned & real package installed
            for stale in ("debian-binary", "data.tar.gz", "control.tar.gz"):
                self.assertFalse(os.path.exists(os.path.join(root_dir, stale)), f"{stale} should be cleaned")
            self.assertTrue(os.path.isfile(os.path.join(root_dir, "usr", "sbin", "equipe-dashboard-control")))
            self.assertEqual(Path(root_dir, "usr", "share", "ark-router", "VERSION").read_text(encoding="utf-8").strip(), "2.2.30")

    def test_02_ipk_atomic_extraction_fallback_preserves_configs_and_runs_postinst(self):
        with tempfile.TemporaryDirectory(prefix="ark_ipk_fallback_") as td:
            root_dir = os.path.join(td, "root")
            bin_dir = os.path.join(td, "bin")
            tmp_dir = os.path.join(td, "tmp")
            ipk_path = os.path.join(td, "luci-app-ark-router.ipk")
            postinst_marker = os.path.join(root_dir, "tmp", "postinst_executed")
            build_test_ipk(
                ipk_path,
                version="2.2.30",
                postinst_body=f'#!/bin/sh\necho ran > "{postinst_marker}"\nexit 0\n',
            )

            # Pre-existing user config must be preserved
            cfg_dir = os.path.join(root_dir, "etc", "config")
            os.makedirs(cfg_dir, exist_ok=True)
            cfg_file = os.path.join(cfg_dir, "equipe_dashboard")
            Path(cfg_file).write_text("config settings 'main'\n\toption custom_keep '1'\n", encoding="utf-8")

            env, _ = self._make_sandbox_env(root_dir, bin_dir, tmp_dir, arch="armv7l", krel="5.4.213", pkg_source=ipk_path, opkg_mode="always_fail")
            env["ARK_INSTALL_ALLOW_SANDBOX_POSTINST"] = "1"
            res = subprocess.run(["/bin/sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, timeout=30)

            self.assertEqual(res.returncode, 0, f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}")
            # Must NEVER dump IPK wrapper files into /
            for wrapper in ("debian-binary", "data.tar.gz", "control.tar.gz"):
                self.assertFalse(os.path.exists(os.path.join(root_dir, wrapper)), f"IPK wrapper {wrapper} leaked into rootfs!")

            # Real files extracted and executable
            ctrl = os.path.join(root_dir, "usr", "sbin", "equipe-dashboard-control")
            uc = os.path.join(root_dir, "usr", "lib", "ark", "ark-netwatchd.uc")
            pppup = os.path.join(root_dir, "etc", "ppp", "ip-up.d", "99-ark-pppoe")
            for exec_f in (ctrl, uc, pppup):
                self.assertTrue(os.path.isfile(exec_f), f"Missing extracted file {exec_f}")
                self.assertTrue(os.stat(exec_f).st_mode & stat.S_IXUSR, f"File not executable: {exec_f}")

            # User config preserved & postinst executed
            self.assertIn("custom_keep '1'", Path(cfg_file).read_text(encoding="utf-8"))
            self.assertTrue(os.path.isfile(postinst_marker), "postinst from control.tar.gz did not execute")

    def test_03_invalid_adbd_payload_fails_closed_zero_false_positive(self):
        with tempfile.TemporaryDirectory(prefix="ark_apk_fail_") as td:
            root_dir = os.path.join(td, "root")
            bin_dir = os.path.join(td, "bin")
            tmp_dir = os.path.join(td, "tmp")
            bad_apk = os.path.join(td, "luci-app-ark-router.apk")
            Path(bad_apk).write_bytes(b"ADBd\x00\x01\x02not-a-tarball")

            env, _ = self._make_sandbox_env(root_dir, bin_dir, tmp_dir, arch="aarch64", krel="6.12.112", pkg_source=bad_apk, pm="apk")
            env["ARK_ROUTER_PROFILE"] = "lite"
            res = subprocess.run(["/bin/sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, timeout=30)

            self.assertNotEqual(res.returncode, 0, "Invalid/ADBd fallback must fail closed instead of reporting success")
            self.assertFalse(os.path.exists(os.path.join(root_dir, "usr", "sbin", "equipe-dashboard-control")))

    def test_04_mips_1907_distfeeds_not_overwritten_with_armv7(self):
        with tempfile.TemporaryDirectory(prefix="ark_mips_install_") as td:
            root_dir = os.path.join(td, "root")
            bin_dir = os.path.join(td, "bin")
            tmp_dir = os.path.join(td, "tmp")
            ipk_path = os.path.join(td, "luci-app-ark-router.ipk")
            build_test_ipk(ipk_path, version="2.2.30")

            os.makedirs(os.path.join(root_dir, "etc", "opkg"), exist_ok=True)
            distfeeds = os.path.join(root_dir, "etc", "opkg", "distfeeds.conf")
            orig_feed = "src/gz openwrt_packages http://downloads.openwrt.org/releases/19.07-SNAPSHOT/packages/mips_24kc/packages\n"
            Path(distfeeds).write_text(orig_feed, encoding="utf-8")

            env, _ = self._make_sandbox_env(root_dir, bin_dir, tmp_dir, arch="mips", krel="4.14.275", pkg_source=ipk_path, opkg_mode="force_depends_ok")
            res = subprocess.run(["/bin/sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, timeout=30)

            self.assertEqual(res.returncode, 0, f"stdout:\n{res.stdout}\nstderr:\n{res.stderr}")
            self.assertEqual(Path(distfeeds).read_text(encoding="utf-8"), orig_feed)

    def test_05_ezsetup_ark_install_package_file_force_depends_and_fallback(self):
        sb = RouterSandbox()
        try:
            ipk_path = os.path.join(sb.temp_dir, "luci-app-ark-router.ipk")
            marker = os.path.join(sb.temp_dir, "tmp", "ez_postinst_ran")
            os.makedirs(os.path.dirname(marker), exist_ok=True)
            build_test_ipk(ipk_path, version="2.2.30", postinst_body=f'#!/bin/sh\necho ok > "{marker}"\n')

            # Case A: opkg fails without --force-depends, succeeds with --force-depends
            opkg_log = os.path.join(sb.temp_dir, "tmp", "ez_opkg.log")
            opkg_spy = Path(sb.bin_dir) / "opkg"
            opkg_spy.write_text(
                f"""#!/bin/sh
echo "$*" >> "{opkg_log}"
case "$1" in
    status) exit 1 ;;
    update) exit 0 ;;
    install)
        for a in "$@"; do
            [ "$a" = "--force-depends" ] && exit 0
        done
        exit 255
        ;;
esac
exit 0
""",
                encoding="utf-8",
            )
            opkg_spy.chmod(0o755)
            r_fd = sb.run_sh(
                f'. "$ARK_LIB_DIR/common.sh"\n'
                f'. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                f'ark_install_package_file "{ipk_path}" opkg "luci-app-ark-router.ipk"\n'
            )
            self.assertEqual(r_fd.returncode, 0, r_fd.stderr)
            self.assertIn("--force-depends", Path(opkg_log).read_text(encoding="utf-8"))

            # Case B: opkg always fails -> stage_wrap fallback extracts data.tar.gz + runs postinst + preserves config
            opkg_spy.write_text("#!/bin/sh\n[ \"$1\" = \"status\" ] && exit 1\nexit 255\n", encoding="utf-8")
            opkg_spy.chmod(0o755)
            cfg = os.path.join(sb.etc_config, "equipe_dashboard")
            Path(cfg).write_text("config settings 'main'\n\toption custom_keep 'keep_me'\n", encoding="utf-8")

            r_fb = sb.run_sh(
                f'export ARK_INSTALL_ALLOW_SANDBOX_POSTINST=1\n'
                f'. "$ARK_LIB_DIR/common.sh"\n'
                f'. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                f'ark_install_package_file "{ipk_path}" opkg "luci-app-ark-router.ipk"\n'
            )
            self.assertEqual(r_fb.returncode, 0, f"stdout:\n{r_fb.stdout}\nstderr:\n{r_fb.stderr}")
            self.assertFalse(os.path.exists(os.path.join(sb.temp_dir, "debian-binary")))
            self.assertTrue(os.path.isfile(os.path.join(sb.temp_dir, "usr", "lib", "ark", "ark-netwatchd.uc")))
            self.assertTrue(os.stat(os.path.join(sb.temp_dir, "usr", "lib", "ark", "ark-netwatchd.uc")).st_mode & stat.S_IXUSR)
            self.assertIn("keep_me", Path(cfg).read_text(encoding="utf-8"))
            self.assertTrue(os.path.isfile(marker))
        finally:
            sb.cleanup()

    def test_05b_ezsetup_jffs2_16mb_headroom_stage_and_rollback(self):
        """Roteador 16MB (/overlay < 3 MiB): move JS estaticos para RAM antes do apk add, limpa no sucesso e restaura na falha."""
        sb = RouterSandbox()
        try:
            www_dir = Path(sb.temp_dir) / "www/luci-static/resources/view/equipe-dashboard"
            www_dir.mkdir(parents=True, exist_ok=True)
            for fname, body in (
                ("overview.js", "/* old overview */"),
                ("i18n.en.js", "/* old en */"),
                ("i18n.es.js", "/* old es */"),
            ):
                (www_dir / fname).write_text(body, encoding="utf-8")

            fake_apk = Path(sb.temp_dir) / "tmp/luci-app-ark-router-2.2.36.apk"
            fake_apk.parent.mkdir(parents=True, exist_ok=True)
            fake_apk.write_bytes(b"not-a-tar-valid-apk-header")

            # Caso A: apk add so passa se overview.js ja tiver sido liberado antes da extracao; grava novo overview.js
            apk_spy = Path(sb.bin_dir) / "apk"
            apk_spy.write_text(
                f"""#!/bin/sh
if [ "$1" = "add" ]; then
    [ -f "{www_dir}/overview.js" ] && {{ echo "No space left on device" >&2; exit 1; }}
    printf '/* new overview 2.2.36 */' > "{www_dir}/overview.js"
    printf '/* new en 2.2.36 */' > "{www_dir}/i18n.en.js"
    printf '/* new es 2.2.36 */' > "{www_dir}/i18n.es.js"
    exit 0
fi
exit 0
""",
                encoding="utf-8",
            )
            apk_spy.chmod(0o755)

            r_ok = sb.run_sh(
                f'export ARK_OVERLAY_AVAIL_KB_OVERRIDE=1400\n'
                f'. "$ARK_LIB_DIR/common.sh"\n'
                f'. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                f'ark_install_package_file "{fake_apk}" apk "luci-app-ark-router-2.2.36.apk"\n'
            )
            self.assertEqual(r_ok.returncode, 0, f"stdout:\n{r_ok.stdout}\nstderr:\n{r_ok.stderr}")
            self.assertEqual((www_dir / "overview.js").read_text(encoding="utf-8"), "/* new overview 2.2.36 */")
            self.assertFalse(list(Path(sb.temp_dir, "tmp").glob("ark-jffs2-bak.*")), "Backup temporario em /tmp nao foi limpo!")

            # Caso B: apk add falha e contingencia falha (arquivo nao-tar) -> DEVE restaurar os 3 JS antigos intactos!
            apk_spy.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            apk_spy.chmod(0o755)
            r_fail = sb.run_sh(
                f'export ARK_OVERLAY_AVAIL_KB_OVERRIDE=1400\n'
                f'. "$ARK_LIB_DIR/common.sh"\n'
                f'. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                f'ark_install_package_file "{fake_apk}" apk "luci-app-ark-router-2.2.36.apk"\n'
            )
            self.assertNotEqual(r_fail.returncode, 0, "Instalacao com apk invalido deveria falhar")
            self.assertEqual((www_dir / "overview.js").read_text(encoding="utf-8"), "/* new overview 2.2.36 */")
            self.assertEqual((www_dir / "i18n.en.js").read_text(encoding="utf-8"), "/* new en 2.2.36 */")
            self.assertEqual((www_dir / "i18n.es.js").read_text(encoding="utf-8"), "/* new es 2.2.36 */")
            self.assertFalse(list(Path(sb.temp_dir, "tmp").glob("ark-jffs2-bak.*")), "Backup temporario em /tmp vazou apos erro!")
        finally:
            sb.cleanup()

    def test_06_t7_documentation_accuracy_in_readmes_and_compatibility_matrix(self):
        for fname in ("README.md", "README.en.md", "README.es.md"):
            lines = (REPO / fname).read_text(encoding="utf-8").splitlines()
            t7_rows = [l for l in lines if "Acer Predator Connect T7" in l and l.lstrip().startswith("|")]
            self.assertEqual(len(t7_rows), 1, f"Expected 1 T7 matrix row in {fname}")
            row = t7_rows[0]
            self.assertIn("IPQ5332", row, fname)
            self.assertIn("19.07", row, fname)
            self.assertIn("QSDK", row, fname)
            self.assertIn("Kernel 5.4", row, fname)
            self.assertIn("opkg", row, fname)
            self.assertIn("Lite", row, fname)
            self.assertNotIn("Filogic", row, fname)
            self.assertNotIn("24.10 / 25.x", row, fname)

        compat = (REPO / "docs" / "COMPATIBILITY_MATRIX.md").read_text(encoding="utf-8")
        t7_compat = [l for l in compat.splitlines() if "Acer Predator Connect T7" in l and l.lstrip().startswith("|")]
        self.assertEqual(len(t7_compat), 1)
        self.assertIn("IPQ5332", t7_compat[0])
        self.assertIn("19.07", t7_compat[0])
        self.assertIn("Kernel 5.4", t7_compat[0])
        self.assertIn("armv7l", t7_compat[0])
        self.assertNotIn("(ARM64)", t7_compat[0])


if __name__ == "__main__":
    unittest.main()
