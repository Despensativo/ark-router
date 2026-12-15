import assert from 'node:assert/strict';
import fs from 'node:fs';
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

test('L6A-P0-01: checkControlResult throws custom JSON error instead of swallowing it', () => {
	const code = fs.readFileSync(path.join(REPO, 'src/core/formatters.js'), 'utf8');
	const ctx = { dashboardLanguage: 'pt-br', EN: {}, ES: {}, Node: { ELEMENT_NODE: 1 }, window: {} };
	vm.runInNewContext(code, ctx);
	assert.throws(
		() => ctx.checkControlResult({ code: 0, stdout: '{"ok":false,"error":"Porta 53 ocupada por outro servico"}' }, 'Falha ao salvar'),
		/Porta 53 ocupada por outro servico/
	);
	assert.throws(
		() => ctx.checkControlResult({ code: 0, stdout: '{"status":"error","message":"Credencial invalida"}' }),
		/Credencial invalida/
	);
	// Valid JSON with ok:true passes through
	const okRes = { code: 0, stdout: '{"ok":true,"status":"ok"}' };
	assert.equal(ctx.checkControlResult(okRes), okRes);
});

test('L6A-P0-41: ark-theme.js String.prototype.format escapes %h and handles %%', () => {
	const themeCode = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/ark-theme.js'), 'utf8');
	const m = themeCode.match(/if \(!String\.prototype\.format\) \{[\s\S]*?\n  \}\n\n  function escHtml[\s\S]*?\n  \}/);
	assert.ok(m, 'Could not locate String.prototype.format + escHtml in ark-theme.js');
	const sandbox = {};
	vm.runInNewContext(
		'delete String.prototype.format;\n' + m[0] + '\n' +
		'globalThis.outH = "Val: %h %% %s".format("<img src=x onerror=1>", "ok");',
		sandbox
	);
	assert.equal(sandbox.outH, 'Val: &lt;img src=x onerror=1&gt; % ok');
});

test('L6A-P0-42 & L6A-P0-44: enhanceSafetyModals ignores #ark-safety-modal, cleans escHandler, hookLuciScript safe', () => {
	const themeCode = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/ark-theme.js'), 'utf8');
	assert.match(themeCode, /btn\.closest\(['"]#ark-safety-modal['"]\)/, 'enhanceSafetyModals must ignore buttons inside #ark-safety-modal');
	assert.match(themeCode, /_arkClose/, 'showSafetyDialog must close previous modal to avoid leaking escHandler');
	assert.match(themeCode, /DOMContentLoaded/, 'hookLuciScript MutationObserver must disconnect on DOMContentLoaded');
	assert.doesNotMatch(themeCode, /var sep = \(cur\.indexOf\('\?'\) === -1\) \? '\?' : '&';/, 'hookLuciScript must not append ?ark= without ?v=');
});

test('L6A-P0-71 & L6A-P0-74: header.ut/header.htm drop invalid application/json luci.js and guard nil boardinfo', () => {
	const ut = fs.readFileSync(path.join(REPO, 'root/usr/share/ucode/luci/template/themes/ark/header.ut'), 'utf8');
	const htm = fs.readFileSync(path.join(REPO, 'root/usr/lib/lua/luci/view/themes/ark/header.htm'), 'utf8');
	assert.doesNotMatch(ut, /type="application\/json"[^>]*luci\.js/);
	assert.doesNotMatch(htm, /type="application\/json"[^>]*luci\.js/);
	assert.match(htm, /util\.ubus\("system",\s*"board"\)\s+or\s+\{\}/);
});

test('L6B-P0-01 / L5A-P0-06: adblock.js and adblock.sh align positional arguments in cloud mode', () => {
	const adJs = fs.readFileSync(path.join(REPO, 'src/modules/adblock.js'), 'utf8');
	assert.doesNotMatch(adJs, /\(mode === 'local' \? cacheMb : prov\)/, 'adblock.js must not shift cloud positional args');
	assert.match(adJs, /const args = \[cmd, mode, cacheMb, prot, par, ss, prov, cCache, String\(webPort\), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept\];/);

	const adSh = fs.readFileSync(path.join(REPO, 'root/usr/lib/ark/modules/adblock.sh'), 'utf8');
	assert.doesNotMatch(adSh, /if \[ "\$chosen_mode" = "local" \] && \[ -n "\$2" \]/, 'adblock_enable must accept unified numeric $2 for cloud mode too');
});

test('L6B-P0-05 & L6B-P0-201 & UI-14: ui.showModal titles use i18n textNode without double-escaping arkEscapeHtml', () => {
	const vpnJs = fs.readFileSync(path.join(REPO, 'src/modules/vpn.js'), 'utf8');
	const wifiJs = fs.readFileSync(path.join(REPO, 'src/modules/wifi.js'), 'utf8');
	assert.doesNotMatch(vpnJs, /ui\.showModal\('Conectar Cliente: ' \+ arkEscapeHtml\(peerName\),/);
	assert.doesNotMatch(vpnJs, /ui\.showModal\('Excluir ' \+ arkEscapeHtml\(p\.name\),/);
	assert.match(vpnJs, /ui\.showModal\(_t\('Conectar Cliente: %s'\)\.replace\('%s',\s*peerName \|\| ''\),/);
	assert.match(vpnJs, /ui\.showModal\(_t\('Excluir %s'\)\.replace\('%s',\s*p\.name \|\| ''\),/);
	assert.doesNotMatch(wifiJs, /ui\.showModal\('Alterar senha — '\s*\+\s*arkEscapeHtml\(ssid\),/);
	assert.match(wifiJs, /ui\.showModal\(_t\('Alterar senha — %s'\)\.replace\('%s',\s*String\(ssid \|\| ''\)\),/);
});

test('L6B-P0-204: showHardwareModal declares const self = this', () => {
	const sysJs = fs.readFileSync(path.join(REPO, 'src/modules/system.js'), 'utf8');
	const idx = sysJs.indexOf('showHardwareModal: function()');
	assert.ok(idx !== -1);
	const body = sysJs.slice(idx, idx + 800);
	assert.match(body, /const self = this;/);
});

test('L6B-P0-206: showWanOptimizationsModal declares irqbalanceFeat before use', () => {
	const nmJs = fs.readFileSync(path.join(REPO, 'src/modules/network_modals.js'), 'utf8');
	const idx = nmJs.indexOf('showWanOptimizationsModal: function');
	assert.ok(idx !== -1);
	const body = nmJs.slice(idx, idx + 1500);
	assert.match(body, /const irqbalanceFeat\s*=/);
});

console.log(`\nSummary: ${passed} passed, ${failed} failed`);
if (failed > 0) process.exit(1);
