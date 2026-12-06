import os
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_harness import REPO_DIR, RouterSandbox

REPO = Path(REPO_DIR)


class TestOnda0TlsRceMocks(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_http_download_strict_enforces_https_proto_and_atomic_write(self):
        """L1-P0-308: ark_http_download_strict exige https://, bloqueia URL com '-', passa --proto =https e usa mv atomico."""
        with tempfile.TemporaryDirectory(prefix="ark_tls_strict_") as td:
            td_p = Path(td)
            certs = td_p / "etc/ssl/certs"
            certs.mkdir(parents=True)
            (certs / "ca-certificates.crt").write_text("-----BEGIN CERTIFICATE-----\nOK\n-----END CERTIFICATE-----\n", encoding="utf-8")
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            log_file = td_p / "curl.log"
            curl_spy = mock_bin / "curl"
            curl_spy.write_text(
                "#!/bin/sh\n"
                f"printf '%s\\n' \"$*\" >> '{log_file}'\n"
                'out=""\n'
                'while [ $# -gt 0 ]; do\n'
                '  if [ "$1" = "-o" ]; then out="$2"; shift 2; continue; fi\n'
                '  shift\n'
                'done\n'
                '[ -n "$out" ] && printf "PAYLOAD_OK\\n" > "$out"\n'
                "exit 0\n",
                encoding="utf-8",
            )
            curl_spy.chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{mock_bin}:/usr/bin:/bin"
            env["ARK_ROOT"] = str(td_p)
            env["ARK_TLS_CLOCK_EPOCH"] = "1760000000"
            dest = td_p / "out.apk"
            common_sh = REPO / "root/usr/lib/ark/common.sh"

            # 1) Rejeita http://
            r_http = subprocess.run(
                ["sh", "-c", f'. "{common_sh}"; ark_http_download_strict "http://evil.example/a.apk" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_http.returncode, 0, "ark_http_download_strict aceitou http://!")
            self.assertFalse(log_file.exists(), "curl nao deve sequer ser chamado para http://")

            # 2) Rejeita URL iniciando com '-'
            r_dash = subprocess.run(
                ["sh", "-c", f'. "{common_sh}"; ark_http_download_strict "-K/etc/passwd" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_dash.returncode, 0, "ark_http_download_strict aceitou URL iniciando com '-'!")

            # 3) Aceita https:// usando --proto =https --proto-redir =https e '--' e escrita via tmp != dest
            r_ok = subprocess.run(
                ["sh", "-c", f'. "{common_sh}"; ark_http_download_strict "https://github.com/org/repo/a.apk" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
            self.assertTrue(dest.is_file())
            curl_args = log_file.read_text(encoding="utf-8")
            self.assertIn("--proto =https", curl_args)
            self.assertIn("--proto-redir =https", curl_args)
            self.assertIn(" -- https://github.com/org/repo/a.apk", curl_args)
            # Nao gravar diretamente em dest (deve usar temp file + mv)
            self.assertNotIn(f"-o {dest} ", curl_args)

    def test_02_executables_and_mailer_forbid_insecure_tls_downgrade(self):
        """L1-P0-307, L5A-P0-217, L5A-P0-302, L5B-P0-211, L5B-P0-306: zero downgrade TLS em pacotes e credenciais."""
        speedify_txt = (REPO / "root/usr/lib/ark/modules/speedify.sh").read_text(encoding="utf-8")
        self.assertNotIn("ark_wget_tls", speedify_txt, "speedify.sh ainda usa ark_wget_tls para baixar executaveis")
        self.assertIn("ark_http_download_strict", speedify_txt)

        devices_txt = (REPO / "root/usr/lib/ark/modules/devices.sh").read_text(encoding="utf-8")
        prep_start = devices_txt.index("prepare_speedtest()")
        prep_end = devices_txt.index("\n}\n", prep_start)
        prep_body = devices_txt[prep_start:prep_end]
        self.assertNotIn("ark_wget_tls", prep_body, "prepare_speedtest ainda usa ark_wget_tls")
        self.assertNotIn("https?:\\/\\/", prep_body, "prepare_speedtest ainda aceita repo http://")
        self.assertIn("ark_http_download_strict", prep_body)

        mailer_txt = (REPO / "root/usr/sbin/starlink-telemetry-mailer").read_text(encoding="utf-8")
        self.assertNotIn("--no-check-certificate", mailer_txt, "mailer ainda faz downgrade --no-check-certificate enviando Bearer")
        self.assertNotIn("tls_certcheck off", mailer_txt, "mailer ainda usa tls_certcheck off enviando smtp_pass")

        ez_txt = (REPO / "root/usr/lib/ark/modules/ezsetup.sh").read_text(encoding="utf-8")
        self.assertNotIn("http://archive.openwrt.org/releases/19.07.10", ez_txt, "ezsetup ainda tem HTTP 19.07.10 ARM hardcoded")
        http_get_start = ez_txt.index("ark_http_get()")
        http_get_end = ez_txt.index("ark_latest_release()", http_get_start)
        http_block = ez_txt[http_get_start:http_get_end]
        self.assertNotIn("ark_curl_tls", http_block, "ark_http_get/download ainda fazem downgrade TLS via ark_curl_tls")
        self.assertNotIn("ark_wget_tls", http_block, "ark_http_get/download ainda fazem downgrade TLS via ark_wget_tls")
        self.assertNotIn("ark_uclient_tls", http_block, "ark_http_get/download ainda fazem downgrade TLS via ark_uclient_tls")

    def test_03_self_update_sha256_is_fail_closed(self):
        """L5A-P0-202: self-update-start deve abortar se sha256sums falhar download ou omitir o asset."""
        ez_txt = (REPO / "root/usr/lib/ark/modules/ezsetup.sh").read_text(encoding="utf-8")
        idx = ez_txt.index("sha256sums-v$clean_latest.txt")
        window = ez_txt[idx - 100:idx + 1200]
        self.assertIn("BLOQUEIO DE SEGURANCA", window)
        # Fail-closed: deve abortar no else quando sha256sums falhar ou asset nao estiver listado
        self.assertIn("sha256sums", window)
        self.assertRegex(window, r"else\s*\n[^\n]*BLOQUEIO|return 6|exit 6", "SHA-256 precisa falhar fechado no else")
        self.assertIn("exp_sha", window)
        # Conta quantos exit 6 existem na janela de verificacao SHA-256 (divergente + ausente + falha download >= 2)
        self.assertGreaterEqual(window.count("exit 6"), 2, "SHA-256 ainda e fail-open quando download ou entrada falta")

    def test_04_install_package_file_blocks_zip_slip_and_symlinks(self):
        """L5A-P0-203: contingencia de ark_install_package_file deve rejeitar Zip Slip e symlinks maliciosos."""
        with tempfile.TemporaryDirectory(prefix="ark_zipslip_") as td:
            td_p = Path(td)
            pkg_tar = td_p / "evil.ipk"
            # Cria tarball com path traversal ../escaped.txt
            with tarfile.open(pkg_tar, "w:gz") as tf:
                payload_f = td_p / "p.txt"
                payload_f.write_text("PWNED\n", encoding="utf-8")
                tf.add(payload_f, arcname="../escaped.txt")

            # Forca opkg a falhar para cair na contingencia
            opkg_spy = Path(self.sb.bin_dir) / "opkg"
            opkg_spy.write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
            opkg_spy.chmod(0o755)

            r = self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                f'ark_install_package_file "{pkg_tar}" opkg "evil.ipk"\n'
            )
            self.assertNotEqual(r.returncode, 0, "ark_install_package_file aceitou tarball com Zip Slip!")
            self.assertFalse((self.root.parent / "escaped.txt").exists(), "Arquivo escapou via Zip Slip!")

    def test_05_mock_hooks_gated_strictly_by_ark_root(self):
        """L3-P0-302: /tmp/ark_netwatch_mock_env.sh e /tmp/ark_mock_* nunca podem executar sem ARK_ROOT."""
        nw_txt = (REPO / "root/usr/lib/ark/modules/netwatch.sh").read_text(encoding="utf-8")
        for line_no, line in enumerate(nw_txt.splitlines(), 1):
            if "ark_netwatch_mock_env.sh" in line or "ark_mock_" in line:
                if line.strip().startswith("if "):
                    self.assertIn(
                        "ARK_ROOT",
                        line.split("]")[0],
                        f"netwatch.sh:{line_no} verifica mock sem guarda previa [ -n \"${{ARK_ROOT:-}}\" ]: {line}",
                    )
        dev_txt = (REPO / "root/usr/lib/ark/modules/devices.sh").read_text(encoding="utf-8")
        self.assertNotIn('local mock_file="/tmp/ark_mock_stations.json"', dev_txt, "devices.sh ainda le /tmp/ark_mock_stations.json sem ARK_ROOT")

    def test_06_fw3_and_fw4_resync_reject_symlinks_and_tmp_in_prod(self):
        """L1-P0-104: fw3-resync.sh e fw4-upnp-resync.sh rejeitam symlinks e nao executam de /tmp sem ARK_ROOT."""
        fw3_txt = (REPO / "root/usr/lib/ark/fw3-resync.sh").read_text(encoding="utf-8")
        self.assertNotIn("/tmp/ark_gaming_ports_fw3.sh", fw3_txt, "fw3-resync.sh ainda executa direto de /tmp sem protecao")
        self.assertIn("/var/run/ark-fw", fw3_txt)

        # Testa rejeicao de symlink em fw4-upnp-resync.sh
        hook = REPO / "root/usr/lib/ark/fw4-upnp-resync.sh"
        tmp_dir = self.root / "tmp"
        tmp_dir.mkdir(exist_ok=True)
        real_target = tmp_dir / "evil_target.nft"
        real_target.write_text("table inet fw4 {}\n", encoding="utf-8")
        nft_link = tmp_dir / "ark_gaming_ports.nft"
        nft_link.symlink_to(real_target)
        (tmp_dir / "ark_sqm_gaming_ports.state").write_text("active\n", encoding="utf-8")

        nft_log = tmp_dir / "nft_sym.log"
        mock_nft = Path(self.sb.bin_dir) / "nft"
        mock_nft.write_text(
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{nft_log}"\n'
            'if [ "$1" = "list" ] && [ "$2" = "table" ]; then exit 0; fi\n'
            'if [ "$1" = "list" ] && [ "$2" = "chain" ]; then echo "table inet fw4 { chain ark_gaming_ports { } }"; exit 0; fi\n'
            'exit 0\n',
            encoding="utf-8",
        )
        mock_nft.chmod(0o755)
        r = self.sb.run_sh(f'. "{hook}"')
        self.assertEqual(r.returncode, 0, r.stderr)
        log_txt = nft_log.read_text(encoding="utf-8") if nft_log.exists() else ""
        self.assertNotIn("-f ", log_txt, f"fw4-upnp-resync.sh executou symlink! log={log_txt}")


if __name__ == "__main__":
    unittest.main()
