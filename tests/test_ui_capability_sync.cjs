const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'src', 'modules', 'lifecycle.js'), 'utf8');
const formattersSource = fs.readFileSync(path.join(__dirname, '..', 'src', 'core', 'formatters.js'), 'utf8');
const oldCaps = { language: 'pt-br', features: { wol: { installed: true, active: true } } };
const newCaps = { language: 'pt-br', features: { wol: { installed: true, active: false } } };

function harness() {
	const items = new Map([['ark_caps', JSON.stringify(oldCaps)]]);
	const storage = {
		getItem: key => items.get(key) || null,
		setItem: (key, value) => items.set(key, value),
		removeItem: key => items.delete(key)
	};
	const notices = [];
	const context = vm.createContext({
		window: { _arkTxState: { epoch: 0 } }, sessionStorage: storage,
		fs: { exec: () => Promise.reject(new Error('RPC not configured')) },
		safe: (promise, fallback) => Promise.resolve(promise).catch(() => fallback),
		ui: { hideModal() {}, addNotification(_title, node) { notices.push(node); } },
		E: (_tag, _attrs, children) => children.join(''),
		L: { bind: (fn, self) => fn.bind(self) },
		dashboardLanguage: 'pt-br', console: { warn() {} },
		Promise, Object, JSON
	});
	vm.runInContext(source + '\nthis.methods = lifecycleMethods;', context);
	const view = Object.assign(Object.create(context.methods), {
		capabilities: oldCaps, dashboardRoot: {}, currentData: {},
		appearanceCount: 0, updateCount: 0, rowCount: 0,
		applyAppearance() { this.appearanceCount++; },
		update() { this.updateCount++; },
		refreshFeatureCenterRows() { this.rowCount++; }
	});
	return { context, view, items, notices };
}

