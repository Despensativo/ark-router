#!/usr/bin/env python3
"""
Onda 2 TDD Regression Suite — Daemons ucode, PPPoE Turbo, NetWatch, WAN e Multi-WAN:
- L3-P0-101: ark-netwatchd.uc resolve_ipv4() reads addrs[0].addr.address + 30s negative cache
- L3-P0-102: ark-netwatchd.uc run_multi_probes() retries socket.poll() on EINTR (errno 4)
- L3-P0-103: ark-netwatchd.uc collect_tick() restores sys_up < 90 post-boot guard (no HEALTHY freeze)
- L3-P0-104: ark-netwatchd.uc default_route_from_proc() dynamic ELF endianness, Flags&0x3, Mask, min Metric
- L3-P0-105: ark-rainbowd.uc / ark-rainbowd / init.d/ark-rainbowd check UCI BEFORE trigger/brightness + no procd instance when off
- L3-P0-106: ark-pppoe-padt POSIX fallback record <iface> preserves other WANs in multi-WAN ledger
- L3-P0-107: ark-pppoe-padt Python fallback catches OSError in carrier/send_padt_raw & skips send when carrier_ok=False
- L3-P0-108: ark-autowan-daemon swconfig dynamic switch/CPU/WAN/free VLAN via board.json/UCI; never deletes prod VLAN
- L3-P0-109: ark-probe-disconnect uses exec python3 so SIGTERM terminates cleanly with zero UDP flood zombie
- L3-P0-304: pppoe-turbo.sh _ark_pppoe_sid_to_hex detects ELF byte 5 endianness (ramips/mt7621 LE vs ath79 BE)
- L3-P0-305: 05-ark-pppoe-babyjumbo rejects !F-1492 frag-needed and hop-1-only false positives
- L3-P0-301: netwatch.sh _netwatch_probe_udp passes addrs[0].addr (SocketAddress) to s.connect()
- L3-P0-201: network.sh apply_wan_proto pre-validates before UCI mutation, peerdns=1 when dns="", ipv6=1 if wan6 exists
- L3-P0-202: network.sh apply_wan_modem_access guards sysctl under ARK_ROOT, avoids WAN disable_ipv6=1, restores 0 on disable
- L3-P0-203: network.sh mwan3_toggle 0 persists user_disabled=1 (AL-ARK-021), ignores auto=0 WANs
- L3-P0-204: network.sh wan-save validates metric conflict BEFORE removing port from br-lan / applying swconfig
- L3-P0-205: network.sh mwan-rule-toggle & mwan-torrent-toggle 0 remove use_policy (saved_use_policy) for real kernel disable
- L3-P0-206: network.sh mwan-rule-add validates src_ip/ports/policy/name & avoids 8-char slug collision
- L3-P0-207: network.sh autowan-toggle 0 preserves manual switch_vlan (WAN2/WAN3/ISP) & DSA wan3/wan4 ports
- L3-P0-208: network.sh autowan-wan-to-lan & network_ipv6_mwan.sh autowan_can_convert_wan_json dynamic switch ports + sqm.wan1
- L3-P0-209: network.sh wan-optimize-set auto+baby_jumbo precedence, PPPoE manual_mtu>1500 +8 RFC 4638, enable_sqm=0
- L3-P0-210: network_ipv6_mwan.sh system_network_mode_set validates ap_* static IPs, handles @wifi-iface[N], rescue on br-lan
- L3-P0-215: network_ipv6_mwan.sh mwan3_reorder_rules puts ssh/https/safe_*/pbr_*/tor_* ABOVE dev_pool1/2 + dynamic default_rule_v4
- L3-P0-216: network_ipv6_mwan.sh ensure_mwan3_ark_config & mwan3_sync_lifecycle respect user_disabled=1 & speedify=connected
"""
import errno
import json
import os
import re
import signal
import socket
import subprocess
import tempfile
import time
import types
import unittest
from pathlib import Path
from unittest import mock

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
NETWATCHD_UC = REPO / "root/usr/lib/ark/ark-netwatchd.uc"
RAINBOWD_UC = REPO / "root/usr/lib/ark/ark-rainbowd.uc"
RAINBOWD_SH = REPO / "root/usr/sbin/ark-rainbowd"
RAINBOWD_INIT = REPO / "root/etc/init.d/ark-rainbowd"
PADT_BIN = REPO / "root/usr/sbin/ark-pppoe-padt"
AUTOWAN_BIN = REPO / "root/usr/sbin/ark-autowan-daemon"
PROBE_BIN = REPO / "root/usr/sbin/ark-probe-disconnect"
PPPOE_TURBO = REPO / "root/usr/lib/ark/pppoe-turbo.sh"
BABY_JUMBO = REPO / "root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo"
NETWATCH_SH = REPO / "root/usr/lib/ark/modules/netwatch.sh"
NETWORK_SH = REPO / "root/usr/lib/ark/modules/network.sh"
NET_V6_MWAN_SH = REPO / "root/usr/lib/ark/modules/network_ipv6_mwan.sh"


def _load_padt_python_module():
    src = PADT_BIN.read_text(encoding="utf-8")
    py_code = src.split("<< 'PYEOF'\n", 1)[1].rsplit("\nPYEOF", 1)[0]
    mod = types.ModuleType("ark_pppoe_padt_embedded")
    exec(compile(py_code, str(PADT_BIN), "exec"), mod.__dict__)
    return mod


