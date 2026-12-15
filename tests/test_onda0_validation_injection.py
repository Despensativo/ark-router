import json
import os
import stat
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_harness import REPO_DIR, RouterSandbox

REPO = Path(REPO_DIR)


class TestOnda0ValidationAndInjection(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_validation_sh_crlf_octal_ipv6_and_helpers(self):
        """L1-P0-103: validation.sh rejeita \\n/\\r, IPv4 octal, IPv6 invalido e expõe validadores seguros."""
        script = r"""
. "$ARK_LIB_DIR/validation.sh"
nl='
'
# Multiline injection must fail everywhere
valid_mac "AA:BB:CC:DD:EE:FF${nl}evil" && exit 10
valid_mac_anycase "aa:bb:cc:dd:ee:ff${nl}evil" && exit 11
valid_ipv4 "192.168.1.1${nl}evil" && exit 12
valid_ipv6 "2001:db8::1${nl}evil" && exit 13
valid_cidr4_or_ipv4 "192.168.1.0/24${nl}evil" && exit 14
valid_cidr6_or_ipv6 "2001:db8::/64${nl}evil" && exit 15
valid_uint_range "10${nl}evil" 0 100 && exit 16

# Octal IPv4 must fail
valid_ipv4 "0177.0.0.1" && exit 20
valid_ipv4 "192.168.01.1" && exit 21
valid_ipv4 "192.168.1.0" || exit 22
valid_ipv4 "0.0.0.0" || exit 23

# RFC 4291 IPv6 validation
valid_ipv6 ":::" && exit 30
valid_ipv6 "1::2::3" && exit 31
valid_ipv6 "1:2:3" && exit 32
valid_ipv6 ":1:2:3:4:5:6:7" && exit 33
valid_ipv6 "1:2:3:4:5:6:7:" && exit 34
valid_ipv6 "1:2:3:4:5:6:7:8:9" && exit 35
valid_ipv6 "::1" || exit 36
valid_ipv6 "fe80::1" || exit 37
valid_ipv6 "2001:db8:0:0:0:0:2:1" || exit 38
valid_ipv6 "::ffff:192.168.1.1" || exit 39
valid_ipv6 "::" || exit 40

# New centralized validators
valid_theme_name "ark" || exit 50
valid_theme_name "bootstrap" || exit 51
valid_theme_name "../../../etc" && exit 52
valid_theme_name "resources" && exit 53
valid_theme_name "cgi-bin" && exit 54
valid_theme_name "ark${nl}evil" && exit 55

valid_wan_port "lan4" || exit 60
valid_wan_port "eth1" || exit 61
valid_wan_port "lan1;rm -rf /" && exit 62
valid_wan_port "eth0$(id)" && exit 63

valid_sqm_opts "diffserv4 nat dual-srchost memlimit 32Mb" || exit 70
valid_sqm_opts "diffserv4;id" && exit 71
valid_sqm_opts 'diffserv4 $(id)' && exit 72
valid_sqm_opts "diffserv4*" && exit 73

valid_int_range "-16" -64 256 || exit 80
valid_int_range "44" -64 256 || exit 81
valid_int_range "999" -64 256 && exit 82
valid_int_range "10;evil" -64 256 && exit 83
echo OK
"""
        r = self.sb.run_sh(script)
        self.assertEqual(r.returncode, 0, f"rc={r.returncode} stdout={r.stdout} stderr={r.stderr}")
        self.assertIn("OK", r.stdout)

    def test_02_theme_traversal_and_wan2_port_validation(self):
        """L2-P0-306, L5A-P0-205, L5A-P0-208: theme traversal bloqueado em ezsetup e ark-firewall-guard; wan2_port estrito."""
        # Create fake static dirs in sandbox
        (self.root / "www/luci-static/ark").mkdir(parents=True, exist_ok=True)
        (self.root / "www/luci-static/resources").mkdir(parents=True, exist_ok=True)
        (self.root / "etc").mkdir(parents=True, exist_ok=True)

        # ezsetup theme must reject traversal and reserved dirs
        r_trav = self.sb.run_control("theme", "../../../etc")
        self.assertNotEqual(r_trav.returncode, 0, "theme traversal deveria falhar")
        r_res = self.sb.run_control("theme", "resources")
        self.assertNotEqual(r_res.returncode, 0, "theme resources deveria falhar")

        # ark-firewall-guard must reject traversal in user_theme
        self.sb.uci_set("equipe_dashboard.main.theme_customized=1")
        self.sb.uci_set("equipe_dashboard.main.user_theme=../../../etc")
        self.sb.uci_set("luci.main.mediaurlbase=/luci-static/ark")
        self.sb.run_sh(
            'uci commit equipe_dashboard; uci commit luci\n'
            f'. "{REPO}/root/etc/init.d/ark-firewall-guard"\n'
            'boot\n'
        )
        media = self.sb.uci_get("luci.main.mediaurlbase")
        self.assertNotIn("..", media, f"ark-firewall-guard aplicou traversal: {media}")

        # ez-setup-save wan2_port must reject shell metacharacters
        r_port = self.sb.run_control("ez-setup-save", "wan2_port=lan1;touch /tmp/pwn")
        self.assertNotEqual(r_port.returncode, 0, "wan2_port com ; deveria falhar")

    def test_03_sqm_save_v2_validates_fields_7_to_10(self):
        """L2-P0-206: sqm-save-v2 rejeita linklayer/overhead/qdisc_opts maliciosos."""
        (self.root / "etc/config/sqm").write_text(
            "config queue 'wan1'\n\toption enabled '0'\n\toption interface 'wan'\n",
            encoding="utf-8",
        )
        # Bad linklayer
        r1 = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|wan|1|100000|50000|badlayer|44||")
        self.assertNotEqual(r1.returncode, 0, "linklayer invalido deveria falhar")
        # Bad overhead
        r2 = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|wan|1|100000|50000|ethernet|9999||")
        self.assertNotEqual(r2.returncode, 0, "overhead fora do intervalo deveria falhar")
        # Shell injection in eqdisc_opts / iqdisc_opts
        r3 = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|wan|1|100000|50000|ethernet|44|diffserv4;id|")
        self.assertNotEqual(r3.returncode, 0, "eqdisc_opts com ; deveria falhar")
        r4 = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|wan|1|100000|50000|ethernet|44||besteffort $(id)")
        self.assertNotEqual(r4.returncode, 0, "iqdisc_opts com $() deveria falhar")

    def test_04_wifi_ere_glob_injection_and_mesh_satellite_validation(self):
        """L4-P0-01, L4-P0-02, L4-P0-43, L4-P0-47: wifi-delete/toggle/settings sem glob/ERE, mesh_id escapado, satellite validado."""
        # wifi-delete with '*' must NOT wipe default_radio0
        self.sb.run_sh("uci set wireless.default_radio0=wifi-iface; uci set wireless.default_radio0.mode=ap; uci commit wireless")
        r_del = self.sb.run_control("wifi-delete", "*")
        self.assertNotEqual(r_del.returncode, 0, "wifi-delete '*' deveria falhar")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.mode"), "ap")

        # wifi-toggle with ERE '.*' must fail
        r_tog = self.sb.run_control("wifi-toggle", ".*", "0")
        self.assertNotEqual(r_tog.returncode, 0, "wifi-toggle '.*' deveria falhar")

        # wifi-settings with ERE '.*' must fail
        r_set = self.sb.run_control("wifi-settings", ".*", "ssid=Pwn")
        self.assertNotEqual(r_set.returncode, 0, "wifi-settings '.*' deveria falhar")

        # wifi-roaming-status must escape quotes in mesh_id
        self.sb.run_sh(
            "uci set wireless.extra_mesh_r1=wifi-iface\n"
            "uci set wireless.extra_mesh_r1.mode=mesh\n"
            'uci set wireless.extra_mesh_r1.mesh_id=\'bad"mesh\'\n'
            "uci commit wireless\n"
        )
        r_st = self.sb.run_control("wifi-roaming-status")
        self.assertEqual(r_st.returncode, 0, r_st.stderr)
        data = json.loads(r_st.stdout)
        self.assertEqual(data["mesh_id"], 'bad"mesh')

        # wifi-mesh-satellite-apply must reject invalid master_ip and glob in sat_dns
        r_sat1 = self.sb.run_control("wifi-mesh-satellite-apply", "not-an-ip", "static", "192.168.1.2")
        self.assertNotEqual(r_sat1.returncode, 0, "master_ip invalido deveria falhar")
        r_sat2 = self.sb.run_control(
            "wifi-mesh-satellite-apply", "192.168.1.1", "static", "192.168.1.2",
            "0", "ark-mesh", "", "", "", "", "", "a1b2", "255.255.255.0", "/*"
        )
        self.assertNotEqual(r_sat2.returncode, 0, "sat_dns com glob /* deveria falhar")

    def test_05_doctor_no_printf_b_truncation(self):
        """L4-P0-79: doctor.sh nao interpreta \\c ou escapes via printf '%b' no log."""
        doc_txt = (REPO / "root/usr/lib/ark/modules/doctor.sh").read_text(encoding="utf-8")
        self.assertNotIn("printf '%b' \"$log_details\"", doc_txt)
        # Functional check: SSID with \c must not truncate subsequent log lines
        self.sb.run_sh(r"""
uci set wireless.default_radio0.ssid='Evil\cTruncate'
uci commit wireless
""")
        r = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/doctor.sh"
_ark_nl='
'
log_details="  [WARN] Check1: Evil\cTruncate${_ark_nl}  [FAIL] Check2: AfterLine${_ark_nl}"
out="$(printf '%s' "$log_details")"
printf '%s' "$out"
""")
        self.assertIn("AfterLine", r.stdout)

    def test_06_vpn_lan_cidr_no_eval_and_exact_netmask(self):
        """L5A-P0-07: ark_vpn_lan_cidr sem eval $(ipcalc.sh) e com mascara arbitraria exata (/22, /25, /30)."""
        vpn_txt = (REPO / "root/usr/lib/ark/modules/vpn.sh").read_text(encoding="utf-8")
        self.assertNotIn('eval "$(ipcalc.sh', vpn_txt)

        # Test /22 (255.255.252.0), /25 (255.255.255.128), /30 (255.255.255.252) and injection rejection
        r = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/modules/vpn.sh"
uci set network.lan.ipaddr='192.168.75.130'
uci set network.lan.netmask='255.255.252.0'
uci commit network
c1="$(ark_vpn_lan_cidr)"
uci set network.lan.ipaddr='10.20.30.193'
uci set network.lan.netmask='255.255.255.128'
uci commit network
c2="$(ark_vpn_lan_cidr)"
uci set network.lan.ipaddr='172.16.0.6'
uci set network.lan.netmask='255.255.255.252'
uci commit network
c3="$(ark_vpn_lan_cidr)"
uci set network.lan.ipaddr='192.168.1.1;touch /tmp/pwn'
uci set network.lan.netmask='255.255.255.0'
uci commit network
if ark_vpn_lan_cidr >/dev/null 2>&1; then
  echo "INJECTION_PASSED"
  exit 1
fi
printf '%s|%s|%s\n' "$c1" "$c2" "$c3"
""")
        self.assertEqual(r.returncode, 0, f"rc={r.returncode} out={r.stdout} err={r.stderr}")
        self.assertEqual(r.stdout.strip(), "192.168.72.0/22|10.20.30.128/25|172.16.0.4/30")

    def test_07_devices_limits_parental_yaml_fingerprints_and_json_escape(self):
        """L5A-P0-303..307: validacao em apply_limits, AdGuard YAML exato/0600/sem newline, fingerprints sem traversal, JSON escapado."""
        # 1. Poisoned IP in dhcp.leases must NOT be interpolated into apply_limits.sh or nft
        (self.root / "tmp/dhcp.leases").write_text(
            "1700000000 aa:bb:cc:dd:ee:01 192.168.1.50;touch_/tmp/pwn evilhost *\n",
            encoding="utf-8",
        )
        self.sb.run_sh(r"""
uci set equipe_devices.device_aabbccddee01=device
uci set equipe_devices.device_aabbccddee01.mac='AA:BB:CC:DD:EE:01'
uci set equipe_devices.device_aabbccddee01.limit_enabled='1'
uci set equipe_devices.device_aabbccddee01.limit_down='10'
uci set equipe_devices.device_aabbccddee01.limit_up='5'
uci commit equipe_devices
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/devices.sh"
apply_device_bandwidth_limits_fw3
apply_device_bandwidth_limits
""")
        fw3_sh = self.root / "etc/ark/apply_limits.sh"
        if fw3_sh.exists():
            self.assertNotIn("touch_/tmp/pwn", fw3_sh.read_text(encoding="utf-8"))
        nft_f = self.root / "tmp/ark_device_limits.nft"
        if nft_f.exists():
            self.assertNotIn("touch_/tmp/pwn", nft_f.read_text(encoding="utf-8"))

        # 2. AdGuard YAML parental: exact IP match (.1 must NOT delete .10), newline stripped, chmod 600
        agh_dir = self.root / "etc/adguardhome"
        agh_dir.mkdir(parents=True, exist_ok=True)
        agh_yaml = agh_dir / "adguardhome.yaml"
        agh_yaml.write_text(
            'clients:\n'
            '  persistent:\n'
            '    - name: "Device10"\n'
            '      ids:\n'
            '        - "192.168.1.10"\n'
            '        - "11:22:33:44:55:10"\n'
            '      use_global_settings: false\n'
            '\nlog:\n  enabled: true\n',
            encoding="utf-8",
        )
        os.chmod(agh_yaml, 0o600)
        r_par = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/devices.sh"
