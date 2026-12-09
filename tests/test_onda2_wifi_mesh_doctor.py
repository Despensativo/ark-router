#!/usr/bin/env python3
"""
Onda 2 TDD Regression Suite — Wi-Fi (6GHz/MLO/Mesh/DFS/Roaming/WPS) + Ark Mesh Export + Ark Doctor:
- L4-P0-03: wifi-settings 6 GHz + encryption=none keeps disabled=1 (no SAE_NO_PASSWORD)
- L4-P0-04: wifi-settings only mutates dhcp.guest.ignore for guest, never extra_*
- L4-P0-06 + L4-P0-49: wifi_mlo_toggle / wifi-mlo-status OpenWrt 25.12 mainline (option mlo '1')
                       vs QSDK (wifi-mld with key copied) + saved_mlo_enc / saved_mlo_11w restore
- L4-P0-07: wifi-dfs-optimize writes doth (19.07-24.10) + ieee80211h (25.12+) with explicit '0' on disable
- L4-P0-40: wifi-wps-pbc discovers real hostapd.<netdev> via ubus list hostapd.* and fails honestly
- L4-P0-41 + L5B-P0-304: wifi-mesh-satellite-pull-master uses uclient-fetch --header="Authorization: Bearer ..."
                         and ark-mesh-export accepts HTTP_AUTHORIZATION Bearer (uhttpd 16-header whitelist)
- L4-P0-42: wifi-maxpower-toggle avoids PA on 6 GHz radios (uses US) and creates equipe_dashboard.wifi=settings
- L4-P0-44: wifi-mesh-satellite-apply never overwrites saved_dhcp_ignore/ra/dhcpv6 on re-apply
- L4-P0-45: wifi-mesh-satellite-revert parses /rom/etc/config/network UCI syntax, omits ipaddr/netmask on dhcp,
            and restores network.lan.dns via uci add_list
- L4-P0-46: wifi-usteer-toggle calls wifi reload, applies 11k/v on auto-install, rolls back on install failure,
            and writes equipe_dashboard.usteer.user_disabled='1' on disable (AL-ARK-021)
- L4-P0-48: wifi-roaming-toggle, wifi-usteer-toggle, wifi-wifi6-toggle never force wpa_group_rekey=0,
            preserve/restore via saved_wpa_group_rekey_*, and never touch Guest GTK rotation
- L4-P0-50: wifi-wifi6-status treats ieee80211w=1 OR 2 as pmf=true
- L4-P0-73: doctor.sh Block #3.1 guards CAKE options by qdisc/ark_engine (hfsc_fq_codel safe), exact token match
            (ack-filter vs no-ack-filter), reads tcMPU, preserves linklayer=atm, emits add_check on CAKE fix
- L4-P0-74: doctor.sh Block #5 never re-enables flow_offloading on Full Cone NAT or IPv6-Only/Jool NAT64,
            saves sqm.ark_offload_snapshot (AL-ARK-017) and pauses QSDK ECM when disabling offload
- L4-P0-77: doctor.sh Blocks #12c & #13 respect usteer/clock_preserver user_disabled/user_removed (AL-ARK-021)
- L4-P0-78: doctor.sh Block #26 never silently downgrades Dual-DoH to UDP 53 on SQM and preserves split-horizon /*
- L4-P0-80: doctor.sh Block #12e POSIX awk DHCP host parser associates .mac/.name in any order/distance
"""
import json
import os
import re
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
MESH_EXPORT = REPO / "root/www/cgi-bin/ark-mesh-export"
WIFI_SH = REPO / "root/usr/lib/ark/modules/wifi.sh"
DOCTOR_SH = REPO / "root/usr/lib/ark/modules/doctor.sh"


