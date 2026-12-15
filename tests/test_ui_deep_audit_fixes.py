#!/usr/bin/env python3
"""
Suíte abrangente de regressão comportamental das correções P0/P1 da Auditoria Profunda (UI & Backend).
Cobre: STG-01/02, NW-01/02, SYS-01/02/03/23, WAN-01/02/03/04/05/09/10,
WIF-01/02/03/05/06/09, SEC-01/02/03, SL-01/02, SP-02 e UI-01/02/04/09.
"""
import json
import os
import re
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(__file__))
from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
COMMON_SH = REPO / "root/usr/lib/ark/common.sh"
STORAGE_SH = REPO / "root/usr/lib/ark/modules/storage_wol.sh"
NETWATCH_SH = REPO / "root/usr/lib/ark/modules/netwatch.sh"
NET_IPV6_SH = REPO / "root/usr/lib/ark/modules/network_ipv6_mwan.sh"
EZSETUP_SH = REPO / "root/usr/lib/ark/modules/ezsetup.sh"
SQM_SH = REPO / "root/usr/lib/ark/modules/sqm.sh"
HFSC_QOS = REPO / "root/usr/lib/sqm/ark_hfsc_fqcodel.qos"
WIFI_SH = REPO / "root/usr/lib/ark/modules/wifi.sh"
DEVICES_SH = REPO / "root/usr/lib/ark/modules/devices.sh"
ADBLOCK_SH = REPO / "root/usr/lib/ark/modules/adblock.sh"
SPEEDIFY_SH = REPO / "root/usr/lib/ark/modules/speedify.sh"
STARLINK_CGI = REPO / "root/www/cgi-bin/ark-starlink-telemetry"
STARLINK_SH = REPO / "root/usr/lib/ark/modules/starlink.sh"
IPV6_HYGIENE_HP = REPO / "root/etc/hotplug.d/iface/15-ark-ipv6-hygiene"


def _make_exec(path: Path, body: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o755)


