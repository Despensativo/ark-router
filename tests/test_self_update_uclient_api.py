#!/usr/bin/env python3
"""
Regression tests for GitHub Releases Asset API download path avoiding the
OpenWrt uclient-fetch 4096-byte HTTP header deadlock on github.com's >4KB CSP.
"""
import io
import json
import os
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

from test_harness import REPO_DIR

REPO = Path(REPO_DIR)
COMMON_SH = REPO / "root/usr/lib/ark/common.sh"
EZSETUP_SH = REPO / "root/usr/lib/ark/modules/ezsetup.sh"
INSTALL_SH = REPO / "scripts/install.sh"

SAMPLE_RELEASE_JSON = json.dumps(
    {
        "tag_name": "v2.2.31",
        "assets": [
            {
                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298702",
                "id": 840298702,
                "name": "luci-app-ark-router.apk",
                "uploader": {"login": "Despensativo"},
                "browser_download_url": "https://github.com/Despensativo/ark-router/releases/download/v2.2.31/luci-app-ark-router.apk",
            },
            {
                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298703",
                "id": 840298703,
                "name": "luci-app-ark-router.ipk",
                "uploader": {"login": "Despensativo"},
                "browser_download_url": "https://github.com/Despensativo/ark-router/releases/download/v2.2.31/luci-app-ark-router.ipk",
            },
            {
                "url": "https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298704",
                "id": 840298704,
                "name": "sha256sums-v2.2.31.txt",
                "uploader": {"login": "Despensativo"},
                "browser_download_url": "https://github.com/Despensativo/ark-router/releases/download/v2.2.31/sha256sums-v2.2.31.txt",
            },
        ],
    },
    indent=2,
)


def _setup_tls_root(td_path: Path) -> None:
    certs = td_path / "etc/ssl/certs"
    certs.mkdir(parents=True, exist_ok=True)
    (certs / "ca-certificates.crt").write_text(
        "-----BEGIN CERTIFICATE-----\nMOCK\n-----END CERTIFICATE-----\n",
        encoding="utf-8",
    )


def _write_exec(path: Path, body: str) -> None:
    path.write_text("#!/bin/sh\n" + body, encoding="utf-8")
    path.chmod(0o755)


def _make_minimal_env(bin_dir: Path, root_dir: Path) -> dict:
    """Create a controlled PATH that excludes host curl/wget so spies control client availability."""
    shim_bin = root_dir / "host_shims"
    shim_bin.mkdir(parents=True, exist_ok=True)
    for tool in (
        "sh", "awk", "sed", "tr", "head", "tail", "grep", "egrep",
        "dirname", "basename", "mkdir", "rm", "mv", "cp", "chmod",
        "mktemp", "date", "cat", "tar", "gzip", "gunzip", "find", "uname", "id", "df",
        "printf", "test", "wc", "cut", "ls", "ln", "touch",
    ):
        for d in ("/usr/bin", "/bin", "/sbin", "/usr/sbin"):
            cand = Path(d) / tool
            if cand.exists():
                link = shim_bin / tool
                if not link.exists():
                    link.symlink_to(cand)
                break
    env = os.environ.copy()
    env["PATH"] = f"{bin_dir}:{shim_bin}"
    env["ARK_ROOT"] = str(root_dir)
    env["ARK_TLS_CLOCK_EPOCH"] = "1760000000"
    return env


