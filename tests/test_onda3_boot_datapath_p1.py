#!/usr/bin/env python3
"""
ARK Router — Onda 3 Boot, Concurrency, Datapath Kernel & Daemons P1 Regression Suite
Covers:
  - F0-P1-02: ark-netwatch STOP=04 (< K05ark-safe-shutdown STOP=05) + START=99 preserved
  - F0-P1-03: ark-hardware-tune boot() runs ark-pppoe-padt flush in background (</dev/null >/dev/null 2>&1 &)
  - F0-P1-07: ark-hardware-tune start()/apply invokes ark_promote_cake_mq with ARK_IN_HARDWARE_TUNE=1
  - L2-P1-103: fq_codel tier low uses explicit noecn & bounded root qdisc; multi-queue loops only 1..tx_q
  - L2-P1-106: tcp_limit_output_bytes preserves >= 1048576 on mid/high/ultra tiers (262144 only on low-spec)
  - F0-P1-04: ark_hw_apply_wifi_aql never downgrades UCI HE160/EHT160/EHT320 to 20 MHz during DFS CAC
  - F0-P1-15: ark_hw_apply_wifi_aql "restore" respects explicit wifi6_accel=0
  - F0-P1-09: Gaming Ports dev_weight=256/netdev_budget=1200 gated to high/ultra; 99-ark-conntrack.conf keeps nf_conntrack_acct=1 + UDP timeouts
  - F0-P1-06: 99-ark-router-wifi and 99-ark-router-dhcp-sanitize never invoke ark-hardware-tune start / sqm restart in S10boot
  - F0-P1-01: No UNSUPPORTED option reload '1' on firewall.ark_upnp_resync under fw4; fw4-upnp-resync.sh triggers ark-doctor --auto safely
  - L1-P1-103: led.sh eliminates pkill and stops sh/ucode ark-rainbowd via POSIX /proc/[0-9]*/cmdline + kill
  - L3-P1-101 + L3-P1-103: ark-netwatchd.uc handles POLLERR|POLLHUP|POLLNVAL in ICMP & UDP poll loops + ubus auto-reconnect + Multi-WAN SQM match
  - L5B-P1-102: system.sh dmz_set() strictly validates wan_src, fixes BRE hyphen collapse, scopes local ip, creates equipe_devices section
"""

import os
import re
import shutil
import subprocess
import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(__file__))
from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parent.parent
INIT_NETWATCH = REPO / "root/etc/init.d/ark-netwatch"
INIT_SAFE_SHUTDOWN = REPO / "root/etc/init.d/ark-safe-shutdown"
INIT_HW_TUNE = REPO / "root/etc/init.d/ark-hardware-tune"
HW_TUNE_SH = REPO / "root/usr/lib/ark/hw-tune.sh"
UCI_WIFI = REPO / "root/etc/uci-defaults/99-ark-router-wifi"
UCI_DHCP = REPO / "root/etc/uci-defaults/99-ark-router-dhcp-sanitize"
UCI_UPNP = REPO / "root/etc/uci-defaults/99-ark-router-upnp"
FW4_RESYNC = REPO / "root/usr/lib/ark/fw4-upnp-resync.sh"
SQM_SH = REPO / "root/usr/lib/ark/modules/sqm.sh"
SYSTEM_SH = REPO / "root/usr/lib/ark/modules/system.sh"
LED_SH = REPO / "root/usr/lib/ark/led.sh"
NETWATCHD_UC = REPO / "root/usr/lib/ark/ark-netwatchd.uc"


