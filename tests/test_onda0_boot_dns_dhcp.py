import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_harness import REPO_DIR, RouterSandbox

REPO = Path(REPO_DIR)


class TestOnda0BootDnsDhcp(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_init_scripts_not_killed_by_use_procd_and_safe_shutdown_uses_shutdown_hook(self):
        """L5B-P0-102 & L5B-P0-103: USE_PROCD=0 e nao-vazio em rc.common [ -n "$USE_PROCD" ] e mata start/stop."""
        for name in ("ark-clock-preserver", "ark-safe-shutdown"):
            path = REPO / "root/etc/init.d" / name
            txt = path.read_text(encoding="utf-8")
            self.assertNotRegex(
                txt,
                r"^\s*USE_PROCD=0\b",
                f"{name} ainda define USE_PROCD=0 (rc.common testa [ -n \"$USE_PROCD\" ])",
            )
            # Simula o check real de /etc/rc.common:L121
            r = subprocess.run(
                [
                    "sh",
                    "-c",
                    'USE_PROCD=""; eval "$(grep -E "^(START|STOP|USE_PROCD)=" "$1")"; '
                    '[ -n "$USE_PROCD" ] && echo PROCD_OVERRIDE || echo LEGACY_OK',
                    "_",
                    str(path),
                ],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(r.stdout.strip(), "LEGACY_OK", f"{name} caiu em PROCD_OVERRIDE")

        sd_txt = (REPO / "root/etc/init.d/ark-safe-shutdown").read_text(encoding="utf-8")
        self.assertIn("STOP=05", sd_txt)
        self.assertRegex(sd_txt, r"(?m)^shutdown\(\)\s*\{")
        # stop() nao deve chamar ark_safe_storage_reboot (evita desmontar USB no prerm/stop)
        stop_match = re.search(r"(?ms)^stop\(\)\s*\{(.*?)^\}", sd_txt)
        if stop_match:
            self.assertNotIn("ark_safe_storage_reboot", stop_match.group(1))
        shutdown_match = re.search(r"(?ms)^shutdown\(\)\s*\{(.*?)^\}", sd_txt)
        self.assertIsNotNone(shutdown_match)
        self.assertIn("ark_safe_storage_reboot", shutdown_match.group(1))

    def test_02_dhcp_fingerprint_sourced_never_exits_and_blocks_path_traversal(self):
        """L1-P0-101, L1-P0-102, L5A-P0-306: source em dhcp-script.sh nunca pode executar exit; MAC traversal bloqueado."""
        fp_script = REPO / "root/usr/lib/ark/dhcp_fingerprint.sh"
        with tempfile.TemporaryDirectory(prefix="ark_fp_test_") as td:
            victim = Path(td) / "victim_file"
            victim.write_text("KEEP_ME\n", encoding="utf-8")
            fp_dir = Path(td) / "fp"
            fp_dir.mkdir()

            # 1) Testa source com add, del, MAC vazio e MAC path traversal
            cases = [
                ("add", "aa:bb:cc:dd:ee:ff", "192.168.73.50", "laptop"),
                ("del", "aa:bb:cc:dd:ee:ff", "192.168.73.50", "laptop"),
                ("add", "", "192.168.73.51", "empty"),
                ("del", "../victim_file", "192.168.73.52", "evil"),
                ("add", "../victim_file", "192.168.73.52", "evil"),
            ]
            for action, mac, ip, host in cases:
                cmd = (
                    f'ARK_FP_DIR="{fp_dir}"\n'
                    f'set -- "{action}" "{mac}" "{ip}" "{host}"\n'
                    f'. "{fp_script}"\n'
                    'echo "AFTER_SOURCE_OK"\n'
                )
                r = subprocess.run(["sh", "-c", cmd], capture_output=True, text=True, check=False)
                self.assertEqual(r.returncode, 0, f"case={action}/{mac} stderr={r.stderr}")
                self.assertIn(
                    "AFTER_SOURCE_OK",
                    r.stdout,
                    f"dhcp_fingerprint.sh encerrou o shell pai em case={action}/{mac}",
                )

            self.assertEqual(
                victim.read_text(encoding="utf-8"),
                "KEEP_ME\n",
                "Path traversal sobrescreveu ou apagou arquivo fora de fp_dir!",
            )

            # 2) Testa escrita valida preservando arquivo de fingerprint
            cmd_add = (
                f'ARK_FP_DIR="{fp_dir}" DNSMASQ_VENDOR_CLASS="MSFT 5.0"\n'
                f'set -- "add" "11:22:33:44:55:66" "192.168.73.60" "pc-teste"\n'
                f'. "{fp_script}"\n'
                'echo "AFTER_ADD_OK"\n'
            )
            r_add = subprocess.run(["sh", "-c", cmd_add], capture_output=True, text=True, check=False)
            self.assertIn("AFTER_ADD_OK", r_add.stdout)
            fp_file = fp_dir / "11:22:33:44:55:66"
            self.assertTrue(fp_file.is_file(), "Fingerprint valido nao foi gravado")
            self.assertIn("vendor_class=MSFT 5.0", fp_file.read_text(encoding="utf-8"))

        # 3) setup_dhcp_fingerprint_hook preserva saved_dhcpscript (L5A-P0-306)
        self.sb.uci_set("dhcp.@dnsmasq[0].dhcpscript=/usr/bin/custom-hook.sh")
        r_hook = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/devices.sh"\n'
            'setup_dhcp_fingerprint_hook\n'
        )
        self.assertEqual(r_hook.returncode, 0, r_hook.stderr)
        self.assertEqual(
            self.sb.uci_get("equipe_dashboard.main.saved_dhcpscript"),
            "/usr/bin/custom-hook.sh",
        )

    def test_03_dns_turbo_save_never_leaves_dnsmasq_without_upstream_under_blockers(self):
        """L5B-P0-101: dns_turbo_save nunca pode setar noresolv=1 com server vazio para Adblock/Cloud/Pi-hole."""
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_doh_enabled=0")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")

        # Caso A: Adblock local (usa blocklist no dnsmasq, precisa dos upstreams valid_servers)
        for blocker in ("Adblock", "Adblock Fast"):
            self.sb.uci_set("dhcp.@dnsmasq[0].server=9.9.9.9")
            r = self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/system.sh"\n'
                f'detect_dns_blocker() {{ echo "{blocker}"; }}\n'
                'dns_turbo_save 1 1.1.1.1 8.8.8.8 "" "" 0 10000\n'
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            servers = (self.sb.uci_get("dhcp.@dnsmasq[0].server") or "").strip()
            self.assertTrue(servers, f"Apagao DNS: server vazio com noresolv=1 sob {blocker}")
            self.assertIn("1.1.1.1", servers)

        # Caso B: Bloqueador em Nuvem / Pi-hole (deve preservar servidores do bloqueador)
        for blocker, existing_srv in (("Bloqueador em Nuvem", "94.140.14.14"), ("Pi-hole", "192.168.73.200")):
            self.sb.uci_set(f"dhcp.@dnsmasq[0].server={existing_srv}")
            r = self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/system.sh"\n'
                f'detect_dns_blocker() {{ echo "{blocker}"; }}\n'
                'dns_turbo_save 1 1.1.1.1 8.8.8.8 "" "" 0 10000\n'
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            servers = (self.sb.uci_get("dhcp.@dnsmasq[0].server") or "").strip()
            self.assertIn(existing_srv, servers, f"{blocker} perdeu upstream {existing_srv}")

    def test_04_makefile_prerm_skips_disable_on_opkg_default_prerm_upgrade(self):
        """L7-P0-01: default_prerm $0 $@ envia $1=$0 e $2=upgrade; prerm nao pode parar/desabilitar servicos."""
        mk = (REPO / "Makefile").read_text(encoding="utf-8")
        m = re.search(r"define ArkCommonPrerm\n(.*?)endef", mk, re.S)
        self.assertIsNotNone(m)
        # Unescape Make $$ -> $
        prerm_body = m.group(1).replace("$$", "$")
        with tempfile.TemporaryDirectory(prefix="ark_prerm_") as td:
            marker = Path(td) / "UCI_CALLED"
            fake_bin = Path(td) / "bin"
            fake_bin.mkdir()
            uci_spy = fake_bin / "uci"
            uci_spy.write_text(f"#!/bin/sh\ntouch '{marker}'\nexit 0\n", encoding="utf-8")
            uci_spy.chmod(0o755)
            prerm_sh = Path(td) / "prerm.sh"
            prerm_sh.write_text(prerm_body, encoding="utf-8")
            prerm_sh.chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
            env.pop("IPKG_INSTROOT", None)

            # Simula OpenWrt default_prerm $0 $@ -> $1=script_path, $2=upgrade
            r = subprocess.run(
                ["sh", str(prerm_sh), "/usr/lib/opkg/info/luci-app-ark-router.prerm", "upgrade"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertFalse(
                marker.exists(),
                "ArkCommonPrerm rodou remocao/uci durante opkg upgrade ($2=upgrade)!",
            )

    def test_05_build_ipk_mac_scripts_respect_ipkg_instroot_and_upgrade(self):
        """L7-P0-05: POSTINST/PRERM/POSTRM em build-ipk-mac.py devem sair cedo sob IPKG_INSTROOT."""
        txt = (REPO / "scripts/build-ipk-mac.py").read_text(encoding="utf-8")
        for var_name in ("POSTINST_SCRIPT", "PRERM_SCRIPT", "POSTRM_SCRIPT"):
            m = re.search(rf'{var_name}\s*=\s*"""(.*?)"""', txt, re.S)
            self.assertIsNotNone(m, f"{var_name} nao encontrado em build-ipk-mac.py")
            body = m.group(1)
            self.assertIn("IPKG_INSTROOT", body, f"{var_name} sem guarda IPKG_INSTROOT")
            with tempfile.TemporaryDirectory(prefix="ark_ipk_") as td:
                marker = Path(td) / "TOUCHED"
                fake_bin = Path(td) / "bin"
                fake_bin.mkdir()
                for tool in ("chmod", "uci", "rm", "chown"):
                    s = fake_bin / tool
                    s.write_text(f"#!/bin/sh\ntouch '{marker}'\nexit 0\n", encoding="utf-8")
                    s.chmod(0o755)
                sc = Path(td) / f"{var_name}.sh"
                sc.write_text(body, encoding="utf-8")
                env = os.environ.copy()
                env["PATH"] = f"{fake_bin}:{env.get('PATH', '')}"
                env["IPKG_INSTROOT"] = str(Path(td) / "instroot")
                r = subprocess.run(["sh", str(sc)], env=env, capture_output=True, text=True, check=False)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertFalse(marker.exists(), f"{var_name} mutou o host mesmo com IPKG_INSTROOT!")


if __name__ == "__main__":
    unittest.main()
