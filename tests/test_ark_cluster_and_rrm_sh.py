#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router TDD Suite — Phases 1 & 2 Shell/CGI Control Plane & Smart RRM
Covers:
  1. Pure POSIX RFC 2104 / RFC 4231 HMAC-SHA256 in rrm.sh WITHOUT openssl in PATH (sh + dash).
  2. Constant-time comparison (ark_cluster_const_eq).
  3. ark-cluster-api CGI: permissions (0755), AUD-003 TLS hygiene, LAN/WG/ZT vs WAN/guest/fe80 perimeter,
     GET ?op=nonce (32-hex, TTL 30s), Authorization: ARK-HMAC-SHA256 (rejecting X-ARK-*),
     anti-replay single-use nonce, +-60s window & clock<2024 fallback, heartbeat -> /tmp/ark-cluster-peers.json.
  4. ark-cluster-api telemetry, plan_apply, plan_ack & ark_cluster_http_call with redirect_https=1 + local CA.
  5. ark_rrm_apply_live_txpower: Issue #22855 (>= 1 dBm floor) + Flash write throttle (>= 6h) + saved_txpower_*.
  6. ark_rrm_apply_csa (ubus switch_chan, no wifi reload, fallback reload) & adaptive rollback watchdog pausing on DFS-CAC-START.
  7. Qualcomm QSDK ark_qca_coldboot_busy() guard across telemetry, live TX, CSA, and CGI plan_apply.
  8. All 6 equipe-dashboard-control RPCs: rrm-status, rrm-config-set, rrm-simulate, rrm-apply, cluster-reconnect, cluster-peers (+ quiet gate).
  9. dhcp_fingerprint.sh executing cleanly under dnsmasq ujail PATH without `tr`.
