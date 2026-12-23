#!/usr/bin/env python3
"""Behavioral regression tests; UCI, services and TC are isolated mocks."""
import json
import os
import re
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parent.parent


class SqmReliability(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sb.uci_set('sqm.wan2.enabled=0')
        self.sb.uci_set('mwan3.wan2.enabled=0')

    def tearDown(self):
        self.sb.cleanup()

    def sync(self):
        result = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; sync_sqm_flow_offload')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_user_disabled_offload_remains_disabled(self):
        self.sb.uci_set('equipe_perf.settings.flow_offload_user_disabled=1')
        self.sb.uci_set('firewall.@defaults[0].flow_offloading=0')
        self.sb.uci_set('firewall.@defaults[0].flow_offloading_hw=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'), '0')

    def test_no_snapshot_does_not_invent_previous_offload(self):
        self.sb.uci_set('firewall.@defaults[0].flow_offloading=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')

    def test_offload_roundtrip_is_persistent_and_idempotent(self):
        for sw, hw in [('0', '0'), ('1', '0'), ('1', '1')]:
            with self.subTest(sw=sw, hw=hw):
                self.sb.uci_set(f'firewall.@defaults[0].flow_offloading={sw}')
                self.sb.uci_set(f'firewall.@defaults[0].flow_offloading_hw={hw}')
                self.sb.uci_set('sqm.wan1.enabled=1')
                self.sync()
                self.sync()  # Separate shell process; snapshot must survive.
                self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')
                self.sb.uci_set('sqm.wan1.enabled=0')
                self.sync()
                self.sync()
                self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), sw)
                self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'), hw)

    def test_absent_options_restored_as_absent(self):
        self.sb.run_sh("uci -q delete 'firewall.@defaults[0].flow_offloading'; "
                       "uci -q delete 'firewall.@defaults[0].flow_offloading_hw'")
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertIsNone(self.sb.uci_get('firewall.@defaults[0].flow_offloading'))
        self.assertIsNone(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'))

    def test_user_disable_during_sqm_overrides_saved_enabled(self):
        self.sb.uci_set('firewall.@defaults[0].flow_offloading=1')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        self.sb.uci_set('equipe_perf.settings.flow_offload_user_disabled=1')
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')

    def test_multiwan_defers_restore_until_safe(self):
        self.sb.uci_set('firewall.@defaults[0].flow_offloading=1')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        self.sb.uci_set('mwan3.wan2.enabled=1')
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')
        self.sb.uci_set('mwan3.wan2.enabled=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '1')

    def test_ecm_stops_restore_independently(self):
        ecm = Path(self.sb.temp_dir) / 'sys/kernel/debug/ecm'
        ecm.mkdir(parents=True)
        for family, value in [('ipv4', '0'), ('ipv6', '1')]:
            (ecm / f'front_end_{family}_stop').write_text(value + '\n')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        self.assertEqual((ecm / 'front_end_ipv4_stop').read_text().strip(), '1')
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertEqual((ecm / 'front_end_ipv4_stop').read_text().strip(), '0')
        self.assertEqual((ecm / 'front_end_ipv6_stop').read_text().strip(), '1')

    def test_ecm_loaded_later_is_snapshotted_before_first_write(self):
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        ecm = Path(self.sb.temp_dir) / 'sys/kernel/debug/ecm'
        ecm.mkdir(parents=True)
        (ecm / 'front_end_ipv4_stop').write_text('0\n')
        self.sync()
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertEqual((ecm / 'front_end_ipv4_stop').read_text().strip(), '0')

    def test_legacy_snapshot_without_ecm_or_enabled_migrates_cleanly(self):
        self.sb.uci_set('sqm.ark_offload_snapshot=state')
        self.sb.uci_set('sqm.ark_offload_snapshot.saved_flow_offloading=1')
        self.sb.uci_set('sqm.ark_offload_snapshot.saved_flow_offloading_hw=1')
        self.sb.uci_set('sqm.ark_offload_snapshot.ready=1')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sync()
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.enabled'), '0')
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.saved_ecm_ipv4'), '__unset__')
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.saved_ecm_ipv6'), '__unset__')
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sync()
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '1')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'), '1')
        self.assertIsNone(self.sb.uci_get('sqm.ark_offload_snapshot'))

    def test_offload_snapshot_prevents_sqm_run_sh_out_of_range(self):
        self.sb.uci_set('sqm.ark_offload_snapshot=state')
        self.sb.uci_set('sqm.ark_offload_snapshot.saved_flow_offloading=1')
        self.sb.uci_set('sqm.ark_offload_snapshot.saved_flow_offloading_hw=1')
        self.sb.uci_set('sqm.ark_offload_snapshot.ready=1')
        r_sync = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_sync_memory_limits')
        self.assertEqual(r_sync.returncode, 0, r_sync.stderr)
        self.assertEqual(self.sb.uci_get('sqm.ark_offload_snapshot.enabled'), '0')
        r_chk = self.sb.run_sh('[ "$(uci -q get sqm.ark_offload_snapshot.enabled)" -eq 1 ] || true')
        self.assertEqual(r_chk.returncode, 0, r_chk.stderr)
        self.assertEqual(r_chk.stderr.strip(), '')

    def test_tune_preserves_sqm_device_even_before_qdisc_exists(self):
        tune = shlex.quote(str(REPO / 'root/etc/init.d/ark-hardware-tune'))
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.enabled=1')
        result = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; . {tune}; '
                               'tc() { return 0; }; ark_tune_preserve_root eth1')
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_tune_preserves_existing_hfsc_and_allows_unmanaged_fqcodel(self):
        tune = shlex.quote(str(REPO / 'root/etc/init.d/ark-hardware-tune'))
        for kind, expected in [('hfsc', 0), ('cake', 0), ('fq_codel', 1)]:
            result = self.sb.run_sh(f'. "$ARK_LIB_DIR/common.sh"; . {tune}; '
                f'tc() {{ echo "qdisc {kind} 1: root refcnt 2"; }}; '
                'ark_tune_preserve_root eth1')
            self.assertEqual(result.returncode, expected, result.stderr)

    def test_failed_engine_switch_reports_error_and_restores_engine(self):
        self.sb.uci_set('equipe_dashboard.settings.sqm_engine=cake')
        self.sb.uci_set('sqm.wan1.ark_engine=cake')
        self.sb.uci_set('sqm.wan1.script=layer_cake.qos')
        self.sb.uci_set('sqm.wan1.qdisc=cake')
        self.sb.uci_set('sqm.wan1.enabled=1')
        service = Path(self.sb.temp_dir) / 'etc/init.d/sqm'
        service.write_text('#!/bin/sh\nexit 1\n')
        result = self.sb.run_control('sqm-engine-select', 'hfsc_fq_codel')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotEqual(result.stdout.strip(), 'ok')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.settings.sqm_engine'), 'cake')
        self.assertEqual(self.sb.uci_get('sqm.wan1.script'), 'layer_cake.qos')

    def test_service_failure_reaches_other_sqm_mutators(self):
        service = Path(self.sb.temp_dir) / 'etc/init.d/sqm'
        service.write_text('#!/bin/sh\nexit 1\n')
        actions = [('sqm-toggle', '1'), ('sqm-toggle', '0'),
                   ('sqm-save-v2', 'wan=wan1|wan|eth1|1|500000|250000|ethernet|18'),
                   ('sqm-apply-upload-only', 'wan', '50000'),
                   ('sqm-waveform-aplus', '1')]
        for action in actions:
            with self.subTest(action=action):
                result = self.sb.run_control(*action)
                self.assertNotEqual(result.returncode, 0)
                self.assertNotEqual(result.stdout.strip(), 'ok')

    def verify_queues(self, qdisc, redirect, classes='', engine='cake'):
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.upload=10000')
        self.sb.uci_set('sqm.wan1.download=10000')
        self.sb.uci_set('sqm.wan1.script=' + ('ark_hfsc_fqcodel.qos' if engine == 'hfsc' else 'layer_cake.qos'))
        (Path(self.sb.sys_net) / 'ifb4eth1').mkdir(exist_ok=True)
        tc = ('tc() { case "$1" in '
              f'qdisc) printf "%s\\n" {shlex.quote(qdisc)} ;; '
              f'filter) printf "%s\\n" {shlex.quote(redirect)} ;; '
              f'class) printf "%s\\n" {shlex.quote(classes)} ;; '
              '*) return 1 ;; esac; }; ')
        return self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ' + tc + 'ark_sqm_verify_queues')

    def test_kernel_verifier_rejects_missing_root_or_redirect(self):
        redirect = 'action order 1: mirred (Egress Redirect to device ifb4eth1) stolen'
        self.assertNotEqual(self.verify_queues('', redirect).returncode, 0)
        self.assertNotEqual(self.verify_queues('qdisc cake 1: root refcnt 2', '').returncode, 0)
        self.assertEqual(self.verify_queues('qdisc cake 1: root refcnt 2', redirect).returncode, 0)

    def test_kernel_verifier_requires_complete_hfsc_tree(self):
        redirect = 'action order 1: mirred (Egress Redirect to device ifb4eth1) stolen'
        classes = '\n'.join(f'class hfsc 1:{i} parent 1:' for i in [1, 10, 20, 30])
        qdiscs = 'qdisc hfsc 1: root\n' + '\n'.join(
            f'qdisc fq_codel 1{i}: parent 1:{i}' for i in [10, 20, 30])
        self.assertEqual(self.verify_queues(qdiscs, redirect, classes, 'hfsc').returncode, 0)
        self.assertNotEqual(self.verify_queues('qdisc hfsc 1: root', redirect, classes, 'hfsc').returncode, 0)
        classes = classes.replace('class hfsc 1:30 parent 1:', '')
        self.assertNotEqual(self.verify_queues(qdiscs, redirect, classes, 'hfsc').returncode, 0)

    def test_failed_uci_commit_cannot_report_disabled_success(self):
        result = self.sb.run_sh('''
. "$ARK_LIB_DIR/modules/sqm.sh"
uci() { case "$*" in 'commit sqm') return 1 ;; *) command uci "$@" ;; esac; }
handle_sqm sqm-toggle 0
''')
        self.assertNotEqual(result.returncode, 0)
        self.assertNotEqual(result.stdout.strip(), 'ok')

    def test_feature_toggle_sqm_disables_orphan_wan2_queue(self):
        self.sb.run_sh("uci -q delete network.wan2 || true")
        self.sb.uci_set('network.wan.proto=pppoe')
        self.sb.uci_set('network.wan.device=eth1.100')
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=250000')
        self.sb.uci_set('sqm.wan2=queue')
        self.sb.uci_set('sqm.wan2.interface=wan2')
        self.sb.uci_set('sqm.wan2.enabled=1')
        self.sb.uci_set('equipe_dashboard.sqm=feature')
        self.sb.uci_set('equipe_dashboard.sqm.enabled=0')
        self.sb.uci_set('equipe_dashboard.sqm.user_disabled=1')
        res = self.sb.run_control('feature-toggle', 'sqm', '1')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '1')
        self.assertEqual(self.sb.uci_get('sqm.wan2.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '0')

    def test_sqm_toggle_disables_stale_wan2_and_syncs_feature_state(self):
        self.sb.run_sh("uci -q delete network.wan2 || true")
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=250000')
        self.sb.uci_set('sqm.wan2=queue')
        self.sb.uci_set('sqm.wan2.interface=wan2')
        self.sb.uci_set('sqm.wan2.enabled=1')
        self.sb.uci_set('equipe_dashboard.sqm=feature')
        self.sb.uci_set('equipe_dashboard.sqm.enabled=0')
        self.sb.uci_set('equipe_dashboard.sqm.user_disabled=1')
        r_on = self.sb.run_control('sqm-toggle', '1')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '1')
        self.assertEqual(self.sb.uci_get('sqm.wan2.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '0')
        r_off = self.sb.run_control('sqm-toggle', '0')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '1')

    def test_feature_toggle_sqm_parity_cache_invalidation_and_offload_restore(self):
        self.sb.run_sh("uci -q delete network.wan2 || true")
        self.sb.uci_set('firewall.@defaults[0].flow_offloading=1')
        self.sb.uci_set('firewall.@defaults[0].flow_offloading_hw=1')
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=250000')
        cache_file = Path(self.sb.temp_dir) / 'tmp' / 'ark-features.cache'
        cache_file.parent.mkdir(parents=True, exist_ok=True)
        cache_file.write_text('{"features":{"sqm":{"active":false}}}')

        # Ligar via feature-toggle sqm 1 deve executar exatamente o mesmo caminho do sqm-toggle 1
        r_ft_on = self.sb.run_control('feature-toggle', 'sqm', '1')
        self.assertEqual(r_ft_on.returncode, 0, r_ft_on.stderr)
        self.assertFalse(cache_file.exists(), 'feature-toggle sqm 1 deve invalidar /tmp/ark-features.cache')
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '0')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '0')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'), '0')

        # Simula cache preenchido e desligamento via feature-toggle sqm 0
        cache_file.write_text('{"features":{"sqm":{"active":true}}}')
        mq_state = Path(self.sb.temp_dir) / 'tmp' / 'ark_sqm_cake_mq.state'
        mq_state.write_text('eth1\n')
        r_ft_off = self.sb.run_control('feature-toggle', 'sqm', '0')
        self.assertEqual(r_ft_off.returncode, 0, r_ft_off.stderr)
        self.assertFalse(cache_file.exists(), 'feature-toggle sqm 0 deve invalidar /tmp/ark-features.cache')
        self.assertFalse(mq_state.exists(), 'feature-toggle sqm 0 deve limpar /tmp/ark_sqm_cake_mq.state via ark_promote_cake_mq')
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '0')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '1')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading'), '1')
        self.assertEqual(self.sb.uci_get('firewall.@defaults[0].flow_offloading_hw'), '1')

    def test_sqm_toggle_service_failure_rolls_back_uci_and_feature_state(self):
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sb.uci_set('equipe_dashboard.sqm=feature')
        self.sb.uci_set('equipe_dashboard.sqm.enabled=0')
        self.sb.uci_set('equipe_dashboard.sqm.user_disabled=1')
        service = Path(self.sb.temp_dir) / 'etc/init.d/sqm'
        service.write_text('#!/bin/sh\nexit 1\n')
        service.chmod(0o755)
        r_fail = self.sb.run_control('sqm-toggle', '1')
        self.assertNotEqual(r_fail.returncode, 0)
        self.assertEqual(self.sb.uci_get('sqm.wan1.enabled'), '0', 'Falha no init.d nao pode deixar sqm.wan1.enabled=1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.enabled'), '0', 'Falha no init.d nao pode deixar feature.enabled=1')
        self.assertEqual(self.sb.uci_get('equipe_dashboard.sqm.user_disabled'), '1')

    def test_waveform_aplus_single_restart_and_legacy_sqm_save_no_orphan_wan2(self):
        self.sb.run_sh("uci -q delete network.wan2 || true; uci -q delete sqm.wan2 || true")
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=250000')
        sqm_log = Path(self.sb.temp_dir) / 'sqm_calls.log'
        service = Path(self.sb.temp_dir) / 'etc/init.d/sqm'
        service.write_text(f'#!/bin/sh\nprintf "%s\\n" "$*" >> {shlex.quote(str(sqm_log))}\nexit 0\n')
        service.chmod(0o755)
        r_ap = self.sb.run_control('sqm-waveform-aplus', '1')
        self.assertEqual(r_ap.returncode, 0, r_ap.stderr)
        calls = sqm_log.read_text().strip().splitlines() if sqm_log.exists() else []
        self.assertEqual(calls, ['restart'])
        r_save = self.sb.run_control('sqm-save', 'wan1_enabled=1', 'wan1_download=500000', 'wan1_upload=250000')
        self.assertEqual(r_save.returncode, 0, r_save.stderr)
        self.assertIsNone(self.sb.uci_get('sqm.wan2'))

    def test_ingress_besteffort_skips_redundant_tin_filters_and_cleans_stale(self):
        root = Path(self.sb.temp_dir)
        for iface in ('pppoe-wan', 'ifb4pppoe-wan'):
            (root / f'sys/class/net/{iface}/queues/rx-0').mkdir(parents=True, exist_ok=True)
        for mod in ('act_pedit', 'act_csum', 'act_ctinfo'):
            (root / f'sys/module/{mod}').mkdir(parents=True, exist_ok=True)
        cpuinfo = root / 'proc/cpuinfo'
        cpuinfo.parent.mkdir(parents=True, exist_ok=True)
        cpuinfo.write_text(''.join(f'processor\t: {i}\n' for i in range(4)))

        tc_log = root / 'tc_calls.log'
        tc_qdisc_ifb = root / 'tc_qdisc_ifb.txt'
        tc_qdisc_wan = root / 'tc_qdisc_wan.txt'
        tc_filter_wan = root / 'tc_filter_wan.txt'
        tc_bin = Path(self.sb.bin_dir) / 'tc'
        tc_bin.write_text(
            '#!/bin/sh\n'
            'printf "%s\\n" "$*" >> "$TC_CALLS_LOG"\n'
            'case "$*" in\n'
            '  "qdisc show dev ifb4pppoe-wan"*) cat "$TC_QDISC_IFB" 2>/dev/null || true ;; \n'
            '  "qdisc show dev pppoe-wan"*) cat "$TC_QDISC_WAN" 2>/dev/null || true ;; \n'
            '  "filter show dev pppoe-wan parent ffff:"*) cat "$TC_FILTER_WAN" 2>/dev/null || true ;; \n'
            'esac\n'
            'exit 0\n'
        )
        tc_bin.chmod(0o755)

        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=500000')

        # Caso 1: CAKE besteffort wash (>330M ARM64) com filtros pref 1..9 antigos e sem mirred ainda ->
        # deve limpar pref 1..9, instalar mirred pref 10, e pular skbedit/pedit/csum/ctinfo.
        tc_qdisc_ifb.write_text('qdisc cake 8001: root refcnt 5 bandwidth 500Mbit besteffort flows nonat wash\n')
        tc_qdisc_wan.write_text('qdisc ingress ffff: parent ffff:fff1 ----------------\n')
        tc_filter_wan.write_text(
            'filter parent ffff: protocol ip pref 1 u32\n'
            '  action order 1: pedit action offset 0\n'
            'filter parent ffff: protocol all pref 4 u32\n'
            '  action order 1: ctinfo dscp 0xfc000000 0x01000000\n'
        )
        tc_log.write_text('')
        env_prefix = (
            f'ARK_SQM_TEST_TC=1 ARK_TEST_ARCH=aarch64 '
            f'TC_CALLS_LOG={shlex.quote(str(tc_log))} '
            f'TC_QDISC_IFB={shlex.quote(str(tc_qdisc_ifb))} '
            f'TC_QDISC_WAN={shlex.quote(str(tc_qdisc_wan))} '
            f'TC_FILTER_WAN={shlex.quote(str(tc_filter_wan))}; '
            'export ARK_SQM_TEST_TC ARK_TEST_ARCH TC_CALLS_LOG TC_QDISC_IFB TC_QDISC_WAN TC_FILTER_WAN; '
        )
        r1 = self.sb.run_sh(env_prefix + '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters pppoe-wan')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        calls1 = tc_log.read_text()
        self.assertNotIn('skbedit', calls1)
        self.assertNotIn('pedit', calls1)
        self.assertNotIn('ctinfo', calls1)
        self.assertIn('filter del dev pppoe-wan parent ffff: pref 1', calls1)
        self.assertIn('mirred egress redirect dev ifb4pppoe-wan', calls1)

        # Caso 2: besteffort explicito em iqdisc_opts abaixo de 330M -> tambem pula filtros sem wash no dump via UCI
        self.sb.uci_set('sqm.wan1.download=150000')
        self.sb.uci_set('sqm.wan1.iqdisc_opts=besteffort dual-dsthost')
        tc_qdisc_ifb.write_text('qdisc cake 8001: root refcnt 5 bandwidth 150Mbit besteffort dual-dsthost nowash\n')
        tc_filter_wan.write_text('filter parent ffff: protocol all pref 10 u32 (Egress Redirect to device ifb4pppoe-wan)\n')
        tc_log.write_text('')
        r2 = self.sb.run_sh(env_prefix + '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters pppoe-wan')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        calls2 = tc_log.read_text()
        self.assertNotIn('filter add', calls2)

        # Caso 3: modo diffserv4 (cake_ingress_mode=full) deve instalar filtros ctinfo/skbedit normalmente
        self.sb.uci_set('sqm.wan1.download=800000')
        self.sb.uci_set('sqm.wan1.iqdisc_opts=diffserv4 dual-dsthost')
        self.sb.uci_set('sqm.wan1.cake_ingress_mode=full')
        tc_qdisc_ifb.write_text('qdisc cake 8001: root refcnt 5 bandwidth 800Mbit diffserv4 dual-dsthost nat nowash\n')
        tc_filter_wan.write_text('')
        tc_log.write_text('')
        r3 = self.sb.run_sh(env_prefix + '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters pppoe-wan')
        self.assertEqual(r3.returncode, 0, r3.stderr)
        calls3 = tc_log.read_text()
        self.assertIn('ctinfo', calls3)
        self.assertIn('skbedit priority 8001:2', calls3)
        self.assertIn('mirred egress redirect dev ifb4pppoe-wan', calls3)


