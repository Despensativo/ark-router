#!/usr/bin/env python3
"""
Unit tests for AmneziaWG (Anti-DPI WireGuard) and Wi-Fi 7 MLO in ARK Router.
"""
import os
import sys
import json
import base64
import unittest
import subprocess

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from test_harness import RouterSandbox


class TestAmneziaWGAndMLO(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_amneziawg_proto_script_syntax(self):
        """Verify that root/lib/netifd/proto/amneziawg.sh is valid POSIX ash syntax."""
        proto_script = os.path.join(REPO_DIR, "root", "lib", "netifd", "proto", "amneziawg.sh")
        self.assertTrue(os.path.isfile(proto_script))
        res = subprocess.run(["sh", "-n", proto_script], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, f"amneziawg.sh syntax error: {res.stderr}")

    def test_02_amneziawg_client_import_and_status(self):
        """Test importing an AmneziaWG .conf file with Jc, Jmin, Jmax, S1, S2, H1..H4 fields."""
        sample_conf = """[Interface]
PrivateKey = aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
Address = 10.8.0.2/24
DNS = 1.1.1.1
Jc = 4
Jmin = 40
Jmax = 70
S1 = 15
S2 = 25
H1 = 1284920194
H2 = 918274012
H3 = 391827401
H4 = 827104928

[Peer]
PublicKey = bBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=
Endpoint = 203.0.113.10:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
"""
        b64_conf = base64.b64encode(sample_conf.encode('utf-8')).decode('utf-8')

        # SEC-10: Without /usr/bin/awg, importing AmneziaWG .conf MUST fail with exit 2 (no silent downgrade)
        res_no_awg = self.sb.run_control("wireguard-client-import", b64_conf)
        self.assertEqual(res_no_awg.returncode, 2, f"Expected exit 2 without /usr/bin/awg: {res_no_awg.stderr}")

        # Provide /usr/bin/awg inside sandbox and execute wireguard-client-import
        awg_bin = os.path.join(self.sb.temp_dir, "usr", "bin", "awg")
        os.makedirs(os.path.dirname(awg_bin), exist_ok=True)
        with open(awg_bin, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(awg_bin, 0o755)

        res = self.sb.run_control("wireguard-client-import", b64_conf)
        self.assertEqual(res.returncode, 0, f"wireguard-client-import failed: {res.stderr}")
        self.assertIn("ok", res.stdout)

        # Verify UCI network.wgclient options
        self.assertEqual(self.sb.uci_get("network.wgclient.proto"), "amneziawg")
        self.assertEqual(self.sb.uci_get("network.wgclient.private_key"), "aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_jc"), "4")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_jmin"), "40")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_jmax"), "70")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_s1"), "15")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_s2"), "25")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_h1"), "1284920194")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_h4"), "827104928")

        # Query wireguard-client-status JSON
        status_res = self.sb.run_control("wireguard-client-status")
        self.assertEqual(status_res.returncode, 0)
        st = json.loads(status_res.stdout)
        self.assertTrue(st.get("configured"))
        self.assertTrue(st.get("is_amneziawg"))
        self.assertEqual(st.get("awg_jc"), "4")
        self.assertEqual(st.get("awg_h1"), "1284920194")

    def test_03_wifi_mlo_status_and_toggle(self):
        """Test Wi-Fi 7 MLO status and toggle actions (OpenWrt 25.12 mainline + QSDK)."""
        # 1. OpenWrt 25.12 mainline (mac80211): option mlo '1' on EHT wifi-iface + saved_* restoration
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.type=mac80211")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE40")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.type=mac80211")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=EHT160")
        self.sb.uci_set("wireless.default_radio1=wifi-iface")
        self.sb.uci_set("wireless.default_radio1.device=radio1")
        self.sb.uci_set("wireless.default_radio1.network=lan")
        self.sb.uci_set("wireless.default_radio1.mode=ap")
        self.sb.uci_set("wireless.default_radio1.ssid=ARK_5G")
        self.sb.uci_set("wireless.default_radio1.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio1.ieee80211w=1")
        self.sb.uci_set("wireless.default_radio1.key=MainlinePass123")

        status_res = self.sb.run_control("wifi-mlo-status")
        self.assertEqual(status_res.returncode, 0)
        st = json.loads(status_res.stdout)
        self.assertIn("supported", st)
        self.assertIn("enabled", st)

        # Toggle MLO ON (mainline)
        on_res = self.sb.run_control("wifi-mlo-toggle", "1")
        self.assertEqual(on_res.returncode, 0, on_res.stderr)
        self.assertIn("enabled", on_res.stdout)
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.mlo"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.encryption"), "sae")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ieee80211w"), "2")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_mlo_enc_default_radio1"), "sae-mixed")
        st_on = json.loads(self.sb.run_control("wifi-mlo-status").stdout)
        self.assertTrue(st_on["enabled"])

        # Toggle MLO OFF (restores saved_mlo_enc / saved_mlo_11w)
        off_res = self.sb.run_control("wifi-mlo-toggle", "0")
        self.assertEqual(off_res.returncode, 0, off_res.stderr)
        self.assertIn("disabled", off_res.stdout)
        self.assertIsNone(self.sb.uci_get("wireless.default_radio1.mlo"))
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.encryption"), "sae-mixed")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ieee80211w"), "1")
        st_off = json.loads(self.sb.run_control("wifi-mlo-status").stdout)
        self.assertFalse(st_off["enabled"])

        # 2. Qualcomm QSDK (qcawificfg80211): config wifi-mld 'mld0' with copied key + option mld
        self.sb.uci_set("wireless.wifi0=wifi-device")
        self.sb.uci_set("wireless.wifi0.type=qcawificfg80211")
        self.sb.uci_set("wireless.wifi0.htmode=EHT160")
        self.sb.uci_set("wireless.wifi0_ap=wifi-iface")
        self.sb.uci_set("wireless.wifi0_ap.device=wifi0")
        self.sb.uci_set("wireless.wifi0_ap.mode=ap")
        self.sb.uci_set("wireless.wifi0_ap.encryption=psk2")
        self.sb.uci_set("wireless.wifi0_ap.key=QsdkMloPass123")
        q_on = self.sb.run_control("wifi-mlo-toggle", "1")
        self.assertEqual(q_on.returncode, 0, q_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.mld0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.mld0.mode"), "ap")
        self.assertEqual(self.sb.uci_get("wireless.mld0.key"), "QsdkMloPass123")
        self.assertEqual(self.sb.uci_get("wireless.wifi0_ap.mld"), "mld0")
        q_off = self.sb.run_control("wifi-mlo-toggle", "0")
        self.assertEqual(q_off.returncode, 0, q_off.stderr)
        self.assertEqual(self.sb.uci_get("wireless.mld0.disabled"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.wifi0_ap.mld"))
        self.assertEqual(self.sb.uci_get("wireless.wifi0_ap.encryption"), "psk2")


if __name__ == "__main__":
    unittest.main()
