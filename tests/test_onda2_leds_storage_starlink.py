#!/usr/bin/env python3
"""
Onda 2 TDD Suite — LEDs, Storage/WoL, Speedify & Starlink.

Cobertura comportamental real (Zero Falso Positivo):
- L5B-P0-202: system_hardware_leds.sh cleanup_orphan_leds() e set_led_preset default
  (delecao reversa de @led[N] sem deslocamento de indice, respeito a ARK_ROOT, match literal sem BRE)
- L5B-P0-203: system_hardware_leds.sh get_led_hardware_info() typo s/_r$/_b/ -> s/_r$/_g/
- L5B-P0-204: system_hardware_leds.sh set_led_rgb_color() (UCI canonico sem dupla permutacao,
  checa exit code de ark_led_apply_preset, json_escape em cur_eff/cur_spd)
- L5B-P0-205: system_hardware_leds.sh system_hardware_auto_tune() usa ark_has_active_device_limits
- L5B-P0-209: storage_wol.sh wol-target-save preserva secao legada dev_${suf} deletando apenas chaves WoL,
  e ksmbd-control disable/enable persiste equipe_dashboard.ksmbd.user_disabled (AL-ARK-021)
- L5B-P0-213: speedify.sh speedify_clean_runtime_network() deleta @device/@zone/@forwarding em ordem reversa
- L5B-P0-216: speedify.sh restaura saved_${iface}_delegate e saved_${iface}_ipv6 ao parar/desinstalar
- L6B-P0-04:  starlink.sh aceita email_interval='0' ("Desativado"), remove agendamento cron e rejeita fora da faixa
- L5B-P0-301: starlink-telemetry-daemon probe_starlink_grpc() le latency_ms/drop_rate/fraction_obstructed reais
  (com fallback legado opcional) e nunca fabrica 25.0 ms / 0.00%
- L5B-P0-310: starlink-telemetry-mailer quebra MIME base64 a 76 chars (RFC 5322/2045) e opera sem ucode
  (fallback POSIX base64/openssl/python3/awk JSON escape)
"""
import base64
import gzip
import json
import os
import shutil
import subprocess
import sys
import tempfile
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


