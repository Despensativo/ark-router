import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(__dirname, '..');

let passed = 0;
let failed = 0;

function test(name, fn) {
	try {
		fn();
		console.log(`ok - ${name}`);
		passed++;
	} catch (err) {
		console.error(`FAIL - ${name}\n  ${err && err.stack ? err.stack : err}`);
		failed++;
	}
}

function loadCoreVm(extraCtx = {}) {
	const loaderCode = fs.readFileSync(path.join(REPO, 'src/core/i18n/loader.js'), 'utf8');
	const fmtCode = fs.readFileSync(path.join(REPO, 'src/core/formatters.js'), 'utf8');
	const helpersCode = fs.readFileSync(path.join(REPO, 'src/core/helpers.js'), 'utf8');
	const ctx = {
		window: { location: { protocol: 'http:', hostname: '192.168.73.1' } },
		document: {
			cookie: '',
			body: { classList: { remove() {}, add() {} } },
			getElementById() { return null; },
			createElement() { return {}; },
			createTreeWalker() { return { nextNode() { return null; } }; }
		},
		Node: { ELEMENT_NODE: 1, TEXT_NODE: 3 },
		NodeFilter: { SHOW_TEXT: 4 },
		console,
		Date,
		Math,
		Number,
		String,
		Object,
		Array,
		RegExp,
		JSON,
		Promise,
		isFinite,
		parseInt,
		setTimeout,
		clearTimeout,
		...extraCtx
	};
	ctx.window.setTimeout = setTimeout;
	ctx.window.clearTimeout = clearTimeout;
	vm.runInNewContext(loaderCode + '\n' + fmtCode + '\n' + helpersCode, ctx);
	return ctx;
}

function makeSandbox() {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ark-o3-p1-'));
	const binDir = path.join(dir, 'bin');
	const cfgDir = path.join(dir, 'etc', 'config');
	const sysNet = path.join(dir, 'sys', 'class', 'net');
	const initDir = path.join(dir, 'etc', 'init.d');
	const uciStore = path.join(dir, 'uci.kv');
	const callLog = path.join(dir, 'calls.log');

	fs.mkdirSync(binDir, { recursive: true });
	fs.mkdirSync(cfgDir, { recursive: true });
	fs.mkdirSync(sysNet, { recursive: true });
	fs.mkdirSync(initDir, { recursive: true });
	fs.writeFileSync(uciStore, '');
	fs.writeFileSync(callLog, '');

	// Mock uci backed by Python KV store (supports set/get/delete/show/commit/batch)
	const uciScript = `#!/usr/bin/env python3
import os, sys

STORE = os.environ["MOCK_UCI_STORE"]

def load():
    items = {}
    if os.path.exists(STORE):
        for ln in open(STORE, "r", encoding="utf-8"):
            ln = ln.rstrip("\\n")
            if "=" in ln:
                k, v = ln.split("=", 1)
                items[k] = v
    return items

def save(items):
    with open(STORE, "w", encoding="utf-8") as f:
        for k in sorted(items.keys()):
            f.write(f"{k}={items[k]}\\n")

def handle_cmd(args, items):
    while args and args[0] in ("-q", "-c"):
        if args[0] == "-c":
            args = args[2:]
        else:
            args = args[1:]
    if not args:
        return 0
    cmd = args[0]
    if cmd == "get" and len(args) >= 2:
        k = args[1]
        if k in items:
            print(items[k])
            return 0
        return 1
    if cmd == "set" and len(args) >= 2:
        kv = args[1]
        if "=" in kv:
            k, v = kv.split("=", 1)
            items[k] = v.strip("'")
        return 0
    if cmd == "delete" and len(args) >= 2:
        k = args[1]
        to_del = [key for key in list(items.keys()) if key == k or key.startswith(k + ".")]
        for key in to_del:
            del items[key]
        return 0
    if cmd == "show":
        prefix = args[1] if len(args) >= 2 else ""
        for k in sorted(items.keys()):
            if not prefix or k == prefix or k.startswith(prefix + "."):
                v = items[k]
                if k.count(".") == 1:
                    print(f"{k}={v}")
                else:
                    print(f"{k}='{v}'")
        return 0
    if cmd == "commit":
        return 0
    if cmd == "batch":
        for line in sys.stdin:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split(None, 1)
            if len(parts) == 2:
                handle_cmd([parts[0], parts[1]], items)
            elif len(parts) == 1:
                handle_cmd([parts[0]], items)
        return 0
    return 0

items = load()
rc = handle_cmd(sys.argv[1:], items)
save(items)
sys.exit(rc)
`;
	fs.writeFileSync(path.join(binDir, 'uci'), uciScript, { mode: 0o755 });

	const mkLoggerBin = (name, body = '') => {
		const p = path.join(binDir, name);
		fs.writeFileSync(p, `#!/bin/sh\nprintf '%s %s\\n' "${name}" "$*" >> "${callLog}"\n${body}\n`, { mode: 0o755 });
	};
	mkLoggerBin('ip');
	mkLoggerBin('iw');
	mkLoggerBin('logger');
	mkLoggerBin('wifi');

	return {
		dir, binDir, cfgDir, sysNet, initDir, uciStore, callLog,
		readUci() {
			const map = {};
			for (const ln of fs.readFileSync(uciStore, 'utf8').split('\n')) {
				if (!ln || !ln.includes('=')) continue;
				const idx = ln.indexOf('=');
				map[ln.slice(0, idx)] = ln.slice(idx + 1);
			}
			return map;
		},
		writeUci(obj) {
			const lines = Object.keys(obj).sort().map((k) => `${k}=${obj[k]}`);
			fs.writeFileSync(uciStore, lines.join('\n') + '\n');
		},
		cleanup() {
			fs.rmSync(dir, { recursive: true, force: true });
		}
	};
}

