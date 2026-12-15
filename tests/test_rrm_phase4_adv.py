#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router TDD Suite — Phase 4 Opt-In Controls (Shell/CGI Layer)
Covers:
  1. NUL-delimited binary wpad/hostapd capability probing (NO false positive on wpad-basic bss_transition_query_rx).
  2. FT-SAE Centralized: all 8 Go/No-Go gates (negative), positive multi-AP apply (64-hex independent key,
     chmod 600 on equipe_dashboard & wireless, option nasid never nas_identifier, explicit cross-band + cluster
     r0kh/r1kh, saved_ftsae_* snapshots, cluster sync), automatic rollback on peer downgrade, disable restore,
     roaming.sh preservation, and doctor.sh 12b (T-039) WARN/FIXED vs OK (FT-SAE centralizado).
  3. ark-cluster-api: heartbeat wpad_ft_sae/wpad_wnm persistence + authenticated POST ?op=ftsae_sync (sync/disable/reject).
  4. Preamble Puncturing: all 6 AND gates, rejection of threshold=20/49/91, hostapd_options preservation,
     clean disable, and CSA ubus switch_chan block on EHT* / active puncturing.
  5. AFC 6 GHz Readiness & LPI Watchdog: all 5 gates, BR regulatory_pending (5925-6425), EU not_permitted,
     US/CA eligible_commercial, real AF_UNIX afcd socket, strict absence of afc_request_id, input validation,
     and watchdog LPI fallback on missing afcd socket or 6 GHz Channel: 0.
  6. 802.11k Table E-4 toggle (keeps UCI rrm_beacon_report='0'), rrm-adv-status JSON contract parity with
     src/modules/rrm_adv.js, and permissions/hygiene checks.
