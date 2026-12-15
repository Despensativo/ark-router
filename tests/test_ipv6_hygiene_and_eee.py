#!/usr/bin/env python3
"""
ARK Router Automated Test Suite — Fase 0C Backend + Fase 0B Frontend (B8)
Validates:
1. IPv6 hygiene loop fix in common.sh (expired PIO filtering time <= now + stale-PIO signature dedup)
   and 10-ark-ipv6-hygiene / 15-ark-ipv6-hygiene double-pass gating via /tmp/ark-ipv6-last-prefix.
2. Acer Predator Connect W6x (acer,predator-w6x*) eth1 EEE skip in hw-tune.sh.
3. Frontend B8 6 GHz fixes in helpers.js, lifecycle.js, and wifi.js (no wirelessTopology typo,
   survey6/scan6 collection, ch6Select regulatory PSC + callFreqList filtering, analyzeChannels
   U_ext - tx_time + RSSI, toggleAutoChannels/updateWifi 6 GHz, tx6 in txpower_balanced & pill).
"""
import json
import os
import shutil
import subprocess
import time
import unittest
from pathlib import Path

from test_harness import RouterSandbox

REPO = Path(__file__).resolve().parent.parent
HP15 = REPO / "root/etc/hotplug.d/iface/15-ark-ipv6-hygiene"
ODHCP10 = REPO / "root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene"
HELPERS_JS = REPO / "src/core/helpers.js"
LIFECYCLE_JS = REPO / "src/modules/lifecycle.js"
WIFI_JS = REPO / "src/modules/wifi.js"