// =========================================================================
// 1. JS TESTS (Node VM — L6A-P1-03, L6A-P1-04, L6A-P1-05, L6A-P1-07, L6A-P1-08, L6B-P1-01/02/03)
// =========================================================================

test('L6A-P1-05: assocMap classifies 6 GHz clients by frequency (5955-7115 MHz) and preserves 6g on 80/160 MHz', () => {
	const ctx = loadCoreVm();
	const groups = [
		{
			ifname: 'phy2-ap0',
			meta: { band: '6g', frequency: 6175, ssid: 'ARK-6E' },
			results: [
				{ mac: 'AA:BB:CC:00:00:01', rx: { mhz: 160, he: true }, tx: { mhz: 160, he: true } },
				{ mac: 'AA:BB:CC:00:00:02', rx: { mhz: 80, he: true }, tx: { mhz: 80, he: true } }
			]
		},
		{
			// Even if meta.band is missing or mis-tagged as 5g, frequency 5955-7115 MHz MUST classify as 6g
			ifname: 'wlan0',
			meta: { band: '5g', frequency: 5955, ssid: 'ARK-6G-CH1' },
			results: [
				{ mac: 'AA:BB:CC:00:00:03', rx: { mhz: 160, he: true }, tx: { mhz: 160, he: true } }
			]
		},
		{
			ifname: 'wlan2',
			meta: { frequency: 7115, ssid: 'ARK-6G-CH233' },
			results: [
				{ mac: 'AA:BB:CC:00:00:04', rx: { mhz: 80, he: true }, tx: { mhz: 80, he: true } }
			]
		},
		{
			ifname: 'phy1-ap0',
			meta: { band: '5g', frequency: 5180, ssid: 'ARK-5G' },
			results: [
				{ mac: 'AA:BB:CC:00:00:05', rx: { mhz: 80, vht: true }, tx: { mhz: 80, vht: true } }
			]
		},
		{
			ifname: 'phy0-ap0',
			meta: { band: '2g', frequency: 2437, ssid: 'ARK-2G' },
			results: [
				{ mac: 'AA:BB:CC:00:00:06', rx: { mhz: 20 }, tx: { mhz: 20 } }
			]
		}
	];
	const map = ctx.assocMap(groups);
	assert.equal(map['AA:BB:CC:00:00:01'].band, '6g');
	assert.equal(map['AA:BB:CC:00:00:01'].bandLabel, '6 GHz');
	assert.equal(map['AA:BB:CC:00:00:02'].band, '6g');
	assert.equal(map['AA:BB:CC:00:00:03'].band, '6g');
	assert.equal(map['AA:BB:CC:00:00:03'].bandLabel, '6 GHz');
	assert.equal(map['AA:BB:CC:00:00:04'].band, '6g');
	assert.equal(map['AA:BB:CC:00:00:05'].band, '5g');
	assert.equal(map['AA:BB:CC:00:00:06'].band, '2g');
});

