#!/usr/bin/env python3
"""
ARK Router Automated Test Suite (WAN & System Integrity Matrix)
Runs 100% locally on PC/WSL without needing a physical router.
"""
import unittest
import json
import os
import sys
from test_harness import RouterSandbox, REPO_DIR

class TestWanMatrix(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_wan_optimize_status_pppoe(self):
        """Verifica se o status da WAN PPPoE detecta l3_device e perfil corretos"""
        res = self.sb.run_control("wan-optimize-status", "iface=wan2")
        self.assertEqual(res.returncode, 0, f"Falha na execucao: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertEqual(data.get("iface"), "wan2")
        self.assertEqual(data.get("proto"), "pppoe")
        self.assertEqual(data.get("l3_device"), "pppoe-wan2")
        self.assertEqual(data.get("detected_profile"), "xpon_bridge")
        self.assertEqual(data.get("baby_jumbo"), 1)

    def test_02_sqm_interface_healing(self):
        """Verifica se wan-optimize-set cura interface SQM corrompida para pppoe-wan2"""
        # Simula o bug antigo onde sqm.wan2.interface apontava para a porta fisica lan4
        self.sb.uci_set("sqm.wan2.interface=lan4")
        self.assertEqual(self.sb.uci_get("sqm.wan2.interface"), "lan4")

        # Roda o otimizador
        res = self.sb.run_control("wan-optimize-set", "iface=wan2", "linklayer_profile=pppoe_28")
        self.assertEqual(res.returncode, 0, f"Falha na execucao: {res.stderr}")

        # O SQM deve ter sido realinhado automaticamente para pppoe-wan2
        sqm_iface = self.sb.uci_get("sqm.wan2.interface")
        self.assertEqual(sqm_iface, "pppoe-wan2", f"SQM nao foi curado! Valor atual: {sqm_iface}")

    def test_03_baby_jumbo_config_device_persistence(self):
        """Verifica se Baby Jumbo grava MTU 1508 em config device e reverte limpo"""
        # Ativa Baby Jumbo
        res = self.sb.run_control("wan-optimize-set", "iface=wan2", "baby_jumbo=1")
        self.assertEqual(res.returncode, 0)
        
        # Verifica se o MTU da interface logica e 1500
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1500")

        # Desativa Baby Jumbo
        res = self.sb.run_control("wan-optimize-set", "iface=wan2", "baby_jumbo=0")
        self.assertEqual(res.returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1492")

    def test_04_tcp_turbo_cleanup(self):
        """Verifica se o desligamento do TCP Turbo limpa os buffers e arquivos"""
        # Liga TCP Turbo
        res = self.sb.run_control("wan-optimize-set", "iface=wan2", "tcp_turbo=1")
        self.assertEqual(res.returncode, 0)

        # Desliga TCP Turbo
        res = self.sb.run_control("wan-optimize-set", "iface=wan2", "tcp_turbo=0")
        self.assertEqual(res.returncode, 0)

        # Verifica se o log do sysctl registrou a restauracao de memoria
        sysctl_log = os.path.join(self.sb.state_dir, "sysctl.log")
        with open(sysctl_log, "r") as f:
            content = f.read()
        self.assertIn("net.core.rmem_max=212992", content)
        self.assertIn("net.ipv4.tcp_rmem=4096 87380 212992", content)
        self.assertIn("net.ipv4.tcp_wmem=4096 65536 212992", content)

    def test_05_profile_sanitization_protocol_change(self):
        """Verifica se a troca de PPPoE para DHCP reseta o perfil salvo para auto"""
        # Forca proto=dhcp com perfil salvo xpon_bridge
        self.sb.uci_set("network.wan2.proto=dhcp")
        self.sb.uci_set("equipe_dashboard.wan_profiles.wan2=xpon_bridge")

        res = self.sb.run_control("wan-optimize-status", "iface=wan2")
        self.assertEqual(res.returncode, 0)
        data = json.loads(res.stdout)
        self.assertEqual(data.get("saved_profile"), "auto", "Perfil incompativel nao foi sanitizado para auto!")

    def test_06_ark_doctor_audit_and_autofix(self):
        """Verifica se o ARK Doctor detecta inconsistencias e auto-corrige com --fix"""
        # Corrompe intencionalmente a interface SQM
        self.sb.uci_set("sqm.wan2.interface=porta_errada")

        # 1. Executa auditoria sem fix
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        report = json.loads(res.stdout)
        self.assertGreaterEqual(report.get("errors", 0), 1, "ARK Doctor nao detectou o erro!")

        # 2. Executa auditoria com --fix
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        self.assertGreaterEqual(report_fix.get("fixes_applied", 0), 1, "ARK Doctor nao aplicou correcoes!")

        # 3. Verifica se foi curado
        self.assertEqual(self.sb.uci_get("sqm.wan2.interface"), "pppoe-wan2")

    def test_07_wifi_config_runtime_safety(self):
        """Verifica se wifiConfig no frontend roda sem erro e sem variaveis indefinidas (radio5g, r2g, etc)"""
        import shutil
        import subprocess
        node_bin = shutil.which("node") or shutil.which("node.exe") or "/mnt/c/Program Files/nodejs/node.exe"
        if not node_bin or not os.path.exists(str(node_bin)):
            self.skipTest("Node.js não disponível para validar wifiConfig")
        helpers_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "src", "core", "helpers.js")
        if (node_bin.endswith(".exe") or "/mnt/c/" in node_bin) and shutil.which("wslpath"):
            try:
                p_w = subprocess.run(["wslpath", "-w", helpers_path], stdout=subprocess.PIPE, text=True)
                if p_w.returncode == 0 and p_w.stdout.strip():
                    helpers_path = p_w.stdout.strip()
            except Exception:
                pass
        script = f"""
        const fs = require('fs');
        const code = fs.readFileSync({json.dumps(helpers_path)}, 'utf8');
        const sandbox = {{
            window: {{}}, document: {{}},
            translateText: s => s,
            metricPillClass: () => 'online',
            formatBpsWithUnit: () => '0 bps'
        }};
        const fn = new Function('sandbox', 'with(sandbox) {{ ' + code + '\\nreturn wifiConfig; }}');
        const wifiConfig = fn(sandbox);
        
        // Teste 1: Dual-band real
        const c1 = wifiConfig({{
            values: {{
                radio0: {{ '.type': 'wifi-device', channel: '1', htmode: 'HT20', txpower: '15' }},
                radio1: {{ '.type': 'wifi-device', channel: '36', htmode: 'VHT80', txpower: '20' }},
                default_radio0: {{ '.type': 'wifi-iface', device: 'radio0', mode: 'ap', ssid: 'ARK-2.4G', network: 'lan' }},
                default_radio1: {{ '.type': 'wifi-iface', device: 'radio1', mode: 'ap', ssid: 'ARK-5G', network: 'lan' }}
            }}
        }});
        if (!c1.r5g || c1.r5g.channel !== '36') throw new Error('r5g incorreto no dual-band');
        if (c1.txBalanced !== true) throw new Error('txBalanced deveria ser true');

        // Teste 2: Sem rádios (x86 limpo)
        const c2 = wifiConfig({{ values: {{}} }});
        if (c2.hasRadios !== false) throw new Error('hasRadios deveria ser false');

        // Teste 3: Apenas 2.4 GHz
        const c3 = wifiConfig({{
            values: {{
                radio0: {{ '.type': 'wifi-device', channel: '6', htmode: 'HT20' }},
                default_radio0: {{ '.type': 'wifi-iface', device: 'radio0', mode: 'ap', ssid: 'ARK-Legacy', network: 'lan' }}
            }}
        }});
        if (!c3.r2g) throw new Error('r2g ausente');
        console.log('OK_WIFI_TESTS');
        """
        proc = subprocess.run([node_bin, "-e", script], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.assertEqual(proc.returncode, 0, f"Falha na execucao de wifiConfig: {proc.stderr}")
        self.assertIn("OK_WIFI_TESTS", proc.stdout)

    def test_08_dns_turbo_filter_domain_rules(self):
        """Verifica se dns-turbo-status e system-perf-status filtram rotas de domínio e loopbacks"""
        dhcp_path = os.path.join(self.sb.etc_config, "dhcp")
        with open(dhcp_path, "w", encoding="utf-8") as f:
            f.write("""
config dnsmasq
	option domainneeded '1'
	option localise_queries '1'
	list server '127.0.0.1#5335'
	list server '/clubevip.net/1.1.1.1'
	list server '/amazon.com/1.1.1.1'
	list server '/apple.com/1.1.1.1'
	list server '1.1.1.1'
	list server '8.8.8.8'
""")
        res = self.sb.run_control("dns-turbo-status")
        self.assertEqual(res.returncode, 0, f"Falha na execucao: {res.stderr}")
        data = json.loads(res.stdout)
        servers = data.get("servers", "")
        self.assertNotIn("clubevip", servers)
        self.assertNotIn("amazon", servers)
        self.assertNotIn("apple", servers)
        self.assertNotIn("127.0.0.1", servers)
        self.assertIn("1.1.1.1", servers)
        self.assertIn("8.8.8.8", servers)

    def test_09_wan_save_ipv6_delegation_mutual_exclusivity(self):
        """Verifica se delegate=1 ativa delegacao na interface alvo e impoe exclusividade mutua (delegate=0) nas demais WANs"""
        # 1. Salva WAN2 com delegate=1
        res = self.sb.run_control("wan-save", "iface=wan2", "mode=wan", "device=lan4", "proto=dhcp", "metric=20", "ipv6=1", "delegate=1")
        self.assertEqual(res.returncode, 0, f"Falha ao salvar WAN2 com delegate=1: {res.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan2.delegate"), "1")
        # Deve ter colocado delegate=0 nas outras WANs
        self.assertEqual(self.sb.uci_get("network.wan.delegate"), "0")

        # 2. Agora salva WAN1 (wan) com delegate=1
        res = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "ipv6=1", "delegate=1")
        self.assertEqual(res.returncode, 0, f"Falha ao salvar WAN1 com delegate=1: {res.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.delegate"), "1")
        # WAN2 deve ter virado delegate=0
        self.assertEqual(self.sb.uci_get("network.wan2.delegate"), "0")

        # 3. Desativa delegate explicitamente na WAN1
        res = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "ipv6=1", "delegate=0")
        self.assertEqual(res.returncode, 0, f"Falha ao desativar delegate na WAN1: {res.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.delegate"), "0")

    def test_10_safe_storage_reboot_and_transmission_harden(self):
        """Verifica a rotina de protecao de armazenamento e endurecimento do Transmission"""
        # 1. Configura transmission com valores inseguros / vazamentos legados
        t_cfg = os.path.join(self.sb.etc_config, "transmission")
        with open(t_cfg, "w") as f:
            f.write("config transmission\n\toption port_forwarding_enabled '1'\n\toption encryption '0'\n\toption lpd_enabled '1'\n\toption utp_enabled 'true'\n\toption peer_limit_per_torrent '250'\n")

        # 2. Executa transmission-audit
        res = self.sb.run_control("transmission-audit")
        self.assertEqual(res.returncode, 0, f"Falha ao auditar transmission: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertTrue(data.get("installed"))
        self.assertEqual(data.get("port_forwarding_enabled"), "1")
        self.assertEqual(data.get("encryption"), "0")
        self.assertEqual(data.get("lpd_enabled"), "1")
        self.assertEqual(data.get("utp_enabled"), "true")
        self.assertEqual(data.get("peer_limit_per_torrent"), "250")

        # 3. Executa transmission-harden
        res = self.sb.run_control("transmission-harden")
        self.assertEqual(res.returncode, 0, f"Falha ao endurecer transmission: {res.stderr}")
        self.assertEqual(res.stdout.strip(), "ok")

        # 4. Verifica se valores foram corrigidos
        res = self.sb.run_control("transmission-audit")
        data = json.loads(res.stdout)
        self.assertEqual(data.get("port_forwarding_enabled"), "0")
        self.assertEqual(data.get("encryption"), "1")
        self.assertEqual(data.get("lpd_enabled"), "0")
        self.assertEqual(data.get("utp_enabled"), "false")
        self.assertEqual(data.get("peer_limit_per_torrent"), "60")

        # 5. Executa safe-storage-reboot
        res = self.sb.run_control("safe-storage-reboot")
        self.assertEqual(res.returncode, 0, f"Falha ao executar safe-storage-reboot: {res.stderr}")
        self.assertEqual(res.stdout.strip(), "ok")

        # 6. Verifica existencia e parametros do init script ark-safe-shutdown
        init_script = os.path.join(REPO_DIR, "root", "etc", "init.d", "ark-safe-shutdown")
        self.assertTrue(os.path.isfile(init_script), "Script ark-safe-shutdown nao encontrado!")
        with open(init_script, "r") as f:
            content = f.read()
        self.assertIn("STOP=05", content)
        self.assertIn("ark_safe_storage_reboot", content)

    def test_11_install_stage_telemetry(self):
        """Verifica se os comandos de telemetria de estagio retornam JSON valido com chaves corretas"""
        # 1. feature-install-missing-stage
        res = self.sb.run_control("feature-install-missing-stage")
        self.assertEqual(res.returncode, 0, f"Falha ao executar feature-install-missing-stage: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("stage", data)
        self.assertIn("step", data)
        self.assertIn("total", data)
        self.assertIn("percent", data)
        self.assertIn("message", data)

        # 2. ez-setup-install-stage
        res2 = self.sb.run_control("ez-setup-install-stage")
        self.assertEqual(res2.returncode, 0, f"Falha ao executar ez-setup-install-stage: {res2.stderr}")
        data2 = json.loads(res2.stdout)
        self.assertIn("stage", data2)
        self.assertIn("step", data2)
        self.assertIn("total", data2)
        self.assertIn("percent", data2)
        self.assertIn("message", data2)

        # 3. Testa leitura com arquivo de estagio simulado (isolado sob $ARK_ROOT/tmp - L7-P0-32)
        try:
            self.sb.run_sh('mkdir -p "$ARK_ROOT/tmp" && printf \'{"stage":"installing","step":3,"total":5,"percent":60,"message":"Instalando sqm..."}\' > "$ARK_ROOT/tmp/equipe-dashboard-install-missing.stage"')
            res3 = self.sb.run_control("feature-install-missing-stage")
            self.assertEqual(res3.returncode, 0)
            data3 = json.loads(res3.stdout)
            self.assertEqual(data3.get("stage"), "installing")
            self.assertEqual(data3.get("percent"), 60)
            self.assertEqual(data3.get("step"), 3)
            self.assertEqual(data3.get("total"), 5)
        finally:
            self.sb.run_sh('rm -f "$ARK_ROOT/tmp/equipe-dashboard-install-missing.stage"')

    def test_12_dhcpv6_orphan_cleanup_and_wan6_canonical_sanitization(self):
        """Verifica se WAN6 sem alias @wan e odhcp6c orfaos sao detectados e saneados pelo ark-doctor e rotinas de boot"""
        # 1. Configura wan6 de forma nao-canonica (device 'wan' em vez de '@wan') e sem reqaddress/reqprefix
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        self.sb.uci_set("network.wan6.device=wan")

        # 2. Executa ark-doctor sem fix -> deve emitir WARN em "Blindagem WAN6 e DHCPv6"
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0, f"Falha ao rodar ark-doctor: {res.stderr}")
        report = json.loads(res.stdout)
        wan6_checks = [c for c in report.get("checks", []) if "Blindagem WAN6" in c.get("name", "")]
        self.assertTrue(len(wan6_checks) > 0, "Checagem de blindagem WAN6 nao encontrada no doctor!")
        self.assertEqual(wan6_checks[0].get("status"), "WARN")

        # 3. Executa ark-doctor com --fix
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0, f"Falha ao rodar ark-doctor --fix: {res_fix.stderr}")
        report_fix = json.loads(res_fix.stdout)
        wan6_fix_checks = [c for c in report_fix.get("checks", []) if "Blindagem WAN6" in c.get("name", "")]
        self.assertEqual(wan6_fix_checks[0].get("status"), "FIXED")

        # 4. Verifica se a interface foi sanitizada para @wan, reqaddress=try, reqprefix=auto e norelease=1
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "@wan")
        self.assertEqual(self.sb.uci_get("network.wan6.reqaddress"), "try")
        self.assertEqual(self.sb.uci_get("network.wan6.reqprefix"), "auto")
        self.assertEqual(self.sb.uci_get("network.wan6.norelease"), "1")

        # 5. Nova auditoria sem fix -> deve reportar OK
        res_ok = self.sb.run_control("ark-doctor", "--json")
        report_ok = json.loads(res_ok.stdout)
        wan6_ok_checks = [c for c in report_ok.get("checks", []) if "Blindagem WAN6" in c.get("name", "")]
        self.assertEqual(wan6_ok_checks[0].get("status"), "OK")

        # 6. Testa caso especifico de device fisico prefixado com arroba (@eth0 em vez de @wan)
        self.sb.uci_set("network.wan6.device=@eth0")
        res_eth = self.sb.run_control("ark-doctor", "--json")
        rep_eth = json.loads(res_eth.stdout)
        wan6_eth = [c for c in rep_eth.get("checks", []) if "Blindagem WAN6" in c.get("name", "")]
        self.assertEqual(wan6_eth[0].get("status"), "WARN")

        # Fix deve corrigir @eth0 para @wan
        res_eth_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        rep_eth_fix = json.loads(res_eth_fix.stdout)
        wan6_eth_fixed = [c for c in rep_eth_fix.get("checks", []) if "Blindagem WAN6" in c.get("name", "")]
        self.assertEqual(wan6_eth_fixed[0].get("status"), "FIXED")
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "@wan")

        # 7. Testa execucao direta de ark_cleanup_dhcpv6_orphans e ark_sanitize_wan6_config via shell
        res_sh = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh" && ark_sanitize_wan6_config && ark_cleanup_dhcpv6_orphans')
        self.assertEqual(res_sh.returncode, 0, f"Falha ao executar funcoes diretamente: {res_sh.stderr}")

    def test_13_wifi_factory_autoenable_and_user_preservation(self):
        """Verifica auto-ativacao inteligente de Wi-Fi de fabrica e preservacao estrita da escolha do usuario"""
        # 1. Configura ambiente virgem de fabrica OpenWrt (todos os radios com disabled='1')
        wifi_cfg = os.path.join(self.sb.etc_config, "wireless")
        with open(wifi_cfg, "w") as f:
            f.write("""
config wifi-device 'radio0'
	option type 'mac80211'
	option path 'platform/18000000.wmac'
	option channel '1'
	option band '2g'
	option htmode 'HE20'
	option disabled '1'

config wifi-device 'radio1'
	option type 'mac80211'
	option path 'platform/18000000.wmac+1'
	option channel '36'
	option band '5g'
	option htmode 'HE80'
	option disabled '1'

config wifi-iface 'default_radio0'
	option device 'radio0'
	option network 'lan'
	option mode 'ap'
	option ssid 'Ark-2.4G'
	option encryption 'psk2'
	option key 'admin0100'

config wifi-iface 'default_radio1'
	option device 'radio1'
	option network 'lan'
	option mode 'ap'
	option ssid 'Ark-5G'
	option encryption 'psk2'
	option key 'admin0100'
""")

        # 2. Executa ark-doctor sem fix -> deve emitir WARN (padrao de fabrica bloqueado)
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0, f"Falha ao rodar ark-doctor: {res.stderr}")
        report = json.loads(res.stdout)
        wifi_checks = [c for c in report.get("checks", []) if "Blindagem de Radios Wi-Fi" in c.get("name", "")]
        self.assertTrue(len(wifi_checks) > 0, "Checagem de Wi-Fi ausente no doctor!")
        self.assertEqual(wifi_checks[0].get("status"), "WARN")

        # 3. Executa ark-doctor com --fix -> deve ativar os radios
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        wifi_fix_checks = [c for c in report_fix.get("checks", []) if "Blindagem de Radios Wi-Fi" in c.get("name", "")]
        self.assertEqual(wifi_fix_checks[0].get("status"), "FIXED")
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.radio1.disabled"), "0")

        # 4. Simula o usuario desativando o Wi-Fi voluntariamente via painel (wifi-toggle main 0)
        res_toggle = self.sb.run_control("wifi-toggle", "main", "0")
        self.assertEqual(res_toggle.returncode, 0, f"Falha no toggle Wi-Fi: {res_toggle.stderr}")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.wifi_user_disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.disabled"), "1")

        # 5. Executa ark-doctor com --fix com a escolha do usuario persistida
        res_doctor_user = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_doctor_user.returncode, 0)
        report_user = json.loads(res_doctor_user.stdout)
        wifi_user_checks = [c for c in report_user.get("checks", []) if "Blindagem de Radios Wi-Fi" in c.get("name", "")]
        self.assertEqual(wifi_user_checks[0].get("status"), "OK")
        self.assertIn("preservado", wifi_user_checks[0].get("message", "").lower())
        # Os rádios NÃO podem ter sido religados!
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.disabled"), "1")

        # 6. Simula o usuario religando o Wi-Fi via painel (wifi-toggle main 1)
        res_re_enable = self.sb.run_control("wifi-toggle", "main", "1")
        self.assertEqual(res_re_enable.returncode, 0)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.wifi_user_disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.radio1.disabled"), "0")

    def test_14_lan_save_dns_sync_on_router_ip_change(self):
        """Verifica se lan-save substitui automaticamente o IP antigo do roteador na lista de DNS para o novo IP"""
        # Configura IP LAN inicial como 192.168.1.1
        self.sb.uci_set("network.lan.ipaddr=192.168.1.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")

        # Simula salvar com novo IP 192.168.30.1, mas onde o DNS continha o IP antigo 192.168.1.1
        res = self.sb.run_control(
            "lan-save",
            "mode=manual",
            "router_ip=192.168.30.1",
            "netmask=255.255.255.0",
            "start_ip=192.168.30.10",
            "end_ip=192.168.30.254",
            "dns=192.168.1.1 1.1.1.1 9.9.9.9"
        )
        self.assertEqual(res.returncode, 0, f"Falha ao executar lan-save: {res.stderr}")
        self.assertEqual(self.sb.uci_get("network.lan.ipaddr"), "192.168.30.1")

        # Verifica se na dhcp_option o 192.168.1.1 virou 192.168.30.1
        dhcp_opt = self.sb.uci_get("dhcp.lan.dhcp_option")
        self.assertIn("6,192.168.30.1,1.1.1.1,9.9.9.9", dhcp_opt)
        self.assertNotIn("192.168.1.1", dhcp_opt)

    def test_15_mtu_duplicate_device_sanitization_and_kernel_audit(self):
        """Verifica se secoes device duplicadas sao detectadas pelo ark-doctor e saneadas com --fix"""
        # 1. Cria propositalmente a condicao de duplicata (anonima com 1508 + nomeada sem MTU)
        net_cfg = os.path.join(self.sb.etc_config, "network")
        with open(net_cfg, "a", encoding="utf-8") as f:
            f.write("""
config device
	option name 'eth1'
	option mtu '1508'

config device 'wan_eth1'
	option name 'eth1'
	option macaddr '34:66:79:68:E6:97'
""")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.mtu=1500")

        # 2. Executa ark-doctor sem fix -> DEVE falhar acusando secoes duplicadas
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        report = json.loads(res.stdout)
        mtu_checks = [c for c in report.get("checks", []) if "MTU Baby Jumbo (wan)" in c.get("name", "")]
        self.assertTrue(len(mtu_checks) > 0, "Checagem de MTU Baby Jumbo nao encontrada!")
        self.assertEqual(mtu_checks[0].get("status"), "FAIL")
        self.assertIn("duplicadas", mtu_checks[0].get("message", ""))

        # 3. Executa ark-doctor com --fix -> DEVE sanear
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        mtu_fix_checks = [c for c in report_fix.get("checks", []) if "MTU Baby Jumbo (wan)" in c.get("name", "")]
        self.assertEqual(mtu_fix_checks[0].get("status"), "FIXED")

        # 4. Verifica se a duplicata foi eliminada e se MTU 1508 foi preservado
        dev_count = 0
        res_show = self.sb.run_sh("uci show network | grep -E '\\.name=.eth1.'")
        dev_count = len([l for l in res_show.stdout.strip().split("\n") if l.strip()])
        self.assertEqual(dev_count, 1, f"Ainda ha duplicatas de device para eth1! Encontradas: {dev_count}")

        # 5. Executa auditoria novamente -> DEVE dar OK
        res_ok = self.sb.run_control("ark-doctor", "--json")
        report_ok = json.loads(res_ok.stdout)
        mtu_ok_checks = [c for c in report_ok.get("checks", []) if "MTU Baby Jumbo (wan)" in c.get("name", "")]
        self.assertEqual(mtu_ok_checks[0].get("status"), "OK")

    def test_16_ipv6_coherence_dashboard_wan_lan_audit_and_autofix(self):
        """Verifica se o ark-doctor valida e auto-corrige a coerencia entre Dashboard, WAN e LAN IPv6"""
        # 1. Simula cenário real: Dashboard dual_stack + WAN IPv6 ativa, mas LAN com RA/DHCPv6 disabled (Blackhole)
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.ipv6=1")
        self.sb.uci_set("network.wan.delegate=1")
        self.sb.uci_set("dhcp.lan.ra=disabled")
        self.sb.uci_set("dhcp.lan.dhcpv6=disabled")

        # Doctor sem fix -> DEVE falhar
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        report = json.loads(res.stdout)
        v6_checks = [c for c in report.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertTrue(len(v6_checks) > 0, "Checagem de Coerência IPv6 nao encontrada!")
        self.assertEqual(v6_checks[0].get("status"), "FAIL")

        # Doctor com --fix -> DEVE reparar e reativar server na LAN
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        v6_fix_checks = [c for c in report_fix.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertEqual(v6_fix_checks[0].get("status"), "FIXED")

        # Confere valores no UCI
        res_ra = self.sb.run_sh("uci -q get dhcp.lan.ra").stdout.strip()
        res_dhcpv6 = self.sb.run_sh("uci -q get dhcp.lan.dhcpv6").stdout.strip()
        self.assertEqual(res_ra, "server")
        self.assertEqual(res_dhcpv6, "server")

        # Auditoria subsequente -> DEVE dar OK
        res_ok = self.sb.run_control("ark-doctor", "--json")
        report_ok = json.loads(res_ok.stdout)
        v6_ok = [c for c in report_ok.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertEqual(v6_ok[0].get("status"), "OK")

        # 2. Testa cenário oposto: Modo IPv4 Puro configurado, mas LAN com RA 'server' ativo
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=ipv4_only")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")
        self.sb.run_sh("uci -q delete dhcp.@dnsmasq[0].filter_aaaa")

        res_v4_fail = self.sb.run_control("ark-doctor", "--json")
        report_v4_fail = json.loads(res_v4_fail.stdout)
        v6_v4_fail = [c for c in report_v4_fail.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertEqual(v6_v4_fail[0].get("status"), "FAIL")

        # Doctor com --fix no modo IPv4 Puro -> DEVE desativar anúncios e ativar filter_aaaa
        res_v4_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        report_v4_fix = json.loads(res_v4_fix.stdout)
        v6_v4_fixed = [c for c in report_v4_fix.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertEqual(v6_v4_fixed[0].get("status"), "FIXED")

        self.assertEqual(self.sb.run_sh("uci -q get dhcp.lan.ra").stdout.strip(), "disabled")
        self.assertEqual(self.sb.run_sh("uci -q get dhcp.lan.dhcpv6").stdout.strip(), "disabled")
        self.assertEqual(self.sb.run_sh("uci -q get dhcp.@dnsmasq[0].filter_aaaa").stdout.strip(), "1")

    def test_17_shell_scripts_integrity_and_collision_audit(self):
        """Audita preventivamente todos os scripts .sh contra sobreposição de funções, sintaxe e regras de firewall"""
        audit_script = os.path.join(REPO_DIR, "scripts", "audit_shell_scripts.py")
        import subprocess
        res = subprocess.run([sys.executable, audit_script], capture_output=True, text=True, encoding="utf-8", errors="replace")
        self.assertEqual(res.returncode, 0, f"Falha na auditoria de scripts shell:\n{res.stdout}\n{res.stderr}")

    def test_18_mwan3_orphan_garbage_collector_and_audit(self):
        """Verifica se seções, membros e políticas órfãs do mwan3 são detectadas e eliminadas pelo ark-doctor"""
        # Garante wan e wan2 ativas no network
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=lan4")
        self.sb.uci_set("network.wan2=interface")
        self.sb.uci_set("network.wan2.proto=pppoe")
        self.sb.uci_set("network.wan2.device=lan3")

        # Injeta lixo/órfãos no mwan3 (como a wan3 que foi removida)
        self.sb.uci_set("mwan3.wan3=interface")
        self.sb.uci_set("mwan3.wan3.enabled=1")
        self.sb.uci_set("mwan3.wan3_m1_w3=member")
        self.sb.uci_set("mwan3.wan3_m1_w3.interface=wan3")
        self.sb.uci_set("mwan3.wan3_only=policy")
        self.sb.uci_set("mwan3.test_orphan_rule=rule")
        self.sb.uci_set("mwan3.test_orphan_rule.dest_port=9999")
        self.sb.uci_set("mwan3.test_orphan_rule.use_policy=wan3_only")

        # Doctor sem fix -> DEVE avisar a presença de órfãos
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        report = json.loads(res.stdout)
        mwan_checks = [c for c in report.get("checks", []) if "Multi-WAN" in c.get("name", "")]
        self.assertTrue(len(mwan_checks) > 0, "Checagem de Integridade do Multi-WAN não encontrada!")
        self.assertEqual(mwan_checks[0].get("status"), "WARN")

        # Doctor com --fix -> DEVE purgar os órfãos
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        mwan_fix_checks = [c for c in report_fix.get("checks", []) if "Multi-WAN" in c.get("name", "")]
        self.assertEqual(mwan_fix_checks[0].get("status"), "FIXED")

        # Verifica se o lixo foi removido do UCI
        self.assertIsNone(self.sb.uci_get("mwan3.wan3"))
        self.assertIsNone(self.sb.uci_get("mwan3.wan3_m1_w3"))
        self.assertIsNone(self.sb.uci_get("mwan3.wan3_only"))
        
        # A regra que apontava para wan3_only deve ter sido saneada para wan_then_wan2
        rule_pol = self.sb.uci_get("mwan3.test_orphan_rule.use_policy")
        self.assertEqual(rule_pol, "wan_then_wan2")

        # Nova auditoria -> DEVE estar OK
        res_ok = self.sb.run_control("ark-doctor", "--json")
        report_ok = json.loads(res_ok.stdout)
        mwan_ok = [c for c in report_ok.get("checks", []) if "Multi-WAN" in c.get("name", "")]
        self.assertEqual(mwan_ok[0].get("status"), "OK")

    def test_19_ipv6_modes_switching_and_slaac_safety(self):
        """Valida que alternar modos (ipv4_only, dual_stack, ipv6_only) preserva coerencia de SLAAC e nao ressuscita RA em IPv4 puro."""
        # 1. Modo IPv4 Puro: RA e DHCPv6 desativados
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=ipv4_only")
        self.sb.uci_set("dhcp.lan.ra=disabled")
        self.sb.uci_set("dhcp.lan.dhcpv6=disabled")
        self.sb.uci_set("dhcp.@dnsmasq[0].filter_aaaa=1")
        
        # Doctor DEVE aprovar IPv4 Puro como OK
        res_v4 = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res_v4.returncode, 0)
        rep_v4 = json.loads(res_v4.stdout)
        slaac_v4 = [c for c in rep_v4.get("checks", []) if "Compatibilidade SLAAC Apple" in c.get("name", "")]
        self.assertTrue(len(slaac_v4) > 0)
        self.assertEqual(slaac_v4[0].get("status"), "OK")
        self.assertIn("Modo IPv4 Puro", slaac_v4[0].get("message", ""))

        # 2. Modo Dual Stack com tentativa de managed-config e WAN IP na LAN
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        self.sb.uci_set("network.wan6.device=@wan")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")
        self.sb.uci_set("dhcp.@dnsmasq[0].filter_aaaa=0")
        self.sb.uci_set("dhcp.lan.ra_flags=managed-config")
        self.sb.uci_set("network.lan.ip6addr=2804:c88:feca:e2a2::1/64")

        # Doctor DEVE acusar FAIL para managed-config e FAIL para WAN IP na LAN
        res_fail = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res_fail.returncode, 0)
        rep_fail = json.loads(res_fail.stdout)
        slaac_fail = [c for c in rep_fail.get("checks", []) if "Compatibilidade SLAAC Apple" in c.get("name", "")]
        pfx_fail = [c for c in rep_fail.get("checks", []) if "Isolamento de Sub-rede WAN/LAN" in c.get("name", "")]
        self.assertEqual(slaac_fail[0].get("status"), "FAIL")
        self.assertEqual(pfx_fail[0].get("status"), "FAIL")

        # Doctor com --fix DEVE auto-reparar ambos
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        rep_fix = json.loads(res_fix.stdout)
        slaac_fix = [c for c in rep_fix.get("checks", []) if "Compatibilidade SLAAC Apple" in c.get("name", "")]
        pfx_fix = [c for c in rep_fix.get("checks", []) if "Isolamento de Sub-rede WAN/LAN" in c.get("name", "")]
        self.assertEqual(slaac_fix[0].get("status"), "FIXED")
        self.assertEqual(pfx_fix[0].get("status"), "FIXED")

        # 3. Garante que managed-config sumiu e WAN IP sumiu
        self.assertNotIn("managed-config", self.sb.uci_get("dhcp.lan.ra_flags") or "")
        self.assertIn("other-config", self.sb.uci_get("dhcp.lan.ra_flags") or "")
        self.assertIsNone(self.sb.uci_get("network.lan.ip6addr"))

    def test_20_sqm_flow_offload_mutual_exclusion(self):
        """Verifica a trava de exclusao mutua estrita entre Fastpath (Flow Offload) e SQM/CAKE"""
        self.sb.uci_set("mwan3.wan2.enabled=0")
        # 1. Ativa SQM na WAN
        res_sqm = self.sb.run_control("wan-optimize-set", "iface=wan", "linklayer_profile=pppoe_28", "enable_sqm=1")
        self.assertEqual(res_sqm.returncode, 0)
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # 2. Agora o usuario ativa Flow Offload (Fastpath)
        res_flow = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(res_flow.returncode, 0)
        # Fastpath deve estar 1
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        # Mas SQM deve ter sido desligado pela trava para evitar conflito/bugs!
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "0")

        # 3. Agora o usuario reativa SQM via sqm-save-v2
        res_sqm2 = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|950000|950000|ethernet|28|diffserv4|diffserv4")
        self.assertEqual(res_sqm2.returncode, 0)
        self.assertEqual(self.sb.uci_get("sqm.wan1.enabled"), "1")
        # Trava: Fastpath no firewall deve ter sido desligado automaticamente!
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

    def test_21_ark_doctor_sqm_overhead_audit_and_autofix(self):
        """Verifica se o ark-doctor audita e auto-corrige o enquadramento e overhead do SQM/CAKE"""
        # 1. Corrompe overhead e mpu na WAN1 (PPPoE) para valores incorretos (ex: 18B sem mpu)
        self.sb.uci_set("sqm.wan1.overhead=18")
        self.sb.uci_set("sqm.wan1.mpu=0")
        self.sb.uci_set("sqm.wan1.linklayer=none")

        # Auditoria sem fix -> DEVE acusar FAIL
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        report = json.loads(res.stdout)
        ov_checks = [c for c in report.get("checks", []) if "SQM Overhead wan" in c.get("name", "")]
        self.assertTrue(len(ov_checks) > 0, "Checagem de SQM Overhead nao encontrada!")
        self.assertEqual(ov_checks[0].get("status"), "FAIL")

        # Auditoria com --fix -> DEVE reparar para 44B ethernet mpu 64
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        report_fix = json.loads(res_fix.stdout)
        ov_fixed = [c for c in report_fix.get("checks", []) if "SQM Overhead wan" in c.get("name", "")]
        self.assertEqual(ov_fixed[0].get("status"), "FIXED")

        # Valida que as chaves UCI foram persistidas com o padrao canonico GPON (44B / MPU 84)
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "44")
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "ethernet")
        self.assertEqual(self.sb.uci_get("sqm.wan1.mpu"), "84")

        # Nova auditoria -> DEVE estar OK
        res_ok = self.sb.run_control("ark-doctor", "--json")
        report_ok = json.loads(res_ok.stdout)
        ov_ok = [c for c in report_ok.get("checks", []) if "SQM Overhead wan" in c.get("name", "")]
        self.assertEqual(ov_ok[0].get("status"), "OK")

        # 2. Testa mudanca para DHCP (DOCSIS/Cabo) com overhead desalinhado de PPPoE (44B)
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.ark_wan_media=docsis")
        res_dhcp_fail = self.sb.run_control("ark-doctor", "--json")
        rep_dhcp_fail = json.loads(res_dhcp_fail.stdout)
        ov_dhcp_fail = [c for c in rep_dhcp_fail.get("checks", []) if "SQM Overhead wan" in c.get("name", "")]
        self.assertEqual(ov_dhcp_fail[0].get("status"), "FAIL")

        # Fix no DHCP -> DEVE calibrar para 18B ethernet mpu 64
        res_dhcp_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        rep_dhcp_fix = json.loads(res_dhcp_fix.stdout)
        ov_dhcp_fix = [c for c in rep_dhcp_fix.get("checks", []) if "SQM Overhead wan" in c.get("name", "")]
        self.assertEqual(ov_dhcp_fix[0].get("status"), "FIXED")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "18")
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "ethernet")
        self.assertEqual(self.sb.uci_get("sqm.wan1.mpu"), "64")

    def test_22_ping_targets_ipv6_and_mwan3_isolation(self):
        """Valida selecao de alvos IPv6 e isolamento estrito contra mwan3 IPv4 track_ip"""
        # 1. Configura mwan3 basico simulado
        self.sb.uci_set("mwan3.wan=interface")
        self.sb.uci_set("mwan3.wan.enabled=1")

        # 2. Testa Cloudflare IPv6
        res_set = self.sb.run_control("ping-target-set", "cloudflare_v6")
        self.assertEqual(res_set.returncode, 0, f"Falha no ping-target-set: {res_set.stderr}")
        data_set = json.loads(res_set.stdout)
        self.assertTrue(data_set.get("ok"))
        self.assertEqual(data_set.get("target"), "cloudflare_v6")

        # Checa ping-target-get
        res_get = self.sb.run_control("ping-target-get")
        self.assertEqual(res_get.returncode, 0)
        data_get = json.loads(res_get.stdout)
        self.assertEqual(data_get.get("target"), "cloudflare_v6")
        self.assertEqual(data_get.get("resolved_ip"), "2606:4700:4700::1111")
        self.assertIn("Cloudflare IPv6", data_get.get("label", ""))

        # Valida que mwan3 track_ip nao recebeu enderecos IPv6 com ":"
        mwan_tracks = self.sb.uci_get("mwan3.wan.track_ip")
        if mwan_tracks:
            for ip in mwan_tracks.split():
                self.assertNotIn(":", ip, f"Endereco IPv6 vazou para mwan3 IPv4 track_ip: {ip}")

        # 3. Testa Google IPv6 e Quad9 IPv6
        for v6_target, expected_ip in [("google_v6", "2001:4860:4860::8888"), ("quad9_v6", "2620:fe::fe")]:
            res = self.sb.run_control("ping-target-set", v6_target)
            self.assertEqual(res.returncode, 0)
            res_g = self.sb.run_control("ping-target-get")
            d_g = json.loads(res_g.stdout)
            self.assertEqual(d_g.get("target"), v6_target)
            self.assertEqual(d_g.get("resolved_ip"), expected_ip)

        # 4. Testa custom com IPv6
        res_custom = self.sb.run_control("ping-target-set", "custom", "2804:cafe::1")
        self.assertEqual(res_custom.returncode, 0)
        res_cg = self.sb.run_control("ping-target-get")
        d_cg = json.loads(res_cg.stdout)
        self.assertEqual(d_cg.get("target"), "custom")
        self.assertEqual(d_cg.get("resolved_ip"), "2804:cafe::1")

        # mwan3 ainda limpo de ':'
        mwan_tracks = self.sb.uci_get("mwan3.wan.track_ip")
        if mwan_tracks:
            for ip in mwan_tracks.split():
                self.assertNotIn(":", ip, f"IPv6 customizado vazou para mwan3: {ip}")

    def test_23_doctor_status_log_and_persistence(self):
        """Valida comandos do Ark Doctor: doctor-status, doctor-log, doctor-run e persistencia de estado."""
        # 1. Executa doctor-run
        res_run = self.sb.run_control("doctor-run")
        self.assertEqual(res_run.returncode, 0, f"Falha no doctor-run: {res_run.stderr}")
        data_run = json.loads(res_run.stdout)
        self.assertIn("status", data_run)
        self.assertIn("checks", data_run)
        self.assertIn("timestamp", data_run)
        self.assertIn("date", data_run)

        # 2. Executa doctor-status -> DEVE retornar estado identico ou compativel
        res_status = self.sb.run_control("doctor-status")
        self.assertEqual(res_status.returncode, 0, f"Falha no doctor-status: {res_status.stderr}")
        data_status = json.loads(res_status.stdout)
        self.assertEqual(data_status.get("status"), data_run.get("status"))
        self.assertEqual(data_status.get("timestamp"), data_run.get("timestamp"))
        self.assertEqual(len(data_status.get("checks", [])), len(data_run.get("checks", [])))

        # 3. Executa doctor-log -> DEVE conter historico de execucao do Ark Doctor
        res_log = self.sb.run_control("doctor-log")
        self.assertEqual(res_log.returncode, 0, f"Falha no doctor-log: {res_log.stderr}")
        self.assertIn("Ark Doctor Audit", res_log.stdout)

        # 4. Executa doctor-fix
        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0, f"Falha no doctor-fix: {res_fix.stderr}")
        data_fix = json.loads(res_fix.stdout)
        self.assertIn("fixes_applied", data_fix)

    def test_24_upnp_stun_cgnat_auto_activation(self):
        """Valida que quando UPnP esta ativo, o Ark Doctor audita e ativa STUN (stun.cloudflare.com) para atravessamento de CGNAT."""
        # 1. Cria config do upnpd com use_stun=0
        upnp_cfg = os.path.join(self.sb.etc_config, "upnpd")
        with open(upnp_cfg, "w", encoding="utf-8") as f:
            f.write("config upnpd 'config'\n\toption enabled '1'\n\toption use_stun '0'\n\toption stun_host ''\n")

        # 2. Executa doctor-run (modo auditoria sem fix) -> DEVE gerar WARN na checagem de STUN
        res_audit = self.sb.run_control("doctor-run")
        self.assertEqual(res_audit.returncode, 0)
        data_audit = json.loads(res_audit.stdout)
        stun_check = next((c for c in data_audit.get("checks", []) if "STUN" in c.get("name", "")), None)
        self.assertIsNotNone(stun_check, "Checagem de STUN UPnP nao encontrada")
        self.assertEqual(stun_check.get("status"), "WARN")

        # 3. Executa doctor-fix -> DEVE autoconsertar e ativar STUN Cloudflare
        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0)
        data_fix = json.loads(res_fix.stdout)
        stun_check_fix = next((c for c in data_fix.get("checks", []) if "STUN" in c.get("name", "")), None)
        self.assertIsNotNone(stun_check_fix)
        self.assertEqual(stun_check_fix.get("status"), "FIXED")

        # 4. Verifica persistencia no UCI
        self.assertEqual(self.sb.uci_get("upnpd.config.use_stun"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_host"), "stun.cloudflare.com")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_port"), "3478")

        # 5. Nova auditoria deve reportar OK
        res_ok = self.sb.run_control("doctor-run")
        data_ok = json.loads(res_ok.stdout)
        stun_check_ok = next((c for c in data_ok.get("checks", []) if "STUN" in c.get("name", "")), None)
        self.assertEqual(stun_check_ok.get("status"), "OK")

    def test_25_wifi_mobile_stability_rekey_and_twt_audit_and_autofix(self):
        """Valida que o Ark Doctor audita e corrige parâmetros de estabilidade Wi-Fi Mobile & IoT (wpa_group_rekey=86400 em não-isoladas / 0 em 2.4G isolada, disassoc_low_ack=0, twt_responder=0)."""
        # 1. Configura interface wireless com vulnerabilidades conhecidas (sem rekey calibrado, sem lowack, com twt_responder=1)
        wifi_cfg = os.path.join(self.sb.etc_config, "wireless")
        with open(wifi_cfg, "w") as f:
            f.write("""
config wifi-device 'radio0'
\toption type 'mac80211'
\toption band '2g'
\toption twt_responder '1'

config wifi-device 'radio1'
\toption type 'mac80211'
\toption band '5g'
\toption twt_responder '1'

config wifi-iface 'default_radio0'
\toption device 'radio0'
\toption mode 'ap'
\toption ssid 'Ark-2.4G'
\toption encryption 'psk2'
\toption key 'admin0100'
\toption wpa_group_rekey '300'
\toption disassoc_low_ack '1'

config wifi-iface 'iot_radio0'
\toption device 'radio0'
\toption mode 'ap'
\toption ssid 'Ark-IoT'
\toption encryption 'psk2'
\toption key 'admin0100'
\toption isolate '1'
\toption wpa_group_rekey '300'
\toption disassoc_low_ack '1'

config wifi-iface 'default_radio1'
\toption device 'radio1'
\toption mode 'ap'
\toption ssid 'Ark-5G'
\toption encryption 'sae-mixed'
\toption key 'admin0100'
\toption wpa_group_rekey '300'
\toption disassoc_low_ack '1'
""")

        # 2. Executa doctor-run -> DEVE gerar WARN
        res_audit = self.sb.run_control("doctor-run")
        self.assertEqual(res_audit.returncode, 0)
        data_audit = json.loads(res_audit.stdout)
        wifi_check = next((c for c in data_audit.get("checks", []) if "Estabilidade Wi-Fi Mobile" in c.get("name", "")), None)
        self.assertIsNotNone(wifi_check, "Checagem de Estabilidade Wi-Fi Mobile & IoT não encontrada!")
        self.assertEqual(wifi_check.get("status"), "WARN")

        # 3. Executa doctor-fix -> DEVE reparar (FIXED)
        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0)
        data_fix = json.loads(res_fix.stdout)
        wifi_check_fix = next((c for c in data_fix.get("checks", []) if "Estabilidade Wi-Fi Mobile" in c.get("name", "")), None)
        self.assertIsNotNone(wifi_check_fix)
        self.assertEqual(wifi_check_fix.get("status"), "FIXED")

        # 4. Verifica persistencia no UCI (86400 em nao-isoladas; 0 em 2.4G isolada conforme ark_roaming_target_rekey)
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.wpa_group_rekey"), "86400")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disassoc_low_ack"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.skip_inactivity_poll"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "600")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.multicast_to_unicast"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.dtim_period"), "1")
        self.assertEqual(self.sb.uci_get("wireless.iot_radio0.wpa_group_rekey"), "0")
        self.assertEqual(self.sb.uci_get("wireless.iot_radio0.disassoc_low_ack"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.wpa_group_rekey"), "86400")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.disassoc_low_ack"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.skip_inactivity_poll"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.max_inactivity"), "600")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.multicast_to_unicast"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.radio0.twt_responder"))
        self.assertEqual(self.sb.uci_get("wireless.radio0.he_twt_required"), "0")
        self.assertEqual(self.sb.uci_get("wireless.radio0.legacy_rates"), "0")

        # 5. Nova auditoria deve reportar OK
        res_ok = self.sb.run_control("doctor-run")
        data_ok = json.loads(res_ok.stdout)
        wifi_check_ok = next((c for c in data_ok.get("checks", []) if "Estabilidade Wi-Fi Mobile" in c.get("name", "")), None)
        self.assertEqual(wifi_check_ok.get("status"), "OK")

    def test_27_dmz_set_and_cross_module_primitives(self):
        """Verifica se dmz-set e dmz-status funcionam sem erro de funcao ausente entre modulos (same_managed_subnet / find_dhcp_host)"""
        # IP fora da LAN (192.168.73.1/24) deve ser rejeitado com codigo 2
        res_bad = self.sb.run_control("dmz-set", "1", "192.168.99.50", "AA:BB:CC:DD:EE:FF", "PS5")
        self.assertEqual(res_bad.returncode, 2)

        # IP dentro da LAN deve configurar redirect DMZ e reserva DHCP sem erro
        res_ok = self.sb.run_control("dmz-set", "1", "192.168.73.50", "AA:BB:CC:DD:EE:FF", "PS5")
        self.assertEqual(res_ok.returncode, 0, f"Erro em dmz-set: {res_ok.stderr}")
        self.assertEqual(self.sb.uci_get("firewall.ark_dmz.dest_ip"), "192.168.73.50")

        res_status = self.sb.run_control("dmz-status")
        self.assertEqual(res_status.returncode, 0, f"Erro em dmz-status: {res_status.stderr}")
        st = json.loads(res_status.stdout)
        self.assertTrue(st.get("enabled"))
        self.assertEqual(st.get("dest_ip"), "192.168.73.50")
        self.assertEqual(st.get("mac"), "AA:BB:CC:DD:EE:FF")
        self.assertEqual(st.get("name"), "PS5")

    def test_28_device_bandwidth_limits_burst_and_ipv6(self):
        """[B1] Verifica se o limitador por dispositivo gera burst proporcional (3x) e regras IPv4 + IPv6 + MAC no nftables"""
        # Simula vizinho IPv6 GUA para o MAC aa:bb:cc:dd:ee:55 no wrapper 'ip'
        ip_wrapper = os.path.join(self.sb.bin_dir, "ip")
        with open(ip_wrapper, "w") as f:
            f.write("""#!/bin/sh
if [ "$1" = "-6" ] && [ "$2" = "neigh" ]; then
    echo "2804:14d:1:2::55 dev br-lan lladdr aa:bb:cc:dd:ee:55 REACHABLE"
    echo "fe80::1 dev br-lan lladdr aa:bb:cc:dd:ee:55 REACHABLE"
    exit 0
fi
exit 0
""")
        os.chmod(ip_wrapper, 0o755)

        res = self.sb.run_control(
            "device-save",
            "AA:BB:CC:DD:EE:55",
            "SmartTV-Sala",
            "reserved",
            "192.168.73.55",
            "0",
            "AF41",
            "default",
            "1",
            "100",
            "50",
            "default",
            "0",
            "0",
            "",
            "1",
            "1",
            "",
            "0"
        )
        self.assertEqual(res.returncode, 0, f"Falha em device-save: {res.stderr}")

        nft_file = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_device_limits.nft")
        self.assertTrue(os.path.isfile(nft_file), "Arquivo ark_device_limits.nft nao foi gerado!")
        with open(nft_file, "r") as f:
            nft_content = f.read()

        # Verifica conversao 100 Mbps -> 12500 kbytes/s com burst proporcional de 250ms (3125 kbytes) e 50 Mbps -> 6250 kbytes/s (burst 1562 kbytes)
        self.assertIn("limit rate over 12500 kbytes/second burst 3125 kbytes drop", nft_content)
        self.assertIn("limit rate over 6250 kbytes/second burst 1562 kbytes drop", nft_content)
        # Verifica IPv4 + IPv6 GUA (ignorando fe80::) + MAC
        self.assertIn("ip daddr 192.168.73.55", nft_content)
        self.assertIn("ip6 daddr 2804:14d:1:2::55", nft_content)
        self.assertNotIn("fe80::1", nft_content)
        self.assertIn("ether saddr aa:bb:cc:dd:ee:55", nft_content)

    def test_29_sqm_layer_cake_and_dscp_wash(self):
        """[B2] Verifica se ensure_sqm_section / sqm-save aplica layer_cake.qos, squash_dscp=1, squash_ingress=1 e wash"""
        res = self.sb.run_control(
            "sqm-save",
            "wan1_enabled=1",
            "wan1_download=300000",
            "wan1_upload=150000",
            "guest_download=20000",
            "guest_upload=10000"
        )
        self.assertEqual(res.returncode, 0, f"Falha em sqm-save: {res.stderr}")
        self.assertEqual(self.sb.uci_get("sqm.wan1.script"), "layer_cake.qos")
        self.assertEqual(self.sb.uci_get("sqm.wan1.squash_dscp"), "1")
        self.assertEqual(self.sb.uci_get("sqm.wan1.squash_ingress"), "1")
        eq_opts = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertIn("wash", eq_opts)
        self.assertEqual(self.sb.uci_get("qos_equipe.guest.download_kbps"), "20000")
        self.assertEqual(self.sb.uci_get("qos_equipe.guest.upload_kbps"), "10000")

    def test_30_adblock_dot_853_reject_lifecycle(self):
        """[B3] Verifica se o DNS Intercept cria e remove a regra ark_dot_reject (TCP/UDP 853 REJECT) no firewall"""
        res_on = self.sb.run_control(
            "adblock-configure",
            "cloud", "64", "1", "0", "0", "adguard_dns", "25000", "3000", "1", "", "", "", "1"
        )
        self.assertEqual(res_on.returncode, 0, f"Falha ao ativar adblock-configure: {res_on.stderr}")
        self.assertEqual(self.sb.uci_get("firewall.ark_dot_reject.target"), "REJECT")
        self.assertEqual(self.sb.uci_get("firewall.ark_dot_reject.dest_port"), "853")
        self.assertEqual(self.sb.uci_get("firewall.ark_dot_reject.proto"), "tcp udp")
        self.assertEqual(self.sb.uci_get("firewall.ark_dot_reject.enabled"), "1")

        res_off = self.sb.run_control(
            "adblock-configure",
            "cloud", "64", "1", "0", "0", "adguard_dns", "25000", "3000", "1", "", "", "", "0"
        )
        self.assertEqual(res_off.returncode, 0, f"Falha ao desativar dns_intercept: {res_off.stderr}")
        self.assertIsNone(self.sb.uci_get("firewall.ark_dot_reject"))

    def test_31_pppoe_vlan_parent_1508_and_dhcp_transition_cleanup(self):
        """[B4] Verifica propagacao Baby Jumbo 1508 em VLAN 802.1Q + porta pai e limpeza automatica ao mudar para DHCP/IPoE"""
        # Cria sysfs simulado para eth1.10
        vlan_dir = os.path.join(self.sb.sys_net, "eth1.10")
        os.makedirs(vlan_dir, exist_ok=True)
        with open(os.path.join(vlan_dir, "mtu"), "w") as f:
            f.write("1500\n")

        self.sb.uci_set("network.wan.device=eth1.10")
        self.sb.uci_set("network.wan.proto=pppoe")

        # 1. Ativa Baby Jumbo 1508 na WAN com VLAN eth1.10
        res_bj = self.sb.run_control("wan-optimize-set", "iface=wan", "baby_jumbo=1")
        self.assertEqual(res_bj.returncode, 0, f"Falha em wan-optimize-set: {res_bj.stderr}")

        with open(os.path.join(self.sb.sys_net, "eth1", "mtu")) as f:
            self.assertEqual(f.read().strip(), "1508", "Porta fisica pai eth1 nao recebeu MTU 1508!")
        with open(os.path.join(self.sb.sys_net, "eth1.10", "mtu")) as f:
            self.assertEqual(f.read().strip(), "1508", "Sub-interface VLAN eth1.10 nao recebeu MTU 1508!")

        # 2. Muda WAN e WAN2 para DHCP (IPoE) e verifica limpeza de 1508 -> 1500 e ra_mtu=1500
        res_dhcp1 = self.sb.run_control("wan-save", "iface=wan", "proto=dhcp", "device=eth1.10", "metric=10")
        self.assertEqual(res_dhcp1.returncode, 0, f"Falha em wan-save (wan->dhcp): {res_dhcp1.stderr}")
        res_dhcp2 = self.sb.run_control("wan-save", "iface=wan2", "proto=dhcp", "device=lan4", "metric=20")
        self.assertEqual(res_dhcp2.returncode, 0, f"Falha em wan-save (wan2->dhcp): {res_dhcp2.stderr}")

        self.assertIsNone(self.sb.uci_get("network.wan.device_mtu"))
        self.assertIsNone(self.sb.uci_get("network.wan2.device_mtu"))
        with open(os.path.join(self.sb.sys_net, "eth1", "mtu")) as f:
            self.assertEqual(f.read().strip(), "1500", "Porta pai eth1 nao reverteu para 1500 ao mudar para DHCP!")
        with open(os.path.join(self.sb.sys_net, "eth1.10", "mtu")) as f:
            self.assertEqual(f.read().strip(), "1500", "VLAN eth1.10 nao reverteu para 1500 ao mudar para DHCP!")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1500")

    def test_32_qsdk_sqm_no_split_gso_and_ecm_coordination_and_464xlat_doctor(self):
        """[T7-1/4] Valida isolamento estrito QSDK de no-split-gso + qca-nss-ecm e higienizacao 464xlat no Ark Doctor"""
        # Restauração de ECM exige cenário sem Multi-WAN ativo; a restrição
        # de duas WANs é coberta separadamente em test_sqm_reliability.py.
        self.sb.uci_set("mwan3.wan2.enabled=0")
        # 1. Em OpenWrt padrao (sem QSDK ECM) com upload < 150M, no-split-gso NAO deve ser adicionado (usa split-gso)
        self.sb.run_sh("uci -q delete sqm.wan1.eqdisc_opts && uci commit sqm")
        res_std = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|pppoe-wan|1|100000|50000|ethernet|44")
        self.assertEqual(res_std.returncode, 0, f"Falha em sqm-save-v2 padrao: {res_std.stderr}")
        eq_std = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertNotIn("no-split-gso", eq_std, "no-split-gso nao deve ser injetado em kernel OpenWrt padrao (<150M)!")

        # 2. Simula ambiente Qualcomm QSDK Kernel 5.4 + qca-nss-ecm (/sys/kernel/debug/ecm)
        ecm_dir = os.path.join(self.sb.temp_dir, "sys", "kernel", "debug", "ecm")
        ecm_db_dir = os.path.join(ecm_dir, "ecm_db")
        os.makedirs(ecm_db_dir, exist_ok=True)
        for fn in ("front_end_ipv4_stop", "front_end_ipv6_stop"):
            with open(os.path.join(ecm_dir, fn), "w") as f:
                f.write("0\n")
        with open(os.path.join(ecm_db_dir, "defunct_all"), "w") as f:
            f.write("0\n")

        res_qsdk = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|pppoe-wan|1|100000|50000|ethernet|44")
        self.assertEqual(res_qsdk.returncode, 0, f"Falha em sqm-save-v2 QSDK: {res_qsdk.stderr}")
        eq_qsdk = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertIn("no-split-gso", eq_qsdk, "no-split-gso obrigatorio no QSDK para evitar drop -EPROTONOSUPPORT em 0x8864!")
        with open(os.path.join(ecm_dir, "front_end_ipv4_stop")) as f:
            self.assertEqual(f.read().strip(), "1", "qca-nss-ecm front_end_ipv4_stop deve ser 1 com SQM ativo!")

        # Desativa SQM e valida restauracao do ECM
        res_off = self.sb.run_control("sqm-toggle", "0")
        self.assertEqual(res_off.returncode, 0)
        with open(os.path.join(ecm_dir, "front_end_ipv4_stop")) as f:
            self.assertEqual(f.read().strip(), "0", "qca-nss-ecm front_end_ipv4_stop deve voltar a 0 com SQM inativo!")

        # 3. Injetar interface 464xlat orfa em roteador PPPoE Dual-Stack e validar Ark Doctor
        self.sb.uci_set("network.wan6_xlat=interface")
        self.sb.uci_set("network.wan6_xlat.proto=464xlat")
        res_doc = self.sb.run_control("doctor-run")
        self.assertEqual(res_doc.returncode, 0)
        doc_json = json.loads(res_doc.stdout)
        xlat_checks = [c for c in doc_json.get("checks", []) if "464xlat" in c.get("name", "")]
        self.assertEqual(len(xlat_checks), 1)
        self.assertEqual(xlat_checks[0]["status"], "WARN")

        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0)
        self.assertIsNone(self.sb.uci_get("network.wan6_xlat"), "Interface 464xlat orfa deveria ter sido removida pelo doctor-fix!")

    def test_33_doh_https_dns_proxy_sync_and_wifi_psc37_ht40(self):
        """[T7-2/3] Valida sincronizacao Dual-DoH (https-dns-proxy) com blindagem UCI e Wi-Fi PSC 37 + HT40"""
        # 1. Cria binario mock executavel do https-dns-proxy no sandbox
        sbin_dir = os.path.join(self.sb.temp_dir, "usr", "sbin")
        os.makedirs(sbin_dir, exist_ok=True)
        doh_bin = os.path.join(sbin_dir, "https-dns-proxy")
        with open(doh_bin, "w") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(doh_bin, 0o755)

        res_dns = self.sb.run_control("dns-turbo-save", "1", "1.1.1.1", "8.8.8.8", "1.0.0.1", "8.8.4.4", "0", "10000")
        self.assertEqual(res_dns.returncode, 0, f"Falha em dns-turbo-save com DoH: {res_dns.stderr}")

        self.assertEqual(self.sb.uci_get("https-dns-proxy.config.dnsmasq_config_update"), "-")
        self.assertEqual(self.sb.uci_get("https-dns-proxy.config.force_dns"), "0")
        self.assertEqual(self.sb.uci_get("https-dns-proxy.ark_doh1.listen_port"), "5053")
        self.assertEqual(self.sb.uci_get("https-dns-proxy.ark_doh2.listen_port"), "5054")
        self.assertIn("cloudflare-dns.com", self.sb.uci_get("https-dns-proxy.ark_doh1.resolver_url") or "")
        self.assertIn("dns.google", self.sb.uci_get("https-dns-proxy.ark_doh2.resolver_url") or "")
        dnsmasq_srv = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertIn("127.0.0.1#5053", dnsmasq_srv)
        self.assertIn("127.0.0.1#5054", dnsmasq_srv)
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].allservers"), "1")
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].noresolv"), "1")

        # 2. Testa modo Cloud AdBlock com NextDNS ID no caminho DoH
        res_cloud = self.sb.run_control("adblock-configure", "cloud", "64", "1", "0", "0", "nextdns", "25000", "3000", "1", "", "abc123xyz", "", "1")
        self.assertEqual(res_cloud.returncode, 0, f"Falha em adblock-configure cloud DoH: {res_cloud.stderr}")
        self.assertEqual(self.sb.uci_get("https-dns-proxy.ark_doh1.resolver_url"), "https://dns.nextdns.io/abc123xyz")

        # 3. Testa Wi-Fi 6 GHz pool dinamico PSC (B1) em channels auto e noscan/ht_coex em wifi-width 40 MHz
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.htmode=EHT320")
        self.sb.uci_set("wireless.radio2.channel=auto")

        res_ch = self.sb.run_control("channels", "auto")
        self.assertEqual(res_ch.returncode, 0, f"Falha em channels auto: {res_ch.stderr}")
        self.assertEqual(self.sb.uci_get("wireless.radio2.channel"), "auto", "Radio 6 GHz em mac80211/mt76 deve manter channel=auto com pool PSC dinamico (B1)!")
        self.assertEqual(self.sb.uci_get("wireless.radio2.channels"), "5 21 37 53", "Radio 6 GHz EHT320 em Lower 6 GHz deve restringir pool PSC ao bloco 320-1!")
        self.assertIn("acs_exclude_6ghz_non_psc=1", self.sb.uci_get("wireless.radio2.hostapd_options") or "")

        res_w40 = self.sb.run_control("wifi-width", "40", "80")
        self.assertEqual(res_w40.returncode, 0, f"Falha em wifi-width 40 80: {res_w40.stderr}")
        self.assertEqual(self.sb.uci_get("wireless.radio0.noscan"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio0.ht_coex"), "0")

        res_w20 = self.sb.run_control("wifi-width", "20", "80")
        self.assertEqual(res_w20.returncode, 0)
        self.assertIsNone(self.sb.uci_get("wireless.radio0.noscan"))
        self.assertIsNone(self.sb.uci_get("wireless.radio0.ht_coex"))

    def test_34_transactional_mutation_lock_and_ghost_recovery(self):
        """
        Valida o Coordenador Transacional (Anti-Concorrência e Auto-Cura de Ghost Lock):
        1. Ações somente-leitura (dns-turbo-status, adblock-status) rodam livres sem lock residual.
        2. Um ghost lock simulado (PID inexistente 999999) é auto-removido
           instantaneamente na próxima mutação sem travar o roteador.
        3. O cache /tmp/ark_dashboard_cache.json é invalidado ao final de cada mutação.
        """
        lock_dir = os.path.join(self.sb.temp_dir, "tmp", "ark_mutation.lock")
        cache_file = os.path.join(self.sb.temp_dir, "tmp", "ark_dashboard_cache.json")

        # 1. Simula um Ghost Lock deixado por processo morto (PID 999999) + cache antigo
        os.makedirs(lock_dir, exist_ok=True)
        with open(os.path.join(lock_dir, "pid"), "w") as f:
            f.write("999999\n")
        with open(os.path.join(lock_dir, "ts"), "w") as f:
            f.write("1000000\n")
        with open(cache_file, "w") as f:
            f.write('{"stale":true}\n')

        # 2. Chamadas read-only não devem falhar mesmo com ghost lock presente
        res_ro = self.sb.run_control("dns-turbo-status")
        self.assertEqual(res_ro.returncode, 0)

        # 3. Chamada mutante deve detectar o PID morto, limpar o ghost lock, executar,
        # remover o lock ao sair e invalidar o cache obsoleto
        res_mut = self.sb.run_control("sqm-toggle", "0")
        self.assertEqual(res_mut.returncode, 0, f"Mutação falhou ao recuperar ghost lock: {res_mut.stderr}")
        self.assertFalse(os.path.exists(lock_dir), "O diretório ark_mutation.lock deve ser removido após a conclusão!")
        self.assertFalse(os.path.exists(cache_file), "O cache ark_dashboard_cache.json deve ser invalidado após mutação!")

    def test_35_ksmbd_and_wol_optional_features_and_safety_guards(self):
        """
        Valida o ecossistema KSMBD (Servidor de Arquivos USB SMB 3.1.1) e Wake-on-LAN (etherwake):
        1. ksmbd e wol aparecem no payload de features como opcionais e instaláveis.
        2. Blindagem Anti-MTD/UBI/Rootfs bloqueia imediatamente qualquer tentativa de tocar em /dev/mtdblock* ou /dev/ubi*.
        3. Formatação/montagem de partição USB válida (/dev/sda1) sincroniza shares no /etc/config/ksmbd.
        4. Cadastro de contas SMB, permissões (RW/RO), zonas de rede + firewall e Keepalive funcionam.
        5. Wake-on-LAN lista dispositivos, salva/remove favoritos e valida estritamente o endereço MAC.
        """
        # 1. Verifica presença no catálogo features
        res_feat = self.sb.run_control("features")
        self.assertEqual(res_feat.returncode, 0, f"Falha em features: {res_feat.stderr}")
        feat_data = json.loads(res_feat.stdout).get("features", {})
        self.assertIn("ksmbd", feat_data)
        self.assertIn("wol", feat_data)
        self.assertEqual(feat_data["ksmbd"].get("package"), "ksmbd-server")
        self.assertEqual(feat_data["wol"].get("package"), "etherwake")

        # 2. Blindagem Anti-MTD/UBI/Rootfs no ksmbd-disk-action
        res_mtd = self.sb.run_control("ksmbd-disk-action", "format", "/dev/mtdblock5", "ext4", "BRICK")
        self.assertNotEqual(res_mtd.returncode, 0, "Format em /dev/mtdblock5 DEVE ser bloqueado!")
        self.assertIn("BLOQUEIO DE SEGURANCA", res_mtd.stderr)

        res_ubi = self.sb.run_control("ksmbd-disk-action", "umount", "/dev/ubi0_1")
        self.assertNotEqual(res_ubi.returncode, 0, "Umount em /dev/ubi0_1 DEVE ser bloqueado!")

        # 3. Operação em partição USB válida (/dev/sda1)
        res_usb = self.sb.run_control("ksmbd-disk-action", "format", "/dev/sda1", "exfat", "ARK_NAS")
        self.assertEqual(res_usb.returncode, 0, f"Falha ao formatar /dev/sda1 no sandbox: {res_usb.stderr}")
        st_usb = json.loads(res_usb.stdout)
        self.assertTrue(any(d.get("name") == "sda1" for d in st_usb.get("disks", [])))

        # 4. Contas SMB, permissões e zonas de rede + firewall
        res_usr = self.sb.run_control("ksmbd-user-action", "add", "familia", "SenhaForte123", "rw")
        self.assertEqual(res_usr.returncode, 0)
        res_perm = self.sb.run_control("ksmbd-user-action", "permission", "familia", "ro")
        self.assertEqual(res_perm.returncode, 0)
        st_perm = json.loads(res_perm.stdout)
        users_map = {u["username"]: u["permission"] for u in st_perm.get("users", [])}
        self.assertEqual(users_map.get("familia"), "ro")

        res_if = self.sb.run_control("ksmbd-interface-access", "guest", "1")
        self.assertEqual(res_if.returncode, 0)
        self.assertEqual(self.sb.uci_get("firewall.ark_ksmbd_guest.target"), "ACCEPT")

        res_ka = self.sb.run_control("ksmbd-control", "keepalive_on")
        self.assertEqual(res_ka.returncode, 0)
        self.assertTrue(json.loads(res_ka.stdout).get("keepalive"))

        # 5. Wake-on-LAN: favoritos, validação de MAC e disparo
        res_wol_bad = self.sb.run_control("wol-wake", "INVALID_MAC;rm -rf /")
        self.assertNotEqual(res_wol_bad.returncode, 0, "MAC inválido deve ser rejeitado!")

        res_wol_fav = self.sb.run_control("wol-target-save", "AA:BB:CC:11:22:33", "PC Gamer RTX", "192.168.1.50", "br-lan")
        self.assertEqual(res_wol_fav.returncode, 0, f"Falha em wol-target-save: {res_wol_fav.stderr}")
        st_wol = json.loads(res_wol_fav.stdout)
        fav_devs = [d for d in st_wol.get("devices", []) if d.get("mac") == "AA:BB:CC:11:22:33"]
        self.assertEqual(len(fav_devs), 1)
        self.assertTrue(fav_devs[0].get("favorite"))
        self.assertEqual(fav_devs[0].get("name"), "PC Gamer RTX")

        res_wol_wake = self.sb.run_control("wol-wake", "AA:BB:CC:11:22:33", "br-lan")
        self.assertEqual(res_wol_wake.returncode, 0, f"Falha em wol-wake: {res_wol_wake.stderr}")
        self.assertEqual(json.loads(res_wol_wake.stdout).get("status"), "ok")

    def test_26_ipv6_clat_smart_p2p_bypass(self):
        """
        Valida o Smart Split-CLAT no modo ipv6_clat (Cloudflare Anycast IPv6 Gateway):
        1. Cria network.ark_clat6 com metric=5 e wan com metric=20.
        2. Cria regras de policy routing (ark_clat_local com suppress_prefixlength=0 e ark_clat_p2p lookup=5200).
        3. Cria regras de firewall MARK (0x1450) para UDP P2P/STUN/Jogos (1024-65535 e 88/500), preservando TCP e QUIC 443 no Cloudflare Anycast.
        4. Fixa upnpd.config.external_iface='wan' para evitar que o miniupnpd vincule ao tunel ark_clat6.
        5. Limpa integralmente todas as regras ao restaurar para dual_stack.
        """
        self.sb.uci_set("upnpd.config=upnpd")
        self.sb.uci_set("upnpd.config.enabled=1")
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.warp_privkey=TEST_PRIV_KEY_BASE64")
        self.sb.uci_set("equipe_dashboard.ipv6.warp_v4_addr=172.16.0.2/32")

        res = self.sb.run_control("ipv6-mode-set", "ipv6_clat")
        self.assertEqual(res.returncode, 0, f"Falha em ipv6-mode-set ipv6_clat: {res.stderr}")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ipv6.clat_engine"), "cloudflare_anycast")
        self.assertEqual(self.sb.uci_get("network.ark_clat6.metric"), "5")
        self.assertEqual(self.sb.uci_get("network.wan.metric"), "20")

        # Verifica regras declarativas de Smart Split-CLAT (V-P1-9: mark 0x4000/0x4000)
        self.assertEqual(self.sb.uci_get("network.ark_clat_local.mark"), "0x4000/0x4000")
        self.assertEqual(self.sb.uci_get("network.ark_clat_local.suppress_prefixlength"), "0")
        self.assertEqual(self.sb.uci_get("network.ark_clat_p2p.mark"), "0x4000/0x4000")
        self.assertEqual(self.sb.uci_get("network.ark_clat_p2p.lookup"), "5200")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_udp.proto"), "udp")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_udp.dest_port"), "1024-65535")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_udp.set_mark"), "0x4000/0x4000")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_udp.target"), "MARK")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_low.dest_port"), "88 500")
        self.assertEqual(self.sb.uci_get("firewall.ark_clat_p2p_out.dest_port"), "3478 3479 5349 19302")
        self.assertEqual(self.sb.uci_get("upnpd.config.external_iface"), "wan")

        # Restaura modo anterior e verifica limpeza completa
        res_restore = self.sb.run_control("ipv6-mode-set", "restore_clat")
        self.assertEqual(res_restore.returncode, 0, f"Falha em restore_clat: {res_restore.stderr}")
        self.assertIsNone(self.sb.uci_get("network.ark_clat6"))
        self.assertIsNone(self.sb.uci_get("network.ark_clat_local"))
        self.assertIsNone(self.sb.uci_get("network.ark_clat_p2p"))
        self.assertIsNone(self.sb.uci_get("firewall.ark_clat_p2p_udp"))
        self.assertIsNone(self.sb.uci_get("firewall.ark_clat_p2p_low"))
        self.assertIsNone(self.sb.uci_get("firewall.ark_clat_p2p_out"))

    def test_36_iot_zombie_hygiene_and_safelist(self):
        """Valida deteccao e purga de nos zumbis IoT em 2.4 GHz com safelist para celulares/tablets/PCs."""
        mock_dump_path = os.path.join(self.sb.temp_dir, "tmp", "mock_iw_station_dump")
        dhcp_leases_path = os.path.join(self.sb.temp_dir, "tmp", "dhcp.leases")

        # 1. Sem nos zumbis -> doctor-run DEVE reportar OK
        if os.path.exists(mock_dump_path):
            os.remove(mock_dump_path)
        res_ok = self.sb.run_control("doctor-run")
        self.assertEqual(res_ok.returncode, 0)
        data_ok = json.loads(res_ok.stdout)
        chk_ok = next((c for c in data_ok.get("checks", []) if "Higiene de Ar Wi-Fi" in c.get("name", "")), None)
        self.assertIsNotNone(chk_ok)
        self.assertEqual(chk_ok.get("status"), "OK")

        # 2. No zumbi Smart Home inativo ha 15 min com 1200 falhas de transmissao
        with open(mock_dump_path, "w") as f:
            f.write("""Station 20:f1:b2:0a:76:e6 (on mock-2g)
\tinactive time:\t900000 ms
\trx bytes:\t1000
\ttx bytes:\t50000
\ttx packets:\t1500
\ttx failed:\t1200
\ttx retries:\t1100
\tsignal:\t-82 dBm
""")

        # 3. Executa doctor-run -> DEVE detectar (WARN)
        res_warn = self.sb.run_control("doctor-run")
        self.assertEqual(res_warn.returncode, 0)
        data_warn = json.loads(res_warn.stdout)
        chk_warn = next((c for c in data_warn.get("checks", []) if "Higiene de Ar Wi-Fi" in c.get("name", "")), None)
        self.assertIsNotNone(chk_warn)
        self.assertEqual(chk_warn.get("status"), "WARN")
        self.assertIn("20:f1:b2:0a:76:e6", chk_warn.get("message", ""))

        # 4. Se o no for um celular Samsung Galaxy na safelist do DHCP leases -> NUNCA deve ser flagrado
        with open(dhcp_leases_path, "w") as f:
            f.write("1793996000 20:f1:b2:0a:76:e6 192.168.73.105 Galaxy-S23-Ultra 01:20:f1:b2:0a:76:e6\n")

        res_safe = self.sb.run_control("doctor-run")
        self.assertEqual(res_safe.returncode, 0)
        data_safe = json.loads(res_safe.stdout)
        chk_safe = next((c for c in data_safe.get("checks", []) if "Higiene de Ar Wi-Fi" in c.get("name", "")), None)
        self.assertEqual(chk_safe.get("status"), "OK")

        # 5. Se for dispositivo Smart Home (ex: Tuya/Sonoff) -> doctor-fix DEVE purgar (FIXED)
        with open(dhcp_leases_path, "w") as f:
            f.write("1793996000 20:f1:b2:0a:76:e6 192.168.73.199 LUZ-QUARTO 01:20:f1:b2:0a:76:e6\n")

        res_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(res_fix.returncode, 0)
        data_fix = json.loads(res_fix.stdout)
        chk_fix = next((c for c in data_fix.get("checks", []) if "Higiene de Ar Wi-Fi" in c.get("name", "")), None)
        self.assertIsNotNone(chk_fix)
        self.assertEqual(chk_fix.get("status"), "FIXED")
        self.assertIn("20:f1:b2:0a:76:e6", chk_fix.get("message", ""))

    def test_37_pppoe_stability_and_ipv6_norelease(self):
        """Valida se a configuracao de PPPoE inclui keepalive 4 5 + keepalive_adaptive=1 + holdoff 5, limpeza ao sair de PPPoE, e ipv6 norelease=1"""
        # 1. Aplica conexao PPPoE na WAN via wan-save
        res_ppp = self.sb.run_control("wan-save", "iface=wan", "proto=pppoe", "username=cliente_fibra", "password=senha123")
        self.assertEqual(res_ppp.returncode, 0, f"Falha ao aplicar PPPoE: {res_ppp.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.proto"), "pppoe")
        self.assertEqual(self.sb.uci_get("network.wan.username"), "cliente_fibra")
        self.assertEqual(self.sb.uci_get("network.wan.keepalive"), "4 5")
        self.assertEqual(self.sb.uci_get("network.wan.keepalive_adaptive"), "1")
        pppd_opts = self.sb.uci_get("network.wan.pppd_options") or ""
        self.assertIn("holdoff 5", pppd_opts)
        self.assertNotIn("lcp-echo-adaptive", pppd_opts)

        # 2. Ativa Dual-Stack IPv6 e verifica norelease=1
        res_v6 = self.sb.run_control("ipv6-mode-set", "dual_stack")
        self.assertEqual(res_v6.returncode, 0, f"Falha ao ativar Dual-Stack IPv6: {res_v6.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan6.proto"), "dhcpv6")
        self.assertEqual(self.sb.uci_get("network.wan6.norelease"), "1")
        self.assertEqual(self.sb.uci_get("network.wan6.reqprefix"), "auto")

    def test_38_universal_auto_and_manual_mtu(self):
        """Valida Auto-MTU Inteligente, Modo Manual (1280 a 2000B), cascading em TCP MSS/odhcpd RA e wan-probe-mtu"""
        # 1. Testa wan-probe-mtu na wan2
        res_probe = self.sb.run_control("wan-probe-mtu", "iface=wan2")
        self.assertEqual(res_probe.returncode, 0, f"Falha no wan-probe-mtu: {res_probe.stderr}")
        data_probe = json.loads(res_probe.stdout)
        self.assertEqual(data_probe.get("status"), "ok")
        self.assertEqual(data_probe.get("iface"), "wan2")
        self.assertIn(data_probe.get("mtu"), [1492, 1500])

        # 2. Configura Modo Manual em 1492 (Fibra PPPoE)
        res_man1492 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=manual", "manual_mtu=1492")
        self.assertEqual(res_man1492.returncode, 0, f"Falha ao configurar MTU 1492: {res_man1492.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1492")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wan_profiles.wan2_mtu_mode"), "manual")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wan_profiles.wan2_manual_mtu"), "1492")
        # Cascata no IPv6 RA do odhcpd
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1492")

        # Verifica status da WAN
        res_stat = self.sb.run_control("wan-optimize-status", "iface=wan2")
        self.assertEqual(res_stat.returncode, 0)
        data_stat = json.loads(res_stat.stdout)
        self.assertEqual(data_stat.get("mtu_mode"), "manual")
        self.assertEqual(data_stat.get("manual_mtu"), 1492)

        # 3. Configura Modo Manual em 2000 (Mini Jumbo)
        res_man2000 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=manual", "manual_mtu=2000")
        self.assertEqual(res_man2000.returncode, 0, f"Falha ao configurar MTU 2000: {res_man2000.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "2000")
        self.assertEqual(self.sb.uci_get("network.wan2.device_mtu"), "2008")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wan_profiles.wan2_manual_mtu"), "2000")
        # ra_mtu clampa em 1500 para seguranca de clientes LAN
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1500")

        # 4. Rejeicao de MTU fora do intervalo (ex: 1200 ou 2100)
        res_inv1 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=manual", "manual_mtu=1200")
        self.assertNotEqual(res_inv1.returncode, 0)
        res_inv2 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=manual", "manual_mtu=2050")
        self.assertNotEqual(res_inv2.returncode, 0)

        # 5. Retorno ao Modo Auto
        res_auto = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=auto")
        self.assertEqual(res_auto.returncode, 0)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wan_profiles.wan2_mtu_mode"), "auto")
        self.assertIn(self.sb.uci_get("equipe_dashboard.wan_profiles.wan2_manual_mtu"), [None, ""])

    def test_37_device_ipv6_only_fw4_dhcp_and_state_preservation(self):
        """Valida modo IPv6 Puro (Sem IPv4) por aparelho: DHCP ignore, snapshot/restore, nftables fw4, coexistencia e guarda global ipv4_only."""
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")

        # 1. Cria reserva IPv4 inicial para AA:BB:CC:DD:EE:60
        res_init = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:60", "Notebook-IPv6", "reserved", "192.168.73.60",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_init.returncode, 0, f"Falha ao criar reserva inicial: {res_init.stderr}")
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee60.ip"), "192.168.73.60")

        # 2. Alterna aparelho para IPv6 Puro (ipv6_only)
        res_v6o = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:60", "Notebook-IPv6", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res_v6o.returncode, 0, f"Falha ao aplicar ipv6_only: {res_v6o.stderr}")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.ip_protocol"), "ipv6_only")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.ipv6_allowed"), "1")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.saved_v4_ip"), "192.168.73.60")
        self.assertEqual(self.sb.uci_get("dhcp.ark_v6only.dhcp_option"), "108,1800i")
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee60.tag"), "ark_v6only")
        self.assertIn(self.sb.uci_get("dhcp.ark_aabbccddee60.ip"), [None, ""])
        self.assertEqual(self.sb.uci_get("firewall.ark_ipv6_selective.path"), "/etc/ark/ark_ipv6_selective.sh")

        # 3. Valida device-status (nao deve expor 'ignore' como IP reservado)
        res_st = self.sb.run_control("device-status", "AA:BB:CC:DD:EE:60")
        self.assertEqual(res_st.returncode, 0, f"Falha em device-status: {res_st.stderr}")
        st = json.loads(res_st.stdout)
        self.assertFalse(st["reserved"])
        self.assertEqual(st["ip"], "192.168.73.60")
        self.assertEqual(st["ip_protocol"], "ipv6_only")
        self.assertTrue(st["ipv6_allowed"])
        self.assertEqual(st["global_ipv6_mode"], "dual_stack")

        # 4. Valida regras nftables fw4 geradas (UDP 67 liberado para Option 108; forward IPv4 + DNS IPv4 bloqueados)
        nft_file = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_ipv6_selective.nft")
        self.assertTrue(os.path.isfile(nft_file), "ark_ipv6_selective.nft nao foi gerado!")
        with open(nft_file, "r", encoding="utf-8") as f:
            nft_txt = f.read()
        self.assertIn("set ipv6_only_macs", nft_txt)
        self.assertIn("aa:bb:cc:dd:ee:60", nft_txt)
        self.assertIn('meta nfproto ipv4 iifname "br-lan" ether saddr @ipv6_only_macs reject with icmp type admin-prohibited', nft_txt)
        self.assertNotIn("udp dport 67 drop", nft_txt)
        self.assertIn('meta nfproto ipv4 iifname "br-lan" ether saddr @ipv6_only_macs udp dport 53 reject with icmp type admin-prohibited', nft_txt)
        self.assertIn('meta nfproto ipv4 iifname "br-lan" ether saddr @ipv6_only_macs tcp dport 53 reject with icmp type admin-prohibited', nft_txt)

        # 5. Idempotencia: segunda aplicacao preserva saved_v4_ip e tag ark_v6only
        res_v6o2 = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:60", "Notebook-IPv6", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res_v6o2.returncode, 0)
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.saved_v4_ip"), "192.168.73.60")
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee60.tag"), "ark_v6only")

        # 6. Coexistencia: segundo aparelho em ipv4_only junto com primeiro em ipv6_only
        res_v4o = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:61", "TVBox-IPv4", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv4_only", "", "0"
        )
        self.assertEqual(res_v4o.returncode, 0)
        with open(nft_file, "r", encoding="utf-8") as f:
            nft_coex = f.read()
        self.assertIn("set blocked_macs", nft_coex)
        self.assertIn("aa:bb:cc:dd:ee:61", nft_coex)
        self.assertIn("set ipv6_only_macs", nft_coex)
        self.assertIn("aa:bb:cc:dd:ee:60", nft_coex)

        # 7. Reversao de EE:60 para dual_stack restaurando reserva 192.168.73.60
        res_rev = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:60", "Notebook-IPv6", "reserved", "192.168.73.60",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_rev.returncode, 0)
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee60.ip"), "192.168.73.60")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.ip_protocol"), "dual_stack")
        self.assertIn(self.sb.uci_get("equipe_devices.device_AABBCCDDEE60.saved_v4_ip"), [None, ""])
        with open(nft_file, "r", encoding="utf-8") as f:
            nft_rev = f.read()
        self.assertNotIn("set ipv6_only_macs", nft_rev)
        self.assertIn("aa:bb:cc:dd:ee:61", nft_rev)

        # 8. Anti-lockout ao mudar roteador inteiro para ipv4_only + bloqueio de novo ipv6_only
        self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:62", "Celular-V6", "reserved", "192.168.73.62",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:62", "Celular-V6", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee62.tag"), "ark_v6only")

        res_g4 = self.sb.run_control("ipv6-mode-set", "ipv4_only")
        self.assertEqual(res_g4.returncode, 0, f"Falha em ipv6-mode-set ipv4_only: {res_g4.stderr}")
        # Deve liberar DHCP do aparelho restaurando o IPv4 salvo
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee62.ip"), "192.168.73.62")
        self.assertIn(self.sb.uci_get("dhcp.ark_aabbccddee62.tag"), [None, ""])
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE62.ip_protocol"), "ipv4_only")

        # Tentar ativar ipv6_only em aparelho quando roteador esta em ipv4_only deve ser bloqueado
        res_deny = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:62", "Celular-V6", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertNotEqual(res_deny.returncode, 0)
        self.assertIn("Ative o IPv6", res_deny.stderr)

    def test_38_device_ipv6_only_fw3_legacy_rules(self):
        """Valida retrocompatibilidade fw3 (iptables/ip6tables) para modo IPv6 Puro por aparelho."""
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")

        # Remove mocks de fw4/nft para simular OpenWrt legado (fw3 puro)
        for modern_tool in ("fw4", "nft"):
            p_mod = os.path.join(self.sb.bin_dir, modern_tool)
            if os.path.exists(p_mod):
                os.remove(p_mod)
        for tool in ("fw3", "iptables", "ip6tables"):
            p = os.path.join(self.sb.bin_dir, tool)
            with open(p, "w", encoding="utf-8") as f:
                f.write("#!/bin/sh\nexit 0\n")
            os.chmod(p, 0o755)

        res = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:63", "Legacy-V6", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res.returncode, 0, f"Falha em fw3 ipv6_only: {res.stderr}")
        apply_sh = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_ipv6_selective.sh")
        self.assertTrue(os.path.isfile(apply_sh), "ark_ipv6_selective.sh (fw3) nao foi gerado!")
        with open(apply_sh, "r", encoding="utf-8") as f:
            sh_txt = f.read()
        self.assertIn("ARK_IPV4_BLK", sh_txt)
        self.assertIn("iptables -A ARK_IPV4_BLK -m mac --mac-source aa:bb:cc:dd:ee:63 -j REJECT --reject-with icmp-admin-prohibited", sh_txt)
        self.assertNotIn("--dport 67 -j DROP", sh_txt)
        self.assertIn("iptables -A ARK_IPV4_BLK_IN -m mac --mac-source aa:bb:cc:dd:ee:63 -p udp --dport 53 -j REJECT --reject-with icmp-admin-prohibited", sh_txt)

    def test_39_lan_ipv6_dns_cloudflare_plus_isp_fallback(self):
        """Valida que desligar/ligar DNS allservers e ativar IPv6 relay sempre configuram Cloudflare IPv6 + fallback da operadora/ULA sem repassar fe80::1."""
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("network.globals=globals")
        self.sb.uci_set("network.globals.ula_prefix=fd73:0192:0168::/48")

        # 1. Cenario operadora com DNS IPv6 global + fe80::1 (deve filtrar fe80::1 e manter o global)
        resolv_dir = os.path.join(self.sb.temp_dir, "tmp", "resolv.conf.d")
        os.makedirs(resolv_dir, exist_ok=True)
        resolv_auto = os.path.join(resolv_dir, "resolv.conf.auto")
        with open(resolv_auto, "w", encoding="utf-8") as f:
            f.write("nameserver fe80::1\nnameserver 2804:14d:1::1\nnameserver 1.1.1.1\n")

        res_off = self.sb.run_control("dns-turbo-save", "0", "1.1.1.1", "8.8.8.8", "", "", "0", "10000")
        self.assertEqual(res_off.returncode, 0, f"Falha em dns-turbo-save off: {res_off.stderr}")
        dns_list = self.sb.uci_get("dhcp.lan.dns") or ""
        # Sem fallback DHCP/RA, apenas o ULA do roteador e anunciado na LAN (evita bypass do cache RAM e DNS Turbo)
        self.assertEqual(dns_list.strip(), "fd73:0192:0168::1")
        self.assertNotIn("fe80::1", dns_list)
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dns_service"), "1")

        # 1b. Com fallback habilitado (param 6 = 1), ULA do roteador vem SEMPRE em 1o e Cloudflare IPv6 em 2o
        res_fb = self.sb.run_control("dns-turbo-save", "1", "1.1.1.1", "2001:4860:4860::8888", "", "", "1", "10000")
        self.assertEqual(res_fb.returncode, 0, f"Falha em dns-turbo-save fallback: {res_fb.stderr}")
        dns_fb = (self.sb.uci_get("dhcp.lan.dns") or "").split()
        self.assertEqual(dns_fb[0], "fd73:0192:0168::1")
        self.assertIn("2606:4700:4700::1111", dns_fb[1:])
        self.assertNotIn("fe80::1", dns_fb)

        # 2. Cenario ONT so anunciando fe80::1 (sem DNSv6 global) + modo relay ativo
        with open(resolv_auto, "w", encoding="utf-8") as f:
            f.write("nameserver fe80::1\nnameserver 1.1.1.1\n")

        res_rel = self.sb.run_control("ipv6-relay-toggle", "1")
        self.assertEqual(res_rel.returncode, 0, f"Falha em ipv6-relay-toggle 1: {res_rel.stderr}")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra"), "relay")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ndp"), "relay")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "server")
        self.assertIn(self.sb.uci_get("dhcp.wan.dhcpv6"), [None, ""])
        dns_rel = (self.sb.uci_get("dhcp.lan.dns") or "").split()
        self.assertEqual(dns_rel[0], "fd73:0192:0168::1")
        self.assertIn("2606:4700:4700::1111", dns_rel[1:])
        self.assertNotIn("fe80::1", dns_rel)

        # 3. Garante que o ARK Doctor aceita ra=relay + dhcpv6=server sem falso positivo de blackhole IPv6
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        res_doc = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res_doc.returncode, 0, f"Falha em ark-doctor: {res_doc.stderr}")
        doc_json = json.loads(res_doc.stdout)
        v6_checks = [c for c in doc_json.get("checks", []) if "Coerência IPv6" in c.get("name", "")]
        self.assertTrue(v6_checks, "Check 'Coerência IPv6' ausente no ark-doctor")
        self.assertEqual(v6_checks[0].get("status"), "OK", f"Falso positivo do ARK Doctor: {v6_checks[0]}")

    def test_40_nat64_jool_lifecycle_and_dns64_modes(self):
        """Valida NAT64 (Jool) + DNS64 automatico nos 2 cenarios: por aparelho ipv6_only (DNAT cirurgico) e modo global ipv6_only (DNS64 + PREF64), desligando quando inativo."""
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("network.globals=globals")
        self.sb.uci_set("network.globals.ula_prefix=fd73:0192:0168::/48")

        # Cenario 1: Rede em dual_stack + 1 aparelho em ipv6_only
        res1 = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:70", "iPad-NAT64", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res1.returncode, 0, f"Falha device-save ipv6_only: {res1.stderr}")
        nat64_sh = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_nat64.sh")
        nft_file = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_ipv6_selective.nft")
        self.assertTrue(os.path.isfile(nat64_sh), "ark_nat64.sh nao foi criado para aparelho ipv6_only!")
        self.assertEqual(self.sb.uci_get("firewall.ark_nat64.path"), "/etc/ark/ark_nat64.sh")
        with open(nft_file, "r", encoding="utf-8") as f:
            nft_txt = f.read()
        self.assertIn("chain prerouting_dns64", nft_txt)
        self.assertIn("dnat ip6 to 2606:4700:4700::64", nft_txt)
        # LAN global continua em DNS normal (ULA do roteador em 1o, sem DNS64 global para nao afetar Pilha Dupla!)
        lan_dns = self.sb.uci_get("dhcp.lan.dns") or ""
        self.assertIn("fd73:0192:0168::1", lan_dns)
        self.assertNotIn("2606:4700:4700::64 ", lan_dns)
        self.assertIn(self.sb.uci_get("dhcp.lan.ra_pref64"), [None, ""])

        # Reverter aparelho para dual_stack deve desligar Jool NAT64 automaticamente
        res_off = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:70", "iPad-NAT64", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_off.returncode, 0)
        self.assertFalse(os.path.exists(nat64_sh), "ark_nat64.sh deveria ter sido removido ao desativar ultimo aparelho ipv6_only!")
        self.assertIn(self.sb.uci_get("firewall.ark_nat64"), [None, ""])

        # Cenario 2: Modo global ipv6_only liga Jool + DNS64 + PREF64 para toda a LAN
        res_g6 = self.sb.run_control("ipv6-mode-set", "ipv6_only")
        self.assertEqual(res_g6.returncode, 0, f"Falha em ipv6-mode-set ipv6_only: {res_g6.stderr}")
        self.assertTrue(os.path.isfile(nat64_sh), "ark_nat64.sh nao foi criado no modo global ipv6_only!")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_pref64"), "64:ff9b::/96")
        lan_dns_g6 = self.sb.uci_get("dhcp.lan.dns") or ""
        self.assertIn("2606:4700:4700::64", lan_dns_g6)
        self.assertIn("2606:4700:4700::6400", lan_dns_g6)

        # Voltar para dual_stack global desliga Jool, remove PREF64 e restaura DNS normal (ULA do roteador)
        res_back = self.sb.run_control("ipv6-mode-set", "dual_stack")
        self.assertEqual(res_back.returncode, 0)
        self.assertFalse(os.path.exists(nat64_sh))
        self.assertIn(self.sb.uci_get("dhcp.lan.ra_pref64"), [None, ""])
        self.assertIn("fd73:0192:0168::1", self.sb.uci_get("dhcp.lan.dns") or "")

    def test_41_doctor_ipv6_nat64_zero_false_positives_and_self_heal(self):
        """Valida que ARK Doctor audita NAT64/DNS64 e IPv6-Only global sem falsos positivos e realiza auto-reparo."""
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        self.sb.uci_set("network.wan6.device=@wan")
        self.sb.uci_set("network.globals=globals")
        self.sb.uci_set("network.globals.ula_prefix=fd73:0192:0168::/48")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")

        def get_check(report, prefix):
            matches = [c for c in report.get("checks", []) if prefix in c.get("name", "")]
            self.assertTrue(matches, f"Check '{prefix}' nao encontrado no ark-doctor!")
            return matches[0]

        # 1. Standby limpo (dual_stack sem aparelhos ipv6_only) -> OK sem falso positivo
        doc1 = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc1, "NAT64 / DNS64").get("status"), "OK")

        # 2. Aparelho individual ipv6_only ativo -> OK, e se ark_nat64.sh sumir, detecta FAIL e --fix restaura
        res_dev = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:71", "iPad-Doctor", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res_dev.returncode, 0, f"Falha device-save ipv6_only: {res_dev.stderr}")
        doc2 = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc2, "NAT64 / DNS64").get("status"), "OK")
        self.assertEqual(get_check(doc2, "Coerência IPv6").get("status"), "OK")

        nat64_sh = os.path.join(self.sb.temp_dir, "etc", "ark", "ark_nat64.sh")
        os.remove(nat64_sh)
        doc2_broken = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc2_broken, "NAT64 / DNS64").get("status"), "FAIL")

        doc2_fix = json.loads(self.sb.run_control("ark-doctor", "--fix", "--json").stdout)
        self.assertEqual(get_check(doc2_fix, "NAT64 / DNS64").get("status"), "FIXED")
        self.assertTrue(os.path.isfile(nat64_sh), "ark-doctor --fix deveria ter recriado ark_nat64.sh")

        doc2_recheck = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc2_recheck, "NAT64 / DNS64").get("status"), "OK")

        # 3. Modo global ipv6_only -> Tabela de Clientes OK (sem falso positivo por dhcp.lan.ignore=1) + Coerência IPv6 OK + NAT64 OK
        res_g6 = self.sb.run_control("ipv6-mode-set", "ipv6_only")
        self.assertEqual(res_g6.returncode, 0)
        doc3 = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc3, "Tabela de Clientes").get("status"), "OK")
        self.assertEqual(get_check(doc3, "Coerência IPv6").get("status"), "OK")
        self.assertEqual(get_check(doc3, "NAT64 / DNS64").get("status"), "OK")

        # Remover PREF64 manualmente -> Doctor detecta e --fix restaura
        self.sb.run_sh("uci -q delete dhcp.lan.ra_pref64 && uci commit dhcp")
        doc3_broken = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc3_broken, "Coerência IPv6").get("status"), "WARN")
        self.assertEqual(get_check(doc3_broken, "NAT64 / DNS64").get("status"), "FAIL")
        doc3_fix = json.loads(self.sb.run_control("ark-doctor", "--fix", "--json").stdout)
        self.assertEqual(get_check(doc3_fix, "Coerência IPv6").get("status"), "FIXED")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_pref64"), "64:ff9b::/96")

        # 4. Volta para dual_stack (e reverte aparelho) mas deixa script residual -> Doctor detecta WARN e --fix limpa
        self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:71", "iPad-Doctor", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.sb.run_control("ipv6-mode-set", "dual_stack")
        with open(nat64_sh, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\n")
        doc4_stale = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        self.assertEqual(get_check(doc4_stale, "NAT64 / DNS64").get("status"), "WARN")
        doc4_fix = json.loads(self.sb.run_control("ark-doctor", "--fix", "--json").stdout)
        self.assertEqual(get_check(doc4_fix, "NAT64 / DNS64").get("status"), "FIXED")
        self.assertFalse(os.path.exists(nat64_sh))

    def test_42_jool_dead_exit_zero_does_not_loop_doctor(self):
        """jool -i ark_nat64 instance status retorna exit 0 mesmo imprimindo 'Dead'; deve exigir 'Running'."""
        import subprocess
        import tempfile
        common_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "common.sh")
        doctor_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "modules", "doctor.sh")
        ipv6_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "modules", "network_ipv6_mwan.sh")

        with tempfile.TemporaryDirectory(prefix="ark_jool_dead_") as tmp:
            mock_bin = os.path.join(tmp, "bin")
            os.makedirs(mock_bin, exist_ok=True)
            jool_path = os.path.join(mock_bin, "jool")

            # 1. jool imprime "Dead" mas sai com exit code 0 -> ark_jool_instance_running DEVE retornar 1
            with open(jool_path, "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\nprintf 'Dead\\n(Instance '\''ark_nat64'\'' does not exist.)\\n'\nexit 0\n")
            os.chmod(jool_path, 0o755)
            env = os.environ.copy()
            env["PATH"] = f"{mock_bin}:/usr/bin:/bin"
            rc_dead = subprocess.run(
                ["sh", "-c", f'. "{common_sh}"; ark_jool_instance_running "ark_nat64"'],
                env=env,
                capture_output=True,
                text=True,
            ).returncode
            self.assertNotEqual(rc_dead, 0, "ark_jool_instance_running tratou 'Dead' (rc=0) como instancia ativa!")

            # 2. jool imprime "Running" e sai com exit code 0 -> ark_jool_instance_running DEVE retornar 0
            with open(jool_path, "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\nprintf 'Running\\n'\nexit 0\n")
            os.chmod(jool_path, 0o755)
            rc_run = subprocess.run(
                ["sh", "-c", f'. "{common_sh}"; ark_jool_instance_running "ark_nat64"'],
                env=env,
                capture_output=True,
                text=True,
            ).returncode
            self.assertEqual(rc_run, 0, "ark_jool_instance_running falhou ao reconhecer instancia 'Running'!")

        # 3. Nenhum modulo deve confiar no exit code cru de 'jool -i ark_nat64 instance status' sem filtrar Running
        for path in (doctor_sh, ipv6_sh):
            with open(path, "r", encoding="utf-8") as fh:
                txt = fh.read()
            self.assertNotIn("jool -i ark_nat64 instance status >/dev/null", txt, f"Checagem insegura em {path}")

    def test_43_wan_vlan_lifecycle_and_safe_cleanup(self):
        """[WAN-VLAN] Ciclo de vida completo da VLAN WAN: criacao, troca, desativacao, legado, protecao manual e mode=lan"""
        def find_8021q_sections(dev_name):
            out = self.sb.run_sh("uci -q show network").stdout
            secs = []
            for line in out.splitlines():
                if line.endswith("=device"):
                    sec = line.split(".", 1)[1].split("=", 1)[0]
                    name = self.sb.uci_get(f"network.{sec}.name")
                    dtype = self.sb.uci_get(f"network.{sec}.type")
                    if name == dev_name and dtype == "8021q":
                        secs.append(sec)
            return secs

        # Prepara bridge LAN padrao para validar retorno limpo de porta e nao-poluicao com subinterface VLAN
        self.sb.run_sh(
            "uci -q set network.br_lan=device && "
            "uci -q set network.br_lan.type=bridge && "
            "uci -q set network.br_lan.name=br-lan && "
            "uci -q add_list network.br_lan.ports=lan1 && "
            "uci -q add_list network.br_lan.ports=lan2 && "
            "uci -q set network.lan.device=br-lan && "
            "uci commit network"
        )

        # 1. Criacao de VLAN personalizada (eth1 + vlan=100)
        r1 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=100")
        self.assertEqual(r1.returncode, 0, f"Falha ao criar VLAN 100: {r1.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1.100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan"), "100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan_device"), "eth1.100")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan_created"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.saved_vlan_base_dev"), "eth1")
        secs100 = find_8021q_sections("eth1.100")
        self.assertEqual(len(secs100), 1, f"Esperado 1 device 8021q eth1.100, achado: {secs100}")
        self.assertEqual(self.sb.uci_get(f"network.{secs100[0]}.ifname"), "eth1")
        self.assertEqual(self.sb.uci_get(f"network.{secs100[0]}.vid"), "100")
        self.assertEqual(self.sb.uci_get(f"network.{secs100[0]}.ark_managed"), "1")
        self.assertEqual(self.sb.uci_get(f"network.{secs100[0]}.ark_owner"), "wan")

        # 2. Idempotencia (reaplicar vlan=100 sem device_mtu=1508 nao duplica nem apaga secao 8021q)
        r2 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=100")
        self.assertEqual(r2.returncode, 0, f"Falha na idempotencia VLAN 100: {r2.stderr}")
        secs100_2 = find_8021q_sections("eth1.100")
        self.assertEqual(len(secs100_2), 1)
        self.assertEqual(self.sb.uci_get(f"network.{secs100_2[0]}.ark_managed"), "1")
        self.assertEqual(self.sb.uci_get(f"network.{secs100_2[0]}.ark_owner"), "wan")

        # 3. Troca de VLAN ID (100 -> 200) cria eth1.200 e apaga eth1.100 criada pelo ARK
        r3 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=200")
        self.assertEqual(r3.returncode, 0, f"Falha ao trocar VLAN 100->200: {r3.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1.200")
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan"), "200")
        self.assertEqual(find_8021q_sections("eth1.100"), [], "VLAN antiga eth1.100 deveria ter sido removida!")
        self.assertEqual(len(find_8021q_sections("eth1.200")), 1)

        # 4. Desativar VLAN (vlan=), inclusive quando device ainda vier como eth1.200 (payload legado)
        r4 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1.200", "proto=dhcp", "metric=10", "vlan=")
        self.assertEqual(r4.returncode, 0, f"Falha ao desativar VLAN 200: {r4.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan.ifname"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "eth1")
        self.assertIsNone(self.sb.uci_get("network.wan.ark_vlan"))
        self.assertIsNone(self.sb.uci_get("network.wan.ark_vlan_device"))
        self.assertIsNone(self.sb.uci_get("network.wan.ark_vlan_created"))
        self.assertIsNone(self.sb.uci_get("network.wan.saved_vlan_base_dev"))
        self.assertEqual(find_8021q_sections("eth1.200"), [], "VLAN desativada eth1.200 deveria ter sido apagada!")
        br_ports = self.sb.uci_get("network.br_lan.ports") or ""
        self.assertNotIn("eth1.200", br_ports, "Subinterface VLAN jamais deve entrar na bridge LAN!")

        # 5. Limpeza de VLAN legada criada por versao anterior do ARK (anonima sem ark_managed/ark_vlan_created, mas com ark_vlan/ark_phys_port)
        self.sb.run_sh(
            "sec=$(uci -q add network device) && "
            "uci -q set network.$sec.type=8021q && "
            "uci -q set network.$sec.ifname=eth1 && "
            "uci -q set network.$sec.vid=300 && "
            "uci -q set network.$sec.name=eth1.300 && "
            "uci -q set network.wan.device=eth1.300 && "
            "uci -q set network.wan.ifname=eth1.300 && "
            "uci -q set network.wan.ark_phys_port=eth1.300 && "
            "uci -q set network.wan.ark_vlan=300 && "
            "uci commit network"
        )
        r5 = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=")
        self.assertEqual(r5.returncode, 0, f"Falha ao limpar VLAN legada: {r5.stderr}")
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.wan.ark_phys_port"), "eth1")
        self.assertEqual(find_8021q_sections("eth1.300"), [], "VLAN legada eth1.300 criada anteriormente deveria ser removida!")

        # 6a. Protecao de device manual pre-existente (nao criado pelo ARK -> ark_vlan_created=0 e NAO deve ser deletado)
        self.sb.run_sh(
            "uci -q set network.manual_vlan_50=device && "
            "uci -q set network.manual_vlan_50.type=8021q && "
            "uci -q set network.manual_vlan_50.ifname=eth1 && "
            "uci -q set network.manual_vlan_50.vid=50 && "
            "uci -q set network.manual_vlan_50.name=eth1.50 && "
            "uci commit network"
        )
        r6a = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=50")
        self.assertEqual(r6a.returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan.ark_vlan_created"), "0")
        r6b = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=")
        self.assertEqual(r6b.returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1")
        self.assertEqual(self.sb.uci_get("network.manual_vlan_50.name"), "eth1.50", "Device manual pre-existente nao deve ser apagado!")

        # 6b. Protecao por referencia compartilhada (outra interface usando eth1.150)
        r6c = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=150")
        self.assertEqual(r6c.returncode, 0)
        self.sb.run_sh("uci -q set network.iptv=interface && uci -q set network.iptv.proto=dhcp && uci -q set network.iptv.device=eth1.150 && uci commit network")
        r6d = self.sb.run_control("wan-save", "iface=wan", "mode=wan", "device=eth1", "proto=dhcp", "metric=10", "vlan=")
        self.assertEqual(r6d.returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1")
        self.assertEqual(len(find_8021q_sections("eth1.150")), 1, "Device eth1.150 referenciado por outra interface deve ser preservado!")
        self.sb.run_sh("uci -q delete network.iptv && uci commit network")

        # 7. Conversao de WAN2 com VLAN ativa (lan4.100) de volta para LAN apaga device e retorna porta limpa lan4 para br-lan
        r7a = self.sb.run_control("wan-save", "iface=wan2", "mode=wan", "device=lan4", "proto=dhcp", "metric=20", "vlan=100")
        self.assertEqual(r7a.returncode, 0)
        self.assertEqual(len(find_8021q_sections("lan4.100")), 1)
        r7b = self.sb.run_control("wan-save", "iface=wan2", "mode=lan")
        self.assertEqual(r7b.returncode, 0, f"Falha ao voltar wan2 com VLAN para LAN: {r7b.stderr}")
        self.assertIsNone(self.sb.uci_get("network.wan2"))
        self.assertEqual(find_8021q_sections("lan4.100"), [], "Device lan4.100 deveria ter sido apagado ao voltar WAN2 para LAN!")
        br_ports2 = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("lan4", br_ports2, "Porta fisica limpa lan4 deveria voltar para br-lan!")
        self.assertNotIn("lan4.100", br_ports2, "Subinterface lan4.100 nao pode ir para br-lan!")

        # 8. Retrocompatibilidade CLI quando argumento vlan= nao e informado
        r8 = self.sb.run_control("wan-save", "iface=wan", "proto=dhcp", "device=eth1.10", "metric=10")
        self.assertEqual(r8.returncode, 0)
        self.assertEqual(self.sb.uci_get("network.wan.device"), "eth1.10")

    def test_44_pppoe_turbo_xray_passive_pmtud_and_diagnostics(self):
        """Valida pppoe-xray (endian sid, OUI BRAS, CGNAT), auto-cura passiva PMTUD, pppoe-log por interface, ezsetup purge e host_uniq/ac/service"""
        # 1. pppoe-xray: /proc/net/pppoe LE vs BE + BRAS OUI + escopo IPv4 + ledger/healed
        proc_dir = os.path.join(self.sb.temp_dir, "proc", "net")
        os.makedirs(proc_dir, exist_ok=True)
        with open(os.path.join(proc_dir, "pppoe"), "w", encoding="utf-8") as f:
            f.write("Id       Address              Device\n")
            f.write("00004200 70:72:cf:11:22:33     eth1\n")
            f.write("00003412 00:0c:42:aa:bb:cc     lan4\n")
        ppp_sys = os.path.join(self.sb.sys_net, "pppoe-wan")
        os.makedirs(ppp_sys, exist_ok=True)
        with open(os.path.join(ppp_sys, "mtu"), "w", encoding="utf-8") as f:
            f.write("1500\n")
        with open(os.path.join(self.sb.temp_dir, "tmp", "ark-mtu-probed-wan"), "w", encoding="utf-8") as f:
            f.write("1500\n")
        with open(os.path.join(self.sb.temp_dir, "etc", "ark-pppoe-ledger.json"), "w", encoding="utf-8") as f:
            f.write('{"sid":"0x0042"}\n')

        res_xray_le = self.sb.run_sh(
            f'ARK_ARCH=aarch64 ARK_PPPOE_XRAY_IPV4=100.64.20.5 /bin/sh "{os.path.join(REPO_DIR, "root/usr/sbin/equipe-dashboard-control")}" pppoe-xray wan'
        )
        self.assertEqual(res_xray_le.returncode, 0, res_xray_le.stderr)
        x_le = json.loads(res_xray_le.stdout)
        self.assertTrue(x_le["session_up"])
        self.assertEqual(x_le["sid"], "0x0042")
        self.assertEqual(x_le["bras_vendor"], "Huawei")
        self.assertEqual(x_le["ipv4_scope"], "cgnat")
        self.assertEqual(x_le["kernel_mtu"], 1500)
        self.assertTrue(x_le["ledger_present"])
        self.assertFalse(x_le["pmtud_healed"])

        res_xray_be = self.sb.run_sh(
            f'ARK_ARCH=mips ARK_PPPOE_XRAY_IPV4=187.10.20.30 /bin/sh "{os.path.join(REPO_DIR, "root/usr/sbin/equipe-dashboard-control")}" pppoe-xray wan2'
        )
        self.assertEqual(res_xray_be.returncode, 0, res_xray_be.stderr)
        x_be = json.loads(res_xray_be.stdout)
        self.assertEqual(x_be["sid"], "0x3412")
        self.assertEqual(x_be["bras_vendor"], "MikroTik")
        self.assertEqual(x_be["ipv4_scope"], "public")

        # 2. Auto-cura passiva PMTUD (baseline -> delta TCPMTUPFail -> heal 1500 -> 1492 sem derrubar sessao)
        with open(os.path.join(proc_dir, "netstat"), "w", encoding="utf-8") as f:
            f.write("TcpExt: SyncookiesSent TCPMTUPFail TCPSynRetrans\n")
            f.write("TcpExt: 0 0 1\n")
        with open(os.path.join(proc_dir, "snmp"), "w", encoding="utf-8") as f:
            f.write("Ip: Forwarding FragFails\n")
            f.write("Ip: 1 0\n")
            f.write("Tcp: RtoAlgorithm OutSegs RetransSegs\n")
            f.write("Tcp: 1 100 0\n")
        with open(os.path.join(self.sb.temp_dir, "tmp", "ark-mtu-probed-wan"), "w", encoding="utf-8") as f:
            f.write("1492\n")

        turbo_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "pppoe-turbo.sh")
        res_b = self.sb.run_sh(f'. "{turbo_sh}"; ARK_NETWATCH_NOW_EPOCH=20000 ark_pppoe_passive_mtu_heal wan')
        self.assertEqual(res_b.returncode, 0, res_b.stderr)
        with open(os.path.join(ppp_sys, "mtu"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1500")

        with open(os.path.join(proc_dir, "netstat"), "w", encoding="utf-8") as f:
            f.write("TcpExt: SyncookiesSent TCPMTUPFail TCPSynRetrans\n")
            f.write("TcpExt: 0 2 1\n")
        res_h = self.sb.run_sh(f'. "{turbo_sh}"; ARK_NETWATCH_NOW_EPOCH=20016 ark_pppoe_passive_mtu_heal wan')
        self.assertEqual(res_h.returncode, 0, res_h.stderr)
        with open(os.path.join(ppp_sys, "mtu"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1492")
        with open(os.path.join(self.sb.temp_dir, "tmp", "ark-pmtud-healed-wan"), encoding="utf-8") as f:
            self.assertEqual(f.read().strip(), "1492")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra_mtu"), "1492")

        # 3. pppoe-log filtrado por interface + Diagnostico ARK
        log_dir = os.path.join(self.sb.temp_dir, "var", "log")
        os.makedirs(log_dir, exist_ok=True)
        with open(os.path.join(log_dir, "messages"), "w", encoding="utf-8") as f:
            f.write("pppd[101]: Plugin rp-pppoe.so loaded.\n")
            f.write("pppd[101]: PPP session is 66 (0x42) ipparam wan pppoe-wan\n")
            f.write("pppd[101]: Timeout waiting for PADO packets\n")
            f.write("pppd[202]: PPP session is 77 (0x4d) ipparam wan2 pppoe-wan2\n")
            f.write("pppd[202]: CHAP authentication failed\n")
        res_l1 = self.sb.run_control("pppoe-log", "wan", "50")
        self.assertEqual(res_l1.returncode, 0, res_l1.stderr)
        self.assertIn("[Diagnostico ARK: PADO_TIMEOUT", res_l1.stdout)
        self.assertNotIn("pppoe-wan2", res_l1.stdout)
        res_l2 = self.sb.run_control("pppoe-log", "wan2", "50")
        self.assertEqual(res_l2.returncode, 0, res_l2.stderr)
        self.assertIn("[Diagnostico ARK: AUTH_FAILED", res_l2.stdout)
        self.assertNotIn("pppoe-wan ", res_l2.stdout)

        # 4. host_uniq, ac, service + limpeza de orfaos ao mudar para dhcp + colisao de perfil
        res_hs = self.sb.run_control(
            "wan-save", "iface=wan", "proto=pppoe", "username=fibra_user", "password=fibra_pass",
            "host_uniq=deadbeef", "ac=BRAS-SP01", "service=FTTH"
        )
        self.assertEqual(res_hs.returncode, 0, res_hs.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.host_uniq"), "deadbeef")
        self.assertEqual(self.sb.uci_get("network.wan.ac"), "BRAS-SP01")
        self.assertEqual(self.sb.uci_get("network.wan.service"), "FTTH")

        res_dhcp = self.sb.run_control("wan-save", "iface=wan", "proto=dhcp", "device=eth1", "metric=10")
        self.assertEqual(res_dhcp.returncode, 0, res_dhcp.stderr)
        for opt in ("password", "keepalive", "keepalive_adaptive", "pppd_options", "host_uniq", "ac", "service"):
            self.assertIsNone(self.sb.uci_get(f"network.wan.{opt}"), f"Opcao orfa network.wan.{opt} deveria ser removida")

        r_p1 = self.sb.run_control("pppoe-profile-save", "name=Fibra-1", "username=u1", "password=p1")
        r_p2 = self.sb.run_control("pppoe-profile-save", "name=Fibra 1", "username=u2", "password=p2")
        self.assertEqual(r_p1.returncode, 0, r_p1.stderr)
        self.assertEqual(r_p2.returncode, 0, r_p2.stderr)
        profs = json.loads(r_p2.stdout).get("profiles", [])
        self.assertEqual(len(profs), 2)
        self.assertNotEqual(profs[0]["id"], profs[1]["id"])

        # 5. ez-setup-apply purga wan1_password e wan2_password de equipe_dashboard e aplica chmod 600
        res_ezs = self.sb.run_control(
            "ez-setup-save", "wan1_proto=pppoe", "wan1_username=ez1", "wan1_password=segredo1",
            "wan2_enabled=1", "wan2_port=lan4", "wan2_proto=pppoe", "wan2_username=ez2", "wan2_password=segredo2"
        )
        self.assertEqual(res_ezs.returncode, 0, res_ezs.stderr)
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=4")
        res_eza = self.sb.run_control("ez-setup-apply")
        self.assertEqual(res_eza.returncode, 0, res_eza.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.password"), "segredo1")
        self.assertEqual(self.sb.uci_get("network.wan2.password"), "segredo2")
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.setup.wan1_password"))
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.setup.wan2_password"))
        self.assertEqual(os.stat(os.path.join(self.sb.etc_config, "network")).st_mode & 0o777, 0o600)
        self.assertEqual(os.stat(os.path.join(self.sb.etc_config, "equipe_dashboard")).st_mode & 0o777, 0o600)

    def test_pppoe_profile_vlan_and_speeds_lifecycle(self):
        # 1. Perfil TIM com VLAN 100 e velocidades 1000/500 Mbps (em Kbps)
        r_tim = self.sb.run_control(
            "pppoe-profile-save",
            "name=TIM",
            "username=tim@fibra",
            "password=pass_tim",
            "vlan=100",
            "plan_dl=1000000",
            "plan_ul=500000",
        )
        self.assertEqual(r_tim.returncode, 0, r_tim.stderr)
        profs = json.loads(r_tim.stdout).get("profiles", [])
        tim = next((p for p in profs if p["name"] == "TIM"), None)
        self.assertIsNotNone(tim)
        self.assertEqual(tim["vlan"], "100")
        self.assertTrue(tim["vlan_saved"])
        self.assertEqual(tim["plan_dl"], "1000000")
        self.assertEqual(tim["plan_ul"], "500000")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_tim.vlan"), "100")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_tim.vlan_mode"), "custom")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_tim.plan_dl"), "1000000")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_tim.plan_ul"), "500000")

        # 2. Perfil SimTelecom sem VLAN e 800/800 Mbps
        r_sim = self.sb.run_control(
            "pppoe-profile-save",
            "name=SimTelecom",
            "username=sim@fibra",
            "password=pass_sim",
            "vlan=",
            "plan_dl=800000",
            "plan_ul=800000",
        )
        self.assertEqual(r_sim.returncode, 0, r_sim.stderr)
        profs = json.loads(r_sim.stdout).get("profiles", [])
        sim = next((p for p in profs if p["name"] == "SimTelecom"), None)
        self.assertIsNotNone(sim)
        self.assertEqual(sim["vlan"], "")
        self.assertTrue(sim["vlan_saved"])
        self.assertEqual(sim["plan_dl"], "800000")
        self.assertEqual(sim["plan_ul"], "800000")
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.prof_simtelecom.vlan"))
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_simtelecom.vlan_mode"), "none")

        # 3. Perfil legado salvo via CLI sem vlan/plan_dl/plan_ul mantem vlan_saved=False
        r_old = self.sb.run_control(
            "pppoe-profile-save",
            "name=Legado",
            "username=old@isp",
            "password=pass_old",
        )
        self.assertEqual(r_old.returncode, 0, r_old.stderr)
        r_list = self.sb.run_control("pppoe-profiles-list")
        self.assertEqual(r_list.returncode, 0, r_list.stderr)
        listed = {p["name"]: p for p in json.loads(r_list.stdout).get("profiles", [])}
        self.assertEqual(listed["Legado"]["vlan"], "")
        self.assertFalse(listed["Legado"]["vlan_saved"])
        self.assertEqual(listed["Legado"]["plan_dl"], "")
        self.assertEqual(listed["Legado"]["plan_ul"], "")
        self.assertEqual(listed["TIM"]["vlan"], "100")
        self.assertEqual(listed["SimTelecom"]["plan_dl"], "800000")

        # 4. Atualizar TIM removendo VLAN e zerando velocidades limpa opcoes no UCI
        r_upd = self.sb.run_control(
            "pppoe-profile-save",
            "name=TIM",
            "username=tim@fibra",
            "password=pass_tim",
            "vlan=",
            "plan_dl=0",
            "plan_ul=0",
        )
        self.assertEqual(r_upd.returncode, 0, r_upd.stderr)
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.prof_tim.vlan"))
        self.assertEqual(self.sb.uci_get("equipe_dashboard.prof_tim.vlan_mode"), "none")
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.prof_tim.plan_dl"))
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.prof_tim.plan_ul"))

        # 5. Validacao estrita rejeita VLAN e velocidades invalidas
        for bad_args in (
            ("name=BadVlanHigh", "username=u", "vlan=4095"),
            ("name=BadVlanTxt", "username=u", "vlan=abc"),
            ("name=BadDlNeg", "username=u", "plan_dl=-100"),
            ("name=BadUlTxt", "username=u", "plan_ul=fast"),
        ):
            res_bad = self.sb.run_control("pppoe-profile-save", *bad_args)
            self.assertEqual(res_bad.returncode, 2, f"Esperado exit 2 para {bad_args}, obteve {res_bad.returncode}")

        # 6. Delete preserva schema completo nos perfis restantes
        r_del = self.sb.run_control("pppoe-profile-delete", "prof_legado")
        self.assertEqual(r_del.returncode, 0, r_del.stderr)
        rem = {p["name"]: p for p in json.loads(r_del.stdout).get("profiles", [])}
        self.assertIn("SimTelecom", rem)
        self.assertTrue(rem["SimTelecom"]["vlan_saved"])
        self.assertEqual(rem["SimTelecom"]["plan_ul"], "800000")


if __name__ == "__main__":
    unittest.main(verbosity=2)




