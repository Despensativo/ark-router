#!/usr/bin/env python3
"""Shared CAKE/HFSC resource policy; isolated UCI and proc/sys fixtures."""
import json
from pathlib import Path
import unittest
from test_harness import RouterSandbox


class QosResources(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)
        (self.root / 'proc').mkdir(exist_ok=True)
        self.ram(1010036)
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=720000')
        self.sb.uci_set('sqm.wan1.upload=620000')
        self.sb.uci_set('sqm.wan1.qdisc=cake')
        self.sb.uci_set('sqm.wan2.enabled=0')

    def tearDown(self):
        self.sb.cleanup()

    def ram(self, kb):
        (self.root / 'proc/meminfo').write_text(f'MemTotal: {kb} kB\n')

    def call(self, command):
        r = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; '
                           '. "$ARK_LIB_DIR/qos-resources.sh"; ' + command)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip()

    def test_existing_single_wan_cake_caps_preserved(self):
        for kb, cap in [(131072, '4M'), (250000, '16M'), (500000, '32M'),
                        (1010036, '64M'), (2000000, '128M'), (4000000, '256M')]:
            with self.subTest(kb=kb):
                self.ram(kb)
                self.assertEqual(self.call('ark_cake_memlimit'), cap)

    def test_two_wans_share_total_budget(self):
        self.sb.uci_set('sqm.wan2.enabled=1')
        self.sb.uci_set('sqm.wan2.interface=wan2')
        self.sb.uci_set('sqm.wan2.download=100000')
        self.sb.uci_set('sqm.wan2.upload=20000')
        self.assertEqual(self.call('ark_qos_shaper_units'), '4')
        self.assertEqual(self.call('ark_cake_memlimit'), '32M')

    def test_disabled_and_zero_rate_directions_not_counted(self):
        self.sb.uci_set('sqm.wan2.download=100000')
        self.sb.uci_set('sqm.wan2.upload=20000')
        self.sb.uci_set('sqm.wan1.download=0')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        self.assertEqual(self.call('ark_cake_memlimit'), '64M')

    def test_invalid_ram_falls_back_without_host_leak(self):
        for value in ['', 'nan', '-1', '0', '99999999999']:
            self.ram(value)
            self.assertEqual(self.call('ark_cake_memlimit'), '4M')
        (self.root / 'proc/meminfo').unlink()
        self.assertEqual(self.call('ark_cake_memlimit'), '4M')

    def test_three_directions_round_down_within_global_budget(self):
        self.sb.uci_set('sqm.wan2.enabled=1')
        self.sb.uci_set('sqm.wan2.interface=wan2')
        self.sb.uci_set('sqm.wan2.download=100000')
        self.sb.uci_set('sqm.wan2.upload=0')
        share = int(self.call('ark_qos_direction_budget_bytes'))
        self.assertLessEqual(share * 3, 128 * 1024 * 1024)
        self.assertTrue(self.call('ark_cake_memlimit').endswith('K'))

    def test_multiqueue_children_reserved(self):
        self.sb.uci_set('sqm.wan1.qdisc=cake_mq')
        for q in range(4):
            (self.root / f'sys/class/net/pppoe-wan/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        self.assertEqual(self.call('ark_qos_shaper_units'), '5')
        share = int(self.call('ark_qos_direction_budget_bytes'))
        self.assertLessEqual(share * 5, 128 * 1024 * 1024)

    def test_potential_multiqueue_reserved_before_first_promotion(self):
        self.sb.uci_set('sqm.wan1.interface=eth1')
        (self.root / 'sys/module/sch_cake_mq').mkdir(parents=True)
        for q in range(4):
            (self.root / f'sys/class/net/eth1/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        self.assertEqual(self.call('ark_qos_shaper_units'), '5')

    def test_promoted_multiqueue_marker_reserved(self):
        (self.root / 'tmp/ark_sqm_cake_mq.state').write_text('pppoe-wan\n')
        for q in range(2):
            (self.root / f'sys/class/net/pppoe-wan/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        self.assertEqual(self.call('ark_qos_shaper_units'), '3')

    def test_repeated_reads_do_not_change_configuration(self):
        before = self.sb.uci_get('sqm.wan1.upload')
        val1 = self.call('ark_cake_memlimit')
        val2 = self.call('ark_cake_memlimit')
        self.assertEqual(val1, val2)
        self.assertTrue(len(val1) > 0, "ark_cake_memlimit should return a non-empty limit string")
        self.assertEqual(self.sb.uci_get('sqm.wan1.upload'), before)

    def test_memory_plan_reports_policy_not_measured_capacity(self):
        plan = json.loads(self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; get_sqm_resource_plan'))
        self.assertFalse(plan['capacity_measured'])
        self.assertEqual(plan['memory_total_kib'], 1010036)
        self.assertEqual(plan['hfsc_rt_bytes'] + plan['hfsc_be_bytes'] + plan['hfsc_bulk_bytes'],
                         plan['per_instance_ceiling_bytes'])

    def test_rebalance_updates_all_owned_cake_queues_and_preserves_options(self):
        for sec in ['wan1', 'wan2']:
            self.sb.uci_set(f'sqm.{sec}.enabled=1')
            self.sb.uci_set(f'sqm.{sec}.interface={sec}')
            self.sb.uci_set(f'sqm.{sec}.ark_engine=cake')
            self.sb.uci_set(f'sqm.{sec}.script=layer_cake.qos')
            self.sb.uci_set(f'sqm.{sec}.download=100000')
            self.sb.uci_set(f'sqm.{sec}.upload=50000')
            self.sb.uci_set(f'sqm.{sec}.eqdisc_opts=diffserv4 nat memlimit 64M rtt 100ms')
            self.sb.uci_set(f'sqm.{sec}.iqdisc_opts=diffserv4 ingress memlimit 65536K')
        self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_sync_memory_limits')
        for sec in ['wan1', 'wan2']:
            self.assertEqual(self.sb.uci_get(f'sqm.{sec}.upload'), '50000')
            self.assertEqual(self.sb.uci_get(f'sqm.{sec}.eqdisc_opts'),
                             'diffserv4 nat rtt 100ms memlimit 32M')
            self.assertEqual(self.sb.uci_get(f'sqm.{sec}.iqdisc_opts'),
                             'diffserv4 ingress memlimit 32M')
        # A second pass must not even request a commit.
        self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; '
                  'uci() { case "$*" in "commit sqm") return 1 ;; *) command uci "$@" ;; esac; }; '
                  'ark_sqm_sync_memory_limits')

    def test_duplicate_limits_cannot_override_the_budget(self):
        self.sb.uci_set('sqm.wan1.ark_engine=cake')
        self.sb.uci_set('sqm.wan1.script=layer_cake.qos')
        self.sb.uci_set('sqm.wan1.eqdisc_opts=diffserv4 memlimit 64M memlimit 128M')
        self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_sync_memory_limits')
        self.assertEqual(self.sb.uci_get('sqm.wan1.eqdisc_opts'), 'diffserv4 memlimit 64M')

    def test_failed_memory_commit_prevents_service_restart(self):
        self.sb.uci_set('sqm.wan1.ark_engine=cake')
        self.sb.uci_set('sqm.wan1.script=layer_cake.qos')
        self.sb.uci_set('sqm.wan1.eqdisc_opts=memlimit 128M')
        init = self.root / 'etc/init.d/sqm'
        init.write_text('#!/bin/sh\ntouch "$ARK_ROOT/tmp/service-called"\n')
        init.chmod(0o755)
        r = self.sb.run_sh('. "$ARK_LIB_DIR/modules/sqm.sh"; '
                           'uci() { case "$*" in "commit sqm") return 1 ;; *) command uci "$@" ;; esac; }; '
                           'ark_sqm_restart_checked')
        self.assertNotEqual(r.returncode, 0)
        self.assertFalse((self.root / 'tmp/service-called').exists())

    def test_external_queue_options_not_rewritten(self):
        self.sb.uci_set('sqm.wan1.ark_engine=cake')
        self.sb.uci_set('sqm.wan1.script=external.qos')
        self.sb.uci_set('sqm.wan1.eqdisc_opts=memlimit 3M')
        self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_sync_memory_limits')
        self.assertEqual(self.sb.uci_get('sqm.wan1.eqdisc_opts'), 'memlimit 3M')

    def test_resource_report_is_read_only(self):
        r = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; ark_is_readonly_action sqm-resource-plan')
        self.assertEqual(r.returncode, 0, f"sqm-resource-plan should be recognized as read-only: {r.stderr}")

    def ctinfo(self, present=False, reject_ipv6=False, small=False):
        if present:
            (self.root / 'sys/module/act_ctinfo').mkdir(parents=True, exist_ok=True)
        script = ('. "$ARK_LIB_DIR/qos-resources.sh"; '
                  'modprobe() { return 1; }; '
                  'logger() { echo fallback >> "$ARK_ROOT/tmp/ctinfo-warning"; }; '
                  'tc() { printf "%s\\n" "$*" >> "$ARK_ROOT/tmp/ctinfo-tc"; ')
        if reject_ipv6:
            script += 'case "$*" in *"protocol ipv6"*) return 1 ;; esac; '
        script += 'return 0; }; ark_qos_install_ctinfo wan0 4 5 tc ' + ('1' if small else '0')
        r = self.sb.run_sh(script)
        log = self.root / 'tmp/ctinfo-tc'
        return r, log.read_text() if log.exists() else ''

    def test_missing_ctinfo_does_not_touch_filters_and_warns(self):
        r, commands = self.ctinfo()
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(commands, '')
        self.assertTrue((self.root / 'tmp/ctinfo-warning').exists())

    def test_loaded_ctinfo_installs_both_protocols(self):
        r, commands = self.ctinfo(present=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('protocol ip pref 4', commands)
        self.assertIn('protocol ipv6 pref 5', commands)
        self.assertNotIn('filter del', commands)

    def test_partial_ctinfo_failure_removes_only_its_filters(self):
        r, commands = self.ctinfo(present=True, reject_ipv6=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn('filter del dev wan0 parent ffff: pref 4', commands)
        self.assertIn('filter del dev wan0 parent ffff: pref 5', commands)
        self.assertNotIn('pref 10', commands)

    def test_hfsc_ctinfo_packet_matching_preserved(self):
        r, commands = self.ctinfo(present=True, small=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn('match u16 0x0000 0xfe00 at 2', commands)
        self.assertIn('match u16 0x0000 0xfe00 at 4', commands)

    def test_file_only_ctinfo_with_load_failure_does_not_install_filters(self):
        import platform
        module = self.root / f'lib/modules/{platform.release()}/act_ctinfo.ko'
        module.parent.mkdir(parents=True)
        module.touch()
        r, commands = self.ctinfo()
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(commands, '')

    def test_cake_mq_ko_detection_ifb_units_and_diffserv_cutoff(self):
        import platform
        cake_ko = self.root / f'lib/modules/{platform.release()}/sch_cake.ko'
        cake_ko.parent.mkdir(parents=True, exist_ok=True)
        cake_ko.write_bytes(b'\x00net-sch-cake_mq\x00')
        self.assertEqual(self.call('ark_qos_mq_candidate && echo yes || echo no'), 'yes')
        for q in range(6):
            (self.root / f'sys/class/net/ifb4pppoe-wan/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        # 1 upload queue (pppoe-wan) + 6 download subqueues (ifb4pppoe-wan) = 7 units
        self.assertEqual(self.call('ark_qos_shaper_units'), '7')
        self.assertEqual(
            self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps'),
            '2500000',
        )

    def test_ifb_cake_mq_min_kbps_arch_thresholds_and_override(self):
        for arch in ('aarch64', 'armv7l', 'mipsel', 'x86_64'):
            with self.subTest(arch=arch):
                self.assertEqual(
                    self.call(f'ARK_TEST_ARCH={arch}; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'),
                    '0',
                )
        (self.root / 'etc/config/sqm').write_text(
            "config queue 'wan1'\n"
            "\toption enabled '1'\n"
            "\toption interface 'pppoe-wan'\n"
            "\toption qdisc 'cake'\n"
            "\toption download '920000'\n"
            "\toption upload '495000'\n"
            "\toption ark_ifb_mq_min_kbps '800000'\n"
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=x86_64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'),
            '800000',
        )

    def test_egress_mq_eligibility_across_socs_and_interfaces(self):
        import os
        (self.root / 'sys/module/sch_cake_mq').mkdir(parents=True)
        # Dispositivos virtuais / encapsulamentos: sempre bloqueados para cake_mq em Egress
        for iface in ('pppoe-wan', 'ifb0', 'eth1.100', 'wg0', 'br-wan'):
            for q in range(4):
                (self.root / f'sys/class/net/{iface}/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
            self.sb.uci_set(f'sqm.wan1.interface={iface}')
            self.assertEqual(self.call('ark_qos_shaper_units'), '2', f'{iface} deveria ficar bloqueado (units=2)')
            r = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"; . "$ARK_LIB_DIR/qos-resources.sh"; '
                               f'ark_qos_egress_mq_eligible "{iface}" wan1 && echo yes || echo no')
            self.assertEqual(r.stdout.strip(), 'no', f'{iface} nao deve ser elegivel')

        # Portas DSA via uevent DEVTYPE=dsa
        for q in range(4):
            (self.root / f'sys/class/net/wan/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/class/net/wan/uevent').write_text('DEVTYPE=dsa\nINTERFACE=wan\n')
        self.sb.uci_set('sqm.wan1.interface=wan')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')

        # SoCs QDMA/DSA embarcados (MediaTek, Qualcomm, Rockchip, Broadcom, Marvell, USB) bloqueados
        for q in range(4):
            (self.root / f'sys/class/net/eth1/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        self.sb.uci_set('sqm.wan1.interface=eth1')
        drv_parent = self.root / 'sys/class/net/eth1/device'
        drv_parent.mkdir(parents=True, exist_ok=True)
        drv_link = drv_parent / 'driver'
        for drv in ('mtk_soc_eth', 'ess_edma', 'qca-nss-dp', 'rk_gmac-dwmac', 'stmmaceth', 'bcm4908_enet', 'mvneta', 'r8152'):
            if drv_link.is_symlink() or drv_link.exists():
                drv_link.unlink()
            os.symlink(f'/sys/bus/platform/drivers/{drv}', drv_link)
            self.assertEqual(self.call('ark_qos_shaper_units'), '2', f'Driver {drv} nao deveria inflar unidades cake_mq')

        # Override explicito UCI ark_egress_mq=1 desbloqueia mesmo com driver da lista; =0 força bloqueio
        self.sb.uci_set('sqm.wan1.ark_egress_mq=1')
        self.assertEqual(self.call('ark_qos_shaper_units'), '5')
        self.sb.uci_set('sqm.wan1.ark_egress_mq=0')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        self.sb.run_sh('uci -q delete sqm.wan1.ark_egress_mq; uci commit sqm')

        # NICs PCIe reais multi-fila (Intel igc/ixgbe, Realtek/virtio) seguem elegiveis
        for drv in ('igc', 'ixgbe', 'virtio-pci'):
            if drv_link.is_symlink() or drv_link.exists():
                drv_link.unlink()
            os.symlink(f'/sys/bus/pci/drivers/{drv}', drv_link)
            self.assertEqual(self.call('ark_qos_shaper_units'), '5', f'Driver PCIe {drv} deveria manter elegibilidade')

    def test_ingress_diffserv_cutoff_arch_and_cores(self):
        (self.root / 'sys/module/sch_cake_mq').mkdir(parents=True)
        # MIPS single-core vs multi-thread (MT7621)
        (self.root / 'proc/cpuinfo').write_text('processor\t: 0\n')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=mips; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '60000',
        )
        (self.root / 'proc/cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(4)))
        self.assertEqual(
            self.call('ARK_TEST_ARCH=mipsel; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '150000',
        )
        # ARMv7 (1, 2 e 4 nucleos)
        (self.root / 'proc/cpuinfo').write_text('processor\t: 0\n')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=armv7l; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '80000',
        )
        (self.root / 'proc/cpuinfo').write_text('processor\t: 0\nprocessor\t: 1\n')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=armv7l; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '200000',
        )
        (self.root / 'proc/cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(4)))
        self.assertEqual(
            self.call('ARK_TEST_ARCH=armv7l; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '250000',
        )
        # ARM64 dual-core (MT7981), quad-core Cortex-A53 (MT7986/W6x), quad-core Big-Core (Cortex-A73/A76), octa-core e x86_64
        (self.root / 'proc/cpuinfo').write_text('processor\t: 0\nprocessor\t: 1\nCPU part\t: 0xd03\n')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '250000',
        )
        (self.root / 'proc/cpuinfo').write_text(
            ''.join(f'processor\t: {i}\nCPU part\t: 0xd03\n' for i in range(4))
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '330000',
        )
        (self.root / 'proc/cpuinfo').write_text(
            ''.join(f'processor\t: {i}\nCPU part\t: 0xd0b\n' for i in range(4))
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '650000',
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=x86_64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '2500000',
        )
        (self.root / 'proc/cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(8)))
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '2500000',
        )
        # Override explicito UCI por fila
        self.sb.uci_set('sqm.wan1.ark_ingress_diffserv_cutoff_kbps=420000')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ingress_diffserv_cutoff_kbps wan1'),
            '420000',
        )

    def test_cake_ingress_mode_auto_turbo_full(self):
        (self.root / 'proc/cpuinfo').write_text(
            ''.join(f'processor\t: {i}\nCPU part\t: 0xd03\n' for i in range(4))
        )
        # Padrao sem UCI explicito -> auto (corte 330M em ARM64 quad-core Cortex-A53)
        self.assertEqual(
            self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_get_cake_ingress_mode wan1'),
            'auto',
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; '
                      'ark_cake_use_besteffort_ingress wan1 300000 && echo turbo || echo full'),
            'full',
        )
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; '
                      'ark_cake_use_besteffort_ingress wan1 400000 && echo turbo || echo full'),
            'turbo',
        )
        # Modo turbo forca besteffort mesmo em velocidade baixa
        self.sb.uci_set('sqm.wan1.cake_ingress_mode=turbo')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; '
                      'ark_cake_use_besteffort_ingress wan1 150000 && echo turbo || echo full'),
            'turbo',
        )
        # Modo full forca diffserv4 mesmo acima do corte
        self.sb.uci_set('sqm.wan1.cake_ingress_mode=full')
        self.assertEqual(
            self.call('ARK_TEST_ARCH=aarch64; export ARK_TEST_ARCH; . "$ARK_LIB_DIR/modules/sqm.sh"; '
                      'ark_cake_use_besteffort_ingress wan1 800000 && echo turbo || echo full'),
            'full',
        )

    def test_mtk_soc_eth_blocks_default_egress_mq_and_caps_shaper_units_by_cores(self):
        (self.root / 'sys/module/sch_cake_mq').mkdir(parents=True)
        (self.root / 'proc/cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(4)))
        self.sb.uci_set('sqm.wan1.enabled=1')
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.download=500000')
        self.sb.uci_set('sqm.wan1.upload=500000')

        for q in range(16):
            (self.root / f'sys/class/net/eth1/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/class/net/eth1/queues/rx-0').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/class/net/eth1/queues/rx-1').mkdir(parents=True, exist_ok=True)
        drv_parent = self.root / 'sys/class/net/eth1/device'
        drv_parent.mkdir(parents=True, exist_ok=True)
        (drv_parent / 'driver').symlink_to('/sys/bus/platform/drivers/mtk_soc_eth')

        # [AL-ARK-035] Mesmo com rx-1 (RSS RX) e 16 filas TX, mtk_select_queue() ignora xps_cpus:
        # egress cake_mq permanece bloqueado por padrao (2 unidades, sem 15 sub-cakes ociosas).
        self.assertEqual(self.call('ark_qos_egress_mq_eligible eth1 wan1 && echo yes || echo no'), 'no')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')

        # Override explicito ark_egress_mq=1 (ex: kernel custom com TX spread 999-9915) desbloqueia,
        # e ark_qos_shaper_units limita children aos 4 nucleos ativos (5 unidades, nunca 17!).
        self.sb.uci_set('sqm.wan1.ark_egress_mq=1')
        self.assertEqual(self.call('ark_qos_egress_mq_eligible eth1 wan1 && echo yes || echo no'), 'yes')
        self.assertEqual(self.call('ark_qos_shaper_units'), '5')

        # Override explicito ark_egress_mq=0 bloqueia novamente
        self.sb.uci_set('sqm.wan1.ark_egress_mq=0')
        self.assertEqual(self.call('ark_qos_egress_mq_eligible eth1 wan1 && echo yes || echo no'), 'no')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        self.sb.run_sh('uci -q delete sqm.wan1.ark_egress_mq; uci commit sqm')

        # Dispositivos virtuais (ifb4*, pppoe*, VLAN eth1.10) NUNCA recebem egress cake_mq mesmo com rx-1
        for vdev in ('ifb4eth1', 'ifb4pppoe-wan', 'pppoe-wan', 'eth1.10'):
            (self.root / f'sys/class/net/{vdev}/queues/tx-0').mkdir(parents=True, exist_ok=True)
            (self.root / f'sys/class/net/{vdev}/queues/tx-1').mkdir(parents=True, exist_ok=True)
            (self.root / f'sys/class/net/{vdev}/queues/rx-1').mkdir(parents=True, exist_ok=True)
            self.assertEqual(self.call(f'ark_qos_egress_mq_eligible "{vdev}" wan1 && echo yes || echo no'), 'no')

    def test_ark_kernel_caps_fail_closed_dual_stock_vs_custom_and_999_9915_memlimit(self):
        """Dual-profile test: Stock OpenWrt vs ARK Custom Kernel (caps fail-closed, A/B off, 999-9915 memlimit, WG guard, 2-core Filogic 820)."""
        (self.root / 'sys/module/sch_cake_mq').mkdir(parents=True, exist_ok=True)
        (self.root / 'proc/cpuinfo').write_text(''.join(f'processor\t: {i}\n' for i in range(4)))
        (self.root / 'proc/sys/kernel').mkdir(parents=True, exist_ok=True)
        (self.root / 'proc/sys/kernel/osrelease').write_text('6.12.112\n')
        (self.root / 'proc/version').write_text('Linux version 6.12.112 (ark-test)\n')

        # 1. Pure Stock 6.12.112 -> all custom flags=0, ifb cake_mq=0, units=2
        st = self.call('ark_kernel_caps_load; printf "%s,%s,%s,%s,%s" "$ARK_KCAP_RAW_CUSTOM" "$ARK_KCAP_CAKE_MQ_SAFE" "$ARK_KCAP_SFO_POST_IFB" "$ARK_KCAP_MTK_WAN_TX_MQ" "$ARK_KCAP_ACCEL_MODE"')
        self.assertEqual(st, '0,0,0,0,auto')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')

        # 2. Stale ROM manifest (wrong kernel_release after rollback to Stock) -> MUST fail-closed to 0
        (self.root / 'etc/ark-kernel-caps').write_text('kernel_release=6.12.99\ncake_mq_701_03=1\nsfo_post_ifb=1\n')
        stale = self.call('ark_kernel_caps_load; printf "%s,%s,%s" "$ARK_KCAP_RAW_CUSTOM" "$ARK_KCAP_CAKE_MQ_SAFE" "$ARK_KCAP_SFO_POST_IFB"')
        self.assertEqual(stale, '0,0,0')
        (self.root / 'etc/ark-kernel-caps').unlink()

        # 3. ARK Custom Kernel (live sysfs probe + /sys/kernel/ark_caps): predictive IFB units (4 DL + 1 UL = 5)
        (self.root / 'sys/module/nf_flow_table/parameters').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/module/nf_flow_table/parameters/sqm_compat').write_text('0\n')
        (self.root / 'sys/module/ifb/parameters').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/module/ifb/parameters/nf_ingress').write_text('0\n')
        (self.root / 'sys/kernel').mkdir(parents=True, exist_ok=True)
        (self.root / 'sys/kernel/ark_caps').write_text('cake_mq_701_03=1\nmtk_wan_tx_mq=1\nmtk_wan_tx_queues=8\npppoe_rcu=1\nprofile=ark-25.12\n')

        ck = self.call('ark_kernel_caps_load; printf "%s,%s,%s,%s,%s,%s" "$ARK_KCAP_RAW_CUSTOM" "$ARK_KCAP_CAKE_MQ_SAFE" "$ARK_KCAP_SFO_POST_IFB" "$ARK_KCAP_MTK_WAN_TX_MQ" "$ARK_KCAP_MTK_WAN_TX_QUEUES" "$ARK_KCAP_PROFILE"')
        self.assertEqual(ck, '1,1,1,1,8,ark-25.12')
        # Predictive IFB units before ifb4pppoe-wan/queues/tx-1 exists -> 4 DL + 1 UL = 5 units (fixes doctor.sh memlimit WARN)
        self.assertEqual(self.call('ark_qos_shaper_units'), '5')
        self.assertEqual(self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'), '500000')

        # 4. 999-9915 on mtk_soc_eth eth1 (16 TX queues, 4 cores): unlocks egress_mq and reserves 8 active TX queues (not 4!)
        self.sb.uci_set('sqm.wan1.interface=eth1')
        self.sb.uci_set('sqm.wan1.download=500000')
        for q in range(16):
            (self.root / f'sys/class/net/eth1/queues/tx-{q}').mkdir(parents=True, exist_ok=True)
        drv_parent = self.root / 'sys/class/net/eth1/device'
        drv_parent.mkdir(parents=True, exist_ok=True)
        (drv_parent / 'driver').symlink_to('/sys/bus/platform/drivers/mtk_soc_eth')
        self.assertEqual(self.call('ark_qos_egress_mq_eligible eth1 wan1 && echo yes || echo no'), 'yes')
        # 1 DL (500M < 1000M IPoE IFB cutoff) + 8 UL (mtk_wan_tx_queues=8) = 9 units (prevents 2x RAM overshoot)
        self.assertEqual(self.call('ark_qos_shaper_units'), '9')
        # Without mtk_wan_tx_queues hint, conservatively reserves all 16 exposed TX queues (1 + 16 = 17 units, prevents 4x RAM overshoot)
        (self.root / 'sys/kernel/ark_caps').write_text('cake_mq_701_03=1\nmtk_wan_tx_mq=1\n')
        self.assertEqual(self.call('ark_qos_shaper_units'), '17')

        # 5. A/B Separation toggle: equipe_perf.settings.ark_kernel_accel=off restores pure Stock behavior while keeping RAW_CUSTOM=1
        self.sb.uci_set('equipe_perf.settings=settings')
        self.sb.uci_set('equipe_perf.settings.ark_kernel_accel=off')
        ab = self.call('ark_kernel_caps_load; printf "%s,%s,%s,%s,%s" "$ARK_KCAP_RAW_CUSTOM" "$ARK_KCAP_CAKE_MQ_SAFE" "$ARK_KCAP_SFO_POST_IFB" "$ARK_KCAP_MTK_WAN_TX_MQ" "$ARK_KCAP_ACCEL_MODE"')
        self.assertEqual(ab, '1,0,0,0,off')
        self.assertEqual(self.call('ark_qos_egress_mq_eligible eth1 wan1 && echo yes || echo no'), 'no')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        self.sb.uci_set('equipe_perf.settings.ark_kernel_accel=auto')

        # 6. WireGuard full-tunnel regression guard (pesa1234 9314674d): disables ifb4* cake_mq even on Custom Kernel
        self.sb.uci_set('sqm.wan1.interface=pppoe-wan')
        self.sb.uci_set('sqm.wan1.download=720000')
        self.sb.uci_set('network.wg0=interface')
        self.sb.uci_set('network.wg0.proto=wireguard')
        self.sb.uci_set('network.wg0.disabled=0')
        self.sb.uci_set('network.wgpeer=wireguard_wg0')
        self.sb.uci_set('network.wgpeer.route_allowed_ips=1')
        self.sb.uci_set('network.wgpeer.allowed_ips=0.0.0.0/0')
        self.assertEqual(self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'), '0')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')

        # 7. 2-core Filogic 820 (MT7981B) main router on Custom Kernel stays on single-queue CAKE (0)
        # for BOTH PPPoE and DHCP/IPoE -> 2 shaper units (16M/q); 4-core W6x keeps 500M/1000M intact.
        self.sb.uci_set('network.wg0.disabled=1')
        (self.root / 'proc/cpuinfo').write_text('processor\t: 0\nprocessor\t: 1\n')
        self.assertEqual(self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'), '0')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        self.sb.uci_set('sqm.wan1.interface=wan')
        self.assertEqual(self.call('. "$ARK_LIB_DIR/modules/sqm.sh"; ark_sqm_ifb_cake_mq_min_kbps wan1'), '0')
        self.assertEqual(self.call('ark_qos_shaper_units'), '2')
        # 8. Missing act_pedit/act_csum (16MB flash) auto-falls back to besteffort in auto mode
        self.assertEqual(
            self.call('ARK_TEST_CHECK_INGRESS_KMODS=1; export ARK_TEST_CHECK_INGRESS_KMODS; '
                      '. "$ARK_LIB_DIR/modules/sqm.sh"; ark_cake_use_besteffort_ingress wan1 200000 && echo turbo || echo full'),
            'turbo',
        )


if __name__ == '__main__':
    unittest.main()