test('L6A-P1-07: isSatelliteOrAp aligns with backend dhcpConfig, lanStatus.network_mode/dhcp_enabled and operation_profile', () => {
	const ctx = loadCoreVm();
	// 1. Manually configured Dumb AP using real lifecycle.js key `data.dhcpConfig`
	assert.equal(ctx.isSatelliteOrAp({
		dhcpConfig: { values: { lan: { ignore: '1' } } },
		networkConfig: { values: { lan: { gateway: '192.168.1.1' } } }
	}), true);

	// 2. Backend lanStatus payload with network_mode='ap' (no legacy `mode` or `gateway`)
	assert.equal(ctx.isSatelliteOrAp({
		lanStatus: { stdout: JSON.stringify({ dhcp_enabled: false, network_mode: 'ap', uplink_dev: 'br-lan' }) }
	}), true);

	// 3. Backend lanStatus with dhcp_enabled=false + networkConfig.lan.gateway
	assert.equal(ctx.isSatelliteOrAp({
		lanStatus: { dhcp_enabled: false, network_mode: 'router' },
		networkConfig: { values: { lan: { gateway: '192.168.1.1' } } }
	}), true);

	// 4. Explicit operation_profile='ap' / 'satellite'
	assert.equal(ctx.isSatelliteOrAp({
		equipeDashboardConfig: { values: { main: { operation_profile: 'satellite' } } }
	}), true);

	// 5. Normal router (operation_profile='gamer' or 'standard', network_mode='router') MUST be false
	assert.equal(ctx.isSatelliteOrAp({
		equipeDashboardConfig: { values: { main: { network_mode: 'router', operation_profile: 'gamer' } } },
		dhcpConfig: { values: { lan: { ignore: '0' } } },
		lanStatus: { dhcp_enabled: true, network_mode: 'router' }
	}), false);
});

test('L6A-P1-08: surveyInfo picks active channel by activeMhz / active / in_use / highest active_time and fixes 6 GHz ch 2 (5935 MHz)', () => {
	const ctx = loadCoreVm();

	// 1. Real rpcd-mod-iwinfo dump (NO in_use field): must pick entry with highest active_time, not rows[0]
	const rpcdSurvey = {
		results: [
			{ mhz: 5180, noise: 161, active_time: 0, busy_time: 0 },
			{ mhz: 5220, noise: 164, active_time: 4000, busy_time: 400 },
			{ mhz: 5745, noise: 166, active_time: 100, busy_time: 10 }
		]
	};
	const resHighest = ctx.surveyInfo(rpcdSurvey);
	assert.equal(resHighest.channel, 44); // 5220 MHz -> ch 44
	assert.equal(resHighest.noise, -92);  // 164 - 256
	assert.equal(Math.round(resHighest.busy), 10);

	// 2. Explicit activeMhz overrides active_time heuristic
	const resByFreq = ctx.surveyInfo(rpcdSurvey, 5745);
	assert.equal(resByFreq.channel, 149);

	// 3. Explicit `active: true` flag takes precedence over rows[0]
	const resActiveFlag = ctx.surveyInfo({
		results: [
			{ mhz: 2412, noise: 161, active_time: 5000, busy_time: 500 },
			{ mhz: 2462, noise: 165, active_time: 1000, busy_time: 200, active: true }
		]
	});
	assert.equal(resActiveFlag.channel, 11);

	// 4. 6 GHz channel 2 (5935 MHz) MUST be channel 2, NOT -3! And 5955 -> 1, 7115 -> 233
	assert.equal(ctx.surveyInfo({ results: [{ mhz: 5935, noise: 160, active_time: 100, busy_time: 5 }] }).channel, 2);
	assert.equal(ctx.surveyInfo({ results: [{ mhz: 5955, noise: 160, active_time: 100, busy_time: 5 }] }).channel, 1);
	assert.equal(ctx.surveyInfo({ results: [{ mhz: 7115, noise: 160, active_time: 100, busy_time: 5 }] }).channel, 233);

	// 5. Empty survey -> noise is NaN (so isFinite(noise) === false)
	const empty = ctx.surveyInfo({ results: [] });
	assert.equal(Number.isFinite(empty.noise), false);
	assert.equal(empty.channel, null);
});