"""
import hashlib
import hmac
import json
import os
import shutil
import stat
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

import test_harness
from test_harness import RouterSandbox

REPO_DIR = Path(__file__).resolve().parent.parent
RRM_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "modules" / "rrm.sh"
CLUSTER_API = REPO_DIR / "root" / "www" / "cgi-bin" / "ark-cluster-api"
CONTROL_CLI = REPO_DIR / "root" / "usr" / "sbin" / "equipe-dashboard-control"
DHCP_FP_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "dhcp_fingerprint.sh"


def _parse_cgi_response(raw_stdout: str):
    sep = "\r\n\r\n" if "\r\n\r\n" in raw_stdout else "\n\n"
    head, _, body = raw_stdout.partition(sep)
    status = 200
    for line in head.splitlines():
        if line.lower().startswith("status:"):
            parts = line.split(":", 1)[1].strip().split()
            if parts and parts[0].isdigit():
                status = int(parts[0])
    return status, head, body.strip()


def _sign_hmac(token: str, method: str, op: str, node: str, ts: int, nonce: str, body: str) -> str:
    body_sha = hashlib.sha256(body.encode("utf-8")).hexdigest()
    canonical = f"{method}|{op}|{node}|{ts}|{nonce}|{body_sha}"
    sig = hmac.new(token.encode("utf-8"), canonical.encode("utf-8"), hashlib.sha256).hexdigest()
    return f"ARK-HMAC-SHA256 node={node},ts={ts},nonce={nonce},sig={sig}"


class TestArkClusterAndRrmSh(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        for cmd_name, body in [("sleep", "exit 0"), ("wifi", "exit 0")]:
            self._write_mock_bin(cmd_name, body)

    def tearDown(self):
        self.sb.cleanup()

    def _write_mock_bin(self, name: str, body: str) -> Path:
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        p.chmod(0o755)
        return p

    def _call_cgi(self, method: str, query: str, body: str = "", extra_env=None):
        env = os.environ.copy()
        env["PATH"] = self.sb.bin_dir + os.pathsep + env.get("PATH", "")
        env["UCI_CONFIG_DIR"] = self.sb.etc_config
        env["ARK_ROOT"] = self.sb.temp_dir
        env["ARK_LIB_DIR"] = str(REPO_DIR / "root" / "usr" / "lib" / "ark")
        if test_harness._UCI_SOCK_PATH:
            env["ARK_MOCK_SOCK"] = test_harness._UCI_SOCK_PATH
        env.update(
            {
                "REQUEST_METHOD": method,
                "QUERY_STRING": query,
                "REMOTE_ADDR": "192.168.73.10",
                "HTTP_HOST": "192.168.73.1",
                "CONTENT_LENGTH": str(len(body.encode("utf-8"))) if method == "POST" else "0",
            }
        )
        if extra_env:
            env.update(extra_env)
        res = subprocess.run(
            ["/bin/sh", str(CLUSTER_API)],
            input=body,
            text=True,
            capture_output=True,
            env=env,
            timeout=15,
        )
        self.assertEqual(res.returncode, 0, f"CGI exited {res.returncode}: stderr={res.stderr}")
        return _parse_cgi_response(res.stdout)

    # ------------------------------------------------------------------
    # 1. Pure POSIX RFC 2104 / RFC 4231 HMAC-SHA256 without openssl
    # ------------------------------------------------------------------
    def test_01_rfc2104_hmac_sha256_pure_posix_no_openssl(self):
        with tempfile.TemporaryDirectory(prefix="ark_no_openssl_") as bin_tmp:
            bin_dir = Path(bin_tmp)
            for tool in ("sh", "awk", "sha256sum", "shasum", "hexdump", "od", "tr", "cat", "sed", "head", "printf"):
                src = shutil.which(tool)
                if src:
                    os.symlink(src, bin_dir / tool)

            # Confirm openssl is completely absent from this PATH
            env = {
                "PATH": str(bin_dir),
                "ARK_LIB_DIR": str(REPO_DIR / "root" / "usr" / "lib" / "ark"),
                "ARK_ROOT": str(self.root),
            }
            chk = subprocess.run(["/bin/sh", "-c", "command -v openssl"], env=env, capture_output=True, text=True)
            self.assertNotEqual(chk.returncode, 0, "openssl must NOT be in test PATH")

            vectors = [
                # RFC 4231 Test Case 1 (20 bytes 0x0b)
                ("hex:" + "0b" * 20, "Hi There", "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"),
                # RFC 4231 Test Case 2 (ASCII "Jefe")
                ("Jefe", "what do ya want for nothing?", "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"),
                # RFC 4231 Test Case 6 (131 bytes 0xaa -> key > 64B must hash key first!)
                (
                    "hex:" + "aa" * 131,
                    "Test Using Larger Than Block-Size Key - Hash Key First",
                    "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54",
                ),
                # RFC 4231 Test Case 7 (131 bytes 0xaa + 152-byte data)
                (
                    "hex:" + "aa" * 131,
                    "This is a test using a larger than block-size key and a larger than block-size data. "
                    "The key needs to be hashed before being used by the HMAC algorithm.",
                    "9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2",
                ),
                # Long ASCII key (> 64 bytes)
                (
                    "K" * 100,
                    "POST|heartbeat|aa:bb:cc:dd:ee:02|1760000000|deadbeef|abc",
                    hmac.new(b"K" * 100, b"POST|heartbeat|aa:bb:cc:dd:ee:02|1760000000|deadbeef|abc", hashlib.sha256).hexdigest(),
                ),
                # Empty message and empty key
                ("", "", hmac.new(b"", b"", hashlib.sha256).hexdigest()),
                ("0123456789abcdef" * 4, "", hmac.new(b"0123456789abcdef" * 4, b"", hashlib.sha256).hexdigest()),
            ]

            shells = ["/bin/sh"]
            if shutil.which("dash"):
                shells.append(shutil.which("dash"))

            for sh_bin in shells:
                for key, msg, expected in vectors:
                    r = subprocess.run(
                        [sh_bin, "-c", '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_hmac_sha256 "$1" "$2"', "_", key, msg],
                        env=env,
                        capture_output=True,
                        text=True,
                        timeout=10,
                    )
                    self.assertEqual(r.returncode, 0, f"{sh_bin} failed for key={key[:12]}: {r.stderr}")
                    self.assertEqual(r.stdout.strip(), expected, f"{sh_bin} HMAC mismatch for key={key[:12]}")

        # Parity check: pure POSIX vs openssl fast-path must match identically
        tok = "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08"
        msg = "POST|telemetry|aa:bb:cc:dd:ee:02|1760000000|0123456789abcdef0123456789abcdef|e3b0c442"
        r_pure = self.sb.run_sh(
            f'ARK_CLUSTER_HMAC_PURE=1; export ARK_CLUSTER_HMAC_PURE; . "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_hmac_sha256 "{tok}" "{msg}"'
        )
        r_fast = self.sb.run_sh(
            f'ARK_CLUSTER_HMAC_PURE=0; export ARK_CLUSTER_HMAC_PURE; . "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_hmac_sha256 "{tok}" "{msg}"'
        )
        expected_tok = hmac.new(tok.encode(), msg.encode(), hashlib.sha256).hexdigest()
        self.assertEqual(r_pure.stdout.strip(), expected_tok)
        self.assertEqual(r_fast.stdout.strip(), expected_tok)

    # ------------------------------------------------------------------
    # 2. Constant-time comparison
    # ------------------------------------------------------------------
    def test_02_constant_time_compare(self):
        a = "a" * 64
        b_same = "a" * 64
        b_first = "b" + "a" * 63
        b_mid = "a" * 31 + "b" + "a" * 32
        b_last = "a" * 63 + "b"
        b_short = "a" * 63

        cmd = (
            '. "$ARK_LIB_DIR/modules/rrm.sh"\n'
            f'ark_cluster_const_eq "{a}" "{b_same}"; printf "same=%d\\n" "$?"\n'
            f'ark_cluster_const_eq "{a}" "{b_first}"; printf "first=%d\\n" "$?"\n'
            f'ark_cluster_const_eq "{a}" "{b_mid}"; printf "mid=%d\\n" "$?"\n'
            f'ark_cluster_const_eq "{a}" "{b_last}"; printf "last=%d\\n" "$?"\n'
            f'ark_cluster_const_eq "{a}" "{b_short}"; printf "short=%d\\n" "$?"\n'
            'ark_cluster_const_eq "" ""; printf "empty=%d\\n" "$?"\n'
        )
        r = self.sb.run_sh(cmd)
        self.assertEqual(r.stdout.strip().splitlines(), ["same=0", "first=1", "mid=1", "last=1", "short=1", "empty=1"])

    # ------------------------------------------------------------------
    # 3. ark-cluster-api: permissions, AUD-003, perimeter, nonce, HMAC, anti-replay
    # ------------------------------------------------------------------
    def test_03_cluster_api_perimeter_nonce_hmac_and_antireplay(self):
        # AL-ARK-025: executable 0755
        mode = stat.S_IMODE(CLUSTER_API.stat().st_mode)
        self.assertEqual(mode & 0o755, 0o755, f"ark-cluster-api must be 0755, got {oct(mode)}")

        # AUD-003: zero hardcoded insecure TLS flags in rrm.sh and ark-cluster-api
        for p in (RRM_SH, CLUSTER_API):
            txt = p.read_text(encoding="utf-8")
            self.assertNotIn("--no-check-certificate", txt, f"{p.name} must not hardcode --no-check-certificate")
            self.assertNotRegex(txt, r"\bcurl\b[^\n]*\s-[A-Za-z]*k(?:\s|$)", f"{p.name} must not hardcode curl -k")

        # Configure LAN + cluster_token + mock `ip route get`
        self.sb.uci_set("network.lan=interface")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        self.sb.uci_set("network.lan.device=br-lan")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.device=eth1")
        token = "a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90"
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set(f"equipe_dashboard.mesh.cluster_token={token}")

        self._write_mock_bin(
            "ip",
            'target="$4"\n'
            'case "$target" in\n'
            '  192.168.73.*) echo "$target dev br-lan src 192.168.73.1" ;;\n'
            '  10.99.0.*)    echo "$target dev wg0 src 10.99.0.1" ;;\n'
            '  10.147.20.*)  echo "$target dev zt0 src 10.147.20.1" ;;\n'
            '  192.168.88.*) echo "$target dev br-guest src 192.168.88.1" ;;\n'
            '  203.0.113.*)  echo "$target dev pppoe-wan src 203.0.113.1" ;;\n'
            '  198.51.100.*) echo "$target dev eth1 src 198.51.100.1" ;;\n'
            '  *)            echo "$target dev pppoe-wan src 203.0.113.1" ;;\n'
            'esac\n',
        )

        # Perimeter rejections: WAN pppoe, WAN eth1, Guest, unscoped fe80::, DNS Host header
        for label, extra in [
            ("WAN pppoe", {"REMOTE_ADDR": "203.0.113.55"}),
            ("WAN eth1", {"REMOTE_ADDR": "198.51.100.9"}),
            ("Guest", {"REMOTE_ADDR": "192.168.88.20"}),
            ("Unscoped fe80", {"REMOTE_ADDR": "fe80::1234"}),
            ("DNS Host rebind", {"HTTP_HOST": "evil.attacker.com"}),
            ("No REMOTE_ADDR", {"REMOTE_ADDR": ""}),
        ]:
            st, _, _ = self._call_cgi("GET", "op=nonce", extra_env=extra)
            self.assertEqual(st, 403, f"{label} must be rejected with 403, got {st}")

        # Allowed peers: LAN, WireGuard wg0, ZeroTier zt0
        for peer_ip in ("192.168.73.10", "10.99.0.2", "10.147.20.5"):
            st, _, body = self._call_cgi("GET", "op=nonce", extra_env={"REMOTE_ADDR": peer_ip})
            self.assertEqual(st, 200, f"Peer {peer_ip} should get nonce 200, got {st}: {body}")
            data = json.loads(body)
            self.assertTrue(data["ok"])
            self.assertRegex(data["nonce"], r"^[0-9a-f]{32}$")

        # Issue nonce for authenticated heartbeat
        now_ts = int(time.time())
        st, _, body = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce = json.loads(body)["nonce"]

        hb_payload = json.dumps(
            {
                "node_id": "aa:bb:cc:dd:ee:10",
                "hostname": "Cudy-WR3000",
                "platform": "mac80211",
                "backhaul_type": "wired",
                "uptime": 4200,
                "coldboot_busy": False,
                "plan_epoch": 7,
                "radios": [{"band": "5g", "channel": 149, "width": 80, "txpower": 20}],
            }
        )

        # Reject X-ARK-* header without Authorization
        st_x, _, _ = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_X_ARK_TOKEN": token, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)},
        )
        self.assertEqual(st_x, 403, "X-ARK-* without Authorization must be rejected")

        # Reject bad HMAC signature (nonce must NOT be consumed by invalid auth or still blocked)
        bad_auth = _sign_hmac("wrong_token_0123456789", "POST", "heartbeat", "aa:bb:cc:dd:ee:10", now_ts, nonce, hb_payload)
        st_bad, _, _ = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_AUTHORIZATION": bad_auth, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)},
        )
        self.assertEqual(st_bad, 403)

        # Reject timestamp outside +-60s when clock >= 2024
        stale_auth = _sign_hmac(token, "POST", "heartbeat", "aa:bb:cc:dd:ee:10", now_ts - 120, nonce, hb_payload)
        st_stale, _, _ = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_AUTHORIZATION": stale_auth, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)},
        )
        self.assertEqual(st_stale, 403)

        # Valid HMAC + valid nonce -> 200 OK + updates /tmp/ark-cluster-peers.json
        good_auth = _sign_hmac(token, "POST", "heartbeat", "aa:bb:cc:dd:ee:10", now_ts, nonce, hb_payload)
        st_ok, _, body_ok = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_AUTHORIZATION": good_auth, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)},
        )
        self.assertEqual(st_ok, 200, body_ok)
        self.assertTrue(json.loads(body_ok)["ok"])

        peers_json = json.loads((self.root / "tmp" / "ark-cluster-peers.json").read_text(encoding="utf-8"))
        self.assertEqual(len(peers_json["peers"]), 1)
        self.assertEqual(peers_json["peers"][0]["ip"], "192.168.73.10")
        self.assertEqual(peers_json["peers"][0]["hostname"], "Cudy-WR3000")
        self.assertEqual(peers_json["peers"][0]["plan_epoch"], 7)
        self.assertEqual(peers_json["peers"][0]["radios"][0]["channel"], 149)

        # Anti-replay: re-sending exact same signed request MUST fail 403
        st_rep, _, body_rep = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_AUTHORIZATION": good_auth, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)},
        )
        self.assertEqual(st_rep, 403, f"Replayed nonce must be rejected 403, got {st_rep}: {body_rep}")

        # Unsynced clock (< 2024 / no NTP): valid single-use nonce still accepted regardless of ts skew
        st_n2, _, body_n2 = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": "100000"})
        nonce2 = json.loads(body_n2)["nonce"]
        nontp_auth = _sign_hmac(token, "POST", "heartbeat", "aa:bb:cc:dd:ee:10", 500, nonce2, hb_payload)
        st_nontp, _, body_nontp = self._call_cgi(
            "POST",
            "op=heartbeat",
            body=hb_payload,
            extra_env={"HTTP_AUTHORIZATION": nontp_auth, "ARK_CLUSTER_NOW_EPOCH": "100000"},
        )
        self.assertEqual(st_nontp, 200, f"No-NTP clock with valid nonce must succeed: {body_nontp}")

    # ------------------------------------------------------------------
    # 4. CGI telemetry, plan_apply, plan_ack & ark_cluster_http_call TLS
    # ------------------------------------------------------------------
    def test_04_telemetry_plan_apply_ack_and_http_call_tls(self):
        self.sb.uci_set("network.lan=interface")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        token = "f0e1d2c3b4a5968778695a4b3c2d1e0ff0e1d2c3b4a5968778695a4b3c2d1e0f"
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set(f"equipe_dashboard.mesh.cluster_token={token}")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.channel=1")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio0.txpower=20")
        self.sb.uci_set("wireless.ap0=wifi-iface")
        self.sb.uci_set("wireless.ap0.device=radio0")
        self.sb.uci_set("wireless.ap0.mode=ap")
        self.sb.uci_set("wireless.ap0.ifname=phy0-ap0")

        self._write_mock_bin("ip", 'echo "$4 dev br-lan src 192.168.73.1"')
        self._write_mock_bin(
            "iwinfo",
            'case "$2" in\n'
            '  info) printf "phy0-ap0 ESSID: \\"ARK\\"\\n  Access Point: AA:BB:CC:DD:EE:01\\n  Channel: 1 (2.412 GHz)  HT Mode: HE20\\n  Tx-Power: 20 dBm  Noise: -92 dBm\\n" ;;\n'
            '  freqlist) printf "  2.412 GHz (Channel 1)\\n  2.437 GHz (Channel 6)\\n  2.462 GHz (Channel 11)\\n" ;;\n'
            '  txpowerlist) printf "  10 dBm (10 mW)\\n  20 dBm (100 mW)\\n" ;;\n'
            'esac\n',
        )
        self._write_mock_bin(
            "iw",
            'if [ "$3" = "survey" ]; then\n'
            '  printf "Survey data from phy0-ap0\\n\\tfrequency:\\t2412 MHz [in use]\\n\\tnoise:\\t-92 dBm\\n\\tchannel active time:\\t1000 ms\\n\\tchannel busy time:\\t350 ms\\n\\tchannel transmit time:\\t50 ms\\n"\n'
            'elif [ "$3" = "station" ]; then\n'
            '  printf "Station 11:22:33:44:55:66 (on phy0-ap0)\\n\\tsignal:\\t-67 dBm\\n\\tsignal avg:\\t-67 dBm\\n\\ttx packets:\\t1000\\n\\ttx retries:\\t40\\n\\ttx failed:\\t97\\n\\ttx bitrate:\\t19.5 MBit/s MCS 4\\n"\n'
            'fi\n',
        )

        now_ts = int(time.time())
        _, _, n_body = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce = json.loads(n_body)["nonce"]
        body = '{"scan":"none"}'
        auth = _sign_hmac(token, "POST", "telemetry", "aa:bb:cc:dd:ee:01", now_ts, nonce, body)
        st, _, t_body = self._call_cgi(
            "POST", "op=telemetry", body=body, extra_env={"HTTP_AUTHORIZATION": auth, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)}
        )
        self.assertEqual(st, 200, t_body)
        telem = json.loads(t_body)
        self.assertTrue(telem["ok"])
        self.assertEqual(telem["platform"], "mac80211")
        self.assertFalse(telem["coldboot_busy"])
        r0 = telem["radios"][0]
        self.assertEqual(r0["survey"]["busy_ms"], 350)
        self.assertEqual(r0["freqlist"], [1, 6, 11])
        self.assertTrue(r0["chd"]["chd_veto"], "CAMERA-PORTA-GARAGEM (-67 dBm, 9.7% tx_failed, MCS 4) must trigger CHD veto")

        # plan_apply + plan_ack via CGI
        _, _, n2_body = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce2 = json.loads(n2_body)["nonce"]
        plan_body = json.dumps(
            {"plan_epoch": 9001, "mode": "live_tx", "uci_radio": "radio0", "ifname": "phy0-ap0", "txpower": 17, "force_commit": 1}
        )
        auth2 = _sign_hmac(token, "POST", "plan_apply", "aa:bb:cc:dd:ee:01", now_ts, nonce2, plan_body)
        st2, _, p_body = self._call_cgi(
            "POST", "op=plan_apply", body=plan_body, extra_env={"HTTP_AUTHORIZATION": auth2, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)}
        )
        self.assertEqual(st2, 200, p_body)
        self.assertEqual(json.loads(p_body)["method"], "live_tx")
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "17")
        self.assertFalse((self.root / "tmp" / "ark_mutation.lock").exists(), "Mutation lock must be released after plan_apply")

        # plan_ack cancels rollback & clears rollback snapshot
        _, _, n3_body = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce3 = json.loads(n3_body)["nonce"]
        ack_body = '{"plan_epoch":9001}'
        auth3 = _sign_hmac(token, "POST", "plan_ack", "aa:bb:cc:dd:ee:01", now_ts, nonce3, ack_body)
        st3, _, a_body = self._call_cgi(
            "POST", "op=plan_ack", body=ack_body, extra_env={"HTTP_AUTHORIZATION": auth3, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)}
        )
        self.assertEqual(st3, 200, a_body)
        self.assertTrue((self.root / "tmp" / "ark-rrm-ack.9001").exists())
        self.assertFalse((self.root / "tmp" / "ark-rrm-rollback.json").exists())

        # plan_stage (802.11s synchronized staging) enforces rollback_sec >= apply_in_sec + 90 and rejects master_ip flag injection
        ping_log = self.root / "tmp" / "ping_args.log"
        self._write_mock_bin("ping", f'printf "%s\\n" "$*" >> "{ping_log}"\nexit 0')
        _, _, n4_body = self._call_cgi("GET", "op=nonce&glob=*", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce4 = json.loads(n4_body)["nonce"]
        stage_body = json.dumps(
            {
                "plan_epoch": 9002,
                "apply_in_sec": 10,
                "mode": "reload",
                "uci_radio": "radio0",
                "channel": 11,
                "master_ip": "-I eth0 127.0.0.1",
            }
        )
        auth4 = _sign_hmac(token, "POST", "plan_stage", "aa:bb:cc:dd:ee:01", now_ts, nonce4, stage_body)
        st4, _, s_body = self._call_cgi(
            "POST", "op=plan_stage", body=stage_body, extra_env={"HTTP_AUTHORIZATION": auth4, "ARK_CLUSTER_NOW_EPOCH": str(now_ts)}
        )
        self.assertEqual(st4, 200, s_body)
        s_data = json.loads(s_body)
        self.assertTrue(s_data["staged"])
        self.assertGreaterEqual(s_data["rollback_sec"], 100)
        # Cleanly ACK staged epoch so background worker exits immediately and verify no flag injection in ping
        time.sleep(0.15)
        self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_ack_plan 9002')
        if ping_log.exists():
            p_txt = ping_log.read_text(encoding="utf-8")
            self.assertNotIn("-I eth0", p_txt, "Invalid master_ip must never reach ping flags")
            self.assertIn("192.168.73.10", p_txt)

        # ark_cluster_http_call with redirect_https=1 and local CA (/etc/ark-router/ark-router-ca.crt)
        ca_path = self.root / "etc" / "ark-router" / "ark-router-ca.crt"
        ca_path.parent.mkdir(parents=True, exist_ok=True)
        ca_path.write_text("-----BEGIN CERTIFICATE-----\nLOCALCA\n-----END CERTIFICATE-----\n", encoding="utf-8")
        certs_path = self.root / "etc" / "ssl" / "certs" / "ca-certificates.crt"
        certs_path.parent.mkdir(parents=True, exist_ok=True)
        certs_path.write_text("-----BEGIN CERTIFICATE-----\nSYSCA\n-----END CERTIFICATE-----\n", encoding="utf-8")
        self.sb.uci_set("uhttpd.main=uhttpd")
        self.sb.uci_set("uhttpd.main.redirect_https=1")

        curl_log = self.root / "tmp" / "curl_calls.log"
        self._write_mock_bin(
            "curl",
            f'printf "%s\\n" "$*" >> "{curl_log}"\n'
            'case "$*" in\n'
            '  *op=nonce*) printf \'{"ok":true,"nonce":"0123456789abcdef0123456789abcdef","ts":1760000000}\\n\' ;;\n'
            '  *op=heartbeat*) printf \'{"ok":true,"op":"heartbeat"}\\n\' ;;\n'
            'esac\n',
        )
        r_http = self.sb.run_sh(
            'ARK_TLS_CLOCK_EPOCH=1760000000; export ARK_TLS_CLOCK_EPOCH; '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; '
            'ark_cluster_http_call 192.168.73.10 POST heartbeat \'{"uptime":10}\''
        )
        self.assertEqual(r_http.returncode, 0, r_http.stderr)
        log_txt = curl_log.read_text(encoding="utf-8")
        self.assertIn("https://192.168.73.10/cgi-bin/ark-cluster-api?op=nonce", log_txt)
        self.assertIn(f"--cacert {ca_path}", log_txt)
        self.assertIn("Authorization: ARK-HMAC-SHA256 ", log_txt)
        self.assertNotIn(" -k ", log_txt)

    # ------------------------------------------------------------------
    # 5. Live TX Power: Issue #22855 (>= 1 dBm) + Flash throttle (>= 6h)
    # ------------------------------------------------------------------
    def test_05_live_txpower_issue22855_and_flash_throttle_6h(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.txpower=20")
        iw_log = self.root / "tmp" / "iw_tx.log"
        self._write_mock_bin("iw", f'printf "%s\\n" "$*" >> "{iw_log}"\nexit 0')
        self._write_mock_bin("iwinfo", "exit 1")

        # 1) Requesting 0 dBm MUST clamp to 1 dBm (100 mBm) — Issue #22855
        t0 = 1760000000
        r1 = self.sb.run_sh(
            f'ARK_RRM_NOW_EPOCH={t0}; export ARK_RRM_NOW_EPOCH; . "$ARK_LIB_DIR/modules/rrm.sh"; '
            'ark_rrm_apply_live_txpower radio0 phy0-ap0 0 0'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertIn("dev phy0-ap0 set txpower fixed 100", iw_log.read_text(encoding="utf-8"))
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_txpower_2g"), "20")

        # 2) Within < 6h (t0 + 3600): live iw MUST run (1500 mBm), Flash UCI commit MUST be throttled!
        r2 = self.sb.run_sh(
            f'ARK_RRM_NOW_EPOCH={t0 + 3600}; export ARK_RRM_NOW_EPOCH; . "$ARK_LIB_DIR/modules/rrm.sh"; '
            'ark_rrm_apply_live_txpower radio0 phy0-ap0 15 0'
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertIn("dev phy0-ap0 set txpower fixed 1500", iw_log.read_text(encoding="utf-8"))
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "1", "UCI Flash commit must be throttled under 6h")
        self.assertEqual((self.root / "tmp" / "ark-rrm-txpending.radio0").read_text(encoding="utf-8").strip(), "15")

        # 3) After >= 6h (t0 + 22000): live iw AND UCI commit both happen
        r3 = self.sb.run_sh(
            f'ARK_RRM_NOW_EPOCH={t0 + 22000}; export ARK_RRM_NOW_EPOCH; . "$ARK_LIB_DIR/modules/rrm.sh"; '
            'ark_rrm_apply_live_txpower radio0 phy0-ap0 16 0'
        )
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertIn("dev phy0-ap0 set txpower fixed 1600", iw_log.read_text(encoding="utf-8"))
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "16")

    # ------------------------------------------------------------------
    # 6. Live CSA (ubus switch_chan, no wifi reload) & Rollback w/ CAC pause
    # ------------------------------------------------------------------
    def test_06_csa_ubus_and_rollback_with_dfs_cac_pause(self):
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.uci_set("wireless.radio1.htmode=HE80")

        ubus_log = self.root / "tmp" / "ubus.log"
        wifi_log = self.root / "tmp" / "wifi.log"
        self._write_mock_bin("wifi", f'printf "%s\\n" "$*" >> "{wifi_log}"\nexit 0')
        self._write_mock_bin(
            "ubus",
            f'printf "%s\\n" "$*" >> "{ubus_log}"\n'
            'if [ "$1" = "-v" ] && [ "$2" = "list" ]; then\n'
            '  printf \'\\t"switch_chan":{"freq":"Integer","bcn_count":"Integer","bandwidth":"Integer","center_freq1":"Integer","sec_channel_offset":"Integer","ht":"Boolean","vht":"Boolean","he":"Boolean"}\\n\'\n'
            '  exit 0\n'
            'fi\n'
            'exit 0\n',
        )
        self._write_mock_bin("iwinfo", 'printf "  Channel: 149 (5.745 GHz)  HT Mode: HE80\\n"')

        r_csa = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_apply_csa phy1-ap0 radio1 149 5745 80 5')
        self.assertEqual(r_csa.returncode, 0, r_csa.stderr)
        self.assertEqual(r_csa.stdout.strip(), "csa")
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "149")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.saved_channel_radio1"), "36")
        u_txt = ubus_log.read_text(encoding="utf-8")
        self.assertIn("call hostapd.phy1-ap0 switch_chan", u_txt)
        self.assertIn('"bcn_count":5', u_txt)
        self.assertIn('"center_freq1":5775', u_txt)
        self.assertFalse(wifi_log.exists(), "CSA success must commit UCI WITHOUT calling wifi reload")

        # Rollback watchdog pausing on active DFS-CAC-START then rolling back when unacked
        self.sb.uci_set("wireless.radio1.channel=36")
        r_snap = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_save_rollback_snapshot 777')
        self.assertEqual(r_snap.returncode, 0)
        self.sb.uci_set("wireless.radio1.channel=100")
        (self.root / "tmp" / "ark-test-logread.log").write_text("hostapd: phy1-ap0: DFS-CAC-START freq=5500\n", encoding="utf-8")

        r_rb = self.sb.run_sh(
            'ARK_RRM_WATCHDOG_STEP=1 ARK_RRM_WATCHDOG_ALLOW_SHORT=1 ARK_RRM_MAX_CAC_WAIT=2 '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_schedule_rollback 777 2 1 1'
        )
        self.assertEqual(r_rb.returncode, 0, r_rb.stderr)
        self.assertTrue((self.root / "tmp" / "ark-rrm-cac-paused.777").exists(), "Watchdog must pause while DFS-CAC-START active")
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "36", "Unacked plan must roll back to channel 36")

        # When ACK is recorded beforehand, rollback MUST NOT restore
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_save_rollback_snapshot 778')
        self.sb.uci_set("wireless.radio1.channel=149")
        self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_ack_plan 778')
        self.sb.run_sh(
            'ARK_RRM_WATCHDOG_STEP=1 ARK_RRM_WATCHDOG_ALLOW_SHORT=1 '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_schedule_rollback 778 1 0 1'
        )
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "149")

        # local_master mode: healthy radio (Channel != 0) auto-ACKs and preserves channel; Channel: 0 rolls back
        (self.root / "tmp" / "ark-test-logread.log").unlink(missing_ok=True)
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_save_rollback_snapshot 779')
        self.sb.uci_set("wireless.radio1.channel=149")
        self._write_mock_bin("iwinfo", 'printf "  Channel: 149 (5.745 GHz)  HT Mode: HE80\\n"')
        self.sb.run_sh(
            'ARK_RRM_WATCHDOG_STEP=1 ARK_RRM_WATCHDOG_ALLOW_SHORT=1 '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_schedule_rollback 779 1 0 1 local_master'
        )
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "149", "Healthy local_master must auto-ACK and keep ch 149")
        self.assertTrue((self.root / "tmp" / "ark-rrm-ack.779").exists())
        self.assertFalse((self.root / "tmp" / "ark-rrm-rollback.json").exists())

        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_save_rollback_snapshot 780')
        self.sb.uci_set("wireless.radio1.channel=100")
        self._write_mock_bin("iwinfo", 'printf "  Channel: 0 (0.000 GHz)\\n"')
        self.sb.run_sh(
            'ARK_RRM_WATCHDOG_STEP=1 ARK_RRM_WATCHDOG_ALLOW_SHORT=1 '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_schedule_rollback 780 1 0 1 local_master'
        )
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "36", "local_master must roll back when radio hits Channel: 0")

    # ------------------------------------------------------------------
    # 7. QSDK ark_qca_coldboot_busy() guard
    # ------------------------------------------------------------------
    def test_07_qsdk_coldboot_busy_guard(self):
        self.sb.uci_set("network.lan=interface")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        token = "11223344556677889900aabbccddeeff11223344556677889900aabbccddeeff"
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set(f"equipe_dashboard.mesh.cluster_token={token}")
        self.sb.uci_set("wireless.wifi0=wifi-device")
        self.sb.uci_set("wireless.wifi0.type=qcawificfg80211")
        self.sb.uci_set("wireless.wifi0.hwmode=11beg")
        self.sb.uci_set("wireless.wifi0.channel=6")

        forbidden_log = self.root / "tmp" / "qca_forbidden.log"
        for tool in ("iw", "iwinfo", "cfg80211tool", "iwconfig", "wifi"):
            self._write_mock_bin(tool, f'echo "{tool} $*" >> "{forbidden_log}"\nexit 0')
        self._write_mock_bin("ip", 'echo "$4 dev br-lan src 192.168.73.1"')

        r_tel = self.sb.run_sh(
            'ARK_TEST_QCA_COLDBOOT_BUSY=1; export ARK_TEST_QCA_COLDBOOT_BUSY; '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_collect_local_telemetry active'
        )
        self.assertEqual(r_tel.returncode, 0, r_tel.stderr)
        t_data = json.loads(r_tel.stdout)
        self.assertEqual(t_data["platform"], "qsdk")
        self.assertTrue(t_data["coldboot_busy"])

        r_tx = self.sb.run_sh(
            'ARK_TEST_QCA_COLDBOOT_BUSY=1; export ARK_TEST_QCA_COLDBOOT_BUSY; '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_apply_live_txpower wifi0 ath0 17 1'
        )
        self.assertEqual(r_tx.returncode, 2)

        r_csa = self.sb.run_sh(
            'ARK_TEST_QCA_COLDBOOT_BUSY=1; export ARK_TEST_QCA_COLDBOOT_BUSY; '
            '. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_apply_csa ath0 wifi0 11 2462 20 5'
        )
        self.assertEqual(r_csa.returncode, 2)

        now_ts = int(time.time())
        _, _, n_body = self._call_cgi("GET", "op=nonce", extra_env={"ARK_CLUSTER_NOW_EPOCH": str(now_ts)})
        nonce = json.loads(n_body)["nonce"]
        p_body = '{"plan_epoch":501,"mode":"live_tx","uci_radio":"wifi0","txpower":17}'
        auth = _sign_hmac(token, "POST", "plan_apply", "aa:bb:cc:dd:ee:99", now_ts, nonce, p_body)
        st, _, resp = self._call_cgi(
            "POST",
            "op=plan_apply",
            body=p_body,
            extra_env={
                "HTTP_AUTHORIZATION": auth,
                "ARK_CLUSTER_NOW_EPOCH": str(now_ts),
                "ARK_TEST_QCA_COLDBOOT_BUSY": "1",
            },
        )
        self.assertEqual(st, 503, resp)
        self.assertTrue(json.loads(resp)["coldboot_busy"])
        self.assertFalse(forbidden_log.exists(), "ZERO RF tools may run during QSDK coldboot_busy!")

    # ------------------------------------------------------------------
    # 8. All 6 RPCs via equipe-dashboard-control + quiet-window traffic gate
    # ------------------------------------------------------------------
    def test_08_all_six_control_rpcs_and_quiet_window_gate(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.channel=6")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio0.country=BR")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.radio1.country=BR")
        self.sb.uci_set("wireless.ap0=wifi-iface")
        self.sb.uci_set("wireless.ap0.device=radio0")
        self.sb.uci_set("wireless.ap0.mode=ap")
        self.sb.uci_set("wireless.ap0.network=lan")
        self.sb.uci_set("wireless.ap0.ssid=CasaArk")
        self.sb.uci_set("wireless.ap0.encryption=psk2")
        self.sb.uci_set("usteer.@usteer[0]=usteer")
        self._write_mock_bin("iwinfo", "exit 1")
        self._write_mock_bin("iw", "exit 0")

        # 1) cluster-reconnect on Master -> generates 64-hex token (chmod 600) + 180s pair window without leaking secret
        r_rec_m = self.sb.run_control("cluster-reconnect")
        self.assertEqual(r_rec_m.returncode, 0, r_rec_m.stderr)
        rec_m = json.loads(r_rec_m.stdout)
        self.assertTrue(rec_m["ok"])
        self.assertEqual(rec_m["role"], "master")
        self.assertEqual(rec_m["expires_in"], 180)
        tok = self.sb.uci_get("equipe_dashboard.mesh.cluster_token")
        self.assertRegex(tok or "", r"^[0-9a-fA-F]{64}$")
        self.assertNotIn(tok, r_rec_m.stdout, "cluster_token must NEVER leak in cluster-reconnect stdout")
        self.assertEqual(stat.S_IMODE((Path(self.sb.etc_config) / "equipe_dashboard").stat().st_mode), 0o600)

        # 2) rrm-config-set -> persists UCI, balanced TX, dense roaming, quiet cron, chmod 600
        r_cfg = self.sb.run_control("rrm-config-set", "multi_ap", "balanced", "dense", "03:00", "1", "symmetric")
        self.assertEqual(r_cfg.returncode, 0, r_cfg.stderr)
        cfg_out = json.loads(r_cfg.stdout)
        self.assertTrue(cfg_out["ok"])
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.channel_mode"), "multi_ap")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.tpc_mode"), "balanced")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.roaming.profile"), "dense")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.allow_dfs_160"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.policy_6g_2ap"), "symmetric")
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "17")
        self.assertEqual(self.sb.uci_get("wireless.radio1.txpower"), "20")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].signal_diff_threshold"), "8")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "0")
        cron_txt = (self.root / "etc" / "crontabs" / "root").read_text(encoding="utf-8")
        self.assertIn("rrm-quiet-tick", cron_txt)
        self.assertEqual(stat.S_IMODE((Path(self.sb.etc_config) / "equipe_dashboard").stat().st_mode), 0o600)

        # Invalid args rejected cleanly
        r_bad = self.sb.run_control("rrm-config-set", "bogus_mode", "balanced", "dense", "03:00", "0", "asymmetric")
        self.assertNotEqual(r_bad.returncode, 0)

        # 3) cluster-peers + rrm-status
        self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/rrm.sh"; '
            'ark_cluster_peer_upsert "aa:bb:cc:dd:ee:22" "192.168.73.10" "Cudy-AP" "mac80211" "wired" "" 500 false 1 \'[{"band":"5g","channel":36}]\' 0'
        )
        r_peers = self.sb.run_control("cluster-peers")
        self.assertEqual(r_peers.returncode, 0, r_peers.stderr)
        self.assertEqual(json.loads(r_peers.stdout)["peers"][0]["hostname"], "Cudy-AP")

        r_st = self.sb.run_control("rrm-status")
        self.assertEqual(r_st.returncode, 0, r_st.stderr)
        st_data = json.loads(r_st.stdout)
        self.assertTrue(st_data["ok"])
        self.assertTrue(st_data["has_cluster_token"])
        self.assertEqual(st_data["channel_mode"], "multi_ap")
        self.assertEqual(st_data["roaming_profile"], "dense")
        self.assertEqual(len(st_data["peers"]), 1)
        self.assertGreaterEqual(len(st_data["local_radios"]), 2)

        # 4) rrm-simulate (POSIX fallback avoids peer ch 36 on 5g!)
        r_sim = self.sb.run_sh(f'ARK_RRM_FORCE_POSIX=1 "{CONTROL_CLI}" rrm-simulate')
        self.assertEqual(r_sim.returncode, 0, r_sim.stderr)
        sim_data = json.loads(r_sim.stdout)
        self.assertTrue(sim_data["ok"])
        ch5 = [c for c in sim_data["changes"] if c["band"] == "5g"][0]
        self.assertEqual(ch5["new_channel"], 100, "With allow_dfs_160=1 and peer on ch 36, solver should pick ch 100")

        # 5) rrm-apply schedule + rrm-apply now + quiet window traffic gate >= 2 Mbps
        r_sched = self.sb.run_control("rrm-apply", "schedule")
        self.assertEqual(r_sched.returncode, 0, r_sched.stderr)
        self.assertEqual(json.loads(r_sched.stdout)["mode"], "schedule")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.pending_apply"), "1")

        r_busy = self.sb.run_sh(f'ARK_RRM_MOCK_MBPS=5 "{CONTROL_CLI}" rrm-quiet-tick')
        self.assertEqual(r_busy.returncode, 0, r_busy.stderr)
        self.assertEqual(json.loads(r_busy.stdout)["status"], "deferred_busy")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.rrm.pending_apply"), "1")

        r_now = self.sb.run_sh(f'ARK_RRM_FORCE_POSIX=1 ARK_RRM_WATCHDOG_ALLOW_SHORT=1 "{CONTROL_CLI}" rrm-apply now')
        self.assertEqual(r_now.returncode, 0, r_now.stderr)
        self.assertTrue(json.loads(r_now.stdout)["ok"])
        self.assertTrue((self.root / "tmp" / "ark-rrm-state.json").is_file())

        # Read-only check: rrm-simulate and cluster-peers must NOT block on /tmp/ark_mutation.lock
        mut_lock = self.root / "tmp" / "ark_mutation.lock"
        mut_lock.mkdir(parents=True, exist_ok=True)
        (mut_lock / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")
        try:
            r_ro_sim = self.sb.run_sh(f'ARK_RRM_FORCE_POSIX=1 "{CONTROL_CLI}" rrm-simulate')
            self.assertEqual(r_ro_sim.returncode, 0, f"rrm-simulate must be read-only under mutation lock: {r_ro_sim.stderr}")
            r_ro_peers = self.sb.run_control("cluster-peers")
            self.assertEqual(r_ro_peers.returncode, 0, f"cluster-peers must be read-only under mutation lock: {r_ro_peers.stderr}")
        finally:
            shutil.rmtree(mut_lock, ignore_errors=True)

        # Error propagation: ucode returning {"ok":false,"error":"..."} must NEVER be swallowed as exit 0
        self._write_mock_bin("ucode", 'printf \'{"ok":false,"error":"mutation_lock"}\\n\'\nexit 0')
        r_uc_err = self.sb.run_control("rrm-apply", "now")
        self.assertNotEqual(r_uc_err.returncode, 0, "rrm-apply must propagate ok:false as non-zero exit")
        self.assertIn("mutation_lock", r_uc_err.stderr)
        r_uc_sim_err = self.sb.run_control("rrm-simulate")
        self.assertNotEqual(r_uc_sim_err.returncode, 0, "rrm-simulate must propagate ok:false as non-zero exit")
        self.assertIn("mutation_lock", r_uc_sim_err.stderr)
        (Path(self.sb.bin_dir) / "ucode").unlink(missing_ok=True)

        # 6) cluster-reconnect on Secondary syncs cluster_token WITHOUT altering SSID/bridge
        self.sb.uci_set("equipe_dashboard.mesh.role=secondary")
        self.sb.uci_set("equipe_dashboard.mesh.master_ip=192.168.73.1")
        self.sb.uci_set("equipe_dashboard.mesh.cluster_token=")
        sat_tok = "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789"
        self._write_mock_bin(
            "curl",
            f'case "$*" in\n'
            f'  *ark-mesh-export*) printf \'{{"ok":true,"cluster_token":"{sat_tok}"}}\\n\' ;;\n'
            f'  *) exit 1 ;;\n'
            f'esac\n',
        )
        r_rec_s = self.sb.run_control("cluster-reconnect", "PairCode1234", "192.168.73.1")
        self.assertEqual(r_rec_s.returncode, 0, r_rec_s.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.cluster_token"), sat_tok)
        self.assertEqual(self.sb.uci_get("wireless.ap0.ssid"), "CasaArk", "Reconnect must NOT alter existing SSIDs")

    # ------------------------------------------------------------------
    # 9. dhcp_fingerprint.sh under ujail PATH WITHOUT `tr`
    # ------------------------------------------------------------------
    def test_09_dhcp_fingerprint_without_tr_in_path(self):
        with tempfile.TemporaryDirectory(prefix="ark_ujail_") as jail_dir:
            jail_path = Path(jail_dir)
            bin_dir = jail_path / "bin"
            fp_dir = jail_path / "fp"
            bin_dir.mkdir()
            fp_dir.mkdir()

            # Provide minimal utilities ONLY — explicitly NO `tr`, `awk`, or `sed`
            for tool in ("mkdir", "rm", "mv", "date"):
                src = shutil.which(tool)
                if src:
                    os.symlink(src, bin_dir / tool)

            legacy = fp_dir / "a1:b2:c3:d4:e5:f6"
            legacy.write_text("old\n", encoding="utf-8")

            env = {
                "PATH": str(bin_dir),
                "ARK_FP_DIR": str(fp_dir),
                "DNSMASQ_VENDOR_CLASS": "android-dhcp-15",
                "DNSMASQ_REQUESTED_OPTIONS": "1,3,6,15,26,28,51,58,59",
                "DNSMASQ_CLIENT_ID": "01:a1:b2:c3:d4:e5:f6",
            }
            chk = subprocess.run(["/bin/sh", "-c", "command -v tr"], env=env, capture_output=True, text=True)
            self.assertNotEqual(chk.returncode, 0, "tr must NOT exist in ujail PATH")

            for sh_bin in [s for s in ("/bin/sh", shutil.which("dash")) if s]:
                legacy.write_text("old\n", encoding="utf-8")
                r_add = subprocess.run(
                    [sh_bin, "-c", f'. "{DHCP_FP_SH}"', "dhcp-script.sh", "add", "a1:b2:C3:d4:E5:f6", "192.168.73.55", "Phone-Test"],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(r_add.returncode, 0, f"{sh_bin} stderr: {r_add.stderr}")
                self.assertEqual(r_add.stderr.strip(), "", f"Expected zero stderr (no tr: not found), got: {r_add.stderr}")

                upper_f = fp_dir / "A1:B2:C3:D4:E5:F6"
                self.assertTrue(upper_f.is_file(), f"{sh_bin}: Uppercase MAC fingerprint file must be created")
                entries = os.listdir(fp_dir)
                self.assertIn("A1:B2:C3:D4:E5:F6", entries)
                self.assertNotIn("a1:b2:c3:d4:e5:f6", entries, "Legacy lowercase filename must be replaced by uppercase")
                content = upper_f.read_text(encoding="utf-8")
                self.assertIn("mac=A1:B2:C3:D4:E5:F6\n", content)
                self.assertIn("hostname=Phone-Test\n", content)

                r_del = subprocess.run(
                    [sh_bin, "-c", f'. "{DHCP_FP_SH}"', "dhcp-script.sh", "del", "a1:b2:C3:d4:E5:f6", "192.168.73.55", "Phone-Test"],
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                self.assertEqual(r_del.returncode, 0, r_del.stderr)
                self.assertEqual(r_del.stderr.strip(), "")
                self.assertEqual(os.listdir(fp_dir), [], "del must remove fingerprint file completely")

    # ------------------------------------------------------------------
    # 10. Audit #100/#101 regressions: ark-mesh-export 403 on cluster token, HTTPS-first leases,
    #     multi-VAP CHD veto, TLS cert pinning + HTTP->HTTPS retry, plan_apply sanitization,
    #     ts/hb_radios/nonce eviction hardening, and EHT POSIX simulation reload
    # ------------------------------------------------------------------
    def test_10_audit100_mesh_export_multivap_chd_tls_pin_and_sanitization(self):
        mesh_export = REPO_DIR / "root" / "www" / "cgi-bin" / "ark-mesh-export"
        devices_sh = REPO_DIR / "root" / "usr" / "lib" / "ark" / "modules" / "devices.sh"
        tok = "ClusterPermSecretToken2026XYZ"
        pair_tok = "PAIR12345678"
        now = int(time.time())

        # Setup Master config + CA cert + leases + 180s pair token
        (Path(self.sb.etc_config) / "equipe_dashboard").write_text(
            f"config mesh 'mesh'\n\toption cluster_token '{tok}'\n\toption mobility_domain 'a1b2'\n",
            encoding="utf-8",
        )
        (Path(self.sb.etc_config) / "wireless").write_text(
            "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption channel '36'\n\toption htmode 'EHT160'\n\n"
            "config wifi-iface 'default_radio1'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n"
            "\toption ssid 'MasterNet'\n\toption encryption 'sae'\n\toption key 'SuperSecretWifiKey!'\n",
            encoding="utf-8",
        )
        ca_dir = self.root / "etc" / "ark-router"
        ca_dir.mkdir(parents=True, exist_ok=True)
        sample_pem = "-----BEGIN CERTIFICATE-----\nMIIBszCCAVmgAwIBAgIUARKTESTCERT1234567890==\n-----END CERTIFICATE-----"
        (ca_dir / "ark-router-ca.crt").write_text(sample_pem + "\n", encoding="utf-8")
        (self.root / "tmp").mkdir(parents=True, exist_ok=True)
        (self.root / "tmp" / "dhcp.leases").write_text(f"{now + 3600} aa:bb:cc:11:22:33 192.168.73.50 host1 *\n", encoding="utf-8")
        pair_file = self.root / "tmp" / "ark-mesh-pair.token"
        pair_file.write_text(f"{pair_tok} {now + 180}\n", encoding="utf-8")
        self._write_mock_bin("ip", 'echo "192.168.73.10 dev br-lan src 192.168.73.1"\n')

        def call_mesh_export(qs: str, bearer: str):
            env = os.environ.copy()
            env["PATH"] = self.sb.bin_dir + os.pathsep + env.get("PATH", "")
            env["UCI_CONFIG_DIR"] = self.sb.etc_config
            env["ARK_ROOT"] = self.sb.temp_dir
            env["ARK_MESH_PAIR_FILE"] = str(pair_file)
            if test_harness._UCI_SOCK_PATH:
                env["ARK_MOCK_SOCK"] = test_harness._UCI_SOCK_PATH
            env.update(
                {
                    "REQUEST_METHOD": "GET",
                    "QUERY_STRING": qs,
                    "REMOTE_ADDR": "192.168.73.10",
                    "HTTP_HOST": "192.168.73.1",
                    "HTTP_AUTHORIZATION": f"Bearer {bearer}",
                }
            )
            r = subprocess.run(["/bin/sh", str(mesh_export)], text=True, capture_output=True, env=env, timeout=15)
            self.assertEqual(r.returncode, 0, r.stderr)
            return _parse_cgi_response(r.stdout)

        # [HIGH-1] Permanent cluster_token ALLOWED for action=leases, FORBIDDEN (403) for full credential export!
        st_l, _, body_l = call_mesh_export("action=leases", tok)
        self.assertEqual(st_l, 200)
        self.assertIn("192.168.73.50", body_l)

        st_denied, _, body_denied = call_mesh_export("", tok)
        self.assertEqual(st_denied, 403, body_denied)
        self.assertNotIn("SuperSecretWifiKey!", body_denied)

        # Temporary 180s pair_token ALLOWED and exports cluster_token + cluster_ca_pem
        st_p, _, body_p = call_mesh_export("", pair_tok)
        self.assertEqual(st_p, 200, body_p)
        exp_json = json.loads(body_p)
        self.assertEqual(exp_json["cluster_token"], tok)
        self.assertIn("BEGIN CERTIFICATE", exp_json["cluster_ca_pem"])

        # [HIGH-1] devices.sh satellite_sync_master_leases_if_needed tries HTTPS FIRST with --ca-certificate!
        fetch_log = self.root / "tmp" / "uclient_order.log"
        (ca_dir / "cluster-master.crt").write_text(sample_pem + "\n", encoding="utf-8")
        (Path(self.sb.etc_config) / "equipe_dashboard").write_text(
            f"config general 'general'\n\toption role 'secondary'\n\toption master_ip '192.168.73.1'\n\n"
            f"config mesh 'mesh'\n\toption cluster_token '{tok}'\n",
            encoding="utf-8",
        )
        (self.root / "tmp" / "dhcp.leases").unlink(missing_ok=True)
        self._write_mock_bin(
            "uclient-fetch",
            f'echo "$*" >> "{fetch_log}"\n'
            'out=""\n'
            'prev=""\n'
            'for a in "$@"; do [ "$prev" = "-O" ] && out="$a"; prev="$a"; done\n'
            f'[ -n "$out" ] && echo "{now + 3600} aa:bb:cc:11:22:33 192.168.73.50 host1 *" > "$out"\n'
            'exit 0\n',
        )
        env_base = os.environ.copy()
        env_base["PATH"] = self.sb.bin_dir + os.pathsep + env_base.get("PATH", "")
        env_base["UCI_CONFIG_DIR"] = self.sb.etc_config
        env_base["ARK_ROOT"] = self.sb.temp_dir
        env_base["ARK_LIB_DIR"] = str(REPO_DIR / "root" / "usr" / "lib" / "ark")
        if test_harness._UCI_SOCK_PATH:
            env_base["ARK_MOCK_SOCK"] = test_harness._UCI_SOCK_PATH

        r_dev = subprocess.run(
            ["/bin/sh", "-c", f'. "{devices_sh}"; satellite_sync_master_leases_if_needed'],
            text=True,
            capture_output=True,
            env=env_base,
            timeout=15,
        )
        self.assertEqual(r_dev.returncode, 0, r_dev.stderr)
        first_call = fetch_log.read_text(encoding="utf-8").splitlines()[0]
        self.assertIn("https://192.168.73.1/cgi-bin/ark-mesh-export?action=leases", first_call)
        self.assertIn("cluster-master.crt", first_call)

        # [HIGH-2] Multi-VAP radio: skip mesh0 for primary ifname & aggregate station dump across phy1-ap0 + phy1-ap1
        ubus_wireless = json.dumps(
            {
                "radio1": {
                    "interfaces": [
                        {"section": "m0", "ifname": "mesh0", "config": {"mode": "mesh"}},
                        {"section": "ap_main", "ifname": "phy1-ap0", "config": {"mode": "ap"}},
                        {"section": "ap_sec", "ifname": "phy1-ap1", "config": {"mode": "ap"}},
                    ]
                }
            }
        )
        self._write_mock_bin(
            "ubus",
            f"cat <<'EOF'\n{ubus_wireless}\nEOF\n",
        )
        self._write_mock_bin(
            "iw",
            'case "$*" in\n'
            '  *"dev phy1-ap0 station dump"*)\n'
            '    printf "Station 11:11:11:11:11:11 (on phy1-ap0)\\n\\tsignal: -52 dBm\\n\\tsignal avg: -52 dBm\\n\\ttx packets: 500\\n\\ttx failed: 0\\n\\ttx bitrate: 866.7 MBit/s HE-MCS 9\\n"\n'
            '    ;;\n'
            '  *"dev phy1-ap1 station dump"*)\n'
            '    printf "Station 22:22:22:22:22:22 (on phy1-ap1)\\n\\tsignal: -82 dBm\\n\\tsignal avg: -81 dBm\\n\\ttx packets: 100\\n\\ttx failed: 18\\n\\ttx bitrate: 24.0 MBit/s HE-MCS 2\\n"\n'
            '    ;;\n'
            'esac\n',
        )
        r_telem = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; printf "%s\\n" "$(_ark_rrm_radio_ifname radio1)"; ark_rrm_collect_local_telemetry none'],
            text=True,
            capture_output=True,
            env=env_base,
            timeout=15,
        )
        self.assertEqual(r_telem.returncode, 0, r_telem.stderr)
        lines = r_telem.stdout.strip().splitlines()
        self.assertEqual(lines[0], "phy1-ap0")
        telem_j = json.loads(lines[1])
        rad1 = telem_j["radios"][0]
        self.assertEqual(len(rad1["stations"]), 2)
        self.assertTrue(rad1["chd"]["chd_veto"], "Edge client on secondary VAP phy1-ap1 MUST trigger CHD veto!")

        # [HIGH-3a/3b] DHCP Satellite cluster-reconnect saves cluster-master.crt & heartbeat uses general.master_ip
        (ca_dir / "cluster-master.crt").unlink(missing_ok=True)
        (Path(self.sb.etc_config) / "equipe_dashboard").write_text(
            "config general 'general'\n\toption role 'secondary'\n\toption master_ip '192.168.73.1'\n",
            encoding="utf-8",
        )
        (Path(self.sb.etc_config) / "network").write_text("config interface 'lan'\n\toption proto 'dhcp'\n", encoding="utf-8")
        (self.root / "tmp" / "uclient_order.log").unlink(missing_ok=True)
        # Force uclient-fetch path (remove curl mock if any; create temporary bin without curl)
        self._write_mock_bin(
            "curl",
            'case "$*" in\n'
            f'  *"ark-mesh-export"*) printf \'%s\\n\' \'{json.dumps({"ok": True, "cluster_token": tok, "cluster_ca_pem": sample_pem})}\' ;;\n'
            '  *"op=nonce"*) echo \'{"ok":true,"nonce":"abcdef0123456789abcdef0123456789","ts":1770000000}\' ;;\n'
            '  *"http://"*"op=heartbeat"*) echo "<html>307 Redirect</html>"; exit 0 ;;\n'
            f'  *"https://"*"op=heartbeat"*) echo "$*" >> "{fetch_log}"; echo \'{{"ok":true,"op":"heartbeat"}}\' ;;\n'
            'esac\n',
        )
        r_rec = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; ark_cluster_rpc_reconnect "{pair_tok}"'],
            text=True,
            capture_output=True,
            env=env_base,
            timeout=15,
        )
        self.assertEqual(r_rec.returncode, 0, f"stderr={r_rec.stderr} stdout={r_rec.stdout}")
        self.assertTrue((ca_dir / "cluster-master.crt").is_file())
        self.assertIn("BEGIN CERTIFICATE", (ca_dir / "cluster-master.crt").read_text(encoding="utf-8"))
        self.assertTrue(fetch_log.exists(), "Heartbeat auto-retry over HTTPS with pinned cert must execute!")
        self.assertIn("--cacert", fetch_log.read_text(encoding="utf-8"))

        # [MEDIUM-1] ark_rrm_apply_plan_payload rejects UCI tuple injection & invalid options
        for bad_payload in (
            '{"mode":"reload","uci_radio":"radio1.disabled=0","channel":36}',
            '{"mode":"reload","uci_radio":"nonexistent_radio","channel":36}',
            '{"mode":"live_tx","uci_radio":"radio1","ifname":"-badflag","txpower":20}',
            '{"mode":"reload","uci_radio":"radio1","channel":"36;reboot"}',
            '{"mode":"reload","uci_radio":"radio1","width":999}',
        ):
            r_bad = subprocess.run(
                ["/bin/sh", "-c", f". '{RRM_SH}'; ark_rrm_apply_plan_payload '{bad_payload}'"],
                text=True,
                capture_output=True,
                env=env_base,
                timeout=10,
            )
            self.assertNotEqual(r_bad.returncode, 0, f"Payload must be rejected: {bad_payload}")
        self.assertIsNone(self.sb.uci_get("wireless.radio1.disabled"))

        # [LOW-1, LOW-2, LOW-4] Oversized auth_ts rejected (403), quote-aware hb_radios with ']', EHT POSIX simulate -> reload
        st_n, _, body_n = self._call_cgi("GET", "op=nonce")
        nonce_x = json.loads(body_n)["nonce"]
        big_ts = 99999999999999999
        hb_q = json.dumps(
            {
                "node_id": "aa:bb:cc:dd:ee:ff",
                "radios": [{"band": "5g", "channel": 36, "chd_reason": "edge [mcs<=4]"}],
            }
        )
        auth_big = _sign_hmac(tok, "POST", "heartbeat", "aa:bb:cc:dd:ee:ff", big_ts, nonce_x, hb_q)
        st_big, _, _ = self._call_cgi("POST", "op=heartbeat", hb_q, {"HTTP_AUTHORIZATION": auth_big})
        self.assertEqual(st_big, 403)

        # Valid ts with ']' inside chd_reason string parses full radios array intact
        st_n2, _, body_n2 = self._call_cgi("GET", "op=nonce")
        nonce_ok = json.loads(body_n2)["nonce"]
        auth_ok = _sign_hmac(tok, "POST", "heartbeat", "aa:bb:cc:dd:ee:ff", now, nonce_ok, hb_q)
        st_ok, _, _ = self._call_cgi("POST", "op=heartbeat", hb_q, {"HTTP_AUTHORIZATION": auth_ok})
        self.assertEqual(st_ok, 200)
        peers_saved = json.loads((self.root / "tmp" / "ark-cluster-peers.json").read_text(encoding="utf-8"))
        peer_obj = [p for p in peers_saved["peers"] if p["node_id"] == "aa:bb:cc:dd:ee:ff"][0]
        self.assertEqual(peer_obj["radios"][0]["chd_reason"], "edge [mcs<=4]")

        # Nonce eviction >128 preserves newest nonces starting with 'ff...' and evicts oldest timestamps
        ndir = self.root / "tmp" / "ark-cluster-nonces"
        ndir.mkdir(parents=True, exist_ok=True)
        for i in range(132):
            (ndir / f"{i:032x}").write_text(f"{now + 5} 192.168.73.10\n", encoding="utf-8")
        newest_ff = ndir / ("f" * 32)
        newest_ff.write_text(f"{now + 29} 192.168.73.10\n", encoding="utf-8")
        self._call_cgi("GET", "op=nonce")
        self.assertTrue(newest_ff.is_file(), "Newest 'ff...' nonce MUST NOT be evicted by alphabetical glob order!")

        # POSIX fallback simulation on EHT160 radio MUST report method="reload" (never "csa")
        r_sim = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; ark_rrm_posix_fallback_simulate'],
            text=True,
            capture_output=True,
            env=env_base,
            timeout=15,
        )
        self.assertEqual(r_sim.returncode, 0, r_sim.stderr)
        sim_j = json.loads(r_sim.stdout)
        for chg in sim_j["changes"]:
            if chg["uci_radio"] == "radio1" and chg["method"] != "none" and chg["method"] != "live_tx":
                self.assertEqual(chg["method"], "reload")

        # Cleanup check: CGI ops MUST leave zero leaked /tmp/ark-cluster-body.* temp files
        leaks = list((self.root / "tmp").glob("ark-cluster-body.*"))
        self.assertEqual(leaks, [], f"CGI leaked temp body files: {leaks}")

        # POSIX fallback preserves explicit HE160 width & respects chd_veto even under tpc_mode='balanced'
        self.sb.uci_set("equipe_dashboard.rrm=rrm")
        self.sb.uci_set("equipe_dashboard.rrm.allow_dfs_160=0")
        self.sb.uci_set("equipe_dashboard.rrm.tpc_mode=balanced")
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.uci_set("wireless.radio1.htmode=HE160")
        self.sb.uci_set("wireless.radio1.txpower=24")
        self._write_mock_bin(
            "iw",
            'if [ "$3" = "station" ]; then\n'
            '  printf "Station 02:aa:bb:cc:dd:02 (on phy1-ap0)\\n\\tsignal avg:\\t-82 dBm\\n\\ttx packets:\\t1000\\n\\ttx failed:\\t118\\n"\n'
            'fi\n',
        )
        r_pbal = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; ark_rrm_posix_fallback_simulate'],
            text=True,
            capture_output=True,
            env=env_base,
            timeout=15,
        )
        self.assertEqual(r_pbal.returncode, 0, r_pbal.stderr)
        pbal_r1 = [c for c in json.loads(r_pbal.stdout)["changes"] if c["uci_radio"] == "radio1"][0]
        self.assertEqual(pbal_r1["new_width"], 160)
        self.assertEqual(pbal_r1["new_channel"], 36)
        self.assertEqual(pbal_r1["new_txpower"], 24)
        self.assertTrue(pbal_r1["chd_veto"])

    # ------------------------------------------------------------------
    # 11. Bug #7 (OpenWrt 25.12): iwinfo txpowerlist lowercase "dbm" & 5g/6g default 24 dBm
    # ------------------------------------------------------------------
    def test_11_lowercase_dbm_txpowerlist_and_band_fallback(self):
        (Path(self.sb.etc_config) / "wireless").write_text(
            "config wifi-device 'radio0'\n"
            "\toption type 'mac80211'\n"
            "\toption band '2g'\n"
            "\toption country 'BR'\n"
            "\toption channel '1'\n"
            "\toption htmode 'HE20'\n"
            "\toption txpower '20'\n\n"
            "config wifi-iface 'default_radio0'\n"
            "\toption device 'radio0'\n"
            "\toption network 'lan'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'TestNet2G'\n\n"
            "config wifi-device 'radio1'\n"
            "\toption type 'mac80211'\n"
            "\toption band '5g'\n"
            "\toption country 'BR'\n"
            "\toption channel '36'\n"
            "\toption htmode 'HE160'\n"
            "\toption txpower '24'\n\n"
            "config wifi-iface 'default_radio1'\n"
            "\toption device 'radio1'\n"
            "\toption network 'lan'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'TestNet5G'\n",
            encoding="utf-8",
        )
        ubus_wireless = json.dumps(
            {
                "radio0": {"interfaces": [{"section": "default_radio0", "ifname": "phy0-ap0", "config": {"mode": "ap"}}]},
                "radio1": {"interfaces": [{"section": "default_radio1", "ifname": "phy1-ap0", "config": {"mode": "ap"}}]},
            }
        )
        self._write_mock_bin("ubus", f"cat <<'EOF'\n{ubus_wireless}\nEOF\n")
        self._write_mock_bin("iw", "exit 0\n")
        self._write_mock_bin(
            "iwinfo",
            'if [ "$2" = "txpowerlist" ]; then\n'
            '  case "$1" in\n'
            '    phy0-ap0|radio0) printf "   0 dbm (   1 mW)\\n * 20 dbm ( 100 mW)\\n" ;;\n'
            '    phy1-ap0|radio1) printf "   0 dbm (   1 mW)\\n * 24 dbm ( 251 mW)\\n   27 dbm ( 501 mW)\\n" ;;\n'
            '  esac\n'
            'fi\n',
        )

        env = os.environ.copy()
        env["PATH"] = self.sb.bin_dir + os.pathsep + env.get("PATH", "")
        env["UCI_CONFIG_DIR"] = self.sb.etc_config
        env["ARK_ROOT"] = self.sb.temp_dir
        env["ARK_LIB_DIR"] = str(REPO_DIR / "root" / "usr" / "lib" / "ark")
        if test_harness._UCI_SOCK_PATH:
            env["ARK_MOCK_SOCK"] = test_harness._UCI_SOCK_PATH

        r_clamp = subprocess.run(
            [
                "/bin/sh",
                "-c",
                f'. "{RRM_SH}"; '
                'printf "%s|%s|%s\\n" '
                '"$(ark_rrm_clamp_txpower radio1 5g 24)" '
                '"$(ark_rrm_clamp_txpower radio1 5g 30)" '
                '"$(printf \' * 28 dBm (630 mW)\\n\' | _ark_rrm_parse_txpower_max)"',
            ],
            text=True,
            capture_output=True,
            env=env,
            timeout=15,
        )
        self.assertEqual(r_clamp.returncode, 0, r_clamp.stderr)
        self.assertEqual(r_clamp.stdout.strip(), "24|27|28")

        r_telem = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; ark_rrm_collect_local_telemetry none'],
            text=True,
            capture_output=True,
            env=env,
            timeout=15,
        )
        self.assertEqual(r_telem.returncode, 0, r_telem.stderr)
        radios = {r["uci_radio"]: r for r in json.loads(r_telem.stdout)["radios"]}
        self.assertEqual(radios["radio0"]["txpower_max"], 20)
        self.assertEqual(radios["radio1"]["txpower_max"], 27)

        # Empty txpowerlist -> band-aware fallback (2g=20, 5g=24)
        self._write_mock_bin("iwinfo", "exit 0\n")
        r_fb = subprocess.run(
            ["/bin/sh", "-c", f'. "{RRM_SH}"; ark_rrm_collect_local_telemetry none'],
            text=True,
            capture_output=True,
            env=env,
            timeout=15,
        )
        self.assertEqual(r_fb.returncode, 0, r_fb.stderr)
        radios_fb = {r["uci_radio"]: r for r in json.loads(r_fb.stdout)["radios"]}
        self.assertEqual(radios_fb["radio0"]["txpower_max"], 20)
        self.assertEqual(radios_fb["radio1"]["txpower_max"], 24)


if __name__ == "__main__":
    unittest.main(verbosity=2)
