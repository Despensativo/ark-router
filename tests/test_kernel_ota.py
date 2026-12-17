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

    def test_01_stock_w6x_detects_ark_available_and_audits_kmods_and_extra_pkgs(self):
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
        self.assertTrue(data["can_restore_stock"])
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

    def test_04_missing_kmods_blocks_unless_explicitly_confirmed_and_dry_flash_both_tracks(self):
        bf = self._write_board("acer,predator-w6x-stock")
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

        # Dual-Track Stock Restore: validates official downloads.openwrt.org sha256sums + sysupgrade -T!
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
        (self.mock / "github" / "openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin").write_bytes(b"TAMPERED")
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


if __name__ == "__main__":
    unittest.main()