test('L6A-P1-03: i18n EN/ES lookup uses hasOwnProperty and blocks Object.prototype pollution (constructor/toString/valueOf)', () => {
	const ctx = loadCoreVm({
		window: {
			location: { protocol: 'http:', hostname: '192.168.73.1' },
			ARK_I18N_EN: { 'Salvar': 'Save' },
			ARK_I18N_ES: { 'Salvar': 'Guardar' }
		}
	});
	// EN mode
	ctx.loadDashboardLanguage('en');
	assert.equal(ctx.translateText('Salvar'), 'Save');
	assert.equal(ctx.translateText('constructor'), 'constructor');
	assert.equal(ctx.translateText('toString'), 'toString');
	assert.equal(ctx.translateText('valueOf'), 'valueOf');
	assert.equal(ctx.translateText('hasOwnProperty'), 'hasOwnProperty');
	assert.equal(ctx.translateText('__proto__'), '__proto__');

	// ES mode
	ctx.loadDashboardLanguage('es');
	assert.equal(ctx.translateText('Salvar'), 'Guardar');
	assert.equal(ctx.translateText('constructor'), 'constructor');
	assert.equal(ctx.translateText('toString'), 'toString');
	assert.equal(ctx.translateText('hasOwnProperty'), 'hasOwnProperty');

	// Even with a plain prototype-inheriting dictionary passed to arkI18nLookup
	assert.equal(ctx.arkI18nLookup({ ok: 'yes' }, 'constructor'), undefined);
	assert.equal(ctx.arkI18nLookup({ ok: 'yes' }, 'toString'), undefined);
	assert.equal(ctx.arkI18nLookup({ ok: 'yes' }, 'ok'), 'yes');
});

test('L6A-P1-04: forceReleaseMutationLock does NOT overwrite or extend an active real mutation cooldown', () => {
	const ctx = loadCoreVm();
	const st = ctx.window._arkTxState;

	// Case 1: Active long cooldown (2800 ms) must NOT be shortened to +800 ms
	const longUntil = Date.now() + 2800;
	st.activeCount = 1;
	st.cooldownUntil = longUntil;
	ctx.forceReleaseMutationLock('completed');
	assert.equal(st.activeCount, 0);
	assert.equal(st.cooldownUntil, longUntil, 'Active 2800ms cooldown must be preserved untouched');

	// Case 2: Active short remaining cooldown (300 ms) must NOT be extended to +800 ms
	const shortUntil = Date.now() + 300;
	st.cooldownUntil = shortUntil;
	ctx.forceReleaseMutationLock('completed');
	assert.equal(st.cooldownUntil, shortUntil, 'Active 300ms cooldown must not be extended');

	// Case 3: Expired cooldown with reason='completed' must NOT create a new synthetic 800ms cooldown
	const expired = Date.now() - 100;
	st.cooldownUntil = expired;
	ctx.forceReleaseMutationLock('completed');
	assert.equal(st.cooldownUntil, expired);

	// Case 4: Expired cooldown with reason='watchdog_ttl' sets brief 800ms grace
	st.cooldownUntil = 0;
	const before = Date.now();
	ctx.forceReleaseMutationLock('watchdog_ttl');
	assert.ok(st.cooldownUntil >= before + 700 && st.cooldownUntil <= before + 1500);
});

