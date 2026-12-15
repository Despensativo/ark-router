#!/usr/bin/env python3
"""
Onda 1 TDD Suite — Sub-Lote 1C/1D-Backend (AdGuard, EZSetup, Speedify, AmneziaWG, VPN).

Cobertura comportamental real (Zero Falso Positivo):
- L5A-P0-05: adblock.sh:adblock_enable / adblock_configure (UCI adguardhome.config.config,
  filtering_enabled em filtering:, http.address restrito a LAN/loopback, chmod 0600)
- L5A-P0-211: ezsetup.sh:cleanup_packages / cleanup_apply_keys / ark_feature_remove_internal
  (miniupnpd-iptables, verificacao pos-apk/opkg contra DEPENDS reverso, sem falso user_removed=1)
- L5A-P0-214: ezsetup.sh:ez_apply_guest_network (OpenWrt 19.07 bridge legado vs 21.02+ device,
  colisao subnet 192.168.20.x -> 192.168.21.1, enabled=0 setando network.guest.disabled=1 + dhcp.guest.ignore=1)
- L5A-P0-215: ezsetup.sh isolamento completo de /etc/config, /etc/rc.d, /tmp sob ARK_ROOT
- L5B-P0-210: speedify.sh:speedify_package_url (.apk so com apk; .ipk com opkg) e
  speedify_extract_package (sem || true mascarando falha em data.tar.gz)
- L5A-P0-11: root/lib/netifd/proto/amneziawg.sh executavel 0755
- L5A-P0-12: amneziawg.sh proto_config_add_string para awg_h1..awg_h4 (uint32 e faixas min-max)
- L5A-P0-13: amneziawg.sh sem emitir Jc..H4 para /usr/bin/wg, falha explicita sem awg,
  e ip link del dev "${config}" em WG_RETURN != 0 antes de proto_setup_failed
- L5A-P0-10: vpn.sh:wireguard_client_import (proto=amneziawg so com params AWG + awg/amneziawg-go,
  validacao Base64 44 chars, CIDRs IPv4/IPv6, endpoints [ipv6]:port sem glob expansion, ark_mutation.lock)
"""
import base64
import io
import os
import re
import stat
import subprocess
import sys
import tarfile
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


def _extract_yaml_section(yaml_text: str, section: str) -> str:
    """Return indented lines belonging to a top-level YAML section."""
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


def _build_ipk_archive(dest: Path, *, corrupt_data: bool = False) -> None:
    """Create an OpenWrt .ipk (gzipped tar containing debian-binary, control.tar.gz, data.tar.gz)."""
    if corrupt_data:
        data_bytes = b"NOT_A_VALID_GZIP_ARCHIVE_PAYLOAD_CORRUPTED"
    else:
        data_buf = io.BytesIO()
        with tarfile.open(fileobj=data_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as dtar:
            payload = b"#!/bin/sh\necho speedify-ok\n"
            ti = tarfile.TarInfo(name="./usr/share/speedify/speedify_cli")
            ti.size = len(payload)
            ti.mode = 0o755
            dtar.addfile(ti, io.BytesIO(payload))
        data_bytes = data_buf.getvalue()

    ctrl_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_buf, mode="w:gz", format=tarfile.GNU_FORMAT) as ctar:
        cbytes = b"Package: speedify\nVersion: 14.0\n"
        ti = tarfile.TarInfo(name="./control")
        ti.size = len(cbytes)
        ti.mode = 0o644
        ctar.addfile(ti, io.BytesIO(cbytes))

    with tarfile.open(dest, mode="w:gz", format=tarfile.GNU_FORMAT) as outer:
        for name, raw in (
            ("./debian-binary", b"2.0\n"),
            ("./control.tar.gz", ctrl_buf.getvalue()),
            ("./data.tar.gz", data_bytes),
        ):
            ti = tarfile.TarInfo(name=name)
            ti.size = len(raw)
            ti.mode = 0o644
            outer.addfile(ti, io.BytesIO(raw))


