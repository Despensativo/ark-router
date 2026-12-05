#!/usr/bin/env python3
"""
Regression test suite for OpenWrt 19.07 / fw3 / QSDK parity upgrades:
1. Auto-heal of dead downloads.openwrt.org/releases/19.07.x -> archive.openwrt.org
2. Native fw3 Per-Device Bandwidth Limits (limit & hashlimit modes + RFC1918 LAN bypass + offload snapshot/restore)
3. Native fw3 Per-Device MAC Priority (iptables/ip6tables mangle DSCP + CONNMARK)
4. Native fw3 Hybrid SQM + Selective Bulk Flow Offload (xt_FLOWOFFLOAD + QCA ECM isolation)
5. Pure-POSIX ark-pppoe-padt record/status fallback without ucode or python3
6. Zero iptables/ip6tables leakage on fw4 systems
"""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]


class TestFw3OpenWrt1907Parity(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def _switch_sandbox_to_fw3(self):
        for p in (self.sb.fw4_wrapper, self.sb.nft_wrapper):
            if os.path.exists(p):
                os.remove(p)
        for tool in ("fw3", "iptables", "ip6tables"):
            tp = Path(self.sb.bin_dir) / tool
            tp.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            tp.chmod(0o755)

    def test_01_archive_openwrt_1907_distfeeds_auto_heal(self):
        opkg_dir = Path(self.sb.temp_dir) / "etc" / "opkg"
        opkg_dir.mkdir(parents=True, exist_ok=True)
        df = opkg_dir / "distfeeds.conf"
        df.write_text(
            "src/gz openwrt_base http://downloads.openwrt.org/releases/19.07.10/packages/x86_64/base\n"
            "src/gz openwrt_packages http://downloads.openwrt.org/releases/19.07.10/packages/x86_64/packages\n",
            encoding="utf-8",
        )
        res = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_ensure_working_distfeeds')
        self.assertEqual(res.returncode, 0, res.stderr)
        txt = df.read_text(encoding="utf-8")
        self.assertIn("http://archive.openwrt.org/releases/19.07.10/packages/x86_64/base", txt)
        self.assertNotIn("downloads.openwrt.org/releases/19.07.", txt)
        self.assertTrue((opkg_dir / "distfeeds.conf.orig").is_file())

    def test_02_fw3_per_device_bandwidth_limits_limit_and_hashlimit_with_snapshot(self):
        self._switch_sandbox_to_fw3()
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        self.sb.uci_set("equipe_devices.dev1=device")
        self.sb.uci_set("equipe_devices.dev1.mac=aa:bb:cc:dd:ee:01")
        self.sb.uci_set("equipe_devices.dev1.limit_enabled=1")
        self.sb.uci_set("equipe_devices.dev1.limit_down=20")
        self.sb.uci_set("equipe_devices.dev1.limit_up=10")
        self.sb.uci_set("equipe_devices.dev1.limit_lan_bypass=1")
        self.sb.uci_set("dhcp.h1=host")
        self.sb.uci_set("dhcp.h1.mac=aa:bb:cc:dd:ee:01")
        self.sb.uci_set("dhcp.h1.ip=192.168.1.50")

        # 1. Default fw3 fallback (-m limit)
        r_lim = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/devices.sh"; apply_device_bandwidth_limits')
        self.assertEqual(r_lim.returncode, 0, r_lim.stderr)
        apply_sh = Path(self.sb.temp_dir) / "etc" / "ark" / "apply_limits.sh"
        self.assertTrue(apply_sh.is_file())
        txt_lim = apply_sh.read_text(encoding="utf-8")
        self.assertIn("ARK_DEV_LIMITS", txt_lim)
        self.assertIn("192.168.0.0/16 -j RETURN", txt_lim)
        self.assertIn("-m limit --limit 1720/s --limit-burst 860 -j RETURN", txt_lim)
        self.assertIn("-d 192.168.1.50 -j ARK_DL_1", txt_lim)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("equipe_devices.ark_offload_snapshot.saved_flow_offloading"), "1")

        # 2. Hashlimit mode when xt_hashlimit available
        r_hl = self.sb.run_sh(
            'ARK_TEST_FW3_HASHLIMIT=1; export ARK_TEST_FW3_HASHLIMIT\n'
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/devices.sh"; apply_device_bandwidth_limits\n'
        )
        self.assertEqual(r_hl.returncode, 0, r_hl.stderr)
        txt_hl = apply_sh.read_text(encoding="utf-8")
        self.assertIn("-m hashlimit --hashlimit-above 2500kb/s --hashlimit-burst 2504kb", txt_hl)

        # 3. Disable restores saved offload snapshot and removes script
        self.sb.uci_set("equipe_devices.dev1.limit_enabled=0")
        r_off = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/devices.sh"; apply_device_bandwidth_limits')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertFalse(apply_sh.exists())
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

    def test_03_fw3_priority_devices_mangle_dscp_and_connmark(self):
        self._switch_sandbox_to_fw3()
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33=rule")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.src_mac=AA:11:BB:22:CC:33")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.set_dscp=EF")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.enabled=1")

        r_on = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_priority_devices_nft')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        fw3_sh = Path(self.sb.temp_dir) / "tmp" / "ark-prio-devices-fw3.sh"
        self.assertTrue(fw3_sh.is_file())
        txt = fw3_sh.read_text(encoding="utf-8")
        self.assertIn("ARK_PRIO_DEVICES", txt)
        self.assertIn("--mac-source aa:11:bb:22:cc:33", txt)
        self.assertIn("--set-dscp-class CS4", txt)
        self.assertIn("--set-xmark 0x000000a0/0x000000ff", txt)
        self.assertEqual(self.sb.uci_get("firewall.ark_fw3_resync.path"), "/usr/lib/ark/fw3-resync.sh")

        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.enabled=0")
        r_off = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_priority_devices_nft')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertFalse(fw3_sh.exists())

    def test_04_fw3_hybrid_flow_offload_and_qsdk_ecm_isolation(self):
        self._switch_sandbox_to_fw3()
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=800000")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=force")

        fw3_sh = Path(self.sb.temp_dir) / "tmp" / "ark-hybrid-offload-fw3.sh"
        r_on = self.sb.run_sh(
            'ARK_TEST_FW3_FLOWOFFLOAD=1; export ARK_TEST_FW3_FLOWOFFLOAD\n'
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload\n'
        )
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertTrue(fw3_sh.is_file())
        txt = fw3_sh.read_text(encoding="utf-8")
        self.assertIn("ARK_HYBRID_FT", txt)
        self.assertIn("-m connmark ! --mark 0x0/0x00000080 -j RETURN", txt)
        self.assertIn("--connbytes 262144: --connbytes-dir both --connbytes-mode bytes -j FLOWOFFLOAD", txt)

        # Simulate Qualcomm QSDK ECM (/sys/kernel/debug/ecm) -> MUST block xt_FLOWOFFLOAD
        ecm_dir = Path(self.sb.temp_dir) / "sys" / "kernel" / "debug" / "ecm"
        ecm_dir.mkdir(parents=True, exist_ok=True)
        r_ecm = self.sb.run_sh(
            'ARK_TEST_FW3_FLOWOFFLOAD=1; export ARK_TEST_FW3_FLOWOFFLOAD\n'
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload\n'
        )
        self.assertEqual(r_ecm.returncode, 0, r_ecm.stderr)
        self.assertFalse(fw3_sh.exists(), "QSDK ECM target must NOT install xt_FLOWOFFLOAD hybrid chain")

    def test_05_posix_pppoe_padt_ledger_without_ucode_or_python3(self):
        with tempfile.TemporaryDirectory(prefix="ark_padt_posix_") as td:
            root_p = Path(td) / "root"
            bin_p = Path(td) / "bin"
            (root_p / "proc" / "net").mkdir(parents=True)
            (root_p / "sys" / "class" / "net" / "eth1.10").mkdir(parents=True)
            (root_p / "etc" / "config").mkdir(parents=True)
            bin_p.mkdir(parents=True)

            # Little-endian 0x3412 -> wire 0x1234
            (root_p / "proc" / "net" / "pppoe").write_text(
                "Id       Address              Device\n"
                "00003412 70:72:cf:11:22:33    eth1.10\n",
                encoding="utf-8",
            )
            (root_p / "sys" / "class" / "net" / "eth1.10" / "address").write_text("aa:bb:cc:dd:ee:ff\n", encoding="utf-8")
            (root_p / "etc" / "config" / "network").write_text(
                "config interface 'wan'\n\toption proto 'pppoe'\n\toption device 'eth1.10'\n",
                encoding="utf-8",
            )

            # Minimal PATH without ucode or python3 (link only core POSIX tools)
            for tool in ("sh", "awk", "sed", "tr", "cat", "mkdir", "chmod", "mv", "dirname", "uname"):
                for base in ("/bin", "/usr/bin"):
                    src = Path(base) / tool
                    if src.exists():
                        os.symlink(src, bin_p / tool)
                        break

            env = {
                "PATH": str(bin_p),
                "ARK_ROOT": str(root_p),
                "ARK_PROC_BYTEORDER": "little",
            }
            padt_bin = str(REPO / "root" / "usr" / "sbin" / "ark-pppoe-padt")
            r_rec = subprocess.run(["/bin/sh", padt_bin, "record"], env=env, capture_output=True, text=True, timeout=15)
            self.assertEqual(r_rec.returncode, 0, r_rec.stderr)
            out_rec = json.loads(r_rec.stdout)
            self.assertEqual(out_rec["backend"], "posix")
            self.assertEqual(out_rec["updated"], 1)

            ledger = json.loads((root_p / "etc" / "ark-pppoe-ledger.json").read_text(encoding="utf-8"))
            entry = next(iter(ledger.values()))
            self.assertEqual(entry["session_id_hex"], "0x1234")
            self.assertEqual(entry["ac_mac"], "70:72:cf:11:22:33")
            self.assertEqual(entry["cpe_mac"], "aa:bb:cc:dd:ee:ff")
            self.assertEqual(entry["parent_dev"], "eth1")
            self.assertEqual(entry["vlan_id"], 10)

            r_st = subprocess.run(["/bin/sh", padt_bin, "status"], env=env, capture_output=True, text=True, timeout=15)
            self.assertEqual(r_st.returncode, 0, r_st.stderr)
            self.assertIn("0x1234", r_st.stdout)


if __name__ == "__main__":
    unittest.main()
