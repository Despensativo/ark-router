#!/usr/bin/env python3
"""Regression tests for RPC batch isolation, cache invalidation, fast features & stations."""

import json
import os
import shutil
import stat
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parents[1]
CONTROL = REPO / "root/usr/sbin/equipe-dashboard-control"
ARK_TURBO = REPO / "root/usr/share/rpcd/ucode/ark.turbo"
TURBO_CLI = REPO / "root/usr/sbin/ark-turbo-telemetry"


class TestHomeRpcAndCaches(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def test_01_hw_static_v3_invalidation_and_cleanup_guards(self):
        """ark-hw-static-v3.json must be invalidated on network/board mtime and in hotplug/common/network."""
        for rel in (
            "root/usr/lib/ark/common.sh",
            "root/usr/lib/ark/modules/network.sh",
            "root/usr/lib/ark/modules/network_ipv6_mwan.sh",
            "root/etc/hotplug.d/iface/95-ark-cache-invalidate",
            "root/etc/hotplug.d/net/95-ark-cache-invalidate",
        ):
            txt = (REPO / rel).read_text(encoding="utf-8")
            self.assertIn("ark-hw-static-v3.json", txt, f"{rel} missing ark-hw-static-v3.json cleanup")

        # ark.turbo and ark-turbo-telemetry must check network/board mtime & record ts
        turbo_src = ARK_TURBO.read_text(encoding="utf-8")
        cli_src = TURBO_CLI.read_text(encoding="utf-8")
        self.assertIn("hw_configs_newer_than", turbo_src)
        self.assertIn("hw_configs_newer_than", cli_src)
        self.assertIn("ts: get_now_epoch()", cli_src)

        # Runtime check of ark_invalidate_caches()
        hw_v3 = self.root / "tmp/ark-hw-static-v3.json"
        perf_v3 = self.root / "tmp/ark-perf-static-v3.json"
        hw_v3.parent.mkdir(parents=True, exist_ok=True)
        hw_v3.write_text('{"stale":true}\n', encoding="utf-8")
        perf_v3.write_text('{"stale":true}\n', encoding="utf-8")
        res = self.sb.run_sh('. "$ARK_LIB_DIR/common.sh"\nark_invalidate_caches\n')
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertFalse(hw_v3.exists())
        self.assertFalse(perf_v3.exists())

        # Optional live ucode check if ucode binary exists on host
        if shutil.which("ucode"):
            boot_id = "boot-test-123"
            (self.root / "proc/sys/kernel/random").mkdir(parents=True, exist_ok=True)
            (self.root / "proc/sys/kernel/random/boot_id").write_text(boot_id + "\n", encoding="utf-8")
            net_cfg = self.root / "etc/config/network"
            net_cfg.parent.mkdir(parents=True, exist_ok=True)
            net_cfg.write_text("config interface 'wan'\n", encoding="utf-8")
            # Seed file created BEFORE network change, with NO ts field (upgraded router simulation)
            hw_v3.write_text(
                json.dumps({"boot_id": boot_id, "hw": {"model": "OldPortMap", "cpu": {}, "ports": {"eth1": {}}}}),
                encoding="utf-8",
            )
            now = int(time.time())
            os.utime(hw_v3, (now - 60, now - 60))
            os.utime(net_cfg, (now - 5, now - 5))
            seed_cmd = self.root / "bin/mock-hw-seed.sh"
            seed_cmd.parent.mkdir(parents=True, exist_ok=True)
            seed_cmd.write_text(
                '#!/bin/sh\necho \'{"model":"NewPortMap","cpu":{},"ports":{"lan1":{}}}\'\n',
                encoding="utf-8",
            )
            seed_cmd.chmod(0o755)
            env = dict(os.environ, ARK_ROOT=str(self.root), ARK_TURBO_HW_SEED_CMD=str(seed_cmd))
            r1 = subprocess.run(["ucode", str(TURBO_CLI), "hw-info"], env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(r1.returncode, 0, r1.stderr)
            d1 = json.loads(r1.stdout)
            self.assertEqual(d1["model"], "NewPortMap")
            cached_after = json.loads(hw_v3.read_text(encoding="utf-8"))
            self.assertGreater(cached_after.get("ts", 0), 0)

    def test_02_features_fast_path_skips_common_and_respects_mtime_and_force(self):
        with tempfile.TemporaryDirectory(prefix="ark_feat_fp_") as td:
            iso = Path(td)
            tmp = iso / "tmp"
            lib = iso / "lib"
            etc_cfg = iso / "etc/config"
            tmp.mkdir(parents=True, exist_ok=True)
            lib.mkdir(parents=True, exist_ok=True)
            etc_cfg.mkdir(parents=True, exist_ok=True)
            (lib / "common.sh").write_text("exit 88\n", encoding="utf-8")
            cache = tmp / "ark-features.cache"
            cache.write_text('{"features":{"cached":true}}\n', encoding="utf-8")
            os.chmod(cache, 0o600)
            net_cfg = etc_cfg / "network"
            net_cfg.write_text("config interface 'lan'\n", encoding="utf-8")
            now = int(time.time())
            os.utime(net_cfg, (now - 30, now - 30))
            os.utime(cache, (now - 5, now - 5))

            env = dict(os.environ, ARK_ROOT=str(iso), ARK_LIB_DIR=str(lib))
            # Warm hit skips common.sh
            r_hit = subprocess.run(["sh", str(CONTROL), "features"], env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(r_hit.returncode, 0, r_hit.stderr)
            self.assertEqual(r_hit.stdout.strip(), '{"features":{"cached":true}}')

            # Force bypasses fast-path
            r_force = subprocess.run(["sh", str(CONTROL), "features", "force"], env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(r_force.returncode, 88)

            # Newer config invalidates fast-path
            os.utime(net_cfg, (now + 2, now + 2))
            r_stale = subprocess.run(["sh", str(CONTROL), "features"], env=env, capture_output=True, text=True, timeout=5)
            self.assertEqual(r_stale.returncode, 88)

        # Full run keeps 0600 permissions
        r_full = self.sb.run_control("features", "force")
        self.assertEqual(r_full.returncode, 0, r_full.stderr)
        parsed = json.loads(r_full.stdout)
        self.assertIn("features", parsed)
        self.assertEqual(stat.S_IMODE((self.root / "tmp/ark-features.cache").stat().st_mode), 0o600)

    def test_03_mwan_status_fast_reports_unknown_when_tracker_stopped(self):
        self.sb.uci_set("mwan3.wan=interface")
        res = self.sb.run_control("mwan-status-fast")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        wan = data["interfaces"]["wan"]
        self.assertEqual(wan["status"], "unknown")
        self.assertFalse(wan["running"])
        self.assertFalse(wan["up"])

    def test_04_device_stations_single_pass_awk_quotes_and_fallback(self):
        self.sb.uci_set("wireless.radio0=wifi-device")
        self.sb.uci_set("wireless.radio0.band=2g")
        self.sb.uci_set("wireless.default_radio0=wifi-iface")
        self.sb.uci_set("wireless.default_radio0.device=radio0")
        self.sb.uci_set("wireless.default_radio0.mode=ap")
        self.sb.uci_set("wireless.default_radio0.network=lan")
        self.sb.uci_set("wireless.default_radio0.ssid=Bob's \"Ark\" WiFi")

        leases = self.root / "tmp/dhcp.leases"
        leases.write_text("123456 aa:bb:cc:11:22:33 192.168.73.50 GamePC *\n", encoding="utf-8")
        arp = self.root / "proc/net/arp"
        arp.parent.mkdir(parents=True, exist_ok=True)
        arp.write_text(
            "IP address HW type Flags HW address Mask Device\n"
            "192.168.73.99 0x1 0x2 de:ad:be:ef:00:01 * br-lan\n",
            encoding="utf-8",
        )
        iw_bin = Path(self.sb.bin_dir) / "iw"
        iw_bin.write_text(
            """#!/bin/sh
if [ "$1" = "dev" ] && [ -z "${2:-}" ]; then
    printf 'phy#0\\n\\tInterface phy0-ap0\\n\\t\\ttype AP\\n'
elif [ "$1" = "dev" ] && [ "$2" = "phy0-ap0" ] && [ "$3" = "info" ]; then
    printf '\\tssid Bob\\047s "Ark" WiFi\\n'
elif [ "$1" = "dev" ] && [ "$2" = "phy0-ap0" ] && [ "$3" = "station" ]; then
    printf 'Station aa:bb:cc:11:22:33 (on phy0-ap0)\\n'
    printf '\\tsignal: -42 dBm\\n'
    printf '\\trx bytes: 12345\\n'
    printf '\\ttx bytes: 67890\\n'
    printf '\\ttx bitrate: 1200.9 MBit/s 80MHz HE-MCS 11 HE-NSS 2\\n'
fi
""",
            encoding="utf-8",
        )
        iw_bin.chmod(0o755)
        res = self.sb.run_control("device-stations")
        self.assertEqual(res.returncode, 0, res.stderr)
        data = json.loads(res.stdout)
        self.assertEqual(data["main_wifi_count"], 1)
        self.assertEqual(data["total_wired_count"], 1)
        st = data["stations"][0]
        self.assertEqual(st["mac"], "AA:BB:CC:11:22:33")
        self.assertEqual(st["ip"], "192.168.73.50")
        self.assertEqual(st["name"], "GamePC")
        self.assertEqual(st["ssid"], 'Bob\'s "Ark" WiFi')
        self.assertEqual(st["generation"], "wifi6")
        self.assertEqual(st["qam"], "1024-QAM (1K)")
        self.assertEqual(st["width"], "80 MHz")
        self.assertEqual(data["wired"][0]["mac"], "DE:AD:BE:EF:00:01")

    def test_05_lifecycle_js_batch_isolation_and_non_poisoning(self):
        lifecycle_js = REPO / "src/modules/lifecycle.js"
        node_code = r"""
const fs = require('fs'), vm = require('vm');
const src = fs.readFileSync(process.argv[1], 'utf8');
let execCalls = [];
let failNext = false;
let timers = [];
const sandbox = {
  console, Date, Math, Object, Array, String, Number, JSON, Promise, Error,
  setTimeout: (fn, ms) => { timers.push({ fn, ms }); return timers.length; },
  clearTimeout: () => {},
  setInterval: () => 1,
  clearInterval: () => {},
  window: { setTimeout: (fn, ms) => { timers.push({ fn, ms }); return timers.length; }, clearTimeout: () => {}, _arkTxState: { epoch: 1 }, ARK_VERSION: '3.0.0' },
  document: { documentElement: { lang: 'pt-br', style: { setProperty: () => {} }, setAttribute: () => {} }, body: { contains: () => true }, getElementById: () => null },
  sessionStorage: { _m: {}, getItem(k) { return this._m[k] || null; }, setItem(k, v) { this._m[k] = v; }, removeItem(k) { delete this._m[k]; } },
  navigator: { language: 'pt-BR' },
  L: { resolveDefault: (p, fb) => Promise.resolve(p).catch(() => fb), bind: (fn, ctx) => fn.bind(ctx) },
  _t: s => s,
  safe: (p, fb) => Promise.resolve(p).catch(() => fb),
  rpc: { declare: () => null },
  fs: {
    read: (p) => Promise.resolve(p.includes('thermal') ? '42000' : ''),
    exec: (cmd, args) => {
      execCalls.push(args[0]);
      if (failNext) return Promise.reject(new Error('timeout'));
      if (args[0] === 'features') return Promise.resolve({ code: 0, stdout: JSON.stringify({ language: 'pt-br', update: { current: '3.0.0' }, features: { sqm: { installed: true, active: true } } }) });
      if (args[0] === 'device-stations') return Promise.resolve({ code: 0, stdout: JSON.stringify({ main_wifi_count: 1, guest_wifi_count: 0, total_wifi_count: 1, total_wired_count: 0, stations: [{ mac: 'AA:BB:CC:DD:EE:01', ifname: 'phy0-ap0', ssid: 'ARK', band: '5g', band_label: '5 GHz', signal: -45, rx_bytes: 10, tx_bytes: 20, is_guest: false }], wired: [] }) });
      if (args[0] === 'device-fingerprints') return Promise.resolve({ code: 0, stdout: JSON.stringify({ 'aa:bb:cc:dd:ee:01': { os: 'Linux' } }) });
      if (args[0] === 'lan-status') return Promise.resolve({ code: 0, stdout: JSON.stringify({ ipaddr: '192.168.73.1' }) });
      if (args[0] === 'system-perf-status') return Promise.resolve({ code: 0, stdout: JSON.stringify({ conntrack_count: 12 }) });
      return Promise.resolve({ code: 0, stdout: '{}' });
    }
  },
  callSystemBoard: () => Promise.resolve({ model: 'TestBoard' }),
  callSystemInfo: () => failNext ? Promise.reject(new Error('timeout')) : Promise.resolve({ uptime: 123, memory: { total: 1000, available: 500 }, load: [65535] }),
  callInterfaceDump: () => failNext ? Promise.reject(new Error('timeout')) : Promise.resolve({ interface: [{ interface: 'wan', up: true }] }),
  callDHCPLeases: () => Promise.resolve({ dhcp_leases: [] }),
  callUciGet: (pkg) => failNext ? Promise.reject(new Error('timeout')) : Promise.resolve({ values: { main: { enabled: '1', pkg } } }),
  callWirelessStatus: () => Promise.resolve({}),
  callHostHints: () => Promise.resolve({}),
  callDeviceStatus: () => Promise.resolve({}),
  callAssocList: () => Promise.resolve({ results: [] }),
  callSurvey: () => Promise.resolve({ results: [] }),
  callIwInfo: () => Promise.resolve({}),
  callMwanStatus: () => Promise.resolve({}),
  values: (o) => (o && o.values) || {},
  wifiTopology: () => ({ mainIfnames: [], guestIfnames: [], ifaceMeta: {} }),
  lanPortsFromNetwork: () => [],
  getPingTargetInfo: () => ({ target: 'cloudflare', customIp: '' }),
  getActiveWanList: () => [{ iface: 'wan', domId: 'wan' }],
  iface: (dump, n) => ((dump && dump.interface) || []).find(i => i.interface === n) || {},
  isSatelliteOrAp: () => false,
  isPollingSuppressed: () => false,
  resolvePingTarget: () => '1.1.1.1',
  installArkTransactionCoordinator: () => {},
  loadDashboardLanguage: () => Promise.resolve()
};
vm.runInNewContext(src + '\nthis.lm = lifecycleMethods;', sandbox);
const inst = Object.assign({}, sandbox.lm);
inst.update = function(d) { this.currentData = d; };
inst.applyAppearance = () => {};
inst.isEconomicHardware = () => true;
inst.devicesExpanded = () => false;

(async () => {
  const loadP = inst.load();
  // Drain timer 0 (features sequential macrotask)
  await new Promise(r => setImmediate(r));
  if (execCalls.includes('device-stations') || execCalls.includes('device-fingerprints') || execCalls.includes('features')) {
    console.error('Slow exec leaked into initial critical batch:', execCalls);
    process.exit(1);
  }
  while (timers.length) {
    const t = timers.shift();
    if (t.ms === 0) t.fn();
  }
  const loaded = await loadP;
  inst.capabilities = loaded[2];
  inst.currentData = loaded[3];
  // Run deferred hydration timers (80ms)
  for (const t of timers.splice(0)) t.fn();
  await new Promise(r => setImmediate(r));
  await new Promise(r => setImmediate(r));
  await new Promise(r => setImmediate(r));
  if (inst.currentData.system.uptime !== 123) { console.error('Missing initial uptime'); process.exit(1); }
  if (!inst.currentData.deviceStations || inst.currentData.deviceStations.main_wifi_count !== 1) { console.error('Deferred stations missing:', inst.currentData.deviceStations); process.exit(1); }
  if (!inst.currentData.deviceFingerprints['AA:BB:CC:DD:EE:01']) { console.error('Deferred fingerprints missing'); process.exit(1); }
  // Now simulate total timeout on poll -> MUST preserve previous valid data!
  failNext = true;
  const afterFail = await inst.fetchData(false, false);
  if (afterFail.system.uptime !== 123) { console.error('Timeout poisoned system.uptime:', afterFail.system); process.exit(1); }
  if (!afterFail.networkConfig.values.main) { console.error('Timeout poisoned networkConfig:', afterFail.networkConfig); process.exit(1); }
  if (!afterFail.arkShaperConfig.values.main) { console.error('Timeout poisoned arkShaperConfig:', afterFail.arkShaperConfig); process.exit(1); }
  if (afterFail.deviceStations.main_wifi_count !== 1) { console.error('Timeout poisoned deviceStations'); process.exit(1); }
  process.exit(0);
})().catch(e => { console.error(e); process.exit(1); });
"""
        p = subprocess.run(["node", "-e", node_code, str(lifecycle_js)], capture_output=True, text=True, timeout=10)
        self.assertEqual(p.returncode, 0, p.stderr + p.stdout)


if __name__ == "__main__":
    unittest.main()
