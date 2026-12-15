#!/usr/bin/env python3
"""
Onda 2 TDD Suite — AdBlock, VPN (ZeroTier/WireGuard), EZSetup e Devices.

Cobertura comportamental real (Zero Falso Positivo) dos 24 P0s do Lote 5A:
- adblock.sh: L5A-P0-02, L5A-P0-03, L5A-P0-04, L5A-P0-06
- vpn.sh: L5A-P0-08, L5A-P0-09, L5A-P0-15
- ezsetup.sh: L5A-P0-201, L5A-P0-209, L5A-P0-210, L5A-P0-212, L5A-P0-213, L5A-P0-216
- devices.sh: L5A-P0-301, L5A-P0-308, L5A-P0-309, L5A-P0-310, L5A-P0-311, L5A-P0-312,
  L5A-P0-313, L5A-P0-314, L5A-P0-315, L5A-P0-316, L5A-P0-317
"""
import json
import os
import signal
import sys
import time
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


class TestOnda2Adblock(unittest.TestCase):
    """L5A-P0-02, L5A-P0-03, L5A-P0-04, L5A-P0-06."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.spy_log = self.root / "tmp/spy.log"
        self.spy_log.parent.mkdir(parents=True, exist_ok=True)
        _make_exec(self.root / "usr/bin/AdGuardHome", "#!/bin/sh\nexit 0\n")
        _make_exec(
            self.root / "etc/init.d/adguardhome",
            f"#!/bin/sh\necho \"adguardhome:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/dnsmasq",
            f"#!/bin/sh\necho \"dnsmasq:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/firewall",
            f"#!/bin/sh\necho \"firewall:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/tcp").write_text(
            "  sl  local_address rem_address   st\n"
            "   0: 0100007F:14D7 00000000:0000 0A\n",
            encoding="utf-8",
        )
        _make_exec(Path(self.sb.bin_dir) / "pgrep", "#!/bin/sh\necho 4242\nexit 0\n")

    def tearDown(self):
        self.sb.cleanup()

    def test_01_l5a_p0_02_dnsmasq_blacklist_no_aaaa_leak_and_legacy_1907(self):
        # Modern OpenWrt 24.10 / dnsmasq 2.90 -> address='/domain/#' (zero AAAA/HTTPS leak)
        _make_exec(
            Path(self.sb.bin_dir) / "dnsmasq",
            "#!/bin/sh\necho 'Dnsmasq version 2.90  Copyright (c) 2000-2024 Simon Kelley'\n",
        )
        self.sb.uci_set("dhcp.@dnsmasq[0].address=/oldbad.com/0.0.0.0")
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_apply_rules "ads.example.com,tracker.test" ""\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        addrs = self.sb.uci_get("dhcp.@dnsmasq[0].address") or ""
        self.assertNotIn("/0.0.0.0", addrs, f"Legacy /0.0.0.0 leaks AAAA/HTTPS: {addrs}")
        self.assertIn("/ads.example.com/#", addrs)
        self.assertIn("/tracker.test/#", addrs)

        # Legacy OpenWrt 19.07 / dnsmasq 2.80 -> address='/domain/' (NXDOMAIN safe on 2.80)
        _make_exec(
            Path(self.sb.bin_dir) / "dnsmasq",
            "#!/bin/sh\necho 'Dnsmasq version 2.80  Copyright (c) 2000-2018 Simon Kelley'\n",
        )
        res_leg = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_apply_rules "legacy.example.com" ""\n'
        )
        self.assertEqual(res_leg.returncode, 0, res_leg.stderr)
        addrs_leg = self.sb.uci_get("dhcp.@dnsmasq[0].address") or ""
        self.assertNotIn("/0.0.0.0", addrs_leg)
        self.assertNotIn("/#", addrs_leg, f"dnsmasq 2.80 rejects /#: {addrs_leg}")
        self.assertIn("/legacy.example.com/", addrs_leg)

        # adblock_restore_dns must clean managed blacklist entries
        res_rst = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_restore_dns\n'
        )
        self.assertEqual(res_rst.returncode, 0, res_rst.stderr)
        addrs_after = self.sb.uci_get("dhcp.@dnsmasq[0].address") or ""
        self.assertNotIn("legacy.example.com", addrs_after)

    def test_02_l5a_p0_03_configure_mode_switch_and_clear_lists(self):
        # Start in local mode with existing blacklist/whitelist
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=1")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=1")
        self.sb.uci_set("equipe_perf.settings.adblock_cloud=0")
        self.sb.uci_set("equipe_perf.settings.custom_blacklist=evil.example.com")
        self.sb.uci_set("equipe_perf.settings.custom_whitelist=good.example.com")
        _make_exec(
            Path(self.sb.bin_dir) / "dnsmasq",
            "#!/bin/sh\necho 'Dnsmasq version 2.90'\n",
        )

        # 1. Switch Local -> Cloud via adblock-configure AND clear both blacklist & whitelist via empty args
        res_cloud = self.sb.run_control(
            "adblock-configure", "cloud", "64", "1", "0", "0",
            "quad9", "25000", "3000", "0", "", "", "", "1"
        )
        self.assertEqual(res_cloud.returncode, 0, res_cloud.stderr)
        spy = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("adguardhome:stop", spy, "Local->Cloud must stop adguardhome")
        self.assertIn("adguardhome:disable", spy, "Local->Cloud must disable adguardhome")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.adblock_cloud"), "1")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.adguard_enabled"), "0")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_blacklist") or "", "")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_whitelist") or "", "")

        # 2. Seed lists again, then call adblock-configure with <10 args -> preserves existing lists
        self.sb.uci_set("equipe_perf.settings.custom_blacklist=keep.example.com")
        self.sb.uci_set("equipe_perf.settings.custom_whitelist=keepwl.example.com")
        res_keep = self.sb.run_control("adblock-configure", "cloud", "64", "1", "0", "0", "quad9")
        self.assertEqual(res_keep.returncode, 0, res_keep.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_blacklist"), "keep.example.com")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_whitelist"), "keepwl.example.com")

        # 3. Explicit __CLEAR__ sentinel clears lists even on direct call
        res_clr = self.sb.run_control(
            "adblock-configure", "cloud", "64", "1", "0", "0",
            "quad9", "25000", "3000", "0", "__CLEAR__", "", "__CLEAR__", "1"
        )
        self.assertEqual(res_clr.returncode, 0, res_clr.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_blacklist") or "", "")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.custom_whitelist") or "", "")

        # 4. Switch Cloud -> Local via adblock-configure: starts AdGuardHome and updates flags
        self.spy_log.write_text("", encoding="utf-8")
        res_loc = self.sb.run_control(
            "adblock-configure", "local", "64", "1", "0", "0",
            "adguard_dns", "25000", "3000", "0", "", "", "", "1"
        )
        self.assertEqual(res_loc.returncode, 0, res_loc.stderr)
        spy2 = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("adguardhome:restart", spy2, "Cloud->Local must start/restart adguardhome")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.adblock_cloud"), "0")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.adguard_enabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.adblock_enabled"), "1")
        self.assertIn("127.0.0.1#5335", self.sb.uci_get("dhcp.@dnsmasq[0].server") or "")

    def test_03_l5a_p0_04_adguard_reactivation_no_circuit_breaker_deadlock(self):
        # Real Circuit Breaker semantics: init script REFUSES to listen on 5335 if
        # adblock_enabled==0 OR adguard_enabled==0 OR user_disabled==1 at restart time!
        tcp_file = self.root / "proc/net/tcp"
        tcp_file.write_text("  sl  local_address rem_address   st\n", encoding="utf-8")
        _make_exec(
            self.root / "etc/init.d/adguardhome",
            f"""#!/bin/sh