class HfscInstallation(unittest.TestCase):
    def run_tree(self, fail_pattern='', entry='tree', strict=False, memory_kb=None,
                 linklayer='none', uplink=10000, downlink=10000, stab_out='', ecn='noecn'):
        with tempfile.TemporaryDirectory(prefix='ark_hfsc_test_') as directory:
            root = Path(directory)
            (root / 'defaults.sh').write_text('')
            tc = root / 'tc'
            tc.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$TC_TEST_LOG"\n'
                          'if [ -n "$TC_TEST_FAIL" ]; then\n'
                          'case "$*" in *"$TC_TEST_FAIL"*) exit 1 ;; esac\nfi\nexit 0\n')
            tc.chmod(0o755)
            env = {**os.environ, 'SQM_LIB_DIR': directory, 'TC': str(tc),
                   'ARK_LIB_DIR': str(REPO / 'root/usr/lib/ark'),
                   'TC_TEST_LOG': str(root / 'tc.log'), 'TC_TEST_FAIL': fail_pattern}
            if memory_kb is not None:
                (root / 'proc').mkdir()
                (root / 'proc/meminfo').write_text(f'MemTotal: {memory_kb} kB\n')
                env['ARK_ROOT'] = str(root)
            source = shlex.quote(str(REPO / 'root/usr/lib/sqm/ark_hfsc_fqcodel.qos'))
            command = {'tree': f'ark_hfsc_build_tree pppoe-wan {uplink} {ecn} egress',
                       'egress': 'egress', 'ingress': 'ingress'}[entry]
            script = ('set -e\n' if strict else '') + f'. {source}\n' + f'''
IP=true
IFACE=pppoe-wan
DEV=ifb4pppoe-wan
UPLINK={uplink}
DOWNLINK={downlink}
LINKLAYER={linklayer}
uci() {{ return 1; }}
logger() {{ return 0; }}
sqm_debug() {{ return 0; }}
get_ecn() {{ echo {ecn}; }}
get_stab_string() {{ {("echo " + shlex.quote(stab_out)) if stab_out else "return 0"}; }}
''' + command
            result = subprocess.run(['sh', '-c', script], env=env, capture_output=True, text=True)
            return result, (root / 'tc.log').read_text()

    def test_required_root_class_leaf_and_redirect_failures_propagate(self):
        for pattern, entry in [('root handle', 'tree'), ('classid 1:1 ', 'tree'),
                               ('classid 1:10 ', 'tree'), ('handle 110:', 'tree'),
                               ('handle 120:', 'tree'), ('handle 130:', 'tree'),
                               ('filter add dev pppoe-wan parent 1:', 'tree'),
                               ('root handle', 'egress'), ('root handle', 'ingress'),
                               ('mirred', 'ingress')]:
            with self.subTest(pattern=pattern, entry=entry):
                result, _ = self.run_tree(pattern, entry)
                self.assertNotEqual(result.returncode, 0, 'Failure incorrectly reported as success')

    def test_none_linklayer_is_respected(self):
        result, commands = self.run_tree()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn('stab ', commands)

    def test_optional_leaf_options_can_fall_back(self):
        result, commands = self.run_tree('ce_threshold_selector')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('handle 120:', commands)

    def test_hfsc_leaves_share_direction_budget(self):
        for kb, cap in [(131072, 4), (250000, 16), (1010036, 64)]:
            with self.subTest(kb=kb):
                result, commands = self.run_tree(memory_kb=kb)
                self.assertEqual(result.returncode, 0, result.stderr)
                limits = [int(x) for x in re.findall(r'memory_limit (\d+)', commands)]
                self.assertEqual(len(limits), 3)
                self.assertEqual(sum(limits), cap * 1024 * 1024)

    def test_memory_limit_failure_cannot_fall_back_unbounded(self):
        result, _ = self.run_tree('memory_limit')
        self.assertNotEqual(result.returncode, 0)

    def test_absent_old_root_is_not_fatal_under_errexit(self):
        result, _ = self.run_tree('qdisc del', strict=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_pppoe_gso_wire_equiv_rate_noecn_target_3ms_and_ipv6_filters(self):
        result, commands = self.run_tree(
            entry='egress',
            linklayer='ethernet',
            uplink=560000,
            stab_out='stab mtu 2047 tsize 512 mpu 64 overhead 34 linklayer ethernet',
            ecn='noecn',
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('stab mtu 2047 tsize 512 mpu 84 overhead 44 linklayer ethernet hfsc default 20', commands)
        self.assertIn('classid 1:1 hfsc sc rate 526400kbit ul rate 526400kbit', commands)
        leaf120 = [ln for ln in commands.splitlines() if 'handle 120:' in ln]
        self.assertEqual(len(leaf120), 1)
        self.assertIn('target 3ms interval 60ms noecn', leaf120[0])
        self.assertNotIn(' ecn ', leaf120[0])
        self.assertIn('match u16 0x0035 0xffff at 40 flowid 1:10', commands)
        self.assertIn('match u16 0x007b 0xffff at 42 flowid 1:10', commands)

    def test_ingress_wire_equiv_rate_and_ecn_enabled(self):
        result, commands = self.run_tree(
            entry='ingress',
            linklayer='ethernet',
            downlink=990000,
            ecn='noecn',
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('classid 1:1 hfsc sc rate 930600kbit ul rate 930600kbit', commands)
        leaf120 = [ln for ln in commands.splitlines() if 'handle 120:' in ln]
        self.assertEqual(len(leaf120), 1)
        self.assertIn('target 5ms interval 100ms ecn', leaf120[0])

    def test_linklayer_none_keeps_unscaled_10000_without_stab(self):
        result, commands = self.run_tree(linklayer='none', uplink=10000)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('classid 1:1 hfsc sc rate 10000kbit ul rate 10000kbit', commands)
        self.assertNotIn('stab ', commands)


class AutorateGuards(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan2.enabled=0')
        self.sb.uci_set('equipe_dashboard.settings.sqm_autorate=1')
        self.state = Path(self.sb.temp_dir) / 'tmp/ark_autorate_wan1.state'

    def tearDown(self):
        self.sb.cleanup()

    def step(self, args=''):
        return self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_autorate_step ' + args)

    def test_disabled_step_preserves_existing_state(self):
        self.sb.uci_set('equipe_dashboard.settings.sqm_autorate=0')
        self.state.write_text('sentinel')
        self.assertNotEqual(self.step('load_pct=85 delay_ms=25').returncode, 0)
        self.assertEqual(self.state.read_text(), 'sentinel')

    def test_requires_both_samples(self):
        for args in ['', 'load_pct=85', 'delay_ms=25']:
            with self.subTest(args=args):
                self.assertNotEqual(self.step(args).returncode, 0)
                self.assertFalse(self.state.exists())

    def test_rejects_invalid_and_unbounded_samples(self):
        for sample in ['-1', '1.5', 'nan', '08', '10000000', '1;echo']:
            for key in ['load_pct', 'delay_ms']:
                args = {'load_pct': '85', 'delay_ms': '25', key: sample}
                with self.subTest(key=key, sample=sample):
                    self.assertNotEqual(self.step(' '.join(shlex.quote(k+'='+v) for k, v in args.items())).returncode, 0)
        self.assertNotEqual(self.step('load_pct=101 delay_ms=25').returncode, 0)
        self.assertNotEqual(self.step('load_pct=85 delay_ms=60001').returncode, 0)
        self.assertFalse(self.state.exists())

    def test_explicit_valid_sample_still_reduces_rates(self):
        self.sb.uci_set('sqm.wan1.download=100000')
        self.sb.uci_set('sqm.wan1.upload=50000')
        r = self.step('load_pct=85 delay_ms=25')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('cur_dl=88000', self.state.read_text())
        self.assertIn('cur_ul=44000', self.state.read_text())

    def test_disable_restores_before_deleting_state(self):
        self.state.write_text('cur_dl=88000')
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; '
                           'ark_sqm_restart_checked() { test -f "$ARK_ROOT/tmp/ark_autorate_wan1.state"; }; '
                           'ark_promote_cake_mq() { test -f "$ARK_ROOT/tmp/ark_autorate_wan1.state"; }; '
                           'ark_sqm_autorate_toggle 0')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(self.state.exists())
        self.assertEqual(self.sb.uci_get('equipe_dashboard.settings.sqm_autorate'), '0')

    def test_failed_restore_keeps_state_for_retry(self):
        self.state.write_text('cur_dl=88000')
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; '
                           'ark_sqm_restart_checked() { return 1; }; ark_sqm_autorate_toggle 0')
        self.assertNotEqual(r.returncode, 0)
        self.assertTrue(self.state.exists())
        self.assertEqual(self.sb.uci_get('equipe_dashboard.settings.sqm_autorate'), '0')

    def test_disable_without_runtime_state_does_not_restart(self):
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; '
                           'ark_sqm_restart_checked() { return 1; }; ark_sqm_autorate_toggle 0')
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_qos_gaming_dns_bypass_doh(self):
        """Valida L2-P0-207: ark_sync_sqm_gaming_dns preserva DoH sem opt-in e usa snapshot reversivel com opt-in"""
        self.sb.uci_set('equipe_perf.settings=performance')
        self.sb.uci_set('equipe_perf.settings.dns_doh_enabled=1')
        self.sb.uci_set('dhcp.@dnsmasq[0].server=127.0.0.1#5053')
        # Sem opt-in explicito, Dual-DoH e DNS do usuario devem ser preservados intactos
        r_no_opt = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns')
        self.assertEqual(r_no_opt.returncode, 0, r_no_opt.stderr)
        self.assertEqual(self.sb.uci_get('equipe_perf.settings.dns_doh_enabled'), '1')
        self.assertIn('127.0.0.1#5053', self.sb.uci_get('dhcp.@dnsmasq[0].server') or '')

        # Com opt-in explicito + gaming_ports ativo -> aplica Anycast direto com snapshot saved_* e allservers='0'
        self.sb.uci_set('equipe_perf.settings.sqm_gaming_dns_bypass=1')
        self.sb.uci_set('equipe_dashboard.settings=dashboard')
        self.sb.uci_set('equipe_dashboard.settings.sqm_gaming_ports=1')
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sb.uci_get('equipe_perf.settings.dns_doh_enabled'), '0')
        servers = self.sb.uci_get('dhcp.@dnsmasq[0].server')
        self.assertNotIn('127.0.0.1#5053', servers)
        self.assertIn('1.1.1.1', servers)
        self.assertIn('2001:4860:4860::8888', servers)
        self.assertEqual(len(servers.split()), 2)
        self.assertEqual(self.sb.uci_get('dhcp.@dnsmasq[0].noresolv'), '1')
        self.assertEqual(self.sb.uci_get('dhcp.@dnsmasq[0].allservers'), '0')
        self.assertEqual(self.sb.uci_get('equipe_perf.sqm_dns_snapshot.saved_doh_enabled'), '1')
        self.assertEqual(self.sb.uci_get('equipe_perf.sqm_dns_snapshot.saved_dns_servers'), '127.0.0.1#5053')

        # Restauracao reverte exatamente ao snapshot salvo
        r_rest = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sync_sqm_gaming_dns restore')
        self.assertEqual(r_rest.returncode, 0, r_rest.stderr)
        self.assertEqual(self.sb.uci_get('equipe_perf.settings.dns_doh_enabled'), '1')
        self.assertEqual(self.sb.uci_get('dhcp.@dnsmasq[0].server'), '127.0.0.1#5053')

    def test_ark_sync_doh_proxy_disable_cleans_sections(self):
        """Valida que ark_sync_doh_proxy disable remove seções e instâncias de proxy do UCI"""
        self.sb.uci_set('https-dns-proxy.ark_doh1=https-dns-proxy')
        self.sb.uci_set('https-dns-proxy.ark_doh1.listen_port=5053')
        self.sb.uci_set('https-dns-proxy.ark_doh2=https-dns-proxy')
        self.sb.uci_set('https-dns-proxy.ark_doh2.listen_port=5054')
        self.sb.uci_set('dhcp.@dnsmasq[0].server=127.0.0.1#5053')
        r = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_sync_doh_proxy "disable" || true')
        doh1 = self.sb.uci_get('https-dns-proxy.ark_doh1.listen_port')
        self.assertIn(doh1, ('', None))
        servers = self.sb.uci_get('dhcp.@dnsmasq[0].server')
        self.assertNotIn('127.0.0.1#5053', servers or '')


