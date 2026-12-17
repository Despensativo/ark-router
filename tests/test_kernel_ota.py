#!/usr/bin/env python3
"""TDD unit & contract tests for Dual-Track ARK Kernel OTA & OpenWrt Stock Rollback."""

import hashlib
import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
CONTROL = REPO_DIR / "root" / "usr" / "sbin" / "equipe-dashboard-control"
ARK_LIB_DIR = REPO_DIR / "root" / "usr" / "lib" / "ark"
KERNEL_OTA_JS = REPO_DIR / "src" / "modules" / "kernel_ota.js"
SYSTEM_JS = REPO_DIR / "src" / "modules" / "system.js"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class TestKernelOtaDualTrack(unittest.TestCase):
    def setUp(self):
        self.td = tempfile.TemporaryDirectory(prefix="ark-kota-test-")
        self.root = Path(self.td.name) / "root"
        self.mock = Path(self.td.name) / "mock"
        (self.root / "tmp").mkdir(parents=True)
        (self.root / "etc" / "config").mkdir(parents=True)
        (self.root / "etc" / "apk" / "repositories.d").mkdir(parents=True)
        (self.root / "sys" / "kernel").mkdir(parents=True)
        (self.root / "proc").mkdir(parents=True)
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete").mkdir(parents=True)
        (self.mock / "github").mkdir(parents=True)
        (self.mock / "stock" / "releases" / "25.12.6" / "targets" / "mediatek" / "filogic").mkdir(parents=True)

        self.ark_bin = b"FAKE-ARK-KERNEL-W6X-IMAGE-PAYLOAD" * 64
        self.ark_sha = sha256_bytes(self.ark_bin)
        self.stock_bin = b"FAKE-OPENWRT-STOCK-W6X-PAYLOAD" * 64
        self.stock_sha = sha256_bytes(self.stock_bin)

        (self.mock / "github" / "openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin").write_bytes(self.ark_bin)
        stock_dir = self.mock / "stock" / "releases" / "25.12.6" / "targets" / "mediatek" / "filogic"
        (stock_dir / "openwrt-25.12.6-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin").write_bytes(self.stock_bin)
        (stock_dir / "sha256sums").write_text(
            f"{self.stock_sha} *openwrt-25.12.6-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin\n",
            encoding="utf-8",
        )

        self.catalog_line = (
            "acer,predator-w6x-stock|25.12.6-ark2-w6x-complete|mediatek|filogic|6.12.112|"
            f"ea5240d9397812a78e04b13eedaab321|VALIDATED_HW|"
            f"openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|"
            "https://downloads.openwrt.org/releases/25.12.6/targets/mediatek/filogic/openwrt-25.12.6-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|"
            "https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.6-ark2-w6x-complete|"
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark2-w6x-complete/kmods-list.txt|113\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text("# header\n" + self.catalog_line, encoding="utf-8")
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete" / "kmods-list.txt").write_text(
            "kmod-ifb\nkmod-nft-offload\nkmod-sched-cake\nkmod-wireguard\n",
            encoding="utf-8",
        )
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete" / "manifest.txt").write_text(
            "curl\nhtop\nluci\nsqm-scripts\nusteer\n",
            encoding="utf-8",
        )

    def tearDown(self):
        self.td.cleanup()

    def _write_board(self, board_name, target="mediatek/filogic", version="25.12.6", model="Acer Predator Connect W6x"):
        bf = self.root / "tmp" / "board.json"
        bf.write_text(
            json.dumps({
                "kernel": "6.12.112",
                "model": model,
                "board_name": board_name,
                "release": {"version": version, "target": target},
            }),
            encoding="utf-8",
        )
        return bf

    def _run(self, args, extra_env=None):
        env = os.environ.copy()
        env.update({
            "ARK_ROOT": str(self.root),
            "ARK_LIB_DIR": str(ARK_LIB_DIR),
            "ARK_KERNEL_OTA_MOCK_DIR": str(self.mock),
            "ARK_TEST_PKG_MGR": "apk",
            "ARK_TEST_TMP_AVAIL_MB": "200",
            "ARK_TEST_OVL_TOTAL_MB": "56",
            "ARK_TEST_OVL_AVAIL_MB": "48",
            "ARK_TEST_KVER": "6.12.112",
            "ARK_KERNEL_OTA_MIN_BYTES": "64",
        })
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["sh", str(CONTROL)] + args,
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
        )

    def test_01_stock_w6x_detects_ark_available_hides_stock_restore_and_audits(self):
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "tmp" / "mock-installed-kmods.txt").write_text("kmod-sched-cake\nkmod-ifb\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "world").write_text("luci\ncurl\ntailscale\n", encoding="utf-8")
        r = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertTrue(data["ok"])
        self.assertEqual(data["state"], "ark_available")
        self.assertFalse(data["is_ark_kernel"])
        self.assertTrue(data["can_install_ark"])
        # Already on Stock -> no pointless Restore Stock button!
        self.assertFalse(data["can_restore_stock"])
        self.assertTrue(data["audit"]["kmods_audit_ok"])
        self.assertEqual(data["audit"]["kmods_missing_count"], 0)
        self.assertEqual(data["audit"]["extra_pkgs"], ["tailscale"])

    def test_02_ark_up_to_date_and_update_available_detection(self):
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=2\ncake_mq_701_03=1\nsfo_post_ifb=1\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark2-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        r = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(data["state"], "up_to_date")
        self.assertTrue(data["is_ark_kernel"])
        # On ARK Kernel -> Restore Stock MUST be available!
        self.assertTrue(data["can_restore_stock"])
        self.assertFalse(data["legacy_feed_detected"])

        # Older vermagic + legacy pkgs.ark-router.org feed => update_available + legacy_feed_detected
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://pkgs.ark-router.org/25.12.6-ark1-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-11111111111111111111111111111111/packages.adb\n",
            encoding="utf-8",
        )
        r2 = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r2.returncode, 0, r2.stderr)
        data2 = json.loads(r2.stdout)
        self.assertEqual(data2["state"], "update_available")
        self.assertTrue(data2["legacy_feed_detected"])

    def test_03_anti_brick_hard_block_ubootmod_vs_stock(self):
        bf = self._write_board("acer,predator-w6x-ubootmod")
        r = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(data["state"], "layout_mismatch")
        self.assertTrue(data["anti_brick_blocked"])
        self.assertFalse(data["can_install_ark"])

        # Starting OTA MUST fail-closed with non-zero exit code!
        r_start = self._run(["kernel-ota-start", "ark"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertNotEqual(r_start.returncode, 0)
        self.assertIn("anti-brick", r_start.stderr.lower())

    def test_04_missing_kmods_blocks_unless_confirmed_and_dry_flash_both_tracks(self):
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=2\ncake_mq_701_03=1\n", encoding="utf-8")
        (self.root / "tmp" / "mock-installed-kmods.txt").write_text("kmod-sched-cake\nkmod-usb-net-qmi-wwan\n", encoding="utf-8")

        # Without force_missing_kmods -> blocked!
        r_blk = self._run(["kernel-ota-start", "ark"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertNotEqual(r_blk.returncode, 0)
        self.assertIn("kmod", r_blk.stderr.lower())

        # With force_missing_kmods -> SHA-256 + mock sysupgrade -T pass!
        mock_t = self.root / "tmp" / "mock-sysupgrade-t.sh"
        mock_t.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        mock_t.chmod(mock_t.stat().st_mode | stat.S_IEXEC)
        r_ark = self._run(
            ["kernel-ota-start", "ark", "force_missing_kmods"],
            {
                "ARK_TEST_BOARD_JSON": str(bf),
                "ARK_KERNEL_OTA_SYNC_RUN": "1",
                "ARK_KERNEL_OTA_DRY_FLASH": "1",
                "ARK_KERNEL_OTA_MOCK_SYSUPGRADE_T": str(mock_t),
            },
        )
        self.assertEqual(r_ark.returncode, 0, r_ark.stderr)
        self.assertEqual((self.root / "tmp" / "ark-kernel-ota.status").read_text().strip(), "done_dry")
        self.assertIn(self.ark_sha, (self.root / "tmp" / "ark-kernel-ota.log").read_text())

        # Dual-Track Stock Restore from ARK Kernel: validates official downloads.openwrt.org sha256sums + sysupgrade -T!
        r_stk = self._run(
            ["kernel-ota-start", "stock"],
            {
                "ARK_TEST_BOARD_JSON": str(bf),
                "ARK_KERNEL_OTA_SYNC_RUN": "1",
                "ARK_KERNEL_OTA_DRY_FLASH": "1",
                "ARK_KERNEL_OTA_MOCK_SYSUPGRADE_T": str(mock_t),
            },
        )
        self.assertEqual(r_stk.returncode, 0, r_stk.stderr)
        self.assertEqual((self.root / "tmp" / "ark-kernel-ota.status").read_text().strip(), "done_dry")
        self.assertIn(self.stock_sha, (self.root / "tmp" / "ark-kernel-ota.log").read_text())

    def test_05_corrupted_sha256_or_failed_sysupgrade_t_aborts_safely(self):
        bf = self._write_board("acer,predator-w6x-stock")
        # Corrupt downloaded binary -> MUST abort with status=error and delete image
        (self.mock / "github" / "openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin").write_bytes(b"TAMPERED-PAYLOAD" * 16)
        r_bad = self._run(
            ["kernel-ota-start", "ark"],
            {
                "ARK_TEST_BOARD_JSON": str(bf),
                "ARK_KERNEL_OTA_SYNC_RUN": "1",
                "ARK_KERNEL_OTA_DRY_FLASH": "1",
            },
        )
        self.assertNotEqual(r_bad.returncode, 0)
        self.assertEqual((self.root / "tmp" / "ark-kernel-ota.status").read_text().strip(), "error")
        self.assertIn("SHA-256 DIVERGENTE", (self.root / "tmp" / "ark-kernel-ota.log").read_text())
        self.assertFalse((self.root / "tmp" / "ark-kernel-ota-image.bin").exists())

        # Restore valid binary, but fail sysupgrade -T -> MUST abort with status=error
        (self.mock / "github" / "openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin").write_bytes(self.ark_bin)
        mock_fail = self.root / "tmp" / "mock-sysupgrade-fail.sh"
        mock_fail.write_text("#!/bin/sh\necho 'Device mismatch' >&2\nexit 1\n", encoding="utf-8")
        mock_fail.chmod(mock_fail.stat().st_mode | stat.S_IEXEC)
        r_sys = self._run(
            ["kernel-ota-start", "ark"],
            {
                "ARK_TEST_BOARD_JSON": str(bf),
                "ARK_KERNEL_OTA_SYNC_RUN": "1",
                "ARK_KERNEL_OTA_DRY_FLASH": "1",
                "ARK_KERNEL_OTA_MOCK_SYSUPGRADE_T": str(mock_fail),
            },
        )
        self.assertNotEqual(r_sys.returncode, 0)
        self.assertEqual((self.root / "tmp" / "ark-kernel-ota.status").read_text().strip(), "error")
        self.assertIn("sysupgrade -T", (self.root / "tmp" / "ark-kernel-ota.log").read_text())

    def test_06_anti_brick_blocks_major_version_jump_and_qsdk(self):
        # OpenWrt 24.10.2 (opkg) trying to jump to 25.12.6 (apk) -> MUST hard-block!
        bf_old = self._write_board("acer,predator-w6x-stock", version="24.10.2")
        r = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_old), "ARK_TEST_PKG_MGR": "opkg"})
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(data["state"], "version_mismatch")
        self.assertTrue(data["anti_brick_blocked"])
        self.assertFalse(data["can_install_ark"])
        r_start = self._run(["kernel-ota-start", "ark"], {"ARK_TEST_BOARD_JSON": str(bf_old), "ARK_TEST_PKG_MGR": "opkg"})
        self.assertNotEqual(r_start.returncode, 0)

        # QSDK OEM firmware marker -> MUST hard-block!
        bf_ok = self._write_board("acer,predator-w6x-stock")
        (self.root / "sbin").mkdir(parents=True, exist_ok=True)
        qca = self.root / "sbin" / "qcawificfg80211"
        qca.write_text("#!/bin/sh\n", encoding="utf-8")
        r_qsdk = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_ok)})
        self.assertEqual(r_qsdk.returncode, 0, r_qsdk.stderr)
        dq = json.loads(r_qsdk.stdout)
        self.assertEqual(dq["state"], "unsupported_firmware")
        self.assertTrue(dq["anti_brick_blocked"])
        self.assertFalse(dq["can_install_ark"])
        qca.unlink()

    def test_07_anti_brick_blocks_unvalidated_status_non_sysupgrade_and_missing_kmod_list(self):
        bf = self._write_board("acer,predator-w6x-stock")

        # 1) Non-VALIDATED_HW catalog status -> hard-block!
        (self.mock / "pages" / "catalog.txt").write_text(
            self.catalog_line.replace("|VALIDATED_HW|", "|EXPERIMENTAL|"), encoding="utf-8"
        )
        r_exp = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        d_exp = json.loads(r_exp.stdout)
        self.assertEqual(d_exp["state"], "unvalidated_build")
        self.assertTrue(d_exp["anti_brick_blocked"])
        self.assertFalse(d_exp["can_install_ark"])

        # 2) Factory / bootloader filename in catalog -> hard-block!
        (self.mock / "pages" / "catalog.txt").write_text(
            self.catalog_line.replace("squashfs-sysupgrade.bin", "factory-uboot.bin"), encoding="utf-8"
        )
        r_fac = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        d_fac = json.loads(r_fac.stdout)
        self.assertEqual(d_fac["state"], "invalid_catalog")
        self.assertTrue(d_fac["anti_brick_blocked"])
        self.assertFalse(d_fac["can_install_ark"])

        # 3) Restore valid catalog, remove kmods-list.txt -> audit fails closed (can_install_ark=False)!
        (self.mock / "pages" / "catalog.txt").write_text("# header\n" + self.catalog_line, encoding="utf-8")
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete" / "kmods-list.txt").unlink()
        r_km = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        d_km = json.loads(r_km.stdout)
        self.assertFalse(d_km["audit"]["kmods_audit_ok"])
        self.assertFalse(d_km["can_install_ark"])
        r_km_start = self._run(["kernel-ota-start", "ark"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertNotEqual(r_km_start.returncode, 0)
        self.assertIn("kmods", r_km_start.stderr.lower())

    def test_08_anti_brick_blocks_image_exceeding_mtd_firmware_partition(self):
        bf = self._write_board("acer,predator-w6x-stock")
        # Mock tiny MTD firmware partition (0x00000200 = 512 bytes < self.ark_bin 2112 bytes)
        mtd_f = self.root / "proc" / "mtd"
        mtd_f.write_text(
            'dev:    size   erasesize  name\n'
            'mtd0: 00030000 00010000 "u-boot"\n'
            'mtd4: 00000200 00010000 "firmware"\n',
            encoding="utf-8",
        )
        r_mtd = self._run(
            ["kernel-ota-start", "ark"],
            {
                "ARK_TEST_BOARD_JSON": str(bf),
                "ARK_KERNEL_OTA_SYNC_RUN": "1",
                "ARK_KERNEL_OTA_DRY_FLASH": "1",
                "ARK_TEST_PROC_MTD": str(mtd_f),
            },
        )
        self.assertNotEqual(r_mtd.returncode, 0)
        self.assertEqual((self.root / "tmp" / "ark-kernel-ota.status").read_text().strip(), "error")
        self.assertIn("particao firmware MTD", (self.root / "tmp" / "ark-kernel-ota.log").read_text())

    def test_09_frontend_ui_contracts_badge_double_confirm_3s_and_shortcut(self):
        js = KERNEL_OTA_JS.read_text(encoding="utf-8")
        sys_js = SYSTEM_JS.read_text(encoding="utf-8")
        # Top badge MUST read hardwareInfo (not non-existent currentData.hardware)
        self.assertIn("this.currentData.hardwareInfo", js)
        self.assertNotIn("this.currentData.hardware)", js)
        # Top pill dynamically synced in renderKernelOtaResult
        self.assertIn("ex-kernel-ota-top-pill", js)
        # Double confirmation + 3-second cooldown lock for BOTH ARK and Stock
        self.assertIn("let remainingSec = 3;", js)
        self.assertIn("safetyChecked", js)
        self.assertIn("Dupla confirmação anti-brick obrigatória (espera de segurança de 3s)", js)
        # Dedicated progress modal so download/SHA-256/sysupgrade -T log stays visible
        self.assertIn("ex-kernel-ota-progress", js)
        # 1-click shortcut from Hardware & Silício modal
        self.assertIn("openKernelOtaModal", js)
        self.assertIn("this.openKernelOtaModal()", sys_js)

    def test_10_release_asset_api_url_helper_minified_and_multiline_json_and_kota_fallback(self):
        kernel_repo = REPO_DIR.parent / "ark-router-kernel"
        target_bin = "openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin"
        release_payload = {
            "tag_name": "v25.12.6-ark2-w6x-complete",
            "url": "https://api.github.com/repos/Despensativo/ark-router-kernel/releases/111",
            "author": {"login": "Despensativo", "url": "https://api.github.com/users/Despensativo"},
            "assets": [
                {
                    "url": "https://api.github.com/repos/Despensativo/ark-router-kernel/releases/assets/10001",
                    "id": 10001,
                    "name": "SHA256SUMS",
                    "uploader": {"login": "Despensativo", "url": "https://api.github.com/users/Despensativo"},
                },
                {
                    "url": "https://api.github.com/repos/Despensativo/ark-router-kernel/releases/assets/20002",
                    "id": 20002,
                    "name": target_bin,
                    "uploader": {"login": "Despensativo", "url": "https://api.github.com/users/Despensativo"},
                },
                {
                    "url": "https://api.github.com/repos/Despensativo/ark-router-kernel/releases/assets/30003",
                    "id": 30003,
                    "name": "openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin",
                    "uploader": {"login": "Despensativo", "url": "https://api.github.com/users/Despensativo"},
                },
            ],
        }
        minified_f = self.root / "tmp" / "release-min.json"
        pretty_f = self.root / "tmp" / "release-pretty.json"
        minified_f.write_text(json.dumps(release_payload, separators=(",", ":")), encoding="utf-8")
        pretty_f.write_text(json.dumps(release_payload, indent=2), encoding="utf-8")

        # Must live in common.sh (without sourcing ezsetup.sh) and work even when jsonfilter is absent (awk RS="{")
        for jf_path in (minified_f, pretty_f):
            r = subprocess.run(
                [
                    "sh",
                    "-c",
                    f'. "{ARK_LIB_DIR / "common.sh"}"; '
                    f'command -v jsonfilter >/dev/null 2>&1 && alias jsonfilter=false; '
                    f'jsonfilter() {{ return 1; }}; '
                    f'ark_github_release_asset_api_url "{jf_path}" "{target_bin}"',
                ],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(r.returncode, 0, f"common.sh helper failed on {jf_path.name}: {r.stderr}")
            self.assertEqual(
                r.stdout.strip(),
                "https://api.github.com/repos/Despensativo/ark-router-kernel/releases/assets/20002",
            )

        # _kota_download_github_bin fallback without curl must download exact asset 20002 with octet-stream header
        dest_bin = self.root / "tmp" / "downloaded-via-api.bin"
        r_dl = subprocess.run(
            [
                "sh",
                "-c",
                f'ARK_ROOT="{self.root}"; ARK_LIB_DIR="{ARK_LIB_DIR}"; '
                f'. "{ARK_LIB_DIR / "common.sh"}"; . "{ARK_LIB_DIR / "modules" / "kernel_ota.sh"}"; '
                f'jsonfilter() {{ return 1; }}; '
                f'command() {{ if [ "$1" = "-v" ] && [ "$2" = "curl" ]; then return 1; fi; builtin command "$@"; }}; '
                f'ark_http_download_strict() {{ '
                f'  case "$1" in '
                f'    https://api.github.com/repos/*/releases/tags/*) cp "{minified_f}" "$2"; return 0 ;; '
                f'    https://api.github.com/repos/*/releases/assets/20002) '
                f'      [ "$4" = "Accept: application/octet-stream" ] || return 1; '
                f'      printf "ASSET-20002-OK" > "$2"; return 0 ;; '
                f'    *) return 1 ;; '
                f'  esac; '
                f'}}; '
                f'_kota_download_github_bin "25.12.6-ark2-w6x-complete" "{target_bin}" "{dest_bin}"',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_dl.returncode, 0, r_dl.stderr)
        self.assertEqual(dest_bin.read_text(encoding="utf-8"), "ASSET-20002-OK")
        self.assertTrue(kernel_repo.exists())

    def test_11_kmod_digit_hyphen_names_preserved_across_kota_check_and_publish(self):
        kernel_repo = REPO_DIR.parent / "ark-router-kernel"
        check_sh = kernel_repo / "scripts" / "ark-kernel-check.sh"
        publish_sh = kernel_repo / "scripts" / "publish-local-release.sh"

        # 1) Mock apk binary returning tricky digit-hyphen kmod names
        bin_d = self.root / "mock-bin"
        bin_d.mkdir(parents=True, exist_ok=True)
        mock_apk = bin_d / "apk"
        mock_apk.write_text(
            "#!/bin/sh\n"
            "cat <<'EOF'\n"
            "kmod-8021q-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-6rd-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-6in4-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-fs-9p-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-nls-iso8859-1-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-nls-iso8859-15-6.12.112-r1 aarch64_cortex-a53 {kernel} (GPL-2.0-only) [installed]\n"
            "kmod-mt7915e-6.12.112.2025.11.15~abcd-r1 aarch64_cortex-a53 {mt76} (ISC) [installed]\n"
            "EOF\n",
            encoding="utf-8",
        )
        mock_apk.chmod(0o755)

        expected = [
            "kmod-6in4",
            "kmod-6rd",
            "kmod-8021q",
            "kmod-fs-9p",
            "kmod-mt7915e",
            "kmod-nls-iso8859-1",
            "kmod-nls-iso8859-15",
        ]

        # Test _kota_list_installed_kmods via real mock apk (no mock-installed-kmods.txt)
        out_km = self.root / "tmp" / "parsed-kmods.txt"
        env = os.environ.copy()
        env["PATH"] = f"{bin_d}:{env.get('PATH', '')}"
        r_kota = subprocess.run(
            [
                "sh",
                "-c",
                f'ARK_ROOT="{self.root}"; ARK_LIB_DIR="{ARK_LIB_DIR}"; '
                f'. "{ARK_LIB_DIR / "common.sh"}"; . "{ARK_LIB_DIR / "modules" / "kernel_ota.sh"}"; '
                f'KOTA_PKG_MGR=apk; _kota_list_installed_kmods "{out_km}"',
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_kota.returncode, 0, r_kota.stderr)
        self.assertEqual(out_km.read_text(encoding="utf-8").splitlines(), expected)

        # Anti-brick check: if feed has kmod-8021q but NOT kmod-6rd, kmod-6rd MUST be flagged missing!
        bf = self._write_board("acer,predator-w6x-stock")
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete" / "kmods-list.txt").write_text(
            "kmod-8021q\nkmod-6in4\nkmod-fs-9p\nkmod-mt7915e\nkmod-nls-iso8859-1\nkmod-nls-iso8859-15\n",
            encoding="utf-8",
        )
        r_chk = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf), "PATH": env["PATH"]})
        d_chk = json.loads(r_chk.stdout)
        self.assertEqual(d_chk["audit"]["kmods_missing"], ["kmod-6rd"])

        # 2) Verify ark-kernel-check.sh and publish-local-release.sh have the fixed regex (and generate_kmods_list preserves all 7)
        self.assertNotIn("s/-[0-9].*$//", check_sh.read_text(encoding="utf-8"))
        self.assertNotIn("s/-[0-9].*\\.apk$//", publish_sh.read_text(encoding="utf-8"))

        kmod_apk_dir = self.root / "tmp" / "signed-kmods"
        kmod_apk_dir.mkdir(parents=True, exist_ok=True)
        for pkg in expected:
            (kmod_apk_dir / f"{pkg}-6.12.112-r1.apk").write_bytes(b"apk")
        pub_out = self.root / "tmp" / "pub-kmods-list.txt"
        # Extract generate_kmods_list function from publish-local-release.sh and execute it
        r_pub = subprocess.run(
            [
                "sh",
                "-c",
                f'eval "$(sed -n "/^generate_kmods_list()/,/^}}/p" "{publish_sh}")"; '
                f'generate_kmods_list "{kmod_apk_dir}" "{pub_out}"',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_pub.returncode, 0, r_pub.stderr)
        self.assertEqual(pub_out.read_text(encoding="utf-8").splitlines(), expected)

    def test_12_same_vermagic_ark1_to_ark2_and_legacy_feed_detect_update_available(self):
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=1\ncake_mq_701_03=1\n", encoding="utf-8")

        # 1) ark1 -> ark2 with IDENTICAL vermagic ea5240d9397812a78e04b13eedaab321 MUST parse current_rel_tag and report update_available!
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark1-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        r1 = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r1.returncode, 0, r1.stderr)
        d1 = json.loads(r1.stdout)
        self.assertEqual(d1["current_rel_tag"], "25.12.6-ark1-w6x-complete")
        self.assertEqual(d1["state"], "update_available")

        # 2) Legacy pkgs.ark-router.org feed EVEN WITH identical rel_tag and identical vermagic MUST report update_available!
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://pkgs.ark-router.org/25.12.6-ark2-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        r2 = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        d2 = json.loads(r2.stdout)
        self.assertEqual(d2["current_rel_tag"], "25.12.6-ark2-w6x-complete")
        self.assertTrue(d2["legacy_feed_detected"])
        self.assertEqual(d2["state"], "update_available")

    def test_13_per_board_manifest_slug_and_fallback_and_non_greedy_json_mtime(self):
        kernel_repo = REPO_DIR.parent / "ark-router-kernel"
        publish_sh = kernel_repo / "scripts" / "publish-local-release.sh"
        check_sh = kernel_repo / "scripts" / "ark-kernel-check.sh"
        kota_sh = ARK_LIB_DIR / "modules" / "kernel_ota.sh"

        # 1) Per-board manifest-${board_slug}.txt takes precedence over manifest.txt
        wr_line = (
            "cudy,wr3000-v1|25.12.6-ark2-w6x-complete|mediatek|filogic|6.12.112|"
            f"ea5240d9397812a78e04b13eedaab321|VALIDATED_HW|"
            f"openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|"
            "https://downloads.openwrt.org/releases/25.12.6/targets/mediatek/filogic/openwrt-25.12.6-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|"
            "https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.6-ark2-w6x-complete|"
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark2-w6x-complete/kmods-list.txt|113\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text("# header\n" + self.catalog_line + wr_line, encoding="utf-8")
        # Full manifest.txt has curl & htop; 16MB WR3000 per-board manifest does NOT have htop
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete" / "manifest-cudy_wr3000-v1.txt").write_text(
            "luci\nsqm-scripts\nusteer\n",
            encoding="utf-8",
        )
        bf_wr = self._write_board("cudy,wr3000-v1", model="Cudy WR3000 v1")
        (self.root / "etc" / "apk" / "world").write_text("luci\nhtop\n", encoding="utf-8")
        r_wr = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_wr)})
        d_wr = json.loads(r_wr.stdout)
        self.assertEqual(d_wr["audit"]["extra_pkgs"], ["htop"])
        self.assertEqual(d_wr["catalog"]["manifest_pkg_count"], 3)

        # W6x has no manifest-acer_predator-w6x-stock.txt yet -> falls back cleanly to manifest.txt (where htop is included!)
        bf_w6 = self._write_board("acer,predator-w6x-stock")
        r_w6 = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_w6)})
        d_w6 = json.loads(r_w6.stdout)
        self.assertEqual(d_w6["audit"]["extra_pkgs"], [])
        self.assertEqual(d_w6["catalog"]["manifest_pkg_count"], 5)

        # Verify publish-local-release.sh publishes manifest-${board_slug}.txt without breaking after first manifest
        pub_txt = publish_sh.read_text(encoding="utf-8")
        self.assertIn("manifest-", pub_txt)

        # 2) Non-greedy _kota_json_str & check.sh json_str on single-line JSON with repeated keys, and zero `date -r`
        self.assertNotIn("date -r", kota_sh.read_text(encoding="utf-8"))
        dup_json = self.root / "tmp" / "dup.json"
        dup_json.write_text('{"target":"first/target","nested":{"target":"wrong/second"}}', encoding="utf-8")
        r_js = subprocess.run(
            [
                "sh",
                "-c",
                f'. "{ARK_LIB_DIR / "common.sh"}"; . "{kota_sh}"; '
                f'jsonfilter() {{ return 1; }}; '
                f'_kota_json_str target "{dup_json}"',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_js.stdout.strip(), "first/target")

        r_cjs = subprocess.run(
            [
                "sh",
                "-c",
                f'eval "$(sed -n "/^json_str()/,/^}}/p" "{check_sh}")"; '
                f'jsonfilter() {{ return 1; }}; '
                f'json_str target "{dup_json}"',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_cjs.stdout.strip(), "first/target")


if __name__ == "__main__":
    unittest.main()
