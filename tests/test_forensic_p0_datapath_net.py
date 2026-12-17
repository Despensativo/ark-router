#!/usr/bin/env python3
"""
Forensic TDD Regression Suite — Datapath, Network, IPv6/MWAN, SQM/QoS & Wi-Fi (#290)
Covers:
  - P0-4, P2-4a, P2-5a (network.sh)
  - P0-5, P1-3a, P1-7c, P2-4c (network_ipv6_mwan.sh)
  - P1-5, P1-7 (hw-tune.sh)
  - P1-6 (sqm.sh & qos-resources.sh)
  - P1-7 (wifi.sh)
"""
import json
import os
from pathlib import Path
import unittest

from test_harness import RouterSandbox


def _write_exec(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    os.chmod(path, 0o755)


class TestForensicDatapathNetWifi(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_p0_4_autowan_wan_to_lan_revert_keeps_wan_auto_0_and_preserves_saved_wan_auto(self):
        """P0-4: autowan-wan-to-lan revert must keep network.wan.auto=0 while wan_to_lan=1 and preserve saved_wan_auto."""
        self.sb.uci_set("network.br_lan=device")
        self.sb.uci_set("network.br_lan.name=br-lan")
        self.sb.uci_set("network.br_lan.type=bridge")
        self.sb.uci_add_list("network.br_lan.ports=lan1")
        self.sb.uci_set("network.lan.device=br-lan")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.auto=1")
        self.sb.uci_set("network.autowan=config")
        self.sb.uci_set("network.autowan.enabled=1")

        r_on = self.sb.run_control("autowan-wan-to-lan", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("network.autowan.wan_to_lan"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "0")
        self.assertEqual(self.sb.uci_get("network.autowan.saved_wan_auto"), "1")

        r_prom = self.sb.run_control("autowan-wan-to-lan", "promote")
        self.assertEqual(r_prom.returncode, 0, r_prom.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "1")
        self.assertEqual(self.sb.uci_get("network.autowan.wan_promoted"), "1")
        self.assertEqual(self.sb.uci_get("network.autowan.saved_wan_auto"), "1")

        r_rev = self.sb.run_control("autowan-wan-to-lan", "revert")
        self.assertEqual(r_rev.returncode, 0, r_rev.stderr)
        self.assertEqual(self.sb.uci_get("network.autowan.wan_to_lan"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "0", "wan.auto must stay 0 while wan_to_lan=1!")
        self.assertEqual(self.sb.uci_get("network.autowan.saved_wan_auto"), "1", "saved_wan_auto must survive revert!")
        self.assertIsNone(self.sb.uci_get("network.autowan.wan_promoted"))

        # Second promote -> revert cycle must still preserve original saved_wan_auto='1'
        self.assertEqual(self.sb.run_control("autowan-wan-to-lan", "promote").returncode, 0)
        self.assertEqual(self.sb.run_control("autowan-wan-to-lan", "revert").returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "0")
        self.assertEqual(self.sb.uci_get("network.autowan.saved_wan_auto"), "1")

        # Only autowan-wan-to-lan 0 restores saved_wan_auto and deletes it
        r_off = self.sb.run_control("autowan-wan-to-lan", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.auto"), "1")
        self.assertIsNone(self.sb.uci_get("network.autowan.saved_wan_auto"))
        self.assertIsNone(self.sb.uci_get("network.autowan.wan_to_lan"))

    def test_02_p0_4_autowan_toggle_preserves_and_restores_mwan_mode_and_use_policy(self):
        """P0-4: autowan-toggle 1/0 must snapshot and restore saved_mwan_mode and saved_mwan_use_policy."""
        self.sb.uci_set("equipe_dashboard.mwan=config")
        self.sb.uci_set("equipe_dashboard.mwan.mode=balanced")
        self.sb.uci_set("mwan3.default_rule_v4=rule")
        self.sb.uci_set("mwan3.default_rule_v4.use_policy=balanced")
        self.sb.uci_set("mwan3.https=rule")
        self.sb.uci_set("mwan3.https.use_policy=wan2_then_wan")
        self.sb.uci_set("mwan3.safe_banking=rule")
        self.sb.uci_set("mwan3.safe_banking.use_policy=wan2_only")

        r1 = self.sb.run_control("autowan-toggle", "1")
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("network.autowan.saved_mwan_mode"), "balanced")
        self.assertEqual(self.sb.uci_get("network.autowan.saved_mwan_use_policy"), "balanced")

        # Simulate Auto-WAN mutating mwan mode & policies while active
        self.sb.uci_set("equipe_dashboard.mwan.mode=failover")
        self.sb.uci_set("mwan3.default_rule_v4.use_policy=wan_then_wan2")
        self.sb.uci_set("mwan3.https.use_policy=wan_then_wan2")
        self.sb.uci_set("mwan3.safe_banking.use_policy=wan_then_wan2")

        r0 = self.sb.run_control("autowan-toggle", "0")
        self.assertEqual(r0.returncode, 0, r0.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mwan.mode"), "balanced")
        self.assertEqual(self.sb.uci_get("mwan3.default_rule_v4.use_policy"), "balanced")
        self.assertEqual(self.sb.uci_get("mwan3.https.use_policy"), "wan2_then_wan")
        self.assertEqual(self.sb.uci_get("mwan3.safe_banking.use_policy"), "wan2_only")
        self.assertIsNone(self.sb.uci_get("network.autowan.saved_mwan_mode"))
        self.assertIsNone(self.sb.uci_get("network.autowan.saved_mwan_use_policy"))

    def test_03_p2_4a_p2_5a_all_lan_wan_mgmt_igmp_toggle_and_modem_dnat_sync(self):
        """P2-4a & P2-5a: all_lan saved_wan_mgmt_auto + saved_wan_auto cleanup, lan-igmp-toggle AP LAN filter + saved_*, and modem_gui/telnet dest_ip sync."""
        # (a) mode=all_lan saves/restores saved_wan_mgmt_auto and cleans saved_wan_auto on exit
        self.sb.uci_set("network.br_lan=device")
        self.sb.uci_set("network.br_lan.name=br-lan")
        self.sb.uci_set("network.br_lan.type=bridge")
        self.sb.uci_add_list("network.br_lan.ports=lan1")
        self.sb.uci_set("network.lan.device=br-lan")
        self.sb.uci_set("network.wan2.proto=none")
        self.sb.uci_set("network.wan2.disabled=1")
        self.sb.uci_set("network.wan_mgmt=interface")
        self.sb.uci_set("network.wan_mgmt.proto=static")
        self.sb.uci_set("network.wan_mgmt.auto=0")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.disabled=0")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.disabled=0")

        r_all = self.sb.run_control("wan-save", "iface=wan", "mode=all_lan")
        self.assertEqual(r_all.returncode, 0, r_all.stderr)
        self.assertEqual(self.sb.uci_get("network.ark_ports.saved_wan_mgmt_auto"), "0")

        r_restore_wan = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp")
        self.assertEqual(r_restore_wan.returncode, 0, r_restore_wan.stderr)
        self.assertEqual(self.sb.uci_get("network.wan_mgmt.auto"), "0", "wan_mgmt.auto=0 must be restored, not forced to 1!")
        self.assertIsNone(self.sb.uci_get("network.ark_ports.saved_wan_mgmt_auto"))
        self.assertIsNone(self.sb.uci_get("network.ark_ports.saved_wan_auto"))

        # (b) lan-igmp-toggle only touches LAN AP VAPs and saves/restores saved_multicast_to_unicast
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.default_radio1=wifi-iface")
        self.sb.uci_set("wireless.default_radio1.device=radio1")
        self.sb.uci_set("wireless.default_radio1.network=lan")
        self.sb.uci_set("wireless.default_radio1.mode=ap")
        self.sb.uci_set("wireless.default_radio1.multicast_to_unicast=0")

        self.sb.uci_set("wireless.guest_radio1=wifi-iface")
        self.sb.uci_set("wireless.guest_radio1.device=radio1")
        self.sb.uci_set("wireless.guest_radio1.network=guest")
        self.sb.uci_set("wireless.guest_radio1.mode=ap")
        self.sb.uci_set("wireless.guest_radio1.multicast_to_unicast=0")

        self.sb.uci_set("wireless.mesh0=wifi-iface")
        self.sb.uci_set("wireless.mesh0.device=radio1")
        self.sb.uci_set("wireless.mesh0.network=lan")
        self.sb.uci_set("wireless.mesh0.mode=mesh")
        self.sb.uci_set("wireless.mesh0.multicast_to_unicast=1")

        self.assertEqual(self.sb.run_control("lan-igmp-toggle", "1").returncode, 0)
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.multicast_to_unicast"), "1")
        self.assertEqual(self.sb.uci_get("wireless.guest_radio1.multicast_to_unicast"), "0", "Guest VAP must not be modified!")
        self.assertEqual(self.sb.uci_get("wireless.mesh0.multicast_to_unicast"), "1", "Mesh VAP must not be modified!")

        self.assertEqual(self.sb.run_control("lan-igmp-toggle", "0").returncode, 0)
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.multicast_to_unicast"), "0")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio0.multicast_to_unicast"))
        self.assertEqual(self.sb.uci_get("wireless.mesh0.multicast_to_unicast"), "1", "Mesh VAP must remain 1 on toggle 0!")

        # (c) PPPoE profile apply / wan-save syncs dest_ip on existing modem_gui and modem_telnet redirects
        (self.root / "etc/config/firewall").write_text(
            "config defaults\n\toption flow_offloading '0'\n\n"
            "config zone\n\toption name 'wan'\n\tlist network 'wan'\n\n"
            "config redirect 'modem_gui'\n\toption name 'modem_gui'\n\toption dest 'wan'\n\toption dest_ip '192.168.1.1'\n\toption dest_port '80'\n\n"
            "config redirect\n\toption name 'modem_telnet'\n\toption dest 'wan'\n\toption dest_ip '192.168.1.1'\n\toption dest_port '23'\n",
            encoding="utf-8",
        )
        r_prof = self.sb.run_control(
            "pppoe-profile-save",
            "name=ProvedorSim",
            "username=cliente@sim",
            "password=segredo123",
            "modem_ip=192.168.18.1",
        )
        self.assertEqual(r_prof.returncode, 0, r_prof.stderr)
        r_wan = self.sb.run_control(
            "wan-save",
            "iface=wan",
            "mode=wan",
            "device=eth1",
            "proto=pppoe",
            "username=cliente@sim",
            "password=segredo123",
            "modem_ip=192.168.18.1",
        )
        self.assertEqual(r_wan.returncode, 0, r_wan.stderr)
        self.assertEqual(self.sb.uci_get("firewall.modem_gui.dest_ip"), "192.168.18.1")
        self.assertEqual(self.sb.uci_get("firewall.@redirect[1].dest_ip"), "192.168.18.1")

    def test_04_p0_5_p1_3a_ap_mode_service_order_no_dnsmasq_resurrection_ntp_and_ip6assign(self):
        """P0-5 & P1-3a: AP mode disables equipe-traffic-history, stops https-dns-proxy BEFORE dnsmasq (no :53 resurrection), disables ark_ntp_intercept and saves/restores ip6assign."""
        self.sb.uci_set("network.lan.ip6assign=60")
        self.sb.uci_set("firewall.ark_ntp_intercept=redirect")
        self.sb.uci_set("firewall.ark_ntp_intercept.enabled=1")

        svc_log = self.root / "tmp/ap_svc.log"
        dnsmasq_run = self.root / "tmp/dnsmasq.running"
        dnsmasq_run.write_text("1\n", encoding="utf-8")

        _write_exec(
            self.root / "etc/init.d/dnsmasq",
            f"#!/bin/sh\n"
            f'echo "dnsmasq:$1" >> "{svc_log}"\n'
            f'case "$1" in\n'
            f'  start|restart) echo 1 > "{dnsmasq_run}" ;;\n'
            f'  stop) echo 0 > "{dnsmasq_run}" ;;\n'
            f'esac\n'
            f"exit 0\n",
        )
        # Simulate real OpenWrt https-dns-proxy procd on_stop hook restarting dnsmasq!
        _write_exec(
            self.root / "etc/init.d/https-dns-proxy",
            f"#!/bin/sh\n"
            f'echo "https-dns-proxy:$1" >> "{svc_log}"\n'
            f'if [ "$1" = "stop" ]; then\n'
            f'  "{self.root}/etc/init.d/dnsmasq" restart\n'
            f'fi\n'
            f"exit 0\n",
        )
        _write_exec(
            self.root / "etc/init.d/equipe-traffic-history",
            f'#!/bin/sh\necho "equipe-traffic-history:$1" >> "{svc_log}"\nexit 0\n',
        )

        r_ap = self.sb.run_control(
            "system-network-mode-set", "ap", "static",
            "192.168.73.10", "255.255.255.0", "192.168.73.1", "192.168.73.1"
        )
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)

        events = svc_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("equipe-traffic-history:stop", events)
        self.assertIn("equipe-traffic-history:disable", events)
        self.assertIn("https-dns-proxy:stop", events)
        self.assertIn("https-dns-proxy:disable", events)
        self.assertIn("dnsmasq:stop", events)
        self.assertIn("dnsmasq:disable", events)
        self.assertEqual(
            dnsmasq_run.read_text(encoding="utf-8").strip(),
            "0",
            f"dnsmasq must NOT remain running after AP transition! Events: {events}",
        )
        self.assertEqual(self.sb.uci_get("firewall.ark_ntp_intercept.enabled"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.pre_bridge.saved_ap_ntp_intercept"), "1")
        self.assertIsNone(self.sb.uci_get("network.lan.ip6assign"))

        r_rtr = self.sb.run_control("system-network-mode-set", "router", "1")
        self.assertEqual(r_rtr.returncode, 0, r_rtr.stderr)
        self.assertEqual(self.sb.uci_get("firewall.ark_ntp_intercept.enabled"), "1")
        self.assertEqual(self.sb.uci_get("network.lan.ip6assign"), "60")

    def test_05_p1_7c_p2_4c_nat64_offload_guards_and_nptv6_masq6_preservation(self):
        """P1-7c & P2-4c: _ark_nat64_sync_offload checks fullcone=2, einat, mwan3>=2 and user_disabled; clean_nptv6_firewall preserves pre-existing masq6."""
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")

        # Enter NAT64 offload pause
        r_on = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 1')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")

        # Guard 1: fullcone=2
        self.sb.uci_set("firewall.@defaults[0].fullcone=2")
        self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 0')
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.sb.uci_set("firewall.@defaults[0].fullcone=0")

        # Guard 2: einat.global.enabled=1
        self.sb.uci_set("einat.global=einat")
        self.sb.uci_set("einat.global.enabled=1")
        self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 0')
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.sb.uci_set("einat.global.enabled=0")

        # Guard 3: mwan3 with >= 2 active WANs
        self.sb.uci_set("mwan3.wan2.enabled=1")
        self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 0')
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.sb.uci_set("mwan3.wan2.enabled=0")

        # Guard 4: flow_offload_user_disabled=1
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.flow_offload_user_disabled=1")
        self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 0')
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.sb.uci_set("equipe_perf.settings.flow_offload_user_disabled=0")

        # All blockers cleared -> offload restored!
        self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/network.sh"; _ark_nat64_sync_offload 0')
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

        # P2-4c: Pre-existing masq6='1' preserved across nptv6 (single-WAN) and non-nptv6 modes
        self.sb.uci_set("network.wan2.disabled=1")
        self.sb.uci_set("firewall.@zone[0].masq6=1")
        self.assertEqual(self.sb.run_control("ipv6-mode-set", "selective").returncode, 0)
        self.assertEqual(self.sb.uci_get("firewall.@zone[0].masq6"), "1", "clean_nptv6_firewall wiped user masq6 without nptv6!")
        self.assertEqual(self.sb.run_control("ipv6-mode-set", "nptv6").returncode, 0)
        self.assertIsNone(self.sb.uci_get("firewall.@zone[0].masq6"))
        self.assertEqual(self.sb.run_control("ipv6-mode-set", "dual_stack").returncode, 0)
        self.assertEqual(self.sb.uci_get("firewall.@zone[0].masq6"), "1", "clean_nptv6_firewall failed to restore pre-existing masq6!")

    def test_06_p1_5_p1_7_hw_tune_dsa_wan_port_excluded_from_egress_wash_and_ft_and_aql_reset(self):
        """P1-5 & P1-7: DSA lan4 converted to WAN must never enter LAN flowtable or ark_egress_wash; wifi6_accel=0 resets kernel AQL defaults."""
        (self.root / "sys/module/nf_flow_table/parameters").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/module/nf_flow_table/parameters/sqm_compat").write_text("0\n", encoding="utf-8")
        (self.root / "sys/module/ifb/parameters").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/module/ifb/parameters/nf_ingress").write_text("0\n", encoding="utf-8")

        lan1 = self.root / "sys/class/net/lan1"
        lan1.mkdir(parents=True, exist_ok=True)
        os.symlink(str(self.root / "sys/class/net/br-lan"), str(lan1 / "master"))
        brif = self.root / "sys/class/net/br-lan/brif"
        brif.mkdir(parents=True, exist_ok=True)
        (brif / "lan1").touch()

        # lan4 is DSA port converted to primary PPPoE WAN (no master symlink!)
        self.sb.uci_set("network.wan.device=lan4")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan2.disabled=1")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")

        r_ft = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/qos-resources.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_ft.returncode, 0, r_ft.stderr)

        ft_nft = (self.root / "tmp/ark-hybrid-offload.nft").read_text(encoding="utf-8")
        wash_nft = (self.root / "tmp/ark-egress-wash.nft").read_text(encoding="utf-8")
        self.assertIn('"lan1"', ft_nft)
        self.assertIn('"lan1"', wash_nft)
        self.assertNotIn('"lan4"', ft_nft, "WAN DSA port lan4 must NOT enter LAN flowtable!")
        self.assertNotIn('"lan4"', wash_nft, "WAN DSA port lan4 must NOT receive ark_egress_wash!")

        # P1-7: wifi6_accel=0 restores kernel AQL defaults (24000 / 0..3 5000 12000)
        phy0 = self.root / "sys/kernel/debug/ieee80211/phy0"
        phy0.mkdir(parents=True, exist_ok=True)
        (phy0 / "aql_threshold").write_text("3000\n", encoding="utf-8")
        (phy0 / "aql_txq_limit").write_text("3 1000 2000\n", encoding="utf-8")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=0")

        r_aql = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_wifi_aql sqm')
        self.assertEqual(r_aql.returncode, 0, r_aql.stderr)
        self.assertEqual((phy0 / "aql_threshold").read_text(encoding="utf-8").strip(), "24000")
        self.assertEqual((phy0 / "aql_txq_limit").read_text(encoding="utf-8").strip(), "3 5000 12000")

    def test_07_p1_6_sqm_memlimit_order_sfo_audit_default_and_guest_0_0_gro(self):
        """P1-6: ark_promote_cake_mq runs before ark_sqm_sync_memory_limits; rx_dim_max_us invalidates cache; hybrid_flow_offload auto default; Guest 0/0 keeps enabled=0 & gro on."""
        # (a) rx_dim_max_us invalidates ark-hw-cache.json
        mtk_params = self.root / "sys/module/mtk_eth/parameters"
        mtk_params.mkdir(parents=True, exist_ok=True)
        (mtk_params / "rx_dim_max_us").write_text("40\n", encoding="utf-8")
        hw_cache = self.root / "tmp/ark-hw-cache.json"
        hw_cache.write_text("{}\n", encoding="utf-8")
        r_dim = self.sb.run_sh('. "$ARK_LIB_DIR/qos-resources.sh"; ark_kernel_mtk_sysfs_sync')
        self.assertEqual(r_dim.returncode, 0, r_dim.stderr)
        self.assertEqual((mtk_params / "rx_dim_max_us").read_text(encoding="utf-8").strip(), "0")
        self.assertFalse(hw_cache.exists(), "rx_dim_max_us update must set changed=1 and purge ark-hw-cache.json!")

        # (b) ark_kernel_accel auto -> off promotes/demotes cake_mq BEFORE syncing memlimit & checks ARK_KCAP_CAKE_MQ_SAFE
        (self.root / "proc/meminfo").parent.mkdir(parents=True, exist_ok=True)
        (self.root / "proc/meminfo").write_text("MemTotal:        1010036 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text("".join(f"processor\t: {i}\n" for i in range(4)), encoding="utf-8")
        (self.root / "proc/sys/kernel").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/sys/kernel/osrelease").write_text("6.12.112\n", encoding="utf-8")
        (self.root / "sys/module/sch_cake_mq").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/module/nf_flow_table/parameters").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/module/nf_flow_table/parameters/sqm_compat").write_text("1\n", encoding="utf-8")
        (self.root / "sys/module/ifb/parameters").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/module/ifb/parameters/nf_ingress").write_text("1\n", encoding="utf-8")
        (self.root / "sys/kernel").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/kernel/ark_caps").write_text("cake_mq_701_03=1\nsfo_post_ifb=1\n", encoding="utf-8")
        for q in range(4):
            (self.root / f"sys/class/net/ifb4pppoe-wan/queues/tx-{q}").mkdir(parents=True, exist_ok=True)
        (self.root / "tmp/ark_sqm_cake_mq.state").write_text("ifb4pppoe-wan\n", encoding="utf-8")

        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.ark_engine=cake")
        self.sb.uci_set("sqm.wan1.qdisc=cake")
        self.sb.uci_set("sqm.wan1.script=piece_of_cake.qos")
        self.sb.uci_set("sqm.wan1.download=800000")
        self.sb.uci_set("sqm.wan1.upload=400000")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat memlimit 26214K")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=besteffort nat ingress memlimit 26214K")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")

        # Clean-slate hybrid_flow_offload audit on ark2 custom kernel -> "auto"
        r_aud = self.sb.run_control("sqm-status")
        self.assertEqual(r_aud.returncode, 0, r_aud.stderr)
        aud = json.loads(r_aud.stdout)
        self.assertEqual(aud["hybrid_flow_offload"], "auto")

        # Now toggle ark_kernel_accel=off: must wipe ark_sqm_cake_mq.state FIRST and recalculate memlimit 64M (2 units, ignoring leftover tx-1)
        r_off = self.sb.run_control("sqm-save-v2", "ark_kernel_accel=off")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertIn("memlimit 64M", self.sb.uci_get("sqm.wan1.eqdisc_opts") or "")
        self.assertIn("memlimit 64M", self.sb.uci_get("sqm.wan1.iqdisc_opts") or "")

        # (c) Guest QoS 0/0 in sqm-save-v2 keeps qos_equipe.guest.enabled='0' and restores gro on
        eth_log = self.root / "tmp/ethtool_guest.log"
        _write_exec(self.sb.bin_dir and Path(self.sb.bin_dir) / "ethtool", f'#!/bin/sh\necho "$*" >> "{eth_log}"\nexit 0\n')
        _write_exec(Path(self.sb.bin_dir) / "tc", "#!/bin/sh\nexit 0\n")
        (self.root / "sys/class/net/br-guest").mkdir(parents=True, exist_ok=True)

        r_sq = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|720000|360000|ethernet|44|diffserv4 nat|besteffort nat ingress",
            "guest_download=0",
            "guest_upload=0",
        )
        self.assertEqual(r_sq.returncode, 0, r_sq.stderr)
        self.assertEqual(self.sb.uci_get("qos_equipe.guest.enabled"), "0")

        r_gtc = self.sb.run_sh(
            'ARK_SQM_TEST_TC=1; export ARK_SQM_TEST_TC; . "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; '
            'guest_l3_device() { echo br-guest; }; apply_guest_tc_limit; ark_sync_lan_selective_offload'
        )
        self.assertEqual(r_gtc.returncode, 0, r_gtc.stderr)
        eth_out = eth_log.read_text(encoding="utf-8")
        self.assertIn("-K br-guest gro on", eth_out)
        self.assertNotIn("-K br-guest gro off", eth_out)

    def test_08_p1_7_wifi6_toggle_ootb_per_ac_wifi_save_he20_edca_and_roaming_toggle(self):
        """P1-7: wifi-wifi6-toggle per-AC/beamformer/ootb restore, wifi-save HE20 MU-EDCA sync, and wifi-roaming-toggle saved_* + LAN AP scope."""
        (self.root / "tmp/ark-iw-info.cache").write_text("HE Iftypes:\n\t\t * AP\n", encoding="utf-8")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.radio1.tx_burst=2.0")
        self.sb.uci_set("wireless.radio1.he_su_beamformer=1")
        self.sb.uci_set("wireless.radio1.he_bss_color_enabled=1")
        self.sb.uci_set("wireless.radio1.he_mu_edca_ac_be_timer=5")
        self.sb.uci_set("wireless.radio1.he_mu_edca_ac_bk_timer=7")
        self.sb.uci_set("wireless.radio1.he_mu_edca_ac_vi_timer=3")
        self.sb.uci_set("wireless.radio1.he_mu_edca_ac_vo_timer=2")

        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.ssid=ARK")
        self.sb.uci_set("wireless.default_radio0.encryption=psk2")
        self.sb.uci_set("wireless.default_radio0.key=arkrouter0100")

        # (a) Per-AC + beamformer + bss_color snapshot & restore
        self.assertEqual(self.sb.run_control("wifi-wifi6-toggle", "1").returncode, 0)
        for ac in ("be", "bk", "vi", "vo"):
            self.assertEqual(self.sb.uci_get(f"wireless.radio1.he_mu_edca_ac_{ac}_timer"), "1")
        self.assertEqual(self.sb.run_control("wifi-wifi6-toggle", "0").returncode, 0)
        self.assertEqual(self.sb.uci_get("wireless.radio1.tx_burst"), "2.0")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_su_beamformer"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_bss_color_enabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_be_timer"), "5")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_bk_timer"), "7")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_vi_timer"), "3")
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_vo_timer"), "2")

        # OOTB boot state (tx_burst=0 and he_mu_edca_*=1 applied at boot without saved_*)
        self.sb.uci_set("wireless.radio1.tx_burst=0")
        for ac in ("be", "bk", "vi", "vo"):
            self.sb.uci_set(f"wireless.radio1.he_mu_edca_ac_{ac}_timer=1")
        self.assertEqual(self.sb.run_control("wifi-wifi6-toggle", "0").returncode, 0)
        self.assertIsNone(self.sb.uci_get("wireless.radio1.tx_burst"))
        for ac in ("be", "bk", "vi", "vo"):
            self.assertIsNone(self.sb.uci_get(f"wireless.radio1.he_mu_edca_ac_{ac}_timer"))

        # (b) wifi-settings / wifi-save with wifi6_accel=1 and 2.4 GHz radio0 in HE20 syncs he_mu_edca_ac_{be,bk,vi,vo}_timer=1
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=1")
        r_ws = self.sb.run_control("wifi-settings", "main", "ssid=ARK_Fibra", "password=arkrouter0100", "encryption=psk2")
        self.assertEqual(r_ws.returncode, 0, r_ws.stderr)
        for ac in ("be", "bk", "vi", "vo"):
            self.assertEqual(
                self.sb.uci_get(f"wireless.radio0.he_mu_edca_ac_{ac}_timer"),
                "1",
                f"wifi-settings failed to sync radio0 HE20 he_mu_edca_ac_{ac}_timer=1!",
            )
            self.sb.run_sh(f"uci -q delete wireless.radio0.he_mu_edca_ac_{ac}_timer; uci commit wireless")
        r_ws2 = self.sb.run_control("wifi-save", "main", "ssid=ARK_Fibra", "password=arkrouter0100", "encryption=psk2")
        self.assertEqual(r_ws2.returncode, 0, r_ws2.stderr)
        for ac in ("be", "bk", "vi", "vo"):
            self.assertEqual(
                self.sb.uci_get(f"wireless.radio0.he_mu_edca_ac_{ac}_timer"),
                "1",
                f"wifi-save failed to sync radio0 HE20 he_mu_edca_ac_{ac}_timer=1!",
            )

        # (c) wifi-roaming-toggle saves/restores max_inactivity, disassoc_low_ack, skip_inactivity_poll and leaves non-LAN/mesh untouched
        self.sb.uci_set("wireless.default_radio0.max_inactivity=300")
        self.sb.uci_set("wireless.default_radio0.disassoc_low_ack=1")
        self.sb.uci_set("wireless.default_radio0.skip_inactivity_poll=1")
        self.sb.uci_set("wireless.mesh0=wifi-iface")
        self.sb.uci_set("wireless.mesh0.device=radio1")
        self.sb.uci_set("wireless.mesh0.network=lan")
        self.sb.uci_set("wireless.mesh0.mode=mesh")
        self.sb.uci_set("wireless.mesh0.ieee80211k=1")
        self.sb.uci_set("wireless.iot_ap=wifi-iface")
        self.sb.uci_set("wireless.iot_ap.device=radio0")
        self.sb.uci_set("wireless.iot_ap.network=iot")
        self.sb.uci_set("wireless.iot_ap.mode=ap")
        self.sb.uci_set("wireless.iot_ap.ieee80211k=1")

        self.assertEqual(self.sb.run_control("wifi-roaming-toggle", "1").returncode, 0)
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disassoc_low_ack"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.skip_inactivity_poll"), "0")
        self.assertNotEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "300")

        self.assertEqual(self.sb.run_control("wifi-roaming-toggle", "0").returncode, 0)
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "300")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disassoc_low_ack"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.skip_inactivity_poll"), "1")
        self.assertEqual(self.sb.uci_get("wireless.mesh0.ieee80211k"), "1", "Mesh VAP ieee80211k must not be deleted!")
        self.assertEqual(self.sb.uci_get("wireless.iot_ap.ieee80211k"), "1", "Non-LAN VAP ieee80211k must not be deleted!")


if __name__ == "__main__":
    unittest.main()
