#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ARK Router TDD Suite — Roaming Calibration (Solo vs Multi-AP),
Upgrade Migration (99-ark-router-wifi), Doctor Alignment, and
ark-roam-rebind (FDB Zombie Purge + Legacy 2.4 GHz IoT Rebind).
"""
import json
import os
import re
import shutil
import stat
import subprocess
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO_DIR = Path(__file__).resolve().parent.parent
ROAMING_SH = REPO_DIR / "root" / "usr" / "lib" / "ark" / "roaming.sh"
REBIND_UC = REPO_DIR / "root" / "usr" / "lib" / "ark" / "ark-roam-rebind.uc"
REBIND_BIN = REPO_DIR / "root" / "usr" / "sbin" / "ark-roam-rebind"
REBIND_INIT = REPO_DIR / "root" / "etc" / "init.d" / "ark-roam-rebind"
UCI_WIFI = REPO_DIR / "root" / "etc" / "uci-defaults" / "99-ark-router-wifi"
WIFI_JS = REPO_DIR / "src" / "modules" / "wifi.js"


class TestRoamingCalibrationAndRebind(unittest.TestCase):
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

    def _install_mock_usteer(self, enabled=True):
        init_usteer = self.root / "etc" / "init.d" / "usteer"
        init_usteer.parent.mkdir(parents=True, exist_ok=True)
        en_rc = "0" if enabled else "1"
        init_usteer.write_text(
            "#!/bin/sh\n"
            f'if [ "$1" = "enabled" ]; then exit {en_rc}; fi\n'
            'echo "$1" >> "$ARK_ROOT/state/usteer_init.log"\n'
            "exit 0\n",
            encoding="utf-8",
        )
        init_usteer.chmod(0o755)
        sbin_usteer = self.root / "usr" / "sbin" / "usteer"
        sbin_usteer.parent.mkdir(parents=True, exist_ok=True)
        sbin_usteer.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        sbin_usteer.chmod(0o755)

    def _write_standard_dualband_wireless(self, include_single_2g_iot=True, extra_5g_ifaces=False):
        lines = [
            "config wifi-device 'radio0'",
            "\toption type 'mac80211'",
            "\toption band '2g'",
            "\toption channel '1'",
            "\toption txpower '17'",
            "\toption he_twt_required '0'",
            "\toption legacy_rates '0'",
            "\toption disabled '0'",
            "",
            "config wifi-device 'radio1'",
            "\toption type 'mac80211'",
            "\toption band '5g'",
            "\toption channel '36'",
            "\toption txpower '24'",
            "\toption he_twt_required '0'",
            "\toption disabled '0'",
            "",
            "config wifi-iface 'default_radio0'",
            "\toption device 'radio0'",
            "\toption network 'lan'",
            "\toption mode 'ap'",
            "\toption ssid 'Casa_Ark_6G'",
            "\toption encryption 'psk2'",
            "\toption key 'SenhaForte123'",
            "\toption disabled '0'",
            "\toption dtim_period '1'",
            "\toption wpa_group_rekey '0'",
            "\toption disassoc_low_ack '0'",
            "\toption skip_inactivity_poll '0'",
            "\toption max_inactivity '600'",
            "\toption multicast_to_unicast '0'",
            "",
            "config wifi-iface 'default_radio1'",
            "\toption device 'radio1'",
            "\toption network 'lan'",
            "\toption mode 'ap'",
            "\toption ssid 'Casa_Ark_6G'",
            "\toption encryption 'psk2'",
            "\toption key 'SenhaForte123'",
            "\toption disabled '0'",
            "\toption dtim_period '1'",
            "\toption wpa_group_rekey '0'",
            "\toption disassoc_low_ack '0'",
            "\toption skip_inactivity_poll '0'",
            "\toption max_inactivity '600'",
            "\toption multicast_to_unicast '1'",
            "",
            "config wifi-iface 'guest_radio0'",
            "\toption device 'radio0'",
            "\toption network 'guest'",
            "\toption mode 'ap'",
            "\toption ssid 'Visitantes'",
            "\toption encryption 'psk2'",
            "\toption key 'GuestPass123'",
            "\toption disabled '1'",
            "\toption dtim_period '3'",
        ]
        if include_single_2g_iot:
            lines += [
                "",
                "config wifi-iface 'iot_radio0'",
                "\toption device 'radio0'",
                "\toption network 'lan'",
                "\toption mode 'ap'",
                "\toption ssid 'CASA_ARK'",
                "\toption encryption 'psk2'",
                "\toption key 'SenhaCasa123'",
                "\toption isolate '1'",
                "\toption disabled '0'",
                "\toption dtim_period '1'",
                "\toption wpa_group_rekey '0'",
                "\toption disassoc_low_ack '0'",
                "\toption skip_inactivity_poll '0'",
                "\toption max_inactivity '600'",
                "\toption multicast_to_unicast '0'",
            ]
        if extra_5g_ifaces:
            lines += [
                "",
                "config wifi-iface 'wpa3_radio1'",
                "\toption device 'radio1'",
                "\toption network 'lan'",
                "\toption mode 'ap'",
                "\toption ssid 'Ark_WPA3'",
                "\toption encryption 'sae-mixed'",
                "\toption key 'SenhaWPA3123'",
                "\toption disabled '0'",
                "",
                "config wifi-iface 'open_radio1'",
                "\toption device 'radio1'",
                "\toption network 'lan'",
                "\toption mode 'ap'",
                "\toption ssid 'Ark_Open'",
                "\toption encryption 'none'",
                "\toption disabled '0'",
                "",
                "config wifi-iface 'owe_radio1'",
                "\toption device 'radio1'",
                "\toption network 'lan'",
                "\toption mode 'ap'",
                "\toption ssid 'Ark_OWE'",
                "\toption encryption 'owe'",
                "\toption disabled '0'",
            ]
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write("\n".join(lines) + "\n")

    def _seed_legacy_usteer(self, local_mode="1"):
        with open(os.path.join(self.sb.etc_config, "usteer"), "w", encoding="utf-8") as f:
            f.write(
                "config usteer\n"
                "\toption network 'lan'\n"
                f"\toption local_mode '{local_mode}'\n"
                "\toption max_retries '3'\n"
                "\toption kick_threshold '10'\n"
                "\toption roam_scan_snr '-74'\n"
                "\toption roam_trigger_snr '-78'\n"
                "\toption roam_kick_delay '15000'\n"
            )

    # ------------------------------------------------------------------
    # 1. roaming.sh Solo vs Multi-AP UCI calibration & common.sh compat
    # ------------------------------------------------------------------
    def test_01_roaming_sh_solo_vs_multi_ap_usteer_defaults(self):
        self.assertTrue(ROAMING_SH.is_file(), "root/usr/lib/ark/roaming.sh must exist")
        self._install_mock_usteer(enabled=True)
        self._write_standard_dualband_wireless(include_single_2g_iot=True)
        self._seed_legacy_usteer(local_mode="1")

        # A) Solo mode (sourced via ONLY common.sh to verify backward-compat wrapper)
        r_solo = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_usteer_apply_defaults\n'
            'uci commit usteer\n'
            'printf "lm=%s|in5=%s|in2=%s|ssids=%s\\n" '
            '"$(ark_usteer_expected_local_mode)" '
            '"$(ark_roaming_target_max_inactivity 5g)" '
            '"$(ark_roaming_target_max_inactivity 2g)" '
            '"$(ark_usteer_expected_ssids | tr "\\n" ",")"\n'
        )
        self.assertEqual(r_solo.returncode, 0, r_solo.stderr)
        self.assertIn("lm=1|in5=600|in2=600|", r_solo.stdout)
        # AL-ARK-004: Solo excludes single-band 2.4G SSID CASA_ARK
        self.assertIn("Casa_Ark_6G", r_solo.stdout)
        self.assertNotIn("CASA_ARK", r_solo.stdout)

        solo_expected = {
            "local_mode": "1",
            "roam_scan_snr": "0",
            "roam_trigger_snr": "0",
            "signal_diff_threshold": "10",
            "roam_scan_interval": "10000",
            "roam_scan_timeout": "60000",
            "roam_scan_tries": "2",
            "roam_trigger_interval": "60000",
            "roam_kick_delay": "15000",
            "steer_reject_timeout": "300000",
            "local_sta_timeout": "120000",
            "seen_policy_timeout": "30000",
            "band_steering_interval": "120000",
            "band_steering_min_snr": "-58",
            "max_retry_band": "5",
            "load_balancing_threshold": "0",
            "load_kick_enabled": "0",
            "min_snr": "0",
            "min_connect_snr": "0",
            "assoc_steering": "0",
            "probe_steering": "0",
            "link_measurement_interval": "0",
            "max_neighbor_reports": "8",
        }
        for k, v in solo_expected.items():
            self.assertEqual(self.sb.uci_get(f"usteer.@usteer[0].{k}"), v, f"Solo usteer.{k}")
        self.assertIsNone(self.sb.uci_get("usteer.@usteer[0].max_retries"), "Legacy no-op max_retries must be deleted")
        self.assertIsNone(self.sb.uci_get("usteer.@usteer[0].kick_threshold"), "Legacy kick_threshold must be deleted")

        # B) Multi-AP mode (equipe_dashboard.mesh.multi_ap=1)
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.multi_ap=1")
        r_multi = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_usteer_apply_defaults\n'
            'uci commit usteer\n'
            'printf "lm=%s|in5=%s|in6=%s|in2=%s|ssids=%s\\n" '
            '"$(ark_usteer_expected_local_mode)" '
            '"$(ark_roaming_target_max_inactivity 5g)" '
            '"$(ark_roaming_target_max_inactivity 6g)" '
            '"$(ark_roaming_target_max_inactivity 2g)" '
            '"$(ark_usteer_expected_ssids | tr "\\n" ",")"\n'
        )
        self.assertEqual(r_multi.returncode, 0, r_multi.stderr)
        self.assertIn("lm=0|in5=60|in6=60|in2=120|", r_multi.stdout)
        # Multi-AP includes ALL shared LAN SSIDs including 2.4G CASA_ARK (isolate=1)
        self.assertIn("Casa_Ark_6G", r_multi.stdout)
        self.assertIn("CASA_ARK", r_multi.stdout)

        multi_expected = {
            "local_mode": "0",
            "roam_scan_snr": "0",
            "roam_trigger_snr": "0",
            "signal_diff_threshold": "10",
            "roam_scan_interval": "10000",
            "roam_scan_timeout": "60000",
            "roam_scan_tries": "2",
            "roam_trigger_interval": "60000",
            "roam_kick_delay": "15000",
            "steer_reject_timeout": "300000",
            "local_sta_timeout": "60000",
            "seen_policy_timeout": "15000",
            "band_steering_interval": "120000",
            "band_steering_min_snr": "-58",
            "max_retry_band": "5",
            "load_balancing_threshold": "0",
            "load_kick_enabled": "0",
            "min_snr": "0",
            "min_connect_snr": "0",
            "assoc_steering": "0",
            "probe_steering": "0",
            "link_measurement_interval": "0",
            "max_neighbor_reports": "8",
        }
        for k, v in multi_expected.items():
            self.assertEqual(self.sb.uci_get(f"usteer.@usteer[0].{k}"), v, f"Multi-AP usteer.{k}")

    # ------------------------------------------------------------------
    # 2. 802.11r strictly psk* 5G/6G only (excludes sae, owe, none, 2.4G)
    # ------------------------------------------------------------------
    def test_02_roaming_11r_5g_6g_psk_only_excludes_sae_owe_none_and_2g(self):
        self._write_standard_dualband_wireless(include_single_2g_iot=True, extra_5g_ifaces=True)
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.multi_ap=1")

        r = self.sb.run_control("wifi-roaming-toggle", "1")
        self.assertEqual(r.returncode, 0, r.stderr)

        # 2.4G + 5G psk2 (isolate!=1) -> symmetric 802.11r enabled with reassociation_deadline=20000
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "120")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.rrm_beacon_report"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.max_inactivity"), "60")

        # 5G sae-mixed, none, owe -> NEVER enable 802.11r (T-039)
        for sec in ("wpa3_radio1", "open_radio1", "owe_radio1"):
            self.assertNotEqual(
                self.sb.uci_get(f"wireless.{sec}.ieee80211r"),
                "1",
                f"{sec} must NEVER have ieee80211r=1",
            )

        # 2.4G isolate=1 IoT -> NEVER enable 802.11r, max_inactivity=120
        self.assertNotEqual(self.sb.uci_get("wireless.iot_radio0.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.iot_radio0.max_inactivity"), "120")

        # Guest network untouched
        self.assertEqual(self.sb.uci_get("wireless.guest_radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.guest_radio0.dtim_period"), "3")
        self.assertNotEqual(self.sb.uci_get("wireless.guest_radio0.ieee80211r"), "1")

    # ------------------------------------------------------------------
    # 3. 99-ark-router-wifi upgrade migration: idempotency, stale
    #    wifi_user_disabled=1, and L4-P0-08 preservation
    # ------------------------------------------------------------------
    def test_03_upgrade_migrate_via_99_ark_router_wifi_idempotency_and_l4_p0_08(self):
        self._install_mock_usteer(enabled=True)
        self._write_standard_dualband_wireless(include_single_2g_iot=True)
        # Add an explicitly disabled user radio/iface + custom dtim_period=3 to test L4-P0-08
        with open(os.path.join(self.sb.etc_config, "wireless"), "a", encoding="utf-8") as f:
            f.write(
                "\nconfig wifi-device 'radio2'\n"
                "\toption type 'mac80211'\n"
                "\toption band '6g'\n"
                "\toption disabled '1'\n"
                "\nconfig wifi-iface 'disabled_lan_6g'\n"
                "\toption device 'radio2'\n"
                "\toption network 'lan'\n"
                "\toption mode 'ap'\n"
                "\toption ssid 'Disabled6G'\n"
                "\toption encryption 'sae'\n"
                "\toption disabled '1'\n"
                "\toption dtim_period '3'\n"
            )
        self.sb.uci_set("wireless.default_radio0.dtim_period=3")
        self.sb.uci_set("wireless.default_radio1.ieee80211r=1")
        self._seed_legacy_usteer(local_mode="0")

        # Mirror live 73.10 state: defaults_applied=1 AND stale wifi_user_disabled=1, Multi-AP
        self.sb.uci_set("equipe_dashboard.main=dashboard")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("equipe_dashboard.main.wifi_user_disabled=1")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.defaults_applied=1")
        self.sb.uci_set("equipe_dashboard.wifi.usteer_enabled=1")

        # Run 99-ark-router-wifi (upgrade #1)
        r1 = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r1.returncode, 0, r1.stderr)

        # Must run calibration despite defaults_applied=1 and stale wifi_user_disabled=1
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.roam_calib_ver"), "3")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_trigger_snr"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_interval"), "10000")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_kick_delay"), "15000")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].max_retry_band"), "5")
        self.assertIsNone(self.sb.uci_get("usteer.@usteer[0].max_retries"))

        # Active LAN AP ifaces calibrated (symmetric 11r on Casa_Ark_6G 2.4G + 5G; off on CASA_ARK isolate=1)
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.max_inactivity"), "60")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.rrm_beacon_report"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.reassociation_deadline"), "20000")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "120")
        self.assertNotEqual(self.sb.uci_get("wireless.iot_radio0.ieee80211r"), "1")
        self.assertEqual(self.sb.uci_get("wireless.iot_radio0.max_inactivity"), "120")

        # L4-P0-08 preservation: disabled radio/iface, dtim_period=3, channel, txpower, Guest untouched!
        self.assertEqual(self.sb.uci_get("wireless.radio2.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.disabled_lan_6g.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.disabled_lan_6g.dtim_period"), "3")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.dtim_period"), "3")
        self.assertEqual(self.sb.uci_get("wireless.radio0.channel"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio0.txpower"), "17")
        self.assertEqual(self.sb.uci_get("wireless.radio1.channel"), "36")
        self.assertEqual(self.sb.uci_get("wireless.radio1.txpower"), "24")
        self.assertEqual(self.sb.uci_get("wireless.guest_radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.guest_radio0.dtim_period"), "3")

        # Idempotency check (upgrade #2 when roam_calib_ver == 3): custom override must NOT be overwritten
        self.sb.uci_set("usteer.@usteer[0].roam_scan_snr=-65")
        r2 = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "-65", "Migration must be idempotent when roam_calib_ver >= 3")

    # ------------------------------------------------------------------
    # 4. Upgrade migration guards: QSDK skip & usteer.user_disabled=1
    # ------------------------------------------------------------------
    def test_04_upgrade_migrate_respects_qsdk_and_usteer_user_disabled(self):
        # Case A: usteer.user_disabled=1 -> must NOT touch usteer config
        self._install_mock_usteer(enabled=False)
        self._write_standard_dualband_wireless(include_single_2g_iot=False)
        self._seed_legacy_usteer(local_mode="1")
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.multi_ap=1")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.defaults_applied=1")
        self.sb.uci_set("equipe_dashboard.usteer=feature")
        self.sb.uci_set("equipe_dashboard.usteer.user_disabled=1")

        r_optout = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r_optout.returncode, 0, r_optout.stderr)
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "-74", "usteer.user_disabled=1 must skip usteer calibration")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "1")

        # Case B: QCA QSDK -> 99-ark-router-wifi exits early before roaming migration
        sb_q = RouterSandbox()
        try:
            with open(os.path.join(sb_q.etc_config, "wireless"), "w", encoding="utf-8") as f:
                f.write(
                    "config wifi-device 'wifi0'\n"
                    "\toption type 'qcawificfg80211'\n"
                    "\toption hwmode '11beg'\n"
                    "config wifi-iface 'ath0'\n"
                    "\toption device 'wifi0'\n"
                    "\toption network 'lan'\n"
                    "\toption mode 'ap'\n"
                    "\toption ssid 'PredatorT7'\n"
                    "\toption max_inactivity '300'\n"
                )
            sb_q.uci_set("equipe_dashboard.wifi=settings")
            sb_q.uci_set("equipe_dashboard.wifi.defaults_applied=1")
            sb_q.uci_set("equipe_dashboard.mesh=mesh")
            sb_q.uci_set("equipe_dashboard.mesh.multi_ap=1")
            r_q = sb_q.run_sh(f'sh "{UCI_WIFI}"')
            self.assertEqual(r_q.returncode, 0, r_q.stderr)
            self.assertNotEqual(sb_q.uci_get("equipe_dashboard.wifi.roam_calib_ver"), "3")
            self.assertEqual(sb_q.uci_get("wireless.ath0.max_inactivity"), "300")
        finally:
            sb_q.cleanup()

    # ------------------------------------------------------------------
    # 5. Doctor Multi-AP calibration + rogue ark-roaming-syncd + Solo
    # ------------------------------------------------------------------
    def test_05_doctor_multi_ap_calibration_rogue_syncd_and_solo_compat(self):
        self._install_mock_usteer(enabled=True)
        self._write_standard_dualband_wireless(include_single_2g_iot=True)
        self._seed_legacy_usteer(local_mode="0")
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.multi_ap=1")
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.usteer_enabled=1")

        # Seed rogue untracked /usr/sbin/ark-roaming-syncd & init script (live 73.1 blocker)
        rogue_bin = self.root / "usr" / "sbin" / "ark-roaming-syncd"
        rogue_init = self.root / "etc" / "init.d" / "ark-roaming-sync"
        rogue_bin.parent.mkdir(parents=True, exist_ok=True)
        rogue_init.parent.mkdir(parents=True, exist_ok=True)
        rogue_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        rogue_bin.chmod(0o755)
        rogue_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        rogue_init.chmod(0o755)

        doc_run = json.loads(self.sb.run_control("doctor-run").stdout)
        checks = doc_run.get("checks", [])
        usteer_chk = next((c for c in checks if c.get("name") == "Band Steering (usteer)"), None)
        self.assertIsNotNone(usteer_chk, f"Missing Band Steering check: {checks}")
        self.assertEqual(usteer_chk["status"], "WARN", f"Expected WARN for uncalibrated Multi-AP + rogue syncd: {usteer_chk}")
        self.assertTrue(
            any("ark-roaming-sync" in (c.get("message", "") + c.get("name", "")) for c in checks),
            f"Doctor must warn about rogue ark-roaming-syncd: {checks}",
        )

        # doctor-fix calibrates Multi-AP usteer, sets max_inactivity 60/120, and removes rogue syncd
        doc_fix = json.loads(self.sb.run_control("doctor-fix").stdout)
        fix_checks = doc_fix.get("checks", [])
        usteer_fix = next((c for c in fix_checks if c.get("name") == "Band Steering (usteer)"), None)
        self.assertIsNotNone(usteer_fix)
        self.assertEqual(usteer_fix["status"], "FIXED", f"Expected FIXED: {usteer_fix}")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].local_mode"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_snr"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_trigger_snr"), "0")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_scan_interval"), "10000")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].roam_kick_delay"), "15000")
        self.assertEqual(self.sb.uci_get("usteer.@usteer[0].max_retry_band"), "5")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.max_inactivity"), "60")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.max_inactivity"), "120")
        self.assertFalse(rogue_bin.exists(), "doctor-fix must remove rogue /usr/sbin/ark-roaming-syncd")
        self.assertFalse(rogue_init.exists(), "doctor-fix must remove rogue /etc/init.d/ark-roaming-sync")

        # Solo mode doctor-fix: fixes <300 (120 -> 600), preserves 300 without false WARN, calibrates Solo usteer (-74/-78)
        sb_solo = RouterSandbox()
        try:
            for cmd_name, body in [("sleep", "exit 0"), ("wifi", "exit 0")]:
                p = Path(sb_solo.bin_dir) / cmd_name
                p.unlink(missing_ok=True)
                p.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
                p.chmod(0o755)
            init_u = Path(sb_solo.temp_dir) / "etc" / "init.d" / "usteer"
            init_u.parent.mkdir(parents=True, exist_ok=True)
            init_u.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            init_u.chmod(0o755)
            with open(os.path.join(sb_solo.etc_config, "wireless"), "w", encoding="utf-8") as f:
                f.write(
                    "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n"
                    "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n"
                    "config wifi-iface 'default_radio0'\n\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'SoloNet'\n\toption encryption 'psk2'\n\toption max_inactivity '120'\n"
                    "config wifi-iface 'default_radio1'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'SoloNet'\n\toption encryption 'psk2'\n\toption max_inactivity '300'\n"
                )
            with open(os.path.join(sb_solo.etc_config, "usteer"), "w", encoding="utf-8") as f:
                f.write("config usteer\n\toption local_mode '1'\n\toption roam_scan_snr '-60'\n")
            sb_solo.uci_set("equipe_dashboard.wifi=settings")
            sb_solo.uci_set("equipe_dashboard.wifi.usteer_enabled=1")
            r_sf = sb_solo.run_control("doctor-fix")
            self.assertEqual(r_sf.returncode, 0, r_sf.stderr)
            self.assertEqual(sb_solo.uci_get("usteer.@usteer[0].local_mode"), "1")
            self.assertEqual(sb_solo.uci_get("usteer.@usteer[0].roam_scan_snr"), "0")
            self.assertEqual(sb_solo.uci_get("usteer.@usteer[0].roam_trigger_snr"), "0")
            self.assertEqual(sb_solo.uci_get("wireless.default_radio0.max_inactivity"), "600", "Solo <300 (120) must auto-fix to 600")
            self.assertEqual(sb_solo.uci_get("wireless.default_radio1.max_inactivity"), "300", "Solo 300 (wifi-iot-optimize 0) must be preserved without false WARN")
        finally:
            sb_solo.cleanup()

    # ------------------------------------------------------------------
    # 6. CLI wifi-roam-rebind-* handlers + POSIX wrapper fallback + init
    # ------------------------------------------------------------------
    def test_06_cli_wifi_roam_rebind_handlers_and_posix_wrapper_fallback(self):
        self.assertTrue(REBIND_BIN.is_file(), "root/usr/sbin/ark-roam-rebind must exist")
        self.assertTrue(REBIND_INIT.is_file(), "root/etc/init.d/ark-roam-rebind must exist")
        self.assertTrue(os.stat(REBIND_BIN).st_mode & stat.S_IXUSR, "ark-roam-rebind must be 0755")
        self.assertTrue(os.stat(REBIND_INIT).st_mode & stat.S_IXUSR, "init.d/ark-roam-rebind must be 0755")

        for sh_file in (REBIND_BIN, REBIND_INIT, ROAMING_SH):
            rc = subprocess.run(["sh", "-n", str(sh_file)], capture_output=True, text=True)
            self.assertEqual(rc.returncode, 0, f"sh -n failed for {sh_file}: {rc.stderr}")

        init_src = REBIND_INIT.read_text(encoding="utf-8")
        self.assertIn("USE_PROCD=1", init_src)
        self.assertIn("START=96", init_src)
        self.assertIn("STOP=10", init_src)
        self.assertIn("respawn", init_src)

        # POSIX wrapper graceful fallback when ucode is absent (OpenWrt <= 22.03)
        env = os.environ.copy()
        env["ARK_REBIND_NO_UCODE"] = "1"
        r_st = subprocess.run(
            ["/bin/sh", str(REBIND_BIN), "status"],
            capture_output=True, text=True, env=env, timeout=10,
        )
        self.assertEqual(r_st.returncode, 0, r_st.stderr)
        st_data = json.loads(r_st.stdout)
        self.assertIs(st_data.get("supported"), False)
        self.assertIs(st_data.get("running"), False)
        self.assertEqual(st_data.get("reason"), "ucode_unavailable")

        r_dm = subprocess.run(
            ["/bin/sh", str(REBIND_BIN), "daemon"],
            capture_output=True, text=True, env=env, timeout=10,
        )
        self.assertEqual(r_dm.returncode, 0, "daemon must exit 0 gracefully without ucode (never crash-loop)")

        # CLI handlers via equipe-dashboard-control
        self._write_standard_dualband_wireless()
        r_cli_st = self.sb.run_control("wifi-roam-rebind-status")
        self.assertEqual(r_cli_st.returncode, 0, r_cli_st.stderr)
        cli_st = json.loads(r_cli_st.stdout)
        self.assertIsInstance(cli_st, dict)

        r_off = self.sb.run_control("wifi-roam-rebind-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.iot_rebind_enabled"), "0")

        r_on = self.sb.run_control("wifi-roam-rebind-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.iot_rebind_enabled"), "1")

        r_trig = self.sb.run_control("wifi-roam-rebind-trigger")
        self.assertEqual(r_trig.returncode, 0, r_trig.stderr)
        self.assertIsInstance(json.loads(r_trig.stdout), dict)

        r_rst = self.sb.run_control("wifi-roam-rebind-reset")
        self.assertEqual(r_rst.returncode, 0, r_rst.stderr)
        self.assertIsInstance(json.loads(r_rst.stdout), dict)

    # ------------------------------------------------------------------
    # 7. ark-roam-rebind.uc state-machine verification (executes REAL
    #    ark-roam-rebind.uc via native ucode if present AND via Node
    #    ucode-runtime adapter so 100% of state-machine logic executes
    #    deterministically on macOS/Linux without copy-paste mocks)
    # ------------------------------------------------------------------
    def test_07_ark_roam_rebind_uc_state_machine_full_matrix(self):
        self.assertTrue(REBIND_UC.is_file(), "root/usr/lib/ark/ark-roam-rebind.uc must exist")
        self.assertTrue(os.stat(REBIND_UC).st_mode & stat.S_IXUSR, "ark-roam-rebind.uc must be 0755")

        # Native ucode syntax & selftest when available on host (Linux/OpenWrt)
        ucode_bin = shutil.which("ucode")
        if ucode_bin:
            rc = subprocess.run([ucode_bin, "-c", str(REBIND_UC)], capture_output=True, text=True, timeout=10)
            self.assertEqual(rc.returncode, 0, f"ucode -c failed: {rc.stderr}")
            st = subprocess.run([ucode_bin, str(REBIND_UC), "selftest"], capture_output=True, text=True, timeout=10)
            self.assertEqual(st.returncode, 0, f"ucode selftest failed: {st.stdout} {st.stderr}")
            st_j = json.loads(st.stdout)
            self.assertTrue(st_j.get("ok"), st_j)

        # Deterministic real-source execution of ark-roam-rebind.uc across full state-machine matrix
        node_runner = r"""
