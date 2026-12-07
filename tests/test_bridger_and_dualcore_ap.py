#!/usr/bin/env python3
"""
ARK Router TDD Suite - Dual-Core AP IRQ Split & Native MediaTek Bridger Support
Validates:
  1. ark_hw_tune_irq_affinity on 2-core AP/Bridge (Eth->CPU0, Wi-Fi->CPU1),
     2-core Router with PPPoE/SQM (preserves CPU0 for PPPoE/CAKE),
     2-core wired-only AP (Eth0->CPU0, Eth1->CPU1), and 3-core split.
  2. ark_hw_bridger_ensure_uplink removing 'wan' from bridger.defaults.blacklist.
  3. ark_hw_collect_offload_telemetry bridger & AP WED fields.
  4. doctor.sh 'Blindagem AP: WED + Bridger' (WARN / OK / FIXED).
  5. ezsetup.sh features bridger installability across OpenWrt versions, silicon, and AP vs Router mode.
"""
import json
import os
import stat
import unittest
from test_harness import RouterSandbox


class TestBridgerAndDualCoreAp(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def _setup_irqs(self, lines):
        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "interrupts"), "w", encoding="utf-8") as f:
            f.write("           CPU0       CPU1\n")
            for line in lines:
                f.write(line + "\n")
        for line in lines:
            irq_num = line.strip().split(":")[0].strip()
            irq_dir = os.path.join(proc_dir, "irq", irq_num)
            os.makedirs(irq_dir, exist_ok=True)
            with open(os.path.join(irq_dir, "smp_affinity"), "w", encoding="utf-8") as f:
                f.write("3\n")

    def _read_affinity(self, irq_num):
        p = os.path.join(self.sb.temp_dir, "proc", "irq", str(irq_num), "smp_affinity")
        with open(p, "r", encoding="utf-8") as f:
            return f.read().strip()

    def _enable_wifi_ap(self):
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write(
                "config wifi-device 'radio1'\n"
                "\toption type 'mac80211'\n"
                "\toption band '5g'\n"
                "\toption disabled '0'\n"
                "config wifi-iface 'ap0'\n"
                "\toption device 'radio1'\n"
                "\toption network 'lan'\n"
                "\toption mode 'ap'\n"
                "\toption disabled '0'\n"
            )

    def _set_ap_mode(self):
        self.sb.uci_set("equipe_dashboard.main=dashboard")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("dhcp.lan.ignore=1")
        self.sb.uci_set("network.lan.gateway=192.168.73.1")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")

    def _set_wed_runtime(self, val="Y"):
        mod_dir = os.path.join(self.sb.temp_dir, "sys", "module", "mt7915e", "parameters")
        os.makedirs(mod_dir, exist_ok=True)
        with open(os.path.join(mod_dir, "wed_enable"), "w", encoding="utf-8") as f:
            f.write(val + "\n")
        mod_d = os.path.join(self.sb.temp_dir, "etc", "modules.d")
        os.makedirs(mod_d, exist_ok=True)
        with open(os.path.join(mod_d, "mt7915e"), "w", encoding="utf-8") as f:
            f.write(f"mt7915e wed_enable={val}\n")

    def _install_mock_bridger(self, running=True):
        usr_sbin = os.path.join(self.sb.temp_dir, "usr", "sbin")
        init_d = os.path.join(self.sb.temp_dir, "etc", "init.d")
        rc_d = os.path.join(self.sb.temp_dir, "etc", "rc.d")
        os.makedirs(usr_sbin, exist_ok=True)
        os.makedirs(init_d, exist_ok=True)
        os.makedirs(rc_d, exist_ok=True)
        br_bin = os.path.join(usr_sbin, "bridger")
        with open(br_bin, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(br_bin, 0o755)
        br_init = os.path.join(init_d, "bridger")
        with open(br_init, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(br_init, 0o755)
        if running:
            link = os.path.join(rc_d, "S19bridger")
            if not os.path.exists(link):
                os.symlink("../init.d/bridger", link)
            state_dir = os.path.join(self.sb.temp_dir, "state")
            os.makedirs(state_dir, exist_ok=True)
            with open(os.path.join(state_dir, "bridger_running"), "w", encoding="utf-8") as f:
                f.write("1\n")

    def test_01_dual_core_ap_splits_eth_cpu0_and_wifi_cpu1(self):
        """Dual-core em Modo AP (sem PPPoE e sem SQM) deve isolar Ethernet no CPU0 (1) e Wi-Fi no CPU1 (2)"""
        self._set_ap_mode()
        self._enable_wifi_ap()
        self.sb.uci_set("network.wan.proto=none")
        self._setup_irqs([
            " 76:  100  0  GICv3 229 Level  15100000.ethernet",
            " 77:  100  0  GICv3 230 Level  15100000.ethernet",
            " 83:  100  0  GICv3 245 Level  mt7915e",
        ])
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self._read_affinity(76), "1")
        self.assertEqual(self._read_affinity(77), "1")
        self.assertEqual(self._read_affinity(83), "2")

    def test_02_dual_core_router_pppoe_preserves_cpu0_for_pppoe_sqm(self):
        """Dual-core em Modo Roteador com PPPoE ou SQM deve preservar CPU0 livre (Eth+Wi-Fi no CPU1 = mask 2)"""
        self._enable_wifi_ap()
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self._setup_irqs([
            " 76:  100  0  GICv3 229 Level  15100000.ethernet",
            " 77:  100  0  GICv3 230 Level  15100000.ethernet",
            " 83:  100  0  GICv3 245 Level  mt7915e",
        ])
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self._read_affinity(76), "2")
        self.assertEqual(self._read_affinity(77), "2")
        self.assertEqual(self._read_affinity(83), "2")

    def test_03_dual_core_wired_only_no_pppoe_splits_eth_rx_tx(self):
        """Dual-core cabeado puro (sem Wi-Fi, sem PPPoE/SQM) deve dividir IRQs Ethernet entre CPU0 (1) e CPU1 (2)"""
        self._set_ap_mode()
        self.sb.uci_set("network.wan.proto=dhcp")
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write("config wifi-device 'radio0'\n\toption disabled '1'\n")
        self._setup_irqs([
            " 76:  100  0  GICv3 229 Level  15100000.ethernet",
            " 77:  100  0  GICv3 230 Level  15100000.ethernet",
        ])
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self._read_affinity(76), "1")
        self.assertEqual(self._read_affinity(77), "2")

    def test_04_tri_core_isolates_wifi_on_cpu2(self):
        """Processador 3-core deve colocar Ethernet no CPU1 (2) e Wi-Fi no CPU2 (4)"""
        self._enable_wifi_ap()
        self._setup_irqs([
            " 76:  100  0  GICv3 229 Level  15100000.ethernet",
            " 83:  100  0  GICv3 245 Level  mt7915e",
        ])
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 3')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self._read_affinity(76), "2")
        self.assertEqual(self._read_affinity(83), "4")

    def test_05_bridger_ensure_uplink_removes_wan_from_blacklist(self):
        """ark_hw_bridger_ensure_uplink deve remover 'wan' da blacklist do bridger quando 'wan' esta na br-lan"""
        os.makedirs(os.path.join(self.sb.sys_net, "br-lan", "brif", "wan"), exist_ok=True)
        with open(os.path.join(self.sb.etc_config, "bridger"), "w", encoding="utf-8") as f:
            f.write(
                "config defaults 'defaults'\n"
                "\toption bridge_local_tx '1'\n"
                "\tlist blacklist 'wan'\n"
                "\tlist blacklist 'eth9'\n"
            )
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_bridger_ensure_uplink')
        self.assertEqual(res.returncode, 0, res.stderr)
        bl = self.sb.uci_get("bridger.defaults.blacklist") or ""
        self.assertNotIn("wan", bl.split())
        self.assertIn("eth9", bl.split())

    def test_06_offload_telemetry_and_doctor_ap_wed_bridger_matrix(self):
        """Valida telemetria offload + Doctor 'Blindagem AP: WED + Bridger' sem bridger (WARN), parado (WARN/FIXED) e ativo (OK)"""
        self._set_ap_mode()
        self._set_wed_runtime("Y")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")

        # Caso 1: WED=Y em AP SEM bridger instalado -> missing_bridger=true, missing_hw_offload=false, Doctor WARN
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_collect_offload_telemetry; '
            'printf "%s|%s|%s|%s\n" "$ARK_BRIDGER_INSTALLED" "$ARK_BRIDGER_ACTIVE" "$ARK_WED_MISSING_BRIDGER" "$ARK_WED_MISSING_HW_OFFLOAD"'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout.strip(), "false|false|true|false")

        doc1 = json.loads(self.sb.run_control("doctor-run").stdout)
        chk1 = [c for c in doc1.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(len(chk1), 1, f"Check WED+Bridger ausente: {doc1.get('checks')}")
        self.assertEqual(chk1[0]["status"], "WARN")

        # Caso 2: bridger instalado mas parado -> Doctor WARN, doctor-fix FIXED
        self._install_mock_bridger(running=False)
        doc2 = json.loads(self.sb.run_control("doctor-run").stdout)
        chk2 = [c for c in doc2.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(chk2[0]["status"], "WARN")

        doc2_fix = json.loads(self.sb.run_control("doctor-fix").stdout)
        chk2_fix = [c for c in doc2_fix.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(chk2_fix[0]["status"], "FIXED")

        # Caso 3: bridger instalado e ativo -> missing_bridger=false, Doctor OK
        self._install_mock_bridger(running=True)
        res3 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_collect_offload_telemetry; '
            'printf "%s|%s|%s|%s\n" "$ARK_BRIDGER_INSTALLED" "$ARK_BRIDGER_ACTIVE" "$ARK_WED_MISSING_BRIDGER" "$ARK_WED_MISSING_HW_OFFLOAD"'
        )
        self.assertEqual(res3.stdout.strip(), "true|true|false|false")
        doc3 = json.loads(self.sb.run_control("doctor-run").stdout)
        chk3 = [c for c in doc3.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(chk3[0]["status"], "OK")

    def test_07_features_bridger_installability_versions_and_mode(self):
        """Valida que bridger so e ofertado como instalavel em OpenWrt >= 23.05 + MediaTek WED + Modo AP"""
        rel_file = os.path.join(self.sb.temp_dir, "etc", "openwrt_release")
        os.makedirs(os.path.dirname(rel_file), exist_ok=True)
        self._set_wed_runtime("N")

        # A) OpenWrt 25.12.5 + MediaTek WED + AP mode -> installable=True
        self._set_ap_mode()
        with open(rel_file, "w", encoding="utf-8") as f:
            f.write("DISTRIB_RELEASE='25.12.5'\n")
        res_ok = self.sb.run_control("features")
        self.assertEqual(res_ok.returncode, 0, res_ok.stderr)
        feat_ok = json.loads(res_ok.stdout)["features"]["bridger"]
        self.assertTrue(feat_ok["installable"], f"Esperava installable=True em 25.12 AP WED: {feat_ok}")

        # B) OpenWrt 22.03.5 (legado < 23.05) -> installable=False
        cache_f = os.path.join(self.sb.temp_dir, "tmp", "ark-features.cache")
        if os.path.exists(cache_f):
            os.remove(cache_f)
        with open(rel_file, "w", encoding="utf-8") as f:
            f.write("DISTRIB_RELEASE='22.03.5'\n")
        res_old = self.sb.run_control("features")
        feat_old = json.loads(res_old.stdout)["features"]["bridger"]
        self.assertFalse(feat_old["installable"])
        self.assertIn("23.05", feat_old.get("reason", ""))

        # C) OpenWrt 25.12.5 + Router mode (nao AP) -> installable=False
        if os.path.exists(cache_f):
            os.remove(cache_f)
        with open(rel_file, "w", encoding="utf-8") as f:
            f.write("DISTRIB_RELEASE='25.12.5'\n")
        self.sb.uci_set("equipe_dashboard.main.network_mode=router")
        self.sb.uci_set("dhcp.lan.ignore=0")
        res_rtr = self.sb.run_control("features")
        feat_rtr = json.loads(res_rtr.stdout)["features"]["bridger"]
        self.assertFalse(feat_rtr["installable"])
        self.assertIn("Ponto de Acesso", feat_rtr.get("reason", ""))


if __name__ == "__main__":
    unittest.main()
