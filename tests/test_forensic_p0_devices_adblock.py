#!/usr/bin/env python3
"""
Forensic Audit P0/P1/P2 TDD Regression Suite — Devices, AdBlock/DNS & NetWatch Daemon (#290 / #297).

Covers:
- P0-1 (devices.sh): flush_stale_leases ARP 0x0 probing, post-ping ARP 0x2/0x6 re-read (Windows ICMP
  firewall), IPv6 neighbor (REACHABLE/STALE/DELAY), usteer Multi-AP remote_hosts, multi-MAC `list mac`
  static reservations, ARK_ROOT `-c` isolation, and protection of ipv6_allowed (0 and 1), saved_v4_ip,
  saved_ip_protocol, dmz.mac, plus `*:dual|*:dual_stack` cleanup.
- P1-8c (devices.sh): _ark_sync_dns_intercept_bypass delegates to _adblock_sync_dns_bypass and avoids
  creating 10-ark-dns-bypass.nft when dns_intercept=0.
- P1-8a/b, P1-10c, P2-3 (adblock.sh): 16 MB cap on safebrowsing/safesearch/parental sub-caches,
  $_agh_c_mb propagation in adblock_enable, querylog.file_enabled: false migration on existing YAMLs,
  legacy cleartext adguard_pass scrubbing, SC2195 fix, and IPv6 upstream suppression under allservers=1
  when no global IPv6 default route is active.
- P1-9, P2-2a (ark-netwatchd.uc): refresh_wan_and_sqm resolves default_route_from_proc(null) (br-lan)
  instead of dead network.wan in AP/all_lan modes, and restricts 5-min periodic snapshot flush to USB
  tier (6h = 21600 ticks on internal Flash, preserving graceful_shutdown).
"""
import json
import os
import re
import stat
import subprocess
import sys
import unittest
from pathlib import Path

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
REPO_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from test_harness import RouterSandbox


