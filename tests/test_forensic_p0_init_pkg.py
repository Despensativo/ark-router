#!/usr/bin/env python3
"""
Forensic Audit TDD Regression Suite (#290 / #293) — uci-defaults, init.d, hotplug.d,
equipe-traffic-history, and APK/Makefile packaging hygiene.

Covers:
- P0-2a & P1-10a: 99-ark-router-leds + 99-ark-led-wan (net & iface packaged directly in root/ 0755,
                  zero heredoc overwrites in uci-defaults, preserves system.led_status.preset).
- P0-2b:          99-ark-router-dhcp-sanitize (100% _s_uci ARK_ROOT-safe, cachesize=0 & 1000..50000
                  preserved, dns_forward_max removed, use-stale-cache only when cachesize>0 & non-AP/HUB,
                  adguardhome.yaml preserves existing upstream/ipset/dnscrypt files & external file_path).
- P0-2c:          99-ark-router-ntp-clock (replaces NTP list only when all servers are *.openwrt.pool.ntp.org
                  or empty; disables/skips ark_ntp_intercept in AP/satellite mode) &
                  99-ark-router-upnp (only sets use_stun=1/stun_host when use_stun is empty).
- P1-4, P0-5,     ark-pppoe-early & ark-zerotier-ram (no USE_PROCD=0),
  P2-2b:          ark-clock-preserver (skips /etc/ark-clock.epoch write when overlay_total_kb <= 4096),
                  ark-hardware-tune (only sets cronloglevel=9 & uhttpd max_connections when empty or stock 5/20).
- P1-1:           05-ark-pppoe-babyjumbo (skips *_modem|*_mgmt|wan6|*_6 before wan*|wwan*, refuses <1500
                  MTU reduction on $DEVICE when used by any enabled network.* with proto='pppoe').
- P0-5 & P1-10b:  equipe-traffic-history (100% /tmp when overlay_total_kb <= 4096 or AP/satellite/HUB;
                  _wan_interfaces_raw checks AP/satellite/HUB before UCI loop and skips disabled=1/auto=0) +
                  Makefile / build-apk-mac.py / build-apk-manual-wsl.sh (AP/HUB stop+disable traffic-history,
                  expanded .apk-new script promotion, Makefile /tmp/ark-cfg-preserve & accurate conffiles).
"""

import os
import re
import shlex
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
REPO = TESTS_DIR.parent
if str(TESTS_DIR) not in sys.path:
    sys.path.insert(0, str(TESTS_DIR))

from test_harness import RouterSandbox  # noqa: E402


def _clean_env(base_env=None):
    env = dict(base_env if base_env is not None else os.environ)
    clean_parts = [p for p in env.get("PATH", "").split(":") if "antigravity-tools-env" not in p]
    env["PATH"] = ":".join(clean_parts)
    return env