class TestSelfUpdateUclientApi(unittest.TestCase):
    def test_01_uclient_only_prioritizes_asset_api_and_reuses_meta(self):
        """Without curl, downloads package + sha256sums via GitHub Release Asset API without hitting github.com."""
        with tempfile.TemporaryDirectory(prefix="ark_uclient_api_") as td:
            td_p = Path(td)
            _setup_tls_root(td_p)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            calls_log = td_p / "wget_calls.log"
            rel_file = td_p / "release_fixture.json"
            rel_file.write_text(SAMPLE_RELEASE_JSON, encoding="utf-8")

            _write_exec(
                mock_bin / "wget",
                f"""printf '%s\\n' "$*" >> '{calls_log}'
out=""
url=""
has_accept=0
has_ua=0
while [ $# -gt 0 ]; do
    case "$1" in
        -O) out="$2"; shift 2 ;;
        --header=Accept:*application/octet-stream*) has_accept=1; shift ;;
        --header=User-Agent:*ARK-Router*) has_ua=1; shift ;;
        --) shift; url="$1"; break ;;
        https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "$url" in
    https://github.com/*)
        # Simulate uclient-fetch 4096-byte CSP timeout on github.com
        exit 1
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.31)
        [ "$has_ua" -eq 1 ] || exit 43
        cp '{rel_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298702)
        [ "$has_ua" -eq 1 ] && [ "$has_accept" -eq 1 ] || exit 44
        printf 'APK_BINARY_PAYLOAD\\n' > "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298704)
        [ "$has_ua" -eq 1 ] && [ "$has_accept" -eq 1 ] || exit 44
        printf 'deadbeef  luci-app-ark-router.apk\\n' > "$out"
        exit 0
        ;;
esac
exit 1
""",
            )

            env = _make_minimal_env(mock_bin, td_p)
            meta = td_p / "release.json"
            apk_dest = td_p / "luci-app-ark-router.apk"
            sha_dest = td_p / "sha256sums.txt"

            cmd = (
                f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; '
                f'ark_github_download_release_asset "Despensativo/ark-router" "2.2.31" "luci-app-ark-router.apk" "{apk_dest}" 15 "{meta}" && '
                f'ark_github_download_release_asset "Despensativo/ark-router" "2.2.31" "sha256sums-v2.2.31.txt" "{sha_dest}" 15 "{meta}"'
            )
            r = subprocess.run(["sh", "-c", cmd], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, f"stderr={r.stderr}\nstdout={r.stdout}")
            self.assertEqual(apk_dest.read_text(encoding="utf-8"), "APK_BINARY_PAYLOAD\n")
            self.assertIn("luci-app-ark-router.apk", sha_dest.read_text(encoding="utf-8"))

            log_lines = calls_log.read_text(encoding="utf-8").splitlines()
            self.assertFalse(
                any("https://github.com/" in line for line in log_lines),
                f"uclient-fetch path should not hit github.com when API succeeds: {log_lines}",
            )
            meta_calls = [l for l in log_lines if "/releases/tags/v2.2.31" in l]
            self.assertEqual(len(meta_calls), 1, f"release metadata should be fetched once, got: {meta_calls}")
            self.assertTrue(any("/releases/assets/840298702" in l for l in log_lines))
            self.assertTrue(any("/releases/assets/840298704" in l for l in log_lines))

    def test_02_uclient_only_falls_back_to_direct_when_api_unavailable(self):
        """If api.github.com fails (e.g. 403 rate limit), uclient-fetch path falls back to direct URL."""
        with tempfile.TemporaryDirectory(prefix="ark_uclient_fb_") as td:
            td_p = Path(td)
            _setup_tls_root(td_p)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            calls_log = td_p / "wget_calls.log"

            _write_exec(
                mock_bin / "wget",
                f"""printf '%s\\n' "$*" >> '{calls_log}'
out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in
        -O) out="$2"; shift 2 ;;
        --) shift; url="$1"; break ;;
        https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "$url" in
    https://api.github.com/*) exit 1 ;;
    https://github.com/Despensativo/ark-router/releases/download/v2.2.31/luci-app-ark-router.apk)
        printf 'DIRECT_FALLBACK_OK\\n' > "$out"
        exit 0
        ;;
esac
exit 1
""",
            )

            env = _make_minimal_env(mock_bin, td_p)
            dest = td_p / "pkg.apk"
            meta = td_p / "release.json"
            cmd = (
                f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; '
                f'ark_github_download_release_asset "Despensativo/ark-router" "2.2.31" "luci-app-ark-router.apk" "{dest}" 15 "{meta}"'
            )
            r = subprocess.run(["sh", "-c", cmd], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertEqual(dest.read_text(encoding="utf-8"), "DIRECT_FALLBACK_OK\n")

    def test_03_curl_prefers_direct_and_falls_back_to_asset_api(self):
        """With curl available, direct URL avoids API quota; if direct fails, falls back to Asset API with strict TLS."""
        with tempfile.TemporaryDirectory(prefix="ark_curl_api_") as td:
            td_p = Path(td)
            _setup_tls_root(td_p)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            calls_log = td_p / "curl_calls.log"
            rel_file = td_p / "release_fixture.json"
            rel_file.write_text(SAMPLE_RELEASE_JSON, encoding="utf-8")
            fail_direct_flag = td_p / "fail_direct"

            _write_exec(
                mock_bin / "curl",
                f"""printf '%s\\n' "$*" >> '{calls_log}'
out=""
url=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        --) shift; url="$1"; break ;;
        *) shift ;;
    esac
done
case "$url" in
    https://github.com/*)
        [ -f '{fail_direct_flag}' ] && exit 28
        printf 'DIRECT_CURL_OK\\n' > "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/tags/v2.2.31)
        cp '{rel_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298702)
        printf 'API_CURL_FALLBACK_OK\\n' > "$out"
        exit 0
        ;;
esac
exit 1
""",
            )

            env = _make_minimal_env(mock_bin, td_p)
            dest1 = td_p / "direct.apk"
            meta1 = td_p / "m1.json"
            cmd1 = (
                f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; '
                f'ark_github_download_release_asset "Despensativo/ark-router" "2.2.31" "luci-app-ark-router.apk" "{dest1}" 15 "{meta1}"'
            )
            r1 = subprocess.run(["sh", "-c", cmd1], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            self.assertEqual(dest1.read_text(encoding="utf-8"), "DIRECT_CURL_OK\n")
            self.assertNotIn("api.github.com", calls_log.read_text(encoding="utf-8"))

            # Now fail direct download and confirm API fallback with --proto =https and Accept header
            calls_log.unlink()
            fail_direct_flag.write_text("1", encoding="utf-8")
            dest2 = td_p / "fallback.apk"
            meta2 = td_p / "m2.json"
            cmd2 = (
                f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; '
                f'ark_github_download_release_asset "Despensativo/ark-router" "2.2.31" "luci-app-ark-router.apk" "{dest2}" 15 "{meta2}"'
            )
            r2 = subprocess.run(["sh", "-c", cmd2], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual(dest2.read_text(encoding="utf-8"), "API_CURL_FALLBACK_OK\n")
            log2 = calls_log.read_text(encoding="utf-8")
            self.assertIn("--proto =https", log2)
            self.assertIn("Accept: application/octet-stream", log2)
            self.assertIn("User-Agent: ARK-Router", log2)

    def test_04_asset_parser_validation_and_header_crlf_guard(self):
        """Parser rejects invalid asset names and non-API URLs; strict downloader rejects CRLF headers."""
        with tempfile.TemporaryDirectory(prefix="ark_guard_") as td:
            td_p = Path(td)
            _setup_tls_root(td_p)
            mock_bin = td_p / "bin"
            mock_bin.mkdir()
            env = _make_minimal_env(mock_bin, td_p)

            spoof_json = td_p / "spoof.json"
            spoof_json.write_text(
                '{"assets":[{"url":"https://evil.example/repos/a/b/releases/assets/1","name":"luci-app-ark-router.apk"}]}',
                encoding="utf-8",
            )
            r_spoof = subprocess.run(
                [
                    "sh", "-c",
                    f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; ark_github_release_asset_api_url "{spoof_json}" "luci-app-ark-router.apk"',
                ],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_spoof.returncode, 0, "Parser accepted non-api.github.com URL!")

            valid_json = td_p / "valid.json"
            valid_json.write_text(SAMPLE_RELEASE_JSON, encoding="utf-8")
            r_inj = subprocess.run(
                [
                    "sh", "-c",
                    f'. "{COMMON_SH}"; . "{EZSETUP_SH}"; ark_github_release_asset_api_url "{valid_json}" "../evil.apk"',
                ],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_inj.returncode, 0, "Parser accepted path traversal in asset name!")

            r_crlf = subprocess.run(
                [
                    "sh", "-c",
                    f'. "{COMMON_SH}"; ark_http_download_strict "https://api.github.com/repos/a/b/releases/assets/1" "{td_p}/x" 10 "$(printf \'Accept: a\\r\\nX-Evil: 1\')"',
                ],
                env=env, capture_output=True, text=True, check=False,
            )
            self.assertNotEqual(r_crlf.returncode, 0, "ark_http_download_strict accepted CRLF header injection!")

    def test_05_install_sh_uses_asset_api_when_curl_absent(self):
        """scripts/install.sh resolves GitHub Asset API without hitting github.com when curl is absent."""
        with tempfile.TemporaryDirectory(prefix="ark_install_api_") as td:
            td_p = Path(td)
            root_dir = td_p / "root"
            bin_dir = td_p / "bin"
            tmp_dir = td_p / "tmp"
            (root_dir / "proc").mkdir(parents=True)
            (root_dir / "tmp").mkdir(parents=True)
            bin_dir.mkdir()
            tmp_dir.mkdir()
            (root_dir / "proc/meminfo").write_text("MemTotal:        240000 kB\n", encoding="utf-8")

            # Build minimal valid .ipk tarball
            pkg_src = td_p / "pkg.ipk"
            data_buf = io.BytesIO()
            with tarfile.open(fileobj=data_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as dtar:
                for name, content, mode in (
                    ("./usr/sbin/equipe-dashboard-control", b"#!/bin/sh\necho ok\n", 0o755),
                    ("./usr/lib/ark/common.sh", b"# common\n", 0o644),
                    ("./usr/share/ark-router/VERSION", b"2.2.31\n", 0o644),
                ):
                    ti = tarfile.TarInfo(name=name)
                    ti.size = len(content)
                    ti.mode = mode
                    dtar.addfile(ti, io.BytesIO(content))
            ctrl_buf = io.BytesIO()
            with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as ctar:
                ti = tarfile.TarInfo(name="./control")
                body = b"Package: luci-app-ark-router\nVersion: 2.2.31-r1\nArchitecture: all\n"
                ti.size = len(body)
                ti.mode = 0o644
                ctar.addfile(ti, io.BytesIO(body))
            with tarfile.open(pkg_src, mode="w:gz", format=tarfile.GNU_FORMAT) as outer:
                for name, data in (
                    ("./debian-binary", b"2.0\n"),
                    ("./data.tar.gz", data_buf.getvalue()),
                    ("./control.tar.gz", ctrl_buf.getvalue()),
                ):
                    ti = tarfile.TarInfo(name=name)
                    ti.size = len(data)
                    ti.mode = 0o644
                    outer.addfile(ti, io.BytesIO(data))

            rel_file = td_p / "release.json"
            rel_file.write_text(SAMPLE_RELEASE_JSON, encoding="utf-8")
            wget_log = td_p / "install_wget.log"

            _write_exec(bin_dir / "id", 'if [ "${1:-}" = "-u" ]; then echo 0; else exit 0; fi\n')
            _write_exec(bin_dir / "uname", 'case "${1:-}" in -m) echo aarch64 ;; -r) echo 6.6.0 ;; *) echo Linux ;; esac\n')
            _write_exec(bin_dir / "df", 'printf "Filesystem 1024-blocks Used Available Use%% Mounted on\\noverlay 20000 5000 15000 25%% /overlay\\n"\n')
            _write_exec(
                bin_dir / "opkg",
                f"""case "${{1:-}}" in
    status) exit 1 ;;
    update) exit 0 ;;
    install)
        pkg=""
        for a in "$@"; do pkg="$a"; done
        w="{tmp_dir}/opkg_w"
        rm -rf "$w" && mkdir -p "$w"
        tar -xzf "$pkg" -C "$w"
        tar -xzf "$w/data.tar.gz" -C "{root_dir}"
        rm -rf "$w"
        exit 0
        ;;
esac
exit 0
""",
            )
            _write_exec(
                bin_dir / "wget",
                f"""printf '%s\\n' "$*" >> '{wget_log}'
out=""
url=""
has_accept=0
while [ $# -gt 0 ]; do
    case "$1" in
        -O) out="$2"; shift 2 ;;
        --header=Accept:*application/octet-stream*) has_accept=1; shift ;;
        https://*) url="$1"; shift ;;
        *) shift ;;
    esac
done
case "$url" in
    https://github.com/*) exit 1 ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/latest)
        cp '{rel_file}' "$out"
        exit 0
        ;;
    https://api.github.com/repos/Despensativo/ark-router/releases/assets/840298703)
        [ "$has_accept" -eq 1 ] || exit 44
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

            r = subprocess.run(["sh", str(INSTALL_SH)], env=env, capture_output=True, text=True, check=False)
            self.assertEqual(r.returncode, 0, f"stdout={r.stdout}\nstderr={r.stderr}")
            self.assertTrue((root_dir / "usr/share/ark-router/VERSION").is_file())
            log_txt = wget_log.read_text(encoding="utf-8")
            self.assertNotIn("https://github.com/", log_txt)
            self.assertIn("/releases/assets/840298703", log_txt)


if __name__ == "__main__":
    unittest.main()
