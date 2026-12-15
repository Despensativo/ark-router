/**
 * Smart RRM & Multi-AP LuCI UI Module Test Suite (`src/modules/rrm.js`)
 * Verifies card rendering, selectors, collapsed advanced accordion, simulation modal badges,
 * offline mock-safety, A11Y/anti-slop invariants, bundler wiring, and rpcd ACL paths.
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
	constructor(el) {
		this._el = el;
		this._set = new Set();
	}
	_sync(str) {
		this._set = new Set(String(str || '').split(/\s+/).filter(Boolean));
	}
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
	getAttribute(k) {
		if (k === 'id') return this.id || null;
		if (k === 'class') return this._className || null;
		return Object.prototype.hasOwnProperty.call(this.attrs, k) ? this.attrs[k] : null;
	}
	setAttribute(k, v) {
		if (k === 'id') this.id = String(v);
		else if (k === 'class') this.className = String(v);
		else this.attrs[k] = String(v);
	}
	appendChild(child) {
		if (child === null || child === undefined || child === '' || child === false) return child;
		if (typeof child === 'object' && child.nodeType) child.parentNode = this;
		this.children.push(child);
		return child;
	}
	insertBefore(node, ref) {
		const idx = this.children.indexOf(ref);
		if (node && typeof node === 'object') node.parentNode = this;
		if (idx >= 0) this.children.splice(idx, 0, node);
		else this.children.push(node);
		return node;
	}
	get nextSibling() {
		if (!this.parentNode) return null;
		const i = this.parentNode.children.indexOf(this);
		return i >= 0 ? (this.parentNode.children[i + 1] || null) : null;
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
	walk(cb) {
		cb(this);
		for (const c of this.children) {
			if (c && typeof c.walk === 'function') c.walk(cb);
		}
	}
	findAll(pred) {
		const out = [];
		this.walk(el => { if (pred(el)) out.push(el); });
		return out;
	}
	findOne(pred) {
		return this.findAll(pred)[0] || null;
	}
	querySelector(sel) {
		if (sel.startsWith('#')) return this.findOne(el => el.id === sel.slice(1));
		if (sel.startsWith('.')) return this.findOne(el => el.classList.contains(sel.slice(1)));
		return this.findOne(el => el.tagName === sel.toUpperCase());
	}
}

function createRrmHarness({ execHandler, readHandler } = {}) {
	const E = (tag, attrs, children) => new MockEl(tag, attrs, children);
	const body = new MockEl('body');
	const modals = [];
	const notifications = [];
	const consoleErrors = [];
	let hideModalCalls = 0;

	const document = {
		body,
		getElementById: id => {
			const inBody = body.findOne(el => el.id === id);
			if (inBody) return inBody;
			for (let i = modals.length - 1; i >= 0; i--) {
				const found = modals[i].root.findOne(el => el.id === id);
				if (found) return found;
			}
			return null;
		},
		querySelector: sel => body.querySelector(sel)
	};

	const ui = {
		showModal(title, content) {
			const root = new MockEl('div', { class: 'modal' }, Array.isArray(content) ? content : [content]);
			modals.push({ title, root, content });
			return root;
		},
		hideModal() { hideModalCalls++; },
		addNotification(_title, msg, type) {
			notifications.push({ text: typeof msg === 'string' ? msg : (msg && msg.textContent) || '', type: type || 'info' });
		}
	};

	const execCalls = [];
	const readCalls = [];
	const fsApi = {
		exec: async (cmd, args) => {
			execCalls.push({ cmd, args });
			if (execHandler) return execHandler(cmd, args);
			return { code: 0, stdout: '{}', stderr: '' };
		},
		read: async p => {
			readCalls.push(p);
			if (readHandler) return readHandler(p);
			return '';
		}
	};

	const ctx = vm.createContext({
		E, ui, fs: fsApi, document,
		window: {},
		L: { bind: (fn, self, ...a) => fn.bind(self, ...a) },
		console: {
			log() {},
			warn() {},
			error(...a) { consoleErrors.push(a.join(' ')); }
		},
		_t: s => s,
		setPill: (id, state, label) => {
			const el = document.getElementById(id);
			if (el) { el.className = 'ex-pill ' + state; el.textContent = label; }
		},
		closeModal: () => { ui.hideModal(); },
		reloadAfterExpectedDisconnect: () => false,
		setupCardAccordion: opts => {
			const btn = E('button', { type: 'button', class: 'ex-mini-button ex-accordion-toggle-btn', style: 'min-height:40px;' }, ['Expandir']);
			return { expandBtn: btn, isExpanded: () => !!opts.isActive };
		},
		checkControlResult: (res, fallback) => {
			if (!res || res.code) throw new Error((res && (res.stderr || res.stdout)) || fallback || 'erro');
			return res;
		},
		Promise, Object, Array, String, Number, Boolean, Math, Date, RegExp, JSON, Error, isFinite
	});

	const code = fs.readFileSync(path.join(REPO, 'src/modules/rrm.js'), 'utf8');
	vm.runInContext(code + '\nthis.rrmMethods = rrmMethods;', ctx, { filename: 'src/modules/rrm.js' });
	const viewObj = Object.assign({ currentData: {} }, ctx.rrmMethods);
	return { viewObj, body, document, modals, notifications, consoleErrors, execCalls, readCalls, getHideModalCalls: () => hideModalCalls };
}

test('RRM card renders selectors, live band pills with CHD/proximity badges, and collapsed advanced accordion', async () => {
	let mockRole = 'secondary';
	let mockHasTok = false;
	const h = createRrmHarness({
		execHandler: async (_cmd, args) => {
			if (args[0] === 'rrm-status') {
				return {
					code: 0,
					stderr: '',
					stdout: JSON.stringify({
						ok: true,
						channel_mode: 'multi_ap',
						tpc_mode: 'auto_tpc',
						roaming_profile: 'dense',
						quiet_hour: '03:00',
						allow_dfs_160: true,
						policy_6g_2ap: 'symmetric',
						role: mockRole,
						has_cluster_token: mockHasTok,
						peers: [{ node_id: 'aa:bb:cc:dd:ee:01', hostname: 'ARK-Master', ip: '192.168.73.1', online: true, rssi_dbm: -45, pathloss_db: 44 }],
						local_radios: [
							{ band: '2g', channel: 1, txpower: 17, eirp: 20, chd_veto: true, chd_reason: 'CAMERA-PORTA-GARAGEM -67 dBm (9.7% tx_failed)' },
							{ band: '5g', channel: 149, txpower: 20, eirp: 23, chd_veto: false },
							{ band: '6g', channel: 37, txpower: 21, eirp: 24, chd_veto: false }
						],
						state: { plan_epoch: 42 }
					})
				};
			}
			if (args[0] === 'cluster-reconnect' && args.length === 1) {
				return {
					code: 0,
					stderr: '',
					stdout: JSON.stringify({ ok: true, role: 'master', token: 'Zx9Yw8Vu7Ts6', expires_in: 180, has_cluster_token: true })
				};
			}
			return { code: 0, stdout: '{"ok":true}', stderr: '' };
		}
	});

	const card = h.viewObj.rrmCard({});
	h.body.appendChild(card);
	await h.viewObj.updateRrmUI({}, true);

	assert.equal(card.id, 'ex-wifi-rrm-section');
	assert.match(card.textContent, /Smart RRM & Multi-AP/);

	// Verify all 3 main selectors and their option values
	const chSel = h.document.getElementById('ex-rrm-channel-mode');
	const tpcSel = h.document.getElementById('ex-rrm-tpc-mode');
	const roamSel = h.document.getElementById('ex-rrm-roaming-profile');
	assert.deepEqual(chSel.children.map(o => o.value), ['manual', 'local_auto', 'multi_ap']);
	assert.deepEqual(tpcSel.children.map(o => o.value), ['manual', 'balanced', 'auto_tpc']);
	assert.deepEqual(roamSel.children.map(o => o.value), ['conservative', 'residential', 'dense']);
	assert.equal(chSel.value, 'multi_ap');
	assert.equal(tpcSel.value, 'auto_tpc');
	assert.equal(roamSel.value, 'dense');

	// Live band pills + CHD veto + proximity badge
	const pillsBox = h.document.getElementById('ex-rrm-band-pills');
	assert.match(pillsBox.textContent, /2,4 GHz/);
	assert.match(pillsBox.textContent, /5 GHz/);
	assert.match(pillsBox.textContent, /6 GHz/);
	assert.match(pillsBox.textContent, /17 dBm \/ 20 dBm EIRP/);
	assert.match(pillsBox.textContent, /Proteção CHD/);
	assert.match(pillsBox.textContent, /Proximidade alta/);

	// Advanced accordion collapsed by default
	const adv = h.document.getElementById('ex-rrm-advanced-details');
	assert.equal(adv.open, false, 'Opções Avançadas accordion must start collapsed');
	assert.match(adv.textContent, /< 2 Mbps|abaixo de 2 Mbps/);
	assert.match(adv.textContent, /36 \/ 100/);
	assert.match(adv.textContent, /Assimétrica 320\+160/);
	assert.match(adv.textContent, /Simétrica 160\+160/);

	// Reconnect cluster row + inputs visible when secondary && !has_cluster_token
	const recRow = h.document.getElementById('ex-rrm-reconnect-row');
	const recInputs = h.document.getElementById('ex-rrm-reconnect-inputs');
	const tokInp = h.document.getElementById('ex-rrm-pair-token');
	const mipInp = h.document.getElementById('ex-rrm-master-ip');
	assert.equal(recRow.style.display, 'flex');
	assert.equal(recInputs.style.display, 'flex');

	// Save config invokes exact 6-arg RPC contract
	const saveBtn = h.document.getElementById('ex-rrm-save-btn');
	await saveBtn.dispatchEvent({ type: 'click' });
	const cfgCall = h.execCalls.find(c => c.args[0] === 'rrm-config-set');
	assert.ok(cfgCall, 'rrm-config-set must be called');
	assert.deepEqual(Array.from(cfgCall.args), ['rrm-config-set', 'multi_ap', 'auto_tpc', 'dense', '03:00', '1', 'symmetric']);

	// Secondary empty pair_token blocks RPC with friendly warning; filled inputs send ['cluster-reconnect', tok, mip]
	const recBtn = h.document.getElementById('ex-rrm-reconnect-btn');
	await recBtn.dispatchEvent({ type: 'click' });
	assert.equal(h.execCalls.filter(c => c.args[0] === 'cluster-reconnect').length, 0, 'Empty pair_token on secondary must not invoke RPC');
	assert.ok(h.notifications.some(n => n.type === 'warning' && /180s/.test(n.text)));

	tokInp.value = 'Ab3Cd9Ef7Gh2';
	mipInp.value = '192.168.73.1';
	await recBtn.dispatchEvent({ type: 'click' });
	const secRecCall = h.execCalls.find(c => c.args[0] === 'cluster-reconnect');
	assert.ok(secRecCall, 'cluster-reconnect must be called once pair_token is provided');
	assert.deepEqual(Array.from(secRecCall.args), ['cluster-reconnect', 'Ab3Cd9Ef7Gh2', '192.168.73.1']);

	// Master mode: hides secondary inputs, parses generated 12-char token, and shows it in badge + notification
	mockRole = 'master';
	mockHasTok = true;
	await h.viewObj.updateRrmUI({}, true);
	assert.equal(recInputs.style.display, 'none');
	await recBtn.dispatchEvent({ type: 'click' });
	const codeBadge = h.document.getElementById('ex-rrm-pair-code');
	assert.equal(codeBadge.style.display, 'inline-flex');
	assert.match(codeBadge.textContent, /Zx9Yw8Vu7Ts6/);
	assert.ok(h.notifications.some(n => /Zx9Yw8Vu7Ts6/.test(n.text)));
	assert.equal(h.consoleErrors.length, 0);
});

test('Simulation modal renders fleet topology, responsive Before->After table with CSA/reload/CHD badges, and apply/schedule actions', async () => {
	const h = createRrmHarness({
		execHandler: async (_cmd, args) => {
			if (args[0] === 'rrm-simulate') {
				return {
					code: 0,
					stderr: '',
					stdout: JSON.stringify({
						ok: true,
						plan_epoch: 1765300000,
						nodes: [
							{ node_id: 'master-1', hostname: 'ARK-W6x', role: 'master', online: true, backhaul_type: 'wired' },
							{ node_id: 'sat-1', hostname: 'Cudy-WR3000', role: 'secondary', online: true, backhaul_type: 'wired', rssi_dbm: -58, pathloss_db: 74 },
							{ node_id: 'sat-2', hostname: 'Mesh-Garagem', role: 'secondary', online: false, backhaul_type: 'mesh_80211s', rssi_dbm: -66, pathloss_db: 82 }
						],
						links: [
							{ from: 'master-1', to: 'sat-1', band: '5g', rssi_dbm: -58, pathloss_db: 74, backhaul_type: 'wired' },
							{ from: 'master-1', to: 'sat-2', band: '5g', rssi_dbm: -66, pathloss_db: 82, backhaul_type: 'mesh_80211s' }
						],
						changes: [
							{ node_id: 'sat-1', hostname: 'Cudy-WR3000', band: '5g', cur_channel: 36, new_channel: 149, cur_width: 80, new_width: 80, cur_txpower: 23, new_txpower: 20, gain_db: 14.5, gain_pct: 22, method: 'csa', chd_veto: false, chd_reason: '' },
							{ node_id: 'master-1', hostname: 'ARK-W6x', band: '6g', cur_channel: 37, new_channel: 69, cur_width: 320, new_width: 160, cur_txpower: 23, new_txpower: 21, gain_db: 11, gain_pct: 15, method: 'reload', chd_veto: false, chd_reason: '' },
							{ node_id: 'master-1', hostname: 'ARK-W6x', band: '2g', cur_channel: 6, new_channel: 6, cur_width: 20, new_width: 20, cur_txpower: 20, new_txpower: 20, gain_db: 0, gain_pct: 0, method: 'none', chd_veto: true, chd_reason: 'CAMERA-PORTA-GARAGEM isolada' }
						]
					})
				};
			}
			if (args[0] === 'cluster-reconnect' && args.length === 1) {
				return {
					code: 0,
					stderr: '',
					stdout: JSON.stringify({ ok: true, role: 'master', token: 'Zx9Yw8Vu7Ts6', expires_in: 180, has_cluster_token: true })
				};
			}
			return { code: 0, stdout: '{"ok":true}', stderr: '' };
		}
	});

	const card = h.viewObj.rrmCard({});
	h.body.appendChild(card);

	await h.viewObj.openRrmSimulateModal();
	assert.equal(h.modals.length, 1);
	assert.equal(h.modals[0].title, 'Simular Otimização / Mapa de RF');

	const modalText = h.modals[0].root.textContent;
	// Section 1: Topology
	assert.match(modalText, /ARK-W6x/);
	assert.match(modalText, /Cudy-WR3000/);
	assert.match(modalText, /Online/);
	assert.match(modalText, /Offline/);
	assert.match(modalText, /Cabeado/);
	assert.match(modalText, /Mesh 802\.11s/);
	assert.match(modalText, /-58 dBm/);
	assert.match(modalText, /74 dB/);

	// Section 2: Before -> After table + badges
	assert.match(modalText, /36 \(80 MHz\) → 149 \(80 MHz\)/);
	assert.match(modalText, /-14\.5 dB \/ \+22%/);
	assert.match(modalText, /Sem queda \(CSA\)/);
	assert.match(modalText, /Reinício breve \(~15s\)/);
	assert.match(modalText, /Proteção CHD/);

	const tableWrap = h.modals[0].root.querySelector('.ark-table-responsive');
	assert.ok(tableWrap, 'Simulation table must sit inside .ark-table-responsive scroll container');
	assert.match(tableWrap.style.cssText, /overflow-x\s*:\s*auto/);

	// Footer actions
	const applyNowBtn = h.document.getElementById('ex-rrm-apply-now-btn');
	const scheduleBtn = h.document.getElementById('ex-rrm-apply-schedule-btn');
	const closeBtn = h.document.getElementById('ex-rrm-modal-close-btn');
	assert.equal(applyNowBtn.disabled, false);
	assert.equal(scheduleBtn.disabled, false);
	assert.match(scheduleBtn.textContent, /Agendar para 03:00/);

	await applyNowBtn.dispatchEvent({ type: 'click' });
	assert.ok(h.execCalls.some(c => c.args[0] === 'rrm-apply' && c.args[1] === 'now'));

	await scheduleBtn.dispatchEvent({ type: 'click' });
	assert.ok(h.execCalls.some(c => c.args[0] === 'rrm-apply' && c.args[1] === 'schedule'));

	closeBtn.dispatchEvent({ type: 'click' });
	assert.ok(h.getHideModalCalls() >= 1);
	assert.equal(h.consoleErrors.length, 0);
});

test('Offline mode and direct /tmp JSON reads work gracefully without exceptions or console errors', async () => {
	// 1. Offline / empty RPC & rejected fs.read
	const offline = createRrmHarness({
		execHandler: async () => ({ code: 0, stdout: '{}', stderr: '' }),
		readHandler: async () => { throw new Error('ENOENT'); }
	});
	const offlineData = {
		wireless: {
			values: {
				radio0: { '.type': 'wifi-device', band: '2g', channel: '6', txpower: '17' },
				radio1: { '.type': 'wifi-device', band: '5g', channel: '36', txpower: '20' }
			}
		}
	};
	const card = offline.viewObj.rrmCard(offlineData);
	offline.body.appendChild(card);
	await offline.viewObj.updateRrmUI(offlineData, true);
	await offline.viewObj.openRrmSimulateModal();

	assert.ok(offline.readCalls.includes('/tmp/ark-cluster-peers.json'));
	assert.ok(offline.readCalls.includes('/tmp/ark-rrm-state.json'));
	assert.match(offline.modals[0].root.textContent, /Simulação indisponível/);
	assert.equal(offline.document.getElementById('ex-rrm-apply-now-btn').disabled, true);
	assert.equal(offline.consoleErrors.length, 0);

	// 2. Direct /tmp JSON files populate peers & state when rrm-status omits them
	const fromFiles = createRrmHarness({
		execHandler: async () => ({ code: 0, stdout: '{"ok":true,"role":"master","channel_mode":"multi_ap"}', stderr: '' }),
		readHandler: async p => {
			if (p === '/tmp/ark-cluster-peers.json') return JSON.stringify([{ node_id: 'sat-a', hostname: 'Sat-A', online: true }]);
			if (p === '/tmp/ark-rrm-state.json') return JSON.stringify({ plan_epoch: 99 });
			return '';
		}
	});
	fromFiles.body.appendChild(fromFiles.viewObj.rrmCard(offlineData));
	const merged = await fromFiles.viewObj.updateRrmUI(offlineData, true);
	assert.equal(merged.peers.length, 1);
	assert.equal(merged.state.plan_epoch, 99);
	assert.match(fromFiles.document.getElementById('ex-rrm-summary').textContent, /Peers online: 1/);
});

test('Anti-slop, A11Y (>=40px touch targets), file size limits, bundler registration, and rpcd ACL gates', () => {
	const rrmSrc = fs.readFileSync(path.join(REPO, 'src/modules/rrm.js'), 'utf8');
	const wifiSrc = fs.readFileSync(path.join(REPO, 'src/modules/wifi.js'), 'utf8');
	const renderSrc = fs.readFileSync(path.join(REPO, 'src/modules/render.js'), 'utf8');
	const bundlerSrc = fs.readFileSync(path.join(REPO, 'scripts/build_frontend_bundle.py'), 'utf8');
	const aclJson = JSON.parse(fs.readFileSync(path.join(REPO, 'root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json'), 'utf8'));

	const cssSrc = fs.readFileSync(path.join(REPO, 'root/www/luci-static/resources/view/equipe-dashboard/overview.css'), 'utf8');

	// Size & line-count hard gates
	const rrmLines = rrmSrc.split('\n').length;
	const wifiLines = wifiSrc.split('\n').length;
	const renderLines = renderSrc.split('\n').length;
	assert.ok(rrmLines < 550, `src/modules/rrm.js must be < 550 lines (got ${rrmLines})`);
	assert.ok(Buffer.byteLength(rrmSrc, 'utf8') < 25600, `src/modules/rrm.js must be < 25 KB (got ${Buffer.byteLength(rrmSrc, 'utf8')})`);
	assert.ok(wifiLines < 3960, `src/modules/wifi.js must stay < 3960 lines (got ${wifiLines})`);
	assert.ok(renderLines < 4000, `src/modules/render.js must stay < 4000 lines (got ${renderLines})`);

	// Disabled visual distinction in overview.css & h3 icon gap wrapper
	assert.match(cssSrc, /\.ex-rrm-card\s+\.cbi-button:disabled[\s\S]*?opacity:\s*0\.42\s*!important/);
	assert.match(cssSrc, /\.ex-rrm-card\s+label:has\(input:disabled\)/);
	assert.match(cssSrc, /\.ex-rrm-h3-title/);

	// Zero synchronous browser dialogs & zero emojis & zero duplicate global Escape listeners
	assert.doesNotMatch(rrmSrc, /(^|[^A-Za-z0-9_$.])(alert|confirm|prompt)\s*\(/m, 'Must never use alert/confirm/prompt');
	assert.doesNotMatch(rrmSrc, /\p{Extended_Pictographic}/u, 'Must never use emojis as icons in rrm.js');
	assert.doesNotMatch(rrmSrc, /addEventListener\s*\(\s*['"]keydown['"]/, 'Must not duplicate global Escape keydown listeners');

	// Verify touch targets >= 40px on all interactive controls in rendered card & modal
	const h = createRrmHarness();
	const card = h.viewObj.rrmCard({});
	h.body.appendChild(card);
	h.viewObj.openRrmSimulateModal();
	const h3Wrap = card.querySelector('.ex-rrm-h3-title');
	assert.ok(h3Wrap && /inline-flex/.test(h3Wrap.style.cssText) && /gap:8px/.test(h3Wrap.style.cssText), 'h3 title must wrap icon+text in inline-flex span with gap:8px');
	const interactive = [
		...card.findAll(el => ['BUTTON', 'SELECT', 'SUMMARY'].includes(el.tagName) || (el.tagName === 'INPUT' && el.type === 'text')),
		...h.modals[0].root.findAll(el => ['BUTTON', 'SELECT'].includes(el.tagName))
	];
	assert.ok(interactive.length >= 9, 'Expected interactive RRM controls');
	for (const ctrl of interactive) {
		const m = String(ctrl.style.cssText || '').match(/min-height\s*:\s*(\d+)px/i);
		assert.ok(m && Number(m[1]) >= 40, `Interactive control <${ctrl.tagName} id="${ctrl.id}"> must declare min-height >= 40px (got "${ctrl.style.cssText}")`);
	}

	// Hooks, bundler registration & ACL JSON verification
	assert.match(wifiSrc, /this\.updateRrmUI\(/, 'wifi.js must call updateRrmUI hook');
	assert.match(renderSrc, /this\.rrmCard\(/, 'render.js must mount rrmCard');
	assert.match(bundlerSrc, /\("rrm\.js",\s*"rrmMethods"\)/, 'build_frontend_bundle.py must register rrm.js');

	const readFiles = aclJson['luci-app-equipe-dashboard'].read.file;
	assert.deepEqual(readFiles['/tmp/ark-cluster-peers.json'], ['read']);
	assert.deepEqual(readFiles['/tmp/ark-rrm-state.json'], ['read']);
});
