import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_harness import REPO_DIR, RouterSandbox

REPO = Path(REPO_DIR)


class TestOnda0SecretsAclsCgis(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_ez_backup_umask_0600_and_redacts_wizard_passwords(self):
        """L1-P0-204, L5A-P0-207: ez_backup cria tarball 0600 sem vazar admin_password/wan*_password; guest nao cai em @wifi-iface[1].key."""
        self.sb.run_sh(r"""
uci set equipe_dashboard.setup=setup
uci set equipe_dashboard.setup.admin_password='SuperSecretAdmin123'
uci set equipe_dashboard.setup.wan1_password='PPPoESecret1'
uci commit equipe_dashboard
""")
        r = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
ez_backup
""")
        self.assertEqual(r.returncode, 0, r.stderr)
        bak_path = Path(r.stdout.strip())
        self.assertTrue(bak_path.is_file(), f"Backup nao criado: {bak_path}")
        mode_bits = stat.S_IMODE(bak_path.stat().st_mode)
        self.assertEqual(mode_bits, 0o600, f"Backup criado com permissao {oct(mode_bits)} em vez de 0600")
        # Extract and check passwords were redacted from backup copy
        with tempfile.TemporaryDirectory() as td:
            subprocess.run(["tar", "-xzf", str(bak_path), "-C", td], check=True)
            eq_bak = Path(td) / "etc/config/equipe_dashboard"
            if eq_bak.exists():
                txt = eq_bak.read_text(encoding="utf-8")
                self.assertNotIn("SuperSecretAdmin123", txt)
                self.assertNotIn("PPPoESecret1", txt)

        # ezsetup.sh must not fallback guest_key to @wifi-iface[1].key (main 5GHz password!)
        ez_txt = (REPO / "root/usr/lib/ark/modules/ezsetup.sh").read_text(encoding="utf-8")
        self.assertNotIn("guest_radio0.key || uci -q get wireless.@wifi-iface[1].key", ez_txt)

    def test_02_sync_adguard_ipv6_keeps_0600_and_cleans_bak(self):
        """L1-P0-303: sync_adguard_ipv6 preserva chmod 600 e remove .bak_ipv6."""
        agh_dir = self.root / "etc/adguardhome"
        agh_dir.mkdir(parents=True, exist_ok=True)
        yaml = agh_dir / "adguardhome.yaml"
        yaml.write_text("dns:\n  aaaa_disabled: true\n  bootstrap_dns:\n    - 1.1.1.1\n", encoding="utf-8")
        os.chmod(yaml, 0o600)
        r = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
sync_adguard_ipv6 1
""")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("aaaa_disabled: false", yaml.read_text(encoding="utf-8"))
        self.assertEqual(stat.S_IMODE(yaml.stat().st_mode), 0o600)
        self.assertFalse((agh_dir / "adguardhome.yaml.bak_ipv6").exists(), ".bak_ipv6 nao foi removido")

    def test_02b_adguard_check_config_reapplies_chown_and_0600_on_success(self):
        """AdGuard Home 1.0.1 --check-config reescreve adguardhome.yaml como root:root ao migrar schema; chown/chmod 600 devem rodar APOS --check-config."""
        common_txt = (REPO / "root/usr/lib/ark/common.sh").read_text(encoding="utf-8")
        m_sync = common_txt.find("sync_adguard_ipv6()")
        self.assertGreater(m_sync, 0)
        m_sync_end = common_txt.find("\n}\n", m_sync)
        sync_blk = common_txt[m_sync:m_sync_end]
        chk_pos = sync_blk.find('--check-config')
        reload_pos = sync_blk.find('/etc/init.d/adguardhome reload')
        self.assertGreater(chk_pos, 0)
        self.assertGreater(reload_pos, chk_pos)
        between = sync_blk[chk_pos:reload_pos]
        self.assertIn("chown -R adguardhome:adguardhome", between, "sync_adguard_ipv6 precisa restaurar chown apos --check-config antes do reload!")
        self.assertIn("chmod 600", between, "sync_adguard_ipv6 precisa restaurar chmod 600 apos --check-config antes do reload!")

        ad_txt = (REPO / "root/usr/lib/ark/modules/adblock.sh").read_text(encoding="utf-8")
        m_cfg = ad_txt.find("adblock_configure()")
        self.assertGreater(m_cfg, 0)
        m_cfg_end = ad_txt.find("\n}\n", m_cfg)
        cfg_blk = ad_txt[m_cfg:m_cfg_end]
        chk_pos2 = cfg_blk.find('--check-config')
        sync_call_pos = cfg_blk.find('sync_adguard_ipv6', chk_pos2)
        self.assertGreater(chk_pos2, 0)
        self.assertGreater(sync_call_pos, chk_pos2)
        after_if = cfg_blk[cfg_blk.find("fi\n\t\t\tfi", chk_pos2):sync_call_pos]
        self.assertIn("chown -R adguardhome:adguardhome", after_if, "adblock_configure precisa restaurar chown apos --check-config tambem no caminho de sucesso!")

    def test_03_adblock_pass_0600_file_and_no_argv_password(self):
        """L5A-P0-01: adblock.sh nunca passa --password= na linha de comando e migra senha para /etc/ark/adguard.pass (0600)."""
        ad_txt = (REPO / "root/usr/lib/ark/modules/adblock.sh").read_text(encoding="utf-8")
        self.assertNotIn('"--password=$stored_pass"', ad_txt)
        # Test transparent migration from legacy UCI equipe_perf.settings.adguard_pass
        self.sb.run_sh(r"""
uci set equipe_perf.settings=performance
uci set equipe_perf.settings.adguard_pass='LegacyAghPass99'
uci commit equipe_perf
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/adblock.sh"
p="$(_adblock_read_pass)"
printf '%s' "$p"
""")
        pass_file = self.root / "etc/ark/adguard.pass"
        self.assertTrue(pass_file.is_file(), "adguard.pass nao foi criado na migracao")
        self.assertEqual(stat.S_IMODE(pass_file.stat().st_mode), 0o600)
        self.assertEqual(pass_file.read_text(encoding="utf-8").strip(), "LegacyAghPass99")
        self.assertFalse(self.sb.uci_get("equipe_perf.settings.adguard_pass"))

    def test_04_vpn_wg_dump_no_predictable_tmp_or_psk_leak(self):
        """L5A-P0-14: wireguard_status_json usa mktemp 0600 e nao grava PSK no /tmp."""
        vpn_txt = (REPO / "root/usr/lib/ark/modules/vpn.sh").read_text(encoding="utf-8")
        self.assertNotIn('dump_file="/tmp/ark-wg0-dump.$$"', vpn_txt)
        self.assertNotIn('wg show wg0 dump 2>/dev/null | tail -n +2 > "$dump_file"', vpn_txt)

    def test_05_starlink_secrets_redacted_and_preserved_on_empty_save(self):
        """L5A-P0-206, L5B-P0-308: features e starlink-telemetry-config-get nao vazam resend_api_key/smtp_pass em texto claro."""
        self.sb.run_sh(r"""
uci set starlink_telemetry.global=starlink_telemetry
uci set starlink_telemetry.email=email
uci set starlink_telemetry.email.resend_api_key='re_live_SUPERSECRET_123'
uci set starlink_telemetry.email.smtp_pass='SmtpAppPass_XYZ'
uci commit starlink_telemetry
""")
        # 1. starlink-telemetry-config-get must NOT contain secrets in plaintext
        r_get = self.sb.run_control("starlink-telemetry-config-get")
        self.assertEqual(r_get.returncode, 0, r_get.stderr)
        self.assertNotIn("re_live_SUPERSECRET_123", r_get.stdout)
        self.assertNotIn("SmtpAppPass_XYZ", r_get.stdout)
        cfg = json.loads(r_get.stdout)
        self.assertTrue(cfg.get("resend_api_key_configured"))
        self.assertTrue(cfg.get("smtp_pass_configured"))

        # 2. features payload and /tmp/ark-features.cache must NOT leak secrets, and cache must be 0600
        r_feat = self.sb.run_control("features", "force")
        self.assertEqual(r_feat.returncode, 0, r_feat.stderr)
        self.assertNotIn("re_live_SUPERSECRET_123", r_feat.stdout)
        self.assertNotIn("SmtpAppPass_XYZ", r_feat.stdout)
        feat_data = json.loads(r_feat.stdout)
        sl_tel = feat_data["features"]["starlink_telemetry"]
        self.assertTrue(sl_tel.get("resend_api_key_configured"))
        self.assertTrue(sl_tel.get("smtp_pass_configured"))
        cache = self.root / "tmp/ark-features.cache"
        self.assertTrue(cache.is_file())
        self.assertEqual(stat.S_IMODE(cache.stat().st_mode), 0o600)

        # 3. Saving with empty resend_api_key/smtp_pass preserves existing UCI secrets
        r_set = self.sb.run_control("starlink-telemetry-config-set", "resend_api_key=", "smtp_pass=", "email_interval=12")
        self.assertEqual(r_set.returncode, 0, r_set.stderr)
        self.assertEqual(self.sb.uci_get("starlink_telemetry.email.resend_api_key"), "re_live_SUPERSECRET_123")
        self.assertEqual(self.sb.uci_get("starlink_telemetry.email.smtp_pass"), "SmtpAppPass_XYZ")

    def test_06_ksmbd_user_action_no_argv_pass_and_literal_delete(self):
        """L5B-P0-206: ksmbd-user-action sem -p em argv, sem || true silencioso e delete literal (ponto nao vira regex)."""
        st_txt = (REPO / "root/usr/lib/ark/modules/storage_wol.sh").read_text(encoding="utf-8")
        self.assertNotIn('ksmbd.adduser -a "$uname" -p "$upass"', st_txt)
        self.assertNotIn('grep -v "^${uname}:"', st_txt)

        # Verify deleting user 'a.b' does NOT delete 'axb' in ksmbdpwd.db
        kdir = self.root / "etc/ksmbd"
        kdir.mkdir(parents=True, exist_ok=True)
        db = kdir / "ksmbdpwd.db"
        db.write_text("axb:configured\na.b:configured\n", encoding="utf-8")
        r = self.sb.run_control("ksmbd-user-action", "delete", "a.b")
        self.assertEqual(r.returncode, 0, r.stderr)
        remaining = db.read_text(encoding="utf-8")
        self.assertIn("axb:configured", remaining, "grep regex com ponto apagou usuario axb!")
        self.assertNotIn("a.b:configured", remaining)

    def test_07_speedify_firewall_drop_reject_and_no_plaintext_email(self):
        """L5B-P0-212, L5B-P0-215: zona speedify input=REJECT/forward=DROP, sem speedify->lan, e speedify_user_json sem email em texto claro."""
        sp_txt = (REPO / "root/usr/lib/ark/modules/speedify.sh").read_text(encoding="utf-8")
        self.assertNotIn("set firewall.@zone[-1].input=ACCEPT", sp_txt)
        self.assertNotIn("set firewall.@zone[-1].forward=ACCEPT", sp_txt)
        self.assertNotIn("set firewall.@forwarding[-1].src=speedify", sp_txt)
        self.assertNotIn('"email":"%s"', sp_txt)
        self.assertIn("chmod 700", sp_txt)

    def test_08_starlink_fwmark_no_mwan3_collision_no_guest_bridge_and_fw3_parity(self):
        """L5B-P0-309: starlink.sh sem br-*, sem colisao com mascara 0x3F00 do mwan3, sem br-lan.route_localnet=1 e com ramo fw3."""
        sl_txt = (REPO / "root/usr/lib/ark/modules/starlink.sh").read_text(encoding="utf-8")
        self.assertNotIn('br-*', sl_txt, "br-* expoe gRPC Starlink na rede br-guest")
        self.assertIn('br-lan', sl_txt)
        self.assertNotIn("net.ipv4.conf.br-lan.route_localnet=1", sl_txt)
        self.assertIn("0x0040", sl_txt)
        self.assertIn("elif is_fw3; then", sl_txt)

    def test_09_cgis_block_ipv6_bypass_and_nginx_has_mesh_export(self):
        """L5B-P0-305, L5B-P0-307: CGIs nao aceitam fe80/fd cegamente nem IPv6 em ipnum(); nginx protege ark-mesh-export."""
        mesh_cgi = REPO / "root/www/cgi-bin/ark-mesh-export"
        sl_cgi = REPO / "root/www/cgi-bin/ark-starlink-telemetry"
        nginx_loc = (REPO / "root/etc/nginx/conf.d/ark-starlink.locations").read_text(encoding="utf-8")
        self.assertIn("location = /cgi-bin/ark-mesh-export", nginx_loc)

        # Simulate fe80::dead from unknown/guest dev in ark-mesh-export -> MUST be 403
        with tempfile.TemporaryDirectory(prefix="ark_cgi_0d_") as td:
            mbin = Path(td) / "bin"
            mbin.mkdir()
            (mbin / "ip").write_text("#!/bin/sh\nprintf 'fe80::dead dev br-guest src fe80::1\\n'\n", encoding="utf-8")
            (mbin / "ip").chmod(0o755)
            (mbin / "uci").write_text(
                "#!/bin/sh\n"
                "[ \"$1\" = \"-q\" ] && shift\n"
                "case \"$1:$2\" in\n"
                "  get:equipe_dashboard.starlink.public_view) echo 1 ;;\n"
                "  get:network.lan.ipaddr) echo 192.168.73.1 ;;\n"
                "  get:network.lan.netmask) echo 255.255.255.0 ;;\n"
                "  *) exit 1 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            (mbin / "uci").chmod(0o755)
            for tool in ("ubus", "jsonfilter"):
                (mbin / tool).write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
                (mbin / tool).chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{mbin}:{env.get('PATH', '')}"
            env["REQUEST_METHOD"] = "GET"

            # 1. ark-mesh-export with unscoped fe80 even if ip -6 route get returns br-lan -> 403 (FIB ambiguity)
            (mbin / "ip").write_text("#!/bin/sh\nprintf 'fe80::dead dev br-lan src fe80::1\\n'\n", encoding="utf-8")
            env["REMOTE_ADDR"] = "fe80::dead"
            env["QUERY_STRING"] = "action=leases"
            r1 = subprocess.run(["sh", str(mesh_cgi)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("403 Forbidden", r1.stdout, f"ark-mesh-export aceitou fe80::dead sem escopo de zona: {r1.stdout}")

            # 1b. ark-mesh-export with scoped fe80::dead%br-guest -> 403
            env["REMOTE_ADDR"] = "fe80::dead%br-guest"
            r1b = subprocess.run(["sh", str(mesh_cgi)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("403 Forbidden", r1b.stdout, f"ark-mesh-export aceitou fe80::dead%br-guest: {r1b.stdout}")

            # 2. ark-mesh-export with fe80 and empty route output -> 403 (no blind fallback!)
            env["REMOTE_ADDR"] = "fe80::dead"
            (mbin / "ip").write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            r2 = subprocess.run(["sh", str(mesh_cgi)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("403 Forbidden", r2.stdout, f"ark-mesh-export aceitou fe80::dead sem rota: {r2.stdout}")

            # 3. ark-starlink-telemetry with unscoped fe80 even if FIB returns br-lan -> 403
            (mbin / "ip").write_text("#!/bin/sh\nprintf 'fe80::dead dev br-lan src fe80::1\\n'\n", encoding="utf-8")
            env["QUERY_STRING"] = "action=list"
            r3 = subprocess.run(["sh", str(sl_cgi)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("403 Forbidden", r3.stdout, f"ark-starlink-telemetry aceitou fe80::dead sem escopo: {r3.stdout}")

            # 4. ark-starlink-telemetry with br-guest IPv4 -> 403
            (mbin / "ip").write_text("#!/bin/sh\nprintf '192.168.74.5 dev br-guest src 192.168.74.1\\n'\n", encoding="utf-8")
            env["REMOTE_ADDR"] = "192.168.74.5"
            r4 = subprocess.run(["sh", str(sl_cgi)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("403 Forbidden", r4.stdout, f"ark-starlink-telemetry aceitou br-guest: {r4.stdout}")

    def test_10_rpcd_acls_ark_theme_led_and_cgi_io(self):
        """L6A-P0-02, L6A-P0-03: ark-theme.json usa /usr/libexec/ark-theme-led + ubus file exec; dashboard ACL inclui cgi-io exec."""
        theme_acl = json.loads((REPO / "root/usr/share/rpcd/acl.d/ark-theme.json").read_text(encoding="utf-8"))
        write_files = theme_acl["luci-access"]["write"]["file"]
        self.assertNotIn("/usr/sbin/equipe-dashboard-control", write_files)
        self.assertIn("/usr/libexec/ark-theme-led", write_files)
        self.assertIn("exec", theme_acl["luci-access"]["read"].get("ubus", {}).get("file", []))
        self.assertIn("exec", theme_acl["luci-access"]["write"].get("ubus", {}).get("file", []))

        led_wrapper = REPO / "root/usr/libexec/ark-theme-led"
        self.assertTrue(led_wrapper.is_file(), "root/usr/libexec/ark-theme-led ausente")
        for bad in ("reboot-prepare", "ez-setup-apply", "set-led-preset;id", ""):
            p = subprocess.run(["sh", str(led_wrapper), bad], capture_output=True, text=True, timeout=5)
            self.assertNotEqual(p.returncode, 0, f"ark-theme-led deveria rejeitar '{bad}'")

        dash_acl = json.loads((REPO / "root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json").read_text(encoding="utf-8"))
        self.assertIn("exec", dash_acl["luci-app-equipe-dashboard"]["read"]["ubus"].get("cgi-io", []))
        # Preserve AL-ARK-023 realpath ACL entries
        read_files = dash_acl["luci-app-equipe-dashboard"]["read"]["file"]
        self.assertIn("/proc/*/net/dev", read_files)
        self.assertIn("/proc/*/net/arp", read_files)


if __name__ == "__main__":
    unittest.main()