class TestUIDeepAuditFixes(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def spy(self, name: str, body: str) -> Path:
        p = Path(self.sb.bin_dir) / name
        p.unlink(missing_ok=True)
        _make_exec(p, "#!/bin/sh\n" + body + "\n")
        return p

    # ------------------------------------------------------------------
    # STG-01: Bloqueio de eMMC/NVMe interno / PARTNAME / symlink em is_safe_usb_partition
    # ------------------------------------------------------------------
    def test_01_stg01_is_safe_usb_partition_blocks_emmc_nvme_and_allows_usb(self):
        sys_block = self.root / "sys/class/block"
        sys_devs = self.root / "sys/devices"

        # 1. Soldered eMMC (/dev/mmcblk0p1) with boot0 and device/type=MMC -> MUST BLOCK
        (sys_block / "mmcblk0boot0").mkdir(parents=True, exist_ok=True)
        (sys_block / "mmcblk0/device").mkdir(parents=True, exist_ok=True)
        (sys_block / "mmcblk0/device/type").write_text("MMC\n", encoding="utf-8")
        (sys_block / "mmcblk0/removable").write_text("0\n", encoding="utf-8")
        (sys_block / "mmcblk0p1").mkdir(parents=True, exist_ok=True)

        # 2. Internal PCIe NVMe (/dev/nvme0n1p1), removable=0, non-USB bus -> MUST BLOCK
        nvme_real = sys_devs / "pci0000:00/0000:00:01.0/nvme/nvme0/nvme0n1/nvme0n1p1"
        nvme_real.mkdir(parents=True, exist_ok=True)
        (sys_block / "nvme0n1").mkdir(parents=True, exist_ok=True)
        (sys_block / "nvme0n1/removable").write_text("0\n", encoding="utf-8")
        os.symlink(nvme_real, sys_block / "nvme0n1p1")

        # 3. USB disk with firmware/OS PARTNAME=rootfs (/dev/sda1) -> MUST BLOCK
        usb_fw_real = sys_devs / "platform/usb1/1-1/host0/target0:0:0/block/sda/sda1"
        usb_fw_real.mkdir(parents=True, exist_ok=True)
        (usb_fw_real / "uevent").write_text("PARTNAME=rootfs\n", encoding="utf-8")
        (sys_block / "sda").mkdir(parents=True, exist_ok=True)
        (sys_block / "sda/removable").write_text("1\n", encoding="utf-8")
        os.symlink(usb_fw_real, sys_block / "sda1")

        # 4. Real USB removable thumb drive (/dev/sdb1) -> MUST ALLOW
        usb_ok_real = sys_devs / "platform/usb1/1-2/host1/target1:0:0/block/sdb/sdb1"
        usb_ok_real.mkdir(parents=True, exist_ok=True)
        (usb_ok_real / "uevent").write_text("PARTNAME=ARK_USB_DATA\n", encoding="utf-8")
        (sys_block / "sdb").mkdir(parents=True, exist_ok=True)
        (sys_block / "sdb/removable").write_text("1\n", encoding="utf-8")
        os.symlink(usb_ok_real, sys_block / "sdb1")

        # 5. Symlinked /dev/sdc1 -> MUST BLOCK
        dev_dir = self.root / "dev"
        dev_dir.mkdir(parents=True, exist_ok=True)
        os.symlink("/dev/sdb1", dev_dir / "sdc1")

        for dev, expected_rc in [
            ("/dev/mmcblk0p1", 1),
            ("/dev/nvme0n1p1", 1),
            ("/dev/sda1", 1),
            ("/dev/sdc1", 1),
            ("/dev/sdb1", 0),
        ]:
            r = self.sb.run_sh(
                f'. "{COMMON_SH}"\n. "{STORAGE_SH}"\nis_safe_usb_partition "{dev}"\n'
            )
            self.assertEqual(
                r.returncode,
                expected_rc,
                f"is_safe_usb_partition({dev}) returned {r.returncode}, expected {expected_rc} (stderr={r.stderr})",
            )

    # ------------------------------------------------------------------
    # STG-02: KSMBD RO ACLs, firewall cleanup e bloqueio de flag -*
    # ------------------------------------------------------------------
    def test_02_stg02_ksmbd_ro_acls_firewall_cleanup_and_dash_user_guard(self):
        # 1. Flag injection -* em username deve falhar com exit 2
        r_flag = self.sb.run_control("ksmbd-user-action", "add", "-evil", "Pass1234", "ro")
        self.assertNotEqual(r_flag.returncode, 0, "Username iniciando com '-' deveria ser bloqueado")

        # 2. Usuarios RO e RW devem gerar read list, write list e veto files=/ark-netwatch/ no ksmbd.conf
        ksmbd_dir = self.root / "etc/ksmbd"
        ksmbd_dir.mkdir(parents=True, exist_ok=True)
        (ksmbd_dir / "ksmbdpwd.db").write_text("alice:hash1\nbob:hash2\n", encoding="utf-8")
        (ksmbd_dir / "ark_users_meta").write_text("alice:ro\nbob:rw\n", encoding="utf-8")
        self.sb.uci_set("ksmbd.@globals[0]=globals")
        conf_path = ksmbd_dir / "ksmbd.conf"
        conf_path.write_text(
            "[global]\n\tworkgroup = WORKGROUP\n\n[USB1]\n\tpath = /mnt/sda1\n\tread only = yes\n",
            encoding="utf-8",
        )

        r_acl = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{STORAGE_SH}"\nksmbd_apply_conf_acls\n')
        self.assertEqual(r_acl.returncode, 0, r_acl.stderr)
        conf_txt = conf_path.read_text(encoding="utf-8")
        self.assertIn("veto files = /ark-netwatch/", conf_txt)
        self.assertIn("read list = alice", conf_txt)
        self.assertIn("write list = bob", conf_txt)

        # 3. ksmbd_cleanup_firewall remove regras wan/guest/iot
        for z in ("wan", "guest", "iot"):
            self.sb.uci_set(f"firewall.ark_ksmbd_{z}=rule")
            self.sb.uci_set(f"firewall.ark_ksmbd_{z}.target=ACCEPT")
        r_fw = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{STORAGE_SH}"\nksmbd_cleanup_firewall\n')
        self.assertEqual(r_fw.returncode, 0, r_fw.stderr)
        for z in ("wan", "guest", "iot"):
            self.assertIn(self.sb.uci_get(f"firewall.ark_ksmbd_{z}"), ("", None))

    # ------------------------------------------------------------------
    # NW-01 & NW-02: Pre-NTP clock guard e tar symlink/path traversal guard
    # ------------------------------------------------------------------
    def test_03_nw01_pre_ntp_guard_and_nw02_tar_symlink_traversal_guard(self):
        # NW-01: Pre-2024 epoch ou uptime < 120s sem marcador NTP -> nao pronto (rc=1)
        r_old = self.sb.run_sh(
            f'ARK_TEST_PRE_NTP=1 . "{COMMON_SH}" && . "{NETWATCH_SH}" && _netwatch_clock_ready 1600000000 0'
        )
        self.assertNotEqual(r_old.returncode, 0)

        r_boot = self.sb.run_sh(
            f'ARK_NETWATCH_UPTIME_SEC=30 . "{COMMON_SH}" && . "{NETWATCH_SH}" && _netwatch_clock_ready 1750000000 0'
        )
        self.assertNotEqual(r_boot.returncode, 0)

        # Com marcador NTP sincronizado + epoch >= 2024 -> pronto (rc=0)
        ntp_marker = self.root / "tmp/ark-ntp-synced"
        ntp_marker.parent.mkdir(parents=True, exist_ok=True)
        ntp_marker.write_text("1\n", encoding="utf-8")
        r_ok = self.sb.run_sh(
            f'ARK_NETWATCH_UPTIME_SEC=30 . "{COMMON_SH}" && . "{NETWATCH_SH}" && _netwatch_clock_ready 1750000000 0'
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)

        # NW-02: netwatch_restore_persist bloqueia tar com symlink e tar com path traversal '..'
        persist_dir = self.root / "mnt/usb/ark-netwatch"
        persist_dir.mkdir(parents=True, exist_ok=True)
        snap = persist_dir / "snapshot.tar.gz"
        ram_dir = self.root / "tmp/ark-netwatch"

        def run_restore():
            return self.sb.run_sh(
                f'. "{COMMON_SH}"\n. "{NETWATCH_SH}"\n'
                f'netwatch_detect_storage_tier() {{ printf "usb|/mnt/usb|{persist_dir}|1|1000|500|1"; }}\n'
                f'netwatch_restore_persist\n'
            )

        # 2a. Symlink attack (minute.csv -> /etc/passwd)
        with tarfile.open(snap, "w:gz") as tf:
            ti = tarfile.TarInfo("minute.csv")
            ti.type = tarfile.SYMTYPE
            ti.linkname = "/etc/passwd"
            tf.addfile(ti)
        r_sym = run_restore()
        self.assertEqual(r_sym.returncode, 0, r_sym.stderr)
        self.assertFalse((ram_dir / "minute.csv").exists(), "Symlink tar deveria ter sido rejeitado!")

        # 2b. Path traversal attack (../pwned.txt)
        with tarfile.open(snap, "w:gz") as tf:
            payload = b"pwned\n"
            ti = tarfile.TarInfo("../pwned.txt")
            ti.size = len(payload)
            tf.addfile(ti, fileobj=os.fdopen(os.memfd_create("x") if hasattr(os, "memfd_create") else os.open(os.devnull, os.O_RDONLY), "rb") if False else __import__("io").BytesIO(payload))
        r_trav = run_restore()
        self.assertEqual(r_trav.returncode, 0, r_trav.stderr)
        self.assertFalse((self.root / "tmp/pwned.txt").exists(), "Path traversal tar nao foi bloqueado!")

        # 2c. Valid regular file (minute.csv) MUST restore cleanly
        with tarfile.open(snap, "w:gz") as tf:
            payload = b"ts,loss\n1750000000,0\n"
            ti = tarfile.TarInfo("minute.csv")
            ti.size = len(payload)
            tf.addfile(ti, fileobj=__import__("io").BytesIO(payload))
        r_good = run_restore()
        self.assertEqual(r_good.returncode, 0, r_good.stderr)
        self.assertTrue((ram_dir / "minute.csv").is_file())
        self.assertIn("1750000000,0", (ram_dir / "minute.csv").read_text(encoding="utf-8"))

    # ------------------------------------------------------------------
    # SYS-01: IP de resgate anti-colisao com gateway/sub-rede do Mestre
    # ------------------------------------------------------------------
    def test_04_sys01_rescue_ip_anti_collision_with_master_gateway(self):
        cases = [
            # (cand, ap_ip, ap_gw, ap_proto, forbidden_prefix, expected_ip)
            ("192.168.1.1", "192.168.1.50", "192.168.1.1", "static", "192.168.1.", "192.168.12.1"),
            ("192.168.12.1", "192.168.12.50", "192.168.12.1", "static", "192.168.12.", "192.168.13.1"),
            ("192.168.73.1", "10.0.0.50", "10.0.0.1", "static", "10.0.0.", "192.168.73.1"),
        ]
        for cand, ap_ip, ap_gw, ap_proto, bad_pfx, exp in cases:
            r = self.sb.run_sh(
                f'. "{COMMON_SH}"\n. "{NET_IPV6_SH}"\n'
                f'_ark_pick_safe_rescue_ip "{cand}" "{ap_ip}" "{ap_gw}" "{ap_proto}"\n'
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            got = r.stdout.strip()
            self.assertFalse(got.startswith(bad_pfx), f"Rescue IP {got} colidiu com {bad_pfx}")
            self.assertEqual(got, exp)

    # ------------------------------------------------------------------
    # SYS-02 / WAN-01 / WIF-01: Anti-DHCP/RA rogue em AP/HUB
    # ------------------------------------------------------------------
    def test_05_sys02_wan01_wif01_anti_rogue_dhcp_ra_in_ap_hub(self):
        # Conflito legado: network_mode=ap + role=master -> network_mode=ap DEVE prevalecer
        self.sb.uci_set("equipe_dashboard.main=main")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        self.sb.uci_set("equipe_dashboard.general=general")
        self.sb.uci_set("equipe_dashboard.general.role=master")
        self.sb.uci_set("dhcp.lan=dhcp")
        self.sb.uci_set("dhcp.lan.ignore=1")

        r_ap = self.sb.run_sh(f'. "{COMMON_SH}"\nark_is_satellite_or_ap\n')
        self.assertEqual(r_ap.returncode, 0, "ark_is_satellite_or_ap deve priorizar network_mode=ap sobre role=master")

        # set_ipv6_mode (ipv6-mode-set) bloqueado em AP/HUB e preserva dhcp.lan.ignore=1
        r_v6 = self.sb.run_control("ipv6-mode-set", "dual_stack")
        self.assertEqual(r_v6.returncode, 2, f"ipv6-mode-set deveria falhar com exit 2 em AP: {r_v6.stderr}")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ignore"), "1")

        # flush-stale-leases pula em modo L2 (AP/HUB) sem reiniciar dnsmasq nem purgar leases
        dm_log = self.root / "tmp/dnsmasq_calls.log"
        _make_exec(
            self.root / "etc/init.d/dnsmasq",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{dm_log}"\nexit 0\n',
        )
        r_flush = self.sb.run_control("flush-stale-leases")
        self.assertEqual(r_flush.returncode, 0, r_flush.stderr)
        flush_data = json.loads(r_flush.stdout)
        self.assertEqual(flush_data.get("skipped"), "l2_mode")
        self.assertEqual(flush_data.get("purged"), 0)
        self.assertFalse(dm_log.exists(), "dnsmasq nao deveria ser tocado em modo AP/HUB")
        self.assertEqual(self.sb.uci_get("dhcp.lan.ignore"), "1")

        # doctor-fix nao pode religar DHCP/RA em modo AP/HUB
        r_doc = self.sb.run_control("ark-doctor", "--fix", "--json")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.lan.ignore"), "1")

    # ------------------------------------------------------------------
    # SYS-03: ark_remove_opposite_profile preserva arquivos compartilhados em opkg
    # ------------------------------------------------------------------
    def test_06_sys03_remove_opposite_profile_preserves_shared_opkg_files(self):
        opkg_info = self.root / "usr/lib/opkg/info"
        opkg_info.mkdir(parents=True, exist_ok=True)
        (opkg_info / "luci-app-ark-router-full.list").write_text("/usr/sbin/equipe-dashboard-control\n", encoding="utf-8")
        (opkg_info / "luci-app-ark-router-full.control").write_text("Package: luci-app-ark-router-full\n", encoding="utf-8")
        opkg_status = self.root / "usr/lib/opkg/status"
        opkg_status.write_text(
            "Package: luci-app-ark-router-full\nStatus: install user installed\n\n"
            "Package: luci-app-ark-router\nStatus: install user installed\n\n",
            encoding="utf-8",
        )
        shared_bin = self.root / "usr/sbin/equipe-dashboard-control"
        shared_bin.parent.mkdir(parents=True, exist_ok=True)
        shared_bin.write_text("#!/bin/sh\necho intact\n", encoding="utf-8")

        opkg_log = self.root / "tmp/opkg_calls.log"
        self.spy(
            "opkg",
            f'printf "%s\\n" "$*" >> "{opkg_log}"\n'
            'if [ "$1" = "remove" ]; then echo "FORBIDDEN opkg remove!" >&2; exit 99; fi\n'
            'if [ "$1" = "status" ] && [ "$2" = "luci-app-ark-router-full" ]; then echo "Status: install user installed"; exit 0; fi\n'
            'exit 0',
        )

        r = self.sb.run_sh(
            f'. "{COMMON_SH}"\n. "{EZSETUP_SH}"\n'
            f'ark_remove_opposite_profile "luci-app-ark-router_2.2.37_all.ipk" "opkg"\n'
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(shared_bin.exists(), "Arquivo compartilhado foi apagado indevidamente!")
        self.assertFalse((opkg_info / "luci-app-ark-router-full.list").exists())
        st_txt = opkg_status.read_text(encoding="utf-8")
        self.assertNotIn("Package: luci-app-ark-router-full", st_txt)
        self.assertIn("Package: luci-app-ark-router", st_txt)
        if opkg_log.exists():
            self.assertNotIn("remove", opkg_log.read_text(encoding="utf-8"))

    # ------------------------------------------------------------------
    # WAN-04 / SYS-23: DMZ manual nao sobrescreve lease DHCP de outro MAC
    # ------------------------------------------------------------------
    def test_07_wan04_sys23_dmz_manual_does_not_overwrite_other_mac_lease(self):
        self.sb.uci_set("network.lan.ipaddr=192.168.1.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")
        self.sb.uci_set("dhcp.lan_pc=host")
        self.sb.uci_set("dhcp.lan_pc.name=PC-Gamer")
        self.sb.uci_set("dhcp.lan_pc.mac=AA:BB:CC:DD:EE:01")
        self.sb.uci_set("dhcp.lan_pc.ip=192.168.1.50")

        # Usuario informa IP manual 192.168.1.60 com MAC stale de outro host (192.168.1.50)
        r = self.sb.run_control("dmz-set", "1", "192.168.1.60", "AA:BB:CC:DD:EE:01", "PC-Gamer", "wan")
        self.assertEqual(r.returncode, 0, r.stderr)
        # Reserva estatica do PC-Gamer DEVE permanecer intacta em 192.168.1.50
        self.assertEqual(self.sb.uci_get("dhcp.lan_pc.ip"), "192.168.1.50")
        # Regra DMZ aponta para o IP manual 192.168.1.60 sem MAC/nome stale
        self.assertEqual(self.sb.uci_get("firewall.ark_dmz.dest_ip"), "192.168.1.60")
        self.assertIn(self.sb.uci_get("equipe_dashboard.dmz.mac"), ("", None))

    # ------------------------------------------------------------------
    # WAN-05: Anti-lockout exige SSID AP ativo (nao apenas radio disabled=0)
    # ------------------------------------------------------------------
    def test_08_wan05_anti_lockout_requires_active_wifi_ssid(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.disabled=0")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.ssid=ARK_TEST")
        self.sb.uci_set("wireless.default_radio0.disabled=1")

        # Radio ligado, mas SSID desabilitado -> NAO tem Wi-Fi ativo (rc=1)
        r1 = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{NET_IPV6_SH}"\nark_net_has_active_wifi_ssid\n')
        self.assertNotEqual(r1.returncode, 0, "Radio sem SSID ativo nao deve passar no anti-lockout")

        # Habilita SSID -> passa (rc=0)
        self.sb.uci_set("wireless.default_radio0.disabled=0")
        r2 = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{NET_IPV6_SH}"\nark_net_has_active_wifi_ssid\n')
        self.assertEqual(r2.returncode, 0, r2.stderr)

        # Desabilita radio mantendo SSID=0 -> falha novamente (rc=1)
        self.sb.uci_set("wireless.radio0.disabled=1")
        r3 = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{NET_IPV6_SH}"\nark_net_has_active_wifi_ssid\n')
        self.assertNotEqual(r3.returncode, 0, "SSID em radio desligado nao deve passar no anti-lockout")

    # ------------------------------------------------------------------
    # WAN-02 & WAN-03: baby_jumbo=probe, protecao MTU tunel e wan-save preserva campos omitidos
    # ------------------------------------------------------------------
    def test_09_wan02_wan03_baby_jumbo_probe_tunnel_mtu_and_wan_save_preserves_omitted(self):
        # WAN-03: wan-save sem macaddr/modem_ip/dns preserva valores existentes
        self.sb.uci_set("network.wan=interface")
        self.sb.uci_set("network.wan.proto=dhcp")
        self.sb.uci_set("network.wan.device=eth1")
        self.sb.uci_set("network.wan.macaddr=00:11:22:33:44:55")
        self.sb.uci_set("network.wan.peerdns=0")
        self.sb.uci_set("network.wan.dns=1.1.1.1 8.8.8.8")
        self.sb.uci_set("network.modem=interface")
        self.sb.uci_set("network.modem.proto=static")
        self.sb.uci_set("network.modem.ipaddr=192.168.100.2")

        r_save = self.sb.run_control("wan-save", "iface=wan", "proto=dhcp")
        self.assertEqual(r_save.returncode, 0, r_save.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.macaddr"), "00:11:22:33:44:55")
        self.assertIn("1.1.1.1", self.sb.uci_get("network.wan.dns") or "")
        self.assertEqual(self.sb.uci_get("network.modem.ipaddr"), "192.168.100.2")

        # WAN-02a: preset nao forca baby_jumbo=0 (preserva device_mtu=1508); baby_jumbo=probe com PMTUD 1500 aplica 1500/1508
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.mtu=1500")
        self.sb.uci_set("network.wan.device_mtu=1508")
        r_preset = self.sb.run_control("wan-optimize-set", "iface=wan", "preset=xpon_bridge")
        self.assertEqual(r_preset.returncode, 0, r_preset.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.device_mtu"), "1508")

        # Simular sonda PMTUD=1500 em macOS (sem /sys/class/net) via cache de sonda
        (self.root / "tmp/ark-mtu-probed-wan").write_text("1500\n", encoding="utf-8")
        self.spy("ip", 'echo "eth1: <UP> mtu 1508"; exit 0')
        r_probe = self.sb.run_control("wan-optimize-set", "iface=wan", "mtu_mode=auto", "baby_jumbo=probe")
        self.assertEqual(r_probe.returncode, 0, r_probe.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.mtu"), "1500")
        self.assertEqual(self.sb.uci_get("network.wan.device_mtu"), "1508")

        # WAN-02b: Tunel dslite protege MTU customizado (1452) contra sobrescrita para 1500
        self.sb.uci_set("network.wan.proto=dslite")
        self.sb.uci_set("network.wan.mtu=1452")
        self.sb.run_sh("uci -q delete network.wan.device_mtu; uci commit network")
        r_tun = self.sb.run_control("wan-optimize-set", "iface=wan", "mtu_mode=auto", "baby_jumbo=probe")
        self.assertEqual(r_tun.returncode, 0, r_tun.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.mtu"), "1452")

    # ------------------------------------------------------------------
    # WAN-09 / WAN-10 / WIF-06: SQM 0/0 rejeitado, HFSC limpa ingress em DOWNLINK=0, snapshot unificado
    # ------------------------------------------------------------------
    def test_10_wan09_wan10_wif06_sqm_zero_hfsc_ingress_and_unified_offload_snapshot(self):
        # WAN-09: sqm-save-v2 com enabled=1 e download=0 / upload=0 rejeitado com exit 2
        r_zero = self.sb.run_control("sqm-save-v2", "wan=wan1|wan|eth1|1|0|0|ethernet|44")
        self.assertEqual(r_zero.returncode, 2, f"SQM 0/0 ativo deveria falhar com exit 2: {r_zero.stderr}")

        # WAN-10: ark_hfsc_fqcodel.qos sqm_stop limpa ingress mesmo quando DOWNLINK=0
        tc_log = self.root / "tmp/tc_calls.log"
        sqm_lib = self.root / "tmp/sqm_lib"
        sqm_lib.mkdir(parents=True, exist_ok=True)
        (sqm_lib / "defaults.sh").write_text("# stub defaults\n", encoding="utf-8")
        tc_spy = self.spy("tc_hfsc_spy", f'printf "%s\\n" "$*" >> "{tc_log}"')
        r_hfsc = self.sb.run_sh(
            f'SQM_LIB_DIR="{sqm_lib}"\n'
            f'ARK_LIB_DIR="{COMMON_SH.parent}"\n'
            f'TC="{tc_spy}"\n'
            f'IP="true"\n'
            f'IFACE="eth1"\n'
            f'DEV="ifb4eth1"\n'
            f'DOWNLINK="0"\n'
            f'sqm_cleanup() {{ :; }}\n'
            f'do_modules() {{ :; }}\n'
            f'verify_qdisc() {{ return 0; }}\n'
            f'. "{HFSC_QOS}"\n'
            f'sqm_stop\n'
        )
        self.assertEqual(r_hfsc.returncode, 0, r_hfsc.stderr)
        tc_txt = tc_log.read_text(encoding="utf-8") if tc_log.exists() else ""
        self.assertIn("qdisc del dev eth1 ingress", tc_txt)

        # WIF-06: snapshot unificado sqm + dev_limits (single-WAN para testar restauracao limpa)
        self.sb.uci_set("mwan3.wan2.enabled=0")
        self.sb.uci_set("sqm.wan1.enabled=0")
        self.sb.uci_set("sqm.wan2.enabled=0")
        self.sb.uci_set("firewall.@defaults[0]=defaults")
        self.sb.uci_set("firewall.@defaults[0].flow_offloading=1")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff=device")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.mac=AA:BB:CC:DD:EE:FF")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.ip=192.168.1.90")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.limit_enabled=1")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.limit_down=20")

        r_sync1 = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{SQM_SH}"\nsync_sqm_flow_offload\n')
        self.assertEqual(r_sync1.returncode, 0, r_sync1.stderr)
        # dev_limits ativo -> salva snapshot e desliga flow_offloading mesmo com SQM=0
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.saved_flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("sqm.ark_offload_snapshot.enabled"), "0")

        # Remover dev_limits mantendo SQM=0 -> agora sim restaura flow_offloading=1
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.limit_enabled=0")
        self.sb.uci_set("equipe_devices.dev_aabbccddeeff.limit_down=0")
        r_sync2 = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{SQM_SH}"\nsync_sqm_flow_offload\n')
        self.assertEqual(r_sync2.returncode, 0, r_sync2.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")

    # ------------------------------------------------------------------
    # WIF-02 / WIF-03 / WIF-05 / WIF-09: WPA3 sem 11r, aberta->WPA key>=8, 6G intocado, MAC UPPERCASE
    # ------------------------------------------------------------------
    def test_11_wif02_wif03_wif05_wif09_wifi_security_6g_and_mac_uppercase(self):
        # WIF-02: WPA3/SAE limpa ieee80211r e mobility_domain
        self.sb.uci_set("wireless.radio1=wifi-device")
        self.sb.uci_set("wireless.radio1.band=5g")
        self.sb.uci_set("wireless.default_radio1=wifi-iface")
        self.sb.uci_set("wireless.default_radio1.device=radio1")
        self.sb.uci_set("wireless.default_radio1.mode=ap")
        self.sb.uci_set("wireless.default_radio1.network=lan")
        self.sb.uci_set("wireless.default_radio1.ssid=ARK_WPA3")
        self.sb.uci_set("wireless.default_radio1.encryption=sae")
        self.sb.uci_set("wireless.default_radio1.key=StrongPass123")
        self.sb.uci_set("wireless.default_radio1.ieee80211r=1")
        self.sb.uci_set("wireless.default_radio1.mobility_domain=cafe")

        r_san = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{WIFI_SH}"\n_wifi_sanitize_security_opts default_radio1 sae\n')
        self.assertEqual(r_san.returncode, 0, r_san.stderr)
        self.assertIn(self.sb.uci_get("wireless.default_radio1.ieee80211r"), ("", "0", None))
        self.assertIn(self.sb.uci_get("wireless.default_radio1.mobility_domain"), ("", None))

        # WIF-03: Rede aberta -> WPA2 exige senha >= 8 chars
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.ssid=ARK_OPEN")
        self.sb.uci_set("wireless.default_radio0.encryption=none")
        self.sb.run_sh("uci -q delete wireless.default_radio0.key; uci -q delete wireless.default_radio1.key; uci commit wireless")
        self.sb.uci_set("wireless.default_radio1.encryption=none")

        r_short = self.sb.run_control("wifi-settings", "main", "encryption=psk2", "password=1234567")
        self.assertNotEqual(r_short.returncode, 0, "Migrar aberta->WPA2 com senha < 8 chars deveria falhar")
        r_empty = self.sb.run_control("wifi-settings", "main", "encryption=psk2")
        self.assertNotEqual(r_empty.returncode, 0, "Migrar aberta->WPA2 sem senha deveria falhar")

        # WIF-05: ark_wifi_sync_5g_channels_for_country ignora band=6g (mesmo com hwmode=11a)
        self.sb.uci_set("wireless.radio2=wifi-device")
        self.sb.uci_set("wireless.radio2.band=6g")
        self.sb.uci_set("wireless.radio2.hwmode=11a")
        self.sb.uci_set("wireless.radio2.channel=37")
        r_6g = self.sb.run_sh(f'. "{COMMON_SH}"\nark_wifi_sync_5g_channels_for_country radio2 DE\n')
        self.assertEqual(r_6g.returncode, 0, r_6g.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio2.channel"), "37")

        # WIF-09: Fingerprinting normaliza MAC para UPPERCASE
        (self.root / "tmp/dhcp.leases").write_text(
            "1750000001 de:ad:be:ef:00:01 192.168.1.77 myphone *\n",
            encoding="utf-8",
        )
        r_fp = self.sb.run_sh(f'. "{COMMON_SH}"\n. "{DEVICES_SH}"\nget_device_fingerprints_raw\n')
        self.assertEqual(r_fp.returncode, 0, r_fp.stderr)
        fp = json.loads(r_fp.stdout)
        self.assertIn("DE:AD:BE:EF:00:01", fp)
        self.assertNotIn("de:ad:be:ef:00:01", fp)

    # ------------------------------------------------------------------
    # SEC-01 / SEC-02 / SEC-03: AdGuard YAML 5335 + awk sem python3 + chown + Dual-DoH circuit breaker
    # ------------------------------------------------------------------
    def test_12_sec01_sec02_sec03_adguard_yaml_awk_and_doh_circuit_breaker(self):
        # SEC-01: _adblock_yaml_write_user_rules roda em awk puro sem python3 e cria user_rules ausente
        agh_yaml = self.root / "etc/adguardhome/adguardhome.yaml"
        agh_yaml.parent.mkdir(parents=True, exist_ok=True)
        agh_yaml.write_text("http:\n  address: 127.0.0.1:3000\ndns:\n  port: 5335\n", encoding="utf-8")

        # Criar PATH isolado SEM python3
        no_py_bin = self.root / "tmp/no_py_bin"
        no_py_bin.mkdir(parents=True, exist_ok=True)
        for tool in ("sh", "awk", "mv", "rm", "chmod", "cat", "tr", "sed", "grep", "cut", "head", "tail", "mkdir", "touch"):
            found = __import__("shutil").which(tool)
            if found:
                os.symlink(found, no_py_bin / tool)
        r_awk = subprocess.run(
            [
                "/bin/sh",
                "-c",
                f'PATH="{no_py_bin}" ARK_ROOT="{self.root}" ARK_LIB_DIR="{COMMON_SH.parent}" '
                f'sh -c \'. "{ADBLOCK_SH}" && _adblock_yaml_write_user_rules "{agh_yaml}" "ads.bad.com" "ok.bank.com"\'',
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(r_awk.returncode, 0, r_awk.stderr)
        y_txt = agh_yaml.read_text(encoding="utf-8")
        self.assertIn("user_rules:", y_txt)
        self.assertIn("@@||ok.bank.com^$important", y_txt)
        self.assertIn("||ads.bad.com^", y_txt)

        # SEC-02: adblock.sh garante port 5335 e _adblock_fix_yaml_perms apos --check-config (AL-ARK-030)
        ab_src = ADBLOCK_SH.read_text(encoding="utf-8")
        self.assertIn("port: 5335", ab_src)
        self.assertIn("_adblock_fix_yaml_perms", ab_src)
        chk_idx = ab_src.find("--check-config")
        self.assertGreater(chk_idx, 0)
        self.assertIn("_adblock_fix_yaml_perms", ab_src[chk_idx : chk_idx + 1200])

        # SEC-03: Dual-DoH circuit breaker em ark_sync_doh_proxy e dns-turbo-doh-toggle sem blackhole DNS
        # 1. Sem binario https-dns-proxy -> ark_sync_doh_proxy retorna 1 e remove 127.0.0.1#5053/5054
        self.sb.run_sh("uci -q add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'; uci commit dhcp")
        r_doh_no = self.sb.run_sh(
            f'. "{COMMON_SH}"\n'
            f'ark_has_doh_proxy() {{ return 1; }}\n'
            f'ark_sync_doh_proxy turbo 1.1.1.1 8.8.8.8\n'
        )
        self.assertNotEqual(r_doh_no.returncode, 0, "ark_sync_doh_proxy deveria retornar 1 sem proxy")
        servers = self.sb.uci_get("dhcp.@dnsmasq[0].server") or ""
        self.assertNotIn("127.0.0.1#5053", servers, "Blackhole DNS 127.0.0.1#5053 nao deveria ficar no dnsmasq")

        # 2. Circuit breaker em common.sh valida pgrep + sockets UDP 5053 (13BD) / 5054 (13BE) antes de gravar dnsmasq
        common_src = COMMON_SH.read_text(encoding="utf-8")
        cb_start = common_src.find("ark_sync_doh_proxy()")
        cb_end = common_src.find("\n}\n", cb_start)
        cb_body = common_src[cb_start:cb_end]
        self.assertIn("pgrep -f 'https-dns-proxy'", cb_body)
        self.assertIn("13BD", cb_body)
        self.assertIn("13BE", cb_body)
        self.assertIn("Circuit Breaker:", cb_body)
        self.assertLess(cb_body.find("Circuit Breaker:"), cb_body.find("add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'"))

    # ------------------------------------------------------------------
    # SL-01 / SL-02 / SP-02: Starlink chmod 600, CGI ACL (::ffff:, lan*, readonly), Speedify sanitizer
    # ------------------------------------------------------------------
    def test_13_sl01_sl02_sp02_starlink_perms_cgi_acl_and_speedify_json_sanitizer(self):
        # SL-01: starlink-telemetry-toggle grava /etc/config/starlink_telemetry com permissao 0600
        sl_cfg = self.root / "etc/config/starlink_telemetry"
        sl_cfg.write_text("config telemetry 'main'\n\toption enabled '0'\n", encoding="utf-8")
        sl_cfg.chmod(0o644)
        r_sl = self.sb.run_control("starlink-telemetry-toggle", "0")
        self.assertEqual(r_sl.returncode, 0, r_sl.stderr)
        mode = stat.S_IMODE(sl_cfg.stat().st_mode)
        self.assertEqual(mode, 0o600, f"starlink_telemetry ficou {oct(mode)} em vez de 0600")

        # SL-02: CGI ACL normaliza ::ffff:, bloqueia porta DSA lan2 destacada e bloqueia metodo/acao mutante
        self.sb.uci_set("equipe_dashboard.starlink=starlink")
        self.sb.uci_set("equipe_dashboard.starlink.public_view=1")
        self.spy(
            "ip",
            'if printf "%s" "$*" | grep -q "192.168.1.50"; then echo "192.168.1.50 dev br-lan src 192.168.1.1"; exit 0; fi\n'
            'if printf "%s" "$*" | grep -q "192.168.1.66"; then echo "192.168.1.66 dev lan2 src 192.168.1.1"; exit 0; fi\n'
            'exit 1',
        )

        # ::ffff:192.168.1.50 via br-lan -> autorizado (nao 403)
        r_v4map = self.sb.run_sh(
            f'REMOTE_ADDR="::ffff:192.168.1.50" REQUEST_METHOD=GET QUERY_STRING="action=status" /bin/sh "{STARLINK_CGI}"'
        )
        self.assertEqual(r_v4map.returncode, 0, r_v4map.stderr)
        self.assertNotIn("Status: 403", r_v4map.stdout)

        # 192.168.1.66 via porta DSA destacada lan2 -> 403 Forbidden
        r_dsa = self.sb.run_sh(
            f'REMOTE_ADDR="192.168.1.66" REQUEST_METHOD=GET QUERY_STRING="action=status" /bin/sh "{STARLINK_CGI}"'
        )
        self.assertEqual(r_dsa.returncode, 0, r_dsa.stderr)
        self.assertIn("Status: 403", r_dsa.stdout)

        # POST ou mutacao -> bloqueado (somente leitura)
        r_post = self.sb.run_sh(
            f'REMOTE_ADDR="127.0.0.1" REQUEST_METHOD=POST QUERY_STRING="action=status" /bin/sh "{STARLINK_CGI}"'
        )
        self.assertEqual(r_post.returncode, 0, r_post.stderr)
        self.assertTrue("405" in r_post.stdout or "403" in r_post.stdout or '"ok":false' in r_post.stdout)

        # SP-02: Speedify JSON sanitizers (array & object)
        r_sp = self.sb.run_sh(
            f'. "{COMMON_SH}"\n. "{SPEEDIFY_SH}"\n'
            'printf "A1=%s\\n" "$(speedify_sanitize_json_array "not json garbage")"\n'
            'printf "A2=%s\\n" "$(speedify_sanitize_json_array \'[1,2]\')"\n'
            'printf "O1=%s\\n" "$(speedify_sanitize_json_object "<html>502</html>")"\n'
            'printf "O2=%s\\n" "$(speedify_sanitize_json_object \'{"ok":true}\')"\n'
        )
        self.assertEqual(r_sp.returncode, 0, r_sp.stderr)
        lines = dict(line.split("=", 1) for line in r_sp.stdout.strip().splitlines() if "=" in line)
        self.assertEqual(lines["A1"], "[]")
        self.assertEqual(lines["A2"], "[1,2]")
        self.assertEqual(lines["O1"], "{}")
        self.assertEqual(lines["O2"], '{"ok":true}')

    # ------------------------------------------------------------------
    # UI-01 / UI-02 / UI-04 / UI-09: render.js values/applyIpv6Mode, checkControlResult, po/es zero (ES)
    # ------------------------------------------------------------------
    def test_14_ui01_ui02_ui04_ui09_frontend_render_checkcontrolresult_and_es_po(self):
        # UI-01 & UI-02: render.js usa values(...) e define applyIpv6Mode chamando ipv6-mode-set
        render_src = (REPO / "src/modules/render.js").read_text(encoding="utf-8")
        self.assertIn("applyIpv6Mode:", render_src)
        self.assertIn("values(data.equipeDashboardConfig)", render_src)
        self.assertIn("values(data.networkConfig)", render_src)

        # UI-02 & UI-04 comportamento real em Node VM: checkControlResult + applyIpv6Mode
        node_script = r"""
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');
const fmtSrc = fs.readFileSync(process.argv[1], 'utf8');
const renSrc = fs.readFileSync(process.argv[2], 'utf8');
const calls = [];
const sandbox = {
  console, Promise, setTimeout, clearTimeout,
  window: { location: { reload: () => {} }, setTimeout, clearTimeout },
  document: { body: null, getElementById: () => null, querySelector: () => null },
  _t: s => s,
  E: (t, a, c) => ({ tag: t, attrs: a, children: c }),
  L: { resolveDefault: p => p },
  ui: { addNotification: (_t, msg, level) => { if (level === 'danger') throw new Error('unexpected error notification: ' + JSON.stringify(msg)); } },
  fs: {
    exec: async (cmd, args) => {
      calls.push([cmd, args]);
      return { code: 0, stdout: '{"ok":true}\n', stderr: '' };
    }
  },
  reloadSoon: () => {},
  reloadAfterExpectedDisconnect: () => false,
};
vm.createContext(sandbox);
vm.runInContext(fmtSrc, sandbox);
vm.runInContext(renSrc, sandbox);

// UI-04: valid JSON preceded by warning passes; truncated JSON throws; rc!=0 throws
sandbox.checkControlResult({ code: 0, stdout: 'Warning: minor\n{"ok":true}', stderr: '' }, 'fail');
assert.throws(() => sandbox.checkControlResult({ code: 0, stdout: '{"ok":true, "trunc":', stderr: '' }, 'fail'));
assert.throws(() => sandbox.checkControlResult({ code: 1, stdout: '', stderr: 'boom' }, 'fail'));

// UI-02: applyIpv6Mode exists and invokes equipe-dashboard-control ipv6-mode-set
const renderMethods = vm.runInContext('renderMethods', sandbox);
assert.strictEqual(typeof renderMethods.applyIpv6Mode, 'function');
Promise.resolve(renderMethods.applyIpv6Mode('ipv6_clat', null)).then(() => {
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(calls[0][0], '/usr/sbin/equipe-dashboard-control');
  assert.deepStrictEqual(Array.from(calls[0][1]), ['ipv6-mode-set', 'ipv6_clat']);
  console.log('NODE_OK');
  process.exit(0);
}).catch(err => {
  console.error(err);
  process.exit(1);
});
"""
        r_node = subprocess.run(
            ["node", "-e", node_script, str(REPO / "src/core/formatters.js"), str(REPO / "src/modules/render.js")],
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(r_node.returncode, 0, f"Node VM check failed: {r_node.stderr}\n{r_node.stdout}")
        self.assertIn("NODE_OK", r_node.stdout)

        # UI-09: po/es/ark.po e i18n.es.js com ZERO tags ' (ES)'
        es_po = (REPO / "po/es/ark.po").read_text(encoding="utf-8")
        es_js = (REPO / "root/www/luci-static/resources/view/equipe-dashboard/i18n.es.js").read_text(encoding="utf-8")
        self.assertEqual(len(re.findall(r" \(ES\)", es_po)), 0, "Encontradas tags ' (ES)' em po/es/ark.po!")
        self.assertEqual(len(re.findall(r" \(ES\)", es_js)), 0, "Encontradas tags ' (ES)' em i18n.es.js!")

    # ------------------------------------------------------------------
    # SYS-02 / WAN-01 / WIF-01 (#145/#146): ark_sync_lan_ipv6_dns e 15-ark-ipv6-hygiene bloqueados em AP/HUB
    # ------------------------------------------------------------------
    def test_15_sys02_ark_sync_lan_ipv6_dns_and_hotplug_blocked_in_ap_hub(self):
        odhcpd_log = self.root / "tmp/odhcpd_calls.log"
        _make_exec(
            self.root / "etc/init.d/odhcpd",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{odhcpd_log}"\nexit 0\n',
        )
        for mode in ("ap", "hub"):
            with self.subTest(mode=mode):
                odhcpd_log.unlink(missing_ok=True)
                (self.root / "tmp/ark-ipv6-hygiene.ts").unlink(missing_ok=True)
                (self.root / "tmp/ark-ipv6-hotplug.ts").unlink(missing_ok=True)
                self.sb.uci_set("equipe_dashboard.main=main")
                self.sb.uci_set(f"equipe_dashboard.main.network_mode={mode}")
                self.sb.uci_set("dhcp.lan=dhcp")
                self.sb.uci_set("dhcp.lan.ignore=1")
                self.sb.run_sh("uci -q delete dhcp.lan.dhcpv6; uci -q delete dhcp.lan.ra; uci commit dhcp")

                # 1. Chamada direta a ark_sync_lan_ipv6_dns nao pode ativar dhcpv6='server' nem reiniciar odhcpd
                r_sync = self.sb.run_sh(
                    f'. "{COMMON_SH}"\n. "{NET_IPV6_SH}"\nark_sync_lan_ipv6_dns\n'
                )
                self.assertEqual(r_sync.returncode, 0, r_sync.stderr)
                self.assertIn(self.sb.uci_get("dhcp.lan.dhcpv6"), ("", "disabled", None))
                self.assertEqual(self.sb.uci_get("dhcp.lan.ignore"), "1")
                self.assertFalse(odhcpd_log.exists(), f"odhcpd nao deve ser acionado em modo {mode}")

                # 2. Hotplug 15-ark-ipv6-hygiene em ifup lan deve sair limpo sem rodar hygiene nem gravar .ts
                r_hp = self.sb.run_sh(
                    f'ACTION=ifup INTERFACE=lan ARK_LIB_DIR="{COMMON_SH.parent}" /bin/sh "{IPV6_HYGIENE_HP}"'
                )
                self.assertEqual(r_hp.returncode, 0, r_hp.stderr)
                self.assertFalse(
                    (self.root / "tmp/ark-ipv6-hygiene.ts").exists(),
                    f"15-ark-ipv6-hygiene nao deve rodar ark_ipv6_prefix_hygiene em modo {mode}",
                )
                self.assertIn(self.sb.uci_get("dhcp.lan.dhcpv6"), ("", "disabled", None))
                self.assertFalse(odhcpd_log.exists(), f"hotplug nao deve acionar odhcpd em modo {mode}")

        # 3. Subshell assincrono (sleep 3) do hotplug mantem re-checagem defensiva L2
        hp_src = IPV6_HYGIENE_HP.read_text(encoding="utf-8")
        sleep_pos = hp_src.find("sleep 3")
        self.assertGreater(sleep_pos, 0)
        self.assertIn("ark_is_satellite_or_ap", hp_src[sleep_pos:])
        self.assertIn("ark_is_hub_mode", hp_src[sleep_pos:])

    # ------------------------------------------------------------------
    # NW-11 regressao: SVG timeline/chart NetWatch sob 'use strict' + i18n dinamico
    # ------------------------------------------------------------------
    def test_16_nw11_netwatch_svg_renders_strict_mode_and_dynamic_i18n(self):
        node_script = r"""
'use strict';
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');

function makeNode(tag) {
  return {
    tagName: tag,
    attrs: {},
    style: {},
    children: [],
    listeners: {},
    textContent: '',
    setAttribute(k, v) { this.attrs[k] = String(v); },
    getAttribute(k) { return this.attrs[k]; },
    appendChild(c) { this.children.push(c); return c; },
    addEventListener(ev, fn) { (this.listeners[ev] = this.listeners[ev] || []).push(fn); },
    getBoundingClientRect() { return { left: 0, width: 760, top: 0, height: 266 }; },
  };
}

const doc = {
  createElementNS(ns, tag) { return makeNode(tag); },
  createElement(tag) { return makeNode(tag); },
};

const nwCode = fs.readFileSync(process.argv[1], 'utf8');
const fmtCode = fs.readFileSync(process.argv[2], 'utf8');

const ctx = {
  console,
  Math, Number, String, Array, Object, Date, RegExp, JSON,
  parseInt, parseFloat, isNaN, isFinite,
  document: doc,
  window: { _t: (s) => s },
  globalThis: { _t: (s) => s },
  E: (tag, attrs, kids) => ({ tagName: tag, attrs: attrs || {}, children: kids || [] }),
  _t: (s) => s,
  L: { bind: (fn, thisArg) => fn.bind(thisArg) },
};
vm.createContext(ctx);
vm.runInContext("'use strict';\n" + nwCode + "\nthis.__nw = netwatchMethods;", ctx);

const nw = Object.create(ctx.__nw);
nw._netwatchLastStatus = {
  targets_raw: '9.9.9.9|Quad9|both|53;208.67.222.222|OpenDNS|icmp|53',
  incidents: [],
};

const pts = [
  { ts: 1796824866, label: '11:01:06', code: 'HEALTHY', icmp_ms: 4.3, icmp2_ms: 14.1, udp_ms: 4.7, jitter_ms: 0.1, loss_pct: 0.0, samples: 2, drops: 0 },
  { ts: 1796824868, label: '11:01:08', code: 'HEALTHY', icmp_ms: 4.2, icmp2_ms: 14.2, udp_ms: 5.1, jitter_ms: 0.2, loss_pct: 0.0, samples: 2, drops: 0 },
  { ts: 1796824870, label: '11:01:10', code: 'HEALTHY', icmp_ms: 4.5, icmp2_ms: 14.0, udp_ms: 4.9, jitter_ms: 0.1, loss_pct: 0.0, samples: 2, drops: 0 },
];
const hist = { window: '5m', window_sec: 300, slot_sec: 2, active_samples: 6, total_drops: 0, points: pts, events: [] };
const inspectEl = { textContent: '' };

const tlSvg = nw._netwatchRenderTimelineSvg(pts, inspectEl, 2, hist);
assert.strictEqual(tlSvg.tagName, 'svg', 'Timeline SVG deve renderizar <svg>');
const tlHits = tlSvg.children.filter((c) => c.tagName === 'rect' && c.listeners.mouseenter);
assert.ok(tlHits.length >= 3, 'Timeline deve criar hit slots interativos');
tlHits[0].listeners.mouseenter[0]();
assert.ok(inspectEl.textContent.includes('9.9.9.9'), 'Timeline hover deve usar target primario configurado: ' + inspectEl.textContent);
assert.ok(inspectEl.textContent.includes('208.67.222.222'), 'Timeline hover deve usar target secundario configurado: ' + inspectEl.textContent);

inspectEl.textContent = '';
const chartSvg = nw._netwatchRenderChartSvg(pts, 'latency', 'both', inspectEl, 2, hist, null);
assert.strictEqual(chartSvg.tagName, 'svg', 'Chart SVG deve renderizar <svg>');
const chartHit = chartSvg.children.find((c) => c.listeners && c.listeners.mousemove);
assert.ok(chartHit, 'Chart SVG deve registrar listener mousemove');
chartHit.listeners.mousemove[0]({ clientX: 200 });
assert.ok(inspectEl.textContent.includes('9.9.9.9'), 'Chart hover deve usar target primario configurado: ' + inspectEl.textContent);
assert.ok(inspectEl.textContent.includes('208.67.222.222'), 'Chart hover deve usar target secundario configurado: ' + inspectEl.textContent);

// Validar traducao dinamica dos rotulos de hardware/trace do NetWatch em EN e ES
const fmtCtx = { console, RegExp, String, Object, Array, Number, Math };
vm.createContext(fmtCtx);
vm.runInContext(
  "var dashboardLanguage = 'en'; var EN = {}; var ES = {};\n" +
  fmtCode +
  "\nthis.__tr = function(lang, s) { dashboardLanguage = lang; return translateText(s); };",
  fmtCtx
);
assert.strictEqual(fmtCtx.__tr('en', 'RAM + Flash Compactada (7 dias)'), 'RAM + Compressed Flash (7 days)');
assert.strictEqual(fmtCtx.__tr('es', 'RAM + Flash Compactada (7 dias)'), 'RAM + Flash Comprimida (7 días)');
assert.strictEqual(
  fmtCtx.__tr('en', 'Último salto responsivo até 1.1.1.1: salto 2 (192.168.18.254)'),
  'Last responsive hop to 1.1.1.1: hop 2 (192.168.18.254)'
);
console.log('NETWATCH_SVG_OK');
"""
        r_node = subprocess.run(
            ["node", "-e", node_script, str(REPO / "src/modules/netwatch.js"), str(REPO / "src/core/formatters.js")],
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(r_node.returncode, 0, f"NetWatch SVG Node check failed: {r_node.stderr}\n{r_node.stdout}")
        self.assertIn("NETWATCH_SVG_OK", r_node.stdout)


if __name__ == "__main__":
    unittest.main()