class TestOnda1AdGuard(unittest.TestCase):
    """L5A-P0-05: AdGuardHome UCI path sync, YAML schema, LAN/loopback bind, chmod 0600."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        # Mock AdGuardHome binary, init script, pgrep, and /proc/net/tcp listening on 5335 (0x14D7)
        _make_exec(self.root / "usr/bin/AdGuardHome", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/adguardhome", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/dnsmasq", "#!/bin/sh\nexit 0\n")
        _make_exec(self.root / "etc/init.d/firewall", "#!/bin/sh\nexit 0\n")
        (self.root / "proc/net").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/net/tcp").write_text(
            "  sl  local_address rem_address   st\n"
            "   0: 0100007F:14D7 00000000:0000 0A\n",
            encoding="utf-8",
        )
        _make_exec(Path(self.sb.bin_dir) / "pgrep", "#!/bin/sh\necho 4242\nexit 0\n")

    def tearDown(self):
        self.sb.cleanup()

    def test_01_adblock_enable_syncs_uci_schema_lan_bind_and_0600(self):
        # Simulate OpenWrt 24.10 default UCI path (/etc/adguardhome.yaml)
        self.sb.uci_set("adguardhome.config=adguardhome")
        self.sb.uci_set("adguardhome.config.config=/etc/adguardhome.yaml")
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_enable local\n'
        )
        self.assertEqual(res.returncode, 0, f"adblock_enable local failed: {res.stderr}")
        self.assertIn("ok", res.stdout)

        # UCI adguardhome.config.config synchronized for OpenWrt 24.10/25.12
        self.assertEqual(
            self.sb.uci_get("adguardhome.config.config"),
            "/etc/adguardhome/adguardhome.yaml",
        )

        yaml_path = self.root / "etc/adguardhome/adguardhome.yaml"
        self.assertTrue(yaml_path.is_file(), "adguardhome.yaml must be created")
        self.assertEqual(
            stat.S_IMODE(yaml_path.stat().st_mode),
            0o600,
            "adguardhome.yaml must keep mode 0600",
        )

        txt = yaml_path.read_text(encoding="utf-8")
        dns_sec = _extract_yaml_section(txt, "dns")
        flt_sec = _extract_yaml_section(txt, "filtering")
        http_sec = _extract_yaml_section(txt, "http")

        self.assertNotIn("filtering_enabled:", dns_sec, "filtering_enabled must NOT be inside dns:")
        self.assertIn("filtering_enabled: true", flt_sec, "filtering_enabled: true must be inside filtering:")
        self.assertNotIn("0.0.0.0:", http_sec, "http.address must NEVER bind 0.0.0.0")
        self.assertIn("address: 192.168.73.1:3000", http_sec)

    def test_02_adblock_enable_falls_back_to_loopback_and_migrates_legacy_yaml(self):
        # Unset LAN IP -> must bind 127.0.0.1:3000 (never 0.0.0.0)
        self.sb.run_sh("uci -q delete network.lan.ipaddr; uci commit network")

        # Seed a legacy vulnerable YAML with 0.0.0.0:3000 and misplaced filtering_enabled under dns:
        agh_dir = self.root / "etc/adguardhome"
        agh_dir.mkdir(parents=True, exist_ok=True)
        yaml_path = agh_dir / "adguardhome.yaml"
        yaml_path.write_text(
            "schema_version: 29\n"
            "dns:\n"
            "  port: 5335\n"
            "  filtering_enabled: true\n"
            "http:\n"
            "  address: 0.0.0.0:3000\n"
            "users: []\n",
            encoding="utf-8",
        )
        yaml_path.chmod(0o644)

        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/adblock.sh"\n'
            'adblock_enable local\n'
        )
        self.assertEqual(res.returncode, 0, f"adblock_enable migration failed: {res.stderr}")
        self.assertEqual(stat.S_IMODE(yaml_path.stat().st_mode), 0o600)

        txt = yaml_path.read_text(encoding="utf-8")
        self.assertNotIn("0.0.0.0:", txt)
        self.assertIn("address: 127.0.0.1:3000", _extract_yaml_section(txt, "http"))
        self.assertNotIn("filtering_enabled:", _extract_yaml_section(txt, "dns"))
        self.assertIn("filtering_enabled: true", _extract_yaml_section(txt, "filtering"))
        self.assertEqual(len(re.findall(r"^filtering:", txt, re.M)), 1)


class TestOnda1EZSetup(unittest.TestCase):
    """L5A-P0-211, L5A-P0-214, L5A-P0-215: EZSetup remove, guest 19.07/21.02+, ARK_ROOT isolation."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_cleanup_packages_includes_miniupnpd_iptables_on_fw3_and_fw4(self):
        # fw4 sandbox default
        r_fw4 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/ezsetup.sh"; cleanup_packages upnp')
        self.assertEqual(r_fw4.returncode, 0, r_fw4.stderr)
        self.assertIn("miniupnpd-iptables", r_fw4.stdout.split())
        self.assertIn("miniupnpd-nftables", r_fw4.stdout.split())

        # Switch to fw3
        for p in (self.sb.fw4_wrapper, self.sb.nft_wrapper):
            if os.path.exists(p):
                os.remove(p)
        _make_exec(Path(self.sb.bin_dir) / "fw3", "#!/bin/sh\nexit 0\n")
        r_fw3 = self.sb.run_sh('. "$ARK_LIB_DIR/modules/ezsetup.sh"; cleanup_packages upnp')
        self.assertEqual(r_fw3.returncode, 0, r_fw3.stderr)
        self.assertIn("miniupnpd-iptables", r_fw3.stdout.split())

    def test_02_feature_remove_apk_noop_reverse_depends_never_sets_user_removed(self):
        """L5A-P0-211: apk del exits 0 as no-op when package is held by DEPENDS -> must fail and NOT set user_removed=1."""
        with tempfile.TemporaryDirectory(prefix="ark-p0-211-apk-") as td:
            tpath = Path(td)
            bin_dir = tpath / "bin"
            apk_log = tpath / "apk.log"

            # apk del exits 0 (classic apk-tools v3 no-op when held by DEPENDS),
            # yet apk info -e STILL reports package installed!
            _make_exec(
                bin_dir / "apk",
                f"#!/bin/sh\n"
                f"echo \"$*\" >> '{apk_log}'\n"
                f"case \"$1\" in\n"
                f"  info) exit 0 ;;\n"
                f"  del) exit 0 ;;\n"
                f"esac\n",
            )
            res = self.sb.run_sh(
                f'PATH="{bin_dir}:$PATH"; export PATH\n'
                'ARK_ROOT=""; export ARK_ROOT\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'ark_feature_remove_internal upnp\n'
            )
            self.assertNotEqual(res.returncode, 0, "Must NOT report false success when package stays on Flash")
            self.assertIn("user_disabled=1", res.stderr)
            self.assertIn("miniupnpd-iptables", apk_log.read_text(encoding="utf-8"))

            # Verify UCI state: user_disabled=1, enabled=0, user_removed NOT 1
            self.assertEqual(self.sb.uci_get("equipe_dashboard.upnp.user_disabled"), "1")
            self.assertEqual(self.sb.uci_get("equipe_dashboard.upnp.enabled"), "0")
            self.assertNotEqual(self.sb.uci_get("equipe_dashboard.upnp.user_removed"), "1")

            # Also verify cleanup_apply_keys refuses false ok when apk del is no-op
            res_cl = self.sb.run_sh(
                f'PATH="{bin_dir}:$PATH"; export PATH\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'cleanup_backup() { echo /tmp/mock-bk.tar.gz; }\n'
                'cleanup_apply_keys upnp\n'
            )
            self.assertNotEqual(res_cl.returncode, 0, "cleanup_apply_keys must fail if package stays on Flash")
            self.assertIn("DEPENDS", res_cl.stderr)

    def test_03_feature_remove_opkg_reverse_depends_and_real_removal_success(self):
        """L5A-P0-211: opkg reverse-dep refusal blocks user_removed=1; actual removal succeeds and sets user_removed=1."""
        with tempfile.TemporaryDirectory(prefix="ark-p0-211-opkg-") as td:
            tpath = Path(td)
            bin_dir = tpath / "bin"
            state_dir = tpath / "state"
            state_dir.mkdir(parents=True)
            (state_dir / "luci-app-upnp").write_text("installed", encoding="utf-8")
            (state_dir / "miniupnpd-iptables").write_text("installed", encoding="utf-8")
            opkg_log = tpath / "opkg.log"

            _make_exec(
                bin_dir / "opkg",
                f"#!/bin/sh\n"
                f"echo \"$*\" >> '{opkg_log}'\n"
                f"cmd=\"$1\"; pkg=\"$2\"\n"
                f"if [ \"$cmd\" = status ]; then\n"
                f"  if [ -f '{state_dir}/'\"$pkg\" ]; then\n"
                f"    printf 'Package: %s\\nStatus: install user installed\\n' \"$pkg\"\n"
                f"    exit 0\n"
                f"  fi\n"
                f"  exit 0\n"
                f"fi\n"
                f"if [ \"$cmd\" = remove ]; then\n"
                f"  if [ \"${{MOCK_PROTECT_DEPENDS:-0}}\" = 1 ]; then\n"
                f"    echo \"Refusing to remove $pkg: depended on by luci-app-ark-router\" >&2\n"
                f"    exit 1\n"
                f"  fi\n"
                f"  rm -f '{state_dir}/'\"$pkg\"\n"
                f"  exit 0\n"
                f"fi\n",
            )
            # Filter out any host dir containing apk so opkg branch is guaranteed
            clean_path = [str(bin_dir), str(self.sb.bin_dir)]
            for d in os.environ.get("PATH", "").split(os.pathsep):
                if d and not os.path.exists(os.path.join(d, "apk")):
                    clean_path.append(d)
            path_str = os.pathsep.join(clean_path)

            # Case 1: protected by DEPENDS -> fails, no user_removed=1, user_disabled=1 kept
            r_prot = self.sb.run_sh(
                f'PATH="{path_str}"; export PATH\n'
                'ARK_ROOT=""; MOCK_PROTECT_DEPENDS=1; export ARK_ROOT MOCK_PROTECT_DEPENDS\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'ark_feature_remove_internal upnp\n'
            )
            self.assertNotEqual(r_prot.returncode, 0)
            self.assertIn("miniupnpd-iptables", r_prot.stderr)
            self.assertEqual(self.sb.uci_get("equipe_dashboard.upnp.user_disabled"), "1")
            self.assertNotEqual(self.sb.uci_get("equipe_dashboard.upnp.user_removed"), "1")

            # Case 2: actually removed -> succeeds and sets user_removed=1
            r_ok = self.sb.run_sh(
                f'PATH="{path_str}"; export PATH\n'
                'ARK_ROOT=""; MOCK_PROTECT_DEPENDS=0; export ARK_ROOT MOCK_PROTECT_DEPENDS\n'
                '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
                'ark_feature_remove_internal upnp\n'
            )
            self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
            self.assertEqual(self.sb.uci_get("equipe_dashboard.upnp.user_removed"), "1")
            self.assertFalse((state_dir / "miniupnpd-iptables").exists())

    def test_04_ez_apply_guest_network_1907_vs_modern_collision_and_disable(self):
        """L5A-P0-214: 19.07 bridge syntax, 21.02+ device syntax, 192.168.20.x collision fallback, enabled=0."""
        # 1. OpenWrt 19.07 legacy mode + normal LAN (192.168.1.1)
        (self.root / "etc/openwrt_release").write_text(
            "DISTRIB_ID='OpenWrt'\nDISTRIB_RELEASE='19.07.10'\n",
            encoding="utf-8",
        )
        self.sb.uci_set("network.lan.ipaddr=192.168.1.1")
        r_1907 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"; ez_apply_guest_network 1; uci commit network; uci commit dhcp; uci commit firewall'
        )
        self.assertEqual(r_1907.returncode, 0, r_1907.stderr)
        self.assertEqual(self.sb.uci_get("network.guest.type"), "bridge")
        self.assertEqual(self.sb.uci_get("network.guest.bridge_empty"), "1")
        self.assertIsNone(self.sb.uci_get("network.guest.device"))
        self.assertIsNone(self.sb.uci_get("network.br_guest"))
        self.assertEqual(self.sb.uci_get("network.guest.ipaddr"), "192.168.20.1")
        self.assertEqual(self.sb.uci_get("network.guest.disabled"), "0")

        # 2. Subnet collision: LAN on 192.168.20.x -> fallback to 192.168.21.1
        self.sb.uci_set("network.lan.ipaddr=192.168.20.1")
        r_col = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"; ez_apply_guest_network 1; uci commit network'
        )
        self.assertEqual(r_col.returncode, 0, r_col.stderr)
        self.assertEqual(self.sb.uci_get("network.guest.ipaddr"), "192.168.21.1")

        # 3. OpenWrt 24.10 modern mode -> config device br_guest + network.guest.device='br-guest'
        (self.root / "etc/openwrt_release").write_text(
            "DISTRIB_ID='OpenWrt'\nDISTRIB_RELEASE='24.10.1'\n",
            encoding="utf-8",
        )
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        r_mod = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"; ez_apply_guest_network 1; uci commit network'
        )
        self.assertEqual(r_mod.returncode, 0, r_mod.stderr)
        self.assertEqual(self.sb.uci_get("network.br_guest"), "device")
        self.assertEqual(self.sb.uci_get("network.br_guest.name"), "br-guest")
        self.assertEqual(self.sb.uci_get("network.br_guest.type"), "bridge")
        self.assertEqual(self.sb.uci_get("network.guest.device"), "br-guest")
        self.assertIsNone(self.sb.uci_get("network.guest.type"))
        self.assertEqual(self.sb.uci_get("network.guest.ipaddr"), "192.168.20.1")

        # 4. Disable (enabled=0) -> sets BOTH network.guest.disabled='1' and dhcp.guest.ignore='1'
        r_off = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"; ez_apply_guest_network 0; uci commit network; uci commit dhcp'
        )
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get("network.guest.disabled"), "1")
        self.assertEqual(self.sb.uci_get("dhcp.guest.ignore"), "1")

    def test_05_ark_root_isolation_in_ezsetup_and_opposite_profile(self):
        """L5A-P0-215: ark_remove_opposite_profile and ezsetup.sh never touch host /etc/config, /etc/rc.d, /tmp."""
        cfg_dir = self.root / "etc/config"
        (cfg_dir / "equipe_dashboard").write_text("config settings 'main'\n\toption title 'KEEP_ME'\n", encoding="utf-8")
        (cfg_dir / "equipe_devices").write_text("config device 'd1'\n", encoding="utf-8")
        (cfg_dir / "qos_equipe").write_text("config guest_limit 'guest'\n", encoding="utf-8")

        # Mock apk that deletes sandbox equipe_dashboard during `apk del` to prove backup/restore uses ARK_ROOT
        _make_exec(
            Path(self.sb.bin_dir) / "apk",
            f"#!/bin/sh\n"
            f"case \"$1\" in\n"
            f"  info) [ \"$3\" = 'luci-app-ark-router' ] && exit 0 || exit 1 ;;\n"
            f"  del) rm -f '{cfg_dir}/equipe_dashboard'; exit 0 ;;\n"
            f"esac\n",
        )
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ark_remove_opposite_profile "luci-app-ark-router-full.apk" "apk"\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertIn("KEEP_ME", (cfg_dir / "equipe_dashboard").read_text(encoding="utf-8"))
        self.assertFalse(os.path.exists("/tmp/ark-router-profile-switch-backup"))

        # Verify mwan3/nlbwmon disable cleans only inside ARK_ROOT
        rc_d = self.root / "etc/rc.d"
        rc_d.mkdir(parents=True, exist_ok=True)
        (rc_d / "S99mwan3").write_text("stub", encoding="utf-8")
        (rc_d / "S99nlbwmon").write_text("stub", encoding="utf-8")
        (self.root / "tmp/ark-features.cache").write_text("stale", encoding="utf-8")

        r_tog = self.sb.run_sh(
            '. "$ARK_LIB_DIR/modules/ezsetup.sh"\n'
            'ark_feature_toggle_internal mwan3 0\n'
            'ark_feature_toggle_internal nlbwmon 0\n'
        )
        self.assertEqual(r_tog.returncode, 0, r_tog.stderr)
        self.assertFalse((rc_d / "S99mwan3").exists())
        self.assertFalse((rc_d / "S99nlbwmon").exists())
        self.assertFalse((self.root / "tmp/ark-features.cache").exists())

        # Static guard: zero unprefixed host rm/cp targets for /etc/rc.d or /etc/config or /tmp/ark-features.cache
        ez_txt = (Path(REPO_DIR) / "root/usr/lib/ark/modules/ezsetup.sh").read_text(encoding="utf-8")
        self.assertNotIn('"/etc/config/$cfg"', ez_txt)
        self.assertNotIn(" /etc/rc.d/", ez_txt)
        self.assertNotIn(" /tmp/ark-features.cache", ez_txt)