class TestOnda2WifiMeshDoctor(unittest.TestCase):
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

    def _seed_dual_band_wifi(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.type=mac80211")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.channel=6")
        self.sb.uci_set("wireless.radio0.htmode=HE40")
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.type=mac80211")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.radio1.channel=36")
        self.sb.uci_set("wireless.radio1.htmode=HE80")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.ssid=ARK_WiFi")
        self.sb.uci_set("wireless.default_radio0.encryption=psk2")
        self.sb.uci_set("wireless.default_radio0.key=SenhaForte123")
        self.sb.uci_set("wireless.default_radio1=wifi-iface")
        self.sb.uci_set("wireless.default_radio1.device=radio1")
        self.sb.uci_set("wireless.default_radio1.network=lan")
        self.sb.uci_set("wireless.default_radio1.mode=ap")
        self.sb.uci_set("wireless.default_radio1.ssid=ARK_WiFi")
        self.sb.uci_set("wireless.default_radio1.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio1.key=SenhaForte123")

    def test_01_l4_p0_03_wifi_settings_6ghz_open_stays_disabled(self):
        self._seed_dual_band_wifi()
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.type=mac80211")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.htmode=EHT320")
        self.sb.uci_set("wireless.default_radio2=wifi-iface")
        self.sb.uci_set("wireless.default_radio2.device=radio2")
        self.sb.uci_set("wireless.default_radio2.network=lan")
        self.sb.uci_set("wireless.default_radio2.mode=ap")
        self.sb.uci_set("wireless.default_radio2.ssid=ARK_6G")
        self.sb.uci_set("wireless.default_radio2.encryption=sae")
        self.sb.uci_set("wireless.default_radio2.key=SenhaForte123")
        self.sb.uci_set("wireless.default_radio2.disabled=0")

        r = self.sb.run_control(
            "wifi-settings", "main",
            "ssid=RedeAberta", "encryption=none",
            "enable_2g=1", "enable_5g=1", "enable_6g=1",
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sb.uci_get("wireless.default_radio2.disabled"), "1",
                         "6 GHz com encryption=none nao pode ser reativada sem chave (SAE_NO_PASSWORD)!")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio2.key"))
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.encryption"), "none")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disabled"), "0")

    def test_02_l4_p0_04_wifi_settings_extra_never_touches_guest_dhcp(self):
        self._seed_dual_band_wifi()
        self.sb.uci_set("dhcp.guest=dhcp")
        self.sb.uci_set("dhcp.guest.interface=guest")
        self.sb.uci_set("wireless.extra_iot_r0=wifi-iface")
        self.sb.uci_set("wireless.extra_iot_r0.device=radio0")
        self.sb.uci_set("wireless.extra_iot_r0.network=lan")
        self.sb.uci_set("wireless.extra_iot_r0.mode=ap")
        self.sb.uci_set("wireless.extra_iot_r0.ssid=IoT_LAN")
        self.sb.uci_set("wireless.extra_iot_r0.encryption=psk2")
        self.sb.uci_set("wireless.extra_iot_r0.key=SenhaIoT123")

        r = self.sb.run_control("wifi-settings", "extra_iot", "ssid=IoT_LAN", "enabled=0")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIsNone(self.sb.uci_get("dhcp.guest.ignore"),
                          "Desativar rede extra_* da LAN nunca pode desligar dhcp.guest.ignore!")

        r_g0 = self.sb.run_control("wifi-settings", "guest", "ssid=Visitantes", "enabled=0")
        self.assertEqual(r_g0.returncode, 0, r_g0.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.guest.ignore"), "1")

        r_g1 = self.sb.run_control("wifi-settings", "guest", "ssid=Visitantes", "enabled=1")
        self.assertEqual(r_g1.returncode, 0, r_g1.stderr)
        self.assertIsNone(self.sb.uci_get("dhcp.guest.ignore"))

    def test_03_l4_p0_06_49_mlo_mainline_vs_qsdk_and_state_preservation(self):
        # A. OpenWrt 25.12 mainline (mac80211)
        self._seed_dual_band_wifi()
        self.sb.uci_set("wireless.radio0.htmode=HE40")
        self.sb.uci_set("wireless.radio1.htmode=EHT160")
        self.sb.uci_set("wireless.default_radio0.encryption=psk2")
        self.sb.uci_set("wireless.default_radio1.encryption=sae-mixed")
        self.sb.uci_set("wireless.default_radio1.ieee80211w=1")

        r_on = self.sb.run_control("wifi-mlo-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.mlo"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio1.mld"))
        self.assertIsNone(self.sb.uci_get("wireless.mld0"))
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.encryption"), "sae")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ieee80211w"), "2")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_mlo_enc_default_radio1"), "sae-mixed")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_mlo_11w_default_radio1"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.default_radio0.mlo"))

        st_on = json.loads(self.sb.run_control("wifi-mlo-status").stdout)
        self.assertTrue(st_on["supported"])
        self.assertTrue(st_on["enabled"])

        r_off = self.sb.run_control("wifi-mlo-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertIsNone(self.sb.uci_get("wireless.default_radio1.mlo"))
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.encryption"), "sae-mixed")
        self.assertEqual(self.sb.uci_get("wireless.default_radio1.ieee80211w"), "1")
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.wifi.saved_mlo_enc_default_radio1"))
        st_off = json.loads(self.sb.run_control("wifi-mlo-status").stdout)
        self.assertFalse(st_off["enabled"])

        # B. Qualcomm QSDK (wifi-mld + copied key + restore)
        self.sb.uci_set("wireless.wifi0=wifi-device")
        self.sb.uci_set("wireless.wifi0.type=qcawificfg80211")
        self.sb.uci_set("wireless.wifi0.htmode=EHT320")
        self.sb.uci_set("wireless.wifi0_ap=wifi-iface")
        self.sb.uci_set("wireless.wifi0_ap.device=wifi0")
        self.sb.uci_set("wireless.wifi0_ap.mode=ap")
        self.sb.uci_set("wireless.wifi0_ap.encryption=psk2")
        self.sb.uci_set("wireless.wifi0_ap.key=SenhaQsdkMLO99")

        rq_on = self.sb.run_control("wifi-mlo-toggle", "1")
        self.assertEqual(rq_on.returncode, 0, rq_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.mld0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.mld0.key"), "SenhaQsdkMLO99")
        self.assertEqual(self.sb.uci_get("wireless.wifi0_ap.mld"), "mld0")
        self.assertIsNone(self.sb.uci_get("wireless.wifi0_ap.mlo"))
        st_q = json.loads(self.sb.run_control("wifi-mlo-status").stdout)
        self.assertTrue(st_q["enabled"])

        rq_off = self.sb.run_control("wifi-mlo-toggle", "0")
        self.assertEqual(rq_off.returncode, 0, rq_off.stderr)
        self.assertEqual(self.sb.uci_get("wireless.mld0.disabled"), "1")
        self.assertIsNone(self.sb.uci_get("wireless.wifi0_ap.mld"))
        self.assertEqual(self.sb.uci_get("wireless.wifi0_ap.encryption"), "psk2")
        self.assertIsNone(self.sb.uci_get("wireless.wifi0_ap.ieee80211w"))

    def test_04_l4_p0_07_wifi_dfs_optimize_doth_and_ieee80211h_explicit_zero(self):
        self._seed_dual_band_wifi()
        self.sb.uci_set("wireless.radio1.channel=36")
        r_on = self.sb.run_control("wifi-dfs-optimize", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.doth"), "1")
        self.assertEqual(self.sb.uci_get("wireless.radio1.ieee80211h"), "1")

        r_off = self.sb.run_control("wifi-dfs-optimize", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio1.doth"), "0")
        self.assertEqual(self.sb.uci_get("wireless.radio1.ieee80211h"), "0",
                         "ieee80211h deve ser '0' explicito (deletar reverte para true no OpenWrt 25.12)!")

        # Em canal DFS (52..144), desativar 802.11h deve ser rejeitado
        self.sb.uci_set("wireless.radio1.channel=100")
        r_dfs_block = self.sb.run_control("wifi-dfs-optimize", "0")
        self.assertNotEqual(r_dfs_block.returncode, 0)

    def test_05_l4_p0_40_wifi_wps_pbc_discovers_real_ubus_and_fails_honestly(self):
        # A. Nenhum objeto hostapd.* e sem hostapd_cli -> erro honesto (zero falso positivo)
        self._spy("ubus", "exit 1")
        self._spy("hostapd_cli", "exit 1")
        pbc_state = self.root / "tmp/ark-wps-pbc.state"
        pbc_state.unlink(missing_ok=True)

        r_fail = self.sb.run_control("wifi-wps-pbc")
        self.assertNotEqual(r_fail.returncode, 0)
        data_fail = json.loads(r_fail.stdout)
        self.assertFalse(data_fail["ok"])
        self.assertFalse(pbc_state.exists(), "Nao deve criar ark-wps-pbc.state quando nenhum AP aceitou wps_start")

        # B. ubus list hostapd.* retorna hostapd.phy0-ap0 -> chama hostapd.phy0-ap0 wps_start
        ubus_log = self.root / "state/ubus_wps.log"
        self._spy(
            "ubus",
            f'echo "$*" >> "{ubus_log}"\n'
            'case "$*" in\n'
            '  *"list hostapd.*"*) printf "hostapd.phy0-ap0\\n"; exit 0 ;;\n'
            '  *"call hostapd.phy0-ap0 wps_start"*) exit 0 ;;\n'
            '  *) exit 1 ;;\n'
            'esac\n',
        )
        r_ok = self.sb.run_control("wifi-wps-pbc")
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        data_ok = json.loads(r_ok.stdout)
        self.assertTrue(data_ok["ok"])
        self.assertEqual(data_ok["remaining_seconds"], 120)
        self.assertTrue(pbc_state.is_file())
        log_txt = ubus_log.read_text(encoding="utf-8")
        self.assertIn("call hostapd.phy0-ap0 wps_start", log_txt)
        self.assertNotIn("hostapd.default_radio0", log_txt)

    def test_06_l4_p0_41_l5b_p0_304_mesh_pull_master_and_cgi_bearer_auth(self):
        # A. wifi-mesh-satellite-pull-master usa uclient-fetch --header="Authorization: Bearer ..." (nunca -H)
        fetch_log = self.root / "state/uclient_fetch.log"
        self._spy(
            "uclient-fetch",
            f'printf "%s\\n" "$*" > "{fetch_log}"\n'
            'for a in "$@"; do\n'
            '  [ "$a" = "-H" ] && { echo "unrecognized option: -H" >&2; exit 1; }\n'
            'done\n'
            'printf \'{"ok":true,"ssid_2g":"MasterWiFi"}\\n\'\n',
        )
        r_pull = self.sb.run_control("wifi-mesh-satellite-pull-master", "192.168.73.1", "PairTok9988")
        self.assertEqual(r_pull.returncode, 0, r_pull.stderr)
        self.assertIn('"ok":true', r_pull.stdout)
        args_txt = fetch_log.read_text(encoding="utf-8")
        self.assertIn("--header=Authorization: Bearer PairTok9988", args_txt)
        self.assertNotIn(" -H ", " " + args_txt + " ")

        # B. ark-mesh-export aceita Authorization: Bearer (uhttpd whitelist) e mantem compatibilidade X-Ark-Mesh-Token + blindagem IPv6
        with tempfile.TemporaryDirectory(prefix="ark_o2_cgi_") as td:
            mbin = Path(td) / "bin"
            mbin.mkdir()
            pair_file = Path(td) / "ark-mesh-pair.token"
            pair_file.write_text("PairTok9988 4102444800\n", encoding="utf-8")
            (mbin / "ip").write_text("#!/bin/sh\nprintf '192.168.73.50 dev br-lan src 192.168.73.1\\n'\n", encoding="utf-8")
            (mbin / "ip").chmod(0o755)
            (mbin / "uci").write_text(
                "#!/bin/sh\n"
                "[ \"$1\" = \"-q\" ] && shift\n"
                "case \"$1:$2\" in\n"
                "  show:network) printf 'network.lan=interface\\nnetwork.lan.device=br-lan\\n' ;;\n"
                "  show:wireless) printf 'wireless.radio0=wifi-device\\nwireless.radio0.band=2g\\nwireless.ap0=wifi-iface\\nwireless.ap0.device=radio0\\nwireless.ap0.mode=ap\\nwireless.ap0.network=lan\\n' ;;\n"
                "  get:network.lan.ipaddr) echo 192.168.73.1 ;;\n"
                "  get:network.lan.netmask) echo 255.255.255.0 ;;\n"
                "  get:wireless.radio0.band) echo 2g ;;\n"
                "  get:wireless.ap0.device) echo radio0 ;;\n"
                "  get:wireless.ap0.mode) echo ap ;;\n"
                "  get:wireless.ap0.network) echo lan ;;\n"
                "  get:wireless.ap0.disabled) echo 0 ;;\n"
                "  get:wireless.ap0.ssid) echo MasterWiFi ;;\n"
                "  get:wireless.ap0.key) echo SecretWiFi123 ;;\n"
                "  *) exit 1 ;;\n"
                "esac\n",
                encoding="utf-8",
            )
            (mbin / "uci").chmod(0o755)
            for tool in ("ubus", "jsonfilter"):
                (mbin / tool).write_text("#!/bin/sh\nexit 1\n", encoding="utf-8")
                (mbin / tool).chmod(0o755)

            base_env = os.environ.copy()
            base_env["PATH"] = f"{mbin}:{base_env.get('PATH', '')}"
            base_env["REMOTE_ADDR"] = "192.168.73.50"
            base_env["HTTP_HOST"] = "192.168.73.1"
            base_env["ARK_MESH_PAIR_FILE"] = str(pair_file)
            base_env.pop("HTTP_X_ARK_MESH_TOKEN", None)
            base_env.pop("HTTP_AUTHORIZATION", None)

            # Authorization: Bearer (exact uhttpd scenario)
            env_bearer = base_env.copy()
            env_bearer["HTTP_AUTHORIZATION"] = "Bearer PairTok9988"
            r_b = subprocess.run(["sh", str(MESH_EXPORT)], env=env_bearer, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 200 OK", r_b.stdout)
            body_b = json.loads(re.split(r"\r?\n\r?\n", r_b.stdout, maxsplit=1)[1])
            self.assertTrue(body_b["ok"])
            self.assertEqual(body_b["ssid_2g"], "MasterWiFi")

            # Backward compatibility with X-Ark-Mesh-Token
            env_hdr = base_env.copy()
            env_hdr["HTTP_X_ARK_MESH_TOKEN"] = "PairTok9988"
            r_h = subprocess.run(["sh", str(MESH_EXPORT)], env=env_hdr, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 200 OK", r_h.stdout)

            # Onda 0 IPv6 fe80:: unscoped still 403 even with valid Bearer token
            env_v6 = env_bearer.copy()
            env_v6["REMOTE_ADDR"] = "fe80::dead"
            r_v6 = subprocess.run(["sh", str(MESH_EXPORT)], env=env_v6, capture_output=True, text=True, timeout=10)
            self.assertIn("Status: 403 Forbidden", r_v6.stdout)

    def test_07_l4_p0_42_wifi_maxpower_toggle_6ghz_safe_and_creates_section(self):
        # Limpar equipe_dashboard.wifi para validar criacao de secao antes de salvar previous_country
        self._seed_dual_band_wifi()
        self.sb.run_sh("uci -q delete equipe_dashboard.wifi; uci commit equipe_dashboard")
        self.sb.uci_set("wireless.radio0.country=BR")
        self.sb.uci_set("wireless.radio1.country=BR")
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.type=mac80211")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.country=BR")

        r_on = self.sb.run_control("wifi-maxpower-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio2.country"), "US",
                         "Radio 6 GHz nao pode receber country=PA (derruba banda 6 GHz no wireless-regdb)!")
        self.assertEqual(self.sb.uci_get("wireless.radio0.country"), "US")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.previous_country"), "BR")

        r_off = self.sb.run_control("wifi-maxpower-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio2.country"), "BR")
        self.assertEqual(self.sb.uci_get("wireless.radio0.country"), "BR")

    def test_08_l4_p0_44_45_satellite_apply_preserves_dhcp_snapshot_and_revert_fixes(self):
        self.sb.uci_set("network.lan.proto=static")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        self.sb.run_sh("uci -q delete network.lan.dns; uci add_list network.lan.dns='1.1.1.1'; uci add_list network.lan.dns='8.8.8.8'; uci commit network")
        self.sb.uci_set("dhcp.lan.ignore=0")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.uci_set("dhcp.lan.dhcpv6=server")

        # Aplicar 2 vezes consecutivas (L4-P0-44)
        for sat_ip in ("192.168.1.2", "192.168.1.3"):
            r = self.sb.run_control(
                "wifi-mesh-satellite-apply",
                "192.168.1.1", "static", sat_ip, "0", "ark-mesh", "",
                "ARK_2G", "SenhaForte123", "ARK_5G", "SenhaForte123", "a1b2", "255.255.255.0",
            )
            self.assertEqual(r.returncode, 0, r.stderr)

        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.saved_dhcp_ignore"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.saved_dhcp_ra"), "server")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.mesh.saved_dhcpv6"), "server")

        # Reverter e validar restauracao de lista network.lan.dns via add_list (L4-P0-45)
        r_rev = self.sb.run_control("wifi-mesh-satellite-revert")
        self.assertEqual(r_rev.returncode, 0, r_rev.stderr)
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ignore"))
        self.assertEqual(self.sb.uci_get("dhcp.lan.ra"), "server")
        self.assertEqual(self.sb.uci_get("dhcp.lan.dhcpv6"), "server")
        net_txt = (Path(self.sb.etc_config) / "network").read_text(encoding="utf-8")
        self.assertIn("list dns '1.1.1.1'", net_txt)
        self.assertIn("list dns '8.8.8.8'", net_txt)
        self.assertNotIn("option dns '1.1.1.1 8.8.8.8'", net_txt)

        # Clean slate /rom/etc/config/network em formato UCI real (L4-P0-45)
        rom_cfg = self.root / "rom/etc/config"
        rom_cfg.mkdir(parents=True, exist_ok=True)
        (rom_cfg / "network").write_text(
            "config interface 'lan'\n"
            "\toption device 'br-lan'\n"
            "\toption proto 'static'\n"
            "\toption ipaddr '192.168.1.1'\n"
            "\toption netmask '255.255.255.0'\n",
            encoding="utf-8",
        )
        self.sb.run_sh("uci -q delete equipe_dashboard.mesh; uci -q delete equipe_dashboard.general.default_lan_ip; uci commit equipe_dashboard")
        r_rom = self.sb.run_control("wifi-mesh-satellite-revert")
        self.assertEqual(r_rom.returncode, 0, r_rom.stderr)
        self.assertEqual(self.sb.uci_get("network.lan.ipaddr"), "192.168.1.1")

        # Revert para proto=dhcp nao grava ipaddr/netmask (L4-P0-45)
        self.sb.uci_set("equipe_dashboard.mesh=mesh")
        self.sb.uci_set("equipe_dashboard.mesh.saved_lan_proto=dhcp")
        self.sb.uci_set("network.lan.ipaddr=192.168.1.2")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        r_dhcp = self.sb.run_control("wifi-mesh-satellite-revert")
        self.assertEqual(r_dhcp.returncode, 0, r_dhcp.stderr)
        self.assertEqual(self.sb.uci_get("network.lan.proto"), "dhcp")
        self.assertIsNone(self.sb.uci_get("network.lan.ipaddr"))
        self.assertIsNone(self.sb.uci_get("network.lan.netmask"))

    def test_09_l4_p0_46_usteer_toggle_reload_rollback_and_user_disabled(self):
        # A. Ja instalado: aplica 11k/v e chama wifi reload
        self._seed_dual_band_wifi()
        ust_init = self.root / "etc/init.d/usteer"
        ust_init.parent.mkdir(parents=True, exist_ok=True)
        ust_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        ust_init.chmod(0o755)
        wifi_log = self.root / "state/wifi_cmd.log"
        self._spy("wifi", f'echo "$*" >> "{wifi_log}"\nexit 0\n')

        r_on = self.sb.run_control("wifi-usteer-toggle", "1")
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.ieee80211k"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.usteer.user_disabled"), "0")
        self.assertIn("reload", wifi_log.read_text(encoding="utf-8"))

        # B. Disable grava equipe_dashboard.usteer.user_disabled='1' (AL-ARK-021)
        r_off = self.sb.run_control("wifi-usteer-toggle", "0")
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.usteer.user_disabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.usteer_enabled"), "0")

        # C. Auto-install failure faz rollback de usteer_enabled=0
        ust_init.unlink()
        self._spy("ping", "exit 0")
        self._spy("sleep", "exit 0")
        self._spy("apk", "exit 1")
        self._spy("opkg", "exit 1")
        r_auto = self.sb.run_control("wifi-usteer-toggle", "1")
        self.assertEqual(r_auto.returncode, 0, r_auto.stderr)
        for _ in range(30):
            if self.sb.uci_get("equipe_dashboard.wifi.usteer_installing") == "0":
                break
            time.sleep(0.1)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.usteer_installing"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.usteer_enabled"), "0",
                         "Falha de auto-install do usteer deve fazer rollback de usteer_enabled=0!")

    def test_10_l4_p0_48_50_no_wpa_group_rekey_zero_guest_safe_and_wifi6_pmf_2(self):
        self._seed_dual_band_wifi()
        self._spy("iw", "printf 'Wiphy phy0\\n\\tHE Iftypes: AP\\n'")
        ust_init = self.root / "etc/init.d/usteer"
        ust_init.parent.mkdir(parents=True, exist_ok=True)
        ust_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        ust_init.chmod(0o755)

        self.sb.uci_set("wireless.default_radio0.wpa_group_rekey=3600")
        self.sb.uci_set("wireless.default_radio0.encryption=sae")
        self.sb.uci_set("wireless.default_radio0.ieee80211w=2")
        self.sb.uci_set("wireless.default_radio1.encryption=sae")
        self.sb.uci_set("wireless.default_radio1.ieee80211w=2")
        self.sb.uci_set("wireless.guest_radio0=wifi-iface")
        self.sb.uci_set("wireless.guest_radio0.device=radio0")
        self.sb.uci_set("wireless.guest_radio0.network=guest")
        self.sb.uci_set("wireless.guest_radio0.mode=ap")
        self.sb.uci_set("wireless.guest_radio0.encryption=psk2")
        self.sb.uci_set("wireless.guest_radio0.wpa_group_rekey=1800")

        # L4-P0-50: ieee80211w=2 (WPA3-SAE/OWE) deve reportar pmf: true
        st_w6 = json.loads(self.sb.run_control("wifi-wifi6-status").stdout)
        self.assertTrue(st_w6["pmf"], "ieee80211w=2 deve reportar pmf=true em wifi-wifi6-status!")

        # L4-P0-48: nenhum dos 3 toggles pode gravar wpa_group_rekey=0 ou tocar na rede Guest
        for cmd in ("wifi-roaming-toggle", "wifi-usteer-toggle", "wifi-wifi6-toggle"):
            r1 = self.sb.run_control(cmd, "1")
            self.assertEqual(r1.returncode, 0, f"{cmd} 1 falhou: {r1.stderr}")
            self.assertNotEqual(self.sb.uci_get("wireless.default_radio0.wpa_group_rekey"), "0", f"{cmd} gravou rekey=0!")
            self.assertEqual(self.sb.uci_get("wireless.guest_radio0.wpa_group_rekey"), "1800", f"{cmd} alterou Guest rekey!")
            self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.saved_wpa_group_rekey_default_radio0"), "3600")

            r0 = self.sb.run_control(cmd, "0")
            self.assertEqual(r0.returncode, 0, f"{cmd} 0 falhou: {r0.stderr}")
            self.assertEqual(self.sb.uci_get("wireless.default_radio0.wpa_group_rekey"), "3600",
                             f"{cmd} 0 nao restaurou saved_wpa_group_rekey!")
            self.assertEqual(self.sb.uci_get("wireless.guest_radio0.wpa_group_rekey"), "1800")

    def test_11_l4_p0_73_doctor_sqm_hfsc_safe_tcmpu_atm_and_exact_ack_filter(self):
        # A. hfsc_fq_codel NAO pode ser corrompido com opcoes CAKE
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.qdisc=fq_codel")
        self.sb.uci_set("sqm.wan1.ark_engine=hfsc_fq_codel")
        self.sb.uci_set("sqm.wan1.script=ark_hfsc_fqcodel.qos")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=ecn")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=ecn")
        self.sb.uci_set("sqm.wan1.overhead=44")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.tcMPU=64")
        self.sb.run_sh("uci -q delete sqm.wan1.mpu; uci commit sqm")

        r_run = self.sb.run_control("doctor-run")
        self.assertEqual(r_run.returncode, 0, r_run.stderr)
        checks_run = json.loads(r_run.stdout)["checks"]
        ov_chk = next(c for c in checks_run if c["name"] == "SQM Overhead wan")
        self.assertEqual(ov_chk["status"], "OK", f"tcMPU=64 sem mpu legado disparou falso FAIL: {ov_chk}")

        r_hfsc = self.sb.run_control("doctor-fix")
        self.assertEqual(r_hfsc.returncode, 0, r_hfsc.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.qdisc"), "fq_codel")
        self.assertEqual(self.sb.uci_get("sqm.wan1.iqdisc_opts"), "ecn")
        self.assertEqual(self.sb.uci_get("sqm.wan1.eqdisc_opts"), "ecn")

        # B. linklayer=atm (ADSL) deve ser preservado
        self.sb.uci_set("sqm.wan1.qdisc=cake")
        self.sb.uci_set("sqm.wan1.ark_engine=cake")
        self.sb.uci_set("sqm.wan1.linklayer=atm")
        self.sb.uci_set("sqm.wan1.overhead=40")
        r_atm = self.sb.run_control("doctor-fix")
        self.assertEqual(r_atm.returncode, 0, r_atm.stderr)
        self.assertEqual(self.sb.uci_get("sqm.wan1.linklayer"), "atm")
        self.assertEqual(self.sb.uci_get("sqm.wan1.overhead"), "40")

        # C. Match exato de token (ack-filter nao casa no-ack-filter) + add_check ao corrigir CAKE
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.overhead=44")
        self.sb.uci_set("sqm.wan1.tcMPU=64")
        self.sb.uci_set("sqm.wan1.download=500000")
        self.sb.uci_set("sqm.wan1.upload=50000")  # ratio 10:1 -> exige ack-filter
        self.sb.uci_set("sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost wash no-ack-filter memlimit 64M")
        r_warn = self.sb.run_control("doctor-run")
        chk_cake_w = next((c for c in json.loads(r_warn.stdout)["checks"] if c["name"] == "SQM CAKE wan"), None)
        self.assertIsNotNone(chk_cake_w, "Doctor deve detectar no-ack-filter != ack-filter em link 10:1!")
        self.assertEqual(chk_cake_w["status"], "WARN")

        r_fix = self.sb.run_control("doctor-fix")
        chk_cake_f = next((c for c in json.loads(r_fix.stdout)["checks"] if c["name"] == "SQM CAKE wan"), None)
        self.assertIsNotNone(chk_cake_f, "Doctor deve emitir add_check FIXED ao mutar iqdisc_opts/eqdisc_opts!")
        self.assertEqual(chk_cake_f["status"], "FIXED")
        eq_after = self.sb.uci_get("sqm.wan1.eqdisc_opts") or ""
        self.assertIn("ack-filter", eq_after.split())
        self.assertNotIn("no-ack-filter", eq_after.split())

    def test_12_l4_p0_74_doctor_offload_respects_fullcone_nat64_and_saves_snapshot(self):
        # A. Full Cone NAT ativo -> doctor-fix NUNCA religa flow_offloading
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=0")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=0")
        self.sb.uci_set("firewall.@defaults[0].fullcone=1")
        r_fc = self.sb.run_control("doctor-fix")
        self.assertEqual(r_fc.returncode, 0, r_fc.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")

        # B. IPv6-Only / Jool NAT64 ativo -> doctor-fix NUNCA religa flow_offloading
        self.sb.uci_set("firewall.@defaults[0].fullcone=0")
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=ipv6_only")
        r_v6 = self.sb.run_control("doctor-fix")
        self.assertEqual(r_v6.returncode, 0, r_v6.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")

        # C. Ao desativar offload por SQM, salva sqm.ark_offload_snapshot (AL-ARK-017) e pausa QSDK ECM
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        ecm_dir = self.root / "sys/kernel/debug/ecm"
        (ecm_dir / "ecm_db").mkdir(parents=True, exist_ok=True)
        (ecm_dir / "front_end_ipv4_stop").write_text("0\n", encoding="utf-8")
        (ecm_dir / "ecm_db/defunct_all").write_text("0\n", encoding="utf-8")

        r_sqm = self.sb.run_control("doctor-fix")
        self.assertEqual(r_sqm.returncode, 0, r_sqm.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot"), "state")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.enabled"), "0")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.ready"), "1")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_flow_offloading_hw"), "1")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_ecm_ipv4"), "0")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_ecm_ipv6"), "__unset__")
        self.assertEqual((ecm_dir / "front_end_ipv4_stop").read_text(encoding="utf-8").strip(), "1")
        self.assertEqual((ecm_dir / "ecm_db/defunct_all").read_text(encoding="utf-8").strip(), "1")

    def test_13_l4_p0_77_doctor_respects_user_disabled_usteer_and_clock_preserver(self):
        # SSID unificado em 2.4G + 5G + usteer instalado, mas desativado pelo usuario (user_disabled=1)
        self.sb.uci_set("wireless.default_radio0.ssid=CASA_UNIFICADA")
        self.sb.uci_set("wireless.default_radio1.ssid=CASA_UNIFICADA")
        self.sb.uci_set("equipe_dashboard.usteer=feature")
        self.sb.uci_set("equipe_dashboard.usteer.user_disabled=1")
        self.sb.uci_set("equipe_dashboard.clock_preserver=feature")
        self.sb.uci_set("equipe_dashboard.clock_preserver.user_disabled=1")
        self.sb.run_sh("uci -q delete equipe_dashboard.wifi.usteer_enabled; uci commit equipe_dashboard")

        ust_log = self.root / "state/usteer_init.log"
        ust_init = self.root / "etc/init.d/usteer"
        ust_init.parent.mkdir(parents=True, exist_ok=True)
        ust_init.write_text(f'#!/bin/sh\n[ "$1" = "enabled" ] && exit 1\necho "$*" >> "{ust_log}"\nexit 0\n', encoding="utf-8")
        ust_init.chmod(0o755)

        r_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        checks = json.loads(r_fix.stdout)["checks"]
        ust_chk = next(c for c in checks if c["name"] == "Band Steering (usteer)")
        self.assertEqual(ust_chk["status"], "OK")
        self.assertFalse(ust_log.exists(), "Doctor --fix religou usteer ignorando user_disabled=1!")
        self.assertNotEqual(self.sb.uci_get("equipe_dashboard.wifi.usteer_enabled"), "1")
        # Bloco #26 nao deve detectar conflito com #12c/#13
        hyg_chk = next(c for c in checks if "Higiene Pós-Upgrade" in c["name"])
        self.assertEqual(hyg_chk["status"], "OK")

    def test_14_l4_p0_78_doctor_never_downgrades_doh_on_sqm_or_wipes_split_horizon(self):
        doh_bin = self.root / "usr/sbin/https-dns-proxy"
        doh_bin.parent.mkdir(parents=True, exist_ok=True)
        doh_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        doh_bin.chmod(0o755)

        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.qdisc=fq_codel")
        self.sb.uci_set("sqm.wan1.ark_engine=hfsc_fq_codel")
        self.sb.uci_set("sqm.wan1.overhead=44")
        self.sb.uci_set("sqm.wan1.linklayer=ethernet")
        self.sb.uci_set("sqm.wan1.tcMPU=64")
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.dns_doh_enabled=1")
        self.sb.run_sh(
            "uci -q delete dhcp.@dnsmasq[0].server; "
            "uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'; "
            "uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5054'; "
            "uci add_list dhcp.@dnsmasq[0].server='/corp.internal/10.0.0.53'; "
            "uci commit dhcp"
        )

        r_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.dns_doh_enabled"), "1",
                         "doctor --fix nunca pode desativar Dual-DoH silenciosamente!")
        srvs = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertIn("127.0.0.1#5053", srvs)
        self.assertIn("/corp.internal/10.0.0.53", srvs)
        doh_chk = next(c for c in json.loads(r_fix.stdout)["checks"] if "Dual-DoH" in c["name"])
        self.assertEqual(doh_chk["status"], "WARN")

        # Sem SQM, reparo de ponteiros Dual-DoH tambem deve preservar split-horizon /corp.internal/10.0.0.53
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.run_sh(
            "uci -q delete dhcp.@dnsmasq[0].server; "
            "uci add_list dhcp.@dnsmasq[0].server='/corp.internal/10.0.0.53'; "
            "uci commit dhcp"
        )
        r_rep = self.sb.run_control("doctor-fix")
        self.assertEqual(r_rep.returncode, 0, r_rep.stderr)
        srvs_rep = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertIn("127.0.0.1#5053", srvs_rep)
        self.assertIn("/corp.internal/10.0.0.53", srvs_rep)

    def test_15_l4_p0_80_doctor_zombie_safelist_awk_any_order_and_distance(self):
        # .mac ANTES de .name e separado por > 2 linhas (quebrava grep -i "$cand_mac" -B 2!)
        self.sb.run_sh(
            "uci set dhcp.phone_static=host; "
            "uci set dhcp.phone_static.mac='AA:BB:CC:DD:EE:01'; "
            "uci set dhcp.phone_static.ip='192.168.73.50'; "
            "uci set dhcp.phone_static.leasetime='12h'; "
            "uci set dhcp.phone_static.dns='1'; "
            "uci set dhcp.phone_static.tag='lan'; "
            "uci set dhcp.phone_static.name='iPhone-Joao'; "
            "uci set dhcp.prev_phone=host; "
            "uci set dhcp.prev_phone.name='Galaxy-Outro'; "
            "uci set dhcp.prev_phone.mac='11:22:33:44:55:66'; "
            "uci set dhcp.iot_plug=host; "
            "uci set dhcp.iot_plug.mac='20:f1:b2:0a:76:99'; "
            "uci set dhcp.iot_plug.ip='192.168.73.199'; "
            "uci set dhcp.iot_plug.name='Tomada-Sala'; "
            "uci commit dhcp"
        )
        (self.root / "tmp/dhcp.leases").write_text(
            "1793996000 aa:bb:cc:dd:ee:01 192.168.73.50 * 01:aa:bb:cc:dd:ee:01\n",
            encoding="utf-8",
        )
        mock_dump = self.root / "tmp/mock_iw_station_dump"
        mock_dump.write_text(
            "Station aa:bb:cc:dd:ee:01 (on mock-2g)\n"
            "\tinactive time:\t900000 ms\n"
            "\ttx failed:\t1200\n",
            encoding="utf-8",
        )
        r_safe = self.sb.run_control("doctor-fix")
        self.assertEqual(r_safe.returncode, 0, r_safe.stderr)
        chk_safe = next(c for c in json.loads(r_safe.stdout)["checks"] if "Higiene de Ar Wi-Fi" in c["name"])
        self.assertEqual(chk_safe["status"], "OK",
                         f"iPhone com .name apos .mac (>2 linhas) nao foi protegido pela safelist: {chk_safe}")

        # Zumbi IoT real logo apos secao com nome Galaxy-Outro NAO pode herdar safelist da secao vizinha
        mock_dump.write_text(
            "Station 20:f1:b2:0a:76:99 (on mock-2g)\n"
            "\tinactive time:\t900000 ms\n"
            "\ttx failed:\t1200\n",
            encoding="utf-8",
        )
        r_iot = self.sb.run_control("doctor-run")
        self.assertEqual(r_iot.returncode, 0, r_iot.stderr)
        chk_iot = next(c for c in json.loads(r_iot.stdout)["checks"] if "Higiene de Ar Wi-Fi" in c["name"])
        self.assertEqual(chk_iot["status"], "WARN")
        self.assertIn("20:f1:b2:0a:76:99", chk_iot["message"])

    def test_16_doctor_mwan3_no_false_positive_in_ap_satellite_mode(self):
        """Modo AP/Satelite com network.wan.auto=0 e mwan3.wan.enabled=0 nao pode gerar WARN falso positivo nem disparar mwan3 reload."""
        self.sb.uci_set("equipe_dashboard.main=settings")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.device=wan")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.auto=0")
        self.sb.uci_set("network.wan.disabled=1")
        self.sb.uci_set("mwan3.wan=interface")
        self.sb.uci_set("mwan3.wan.enabled=0")

        r = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(r.returncode, 0, r.stderr)
        checks = json.loads(r.stdout)["checks"]
        mwan = next(c for c in checks if "Integridade do Multi-WAN" in c["name"])
        self.assertEqual(mwan["status"], "OK", f"Falso positivo mwan3 em modo AP: {mwan}")
        self.assertIn("AP", mwan["message"])

        # Em modo router normal com orfao real (mwan3.wan3.enabled=1), continua acusando WARN
        self.sb.uci_set("equipe_dashboard.main.network_mode=router")
        self.sb.uci_set("mwan3.wan3=interface")
        self.sb.uci_set("mwan3.wan3.enabled=1")
        r_rt = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(r_rt.returncode, 0, r_rt.stderr)
        mwan_rt = next(c for c in json.loads(r_rt.stdout)["checks"] if "Integridade do Multi-WAN" in c["name"])
        self.assertEqual(mwan_rt["status"], "WARN", f"Orfao real em modo router deveria acusar WARN: {mwan_rt}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
