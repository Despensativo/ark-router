#!/usr/bin/env python3
"""
ARK Router Automated Test Suite - NetWatch (ICMP/UDP Stability, Jitter & Outage Forensics)
"""
import json
import os
import re
import subprocess
import time
import unittest

from test_harness import RouterSandbox, _CACHED_CONTROL_SCRIPT


class TestNetwatch(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()

    def tearDown(self):
        self.sb.cleanup()

    def _run_nw(self, *args, env_vars=None):
        env_prefix = ""
        if env_vars:
            env_prefix = " ".join(f"{k}='{v}'" for k, v in env_vars.items()) + " "
        quoted_args = " ".join(f"'{a}'" for a in args)
        return self.sb.run_sh(f'{env_prefix}/bin/sh "{_CACHED_CONTROL_SCRIPT}" {quoted_args}')

    def _write_mock_env(self, gw_ip="192.168.18.1", rx_bytes=1000000, tx_bytes=200000,
                        carrier=1, carrier_changes=0, crc_errors=0, wan_ip="198.51.100.2",
                        wan_uptime=300, sqm_dl=0, sqm_ul=0, l3_dev="eth1", phys_dev="eth1"):
        p = os.path.join(self.sb.temp_dir, "tmp", "ark_netwatch_mock_env.sh")
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "w", encoding="utf-8") as f:
            f.write(
                f'nw_wan_iface="wan"\n'
                f'nw_l3_dev="{l3_dev}"\n'
                f'nw_phys_dev="{phys_dev}"\n'
                f'nw_wan_ip="{wan_ip}"\n'
                f'nw_wan_uptime="{wan_uptime}"\n'
                f'nw_gw_ip="{gw_ip}"\n'
                f'nw_rx_bytes="{rx_bytes}"\n'
                f'nw_tx_bytes="{tx_bytes}"\n'
                f'nw_carrier="{carrier}"\n'
                f'nw_carrier_changes="{carrier_changes}"\n'
                f'nw_rx_crc_errors="{crc_errors}"\n'
                f'nw_link_speed="1000"\n'
                f'nw_sqm_dl_kbps="{sqm_dl}"\n'
                f'nw_sqm_ul_kbps="{sqm_ul}"\n'
            )

    def _write_probe_mocks(self, icmp_map, udp_map, trace_text="Último salto responsivo até 1.1.1.1: salto 4 (200.160.2.1)"):
        icmp_p = os.path.join(self.sb.temp_dir, "tmp", "ark_mock_icmp_probe")
        udp_p = os.path.join(self.sb.temp_dir, "tmp", "ark_mock_udp_probe")
        tr_p = os.path.join(self.sb.temp_dir, "tmp", "ark_mock_traceroute")
        os.makedirs(os.path.dirname(icmp_p), exist_ok=True)

        icmp_cases = "\n".join(f'  "{k}") echo "{v}" ;;' for k, v in icmp_map.items())
        with open(icmp_p, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\ncase "$1" in\n{icmp_cases}\n  *) echo "OK|10.0|64" ;;\nesac\n')
        os.chmod(icmp_p, 0o755)

        udp_cases = "\n".join(f'  "{k}") echo "{v}" ;;' for k, v in udp_map.items())
        with open(udp_p, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\ncase "$1:$2" in\n{udp_cases}\n  *) echo "OK|11.0|OK" ;;\nesac\n')
        os.chmod(udp_p, 0o755)

        with open(tr_p, "w", encoding="utf-8") as f:
            f.write(f'#!/bin/sh\necho "{trace_text}"\n')
        os.chmod(tr_p, 0o755)

    def test_01_default_config_initialization(self):
        res = self._run_nw("netwatch-status")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertIn("1.1.1.1|Cloudflare|both|53", data["targets_raw"])
        self.assertIn("8.8.8.8|Google DNS|both|53", data["targets_raw"])
        self.assertTrue(data["auto_gateway"])
        self.assertFalse(data["running"])

    def test_02_hardware_storage_tiers_and_usb(self):
        # 128 MB RAM -> compact, zero files in /etc/ark_netwatch
        self._write_mock_env()
        self._write_probe_mocks({"1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117", "192.168.18.1": "OK|0.8|64"}, {})
        res = self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_MEM_KB": "131072", "ARK_NETWATCH_OVERLAY_KB": "3500"})
        self.assertEqual(res.returncode, 0, res.stderr)
        d128 = json.loads(res.stdout)
        self.assertEqual(d128["hardware"]["tier"], "compact")
        self.assertFalse(d128["hardware"]["can_persist"])
        self.assertEqual(d128["hardware"]["events_max"], 200)
        self._run_nw("netwatch-flush", env_vars={"ARK_NETWATCH_MEM_KB": "131072", "ARK_NETWATCH_OVERLAY_KB": "3500"})
        self.assertFalse(os.path.exists(os.path.join(self.sb.temp_dir, "etc", "ark_netwatch", "snapshot.tar.gz")))

        # 256 MB RAM -> mid
        res = self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_MEM_KB": "262144", "ARK_NETWATCH_OVERLAY_KB": "8192"})
        d256 = json.loads(res.stdout)
        self.assertEqual(d256["hardware"]["tier"], "mid")
        self.assertTrue(d256["hardware"]["can_persist"])

        # 512+ MB RAM -> high & flush creates snapshot
        res = self._run_nw("netwatch-flush", env_vars={"ARK_NETWATCH_MEM_KB": "524288", "ARK_NETWATCH_OVERLAY_KB": "20480"})
        self.assertEqual(res.returncode, 0)
        self.assertTrue(os.path.isfile(os.path.join(self.sb.temp_dir, "etc", "ark_netwatch", "snapshot.tar.gz")))

        # USB external mount -> usb tier
        usb_dir = os.path.join(self.sb.temp_dir, "mnt", "sda1")
        os.makedirs(usb_dir, exist_ok=True)
        res = self._run_nw("netwatch-flush", env_vars={"ARK_NETWATCH_MEM_KB": "131072", "ARK_NETWATCH_OVERLAY_KB": "3500", "ARK_NETWATCH_USB_DIR": usb_dir})
        self.assertEqual(res.returncode, 0)
        self.assertTrue(os.path.isfile(os.path.join(usb_dir, "ark-netwatch", "snapshot.tar.gz")))

    def test_03_timed_modes_seconds_hours_continuous(self):
        self._write_mock_env()
        self._write_probe_mocks({"1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|10.0|117", "192.168.18.1": "OK|0.8|64"}, {})

        # Start 30 seconds mode at t=1000
        res = self._run_nw("netwatch-start", "seconds", "30", "2", "wan", env_vars={"ARK_NETWATCH_NOW_EPOCH": "1000"})
        self.assertEqual(res.returncode, 0, res.stderr)
        st = json.loads(res.stdout)
        self.assertTrue(st["running"])
        self.assertEqual(st["mode"], "seconds")
        self.assertEqual(st["stop_at"], 1030)
        self.assertEqual(st["remaining_sec"], 30)

        # At t=1030, next tick automatically stops and marks completed
        res = self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "1030"})
        st_end = json.loads(res.stdout)
        self.assertFalse(st_end["running"])
        self.assertTrue(st_end["completed"])
        self.assertEqual(self.sb.uci_get("equipe_dashboard.netwatch.enabled"), "0")

        # Hours mode -> +2h = +7200s
        res = self._run_nw("netwatch-start", "hours", "2", "5", "wan", env_vars={"ARK_NETWATCH_NOW_EPOCH": "2000"})
        st_hr = json.loads(res.stdout)
        self.assertEqual(st_hr["stop_at"], 9200)
        self.assertEqual(st_hr["remaining_sec"], 7200)

        # Continuous mode -> stop_at=0
        res = self._run_nw("netwatch-start", "continuous", "60", "2", "wan", env_vars={"ARK_NETWATCH_NOW_EPOCH": "3000"})
        st_cont = json.loads(res.stdout)
        self.assertEqual(st_cont["stop_at"], 0)
        self.assertTrue(st_cont["running"])

    def test_04_forensic_root_cause_classifier(self):
        self._write_mock_env()
        # Configure 3rd custom target
        res = self._run_nw(
            "netwatch-config-set",
            "targets=1.1.1.1|Cloudflare|both|53;8.8.8.8|Google DNS|both|53;203.0.113.50|Game Server|both|9999",
            "interval_sec=2"
        )
        self.assertEqual(res.returncode, 0, res.stderr)

        # Case A: ISP_OUTAGE (Gateway OK, both anchors down)
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0", "203.0.113.50": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT", "203.0.113.50:9999": "DOWN|0|TIMEOUT"}
        )
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "5000"}).stdout)
        self.assertEqual(st["verdict"]["code"], "ISP_OUTAGE")

        # Case B: ONT_GATEWAY_DOWN (Gateway + anchors down)
        self._write_probe_mocks(
            {"192.168.18.1": "DOWN|0|0", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0", "203.0.113.50": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT", "203.0.113.50:9999": "DOWN|0|TIMEOUT"}
        )
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "5002"}).stdout)
        self.assertEqual(st["verdict"]["code"], "ONT_GATEWAY_DOWN")

        # Case C: TARGET_ONLY (1.1.1.1 & 8.8.8.8 healthy, Game Server down)
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117", "203.0.113.50": "DOWN|0|0"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK", "203.0.113.50:9999": "DOWN|0|TIMEOUT"}
        )
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "5004"}).stdout)
        self.assertEqual(st["verdict"]["code"], "TARGET_ONLY")

        # Case D: UDP_THROTTLE_CGNAT (ICMP OK, UDP timeout on 1.1.1.1)
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117", "203.0.113.50": "OK|22.0|54"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "OK|12.0|OK", "203.0.113.50:9999": "OK|24.0|OK"}
        )
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "5006"}).stdout)
        self.assertEqual(st["verdict"]["code"], "UDP_THROTTLE_CGNAT")

        # Case E: LOCAL_BUFFERBLOAT (WAN saturated + high latency)
        self._write_mock_env(rx_bytes=1000000, sqm_dl=100000, sqm_ul=50000)
        self._write_probe_mocks(
            {"192.168.18.1": "OK|1.0|64", "1.1.1.1": "OK|160.0|58", "8.8.8.8": "OK|155.0|117", "203.0.113.50": "OK|170.0|54"},
            {"1.1.1.1:53": "OK|165.0|OK", "8.8.8.8:53": "OK|160.0|OK", "203.0.113.50:9999": "OK|175.0|OK"}
        )
        # Baseline WAN counters at t=6000 then +25MB in 2s = 100Mbps (100% of 100Mbps SQM)
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "6000"})
        self._write_mock_env(rx_bytes=26000000, sqm_dl=100000, sqm_ul=50000)
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "6002"}).stdout)
        self.assertEqual(st["verdict"]["code"], "LOCAL_BUFFERBLOAT")

        # Case F: ROUTE_SHIFT (TTL changes from 117 to 112 during latency spike)
        self._write_mock_env(rx_bytes=26000000, sqm_dl=100000, sqm_ul=50000)
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|10.0|58", "8.8.8.8": "OK|130.0|112", "203.0.113.50": "OK|22.0|54"},
            {"1.1.1.1:53": "OK|11.0|OK", "8.8.8.8:53": "OK|132.0|OK", "203.0.113.50:9999": "OK|23.0|OK"}
        )
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "6010"}).stdout)
        self.assertEqual(st["verdict"]["code"], "ROUTE_SHIFT")
        g8 = [t for t in st["targets"] if t["host"] == "8.8.8.8"][0]
        self.assertGreaterEqual(g8["ttl_shifts"], 1)

    def test_05_jitter_burst_export_and_clear(self):
        self._write_mock_env()
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|10.0|58", "8.8.8.8": "OK|12.0|117"}, {})
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7000"})

        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|42.0|58", "8.8.8.8": "OK|14.0|117"}, {})
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7002"})

        # Two consecutive losses -> max_gap_sec = 4s
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0"},
                                {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT"})
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7004"})
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7006"})

        # Recover to close incident
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|10.0|58", "8.8.8.8": "OK|12.0|117"}, {})
        st = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7008"}).stdout)
        cf = [t for t in st["targets"] if t["host"] == "1.1.1.1"][0]
        self.assertGreater(cf["jitter_ms"], 0.0)
        self.assertGreaterEqual(cf["max_gap_sec"], 2)
        self.assertGreaterEqual(st["summary"]["total_incidents"], 1)

        # History & Export
        hist = json.loads(self._run_nw("netwatch-history", "1h", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7010"}).stdout)
        self.assertGreaterEqual(len(hist["points"]), 5)
        exp = self._run_nw("netwatch-export", env_vars={"ARK_NETWATCH_NOW_EPOCH": "7010"})
        self.assertEqual(exp.returncode, 0)
        self.assertIn("ISP_OUTAGE", exp.stdout)

        # Clear
        st_clr = json.loads(self._run_nw("netwatch-clear").stdout)
        self.assertEqual(st_clr["summary"]["total_samples"], 0)
        self.assertEqual(st_clr["summary"]["total_incidents"], 0)

    def test_08_fixed_1s_probemode_and_loss_preserving_history(self):
        self._write_mock_env()
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|5.1|59", "8.8.8.8": "OK|15.2|117"}, {})

        # Pre-populate status.json via clear, then ensure netwatch-config-set updates it immediately
        self._run_nw("netwatch-clear")
        st = json.loads(self._run_nw("netwatch-config-set", "interval_sec=5", "probe_mode=icmp").stdout)
        self.assertEqual(st["interval_sec"], 1)
        self.assertEqual(st["probe_mode"], "icmp")

        probe = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "8000"}).stdout)
        self.assertEqual(probe["probe_mode"], "icmp")
        for tgt in probe["targets"]:
            self.assertEqual(tgt["proto"], "icmp")
            self.assertEqual(tgt["udp_detail"], "SKIP")

        # 400-row 1s series (>180 bucket threshold) with two 1s drops 93s apart -> both must survive downsampling!
        ram_dir = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch")
        os.makedirs(ram_dir, exist_ok=True)
        fine_path = os.path.join(ram_dir, "fine.csv")
        base_ts = 10000
        drop_offsets = {150, 243}  # 243 - 150 = 93s apart
        with open(fine_path, "w", encoding="utf-8") as f:
            for off in range(400):
                ts = base_ts + off
                if off in drop_offsets:
                    f.write(f"{ts},ISP_OUTAGE,0,0,0.4,100,0\n")
                else:
                    f.write(f"{ts},HEALTHY,5.2,12.0,0.2,0,15.3\n")

        hist = json.loads(self._run_nw("netwatch-history", "1h", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(base_ts + 401)}).stdout)
        pts = hist["points"]
        self.assertEqual(len(pts), 120)
        drops = [p for p in pts if p.get("drops", 0) >= 1 and p["loss_pct"] > 0]
        self.assertEqual(len(drops), 2, f"Expected both 1s drops preserved after bucketing, got {drops}")
        self.assertEqual(drops[1]["ts"] - drops[0]["ts"], 93)
        self.assertTrue(any(p.get("icmp2_ms", 0) > 10 for p in pts))

    def test_09_frontend_tx_classifier_marks_netwatch_readonly(self):
        fmt_js = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "src", "core", "formatters.js"))
        with open(fmt_js, "r", encoding="utf-8") as f:
            src = f.read()
        script = src + """
const roActs = [
  'netwatch-status', 'netwatch-history', 'netwatch-export', 'netwatch-probe-once'
];
for (const a of roActs) {
  const res = classifyArkMutation('/usr/sbin/equipe-dashboard-control', [a]);
  if (!res || res.readOnly !== true) {
    throw new Error('Expected readOnly=true for ' + a + ', got ' + JSON.stringify(res));
  }
}
// NW-06: mutating netwatch actions must NOT be classified as readOnly
const mutActs = [
  'netwatch-start', 'netwatch-stop', 'netwatch-clear',
  'netwatch-config-set', 'netwatch-flush', 'sqm-enable'
];
for (const a of mutActs) {
  const mutRes = classifyArkMutation('/usr/sbin/equipe-dashboard-control', [a]);
  if (!mutRes || mutRes.readOnly !== false) {
    throw new Error('Expected readOnly=false for ' + a + ', got ' + JSON.stringify(mutRes));
  }
}
console.log('NETWATCH_RO_OK');
"""
        proc = subprocess.run(["node", "-e", script], capture_output=True, text=True, check=False)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("NETWATCH_RO_OK", proc.stdout)

    def test_10_multiscale_minute_rollup_and_fixed_slots(self):
        # Verify _netwatch_append_minute computes true loss (~1.7% for 1 drop in 60s), NOT 100%
        ram_dir = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch")
        os.makedirs(ram_dir, exist_ok=True)
        nw_sh = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "root", "usr", "lib", "ark", "modules", "netwatch.sh"))
        sh_cmd = (
            f'ARK_ROOT="{self.sb.temp_dir}" . "{nw_sh}"; '
            'i=0; while [ $i -lt 59 ]; do '
            '_netwatch_append_minute "' + ram_dir + '" 10080 $((12000 + i)) "HEALTHY" "5.0" "12.0" "0.3" "0" "15.0"; '
            'i=$((i + 1)); done; '
            '_netwatch_append_minute "' + ram_dir + '" 10080 12059 "ISP_OUTAGE" "0" "0" "0.6" "100" "0"'
        )
        res = self.sb.run_sh(sh_cmd)
        self.assertEqual(res.returncode, 0, res.stderr)
        min_csv = os.path.join(ram_dir, "minute.csv")
        with open(min_csv, "r", encoding="utf-8") as f:
            row = f.read().strip().split(",")
        self.assertEqual(len(row), 9, f"Expected 9-column minute.csv, got {row}")
        self.assertEqual(row[1], "ISP_OUTAGE")
        self.assertAlmostEqual(float(row[5]), 1.7, delta=0.2)
        self.assertAlmostEqual(float(row[6]), 15.0, delta=0.2)
        self.assertEqual(int(row[7]), 60)
        self.assertEqual(int(row[8]), 1)

        # Verify 1h, 6h, 24h return fixed 120-slot grids with NO_DATA prefix + accurate drops
        for win, expected_sec in [("1h", 3600), ("6h", 21600), ("24h", 86400)]:
            h = json.loads(self._run_nw("netwatch-history", win, env_vars={"ARK_NETWATCH_NOW_EPOCH": "12059"}).stdout)
            self.assertEqual(h["window_sec"], expected_sec)
            self.assertEqual(len(h["points"]), 120)
            no_data = [p for p in h["points"] if p["code"] == "NO_DATA"]
            active = [p for p in h["points"] if p["code"] != "NO_DATA"]
            self.assertGreater(len(no_data), 100)
            self.assertEqual(len(active), 1)
            self.assertEqual(active[0]["samples"], 60)
            self.assertEqual(active[0]["drops"], 1)
            self.assertLess(active[0]["loss_pct"], 5.0)
            self.assertAlmostEqual(active[0]["icmp2_ms"], 15.0, delta=0.2)

    def test_06_input_validation_and_injection_rejection(self):
        bad_targets = [
            "targets=1.1.1.1;rm -rf /|Evil|both|53",
            "targets=$(id)|Evil|both|53",
            "targets=1.1.1.1|Ok|both|99999",
            "targets=" + ";".join(f"1.1.1.{i}|T{i}|icmp|53" for i in range(1, 10)),
        ]
        for expr in bad_targets:
            res = self._run_nw("netwatch-config-set", expr)
            self.assertNotEqual(res.returncode, 0, f"Accepted invalid input: {expr}")

        res_bad_mode = self._run_nw("netwatch-config-set", "mode=invalid")
        self.assertNotEqual(res_bad_mode.returncode, 0)

    def test_07_readonly_nonblocking_with_mutation_lock(self):
        lock_dir = os.path.join(self.sb.temp_dir, "tmp", "ark_mutation.lock")
        os.makedirs(lock_dir, exist_ok=True)
        # Spawn a live sleep process as lock owner
        proc = subprocess.Popen(["sleep", "5"])
        try:
            with open(os.path.join(lock_dir, "pid"), "w", encoding="utf-8") as f:
                f.write(str(proc.pid))
            t0 = time.time()
            res_st = self._run_nw("netwatch-status")
            res_hi = self._run_nw("netwatch-history", "1h")
            elapsed = time.time() - t0
            self.assertEqual(res_st.returncode, 0, res_st.stderr)
            self.assertEqual(res_hi.returncode, 0, res_hi.stderr)
            self.assertLess(elapsed, 4.0)
        finally:
            proc.terminate()
            proc.wait(timeout=3)

    def test_11_export_csv_frontend_uses_window_url(self):
        import re
        import zipfile
        import xml.etree.ElementTree as ET

        nw_js = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "src", "modules", "netwatch.js"))
        with open(nw_js, "r", encoding="utf-8") as f:
            src = f.read()
        self.assertIsNone(re.search(r"(?<![A-Za-z0-9_])L\.createObjectURL\b", src))
        self.assertIsNone(re.search(r"(?<![A-Za-z0-9_])L\.revokeObjectURL\b", src))
        self.assertIn("window.URL || window.webkitURL", src)

        xlsx_out = os.path.join(self.sb.temp_dir, "tmp", "netwatch_test.xlsx")
        os.makedirs(os.path.dirname(xlsx_out), exist_ok=True)

        node_script = """
const fsMod = require('fs');
const src = fsMod.readFileSync(process.argv[1], 'utf8');
const outPath = process.argv[2];
const parseStart = src.indexOf('_netwatchParseTargets: function(raw)');
const parseEnd = src.indexOf('\\t_netwatchSerializeTargets: function(list)', parseStart);
const exportStart = src.indexOf('_netwatchParseCsvLine: function(line)');
const exportEnd = src.indexOf('\\topenNetwatchConfigModal: function()', exportStart);
const methodSrc = src.slice(parseStart, parseEnd).trim() + '\\n' + src.slice(exportStart, exportEnd).trim().replace(/,\\s*$/, '');

const sampleCsv = [
  '# ARK Router NetWatch Forensic Export (2026-11-30 16:25:00)',
  '# === INCIDENTES DE QUEDA E OSCILACAO (ultimos 2 de 10) ===',
  'inicio_epoch,fim_epoch,inicio_hora,fim_hora,duracao_seg,codigo,alvos_afetados,protocolo,perda_pct,pico_ms,jitter_ms,trafego_wan,diagnostico,traceroute',
  '1796065000,1796065003,16:16:40,16:16:43,3,ISP_OUTAGE,"Cloudflare, Google DNS",BOTH,100,1.2,0.9,"↓0.1 / ↑0.2 Mbps","Queda ""ISP"" externa","Salto 4"',
  '1796065100,1796065105,16:18:20,16:18:25,5,TARGET_ONLY,"Game Server",UDP,50,22.4,1.1,"↓1.0 / ↑0.5 Mbps","Alvo isolado","Salto 8"',
  '# === SERIE TEMPORAL RECENTE (ultimos 3 de 30) ===',
  'epoch,hora,estado,icmp_ms,icmp2_ms,udp_ms,jitter_ms,perda_pct',
  '1796065000,16:16:40,HEALTHY,5.1,0,12.0,0.2,0',
  '1796065001,16:16:41,ISP_OUTAGE,0,19.4,0,0.4,100',
  '1796065100,16:18:20,HEALTHY,5.8,21.2,14.1,0.3,0'
].join('\\n') + '\\n';

async function runCase(useWebkit) {
  let createdBlob = null;
  let revokedUrl = null;
  let clicked = false;
  let removed = false;
  let anchor = null;
  const notes = [];
  const timeouts = [];
  const api = {
    createObjectURL: (b) => { createdBlob = b; return 'blob:ark-test-1'; },
    revokeObjectURL: (u) => { revokedUrl = u; }
  };
  global.L = {};
  global.Blob = function(parts, opts) { this.parts = parts; this.type = opts && opts.type; };
  global.window = {
    URL: useWebkit ? undefined : api,
    webkitURL: useWebkit ? api : undefined,
    setTimeout: (fn, ms) => { timeouts.push({ fn, ms }); return 1; }
  };
  global.document = {
    createElement: (tag) => {
      anchor = { tag, href: '', download: '', click: () => { clicked = true; } };
      return anchor;
    },
    body: {
      appendChild: () => {},
      removeChild: (el) => { if (el === anchor) removed = true; }
    }
  };
  global.fs = {
    exec: () => Promise.resolve({ stdout: sampleCsv })
  };
  global.E = (tag, attrs, children) => ({ tag, attrs, children });
  global.ui = {
    addNotification: (_t, content, level) => { notes.push({ level, content }); }
  };
  const obj = eval('({' + methodSrc + '})');
  obj._netwatchLastStatus = {
    targets_raw: '1.1.1.1|Cloudflare|both|53;8.8.8.8|Google DNS|both|53',
    verdict: { code: 'HEALTHY' },
    summary: { worst_gap_sec: 5, avg_jitter_ms: 0.7 }
  };
  const btn = { disabled: false };
  await obj._netwatchExportCsv(btn);
  if (btn.disabled !== false) throw new Error('Button stayed disabled');
  if (!createdBlob || createdBlob.type !== 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet') {
    throw new Error('Bad XLSX MIME: ' + (createdBlob && createdBlob.type));
  }
  if (!anchor || !/^ark-netwatch-relatorio-.*\\.xlsx$/.test(anchor.download) || anchor.href !== 'blob:ark-test-1') {
    throw new Error('Bad anchor: ' + JSON.stringify(anchor));
  }
  if (!clicked || !removed) throw new Error('Anchor not clicked/removed');
  if (!notes.length || notes[0].level !== 'info') throw new Error('Expected info notification: ' + JSON.stringify(notes));
  if (!timeouts.length) throw new Error('Expected revoke timeout');
  timeouts[0].fn();
  if (revokedUrl !== 'blob:ark-test-1') throw new Error('URL not revoked');
  if (!useWebkit) {
    fsMod.writeFileSync(outPath, Buffer.from(createdBlob.parts[0]));
  }
}

(async () => {
  await runCase(false);
  await runCase(true);
  console.log('EXPORT_FRONTEND_OK');
})().catch((e) => { console.error(e); process.exit(1); });
"""
        proc = subprocess.run(["node", "-e", node_script, nw_js, xlsx_out], capture_output=True, text=True, check=False)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("EXPORT_FRONTEND_OK", proc.stdout)

        expected_entries = {
            "[Content_Types].xml",
            "_rels/.rels",
            "xl/workbook.xml",
            "xl/_rels/workbook.xml.rels",
            "xl/styles.xml",
            "xl/worksheets/sheet1.xml",
            "xl/worksheets/sheet2.xml",
            "xl/worksheets/sheet3.xml",
        }
        with zipfile.ZipFile(xlsx_out, "r") as zf:
            self.assertIsNone(zf.testzip(), "Corrupt ZIP CRC in generated .xlsx")
            self.assertEqual(set(zf.namelist()), expected_entries)
            for name in expected_entries:
                ET.fromstring(zf.read(name))

            wb = ET.fromstring(zf.read("xl/workbook.xml"))
            ns = {"s": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
            sheet_names = [el.attrib["name"] for el in wb.findall(".//s:sheet", ns)]
            self.assertEqual(sheet_names, ["Resumo", "Incidentes", "Série Temporal"])

            for sname in ("xl/worksheets/sheet1.xml", "xl/worksheets/sheet2.xml", "xl/worksheets/sheet3.xml"):
                root = ET.fromstring(zf.read(sname))
                tags = [ch.tag.split("}")[-1] for ch in root]
                self.assertIn("sheetData", tags)
                if "autoFilter" in tags:
                    self.assertGreater(tags.index("autoFilter"), tags.index("sheetData"))
                if "mergeCells" in tags:
                    self.assertGreater(tags.index("mergeCells"), tags.index("sheetData"))

            s2_xml = zf.read("xl/worksheets/sheet2.xml").decode("utf-8")
            self.assertIn('Queda &quot;ISP&quot; externa', s2_xml)
            self.assertIn("Cloudflare, Google DNS", s2_xml)
            # Incidentes sorted newest-first: TARGET_ONLY (1796065100) appears before ISP_OUTAGE (1796065000)
            self.assertLess(s2_xml.index("TARGET_ONLY"), s2_xml.index("ISP_OUTAGE"))

            s3_xml = zf.read("xl/worksheets/sheet3.xml").decode("utf-8")
            self.assertIn("<v>19.4</v>", s3_xml)
            self.assertIn("<v>21.2</v>", s3_xml)

    def test_12_export_csv_format_performance_and_ubus_budget(self):
        import csv
        import io

        ram_dir = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch")
        os.makedirs(ram_dir, exist_ok=True)
        events_path = os.path.join(ram_dir, "events.tsv")
        fine_path = os.path.join(ram_dir, "fine.csv")

        # 1) Small dataset: verify exact format, quote escaping, legacy 6-col fallback & icmp2_ms
        t1, t2 = 1796065000, 1796065005
        with open(events_path, "w", encoding="utf-8") as f:
            f.write(
                f'{t1}\t{t1 + 3}\t3\tISP_OUTAGE\tCloudflare, Google DNS\tBOTH\t100\t1.2\t0.9\t↓0.1 / ↑0.2 Mbps\tQueda "ISP" externa\tSalto 4\n'
            )
            f.write(
                f'{t2}\t{t2 + 2}\t2\tTARGET_ONLY\tGame Server\tUDP\t50\t22.4\t1.1\t↓1.0 / ↑0.5 Mbps\tAlvo isolado\tSalto 8\n'
            )
        with open(fine_path, "w", encoding="utf-8") as f:
            f.write(f"{t1},HEALTHY,5.1,12.0,0.2,0\n")
            f.write(f"{t1 + 1},ISP_OUTAGE,0,0,0.4,100,19.4\n")
            f.write(f"{t2},HEALTHY,5.8,14.1,0.3,0,21.2\n")

        exp_small = self._run_nw("netwatch-export", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(t2 + 10)})
        self.assertEqual(exp_small.returncode, 0, exp_small.stderr)
        out_s = exp_small.stdout
        self.assertIn("# === INCIDENTES DE QUEDA E OSCILACAO ===", out_s)
        self.assertIn("# === SERIE TEMPORAL RECENTE ===", out_s)
        self.assertIn('""ISP""', out_s)

        lines = [ln for ln in out_s.splitlines() if ln and not ln.startswith("#")]
        ev_hdr_idx = lines.index("inicio_epoch,fim_epoch,inicio_hora,fim_hora,duracao_seg,codigo,alvos_afetados,protocolo,perda_pct,pico_ms,jitter_ms,trafego_wan,diagnostico,traceroute")
        fn_hdr_idx = lines.index("epoch,hora,estado,icmp_ms,icmp2_ms,udp_ms,jitter_ms,perda_pct")
        ev_rows = list(csv.reader(io.StringIO("\n".join(lines[ev_hdr_idx + 1:fn_hdr_idx]))))
        fn_rows = list(csv.reader(io.StringIO("\n".join(lines[fn_hdr_idx + 1:]))))
        self.assertEqual(len(ev_rows), 2)
        self.assertEqual(len(ev_rows[0]), 14)
        self.assertEqual(ev_rows[0][12], 'Queda "ISP" externa')
        self.assertEqual(ev_rows[0][2], time.strftime("%H:%M:%S", time.localtime(t1)))
        self.assertEqual(len(fn_rows), 3)
        self.assertEqual(len(fn_rows[0]), 8)
        self.assertEqual(fn_rows[0][4], "0")
        self.assertEqual(fn_rows[1][4], "19.4")
        self.assertEqual(fn_rows[2][4], "21.2")
        self.assertEqual(fn_rows[2][1], time.strftime("%H:%M:%S", time.localtime(t2)))

        # 2) Large dataset (2000 events + 3600 fine rows): fast single-awk & safe for rpcd/ubus (<200KB)
        base = 1796000000
        with open(events_path, "w", encoding="utf-8") as f:
            for i in range(2000):
                ts = base + i * 30
                f.write(
                    f"{ts}\t{ts + 3}\t3\tISP_OUTAGE\tCloudflare, Google DNS\tBOTH\t100\t2.1\t0.8\t↓0.10 / ↑0.20 Mbps\tQueda na Operadora (ISP) — múltiplos alvos falharam\tÚltimo salto responsivo até 1.1.1.1: salto 6 (1.1.1.1)\n"
                )
        with open(fine_path, "w", encoding="utf-8") as f:
            for i in range(3600):
                ts = base + 50000 + i
                f.write(f"{ts},HEALTHY,5.678,15.1,0.62,0,21.456\n")

        t0 = time.time()
        exp_big = self._run_nw("netwatch-export", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(base + 54000)})
        elapsed = time.time() - t0
        self.assertEqual(exp_big.returncode, 0, exp_big.stderr)
        self.assertLess(elapsed, 2.0, f"Export took too long: {elapsed:.2f}s")
        payload_bytes = len(exp_big.stdout.encode("utf-8"))
        self.assertLessEqual(payload_bytes, 200000, f"Payload exceeds ubus safety budget: {payload_bytes}")
        self.assertGreater(payload_bytes, 100000)
        self.assertIn("de 2000) ===", exp_big.stdout)
        self.assertIn("de 3600) ===", exp_big.stdout)

        last_ev_ts = str(base + 1999 * 30)
        last_fn_ts = str(base + 50000 + 3599)
        self.assertIn(f"{last_ev_ts},", exp_big.stdout)
        self.assertIn(f"{last_fn_ts},", exp_big.stdout)
        self.assertIn(",21.456,", exp_big.stdout)

    def test_13_multiscale_chart_readability_large_windows(self):
        # 0) Verify backend netwatch-history returns compact "events" tuples [ts, dur, "I"|"W"]
        ram_dir = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch")
        os.makedirs(ram_dir, exist_ok=True)
        now_ep = 1796086400
        ev_tsv = os.path.join(ram_dir, "events.tsv")
        with open(ev_tsv, "w", encoding="utf-8") as f:
            ts = now_ep - 930
            for k in range(10):
                f.write(f"{ts}\t{ts + 3}\t3\tISP_OUTAGE\tCloudflare, Google DNS\tBOTH\t100\t1.2\t0.8\t↓0.1 / ↑0.1 Mbps\tQueda ISP\tSalto 6\n")
                if k == 4:
                    f.write(f"{ts + 36}\t{ts + 38}\t2\tUDP_THROTTLE_CGNAT\tCloudflare\tUDP\t50\t2.0\t1.0\t↓0.1 / ↑0.1 Mbps\tUDP\tSalto 6\n")
                ts += 93
        h_ev = json.loads(self._run_nw("netwatch-history", "24h", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(now_ep)}).stdout)
        self.assertIn("events", h_ev)
        self.assertEqual(len(h_ev["events"]), 11)
        self.assertEqual(h_ev["events"][0][1:], [3, "I"])
        self.assertEqual(h_ev["events"][5][1:], [2, "W"])

        nw_js = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "src", "modules", "netwatch.js"))
        node_script = """
const fsMod = require('fs');
const src = fsMod.readFileSync(process.argv[1], 'utf8');
const sStart = src.indexOf('_netwatchAnalyzeDrops: function(points, incidents)');
const sEnd = src.indexOf('\\t_netwatchSyncLiveTimer: function(running)', sStart);
const blockSrc = src.slice(sStart, sEnd).trim().replace(/,\\s*$/, '');

function makeEl(tag) {
  const el = {
    tagName: tag,
    attrs: {},
    children: [],
    style: {},
    textContent: '',
    setAttribute(k, v) { this.attrs[k] = String(v); },
    appendChild(ch) { this.children.push(ch); return ch; },
    addEventListener() {}
  };
  return el;
}
global.document = { createElementNS: (_ns, tag) => makeEl(tag) };
global.E = (tag, attrs, children) => ({ tag, attrs, children });

const obj = eval('({' + blockSrc + '})');

// Scenario 1: 24h (120 slots x 720s) with 93s ISP_OUTAGE cadence + intermediate W events + one 12.4% outlier
const base24 = 1796000000;
const end24 = base24 + 86400;
const pts24 = [];
for (let i = 0; i < 120; i++) {
  pts24.push({
    ts: base24 + i * 720,
    label: String(Math.floor(i / 5)).padStart(2, '0') + ':00',
    code: 'ISP_OUTAGE',
    icmp_ms: 5.8,
    icmp2_ms: 15.6,
    udp_ms: 16.5,
    jitter_ms: 1.2,
    loss_pct: i === 62 ? 12.4 : (i % 3 === 0 ? 1.7 : 1.3),
    samples: 720,
    drops: i === 62 ? 89 : (i % 3 === 0 ? 12 : 9)
  });
}
const ev24 = [];
for (let t = base24 + 93; t < end24; t += 93) {
  ev24.push([t, 3, 'I']);
  if (((t - base24) / 93) % 10 === 0) ev24.push([t + 36, 2, 'W']); // intermediate UDP event splitting 36+57=93
}
const hist24 = { window: '24h', window_sec: 86400, slot_sec: 720, timestamp: end24, points: pts24, events: ev24 };

const cad = obj._netwatchAnalyzeCadence(ev24, []);
if (cad.medianDt !== 93) throw new Error('Expected medianDt=93 even with W events, got ' + cad.medianDt);
if (cad.periodicLockPct < 95) throw new Error('Expected periodicLockPct >= 95, got ' + cad.periodicLockPct);

// 1a) Loupe 1s timeline must show red #ef4444 pillars and 93s dimension pills
const tlLoupe = obj._netwatchRenderTimelineSvg(pts24, null, 720, hist24);
const tlLoupeRects = tlLoupe.children.filter((c) => c.tagName === 'rect' && c.attrs.fill !== 'transparent');
const tlLoupeTexts = tlLoupe.children.filter((c) => c.tagName === 'text').map((t) => t.textContent);
if (!tlLoupeTexts.some((t) => t.includes('Lupa 1s'))) throw new Error('Expected Lupa 1s header');
if (!tlLoupeRects.some((r) => r.attrs.fill === '#ef4444')) throw new Error('Expected red 1s pillars in Loupe');
if (!tlLoupeTexts.includes('93s')) throw new Error('Expected 93s interval callout pills in Loupe');

// 1b) 3-track Macro chart: Track 2 cadence dots + Track 3 P95 ceiling (3%) + outlier badge ▲12.4%
const ch24 = obj._netwatchRenderChartSvg(pts24, 'latency', 'both', null, 720, hist24);
const ch24Texts = ch24.children.filter((c) => c.tagName === 'text').map((t) => t.textContent);
const ch24Circles = ch24.children.filter((c) => c.tagName === 'circle' && c.attrs.display !== 'none');
const ch24Rects = ch24.children.filter((c) => c.tagName === 'rect' && c.attrs.fill !== 'transparent');
if (!ch24Texts.includes('93s')) throw new Error('Expected Track 2 93s reference label');
if (ch24Circles.length < 800) throw new Error('Expected >= 800 cadence dots in Track 2, got ' + ch24Circles.length);
if (!ch24Texts.includes('3%') || !ch24Texts.includes('0%')) {
  throw new Error('Expected P95 Track 3 axis 3% and 0% (not crushed by 12.4% spike), got ' + JSON.stringify(ch24Texts));
}
if (!ch24Texts.includes('▲12.4%')) throw new Error('Expected outlier badge ▲12.4% on clamped bar');
const baseBars = ch24Rects.filter((r) => Number(r.attrs.y) >= 240 && r.attrs.fill === '#f59e0b');
if (baseBars.length !== 119) throw new Error('Expected 119 amber baseline bars in Track 3, got ' + baseBars.length);
if (baseBars.some((r) => Number(r.attrs.height) < 18)) {
  throw new Error('Baseline 1.3% bars on P95 3% axis must be clearly visible (>=18px)');
}

// Scenario 2: Fallback 2-track aggregated mode (no events array) with 40% severe outage slot
const ptsPeak = pts24.map((p, idx) => idx === 60 ? Object.assign({}, p, { loss_pct: 40, drops: 288 }) : p);
const chPeak = obj._netwatchRenderChartSvg(ptsPeak, 'latency', 'both', null, 720);
const chPeakRects = chPeak.children.filter((c) => c.tagName === 'rect' && c.attrs.fill !== 'transparent');
const b1Severe = chPeakRects.filter((r) => Number(r.attrs.y) === 24 && String(r.attrs.fill).includes('239,68,68'));
if (b1Severe.length !== 1) throw new Error('Expected 1 Band 1 severe shade for 40% slot, got ' + b1Severe.length);

// Scenario 3: 5m fine mode (150 slots x 2s) keeps 1s drop sensitivity and Δ92s pill
const pts5m = [];
for (let i = 0; i < 150; i++) {
  const drop = (i === 40 || i === 86); // 92s apart
  pts5m.push({
    ts: 1796050000 + i * 2,
    label: '18:0' + Math.floor(i / 30) + ':00',
    code: drop ? 'ISP_OUTAGE' : 'HEALTHY',
    icmp_ms: drop ? 0 : 5.5,
    icmp2_ms: drop ? 0 : 15.0,
    udp_ms: drop ? 0 : 16.0,
    jitter_ms: 0.5,
    loss_pct: drop ? 50 : 0,
    samples: 2,
    drops: drop ? 1 : 0
  });
}
const ch5m = obj._netwatchRenderChartSvg(pts5m, 'latency', 'both', null, 2);
const ch5mTexts = ch5m.children.filter((c) => c.tagName === 'text').map((t) => t.textContent);
if (!ch5mTexts.some((t) => t.includes('Δ92s'))) {
  throw new Error('Expected fine-mode Δ92s pill in 5m window, got ' + JSON.stringify(ch5mTexts));
}
console.log('MULTISCALE_READABILITY_OK');
"""
        proc = subprocess.run(["node", "-e", node_script, nw_js], capture_output=True, text=True, check=False)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("MULTISCALE_READABILITY_OK", proc.stdout)

    def test_14_forensic_udp_gateway_and_saturation_isolation(self):
        # 1) UDP-only failure without WAN saturation + Gateway ICMP down:
        # Must classify as UDP_THROTTLE_CGNAT, list Cloudflare (not Gateway / ONT), and report 25% loss (not 100%)
        self._run_nw("netwatch-clear")
        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1000000, tx_bytes=200000, sqm_dl=875000, sqm_ul=470000)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|2.0|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9000"})

        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1100000, tx_bytes=220000, sqm_dl=875000, sqm_ul=470000)
        self._write_probe_mocks(
            {"10.230.16.205": "DOWN|0|0", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "OK|12.0|OK"}
        )
        st_udp = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9001"}).stdout)
        self.assertEqual(st_udp["verdict"]["code"], "UDP_THROTTLE_CGNAT")

        # Recover to flush incident to events.tsv
        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1200000, tx_bytes=240000, sqm_dl=875000, sqm_ul=470000)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|2.0|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9002"})

        events_path = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch", "events.tsv")
        with open(events_path, "r", encoding="utf-8") as f:
            lines = [ln.strip().split("\t") for ln in f if ln.strip()]
        self.assertEqual(len(lines), 1)
        self.assertEqual(lines[0][3], "UDP_THROTTLE_CGNAT")
        self.assertEqual(lines[0][4], "Cloudflare")
        self.assertEqual(lines[0][5], "UDP:53")
        self.assertEqual(lines[0][6], "25")

        # 2) UDP-only timeout while WAN is saturated -> must classify as LOCAL_BUFFERBLOAT, NOT UDP_THROTTLE_CGNAT
        self._run_nw("netwatch-clear")
        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1000000, tx_bytes=200000, sqm_dl=100000, sqm_ul=50000)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|2.0|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9100"})

        # +25 MB in 2s = 100 Mbps (100% of 100 Mbps SQM)
        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=26000000, tx_bytes=200000, sqm_dl=100000, sqm_ul=50000)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|12.0|64", "1.1.1.1": "OK|44.0|58", "8.8.8.8": "OK|46.0|117"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "OK|48.0|OK"}
        )
        st_sat = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9102"}).stdout)
        self.assertEqual(st_sat["verdict"]["code"], "LOCAL_BUFFERBLOAT")

        self._write_probe_mocks(
            {"10.230.16.205": "OK|2.0|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9104"})
        with open(events_path, "r", encoding="utf-8") as f:
            lines = [ln.strip().split("\t") for ln in f if ln.strip()]
        self.assertEqual(lines[-1][3], "LOCAL_BUFFERBLOAT")
        self.assertEqual(lines[-1][4], "Cloudflare")
        self.assertEqual(lines[-1][5], "UDP:53")

        # 3) Gateway ICMP-only drop while external anchors are 100% OK -> fine.csv reports 0% external loss and NOT ONT_GATEWAY_DOWN
        self._run_nw("netwatch-clear")
        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1000000, tx_bytes=200000, sqm_dl=875000, sqm_ul=470000)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|2.0|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9200"})

        self._write_mock_env(gw_ip="10.230.16.205", rx_bytes=1050000, tx_bytes=210000, sqm_dl=875000, sqm_ul=470000)
        self._write_probe_mocks(
            {"10.230.16.205": "DOWN|0|0", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|11.0|117"},
            {"1.1.1.1:53": "OK|9.0|OK", "8.8.8.8:53": "OK|12.0|OK"}
        )
        st_gw = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "9201"}).stdout)
        self.assertNotEqual(st_gw["verdict"]["code"], "ONT_GATEWAY_DOWN")
        fine_path = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch", "fine.csv")
        with open(fine_path, "r", encoding="utf-8") as f:
            last_fine = [ln.strip().split(",") for ln in f if ln.strip()][-1]
        self.assertEqual(last_fine[5], "0")

    def test_15_cold_boot_grace_env_cache_and_rolling_app_profiles(self):
        # 1) Cold-boot WAN grace: uptime < 90s + empty wan_ip/gw_ip must NOT probe or cache unready WAN
        self._run_nw("netwatch-clear")
        self._write_mock_env(gw_ip="", wan_ip="", wan_uptime=0)
        self._write_probe_mocks(
            {"1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT"}
        )
        st_boot = json.loads(self._run_nw(
            "netwatch-probe-once",
            env_vars={"ARK_NETWATCH_NOW_EPOCH": "9500", "ARK_NETWATCH_UPTIME_SEC": "15", "ARK_NETWATCH_TEST_ENV_CACHE": "1"}
        ).stdout)
        self.assertEqual(st_boot["verdict"]["code"], "IDLE")
        self.assertEqual(st_boot["summary"]["total_samples"], 0)
        self.assertEqual(st_boot["summary"]["total_incidents"], 0)
        env_cache = os.path.join(self.sb.temp_dir, "tmp", "ark-netwatch", "state", "tick_env.cache")
        self.assertFalse(os.path.exists(env_cache), "Must NOT cache unready WAN during cold boot")

        # As soon as WAN gets IP/gateway at t=9505 (even still < 90s uptime), NetWatch starts cleanly with 0% loss
        self._write_mock_env(gw_ip="10.230.16.205", wan_ip="198.51.100.2", wan_uptime=2)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|0.6|255", "1.1.1.1": "OK|19.1|58", "8.8.8.8": "OK|18.7|119"},
            {"1.1.1.1:53": "OK|22.0|OK", "8.8.8.8:53": "OK|20.0|OK"}
        )
        st_up = json.loads(self._run_nw(
            "netwatch-probe-once",
            env_vars={"ARK_NETWATCH_NOW_EPOCH": "9505", "ARK_NETWATCH_UPTIME_SEC": "20", "ARK_NETWATCH_TEST_ENV_CACHE": "1"}
        ).stdout)
        self.assertEqual(st_up["verdict"]["code"], "HEALTHY")
        self.assertEqual(st_up["summary"]["total_samples"], 1)
        self.assertEqual(st_up["summary"]["total_incidents"], 0)
        self.assertTrue(os.path.isfile(env_cache), "Healthy resolved WAN should populate tick_env.cache")

        # 2) Non-healthy tick invalidates tick_env.cache immediately so interface switches don't stall 15s
        self._write_probe_mocks(
            {"10.230.16.205": "OK|0.6|255", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT"}
        )
        st_fail = json.loads(self._run_nw(
            "netwatch-probe-once",
            env_vars={"ARK_NETWATCH_NOW_EPOCH": "9506", "ARK_NETWATCH_UPTIME_SEC": "21", "ARK_NETWATCH_TEST_ENV_CACHE": "1"}
        ).stdout)
        self.assertEqual(st_fail["verdict"]["code"], "ISP_OUTAGE")
        self.assertFalse(os.path.exists(env_cache), "Non-healthy tick must invalidate tick_env.cache immediately")

        # 3) 60-tick rolling window recovers recent_loss_pct to 0.0% while preserving cumulative icmp_loss_pct
        self._run_nw("netwatch-clear")
        self._write_mock_env(gw_ip="10.230.16.205", wan_ip="198.51.100.2", wan_uptime=300)
        self._write_probe_mocks(
            {"10.230.16.205": "OK|0.6|255", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT"}
        )
        for idx in range(5):
            self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(10000 + idx)})

        self._write_probe_mocks(
            {"10.230.16.205": "OK|0.6|255", "1.1.1.1": "OK|19.1|58", "8.8.8.8": "OK|18.7|119"},
            {"1.1.1.1:53": "OK|22.0|OK", "8.8.8.8:53": "OK|20.0|OK"}
        )
        st_rec = None
        for idx in range(60):
            res = self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": str(10005 + idx)})
            if idx == 59:
                st_rec = json.loads(res.stdout)
        cf = [t for t in st_rec["targets"] if t["host"] == "1.1.1.1"][0]
        self.assertGreater(cf["icmp_loss_pct"], 0.0)
        self.assertEqual(cf["recent_samples"], 60)
        self.assertEqual(cf["recent_drops"], 0)
        self.assertEqual(cf["recent_loss_pct"], 0.0)
        self.assertEqual(cf["streak"], 0)

        # 4) Frontend _netwatchComputeAppProfiles & _netwatchRenderDashboardState assertions via Node
        nw_js = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "src", "modules", "netwatch.js"))
        node_script = r"""
const fs = require('fs');
const vm = require('vm');
const code = fs.readFileSync(process.argv[1], 'utf8');
function makeEl(tag, attrs, children) {
  return { tagName: tag, attrs: attrs || {}, children: children || [], textContent: '', className: (attrs && attrs.class) || '',
    replaceChildren: function(...args) { this.children = args; }, appendChild: function(c) { this.children.push(c); } };
}
const sandbox = {
  E: makeEl,
  L: {},
  document: { activeElement: null, getElementById: () => null },
  window: {},
  Infinity, Math, Number, String, Array, Date, Object
};
const ctx = vm.createContext(sandbox);
const obj = vm.runInContext(code + '\n;netwatchMethods;', ctx);

// A) Warmup < 5 samples -> Aguardando
const pWarm = obj._netwatchComputeAppProfiles([
  { host: '1.1.1.1', is_gateway: false, is_anchor: true, samples: 3, recent_samples: 3, recent_drops: 1, recent_loss_pct: 33.3, streak: 0, icmp_ms: 19, udp_ms: 21, jitter_ms: 0.2 }
]);
if (!pWarm.every((x) => x.cls === 'standby' && x.state === 'Aguardando')) {
  throw new Error('Expected warmup Aguardando, got ' + JSON.stringify(pWarm));
}

// B) Exact user screenshot recovery scenario: cumulative 2.4% loss from boot, but 60s window 0% loss -> ALL GREEN
const pBootRec = obj._netwatchComputeAppProfiles([
  { host: '1.1.1.1', is_gateway: false, is_anchor: true, state: 'online', samples: 549, icmp_loss_pct: 2.4, udp_loss_pct: 1.3, recent_samples: 60, recent_drops: 0, recent_loss_pct: 0.0, streak: 0, icmp_ms: 19.1, udp_ms: 22.0, jitter_ms: 0.1 },
  { host: '8.8.8.8', is_gateway: false, is_anchor: true, state: 'online', samples: 549, icmp_loss_pct: 2.4, udp_loss_pct: 0.0, recent_samples: 60, recent_drops: 0, recent_loss_pct: 0.0, streak: 0, icmp_ms: 18.7, udp_ms: 19.5, jitter_ms: 0.1 },
  { host: '10.230.16.205', is_gateway: true, is_anchor: false, state: 'online', samples: 536, icmp_loss_pct: 0.0, recent_samples: 60, recent_drops: 0, recent_loss_pct: 0.0, streak: 0, icmp_ms: 0.6, jitter_ms: 0.2 }
]);
if (pBootRec[0].cls !== 'online' || pBootRec[1].cls !== 'online' || pBootRec[2].cls !== 'online') {
  throw new Error('Expected ALL GREEN after 60s clean recovery, got ' + JSON.stringify(pBootRec));
}

// C) 1 isolated drop in 60s -> Gaming Yellow (never Red!), Calls & Streaming Green
const pOneDrop = obj._netwatchComputeAppProfiles([
  { host: '1.1.1.1', is_gateway: false, is_anchor: true, state: 'online', samples: 60, recent_samples: 60, recent_drops: 1, recent_loss_pct: 1.7, streak: 0, icmp_ms: 19, udp_ms: 21, jitter_ms: 0.5 },
  { host: '8.8.8.8', is_gateway: false, is_anchor: true, state: 'online', samples: 60, recent_samples: 60, recent_drops: 1, recent_loss_pct: 1.7, streak: 0, icmp_ms: 18, udp_ms: 20, jitter_ms: 0.5 }
]);
if (pOneDrop[0].cls !== 'standby' || pOneDrop[1].cls !== 'online' || pOneDrop[2].cls !== 'online') {
  throw new Error('Expected Gaming standby and Calls/Stream online for 1 drop, got ' + JSON.stringify(pOneDrop));
}

// D) 3 drops in 60s (5%) -> Streaming enters intermediate Yellow (Oscilando), never jumping straight to Red
const pMidDrop = obj._netwatchComputeAppProfiles([
  { host: '1.1.1.1', is_gateway: false, is_anchor: true, state: 'online', samples: 60, recent_samples: 60, recent_drops: 3, recent_loss_pct: 5.0, streak: 0, icmp_ms: 20, udp_ms: 22, jitter_ms: 2.0 },
  { host: '8.8.8.8', is_gateway: false, is_anchor: true, state: 'online', samples: 60, recent_samples: 60, recent_drops: 3, recent_loss_pct: 5.0, streak: 0, icmp_ms: 20, udp_ms: 22, jitter_ms: 2.0 }
]);
if (pMidDrop[2].cls !== 'standby' || pMidDrop[2].state !== 'Oscilando') {
  throw new Error('Expected Streaming standby/Oscilando at 5% recent loss, got ' + JSON.stringify(pMidDrop[2]));
}

// E) Sustained heavy outage (10/60 drops, streak 5) -> ALL RED
const pRed = obj._netwatchComputeAppProfiles([
  { host: '1.1.1.1', is_gateway: false, is_anchor: true, state: 'down', samples: 60, recent_samples: 60, recent_drops: 10, recent_loss_pct: 16.7, streak: 5, icmp_ms: 0, udp_ms: 0, jitter_ms: 35 },
  { host: '8.8.8.8', is_gateway: false, is_anchor: true, state: 'down', samples: 60, recent_samples: 60, recent_drops: 10, recent_loss_pct: 16.7, streak: 5, icmp_ms: 0, udp_ms: 0, jitter_ms: 35 }
]);
if (!pRed.every((x) => x.cls === 'offline')) {
  throw new Error('Expected ALL RED on sustained outage, got ' + JSON.stringify(pRed));
}
console.log('ROLLING_PROFILES_OK');
"""
        proc = subprocess.run(["node", "-e", node_script, nw_js], capture_output=True, text=True, check=False)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("ROLLING_PROFILES_OK", proc.stdout)

    def test_16_pppoe_netwatch_session_reset_and_guards(self):
        # 1) _netwatch_valid_host rejects 0.0.0.0 and ::, and _netwatch_resolve_wan resolves VLAN base phys + ifname
        ark_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "root", "usr", "lib", "ark"))
        self.sb.uci_set("network.wan.proto=pppoe")
        self.sb.run_sh("uci -q delete network.wan.device; uci commit network")
        self.sb.uci_set("network.wan.ifname=eth1.10")
        res_res = self.sb.run_sh(
            f'. "{ark_dir}/common.sh"; '
            f'. "{ark_dir}/validation.sh"; '
            f'. "{ark_dir}/modules/netwatch.sh"; '
            '_netwatch_valid_host "0.0.0.0" && echo BAD_V4 || echo OK_V4; '
            '_netwatch_valid_host "::" && echo BAD_V6 || echo OK_V6; '
            '_netwatch_resolve_wan wan'
        )
        self.assertEqual(res_res.returncode, 0, res_res.stderr)
        self.assertIn("OK_V4", res_res.stdout)
        self.assertIn("OK_V6", res_res.stdout)
        self.assertIn("wan|eth1.10|eth1|", res_res.stdout)

        # 2) Non-PPPoE (dhcp + eth1) IP change must NOT emit PPPOE_SESSION_RESET
        self.sb.uci_set("network.wan.proto=dhcp")
        self._write_mock_env(wan_ip="198.51.100.10", wan_uptime=120, l3_dev="eth1", phys_dev="eth1")
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|10.0|117"}, {})
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11000"})

        self._write_mock_env(wan_ip="198.51.100.20", wan_uptime=2, l3_dev="eth1", phys_dev="eth1")
        st_dhcp = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11001"}).stdout)
        self.assertNotEqual(st_dhcp["verdict"]["code"], "PPPOE_SESSION_RESET")

        # 3) Multi-tick PPPoE redial preserves PPPOE_SESSION_RESET across ISP_OUTAGE ticks while wan_ip==""
        self.sb.uci_set("network.wan.proto=pppoe")
        self._write_mock_env(wan_ip="198.51.100.30", wan_uptime=120, l3_dev="pppoe-wan", phys_dev="eth1")
        self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11010"})

        # Tick 1 of PPPoE drop: prev_up=120 >= 30, wan_ip="", wan_uptime=0
        self._write_mock_env(wan_ip="", wan_uptime=0, l3_dev="pppoe-wan", phys_dev="eth1")
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "DOWN|0|0", "8.8.8.8": "DOWN|0|0"},
            {"1.1.1.1:53": "DOWN|0|TIMEOUT", "8.8.8.8:53": "DOWN|0|TIMEOUT"}
        )
        st_p1 = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11011"}).stdout)
        self.assertEqual(st_p1["verdict"]["code"], "PPPOE_SESSION_RESET")

        # Tick 2 while still redialing: must remain PPPOE_SESSION_RESET (not flip to ISP_OUTAGE)
        st_p2 = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11012"}).stdout)
        self.assertEqual(st_p2["verdict"]["code"], "PPPOE_SESSION_RESET")

        # Tick 3 recovers -> closed incident retains PPPOE_SESSION_RESET
        self._write_mock_env(wan_ip="198.51.100.31", wan_uptime=2, l3_dev="pppoe-wan", phys_dev="eth1")
        self._write_probe_mocks({"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|8.0|58", "8.8.8.8": "OK|10.0|117"}, {})
        st_p3 = json.loads(self._run_nw("netwatch-probe-once", env_vars={"ARK_NETWATCH_NOW_EPOCH": "11013"}).stdout)
        self.assertEqual(st_p3["verdict"]["code"], "HEALTHY")
        self.assertTrue(len(st_p3["incidents"]) >= 1)
        self.assertEqual(st_p3["incidents"][0]["code"], "PPPOE_SESSION_RESET")

    def test_17_graceful_pppoe_teardown_and_ppe_offload_guards(self):
        # 1) ark_graceful_pppoe_teardown is invoked inside ark_safe_storage_reboot and respects ARK_ROOT
        ark_dir = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "root", "usr", "lib", "ark"))
        with open(os.path.join(ark_dir, "common.sh"), encoding="utf-8") as f:
            common_txt = f.read()
        self.assertIn("ark_graceful_pppoe_teardown()", common_txt)
        res_reboot = self.sb.run_sh(
            f'. "{ark_dir}/common.sh"; ark_safe_storage_reboot'
        )
        self.assertEqual(res_reboot.returncode, 0, res_reboot.stderr)

        # 2) Qualcomm IPQ without kernel/debugfs PPE evidence -> flow_offloading_hw=0
        sysinfo_dir = os.path.join(self.sb.temp_dir, "tmp", "sysinfo")
        os.makedirs(sysinfo_dir, exist_ok=True)
        with open(os.path.join(sysinfo_dir, "board_name"), "w", encoding="utf-8") as f:
            f.write("acer,predator-connect-t7-ipq5332\n")
        with open(os.path.join(sysinfo_dir, "model"), "w", encoding="utf-8") as f:
            f.write("Acer Predator Connect T7\n")

        self.sb.uci_set("mwan3.wan2.enabled=0")
        res_ipq = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(res_ipq.returncode, 0, res_ipq.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "1")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        # 3) doctor-run flags flow_offloading_hw=1 on IPQ without kernel evidence, then accepts with qca_nss_ppe
        self.sb.uci_set("firewall.@defaults[0].flow_offloading_hw=1")
        res_doc_warn = self.sb.run_control("ark-doctor", "--json")
        self.assertEqual(res_doc_warn.returncode, 0, res_doc_warn.stderr)
        doc_checks = json.loads(res_doc_warn.stdout).get("checks", [])
        hw_chk = [c for c in doc_checks if c.get("name") == "Hardware Offload em Silicio"]
        self.assertTrue(hw_chk and hw_chk[0].get("status") == "WARN", doc_checks)

        # 4) Qualcomm IPQ WITH kernel qca_nss_ppe evidence -> flow_offloading_hw=1
        os.makedirs(os.path.join(self.sb.temp_dir, "sys", "module", "qca_nss_ppe"), exist_ok=True)
        res_ipq_hw = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(res_ipq_hw.returncode, 0, res_ipq_hw.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "1")

        # 5) Block flow_offloading=1 when nft_fullcone or einat is active
        self.sb.uci_set("firewall.@defaults[0].fullcone=1")
        res_fc = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(res_fc.returncode, 0, res_fc.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

        self.sb.uci_set("firewall.@defaults[0].fullcone=0")
        self.sb.uci_set("einat.global=einat")
        self.sb.uci_set("einat.global.enabled=1")
        res_einat = self.sb.run_control("wan-optimize-set", "iface=wan", "flow_offload=1")
        self.assertEqual(res_einat.returncode, 0, res_einat.stderr)
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading"), "0")
        self.assertEqual(self.sb.uci_get("firewall.@defaults[0].flow_offloading_hw"), "0")

    def test_18_netwatch_zero_fork_and_collapsed_awk_parity(self):
        self.sb.uci_set("network.wan.proto=pppoe")
        self._write_mock_env(
            gw_ip="192.168.18.1", rx_bytes=1000000, tx_bytes=500000,
            wan_ip="186.192.106.65", wan_uptime=100, sqm_dl=700000, sqm_ul=700000,
            l3_dev="pppoe-wan", phys_dev="eth1"
        )
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|5.2|59", "8.8.8.8": "OK|14.4|118"},
            {"1.1.1.1:53": "OK|6.0|OK", "8.8.8.8:53": "OK|15.0|OK"}
        )
        r1 = self._run_nw(
            "netwatch-probe-once",
            env_vars={"ARK_NETWATCH_NOW_EPOCH": "20000", "ARK_NETWATCH_TEST_ENV_CACHE": "1"}
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)

        # Tick 2 com cache aquecido (20 colunas com wan_proto) + delta de bytes WAN (~80 Mbps DL, ~40 Mbps UL)
        self._write_mock_env(
            gw_ip="192.168.18.1", rx_bytes=21000000, tx_bytes=10500000,
            wan_ip="186.192.106.65", wan_uptime=102, sqm_dl=700000, sqm_ul=700000,
            l3_dev="pppoe-wan", phys_dev="eth1"
        )
        self._write_probe_mocks(
            {"192.168.18.1": "OK|1.0|64", "1.1.1.1": "OK|6.8|59", "8.8.8.8": "DOWN|0|0"},
            {"1.1.1.1:53": "OK|7.1|OK", "8.8.8.8:53": "DOWN|0|TIMEOUT"}
        )
        r2 = self._run_nw(
            "netwatch-probe-once",
            env_vars={"ARK_NETWATCH_NOW_EPOCH": "20002", "ARK_NETWATCH_TEST_ENV_CACHE": "1"}
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        st = json.loads(r2.stdout)
        self.assertAlmostEqual(float(st["verdict"]["wan_rx_mbps"]), 80.0, delta=0.5)
        self.assertAlmostEqual(float(st["verdict"]["wan_tx_mbps"]), 40.0, delta=0.5)
        targets = {t["host"]: t for t in st["targets"]}
        self.assertEqual(targets["1.1.1.1"]["state"], "online")
        self.assertEqual(targets["1.1.1.1"]["jitter_ms"], 0.1)
        self.assertEqual(targets["8.8.8.8"]["state"], "down")
        self.assertEqual(targets["8.8.8.8"]["recent_drops"], 1)
        self.assertEqual(targets["8.8.8.8"]["recent_loss_pct"], 50.0)

    def test_19_ucode_daemon_launcher_fallback_and_signals(self):
        repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
        uc_path = os.path.join(repo_root, "root", "usr", "lib", "ark", "ark-netwatchd.uc")
        sh_daemon = os.path.join(repo_root, "root", "usr", "sbin", "ark-netwatchd")
        nw_mod = os.path.join(repo_root, "root", "usr", "lib", "ark", "modules", "netwatch.sh")

        self.assertTrue(os.path.isfile(uc_path), "ark-netwatchd.uc must exist")
        self.assertTrue(os.access(uc_path, os.X_OK), "ark-netwatchd.uc must be executable (0755)")

        with open(uc_path, "r", encoding="utf-8") as f:
            uc_src = f.read()
        self.assertLess(len(uc_src.splitlines()), 4000)
        self.assertIn("socket.poll(rem, ...specs)", uc_src)
        self.assertIn('uloop.signal("SIGUSR1"', uc_src)
        self.assertIn('uloop.signal("SIGHUP"', uc_src)
        self.assertIn('uloop.signal("SIGTERM"', uc_src)
        self.assertIn("socket.SOCK_RAW | socket.SOCK_NONBLOCK, 1", uc_src)
        self.assertIn("icmp_bound_ifindex", uc_src)

        with open(sh_daemon, "r", encoding="utf-8") as f:
            daemon_src = f.read()
        self.assertIn('exec /usr/bin/ucode "${ARK_LIB_DIR}/ark-netwatchd.uc" run', daemon_src)
        self.assertIn("ARK_NETWATCH_FORCE_SH", daemon_src)

        with open(nw_mod, "r", encoding="utf-8") as f:
            nw_src = f.read()
        self.assertIn("socket.poll(900, [s, socket.POLLIN])", nw_src)
        self.assertIn("_netwatch_sync_daemon_ram()", nw_src)

        # Sandbox with ARK_ROOT or ARK_NETWATCH_FORCE_SH=1 continues using POSIX shell path cleanly
        self._write_mock_env()
        self._write_probe_mocks(
            {"192.168.18.1": "OK|0.8|64", "1.1.1.1": "OK|5.1|60", "8.8.8.8": "OK|14.2|118"},
            {"1.1.1.1:53": "OK|6.2|OK", "8.8.8.8:53": "OK|15.1|OK"}
        )
        r_once = self.sb.run_sh(f'ARK_NETWATCH_FORCE_SH=1 /bin/sh "{sh_daemon}" once')
        self.assertEqual(r_once.returncode, 0, r_once.stderr)
        st = json.loads(self._run_nw("netwatch-status").stdout)
        self.assertEqual(st["verdict"]["code"], "HEALTHY")

    def test_20_dynamic_icmp_payload_prevents_periodic_checksum_pothole(self):
        repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        uc_path = os.path.join(repo_root, "root", "usr", "lib", "ark", "ark-netwatchd.uc")
        with open(uc_path, "r", encoding="utf-8") as f:
            uc_src = f.read()

        self.assertNotIn('"ARKNW001"', uc_src)
        self.assertNotIn("(tick_count & 0x07ff) << 5", uc_src)
        self.assertIn("function build_icmp_payload(t0, tick, idx)", uc_src)
        self.assertIn("build_icmp_payload(t_icmp_sent, tick_count, i)", uc_src)

        m_ck = re.search(r"function icmp_checksum\(pkt\)\s*\{.*?\n\}", uc_src, re.S)
        m_pl = re.search(r"function build_icmp_payload\(t0, tick, idx\)\s*\{.*?\n\}", uc_src, re.S)
        self.assertIsNotNone(m_ck)
        self.assertIsNotNone(m_pl)

        js_body = m_ck.group(0) + "\n" + m_pl.group(0)
        js_body = js_body.replace("let length =", "let _len =").replace("length(pkt)", "pkt.length").replace("length(t0)", "t0.length")
        js_body = js_body.replace("let len = pkt.length;", "let ln = pkt.length;").replace("len & 1", "ln & 1").replace("len - 1", "ln - 1").replace("i + 1 < len", "i + 1 < ln")
        js_code = (
            "function ord(s, i) { return s.charCodeAt(i) & 0xff; }\n"
            "function chr(n) { return String.fromCharCode(n & 0xff); }\n"
            "function sprintf(_fmt, sc, ns, tk, ix) {\n"
            "  const hex = (v, w) => (v >>> 0).toString(16).padStart(w, '0').slice(-w);\n"
            "  return 'ARKNW' + hex(sc, 4) + hex(ns, 8) + hex(tk, 2) + hex(ix, 1);\n"
            "}\n"
            + js_body +
            "\nconst icmpId = 0x4af5;\n"
            "const ticks = [[1356, [100, 111111111]], [3404, [2148, 222222222]], [1521, [265, 333333333]], [3569, [2313, 444444444]]];\n"
            "const out = ticks.map(([tk, t0]) => {\n"
            "  const seq = (tk * 16) & 0xffff;\n"
            "  const pay = build_icmp_payload(t0, tk, 0);\n"
            "  const h0 = chr(8) + chr(0) + chr(0) + chr(0) + chr((icmpId >> 8) & 255) + chr(icmpId & 255) + chr((seq >> 8) & 255) + chr(seq & 255) + pay;\n"
            "  return { tk, seq, payLen: pay.length, ck: icmp_checksum(h0) };\n"
            "});\n"
            "console.log(JSON.stringify(out));\n"
        )
        res = subprocess.run(["node", "-e", js_code], capture_output=True, text=True, check=True)
        rows = json.loads(res.stdout)
        self.assertEqual(len(rows), 4)
        for row in rows:
            self.assertEqual(row["payLen"], 20)
        # Ticks separated by 2048 must neither reuse seq nor collide on static ICMP checksum
        self.assertNotEqual(rows[0]["seq"], rows[1]["seq"])
        self.assertEqual(len({r["ck"] for r in rows}), 4)


if __name__ == "__main__":
    unittest.main()
