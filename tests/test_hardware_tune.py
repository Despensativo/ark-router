#!/usr/bin/env python3
"""
ARK Router Automated Test Suite - Universal Hardware Profile & Auto-Tune Matrix
Validates silicon family classification, RAM tier detection, and dynamic sysctl / firewall auto-tuning.
"""
import unittest
import json
import os
from test_harness import RouterSandbox

class TestHardwareTune(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_hardware_info_silicon_structure(self):
        """Verifica se get_system_hardware_info retorna o objeto silicon com todos os atributos obrigatorios"""
        res = self.sb.run_control("system-hardware-info")
        self.assertEqual(res.returncode, 0, f"Falha ao executar system-hardware-info: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("silicon", data, "Chave 'silicon' ausente no JSON de hardware")
        silicon = data["silicon"]
        self.assertIn("class", silicon)
        self.assertIn("name", silicon)
        self.assertIn("hw_offload_capable", silicon)
        self.assertIn("wed_capable", silicon)
        self.assertIn("multicore", silicon)
        self.assertIn("ram_tier", silicon)
        self.assertIn("tuning_profile", silicon)

    def test_02_hardware_auto_tune_execution(self):
        """Verifica se system-hardware-auto-tune executa com sucesso e aplica regras no firewall e sysctl"""
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        res = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res.returncode, 0, f"Falha ao executar system-hardware-auto-tune: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertTrue(data.get("ok"), "Retorno do auto-tune nao indicou ok: true")
        self.assertIn("silicon_class", data)
        self.assertIn("tuning_profile", data)
        self.assertIn("ram_tier", data)
        self.assertIn("offload_reason", data)
        self.assertIn("irq_action", data)
        self.assertIn("conntrack_max", data)
        self.assertIn("rmem_max", data)

        # Verifica se flow_offloading foi ativado no firewall quando SQM esta desligado
        flow_offload = self.sb.uci_get("firewall.@defaults[0].flow_offloading")
        self.assertEqual(flow_offload, "1", "flow_offloading nao foi ativado no firewall")

        # Verifica se equipe_perf registrou o perfil de hardware
        hw_prof = self.sb.uci_get("equipe_perf.settings.hardware_profile")
        self.assertIsNotNone(hw_prof, "hardware_profile nao gravado em equipe_perf")
        self.assertIn("services_detected", data)

    def test_03_hardware_auto_tune_with_mwan3(self):
        """Verifica se mwan3 com 2 interfaces e detectado e reduz timeouts de conntrack"""
        mwan3_file = os.path.join(self.sb.etc_config, "mwan3")
        with open(mwan3_file, "w") as f:
            f.write("config interface 'wan1'\n\toption enabled '1'\nconfig interface 'wan2'\n\toption enabled '1'\n")

        res = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res.returncode, 0, f"Falha: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("mwan3", data.get("services_detected", []))

        # Inspeciona o arquivo sysctl gerado
        sysctl_file = os.path.join(self.sb.temp_dir, "etc", "sysctl.d", "99-ark-hardware-tune.conf")
        self.assertTrue(os.path.isfile(sysctl_file), "sysctl conf nao gerado")
        with open(sysctl_file, "r") as f:
            content = f.read()
        self.assertIn("net.netfilter.nf_conntrack_tcp_timeout_established=1200", content)
        self.assertIn("net.netfilter.nf_conntrack_udp_timeout=30", content)

    def test_04_hardware_auto_tune_with_vpn_and_sqm(self):
        """Verifica se VPN e SQM ativos ativam mtu_probing e desativam Fastpath para proteger SQM/CAKE"""
        # Configura SQM ativo
        sqm_file = os.path.join(self.sb.etc_config, "sqm")
        with open(sqm_file, "w") as f:
            f.write("config queue 'wan_q'\n\toption enabled '1'\n\toption interface 'pppoe-wan'\n")

        # Configura interface WireGuard simulada na sysfs
        wg_dev = os.path.join(self.sb.sys_net, "wg0")
        os.makedirs(wg_dev, exist_ok=True)

        res = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res.returncode, 0, f"Falha: {res.stderr}")
        data = json.loads(res.stdout)
        svcs = data.get("services_detected", [])
        self.assertIn("sqm", svcs)
        self.assertIn("vpn", svcs)
        self.assertIn("SQM/CAKE ativo", data.get("offload_reason", ""))
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")

        # Inspeciona se tcp_mtu_probing foi ativado
        sysctl_file = os.path.join(self.sb.temp_dir, "etc", "sysctl.d", "99-ark-hardware-tune.conf")
        with open(sysctl_file, "r") as f:
            content = f.read()
        self.assertIn("net.ipv4.tcp_mtu_probing=1", content)
        self.assertIn("net.ipv4.ip_forward=1", content)

    def test_05_hardware_auto_tune_nlbwmon_protection(self):
        """Verifica se nlbwmon ativo garante rmem_max >= 1MB contra netlink overrun"""
        nlbwmon_file = os.path.join(self.sb.etc_config, "nlbwmon")
        with open(nlbwmon_file, "w") as f:
            f.write("config nlbwmon\n\toption refresh_interval '2s'\n")

        res = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res.returncode, 0, f"Falha: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("nlbwmon", data.get("services_detected", []))
        self.assertGreaterEqual(data.get("rmem_max", 0), 1048576)

    def test_06_hardware_tune_budget_and_nftables_priority(self):
        """Verifica se o tuning inclui netdev_budget, budget_usecs e arquivo nftables de prioridade existe"""
        res = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res.returncode, 0, f"Falha: {res.stderr}")

        sysctl_file = os.path.join(self.sb.temp_dir, "etc", "sysctl.d", "99-ark-hardware-tune.conf")
        self.assertTrue(os.path.isfile(sysctl_file), "sysctl conf nao gerado")
        with open(sysctl_file, "r") as f:
            content = f.read()
        self.assertIn("net.core.netdev_budget=", content)
        self.assertIn("net.core.netdev_budget_usecs=", content)

        # Verifica existencia do arquivo nftables de prioridade DSCP
        nft_file = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "root", "etc", "nftables.d", "15-ark-dscp-priority.nft")
        self.assertTrue(os.path.isfile(nft_file), "15-ark-dscp-priority.nft deve existir")
        with open(nft_file, "r", encoding="utf-8") as f:
            nft_content = f.read()
        self.assertIn("ip dscp set cs6", nft_content)
        self.assertIn("ip dscp set cs5", nft_content)
        self.assertIn("ip dscp set cs4", nft_content)
        self.assertIn("ip dscp set cs1", nft_content)
        self.assertIn("meta length <= 256", nft_content)

    def test_07_rps_mask_calculation_for_all_cores(self):
        """Valida se a funcao ark_calculate_rps_mask (common.sh) gera bitmasks validos para bitmap_parse() (1..64 cores)"""
        expected_masks = {
            1: "1",
            2: "3",
            4: "f",
            6: "3f",
            8: "ff",
            12: "fff",
            16: "ffff",
            24: "ffffff",
            32: "ffffffff",
            36: "f,ffffffff",
            64: "ffffffff,ffffffff",
        }
        for cores, exp_mask in expected_masks.items():
            res = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; ark_calculate_rps_mask {cores}')
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertEqual(res.stdout.strip(), exp_mask, f"Falha no calculo de mascara para {cores} cores")

    def test_08_irq_affinity_function_presence_and_logic(self):
        """Valida delegacao limpa ao helper compartilhado hw-tune.sh, pinning de IRQ/NAPI e limites unificados"""
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        tune_script = os.path.join(repo_root, "root", "etc", "init.d", "ark-hardware-tune")
        helper_script = os.path.join(repo_root, "root", "usr", "lib", "ark", "hw-tune.sh")
        with open(tune_script, "r", encoding="utf-8") as f:
            content = f.read()
        with open(helper_script, "r", encoding="utf-8") as f:
            helper = f.read()
        self.assertIn("ark_tune_irq_affinity", content)
        self.assertIn("hw-tune.sh", content)
        self.assertIn("ark_hw_latency_profile", content)
        self.assertIn("ark_hw_tune_cpufreq", content)
        self.assertIn("ark_hw_compute_rps_target", content)
        self.assertIn("net.netfilter.nf_flowtable_udp_timeout=60", content)
        self.assertIn("net.netfilter.nf_flowtable_tcp_timeout=300", content)
        self.assertIn("ark_hw_apply_wifi_aql", content)
        self.assertIn('be_lim="2500 5000"', helper)
        self.assertIn("smp_affinity", helper)
        self.assertIn("taskset -p", helper)
        self.assertIn("rx-gro-list off", helper)
        self.assertIn("lo|ifb*|br-*|wg*", helper)

    def test_09_sqm_cake_mq_and_auto_dscp_promotion(self):
        """Valida deteccao automatica de cake-mq multi-core em interfaces multi-fila e auditoria Auto-DSCP"""
        # 1. Sem suporte a cake_mq no kernel, cake_mq_capable e cake_mq_active devem ser False
        res_std = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(res_std.returncode, 0, f"Falha em system-hardware-sqm-audit: {res_std.stderr}")
        audit_std = json.loads(res_std.stdout)
        self.assertFalse(audit_std.get("cake_mq_capable"))
        self.assertFalse(audit_std.get("cake_mq_active"))
        self.assertTrue(audit_std.get("auto_dscp_active"))

        # 2. Simula suporte kernel a cake_mq e múltiplas filas TX (tx-0, tx-1) na interface wan (eth1)
        dbg_dir = os.path.join(self.sb.temp_dir, "sys", "kernel", "debug")
        os.makedirs(dbg_dir, exist_ok=True)
        with open(os.path.join(dbg_dir, "cake_mq_capable"), "w") as f:
            f.write("1\n")

        eth1_tx1 = os.path.join(self.sb.sys_net, "eth1", "queues", "tx-1")
        os.makedirs(eth1_tx1, exist_ok=True)
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.ark_wan_media=docsis")

        res_save = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|500000|250000|ethernet|18")
        self.assertEqual(res_save.returncode, 0, f"Falha em sqm-save-v2: {res_save.stderr}")
        self.assertEqual(self.sb.uci_get("sqm.wan1.use_mq"), "0")
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "64")
        self.assertIn("no-ack-filter", self.sb.uci_get("sqm.wan1.eqdisc_opts") or "")
        iq_500m = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("rtt 100ms", iq_500m)
        self.assertIn("ingress", iq_500m)

        res_mq = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(res_mq.returncode, 0)
        audit_mq = json.loads(res_mq.stdout)
        self.assertTrue(audit_mq.get("cake_mq_capable"), "cake_mq_capable deveria ser True!")
        self.assertTrue(audit_mq.get("cake_mq_active"), "cake_mq_active deveria ser True em interface com tx-1!")

        # 3. Valida link assimetrico (>= 5:1, ex: 500M/50M) + modo Starlink (rtt 150ms + ingress + ack-filter)
        self.sb.run_sh("uci -q delete network.wan.ark_wan_media; uci commit network")
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.starlink_mode=1")
        self.sb.run_sh("uci -q delete sqm.wan1.iqdisc_opts; uci commit sqm")
        res_asym = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|500000|50000|ethernet|18", "waveform_aplus=1")
        self.assertEqual(res_asym.returncode, 0, f"Falha em sqm-save-v2 assimetrico: {res_asym.stderr}")
        eq_asym = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        iq_asym = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("ack-filter", eq_asym)
        self.assertNotIn("no-ack-filter", eq_asym)
        self.assertIn("rtt 150ms", iq_asym)
        self.assertIn("ingress", iq_asym)

        # 4. SoC MediaTek (mtk_soc_eth) bloqueia promocao de cake_mq mesmo em DHCP/eth1 multi-fila; PCIe/generic promove
        drv_dir = os.path.join(self.sb.sys_net, "eth1", "device")
        os.makedirs(drv_dir, exist_ok=True)
        drv_link = os.path.join(drv_dir, "driver")
        if os.path.islink(drv_link) or os.path.exists(drv_link):
            os.unlink(drv_link)
        os.symlink("/sys/bus/platform/drivers/mtk_soc_eth", drv_link)
        res_mtk = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|990000|560000|ethernet|18")
        self.assertEqual(res_mtk.returncode, 0, f"Falha em sqm-save-v2 mtk_soc_eth: {res_mtk.stderr}")
        audit_mtk = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertFalse(audit_mtk.get("cake_mq_active"), "cake_mq_active deve permanecer False em MediaTek mtk_soc_eth!")

        os.unlink(drv_link)
        res_pcie = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|990000|560000|ethernet|18")
        self.assertEqual(res_pcie.returncode, 0)
        audit_pcie = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertTrue(audit_pcie.get("cake_mq_active"), "cake_mq_active deve voltar para True em NIC multi-fila elegivel!")

        # 5. Ao desligar o SQM, o estado cake_mq_active deve voltar para False
        res_off = self.sb.run_control("sqm-toggle", "0")
        self.assertEqual(res_off.returncode, 0)
        audit_off = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertFalse(audit_off.get("cake_mq_active"), "cake_mq_active deve ser limpo ao desativar SQM!")

    def test_10_autorate_probing_recovery_and_l4s_ctinfo(self):
        """Valida L4S ECT(1), act_ctinfo, AQL por AC e os 2 motores de recuperacao do ARK Autorate"""
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        res_save = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|500000|250000|ethernet|18")
        self.assertEqual(res_save.returncode, 0)

        # 1. Ativa Autorate e verifica auditoria L4S + Autorate
        res_on = self.sb.run_control("sqm-autorate-toggle", "1")
        self.assertEqual(res_on.returncode, 0)
        audit = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertTrue(audit.get("l4s_active"), "L4S ECT(1) deve estar ativo no 15-ark-dscp-priority.nft")
        self.assertTrue(audit.get("autorate_enabled"), "autorate_enabled deve ser True apos ativacao")

        # 2. Simula congestionamento da operadora (delay_ms=25 > 15ms): deve reduzir 12% (500000 -> 440000)
        step_down = json.loads(self.sb.run_control("sqm-autorate-step", "load_pct=85", "delay_ms=25").stdout)
        self.assertEqual(step_down["action"], "shaping_down")
        self.assertEqual(step_down["cur_dl_kbps"], 440000)
        self.assertEqual(step_down["cur_ul_kbps"], 220000)

        # 3. Motor 1 — Sondagem Ativa sob carga alta (load_pct=85, delay_ms=3): sobe +5% (440000 -> 462000)
        step_probe = json.loads(self.sb.run_control("sqm-autorate-step", "load_pct=85", "delay_ms=3").stdout)
        self.assertEqual(step_probe["action"], "probing_up")
        self.assertEqual(step_probe["cur_dl_kbps"], 462000)
        self.assertEqual(step_probe["cur_ul_kbps"], 231000)

        # 4. Motor 2 — Retorno Elastico em rede ociosa (load_pct=20, delay_ms=2): recupera para base_dl (500000)
        step_idle = json.loads(self.sb.run_control("sqm-autorate-step", "load_pct=20", "delay_ms=2").stdout)
        self.assertEqual(step_idle["action"], "elastic_recovery")
        self.assertEqual(step_idle["cur_dl_kbps"], 500000)
        self.assertEqual(step_idle["cur_ul_kbps"], 250000)

    def test_11_sqm_dual_engine_cake_vs_hfsc_fq_codel(self):
        """Valida seletor de 2 motores de QoS: CAKE (layer_cake.qos) vs HFSC + FQ-CoDel Turbo (ark_hfsc_fqcodel.qos)"""
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")

        # 1. Alterna para o Motor 2 (HFSC + FQ-CoDel Turbo) via sqm-engine-select
        res_hfsc = self.sb.run_control("sqm-engine-select", "hfsc_fq_codel")
        self.assertEqual(res_hfsc.returncode, 0, f"Falha em sqm-engine-select hfsc_fq_codel: {res_hfsc.stderr}")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.settings.sqm_engine"), "hfsc_fq_codel")
        self.assertEqual(self.sb.uci_get("sqm.wan1.ark_engine"), "hfsc_fq_codel")
        self.assertEqual(self.sb.uci_get("sqm.wan1.qdisc"), "fq_codel")
        self.assertEqual(self.sb.uci_get("sqm.wan1.script"), "ark_hfsc_fqcodel.qos")

        audit_hfsc = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertEqual(audit_hfsc.get("sqm_engine"), "hfsc_fq_codel")

        # 2. Salva via sqm-save-v2 mantendo sqm_engine=hfsc_fq_codel e waveform_aplus=1
        res_save_hfsc = self.sb.run_control(
            "sqm-save-v2",
            "waveform_aplus=1",
            "sqm_engine=hfsc_fq_codel",
            "wan=wan1|wan|pppoe-wan|1|780000|780000|ethernet|44"
        )
        self.assertEqual(res_save_hfsc.returncode, 0, f"Falha em sqm-save-v2 com hfsc_fq_codel: {res_save_hfsc.stderr}")
        self.assertEqual(self.sb.uci_get("sqm.wan1.qdisc"), "fq_codel")
        self.assertEqual(self.sb.uci_get("sqm.wan1.script"), "ark_hfsc_fqcodel.qos")

        # 3. Alterna de volta para o Motor 1 (CAKE Layer Cake)
        res_cake = self.sb.run_control("sqm-engine-select", "cake")
        self.assertEqual(res_cake.returncode, 0, f"Falha em sqm-engine-select cake: {res_cake.stderr}")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.settings.sqm_engine"), "cake")
        self.assertEqual(self.sb.uci_get("sqm.wan1.ark_engine"), "cake")
        self.assertEqual(self.sb.uci_get("sqm.wan1.qdisc"), "cake")
        self.assertEqual(self.sb.uci_get("sqm.wan1.script"), "layer_cake.qos")

        audit_cake = json.loads(self.sb.run_control("system-hardware-sqm-audit").stdout)
        self.assertEqual(audit_cake.get("sqm_engine"), "cake")

    def test_12_intelligent_wan_mtu_and_hfsc_gro_cs1_guards(self):
        """Valida motor inteligente de MTU por perfil WAN (ark_optimal_wg_mtu, ra_mtu, PLPMTUD) e guardas <= 511B/CS1 no HFSC"""
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hfsc_path = os.path.join(repo_root, "root", "usr", "lib", "sqm", "ark_hfsc_fqcodel.qos")
        nft_path = os.path.join(repo_root, "root", "etc", "nftables.d", "15-ark-dscp-priority.nft")

        with open(hfsc_path, "r", encoding="utf-8") as f:
            hfsc_content = f.read()
        # 1. Guarda <= 511B (0x0000 0xfe00) nos filtros 1:10 Real-Time contra super-pacotes GRO 16 KB
        self.assertIn("match u16 0x0000 0xfe00 at 2", hfsc_content)
        self.assertIn("match u16 0x0000 0xfe00 at 4", hfsc_content)
        # 2. Exclusao do filtro CS1 (1:30 Bulk Scavenger) no Ingress (ifb4*) antes do DSCP wash
        self.assertIn('[ "$dir_mode" != "ingress" ]', hfsc_content)
        # 3. Quantum 1514 e rate 100% preservados para Gigabit
        self.assertIn("turbo_quantum=1514", hfsc_content)

        with open(nft_path, "r", encoding="utf-8") as f:
            nft_content = f.read()
        # 4. Restore Conntrack CS4 preserva fluxos de voz/jogos sem fragmentar teamfight snapshots (> 512B)
        self.assertIn("meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 ip dscp set cs4", nft_content)
        # 4b. L2-P0-302: chain ark_cone_nat em srcnat - 5 removida (no-op single-IP e sequestro de fw4 srcnat)
        self.assertNotIn("chain ark_cone_nat", nft_content)
        self.assertNotIn("masquerade persistent", nft_content.split("# L2-P0-302")[0])
        # 4c. L2-P0-303: portas cirurgicas reais de jogos UDP (sem capturar 17000-65535 efemeras nem IPsec 500/4500)
        self.assertNotIn("17000-41640", nft_content)
        self.assertIn("3074-3079", nft_content)
        self.assertIn("27015-27050", nft_content)

        # 5. Valida PLPMTUD (tcp_mtu_probing=1 + tcp_base_mss=1024) em 99-ark-hardware-tune.conf
        res_tune = self.sb.run_control("system-hardware-auto-tune")
        self.assertEqual(res_tune.returncode, 0)
        sysctl_file = os.path.join(self.sb.temp_dir, "etc", "sysctl.d", "99-ark-hardware-tune.conf")
        with open(sysctl_file, "r", encoding="utf-8") as f:
            sysctl_content = f.read()
        self.assertIn("net.ipv4.tcp_mtu_probing=1", sysctl_content)
        self.assertIn("net.ipv4.tcp_base_mss=1024", sysctl_content)

        # 6. Valida sincronizacao automatica de wgclient.mtu e ra_mtu conforme perfil da WAN (PPPoE 1492 -> 1412, DHCP 1500 -> 1420, Starlink -> 1380)
        self.sb.uci_set("network.wgclient=interface")
        self.sb.uci_set("network.wgclient.proto=wireguard")
        self.sb.uci_set("network.wgclient.mtu=1420")
        self.sb.uci_set("network.wan2.proto=pppoe")
        self.sb.uci_set("network.wan2.mtu=1492")
        self.sb.run_control("wan-optimize-set", "iface=wan2", "baby_jumbo=0")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1492")
        self.assertEqual(self.sb.uci_get("network.wgclient.mtu"), "1412")

        # Ao ativar Baby Jumbo (1500), wgclient sobe automaticamente para 1420 e ra_mtu para 1500
        self.sb.run_control("wan-optimize-set", "iface=wan2", "baby_jumbo=1")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1500")
        self.assertEqual(self.sb.uci_get("network.wgclient.mtu"), "1420")

    def test_12_intelligent_cake_auto_tuning_gigabit_vs_broadband(self):
        """Valida calibração inteligente de CAKE por perfil, hardware e seletor auto/turbo/full"""
        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            f.write("".join(f"processor\t: {i}\nCPU part\t: 0xd03\n" for i in range(4)))
        arch_env = {"ARK_TEST_ARCH": "aarch64"}
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")

        # 1. Perfil Gigabit / FTTH Ultra-Rápido (800 Mbps download / 700 Mbps upload) em modo auto
        res_gigabit = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|800000|700000|ethernet|34",
            "waveform_aplus=1",
            "cake_ingress_mode=auto",
            env_extra=arch_env,
        )
        self.assertEqual(res_gigabit.returncode, 0, f"Falha em sqm-save-v2 gigabit: {res_gigabit.stderr}")
        iq_gigabit = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        eq_gigabit = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""

        # Ingress Gigabit: besteffort + flows + rtt 100ms (padrao seguro) + no-split-gso (>=150M) + ingress + nonat
        self.assertIn("besteffort", iq_gigabit, "Gigabit ingress deve usar besteffort para evitar loop multi-tin no softirq")
        self.assertIn("flows", iq_gigabit, "Gigabit ingress deve usar flows em vez de dual-dsthost")
        self.assertIn("no-split-gso", iq_gigabit, "Gigabit ingress (>=150M) deve usar no-split-gso para escalar throughput")
        self.assertIn("rtt 100ms", iq_gigabit, "Gigabit FTTH padrao seguro deve usar rtt 100ms (rtt 30ms apenas opt-in)")
        self.assertIn("ingress", iq_gigabit, "Gigabit ingress padrao seguro deve manter flag ingress")
        self.assertNotIn("nat", iq_gigabit.split(), "Gigabit ingress nao deve manter token nat no IFB")
        self.assertIn("nonat", iq_gigabit.split(), "Gigabit ingress Turbo deve emitir nonat explicito para anular INGRESS_CAKE_OPTS nat")

        # Egress Gigabit: diffserv4 + dual-srchost + no-split-gso (>=150M)
        self.assertIn("diffserv4", eq_gigabit)
        self.assertIn("dual-srchost", eq_gigabit)
        self.assertIn("no-split-gso", eq_gigabit)

        # Overhead Gigabit FTTH PPPoE unificado em 44 bytes (MPU 84)
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "44")

        # 2. Perfil Banda Larga Convencional (300 Mbps download / 150 Mbps upload) em modo auto (<= 330M -> diffserv4)
        res_broadband = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|300000|150000|ethernet|44",
            "waveform_aplus=1",
            "cake_ingress_mode=auto",
            env_extra=arch_env,
        )
        self.assertEqual(res_broadband.returncode, 0, f"Falha em sqm-save-v2 broadband: {res_broadband.stderr}")
        iq_broadband = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""

        # Ingress Banda Larga: diffserv4 + dual-dsthost + nat + ingress + rtt 100ms
        self.assertIn("diffserv4", iq_broadband)
        self.assertIn("dual-dsthost", iq_broadband)
        self.assertIn("nat", iq_broadband)
        self.assertIn("ingress", iq_broadband)
        self.assertIn("rtt 100ms", iq_broadband)
        self.assertIn("no-split-gso", iq_broadband)
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "44")

        # 3. 400M em auto (Cortex-A53 quad-core corte=330M) aciona besteffort flows automaticamente
        res_mid = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|400000|350000|ethernet|44",
            "waveform_aplus=1",
            "cake_ingress_mode=auto",
            env_extra=arch_env,
        )
        self.assertEqual(res_mid.returncode, 0, f"Falha em sqm-save-v2 400M auto: {res_mid.stderr}")
        iq_mid = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("besteffort", iq_mid)
        self.assertIn("flows", iq_mid)

        # 4. Override turbo em 250M via sqm-cake-ingress-mode forca besteffort flows + Ark Doctor OK
        res_turbo = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|250000|250000|ethernet|44",
            "waveform_aplus=1",
            "cake_ingress_mode=turbo",
            env_extra=arch_env,
        )
        self.assertEqual(res_turbo.returncode, 0, f"Falha em sqm-save-v2 turbo: {res_turbo.stderr}")
        iq_turbo = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("besteffort", iq_turbo)
        self.assertIn("flows", iq_turbo)
        doc_turbo = json.loads(self.sb.run_control("ark-doctor", "--json", env_extra=arch_env).stdout)
        for c in [x for x in doc_turbo.get("checks", []) if "SQM" in x.get("name", "")]:
            self.assertEqual(c.get("status"), "OK", f"Ark Doctor deve respeitar modo turbo sem alertas: {c}")

        # 5. Override full em 450M via sqm-cake-ingress-mode forca diffserv4 + dual-dsthost + nat + Ark Doctor OK
        res_full_save = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|pppoe-wan|1|450000|350000|ethernet|44",
            "waveform_aplus=1",
            env_extra=arch_env,
        )
        self.assertEqual(res_full_save.returncode, 0)
        res_full_mode = self.sb.run_control("sqm-cake-ingress-mode", "full", env_extra=arch_env)
        self.assertEqual(res_full_mode.returncode, 0, f"Falha em sqm-cake-ingress-mode full: {res_full_mode.stderr}")
        iq_full = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("diffserv4", iq_full)
        self.assertIn("dual-dsthost", iq_full)
        self.assertIn("nat", iq_full)
        audit_json = json.loads(self.sb.run_control("system-hardware-sqm-audit", env_extra=arch_env).stdout)
        self.assertEqual(audit_json.get("cake_ingress_mode"), "full")
        self.assertEqual(audit_json.get("cake_ingress_cutoff_mbps"), 330)
        doc_full = json.loads(self.sb.run_control("ark-doctor", "--json", env_extra=arch_env).stdout)
        for c in [x for x in doc_full.get("checks", []) if "SQM" in x.get("name", "")]:
            self.assertEqual(c.get("status"), "OK", f"Ark Doctor deve respeitar modo full sem alertas: {c}")

    def test_13_decoupled_rps_topology_matrix_and_rss_preservation(self):
        """Valida topologia RPS desacoplada da RAM: 2-core, 4-core W6x/BPi-R4 (com/sem Wi-Fi), 8-core x86 RSS e VLAN WAN"""
        # Simula WAN PPPoE sobre VLAN 10 (eth1.10 -> eth1) e NIC x86 multi-queue RSS (enp1s0 com 4 filas rx)
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1.10")
        for q in range(4):
            os.makedirs(os.path.join(self.sb.sys_net, "enp1s0", "queues", f"rx-{q}"), exist_ok=True)
        for dev in ("eth1", "eth1.10", "pppoe-wan", "lan1", "phy1-ap0"):
            os.makedirs(os.path.join(self.sb.sys_net, dev, "queues", "rx-0"), exist_ok=True)

        script = r'''
. "$ARK_LIB_DIR/hw-tune.sh"
wlist="$(ark_hw_list_wan_phys_devs)"
echo "wan_list=$wlist"
echo "2c_pppoe=$(ark_hw_compute_rps_target pppoe-wan 2 1 "$wlist")"
echo "2c_eth1=$(ark_hw_compute_rps_target eth1 2 1 "$wlist")"
echo "4c_wifi_pppoe=$(ark_hw_compute_rps_target pppoe-wan 4 1 "$wlist")"
echo "4c_wifi_lan=$(ark_hw_compute_rps_target lan1 4 1 "$wlist")"
echo "4c_wired_lan=$(ark_hw_compute_rps_target lan1 4 0 "$wlist")"
echo "4c_wifi_phy=$(ark_hw_compute_rps_target phy1-ap0 4 1 "$wlist")"
echo "4c_wired_pppoe=$(ark_hw_compute_rps_target pppoe-wan 4 0 "$wlist")"
echo "4c_vlan_wan=$(ark_hw_compute_rps_target eth1.10 4 1 "$wlist")"
echo "4c_phys_wan=$(ark_hw_compute_rps_target eth1 4 1 "$wlist")"
echo "8c_rss_nic=$(ark_hw_compute_rps_target enp1s0 8 0 "$wlist")"
echo "8c_wired_pppoe=$(ark_hw_compute_rps_target pppoe-wan 8 0 "$wlist")"
echo "8c_wifi_pppoe=$(ark_hw_compute_rps_target pppoe-wan 8 1 "$wlist")"
'''
        res = self.sb.run_sh(script)
        self.assertEqual(res.returncode, 0, res.stderr)
        vals = dict(line.split("=", 1) for line in res.stdout.strip().splitlines() if "=" in line)
        self.assertIn("eth1.10", vals["wan_list"])
        self.assertIn("eth1", vals["wan_list"])
        # Dual-core: PPPoE -> CPU0 (1), eth1 -> 0
        self.assertEqual(vals["2c_pppoe"], "1")
        self.assertEqual(vals["2c_eth1"], "0")
        # Quad-core com Wi-Fi (W6x 1GB ou BPi-R4 4GB): pppoe=3, lan=3 (isola CPU2 Wi-Fi), phy=3, WAN phys/VLAN=0
        self.assertEqual(vals["4c_wifi_pppoe"], "3")
        self.assertEqual(vals["4c_wifi_lan"], "3")
        self.assertEqual(vals["4c_wired_lan"], "7")
        self.assertEqual(vals["4c_wifi_phy"], "3")
        self.assertEqual(vals["4c_vlan_wan"], "0")
        self.assertEqual(vals["4c_phys_wan"], "0")
        # Quad-core cabeado sem Wi-Fi: libera CPU2 -> pppoe=7 (CPU0..2)
        self.assertEqual(vals["4c_wired_pppoe"], "7")
        # x86 8-core: NIC multi-queue RSS preserva rps=0; PPPoE evita cores de IRQ Ethernet (CPU1,2)
        self.assertEqual(vals["8c_rss_nic"], "0")
        self.assertEqual(vals["8c_wired_pppoe"], "f9")  # CPUs 0,3,4,5,6,7
        self.assertEqual(vals["8c_wifi_pppoe"], "f1")   # CPUs 0,4,5,6,7 (isola CPU3 Wi-Fi)

    def test_14_multiqueue_rss_irq_affinity_distribution(self):
        """Valida que NICs multi-queue RSS em x86 8-core distribuem IRQs entre multiplos nucleos em vez de esmagar em 2"""
        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        # Simula 8 filas RSS de Intel igc/ixgbe sem Wi-Fi
        with open(os.path.join(proc_dir, "interrupts"), "w") as f:
            f.write("           CPU0       CPU1\n")
            for idx in range(8):
                irq = 40 + idx
                f.write(f" {irq}: 0 0 PCI-MSI edge igc-rxtx-{idx}\n")
                irq_dir = os.path.join(proc_dir, "irq", str(irq))
                os.makedirs(irq_dir, exist_ok=True)
                with open(os.path.join(irq_dir, "smp_affinity"), "w") as af:
                    af.write("ff\n")

        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 8')
        self.assertEqual(res.returncode, 0, res.stderr)
        assigned = []
        for idx in range(8):
            with open(os.path.join(proc_dir, "irq", str(40 + idx), "smp_affinity")) as af:
                assigned.append(af.read().strip())
        # Deve usar todos os 8 nucleos distintos (CPU1..CPU7 + CPU0), nao alternar apenas 2 mascaras
        self.assertEqual(len(set(assigned)), 8, f"IRQs RSS deveriam espalhar pelos 8 nucleos: {assigned}")
        self.assertEqual(assigned, ["2", "4", "8", "10", "20", "40", "80", "1"])

    def test_15_unified_latency_profile_and_pppoe_zero_coalescing(self):
        """Valida perfil unificado NAPI/GRO/GSO/budget em 3 estados (SQM ON, HW Offload ON, CPU-only) e pppoe* sempre em 0"""
        for dev in ("eth1", "pppoe-wan"):
            d = os.path.join(self.sb.sys_net, dev)
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "gro_flush_timeout"), "w") as f:
                f.write("250000\n")
            with open(os.path.join(d, "napi_defer_hard_irqs"), "w") as f:
                f.write("20\n")

        # 1. HW Offload ON + SQM OFF -> gro_cap=65536, eth1=20000/2, pppoe-wan=0/0, budget_usecs=8000
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        res1 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; '
            'ark_hw_apply_iface_latency eth1; ark_hw_apply_iface_latency pppoe-wan; '
            'echo "$ARK_LAT_MODE|$ARK_GRO_CAP|$ARK_GRO_TO|$ARK_NAPI_DEF|$ARK_BUDGET_USECS"'
        )
        self.assertEqual(res1.returncode, 0, res1.stderr)
        self.assertEqual(res1.stdout.strip(), "hw_offload|65536|20000|2|8000")
        with open(os.path.join(self.sb.sys_net, "eth1", "gro_flush_timeout")) as f:
            self.assertEqual(f.read().strip(), "20000")
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "gro_flush_timeout")) as f:
            self.assertEqual(f.read().strip(), "0")
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "napi_defer_hard_irqs")) as f:
            self.assertEqual(f.read().strip(), "0")

        # 2. SQM ON (mesmo sem gaming_ports) -> gro_cap=8192, eth1=20000/2, pppoe-wan=0/0, budget_usecs=4000
        self.sb.uci_set("sqm.wan1.enabled=1")
        res2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; '
            'ark_hw_apply_iface_latency eth1; ark_hw_apply_iface_latency pppoe-wan; '
            'echo "$ARK_LAT_MODE|$ARK_GRO_CAP|$ARK_GRO_TO|$ARK_NAPI_DEF|$ARK_BUDGET_USECS"'
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertEqual(res2.stdout.strip(), "sqm|8192|20000|2|4000")

        # 3. CPU-only (SQM OFF + HW Offload OFF) -> gro_cap=65536, eth1=50000/4, pppoe-wan=0/0, budget_usecs=8000
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        res3 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; '
            'ark_hw_apply_iface_latency eth1; ark_hw_apply_iface_latency pppoe-wan; '
            'echo "$ARK_LAT_MODE|$ARK_GRO_CAP|$ARK_GRO_TO|$ARK_NAPI_DEF|$ARK_BUDGET_USECS"'
        )
        self.assertEqual(res3.returncode, 0, res3.stderr)
        self.assertEqual(res3.stdout.strip(), "cpu_only|65536|50000|4|8000")
        with open(os.path.join(self.sb.sys_net, "eth1", "gro_flush_timeout")) as f:
            self.assertEqual(f.read().strip(), "50000")
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "gro_flush_timeout")) as f:
            self.assertEqual(f.read().strip(), "0")

    def test_15b_ark_shaper_manual_gso_max_bytes_preserved(self):
        """hw-tune nao deve sobrescrever ark_shaper.main.gso_max_bytes manual (ex.: 6144) para 16384/8192"""
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=785000")
        self.sb.uci_set("sqm.wan1.upload=685000")
        self.sb.uci_set("ark_shaper.main=shaper")
        self.sb.uci_set("ark_shaper.main.enabled=1")
        self.sb.uci_set("ark_shaper.main.engine=ark_shaper")
        self.sb.uci_set("ark_shaper.main.gso_max_bytes=6144")

        res_man = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; echo "$ARK_LAT_MODE|$ARK_GRO_CAP|$ARK_GSO_CAP"')
        self.assertEqual(res_man.returncode, 0, res_man.stderr)
        self.assertEqual(res_man.stdout.strip(), "sqm|16384|6144")

        # When gso_max_bytes=0 (auto), keep speed-tier calculation (16384 for 685 Mbps)
        self.sb.uci_set("ark_shaper.main.gso_max_bytes=0")
        res_auto = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; echo "$ARK_LAT_MODE|$ARK_GRO_CAP|$ARK_GSO_CAP"')
        self.assertEqual(res_auto.returncode, 0, res_auto.stderr)
        self.assertEqual(res_auto.stdout.strip(), "sqm|16384|16384")

        # When gso_max_bytes is invalid (<1500), ignore and keep safe speed-tier value
        self.sb.uci_set("ark_shaper.main.gso_max_bytes=100")
        res_bad = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; echo "$ARK_GSO_CAP"')
        self.assertEqual(res_bad.returncode, 0, res_bad.stderr)
        self.assertEqual(res_bad.stdout.strip(), "16384")

    def test_16_cpufreq_thermal_guard_and_fixed_pll_noop(self):
        """Valida cpufreq adaptativo: no-op em SoC sem cpufreq (MT7986), performance <75C e recuo termico >=75C"""
        # 1. Sem cpufreq (como MT7986A): deve retornar 0 silenciosamente
        res_noop = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_cpufreq')
        self.assertEqual(res_noop.returncode, 0, res_noop.stderr)

        # 2. Cria policy0 com thermal_zone0 a 55 C -> deve ativar performance
        pol = os.path.join(self.sb.temp_dir, "sys", "devices", "system", "cpu", "cpufreq", "policy0")
        tz = os.path.join(self.sb.temp_dir, "sys", "class", "thermal", "thermal_zone0")
        os.makedirs(pol, exist_ok=True)
        os.makedirs(tz, exist_ok=True)
        with open(os.path.join(pol, "scaling_available_governors"), "w") as f:
            f.write("conservative ondemand userspace powersave performance schedutil\n")
        with open(os.path.join(pol, "scaling_governor"), "w") as f:
            f.write("schedutil\n")
        with open(os.path.join(pol, "energy_performance_preference"), "w") as f:
            f.write("balance_performance\n")
        with open(os.path.join(tz, "temp"), "w") as f:
            f.write("55000\n")

        res_cool = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_cpufreq')
        self.assertEqual(res_cool.returncode, 0, res_cool.stderr)
        with open(os.path.join(pol, "scaling_governor")) as f:
            self.assertEqual(f.read().strip(), "performance")
        with open(os.path.join(pol, "energy_performance_preference")) as f:
            self.assertEqual(f.read().strip(), "performance")

        # 3. Temperatura sobe para 82 C (>= 75 C): guarda termica recua para schedutil em modo auto
        with open(os.path.join(tz, "temp"), "w") as f:
            f.write("82000\n")
        res_hot = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_cpufreq')
        self.assertEqual(res_hot.returncode, 0, res_hot.stderr)
        with open(os.path.join(pol, "scaling_governor")) as f:
            self.assertEqual(f.read().strip(), "schedutil")
        with open(os.path.join(pol, "energy_performance_preference")) as f:
            self.assertEqual(f.read().strip(), "balance_performance")

    def test_17_wed_toggle_no_false_positive_and_ppe_telemetry(self):
        """Valida que wifi-wed-toggle nao fabrica estado runtime falso, sinaliza reboot_required e expoe telemetria PPE real"""
        mod_dir = os.path.join(self.sb.temp_dir, "sys", "module", "mt7915e", "parameters")
        ppe_dir = os.path.join(self.sb.temp_dir, "sys", "kernel", "debug", "ppe0")
        os.makedirs(mod_dir, exist_ok=True)
        os.makedirs(ppe_dir, exist_ok=True)
        with open(os.path.join(mod_dir, "wed_enable"), "w") as f:
            f.write("N\n")
        with open(os.path.join(ppe_dir, "entries"), "w") as f:
            f.write("00001 BND IPv4 5T\n00002 BND IPv4 5T\n00003 UNB IPv4 5T\n")

        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")

        # Ativar WED com kernel em N deve manter sysfs=N, gravar modules.d=Y e reportar enabled_reboot_required
        res_on = self.sb.run_control("wifi-wed-toggle", "1")
        self.assertEqual(res_on.returncode, 0, res_on.stderr)
        self.assertEqual(res_on.stdout.strip(), "enabled_reboot_required")
        with open(os.path.join(mod_dir, "wed_enable")) as f:
            self.assertEqual(f.read().strip(), "N", "Nao deve sobrescrever sysfs wed_enable para fabricar falso positivo!")
        with open(os.path.join(self.sb.temp_dir, "etc", "modules.d", "mt7915e")) as f:
            self.assertIn("wed_enable=Y", f.read())

        # Telemetria real no system-hardware-info deve expor divergencia runtime vs configured, PPE BND/UNB e conflitos
        res_hw = self.sb.run_control("system-hardware-info")
        self.assertEqual(res_hw.returncode, 0, res_hw.stderr)
        hw = json.loads(res_hw.stdout)
        off = hw.get("offload", {})
        self.assertTrue(off.get("ppe_present"))
        self.assertEqual(off.get("ppe_bound_flows"), 2)
        self.assertEqual(off.get("ppe_unbound_flows"), 1)
        self.assertTrue(off.get("wed_supported"))
        self.assertFalse(off.get("wed_runtime_enabled"))
        self.assertTrue(off.get("wed_configured_enabled"))
        self.assertTrue(off.get("wed_reboot_required"))
        self.assertTrue(off.get("wed_conflict_sqm"))
        self.assertTrue(off.get("wed_missing_hw_offload"))

    def test_18_pppoe_physical_mtu_floor_after_dhcp_manual_1492(self):
        """Valida que migrar de DHCP com wan_manual_mtu=1492 para PPPoE nunca deixa a porta fisica pai abaixo de 1500"""
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hotplug = os.path.join(repo_root, "root", "etc", "hotplug.d", "iface", "05-ark-pppoe-babyjumbo")

        eth1_dir = os.path.join(self.sb.sys_net, "eth1")
        pppoe_dir = os.path.join(self.sb.sys_net, "pppoe-wan")
        os.makedirs(eth1_dir, exist_ok=True)
        os.makedirs(pppoe_dir, exist_ok=True)
        with open(os.path.join(eth1_dir, "mtu"), "w") as f:
            f.write("1492\n")
        with open(os.path.join(pppoe_dir, "mtu"), "w") as f:
            f.write("1492\n")

        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("equipe_dashboard.wan_profiles=wan_profiles")
        self.sb.uci_set("equipe_dashboard.wan_profiles.wan_mtu_mode=manual")
        self.sb.uci_set("equipe_dashboard.wan_profiles.wan_manual_mtu=1492")

        res = self.sb.run_sh(f'ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan sh "{hotplug}"')
        self.assertEqual(res.returncode, 0, res.stderr)
        with open(os.path.join(eth1_dir, "mtu")) as f:
            self.assertEqual(f.read().strip(), "1500", "Porta fisica eth1 deve subir para >= 1500 quando PPPoE L3 e 1492!")
        with open(os.path.join(pppoe_dir, "mtu")) as f:
            self.assertEqual(f.read().strip(), "1492")

    def test_19_sqm_packet_steering_default_on_and_toggle(self):
        """Valida Packet Steering Multi-Core ativo por padrao no SQM, toggle sqm-packet-steering e persistencia em sqm-save-v2"""
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")

        # 1. Padrao sem configuracao explicita: packet_steering_enabled=True
        res_audit = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(res_audit.returncode, 0, res_audit.stderr)
        audit = json.loads(res_audit.stdout)
        self.assertTrue(audit.get("packet_steering_enabled"))

        # 2. Toggle OFF via sqm-packet-steering 0
        res_off = self.sb.run_control("sqm-packet-steering", "0")
        self.assertEqual(res_off.returncode, 0, res_off.stderr)
        self.assertEqual(res_off.stdout.strip(), "ok")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.settings.sqm_packet_steering"), "0")
        self.assertEqual(self.sb.uci_get("sqm.wan1.packet_steering"), "0")
        self.assertEqual(self.sb.uci_get("network.globals.packet_steering"), "0")

        res_audit_off = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(res_audit_off.returncode, 0, res_audit_off.stderr)
        self.assertFalse(json.loads(res_audit_off.stdout).get("packet_steering_enabled"))

        # 3. Restaurar ON via sqm-save-v2 packet_steering=1
        res_save = self.sb.run_control(
            "sqm-save-v2",
            "waveform_aplus=1",
            "sqm_engine=hfsc_fq_codel",
            "gaming_ports=1",
            "packet_steering=1",
            "wan=wan1|wan|pppoe-wan|1|0|520000|ethernet|44"
        )
        self.assertEqual(res_save.returncode, 0, res_save.stderr)
        self.assertEqual(res_save.stdout.strip(), "ok")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.settings.sqm_packet_steering"), "1")
        self.assertEqual(self.sb.uci_get("sqm.wan1.packet_steering"), "1")
        self.assertEqual(self.sb.uci_get("network.globals.packet_steering"), "1")

    def test_20_quadcore_irq_rx_cpu3_and_rps_all_no_eth_clobber(self):
        """Valida IRQ Ethernet RX DMA no CPU3 (0x8) / TX no CPU1 (0x2), limpeza global de eth* em ark_hw_apply_rps_all e ark_hw_has_ingress_sqm"""
        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            for c in range(4):
                f.write(f"processor\t: {c}\n")
        with open(os.path.join(proc_dir, "interrupts"), "w") as f:
            f.write("           CPU0       CPU1       CPU2       CPU3\n")
            f.write(" 122:          0          0          0          0     GICv3 229 Level     15100000.ethernet\n")
            f.write(" 123:          0          0          0          0     GICv3 230 Level     15100000.ethernet\n")
            f.write(" 130:          0          0          0          0     GICv3 245 Level     mt7915e\n")
        for irq in (122, 123, 130):
            irq_dir = os.path.join(proc_dir, "irq", str(irq))
            os.makedirs(irq_dir, exist_ok=True)
            with open(os.path.join(irq_dir, "smp_affinity"), "w") as af:
                af.write("f\n")

        res_irq = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 4')
        self.assertEqual(res_irq.returncode, 0, res_irq.stderr)
        aff = {}
        for irq in (122, 123, 130):
            with open(os.path.join(proc_dir, "irq", str(irq), "smp_affinity")) as af:
                aff[irq] = af.read().strip()
        self.assertEqual(aff[122], "2")
        self.assertEqual(aff[123], "8")
        self.assertEqual(aff[130], "4")

        # Simula packet_steering nativo sujando eth0=4, eth1=4, eth1.100=4 antes de ark_hw_apply_rps_all
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1.100")
        for dev, dirty in (("eth0", "4"), ("eth1", "4"), ("eth1.100", "4"), ("pppoe-wan", "0"), ("lan1", "0"), ("phy1-ap0", "0")):
            q_dir = os.path.join(self.sb.sys_net, dev, "queues", "rx-0")
            os.makedirs(q_dir, exist_ok=True)
            with open(os.path.join(q_dir, "rps_cpus"), "w") as rf:
                rf.write(f"{dirty}\n")

        res_rps = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_rps_all')
        self.assertEqual(res_rps.returncode, 0, res_rps.stderr)
        rps_got = {}
        for dev in ("eth0", "eth1", "eth1.100", "pppoe-wan", "lan1", "phy1-ap0"):
            with open(os.path.join(self.sb.sys_net, dev, "queues", "rx-0", "rps_cpus")) as rf:
                rps_got[dev] = rf.read().strip()
        self.assertEqual(rps_got["eth0"], "0")
        self.assertEqual(rps_got["eth1"], "0")
        self.assertEqual(rps_got["eth1.100"], "0")
        self.assertEqual(rps_got["pppoe-wan"], "3")
        self.assertEqual(rps_got["lan1"], "3")
        self.assertEqual(rps_got["phy1-ap0"], "3")

        # Valida ark_hw_has_ingress_sqm com download=0 vs download>0
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=0")
        res_ing0 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; if ark_hw_has_ingress_sqm; then echo 1; else echo 0; fi')
        self.assertEqual(res_ing0.returncode, 0, res_ing0.stderr)
        self.assertEqual(res_ing0.stdout.strip(), "0")

        self.sb.uci_set("sqm.wan1.download=500000")
        res_ing1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; if ark_hw_has_ingress_sqm; then echo 1; else echo 0; fi')
        self.assertEqual(res_ing1.returncode, 0, res_ing1.stderr)
        self.assertEqual(res_ing1.stdout.strip(), "1")

    def test_21_x86_ryzen_irq_hwmon_and_usb_nic_tuning(self):
        """Valida afinidade CCD0 (eth0 + USB 2.5GbE xhci_hcd), termometria k10temp/hwmon e tuning r8152 em x86_64"""
        # 1. Termometria x86 via hwmon/k10temp sem thermal_zone + guarda termica amd-pstate-epp
        hwmon0 = os.path.join(self.sb.temp_dir, "sys", "class", "hwmon", "hwmon0")
        os.makedirs(hwmon0, exist_ok=True)
        with open(os.path.join(hwmon0, "name"), "w") as f:
            f.write("k10temp\n")
        with open(os.path.join(hwmon0, "temp1_input"), "w") as f:
            f.write("48500\n")

        pol0 = os.path.join(self.sb.temp_dir, "sys", "devices", "system", "cpu", "cpufreq", "policy0")
        os.makedirs(pol0, exist_ok=True)
        with open(os.path.join(pol0, "scaling_available_governors"), "w") as f:
            f.write("performance powersave\n")
        with open(os.path.join(pol0, "scaling_governor"), "w") as f:
            f.write("powersave\n")
        with open(os.path.join(pol0, "energy_performance_preference"), "w") as f:
            f.write("balance_performance\n")

        res_temp = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_max_thermal_mc; ark_hw_tune_cpufreq')
        self.assertEqual(res_temp.returncode, 0, res_temp.stderr)
        self.assertEqual(res_temp.stdout.strip(), "48500")
        with open(os.path.join(pol0, "scaling_governor")) as f:
            self.assertEqual(f.read().strip(), "performance")
        with open(os.path.join(pol0, "energy_performance_preference")) as f:
            self.assertEqual(f.read().strip(), "performance")

        # Eleva k10temp acima de 75 C -> auto deve recuar para powersave + balance_performance
        with open(os.path.join(hwmon0, "temp1_input"), "w") as f:
            f.write("78000\n")
        res_hot = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_cpufreq')
        self.assertEqual(res_hot.returncode, 0, res_hot.stderr)
        with open(os.path.join(pol0, "scaling_governor")) as f:
            self.assertEqual(f.read().strip(), "powersave")
        with open(os.path.join(pol0, "energy_performance_preference")) as f:
            self.assertEqual(f.read().strip(), "balance_performance")

        # 2. Afinidade IRQ em 24 threads (Ryzen 9 5900X): eth0 PCIe + eth1 USB 2.5GbE atras de xhci_hcd 0000:09:00.1
        eth0_dir = os.path.join(self.sb.sys_net, "eth0")
        eth1_dir = os.path.join(self.sb.sys_net, "eth1")
        os.makedirs(eth0_dir, exist_ok=True)
        os.makedirs(eth1_dir, exist_ok=True)
        os.symlink("../../../0000:08:00.0", os.path.join(eth0_dir, "device"))
        os.symlink("../../../0000:09:00.1/usb4/4-1/4-1:1.0", os.path.join(eth1_dir, "device"))

        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "interrupts"), "w") as f:
            f.write(
                "            CPU0       CPU1\n"
                "  78:         10          0   PCI-MSI 3145728-edge      0000:06:00.0 xhci_hcd\n"
                " 111:       5000          0   PCI-MSI 4718592-edge      0000:09:00.1 xhci_hcd\n"
                " 129:       8000          0   PCI-MSI 4194304-edge      eth0\n"
            )
        for irq in (78, 111, 129):
            idir = os.path.join(proc_dir, "irq", str(irq))
            os.makedirs(idir, exist_ok=True)
            with open(os.path.join(idir, "smp_affinity"), "w") as af:
                af.write("ffffff\n")

        res_irq = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 24')
        self.assertEqual(res_irq.returncode, 0, res_irq.stderr)
        with open(os.path.join(proc_dir, "irq", "78", "smp_affinity")) as af:
            self.assertEqual(af.read().strip(), "ffffff", "xhci_hcd sem NIC USB nao deve ser alterado")
        with open(os.path.join(proc_dir, "irq", "111", "smp_affinity")) as af:
            self.assertEqual(af.read().strip(), "2", "xhci_hcd da WAN USB 2.5G deve ir para CPU1 (CCD0)")
        with open(os.path.join(proc_dir, "irq", "129", "smp_affinity")) as af:
            self.assertEqual(af.read().strip(), "4", "eth0 PCIe deve ir para CPU2 (CCD0)")

        # 3. Auto-tuning de anel RX e coalescencia para NIC USB r8152 em host >= 512 MB RAM
        eth0_dev = os.path.join(self.sb.temp_dir, "sys", "devices", "pci_eth0")
        eth1_dev = os.path.join(self.sb.temp_dir, "sys", "devices", "usb_eth1")
        os.makedirs(eth0_dev, exist_ok=True)
        os.makedirs(eth1_dev, exist_ok=True)
        os.unlink(os.path.join(eth0_dir, "device"))
        os.unlink(os.path.join(eth1_dir, "device"))
        os.symlink(eth0_dev, os.path.join(eth0_dir, "device"))
        os.symlink(eth1_dev, os.path.join(eth1_dir, "device"))
        os.symlink("/sys/bus/pci/drivers/r8169", os.path.join(eth0_dev, "driver"))
        os.symlink("/sys/bus/usb/drivers/r8152", os.path.join(eth1_dev, "driver"))

        ethtool_log = os.path.join(self.sb.temp_dir, "ethtool.log")
        mock_ethtool = os.path.join(self.sb.bin_dir, "ethtool")
        with open(mock_ethtool, "w") as f:
            f.write(f"""#!/bin/sh
case "$1" in
  -g) printf 'Ring parameters for %s:\\nCurrent hardware settings:\\nRX:\\t\\t100\\nTX:\\t\\t100\\n' "$2" ;;
  -c) printf 'Coalesce parameters for %s:\\nrx-usecs: 1500\\ntx-usecs: 4000\\n' "$2" ;;
  *) printf '%s\\n' "$*" >> "{ethtool_log}" ;;
esac
""")
        os.chmod(mock_ethtool, 0o755)

        res_usb = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_usb_nic 49200000')
        self.assertEqual(res_usb.returncode, 0, res_usb.stderr)
        with open(ethtool_log) as f:
            calls = [ln.strip() for ln in f.read().splitlines() if ln.strip()]
        self.assertEqual(calls, ["-G eth1 rx 512", "-C eth1 rx-usecs 250"])

    def test_22_ipoe_wan_rps_bridge_lan_ccd0_xps_and_bql_guard(self):
        """Valida RPS IPoE (desacoplamento IFB), eth0 brport, confinamento CCD0 sem SMT, XPS 1:1, bulk nft e guarda BQL upload=0"""
        # 1. WAN IPoE (dhcp) mono-fila RX recebe RPS worker, enquanto PPPoE eth1 mantem rps=0
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        for dev in ("eth0", "eth1", "ifb4eth1", "pppoe-wan"):
            qdir = os.path.join(self.sb.sys_net, dev, "queues", "rx-0")
            os.makedirs(qdir, exist_ok=True)
            with open(os.path.join(qdir, "rps_cpus"), "w") as f:
                f.write("0\n")
        os.makedirs(os.path.join(self.sb.sys_net, "eth0", "brport"), exist_ok=True)

        res_ipoe = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; '
            'wlist="$(ark_hw_list_wan_phys_devs)"; '
            'echo "eth1=$(ark_hw_compute_rps_target eth1 4 0 "$wlist")"; '
            'echo "eth0=$(ark_hw_compute_rps_target eth0 4 0 "$wlist")"'
        )
        self.assertEqual(res_ipoe.returncode, 0, res_ipoe.stderr)
        vals = dict(ln.split("=", 1) for ln in res_ipoe.stdout.strip().splitlines() if "=" in ln)
        self.assertEqual(vals["eth1"], "7", "WAN IPoE mono-fila deve usar RPS worker para desacoplar IFB")
        self.assertEqual(vals["eth0"], "7", "eth0 escrava de bridge (brport) deve usar RPS LAN")

        # 2. Topologia Ryzen Multi-CCD + SMT (24 CPUs, CCD0=0-5,12-17): RPS confinado aos cores fisicos CCD0 (0,3,4,5 -> 0x39)
        cpu_base = os.path.join(self.sb.temp_dir, "sys", "devices", "system", "cpu")
        c0_l3 = os.path.join(cpu_base, "cpu0", "cache", "index3")
        os.makedirs(c0_l3, exist_ok=True)
        with open(os.path.join(c0_l3, "shared_cpu_list"), "w") as f:
            f.write("0-5,12-17\n")
        for c in range(6):
            topo = os.path.join(cpu_base, f"cpu{c}", "topology")
            os.makedirs(topo, exist_ok=True)
            with open(os.path.join(topo, "thread_siblings_list"), "w") as f:
                f.write(f"{c},{c+12}\n")
        for c in range(12, 18):
            topo = os.path.join(cpu_base, f"cpu{c}", "topology")
            os.makedirs(topo, exist_ok=True)
            with open(os.path.join(topo, "thread_siblings_list"), "w") as f:
                f.write(f"{c-12},{c}\n")

        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            for c in range(24):
                f.write(f"processor\t: {c}\n")
        os.makedirs(os.path.join(self.sb.sys_net, "pppoe-wan", "queues", "rx-0"), exist_ok=True)
        for q in range(6):
            qdir = os.path.join(self.sb.sys_net, "ifb4pppoe-wan", "queues", f"tx-{q}")
            os.makedirs(qdir, exist_ok=True)
            with open(os.path.join(qdir, "xps_cpus"), "w") as f:
                f.write("0\n")

        res_ccd0 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_rps_all')
        self.assertEqual(res_ccd0.returncode, 0, res_ccd0.stderr)
        with open(os.path.join(self.sb.sys_net, "eth1", "queues", "rx-0", "rps_cpus")) as f:
            self.assertEqual(f.read().strip(), "39", "CCD0 sem SMT em 24 threads (0,3,4,5) deve gerar mascara 39")
        with open(os.path.join(self.sb.sys_net, "eth0", "queues", "rx-0", "rps_cpus")) as f:
            self.assertEqual(f.read().strip(), "39")

        # XPS deve distribuir as 6 filas TX do IFB entre CPUs 0..23 sem erro e nao ficar em 0
        xps_vals = []
        for q in range(6):
            with open(os.path.join(self.sb.sys_net, "ifb4pppoe-wan", "queues", f"tx-{q}", "xps_cpus")) as f:
                xps_vals.append(f.read().strip())
        self.assertEqual(len(set(xps_vals)), 6)
        self.assertNotIn("0", xps_vals)

        # 3. Guarda BQL: download-only (upload=0) nao deve elevar limit_min para 524288
        bql_dir = os.path.join(self.sb.sys_net, "eth1", "queues", "tx-0", "byte_queue_limits")
        os.makedirs(bql_dir, exist_ok=True)
        with open(os.path.join(bql_dir, "limit_min"), "w") as f:
            f.write("0\n")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=eth1")
        self.sb.uci_set("sqm.wan1.download=500000")
        self.sb.uci_set("sqm.wan1.upload=0")
        res_bql = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_gaming_ports_and_bql')
        self.assertEqual(res_bql.returncode, 0, res_bql.stderr)
        with open(os.path.join(bql_dir, "limit_min")) as f:
            self.assertEqual(f.read().strip(), "0")

        # 4. Bulk Detection e Anti-Sequestro CS4 em 15-ark-dscp-priority.nft
        nft_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "root", "etc", "nftables.d", "15-ark-dscp-priority.nft")
        with open(nft_path, encoding="utf-8") as f:
            nft_txt = f.read()
        self.assertIn("ark_bulk_v4", nft_txt)
        self.assertIn("ark_bulk_v6", nft_txt)
        self.assertIn("Evict Elephant from Voice Tin", nft_txt)
        self.assertIn("Evict Elephant from Video Tin", nft_txt)

    def test_23_disable_power_saving_by_default_and_preserve_usb_storage(self):
        """Valida desativacao padrao de economia de energia (PCIe ASPM, USB NICs/hubs, Wi-Fi PS, EEE) preservando SSD/HD USB."""
        base = self.sb.temp_dir
        aspm_dir = os.path.join(base, "sys", "module", "pcie_aspm", "parameters")
        pci_net_pow = os.path.join(base, "sys", "bus", "pci", "devices", "0000:07:00.0", "power")
        pci_net_lnk = os.path.join(base, "sys", "bus", "pci", "devices", "0000:07:00.0", "link")
        eth0_pow = os.path.join(self.sb.sys_net, "eth0", "device", "power")
        eth1_dir = os.path.join(self.sb.sys_net, "eth1")
        phy1_dir = os.path.join(self.sb.sys_net, "phy1-ap0", "wireless")
        usb1_pow = os.path.join(base, "sys", "bus", "usb", "devices", "usb1", "power")
        usb41_net = os.path.join(base, "sys", "bus", "usb", "devices", "4-1", "4-1:1.0", "net", "eth1")
        usb41_pow = os.path.join(base, "sys", "bus", "usb", "devices", "4-1", "power")
        usb64_sub = os.path.join(base, "sys", "bus", "usb", "devices", "6-4", "6-4:1.0")
        usb64_pow = os.path.join(base, "sys", "bus", "usb", "devices", "6-4", "power")
        mod_dir = os.path.join(base, "etc", "modules.d")
        for d in (aspm_dir, pci_net_pow, pci_net_lnk, eth0_pow, eth1_dir, phy1_dir, usb1_pow, usb41_net, usb41_pow, usb64_sub, usb64_pow, mod_dir):
            os.makedirs(d, exist_ok=True)

        with open(os.path.join(aspm_dir, "policy"), "w") as f:
            f.write("default\n")
        with open(os.path.join(base, "sys", "bus", "pci", "devices", "0000:07:00.0", "class"), "w") as f:
            f.write("0x028000\n")
        with open(os.path.join(pci_net_pow, "control"), "w") as f:
            f.write("auto\n")
        with open(os.path.join(pci_net_lnk, "l1_aspm"), "w") as f:
            f.write("1\n")
        with open(os.path.join(eth0_pow, "control"), "w") as f:
            f.write("auto\n")

        with open(os.path.join(base, "sys", "bus", "usb", "devices", "usb1", "bDeviceClass"), "w") as f:
            f.write("09\n")
        with open(os.path.join(usb1_pow, "control"), "w") as f:
            f.write("auto\n")
        with open(os.path.join(usb1_pow, "autosuspend_delay_ms"), "w") as f:
            f.write("2000\n")

        with open(os.path.join(base, "sys", "bus", "usb", "devices", "4-1", "bDeviceClass"), "w") as f:
            f.write("00\n")
        with open(os.path.join(usb41_pow, "control"), "w") as f:
            f.write("auto\n")
        with open(os.path.join(usb41_pow, "autosuspend_delay_ms"), "w") as f:
            f.write("2000\n")

        with open(os.path.join(base, "sys", "bus", "usb", "devices", "6-4", "bDeviceClass"), "w") as f:
            f.write("00\n")
        with open(os.path.join(usb64_sub, "bInterfaceClass"), "w") as f:
            f.write("08\n")
        with open(os.path.join(usb64_pow, "control"), "w") as f:
            f.write("auto\n")

        with open(os.path.join(mod_dir, "iwlwifi"), "w") as f:
            f.write("iwlwifi\niwlmvm\n")
        with open(os.path.join(mod_dir, "99-ark-iwlmvm-lowlat"), "w") as f:
            f.write("options iwlmvm power_scheme=1\n")

        iw_log = os.path.join(base, "iw_calls.log")
        ethtool_log = os.path.join(base, "ethtool_calls.log")
        iw_bin = os.path.join(self.sb.bin_dir, "iw")
        eth_bin = os.path.join(self.sb.bin_dir, "ethtool")
        with open(iw_bin, "w") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{iw_log}"\n')
        os.chmod(iw_bin, 0o755)
        with open(eth_bin, "w") as f:
            f.write(
                '#!/bin/sh\n'
                f'echo "$*" >> "{ethtool_log}"\n'
                'if [ "$1" = "--show-eee" ]; then\n'
                '  if [ "$2" = "eth0" ]; then echo "EEE status: enabled - inactive"; else echo "EEE status: disabled"; fi\n'
                'fi\n'
            )
        os.chmod(eth_bin, 0o755)

        # Opt-in power_save='1' deve manter tudo em no-op
        self.sb.uci_set("equipe_dashboard.tuning=settings")
        self.sb.uci_set("equipe_dashboard.tuning.power_save=1")
        res_skip = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_disable_power_saving')
        self.assertEqual(res_skip.returncode, 0, res_skip.stderr)
        with open(os.path.join(aspm_dir, "policy")) as f:
            self.assertEqual(f.read().strip(), "default")
        self.assertFalse(os.path.exists(iw_log))

        # Padrao (tuning.power_save=0 ou ausente): deve desativar todas as economias de energia de rede
        self.sb.uci_set("equipe_dashboard.tuning.power_save=0")
        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_disable_power_saving')
        self.assertEqual(res.returncode, 0, res.stderr)

        with open(os.path.join(aspm_dir, "policy")) as f:
            self.assertEqual(f.read().strip(), "performance")
        with open(os.path.join(pci_net_pow, "control")) as f:
            self.assertEqual(f.read().strip(), "on")
        with open(os.path.join(pci_net_lnk, "l1_aspm")) as f:
            self.assertEqual(f.read().strip(), "0")
        with open(os.path.join(eth0_pow, "control")) as f:
            self.assertEqual(f.read().strip(), "on")
        with open(os.path.join(usb1_pow, "control")) as f:
            self.assertEqual(f.read().strip(), "on")
        with open(os.path.join(usb1_pow, "autosuspend_delay_ms")) as f:
            self.assertEqual(f.read().strip(), "-1")
        with open(os.path.join(usb41_pow, "control")) as f:
            self.assertEqual(f.read().strip(), "on")
        with open(os.path.join(usb41_pow, "autosuspend_delay_ms")) as f:
            self.assertEqual(f.read().strip(), "-1")
        with open(os.path.join(usb64_pow, "control")) as f:
            self.assertEqual(f.read().strip(), "auto", "SSD/HD USB (classe 08) nao deve ser alterado pelo tuning de rede")

        self.assertFalse(os.path.exists(os.path.join(mod_dir, "99-ark-iwlmvm-lowlat")))
        with open(os.path.join(mod_dir, "iwlwifi")) as f:
            mod_txt = f.read()
        self.assertIn("iwlwifi power_save=0", mod_txt)
        self.assertIn("iwlmvm power_scheme=1", mod_txt)

        with open(iw_log) as f:
            self.assertIn("dev phy1-ap0 set power_save off", f.read())
        with open(ethtool_log) as f:
            eth_calls = f.read()
        self.assertIn("--set-eee eth0 eee off", eth_calls)
        self.assertNotIn("--set-eee eth1", eth_calls)

    def test_24_split_gso_gro_caps_and_pppoe_no_dead_ethtool(self):
        """Valida separacao de ip link set (kernels <= 6.2), remocao de ethtool morto em pppoe* e xps em sfp*."""
        base = self.sb.temp_dir
        ip_log = os.path.join(base, "ip_caps.log")
        eth_log = os.path.join(base, "ethtool_caps.log")
        ip_bin = os.path.join(self.sb.bin_dir, "ip")
        eth_bin = os.path.join(self.sb.bin_dir, "ethtool")
        with open(ip_bin, "w", encoding="utf-8") as f:
            f.write(
                '#!/bin/sh\n'
                f'echo "$*" >> "{ip_log}"\n'
                'case "$*" in\n'
                '  *gro_ipv4_max_size*|*gso_ipv4_max_size*|*gro_max_size*) exit 2 ;;\n'
                'esac\n'
                'exit 0\n'
            )
        os.chmod(ip_bin, 0o755)
        with open(eth_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{eth_log}"\nexit 0\n')
        os.chmod(eth_bin, 0o755)

        for dev in ("pppoe-wan", "eth1"):
            d = os.path.join(self.sb.sys_net, dev)
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "gro_flush_timeout"), "w") as f:
                f.write("250000\n")
            with open(os.path.join(d, "napi_defer_hard_irqs"), "w") as f:
                f.write("20\n")

        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=500000")
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; '
            'ark_hw_apply_iface_latency pppoe-wan; ark_hw_apply_iface_latency eth1'
        )
        self.assertEqual(res.returncode, 0, res.stderr)

        with open(ip_log, encoding="utf-8") as f:
            ip_lines = [ln.strip() for ln in f.read().splitlines() if ln.strip()]
        self.assertIn("link set dev pppoe-wan txqueuelen 128", ip_lines)
        self.assertIn("link set dev pppoe-wan gso_max_size 16384", ip_lines)
        self.assertFalse(any("pppoe-wan gro_max_size" in ln for ln in ip_lines))
        self.assertFalse(any("pppoe-wan gro_ipv4_max_size" in ln for ln in ip_lines))
        self.assertIn("link set dev eth1 txqueuelen 1000", ip_lines)
        self.assertIn("link set dev eth1 gso_max_size 16384", ip_lines)
        self.assertFalse(os.path.exists(eth_log), "ethtool nao deve ser chamado sob ARK_ROOT em apply_iface_latency nem em pppoe*")

        # sfp* multi-fila deve receber 1:1 XPS em ark_hw_apply_xps_all
        proc_dir = os.path.join(base, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))
        for q in range(2):
            qd = os.path.join(self.sb.sys_net, "sfp0", "queues", f"tx-{q}")
            os.makedirs(qd, exist_ok=True)
            with open(os.path.join(qd, "xps_cpus"), "w") as f:
                f.write("0\n")
        res_xps = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_xps_all')
        self.assertEqual(res_xps.returncode, 0, res_xps.stderr)
        with open(os.path.join(self.sb.sys_net, "sfp0", "queues", "tx-0", "xps_cpus")) as f:
            self.assertEqual(f.read().strip(), "5")
        with open(os.path.join(self.sb.sys_net, "sfp0", "queues", "tx-1", "xps_cpus")) as f:
            self.assertEqual(f.read().strip(), "a")

    def test_25_pppoe_parent_rxhash_sync_and_restore(self):
        """Valida desativacao de rxhash HW no pai fisico de PPPoE com RPS != 0, guarda [fixed] e restauracao."""
        base = self.sb.temp_dir
        eth_log = os.path.join(base, "ethtool_rxhash.log")
        eth_bin = os.path.join(self.sb.bin_dir, "ethtool")
        with open(eth_bin, "w", encoding="utf-8") as f:
            f.write(
                '#!/bin/sh\n'
                f'echo "$*" >> "{eth_log}"\n'
                'if [ "$1" = "-k" ]; then\n'
                '  if [ "$2" = "eth2" ]; then\n'
                '    echo "receive-hashing: on [fixed]"\n'
                '  else\n'
                '    echo "receive-hashing: on"\n'
                '  fi\n'
                'fi\n'
                'exit 0\n'
            )
        os.chmod(eth_bin, 0o755)

        for dev in ("eth1", "eth1.10", "eth2"):
            os.makedirs(os.path.join(self.sb.sys_net, dev, "queues", "rx-0"), exist_ok=True)
        pppoe1_rx = os.path.join(self.sb.sys_net, "pppoe-wan", "queues", "rx-0")
        pppoe2_rx = os.path.join(self.sb.sys_net, "pppoe-wan2", "queues", "rx-0")
        os.makedirs(pppoe1_rx, exist_ok=True)
        os.makedirs(pppoe2_rx, exist_ok=True)
        with open(os.path.join(pppoe1_rx, "rps_cpus"), "w") as f:
            f.write("3\n")
        with open(os.path.join(pppoe2_rx, "rps_cpus"), "w") as f:
            f.write("3\n")

        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1.10")
        self.sb.uci_set("network.wan2.proto=pppoe")
        self.sb.uci_set("network.wan2.device=eth2")

        res1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_sync_pppoe_parent_rxhash')
        self.assertEqual(res1.returncode, 0, res1.stderr)
        saved_file = os.path.join(base, "tmp", "ark_rxhash_eth1.saved")
        self.assertTrue(os.path.isfile(saved_file))
        with open(saved_file) as f:
            self.assertEqual(f.read().strip(), "on")
        self.assertFalse(os.path.exists(os.path.join(base, "tmp", "ark_rxhash_eth2.saved")))
        with open(eth_log) as f:
            calls1 = f.read()
        self.assertIn("-K eth1 rxhash off", calls1)
        self.assertNotIn("-K eth2 rxhash off", calls1)

        # Ao sair de PPPoE (ou zerar rps_cpus), deve restaurar rxhash on e limpar .saved
        self.sb.uci_set("network.wan.proto=dhcp")
        res2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_sync_pppoe_parent_rxhash')
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertFalse(os.path.exists(saved_file))
        with open(eth_log) as f:
            calls2 = f.read()
        self.assertIn("-K eth1 rxhash on", calls2)

    def test_26_pppoe_hotplug_98_ifup_and_ifdown_orphan_cleanup(self):
        """Valida limpeza de ifb4pppoe-* orfa no ifdown e fluxo serializado de ifup em 98-ark-hardware-tune."""
        base = self.sb.temp_dir
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hotplug_98 = os.path.join(repo_root, "root", "etc", "hotplug.d", "iface", "98-ark-hardware-tune")
        ip_log = os.path.join(base, "hp98_ip.log")
        tc_log = os.path.join(base, "hp98_tc.log")

        ip_bin = os.path.join(self.sb.bin_dir, "ip")
        tc_bin = os.path.join(self.sb.bin_dir, "tc")
        with open(ip_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{ip_log}"\nexit 0\n')
        os.chmod(ip_bin, 0o755)
        with open(tc_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{tc_log}"\nexit 0\n')
        os.chmod(tc_bin, 0o755)

        proc_dir = os.path.join(base, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))

        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=300000")

        # 1. ifdown com pppoe-wan ausente e ifb4pppoe-wan orfa -> deve remover ifb4pppoe-wan
        import shutil
        shutil.rmtree(os.path.join(self.sb.sys_net, "pppoe-wan"), ignore_errors=True)
        ifb_dir = os.path.join(self.sb.sys_net, "ifb4pppoe-wan")
        os.makedirs(os.path.join(ifb_dir, "queues", "rx-0"), exist_ok=True)
        res_down = self.sb.run_sh(
            f'ACTION=ifdown INTERFACE=wan DEVICE=pppoe-wan sh "{hotplug_98}"'
        )
        self.assertEqual(res_down.returncode, 0, res_down.stderr)
        with open(tc_log) as f:
            self.assertIn("qdisc del dev ifb4pppoe-wan root", f.read())
        with open(ip_log) as f:
            ip_down = f.read()
        self.assertIn("link set dev ifb4pppoe-wan down", ip_down)
        self.assertIn("link del dev ifb4pppoe-wan", ip_down)

        # 2. ifup serializado -> reaplica latencia em pppoe-wan + ifb4pppoe-wan e RPS
        ppp_dir = os.path.join(self.sb.sys_net, "pppoe-wan")
        os.makedirs(os.path.join(ppp_dir, "queues", "rx-0"), exist_ok=True)
        with open(os.path.join(ppp_dir, "gro_flush_timeout"), "w") as f:
            f.write("250000\n")
        with open(os.path.join(ppp_dir, "queues", "rx-0", "rps_cpus"), "w") as f:
            f.write("0\n")

        res_up = self.sb.run_sh(
            f'ARK_HOTPLUG_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan sh "{hotplug_98}"'
        )
        self.assertEqual(res_up.returncode, 0, res_up.stderr)
        with open(os.path.join(ppp_dir, "gro_flush_timeout")) as f:
            self.assertEqual(f.read().strip(), "0")
        # 4-core wired-only + single-queue ingress SQM (ifb4pppoe-wan): isola pppoe-wan na CPU2 (mask 4)
        # evitando CPU0, CPU1 (Eth TX NAPI/IRQ 122) e CPU3 (Eth RX NAPI/IRQ 123) sem root_lock bouncing.
        with open(os.path.join(ppp_dir, "queues", "rx-0", "rps_cpus")) as f:
            self.assertEqual(f.read().strip(), "4")
        with open(ip_log) as f:
            ip_up = f.read()
        self.assertIn("link set dev pppoe-wan gso_max_size 16384", ip_up)
        self.assertIn("link set dev ifb4pppoe-wan txqueuelen 1000", ip_up)

        # Com SQM desativado no ifup, pppoe-wan retorna para RPS multi-fluxo (CPU0+CPU1+CPU2 = 7)
        self.sb.uci_set("sqm.wan1.enabled=0")
        res_up_nosqm = self.sb.run_sh(
            f'ARK_HOTPLUG_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan sh "{hotplug_98}"'
        )
        self.assertEqual(res_up_nosqm.returncode, 0, res_up_nosqm.stderr)
        with open(os.path.join(ppp_dir, "queues", "rx-0", "rps_cpus")) as f:
            self.assertEqual(f.read().strip(), "7")

    def test_27_ipq_real_ppe_evidence_mtk_ppe_and_fullcone_guard(self):
        """Valida exigencia de evidencia real de PPE em IPQ, debugfs mtk_ppe e bloqueio de flow_offloading sob Full Cone."""
        base = self.sb.temp_dir
        sysinfo = os.path.join(base, "tmp", "sysinfo")
        os.makedirs(sysinfo, exist_ok=True)
        with open(os.path.join(sysinfo, "board_name"), "w") as f:
            f.write("acer,predator-connect-t7\n")
        with open(os.path.join(sysinfo, "model"), "w") as f:
            f.write("Acer Predator Connect T7 (IPQ5332)\n")

        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")

        # 1. IPQ5332 sem evidencia real de PPE/NSS no kernel -> hw_offload_capable=False, flow_offloading_hw=0
        info_no_ppe = json.loads(self.sb.run_control("system-hardware-info").stdout)
        self.assertEqual(info_no_ppe["silicon"]["class"], "qualcomm_ipq")
        self.assertFalse(info_no_ppe["silicon"]["hw_offload_capable"])
        tune_no_ppe = json.loads(self.sb.run_control("system-hardware-auto-tune").stdout)
        self.assertTrue(tune_no_ppe["ok"])
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # 2. Com evidencia real de kernel qca_nss_ppe -> hw_offload_capable=True
        os.makedirs(os.path.join(base, "sys", "module", "qca_nss_ppe"), exist_ok=True)
        info_with_ppe = json.loads(self.sb.run_control("system-hardware-info").stdout)
        self.assertTrue(info_with_ppe["silicon"]["hw_offload_capable"])

        # 3. Debugfs /sys/kernel/debug/mtk_ppe/entries detectado em telemetria de offload
        mtk_ppe_dir = os.path.join(base, "sys", "kernel", "debug", "mtk_ppe")
        os.makedirs(mtk_ppe_dir, exist_ok=True)
        with open(os.path.join(mtk_ppe_dir, "entries"), "w") as f:
            f.write("0001 BND IPv4 ...\n0002 UNB IPv4 ...\n")
        res_tel = self.sb.run_sh(
            '. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_collect_offload_telemetry; '
            'echo "$ARK_PPE_PRESENT|$ARK_PPE_BOUND_FLOWS|$ARK_PPE_UNBOUND_FLOWS"'
        )
        self.assertEqual(res_tel.returncode, 0, res_tel.stderr)
        self.assertEqual(res_tel.stdout.strip(), "true|1|1")

        # 4. Full Cone (einat / nft_fullcone) bloqueia auto-ativacao de flow_offloading em system-hardware-auto-tune
        self.sb.uci_set("einat.global=einat")
        self.sb.uci_set("einat.global.enabled=1")
        tune_fc = json.loads(self.sb.run_control("system-hardware-auto-tune").stdout)
        self.assertTrue(tune_fc["ok"])
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")
        self.assertIn("Full Cone", tune_fc.get("offload_reason", ""))

    def test_28_hybrid_flow_offload_nft_generation_and_exclusions(self):
        """Valida geracao de ark-hybrid-offload.nft (marcas 0xa0/0xa2/0x88, >262144B, escravos br-lan, sem flags offload) e exclusoes."""
        base = self.sb.temp_dir
        nft_file = os.path.join(base, "tmp", "ark-hybrid-offload.nft")
        os.makedirs(os.path.join(self.sb.sys_net, "eth1.10"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "lan1"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "phy1-ap2"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "phy1-ap1"), exist_ok=True)
        brif_dir = os.path.join(self.sb.sys_net, "br-lan", "brif")
        os.makedirs(brif_dir, exist_ok=True)
        for slave in ("lan1", "phy1-ap2"):
            open(os.path.join(brif_dir, slave), "w").close()
        guest_brif = os.path.join(self.sb.sys_net, "br-guest", "brif")
        os.makedirs(guest_brif, exist_ok=True)
        open(os.path.join(guest_brif, "phy1-ap1"), "w").close()
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1.10")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=1")

        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(os.path.isfile(nft_file), "ark-hybrid-offload.nft deve ser gerado")
        with open(nft_file, encoding="utf-8") as f:
            nft_txt = f.read()
        self.assertIn("delete table inet ark_hybrid_ft", nft_txt)
        self.assertIn("table inet ark_hybrid_ft", nft_txt)
        self.assertIn("flowtable ark_ft", nft_txt)
        self.assertIn("hook ingress priority 0;", nft_txt)
        self.assertIn('"eth1.10"', nft_txt)
        self.assertIn('"eth1"', nft_txt)
        self.assertIn('"br-lan"', nft_txt)
        self.assertIn('"lan1"', nft_txt)
        # P0-2 roaming safety: Wi-Fi VIFs excluded by default, br-guest excluded (S2)
        self.assertNotIn('"phy1-ap2"', nft_txt)
        self.assertNotIn('"phy1-ap1"', nft_txt)
        self.assertNotIn("flags offload", nft_txt)
        self.assertIn("type filter hook forward priority filter + 5; policy accept;", nft_txt)
        self.assertNotIn("priority filter - 5", nft_txt)
        self.assertIn("ct state != established return", nft_txt)
        self.assertIn("ct mark & 0x000000ff != 0x00000000 ct mark & 0x000000ff != 0x00000080 return", nft_txt)
        self.assertIn("ip dscp != cs0 return", nft_txt)
        self.assertIn("ip6 dscp != cs0 return", nft_txt)
        self.assertIn("tcp flags & (syn | fin | rst) != 0 return", nft_txt)
        self.assertIn("meta l4proto { tcp, udp } ct reply bytes > 262144 ct reply avgpkt > 700 counter flow add @ark_ft", nft_txt)

        # Opt-in hybrid_ft_wifi_direct=1 inclui phy1-ap2 explicitamente
        self.sb.uci_set("equipe_perf.settings.hybrid_ft_wifi_direct=1")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        with open(nft_file, encoding="utf-8") as f:
            self.assertIn('"phy1-ap2"', f.read())
        self.sb.uci_set("equipe_perf.settings.hybrid_ft_wifi_direct=0")

        # Exclusao 1: Full Cone
        self.sb.uci_set("firewall.@defaults[0].fullcone=1")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        self.assertFalse(os.path.exists(nft_file))
        self.sb.uci_set("firewall.@defaults[0].fullcone=0")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        self.assertTrue(os.path.isfile(nft_file))

        # Exclusao 2: mwan3 >= 2 WANs
        self.sb.uci_set("mwan3.wan2.enabled=1")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        self.assertFalse(os.path.exists(nft_file))
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        self.assertTrue(os.path.isfile(nft_file))

        # Exclusao 3: limite de banda por dispositivo (L2-P0-101: chaves reais limit_enabled/limit_down/limit_up)
        self.sb.uci_set("equipe_devices.dev1=device")
        self.sb.uci_set("equipe_devices.dev1.limit_enabled=1")
        self.sb.uci_set("equipe_devices.dev1.limit_down=50000")
        self.assertEqual(self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload').returncode, 0)
        self.assertFalse(os.path.exists(nft_file))

    def test_29_rps_hotplug_90_single_core_pppoe_disable_ipv6(self):
        """Valida que 90-ark-rps-tune aplica disable_ipv6=1 nos pais PPPoE mesmo em roteadores 1-core."""
        base = self.sb.temp_dir
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hp90 = os.path.join(repo_root, "root", "etc", "hotplug.d", "net", "90-ark-rps-tune")

        proc_dir = os.path.join(base, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            f.write("processor\t: 0\n")

        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1.10")
        for dev in ("eth1.10", "eth1"):
            d = os.path.join(proc_dir, "sys", "net", "ipv6", "conf", dev)
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "disable_ipv6"), "w") as f:
                f.write("0\n")

        res = self.sb.run_sh(f'ACTION=add INTERFACE=eth1.10 sh "{hp90}"')
        self.assertEqual(res.returncode, 0, res.stderr)
        for dev in ("eth1.10", "eth1"):
            with open(os.path.join(proc_dir, "sys", "net", "ipv6", "conf", dev, "disable_ipv6")) as f:
                self.assertEqual(f.read().strip(), "1")

    def test_30_hybrid_flow_offload_smart_autogate_and_cutoff(self):
        """Valida ark_sqm_hybrid_cutoff_kbps e Auto-Gate desativando flowtable <= cutoff e ativando acima ou com force."""
        base = self.sb.temp_dir
        nft_file = os.path.join(base, "tmp", "ark-hybrid-offload.nft")
        proc_dir = os.path.join(base, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        cpuinfo = os.path.join(proc_dir, "cpuinfo")

        def write_cpu(cores, cpu_part=None):
            lines = []
            for idx in range(cores):
                lines.append(f"processor\t: {idx}")
                if cpu_part:
                    lines.append(f"CPU part\t: {cpu_part}")
            with open(cpuinfo, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")

        def get_cut(arch, cores, cpu_part=None):
            write_cpu(cores, cpu_part)
            r = self.sb.run_sh(
                f'ARK_TEST_ARCH={arch}; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sqm_hybrid_cutoff_kbps'
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            return r.stdout.strip()

        self.assertEqual(get_cut("mips", 1), "60000")
        self.assertEqual(get_cut("mipsel", 4), "150000")
        self.assertEqual(get_cut("armv7l", 1), "80000")
        self.assertEqual(get_cut("armv7l", 2), "200000")
        self.assertEqual(get_cut("armv7l", 4), "250000")
        self.assertEqual(get_cut("aarch64", 2, "0xd03"), "250000")
        self.assertEqual(get_cut("aarch64", 4, "0xd03"), "400000")
        self.assertEqual(get_cut("aarch64", 4, "0xd0b"), "850000")
        self.assertEqual(get_cut("x86_64", 4), "2000000")
        self.assertEqual(get_cut("aarch64", 8, "0xd03"), "2000000")

        # Override via UCI
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.hybrid_cutoff_kbps=550000")
        self.assertEqual(get_cut("aarch64", 4, "0xd03"), "550000")
        self.sb.run_sh("uci -q delete equipe_perf.settings.hybrid_cutoff_kbps || true")

        # Auto-Gate on Filogic 830 (aarch64, 4x Cortex-A53 0xd03 => cutoff 400000)
        write_cpu(4, "0xd03")
        os.makedirs(os.path.join(self.sb.sys_net, "eth1"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "lan1"), exist_ok=True)
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=300000")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=auto")

        # 300 Mbps <= 400 Mbps => CAKE Puro (sem flowtable)
        r_low = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_low.returncode, 0, r_low.stderr)
        self.assertFalse(os.path.exists(nft_file), "<= cutoff deve manter CAKE Puro sem ark_hybrid_ft")

        # 700 Mbps down / 300 Mbps up => Ativa flowtable seletiva APENAS para download (ct reply)
        self.sb.uci_set("sqm.wan1.download=700000")
        self.sb.uci_set("sqm.wan1.upload=300000")
        r_hi = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_hi.returncode, 0, r_hi.stderr)
        self.assertTrue(os.path.isfile(nft_file), "> cutoff deve ativar ark_hybrid_ft automaticamente")
        with open(nft_file, encoding="utf-8") as f:
            nft_dl_only = f.read()
        self.assertIn("ct reply bytes > 262144 ct reply avgpkt > 700", nft_dl_only)
        self.assertNotIn("ct original bytes > 262144", nft_dl_only, "upload <= cutoff nao deve gerar regra ct original")

        # 720 Mbps down / 720 Mbps up (ex.: fibra simetrica 800/800) => Ativa bidirecional (ct reply + ct original)
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=720000")
        r_sym = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_sym.returncode, 0, r_sym.stderr)
        with open(nft_file, encoding="utf-8") as f:
            nft_bidir = f.read()
        self.assertIn("ct reply bytes > 262144 ct reply avgpkt > 700 counter flow add @ark_ft", nft_bidir)
        self.assertIn("ct original bytes > 262144 ct original avgpkt > 700 counter flow add @ark_ft", nft_bidir)

        # 300 Mbps down / 600 Mbps up => Ativa apenas upload (ct original)
        self.sb.uci_set("sqm.wan1.download=300000")
        self.sb.uci_set("sqm.wan1.upload=600000")
        r_ul = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_ul.returncode, 0, r_ul.stderr)
        with open(nft_file, encoding="utf-8") as f:
            nft_ul_only = f.read()
        self.assertNotIn("ct reply bytes > 262144", nft_ul_only)
        self.assertIn("ct original bytes > 262144 ct original avgpkt > 700 counter flow add @ark_ft", nft_ul_only)

        # 300 Mbps com force => Ativa bidirecional independente do cutoff
        self.sb.uci_set("sqm.wan1.download=300000")
        self.sb.uci_set("sqm.wan1.upload=300000")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=force")
        r_force = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_force.returncode, 0, r_force.stderr)
        self.assertTrue(os.path.isfile(nft_file), "force deve ativar ark_hybrid_ft independente do cutoff")
        with open(nft_file, encoding="utf-8") as f:
            nft_force = f.read()
        self.assertIn("ct reply bytes > 262144 ct reply avgpkt > 700 counter flow add @ark_ft", nft_force)
        self.assertIn("ct original bytes > 262144 ct original avgpkt > 700 counter flow add @ark_ft", nft_force)

    def test_31_hybrid_flow_offload_port_swap_25g_to_lan_and_arbitrary_names(self):
        """Valida descoberta dinamica sem eth1 fixo: 2.5G (eth1) -> br-lan + lan1.200 WAN, e x86/swconfig enp2s0 + eth0.1."""
        base = self.sb.temp_dir
        nft_file = os.path.join(base, "tmp", "ark-hybrid-offload.nft")
        brif_dir = os.path.join(self.sb.sys_net, "br-lan", "brif")
        os.makedirs(brif_dir, exist_ok=True)

        # Cenario 1: usuario moveu porta 2.5G (eth1) para LAN e promoveu lan1.200 para WAN
        for dev in ("eth1", "lan1", "lan1.200"):
            os.makedirs(os.path.join(self.sb.sys_net, dev), exist_ok=True)
        open(os.path.join(brif_dir, "eth1"), "w").close()
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=lan1.200")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("sqm.wan1.download=800000")
        self.sb.uci_set("equipe_perf.settings=perf")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=force")

        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertTrue(os.path.isfile(nft_file))
        with open(nft_file, encoding="utf-8") as f:
            txt1 = f.read()
        for expected in ('"br-lan"', '"eth1"', '"lan1.200"', '"lan1"'):
            self.assertIn(expected, txt1)

        # Cenario 2: nomes arbitrarios x86/swconfig (WAN enp2s0 + LAN VLAN eth0.1 -> pai fisico eth0)
        for dev in ("enp2s0", "eth0", "eth0.1"):
            os.makedirs(os.path.join(self.sb.sys_net, dev), exist_ok=True)
        open(os.path.join(brif_dir, "eth0.1"), "w").close()
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=enp2s0")

        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        with open(nft_file, encoding="utf-8") as f:
            txt2 = f.read()
        for expected in ('"enp2s0"', '"eth0.1"', '"eth0"'):
            self.assertIn(expected, txt2)

    def test_32_priority_devices_nft_ct_mark_sync(self):
        """Valida P0-4: ark_sync_priority_devices_nft persiste MACs priorizados em ct mark (prerouting mangle - 6)."""
        base = self.sb.temp_dir
        prio_nft = os.path.join(base, "tmp", "ark-prio-devices.nft")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33=rule")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.src_mac=AA:11:BB:22:CC:33")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.set_dscp=AF41")
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.enabled=1")

        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_priority_devices_nft')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertTrue(os.path.isfile(prio_nft))
        with open(prio_nft, encoding="utf-8") as f:
            txt = f.read()
        self.assertIn("table inet ark_prio_devices", txt)
        self.assertIn("priority mangle - 6", txt)
        self.assertIn('ether saddr aa:11:bb:22:cc:33 ct mark & 0x00000080 == 0 ip dscp set af41 ct mark set (ct mark & 0xffffff00) | 0x000000a2', txt)
        self.assertIn('ether saddr aa:11:bb:22:cc:33 ct mark & 0x00000080 == 0 ip6 dscp set af41 ct mark set (ct mark & 0xffffff00) | 0x000000a2', txt)

        # Desativar regra limpa o arquivo
        self.sb.uci_set("firewall.ark_priority_aa11bb22cc33.enabled=0")
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_priority_devices_nft')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertFalse(os.path.exists(prio_nft))

    def test_33_wifi_aql_5_widths_and_hotplug_guest_ignore(self):
        """Valida matriz AQL/AQM 5 larguras (20/40/80/160/320 MHz), VI<=BE, wifi6_accel=0 e hotplug 98 ignorando guest."""
        base = self.sb.temp_dir
        dbg = os.path.join(base, "sys", "kernel", "debug", "ieee80211")
        for idx, (band, ht) in enumerate([
            ("2g", "HE20"),
            ("5g", "HE40"),
            ("5g", "HE80"),
            ("5g", "HE160"),
            ("6g", "EHT320"),
        ]):
            pdir = os.path.join(dbg, f"phy{idx}")
            os.makedirs(pdir, exist_ok=True)
            for fname in ("aql_enable", "airtime_flags", "aql_threshold", "aql_txq_limit", "aqm"):
                with open(os.path.join(pdir, fname), "w", encoding="utf-8") as f:
                    f.write("")
            self.sb.uci_set(f"wireless.radio{idx}=wifi-device")
            self.sb.uci_set(f"wireless.radio{idx}.band={band}")
            self.sb.uci_set(f"wireless.radio{idx}.htmode={ht}")

        proc_dir = os.path.join(base, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "meminfo"), "w", encoding="utf-8") as f:
            f.write("MemTotal:       1010036 kB\n")

        # Captura todas as escritas em aqm/aql_txq_limit validando os valores finais e a regra VI <= BE
        r = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_wifi_aql sqm')
        self.assertEqual(r.returncode, 0, r.stderr)

        expected_thr = ["6000", "3600", "3000", "3000", "4200"]
        expected_q = ["fq_quantum 300", "fq_quantum 300", "fq_quantum 300", "fq_quantum 1200", "fq_quantum 1200"]
        for idx, (exp_t, exp_q) in enumerate(zip(expected_thr, expected_q)):
            pdir = os.path.join(dbg, f"phy{idx}")
            with open(os.path.join(pdir, "aql_threshold"), encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), exp_t, f"phy{idx} threshold mismatch")
            with open(os.path.join(pdir, "aqm"), encoding="utf-8") as f:
                self.assertEqual(f.read().strip(), exp_q, f"phy{idx} fq_quantum mismatch")

        # wifi6_accel=0 deve pular escrita no modo sqm
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=0")
        with open(os.path.join(dbg, "phy2", "aql_threshold"), "w", encoding="utf-8") as f:
            f.write("99999\n")
        r_off = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_wifi_aql sqm')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        with open(os.path.join(dbg, "phy2", "aql_threshold"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "99999")

        # 98-ark-hardware-tune deve ignorar interface guest / phy1-ap1 (exit 0 sem disparar ark-hardware-tune)
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hotplug_98 = os.path.join(repo_root, "root", "etc", "hotplug.d", "iface", "98-ark-hardware-tune")
        res_guest = self.sb.run_sh(f'ACTION=ifup INTERFACE=guest DEVICE=phy1-ap1 sh "{hotplug_98}"')
        self.assertEqual(res_guest.returncode, 0, res_guest.stderr)

    def test_34_hardware_tune_rmem_wmem_tcp_turbo_and_profile_gigabit_alignment(self):
        """Valida rmem_max/wmem_max no ark-hardware-tune, preservacao no tcp_turbo=1 e iqdisc_opts Gigabit no profile."""
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        tune_script = os.path.join(repo_root, "root", "etc", "init.d", "ark-hardware-tune")
        with open(tune_script, encoding="utf-8") as f:
            tune_txt = f.read()
        self.assertIn('sysctl -q -w "net.core.rmem_max=$tcp_buf"', tune_txt)
        self.assertIn('sysctl -q -w "net.core.wmem_max=$tcp_buf"', tune_txt)

        # Em roteador High-Spec ja com 16MB/10000/ecn=2, tcp_turbo=1 nao pode rebaixar para 8MB/5000/ecn=1
        proc_core = os.path.join(self.sb.temp_dir, "proc", "sys", "net", "core")
        proc_ipv4 = os.path.join(self.sb.temp_dir, "proc", "sys", "net", "ipv4")
        os.makedirs(proc_core, exist_ok=True)
        os.makedirs(proc_ipv4, exist_ok=True)
        for p, val in [
            (os.path.join(proc_core, "rmem_max"), "16777216\n"),
            (os.path.join(proc_core, "wmem_max"), "16777216\n"),
            (os.path.join(proc_core, "netdev_max_backlog"), "10000\n"),
            (os.path.join(proc_ipv4, "tcp_ecn"), "2\n"),
        ]:
            with open(p, "w", encoding="utf-8") as f:
                f.write(val)
        res_tt = self.sb.run_control("wan-optimize-set", "iface=wan", "tcp_turbo=1")
        self.assertEqual(res_tt.returncode, 0, res_tt.stderr)
        perf_conf = os.path.join(self.sb.temp_dir, "etc", "sysctl.d", "99-ark-performance.conf")
        with open(perf_conf, encoding="utf-8") as f:
            perf_txt = f.read()
        self.assertIn("net.core.rmem_max=16777216", perf_txt)
        self.assertIn("net.core.wmem_max=16777216", perf_txt)
        self.assertIn("net.core.netdev_max_backlog=10000", perf_txt)
        self.assertIn("net.ipv4.tcp_ecn=2", perf_txt)

        # Limpeza de arquivos orfaos em /etc/sysctl.d via ark_post_upgrade_hygiene
        sysctl_d = os.path.join(self.sb.temp_dir, "etc", "sysctl.d")
        orphan_ct = os.path.join(sysctl_d, "99-ark-conntrack-max.conf")
        orphan_new = os.path.join(sysctl_d, "99-ark-conntrack.conf.apk-new")
        with open(orphan_ct, "w", encoding="utf-8") as f:
            f.write("net.netfilter.nf_conntrack_max=262144\n")
        with open(orphan_new, "w", encoding="utf-8") as f:
            f.write("# apk-new\n")
        r_hyg = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_post_upgrade_hygiene fix')
        self.assertEqual(r_hyg.returncode, 0, r_hyg.stderr)
        self.assertFalse(os.path.exists(orphan_ct))
        self.assertFalse(os.path.exists(orphan_new))

        # profile gamer em plano Gigabit deve manter besteffort flows (sem rebaixar para diffserv4 rtt 100ms)
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=900000")
        self.sb.uci_set("sqm.wan1.upload=460000")
        res_prof = self.sb.run_control("profile", "gamer")
        self.assertEqual(res_prof.returncode, 0, res_prof.stderr)
        iq_after = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("besteffort flows", iq_after)

    def test_35_quadcore_sqm_rps_isolation_napi_pairing_and_late_hotplug(self):
        """Valida isolamento RPS 4-core sob CAKE fila unica, pareamento IRQ/NAPI mtk_eth e hotplug tardio."""
        import shutil

        base = self.sb.temp_dir
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        hotplug_90 = os.path.join(repo_root, "root", "etc", "hotplug.d", "net", "90-ark-rps-tune")
        hotplug_98 = os.path.join(repo_root, "root", "etc", "hotplug.d", "iface", "98-ark-hardware-tune")

        proc_dir = os.path.join(base, "proc")
        irq_dir = os.path.join(proc_dir, "irq")
        os.makedirs(irq_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w", encoding="utf-8") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))

        # Layout real MT7986A: 3 IRQs mtk_eth (TX=122, RX=123, mac=130) + 1 Wi-Fi mt7915e (119), sem RSS (apenas rx-0)
        with open(os.path.join(proc_dir, "interrupts"), "w", encoding="utf-8") as f:
            f.write(
                "119:   1000   2000   3000   4000  GICv3 245 Level     mt7915e\n"
                "122:  50000      0      0      0  GICv3 229 Level     15100000.ethernet\n"
                "123:      0  60000      0      0  GICv3 230 Level     15100000.ethernet\n"
                "130:    900      0      0      0  GICv3 243 Level     mtk_eth\n"
            )
        for irq_n in ("119", "122", "123", "130"):
            d = os.path.join(irq_dir, irq_n)
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "smp_affinity"), "w", encoding="utf-8") as f:
                f.write("f\n")

        for dev in ("eth0", "eth1", "lan1", "pppoe-wan", "ifb4pppoe-wan"):
            os.makedirs(os.path.join(self.sb.sys_net, dev, "queues", "rx-0"), exist_ok=True)
            os.makedirs(os.path.join(self.sb.sys_net, dev, "queues", "tx-0"), exist_ok=True)
        phy0_dir = os.path.join(self.sb.sys_net, "phy0-ap0")
        os.makedirs(os.path.join(phy0_dir, "queues", "rx-0"), exist_ok=True)
        os.makedirs(os.path.join(phy0_dir, "wireless"), exist_ok=True)
        with open(os.path.join(phy0_dir, "operstate"), "w", encoding="utf-8") as f:
            f.write("up\n")

        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.globals.packet_steering=1")

        # --- Parte A: RPS 4-core com wifi_active=1 ---
        # A1: SQM bidirecional fila unica (download>0, upload>0): pppoe-wan->2 (CPU1), lan1/phy0-ap0->1 (CPU0)
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=500000")
        self.sb.uci_set("sqm.wan1.upload=250000")
        r_a1 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'printf "%s %s %s\\n" '
            '"$(ark_hw_compute_rps_target pppoe-wan 4 1 eth1)" '
            '"$(ark_hw_compute_rps_target lan1 4 1 eth1)" '
            '"$(ark_hw_compute_rps_target phy0-ap0 4 1 eth1)"'
        )
        self.assertEqual(r_a1.stdout.strip(), "2 1 1")

        # A2: Apenas Upload SQM (download=0, upload=250000): pppoe-wan preserva 3, lan1 isola em 1
        self.sb.uci_set("sqm.wan1.download=0")
        r_a2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'printf "%s %s\\n" '
            '"$(ark_hw_compute_rps_target pppoe-wan 4 1 eth1)" '
            '"$(ark_hw_compute_rps_target lan1 4 1 eth1)"'
        )
        self.assertEqual(r_a2.stdout.strip(), "3 1")

        # A3: SQM desligado: tudo retorna para RPS multi-fluxo 3 (CPU0+CPU1)
        self.sb.uci_set("sqm.wan1.enabled=0")
        r_a3 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'printf "%s %s %s\\n" '
            '"$(ark_hw_compute_rps_target pppoe-wan 4 1 eth1)" '
            '"$(ark_hw_compute_rps_target lan1 4 1 eth1)" '
            '"$(ark_hw_compute_rps_target phy0-ap0 4 1 eth1)"'
        )
        self.assertEqual(r_a3.stdout.strip(), "3 3 3")

        # --- Parte B: Pareamento deterministico NAPI + bloqueio de falso RSS em 3 IRQs mtk_eth (wired-only) ---
        shutil.rmtree(phy0_dir, ignore_errors=True)
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=500000")
        r_wired = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'printf "%s %s\\n" '
            '"$(ark_hw_compute_rps_target pppoe-wan 4 0 eth1)" '
            '"$(ark_hw_compute_rps_target lan1 4 0 eth1)"'
        )
        self.assertEqual(r_wired.stdout.strip(), "4 1")

        taskset_log = os.path.join(base, "taskset.log")
        ps_bin = os.path.join(self.sb.bin_dir, "ps")
        ts_bin = os.path.join(self.sb.bin_dir, "taskset")
        with open(ps_bin, "w", encoding="utf-8") as f:
            f.write(
                "#!/bin/sh\n"
                "cat <<'EOF'\n"
                "  PID USER       VSZ STAT COMMAND\n"
                "  440 root         0 SW   [napi/mtk_eth-6]\n"
                "  439 root         0 SW   [napi/mtk_eth-5]\n"
                "  501 root         0 SW   [napi/phy0-7]\n"
                "  502 root         0 SW<  [mt76-tx phy0]\n"
                "EOF\n"
            )
        os.chmod(ps_bin, 0o755)
        with open(ts_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{taskset_log}"\nexit 0\n')
        os.chmod(ts_bin, 0o755)

        r_irq = self.sb.run_sh(
            'ARK_HW_TEST_TASKSET=1; export ARK_HW_TEST_TASKSET; '
            '. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/hw-tune.sh"; '
            'ark_hw_tune_irq_affinity 4'
        )
        self.assertEqual(r_irq.returncode, 0, r_irq.stderr)
        aff = {}
        for irq_n in ("119", "122", "123", "130"):
            with open(os.path.join(irq_dir, irq_n, "smp_affinity"), encoding="utf-8") as f:
                aff[irq_n] = f.read().strip()
        # Mesmo com wifi_active=0 (wired-only), 3 IRQs single-RX mtk_eth nao espalha IRQ 123 em CPU2 (mask 4)!
        self.assertEqual(aff["122"], "2")
        self.assertEqual(aff["123"], "8")
        self.assertEqual(aff["130"], "2")
        self.assertEqual(aff["119"], "4")
        with open(taskset_log, encoding="utf-8") as f:
            ts_lines = f.read().splitlines()
        # Mesmo com [napi/mtk_eth-6] antes no ps, ordenacao por sufixo garante -5->mask 2 e -6->mask 8
        self.assertIn("-p 2 439", ts_lines)
        self.assertIn("-p 8 440", ts_lines)
        self.assertIn("-p 4 501", ts_lines)
        self.assertIn("-p 1 502", ts_lines)

        # --- Parte C: Hotplug tardio Wi-Fi (90-ark-rps-tune) e PPPoE proto fallback (98-ark-hardware-tune) ---
        os.makedirs(os.path.join(phy0_dir, "queues", "rx-0"), exist_ok=True)
        os.makedirs(os.path.join(phy0_dir, "wireless"), exist_ok=True)
        with open(os.path.join(phy0_dir, "operstate"), "w", encoding="utf-8") as f:
            f.write("up\n")
        for irq_n, val in (("119", "f\n"), ("122", "9\n")):
            with open(os.path.join(irq_dir, irq_n, "smp_affinity"), "w", encoding="utf-8") as f:
                f.write(val)
        open(taskset_log, "w", encoding="utf-8").close()

        r_hp90 = self.sb.run_sh(
            f'ARK_HOTPLUG_SYNC=1 ARK_HW_TEST_TASKSET=1 ACTION=add INTERFACE=phy0-ap0 sh "{hotplug_90}"'
        )
        self.assertEqual(r_hp90.returncode, 0, r_hp90.stderr)
        with open(os.path.join(irq_dir, "119", "smp_affinity"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "4")
        with open(os.path.join(irq_dir, "122", "smp_affinity"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "9")  # scope=wifi nao toca IRQ Ethernet
        with open(taskset_log, encoding="utf-8") as f:
            ts_hp90 = f.read().splitlines()
        self.assertIn("-p 4 501", ts_hp90)
        self.assertIn("-p 1 502", ts_hp90)
        self.assertFalse(any("439" in ln or "440" in ln for ln in ts_hp90))

        # 98-ark-hardware-tune ifup com DEVICE=eth1 mas network.wan.proto=pppoe + sysfs pppoe-wan deve repinar NAPI eth
        open(taskset_log, "w", encoding="utf-8").close()
        r_hp98 = self.sb.run_sh(
            f'ARK_HOTPLUG_SYNC=1 ARK_HW_TEST_TASKSET=1 ACTION=ifup INTERFACE=wan DEVICE=eth1 sh "{hotplug_98}"'
        )
        self.assertEqual(r_hp98.returncode, 0, r_hp98.stderr)
        with open(os.path.join(irq_dir, "122", "smp_affinity"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "2")
        with open(taskset_log, encoding="utf-8") as f:
            ts_hp98 = f.read().splitlines()
        self.assertIn("-p 2 439", ts_hp98)
        self.assertIn("-p 8 440", ts_hp98)

    def test_36_4core_rss_wifi_3cpu_spread_rxhash_guard_and_lan_rps_spread(self):
        """Valida: (a) 4-core RSS+Wi-Fi espalha 4 IRQs ETH em 3 nucleos (CPU1,3,0) isolando CPU2;
        (b) ark_hw_sync_pppoe_parent_rxhash preserva rxhash em NIC RSS (rx-1);
        (c) equipe_perf.settings.lan_rps_spread controla RPS de lan* em 4-core."""
        base = self.sb.temp_dir
        proc_dir = os.path.join(base, "proc")
        irq_dir = os.path.join(proc_dir, "irq")
        os.makedirs(irq_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w", encoding="utf-8") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))

        # Simula MT7986A com patch RSS 4 aneis (rx-0..rx-3) + Wi-Fi ativo
        for q in range(4):
            os.makedirs(os.path.join(self.sb.sys_net, "eth1", "queues", f"rx-{q}"), exist_ok=True)
        phy0_dir = os.path.join(self.sb.sys_net, "phy0-ap0")
        os.makedirs(os.path.join(phy0_dir, "wireless"), exist_ok=True)
        with open(os.path.join(phy0_dir, "operstate"), "w", encoding="utf-8") as f:
            f.write("up\n")
        with open(os.path.join(proc_dir, "interrupts"), "w", encoding="utf-8") as f:
            f.write("           CPU0       CPU1       CPU2       CPU3\n")
            f.write("119: 10 0 0 0 GICv3 245 mt7915e\n")
            for idx, irq_n in enumerate((221, 222, 223, 224)):
                f.write(f"{irq_n}: 10 0 0 0 GICv3 {189+idx} 15100000.ethernet\n")
                d = os.path.join(irq_dir, str(irq_n))
                os.makedirs(d, exist_ok=True)
                with open(os.path.join(d, "smp_affinity"), "w", encoding="utf-8") as af:
                    af.write("f\n")
        os.makedirs(os.path.join(irq_dir, "119"), exist_ok=True)
        with open(os.path.join(irq_dir, "119", "smp_affinity"), "w", encoding="utf-8") as af:
            af.write("f\n")

        r_irq = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 4')
        self.assertEqual(r_irq.returncode, 0, r_irq.stderr)
        eth_aff = []
        for i in (221, 222, 223, 224):
            with open(os.path.join(irq_dir, str(i), "smp_affinity"), encoding="utf-8") as af:
                eth_aff.append(af.read().strip())
        with open(os.path.join(irq_dir, "119", "smp_affinity"), encoding="utf-8") as af:
            wifi_aff = af.read().strip()
        self.assertEqual(wifi_aff, "4")  # CPU2 isolada para Wi-Fi
        self.assertEqual(eth_aff, ["2", "8", "1", "2"])  # 3 cores (CPU1, CPU3, CPU0) sem colidir CPU2

        # (b) rxhash guard: eth1 tem rx-1 -> NAO desliga rxhash mesmo com pppoe-wan RPS ativo
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        os.makedirs(os.path.join(self.sb.sys_net, "pppoe-wan", "queues", "rx-0"), exist_ok=True)
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "queues", "rx-0", "rps_cpus"), "w", encoding="utf-8") as f:
            f.write("2\n")
        fake_bin = os.path.join(base, "bin_rxhash_rss")
        os.makedirs(fake_bin, exist_ok=True)
        eth_log = os.path.join(base, "ethtool_rxhash_rss.log")
        et_path = os.path.join(fake_bin, "ethtool")
        with open(et_path, "w", encoding="utf-8") as f:
            f.write(f"""#!/bin/sh
printf '%s\\n' "$*" >> "{eth_log}"
if [ "$1" = "-k" ]; then
    echo "receive-hashing: on"
fi
exit 0
""")
        os.chmod(et_path, 0o755)
        r_rxh = self.sb.run_sh(f'PATH="{fake_bin}:$PATH"; . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_sync_pppoe_parent_rxhash')
        self.assertEqual(r_rxh.returncode, 0, r_rxh.stderr)
        self.assertFalse(os.path.exists(os.path.join(base, "tmp", "ark_rxhash_eth1.saved")))
        calls = open(eth_log, encoding="utf-8").read() if os.path.exists(eth_log) else ""
        self.assertNotIn("-K eth1 rxhash off", calls)

        # (c) lan_rps_spread sob SQM upload mono-fila em 4-core
        os.makedirs(os.path.join(self.sb.sys_net, "lan1", "queues", "rx-0"), exist_ok=True)
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=640000")
        self.sb.uci_set("sqm.wan1.upload=640000")
        self.sb.uci_set("equipe_perf.settings=performance")
        r_lan = self.sb.run_sh('''
. "$ARK_LIB_DIR/hw-tune.sh"
echo "auto=$(ark_hw_compute_rps_target lan1 4 1 eth1)"
uci -q set equipe_perf.settings.lan_rps_spread=1
echo "spread1_wifi=$(ark_hw_compute_rps_target lan1 4 1 eth1)"
echo "spread1_wired=$(ark_hw_compute_rps_target lan1 4 0 eth1)"
uci -q set equipe_perf.settings.lan_rps_spread=0
echo "spread0=$(ark_hw_compute_rps_target lan1 4 0 eth1)"
''')
        self.assertEqual(r_lan.returncode, 0, r_lan.stderr)
        lv = dict(line.split("=", 1) for line in r_lan.stdout.strip().splitlines())
        self.assertEqual(lv["auto"], "1")
        self.assertEqual(lv["spread1_wifi"], "3")
        self.assertEqual(lv["spread1_wired"], "7")
        self.assertEqual(lv["spread0"], "1")

    def test_37_egress_dscp_wash_netdev_and_intentional_mark_0x01000000(self):
        """Valida Tier 1 Wi-Fi A+: ark_egress_wash netdev, bit 0x01000000 em DSCP intencional e iw_qos_map_set em AP clone."""
        base = self.sb.temp_dir
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        wash_nft = os.path.join(base, "tmp", "ark-egress-wash.nft")
        hyb_nft = os.path.join(base, "tmp", "ark-hybrid-offload.nft")

        os.makedirs(os.path.join(self.sb.sys_net, "eth1"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "br-lan", "brif"), exist_ok=True)
        for port in ("lan1", "lan2", "lan3"):
            os.makedirs(os.path.join(self.sb.sys_net, port), exist_ok=True)
            os.symlink(os.path.join(self.sb.sys_net, "br-lan"), os.path.join(self.sb.sys_net, port, "master"))
            os.symlink(os.path.join(self.sb.sys_net, port), os.path.join(self.sb.sys_net, "br-lan", "brif", port))
        os.makedirs(os.path.join(base, "sbin"), exist_ok=True)
        fw4_bin = os.path.join(base, "sbin", "fw4")
        with open(fw4_bin, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(fw4_bin, 0o755)

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=558000")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=force")

        r_on = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertTrue(os.path.isfile(hyb_nft))
        self.assertTrue(os.path.isfile(wash_nft))
        with open(wash_nft, encoding="utf-8") as f:
            wtxt = f.read()
        self.assertIn("table netdev ark_egress_wash", wtxt)
        self.assertIn("type filter hook egress devices = {", wtxt)
        self.assertIn('"br-lan"', wtxt)
        self.assertIn('"lan1"', wtxt)
        self.assertNotIn('"eth1"', wtxt)
        self.assertIn("meta mark & 0x01000000 == 0 ip dscp != cs0 counter ip dscp set cs0", wtxt)
        self.assertIn("meta mark & 0x01000000 == 0 ip6 dscp != cs0 counter ip6 dscp set cs0", wtxt)

        # Desligar hybrid_flow_offload limpa ark-egress-wash.nft junto com ark-hybrid-offload.nft
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=0")
        r_off = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertFalse(os.path.exists(hyb_nft))
        self.assertFalse(os.path.exists(wash_nft))

        # 15-ark-dscp-priority.nft, ark_gaming_ports e ark_prio_devices carimbam 0x01000000
        with open(os.path.join(repo_root, "root", "etc", "nftables.d", "15-ark-dscp-priority.nft"), encoding="utf-8") as f:
            dscp_txt = f.read()
        self.assertGreaterEqual(dscp_txt.count("meta mark set meta mark | 0x01000000"), 40)
        # Regras de wash para cs0 nao devem receber 0x01000000
        for ln in dscp_txt.splitlines():
            if "ip dscp set cs0" in ln or "ip6 dscp set cs0" in ln:
                self.assertNotIn("0x01000000", ln)

        # ark_prio_devices carimba 0x01000000
        self.sb.uci_set("firewall.ark_priority_112233445566=rule")
        self.sb.uci_set("firewall.ark_priority_112233445566.src_mac=11:22:33:44:55:66")
        self.sb.uci_set("firewall.ark_priority_112233445566.set_dscp=CS4")
        self.sb.uci_set("firewall.ark_priority_112233445566.enabled=1")
        r_pr = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_priority_devices_nft')
        self.assertEqual(r_pr.returncode, 0, r_pr.stderr)
        with open(os.path.join(base, "tmp", "ark-prio-devices.nft"), encoding="utf-8") as f:
            self.assertEqual(f.read().count("meta mark set meta mark | 0x01000000"), 2)

        # _ark_sat_apply_ap_iface sincroniza iw_qos_map_set respeitando wifi6_accel
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=1")
        r_sat1 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/wifi.sh"; _ark_sat_apply_ap_iface ark_clone_5g_2 radio1 5g TestSSID TestPass123 psk2 1 0 a1b2 0')
        self.assertEqual(r_sat1.returncode, 0, r_sat1.stderr)
        self.assertEqual(
            self.sb.uci_get("wireless.ark_clone_5g_2.iw_qos_map_set"),
            "0,0,8,1,48,0,56,0,2,16,1,1,255,255,18,22,24,38,40,40,44,46,255,255",
        )
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=0")
        r_sat0 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/wifi.sh"; _ark_sat_apply_ap_iface ark_clone_5g_2 radio1 5g TestSSID TestPass123 psk2 1 0 a1b2 0')
        self.assertEqual(r_sat0.returncode, 0, r_sat0.stderr)
        self.assertIsNone(self.sb.uci_get("wireless.ark_clone_5g_2.iw_qos_map_set"))

    def test_38_hybrid_wifi_sqm_mode_and_zero_bloat_wifi_dl_rate(self):
        """Valida Option B (T2-1) + SQM dedicado no Wi-Fi zero-bloat (ark_wifi_tag 0x02000000 -> ct mark 0x01000000 + tc change ifb4)."""
        base = self.sb.temp_dir
        tag_nft = os.path.join(base, "tmp", "ark-wifi-tag.nft")
        hyb_nft = os.path.join(base, "tmp", "ark-hybrid-offload.nft")
        state_f = os.path.join(base, "tmp", "ark_hybrid_wifi_cake.state")
        tc_log = os.path.join(base, "tmp", "tc_calls.log")
        tc_rate = os.path.join(base, "tmp", "tc_cur_rate.txt")

        os.makedirs(os.path.join(self.sb.sys_net, "eth1"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "ifb4pppoe-wan"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "br-lan", "brif"), exist_ok=True)
        for port in ("lan1", "phy1-ap0"):
            os.makedirs(os.path.join(self.sb.sys_net, port), exist_ok=True)
            os.symlink(os.path.join(self.sb.sys_net, "br-lan"), os.path.join(self.sb.sys_net, port, "master"))
            os.symlink(os.path.join(self.sb.sys_net, port), os.path.join(self.sb.sys_net, "br-lan", "brif", port))
        os.makedirs(os.path.join(base, "sbin"), exist_ok=True)
        fw4_bin = os.path.join(base, "sbin", "fw4")
        with open(fw4_bin, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(fw4_bin, 0o755)

        with open(tc_rate, "w", encoding="utf-8") as f:
            f.write("720Mbit\n")
        mock_bin = os.path.join(base, "mock_bin")
        os.makedirs(mock_bin, exist_ok=True)
        tc_bin = os.path.join(mock_bin, "tc")
        with open(tc_bin, "w", encoding="utf-8") as f:
            f.write(
                "#!/bin/sh\n"
                f"echo \"$*\" >> '{tc_log}'\n"
                "if [ \"$1\" = 'qdisc' ] && [ \"$2\" = 'show' ]; then\n"
                f"  r=\"$(cat '{tc_rate}' 2>/dev/null || echo 720Mbit)\"\n"
                "  echo \"qdisc cake 800a: root refcnt 2 bandwidth $r besteffort flows nonat wash split-gso ingress rtt 100ms raw overhead 44 mpu 64 memlimit 64Mb\"\n"
                "  exit 0\n"
                "fi\n"
                "if [ \"$1\" = 'qdisc' ] && [ \"$2\" = 'change' ]; then\n"
                "  while [ $# -gt 0 ]; do\n"
                "    if [ \"$1\" = 'bandwidth' ]; then\n"
                f"      printf '%s\\n' \"$2\" > '{tc_rate}'\n"
                "      break\n"
                "    fi\n"
                "    shift\n"
                "  done\n"
                "  exit 0\n"
                "fi\n"
                "exit 0\n"
            )
        os.chmod(tc_bin, 0o755)

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=558000")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=settings")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=force")
        self.sb.uci_set("equipe_perf.settings.hybrid_wifi_mode=fast")

        # 1. Default fast mode: no ark-wifi-tag.nft and no 0x01000000 exclusion in ark_selective_offload
        r_fast = self.sb.run_sh(f'PATH="{mock_bin}:$PATH"; export PATH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_fast.returncode, 0, r_fast.stderr)
        self.assertTrue(os.path.isfile(hyb_nft))
        self.assertFalse(os.path.exists(tag_nft))
        self.assertFalse(os.path.exists(state_f))
        with open(hyb_nft, encoding="utf-8") as f:
            self.assertNotIn("0x01000000", f.read())

        # 2. Switch via standalone sqm-save-v2 to hybrid_wifi_mode=sqm + hybrid_wifi_dl_kbps=650000
        r_save = self.sb.run_control("sqm-save-v2", "hybrid_wifi_mode=sqm", "hybrid_wifi_dl_kbps=650000")
        self.assertEqual(r_save.returncode, 0, r_save.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.hybrid_wifi_mode"), "sqm")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.hybrid_wifi_dl_kbps"), "650000")

        r_audit = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(r_audit.returncode, 0, r_audit.stderr)
        audit_j = json.loads(r_audit.stdout)
        self.assertEqual(audit_j.get("hybrid_wifi_mode"), "sqm")
        self.assertEqual(audit_j.get("hybrid_wifi_dl_kbps"), 650000)

        r_sqm = self.sb.run_sh(f'PATH="{mock_bin}:$PATH"; export PATH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_sqm.returncode, 0, r_sqm.stderr)
        self.assertTrue(os.path.isfile(tag_nft))
        with open(tag_nft, encoding="utf-8") as f:
            ttxt = f.read()
        self.assertIn("table netdev ark_wifi_tag", ttxt)
        self.assertIn('"phy1-ap0"', ttxt)
        self.assertIn("meta mark set meta mark | 0x02000000", ttxt)
        with open(hyb_nft, encoding="utf-8") as f:
            htxt = f.read()
        self.assertIn("chain ark_wifi_ct_tag", htxt)
        self.assertIn("meta mark & 0x02000000 != 0 ct mark & 0x01000000 == 0 ct mark set ct mark | 0x01000000", htxt)
        self.assertIn("ct mark & 0x01000000 != 0 return", htxt)
        self.assertTrue(os.path.isfile(state_f))
        with open(tc_log, encoding="utf-8") as f:
            self.assertIn("qdisc change dev ifb4pppoe-wan root cake bandwidth 650000Kbit", f.read())

        # 3. Revert back to hybrid_wifi_mode=fast: tears down ark-wifi-tag.nft and restores 720000Kbit
        self.sb.uci_set("equipe_perf.settings.hybrid_wifi_mode=fast")
        r_rev = self.sb.run_sh(f'PATH="{mock_bin}:$PATH"; export PATH; . "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_rev.returncode, 0, r_rev.stderr)
        self.assertFalse(os.path.exists(tag_nft))
        self.assertFalse(os.path.exists(state_f))
        with open(tc_log, encoding="utf-8") as f:
            self.assertIn("qdisc change dev ifb4pppoe-wan root cake bandwidth 720000Kbit", f.read())

    def test_39_ark_custom_kernel_sfo_post_ifb_nat64_doctor_netwatch_and_ab_toggle(self):
        """Dual-profile test (Stock vs ARK Custom Kernel): SFO post-IFB on pppoe-wan, sysfs sync, Wi-Fi tag auto-off, NAT64 guard, NetWatch L3, Doctor SW vs HW, A/B toggle."""
        base = self.sb.temp_dir
        hyb_nft = os.path.join(base, "tmp", "ark-hybrid-offload.nft")
        tag_nft = os.path.join(base, "tmp", "ark-wifi-tag.nft")
        sfo_mk = os.path.join(base, "tmp", "ark-hybrid-sfo-post-ifb.active")
        sqm_compat = os.path.join(base, "sys", "module", "nf_flow_table", "parameters", "sqm_compat")
        nf_ingress = os.path.join(base, "sys", "module", "ifb", "parameters", "nf_ingress")
        direct_xmit = os.path.join(base, "sys", "module", "ifb", "parameters", "direct_xmit")
        dsa_gro = os.path.join(base, "sys", "module", "mtk_eth", "parameters", "dsa_gro")
        rx_dim = os.path.join(base, "sys", "module", "mtk_eth", "parameters", "rx_dim_max_us")
        ark_caps = os.path.join(base, "sys", "kernel", "ark_caps")

        for d in (
            os.path.join(self.sb.sys_net, "eth1", "statistics"),
            os.path.join(self.sb.sys_net, "pppoe-wan", "statistics"),
            os.path.join(self.sb.sys_net, "ifb4pppoe-wan", "queues", "tx-0"),
            os.path.join(self.sb.sys_net, "ifb4pppoe-wan", "queues", "tx-1"),
            os.path.join(self.sb.sys_net, "br-lan", "brif"),
            os.path.join(self.sb.sys_net, "lan1"),
            os.path.join(self.sb.sys_net, "phy1-ap0", "phy80211"),
            os.path.dirname(sqm_compat),
            os.path.dirname(nf_ingress),
            os.path.dirname(dsa_gro),
            os.path.dirname(ark_caps),
            os.path.join(base, "sys", "module", "sch_cake_mq"),
            os.path.join(base, "proc", "sys", "kernel"),
            os.path.join(base, "etc", "apk", "repositories.d"),
        ):
            os.makedirs(d, exist_ok=True)
        for p in ("lan1", "phy1-ap0"):
            open(os.path.join(self.sb.sys_net, "br-lan", "brif", p), "w").close()
        with open(os.path.join(base, "proc", "cpuinfo"), "w", encoding="utf-8") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))
        with open(os.path.join(base, "proc", "sys", "kernel", "osrelease"), "w", encoding="utf-8") as f:
            f.write("6.12.112\n")
        with open(sqm_compat, "w", encoding="utf-8") as f:
            f.write("0\n")
        with open(nf_ingress, "w", encoding="utf-8") as f:
            f.write("0\n")
        with open(direct_xmit, "w", encoding="utf-8") as f:
            f.write("0\n")
        with open(dsa_gro, "w", encoding="utf-8") as f:
            f.write("0\n")
        with open(rx_dim, "w", encoding="utf-8") as f:
            f.write("40\n")
        with open(ark_caps, "w", encoding="utf-8") as f:
            f.write("ark_rev=2\ncake_mq_701_03=1\nsfo_post_ifb=1\nsfo_bridger_999_714=1\npppoe_rcu=1\nmtk_wan_tx_mq=1\nmtk_wan_tx_queues=4\nmtk_dsa_gro=1\nprofile=ark-25.12\n")
        with open(os.path.join(base, "proc", "stat"), "w", encoding="utf-8") as f:
            f.write("cpu  100 0 100 800 0 0 0 0\ncpu0 30 0 10 160 0 0 0 0\ncpu1 20 0 10 170 0 0 0 0\ncpu2 10 0 0 190 0 0 0 0\ncpu3 40 0 80 80 0 0 0 0\n")

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=720000")
        self.sb.uci_set("sqm.wan1.upload=558000")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("equipe_perf.settings=settings")
        self.sb.uci_set("equipe_perf.settings.hybrid_flow_offload=auto")
        self.sb.uci_set("equipe_perf.settings.hybrid_wifi_mode=sqm")

        # 1. Custom Kernel auto mode: attaches pppoe-wan (NOT eth1), 65536 threshold, sysfs=1, skips ark_wifi_tag, sets marker
        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertTrue(os.path.isfile(hyb_nft))
        self.assertTrue(os.path.isfile(sfo_mk))
        self.assertFalse(os.path.exists(tag_nft), "ark_wifi_tag must be skipped under SFO post-IFB")
        with open(hyb_nft, encoding="utf-8") as f:
            htxt = f.read()
        self.assertIn('"pppoe-wan"', htxt)
        self.assertNotIn('"eth1"', htxt)
        self.assertIn("ct reply bytes > 65536", htxt)
        self.assertNotIn("ark_wifi_ct_tag", htxt)
        with open(sqm_compat, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1")
        with open(nf_ingress, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1")
        with open(direct_xmit, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1")

        # 1a. ark_kernel_mtk_sysfs_sync + system-hardware-info (cold + 30s fast-path) exports ark_kernel + per_core CPU telemetry
        r_mtk = self.sb.run_sh('. "$ARK_LIB_DIR/qos-resources.sh"; ark_kernel_mtk_sysfs_sync')
        self.assertEqual(r_mtk.returncode, 0, r_mtk.stderr)
        with open(dsa_gro, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1")
        with open(rx_dim, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        r_hw1 = self.sb.run_control("system-hardware-info")
        self.assertEqual(r_hw1.returncode, 0, r_hw1.stderr)
        with open(os.path.join(base, "proc", "stat"), "w", encoding="utf-8") as f:
            f.write("cpu  150 0 150 1100 0 0 0 0\ncpu0 50 0 20 190 0 0 0 0\ncpu1 30 0 20 220 0 0 0 0\ncpu2 15 0 5 280 0 0 0 0\ncpu3 55 0 105 110 0 0 0 0\n")
        r_hw2 = self.sb.run_control("system-hardware-info")
        self.assertEqual(r_hw2.returncode, 0, r_hw2.stderr)
        hw_info = json.loads(r_hw2.stdout)
        self.assertTrue(hw_info["ark_kernel"]["custom"])
        self.assertEqual(hw_info["ark_kernel"]["rev"], "2")
        self.assertEqual(hw_info["ark_kernel"]["accel"], "auto")
        self.assertTrue(hw_info["ark_kernel"]["cake_mq_safe"])
        self.assertTrue(hw_info["ark_kernel"]["sfo_post_ifb"])
        self.assertTrue(hw_info["ark_kernel"]["direct_xmit"])
        self.assertTrue(hw_info["ark_kernel"]["dsa_gro"])
        self.assertEqual(hw_info["ark_kernel"]["mtk_wan_tx_queues"], 4)
        self.assertEqual(hw_info["cpu"]["per_core"], [50, 28, 10, 57])

        # 1b. 4-core + Wi-Fi + single-queue PPPoE egress SQM + multi-queue ifb4pppoe-wan -> RPS mask 0xa (CPU1,3 keeping CPU0 for UL and CPU2 for mt7915e)
        r_rps = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target pppoe-wan 4 1')
        self.assertEqual(r_rps.stdout.strip(), "a")

        # 1c. NetWatch skips eth1 RX fallback when ark-hybrid-sfo-post-ifb.active exists (pppoe-wan already sees 100%)
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "statistics", "rx_bytes"), "w", encoding="utf-8") as f:
            f.write("500000\n")
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "statistics", "tx_bytes"), "w", encoding="utf-8") as f:
            f.write("100000\n")
        with open(os.path.join(self.sb.sys_net, "pppoe-wan", "statistics", "rx_dropped"), "w", encoding="utf-8") as f:
            f.write("0\n")
        with open(os.path.join(self.sb.sys_net, "eth1", "statistics", "rx_bytes"), "w", encoding="utf-8") as f:
            f.write("9999999\n")
        with open(os.path.join(self.sb.sys_net, "eth1", "statistics", "rx_packets"), "w", encoding="utf-8") as f:
            f.write("100\n")
        r_nw = self.sb.run_sh('. "$ARK_LIB_DIR/modules/netwatch.sh"; _netwatch_read_wan_counters pppoe-wan eth1')
        self.assertTrue(r_nw.stdout.strip().startswith("500000|"), f"Expected L3 rx_bytes 500000 under SFO post-IFB, got {r_nw.stdout}")

        # 2. Standalone sqm-save-v2 ark_kernel_accel=off (A/B Stock Compatibility Mode)
        r_off = self.sb.run_control("sqm-save-v2", "ark_kernel_accel=off")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.ark_kernel_accel"), "off")
        self.assertFalse(os.path.exists(sfo_mk))
        with open(sqm_compat, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(nf_ingress, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(direct_xmit, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(dsa_gro, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(hyb_nft, encoding="utf-8") as f:
            stxt = f.read()
        self.assertIn('"eth1"', stxt)
        self.assertIn("ct reply bytes > 262144", stxt)
        self.assertTrue(os.path.isfile(tag_nft), "In Stock A/B mode with hybrid_wifi_mode=sqm, ark_wifi_tag must activate")

        r_aud = self.sb.run_control("system-hardware-sqm-audit")
        self.assertEqual(r_aud.returncode, 0, r_aud.stderr)
        aud = json.loads(r_aud.stdout)
        self.assertTrue(aud["ark_kernel_custom"])
        self.assertEqual(aud["ark_kernel_accel"], "off")
        self.assertFalse(aud["ark_kernel_sfo_post_ifb"])
        self.assertFalse(aud["ark_kernel_cake_mq_safe"])

        # 3. Re-enable auto + verify Jool NAT64 / ipv6_only guard blocks ark_hybrid_ft and resets sysfs=0
        self.sb.uci_set("equipe_perf.settings.ark_kernel_accel=auto")
        self.sb.uci_set("equipe_dashboard.ipv6=settings")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=ipv6_only")
        r_nat64 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_nat64.returncode, 0, r_nat64.stderr)
        self.assertFalse(os.path.exists(hyb_nft))
        self.assertFalse(os.path.exists(sfo_mk))
        with open(sqm_compat, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(nf_ingress, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(direct_xmit, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")
        with open(dsa_gro, encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "0")

        # 4. Doctor check: V-P1-22 requires live sysfs sqm_compat=1 & nf_ingress=1 before SW flow_offloading=1 is OK;
        #    HW flow_offloading_hw=1 MUST ALWAYS FAIL; kmod feed WARN -> OK
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        # Step 3 above left sqm_compat=0 & nf_ingress=0 -> Doctor MUST report FAIL until SFO post-IFB is re-synced
        r_doc0 = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc0.returncode, 0, r_doc0.stderr)
        doc0 = json.loads(r_doc0.stdout)["checks"]
        fo0 = [c for c in doc0 if c["name"] == "Flow Offload vs SQM"][0]
        self.assertEqual(fo0["status"], "FAIL", f"V-P1-22: SW flow_offloading=1 with sqm_compat=0/nf_ingress=0 MUST FAIL: {fo0}")
        # Re-sync SFO post-IFB (while flow_offloading=0 so ark_sync_hybrid_flow_offload writes live sqm_compat=1 & nf_ingress=1),
        # then verify Doctor reports OK when live sysfs sqm_compat=1 & nf_ingress=1 with SW flow_offloading=1
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        r_resync = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_sync_hybrid_flow_offload')
        self.assertEqual(r_resync.returncode, 0, r_resync.stderr)
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        r_doc1 = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc1.returncode, 0, r_doc1.stderr)
        doc1 = json.loads(r_doc1.stdout)["checks"]
        fo1 = [c for c in doc1 if c["name"] == "Flow Offload vs SQM"][0]
        self.assertEqual(fo1["status"], "OK", f"SW SFO post-IFB with live sqm_compat=1 & nf_ingress=1 should be OK in doctor: {fo1}")
        km1 = [c for c in doc1 if c["name"] == "Feed kmod (Kernel Customizado)"][0]
        self.assertEqual(km1["status"], "WARN", f"Missing custom kmod feed should WARN: {km1}")

        # Add signed ARK kmod feed (native GitHub Pages) & enable flow_offloading_hw=1 -> HW offload MUST FAIL, kmod feed becomes OK
        with open(os.path.join(base, "etc", "apk", "repositories.d", "distfeeds.list"), "w", encoding="utf-8") as f:
            f.write("https://despensativo.github.io/ark-router-kernel/25.12.6/targets/mediatek/filogic/kmods/6.12.112-1-abc/packages.adb\n")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        r_doc2 = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc2.returncode, 0, r_doc2.stderr)
        doc2 = json.loads(r_doc2.stdout)["checks"]
        fo2 = [c for c in doc2 if c["name"] == "Flow Offload vs SQM"][0]
        self.assertEqual(fo2["status"], "FAIL", f"HW offload + SQM MUST FAIL even on ARK Custom Kernel: {fo2}")
        km2 = [c for c in doc2 if c["name"] == "Feed kmod (Kernel Customizado)"][0]
        self.assertEqual(km2["status"], "OK", f"Configured ARK kmod feed should be OK: {km2}")

    def test_40_v2242_universal_wifi_gro_dns_adguard_offline_cleanup(self):
        """Valida melhorias universais v2.2.42: GRO 16KB ate 1.2G, Wi-Fi tx_burst/cwmin/MU-EDCA+restore, Guest nonat, stale-cache, canary DoH/iCloud, AdGuard flash guard e limpeza MAC offline."""
        base = self.sb.temp_dir
        # 1. GRO cap = 16384 at 800 Mbps SQM, 32768 at 1500 Mbps SQM
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=800000")
        r_gro1 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; echo "$ARK_GRO_CAP"')
        self.assertEqual(r_gro1.stdout.strip(), "16384")
        self.sb.uci_set("sqm.wan1.download=1500000")
        r_gro2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; echo "$ARK_GRO_CAP"')
        self.assertEqual(r_gro2.stdout.strip(), "32768")

        # 2. Wi-Fi 5 GHz tx_burst=0 + cwmin=31 + HE MU-EDCA timer=1 + clean state restoration on wifi6-toggle 0
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE40")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE160")
        self.sb.uci_set("wireless.radio1.tx_burst=2.0")
        os.makedirs(os.path.join(base, "tmp"), exist_ok=True)
        with open(os.path.join(base, "tmp", "ark-iw-info.cache"), "w", encoding="utf-8") as f:
            f.write("HE Iftypes:\n\t\t * AP\n")
        r_w1 = self.sb.run_control("wifi-wifi6-toggle", "1")
        self.assertEqual(r_w1.returncode, 0, r_w1.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.tx_burst"), "0.0")
        self.assertIn("tx_queue_data2_cwmin=31", self.sb.uci_get("wireless.radio1.hostapd_options"))
        self.assertEqual(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_be_timer"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio0.he_mu_edca_ac_be_timer"), "1")
        self.assertFalse(self.sb.uci_get("wireless.radio0.tx_burst"))
        r_w0 = self.sb.run_control("wifi-wifi6-toggle", "0")
        self.assertEqual(r_w0.returncode, 0, r_w0.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.tx_burst"), "2.0")
        self.assertNotIn("tx_queue_data2_cwmin=31", self.sb.uci_get("wireless.radio1.hostapd_options") or "")
        self.assertFalse(self.sb.uci_get("wireless.radio1.he_mu_edca_ac_be_timer"))

        # 3. Guest SQM CAKE uses explicit nonat
        tc_log = os.path.join(base, "tc_guest.log")
        tc_bin = os.path.join(self.sb.bin_dir, "tc")
        with open(tc_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{tc_log}"\nexit 0\n')
        os.chmod(tc_bin, 0o755)
        self.sb.uci_set("network.guest=interface")
        self.sb.uci_set("network.guest.device=br-guest")
        self.sb.uci_set("qos_equipe.guest=guest_limit")
        self.sb.uci_set("qos_equipe.guest.enabled=1")
        self.sb.uci_set("qos_equipe.guest.download_kbps=50000")
        self.sb.uci_set("qos_equipe.guest.upload_kbps=0")
        r_gst = self.sb.run_sh('ARK_SQM_TEST_TC=1 . "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/sqm.sh"; guest_l3_device() { echo br-guest; }; apply_guest_tc_limit')
        self.assertEqual(r_gst.returncode, 0, r_gst.stderr)
        with open(tc_log, encoding="utf-8") as f:
            self.assertIn("cake bandwidth 50000kbit besteffort dual-dsthost nonat", f.read())

        # 4. dnsmasq use-stale-cache=3600 non-destructive add & remove
        self.sb.uci_set("dhcp.@dnsmasq[0].extraconftext=min-cache-ttl=60")
        r_st1 = self.sb.run_sh('ARK_TEST_DNSMASQ_STALE=1 . "$ARK_LIB_DIR/modules/system_hardware_leds.sh"; ark_dnsmasq_sync_stale_cache 10000; uci commit dhcp')
        self.assertEqual(r_st1.returncode, 0, r_st1.stderr)
        ext1 = self.sb.uci_get("dhcp.@dnsmasq[0].extraconftext")
        self.assertIn("min-cache-ttl=60", ext1)
        self.assertIn("use-stale-cache=3600", ext1)
        r_st0 = self.sb.run_sh('ARK_TEST_DNSMASQ_STALE=1 . "$ARK_LIB_DIR/modules/system_hardware_leds.sh"; ark_dnsmasq_sync_stale_cache 0; uci commit dhcp')
        self.assertEqual(r_st0.returncode, 0, r_st0.stderr)
        ext0 = self.sb.uci_get("dhcp.@dnsmasq[0].extraconftext")
        self.assertIn("min-cache-ttl=60", ext0)
        self.assertNotIn("use-stale-cache", ext0)

        # 5. sync_dns_intercept toggles Firefox DoH & iCloud Private Relay canary domains cleanly
        r_ci1 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/adblock.sh"; sync_dns_intercept 1')
        self.assertEqual(r_ci1.returncode, 0, r_ci1.stderr)
        addrs1 = self.sb.uci_get("dhcp.@dnsmasq[0].address")
        for dom in ("/use-application-dns.net/", "/mask.icloud.com/", "/mask-h2.icloud.com/"):
            self.assertIn(dom, addrs1)
        r_ci0 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/adblock.sh"; sync_dns_intercept 0')
        self.assertEqual(r_ci0.returncode, 0, r_ci0.stderr)
        addrs0 = self.sb.uci_get("dhcp.@dnsmasq[0].address") or ""
        for dom in ("/use-application-dns.net/", "/mask.icloud.com/", "/mask-h2.icloud.com/"):
            self.assertNotIn(dom, addrs0)

        # 6. flush_stale_leases purges offline unconfigured equipe_devices while preserving configured & static-lease devices
        lease_file = os.path.join(base, "tmp", "dhcp.leases")
        with open(lease_file, "w", encoding="utf-8") as f:
            f.write("1700000000 aa:bb:cc:dd:ee:01 192.168.73.50 online-dev *\n")
        os.makedirs(os.path.join(base, "proc", "net"), exist_ok=True)
        with open(os.path.join(base, "proc", "net", "arp"), "w", encoding="utf-8") as f:
            f.write("IP address HW type Flags HW address Mask Device\n192.168.73.50 0x1 0x2 aa:bb:cc:dd:ee:01 * br-lan\n")
        self.sb.uci_set("dhcp.@dnsmasq[0].leasefile=/tmp/dhcp.leases")
        self.sb.uci_set("dhcp.hstatic=host")
        self.sb.uci_set("dhcp.hstatic.mac=aa:bb:cc:dd:ee:03")
        self.sb.uci_set("equipe_devices.dev_online=device")
        self.sb.uci_set("equipe_devices.dev_online.mac=aa:bb:cc:dd:ee:01")
        self.sb.uci_set("equipe_devices.dev_named=device")
        self.sb.uci_set("equipe_devices.dev_named.mac=aa:bb:cc:dd:ee:02")
        self.sb.uci_set("equipe_devices.dev_named.name=TV-Sala")
        self.sb.uci_set("equipe_devices.dev_static=device")
        self.sb.uci_set("equipe_devices.dev_static.mac=aa:bb:cc:dd:ee:03")
        self.sb.uci_set("equipe_devices.dev_orphan=device")
        self.sb.uci_set("equipe_devices.dev_orphan.mac=aa:bb:cc:dd:ee:04")
        r_fl = self.sb.run_control("flush-stale-leases")
        self.assertEqual(r_fl.returncode, 0, r_fl.stderr)
        fl_res = json.loads(r_fl.stdout)
        self.assertEqual(fl_res["purged_devices"], 1)
        self.assertFalse(self.sb.uci_get("equipe_devices.dev_orphan"))
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_online"), "device")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_named"), "device")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_static"), "device")

        # 7. Doctor detects AdGuard querylog file_enabled: true (WARN) and auto-fixes to false (FIXED)
        agh_dir = os.path.join(base, "etc", "adguardhome")
        os.makedirs(agh_dir, exist_ok=True)
        agh_yaml = os.path.join(agh_dir, "adguardhome.yaml")
        with open(agh_yaml, "w", encoding="utf-8") as f:
            f.write("dns:\n  port: 5335\nquerylog:\n  enabled: true\n  file_enabled: true\n  size_memory: 5000\n")
        os.chmod(agh_yaml, 0o600)
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=1")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=1")
        self.sb.uci_set("dhcp.@dnsmasq[0].server=127.0.0.1#5335")
        self.sb.uci_set("dhcp.@dnsmasq[0].cachesize=0")
        r_docw = self.sb.run_control("doctor-run")
        self.assertEqual(r_docw.returncode, 0, r_docw.stderr)
        qchk1 = [c for c in json.loads(r_docw.stdout)["checks"] if c["name"] == "Protecao Flash QueryLog AdGuard"]
        self.assertTrue(qchk1 and qchk1[0]["status"] == "WARN", f"Expected WARN for querylog file_enabled:true, got {qchk1}")
        r_docf = self.sb.run_control("doctor-fix")
        self.assertEqual(r_docf.returncode, 0, r_docf.stderr)
        qchk2 = [c for c in json.loads(r_docf.stdout)["checks"] if c["name"] == "Protecao Flash QueryLog AdGuard"]
        self.assertTrue(qchk2 and qchk2[0]["status"] == "FIXED", f"Expected FIXED for querylog file_enabled, got {qchk2}")
        with open(agh_yaml, encoding="utf-8") as f:
            self.assertIn("file_enabled: false", f.read())

    def test_2c_ipoe_cake_mq_t1_split_and_pppoe_guard(self):
        """Valida T1 automatico (CPU0/CPU1 split) apenas em dual-core roteador IPoE/DHCP + cake_mq IFB."""
        import shutil
        for stale_ppp in ("pppoe-wan", "pppoe-wan2"):
            shutil.rmtree(os.path.join(self.sb.sys_net, stale_ppp), ignore_errors=True)
        self.sb.uci_set("equipe_dashboard.main=section")
        self.sb.uci_set("equipe_dashboard.main.network_mode=router")
        self.sb.uci_set("equipe_dashboard.settings=settings")
        self.sb.uci_set("equipe_dashboard.settings.sqm_packet_steering=1")
        self.sb.uci_set("network.globals=globals")
        self.sb.uci_set("network.globals.packet_steering=0")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=wan")
        self.sb.uci_set("network.wan2.proto=dhcp")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=wan")
        for dev in ("wan", "lan1", "lan2", "lan3", "phy1-ap0"):
            qdir = os.path.join(self.sb.sys_net, dev, "queues", "rx-0")
            os.makedirs(qdir, exist_ok=True)
            with open(os.path.join(qdir, "rps_cpus"), "w") as f:
                f.write("0\n")
        for q in ("rx-0", "rx-1", "tx-0", "tx-1"):
            qdir = os.path.join(self.sb.sys_net, "ifb4wan", "queues", q)
            os.makedirs(qdir, exist_ok=True)
            if q.startswith("rx-"):
                with open(os.path.join(qdir, "rps_cpus"), "w") as f:
                    f.write("0\n")
        proc_dir = os.path.join(self.sb.temp_dir, "proc")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "cpuinfo"), "w") as f:
            f.write("processor\t: 0\nprocessor\t: 1\n")
        with open(os.path.join(proc_dir, "interrupts"), "w") as f:
            f.write("           CPU0       CPU1\n")
            f.write(" 76: 0 0 GICv3 229 Level 15100000.ethernet\n")
            f.write(" 77: 0 0 GICv3 230 Level 15100000.ethernet\n")
            f.write(" 83: 0 0 GICv3 245 Level mt7915e\n")
        for irq in ("76", "77", "83"):
            idir = os.path.join(proc_dir, "irq", irq)
            os.makedirs(idir, exist_ok=True)
            with open(os.path.join(idir, "smp_affinity"), "w") as f:
                f.write("2\n")

        def _read(path):
            with open(path, encoding="utf-8") as fh:
                return fh.read().strip()

        # 1. Wi-Fi ativo -> W3 (Eth IRQs=CPU0, Wi-Fi=CPU1, lan=CPU1, wan=3, ifb4wan=1/2)
        r = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2; ark_hw_apply_rps_all')
        self.assertEqual(r.returncode, 0, r.stderr)
        aff = {i: _read(os.path.join(proc_dir, "irq", i, "smp_affinity")) for i in ("76", "77", "83")}
        self.assertEqual(aff, {"76": "1", "77": "1", "83": "2"})
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "wan/queues/rx-0/rps_cpus")), "3")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "lan1/queues/rx-0/rps_cpus")), "2")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-0/rps_cpus")), "1")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-1/rps_cpus")), "2")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "phy1-ap0/queues/rx-0/rps_cpus")), "0")

        # 2. Wired-only (sem Wi-Fi ativo) -> T1 (Eth IRQs=CPU0/CPU1, lan=CPU0, wan=3, ifb4wan=1/2)
        shutil.rmtree(os.path.join(self.sb.sys_net, "phy1-ap0"), ignore_errors=True)
        for rdev in ("radio0", "radio1"):
            self.sb.uci_set(f"wireless.{rdev}.disabled=1")
        with open(os.path.join(proc_dir, "interrupts"), "w") as f:
            f.write("           CPU0       CPU1\n")
            f.write(" 76: 0 0 GICv3 229 Level 15100000.ethernet\n")
            f.write(" 77: 0 0 GICv3 230 Level 15100000.ethernet\n")
        r_wired = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2; ark_hw_apply_rps_all')
        self.assertEqual(r_wired.returncode, 0, r_wired.stderr)
        aff_w = {i: _read(os.path.join(proc_dir, "irq", i, "smp_affinity")) for i in ("76", "77")}
        self.assertEqual(aff_w, {"76": "1", "77": "2"})
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "lan1/queues/rx-0/rps_cpus")), "1")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-0/rps_cpus")), "1")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-1/rps_cpus")), "2")

        # 2b. Single-queue CAKE (sem tx-1 em ifb4wan) -> C (Eth IRQs=CPU0, wan=CPU0, lan=CPU1)
        shutil.rmtree(os.path.join(self.sb.sys_net, "ifb4wan/queues/tx-1"), ignore_errors=True)
        shutil.rmtree(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-1"), ignore_errors=True)
        r_1q = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2; ark_hw_apply_rps_all')
        self.assertEqual(r_1q.returncode, 0, r_1q.stderr)
        aff_1q = {i: _read(os.path.join(proc_dir, "irq", i, "smp_affinity")) for i in ("76", "77")}
        self.assertEqual(aff_1q, {"76": "1", "77": "1"})
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "wan/queues/rx-0/rps_cpus")), "1")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "lan1/queues/rx-0/rps_cpus")), "2")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-0/rps_cpus")), "0")

        # 3. PPPoE + SQM ativo tambem usa Perfil C (Eth IRQs=CPU0, pppoe-wan=CPU0, lan=CPU1);
        # PPPoE SEM SQM mantem guarda classica (Eth=CPU1, lan=0)
        self.sb.uci_set("network.wan.proto=pppoe")
        os.makedirs(os.path.join(self.sb.sys_net, "pppoe-wan", "queues", "rx-0"), exist_ok=True)
        with open(os.path.join(self.sb.sys_net, "pppoe-wan/queues/rx-0/rps_cpus"), "w") as f:
            f.write("0\n")
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2; ark_hw_apply_rps_all')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        aff2 = {i: _read(os.path.join(proc_dir, "irq", i, "smp_affinity")) for i in ("76", "77")}
        self.assertEqual(aff2, {"76": "1", "77": "1"})
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "pppoe-wan/queues/rx-0/rps_cpus")), "1")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "lan1/queues/rx-0/rps_cpus")), "2")
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "ifb4wan/queues/rx-0/rps_cpus")), "0")

        # 3b. PPPoE sem SQM -> Eth=CPU1 (2), lan=0
        self.sb.uci_set("sqm.wan1.enabled=0")
        r3 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 2; ark_hw_apply_rps_all')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        aff3 = {i: _read(os.path.join(proc_dir, "irq", i, "smp_affinity")) for i in ("76", "77")}
        self.assertEqual(aff3, {"76": "2", "77": "2"})
        self.assertEqual(_read(os.path.join(self.sb.sys_net, "lan1/queues/rx-0/rps_cpus")), "0")

        # 4. 256 MB RAM real (~233 MB MemTotal = 238900 KiB) classifica como standard (nunca low)
        with open(os.path.join(proc_dir, "meminfo"), "w") as f:
            f.write("MemTotal:       238900 kB\nMemAvailable:   110000 kB\n")
        r_ram = self.sb.run_control("system-hardware-info")
        self.assertEqual(r_ram.returncode, 0, r_ram.stderr)
        self.assertEqual(json.loads(r_ram.stdout)["silicon"]["ram_tier"], "standard")

    def test_custom_margin_preserves_dhcp_overhead_44_84_on_save(self):
        """Valida que sqm-save-v2 preserva overhead=44 e mpu/tcMPU=84 em DHCP quando ark_margin_mode=custom."""
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=wan")
        self.sb.uci_set("network.wan.ark_wan_media=auto")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.interface=wan")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.ark_margin_mode=custom")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.overhead=44")
        self.sb.uci_set("sqm.wan1.mpu=84")
        self.sb.uci_set("sqm.wan1.tcMPU=84")

        res = self.sb.run_control(
            "sqm-save-v2",
            "wan=wan1|wan|wan|1|600000|450000|ethernet|44",
            "waveform_aplus=1",
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "44")
        self.assertEqual(self.sb.uci_get("sqm.wan1.tcMPU"), "84")
        self.assertEqual(self.sb.uci_get("sqm.wan1.mpu"), "84")

    def test_p3_a1s_turbo_w6x_rps_budget_lan_cap_and_spi1_irq(self):
        """P3_A1s_turbo + P0 spi1: RPS a/e/b, NAPI 300/64 sob SQM, cap 16384 em lan* slave e IRQ 118 fora da CPU0."""
        base = self.sb.temp_dir
        for rel in (
            "proc/irq/118",
            "sys/module/leds_ws2812b",
            "sys/class/net/pppoe-wan/queues/rx-0",
            "sys/class/net/ifb4pppoe-wan/queues/tx-0",
            "sys/class/net/ifb4pppoe-wan/queues/tx-1",
            "sys/class/net/lan2/queues/rx-0",
            "sys/class/net/br-lan",
        ):
            os.makedirs(os.path.join(base, rel), exist_ok=True)
        master_link = os.path.join(self.sb.sys_net, "lan2", "master")
        if not os.path.exists(master_link):
            os.symlink(os.path.join(self.sb.sys_net, "br-lan"), master_link)
        with open(os.path.join(base, "proc", "cpuinfo"), "w", encoding="utf-8") as f:
            f.write("".join(f"processor\t: {i}\n" for i in range(4)))
        with open(os.path.join(base, "proc", "meminfo"), "w", encoding="utf-8") as f:
            f.write("MemTotal:        1005948 kB\n")
        with open(os.path.join(base, "proc", "interrupts"), "w", encoding="utf-8") as f:
            f.write(
                "           CPU0       CPU1       CPU2       CPU3\n"
                "118:       1000          0          0          0   GICv3 172 Level     1100b000.spi\n"
                "122:          0       1000          0          0   GICv3 229 Level     15100000.ethernet\n"
                "123:          0          0          0       1000   GICv3 230 Level     15100000.ethernet\n"
                "130:          0          0       1000          0   GICv3 245 Level     mt7915e\n"
            )
        for irq in ("118", "122", "123", "130"):
            d = os.path.join(base, "proc", "irq", irq)
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "smp_affinity"), "w", encoding="utf-8") as f:
                f.write("f\n")

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=740000")
        self.sb.uci_set("sqm.wan1.upload=740000")

        # 1. RPS: single-queue PPPoE egress + multi-queue IFB -> 0xa (Wi-Fi) / 0xe (wired-only)
        r_a = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target pppoe-wan 4 1')
        self.assertEqual(r_a.stdout.strip(), "a")
        r_e = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target pppoe-wan 4 0')
        self.assertEqual(r_e.stdout.strip(), "e")
        # Non-single-queue egress keeps 0xb on Wi-Fi 4-core (IPoE/DHCP multi-TXQ cake_mq + multi-queue IFB)
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("sqm.wan1.interface=eth1")
        self.sb.uci_set("sqm.wan1.qdisc=cake_mq")
        os.makedirs(os.path.join(self.sb.sys_net, "eth1", "queues", "tx-1"), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, "ifb4eth1", "queues", "tx-1"), exist_ok=True)
        r_b = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_compute_rps_target eth1 4 1 eth1')
        self.assertEqual(r_b.stdout.strip(), "b")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.qdisc=cake")

        # 2. Gaming NAPI budget -> dev_weight=64 netdev_budget=300
        sysctl_log = os.path.join(base, "sysctl.log")
        sysctl_bin = os.path.join(self.sb.bin_dir, "sysctl")
        with open(sysctl_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{sysctl_log}"\nexit 0\n')
        os.chmod(sysctl_bin, 0o755)
        r_napi = self.sb.run_sh('ARK_SQM_TEST_BQL=1; export ARK_SQM_TEST_BQL; . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_gaming_napi_budget')
        self.assertEqual(r_napi.returncode, 0, r_napi.stderr)
        with open(sysctl_log, encoding="utf-8") as f:
            self.assertIn("-w net.core.dev_weight=64 net.core.netdev_budget=300", f.read())

        # 3. Slave lan2 cap -> 16384 in both ark_hw_apply_iface_latency and ark_sync_lan_selective_offload
        ip_log = os.path.join(base, "ip.log")
        ip_bin = os.path.join(self.sb.bin_dir, "ip")
        with open(ip_bin, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "$*" >> "{ip_log}"\nexit 0\n')
        os.chmod(ip_bin, 0o755)
        r_cap = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_latency_profile; ark_hw_apply_iface_latency lan2')
        self.assertEqual(r_cap.returncode, 0, r_cap.stderr)
        with open(ip_log, encoding="utf-8") as f:
            ip_lines = [ln.strip() for ln in f.read().splitlines() if ln.strip()]
        self.assertIn("link set dev lan2 gro_max_size 16384", ip_lines)
        self.assertIn("link set dev lan2 gso_max_size 16384", ip_lines)

        with open(ip_log, "w", encoding="utf-8") as f:
            f.write("")
        r_sel = self.sb.run_sh('ARK_SQM_TEST_TC=1; export ARK_SQM_TEST_TC; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_lan_selective_offload')
        self.assertEqual(r_sel.returncode, 0, r_sel.stderr)
        with open(ip_log, encoding="utf-8") as f:
            sel_lines = [ln.strip() for ln in f.read().splitlines() if ln.strip()]
        self.assertIn("link set dev lan2 gro_max_size 16384", sel_lines)
        self.assertIn("link set dev lan2 gso_max_size 16384", sel_lines)

        # 4. SPI1 IRQ 118 (1100b000.spi / leds_ws2812b) pinned to CPU2 (mask 4) on 4-core
        r_irq = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_tune_irq_affinity 4 all')
        self.assertEqual(r_irq.returncode, 0, r_irq.stderr)
        with open(os.path.join(base, "proc", "irq", "118", "smp_affinity"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "4")

        # 5. ark-hardware-tune enforces budget=300/dev_weight=64 under ARK_LAT_MODE=sqm and drops misleading RPS Mask log
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        init_txt = open(os.path.join(repo_root, "root", "etc", "init.d", "ark-hardware-tune"), encoding="utf-8").read()
        self.assertIn('if [ "${ARK_LAT_MODE:-}" = "sqm" ]; then', init_txt)
        self.assertIn("budget=300", init_txt)
        self.assertIn("dev_weight=64", init_txt)
        self.assertIn("per-iface RPS topology", init_txt)


if __name__ == "__main__":
    unittest.main()
