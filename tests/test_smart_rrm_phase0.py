#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router TDD Suite — Smart RRM & Roaming 2.0 Phase 0B Backend
Covers:
  1. rrm.sh: ark_cluster_commit_secret (+ chmod 600), ark_wifi_txpower_profile (17/20/23, 12/16/18, max, restore, LPI/txpowerlist clamp, Issue #22855 floor >= 1),
     ark_rrm_6g_psc_pool (BR Anatel Ato 10.400 / EU / US / LiveFreqs NO-IR filter / fallback 37), ark_rrm_normalize_htmode_stepdown (B7).
  2. B1/B2/B3/B4/B5/B6/B7/B9 fixes across wifi.sh, 99-ark-router-wifi, system_hardware_leds.sh, ark-mesh-export, devices.sh.
  3. roaming.sh: 3 profiles (conservative | residential | dense), !ark_hostapd_has_wnm guard, ark_roaming_expected_beacon_report,
     symmetric 802.11r per SSID (2.4G + 5G, reassociation_deadline=20000, T-039 OFF on SAE/OWE/none, isolate=1 OFF), 6 GHz FILS/RNR parity.
  4. doctor.sh: all 4 false-OK fixes (Blindagem de Radios Wi-Fi, Band Steering wpad-basic, Estabilidade Wi-Fi rekey, Tabela de Clientes AP mode).
  5. AP sanitization of dhcp.lan (dhcpv4/dhcpv6/ra/ndp/dhcp_option/dns + /tmp/dhcp.leases) and log_size=512 (RAM >= 256 MB vs 128 MB) + snapshot restore.
"""
import json
import os
import re
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO_DIR = Path(__file__).resolve().parent.parent
RRM_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "modules" / "rrm.sh"
UCI_WIFI = REPO_DIR / "root" / "etc" / "uci-defaults" / "99-ark-router-wifi"
MESH_EXPORT = REPO_DIR / "root" / "www" / "cgi-bin" / "ark-mesh-export"


class TestSmartRrmPhase0(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        for cmd_name, body in [("sleep", "exit 0"), ("wifi", "exit 0")]:
            p = Path(self.sb.bin_dir) / cmd_name
            p.unlink(missing_ok=True)
            p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
            p.chmod(0o755)

    def tearDown(self):
        self.sb.cleanup()

    def _write_mock_bin(self, name, body):
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        p.chmod(0o755)
        return p

    def _install_mock_usteer(self, enabled=True):
        init_u = self.root / "etc" / "init.d" / "usteer"
        init_u.parent.mkdir(parents=True, exist_ok=True)
        en_rc = "0" if enabled else "1"
        init_u.write_text(
            f'#!/bin/sh\n[ "$1" = "enabled" ] && exit {en_rc}\nexit 0\n',
            encoding="utf-8",
        )
        init_u.chmod(0o755)

    def _set_wpad_basic(self):
        apk_db = self.root / "lib" / "apk" / "db" / "installed"
        apk_db.parent.mkdir(parents=True, exist_ok=True)
        apk_db.write_text("P:wpad-basic-mbedtls\nV:2025.08.26\n\n", encoding="utf-8")

    # ------------------------------------------------------------------
    # 1. rrm.sh: cluster_token + chmod 600, TX presets + clamp, 6G PSC, stepdown
    # ------------------------------------------------------------------
    def test_01_rrm_cluster_secret_and_chmod_600(self):
        self.assertTrue(RRM_SH.is_file(), "root/usr/lib/ark/modules/rrm.sh must exist")
        r1 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_commit_secret')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(r1.stdout.strip(), "", "ark_cluster_commit_secret must not leak secret to stdout")

        tok1 = self.sb.uci_get("equipe_dashboard.mesh.cluster_token")
        self.assertIsNotNone(tok1)
        self.assertRegex(tok1, r"^[0-9a-fA-F]{64}$", f"Expected 256-bit hex cluster_token, got {tok1!r}")

        cfg_path = Path(self.sb.etc_config) / "equipe_dashboard"
        mode = stat.S_IMODE(cfg_path.stat().st_mode)
        self.assertEqual(mode, 0o600, f"equipe_dashboard must be chmod 600, got {oct(mode)}")

        # Idempotency: second call preserves existing token
        r2 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_commit_secret')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.cluster_token"), tok1)

        # Explicit token override (satellite receiving master token)
        r3 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_cluster_commit_secret "SatTok0123456789abcdef0123456789"')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.cluster_token"), "SatTok0123456789abcdef0123456789")
        self.assertEqual(stat.S_IMODE(cfg_path.stat().st_mode), 0o600)

    def test_02_rrm_txpower_profiles_lpi_clamp_and_issue_22855_floor(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.txpower=20")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.country=BR")
        self.sb.uci_set("wireless.radio2.htmode=EHT160")

        # Mock iwinfo txpowerlist capping radio2 at 21 dBm
        self._write_mock_bin(
            "iwinfo",
            'if [ "$2" = "txpowerlist" ] && [ "$1" = "radio2" ]; then\n'
            '  printf "   10 dBm (10 mW)\\n   21 dBm (125 mW)\\n"\n'
            '  exit 0\n'
            'fi\n'
            'exit 1\n',
        )

        # balanced -> 17 / 20 / min(23,21)=21 + snapshots saved
        r_bal = self.sb.run_control("wifi-txbalance-toggle", "1")
        self.assertEqual(r_bal.returncode, 0, r_bal.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "17")
        self.assertEqual(self.sb.uci_get("wireless.radio1.txpower"), "20")
        self.assertEqual(self.sb.uci_get("wireless.radio2.txpower"), "21")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_txpower_2g"), "20")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_txpower_5g"), "__unset__")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_txpower_6g"), "__unset__")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.txpower_balanced"), "1")

        # low -> 12 / 16 / 18 (without overwriting saved_txpower_* snapshots)
        r_low = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_wifi_txpower_profile low radio0 radio1 radio2')
        self.assertEqual(r_low.returncode, 0, r_low.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "12")
        self.assertEqual(self.sb.uci_get("wireless.radio1.txpower"), "16")
        self.assertEqual(self.sb.uci_get("wireless.radio2.txpower"), "18")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_txpower_2g"), "20")

        # max -> deletes txpower
        r_max = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_wifi_txpower_profile max radio0 radio1 radio2')
        self.assertEqual(r_max.returncode, 0, r_max.stderr)
        self.assertIsNone(self.sb.uci_get("wireless.radio0.txpower"))
        self.assertIsNone(self.sb.uci_get("wireless.radio1.txpower"))
        self.assertIsNone(self.sb.uci_get("wireless.radio2.txpower"))

        # restore -> restores original 20 / unset / unset
        r_off = self.sb.run_control("wifi-txbalance-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "20")
        self.assertIsNone(self.sb.uci_get("wireless.radio1.txpower"))
        self.assertIsNone(self.sb.uci_get("wireless.radio2.txpower"))

        # Issue #22855: floor >= 1 dBm (never 0) and 6 GHz 20 MHz LPI cap (18 dBm)
        self.sb.uci_set("wireless.radio2.htmode=EHT20")
        r_clamp = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/rrm.sh"\n'
            'printf "%s|%s\\n" "$(ark_rrm_clamp_txpower radio0 2g 0)" "$(ark_rrm_clamp_txpower radio2 6g 23)"\n'
        )
        self.assertEqual(r_clamp.returncode, 0, r_clamp.stderr)
        self.assertEqual(r_clamp.stdout.strip(), "1|18")

    def test_03_rrm_6g_psc_pool_and_htmode_stepdown(self):
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.country=BR")

        # No iwinfo -> regulatory mask directly: BR Lower 6G vs US Full 6G
        self._write_mock_bin("iwinfo", "exit 1")
        r_reg = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/rrm.sh"\n'
            'printf "BR=%s\\nEU=%s\\nUS=%s\\n" '
            '"$(ark_rrm_6g_psc_pool radio2 BR)" '
            '"$(ark_rrm_6g_psc_pool radio2 DE)" '
            '"$(ark_rrm_6g_psc_pool radio2 US)"\n'
        )
        self.assertEqual(r_reg.returncode, 0, r_reg.stderr)
        self.assertIn("BR=5 21 37 53 69 85", r_reg.stdout)
        self.assertIn("EU=5 21 37 53 69 85", r_reg.stdout)
        self.assertIn("US=5 21 37 53 69 85 101 117 133 149 165 181 197 213", r_reg.stdout)

        # With live iwinfo freqlist: excludes NO-IR / restricted and intersects with BR mask
        self._write_mock_bin(
            "iwinfo",
            'if [ "$2" = "freqlist" ]; then\n'
            '  printf "  5.975 GHz (Channel 5) [no IR]\\n"\n'
            '  printf "  6.055 GHz (Channel 21)\\n"\n'
            '  printf "  6.135 GHz (Channel 37)\\n"\n'
            '  printf "  6.455 GHz (Channel 101)\\n"\n'
            '  exit 0\n'
            'fi\n'
            'exit 1\n',
        )
        r_live = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_6g_psc_pool radio2 BR')
        self.assertEqual(r_live.stdout.strip(), "21 37")

        # Empty intersection -> safe fallback 37
        self._write_mock_bin(
            "iwinfo",
            'if [ "$2" = "freqlist" ]; then printf "  6.535 GHz (Channel 117)\\n"; exit 0; fi; exit 1',
        )
        r_fb = self.sb.run_sh('. "$ARK_LIB_DIR/modules/rrm.sh"; ark_rrm_6g_psc_pool radio2 BR')
        self.assertEqual(r_fb.stdout.strip(), "37")

        # B7 stepdown preserves PHY generation
        r_sd = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/rrm.sh"\n'
            'printf "%s|%s|%s|%s|%s|%s\\n" '
            '"$(ark_rrm_normalize_htmode_stepdown EHT160 80)" '
            '"$(ark_rrm_normalize_htmode_stepdown EHT40+ 20)" '
            '"$(ark_rrm_normalize_htmode_stepdown EHT320)" '
            '"$(ark_rrm_normalize_htmode_stepdown HE160 80)" '
            '"$(ark_rrm_normalize_htmode_stepdown VHT160 80)" '
            '"$(ark_rrm_normalize_htmode_stepdown HT320 160)"\n'
        )
        self.assertEqual(r_sd.stdout.strip(), "EHT80|EHT20|EHT160|HE80|VHT80|HT160")

    # ------------------------------------------------------------------
    # 2. B1, B2, B3, B4, B5, B7, B9 fixes
    # ------------------------------------------------------------------
    def test_04_b1_b2_b3_b5_b9_wifi_and_uci_defaults(self):
        # B1: mac80211 channels auto & channels set ... auto populate dynamic PSC pool + hostapd_options (no hardcoded 37)
        self._write_mock_bin("iwinfo", "exit 1")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.radio1.country=BR")
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.htmode=EHT160")
        self.sb.uci_set("wireless.radio2.country=BR")

        r_auto = self.sb.run_control("channels", "auto")
        self.assertEqual(r_auto.returncode, 0, r_auto.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio2.channel"), "auto")
        self.assertEqual(self.sb.uci_get("wireless.radio2.channels"), "5 21 37 53 69 85")
        self.assertIn("acs_exclude_6ghz_non_psc=1", self.sb.uci_get("wireless.radio2.hostapd_options") or "")

        # Issue #25019 guard on EHT320 BR -> restricts ACS channels to 320-1 PSCs (5 21 37 53)
        self.sb.uci_set("wireless.radio2.htmode=EHT320")
        r_set = self.sb.run_control("channels", "set", "1", "36", "auto")
        self.assertEqual(r_set.returncode, 0, r_set.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio2.channel"), "auto")
        self.assertEqual(self.sb.uci_get("wireless.radio2.channels"), "5 21 37 53")

        # B5: wifi-width 160 clears acs_exclude_dfs/channels, sets ieee80211h=1 + doth=1, supports ch 100 & moves 149->36
        self.sb.uci_set("wireless.radio1.channel=100")
        self.sb.uci_set("wireless.radio1.acs_exclude_dfs=1")
        self.sb.run_sh("uci -q add_list wireless.radio1.channels=36; uci commit wireless")
        r_w160_100 = self.sb.run_control("wifi-width", "20", "160")
        self.assertEqual(r_w160_100.returncode, 0, r_w160_100.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.htmode"), "HE160")
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "100")
        self.assertIsNone(self.sb.uci_get("wireless.radio1.acs_exclude_dfs"))
        self.assertIsNone(self.sb.uci_get("wireless.radio1.channels"))
        self.assertEqual(self.sb.uci_get("wireless.radio1.ieee80211h"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.doth"), "1")

        self.sb.uci_set("wireless.radio1.channel=149")
        r_w160_149 = self.sb.run_control("wifi-width", "20", "160")
        self.assertEqual(r_w160_149.returncode, 0, r_w160_149.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "36")

        # B2 & B9: Qualcomm QSDK channels auto writes channel=auto + deletes channels before cfg80211tool; MLO recognizes HT160/HT320
        sb_q = RouterSandbox()
        try:
            for cmd_name in ("sleep", "wifi"):
                p = Path(sb_q.bin_dir) / cmd_name
                p.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
                p.chmod(0o755)
            cfg_log = Path(sb_q.temp_dir) / "state" / "cfg80211.log"
            p_cfg = Path(sb_q.bin_dir) / "cfg80211tool"
            p_cfg.write_text(
                "#!/bin/sh\n"
                f'ch="$(uci -q get wireless.wifi2.channel 2>/dev/null || echo unset)"\n'
                f'chs="$(uci -q get wireless.wifi2.channels 2>/dev/null || echo unset)"\n'
                f'printf "%s|ch=%s|chs=%s\\n" "$*" "$ch" "$chs" >> "{cfg_log}"\n'
                "exit 0\n",
                encoding="utf-8",
            )
            p_cfg.chmod(0o755)
            sb_q.uci_set("wireless.wifi0=wifi-device")
            sb_q.uci_set("wireless.wifi0.type=qcawificfg80211")
            sb_q.uci_set("wireless.wifi0.hwmode=11beg")
            sb_q.uci_set("wireless.wifi0.htmode=HT40")
            sb_q.uci_set("wireless.wifi1=wifi-device")
            sb_q.uci_set("wireless.wifi1.type=qcawificfg80211")
            sb_q.uci_set("wireless.wifi1.hwmode=11bea")
            sb_q.uci_set("wireless.wifi1.htmode=HT160")
            sb_q.uci_set("wireless.wifi2=wifi-device")
            sb_q.uci_set("wireless.wifi2.type=qcawificfg80211")
            sb_q.uci_set("wireless.wifi2.hwmode=11bea")
            sb_q.uci_set("wireless.wifi2.htmode=HT320")
            sb_q.uci_set("wireless.wifi2.channel=37")
            sb_q.run_sh("uci -q add_list wireless.wifi2.channels=37; uci commit wireless")
            sb_q.uci_set("wireless.wifi1_ap=wifi-iface")
            sb_q.uci_set("wireless.wifi1_ap.device=wifi1")
            sb_q.uci_set("wireless.wifi1_ap.mode=ap")
            sb_q.uci_set("wireless.wifi1_ap.encryption=sae-mixed")
            sb_q.uci_set("wireless.wifi1_ap.key=QsdkMloSecret123")
            sb_q.uci_set("wireless.wifi2_ap=wifi-iface")
            sb_q.uci_set("wireless.wifi2_ap.device=wifi2")
            sb_q.uci_set("wireless.wifi2_ap.mode=ap")
            sb_q.uci_set("wireless.wifi2_ap.encryption=sae")
            sb_q.uci_set("wireless.wifi2_ap.key=QsdkMloSecret123")

            r_qauto = sb_q.run_control("channels", "auto")
            self.assertEqual(r_qauto.returncode, 0, r_qauto.stderr)
            self.assertEqual(sb_q.uci_get("wireless.wifi2.channel"), "auto")
            self.assertIsNone(sb_q.uci_get("wireless.wifi2.channels"))
            self.assertIn("wifi2 acs_6g_only_psc 1|ch=auto|chs=unset", cfg_log.read_text(encoding="utf-8"))

            # B9: QSDK MLO toggle works with HT160/HT320 when <= 1 VAP/radio
            r_mlo = sb_q.run_control("wifi-mlo-toggle", "1")
            self.assertEqual(r_mlo.returncode, 0, r_mlo.stderr)
            self.assertEqual(sb_q.uci_get("wireless.wifi1_ap.mld"), "mld0")
            self.assertEqual(sb_q.uci_get("wireless.wifi2_ap.mld"), "mld0")

            # DNR-05 preserved: adding 2nd active VAP on wifi1 blocks MLO
            sb_q.uci_set("wireless.wifi1_guest=wifi-iface")
            sb_q.uci_set("wireless.wifi1_guest.device=wifi1")
            sb_q.uci_set("wireless.wifi1_guest.mode=ap")
            sb_q.uci_set("wireless.wifi1_guest.disabled=0")
            r_dnr05 = sb_q.run_control("wifi-mlo-toggle", "1")
            self.assertNotEqual(r_dnr05.returncode, 0)
            self.assertIn("mlo_mbssid=0", r_dnr05.stderr)
        finally:
            sb_q.cleanup()

        # B3: 99-ark-router-wifi sets channel=37 (safe PSC) on 6 GHz mac80211 instead of auto + FILS/RNR
        sb_b3 = RouterSandbox()
        try:
            with open(os.path.join(sb_b3.etc_config, "wireless"), "w", encoding="utf-8") as f:
                f.write(
                    "config wifi-device 'radio2'\n"
                    "\toption type 'mac80211'\n"
                    "\toption band '6g'\n"
                    "\toption channel 'auto'\n"
                    "\toption htmode 'EHT160'\n"
                    "\toption disabled '0'\n"
                    "config wifi-iface 'default_radio2'\n"
                    "\toption device 'radio2'\n"
                    "\toption network 'lan'\n"
                    "\toption mode 'ap'\n"
                    "\toption ssid 'Ark6G'\n"
                    "\toption encryption 'sae'\n"
                )
            r_b3 = sb_b3.run_sh(f'sh "{UCI_WIFI}"')
            self.assertEqual(r_b3.returncode, 0, r_b3.stderr)
            self.assertEqual(sb_b3.uci_get("wireless.radio2.channel"), "37")
            self.assertEqual(sb_b3.uci_get("wireless.default_radio2.fils_discovery_max_interval"), "20")
            self.assertEqual(sb_b3.uci_get("wireless.default_radio2.unsol_bcast_probe_resp_interval"), "20")
            self.assertEqual(sb_b3.uci_get("wireless.default_radio2.rnr"), "1")
        finally:
            sb_b3.cleanup()

    def test_05_b4_system_hardware_wifi_320_requires_6g_and_320_cap(self):
        # Case A: Dual-band Wi-Fi 7 (EHT capabilities on 5G, NO 6 GHz, password contains '320') -> wifi_320 MUST be false
        (self.root / "tmp" / "ark-iw-info.cache").write_text(
            "Band 1:\n\tHT20/HT40\n\tHE Iftypes: AP\nBand 2:\n\tVHT Capabilities\n\tHE Iftypes: AP\n\tEHT Iftypes: AP\n\tSupported Channel Width: 160 MHz\n",
            encoding="utf-8",
        )
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write(
                "config wifi-device 'radio1'\n\toption band '5g'\n\toption htmode 'EHT160'\n"
                "config wifi-iface 'default_radio1'\n\toption device 'radio1'\n\toption key 'Pass320Fake'\n"
            )
        r_dual = self.sb.run_control("system-hardware-info")
        self.assertEqual(r_dual.returncode, 0, r_dual.stderr)
        hw_dual = json.loads(r_dual.stdout)
        self.assertTrue(hw_dual["wifi"]["wifi_be"])
        self.assertFalse(hw_dual["wifi"]["wifi_6g"])
        self.assertFalse(hw_dual["wifi"]["wifi_320"], "Dual-band Wi-Fi 7 without 6 GHz must report wifi_320=false")

        # Case B: Tri-band Wi-Fi 6E (6 GHz present, max 160 MHz, NO 320 MHz cap) -> wifi_6g=true, wifi_320=false
        (self.root / "tmp" / "ark-hw-cache.json").unlink(missing_ok=True)
        (self.root / "tmp" / "ark-iw-info.cache").write_text(
            "Band 4:\n\t6135 MHz [37]\n\tHE Iftypes: AP\n\tSupported Channel Width: 160 MHz\n",
            encoding="utf-8",
        )
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write("config wifi-device 'radio2'\n\toption band '6g'\n\toption htmode 'HE160'\n")
        r_6e = self.sb.run_control("system-hardware-info")
        hw_6e = json.loads(r_6e.stdout)
        self.assertTrue(hw_6e["wifi"]["wifi_6g"])
        self.assertFalse(hw_6e["wifi"]["wifi_320"])

        # Case C: Tri-band Wi-Fi 7 (6 GHz + '320 MHz in the 6 GHz band') -> wifi_6g=true AND wifi_320=true
        (self.root / "tmp" / "ark-hw-cache.json").unlink(missing_ok=True)
        (self.root / "tmp" / "ark-iw-info.cache").write_text(
            "Band 4:\n\t6135 MHz [37]\n\tEHT Iftypes: AP\n\t320 MHz in the 6 GHz band\n",
            encoding="utf-8",
        )
        r_be320 = self.sb.run_control("system-hardware-info")
        hw_be320 = json.loads(r_be320.stdout)
        self.assertTrue(hw_be320["wifi"]["wifi_6g"])
        self.assertTrue(hw_be320["wifi"]["wifi_320"])

    # ------------------------------------------------------------------
    # 3. B6: ark-mesh-export live iwinfo, 6G, non-UNII-3, 802.11s lock,
    #    cluster_token delivery & devices.sh Bearer leases sync
    # ------------------------------------------------------------------
    def test_06_b6_mesh_export_live_iwinfo_6g_mesh_lock_and_cluster_bearer_leases(self):
        with tempfile.TemporaryDirectory(prefix="ark_rrm_b6_") as td:
            mbin = Path(td) / "bin"
            mbin.mkdir()
            pair_file = Path(td) / "ark-mesh-pair.token"
            pair_file.write_text("PairWin180s 4102444800\n", encoding="utf-8")
            (mbin / "ip").write_text("#!/bin/sh\nprintf '192.168.73.10 dev br-lan src 192.168.73.1\\n'\n", encoding="utf-8")
            (mbin / "ip").chmod(0o755)
            for tool in ("ubus", "jsonfilter"):
                (mbin / tool).write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
                (mbin / tool).chmod(0o755)

            # Live iwinfo returns Channel 149 (even though UCI is 'auto') and 6G Channel 37
            (mbin / "iwinfo").write_text(
                "#!/bin/sh\n"
                'case "$1:$2" in\n'
                '  radio0:info) printf "Mode: Master  Channel: 1 (2.412 GHz)  HT Mode: HE20\\n" ;;\n'
                '  radio1:info) printf "Mode: Master  Channel: ${LIVE_CH5:-149} (5.745 GHz)  HT Mode: ${LIVE_HT5:-HE80}\\n" ;;\n'
                '  radio2:info) printf "Mode: Master  Channel: 37 (6.135 GHz)  HT Mode: EHT320\\n" ;;\n'
                '  *) exit 1 ;;\n'
                "esac\n",
                encoding="utf-8",
            )
            (mbin / "iwinfo").chmod(0o755)

            cluster_hex = "a" * 64
            (mbin / "uci").write_text(
                "#!/bin/sh\n"
                '[ "$1" = "-q" ] && shift\n'
                'case "$1:$2" in\n'
                "  show:network) printf 'network.lan=interface\\nnetwork.lan.device=br-lan\\n' ;;\n"
                "  show:wireless)\n"
                "    printf 'wireless.radio0=wifi-device\\nwireless.radio1=wifi-device\\nwireless.radio2=wifi-device\\n'\n"
                "    printf 'wireless.default_radio0=wifi-iface\\nwireless.default_radio1=wifi-iface\\nwireless.default_radio2=wifi-iface\\nwireless.extra_mesh_r1=wifi-iface\\n' ;;\n"
                "  get:network.lan.ipaddr) echo 192.168.73.1 ;;\n"
                "  get:network.lan.netmask) echo 255.255.255.0 ;;\n"
                "  get:wireless.radio0.band) echo 2g ;;\n"
                "  get:wireless.radio1.band) echo 5g ;;\n"
                "  get:wireless.radio2.band) echo 6g ;;\n"
                '  get:wireless.radio1.country|get:wireless.radio2.country) echo "${MOCK_CC:-BR}" ;;\n'
                "  get:wireless.radio0.channel|get:wireless.radio1.channel|get:wireless.radio2.channel) echo auto ;;\n"
                "  get:wireless.radio1.htmode) echo HE80 ;;\n"
                "  get:wireless.radio2.htmode) echo EHT320 ;;\n"
                f"  get:equipe_dashboard.mesh.cluster_token) echo {cluster_hex} ;;\n"
                "  get:equipe_dashboard.mesh.mobility_domain) echo a1b2 ;;\n"
                "  get:wireless.default_radio0.device) echo radio0 ;;\n"
                "  get:wireless.default_radio1.device|get:wireless.extra_mesh_r1.device) echo radio1 ;;\n"
                "  get:wireless.default_radio2.device) echo radio2 ;;\n"
                "  get:wireless.extra_mesh_r1.mode) echo mesh ;;\n"
                "  get:wireless.*.mode) echo ap ;;\n"
                "  get:wireless.*.disabled) echo 0 ;;\n"
                "  get:wireless.*.network) echo lan ;;\n"
                "  get:wireless.default_radio2.ssid) echo Ark6G ;;\n"
                "  get:wireless.*.ssid) echo ArkMain ;;\n"
                "  get:wireless.*.key) echo SecretPass123 ;;\n"
                "  get:wireless.default_radio2.encryption) echo sae ;;\n"
                "  get:wireless.*.encryption) echo psk2 ;;\n"
                "  *) exit 1 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            (mbin / "uci").chmod(0o755)

            env = os.environ.copy()
            env["PATH"] = f"{mbin}:{env.get('PATH', '')}"
            env["REMOTE_ADDR"] = "192.168.73.10"
            env["HTTP_HOST"] = "192.168.73.1"
            env["HTTP_AUTHORIZATION"] = "Bearer PairWin180s"
            env["ARK_MESH_PAIR_FILE"] = str(pair_file)

            # A) BR live ch 149 (despite UCI auto) -> cable=36, mesh_lock=149, 6G=69, cluster_token delivered in 180s window
            r_br = subprocess.run(["sh", str(MESH_EXPORT)], env=env, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 200 OK", r_br.stdout)
            b_br = json.loads(re.split(r"\r?\n\r?\n", r_br.stdout, maxsplit=1)[1])
            self.assertEqual(b_br["chan_5g"], "149")
            self.assertEqual(b_br["suggested_cable_chan_5g"], "36")
            self.assertEqual(b_br["suggested_mesh_chan_5g"], "149")
            self.assertTrue(b_br["mesh_active"])
            self.assertTrue(b_br["has_6g"])
            self.assertEqual(b_br["ssid_6g"], "Ark6G")
            self.assertEqual(b_br["chan_6g"], "37")
            self.assertEqual(b_br["htmode_6g"], "EHT320")
            self.assertEqual(b_br["suggested_cable_chan_6g"], "69")
            self.assertEqual(b_br["cluster_token"], cluster_hex)

            # B) EU non-UNII-3 ch 36 HE80 -> 100 (NO 36/48 collision); HE40 -> 44; US 6G -> 101
            env_eu = env.copy()
            env_eu["MOCK_CC"] = "DE"
            env_eu["LIVE_CH5"] = "36"
            env_eu["LIVE_HT5"] = "HE80"
            r_eu = subprocess.run(["sh", str(MESH_EXPORT)], env=env_eu, capture_output=True, text=True, timeout=10)
            b_eu = json.loads(re.split(r"\r?\n\r?\n", r_eu.stdout, maxsplit=1)[1])
            self.assertEqual(b_eu["suggested_cable_chan_5g"], "100")

            env_eu40 = env_eu.copy()
            env_eu40["LIVE_HT5"] = "HE40"
            r_eu40 = subprocess.run(["sh", str(MESH_EXPORT)], env=env_eu40, capture_output=True, text=True, timeout=10)
            b_eu40 = json.loads(re.split(r"\r?\n\r?\n", r_eu40.stdout, maxsplit=1)[1])
            self.assertEqual(b_eu40["suggested_cable_chan_5g"], "44")

            env_us = env.copy()
            env_us["MOCK_CC"] = "US"
            r_us = subprocess.run(["sh", str(MESH_EXPORT)], env=env_us, capture_output=True, text=True, timeout=10)
            b_us = json.loads(re.split(r"\r?\n\r?\n", r_us.stdout, maxsplit=1)[1])
            self.assertEqual(b_us["suggested_cable_chan_6g"], "101")

            # C) Post-180s window: Bearer <cluster_token> accepted for ?action=leases and does NOT re-leak cluster_token on export
            pair_file.write_text("PairWin180s 1\n", encoding="utf-8")
            env_cl = env.copy()
            env_cl["HTTP_AUTHORIZATION"] = f"Bearer {cluster_hex}"
            env_cl["QUERY_STRING"] = "action=leases"
            r_leases = subprocess.run(["sh", str(MESH_EXPORT)], env=env_cl, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 200 OK", r_leases.stdout)

            env_cl2 = env.copy()
            env_cl2["HTTP_AUTHORIZATION"] = f"Bearer {cluster_hex}"
            r_cl_exp = subprocess.run(["sh", str(MESH_EXPORT)], env=env_cl2, capture_output=True, text=True, timeout=10)
            b_cl = json.loads(re.split(r"\r?\n\r?\n", r_cl_exp.stdout, maxsplit=1)[1])
            self.assertEqual(b_cl["cluster_token"], "", "cluster_token must only be delivered during 180s pair window")

        # D) devices.sh satellite_sync_master_leases_if_needed sends Authorization: Bearer <cluster_token>
        self.sb.uci_set("equipe_dashboard.general=general")
        self.sb.uci_set("equipe_dashboard.general.role=secondary")
        self.sb.uci_set("equipe_dashboard.general.master_ip=192.168.73.1")
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.cluster_token=ClusterBearerToken99887766")
        hdr_log = self.root / "state" / "uclient_hdr.log"
        self._write_mock_bin(
            "uclient-fetch",
            f'printf "%s\\n" "$*" > "{hdr_log}"\n'
            'out=""\n'
            'while [ "$#" -gt 0 ]; do\n'
            '  if [ "$1" = "-O" ]; then out="$2"; shift 2; continue; fi\n'
            '  shift\n'
            'done\n'
            '[ -n "$out" ] && printf "1790000000 aa:bb:cc:dd:ee:ff 192.168.73.50 Pixel9 *\\n" > "$out"\n'
            "exit 0\n",
        )
        r_sync = self.sb.run_control("wifi-mesh-satellite-sync-leases")
        self.assertEqual(r_sync.returncode, 0, r_sync.stderr)
        self.assertIn("Authorization: Bearer ClusterBearerToken99887766", hdr_log.read_text(encoding="utf-8"))
        self.assertIn("aa:bb:cc:dd:ee:ff", (self.root / "tmp" / "dhcp.leases").read_text(encoding="utf-8"))

    # ------------------------------------------------------------------
    # 4. 3 Roaming Profiles + !ark_hostapd_has_wnm + symmetric 11r + rekey
    # ------------------------------------------------------------------
    def test_07_roaming_3_profiles_wnm_guard_and_symmetric_11r(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.iot_2g=wifi-iface")
        self.sb.uci_set("wireless.iot_2g.device=radio0")
        self.sb.uci_set("wireless.iot_2g.network=lan")
        self.sb.uci_set("wireless.iot_2g.mode=ap")
        self.sb.uci_set("wireless.iot_2g.ssid=CASA_ARK")
        self.sb.uci_set("wireless.iot_2g.encryption=psk2")
        self.sb.uci_set("wireless.iot_2g.isolate=1")
        self.sb.uci_set("wireless.iot_5g=wifi-iface")
        self.sb.uci_set("wireless.iot_5g.device=radio1")
        self.sb.uci_set("wireless.iot_5g.network=lan")
        self.sb.uci_set("wireless.iot_5g.mode=ap")
        self.sb.uci_set("wireless.iot_5g.ssid=CASA_ARK")
        self.sb.uci_set("wireless.iot_5g.encryption=psk2")
        self.sb.uci_set("wireless.iot_5g.isolate=0")
        self.sb.uci_set("wireless.mob_2g=wifi-iface")
        self.sb.uci_set("wireless.mob_2g.device=radio0")
        self.sb.uci_set("wireless.mob_2g.network=lan")
        self.sb.uci_set("wireless.mob_2g.mode=ap")
        self.sb.uci_set("wireless.mob_2g.ssid=Casa_Ark_6G")
        self.sb.uci_set("wireless.mob_2g.encryption=psk2")
        self.sb.uci_set("wireless.mob_2g.isolate=0")
        self.sb.uci_set("wireless.mob_5g=wifi-iface")
        self.sb.uci_set("wireless.mob_5g.device=radio1")
        self.sb.uci_set("wireless.mob_5g.network=lan")
        self.sb.uci_set("wireless.mob_5g.mode=ap")
        self.sb.uci_set("wireless.mob_5g.ssid=Casa_Ark_6G")
        self.sb.uci_set("wireless.mob_5g.encryption=psk2")
        self.sb.uci_set("wireless.mob_5g.isolate=0")
        self.sb.uci_set("wireless.sae_5g=wifi-iface")
        self.sb.uci_set("wireless.sae_5g.device=radio1")
        self.sb.uci_set("wireless.sae_5g.network=lan")
        self.sb.uci_set("wireless.sae_5g.mode=ap")
        self.sb.uci_set("wireless.sae_5g.ssid=ArkWPA3")
        self.sb.uci_set("wireless.sae_5g.encryption=sae-mixed")

        # Profile matrix check
        r_prof = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'for p in conservative residential dense; do\n'
            '  printf "%s:%s:%s:%s:%s:%s:%s:%s\\n" "$p" '
            '"$(ark_usteer_expected_param roam_scan_snr 0 $p)" '
            '"$(ark_usteer_expected_param roam_trigger_snr 0 $p)" '
            '"$(ark_usteer_expected_param signal_diff_threshold 0 $p)" '
            '"$(ark_usteer_expected_param steer_reject_timeout 0 $p)" '
            '"$(ark_usteer_expected_param roam_trigger_interval 0 $p)" '
            '"$(ark_usteer_expected_param band_steering_interval 0 $p)" '
            '"$(ark_roaming_iface_wants_11r mob_2g $p)"\n'
            'done\n'
            'printf "11r=%s|%s|%s|%s|%s|rekey=%s|%s|%s|br=%s\\n" '
            '"$(ark_roaming_iface_wants_11r iot_2g residential)" '
            '"$(ark_roaming_iface_wants_11r iot_5g residential)" '
            '"$(ark_roaming_iface_wants_11r mob_2g residential)" '
            '"$(ark_roaming_iface_wants_11r mob_5g residential)" '
            '"$(ark_roaming_iface_wants_11r sae_5g residential)" '
            '"$(ark_roaming_target_rekey iot_2g residential)" '
            '"$(ark_roaming_target_rekey mob_2g residential)" '
            '"$(ark_roaming_target_rekey mob_5g residential)" '
            '"$(ark_roaming_expected_beacon_report)"\n'
        )
        self.assertEqual(r_prof.returncode, 0, r_prof.stderr)
        self.assertIn("conservative:0:0:10:300000:60000:0:0", r_prof.stdout)
        self.assertIn("residential:0:0:10:300000:60000:120000:1", r_prof.stdout)
        self.assertIn("dense:0:0:8:180000:45000:90000:1", r_prof.stdout)
        self.assertIn("11r=0|0|1|1|0|rekey=0|86400|86400|br=0", r_prof.stdout)

        # !ark_hostapd_has_wnm (wpad-basic-mbedtls) omits bss_transition and keeps roam_scan/trigger=0/0
        self._set_wpad_basic()
        r_roam = self.sb.run_control("wifi-roaming-toggle", "1")
        self.assertEqual(r_roam.returncode, 0, r_roam.stderr)
        self.assertIsNone(self.sb.uci_get("wireless.mob_5g.bss_transition"))
        self.assertEqual(self.sb.uci_get("wireless.mob_2g.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.mob_5g.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.mob_2g.reassociation_deadline"), "20000")
        self.assertIsNone(self.sb.uci_get("wireless.iot_2g.ieee80211r"))
        self.assertIsNone(self.sb.uci_get("wireless.iot_5g.ieee80211r"))
        self.assertIsNone(self.sb.uci_get("wireless.sae_5g.ieee80211r"))
        self.assertEqual(self.sb.uci_get("wireless.iot_2g.wpa_group_rekey"), "0")
        self.assertEqual(self.sb.uci_get("wireless.mob_5g.wpa_group_rekey"), "86400")

    # ------------------------------------------------------------------
    # 5. All 4 False-OK fixes in doctor.sh
    # ------------------------------------------------------------------
    def test_08_doctor_four_false_ok_fixes(self):
        self._install_mock_usteer(enabled=True)
        self._set_wpad_basic()
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("equipe_dashboard.main.wifi_user_disabled=1")
        self.sb.uci_set("equipe_dashboard.roaming=roaming")
        self.sb.uci_set("equipe_dashboard.roaming.profile=dense")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.usteer_enabled=1")

        # Legacy AP dhcp.lan residues + residual /tmp/dhcp.leases
        self.sb.uci_set("dhcp.lan.ignore=1")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")
        self.sb.uci_set("dhcp.lan.dhcpv4=server")
        self.sb.run_sh("uci -q add_list dhcp.lan.dhcp_option='6,192.168.30.1'; uci -q add_list dhcp.lan.dns='fd01::1'; uci commit dhcp")
        (self.root / "tmp" / "dhcp.leases").write_text("1790000000 11:22:33:44:55:66 192.168.30.50 OldHost *\n", encoding="utf-8")

        # Active radios (despite stale wifi_user_disabled=1), rekey=0 on modern 5G + rekey=300 on isolated 2.4G
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write(
                "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n\toption disabled '0'\n\toption legacy_rates '0'\n\toption he_twt_required '0'\n"
                "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption disabled '0'\n\toption he_twt_required '0'\n"
                "config wifi-iface 'iot_2g'\n\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'CASA_ARK'\n\toption encryption 'psk2'\n\toption isolate '1'\n\toption disabled '0'\n\toption wpa_group_rekey '300'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '120'\n\toption multicast_to_unicast '0'\n\toption dtim_period '1'\n"
                "config wifi-iface 'mob_5g'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'Casa_Ark_6G'\n\toption encryption 'psk2'\n\toption isolate '0'\n\toption disabled '0'\n\toption wpa_group_rekey '0'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '60'\n\toption multicast_to_unicast '1'\n"
            )
        with open(os.path.join(self.sb.etc_config, "usteer"), "w", encoding="utf-8") as f:
            f.write("config usteer\n\toption local_mode '0'\n\toption roam_scan_snr '-68'\n")

        # Read-only audit:
        doc1 = json.loads(self.sb.run_control("doctor-run").stdout)
        checks1 = {c["name"]: c for c in doc1.get("checks", [])}

        # (a) Blindagem de Radios Wi-Fi must NOT say 'desativados voluntariamente' when radios are active
        self.assertNotIn("desativados voluntariamente", checks1["Blindagem de Radios Wi-Fi"]["message"].lower())
        self.assertIn("operacionais", checks1["Blindagem de Radios Wi-Fi"]["message"].lower())

        # (d) Tabela de Clientes must NOT say 'dnsmasq operacional' in AP mode, and must flag legacy dhcp.lan options
        self.assertNotIn("dnsmasq operacional", checks1["Tabela de Clientes"]["message"].lower())
        self.assertEqual(checks1["Tabela de Clientes"]["status"], "WARN")
        self.assertIn("dhcpv6=server", checks1["Tabela de Clientes"]["message"])

        # (c) Estabilidade Wi-Fi Mobile & IoT must flag rekey mismatch
        self.assertEqual(checks1["Estabilidade Wi-Fi Mobile & IoT"]["status"], "WARN")

        # Run doctor-fix:
        doc_fix = json.loads(self.sb.run_control("doctor-fix").stdout)
        checks_fix = {c["name"]: c for c in doc_fix.get("checks", [])}

        # (a) Clears stale wifi_user_disabled=1 -> 0
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.wifi_user_disabled"), "0")

        # (b) Band Steering (usteer): respects dense profile (signal_diff=8, bs=90000), NEVER claims 802.11k/v on wpad-basic
        self.assertEqual(checks_fix["Band Steering (usteer)"]["status"], "FIXED")
        self.assertIn("sem 802.11v — wpad-basic", checks_fix["Band Steering (usteer)"]["message"])
        self.assertNotIn("802.11k/v", checks_fix["Band Steering (usteer)"]["message"])
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].signal_diff_threshold"), "8")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].band_steering_interval"), "90000")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_trigger_snr"), "0")
        self.assertIsNone(self.sb.uci_get("wireless.mob_5g.bss_transition"))

        # (c) Estabilidade Wi-Fi Mobile & IoT: in dense profile -> both get 86400 and message does NOT hardcode rekey=0
        self.assertEqual(self.sb.uci_get("wireless.mob_5g.wpa_group_rekey"), "86400")
        self.assertEqual(self.sb.uci_get("wireless.iot_2g.wpa_group_rekey"), "86400")
        self.assertIn("wpa_group_rekey=86400", checks_fix["Estabilidade Wi-Fi Mobile & IoT"]["message"])
        self.assertNotIn("wpa_group_rekey=0", checks_fix["Estabilidade Wi-Fi Mobile & IoT"]["message"])

        # (d) AP dhcp.lan cleaned + residual /tmp/dhcp.leases deleted
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "disabled")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "disabled")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dhcp_option"))
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dns"))
        self.assertFalse((self.root / "tmp" / "dhcp.leases").exists())

        # Re-run read-only doctor -> all 4 checks are now truthful OK (and dense profile is NOT reverted!)
        doc2 = json.loads(self.sb.run_control("doctor-run").stdout)
        checks2 = {c["name"]: c for c in doc2.get("checks", [])}
        self.assertEqual(checks2["Band Steering (usteer)"]["status"], "OK")
        self.assertIn("sem 802.11v — wpad-basic", checks2["Band Steering (usteer)"]["message"])
        self.assertNotIn("802.11k/v", checks2["Band Steering (usteer)"]["message"])
        self.assertEqual(checks2["Estabilidade Wi-Fi Mobile & IoT"]["status"], "OK")
        self.assertIn("wpa_group_rekey=86400", checks2["Estabilidade Wi-Fi Mobile & IoT"]["message"])
        self.assertNotIn("wpa_group_rekey=0", checks2["Estabilidade Wi-Fi Mobile & IoT"]["message"])
        self.assertEqual(checks2["Tabela de Clientes"]["status"], "OK")
        self.assertNotIn("dnsmasq operacional", checks2["Tabela de Clientes"]["message"].lower())

    # ------------------------------------------------------------------
    # 6. Satellite apply/revert + network_ipv6_mwan AP sanitization & log_size
    # ------------------------------------------------------------------
    def test_09_ap_dhcp_log_size_b7_and_network_mode_parity(self):
        # Simulate 256 MB RAM board + log_size=64 + legacy dhcp_option/dns + EHT160/EHT40
        proc_dir = self.root / "proc"
        proc_dir.mkdir(parents=True, exist_ok=True)
        (proc_dir / "meminfo").write_text("MemTotal:         253952 kB\nMemFree:          120000 kB\n", encoding="utf-8")

        self.sb.uci_set("system.@system[0].log_size=64")
        self.sb.uci_set("dhcp.lan.ignore=0")
        self.sb.uci_set("dhcp.lan.dhcpv4=server")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.run_sh("uci -q add_list dhcp.lan.dhcp_option='6,192.168.30.1'; uci -q add_list dhcp.lan.dns='fd01::1'; uci commit dhcp")
        (self.root / "tmp" / "dhcp.leases").write_text("1790000000 aa:bb:cc:dd:ee:01 192.168.30.10 Old *\n", encoding="utf-8")

        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.wifi_user_disabled=1")
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=EHT40+")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.htmode=EHT160")

        # Seed import json with cluster_token
        (self.root / "tmp" / "ark-mesh-import.json").write_text(
            json.dumps({"ok": True, "cluster_token": "b" * 64, "lan_ssids": []}),
            encoding="utf-8",
        )

        r_app = self.sb.run_control(
            "wifi-mesh-satellite-apply",
            "192.168.73.1", "static", "192.168.73.10", "0", "ark-mesh", "",
            "CasaArk", "SenhaForte123", "CasaArk", "SenhaForte123",
            "a1b2", "255.255.255.0", "192.168.73.1",
            "149", "11", "balanced",
            "psk2", "psk2", "1", "1", "0",
        )
        self.assertEqual(r_app.returncode, 0, r_app.stderr)

        # B7: EHT160 -> EHT80 (NOT HE80!) and EHT40+ -> EHT20
        self.assertEqual(self.sb.uci_get("wireless.radio1.htmode"), "EHT80")
        self.assertEqual(self.sb.uci_get("wireless.radio0.htmode"), "EHT20")
        # AP hygiene: wifi_user_disabled=0, dhcp.lan sanitized, /tmp/dhcp.leases deleted, log_size=512, cluster_token 0600
        self.assertEqual(self.sb.uci_get("equipe_dashboard.main.wifi_user_disabled"), "0")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "disabled")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "disabled")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dhcp_option"))
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dns"))
        self.assertFalse((self.root / "tmp" / "dhcp.leases").exists())
        self.assertEqual(self.sb.uci_get("system.@system[0].log_size"), "512")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.cluster_token"), "b" * 64)
        self.assertEqual(stat.S_IMODE((Path(self.sb.etc_config) / "equipe_dashboard").stat().st_mode), 0o600)

        # Revert restores dhcp_option, dns, dhcpv4/v6, and log_size=64 cleanly
        r_rev = self.sb.run_control("wifi-mesh-satellite-revert")
        self.assertEqual(r_rev.returncode, 0, r_rev.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcp_option"), "6,192.168.30.1")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dns"), "fd01::1")
        self.assertEqual(self.sb.uci_get("system.@system[0].log_size"), "64")

        # Parity in network_ipv6_mwan.sh (system-network-mode-set ap -> router)
        (self.root / "tmp" / "dhcp.leases").write_text("1790000000 aa:bb:cc:dd:ee:02 192.168.30.11 Old2 *\n", encoding="utf-8")
        r_ap = self.sb.run_control("system-network-mode-set", "ap", "static", "192.168.73.11", "255.255.255.0", "192.168.73.1", "1.1.1.1")
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "disabled")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "disabled")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dhcp_option"))
        self.assertIsNone(self.sb.uci_get("dhcp.lan.dns"))
        self.assertFalse((self.root / "tmp" / "dhcp.leases").exists())

        r_rtr = self.sb.run_control("system-network-mode-set", "router", "1")
        self.assertEqual(r_rtr.returncode, 0, r_rtr.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcp_option"), "6,192.168.30.1")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dns"), "fd01::1")

        # Regression (WR3000 30.1/73.254): router mode without pre_bridge or with poisoned
        # saved_dhcp_dhcpv4='disabled' must re-enable dhcpv4 when ignore=0 and ipv6.mode != ipv6_only
        self.sb.run_sh(
            "uci -q delete equipe_dashboard.pre_bridge; "
            "uci set dhcp.lan.ignore='1'; uci set dhcp.lan.dhcpv4='disabled'; "
            "uci set equipe_dashboard.ipv6=settings; uci set equipe_dashboard.ipv6.mode='dual_stack'; "
            "uci commit equipe_dashboard; uci commit dhcp"
        )
        r_rtr2 = self.sb.run_control("system-network-mode-set", "router", "1")
        self.assertEqual(r_rtr2.returncode, 0, r_rtr2.stderr)
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ignore"))
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv4"), "server")

    # ------------------------------------------------------------------
    # 7. GTK Rekey 0 never triggers false positive; 600 / empty / >0 on isolated 2.4G warn + fix + i18n
    # ------------------------------------------------------------------
    def test_10_gtk_rekey_zero_no_false_positive_and_active_rekey_warn_and_i18n(self):
        self.sb.uci_set("equipe_dashboard.roaming=roaming")
        self.sb.uci_set("equipe_dashboard.roaming.profile=residential")

        # (a) Production 73.1 topology: 2.4G isolate=1 rekey=0 + 5G isolate=0 legacy rekey=0 + extra 5G rekey=86400 -> OK (no false WARN!)
        wifi_path = os.path.join(self.sb.etc_config, "wireless")
        with open(wifi_path, "w", encoding="utf-8") as f:
            f.write(
                "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n\toption disabled '0'\n\toption legacy_rates '0'\n\toption he_twt_required '0'\n"
                "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption disabled '0'\n\toption he_twt_required '0'\n"
                "config wifi-iface 'default_radio0'\n\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'CASA_ARK'\n\toption encryption 'psk2'\n\toption isolate '1'\n\toption disabled '0'\n\toption wpa_group_rekey '0'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n\toption multicast_to_unicast '0'\n\toption dtim_period '1'\n"
                "config wifi-iface 'default_radio1'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'CASA_ARK'\n\toption encryption 'psk2'\n\toption isolate '0'\n\toption disabled '0'\n\toption wpa_group_rekey '0'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n\toption multicast_to_unicast '1'\n"
                "config wifi-iface 'pessoal_radio1'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'Casa_Ark_6G'\n\toption encryption 'psk2'\n\toption isolate '0'\n\toption disabled '0'\n\toption wpa_group_rekey '86400'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n\toption multicast_to_unicast '1'\n"
            )
        doc_ok = json.loads(self.sb.run_control("doctor-run").stdout)
        stab_ok = next(c for c in doc_ok["checks"] if c["name"] == "Estabilidade Wi-Fi Mobile & IoT")
        self.assertEqual(stab_ok["status"], "OK", stab_ok)
        self.assertNotIn("Rotação periódica de chave GTK ativa", stab_ok["message"])

        # Pure 5G with cur_rekey=0 only -> still OK and truthful label (not IoT 2.4G isolado)
        self.sb.run_sh("uci set wireless.default_radio0.disabled='1'; uci set wireless.pessoal_radio1.disabled='1'; uci commit wireless")
        doc_5g0 = json.loads(self.sb.run_control("doctor-run").stdout)
        stab_5g0 = next(c for c in doc_5g0["checks"] if c["name"] == "Estabilidade Wi-Fi Mobile & IoT")
        self.assertEqual(stab_5g0["status"], "OK", stab_5g0)
        self.assertIn("wpa_group_rekey=0 (rotação GTK desligada)", stab_5g0["message"])
        self.assertNotIn("Rotação periódica de chave GTK ativa", stab_5g0["message"])

        # (b) Active periodic GTK rotation: '600' on 5G + unset/empty (600s default) on 5G + '86400' (>0) on isolated 2.4G -> 3 interfaces WARN, fixed by doctor-fix
        self.sb.run_sh(
            "uci set wireless.default_radio0.disabled='0'; "
            "uci set wireless.default_radio0.wpa_group_rekey='86400'; "
            "uci set wireless.default_radio1.wpa_group_rekey='600'; "
            "uci set wireless.pessoal_radio1.disabled='0'; "
            "uci -q delete wireless.pessoal_radio1.wpa_group_rekey; "
            "uci commit wireless"
        )
        doc_active = json.loads(self.sb.run_control("doctor-run").stdout)
        stab_active = next(c for c in doc_active["checks"] if c["name"] == "Estabilidade Wi-Fi Mobile & IoT")
        self.assertEqual(stab_active["status"], "WARN", stab_active)
        self.assertIn("Rotação periódica de chave GTK ativa (3 interface(s))", stab_active["message"])
        fix_active = json.loads(self.sb.run_control("doctor-fix").stdout)
        self.assertEqual(next(c for c in fix_active["checks"] if c["name"] == "Estabilidade Wi-Fi Mobile & IoT")["status"], "FIXED")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.wpa_group_rekey"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.wpa_group_rekey"), "86400")
        self.assertEqual(self.sb.uci_get("wireless.pessoal_radio1.wpa_group_rekey"), "86400")

        # (c) Frontend i18n translates both check name and GTK bullet completely in EN and ES (zero half-translated PT leak)
        fmt_js = (REPO_DIR / "src" / "core" / "formatters.js").read_text(encoding="utf-8")
        node_script = (
            "let dashboardLanguage = 'en'; const EN = {}, ES = {};\n"
            + fmt_js
            + "\nconst msg = 'Configuração vulnerável a quedas no Galaxy S24 e IoT em repouso: • Rotação periódica de chave GTK ativa (1 interface(s)).';\n"
            + "const out = {\n"
            + "  en_name: translateText('Estabilidade Wi-Fi Mobile & IoT'),\n"
            + "  en_msg: translateText(msg),\n"
            + "};\n"
            + "dashboardLanguage = 'es';\n"
            + "out.es_name = translateText('Estabilidade Wi-Fi Mobile & IoT');\n"
            + "out.es_msg = translateText(msg);\n"
            + "console.log(JSON.stringify(out));\n"
        )
        node_res = subprocess.run(["node", "-e", node_script], capture_output=True, text=True, check=True)
        tr = json.loads(node_res.stdout)
        self.assertEqual(tr["en_name"], "Mobile & IoT Wi-Fi Stability")
        self.assertEqual(
            tr["en_msg"],
            "Configuration prone to disconnects on Galaxy S24 and sleeping IoT devices: • Periodic GTK key rotation active (1 interface(s)).",
        )
        self.assertEqual(tr["es_name"], "Estabilidad Wi-Fi Móvil e IoT")
        self.assertEqual(
            tr["es_msg"],
            "Configuración vulnerable a desconexiones en Galaxy S24 e IoT en reposo: • Rotación periódica de clave GTK activa (1 interfaz(ces)).",
        )


if __name__ == "__main__":
    unittest.main()
