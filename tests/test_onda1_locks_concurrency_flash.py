#!/usr/bin/env python3
"""
Onda 1 (Sub-Lote 1A/Core) TDD Suite — Locks, Concurrency, Flash-Wear, RFC 9096 & Compat.
Covers:
- F0-P0-01, F0-P0-03, F0-P0-04, F0-P0-05, F0-P0-06
- L1-P0-106, L1-P0-201, L1-P0-202, L1-P0-203, L1-P0-206, L1-P0-208, L1-P0-209, L1-P0-210
- L1-P0-301, L1-P0-305, L1-P0-306
- L2-P0-104, L4-P0-71, L5B-P0-201, L5B-P0-302, L5B-P0-303, L6B-P0-203
- Shared contracts: ark_current_pid, ark_doctor_lock_dir, ark_adguard_config_path,
  ark_sync_rfc9096_odhcpd/ark_rfc9096_odhcpd_ok, ark_is_readonly_action
"""
import gzip
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
CONTROL = REPO / "root/usr/sbin/equipe-dashboard-control"
COMMON_SH = REPO / "root/usr/lib/ark/common.sh"
SERIALIZED_JOB = REPO / "root/usr/lib/ark/serialized-job.sh"
HOTPLUG_98 = REPO / "root/etc/hotplug.d/iface/98-ark-hardware-tune"
INIT_NETWATCH = REPO / "root/etc/init.d/ark-netwatch"
INIT_STARLINK = REPO / "root/etc/init.d/starlink-telemetry"
DAEMON_STARLINK = REPO / "root/usr/sbin/starlink-telemetry-daemon"
LIBEXEC_STARLINK = REPO / "root/usr/libexec/ark-starlink-telemetry"