if [ "$1" = "restart" ] || [ "$1" = "start" ]; then
    ab="$(uci -q get equipe_perf.settings.adblock_enabled 2>/dev/null)"
    ag="$(uci -q get equipe_perf.settings.adguard_enabled 2>/dev/null)"
    ud="$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)"
    echo "restart:ab=$ab:ag=$ag:ud=$ud" >> "{self.spy_log}"
    if [ "$ab" = "0" ] || [ "$ag" = "0" ] || [ "$ud" = "1" ]; then
        exit 0
    fi
    printf '  sl  local_address rem_address   st\\n   0: 0100007F:14D7 00000000:0000 0A\\n' > "{tcp_file}"
fi
exit 0
""",
        )
        # Simulate previously disabled state (after adblock_disable)
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=0")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=0")
        self.sb.uci_set("equipe_dashboard.adblock=feature")
        self.sb.uci_set("equipe_dashboard.adblock.user_disabled=1")

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_enable local\n'
        )
        self.assertEqual(res.returncode, 0, f"Deadlock reactivating AdGuardHome: {res.stderr}")
        spy = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("restart:ab=1:ag=1:ud=0", spy, f"Flags must be committed BEFORE restart: {spy}")

    def test_04_l5a_p0_06_adblock_enable_cloud_alignment_and_zt_default(self):
        # 1. Unified UI call: [mode=cloud, cacheMb=64, prot=1, par=1, ss=0, prov=adguard_dns, ...]
        res1 = self.sb.run_control(
            "adblock-enable", "cloud", "64", "1", "1", "0",
            "adguard_dns", "25000", "3000"
        )
        self.assertEqual(res1.returncode, 0, res1.stderr)
        srvs1 = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertIn("94.140.14.15", srvs1, f"Parental=1 must select AdGuard Family DNS, got: {srvs1}")

        # 2. Legacy positional Cloud call: [mode=cloud, prov=adguard_dns, prot=1, par=1, ss=0, prov=adguard_dns, ...]
        self.sb.uci_set("dhcp.@dnsmasq[0].server=")
        res2 = self.sb.run_control(
            "adblock-enable", "cloud", "adguard_dns", "1", "1", "0",
            "adguard_dns", "25000", "3000"
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        srvs2 = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertIn("94.140.14.15", srvs2, f"Legacy cloud call parental=1 must select Family DNS, got: {srvs2}")

        # 3. Local mode omitting arg 9 (zt_access) must default to 0, NOT 1
        res3 = self.sb.run_control("adblock-enable", "local", "64", "1", "0", "0", "adguard_dns", "25000", "3000")
        self.assertEqual(res3.returncode, 0, res3.stderr)
        self.assertEqual(
            self.sb.uci_get("equipe_perf.settings.adblock_zerotier_access"),
            "0",
            "Default zt_access in adblock_enable local must be 0",
        )


class TestOnda2Vpn(unittest.TestCase):
    """L5A-P0-08, L5A-P0-09, L5A-P0-15."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.spy_log = self.root / "tmp/vpn_spy.log"
        self.spy_log.parent.mkdir(parents=True, exist_ok=True)
        _make_exec(
            Path(self.sb.bin_dir) / "zerotier-cli",
            "#!/bin/sh\necho '200 info deadbeef01 1.14.0 ONLINE'\nexit 0\n",
        )
        _make_exec(
            Path(self.sb.bin_dir) / "pidof",
            "#!/bin/sh\necho 1234\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/zerotier",
            f"#!/bin/sh\necho \"zerotier:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/firewall",
            f"#!/bin/sh\necho \"firewall:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            Path(self.sb.bin_dir) / "wg",
            f"""#!/bin/sh
echo "wg:$*" >> "{self.spy_log}"
case "$1" in
    genkey) echo "cHJpdmF0ZWtleTAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE=" ;;
    pubkey) echo "cHVibGlja2V5MDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTI=" ;;
    genpsk) echo "cHNrMDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTIzNDU2Nzg=" ;;
    show) exit 0 ;;
    set) exit 0 ;;
esac
exit 0
""",
        )
        _make_exec(
            Path(self.sb.bin_dir) / "ifup",
            f"#!/bin/sh\necho \"ifup:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            Path(self.sb.bin_dir) / "ip",
            f"#!/bin/sh\necho \"ip:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )

    def tearDown(self):
        self.sb.cleanup()

    def test_05_l5a_p0_08_zerotier_enable_preserves_global_over_sample_config(self):
        # OpenWrt <=23.05 upgrade leaves sample_config BEFORE global
        zt_cfg = self.root / "etc/config/zerotier"
        zt_cfg.write_text(
            "config zerotier 'sample_config'\n"
            "\toption enabled '0'\n"
            "\toption secret 'abc123secret'\n"
            "\tlist join '8056c2e21c000001'\n\n"
            "config zerotier 'global'\n"
            "\toption enabled '0'\n",
            encoding="utf-8",
        )
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/vpn.sh"\n'
            'zerotier_enable\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("zerotier.global"), "zerotier", "zerotier.global was deleted!")
        self.assertEqual(self.sb.uci_get("zerotier.global.enabled"), "1")
        self.assertIsNone(self.sb.uci_get("zerotier.sample_config"))
        self.assertIn("8056c2e21c000001", self.sb.uci_get("zerotier.global.join") or "")
        self.assertEqual(self.sb.uci_get("zerotier.global.secret"), "abc123secret")

    def test_06_l5a_p0_09_wireguard_peer_add_ipv6_validation_overflow_live_set(self):
        # Seed wg0 IPv4-only server and UP netdev
        wg_dir = self.root / "etc/wireguard"
        wg_dir.mkdir(parents=True, exist_ok=True)
        (wg_dir / "server_private.key").write_text("c2VydmVycHJpdjAxMjM0NTY3ODkwMTIzNDU2Nzg5MDE=\n", encoding="utf-8")
        (wg_dir / "server_public.key").write_text("c2VydmVycHViMDEyMzQ1Njc4OTAxMjM0NTY3ODkwMTI=\n", encoding="utf-8")
        (self.root / "sys/class/net/wg0").mkdir(parents=True, exist_ok=True)
        self.sb.uci_set("network.wg0=interface")
        self.sb.uci_set("network.wg0.proto=wireguard")
        self.sb.uci_set("network.wg0.listen_port=51820")
        self.sb.uci_set("network.wg0.addresses=10.14.0.1/24")

        # (a) IPv4-only wg0 -> must NOT emit fake IPv6 ULA or IPv6 DNS or ::/0, and must NOT call ifup wg0
        res1 = self.sb.run_control("wireguard-peer-add", "PhoneV4", "", "vpn.example.com", "full")
        self.assertEqual(res1.returncode, 0, res1.stderr)
        data1 = json.loads(res1.stdout)
        conf1 = data1["conf"]
        self.assertNotIn("fddd:dd40:a110", conf1, f"Phantom IPv6 ULA leaked on IPv4-only wg0:\n{conf1}")
        self.assertNotIn("2606:4700:4700::1111", conf1)
        self.assertNotIn("::/0", conf1)
        spy1 = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("wg:set wg0 peer", spy1)
        self.assertNotIn("ifup:wg0", spy1, "Must apply live via wg set without dropping peers via ifup wg0")

        # (b) Validation: bad req_ip and bad custom_endpoint rejected
        for bad_ip in ("10.14.0.5/24", "10.14.0.255", "10.14.0.0", "not_an_ip"):
            r_bad_ip = self.sb.run_control("wireguard-peer-add", "BadIP", bad_ip, "vpn.example.com", "full")
            self.assertNotEqual(r_bad_ip.returncode, 0, f"Invalid req_ip {bad_ip} was accepted")
        for bad_ep in ("evil;rm", "1.2.3.4:99999", "host\nInject=1", "bad host"):
            r_bad_ep = self.sb.run_control("wireguard-peer-add", "BadEP", "", bad_ep, "full")
            self.assertNotEqual(r_bad_ep.returncode, 0, f"Invalid endpoint {bad_ep} was accepted")

        # (c) Dual-stack wg0 with ULA IPv6 -> emits IPv6 ULA/DNS AND adds IPv6 to server allowed_ips
        self.sb.uci_set("network.wg0.addresses=10.14.0.1/24")
        self.sb.run_sh("uci add_list network.wg0.addresses='fddd:dd40:a110::1/64' && uci commit network")
        self.spy_log.write_text("", encoding="utf-8")
        res2 = self.sb.run_control("wireguard-peer-add", "PhoneDual", "10.14.0.10", "vpn.example.com:51820", "full")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        data2 = json.loads(res2.stdout)
        self.assertIn("fddd:dd40:a110::10/64", data2["conf"])
        self.assertIn("2606:4700:4700::1111", data2["conf"])
        self.assertIn("::/0", data2["conf"])
        net_show = self.sb.run_sh("uci show network").stdout
        self.assertIn("fddd:dd40:a110::10/128", net_show, f"Server peer missing IPv6 allowed_ips: {net_show}")
        spy2 = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("10.14.0.10/32,fddd:dd40:a110::10/128", spy2)
        self.assertNotIn("ifup:wg0", spy2)

        # (d) Overflow >254: populate hosts 2..254 -> must fail cleanly, never generate .255/.256
        net_file = self.root / "etc/config/network"
        extra_peers = []
        for h in range(2, 255):
            extra_peers.append(
                f"config wireguard_wg0 'p_{h}'\n"
                f"\toption description 'peer-{h}'\n"
                f"\toption public_key 'pk_{h}'\n"
                f"\tlist allowed_ips '10.14.0.{h}/32'\n"
            )
        with open(net_file, "a", encoding="utf-8") as fh:
            fh.write("\n" + "\n".join(extra_peers))
        res_full = self.sb.run_control("wireguard-peer-add", "OverflowPeer", "", "vpn.example.com", "full")
        self.assertNotEqual(res_full.returncode, 0, "Subnet exhaustion >254 must fail instead of assigning .255/.256")
        self.assertNotIn("10.14.0.255", res_full.stdout)
        self.assertNotIn("10.14.0.256", res_full.stdout)

    def test_07_l5a_p0_15_wireguard_peer_delete_allows_base64_slash_blocks_traversal(self):
        # RFC 4648 §4 WireGuard Base64 public key containing '/'
        pk_with_slash = "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789+/aBcDe="
        self.assertEqual(len(pk_with_slash), 44)
        (self.root / "sys/class/net/wg0").mkdir(parents=True, exist_ok=True)
        clients_dir = self.root / "etc/wireguard/clients"
        clients_dir.mkdir(parents=True, exist_ok=True)
        (clients_dir / "LaptopSlash.conf").write_text("[Interface]\nPrivateKey = x\n", encoding="utf-8")

        self.sb.uci_set("network.wg0=interface")
        self.sb.uci_set("network.wg0.proto=wireguard")
        self.sb.uci_set("network.peer_slash=wireguard_wg0")
        self.sb.uci_set("network.peer_slash.description=LaptopSlash")
        self.sb.uci_set(f"network.peer_slash.public_key={pk_with_slash}")
        self.sb.uci_set("network.peer_slash.allowed_ips=10.14.0.7/32")

        # QR lookup by Base64 key containing '/' must succeed
        res_qr = self.sb.run_control("wireguard-peer-qr", pk_with_slash)
        self.assertEqual(res_qr.returncode, 0, f"wireguard-peer-qr rejected valid Base64 key with '/': {res_qr.stderr}")
        self.assertTrue(json.loads(res_qr.stdout).get("ok"))

        # Delete by Base64 key containing '/' must succeed WITHOUT calling ifup wg0
        self.spy_log.write_text("", encoding="utf-8")
        res_del = self.sb.run_control("wireguard-peer-delete", pk_with_slash)
        self.assertEqual(res_del.returncode, 0, f"wireguard-peer-delete rejected valid Base64 key with '/': {res_del.stderr}")
        self.assertIsNone(self.sb.uci_get("network.peer_slash"))
        self.assertFalse((clients_dir / "LaptopSlash.conf").exists())
        spy = self.spy_log.read_text(encoding="utf-8")
        self.assertIn(f"wg:set wg0 peer {pk_with_slash} remove", spy)
        self.assertNotIn("ifup:wg0", spy)

        # Path traversal and non-Base64 slashes MUST still be rejected
        for bad in ("../../etc/passwd", "../wgclient", "foo/bar", "a..b"):
            r_bad = self.sb.run_control("wireguard-peer-delete", bad)
            self.assertEqual(r_bad.returncode, 2, f"Dangerous target {bad} was not rejected")


class TestOnda2EzSetup(unittest.TestCase):
    """L5A-P0-201, L5A-P0-209, L5A-P0-210, L5A-P0-212, L5A-P0-213, L5A-P0-216."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.spy_log = self.root / "tmp/ez_spy.log"
        self.spy_log.parent.mkdir(parents=True, exist_ok=True)

    def tearDown(self):
        self.sb.cleanup()

    def test_08_l5a_p0_201_cleanup_speedify_residue_safe_no_overlay_no_libs(self):
        # Static safety check: never mutate /overlay/upper or delete shared libraries
        ez_src = (Path(REPO_DIR) / "root/usr/lib/ark/modules/ezsetup.sh").read_text(encoding="utf-8")
        start = ez_src.index("cleanup_speedify_residue()")
        end = ez_src.index("\n}", start) + 2
        fn_body = ez_src[start:end]
        for forbidden in ("/overlay/upper", "libcrypto", "libssl", "libstdc++", "libpcre2", "libcap", "libbz2", "libkeyutils", "/lib/apk/packages"):
            self.assertNotIn(forbidden, fn_body, f"cleanup_speedify_residue must NEVER reference {forbidden}")

        # Seed fake /overlay/upper shared libs (legitimate packages, NO Speedify residue)
        ov_lib = self.root / "overlay/upper/usr/lib"
        ov_lib.mkdir(parents=True, exist_ok=True)
        (ov_lib / "libcrypto.so.3").write_text("shared-lib", encoding="utf-8")
        (ov_lib / "libssl.so.3").write_text("shared-lib", encoding="utf-8")

        res_none = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'c="$(cleanup_installed_count speedify_residue)"\n'
            'cleanup_recommended speedify_residue && rec=1 || rec=0\n'
            'echo "count=$c rec=$rec"\n'
        )
        self.assertEqual(res_none.returncode, 0, res_none.stderr)
        self.assertIn("count=0 rec=0", res_none.stdout, f"Must not recommend cleanup without real residue: {res_none.stdout}")

        # Now seed genuine Speedify-owned residue paths
        sp_tmp = self.root / "tmp/ark-speedify-cache"
        sp_tmp.mkdir(parents=True, exist_ok=True)
        (sp_tmp / "blob").write_text("x", encoding="utf-8")
        sp_etc = self.root / "etc/ark-router/speedify"
        sp_etc.mkdir(parents=True, exist_ok=True)
        (sp_etc / "state").write_text("y", encoding="utf-8")

        res_clean = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'c="$(cleanup_installed_count speedify_residue)"\n'
            'cleanup_recommended speedify_residue && rec=1 || rec=0\n'
            'cleanup_speedify_residue\n'
            'echo "count=$c rec=$rec"\n'
        )
        self.assertEqual(res_clean.returncode, 0, res_clean.stderr)
        self.assertIn("rec=1", res_clean.stdout)
        self.assertFalse(sp_tmp.exists(), "Speedify tmp residue should be removed")
        self.assertFalse(sp_etc.exists(), "Speedify etc residue should be removed")
        self.assertTrue((ov_lib / "libcrypto.so.3").exists(), "Shared lib must NEVER be touched")
        self.assertTrue((ov_lib / "libssl.so.3").exists(), "Shared lib must NEVER be touched")

    def test_09_l5a_p0_209_ez_setup_apply_wan2_section_and_fw_zone_guard(self):
        # Start at step 4 (so Step 5 runs) with NO network.wan2 and NO firewall wan zone
        self.sb.uci_set("equipe_dashboard.setup=ezsetup")
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=4")
        self.sb.uci_set("equipe_dashboard.setup.wan2_enabled=1")
        self.sb.uci_set("equipe_dashboard.setup.wan2_port=lan1")
        self.sb.uci_set("equipe_dashboard.setup.wan2_proto=dhcp")
        self.sb.uci_set("equipe_dashboard.setup.guest_limit_enabled=0")
        self.sb.uci_set("equipe_dashboard.setup.sqm_enabled=0")
        # Empty firewall config -> firewall_wan_zone_section returns ""
        (self.root / "etc/config/firewall").write_text("", encoding="utf-8")
        for svc in ("network", "firewall", "dnsmasq", "sqm", "mwan3"):
            _make_exec(self.root / f"etc/init.d/{svc}", "#!/bin/sh\nexit 0\n")

        # Wrap uci binary to log exact command sequence (real OpenWrt uci UCI_ASSERTs if device set before interface)
        uci_bin = Path(self.sb.bin_dir) / "uci"
        uci_real = Path(self.sb.bin_dir) / "uci_real"
        uci_bin.rename(uci_real)
        uci_log = self.root / "tmp/uci_calls.log"
        _make_exec(
            uci_bin,
            f"#!/bin/sh\necho \"$*\" >> \"{uci_log}\"\nexec \"{uci_real}\" \"$@\"\n",
        )
        res = self.sb.run_control("ez-setup-apply")
        self.assertEqual(res.returncode, 0, res.stderr)
        uci_calls = uci_log.read_text(encoding="utf-8").splitlines()
        idx_iface = next((i for i, l in enumerate(uci_calls) if "set network.wan2=interface" in l), -1)
        idx_dev = next((i for i, l in enumerate(uci_calls) if "set network.wan2.device=lan1" in l), -1)
        self.assertGreaterEqual(idx_iface, 0, f"network.wan2=interface never created: {uci_calls}")
        self.assertGreaterEqual(idx_dev, 0, f"network.wan2.device=lan1 never set: {uci_calls}")
        self.assertLess(idx_iface, idx_dev, "network.wan2=interface MUST be created BEFORE network.wan2.device!")
        self.assertFalse(any("firewall..network" in l for l in uci_calls), "Broken firewall..network call emitted!")
        self.assertEqual(self.sb.uci_get("network.wan2"), "interface")
        self.assertEqual(self.sb.uci_get("network.wan2.device"), "lan1")
        fw_txt = (self.root / "etc/config/firewall").read_text(encoding="utf-8")
        self.assertNotIn("firewall..network", fw_txt)
        self.assertNotIn("option network 'wan2'", fw_txt)

        # Now add a real firewall wan zone and re-run Step 5
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=4")
        self.sb.uci_set("firewall.wan=zone")
        self.sb.uci_set("firewall.wan.name=wan")
        self.sb.uci_set("firewall.wan.network=wan")
        res2 = self.sb.run_control("ez-setup-apply")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertIn("wan2", self.sb.uci_get("firewall.wan.network") or "")

    def test_10_l5a_p0_210_ez_setup_apply_sqm_netdev_guest_tc_order_and_user_disabled(self):
        # Configure PPPoE WAN, SQM manual enabled, guest limit enabled, wan2 disabled, mwan3 user_disabled=1
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth0")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("equipe_dashboard.mwan3=feature")
        self.sb.uci_set("equipe_dashboard.mwan3.user_disabled=1")
        self.sb.uci_set("equipe_dashboard.setup=ezsetup")
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=5")
        self.sb.uci_set("equipe_dashboard.setup.sqm_enabled=1")
        self.sb.uci_set("equipe_dashboard.setup.sqm_strategy=manual")
        self.sb.uci_set("equipe_dashboard.setup.sqm_wan_upload=50000")
        self.sb.uci_set("equipe_dashboard.setup.sqm_wan_download=100000")
        self.sb.uci_set("equipe_dashboard.setup.wan2_enabled=0")
        self.sb.uci_set("equipe_dashboard.setup.guest_limit_enabled=1")
        self.sb.uci_set("equipe_dashboard.setup.guest_upload_kbps=1500")
        self.sb.uci_set("equipe_dashboard.setup.guest_download_kbps=5000")

        for svc in ("network", "firewall", "dnsmasq", "sqm", "mwan3"):
            _make_exec(
                self.root / f"etc/init.d/{svc}",
                f"#!/bin/sh\necho \"{svc}:$*\" >> \"{self.spy_log}\"\nexit 0\n",
            )
        # Spy apply_guest_tc_limit via wrapper function in run_sh
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            f'apply_guest_tc_limit() {{ echo "apply_guest_tc_limit" >> "{self.spy_log}"; return 0; }}\n'
            'handle_ezsetup ez-setup-apply\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        # (a) Real Linux netdev pppoe-wan resolved for SQM, NOT raw "wan"
        self.assertEqual(self.sb.uci_get("sqm.wan1.interface"), "pppoe-wan")
        # (b) apply_guest_tc_limit runs AFTER network reload
        events = self.spy_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("network:reload", events)
        self.assertIn("apply_guest_tc_limit", events)
        self.assertGreater(
            events.index("apply_guest_tc_limit"),
            events.index("network:reload"),
            f"apply_guest_tc_limit must run AFTER network reload, got: {events}",
        )
        # (c) mwan3 must NOT be restarted when user_disabled=1 / wan2_enabled=0
        self.assertNotIn("mwan3:restart", events, f"mwan3 restarted despite user_disabled=1: {events}")

        # (d) With sqm.user_disabled=1 and sqm_enabled=0, sqm must NOT be restarted
        self.spy_log.write_text("", encoding="utf-8")
        self.sb.uci_set("equipe_dashboard.sqm=feature")
        self.sb.uci_set("equipe_dashboard.sqm.user_disabled=1")
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=5")
        self.sb.uci_set("equipe_dashboard.setup.sqm_enabled=0")
        res2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            f'apply_guest_tc_limit() {{ echo "apply_guest_tc_limit" >> "{self.spy_log}"; return 0; }}\n'
            'handle_ezsetup ez-setup-apply\n'
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        events2 = self.spy_log.read_text(encoding="utf-8").splitlines()
        self.assertNotIn("sqm:restart", events2, f"sqm restarted despite user_disabled=1: {events2}")

    def test_11_l5a_p0_212_feature_active_speedtest_checks_real_binary(self):
        # wget & curl exist, speedtest-go does NOT exist
        _make_exec(Path(self.sb.bin_dir) / "wget", "#!/bin/sh\nexit 0\n")
        _make_exec(Path(self.sb.bin_dir) / "curl", "#!/bin/sh\nexit 0\n")
        res_missing = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'feature_active speedtest && echo ACTIVE || echo INACTIVE\n'
        )
        self.assertEqual(res_missing.returncode, 0, res_missing.stderr)
        self.assertIn("INACTIVE", res_missing.stdout, "feature_active speedtest must NOT return true just because wget/curl exist")

        # Install real speedtest-go under ARK_ROOT/tmp/ark-speedtest/speedtest-go -> ACTIVE
        _make_exec(self.root / "tmp/ark-speedtest/speedtest-go", "#!/bin/sh\nexit 0\n")
        res_present = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'feature_active speedtest && echo ACTIVE || echo INACTIVE\n'
        )
        self.assertEqual(res_present.returncode, 0, res_present.stderr)
        self.assertIn("ACTIVE", res_present.stdout)

    def test_12_l5a_p0_213_ez_apply_wifi_iface_wpa3_6g_and_no_guest_key_leak(self):
        # Setup 2.4G (WPA3 sae-mixed), 5G (fresh empty key), 6G (band=6g)
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio0.key=OldWpa3Pass")

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ez_apply_wifi_iface default_radio0 radio0 lan "MyNet" "NewWpa3Pass" 0\n'
            'ez_apply_wifi_iface default_radio2 radio2 lan "MyNet6G" "Pass6Ghz123" 0\n'
            'ez_apply_wifi_iface open_ap radio1 guest "OpenGuest" "" 0\n'
            'uci commit wireless\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.encryption"), "sae-mixed", "WPA3 downgraded to psk2!")
        self.assertEqual(self.sb.uci_get("wireless.default_radio2.encryption"), "sae", "6 GHz MUST use sae, never psk2!")
        self.assertEqual(self.sb.uci_get("wireless.default_radio2.ieee80211w"), "2")
        self.assertEqual(self.sb.uci_get("wireless.open_ap.encryption"), "none", "Empty key must NOT create passwordless psk2 AP!")

        # ez-setup-apply Step 4 with guest_enabled=0 must NEVER copy main_key to guest_radio*
        for svc in ("network", "firewall", "dnsmasq", "sqm", "mwan3"):
            _make_exec(self.root / f"etc/init.d/{svc}", "#!/bin/sh\nexit 0\n")
        self.sb.uci_set("equipe_dashboard.setup=ezsetup")
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=3")
        self.sb.uci_set("equipe_dashboard.setup.main_ssid=PrivateLAN")
        self.sb.uci_set("equipe_dashboard.setup.main_key=SuperSecretLAN99")
        self.sb.uci_set("equipe_dashboard.setup.guest_enabled=0")
        self.sb.uci_set("equipe_dashboard.setup.guest_limit_enabled=0")
        res_dis = self.sb.run_control("ez-setup-apply")
        self.assertEqual(res_dis.returncode, 0, res_dis.stderr)
        self.assertNotEqual(self.sb.uci_get("wireless.guest_radio0.key"), "SuperSecretLAN99")
        self.assertNotEqual(self.sb.uci_get("wireless.guest_radio1.key"), "SuperSecretLAN99")

        # ez-setup-apply Step 4 with guest_enabled=1 and empty guest_key must NOT hardcode visitante1234
        self.sb.uci_set("equipe_dashboard.setup.state=draft")
        self.sb.uci_set("equipe_dashboard.setup.applied_step=3")
        self.sb.uci_set("equipe_dashboard.setup.guest_enabled=1")
        self.sb.uci_set("equipe_dashboard.setup.guest_key=")
        res_weak = self.sb.run_control("ez-setup-apply")
        self.assertNotEqual(res_weak.returncode, 0, "Empty guest_key with guest_enabled=1 must fail instead of hardcoding visitante1234")
        self.assertNotEqual(self.sb.uci_get("wireless.guest_radio0.key"), "visitante1234")

    def test_13_l5a_p0_216_ez_apply_guest_limit_aligned_ranges(self):
        # Upload=0 (unlimited) + Download=500000 (500 Mbps) must succeed
        res1 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ez_apply_guest_limit 1 0 500000 && uci commit qos_equipe\n'
        )
        self.assertEqual(res1.returncode, 0, f"upload=0, download=500000 failed: {res1.stderr}")
        self.assertEqual(self.sb.uci_get("qos_equipe.guest.upload_kbps"), "0")
        self.assertEqual(self.sb.uci_get("qos_equipe.guest.download_kbps"), "500000")

        # Upload=100000000 (max) + Download=0 must succeed
        res2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ez_apply_guest_limit 1 100000000 0 && uci commit qos_equipe\n'
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)

        # Out-of-range > 100000000 must fail
        res3 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ez_apply_guest_limit 1 100000001 0\n'
        )
        self.assertNotEqual(res3.returncode, 0)


class TestOnda2Devices(unittest.TestCase):
    """L5A-P0-301, 308, 309, 310, 311, 312, 313, 314, 315, 316, 317."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.spy_log = self.root / "tmp/dev_spy.log"
        self.spy_log.parent.mkdir(parents=True, exist_ok=True)
        _make_exec(
            self.root / "etc/init.d/dnsmasq",
            f"#!/bin/sh\necho \"dnsmasq:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/firewall",
            f"#!/bin/sh\necho \"firewall:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        _make_exec(
            self.root / "etc/init.d/sqm",
            f"#!/bin/sh\necho \"sqm:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )

    def tearDown(self):
        self.sb.cleanup()

    def test_14_l5a_p0_301_flush_stale_leases_wifi_newlines_duid_zero_survivors(self):
        # Two associated Wi-Fi stations (output on 2 separate lines), 1 DHCPv6 duid, 1 dead lease
        _make_exec(
            Path(self.sb.bin_dir) / "iw",
            """#!/bin/sh
if [ "$1" = "dev" ] && [ "$2" = "" ]; then
    printf '\tInterface wlan0\n'
elif [ "$1" = "dev" ] && [ "$3" = "station" ]; then
    printf 'Station aa:bb:cc:dd:ee:01 (on wlan0)\nStation aa:bb:cc:dd:ee:02 (on wlan0)\n'
fi
exit 0
""",
        )
        _make_exec(Path(self.sb.bin_dir) / "iwinfo", "#!/bin/sh\nexit 1\n")
        _make_exec(Path(self.sb.bin_dir) / "ping", "#!/bin/sh\nexit 1\n")
        _make_exec(
            Path(self.sb.bin_dir) / "killall",
            f"#!/bin/sh\necho \"killall:$*\" >> \"{self.spy_log}\"\nexit 0\n",
        )
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/arp").write_text(
            "IP address       HW type     Flags       HW address            Mask     Device\n",
            encoding="utf-8",
        )
        leases = self.root / "tmp/dhcp.leases"
        leases.write_text(
            "1700000000 aa:bb:cc:dd:ee:01 192.168.73.11 phone1 *\n"
            "1700000000 aa:bb:cc:dd:ee:02 192.168.73.12 phone2 *\n"
            "1700000000 aa:bb:cc:dd:ee:99 192.168.73.99 stale-dev *\n"
            "duid 00:01:00:01:2a:3b:4c:5d:aa:bb:cc:dd:ee:ff\n",
            encoding="utf-8",
        )

        res = self.sb.run_control("flush-stale-leases")
        self.assertEqual(res.returncode, 0, res.stderr)
        out = json.loads(res.stdout)
        self.assertEqual(out["purged"], 1, f"Expected exactly 1 stale lease purged, got {out}")
        rem = leases.read_text(encoding="utf-8")
        self.assertIn("aa:bb:cc:dd:ee:01", rem, "Wi-Fi PSM client #1 wrongly purged due to newline!")
        self.assertIn("aa:bb:cc:dd:ee:02", rem, "Wi-Fi PSM client #2 wrongly purged due to newline!")
        self.assertIn("duid 00:01:00:01:2a:3b:4c:5d:aa:bb:cc:dd:ee:ff", rem, "DHCPv6 duid line lost!")
        self.assertNotIn("aa:bb:cc:dd:ee:99", rem)
        spy = self.spy_log.read_text(encoding="utf-8")
        self.assertNotIn("killall:-HUP dnsmasq", spy, "Must NOT use killall -HUP dnsmasq")
        self.assertIn("dnsmasq:stop", spy)
        self.assertIn("dnsmasq:start", spy)

        # Case 2: 0 survivors (only 1 dead lease) must succeed cleanly without error
        leases.write_text("1700000000 aa:bb:cc:dd:ee:88 192.168.73.88 dead-only *\n", encoding="utf-8")
        res0 = self.sb.run_control("flush-stale-leases")
        self.assertEqual(res0.returncode, 0, res0.stderr)
        self.assertEqual(json.loads(res0.stdout)["purged"], 1)
        self.assertEqual(leases.read_text(encoding="utf-8"), "")

    def test_15_l5a_p0_308_eht_mcs_table_and_mlo_link_detection(self):
        _make_exec(
            Path(self.sb.bin_dir) / "iw",
            """#!/bin/sh
if [ "$1" = "dev" ] && [ -z "$2" ]; then
    printf '\tInterface phy2-ap0\n'
elif [ "$1" = "dev" ] && [ "$3" = "info" ]; then
    printf '\tssid ARK_WiFi7\n'
elif [ "$1" = "dev" ] && [ "$3" = "station" ]; then
    printf 'Station 11:22:33:44:55:01 (on phy2-ap0)\n'
    printf '\tsignal: -42 dBm\n'
    printf '\trx bytes: 1000\n'
    printf '\ttx bytes: 2000\n'
    printf '\ttx bitrate: 5764.7 MBit/s 320MHz EHT-MCS 13 EHT-NSS 2\n'
    printf '\tLink 0:\n'
    printf '\t\tsignal: -42 dBm\n'
    printf '\tLink 1:\n'
    printf 'Station 11:22:33:44:55:02 (on phy2-ap0)\n'
    printf '\tsignal: -78 dBm\n'
    printf '\trx bytes: 100\n'
    printf '\ttx bytes: 200\n'
    printf '\ttx bitrate: 288.2 MBit/s 320MHz EHT-MCS 15 EHT-NSS 1\n'
    printf 'Station 11:22:33:44:55:03 (on phy2-ap0)\n'
    printf '\tsignal: -45 dBm\n'
    printf '\trx bytes: 500\n'
    printf '\ttx bytes: 600\n'
    printf '\ttx bitrate: 2401.9 MBit/s 160MHz EHT-MCS 12 EHT-NSS 2\n'
    printf '\tMLD MAC: aa:bb:cc:dd:ee:03\n'
fi
exit 0
""",
        )
        res = self.sb.run_control("device-stations")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        by_mac = {s["mac"]: s for s in data["stations"]}
        self.assertEqual(by_mac["11:22:33:44:55:01"]["qam"], "4096-QAM (4K)")
        self.assertTrue(by_mac["11:22:33:44:55:01"]["mlo"], "MLO via '\\tLink 0:' not detected!")
        self.assertEqual(by_mac["11:22:33:44:55:02"]["qam"], "BPSK-DCM", "EHT-MCS 15 must be BPSK-DCM, not 4096-QAM!")
        self.assertFalse(by_mac["11:22:33:44:55:02"]["mlo"])
        self.assertEqual(by_mac["11:22:33:44:55:03"]["qam"], "4096-QAM (4K)", "EHT-MCS 12 must be 4096-QAM!")
        self.assertTrue(by_mac["11:22:33:44:55:03"]["mlo"])

    def test_16_l5a_p0_309_speedtest_download_fallback_no_10x_concat_on_timeout(self):
        # Mock curl printing 1250000 bytes (10 Mbit per stream, 4 streams = 40 Mbit in 1s -> ~40 Mbps)
        # AND exiting with 28 (curl timeout)! Bug appended '0' turning 1250000 into 12500000 (400 Mbps).
        uptime_file = self.root / "proc/uptime"
        uptime_file.parent.mkdir(parents=True, exist_ok=True)
        uptime_file.write_text("100.00 100.00\n", encoding="utf-8")
        _make_exec(
            Path(self.sb.bin_dir) / "curl",
            f"""#!/bin/sh
case "$*" in
    *api.fast.com*) exit 28 ;;
    *speed.cloudflare.com*)
        echo "101.00 101.00" > "{uptime_file}"
        printf '1250000'
        exit 28
        ;;
esac
exit 0
""",
        )
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/devices.sh"\n'
            'speedtest_download_fallback_mbps ""\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        mbps = float(res.stdout.strip())
        self.assertGreater(mbps, 30.0)
        self.assertLess(mbps, 50.0, f"10x inflation bug on curl timeout exit 28! Got {mbps} Mbps")

    def test_17_l5a_p0_310_speedtest_start_offline_reports_error_no_fake_5mbps(self):
        # Offline router: curl/wget fail, no speedtest-go binary
        _make_exec(
            Path(self.sb.bin_dir) / "ubus",
            '#!/bin/sh\nprintf \'{"ipv4-address":[{"address":"203.0.113.10"}],"l3_device":"eth0"}\'\n',
        )
        _make_exec(Path(self.sb.bin_dir) / "curl", "#!/bin/sh\nexit 6\n")
        _make_exec(Path(self.sb.bin_dir) / "wget", "#!/bin/sh\nexit 1\n")
        _make_exec(Path(self.sb.bin_dir) / "ping", "#!/bin/sh\nexit 1\n")

        res = self.sb.run_control("speedtest-start", "wan")
        self.assertEqual(res.returncode, 0, res.stderr)
        status_file = self.root / "tmp/ark-speedtest-wan.status"
        result_file = self.root / "tmp/ark-speedtest-wan.json"
        deadline = time.time() + 10
        st = ""
        while time.time() < deadline:
            if status_file.exists():
                st = status_file.read_text(encoding="utf-8").strip()
                if st in ("error", "done"):
                    break
            time.sleep(0.2)
        self.assertEqual(st, "error", f"Offline speedtest must report 'error', got '{st}'")
        self.assertFalse(result_file.exists(), "Offline speedtest must NOT write fake result JSON")

    def test_18_l5a_p0_311_and_312_device_save_ipv6_only_option108i_and_atomic_dnsmasq(self):
        self.sb.uci_set("equipe_dashboard.ipv6=settings")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        leases = self.root / "tmp/dhcp.leases"
        leases.write_text(
            "1700000000 aa:bb:cc:dd:ee:60 192.168.73.60 Notebook *\n"
            "1700000000 aa:bb:cc:dd:ee:61 192.168.73.61 KeepMe *\n"
            "duid 00:01:00:01:aa:bb:cc:dd\n",
            encoding="utf-8",
        )
        res = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:60", "Notebook", "automatic", "",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "ipv6_only", "", "0"
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        # L5A-P0-312: RFC 8925 32-bit suffix 'i'
        self.assertEqual(self.sb.uci_get("dhcp.ark_v6only.dhcp_option"), "108,1800i")
        # L5A-P0-311: dnsmasq stop and start occur consecutively at the end (no early stop)
        events = self.spy_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("dnsmasq:stop", events)
        self.assertIn("dnsmasq:start", events)
        stop_idx = events.index("dnsmasq:stop")
        start_idx = events.index("dnsmasq:start")
        self.assertEqual(start_idx, stop_idx + 1, f"dnsmasq stop/start window must be atomic at end: {events}")
        rem = leases.read_text(encoding="utf-8")
        self.assertNotIn("aa:bb:cc:dd:ee:60", rem)
        self.assertIn("aa:bb:cc:dd:ee:61", rem)
        self.assertIn("duid 00:01:00:01:aa:bb:cc:dd", rem)

    def test_19_l5a_p0_313_rename_empty_preserves_device_section(self):
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11=device")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11.mac=AA:BB:CC:DD:EE:11")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11.name=OldName")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11.limit_enabled=1")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11.limit_down=50")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEE11.wan_route=wan2")

        res = self.sb.run_control("rename", "AA:BB:CC:DD:EE:11", "")
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIsNone(self.sb.uci_get("equipe_devices.device_AABBCCDDEE11.name"))
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE11.limit_enabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE11.limit_down"), "50")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE11.wan_route"), "wan2")

    def test_20_l5a_p0_314_device_save_anonymous_host0_not_blocked_as_duplicate(self):
        # LuCI-style anonymous @host[0] static lease
        dhcp_cfg = self.root / "etc/config/dhcp"
        with open(dhcp_cfg, "a", encoding="utf-8") as fh:
            fh.write(
                "\nconfig host\n"
                "\toption name 'LuciBox'\n"
                "\toption mac 'AA:BB:CC:DD:EE:44'\n"
                "\toption ip '192.168.73.44'\n"
            )
        # Updating the SAME device on @host[0] MUST succeed
        res_same = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:44", "LuciBoxRenamed", "reserved", "192.168.73.44",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_same.returncode, 0, f"Anonymous @host[0] wrongly blocked as duplicate: {res_same.stderr}")

        # A DIFFERENT MAC trying to steal 192.168.73.44 MUST still fail
        res_other = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:45", "Thief", "reserved", "192.168.73.44",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_other.returncode, 2, "Duplicate IP for different MAC must be rejected")

    def test_21_l5a_p0_315_hostname_bre_regex_and_empty_fallback(self):
        res1 = self.sb.run_control("device-reserve-secondary", "AA:BB:CC:DD:EE:51", "192.168.73.51", "My  --  Device!!Name")
        self.assertEqual(res1.returncode, 0, res1.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.ark_sec_aabbccddee51.name"), "My-Device-Name")

        res2 = self.sb.run_control("device-reserve-secondary", "AA:BB:CC:DD:EE:52", "192.168.73.52", "!!!")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.ark_sec_aabbccddee52.name"), "ark-sec-aabbccddee52")

        res3 = self.sb.run_control("device-reserve-quick", "AA:BB:CC:DD:EE:53", "192.168.73.53", "A---B   C")
        self.assertEqual(res3.returncode, 0, res3.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee53.name"), "A-B-C")

        res4 = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:54", "TV---Sala  1", "reserved", "192.168.73.54",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res4.returncode, 0, res4.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbccddee54.name"), "TV-Sala-1")

    def test_22_l5a_p0_316_device_save_strict_wan_route_and_crlf_sanitization(self):
        # Invalid wan_route values (wan0, wan100, newline, semicolon) must normalize to default
        for bad_wan in ("wan0", "wan100", "wan1;evil", "wan1\nevil"):
            res = self.sb.run_control(
                "device-save", "AA:BB:CC:DD:EE:71", "Safe\r\nName", "reserved", "192.168.73.71",
                "0", "AF41", bad_wan, "0", "0", "0", "custom", "0", "0", "tiktok,\r\nyoutube", "1", "dual_stack", "", "0"
            )
            self.assertEqual(res.returncode, 0, f"Unexpected failure for bad_wan={bad_wan!r}: {res.stderr}")
            self.assertIsNone(
                self.sb.uci_get("equipe_devices.device_AABBCCDDEE71.wan_route"),
                f"Invalid wan_route {bad_wan!r} was persisted!",
            )
            saved_name = self.sb.uci_get("equipe_devices.device_AABBCCDDEE71.name") or ""
            self.assertNotIn("\n", saved_name)
            self.assertNotIn("\r", saved_name)
            saved_svc = self.sb.uci_get("equipe_devices.device_AABBCCDDEE71.blocked_services") or ""
            self.assertNotIn("\n", saved_svc)
            self.assertNotIn("\r", saved_svc)

        # Valid wan_route (wan2, wan12) must persist
        for ok_wan in ("wan2", "wan12"):
            res_ok = self.sb.run_control(
                "device-save", "AA:BB:CC:DD:EE:72", "RouterClient", "reserved", "192.168.73.72",
                "0", "AF41", ok_wan, "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
            )
            self.assertEqual(res_ok.returncode, 0, res_ok.stderr)
            self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEE72.wan_route"), ok_wan)

        # Invalid IP in mode=automatic must be rejected
        res_bad_ip = self.sb.run_control(
            "device-save", "AA:BB:CC:DD:EE:73", "BadAutoIP", "automatic", "not-an-ip",
            "0", "AF41", "default", "0", "0", "0", "default", "0", "0", "", "1", "dual_stack", "", "0"
        )
        self.assertEqual(res_bad_ip.returncode, 2)

    def test_23_l5a_p0_317_speedtest_restore_sqm_trap_user_disabled_and_lock(self):
        # Verify static absence of spurious uci revert in restore_sqm
        dev_src = (Path(REPO_DIR) / "root/usr/lib/ark/modules/devices.sh").read_text(encoding="utf-8")
        r_start = dev_src.index("restore_sqm()")
        r_end = dev_src.index("trap ", r_start)
        self.assertNotIn("uci -q revert", dev_src[r_start:r_end], "Spurious uci revert must be removed from restore_sqm")

        # Case A: SIGTERM mid-speedtest must write 'error' to $status and restore SQM under lock
        # Override RouterSandbox's no-op sleep inside this test so mock speedtest-go
        # (sleep 15) and ark_run_limited (sleep 1) hold the worker open long enough
        # for Python to observe "Medindo" and deliver SIGTERM reliably.
        _make_exec(
            Path(self.sb.bin_dir) / "sleep",
            '#!/bin/sh\ncase "$1" in 0.*) exec /bin/sleep "$1" ;; 1) exec /bin/sleep 0.15 ;; 15) exec /bin/sleep 4 ;; *) exit 0 ;; esac\n',
        )
        _make_exec(
            Path(self.sb.bin_dir) / "ubus",
            '#!/bin/sh\nprintf \'{"ipv4-address":[{"address":"203.0.113.10"}],"l3_device":"eth0"}\'\n',
        )
        _make_exec(
            self.root / "tmp/ark-speedtest/speedtest-go",
            "#!/bin/sh\nsleep 15\nexit 0\n",
        )
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")

        res = self.sb.run_control("speedtest-start", "wan")
        self.assertEqual(res.returncode, 0, res.stderr)
        pid_file = self.root / "tmp/ark-speedtest-wan.pid"
        status_file = self.root / "tmp/ark-speedtest-wan.status"
        deadline = time.time() + 6
        worker_pid = None
        while time.time() < deadline:
            if pid_file.exists():
                txt = pid_file.read_text(encoding="utf-8").strip()
                if txt.isdigit():
                    worker_pid = int(txt)
                    if "Medindo" in status_file.read_text(encoding="utf-8"):
                        break
            time.sleep(0.1)
        self.assertIsNotNone(worker_pid, "speedtest-start must record worker PID in pid file")

        os.kill(worker_pid, signal.SIGTERM)
        deadline = time.time() + 6
        st = ""
        while time.time() < deadline:
            st = status_file.read_text(encoding="utf-8").strip()
            if st == "error":
                break
            time.sleep(0.1)
        self.assertEqual(st, "error", f"SIGTERM trap must mark status='error', got '{st}'")
        spy = self.spy_log.read_text(encoding="utf-8")
        self.assertIn("sqm:start", spy, "SIGTERM trap must restore SQM when still enabled")

        # Case B: if user sets sqm.user_disabled=1 while speedtest runs, restore_sqm must NOT restart SQM
        self.spy_log.write_text("", encoding="utf-8")
        status_file.unlink(missing_ok=True)
        pid_file.unlink(missing_ok=True)
        res2 = self.sb.run_control("speedtest-start", "wan")
        self.assertEqual(res2.returncode, 0, res2.stderr)
        deadline = time.time() + 6
        worker_pid2 = None
        while time.time() < deadline:
            if pid_file.exists():
                txt = pid_file.read_text(encoding="utf-8").strip()
                if txt.isdigit() and "Medindo" in status_file.read_text(encoding="utf-8"):
                    worker_pid2 = int(txt)
                    break
            time.sleep(0.1)
        self.assertIsNotNone(worker_pid2)
        self.sb.uci_set("equipe_dashboard.sqm=feature")
        self.sb.uci_set("equipe_dashboard.sqm.user_disabled=1")
        os.kill(worker_pid2, signal.SIGTERM)
        deadline = time.time() + 6
        while time.time() < deadline:
            if status_file.read_text(encoding="utf-8").strip() == "error":
                break
            time.sleep(0.1)
        time.sleep(0.3)
        spy2 = self.spy_log.read_text(encoding="utf-8")
        self.assertNotIn("sqm:start", spy2, f"restore_sqm must NOT restart SQM when user_disabled=1: {spy2}")
        self.assertNotIn("sqm:restart", spy2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
