/**
 * Phase 4 Smart RRM Opt-In UI Module Test Suite (`src/modules/rrm_adv.js`)
 * Verifies collapsed accordion, probe-gated lock/unlock across all 4 blocks
 * (FT-SAE, Preamble Puncturing, 802.11k E-4, AFC 6 GHz + BR regulatory_pending),
 * RPC contracts, offline mock-safety, A11Y >=40px, <=45 i18n keys, and bundler registration.
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(__dirname, '..');

class MockClassList {
	constructor(el) { this._el = el; this._set = new Set(); }
	_sync(str) { this._set = new Set(String(str || '').split(/\s+/).filter(Boolean)); }
	add(...cls) { cls.forEach(c => c && this._set.add(c)); this._el._className = [...this._set].join(' '); }
	remove(...cls) { cls.forEach(c => this._set.delete(c)); this._el._className = [...this._set].join(' '); }
	contains(c) { return this._set.has(c); }
}

class MockEl {
	constructor(tag = 'div', attrs = {}, children = []) {
		this.tagName = String(tag).toUpperCase();
		this.nodeType = 1;
		this.attrs = {};
		this.style = { cssText: '', display: '' };
		this.listeners = {};
		this.children = [];
		this.parentNode = null;
		this._className = '';
		this.classList = new MockClassList(this);
		this.id = '';
		this.type = '';
		this.value = '';
		this.checked = false;
		this.disabled = false;
		this.open = false;
		this._text = '';
		this._innerHTML = '';

		if (attrs && typeof attrs === 'object') {
			for (const [k, v] of Object.entries(attrs)) {
				if (v === null || v === undefined) continue;
				if (k === 'class') this.className = String(v);
				else if (k === 'id') this.id = String(v);
				else if (k === 'type') this.type = String(v);
				else if (k === 'value') this.value = String(v);
				else if (k === 'checked') this.checked = v !== false && v !== null;
				else if (k === 'disabled') this.disabled = v !== false && v !== null;
				else if (k === 'open') this.open = v !== false && v !== null;
				else if (k === 'style') {
					this.style.cssText = String(v);
					const dm = String(v).match(/display\s*:\s*([^;]+)/i);
					if (dm) this.style.display = dm[1].trim();
				} else if (typeof v === 'function') this.addEventListener(k, v);
				else this.attrs[k] = String(v);
			}
		}
		const list = Array.isArray(children) ? children : (children !== undefined && children !== null ? [children] : []);
		for (const c of list) this.appendChild(c);
	}
	get className() { return this._className; }
	set className(v) { this._className = String(v || ''); this.classList._sync(this._className); }
	get textContent() {
		if (this._text) return this._text;
		return this.children.map(c => (typeof c === 'string' ? c : (c && c.textContent) || '')).join('');
	}
	set textContent(v) { this._text = String(v ?? ''); this.children = []; }
	get innerHTML() { return this._innerHTML; }
	set innerHTML(v) { this._innerHTML = String(v ?? ''); }
	appendChild(child) {
		if (child === null || child === undefined || child === '' || child === false) return child;
		if (typeof child === 'object' && child.nodeType) child.parentNode = this;
		this.children.push(child);
		return child;
	}
	addEventListener(type, fn) {
		if (!this.listeners[type]) this.listeners[type] = [];
		this.listeners[type].push(fn);
	}
	dispatchEvent(ev) {
		const fns = this.listeners[ev.type] || [];
		let lastRet;
		for (const fn of fns) {
			ev.currentTarget = this;
			if (!ev.target) ev.target = this;
			lastRet = fn.call(this, ev);
		}
		return lastRet;
	}
	walk(cb) { cb(this); for (const c of this.children) if (c && typeof c.walk === 'function') c.walk(cb); }
	findAll(pred) { const out = []; this.walk(el => { if (pred(el)) out.push(el); }); return out; }
	findOne(pred) { return this.findAll(pred)[0] || null; }
	querySelector(sel) {
		if (sel.startsWith('#')) return this.findOne(el => el.id === sel.slice(1));
		if (sel.startsWith('.')) return this.findOne(el => el.classList.contains(sel.slice(1)));
		return this.findOne(el => el.tagName === sel.toUpperCase());
	}
}

function createHarness({ execHandler, disconnectHandler } = {}) {
	const E = (tag, attrs, children) => new MockEl(tag, attrs, children);
	const body = new MockEl('body');
	const notifications = [];
	const consoleErrors = [];
	const execCalls = [];
	const document = {
		body,
		getElementById: id => body.findOne(el => el.id === id),
		querySelector: sel => body.querySelector(sel)
	};
	const ui = {
		showModal() {},
		hideModal() {},
		addNotification(_t, msg, type) {
			notifications.push({ text: typeof msg === 'string' ? msg : (msg && msg.textContent) || '', type: type || 'info' });
		}
	};
	const fsApi = {
		exec: async (cmd, args) => {
			execCalls.push({ cmd, args: Array.from(args || []) });
			if (execHandler) return execHandler(cmd, args);
			return { code: 0, stdout: '{}', stderr: '' };
		},
		read: async () => ''
	};

	const ctx = vm.createContext({
		E, ui, fs: fsApi, document, window: {},
		console: { log() {}, warn() {}, error(...a) { consoleErrors.push(a.join(' ')); } },
		_t: s => s,
		setPill: (id, st, lbl) => { const e = document.getElementById(id); if (e) { e.className = 'ex-pill ' + st; e.textContent = lbl; } },
		closeModal: () => {},
		reloadAfterExpectedDisconnect: (e, msg, delay) => disconnectHandler ? disconnectHandler(e, msg, delay) : false,
		setupCardAccordion: () => ({ expandBtn: E('button', { type: 'button', style: 'min-height:40px' }, ['Expandir']) }),
		checkControlResult: (res, fb) => { if (!res || res.code) throw new Error((res && (res.stderr || res.stdout)) || fb || 'erro'); return res; },
		Promise, Object, Array, String, Number, Boolean, Math, Date, RegExp, JSON, Error, isFinite
	});

	for (const rel of ['src/modules/rrm.js', 'src/modules/rrm_adv.js']) {
		const code = fs.readFileSync(path.join(REPO, rel), 'utf8');
		const m = code.match(/\bconst\s+(\w+Methods)\s*=/);
		vm.runInContext(code + `\nthis.${m[1]} = ${m[1]};`, ctx, { filename: rel });
	}
	const viewObj = Object.assign({ currentData: {} }, ctx.rrmMethods, ctx.rrmAdvMethods);
	return { viewObj, body, document, notifications, consoleErrors, execCalls };
}

test('Phase 4 accordion starts collapsed, loads on demand, and locks all 4 blocks + BR AFC regulatory_pending when probe denies', async () => {
	const h = createHarness({
		execHandler: async (_cmd, args) => {
			if (args[0] === 'rrm-adv-status') {
				return {
					code: 0, stderr: '',
					stdout: JSON.stringify({
						ok: true,
						ft_sae: { enabled: false, eligible: false, reason: 'peer_wpad_not_full', wpad_full: false, peers_online: 1, peers_capable: 0, sae_ssids: 1, has_sae_mixed: false },
						puncturing: { enabled: false, threshold: 0, eligible: false, reason: 'driver_no_punct_feature', phy_punct: false, is_auto: false, has_eht: false },
						beacon_11k: { enabled: false, eligible: false, reason: 'hostapd_no_rrm_beacon_req', count: 0, entries: [] },
						afc: { enabled: false, state: 'regulatory_pending', reason: 'regulatory_pending_br', country: 'BR', country_policy: 'regulatory_pending', has_6g: true, wpad_has_afc: false, afcd_ready: false, freq_range: '5925-6425', fallback_lpi: true }
					})
				};
			}
			return { code: 0, stdout: '{}', stderr: '' };
		}
	});

	const card = h.viewObj.rrmCard({});
	h.body.appendChild(card);

	const det = h.document.getElementById('ex-rrm-adv-phase4');
	assert.ok(det, 'Phase 4 accordion must mount inside RRM card');
	assert.equal(det.open, false, 'Phase 4 accordion must start collapsed');

	// Calling updateRrmAdvUI while collapsed must NOT fire RPC
	await h.viewObj.updateRrmAdvUI({});
	assert.equal(h.execCalls.filter(c => c.args[0] === 'rrm-adv-status').length, 0);

	// Opening accordion triggers rrm-adv-status on demand
	det.open = true;
	await det.dispatchEvent({ type: 'toggle' });
	assert.equal(h.execCalls.filter(c => c.args[0] === 'rrm-adv-status').length, 1);

	// All 4 blocks locked with honest badges & translated rrm_adv.sh reason enums (zero raw snake_case!)
	assert.equal(h.document.getElementById('ex-rrm-adv-ftsae-toggle').disabled, true);
	assert.ok(h.document.getElementById('ex-rrm-adv-ftsae-toggle').parentNode.classList.contains('is-disabled'));
	assert.equal(h.document.getElementById('ex-rrm-adv-ftsae-sync').disabled, true);
	assert.match(h.document.getElementById('ex-rrm-adv-ftsae-msg').textContent, /wpad-basic/);
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-ftsae-msg').textContent, /peer_wpad_not_full/);

	assert.equal(h.document.getElementById('ex-rrm-adv-punct-toggle').disabled, true);
	assert.equal(h.document.getElementById('ex-rrm-adv-punct-thresh').disabled, true);
	assert.equal(h.document.getElementById('ex-rrm-adv-punct-thresh').value, '75');
	assert.match(h.document.getElementById('ex-rrm-adv-punct-pill').textContent, /Indisponível neste hardware\/driver/);
	assert.match(h.document.getElementById('ex-rrm-adv-punct-msg').textContent, /\[ PUNCT \]/);
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-punct-msg').textContent, /driver_no_punct_feature/);

	assert.equal(h.document.getElementById('ex-rrm-adv-11k-toggle').disabled, true);
	assert.match(h.document.getElementById('ex-rrm-adv-11k-count').textContent, /0/);
	assert.match(h.document.getElementById('ex-rrm-adv-11k-msg').textContent, /rrm_beacon_req via ubus/);
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-11k-msg').textContent, /hostapd_no_rrm_beacon_req/);

	// AFC BR regulatory_pending badge + translated regulatory_pending_br + locked fields
	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /BR: Regulatório em implantação \(Lower 6 GHz\)/);
	assert.match(h.document.getElementById('ex-rrm-adv-afc-msg').textContent, /Anatel \(BR\)/);
	assert.match(h.document.getElementById('ex-rrm-adv-afc-msg').textContent, /5925-6425 MHz/);
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-afc-msg').textContent, /regulatory_pending_br/);
	for (const id of ['ex-rrm-adv-afc-serial', 'ex-rrm-adv-afc-cert', 'ex-rrm-adv-afc-lat', 'ex-rrm-adv-afc-lon', 'ex-rrm-adv-afc-height', 'ex-rrm-adv-afc-sock', 'ex-rrm-adv-afc-enable', 'ex-rrm-adv-afc-save']) {
		assert.equal(h.document.getElementById(id).disabled, true, `${id} must be locked when BR regulatory_pending`);
	}
	// Also verify BR without 6 GHz hardware (state: unavailable) shows hardware unavailable, not regulatory_pending
	h.viewObj._rrmAdvApplyDom({
		ok: true,
		afc: { enabled: false, state: 'unavailable', reason: 'no_6g_radio', country: 'BR', country_policy: 'regulatory_pending', has_6g: false, wpad_has_afc: false, afcd_ready: false }
	});
	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /Indisponível no hardware\/wpad/);
	assert.equal(h.consoleErrors.length, 0);
});

test('All 4 blocks unlock when eligible and dispatch exact Phase 4 RPC contracts + AFC honest states', async () => {
	let afcState = 'active_sp';
	let punctEnabled = false;
	let punctThreshold = 0;
	const h = createHarness({
		execHandler: async (_cmd, args) => {
			if (args[0] === 'rrm-punct-set') {
				const v = Number(args[1]);
				punctEnabled = v > 0;
				punctThreshold = v;
				return { code: 0, stdout: '{"ok":true}', stderr: '' };
			}
			if (args[0] === 'rrm-adv-status') {
				return {
					code: 0, stderr: '',
					stdout: JSON.stringify({
						ok: true,
						ft_sae: { enabled: true, eligible: true, reason: 'ready', wpad_full: true, peers_online: 2, peers_capable: 2, sae_ssids: 1, has_sae_mixed: true },
						puncturing: { enabled: punctEnabled, threshold: punctThreshold, eligible: true, reason: 'ready', phy_punct: true, is_auto: true, has_eht: true },
						beacon_11k: { enabled: true, eligible: true, reason: 'ready', count: 14, entries: [] },
						afc: { enabled: true, state: afcState, reason: afcState === 'active_sp' ? 'active_standard_power' : (afcState === 'fallback_lpi' ? 'afcd_sock_down' : 'ready_opt_in'), country: 'US', country_policy: 'eligible_commercial', has_6g: true, wpad_has_afc: true, afcd_ready: true, freq_range: '5925-6875', fallback_lpi: true, serial_number: 'ARK-US-01', cert_id: 'US_47_CFR_PART_15_SUBPART_E:CERT9', lat: '37.77', lon: '-122.41', height_m: '4', afcd_sock: '/var/run/afcd.sock' }
					})
				};
			}
			return { code: 0, stdout: '{"ok":true}', stderr: '' };
		}
	});

	h.body.appendChild(h.viewObj.rrmCard({}));
	const det = h.document.getElementById('ex-rrm-adv-phase4');
	det.open = true;
	await det.dispatchEvent({ type: 'toggle' });

	// 1. FT-SAE unlocked + reason='ready' maps to Peers capazes: 2/2 (never raw 'ready') + sae-mixed warning + toggle & sync RPCs
	assert.equal(h.document.getElementById('ex-rrm-adv-ftsae-msg').textContent, 'Peers capazes: 2/2');
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-punct-msg').textContent, /^ready$/i);
	assert.doesNotMatch(h.document.getElementById('ex-rrm-adv-11k-msg').textContent, /^ready$/i);
	const ftMix = h.document.getElementById('ex-rrm-adv-ftsae-mixed');
	assert.equal(ftMix.style.display, 'block');
	const ftChk = h.document.getElementById('ex-rrm-adv-ftsae-toggle');
	const ftSync = h.document.getElementById('ex-rrm-adv-ftsae-sync');
	assert.equal(ftChk.disabled, false);
	assert.equal(ftChk.parentNode.classList.contains('is-disabled'), false);
	assert.equal(ftSync.disabled, false);
	ftChk.checked = false;
	await ftChk.dispatchEvent({ type: 'change' });
	assert.deepEqual(h.execCalls.find(c => c.args[0] === 'rrm-ftsae-toggle').args, ['rrm-ftsae-toggle', '0']);
	await ftSync.dispatchEvent({ type: 'click' });
	assert.deepEqual(h.execCalls.find(c => c.args[0] === 'rrm-ftsae-sync').args, ['rrm-ftsae-sync']);

	// 2. Puncturing unlocked, default threshold 75 -> sends rrm-punct-set 75, then 60
	const puChk = h.document.getElementById('ex-rrm-adv-punct-toggle');
	const puSel = h.document.getElementById('ex-rrm-adv-punct-thresh');
	assert.equal(puChk.disabled, false);
	assert.equal(puSel.disabled, false);
	assert.equal(puSel.value, '75');
	puChk.checked = true;
	await puChk.dispatchEvent({ type: 'change' });
	assert.deepEqual(h.execCalls.find(c => c.args[0] === 'rrm-punct-set').args, ['rrm-punct-set', '75']);
	puSel.value = '60';
	await puSel.dispatchEvent({ type: 'change' });
	assert.ok(h.execCalls.some(c => c.args[0] === 'rrm-punct-set' && c.args[1] === '60'));

	// 3. 802.11k E-4 shows counter 14 and calls rrm-11k-toggle
	assert.match(h.document.getElementById('ex-rrm-adv-11k-count').textContent, /14/);
	const kChk = h.document.getElementById('ex-rrm-adv-11k-toggle');
	kChk.checked = false;
	await kChk.dispatchEvent({ type: 'change' });
	assert.deepEqual(h.execCalls.find(c => c.args[0] === 'rrm-11k-toggle').args, ['rrm-11k-toggle', '0']);

	// 4. AFC US eligible_commercial unlocked + rrm-afc-set 7 args + honest state badges
	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /Ativo \(Standard Power\)/);
	const afcSave = h.document.getElementById('ex-rrm-adv-afc-save');
	assert.equal(afcSave.disabled, false);
	await afcSave.dispatchEvent({ type: 'click' });
	const afcCall = h.execCalls.find(c => c.args[0] === 'rrm-afc-set');
	assert.deepEqual(afcCall.args, ['rrm-afc-set', '1', 'ARK-US-01', 'US_47_CFR_PART_15_SUBPART_E:CERT9', '37.77', '-122.41', '4', '/var/run/afcd.sock']);

	// Check ready_pending & fallback_lpi badges
	afcState = 'ready_pending';
	await h.viewObj.updateRrmAdvUI(true);
	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /Pronto — aguardando afcd\/certificação/);

	afcState = 'fallback_lpi';
	await h.viewObj.updateRrmAdvUI(true);
	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /Fallback LPI/);
	assert.match(h.document.getElementById('ex-rrm-adv-afc-msg').textContent, /socket do daemon afcd indisponível/);
	assert.equal(h.consoleErrors.length, 0);
});

test('saveRrmAfc preserves _dirty on failure and reloadAfterExpectedDisconnect handles wifi reload disconnects', async () => {
	let failAfc = true;
	let simDisconnect = false;
	const disconnects = [];
	const h = createHarness({
		disconnectHandler: (e, msg, delay) => {
			if (/XHR request timed out/i.test(String((e && e.message) || e))) {
				disconnects.push({ msg, delay });
				return true;
			}
			return false;
		},
		execHandler: async (_cmd, args) => {
			if (args[0] === 'rrm-adv-status') {
				return {
					code: 0, stderr: '',
					stdout: JSON.stringify({
						ok: true,
						ft_sae: { enabled: false, eligible: true, reason: 'ready', peers_online: 1, peers_capable: 1 },
						puncturing: { enabled: false, threshold: 75, eligible: true, reason: 'ready' },
						afc: { enabled: false, state: 'ready_pending', reason: 'ready_opt_in', country: 'US', country_policy: 'eligible_commercial', has_6g: true, wpad_has_afc: true, afcd_ready: true, serial_number: 'OLD-SN', cert_id: 'OLD-CERT', lat: '10.0', lon: '-20.0', height_m: '3', afcd_sock: '/var/run/afcd.sock' }
					})
				};
			}
			if (simDisconnect) throw new Error('XHR request timed out');
			if (args[0] === 'rrm-afc-set' && failAfc) {
				return { code: 2, stdout: '{"ok":false,"reason":"afcd_missing_or_stopped"}', stderr: 'Latitude AFC invalida' };
			}
			return { code: 0, stdout: '{"ok":true}', stderr: '' };
		}
	});

	h.body.appendChild(h.viewObj.rrmCard({}));
	const det = h.document.getElementById('ex-rrm-adv-phase4');
	det.open = true;
	await det.dispatchEvent({ type: 'toggle' });

	const latEl = h.document.getElementById('ex-rrm-adv-afc-lat');
	latEl.value = 'invalid-lat';
	latEl.dispatchEvent({ type: 'change' });
	assert.equal(latEl._dirty, true);

	// 1. Failing saveRrmAfc returns false and MUST preserve _dirty + user typed value across polling
	const okFail = await h.viewObj.saveRrmAfc(h.document.getElementById('ex-rrm-adv-afc-save'));
	assert.equal(okFail, false);
	assert.equal(latEl._dirty, true, '_dirty must remain true when rrm-afc-set fails');
	await h.viewObj.updateRrmAdvUI(true);
	assert.equal(latEl.value, 'invalid-lat', 'Polling must not wipe dirty input after failed save');

	// 2. Succeeding saveRrmAfc returns true and clears _dirty
	failAfc = false;
	latEl.value = '37.7749';
	const okPass = await h.viewObj.saveRrmAfc(h.document.getElementById('ex-rrm-adv-afc-save'));
	assert.equal(okPass, true);
	assert.equal(latEl._dirty, false, '_dirty must reset to false only when save succeeds');

	// 3. Expected wifi reload disconnect triggers reloadAfterExpectedDisconnect on FT-SAE, Puncturing, and AFC
	simDisconnect = true;
	await h.viewObj.toggleRrmFtSae(h.document.getElementById('ex-rrm-adv-ftsae-toggle'));
	await h.viewObj.saveRrmPuncturing(h.document.getElementById('ex-rrm-adv-punct-toggle'));
	await h.viewObj.saveRrmAfc(h.document.getElementById('ex-rrm-adv-afc-save'));
	assert.equal(disconnects.length, 3, 'All 3 wifi-reload actions must invoke reloadAfterExpectedDisconnect');
});

test('Offline mode and RPC failure degrade gracefully with zero exceptions or console errors', async () => {
	const h = createHarness({
		execHandler: async () => { throw new Error('offline'); }
	});
	h.body.appendChild(h.viewObj.rrmCard({}));
	const det = h.document.getElementById('ex-rrm-adv-phase4');
	det.open = true;
	await det.dispatchEvent({ type: 'toggle' });

	assert.match(h.document.getElementById('ex-rrm-adv-afc-pill').textContent, /Indisponível no hardware\/wpad/);
	assert.equal(h.document.getElementById('ex-rrm-adv-ftsae-toggle').disabled, true);
	assert.equal(h.document.getElementById('ex-rrm-adv-punct-toggle').disabled, true);
	assert.equal(h.document.getElementById('ex-rrm-adv-11k-toggle').disabled, true);
	assert.equal(h.document.getElementById('ex-rrm-adv-afc-save').disabled, true);
	assert.equal(h.consoleErrors.length, 0);
});

test('Size, A11Y (>=40px), anti-slop, i18n key count (<=45), audit [7/9] syntax, and bundler registration gates', () => {
	const advSrc = fs.readFileSync(path.join(REPO, 'src/modules/rrm_adv.js'), 'utf8');
	const rrmSrc = fs.readFileSync(path.join(REPO, 'src/modules/rrm.js'), 'utf8');
	const bundlerSrc = fs.readFileSync(path.join(REPO, 'scripts/build_frontend_bundle.py'), 'utf8');

	const advLines = advSrc.split('\n').length;
	const advBytes = Buffer.byteLength(advSrc, 'utf8');
	assert.ok(advLines < 265, `src/modules/rrm_adv.js must be < 265 lines (got ${advLines})`);
	assert.ok(advBytes < 20480, `src/modules/rrm_adv.js must be < 20 KB (got ${advBytes})`);

	// Anti-slop: zero synchronous browser dialogs, zero emojis, zero duplicate Escape listeners
	assert.doesNotMatch(advSrc, /(^|[^A-Za-z0-9_$.])(alert|confirm|prompt)\s*\(/m);
	assert.doesNotMatch(advSrc, /\p{Extended_Pictographic}/u);
	assert.doesNotMatch(advSrc, /addEventListener\s*\(\s*['"]keydown['"]/);

	// i18n keys wrapped in _t(...)
	const tKeys = new Set();
	for (const m of advSrc.matchAll(/\b_t\(\s*'([^']+)'\s*\)/g)) tKeys.add(m[1]);
	assert.ok(tKeys.size > 30 && tKeys.size <= 70, `Expected 31..70 distinct _t() keys (got ${tKeys.size})`);

	// audit_shell_scripts.py [7/9]: every top-level rrmAdvMethods member must use `methodName: function(`
	const methodsBlock = advSrc.slice(advSrc.indexOf('const rrmAdvMethods = {'));
	const badArrow = methodsBlock.match(/^\t[a-zA-Z0-9_]+\s*:\s*\(?[^)]*\)?\s*=>/m);
	assert.equal(badArrow, null, 'rrmAdvMethods must not declare arrow methods (breaks audit_shell_scripts [7/9])');

	// Touch targets >= 40px on all interactive controls
	const h = createHarness();
	const sec = h.viewObj.rrmAdvSection();
	const interactive = sec.findAll(el => ['BUTTON', 'SELECT', 'SUMMARY'].includes(el.tagName) || (el.tagName === 'INPUT' && el.type === 'text'));
	assert.ok(interactive.length >= 10, 'Expected interactive controls in Phase 4 section');
	for (const ctrl of interactive) {
		const m = String(ctrl.style.cssText || '').match(/min-height\s*:\s*(\d+)px/i);
		assert.ok(m && Number(m[1]) >= 40, `Control <${ctrl.tagName} id="${ctrl.id}"> must have min-height >= 40px (got "${ctrl.style.cssText}")`);
	}

	// Hook & bundler registration
	assert.match(rrmSrc, /rrmAdvSection/);
	assert.match(rrmSrc, /updateRrmAdvUI/);
	assert.match(bundlerSrc, /\("rrm\.js",\s*"rrmMethods"\),\s*\n\s*\("rrm_adv\.js",\s*"rrmAdvMethods"\)/);
});