class TestIpv6HygieneEeeAndB8(unittest.TestCase):
    def setUp(self):
        self.sb = RouterSandbox()
        self.root = Path(self.sb.temp_dir)

    def tearDown(self):
        self.sb.cleanup()

    def _spy(self, name, body):
        path = Path(self.sb.bin_dir) / name
        path.unlink(missing_ok=True)
        path.write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        path.chmod(0o755)
        return path

    def _setup_ipv6_env(self, active_pfx="2804:14c:123:2e70::", active_canon="2804:014c:0123:2e70"):
        pio_dir = self.root / "tmp/odhcpd-piodir"
        pio_dir.mkdir(parents=True, exist_ok=True)
        odhcpd_log = self.root / "tmp/odhcpd.log"
        logger_log = self.root / "tmp/logger.log"
        odhcpd_init = self.root / "etc/init.d/odhcpd"
        odhcpd_init.parent.mkdir(parents=True, exist_ok=True)
        odhcpd_init.write_text(f'#!/bin/sh\necho "$*" >> "{odhcpd_log}"\n', encoding="utf-8")
        odhcpd_init.chmod(0o755)
        self._spy("ubus", f'echo \'{{"ipv6-prefix-assignment":[{{"address":"{active_pfx}"}}]}}\'')
        self._spy("jsonfilter", f"echo '{active_pfx}'")
        self._spy("ip", "exit 0")
        self._spy("logger", f'echo "$*" >> "{logger_log}"')
        if active_canon is not None:
            (self.root / "tmp/ark-active-lan-v6pfx").write_text(f"{active_canon}\n", encoding="utf-8")
        return pio_dir, odhcpd_log, logger_log

    def test_01_ipv6_hygiene_expired_pios_zero_reloads(self):
        """PIOs expirados (time <= now, ex. 2e54/2e61 no 73.1) nao disparam reload nem spam no logger."""
        pio_dir, odhcpd_log, logger_log = self._setup_ipv6_env()
        now = int(time.time())
        pio_file = pio_dir / "odhcpd.pio.br-lan"
        pio_payload = {
            "slaac": [
                {"prefix": "2804:14c:123:2e54::/64", "length": 64, "time": now - 43200},
                {"prefix": "2804:14c:123:2e61::/64", "length": 64, "time": now - 36000},
                {"prefix": "2804:14c:123:2e70::/64", "length": 64, "time": now + 3600},
            ]
        }
        pio_file.write_text(json.dumps(pio_payload, indent=2) + "\n", encoding="utf-8")

        res = self.sb.run_sh(
            'ARK_IPV6_HYGIENE_TEST=1\nexport ARK_IPV6_HYGIENE_TEST\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_ipv6_prefix_hygiene\n'
            'rm -f "$ARK_ROOT/tmp/ark-ipv6-hygiene-core.ts"\n'
            'ark_ipv6_prefix_hygiene\n'
            'ARK_IPV6_HYGIENE_FORCE=1 ark_ipv6_prefix_hygiene\n'
        )
        self.assertEqual(res.returncode, 0, res.stderr)
        self.assertTrue(pio_file.is_file(), "RFC 9096 §3.5: arquivo PIO jamais deve ser apagado")
        reloads = odhcpd_log.read_text(encoding="utf-8").splitlines() if odhcpd_log.exists() else []
        logs = logger_log.read_text(encoding="utf-8").splitlines() if logger_log.exists() else []
        self.assertEqual(reloads, [], f"Esperado 0 reloads com PIOs expirados, obteve: {reloads}")
        self.assertEqual(logs, [], f"Esperado 0 logs redundantes com PIOs expirados, obteve: {logs}")

    def test_02_ipv6_hygiene_active_stale_pio_one_reload_then_dedup(self):
        """PIO obsoleto ativo (time > now): 1 reload na 1a chamada, 0 reloads na 2a, novo reload so se assinatura mudar."""
        pio_dir, odhcpd_log, logger_log = self._setup_ipv6_env()
        now = int(time.time())
        pio_file = pio_dir / "odhcpd.pio.br-lan"
        sig_file = self.root / "tmp/ark-ipv6-stale-pios.sig"

        pio_file.write_text(
            json.dumps({
                "slaac": [
                    {"prefix": "2804:14c:123:2e88::/64", "length": 64, "time": now + 3600},
                    {"prefix": "2804:14c:123:2e70::/64", "length": 64, "time": now + 3600},
                ]
            }) + "\n",
            encoding="utf-8",
        )

        # 1a chamada -> 1 reload; limpa debounce .ts; 2a chamada com mesma assinatura -> 0 reloads extras
        res1 = self.sb.run_sh(
            'ARK_IPV6_HYGIENE_TEST=1\nexport ARK_IPV6_HYGIENE_TEST\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_ipv6_prefix_hygiene\n'
            'rm -f "$ARK_ROOT/tmp/ark-ipv6-hygiene-core.ts"\n'
            'ark_ipv6_prefix_hygiene\n'
        )
        self.assertEqual(res1.returncode, 0, res1.stderr)
        self.assertTrue(pio_file.is_file())
        self.assertTrue(sig_file.is_file())
        self.assertEqual(sig_file.read_text(encoding="utf-8").strip(), "2804:014c:0123:2e88")
        self.assertEqual(odhcpd_log.read_text(encoding="utf-8").splitlines(), ["reload"])
        self.assertEqual(len(logger_log.read_text(encoding="utf-8").splitlines()), 1)

        # 3a chamada com 2o PIO obsoleto ativo -> nova assinatura -> +1 reload (total 2)
        pio_file.write_text(
            json.dumps({
                "slaac": [
                    {"prefix": "2804:14c:123:2e88::/64", "length": 64, "time": now + 3600},
                    {"prefix": "2804:14c:123:2e99::/64", "length": 64, "time": now + 1800},
                    {"prefix": "2804:14c:123:2e70::/64", "length": 64, "time": now + 3600},
                ]
            }) + "\n",
            encoding="utf-8",
        )
        res2 = self.sb.run_sh(
            'ARK_IPV6_HYGIENE_TEST=1\nexport ARK_IPV6_HYGIENE_TEST\n'
            'rm -f "$ARK_ROOT/tmp/ark-ipv6-hygiene-core.ts"\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_ipv6_prefix_hygiene\n'
        )
        self.assertEqual(res2.returncode, 0, res2.stderr)
        self.assertEqual(odhcpd_log.read_text(encoding="utf-8").splitlines(), ["reload", "reload"])
        self.assertEqual(sig_file.read_text(encoding="utf-8").strip(), "2804:014c:0123:2e88 2804:014c:0123:2e99")

        # 4a chamada apos expiracao dos dois PIOs -> 0 novos reloads e limpa .sig
        pio_file.write_text(
            json.dumps({
                "slaac": [
                    {"prefix": "2804:14c:123:2e88::/64", "length": 64, "time": now - 10},
                    {"prefix": "2804:14c:123:2e99::/64", "length": 64, "time": now - 5},
                    {"prefix": "2804:14c:123:2e70::/64", "length": 64, "time": now + 3600},
                ]
            }) + "\n",
            encoding="utf-8",
        )
        res3 = self.sb.run_sh(
            'ARK_IPV6_HYGIENE_TEST=1\nexport ARK_IPV6_HYGIENE_TEST\n'
            'rm -f "$ARK_ROOT/tmp/ark-ipv6-hygiene-core.ts"\n'
            '. "$ARK_LIB_DIR/common.sh"\n'
            'ark_ipv6_prefix_hygiene\n'
        )
        self.assertEqual(res3.returncode, 0, res3.stderr)
        self.assertEqual(odhcpd_log.read_text(encoding="utf-8").splitlines(), ["reload", "reload"])
        self.assertFalse(sig_file.exists())

    def test_03_ipv6_hygiene_triggers_gate_force_second_pass(self):
        """10-ark-ipv6-hygiene (ra-updated) e 15-ark-ipv6-hygiene (ifupdate) evitam FORCE=1 se prefixo WAN nao mudou."""
        fake_lib = self.root / "fake_lib"
        fake_lib.mkdir(parents=True, exist_ok=True)
        calls_log = self.root / "tmp/hyg_trigger_calls.log"
        common_real = (REPO / "root/usr/lib/ark/common.sh").read_text(encoding="utf-8")
        # Include real ark_ipv6_expand_prefix64 + spy ark_ipv6_prefix_hygiene
        expand_fn = common_real.split("ark_ipv6_expand_prefix64() {", 1)[1].split("\n}\n", 1)[0]
        (fake_lib / "common.sh").write_text(
            f'ark_ipv6_expand_prefix64() {{\n{expand_fn}\n}}\n'
            f'ark_ipv6_prefix_hygiene() {{ printf "FORCE=%s\\n" "${{ARK_IPV6_HYGIENE_FORCE:-0}}" >> "{calls_log}"; }}\n',
            encoding="utf-8",
        )
        self._spy("sleep", "exit 0")
        last_pfx_file = self.root / "tmp/ark-ipv6-last-prefix"
        last_pfx_file.write_text("2804:014c:0123:2e70\n", encoding="utf-8")

        def wait_lines(min_lines, timeout=1.5):
            deadline = time.time() + timeout
            while time.time() < deadline:
                if calls_log.exists() and len(calls_log.read_text(encoding="utf-8").splitlines()) >= min_lines:
                    break
                time.sleep(0.05)
            time.sleep(0.15)
            return calls_log.read_text(encoding="utf-8").splitlines() if calls_log.exists() else []

        # 1. 10-ark-ipv6-hygiene ra-updated com mesmo prefixo -> apenas FORCE=0 (sem disparo duplo)
        r1 = self.sb.run_sh(
            f'ARK_LIB_DIR="{fake_lib}" PREFIXES="2804:14c:123:2e70::/64,2700,5400" /bin/sh "{ODHCP10}" wan6 ra-updated'
        )
        self.assertEqual(r1.returncode, 0, r1.stderr)
        self.assertEqual(wait_lines(1), ["FORCE=0"])

        # 2. 10-ark-ipv6-hygiene ra-updated com prefixo NOVO -> FORCE=0 + FORCE=1 e atualiza last-prefix
        calls_log.unlink()
        r2 = self.sb.run_sh(
            f'ARK_LIB_DIR="{fake_lib}" PREFIXES="2804:14c:123:2e99::/64,2700,5400" /bin/sh "{ODHCP10}" wan6 ra-updated'
        )
        self.assertEqual(r2.returncode, 0, r2.stderr)
        self.assertEqual(wait_lines(2), ["FORCE=0", "FORCE=1"])
        self.assertEqual(last_pfx_file.read_text(encoding="utf-8").strip(), "2804:014c:0123:2e99")

        # 3. 10-ark-ipv6-hygiene bound com mesmo prefixo -> mantem dupla passagem (FORCE=0 + FORCE=1)
        calls_log.unlink()
        r3 = self.sb.run_sh(
            f'ARK_LIB_DIR="{fake_lib}" PREFIXES="2804:14c:123:2e99::/64,2700,5400" /bin/sh "{ODHCP10}" wan6 bound'
        )
        self.assertEqual(r3.returncode, 0, r3.stderr)
        self.assertEqual(wait_lines(2), ["FORCE=0", "FORCE=1"])

        # 4. 15-ark-ipv6-hygiene ifupdate com mesmo prefixo via ubus -> apenas FORCE=0 (sem FORCE=1)
        calls_log.unlink()
        self._spy("ubus", 'echo \'{"ipv6-prefix":[{"address":"2804:14c:123:2e99::"}]}\'')
        self._spy("jsonfilter", "echo '2804:14c:123:2e99::'")
        r4 = self.sb.run_sh(
            f'ARK_LIB_DIR="{fake_lib}" ARK_IPV6_HYGIENE_TEST_BG=1 ACTION=ifupdate INTERFACE=wan6 /bin/sh "{HP15}"'
        )
        self.assertEqual(r4.returncode, 0, r4.stderr)
        self.assertEqual(wait_lines(1), ["FORCE=0"])

        # 5. 15-ark-ipv6-hygiene ifupdate quando prefixo muda -> FORCE=0 + FORCE=1
        calls_log.unlink()
        (self.root / "tmp/ark-ipv6-hotplug.ts").unlink(missing_ok=True)
        self._spy("ubus", 'echo \'{"ipv6-prefix":[{"address":"2804:14c:123:2eaa::"}]}\'')
        self._spy("jsonfilter", "echo '2804:14c:123:2eaa::'")
        r5 = self.sb.run_sh(
            f'ARK_LIB_DIR="{fake_lib}" ARK_IPV6_HYGIENE_TEST_BG=1 ACTION=ifupdate INTERFACE=wan6 /bin/sh "{HP15}"'
        )
        self.assertEqual(r5.returncode, 0, r5.stderr)
        self.assertEqual(wait_lines(2), ["FORCE=0", "FORCE=1"])
        self.assertEqual(last_pfx_file.read_text(encoding="utf-8").strip(), "2804:014c:0123:2eaa")

    def test_04_hw_tune_skips_ethtool_eee_eth1_on_acer_w6x(self):
        """Acer Predator W6x (acer,predator-w6x-stock) pula ethtool --show-eee em eth1, mantendo eth0/lan1."""
        sysinfo = self.root / "tmp/sysinfo"
        sysinfo.mkdir(parents=True, exist_ok=True)
        (sysinfo / "board_name").write_text("acer,predator-w6x-stock\n", encoding="utf-8")
        (sysinfo / "model").write_text("Acer Predator Connect W6x\n", encoding="utf-8")

        for ifn in ("eth0", "eth1", "lan1"):
            (self.root / "sys/class/net" / ifn).mkdir(parents=True, exist_ok=True)

        ethtool_log = self.root / "tmp/ethtool_w6x.log"
        self._spy(
            "ethtool",
            f'echo "$*" >> "{ethtool_log}"\n'
            'if [ "$1" = "--show-eee" ]; then echo "EEE status: enabled - inactive"; fi',
        )
        self.sb.uci_set("equipe_dashboard.tuning=settings")
        self.sb.uci_set("equipe_dashboard.tuning.power_save=0")

        res = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_disable_power_saving')
        self.assertEqual(res.returncode, 0, res.stderr)
        calls = ethtool_log.read_text(encoding="utf-8").splitlines()
        self.assertNotIn("--show-eee eth1", calls, "Acer W6x nao deve consultar EEE em eth1 (GPY211C)")
        self.assertNotIn("--set-eee eth1 eee off", calls)
        self.assertIn("--show-eee eth0", calls)
        self.assertIn("--show-eee lan1", calls)

        # Controle negativo: em outra placa (ex. Cudy WR3000), eth1 continua sendo checada normalmente
        ethtool_log.unlink()
        (sysinfo / "board_name").write_text("cudy,wr3000-v1\n", encoding="utf-8")
        (sysinfo / "model").write_text("Cudy WR3000 v1\n", encoding="utf-8")
        res2 = self.sb.run_sh('. "$ARK_LIB_DIR/hw-tune.sh"; ark_hw_disable_power_saving')
        self.assertEqual(res2.returncode, 0, res2.stderr)
        calls2 = ethtool_log.read_text(encoding="utf-8").splitlines()
        self.assertIn("--show-eee eth1", calls2)

    def test_05_frontend_b8_helpers_lifecycle_and_wifi_6g(self):
        """Valida fixes B8 em helpers.js, lifecycle.js e wifi.js (sem wirelessTopology, survey6/scan6, ch6 PSC, tx6)."""
        node_bin = shutil.which("node")
        self.assertIsNotNone(node_bin, "node nao encontrado no PATH")

        wifi_src = WIFI_JS.read_text(encoding="utf-8")
        self.assertNotIn("wirelessTopology", wifi_src, "Typo wirelessTopology ainda presente em wifi.js")
        self.assertIn("wifiTopology", wifi_src)

        script = r"""
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const helpersSrc = fs.readFileSync(process.env.HELPERS_JS, 'utf8');
const lifecycleSrc = fs.readFileSync(process.env.LIFECYCLE_JS, 'utf8');
const wifiSrc = fs.readFileSync(process.env.WIFI_JS, 'utf8');

// ---- 1. Test helpers.js (txBalanced with tx6, wifiTopology survey6/scan6, wifi6gPscPool, surveyExtUtilMap) ----
const hCtx = {
  window: {}, document: {},
  _t: s => s, translateText: s => s,
  metricPillClass: () => 'online',
  formatBpsWithUnit: () => '0 bps',
  Math, Object, Array, String, Number, Boolean, RegExp, JSON, Date, isFinite, NaN
};
vm.runInNewContext(helpersSrc, hCtx);

// 1a. txBalanced tri-band 17/20/23 -> true; tri-band wrong tx6 -> false; dual-band 17/20 and 15/20 -> true
const triBal = hCtx.wifiConfig({
  values: {
    radio0: { '.type': 'wifi-device', band: '2g', channel: '1', htmode: 'HE20', txpower: '17' },
    radio1: { '.type': 'wifi-device', band: '5g', channel: '36', htmode: 'HE80', txpower: '20' },
    radio2: { '.type': 'wifi-device', band: '6g', channel: '37', htmode: 'EHT320', txpower: '23' },
    default_radio0: { '.type': 'wifi-iface', device: 'radio0', mode: 'ap', ssid: 'ARK', network: 'lan' },
    default_radio1: { '.type': 'wifi-iface', device: 'radio1', mode: 'ap', ssid: 'ARK', network: 'lan' },
    default_radio2: { '.type': 'wifi-iface', device: 'radio2', mode: 'ap', ssid: 'ARK-6G', network: 'lan' }
  }
});
assert.equal(triBal.has6g, true);
assert.equal(triBal.txBalanced, true, 'Tri-band 17/20/23 deve retornar txBalanced=true');

const triBad6 = hCtx.wifiConfig({
  values: {
    radio0: { '.type': 'wifi-device', band: '2g', txpower: '17' },
    radio1: { '.type': 'wifi-device', band: '5g', txpower: '20' },
    radio2: { '.type': 'wifi-device', band: '6g', txpower: '30' }
  }
});
assert.equal(triBad6.txBalanced, false, 'Tri-band com tx6=30 nao deve ser txBalanced');

const dualNew = hCtx.wifiConfig({
  values: {
    radio0: { '.type': 'wifi-device', band: '2g', txpower: '17' },
    radio1: { '.type': 'wifi-device', band: '5g', txpower: '20' }
  }
});
assert.equal(dualNew.txBalanced, true, 'Dual-band 17/20 deve retornar txBalanced=true');

// 1b. wifiTopology dual-band vs tri-band survey6/scan6
const topoDual = hCtx.wifiTopology({
  radio0: { config: { band: '2g' }, interfaces: [{ ifname: 'phy0-ap0', config: { mode: 'ap', network: ['lan'] } }] },
  radio1: { config: { band: '5g' }, interfaces: [{ ifname: 'phy1-ap0', config: { mode: 'ap', network: ['lan'] } }] }
});
assert.equal(topoDual.survey6, '', 'Dual-band deve manter survey6 vazio');
assert.equal(topoDual.scan6, '', 'Dual-band deve manter scan6 vazio');

const topoTri = hCtx.wifiTopology({
  radio0: { config: { band: '2g' }, interfaces: [{ ifname: 'phy0-ap0', config: { mode: 'ap', network: ['lan'] } }] },
  radio1: { config: { band: '5g' }, interfaces: [{ ifname: 'phy1-ap0', config: { mode: 'ap', network: ['lan'] } }] },
  radio2: { config: { band: '6g' }, interfaces: [{ ifname: 'phy2-ap0', config: { mode: 'ap', network: ['lan'], ssid: 'ARK-6G' } }] }
});
assert.equal(topoTri.survey6, 'phy2-ap0');
assert.equal(topoTri.scan6, 'phy2-ap0');

// 1c. wifi6gPscPool BR/EU vs US & surveyExtUtilMap subtracting tx_time
assert.deepEqual(Array.from(hCtx.wifi6gPscPool('BR')), [5, 21, 37, 53, 69, 85]);
assert.deepEqual(Array.from(hCtx.wifi6gPscPool('EU')), [5, 21, 37, 53, 69, 85]);
assert.deepEqual(Array.from(hCtx.wifi6gPscPool('US')), [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181, 197, 213]);
const uMap = hCtx.surveyExtUtilMap({
  results: [
    { mhz: 6135, active_time: 1000, busy_time: 800, tx_time: 750, noise: 161 }, // ch 37: (800-750)/(1000-750)=0.2
    { mhz: 5975, active_time: 1000, busy_time: 500, tx_time: 0, noise: 161 }    // ch 5: 0.5
  ]
});
assert.ok(Math.abs(uMap[37].uExt - 0.2) < 0.001, 'U_ext deve subtrair tx_time');
assert.ok(Math.abs(uMap[5].uExt - 0.5) < 0.001);

// ---- 2. Test lifecycle.js survey6 collection (only when 6 GHz exists) ----
async function runLifecycleCheck(with6g) {
  const surveyCalls = [];
  const lCtx = {
    window: { _arkTxState: { epoch: 0 } },
    document: { hidden: false, getElementById: () => null },
    fs: { read: () => Promise.resolve(''), exec: () => Promise.resolve({ code: 0, stdout: '{}' }) },
    safe: (p, fb) => Promise.resolve(p).catch(() => fb),
    callSystemInfo: () => Promise.resolve({}),
    callInterfaceDump: () => Promise.resolve({ interface: [] }),
    callDHCPLeases: () => Promise.resolve({ dhcp_leases: [] }),
    callUciGet: () => Promise.resolve({ values: {} }),
    callWirelessStatus: () => Promise.resolve({}),
    callHostHints: () => Promise.resolve({}),
    callDeviceStatus: () => Promise.resolve({}),
    callAssocList: () => Promise.resolve({ results: [] }),
    callSurvey: (dev) => { surveyCalls.push(dev); return Promise.resolve({ results: [{ mhz: 6135, active_time: 1000, busy_time: 100, tx_time: 50, noise: 161 }] }); },
    callMwanStatus: () => Promise.resolve({}),
    wifiTopology: () => with6g
      ? { mainIfnames: [], guestIfnames: [], survey2: 'phy0-ap0', survey5: 'phy1-ap0', survey6: 'phy2-ap0', scan2: 'phy0-ap0', scan5: 'phy1-ap0', scan6: 'phy2-ap0', ifaceMeta: {} }
      : { mainIfnames: [], guestIfnames: [], survey2: 'phy0-ap0', survey5: 'phy1-ap0', survey6: '', scan2: 'phy0-ap0', scan5: 'phy1-ap0', scan6: '', ifaceMeta: {} },
    lanPortsFromNetwork: () => [],
    getActiveWanList: () => [],
    getPingTargetInfo: () => ({ target: '1.1.1.1' }),
    isSatelliteOrAp: () => false,
    values: (x) => (x && x.values) || {},
    iface: () => ({}),
    L: { bind: (fn, s) => fn.bind(s) },
    Promise, Object, Array, JSON, Date, Math
  };
  vm.runInNewContext(lifecycleSrc + '\nthis.methods = lifecycleMethods;', lCtx);
  const v = Object.assign(Object.create(lCtx.methods), { capabilities: { features: {} }, devicesExpanded: () => false });
  v._lastUserActivityAt = Date.now();
  const data = await v.fetchData(false, false);
  return { surveyCalls, data };
}

// ---- 3. Test wifi.js (updateWifi pill 6G, ch6Select PSC + callFreqList, analyzeChannels 6G U_ext, toggleAutoChannels) ----
class MockNode {
  constructor(tag, attrs, children) {
    this.tagName = String(tag || 'div').toUpperCase();
    this.attrs = attrs || {};
    this.id = this.attrs.id || '';
    this.value = this.attrs.value != null ? String(this.attrs.value) : '';
    this.disabled = !!this.attrs.disabled;
    this.checked = !!this.attrs.checked;
    this.indeterminate = false;
    this.style = {};
    this.className = this.attrs.class || '';
    this.textContent = '';
    this.children = [];
    this.listeners = {};
    (Array.isArray(children) ? children : (children != null ? [children] : [])).forEach(c => {
      if (typeof c === 'string') this.textContent += c;
      else if (c && typeof c === 'object') this.children.push(c);
    });
  }
  setAttribute(k, v) { this.attrs[k] = String(v); }
  addEventListener(ev, fn) { (this.listeners[ev] = this.listeners[ev] || []).push(fn); }
  appendChild(c) { this.children.push(c); return c; }
  querySelectorAll(sel) {
    const out = [];
    const want = sel.toUpperCase();
    const walk = n => {
      if (!n || !n.children) return;
      for (const c of n.children) {
        if (c.tagName === want) out.push(c);
        walk(c);
      }
    };
    walk(this);
    return out;
  }
}

(async () => {
  const dualRes = await runLifecycleCheck(false);
  assert.deepEqual(dualRes.surveyCalls, ['phy0-ap0', 'phy1-ap0'], 'Dual-band nao deve chamar callSurvey para 6 GHz');
  assert.equal(Array.isArray(dualRes.data.survey6.results) && dualRes.data.survey6.results.length, 0);

  const triRes = await runLifecycleCheck(true);
  assert.deepEqual(triRes.surveyCalls, ['phy0-ap0', 'phy1-ap0', 'phy2-ap0'], 'Tri-band deve coletar survey6');
  assert.equal(triRes.data.survey6.results.length, 1);

  const domById = {};
  const pills = {};
  const texts = {};
  let lastModalRows = null;
  let freqListMock = { results: [] };
  let scan6Mock = { results: [] };
  let survey6Mock = { results: [] };

  const mkEl = (id, tag = 'div') => { const n = new MockNode(tag, { id }); domById[id] = n; return n; };
  ['ex-wifi-6', 'ex-channel-auto-toggle', 'ex-txbalance-toggle', 'ex-txbalance-summary', 'ex-apply-channels'].forEach(id => mkEl(id));

  const wCtx = Object.assign({}, hCtx, {
    document: { getElementById: id => domById[id] || null },
    E: (tag, attrs, children) => new MockNode(tag, attrs, children),
    ui: { showModal: (title, rows) => { lastModalRows = rows; }, hideModal: () => {}, addNotification: () => {} },
    L: { bind: (fn, s) => fn.bind(s) },
    safe: (p, fb) => Promise.resolve(p).catch(() => fb),
    text: (id, val) => { texts[id] = val; if (domById[id]) domById[id].textContent = val; },
    setPill: (id, cls, lbl) => { pills[id] = { cls, lbl }; },
    closeModal: () => {},
    reloadSoon: () => {},
    reloadAfterExpectedDisconnect: () => false,
    callScan: (dev) => Promise.resolve(dev === 'phy2-ap0' ? scan6Mock : { results: [] }),
    callFreqList: (dev) => Promise.resolve(dev === 'phy2-ap0' ? freqListMock : { results: [] }),
    callSurvey: (dev) => Promise.resolve(dev === 'phy2-ap0' ? survey6Mock : { results: [] }),
    fs: { exec: () => Promise.resolve({ code: 0, stdout: '' }) },
    Promise
  });
  vm.runInNewContext(helpersSrc + '\n' + wifiSrc + '\nthis.wifiMethods = wifiMethods;', wCtx);

  const view = Object.assign(Object.create(wCtx.wifiMethods), {
    countries: [{ code: 'BR', country: 'Brasil' }, { code: 'US', country: 'Estados Unidos' }],
    capabilities: { features: {}, hardware: { wifi_6g_supported: true } },
    updateWifiEnhancerUI: () => {},
    updateRoamRebindUI: () => {},
    isEconomicHardware: () => false
  });

  const triWireless = {
    values: {
      radio0: { '.type': 'wifi-device', band: '2g', channel: 'auto', htmode: 'HE20', country: 'BR', txpower: '17' },
      radio1: { '.type': 'wifi-device', band: '5g', channel: 'auto', htmode: 'HE80', country: 'BR', txpower: '20' },
      radio2: { '.type': 'wifi-device', band: '6g', channel: '37', htmode: 'EHT320', country: 'BR', txpower: '23' },
      default_radio0: { '.type': 'wifi-iface', device: 'radio0', mode: 'ap', ssid: 'ARK', network: 'lan' },
      default_radio1: { '.type': 'wifi-iface', device: 'radio1', mode: 'ap', ssid: 'ARK', network: 'lan' },
      default_radio2: { '.type': 'wifi-iface', device: 'radio2', mode: 'ap', ssid: 'ARK-6G', network: 'lan' }
    }
  };
  const triStatus = {
    radio0: { up: true, config: { band: '2g' }, interfaces: [{ ifname: 'phy0-ap0', config: { mode: 'ap', network: ['lan'] } }] },
    radio1: { up: true, config: { band: '5g' }, interfaces: [{ ifname: 'phy1-ap0', config: { mode: 'ap', network: ['lan'] } }] },
    radio2: { up: true, config: { band: '6g' }, interfaces: [{ ifname: 'phy2-ap0', config: { mode: 'ap', network: ['lan'] } }] }
  };

  view.currentData = {
    wireless: triWireless,
    wirelessStatus: triStatus,
    wifiTopology: wCtx.wifiTopology(triStatus, triWireless),
    survey2: { results: [{ mhz: 2412, active_time: 1000, busy_time: 100, noise: 161 }] },
    survey5: { results: [{ mhz: 5180, active_time: 1000, busy_time: 50, noise: 161 }] },
    survey6: { results: [{ mhz: 6135, active_time: 1000, busy_time: 120, tx_time: 20, noise: 162 }] },
    iwInfo2: {}, iwInfo5: {}, iwInfo6: { channel: 37 },
    equipeDashboard: { values: { wifi: { txpower_balanced: '1' } } }
  };

  // 3a. updateWifi -> 6G TX pill, 6G card busy%, and mixed auto state (2g/5g auto, 6g manual)
  view.updateWifi(view.currentData);
  assert.equal(pills['ex-txbalance-pill'].lbl, '2.4G (17 dBm) / 5G (20 dBm) / 6G (23 dBm)');
  assert.ok(texts['ex-wifi-6'].includes('12%'), 'ex-wifi-6 deve exibir ocupacao de survey6: ' + texts['ex-wifi-6']);
  assert.equal(domById['ex-channel-auto-toggle'].indeterminate, true, '2.4/5 auto + 6G manual deve ser mixed');

  // 3b. toggleAutoChannels -> sees 6G manual -> switches to auto (not already all-auto)
  let modalMode = '';
  view.changeChannels = (m) => { modalMode = m; };
  view.toggleAutoChannels({ checked: true });
  assert.equal(modalMode, 'auto', 'toggleAutoChannels deve incluir 6 GHz no calculo de isAuto');

  // 3c. showManualChannelsModal -> ch6Select filtered by BR PSCs ∩ callFreqList
  freqListMock = {
    results: [
      { channel: 5, restricted: false },
      { channel: 21, restricted: false },
      { channel: 37, restricted: false },
      { channel: 53, restricted: false },
      { channel: 69, restricted: true },
      { channel: 101, restricted: false }
    ]
  };
  view.showManualChannelsModal();
  await new Promise(r => setTimeout(r, 10));
  const findSelects = nodes => {
    const out = [];
    const walk = n => {
      if (!n) return;
      if (Array.isArray(n)) return n.forEach(walk);
      if (n.tagName === 'SELECT') out.push(n);
      if (n.children) n.children.forEach(walk);
    };
    walk(nodes);
    return out;
  };
  const selects = findSelects(lastModalRows);
  const ch6Sel = selects[2];
  assert.ok(ch6Sel, 'ch6Select deve ser renderizado quando has6g=true');
  const optsByVal = {};
  ch6Sel.querySelectorAll('option').forEach(o => { optsByVal[o.value] = o.disabled; });
  assert.equal(optsByVal['auto'], false);
  assert.equal(optsByVal['5'], false);
  assert.equal(optsByVal['37'], false);
  assert.equal(optsByVal['53'], false);
  assert.equal(optsByVal['69'], true, 'Canal 69 restricted deve ficar desabilitado');
  assert.equal(optsByVal['85'], true, 'Canal 85 ausente do freqlist deve ficar desabilitado');
  assert.equal(optsByVal['101'], true, 'Canal 101 fora do Lower 6 GHz BR deve ficar desabilitado');

  // 3d. Fallback seguro quando freqlist retorna vazio (mantem PSCs regulatorios BR 5..85)
  freqListMock = { results: [] };
  view.showManualChannelsModal();
  await new Promise(r => setTimeout(r, 10));
  const ch6Fallback = findSelects(lastModalRows)[2];
  const fbByVal = {};
  ch6Fallback.querySelectorAll('option').forEach(o => { fbByVal[o.value] = o.disabled; });
  assert.equal(fbByVal['5'], false);
  assert.equal(fbByVal['85'], false);
  assert.equal(fbByVal['101'], true, 'Fallback BR deve desabilitar UNII-6+');

  // 3e. analyzeChannels 6 GHz: subtrai tx_time (U_ext) + RSSI
  freqListMock = { results: [5, 21, 37, 53, 69, 85].map(c => ({ channel: c, restricted: false })) };
  // Caso 1: ch 37 tem busy=800 mas tx=790 (proprio AP -> U_ext=0.048); ch 5 tem busy=600 externo + vizinho forte
  survey6Mock = {
    results: [
      { mhz: 5975, active_time: 1000, busy_time: 600, tx_time: 0, noise: 161 },   // ch 5
      { mhz: 6055, active_time: 1000, busy_time: 400, tx_time: 0, noise: 161 },   // ch 21
      { mhz: 6135, active_time: 1000, busy_time: 800, tx_time: 790, noise: 161 }, // ch 37 (quase so TX proprio)
      { mhz: 6215, active_time: 1000, busy_time: 500, tx_time: 0, noise: 161 },   // ch 53
      { mhz: 6295, active_time: 1000, busy_time: 500, tx_time: 0, noise: 161 },   // ch 69
      { mhz: 6375, active_time: 1000, busy_time: 500, tx_time: 0, noise: 161 }    // ch 85
    ]
  };
  scan6Mock = { results: [{ channel: 5, signal: -55 }] };
  await view.analyzeChannels({ disabled: false, textContent: '' });
  assert.equal(view.recommendedChannels.six, '37', 'U_ext subtraindo tx_time deve preservar PSC 37');

  // Caso 2: ch 37 tem interferencia externa real (-55 dBm + U_ext=0.80), ch 53 limpo -> escolhe fora de 37
  survey6Mock = {
    results: [
      { mhz: 5975, active_time: 1000, busy_time: 400, tx_time: 0, noise: 161 },
      { mhz: 6055, active_time: 1000, busy_time: 400, tx_time: 0, noise: 161 },
      { mhz: 6135, active_time: 1000, busy_time: 800, tx_time: 0, noise: 161 },
      { mhz: 6215, active_time: 1000, busy_time: 10, tx_time: 0, noise: 161 },
      { mhz: 6295, active_time: 1000, busy_time: 400, tx_time: 0, noise: 161 },
      { mhz: 6375, active_time: 1000, busy_time: 400, tx_time: 0, noise: 161 }
    ]
  };
  scan6Mock = { results: [{ channel: 37, signal: -55 }] };
  await view.analyzeChannels({ disabled: false, textContent: '' });
  assert.equal(view.recommendedChannels.six, '53', 'Com interferencia externa em 37, deve escolher PSC limpo 53');

  console.log('ALL_B8_FRONTEND_TESTS_OK');
})().catch(err => { console.error(err); process.exit(1); });
"""
        env = dict(os.environ)
        env["HELPERS_JS"] = str(HELPERS_JS)
        env["LIFECYCLE_JS"] = str(LIFECYCLE_JS)
        env["WIFI_JS"] = str(WIFI_JS)
        proc = subprocess.run([node_bin, "-e", script], env=env, capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, f"Falha nos testes B8 frontend:\nSTDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")
        self.assertIn("ALL_B8_FRONTEND_TESTS_OK", proc.stdout)


if __name__ == "__main__":
    unittest.main()