class PppoeSqmLoteARegressions(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.sb.uci_set('network.wan=interface')
        self.sb.uci_set('network.wan.proto=pppoe')
        self.sb.uci_set('network.wan.device=eth1.10')
        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.script=layer_cake.qos')
        self.sb.uci_set('sqm.wan1.qdisc=cake')
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=50000')
        self.sb.uci_set('sqm.wan2.enabled=0')

    def tearDown(self):
        self.sb.cleanup()

    def test_ack_filter_upgrades_from_no_ack_filter_on_asymmetric_link(self):
        self.sb.uci_set('sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost no-ack-filter wash memlimit 8192K')
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ensure_sqm_section wan1 pppoe-wan')
        self.assertEqual(r.returncode, 0, r.stderr)
        eq = self.sb.uci_get('sqm.wan1.eqdisc_opts') or ''
        tokens = eq.split()
        self.assertIn('ack-filter', tokens)
        self.assertNotIn('no-ack-filter', tokens)

    def test_sqm_save_v2_manual_upgrades_no_ack_filter_to_ack_filter(self):
        self.sb.uci_set('sqm.wan1.upload=50000')
        self.sb.uci_set('sqm.wan1.download=500000')
        r = self.sb.run_control(
            'sqm-save-v2',
            'waveform_aplus=0',
            'sqm_engine=cake',
            'wan=wan1|wan|pppoe-wan|1|500000|50000|ethernet|44|diffserv4 nat dual-srchost no-ack-filter wash memlimit 8192K|diffserv4 nat dual-dsthost wash ingress rtt 100ms memlimit 8192K',
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        eq = self.sb.uci_get('sqm.wan1.eqdisc_opts') or ''
        tokens = eq.split()
        self.assertIn('ack-filter', tokens)
        self.assertNotIn('no-ack-filter', tokens)

    def test_verify_queues_skips_missing_pppoe_dev_but_validates_present_pppoe_dev(self):
        import shutil
        pppoe_dir = Path(self.sb.sys_net) / 'pppoe-wan'
        if pppoe_dir.exists():
            shutil.rmtree(pppoe_dir)
        # pppoe-wan ausente em sysfs (desconectado/rediscando): nao deve abortar com rollback
        r_absent = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_verify_queues')
        self.assertEqual(r_absent.returncode, 0, r_absent.stderr)

        # pppoe-wan presente em sysfs sem qdisc root: deve falhar a verificacao
        pppoe_dir.mkdir(parents=True, exist_ok=True)
        r_present = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; tc() { return 0; }; ark_sqm_verify_queues')
        self.assertNotEqual(r_present.returncode, 0)

    def test_split_ip_link_caps_on_pppoe_and_ifb_without_combined_gro_gso(self):
        bin_dir = Path(self.sb.temp_dir) / 'bin'
        bin_dir.mkdir(parents=True, exist_ok=True)
        ip_mock = bin_dir / 'ip'
        ip_mock.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$ARK_ROOT/ip_calls.log"\n'
                           'case "$*" in *ipv4_max_size*) exit 1 ;; esac\nexit 0\n')
        ip_mock.chmod(0o755)
        r = self.sb.run_sh('''
PATH="$ARK_ROOT/bin:$PATH"
export PATH
. "$ARK_LIB_DIR/modules/sqm.sh"
ark_sqm_apply_link_caps pppoe-wan 8192 8192 128
ark_sqm_apply_link_caps ifb4pppoe-wan 8192 8192 1000
# Exerce fallback local sem hw-tune.sh
unset -f ark_hw_apply_gso_gro_caps 2>/dev/null || true
ARK_LIB_DIR="$ARK_ROOT/no_hw" ark_sqm_apply_link_caps pppoe-wan 8192 8192 128
''')
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = (Path(self.sb.temp_dir) / 'ip_calls.log').read_text().splitlines()
        pppoe_lines = [ln for ln in lines if 'dev pppoe-wan ' in ln]
        ifb_lines = [ln for ln in lines if 'dev ifb4pppoe-wan ' in ln]
        expected_pppoe = [
            'link set dev pppoe-wan txqueuelen 128',
            'link set dev pppoe-wan gso_max_size 8192',
            'link set dev pppoe-wan gso_ipv4_max_size 8192',
        ]
        self.assertEqual(pppoe_lines, expected_pppoe + expected_pppoe)
        self.assertEqual(ifb_lines, [
            'link set dev ifb4pppoe-wan txqueuelen 1000',
            'link set dev ifb4pppoe-wan gso_max_size 8192',
            'link set dev ifb4pppoe-wan gso_ipv4_max_size 8192',
            'link set dev ifb4pppoe-wan gro_max_size 8192',
            'link set dev ifb4pppoe-wan gro_ipv4_max_size 8192',
        ])

    def test_hfsc_split_ip_link_caps_uses_independent_calls(self):
        with tempfile.TemporaryDirectory(prefix='ark_hfsc_ip_test_') as directory:
            root = Path(directory)
            (root / 'defaults.sh').write_text('')
            tc = root / 'tc'
            tc.write_text('#!/bin/sh\nexit 0\n')
            tc.chmod(0o755)
            ip_mock = root / 'ip_mock'
            ip_mock.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$IP_TEST_LOG"\n'
                               'case "$*" in *ipv4_max_size*) exit 1 ;; esac\nexit 0\n')
            ip_mock.chmod(0o755)
            env = {**os.environ, 'SQM_LIB_DIR': directory, 'TC': str(tc),
                   'ARK_LIB_DIR': str(REPO / 'root/usr/lib/ark'),
                   'IP_TEST_LOG': str(root / 'ip.log')}
            source = shlex.quote(str(REPO / 'root/usr/lib/sqm/ark_hfsc_fqcodel.qos'))
            script = f'''set -e
. {source}
IP={shlex.quote(str(ip_mock))}
IFACE=pppoe-wan
DEV=ifb4pppoe-wan
UPLINK=50000
DOWNLINK=500000
LINKLAYER=none
uci() {{ return 1; }}
logger() {{ return 0; }}
sqm_debug() {{ return 0; }}
get_ecn() {{ echo noecn; }}
get_stab_string() {{ return 0; }}
egress
ingress
'''
            res = subprocess.run(['sh', '-c', script], env=env, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            lines = (root / 'ip.log').read_text().splitlines()
            self.assertIn('link set dev pppoe-wan txqueuelen 128', lines)
            self.assertIn('link set dev pppoe-wan gso_max_size 8192', lines)
            self.assertFalse(any('gro_max_size' in ln and 'dev pppoe-wan ' in ln for ln in lines))
            self.assertIn('link set dev ifb4pppoe-wan txqueuelen 1000', lines)
            self.assertIn('link set dev ifb4pppoe-wan gro_max_size 8192', lines)

    def test_promote_cake_mq_linklayer_none_omits_ethernet_overhead_and_mpu(self):
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.linklayer=none')
        self.sb.run_sh('uci -q delete sqm.wan1.overhead; uci -q delete sqm.wan1.tcMPU; uci -q delete sqm.wan1.mpu')
        self.sb.uci_set('sqm.wan1.eqdisc_opts=diffserv4 nat dual-srchost')
        self.sb.uci_set('sqm.wan1.iqdisc_opts=diffserv4 nat dual-dsthost')
        # Isola apenas o caminho de state_file em temp_dir do sandbox (sem tocar /tmp do host - L7-P0-32)
        isolated_state = Path(self.sb.temp_dir) / 'tmp' / 'ark_sqm_cake_mq.state'
        isolated_state.parent.mkdir(parents=True, exist_ok=True)
        isolated_sqm = Path(self.sb.temp_dir) / 'sqm_isolated.sh'
        sqm_src = (REPO / 'root' / 'usr' / 'lib' / 'ark' / 'modules' / 'sqm.sh').read_text(encoding='utf-8')
        isolated_sqm.write_text(
            sqm_src.replace('${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state', str(isolated_state)),
            encoding='utf-8',
        )
        r = self.sb.run_sh(f'''
. {shlex.quote(str(isolated_sqm))}
LOG="$ARK_ROOT/tc_mq.log"
ARK_ROOT=''
ark_has_cake_mq() {{ return 0; }}
ark_qos_egress_mq_eligible() {{ return 0; }}
ark_sqm_ifb_cake_mq_min_kbps() {{ echo 0; }}
ark_apply_ingress_voice_tin_filters() {{ return 0; }}
ark_sync_gaming_ports_and_bql() {{ return 0; }}
ark_sync_packet_steering() {{ return 0; }}
ark_sync_sqm_gaming_dns() {{ return 0; }}
ark_hw_apply_rps_all() {{ return 0; }}
ethtool() {{ return 0; }}
ip() {{ return 0; }}
tc() {{ printf '%s\\n' "$*" >> "$LOG"; return 0; }}
ark_promote_cake_mq
''')
        self.assertEqual(r.returncode, 0, r.stderr)
        tc_log = (Path(self.sb.temp_dir) / 'tc_mq.log').read_text()
        self.assertIn('root cake_mq bandwidth 50000kbit raw diffserv4 nat dual-srchost', tc_log)
        self.assertNotIn('overhead', tc_log)
        self.assertNotIn('mpu', tc_log)

    def test_bql_limit_min_16384_and_pause_frames_off_when_gaming_ports_zero(self):
        bql_dir = Path(self.sb.sys_net) / 'eth1' / 'queues' / 'tx-0' / 'byte_queue_limits'
        bql_dir.mkdir(parents=True, exist_ok=True)
        (bql_dir / 'limit_min').write_text('0\n')
        (bql_dir / 'limit_max').write_text('0\n')
        self.sb.uci_set('equipe_dashboard.settings=dashboard')
        self.sb.uci_set('equipe_dashboard.settings.sqm_gaming_ports=1')
        self.sb.uci_set('sqm.wan1.gaming_ports=1')
        r1 = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { printf '%s\\n' "$*" >> "$ARK_ROOT/ethtool.log"; return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual((bql_dir / 'limit_min').read_text().strip(), '16384')
        et1 = (Path(self.sb.temp_dir) / 'ethtool.log').read_text()
        self.assertIn('-A eth1 autoneg off rx off tx off', et1)

        # Com gaming_ports=0 e sqm_on=1, Pause frames continuam desligados na WAN fisica
        (Path(self.sb.temp_dir) / 'ethtool.log').unlink()
        self.sb.uci_set('equipe_dashboard.settings.sqm_gaming_ports=0')
        self.sb.uci_set('sqm.wan1.gaming_ports=0')
        r2 = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { printf '%s\\n' "$*" >> "$ARK_ROOT/ethtool.log"; return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        et2 = (Path(self.sb.temp_dir) / 'ethtool.log').read_text()
        self.assertIn('-A eth1 autoneg off rx off tx off', et2)
        self.assertEqual((bql_dir / 'limit_min').read_text().strip(), '0')

    def test_ark_dev_supports_mtu_restores_orig_mtu_and_rfc9096_helpers(self):
        eth1_dir = Path(self.sb.sys_net) / 'eth1'
        eth1_dir.mkdir(parents=True, exist_ok=True)
        (eth1_dir / 'mtu').write_text('1500\n')
        r = self.sb.run_sh('''
ARK_TEST_DEV_MTU=1
export ARK_TEST_DEV_MTU
. "$ARK_LIB_DIR/common.sh"
ip() {
    printf '%s\\n' "$*" >> "$ARK_ROOT/mtu_ip.log"
    case "$*" in
        "-d link show eth1") printf '2: eth1: <UP> mtu 1500 maxmtu 2022\\n' ;;
        "link set eth1 mtu 1508") printf '1508\\n' > "$ARK_ROOT/sys/class/net/eth1/mtu" ;;
        "link set eth1 mtu 1500") printf '1500\\n' > "$ARK_ROOT/sys/class/net/eth1/mtu" ;;
    esac
    return 0
}
ark_dev_supports_mtu eth1.10 1508
''')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual((eth1_dir / 'mtu').read_text().strip(), '1500')
        ip_log = (Path(self.sb.temp_dir) / 'mtu_ip.log').read_text().splitlines()
        self.assertIn('link set eth1 mtu 1508', ip_log)
        self.assertIn('link set eth1 mtu 1500', ip_log)

        # RFC 9096 + readonly action + swconfig Baby Jumbo audit
        r_cfg = self.sb.run_sh('''
. "$ARK_LIB_DIR/common.sh"
ark_is_readonly_action pppoe-xray
rc_ro=$?
uci -q set dhcp.lan.ra_prefer_old=0
ark_sync_rfc9096_odhcpd
ark_rfc9096_odhcpd_ok
printf 'ro=%s ok=%s piodir=%s piofolder=%s pref=%s valid=%s uselease=%s old=%s\\n' \
    "$rc_ro" "$?" \
    "$(uci -q get dhcp.odhcpd.piodir)" \
    "$(uci -q get dhcp.odhcpd.piofolder)" \
    "$(uci -q get dhcp.lan.max_preferred_lifetime)" \
    "$(uci -q get dhcp.lan.max_valid_lifetime)" \
    "$(uci -q get dhcp.lan.ra_useleasetime || echo __unset__)" \
    "$(uci -q get dhcp.lan.ra_prefer_old || echo __unset__)"
''')
        self.assertEqual(r_cfg.returncode, 0, r_cfg.stderr)
        self.assertIn('ro=0 ok=0 piodir=/tmp/odhcpd-piodir piofolder=/tmp/odhcpd-piodir pref=45m valid=90m uselease=__unset__ old=__unset__', r_cfg.stdout)

    def test_band_aware_wifi_aql_under_sqm_and_restore(self):
        dbg = Path(self.sb.temp_dir) / 'sys' / 'kernel' / 'debug' / 'ieee80211'
        for phy in ('phy0', 'phy1'):
            pdir = dbg / phy
            pdir.mkdir(parents=True, exist_ok=True)
            for fname in ('aqm', 'aql_threshold', 'aql_txq_limit'):
                (pdir / fname).write_text('')
        self.sb.uci_set('wireless.radio0=wifi-device')
        self.sb.uci_set('wireless.radio0.band=2g')
        self.sb.uci_set('wireless.radio1=wifi-device')
        self.sb.uci_set('wireless.radio1.band=5g')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.upload=470000')
        self.sb.uci_set('sqm.wan1.gaming_ports=1')

        r1 = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual((dbg / 'phy0' / 'aql_threshold').read_text().strip(), '6000')
        self.assertEqual((dbg / 'phy0' / 'aql_txq_limit').read_text().strip(), '3 1500 3000')
        self.assertEqual((dbg / 'phy1' / 'aql_threshold').read_text().strip(), '3000')
        self.assertEqual((dbg / 'phy1' / 'aql_txq_limit').read_text().strip(), '3 1000 2000')

        self.sb.uci_set('sqm.wan1.enabled=0')
        r2 = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual((dbg / 'phy0' / 'aql_threshold').read_text().strip(), '7200')
        self.assertEqual((dbg / 'phy1' / 'aql_threshold').read_text().strip(), '3000')

    def test_qdisc_opt_swap_deduplicates_simple_flags_preserving_kv_pairs(self):
        res = self.sb.run_sh('''
. "$ARK_LIB_DIR/modules/sqm.sh"
printf 'A:%s\n' "$(ark_qdisc_opt_swap 'besteffort flows wash split-gso rtt 20ms memlimit 64M flows flows' 'dual-dsthost' 'flows')"
printf 'B:%s\n' "$(ark_qdisc_opt_swap 'besteffort flows wash split-gso rtt 20ms memlimit 64M flows' 'flows' 'dual-dsthost')"
''')
        self.assertEqual(res.returncode, 0, res.stderr)
        lines = dict(line.split(':', 1) for line in res.stdout.strip().splitlines())
        self.assertEqual(lines['A'], 'besteffort flows wash split-gso rtt 20ms memlimit 64M')
        self.assertEqual(lines['B'], 'besteffort dual-dsthost wash split-gso rtt 20ms memlimit 64M')

        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=700000')
        self.sb.uci_set('sqm.wan1.upload=640000')
        self.sb.uci_set('sqm.wan1.iqdisc_opts=besteffort flows wash split-gso rtt 20ms memlimit 64M flows flows')
        r_norm = self.sb.run_sh('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ensure_sqm_section wan1 pppoe-wan')
        self.assertEqual(r_norm.returncode, 0, r_norm.stderr)
        iq_out = self.sb.uci_get('sqm.wan1.iqdisc_opts')
        self.assertEqual(iq_out, 'besteffort flows wash no-split-gso rtt 100ms memlimit 4M nonat ingress')

    def test_wan_sqm_bidirectional_plan_sync_and_margin(self):
        # 1) wan-save com plano 800/800 auto -> SQM recebe 720/744, overhead 34 PPPoE e hybrid_ft ativo (>400M no W6x)
        proc_dir = Path(self.sb.temp_dir) / 'proc'
        proc_dir.mkdir(parents=True, exist_ok=True)
        (proc_dir / 'cpuinfo').write_text('processor\t: 0\nCPU part\t: 0xd03\nprocessor\t: 1\nprocessor\t: 2\nprocessor\t: 3\n')
        os.makedirs(os.path.join(self.sb.sys_net, 'eth1'), exist_ok=True)
        os.makedirs(os.path.join(self.sb.sys_net, 'lan1'), exist_ok=True)
        self.sb.uci_set('mwan3.wan2.enabled=0')
        self.sb.uci_set('equipe_perf.settings=perf')
        self.sb.uci_set('equipe_perf.settings.hybrid_flow_offload=auto')
        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')

        res = self.sb.run_control(
            'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=pppoe',
            'username=u1', 'password=p1', 'metric=10',
            'plan_dl=800000', 'plan_ul=800000', 'margin_mode=auto',
            env_extra={'ARK_TEST_ARCH': 'aarch64'},
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertEqual(self.sb.uci_get('network.wan.ark_plan_dl_kbps'), '800000')
        self.assertEqual(self.sb.uci_get('network.wan.ark_plan_ul_kbps'), '800000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '720000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '744000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.ark_margin_mode'), 'auto')
        self.assertEqual(self.sb.uci_get('sqm.wan1.overhead'), '44')
        self.assertTrue(os.path.isfile(os.path.join(self.sb.temp_dir, 'tmp', 'ark-hybrid-offload.nft')))

        # 2) Reduzindo plano para 300/300 -> SQM vai para 270/279 (<= 400M) e Auto-Gate desativa hybrid_ft
        res_low = self.sb.run_control(
            'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=pppoe',
            'username=u1', 'password=p1', 'metric=10',
            'plan_dl=300000', 'plan_ul=300000', 'margin_mode=auto',
            env_extra={'ARK_TEST_ARCH': 'aarch64'},
        )
        self.assertEqual(res_low.returncode, 0, res_low.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '270000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '279000')
        self.assertFalse(os.path.exists(os.path.join(self.sb.temp_dir, 'tmp', 'ark-hybrid-offload.nft')))

        # 3) SQM -> WAN via sqm-save-v2 em modo custom nao causa compound shrinkage
        r_sqm = self.sb.run_control(
            'sqm-save-v2',
            'waveform_aplus=1',
            'sqm_engine=cake',
            'cake_ingress_mode=auto',
            'gaming_ports=1',
            'packet_steering=1',
            'plan=wan1|600000|600000|custom',
            'wan=wan1|wan|pppoe-wan|1|500000|550000|ethernet|44|diffserv4|besteffort',
            'guest_download=0',
            'guest_upload=0'
        )
        self.assertEqual(r_sqm.returncode, 0, r_sqm.stderr)
        self.assertEqual(self.sb.uci_get('network.wan.ark_plan_dl_kbps'), '600000')
        self.assertEqual(self.sb.uci_get('network.wan.ark_plan_ul_kbps'), '600000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '500000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '550000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.ark_margin_mode'), 'custom')

        # 4) Heranca ao ligar SQM via sqm-toggle 1 quando taxas estavam 0
        self.sb.uci_set('sqm.wan1.enabled=0')
        self.sb.uci_set('sqm.wan1.download=0')
        self.sb.uci_set('sqm.wan1.upload=0')
        self.sb.uci_set('sqm.wan1.ark_margin_mode=exact')
        self.assertEqual(self.sb.run_control('sqm-toggle', '1').returncode, 0)
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '600000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '600000')

        # 5) Multi-WAN (wan2) e ausencia de /etc/config/sqm
        res_w2 = self.sb.run_control(
            'wan-save', 'iface=wan2', 'mode=wan', 'device=lan1', 'proto=dhcp', 'metric=20',
            'plan_dl=400000', 'plan_ul=200000', 'margin_mode=conservative'
        )
        self.assertEqual(res_w2.returncode, 0, res_w2.stderr)
        self.assertEqual(self.sb.uci_get('network.wan2.ark_plan_dl_kbps'), '400000')
        self.assertEqual(self.sb.uci_get('sqm.wan2.download'), '350000')
        self.assertEqual(self.sb.uci_get('sqm.wan2.upload'), '186000')

        # 5b) Margem simetrica por porcentagem (pct_0, pct_5, pct_8, pct_10, pct_15) em Download e Upload
        for pct, exp_kbps in [(10, '720000'), (5, '760000'), (15, '680000'), (8, '736000'), (0, '800000')]:
            r_pct = self.sb.run_control(
                'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=pppoe',
                'username=u1', 'password=p1', 'metric=10',
                'plan_dl=800000', 'plan_ul=800000', f'margin_mode=pct_{pct}'
            )
            self.assertEqual(r_pct.returncode, 0, r_pct.stderr)
            self.assertEqual(self.sb.uci_get('network.wan.ark_plan_dl_kbps'), '800000')
            self.assertEqual(self.sb.uci_get('network.wan.ark_plan_ul_kbps'), '800000')
            self.assertEqual(self.sb.uci_get('sqm.wan1.ark_margin_mode'), f'pct_{pct}')
            self.assertEqual(self.sb.uci_get('sqm.wan1.download'), exp_kbps)
            self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), exp_kbps)

        os.remove(os.path.join(self.sb.etc_config, 'sqm'))
        res_nosqm = self.sb.run_control(
            'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=dhcp', 'metric=10',
            'plan_dl=500000', 'plan_ul=500000', 'margin_mode=auto'
        )
        self.assertEqual(res_nosqm.returncode, 0, res_nosqm.stderr)
        self.assertEqual(self.sb.uci_get('network.wan.ark_plan_dl_kbps'), '500000')

    def test_asymmetric_margin_mode_pct_dl_ul(self):
        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')

        # 1) wan-save com margem assimetrica pct_<dl>_<ul>
        cases = [
            ('pct_10_15', '720000', '680000'),
            ('pct_0_15', '800000', '680000'),
            ('pct_15_0', '680000', '800000'),
            ('pct_50_5', '400000', '760000'),
            ('pct_10_10', '720000', '720000'),
        ]
        for mode, exp_dl, exp_ul in cases:
            res = self.sb.run_control(
                'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=pppoe',
                'username=u1', 'password=p1', 'metric=10',
                'plan_dl=800000', 'plan_ul=800000', f'margin_mode={mode}'
            )
            self.assertEqual(res.returncode, 0, f'{mode}: {res.stderr}')
            self.assertEqual(self.sb.uci_get('network.wan.ark_plan_dl_kbps'), '800000')
            self.assertEqual(self.sb.uci_get('network.wan.ark_plan_ul_kbps'), '800000')
            self.assertEqual(self.sb.uci_get('sqm.wan1.ark_margin_mode'), mode)
            self.assertEqual(self.sb.uci_get('sqm.wan1.download'), exp_dl)
            self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), exp_ul)

        # 2) sqm-save-v2 persiste pct_10_15 e sqm-toggle 1 herda calculo assimetrico do plano
        res_sqm = self.sb.run_control(
            'sqm-save-v2',
            'plan=wan1|800000|800000|pct_10_15',
            'wan=wan1|wan|pppoe-wan|1|720000|680000|ethernet|34|diffserv4 nat dual-srchost|besteffort nat dual-dsthost ingress',
            'guest_download=0',
            'guest_upload=0'
        )
        self.assertEqual(res_sqm.returncode, 0, res_sqm.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.ark_margin_mode'), 'pct_10_15')
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '720000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '680000')

        self.sb.uci_set('sqm.wan1.download=0')
        self.sb.uci_set('sqm.wan1.upload=0')
        res_tog = self.sb.run_control('sqm-toggle', '1')
        self.assertEqual(res_tog.returncode, 0, res_tog.stderr)
        self.assertEqual(self.sb.uci_get('sqm.wan1.download'), '720000')
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), '680000')

        # 3) Modos malformados, fora da faixa 0..50 ou com zero a esquerda (octal) devem falhar
        invalid_modes = [
            'pct_51_10', 'pct_10_51', 'pct_08_10', 'pct_10_09',
            'pct_10_', 'pct__10', 'pct_10_15_20', 'pct_abc_10', 'pct_-5_10'
        ]
        for bad in invalid_modes:
            r_wan = self.sb.run_control(
                'wan-save', 'iface=wan', 'mode=wan', 'device=eth1', 'proto=dhcp', 'metric=10',
                'plan_dl=800000', 'plan_ul=800000', f'margin_mode={bad}'
            )
            self.assertEqual(r_wan.returncode, 2, f'wan-save deveria rejeitar {bad}')
            r_sq = self.sb.run_control(
                'sqm-save-v2',
                f'plan=wan1|800000|800000|{bad}',
                'wan=wan1|wan|pppoe-wan|1|720000|680000|ethernet|34|diffserv4 nat|besteffort nat ingress',
                'guest_download=0',
                'guest_upload=0'
            )
            self.assertEqual(r_sq.returncode, 2, f'sqm-save-v2 deveria rejeitar {bad}')

    def test_autorate_blackout_shield_93s_and_confirm_ticks(self):
        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=700000')
        self.sb.uci_set('sqm.wan1.upload=700000')
        self.assertEqual(self.sb.run_control('sqm-autorate-toggle', '1').returncode, 0)

        # Apagao curto (loss_pct=100, blackout_sec=2 <= 3s) nunca corta -12%
        r_blk = json.loads(self.sb.run_control(
            'sqm-autorate-step', 'load_pct=40', 'delay_ms=100', 'loss_pct=100', 'blackout_sec=2'
        ).stdout)
        self.assertEqual(r_blk['action'], 'hold_blackout')
        self.assertEqual(r_blk['cur_dl_kbps'], 700000)
        self.assertEqual(r_blk['cur_ul_kbps'], 700000)

        # Histerese confirm_ticks=2 segura no 1o tick e reduz apenas no 2o tick consecutivo
        r_c1 = json.loads(self.sb.run_control(
            'sqm-autorate-step', 'load_pct=85', 'delay_ms=25', 'confirm_ticks=2'
        ).stdout)
        self.assertEqual(r_c1['action'], 'confirming_delay')
        self.assertEqual(r_c1['high_streak'], 1)
        self.assertEqual(r_c1['cur_dl_kbps'], 700000)

        r_c2 = json.loads(self.sb.run_control(
            'sqm-autorate-step', 'load_pct=85', 'delay_ms=25', 'confirm_ticks=2'
        ).stdout)
        self.assertEqual(r_c2['action'], 'shaping_down')
        self.assertEqual(r_c2['high_streak'], 2)
        self.assertEqual(r_c2['cur_dl_kbps'], 616000)

    def test_lan_eth0_bql_pause_aql_decoupled_from_gaming_ports_and_ifb_mq_kernel_gate(self):
        # 1. LAN eth0 BQL 256KB + PAUSE off + Wi-Fi AQL aplicam sempre que SQM=1 mesmo com gaming_ports=0
        eth0_bql = Path(self.sb.sys_net) / 'eth0' / 'queues' / 'tx-0' / 'byte_queue_limits'
        eth1_bql = Path(self.sb.sys_net) / 'eth1' / 'queues' / 'tx-0' / 'byte_queue_limits'
        eth0_bql.mkdir(parents=True, exist_ok=True)
        eth1_bql.mkdir(parents=True, exist_ok=True)
        (eth0_bql / 'limit_max').write_text('1879048192\n')
        (eth0_bql / 'limit_min').write_text('0\n')
        (eth1_bql / 'limit_max').write_text('1879048192\n')
        (eth1_bql / 'limit_min').write_text('16384\n')

        dbg = Path(self.sb.temp_dir) / 'sys' / 'kernel' / 'debug' / 'ieee80211'
        for phy in ('phy0', 'phy1'):
            pdir = dbg / phy
            pdir.mkdir(parents=True, exist_ok=True)
            for fname in ('aqm', 'aql_threshold', 'aql_txq_limit'):
                (pdir / fname).write_text('')
        self.sb.uci_set('wireless.radio0=wifi-device')
        self.sb.uci_set('wireless.radio0.band=2g')
        self.sb.uci_set('wireless.radio1=wifi-device')
        self.sb.uci_set('wireless.radio1.band=5g')
        self.sb.uci_set('network.wan.device=eth1')
        self.sb.uci_set('sqm.wan1=queue')
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=640000')
        self.sb.uci_set('sqm.wan1.upload=640000')
        self.sb.uci_set('equipe_dashboard.settings=dashboard')
        self.sb.uci_set('equipe_dashboard.settings.sqm_gaming_ports=0')
        self.sb.uci_set('sqm.wan1.gaming_ports=0')

        r_on = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { printf '%s\\n' "$*" >> "$ARK_ROOT/ethtool_dec.log"; return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r_on.returncode, 0, r_on.stderr)
        self.assertEqual((eth0_bql / 'limit_max').read_text().strip(), '262144')
        self.assertEqual((eth0_bql / 'limit_min').read_text().strip(), '0')
        self.assertEqual((eth1_bql / 'limit_min').read_text().strip(), '0')
        et_log = (Path(self.sb.temp_dir) / 'ethtool_dec.log').read_text()
        self.assertIn('-A eth0 autoneg off rx off tx off', et_log)
        self.assertIn('-A eth1 autoneg off rx off tx off', et_log)
        self.assertEqual((dbg / 'phy0' / 'aql_threshold').read_text().strip(), '6000')
        self.assertEqual((dbg / 'phy1' / 'aql_threshold').read_text().strip(), '3000')

        # Desligando SQM restaura eth0 limit_max para 1879048192 e AQL para padrao
        self.sb.uci_set('sqm.wan1.enabled=0')
        r_off = self.sb.run_sh('''
ARK_SQM_TEST_BQL=1
export ARK_SQM_TEST_BQL
. "$ARK_LIB_DIR/modules/sqm.sh"
ethtool() { return 0; }
ark_sync_gaming_ports_and_bql
''')
        self.assertEqual(r_off.returncode, 0, r_off.stderr)
        self.assertEqual((eth0_bql / 'limit_max').read_text().strip(), '1879048192')
        self.assertEqual((dbg / 'phy0' / 'aql_threshold').read_text().strip(), '7200')

        # 2. Gate de kernel Linux >= 7.2 para auto-unlock de cake_mq em ifb4* (AL-ARK-035)
        (Path(self.sb.temp_dir) / 'sys' / 'module' / 'sch_cake_mq').mkdir(parents=True, exist_ok=True)
        (Path(self.sb.temp_dir) / 'proc').mkdir(parents=True, exist_ok=True)
        (Path(self.sb.temp_dir) / 'proc' / 'cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(4)))
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        r_k = self.sb.run_sh('''
. "$ARK_LIB_DIR/modules/sqm.sh"
printf 'k612_pppoe=%s\\n' "$(ARK_TEST_KVER=6.12.112 ark_sqm_ifb_cake_mq_min_kbps wan1)"
printf 'k71_pppoe=%s\\n' "$(ARK_TEST_KVER=7.1.9 ark_sqm_ifb_cake_mq_min_kbps wan1)"
printf 'k72_pppoe=%s\\n' "$(ARK_TEST_KVER=7.2.0 ark_sqm_ifb_cake_mq_min_kbps wan1)"
uci -q set sqm.wan1.interface=eth1
printf 'k72_eth1=%s\\n' "$(ARK_TEST_KVER=7.2.0 ark_sqm_ifb_cake_mq_min_kbps wan1)"
uci -q set sqm.wan1.ark_ifb_mq_min_kbps=0
printf 'k72_force0=%s\\n' "$(ARK_TEST_KVER=7.2.0 ark_sqm_ifb_cake_mq_min_kbps wan1)"
''')
        self.assertEqual(r_k.returncode, 0, r_k.stderr)
        vals = dict(line.split('=', 1) for line in r_k.stdout.strip().splitlines())
        self.assertEqual(vals['k612_pppoe'], '0')
        self.assertEqual(vals['k71_pppoe'], '0')
        self.assertEqual(vals['k72_pppoe'], '500000')
        self.assertEqual(vals['k72_eth1'], '1000000')
        self.assertEqual(vals['k72_force0'], '0')

    def test_cake_mq_tin_fix_gate_in_ingress_voice_tin_filters(self):
        """Com cake_mq_tin_fix=1 (ark5/701-08), skbedit usa handle real (8001:2); sem ele (ark4/stock), mantem 0:2."""
        root = Path(self.sb.temp_dir)
        (root / 'sys' / 'class' / 'net' / 'eth1').mkdir(parents=True, exist_ok=True)
        (root / 'sys' / 'class' / 'net' / 'ifb4eth1').mkdir(parents=True, exist_ok=True)
        caps = root / 'sys' / 'kernel' / 'ark_caps'
        caps.parent.mkdir(parents=True, exist_ok=True)
        tc_log = root / 'tc_tin.log'
        tc_stub = Path(self.sb.bin_dir) / 'tc'
        tc_stub.write_text(f'''#!/bin/sh
echo "$*" >> "{tc_log}"
case "$*" in
  "qdisc show dev ifb4eth1") echo "qdisc cake_mq 8001: root refcnt 2 bandwidth 740Mbit diffserv4 dual-dsthost nat wash" ;;
  "qdisc show dev eth1") echo "qdisc ingress ffff: parent ffff:fff1" ;;
  "filter show dev eth1 parent ffff:") echo "" ;;
esac
exit 0
''')
        tc_stub.chmod(0o755)
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.iqdisc_opts=diffserv4 nat dual-dsthost wash ingress')

        # 1. Sem cake_mq_tin_fix=1 (ark4 / stock) -> mantem 0:2
        caps.write_text('ark_rev=4\ncake_mq_701_03=1\n')
        r0 = self.sb.run_sh('ARK_SQM_TEST_TC=1; export ARK_SQM_TEST_TC; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters eth1')
        self.assertEqual(r0.returncode, 0, r0.stderr)
        log0 = tc_log.read_text()
        self.assertIn('skbedit priority 0:2', log0)
        self.assertNotIn('skbedit priority 8001:2', log0)

        # 2. Com cake_mq_tin_fix=1 (ark5 / 701-08) -> usa handle real do pai (8001:2)
        tc_log.write_text('')
        caps.write_text('ark_rev=5\ncake_mq_701_03=1\ncake_mq_tin_fix=1\n')
        r1 = self.sb.run_sh('ARK_SQM_TEST_TC=1; export ARK_SQM_TEST_TC; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters eth1')
        self.assertEqual(r1.returncode, 0, r1.stderr)
        log1 = tc_log.read_text()
        self.assertIn('skbedit priority 8001:2', log1)
        self.assertNotIn('skbedit priority 0:2', log1)

        # 3. Mesmo com ark_kernel_accel=off, o kernel ark5 ainda tem 701-08 -> mantem 8001:2
        tc_log.write_text('')
        self.sb.uci_set('equipe_perf.settings=settings')
        self.sb.uci_set('equipe_perf.settings.ark_kernel_accel=off')
        r2 = self.sb.run_sh('ARK_SQM_TEST_TC=1; export ARK_SQM_TEST_TC; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_apply_ingress_voice_tin_filters eth1')
        self.assertEqual(r2.returncode, 0, r2.stderr)
        log2 = tc_log.read_text()
        self.assertIn('skbedit priority 8001:2', log2)


if __name__ == '__main__':
    unittest.main()