def _link_cmds(dest_dir: Path, names: list[str], extra_dirs: list[str] | None = None) -> None:
    dest_dir.mkdir(parents=True, exist_ok=True)
    search_path = os.pathsep.join((extra_dirs or []) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin", "/opt/homebrew/bin"])
    for name in names:
        found = shutil.which(name, path=search_path)
        if found:
            target = dest_dir / name
            if target.exists() or target.is_symlink():
                target.unlink()
            os.symlink(found, target)


class TestOnda2SystemHardwareLeds(unittest.TestCase):
    """L5B-P0-202, L5B-P0-203, L5B-P0-204, L5B-P0-205."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_l5b_p0_202_cleanup_orphan_leds_reverse_delete_and_literal_match(self):
        led_base = self.root / "sys/class/leds"
        for name in ("ledXa", "led.a", "phy0[0]:wan"):
            (led_base / name).mkdir(parents=True, exist_ok=True)

        # Build 8 anonymous @led[0..7] sections with adjacent orphans, regex/glob chars and duplicates
        entries = [
            "orphan_0",     # @led[0] orphan -> delete
            "ledXa",        # @led[1] valid -> keep
            "orphan_2",     # @led[2] orphan -> delete (adjacent!)
            "orphan_3",     # @led[3] orphan -> delete (adjacent!)
            "led.a",        # @led[4] valid -> MUST keep (BRE '.' must NOT match ledXa!)
            "led.a",        # @led[5] duplicate -> delete
            "phy0[0]:wan",  # @led[6] valid -> MUST keep (glob '[0]' literal!)
            "phy0[0]:wan",  # @led[7] duplicate -> delete
        ]
        setup_cmds = []
        for sysfs in entries:
            setup_cmds.append(f'sec="$(uci add system led)"; uci -q set "system.$sec.sysfs={sysfs}"')
        setup_cmds.append("uci commit system")
        setup_cmds.append('. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"')
        setup_cmds.append("cleanup_orphan_leds")
        setup_cmds.append("uci -q show system | grep '=led$' || true")

        res = self.sb.run_sh("\n".join(setup_cmds))
        self.assertEqual(res.returncode, 0, res.stderr)

        # Verify exact remaining LED sysfs entries
        show = self.sb.run_sh("uci -q show system").stdout
        sysfs_remaining = []
        for line in show.splitlines():
            if ".sysfs=" in line:
                sysfs_remaining.append(line.split("=", 1)[1].strip("'\""))
        self.assertEqual(sysfs_remaining, ["ledXa", "led.a", "phy0[0]:wan"])

    def test_02_l5b_p0_202_set_led_preset_default_deletes_all_anonymous_leds(self):
        (self.root / "sys/class/leds").mkdir(parents=True, exist_ok=True)
        script = "\n".join([
            'for n in a b c d; do sec="$(uci add system led)"; uci -q set "system.$sec.sysfs=old_$n"; done',
            "uci commit system",
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"',
            "unset -f ark_led_apply_preset 2>/dev/null || true",
            "get_active_online_wan_dev() { echo wan; }",
            "get_internet_led_sysfs() { return 1; }",
            "get_internet_alert_led_sysfs() { return 1; }",
            "set_led_preset default",
        ])
        res = self.sb.run_sh(script)
        self.assertEqual(res.returncode, 0, res.stderr)

        show = self.sb.run_sh("uci -q show system").stdout
        led_lines = [ln for ln in show.splitlines() if ln.endswith("=led")]
        self.assertEqual(led_lines, [], f"Anonymous @led sections survived default reset: {show}")

    def test_03_l5b_p0_203_get_led_hardware_info_discrete_rgb_trio_suffix_g(self):
        led_base = self.root / "sys/class/leds"
        for name in ("status_r", "status_g", "status_b", "power"):
            d = led_base / name
            d.mkdir(parents=True, exist_ok=True)
            (d / "trigger").write_text("[none] heartbeat\n", encoding="utf-8")
            (d / "brightness").write_text("0\n", encoding="utf-8")

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'get_active_online_wan_dev() { echo eth0; }\n'
            'get_led_hardware_info\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertTrue(data["has_rgb"])
        self.assertEqual(data["rgb_trio_r"], "status_r")
        led_ids = [item["sysfs"] for item in data["leds"]]
        self.assertIn("status_r", led_ids)
        self.assertIn("power", led_ids)
        self.assertNotIn("status_g", led_ids, "status_g should be hidden as part of discrete RGB trio")
        self.assertNotIn("status_b", led_ids, "status_b should be hidden as part of discrete RGB trio")

        # Negative case: remove status_g (only status_r + status_b remain) -> must NOT detect RGB trio!
        shutil.rmtree(led_base / "status_g")
        res2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'get_active_online_wan_dev() { echo eth0; }\n'
            'get_led_hardware_info\n'
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        data2 = json.loads(res2.stdout)
        self.assertFalse(data2["has_rgb"], "Without *_g LED, *_r/*_b alone must NOT be misdetected as RGB trio")

    def test_04_l5b_p0_204_set_led_rgb_color_canonical_uci_and_active_checks(self):
        # Part A: Fallback path with GRB multi_index must store canonical R/G/B in UCI
        # and write GRB order only to sysfs multi_intensity
        rgb_dir = self.root / "sys/class/leds/rgb:status"
        rgb_dir.mkdir(parents=True, exist_ok=True)
        (rgb_dir / "multi_index").write_text("green red blue\n", encoding="utf-8")
        (rgb_dir / "multi_intensity").write_text("0 0 0\n", encoding="utf-8")

        res_fb = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'unset -f ark_led_apply_preset 2>/dev/null || true\n'
            'get_active_online_wan_dev() { echo eth0; }\n'
            'set_led_rgb_color "#FF4010"\n'
        )
        self.assertEqual(res_fb.returncode, 0, res_fb.stderr)
        fb_json = json.loads(res_fb.stdout)
        self.assertTrue(fb_json["success"])
        self.assertEqual((fb_json["r"], fb_json["g"], fb_json["b"]), (255, 64, 16))
        self.assertEqual(fb_json["hw_intensity"], "64 255 16")
        self.assertEqual((rgb_dir / "multi_intensity").read_text(encoding="utf-8").strip(), "64 255 16")
        # UCI must be canonical semantic RGB (NO double permutation!)
        self.assertEqual(self.sb.uci_get("system.led_status.color_red"), "255")
        self.assertEqual(self.sb.uci_get("system.led_status.color_green"), "64")
        self.assertEqual(self.sb.uci_get("system.led_status.color_blue"), "16")

        # Part B: Active path must propagate failure from ark_led_apply_preset
        res_fail = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'ark_led_apply_preset() { return 1; }\n'
            'set_led_rgb_color "#112233"\n'
        )
        self.assertNotEqual(res_fail.returncode, 0, "Failed ark_led_apply_preset must not return 0")
        fail_json = json.loads(res_fail.stdout)
        self.assertFalse(fail_json["success"])
        self.assertEqual(fail_json.get("error"), "apply_preset_failed")

        # Part C: Active path must JSON-escape cur_eff and cur_spd
        self.sb.uci_set("system.led_status=led")
        self.sb.uci_set('system.led_status.effect=breathe"quoted\\eff')
        self.sb.uci_set('system.led_status.speed=fast"spd')
        res_ok = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'ark_led_apply_preset() { return 0; }\n'
            'ark_led_set_speed() { return 0; }\n'
            'set_led_rgb_color "#112233"\n'
        )
        self.assertEqual(res_ok.returncode, 0, res_ok.stderr)
        ok_json = json.loads(res_ok.stdout)
        self.assertTrue(ok_json["success"])
        self.assertEqual(ok_json["effect"], 'breathe"quoted\\eff')
        self.assertEqual(ok_json["speed"], 'fast"spd')

    def test_05_l5b_p0_205_auto_tune_uses_ark_has_active_device_limits(self):
        # Disable sandbox default sqm/mwan3 so auto_tune reaches the device-limits check
        (Path(self.sb.etc_config) / "sqm").write_text("", encoding="utf-8")
        (Path(self.sb.etc_config) / "mwan3").write_text("", encoding="utf-8")
        # Active device limit using real schema (limit_enabled=1 + limit_down/limit_up, NO dl_kbps/ul_kbps)
        self.sb.uci_set("equipe_devices.device_AABBCCDDEEFF=device")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEEFF.limit_enabled=1")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEEFF.limit_down=5000")
        self.sb.uci_set("equipe_devices.device_AABBCCDDEEFF.limit_up=1000")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")

        stub_env = (
            '. "$ARK_LIB_DIR/modules/system_hardware_leds.sh"\n'
            'detect_hardware_silicon_profile() {\n'
            '  silicon_cpu_cores=4; silicon_ram_mb=512; silicon_hw_offload_capable=1\n'
            '  silicon_hw_offload_reason="PPE"; silicon_multicore=0; silicon_soc_family="mt7981"\n'
            '  silicon_model="TestRouter"; silicon_is_low_ram=0; silicon_conntrack_max=32768\n'
            '  silicon_wed_supported=0; silicon_wed_active=0\n'
            '}\n'
            'ark_is_hub_mode() { return 1; }\n'
            'ark_is_satellite_or_ap() { return 1; }\n'
            'ark_qsdk_ecm_owns_offload() { return 1; }\n'
            'system_hardware_auto_tune\n'
        )
        res = self.sb.run_sh(stub_env)
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")
        self.assertIn("Limites de banda por dispositivo ativos", res.stdout)

        # Now disable device limit -> flow_offloading should be enabled
        self.sb.uci_set("equipe_devices.device_AABBCCDDEEFF.limit_enabled=0")
        res2 = self.sb.run_sh(stub_env)
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")


class TestOnda2StorageWol(unittest.TestCase):
    """L5B-P0-209."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        _make_exec(self.root / "etc/init.d/ksmbd", "#!/bin/sh\nexit 0\n")

    def tearDown(self):
        self.sb.cleanup()

    def test_06_l5b_p0_209_wol_save_preserves_legacy_section_and_ksmbd_user_disabled(self):
        mac = "AA:BB:CC:DD:EE:FF"
        suf = "aabbccddeeff"
        self.sb.uci_set(f"equipe_devices.dev_{suf}=device")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.mac={mac}")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.name=LegacyPC")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.limit_enabled=1")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.limit_down=15000")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.limit_up=5000")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.ipv6_allowed=1")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.wol_favorite=1")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.wol_enabled=1")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.wol_mac={mac}")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.wol_ip=192.168.1.50")
        self.sb.uci_set(f"equipe_devices.dev_{suf}.wol_iface=br-lan")

        res = self.sb.run_control("wol-target-save", mac, "PC Gamer", "192.168.1.50", "br-lan")
        self.assertEqual(res.returncode, 0, res.stderr)

        # Non-WoL keys on legacy dev_${suf} MUST be preserved!
        self.assertEqual(self.sb.uci_get(f"equipe_devices.dev_{suf}.limit_enabled"), "1")
        self.assertEqual(self.sb.uci_get(f"equipe_devices.dev_{suf}.limit_down"), "15000")
        self.assertEqual(self.sb.uci_get(f"equipe_devices.dev_{suf}.limit_up"), "5000")
        self.assertEqual(self.sb.uci_get(f"equipe_devices.dev_{suf}.ipv6_allowed"), "1")
        self.assertEqual(self.sb.uci_get(f"equipe_devices.dev_{suf}.name"), "LegacyPC")
        # Legacy WoL keys on dev_${suf} MUST be deleted
        for key in ("wol_favorite", "wol_enabled", "wol_mac", "wol_ip", "wol_iface"):
            self.assertIsNone(self.sb.uci_get(f"equipe_devices.dev_{suf}.{key}"))
        # Canonical section must carry the saved WoL target
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEEFF.wol_favorite"), "1")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCCDDEEFF.wol_iface"), "br-lan")

        # ksmbd-control disable must persist user_disabled=1 (AL-ARK-021)
        r_dis = self.sb.run_control("ksmbd-control", "disable")
        self.assertEqual(r_dis.returncode, 0, r_dis.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.user_disabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.enabled"), "0")

        # ksmbd-control enable must clear user_disabled=0
        r_en = self.sb.run_control("ksmbd-control", "enable")
        self.assertEqual(r_en.returncode, 0, r_en.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.user_disabled"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.enabled"), "1")

        # ksmbd-control disable -> start must also flip user_disabled 1 -> 0
        self.assertEqual(self.sb.run_control("ksmbd-control", "disable").returncode, 0)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.user_disabled"), "1")
        self.assertEqual(self.sb.run_control("ksmbd-control", "start").returncode, 0)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ksmbd.user_disabled"), "0")


