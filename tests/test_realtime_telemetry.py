#!/usr/bin/env python3
"""
ARK Router Automated Test Suite - Realtime Telemetry & Polling Optimization (ARK-DIAG-005)
Validates menu/ACL declarations, backend Fast-Path caches (lan-status, traffic history),
thermal sensor path emission, telemetry.js pure parsers/calculations, and lifecycle.js
tiered polling & idle backoff.
"""
import json
import os
import pathlib
import subprocess
import tempfile
import time
import unittest

from test_harness import RouterSandbox

REPO = pathlib.Path(__file__).resolve().parents[1]


class TestRealtimeTelemetry(unittest.TestCase):
    def test_01_menu_and_acl_permissions(self):
        menu_path = REPO / "root/usr/share/luci/menu.d/luci-app-equipe-dashboard.json"
        menu = json.loads(menu_path.read_text(encoding="utf-8"))
        self.assertIn("admin/status/ark-telemetry", menu)
        entry = menu["admin/status/ark-telemetry"]
        self.assertEqual(entry["action"]["type"], "view")
        self.assertEqual(entry["action"]["path"], "equipe-dashboard/telemetry")
        self.assertIn("luci-app-equipe-dashboard", entry["depends"]["acl"])

        acl_path = REPO / "root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json"
        acl = json.loads(acl_path.read_text(encoding="utf-8"))["luci-app-equipe-dashboard"]
        read_files = acl["read"]["file"]
        for p in [
            "/proc/stat",
            "/proc/meminfo",
            "/proc/net/dev",
            "/proc/*/net/dev",
            "/proc/*/net/arp",
            "/proc/loadavg",
            "/proc/uptime",
            "/proc/sys/net/netfilter/nf_conntrack_count",
            "/proc/sys/net/netfilter/nf_conntrack_max",
            "/sys/class/thermal/thermal_zone*/temp",
            "/sys/class/hwmon/hwmon*/temp*_input",
            "/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq",
            "/sys/devices/*/thermal_zone*/temp",
            "/sys/devices/*/hwmon*/temp*_input",
            "/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq",
        ]:
            self.assertEqual(read_files.get(p), ["read"], f"Permissao read.file ausente para {p}")
        for mut_bin in ["/usr/sbin/equipe-dashboard-control", "/usr/libexec/nlbwmon-action"]:
            self.assertNotIn("exec", read_files.get(mut_bin, []))
            self.assertIn("exec", acl["write"]["file"][mut_bin])

    def test_02_thermal_sensor_path_field_and_hw_info_json(self):
        leds_sh = (REPO / "root/usr/lib/ark/modules/system_hardware_leds.sh").read_text(encoding="utf-8")
        self.assertIn('"path":"%s"', leds_sh)
        self.assertIn('$(json_escape "$z/temp")', leds_sh)
        self.assertIn('$(json_escape "$tf")', leds_sh)

        sb = RouterSandbox()
        try:
            res = sb.run_control("system-hardware-info")
            self.assertEqual(res.returncode, 0, res.stderr)
            hw = json.loads(res.stdout)
            self.assertIn("thermal_sensors", hw)
            for s in hw.get("thermal_sensors", []):
                self.assertIn("path", s)
        finally:
            sb.cleanup()

    def test_03_lan_status_freshness_and_fastpath_cache_logic(self):
        ctrl_sh = (REPO / "root/usr/sbin/equipe-dashboard-control").read_text(encoding="utf-8")
        self.assertIn("lan-status)", ctrl_sh)
        self.assertIn("ark-lan-cache", ctrl_sh)
        self.assertIn("read -r _ark_cc < /proc/sys/net/netfilter/nf_conntrack_count", ctrl_sh)

        sb = RouterSandbox()
        try:
            sb.uci_set("network.lan=interface")
            sb.uci_set("network.lan.ipaddr=192.168.73.1")
            sb.uci_set("network.lan.igmp_snooping=0")
            r1 = sb.run_control("lan-status")
            self.assertEqual(r1.returncode, 0, r1.stderr)
            d1 = json.loads(r1.stdout)
            self.assertEqual(d1["ipaddr"], "192.168.73.1")
            self.assertFalse(d1["igmp_snooping"])

            r_tog = sb.run_control("lan-igmp-toggle", "1")
            self.assertEqual(r_tog.returncode, 0, r_tog.stderr)
            r2 = sb.run_control("lan-status")
            self.assertEqual(r2.returncode, 0, r2.stderr)
            d2 = json.loads(r2.stdout)
            self.assertTrue(d2["igmp_snooping"])
        finally:
            sb.cleanup()

    def test_04_traffic_history_read_counter_and_wan_cache(self):
        th_path = REPO / "root/usr/sbin/equipe-traffic-history"
        th_txt = th_path.read_text(encoding="utf-8")
        self.assertIn("read -r value <", th_txt)
        self.assertIn("equipe-traffic-wan.cache", th_txt)

        with tempfile.TemporaryDirectory(prefix="ark_th_") as tmpdir:
            root = pathlib.Path(tmpdir)
            (root / "etc/config").mkdir(parents=True)
            (root / "etc/config/network").write_text("config interface 'wan'\n\toption proto 'dhcp'\n", encoding="utf-8")
            (root / "tmp").mkdir(parents=True)
            (root / "sys/class/net/eth1/statistics").mkdir(parents=True)
            (root / "sys/class/net/eth1/statistics/rx_bytes").write_text("987654321\n", encoding="utf-8")

            # Test read_counter with local /sys override via shell function test
            script = f"""
set -e
export ARK_ROOT="{root}"
sed 's|^while true; do.*|return 0 2>/dev/null || exit 0|' "{th_path}" > "{root}/th_lib.sh"
sed -i.bak 's|/sys/class/net/|{root}/sys/class/net/|g' "{root}/th_lib.sh" 2>/dev/null || python3 -c "p='{root}/th_lib.sh'; open(p,'w').write(open(p).read().replace('/sys/class/net/','{root}/sys/class/net/'))"
# Load only functions before pidfile check
awk '/^pidfile=/{exit} {print}' "{root}/th_lib.sh" > "{root}/th_funcs.sh"
. "{root}/th_funcs.sh"
val="$(read_counter eth1 rx)"
[ "$val" = "987654321" ]
printf 'wan,eth1\n' > "{root}/tmp/equipe-traffic-wan.cache"
printf '%s\n' "$(date +%s)" > "{root}/tmp/equipe-traffic-wan.ts"
sleep 1
touch "{root}/tmp/equipe-traffic-wan.cache"
out="$(wan_interfaces)"
[ "$out" = "wan,eth1" ]
"""
            # Run cleanly without bashisms; avoid awk syntax issues inside python f-string
            py_helper = (
                "import pathlib; "
                f"s = pathlib.Path({json.dumps(str(th_path))}).read_text(); "
                "s = s.split('pidfile=')[0].replace('/sys/class/net/', "
                f"{json.dumps(str(root / 'sys/class/net') + '/')}); "
                f"pathlib.Path({json.dumps(str(root / 'th_funcs.sh'))}).write_text(s)"
            )
            subprocess.run(["python3", "-c", py_helper], check=True)
            res = subprocess.run(
                [
                    "sh",
                    "-c",
                    f'set -e; export ARK_ROOT="{root}"; . "{root}/th_funcs.sh"; '
                    'val="$(read_counter eth1 rx)"; [ "$val" = "987654321" ]; '
                    f'printf "wan,eth1\\n" > "{root}/tmp/equipe-traffic-wan.cache"; '
                    f'printf "%s\\n" "$(date +%s)" > "{root}/tmp/equipe-traffic-wan.ts"; '
                    'out="$(wan_interfaces)"; [ "$out" = "wan,eth1" ]',
                ],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res.returncode, 0, res.stderr)

    def test_05_telemetry_view_parsers_and_rates_in_node(self):
        tm_path = REPO / "root/www/luci-static/resources/view/equipe-dashboard/telemetry.js"
        node_test = f"""
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

let src = fs.readFileSync({json.dumps(str(tm_path))}, 'utf8');
src = src.replace(/^\\s*['"]require\\s+[^'"]+['"];?\\s*$/gm, '');
const ctx = {{
  view: {{ extend: (obj) => obj }},
  dom: {{}},
  rpc: {{ declare: () => () => Promise.resolve({{}}) }},
  poll: {{}},
  fs: {{ read: () => Promise.resolve(''), exec: () => Promise.resolve({{ code: 0, stdout: '' }}) }},
  ui: {{}},
  E: () => ({{}}),
  L: {{ bind: (fn, s) => fn.bind(s) }},
  Object, Array, Number, String, Math, Date, Promise, RegExp, parseInt, parseFloat, isFinite
}};
const tm = vm.runInNewContext('(function(){{\\n' + src + '\\n}})();', ctx);

assert.equal(tm.handleSave, null);
assert.equal(tm.handleSaveApply, null);
assert.equal(tm.handleReset, null);

const s1 = tm._parseProcStat(
  'cpu  100 0 50 800 0 10 40 0\\n' +
  'cpu0 25 0 10 200 0 5 10 0\\n' +
  'cpu1 75 0 40 600 0 5 30 0\\n'
);
const s2 = tm._parseProcStat(
  'cpu  120 0 60 880 0 15 125 0\\n' +
  'cpu0 25 0 15 210 0 10 170 0\\n' +
  'cpu1 95 0 45 670 0 5 35 0\\n'
);
const cpuRes = tm._calcCpuStats(s1, s2);
assert.equal(cpuRes.cores.length, 2);
assert.ok(cpuRes.total.usedPct > 50 && cpuRes.total.usedPct < 70);
assert.ok(cpuRes.cores[0].sirqPct > 75, 'core 0 must show SoftIRQ saturation');
assert.equal(cpuRes.bottleneckCore, 0, 'must detect asymmetric SoftIRQ bottleneck on core 0');

const mem = tm._parseProcMeminfo(
  'MemTotal:        262144 kB\\nMemFree:          32768 kB\\nMemAvailable:    131072 kB\\nBuffers:          16384 kB\\nCached:           65536 kB\\nSReclaimable:      8192 kB\\nShmem:             2048 kB\\nSwapTotal:        65536 kB\\nSwapFree:         49152 kB\\n'
);
assert.equal(mem.usedRealKb, 131072);
assert.equal(mem.swapUsedKb, 16384);
assert.equal(Math.round(mem.usedPct), 50);

const n1 = tm._parseProcNetDev(
  'Inter-|   Receive | Transmit\\n' +
  'lo: 100 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0\\n' +
  'eth1: 1000000 1000 0 2 0 0 0 0 500000 500 0 0 0 0 0 0\\n' +
  'pppoe-wan: 1000000 1000 0 0 0 0 0 0 500000 500 0 0 0 0 0 0\\n'
);
const n2 = tm._parseProcNetDev(
  'Inter-|   Receive | Transmit\\n' +
  'lo: 200 2 0 0 0 0 0 0 200 2 0 0 0 0 0 0\\n' +
  'eth1: 26000000 20000 0 2 0 0 0 0 5500000 5500 0 0 0 0 0 0\\n' +
  'pppoe-wan: 1500000 1500 0 0 0 0 0 0 700000 700 0 0 0 0 0 0\\n'
);
assert.equal(n2.lo, undefined, 'lo must be excluded');
const rates = tm._computeNetRates(n1, n2, 2.0);
assert.equal(rates.eth1.rxBps, 100000000); // (25MB * 8) / 2s = 100 Mbps
assert.equal(rates.eth1.rxPps, 9500);

const topo = tm._resolveWanTopology(
  {{ interface: [{{ interface: 'wan', up: true, l3_device: 'pppoe-wan', device: 'eth1' }}] }},
  {{ values: {{ wan: {{ '.type': 'interface', proto: 'pppoe', device: 'eth1' }} }} }}
);
const wanR = tm._resolveWanRates(rates, topo);
assert.equal(wanR.totalDownBps, 100000000, 'must reconcile physical eth1 rate when PPE bypasses pppoe-wan');
assert.equal(wanR.perWan[0].offloadBypassed, true);

assert.equal(tm._shouldPauseForIdle(1000, false), 'active');
assert.equal(tm._shouldPauseForIdle(300000, false), 'idle_slow');
assert.equal(tm._shouldPauseForIdle(1200000, false), 'idle_paused');
assert.equal(tm._shouldPauseForIdle(1200000, true), 'active');
console.log('telemetry.js unit assertions passed');
"""
        res = subprocess.run(["node", "-e", node_test], capture_output=True, text=True, timeout=10)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)

    def test_06_lifecycle_tiered_polling_and_idle_backoff_in_node(self):
        lc_path = REPO / "src/modules/lifecycle.js"
        node_test = f"""
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const src = fs.readFileSync({json.dumps(str(lc_path))}, 'utf8');
let uciCalls = 0, nlbwCalls = 0, lanCalls = 0;
const ctx = {{
  window: {{ _arkTxState: {{ epoch: 0 }}, clearTimeout() {{}}, setTimeout() {{}}, clearInterval() {{}} }},
  fs: {{
    read: () => Promise.resolve(''),
    exec: (bin, args) => {{
      const cmd = args && args[0];
      if (bin === '/usr/libexec/nlbwmon-action') nlbwCalls++;
      if (cmd === 'lan-status') lanCalls++;
      return Promise.resolve({{ code: 0, stdout: '{{}}' }});
    }}
  }},
  safe: (p, fb) => Promise.resolve(p).catch(() => fb),
  callSystemInfo: () => Promise.resolve({{}}),
  callInterfaceDump: () => Promise.resolve({{ interface: [] }}),
  callDHCPLeases: () => Promise.resolve({{ dhcp_leases: [] }}),
  callUciGet: () => {{ uciCalls++; return Promise.resolve({{ values: {{}} }}); }},
  callWirelessStatus: () => Promise.resolve({{}}),
  callHostHints: () => Promise.resolve({{}}),
  callDeviceStatus: () => Promise.resolve({{}}),
  callAssocList: () => Promise.resolve({{ results: [] }}),
  callSurvey: () => Promise.resolve({{ results: [] }}),
  callMwanStatus: () => Promise.resolve({{}}),
  wifiTopology: () => ({{ mainIfnames: [], guestIfnames: [], survey2: '', survey5: '', ifaceMeta: {{}} }}),
  lanPortsFromNetwork: () => [],
  getActiveWanList: () => [],
  getPingTargetInfo: () => ({{ target: '1.1.1.1' }}),
  isSatelliteOrAp: () => false,
  values: (x) => (x && x.values) || {{}},
  iface: () => ({{}}),
  L: {{ bind: (fn, s) => fn.bind(s) }},
  Promise, Object, JSON, Date, Math
}};
vm.runInNewContext(src + '\\nthis.methods = lifecycleMethods;', ctx);
const view = Object.assign(Object.create(ctx.methods), {{
  capabilities: {{ features: {{ nlbwmon: {{ active: true }} }} }},
  devicesExpanded: () => false
}});

(async () => {{
  view._lastUserActivityAt = Date.now();
  assert.equal(view.adaptiveRefreshSeconds({{ system: {{ memory: {{ total: 268435456, available: 134217728 }} }} }}), 3);
  view._lastUserActivityAt = Date.now() - 200000;
  assert.equal(view.adaptiveRefreshSeconds({{}}), 10, 'must back off to 10s after 3m idle');
  view._lastUserActivityAt = Date.now() - 950000;
  assert.equal(view.adaptiveRefreshSeconds({{}}), 30, 'must back off to 30s after 15m idle');

  view._lastUserActivityAt = Date.now();
  const d1 = await view.fetchData(false, false);
  view.currentData = d1;
  assert.ok(uciCalls >= 7, 'initial/full poll fetches UCI configs');
  assert.equal(lanCalls, 1);

  const prevUci = uciCalls, prevNlbw = nlbwCalls, prevLan = lanCalls;
  await view.fetchData(false, true);
  assert.equal(uciCalls, prevUci, 'fastPollOnly within 15s reuses cached UCI');
  assert.equal(nlbwCalls, prevNlbw, 'fastPollOnly skips nlbwmon when devices collapsed');
  assert.equal(lanCalls, prevLan, 'fastPollOnly reuses cached lan-status');

  // Transaction epoch increment must force slow refresh even on fastPollOnly
  ctx.window._arkTxState.epoch = 1;
  await view.fetchData(false, true);
  assert.ok(uciCalls > prevUci, 'epoch change forces slow config refresh');
  console.log('lifecycle.js optimization assertions passed');
}})();
"""
        res = subprocess.run(["node", "-e", node_test], capture_output=True, text=True, timeout=10)
        self.assertEqual(res.returncode, 0, res.stderr + res.stdout)

    def test_07_cockpit_and_telemetry_navigation_shortcuts(self):
        render_js = (REPO / "src/modules/render.js").read_text(encoding="utf-8")
        tm_js = (REPO / "root/www/luci-static/resources/view/equipe-dashboard/telemetry.js").read_text(encoding="utf-8")
        self.assertIn("ex-v2-nav-telemetry", render_js)
        self.assertIn("ex-health-telemetry-btn", render_js)
        self.assertIn("status/ark-telemetry", render_js)
        self.assertIn("ark-tm-back-cockpit", tm_js)
        self.assertIn("admin/equipe-dashboard", tm_js)

    def test_08_processes_cpu_and_rss_telemetry(self):
        with tempfile.TemporaryDirectory() as td:
            proc_dir = pathlib.Path(td) / "proc"
            for pid in ["101", "202", "303"]:
                (proc_dir / pid).mkdir(parents=True, exist_ok=True)
            (proc_dir / "meminfo").write_text(
                "MemTotal:        1000000 kB\nMemAvailable:     750000 kB\n",
                encoding="utf-8",
            )
            (proc_dir / "stat").write_text(
                "cpu  1000 0 200 8000 0 0 800 0\n"
                "cpu0 500 0 100 4000 0 0 400 0\n"
                "cpu1 500 0 100 4000 0 0 400 0\n",
                encoding="utf-8",
            )
            (proc_dir / "101" / "stat").write_text(
                "101 (AdGuardHome) R 1 101 101 0 -1 0 0 0 0 0 450 150 0 0 20 0 4 0 100 104857600 12800\n",
                encoding="utf-8",
            )
            (proc_dir / "202" / "stat").write_text(
                "202 (kworker/0:1 (events)) S 2 0 0 0 -1 0 0 0 0 0 0 85 0 0 20 0 1 0 50 0 0\n",
                encoding="utf-8",
            )
            (proc_dir / "303" / "stat").write_text(
                "303 (dnsmasq) S 1 303 303 0 -1 0 0 0 0 0 20 10 0 0 20 0 1 0 80 4194304 512\n",
                encoding="utf-8",
            )
            env = os.environ.copy()
            env["ARK_ROOT"] = td
            res = subprocess.run(
                [str(REPO / "root/usr/sbin/equipe-dashboard-control"), "system-processes-telemetry"],
                capture_output=True,
                text=True,
                env=env,
                timeout=10,
            )
            self.assertEqual(res.returncode, 0, res.stderr)
            d = json.loads(res.stdout)
            self.assertEqual(d["cores"], 2)
            self.assertEqual(d["cpu_total_ticks"], 10000)
            self.assertEqual(d["total_count"], 3)
            self.assertEqual(d["running_count"], 1)
            self.assertEqual(len(d["top_rss"]), 2)
            self.assertEqual(len(d["processes"]), 3)
            by_pid = {p["pid"]: p for p in d["processes"]}
            self.assertEqual(by_pid[202]["name"], "kworker/0:1 (events)")
            self.assertEqual(by_pid[202]["ticks"], 85)
            self.assertEqual(by_pid[101]["rss_kb"], 51200)

        tm_js_path = REPO / "root/www/luci-static/resources/view/equipe-dashboard/telemetry.js"
        node_test = f"""
const assert = require('assert');
const vm = require('vm');
const fs = require('fs');
let src = fs.readFileSync({json.dumps(str(tm_js_path))}, 'utf8');
src = src.replace(/^\\s*'require\\s+[^']+';?\\s*$/gm, '');
const ctx = {{
  view: {{ extend: (o) => o }},
  dom: {{}},
  rpc: {{ declare: () => () => Promise.resolve({{}}) }},
  poll: {{}},
  fs: {{ read: () => Promise.resolve(''), exec: () => Promise.resolve({{}}) }},
  ui: {{}},
  document: undefined,
  window: undefined,
  L: {{ env: {{}}, url: (u) => u, resource: (u) => u, bind: (fn, s) => fn.bind(s) }},
  E: (t, a, c) => ({{ tag: t, attrs: a, children: c }}),
  Math, Number, String, Array, Object, Promise, JSON, Date
}};
vm.runInNewContext('(function(){{\\n' + src + '\\n}})();', {{
  ...ctx,
  view: {{ extend: (o) => {{ ctx.viewObj = o; return o; }} }}
}});
const inst = Object.create(ctx.viewObj);
inst._applyProcessSnapshot({{
  cpu_total_ticks: 10000,
  cores: 2,
  total_count: 3,
  running_count: 1,
  sleeping_count: 2,
  processes: [
    {{ pid: 101, ppid: 1, name: 'AdGuardHome', state: 'R', threads: 4, ticks: 600, rss_kb: 51200, percent: 5.1 }},
    {{ pid: 202, ppid: 2, name: 'kworker/0:1', state: 'S', threads: 1, ticks: 100, rss_kb: 0, percent: 0.0 }},
    {{ pid: 303, ppid: 1, name: 'dnsmasq', state: 'S', threads: 1, ticks: 30, rss_kb: 2048, percent: 0.2 }}
  ]
}});
assert.equal(inst._procHasCpuDelta, false);
const items = inst._applyProcessSnapshot({{
  cpu_total_ticks: 11000,
  cores: 2,
  total_count: 3,
  running_count: 1,
  sleeping_count: 2,
  processes: [
    {{ pid: 101, ppid: 1, name: 'AdGuardHome', state: 'R', threads: 4, ticks: 850, rss_kb: 51200, percent: 5.1 }},
    {{ pid: 202, ppid: 2, name: 'kworker/0:1', state: 'S', threads: 1, ticks: 400, rss_kb: 0, percent: 0.0 }},
    {{ pid: 303, ppid: 1, name: 'dnsmasq', state: 'S', threads: 1, ticks: 40, rss_kb: 90000, percent: 9.0 }}
  ]
}});
assert.equal(inst._procHasCpuDelta, true);
const byCpu = inst._sortAndFilterProcesses(items, 'cpu', '');
assert.equal(byCpu[0].pid, 202);
assert.ok(Math.abs(byCpu[0].cpuPct - 30.0) < 0.01);
assert.ok(Math.abs(byCpu[0].corePct - 60.0) < 0.01);
const byRam = inst._sortAndFilterProcesses(items, 'ram', '');
assert.equal(byRam[0].pid, 303);
const byFilter = inst._sortAndFilterProcesses(items, 'name', 'guard');
assert.equal(byFilter.length, 1);
assert.equal(byFilter[0].pid, 101);
console.log('telemetry process CPU delta & sorting assertions passed');
"""
        node_res = subprocess.run(["node", "-e", node_test], capture_output=True, text=True, timeout=10)
        self.assertEqual(node_res.returncode, 0, node_res.stderr + node_res.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
