#!/usr/bin/env python3
"""
Comprehensive behavioral test suite for Multi-WAN media/topology support:
DOCSIS, FTTH (PPPoE/IPoE+VLAN), VDSL2 PTM, ADSL ATM, Starlink LEO, 4G/5G FWA,
tunnels (DS-Lite/MAP-E/MAP-T/464XLAT/WireGuard), OOTB offload guards,
international uci-defaults neutrality, HFSC, Doctor anti-ping-pong, and [AL-ARK-024].

Runs against real OpenWrt shell modules in isolated RouterSandbox (real sh + mock UCI).
"""
import json
import os
import shlex
import sys
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO = SCRIPT_DIR.parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from test_harness import RouterSandbox


def _reset_single_wan(sb, proto="dhcp", device="eth1", media=None, wan6_dev="eth1"):
    """Configure a clean single-WAN setup inside RouterSandbox."""
    sb.run_sh("uci -q delete network.wan2 || true; uci -q delete sqm.wan2 || true; uci -q delete mwan3.wan2 || true")
    sb.run_sh("uci -q delete equipe_dashboard.wan_profiles || true; uci -q delete equipe_dashboard.main.wan_profile || true")
    sb.run_sh("uci -q delete equipe_dashboard.main.starlink_mode || true; uci -q delete equipe_dashboard.main.sqm_local_low_rtt || true")
    sb.run_sh("uci -q delete network.wan.ark_vlan || true; uci -q delete network.wan.ark_wan_media || true; uci -q delete network.wan.tunlink || true; uci -q delete network.wan.peeraddr || true; uci -q delete network.wan.mtu || true; uci -q delete network.wan.device_mtu || true")
    sb.uci_set(f"network.wan.proto={proto}")
    if device is not None:
        sb.uci_set(f"network.wan.device={device}")
    else:
        sb.run_sh("uci -q delete network.wan.device || true")
    if media is not None:
        sb.uci_set(f"network.wan.ark_wan_media={media}")
    if wan6_dev is not None:
        sb.uci_set("network.wan6=interface")
        sb.uci_set("network.wan6.proto=dhcpv6")
        sb.uci_set(f"network.wan6.device={wan6_dev}")
    sb.uci_set("mwan3.wan.enabled=1")
    sb.uci_set("sqm.wan1.enabled=0")