class TestOnda2Speedify(unittest.TestCase):
    """L5B-P0-213, L5B-P0-216."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_07_l5b_p0_213_clean_runtime_network_removes_all_adjacent_anonymous_sections(self):
        setup = "\n".join([
            "uci -q set network.speedify=interface",
            "uci -q set network.speedify.device=connectify0",
            # Two adjacent @device sections for connectify0 plus unrelated br-lan
            'd0="$(uci add network device)"; uci -q set "network.$d0.name=connectify0"',
            'd1="$(uci add network device)"; uci -q set "network.$d1.name=connectify0"',
            'd2="$(uci add network device)"; uci -q set "network.$d2.name=br-lan"',
            "uci commit network",
            # Two adjacent @zone sections for speedify
            'z0="$(uci add firewall zone)"; uci -q set "firewall.$z0.name=speedify"',
            'z1="$(uci add firewall zone)"; uci -q set "firewall.$z1.name=speedify"',
            # Two adjacent @forwarding sections: speedify->lan AND lan->speedify, plus unrelated lan->wan
            'f_keep="$(uci add firewall forwarding)"; uci -q set "firewall.$f_keep.src=lan"; uci -q set "firewall.$f_keep.dest=wan"',
            'f0="$(uci add firewall forwarding)"; uci -q set "firewall.$f0.src=speedify"; uci -q set "firewall.$f0.dest=lan"',
            'f1="$(uci add firewall forwarding)"; uci -q set "firewall.$f1.src=lan"; uci -q set "firewall.$f1.dest=speedify"',
            "uci commit firewall",
            '. "$ARK_LIB_DIR/common.sh"',
            '. "$ARK_LIB_DIR/modules/speedify.sh"',
            "speedify_clean_runtime_network",
        ])
        res = self.sb.run_sh(setup)
        self.assertEqual(res.returncode, 0, res.stderr)

        net_show = self.sb.run_sh("uci -q show network").stdout
        fw_show = self.sb.run_sh("uci -q show firewall").stdout

        self.assertNotIn("network.speedify", net_show)
        self.assertNotIn("name='connectify0'", net_show)
        self.assertIn("name='br-lan'", net_show)
        self.assertNotIn("name='speedify'", fw_show)
        self.assertNotIn("src='speedify'", fw_show)
        self.assertNotIn("dest='speedify'", fw_show, "Second adjacent @forwarding (lan->speedify) leaked as orphan!")
        # Unrelated lan->wan forwarding must remain intact
        self.assertIn("src='lan'", fw_show)
        self.assertIn("dest='wan'", fw_show)

    def test_08_l5b_p0_216_restore_wans_state_on_stop_and_uninstall(self):
        # Case 1: speedify_stop_runtime restores saved delegate/ipv6 (both concrete values and __unset__)
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.delegate=0")
        self.sb.uci_set("network.wan.ipv6=0")
        self.sb.uci_set("network.wan2=interface")
        self.sb.uci_set("network.wan2.proto=pppoe")
        self.sb.uci_set("network.wan2.delegate=0")
        self.sb.uci_set("network.wan2.ipv6=0")
        self.sb.uci_set("equipe_dashboard.speedify=feature")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan_delegate=1")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan_ipv6=auto")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan2_delegate=__unset__")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan2_ipv6=__unset__")

        res_stop = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/speedify.sh"\n'
            'speedify_stop_runtime ""\n'
        )
        self.assertEqual(res_stop.returncode, 0, res_stop.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.delegate"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.ipv6"), "auto")
        self.assertIsNone(self.sb.uci_get("network.wan2.delegate"))
        self.assertIsNone(self.sb.uci_get("network.wan2.ipv6"))
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.speedify.saved_wan_delegate"))

        # Case 2: speedify_uninstall restores saved_* BEFORE deleting equipe_dashboard.speedify
        self.sb.uci_set("network.wan.delegate=0")
        self.sb.uci_set("network.wan.ipv6=0")
        self.sb.uci_set("network.wan2.delegate=0")
        self.sb.uci_set("network.wan2.ipv6=0")
        self.sb.uci_set("equipe_dashboard.speedify=feature")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan_delegate=1")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan_ipv6=1")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan2_delegate=__unset__")
        self.sb.uci_set("equipe_dashboard.speedify.saved_wan2_ipv6=__unset__")

        res_uninst = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/speedify.sh"\n'
            'speedify_uninstall\n'
        )
        self.assertEqual(res_uninst.returncode, 0, res_uninst.stderr)
        self.assertIn("uninstalled", res_uninst.stdout)
        self.assertEqual(self.sb.uci_get("network.wan.delegate"), "1")
        self.assertEqual(self.sb.uci_get("network.wan.ipv6"), "1")
        self.assertIsNone(self.sb.uci_get("network.wan2.delegate"))
        self.assertIsNone(self.sb.uci_get("network.wan2.ipv6"))
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.speedify"))


class TestOnda2Starlink(unittest.TestCase):
    """L6B-P0-04, L5B-P0-301, L5B-P0-310."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_09_l6b_p0_04_email_interval_zero_accepted_and_disables_periodic_schedule(self):
        # Seed existing interval=24 and a crontab entry for starlink-telemetry-mailer
        self.sb.uci_set("starlink_telemetry.global=starlink_telemetry")
        self.sb.uci_set("starlink_telemetry.email=email")
        self.sb.uci_set("starlink_telemetry.email.enabled=1")
        self.sb.uci_set("starlink_telemetry.email.email_interval=24")
        cron_file = self.root / "etc/crontabs/root"
        cron_file.parent.mkdir(parents=True, exist_ok=True)
        cron_file.write_text(
            "*/5 * * * * /usr/sbin/ark-doctor\n"
            "0 * * * * /usr/sbin/starlink-telemetry-mailer check-and-send\n",
            encoding="utf-8",
        )

        # Save email_interval=0 ("Desativado")
        r_set = self.sb.run_control("starlink-telemetry-config-set", "email_interval=0")
        self.assertEqual(r_set.returncode, 0, r_set.stderr)
        self.assertEqual(self.sb.uci_get("starlink_telemetry.email.email_interval"), "0")

        # Config-get must report email_interval: 0
        r_get = self.sb.run_control("starlink-telemetry-config-get")
        self.assertEqual(r_get.returncode, 0, r_get.stderr)
        cfg = json.loads(r_get.stdout)
        self.assertEqual(cfg["email_interval"], 0)

        # Cron entry for starlink-telemetry-mailer must be removed while other jobs stay
        cron_after = cron_file.read_text(encoding="utf-8")
        self.assertNotIn("starlink-telemetry-mailer", cron_after)
        self.assertIn("ark-doctor", cron_after)

        # Mailer check-and-send must NOT dispatch email when email_interval=0
        sent_marker = self.root / "tmp/mail_sent.marker"
        _make_exec(Path(self.sb.bin_dir) / "curl", f"#!/bin/sh\ntouch '{sent_marker}'\necho '{{\"id\":\"bad\"}}'\n")
        mailer_path = Path(REPO_DIR) / "root/usr/sbin/starlink-telemetry-mailer"
        r_chk = self.sb.run_sh(f'sh "{mailer_path}" check-and-send')
        self.assertEqual(r_chk.returncode, 0, r_chk.stderr)
        self.assertIn("email_interval=0", r_chk.stderr)
        self.assertFalse(sent_marker.exists(), "Periodic email must NOT fire when email_interval=0")

        # Out-of-range email_interval must fail explicitly with exit 2 (not silently return ok)
        r_bad = self.sb.run_control("starlink-telemetry-config-set", "email_interval=99999")
        self.assertEqual(r_bad.returncode, 2)
        self.assertEqual(self.sb.uci_get("starlink_telemetry.email.email_interval"), "0")

    def test_10_l5b_p0_301_probe_starlink_grpc_real_schema_and_no_fabrication(self):
        daemon_path = Path(REPO_DIR) / "root/usr/sbin/starlink-telemetry-daemon"
        helper_path = self.root / "usr/libexec/ark-starlink-telemetry"
        payload_file = self.root / "tmp/dish_payload.json"
        payload_file.parent.mkdir(parents=True, exist_ok=True)

        # Mock ping succeeding for 192.168.100.1 and helper echoing payload_file
        _make_exec(Path(self.sb.bin_dir) / "ping", "#!/bin/sh\nexit 0\n")
        _make_exec(helper_path, f'#!/bin/sh\ncat "{payload_file}"\n')

        def run_probe(payload_dict: dict) -> subprocess.CompletedProcess:
            payload_file.write_text(json.dumps(payload_dict), encoding="utf-8")
            return self.sb.run_sh(
                f'ARK_STARLINK_DAEMON_LIB_ONLY=1 . "{daemon_path}"\n'
                'probe_starlink_grpc "9201" "eth0" "wan"\n'
            )

        # A: Real starlink-dish schema (drop_rate already %, fraction_obstructed in 0..1)
        r_real = run_probe({
            "state": "CONNECTED",
            "latency_ms": 34.6,
            "drop_rate": 0.5,
            "fraction_obstructed": 0.025,
        })
        self.assertEqual(r_real.returncode, 0, r_real.stderr)
        self.assertEqual(r_real.stdout.strip(), "UP|34.60|0.50|2.50|OK")

        # B: Real schema with zero drop_rate and scientific notation obstruction
        r_zero = run_probe({
            "state": "CONNECTED",
            "latency_ms": 19.2,
            "drop_rate": 0,
            "fraction_obstructed": 1.5e-02,
        })
        self.assertEqual(r_zero.returncode, 0, r_zero.stderr)
        self.assertEqual(r_zero.stdout.strip(), "UP|19.20|0.00|1.50|OK")

        # C: Legacy protobuf aliases fallback (pop_ping_drop_rate in 0..1 -> %)
        r_leg = run_probe({
            "state": "CONNECTED",
            "pop_ping_latency_ms": 41.5,
            "pop_ping_drop_rate": 0.25,
            "fraction_obstructed": 0.1,
        })
        self.assertEqual(r_leg.returncode, 0, r_leg.stderr)
        self.assertEqual(r_leg.stdout.strip(), "UP|41.50|25.00|10.00|OK")

        # D: Missing metric fields -> MUST fail (rc != 0) and NEVER fabricate 25.0 ms / 0.00%
        r_miss = run_probe({"state": "CONNECTED"})
        self.assertNotEqual(r_miss.returncode, 0, "Missing metrics must fail instead of fabricating 25.0 ms")
        self.assertEqual(r_miss.stdout.strip(), "")

        # E: Partial payload missing drop_rate -> MUST fail instead of fabricating 0.00%
        r_part = run_probe({"state": "CONNECTED", "latency_ms": 30.0, "fraction_obstructed": 0.01})
        self.assertNotEqual(r_part.returncode, 0)
        self.assertEqual(r_part.stdout.strip(), "")

    def test_11_l5b_p0_310_mailer_mime_wrap_76_and_posix_fallbacks_without_ucode(self):
        mailer_path = Path(REPO_DIR) / "root/usr/sbin/starlink-telemetry-mailer"

        # Seed telemetry CSV with > 300 varied rows so gzipped base64 easily exceeds 998 octets
        ram_dir = self.root / "tmp/starlink_telemetry"
        ram_dir.mkdir(parents=True, exist_ok=True)
        rows = [
            "timestamp_epoch,iso_time,wan1_state,wan1_lat_ms,wan1_loss_pct,wan1_obstr_pct,wan1_alerts,"
            "wan2_state,wan2_lat_ms,wan2_loss_pct,wan2_obstr_pct,wan2_alerts,saved_by_wan1,saved_by_wan2,simultaneous_loss"
        ]
        for i in range(400):
            ts = 1765000000 + i
            lat1 = f"{22.0 + ((i * 7) % 19) * 0.37:.2f}"
            lat2 = f"{28.0 + ((i * 11) % 23) * 0.41:.2f}"
            loss1 = "20.00" if i % 37 == 0 else "0.00"
            loss2 = "18.50" if i % 53 == 0 else "0.00"
            rows.append(
                f"{ts},2026-12-06T15:{(i // 60) % 60:02d}:{i % 60:02d}Z,"
                f"UP,{lat1},{loss1},0.50,OK,UP,{lat2},{loss2},1.25,OK,0,0,0"
            )
        csv_text = "\n".join(rows) + "\n"
        (ram_dir / "active_20261206_15.csv").write_text(csv_text, encoding="utf-8")

        # CA bundle for strict TLS check in ensure_msmtprc
        ca_file = self.root / "etc/ssl/certs/ca-certificates.crt"
        ca_file.parent.mkdir(parents=True, exist_ok=True)
        ca_file.write_text("-----BEGIN CERTIFICATE-----\nDUMMY\n-----END CERTIFICATE-----\n", encoding="utf-8")

        # UCI config for SMTP
        self.sb.uci_set("starlink_telemetry.email=email")
        self.sb.uci_set("starlink_telemetry.email.enabled=1")
        self.sb.uci_set("starlink_telemetry.email.provider=smtp")
        self.sb.uci_set("starlink_telemetry.email.email_to=ops@example.com")
        self.sb.uci_set("starlink_telemetry.email.email_from=router@example.com")
        self.sb.uci_set("starlink_telemetry.email.attach_csv=1")
        self.sb.uci_set("starlink_telemetry.email.smtp_server=smtp.example.com")
        self.sb.uci_set("starlink_telemetry.email.smtp_port=587")
        self.sb.uci_set("starlink_telemetry.email.smtp_tls=1")
        self.sb.uci_set("starlink_telemetry.email.smtp_user=router@example.com")
        self.sb.uci_set("starlink_telemetry.email.smtp_pass=secretpass")

        captured_eml = self.root / "tmp/captured_smtp.eml"
        captured_json = self.root / "tmp/captured_resend.json"

        # Build isolated PATH WITHOUT ucode and WITHOUT python3 (OpenWrt 19.07-21.02 simulation!)
        posix_bin = self.root / "posix_bin_no_ucode"
        _link_cmds(
            posix_bin,
            ["sh", "awk", "sed", "grep", "cut", "tr", "cat", "rm", "mkdir", "chmod",
             "date", "gzip", "zcat", "base64", "fold", "openssl", "hexdump", "head", "tail"],
        )
        # Symlink sandbox uci & jsonfilter & logger
        for tool in ("uci", "jsonfilter", "logger"):
            src = Path(self.sb.bin_dir) / tool
            if src.exists():
                os.symlink(src, posix_bin / tool)

        # Mock msmtp capturing raw MIME stdin
        _make_exec(posix_bin / "msmtp", f'#!/bin/sh\ncat > "{captured_eml}"\nexit 0\n')
        # Mock curl capturing -d @<json_file>
        _make_exec(
            posix_bin / "curl",
            f'#!/bin/sh\n'
            f'while [ $# -gt 0 ]; do\n'
            f'  if [ "$1" = "-d" ]; then\n'
            f'    shift\n'
            f'    src="${{1#@}}"\n'
            f'    cat "$src" > "{captured_json}"\n'
            f'  fi\n'
            f'  shift\n'
            f'done\n'
            f'printf \'{{"id":"resend_msg_42"}}\\n\'\n'
            f'exit 0\n',
        )

        def run_mailer_with_path(path_dir: Path) -> subprocess.CompletedProcess:
            env = {
                "PATH": str(path_dir),
                "ARK_ROOT": str(self.root),
                "UCI_CONFIG_DIR": self.sb.etc_config,
                "HOME": str(self.root),
            }
            return subprocess.run(
                ["/bin/sh", str(mailer_path), "send-test"],
                env=env,
                capture_output=True,
                text=True,
                timeout=20,
            )

        def assert_valid_mime_b64(eml_path: Path) -> None:
            eml = eml_path.read_text(encoding="utf-8")
            marker = "Content-Transfer-Encoding: base64"
            self.assertIn(marker, eml)
            after_marker = eml.split(marker, 1)[1]
            # Attachment body starts after first blank line, ends before next MIME boundary "--ARK_BOUNDARY_"
            body_part = after_marker.split("\n\n", 1)[1]
            b64_part = body_part.split("\n--ARK_BOUNDARY_", 1)[0]
            b64_lines = [ln for ln in b64_part.splitlines() if ln.strip()]
            self.assertGreater(len(b64_lines), 15, "Base64 payload must span > 15 wrapped lines (> 1 KB)")
            for idx, ln in enumerate(b64_lines):
                self.assertLessEqual(len(ln), 76, f"RFC 2045 line {idx} exceeds 76 chars: len={len(ln)}")
                if idx < len(b64_lines) - 1:
                    self.assertEqual(len(ln), 76, f"Non-final base64 line {idx} expected 76 chars, got {len(ln)}")
            raw_gz = base64.b64decode("".join(b64_lines))
            decoded_csv = gzip.decompress(raw_gz).decode("utf-8")
            self.assertEqual(decoded_csv, csv_text)

        # Subtest A: SMTP without ucode (uses base64 + fold -w 76)
        r_smtp_a = run_mailer_with_path(posix_bin)
        self.assertEqual(r_smtp_a.returncode, 0, r_smtp_a.stderr)
        assert_valid_mime_b64(captured_eml)

        # Subtest B: SMTP without ucode, without base64, without fold -> openssl base64 + awk wrap!
        captured_eml.unlink()
        (posix_bin / "base64").unlink()
        (posix_bin / "fold").unlink()
        r_smtp_b = run_mailer_with_path(posix_bin)
        self.assertEqual(r_smtp_b.returncode, 0, r_smtp_b.stderr)
        assert_valid_mime_b64(captured_eml)

        # Subtest C: Resend API without ucode AND without python3 -> pure POSIX awk JSON escape + openssl base64!
        self.sb.uci_set("starlink_telemetry.email.provider=resend")
        self.sb.uci_set("starlink_telemetry.email.resend_api_key=re_live_test_999")
        self.sb.uci_set('starlink_telemetry.email.email_from=ARK "Router" \\Ops <noreply@example.com>')
        r_resend = run_mailer_with_path(posix_bin)
        self.assertEqual(r_resend.returncode, 0, r_resend.stderr)
        self.assertTrue(captured_json.exists(), "curl mock did not receive Resend JSON payload")
        payload = json.loads(captured_json.read_text(encoding="utf-8"))
        self.assertEqual(payload["from"], 'ARK "Router" \\Ops <noreply@example.com>')
        self.assertEqual(payload["to"], ["ops@example.com"])
        self.assertIn("ARK Router", payload["subject"])
        self.assertIn("<!DOCTYPE html>", payload["html"])
        self.assertEqual(len(payload["attachments"]), 1)
        att_bytes = base64.b64decode(payload["attachments"][0]["content"])
        self.assertEqual(gzip.decompress(att_bytes).decode("utf-8"), csv_text)

        # Subtest D: Stock OpenWrt 19.07.10 simulation (NO ucode, NO base64, NO openssl, NO python3, NO fold -> hexdump+awk!)
        (posix_bin / "openssl").unlink()
        captured_json.unlink()
        r_resend_hd = run_mailer_with_path(posix_bin)
        self.assertEqual(r_resend_hd.returncode, 0, r_resend_hd.stderr)
        payload_hd = json.loads(captured_json.read_text(encoding="utf-8"))
        self.assertEqual(payload_hd["from"], 'ARK "Router" \\Ops <noreply@example.com>')
        self.assertEqual(gzip.decompress(base64.b64decode(payload_hd["attachments"][0]["content"])).decode("utf-8"), csv_text)

        self.sb.uci_set("starlink_telemetry.email.provider=smtp")
        captured_eml.unlink()
        r_smtp_hd = run_mailer_with_path(posix_bin)
        self.assertEqual(r_smtp_hd.returncode, 0, r_smtp_hd.stderr)
        assert_valid_mime_b64(captured_eml)

        # Subtest E: SMTP + Resend with ONLY python3 encoder (no ucode, no base64, no openssl, no hexdump)
        (posix_bin / "hexdump").unlink()
        os.symlink(sys.executable, posix_bin / "python3")
        self.sb.uci_set("starlink_telemetry.email.provider=resend")
        captured_json.unlink()
        r_resend_py = run_mailer_with_path(posix_bin)
        self.assertEqual(r_resend_py.returncode, 0, r_resend_py.stderr)
        payload_py = json.loads(captured_json.read_text(encoding="utf-8"))
        self.assertEqual(payload_py["from"], 'ARK "Router" \\Ops <noreply@example.com>')
        self.assertEqual(gzip.decompress(base64.b64decode(payload_py["attachments"][0]["content"])).decode("utf-8"), csv_text)

        self.sb.uci_set("starlink_telemetry.email.provider=smtp")
        captured_eml.unlink()
        r_smtp_py = run_mailer_with_path(posix_bin)
        self.assertEqual(r_smtp_py.returncode, 0, r_smtp_py.stderr)
        assert_valid_mime_b64(captured_eml)

        # Subtest F: Verify ucode branch in script uses ARGV[0] (no shell interpolation) and 76-char wrap
        mailer_src = mailer_path.read_text(encoding="utf-8")
        self.assertNotIn('fs.readfile("\'"$attach_path"\'")', mailer_src)
        self.assertIn("fs.readfile(ARGV[0])", mailer_src)
        self.assertIn("fold -w 76", mailer_src)
        self.assertIn("hexdump -v -e", mailer_src)


if __name__ == "__main__":
    unittest.main()
