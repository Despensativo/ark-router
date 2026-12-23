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
import re
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from test_harness import RouterSandbox

REPO_DIR = Path(__file__).resolve().parent.parent
MESH_EXPORT_CGI = REPO_DIR / "root" / "www" / "cgi-bin" / "ark-mesh-export"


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
        """Dual-core em Modo Roteador com PPPoE + SQM usa Perfil C (Eth=CPU0, Wi-Fi=CPU1); sem SQM preserva CPU0 livre (Eth+Wi-Fi=CPU1)"""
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
        self.assertEqual(self._read_affinity(76), "1")
        self.assertEqual(self._read_affinity(77), "1")
        self.assertEqual(self._read_affinity(83), "2")

        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        res_nosqm = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2')
        self.assertEqual(res_nosqm.returncode, 0, res_nosqm.stderr)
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

    def test_08_ark_mesh_export_multi_ssid_and_non_overlap_cable_channels(self):
        """ark-mesh-export deve exportar todas as redes LAN (sem guest), criptografia/PMF e canais opostos via cabo"""
        with tempfile.TemporaryDirectory(prefix="ark_mesh_exp_") as td:
            mbin = Path(td) / "bin"
            mbin.mkdir()
            pair_file = Path(td) / "ark-mesh-pair.token"
            pair_file.write_text("TokClone9988 4102444800\n", encoding="utf-8")
            (mbin / "ip").write_text("#!/bin/sh\nprintf '192.168.73.10 dev br-lan src 192.168.73.1\\n'\n", encoding="utf-8")
            (mbin / "ip").chmod(0o755)
            for tool in ("ubus", "jsonfilter"):
                (mbin / tool).write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
                (mbin / tool).chmod(0o755)

            uci_script = mbin / "uci"
            uci_script.write_text(
                "#!/bin/sh\n"
                "[ \"$1\" = \"-q\" ] && shift\n"
                "case \"$1:$2\" in\n"
                "  show:network) printf 'network.lan=interface\\nnetwork.lan.device=br-lan\\n' ;;\n"
                "  show:wireless)\n"
                "    printf 'wireless.radio0=wifi-device\\nwireless.radio1=wifi-device\\n'\n"
                "    printf 'wireless.default_radio0=wifi-iface\\nwireless.pessoal_radio0=wifi-iface\\n'\n"
                "    printf 'wireless.default_radio1=wifi-iface\\nwireless.pessoal_radio1=wifi-iface\\nwireless.guest_radio1=wifi-iface\\n' ;;\n"
                "  get:network.lan.ipaddr) echo 192.168.73.1 ;;\n"
                "  get:network.lan.netmask) echo 255.255.255.0 ;;\n"
                "  get:wireless.radio0.band) echo 2g ;;\n"
                "  get:wireless.radio1.band) echo 5g ;;\n"
                "  get:wireless.radio1.country) [ -n \"${MOCK_CC:-}\" ] && echo \"$MOCK_CC\" || exit 1 ;;\n"
                "  get:wireless.radio0.channel) echo \"${MOCK_CH2:-1}\" ;;\n"
                "  get:wireless.radio1.channel) echo \"${MOCK_CH5:-36}\" ;;\n"
                "  get:wireless.radio1.htmode) echo HE160 ;;\n"
                "  get:equipe_dashboard.mesh.mobility_domain) echo cafe ;;\n"
                "  get:wireless.default_radio0.device|get:wireless.pessoal_radio0.device) echo radio0 ;;\n"
                "  get:wireless.default_radio1.device|get:wireless.pessoal_radio1.device|get:wireless.guest_radio1.device) echo radio1 ;;\n"
                "  get:wireless.*.mode) echo ap ;;\n"
                "  get:wireless.*.disabled) echo 0 ;;\n"
                "  get:wireless.guest_radio1.network) echo guest ;;\n"
                "  get:wireless.*.network) echo lan ;;\n"
                "  get:wireless.default_radio0.ssid|get:wireless.default_radio1.ssid) echo CASA_ARK ;;\n"
                "  get:wireless.pessoal_radio0.ssid|get:wireless.pessoal_radio1.ssid) echo Casa_Ark_6G ;;\n"
                "  get:wireless.guest_radio1.ssid) echo Tv_Guest ;;\n"
                "  get:wireless.default_radio0.key|get:wireless.default_radio1.key) echo SenhaCasa123 ;;\n"
                "  get:wireless.pessoal_radio0.key|get:wireless.pessoal_radio1.key) echo SenhaPessoal99 ;;\n"
                "  get:wireless.*.encryption) echo psk2 ;;\n"
                "  get:wireless.*.ieee80211w) echo 1 ;;\n"
                "  get:wireless.default_radio0.isolate) echo 1 ;;\n"
                "  get:wireless.*.isolate) echo 0 ;;\n"
                "  *) exit 1 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            uci_script.chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{mbin}:{env.get('PATH', '')}"
            env["REMOTE_ADDR"] = "192.168.73.10"
            env["HTTP_HOST"] = "192.168.73.1"
            env["HTTP_AUTHORIZATION"] = "Bearer TokClone9988"
            env["ARK_MESH_PAIR_FILE"] = str(pair_file)

            r1 = subprocess.run(["sh", str(MESH_EXPORT_CGI)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 200 OK", r1.stdout)
            body = json.loads(re.split(r"\r?\n\r?\n", r1.stdout, maxsplit=1)[1])
            self.assertTrue(body["ok"])
            # B6: fora da UNII-3 (default '00') em HE160/HE80 no canal 36 -> sugere 100 (sem colisao 36/48)
            self.assertEqual(body["suggested_cable_chan_5g"], "100")
            self.assertEqual(body["suggested_cable_chan_2g"], "11")
            self.assertEqual(body["ieee80211w_2g"], "1")
            self.assertEqual(body["ieee80211w_5g"], "1")
            self.assertEqual(body["htmode_5g"], "HE160")
            self.assertEqual(body["mobility_domain"], "cafe")
            lan_ssids = body["lan_ssids"]
            self.assertEqual(len(lan_ssids), 4, f"Esperava 4 interfaces LAN (sem guest): {lan_ssids}")
            names = {item["ssid"] for item in lan_ssids}
            self.assertEqual(names, {"CASA_ARK", "Casa_Ark_6G"})
            self.assertNotIn("Tv_Guest", names)

            # Com country BR (UNII-3 permitido): canal 36 -> sugere 149
            env_br = env.copy()
            env_br["MOCK_CC"] = "BR"
            r_br = subprocess.run(["sh", str(MESH_EXPORT_CGI)], env=env_br, capture_output=True, text=True, timeout=10)
            body_br = json.loads(re.split(r"\r?\n\r?\n", r_br.stdout, maxsplit=1)[1])
            self.assertEqual(body_br["suggested_cable_chan_5g"], "149")

            # Inverso: Mestre no canal 149 (5G) e 11 (2.4G) -> sugere 36 e 1
            env2 = env.copy()
            env2["MOCK_CH5"] = "149"
            env2["MOCK_CH2"] = "11"
            r2 = subprocess.run(["sh", str(MESH_EXPORT_CGI)], env=env2, capture_output=True, text=True, timeout=10)
            body2 = json.loads(re.split(r"\r?\n\r?\n", r2.stdout, maxsplit=1)[1])
            self.assertEqual(body2["suggested_cable_chan_5g"], "36")
            self.assertEqual(body2["suggested_cable_chan_2g"], "1")

    def test_09_satellite_apply_clones_all_lan_ssids_encryption_channels_usteer_local0_and_bridger(self):
        """Fluxo real pull-master + satellite-apply clona multi-SSID, criptografia, canais opostos, 802.11r, usteer local_mode=0 e limpa bridger"""
        # Seed satellite starting with mismatched sae-mixed, disabled defaults, old extra_gamer_r1, HE160, and bridger blacklist
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE40")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE160")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio0.disabled=1")
        self.sb.uci_set("wireless.default_radio1=wifi-iface")
        self.sb.uci_set("wireless.default_radio1.device=radio1")
        self.sb.uci_set("wireless.default_radio1.network=lan")
        self.sb.uci_set("wireless.default_radio1.mode=ap")
        self.sb.uci_set("wireless.default_radio1.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio1.disabled=1")
        self.sb.uci_set("wireless.extra_gamer_r1=wifi-iface")
        self.sb.uci_set("wireless.extra_gamer_r1.device=radio1")
        self.sb.uci_set("wireless.extra_gamer_r1.network=lan")
        self.sb.uci_set("wireless.extra_gamer_r1.mode=ap")
        self.sb.uci_set("wireless.extra_gamer_r1.ssid=gamer")
        self.sb.uci_set("wireless.extra_gamer_r1.disabled=0")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.device=wan")
        self.sb.uci_set("network.br_lan_dev=device")
        self.sb.uci_set("network.br_lan_dev.name=br-lan")
        self.sb.run_sh(
            "uci -q add_list network.br_lan_dev.ports='lan1'; uci commit network; "
            "uci -q set bridger.@defaults[0]=defaults; "
            "uci -q add_list bridger.@defaults[0].blacklist='wan'; uci commit bridger"
        )
        # Mock usteer init installed
        ust_init = os.path.join(self.sb.temp_dir, "etc", "init.d", "usteer")
        os.makedirs(os.path.dirname(ust_init), exist_ok=True)
        with open(ust_init, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(ust_init, 0o755)

        master_payload = {
            "ok": True,
            "ssid_2g": "CASA_ARK",
            "key_2g": "SenhaCasa123",
            "enc_2g": "psk2",
            "ieee80211w_2g": "1",
            "chan_2g": "1",
            "suggested_cable_chan_2g": "11",
            "ssid_5g": "CASA_ARK",
            "key_5g": "SenhaCasa123",
            "enc_5g": "psk2",
            "ieee80211w_5g": "1",
            "chan_5g": "36",
            "suggested_cable_chan_5g": "149",
            "mobility_domain": "c0fe",
            "lan_ssids": [
                {"iface": "default_radio0", "band": "2g", "ssid": "CASA_ARK", "key": "SenhaCasa123", "enc": "psk2", "ieee80211w": "1", "isolate": "1", "mobility_domain": "c0fe"},
                {"iface": "pessoal_radio0", "band": "2g", "ssid": "Casa_Ark_6G", "key": "SenhaPessoal99", "enc": "psk2", "ieee80211w": "1", "isolate": "0", "mobility_domain": "c0fe"},
                {"iface": "default_radio1", "band": "5g", "ssid": "CASA_ARK", "key": "SenhaCasa123", "enc": "psk2", "ieee80211w": "1", "isolate": "0", "mobility_domain": "c0fe"},
                {"iface": "pessoal_radio1", "band": "5g", "ssid": "Casa_Ark_6G", "key": "SenhaPessoal99", "enc": "psk2", "ieee80211w": "1", "isolate": "0", "mobility_domain": "c0fe"},
            ],
        }
        payload_path = os.path.join(self.sb.temp_dir, "state", "master_payload.json")
        with open(payload_path, "w", encoding="utf-8") as f:
            json.dump(master_payload, f, separators=(",", ":"))
        uf_mock = os.path.join(self.sb.bin_dir, "uclient-fetch")
        with open(uf_mock, "w", encoding="utf-8") as f:
            f.write(f"#!/bin/sh\ncat '{payload_path}'\n")
        os.chmod(uf_mock, 0o755)

        # Step 1: Pull master (exact button action)
        r_pull = self.sb.run_control("wifi-mesh-satellite-pull-master", "192.168.73.1", "PairTok7788")
        self.assertEqual(r_pull.returncode, 0, r_pull.stderr)
        import_cache = os.path.join(self.sb.temp_dir, "tmp", "ark-mesh-import.json")
        self.assertTrue(os.path.isfile(import_cache), "pull-master deveria salvar cache temporario 0600")

        # Step 2: Apply satellite (exact button action with sync_all_lan=1)
        r_app = self.sb.run_control(
            "wifi-mesh-satellite-apply",
            "192.168.73.1", "static", "192.168.73.10", "0", "ark-mesh", "",
            "CASA_ARK", "SenhaCasa123", "CASA_ARK", "SenhaCasa123",
            "c0fe", "255.255.255.0", "192.168.73.1",
            "149", "11", "balanced",
            "psk2", "psk2", "1", "1", "1",
        )
        self.assertEqual(r_app.returncode, 0, f"satellite-apply falhou: {r_app.stderr}")
        self.assertFalse(os.path.exists(import_cache), "ark-mesh-import.json deve ser removido apos aplicar (sem segredos em /tmp)")

        # Verify all 4 cloned LAN interfaces + stale extra_gamer_r1 disabled
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.ssid"), "CASA_ARK")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.encryption"), "psk2")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.isolate"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio0.ieee80211r"))
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.ssid"), "Casa_Ark_6G")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.encryption"), "psk2")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.isolate"), "0")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_2g_2.mobility_domain"), "c0fe")

        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ssid"), "CASA_ARK")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.encryption"), "psk2")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio1.ieee80211r"), "CASA_ARK (IoT isolate=1 em 2.4G) deve ser simetrico sem 802.11r em 5G!")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.rrm_beacon_report"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.dtim_period"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.uapsd"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.wds"), "0")

        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.ssid"), "Casa_Ark_6G")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.key"), "SenhaPessoal99")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.encryption"), "psk2")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.mobility_domain"), "c0fe")
        self.assertEqual(self.sb.uci_get("wireless.ark_clone_5g_2.rrm_beacon_report"), "0")
        self.assertEqual(self.sb.uci_get("wireless.extra_gamer_r1.disabled"), "1")

        # Channels, widths, unified TX power (17/20 dBm) & AP hygiene
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "149")
        self.assertEqual(self.sb.uci_get("wireless.radio1.htmode"), "HE80")
        self.assertEqual(self.sb.uci_get("wireless.radio0.channel"), "11")
        self.assertEqual(self.sb.uci_get("wireless.radio0.htmode"), "HE20")
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "17")
        self.assertEqual(self.sb.uci_get("wireless.radio1.txpower"), "20")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.wifi_user_disabled"), "0")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "disabled")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "disabled")

        # usteer multi-AP local_mode=0 (e Doctor nao reverte para 1!)
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "0")
        self.sb.run_control("doctor-run", "--fix")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "0", "Doctor nao pode reverter local_mode=0 em no Satelite!")

        # bridger wan blacklist cleared
        bl = self.sb.uci_get("bridger.@defaults[0].blacklist") or ""
        self.assertNotIn("wan", bl.split())

    def test_10_master_pair_open_enables_80211r_only_on_psk2_and_switches_usteer_local0(self):
        """wifi-mesh-pair-open no Mestre deve habilitar 802.11r apenas em psk2 (nunca SAE), rrm_beacon_report=0 e usteer local_mode=0"""
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.pessoal_radio1=wifi-iface")
        self.sb.uci_set("wireless.pessoal_radio1.device=radio1")
        self.sb.uci_set("wireless.pessoal_radio1.network=lan")
        self.sb.uci_set("wireless.pessoal_radio1.mode=ap")
        self.sb.uci_set("wireless.pessoal_radio1.ssid=Casa_Ark_6G")
        self.sb.uci_set("wireless.pessoal_radio1.encryption=psk2")
        self.sb.uci_set("wireless.pessoal_radio1.disabled=0")
        self.sb.uci_set("wireless.wpa3_radio1=wifi-iface")
        self.sb.uci_set("wireless.wpa3_radio1.device=radio1")
        self.sb.uci_set("wireless.wpa3_radio1.network=lan")
        self.sb.uci_set("wireless.wpa3_radio1.mode=ap")
        self.sb.uci_set("wireless.wpa3_radio1.ssid=WPA3_Only")
        self.sb.uci_set("wireless.wpa3_radio1.encryption=sae-mixed")
        self.sb.uci_set("wireless.wpa3_radio1.disabled=0")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.usteer_enabled=1")
        self.sb.uci_set("usteer.@usteer[0]=usteer")
        self.sb.uci_set("usteer.@usteer[0].local_mode=1")

        r = self.sb.run_control("wifi-mesh-pair-open")
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertTrue(data["ok"])
        self.assertEqual(data["mobility_domain"], "a1b2")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.multi_ap"), "1")
        self.assertEqual(self.sb.uci_get("wireless.pessoal_radio1.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.pessoal_radio1.mobility_domain"), "a1b2")
        self.assertEqual(self.sb.uci_get("wireless.pessoal_radio1.rrm_beacon_report"), "0")
        self.assertIsNone(self.sb.uci_get("wireless.wpa3_radio1.ieee80211r"), "NUNCA ativar 802.11r local em sae-mixed!")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "0")

    def test_12_mt7981_ap_wed_wo_rro_risk_and_doctor_autofix(self):
        """Valida protecao MT7981B AP (WED WO RRO): WARN no doctor-run e FIXED (wed_enable=N) no doctor-fix preservando bridger"""
        self._set_ap_mode()
        self._set_wed_runtime("Y")
        self._install_mock_bridger(running=True)
        sysinfo_dir = os.path.join(self.sb.temp_dir, "tmp", "sysinfo")
        os.makedirs(sysinfo_dir, exist_ok=True)
        with open(os.path.join(sysinfo_dir, "board_name"), "w", encoding="utf-8") as f:
            f.write("cudy,wr3000-v1\n")
        wed_dbg = os.path.join(self.sb.temp_dir, "sys", "kernel", "debug", "wed0")
        os.makedirs(wed_dbg, exist_ok=True)
        with open(os.path.join(wed_dbg, "rxinfo"), "w", encoding="utf-8") as f:
            f.write("WED_RTQM_R2Q_MIB(1) 00071fa6\nWED_RTQM_Q2B_MIB 00000000\n")

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_collect_offload_telemetry; '
            'printf "%s|%s\n" "$ARK_WED_WO_RRO_BOUNCE" "$ARK_WED_WO_RRO_RISK"'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(res.stdout.strip(), "true|true")

        doc = json.loads(self.sb.run_control("doctor-run").stdout)
        chk = [c for c in doc.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(len(chk), 1)
        self.assertEqual(chk[0]["status"], "WARN", f"MT7981B AP WED=Y nunca deve dar OK: {chk}")

        doc_fix = json.loads(self.sb.run_control("doctor-fix").stdout)
        chk_fix = [c for c in doc_fix.get("checks", []) if c.get("name") == "Blindagem AP: WED + Bridger"]
        self.assertEqual(chk_fix[0]["status"], "FIXED")
        with open(os.path.join(self.sb.temp_dir, "etc", "modules.d", "mt7915e"), "r", encoding="utf-8") as f:
            self.assertIn("wed_enable=N", f.read())

    def test_13_main_router_sqm_wed_wo_rro_conflict_and_dedup(self):
        """Valida conflito WED+SQM em Roteador Principal (WARN/FIXED) e deduplicacao de /etc/modules.conf no wifi-wed-toggle"""
        self._set_wed_runtime("Y")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        mod_conf = os.path.join(self.sb.temp_dir, "etc", "modules.conf")
        os.makedirs(os.path.dirname(mod_conf), exist_ok=True)
        with open(mod_conf, "w", encoding="utf-8") as f:
            f.write("options mt7915e wed_enable=N\noptions mt7915e wed_enable=Y\n")

        # wifi-wed-toggle 1 deve deduplicar /etc/modules.conf (nunca manter N + Y juntos)
        r_on = self.sb.run_control("wifi-wed-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        with open(mod_conf, "r", encoding="utf-8") as f:
            lines = [ln.strip() for ln in f if "wed_enable" in ln]
        self.assertEqual(lines, ["options mt7915e wed_enable=Y"])

        # Doctor em Roteador Principal com SQM ativo + WED=Y -> WARN e FIXED
        doc = json.loads(self.sb.run_control("doctor-run").stdout)
        chk = [c for c in doc.get("checks", []) if c.get("name") == "Aceleracao MediaTek WED + SQM"]
        self.assertEqual(len(chk), 1, f"Check WED+SQM ausente: {doc.get('checks')}")
        self.assertEqual(chk[0]["status"], "WARN")

        doc_fix = json.loads(self.sb.run_control("doctor-fix").stdout)
        chk_fix = [c for c in doc_fix.get("checks", []) if c.get("name") == "Aceleracao MediaTek WED + SQM"]
        self.assertEqual(chk_fix[0]["status"], "FIXED")
        with open(mod_conf, "r", encoding="utf-8") as f:
            self.assertNotIn("wed_enable=Y", f.read())
        with open(os.path.join(self.sb.temp_dir, "etc", "modules.d", "mt7915e"), "r", encoding="utf-8") as f:
            self.assertIn("wed_enable=N", f.read())


if __name__ == "__main__":
    unittest.main()