const assert = require('node:assert/strict');
const nodeFs = require('node:fs');
const nodeOs = require('node:os');
const nodePath = require('node:path');
const vm = require('node:vm');

const UC_PATH = process.argv[1];
const RAW_SRC = nodeFs.readFileSync(UC_PATH, 'utf8');

function transpilePosixRegexLiteral(rxLiteral) {
    const lastSlash = rxLiteral.lastIndexOf('/');
    const body = rxLiteral.slice(1, lastSlash);
    const flags = rxLiteral.slice(lastSlash + 1);
    if (/\(\?/.test(body)) throw new SyntaxError('musl POSIX ERE forbids (?...) in ucode regex: ' + rxLiteral);
    if (/\\x00/.test(body)) throw new SyntaxError('ucode POSIX ERE forbids \\x00 in regex: ' + rxLiteral);
    const posixMap = {
        '[:space:]': '\\x20\\t\\n\\v\\f\\r', '[:digit:]': '0-9', '[:xdigit:]': '0-9A-Fa-f',
        '[:alpha:]': 'A-Za-z', '[:alnum:]': 'A-Za-z0-9', '[:upper:]': 'A-Z',
        '[:lower:]': 'a-z', '[:cntrl:]': '\\x00-\\x1f\\x7f'
    };
    let out = '', i = 0, n = body.length;
    while (i < n) {
        if (body[i] === '\\') { out += body.slice(i, i + 2); i += 2; continue; }
        if (body[i] === '[') {
            out += '['; i++;
            if (i < n && body[i] === '^') { out += '^'; i++; }
            if (i < n && body[i] === ']') { out += '\\]'; i++; }
            while (i < n && body[i] !== ']') {
                if (body.startsWith('[:', i)) {
                    const end = body.indexOf(':]', i + 2);
                    if (end !== -1) {
                        const cls = body.slice(i, end + 2);
                        if (!posixMap[cls]) throw new SyntaxError('Unsupported POSIX class ' + cls + ' in ' + rxLiteral);
                        out += posixMap[cls]; i = end + 2; continue;
                    }
                }
                if (body[i] === '\\') {
                    if (body[i + 1] !== '/') throw new SyntaxError('musl POSIX ERE treats \\ escapes literally inside [...]: ' + rxLiteral);
                    out += '\\/'; i += 2; continue;
                }
                out += body[i++];
            }
            if (i < n && body[i] === ']') { out += ']'; i++; }
            continue;
        }
        out += body[i++];
    }
    return '/' + out + '/' + flags;
}

function transpileUcode(src) {
    let code = src.replace(/^#!.*\n/, '');
    let out = '', i = 0, n = code.length, prevTok = 'START';
    while (i < n) {
        const ch = code[i];
        if (ch === ' ' || ch === '\t' || ch === '\r' || ch === '\n') { out += code[i++]; continue; }
        if (code.startsWith('//', i)) { while (i < n && code[i] !== '\n') out += code[i++]; continue; }
        if (code.startsWith('/*', i)) {
            out += '/*'; i += 2;
            while (i < n && !code.startsWith('*/', i)) out += code[i++];
            if (i < n) { out += '*/'; i += 2; }
            continue;
        }
        if (ch === '"' || ch === "'") {
            const q = ch; out += code[i++];
            while (i < n) {
                const c = code[i++]; out += c;
                if (c === '\\' && i < n) out += code[i++];
                else if (c === q) break;
            }
            prevTok = 'VAL'; continue;
        }
        if (ch === '/' && (prevTok === 'START' || prevTok === 'OP' || prevTok === 'KW')) {
            const start = i; i++; let inCls = false;
            while (i < n) {
                const rc = code[i];
                if (rc === '\\') { i += 2; continue; }
                if (rc === '[' && !inCls) {
                    inCls = true; i++;
                    if (i < n && code[i] === '^') i++;
                    if (i < n && code[i] === ']') i++;
                    continue;
                }
                if (inCls && code.startsWith('[:', i)) {
                    const endCc = code.indexOf(':]', i + 2);
                    if (endCc !== -1) { i = endCc + 2; continue; }
                }
                if (rc === ']' && inCls) { inCls = false; i++; continue; }
                if (rc === '/' && !inCls) { i++; while (i < n && /[A-Za-z]/.test(code[i])) i++; break; }
                i++;
            }
            out += transpilePosixRegexLiteral(code.slice(start, i));
            prevTok = 'VAL'; continue;
        }
        if (code.startsWith('for', i) && (i === 0 || !/[A-Za-z0-9_$]/.test(code[i - 1]))) {
            const slice = code.slice(i);
            const m = slice.match(/^for\s*\(\s*let\s+([A-Za-z_]\w*)(?:\s*,\s*([A-Za-z_]\w*))?\s+in\s+/);
            if (m) {
                let j = i + m[0].length, depth = 1;
                while (j < n && depth > 0) {
                    const c = code[j];
                    if (c === '(') depth++;
                    else if (c === ')') depth--;
                    if (depth > 0) j++;
                }
                const expr = transpileUcode(code.slice(i + m[0].length, j));
                out += m[2]
                    ? `for (let [${m[1]}, ${m[2]}] of __uc_kv(${expr}))`
                    : `for (let ${m[1]} of __uc_iter(${expr}))`;
                i = j + 1; prevTok = 'OP'; continue;
            }
        }
        if (/[A-Za-z_$]/.test(ch)) {
            const j = i;
            while (i < n && /[A-Za-z0-9_$]/.test(code[i])) out += code[i++];
            const ident = code.slice(j, i);
            prevTok = ['return', 'case', 'throw', 'in', 'delete', 'typeof', 'else'].includes(ident) ? 'KW' : 'VAL';
            continue;
        }
        if (/[0-9]/.test(ch)) {
            while (i < n && /[A-Za-z0-9_.]/.test(code[i])) out += code[i++];
            prevTok = 'VAL'; continue;
        }
        out += code[i++];
        prevTok = (ch === ')' || ch === ']') ? 'VAL' : 'OP';
    }
    return out;
}

const JS_SRC = transpileUcode(RAW_SRC);

function formatSprintf(fmt, args) {
    let idx = 0;
    return String(fmt).replace(/%(0?\d*)([Jdsx])/g, (_, pad, spec) => {
        const v = args[idx++];
        if (spec === 'J') return JSON.stringify(v);
        if (spec === 'd') return String(Math.trunc(Number(v) || 0));
        if (spec === 'x') {
            let h = (Math.trunc(Number(v) || 0) >>> 0).toString(16);
            if (pad && pad.startsWith('0')) h = h.padStart(parseInt(pad, 10), '0');
            return h;
        }
        return String(v ?? '');
    });
}

function runUc(argv, envMap) {
    class UcExit { constructor(code) { this.code = code; } }
    let stdout = '';
    const env = Object.assign({}, envMap || {});

    const ucFs = {
        readfile(p) { try { return nodeFs.readFileSync(p, 'utf8'); } catch (e) { return null; } },
        stat(p) { try { const st = nodeFs.statSync(p); return { type: st.isDirectory() ? 'directory' : 'file', size: st.size }; } catch (e) { return null; } },
        lstat(p) { try { const st = nodeFs.lstatSync(p); return { type: st.isSymbolicLink() ? 'link' : (st.isDirectory() ? 'directory' : 'file') }; } catch (e) { return null; } },
        readlink(p) { try { return nodeFs.readlinkSync(p); } catch (e) { return null; } },
        mkdir(p, m) { try { nodeFs.mkdirSync(p, { mode: m || 0o700 }); return true; } catch (e) { return false; } },
        unlink(p) { try { nodeFs.unlinkSync(p); return true; } catch (e) { return false; } },
        rmdir(p) { try { nodeFs.rmdirSync(p); return true; } catch (e) { return false; } },
        lsdir(p) { try { return nodeFs.readdirSync(p); } catch (e) { return null; } },
        rename(a, b) { try { nodeFs.renameSync(a, b); return true; } catch (e) { return false; } },
        open(p, mode, perm) {
            let buf = '';
            return {
                write(t) { buf += String(t); },
                close() { nodeFs.writeFileSync(p, buf, { mode: perm || 0o600 }); }
            };
        },
        popen() { return null; }
    };

    const ctx = {
        ARGV: argv,
        require(m) {
            if (m === 'fs') return ucFs;
            throw new Error('module unavailable: ' + m);
        },
        getenv(k) { return env[k] !== undefined ? env[k] : null; },
        replace(s, pat, rep) { return String(s ?? '').replace(pat, rep); },
        int(v) { const n = parseInt(v, 10); return Number.isNaN(n) ? 0 : n; },
        split(s, sep) { return String(s ?? '').split(sep); },
        type(v) {
            if (v === null || v === undefined) return null;
            if (Array.isArray(v)) return 'array';
            if (typeof v === 'number') return Number.isInteger(v) ? 'int' : 'double';
            if (typeof v === 'boolean') return 'bool';
            if (typeof v === 'string') return 'string';
            if (typeof v === 'object') return 'object';
            return typeof v;
        },
        match(s, rx) { return String(s ?? '').match(rx); },
        trim(s) { return String(s ?? '').trim(); },
        lc(s) { return String(s ?? '').toLowerCase(); },
        substr(s, a, b) { return b === undefined ? String(s ?? '').slice(a) : String(s ?? '').slice(a, a + b); },
        index(s, sub) { return String(s ?? '').indexOf(sub); },
        time() { return Math.floor(Date.now() / 1000); },
        push(arr, v) { arr.push(v); return arr.length; },
        length(v) { return v == null ? 0 : (Array.isArray(v) || typeof v === 'string' ? v.length : Object.keys(v).length); },
        keys(o) { return o && typeof o === 'object' ? Object.keys(o) : []; },
        sort(a) { return [...a].sort(); },
        slice(a, n) { return a.slice(n); },
        filter(a, fn) { return a.filter(fn); },
        ord(s, i) { return String(s).charCodeAt(i || 0); },
        hex(s) { return parseInt(String(s), 16) || 0; },
        sprintf(fmt, ...args) { return formatSprintf(fmt, args); },
        printf(fmt, ...args) { stdout += formatSprintf(fmt, args); },
        json(s) { return JSON.parse(s); },
        warn() {},
        exit(code) { throw new UcExit(code); },
        __uc_kv(o) {
            if (!o || typeof o !== 'object') return [];
            if (Array.isArray(o)) return o.map((v, i) => [i, v]);
            return Object.entries(o);
        },
        __uc_iter(v) {
            if (!v) return [];
            if (Array.isArray(v)) return v;
            if (typeof v === 'object') return Object.keys(v);
            return [];
        }
    };

    let code = 0;
    try {
        vm.runInNewContext(JS_SRC, ctx, { filename: 'ark-roam-rebind.uc' });
    } catch (e) {
        if (e instanceof UcExit) code = e.code;
        else throw e;
    }
    return { code, stdout };
}

const tmpRoot = nodeFs.mkdtempSync(nodePath.join(nodeOs.tmpdir(), 'ark-rebind-uc-'));
function runScenario(name, ticks, existingStateDir) {
    const sdir = existingStateDir || nodePath.join(tmpRoot, name);
    nodeFs.mkdirSync(sdir, { recursive: true });
    const mockPath = nodePath.join(sdir, 'mock.json');
    nodeFs.writeFileSync(mockPath, JSON.stringify({ ticks }));
    const r = runUc(['tick'], { ARK_REBIND_STATE_DIR: sdir, ARK_REBIND_MOCK_JSON: mockPath });
    assert.equal(r.code, 0, `${name} exited ${r.code}: ${r.stdout}`);
    return { res: JSON.parse(r.stdout), stateDir: sdir };
}

const SYS = { 'phy1-ap0': { master: 'br-lan', ifindex: 12 }, 'phy0-ap0': { master: 'br-lan', ifindex: 11 }, 'lan3': { master: 'br-lan', ifindex: 5 } };
const LI = { 'hostapd.phy0-ap0': { ssid: 'CASA_ARK', freq: 2412 }, 'hostapd.phy1-ap0': { ssid: 'Casa_5G', freq: 5180 } };
const RH = { '192.168.73.1': { id: -1394428793 } };
const RI = {
    '192.168.73.1#hostapd.phy0-ap0': { ssid: 'CASA_ARK', freq: 2462, bssid: 'aa:bb:cc:dd:ee:01', max_assoc: 0, n_assoc: 1 },
    '192.168.73.1#hostapd.phy1-ap0': { ssid: 'Casa_5G', freq: 5220, bssid: 'aa:bb:cc:dd:ee:02', max_assoc: 0, n_assoc: 1 }
};

function mkTick(t, overrides = {}) {
    return Object.assign({
        now: t,
        uptime: 500,
        boot_id: 'boot-test-1',
        qsdk: false,
        mutation_lock: false,
        config: { iot_rebind_enabled: '1', local_mode: '0' },
        usteer: Object.assign({
            get_config: { local_mode: false },
            local_info: LI,
            remote_hosts: RH,
            remote_info: RI,
            get_clients: {},
            connected_clients: {}
        }, overrides.usteer || {}),
        hostapd: overrides.hostapd || {},
        hostapd_btm: overrides.hostapd_btm || { 'phy0-ap0': true },
        sysfs: SYS,
        fdb: overrides.fdb || [],
        nl80211: overrides.nl80211 || {}
    }, Object.fromEntries(Object.entries(overrides).filter(([k]) => !['usteer', 'hostapd', 'hostapd_btm', 'fdb', 'nl80211'].includes(k))));
}

// 1. Built-in selftest passes 4/4
{
    const st = runUc(['selftest'], {});
    assert.equal(st.code, 0, 'selftest failed: ' + st.stdout);
    const j = JSON.parse(st.stdout);
    assert.equal(j.ok, true, 'selftest not ok: ' + st.stdout);
    assert.equal(j.passed, j.total);
}

// 2. Dual-Connected FDB Zombie Purge: sleeping local VAP protected, inactive/conn guarded, uplink FDB purged
{
    const zgc = { '11:22:33:44:55:66': { 'hostapd.phy1-ap0': { connected: true, signal: -75 }, '192.168.73.1#hostapd.phy1-ap0': { connected: true, signal: -52 } } };
    const { res } = runScenario('zombie_matrix', [
        // FDB still on local phy1-ap0 -> 0 kicks
        mkTick(1000, { usteer: { get_clients: zgc }, fdb: [{ lladdr: '11:22:33:44:55:66', master: 'br-lan', dev: 'phy1-ap0', ifindex: 12, state: 2, flags: 32 }], nl80211: { 'phy1-ap0': { '11:22:33:44:55:66': { inactive_time: 5000, connected_time: 60 } } } }),
        // FDB on uplink lan3, but inactive_time < 3000 -> 0 kicks
        mkTick(1003, { usteer: { get_clients: zgc }, fdb: [{ lladdr: '11:22:33:44:55:66', master: 'br-lan', dev: 'lan3', ifindex: 5, state: 2, flags: 0 }], nl80211: { 'phy1-ap0': { '11:22:33:44:55:66': { inactive_time: 1500, connected_time: 60 } } } }),
        // FDB on uplink lan3, but connected_time < 5 -> 0 kicks
        mkTick(1006, { usteer: { get_clients: zgc }, fdb: [{ lladdr: '11:22:33:44:55:66', master: 'br-lan', dev: 'lan3', ifindex: 5, state: 2, flags: 0 }], nl80211: { 'phy1-ap0': { '11:22:33:44:55:66': { inactive_time: 4000, connected_time: 3 } } } }),
        // FDB on uplink lan3, inactive >= 3000 && connected >= 5 -> PURGED reason=3, NO ban_time
        mkTick(1009, { usteer: { get_clients: zgc }, fdb: [{ lladdr: '11:22:33:44:55:66', master: 'br-lan', dev: 'lan3', ifindex: 5, state: 2, flags: 0 }], nl80211: { 'phy1-ap0': { '11:22:33:44:55:66': { inactive_time: 4000, connected_time: 12 } } } })
    ]);
    assert.equal(res.actions.length, 1, 'Expected exactly 1 zombie purge');
    assert.equal(res.actions[0].ts, 1009);
    assert.equal(res.actions[0].reason, 3);
    assert.equal(res.actions[0].deauth, true);
    assert.equal(res.actions[0].ban_time, undefined);
    assert.equal(res.status.zombies_purged, 1);
}

// 3. Scenario A (3 consecutive ticks = 6-9s) + 24h Quarantine on local return + reset_quarantine
{
    const mac = 'aa:bb:cc:11:22:33';
    const gcStrong = { [mac]: { 'hostapd.phy0-ap0': { connected: true, signal: -76 }, '192.168.73.1#hostapd.phy0-ap0': { connected: false, signal: -60 } } };
    const h = { 'phy0-ap0': { clients: { [mac]: { signal: -76, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: 100, tx: 100 }, packets: { rx: 2, tx: 2 } } } } };
    const nl = { 'phy0-ap0': { [mac]: { inactive_time: 1000, connected_time: 200 } } };
    const { res } = runScenario('scen_a_quarantine', [
        mkTick(2000, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }), // tick 1
        mkTick(2003, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }), // tick 2
        mkTick(2006, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }), // tick 3 -> KICK
        mkTick(2016, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }), // returned to local AP -> 24h QUARANTINED
        // Even with trigger + 3 more weak ticks, quarantined MAC MUST suffer 0 additional kicks!
        mkTick(2020, { trigger: true, usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }),
        mkTick(2026, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl }),
        mkTick(2029, { usteer: { get_clients: gcStrong }, hostapd: h, nl80211: nl })
    ]);
    assert.equal(res.actions.length, 1, 'Scenario A must kick once and quarantine on return');
    assert.equal(res.actions[0].ts, 2006);
    assert.equal(res.actions[0].reason, 5);
    assert.equal(res.actions[0].ban_time, 6000);
    assert.equal(res.status.iot_rebinds, 1);
    assert.equal(res.status.quarantined_count, 1);

    // reset_quarantine clears quarantine cleanly
    const { res: resClr } = runScenario('scen_a_quarantine', [
        mkTick(2035, { reset_quarantine: true, usteer: { get_clients: {} } })
    ], nodePath.join(tmpRoot, 'scen_a_quarantine'));
    assert.equal(resClr.status.quarantined_count, 0);
}