test('L6B-P1-01/02/03: adblock.js sets SameSite=Strict, max-age=43200, Secure on HTTPS, validates token, and sends __CLEAR__ on empty lists', () => {
	const adJs = fs.readFileSync(path.join(REPO, 'src/modules/adblock.js'), 'utf8');
	assert.doesNotMatch(adJs, /max-age=31536000/, 'Must not use 1-year cookie TTL');
	assert.doesNotMatch(adJs, /SameSite=Lax/, 'Must use SameSite=Strict instead of Lax');
	assert.match(adJs, /blacklistTextarea\.value\.trim\(\)\s*\|\|\s*'__CLEAR__'/);
	assert.match(adJs, /whitelistTextarea\.value\.trim\(\)\s*\|\|\s*'__CLEAR__'/);

	// Execute _setAdguardSessionCookie in Node VM under HTTPS and HTTP
	const ctxHttps = {
		window: { location: { protocol: 'https:', hostname: '192.168.73.1' } },
		document: { cookie: '' },
		E: () => ({}),
		ui: {},
		fs: {}
	};
	vm.runInNewContext(adJs + '\nglobalThis._adblock = adblockMethods;', ctxHttps);
	assert.equal(ctxHttps._adblock._setAdguardSessionCookie('abc123_XYZ-9.tok'), true);
	assert.equal(ctxHttps.document.cookie, 'agh_session=abc123_XYZ-9.tok; path=/; max-age=43200; SameSite=Strict; Secure');

	// Reject malformed / injected token
	ctxHttps.document.cookie = '';
	assert.equal(ctxHttps._adblock._setAdguardSessionCookie('tok; HttpOnly; evil=1'), false);
	assert.equal(ctxHttps.document.cookie, '');

	// HTTP origin: no Secure flag, still Strict + 43200
	ctxHttps.window.location.protocol = 'http:';
	assert.equal(ctxHttps._adblock._setAdguardSessionCookie('plainToken42'), true);
	assert.equal(ctxHttps.document.cookie, 'agh_session=plainToken42; path=/; max-age=43200; SameSite=Strict');
});

// =========================================================================
// 2. SHELL TESTS (child_process — L5A-P1-07, L4-P1-03, L4-P1-04, L4-P1-06)
// =========================================================================