class TestWanMediaTopology(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def _run_common(self, cmd):
        res = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; {cmd}')
        return res

    # ------------------------------------------------------------------
    # 1. ark_sanitize_wan6_config (PPPoE vs DS-Lite vs MAP vs DHCP)
    # ------------------------------------------------------------------
    def test_01a_sanitize_wan6_pppoe_migrates_to_at_wan(self):
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="ftth_pon", wan6_dev="eth1")
        res = self._run_common("ark_sanitize_wan6_config")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "@wan")

    def test_01b_sanitize_wan6_docsis_dslite_preserves_eth1_and_heals_loop(self):
        _reset_single_wan(self.sb, proto="dslite", device=None, media="docsis", wan6_dev="eth1")
        self.sb.uci_set("network.wan.tunlink=wan6")
        self.sb.uci_set("network.wan.peeraddr=aftr.vodafone.de")
        res = self._run_common("ark_sanitize_wan6_config")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "eth1")

        # Also verify healing if wan6.device was mistakenly @wan (circular tunnel loop)
        self.sb.uci_set("network.wan6.device=@wan")
        res2 = self._run_common("ark_sanitize_wan6_config")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertNotEqual(self.sb.uci_get("network.wan6.device"), "@wan")

    def test_01c_sanitize_wan6_map_and_dhcp_dualstack_preserve_eth1(self):
        for proto, extra in [
            ("dhcp", []),
            ("map", ["network.wan.tunlink=wan6", "network.wan.type=map-e"]),
            ("map", ["network.wan.tunlink=wan6", "network.wan.type=map-t"]),
        ]:
            with self.subTest(proto=proto, extra=extra):
                _reset_single_wan(self.sb, proto=proto, device="eth1", wan6_dev="eth1")
                for kv in extra:
                    self.sb.uci_set(kv)
                res = self._run_common("ark_sanitize_wan6_config")
                self.assertEqual(res.returncode, 0, res.stderr)
                self.assertEqual(self.sb.uci_get("network.wan6.device"), "eth1")

    # ------------------------------------------------------------------
    # 2. DOCSIS 1000/35M: framing, rtt 100ms, ingress, ack-filter, GSO
    # ------------------------------------------------------------------
    def test_02_docsis_1000_35_framing_sqm_aplus_and_lld_compat(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        fr = self._run_common("ark_wan_recommended_framing wan")
        self.assertEqual(fr.returncode, 0, fr.stderr)
        self.assertEqual(fr.stdout.strip(), "ethernet 18 64 none")

        # Configure SQM 1000/35M with Mode A+
        res_save = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|eth1|1|1000000|35000|ethernet|18",
            "waveform_aplus=1",
        )
        self.assertEqual(res_save.returncode, 0, res_save.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "ethernet")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "18")
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "64")

        iq = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        eq = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertIn("rtt 100ms", iq)
        self.assertRegex(iq, r"(^| )ingress( |$)")
        self.assertRegex(iq, r"(^| )no-split-gso( |$)")
        self.assertRegex(iq, r"(^| )wash( |$)")

        self.assertRegex(eq, r"(^| )ack-filter( |$)")
        self.assertNotIn("no-ack-filter", eq)
        self.assertRegex(eq, r"(^| )split-gso( |$)")
        self.assertNotRegex(eq, r"(^| )no-split-gso( |$)")
        self.assertRegex(eq, r"(^| )wash( |$)")

        # DOCSIS LLD opt-in: nowash on egress ONLY, ingress MUST keep wash
        res_lld = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|eth1|1|1000000|35000|ethernet|18",
            "waveform_aplus=1",
            "docsis_lld_compat=1",
        )
        self.assertEqual(res_lld.returncode, 0, res_lld.stderr)
        iq_lld = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        eq_lld = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertRegex(eq_lld, r"(^| )nowash( |$)")
        self.assertRegex(iq_lld, r"(^| )wash( |$)")
        self.assertNotIn("nowash", iq_lld)

    # ------------------------------------------------------------------
    # 3. DOCSIS + DS-Lite (Vodafone DE): shape_dev, no +40B, tunnel PPE block, MTU 1460
    # ------------------------------------------------------------------
    def test_03_docsis_dslite_vodafone_de_topology_and_ppe_block(self):
        _reset_single_wan(self.sb, proto="dslite", device=None, media="docsis", wan6_dev="eth1")
        self.sb.uci_set("network.wan.tunlink=wan6")
        self.sb.uci_set("network.wan.peeraddr=aftr.vodafone.de")

        # Update mock ubus to reflect DS-Lite + wan6 carrier eth1
        ubus_path = Path(self.sb.bin_dir) / "ubus"
        ubus_path.write_text(
            '#!/bin/sh\n'
            'case "$*" in\n'
            '  *"network.interface.wan status"*) printf \'{"up":true,"proto":"dslite","l3_device":"ds-wan","device":"ds-wan"}\\n\' ;;\n'
            '  *"network.interface.wan6 status"*) printf \'{"up":true,"proto":"dhcpv6","l3_device":"eth1","device":"eth1"}\\n\' ;;\n'
            '  *) printf \'{}\\n\' ;;\n'
            'esac\n'
        )
        os.chmod(ubus_path, 0o755)

        res = self._run_common(
            'echo "DEV=$(sqm_device_for_network wan)"; '
            'echo "FR=$(ark_wan_recommended_framing wan)"; '
            'echo "TUN=$(ark_wan_detect_tunnel wan)"; '
            'if ark_has_tunnel_wan; then echo "HASTUN=0"; else echo "HASTUN=1"; fi; '
            'echo "MTU=$(ark_get_min_wan_mtu)"'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        kv = dict(line.split("=", 1) for line in res.stdout.strip().splitlines() if "=" in line)
        self.assertEqual(kv["DEV"], "eth1")
        self.assertEqual(kv["FR"], "ethernet 18 64 none")  # NO +40B double count!
        self.assertEqual(kv["TUN"], "dslite")
        self.assertEqual(kv["HASTUN"], "0")
        self.assertEqual(kv["MTU"], "1460")

        # Verify wan-optimize-status JSON reports all new fields accurately
        st = self.sb.run_control("wan-optimize-status", "iface=wan")
        self.assertEqual(st.returncode, 0, st.stderr)
        data = json.loads(st.stdout)
        self.assertEqual(data["ark_wan_media"], "docsis")
        self.assertEqual(data["tunnel_type"], "dslite")
        self.assertEqual(data["shape_dev"], "eth1")
        self.assertEqual(data["recommended_framing"]["linklayer"], "ethernet")
        self.assertEqual(data["recommended_framing"]["overhead"], 18)
        self.assertEqual(data["recommended_framing"]["mpu"], 64)
        self.assertTrue(bool(data["ppe_blocked_reason"]))

    # ------------------------------------------------------------------
    # 4. FTTH PPPoE 1G/500M: 44/84, rtt 100ms default vs 30ms opt-in, no-ack-filter
    # ------------------------------------------------------------------
    def test_04_ftth_pppoe_gigabit_framing_rtt_optin_and_no_ack_filter(self):
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="ftth_pon")
        fr = self._run_common("ark_wan_recommended_framing wan")
        self.assertEqual(fr.stdout.strip(), "ethernet 44 84 none")

        # Default (sqm_local_low_rtt=0)
        res = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|1000000|500000|ethernet|44",
            "waveform_aplus=1",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        iq = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        eq = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertIn("rtt 100ms", iq)
        self.assertRegex(iq, r"(^| )ingress( |$)")
        self.assertIn("no-ack-filter", eq)
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "84")

        # Opt-in sqm_local_low_rtt=1 -> rtt 30ms
        res2 = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|1000000|500000|ethernet|44",
            "waveform_aplus=1",
            "sqm_local_low_rtt=1",
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        iq2 = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("rtt 30ms", iq2)
        self.assertNotIn("rtt 100ms", iq2)

    # ------------------------------------------------------------------
    # 5. FTTH IPoE + VLAN -> ethernet 42 84 none
    # ------------------------------------------------------------------
    def test_05_ftth_ipoe_vlan_framing(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1.100", media="ftth_pon")
        self.sb.uci_set("network.wan.ark_vlan=100")
        res = self._run_common('echo "VLAN=$(ark_wan_has_vlan wan)"; echo "FR=$(ark_wan_recommended_framing wan)"')
        self.assertEqual(res.returncode, 0, res.stderr)
        kv = dict(line.split("=", 1) for line in res.stdout.strip().splitlines() if "=" in line)
        self.assertEqual(kv["VLAN"], "vlan")
        self.assertEqual(kv["FR"], "ethernet 42 84 none")

    # ------------------------------------------------------------------
    # 6. ADSL ATM (pppoe / pppoa) & Mode A+ MUST NOT overwrite linklayer=atm
    # ------------------------------------------------------------------
    def test_06_adsl_atm_framing_and_aplus_preserves_atm(self):
        _reset_single_wan(self.sb, proto="pppoa", device="atm0", media="adsl_atm")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "atm 10 0 none")
        self.sb.uci_set("network.wan.encaps=llc")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "atm 14 0 none")

        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="adsl_atm")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "atm 44 0 none")

        res_save = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|16000|1000|atm|44",
            "waveform_aplus=1",
        )
        self.assertEqual(res_save.returncode, 0, res_save.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "atm")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "44")
        self.assertIsNone(self.sb.uci_get("sqm.wan1.tcMPU"))

        # Explicitly run sqm-waveform-aplus 1 and confirm atm is preserved!
        res_ap = self.sb.run_control("sqm-waveform-aplus", "1")
        self.assertEqual(res_ap.returncode, 0, res_ap.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "atm")
        self.assertIsNone(self.sb.uci_get("sqm.wan1.tcMPU"))

    # ------------------------------------------------------------------
    # 7. VDSL2 PTM (pppoe / dhcp + VLAN) & Mode A+ preserves ptm
    # ------------------------------------------------------------------
    def test_07_vdsl2_ptm_framing_and_aplus_preserves_ptm(self):
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="vdsl_ptm")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "ethernet 30 64 ptm")

        self.sb.uci_set("network.wan.device=eth1.7")
        self.sb.uci_set("network.wan.ark_vlan=7")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "ethernet 34 64 ptm")

        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="vdsl_ptm")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "ethernet 22 64 ptm")
        self.sb.uci_set("network.wan.device=eth1.101")
        self.sb.uci_set("network.wan.ark_vlan=101")
        self.assertEqual(self._run_common("ark_wan_recommended_framing wan").stdout.strip(), "ethernet 26 64 ptm")

        # Save + Mode A+ MUST preserve ptm keyword on both eqdisc_opts and iqdisc_opts
        res_save = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|eth1.101|1|100000|20000|ethernet|26",
            "waveform_aplus=1",
        )
        self.assertEqual(res_save.returncode, 0, res_save.stderr)
        res_ap = self.sb.run_control("sqm-waveform-aplus", "1")
        self.assertEqual(res_ap.returncode, 0, res_ap.stderr)
        eq = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        iq = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertRegex(eq, r"(^| )ptm( |$)")
        self.assertRegex(iq, r"(^| )ptm( |$)")

    # ------------------------------------------------------------------
    # 8. Starlink LEO & 5G FWA (qmi/mbim/wwan + 464xlat)
    # ------------------------------------------------------------------
    def test_08_starlink_and_5g_fwa_wwan_464xlat(self):
        # Starlink LEO
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="starlink_leo")
        res_sl = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; '
            'echo "RTT=$(ark_sqm_ingress_rtt_opt 250000 wan)"; '
            'echo "MODE=$(ark_sqm_ingress_mode_opt 250000 wan)"'
        )
        self.assertEqual(res_sl.returncode, 0, res_sl.stderr)
        self.assertIn("RTT=rtt 150ms", res_sl.stdout)
        self.assertIn("MODE=ingress", res_sl.stdout)

        # 5G FWA wwan (qmi + 464xlat)
        self.sb.run_sh("uci -q delete network.wan || true; uci -q delete network.wan6 || true")
        self.sb.uci_set("network.wwan=interface")
        self.sb.uci_set("network.wwan.proto=qmi")
        self.sb.uci_set("network.wwan.device=/dev/cdc-wdm0")
        self.sb.uci_set("network.wwan_4=interface")
        self.sb.uci_set("network.wwan_4.proto=464xlat")
        self.sb.uci_set("network.wwan_4.tunlink=wwan")
        res_fwa = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; '
            'echo "WANS=$(active_wan_networks | tr "\\n" " ")"; '
            'echo "MEDIA=$(ark_wan_get_media wwan)"; '
            'echo "RTT=$(ark_sqm_ingress_rtt_opt 300000 wwan)"; '
            'echo "TUN=$(ark_wan_detect_tunnel wwan)"; '
            'if ark_has_tunnel_wan; then echo "HASTUN=0"; else echo "HASTUN=1"; fi; '
            'echo "MTU=$(ark_get_min_wan_mtu)"'
        )
        self.assertEqual(res_fwa.returncode, 0, res_fwa.stderr)
        kv = dict(line.split("=", 1) for line in res_fwa.stdout.strip().splitlines() if "=" in line)
        self.assertIn("wwan", kv["WANS"].split())
        self.assertEqual(kv["MEDIA"], "lte_5g_fwa")
        self.assertEqual(kv["RTT"], "rtt 150ms")
        self.assertEqual(kv["TUN"], "464xlat")
        self.assertEqual(kv["HASTUN"], "0")
        self.assertEqual(kv["MTU"], "1480")

    # ------------------------------------------------------------------
    # 9. ezsetup.sh apply_operation_profile (DOCSIS ack-filter, ingress, HFSC, QSDK no-split-gso)
    # ------------------------------------------------------------------
    def test_09_ezsetup_operation_profile_preserves_docsis_hfsc_and_qsdk(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=eth1")
        self.sb.uci_set("sqm.wan1.download=1000000")
        self.sb.uci_set("sqm.wan1.upload=35000")
        self.sb.uci_set("sqm.wan1.qdisc=cake")
        self.sb.uci_set("sqm.wan1.script=layer_cake.qos")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.overhead=18")

        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/ezsetup.sh"; apply_operation_profile gamer')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        eq = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        iq = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertRegex(eq, r"(^| )ack-filter( |$)")
        self.assertRegex(iq, r"(^| )ingress( |$)")
        self.assertIn("rtt 100ms", iq)
        self.assertRegex(eq, r"(^| )split-gso( |$)")
        self.assertRegex(iq, r"(^| )no-split-gso( |$)")

        # QSDK ECM must force no-split-gso even on 35M upload!
        r_qsdk = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/ezsetup.sh"; '
            'ark_has_qsdk_ecm() { return 0; }; '
            'apply_operation_profile gamer'
        )
        self.assertEqual(r_qsdk.returncode, 0, r_qsdk.stderr)
        eq_qsdk = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertRegex(eq_qsdk, r"(^| )no-split-gso( |$)")

        # Engine hfsc_fq_codel must NOT be overwritten to cake!
        self.sb.uci_set("equipe_dashboard.settings.sqm_engine=hfsc_fq_codel")
        self.sb.uci_set("sqm.wan1.ark_engine=hfsc_fq_codel")
        self.sb.uci_set("sqm.wan1.qdisc=fq_codel")
        self.sb.uci_set("sqm.wan1.script=ark_hfsc_fqcodel.qos")
        r_hfsc = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/ezsetup.sh"; apply_operation_profile gamer')
        self.assertEqual(r_hfsc.returncode, 0, r_hfsc.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.script"), "ark_hfsc_fqcodel.qos")
        self.assertEqual(self.sb.uci_get("sqm.wan1.qdisc"), "fq_codel")

    # ------------------------------------------------------------------
    # 10. sqm-toggle 1 with 0/0 and no plan -> needs_rates: true, PPE intact
    # ------------------------------------------------------------------
    def test_10_sqm_toggle_zero_rates_returns_needs_rates_without_disabling_ppe(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan1.download=0")
        self.sb.uci_set("sqm.wan1.upload=0")
        self.sb.run_sh("uci -q delete network.wan.ark_plan_dl_kbps || true; uci -q delete network.wan.ark_plan_ul_kbps || true")

        res = self.sb.run_control("sqm-toggle", "1")
        self.assertNotEqual(res.returncode, 0)
        payload = json.loads(res.stdout.strip())
        self.assertFalse(payload["ok"])
        self.assertTrue(payload["needs_rates"])
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")

    # ------------------------------------------------------------------
    # 11. International neutrality in 99-ark-router-{wifi,theme,ntp-clock}
    # ------------------------------------------------------------------
    def test_11_international_uci_defaults_neutrality(self):
        # Set up German/international router config
        (Path(self.sb.etc_config) / "system").write_text(
            "config system\n"
            "\toption hostname 'OpenWrt'\n"
            "\toption zonename 'Europe/Berlin'\n"
            "\toption timezone 'CET-1CEST,M3.5.0,M10.5.0/3'\n\n"
            "config timeserver 'ntp'\n"
            "\tlist server '0.openwrt.pool.ntp.org'\n"
        )
        (Path(self.sb.etc_config) / "luci").write_text(
            "config core 'main'\n"
            "\toption lang 'auto'\n\n"
            "config internal 'themes'\n"
        )
        (Path(self.sb.etc_config) / "wireless").write_text(
            "config wifi-device 'radio0'\n"
            "\toption type 'mac80211'\n"
            "\toption band '2g'\n"
            "\toption channel 'auto'\n"
            "\toption country 'DE'\n\n"
            "config wifi-device 'radio1'\n"
            "\toption type 'mac80211'\n"
            "\toption band '5g'\n"
            "\toption htmode 'HE80'\n"
            "\toption channel 'auto'\n"
            "\toption country 'DE'\n\n"
            "config wifi-iface 'default_radio1'\n"
            "\toption device 'radio1'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'OpenWrt'\n"
        )
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.language=auto")

        for script_name in ["99-ark-router-theme", "99-ark-router-wifi", "99-ark-router-ntp-clock"]:
            p = shlex.quote(str(REPO / "root/etc/uci-defaults" / script_name))
            res = self.sb.run_sh(f"sh {p}")
            self.assertEqual(res.returncode, 0, f"{script_name} failed: {res.stderr}")

        # Theme: lang remains 'auto', NEVER forced to pt_br
        self.assertEqual(self.sb.uci_get("luci.main.lang"), "auto")

        # Wi-Fi: country remains DE, 5GHz channels ONLY 36 40 44 48 (NO 149-161!)
        self.assertEqual(self.sb.uci_get("wireless.radio0.country"), "DE")
        self.assertEqual(self.sb.uci_get("wireless.radio1.country"), "DE")
        ch5 = (self.sb.uci_get("wireless.radio1.channels") or "").split()
        self.assertEqual(ch5, ["36", "40", "44", "48"])
        for forbidden in ("149", "153", "157", "161"):
            self.assertNotIn(forbidden, ch5)

        # NTP/Clock: preserves Europe/Berlin and uses global NTP (NO ntp.br!)
        self.assertEqual(self.sb.uci_get("system.@system[0].zonename"), "Europe/Berlin")
        ntp_servers = self.sb.uci_get("system.ntp.server") or ""
        self.assertNotIn("ntp.br", ntp_servers)
        self.assertIn("time.cloudflare.com", ntp_servers)

    # ------------------------------------------------------------------
    # 12. Brazil profile in 99-ark-router-wifi keeps UNII-3 (149-161) intact
    # ------------------------------------------------------------------
    def test_12_brazil_profile_wifi_keeps_unii3_channels(self):
        (Path(self.sb.etc_config) / "system").write_text(
            "config system\n"
            "\toption hostname 'OpenWrt'\n"
            "\toption zonename 'America/Sao_Paulo'\n"
            "\toption timezone '<-03>3'\n"
        )
        (Path(self.sb.etc_config) / "wireless").write_text(
            "config wifi-device 'radio1'\n"
            "\toption type 'mac80211'\n"
            "\toption band '5g'\n"
            "\toption htmode 'HE80'\n"
            "\toption channel 'auto'\n"
            "\toption country 'BR'\n\n"
            "config wifi-iface 'default_radio1'\n"
            "\toption device 'radio1'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'OpenWrt'\n"
        )
        p = shlex.quote(str(REPO / "root/etc/uci-defaults/99-ark-router-wifi"))
        res = self.sb.run_sh(f"sh {p}")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.country"), "BR")
        ch5 = (self.sb.uci_get("wireless.radio1.channels") or "").split()
        self.assertEqual(ch5, ["36", "40", "44", "48", "149", "153", "157", "161"])

    # ------------------------------------------------------------------
    # 13. ark_hw_maybe_enable_ootb_offload positive + every guard
    # ------------------------------------------------------------------
    def test_13_ootb_offload_enables_when_safe_and_blocks_on_every_guard(self):
        def run_ootb(extra_sh=""):
            return self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
                'ark_has_ppe_offload() { return 0; }; '
                'ark_has_qsdk_ecm() { return 1; }; '
                'ark_qsdk_ecm_owns_offload() { return 1; }; '
                'ark_is_hub_mode() { return 1; }; '
                'ark_is_satellite_or_ap() { return 1; }; '
                f'{extra_sh} '
                'ark_hw_maybe_enable_ootb_offload'
            )

        # Positive case: single clean WAN, !sqm, PPE present -> enables SW + HW offload
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        self.sb.run_sh("uci -q delete equipe_dashboard.main.ootb_offload_applied || true")
        res_ok = run_ootb()
        self.assertEqual(res_ok.returncode, 0, res_ok.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.ootb_offload_applied"), "1")

        # Negative guards: MUST stay 0/0!
        guards = [
            ("dslite", lambda: (self.sb.uci_set("network.wan.proto=dslite"), self.sb.uci_set("network.wan.tunlink=wan6")), ""),
            ("map", lambda: (self.sb.uci_set("network.wan.proto=map"), self.sb.uci_set("network.wan.tunlink=wan6")), ""),
            ("464xlat", lambda: (self.sb.uci_set("network.wan_4=interface"), self.sb.uci_set("network.wan_4.proto=464xlat")), ""),
            ("wireguard_wan", lambda: (
                self.sb.uci_set("network.wg0=interface"),
                self.sb.uci_set("network.wg0.proto=wireguard"),
                self.sb.uci_set("network.wg0.defaultroute=1"),
                self.sb.uci_set("network.wgp1=wireguard_wg0"),
                self.sb.uci_set("network.wgp1.route_allowed_ips=1"),
                self.sb.uci_add_list("network.wgp1.allowed_ips=0.0.0.0/0"),
            ), ""),
            ("qsdk_ecm", lambda: None, "ark_has_qsdk_ecm() { return 0; };"),
            ("multiwan", lambda: (self.sb.uci_set("mwan3.wan2=interface"), self.sb.uci_set("mwan3.wan2.enabled=1")), ""),
            ("sqm_active", lambda: self.sb.uci_set("sqm.wan1.enabled=1"), ""),
            ("user_disabled", lambda: (self.sb.uci_set("equipe_perf.settings=settings"), self.sb.uci_set("equipe_perf.settings.flow_offload_user_disabled=1")), ""),
        ]
        for name, setup_fn, extra_sh in guards:
            with self.subTest(guard=name):
                self.sb.cleanup()
                self.sb = RouterSandbox()
                _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
                self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
                self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
                setup_fn()
                r = run_ootb(extra_sh)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0", f"guard {name} leaked flow_offloading=1")
                self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0", f"guard {name} leaked flow_offloading_hw=1")

    # ------------------------------------------------------------------
    # 14. ark_hfsc_fqcodel.qos preserves Starlink/DOCSIS ingress targets & atm/ptm
    # ------------------------------------------------------------------
    def test_14_hfsc_fqcodel_preserves_starlink_docsis_ingress_and_atm_ptm(self):
        qos_path = shlex.quote(str(REPO / "root/usr/lib/sqm/ark_hfsc_fqcodel.qos"))

        def run_hfsc(media, dev, rate, dir_mode, linklayer="ethernet", overhead="18"):
            tc_log = Path(self.sb.state_dir) / f"tc_{media}_{dir_mode}.log"
            script = (
                f'TC_LOG={shlex.quote(str(tc_log))}; : > "$TC_LOG"; '
                'TC="mock_tc"; IP="true"; '
                'mock_tc() { echo "$*" >> "$TC_LOG"; return 0; }; '
                'logger() { :; }; '
                'get_stab_string() { :; }; '
                'ark_hfsc_apply_filters() { return 0; }; '
                'ark_qos_direction_budget_bytes() { echo 16777216; }; '
                'ark_qos_memory_kb() { echo 524288; }; '
                'ark_hw_apply_gso_gro_caps() { return 0; }; '
                f'IFACE={shlex.quote(dev)}; UPLINK=35000; DOWNLINK={rate}; '
                f'LINKLAYER={shlex.quote(linklayer)}; OVERHEAD={shlex.quote(overhead)}; '
                f'. "$ARK_LIB_DIR/common.sh"; '
                f'eval "$(sed -n \'/^ark_hfsc_detect_wan_net/,/^egress()/p\' {qos_path} | sed \'$d\')"; '
                f'ark_hfsc_build_tree "{dev}" "{rate}" "noecn" "{dir_mode}"'
            )
            res = self.sb.run_sh(script)
            self.assertEqual(res.returncode, 0, res.stderr)
            return tc_log.read_text(encoding="utf-8")

        # Starlink ingress at 250M MUST preserve 7.5ms/150ms (NOT overwrite with 5ms/100ms!)
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="starlink_leo")
        log_sl = run_hfsc("starlink_leo", "eth1", 250000, "ingress", "ethernet", "18")
        self.assertIn("target 7.5ms interval 150ms", log_sl)

        # DOCSIS ingress at 1000M MUST preserve 4ms/80ms (NOT overwrite with 5ms/100ms!)
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        log_doc = run_hfsc("docsis", "eth1", 1000000, "ingress", "ethernet", "18")
        self.assertIn("target 4ms interval 80ms", log_doc)

        # ADSL ATM MUST preserve linklayer atm in stab!
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="adsl_atm")
        log_atm = run_hfsc("adsl_atm", "pppoe-wan", 16000, "egress", "atm", "44")
        self.assertIn("linklayer atm", log_atm)
        self.assertIn("overhead 44", log_atm)

        # VDSL2 PTM MUST preserve PTM framing overhead 30 on pppoe-wan
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="vdsl_ptm")
        log_ptm = run_hfsc("vdsl_ptm", "pppoe-wan", 100000, "egress", "ethernet", "30")
        self.assertIn("overhead 30 linklayer ethernet", log_ptm)

    # ------------------------------------------------------------------
    # 15. Doctor zero ping-pong on DOCSIS, zero packet_steering drift, and [AL-ARK-024]
    # ------------------------------------------------------------------
    def test_15a_doctor_zero_pingpong_docsis_and_packet_steering_rps(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=eth1")
        self.sb.uci_set("sqm.wan1.download=1000000")
        self.sb.uci_set("sqm.wan1.upload=35000")
        self.sb.uci_set("sqm.wan1.qdisc=cake")
        self.sb.uci_set("sqm.wan1.script=layer_cake.qos")
        self.sb.uci_set("network.globals.packet_steering=0")

        # Simulate installed ark-hardware-tune managing RPS on eth1 in sysfs
        hw_init = Path(self.sb.temp_dir) / "etc" / "init.d" / "ark-hardware-tune"
        hw_init.write_text("#!/bin/sh\nexit 0\n")
        os.chmod(hw_init, 0o755)
        rps_file = Path(self.sb.sys_net) / "eth1" / "queues" / "rx-0" / "rps_cpus"
        rps_file.parent.mkdir(parents=True, exist_ok=True)
        rps_file.write_text("0e\n")

        # network.sh sets docsis framing (ethernet 18 mpu 64)
        res_opt = self.sb.run_control("wan-optimize-set", "iface=wan", "preset=docsis")
        self.assertEqual(res_opt.returncode, 0, res_opt.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "ethernet")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "18")
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "64")
        self.assertEqual(self.sb.uci_get("network.globals.packet_steering"), "0")

        # sqm-status / system-hardware-sqm-audit MUST report packet_steering_active=true on multi-core when RPS active
        res_st = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; '
            'grep() { case "$*" in *"/proc/cpuinfo"*) echo 4; return 0 ;; *) command grep "$@" ;; esac; }; '
            'handle_sqm sqm-status'
        )
        self.assertEqual(res_st.returncode, 0, res_st.stderr)
        st_json = json.loads(res_st.stdout)
        self.assertTrue(st_json["packet_steering_active"])
        self.assertEqual(st_json["ark_wan_media"], "docsis")

        # Run doctor-run and verify ZERO overhead/framing fail and ZERO packet_steering drift
        res_doc = self.sb.run_control("doctor-run")
        self.assertEqual(res_doc.returncode, 0, res_doc.stderr)
        doc_json = json.loads(res_doc.stdout)
        checks = doc_json.get("checks", [])

        ov_checks = [c for c in checks if "SQM Overhead" in c.get("name", "")]
        self.assertTrue(ov_checks, f"Expected SQM Overhead check in {checks}")
        for c in ov_checks:
            self.assertEqual(c["status"], "OK", f"Ping-pong detected in doctor overhead check: {c}")

        # Verify doctor-fix does NOT alter overhead/tcMPU or flip packet_steering back to 1
        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0, res_fix.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "18")
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "64")
        self.assertEqual(self.sb.uci_get("network.globals.packet_steering"), "0")

    def test_15b_al_ark_024_cake_mq_blocked_on_ifb_and_mtk_soc_eth(self):
        # Verify [AL-ARK-024]: cake_mq MUST stay disabled on ifb* and ineligible on mtk_soc_eth
        soc_dev = Path(self.sb.sys_net) / "eth1" / "device" / "driver"
        soc_dev.mkdir(parents=True, exist_ok=True)
        fake_drv = Path(self.sb.temp_dir) / "sys" / "bus" / "platform" / "drivers" / "mtk_soc_eth"
        fake_drv.mkdir(parents=True, exist_ok=True)
        os.rmdir(soc_dev)
        os.symlink(str(fake_drv), str(soc_dev))
        (Path(self.sb.sys_net) / "eth1" / "queues" / "tx-0").mkdir(parents=True, exist_ok=True)
        (Path(self.sb.sys_net) / "eth1" / "queues" / "tx-1").mkdir(parents=True, exist_ok=True)

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/qos-resources.sh"; '
            'if ark_qos_egress_mq_eligible ifb4eth1; then echo "IFB=ALLOW"; else echo "IFB=BLOCK"; fi; '
            'if ark_qos_egress_mq_eligible eth1; then echo "MTK=ALLOW"; else echo "MTK=BLOCK"; fi'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("IFB=BLOCK", res.stdout)
        self.assertIn("MTK=BLOCK", res.stdout)

    def test_16_wan_save_docsis_dslite_macaddr_and_modem_ip(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="auto", wan6_dev="eth1")
        res = self.sb.run_control(
            "wan-save",
            "iface=wan",
            "proto=dslite",
            "ark_wan_media=docsis",
            "peeraddr=aftr.vodafone.de",
            "tunlink=wan6",
            "macaddr=aa:bb:cc:dd:ee:ff",
            "modem_ip=192.168.100.1",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.proto"), "dslite")
        self.assertEqual(self.sb.uci_get("network.wan.ark_wan_media"), "docsis")
        self.assertEqual(self.sb.uci_get("network.wan.peeraddr"), "aftr.vodafone.de")
        self.assertEqual(self.sb.uci_get("network.wan.tunlink"), "wan6")
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan_modem.proto"), "static")
        self.assertEqual(self.sb.uci_get("network.wan_modem.ipaddr"), "192.168.100.254")

    # ------------------------------------------------------------------
    # 17-20. Targeted regressions from independent diff audit (#81/#85)
    # ------------------------------------------------------------------
    def test_17_active_wan_networks_returns_rc0_with_ipv4_wan(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        res = self._run_common("active_wan_networks")
        self.assertEqual(res.returncode, 0, f"active_wan_networks must exit 0 with active IPv4 WAN, stderr={res.stderr}")
        self.assertIn("wan", res.stdout.split())

    def test_18_wan_save_dslite_disables_ppe_hw_and_omits_tunnel_ipv6_delegate(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis", wan6_dev="eth1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        self.sb.uci_set("network.wan.ipv6=1")
        self.sb.uci_set("network.wan.delegate=1")

        res = self.sb.run_control(
            "wan-save",
            "iface=wan",
            "proto=dslite",
            "ark_wan_media=docsis",
            "peeraddr=aftr.vodafone.de",
            "tunlink=wan6",
            "delegate=1",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")
        self.assertIsNone(self.sb.uci_get("network.wan.ipv6"))
        self.assertIsNone(self.sb.uci_get("network.wan.delegate"))
        self.assertEqual(self.sb.uci_get("network.wan6.delegate"), "1")

    def test_19_sync_sqm_flow_offload_blocks_ppe_hw_restore_on_dslite(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis", wan6_dev="eth1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        self.sb.uci_set("sqm.wan1.enabled=1")
        r_on = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # User migrates WAN to DS-Lite while SQM is on, then disables SQM -> PPE HW MUST stay 0!
        self.sb.uci_set("network.wan.proto=dslite")
        self.sb.uci_set("network.wan.tunlink=wan6")
        self.sb.uci_set("sqm.wan1.enabled=0")
        r_off = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

    def test_20_legacy_sqm_save_syncs_wan1_plan_and_sanitize_strips_nowash(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("sqm.wan1.ark_margin_mode=exact")
        self.sb.run_sh("uci -q delete network.wan.ark_plan_dl_kbps || true; uci -q delete network.wan.ark_plan_ul_kbps || true")

        res = self.sb.run_control("sqm-save", "wan1_enabled=1", "wan1_download=400000", "wan1_upload=35000")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.ark_plan_dl_kbps"), "400000")
        self.assertEqual(self.sb.uci_get("network.wan.ark_plan_ul_kbps"), "35000")

        # Verify 99-ark-router-dhcp-sanitize removes stale nowash when docsis_lld_compat=0 (no 'nowash wash' pileup)
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nonat flows nowash memlimit 4M")
        san = shlex.quote(str(REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"))
        r_san = self.sb.run_sh(f"sh {san}")
        self.assertEqual(r_san.returncode, 0, r_san.stderr)
        eq_out = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("wash", eq_out)
        self.assertNotIn("nowash", eq_out)
        self.assertIn("nonat", eq_out)
        self.assertNotIn("nat", eq_out)
        self.assertIn("flows", eq_out)
        self.assertNotIn("dual-srchost", eq_out)

    def test_21_dhcp_sanitize_migrates_gso_per_direction_and_aligns_with_doctor(self):
        """Regression (#91/#92): 99-ark-router-dhcp-sanitize aligns split-gso/no-split-gso per direction with sqm.sh/doctor.sh."""
        san = shlex.quote(str(REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"))

        # Case 1: High-rate symmetric FTTH/PPPoE (720M DL / 640M UL >= 150000 kbps)
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="auto")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.qdisc=cake")
        self.sb.uci_set("sqm.wan1.script=layer_cake.qos")
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=640000")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.overhead=34")
        self.sb.uci_set("sqm.wan1.tcMPU=64")
        self.sb.uci_set("sqm.wan1.mpu=64")
        self.sb.uci_set("sqm.wan1.waveform_aplus=1")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=besteffort flows wash split-gso rtt 20ms memlimit 4M nonat")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost no-ack-filter wash memlimit 4M")

        r_high = self.sb.run_sh(f"sh {san}")
        self.assertEqual(r_high.returncode, 0, r_high.stderr)
        iq_high = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        eq_high = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("no-split-gso", iq_high)
        self.assertNotIn("split-gso", iq_high)
        self.assertIn("ingress", iq_high)
        self.assertIn("100ms", iq_high)
        self.assertIn("no-split-gso", eq_high)
        self.assertNotIn("split-gso", eq_high)

        # Doctor MUST report zero WARN/FAIL for SQM CAKE after sanitize migration
        r_doc = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        doc_checks = json.loads(r_doc.stdout).get("checks", [])
        cake_warns = [c for c in doc_checks if "SQM CAKE" in c.get("name", "") and c.get("status") != "OK"]
        self.assertEqual(cake_warns, [], f"SQM CAKE still misaligned after sanitize: {cake_warns}")

        # Case 2: Asymmetric link (720M DL >= 150000, slow 35M UL < 150000, non-QSDK)
        # -> DL migrates split-gso -> no-split-gso; UL keeps split-gso (and strips stale no-split-gso)
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=35000")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=besteffort flows wash split-gso rtt 100ms ingress memlimit 4M nonat")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost ack-filter wash split-gso memlimit 4M")
        r_asym = self.sb.run_sh(f"sh {san}")
        self.assertEqual(r_asym.returncode, 0, r_asym.stderr)
        iq_asym = (self.sb.uci_get("sqm.wan1.iqdisc_opts") or "").split()
        eq_asym = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("no-split-gso", iq_asym)
        self.assertNotIn("split-gso", iq_asym)
        self.assertIn("split-gso", eq_asym)
        self.assertNotIn("no-split-gso", eq_asym)

        # Case 2b: Stale no-split-gso on slow 35M UL (< 150000, non-QSDK) MUST migrate back to split-gso
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost ack-filter wash no-split-gso memlimit 4M")
        r_slow = self.sb.run_sh(f"sh {san}")
        self.assertEqual(r_slow.returncode, 0, r_slow.stderr)
        eq_slow = (self.sb.uci_get("sqm.wan1.eqdisc_opts") or "").split()
        self.assertIn("split-gso", eq_slow)
        self.assertNotIn("no-split-gso", eq_slow)

    # ------------------------------------------------------------------
    # 22. Fix 1: wan-optimize-set preset sync, no doctor ping-pong, UI anti-0/0 guard
    # ------------------------------------------------------------------
    def test_22_fix1_wan_optimize_sync_presets_no_doctor_pingpong_and_ui_guard(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="auto")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.overhead=18")

        # Flow offload=1 + linklayer_profile=none MUST preserve saved framing & map dhcp_cable -> docsis
        r_fo = self.sb.run_control(
            "wan-optimize-set", "iface=wan", "preset=dhcp_cable",
            "flow_offload=1", "linklayer_profile=none", "enable_sqm=0",
        )
        self.assertEqual(r_fo.returncode, 0, r_fo.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.ark_wan_media"), "docsis")
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "ethernet")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "18")
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "0")

        # xpon_vlan -> ftth_pon + overhead=34 MUST NOT ping-pong with doctor.sh
        r_xv = self.sb.run_control(
            "wan-optimize-set", "iface=wan", "preset=xpon_vlan",
            "flow_offload=0", "linklayer_profile=vlan_34", "enable_sqm=1",
            "sqm_download=300000", "sqm_upload=150000",
        )
        self.assertEqual(r_xv.returncode, 0, r_xv.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.ark_wan_media"), "ftth_pon")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "34")
        r_doc = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        ov_warns = [
            c for c in json.loads(r_doc.stdout).get("checks", [])
            if "Overhead" in c.get("name", "") and c.get("status") != "OK"
        ]
        self.assertEqual(ov_warns, [], f"Doctor ping-pong on xpon_vlan overhead 34: {ov_warns}")

        # UI modal contract check
        modals_src = (REPO / "src/modules/network_modals.js").read_text(encoding="utf-8")
        self.assertNotIn("const requiresSqm = linklayerProfile !== 'none'", modals_src)
        self.assertIn("Informe primeiro a velocidade do seu plano", modals_src)
        self.assertIn("if (!effectiveFlowOffload)", modals_src)

    # ------------------------------------------------------------------
    # 23. Fix 2: Regulatory 5 GHz ACS channel sync on country change
    # ------------------------------------------------------------------
    def test_23_fix2_wifi_5g_channels_sync_on_country_change(self):
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.radio1.channel=auto")
        self.sb.uci_set("wireless.radio1.acs_exclude_dfs=1")
        self.sb.uci_set("wireless.radio1.country=00")
        self.sb.run_sh("uci -q delete wireless.radio1.channels; for c in 36 40 44 48; do uci add_list wireless.radio1.channels=$c; done; uci commit wireless")

        r_br = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_wifi_sync_5g_channels_for_country radio1 BR; uci commit wireless')
        self.assertEqual(r_br.returncode, 0, r_br.stderr)
        self.assertEqual((self.sb.uci_get("wireless.radio1.channels") or "").split(), ["36", "40", "44", "48", "149", "153", "157", "161"])

        # Switch to DE with fixed UNII-3 channel 149 -> resets channel=auto + UNII-1 only
        self.sb.uci_set("wireless.radio1.channel=149")
        r_de = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_wifi_sync_5g_channels_for_country radio1 DE; uci commit wireless')
        self.assertEqual(r_de.returncode, 0, r_de.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "auto")
        self.assertEqual(self.sb.uci_get("wireless.radio1.acs_exclude_dfs"), "1")
        self.assertEqual((self.sb.uci_get("wireless.radio1.channels") or "").split(), ["36", "40", "44", "48"])

    # ------------------------------------------------------------------
    # 24. Fix 3 & Fix 5: Custom RTT preservation & ark_dl_unlimited reset
    # ------------------------------------------------------------------
    def test_24_fix3_fix5_rtt_preservation_and_upload_only_reset(self):
        net_js = (REPO / "src/modules/network.js").read_text(encoding="utf-8")
        self.assertIn("curIqdisc: curIqdisc", net_js)
        self.assertIn("isLocalLowRtt", net_js)
        self.assertIn("rtt 30ms", net_js)
        self.assertIn("uploadOnly: '0'", net_js)

        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        r_uo = self.sb.run_control(
            "sqm-save-v2", "waveform_aplus=1", "upload_only=1",
            "wan=wan1|wan|eth1|1|0|35000|ethernet|18|diffserv4 nat dual-srchost wash|diffserv4 nat dual-dsthost wash ingress rtt 100ms",
        )
        self.assertEqual(r_uo.returncode, 0, r_uo.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.ark_dl_unlimited"), "1")

        # Restoring download > 0 (even without explicit upload_only=0) MUST reset ark_dl_unlimited=0
        r_dl = self.sb.run_control(
            "sqm-save-v2", "waveform_aplus=1",
            "wan=wan1|wan|eth1|1|400000|35000|ethernet|18|diffserv4 nat dual-srchost wash|diffserv4 nat dual-dsthost wash ingress rtt 100ms",
        )
        self.assertEqual(r_dl.returncode, 0, r_dl.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.ark_dl_unlimited"), "0")

    # ------------------------------------------------------------------
    # 25. Fix 4: OOTB offload deferred recovery without breaking no-snapshot safety
    # ------------------------------------------------------------------
    def test_25_fix4_ootb_offload_deferred_recovery(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.run_sh("uci -q delete equipe_dashboard.main.ootb_offload_applied || true; uci -q delete equipe_dashboard.main.ootb_offload_deferred || true; uci commit equipe_dashboard")

        # Boot with SQM active -> deferred, NOT permanently applied
        r_def = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'ark_has_ppe_offload() { return 0; }; ark_has_qsdk_ecm() { return 1; }; '
            'ark_qsdk_ecm_owns_offload() { return 1; }; ark_is_hub_mode() { return 1; }; '
            'ark_is_satellite_or_ap() { return 1; }; ark_hw_maybe_enable_ootb_offload'
        )
        self.assertEqual(r_def.returncode, 0, r_def.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertNotEqual(self.sb.uci_get("equipe_dashboard.main.ootb_offload_applied"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.ootb_offload_deferred"), "1")

        # User later disables SQM (without snapshot) -> sync_sqm_flow_offload triggers deferred OOTB
        self.sb.uci_set("sqm.wan1.enabled=0")
        r_rec = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; '
            'ark_has_ppe_offload() { return 0; }; ark_has_qsdk_ecm() { return 1; }; '
            'ark_qsdk_ecm_owns_offload() { return 1; }; ark_is_hub_mode() { return 1; }; '
            'ark_is_satellite_or_ap() { return 1; }; sync_sqm_flow_offload'
        )
        self.assertEqual(r_rec.returncode, 0, r_rec.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.ootb_offload_applied"), "1")
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.main.ootb_offload_deferred"))

    # ------------------------------------------------------------------
    # 26. Fix 6 & Fix 9: DS-Lite disables SW+HW offload, sets wan6.delegate, restores on DHCP
    # ------------------------------------------------------------------
    def test_26_fix6_fix9_dslite_offload_snapshot_and_wan6_delegate_order(self):
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="docsis")
        self.sb.run_sh("uci -q delete network.wan6 || true; uci commit network")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")

        # Fresh DS-Lite without pre-existing network.wan6 -> apply_wan_proto creates wan6 BEFORE delegate=1
        r_ds = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dslite",
            "peeraddr=2001:db8::1", "delegate=1",
        )
        self.assertEqual(r_ds.returncode, 0, r_ds.stderr)
        self.assertEqual(self.sb.uci_get("network.wan6"), "interface")
        self.assertEqual(self.sb.uci_get("network.wan6.delegate"), "1")
        self.assertIsNone(self.sb.uci_get("network.wan.delegate"))
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")
        self.assertEqual(self.sb.uci_get("equipe_perf.tunnel_offload_snapshot.saved_flow_offloading"), "1")

        # Doctor detects and fixes SW flow_offloading=1 on DS-Lite too
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        r_doc_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(r_doc_fix.returncode, 0, r_doc_fix.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # Leaving DS-Lite back to DHCP restores offload snapshot
        r_back = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "ark_wan_media=docsis",
        )
        self.assertEqual(r_back.returncode, 0, r_back.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertIsNone(self.sb.uci_get("equipe_perf.tunnel_offload_snapshot"))

    # ------------------------------------------------------------------
    # 27. Fix 7 & Fix 9: Native IPv6 ra_mtu=1500 on DS-Lite + hotplug preserves tunnel MTU
    # ------------------------------------------------------------------
    def test_27_fix7_fix9_lan_ra_mtu_and_hotplug_tunnel_guard(self):
        _reset_single_wan(self.sb, proto="dslite", device="", media="docsis", wan6_dev="eth1")
        self.sb.uci_set("network.wan.tunlink=wan6")
        self.sb.uci_set("network.wg0=interface")
        self.sb.uci_set("network.wg0.mtu=1420")

        r_mtu = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; '
            'printf "%s|%s|%s\n" "$(ark_get_min_wan_mtu)" "$(ark_get_min_wan_mtu ipv6_ra)" "$(ark_optimal_wg_mtu)"; '
            'ark_sync_lan_ipv6_ra_mtu'
        )
        self.assertEqual(r_mtu.returncode, 0, r_mtu.stderr)
        self.assertEqual(r_mtu.stdout.strip(), "1460|1500|1380")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1500")
        self.assertEqual(self.sb.uci_get("network.wg0.mtu"), "1380")

        # Hotplug on ds-wan MUST NOT overwrite /tmp/ark-mtu-probed-wan with 1500
        probe_file = Path(self.sb.temp_dir) / "tmp/ark-mtu-probed-wan"
        probe_file.parent.mkdir(parents=True, exist_ok=True)
        probe_file.write_text("1460\n", encoding="utf-8")
        hp = shlex.quote(str(REPO / "root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo"))
        r_hp = self.sb.run_sh(f'ACTION=ifup INTERFACE=wan DEVICE=ds-wan sh {hp}')
        self.assertEqual(r_hp.returncode, 0, r_hp.stderr)
        self.assertEqual(probe_file.read_text(encoding="utf-8").strip(), "1460")

        # Direct ark_probe_path_mtu on dslite without cached file returns 1460 (not 1500)
        probe_file.unlink()
        r_pr = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_probe_path_mtu wan')
        self.assertEqual(r_pr.returncode, 0, r_pr.stderr)
        self.assertEqual(r_pr.stdout.strip(), "1460")

    # ------------------------------------------------------------------
    # 28. Fix 8: ark-wireguard-wan-sync prefers native IPv6 over ds-wan IPv4 tunnel
    # ------------------------------------------------------------------
    def test_28_fix8_wireguard_wan_sync_prefers_native_ipv6_over_dslite(self):
        self.sb.uci_set("network.wgclient=interface")
        self.sb.uci_set("network.wgclient.proto=wireguard")
        self.sb.uci_set("network.wgp0=wireguard_wgclient")
        self.sb.uci_set("network.wgp0.public_key=TESTPUBKEY123")
        self.sb.uci_set("network.wgp0.endpoint_host=vpn.example.com")
        self.sb.uci_set("network.wgp0.endpoint_port=51820")

        wg_log = Path(self.sb.state_dir) / "wg_sync_calls.log"
        mock_bin = Path(self.sb.state_dir) / "wg_mock_bin"
        mock_bin.mkdir(parents=True, exist_ok=True)
        (mock_bin / "ip").write_text(
            '#!/bin/sh\n'
            'if [ "$1" = "-4" ]; then echo "default dev ds-wan scope link"; exit 0; fi\n'
            'if [ "$1" = "-6" ]; then echo "default via fe80::1 dev eth1"; exit 0; fi\n'
            'exit 0\n',
            encoding="utf-8",
        )
        (mock_bin / "nslookup").write_text(
            '#!/bin/sh\n'
            'printf "Server: 127.0.0.1\\nAddress: 127.0.0.1:53\\n\\nName: vpn.example.com\\nAddress 1: 198.51.100.10\\nAddress 2: 2001:db8::99\\n"\n',
            encoding="utf-8",
        )
        (mock_bin / "wg").write_text(
            f'#!/bin/sh\necho "$*" >> {shlex.quote(str(wg_log))}\nexit 0\n',
            encoding="utf-8",
        )
        for tool in ("ip", "nslookup", "wg"):
            (mock_bin / tool).chmod(0o755)

        sync_script = Path(self.sb.state_dir) / "ark-wireguard-wan-sync-test"
        raw_sync = (REPO / "root/usr/sbin/ark-wireguard-wan-sync").read_text(encoding="utf-8")
        (Path(self.sb.temp_dir) / "sys/class/net/wgclient").mkdir(parents=True, exist_ok=True)
        sync_script.write_text(raw_sync.replace("/sys/class/net/", f"{self.sb.temp_dir}/sys/class/net/"), encoding="utf-8")
        sync_script.chmod(0o755)

        res = self.sb.run_sh(f'PATH={shlex.quote(str(mock_bin))}:"$PATH" sh {shlex.quote(str(sync_script))}')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(wg_log.exists(), "wg command was not called")
        self.assertIn("endpoint [2001:db8::99]:51820", wg_log.read_text(encoding="utf-8"))

    # ------------------------------------------------------------------
    # 29. Fix 10: HFSC VDSL2 PTM 64/65 rate, WISP PPPoE stab, wan2_6 & 99-ark-router-mwan3
    # ------------------------------------------------------------------
    def test_29_fix10_hfsc_vdsl_ptm_wan2_6_and_mwan3(self):
        qos_path = shlex.quote(str(REPO / "root/usr/lib/sqm/ark_hfsc_fqcodel.qos"))
        r_rates = self.sb.run_sh(
            f'eval "$(sed -n \'/^ark_hfsc_wire_equiv_rate/,/^ark_hfsc_build_tree/p\' {qos_path} | sed \'$d\')"; '
            'LINKLAYER=ethernet; '
            'r1="$(IFACE=pppoe-wan ark_hfsc_wire_equiv_rate 100000 vdsl_ptm)"; '
            'r2="$(IFACE=eth1 ark_hfsc_wire_equiv_rate 100000 vdsl_ptm)"; '
            'r3="$(IFACE=pppoe-wan ark_hfsc_wire_equiv_rate 100000 wisp_radio)"; '
            'r4="$(IFACE=eth1 ark_hfsc_wire_equiv_rate 100000 docsis)"; '
            'printf "%s|%s|%s|%s\n" "$r1" "$r2" "$r3" "$r4"'
        )
        self.assertEqual(r_rates.returncode, 0, r_rates.stderr)
        self.assertEqual(r_rates.stdout.strip(), "92500|94000|94500|95500")

        # WISP PPPoE stab uses mpu 64 overhead 26 (NOT GPON mpu 84 overhead 44)
        _reset_single_wan(self.sb, proto="pppoe", device="eth1", media="wisp_radio")
        tc_log = Path(self.sb.state_dir) / "tc_wisp_pppoe.log"
        r_wisp = self.sb.run_sh(
            f'TC_LOG={shlex.quote(str(tc_log))}; : > "$TC_LOG"; '
            'TC="mock_tc"; IP="true"; mock_tc() { echo "$*" >> "$TC_LOG"; return 0; }; '
            'logger() { :; }; get_stab_string() { :; }; ark_hfsc_apply_filters() { return 0; }; '
            'ark_qos_direction_budget_bytes() { echo 16777216; }; ark_qos_memory_kb() { echo 524288; }; '
            'ark_hw_apply_gso_gro_caps() { return 0; }; '
            'IFACE=pppoe-wan; UPLINK=50000; DOWNLINK=100000; LINKLAYER=ethernet; OVERHEAD=26; '
            '. "$ARK_LIB_DIR/common.sh"; '
            f'eval "$(sed -n \'/^ark_hfsc_detect_wan_net/,/^egress()/p\' {qos_path} | sed \'$d\')"; '
            'ark_hfsc_build_tree pppoe-wan 100000 noecn egress'
        )
        self.assertEqual(r_wisp.returncode, 0, r_wisp.stderr)
        wisp_out = tc_log.read_text(encoding="utf-8")
        self.assertIn("mpu 64 overhead 26 linklayer ethernet", wisp_out)
        self.assertNotIn("mpu 84 overhead 44", wisp_out)

        # wan2_6 standardization on secondary DS-Lite WAN
        r_w2 = self.sb.run_control(
            "wan-save", "iface=wan2", "mode=wan", "device=lan4", "proto=dslite", "peeraddr=2001:db8::2",
        )
        self.assertEqual(r_w2.returncode, 0, r_w2.stderr)
        self.assertEqual(self.sb.uci_get("network.wan2.tunlink"), "wan2_6")

        # 99-ark-router-mwan3 counts dslite (via tunlink) + wwan0 (qmi) as 2 active WANs
        mwan_script = (REPO / "root/etc/uci-defaults/99-ark-router-mwan3").read_text(encoding="utf-8")
        self.assertIn("^(wan|wwan)([0-9]+)?$", mwan_script)
        self.assertIn("dslite|map|464xlat", mwan_script)
        self.assertIn("qmi|mbim|ncm|modemmanager|wwan", mwan_script)

    # ------------------------------------------------------------------
    # 30. DHCP Option 61 (clientid) ASCII/hex encoder and wan-save persistence
    # ------------------------------------------------------------------
    def test_30_dhcp_option61_clientid_encode_and_wan_save(self):
        r_enc = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/network.sh"; '
            'a="$(ark_encode_dhcp_clientid "user@skydsl|pass")"; '
            'b="$(ark_encode_dhcp_clientid "hex:01:AA:bb")"; '
            'c="$(ark_encode_dhcp_clientid "0xDE:AD:BE:EF")"; '
            'd="$(ark_encode_dhcp_clientid "01:AA:bb")"; '
            'e="$(ark_encode_dhcp_clientid "010203040506")"; '
            'f="$(ark_encode_dhcp_clientid "")"; '
            'printf "%s|%s|%s|%s|%s|%s\n" "$a" "$b" "$c" "$d" "$e" "$f"'
        )
        self.assertEqual(r_enc.returncode, 0, r_enc.stderr)
        self.assertEqual(
            r_enc.stdout.strip(),
            "7573657240736b7964736c7c70617373|01aabb|deadbeef|01aabb|010203040506|",
        )

        # Control chars and odd-length hex must fail with rc=2
        r_ctrl = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/network.sh"; '
            'bad="$(printf "user\\001bad")"; '
            'ark_encode_dhcp_clientid "$bad"'
        )
        self.assertEqual(r_ctrl.returncode, 2)

        r_odd = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/network.sh"; '
            'ark_encode_dhcp_clientid "hex:abc"'
        )
        self.assertEqual(r_odd.returncode, 2)

        # wan-save proto=dhcp persists encoded clientid, preserves when omitted, clears when empty
        _reset_single_wan(self.sb, proto="dhcp", device="eth1", media="auto")
        r_set = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp",
            "clientid=user@skydsl|pass",
        )
        self.assertEqual(r_set.returncode, 0, r_set.stderr)
        self.assertEqual(
            self.sb.uci_get("network.wan.clientid"),
            "7573657240736b7964736c7c70617373",
        )

        # Omitting clientid preserves previously stored Option 61
        r_keep = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp",
        )
        self.assertEqual(r_keep.returncode, 0, r_keep.stderr)
        self.assertEqual(
            self.sb.uci_get("network.wan.clientid"),
            "7573657240736b7964736c7c70617373",
        )

        # Invalid clientid rejects with rc=2 without clearing stored value
        r_bad = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp",
            "clientid=0x123",
        )
        self.assertEqual(r_bad.returncode, 2)
        self.assertEqual(
            self.sb.uci_get("network.wan.clientid"),
            "7573657240736b7964736c7c70617373",
        )

        # Empty clientid clears network.wan.clientid
        r_clr = self.sb.run_control(
            "wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp",
            "clientid=",
        )
        self.assertEqual(r_clr.returncode, 0, r_clr.stderr)
        self.assertIsNone(self.sb.uci_get("network.wan.clientid"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