// 4. Scenario B-Reboot: connected_sec filter kicks refugee ONLY, 0 kicks to distant IoT
{
    const refugee = 'aa:bb:cc:22:00:01';
    const distant = 'aa:bb:cc:22:00:02';
    const hBoth = {
        'phy0-ap0': {
            clients: {
                [refugee]: { signal: -78, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: 50, tx: 50 }, packets: { rx: 1, tx: 1 } },
                [distant]: { signal: -78, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: 50, tx: 50 }, packets: { rx: 1, tx: 1 } }
            }
        }
    };
    const nlBoth = {
        'phy0-ap0': {
            [refugee]: { inactive_time: 1200, connected_time: 50 },   // joined during 60s outage <= 60+120
            [distant]: { inactive_time: 1200, connected_time: 3600 }  // long-term distant IoT > 60+120
        }
    };
    const { res } = runScenario('scen_b_reboot', [
        mkTick(3000), // Poll #1 warm -> peer ONLINE
        mkTick(3010, { usteer: { remote_hosts: {}, remote_info: {} } }), // Peer ABSENT (down_since=3010)
        mkTick(3070), // Peer returns (outage_dur=60) -> SETTLING(25s)
        mkTick(3095, { hostapd: hBoth, nl80211: nlBoth }), // SETTLING done -> SWEEPING, sample #1
        mkTick(3101, { hostapd: hBoth, nl80211: nlBoth }), // sample #2 (>=5s) -> refugee kicked, distant untouched
        mkTick(3107, { hostapd: hBoth, nl80211: nlBoth })  // extra tick confirms distant still 0 kicks
    ]);
    assert.equal(res.actions.length, 1, 'B-Reboot must kick ONLY refugee, never distant IoT');
    assert.equal(res.actions[0].addr, refugee);
    assert.equal(res.actions[0].ban_time, 6000);
}

