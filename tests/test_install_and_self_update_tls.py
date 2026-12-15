#!/usr/bin/env python3
"""Regression tests for install.sh, packaging TLS/i18n policy, common.sh TLS/language, and ezsetup.sh self-update/irqbalance."""
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_harness import REPO_DIR, RouterSandbox

REPO = Path(REPO_DIR)
COMMON_SH = REPO / "root/usr/lib/ark/common.sh"
EZSETUP_SH = REPO / "root/usr/lib/ark/modules/ezsetup.sh"
INSTALL_SH = REPO / "scripts/install.sh"
BUILD_APK_PY = REPO / "scripts/build-apk-mac.py"
BUILD_IPK_PY = REPO / "scripts/build-ipk-mac.py"
BUILD_APK_SH = REPO / "scripts/build-apk-manual-wsl.sh"


def _write_exec(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body, encoding="utf-8")
    path.chmod(0o755)


def _setup_tls_root(root_dir: Path) -> None:
    certs = root_dir / "etc/ssl/certs"
    certs.mkdir(parents=True, exist_ok=True)
    (certs / "ca-certificates.crt").write_text(
        "-----BEGIN CERTIFICATE-----\nMOCK-ROOT-CA\n-----END CERTIFICATE-----\n",
        encoding="utf-8",
    )


def _make_minimal_env(bin_dir: Path, root_dir: Path) -> dict:
    """Create a controlled PATH excluding host curl/wget/opkg/apk/date."""
    shim_bin = root_dir / "host_shims"
    shim_bin.mkdir(parents=True, exist_ok=True)
    for tool in (
        "sh", "awk", "sed", "tr", "head", "tail", "grep", "egrep",
        "dirname", "basename", "mkdir", "rm", "mv", "cp", "chmod",
        "mktemp", "cat", "tar", "find", "uname", "id", "df",
        "printf", "test", "wc", "cut", "ls", "ln", "touch", "sleep",
        "sha256sum", "shasum", "openssl", "sort", "uniq",
    ):
        for d in ("/usr/bin", "/bin", "/sbin", "/usr/sbin"):
            cand = Path(d) / tool
            if cand.exists():
                link = shim_bin / tool
                if not link.exists():
                    link.symlink_to(cand)
                break
    # Provide host date/id/uname/df shims only when mock doesn't override them
    for d in ("/usr/bin", "/bin"):
        d_path = Path(d) / "date"
        if d_path.exists():
            link = shim_bin / "date"
            if not link.exists():
                link.symlink_to(d_path)
            break

    env = os.environ.copy()
    env["PATH"] = f"{bin_dir}:{shim_bin}"
    env["ARK_ROOT"] = str(root_dir)
    env["ARK_TLS_CLOCK_EPOCH"] = "1797300000"
    env.pop("HTTP_ACCEPT_LANGUAGE", None)
    env.pop("LC_ALL", None)
    env.pop("LC_MESSAGES", None)
    env["LANG"] = "C"
    return env