class TestOnda1Speedify(unittest.TestCase):
    """L5B-P0-210: speedify_package_url (.apk vs .ipk) and speedify_extract_package error propagation."""

    def _run_speedify(self, cmd: str, *, pm: str, arch: str, opkg_arch: str = "") -> subprocess.CompletedProcess:
        with tempfile.TemporaryDirectory(prefix="ark-speedify-") as td:
            tpath = Path(td)
            bin_dir = tpath / "bin"
            (tpath / "tmp").mkdir(parents=True)
            _make_exec(bin_dir / "uname", f"#!/bin/sh\necho '{arch}'\n")
            if pm == "apk":
                _make_exec(bin_dir / "apk", "#!/bin/sh\nexit 0\n")
            elif pm == "opkg":
                body = "#!/bin/sh\n"
                if opkg_arch:
                    body += f"if [ \"$1\" = info ] && [ \"$2\" = kernel ]; then echo 'Architecture: {opkg_arch}'; exit 0; fi\n"
                body += "exit 0\n"
                _make_exec(bin_dir / "opkg", body)

            # Build clean PATH excluding any real host apk/opkg
            path_parts = [str(bin_dir)]
            for d in os.environ.get("PATH", "").split(os.pathsep):
                if not d:
                    continue
                if pm != "apk" and os.path.exists(os.path.join(d, "apk")):
                    continue
                if pm != "opkg" and os.path.exists(os.path.join(d, "opkg")):
                    continue
                path_parts.append(d)

            env = os.environ.copy()
            env["ARK_ROOT"] = str(tpath)
            env["ARK_LIB_DIR"] = os.path.join(REPO_DIR, "root/usr/lib/ark")
            env["PATH"] = os.pathsep.join(path_parts)

            return subprocess.run(
                ["sh", "-c", f'. "$ARK_LIB_DIR/modules/speedify.sh"\n{cmd}'],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )

    def test_01_speedify_package_url_apk_vs_opkg(self):
        # OpenWrt 19.07-24.10 (opkg only) -> MUST return .ipk
        r_opkg_arm = self._run_speedify("speedify_package_url", pm="opkg", arch="aarch64")
        self.assertEqual(r_opkg_arm.returncode, 0, r_opkg_arm.stderr)
        self.assertEqual(r_opkg_arm.stdout.strip(), "https://downloads.speedify.com/speedify_aarch64_cortex-a53.ipk")

        r_opkg_a72 = self._run_speedify("speedify_package_url", pm="opkg", arch="aarch64", opkg_arch="aarch64_cortex-a72")
        self.assertEqual(r_opkg_a72.returncode, 0, r_opkg_a72.stderr)
        self.assertEqual(r_opkg_a72.stdout.strip(), "https://downloads.speedify.com/speedify_aarch64_cortex-a72.ipk")

        r_opkg_x86 = self._run_speedify("speedify_package_url", pm="opkg", arch="x86_64")
        self.assertEqual(r_opkg_x86.returncode, 0, r_opkg_x86.stderr)
        self.assertEqual(r_opkg_x86.stdout.strip(), "https://downloads.speedify.com/speedify_x86_64.ipk")

        # OpenWrt 25.12 (apk present) -> MUST return .apk
        r_apk_arm = self._run_speedify("speedify_package_url", pm="apk", arch="aarch64")
        self.assertEqual(r_apk_arm.returncode, 0, r_apk_arm.stderr)
        self.assertEqual(r_apk_arm.stdout.strip(), "https://downloads.speedify.com/speedify_aarch64_cortex-a53.apk")

        r_apk_x86 = self._run_speedify("speedify_package_url", pm="apk", arch="x86_64")
        self.assertEqual(r_apk_x86.returncode, 0, r_apk_x86.stderr)
        self.assertEqual(r_apk_x86.stdout.strip(), "https://downloads.speedify.com/speedify_x86_64.apk")

    def test_02_speedify_extract_package_propagates_data_tar_failure(self):
        with tempfile.TemporaryDirectory(prefix="ark-speedify-extract-") as td:
            tpath = Path(td)
            good_ipk = tpath / "good.ipk"
            bad_ipk = tpath / "bad.ipk"
            adb_apk = tpath / "bad_adb.apk"
            _build_ipk_archive(good_ipk, corrupt_data=False)
            _build_ipk_archive(bad_ipk, corrupt_data=True)
            adb_apk.write_bytes(b"ADBd\x00\x00\x00\x00fake-apk-v3")

            dest_good = tpath / "out_good"
            r_good = self._run_speedify(f"speedify_extract_package '{good_ipk}' '{dest_good}'", pm="opkg", arch="x86_64")
            self.assertEqual(r_good.returncode, 0, r_good.stderr)
            self.assertTrue((dest_good / "usr/share/speedify/speedify_cli").is_file())

            # Corrupt data.tar.gz inside outer ipk MUST fail (no `|| true` masking!)
            dest_bad = tpath / "out_bad"
            r_bad = self._run_speedify(f"speedify_extract_package '{bad_ipk}' '{dest_bad}'", pm="opkg", arch="x86_64")
            self.assertNotEqual(r_bad.returncode, 0, "Corrupt data.tar.gz must NOT return 0")

            # Binary ADBv3 .apk without apk tool MUST fail
            dest_adb = tpath / "out_adb"
            r_adb = self._run_speedify(f"speedify_extract_package '{adb_apk}' '{dest_adb}'", pm="opkg", arch="x86_64")
            self.assertNotEqual(r_adb.returncode, 0)