def _write_exec(path: Path, body: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


class TestForensicP0InitPkg(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def _spy(self, name: str, body: str) -> Path:
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        _write_exec(p, "#!/bin/sh\n" + body + "\n")
        return p

    # ------------------------------------------------------------------
    # 1. P0-2a & P1-10a: 99-ark-router-leds + 99-ark-led-wan
    # ------------------------------------------------------------------
    def test_01_p0_2a_p1_10a_leds_no_heredoc_overwrite_and_preserves_preset(self):
        net_led = REPO / "root/etc/hotplug.d/net/99-ark-led-wan"
        iface_led = REPO / "root/etc/hotplug.d/iface/99-ark-led-wan"
        uci_leds = REPO / "root/etc/uci-defaults/99-ark-router-leds"

        self.assertTrue(net_led.is_file(), "Missing packaged root/etc/hotplug.d/net/99-ark-led-wan")
        self.assertTrue(iface_led.is_file(), "Missing packaged root/etc/hotplug.d/iface/99-ark-led-wan")
        self.assertEqual(stat.S_IMODE(net_led.stat().st_mode) & 0o111, 0o111, "net/99-ark-led-wan must be 0755")
        self.assertEqual(stat.S_IMODE(iface_led.stat().st_mode) & 0o111, 0o111, "iface/99-ark-led-wan must be 0755")

        net_txt = net_led.read_text(encoding="utf-8")
        self.assertIn('case "${INTERFACE:-${DEVICENAME:-}}" in', net_txt)

        leds_txt = uci_leds.read_text(encoding="utf-8")
        self.assertNotIn("cat <<", leds_txt, "99-ark-router-leds must not overwrite hotplug files via heredoc")
        self.assertNotIn("/etc/hotplug.d/", leds_txt, "99-ark-router-leds must not mutate /etc/hotplug.d/")

        ctrl_log = self.root / "tmp/led_ctrl.log"
        ctrl_spy = self.root / "usr/sbin/equipe-dashboard-control"
        _write_exec(ctrl_spy, f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{ctrl_log}"\nexit 0\n')

        # Case A: Clean slate (system.led_status.preset unset) -> applies smart preset
        r_clean = self.sb.run_sh(f'sh "{uci_leds}"')
        self.assertEqual(r_clean.returncode, 0, r_clean.stderr)
        calls_clean = ctrl_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("set-led-preset smart", calls_clean)
        self.assertIn("led-calibrate-curves", calls_clean)
        self.assertIn("update-wan-led", calls_clean)

        # Case B: User chose Night Mode ('night') or custom preset -> MUST NOT overwrite with 'smart'
        for preset in ("night", "custom"):
            ctrl_log.unlink(missing_ok=True)
            self.sb.uci_set("system.led_status=ark_leds")
            self.sb.uci_set(f"system.led_status.preset={preset}")
            r_pres = self.sb.run_sh(f'sh "{uci_leds}"')
            self.assertEqual(r_pres.returncode, 0, r_pres.stderr)
            calls_pres = ctrl_log.read_text(encoding="utf-8").splitlines()
            self.assertNotIn(
                "set-led-preset smart",
                calls_pres,
                f"99-ark-router-leds clobbered preset='{preset}' with 'smart'!",
            )

    # ------------------------------------------------------------------
    # 2. P0-2b: 99-ark-router-dhcp-sanitize (_s_uci, cachesize, stale-cache)
    # ------------------------------------------------------------------
    def test_02_p0_2b_dhcp_sanitize_ark_root_uci_cachesize_and_stale_cache(self):
        uci_dhcp = REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"
        src = uci_dhcp.read_text(encoding="utf-8")

        # Verify 100% of runtime uci calls in 99-ark-router-dhcp-sanitize go through _s_uci
        # (excluding _s_uci() definition itself and literal strings printed into /etc/init.d/adguardhome & /etc/mwan3.user)
        in_awk_patch = False
        in_suci_def = False
        bare_uci_lines = []
        for lineno, line in enumerate(src.splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith("#"):
                continue
            if stripped.startswith("_s_uci()"):
                in_suci_def = True
                continue
            if in_suci_def:
                if stripped == "}":
                    in_suci_def = False
                continue
            if "awk '" in line and ("/etc/init.d/adguardhome" in src.splitlines()[min(lineno + 18, len(src.splitlines()) - 1)] or True):
                if "start_service" in src[src.find(line):src.find(line) + 600] or "adguardhome restart" in src[src.find(line):src.find(line) + 600]:
                    in_awk_patch = True
                    continue
            if in_awk_patch:
                if "' /etc/init.d/adguardhome" in line or "' /etc/mwan3.user" in line:
                    in_awk_patch = False
                continue
            if re.search(r"(?<![a-zA-Z0-9_])uci\s+", line):
                bare_uci_lines.append(f"L{lineno}: {stripped}")
        self.assertEqual(bare_uci_lines, [], f"Bare uci calls without _s_uci found: {bare_uci_lines}")
        self.assertNotRegex(src, r"set\s+[\"']?dhcp\.@dnsmasq\[0\]\.dns_forward_max=")

        # Mock dnsmasq supporting --use-stale-cache and >=256MB RAM
        self._spy("dnsmasq", 'if [ "$1" = "--help" ]; then echo "--use-stale-cache"; fi; exit 0')
        (self.root / "proc").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/meminfo").write_text("MemTotal:       524288 kB\n", encoding="utf-8")

        # Subcase A: AdGuard Home cachesize=0 + stale use-stale-cache + legacy dns_forward_max
        self.sb.uci_set("dhcp.@dnsmasq[0].cachesize=0")
        self.sb.uci_set("dhcp.@dnsmasq[0].dns_forward_max=1500")
        self.sb.run_sh("uci -q delete dhcp.@dnsmasq[0].dnsforwardmax; uci commit dhcp")
        self.sb.uci_set(r"dhcp.@dnsmasq[0].extraconftext=min-cache-ttl=60\nuse-stale-cache=3600")
        r_zero = self.sb.run_sh(f'sh "{uci_dhcp}"')
        self.assertEqual(r_zero.returncode, 0, r_zero.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].cachesize"), "0", "cachesize=0 must be preserved for AdGuardHome")
        self.assertIsNone(self.sb.uci_get("dhcp.@dnsmasq[0].dns_forward_max"), "Invalid dns_forward_max must be deleted")
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].dnsforwardmax"), "2000")
        ext_zero = self.sb.uci_get("dhcp.@dnsmasq[0].extraconftext") or ""
        self.assertIn("min-cache-ttl=60", ext_zero)
        self.assertNotIn("use-stale-cache", ext_zero, "use-stale-cache must be removed when cachesize=0")

        # Subcase B: Valid ARK UI values 1000..50000 preserved & use-stale-cache=3600 injected in Router mode
        for valid_sz in ("1000", "25000", "50000"):
            self.sb.uci_set(f"dhcp.@dnsmasq[0].cachesize={valid_sz}")
            self.sb.run_sh("uci -q delete dhcp.@dnsmasq[0].extraconftext; uci commit dhcp")
            r_val = self.sb.run_sh(f'sh "{uci_dhcp}"')
            self.assertEqual(r_val.returncode, 0, r_val.stderr)
            self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].cachesize"), valid_sz)
            self.assertIn("use-stale-cache=3600", self.sb.uci_get("dhcp.@dnsmasq[0].extraconftext") or "")

        # Subcase C: Empty, non-numeric, legacy 1..999, or >50000 reset to 10000
        for bad_sz in ("", "150", "999", "60000", "abc"):
            if bad_sz == "":
                self.sb.run_sh("uci -q delete dhcp.@dnsmasq[0].cachesize; uci commit dhcp")
            else:
                self.sb.uci_set(f"dhcp.@dnsmasq[0].cachesize={bad_sz}")
            r_bad = self.sb.run_sh(f'sh "{uci_dhcp}"')
            self.assertEqual(r_bad.returncode, 0, r_bad.stderr)
            self.assertEqual(
                self.sb.uci_get("dhcp.@dnsmasq[0].cachesize"),
                "10000",
                f"Invalid cachesize='{bad_sz}' should normalize to 10000",
            )

        # Subcase D: AP/HUB mode must NOT inject use-stale-cache=3600
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("dhcp.@dnsmasq[0].cachesize=10000")
        self.sb.run_sh("uci -q delete dhcp.@dnsmasq[0].extraconftext; uci commit dhcp")
        r_ap = self.sb.run_sh(f'sh "{uci_dhcp}"')
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)
        self.assertIsNone(self.sb.uci_get("dhcp.@dnsmasq[0].extraconftext"))

    # ------------------------------------------------------------------
    # 3. P0-2b: 99-ark-router-dhcp-sanitize (adguardhome.yaml paths)
    # ------------------------------------------------------------------
    def test_03_p0_2b_dhcp_sanitize_adguardhome_yaml_preserves_existing_files_and_external_paths(self):
        uci_dhcp = REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"

        # Create existing custom upstream & dnscrypt files
        up_file = self.root / "etc/adguardhome/upstreams.txt"
        up_file.parent.mkdir(parents=True, exist_ok=True)
        up_file.write_text("1.1.1.1\n", encoding="utf-8")
        dns_crypt = self.root / "mnt/sda1/agh/dnscrypt.yaml"
        dns_crypt.parent.mkdir(parents=True, exist_ok=True)
        dns_crypt.write_text("listen_addresses: ['127.0.0.1:54']\n", encoding="utf-8")

        adg_yaml = self.root / "etc/adguardhome/adguardhome.yaml"
        adg_yaml.write_text(
            "dns:\n"
            '  upstream_dns_file: "/etc/adguardhome/upstreams.txt"\n'
            '  ipset_file: "/etc/adguardhome/nonexistent_ipset.txt"\n'
            "  dnscrypt_config_file: /mnt/sda1/agh/dnscrypt.yaml\n"
            "querylog:\n"
            "  enabled: true\n"
            '  file_path: "/mnt/sda1/adguardhome/querylog.json"\n'
            "statistics:\n"
            "  enabled: true\n"
            '  file_path: "/var/custom_agh/stats.db"\n',
            encoding="utf-8",
        )

        r1 = self.sb.run_sh(f'sh "{uci_dhcp}"')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        out1 = adg_yaml.read_text(encoding="utf-8")
        self.assertIn('upstream_dns_file: "/etc/adguardhome/upstreams.txt"', out1)
        self.assertIn('ipset_file: ""', out1)
        self.assertIn("dnscrypt_config_file: /mnt/sda1/agh/dnscrypt.yaml", out1)
        self.assertIn('file_path: "/mnt/sda1/adguardhome/querylog.json"', out1)
        self.assertIn('file_path: "/var/custom_agh/stats.db"', out1)

        # Internal flash file_path (/etc/*, /usr/*, /root/*) MUST still redirect to /var/lib/adguardhome/
        adg_yaml.write_text(
            "querylog:\n"
            "  enabled: true\n"
            '  file_path: "/etc/adguardhome/querylog.json"\n'
            "statistics:\n"
            "  enabled: true\n"
            '  file_path: "/root/stats.db"\n',
            encoding="utf-8",
        )
        r2 = self.sb.run_sh(f'sh "{uci_dhcp}"')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        out2 = adg_yaml.read_text(encoding="utf-8")
        self.assertIn('file_path: "/var/lib/adguardhome/querylog.json"', out2)
        self.assertIn('file_path: "/var/lib/adguardhome/stats.db"', out2)

    # ------------------------------------------------------------------
    # 4. P0-2c: 99-ark-router-ntp-clock
    # ------------------------------------------------------------------
    def test_04_p0_2c_ntp_clock_preserves_custom_servers_and_ap_mode_disables_intercept(self):
        uci_ntp = REPO / "root/etc/uci-defaults/99-ark-router-ntp-clock"

        # Case A: User configured custom NTP server alongside stock fallback -> MUST preserve intact
        (Path(self.sb.etc_config) / "system").write_text(
            "config system\n"
            "\toption hostname 'ARK'\n"
            "\toption timezone 'UTC'\n\n"
            "config timeserver 'ntp'\n"
            "\tlist server 'ntp.empresa.local'\n"
            "\tlist server '0.openwrt.pool.ntp.org'\n",
            encoding="utf-8",
        )
        r_cust = self.sb.run_sh(f'sh "{uci_ntp}"')
        self.assertEqual(r_cust.returncode, 0, r_cust.stderr)
        srvs = (self.sb.uci_get("system.ntp.server") or "").split()
        self.assertIn("ntp.empresa.local", srvs, "Custom NTP server was deleted by 99-ark-router-ntp-clock!")
        self.assertIn("0.openwrt.pool.ntp.org", srvs)
        self.assertEqual(self.sb.uci_get("firewall.ark_ntp_intercept.enabled"), "1")

        # Case B: AP/satellite mode -> must NOT create ark_ntp_intercept, and must disable it if present
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        r_ap1 = self.sb.run_sh(f'sh "{uci_ntp}"')
        self.assertEqual(r_ap1.returncode, 0, r_ap1.stderr)
        self.assertEqual(
            self.sb.uci_get("firewall.ark_ntp_intercept.enabled"),
            "0",
            "ark_ntp_intercept must be disabled in AP mode",
        )

        self.sb.run_sh("uci -q delete firewall.ark_ntp_intercept; uci commit firewall")
        r_ap2 = self.sb.run_sh(f'sh "{uci_ntp}"')
        self.assertEqual(r_ap2.returncode, 0, r_ap2.stderr)
        self.assertIsNone(
            self.sb.uci_get("firewall.ark_ntp_intercept"),
            "ark_ntp_intercept must not be created in AP mode",
        )

    # ------------------------------------------------------------------
    # 5. P0-2c: 99-ark-router-upnp
    # ------------------------------------------------------------------
    def test_05_p0_2c_upnp_preserves_use_stun_zero_and_custom_stun_host(self):
        uci_upnp = REPO / "root/etc/uci-defaults/99-ark-router-upnp"

        # Case A: User explicitly set use_stun='0' -> MUST NOT overwrite to '1'
        (Path(self.sb.etc_config) / "upnpd").write_text(
            "config upnpd 'config'\n"
            "\toption enabled '1'\n"
            "\toption use_stun '0'\n",
            encoding="utf-8",
        )
        r_off = self.sb.run_sh(f'sh "{uci_upnp}"')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("upnpd.config.use_stun"), "0", "use_stun='0' was clobbered!")

        # Case B: Clean slate (use_stun empty) -> initializes use_stun='1' & stun.cloudflare.com:3478
        (Path(self.sb.etc_config) / "upnpd").write_text(
            "config upnpd 'config'\n"
            "\toption enabled '0'\n",
            encoding="utf-8",
        )
        r_empty = self.sb.run_sh(f'sh "{uci_upnp}"')
        self.assertEqual(r_empty.returncode, 0, r_empty.stderr)
        self.assertEqual(self.sb.uci_get("upnpd.config.use_stun"), "1")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_host"), "stun.cloudflare.com")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_port"), "3478")

        # Case C: Custom stun_host with use_stun='1' -> preserved
        self.sb.uci_set("upnpd.config.stun_host=stun.l.google.com")
        self.sb.uci_set("upnpd.config.stun_port=19302")
        r_cust = self.sb.run_sh(f'sh "{uci_upnp}"')
        self.assertEqual(r_cust.returncode, 0, r_cust.stderr)
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_host"), "stun.l.google.com")
        self.assertEqual(self.sb.uci_get("upnpd.config.stun_port"), "19302")

    # ------------------------------------------------------------------
    # 6. P1-4, P0-5 & P2-2b: init.d/*
    # ------------------------------------------------------------------
    def test_06_p1_4_p0_5_p2_2b_init_scripts_procd_flash_16mb_and_stock_defaults(self):
        # P1-4: ark-pppoe-early & ark-zerotier-ram must NOT define USE_PROCD=0
        for name in ("ark-pppoe-early", "ark-zerotier-ram"):
            init_p = REPO / "root/etc/init.d" / name
            txt = init_p.read_text(encoding="utf-8")
            self.assertNotRegex(txt, r"(?m)^\s*USE_PROCD=0\b", f"{name} still defines USE_PROCD=0")
            r_rc = subprocess.run(
                [
                    "sh",
                    "-c",
                    'USE_PROCD=""; eval "$(grep -E "^(START|STOP|USE_PROCD)=" "$1")"; '
                    '[ -n "$USE_PROCD" ] && echo PROCD_OVERRIDE || echo LEGACY_OK',
                    "_",
                    str(init_p),
                ],
                capture_output=True,
                text=True,
                env=_clean_env(),
            )
            self.assertEqual(r_rc.stdout.strip(), "LEGACY_OK", f"{name} hijacked by rc.common USE_PROCD check")

        # P0-5: ark-clock-preserver must NOT write /etc/ark-clock.epoch when overlay_total_kb <= 4096 (16MB SPI-NOR)
        clock_init = REPO / "root/etc/init.d/ark-clock-preserver"
        epoch_file = self.root / "etc/ark-clock.epoch"
        self._spy(
            "df",
            "echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'\n"
            "echo 'overlayfs 2432 276 2156 11% /overlay'",
        )
        r_16m = self.sb.run_sh(
            f'eval "$(sed "1d" "{clock_init}")"\n'
            "save_clock\n"
        )
        self.assertEqual(r_16m.returncode, 0, r_16m.stderr)
        self.assertFalse(epoch_file.exists(), "ark-clock-preserver wrote to 16MB SPI-NOR Flash (total 2432 KB <= 4096)!")

        # On >= 64MB flash (overlay_total_kb = 65536 > 4096), save_clock writes normally
        self._spy(
            "df",
            "echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'\n"
            "echo 'overlayfs 65536 4000 61536 6% /overlay'",
        )
        r_64m = self.sb.run_sh(
            f'eval "$(sed "1d" "{clock_init}")"\n'
            "save_clock\n"
        )
        self.assertEqual(r_64m.returncode, 0, r_64m.stderr)
        self.assertTrue(epoch_file.is_file(), "ark-clock-preserver failed to save epoch on >4MB overlay")

        # P2-2b: ark-hardware-tune only overwrites cronloglevel & uhttpd.main.max_connections when empty or stock (5 / 20)
        hwt_init = REPO / "root/etc/init.d/ark-hardware-tune"
        self._spy("sysctl", "exit 0")
        self._spy("modprobe", "exit 0")
        self._spy("tc", "exit 0")
        (self.root / "proc").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/meminfo").write_text("MemTotal:       524288 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text("processor\t: 0\nprocessor\t: 1\n", encoding="utf-8")

        # Stock values (5 and 20) -> upgraded to 9 and tier uhttpd_conns
        self.sb.uci_set("system.@system[0].cronloglevel=5")
        self.sb.uci_set("uhttpd.main=uhttpd")
        self.sb.uci_set("uhttpd.main.max_connections=20")
        r_stock = self.sb.run_sh(
            f'eval "$(sed "1d" "{hwt_init}")"\n'
            "ark_hardware_tune_apply\n"
        )
        self.assertEqual(r_stock.returncode, 0, r_stock.stderr)
        self.assertEqual(self.sb.uci_get("system.@system[0].cronloglevel"), "9")
        self.assertNotEqual(self.sb.uci_get("uhttpd.main.max_connections"), "20")

        # Custom user values (7 and 64) -> MUST be preserved across boots!
        self.sb.uci_set("system.@system[0].cronloglevel=7")
        self.sb.uci_set("uhttpd.main.max_connections=64")
        r_custom = self.sb.run_sh(
            f'eval "$(sed "1d" "{hwt_init}")"\n'
            "ark_hardware_tune_apply\n"
        )
        self.assertEqual(r_custom.returncode, 0, r_custom.stderr)
        self.assertEqual(self.sb.uci_get("system.@system[0].cronloglevel"), "7", "Custom cronloglevel=7 was clobbered!")
        self.assertEqual(
            self.sb.uci_get("uhttpd.main.max_connections"),
            "64",
            "Custom uhttpd max_connections=64 was clobbered!",
        )

    # ------------------------------------------------------------------
    # 7. P1-1: 05-ark-pppoe-babyjumbo
    # ------------------------------------------------------------------
    def test_07_p1_1_pppoe_babyjumbo_ignores_modem_mgmt_v6_and_protects_pppoe_parent_mtu(self):
        bj_script = REPO / "root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo"

        eth1_mtu = self.root / "sys/class/net/eth1/mtu"
        eth1_mtu.parent.mkdir(parents=True, exist_ok=True)
        eth1_mtu.write_text("1500\n", encoding="utf-8")

        ip_log = self.root / "tmp/ip_mtu.log"
        self._spy(
            "ip",
            f'printf "%s\\n" "$*" >> "{ip_log}"\n'
            'if [ "$1" = "link" ] && [ "$2" = "set" ]; then\n'
            '  dev="$3"; [ "$dev" = "dev" ] && { shift; dev="$3"; }\n'
            '  for a in "$@"; do\n'
            '    if [ "$prev" = "mtu" ]; then\n'
            f'      [ -w "{self.root}/sys/class/net/$dev/mtu" ] && printf "%s\\n" "$a" > "{self.root}/sys/class/net/$dev/mtu"\n'
            '    fi\n'
            '    prev="$a"\n'
            '  done\n'
            'fi\nexit 0',
        )

        # Real external boundary spy for ping: DF payload <= 1452 (MTU 1480 - 28) succeeds, > 1452 fails
        self._spy(
            "ping",
            'sz=0; prev=""\n'
            'for a in "$@"; do\n'
            '  [ "$prev" = "-s" ] && sz="$a"\n'
            '  prev="$a"\n'
            'done\n'
            '[ "$sz" -le 1452 ] 2>/dev/null && exit 0\n'
            'exit 1',
        )

        # Configure network.wan (enabled PPPoE on eth1) + wan_modem (static on eth1) + wan2 (DHCP on eth1)
        (Path(self.sb.etc_config) / "network").write_text(
            "config interface 'wan'\n"
            "\toption proto 'pppoe'\n"
            "\toption device 'eth1'\n\n"
            "config interface 'wan_modem'\n"
            "\toption proto 'static'\n"
            "\toption device 'eth1'\n"
            "\toption ipaddr '192.168.18.2'\n\n"
            "config interface 'wan2'\n"
            "\toption proto 'dhcp'\n"
            "\toption device 'eth1'\n",
            encoding="utf-8",
        )

        # Part A: *_modem, *_mgmt, wan6, *_6 exit 0 immediately without probing or touching eth1 MTU
        for skip_ifc in ("wan_modem", "wan2_modem", "wan_mgmt", "wan6", "wan2_6"):
            r_sk = self.sb.run_sh(
                f'export ACTION=ifup INTERFACE="{skip_ifc}" DEVICE=eth1 ARK_PPPOE_PROBE_SYNC=1 ARK_MTU_PROBE_TEST=1\n'
                f'. "{bj_script}"\n'
            )
            self.assertEqual(r_sk.returncode, 0, r_sk.stderr)
            self.assertEqual(eth1_mtu.read_text(encoding="utf-8").strip(), "1500", f"{skip_ifc} altered eth1 MTU!")
            self.assertFalse((self.root / f"tmp/ark-mtu-probed-{skip_ifc}").exists())

        # Part B: wan2 (DHCP on eth1) probes 1480 while network.wan (enabled PPPoE) uses eth1 -> MUST REFUSE < 1500!
        r_prot = self.sb.run_sh(
            'export ACTION=ifup INTERFACE=wan2 DEVICE=eth1 ARK_PPPOE_PROBE_SYNC=1 ARK_MTU_PROBE_TEST=1\n'
            f'. "{bj_script}"\n'
        )
        self.assertEqual(r_prot.returncode, 0, r_prot.stderr)
        self.assertEqual(
            eth1_mtu.read_text(encoding="utf-8").strip(),
            "1500",
            "05-ark-pppoe-babyjumbo lowered eth1 MTU < 1500 while enabled PPPoE interface uses eth1!",
        )

        # Also protect parent eth1 when PPPoE uses VLAN child eth1.10
        self.sb.uci_set("network.wan.device=eth1.10")
        r_vlan = self.sb.run_sh(
            'export ACTION=ifup INTERFACE=wan2 DEVICE=eth1 ARK_PPPOE_PROBE_SYNC=1 ARK_MTU_PROBE_TEST=1\n'
            f'. "{bj_script}"\n'
        )
        self.assertEqual(r_vlan.returncode, 0, r_vlan.stderr)
        self.assertEqual(eth1_mtu.read_text(encoding="utf-8").strip(), "1500")

        # When network.wan PPPoE is disabled='1', non-PPPoE wan2 CAN adjust eth1 MTU to 1480
        self.sb.uci_set("network.wan.disabled=1")
        r_allow = self.sb.run_sh(
            'export ACTION=ifup INTERFACE=wan2 DEVICE=eth1 ARK_PPPOE_PROBE_SYNC=1 ARK_MTU_PROBE_TEST=1\n'
            f'. "{bj_script}"\n'
        )
        self.assertEqual(r_allow.returncode, 0, r_allow.stderr)
        self.assertEqual(eth1_mtu.read_text(encoding="utf-8").strip(), "1480")

    # ------------------------------------------------------------------
    # 8. P0-5: equipe-traffic-history (16MB SPI-NOR & AP/HUB mode)
    # ------------------------------------------------------------------
    def test_08_p0_5_equipe_traffic_history_16mb_flash_and_ap_mode_guards(self):
        th_path = REPO / "root/usr/sbin/equipe-traffic-history"
        th_funcs = self.root / "tmp/th_funcs.sh"
        th_funcs.parent.mkdir(parents=True, exist_ok=True)
        th_funcs.write_text(th_path.read_text(encoding="utf-8").split("pidfile=")[0], encoding="utf-8")

        for dev in ("wan", "lan1", "eth2", "br-lan"):
            (self.root / f"sys/class/net/{dev}/statistics").mkdir(parents=True, exist_ok=True)

        (self.root / "tmp/equipe-traffic-history.csv").write_text("1700000000,1000,500\n", encoding="utf-8")
        (self.root / "tmp/equipe-wan-daily.csv").write_text("2026-12-17,wan,1000,500\n", encoding="utf-8")
        persist_hist = self.root / "etc/equipe-traffic-history.csv"
        persist_daily = self.root / "etc/equipe-wan-daily.csv"

        # Case A: Cudy WR3000 v1 16MB SPI-NOR (total=2432 KB <= 4096 KB, even with free=2156 KB > 2048 KB!)
        self._spy(
            "df",
            "echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'\n"
            "echo 'overlayfs 2432 276 2156 11% /overlay'",
        )
        r_16m = self.sb.run_sh(f'. "{th_funcs}"\nflush_to_persist\n')
        self.assertEqual(r_16m.returncode, 0, r_16m.stderr)
        self.assertFalse(persist_hist.exists(), "equipe-traffic-history wrote to /etc on 16MB SPI-NOR (2432 KB total)!")
        self.assertFalse(persist_daily.exists())

        # Case B: AP mode even on 64MB Flash -> MUST NOT write /etc/*.csv, and _wan_interfaces_raw uses ark_ap_uplink_dev!
        self._spy(
            "df",
            "echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'\n"
            "echo 'overlayfs 65536 4000 61536 6% /overlay'",
        )
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        (Path(self.sb.etc_config) / "network").write_text(
            "config interface 'lan'\n"
            "\toption proto 'static'\n"
            "\toption device 'br-lan'\n\n"
            "config interface 'wan'\n"
            "\toption proto 'dhcp'\n"
            "\toption device 'wan'\n",
            encoding="utf-8",
        )
        r_ap = self.sb.run_sh(
            f'. "{th_funcs}"\n'
            'ark_ap_uplink_dev() { printf "lan1"; }\n'
            'flush_to_persist\n'
            '_wan_interfaces_raw\n'
        )
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)
        self.assertFalse(persist_hist.exists(), "equipe-traffic-history wrote to /etc in AP mode!")
        self.assertEqual(r_ap.stdout.strip(), "lan,lan1", "AP mode failed to bypass dead network.wan for ark_ap_uplink_dev!")

        # Case C: Router mode on 64MB Flash skips disabled='1' and auto='0' WAN sections, and persists cleanly
        self.sb.uci_set("equipe_dashboard.main.network_mode=router")
        (Path(self.sb.etc_config) / "network").write_text(
            "config interface 'wan'\n"
            "\toption proto 'dhcp'\n"
            "\toption device 'wan'\n"
            "\toption auto '0'\n\n"
            "config interface 'wan2'\n"
            "\toption proto 'pppoe'\n"
            "\toption device 'wan'\n"
            "\toption disabled '1'\n\n"
            "config interface 'wan3'\n"
            "\toption proto 'dhcp'\n"
            "\toption device 'eth2'\n",
            encoding="utf-8",
        )
        self._spy("ifstatus", "echo '{}'")
        r_rtr = self.sb.run_sh(f'. "{th_funcs}"\nflush_to_persist\n_wan_interfaces_raw\n')
        self.assertEqual(r_rtr.returncode, 0, r_rtr.stderr)
        self.assertEqual(r_rtr.stdout.strip(), "wan3,eth2")
        self.assertTrue(persist_hist.is_file())
        self.assertTrue(persist_daily.is_file())

    # ------------------------------------------------------------------
    # 9. P0-5 & P1-10b: Makefile, build-apk-mac.py, build-apk-manual-wsl.sh
    # ------------------------------------------------------------------
    def test_09_p0_5_p1_10b_packaging_postinst_ap_guard_apk_new_promotion_and_conffiles(self):
        mk_txt = (REPO / "Makefile").read_text(encoding="utf-8")
        mac_py = (REPO / "scripts/build-apk-mac.py").read_text(encoding="utf-8")
        wsl_sh = (REPO / "scripts/build-apk-manual-wsl.sh").read_text(encoding="utf-8")

        existing_cfgs = {
            f"/etc/config/{p.name}"
            for p in (REPO / "root/etc/config").iterdir()
            if p.is_file() and not p.name.startswith(".")
        }
        # V-P1-5: /etc/config/equipe_perf is dynamically created at runtime and explicitly preserved across sysupgrade
        expected_cfgs = existing_cfgs | {"/etc/config/equipe_perf"}

        # 1. conffiles across Makefile, build-apk-manual-wsl.sh, build-apk-mac.py & build-ipk-mac.py must match expected_cfgs
        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_cf = re.search(rf"define Package/{re.escape(pkg)}/conffiles\n(.*?)endef", mk_txt, re.S)
            self.assertIsNotNone(m_cf, f"Missing conffiles for {pkg}")
            declared = {ln.strip() for ln in m_cf.group(1).splitlines() if ln.strip()}
            self.assertEqual(declared, expected_cfgs, f"{pkg}/conffiles mismatch vs expected_cfgs")

        m_wsl_cf = re.search(r'\.conffiles"\s*<<\'EOF\'\n(.*?)\nEOF', wsl_sh, re.S)
        self.assertIsNotNone(m_wsl_cf)
        wsl_declared = {ln.strip() for ln in m_wsl_cf.group(1).splitlines() if ln.strip()}
        self.assertEqual(wsl_declared, expected_cfgs, "build-apk-manual-wsl.sh conffiles mismatch vs expected_cfgs")

        for cfg_path in expected_cfgs:
            self.assertIn(cfg_path, mac_py, f"build-apk-mac.py missing {cfg_path} in conffiles")

        # 2. Extract post-install scripts from all 3 builders
        m_mk_post = re.search(r"define Package/luci-app-ark-router/postinst\n(.*?)endef", mk_txt, re.S)
        self.assertIsNotNone(m_mk_post)
        mk_post_sh = m_mk_post.group(1).replace("$$", "$")

        for pkg in ("luci-app-ark-router", "luci-app-ark-router-full", "luci-app-ark-router-ap"):
            m_pre = re.search(rf"define Package/{re.escape(pkg)}/preinst\n(.*?)endef", mk_txt, re.S)
            m_pst = re.search(rf"define Package/{re.escape(pkg)}/postinst\n(.*?)endef", mk_txt, re.S)
            self.assertIn("ark-cfg-preserve", m_pre.group(1), f"Makefile {pkg}/preinst missing /tmp/ark-cfg-preserve")
            self.assertIn("ark-cfg-preserve", m_pst.group(1), f"Makefile {pkg}/postinst missing /tmp/ark-cfg-preserve")

        m_mac_post = re.search(r'post_install_body\s*=\s*"""(.*?)"""', mac_py, re.S)
        self.assertIsNotNone(m_mac_post)
        mac_post_sh = m_mac_post.group(1)

        m_wsl_post = re.search(r'cat > "\$post_install" <<\'EOF\'\n(.*?)\nEOF', wsl_sh, re.S)
        self.assertIsNotNone(m_wsl_post)
        wsl_post_sh = m_wsl_post.group(1)

        # 3. Execute all 3 post-install scripts in real /bin/sh against an isolated ARK_ROOT
        #    testing both .apk-new promotion AND equipe-traffic-history AP/HUB vs Router lifecycle!
        for label, post_body in (
            ("Makefile", mk_post_sh),
            ("build-apk-mac.py", mac_post_sh),
            ("build-apk-manual-wsl.sh", wsl_post_sh),
        ):
            with tempfile.TemporaryDirectory(prefix="ark_pi_test_") as td:
                froot = Path(td)
                # Syntax check
                pi_file = froot / "postinst.sh"
                # Rewrite absolute root paths to $ARK_ROOT only where needed if script uses $_ark_pi_rp or ARK_ROOT
                _write_exec(pi_file, post_body)
                r_syn = subprocess.run(["sh", "-n", str(pi_file)], capture_output=True, text=True, env=_clean_env())
                self.assertEqual(r_syn.returncode, 0, f"{label} postinst syntax error: {r_syn.stderr}")

                # Seed preserved config + .apk-new files across all required directories
                (froot / "tmp/ark-cfg-preserve").mkdir(parents=True, exist_ok=True)
                (froot / "etc/config").mkdir(parents=True, exist_ok=True)
                (froot / "tmp/ark-cfg-preserve/equipe_dashboard").write_text(
                    "config settings 'main'\n\toption network_mode 'ap'\n",
                    encoding="utf-8",
                )
                (froot / "etc/config/equipe_dashboard.apk-new").write_text("# new\n", encoding="utf-8")

                apk_new_targets = [
                    "etc/init.d/starlink-telemetry",
                    "etc/hotplug.d/iface/30-wireguard-wan",
                    "etc/ppp/ip-up.d/99-ark-mtu",
                    "etc/odhcp6c.user.d/10-ark-ipv6-hygiene",
                    "etc/sysctl.d/99-ark-conntrack.conf",
                ]
                for rel in apk_new_targets:
                    t_old = froot / rel
                    t_new = froot / f"{rel}.apk-new"
                    t_old.parent.mkdir(parents=True, exist_ok=True)
                    t_old.write_text("OLD\n", encoding="utf-8")
                    t_new.write_text("PROMOTED_NEW\n", encoding="utf-8")

                third_party_new = froot / "etc/sysctl.d/99-thirdparty.conf.apk-new"
                third_party_new.write_text("KEEP_THIRDPARTY\n", encoding="utf-8")

                th_log = froot / "tmp/th_init.log"
                _write_exec(
                    froot / "etc/init.d/equipe-traffic-history",
                    f'#!/bin/sh\nprintf "%s\\n" "$1" >> "{th_log}"\nexit 0\n',
                )

                env_pi = _clean_env()
                env_pi["ARK_ROOT"] = str(froot)
                env_pi["UCI_CONFIG_DIR"] = str(froot / "etc/config")
                env_pi["PATH"] = f"{self.sb.bin_dir}:{env_pi['PATH']}"
                env_pi.pop("IPKG_INSTROOT", None)
                env_pi.pop("IPKG_NO_SCRIPT", None)

                # Run in AP mode
                r_pi_ap = subprocess.run(["sh", str(pi_file)], env=env_pi, capture_output=True, text=True, timeout=15)
                self.assertEqual(r_pi_ap.returncode, 0, f"{label} postinst failed in AP mode: {r_pi_ap.stderr}")

                for rel in apk_new_targets:
                    self.assertFalse((froot / f"{rel}.apk-new").exists(), f"{label} left {rel}.apk-new unpromoted")
                    self.assertEqual(
                        (froot / rel).read_text(encoding="utf-8"),
                        "PROMOTED_NEW\n",
                        f"{label} did not promote {rel}.apk-new",
                    )
                self.assertTrue(third_party_new.is_file(), f"{label} touched third-party sysctl .apk-new!")
                self.assertFalse((froot / "etc/config/equipe_dashboard.apk-new").exists())

                ap_actions = th_log.read_text(encoding="utf-8").splitlines() if th_log.exists() else []
                self.assertIn("stop", ap_actions, f"{label}: AP mode must stop equipe-traffic-history")
                self.assertIn("disable", ap_actions, f"{label}: AP mode must disable equipe-traffic-history")
                self.assertNotIn("enable", ap_actions, f"{label}: AP mode must NOT enable equipe-traffic-history")
                self.assertNotIn("restart", ap_actions, f"{label}: AP mode must NOT restart equipe-traffic-history")

                # Switch to Router mode and re-run -> must enable & restart
                th_log.unlink(missing_ok=True)
                (froot / "etc/config/equipe_dashboard").write_text(
                    "config settings 'main'\n\toption network_mode 'router'\n",
                    encoding="utf-8",
                )
                r_pi_rtr = subprocess.run(["sh", str(pi_file)], env=env_pi, capture_output=True, text=True, timeout=15)
                self.assertEqual(r_pi_rtr.returncode, 0, f"{label} postinst failed in Router mode: {r_pi_rtr.stderr}")
                rtr_actions = th_log.read_text(encoding="utf-8").splitlines() if th_log.exists() else []
                self.assertIn("enable", rtr_actions, f"{label}: Router mode must enable equipe-traffic-history")
                self.assertIn("restart", rtr_actions, f"{label}: Router mode must restart equipe-traffic-history")


if __name__ == "__main__":
    unittest.main(verbosity=2)
