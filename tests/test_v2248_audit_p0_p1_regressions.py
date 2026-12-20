#!/usr/bin/env python3
"""
ARK Router — Targeted Regression Suite for Verified Audit Fixes (v2.2.48 / #338-#342).

Covers:
- V-P0-1:  einat.sh scopes srcnat (oifname) and forward (iifname) drop-ins to einat WAN devices.
- V-P0-2:  nat_fullcone_set disables offload BEFORE einat apply, rolls back on failure, and clears einat before restore.
- V-P0-3:  ark_can_restore_fw4_offload + sync_sqm_flow_offload guard against mwan3>=2, einat, ipv6_only, dev_limits, Speedify & user_disabled.
- V-P0-4:  einat activation blocked under Double NAT (private RFC1918 WAN) unless ARK_EINAT_ALLOW_DOUBLE_NAT=1.
- V-P0-5:  ark_sync_hybrid_flow_offload checks live nft flowtable devices before cmp -s short-circuit; 98-ark-hardware-tune clears cache on ifdown.
- V-P0-6:  ark_qos_egress_mq_eligible enforces ARK_KCAP_CAKE_MQ_SAFE=1 (honoring ark_kernel_accel=off) and denies bcmgenet*.
- V-P0-8:  wifi-channels/width/txpower persist manual RRM/TPC modes; wifi-country preserves valid manual channels.
- V-P0-9:  roaming.sh writes sentinel __ark_usteer_none__ instead of deleting usteer.ssid_list when exp_ssids is empty; excludes guest & solo isolate=1.
- V-P0-10: HUB mode with disabled radios preserves wifi off in doctor --fix and skips usteer.
- V-P1-1:  ark_einat_configured vs ark_einat_running; doctor FAIL when dead and --fix removes drop-ins if restart fails.
- V-P1-6:  ark_hw_compute_rps_target on 2-core returns 3 (CPU0+1) when ifb4<iface>/queues/tx-1 exists, else 1.
- V-P1-10: starlink.sh emits separate iifname "wg*" and iifname "zt*" rules instead of wildcards inside nft anonymous sets.
- V-P1-11: einat.sh carves miniupnpd.leases + amneziawg listen_port, fails closed when <1024 free ports, and gates hairpin_if.
- V-P1-15: ark-rrmd-11k.uc narrows Apple rsni===0 quirk to rc 166..241 and rejects IEEE rc>220 & out-of-range dBm.
- V-P1-20: Compact-overlay threshold raised to 8192 KB across doctor.sh, ark-clock-preserver & equipe-traffic-history.
- V-P1-22: doctor.sh decouples Dual-DoH check from QoS elif so both run when SQM + Dual-DoH are active.
"""

import json
import os
import subprocess
import sys
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
REPO = TESTS_DIR.parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from test_harness import RouterSandbox  # noqa: E402