test('L5A-P1-07: sync_dns_intercept covers IPv6 port 53 on both fw4 (family=any, no dest_ip) and fw3 (ipv4 redirect + ipv6 reject)', () => {
	const sb = makeSandbox();
	try {
		// A. fw4 mode
		const fw4Out = execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export ARK_LIB_DIR="${REPO}/root/usr/lib/ark"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/adblock.sh"
			is_fw4() { return 0; }
			sync_dns_intercept 1
		`], { encoding: 'utf8' });
		assert.equal(fw4Out, '');
		let uci = sb.readUci();
		assert.equal(uci['firewall.dns_intercept_udp.family'], 'any');
		assert.equal(uci['firewall.dns_intercept_tcp.family'], 'any');
		assert.equal(uci['firewall.dns_intercept_udp.dest_ip'], undefined, 'fw4 redirect must omit dest_ip so IPv6 + LAN IP changes work');
		assert.equal(uci['firewall.dns_intercept_tcp.dest_ip'], undefined);
		assert.equal(uci['firewall.dns_intercept_udp.src_dport'], '53');
		assert.equal(uci['firewall.dns_intercept_udp.dest_port'], '53');
		assert.equal(uci['firewall.ark_dot_reject.family'], 'any');
		assert.equal(uci['firewall.dns_intercept_v6_reject'], undefined);

		// B. fw3 mode
		execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export ARK_LIB_DIR="${REPO}/root/usr/lib/ark"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/adblock.sh"
			is_fw4() { return 1; }
			sync_dns_intercept 1
		`], { encoding: 'utf8' });
		uci = sb.readUci();
		assert.equal(uci['firewall.dns_intercept_udp.family'], 'ipv4');
		assert.equal(uci['firewall.dns_intercept_tcp.family'], 'ipv4');
		assert.equal(uci['firewall.dns_intercept_udp.dest_ip'], undefined);
		assert.equal(uci['firewall.dns_intercept_v6_reject'], 'rule');
		assert.equal(uci['firewall.dns_intercept_v6_reject.family'], 'ipv6');
		assert.equal(uci['firewall.dns_intercept_v6_reject.dest_port'], '53');
		assert.equal(uci['firewall.dns_intercept_v6_reject.target'], 'REJECT');

		// C. Disable cleans up all 4 sections
		execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export ARK_LIB_DIR="${REPO}/root/usr/lib/ark"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/adblock.sh"
			is_fw4() { return 1; }
			sync_dns_intercept 0
		`], { encoding: 'utf8' });
		uci = sb.readUci();
		assert.equal(uci['firewall.dns_intercept_udp'], undefined);
		assert.equal(uci['firewall.dns_intercept_tcp'], undefined);
		assert.equal(uci['firewall.dns_intercept_v6_reject'], undefined);
		assert.equal(uci['firewall.ark_dot_reject'], undefined);
	} finally {
		sb.cleanup();
	}
});

test('L6B-P1-02 (backend integration): adblock_apply_rules with __CLEAR__ empties custom_blacklist and custom_whitelist', () => {
	const sb = makeSandbox();
	try {
		sb.writeUci({
			'equipe_perf.settings': 'performance',
			'equipe_perf.settings.custom_blacklist': 'ads.example.com,tracker.test',
			'equipe_perf.settings.custom_whitelist': 'safe.example.com'
		});
		execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export ARK_LIB_DIR="${REPO}/root/usr/lib/ark"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/adblock.sh"
			adblock_apply_rules "__CLEAR__" "__CLEAR__"
		`], { encoding: 'utf8' });
		const uci = sb.readUci();
		assert.equal(uci['equipe_perf.settings.custom_blacklist'], undefined);
		assert.equal(uci['equipe_perf.settings.custom_whitelist'], undefined);
	} finally {
		sb.cleanup();
	}
});

test('L4-P1-03: ark_wifi_supports_sae supports apk (OpenWrt 25.12) and opkg for wpad-mbedtls/wpad-openssl vs wpad-basic', () => {
	const sb = makeSandbox();
	try {
		const runCheck = (pkgBin, pkgLines) => {
			const isolatedBin = path.join(sb.dir, `bin_${pkgBin}_${Math.random().toString(36).slice(2, 7)}`);
			fs.mkdirSync(isolatedBin, { recursive: true });
			fs.writeFileSync(path.join(isolatedBin, pkgBin), `#!/bin/sh\ncat <<'EOF'\n${pkgLines}\nEOF\n`, { mode: 0o755 });
			const out = execFileSync('/bin/sh', ['-c', `
				export PATH="${isolatedBin}:/usr/bin:/bin"
				export ARK_ROOT="${sb.dir}"
				export ARK_LIB_DIR="${REPO}/root/usr/lib/ark"
				ark_has_qca_wifi() { return 1; }
				. "${REPO}/root/usr/lib/ark/modules/wifi.sh"
				if ark_wifi_supports_sae; then echo SAE_YES; else echo SAE_NO; fi
			`], { encoding: 'utf8' }).trim();
			return out;
		};

		// apk (OpenWrt 25.12)
		assert.equal(runCheck('apk', 'base-files\nwpad-mbedtls\ndnsmasq'), 'SAE_YES');
		assert.equal(runCheck('apk', 'base-files\nwpad-openssl\ndnsmasq'), 'SAE_YES');
		assert.equal(runCheck('apk', 'base-files\nwpad-basic-mbedtls\ndnsmasq'), 'SAE_YES');
		assert.equal(runCheck('apk', 'base-files\nwpad-basic\ndnsmasq'), 'SAE_NO');
		assert.equal(runCheck('apk', 'base-files\nwpad-mini\ndnsmasq'), 'SAE_NO');

		// opkg (OpenWrt 19.07-24.10)
		assert.equal(runCheck('opkg', 'wpad-mbedtls - 2024.09'), 'SAE_YES');
		assert.equal(runCheck('opkg', 'wpad-basic - 2020.06'), 'SAE_NO');
	} finally {
		sb.cleanup();
	}
});