// 5. Startup baseline (warm=0 kicks) vs B-ColdStart + boot_id coldstart_done restore (0 kicks on restart)
{
    const mac = 'aa:bb:cc:33:00:01';
    const hWeak = { 'phy0-ap0': { clients: { [mac]: { signal: -79, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: 10, tx: 10 }, packets: { rx: 1, tx: 1 } } } } };
    const nlWeak = { 'phy0-ap0': { [mac]: { inactive_time: 800, connected_time: 90 } } };

    // Warm startup (uptime >= 360) -> peer ONLINE immediately, 0 kicks
    const { res: warmRes } = runScenario('warm_baseline', [
        mkTick(4000, { uptime: 400, boot_id: 'warm-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(4030, { uptime: 430, boot_id: 'warm-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(4036, { uptime: 436, boot_id: 'warm-1', hostapd: hWeak, nl80211: nlWeak })
    ]);
    assert.equal(warmRes.actions.length, 0, 'Warm startup (uptime>=360) must issue 0 coldstart kicks');
    assert.equal(warmRes.status.coldstart_done, true);

    // Cold startup (uptime < 360) -> SETTLING(25s) -> single-shot B-ColdStart kicks once & marks coldstart_done
    const { res: coldRes, stateDir } = runScenario('cold_boot', [
        mkTick(100, { uptime: 60, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(125, { uptime: 85, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(131, { uptime: 91, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak })
    ]);
    assert.equal(coldRes.actions.length, 1, 'Cold boot must execute single-shot B-ColdStart kick');
    assert.equal(coldRes.status.coldstart_done, true);

    // Daemon restart with SAME boot_id -> restores coldstart_done, 0 new kicks
    const { res: restartRes } = runScenario('cold_boot', [
        mkTick(160, { uptime: 120, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(190, { uptime: 150, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak }),
        mkTick(196, { uptime: 156, boot_id: 'cold-1', hostapd: hWeak, nl80211: nlWeak })
    ], stateDir);
    assert.equal(restartRes.actions.length, 0, 'Restart with same boot_id must skip B-ColdStart (0 kicks)');
}

// 6. Safety Guards: Active-Stream, Awake, Peer-Offline, Solo, Mutation-Lock, Disabled
{
    const mac = 'aa:bb:cc:44:00:01';
    const gcA = { [mac]: { 'hostapd.phy0-ap0': { connected: true, signal: -76 }, '192.168.73.1#hostapd.phy0-ap0': { connected: false, signal: -58 } } };
    const mkH = (b, p) => ({ 'phy0-ap0': { clients: { [mac]: { signal: -76, ht: true, vht: false, he: false, extended_capabilities: [], bytes: { rx: b, tx: 0 }, packets: { rx: p, tx: 0 } } } } });

    // Active-Stream (>= 25600 B/s) -> 0 kicks
    const { res: rStream } = runScenario('guard_stream', [
        mkTick(5000, { usteer: { get_clients: gcA }, hostapd: mkH(0, 0), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 100, connected_time: 200 } } } }),
        mkTick(5003, { usteer: { get_clients: gcA }, hostapd: mkH(100000, 10), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 100, connected_time: 203 } } } }),
        mkTick(5006, { usteer: { get_clients: gcA }, hostapd: mkH(200000, 20), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 100, connected_time: 206 } } } }),
        mkTick(5009, { usteer: { get_clients: gcA }, hostapd: mkH(300000, 30), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 100, connected_time: 209 } } } })
    ]);
    assert.equal(rStream.actions.length, 0, 'Active-Stream guard must block kicks');

    // Awake guard (inactive_time > 15000ms) -> 0 kicks
    const { res: rAwake } = runScenario('guard_awake', [
        mkTick(6000, { usteer: { get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 20000, connected_time: 200 } } } }),
        mkTick(6003, { usteer: { get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 23000, connected_time: 203 } } } }),
        mkTick(6006, { usteer: { get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 26000, connected_time: 206 } } } })
    ]);
    assert.equal(rAwake.actions.length, 0, 'Awake guard (>15000ms inactive) must block kicks');

    // Peer-Offline abort -> 0 kicks
    const { res: rPeerOff } = runScenario('guard_peer_offline', [
        mkTick(7000, { trigger: true, usteer: { remote_hosts: {}, remote_info: {}, get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 500, connected_time: 200 } } } }),
        mkTick(7006, { usteer: { remote_hosts: {}, remote_info: {}, get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 500, connected_time: 206 } } } })
    ]);
    assert.equal(rPeerOff.actions.length, 0, 'Peer-offline guard must abort sweep');

    // Solo mode -> solo_idle, 0 kicks
    const { res: rSolo } = runScenario('guard_solo', [
        mkTick(8000, { config: { iot_rebind_enabled: '1', local_mode: '1' }, usteer: { get_config: { local_mode: true }, get_clients: gcA }, hostapd: mkH(100, 2), nl80211: { 'phy0-ap0': { [mac]: { inactive_time: 500, connected_time: 200 } } } })
    ]);
    assert.equal(rSolo.actions.length, 0);
    assert.equal(rSolo.status.state, 'solo_idle');

    // Mutation lock -> paused_mutation_lock, 0 kicks
    const { res: rLock } = runScenario('guard_lock', [
        mkTick(9000, { mutation_lock: true, usteer: { get_clients: gcA }, hostapd: mkH(100, 2) })
    ]);
    assert.equal(rLock.actions.length, 0);
    assert.equal(rLock.status.state, 'paused_mutation_lock');

    // User disabled -> disabled, 0 kicks
    const { res: rDis } = runScenario('guard_disabled', [
        mkTick(9500, { config: { iot_rebind_enabled: '0', local_mode: '0' }, usteer: { get_clients: gcA }, hostapd: mkH(100, 2) })
    ]);
    assert.equal(rDis.actions.length, 0);
    assert.equal(rDis.status.state, 'disabled');

    // BUG-LIVE-2: Temporary usteer absence (>5 ticks) stays alive in waiting_usteer with UCI local_mode=0 and recovers
    const waitTicks = [];
    for (let i = 0; i < 8; i++) {
        waitTicks.push(mkTick(10000 + i * 3, {
            config: { iot_rebind_enabled: '1', local_mode: '0' },
            usteer: { get_config: null, local_info: null, remote_hosts: {}, remote_info: {}, get_clients: {}, connected_clients: {} }
        }));
    }
    const { res: rWait } = runScenario('guard_wait_usteer', waitTicks);
    assert.equal(rWait.status.running, true, 'must stay running in waiting_usteer after >5 misses (no procd crash-loop)');
    assert.equal(rWait.status.state, 'waiting_usteer');
    assert.equal(rWait.status.reason, 'usteer_not_active');
    assert.equal(rWait.status.local_mode, 0, 'waiting_usteer must preserve UCI local_mode=0 (not hardcoded 1)');
    assert.equal(rWait.status.ts, 10021, 'must have processed all 8 ticks without early exit');

    // And recovers seamlessly to active when usteer comes back
    const { res: rRecover } = runScenario('guard_wait_usteer_recover', [
        ...waitTicks,
        mkTick(10030, { config: { iot_rebind_enabled: '1', local_mode: '0' } })
    ]);
    assert.equal(rRecover.status.running, true);
    assert.equal(rRecover.status.state, 'active');
    assert.equal(rRecover.status.local_mode, 0);
}

