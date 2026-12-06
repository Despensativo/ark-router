#!/usr/bin/env python3
"""
Onda 1 TDD Regression Suite — Sub-Lote 1B + Doctor / Wi-Fi / DHCP-Sanitize:
- L3-P0-211: Allow_DHCPv6 without fc00::/6 + Allow-MLD restoration
- L3-P0-212 & F0-P0-01: RFC 9096 dual-version odhcpd (piodir + piofolder, no ra_useleasetime)
- L3-P0-213: sync_ipv6_clat_tunnel validates 464xlat before network.wan.defaultroute='0'
- L3-P0-214: disable_ipv6_full creates equipe_dashboard.ipv6 before saved_ula, disables stock
             rules with saved_disabled_fw_rules (preserving custom user rules), keeps lo IPv6
- L3-P0-303: 15-ark-ipv6-hygiene separate debounce (/tmp/ark-ipv6-hotplug.ts) + sleep 3 +
             ARK_IPV6_HYGIENE_FORCE=1 in both 15-ark-ipv6-hygiene and 10-ark-ipv6-hygiene
- L4-P0-70:  doctor.sh never calls time_save_clock or writes /etc/ark-clock.epoch in readonly/ARK_ROOT
- L4-P0-71:  doctor.sh unifies lock directory via ark_doctor_lock_dir (/var/lock -> /tmp)
- L4-P0-72:  doctor_get_status isolated under ARK_ROOT + locked on cold-start; direct doctor.sh --fix
             acquires ark_mutation.lock
- L4-P0-75:  doctor.sh Block #11 recreates only wan6 without overwriting equipe_dashboard.ipv6.mode
- L4-P0-76:  doctor.sh never runs rm -rf /tmp/odhcpd-piodir/*, removes *feca:* heuristic,
             protects AP mode routes, and cites piodir/piofolder in messages
- L4-P0-05:  wifi.sh wifi_enhancer_run_upgrade atomic lockdir, _ark_has_mut_lock=0 in bg dispatch,
             apk update before /etc/apk/world backup/edit, opkg rollback, Stage 5 WNM verification
- L4-P0-08:  99-ark-router-wifi defaults_applied=1 first-run guard & wifi_user_disabled=1 respect
- F0-P0-02 / L5B-P0-104: 99-ark-router-dhcp-sanitize AdGuardHome ujail /var/lib/adguardhome paths,
             adguardhome.config.config support, and chmod 0600 (never 644)
- L5B-P0-105: 99-ark-router-dhcp-sanitize never overwrites /usr/bin/wget
"""
import json
import os
import stat
import subprocess
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
NET_V6 = REPO / "root/usr/lib/ark/modules/network_ipv6_mwan.sh"
DOCTOR_SH = REPO / "root/usr/lib/ark/modules/doctor.sh"
WIFI_SH = REPO / "root/usr/lib/ark/modules/wifi.sh"
HP15 = REPO / "root/etc/hotplug.d/iface/15-ark-ipv6-hygiene"
ODHCP10 = REPO / "root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene"
UCI_WIFI = REPO / "root/etc/uci-defaults/99-ark-router-wifi"
UCI_DHCP = REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"