class TestOnda2NetDaemonsMwan(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def _spy(self, name, body):
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        p.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        p.chmod(0o755)
        return p

    def _write_board_json(self, obj):
        etc_dir = self.root / "etc"
        etc_dir.mkdir(parents=True, exist_ok=True)
        (etc_dir / "board.json").write_text(json.dumps(obj), encoding="utf-8")

    def _install_board_jsonfilter(self):
        """Instala jsonfilter no sandbox com suporte a queries @.switch.* do OpenWrt board.json."""
        py_bin = "/opt/homebrew/bin/python3" if Path("/opt/homebrew/bin/python3").exists() else "/usr/bin/python3"
        jf_path = Path(self.sb.bin_dir) / "jsonfilter"
        jf_path.unlink(missing_ok=True)
        jf_path.write_text(
            f"#!{py_bin}\n"
            "import json, re, sys\n"
            "args = sys.argv[1:]\n"
            "expr = ''\n"
            "inp = ''\n"
            "i = 0\n"
            "while i < len(args):\n"
            "    if args[i] in ('-e', '--expr') and i + 1 < len(args):\n"
            "        expr = args[i+1]; i += 2\n"
            "    elif args[i] in ('-i', '--input') and i + 1 < len(args):\n"
            "        try:\n"
            "            with open(args[i+1], 'r', encoding='utf-8') as f: inp = f.read()\n"
            "        except OSError:\n"
            "            pass\n"
            "        i += 2\n"
            "    else:\n"
            "        i += 1\n"
            "if not inp: inp = sys.stdin.read()\n"
            "if not inp.strip(): sys.exit(0)\n"
            "try: data = json.loads(inp)\n"
            "except Exception: sys.exit(0)\n"
            "sw = data.get('switch', {}) if isinstance(data, dict) else {}\n"
            "if expr == '@.switch':\n"
            "    if sw: print('{ \"' + next(iter(sw.keys())) + '\": {} }')\n"
            "elif re.match(r'^@\\.switch\\.\\*\\.roles\\[@\\.role=\"([^\"]+)\"\\]\\.(\\w+)$', expr):\n"
            "    role, field = re.match(r'^@\\.switch\\.\\*\\.roles\\[@\\.role=\"([^\"]+)\"\\]\\.(\\w+)$', expr).groups()\n"
            "    for v in sw.values():\n"
            "        for r in v.get('roles', []):\n"
            "            if r.get('role') == role and field in r: print(r[field])\n"
            "elif re.match(r'^@\\.switch\\.\\*\\.ports\\[@\\.role=\"([^\"]+)\"\\]\\.(\\w+)$', expr):\n"
            "    role, field = re.match(r'^@\\.switch\\.\\*\\.ports\\[@\\.role=\"([^\"]+)\"\\]\\.(\\w+)$', expr).groups()\n"
            "    for v in sw.values():\n"
            "        for p in v.get('ports', []):\n"
            "            if p.get('role') == role and field in p: print(p[field])\n"
            "elif expr == '@.network.wan.ifname':\n"
            "    val = data.get('network', {}).get('wan', {}).get('ifname', '')\n"
            "    if val: print(val)\n"
            "elif expr == '@.network.wan.device':\n"
            "    val = data.get('network', {}).get('wan', {}).get('device', '')\n"
            "    if val: print(val)\n",
            encoding="utf-8",
        )
        jf_path.chmod(0o755)

    # ------------------------------------------------------------------
    # L3-P0-101, 102, 103, 104: ark-netwatchd.uc
    # ------------------------------------------------------------------
    def test_01_l3_p0_101_102_103_104_netwatchd_uc(self):
        src = NETWATCHD_UC.read_text(encoding="utf-8")

        # L3-P0-101: resolve_ipv4 reads addrs[0].addr.address + negative cache
        m_res = re.search(r"function resolve_ipv4\(host, now\)\s*\{(.*?)\n\}", src, re.S)
        self.assertIsNotNone(m_res)
        res_body = m_res.group(1)
        self.assertIn("addrs[0].addr.address", res_body)
        self.assertIn("dns_cache[host] = { ip: null, ts: now }", res_body)
        self.assertIn("(now - c.ts) < 30", res_body)

        # L3-P0-102: run_multi_probes retries on EINTR (errno 4) with remaining deadline
        m_probe = re.search(r"function run_multi_probes\(.*?\)\s*\{(.*?)\n\}", src, re.S)
        self.assertIsNotNone(m_probe)
        probe_body = m_probe.group(1)
        self.assertIn("socket.error(true)", probe_body)
        self.assertIn("poll_err == 4", probe_body)
        self.assertIn("rtt < 900.0", probe_body)
        self.assertIn("POLLERR | socket.POLLHUP | socket.POLLNVAL", probe_body)

        # L3-P0-103: collect_tick restores sys_up < 90 post-boot guard
        m_tick = re.search(r"collect_tick = function\(\)\s*\{(.*?)\n\};", src, re.S)
        self.assertIsNotNone(m_tick)
        tick_body = m_tick.group(1)
        self.assertIn("sys_up < 90", tick_body)
        self.assertIn("length(fine_rows) == 0 && !prev_wan", tick_body)
        self.assertIn("WAN_DOWN", tick_body)

        # L3-P0-104: default_route_from_proc dynamic ELF endianness, Mask, Flags & 0x3, min Metric
        m_rt = re.search(r"function default_route_from_proc\(dev_filter\)\s*\{(.*?)\n\}", src, re.S)
        self.assertIsNotNone(m_rt)
        rt_body = m_rt.group(1)
        self.assertIn("/proc/self/exe", rt_body)
        self.assertIn("ord(elf, 5) == 2", rt_body)
        self.assertIn('f[7] != "00000000"', rt_body)
        self.assertIn("(flags & 0x3) != 0x3", rt_body)
        self.assertIn("best_metric", rt_body)

        # Behavioral verification of L3-P0-104 parsing rules in Node (LE vs BE, Flags, Mask, Metric)
        node_check = r"""
function parseRoutes(raw, is_be, dev_filter) {
    const lines = raw.split("\n");
    let best = null, best_metric = 0x7fffffff;
    for (let i = 1; i < lines.length; i++) {
        const f = lines[i].trim().split(/\s+/);
        if (f.length < 8) continue;
        if (f[1] !== "00000000" || f[7] !== "00000000") continue;
        const flags = parseInt(f[3], 16);
        if ((flags & 0x1) === 0) continue;
        const gw_hex = f[2];
        const has_gw = (gw_hex.length === 8 && gw_hex !== "00000000");
        if (has_gw && (flags & 0x3) !== 0x3) continue;
        if (dev_filter && f[0] !== dev_filter) continue;
        const metric = parseInt(f[6], 10) || 0;
        if (metric >= best_metric) continue;
        let gw = "";
        if (has_gw) {
            const o = [0,2,4,6].map(p => parseInt(gw_hex.substr(p, 2), 16));
            gw = is_be ? `${o[0]}.${o[1]}.${o[2]}.${o[3]}` : `${o[3]}.${o[2]}.${o[1]}.${o[0]}`;
        }
        best = { dev: f[0], gw };
        best_metric = metric;
    }
    return best;
}
const route_be = [
    "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT",
    "eth2\t00000000\t0A000001\t0003\t0\t0\t20\t00000000\t0\t0\t0",
    "eth1\t00000000\tC0A80101\t0001\t0\t0\t5\t00000000\t0\t0\t0",
    "eth1\t00000000\tC0A80101\t0003\t0\t0\t10\t00000000\t0\t0\t0",
    "eth3\t00000000\tC0A80201\t0003\t0\t0\t1\tFFFFFF00\t0\t0\t0"
].join("\n");
const r_be = parseRoutes(route_be, true, null);
if (!r_be || r_be.dev !== "eth1" || r_be.gw !== "192.168.1.1") process.exit(10);

const route_le = [
    "Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\tMTU\tWindow\tIRTT",
    "eth2\t00000000\t0100000A\t0003\t0\t0\t20\t00000000\t0\t0\t0",
    "eth1\t00000000\t0101A8C0\t0003\t0\t0\t10\t00000000\t0\t0\t0"
].join("\n");
const r_le = parseRoutes(route_le, false, null);
if (!r_le || r_le.dev !== "eth1" || r_le.gw !== "192.168.1.1") process.exit(11);
"""
        r_node = subprocess.run(["node", "-e", node_check], capture_output=True, text=True, timeout=10)
        self.assertEqual(r_node.returncode, 0, r_node.stderr)

    # ------------------------------------------------------------------
    # L3-P0-105: ark-rainbowd.uc, ark-rainbowd, init.d/ark-rainbowd
    # ------------------------------------------------------------------
    def test_02_l3_p0_105_rainbowd_night_mode_and_init_guard(self):
        # 1. Verify ucode checks UCI BEFORE touching trigger/brightness
        uc_src = RAINBOWD_UC.read_text(encoding="utf-8")
        self.assertLess(
            uc_src.index("if (!check_uci_config())"),
            uc_src.index('target_multi_dir + "/trigger"'),
            "ark-rainbowd.uc must check UCI enabled/effect BEFORE writing trigger/brightness",
        )

        # 2. Setup synthetic rgb:status LED under ARK_ROOT
        rgb_dir = self.root / "sys/class/leds/rgb:status"
        rgb_dir.mkdir(parents=True, exist_ok=True)
        (rgb_dir / "multi_index").write_text("red green blue\n", encoding="utf-8")
        (rgb_dir / "multi_intensity").write_text("0 0 0\n", encoding="utf-8")
        (rgb_dir / "max_brightness").write_text("128\n", encoding="utf-8")
        (rgb_dir / "trigger").write_text("none\n", encoding="utf-8")
        (rgb_dir / "brightness").write_text("0\n", encoding="utf-8")

        env = os.environ.copy()
        env["ARK_ROOT"] = str(self.root)
        env["ARK_TEST_FORCE_SH"] = "1"
        env["ARK_TEST_SINGLE_PASS"] = "1"
        env["UCI_CONFIG_DIR"] = self.sb.etc_config
        env["PATH"] = f"{self.sb.bin_dir}{os.pathsep}{env.get('PATH', '')}"

        # Case A: Night Mode (enabled=0, effect=rainbow) -> MUST NOT touch trigger or brightness!
        self.sb.uci_set("system.led_status=led_status")
        self.sb.uci_set("system.led_status.enabled=0")
        self.sb.uci_set("system.led_status.effect=rainbow")
        p_night = subprocess.run(["/bin/sh", str(RAINBOWD_SH)], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(p_night.returncode, 0, p_night.stderr)
        self.assertEqual((rgb_dir / "trigger").read_text(encoding="utf-8").strip(), "none")
        self.assertEqual((rgb_dir / "brightness").read_text(encoding="utf-8").strip(), "0")
        self.assertEqual((rgb_dir / "multi_intensity").read_text(encoding="utf-8").strip(), "0 0 0")

        # Case B: enabled=1, effect=solid -> MUST NOT touch trigger or brightness!
        self.sb.uci_set("system.led_status.enabled=1")
        self.sb.uci_set("system.led_status.effect=solid")
        p_solid = subprocess.run(["/bin/sh", str(RAINBOWD_SH)], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(p_solid.returncode, 0, p_solid.stderr)
        self.assertEqual((rgb_dir / "trigger").read_text(encoding="utf-8").strip(), "none")
        self.assertEqual((rgb_dir / "brightness").read_text(encoding="utf-8").strip(), "0")

        # Case C: enabled=1, effect=rainbow -> MUST activate trigger=default-on & max_brightness=128
        self.sb.uci_set("system.led_status.effect=rainbow")
        p_on = subprocess.run(["/bin/sh", str(RAINBOWD_SH)], env=env, capture_output=True, text=True, timeout=10)
        self.assertEqual(p_on.returncode, 0, p_on.stderr)
        self.assertEqual((rgb_dir / "trigger").read_text(encoding="utf-8").strip(), "default-on")
        self.assertEqual((rgb_dir / "brightness").read_text(encoding="utf-8").strip(), "128")
        self.assertEqual((rgb_dir / "multi_intensity").read_text(encoding="utf-8").strip(), "255 0 13")

        # 3. Verify init.d/ark-rainbowd does NOT open procd instance when disabled or non-rainbow,
        #    and uses bounded respawn (never infinite 3600 5 0) when enabled
        init_harness = (
            'procd_open_instance() { echo "OPEN"; }\n'
            'procd_set_param() { echo "PARAM:$*"; }\n'
            'procd_close_instance() { echo "CLOSE"; }\n'
            f'. "{RAINBOWD_INIT}"\n'
            'start_service\n'
        )
        self.sb.uci_set("system.led_status.enabled=0")
        self.sb.uci_set("system.led_status.effect=rainbow")
        r_i0 = self.sb.run_sh(init_harness)
        self.assertEqual(r_i0.returncode, 0, r_i0.stderr)
        self.assertNotIn("OPEN", r_i0.stdout)

        self.sb.uci_set("system.led_status.enabled=1")
        self.sb.run_sh("uci -q delete system.led_status.effect && uci commit system")
        r_i_unset = self.sb.run_sh(init_harness)
        self.assertEqual(r_i_unset.returncode, 0, r_i_unset.stderr)
        self.assertNotIn("OPEN", r_i_unset.stdout)

        self.sb.uci_set("system.led_status.effect=rainbow")
        r_i1 = self.sb.run_sh(init_harness)
        self.assertEqual(r_i1.returncode, 0, r_i1.stderr)
        self.assertIn("OPEN", r_i1.stdout)
        self.assertIn("PARAM:respawn 3600 5 5", r_i1.stdout)
        self.assertNotIn("respawn 3600 5 0", r_i1.stdout)

    # ------------------------------------------------------------------
    # L3-P0-106: ark-pppoe-padt POSIX fallback preserves Multi-WAN ledger
    # ------------------------------------------------------------------
    def test_03_l3_p0_106_pppoe_padt_posix_preserves_multiwan_ledger(self):
        with tempfile.TemporaryDirectory() as td:
            td_p = Path(td)
            root_p = td_p / "root"
            bin_p = td_p / "bin"
            (root_p / "proc/net").mkdir(parents=True)
            (root_p / "etc/config").mkdir(parents=True)
            (root_p / "sys/class/net/eth2.20").mkdir(parents=True)
            bin_p.mkdir(parents=True)

            # Isolated PATH with ONLY standard POSIX utilities + mock uci (NO ucode, NO python3)
            for cmd in ("sh", "cat", "tr", "sed", "awk", "printf", "mkdir", "dirname", "chmod", "mv", "rm", "cmp", "dd", "od", "hexdump", "uname"):
                for d in ("/bin", "/usr/bin"):
                    cand = Path(d) / cmd
                    if cand.exists() and not (bin_p / cmd).exists():
                        os.symlink(cand, bin_p / cmd)
                        break

            # Wrapper for mock uci using real python3 via absolute path inside the shim
            mock_uci = REPO / "tests/mock_uci.py"
            (bin_p / "uci").write_text(
                f'#!/bin/sh\nexec /opt/homebrew/bin/python3 "{mock_uci}" "$@"\n'
                if Path("/opt/homebrew/bin/python3").exists()
                else f'#!/bin/sh\nexec /usr/bin/python3 "{mock_uci}" "$@"\n',
                encoding="utf-8",
            )
            (bin_p / "uci").chmod(0o755)

            (root_p / "etc/config/network").write_text(
                "config interface 'wan'\n"
                "\toption proto 'pppoe'\n"
                "\toption device 'eth1.10'\n\n"
                "config interface 'wan2'\n"
                "\toption proto 'pppoe'\n"
                "\toption device 'eth2.20'\n"
                "\toption host_uniq 'cafe1234'\n",
                encoding="utf-8",
            )
            # Pre-existing ledger entry for wan (currently down/absent from /proc/net/pppoe!)
            ledger_path = root_p / "etc/ark-pppoe-ledger.json"
            ledger_path.write_text(
                json.dumps({
                    "wan": {
                        "ac_mac": "70:72:cf:11:22:33",
                        "cpe_mac": "aa:bb:cc:dd:ee:01",
                        "device": "eth1.10",
                        "host_uniq_hex": "deadbeef",
                        "parent_dev": "eth1",
                        "session_id": 0x1111,
                        "session_id_hex": "0x1111",
                        "vlan_id": 10,
                    }
                }),
                encoding="utf-8",
            )
            (root_p / "sys/class/net/eth2.20/address").write_text("aa:bb:cc:dd:ee:02\n", encoding="utf-8")
            (root_p / "proc/net/pppoe").write_text(
                "Id       Address              Device\n"
                "00002222 00:d0:f6:aa:bb:cc eth2.20\n",
                encoding="utf-8",
            )

            env = {
                "PATH": str(bin_p),
                "ARK_ROOT": str(root_p),
                "ARK_PROC_BYTEORDER": "little",
            }
            r1 = subprocess.run(["/bin/sh", str(PADT_BIN), "record", "wan2"], env=env, capture_output=True, text=True, timeout=15)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            out1 = json.loads(r1.stdout)
            self.assertEqual(out1["backend"], "posix")
            self.assertEqual(out1["updated"], 1)

            ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
            self.assertIn("wan", ledger, "POSIX record wan2 apagou entrada existente de wan no ledger Multi-WAN!")
            self.assertIn("wan2", ledger)
            self.assertEqual(ledger["wan"]["session_id_hex"], "0x1111")
            self.assertEqual(ledger["wan2"]["session_id_hex"], "0x2222")
            self.assertEqual(ledger["wan2"]["host_uniq_hex"], "cafe1234")

            # Idempotency check: identical re-record does NOT rewrite flash (inode unchanged)
            ino_before = ledger_path.stat().st_ino
            r2 = subprocess.run(["/bin/sh", str(PADT_BIN), "record", "wan2"], env=env, capture_output=True, text=True, timeout=15)
            self.assertEqual(r2.returncode, 0, r2.stderr)
            self.assertEqual(ledger_path.stat().st_ino, ino_before)

    # ------------------------------------------------------------------
    # L3-P0-107: ark-pppoe-padt Python fallback OSError + carrier_ok guard
    # ------------------------------------------------------------------
    def test_04_l3_p0_107_pppoe_padt_python_carrier_oserror_and_skip_send(self):
        # Thread-safe: mutate ONLY the local dynamically loaded `mod` namespace (never global builtins/socket/os.environ)
        mod = _load_padt_python_module()
        mod.time = types.SimpleNamespace(sleep=lambda _s: None)

        # 1. wait_for_carrier must catch OSError (e.g., kernel -EINVAL when interface is DOWN)
        def _raise_einval(*_a, **_kw):
            raise OSError(errno.EINVAL, "Invalid argument")

        mod.__dict__["open"] = _raise_einval
        self.assertFalse(mod.wait_for_carrier("eth1", 2))
        del mod.__dict__["open"]

        # 2. send_padt_raw must catch OSError (e.g., ENETDOWN) and return False without crashing
        fake_sock = mock.MagicMock()
        fake_sock.bind.side_effect = OSError(errno.ENETDOWN, "Network is down")
        mod.socket = types.SimpleNamespace(AF_PACKET=17, SOCK_RAW=3, socket=lambda *_a, **_kw: fake_sock)
        self.assertFalse(mod.send_padt_raw("eth1", b"\x00" * 20))
        fake_sock.close.assert_called_once()

        # 3. cmd_flush must NOT call send_padt_raw when carrier_ok=False (dry_run=False)
        # Ensure pppoe-wan is NOT active (post-reboot zombie flush scenario)
        ppp_wan_dir = self.root / "sys/class/net/pppoe-wan"
        if ppp_wan_dir.exists():
            import shutil
            shutil.rmtree(ppp_wan_dir)
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/pppoe").write_text("Id       Address              Device\n", encoding="utf-8")

        ledger_path = self.root / "etc/ark-pppoe-ledger.json"
        ledger_path.parent.mkdir(parents=True, exist_ok=True)
        ledger_path.write_text(json.dumps({
            "wan": {
                "ac_mac": "70:72:cf:aa:bb:cc",
                "cpe_mac": "00:11:22:33:44:55",
                "device": "eth1",
                "parent_dev": "eth1",
                "vlan_id": None,
                "session_id": 0x0042,
                "session_id_hex": "0x0042",
                "host_uniq_hex": "",
            }
        }), encoding="utf-8")
        out_file = self.root / "tmp/padt_out.json"
        out_file.parent.mkdir(parents=True, exist_ok=True)

        fake_env = {
            "ARK_ROOT": "",
            "ARK_PPPOE_PADT_DRY_RUN": "0",
            "ARK_PPPOE_PADT_OUT": str(out_file),
        }
        mod.os = types.SimpleNamespace(
            environ=fake_env,
            path=os.path,
            makedirs=os.makedirs,
            getpid=os.getpid,
            fsync=os.fsync,
            chmod=os.chmod,
            replace=os.replace,
            stat=os.stat,
        )
        mod.root_path = lambda p: str(self.root / p.lstrip("/"))
        mod.wait_for_carrier = lambda _dev, _iters: False
        send_calls = []
        mod.send_padt_raw = lambda *a, **kw: (send_calls.append((a, kw)) or True)

        rc = mod.cmd_flush("")
        self.assertEqual(rc, 0)
        self.assertEqual(send_calls, [], "send_padt_raw nao deve ser chamado quando carrier_ok=False!")

        res = json.loads(out_file.read_text(encoding="utf-8"))
        self.assertEqual(len(res["flushed"]), 1)
        self.assertFalse(res["flushed"][0]["carrier_ok"])
        self.assertEqual(res["flushed"][0]["pulses"], 0)

    # ------------------------------------------------------------------
    # L3-P0-108: ark-autowan-daemon dynamic swconfig & no prod VLAN delete
    # ------------------------------------------------------------------
    def test_05_l3_p0_108_autowan_daemon_swconfig_dynamic_and_no_prod_vlan_delete(self):
        self._install_board_jsonfilter()
        # Board with switch mt7530, CPU tag 6t, WAN port 0, LAN ports 1 2 3 4, base eth1, prod VLAN 99!
        self._write_board_json({
            "switch": {
                "mt7530": {
                    "ports": [
                        {"num": 0, "role": "wan"},
                        {"num": 1, "role": "lan"},
                        {"num": 2, "role": "lan"},
                        {"num": 3, "role": "lan"},
                        {"num": 4, "role": "lan"},
                        {"num": 6, "device": "eth1"},
                    ],
                    "roles": [
                        {"role": "lan", "ports": "1 2 3 4 6t", "device": "eth1.1"},
                        {"role": "wan", "ports": "0 6t", "device": "eth1.2"},
                    ],
                }
            }
        })
        self.sb.uci_set("network.autowan=config")
        self.sb.uci_set("network.autowan.enabled=1")
        self.sb.uci_set("network.sw0=switch")
        self.sb.uci_set("network.sw0.name=mt7530")
        self.sb.uci_set("network.lan.ifname=eth1.1")
        self.sb.uci_set("network.sv1=switch_vlan")
        self.sb.uci_set("network.sv1.device=mt7530")
        self.sb.uci_set("network.sv1.vlan=1")
        self.sb.uci_set("network.sv1.ports=1 2 3 4 6t")
        # Production ISP VLAN 99 in UCI + existing netdev eth1.99!
        self.sb.uci_set("network.sv99=switch_vlan")
        self.sb.uci_set("network.sv99.device=mt7530")
        self.sb.uci_set("network.sv99.vlan=99")
        self.sb.uci_set("network.sv99.ports=0 6t")
        (self.root / "sys/class/net/eth1.99").mkdir(parents=True, exist_ok=True)

        sw_log = self.root / "tmp/swconfig.log"
        ip_log = self.root / "tmp/ip.log"
        self._spy("swconfig", f"""
echo "$*" >> "{sw_log}"
case "$*" in
    *"vlan 99"*) exit 1 ;;
    *"vlan 1 get ports"*) echo "VLAN 1: 1 2 3 4 6t"; exit 0 ;;
    *"get ports"*) echo "VLAN 15: 6t"; exit 0 ;;
    *) exit 0 ;;
esac
""")
        self._spy("ip", f'echo "$*" >> "{ip_log}"\nexit 0')
        self._spy("udhcpc", "exit 1")

        r = self.sb.run_sh(
            f'ARK_AUTOWAN_SOURCE_ONLY=1 ARK_TEST_SINGLE_PASS=1 . "{AUTOWAN_BIN}"\n'
            'init_swconfig_quarantine\n'
            'probe_swconfig_dhcp 2 || true\n'
            'printf "SW=%s BASE=%s CPU=%s WAN=%s QVID=%s\\n" "$_ARK_SW_DEV" "$_ARK_SW_BASE_DEV" "$_ARK_SW_CPU_TAG" "$_ARK_SW_WAN_PORT" "$_ARK_SW_Q_VLAN"\n'
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("SW=mt7530 BASE=eth1 CPU=6t WAN=0 QVID=15", r.stdout)

        sw_cmds = sw_log.read_text(encoding="utf-8")
        ip_cmds = ip_log.read_text(encoding="utf-8")
        self.assertNotIn("switch0", sw_cmds)
        self.assertNotIn("0t", sw_cmds)
        self.assertNotIn("vlan 99", sw_cmds)
        self.assertIn("dev mt7530 vlan 15 set ports", sw_cmds)
        self.assertIn("6t", sw_cmds)
        self.assertNotIn("eth0.99", ip_cmds)
        self.assertNotIn("delete eth1.99", ip_cmds)
        self.assertIn("link add link eth1 name eth1.15 type vlan id 15", ip_cmds)
        self.assertIn("link delete eth1.15", ip_cmds)

    # ------------------------------------------------------------------
    # L3-P0-109: ark-probe-disconnect exec python3 (no UDP flood zombie)
    # ------------------------------------------------------------------
    def test_06_l3_p0_109_probe_disconnect_exec_no_zombie(self):
        src = PROBE_BIN.read_text(encoding="utf-8")
        self.assertIn("exec python3 -c", src)
        self.assertIn("signal.SIGTERM", src)
        self.assertIn('target.encode("ascii")', src)

        # Spawn real client pointing to a local bound UDP socket and send SIGTERM
        srv = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        srv.bind(("127.0.0.1", 0))
        port = srv.getsockname()[1]
        try:
            proc = subprocess.Popen(
                ["/bin/sh", str(PROBE_BIN), "client", "127.0.0.1", str(port), "50"],
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                env=dict(os.environ, PATH=f"{self.sb.bin_dir}{os.pathsep}{os.environ.get('PATH', '')}"),
            )
            # Wait briefly for exec python3 to replace /bin/sh and send at least 1 UDP packet
            srv.settimeout(3.0)
            data, _ = srv.recvfrom(1024)
            self.assertIn(b"ARK_PROBE|", data)

            # Kill the spawned PID directly (exact mechanism speedify.sh uses!)
            proc.send_signal(signal.SIGTERM)
            stdout, stderr = proc.communicate(timeout=3.0)
            self.assertIn("RELATÓRIO DO TESTE", stdout, f"stdout={stdout!r} stderr={stderr!r}")

            # Drain any in-flight packet then verify ZERO flood continues (no orphan python3!)
            time.sleep(0.15)
            srv.setblocking(False)
            while True:
                try:
                    srv.recvfrom(1024)
                except BlockingIOError:
                    break
            time.sleep(0.25)
            with self.assertRaises(BlockingIOError, msg="Orphan python3 still flooding UDP after SIGTERM!"):
                srv.recvfrom(1024)
        finally:
            srv.close()

    # ------------------------------------------------------------------
    # L3-P0-304: pppoe-turbo.sh ELF byte 5 endianness (MIPS LE vs BE)
    # ------------------------------------------------------------------
    def test_07_l3_p0_304_pppoe_turbo_elf_endianness_mips(self):
        # Spy uname to ALWAYS return "mips" (exact Linux UTS_MACHINE on both ramips LE & ath79 BE!)
        self._spy("uname", 'echo "mips"')
        elf_le = self.root / "tmp/fake_sh_mips_le"
        elf_be = self.root / "tmp/fake_sh_mips_be"
        elf_le.parent.mkdir(parents=True, exist_ok=True)
        # ELF header: \x7fELF + EI_CLASS=1 (32-bit) + EI_DATA (1=LE, 2=BE)
        elf_le.write_bytes(b"\x7fELF\x01\x01" + b"\x00" * 10)
        elf_be.write_bytes(b"\x7fELF\x01\x02" + b"\x00" * 10)

        r_le = self.sb.run_sh(
            f'unset ARK_ARCH ARK_PROC_BYTEORDER\n'
            f'ARK_ELF_BIN="{elf_le}" . "{PPPOE_TURBO}"\n'
            f'ARK_ELF_BIN="{elf_le}" _ark_pppoe_sid_to_hex 00003412\n'
        )
        self.assertEqual(r_le.returncode, 0, r_le.stderr)
        self.assertEqual(r_le.stdout.strip(), "0x1234", "MIPS LE (ramips/mt7621) deve inverter 00003412 -> 0x1234")

        r_be = self.sb.run_sh(
            f'unset ARK_ARCH ARK_PROC_BYTEORDER\n'
            f'ARK_ELF_BIN="{elf_be}" . "{PPPOE_TURBO}"\n'
            f'ARK_ELF_BIN="{elf_be}" _ark_pppoe_sid_to_hex 00001234\n'
        )
        self.assertEqual(r_be.returncode, 0, r_be.stderr)
        self.assertEqual(r_be.stdout.strip(), "0x1234", "MIPS BE (ath79) deve manter 00001234 -> 0x1234")

    # ------------------------------------------------------------------
    # L3-P0-305: 05-ark-pppoe-babyjumbo rejects !F-1492 & hop-1-only
    # ------------------------------------------------------------------
    def test_08_l3_p0_305_babyjumbo_rejects_frag_needed_and_hop1_only(self):
        eth1_dir = self.root / "sys/class/net/eth1"
        ppp_dir = self.root / "sys/class/net/pppoe-wan"
        eth1_dir.mkdir(parents=True, exist_ok=True)
        ppp_dir.mkdir(parents=True, exist_ok=True)

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.mtu=1500")
        self.sb.uci_set("network.wan.device_mtu=1508")
        dev_sec = self.sb.run_sh("uci add network device").stdout.strip()
        self.sb.uci_set(f"network.{dev_sec}.name=eth1")
        self.sb.uci_set(f"network.{dev_sec}.mtu=1508")

        # BusyBox ping (rejects -M do, succeeds on plain -s 32 probe)
        self._spy("ping", 'for a in "$@"; do [ "$a" = "-M" ] && exit 1; done\nexit 0')
        self._spy("ip", "exit 0")

        # Case A: !F-1492 on 1500, clean hop 2 on 1492 -> MUST reject 1500 and select 1492!
        (eth1_dir / "mtu").write_text("1508\n", encoding="utf-8")
        (ppp_dir / "mtu").write_text("1500\n", encoding="utf-8")
        self._spy("traceroute", """
last=""
for a in "$@"; do last="$a"; done
if [ "$last" = "1500" ]; then
    echo " 1  100.64.0.1  1.420 ms !F-1492"
else
    echo " 1  100.64.0.1  1.420 ms"
    echo " 2  200.1.2.3  5.120 ms"
fi
exit 0
""")
        r_a = self.sb.run_sh(f'ARK_PPPOE_PROBE_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan /bin/sh "{BABY_JUMBO}"')
        self.assertEqual(r_a.returncode, 0, r_a.stderr)
        self.assertEqual((self.root / "tmp/ark-mtu-probed-wan").read_text(encoding="utf-8").strip(), "1492")

        # Case B: Hop 1 only on 1500 (hops 2 & 3 dropped), clean hop 2 on 1492 -> MUST reject 1500!
        self.sb.uci_set("network.wan.mtu=1500")
        (ppp_dir / "mtu").write_text("1500\n", encoding="utf-8")
        self._spy("traceroute", """
last=""
for a in "$@"; do last="$a"; done
if [ "$last" = "1500" ]; then
    echo " 1  100.64.0.1  1.420 ms"
    echo " 2  *"
    echo " 3  *"
else
    echo " 1  100.64.0.1  1.420 ms"
    echo " 2  200.1.2.3  4.900 ms"
fi
exit 0
""")
        r_b = self.sb.run_sh(f'ARK_PPPOE_PROBE_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan /bin/sh "{BABY_JUMBO}"')
        self.assertEqual(r_b.returncode, 0, r_b.stderr)
        self.assertEqual((self.root / "tmp/ark-mtu-probed-wan").read_text(encoding="utf-8").strip(), "1492")

        # Case C: Hop 2 responds cleanly on 1500 -> MUST approve 1500!
        self.sb.uci_set("network.wan.mtu=1500")
        (ppp_dir / "mtu").write_text("1500\n", encoding="utf-8")
        self._spy("traceroute", """
echo " 1  100.64.0.1  1.420 ms"
echo " 2  200.1.2.3  5.120 ms"
exit 0
""")
        r_c = self.sb.run_sh(f'ARK_PPPOE_PROBE_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan /bin/sh "{BABY_JUMBO}"')
        self.assertEqual(r_c.returncode, 0, r_c.stderr)
        self.assertEqual((self.root / "tmp/ark-mtu-probed-wan").read_text(encoding="utf-8").strip(), "1500")

    def test_08b_babyjumbo_and_probe_reject_silent_frag_traceroute(self):
        """BusyBox 1.37 + Linux 6.12 pode fragmentar localmente com -F; auto-teste invalida traceroute mentiroso."""
        eth1_dir = self.root / "sys/class/net/eth1"
        ppp_dir = self.root / "sys/class/net/pppoe-wan"
        eth1_dir.mkdir(parents=True, exist_ok=True)
        ppp_dir.mkdir(parents=True, exist_ok=True)
        (eth1_dir / "mtu").write_text("1508\n", encoding="utf-8")
        (ppp_dir / "mtu").write_text("1500\n", encoding="utf-8")

        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.mtu=1500")
        self._spy("ping", 'for a in "$@"; do [ "$a" = "-M" ] && exit 1; done\nexit 0')
        self._spy("ip", "exit 0")
        # Mentiroso: responde hop 1/2 sem !F mesmo para 1600/2000 bytes
        self._spy("traceroute", 'echo " 1  192.168.30.1  0.600 ms"\necho " 2  10.0.0.1  2.100 ms"\nexit 0')
        r1 = self.sb.run_sh(
            f'ARK_PPPOE_PROBE_SYNC=1 ARK_PPPOE_TR_SELFTEST=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan /bin/sh "{BABY_JUMBO}"'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual((self.root / "tmp/ark-mtu-probed-wan").read_text(encoding="utf-8").strip(), "1492")

        # Mesmo cenario em common.sh:ark_probe_path_mtu para WAN DHCP com mtu live 1492
        wan_dir = self.root / "sys/class/net/wan"
        wan_dir.mkdir(parents=True, exist_ok=True)
        (wan_dir / "mtu").write_text("1492\n", encoding="utf-8")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=wan")
        r2 = self.sb.run_sh(
            'ARK_MTU_PROBE_TEST=1 ARK_MTU_TR_SELFTEST=1 sh -c \'. "$ARK_LIB_DIR/common.sh"; ark_probe_path_mtu wan 1.1.1.1\''
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(r2.stdout.strip(), "1492")

    # ------------------------------------------------------------------
    # L3-P0-301: netwatch.sh _netwatch_probe_udp uses addrs[0].addr
    # ------------------------------------------------------------------
    def test_09_l3_p0_301_netwatch_udp_connects_socketaddress_addr(self):
        src = NETWATCH_SH.read_text(encoding="utf-8")
        m_udp = re.search(r"_netwatch_probe_udp\(\)\s*\{(.*?)\n\}", src, re.S)
        self.assertIsNotNone(m_udp)
        body = m_udp.group(1)
        self.assertIn("s.connect(addrs[0].addr)", body)
        self.assertNotIn("s.connect(addrs[0])", body)
        self.assertIn("!addrs[0].addr", body)
        self.assertIn("s.send(pkt) <= 0", body)
        self.assertIn("socket.AF_INET6", body)

    # ------------------------------------------------------------------
    # L3-P0-201: apply_wan_proto pre-validation, peerdns=1, wan6 check
    # ------------------------------------------------------------------
    def test_10_l3_p0_201_apply_wan_proto_validation_peerdns_and_wan6(self):
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.macaddr=AA:BB:CC:DD:EE:FF")
        self.sb.uci_set("network.wan.username=keep_user")

        # 1. Invalid inputs MUST fail BEFORE mutating UCI!
        for bad_call in (
            'apply_wan_proto wan pppoe "" "" "" "" "" "" ""',
            'apply_wan_proto wan static "999.1.1.1" "255.255.255.0" "" "" "" ""',
            'apply_wan_proto wan dhcp "" "" "" "" "" "not_an_ip" ""',
        ):
            r = self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                '. "$ARK_LIB_DIR/validation.sh"\n'
                '. "$ARK_LIB_DIR/modules/network.sh"\n'
                f'{bad_call}\n'
            )
            self.assertEqual(r.returncode, 2, f"Expected rc=2 for {bad_call}")
            self.assertEqual(self.sb.uci_get("network.wan.proto"), "dhcp")
            self.assertEqual(self.sb.uci_get("network.wan.macaddr"), "AA:BB:CC:DD:EE:FF")
            self.assertEqual(self.sb.uci_get("network.wan.username"), "keep_user")

        # 2. Empty dns keeps peerdns=1; custom dns sets peerdns=0
        r_empty_dns = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network.sh"\n'
            'apply_wan_proto wan dhcp "" "" "" "" "" "" "" && uci commit network\n'
        )
        self.assertEqual(r_empty_dns.returncode, 0, r_empty_dns.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.peerdns"), "1")

        r_custom_dns = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network.sh"\n'
            'apply_wan_proto wan dhcp "" "" "" "" "" "1.1.1.1 8.8.8.8" "" && uci commit network\n'
        )
        self.assertEqual(r_custom_dns.returncode, 0, r_custom_dns.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.peerdns"), "0")
        self.assertIn("1.1.1.1", self.sb.uci_get("network.wan.dns") or "")

        # 3. PPPoE with static network.wan6 existing sets ipv6=1 (NOT auto -> avoids double odhcp6c)
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        self.sb.run_sh("uci -q delete network.wan.ipv6 && uci commit network")
        r_ppp = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network.sh"\n'
            'apply_wan_proto wan pppoe user_isp secret_isp "" "" "" "" "" && uci commit network\n'
        )
        self.assertEqual(r_ppp.returncode, 0, r_ppp.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.ipv6"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.peerdns"), "1")

    # ------------------------------------------------------------------
    # L3-P0-202: apply_wan_modem_access ARK_ROOT guard & restore disable_ipv6=0
    # ------------------------------------------------------------------
    def test_11_l3_p0_202_apply_wan_modem_access_no_wan_v6_drop_and_restore(self):
        sysctl_log = self.root / "tmp/sysctl.log"
        self._spy("sysctl", f'echo "$*" >> "{sysctl_log}"\nexit 0')

        # Enabling modem access under ARK_ROOT must NOT disable_ipv6=1 on physical WAN/VLAN parent
        r1 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network.sh"\n'
            'apply_wan_modem_access wan pppoe 192.168.18.1 eth1.100 && uci commit network\n'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("network.wan_modem.ipv6"), "0")
        self.assertFalse(sysctl_log.exists(), "sysctl nao deve executar sob ARK_ROOT nem setar disable_ipv6=1!")

        # Disabling modem access cleans up wan_modem cleanly and respects ARK_ROOT
        r2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network.sh"\n'
            'apply_wan_modem_access wan pppoe "" eth1.100 && uci commit network\n'
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertIsNone(self.sb.uci_get("network.wan_modem"))
        self.assertFalse(sysctl_log.exists())

        # Verify source restores disable_ipv6=0 guarded by [ -z "${ARK_ROOT:-}" ]
        net_src = NETWORK_SH.read_text(encoding="utf-8")
        m_mod = re.search(r"apply_wan_modem_access\(\)\s*\{(.*?)\n\}", net_src, re.S)
        self.assertIsNotNone(m_mod)
        mod_body = m_mod.group(1)
        self.assertNotIn("disable_ipv6=1", mod_body.split("#")[0] + "\n".join(
            l for l in mod_body.splitlines() if not l.lstrip().startswith("#")
        ))
        self.assertIn('[ -z "${ARK_ROOT:-}" ]', mod_body)
        self.assertIn("disable_ipv6=0", mod_body)

    # ------------------------------------------------------------------
    # L3-P0-203 & L3-P0-216: mwan3_toggle user_disabled (AL-ARK-021) + lifecycle
    # ------------------------------------------------------------------
    def test_12_l3_p0_203_and_216_mwan3_user_disabled_and_auto0(self):
        mwan_log = self.root / "tmp/mwan3_init.log"
        mwan_init = self.root / "etc/init.d/mwan3"
        mwan_init.parent.mkdir(parents=True, exist_ok=True)
        mwan_init.write_text(f'#!/bin/sh\necho "$*" >> "{mwan_log}"\nexit 0\n', encoding="utf-8")
        mwan_init.chmod(0o755)

        # 1. With wan auto=0 and wan2 auto=1 -> only 1 active WAN -> mwan3-toggle 1 MUST fail rc=4
        self.sb.uci_set("network.wan.auto=0")
        self.sb.uci_set("network.wan2.auto=1")
        r_one = self.sb.run_control("mwan3-toggle", "1")
        self.assertEqual(r_one.returncode, 4, f"auto=0 WAN deveria ser ignorada: rc={r_one.returncode} out={r_one.stdout}")

        # 2. Restore wan auto=1 (2 active WANs), disable mwan3 -> writes user_disabled=1
        self.sb.uci_set("network.wan.auto=1")
        r_off = self.sb.run_control("mwan3-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mwan3.user_disabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mwan3.enabled"), "0")

        # 3. L3-P0-216: ensure_mwan3_ark_config & mwan3_sync_lifecycle MUST NOT re-enable/restart when user_disabled=1
        mwan_log.write_text("", encoding="utf-8")
        r_sync = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'ensure_mwan3_ark_config\n'
            'mwan3_sync_lifecycle\n'
        )
        self.assertEqual(r_sync.returncode, 0, r_sync.stderr)
        self.assertEqual(mwan_log.read_text(encoding="utf-8").strip(), "", "mwan3 foi religado com user_disabled=1!")

        # 4. L3-P0-216: Speedify connected also blocks ensure_mwan3_ark_config & mwan3_sync_lifecycle
        self.sb.uci_set("equipe_dashboard.mwan3.user_disabled=0")
        self.sb.uci_set("equipe_dashboard.speedify=speedify")
        self.sb.uci_set("equipe_dashboard.speedify.desired_state=connected")
        r_sp = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'ensure_mwan3_ark_config\n'
            'mwan3_sync_lifecycle\n'
        )
        self.assertEqual(r_sp.returncode, 0, r_sp.stderr)
        self.assertEqual(mwan_log.read_text(encoding="utf-8").strip(), "", "mwan3 foi religado com Speedify connected!")

        # 5. Re-enable mwan3-toggle 1 (with Speedify disconnected) clears user_disabled=0 and enables/restarts
        self.sb.uci_set("equipe_dashboard.speedify.desired_state=disconnected")
        r_on = self.sb.run_control("mwan3-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mwan3.user_disabled"), "0")
        calls = mwan_log.read_text(encoding="utf-8")
        self.assertIn("enable", calls)
        self.assertIn("restart", calls)

    # ------------------------------------------------------------------
    # L3-P0-204: wan-save validates metric conflict BEFORE mutating br-lan
    # ------------------------------------------------------------------
    def test_13_l3_p0_204_wan_save_metric_conflict_preserves_br_lan(self):
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.metric=10")
        self.sb.uci_set("network.br_lan=device")
        self.sb.uci_set("network.br_lan.name=br-lan")
        self.sb.uci_set("network.br_lan.type=bridge")
        self.sb.run_sh(
            "uci -q delete network.br_lan.ports\n"
            "uci -q add_list network.br_lan.ports=lan1\n"
            "uci -q add_list network.br_lan.ports=lan2\n"
            "uci -q add_list network.br_lan.ports=lan3\n"
            "uci commit network\n"
        )
        for p in ("lan1", "lan2", "lan3"):
            (self.root / f"sys/class/net/{p}").mkdir(parents=True, exist_ok=True)

        # Metric 10 conflicts with wan -> MUST fail rc=2 AND leave lan3 untouched in br-lan!
        res = self.sb.run_control("wan-save", "iface=wan2", "mode=wan", "device=lan3", "proto=dhcp", "metric=10")
        self.assertEqual(res.returncode, 2)
        self.assertIn("Conflito de prioridade", res.stderr)
        br_ports = (self.sb.uci_get("network.br_lan.ports") or "").split()
        self.assertIn("lan3", br_ports, "lan3 foi removida de br-lan antes da validacao de conflito de metrica!")

    # ------------------------------------------------------------------
    # L3-P0-205 & L3-P0-206: mwan-rule-add, mwan-rule-toggle, mwan-torrent-toggle
    # ------------------------------------------------------------------
    def test_14_l3_p0_205_and_206_mwan_rules_validation_collision_and_disable(self):
        # Ensure balanced policy exists in mwan3
        self.sb.uci_set("mwan3.balanced=policy")

        # L3-P0-206: Reject invalid src_ip, ports, policy
        for bad_args in (
            ["mwan-rule-add", "name=BadIP", "src_ip=999.999.1.1", "policy=balanced"],
            ["mwan-rule-add", "name=BadPort", "port_start=abc", "policy=balanced"],
            ["mwan-rule-add", "name=BadRange", "port_start=8080", "port_end=80", "policy=balanced"],
            ["mwan-rule-add", "name=BadPol", "src_ip=192.168.73.50", "policy=nonexistent_pol"],
        ):
            r = self.sb.run_control(*bad_args)
            self.assertEqual(r.returncode, 2, f"Expected rc=2 for {bad_args}, got rc={r.returncode} out={r.stdout}")

        # L3-P0-206: Two rules sharing 8-char slug ("Servidor 1" and "Servidor 2") MUST get distinct IDs <= 15 chars
        r1 = self.sb.run_control("mwan-rule-add", "name=Servidor 1", "src_ip=192.168.73.10", "proto=tcp", "port_start=443", "policy=balanced")
        self.assertEqual(r1.returncode, 0, r1.stderr)
        id1 = json.loads(r1.stdout)["id"]

        r2 = self.sb.run_control("mwan-rule-add", "name=Servidor 2", "src_ip=192.168.73.20", "proto=both", "port_start=8000", "port_end=8010", "policy=balanced")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        id2 = json.loads(r2.stdout)["id"]

        self.assertNotEqual(id1, id2, "Colisao silenciosa de slug de 8 chars sobrescreveu regra PBR!")
        self.assertLessEqual(len(id2) + 2, 15, f"Secao {id2}_t excede limite de 15 chars do mwan3!")
        self.assertEqual(self.sb.uci_get(f"mwan3.{id1}.src_ip"), "192.168.73.10")
        self.assertEqual(self.sb.uci_get(f"mwan3.{id2}_t.src_ip"), "192.168.73.20")

        # L3-P0-205: mwan-rule-toggle 0 removes use_policy & preserves in saved_use_policy; toggle 1 restores
        r_dis = self.sb.run_control("mwan-rule-toggle", id1, "0")
        self.assertEqual(r_dis.returncode, 0, r_dis.stderr)
        self.assertIsNone(self.sb.uci_get(f"mwan3.{id1}.use_policy"), "mwan3 ignora enabled=0; use_policy deve ser removida!")
        self.assertEqual(self.sb.uci_get(f"mwan3.{id1}.saved_use_policy"), "balanced")
        self.assertEqual(self.sb.uci_get(f"mwan3.{id1}.enabled"), "0")

        # Re-running ensure_mwan3_ark_config must NOT restore use_policy onto a disabled rule
        self.sb.run_control("mwan3-ensure")
        self.assertIsNone(self.sb.uci_get(f"mwan3.{id1}.use_policy"))

        r_en = self.sb.run_control("mwan-rule-toggle", id1, "1")
        self.assertEqual(r_en.returncode, 0, r_en.stderr)
        self.assertEqual(self.sb.uci_get(f"mwan3.{id1}.use_policy"), "balanced")
        self.assertIsNone(self.sb.uci_get(f"mwan3.{id1}.saved_use_policy"))

        # L3-P0-205: mwan-torrent-toggle 0 removes use_policy on all 4 tor_* rules
        r_t1 = self.sb.run_control("mwan-torrent-toggle", "1")
        self.assertEqual(r_t1.returncode, 0, r_t1.stderr)
        self.assertEqual(self.sb.uci_get("mwan3.tor_dst_tcp.use_policy"), "balanced")
        r_t0 = self.sb.run_control("mwan-torrent-toggle", "0")
        self.assertEqual(r_t0.returncode, 0, r_t0.stderr)
        for tr in ("tor_src_tcp", "tor_src_udp", "tor_dst_tcp", "tor_dst_udp"):
            self.assertIsNone(self.sb.uci_get(f"mwan3.{tr}.use_policy"), f"{tr} ainda ativo no kernel!")
            self.assertEqual(self.sb.uci_get(f"mwan3.{tr}.enabled"), "0")

    # ------------------------------------------------------------------
    # L3-P0-207 & L3-P0-208: autowan-toggle 0, autowan-wan-to-lan, autowan_can_convert_wan_json
    # ------------------------------------------------------------------
    def test_15_l3_p0_207_and_208_autowan_swconfig_dynamic_and_vlan_preservation(self):
        self._install_board_jsonfilter()
        # Board with swconfig switch0, WAN port 0, CPU tag 6t
        self._write_board_json({
            "switch": {
                "switch0": {
                    "ports": [
                        {"num": 0, "role": "wan"},
                        {"num": 1, "role": "lan"},
                        {"num": 2, "role": "lan"},
                        {"num": 3, "role": "lan"},
                        {"num": 4, "role": "lan"},
                        {"num": 6, "device": "eth0"},
                    ],
                    "roles": [
                        {"role": "lan", "ports": "1 2 3 4 6t", "device": "eth0.1"},
                        {"role": "wan", "ports": "0 6t", "device": "eth0.2"},
                    ],
                }
            }
        })
        self.sb.uci_set("network.sw0=switch")
        self.sb.uci_set("network.sw0.name=switch0")
        self.sb.uci_set("network.sv1=switch_vlan")
        self.sb.uci_set("network.sv1.device=switch0")
        self.sb.uci_set("network.sv1.vlan=1")
        self.sb.uci_set("network.sv1.ports=1 2 3 4 6t")
        self.sb.uci_set("network.sv2=switch_vlan")
        self.sb.uci_set("network.sv2.device=switch0")
        self.sb.uci_set("network.sv2.vlan=2")
        self.sb.uci_set("network.sv2.ports=0 6t")
        # Manual WAN2 VLAN 3 + Manual ISP VLAN 100 + Autowan Quarantine VLAN 99
        self.sb.uci_set("network.sv3=switch_vlan")
        self.sb.uci_set("network.sv3.device=switch0")
        self.sb.uci_set("network.sv3.vlan=3")
        self.sb.uci_set("network.sv3.ports=4 6t")
        self.sb.uci_set("network.sv100=switch_vlan")
        self.sb.uci_set("network.sv100.device=switch0")
        self.sb.uci_set("network.sv100.vlan=100")
        self.sb.uci_set("network.sv100.ports=0t 6t")
        self.sb.uci_set("network.sv99=switch_vlan")
        self.sb.uci_set("network.sv99.device=switch0")
        self.sb.uci_set("network.sv99.vlan=99")
        self.sb.uci_set("network.sv99.ports=6t")

        # L3-P0-208: autowan-wan-to-lan uses dynamic WAN port 0 (NOT hardcoded 5) and updates sqm.wan1
        sw_log = self.root / "tmp/sw_check.log"
        self._spy("swconfig", f'echo "$*" >> "{sw_log}"\ncase "$*" in *"port 0 get link"*) echo "port:0 link:up";; *) echo "link:down";; esac\nexit 0')
        self.sb.uci_set("network.autowan=config")
        self.sb.uci_set("network.autowan.enabled=1")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.interface=stale_dev")

        r_w2l_on = self.sb.run_control("autowan-wan-to-lan", "1")
        self.assertEqual(r_w2l_on.returncode, 0, r_w2l_on.stderr)
        v1_ports = (self.sb.uci_get("network.sv1.ports") or "").split()
        v2_ports = (self.sb.uci_get("network.sv2.ports") or "").split()
        self.assertIn("0", v1_ports, "Porta WAN dinamica 0 deve entrar na VLAN 1!")
        self.assertNotIn("5", v1_ports, "Porta 5 hardcoded nao deve ser usada!")
        self.assertNotIn("0", v2_ports, "Porta WAN dinamica 0 deve sair da VLAN 2!")

        r_w2l_off = self.sb.run_control("autowan-wan-to-lan", "0")
        self.assertEqual(r_w2l_off.returncode, 0, r_w2l_off.stderr)
        v2_ports_back = (self.sb.uci_get("network.sv2.ports") or "").split()
        self.assertIn("0", v2_ports_back)
        self.assertEqual(self.sb.uci_get("sqm.wan1.interface"), "eth0.2")

        # L3-P0-208: autowan_can_convert_wan_json checks dynamic port 0 via swconfig (NOT port 5)
        r_can = self.sb.run_control("autowan-can-convert-wan")
        self.assertEqual(r_can.returncode, 0, r_can.stderr)
        can_data = json.loads(r_can.stdout)
        self.assertTrue(can_data["carrier"], f"Esperava carrier=true na porta dinamica 0: {can_data}")
        self.assertIn("port 0 get link", sw_log.read_text(encoding="utf-8"))
        self.assertNotIn("port 5 get link", sw_log.read_text(encoding="utf-8"))

        # L3-P0-207: autowan-toggle 0 deletes ONLY quarantine VLAN 99 and preserves manual VLAN 3 & 100!
        r_aw0 = self.sb.run_control("autowan-toggle", "0")
        self.assertEqual(r_aw0.returncode, 0, r_aw0.stderr)
        self.assertIsNone(self.sb.uci_get("network.sv99"))
        self.assertEqual(self.sb.uci_get("network.sv3.vlan"), "3", "VLAN manual de WAN2 (3) foi destruida!")
        self.assertEqual(self.sb.uci_get("network.sv100.vlan"), "100", "VLAN manual ISP (100) foi destruida!")

    # ------------------------------------------------------------------
    # L3-P0-209: wan-optimize-set auto+baby_jumbo, PPPoE manual_mtu +8, enable_sqm=0
    # ------------------------------------------------------------------
    def test_16_l3_p0_209_wan_optimize_set_babyjumbo_pppoe_plus8_and_sqm0(self):
        # wan2 in RouterSandbox is proto=pppoe
        # 1. mtu_mode=auto + baby_jumbo=0 MUST disable Baby Jumbo (1492, no device_mtu)
        r_bj0 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=auto", "baby_jumbo=0")
        self.assertEqual(r_bj0.returncode, 0, r_bj0.stderr)
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1492")
        self.assertIsNone(self.sb.uci_get("network.wan2.device_mtu"))

        # 2. mtu_mode=auto + baby_jumbo=1 MUST enable Baby Jumbo (1500 / 1508)
        r_bj1 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=auto", "baby_jumbo=1")
        self.assertEqual(r_bj1.returncode, 0, r_bj1.stderr)
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1500")
        self.assertEqual(self.sb.uci_get("network.wan2.device_mtu"), "1508")

        # 3. manual_mtu > 1500 on PPPoE MUST add +8 to device_mtu (RFC 4638)
        r_m1504 = self.sb.run_control("wan-optimize-set", "iface=wan2", "mtu_mode=manual", "manual_mtu=1504")
        self.assertEqual(r_m1504.returncode, 0, r_m1504.stderr)
        self.assertEqual(self.sb.uci_get("network.wan2.mtu"), "1504")
        self.assertEqual(self.sb.uci_get("network.wan2.device_mtu"), "1512")

        # 4. enable_sqm=0 MUST disable SQM even when flow_offload=0
        self.sb.uci_set("sqm.wan2=queue")
        self.sb.uci_set("sqm.wan2.enabled=1")
        r_sq0 = self.sb.run_control("wan-optimize-set", "iface=wan2", "flow_offload=0", "enable_sqm=0")
        self.assertEqual(r_sq0.returncode, 0, r_sq0.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan2.enabled"), "0")

    # ------------------------------------------------------------------
    # L3-P0-210: system_network_mode_set validation, @wifi-iface[N], rescue on br-lan
    # ------------------------------------------------------------------
    def test_17_l3_p0_210_system_network_mode_set_validation_anon_wifi_and_rescue(self):
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.proto=static")

        # 1. Invalid static ap_ip/ap_mask/ap_gw/ap_dns MUST fail rc=2 BEFORE mutating network.lan
        for bad in (
            ["system-network-mode-set", "ap", "static", "999.1.1.1", "255.255.255.0", "192.168.1.1", "1.1.1.1"],
            ["system-network-mode-set", "ap", "static", "192.168.1.2", "bad_mask", "192.168.1.1", "1.1.1.1"],
            ["system-network-mode-set", "ap", "static", "192.168.1.2", "255.255.255.0", "bad_gw", "1.1.1.1"],
            ["system-network-mode-set", "ap", "static", "192.168.1.2", "255.255.255.0", "192.168.1.1", "bad_dns"],
        ):
            r = self.sb.run_control(*bad)
            self.assertEqual(r.returncode, 2, f"Expected rc=2 for {bad}")
            self.assertEqual(self.sb.uci_get("network.lan.ipaddr"), "192.168.73.1")

        # 2. Anonymous @wifi-iface[0] disabled under hub_wifi_policy=off + rescue uses br-lan in swconfig
        self._spy("swconfig", "exit 0")
        self.sb.uci_set("network.sw0=switch")
        self.sb.uci_set("network.sw0.name=switch0")
        self.sb.uci_set("network.sv1=switch_vlan")
        self.sb.uci_set("network.sv1.vlan=1")
        self.sb.uci_set("network.sv1.ports=1 2 3 4 0t")
        self.sb.run_sh(
            "uci add wireless wifi-iface >/dev/null\n"
            "uci set wireless.@wifi-iface[-1].device=radio0\n"
            "uci set wireless.@wifi-iface[-1].disabled=0\n"
            "uci commit wireless\n"
        )
        r_hub = self.sb.run_control(
            "system-network-mode-set", "hub", "static",
            "192.168.1.2", "255.255.255.0", "192.168.1.1", "1.1.1.1", "off",
        )
        self.assertEqual(r_hub.returncode, 0, r_hub.stderr)
        self.assertEqual(self.sb.uci_get("wireless.@wifi-iface[0].disabled"), "1", "Secao anonima @wifi-iface[0] nao foi desativada!")
        self.assertEqual(self.sb.uci_get("network.rescue.ifname"), "br-lan", "rescue nao pode ser colocado em eth0.1 escrava de br-lan!")
        self.assertIsNone(self.sb.uci_get("network.rescue.device"))

    # ------------------------------------------------------------------
    # L3-P0-215: mwan3_reorder_rules precedence & dynamic default_rule_v4
    # ------------------------------------------------------------------
    def test_18_l3_p0_215_mwan3_reorder_rules_precedence_and_dynamic_default(self):
        # Populate >100 mwan3 sections so fixed index 99 would collide if still present
        setup_lines = [
            "uci -q set mwan3.bypass_pvt192=rule",
            "uci -q set mwan3.ssh=rule",
            "uci -q set mwan3.https=rule",
            "uci -q set mwan3.safe_gaming_udp=rule",
            "uci -q set mwan3.pbr_srv=rule",
            "uci -q set mwan3.tor_dst_tcp=rule",
            "uci -q set mwan3.dev_pool1=rule",
            "uci -q set mwan3.dev_pool2=rule",
            "uci -q set mwan3.default_rule_v4=rule",
        ]
        for i in range(105):
            setup_lines.append(f"uci -q set mwan3.ark_dev_{i:03d}=rule")
        setup_lines.append("uci commit mwan3")
        self.sb.run_sh("\n".join(setup_lines))

        reorder_log = self.root / "tmp/uci_reorder.log"
        real_uci = Path(self.sb.bin_dir) / "uci"
        real_uci_bak = Path(self.sb.bin_dir) / "uci.real"
        real_uci.rename(real_uci_bak)
        real_uci.write_text(
            f'#!/bin/sh\n'
            f'for a in "$@"; do\n'
            f'  if [ "$a" = "reorder" ]; then echo "$*" >> "{reorder_log}"; break; fi\n'
            f'done\n'
            f'exec "{real_uci_bak}" "$@"\n',
            encoding="utf-8",
        )
        real_uci.chmod(0o755)

        r = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'mwan3_reorder_rules\n'
        )
        self.assertEqual(r.returncode, 0, r.stderr)

        positions = {}
        for line in reorder_log.read_text(encoding="utf-8").splitlines():
            m = re.search(r"mwan3\.([^=\s]+)=([0-9]+)", line)
            if m:
                positions[m.group(1)] = int(m.group(2))

        for rule_above in ("ssh", "https", "safe_gaming_udp", "pbr_srv", "tor_dst_tcp"):
            self.assertIn(rule_above, positions)
            self.assertLess(
                positions[rule_above],
                positions["dev_pool1"],
                f"Regra {rule_above} (pos={positions[rule_above]}) deve ficar ACIMA de dev_pool1 (pos={positions['dev_pool1']})!",
            )
        self.assertLess(positions["dev_pool1"], positions["dev_pool2"])
        self.assertLess(positions["dev_pool2"], positions["default_rule_v4"])
        self.assertGreater(positions["default_rule_v4"], 99, "default_rule_v4 nao pode usar indice fixo 99!")


if __name__ == "__main__":
    unittest.main()