async function main() {
	const h = harness();
	let deliver;
	h.context.fs.exec = () => new Promise(resolve => { deliver = resolve; });
	const initial = await h.view.fetchCapabilities(false);
	assert.equal(initial.features.wol.active, true, 'initial paint uses the cached value');
	deliver({ code: 0, stdout: JSON.stringify(newCaps) });
	await new Promise(setImmediate);
	assert.equal(h.view.capabilities.features.wol.active, false, 'background revalidation updates the live view');
	assert.equal(JSON.parse(h.items.get('ark_caps')).features.wol.active, false);
	assert.equal(h.view.updateCount, 1);
	assert.equal(h.view.rowCount, 1);

	const raced = harness();
	let deliverRace;
	raced.context.fs.exec = () => new Promise(resolve => { deliverRace = resolve; });
	await raced.view.fetchCapabilities(false);
	raced.context.window._arkTxState.epoch = 1;
	deliverRace({ code: 0, stdout: JSON.stringify(newCaps) });
	await new Promise(setImmediate);
	assert.equal(raced.view.capabilities.features.wol.active, true, 'older reply cannot overwrite a newer transaction');
	assert.equal(raced.view.updateCount, 0);
	const concurrent = harness();
	const deliveries = [];
	concurrent.context.fs.exec = () => new Promise(resolve => { deliveries.push(resolve); });
	const firstRead = concurrent.view.fetchCapabilities(true);
	const secondRead = concurrent.view.fetchCapabilities(true);
	deliveries[1]({ code: 0, stdout: JSON.stringify(newCaps) });
	await secondRead;
	deliveries[0]({ code: 0, stdout: JSON.stringify(oldCaps) });
	await assert.rejects(firstRead, /substituída/);
	assert.equal(JSON.parse(concurrent.items.get('ark_caps')).features.wol.active, false,
		'late forced read cannot overwrite a newer capability snapshot');

	h.context.fs.exec = async () => ({ code: 1, stdout: '' });
	await assert.rejects(h.view.fetchCapabilities(true), /Não foi possível confirmar/);
	h.view.fetchCapabilities = () => Promise.reject(new Error('RPC failed'));
	h.view.fetchData = () => Promise.resolve({});
	const ok = await h.view.triggerImmediateRefresh('Sucesso', 'info', false, true);
	assert.equal(ok, false, 'a failed forced read cannot be reported as a successful refresh');
	assert.equal(h.notices.includes('Sucesso'), false);

	const timers = [];
	const reloadNotices = [];
	let refreshCalls = 0;
	let reloadCalls = 0;
	const cache = new Map([['ark_caps', 'stale']]);
	const reloadContext = vm.createContext({
		window: {
			setTimeout: fn => { timers.push(fn); },
			location: { reload: () => { reloadCalls++; } },
			_arkViewInstance: { triggerImmediateRefresh: () => { refreshCalls++; return Promise.resolve(false); } }
		},
		sessionStorage: { removeItem: key => cache.delete(key) },
		ui: { addNotification(_title, node) { reloadNotices.push(node); } },
		E: (_tag, _attrs, children) => children.join(''), Promise, Date, Object
	});
	vm.runInContext(formattersSource + '\nthis.reloadSoon = reloadSoon;', reloadContext);
	const drain = async () => {
		while (timers.length) {
			timers.shift()();
			await new Promise(setImmediate);
		}
	};
	reloadContext.reloadSoon('Aplicado', 1);
	await drain();
	assert.equal(refreshCalls, 5, 'failed reads are retried without repeating the mutation');
	assert.equal(reloadCalls, 0);
	assert.equal(reloadNotices.includes('Aplicado'), false, 'failure never emits the success message');
	assert.ok(reloadNotices.some(value => value.includes('Não foi possível confirmar')));

	reloadContext.window._arkViewInstance.triggerImmediateRefresh = () => { refreshCalls++; return Promise.resolve(true); };
	reloadContext.reloadSoon('Aplicado', 1);
	await drain();
	assert.ok(reloadNotices.includes('Aplicado'), 'success is announced only after the forced read');
	assert.equal(reloadCalls, 0);

	reloadContext.reloadSoon('Mudança estrutural', 1, false, true);
	await drain();
	assert.equal(reloadCalls, 1, 'structural changes load a new page');
	assert.equal(cache.has('ark_caps'), false, 'structural reload invalidates stale capabilities');

	// Runtime anti-false-positive Wi-Fi width & noscan validation against compiled overview.js bundle
	const overviewSource = fs.readFileSync(path.join(__dirname, '..', 'root', 'www', 'luci-static', 'resources', 'view', 'equipe-dashboard', 'overview.js'), 'utf8');
	const bundleBody = overviewSource.replace(/return\s+view\.extend\([\s\S]*?\);\s*$/, '\nreturn { isWifiNoscanActive, resolveBandLiveApIfname, parseLiveAirWidth, describeBandWidthRuntime };');
	const bundleCtx = vm.createContext({
		view: { extend: x => x },
		dom: null,
		rpc: { declare: () => () => Promise.resolve({}) },
		poll: { add() {} },
		fs: { exec: () => Promise.resolve({}), read: () => Promise.resolve('') },
		ui: {},
		L: { bind: fn => fn },
		E: () => ({}),
		window: { innerWidth: 1440 },
		document: { getElementById: () => null },
		navigator: { language: 'pt-BR' },
		Promise, Object, Array, String, Number, Math, JSON, RegExp, Date
	});
	const rtApi = vm.runInContext('(function(){\n' + bundleBody + '\n})()', bundleCtx);

	// Cenário 1: UCI HT40 sem noscan + iwinfo HT20 (channel: 1, center_chan1: 1) -> selectedWidth2g='20', recuo OBSS detectado
	const rt1 = rtApi.describeBandWidthRuntime('2g', { band: '2g', htmode: 'HT40' }, { channel: 1, center_chan1: 1, frequency: 2412, htmode: 'HT20' }, { hasHw: true, radioUp: true, pending: false, ifname: 'phy0-ap0' });
	assert.equal(rt1.selectedWidth2g, '20');
	assert.equal(rt1.noscanActive, false);
	assert.equal(rt1.air.widthMhz, '20');
	assert.ok(rt1.cardModeText.includes('recuo OBSS'), rt1.cardModeText);

	// Cenário 2: UCI HT40 sem noscan + iwinfo HT40 (channel: 1, center_chan1: 3) -> selectedWidth2g='20', mostra 40 MHz no ar sem mentir noscan=1
	const rt2 = rtApi.describeBandWidthRuntime('2g', { band: '2g', htmode: 'HT40' }, { channel: 1, center_chan1: 3, frequency: 2412, htmode: 'HT40' }, { hasHw: true, radioUp: true, pending: false, ifname: 'phy0-ap0' });
	assert.equal(rt2.selectedWidth2g, '20');
	assert.equal(rt2.noscanActive, false);
	assert.equal(rt2.air.widthMhz, '40');
	assert.ok(rt2.cardModeText.includes('auto s/ noscan'), rt2.cardModeText);
	assert.ok(rt2.modalBadgeText.includes('sem trava noscan=1'), rt2.modalBadgeText);

	// Cenário 3: UCI HT40 com noscan='1' + iwinfo HT40 (channel: 1, center_chan1: 3) -> selectedWidth2g='40', noscanActive=true
	const rt3 = rtApi.describeBandWidthRuntime('2g', { band: '2g', htmode: 'HT40', noscan: '1' }, { channel: 1, center_chan1: 3, frequency: 2412, htmode: 'HT40' }, { hasHw: true, radioUp: true, pending: false, ifname: 'phy0-ap0' });
	assert.equal(rt3.selectedWidth2g, '40');
	assert.equal(rt3.noscanActive, true);
	assert.equal(rt3.air.widthMhz, '40');
	assert.ok(rt3.cardModeText.includes('noscan=1'), rt3.cardModeText);

	// Cenário 4: Driver bugado reportando htmode='HT40' mas channel=6, center_chan1=6 -> nl80211 física força 20 MHz
	const rt4 = rtApi.describeBandWidthRuntime('2g', { band: '2g', htmode: 'HT40', noscan: '1' }, { channel: 6, center_chan1: 6, frequency: 2437, htmode: 'HT40' }, { hasHw: true, radioUp: true, pending: false, ifname: 'phy0-ap0' });
	assert.equal(rt4.air.active, true);
	assert.equal(rt4.air.widthMhz, '20');
	assert.ok(rt4.cardModeText.includes('limitado pelo driver'), rt4.cardModeText);

	// Cenário 5: Rádio desligado / CAC DFS (channel: 0 ou {}) -> air.active=false, widthMhz=''
	const rt5a = rtApi.parseLiveAirWidth({ channel: 0, frequency: 0, htmode: 'HE160' }, '5g');
	const rt5b = rtApi.parseLiveAirWidth({}, '2g');
	assert.equal(rt5a.active, false);
	assert.equal(rt5a.widthMhz, '');
	assert.equal(rt5b.active, false);
	assert.equal(rt5b.widthMhz, '');
	const liveDown = rtApi.resolveBandLiveApIfname('2g', { values: { radio0: { '.type': 'wifi-device', band: '2g' } } }, { radio0: { up: false, retry_setup_failed: true, interfaces: [{ ifname: 'phy0-ap0' }] } });
	assert.equal(liveDown.ifname, '');

	// Cenário 6: 5 GHz UCI HE160 + iwinfo HE80 (channel: 36, center_chan1: 42) -> widthMhz='80' e alerta divergência
	const rt6 = rtApi.describeBandWidthRuntime('5g', { band: '5g', htmode: 'HE160' }, { channel: 36, center_chan1: 42, frequency: 5180, htmode: 'HE80' }, { hasHw: true, radioUp: true, pending: false, ifname: 'phy1-ap0' });
	assert.equal(rt6.air.widthMhz, '80');
	assert.equal(rt6.modalBadgeClass, 'warning');
	assert.ok(rt6.cardModeText.includes('80 MHz no ar • UCI HE160'), rt6.cardModeText);

	process.stdout.write('UI capability sync + Wi-Fi air-width runtime: 14 scenarios passed\n');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