def _write_exec(path: Path, body: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


class TestV2248AuditP0P1Regressions(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        # Provide minimal mock einat binary + BTF + ark_caps when needed
        for cmd in ("sleep", "wifi"):
            _write_exec(Path(self.sb.bin_dir) / cmd, "#!/bin/sh\nexit 0\n")

    def tearDown(self):
        self.sb.cleanup()

    def _enable_mock_einat_env(self, wan_ip: str = "203.0.113.10"):
        _write_exec(self.root / "usr/bin/einat", "#!/bin/sh\nexit 0\n")
        _write_exec(
            self.root / "etc/init.d/ark-einat",
            "#!/bin/sh\necho \"$1\" >> \"$ARK_ROOT/tmp/ark-einat-init.log\"\nexit 0\n",
        )
        btf_dir = self.root / "sys/kernel/btf"
        btf_dir.mkdir(parents=True, exist_ok=True)
        (btf_dir / "vmlinux").write_bytes(b"BTF\x00")
        (self.root / "sys/kernel/ark_caps").write_text("ark_rev=3\nbtf=1\n", encoding="utf-8")
        # Mock ubus/ip returning deterministic WAN IPv4
        _write_exec(
            Path(self.sb.bin_dir) / "ip",
            f"#!/bin/sh\n"
            f"if [ \"$1\" = \"-4\" ] && [ \"$2\" = \"addr\" ]; then\n"
            f"  echo \"2: eth1    inet {wan_ip}/24 brd 203.0.113.255 scope global eth1\"\n"
            f"  exit 0\n"
            f"fi\n"
            f"if [ \"$1\" = \"-4\" ] && [ \"$2\" = \"route\" ]; then\n"
            f"  echo \"default via 203.0.113.1 dev eth1\"\n"
            f"  exit 0\n"
            f"fi\n"
            f"exit 0\n",
        )
        _write_exec(
            Path(self.sb.bin_dir) / "ubus",
            f"#!/bin/sh\n"
            f"if [ \"$1\" = \"call\" ] && [ \"$2\" = \"network.interface.wan\" ] && [ \"$3\" = \"status\" ]; then\n"
            f"  printf '{{\"up\":true,\"l3_device\":\"eth1\",\"device\":\"eth1\",\"ipv4-address\":[{{\"address\":\"{wan_ip}\",\"mask\":24}}]}}\\n'\n"
            f"  exit 0\n"
            f"fi\n"
            f"printf '{{}}\\n'\n"
            f"exit 0\n",
        )

    # ------------------------------------------------------------------
    # V-P0-1 + V-P1-11: einat.sh scoped oifname/iifname, UPnP/AmneziaWG carving,
    # <1024 free port fail-closed, and opt-in hairpin_if
    # ------------------------------------------------------------------
    def test_01_v_p0_1_and_v_p1_11_einat_dropins_carving_fail_closed_and_hairpin(self):
        self._enable_mock_einat_env("203.0.113.10")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        # AmneziaWG listen_port + UPnP lease file
        self.sb.uci_set("network.awg0=interface")
        self.sb.uci_set("network.awg0.proto=amneziawg")
        self.sb.uci_set("network.awg0.listen_port=51825")
        lease_file = self.root / "var/run/miniupnpd.leases"
        lease_file.parent.mkdir(parents=True, exist_ok=True)
        lease_file.write_text("UDP:30740:192.168.73.50:30740:1999999999:Console\n", encoding="utf-8")
        self.sb.uci_set("upnpd.config=upnpd")
        self.sb.uci_set("upnpd.config.upnp_lease_file=/var/run/miniupnpd.leases")

        toml_path = self.root / "tmp/ark-einat.toml"
        r_hyb = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/einat.sh"\n'
            f'ark_einat_write_toml 1 "{toml_path}"\n'
            'ark_einat_write_fw4_dropins 1\n'
        )
        self.assertEqual(r_hyb.returncode, 0, r_hyb.stderr)
        toml_txt = toml_path.read_text(encoding="utf-8")
        # Carves 30740 and 51825 from udp_ranges; hairpin_if omitted by default
        self.assertNotIn("30740", toml_txt)
        self.assertNotIn("51825", toml_txt)
        self.assertNotIn("hairpin_if", toml_txt)

        # V-P0-1: Both srcnat and forward drop-ins MUST be scoped to oifname/iifname { "pppoe-wan" }
        srcnat_files = list((self.root / "usr/share/nftables.d/chain-pre").glob("srcnat_*/10-ark-einat.nft"))
        fwd_files = list((self.root / "usr/share/nftables.d/chain-pre").glob("forward_*/10-ark-einat.nft"))
        self.assertTrue(srcnat_files and fwd_files, "Missing einat fw4 drop-ins")
        srcnat_txt = srcnat_files[0].read_text(encoding="utf-8")
        fwd_txt = fwd_files[0].read_text(encoding="utf-8")
        self.assertIn('oifname { "pppoe-wan" }', srcnat_txt)
        self.assertIn('iifname { "pppoe-wan" }', fwd_txt)

        # Full mode (2) + opt-in hairpin_if
        self.sb.uci_set("equipe_dashboard.nat=nat")
        self.sb.uci_set("equipe_dashboard.nat.einat_hairpin=1")
        r_full = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/einat.sh"\n'
            f'ark_einat_write_toml 2 "{toml_path}"\n'
            'ark_einat_write_fw4_dropins 2\n'
        )
        self.assertEqual(r_full.returncode, 0, r_full.stderr)
        self.assertIn("hairpin_if", toml_path.read_text(encoding="utf-8"))
        self.assertIn('oifname { "pppoe-wan" }', srcnat_files[0].read_text(encoding="utf-8"))
        self.assertIn('iifname { "pppoe-wan" }', fwd_files[0].read_text(encoding="utf-8"))

        # V-P1-11: Fail closed when < 1024 free UDP ports remain
        r_exhaust = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/einat.sh"\n'
            'ark_einat_compute_ranges "10000-65000" 10000 65535\n'
        )
        self.assertNotEqual(r_exhaust.returncode, 0, "V-P1-11: must fail closed when <1024 free ports remain")

    # ------------------------------------------------------------------
    # V-P0-2 + V-P0-4: Double NAT block & offload order / rollback in nat_fullcone_set
    # ------------------------------------------------------------------
    def test_02_v_p0_2_and_v_p0_4_double_nat_block_and_nat_fullcone_ordering(self):
        # Double NAT (private RFC1918 WAN) -> MUST block without touching flow_offloading
        self._enable_mock_einat_env("192.168.18.2")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")

        r_blk = self.sb.run_control("nat-fullcone-set", "1")
        self.assertNotEqual(r_blk.returncode, 0, "V-P0-4: must reject einat under Double NAT")
        self.assertIn("Double NAT", r_blk.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1", "V-P0-4: offload must stay untouched on Double NAT reject")

        # Explicit override ARK_EINAT_ALLOW_DOUBLE_NAT=1 -> succeeds and turns offload OFF before einat
        ctrl = REPO / "root/usr/sbin/equipe-dashboard-control"
        r_ov = self.sb.run_sh(f'ARK_EINAT_ALLOW_DOUBLE_NAT=1 "{ctrl}" nat-fullcone-set 1')
        self.assertEqual(r_ov.returncode, 0, r_ov.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_enabled"), "1")

        # V-P0-2: Disabling clears einat_enabled=0 BEFORE restoring offload so single-WAN restore succeeds
        r_off = self.sb.run_control("nat-fullcone-set", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_enabled"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

        # V-P0-2: Failure in ark_einat_apply rolls back flow_offloading snapshot
        self._enable_mock_einat_env("203.0.113.10")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        r_rb = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/system.sh"\n'
            'ark_einat_apply() { return 42; }\n'
            '( nat_fullcone_set 1 )\n'
            'rc=$?; echo "RC=$rc"\n'
        )
        self.assertIn("RC=42", r_rb.stdout)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1", "V-P0-2: offload must roll back when einat apply fails")

    # ------------------------------------------------------------------
    # V-P0-3: ark_can_restore_fw4_offload + sync_sqm_flow_offload unified guard
    # ------------------------------------------------------------------
    def test_03_v_p0_3_unified_offload_restore_guard(self):
        _write_exec(self.root / "etc/init.d/firewall", "#!/bin/sh\nexit 0\n")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        self.sb.uci_set("sqm.ark_offload_snapshot=state")
        self.sb.uci_set("sqm.ark_offload_snapshot.ready=1")
        self.sb.uci_set("sqm.ark_offload_snapshot.enabled=0")
        self.sb.uci_set("sqm.ark_offload_snapshot.saved_flow_offloading=1")
        self.sb.uci_set("sqm.ark_offload_snapshot.saved_flow_offloading_hw=0")
        self.sb.uci_set("sqm.ark_offload_snapshot.saved_ecm_ipv4=__unset__")
        self.sb.uci_set("sqm.ark_offload_snapshot.saved_ecm_ipv6=__unset__")

        # Conflict 1: einat_enabled=1 MUST block restore & preserve snapshot
        self.sb.uci_set("equipe_dashboard.nat=nat")
        self.sb.uci_set("equipe_dashboard.nat.einat_enabled=1")
        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_flow_offloading"), "1")
        self.sb.uci_set("equipe_dashboard.nat.einat_enabled=0")

        # Conflict 2: mwan3 >= 2 active WANs MUST block restore
        self.sb.uci_set("mwan3.wan2.enabled=1")
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_can_restore_fw4_offload')
        self.assertNotEqual(r2.returncode, 0)
        self.sb.uci_set("mwan3.wan2.enabled=0")

        # Conflict 3: ipv6_only & user_disabled MUST block restore
        self.sb.uci_set("equipe_dashboard.ipv6=settings")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=ipv6_only")
        r3 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_can_restore_fw4_offload')
        self.assertNotEqual(r3.returncode, 0)
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual")

        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.flow_offload_user_disabled=1")
        r4 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_can_restore_fw4_offload')
        self.assertNotEqual(r4.returncode, 0)
        self.sb.uci_set("equipe_perf.settings.flow_offload_user_disabled=0")

        # Clear of all conflicts -> sync_sqm_flow_offload restores flow_offloading=1
        r_ok = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload')
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

    # ------------------------------------------------------------------
    # V-P0-5: ark_sync_hybrid_flow_offload verifies live flowtable devices + hotplug ifdown
    # ------------------------------------------------------------------
    def test_04_v_p0_5_hybrid_flowtable_live_device_check_and_ifdown_cleanup(self):
        # Verify 98-ark-hardware-tune removes /tmp/ark-hybrid-offload.nft on PPPoE/WAN ifdown
        cache_f = self.root / "tmp/ark-hybrid-offload.nft"
        cache_f.parent.mkdir(parents=True, exist_ok=True)
        cache_f.write_text("# cached nft\n", encoding="utf-8")
        hp = REPO / "root/etc/hotplug.d/iface/98-ark-hardware-tune"
        r_hp = self.sb.run_sh(f'ACTION=ifdown INTERFACE=wan DEVICE=pppoe-wan sh "{hp}"')
        self.assertEqual(r_hp.returncode, 0, r_hp.stderr)
        self.assertFalse(cache_f.exists(), "V-P0-5: ifdown must remove stale /tmp/ark-hybrid-offload.nft")

        # Verify ark_sync_hybrid_flow_offload inspects live flowtable members before cmp -s short-circuit
        hw_src = (REPO / "root/usr/lib/ark/hw-tune.sh").read_text(encoding="utf-8")
        self.assertIn("nft list flowtable inet ark_hybrid_ft ark_ft", hw_src)
        self.assertIn("nft list table netdev ark_egress_wash", hw_src)

    # ------------------------------------------------------------------
    # V-P0-6 + V-P1-6: cake_mq eligibility (ARK_KCAP_CAKE_MQ_SAFE + bcmgenet*) & 2-core RPS 0x3
    # ------------------------------------------------------------------
    def test_05_v_p0_6_and_v_p1_6_cake_mq_eligibility_and_dualcore_rps(self):
        # Setup eth1 with 2 TX queues and bcmgenet driver
        q_dir = self.root / "sys/class/net/eth1/queues"
        (q_dir / "tx-0").mkdir(parents=True, exist_ok=True)
        (q_dir / "tx-1").mkdir(parents=True, exist_ok=True)
        dev_dir = self.root / "sys/class/net/eth1/device"
        dev_dir.mkdir(parents=True, exist_ok=True)
        drv_link = dev_dir / "driver"
        os.symlink("/sys/bus/platform/drivers/bcmgenet", drv_link)
        (self.root / "sys/kernel").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/kernel/ark_caps").write_text("ark_rev=3\ncake_mq_safe=1\n", encoding="utf-8")

        # V-P0-6a: bcmgenet MUST be denied even when cake_mq_safe=1
        r_bcm = self.sb.run_sh('. "$ARK_LIB_DIR/qos-resources.sh"; ark_qos_egress_mq_eligible eth1')
        self.assertNotEqual(r_bcm.returncode, 0, "V-P0-6: bcmgenet must be denied for egress cake_mq")

        # V-P0-6b: Generic NIC (igc) allowed when cake_mq_safe=1 & accel=auto, denied when ark_kernel_accel=off
        drv_link.unlink()
        os.symlink("/sys/bus/pci/drivers/igc", drv_link)
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.ark_kernel_accel=auto")
        r_igc_on = self.sb.run_sh('. "$ARK_LIB_DIR/qos-resources.sh"; ark_qos_egress_mq_eligible eth1')
        self.assertEqual(r_igc_on.returncode, 0, r_igc_on.stderr)

        self.sb.uci_set("equipe_perf.settings.ark_kernel_accel=off")
        r_igc_off = self.sb.run_sh('. "$ARK_LIB_DIR/qos-resources.sh"; ark_qos_egress_mq_eligible eth1')
        self.assertNotEqual(r_igc_off.returncode, 0, "V-P0-6: ark_kernel_accel=off must block cake_mq egress")

        # V-P1-6: 2-core RPS for pppoe-wan is 1 without ifb4pppoe-wan/queues/tx-1, and 3 when tx-1 exists
        r_rps1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target pppoe-wan 2 1')
        self.assertEqual(r_rps1.stdout.strip(), "1")
        (self.root / "sys/class/net/ifb4pppoe-wan/queues/tx-1").mkdir(parents=True, exist_ok=True)
        r_rps3 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target pppoe-wan 2 1')
        self.assertEqual(r_rps3.stdout.strip(), "3", "V-P1-6: 2-core multi-queue IFB must spread RPS across CPU0+1 (3)")

    # ------------------------------------------------------------------
    # V-P0-8: Manual Wi-Fi channels/width/txpower persist RRM/TPC manual modes
    # ------------------------------------------------------------------
    def test_06_v_p0_8_wifi_manual_modes_preserved(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.channel=6")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.channel=44")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("equipe_dashboard.rrm=rrm")
        self.sb.uci_set("equipe_dashboard.rrm.channel_mode=auto")
        self.sb.uci_set("equipe_dashboard.rrm.tpc_mode=auto")

        r_ch = self.sb.run_control("channels", "fixed", "11", "44")
        self.assertEqual(r_ch.returncode, 0, r_ch.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.channel_mode"), "manual")

        self.sb.uci_set("equipe_dashboard.rrm.channel_mode=auto")
        r_w = self.sb.run_control("wifi-width", "20", "80")
        self.assertEqual(r_w.returncode, 0, r_w.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.channel_mode"), "manual")

        r_tx = self.sb.run_control("wifi-txpower", "15", "22")
        self.assertEqual(r_tx.returncode, 0, r_tx.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.tpc_mode"), "manual")

        # country preserves valid manual channels (11 / 44) in BR
        r_cc = self.sb.run_control("country", "BR")
        self.assertEqual(r_cc.returncode, 0, r_cc.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.channel"), "11")
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "44")

    # ------------------------------------------------------------------
    # V-P0-9: roaming.sh sentinel __ark_usteer_none__ on empty exp_ssids
    # ------------------------------------------------------------------
    def test_07_v_p0_9_usteer_empty_exp_ssids_sentinel_and_guest_isolation(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.disabled=0")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.disabled=0")
        # Only a single-band isolated IoT SSID + Guest SSID -> exp_ssids is empty in Solo (local_mode=1)
        self.sb.uci_set("wireless.iot_2g=wifi-iface")
        self.sb.uci_set("wireless.iot_2g.device=radio0")
        self.sb.uci_set("wireless.iot_2g.network=lan")
        self.sb.uci_set("wireless.iot_2g.mode=ap")
        self.sb.uci_set("wireless.iot_2g.ssid=MyIoT")
        self.sb.uci_set("wireless.iot_2g.isolate=1")
        self.sb.uci_set("wireless.guest_5g=wifi-iface")
        self.sb.uci_set("wireless.guest_5g.device=radio1")
        self.sb.uci_set("wireless.guest_5g.network=guest")
        self.sb.uci_set("wireless.guest_5g.mode=ap")
        self.sb.uci_set("wireless.guest_5g.ssid=Casa_Guest")
        self.sb.uci_set("usteer.@usteer[0]=usteer")
        self.sb.uci_set("usteer.@usteer[0].local_mode=1")

        r = self.sb.run_sh('. "$ARK_LIB_DIR/roaming.sh"; ark_usteer_sync_ssids 1')
        self.assertEqual(r.returncode, 0, r.stderr)
        ssid_list = self.sb.uci_get("usteer.@usteer[0].ssid_list") or ""
        self.assertIn("__ark_usteer_none__", ssid_list, "V-P0-9: empty exp_ssids must set sentinel instead of deleting ssid_list")
        self.assertNotIn("Casa_Guest", ssid_list)
        self.assertNotIn("MyIoT", ssid_list)

    # ------------------------------------------------------------------
    # V-P0-10: HUB mode with disabled radios stays OFF in doctor --fix
    # ------------------------------------------------------------------
    def test_08_v_p0_10_hub_mode_wifi_off_preserved_in_doctor(self):
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=hub")
        self.sb.uci_set("equipe_dashboard.main.wifi_user_disabled=1")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.disabled=1")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.disabled=1")

        r_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        checks = json.loads(r_fix.stdout)["checks"]
        rad = [c for c in checks if c["name"] == "Blindagem de Radios Wi-Fi"][0]
        self.assertEqual(rad["status"], "OK")
        self.assertIn("preservado", rad["message"])
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.disabled"), "1")
        ust = [c for c in checks if c["name"] == "Band Steering (usteer)"]
        if ust:
            self.assertEqual(ust[0]["status"], "OK")
            self.assertIn("dispensado", ust[0]["message"])

    # ------------------------------------------------------------------
    # V-P1-1: Dead einat daemon detected as FAIL in doctor and drop-ins cleaned on --fix failure
    # ------------------------------------------------------------------
    def test_09_v_p1_1_doctor_detects_dead_einat_and_cleans_dropins(self):
        self._enable_mock_einat_env("203.0.113.10")
        self.sb.uci_set("equipe_dashboard.nat=nat")
        self.sb.uci_set("equipe_dashboard.nat.einat_enabled=1")
        # Mark einat dead in sandbox
        dead_marker = self.root / "tmp/ark-einat.dead"
        dead_marker.parent.mkdir(parents=True, exist_ok=True)
        dead_marker.write_text("1\n", encoding="utf-8")
        # Create drop-ins that would blackhole IPv4 if einat stays dead
        src_drop = self.root / "usr/share/nftables.d/chain-pre/srcnat_wan/10-ark-einat.nft"
        fwd_drop = self.root / "usr/share/nftables.d/chain-pre/forward_wan/10-ark-einat.nft"
        src_drop.parent.mkdir(parents=True, exist_ok=True)
        fwd_drop.parent.mkdir(parents=True, exist_ok=True)
        src_drop.write_text("accept\n", encoding="utf-8")
        fwd_drop.write_text("accept\n", encoding="utf-8")

        # Audit-only: MUST report FAIL (blackhole risk)
        r_aud = self.sb.run_control("doctor-run")
        self.assertEqual(r_aud.returncode, 0, r_aud.stderr)
        nat_chk = [c for c in json.loads(r_aud.stdout)["checks"] if c["name"] == "Topologia NAT & Full Cone"][0]
        self.assertEqual(nat_chk["status"], "FAIL")
        self.assertIn("blackhole", nat_chk["message"])

        # Auto-fix where restart fails (ark-einat.dead remains): MUST remove drop-ins to restore masquerade
        r_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        nat_fix = [c for c in json.loads(r_fix.stdout)["checks"] if c["name"] == "Topologia NAT & Full Cone"][0]
        self.assertEqual(nat_fix["status"], "FAIL")
        self.assertFalse(src_drop.exists(), "V-P1-1: dead einat --fix must remove srcnat drop-in")
        self.assertFalse(fwd_drop.exists(), "V-P1-1: dead einat --fix must remove forward drop-in")

    # ------------------------------------------------------------------
    # V-P1-10: starlink.sh avoids wildcards inside nft anonymous sets
    # ------------------------------------------------------------------
    def test_10_v_p1_10_starlink_nft_no_wildcards_in_sets(self):
        sl_src = (REPO / "root/usr/lib/ark/modules/starlink.sh").read_text(encoding="utf-8")
        self.assertNotIn('"br-lan", "wg*"', sl_src)
        self.assertNotIn('"wg*", "zt*"', sl_src)
        self.assertIn('iifname { \\"lo\\", \\"br-lan\\" }', sl_src)
        self.assertIn('iifname \\"wg*\\"', sl_src)
        self.assertIn('iifname \\"zt*\\"', sl_src)

    # ------------------------------------------------------------------
    # V-P1-15: ark-rrmd-11k.uc RCPI bounds & narrowed Apple rsni===0 quirk
    # ------------------------------------------------------------------
    def test_11_v_p1_15_11k_rcpi_hardening(self):
        from test_ark_rrmd_11k_e4 import _run_rrmd_cli

        sta = "aa:bb:cc:dd:ee:01"
        payload = {
            "now": 1000,
            "config": {"channel_mode": "manual", "tpc_mode": "manual", "roaming_profile": "residential", "beacon_11k_enabled": "1"},
            "nodes": [],
            "beacon_11k": {
                "reports": [
                    {"address": sta, "bssid": "11:22:33:44:55:01", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 196, "rsni": 0},  # Apple valid -> -60.0
                    {"address": sta, "bssid": "11:22:33:44:55:02", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 140, "rsni": 0},  # Outside 166..241 -> IEEE -40.0
                    {"address": sta, "bssid": "11:22:33:44:55:03", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 250, "rsni": 0},  # >241 & >220 -> rejected
                    {"address": sta, "bssid": "11:22:33:44:55:04", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 100, "rsni": 255},  # IEEE valid -> -60.0
                    {"address": sta, "bssid": "11:22:33:44:55:05", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 225, "rsni": 255},  # IEEE rc>220 -> rejected
                    {"address": sta, "bssid": "11:22:33:44:55:06", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 5, "rsni": 255},    # dBm<-105 -> rejected
                    {"address": sta, "bssid": "11:22:33:44:55:07", "op-class": 124, "channel": 149, "rep-mode": 0, "rcpi": 200, "rsni": 255},  # dBm>-15 -> rejected
                ]
            },
        }
        rc, res, err, _ = _run_rrmd_cli(["simulate"], payload)
        self.assertEqual(rc, 0, err)
        entries = {e["bssid"]: e for e in res["beacon_11k"]["entries"]}
        self.assertEqual(entries["11:22:33:44:55:01"]["rssi_dbm"], -60.0)
        self.assertEqual(entries["11:22:33:44:55:02"]["rssi_dbm"], -40.0)
        self.assertNotIn("11:22:33:44:55:03", entries, "V-P1-15: rc=250 rsni=0 must be rejected")
        self.assertEqual(entries["11:22:33:44:55:04"]["rssi_dbm"], -60.0)
        self.assertNotIn("11:22:33:44:55:05", entries, "V-P1-15: IEEE rc>220 must be rejected")
        self.assertNotIn("11:22:33:44:55:06", entries, "V-P1-15: dBm<-105 must be rejected")
        self.assertNotIn("11:22:33:44:55:07", entries, "V-P1-15: dBm>-15 must be rejected")

    # ------------------------------------------------------------------
    # V-P1-20 + V-P1-22: 8192 KB compact-overlay threshold & independent Dual-DoH check
    # ------------------------------------------------------------------
    def test_12_v_p1_20_and_v_p1_22_compact_overlay_8192_and_dual_doh_independent(self):
        # V-P1-20: 6144 KB total overlay (<= 8192 KB) skips /etc/ark-clock.epoch write
        _write_exec(
            Path(self.sb.bin_dir) / "df",
            "#!/bin/sh\necho 'Filesystem 1024-blocks Used Available Capacity Mounted on'\n"
            "echo '/dev/mtdblock5 6144 4000 2144 65% /overlay'\n",
        )
        clk = REPO / "root/etc/init.d/ark-clock-preserver"
        r_clk = self.sb.run_sh(
            f'sed "1d" "{clk}" > "$ARK_ROOT/tmp/clk.sh"\n'
            '. "$ARK_ROOT/tmp/clk.sh"\n'
            'save_clock\n'
        )
        self.assertEqual(r_clk.returncode, 0, r_clk.stderr)
        self.assertFalse((self.root / "etc/ark-clock.epoch").exists(), "V-P1-20: 6144 KB overlay <= 8192 KB must skip Flash epoch write")

        # V-P1-22: With BOTH SQM active AND Dual-DoH enabled, doctor MUST emit Dual-DoH check (not skipped by elif)
        _write_exec(self.root / "etc/init.d/https-dns-proxy", "#!/bin/sh\nexit 0\n")
        _write_exec(self.root / "usr/sbin/https-dns-proxy", "#!/bin/sh\nexit 0\n")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_doh_enabled=1")
        self.sb.uci_set("dhcp.@dnsmasq[0].server=1.1.1.1")
        r_doc = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        checks = json.loads(r_doc.stdout)["checks"]
        names = {c["name"] for c in checks}
        self.assertIn("Transporte Criptografado Dual-DoH", names, "V-P1-22: Dual-DoH check must run even when SQM is active")


if __name__ == "__main__":
    unittest.main()