nodeFs.rmSync(tmpRoot, { recursive: true, force: true });
"""
        r_uc = subprocess.run(
            ["node", "-e", node_runner, str(REBIND_UC)],
            capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(r_uc.returncode, 0, f"ark-roam-rebind.uc state-machine test failed:\n{r_uc.stderr}\n{r_uc.stdout}")

    # ------------------------------------------------------------------
    # 8. Frontend src/modules/wifi.js Multi-AP Roaming & IoT Rebind UI
    # ------------------------------------------------------------------
    def test_08_frontend_wifi_js_roam_rebind_ui_and_acl_safety(self):
        wifi_src = WIFI_JS.read_text(encoding="utf-8")
        # rpcd ACL safety (#180): wifi.js must NEVER call uci.set/load/get('usteer', ...)
        self.assertIsNone(
            re.search(r"\buci\.(?:set|load|get|add|delete|save)\(\s*['\"]usteer['\"]", wifi_src),
            "src/modules/wifi.js must NEVER access usteer via uci.* (not in rpcd ACL)",
        )
        for action in (
            "wifi-roam-rebind-status",
            "wifi-roam-rebind-toggle",
            "wifi-roam-rebind-trigger",
            "wifi-roam-rebind-reset",
        ):
            self.assertIn(action, wifi_src, f"src/modules/wifi.js must wire {action}")

        node_script = r"""
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