test('L4-P1-04: wifi-iot-optimize 1 saves snapshot and wifi-iot-optimize 0 restores all saved_* radio, iface and mwan3 settings', () => {
	const sb = makeSandbox();
	try {
		// Create mwan3 config file in sandbox to test conditional creation & removal
		fs.writeFileSync(path.join(sb.cfgDir, 'mwan3'), '');
		sb.writeUci({
			'wireless.radio0': 'wifi-device',
			'wireless.radio0.band': '2g',
			'wireless.radio0.txpower': '23',
			'wireless.radio0.legacy_rates': '1',
			'wireless.radio0.basic_rate': '6000',
			'wireless.radio1': 'wifi-device',
			'wireless.radio1.band': '5g',
			'wireless.default_radio0': 'wifi-iface',
			'wireless.default_radio0.device': 'radio0',
			'wireless.default_radio0.mode': 'ap',
			'wireless.default_radio0.dtim_period': '3',
			'wireless.default_radio0.wpa_group_rekey': '600',
			'wireless.default_radio0.max_inactivity': '300',
			'wireless.default_radio0.multicast_to_unicast': '1',
			'equipe_dashboard.wifi': 'settings'
		});

		// Enable wifi-iot-optimize
		const outOn = execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/wifi.sh"
			handle_wifi wifi-iot-optimize 1
		`], { encoding: 'utf8' }).trim();
		assert.equal(outOn, 'enabled');

		let uci = sb.readUci();
		assert.equal(uci['wireless.radio0.iot_stability'], '1');
		assert.equal(uci['wireless.radio0.txpower'], '16');
		assert.equal(uci['wireless.radio0.legacy_rates'], '0');
		assert.equal(uci['wireless.radio0.basic_rate'], undefined);
		assert.equal(uci['wireless.default_radio0.dtim_period'], '1');
		assert.equal(uci['wireless.default_radio0.wpa_group_rekey'], '0');
		assert.equal(uci['wireless.default_radio0.max_inactivity'], '600');
		assert.equal(uci['wireless.default_radio0.multicast_to_unicast'], '0');
		assert.equal(uci['mwan3.iot_alexa_mqtt'], 'rule');
		assert.equal(uci['equipe_dashboard.wifi.saved_iot_r_txpower'], '23');
		assert.equal(uci['equipe_dashboard.wifi.saved_iot_if_default_radio0_dtim_period'], '3');
		assert.equal(uci['equipe_dashboard.wifi.saved_iot_created_mwan_mqtt'], '1');

		// Disable wifi-iot-optimize -> must restore EXACT pre-optimization state!
		const outOff = execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/wifi.sh"
			handle_wifi wifi-iot-optimize 0
		`], { encoding: 'utf8' }).trim();
		assert.equal(outOff, 'disabled');

		uci = sb.readUci();
		assert.equal(uci['wireless.radio0.iot_stability'], '0');
		assert.equal(uci['wireless.radio0.txpower'], '23');
		assert.equal(uci['wireless.radio0.legacy_rates'], '1');
		assert.equal(uci['wireless.radio0.basic_rate'], '6000');
		assert.equal(uci['wireless.radio0.vendor_vht'], undefined);
		assert.equal(uci['wireless.default_radio0.dtim_period'], '3');
		assert.equal(uci['wireless.default_radio0.wpa_group_rekey'], '600');
		assert.equal(uci['wireless.default_radio0.max_inactivity'], '300');
		assert.equal(uci['wireless.default_radio0.multicast_to_unicast'], '1');
		assert.equal(uci['wireless.default_radio0.disassoc_low_ack'], undefined);
		assert.equal(uci['wireless.default_radio0.skip_inactivity_poll'], undefined);
		assert.equal(uci['mwan3.iot_alexa_mqtt'], undefined);
		assert.equal(uci['equipe_dashboard.wifi.saved_iot_r_txpower'], undefined);
		assert.equal(uci['equipe_dashboard.wifi.saved_iot_created_mwan_mqtt'], undefined);
	} finally {
		sb.cleanup();
	}
});