"""
import hashlib
import hmac
import json
import os
import socket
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
RRM_ADV_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "modules" / "rrm_adv.sh"
DOCTOR_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "modules" / "doctor.sh"
ROAMING_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "roaming.sh"
CLUSTER_API = REPO_DIR / "root" / "www" / "cgi-bin" / "ark-cluster-api"
CONTROL_CLI = REPO_DIR / "root" / "usr" / "sbin" / "equipe-dashboard-control"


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


class TestRrmPhase4Adv(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        for cmd_name, body in [("sleep", "exit 0"), ("wifi", "exit 0")]:
            self._write_mock_bin(cmd_name, body)

    def tearDown(self):
        self.sb.cleanup()

    def _write_config(self, name: str, content: str):
        p = Path(self.sb.etc_config) / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content, encoding="utf-8")

    def _uci_get(self, key: str) -> str:
        val = self.sb.uci_get(key)
        return "" if val is None else str(val)

    def _uci_set(self, key: str, val: str):
        self.sb.uci_set(f"{key}={val}")

    def _write_mock_bin(self, name: str, body: str) -> Path:
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        p.chmod(0o755)
        return p

    def _env(self, extra=None):
        env = os.environ.copy()
        env["PATH"] = self.sb.bin_dir + os.pathsep + env.get("PATH", "")
        env["UCI_CONFIG_DIR"] = self.sb.etc_config
        env["ARK_ROOT"] = self.sb.temp_dir
        env["ARK_LIB_DIR"] = str(REPO_DIR / "root" / "usr" / "lib" / "ark")
        if test_harness._UCI_SOCK_PATH:
            env["ARK_MOCK_SOCK"] = test_harness._UCI_SOCK_PATH
        if extra:
            env.update(extra)
        return env

    def _run_sh(self, script: str, extra_env=None, check=False):
        res = subprocess.run(
            ["/bin/sh", "-c", script],
            text=True,
            capture_output=True,
            env=self._env(extra_env),
            timeout=15,
        )
        if check and res.returncode != 0:
            self.fail(f"sh failed ({res.returncode}): stdout={res.stdout}\nstderr={res.stderr}")
        return res

    def _run_ctrl(self, args, extra_env=None):
        return subprocess.run(
            ["/bin/sh", str(CONTROL_CLI)] + list(args),
            text=True,
            capture_output=True,
            env=self._env(extra_env),
            timeout=15,
        )

    def _call_cgi(self, method: str, query: str, body: str = "", extra_env=None):
        env = self._env(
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

    def _setup_wpad(self, pkg_name: str, symbols):
        apk_db = self.root / "lib" / "apk" / "db"
        apk_db.mkdir(parents=True, exist_ok=True)
        (apk_db / "installed").write_text(f"C:Q1abc\nP:{pkg_name}\nV:2025.01\n\n", encoding="utf-8")
        wpad_path = self.root / "usr" / "sbin" / "wpad"
        wpad_path.parent.mkdir(parents=True, exist_ok=True)
        blob = b"\x7fELF\x00" + b"\x00".join(s.encode("ascii") for s in symbols) + b"\x00"
        wpad_path.write_bytes(blob)
        wpad_path.chmod(0o755)
        return wpad_path

    def _write_peers(self, peers_list):
        tmp_dir = self.root / "tmp"
        tmp_dir.mkdir(parents=True, exist_ok=True)
        payload = {"ok": True, "updated_at": int(time.time()), "peers": peers_list}
        (tmp_dir / "ark-cluster-peers.json").write_text(json.dumps(payload), encoding="utf-8")

    def _setup_ftsae_cluster(self, peer_ft=True, peer_wnm=True, wpad_pkg="wpad-mbedtls", extra_wireless=""):
        self._setup_wpad(
            wpad_pkg,
            ["r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition", "punct_acs_threshold"],
        )
        self._write_config(
            "equipe_dashboard",
            "config mesh 'mesh'\n"
            "\toption role 'master'\n"
            "\toption cluster_token 'ArkClusterSecretToken2026ABCD'\n"
            "\toption mobility_domain 'b4c5'\n\n"
            "config roaming 'roaming'\n"
            "\toption profile 'residential'\n"
            "\toption ft_sae_enabled '0'\n",
        )
        self._write_config(
            "wireless",
            "config wifi-device 'radio0'\n"
            "\toption type 'mac80211'\n"
            "\toption band '2g'\n"
            "\toption channel '6'\n"
            "\toption htmode 'HE20'\n"
            "\toption country 'BR'\n\n"
            "config wifi-device 'radio1'\n"
            "\toption type 'mac80211'\n"
            "\toption band '5g'\n"
            "\toption channel '36'\n"
            "\toption htmode 'HE80'\n"
            "\toption country 'BR'\n\n"
            "config wifi-iface 'default_radio0'\n"
            "\toption device 'radio0'\n"
            "\toption network 'lan'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'ArkHome'\n"
            "\toption encryption 'sae-mixed'\n"
            "\toption key 'MyWifiPassphrase2026'\n"
            "\toption macaddr 'aa:bb:cc:dd:ee:01'\n\n"
            "config wifi-iface 'default_radio1'\n"
            "\toption device 'radio1'\n"
            "\toption network 'lan'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'ArkHome'\n"
            "\toption encryption 'sae'\n"
            "\toption key 'MyWifiPassphrase2026'\n"
            "\toption macaddr 'aa:bb:cc:dd:ee:02'\n\n"
            "config wifi-iface 'guest_radio0'\n"
            "\toption device 'radio0'\n"
            "\toption network 'guest'\n"
            "\toption mode 'ap'\n"
            "\toption ssid 'ArkGuest'\n"
            "\toption encryption 'psk2'\n"
            "\toption key 'GuestPass123'\n"
            + extra_wireless,
        )
        self._write_peers(
            [
                {
                    "node_id": "11:22:33:44:55:66",
                    "ip": "192.168.73.10",
                    "hostname": "ARK-SAT-1",
                    "online": True,
                    "last_seen": int(time.time()),
                    "wpad_ft_sae": peer_ft,
                    "wpad_wnm": peer_wnm,
                    "radios": [{"band": "5g", "bssid": "11:22:33:44:55:77"}],
                }
            ]
        )

    # ------------------------------------------------------------------
    # 1. Binary NUL-delimited wpad probe (zero false positives)
    # ------------------------------------------------------------------
    def test_01_wpad_nul_probe_no_false_positive(self):
        # Decoy: wpad-basic-mbedtls has bss_transition_query_rx (substring of bss_transition!)
        self._setup_wpad("wpad-basic-mbedtls", ["bss_transition_query_rx", "sae_groups", "r0kh_partial"])
        res = self._run_sh(f'. "{RRM_ADV_SH}"; ark_adv_wpad_caps', check=True)
        self.assertEqual(res.stdout.strip(), "0|0|0|0")

        # Even if binary has full symbols, wpad-basic package MUST still block FT-SAE & WNM
        self._setup_wpad(
            "wpad-basic-mbedtls",
            ["r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition"],
        )
        res = self._run_sh(f'. "{RRM_ADV_SH}"; ark_adv_wpad_caps', check=True)
        self.assertEqual(res.stdout.strip(), "0|0|0|0")

        # Full wpad-mbedtls + exact symbols
        self._setup_wpad(
            "wpad-mbedtls",
            ["r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition"],
        )
        res = self._run_sh(f'. "{RRM_ADV_SH}"; ark_adv_wpad_caps', check=True)
        self.assertEqual(res.stdout.strip(), "1|1|0|0")

        # Full wpad-mesh-openssl + AFC + Puncturing symbols
        self._setup_wpad(
            "wpad-mesh-openssl",
            [
                "r0kh",
                "r1kh",
                "ft_psk_generate_local",
                "sae_groups",
                "bss_transition",
                "afcd_sock",
                "afc_cert_ids",
                "punct_acs_threshold",
            ],
        )
        res = self._run_sh(f'. "{RRM_ADV_SH}"; ark_adv_wpad_caps', check=True)
        self.assertEqual(res.stdout.strip(), "1|1|1|1")

        # QSDK always returns 0|0|0|0
        res = self._run_sh(
            f'. "{RRM_ADV_SH}"; ark_has_qca_wifi() {{ return 0; }}; ark_adv_wpad_caps',
            check=True,
        )
        self.assertEqual(res.stdout.strip(), "0|0|0|0")

    # ------------------------------------------------------------------
    # 2. FT-SAE Centralized: all 8 Go/No-Go gates negative tests
    # ------------------------------------------------------------------
    def test_02_ftsae_all_8_gates_negative(self):
        # Gate 1: QSDK
        self._setup_ftsae_cluster()
        res = self._run_sh(f'. "{RRM_ADV_SH}"; ark_has_qca_wifi() {{ return 0; }}; ark_ftsae_probe', check=True)
        data = json.loads(res.stdout)
        self.assertFalse(data["eligible"])
        self.assertEqual(data["reason"], "qsdk_forbidden")

        # Gate 2: Blocked drivers (brcmfmac & ath10k_ct)
        for drv in ("brcmfmac", "ath10k_ct"):
            res = self._run_ctrl(["rrm-ftsae-toggle", "1"], extra_env={"ARK_TEST_WIFI_DRIVER": drv})
            self.assertNotEqual(res.returncode, 0)
            self.assertEqual(json.loads(res.stdout)["reason"], "driver_blocked")

        # Gate 3: Conservative profile
        self._uci_set("equipe_dashboard.roaming.profile", "conservative")
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "profile_conservative")
        self._uci_set("equipe_dashboard.roaming.profile", "residential")

        # Gate 4: wpad-basic
        self._setup_wpad("wpad-basic-mbedtls", ["bss_transition_query_rx"])
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "wpad_basic_or_missing")

        # Gate 5: Solo AP (no peers online)
        self._setup_ftsae_cluster()
        self._write_peers([])
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "requires_multi_ap_cluster")

        # Gate 6: Peer missing full wpad
        self._setup_ftsae_cluster(peer_ft=False, peer_wnm=True)
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "peer_wpad_not_full")

        # Gate 7: MLO active blocks FT-SAE
        self._setup_ftsae_cluster()
        self._uci_set("wireless.default_radio0.mlo", "1")
        self._uci_set("wireless.default_radio1.mlo", "1")
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "mlo_active_blocked")

        # Gate 8: isolate=1 on sibling band of same SSID blocks entire SSID; zero wireless mutation
        self._setup_ftsae_cluster()
        self._uci_set("wireless.default_radio0.isolate", "1")
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "no_eligible_sae_ssid")
        self.assertEqual(self._uci_get("wireless.default_radio1.ieee80211r"), "")

    # ------------------------------------------------------------------
    # 3. FT-SAE positive apply: key independence, chmod 600, nasid, r0kh/r1kh, sync
    # ------------------------------------------------------------------
    def test_03_ftsae_apply_keys_nasid_chmod600_and_sync(self):
        self._setup_ftsae_cluster()
        sync_log = self.root / "tmp" / "ftsae_sync_calls.log"
        # Mock curl to capture nonce + ftsae_sync POST (returning real Satellite VAP entries!)
        self._write_mock_bin(
            "curl",
            f'echo "$*" >> "{sync_log}"\n'
            'case "$*" in\n'
            '  *"op=nonce"*) echo \'{"ok":true,"nonce":"0123456789abcdef0123456789abcdef","ts":1770000000}\' ;;\n'
            '  *) echo \'{"ok":true,"op":"ftsae_sync","applied":true,"entries":[{"bssid":"11:22:33:44:55:88","nasid":"112233445588","ssid":"ArkHome"}]}\' ;;\n'
            'esac\n',
        )
        # Mock ubus usteer remote_info returning another real remote VAP BSSID
        self._write_mock_bin(
            "ubus",
            'case "$*" in\n'
            '  *"usteer remote_info"*) echo \'{"hostapd.phy0-ap0":{"bssid":"11:22:33:44:55:99","ssid":"ArkHome"}}\' ;;\n'
            '  *) echo \'{}\' ;;\n'
            'esac\n',
        )
        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertEqual(res.returncode, 0, f"stderr={res.stderr} stdout={res.stdout}")
        out = json.loads(res.stdout)
        self.assertTrue(out["ok"])
        self.assertTrue(out["enabled"])

        # Key: 64-hex lowercase, distinct from cluster_token and Wi-Fi passphrase
        fkey = self._uci_get("equipe_dashboard.roaming.ft_sae_key")
        self.assertEqual(len(fkey), 64)
        self.assertTrue(all(c in "0123456789abcdef" for c in fkey))
        self.assertNotEqual(fkey, "ArkClusterSecretToken2026ABCD")
        self.assertNotEqual(fkey, "MyWifiPassphrase2026")

        # chmod 600 on BOTH equipe_dashboard and wireless
        for cfg in ("equipe_dashboard", "wireless"):
            mode = stat.S_IMODE(os.stat(Path(self.sb.etc_config) / cfg).st_mode)
            self.assertEqual(mode, 0o600, f"{cfg} mode was {oct(mode)}, expected 0o600")

        # Verify UCI wireless fields: option nasid (NEVER nas_identifier!), explicit r0kh/r1kh
        w_text = (Path(self.sb.etc_config) / "wireless").read_text(encoding="utf-8")
        self.assertNotIn("nas_identifier", w_text)
        self.assertEqual(self._uci_get("wireless.default_radio0.ieee80211r"), "1")
        self.assertEqual(self._uci_get("wireless.default_radio0.ft_psk_generate_local"), "0")
        self.assertEqual(self._uci_get("wireless.default_radio0.ft_over_ds"), "0")
        self.assertEqual(self._uci_get("wireless.default_radio0.reassociation_deadline"), "20000")
        self.assertEqual(self._uci_get("wireless.default_radio0.pmk_r1_push"), "1")
        self.assertEqual(self._uci_get("wireless.default_radio0.r0_key_lifetime"), "10000")
        self.assertEqual(self._uci_get("wireless.default_radio0.nasid"), "aabbccddee01")
        self.assertEqual(self._uci_get("wireless.default_radio0.ieee80211w"), "1")
        self.assertEqual(self._uci_get("wireless.default_radio1.nasid"), "aabbccddee02")
        self.assertEqual(self._uci_get("wireless.default_radio1.ieee80211w"), "2")

        # r0kh & r1kh contain local cross-band BSSIDs + real remote VAP BSSIDs (NEVER LAN node_id!)
        r0_text = self._uci_get("wireless.default_radio1.r0kh")
        self.assertIn(f"aa:bb:cc:dd:ee:01,aabbccddee01,{fkey}", r0_text)
        self.assertIn(f"aa:bb:cc:dd:ee:02,aabbccddee02,{fkey}", r0_text)
        self.assertIn(f"11:22:33:44:55:77,112233445577,{fkey}", r0_text)
        self.assertIn(f"11:22:33:44:55:88,112233445588,{fkey}", r0_text)
        self.assertIn(f"11:22:33:44:55:99,112233445599,{fkey}", r0_text)
        self.assertNotIn("11:22:33:44:55:66", r0_text)

        # Verify _ark_rrm_local_radios_compact_json emits "bssid" from live iwinfo
        self._write_mock_bin(
            "iwinfo",
            'echo "phy1-ap0 ESSID: ArkHome"\n'
            'echo "          Access Point: AA:BB:CC:DD:EE:02"\n'
            'echo "          Mode: Master  Channel: 36 (5.180 GHz)  HT Mode: HE80"\n',
        )
        rad_res = self._run_sh(f'. "{RRM_SH}"; _ark_rrm_local_radios_compact_json false', check=True)
        radios = json.loads(rad_res.stdout)
        self.assertTrue(any(r.get("bssid") == "aa:bb:cc:dd:ee:02" for r in radios), radios)

        # Guest network untouched
        self.assertEqual(self._uci_get("wireless.guest_radio0.ieee80211r"), "")

        # Snapshot saved with __unset__
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.saved_ftsae_11w_default_radio1"), "__unset__")

        # Cluster sync POST ?op=ftsae_sync invoked for peer 192.168.73.10
        self.assertTrue(sync_log.exists())
        calls = sync_log.read_text(encoding="utf-8")
        self.assertIn("192.168.73.10", calls)
        self.assertIn("op=ftsae_sync", calls)

    # ------------------------------------------------------------------
    # 4. FT-SAE doctor.sh T-039 (valid OK vs illegal WARN/FIXED), roaming.sh, rollback & disable
    # ------------------------------------------------------------------
    def test_04_ftsae_doctor_t039_roaming_rollback_and_disable(self):
        self._setup_ftsae_cluster()
        self._uci_set("wireless.default_radio0.ieee80211w", "1")
        self._write_mock_bin("curl", 'echo \'{"ok":true,"nonce":"0123456789abcdef0123456789abcdef"}\'')

        res = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertEqual(res.returncode, 0, res.stderr)

        # roaming.sh MUST preserve valid centralized FT-SAE (returns 1 = unchanged)
        r_res = self._run_sh(f'. "{ROAMING_SH}"; ark_roaming_apply_11r_iface default_radio1 b4c5 residential')
        self.assertEqual(r_res.returncode, 1)
        self.assertEqual(self._uci_get("wireless.default_radio1.ieee80211r"), "1")
        self.assertNotEqual(self._uci_get("wireless.default_radio1.r0kh"), "")

        # REAL doctor.sh 12b (ark-doctor --json) MUST report OK (FT-SAE centralizado)
        doc_ok = self._run_ctrl(["ark-doctor", "--json"])
        self.assertEqual(doc_ok.returncode, 0, doc_ok.stderr)
        doc_ok_json = json.loads(doc_ok.stdout)
        wpa3_chk = [c for c in doc_ok_json["checks"] if c["name"] == "Compatibilidade WPA3 e Roaming"][0]
        self.assertEqual(wpa3_chk["status"], "OK")
        self.assertIn("OK (FT-SAE centralizado)", wpa3_chk["message"])

        # Peer downgrades to wpad-basic -> REAL ark-doctor --fix --json triggers automatic rollback!
        self._write_peers(
            [
                {
                    "node_id": "11:22:33:44:55:66",
                    "ip": "192.168.73.10",
                    "online": True,
                    "last_seen": int(time.time()),
                    "wpad_ft_sae": False,
                    "wpad_wnm": True,
                }
            ]
        )
        doc_rb = self._run_ctrl(["ark-doctor", "--fix", "--json"])
        self.assertEqual(doc_rb.returncode, 0, doc_rb.stderr)
        rb_checks = {c["name"]: c for c in json.loads(doc_rb.stdout)["checks"]}
        self.assertEqual(rb_checks["FT-SAE Centralizado"]["status"], "FIXED")
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_enabled"), "0")
        self.assertEqual(self._uci_get("wireless.default_radio1.ieee80211r"), "")
        self.assertEqual(self._uci_get("wireless.default_radio1.r0kh"), "")
        self.assertEqual(self._uci_get("wireless.default_radio1.nasid"), "")
        # Restored saved ieee80211w: default_radio0 -> 1, default_radio1 -> deleted (__unset__)
        self.assertEqual(self._uci_get("wireless.default_radio0.ieee80211w"), "1")
        self.assertEqual(self._uci_get("wireless.default_radio1.ieee80211w"), "")

        # Illegal FT-SAE (ft_sae_enabled=0 + ieee80211r=1 + ft_psk_generate_local=1 + stale r0kh/r1kh/nasid)
        self._uci_set("wireless.default_radio1.ieee80211r", "1")
        self._uci_set("wireless.default_radio1.ft_psk_generate_local", "1")
        self._uci_set("wireless.default_radio1.r0kh", "aa:bb:cc:dd:ee:02,aabbccddee02,deadbeef")
        self._uci_set("wireless.default_radio1.r1kh", "aa:bb:cc:dd:ee:02,aa:bb:cc:dd:ee:02,deadbeef")
        self._uci_set("wireless.default_radio1.nasid", "aabbccddee02")
        self._uci_set("wireless.default_radio1.pmk_r1_push", "1")
        # REAL ark-doctor --json reports WARN without --fix
        doc_warn = self._run_ctrl(["ark-doctor", "--json"])
        self.assertEqual(doc_warn.returncode, 0, doc_warn.stderr)
        warn_chk = [c for c in json.loads(doc_warn.stdout)["checks"] if c["name"] == "Compatibilidade WPA3 e Roaming"][0]
        self.assertEqual(warn_chk["status"], "WARN")
        # REAL ark-doctor --fix --json reports FIXED and deletes ALL FT-SAE keys
        doc_fix = self._run_ctrl(["ark-doctor", "--fix", "--json"])
        self.assertEqual(doc_fix.returncode, 0, doc_fix.stderr)
        fix_chk = [c for c in json.loads(doc_fix.stdout)["checks"] if c["name"] == "Compatibilidade WPA3 e Roaming"][0]
        self.assertEqual(fix_chk["status"], "FIXED")
        for k in ("ieee80211r", "ft_psk_generate_local", "r0kh", "r1kh", "nasid", "pmk_r1_push"):
            self.assertEqual(self._uci_get(f"wireless.default_radio1.{k}"), "")

        # Also verify roaming.sh cleans illegal FT-SAE keys directly
        self._uci_set("wireless.default_radio1.ieee80211r", "1")
        self._uci_set("wireless.default_radio1.r0kh", "aa:bb:cc:dd:ee:02,aabbccddee02,deadbeef")
        self._uci_set("wireless.default_radio1.nasid", "aabbccddee02")
        r_clean = self._run_sh(f'. "{ROAMING_SH}"; ark_roaming_apply_11r_iface default_radio1 b4c5 residential')
        self.assertEqual(r_clean.returncode, 0)
        for k in ("ieee80211r", "r0kh", "nasid"):
            self.assertEqual(self._uci_get(f"wireless.default_radio1.{k}"), "")

    # ------------------------------------------------------------------
    # 5. CGI: heartbeat wpad caps + authenticated POST ?op=ftsae_sync
    # ------------------------------------------------------------------
    def test_05_cgi_ftsae_sync_and_heartbeat_wpad_caps(self):
        self._setup_ftsae_cluster()
        tok = "ArkClusterSecretToken2026ABCD"
        self._write_mock_bin("ip", 'echo "192.168.73.10 dev br-lan src 192.168.73.1"\n')

        # Step 1: GET nonce + POST heartbeat with wpad_ft_sae & wpad_wnm
        st, _, body = self._call_cgi("GET", "op=nonce")
        self.assertEqual(st, 200)
        nonce = json.loads(body)["nonce"]
        hb_body = json.dumps(
            {
                "node_id": "22:33:44:55:66:77",
                "hostname": "SAT-2",
                "platform": "mac80211",
                "wpad_ft_sae": True,
                "wpad_wnm": True,
                "radios": [],
            }
        )
        now = int(time.time())
        auth = _sign_hmac(tok, "POST", "heartbeat", "22:33:44:55:66:77", now, nonce, hb_body)
        st, _, body = self._call_cgi("POST", "op=heartbeat", hb_body, {"HTTP_AUTHORIZATION": auth})
        self.assertEqual(st, 200, body)
        peers_data = json.loads((self.root / "tmp" / "ark-cluster-peers.json").read_text(encoding="utf-8"))
        sat2 = [p for p in peers_data["peers"] if p["node_id"] == "22:33:44:55:66:77"][0]
        self.assertTrue(sat2["wpad_ft_sae"])
        self.assertTrue(sat2["wpad_wnm"])

        # Step 2: Authenticated POST ?op=ftsae_sync applies remote FT-SAE config & chmod 600
        st, _, body = self._call_cgi("GET", "op=nonce")
        nonce2 = json.loads(body)["nonce"]
        fkey = "a" * 64
        sync_body = json.dumps(
            {
                "action": "sync",
                "plan_epoch": now,
                "ft_sae_key": fkey,
                "entries": [{"bssid": "cc:dd:ee:ff:00:11", "nasid": "ccddeeff0011", "ssid": "ArkHome"}],
            }
        )
        auth2 = _sign_hmac(tok, "POST", "ftsae_sync", "cc:dd:ee:ff:00:11", now, nonce2, sync_body)
        st, _, body = self._call_cgi("POST", "op=ftsae_sync", sync_body, {"HTTP_AUTHORIZATION": auth2})
        self.assertEqual(st, 200, body)
        self.assertTrue(json.loads(body)["applied"])
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_key"), fkey)
        self.assertIn(f"cc:dd:ee:ff:00:11,ccddeeff0011,{fkey}", self._uci_get("wireless.default_radio1.r0kh"))
        self.assertEqual(stat.S_IMODE(os.stat(Path(self.sb.etc_config) / "wireless").st_mode), 0o600)

        # Replay of nonce2 MUST be rejected (403)
        st_rep, _, _ = self._call_cgi("POST", "op=ftsae_sync", sync_body, {"HTTP_AUTHORIZATION": auth2})
        self.assertEqual(st_rep, 403)

        # Short/invalid key MUST be rejected (403)
        st, _, body = self._call_cgi("GET", "op=nonce")
        nonce3 = json.loads(body)["nonce"]
        bad_body = json.dumps({"action": "sync", "plan_epoch": now, "ft_sae_key": "short", "entries": []})
        auth3 = _sign_hmac(tok, "POST", "ftsae_sync", "cc:dd:ee:ff:00:11", now, nonce3, bad_body)
        st_bad, _, _ = self._call_cgi("POST", "op=ftsae_sync", bad_body, {"HTTP_AUTHORIZATION": auth3})
        self.assertEqual(st_bad, 403)

        # Remote disable cleans up cleanly (200)
        st, _, body = self._call_cgi("GET", "op=nonce")
        nonce4 = json.loads(body)["nonce"]
        dis_body = json.dumps({"action": "disable", "plan_epoch": now})
        auth4 = _sign_hmac(tok, "POST", "ftsae_sync", "cc:dd:ee:ff:00:11", now, nonce4, dis_body)
        st_dis, _, body_dis = self._call_cgi("POST", "op=ftsae_sync", dis_body, {"HTTP_AUTHORIZATION": auth4})
        self.assertEqual(st_dis, 200, body_dis)
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_enabled"), "0")
        self.assertEqual(self._uci_get("wireless.default_radio1.r0kh"), "")

    # ------------------------------------------------------------------
    # 6. Preamble Puncturing (6 gates AND, threshold=20 rejected, CSA EHT blocked)
    # ------------------------------------------------------------------
    def test_06_puncturing_6_gates_threshold_20_rejected_and_csa_eht_blocked(self):
        self._setup_wpad("wpad-mbedtls", ["punct_acs_threshold", "r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition"])
        self._write_config(
            "wireless",
            "config wifi-device 'radio1'\n"
            "\toption type 'mac80211'\n"
            "\toption band '5g'\n"
            "\toption channel 'auto'\n"
            "\toption htmode 'EHT160'\n"
            "\toption country 'BR'\n"
            "\tlist hostapd_options 'acs_exclude_6ghz_non_psc=1'\n",
        )
        # Rejects 20, 49, 91, abc with exit code 2!
        for bad_thr in ("20", "49", "91", "abc"):
            res = self._run_ctrl(["rrm-punct-set", bad_thr])
            self.assertEqual(res.returncode, 2, f"Expected exit 2 for threshold={bad_thr}")

        # Blocked when driver lacks [ PUNCT ]
        iw_cache = self.root / "tmp" / "ark-iw-info.cache"
        iw_cache.parent.mkdir(parents=True, exist_ok=True)
        iw_cache.write_text("Wiphy phy0\n\tEHT Iftypes: AP\n", encoding="utf-8")
        res = self._run_ctrl(["rrm-punct-set", "75"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "driver_no_punct_feature")

        # Blocked when channel is static (36)
        iw_cache.write_text("Wiphy phy0\n\tSupported extended features:\n\t\t* [ PUNCT ]: preamble puncturing\n\tEHT Iftypes: AP\n", encoding="utf-8")
        self._uci_set("wireless.radio1.channel", "36")
        res = self._run_ctrl(["rrm-punct-set", "75"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "requires_eht_5g_6g_auto_channel")

        # Blocked when wpad lacks punct_acs_threshold (OpenWrt 23.05)
        self._uci_set("wireless.radio1.channel", "auto")
        self._setup_wpad("wpad-mbedtls", ["r0kh", "r1kh", "sae_groups", "bss_transition"])
        res = self._run_ctrl(["rrm-punct-set", "75"])
        self.assertNotEqual(res.returncode, 0)
        self.assertEqual(json.loads(res.stdout)["reason"], "wpad_no_ieee80211be")

        # Eligible: apply 75 -> preserves acs_exclude_6ghz_non_psc=1 and saves snapshot
        self._setup_wpad("wpad-mbedtls", ["punct_acs_threshold", "r0kh", "r1kh", "sae_groups", "bss_transition"])
        res = self._run_ctrl(["rrm-punct-set", "75"])
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(json.loads(res.stdout)["enabled"])
        opts = self._uci_get("wireless.radio1.hostapd_options")
        self.assertIn("acs_exclude_6ghz_non_psc=1", opts)
        self.assertIn("punct_acs_threshold=75", opts)
        self.assertEqual(self._uci_get("equipe_dashboard.rrm_adv.saved_punct_opts_radio1"), "acs_exclude_6ghz_non_psc=1")

        # CSA ubus switch_chan MUST be blocked on EHT* or active puncturing (forces reload, never calls switch_chan)
        ubus_log = self.root / "tmp" / "ubus_csa.log"
        self._write_mock_bin(
            "ubus",
            f'echo "$*" >> "{ubus_log}"\n'
            'case "$1" in -v) echo \'"switch_chan":{"freq":"Integer","bandwidth":"Integer"}\' ;; *) exit 0 ;; esac\n',
        )
        csa_res = self._run_sh(f'. "{RRM_SH}"; ark_rrm_apply_csa phy1-ap0 radio1 36 5180 160', check=True)
        self.assertEqual(csa_res.stdout.strip(), "reload")
        self.assertFalse(ubus_log.exists(), "ubus switch_chan MUST NOT be invoked on EHT* / puncturing!")

        # Disable (0) removes ONLY punct_acs_threshold and preserves acs_exclude_6ghz_non_psc=1
        res = self._run_ctrl(["rrm-punct-set", "0"])
        self.assertEqual(res.returncode, 0, res.stderr)
        opts_after = self._uci_get("wireless.radio1.hostapd_options")
        self.assertIn("acs_exclude_6ghz_non_psc=1", opts_after)
        self.assertNotIn("punct_acs_threshold", opts_after)

    # ------------------------------------------------------------------
    # 7. AFC 6 GHz Readiness (5 gates, BR/EU/US, zero afc_request_id, LPI watchdog)
    # ------------------------------------------------------------------
    def test_07_afc_readiness_5_gates_zero_request_id_and_lpi_watchdog(self):
        # No 6G radio -> unavailable
        self._write_config(
            "wireless",
            "config wifi-device 'radio0'\n\toption band '5g'\n\toption country 'US'\n",
        )
        res = self._run_ctrl(["rrm-afc-status"])
        self.assertEqual(res.returncode, 0)
        afc = json.loads(res.stdout)["afc"]
        self.assertEqual(afc["state"], "unavailable")
        self.assertEqual(afc["reason"], "no_6g_radio")

        # Add 6G radio with BR (Anatel regulatory_pending, locked 5925-6425)
        self._write_config(
            "wireless",
            "config wifi-device 'radio2'\n"
            "\toption type 'mac80211'\n"
            "\toption band '6g'\n"
            "\toption channel '37'\n"
            "\toption htmode 'EHT160'\n"
            "\toption country 'BR'\n"
            "\tlist hostapd_options 'acs_exclude_6ghz_non_psc=1'\n",
        )
        self._setup_wpad("wpad-mbedtls", ["afcd_sock", "afc_cert_ids"])
        res = self._run_ctrl(["rrm-afc-status"])
        afc_br = json.loads(res.stdout)["afc"]
        self.assertEqual(afc_br["state"], "regulatory_pending")
        self.assertEqual(afc_br["country_policy"], "regulatory_pending")
        self.assertEqual(afc_br["freq_range"], "5925-6425")
        # Attempting SP activation in BR MUST fail and NOT mutate wireless
        res_br = self._run_ctrl(["rrm-afc-set", "1", "SN001", "ANATEL-1", "-23.5", "-46.6", "3.0", "/var/run/afcd.sock"])
        self.assertNotEqual(res_br.returncode, 0)
        self.assertEqual(self._uci_get("wireless.radio2.reg_power_type"), "")

        # EU (DE) -> not_permitted
        self._uci_set("wireless.radio2.country", "DE")
        afc_de = json.loads(self._run_ctrl(["rrm-afc-status"]).stdout)["afc"]
        self.assertEqual(afc_de["state"], "unavailable")
        self.assertEqual(afc_de["country_policy"], "not_permitted")

        # JP -> unknown_lpi_only -> unavailable
        self._uci_set("wireless.radio2.country", "JP")
        afc_jp = json.loads(self._run_ctrl(["rrm-afc-status"]).stdout)["afc"]
        self.assertEqual(afc_jp["state"], "unavailable")
        self.assertEqual(afc_jp["country_policy"], "unknown_lpi_only")

        # US without CONFIG_AFC in wpad -> unavailable
        self._uci_set("wireless.radio2.country", "US")
        self._setup_wpad("wpad-mbedtls", ["r0kh", "r1kh"])
        afc_no_wpad = json.loads(self._run_ctrl(["rrm-afc-status"]).stdout)["afc"]
        self.assertEqual(afc_no_wpad["state"], "unavailable")
        self.assertEqual(afc_no_wpad["reason"], "wpad_no_config_afc")

        # US with CONFIG_AFC in wpad, without live afcd socket -> ready_pending
        self._setup_wpad("wpad-mbedtls", ["afcd_sock", "afc_cert_ids"])
        afc_pend = json.loads(self._run_ctrl(["rrm-afc-status"]).stdout)["afc"]
        self.assertEqual(afc_pend["state"], "ready_pending")
        self.assertEqual(afc_pend["reason"], "afcd_missing_or_stopped")

        # US with ALL 5 gates passing: executable afcd + real AF_UNIX socket
        afcd_bin = self.root / "usr" / "sbin" / "afcd"
        afcd_bin.parent.mkdir(parents=True, exist_ok=True)
        afcd_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        afcd_bin.chmod(0o755)

        with tempfile.TemporaryDirectory(prefix="ark_afcd_") as sock_dir:
            sock_path = os.path.join(sock_dir, "afcd.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                srv.bind(sock_path)
                srv.listen(1)

                # Reject injection/invalid inputs (exit 2)
                bad_res = self._run_ctrl(["rrm-afc-set", "1", "SN;rm", "FCC1", "37.3", "-122.0", "3.0", sock_path])
                self.assertEqual(bad_res.returncode, 2)
                bad_sock = self._run_ctrl(["rrm-afc-set", "1", "SN123", "FCC1", "37.3", "-122.0", "3.0", "/tmp/../etc/passwd"])
                self.assertEqual(bad_sock.returncode, 2)

                # Valid activation -> active_sp, ZERO afc_request_id, preserves acs_exclude_6ghz_non_psc=1
                ok_res = self._run_ctrl(
                    ["rrm-afc-set", "1", "SN-12345", "FCCID-9988", "37.386", "-122.084", "3.5", sock_path]
                )
                self.assertEqual(ok_res.returncode, 0, f"stderr={ok_res.stderr} stdout={ok_res.stdout}")
                self.assertEqual(json.loads(ok_res.stdout)["state"], "active_sp")
                self.assertEqual(self._uci_get("wireless.radio2.reg_power_type"), "1")
                self.assertEqual(self._uci_get("equipe_dashboard.afc.saved_reg_power_type"), "__unset__")

                w_text = (Path(self.sb.etc_config) / "wireless").read_text(encoding="utf-8")
                self.assertNotIn("afc_request_id", w_text)
                self.assertIn(f"afcd_sock={sock_path}", w_text)
                self.assertIn("afc_request_version=1.4", w_text)
                self.assertIn("afc_linear_polygon=-122.084:37.386", w_text)
                self.assertIn("afc_op_class=131,132,133,134,137", w_text)
                self.assertNotIn("afc_op_class=131:132", w_text)
                self.assertIn("afc_freq_range=5925-6425,6525-6875", w_text)
                self.assertIn("acs_exclude_6ghz_non_psc=1", w_text)

                # Watchdog healthy while socket is up & 6G channel > 0
                self._write_mock_bin("iwinfo", 'echo "phy2-ap0 ESSID: Test"\necho "Mode: Master  Channel: 37 (6.135 GHz)"\n')
                wd_ok = self._run_ctrl(["rrm-afc-watchdog"])
                self.assertEqual(wd_ok.returncode, 0)
                self.assertEqual(json.loads(wd_ok.stdout)["action"], "healthy")

                # Watchdog fallback Test B: 6 GHz Channel: 0 -> fallback_lpi + restores saved_reg_power_type
                self._write_mock_bin("iwinfo", 'echo "phy2-ap0 ESSID: Test"\necho "Mode: Master  Channel: 0 (unknown)"\n')
                wd_ch0 = self._run_ctrl(["rrm-afc-watchdog"])
                self.assertEqual(wd_ch0.returncode, 0)
                self.assertEqual(json.loads(wd_ch0.stdout)["state"], "fallback_lpi")
                self.assertEqual(json.loads(wd_ch0.stdout)["reason"], "radio_6g_channel_zero")
                self.assertEqual(self._uci_get("wireless.radio2.reg_power_type"), "")
                w_after = (Path(self.sb.etc_config) / "wireless").read_text(encoding="utf-8")
                self.assertNotIn("afcd_sock=", w_after)
                self.assertNotIn("afc_serial_number=", w_after)
                self.assertIn("acs_exclude_6ghz_non_psc=1", w_after)

                # Subsequent watchdog tick is noop (no reload loop!)
                wd_noop = self._run_ctrl(["rrm-afc-watchdog"])
                self.assertEqual(json.loads(wd_noop.stdout)["action"], "noop")
                self.assertEqual(json.loads(wd_noop.stdout)["state"], "fallback_lpi")

                # Re-enable, then kill socket -> Watchdog fallback Test A: afcd_sock_down
                self._write_mock_bin("iwinfo", 'echo "Mode: Master  Channel: 37 (6.135 GHz)"\n')
                ok_res2 = self._run_ctrl(
                    ["rrm-afc-set", "1", "SN-12345", "FCCID-9988", "37.386", "-122.084", "3.5", sock_path]
                )
                self.assertEqual(ok_res2.returncode, 0)
            finally:
                srv.close()
                if os.path.exists(sock_path):
                    os.unlink(sock_path)

            wd_down = self._run_ctrl(["rrm-afc-watchdog"])
            self.assertEqual(wd_down.returncode, 0)
            self.assertEqual(json.loads(wd_down.stdout)["state"], "fallback_lpi")
            self.assertEqual(json.loads(wd_down.stdout)["reason"], "afcd_sock_down")
            self.assertEqual(self._uci_get("wireless.radio2.reg_power_type"), "")

    # ------------------------------------------------------------------
    # 8. 802.11k Table E-4 toggle + rrm-adv-status contract + perms/hygiene
    # ------------------------------------------------------------------
    def test_08_beacon_11k_toggle_status_contract_and_hygiene(self):
        self._write_config(
            "wireless",
            "config wifi-device 'radio0'\n\toption band '5g'\n\toption country 'BR'\n\n"
            "config wifi-iface 'default_radio0'\n\toption device 'radio0'\n\toption rrm_beacon_report '0'\n",
        )
        # Blocked when ubus lacks rrm_beacon_req
        self._write_mock_bin("ucode", "exit 0")
        self._write_mock_bin("ubus", 'echo \'"hostapd.phy0-ap0": {"get_clients":{}}\'\n')
        res_no = self._run_ctrl(["rrm-11k-toggle", "1"])
        self.assertNotEqual(res_no.returncode, 0)
        self.assertEqual(json.loads(res_no.stdout)["reason"], "hostapd_no_rrm_beacon_req")

        # Eligible when ubus exposes rrm_beacon_req -> keeps UCI rrm_beacon_report='0' untouched!
        self._write_mock_bin("ubus", 'echo \'"hostapd.phy0-ap0": {"rrm_beacon_req":{"addr":"String"}}\'\n')
        res_ok = self._run_ctrl(["rrm-11k-toggle", "1"])
        self.assertEqual(res_ok.returncode, 0, res_ok.stderr)
        self.assertTrue(json.loads(res_ok.stdout)["enabled"])
        self.assertEqual(self._uci_get("equipe_dashboard.rrm.beacon_11k_enabled"), "1")
        self.assertEqual(self._uci_get("wireless.default_radio0.rrm_beacon_report"), "0")

        # Populate /tmp/ark-rrm-state.json and verify rrm-adv-status JSON schema parity with src/modules/rrm_adv.js
        state_file = self.root / "tmp" / "ark-rrm-state.json"
        state_file.parent.mkdir(parents=True, exist_ok=True)
        state_file.write_text(json.dumps({"beacon_11k": {"enabled": True, "count": 7, "entries": []}}), encoding="utf-8")

        st_res = self._run_ctrl(["rrm-adv-status"])
        self.assertEqual(st_res.returncode, 0, st_res.stderr)
        st = json.loads(st_res.stdout)
        self.assertTrue(st["ok"])
        for sec_key in ("ft_sae", "puncturing", "beacon_11k", "afc"):
            self.assertIn(sec_key, st)
        self.assertTrue(st["beacon_11k"]["enabled"])
        self.assertTrue(st["beacon_11k"]["eligible"])
        self.assertEqual(st["beacon_11k"]["count"], 7)

        # Toggle OFF cleanly
        res_off = self._run_ctrl(["rrm-11k-toggle", "0"])
        self.assertEqual(res_off.returncode, 0)
        self.assertFalse(json.loads(res_off.stdout)["enabled"])
        self.assertEqual(self._uci_get("equipe_dashboard.rrm.beacon_11k_enabled"), "0")

        # Permissions & static hygiene checks
        self.assertEqual(stat.S_IMODE(os.stat(RRM_ADV_SH).st_mode), 0o644)
        self.assertEqual(stat.S_IMODE(os.stat(CLUSTER_API).st_mode), 0o755)
        adv_src = RRM_ADV_SH.read_text(encoding="utf-8")
        self.assertNotIn("--no-check-certificate", adv_src)
        self.assertNotIn("curl -k", adv_src)
        self.assertNotIn("nas_identifier", adv_src)
        self.assertNotIn("afc_request_id=", adv_src)

    # ------------------------------------------------------------------
    # 9. Satellite AP post-sync: doctor --fix preservation, async reload + rollback cleanup, entries return
    # ------------------------------------------------------------------
    def test_09_satellite_ftsae_doctor_preservation_async_reload_and_entries(self):
        self._setup_ftsae_cluster()
        # Switch sandbox to Satellite AP (role=secondary, empty /tmp/ark-cluster-peers.json!)
        self._uci_set("equipe_dashboard.mesh.role", "secondary")
        self._uci_set("equipe_dashboard.mesh.master_ip", "192.168.73.1")
        self._write_peers([])

        tok = "ArkClusterSecretToken2026ABCD"
        self._write_mock_bin("ip", 'echo "192.168.73.10 dev br-lan src 192.168.73.1"\n')
        wifi_log = self.root / "tmp" / "sat_wifi_reload.log"
        self._write_mock_bin("wifi", f'echo "$*" >> "{wifi_log}"\nexit 0\n')
        self._write_mock_bin(
            "iwinfo",
            'echo "phy1-ap0 ESSID: ArkHome"\n'
            'echo "          Mode: Master  Channel: 36 (5.180 GHz)  HT Mode: HE80"\n',
        )

        # Authenticated POST ?op=ftsae_sync on Satellite triggers async wifi reload + local_master rollback cleanup
        st, _, body = self._call_cgi("GET", "op=nonce")
        self.assertEqual(st, 200)
        nonce = json.loads(body)["nonce"]
        now = int(time.time())
        fkey = "b" * 64
        sync_body = json.dumps(
            {
                "action": "sync",
                "plan_epoch": now,
                "ft_sae_key": fkey,
                "entries": [{"bssid": "cc:dd:ee:ff:00:11", "nasid": "ccddeeff0011", "ssid": "ArkHome"}],
            }
        )
        auth = _sign_hmac(tok, "POST", "ftsae_sync", "cc:dd:ee:ff:00:11", now, nonce, sync_body)
        st, _, body = self._call_cgi(
            "POST",
            "op=ftsae_sync",
            sync_body,
            {
                "HTTP_AUTHORIZATION": auth,
                "ARK_TEST_FTSAE_REMOTE_RELOAD": "1",
                "ARK_TEST_FTSAE_RB_SEC": "1",
                "ARK_RRM_WATCHDOG_ALLOW_SHORT": "1",
            },
        )
        self.assertEqual(st, 200, body)
        resp = json.loads(body)
        self.assertTrue(resp["applied"])
        # Satellite returns its own real VAP entries for Master convergence
        ret_bssids = [e["bssid"] for e in resp.get("entries", [])]
        self.assertIn("aa:bb:cc:dd:ee:01", ret_bssids)
        self.assertIn("aa:bb:cc:dd:ee:02", ret_bssids)

        # Wait briefly for detached async subshell to run wifi reload + auto-ACK & clear ark-rrm-rollback.json
        rb_file = self.root / "tmp" / "ark-rrm-rollback.json"
        for _ in range(30):
            if wifi_log.exists() and not rb_file.exists():
                break
            time.sleep(0.1)
        self.assertTrue(wifi_log.exists(), "Satellite async wifi reload was not executed!")
        self.assertIn("reload", wifi_log.read_text(encoding="utf-8"))
        self.assertFalse(rb_file.exists(), "Orphan ark-rrm-rollback.json was not cleared by local_master watchdog!")

        # REAL ark-doctor --fix --json on Satellite MUST preserve FT-SAE (OK FT-SAE centralizado)
        doc_sat = self._run_ctrl(["ark-doctor", "--fix", "--json"])
        self.assertEqual(doc_sat.returncode, 0, doc_sat.stderr)
        sat_checks = {c["name"]: c for c in json.loads(doc_sat.stdout)["checks"]}
        self.assertEqual(sat_checks["Compatibilidade WPA3 e Roaming"]["status"], "OK")
        self.assertIn("OK (FT-SAE centralizado)", sat_checks["Compatibilidade WPA3 e Roaming"]["message"])
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_enabled"), "1")
        self.assertNotEqual(self._uci_get("wireless.default_radio1.r0kh"), "")

        # Downgrading Satellite to wpad-basic MUST still cause ark-doctor --fix to wipe FT-SAE
        self._setup_wpad("wpad-basic-mbedtls", ["bss_transition_query_rx"])
        doc_deg = self._run_ctrl(["ark-doctor", "--fix", "--json"])
        self.assertEqual(doc_deg.returncode, 0, doc_deg.stderr)
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_enabled"), "0")
        self.assertEqual(self._uci_get("wireless.default_radio1.r0kh"), "")

    # ------------------------------------------------------------------
    # 10. Audit #100 regressions: ubus BSSID without macaddr/ifname, chmod 600 persistence,
    #     usteer active steering gate, DHCP satellite general.master_ip, and wpad caps cache
    # ------------------------------------------------------------------
    def test_10_audit100_ubus_bssid_no_macaddr_chmod600_usteer_gate_and_cache(self):
        self._setup_wpad(
            "wpad-mbedtls",
            ["r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition", "punct_acs_threshold"],
        )
        # Standard OpenWrt 21.02-25.12+ wireless config: ZERO option macaddr, ZERO option ifname!
        self._write_config(
            "equipe_dashboard",
            "config mesh 'mesh'\n"
            "\toption role 'master'\n"
            "\toption cluster_token 'ArkClusterSecretToken2026ABCD'\n"
            "\toption mobility_domain 'b4c5'\n\n"
            "config roaming 'roaming'\n"
            "\toption profile 'residential'\n"
            "\toption ft_sae_enabled '0'\n",
        )
        self._write_config(
            "wireless",
            "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n\toption channel '6'\n\toption htmode 'HE20'\n\n"
            "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption channel '36'\n\toption htmode 'HE80'\n\n"
            "config wifi-iface 'default_radio0'\n"
            "\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n"
            "\toption ssid 'ArkHome'\n\toption encryption 'sae-mixed'\n\toption key 'MyWifiPassphrase2026'\n\n"
            "config wifi-iface 'default_radio1'\n"
            "\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n"
            "\toption ssid 'ArkHome'\n\toption encryption 'sae'\n\toption key 'MyWifiPassphrase2026'\n",
        )
        self._write_peers(
            [
                {
                    "node_id": "11:22:33:44:55:66",
                    "ip": "192.168.73.10",
                    "online": True,
                    "last_seen": int(time.time()),
                    "wpad_ft_sae": True,
                    "wpad_wnm": True,
                    "radios": [{"band": "5g", "bssid": "11:22:33:44:55:77"}],
                }
            ]
        )
        # Populate real sysfs MACs on dynamic netifd names phy0-ap0 and phy1-ap1
        for ifn, mac in (("phy0-ap0", "de:ad:be:ef:00:11"), ("phy1-ap1", "de:ad:be:ef:00:22")):
            addr_f = self.root / "sys" / "class" / "net" / ifn / "address"
            addr_f.parent.mkdir(parents=True, exist_ok=True)
            addr_f.write_text(mac + "\n", encoding="utf-8")

        # Mock ubus network.wireless status WITH nested config objects (matching real OpenWrt netifd)
        net_wireless_json = json.dumps(
            {
                "radio0": {
                    "up": True,
                    "interfaces": [
                        {"section": "default_radio0", "ifname": "phy0-ap0", "config": {"mode": "ap", "ssid": "ArkHome"}}
                    ],
                },
                "radio1": {
                    "up": True,
                    "interfaces": [
                        {"section": "mesh0_sec", "ifname": "mesh0", "config": {"mode": "mesh"}},
                        {"section": "default_radio1", "ifname": "phy1-ap1", "config": {"mode": "ap", "ssid": "ArkHome"}},
                    ],
                },
            }
        )
        self._write_mock_bin(
            "ubus",
            'case "$*" in\n'
            f"  *'network.wireless status'*) cat <<'EOF'\n{net_wireless_json}\nEOF\n  ;;\n"
            "  *) echo '{}' ;;\n"
            "esac\n",
        )
        self._write_mock_bin("curl", 'echo \'{"ok":true,"nonce":"0123456789abcdef0123456789abcdef"}\'')

        # [LOW-4] usteer assoc_steering=1 blocks FT-SAE with usteer_active_steering
        self._write_config("usteer", "config usteer\n\toption assoc_steering '1'\n\toption probe_steering '0'\n")
        res_ust = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertNotEqual(res_ust.returncode, 0)
        self.assertEqual(json.loads(res_ust.stdout)["reason"], "usteer_active_steering")
        self._uci_set("usteer.@usteer[0].assoc_steering", "0")

        # [CRITICAL-1] Apply FT-SAE without option macaddr/ifname -> MUST resolve real sysfs MACs via ubus!
        res_ok = self._run_ctrl(["rrm-ftsae-toggle", "1"])
        self.assertEqual(res_ok.returncode, 0, f"stderr={res_ok.stderr} stdout={res_ok.stdout}")
        self.assertEqual(self._uci_get("wireless.default_radio0.nasid"), "deadbeef0011")
        self.assertEqual(self._uci_get("wireless.default_radio1.nasid"), "deadbeef0022")
        r0_list = self._uci_get("wireless.default_radio1.r0kh")
        self.assertIn("de:ad:be:ef:00:11,deadbeef0011,", r0_list)
        self.assertIn("de:ad:be:ef:00:22,deadbeef0022,", r0_list)
        self.assertNotIn("00:00:00:00:00:02", r0_list)

        # [MEDIUM-3] External uci commit wireless in rrm.sh, roaming.sh, and doctor.sh MUST re-apply chmod 600!
        w_cfg = Path(self.sb.etc_config) / "wireless"
        for trigger_cmd in (
            f'. "{RRM_SH}"; _ark_rrm_uci commit wireless',
            f'. "{ROAMING_SH}"; _ark_roaming_uci commit wireless',
        ):
            w_cfg.chmod(0o644)
            self._run_sh(trigger_cmd, check=True)
            self.assertEqual(stat.S_IMODE(os.stat(w_cfg).st_mode), 0o600)
        w_cfg.chmod(0o644)
        doc_res = self._run_ctrl(["ark-doctor", "--fix", "--json"])
        self.assertEqual(doc_res.returncode, 0, doc_res.stderr)
        self.assertEqual(stat.S_IMODE(os.stat(w_cfg).st_mode), 0o600)

        # [LOW-3] Cache /tmp/ark-wpad-caps.cache created and invalidated on package change
        cache_f = self.root / "tmp" / "ark-wpad-caps.cache"
        self.assertTrue(cache_f.is_file())
        self.assertTrue(cache_f.read_text(encoding="utf-8").strip().endswith("=1|1|0|1"))
        self._setup_wpad("wpad-basic-mbedtls", ["bss_transition_query_rx"])
        res_basic = self._run_sh(f'. "{RRM_ADV_SH}"; ark_adv_wpad_caps', check=True)
        self.assertEqual(res_basic.stdout.strip(), "0|0|0|0")

        # [HIGH-3b] DHCP Satellite with ONLY general.master_ip (no mesh.master_ip, no lan.gateway)
        self._setup_wpad("wpad-mbedtls", ["r0kh", "r1kh", "ft_psk_generate_local", "sae_groups", "bss_transition"])
        self._write_config(
            "equipe_dashboard",
            "config general 'general'\n\toption role 'secondary'\n\toption master_ip '192.168.73.1'\n\n"
            "config mesh 'mesh'\n\toption cluster_token 'ArkClusterSecretToken2026ABCD'\n\n"
            "config roaming 'roaming'\n\toption profile 'residential'\n\toption ft_sae_enabled '0'\n",
        )
        self._write_config("network", "config interface 'lan'\n\toption proto 'dhcp'\n")
        self._write_peers([])
        probe_dhcp_sat = json.loads(self._run_sh(f'. "{RRM_ADV_SH}"; ark_ftsae_probe', check=True).stdout)
        self.assertTrue(probe_dhcp_sat["eligible"], probe_dhcp_sat)

        # [MEDIUM-3] Remote sync on Satellite without any SAE SSID leaves ZERO dirty state in equipe_dashboard
        self._write_config(
            "wireless",
            "config wifi-device 'radio0'\n\toption band '2g'\n\n"
            "config wifi-iface 'default_radio0'\n\toption device 'radio0'\n\toption mode 'ap'\n"
            "\toption network 'lan'\n\toption ssid 'LegacyWPA2'\n\toption encryption 'psk2'\n",
        )
        bad_sync = self._run_sh(
            f'. "{RRM_ADV_SH}"; ark_ftsae_apply_remote_sync \'{{"action":"sync","plan_epoch":123,"ft_sae_key":"{"c"*64}","entries":[]}}\''
        )
        self.assertNotEqual(bad_sync.returncode, 0)
        self.assertIn("no_eligible_sae_ssid", bad_sync.stdout)
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_enabled"), "0")
        self.assertEqual(self._uci_get("equipe_dashboard.roaming.ft_sae_key"), "")


if __name__ == "__main__":
    unittest.main()
