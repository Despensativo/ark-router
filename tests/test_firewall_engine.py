#!/usr/bin/env python3
"""
ARK Router Automated Test Suite - Universal Firewall Architecture (fw3 vs fw4)
Validates dynamic firewall engine detection, zero iptables pollution on fw4,
and backward compatibility for fw3 systems.
"""
import unittest
import json
import os
import sys
sys.path.insert(0, os.path.dirname(__file__))
from test_harness import RouterSandbox

REPO_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

class TestFirewallEngine(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_01_doctor_firewall_check_fw4(self):
        """Valida se a checagem 10 do ark-doctor reporta OK para pureza de firewall fw4 em sandbox sem regras legadas"""
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0, f"Falha ao rodar ark-doctor: {res.stderr}")
        data = json.loads(res.stdout)
        self.assertIn("checks", data)
        fw_checks = [c for c in data["checks"] if "Firewall" in c.get("name", "")]
        self.assertTrue(len(fw_checks) > 0, "Checagem de integridade do firewall ausente no ark-doctor")
        fw_check = fw_checks[0]
        self.assertEqual(fw_check.get("status"), "OK")
        self.assertIn("nftables", fw_check.get("message", ""))

    def test_02_doctor_firewall_legacy_detection_and_fix(self):
        """Valida deteccao e auto-cura de comandos legados iptables em /etc/firewall.user"""
        fw_user = os.path.join(self.sb.temp_dir, "etc", "firewall.user")
        with open(fw_user, "w") as f:
            f.write("#!/bin/sh\niptables -t nat -A PREROUTING -p tcp --dport 53 -j REDIRECT --to-ports 53\n")

        # 1. Auditoria sem fix deve reportar WARN
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        data = json.loads(res.stdout)
        fw_checks = [c for c in data["checks"] if "Firewall" in c.get("name", "")]
        self.assertTrue(len(fw_checks) > 0)
        self.assertEqual(fw_checks[0].get("status"), "WARN")
        self.assertIn("/etc/firewall.user", fw_checks[0].get("message", ""))

        # 2. --fix não pode apagar regras cujo proprietário não foi identificado.
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        data_fix = json.loads(res_fix.stdout)
        fw_checks_fix = [c for c in data_fix["checks"] if "Firewall" in c.get("name", "")]
        self.assertEqual(fw_checks_fix[0].get("status"), "WARN")

        # 3. A configuração original permanece disponível para revisão/migração.
        with open(fw_user, "r") as f:
            content = f.read()
        self.assertIn("iptables", content)

    def test_03_clean_ipv6_firewall_no_ip6tables_leak_on_fw4(self):
        """Valida se sync-ipv6-firewall e clean_ipv6_selective_firewall nao poluem o kernel com regras ip6tables"""
        res = self.sb.run_control("sync-ipv6-firewall")
        self.assertEqual(res.returncode, 0)

        # Inspeciona se foi criada tabela nativa nftables (arquivo em /etc/ark ou /tmp)
        # Nao deve criar nenhum arquivo .sh que invoque ip6tables
        ark_dir = os.path.join(self.sb.temp_dir, "etc", "ark")
        if os.path.isdir(ark_dir):
            sh_files = [f for f in os.listdir(ark_dir) if f.endswith(".sh")]
            for sh_file in sh_files:
                with open(os.path.join(ark_dir, sh_file), "r") as f:
                    content = f.read()
                self.assertNotIn("ip6tables", content, f"Chamada ip6tables detectada indevidamente em {sh_file}")

    def test_04_fw3_legacy_fallback(self):
        """Valida que em sistema legado sem fw4, o doctor audita iptables normalmente"""
        if os.path.exists(self.sb.fw4_wrapper):
            os.remove(self.sb.fw4_wrapper)
        if os.path.exists(self.sb.nft_wrapper):
            os.remove(self.sb.nft_wrapper)

        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        data = json.loads(res.stdout)
        fw_checks = [c for c in data["checks"] if "Firewall" in c.get("name", "")]
        self.assertTrue(len(fw_checks) > 0)
        self.assertIn("fw3 iptables", fw_checks[0].get("name", ""))
        self.assertEqual(fw_checks[0].get("status"), "OK")

    def test_05_addon_upnp_install_nftables_on_fw4(self):
        """Valida que instalacao e limpeza de UPnP em fw4 requisitam miniupnpd-nftables e nunca miniupnpd legado"""
        common_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "common.sh").replace("\\", "/")
        ezsetup_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "modules", "ezsetup.sh").replace("\\", "/")
        cmd = f". '{common_sh}' && . '{ezsetup_sh}' && cleanup_packages upnp"
        res = self.sb.run_sh(cmd)
        self.assertEqual(res.returncode, 0, f"Falha ao executar cleanup_packages: {res.stderr}")
        self.assertIn("miniupnpd-nftables", res.stdout)

    def test_06_inverted_upnp_detection_and_auto_migration(self):
        """Valida que pacote miniupnpd-iptables instalado indevidamente em fw4 eh detectado e migrado pelo ark-doctor"""
        opkg_dir = os.path.join(self.sb.temp_dir, "usr", "lib", "opkg", "info")
        os.makedirs(opkg_dir, exist_ok=True)
        with open(os.path.join(opkg_dir, "miniupnpd-iptables.control"), "w") as f:
            f.write("Package: miniupnpd-iptables\nVersion: 2.3.3-2\nDepends: iptables\n")

        # 1. Checagem do ark-doctor deve acusar WARN para o pacote incompativel
        res = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res.returncode, 0)
        data = json.loads(res.stdout)
        fw_checks = [c for c in data["checks"] if "Firewall" in c.get("name", "")]
        self.assertEqual(fw_checks[0].get("status"), "WARN")
        self.assertIn("miniupnpd", fw_checks[0].get("message", ""))

        # 2. feature_missing_installable deve considerar upnp pendente de instalacao/reparo
        common_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "common.sh").replace("\\", "/")
        ezsetup_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "modules", "ezsetup.sh").replace("\\", "/")
        cmd = f". '{common_sh}' && . '{ezsetup_sh}' && feature_missing_installable upnp"
        res_check = self.sb.run_sh(cmd)
        self.assertEqual(res_check.returncode, 0, "UPnP invertido deveria retornar 0 (necessita reparo)")

        # 3. Migração de pacote depende do fluxo de instalação, não da auditoria.
        res_fix = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(res_fix.returncode, 0)
        data_fix = json.loads(res_fix.stdout)
        fw_checks_fix = [c for c in data_fix["checks"] if "Firewall" in c.get("name", "")]
        self.assertEqual(fw_checks_fix[0].get("status"), "WARN")

    def test_07_upnp_settings_save_and_leases_lifecycle(self):
        """Valida upnp-save, upnp-status, upnp-delete-lease e upnp-clear-leases no backend"""
        upnp_cfg = os.path.join(self.sb.etc_config, "upnpd")
        with open(upnp_cfg, "w", encoding="utf-8") as f:
            f.write("config upnpd 'config'\n\toption enabled '0'\n\toption download '1024'\n\toption upload '512'\n")

        res_save = self.sb.run_control(
            "upnp-save", "1", "1", "1", "1", "1", "stun.cloudflare.com", "900", "5555", "800", "400"
        )
        self.assertEqual(res_save.returncode, 0, f"Erro em upnp-save: {res_save.stderr}")
        self.assertEqual(self.sb.uci_get("upnpd.config.enabled"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.enable_upnp"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.enable_natpmp"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.secure_mode"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.use_stun"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_host"), "stun.cloudflare.com")
        self.assertEqual(self.sb.uci_get("upnpd.config.clean_ruleset_interval"), "900")
        self.assertEqual(self.sb.uci_get("upnpd.config.port"), "5555")
        self.assertEqual(self.sb.uci_get("upnpd.config.download"), "102400")
        self.assertEqual(self.sb.uci_get("upnpd.config.upload"), "51200")

        res_status = self.sb.run_control("upnp-status")
        self.assertEqual(res_status.returncode, 0)
        st = json.loads(res_status.stdout)
        self.assertTrue(st["enabled"])
        self.assertTrue(st["enable_upnp"])
        self.assertTrue(st["enable_natpmp"])
        self.assertTrue(st["secure_mode"])
        self.assertTrue(st["use_stun"])
        self.assertEqual(st["clean_ruleset_interval"], 900)
        self.assertEqual(st["port"], 5555)
        self.assertEqual(st["download_mbps"], 800)
        self.assertEqual(st["upload_mbps"], 400)
        self.assertEqual(st["download_kbs"], 102400)
        self.assertEqual(st["upload_kbs"], 51200)
        self.assertIsInstance(st["leases"], list)

    def _set_wan_ubus_ip(self, ipv4_addr):
        ubus_wrapper = os.path.join(self.sb.bin_dir, "ubus")
        with open(ubus_wrapper, "w", encoding="utf-8") as f:
            f.write(
                f"""#!/bin/sh
case "$*" in
  *"network.interface.wan status"*)
    printf '{{"up":true,"l3_device":"pppoe-wan","ipv4-address":[{{"address":"{ipv4_addr}"}}],"route":[{{"target":"0.0.0.0","nexthop":"10.0.0.1"}}]}}\\n'
    ;;
  *)
    printf '{{}}\\n'
    ;;
esac
"""
            )
        os.chmod(ubus_wrapper, 0o755)

    def test_08_ipv4_scope_and_no_zone_masq_sed_drift(self):
        """Valida classificacao IPv4 (public/cgnat/private/none) e ausencia de sed -i em zone-masq.uc."""
        common_sh = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "common.sh").replace("\\", "/")
        cases = [
            ("191.100.1.50", "public"),
            ("100.63.255.254", "public"),
            ("100.64.21.207", "cgnat"),
            ("100.127.255.1", "cgnat"),
            ("100.128.0.1", "public"),
            ("192.168.18.2", "private"),
            ("10.0.0.2", "private"),
            ("172.16.1.1", "private"),
            ("172.31.255.1", "private"),
            ("172.32.0.1", "public"),
            ("", "none"),
        ]
        for ip_val, expected in cases:
            res = self.sb.run_sh(f". '{common_sh}' && ark_classify_ipv4_scope '{ip_val}'")
            self.assertEqual(res.returncode, 0)
            self.assertEqual(res.stdout.strip(), expected, f"Falha para IP {ip_val}")

        tpl_dir = os.path.join(self.sb.temp_dir, "usr", "share", "firewall4", "templates")
        os.makedirs(tpl_dir, exist_ok=True)
        tpl_path = os.path.join(tpl_dir, "zone-masq.uc")
        original = "oifname {{ oif }} masquerade comment {{ comment }};\n"
        with open(tpl_path, "w", encoding="utf-8") as f:
            f.write(original)

        res_opt = self.sb.run_sh(f". '{common_sh}' && ark_optimize_nat_endpoint_independent")
        self.assertEqual(res_opt.returncode, 0)
        with open(tpl_path, "r", encoding="utf-8") as f:
            self.assertEqual(f.read(), original)

        # Se /usr/share/firewall4/templates/zone-masq.uc possuia drift legado 'masquerade persistent comment', restaura de /rom
        rom_tpl_dir = os.path.join(self.sb.temp_dir, "rom", "usr", "share", "firewall4", "templates")
        os.makedirs(rom_tpl_dir, exist_ok=True)
        rom_tpl_path = os.path.join(rom_tpl_dir, "zone-masq.uc")
        clean_rom = 'masquerade comment "!fw4: Masquerade {{ zone.name }}"\n'
        drifted = 'masquerade persistent comment "!fw4: Masquerade {{ zone.name }}"\n'
        with open(rom_tpl_path, "w", encoding="utf-8") as f:
            f.write(clean_rom)
        with open(tpl_path, "w", encoding="utf-8") as f:
            f.write(drifted)
        res_cure = self.sb.run_sh(f". '{common_sh}' && ark_optimize_nat_endpoint_independent")
        self.assertEqual(res_cure.returncode, 0)
        with open(tpl_path, "r", encoding="utf-8") as f:
            self.assertEqual(f.read(), clean_rom)

        hotplug_upnp = os.path.join(REPO_DIR, "root", "etc", "hotplug.d", "iface", "55-ark-upnp-resync")
        self.assertTrue(os.path.isfile(hotplug_upnp))

    def test_09_nat_status_matrix_public_cgnat_double_nat_and_conflicts(self):
        """Valida nat-status para WAN publica + UPnP, CGNAT, Double NAT e conflito DMZ+UPnP."""
        self.sb.uci_set("upnpd.config=upnpd")
        self.sb.uci_set("upnpd.config.enabled=1")
        self.sb.uci_set("upnpd.config.igdv1=1")
        res_pub = self.sb.run_control("nat-status")
        self.assertEqual(res_pub.returncode, 0, res_pub.stderr)
        st_pub = json.loads(res_pub.stdout)
        self.assertEqual(st_pub["wan_scope"], "public")
        self.assertEqual(st_pub["effective_nat_grade"], "OPEN_NAT")
        self.assertFalse(st_pub["eim_persistent_active"])
        self.assertFalse(st_pub["kernel_fullcone_supported"])
        self.assertTrue(st_pub["igdv1_enabled"])

        self._set_wan_ubus_ip("100.64.21.207")
        res_cg = self.sb.run_control("nat-status")
        self.assertEqual(res_cg.returncode, 0)
        st_cg = json.loads(res_cg.stdout)
        self.assertEqual(st_cg["wan_scope"], "cgnat")
        self.assertEqual(st_cg["effective_nat_grade"], "CGNAT")
        self.assertIn("CGNAT_UPSTREAM", st_cg["warnings"])

        self._set_wan_ubus_ip("192.168.18.2")
        self.sb.uci_set("firewall.ark_dmz=redirect")
        self.sb.uci_set("firewall.ark_dmz.dest_ip=192.168.73.50")
        self.sb.uci_set("firewall.ark_dmz.enabled=1")
        res_dn = self.sb.run_control("nat-status")
        self.assertEqual(res_dn.returncode, 0)
        st_dn = json.loads(res_dn.stdout)
        self.assertEqual(st_dn["wan_scope"], "private")
        self.assertEqual(st_dn["effective_nat_grade"], "DOUBLE_NAT")
        self.assertTrue(st_dn["dmz_upnp_conflict"])
        self.assertIn("DOUBLE_NAT_ONT", st_dn["warnings"])
        self.assertIn("DMZ_UPNP_CONFLICT", st_dn["warnings"])

    def test_10_nat_fullcone_set_guardrails_and_state_preservation(self):
        """Valida guardrails stock, fw4+nft_fullcone (com offload_conflict) e fw3+xt_FULLCONENAT."""
        # 1. fw4 stock sem nft_fullcone -> rejeita modo 2 e nao polui firewall
        self.sb.uci_set("firewall.@defaults[0]=defaults")
        res_stock = self.sb.run_control("nat-fullcone-set", "2")
        self.assertNotEqual(res_stock.returncode, 0)
        self.assertIn(self.sb.uci_get("firewall.@defaults[0].fullcone"), ("", None))

        # 2. fw4 com nft_fullcone + template fullcone + flow_offloading=1
        os.makedirs(os.path.join(self.sb.temp_dir, "sys", "module", "nft_fullcone"), exist_ok=True)
        tpl_dir = os.path.join(self.sb.temp_dir, "usr", "share", "firewall4", "templates")
        os.makedirs(tpl_dir, exist_ok=True)
        with open(os.path.join(tpl_dir, "ruleset.uc"), "w", encoding="utf-8") as f:
            f.write("{% if (fw4.default_option('fullcone')): %}fullcone;{% endif %}\n")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")

        res_fw4_on = self.sb.run_control("nat-fullcone-set", "2")
        self.assertEqual(res_fw4_on.returncode, 0, res_fw4_on.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.saved_fullcone"), "__unset__")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].fullcone"), "2")
        # WAN-15: nat-fullcone-set 2 automatically turns off flow_offloading=0 to prevent offload_conflict
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")

        st_fw4 = json.loads(self.sb.run_control("nat-status").stdout)
        self.assertTrue(st_fw4["kernel_fullcone_supported"])
        self.assertTrue(st_fw4["kernel_fullcone_active"])
        self.assertEqual(st_fw4["kernel_fullcone_engine"], "nft_fullcone")
        self.assertEqual(st_fw4["effective_nat_grade"], "FULL_CONE_NAT1")
        self.assertFalse(st_fw4["offload_conflict"])

        # Manual re-enable of flow_offloading=1 while fullcone=2 is active MUST report offload_conflict=True
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        st_fw4_conflict = json.loads(self.sb.run_control("nat-status").stdout)
        self.assertTrue(st_fw4_conflict["offload_conflict"])
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")

        res_fw4_off = self.sb.run_control("nat-fullcone-set", "0")
        self.assertEqual(res_fw4_off.returncode, 0, res_fw4_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.fullcone_mode"), "0")
        self.assertIn(self.sb.uci_get("firewall.@defaults[0].fullcone"), ("", None))
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

        # 3. fw3 legado com xt_FULLCONENAT
        if os.path.exists(self.sb.fw4_wrapper):
            os.remove(self.sb.fw4_wrapper)
        if os.path.exists(self.sb.nft_wrapper):
            os.remove(self.sb.nft_wrapper)
        os.makedirs(os.path.join(self.sb.temp_dir, "sys", "module", "xt_FULLCONENAT"), exist_ok=True)

        res_fw3_bad = self.sb.run_control("nat-fullcone-set", "2")
        self.assertNotEqual(res_fw3_bad.returncode, 0)
        res_fw3_on = self.sb.run_control("nat-fullcone-set", "1")
        self.assertEqual(res_fw3_on.returncode, 0, res_fw3_on.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@zone[0].fullcone"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.fullcone_mode"), "1")

    def test_11_upnp_igdv1_ipv6_pinholes_and_backwards_compat(self):
        """Valida upnp-save com 12 args (igdv1 + ipv6_pinholes) e retrocompatibilidade de 10 args."""
        upnp_cfg = os.path.join(self.sb.etc_config, "upnpd")
        with open(upnp_cfg, "w", encoding="utf-8") as f:
            f.write("config upnpd 'config'\n\toption enabled '0'\n")

        res_12 = self.sb.run_control(
            "upnp-save", "1", "1", "1", "1", "1", "stun.cloudflare.com", "600", "5000", "500", "500", "1", "0"
        )
        self.assertEqual(res_12.returncode, 0, res_12.stderr)
        self.assertEqual(self.sb.uci_get("upnpd.config.igdv1"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.ipv6_disable"), "1")

        st12 = json.loads(self.sb.run_control("upnp-status").stdout)
        self.assertTrue(st12["igdv1"])
        self.assertFalse(st12["ipv6_pinholes"])

        # Chamada legada de 10 args deve preservar igdv1 e ipv6_disable
        res_10 = self.sb.run_control(
            "upnp-save", "1", "1", "1", "1", "1", "stun.cloudflare.com", "720", "5000", "600", "600"
        )
        self.assertEqual(res_10.returncode, 0, res_10.stderr)
        self.assertEqual(self.sb.uci_get("upnpd.config.igdv1"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.ipv6_disable"), "1")

    def test_12_nat_stun_probe_security_and_doctor_nat_check(self):
        """Valida sanitizacao de stun_host, JSON de nat-stun-probe e checagem Topologia NAT no ark-doctor."""
        res_inj = self.sb.run_control("nat-stun-probe", "stun.cloudflare.com;id", "3478")
        self.assertNotEqual(res_inj.returncode, 0)

        res_probe = self.sb.run_control("nat-stun-probe", "127.0.0.1", "3478")
        self.assertEqual(res_probe.returncode, 0, res_probe.stderr)
        probe_data = json.loads(res_probe.stdout)
        self.assertIn("probe_method", probe_data)
        self.assertEqual(probe_data.get("wan_ip"), "191.100.1.50")

        # Doctor com WAN publica sem conflitos -> OK
        doc_ok = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        nat_ok = [c for c in doc_ok["checks"] if "Topologia NAT" in c.get("name", "")]
        self.assertEqual(len(nat_ok), 1)
        self.assertEqual(nat_ok[0]["status"], "OK")

        # Doctor com CGNAT -> WARN
        self._set_wan_ubus_ip("100.64.21.207")
        doc_cg = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        nat_cg = [c for c in doc_cg["checks"] if "Topologia NAT" in c.get("name", "")]
        self.assertEqual(nat_cg[0]["status"], "WARN")
        self.assertIn("CGNAT", nat_cg[0]["message"])

        # Doctor com WAN publica mas conflito DMZ + UPnP -> WARN
        self._set_wan_ubus_ip("191.100.1.50")
        self.sb.uci_set("upnpd.config=upnpd")
        self.sb.uci_set("upnpd.config.enabled=1")
        self.sb.uci_set("firewall.ark_dmz=redirect")
        self.sb.uci_set("firewall.ark_dmz.dest_ip=192.168.73.50")
        self.sb.uci_set("firewall.ark_dmz.enabled=1")
        doc_conf = json.loads(self.sb.run_control("ark-doctor", "--json").stdout)
        nat_conf = [c for c in doc_conf["checks"] if "Topologia NAT" in c.get("name", "")]
        self.assertEqual(nat_conf[0]["status"], "WARN")
        self.assertIn("DMZ e UPnP", nat_conf[0]["message"])

    def test_13_fw4_upnp_resync_include_and_poisoned_config_safety(self):
        """Valida fw4-upnp-resync.sh sob config() bloqueado pelo fw4 e registro de firewall.ark_upnp_resync em set_upnp."""
        hook = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "fw4-upnp-resync.sh").replace("\\", "/")
        self.assertTrue(os.path.isfile(hook))

        # Simula exatamente o ambiente de main.uc:run_includes(): config() envenenado + dot source em sh
        res_hook = self.sb.run_sh(f'config() {{ echo "You cannot use UCI in firewall includes!" >&2; exit 1; }}; . "{hook}"')
        self.assertEqual(res_hook.returncode, 0, res_hook.stderr)

        upnp_cfg = os.path.join(self.sb.etc_config, "upnpd")
        with open(upnp_cfg, "w", encoding="utf-8") as f:
            f.write("config upnpd 'config'\n\toption enabled '0'\n")
        res_save = self.sb.run_control(
            "upnp-save", "1", "1", "1", "1", "1", "stun.cloudflare.com", "600", "5000", "500", "500"
        )
        self.assertEqual(res_save.returncode, 0, res_save.stderr)
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync"), "include")
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync.type"), "script")
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync.path"), "/usr/lib/ark/fw4-upnp-resync.sh")
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync.fw4_compatible"), "1")
        # F0-P1-01: fw4.uc:L3214 marca option reload como UNSUPPORTED em includes fw4
        self.assertIsNone(self.sb.uci_get("firewall.ark_upnp_resync.reload"))

    def test_14_fw4_resync_restores_ark_gaming_ports_after_flush(self):
        """Valida que fw4-upnp-resync.sh reaplica /tmp/ark_gaming_ports.nft quando fw4 reload esvazia a chain."""
        hook = os.path.join(REPO_DIR, "root", "usr", "lib", "ark", "fw4-upnp-resync.sh").replace("\\", "/")
        tmp_dir = os.path.join(self.sb.temp_dir, "tmp")
        os.makedirs(tmp_dir, exist_ok=True)
        nft_file = os.path.join(tmp_dir, "ark_gaming_ports.nft")
        state_file = os.path.join(tmp_dir, "ark_sqm_gaming_ports.state")
        with open(nft_file, "w", encoding="utf-8") as f:
            f.write("table inet fw4 {\n\tchain ark_gaming_ports {\n\t\tmeta length <= 512 ip dscp set cs4 ct mark set 0x000000a0\n\t}\n}\n")
        with open(state_file, "w", encoding="utf-8") as f:
            f.write("active\n")

        nft_log = os.path.join(tmp_dir, "nft_resync.log")
        mock_nft = os.path.join(self.sb.bin_dir, "nft")
        with open(mock_nft, "w", encoding="utf-8") as f:
            f.write(
                "#!/bin/sh\n"
                f'printf "%s\\n" "$*" >> "{nft_log}"\n'
                'if [ "$1" = "list" ] && [ "$2" = "table" ]; then exit 0; fi\n'
                'if [ "$1" = "list" ] && [ "$2" = "chain" ]; then\n'
                '  echo "table inet fw4 { chain ark_gaming_ports { } }"\n'
                '  exit 0\n'
                'fi\n'
                'exit 0\n'
            )
        os.chmod(mock_nft, 0o755)

        res = self.sb.run_sh(
            f'config() {{ echo "You cannot use UCI in firewall includes!" >&2; exit 1; }}; . "{hook}"'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        with open(nft_log, encoding="utf-8") as f:
            log_txt = f.read()
        self.assertIn(f"-f {nft_file}", log_txt, f"fw4-upnp-resync.sh deveria reaplicar {nft_file}: {log_txt}")

    def test_15_einat_ebpf_hybrid_and_full_with_sfo_post_ifb(self):
        """Valida einat-ebpf gerenciado (Modo 1 Hibrido UDP + SFO TCP, Modo 2 Full + SFO ALL, rollback BTF)."""
        self.sb.uci_set("firewall.@defaults[0]=defaults")
        self.sb.uci_set("firewall.@zone[0]=zone")
        self.sb.uci_set("firewall.@zone[0].name=wan")
        self.sb.uci_set("firewall.@zone[0].masq=1")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.lan=interface")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.interface=pppoe-wan")
        self.sb.uci_set("sqm.wan1.download=800000")
        self.sb.uci_set("sqm.wan1.upload=690000")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("mwan3.wan2.enabled=0")

        # 1. Fail-closed: /usr/bin/einat present WITHOUT /sys/kernel/btf/vmlinux -> MUST reject!
        bin_einat = os.path.join(self.sb.temp_dir, "usr", "bin", "einat")
        os.makedirs(os.path.dirname(bin_einat), exist_ok=True)
        with open(bin_einat, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(bin_einat, 0o755)
        st_nobtf = json.loads(self.sb.run_control("nat-status").stdout)
        self.assertFalse(st_nobtf["kernel_btf"])
        self.assertTrue(st_nobtf["einat_bin"])
        self.assertFalse(st_nobtf["kernel_fullcone_supported"])
        res_nobtf = self.sb.run_control("nat-fullcone-set", "1")
        self.assertNotEqual(res_nobtf.returncode, 0)

        # 2. Enable kernel BTF + SFO post-IFB (ark3 kernel capabilities) + sysfs netdevs
        btf_dir = os.path.join(self.sb.temp_dir, "sys", "kernel", "btf")
        os.makedirs(btf_dir, exist_ok=True)
        with open(os.path.join(btf_dir, "vmlinux"), "wb") as f:
            f.write(b"BTF")
        for p in (
            ("sys", "module", "nf_flow_table", "parameters", "sqm_compat"),
            ("sys", "module", "ifb", "parameters", "nf_ingress"),
            ("sys", "module", "ifb", "parameters", "direct_xmit"),
        ):
            fp = os.path.join(self.sb.temp_dir, *p)
            os.makedirs(os.path.dirname(fp), exist_ok=True)
            with open(fp, "w", encoding="utf-8") as f:
                f.write("1\n")
        for dev in ("pppoe-wan", "br-lan"):
            os.makedirs(os.path.join(self.sb.temp_dir, "sys", "class", "net", dev), exist_ok=True)

        # 3. Mode 1 (Hybrid UDP-Only + SFO TCP+UDP bulk for HTTP/3 QUIC): must generate tcp_ranges=[] + UDP-only fw4 drop-in + TCP+UDP bulk ark_hybrid_ft!
        res_m1 = self.sb.run_control("nat-fullcone-set", "1")
        self.assertEqual(res_m1.returncode, 0, res_m1.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_enabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_mode"), "hybrid")

        toml_p = os.path.join(self.sb.temp_dir, "tmp", "ark-einat.toml")
        srcnat_p = os.path.join(self.sb.temp_dir, "usr", "share", "nftables.d", "chain-pre", "srcnat_wan", "10-ark-einat.nft")
        fwd_p = os.path.join(self.sb.temp_dir, "usr", "share", "nftables.d", "chain-pre", "forward_wan", "10-ark-einat.nft")
        ft_p = os.path.join(self.sb.temp_dir, "tmp", "ark-hybrid-offload.nft")
        for p in (toml_p, srcnat_p, fwd_p, ft_p):
            self.assertTrue(os.path.isfile(p), f"Arquivo esperado ausente: {p}")

        with open(toml_p, encoding="utf-8") as f:
            toml_m1 = f.read()
        self.assertIn("tcp_ranges = []", toml_m1)
        self.assertIn('udp_ranges = ["10000-65535"]', toml_m1)
        self.assertIn('if_name = "pppoe-wan"', toml_m1)

        with open(srcnat_p, encoding="utf-8") as f:
            src_m1 = f.read()
        self.assertIn("meta l4proto udp accept", src_m1)
        with open(fwd_p, encoding="utf-8") as f:
            fwd_m1 = f.read()
        self.assertIn("192.168.73.0/24", fwd_m1)
        self.assertIn("meta l4proto udp", fwd_m1)

        with open(ft_p, encoding="utf-8") as f:
            ft_m1 = f.read()
        self.assertIn("meta l4proto { tcp, udp } ct reply bytes", ft_m1)
        self.assertIn("ct original avgpkt > 700", ft_m1)

        st_m1 = json.loads(self.sb.run_control("nat-status").stdout)
        self.assertTrue(st_m1["kernel_fullcone_supported"])
        self.assertTrue(st_m1["kernel_fullcone_active"])
        self.assertEqual(st_m1["kernel_fullcone_engine"], "einat_ebpf")
        self.assertEqual(st_m1["einat_mode"], "hybrid")
        self.assertEqual(st_m1["fw4_fullcone_mode"], 1)
        self.assertTrue(st_m1["einat_sfo_coexist"])
        self.assertFalse(st_m1["offload_conflict"])

        # 4. Mode 2 (Full TCP+UDP + SFO ALL)
        res_m2 = self.sb.run_control("nat-fullcone-set", "2")
        self.assertEqual(res_m2.returncode, 0, res_m2.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_mode"), "full")
        with open(toml_p, encoding="utf-8") as f:
            toml_m2 = f.read()
        self.assertIn('tcp_ranges = ["10000-65535"]', toml_m2)
        with open(srcnat_p, encoding="utf-8") as f:
            self.assertIn("{ tcp, udp, icmp }", f.read())
        with open(ft_p, encoding="utf-8") as f:
            self.assertIn("meta l4proto { tcp, udp }", f.read())

        st_m2 = json.loads(self.sb.run_control("nat-status").stdout)
        self.assertEqual(st_m2["einat_mode"], "full")
        self.assertEqual(st_m2["fw4_fullcone_mode"], 2)

        # 5. Mode 0 (Disable): clean removal of drop-ins and TOML, restore full ark_hybrid_ft
        res_m0 = self.sb.run_control("nat-fullcone-set", "0")
        self.assertEqual(res_m0.returncode, 0, res_m0.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.nat.einat_enabled"), "0")
        self.assertFalse(os.path.exists(srcnat_p))
        self.assertFalse(os.path.exists(fwd_p))
        self.assertFalse(os.path.exists(toml_p))
        with open(ft_p, encoding="utf-8") as f:
            self.assertIn("meta l4proto { tcp, udp }", f.read())

    def test_16_einat_port_carving_dnat_and_max_4_ranges(self):
        """Valida recorte automatico de portas WAN (DNAT/WireGuard), DMZ intacto, srcnat preserve e teto MAX_PORT_RANGES=4."""
        einat_bin = os.path.join(self.sb.temp_dir, "usr", "bin", "einat")
        os.makedirs(os.path.dirname(einat_bin), exist_ok=True)
        with open(einat_bin, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(einat_bin, 0o755)
        btf_path = os.path.join(self.sb.temp_dir, "sys", "kernel", "btf", "vmlinux")
        os.makedirs(os.path.dirname(btf_path), exist_ok=True)
        with open(btf_path, "w", encoding="utf-8") as f:
            f.write("BTF")
        for dev in ("pppoe-wan", "br-lan"):
            os.makedirs(os.path.join(self.sb.temp_dir, "sys", "class", "net", dev), exist_ok=True)

        # Case A: Real router setup (qBittorrent DNAT 51413 tcp+udp + WireGuard WAN rule 51820 udp + DMZ without src_dport)
        self.sb.uci_set("firewall.qbittorrent=redirect")
        self.sb.uci_set("firewall.qbittorrent.src=wan")
        self.sb.uci_set("firewall.qbittorrent.dest=lan")
        self.sb.uci_set("firewall.qbittorrent.proto=tcp udp")
        self.sb.uci_set("firewall.qbittorrent.src_dport=51413")
        self.sb.uci_set("firewall.qbittorrent.dest_ip=192.168.73.90")
        self.sb.uci_set("firewall.qbittorrent.dest_port=51413")
        self.sb.uci_set("firewall.qbittorrent.target=DNAT")

        self.sb.uci_set("firewall.wg_in=rule")
        self.sb.uci_set("firewall.wg_in.src=wan")
        self.sb.uci_set("firewall.wg_in.proto=udp")
        self.sb.uci_set("firewall.wg_in.dest_port=51820")
        self.sb.uci_set("firewall.wg_in.target=ACCEPT")

        self.sb.uci_set("firewall.ark_dmz=redirect")
        self.sb.uci_set("firewall.ark_dmz.src=wan")
        self.sb.uci_set("firewall.ark_dmz.dest=lan")
        self.sb.uci_set("firewall.ark_dmz.proto=all")
        self.sb.uci_set("firewall.ark_dmz.dest_ip=192.168.73.99")
        self.sb.uci_set("firewall.ark_dmz.target=DNAT")

        res_a = self.sb.run_control("nat-fullcone-set", "1")
        self.assertEqual(res_a.returncode, 0, res_a.stderr)

        toml_p = os.path.join(self.sb.temp_dir, "tmp", "ark-einat.toml")
        srcnat_p = os.path.join(self.sb.temp_dir, "usr", "share", "nftables.d", "chain-pre", "srcnat_wan", "10-ark-einat.nft")
        with open(toml_p, encoding="utf-8") as f:
            toml_a = f.read()
        self.assertIn('udp_ranges = ["10000-51412", "51414-51819", "51821-65535"]', toml_a)
        self.assertIn("tcp_ranges = []", toml_a)

        with open(srcnat_p, encoding="utf-8") as f:
            src_a = f.read()
        self.assertIn("ip saddr 192.168.73.90 udp sport 51413 masquerade", src_a)
        self.assertLess(
            src_a.index("ip saddr 192.168.73.90 udp sport 51413 masquerade"),
            src_a.index("meta l4proto udp accept"),
        )

        # Case B: 6 high UDP port forwards -> MUST stay <= 4 ranges (einat.h MAX_PORT_RANGES=4) and exclude ALL 6 ports!
        extra_ports = [12000, 15000, 20000, 30000, 40000, 50000]
        for idx, pt in enumerate(extra_ports):
            sec = f"firewall.pf_extra_{idx}"
            self.sb.uci_set(f"{sec}=redirect")
            self.sb.uci_set(f"{sec}.src=wan")
            self.sb.uci_set(f"{sec}.dest=lan")
            self.sb.uci_set(f"{sec}.proto=udp")
            self.sb.uci_set(f"{sec}.src_dport={pt}")
            self.sb.uci_set(f"{sec}.dest_ip=192.168.73.{100 + idx}")
            self.sb.uci_set(f"{sec}.dest_port={pt}")
            self.sb.uci_set(f"{sec}.target=DNAT")

        res_b = self.sb.run_control("nat-fullcone-set", "1")
        self.assertEqual(res_b.returncode, 0, res_b.stderr)
        with open(toml_p, encoding="utf-8") as f:
            toml_b = f.read()
        import re
        m = re.search(r"udp_ranges = \[(.*?)\]", toml_b)
        self.assertIsNotNone(m, toml_b)
        ranges = [r.strip().strip('"') for r in m.group(1).split(",") if r.strip()]
        self.assertGreaterEqual(len(ranges), 1)
        self.assertLessEqual(len(ranges), 4, f"Excedeu MAX_PORT_RANGES=4: {ranges}")
        parsed = []
        for rng in ranges:
            a, b = [int(x) for x in rng.split("-")]
            self.assertLessEqual(a, b)
            parsed.append((a, b))
        for reserved in extra_ports + [51413, 51820]:
            for a, b in parsed:
                self.assertFalse(a <= reserved <= b, f"Porta reservada {reserved} vazou no range {a}-{b}")

        # Case C: Mode 2 (Full TCP+UDP) carves TCP 51413 from tcp_ranges too!
        res_c = self.sb.run_control("nat-fullcone-set", "2")
        self.assertEqual(res_c.returncode, 0, res_c.stderr)
        with open(toml_p, encoding="utf-8") as f:
            toml_c = f.read()
        self.assertIn('tcp_ranges = ["10000-51412", "51414-65535"]', toml_c)
        with open(srcnat_p, encoding="utf-8") as f:
            src_c = f.read()
        self.assertIn("ip saddr 192.168.73.90 tcp sport 51413 masquerade", src_c)

if __name__ == "__main__":
    unittest.main()