test('L4-P1-06: wifi_cleanup_mesh_interfaces deletes ONLY validated 802.11s/ARK mesh interfaces and NEVER touches wg_mesh or br-mesh', () => {
	const sb = makeSandbox();
	try {
		// Mock iw dev returning real 802.11s mesh0 and normal AP phy0-ap0
		fs.writeFileSync(path.join(sb.binDir, 'iw'), `#!/bin/sh
printf 'iw %s\\n' "$*" >> "${sb.callLog}"
if [ "$1" = "dev" ] && [ -z "$2" ]; then
cat <<'EOF'
phy#0
	Interface phy0-ap0
		type AP
	Interface mesh0
		type mesh point
EOF
fi
`, { mode: 0o755 });

		// Mock ip link show returning wg_mesh and br-mesh (non-802.11s netdevs with "mesh" in name!)
		fs.writeFileSync(path.join(sb.binDir, 'ip'), `#!/bin/sh
printf 'ip %s\\n' "$*" >> "${sb.callLog}"
if [ "$1" = "-o" ] && [ "$2" = "link" ]; then
cat <<'EOF'
1: lo: <LOOPBACK>
2: br-mesh: <BROADCAST>
3: wg_mesh: <POINTOPOINT>
4: mesh0: <BROADCAST>
EOF
fi
`, { mode: 0o755 });

		// UCI has one real mesh section and one non-mesh AP section
		sb.writeUci({
			'wireless.extra_mesh_r1': 'wifi-iface',
			'wireless.extra_mesh_r1.mode': 'mesh',
			'wireless.extra_mesh_r1.ifname': 'ark_mesh0',
			'wireless.default_radio0': 'wifi-iface',
			'wireless.default_radio0.mode': 'ap'
		});

		execFileSync('/bin/sh', ['-c', `
			export PATH="${sb.binDir}:$PATH"
			export ARK_ROOT="${sb.dir}"
			export UCI_CONFIG_DIR="${sb.cfgDir}"
			export MOCK_UCI_STORE="${sb.uciStore}"
			. "${REPO}/root/usr/lib/ark/modules/wifi.sh"
			wifi_cleanup_mesh_interfaces
		`], { encoding: 'utf8' });

		const log = fs.readFileSync(sb.callLog, 'utf8');
		assert.match(log, /iw dev mesh0 del/, 'Real type mesh point interface mesh0 must be deleted');
		assert.match(log, /ip link set dev mesh0 nomaster/, 'mesh0 must be detached from bridge');
		assert.match(log, /iw dev ark_mesh0 del/, 'UCI mode=mesh ark_mesh0 must be cleaned');
		assert.doesNotMatch(log, /wg_mesh/, 'MUST NEVER touch WireGuard interface wg_mesh');
		assert.doesNotMatch(log, /br-mesh/, 'MUST NEVER touch bridge interface br-mesh');
		assert.doesNotMatch(log, /phy0-ap0/, 'MUST NEVER touch AP interface phy0-ap0');

		const uci = sb.readUci();
		assert.equal(uci['wireless.extra_mesh_r1'], undefined, 'UCI mode=mesh section must be removed');
		assert.equal(uci['wireless.default_radio0'], 'wifi-iface', 'UCI AP section must be preserved');
	} finally {
		sb.cleanup();
	}
});

console.log(`\nSummary: ${passed} passed, ${failed} failed`);
if (failed > 0) process.exit(1);