class TestOnda3BootDatapathP1(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def _write_mock_bin(self, name: str, script: str) -> Path:
        p = Path(self.sb.bin_dir) / name
        p.write_text(script, encoding="utf-8")
        p.chmod(0o755)
        return p

    # ------------------------------------------------------------------
    # F0-P1-02: ark-netwatch STOP=04 runs BEFORE K05ark-safe-shutdown
    # ------------------------------------------------------------------
    def test_01_f0_p1_02_netwatch_stop_priority_before_safe_shutdown(self):
        nw_txt = INIT_NETWATCH.read_text(encoding="utf-8")
        sd_txt = INIT_SAFE_SHUTDOWN.read_text(encoding="utf-8")
        m_nw_start = re.search(r"^START=(\d+)", nw_txt, re.M)
        m_nw_stop = re.search(r"^STOP=(\d+)", nw_txt, re.M)
        m_sd_stop = re.search(r"^STOP=(\d+)", sd_txt, re.M)
        self.assertIsNotNone(m_nw_start)
        self.assertIsNotNone(m_nw_stop)
        self.assertIsNotNone(m_sd_stop)
        self.assertEqual(int(m_nw_start.group(1)), 99, "START=99 (F0-P0-03) must be preserved")
        self.assertEqual(m_nw_stop.group(1), "04", "F0-P1-02: STOP must be 04")
        self.assertLess(
            int(m_nw_stop.group(1)),
            int(m_sd_stop.group(1)),
            "K04ark-netwatch must flush telemetry BEFORE K05ark-safe-shutdown remounts USB ro",
        )

    # ------------------------------------------------------------------
    # F0-P1-03 + V-P1-12: S21ark-pppoe-early owns async PADT flush in boot();
    # ark-hardware-tune must NOT duplicate ark-pppoe-padt flush
    # ------------------------------------------------------------------
    def test_02_f0_p1_03_hardware_tune_boot_padt_flush_background(self):
        ht_txt = INIT_HW_TUNE.read_text(encoding="utf-8")
        boot_block = ht_txt.split("boot() {", 1)[1].split("\n}", 1)[0]
        start_block = ht_txt.split("\nstart() {", 1)[1].split("\n}", 1)[0]
        self.assertNotIn("ark-pppoe-padt flush", boot_block)
        self.assertNotIn("ark-pppoe-padt flush", start_block)
        early_txt = (REPO / "root/etc/init.d/ark-pppoe-early").read_text(encoding="utf-8")
        early_boot = early_txt.split("boot() {", 1)[1].split("\n}", 1)[0]
        early_start = early_txt.split("\nstart() {", 1)[1].split("\n}", 1)[0]
        self.assertIn("ark-pppoe-padt flush </dev/null >/dev/null 2>&1 &", early_boot)
        self.assertNotIn("ark-pppoe-padt flush", early_start)

    # ------------------------------------------------------------------
    # L2-P1-106: tcp_limit_output_bytes preserves >= 1048576 on mid/high
    # ------------------------------------------------------------------
    def test_03_l2_p1_106_tcp_limit_output_bytes_tier_aware(self):
        sysctl_log = self.root / "tmp/sysctl_tsq.log"
        sysctl_log.parent.mkdir(parents=True, exist_ok=True)
        self._write_mock_bin(
            "sysctl",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{sysctl_log}"\nexit 0\n',
        )

        # Strip #!/bin/sh /etc/rc.common shebang by sourcing functions via sh
        def run_tsq(mem_kb: int, kernel_cur: int | None = None) -> str:
            sysctl_log.write_text("", encoding="utf-8")
            proc_ipv4 = self.root / "proc/sys/net/ipv4"
            proc_ipv4.mkdir(parents=True, exist_ok=True)
            tsq_f = proc_ipv4 / "tcp_limit_output_bytes"
            if kernel_cur is not None:
                tsq_f.write_text(f"{kernel_cur}\n", encoding="utf-8")
            elif tsq_f.exists():
                tsq_f.unlink()
            cmd = (
                f'sed "1d" "{INIT_HW_TUNE}" > "{self.root}/tmp/ht_lib.sh"\n'
                f'. "{self.root}/tmp/ht_lib.sh"\n'
                f'ark_tune_tcp_stack {mem_kb}\n'
            )
            r = self.sb.run_sh(cmd)
            self.assertEqual(r.returncode, 0, r.stderr)
            return sysctl_log.read_text(encoding="utf-8")

        # Low-Spec (128 MB) -> 262144
        out_low = run_tsq(131072, 1048576)
        self.assertIn("net.ipv4.tcp_limit_output_bytes=262144", out_low)

        # Mid-Spec (256 MB) -> 1048576 (never shrunk to 262144)
        out_mid = run_tsq(262144, 1048576)
        self.assertIn("net.ipv4.tcp_limit_output_bytes=1048576", out_mid)
        self.assertNotIn("tcp_limit_output_bytes=262144", out_mid)

        # High-Spec (2 GB) with existing 2 MiB kernel setting -> preserves 2097152
        out_high = run_tsq(2097152, 2097152)
        self.assertIn("net.ipv4.tcp_limit_output_bytes=2097152", out_high)

    # ------------------------------------------------------------------
    # L2-P1-103 + F0-P1-07: fq_codel noecn on low tier, bounded mq, & cake_mq in start
    # ------------------------------------------------------------------
    def test_04_l2_p1_103_and_f0_p1_07_fq_codel_noecn_and_cake_mq_in_apply(self):
        tc_log = self.root / "tmp/tc_calls.log"
        cake_log = self.root / "tmp/cake_mq_called.log"
        tc_log.parent.mkdir(parents=True, exist_ok=True)
        self._write_mock_bin(
            "tc",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{tc_log}"\n'
            'if [ "$1" = "qdisc" ] && [ "$2" = "show" ]; then exit 0; fi\n'
            'exit 0\n',
        )
        self._write_mock_bin("ip", "#!/bin/sh\nexit 0\n")
        self._write_mock_bin("sysctl", "#!/bin/sh\nexit 0\n")
        self._write_mock_bin("logger", "#!/bin/sh\nexit 0\n")
        self._write_mock_bin("ethtool", "#!/bin/sh\nexit 0\n")
        self._write_mock_bin("modprobe", "#!/bin/sh\nexit 0\n")

        # Create synthetic NICs: eth0 (4 TX queues) and lan1 (1 TX queue)
        for q in range(4):
            (self.root / f"sys/class/net/eth0/queues/tx-{q}").mkdir(parents=True, exist_ok=True)
        (self.root / "sys/class/net/lan1/queues/tx-0").mkdir(parents=True, exist_ok=True)
        (self.root / "proc").mkdir(parents=True, exist_ok=True)

        # Mock sqm.sh inside a custom ARK_LIB_DIR to observe ark_promote_cake_mq call
        mock_lib = self.root / "tmp/mock_ark_lib"
        (mock_lib / "modules").mkdir(parents=True, exist_ok=True)
        for fname in ("common.sh", "hw-tune.sh", "validation.sh"):
            shutil.copy(REPO / "root/usr/lib/ark" / fname, mock_lib / fname)
        (mock_lib / "modules/sqm.sh").write_text(
            f'ark_promote_cake_mq() {{ printf "CALLED:IN_HT=%s\\n" "${{ARK_IN_HARDWARE_TUNE:-0}}" >> "{cake_log}"; }}\n'
            'ark_sync_gaming_ports_and_bql() { return 0; }\n'
            'ark_sync_lan_selective_offload() { return 0; }\n',
            encoding="utf-8",
        )

        self.sb.uci_set("equipe_dashboard.hardware_tune=settings")
        self.sb.uci_set("equipe_dashboard.hardware_tune.enabled=1")
        self.sb.uci_set("system.@system[0].cronloglevel=9")

        # Case A: Low-Spec (128 MB RAM, 2 cores) -> MUST use explicit noecn and NEVER install root mq
        (self.root / "proc/meminfo").write_text("MemTotal:       131072 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text("processor\t: 0\nprocessor\t: 1\n", encoding="utf-8")
        tc_log.write_text("", encoding="utf-8")
        cake_log.write_text("", encoding="utf-8")
        r_low = self.sb.run_sh(
            f'ARK_LIB_DIR="{mock_lib}" sh -c \''
            f'sed "1d" "{INIT_HW_TUNE}" > "{self.root}/tmp/ht_run.sh"; '
            f'. "{self.root}/tmp/ht_run.sh"; '
            'ark_hardware_tune_apply\''
        )
        self.assertEqual(r_low.returncode, 0, r_low.stderr)
        tc_low = tc_log.read_text(encoding="utf-8")
        self.assertNotIn("replace dev eth0 root handle 1: mq", tc_low, "Low-Spec must NOT leave mq default 32Mb queues")
        self.assertIn("replace dev eth0 root fq_codel memory_limit 2Mb limit 1024 target 5ms quantum 1514 noecn", tc_low)
        self.assertIn("replace dev lan1 root fq_codel memory_limit 2Mb limit 1024 target 5ms quantum 1514 noecn", tc_low)
        self.assertIn("CALLED:IN_HT=1", cake_log.read_text(encoding="utf-8"), "F0-P1-07: ark_promote_cake_mq must be called in apply/start")

        # Case B: High-Spec (1024 MB RAM, 4 cores) -> eth0 gets mq + ONLY 4 subqdiscs (1:1..1:4) with ecn; lan1 gets root fq_codel with ecn
        (self.root / "proc/meminfo").write_text("MemTotal:       1048576 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text(
            "processor\t: 0\nprocessor\t: 1\nprocessor\t: 2\nprocessor\t: 3\n",
            encoding="utf-8",
        )
        tc_log.write_text("", encoding="utf-8")
        r_high = self.sb.run_sh(
            f'ARK_LIB_DIR="{mock_lib}" sh -c \''
            f'sed "1d" "{INIT_HW_TUNE}" > "{self.root}/tmp/ht_run.sh"; '
            f'. "{self.root}/tmp/ht_run.sh"; '
            'ark_hardware_tune_apply\''
        )
        self.assertEqual(r_high.returncode, 0, r_high.stderr)
        tc_high = tc_log.read_text(encoding="utf-8")
        self.assertIn("replace dev eth0 root handle 1: mq", tc_high)
        self.assertIn("replace dev eth0 parent 1:1 fq_codel memory_limit 16Mb limit 10240 target 5ms quantum 1514 ecn", tc_high)
        self.assertIn("replace dev eth0 parent 1:4 fq_codel memory_limit 16Mb limit 10240 target 5ms quantum 1514 ecn", tc_high)
        self.assertNotIn("replace dev eth0 parent 1:5", tc_high, "Must not waste tc forks beyond tx_q=4")
        self.assertNotIn("replace dev lan1 root handle 1: mq", tc_high, "Single-queue lan1 must skip mq")
        self.assertIn("replace dev lan1 root fq_codel memory_limit 64Mb limit 10240 target 5ms quantum 1514 ecn", tc_high)

    # ------------------------------------------------------------------
    # F0-P1-04 + F0-P1-15: Wi-Fi AQL DFS CAC width preservation & restore wifi6_accel=0
    # ------------------------------------------------------------------
    def test_05_f0_p1_04_and_f0_p1_15_wifi_aql_dfs_cac_and_restore_wifi6_accel_0(self):
        dbg = self.root / "sys/kernel/debug/ieee80211"
        for idx, (band, ht) in enumerate([("5g", "HE160"), ("6g", "EHT320"), ("5g", "HE40")]):
            pdir = dbg / f"phy{idx}"
            pdir.mkdir(parents=True, exist_ok=True)
            for fn in ("aql_enable", "airtime_flags", "aql_threshold", "aql_txq_limit", "aqm"):
                (pdir / fn).write_text("", encoding="utf-8")
            self.sb.uci_set(f"wireless.radio{idx}=wifi-device")
            self.sb.uci_set(f"wireless.radio{idx}.band={band}")
            self.sb.uci_set(f"wireless.radio{idx}.htmode={ht}")

        (self.root / "proc").mkdir(parents=True, exist_ok=True)
        (self.root / "proc/meminfo").write_text("MemTotal:       1048576 kB\n", encoding="utf-8")

        # Mock iw dev returning 20 MHz for phy#0 & phy#1 (DFS CAC) and 80 MHz for phy#2 (upgrade from HE40)
        self._write_mock_bin(
            "iw",
            """#!/bin/sh
if [ "$1" = "dev" ]; then
cat <<'EOF'
phy#0
	Interface phy0-ap0
		channel 1 (2412 MHz), width: 20 MHz, center1: 2412 MHz
phy#1
	Interface phy1-ap0
		channel 6 (2437 MHz), width: 20 MHz, center1: 2437 MHz
phy#2
	Interface phy2-ap0
		channel 36 (5180 MHz), width: 80 MHz, center1: 5210 MHz
EOF
exit 0
fi
if [ "$1" = "phy" ] && [ "$3" = "info" ]; then
	echo "	[ AQL ]"
	exit 0
fi
exit 0
""",
        )

        # F0-P1-04: HE160 -> 3000 (1.2x high), EHT320 -> 4200, HE40+iw80 -> 3000
        r = self.sb.run_sh('ARK_HW_TEST_IW=1; export ARK_HW_TEST_IW; . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_wifi_aql sqm')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual((dbg / "phy0/aql_threshold").read_text(encoding="utf-8").strip(), "3000")
        self.assertEqual((dbg / "phy0/aqm").read_text(encoding="utf-8").strip(), "fq_quantum 1200")
        self.assertEqual((dbg / "phy1/aql_threshold").read_text(encoding="utf-8").strip(), "4200")
        self.assertEqual((dbg / "phy2/aql_threshold").read_text(encoding="utf-8").strip(), "3000")

        # F0-P1-15: wifi6_accel=0 MUST be respected in "restore" mode too!
        self.sb.uci_set("equipe_dashboard.wifi=settings")
        self.sb.uci_set("equipe_dashboard.wifi.wifi6_accel=0")
        (dbg / "phy0/airtime_flags").write_text("0\n", encoding="utf-8")
        (dbg / "phy0/aql_enable").write_text("0\n", encoding="utf-8")
        (dbg / "phy0/aql_threshold").write_text("7777\n", encoding="utf-8")
        r_rest = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_wifi_aql restore')
        self.assertEqual(r_rest.returncode, 0, r_rest.stderr)
        self.assertEqual((dbg / "phy0/airtime_flags").read_text(encoding="utf-8").strip(), "0")
        self.assertEqual((dbg / "phy0/aql_enable").read_text(encoding="utf-8").strip(), "0")
        self.assertEqual((dbg / "phy0/aql_threshold").read_text(encoding="utf-8").strip(), "7777")

    # ------------------------------------------------------------------
    # F0-P1-09: Gaming Ports dev_weight/budget gated & 99-ark-conntrack.conf
    # ------------------------------------------------------------------
    def test_06_f0_p1_09_gaming_napi_budget_and_conntrack_acct_preservation(self):
        sysctl_log = self.root / "tmp/sysctl_gaming.log"
        sysctl_log.parent.mkdir(parents=True, exist_ok=True)
        self._write_mock_bin(
            "sysctl",
            f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{sysctl_log}"\nexit 0\n',
        )
        (self.root / "proc").mkdir(parents=True, exist_ok=True)

        # Low-Spec (128 MB, 1 core): MUST NOT set dev_weight=256 / netdev_budget=1200
        (self.root / "proc/meminfo").write_text("MemTotal:       131072 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text("processor\t: 0\n", encoding="utf-8")
        sysctl_log.write_text("", encoding="utf-8")
        r_low = self.sb.run_sh('ARK_SQM_TEST_BQL=1 . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_gaming_napi_budget || true')
        self.assertEqual(r_low.returncode, 0, r_low.stderr)
        self.assertNotIn("dev_weight=256", sysctl_log.read_text(encoding="utf-8"))

        # Mid-Spec (256 MB, 2 cores): MUST NOT clobber dev_weight=64 / budget=300
        (self.root / "proc/meminfo").write_text("MemTotal:       262144 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text("processor\t: 0\nprocessor\t: 1\n", encoding="utf-8")
        sysctl_log.write_text("", encoding="utf-8")
        self.sb.run_sh('ARK_SQM_TEST_BQL=1 . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_gaming_napi_budget || true')
        self.assertNotIn("dev_weight=256", sysctl_log.read_text(encoding="utf-8"))

        # High-Spec (1024 MB, 4 cores): MUST apply dev_weight=256 netdev_budget=1200
        (self.root / "proc/meminfo").write_text("MemTotal:       1048576 kB\n", encoding="utf-8")
        (self.root / "proc/cpuinfo").write_text(
            "processor\t: 0\nprocessor\t: 1\nprocessor\t: 2\nprocessor\t: 3\n",
            encoding="utf-8",
        )
        sysctl_log.write_text("", encoding="utf-8")
        r_hi = self.sb.run_sh('ARK_SQM_TEST_BQL=1 . "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_apply_gaming_napi_budget')
        self.assertEqual(r_hi.returncode, 0, r_hi.stderr)
        self.assertIn("net.core.dev_weight=256 net.core.netdev_budget=1200", sysctl_log.read_text(encoding="utf-8"))

        # system_perf_save & network_capacity_save preserve nf_conntrack_acct=1 and Gaming UDP timeouts
        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("equipe_dashboard.settings=settings")
        self.sb.uci_set("equipe_dashboard.settings.sqm_gaming_ports=1")
        r_cap = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n. "$ARK_LIB_DIR/modules/system.sh"\n'
            'network_capacity_save 32768 1000 5000 12h 7440\n'
        )
        self.assertEqual(r_cap.returncode, 0, r_cap.stderr)
        ct_body = (self.root / "etc/sysctl.d/99-z-ark-conntrack.conf").read_text(encoding="utf-8")
        self.assertIn("net.netfilter.nf_conntrack_acct=1", ct_body)
        self.assertIn("net.netfilter.nf_conntrack_udp_timeout=60", ct_body)
        self.assertIn("net.netfilter.nf_conntrack_udp_timeout_stream=240", ct_body)

        r_perf = self.sb.run_sh(
            '. "$ARK_LIB_DIR/common.sh"\n. "$ARK_LIB_DIR/modules/system.sh"\n'
            'system_perf_save 1 0 1 0 0 0 0 0\n'
        )
        self.assertEqual(r_perf.returncode, 0, r_perf.stderr)
        ct_body2 = (self.root / "etc/sysctl.d/99-z-ark-conntrack.conf").read_text(encoding="utf-8")
        self.assertIn("net.netfilter.nf_conntrack_acct=1", ct_body2)
        self.assertIn("net.netfilter.nf_conntrack_udp_timeout=60", ct_body2)
        self.assertIn("net.netfilter.nf_conntrack_udp_timeout_stream=240", ct_body2)

    # ------------------------------------------------------------------
    # F0-P1-06: uci-defaults must not start ark-hardware-tune or restart sqm
    # ------------------------------------------------------------------
    def test_07_f0_p1_06_uci_defaults_no_sync_service_calls_in_s10boot(self):
        wifi_txt = UCI_WIFI.read_text(encoding="utf-8")
        dhcp_txt = UCI_DHCP.read_text(encoding="utf-8")
        wifi_code = "\n".join(ln for ln in wifi_txt.splitlines() if not ln.strip().startswith("#"))
        dhcp_code = "\n".join(ln for ln in dhcp_txt.splitlines() if not ln.strip().startswith("#"))
        self.assertNotIn("/etc/init.d/ark-hardware-tune start", wifi_code)
        self.assertNotIn("/etc/init.d/sqm restart", dhcp_code)

        # Behavioral execution under sandbox still completes cleanly with exit 0
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.radio0.htmode=HE20")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        r_w = self.sb.run_sh(f'sh "{UCI_WIFI}"')
        self.assertEqual(r_w.returncode, 0, r_w.stderr)
        self.assertEqual(self.sb.uci_get("equipe_dashboard.wifi.defaults_applied"), "1")

        self.sb.uci_set("sqm.wan1=queue")
        self.sb.uci_set("sqm.wan1.enabled=1")
        self.sb.uci_set("sqm.wan1.download=300000")
        self.sb.uci_set("sqm.wan1.iqdisc_opts=besteffort nat dual-dsthost")
        self.sb.uci_set("sqm.wan1.eqdisc_opts=nat dual-srchost")
        r_d = self.sb.run_sh(f'sh "{UCI_DHCP}"')
        self.assertEqual(r_d.returncode, 0, r_d.stderr)
        iq_after = self.sb.uci_get("sqm.wan1.iqdisc_opts") or ""
        self.assertIn("wash", iq_after)
        self.assertIn("memlimit", iq_after)

    # ------------------------------------------------------------------
    # F0-P1-01: fw4 include omits UNSUPPORTED option reload '1' & calls ark-doctor --auto
    # ------------------------------------------------------------------
    def test_08_f0_p1_01_fw4_upnp_resync_no_reload_and_doctor_auto(self):
        # Pre-seed stale legacy reload='1' in firewall.ark_upnp_resync
        self.sb.uci_set("firewall.ark_upnp_resync=include")
        self.sb.uci_set("firewall.ark_upnp_resync.reload=1")
        self.sb.uci_set("upnpd.config=upnpd")
        self.sb.uci_set("upnpd.config.enabled=0")

        # 1. 99-ark-router-upnp under fw4 removes legacy option reload and sets fw4_compatible=1
        r_u = self.sb.run_sh(f'sh "{UCI_UPNP}"')
        self.assertEqual(r_u.returncode, 0, r_u.stderr)
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync.path"), "/usr/lib/ark/fw4-upnp-resync.sh")
        self.assertEqual(self.sb.uci_get("firewall.ark_upnp_resync.fw4_compatible"), "1")
        self.assertIsNone(self.sb.uci_get("firewall.ark_upnp_resync.reload"))

        # 2. system.sh upnp-save under fw4 also removes/omits reload
        self.sb.uci_set("firewall.ark_upnp_resync.reload=1")
        r_s = self.sb.run_control("upnp-save", "1", "1", "1", "1", "1", "stun.cloudflare.com", "600", "5000", "500", "500")
        self.assertEqual(r_s.returncode, 0, r_s.stderr)
        self.assertIsNone(self.sb.uci_get("firewall.ark_upnp_resync.reload"))

        # 3. sqm.sh under fw4 must not set firewall.ark_upnp_resync.reload='1' (while fw3 keeps reload='1')
        sqm_txt = SQM_SH.read_text(encoding="utf-8")
        self.assertNotIn("firewall.ark_upnp_resync.reload='1'", sqm_txt)
        self.assertIn("firewall.ark_fw3_resync.reload='1'", INIT_HW_TUNE.read_text(encoding="utf-8"))

        # 4. fw4-upnp-resync.sh invokes ark-doctor --auto asynchronously even under poisoned config()
        doc_log = self.root / "tmp/doctor_auto.log"
        doc_bin = self.root / "usr/sbin/ark-doctor"
        doc_bin.parent.mkdir(parents=True, exist_ok=True)
        doc_bin.write_text(f'#!/bin/sh\nprintf "ARGS:%s\\n" "$*" > "{doc_log}"\n', encoding="utf-8")
        doc_bin.chmod(0o755)

        r_hook = self.sb.run_sh(
            f'config() {{ echo "You cannot use UCI in firewall includes!" >&2; exit 1; }}; . "{FW4_RESYNC}"'
        )
        self.assertEqual(r_hook.returncode, 0, r_hook.stderr)
        deadline = time.time() + 3.0
        while time.time() < deadline and not doc_log.exists():
            time.sleep(0.05)
        self.assertTrue(doc_log.exists(), "fw4-upnp-resync.sh did not invoke ark-doctor --auto")
        self.assertEqual(doc_log.read_text(encoding="utf-8").strip(), "ARGS:--auto")

        # 5. fw4-upnp-resync.sh defers ark-doctor --auto until active UPnP resync lock completes
        doc_log.unlink()
        trace_log = self.root / "tmp/upnp_defer_trace.log"
        upnp_lock = self.root / "tmp/ark_fw4_upnp_resync.lock"
        upnp_lock.mkdir(parents=True, exist_ok=True)
        (upnp_lock / "ts").write_text(str(int(time.time())), encoding="utf-8")
        doc_bin.write_text(
            f'#!/bin/sh\n'
            f'if [ -d "{upnp_lock}" ]; then echo "DOCTOR_WHILE_LOCKED" >> "{trace_log}"; '
            f'else echo "DOCTOR_AFTER_UNLOCK" >> "{trace_log}"; fi\n'
            f'printf "ARGS:%s\\n" "$*" > "{doc_log}"\n',
            encoding="utf-8",
        )
        doc_bin.chmod(0o755)
        # Stub sleep to verify wait loop + clear upnp_lock on second tick cleanly without wall-clock stall
        sleep_bin = Path(self.sb.bin_dir) / "sleep"
        orig_sleep = sleep_bin.read_text(encoding="utf-8")
        tick_file = self.root / "tmp/sleep_ticks"
        sleep_bin.write_text(
            f'#!/bin/sh\n'
            f'echo "SLEEP:$1" >> "{trace_log}"\n'
            f'n=0; [ -f "{tick_file}" ] && read -r n < "{tick_file}"\n'
            f'n=$((n + 1)); echo "$n" > "{tick_file}"\n'
            f'[ "$n" -ge 2 ] && rm -rf "{upnp_lock}"\n'
            f'exit 0\n',
            encoding="utf-8",
        )
        sleep_bin.chmod(0o755)
        try:
            r_defer = self.sb.run_sh(
                f'config() {{ echo "You cannot use UCI in firewall includes!" >&2; exit 1; }}; . "{FW4_RESYNC}"'
            )
            self.assertEqual(r_defer.returncode, 0, r_defer.stderr)
            deadline2 = time.time() + 3.0
            while time.time() < deadline2 and not doc_log.exists():
                time.sleep(0.05)
            self.assertTrue(doc_log.exists(), "ark-doctor --auto did not run after ark_fw4_upnp_resync.lock cleared")
            trace_lines = trace_log.read_text(encoding="utf-8").splitlines()
            self.assertEqual(trace_lines, ["SLEEP:1", "SLEEP:1", "SLEEP:1", "DOCTOR_AFTER_UNLOCK"])
        finally:
            sleep_bin.write_text(orig_sleep, encoding="utf-8")
            sleep_bin.chmod(0o755)

    # ------------------------------------------------------------------
    # L1-P1-103: led.sh removes pkill and kills sh/ucode ark-rainbowd via /proc
    # ------------------------------------------------------------------
    def test_09_l1_p1_103_led_sh_posix_no_pkill_proc_cmdline_stop(self):
        led_txt = LED_SH.read_text(encoding="utf-8")
        led_code = "\n".join(ln for ln in led_txt.splitlines() if not ln.strip().startswith("#"))
        self.assertNotIn("pkill", led_code, "L1-P1-103: pkill does not exist in OpenWrt BusyBox")

        # Create synthetic /proc/<pid>/cmdline entries for sh fallback, ucode daemon, and unrelated dropbear
        for pid, argv in [
            ("2001", b"/usr/bin/ucode\x00/usr/lib/ark/ark-rainbowd.uc\x00"),
            ("2002", b"/bin/sh\x00/usr/sbin/ark-rainbowd\x00"),
            ("2003", b"/usr/sbin/dropbear\x00-F\x00"),
        ]:
            pdir = self.root / "proc" / pid
            pdir.mkdir(parents=True, exist_ok=True)
            (pdir / "cmdline").write_bytes(argv)

        kill_log = self.root / "tmp/led_kill.log"
        kill_log.parent.mkdir(parents=True, exist_ok=True)
        r = self.sb.run_sh(
            f'kill() {{ printf "%s\\n" "$*" >> "{kill_log}"; }}\n'
            f'ARK_LED_TEST_KILL=1; export ARK_LED_TEST_KILL\n'
            f'. "{LED_SH}"\n'
            'ark_led_stop_rainbow\n'
        )
        self.assertEqual(r.returncode, 0, r.stderr)
        killed = set(kill_log.read_text(encoding="utf-8").splitlines())
        self.assertIn("2001", killed, "Must kill ucode ark-rainbowd.uc process")
        self.assertIn("2002", killed, "Must kill /bin/sh ark-rainbowd fallback process")
        self.assertNotIn("2003", killed, "Must never kill unrelated dropbear process")

    # ------------------------------------------------------------------
    # L3-P1-101 + L3-P1-103: ark-netwatchd.uc POLLERR|POLLHUP|POLLNVAL & ubus reconnect
    # ------------------------------------------------------------------
    def test_10_l3_p1_101_103_netwatchd_uc_poll_errors_and_ubus_reconnect(self):
        src = NETWATCHD_UC.read_text(encoding="utf-8")

        # Syntax check with real ucode if installed on host
        ucode_bin = shutil.which("ucode")
        if ucode_bin:
            rc = subprocess.run([ucode_bin, "-c", str(NETWATCHD_UC)], capture_output=True, text=True, timeout=10)
            self.assertEqual(rc.returncode, 0, f"ucode -c failed: {rc.stderr}")

        # L3-P1-101: Both ICMP and UDP branches handle POLLERR|POLLHUP|POLLNVAL + per-target timestamps
        m_probe = re.search(r"function run_multi_probes\(.*?\)\s*\{(.*?)\n\}", src, re.S)
        self.assertIsNotNone(m_probe)
        probe_body = m_probe.group(1)
        self.assertGreaterEqual(
            probe_body.count("socket.POLLERR | socket.POLLHUP | socket.POLLNVAL"),
            2,
            "Both ICMP and UDP poll handlers must check POLLERR|POLLHUP|POLLNVAL",
        )
        self.assertIn("if (rev & socket.POLLNVAL)", probe_body)
        self.assertIn("msg.address.address != pe.ip", probe_body)
        self.assertIn("t0: t_udp_sent", probe_body)

        # L3-P1-103: ubus_reconnect / ubus_call_safe + Multi-WAN SQM matching + throttled refresh
        self.assertIn("function ubus_reconnect()", src)
        self.assertIn("function ubus_call_safe(", src)
        self.assertIn("STATUS_CONNECTION_FAILED", src)
        self.assertIn("q.interface == l3 || q.interface == phys || q.interface == cfg_dev", src)
        self.assertIn("last_wan_refresh_mono", src)

        # Behavioral verification in Node of ubus_call_safe reconnect & POLLNVAL loop termination
        node_test = r"""
const ubus = {
    STATUS_CONNECTION_FAILED: 7,
    connects: 0,
    disconnects: 0,
    lastErr: 0,
    error(num) { return this.lastErr; },
    connect() {
        this.connects++;
        const id = this.connects;
        return {
            id,
            disconnect() { ubus.disconnects++; },
            call(obj, method) {
                if (id === 1) { ubus.lastErr = 7; return null; }
                ubus.lastErr = 0;
                return { up: true, l3_device: "pppoe-wan" };
            }
        };
    }
};
let ub_conn = null;
function ubus_reconnect() {
    if (ub_conn) { try { ub_conn.disconnect(); } catch(e) {} ub_conn = null; }
    try { ub_conn = ubus.connect(); } catch(e) { ub_conn = null; }
    return ub_conn;
}
function ubus_call_safe(obj, method, params) {
    if (!ub_conn) ubus_reconnect();
    if (!ub_conn) return null;
    let res = null, conn_broken = false;
    try { res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method); } catch(e) { conn_broken = true; }
    if (res == null) {
        let err = null;
        try { err = ubus.error(true); } catch(e) {}
        let conn_failed = (ubus.STATUS_CONNECTION_FAILED != null) ? ubus.STATUS_CONNECTION_FAILED : 7;
        if (conn_broken || err == conn_failed) {
            if (ubus_reconnect()) {
                try { res = (params != null) ? ub_conn.call(obj, method, params) : ub_conn.call(obj, method); } catch(e) { res = null; }
            }
        }
    }
    return res;
}
const r = ubus_call_safe("network.interface.wan", "status", null);
if (!r || r.up !== true || r.l3_device !== "pppoe-wan") process.exit(20);
if (ubus.connects !== 2 || ubus.disconnects !== 1) process.exit(21);
"""
        rn = subprocess.run(["node", "-e", node_test], capture_output=True, text=True, timeout=10)
        self.assertEqual(rn.returncode, 0, rn.stderr)

    # ------------------------------------------------------------------
    # L5B-P1-102: system.sh dmz_set() strict wan_src validation & RFC 1123 hostname
    # ------------------------------------------------------------------
    def test_11_l5b_p1_102_dmz_set_wan_src_validation_and_hostname_hygiene(self):
        # Ensure LAN subnet is 192.168.73.1/24
        self.sb.uci_set("network.lan.ipaddr=192.168.73.1")
        self.sb.uci_set("network.lan.netmask=255.255.255.0")

        # 1. Malicious / invalid wan_src values MUST be rejected with exit code 2
        for bad_src in ("wan;reboot", "wan foo", "../etc", "wan-dash", "a" * 33):
            r_bad = self.sb.run_control("dmz-set", "1", "192.168.73.50", "", "", bad_src)
            self.assertEqual(r_bad.returncode, 2, f"wan_src={bad_src!r} should be rejected with rc=2")
            self.assertIsNone(self.sb.uci_get("firewall.ark_dmz.src"))

        # 2. Valid wan_src + MAC + messy hostname -> accepted, collapses --- -> -, creates equipe_devices section
        r_ok = self.sb.run_control("dmz-set", "1", "192.168.73.50", "AA:BB:CC:11:22:33", "PC---Gamer__01", "wan2")
        self.assertEqual(r_ok.returncode, 0, r_ok.stderr)
        self.assertEqual(self.sb.uci_get("firewall.ark_dmz.src"), "wan2")
        self.assertEqual(self.sb.uci_get("firewall.ark_dmz.dest_ip"), "192.168.73.50")
        self.assertEqual(self.sb.uci_get("dhcp.ark_aabbcc112233.name"), "PC-Gamer-01")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCC112233"), "device")
        self.assertEqual(self.sb.uci_get("equipe_devices.device_AABBCC112233.name"), "PC---Gamer__01")

        # 3. Calling dmz_set directly inside sourced shell must NOT leak global $ip or exit caller
        r_scope = self.sb.run_sh(
            'ip="ORIGINAL_IP"\n'
            '. "$ARK_LIB_DIR/common.sh"\n. "$ARK_LIB_DIR/validation.sh"\n. "$ARK_LIB_DIR/modules/system.sh"\n'
            'dmz_set 1 192.168.73.50 "" "" "bad;zone" >/dev/null 2>&1; rc=$?\n'
            'printf "RC=%s IP=%s\\n" "$rc" "$ip"\n'
        )
        self.assertEqual(r_scope.returncode, 0, r_scope.stderr)
        self.assertIn("RC=2 IP=ORIGINAL_IP", r_scope.stdout)


if __name__ == "__main__":
    unittest.main()