class TestOnda1AmneziaWGAndVPN(unittest.TestCase):
    """L5A-P0-10, L5A-P0-11, L5A-P0-12, L5A-P0-13: amneziawg.sh proto & vpn.sh wireguard_client_import."""

    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.proto_sh = Path(REPO_DIR) / "root/lib/netifd/proto/amneziawg.sh"

    def tearDown(self):
        self.sb.cleanup()

    def test_01_amneziawg_sh_is_executable_0755(self):
        """L5A-P0-11: root/lib/netifd/proto/amneziawg.sh must have 0755 executable permissions."""
        self.assertTrue(os.access(self.proto_sh, os.X_OK), "amneziawg.sh must be executable (+x)")
        self.assertEqual(stat.S_IMODE(self.proto_sh.stat().st_mode), 0o755)

    def test_02_amneziawg_h1_to_h4_use_proto_config_add_string(self):
        """L5A-P0-12: awg_h1..awg_h4 must register with proto_config_add_string (uint32 & min-max range safe)."""
        res = subprocess.run(
            [
                "sh",
                "-c",
                f'INCLUDE_ONLY=1 . "{self.proto_sh}"\n'
                'proto_config_add_string() { printf "string:%s\\n" "$1"; }\n'
                'proto_config_add_int() { printf "int:%s\\n" "$1"; }\n'
                'proto_amneziawg_init_config\n',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = set(res.stdout.splitlines())
        for h in ("awg_h1", "awg_h2", "awg_h3", "awg_h4"):
            self.assertIn(f"string:{h}", lines, f"{h} must use proto_config_add_string")
            self.assertNotIn(f"int:{h}", lines, f"{h} must NOT use proto_config_add_int")

    def test_03_amneziawg_setup_wg_fallback_and_orphan_netdev_cleanup(self):
        """L5A-P0-13: wg fallback rejects AWG params explicitly, skips AWG keys when absent, and deletes orphan netdev on WG_RETURN!=0."""
        with tempfile.TemporaryDirectory(prefix="ark-awg-proto-") as td:
            tpath = Path(td)
            bin_dir = tpath / "bin"
            (tpath / "tmp").mkdir(parents=True)
            events_log = tpath / "events.log"
            captured_cfg = tpath / "captured.conf"

            _make_exec(
                bin_dir / "ip",
                f"#!/bin/sh\necho \"ip $*\" >> '{events_log}'\nexit 0\n",
            )
            _make_exec(
                bin_dir / "logger",
                "#!/bin/sh\nexit 0\n",
            )
            _make_exec(
                bin_dir / "wg",
                f"#!/bin/sh\n"
                f"echo \"wg $*\" >> '{events_log}'\n"
                f"if [ \"$1\" = setconf ]; then cp \"$3\" '{captured_cfg}'; exit \"${{MOCK_WG_RC:-0}}\"; fi\n"
                f"exit 0\n",
            )
            _make_exec(
                bin_dir / "awg",
                f"#!/bin/sh\n"
                f"echo \"awg $*\" >> '{events_log}'\n"
                f"if [ \"$1\" = setconf ]; then cp \"$3\" '{captured_cfg}'; exit \"${{MOCK_WG_RC:-0}}\"; fi\n"
                f"exit 0\n",
            )

            harness_prelude = (
                f'export ARK_ROOT="{tpath}"\n'
                f'export PATH="{bin_dir}:$PATH"\n'
                f'INCLUDE_ONLY=1 . "{self.proto_sh}"\n'
                'proto_amneziawg_is_kernel_mode() { return 0; }\n'
                'ensure_key_is_generated() { :; }\n'
                'config_load() { :; }\n'
                'config_foreach() { :; }\n'
                'proto_init_update() { :; }\n'
                'proto_send_update() { :; }\n'
                f'proto_notify_error() {{ echo "notify:$1:$2" >> "{events_log}"; }}\n'
                f'proto_setup_failed() {{ echo "setup_failed:$1" >> "{events_log}"; }}\n'
                'proto_add_ipv4_address() { :; }\n'
                'proto_add_ipv6_address() { :; }\n'
                'proto_add_ipv6_prefix() { :; }\n'
                'proto_add_host_dependency() { :; }\n'
            )

            # Case A: WG=/.../wg (fallback without awg) + AWG params -> MUST fail explicitly, no wg setconf, no ip link add
            events_log.write_text("", encoding="utf-8")
            script_a = (
                f'WG="{bin_dir}/wg"\n'
                + harness_prelude
                + 'config_get() {\n'
                  '  case "$3" in\n'
                  '    private_key) eval "$1=aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" ;;\n'
                  '    awg_jc) eval "$1=4" ;;\n'
                  '    awg_h1) eval "$1=3500000000" ;;\n'
                  '    *) eval "$1=" ;;\n'
                  '  esac\n'
                  '}\n'
                  'proto_amneziawg_setup wgclient\n'
            )
            r_a = subprocess.run(["sh", "-c", script_a], capture_output=True, text=True, timeout=10)
            self.assertNotEqual(r_a.returncode, 0)
            ev_a = events_log.read_text(encoding="utf-8")
            self.assertIn("setup_failed:wgclient", ev_a)
            self.assertNotIn("wg setconf", ev_a)
            self.assertNotIn("ip link add", ev_a)

            # Case B: WG=/.../wg + NO AWG params -> succeeds, zero Jc/Jmin/S1/H1 in config
            events_log.write_text("", encoding="utf-8")
            captured_cfg.unlink(missing_ok=True)
            script_b = (
                f'WG="{bin_dir}/wg"\n'
                + harness_prelude
                + 'config_get() {\n'
                  '  case "$3" in\n'
                  '    private_key) eval "$1=aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" ;;\n'
                  '    *) eval "$1=" ;;\n'
                  '  esac\n'
                  '}\n'
                  'proto_amneziawg_setup wgclient\n'
            )
            r_b = subprocess.run(["sh", "-c", script_b], capture_output=True, text=True, timeout=10)
            self.assertEqual(r_b.returncode, 0, r_b.stderr)
            cfg_b = captured_cfg.read_text(encoding="utf-8")
            for k in ("Jc", "Jmin", "Jmax", "S1", "S2", "H1", "H2", "H3", "H4"):
                self.assertNotIn(f"{k} =", cfg_b)

            # Case C: WG=/.../awg + AWG uint32/range params + setconf failure -> ip link del BEFORE proto_setup_failed
            events_log.write_text("", encoding="utf-8")
            captured_cfg.unlink(missing_ok=True)
            script_c = (
                f'WG="{bin_dir}/awg"\n'
                'export MOCK_WG_RC=1\n'
                + harness_prelude
                + 'config_get() {\n'
                  '  case "$3" in\n'
                  '    private_key) eval "$1=aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" ;;\n'
                  '    awg_jc) eval "$1=4" ;;\n'
                  '    awg_h1) eval "$1=3500000000" ;;\n'
                  '    awg_h2) eval "$1=1000-2000" ;;\n'
                  '    *) eval "$1=" ;;\n'
                  '  esac\n'
                  '}\n'
                  'proto_amneziawg_setup wgclient\n'
            )
            r_c = subprocess.run(["sh", "-c", script_c], capture_output=True, text=True, timeout=10)
            self.assertNotEqual(r_c.returncode, 0)
            cfg_c = captured_cfg.read_text(encoding="utf-8")
            self.assertIn("H1 = 3500000000", cfg_c)
            self.assertIn("H2 = 1000-2000", cfg_c)
            ev_c = events_log.read_text(encoding="utf-8").splitlines()
            # Ensure `ip link del dev wgclient` occurs AFTER `awg setconf` and BEFORE `setup_failed:wgclient`
            setconf_idx = next(i for i, l in enumerate(ev_c) if l.startswith("awg setconf"))
            del_indices = [i for i, l in enumerate(ev_c) if l == "ip link del dev wgclient" and i > setconf_idx]
            fail_idx = next(i for i, l in enumerate(ev_c) if l == "setup_failed:wgclient")
            self.assertTrue(del_indices, f"Expected orphan netdev cleanup after setconf failure, got: {ev_c}")
            self.assertLess(del_indices[0], fail_idx, "ip link del must happen BEFORE proto_setup_failed")

    def _b64(self, text: str) -> str:
        return base64.b64encode(text.encode("utf-8")).decode("utf-8")

    def test_04_wireguard_client_import_proto_selection_ipv6_validation_and_lock(self):
        """L5A-P0-10: proto=amneziawg gating, Base64/CIDR/[ipv6]:port validation, anti-glob, and ark_mutation.lock."""
        valid_priv = "aAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
        valid_pub = "bBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB="
        valid_psk = "cCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC="

        # 1. AWG conf WITHOUT /usr/bin/awg or amneziawg-go (even if proto script exists) -> proto MUST be 'wireguard'
        (self.root / "lib/netifd/proto").mkdir(parents=True, exist_ok=True)
        (self.root / "lib/netifd/proto/amneziawg.sh").write_text("#!/bin/sh\n", encoding="utf-8")
        conf_awg_v6 = (
            "[Interface]\n"
            f"PrivateKey = {valid_priv}\n"
            "Address = 10.8.0.2/24, fd00:1234::2/64\n"
            "DNS = 1.1.1.1, 2606:4700:4700::1111\n"
            "Jc = 4\n"
            "Jmin = 40\n"
            "Jmax = 70\n"
            "S1 = 15\n"
            "S2 = 25\n"
            "H1 = 3500000000\n"
            "H2 = 1000-2000\n"
            "H3 = 391827401\n"
            "H4 = 827104928\n"
            "[Peer]\n"
            f"PublicKey = {valid_pub}\n"
            f"PresharedKey = {valid_psk}\n"
            "Endpoint = [2001:db8::1]:51820\n"
            "AllowedIPs = 0.0.0.0/0, ::/0\n"
            "PersistentKeepalive = 25\n"
        )
        # 1. SEC-10: AWG conf WITHOUT /usr/bin/awg MUST fail with exit 2 (no silent downgrade)
        r1 = self.sb.run_control("wireguard-client-import", self._b64(conf_awg_v6))
        self.assertEqual(r1.returncode, 2, f"Expected exit 2 without /usr/bin/awg, got {r1.returncode}: {r1.stderr}")
        self.assertIn(self.sb.uci_get("network.wgclient.proto"), ("", None))

        # 2. Same AWG conf WITH executable ${ARK_ROOT}/usr/bin/awg -> proto MUST be 'amneziawg'
        _make_exec(self.root / "usr/bin/awg", "#!/bin/sh\nexit 0\n")
        r2 = self.sb.run_control("wireguard-client-import", self._b64(conf_awg_v6))
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("network.wgclient.proto"), "amneziawg")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_h1"), "3500000000")
        self.assertEqual(self.sb.uci_get("network.wgclient.awg_h2"), "1000-2000")
        self.assertEqual(self.sb.uci_get("network.@amneziawg_wgclient[0].endpoint_host"), "2001:db8::1")
        self.assertEqual(self.sb.uci_get("network.@amneziawg_wgclient[0].endpoint_port"), "51820")

        # 3. Invalid inputs (bad Base64 key, glob '*', bad CIDR, bad IPv6 endpoint, bad port) MUST fail
        #    and MUST NOT wipe out existing valid network.wgclient config!
        bad_cases = [
            ("bad_privkey", conf_awg_v6.replace(valid_priv, "short-not-base64")),
            ("bad_pubkey", conf_awg_v6.replace(valid_pub, "invalid!key$chars=")),
            ("bad_psk", conf_awg_v6.replace(valid_psk, "badpsk")),
            ("glob_address", conf_awg_v6.replace("10.8.0.2/24, fd00:1234::2/64", "*")),
            ("glob_dns", conf_awg_v6.replace("1.1.1.1, 2606:4700:4700::1111", "/*")),
            ("glob_allowed_ips", conf_awg_v6.replace("0.0.0.0/0, ::/0", "0.0.0.0/0, *")),
            ("bad_cidr_mask", conf_awg_v6.replace("0.0.0.0/0, ::/0", "10.0.0.0/33")),
            ("bad_v6_endpoint", conf_awg_v6.replace("[2001:db8::1]:51820", "[not_ipv6]:51820")),
            ("bad_port", conf_awg_v6.replace("[2001:db8::1]:51820", "[2001:db8::1]:99999")),
            ("bad_host_inject", conf_awg_v6.replace("[2001:db8::1]:51820", "vpn.example.com;id:51820")),
        ]
        for label, bad_conf in bad_cases:
            rb = self.sb.run_control("wireguard-client-import", self._b64(bad_conf))
            self.assertNotEqual(rb.returncode, 0, f"Case {label} should have been rejected")
            # Existing config preserved intact
            self.assertEqual(
                self.sb.uci_get("network.wgclient.private_key"),
                valid_priv,
                f"Case {label} must not wipe existing wgclient config",
            )

        # 4. Bare IPv6 endpoint without brackets (e.g. 2001:db8::2) parses host cleanly with default port 51820
        conf_bare_v6 = (
            "[Interface]\n"
            f"PrivateKey = {valid_priv}\n"
            "Address = 10.8.0.3/24\n"
            "[Peer]\n"
            f"PublicKey = {valid_pub}\n"
            "Endpoint = 2001:db8::2\n"
            "AllowedIPs = ::/0\n"
        )
        r_bare = self.sb.run_control("wireguard-client-import", self._b64(conf_bare_v6))
        self.assertEqual(r_bare.returncode, 0, r_bare.stderr)
        self.assertEqual(self.sb.uci_get("network.wgclient.proto"), "wireguard")
        self.assertEqual(self.sb.uci_get("network.@wireguard_wgclient[0].endpoint_host"), "2001:db8::2")
        self.assertEqual(self.sb.uci_get("network.@wireguard_wgclient[0].endpoint_port"), "51820")

        # 5. Direct call OUTSIDE dispatcher MUST acquire and release ark_mutation.lock
        lock_log = self.root / "tmp/lock_trace.log"
        r_direct = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/vpn.sh"\n'
            'orig_acq() { ark_acquire_mutation_lock "$@"; }\n'
            f'ark_acquire_mutation_lock() {{ echo "ACQUIRE:$1" >> "{lock_log}"; mkdir -p "$ARK_ROOT/tmp/ark_mutation.lock"; echo "$$" > "$ARK_ROOT/tmp/ark_mutation.lock/pid"; return 0; }}\n'
            f'ark_release_mutation_lock() {{ echo "RELEASE" >> "{lock_log}"; rm -rf "$ARK_ROOT/tmp/ark_mutation.lock"; _ark_has_mut_lock=0; export ARK_MUTATION_LOCK_HELD=0; export ARK_MUTATION_LOCK_PID=""; }}\n'
            f'wireguard_client_import "{self._b64(conf_bare_v6)}"\n'
        )
        self.assertEqual(r_direct.returncode, 0, r_direct.stderr)
        trace = lock_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("ACQUIRE:wireguard-client-import", trace)
        self.assertIn("RELEASE", trace)
        self.assertFalse((self.root / "tmp/ark_mutation.lock").exists())


if __name__ == "__main__":
    unittest.main()