nl='
'
device_apply_parental "AA:BB:CC:DD:EE:01" "192.168.1.1" "Kid${nl}      filtering_enabled: false" "custom" "1" "1" "tiktok"
""")
        self.assertEqual(r_par.returncode, 0, r_par.stderr)
        yaml_txt = agh_yaml.read_text(encoding="utf-8")
        self.assertIn("192.168.1.10", yaml_txt, "match por substring deletou cliente 192.168.1.10!")
        self.assertIn("192.168.1.1", yaml_txt)
        self.assertNotIn('Kid\n', yaml_txt, "newline foi injetado no YAML!")
        mode_bits = stat.S_IMODE(agh_yaml.stat().st_mode)
        self.assertEqual(mode_bits, 0o600, f"adguardhome.yaml ficou com permissao {oct(mode_bits)} em vez de 0600")

        # 3. Fingerprints path traversal blocked & JSON valid
        (self.root / "tmp/dhcp.leases").write_text(
            "1700000000 ../../pwned 192.168.1.99 attacker *\n"
            "1700000001 aa:bb:cc:dd:ee:02 192.168.1.52 okhost *\n",
            encoding="utf-8",
        )
        r_fp = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/devices.sh"
get_device_fingerprints_raw
""")
        self.assertEqual(r_fp.returncode, 0, r_fp.stderr)
        self.assertFalse((self.root / "pwned").exists(), "path traversal em get_device_fingerprints_raw!")
        fp_data = json.loads(r_fp.stdout)
        # WIF-09: device-fingerprints normalizes MAC keys to UPPERCASE
        self.assertIn("AA:BB:CC:DD:EE:02", fp_data)
        self.assertNotIn("aa:bb:cc:dd:ee:02", fp_data)

        # 4. device-reserve-quick JSON escaping for quotes in name
        lan_ip = self.sb.uci_get("network.lan.ipaddr") or "192.168.1.1"
        prefix = ".".join(lan_ip.split(".")[:3])
        r_res = self.sb.run_control("device-reserve-quick", "AA:BB:CC:DD:EE:03", f"{prefix}.53", 'TV "Sala"')
        self.assertEqual(r_res.returncode, 0, r_res.stderr)
        res_data = json.loads(r_res.stdout)
        self.assertEqual(res_data["name"], 'TV "Sala"')

    def test_08_speedify_wrapper_and_adapter_rate_validation(self):
        """L5B-P0-214: speedify_write_cli_wrapper rejeita path malicioso e speedify-adapter-rate exige inteiro ou unlimited."""
        r1 = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/modules/speedify.sh"