def _make_exec(path: Path, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


def _extract_yaml_section(yaml_text: str, section: str) -> str:
    lines = yaml_text.splitlines()
    in_sec = False
    out = []
    for line in lines:
        if re.match(r"^[^ \t#][^:]*:", line):
            in_sec = line.startswith(f"{section}:")
            continue
        if in_sec:
            out.append(line)
    return "\n".join(out)


class TestForensicP0DevicesAdblockNetwatch(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_p0_1_flush_stale_leases_arp0x0_win_firewall_v6neigh_usteer_and_multimac(self):
        """P0-1: flush_stale_leases probes ARP 0x0, re-reads post-ping ARP + ip -6 neigh, checks usteer & preserves static multi-MACs."""
        arp_path = self.root / "proc/net/arp"
        arp_path.parent.mkdir(parents=True, exist_ok=True)
        arp_path.write_text(
            "IP address       HW type     Flags       HW address            Mask     Device\n"
            "192.168.73.11    0x1         0x0         aa:bb:cc:dd:ee:01     *        br-lan\n"
            "192.168.73.12    0x1         0x0         aa:bb:cc:dd:ee:02     *        br-lan\n"
            "192.168.73.15    0x1         0x0         aa:bb:cc:dd:ee:05     *        br-lan\n"
            "192.168.73.16    0x1         0x0         11:22:33:44:55:05     *        br-lan\n"
            "192.168.73.99    0x1         0x0         aa:bb:cc:dd:ee:99     *        br-lan\n",
            encoding="utf-8",
        )

        _make_exec(Path(self.sb.bin_dir) / "iw", "#!/bin/sh\nexit 0\n")
        _make_exec(Path(self.sb.bin_dir) / "iwinfo", "#!/bin/sh\nexit 1\n")

        # Mock ping:
        # - .11 (sleeping phone with 0x0 ARP): answers ICMP (exit 0)
        # - .12 (Windows PC with ICMP firewall): drops ICMP (exit 1) but answers ARP L2 -> updates 0x0 to 0x2!
        # - all others: exit 1
        _make_exec(
            Path(self.sb.bin_dir) / "ping",
            f"""#!/bin/sh
last=""
for a in "$@"; do last="$a"; done
case "$last" in
    192.168.73.11)
        exit 0
        ;;
    192.168.73.12)
        sed -i.bak 's/192.168.73.12    0x1         0x0/192.168.73.12    0x1         0x2/' "{arp_path}" 2>/dev/null || true
        rm -f "{arp_path}.bak" 2>/dev/null || true
        exit 1
        ;;
esac
exit 1
""",
        )

        # Mock ip -6 neigh: .13 (aa:bb:cc:dd:ee:03) is STALE in IPv6 ND table; .99 is FAILED
        _make_exec(
            Path(self.sb.bin_dir) / "ip",
            """#!/bin/sh
if [ "$1" = "-6" ] && [ "$2" = "neigh" ]; then
    printf 'fe80::13 dev br-lan lladdr aa:bb:cc:dd:ee:03 STALE\\n'
    printf 'fe80::99 dev br-lan lladdr aa:bb:cc:dd:ee:99 FAILED\\n'
    exit 0
fi
exit 0
""",
        )

        # Mock ubus call usteer remote_hosts: .14 (aa:bb:cc:dd:ee:04) is associated on satellite AP 73.10
        _make_exec(
            Path(self.sb.bin_dir) / "ubus",
            """#!/bin/sh
case "$*" in
    *"usteer remote_hosts"*)
        printf '{"192.168.73.10":{"id":1001,"clients":["aa:bb:cc:dd:ee:04"]}}\\n'
        exit 0
        ;;
esac
printf '{}\\n'
exit 0
""",
        )

        # Configure multi-MAC `list mac` static DHCP host in /etc/config/dhcp
        self.sb.run_sh(
            "uci set dhcp.hmulti=host\n"
            "uci add_list dhcp.hmulti.mac='aa:bb:cc:dd:ee:05'\n"
            "uci add_list dhcp.hmulti.mac='11:22:33:44:55:05'\n"
            "uci set dhcp.hmulti.ip='192.168.73.15'\n"
            "uci commit dhcp\n"
        )
        self.sb.uci_set("equipe_devices.dev_multi2=device")
        self.sb.uci_set("equipe_devices.dev_multi2.mac=11:22:33:44:55:05")

        leases = self.root / "tmp/dhcp.leases"
        leases.parent.mkdir(parents=True, exist_ok=True)
        leases.write_text(
            "1700000000 aa:bb:cc:dd:ee:01 192.168.73.11 android-doze *\n"
            "1700000000 aa:bb:cc:dd:ee:02 192.168.73.12 win11-pc *\n"
            "1700000000 aa:bb:cc:dd:ee:03 192.168.73.13 ipv6-client *\n"
            "1700000000 aa:bb:cc:dd:ee:04 192.168.73.14 satellite-sta *\n"
            "1700000000 aa:bb:cc:dd:ee:05 192.168.73.15 dock-mac1 *\n"
            "1700000000 11:22:33:44:55:05 192.168.73.16 dock-mac2 *\n"
            "1700000000 aa:bb:cc:dd:ee:99 192.168.73.99 truly-offline *\n",
            encoding="utf-8",
        )

        res = self.sb.run_control("flush-stale-leases")
        self.assertEqual(res.returncode, 0, res.stderr)
        out = json.loads(res.stdout)
        rem = leases.read_text(encoding="utf-8")

        self.assertIn("aa:bb:cc:dd:ee:01", rem, "Sleeping phone (ARP 0x0) that answered ping was wrongly purged!")
        self.assertIn("aa:bb:cc:dd:ee:02", rem, "Windows PC (ICMP blocked, post-ping ARP 0x2) was wrongly purged!")
        self.assertIn("aa:bb:cc:dd:ee:03", rem, "IPv6 STALE neighbor was wrongly purged!")
        self.assertIn("aa:bb:cc:dd:ee:04", rem, "usteer remote_hosts satellite client was wrongly purged!")
        self.assertIn("aa:bb:cc:dd:ee:05", rem, "Static DHCP reservation MAC #1 must never be purged from dhcp.leases!")
        self.assertIn("11:22:33:44:55:05", rem, "Multi-MAC `list mac` reservation MAC #2 must never be purged!")
        self.assertNotIn("aa:bb:cc:dd:ee:99", rem, "Genuinely dead lease was not purged!")
        self.assertEqual(out["purged_leases"], 1)
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_multi2"), "device", "Multi-MAC static host deleted from equipe_devices!")

    def test_02_p0_1_equipe_devices_whitelist_ipv6_allowed_saved_dmz_and_ark_root_uci(self):
        """P0-1: Protects ipv6_allowed (0 & 1), saved_v4_ip, saved_ip_protocol, dmz.mac; purges bare dual_stack; honors ARK_ROOT -c."""
        _make_exec(Path(self.sb.bin_dir) / "iw", "#!/bin/sh\nexit 0\n")
        _make_exec(Path(self.sb.bin_dir) / "iwinfo", "#!/bin/sh\nexit 1\n")
        _make_exec(Path(self.sb.bin_dir) / "ping", "#!/bin/sh\nexit 1\n")
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/arp").write_text(
            "IP address HW type Flags HW address Mask Device\n", encoding="utf-8"
        )
        (self.root / "tmp/dhcp.leases").write_text("", encoding="utf-8")

        self.sb.uci_set("equipe_dashboard.dmz=dmz")
        self.sb.uci_set("equipe_dashboard.dmz.mac=aa:bb:cc:dd:ee:88")

        # 1. ipv6_allowed=0 (IPv6 blocked in dual_stack, no other custom field)
        self.sb.uci_set("equipe_devices.dev_v6blk=device")
        self.sb.uci_set("equipe_devices.dev_v6blk.mac=AA:BB:CC:DD:EE:81")
        self.sb.uci_set("equipe_devices.dev_v6blk.ipv6_allowed=0")

        # 2. ipv6_allowed=1 (IPv6 allowed in selective, no other custom field)
        self.sb.uci_set("equipe_devices.dev_v6alw=device")
        self.sb.uci_set("equipe_devices.dev_v6alw.mac=AA:BB:CC:DD:EE:82")
        self.sb.uci_set("equipe_devices.dev_v6alw.ipv6_allowed=1")

        # 3. saved_v4_ip
        self.sb.uci_set("equipe_devices.dev_sv4=device")
        self.sb.uci_set("equipe_devices.dev_sv4.mac=AA:BB:CC:DD:EE:83")
        self.sb.uci_set("equipe_devices.dev_sv4.saved_v4_ip=192.168.73.83")

        # 4. saved_ip_protocol=dual_stack
        self.sb.uci_set("equipe_devices.dev_sproto=device")
        self.sb.uci_set("equipe_devices.dev_sproto.mac=AA:BB:CC:DD:EE:84")
        self.sb.uci_set("equipe_devices.dev_sproto.saved_ip_protocol=dual_stack")

        # 5. DMZ target MAC
        self.sb.uci_set("equipe_devices.dev_dmz=device")
        self.sb.uci_set("equipe_devices.dev_dmz.mac=AA:BB:CC:DD:EE:88")

        # 6. Unconfigured device with only ip_protocol=dual_stack (must be treated like *:dual and purged)
        self.sb.uci_set("equipe_devices.dev_dual_bare=device")
        self.sb.uci_set("equipe_devices.dev_dual_bare.mac=AA:BB:CC:DD:EE:89")
        self.sb.uci_set("equipe_devices.dev_dual_bare.ip_protocol=dual_stack")

        # Run flush_stale_leases with UCI_CONFIG_DIR unset so only ARK_ROOT `-c` can locate configs
        res = self.sb.run_sh(
            'unset UCI_CONFIG_DIR\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/devices.sh"\n'
            'flush_stale_leases\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        out = json.loads(res.stdout)

        self.assertEqual(self.sb.uci_get("equipe_devices.dev_v6blk"), "device", "ipv6_allowed=0 device was deleted!")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_v6alw"), "device", "ipv6_allowed=1 device was deleted!")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_sv4"), "device", "saved_v4_ip device was deleted!")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_sproto"), "device", "saved_ip_protocol device was deleted!")
        self.assertEqual(self.sb.uci_get("equipe_devices.dev_dmz"), "device", "DMZ target device was deleted!")
        self.assertIsNone(self.sb.uci_get("equipe_devices.dev_dual_bare"), "Bare ip_protocol=dual_stack orphan was not purged!")
        self.assertEqual(out["purged_devices"], 1)

    def test_03_p1_8c_dns_intercept_bypass_delegation_respects_dns_intercept_zero(self):
        """P1-8c: _ark_sync_dns_intercept_bypass delegates to _adblock_sync_dns_bypass and never writes .nft when dns_intercept=0."""
        dst_nft = self.root / "usr/share/nftables.d/chain-pre/dstnat_lan/10-ark-dns-bypass.nft"
        fwd_nft = self.root / "usr/share/nftables.d/chain-pre/forward_lan/10-ark-dns-bypass.nft"

        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_intercept=0")

        r_save0 = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:31", "PC-CustomDNS", "automatic", "",
            "0", "CS0", "default", "0", "0", "0", "default", "0", "0", "", "1", "1", "9.9.9.9", "0"
        )
        self.assertEqual(r_save0.returncode, 0, r_save0.stderr)
        self.assertFalse(dst_nft.exists(), "10-ark-dns-bypass.nft must NOT be created when dns_intercept=0!")
        self.assertFalse(fwd_nft.exists(), "forward_lan 10-ark-dns-bypass.nft must NOT be created when dns_intercept=0!")

        # Enable dns_intercept=1 -> device-save now delegates and creates deduplicated bypass .nft
        self.sb.uci_set("equipe_perf.settings.dns_intercept=1")
        self.sb.uci_set("firewall.dns_intercept_udp=redirect")
        self.sb.uci_set("firewall.dns_intercept_udp.enabled=1")
        r_save1 = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:31", "PC-CustomDNS", "automatic", "",
            "0", "CS0", "default", "0", "0", "0", "default", "0", "0", "", "1", "1", "9.9.9.9", "0"
        )
        self.assertEqual(r_save1.returncode, 0, r_save1.stderr)
        self.assertTrue(dst_nft.is_file(), "10-ark-dns-bypass.nft must be created when dns_intercept=1!")
        self.assertIn("aa:bb:cc:dd:ee:31", dst_nft.read_text(encoding="utf-8"))

    def test_04_p1_8ab_adguard_subcache_16mb_cap_ram_sizing_querylog_and_pass_scrub(self):
        """P1-8a/b & P2-5: AdGuard sub-caches capped at 16 MB, _agh_c_mb passed on enable, querylog.file_enabled: false migrated, cleartext adguard_pass scrubbed."""
        _make_exec(self.root / "usr/bin/AdGuardHome", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/adguardhome", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/dnsmasq", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/firewall", "#!/bin/sh\nexit 0\n")
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/tcp").write_text(
            "  sl  local_address rem_address   st\n   0: 0100007F:14D7 00000000:0000 0A\n",
            encoding="utf-8",
        )
        # 512 MB RAM router -> _agh_c_mb must be 32 MB (33554432), sub-caches must be 16 MB (16777216)
        (self.root / "proc/meminfo").write_text("MemTotal:         524288 kB\n", encoding="utf-8")
        _make_exec(Path(self.sb.bin_dir) / "pgrep", "#!/bin/sh\necho 4242\nexit 0\n")

        # Seed legacy cleartext adguard_pass alongside an already saved adguard_pass_hash
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.adguard_pass=PlainTextLeak123")
        self.sb.uci_set("equipe_perf.settings.adguard_pass_hash=$2y$10$abcdefghijklmnopqrstuuABCDEFGHIJKLMNOPQRSTUVWXYZ01234")

        res_en = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_enable local\n'
        )
        self.assertEqual(res_en.returncode, 0, res_en.stderr)
        yaml_path = self.root / "etc/adguardhome/adguardhome.yaml"
        txt1 = yaml_path.read_text(encoding="utf-8")
        self.assertIn("cache_size: 33554432", _extract_yaml_section(txt1, "dns"))
        flt1 = _extract_yaml_section(txt1, "filtering")
        self.assertIn("safebrowsing_cache_size: 16777216", flt1)
        self.assertIn("safesearch_cache_size: 16777216", flt1)
        self.assertIn("parental_cache_size: 16777216", flt1)
        self.assertIsNone(self.sb.uci_get("equipe_perf.settings.adguard_pass"), "Legacy cleartext adguard_pass was not scrubbed when hash existed!")

        # Direct adblock_configure local 64 -> main cache 64 MB, sub-caches still capped at 16 MB (never 4x64=256 MB!)
        res_cfg = self.sb.run_control("adblock-configure", "local", "64", "1", "1", "1")
        self.assertEqual(res_cfg.returncode, 0, res_cfg.stderr)
        txt2 = yaml_path.read_text(encoding="utf-8")
        self.assertIn("cache_size: 67108864", _extract_yaml_section(txt2, "dns"))
        flt2 = _extract_yaml_section(txt2, "filtering")
        self.assertIn("safebrowsing_cache_size: 16777216", flt2)
        self.assertIn("safesearch_cache_size: 16777216", flt2)
        self.assertIn("parental_cache_size: 16777216", flt2)

        # Pre-existing YAML with querylog file_enabled: true must migrate to file_enabled: false on adblock_enable
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=0")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=0")
        yaml_path.write_text(
            "schema_version: 29\n"
            "http:\n"
            "  address: 127.0.0.1:3000\n"
            "dns:\n"
            "  port: 5335\n"
            "filtering:\n"
            "  filtering_enabled: true\n"
            "querylog:\n"
            "  enabled: true\n"
            "  file_enabled: true\n"
            "  interval: 24h\n"
            "users: []\n",
            encoding="utf-8",
        )
        res_mig = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_enable local\n'
        )
        self.assertEqual(res_mig.returncode, 0, res_mig.stderr)
        qlog_sec = _extract_yaml_section(yaml_path.read_text(encoding="utf-8"), "querylog")
        self.assertIn("file_enabled: false", qlog_sec)
        self.assertNotIn("file_enabled: true", qlog_sec)

        # Re-inject cleartext adguard_pass and run adblock-disable -> must scrub adguard_pass
        self.sb.run_sh("uci -q delete equipe_perf.settings.adguard_pass_hash; uci set equipe_perf.settings.adguard_pass='ResidualSecret'; uci commit equipe_perf")
        res_dis = self.sb.run_control("adblock-disable")
        self.assertEqual(res_dis.returncode, 0, res_dis.stderr)
        self.assertIsNone(self.sb.uci_get("equipe_perf.settings.adguard_pass"), "Cleartext adguard_pass survived adblock-disable!")

    def test_05_p1_10c_allservers_anti_flood_ipv6_upstream_guard(self):
        """P1-10c: Under allservers=1, direct IPv6 upstreams are omitted from dnsmasq when no global IPv6 default route is active."""
        _make_exec(self.root / "etc/init.d/dnsmasq", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/firewall", "#!/bin/sh\nexit 0\n")
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)

        # 1. Boot state before wan6 comes up: /proc/net/ipv6_route has ONLY loopback reject route (no global default route)
        (self.root / "proc/net/ipv6_route").write_text(
            "00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000001 00200200 lo\n",
            encoding="utf-8",
        )
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_doh_enabled=0")
        self.sb.uci_set("equipe_perf.settings.dns_allservers=1")
        self.sb.uci_set("equipe_perf.settings.dns_servers=2606:4700:4700::1111 8.8.8.8 2001:4860:4860::8888")

        res_no_v6 = self.sb.run_control("adblock-disable")
        self.assertEqual(res_no_v6.returncode, 0, res_no_v6.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.@dnsmasq[0].allservers"), "1")
        srvs_no_v6 = (self.sb.uci_get("dhcp.@dnsmasq[0].server") or "").split()
        self.assertNotIn("2606:4700:4700::1111", srvs_no_v6, "IPv6 upstream added with allservers=1 while wan6 default route is down!")
        self.assertNotIn("2001:4860:4860::8888", srvs_no_v6, "Google IPv6 upstream added with allservers=1 while wan6 default route is down!")
        self.assertTrue(len(srvs_no_v6) >= 1 and all(":" not in s for s in srvs_no_v6), f"Expected clean IPv4 upstreams, got {srvs_no_v6}")
        # User's saved preference in equipe_perf must NOT lose IPv6 servers
        self.assertIn("2606:4700:4700::1111", self.sb.uci_get("equipe_perf.settings.dns_servers") or "")

        # 2. wan6 comes up: active global IPv6 default route on pppoe-wan (RTF_UP = 0x00050003)
        (self.root / "proc/net/ipv6_route").write_text(
            "00000000000000000000000000000000 00 2804014d000100000000000000000000 40 fe80000000000000021122fffe334455 00000200 00000001 00000000 00050003 pppoe-wan\n",
            encoding="utf-8",
        )
        res_with_v6 = self.sb.run_control("adblock-disable")
        self.assertEqual(res_with_v6.returncode, 0, res_with_v6.stderr)
        srvs_with_v6 = (self.sb.uci_get("dhcp.@dnsmasq[0].server") or "").split()
        self.assertIn("2606:4700:4700::1111", srvs_with_v6, "IPv6 upstream missing even when active global IPv6 default route exists!")

    def test_06_p1_9_p2_2a_netwatchd_uc_ap_route_fallback_and_6h_flash_cadence(self):
        """P1-9 & P2-2a: ark-netwatchd.uc binds br-lan/uplink when network.wan is inactive, and uses 6h persist cadence on internal Flash."""
        uc_path = Path(REPO_DIR) / "root/usr/lib/ark/ark-netwatchd.uc"
        self.assertTrue(uc_path.is_file())
        self.assertEqual(stat.S_IMODE(uc_path.stat().st_mode), 0o755)
        uc_src = uc_path.read_text(encoding="utf-8")

        # [AL-ARK-032] Ensure zero forbidden POSIX regcomp escapes inside regex literals
        for rx_lit in re.findall(r"(?<=[=(\[,!&|?:])\s*/(?![/*])(?:\\.|[^/\n])+/[gims]*", uc_src):
            self.assertNotIn(r"\x00", rx_lit)
            self.assertNotIn("(?", rx_lit)
            self.assertNotIn(r"[\s", rx_lit)

        m_fn = re.search(r"function refresh_wan_and_sqm\(\)\s*\{.*?\n\}", uc_src, re.S)
        self.assertIsNotNone(m_fn, "refresh_wan_and_sqm() not found in ark-netwatchd.uc")

        # Extract the periodic persist flush block from collect_tick
        m_tick = re.search(r"if\s*\(dirty_ram.*?schedule_next_tick\(t_start\);", uc_src, re.S)
        self.assertIsNotNone(m_tick, "collect_tick persist flush block not found")

        fn_js = m_fn.group(0)
        fn_js = re.sub(r"for\s*\(\s*let\s+(\w+)\s+in\s+([^)]+)\)", r"for (let \1 of \2)", fn_js)
        fn_js = fn_js.replace("length(", "_ulen(")

        tick_js = m_tick.group(0)

        js_harness = f"""
function _ulen(x) {{ return x ? x.length : 0; }}
function type(x) {{ return Array.isArray(x) ? "array" : (x === null ? "null" : typeof x); }}
function to_int(v, d) {{ const n = parseInt(v, 10); return Number.isNaN(n) ? d : n; }}
function index(s, sub) {{ return String(s).indexOf(sub); }}
function substr(s, start, len) {{ return len === undefined ? String(s).slice(start) : String(s).slice(start, start + len); }}
function trim(s) {{ return String(s || '').trim(); }}
function clock() {{ return [100, 0]; }}
const t_start = [0, 0];

let mockState = {{}};
const fs = {{
  stat: (p) => !!(mockState.sysfs && mockState.sysfs[p]),
  readfile: (p) => (mockState.files && mockState.files[p]) || ""
}};
function read_sys_int(p, def_v) {{
  if (mockState.files && mockState.files[p] !== undefined) return to_int(mockState.files[p], def_v);
  return def_v;
}}
const uci = {{
  cursor: () => ({{
    get_all: (_pkg, sec) => (mockState.uciNet && mockState.uciNet[sec]) || {{}},
    foreach: (_pkg, _type, cb) => {{ for (const q of (mockState.sqm || [])) cb(q); }}
  }})
}};
function ubus_call_safe(obj) {{
  return (mockState.ubus && mockState.ubus[obj]) || null;
}}
function default_route_from_proc(devFilter) {{
  const r = mockState.procRoute;
  if (!r) return null;
  if (devFilter && r.dev !== devFilter) return null;
  return r;
}}

let cfg = {{ wan_iface: "auto" }};
let wan = {{}};
let last_wan_refresh_mono = 0;

{fn_js}

// Scenario 1: AP Satellite / all_lan (network.wan auto=0 / up=false, default route on br-lan via 192.168.73.1, uplink port lan1)
mockState = {{
  ubus: {{
    "network.interface.wan": {{ up: false, device: "wan" }},
    "network.interface.lan": {{ up: true, l3_device: "br-lan", uptime: 900, "ipv4-address": [{{ address: "192.168.73.10" }}] }}
  }},
  uciNet: {{
    wan: {{ proto: "dhcp", device: "wan", auto: "0" }},
    lan: {{ proto: "static", device: "br-lan", gateway: "192.168.73.1" }}
  }},
  procRoute: {{ dev: "br-lan", gw: "192.168.73.1" }},
  files: {{ "/tmp/ark-ap-uplink": "lan1\\n", "/sys/class/net/lan1/carrier": "1\\n" }},
  sysfs: {{ "/sys/class/net/lan1": true, "/sys/class/net/br-lan": true }}
}};
wan = {{}};
refresh_wan_and_sqm();
const apRes = Object.assign({{}}, wan);

// Scenario 2: Active PPPoE router
mockState = {{
  ubus: {{
    "network.interface.wan": {{ up: true, l3_device: "pppoe-wan", uptime: 1200, "ipv4-address": [{{ address: "186.192.1.2" }}], route: [{{ target: "0.0.0.0", nexthop: "186.192.1.1" }}] }}
  }},
  uciNet: {{ wan: {{ proto: "pppoe", device: "eth1" }} }},
  procRoute: {{ dev: "pppoe-wan", gw: "186.192.1.1" }},
  files: {{}},
  sysfs: {{ "/sys/class/net/eth1": true }}
}};
wan = {{}};
refresh_wan_and_sqm();
const pppRes = Object.assign({{}}, wan);

// Scenario 3: Unplugged WAN on primary router (no default route anywhere)
mockState = {{
  ubus: {{ "network.interface.wan": {{ up: false }} }},
  uciNet: {{ wan: {{ proto: "pppoe", device: "eth1" }} }},
  procRoute: null,
  files: {{}},
  sysfs: {{ "/sys/class/net/eth1": true }}
}};
wan = {{}};
refresh_wan_and_sqm();
const downRes = Object.assign({{}}, wan);

// Scenario 4: Persist cadence check (USB 300s vs Internal Flash 21600s)
let flushes = [];
let dirty_ram = false, open_inc = null, tick_count = 0, tier = {{ tier: "high", can_persist: 1, persist_dir: "/etc/ark_netwatch" }};
function flush_ram_to_tmpfs() {{}}
function spawn_persist_flush_async() {{ flushes.push(tier.tier + ":" + tick_count); }}
function schedule_next_tick() {{}}
function runTickSim(tierName, canP, t) {{
  tier = {{ tier: tierName, can_persist: canP, persist_dir: tierName === "usb" ? "/mnt/sda1/ark-netwatch" : "/etc/ark_netwatch" }};
  tick_count = t;
  {tick_js}
}}
runTickSim("usb", 1, 300);
runTickSim("high", 1, 300);
runTickSim("mid", 1, 300);
runTickSim("high", 1, 21600);
runTickSim("compact", 0, 21600);

console.log(JSON.stringify({{ apRes, pppRes, downRes, flushes }}));
"""
        proc = subprocess.run(["node", "-e", js_harness], capture_output=True, text=True, check=True)
        data = json.loads(proc.stdout)

        self.assertEqual(data["apRes"]["l3_dev"], "br-lan", f"AP/all_lan bound to dead wan instead of br-lan: {data['apRes']}")
        self.assertEqual(data["apRes"]["gw_ip"], "192.168.73.1")
        self.assertEqual(data["apRes"]["phys_dev"], "lan1")

        self.assertEqual(data["pppRes"]["l3_dev"], "pppoe-wan")
        self.assertEqual(data["pppRes"]["phys_dev"], "eth1")

        self.assertEqual(data["downRes"]["phys_dev"], "eth1", "Primary router with unplugged WAN must still track eth1 carrier!")

        self.assertEqual(
            data["flushes"],
            ["usb:300", "high:21600"],
            f"Expected 5m flush ONLY on usb and 6h flush on internal Flash, got {data['flushes']}",
        )


if __name__ == "__main__":
    unittest.main()
