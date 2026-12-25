#!/usr/bin/env python3
"""TDD tests for ARK-Lab Kernel OTA anti-downgrade shield & ASU removal."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
CANON_REPO = SCRIPT_DIR.parent
LAB_OVERLAY_LIB = CANON_REPO / "root" / "usr" / "lib" / "ark"


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


class TestKernelOtaShield(unittest.TestCase):
    def setUp(self):
        self.td = tempfile.TemporaryDirectory(prefix="ark-kota-shield-")
        base = Path(self.td.name)
        self.root = base / "root"
        self.mock = base / "mock"
        self.bin_dir = base / "usr" / "sbin"
        self.lib_dir = base / "usr" / "lib" / "ark"

        shutil.copytree(CANON_REPO / "root" / "usr" / "lib" / "ark", self.lib_dir)
        # Already copied from CANON_REPO/root/usr/lib/ark
        self.bin_dir.mkdir(parents=True)
        shutil.copy2(CANON_REPO / "root" / "usr" / "sbin" / "equipe-dashboard-control", self.bin_dir / "equipe-dashboard-control")
        (self.bin_dir / "equipe-dashboard-control").chmod(0o755)
        self.control = self.bin_dir / "equipe-dashboard-control"

        for rel in ("tmp", "etc/config", "etc/apk/repositories.d", "sys/kernel", "usr/lib/ark-kernel", "proc"):
            (self.root / rel).mkdir(parents=True, exist_ok=True)

        self.ark_bin = b"FAKE-ARK-KERNEL-W6X-PAYLOAD" * 64
        self.ark_sha = sha256_bytes(self.ark_bin)
        (self.mock / "github").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.7-ark6-w6x-complete").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.7-ark6-wr3000").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.7-ark8-w6x-complete").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.6-ark2-w6x-complete").mkdir(parents=True, exist_ok=True)

        for tag in ("25.12.7-ark6-w6x-complete", "25.12.7-ark6-wr3000", "25.12.7-ark8-w6x-complete", "25.12.6-ark2-w6x-complete"):
            (self.mock / "pages" / tag / "kmods-list.txt").write_text("kmod-ifb\nkmod-sched-cake\n", encoding="utf-8")
            (self.mock / "pages" / tag / "manifest.txt").write_text("luci\ncurl\n", encoding="utf-8")

        self.cat_v7_ark6 = (
            "# catalog\n"
            f"acer,predator-w6x-stock|25.12.7-ark6-w6x-complete|mediatek|filogic|6.12.122|f4c7049ef1af6e919b2b7092f7f88a2c|VALIDATED_HW|openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark6-w6x-complete|https://despensativo.github.io/ark-router-kernel/25.12.7-ark6-w6x-complete/kmods-list.txt|113\n"
            f"cudy,wr3000-v1|25.12.7-ark6-wr3000|mediatek|filogic|6.12.122|fda260225257e15f632ddbc15f60ce43|VALIDATED_HW|openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark6-wr3000|https://despensativo.github.io/ark-router-kernel/25.12.7-ark6-wr3000/kmods-list.txt|90\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text(self.cat_v7_ark6, encoding="utf-8")

    def tearDown(self):
        self.td.cleanup()

    def _write_board(self, board_name, version="25.12.7", kver="6.12.122"):
        bf = self.root / "tmp" / "board.json"
        bf.write_text(
            json.dumps({
                "kernel": kver,
                "model": board_name,
                "board_name": board_name,
                "release": {"version": version, "target": "mediatek/filogic"},
            }),
            encoding="utf-8",
        )
        return bf

    def _run(self, args, extra_env=None):
        env = os.environ.copy()
        env.update({
            "ARK_ROOT": str(self.root),
            "ARK_LIB_DIR": str(self.lib_dir),
            "ARK_KERNEL_OTA_MOCK_DIR": str(self.mock),
            "ARK_TEST_PKG_MGR": "apk",
            "ARK_TEST_TMP_AVAIL_MB": "200",
            "ARK_TEST_OVL_TOTAL_MB": "49",
            "ARK_TEST_OVL_AVAIL_MB": "47",
            "ARK_TEST_KVER": "6.12.122",
            "ARK_KERNEL_OTA_MIN_BYTES": "64",
        })
        if extra_env:
            env.update(extra_env)
        return subprocess.run(
            ["sh", str(self.control)] + args,
            env=env,
            capture_output=True,
            text=True,
            timeout=20,
        )

    def test_01_stock_to_ark_available(self):
        bf = self._write_board("acer,predator-w6x-stock")
        r = self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        self.assertEqual(d["state"], "ark_available")
        self.assertTrue(d["can_install_ark"])
        self.assertFalse(d["can_restore_stock"])

    def test_02_equal_version_up_to_date_and_upgrade_ark1_to_ark2(self):
        cat_v6 = (
            "# catalog\n"
            f"acer,predator-w6x-stock|25.12.6-ark2-w6x-complete|mediatek|filogic|6.12.112|ea5240d9397812a78e04b13eedaab321|VALIDATED_HW|openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.6/targets/mediatek/filogic/openwrt-25.12.6-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.6-ark2-w6x-complete|https://despensativo.github.io/ark-router-kernel/25.12.6-ark2-w6x-complete/kmods-list.txt|113\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text(cat_v6, encoding="utf-8")
        bf = self._write_board("acer,predator-w6x-stock", version="25.12.6", kver="6.12.112")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=2\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark2-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        d = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf), "ARK_TEST_KVER": "6.12.112"}).stdout)
        self.assertEqual(d["state"], "up_to_date")
        self.assertTrue(d["can_install_ark"])
        self.assertTrue(d["can_restore_stock"])

        # ark1 -> ark2 upgrade allowed
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=1\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://despensativo.github.io/ark-router-kernel/25.12.6-ark1-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        d2 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf), "ARK_TEST_KVER": "6.12.112"}).stdout)
        self.assertEqual(d2["state"], "update_available")
        self.assertTrue(d2["can_install_ark"])

        # Legacy feed forces update_available
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=2\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://pkgs.ark-router.org/25.12.6-ark2-w6x-complete/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n",
            encoding="utf-8",
        )
        d3 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf), "ARK_TEST_KVER": "6.12.112"}).stdout)
        self.assertEqual(d3["state"], "update_available")
        self.assertTrue(d3["legacy_feed_detected"])

    def test_03_w6x_offline_feed_ark7_blocks_downgrade_to_ark6(self):
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=7\n", encoding="utf-8")
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").write_text(
            "ark_rev=7\nrelease_tag=25.12.7-ark7-lab-w6x-complete\nvermagic=f4c7049ef1af6e919b2b7092f7f88a2c\nkernel_release=6.12.122\n",
            encoding="utf-8",
        )
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "/usr/share/ark-local-feed/kmods/packages.adb\n",
            encoding="utf-8",
        )
        d = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)}).stdout)
        self.assertEqual(d["state"], "ahead_of_catalog")
        self.assertEqual(d["current_rel_tag"], "25.12.7-ark7-lab-w6x-complete")
        self.assertFalse(d["can_install_ark"])
        self.assertTrue(d["can_restore_stock"])

        # kernel-ota-start ark MUST fail closed with anti-downgrade error
        rs = self._run(["kernel-ota-start", "ark"], {"ARK_TEST_BOARD_JSON": str(bf)})
        self.assertNotEqual(rs.returncode, 0)
        self.assertIn("anti-downgrade", rs.stderr.lower())

        # Even without release_tag in caps (ark_rev=7 alone + identical vermagic), MUST still block!
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").unlink()
        d2 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)}).stdout)
        self.assertEqual(d2["state"], "ahead_of_catalog")
        self.assertFalse(d2["can_install_ark"])

    def test_04_wr3000_ark7_blocks_downgrade_to_ark6(self):
        bf = self._write_board("cudy,wr3000-v1")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=7\n", encoding="utf-8")
        (self.root / "etc" / "apk" / "repositories.d" / "distfeeds.list").write_text(
            "https://despensativo.github.io/ark-router-kernel/25.12.7-ark7-lab-wr3000/targets/mediatek/filogic/kmods/6.12.122-1-c078543db2bca419bb4e14dcd392bfd6/packages.adb\n",
            encoding="utf-8",
        )
        d = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)}).stdout)
        self.assertEqual(d["state"], "ahead_of_catalog")
        self.assertFalse(d["can_install_ark"])
        self.assertTrue(d["can_restore_stock"])

    def test_05_future_ark8_allows_upgrade_from_ark7(self):
        cat_v8 = (
            "# catalog\n"
            f"acer,predator-w6x-stock|25.12.7-ark8-w6x-complete|mediatek|filogic|6.12.122|99999999999999999999999999999999|VALIDATED_HW|openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark8-w6x-complete|https://despensativo.github.io/ark-router-kernel/25.12.7-ark8-w6x-complete/kmods-list.txt|113\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text(cat_v8, encoding="utf-8")
        bf = self._write_board("acer,predator-w6x-stock")
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=7\n", encoding="utf-8")
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").write_text(
            "ark_rev=7\nrelease_tag=25.12.7-ark7-lab-w6x-complete\nkernel_release=6.12.122\n",
            encoding="utf-8",
        )
        d = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf)}).stdout)
        self.assertEqual(d["state"], "update_available")
        self.assertTrue(d["can_install_ark"])

    def test_06_asu_toggle_blocked_without_package(self):
        r1 = self._run(["asu-check-toggle", "1"])
        self.assertNotEqual(r1.returncode, 0)
        self.assertIn("removido", r1.stderr.lower())
        self.assertFalse((self.root / "etc" / "config" / "attendedsysupgrade").exists())
        r0 = self._run(["asu-check-toggle", "0"])
        self.assertEqual(r0.returncode, 0, r0.stderr)
        self.assertFalse((self.root / "etc" / "config" / "attendedsysupgrade").exists())

    def test_07_same_kernel_detects_newer_ark_router_and_rebuilt_image(self):
        (self.mock / "pages" / "25.12.7-ark7-wr3000").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.7-ark7-wr3000" / "kmods-list.txt").write_text("kmod-ifb\n", encoding="utf-8")
        (self.mock / "pages" / "25.12.7-ark7-wr3000" / "manifest.txt").write_text("luci\n", encoding="utf-8")
        (self.mock / "pages" / "25.12.7-ark7-w6x-complete").mkdir(parents=True, exist_ok=True)
        (self.mock / "pages" / "25.12.7-ark7-w6x-complete" / "kmods-list.txt").write_text("kmod-ifb\n", encoding="utf-8")
        (self.mock / "pages" / "25.12.7-ark7-w6x-complete" / "manifest.txt").write_text("luci\n", encoding="utf-8")

        cat_14 = (
            "# board_name|rel_tag|target|subtarget|kver|vermagic|status|bin_filename|bin_sha256|stock_url|release_url|kmods_url|kmod_count|ark_ver\n"
            f"cudy,wr3000-v1|25.12.7-ark7-wr3000|mediatek|filogic|6.12.122|c078543db2bca419bb4e14dcd392bfd6|VALIDATED_HW|openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark7-wr3000|https://despensativo.github.io/ark-router-kernel/25.12.7-ark7-wr3000/kmods-list.txt|83|3.0.2\n"
            f"acer,predator-w6x-stock|25.12.7-ark7-w6x-complete|mediatek|filogic|6.12.122|f4c7049ef1af6e919b2b7092f7f88a2c|VALIDATED_HW|openwrt-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-acer_predator-w6x-stock-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark7-w6x-complete|https://despensativo.github.io/ark-router-kernel/25.12.7-ark7-w6x-complete/kmods-list.txt|113|3.0.0\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text(cat_14, encoding="utf-8")
        (self.root / "usr" / "share" / "ark-router").mkdir(parents=True, exist_ok=True)
        (self.root / "sys" / "kernel" / "ark_caps").write_text("ark_rev=7\n", encoding="utf-8")

        # 1) WR3000: same kernel & vermagic, local 3.0.0 < catalog 3.0.2 => update_available (ark_router_update)
        bf_wr = self._write_board("cudy,wr3000-v1")
        (self.root / "usr" / "share" / "ark-router" / "VERSION").write_text("3.0.0\n", encoding="utf-8")
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").write_text(
            "ark_rev=7\nrelease_tag=25.12.7-ark7-wr3000\nvermagic=c078543db2bca419bb4e14dcd392bfd6\nkernel_release=6.12.122\n",
            encoding="utf-8",
        )
        d1 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_wr)}).stdout)
        self.assertEqual(d1["state"], "update_available")
        self.assertEqual(d1["update_reason"], "ark_router_update")
        self.assertEqual(d1["local_ark_version"], "3.0.0")
        self.assertEqual(d1["catalog"]["ark_ver"], "3.0.2")
        self.assertTrue(d1["can_install_ark"])

        # 2) W6x: same kernel & vermagic, local 3.0.2 > catalog 3.0.0 => up_to_date (local_ark_newer)
        bf_w6 = self._write_board("acer,predator-w6x-stock")
        (self.root / "usr" / "share" / "ark-router" / "VERSION").write_text("3.0.2\n", encoding="utf-8")
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").write_text(
            "ark_rev=7\nrelease_tag=25.12.7-ark7-w6x-complete\nvermagic=f4c7049ef1af6e919b2b7092f7f88a2c\nkernel_release=6.12.122\n",
            encoding="utf-8",
        )
        d2 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_w6)}).stdout)
        self.assertEqual(d2["state"], "up_to_date")
        self.assertEqual(d2["update_reason"], "local_ark_newer")
        self.assertEqual(d2["local_ark_version"], "3.0.2")
        self.assertEqual(d2["catalog"]["ark_ver"], "3.0.0")
        self.assertTrue(d2["can_install_ark"])

        # 3) WR3000: same kernel & same VERSION 3.0.2, but immutable image.sha256 differs => image_rebuilt
        bf_wr = self._write_board("cudy,wr3000-v1")
        (self.root / "usr" / "share" / "ark-router" / "VERSION").write_text("3.0.2\n", encoding="utf-8")
        (self.root / "usr" / "lib" / "ark-kernel" / "caps").write_text(
            "ark_rev=7\nrelease_tag=25.12.7-ark7-wr3000\nvermagic=c078543db2bca419bb4e14dcd392bfd6\nkernel_release=6.12.122\n",
            encoding="utf-8",
        )
        (self.root / "usr" / "lib" / "ark-kernel" / "image.sha256").write_text("a" * 64 + "\n", encoding="utf-8")
        d3 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_wr)}).stdout)
        self.assertEqual(d3["state"], "update_available")
        self.assertEqual(d3["update_reason"], "image_rebuilt")
        self.assertTrue(d3["image_sha_changed"])

        # 4) Matching image.sha256 => up_to_date cleanly
        (self.root / "usr" / "lib" / "ark-kernel" / "image.sha256").write_text(self.ark_sha + "\n", encoding="utf-8")
        d4 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_wr)}).stdout)
        self.assertEqual(d4["state"], "up_to_date")
        self.assertEqual(d4["update_reason"], "")
        self.assertFalse(d4["image_sha_changed"])

        # 5) Legacy 13-col catalog without ark_ver and without image.sha256 => up_to_date
        (self.root / "usr" / "lib" / "ark-kernel" / "image.sha256").unlink()
        cat_13 = (
            "# board_name|rel_tag|target|subtarget|kver|vermagic|status|bin_filename|bin_sha256|stock_url|release_url|kmods_url|kmod_count\n"
            f"cudy,wr3000-v1|25.12.7-ark7-wr3000|mediatek|filogic|6.12.122|c078543db2bca419bb4e14dcd392bfd6|VALIDATED_HW|openwrt-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|{self.ark_sha}|https://downloads.openwrt.org/releases/25.12.7/targets/mediatek/filogic/openwrt-25.12.7-mediatek-filogic-cudy_wr3000-v1-squashfs-sysupgrade.bin|https://github.com/Despensativo/ark-router-kernel/releases/tag/v25.12.7-ark7-wr3000|https://despensativo.github.io/ark-router-kernel/25.12.7-ark7-wr3000/kmods-list.txt|83\n"
        )
        (self.mock / "pages" / "catalog.txt").write_text(cat_13, encoding="utf-8")
        d5 = json.loads(self._run(["kernel-ota-check", "--force"], {"ARK_TEST_BOARD_JSON": str(bf_wr)}).stdout)
        self.assertEqual(d5["state"], "up_to_date")
        self.assertEqual(d5["catalog"]["ark_ver"], "")


if __name__ == "__main__":
    unittest.main()
