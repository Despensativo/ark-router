#!/usr/bin/env python3
"""Regressões de política, efeitos colaterais, locks e ACL; sandbox, não VM."""
import json
import os
import shlex
import unittest
from pathlib import Path
from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]


class DoctorSafety(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        self.load = '. "$ARK_LIB_DIR/common.sh"\n. "$ARK_LIB_DIR/modules/doctor.sh"\n'

    def tearDown(self):
        self.sb.cleanup()

    def shell(self, body):
        result = self.sb.run_sh(self.load + body)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result

    def state(self):
        return {p.name: p.read_bytes() for p in Path(self.sb.etc_config).iterdir() if p.is_file()}

    def spy(self, name, body):
        path = Path(self.sb.bin_dir) / name
        # O harness usa symlinks para um cliente UCI compartilhado.
        # Substituir o link, nunca sobrescrever seu destino entre cenários.
        path.unlink(missing_ok=True)
        path.write_text('#!/bin/sh\n' + body + '\n')
        path.chmod(0o755)

    def test_audit_preserves_uci_and_does_not_call_mutating_helpers(self):
        before = self.state()
        result = self.shell('''
ark_ensure_wan_mtu_fix() { echo mtu >> "$ARK_ROOT/state/mutations"; }
ark_sync_lan_ipv6_ra_mtu() { echo ra >> "$ARK_ROOT/state/mutations"; }
ark_promote_cake_mq() { echo cake >> "$ARK_ROOT/state/mutations"; }
ark_sync_clat_p2p_routes() { echo clat >> "$ARK_ROOT/state/mutations"; }
ark_doctor_audit 0 json
''')
        self.assertEqual(json.loads(result.stdout)['fixes_applied'], 0)
        self.assertFalse((self.root / 'state/mutations').exists())
        self.assertEqual(before, self.state())

    def test_auto_flags_cannot_enable_repairs(self):
        for args in ['--auto', '--auto --fix', '--fix --auto', 'auto fix=1']:
            with self.subTest(args=args):
                (self.root / 'tmp/ark-doctor-auto.ts').unlink(missing_ok=True)
                result = self.shell('''
ark_doctor_audit() { printf '%s' "$1" > "$ARK_ROOT/state/mode"; }
handle_doctor ''' + args + '\ncat "$ARK_ROOT/state/mode"\n')
                self.assertEqual(result.stdout.strip(), '0')

    def test_read_endpoint_cannot_enable_repairs(self):
        result = self.shell('''
ark_doctor_audit() { printf '%s' "$1"; }
handle_doctor doctor-run --fix
''')
        self.assertEqual(result.stdout, '0')

    def test_auto_disabled_and_burst_coalescing(self):
        self.sb.uci_set('equipe_dashboard.doctor=doctor')
        self.sb.uci_set('equipe_dashboard.doctor.auto_heal=0')
        self.shell('ark_doctor_audit() { echo run >> "$ARK_ROOT/state/runs"; }; handle_doctor --auto')
        self.assertFalse((self.root / 'state/runs').exists())
        self.sb.uci_set('equipe_dashboard.doctor.auto_heal=1')
        self.shell('''
ark_doctor_audit() { echo run >> "$ARK_ROOT/state/runs"; }
handle_doctor --auto
handle_doctor --auto
''')
        self.assertEqual((self.root / 'state/runs').read_text().splitlines(), ['run'])

    def test_future_auto_timestamp_does_not_suppress_audit(self):
        (self.root / 'tmp/ark-doctor-auto.ts').write_text('4102444800\n')
        self.shell('ark_doctor_audit() { echo run > "$ARK_ROOT/state/ran"; }; handle_doctor --auto')
        self.assertTrue((self.root / 'state/ran').exists())

    def test_fw4_never_executes_legacy_wrappers(self):
        for name in ['iptables', 'ip6tables', 'iptables-save', 'ip6tables-save']:
            self.spy(name, 'echo legacy >> "$ARK_ROOT/state/legacy"; exit 1')
        result = self.sb.run_control('doctor-run')
        self.assertEqual(result.returncode, 0)
        self.assertFalse((self.root / 'state/legacy').exists())

    def test_fw4_legacy_table_is_warning_not_automatic_cleanup(self):
        proc = self.root / 'proc/net'
        proc.mkdir(parents=True)
        (proc / 'ip_tables_names').write_text('filter\n')
        result = self.sb.run_control('doctor-run')
        checks = json.loads(result.stdout)['checks']
        self.assertEqual(next(c for c in checks if 'Firewall' in c['name'])['status'], 'WARN')

    def test_unknown_flash_is_not_fabricated_free_space(self):
        self.spy('df', 'exit 1')
        result = self.sb.run_control('doctor-run')
        checks = json.loads(result.stdout)['checks']
        check = next(c for c in checks if c['name'] == 'Espaco Flash (/overlay)')
        self.assertEqual(check['status'], 'WARN')
        self.assertIn('desconhecido', check['message'])

    def test_summary_counts_match_emitted_severities(self):
        result = self.sb.run_control('doctor-run')
        data = json.loads(result.stdout)
        self.assertEqual(data['warnings'], sum(c['status'] == 'WARN' for c in data['checks']))
        self.assertEqual(data['errors'], sum(c['status'] == 'FAIL' for c in data['checks']))

    def test_low_flash_fix_preserves_package_locks_and_temporary_files(self):
        # Regular >4MB overlay: <= 2048 KB free triggers WARN while preserving foreign tempfiles; must pass -Pk
        self.spy(
            'df',
            'case "$1" in -Pk|-P*) ;; *) echo "missing -Pk: $*" >&2; exit 2 ;; esac\n'
            "printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\nroot 16384 14336 2048 88%% /overlay\\n'",
        )
        sentinel = self.root / 'tmp/foreign.tmp'
        sentinel.write_text('preserve')
        result = self.sb.run_control('doctor-fix')
        check = next(c for c in json.loads(result.stdout)['checks'] if c['name'] == 'Espaco Flash (/overlay)')
        self.assertEqual(check['status'], 'WARN')
        self.assertEqual(sentinel.read_text(), 'preserve')

        # 16MB SPI-NOR (overlay_total_kb <= 4096): 2048 KB free is healthy OK; <= 512 KB free triggers WARN
        self.spy('df', "printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\nroot 2432 384 2048 16%% /overlay\\n'")
        r_16_ok = self.sb.run_control('doctor-run')
        chk_16_ok = next(c for c in json.loads(r_16_ok.stdout)['checks'] if c['name'] == 'Espaco Flash (/overlay)')
        self.assertEqual(chk_16_ok['status'], 'OK')

        self.spy('df', "printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\nroot 2432 1920 512 79%% /overlay\\n'")
        r_16_warn = self.sb.run_control('doctor-run')
        chk_16_warn = next(c for c in json.loads(r_16_warn.stdout)['checks'] if c['name'] == 'Espaco Flash (/overlay)')
        self.assertEqual(chk_16_warn['status'], 'WARN')

    def test_busy_without_cache_returns_explicit_json(self):
        lock = self.root / 'tmp/ark-doctor.lockdir'
        lock.mkdir()
        (lock / 'pid').write_text(str(os.getpid()))
        result = self.shell('sleep() { :; }; handle_doctor doctor-run')
        self.assertTrue(json.loads(result.stdout)['busy'])
        self.assertTrue(lock.exists())

    def test_empty_lock_is_not_stolen(self):
        lock = self.root / 'tmp/ark-doctor.lockdir'
        lock.mkdir()
        result = self.shell('sleep() { :; }; handle_doctor doctor-run')
        self.assertTrue(json.loads(result.stdout)['busy'])
        self.assertTrue(lock.exists())

    def test_live_mutation_lock_older_than_timeout_is_preserved(self):
        lock = self.root / 'tmp/ark_mutation.lock'
        lock.mkdir()
        (lock / 'pid').write_text(str(os.getpid()))
        (lock / 'ts').write_text('1')
        self.shell('sleep() { :; }; if ark_acquire_mutation_lock test; then exit 1; fi')
        self.assertEqual((lock / 'pid').read_text(), str(os.getpid()))

    def test_mutation_signal_releases_lock_and_stops_execution(self):
        result = self.sb.run_sh(self.load + '''
ark_acquire_mutation_lock signal-test
_ark_has_mut_lock=1
ark_restore_mutation_trap
kill -TERM $$
echo unsafe > "$ARK_ROOT/state/continued"
''')
        self.assertEqual(result.returncode, 130)
        self.assertFalse((self.root / 'state/continued').exists())
        self.assertFalse((self.root / 'tmp/ark_mutation.lock').exists())

    def test_dead_owner_is_recovered(self):
        lock = self.root / 'tmp/ark-doctor.lockdir'
        lock.mkdir()
        (lock / 'pid').write_text('999999999')
        self.shell('ark_doctor_audit() { :; }; handle_doctor doctor-run')
        self.assertFalse(lock.exists())

    def test_release_preserves_other_owner(self):
        lock = self.root / 'tmp/ark-doctor.lockdir'
        lock.mkdir()
        (lock / 'pid').write_text(str(os.getpid()))
        self.shell('_lock_path="$ARK_ROOT/tmp/ark-doctor.lockdir"; doctor_release_lock')
        self.assertTrue(lock.exists())

    def test_write_capability_is_required_for_mutating_executables(self):
        acl = json.loads((REPO / 'root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json').read_text())['luci-app-equipe-dashboard']
        for path in ['/usr/sbin/equipe-dashboard-control', '/usr/libexec/nlbwmon-action']:
            self.assertNotIn('exec', acl['read']['file'].get(path, []))
            self.assertIn('exec', acl['write']['file'][path])

    def test_watchdog_reports_failure_without_network_or_process_mutation(self):
        self.spy('wget', 'exit 1')
        self.spy('sleep', ':')
        self.spy('logger', 'echo warning >> "$ARK_ROOT/state/warnings"')
        for name in ['uci', 'killall', 'pkill', 'wg', 'sed']:
            self.spy(name, 'echo mutation >> "$ARK_ROOT/state/mutations"; exit 1')
        self.shell('sh ' + shlex.quote(str(REPO / 'root/usr/sbin/ark-web-watchdog')))
        self.assertTrue((self.root / 'state/warnings').exists())
        self.assertFalse((self.root / 'state/mutations').exists())

    def test_firewall_guard_missing_fw4_preserves_external_rules(self):
        self.spy('nft', 'exit 1')
        self.spy('pgrep', 'exit 0')
        self.spy('logger', ':')
        for name in ['mv', 'killall', 'pkill', 'ubus']:
            self.spy(name, 'echo mutation >> "$ARK_ROOT/state/mutations"; exit 1')
        before = self.state()
        self.shell('. ' + shlex.quote(str(REPO / 'root/etc/init.d/ark-firewall-guard')) + '; boot')
        self.assertEqual(before, self.state())
        self.assertFalse((self.root / 'state/mutations').exists())

    def test_feature_toggle_rejects_invalid_input_without_writes(self):
        before = self.state()
        self.shell('''
. "$ARK_LIB_DIR/modules/ezsetup.sh"
if ark_feature_toggle_internal unknown 1; then exit 1; fi
if ark_feature_toggle_internal sqm invalid; then exit 1; fi
''')
        self.assertEqual(before, self.state())

    def test_sqm_disable_does_not_sweep_foreign_qdiscs(self):
        for name in ['tc', 'ip']:
            self.spy(name, 'echo mutation >> "$ARK_ROOT/state/mutations"; exit 0')
        service = self.root / 'etc/init.d/sqm'
        service.parent.mkdir(parents=True, exist_ok=True)
        service.write_text('#!/bin/sh\nexit 0\n')
        service.chmod(0o755)
        self.shell('''
. "$ARK_LIB_DIR/modules/ezsetup.sh"
sync_sqm_flow_offload() { return 0; }
ark_feature_toggle_internal sqm 0
ark_feature_toggle_internal sqm 0
''')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '0')
        self.assertFalse((self.root / 'state/mutations').exists())

    def test_sqm_stop_failure_does_not_claim_disabled(self):
        self.sb.uci_set('equipe_dashboard.sqm=feature')
        self.sb.uci_set('equipe_dashboard.sqm.enabled=1')
        service = self.root / 'etc/init.d/sqm'
        service.parent.mkdir(parents=True, exist_ok=True)
        service.write_text('#!/bin/sh\nexit 1\n')
        service.chmod(0o755)
        self.shell('''
. "$ARK_LIB_DIR/modules/ezsetup.sh"
if ark_feature_toggle_internal sqm 0; then exit 1; fi
''')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '1')

    def test_sync_adguard_ipv6_handles_inline_empty_arrays_and_runs_check_config_without_pgrep(self):
        agh_dir = self.root / 'etc/adguardhome'
        agh_dir.mkdir(parents=True, exist_ok=True)
        yaml_f = agh_dir / 'adguardhome.yaml'
        yaml_f.write_text(
            "dns:\n"
            "  bind_hosts:\n"
            "    - 0.0.0.0\n"
            "  bootstrap_dns: []\n"
            "  fallback_dns: []\n",
            encoding='utf-8',
        )
        # Mock AdGuardHome binary that rejects invalid inline `[]` followed by indented `- ` items, without any running daemon!
        agh_bin = self.root / 'usr/bin/AdGuardHome'
        agh_bin.parent.mkdir(parents=True, exist_ok=True)
        chk_mark = self.root / 'state/agh_checked'
        agh_bin.write_text(
            f'#!/bin/sh\n'
            f'echo "$*" >> "{chk_mark}"\n'
            f'cfg=""\n'
            f'while [ $# -gt 0 ]; do [ "$1" = "--config" ] && cfg="$2"; shift; done\n'
            f'awk \'/\\[\\][ \t]*$/{{inline=1; next}} /^[ \t]*-[ \t]/{{if(inline) exit 1}} {{inline=0}}\' "$cfg"\n',
            encoding='utf-8',
        )
        agh_bin.chmod(0o755)
        self.spy('pgrep', 'exit 1')

        self.shell('sync_adguard_ipv6 1')
        self.assertTrue(chk_mark.exists(), 'AdGuardHome --check-config must run even when pgrep fails')
        out_txt = yaml_f.read_text(encoding='utf-8')
        self.assertIn('  fallback_dns: []\n', out_txt)
        self.assertNotIn('fallback_dns: []\n    -', out_txt)
        self.assertNotIn('bootstrap_dns: []', out_txt)
        self.assertIn('  bootstrap_dns:\n    - 2606:4700:4700::1111\n    - 2001:4860:4860::8888\n', out_txt)

        # If --check-config fails, sync_adguard_ipv6 MUST rollback from .bak_ipv6 even without pgrep
        agh_bin.write_text('#!/bin/sh\nexit 1\n', encoding='utf-8')
        agh_bin.chmod(0o755)
        before_fail = yaml_f.read_text(encoding='utf-8')
        self.shell('sync_adguard_ipv6 0')
        self.assertEqual(yaml_f.read_text(encoding='utf-8'), before_fail)

    def test_post_upgrade_hygiene_promotes_ark_scripts_cleans_configs_and_migrates_profile_backup(self):
        etc_cfg = Path(self.sb.etc_config)
        # 1) ARK config .apk-new files (cleaned while active config + third-party .apk-new are preserved)
        for cfg_name in ('equipe_dashboard', 'equipe_devices', 'qos_equipe', 'starlink_telemetry'):
            (etc_cfg / cfg_name).write_text(f"config test '{cfg_name}'\n\toption keep '1'\n", encoding='utf-8')
            (etc_cfg / f'{cfg_name}.apk-new').write_text('# pkg default\n', encoding='utf-8')
        (etc_cfg / 'third_party.apk-new').write_text('# keep me\n', encoding='utf-8')

        # 2) ARK script .apk-new files across hotplug.d, init.d, ppp/ip-up.d, odhcp6c.user.d, sysctl.d (promoted!)
        script_targets = [
            self.root / 'etc/hotplug.d/net/99-ark-led-wan',
            self.root / 'etc/hotplug.d/iface/30-wireguard-wan',
            self.root / 'etc/init.d/ark-pppoe-early',
            self.root / 'etc/init.d/equipe-traffic-history',
            self.root / 'etc/init.d/starlink-telemetry',
            self.root / 'etc/ppp/ip-up.d/99-ark-mtu',
            self.root / 'etc/odhcp6c.user.d/10-ark-ipv6-hygiene',
            self.root / 'etc/sysctl.d/99-ark-conntrack.conf',
        ]
        for tgt in script_targets:
            tgt.parent.mkdir(parents=True, exist_ok=True)
            tgt.write_text('# old\n', encoding='utf-8')
            Path(str(tgt) + '.apk-new').write_text('#!/bin/sh\n# promoted-new\n', encoding='utf-8')

        # 3) Non-UCI binary/backup files inside /etc/config/ and orphan .apk/.ipk in /root/
        (etc_cfg / 'ark_last_profile_backup.tar.gz').write_bytes(b'PROFILE-BK')
        (etc_cfg / 'firewall.bak.2026').write_text('# old bak\n', encoding='utf-8')
        (etc_cfg / 'dhcp.before_ark').write_text('# old before\n', encoding='utf-8')
        root_home = self.root / 'root'
        root_home.mkdir(parents=True, exist_ok=True)
        (root_home / 'luci-app-ark-router-2.2.43.apk').write_bytes(b'OLD-APK')
        (root_home / 'luci-app-ark-router_2.2.40_all.ipk').write_bytes(b'OLD-IPK')
        (root_home / 'notes.txt').write_text('keep user file', encoding='utf-8')

        r_run = self.sb.run_control('doctor-run')
        chk_run = next(c for c in json.loads(r_run.stdout)['checks'] if 'Higiene Pós-Upgrade' in c['name'])
        self.assertEqual(chk_run['status'], 'WARN')

        r_fix = self.sb.run_control('doctor-fix')
        chk_fix = next(c for c in json.loads(r_fix.stdout)['checks'] if 'Higiene Pós-Upgrade' in c['name'])
        self.assertEqual(chk_fix['status'], 'FIXED')

        for cfg_name in ('equipe_dashboard', 'equipe_devices', 'qos_equipe', 'starlink_telemetry'):
            self.assertFalse((etc_cfg / f'{cfg_name}.apk-new').exists())
            self.assertIn("option keep '1'", (etc_cfg / cfg_name).read_text(encoding='utf-8'))
        self.assertTrue((etc_cfg / 'third_party.apk-new').exists())

        for tgt in script_targets:
            self.assertFalse(Path(str(tgt) + '.apk-new').exists())
            self.assertIn('promoted-new', tgt.read_text(encoding='utf-8'))

        self.assertFalse((etc_cfg / 'ark_last_profile_backup.tar.gz').exists())
        self.assertEqual((self.root / 'etc/ark-router/ark_last_profile_backup.tar.gz').read_bytes(), b'PROFILE-BK')
        self.assertFalse((etc_cfg / 'firewall.bak.2026').exists())
        self.assertFalse((etc_cfg / 'dhcp.before_ark').exists())
        self.assertFalse((root_home / 'luci-app-ark-router-2.2.43.apk').exists())
        self.assertFalse((root_home / 'luci-app-ark-router_2.2.40_all.ipk').exists())
        self.assertTrue((root_home / 'notes.txt').exists())

        r_clean = self.sb.run_control('doctor-run')
        chk_clean = next(c for c in json.loads(r_clean.stdout)['checks'] if 'Higiene Pós-Upgrade' in c['name'])
        self.assertEqual(chk_clean['status'], 'OK')

    def test_doctor_dns_allservers_preserves_port_suffix_and_local_forwarders_and_stale_cache_sync(self):
        # 1) allservers=1 with >2 external servers + #port suffix + local 127.0.0.1#5053 / ::1#5353 + split-horizon
        self.sb.run_sh(
            "uci -q delete dhcp.@dnsmasq[0].server; "
            "uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5053'; "
            "uci add_list dhcp.@dnsmasq[0].server='::1#5353'; "
            "uci add_list dhcp.@dnsmasq[0].server='9.9.9.9#9953'; "
            "uci add_list dhcp.@dnsmasq[0].server='149.112.112.112#9953'; "
            "uci add_list dhcp.@dnsmasq[0].server='208.67.222.222#443'; "
            "uci add_list dhcp.@dnsmasq[0].server='/intranet.lan/10.10.0.1'; "
            "uci set dhcp.@dnsmasq[0].allservers='1'; "
            "uci set dhcp.@dnsmasq[0].noresolv='1'; "
            "uci commit dhcp"
        )
        r_fix = self.sb.run_control('doctor-fix')
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        srvs = self.sb.uci_get('dhcp.@dnsmasq[0].server').split()
        self.assertIn('127.0.0.1#5053', srvs)
        self.assertIn('::1#5353', srvs)
        self.assertIn('9.9.9.9#9953', srvs)
        self.assertIn('208.67.222.222#443', srvs)
        self.assertIn('/intranet.lan/10.10.0.1', srvs)
        self.assertNotIn('149.112.112.112#9953', srvs)

        # 2) AdGuard Home cachesize=0 deduplication MUST also strip use-stale-cache=3600 via ark_dnsmasq_sync_stale_cache 0
        self.sb.run_sh(
            "uci set equipe_perf.settings=performance; "
            "uci set equipe_perf.settings.adblock_enabled='1'; "
            "uci set equipe_perf.settings.adguard_enabled='1'; "
            "uci -q delete dhcp.@dnsmasq[0].server; "
            "uci add_list dhcp.@dnsmasq[0].server='127.0.0.1#5335'; "
            "uci set dhcp.@dnsmasq[0].cachesize='10000'; "
            "uci set dhcp.@dnsmasq[0].extraconftext='min-cache-ttl=60\\nuse-stale-cache=3600'; "
            "uci commit equipe_perf; uci commit dhcp"
        )
        r_agh = self.sb.run_control('doctor-fix', env_extra={'ARK_TEST_DNSMASQ_STALE': '1'})
        self.assertEqual(r_agh.returncode, 0, r_agh.stderr)
        self.assertEqual(self.sb.uci_get('dhcp.@dnsmasq[0].cachesize'), '0')
        extra = self.sb.uci_get('dhcp.@dnsmasq[0].extraconftext') or ''
        self.assertNotIn('use-stale-cache', extra)
        self.assertIn('min-cache-ttl=60', extra)

    def test_doctor_tunnel_wan_saves_offload_snapshot_and_ark_kernel_kmod_feed_and_asu_fix(self):
        # 1) Tunnel WAN (6in4) with flow_offloading=1 -> --fix saves sqm.ark_offload_snapshot!
        self.sb.run_sh(
            "uci set sqm.wan1.enabled='0'; uci set sqm.wan2.enabled='0'; uci commit sqm; "
            "uci set mwan3.wan.enabled='0'; uci set mwan3.wan2.enabled='0'; uci commit mwan3; "
            "uci set network.wan6tun=interface; uci set network.wan6tun.proto='6in4'; uci commit network; "
            "uci set firewall.@defaults[0].flow_offloading='1'; "
            "uci set firewall.@defaults[0].flow_offloading_hw='0'; uci commit firewall"
        )
        r_tun = self.sb.run_control('doctor-fix')
        self.assertEqual(r_tun.returncode, 0, r_tun.stderr)
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.saved_flow_offloading'), '1')
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.ready'), '1')

        # 2) ARK Custom Kernel: Stock kmods/6.12.112 URL and mismatched vermagic MUST WARN; Attended Sysupgrade MUST fix to 0
        (self.root / 'sys/kernel').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/kernel/ark_caps').write_text('ark_rev=2\nsfo_post_ifb=1\ncake_mq_701_03=1\n', encoding='utf-8')
        repo_d = self.root / 'etc/apk/repositories.d'
        repo_d.mkdir(parents=True, exist_ok=True)
        (self.root / 'etc/apk/world').write_text('kernel=6.12.112~ea5240d9397812a78e04b13eedaab321-r1\n', encoding='utf-8')
        (repo_d / 'distfeeds.list').write_text(
            'https://downloads.openwrt.org/releases/25.12.6/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n',
            encoding='utf-8',
        )
        self.sb.run_sh(
            "uci set attendedsysupgrade.client=client; "
            "uci set attendedsysupgrade.client.login_check_for_upgrades='1'; "
            "uci commit attendedsysupgrade"
        )
        r_k1 = self.sb.run_control('doctor-run', env_extra={'ARK_TEST_KVER': '6.12.112'})
        chks_k1 = {c['name']: c for c in json.loads(r_k1.stdout)['checks']}
        self.assertEqual(chks_k1['Feed kmod (Kernel Customizado)']['status'], 'WARN')
        self.assertEqual(chks_k1['Protecao Kernel ARK (Attended Sysupgrade)']['status'], 'WARN')

        # Wrong vermagic on despensativo.github.io -> still WARN!
        (repo_d / 'distfeeds.list').write_text(
            'https://despensativo.github.io/ark-router-kernel/25.12.6-ark2/targets/mediatek/filogic/kmods/6.12.112-1-11111111111111111111111111111111/packages.adb\n',
            encoding='utf-8',
        )
        r_k2 = self.sb.run_control('doctor-run', env_extra={'ARK_TEST_KVER': '6.12.112'})
        chks_k2 = {c['name']: c for c in json.loads(r_k2.stdout)['checks']}
        self.assertEqual(chks_k2['Feed kmod (Kernel Customizado)']['status'], 'WARN')

        # Exact matching vermagic on despensativo.github.io + doctor-fix -> Feed OK & ASU FIXED (login_check_for_upgrades=0)
        (repo_d / 'distfeeds.list').write_text(
            'https://despensativo.github.io/ark-router-kernel/25.12.6-ark2/targets/mediatek/filogic/kmods/6.12.112-1-ea5240d9397812a78e04b13eedaab321/packages.adb\n',
            encoding='utf-8',
        )
        r_k3 = self.sb.run_control('doctor-fix', env_extra={'ARK_TEST_KVER': '6.12.112'})
        chks_k3 = {c['name']: c for c in json.loads(r_k3.stdout)['checks']}
        self.assertEqual(chks_k3['Feed kmod (Kernel Customizado)']['status'], 'OK')
        self.assertEqual(chks_k3['Protecao Kernel ARK (Attended Sysupgrade)']['status'], 'FIXED')
        self.assertEqual(self.sb.uci_get('attendedsysupgrade.client.login_check_for_upgrades'), '0')

    def test_doctor_ap_mode_flags_live_dnsmasq_and_traffic_history_and_dead_usteerd_and_mu_edca(self):
        # 1) AP Mode with dhcp.lan clean (ignore=1, disabled) BUT live dnsmasq_pid + active equipe-traffic-history
        self.sb.run_sh(
            "uci set equipe_dashboard.main=settings; "
            "uci set equipe_dashboard.main.network_mode='ap'; "
            "uci set equipe_dashboard.wifi=settings; "
            "uci set equipe_dashboard.wifi.usteer_enabled='1'; "
            "uci set equipe_dashboard.wifi.wifi6_accel='1'; "
            "uci set dhcp.lan.ignore='1'; uci set dhcp.lan.dhcpv4='disabled'; "
            "uci set dhcp.lan.dhcpv6='disabled'; uci set dhcp.lan.ra='disabled'; "
            "uci -q delete dhcp.lan.dhcp_option; uci -q delete dhcp.lan.dns; "
            "uci commit equipe_dashboard; uci commit dhcp"
        )
        # Unified SSID across 2.4G HE20 (with bad he_mu_edca_ac_be_timer=255) and 5G HE80
        (Path(self.sb.etc_config) / 'wireless').write_text(
            "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n\toption htmode 'HE20'\n\toption disabled '0'\n\toption legacy_rates '0'\n\toption he_twt_required '0'\n\toption he_mu_edca_ac_be_timer '255'\n"
            "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption htmode 'HE80'\n\toption disabled '0'\n\toption he_twt_required '0'\n\toption he_mu_edca_ac_be_timer '1'\n\toption he_mu_edca_ac_bk_timer '1'\n\toption he_mu_edca_ac_vi_timer '1'\n\toption he_mu_edca_ac_vo_timer '1'\n"
            "config wifi-iface 'ap2'\n\toption device 'radio0'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'ARK_AP'\n\toption encryption 'psk2'\n\toption disabled '0'\n\toption wpa_group_rekey '86400'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n\toption multicast_to_unicast '0'\n\toption dtim_period '1'\n\toption ieee80211k '1'\n\toption rnr '1'\n\toption rrm_beacon_report '0'\n\toption auth_cache '1'\n"
            "config wifi-iface 'ap5'\n\toption device 'radio1'\n\toption network 'lan'\n\toption mode 'ap'\n\toption ssid 'ARK_AP'\n\toption encryption 'psk2'\n\toption disabled '0'\n\toption wpa_group_rekey '86400'\n\toption disassoc_low_ack '0'\n\toption skip_inactivity_poll '0'\n\toption max_inactivity '600'\n\toption multicast_to_unicast '1'\n\toption ieee80211k '1'\n\toption rnr '1'\n\toption rrm_beacon_report '0'\n\toption auth_cache '1'\n",
            encoding='utf-8',
        )
        svc_log = self.root / 'state/ap_svc.log'
        for svc_name in ('dnsmasq', 'equipe-traffic-history', 'usteer'):
            init_f = self.root / 'etc/init.d' / svc_name
            init_f.parent.mkdir(parents=True, exist_ok=True)
            init_f.write_text(
                f'#!/bin/sh\n[ "$1" = "enabled" ] && exit 0\necho "{svc_name}:$1" >> "{svc_log}"\nexit 0\n',
                encoding='utf-8',
            )
            init_f.chmod(0o755)
        for s in ('sqm', 'mwan3', 'miniupnpd', 'nlbwmon'):
            sf = self.root / 'etc/init.d' / s
            if sf.exists():
                sf.write_text('#!/bin/sh\n[ "$1" = "enabled" ] && exit 1\nexit 0\n', encoding='utf-8')
                sf.chmod(0o755)

        # dnsmasq alive (20874), equipe-traffic-history alive, usteerd DEAD despite enabled!
        self.spy('pidof', 'case "$1" in dnsmasq) echo 20874; exit 0 ;; *) exit 1 ;; esac')
        self.spy(
            'pgrep',
            'case "$*" in *dnsmasq*) echo 20874; exit 0 ;; *equipe-traffic-history*) echo 20900; exit 0 ;; *usteerd*) exit 1 ;; *) exit 1 ;; esac',
        )

        r_run = self.sb.run_control('doctor-run')
        self.assertEqual(r_run.returncode, 0, r_run.stderr)
        chks = {c['name']: c for c in json.loads(r_run.stdout)['checks']}
        self.assertEqual(chks['Tabela de Clientes']['status'], 'WARN')
        self.assertEqual(chks['Blindagem de Ponto de Acesso (AP)']['status'], 'WARN')
        self.assertIn('dnsmasq', chks['Blindagem de Ponto de Acesso (AP)']['message'])
        self.assertIn('equipe-traffic-history', chks['Blindagem de Ponto de Acesso (AP)']['message'])
        self.assertEqual(chks['Band Steering (usteer)']['status'], 'WARN')
        self.assertEqual(chks['Estabilidade Wi-Fi Mobile & IoT']['status'], 'WARN')

        r_fix = self.sb.run_control('doctor-fix')
        self.assertEqual(r_fix.returncode, 0, r_fix.stderr)
        chks_fix = {c['name']: c for c in json.loads(r_fix.stdout)['checks']}
        self.assertEqual(chks_fix['Blindagem de Ponto de Acesso (AP)']['status'], 'FIXED')
        self.assertEqual(chks_fix['Band Steering (usteer)']['status'], 'FIXED')
        self.assertEqual(chks_fix['Estabilidade Wi-Fi Mobile & IoT']['status'], 'FIXED')
        log_lines = svc_log.read_text(encoding='utf-8').splitlines()
        self.assertIn('dnsmasq:stop', log_lines)
        self.assertIn('dnsmasq:disable', log_lines)
        self.assertIn('equipe-traffic-history:stop', log_lines)
        self.assertIn('equipe-traffic-history:disable', log_lines)
        self.assertIn('usteer:restart', log_lines)
        for ac in ('be', 'bk', 'vi', 'vo'):
            self.assertEqual(self.sb.uci_get(f'wireless.radio0.he_mu_edca_ac_{ac}_timer'), '1')

        # Real OpenWrt BusyBox v1.37 regression: argv[0]="/sbin/usteerd" makes `pgrep -x usteerd` exit 1 while `pidof usteerd` succeeds
        self.spy('pidof', 'case "$1" in usteerd) echo 5612; exit 0 ;; *) exit 1 ;; esac')
        self.spy('pgrep', 'exit 1')
        r_post = self.sb.run_control('doctor-run')
        self.assertEqual(r_post.returncode, 0, r_post.stderr)
        chks_post = {c['name']: c for c in json.loads(r_post.stdout)['checks']}
        self.assertEqual(chks_post['Band Steering (usteer)']['status'], 'OK')

    def test_ezsetup_profile_preserves_manual_sqm_and_stores_validated_backup_outside_etc_config(self):
        # 1) Manual SQM (waveform_aplus=0) must NOT have script / eqdisc_opts / iqdisc_opts overwritten
        self.sb.run_sh(
            "uci set sqm.wan1.waveform_aplus='0'; "
            "uci set sqm.wan1.script='piece_of_cake.qos'; "
            "uci set sqm.wan1.eqdisc_opts='besteffort nat wash'; "
            "uci set sqm.wan1.iqdisc_opts='besteffort nat ingress rtt 35ms'; "
            "uci commit sqm"
        )
        r_prof = self.sb.run_control('profile', 'gamer')
        self.assertEqual(r_prof.returncode, 0, r_prof.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.script'), 'piece_of_cake.qos')
        self.assertEqual(self.sb.uci_get('sqm.wan1.eqdisc_opts'), 'besteffort nat wash')
        self.assertEqual(self.sb.uci_get('sqm.wan1.iqdisc_opts'), 'besteffort nat ingress rtt 35ms')

        # 2) Backup MUST be written in /etc/ark-router/ark_last_profile_backup.tar.gz, NEVER in /etc/config/
        new_bk = self.root / 'etc/ark-router/ark_last_profile_backup.tar.gz'
        old_bk = Path(self.sb.etc_config) / 'ark_last_profile_backup.tar.gz'
        self.assertTrue(new_bk.is_file())
        self.assertFalse(old_bk.exists())

        # 3) Legacy fallback: move backup to /etc/config/ -> status sees it, restore migrates & deletes legacy in /etc/config/
        new_bk.replace(old_bk)
        r_st = self.sb.run_control('profile', 'status')
        self.assertTrue(json.loads(r_st.stdout)['has_backup'])
        self.sb.uci_set('equipe_dashboard.main.operation_profile=standard')
        r_rest = self.sb.run_control('profile', 'restore')
        self.assertEqual(r_rest.returncode, 0, r_rest.stderr)
        self.assertFalse(old_bk.exists())

        # 4) Unsafe tar archive with symlink MUST be rejected by ark_tar_archive_is_safe before tar -xzf!
        bad_stage = self.root / 'tmp/bad_tar_stage'
        (bad_stage / 'etc/config').mkdir(parents=True, exist_ok=True)
        (bad_stage / 'etc/config/pwn').symlink_to('/etc/passwd')
        self.sb.run_sh(f'tar -czf "{new_bk}" -C "{bad_stage}" .')
        r_bad = self.sb.run_control('profile', 'restore')
        self.assertNotEqual(r_bad.returncode, 0)
        self.assertFalse((Path(self.sb.etc_config) / 'pwn').exists())

    # ---- doctor_adv.sh (auditorias avançadas) -------------------------------------------------

    def _run_checks(self, cmd='doctor-run'):
        r = self.sb.run_control(cmd)
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(data['warnings'], sum(c['status'] == 'WARN' for c in data['checks']))
        self.assertEqual(data['errors'], sum(c['status'] == 'FAIL' for c in data['checks']))
        return data['checks'], r.stdout

    @staticmethod
    def _named(checks, name):
        return [c for c in checks if c['name'] == name]

    def _write(self, rel, text, mode=None):
        p = self.root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding='utf-8')
        if mode is not None:
            p.chmod(mode)
        return p

    def _mode(self, mode):
        self.sb.run_sh(
            "uci set equipe_dashboard.main=settings; "
            f"uci set equipe_dashboard.main.network_mode='{mode}'; uci commit equipe_dashboard"
        )

    def test_doctor_adv_firewall_wan_accept_fails_readonly_and_fix_only_tightens_forward(self):
        fw = (
            "config defaults\n\toption input 'REJECT'\n\toption output 'ACCEPT'\n\toption forward 'REJECT'\n"
            "\toption flow_offloading '0'\n\toption flow_offloading_hw '0'\n"
            "config zone\n\toption name 'lan'\n\tlist network 'lan'\n\toption input 'ACCEPT'\n\toption forward 'ACCEPT'\n"
            "config zone\n\toption name 'wan'\n\tlist network 'wan'\n\tlist network 'wan2'\n"
            "\toption input 'ACCEPT'\n\toption output 'ACCEPT'\n\toption forward 'ACCEPT'\n\toption masq '1'\n"
            "config zone\n\toption name 'wireguard'\n\tlist network 'wg0'\n\toption input 'ACCEPT'\n\toption forward 'ACCEPT'\n"
        )
        (Path(self.sb.etc_config) / 'firewall').write_text(fw, encoding='utf-8')
        with open(Path(self.sb.etc_config) / 'network', 'a', encoding='utf-8') as f:
            f.write("\nconfig interface 'wg0'\n\toption proto 'wireguard'\n")
        before = self.state()
        checks, _ = self._run_checks()
        chk = self._named(checks, 'Política de Zonas do Firewall')
        self.assertEqual([c['status'] for c in chk], ['FAIL'])
        self.assertIn('wan.input=ACCEPT', chk[0]['message'])
        self.assertIn('wan.forward=ACCEPT', chk[0]['message'])
        self.assertNotIn('wireguard', chk[0]['message'])
        self.assertEqual(before, self.state(), 'doctor-run (auto_fix=0) nao pode mutar UCI')

        self._run_checks('doctor-fix')
        self.assertEqual(self.sb.uci_get('firewall.@zone[1].forward'), 'REJECT')
        self.assertEqual(self.sb.uci_get('firewall.@zone[1].input'), 'ACCEPT', 'anti-lockout: input nunca e alterado')
        self.assertEqual(self.sb.uci_get('firewall.@zone[2].input'), 'ACCEPT', 'zona wireguard intocada')
        self.assertEqual(self.sb.uci_get('firewall.@zone[0].forward'), 'ACCEPT', 'zona lan intocada')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.doctor.saved_fw_wan_forward'), 'ACCEPT')

        # wan restritiva + wireguard ACCEPT intencional => OK (zero falso positivo)
        self.sb.uci_set('firewall.@zone[1].input=REJECT')
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Política de Zonas do Firewall')], ['OK'])

        # guest com forward=ACCEPT vaza para a LAN => WARN (sem auto-fix)
        with open(Path(self.sb.etc_config) / 'firewall', 'a', encoding='utf-8') as f:
            f.write("config zone\n\toption name 'guest'\n\tlist network 'guest'\n\toption input 'REJECT'\n\toption forward 'ACCEPT'\n")
        with open(Path(self.sb.etc_config) / 'network', 'a', encoding='utf-8') as f:
            f.write("\nconfig interface 'guest'\n\toption proto 'static'\n")
        checks, _ = self._run_checks()
        chk = self._named(checks, 'Política de Zonas do Firewall')
        self.assertEqual([c['status'] for c in chk], ['WARN'])
        self.assertIn('guest.forward=ACCEPT', chk[0]['message'])

    def _wifi_cfg(self, ifaces):
        radios = (
            "config wifi-device 'radio0'\n\toption type 'mac80211'\n\toption band '2g'\n\toption htmode 'HE20'\n"
            "config wifi-device 'radio1'\n\toption type 'mac80211'\n\toption band '5g'\n\toption htmode 'HE160'\n"
        )
        body = ''
        for sec, dev, ssid, key, extra in ifaces:
            body += (f"config wifi-iface '{sec}'\n\toption device '{dev}'\n\toption network 'lan'\n\toption mode 'ap'\n"
                     f"\toption ssid '{ssid}'\n\toption encryption 'psk2'\n\toption key '{key}'\n{extra}")
        (Path(self.sb.etc_config) / 'wireless').write_text(radios + body, encoding='utf-8')

    def test_doctor_adv_wifi_same_radio_duplicate_vap_pmf_and_psk_mismatch_log(self):
        self._wifi_cfg([
            ('default_radio0', 'radio0', 'CASA_ARK1', 'Senha2G-Xyz', ''),
            ('default_radio1', 'radio1', 'CASA_ARK5g1', 'SenhaA-Xyz', "\toption ieee80211w '1'\n"),
            ('extra_gamer_r1', 'radio1', 'CASA_ARK5g1', 'SenhaB-Xyz', ''),
        ])
        self.spy('logread', "for i in 1 2 3 4; do echo \"Sun Dec 21 00:17:3$i 2026 daemon.info hostapd: phy1-ap1: AP-STA-POSSIBLE-PSK-MISMATCH aa:bb:cc:dd:ee:0$i\"; done")
        before = self.state()
        checks, out = self._run_checks()
        self.assertEqual(before, self.state())
        for secret in ('Senha2G-Xyz', 'SenhaA-Xyz', 'SenhaB-Xyz'):
            self.assertNotIn(secret, out)
        pw = self._named(checks, 'Coerencia de Senha Wi-Fi')
        self.assertEqual([c['status'] for c in pw], ['FAIL'])
        self.assertIn('mesmo rádio radio1 (5GHz)', pw[0]['message'])
        self.assertIn('default_radio1 e extra_gamer_r1', pw[0]['message'])
        self.assertIn('PMF', pw[0]['message'])
        self.assertNotIn('entre as bandas', pw[0]['message'])
        crypto = self._named(checks, 'Coerencia Criptografica Wi-Fi')
        self.assertNotIn('OK', [c['status'] for c in crypto], 'nunca OK com senha divergente')
        self.assertEqual([c['status'] for c in crypto], ['WARN'])
        self.assertIn('default_radio1=1', crypto[0]['message'])
        self.assertIn('extra_gamer_r1=0', crypto[0]['message'])
        psk = self._named(checks, 'Autenticação Wi-Fi (PSK)')
        self.assertEqual([c['status'] for c in psk], ['FAIL'])
        self.assertIn('4 falhas', psk[0]['message'])
        self.assertIn('phy1-ap1', psk[0]['message'])
        self.assertNotIn('aa:bb:cc', out, 'MACs de clientes nao vazam no relatorio')

        # doctor-fix nunca altera senha/PMF automaticamente
        self._run_checks('doctor-fix')
        self.assertEqual(self.sb.uci_get('wireless.extra_gamer_r1.key'), 'SenhaB-Xyz')
        self.assertIsNone(self.sb.uci_get('wireless.extra_gamer_r1.ieee80211w'))
        self.assertEqual(self.sb.uci_get('wireless.default_radio1.ieee80211w'), '1')

    def test_doctor_adv_wifi_cross_band_mismatch_pmf_default_and_no_logread(self):
        # Senhas diferentes entre bandas => mensagem historica "entre as bandas"; logread ausente => sem check PSK
        self._wifi_cfg([
            ('ap2', 'radio0', 'ARK', 'Chave-Um-123', ''),
            ('ap5', 'radio1', 'ARK', 'Chave-Dois-456', ''),
        ])
        checks, _ = self._run_checks()
        pw = self._named(checks, 'Coerencia de Senha Wi-Fi')
        self.assertEqual([c['status'] for c in pw], ['FAIL'])
        self.assertIn('entre as bandas', pw[0]['message'])
        self.assertEqual(self._named(checks, 'VAP Wi-Fi Duplicada'), [])
        self.assertEqual(self._named(checks, 'Autenticação Wi-Fi (PSK)'), [])
        self.assertNotIn('OK', [c['status'] for c in self._named(checks, 'Coerencia Criptografica Wi-Fi')])

        # PMF explicito 0 == default psk2 (0) => OK sem falso positivo
        self._wifi_cfg([
            ('ap2', 'radio0', 'ARK', 'Chave-Igual-1', "\toption ieee80211w '0'\n"),
            ('ap5', 'radio1', 'ARK', 'Chave-Igual-1', ''),
        ])
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Coerencia Criptografica Wi-Fi')], ['OK'])
        self.assertEqual(self._named(checks, 'Coerencia de Senha Wi-Fi'), [])

        # PMF opcional (1) vs desativado (0) entre bandas => WARN, sem auto-fix
        self._wifi_cfg([
            ('ap2', 'radio0', 'ARK', 'Chave-Igual-1', "\toption ieee80211w '1'\n"),
            ('ap5', 'radio1', 'ARK', 'Chave-Igual-1', ''),
        ])
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Coerencia Criptografica Wi-Fi')], ['WARN'])

    def test_doctor_adv_beacon_rate_unit_and_sysctl_conntrack_hygiene(self):
        self._wifi_cfg([('ap5', 'radio1', 'ARK5', 'Chave-Igual-1', '')])
        self.sb.uci_set('wireless.radio1.beacon_rate=12000')
        sd = 'etc/sysctl.d/'
        self._write(sd + '99-ark-conntrack.conf', 'net.netfilter.nf_conntrack_acct=1\n')
        self._write(sd + '99-z-ark-conntrack.conf', 'net.netfilter.nf_conntrack_max=15360\n')
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Higiene Sysctl (Conntrack)')], ['OK'],
                         'pacote 99-ark + usuario 99-z e sobreposicao intencional, nao duplicata')
        br = self._named(checks, 'Beacon Rate Wi-Fi (100 kbps)')
        self.assertEqual([c['status'] for c in br], ['WARN'])
        self.assertIn('radio1=12000', br[0]['message'])
        self.assertEqual(self.sb.uci_get('wireless.radio1.beacon_rate'), '12000')

        legacy = self._write(sd + '99-ark-conntrack-max.conf', 'net.netfilter.nf_conntrack_max=65536\n')
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Higiene Sysctl (Conntrack)')], ['WARN'])
        self.assertTrue(legacy.exists(), 'doctor-run nao remove arquivos')

        checks, _ = self._run_checks('doctor-fix')
        self.assertFalse(legacy.exists())
        self.assertTrue((self.root / sd / '99-ark-conntrack.conf').exists())
        self.assertTrue((self.root / sd / '99-z-ark-conntrack.conf').exists())
        self.assertEqual(self.sb.uci_get('wireless.radio1.beacon_rate'), '120')
        self.assertEqual([c['status'] for c in self._named(checks, 'Beacon Rate Wi-Fi (100 kbps)')], ['FIXED'])

    def _tc_spy(self, filters):
        self.spy('tc', 'case "$*" in *"filter show dev pppoe-wan"*) cat <<\'EOF\'\n' + filters + 'EOF\n;; *) exit 0 ;; esac')

    def _df_spy(self, total, free):
        self.spy('df', f"printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\n/dev/mtdblock8 {total} {total - free} {free} 13%% /overlay\\n'")

    def test_doctor_adv_sqm_ingress_best_effort_guard_and_flash_advice(self):
        be = ('filter parent ffff: protocol all pref 1 u32 chain 0\n'
              'filter parent ffff: protocol all pref 1 u32 chain 0 fh 800::800 order 2048 key ht 800 bkt 0 terminal flowid not_in_hw\n'
              '\taction order 1: skbedit  priority :2 continue\n'
              'filter parent ffff: protocol all pref 10 u32 chain 0\n'
              '\taction order 1: mirred (Egress Redirect to device ifb4wan) stolen\n')
        self._tc_spy(be)
        self._df_spy(2764, 2350)
        before = self.state()
        checks, _ = self._run_checks()
        self.assertEqual(before, self.state())
        q = self._named(checks, 'QoS Ingress (pppoe-wan)')
        self.assertEqual([c['status'] for c in q], ['WARN'])
        self.assertIn('NÃO instale', q[0]['message'])
        self.assertIn('16 MB', q[0]['message'])
        self.assertIn('2350 KB', q[0]['message'])

        # Flash grande (W6x NAND/eMMC): instalação apenas opcional
        self._df_spy(200000, 150000)
        checks, _ = self._run_checks()
        q = self._named(checks, 'QoS Ingress (pppoe-wan)')
        self.assertEqual([c['status'] for c in q], ['WARN'])
        self.assertIn('opcional', q[0]['message'])

        # Politica completa (pedit/csum presentes) => sem aviso
        self._tc_spy('filter parent ffff: protocol ip pref 2 u32 chain 0\n\taction order 2:  pedit action pipe keys 1\n'
                     'filter parent ffff: protocol all pref 10 u32 chain 0\n')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'QoS Ingress (pppoe-wan)'), [])

        # besteffort+wash intencional => ignorado mesmo com guard residual
        self._tc_spy(be)
        self.sb.uci_set('sqm.wan1.iqdisc_opts=besteffort nat wash ingress')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'QoS Ingress (pppoe-wan)'), [])

    def _dhcp_wan_behind_pppoe_modem(self):
        (Path(self.sb.etc_config) / 'network').write_text(
            "config globals 'globals'\n\toption packet_steering '1'\n"
            "config device\n\toption name 'wan'\n\toption mtu '1500'\n"
            "config interface 'wan'\n\toption device 'wan'\n\toption proto 'dhcp'\n"
            "config interface 'lan'\n\toption proto 'static'\n\toption ipaddr '192.168.73.1'\n",
            encoding='utf-8')
        self._write('sys/class/net/wan/mtu', '1492\n')
        self._write('tmp/ark-mtu-probed-wan', '1492\n')
        self.sb.uci_set('dhcp.lan.ra_mtu=1500')

    def test_doctor_adv_mtu_split_brain_dhcp_behind_pppoe_modem_router_only(self):
        self._dhcp_wan_behind_pppoe_modem()
        self._mode('router')
        before = self.state()
        checks, _ = self._run_checks()
        self.assertEqual(before, self.state())
        m = self._named(checks, 'Coerência MTU WAN/RA (wan)')
        self.assertEqual([c['status'] for c in m], ['WARN'])
        self.assertIn('kernel wan=1492', m[0]['message'])
        self.assertIn('ra_mtu=1500', m[0]['message'])
        self.assertIn('overhead 44 mpu 84', m[0]['message'])

        checks, _ = self._run_checks('doctor-fix')
        self.assertEqual(self.sb.uci_get('dhcp.lan.ra_mtu'), '1492')
        self.assertEqual(self.sb.uci_get('network.@device[0].mtu'), '1500', 'MTU da porta WAN nunca muda as cegas')
        self.assertEqual([c['status'] for c in self._named(checks, 'Coerência MTU WAN/RA (wan)')], ['FIXED'])
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Coerência MTU WAN/RA (wan)')], ['OK'])

    def test_doctor_adv_ap_mode_skips_mtu_ra_and_ipv6_pd(self):
        self._dhcp_wan_behind_pppoe_modem()
        self._mode('ap')
        self.spy('logread', "echo 'daemon.warn odhcpd[1]: A default route is present but there is no public prefix on lan thus we announce no default route by setting ra_lifetime to 0!'")
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Coerência MTU WAN/RA (wan)'), [])
        self.assertEqual(self._named(checks, 'Delegação de Prefixo IPv6 (DHCPv6-PD)'), [])
        self.assertEqual(self.sb.uci_get('dhcp.lan.ra_mtu'), '1500')

    def test_doctor_adv_ipv6_pd_missing_warns_and_relay_is_silent(self):
        with open(Path(self.sb.etc_config) / 'network', 'a', encoding='utf-8') as f:
            f.write("\nconfig interface 'wan6'\n\toption device '@wan'\n\toption proto 'dhcpv6'\n")
        self._mode('router')
        self.spy('ubus', 'case "$*" in *"network.interface.wan6 status"*) '
                 'printf \'{"up":true,"ipv6-address":[{"address":"2804:214:d:1f2e::1","mask":64}],"ipv6-prefix":[]}\\n\' ;; '
                 '*) printf \'{}\\n\' ;; esac')
        checks, _ = self._run_checks()
        pd = self._named(checks, 'Delegação de Prefixo IPv6 (DHCPv6-PD)')
        self.assertEqual([c['status'] for c in pd], ['WARN'])
        self.assertIn('ra_lifetime=0', pd[0]['message'])

        # wan6 parado, mas odhcpd acusa ausencia de prefixo publico => WARN pela evidencia do log
        self.spy('ubus', "printf '{}\\n'")
        self.spy('logread', "echo 'daemon.warn odhcpd[1]: A default route is present but there is no public prefix on lan thus we announce no default route by setting ra_lifetime to 0!'")
        checks, _ = self._run_checks()
        pd = self._named(checks, 'Delegação de Prefixo IPv6 (DHCPv6-PD)')
        self.assertEqual([c['status'] for c in pd], ['WARN'])
        self.assertIn("1x 'no public prefix on lan'", pd[0]['message'])

        # Modo Relay IPv6 (repasse do /64) => intencional, silencioso
        self.sb.run_sh("uci set equipe_dashboard.ipv6=ipv6; uci set equipe_dashboard.ipv6.relay='1'; uci commit equipe_dashboard")
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Delegação de Prefixo IPv6 (DHCPv6-PD)'), [])

    def _cpu_topology(self, cores, affinity, rps, download):
        self._write('proc/cpuinfo', ''.join(f'processor\t: {i}\n' for i in range(cores)))
        hdr = '           ' + ''.join(f'CPU{i}       ' for i in range(cores)) + '\n'
        lines = ''.join(f' {irq}:   1000   2000   GICv3 229 Level     15100000.ethernet\n' for irq in affinity)
        lines += ' 83:   968   398730   GICv3 245 Level     mt7915e\n'
        self._write('proc/interrupts', hdr + lines)
        for irq, mask in affinity.items():
            self._write(f'proc/irq/{irq}/smp_affinity', mask + '\n')
        self._write('proc/irq/83/smp_affinity', '2\n')
        for path, mask in rps.items():
            self._write(f'sys/class/net/{path}/rps_cpus', mask + '\n')
        self.sb.uci_set(f'sqm.wan1.download={download}')

    def test_doctor_adv_irq_rps_no_false_positive_on_t1_and_w6x_pinning(self):
        # WR3000 T1: irq76=1, irq77=2, wan RPS=3, ifb rx-0=1/rx-1=2
        self._cpu_topology(2, {76: '1', 77: '2'},
                           {'wan/queues/rx-0': '3', 'ifb4wan/queues/rx-0': '1', 'ifb4wan/queues/rx-1': '2', 'lan1/queues/rx-0': '1'}, 900000)
        checks, _ = self._run_checks()
        irq = self._named(checks, 'Afinidade IRQ/RPS (Multicore)')
        self.assertEqual([c['status'] for c in irq], ['OK'])
        self.assertIn('76=1 77=2', irq[0]['message'])

        # W6x 4-core: Eth 0x2/0x8, RPS LAN 0x1 (singleq IFB)
        self._cpu_topology(4, {76: '2', 77: '8'}, {'ifb4wan/queues/rx-0': '2', 'lan1/queues/rx-0': '1'}, 900000)
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Afinidade IRQ/RPS (Multicore)')], ['OK'])

        # Tudo em CPU1 + RPS zerado em todas as filas + SQM 900 Mbps em 2 nucleos => WARN
        self._cpu_topology(2, {76: '2', 77: '2'},
                           {'wan/queues/rx-0': '0', 'ifb4wan/queues/rx-0': '0', 'ifb4wan/queues/rx-1': '0', 'lan1/queues/rx-0': '00000000', 'eth0/queues/rx-0': '0'}, 900000)
        self._write('proc/irq/76/smp_affinity', '00000002\n')
        checks, _ = self._run_checks()
        irq = self._named(checks, 'Afinidade IRQ/RPS (Multicore)')
        self.assertEqual([c['status'] for c in irq], ['WARN'])
        self.assertIn('900 Mbps', irq[0]['message'])

        # Mesmo cenario com SQM de 100 Mbps => sem alarme (um nucleo basta)
        self.sb.uci_set('sqm.wan1.download=100000')
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'Afinidade IRQ/RPS (Multicore)')], ['OK'])

    def test_doctor_adv_netdev_budget_floor_and_bridger_router_mode(self):
        import gzip
        self.spy('zcat', 'exec gzip -dc "$@"')
        self._write('proc/sys/net/core/netdev_budget_usecs', '4000\n')
        # Sem /proc/config.gz o CONFIG_HZ e desconhecido => nenhum alarme
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)'), [])
        cfg = self.root / 'proc/config.gz'
        cfg.write_bytes(gzip.compress(b'CONFIG_HZ_1000=y\nCONFIG_HZ=1000\n'))
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)'), [], 'HZ=1000: piso 2000us')
        cfg.write_bytes(gzip.compress(b'CONFIG_HZ_100=y\nCONFIG_HZ=100\n'))
        checks, _ = self._run_checks()
        nb = self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)')
        self.assertEqual([c['status'] for c in nb], ['WARN'])
        self.assertIn('20000 us', nb[0]['message'])
        self._write('proc/sys/net/core/netdev_budget_usecs', '20000\n')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)'), [])

        self.spy('pgrep', 'case "$*" in *bridger*) echo 1418; exit 0 ;; *) exit 1 ;; esac')
        self._mode('router')
        checks, _ = self._run_checks()
        br = self._named(checks, 'Aceleração L2 (bridger)')
        self.assertEqual([c['status'] for c in br], ['OK'])
        self.assertIn('não acelera a WAN roteada', br[0]['message'])
        self._mode('ap')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Aceleração L2 (bridger)'), [])

    def test_doctor_adv_rrmd_liveness_only_when_installed_and_eligible(self):
        log = self.root / 'state/rrmd.log'
        self._write('etc/init.d/ark-rrmd', f'#!/bin/sh\n[ "$1" = enabled ] && exit 0\necho "rrmd:$1" >> "{log}"\n', 0o755)
        self._write('usr/lib/ark/ark-rrmd.uc', '#!/usr/bin/ucode\n', 0o755)
        self._write('proc/meminfo', 'MemTotal:         239000 kB\n')
        self.spy('ucode', 'exit 0')
        self.spy('pgrep', 'exit 1')
        checks, _ = self._run_checks()
        rr = self._named(checks, 'RRM Inteligente (ark-rrmd)')
        self.assertEqual([c['status'] for c in rr], ['WARN'])
        self.assertFalse(log.exists(), 'doctor-run nao reinicia servicos')
        checks, _ = self._run_checks('doctor-fix')
        self.assertEqual([c['status'] for c in self._named(checks, 'RRM Inteligente (ark-rrmd)')], ['FIXED'])
        self.assertIn('rrmd:restart', log.read_text(encoding='utf-8'))
        self.spy('pgrep', 'case "$*" in *ark-rrmd.uc*) echo 3199; exit 0 ;; *) exit 1 ;; esac')
        checks, _ = self._run_checks()
        self.assertEqual([c['status'] for c in self._named(checks, 'RRM Inteligente (ark-rrmd)')], ['OK'])
        # Ultra-Lite (< 192 MB) ou user_disabled => daemon nao sobe pelo init.d, logo sem alarme
        self.spy('pgrep', 'exit 1')
        self._write('proc/meminfo', 'MemTotal:         120000 kB\n')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'RRM Inteligente (ark-rrmd)'), [])

    def test_doctor_adv_usteer_solo_sentinel_on_segregated_ssids_and_same_radio_dup_is_not_unified(self):
        # Live 73.254 pos-remocao: CASA_ARK1 (2.4G) + CASA_ARK5g1 (5G) segregados, usteerd vivo, ssid_list sentinela
        self._wifi_cfg([
            ('default_radio0', 'radio0', 'CASA_ARK1', 'Chave-2g-1', ''),
            ('default_radio1', 'radio1', 'CASA_ARK5g1', 'Chave-Igual-1', ''),
        ])
        (Path(self.sb.etc_config) / 'usteer').write_text(
            "config usteer\n\toption local_mode '1'\n\tlist ssid_list '__ark_usteer_none__'\n", encoding='utf-8')
        self.spy('pgrep', 'case "$*" in *usteerd*) echo 6641; exit 0 ;; *) exit 1 ;; esac')
        checks, _ = self._run_checks()
        us = self._named(checks, 'Band Steering (usteer)')
        self.assertEqual([c['status'] for c in us], ['OK'])
        self.assertIn('modo Solo ativo com 0 SSIDs elegíveis', us[0]['message'])

        # VAP duplicada no MESMO radio com credenciais identicas: WARN dedicado e NAO conta como rede unificada
        self._wifi_cfg([
            ('default_radio0', 'radio0', 'CASA_ARK1', 'Chave-2g-1', ''),
            ('default_radio1', 'radio1', 'CASA_ARK5g1', 'Chave-Igual-1', ''),
            ('extra_gamer_r1', 'radio1', 'CASA_ARK5g1', 'Chave-Igual-1', ''),
        ])
        checks, _ = self._run_checks()
        dup = self._named(checks, 'VAP Wi-Fi Duplicada')
        self.assertEqual([c['status'] for c in dup], ['WARN'])
        self.assertIn('default_radio1 e extra_gamer_r1', dup[0]['message'])
        self.assertIn('modo Solo ativo com 0 SSIDs elegíveis', self._named(checks, 'Band Steering (usteer)')[0]['message'])
        self.assertEqual([c['status'] for c in self._named(checks, 'Coerencia Criptografica Wi-Fi')], ['OK'])

        # usteerd parado => mensagem historica de redes segregadas (zero regressao)
        self.spy('pgrep', 'exit 1')
        checks, _ = self._run_checks()
        self.assertIn('Redes Wi-Fi segregadas', self._named(checks, 'Band Steering (usteer)')[0]['message'])

    def test_doctor_adv_sqm_overhead_44_84_accepted_for_dhcp_behind_pppoe_modem(self):
        # 73.254: proto=dhcp, wan_media=auto atras de modem PPPoE TIM com overhead 44 / mpu 84 (decisao A/B #357)
        self._dhcp_wan_behind_pppoe_modem()
        self.sb.run_sh(
            "uci -q delete equipe_dashboard.wan_profiles.wan; uci commit equipe_dashboard; "
            "uci set sqm.wan1.interface='wan'; uci set sqm.wan1.overhead='44'; uci set sqm.wan1.mpu='84'; "
            "uci set sqm.wan1.tcMPU='84'; uci set sqm.wan1.linklayer='ethernet'; uci commit sqm"
        )
        checks, _ = self._run_checks()
        ov = self._named(checks, 'SQM Overhead wan')
        self.assertEqual([c['status'] for c in ov], ['OK'], ov)
        self._run_checks('doctor-fix')
        self.assertEqual(self.sb.uci_get('sqm.wan1.overhead'), '44')
        self.assertEqual(self.sb.uci_get('sqm.wan1.tcMPU'), '84')

    def test_doctor_adv_napi_budget_honors_ark_caps_hz_250(self):
        # ARK Kernel (CONFIG_HZ=250, sem /proc/config.gz): piso de 2 jiffies = 8000 us
        self._write('sys/kernel/ark_caps', 'ark_rev=7\nhz_250=1\n')
        self._write('proc/sys/net/core/netdev_budget_usecs', '8000\n')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)'), [])

        self._write('proc/sys/net/core/netdev_budget_usecs', '4000\n')
        checks, _ = self._run_checks()
        napi = self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)')
        self.assertEqual([c['status'] for c in napi], ['WARN'], napi)
        self.assertIn('8000 us com CONFIG_HZ=250', napi[0]['message'])

        (self.root / 'sys/kernel/ark_caps').unlink()
        self._write('usr/lib/ark-kernel/caps', 'hz_250=1\n')
        self._write('proc/sys/net/core/netdev_budget_usecs', '8000\n')
        checks, _ = self._run_checks()
        self.assertEqual(self._named(checks, 'Orçamento NAPI (netdev_budget_usecs)'), [])


if __name__ == '__main__':
    unittest.main(verbosity=2)