class El {
    constructor(tag, attrs = {}, children = []) {
        this.tagName = String(tag).toUpperCase();
        this.attrs = {};
        this.style = {};
        this.listeners = {};
        this.children = [];
        this.parentNode = null;
        this.className = '';
        this.id = '';
        this.type = '';
        this.checked = false;
        this.disabled = false;
        this._text = '';
        for (const [k, v] of Object.entries(attrs || {})) {
            if (v === null || v === undefined) continue;
            if (k === 'class') this.className = String(v);
            else if (k === 'id') this.id = String(v);
            else if (k === 'type') this.type = String(v);
            else if (k === 'checked') this.checked = v !== false && v !== null;
            else if (k === 'disabled') this.disabled = v !== false && v !== null;
            else if (k === 'style') this.style.cssText = String(v);
            else if (typeof v === 'function') this.listeners[k] = v;
            else this.attrs[k] = String(v);
        }
        for (const c of (Array.isArray(children) ? children : [children])) {
            if (c !== null && c !== undefined && c !== '') this.appendChild(c);
        }
    }
    appendChild(c) {
        if (typeof c === 'object' && c) c.parentNode = this;
        this.children.push(c);
        return c;
    }
    insertBefore(node, ref) {
        node.parentNode = this;
        const idx = ref ? this.children.indexOf(ref) : -1;
        if (idx >= 0) this.children.splice(idx, 0, node);
        else this.children.push(node);
        return node;
    }
    get nextSibling() {
        if (!this.parentNode) return null;
        const idx = this.parentNode.children.indexOf(this);
        return idx >= 0 && idx + 1 < this.parentNode.children.length ? this.parentNode.children[idx + 1] : null;
    }
    get textContent() {
        if (this._text) return this._text;
        return this.children.map(c => typeof c === 'string' ? c : (c ? c.textContent : '')).join('');
    }
    set textContent(v) { this._text = String(v ?? ''); this.children = []; }
    findById(id) {
        if (this.id === id) return this;
        for (const c of this.children) {
            if (c && typeof c === 'object') {
                const hit = c.findById(id);
                if (hit) return hit;
            }
        }
        return null;
    }
}