class TestOnda1CoreLocksConcurrencyFlash(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def spy(self, name, body):
        path = Path(self.sb.bin_dir) / name
        path.unlink(missing_ok=True)
        path.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        path.chmod(0o755)
        return path

    def test_01_ark_current_pid_and_subshell_try_lock_dir(self):
        """L1-P0-305: ark_current_pid retorna PID real em subshell e ark_try_lock_dir recupera lock vazio após TTL."""
        res = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'main_p="$(ark_current_pid)"\n'
            'printf "main=%s dollar=%s\\n" "$main_p" "$$"\n'
            '(\n'
            '  sub_p="$(ark_current_pid)"\n'
            '  ark_current_pid sub_v\n'
            '  lock="$ARK_ROOT/tmp/sub.lock"\n'
            '  ark_try_lock_dir "$lock" || exit 11\n'
            '  pid_file="$(cat "$lock/pid")"\n'
            '  kill -0 "$pid_file" 2>/dev/null && alive=1 || alive=0\n'
            '  printf "sub=%s var=%s file=%s alive=%s\\n" "$sub_p" "$sub_v" "$pid_file" "$alive"\n'
            '  rm -f "$lock/pid" && rmdir "$lock"\n'
            ')\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = dict(
            pair.split("=", 1)
            for line in res.stdout.strip().splitlines()
            for pair in line.split()
            if "=" in pair
        )
        self.assertEqual(lines["main"], lines["dollar"])
        self.assertNotEqual(lines["sub"], lines["dollar"])
        self.assertEqual(lines["sub"], lines["var"])
        self.assertEqual(lines["sub"], lines["file"])
        self.assertEqual(lines["alive"], "1")

        # Fresh empty lock dir must NOT be stolen (preserves test_doctor_safety)
        fresh_lock = self.root / "tmp/fresh_empty.lock"
        fresh_lock.mkdir(parents=True)
        r_fresh = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            f'ark_try_lock_dir "{fresh_lock}"\n'
        )
        self.assertNotEqual(r_fresh.returncode, 0)
        self.assertTrue(fresh_lock.is_dir())
        self.assertFalse((fresh_lock / "pid").exists())

        # Stale empty lock dir (> 30s) MUST be recovered atomically (no permanent deadlock)
        stale_lock = self.root / "tmp/stale_empty.lock"
        stale_lock.mkdir(parents=True)
        old_ts = time.time() - 120
        os.utime(stale_lock, (old_ts, old_ts))
        r_stale = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            f'ark_try_lock_dir "{stale_lock}"\n'
        )
        self.assertEqual(r_stale.returncode, 0, r_stale.stderr)
        self.assertTrue((stale_lock / "pid").is_file())
        self.assertTrue((stale_lock / "pid").read_text().strip().isdigit())

    def test_02_mutation_lock_no_subshell_leak_and_fail_closed(self):
        """L1-P0-306: ark_mutation_lock_is_held falha fechado sem PID e não vaza para subshell após release."""
        # Without ARK_MUTATION_LOCK_PID -> MUST fail closed (rc != 0)
        r_nopid = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ARK_MUTATION_LOCK_HELD=1 ARK_MUTATION_LOCK_PID="" ark_mutation_lock_is_held\n'
        )
        self.assertNotEqual(r_nopid.returncode, 0)

        # Background/child subshell checking after parent released lock (while parent still alive!) -> rc != 0
        r_leak = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_acquire_mutation_lock test-leak || exit 9\n'
            '_ark_has_mut_lock=1\n'
            'export ARK_MUTATION_LOCK_HELD=1\n'
            'ark_current_pid _mp\n'
            'export ARK_MUTATION_LOCK_PID="$_mp"\n'
            '(\n'
            '  while [ ! -f "$ARK_ROOT/tmp/released" ]; do sleep 0.05; done\n'
            '  if ark_mutation_lock_is_held; then\n'
            '    echo "LEAKED" > "$ARK_ROOT/tmp/sub_res"\n'
            '  else\n'
            '    echo "SAFE" > "$ARK_ROOT/tmp/sub_res"\n'
            '  fi\n'
            ') &\n'
            'child=$!\n'
            'ark_release_mutation_lock\n'
            ': > "$ARK_ROOT/tmp/released"\n'
            'wait "$child"\n'
            'cat "$ARK_ROOT/tmp/sub_res"\n'
        )
        self.assertEqual(r_leak.returncode, 0, r_leak.stderr)
        self.assertEqual(r_leak.stdout.strip(), "SAFE")

        # Acquiring & releasing inside a subshell uses real subshell PID and releases cleanly
        r_sub = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '(\n'
            '  ark_acquire_mutation_lock sub-op || exit 10\n'
            '  _ark_has_mut_lock=1\n'
            '  sub_p="$(ark_current_pid)"\n'
            '  disk_p="$(cat "$ARK_ROOT/tmp/ark_mutation.lock/pid")"\n'
            '  [ "$sub_p" = "$disk_p" ] || exit 11\n'
            '  ark_release_mutation_lock\n'
            '  [ ! -d "$ARK_ROOT/tmp/ark_mutation.lock" ] || exit 12\n'
            ')\n'
        )
        self.assertEqual(r_sub.returncode, 0, r_sub.stderr)

    def test_03_serialized_job_stale_orphan_recovery_and_subshell_pid(self):
        """L1-P0-106: serialized-job.sh recupera trava órfã após TTL sem deadlock permanente e grava PID real."""
        job = self.root / "tmp/sjob"
        lock = Path(f"{job}.lock")

        # 1. Stale dead-owner lock (older than 30s) MUST recover and run worker
        lock.mkdir(parents=True)
        (lock / "pid").write_text("99999999\n", encoding="utf-8")
        old_ts = time.time() - 120
        os.utime(lock, (old_ts, old_ts))
        r1 = self.sb.run_sh(
            f'. "{SERIALIZED_JOB}"\n'
            'w() { echo "ran_dead_stale" > "$ARK_ROOT/tmp/sj_out"; }\n'
            f'ark_serialized_job "{job}" w\n'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual((self.root / "tmp/sj_out").read_text().strip(), "ran_dead_stale")
        self.assertFalse(lock.exists())

        # 2. Stale empty lock (SIGKILL before writing pid, > 30s) MUST recover
        lock.mkdir(parents=True)
        os.utime(lock, (old_ts, old_ts))
        r2 = self.sb.run_sh(
            f'. "{SERIALIZED_JOB}"\n'
            'w() { echo "ran_empty_stale" > "$ARK_ROOT/tmp/sj_out2"; }\n'
            f'ark_serialized_job "{job}" w\n'
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual((self.root / "tmp/sj_out2").read_text().strip(), "ran_empty_stale")
        self.assertFalse(lock.exists())

        # 3. Subshell writes real subshell PID (not parent $$)
        r3 = self.sb.run_sh(
            f'. "{SERIALIZED_JOB}"\n'
            'parent_pid="$$"\n'
            '(\n'
            f'  w() {{ cat "{lock}/pid" > "$ARK_ROOT/tmp/sj_sub_pid"; }}\n'
            f'  ark_serialized_job "{job}" w\n'
            ')\n'
            'printf "%s:%s\\n" "$parent_pid" "$(cat "$ARK_ROOT/tmp/sj_sub_pid")"\n'
        )
        self.assertEqual(r3.returncode, 0, r3.stderr)
        p_pid, s_pid = r3.stdout.strip().split(":", 1)
        self.assertTrue(s_pid.isdigit())
        self.assertNotEqual(p_pid, s_pid)

    def test_04_ark_acquire_and_release_lock_sanitization_and_owner_guard(self):
        """L1-P0-202: ark_acquire_lock sanitiza nome, evita traversal e ark_release_lock só solta se for dono."""
        # Reject path traversal names
        for bad in ("../escape", "sub/dir", "bad;name"):
            r_bad = self.sb.run_sh(
                '. "$ARK_LIB_DIR/common.sh"\n'
                f'ark_acquire_lock "{bad}"\n'
            )
            self.assertNotEqual(r_bad.returncode, 0, f"Lock name {bad!r} should be rejected")

        # Release by another process MUST NOT destroy live owner's lock
        r_own = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_acquire_lock my_safe_lock || exit 1\n'
            '( ark_release_lock my_safe_lock )\n'
            'ldir="$(ark_doctor_lock_dir)/my_safe_lock.lock.d"\n'
            '[ -d "$ldir" ] || exit 2\n'
            'ark_release_lock my_safe_lock\n'
            '[ ! -d "$ldir" ] || exit 3\n'
        )
        self.assertEqual(r_own.returncode, 0, r_own.stderr)

        # Ensure ark_acquire_lock does not use non-BusyBox float sleep 0.1
        common_src = COMMON_SH.read_text(encoding="utf-8")
        acq_block = common_src.split("ark_acquire_lock() {", 1)[1].split("\n}\n", 1)[0]
        self.assertNotIn("sleep 0.1", acq_block)

    def test_05_running_excludes_not_running_and_no_instances(self):
        """L1-P0-201: running() rejeita 'not running' e 'active with no instances' e respeita ARK_ROOT."""
        init_dir = self.root / "etc/init.d"
        init_dir.mkdir(parents=True, exist_ok=True)
        cases = [
            ("svc_notrun", "echo 'not running'", False),
            ("svc_noinst", "echo 'active with no instances'", False),
            ("svc_inact", "echo 'inactive'", False),
            ("svc_run", "echo 'running'", True),
            ("svc_act", "echo 'active'", True),
        ]
        for svc, body, expected in cases:
            p = init_dir / svc
            p.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
            p.chmod(0o755)
            r = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"\nrunning "{svc}"\n')
            if expected:
                self.assertEqual(r.returncode, 0, f"{svc} should be detected as running")
            else:
                self.assertNotEqual(r.returncode, 0, f"{svc} ({body}) must NOT be detected as running")

    def test_06_post_upgrade_hygiene_exact_rcd_and_conntrack_preservation(self):
        """L1-P0-203 & F0-P0-06: higiene não usa glob amplo (*adblock* vs adblock-fast) e preserva conntrack_max salvo."""
        # 1. Exact rc.d match: disabling adblock MUST NOT remove S90adblock-fast
        self.sb.uci_set("equipe_dashboard.adblock=feature")
        self.sb.uci_set("equipe_dashboard.adblock.user_disabled=1")
        self.sb.uci_set("equipe_dashboard.adblock.enabled=0")
        rc_dir = self.root / "etc/rc.d"
        rc_dir.mkdir(parents=True, exist_ok=True)
        (rc_dir / "S90adblock").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        (rc_dir / "S90adblock-fast").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")

        r_hyg = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_post_upgrade_hygiene fix\n')
        self.assertEqual(r_hyg.returncode, 0, r_hyg.stderr)
        self.assertFalse((rc_dir / "S90adblock").exists(), "S90adblock deveria ter sido removido")
        self.assertTrue((rc_dir / "S90adblock-fast").exists(), "S90adblock-fast NÃO pode ser apagado pelo glob de adblock!")

        # 2. F0-P0-06 + V-P1-14: network_capacity_save persists conntrack_max in UCI + 99-z-ark-conntrack.conf;
        #    hygiene preserves both 99-z-ark-conntrack.conf and any legacy 99-ark-conntrack-max.conf while conntrack_max is set
        r_save = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            '. "$ARK_LIB_DIR/modules/system.sh"\n'
            'network_capacity_save 262144 2000 10000 2h 7440\n'
        )
        self.assertEqual(r_save.returncode, 0, r_save.stderr)
        self.assertEqual(self.sb.uci_get("equipe_perf.settings.conntrack_max"), "262144")
        ct_z_file = self.root / "etc/sysctl.d/99-z-ark-conntrack.conf"
        self.assertTrue(ct_z_file.is_file())
        self.assertIn("net.netfilter.nf_conntrack_max=262144", ct_z_file.read_text(encoding="utf-8"))
        ct_max_file = self.root / "etc/sysctl.d/99-ark-conntrack-max.conf"
        ct_max_file.write_text("net.netfilter.nf_conntrack_max=262144\n", encoding="utf-8")

        r_hyg2 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_post_upgrade_hygiene fix\n')
        self.assertEqual(r_hyg2.returncode, 0, r_hyg2.stderr)
        self.assertTrue(ct_z_file.is_file(), "V-P1-14: 99-z-ark-conntrack.conf deve ser preservado")
        self.assertTrue(ct_max_file.is_file(), "F0-P0-06: 99-ark-conntrack-max.conf foi apagado mesmo com conntrack_max salvo em UCI!")

        # 3. Without conntrack_max UCI key (orphan legacy file), hygiene still cleans it up
        self.sb.run_sh('uci -q delete equipe_perf.settings.conntrack_max && uci commit equipe_perf')
        r_hyg3 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_post_upgrade_hygiene fix\n')
        self.assertEqual(r_hyg3.returncode, 0, r_hyg3.stderr)
        self.assertFalse(ct_max_file.exists(), "Arquivo órfão sem chave UCI deveria ser removido")

    def test_07_doctor_lock_dir_contract_and_auto_ts_fastpath(self):
        """L4-P0-71: ark_doctor_lock_dir unifica caminho e equipe-dashboard-control checa ark-doctor-auto.ts < 60s em 0ms."""
        # Without var/lock -> tmp
        r_tmp = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_doctor_lock_dir\n')
        self.assertEqual(r_tmp.returncode, 0, r_tmp.stderr)
        self.assertEqual(r_tmp.stdout.strip(), str(self.root / "tmp"))

        # With var/lock -> var/lock
        var_lock = self.root / "var/lock"
        var_lock.mkdir(parents=True, exist_ok=True)
        r_vl = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_doctor_lock_dir\n')
        self.assertEqual(r_vl.returncode, 0, r_vl.stderr)
        self.assertEqual(r_vl.stdout.strip(), str(var_lock))

        # With ARK_LOCK_DIR override -> ARK_LOCK_DIR
        r_ov = self.sb.run_sh('ARK_LOCK_DIR="/custom/lock"\n. "$ARK_LIB_DIR/common.sh"\nark_doctor_lock_dir\n')
        self.assertEqual(r_ov.returncode, 0, r_ov.stderr)
        self.assertEqual(r_ov.stdout.strip(), "/custom/lock")

        # Fast-path 0ms coalescing via var/lock/ark-doctor-auto.ts (< 60s) skips loading common.sh!
        mock_lib = self.root / "mock_lib"
        mock_lib.mkdir(exist_ok=True)
        (mock_lib / "common.sh").write_text("exit 88\n", encoding="utf-8")
        (var_lock / "ark-doctor-auto.ts").write_text(f"{int(time.time())}\n", encoding="utf-8")
        res_fast = subprocess.run(
            ["sh", str(CONTROL), "ark-doctor", "--auto"],
            env=dict(os.environ, ARK_ROOT=str(self.root), ARK_LIB_DIR=str(mock_lib)),
            capture_output=True,
            timeout=5,
        )
        self.assertEqual(res_fast.returncode, 0, f"Fast-path deveria sair 0 com ark-doctor-auto.ts recente: {res_fast.stderr}")

        # Future timestamp must NOT suppress audit (must proceed to load common.sh -> exit 88)
        (var_lock / "ark-doctor-auto.ts").write_text("4102444800\n", encoding="utf-8")
        res_fut = subprocess.run(
            ["sh", str(CONTROL), "ark-doctor", "--auto"],
            env=dict(os.environ, ARK_ROOT=str(self.root), ARK_LIB_DIR=str(mock_lib)),
            capture_output=True,
            timeout=5,
        )
        self.assertEqual(res_fut.returncode, 88)

    def test_08_readonly_action_stage_and_format_prepare(self):
        """L6B-P0-203: ark_is_readonly_action inclui *-stage e ksmbd-disk-action format-prepare."""
        r = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_is_readonly_action feature-install-missing-stage && echo "s1=0" || echo "s1=1"\n'
            'ark_is_readonly_action ez-setup-install-stage && echo "s2=0" || echo "s2=1"\n'
            'ark_is_readonly_action ksmbd-disk-action format-prepare /dev/sda && echo "s3=0" || echo "s3=1"\n'
            'ark_is_readonly_action ksmbd-disk-action format /dev/sda && echo "s4=0" || echo "s4=1"\n'
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("s1=0", r.stdout)
        self.assertIn("s2=0", r.stdout)
        self.assertIn("s3=0", r.stdout)
        self.assertIn("s4=1", r.stdout)

    def test_09_rfc9096_piodir_piofolder_and_ipv6_hygiene_preserves_pio(self):
        """F0-P0-01 & L1-P0-301: RFC 9096 grava piodir+piofolder sem ra_useleasetime e higiene preserva /tmp/odhcpd-piodir."""
        self.sb.uci_set("dhcp.lan.ra_prefer_old=0")
        self.sb.uci_set("dhcp.lan.ra_useleasetime=0")
        r_sync = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_sync_rfc9096_odhcpd\n'
            'ark_rfc9096_odhcpd_ok && echo "ok1=0" || echo "ok1=1"\n'
            'uci -q delete dhcp.odhcpd.piofolder\n'
            'ark_rfc9096_odhcpd_ok && echo "ok2=0" || echo "ok2=1"\n'
            'ark_sync_rfc9096_odhcpd\n'
            'uci -q set dhcp.lan.ra_useleasetime=0\n'
            'ark_rfc9096_odhcpd_ok && echo "ok3=0" || echo "ok3=1"\n'
            'ark_sync_rfc9096_odhcpd\n'
            'uci commit dhcp\n'
        )
        self.assertEqual(r_sync.returncode, 0, r_sync.stderr)
        self.assertIn("ok1=0", r_sync.stdout)
        self.assertIn("ok2=1", r_sync.stdout)
        self.assertIn("ok3=1", r_sync.stdout)
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piodir"), "/tmp/odhcpd-piodir")
        self.assertEqual(self.sb.uci_get("dhcp.odhcpd.piofolder"), "/tmp/odhcpd-piodir")
        self.assertEqual(self.sb.uci_get("dhcp.lan.max_preferred_lifetime"), "45m")
        self.assertEqual(self.sb.uci_get("dhcp.lan.max_valid_lifetime"), "90m")
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ra_prefer_old"))
        self.assertIsNone(self.sb.uci_get("dhcp.lan.ra_useleasetime"))

        # Verify ark_ipv6_prefix_hygiene NEVER deletes /tmp/odhcpd-piodir/*, uses core.ts, honors FORCE=1
        pio_dir = self.root / "tmp/odhcpd-piodir"
        pio_dir.mkdir(parents=True, exist_ok=True)
        pio_file = pio_dir / "lan.pio"
        pio_file.write_text('{"prefix":"2001:db8:dead:beef::/64"}\n', encoding="utf-8")

        odhcpd_log = self.root / "tmp/odhcpd.log"
        odhcpd_init = self.root / "etc/init.d/odhcpd"
        odhcpd_init.write_text(f'#!/bin/sh\necho "$*" >> "{odhcpd_log}"\n', encoding="utf-8")
        odhcpd_init.chmod(0o755)
        self.spy("ubus", 'echo \'{"ipv6-prefix-assignment":[{"address":"2001:db8:cafe:1::"}]}\'')
        self.spy("jsonfilter", "echo '2001:db8:cafe:1::'")
        self.spy("ip", "exit 0")

        r_h1 = self.sb.run_sh(
            'ARK_IPV6_HYGIENE_TEST=1\nexport ARK_IPV6_HYGIENE_TEST\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_ipv6_prefix_hygiene\n'
            'ark_ipv6_prefix_hygiene\n'
            'ARK_IPV6_HYGIENE_FORCE=1 ark_ipv6_prefix_hygiene\n'
        )
        self.assertEqual(r_h1.returncode, 0, r_h1.stderr)
        self.assertTrue(pio_file.is_file(), "L1-P0-301: ark_ipv6_prefix_hygiene apagou /tmp/odhcpd-piodir/*!")
        self.assertTrue((self.root / "tmp/ark-ipv6-hygiene-core.ts").is_file())
        self.assertFalse((self.root / "tmp/ark-ipv6-hygiene.ts").exists())
        calls = odhcpd_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("reload", calls)
        self.assertNotIn("restart", calls)
        # First call + forced 3rd call should have invoked reload (2nd call debounced)
        self.assertGreaterEqual(calls.count("reload"), 2)

    def test_10_dhcpv6_orphans_and_sanitize_wan6_scope_and_owrt_version(self):
        """L1-P0-206 & L1-P0-208: ark_cleanup_dhcpv6_orphans sem sleep 0.2/ARK_ROOT e ark_sanitize_wan6_config seguro."""
        common_src = COMMON_SH.read_text(encoding="utf-8")
        orph_block = common_src.split("ark_cleanup_dhcpv6_orphans() {", 1)[1].split("\n}\n", 1)[0]
        self.assertNotIn("sleep 0.2", orph_block)

        kill_log = self.root / "tmp/kill.log"
        self.spy("pgrep", "echo 99999")
        r_orph = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_cleanup_dhcpv6_orphans\n')
        self.assertEqual(r_orph.returncode, 0, r_orph.stderr)
        self.assertFalse(kill_log.exists())

        # L1-P0-208: preserve non-WAN dhcpv6 (wwan6, mgmt6), commit firewall, no ifname on 24.10
        self.sb.uci_set("network.wan6=interface")
        self.sb.uci_set("network.wan6.proto=dhcpv6")
        self.sb.uci_set("network.wan6.device=eth1")
        self.sb.uci_set("network.wan6.ifname=eth1")
        self.sb.uci_set("network.wwan6=interface")
        self.sb.uci_set("network.wwan6.proto=dhcpv6")
        self.sb.uci_set("network.wwan6.device=@wwan")
        self.sb.uci_set("network.mgmt6=interface")
        self.sb.uci_set("network.mgmt6.proto=dhcpv6")
        self.sb.uci_set("network.mgmt6.device=eth2")
        self.sb.uci_set("network.wan3_6=interface")
        self.sb.uci_set("network.wan3_6.proto=dhcpv6")
        self.sb.uci_set("network.wan3_6.device=@wan3")
        self.sb.run_sh('uci -q add_list firewall.@zone[0].network=wan3_6 && uci commit firewall')

        owrt_rel = self.root / "etc/openwrt_release"
        owrt_rel.write_text("DISTRIB_RELEASE='24.10.1'\n", encoding="utf-8")

        r_san = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_sanitize_wan6_config\n')
        self.assertEqual(r_san.returncode, 0, r_san.stderr)
        self.assertEqual(self.sb.uci_get("network.wan6.device"), "@wan")
        self.assertIsNone(self.sb.uci_get("network.wan6.ifname"), "OpenWrt 24.10 não deve gravar ifname deprecated")
        self.assertEqual(self.sb.uci_get("network.wwan6.proto"), "dhcpv6", "wwan6 não-WAN foi deletada!")
        self.assertEqual(self.sb.uci_get("network.mgmt6.proto"), "dhcpv6", "mgmt6 não-WAN foi deletada!")
        self.assertIsNone(self.sb.uci_get("network.wan3_6"), "wan3_6 órfã (sem wan3) deveria ser removida")
        fw_nets = self.sb.uci_get("firewall.@zone[0].network") or ""
        self.assertNotIn("wan3_6", fw_nets.split(), "firewall deveria ter sido commitado após del_list wan3_6")

        # On legacy OpenWrt 19.07 -> sets ifname=@wan
        owrt_rel.write_text("DISTRIB_RELEASE='19.07.10'\n", encoding="utf-8")
        self.sb.uci_set("network.wan6.ifname=eth1")
        r_leg = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_sanitize_wan6_config\n')
        self.assertEqual(r_leg.returncode, 0, r_leg.stderr)
        self.assertEqual(self.sb.uci_get("network.wan6.ifname"), "@wan")

        # Works when ARK_ROOT contains spaces (PPPoE migrates to @wan; DHCP preserves physical device per P0-1)
        with tempfile.TemporaryDirectory(prefix="ark space root ") as sp_dir:
            sp_etc = Path(sp_dir) / "etc/config"
            sp_etc.mkdir(parents=True)
            (sp_etc / "network").write_text(
                "config device\n\toption name 'eth1'\n\n"
                "config interface 'wan'\n\toption proto 'pppoe'\n\toption device 'eth1'\n\n"
                "config interface 'wan6'\n\toption proto 'dhcpv6'\n\toption device 'eth1'\n",
                encoding="utf-8",
            )
            r_sp = self.sb.run_sh(
                f'ARK_ROOT="{sp_dir}"\nexport ARK_ROOT\n'
                '. "$ARK_LIB_DIR/common.sh"\n'
                'ark_sanitize_wan6_config\n'
                'uci -q -c "$ARK_ROOT/etc/config" get network.wan6.device\n'
            )
            self.assertEqual(r_sp.returncode, 0, r_sp.stderr)
            self.assertEqual(r_sp.stdout.strip(), "@wan")

            (sp_etc / "network").write_text(
                "config device\n\toption name 'eth1'\n\n"
                "config interface 'wan'\n\toption proto 'dhcp'\n\toption device 'eth1'\n\n"
                "config interface 'wan6'\n\toption proto 'dhcpv6'\n\toption device 'eth1'\n",
                encoding="utf-8",
            )
            r_sp_dhcp = self.sb.run_sh(
                f'ARK_ROOT="{sp_dir}"\nexport ARK_ROOT\n'
                '. "$ARK_LIB_DIR/common.sh"\n'
                'ark_sanitize_wan6_config\n'
                'uci -q -c "$ARK_ROOT/etc/config" get network.wan6.device\n'
            )
            self.assertEqual(r_sp_dhcp.returncode, 0, r_sp_dhcp.stderr)
            self.assertEqual(r_sp_dhcp.stdout.strip(), "eth1")

    def test_11_detect_dns_blocker_hostapd_wnm_and_adguard_config_path(self):
        """L1-P0-209, L1-P0-210 & Contract #4: detect_dns_blocker, ark_hostapd_has_wnm e ark_adguard_config_path."""
        common_src = COMMON_SH.read_text(encoding="utf-8")
        det_block = common_src.split("detect_dns_blocker() {", 1)[1].split("\n}\n", 1)[0]
        self.assertNotIn("nc -z", det_block)

        # 1. adblock_cloud=1 with plain 8.8.8.8 MUST NOT false-positive
        self.sb.uci_set("equipe_perf.settings=performance")
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=0")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=0")
        self.sb.uci_set("equipe_perf.settings.adblock_cloud=1")
        self.sb.uci_set("equipe_perf.settings.adblock_cloud_provider=adguard_dns")
        self.sb.uci_set("dhcp.@dnsmasq[0].server=8.8.8.8")
        r_fp = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\ndetect_dns_blocker\n')
        self.assertNotEqual(r_fp.returncode, 0, f"Falso positivo adblock_cloud com 8.8.8.8: {r_fp.stdout}")

        # 2. adblock 24.10/25.12 status_service ('status : enabled')
        self.sb.uci_set("equipe_perf.settings.adblock_cloud=0")
        ab_init = self.root / "etc/init.d/adblock"
        ab_init.write_text("#!/bin/sh\necho '::: adblock runtime information'\necho '  + status : enabled'\n", encoding="utf-8")
        ab_init.chmod(0o755)
        r_ab = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\ndetect_dns_blocker\n')
        self.assertEqual(r_ab.returncode, 0, r_ab.stderr)
        self.assertEqual(r_ab.stdout.strip(), "Adblock")
        ab_init.unlink()

        # 3. adblock-fast 24.10/25.12 ('is blocking 42000 domains')
        abf_init = self.root / "etc/init.d/adblock-fast"
        abf_init.write_text("#!/bin/sh\necho 'adblock-fast 1.2.0 is blocking 42000 domains'\n", encoding="utf-8")
        abf_init.chmod(0o755)
        r_abf = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\ndetect_dns_blocker\n')
        self.assertEqual(r_abf.returncode, 0, r_abf.stderr)
        self.assertEqual(r_abf.stdout.strip(), "Adblock Fast")
        abf_init.unlink()

        # 4. AdGuard Home detected via /proc/net/tcp :14D7 (port 5335) without nc -z
        self.sb.uci_set("equipe_perf.settings.adblock_enabled=1")
        self.sb.uci_set("equipe_perf.settings.adguard_enabled=1")
        agh_init = self.root / "etc/init.d/adguardhome"
        agh_init.write_text("#!/bin/sh\necho 'running'\n", encoding="utf-8")
        agh_init.chmod(0o755)
        proc_net = self.root / "proc/net"
        proc_net.mkdir(parents=True, exist_ok=True)
        (proc_net / "tcp").write_text(
            "  sl  local_address rem_address   st\n"
            "   0: 0100007F:14D7 00000000:0000 0A\n",
            encoding="utf-8",
        )
        r_agh = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\ndetect_dns_blocker\n')
        self.assertEqual(r_agh.returncode, 0, r_agh.stderr)
        self.assertEqual(r_agh.stdout.strip(), "AdGuard Home")

        # 5. L1-P0-210: ark_hostapd_has_wnm rejects wpad-mini & hostapd-mini under ARK_ROOT
        apk_db = self.root / "lib/apk/db"
        apk_db.mkdir(parents=True, exist_ok=True)
        (apk_db / "installed").write_text("P:wpad-mini\nV:2024.09\n\n", encoding="utf-8")
        r_mini = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_hostapd_has_wnm\n')
        self.assertNotEqual(r_mini.returncode, 0, "wpad-mini não suporta WNM!")

        (apk_db / "installed").write_text("P:hostapd-mini\nV:2024.09\n\n", encoding="utf-8")
        r_hmini = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_hostapd_has_wnm\n')
        self.assertNotEqual(r_hmini.returncode, 0, "hostapd-mini não suporta WNM!")

        (apk_db / "installed").write_text("P:wpad-openssl\nV:2024.09\n\n", encoding="utf-8")
        r_full = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_hostapd_has_wnm\n')
        self.assertEqual(r_full.returncode, 0, "wpad-openssl suporta WNM!")

        # 6. Contract #4: ark_adguard_config_path()
        r_def = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_adguard_config_path\n')
        self.assertEqual(r_def.stdout.strip(), str(self.root / "etc/adguardhome/adguardhome.yaml"))

        (self.root / "etc/adguardhome.yaml").write_text("http:\n", encoding="utf-8")
        r_fb2 = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_adguard_config_path\n')
        self.assertEqual(r_fb2.stdout.strip(), str(self.root / "etc/adguardhome.yaml"))

        self.sb.uci_set("adguardhome.config=adguardhome")
        self.sb.uci_set("adguardhome.config.config=/etc/custom-agh.yaml")
        r_uci = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_adguard_config_path\n')
        self.assertEqual(r_uci.stdout.strip(), str(self.root / "etc/custom-agh.yaml"))

    def test_12_hardware_tune_split_lock_and_packet_steering(self):
        """F0-P0-04, F0-P0-05, L2-P0-104: lock PPPoE separado do global e packet_steering=0 sob ark-hardware-tune."""
        # 1. F0-P0-05 / L2-P0-104: global lock held by live PID MUST NOT block 98-ark-hardware-tune PPPoE ifup!
        global_lock = self.root / "tmp/ark-hardware-tune.lock"
        global_lock.mkdir(parents=True, exist_ok=True)
        (global_lock / "pid").write_text(f"{os.getpid()}\n", encoding="utf-8")

        proc_dir = self.root / "proc"
        proc_dir.mkdir(parents=True, exist_ok=True)
        (proc_dir / "cpuinfo").write_text("".join(f"processor\t: {i}\n" for i in range(4)), encoding="utf-8")
        ppp_dir = Path(self.sb.sys_net) / "pppoe-wan"
        (ppp_dir / "queues/rx-0").mkdir(parents=True, exist_ok=True)
        (ppp_dir / "gro_flush_timeout").write_text("250000\n", encoding="utf-8")
        (ppp_dir / "queues/rx-0/rps_cpus").write_text("0\n", encoding="utf-8")

        r_hp = self.sb.run_sh(f'ARK_HOTPLUG_SYNC=1 ACTION=ifup INTERFACE=wan DEVICE=pppoe-wan sh "{HOTPLUG_98}"')
        self.assertEqual(r_hp.returncode, 0, r_hp.stderr)
        self.assertEqual((ppp_dir / "gro_flush_timeout").read_text().strip(), "0", "Worker PPPoE foi descartado pelo lock global!")
        self.assertTrue(global_lock.is_dir(), "Lock global não deveria ter sido removido pelo worker PPPoE")

        # 2. F0-P0-04: when /etc/init.d/ark-hardware-tune exists, ark_sync_packet_steering keeps network.globals.packet_steering=0
        ht_init = self.root / "etc/init.d/ark-hardware-tune"
        ht_init.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        ht_init.chmod(0o755)
        rc_dir = self.root / "etc/rc.d"
        rc_dir.mkdir(parents=True, exist_ok=True)
        s25 = rc_dir / "S25packet_steering"
        s25.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        self.sb.uci_set("network.globals.packet_steering=1")
        self.sb.uci_set("equipe_dashboard.settings=dashboard")
        self.sb.uci_set("equipe_dashboard.settings.sqm_packet_steering=1")

        r_ps = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"\nark_sync_packet_steering\n')
        self.assertEqual(r_ps.returncode, 0, r_ps.stderr)
        self.assertEqual(self.sb.uci_get("network.globals.packet_steering"), "0")
        self.assertFalse(s25.exists(), "S25packet_steering deveria ter sido removido")

    def test_13_led_readonly_endpoints_never_mutate_uci(self):
        """L5B-P0-201: get-led-hardware-info e get-led-status não chamam cleanup_orphan_leds nem mutam UCI/Flash."""
        self.sb.uci_set("system.led_orphan=led")
        self.sb.uci_set("system.led_orphan.sysfs=nonexistent:orphan")
        self.sb.uci_set("system.led_orphan.trigger=none")
        sys_cfg = Path(self.sb.etc_config) / "system"
        before_bytes = sys_cfg.read_bytes()

        r1 = self.sb.run_control("get-led-status")
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(sys_cfg.read_bytes(), before_bytes, "get-led-status mutou /etc/config/system!")

        r2 = self.sb.run_control("get-led-hardware-info")
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(sys_cfg.read_bytes(), before_bytes, "get-led-hardware-info mutou /etc/config/system!")
        self.assertEqual(self.sb.uci_get("system.led_orphan.sysfs"), "nonexistent:orphan")

    def test_14_ark_netwatch_pre_ntp_guard(self):
        """F0-P0-03: ark-netwatch START=99 não desativa enabled=0 antes do NTP sincronizar no boot."""
        nw_src = INIT_NETWATCH.read_text(encoding="utf-8")
        self.assertIn("START=99", nw_src)

        self.sb.uci_set("equipe_dashboard.netwatch=netwatch")
        self.sb.uci_set("equipe_dashboard.netwatch.enabled=1")
        self.sb.uci_set("equipe_dashboard.netwatch.stop_at=1750000000")
        proc_dir = self.root / "proc"
        proc_dir.mkdir(parents=True, exist_ok=True)

        # Case A: Early boot pre-NTP (uptime = 18s), clock jumped ahead past stop_at -> MUST NOT disable!
        (proc_dir / "uptime").write_text("18.50 10.00\n", encoding="utf-8")
        r_pre = self.sb.run_sh(
            'ARK_TEST_NOW_TS=1750000500\nexport ARK_TEST_NOW_TS\n'
            'procd_open_instance() { echo "STARTED:$1" > "$ARK_ROOT/tmp/nw_procd"; }\n'
            'procd_set_param() { :; }\n'
            'procd_close_instance() { :; }\n'
            f'. "{INIT_NETWATCH}"\n'
            'start_service\n'
        )
        self.assertEqual(r_pre.returncode, 0, r_pre.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.netwatch.enabled"), "1", "Pre-NTP não pode gravar enabled=0!")
        self.assertEqual((self.root / "tmp/nw_procd").read_text().strip(), "STARTED:ark_netwatch")

        # Case B: Post-NTP (uptime = 600s) and now_ts >= stop_at -> expires cleanly
        (self.root / "tmp/nw_procd").unlink()
        (proc_dir / "uptime").write_text("600.00 500.00\n", encoding="utf-8")
        r_post = self.sb.run_sh(
            'ARK_TEST_NOW_TS=1750000500\nexport ARK_TEST_NOW_TS\n'
            'procd_open_instance() { echo "STARTED:$1" > "$ARK_ROOT/tmp/nw_procd"; }\n'
            'procd_set_param() { :; }\n'
            'procd_close_instance() { :; }\n'
            f'. "{INIT_NETWATCH}"\n'
            'start_service\n'
        )
        self.assertEqual(r_post.returncode, 0, r_post.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.netwatch.enabled"), "0")
        self.assertEqual(self.sb.uci_get("equipe_dashboard.netwatch.stop_at"), "0")
        self.assertFalse((self.root / "tmp/nw_procd").exists())

    def test_15_starlink_telemetry_lossless_merge_and_libexec_lock(self):
        """L5B-P0-302 & L5B-P0-303: flush faz merge sem perder dados, stop_service não duplica flush e libexec limpa lock."""
        # 1. init.d/starlink-telemetry stop_service must NOT call flush before procd_kill
        init_src = INIT_STARLINK.read_text(encoding="utf-8")
        stop_block = init_src.split("stop_service() {", 1)[1].split("\n}\n", 1)[0]
        self.assertNotIn("starlink-telemetry-daemon flush", stop_block)

        # 2. Two flushes in the same hour MUST merge rows without losing batch 1
        ram_dir = self.root / "tmp/starlink_telemetry"
        flash_dir = self.root / "etc/starlink_history"
        ram_dir.mkdir(parents=True, exist_ok=True)
        flash_dir.mkdir(parents=True, exist_ok=True)
        hdr = "timestamp_epoch,wan1_status,wan1_ms,wan1_loss\n"
        (ram_dir / "active_20260401_14.csv").write_text(
            hdr + "1775052001,UP,24.1,0\n1775052002,UP,25.2,0\n",
            encoding="utf-8",
        )
        r_f1 = self.sb.run_sh(f'sh "{DAEMON_STARLINK}" flush\n')
        self.assertEqual(r_f1.returncode, 0, r_f1.stderr)

        # Second flush for same hour (simulating SIGTERM on_exit after manual flush or restart)
        (ram_dir / "active_20260401_14.csv").write_text(
            hdr + "1775052002,UP,25.2,0\n1775052003,UP,26.3,0\n",
            encoding="utf-8",
        )
        r_f2 = self.sb.run_sh(f'sh "{DAEMON_STARLINK}" flush\n')
        self.assertEqual(r_f2.returncode, 0, r_f2.stderr)

        gz_path = flash_dir / "20260401_14.csv.gz"
        self.assertTrue(gz_path.is_file())
        with gzip.open(gz_path, "rt", encoding="utf-8") as gf:
            merged_lines = [ln.strip() for ln in gf.readlines() if ln.strip()]
        self.assertEqual(merged_lines[0], hdr.strip())
        self.assertEqual(merged_lines.count(hdr.strip()), 1, "Header CSV duplicado no merge")
        self.assertIn("1775052001,UP,24.1,0", merged_lines, "L5B-P0-302: lote anterior foi perdido no 2º flush!")
        self.assertIn("1775052002,UP,25.2,0", merged_lines)
        self.assertIn("1775052003,UP,26.3,0", merged_lines)
        self.assertEqual(len(merged_lines), 4)

        # 3. L5B-P0-303: ark-starlink-telemetry release_lock removes pid before rmdir & acquire_lock re-creates after stale
        libexec_src = LIBEXEC_STARLINK.read_text(encoding="utf-8")
        # Extract functions only (before case "$1") to unit-test acquire_lock/release_lock directly
        funcs_only = libexec_src.split('\ncase "${1:-}" in', 1)[0]
        funcs_file = self.root / "tmp/sl_funcs.sh"
        funcs_file.write_text(funcs_only + "\n", encoding="utf-8")

        stale_sl_lock = self.root / "tmp/ark-starlink-wan1.lock"
        stale_sl_lock.mkdir(parents=True, exist_ok=True)
        (stale_sl_lock / "pid").write_text("99999999\n", encoding="utf-8")

        r_sl = self.sb.run_sh(
            f'. "{funcs_file}"\n'
            'acquire_lock wan1 || exit 21\n'
            f'[ -d "{stale_sl_lock}" ] || exit 22\n'
            f'[ -f "{stale_sl_lock}/pid" ] || exit 23\n'
            'release_lock\n'
            f'[ ! -d "{stale_sl_lock}" ] || exit 24\n'
        )
        self.assertEqual(r_sl.returncode, 0, f"L5B-P0-303 lock falhou (rc={r_sl.returncode}): {r_sl.stderr}")


if __name__ == "__main__":
    unittest.main()