class TestOnda1Ipv6DoctorWifi(unittest.TestCase):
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

    def test_01_l3_p0_211_allow_dhcpv6_no_fc00_and_allow_mld_restored(self):
        # 1. Start with clean firewall (no Allow-DHCPv6, no Allow-MLD)
        r1 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'restore_ipv6_firewall_rules\n'
            'uci commit firewall\n'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.name"), "Allow-DHCPv6")
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.src"), "wan")
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.proto"), "udp")
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.dest_port"), "546")
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.dest_ip"), "fe80::/10")
        self.assertIsNone(self.sb.uci_get("firewall.Allow_DHCPv6.src_ip"))
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.family"), "ipv6")
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.target"), "ACCEPT")

        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.name"), "Allow-MLD")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.src"), "wan")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.proto"), "icmp")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.src_ip"), "fe80::/10")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.family"), "ipv6")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.target"), "ACCEPT")
        mld_types = self.sb.uci_get("firewall.Allow_MLD.icmp_type") or ""
        for code in ("130/0", "131/0", "132/0", "143/0"):
            self.assertIn(code, mld_types)

        # 2. Legacy Allow_DHCPv6 with fc00::/6 gets sanitized on restore
        self.sb.uci_set("firewall.Allow_DHCPv6.src_ip=fc00::/6")
        self.sb.uci_set("firewall.Allow_DHCPv6.dest_ip=fc00::/6")
        r2 = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'restore_ipv6_firewall_rules\n'
            'uci commit firewall\n'
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertIsNone(self.sb.uci_get("firewall.Allow_DHCPv6.src_ip"))
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.dest_ip"), "fe80::/10")

    def test_02_l3_p0_212_and_f0_p0_01_rfc9096_piodir_piofolder_and_no_ra_useleasetime(self):
        # Seed legacy/broken RFC 9096 keys
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("dhcp.lan.ra=server")
        self.sb.uci_set("dhcp.lan.ra_useleasetime=0")
        self.sb.uci_set("dhcp.lan.ra_prefer_old=1")

        # 1. 99-ark-router-dhcp-sanitize writes piodir AND piofolder and removes ra_useleasetime
        r_san = self.sb.run_sh(f'sh "{UCI_DHCP}"')
        self.assertEqual(r_san.returncode, 0, r_san.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piodir"), "/tmp/odhcpd-piodir")
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piofolder"), "/tmp/odhcpd-piodir")
        self.assertEqual(self.sb.uci_get("dhcp.lan.max_preferred_lifetime"), "45m")
        self.assertEqual(self.sb.uci_get("dhcp.lan.max_valid_lifetime"), "90m")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ra_useleasetime"))
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ra_prefer_old"))

        # 2. Doctor audit sees OK with piodir/piofolder message
        r_doc = self.sb.run_control("doctor-run")
        self.assertEqual(r_doc.returncode, 0, r_doc.stderr)
        checks = json.loads(r_doc.stdout)["checks"]
        rfc_chk = next(c for c in checks if "RFC 9096" in c["name"])
        self.assertEqual(rfc_chk["status"], "OK")
        self.assertIn("piodir/piofolder", rfc_chk["message"])

        # 3. Remove piofolder -> doctor-run warns and doctor-fix restores BOTH piodir + piofolder
        self.sb.run_sh("uci -q delete dhcp.odhcpd.piofolder; uci -q set dhcp.lan.ra_useleasetime=0; uci commit dhcp")
        r_warn = self.sb.run_control("doctor-run")
        self.assertEqual(r_warn.returncode, 0, r_warn.stderr)
        rfc_warn = next(c for c in json.loads(r_warn.stdout)["checks"] if "RFC 9096" in c["name"])
        self.assertEqual(rfc_warn["status"], "WARN")
        self.assertIn("piodir/piofolder", rfc_warn["message"])

        r_fix = self.sb.run_control("doctor-fix")
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piodir"), "/tmp/odhcpd-piodir")
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piofolder"), "/tmp/odhcpd-piodir")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ra_useleasetime"))

    def test_03_l3_p0_213_clat_validates_464xlat_before_defaultroute_zero(self):
        # Force Cloudflare WARP registration to fail (no wg binary, no saved creds)
        self._spy("wg", "exit 1")
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.uci_set("network.wan.defaultroute=1")
        self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")

        # Case A: /lib/netifd/proto/464xlat.sh missing -> MUST abort preserving defaultroute='1'
        r_abort = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'set_ipv6_mode ipv6_clat\n'
        )
        self.assertNotEqual(r_abort.returncode, 0, "ipv6_clat must fail when WARP and 464xlat are unavailable")
        self.assertIn("464xlat", r_abort.stderr)
        self.assertEqual(self.sb.uci_get("network.wan.defaultroute"), "1")
        self.assertIsNone(self.sb.uci_get("network.ark_clat6"))
        self.assertNotEqual(self.sb.uci_get("equipe_dashboard.ipv6.mode"), "ipv6_clat")

        # Case B: /lib/netifd/proto/464xlat.sh present -> succeeds and configures 464xlat
        xlat_sh = self.root / "lib/netifd/proto/464xlat.sh"
        xlat_sh.parent.mkdir(parents=True, exist_ok=True)
        xlat_sh.write_text("#!/bin/sh\n", encoding="utf-8")
        r_ok = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'sync_ipv6_clat_tunnel\n'
        )
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertEqual(self.sb.uci_get("network.ark_clat6.proto"), "464xlat")
        self.assertEqual(self.sb.uci_get("network.wan.defaultroute"), "0")

    def test_04_l3_p0_214_disable_ipv6_full_saves_ula_disables_stock_rules_preserves_custom_and_lo(self):
        # Delete equipe_dashboard.ipv6 section completely to test first-time saved_ula creation
        self.sb.run_sh("uci -q delete equipe_dashboard.ipv6; uci commit equipe_dashboard")
        self.sb.uci_set("network.globals=globals")
        self.sb.uci_set("network.globals.ula_prefix=fd12:3456:789a::/48")

        # Create stock IPv6 rules + a custom user IPv6 rule
        self.sb.uci_set("firewall.Allow_DHCPv6=rule")
        self.sb.uci_set("firewall.Allow_DHCPv6.name=Allow-DHCPv6")
        self.sb.uci_set("firewall.Allow_DHCPv6.family=ipv6")
        self.sb.uci_set("firewall.Allow_MLD=rule")
        self.sb.uci_set("firewall.Allow_MLD.name=Allow-MLD")
        self.sb.uci_set("firewall.Allow_MLD.family=ipv6")
        self.sb.uci_set("firewall.custom_user_v6=rule")
        self.sb.uci_set("firewall.custom_user_v6.name=My-Custom-WireGuard-v6")
        self.sb.uci_set("firewall.custom_user_v6.family=ipv6")
        self.sb.uci_set("firewall.custom_user_v6.target=ACCEPT")

        r_dis = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'disable_ipv6_full\n'
        )
        self.assertEqual(r_dis.returncode, 0, r_dis.stderr)

        # 1. saved_ula captured even when equipe_dashboard.ipv6 did not previously exist
        self.assertEqual(self.sb.uci_get("equipe_dashboard.ipv6.saved_ula"), "fd12:3456:789a::/48")
        self.assertIsNone(self.sb.uci_get("network.globals.ula_prefix"))

        # 2. Custom user IPv6 rule preserved intact (neither deleted nor disabled)
        self.assertEqual(self.sb.uci_get("firewall.custom_user_v6.name"), "My-Custom-WireGuard-v6")
        self.assertIsNone(self.sb.uci_get("firewall.custom_user_v6.enabled"))

        # 3. Stock rules disabled (not deleted) and recorded in saved_disabled_fw_rules
        self.assertEqual(self.sb.uci_get("firewall.Allow_DHCPv6.enabled"), "0")
        self.assertEqual(self.sb.uci_get("firewall.Allow_MLD.enabled"), "0")
        saved_fw = self.sb.uci_get("equipe_dashboard.ipv6.saved_disabled_fw_rules") or ""
        self.assertIn("Allow_DHCPv6", saved_fw)
        self.assertIn("Allow_MLD", saved_fw)

        # 4. sysctl file must NEVER disable loopback IPv6 (net.ipv6.conf.lo.disable_ipv6=1)
        sysctl_file = self.root / "etc/sysctl.d/99-ark-router-disable-ipv6.conf"
        self.assertTrue(sysctl_file.exists())
        sysctl_txt = sysctl_file.read_text(encoding="utf-8")
        self.assertNotIn("net.ipv6.conf.lo.disable_ipv6=1", sysctl_txt)
        self.assertIn("net.ipv6.conf.lo.disable_ipv6=0", sysctl_txt)

        # 5. Re-enabling Dual-Stack restores saved_ula and re-enables saved_disabled_fw_rules
        r_en = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/validation.sh"\n'
            '. "$ARK_LIB_DIR/modules/network_ipv6_mwan.sh"\n'
            'enable_ipv6_dual_stack\n'
        )
        self.assertEqual(r_en.returncode, 0, r_en.stderr)
        self.assertEqual(self.sb.uci_get("network.globals.ula_prefix"), "fd12:3456:789a::/48")
        self.assertIsNone(self.sb.uci_get("firewall.Allow_DHCPv6.enabled"))
        self.assertIsNone(self.sb.uci_get("firewall.Allow_MLD.enabled"))
        self.assertIsNone(self.sb.uci_get("equipe_dashboard.ipv6.saved_disabled_fw_rules"))

    def test_05_l3_p0_303_ipv6_hygiene_separate_debounce_and_force_second_pass(self):
        hp15_src = HP15.read_text(encoding="utf-8")
        odhcp10_src = ODHCP10.read_text(encoding="utf-8")

        self.assertIn("ark-ipv6-hotplug.ts", hp15_src)
        self.assertIn("sleep 3", hp15_src)
        self.assertIn("ARK_IPV6_HYGIENE_FORCE=1 ark_ipv6_prefix_hygiene", hp15_src)
        self.assertIn("sleep 3", odhcp10_src)
        self.assertIn("ARK_IPV6_HYGIENE_FORCE=1 ark_ipv6_prefix_hygiene", odhcp10_src)

        # Runtime test of 15-ark-ipv6-hygiene with custom ARK_LIB_DIR spy
        fake_lib = self.root / "fake_lib"
        fake_lib.mkdir(parents=True, exist_ok=True)
        calls_log = self.root / "tmp/hyg_calls.log"
        (fake_lib / "common.sh").write_text(
            f'ark_ipv6_prefix_hygiene() {{ printf "FORCE=%s\\n" "${{ARK_IPV6_HYGIENE_FORCE:-0}}" >> "{calls_log}"; }}\n',
            encoding="utf-8",
        )

        # 1st trigger runs and writes ark-ipv6-hotplug.ts
        r1 = self.sb.run_sh(f'ARK_LIB_DIR="{fake_lib}" ACTION=ifup INTERFACE=wan /bin/sh "{HP15}"')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertTrue((self.root / "tmp/ark-ipv6-hotplug.ts").exists())
        self.assertEqual(calls_log.read_text(encoding="utf-8").splitlines(), ["FORCE=0"])

        # Immediate 2nd trigger is debounced by ark-ipv6-hotplug.ts
        r2 = self.sb.run_sh(f'ARK_LIB_DIR="{fake_lib}" ACTION=ifupdate INTERFACE=wan /bin/sh "{HP15}"')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(calls_log.read_text(encoding="utf-8").splitlines(), ["FORCE=0"])

        # Runtime test of 10-ark-ipv6-hygiene with fast sleep spy -> 2nd pass gets FORCE=1
        calls_log.unlink()
        self._spy("sleep", "exit 0")
        r3 = self.sb.run_sh(f'ARK_LIB_DIR="{fake_lib}" /bin/sh "{ODHCP10}" wan6 updated')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        # Wait briefly for background subshell to finish
        for _ in range(40):
            if calls_log.exists() and len(calls_log.read_text(encoding="utf-8").splitlines()) >= 2:
                break
            time.sleep(0.05)
        self.assertEqual(calls_log.read_text(encoding="utf-8").splitlines(), ["FORCE=0", "FORCE=1"])

    def test_06_l4_p0_70_71_72_doctor_no_flash_clock_unified_lock_and_direct_fix_mut_lock(self):
        doc_src = DOCTOR_SH.read_text(encoding="utf-8")
        # L4-P0-70: doctor.sh never calls time_save_clock
        self.assertNotIn("time_save_clock", doc_src)

        r_auto = self.sb.run_control("ark-doctor", "--auto")
        self.assertEqual(r_auto.returncode, 0, r_auto.stderr)
        self.assertFalse((self.root / "etc/ark-clock.epoch").exists())

        # L4-P0-71: when ${ARK_ROOT}/var/lock exists, doctor.sh uses /var/lock/ark-doctor.lockdir
        var_lock = self.root / "var/lock"
        var_lock.mkdir(parents=True, exist_ok=True)
        vlock = var_lock / "ark-doctor.lockdir"
        vlock.mkdir()
        (vlock / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")

        r_busy = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/doctor.sh"\n'
            'sleep() { :; }\n'
            'handle_doctor doctor-run\n'
        )
        self.assertEqual(r_busy.returncode, 0, r_busy.stderr)
        self.assertTrue(json.loads(r_busy.stdout).get("busy"), "doctor-run must honor /var/lock/ark-doctor.lockdir")

        # L4-P0-72: cold-start doctor-status acquires ark-doctor.lockdir (returns busy) & isolated under ARK_ROOT
        (self.root / "tmp/ark-doctor-last.json").unlink(missing_ok=True)
        r_status_busy = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/doctor.sh"\n'
            'sleep() { :; }\n'
            'handle_doctor doctor-status\n'
        )
        self.assertEqual(r_status_busy.returncode, 0, r_status_busy.stderr)
        self.assertTrue(json.loads(r_status_busy.stdout).get("busy"), "cold-start doctor-status must serialize via lockdir")

        # Clean var/lock lockdir for direct --fix mutation lock test
        (vlock / "pid").unlink()
        vlock.rmdir()

        # L4-P0-72: direct invocation of doctor.sh --fix MUST acquire ark_mutation.lock
        mut_lock = self.root / "tmp/ark_mutation.lock"
        mut_lock.mkdir(parents=True, exist_ok=True)
        (mut_lock / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")
        self._spy("sleep", "exit 0")
        r_blocked = self.sb.run_sh(f'sh "{DOCTOR_SH}" --fix --json')
        self.assertNotEqual(r_blocked.returncode, 0, "Direct doctor.sh --fix must fail when ark_mutation.lock is held")
        self.assertTrue((mut_lock / "pid").exists(), "Held ark_mutation.lock must not be stolen")

        # Release foreign mutation lock -> direct doctor.sh --fix succeeds and releases mutation lock cleanly
        (mut_lock / "pid").unlink()
        mut_lock.rmdir()
        r_direct = self.sb.run_sh(f'sh "{DOCTOR_SH}" --fix --json')
        self.assertEqual(r_direct.returncode, 0, r_direct.stderr)
        self.assertFalse(mut_lock.exists(), "Direct doctor.sh --fix must release ark_mutation.lock on exit")

    def test_07_l4_p0_75_76_doctor_preserves_ipv6_mode_piodir_no_feca_and_ap_routes(self):
        doc_src = DOCTOR_SH.read_text(encoding="utf-8")
        # L4-P0-76: zero rm -rf /tmp/odhcpd-piodir and zero feca heuristic
        self.assertNotIn("rm -rf /tmp/odhcpd-piodir", doc_src)
        self.assertNotIn("feca", doc_src.lower())

        # L4-P0-75: missing wan6 in non-dual_stack modes must NOT overwrite equipe_dashboard.ipv6.mode
        for mode in ("selective", "nptv6", "ipv6_only", "ipv6_clat"):
            with self.subTest(ipv6_mode=mode):
                self.sb.run_sh("uci -q delete network.wan6; uci commit network")
                self.sb.uci_set("equipe_dashboard.ipv6=ipv6")
                self.sb.uci_set(f"equipe_dashboard.ipv6.mode={mode}")
                r_fix = self.sb.run_control("doctor-fix")
                self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
                self.assertEqual(self.sb.uci_get("network.wan6.proto"), "dhcpv6")
                self.assertEqual(self.sb.uci_get("network.wan6.device"), "@wan")
                self.assertEqual(
                    self.sb.uci_get("equipe_dashboard.ipv6.mode"),
                    mode,
                    f"doctor-fix overwrote equipe_dashboard.ipv6.mode from {mode}!",
                )

        # L4-P0-76: legitimate ULA containing :feca: is NOT flagged or deleted
        self.sb.uci_set("equipe_dashboard.ipv6.mode=dual_stack")
        self.sb.uci_set("network.lan.ip6addr=fd00:feca:1234::1/64")
        r_ula = self.sb.run_control("doctor-fix")
        self.assertEqual(r_ula.returncode, 0, r_ula.stderr)
        self.assertEqual(self.sb.uci_get("network.lan.ip6addr"), "fd00:feca:1234::1/64")

        # L4-P0-76: AP mode protects br-lan routes and skips #11b.3 cleanly
        self.sb.uci_set("equipe_dashboard.main=dashboard")
        self.sb.uci_set("equipe_dashboard.main.network_mode=ap")
        r_ap = self.sb.run_control("doctor-run")
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)
        iso_chk = next(c for c in json.loads(r_ap.stdout)["checks"] if "Isolamento de Sub-rede WAN/LAN" in c["name"])
        self.assertEqual(iso_chk["status"], "OK")
        self.assertIn("Ponto de Acesso", iso_chk["message"])

    def test_08_l4_p0_05_wifi_enhancer_atomic_lock_apk_world_opkg_rollback_wnm(self):
        wifi_src = WIFI_SH.read_text(encoding="utf-8")
        self.assertIn("_ark_has_mut_lock=0", wifi_src)
        self.assertIn("ark_try_lock_dir", wifi_src)

        # Common preflight mocks (512 MB RAM, 20 MB flash, ping ok)
        (self.root / "proc").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/meminfo").write_text("MemTotal:        524288 kB\n", encoding="utf-8")
        self._spy("df", 'printf "Filesystem 1K-blocks Used Available Use%% Mounted on\\noverlay 40000 10000 30000 25%% /overlay\\n"')
        self._spy("ping", "exit 0")

        # Case A: live lockdir prevents concurrent execution
        lockdir = self.root / "tmp/ark_wifi_enhancer.lockdir"
        lockdir.mkdir(parents=True, exist_ok=True)
        (lockdir / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")
        r_lk = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/modules/wifi.sh"; wifi_enhancer_run_upgrade')
        self.assertNotEqual(r_lk.returncode, 0)
        (lockdir / "pid").unlink()
        lockdir.rmdir()

        # Case B: apk update fails -> /etc/apk/world MUST remain untouched (never edited before apk update!)
        world = self.root / "etc/apk/world"
        world.parent.mkdir(parents=True, exist_ok=True)
        world.write_text("busybox\nwpad-basic-mbedtls\n", encoding="utf-8")
        apk_calls = self.root / "tmp/apk_calls.log"
        self._spy(
            "apk",
            f'echo "$*" >> "{apk_calls}"\n'
            'if [ "$1" = "info" ]; then echo "wpad-basic-mbedtls"; exit 0; fi\n'
            'if [ "$1" = "update" ]; then exit 1; fi\n'
            'exit 0',
        )
        r_upd_fail = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/wifi.sh"\n'
            'ark_has_apk() { return 0; }\n'
            'ark_has_opkg() { return 1; }\n'
            'wifi_enhancer_run_upgrade\n'
        )
        self.assertNotEqual(r_upd_fail.returncode, 0)
        self.assertIn("wpad-basic-mbedtls", world.read_text(encoding="utf-8"))

        # Case C: apk add fails -> /etc/apk/world restored from backup AND rollback reinstalls dynamic old_wpad
        world.write_text("busybox\nwpad-basic-openssl\n", encoding="utf-8")
        apk_calls.unlink()
        self._spy(
            "apk",
            f'echo "$*" >> "{apk_calls}"\n'
            'case "$1" in\n'
            '  info) echo "wpad-basic-openssl"; exit 0 ;;\n'
            '  update) exit 0 ;;\n'
            '  add) if [ "$2" = "wpad-basic-openssl" ]; then exit 0; fi; exit 1 ;;\n'
            '  del) exit 0 ;;\n'
            'esac\nexit 1',
        )
        r_apk_rb = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/wifi.sh"\n'
            'ark_has_apk() { return 0; }\n'
            'ark_has_opkg() { return 1; }\n'
            'wifi_enhancer_run_upgrade\n'
        )
        self.assertNotEqual(r_apk_rb.returncode, 0)
        self.assertIn("wpad-basic-openssl", world.read_text(encoding="utf-8"))
        self.assertIn("add wpad-basic-openssl", apk_calls.read_text(encoding="utf-8"))

        # Case D: Stage 5 validates ark_hostapd_has_wnm -> fails & rolls back when WNM missing
        hostapd_bin = self.root / "usr/sbin/hostapd"
        hostapd_bin.parent.mkdir(parents=True, exist_ok=True)
        hostapd_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        hostapd_bin.chmod(0o755)
        apk_calls.unlink()
        self._spy(
            "apk",
            f'echo "$*" >> "{apk_calls}"\n'
            'if [ "$1" = "info" ]; then echo "wpad-basic-openssl"; exit 0; fi\n'
            'exit 0',
        )
        r_wnm = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/wifi.sh"\n'
            'ark_has_apk() { return 0; }\n'
            'ark_has_opkg() { return 1; }\n'
            'ark_hostapd_has_wnm() { return 1; }\n'
            'wifi_enhancer_run_upgrade\n'
        )
        self.assertNotEqual(r_wnm.returncode, 0)
        st = json.loads((self.root / "tmp/ark_wifi_enhancer.status").read_text(encoding="utf-8"))
        self.assertEqual(st["stage"], "VERIFYING")
        self.assertEqual(st["error"], "wnm_verify_failed")
        self.assertIn("add wpad-basic-openssl", apk_calls.read_text(encoding="utf-8"))

        # Case E: opkg install failure triggers opkg rollback for dynamic old_wpad
        opkg_calls = self.root / "tmp/opkg_calls.log"
        self._spy(
            "opkg",
            f'echo "$*" >> "{opkg_calls}"\n'
            'case "$1" in\n'
            '  list-installed) echo "wpad-basic-wolfssl - 2024"; exit 0 ;;\n'
            '  update) exit 0 ;;\n'
            '  download) touch "${2}_1.0.ipk"; exit 0 ;;\n'
            '  remove) exit 0 ;;\n'
            '  install)\n'
            '    case "$2" in *wpad-basic-wolfssl*) exit 0 ;; esac\n'
            '    exit 1 ;;\n'
            'esac\nexit 1',
        )
        r_opkg = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/wifi.sh"\n'
            'ark_has_apk() { return 1; }\n'
            'ark_has_opkg() { return 0; }\n'
            'wifi_enhancer_run_upgrade\n'
        )
        self.assertNotEqual(r_opkg.returncode, 0)
        opkg_log = opkg_calls.read_text(encoding="utf-8")
        self.assertIn("remove wpad-basic-wolfssl", opkg_log)
        self.assertIn("install", opkg_log)
        self.assertIn("wpad-basic-wolfssl", opkg_log.splitlines()[-1])

    def test_09_l4_p0_08_99_ark_router_wifi_first_run_guard_and_user_disabled(self):
        wireless_cfg = self.root / "etc/config/wireless"
        wireless_cfg.write_text(
            "config wifi-device 'radio0'\n"
            "\toption type 'mac80211'\n"
            "\toption band '2g'\n"
            "\toption channel 'auto'\n"
            "\toption htmode 'HE20'\n"
            "\toption disabled '1'\n\n"
            "config wifi-iface 'default_radio0'\n"
            "\toption device 'radio0'\n"
            "\toption mode 'ap'\n"
            "\toption network 'lan'\n"
            "\toption ssid 'OpenWrt'\n"
            "\toption disabled '1'\n\n"
            "config wifi-iface 'guest_radio0'\n"
            "\toption device 'radio0'\n"
            "\toption mode 'ap'\n"
            "\toption network 'guest'\n"
            "\toption ssid 'Visitantes'\n"
            "\toption disabled '1'\n",
            encoding="utf-8",
        )

        # 1. First boot (defaults_applied unset, wifi_user_disabled != 1):
        #    Enables radio0 & default_radio0, keeps guest_radio0 DISABLED, sets defaults_applied=1
        r1 = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disabled"), "0")
        self.assertEqual(self.sb.uci_get("wireless.guest_radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.defaults_applied"), "1")

        # 2. Subsequent package upgrade: user disabled radio0 and changed dtim_period=3 -> MUST be preserved!
        self.sb.uci_set("wireless.radio0.disabled=1")
        self.sb.uci_set("wireless.default_radio0.disabled=1")
        self.sb.uci_set("wireless.default_radio0.dtim_period=3")
        r2 = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.dtim_period"), "3")

        # 3. First upgrade from older release without defaults_applied when wifi_user_disabled=1:
        self.sb.run_sh("uci -q delete equipe_dashboard.wifi.defaults_applied; uci commit equipe_dashboard")
        self.sb.uci_set("equipe_dashboard.main=dashboard")
        self.sb.uci_set("equipe_dashboard.main.wifi_user_disabled=1")
        self.sb.uci_set("wireless.radio0.disabled=1")
        self.sb.uci_set("wireless.default_radio0.disabled=1")
        r3 = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertEqual(self.sb.uci_get("wireless.radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("wireless.default_radio0.disabled"), "1")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.defaults_applied"), "1")

    def test_10_f0_p0_02_l5b_p0_104_105_dhcp_sanitize_adguard_ujail_0600_and_no_wget_clobber(self):
        san_src = UCI_DHCP.read_text(encoding="utf-8")
        # L5B-P0-105: never destroy or overwrite /usr/bin/wget
        self.assertNotIn("rm -f /usr/bin/wget", san_src)
        self.assertNotIn("> /usr/bin/wget", san_src)
        self.assertNotIn("chmod 644", san_src)

        sample_yaml = (
            "http:\n"
            "  address: 192.168.1.1:3000\n"
            "log:\n"
            "  file: \"\"\n"
            "  max_size: 100\n"
            "  max_backups: 0\n"
            "querylog:\n"
            "  enabled: true\n"
            "  file_path: \"/tmp/adguardhome/querylog.json\"\n"
            "statistics:\n"
            "  enabled: true\n"
            "  file_path: \"/tmp/adguardhome/stats.db\"\n"
        )

        # Case A: OpenWrt 24.10 layout via UCI adguardhome.config.config='/etc/adguardhome.yaml'
        adg_2410 = self.root / "etc/adguardhome.yaml"
        adg_2410.write_text(sample_yaml, encoding="utf-8")
        adg_2410.chmod(0o644)
        self.sb.uci_set("adguardhome.config=adguardhome")
        self.sb.uci_set("adguardhome.config.config=/etc/adguardhome.yaml")

        r_a = self.sb.run_sh(f'sh "{UCI_DHCP}"')
        self.assertEqual(r_a.returncode, 0, r_a.stderr)
        txt_a = adg_2410.read_text(encoding="utf-8")
        self.assertIn('file_path: "/var/lib/adguardhome/querylog.json"', txt_a)
        self.assertIn('file_path: "/var/lib/adguardhome/stats.db"', txt_a)
        self.assertNotIn("/tmp/adguardhome/", txt_a)
        self.assertEqual(stat.S_IMODE(adg_2410.stat().st_mode), 0o600)

        # Case B: OpenWrt 25.12 layout (/etc/adguardhome/adguardhome.yaml)
        adg_2410.unlink()
        self.sb.run_sh("uci -q delete adguardhome.config; uci commit adguardhome")
        adg_2512 = self.root / "etc/adguardhome/adguardhome.yaml"
        adg_2512.parent.mkdir(parents=True, exist_ok=True)
        adg_2512.write_text(sample_yaml, encoding="utf-8")
        adg_2512.chmod(0o644)

        r_b = self.sb.run_sh(f'sh "{UCI_DHCP}"')
        self.assertEqual(r_b.returncode, 0, r_b.stderr)
        txt_b = adg_2512.read_text(encoding="utf-8")
        self.assertIn('file_path: "/var/lib/adguardhome/querylog.json"', txt_b)
        self.assertIn('file_path: "/var/lib/adguardhome/stats.db"', txt_b)
        self.assertNotIn("/tmp/adguardhome/", txt_b)
        self.assertEqual(stat.S_IMODE(adg_2512.stat().st_mode), 0o600)


if __name__ == "__main__":
    unittest.main(verbosity=2)