const body = new El('body');
const usteerRow = new El('div', { class: 'ex-channel-mode-control' }, [
    new El('div', {}, [new El('small', { id: 'ex-usteer-summary' }, ['Ativo'])])
]);
body.appendChild(usteerRow);

const calls = [];
const notifications = [];
let statusReply = {
    supported: true,
    enabled: true,
    running: true,
    state: 'active',
    local_mode: 0,
    peers_count: 2,
    zombies_purged: 4,
    iot_rebinds: 3,
    quarantined_count: 1
};
let failToggle = false;

const ctx = {
    console,
    Date,
    Number,
    String,
    Object,
    Array,
    JSON,
    Promise,
    window: {},
    document: {
        body,
        getElementById: (id) => body.findById(id)
    },
    E: (tag, attrs, children) => new El(tag, attrs, children),
    L: { bind: (fn, self) => fn.bind(self) },
    _t: (s) => s,
    setPill: (id, state, label) => {
        const n = body.findById(id);
        if (n) { n.className = 'ex-pill ' + state; n.textContent = label; }
    },
    checkControlResult: (r, msg) => {
        if (!r || r.code) throw new Error((r && r.stderr) || msg);
        const out = String((r && r.stdout) || '').trim();
        if (out.startsWith('{')) {
            const j = JSON.parse(out);
            if (j.ok === false || j.status === 'error' || j.error) throw new Error(j.error || msg);
        }
        return r;
    },
    ui: {
        addNotification: (_t, node, type) => notifications.push({ text: node.textContent, type }),
        showModal() {},
        hideModal() {}
    },
    fs: {
        exec: async (bin, args) => {
            assert.equal(bin, '/usr/sbin/equipe-dashboard-control');
            calls.push(args);
            if (args[0] === 'wifi-roam-rebind-status') {
                return { code: 0, stdout: JSON.stringify(statusReply) };
            }
            if (args[0] === 'wifi-roam-rebind-toggle') {
                if (failToggle) return { code: 1, stderr: 'toggle boom' };
                statusReply.enabled = args[1] === '1';
                return { code: 0, stdout: statusReply.enabled ? 'enabled\n' : 'disabled\n' };
            }
            if (args[0] === 'wifi-roam-rebind-trigger') {
                return { code: 0, stdout: JSON.stringify({ status: 'ok', action: 'trigger', queued: true }) };
            }
            if (args[0] === 'wifi-roam-rebind-reset') {
                statusReply.quarantined_count = 0;
                return { code: 0, stdout: JSON.stringify({ status: 'ok', action: 'reset-quarantine', cleared: 1 }) };
            }
            return { code: 0, stdout: '{}' };
        }
    }
};