speedify_write_cli_wrapper "$ARK_ROOT/tmp/wrap.sh" '/tmp/$(touch /tmp/pwn)' && exit 1
exit 0
""")
        self.assertEqual(r1.returncode, 0, "speedify_write_cli_wrapper deveria rejeitar metacaracteres")

        r2 = self.sb.run_control("speedify-adapter-rate", "eth0", "100;evil", "unlimited")
        self.assertNotEqual(r2.returncode, 0, "speedify-adapter-rate deveria rejeitar 100;evil")

    def test_09_storage_benchmark_mount_check_and_checkfs_safety(self):
        """L5B-P0-207, L5B-P0-208: benchmark verifica /proc/mounts e dd rc; checkfs para ksmbd, exige umount OK e usa fsck.exfat -p."""
        st_txt = (REPO / "root/usr/lib/ark/modules/storage_wol.sh").read_text(encoding="utf-8")
        self.assertNotIn("fsck.exfat -r", st_txt, "fsck.exfat -r interativo trava procd/uhttpd")
        self.assertIn("fsck.exfat -p", st_txt)
        self.assertNotIn('umount "$dev" 2>/dev/null || true', st_txt, "checkfs nao pode rodar fsck se umount falhar")
        self.assertNotIn('dd if=/dev/zero of="$tf" bs=1M count=32 conv=fsync >/dev/null 2>&1 || true', st_txt)

    def test_10_device_apply_parental_adguard_v1_alphabetical_yaml(self):
        """AdGuard Home 1.0.1 (schema_version: 35) ordena chaves alfabeticamente (persistent -> runtime_sources -> dhcp -> dns -> ... -> log)."""
        import yaml

        agh_dir = self.root / "etc/adguardhome"
        agh_dir.mkdir(parents=True, exist_ok=True)
        agh_yaml = agh_dir / "adguardhome.yaml"
        agh_yaml.write_text(
            'auth_attempts: 5\n'
            'clients:\n'
            '  persistent:\n'
            '    - blocked_services:\n'
            '        ids: []\n'
            '        schedule:\n'
            '          time_zone: UTC\n'
            '      filtering_enabled: false\n'
            '      ids:\n'
            '        - 192.168.73.90\n'
            '        - 24:4b:fe:0c:88:82\n'
            '      name: GAMER\n'
            '      use_global_settings: false\n'
            '  runtime_sources:\n'
            '    arp: true\n'
            '    hosts: true\n'
            'dhcp:\n'
            '  enabled: false\n'
            'dns:\n'
            '  port: 5335\n'
            'filtering:\n'
            '  filtering_enabled: true\n'
            'http:\n'
            '  address: 192.168.73.1:3000\n'
            'log:\n'
            '  enabled: true\n'
            'schema_version: 35\n',
            encoding="utf-8",
        )
        os.chmod(agh_yaml, 0o600)

        # 1. Adicionar novo cliente custom sem destruir runtime_sources/dhcp/dns/filtering/http
        r_add = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/devices.sh"
device_apply_parental "AA:BB:CC:DD:EE:09" "192.168.73.99" "KidPad" "custom" "1" "1" "tiktok"
""")
        self.assertEqual(r_add.returncode, 0, r_add.stderr)
        parsed = yaml.safe_load(agh_yaml.read_text(encoding="utf-8"))
        for key in ("auth_attempts", "clients", "dhcp", "dns", "filtering", "http", "log", "schema_version"):
            self.assertIn(key, parsed, f"Secao '{key}' foi apagada no YAML do AdGuard 1.0.1!")
        self.assertIn("runtime_sources", parsed["clients"], "clients.runtime_sources foi apagado!")
        self.assertEqual(parsed["dns"]["port"], 5335)
        self.assertEqual(parsed["http"]["address"], "192.168.73.1:3000")
        names = [c["name"] for c in parsed["clients"]["persistent"]]
        self.assertIn("GAMER", names)
        self.assertIn("KidPad", names)

        # 2. Remover cliente existente com nome sem aspas (GAMER) preservando KidPad e demais secoes
        r_del = self.sb.run_sh(r"""
. "$ARK_LIB_DIR/common.sh"
. "$ARK_LIB_DIR/modules/devices.sh"
device_apply_parental "24:4B:FE:0C:88:82" "192.168.73.90" "GAMER" "default" "0" "0" ""
""")
        self.assertEqual(r_del.returncode, 0, r_del.stderr)
        parsed2 = yaml.safe_load(agh_yaml.read_text(encoding="utf-8"))
        self.assertIn("runtime_sources", parsed2["clients"])
        self.assertIn("dns", parsed2)
        names2 = [c["name"] for c in parsed2["clients"]["persistent"]]
        self.assertNotIn("GAMER", names2)
        self.assertIn("KidPad", names2)
        self.assertEqual(stat.S_IMODE(agh_yaml.stat().st_mode), 0o600)

        # 3. Nem Python nem fallback ucode podem depender de '\nlog:' como delimitador de persistent:,
        #    regex literal ucode nunca pode conter \x00 (byte NUL trunca regcomp em C) e ucode index() so aceita 2 args.
        dev_txt = (REPO / "root/usr/lib/ark/modules/devices.sh").read_text(encoding="utf-8")
        self.assertNotIn("content.find('\\nlog:", dev_txt)
        self.assertNotIn('index(content, "\\nlog:"', dev_txt)
        self.assertNotIn('/[\\x00', dev_txt)
        self.assertNotIn('index(content, "\\n",', dev_txt)


if __name__ == "__main__":
    unittest.main()