def _build_minimal_ipk(pkg_path: Path, version: str) -> bytes:
    """Build a minimal valid .ipk archive and return its raw bytes."""
    data_buf = io.BytesIO()
    with tarfile.open(fileobj=data_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as dtar:
        for name, content, mode in (
            ("./usr/sbin/equipe-dashboard-control", b"#!/bin/sh\necho ok\n", 0o755),
            ("./usr/lib/ark/common.sh", b"# common\n", 0o644),
            ("./usr/share/ark-router/VERSION", f"{version}\n".encode("utf-8"), 0o644),
        ):
            ti = tarfile.TarInfo(name=name)
            ti.size = len(content)
            ti.mode = mode
            dtar.addfile(ti, io.BytesIO(content))

    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as ctar:
        body = f"Package: luci-app-ark-router\nVersion: {version}-r1\nArchitecture: all\n".encode("utf-8")
        ti = tarfile.TarInfo(name="./control")
        ti.size = len(body)
        ti.mode = 0o644
        ctar.addfile(ti, io.BytesIO(body))

    with tarfile.open(pkg_path, mode="w:gz", format=tarfile.GNU_FORMAT) as outer:
        for name, data in (
            ("./debian-binary", b"2.0\n"),
            ("./data.tar.gz", data_buf.getvalue()),
            ("./control.tar.gz", ctrl_buf.getvalue()),
        ):
            ti = tarfile.TarInfo(name=name)
            ti.size = len(data)
            ti.mode = 0o644
            outer.addfile(ti, io.BytesIO(data))

    return pkg_path.read_bytes()


class TestInstallAndSelfUpdateTls(unittest.TestCase):
    def test_01_install_sh_english_runtime_and_conditional_pt_i18n(self):
        """scripts/install.sh must emit clean English runtime text and gate PT-BR i18n on PT locale."""
        install_txt = INSTALL_SH.read_text(encoding="utf-8")
        pt_tokens = re.compile(
            r"\b("
            r"Instalacao|Instalando|Versao|Baixando|Deseja|Opcionalmente|"
            r"Atencao|Concluido|Falha ao|Erro ao|roteador|pacote|"
            r"reinicie|Pressione|nenhum|nao foi|voce|disponivel"
            r")\b",
            re.IGNORECASE,
        )
        leaks = []
        for lineno, line in enumerate(install_txt.splitlines(), 1):
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            if re.match(r"^(msg|warn|err|printf|echo|read)\b", stripped):
                m = pt_tokens.search(stripped)
                if m:
                    leaks.append(f"L{lineno}: {m.group(0)} -> {stripped}")
        self.assertEqual(leaks, [], f"PT-BR runtime text leaked in scripts/install.sh: {leaks}")

        # Verify PT-BR luci-i18n packages remain gated on PT locale checks
        self.assertIn("luci-i18n-sqm-pt-br", install_txt)
        self.assertIn("luci-i18n-mwan3-pt-br", install_txt)
        self.assertRegex(install_txt, r"pt\*|pt_PT|pt-br|pt_BR")

    def test_02_install_sh_clock_http_date_and_tight_flash_skips_curl(self):
        """Tight flash (<6000 KB) skips curl, HTTP Date repairs pre-2026-12-14 clock, and strict download avoids -k."""
        with tempfile.TemporaryDirectory(prefix="ark_inst_httpdate_") as td:
            td_p = Path(td)
            root_dir = td_p / "root"
            bin_dir = td_p / "bin"
            tmp_dir = td_p / "tmp"
            (root_dir / "proc").mkdir(parents=True)
            (root_dir / "tmp").mkdir(parents=True)
            bin_dir.mkdir()
            tmp_dir.mkdir()
            (root_dir / "proc/meminfo").write_text("MemTotal:        240000 kB\n", encoding="utf-8")

            pkg_src = td_p / "pkg.ipk"
            _build_minimal_ipk(pkg_src, "2.2.38")
            rel_file = td_p / "release.json"
            rel_file.write_text(
                json.dumps(
                    {
                        "tag_name": "v2.2.38",
                        "assets": [
                            {
                                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/9001",
                                "name": "luci-app-ark-router.ipk",
                                "browser_download_url": "https://github.com/Despensativo/ark-router/releases/download/v2.2.38/luci-app-ark-router.ipk",
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )

            epoch_file = td_p / "clock.epoch"
            epoch_file.write_text("1700000000\n", encoding="utf-8")
            date_log = td_p / "date.log"
            opkg_log = td_p / "opkg.log"
            wget_log = td_p / "wget.log"

            _write_exec(bin_dir / "id", 'if [ "${1:-}" = "-u" ]; then echo 0; else exit 0; fi\n')
            _write_exec(bin_dir / "uname", 'case "${1:-}" in -m) echo aarch64 ;; -r) echo 6.6.0 ;; *) echo Linux ;; esac\n')
            _write_exec(bin_dir / "df", 'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 12000 7904 4096 66%% /overlay\\n"\n')
            _write_exec(bin_dir / "ntpd", "exit 1\n")
            _write_exec(
                bin_dir / "date",
                f"""case "${{1:-}}" in
    +%s) cat '{epoch_file}'; exit 0 ;;
    -u)
        if [ "${{2:-}}" = "-s" ] && [ -n "${{3:-}}" ]; then
            printf '%s\\n' "$3" >> '{date_log}'
            printf '1797251696\\n' > '{epoch_file}'
            exit 0
        fi
        ;;
esac
exec /bin/date "$@"
""",
            )
            _write_exec(
                bin_dir / "opkg",
                f"""printf '%s\\n' "$*" >> '{opkg_log}'
case "${{1:-}}" in
    status)
        if [ "${{2:-}}" = "ca-bundle" ] && [ -f "{root_dir}/etc/ssl/certs/ca-certificates.crt" ]; then exit 0; fi
        if [ "${{2:-}}" = "libustream-mbedtls" ] && [ -f "{root_dir}/tmp/has_ustream" ]; then exit 0; fi
        exit 1
        ;;
    update) exit 0 ;;
    install)
        shift
        for a in "$@"; do
            case "$a" in
                ca-bundle)
                    mkdir -p "{root_dir}/etc/ssl/certs"
                    printf '%s\n' '-----BEGIN CERTIFICATE-----' 'OK' '-----END CERTIFICATE-----' > "{root_dir}/etc/ssl/certs/ca-certificates.crt"
                    ;;
                libustream-mbedtls)
                    touch "{root_dir}/tmp/has_ustream"
                    ;;
                *.ipk)
                    w="{tmp_dir}/opkg_w"
                    rm -rf "$w" && mkdir -p "$w"
                    tar -xzf "$a" -C "$w"
                    tar -xzf "$w/data.tar.gz" -C "{root_dir}"
                    rm -rf "$w"
                    ;;
            esac
        done
        exit 0
        ;;
esac
exit 0
""",
            )
            _write_exec(
                bin_dir / "wget",
                f"""if [ "${{1:-}}" = "--help" ]; then echo "Usage: wget [-S] [-q] [-O file] [-T sec] URL"; exit 0; fi
printf '%s\\n' "$*" >> '{wget_log}'
out=""
url=""
insecure=0
for arg in "$@"; do
    case "$arg" in
        --no-check-certificate|-k) insecure=1 ;;
    esac
done
while [ $# -gt 0 ]; do
    case "$1" in
        -O) out="$2"; shift 2 ;;
        http://*|https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "$url" in
    http://*)
        printf '  HTTP/1.1 204 No Content\\n  Date: Mon, 14 Dec 2026 12:34:56 GMT\\n' >&2
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        [ "$insecure" -eq 0 ] || exit 77
        [ -f "{root_dir}/etc/ssl/certs/ca-certificates.crt" ] || exit 60
        cp '{rel_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/9001)
        [ "$insecure" -eq 0 ] || exit 77
        [ -f "{root_dir}/etc/ssl/certs/ca-certificates.crt" ] || exit 60
        cp '{pkg_src}' "$out"
        exit 0
        ;;
esac
exit 1
""",
            )

            env = _make_minimal_env(bin_dir, root_dir)
            env["TMPDIR"] = str(tmp_dir)
            env["LANG"] = "en_US.UTF-8"
            env["ARK_ROUTER_PACKAGE_MANAGER"] = "opkg"
            env["ARK_ROUTER_INSTALL_MODE"] = "release"
            env["ARK_ROUTER_PROFILE"] = "lite"
            env["ARK_TLS_STRICT"] = "1"
            env.pop("ARK_TLS_CLOCK_EPOCH", None)

            r = subprocess.run(["sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, f"stdout={r.stdout}\nstderr={r.stderr}")
            self.assertIn("2026-12-14 12:34:56", date_log.read_text(encoding="utf-8"))
            opkg_calls = opkg_log.read_text(encoding="utf-8")
            self.assertIn("install ca-bundle", opkg_calls)
            self.assertNotIn("install curl", opkg_calls)
            self.assertNotIn("luci-i18n-base-pt-br", opkg_calls)
            wget_calls = wget_log.read_text(encoding="utf-8")
            for line in wget_calls.splitlines():
                if "api.github.com" in line:
                    self.assertNotIn("--no-check-certificate", line)

    def test_03_install_sh_fallback_date_ca_bootstrap_and_strict_rejects_broken_tls(self):
        """Clock fallback must be >=2026-12-14 (never 2026-01-01), CA bootstrap uses -k only for CA, and broken strict TLS aborts."""
        with tempfile.TemporaryDirectory(prefix="ark_inst_caboot_") as td:
            td_p = Path(td)
            root_dir = td_p / "root"
            bin_dir = td_p / "bin"
            tmp_dir = td_p / "tmp"
            (root_dir / "proc").mkdir(parents=True)
            (root_dir / "tmp").mkdir(parents=True)
            bin_dir.mkdir()
            tmp_dir.mkdir()
            (root_dir / "proc/meminfo").write_text("MemTotal:        240000 kB\n", encoding="utf-8")

            pkg_src = td_p / "pkg.ipk"
            _build_minimal_ipk(pkg_src, "2.2.38")
            rel_file = td_p / "release.json"
            rel_file.write_text(
                json.dumps(
                    {
                        "tag_name": "v2.2.38",
                        "assets": [
                            {
                                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/9001",
                                "name": "luci-app-ark-router.ipk",
                            }
                        ],
                    }
                ),
                encoding="utf-8",
            )

            epoch_file = td_p / "clock.epoch"
            epoch_file.write_text("1700000000\n", encoding="utf-8")
            date_log = td_p / "date.log"
            opkg_log = td_p / "opkg.log"
            wget_log = td_p / "wget.log"

            _write_exec(bin_dir / "id", 'if [ "${1:-}" = "-u" ]; then echo 0; else exit 0; fi\n')
            _write_exec(bin_dir / "uname", 'case "${1:-}" in -m) echo aarch64 ;; -r) echo 6.6.0 ;; *) echo Linux ;; esac\n')
            _write_exec(bin_dir / "df", 'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 30000 5000 25000 17%% /overlay\\n"\n')
            _write_exec(bin_dir / "ntpd", "exit 1\n")
            _write_exec(
                bin_dir / "date",
                f"""case "${{1:-}}" in
    +%s) cat '{epoch_file}'; exit 0 ;;
    -u)
        if [ "${{2:-}}" = "-s" ] && [ -n "${{3:-}}" ]; then
            printf '%s\\n' "$3" >> '{date_log}'
            printf '1797206400\\n' > '{epoch_file}'
            exit 0
        fi
        ;;
esac
exec /bin/date "$@"
""",
            )
            # Fail opkg install ca-bundle so install.sh falls back to CA bootstrap URL with -k
            _write_exec(
                bin_dir / "opkg",
                f"""printf '%s\\n' "$*" >> '{opkg_log}'
case "${{1:-}}" in
    status)
        if [ "${{2:-}}" = "libustream-mbedtls" ] && [ -f "{root_dir}/tmp/has_ustream" ]; then exit 0; fi
        exit 1
        ;;
    update) exit 0 ;;
    install)
        shift
        for a in "$@"; do
            case "$a" in
                ca-bundle) exit 1 ;;
                libustream-mbedtls) touch "{root_dir}/tmp/has_ustream"; exit 0 ;;
                curl) exit 0 ;;
                *.ipk)
                    w="{tmp_dir}/opkg_w"
                    rm -rf "$w" && mkdir -p "$w"
                    tar -xzf "$a" -C "$w"
                    tar -xzf "$w/data.tar.gz" -C "{root_dir}"
                    rm -rf "$w"
                    exit 0
                    ;;
            esac
        done
        ;;
esac
exit 0
""",
            )
            boot_ca_file = td_p / "mock_cacert.pem"
            boot_ca_file.write_text(
                "-----BEGIN CERTIFICATE-----\n" + ("MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8A\n" * 350) + "-----END CERTIFICATE-----\n",
                encoding="utf-8",
            )
            _write_exec(
                bin_dir / "wget",
                f"""if [ "${{1:-}}" = "--help" ]; then echo "Usage: uclient-fetch [options] URL"; exit 0; fi
printf '%s\\n' "$*" >> '{wget_log}'
out=""
url=""
insecure=0
for arg in "$@"; do
    case "$arg" in
        --no-check-certificate|-k) insecure=1 ;;
    esac
done
while [ $# -gt 0 ]; do
    case "$1" in
        -O) out="$2"; shift 2 ;;
        http://*|https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "$url" in
    http://*) exit 1 ;;
    https://curl.se/ca/cacert.pem)
        [ "$insecure" -eq 1 ] || exit 78
        cp '{boot_ca_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        [ "$insecure" -eq 0 ] || exit 77
        [ -s "{root_dir}/etc/ssl/certs/ca-certificates.crt" ] || exit 60
        cp '{rel_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/9001)
        [ "$insecure" -eq 0 ] || exit 77
        [ -s "{root_dir}/etc/ssl/certs/ca-certificates.crt" ] || exit 60
        cp '{pkg_src}' "$out"
        exit 0
        ;;
esac
exit 1
""",
            )

            env = _make_minimal_env(bin_dir, root_dir)
            env["TMPDIR"] = str(tmp_dir)
            env["ARK_ROUTER_PACKAGE_MANAGER"] = "opkg"
            env["ARK_ROUTER_INSTALL_MODE"] = "release"
            env["ARK_ROUTER_PROFILE"] = "lite"
            env["ARK_TLS_STRICT"] = "1"
            env.pop("ARK_TLS_CLOCK_EPOCH", None)

            r = subprocess.run(["sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, f"stdout={r.stdout}\nstderr={r.stderr}")
            date_txt = date_log.read_text(encoding="utf-8")
            self.assertNotIn("2026-01-01", date_txt)
            self.assertIn("2026-12-14", date_txt)
            self.assertIn("install curl", opkg_log.read_text(encoding="utf-8"))
            wget_lines = wget_log.read_text(encoding="utf-8").splitlines()
            self.assertTrue(any("cacert.pem" in l and "--no-check-certificate" in l for l in wget_lines))
            self.assertTrue(all("--no-check-certificate" not in l for l in wget_lines if "api.github.com" in l))

            # Part B: When CA bundle & strict client cannot be provisioned, install.sh MUST fail closed
            (root_dir / "etc/ssl/certs/ca-certificates.crt").unlink()
            _write_exec(
                bin_dir / "wget",
                f"""printf '%s\\n' "$*" >> '{wget_log}'
for arg in "$@"; do
    case "$arg" in
        --no-check-certificate|-k) exit 1 ;;
    esac
done
exit 60
""",
            )
            r_fail = subprocess.run(["sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, check=False)
            self.assertNotEqual(r_fail.returncode, 0, "install.sh proceeded without valid strict TLS/CA bundle!")

    def test_04_packaging_scripts_tls_deps_and_no_pt_br_bloat_on_lite_full(self):
        """Lite/Full packaging depends on ca-bundle and curl without forcing luci-i18n-*-pt-br; AP stays intact."""
        for script_path in (BUILD_APK_PY, BUILD_IPK_PY, BUILD_APK_SH):
            txt = script_path.read_text(encoding="utf-8")
            self.assertIn("ca-bundle", txt, f"{script_path.name} missing ca-bundle dependency")
            self.assertIn("curl", txt, f"{script_path.name} missing curl dependency")
            # Ensure non-AP depends no longer force luci-i18n-*-pt-br
            self.assertNotIn("luci-i18n-firewall-pt-br", txt, f"{script_path.name} still forces luci-i18n-firewall-pt-br")

    def test_05_common_sh_ark_language_accept_language_and_cli_fallback(self):
        """ark_language honors HTTP_ACCEPT_LANGUAGE only when UCI is auto/unset, and falls back to pt-br in empty CLI env."""
        sb = RouterSandbox()
        try:
            # 1) Empty CLI env + unset UCI -> pt-br (preserves legacy CLI default)
            r_cli = sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"; ark_language',
                env_extra={"HTTP_ACCEPT_LANGUAGE": "", "LANG": "", "LC_ALL": "", "LC_MESSAGES": ""},
            )
            self.assertEqual(r_cli.returncode, 0, r_cli.stderr)
            self.assertEqual(r_cli.stdout.strip(), "pt-br")

            # 2) UCI 'auto' + HTTP_ACCEPT_LANGUAGE variants
            sb.uci_set("equipe_dashboard.main=settings")
            sb.uci_set("equipe_dashboard.main.language=auto")
            for header, expected in (
                ("en-US,en;q=0.9,pt-BR;q=0.8", "en"),
                ("es-ES,es;q=0.9,en;q=0.8", "es"),
                ("pt-BR,pt;q=0.9,en;q=0.8", "pt-br"),
                ("fr-FR,fr;q=0.9,es;q=0.5", "en"),
                ("fr-FR;q=0.7,es-MX;q=0.95", "es"),
            ):
                r = sb.run_sh(
                    '. "$ARK_LIB_DIR/common.sh"; ark_language',
                    env_extra={"HTTP_ACCEPT_LANGUAGE": header, "LANG": "C"},
                )
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(r.stdout.strip(), expected, f"header={header} got={r.stdout!r}")

            # 3) Explicit UCI beats HTTP_ACCEPT_LANGUAGE
            sb.uci_set("equipe_dashboard.main.language=en")
            r_exp = sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"; ark_language',
                env_extra={"HTTP_ACCEPT_LANGUAGE": "pt-BR,pt;q=0.9"},
            )
            self.assertEqual(r_exp.stdout.strip(), "en")

            # 4) features JSON reports language_mode/language_explicit and bypasses stale cache under HTTP_ACCEPT_LANGUAGE
            sb.uci_set("equipe_dashboard.main.language=auto")
            f_es = sb.run_control("features", env_extra={"HTTP_ACCEPT_LANGUAGE": "es-AR,es;q=0.9"})
            self.assertEqual(f_es.returncode, 0, f_es.stderr)
            j_es = json.loads(f_es.stdout)
            self.assertEqual(j_es.get("language"), "es")
            self.assertEqual(j_es.get("language_mode"), "auto")
            self.assertIs(j_es.get("language_explicit"), False)

            f_en = sb.run_control("features", env_extra={"HTTP_ACCEPT_LANGUAGE": "en-US,en;q=0.9"})
            self.assertEqual(f_en.returncode, 0, f_en.stderr)
            j_en = json.loads(f_en.stdout)
            self.assertEqual(j_en.get("language"), "en")
            self.assertEqual(j_en.get("language_mode"), "auto")
            self.assertIs(j_en.get("language_explicit"), False)

            sb.uci_set("equipe_dashboard.main.language=pt-br")
            f_pt = sb.run_control("features", env_extra={"HTTP_ACCEPT_LANGUAGE": "en-US,en;q=0.9"})
            self.assertEqual(f_pt.returncode, 0, f_pt.stderr)
            j_pt = json.loads(f_pt.stdout)
            self.assertEqual(j_pt.get("language"), "pt-br")
            self.assertEqual(j_pt.get("language_mode"), "explicit")
            self.assertIs(j_pt.get("language_explicit"), True)
        finally:
            sb.cleanup()

    def test_06_common_sh_http_download_strict_retry_v4_and_error_tokens(self):
        """ark_http_download_strict retries once with -4 and classifies TLS_NO_CA/TLS_CLOCK/HTTP_404/HTTP_403_RATELIMIT/UCLIENT_CSP_TIMEOUT."""
        with tempfile.TemporaryDirectory(prefix="ark_dl_tokens_") as td:
            td_p = Path(td)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            env = _make_minimal_env(mock_bin, td_p)
            dest = td_p / "out.bin"

            # 1) Missing CA bundle -> TLS_NO_CA
            r_no_ca = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; ark_http_download_strict "https://api.github.com/test" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_no_ca.returncode, 0)
            self.assertIn("TLS_NO_CA", r_no_ca.stderr)

            _setup_tls_root(td_p)

            # 2) curl retry with -4 succeeds when IPv6 times out (exit 28)
            calls_log = td_p / "curl_v4.log"
            _write_exec(
                mock_bin / "curl",
                f"""printf '%s\\n' "$*" >> '{calls_log}'
out=""
has_v4=0
for a in "$@"; do [ "$a" = "-4" ] && has_v4=1; done
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift 2 ;; *) shift ;; esac
done
if [ "$has_v4" -eq 0 ]; then
    echo "curl: (28) Connection timed out" >&2
    exit 28
fi
printf 'IPV4_OK\\n' > "$out"
exit 0
""",
            )
            r_v4 = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; ark_http_download_strict "https://api.github.com/test" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(r_v4.returncode, 0, r_v4.stderr)
            self.assertEqual(dest.read_text(encoding="utf-8"), "IPV4_OK\n")
            v4_lines = calls_log.read_text(encoding="utf-8").splitlines()
            self.assertEqual(len(v4_lines), 2)
            self.assertNotIn(" -4 ", " " + v4_lines[0] + " ")
            self.assertIn("-4", v4_lines[1])

            # 3) Error classification: TLS_CLOCK (stale clock <2026-12-14 + cert error), HTTP_404, HTTP_403_RATELIMIT
            for mock_rc, mock_msg, clock_epoch, expected_token in (
                (60, "SSL certificate problem: certificate is not yet valid", "1760000000", "TLS_CLOCK"),
                (22, "curl: (22) The requested URL returned error: 404 Not Found", "1797300000", "HTTP_404"),
                (22, "HTTP/2 403 API rate limit exceeded", "1797300000", "HTTP_403_RATELIMIT"),
            ):
                _write_exec(mock_bin / "curl", f'printf "%s\\n" "{mock_msg}" >&2\nexit {mock_rc}\n')
                test_env = dict(env)
                test_env["ARK_TLS_CLOCK_EPOCH"] = clock_epoch
                err_file = td_p / f"err_{expected_token}.txt"
                test_env["ARK_HTTP_ERR_FILE"] = str(err_file)
                r_err = subprocess.run(
                    ["sh", "-c", f'. "{COMMON_SH}"; ark_http_download_strict "https://api.github.com/test" "{dest}" 10'],
                    env=test_env, capture_output=True, text=True, check=False,
                )
                self.assertNotEqual(r_err.returncode, 0)
                combined = r_err.stderr + (err_file.read_text(encoding="utf-8") if err_file.exists() else "")
                self.assertIn(expected_token, combined, f"expected {expected_token} in {combined!r}")
                self.assertIn(mock_msg.split(":")[0], combined, f"error detail mangled in {combined!r}")

            # 4) uclient-fetch (no curl) hitting github.com CSP header error -> UCLIENT_CSP_TIMEOUT
            (mock_bin / "curl").unlink()
            _write_exec(
                mock_bin / "wget",
                'if [ "${1:-}" = "--help" ]; then echo "Usage: uclient-fetch [options] URL"; exit 0; fi\n'
                'echo "Failed to send request: Operation timed out" >&2\nexit 5\n',
            )
            r_csp = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; ark_http_download_strict "https://github.com/Despensativo/ark-router/releases/download/v2.2.38/luci-app-ark-router.apk" "{dest}" 10'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_csp.returncode, 0)
            self.assertIn("UCLIENT_CSP_TIMEOUT", r_csp.stderr)

    def test_07_ezsetup_latest_release_authoritative_and_self_update_guards(self):
        """ark_latest_release ignores unpublished main/VERSION; self-update-start resolves actual fallback tag for SHA-256 and blocks downgrades."""
        with tempfile.TemporaryDirectory(prefix="ark_ez_rel_") as td:
            td_p = Path(td)
            _setup_tls_root(td_p)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            env = _make_minimal_env(mock_bin, td_p)

            # Case A: main/VERSION=2.2.99 (unpublished) while releases/latest=v2.2.38 -> must return 2.2.38
            rel_38 = td_p / "rel38.json"
            rel_38.write_text('{"tag_name":"v2.2.38","assets":[]}\n', encoding="utf-8")
            _write_exec(
                mock_bin / "curl",
                f"""out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift 2 ;; --) shift; url="$1"; break ;; *) shift ;; esac
done
case "$url" in
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        cp '{rel_38}' "$out"; exit 0 ;;
    https://raw.githubusercontent.com/Despensativo/ark-router/main/VERSION*)
        printf '2.2.99\\n' > "$out"; exit 0 ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.99)
        exit 22 ;;
esac
exit 1
""",
            )
            r_a = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; ark_latest_release'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(r_a.returncode, 0, r_a.stderr)
            self.assertEqual(r_a.stdout.strip(), "2.2.38")

            # Case B: releases/latest unavailable, main/VERSION=2.2.99 unpublished (tags/v2.2.99 fails) -> must fail closed
            _write_exec(
                mock_bin / "curl",
                """out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift 2 ;; --) shift; url="$1"; break ;; *) shift ;; esac
done
case "$url" in
    https://api.github.com/repos/Despensativo/ark-router/releases/latest) exit 22 ;;
    https://raw.githubusercontent.com/Despensativo/ark-router/main/VERSION*) printf '2.2.99\\n' > "$out"; exit 0 ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.99) exit 22 ;;
esac
exit 1
""",
            )
            r_b = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; ark_latest_release'],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_b.returncode, 0, "ark_latest_release advertised unpublished VERSION tag!")
            self.assertEqual(r_b.stdout.strip(), "")

        # Case C & D via RouterSandbox self-update-start:
        # C: Fallback to releases/latest resolves actual tag v2.2.40 (when metadata initially advertised 2.2.41)
        #    and verifies sha256sums-v2.2.40.txt instead of mismatched sha256sums-v2.2.41.txt.
        sb = RouterSandbox()
        try:
            sb_root = Path(sb.temp_dir)
            _setup_tls_root(sb_root)
            (sb_root / "usr/share/ark-router").mkdir(parents=True, exist_ok=True)
            (sb_root / "usr/share/ark-router/VERSION").write_text("2.2.38\n", encoding="utf-8")

            pkg_bytes = _build_minimal_ipk(sb_root / "luci-app-ark-router-2.2.40.ipk", "2.2.40")
            pkg_sha = hashlib.sha256(pkg_bytes).hexdigest()

            rel_41_meta = sb_root / "rel41.json"
            rel_41_meta.write_text('{"tag_name":"v2.2.41","assets":[]}\n', encoding="utf-8")
            rel_40_meta = sb_root / "rel40.json"
            rel_40_meta.write_text(
                json.dumps(
                    {
                        "tag_name": "v2.2.40",
                        "assets": [
                            {
                                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/4001",
                                "name": "luci-app-ark-router.ipk",
                            },
                            {
                                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/4002",
                                "name": "sha256sums-v2.2.40.txt",
                            },
                        ],
                    }
                ),
                encoding="utf-8",
            )
            sha_calls = sb_root / "sha_calls.log"
            opkg_calls = sb_root / "opkg_upd.log"

            # Provide mock opkg, sha256sum, and curl in sb.bin_dir
            _write_exec(Path(sb.bin_dir) / "sha256sum", 'exec shasum -a 256 "$@"\n')
            _write_exec(
                Path(sb.bin_dir) / "opkg",
                f"""printf '%s\\n' "$*" >> '{opkg_calls}'
case "${{1:-}}" in
    list-installed) echo "luci-app-ark-router - 2.2.38-r1"; exit 0 ;;
    install)
        pkg=""
        for a in "$@"; do
            case "$a" in *.ipk) pkg="$a" ;; esac
        done
        if [ -n "$pkg" ]; then
            w="{sb_root}/tmp/opkg_w"
            rm -rf "$w" && mkdir -p "$w"
            tar -xzf "$pkg" -C "$w"
            tar -xzf "$w/data.tar.gz" -C "{sb_root}"
            rm -rf "$w"
        fi
        exit 0
        ;;
esac
exit 0
""",
            )
            _write_exec(
                Path(sb.bin_dir) / "curl",
                f"""out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift 2 ;; --) shift; url="$1"; break ;; *) shift ;; esac
done
case "$url" in
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        # First check returns 2.2.41 tag to force versioned download miss; fallback releases/latest returns actual v2.2.40
        if [ ! -f "{sb_root}/api_latest_once" ]; then
            touch "{sb_root}/api_latest_once"
            cp '{rel_41_meta}' "$out"
        else
            cp '{rel_40_meta}' "$out"
        fi
        exit 0
        ;;
    https://github.com/Despensativo/ark-router/releases/download/v2.2.41/*) exit 22 ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.41) exit 22 ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.40)
        cp '{rel_40_meta}' "$out"
        exit 0
        ;;
    https://github.com/Despensativo/ark-router/releases/latest/download/luci-app-ark-router.ipk)
        cp "{sb_root}/luci-app-ark-router-2.2.40.ipk" "$out"
        exit 0
        ;;
    https://github.com/Despensativo/ark-router/releases/download/v2.2.40/sha256sums-v2.2.40.txt|https://api.github.com/repos/Despensativo/ark-router/releases/assets/4002)
        printf '%s\\n' "$url" >> '{sha_calls}'
        printf '%s  luci-app-ark-router.ipk\\n' "{pkg_sha}" > "$out"
        exit 0
        ;;
    https://github.com/Despensativo/ark-router/releases/download/v2.2.41/sha256sums-v2.2.41.txt)
        printf '%s\\n' "$url" >> '{sha_calls}'
        exit 22
        ;;
esac
exit 1
""",
            )
            # Ensure apk doesn't hijack package manager detection on macOS and /overlay has space
            _write_exec(Path(sb.bin_dir) / "uname", 'echo aarch64\n')
            _write_exec(
                Path(sb.bin_dir) / "df",
                'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 30000 5000 25000 17%% /overlay\\n"\n',
            )

            res_c = sb.run_control(
                "self-update-start",
                env_extra={
                    "ARK_TLS_CLOCK_EPOCH": "1797300000",
                    "PATH": f"{sb.bin_dir}:/usr/bin:/bin:/sbin:/usr/sbin",
                },
            )
            self.assertEqual(res_c.returncode, 0, f"stdout={res_c.stdout}\nstderr={res_c.stderr}")
            self.assertEqual(res_c.stdout.strip(), "started")

            # Wait briefly for async background update subshell to finish
            upd_status = ""
            for _ in range(50):
                st_res = sb.run_control("self-update-status")
                upd_status = st_res.stdout.strip()
                if '"state":"done"' in upd_status or '"state":"error"' in upd_status:
                    break
                time.sleep(0.1)

            upd_log = sb.run_control("self-update-log").stdout
            self.assertIn('"state":"done"', upd_status, f"status={upd_status}\nlog={upd_log}")
            self.assertIn("Resolved releases/latest tag: v2.2.40", upd_log)
            sha_log = sha_calls.read_text(encoding="utf-8") if sha_calls.exists() else ""
            self.assertIn("sha256sums-v2.2.40.txt", sha_log)
            self.assertNotIn("sha256sums-v2.2.41.txt", sha_log)

            # Case D: Anti-downgrade blocks self-update-start and 'force' when release is 2.2.31 < 2.2.38
            rel_31_meta = sb_root / "rel31.json"
            rel_31_meta.write_text('{"tag_name":"v2.2.31","assets":[]}\n', encoding="utf-8")
            _write_exec(
                Path(sb.bin_dir) / "curl",
                f"""out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in -o) out="$2"; shift 2 ;; --) shift; url="$1"; break ;; *) shift ;; esac
done
case "$url" in
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        cp '{rel_31_meta}' "$out"; exit 0 ;;
esac
exit 1
""",
            )
            r_downgrade = sb.run_control(
                "self-update-start", "force",
                env_extra={
                    "ARK_TLS_CLOCK_EPOCH": "1797300000",
                    "PATH": f"{sb.bin_dir}:/usr/bin:/bin:/sbin:/usr/sbin",
                },
            )
            self.assertEqual(r_downgrade.returncode, 4, f"Expected exit 4 blocking downgrade, got {r_downgrade.returncode}: {r_downgrade.stdout} {r_downgrade.stderr}")
        finally:
            sb.cleanup()

    def test_08_ezsetup_irqbalance_blocked_on_native_hw_queues(self):
        """feature-install irqbalance must exit 4 and not persist UCI when device has native HW queues (e.g. Filogic MT6000)."""
        sb = RouterSandbox()
        try:
            sb_root = Path(sb.temp_dir)
            dt_dir = sb_root / "proc/device-tree"
            dt_dir.mkdir(parents=True, exist_ok=True)
            (dt_dir / "compatible").write_text("glinet,gl-mt6000\0mediatek,mt7986a\0", encoding="utf-8")
            (sb_root / "proc/cpuinfo").write_text(
                "processor\t: 0\nprocessor\t: 1\nprocessor\t: 2\nprocessor\t: 3\n",
                encoding="utf-8",
            )

            res = sb.run_control("feature-install", "irqbalance")
            self.assertEqual(res.returncode, 4, f"Expected exit 4 on Filogic, got {res.returncode}: {res.stdout} {res.stderr}")
            self.assertNotEqual(sb.uci_get("equipe_dashboard.irqbalance.enabled"), "1")
        finally:
            sb.cleanup()

    def test_09_common_sh_http_emit_err_clean_under_busybox_tr(self):
        """_ark_http_emit_err and port_topology labels must produce clean output even under BusyBox tr without CONFIG_FEATURE_TR_CLASSES."""
        busybox_tr_py = f"""#!{sys.executable}
import sys

def parse_set(spec):
    raw = []
    i = 0
    while i < len(spec):
        if spec[i] == "\\\\" and i + 1 < len(spec):
            nxt = spec[i + 1]
            if "0" <= nxt <= "7":
                j = i + 1
                while j < len(spec) and j < i + 4 and "0" <= spec[j] <= "7":
                    j += 1
                raw.append(int(spec[i + 1:j], 8) & 0xFF)
                i = j
                continue
            esc = {{"n": 10, "r": 13, "t": 9, "a": 7, "b": 8, "f": 12, "v": 11, "\\\\": 92}}
            raw.append(esc.get(nxt, ord(nxt)))
            i += 2
            continue
        raw.append(ord(spec[i]) & 0xFF)
        i += 1
    out = []
    i = 0
    while i < len(raw):
        if i + 2 < len(raw) and raw[i + 1] == ord("-") and raw[i] <= raw[i + 2]:
            out.extend(range(raw[i], raw[i + 2] + 1))
            i += 3
        else:
            out.append(raw[i])
            i += 1
    return out

args = sys.argv[1:]
comp = False
delete = False
squeeze = False
sets = []
idx = 0
while idx < len(args):
    a = args[idx]
    if a == "--":
        sets.extend(args[idx + 1:])
        break
    if a.startswith("-") and len(a) > 1 and not sets:
        for ch in a[1:]:
            if ch in ("c", "C"):
                comp = True
            elif ch == "d":
                delete = True
            elif ch == "s":
                squeeze = True
    else:
        sets.append(a)
    idx += 1

data = sys.stdin.buffer.read()
s1 = parse_set(sets[0]) if sets else []
if comp:
    s1_set = set(s1)
    s1 = [b for b in range(256) if b not in s1_set]
s2 = parse_set(sets[1]) if len(sets) > 1 else []

if delete:
    del_set = set(s1)
    out = bytes(b for b in data if b not in del_set)
    if squeeze and s2:
        sq_set = set(s2)
        dedup = bytearray()
        prev = None
        for b in out:
            if b in sq_set and b == prev:
                continue
            dedup.append(b)
            prev = b
        out = bytes(dedup)
elif s1 and s2:
    tbl = {{}}
    for idx_b, b in enumerate(s1):
        tbl[b] = s2[idx_b] if idx_b < len(s2) else s2[-1]
    mapped = bytes(tbl.get(b, b) for b in data)
    if squeeze:
        sq_set = set(s2)
        dedup = bytearray()
        prev = None
        for b in mapped:
            if b in sq_set and b == prev:
                continue
            dedup.append(b)
            prev = b
        out = bytes(dedup)
    else:
        out = mapped
else:
    out = data
sys.stdout.buffer.write(out)
"""
        with tempfile.TemporaryDirectory(prefix="ark_bb_tr_") as td:
            td_p = Path(td)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            _setup_tls_root(td_p)

            env_host = _make_minimal_env(mock_bin, td_p)
            env_bb = _make_minimal_env(mock_bin, td_p)
            tr_shim = mock_bin / "tr"

            for label, env in (("host_tr", env_host), ("busybox_tr", env_bb)):
                if label == "busybox_tr":
                    tr_shim.write_text(busybox_tr_py, encoding="utf-8")
                    tr_shim.chmod(0o755)
                err_file = td_p / f"emit_{label}.txt"
                run_env = dict(env)
                run_env["ARK_HTTP_ERR_FILE"] = str(err_file)
                cmd = (
                    f'. "{COMMON_SH}"; '
                    r'_ark_http_emit_err "NET_ERROR" "$(printf "  curl: (7) Failed\r\n\tto connect\007 [ok]  ")"'
                )
                r = subprocess.run(["sh", "-c", cmd], env=run_env, capture_output=True, text=True, check=False)
                self.assertEqual(r.returncode, 0, f"{label}: {r.stderr}")
                expected = "NET_ERROR: curl: (7) Failed   to connect [ok]"
                self.assertEqual(r.stderr.strip(), expected, f"{label} stderr={r.stderr!r}")
                self.assertEqual(err_file.read_text(encoding="utf-8").strip(), expected)
                self.assertNotIn("r:itnnt", r.stderr)

            # Full ark_http_download_strict path under BusyBox tr shim
            _write_exec(
                mock_bin / "curl",
                'echo "curl: (7) Failed to connect to 127.0.0.1 port 9: Connection refused" >&2\nexit 7\n',
            )
            err_dl = td_p / "dl_bb.txt"
            dl_env = dict(env_bb)
            dl_env["ARK_HTTP_ERR_FILE"] = str(err_dl)
            r_dl = subprocess.run(
                ["sh", "-c", f'. "{COMMON_SH}"; ark_http_download_strict "https://127.0.0.1:9/nonexistent.apk" "{td_p}/out.apk" 2 5'],
                env=dl_env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_dl.returncode, 0)
            self.assertEqual(
                err_dl.read_text(encoding="utf-8").strip(),
                "NET_ERROR: curl: (7) Failed to connect to 127.0.0.1 port 9: Connection refused",
            )

            # port_topology.sh ark_port_label_for_dev under BusyBox tr shim
            pt_sh = REPO / "root/usr/lib/ark/modules/port_topology.sh"
            pt_env = dict(env_bb)
            pt_env["ARK_LIB_DIR"] = str(REPO / "root/usr/lib/ark")
            r_pt = subprocess.run(
                [
                    "sh", "-c",
                    f'. "{COMMON_SH}"; . "{pt_sh}"; '
                    'printf "%s|%s|%s\\n" '
                    '"$(ark_port_label_for_dev eth0 wan wan)" '
                    '"$(ark_port_label_for_dev sfp wan lan)" '
                    '"$(ark_port_label_for_dev usb wan lan)"',
                ],
                env=pt_env, capture_output=True, text=True, check=False,
            )
            self.assertEqual(r_pt.returncode, 0, r_pt.stderr)
            self.assertEqual(r_pt.stdout.strip(), "ETH0|SFP|USB")

    def test_10_no_posix_classes_in_tr_across_root_and_install_sh(self):
        """Zero [:...:] POSIX classes inside tr invocations across root/ and scripts/install.sh."""
        scripts_dir = str(REPO / "scripts")
        if scripts_dir not in sys.path:
            sys.path.insert(0, scripts_dir)
        import audit_shell_scripts as audit_mod

        self.assertEqual(audit_mod.audit_busybox_tr_classes(str(REPO)), [])
        self.assertEqual(audit_mod._find_tr_posix_class_hits(INSTALL_SH.read_text(encoding="utf-8")), [])
        self.assertEqual(audit_mod._find_tr_posix_class_hits(BUILD_APK_SH.read_text(encoding="utf-8")), [])

        # Confirm scanner catches real violations and ignores safe sed/comment lines
        bad = (
            'printf "%s" "$1" | tr "\\r\\n\\t" "   " | sed "s/[[:cntrl:]]/ /g"\n'
            '# tr -cd "[:print:]"\n'
            'x="$(printf "%s" "$d" | tr -cd "[:print:]")"\n'
            'y="$(tr -d \'[:space:]\' < /etc/version)"\n'
            'z="$(printf "%s" "$p" | tr \'[:lower:]\' \'[:upper:]\')"\n'
        )
        hits = audit_mod._find_tr_posix_class_hits(bad)
        self.assertEqual(
            hits,
            [(3, "[:print:]"), (4, "[:space:]"), (5, "[:lower:]"), (5, "[:upper:]")],
        )


if __name__ == "__main__":
    unittest.main()