const code = fs.readFileSync(process.argv[1], 'utf8');
vm.runInNewContext(code + '\nthis.__wifi = wifiMethods;', ctx);

(async () => {
    const view = Object.create(ctx.__wifi);

    // 1. Mounts idempotently and populates live Multi-AP telemetry
    await view.updateRoamRebindUI(true);
    await view.updateRoamRebindUI(true);
    assert.equal(body.children.filter(c => c.id === 'ex-roam-rebind-container').length, 1, 'must mount idempotently');
    assert.equal(body.findById('ex-roam-rebind-pill').textContent, 'ATIVO (MULTI-AP)');
    assert.equal(body.findById('ex-roam-rebind-peers').textContent, '2');
    assert.equal(body.findById('ex-roam-rebind-zombies').textContent, '4');
    assert.equal(body.findById('ex-roam-rebind-rebinds').textContent, '3');
    assert.equal(body.findById('ex-roam-rebind-quarantined').textContent, '1');
    assert.equal(body.findById('ex-roam-rebind-toggle').checked, true);
    assert.equal(body.findById('ex-roam-rebind-reset-btn').style.display, 'inline-flex');

    // 2. Manual trigger button sends wifi-roam-rebind-trigger & restores text
    const trigBtn = body.findById('ex-roam-rebind-trigger-btn');
    await view.triggerRoamRebind(trigBtn);
    assert.ok(calls.some(a => a[0] === 'wifi-roam-rebind-trigger'));
    assert.equal(trigBtn.disabled, false);
    assert.equal(trigBtn.textContent, 'Rebalancear IoT Agora');

    // 3. Reset quarantine sends wifi-roam-rebind-reset & hides reset button when 0
    const rstBtn = body.findById('ex-roam-rebind-reset-btn');
    await view.resetRoamRebindQuarantine(rstBtn);
    assert.ok(calls.some(a => a[0] === 'wifi-roam-rebind-reset'));
    assert.equal(body.findById('ex-roam-rebind-quarantined').textContent, '0');
    assert.equal(rstBtn.style.display, 'none');

    // 4. Toggle failure reverts checkbox cleanly
    failToggle = true;
    const chk = body.findById('ex-roam-rebind-toggle');
    chk.checked = false;
    await view.toggleRoamRebind(chk);
    assert.equal(chk.checked, true, 'checkbox must revert on error');
    assert.equal(chk.disabled, false);
    assert.ok(notifications.some(n => n.type === 'danger' && n.text.includes('toggle boom')));

    // 5. Toggle success with plain stdout ('disabled') updates UI cleanly
    failToggle = false;
    chk.checked = false;
    await view.toggleRoamRebind(chk);
    assert.equal(chk.checked, false);
    assert.equal(body.findById('ex-roam-rebind-pill').textContent, 'PAUSADO');

    // 6. Solo state disables trigger button & shows MODO SOLO pill
    statusReply = { supported: true, enabled: true, running: true, state: 'solo_idle', local_mode: 1, peers_count: 0, zombies_purged: 0, iot_rebinds: 0, quarantined_count: 0 };
    await view.updateRoamRebindUI(true);
    assert.equal(body.findById('ex-roam-rebind-pill').textContent, 'MODO SOLO');
    assert.equal(body.findById('ex-roam-rebind-trigger-btn').disabled, true);
})().catch(e => { console.error(e); process.exit(1); });
"""
        r_node = subprocess.run(
            ["node", "-e", node_script, str(WIFI_JS)],
            capture_output=True, text=True, timeout=15,
        )
        self.assertEqual(r_node.returncode, 0, f"Frontend wifi.js test failed:\n{r_node.stderr}")

    # ------------------------------------------------------------------
    # 9. Regression guards for BUG-LIVE-1/2/3 (v2.2.34 post-upgrade)
    # ------------------------------------------------------------------
    def test_09_live_resilience_reload_delay_and_doctor_guest_disabled_filter(self):
        # BUG-LIVE-1: roaming.sh sleeps after wifi reload before usteer restart & verifies pidof usteerd
        roam_src = ROAMING_SH.read_text(encoding="utf-8")
        self.assertRegex(
            roam_src,
            r"wifi reload[^\n]*\n[^\n]*\n\s*sleep 6",
            "ark_roaming_upgrade_migrate must wait 6s after wifi reload before restarting usteer",
        )
        self.assertIn("if ! pidof usteerd", roam_src, "Must retry usteer restart if usteerd is absent")

        # BUG-LIVE-2: ark-roam-rebind.uc never exits on usteer_miss >= 5 when usteer binary exists
        rebind_src = REBIND_UC.read_text(encoding="utf-8")
        self.assertNotIn("usteer_miss >= 5", rebind_src, "Must not exit on transient usteer_miss >= 5")

        # BUG-LIVE-3: Multi-AP doctor-run gives 0 Estabilidade Wi-Fi WARN with Guest + disabled ifaces + L4-P0-48 rekey=86400
        self._install_mock_usteer(enabled=True)
        with open(os.path.join(self.sb.etc_config, "wireless"), "w", encoding="utf-8") as f:
            f.write(
                "config wifi-device 'radio0'\n"
                "\toption type 'mac80211'\n\toption band '2g'\n\toption channel '11'\n"
                "\toption legacy_rates '0'\n\toption he_twt_required '0'\n\toption disabled '0'\n\n"
                "config wifi-device 'radio1'\n"
                "\toption type 'mac80211'\n\toption band '5g'\n\toption channel '149'\n"
                "\toption he_twt_required '0'\n\toption disabled '0'\n\n"
                "config wifi-iface 'default_radio0'\n"
                "\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n"
                "\toption ssid 'Casa_Ark_6G'\n\toption encryption 'psk2'\n\toption key 'SenhaForte123'\n"
                "\toption disabled '0'\n\toption wpa_group_rekey '86400'\n\toption disassoc_low_ack '0'\n"
                "\toption skip_inactivity_poll '0'\n\toption max_inactivity '120'\n"
                "\toption multicast_to_unicast '0'\n\toption dtim_period '1'\n\n"
                "config wifi-iface 'default_radio1'\n"
                "\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n"
                "\toption ssid 'Casa_Ark_6G'\n\toption encryption 'psk2'\n\toption key 'SenhaForte123'\n"
                "\toption disabled '0'\n\toption wpa_group_rekey '86400'\n\toption disassoc_low_ack '0'\n"
                "\toption skip_inactivity_poll '0'\n\toption max_inactivity '60'\n"
                "\toption multicast_to_unicast '1'\n\n"
                "config wifi-iface 'iot_radio0'\n"
                "\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n"
                "\toption ssid 'CASA_ARK'\n\toption encryption 'psk2'\n\toption key 'SenhaCasa123'\n"
                "\toption isolate '1'\n\toption disabled '0'\n\toption wpa_group_rekey '0'\n\toption disassoc_low_ack '0'\n"
                "\toption skip_inactivity_poll '0'\n\toption max_inactivity '120'\n"
                "\toption multicast_to_unicast '0'\n\toption dtim_period '1'\n\n"
                "config wifi-iface 'guest_radio1'\n"
                "\toption device 'radio1'\n\toption network 'guest'\n\toption mode 'ap'\n"
                "\toption ssid 'Visitantes'\n\toption encryption 'psk2'\n\toption key 'GuestPass123'\n"
                "\toption disabled '0'\n\toption wpa_group_rekey '1800'\n\toption disassoc_low_ack '0'\n"
                "\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n"
                "\toption multicast_to_unicast '1'\n\n"
                "config wifi-iface 'extra_disabled_r1'\n"
                "\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n"
                "\toption ssid 'DisabledNet'\n\toption encryption 'sae-mixed'\n\toption key 'OldPass123'\n"
                "\toption disabled '1'\n\toption wpa_group_rekey '300'\n\toption max_inactivity '600'\n"
            )
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.multi_ap=1")
        doc = json.loads(self.sb.run_control("doctor-run").stdout)
        stab = next((c for c in doc.get("checks", []) if c.get("name") == "Estabilidade Wi-Fi Mobile & IoT"), None)
        self.assertIsNotNone(stab)
        self.assertEqual(stab["status"], "OK", f"Guest/disabled/rekey=86400 must not trigger false WARN: {stab}")


if __name__ == "__main__":
    unittest.main()
