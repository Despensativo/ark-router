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
	let nextTimerId = 1;
	let fakeNow = 0;
	const reloadNotices = [];
	let refreshCalls = 0;
	let reloadCalls = 0;
	const cache = new Map([['ark_caps', 'stale']]);
	const reloadContext = vm.createContext({
		window: {
			setTimeout: (fn, ms) => {
				const id = nextTimerId++;
				timers.push({ id, fn, at: fakeNow + Math.max(0, Number(ms) || 0) });
				return id;
			},
			clearTimeout: id => {
				const idx = timers.findIndex(t => t.id === id);
				if (idx !== -1) timers.splice(idx, 1);
			},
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
			timers.sort((a, b) => (a.at - b.at) || (a.id - b.id));
			const next = timers.shift();
			fakeNow = next.at;
			next.fn();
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

	// Cenário 7: OOTB cold load with backend language='auto' + <html lang=""> uses navigator.languages
	const makeOotbHarness = ({ docLang = '', navLanguages = ['en-US', 'en'], navLanguage = 'en-US', storedLang = null, capReply = { language: 'auto', features: { wol: { installed: true } } }, cachedCaps = null } = {}) => {
		const sessionMap = new Map(cachedCaps ? [['ark_caps', JSON.stringify(cachedCaps)]] : []);
		const localMap = new Map(storedLang ? [['ark_lang', storedLang]] : []);
		const loadedLangs = [];
		let bgDeliver = null;
		const ctx = vm.createContext({
			window: { _arkTxState: { epoch: 0 } },
			document: { documentElement: { lang: docLang }, body: {} },
			navigator: { languages: navLanguages, language: navLanguage },
			localStorage: {
				getItem: k => (localMap.has(k) ? localMap.get(k) : null),
				setItem: (k, v) => localMap.set(k, String(v))
			},
			sessionStorage: {
				getItem: k => (sessionMap.has(k) ? sessionMap.get(k) : null),
				setItem: (k, v) => sessionMap.set(k, String(v)),
				removeItem: k => sessionMap.delete(k)
			},
			fs: {
				exec: () => (cachedCaps ? new Promise(r => { bgDeliver = r; }) : Promise.resolve({ code: 0, stdout: JSON.stringify(capReply) }))
			},
			safe: (p, fb) => Promise.resolve(p).catch(() => fb),
			ui: { hideModal() {}, addNotification() {} },
			E: (_tag, _attrs, children) => (children || []).join(''),
			L: { bind: (fn, self) => fn.bind(self) },
			dashboardLanguage: 'pt-br',
			loadDashboardLanguage: async lang => { loadedLangs.push(lang); ctx.dashboardLanguage = lang; },
			enableTranslation() {},
			translateTree() {},
			console: { warn() {} },
			Promise, Object, Array, String, JSON
		});
		vm.runInContext(source + '\nthis.methods = lifecycleMethods;', ctx);
		const view = Object.assign(Object.create(ctx.methods), {
			dashboardRoot: {}, currentData: {}, updateCount: 0,
			applyAppearance() {}, update() { this.updateCount++; }, refreshFeatureCenterRows() {}
		});
		return { ctx, view, loadedLangs, deliverBg: payload => bgDeliver({ code: 0, stdout: JSON.stringify(payload) }) };
	};

	const ootbEn = makeOotbHarness({ docLang: '', navLanguages: ['en-US', 'en'] });
	await ootbEn.view.fetchCapabilities(false);
	assert.equal(ootbEn.ctx.dashboardLanguage, 'en', 'cold load auto + English browser resolves to en');
	assert.equal(ootbEn.ctx.document.documentElement.lang, 'en');
	assert.deepEqual(ootbEn.loadedLangs, ['en']);

	// Cenário 8: Background features refresh returning 'pt-br' or 'auto' must NOT revert English UI
	const antiRevert = makeOotbHarness({
		docLang: 'auto',
		navLanguages: ['en-US'],
		cachedCaps: { language: 'auto', features: { wol: { installed: true, active: true } } }
	});
	await antiRevert.view.fetchCapabilities(false);
	assert.equal(antiRevert.ctx.dashboardLanguage, 'en');
	antiRevert.deliverBg({ language: 'pt-br', features: { wol: { installed: true, active: false } } });
	await new Promise(setImmediate);
	assert.equal(antiRevert.ctx.dashboardLanguage, 'en', 'background features refresh must NOT revert en to pt-br');

	// Cenário 9: Explicit backend pt-br still respected when <html lang=""> and localStorage empty
	const explicitPt = makeOotbHarness({ docLang: '', navLanguages: ['en-US'], capReply: { language: 'pt-br', features: { wol: { installed: true } } } });
	await explicitPt.view.fetchCapabilities(false);
	assert.equal(explicitPt.ctx.dashboardLanguage, 'pt-br');

	// Cenário 10: OOTB ES detection via navigator.language
	const ootbEs = makeOotbHarness({ docLang: 'auto', navLanguages: ['es-419'], navLanguage: 'es-419', capReply: { language: '', features: { wol: { installed: true } } } });
	await ootbEs.view.fetchCapabilities(false);
	assert.equal(ootbEs.ctx.dashboardLanguage, 'es');

	// Cenário 11: #167 language_mode='auto' + language_explicit=false resolves navigator.languages even if backend language='pt-br'
	const metaAutoEn = makeOotbHarness({
		docLang: '',
		navLanguages: ['en-US'],
		capReply: { language: 'pt-br', language_mode: 'auto', language_explicit: false, features: { wol: { installed: true } } }
	});
	const resMetaAuto = await metaAutoEn.view.fetchCapabilities(false);
	assert.equal(metaAutoEn.ctx.dashboardLanguage, 'en', 'language_explicit=false lets browser en win over pt-br fallback');
	assert.equal(resMetaAuto.language, 'en');
	assert.equal(resMetaAuto.language_mode, 'auto');

	const metaExplicitPt = makeOotbHarness({
		docLang: 'auto',
		navLanguages: ['en-US'],
		capReply: { language: 'pt-br', language_mode: 'explicit', language_explicit: true, features: { wol: { installed: true } } }
	});
	await metaExplicitPt.view.fetchCapabilities(false);
	assert.equal(metaExplicitPt.ctx.dashboardLanguage, 'pt-br', 'language_explicit=true preserves explicit pt-br despite en browser');

	// Cenário 12: formatters.js backend tokens & bidirectional EN/PT-BR/ES messages (#167 integration)
	const fmtCtx = vm.createContext({ dashboardLanguage: 'pt-br', EN: {}, ES: {}, Object, String, RegExp, Math });
	vm.runInContext(formattersSource + '\nthis.arkTranslateBackendText = arkTranslateBackendText;', fmtCtx);
	assert.match(fmtCtx.arkTranslateBackendText('TLS_NO_CA'), /Certificados CA/);
	assert.match(fmtCtx.arkTranslateBackendText('TLS_CLOCK'), /Relógio do roteador/);
	assert.match(fmtCtx.arkTranslateBackendText('TLS_POLICY: Only https:// URLs are permitted.'), /Bloqueio de política TLS/);
	assert.match(fmtCtx.arkTranslateBackendText('HTTP_404'), /HTTP 404/);
	assert.match(fmtCtx.arkTranslateBackendText('HTTP_403_RATELIMIT'), /HTTP 403/);
	assert.match(fmtCtx.arkTranslateBackendText('UCLIENT_CSP_TIMEOUT'), /uclient-fetch/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_TIMEOUT: Request timed out'), /Tempo limite de conexão esgotado/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_ERROR: Download failed'), /Falha de rede ao conectar ao GitHub/);
	assert.match(fmtCtx.arkTranslateBackendText('Downgrade blocked: installed version (2.2.38) is newer than release (2.2.37).'), /Downgrade bloqueado: a versão instalada \(2\.2\.38\) é mais recente que o release \(2\.2\.37\)/);
	assert.match(fmtCtx.arkTranslateBackendText('Insufficient /overlay flash space: only 400 KB free (minimum 650 KB required).'), /Espaço insuficiente na Flash \(\/overlay\): apenas 400 KB livres \(mínimo necessário: 650 KB\)/);
	assert.match(fmtCtx.arkTranslateBackendText('Update package asset unavailable'), /Pacote de atualização indisponível/);
	assert.match(fmtCtx.arkTranslateBackendText('Fatal error: Failed to download luci.apk with valid TLS verification (TLS_NO_CA: missing CA).'), /Erro fatal: Falha ao baixar luci\.apk com verificação TLS válida \(Certificados CA do sistema ausentes\)/);
	assert.match(fmtCtx.arkTranslateBackendText('Update downloaded, but installed version remains older (2.2.37 < 2.2.38). Release asset may be outdated or rejected by package manager.'), /Atualização baixada, mas a versão instalada continua antiga \(2\.2\.37 < 2\.2\.38\)/);
	assert.match(fmtCtx.arkTranslateBackendText('IRQ Balance is unnecessary and contraindicated on this hardware: interrupts and DMA rings are distributed natively in silicon.'), /O IRQ Balance é desnecessário/);
	assert.match(fmtCtx.arkTranslateBackendText('irqbalance cannot be enabled on routers with native hardware Ethernet/PPE queues.'), /O irqbalance não pode ser ativado/);
	assert.match(fmtCtx.arkTranslateBackendText('Downloading from GitHub Release v2.2.38...'), /Baixando do GitHub Release v2\.2\.38/);

	fmtCtx.dashboardLanguage = 'en';
	assert.match(fmtCtx.arkTranslateBackendText('TLS_NO_CA'), /System CA certificates missing/);
	assert.match(fmtCtx.arkTranslateBackendText('TLS_POLICY: Only https:// URLs are permitted.'), /TLS policy violation/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_TIMEOUT: Request timed out'), /Connection timed out while downloading from GitHub/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_ERROR: Download failed'), /Network error while connecting to GitHub/);
	assert.match(fmtCtx.arkTranslateBackendText('Fatal error: Failed to download luci.apk with valid TLS verification (TLS_NO_CA: missing CA).'), /Fatal error: Failed to download luci\.apk with valid TLS verification \(System CA certificates missing\)\./);
	assert.match(fmtCtx.arkTranslateBackendText('Downgrade blocked: installed version (2.2.38) is newer than release (2.2.37).'), /Downgrade blocked: installed version \(2\.2\.38\) is newer than release \(2\.2\.37\)\./);
	assert.match(fmtCtx.arkTranslateBackendText('Erro fatal: Não foi possível baixar o arquivo app.apk com verificação TLS válida.'), /Fatal error: Could not download file app\.apk/);
	assert.match(fmtCtx.arkTranslateBackendText('BLOQUEIO DE SEGURANCA: downgrade blocked (installed=2.2.38 downloaded=v2.2.37).'), /SECURITY BLOCK: downgrade blocked/);
	assert.match(fmtCtx.arkTranslateBackendText('Overhead corrigido para 44B (linklayer=atm) para ADSL ATM (celulas 53B, linklayer=atm).'), /Overhead fixed to 44B \(linklayer=atm\) for ADSL ATM/);
	assert.match(fmtCtx.arkTranslateBackendText('Hardware PPE desativado (Túnel WAN DS-Lite/MAP/464XLAT ou VPN de rota padrão incompatível com PPE)'), /Hardware PPE disabled/);
	assert.match(fmtCtx.arkTranslateBackendText('Ativado (distribui tarefas entre os 4 núcleos)'), /Enabled \(distributes tasks across 4 cores\)/);

	fmtCtx.dashboardLanguage = 'es';
	assert.match(fmtCtx.arkTranslateBackendText('TLS_CLOCK'), /Reloj del router desincronizado/);
	assert.match(fmtCtx.arkTranslateBackendText('TLS_POLICY: Only https:// URLs are permitted.'), /Violación de política TLS/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_TIMEOUT: Request timed out'), /Tiempo de espera agotado al descargar desde GitHub/);
	assert.match(fmtCtx.arkTranslateBackendText('NET_ERROR: Download failed'), /Error de red al conectar con GitHub/);
	assert.match(fmtCtx.arkTranslateBackendText('Downgrade blocked: installed version (2.2.38) is newer than release (2.2.37).'), /Downgrade bloqueado: la versión instalada \(2\.2\.38\) es más reciente/);
	assert.match(fmtCtx.arkTranslateBackendText('Insufficient /overlay flash space: only 400 KB free (minimum 650 KB required).'), /Espacio insuficiente en Flash \(\/overlay\): solo 400 KB libres/);
	assert.match(fmtCtx.arkTranslateBackendText('Fatal error: Failed to download luci.apk with valid TLS verification (TLS_NO_CA: missing CA).'), /Error fatal: Error al descargar luci\.apk con verificación TLS válida \(Faltan certificados CA del sistema\)\./);
	assert.match(fmtCtx.arkTranslateBackendText('irqbalance cannot be enabled on routers with native hardware Ethernet/PPE queues.'), /irqbalance no puede activarse en routers/);
	assert.match(fmtCtx.arkTranslateBackendText('Espaço insuficiente na Flash (/overlay): apenas 320 KB livres. O ponto de corte mínimo é de 650 KB para garantir a integridade do sistema.'), /Espacio insuficiente en Flash \(\/overlay\): solo 320 KB libres/);
	assert.match(fmtCtx.arkTranslateBackendText('Overhead corrigido de \'0B\' para 44B (ethernet, mpu 84) para Fibra FTTH/PPPoE (cobertura L1/L2 anti-bufferbloat).'), /Overhead corregido de '0B' a 44B \(ethernet, mpu 84\) para Fibra FTTH\/PPPoE/);

	process.stdout.write('UI capability sync + Wi-Fi air-width runtime + OOTB i18n (#167): 25 scenarios passed\n');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
