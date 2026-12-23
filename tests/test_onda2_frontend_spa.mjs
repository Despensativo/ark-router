/**
 * Onda 2 Frontend SPA + Theme LuCI Regression Suite (19 P0s)
 * Executes real theme/SPA modules inside Node VM with DOM & RPC harnesses.
 */
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(__dirname, '..');

let passed = 0;
let failed = 0;

async function test(name, fn) {
	try {
		await fn();
		console.log(`ok - ${name}`);
		passed++;
	} catch (err) {
		console.error(`FAIL - ${name}\n  ${err && err.stack ? err.stack : err}`);
		failed++;
	}
}

/* ---------------- Lightweight Interactive DOM Harness ---------------- */
class MockClassList {
	constructor(el) {
		this._el = el;
		this._set = new Set();
	}
	_syncFromString(str) {
		this._set = new Set(String(str || '').split(/\s+/).filter(Boolean));
	}
	add(...cls) { cls.forEach(c => c && this._set.add(c)); this._el._className = [...this._set].join(' '); }
	remove(...cls) { cls.forEach(c => this._set.delete(c)); this._el._className = [...this._set].join(' '); }
	toggle(c, force) {
		const on = force !== undefined ? !!force : !this._set.has(c);
		if (on) this._set.add(c); else this._set.delete(c);
		this._el._className = [...this._set].join(' ');
		return on;
	}
	contains(c) { return this._set.has(c); }
}

class MockEl {
	constructor(tag = 'div', attrs = {}, children = []) {
		this.tagName = String(tag).toUpperCase();
		this.nodeType = 1;
		this.attrs = {};
		this.dataset = {};
		this.style = { setProperty() {}, removeProperty() {} };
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
		this._validity = '';

		if (attrs && typeof attrs === 'object') {
			for (const [k, v] of Object.entries(attrs)) {
				if (v === null || v === undefined) continue;
				if (k === 'class') { this.className = String(v); }
				else if (k === 'id') { this.id = String(v); }
				else if (k === 'type') { this.type = String(v); }
				else if (k === 'value') { this.value = String(v); }
				else if (k === 'checked') { this.checked = v !== false && v !== null; }
				else if (k === 'disabled') { this.disabled = v !== false && v !== null; }
				else if (k === 'open') { this.open = true; }
				else if (k === 'style') { this.style.cssText = String(v); }
				else if (typeof v === 'function') { this.addEventListener(k, v); }
				else { this.attrs[k] = String(v); }
			}
		}
		const list = Array.isArray(children) ? children : (children !== undefined && children !== null ? [children] : []);
		for (const c of list) this.appendChild(c);
	}
	get className() { return this._className; }
	set className(v) { this._className = String(v || ''); this.classList._syncFromString(this._className); }
	get textContent() {
		if (this._text) return this._text;
		return this.children.map(c => (typeof c === 'string' ? c : (c && c.textContent) || '')).join('');
	}
	set textContent(v) { this._text = String(v ?? ''); this.children = []; }
	get innerHTML() { return this._innerHTML; }
	set innerHTML(v) { this._innerHTML = String(v ?? ''); }
	setCustomValidity(msg) { this._validity = String(msg || ''); }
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
	replaceChildren(...nodes) {
		this.children = [];
		this._text = '';
		for (const n of nodes) this.appendChild(n);
	}
	remove() {
		if (!this.parentNode) return;
		const i = this.parentNode.children.indexOf(this);
		if (i >= 0) this.parentNode.children.splice(i, 1);
		this.parentNode = null;
	}
	focus() {}
	select() {}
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
			try {
				lastRet = fn.call(this, ev);
			} finally {
				// Simulate DOM spec: Event.currentTarget resets to null once synchronous dispatch finishes
				ev.currentTarget = null;
			}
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
	findOne(pred) { return this.findAll(pred)[0] || null; }
	matches(sel) {
		return sel.split(',').some(part => {
			const s = part.trim();
			if (!s) return false;
			if (s.startsWith('#')) return this.id === s.slice(1);
			if (s.startsWith('.')) return this.classList.contains(s.slice(1));
			if (s.startsWith('[')) {
				const m = s.match(/^\[([^=\]]+)(?:=["']?([^"'\]]+)["']?)?\]$/);
				if (!m) return false;
				const v = this.getAttribute(m[1]);
				return m[2] !== undefined ? v === m[2] : v !== null;
			}
			const parts = s.split('.');
			if (parts[0] && this.tagName !== parts[0].toUpperCase()) return false;
			for (let i = 1; i < parts.length; i++) {
				if (!this.classList.contains(parts[i])) return false;
			}
			return true;
		});
	}
	querySelector(sel) {
		for (const c of this.children) {
			if (c && typeof c.walk === 'function') {
				const hit = c.findOne(el => el.matches(sel));
				if (hit) return hit;
			}
		}
		return null;
	}
	querySelectorAll(sel) {
		const out = [];
		for (const c of this.children) {
			if (c && typeof c.walk === 'function') {
				c.walk(el => { if (el.matches(sel)) out.push(el); });
			}
		}
		return out;
	}
}

function makeE() {
	return function E(tag, attrs, children) {
		if (Array.isArray(attrs) || typeof attrs === 'string' || typeof attrs === 'number') {
			return new MockEl(tag, {}, attrs);
		}
		return new MockEl(tag, attrs || {}, children);
	};
}

function makeModuleSandbox(files, extra = {}) {
	const E = makeE();
	const notifications = [];
	const modals = [];
	let hideModalCalls = 0;
	const timers = [];
	const storageMap = new Map();
	const localStorage = {
		getItem: k => (storageMap.has(k) ? storageMap.get(k) : null),
		setItem: (k, v) => storageMap.set(k, String(v)),
		removeItem: k => storageMap.delete(k)
	};
	const elementsById = new Map();
	const document = {
		hidden: false,
		body: new MockEl('body'),
		createElement: tag => new MockEl(tag),
		createTextNode: txt => String(txt),
		getElementById: id => elementsById.get(id) || document.body.findOne(el => el.id === id),
		addEventListener() {},
		querySelector: sel => document.body.querySelector(sel),
		querySelectorAll: sel => document.body.querySelectorAll(sel)
	};
	const windowObj = {
		innerWidth: 1280,
		localStorage,
		location: { reload() {} },
		setTimeout: (fn, ms) => { timers.push({ fn, ms }); return timers.length; },
		clearTimeout() {},
		setInterval: () => 1,
		clearInterval() {},
		addEventListener() {},
		matchMedia: () => ({ matches: false }),
		_arkCapabilities: { features: {} }
	};
	const ui = {
		addNotification(_title, body, type) {
			notifications.push({ text: typeof body === 'string' ? body : (body && body.textContent) || '', type: type || 'info', body });
		},
		showModal(title, body) {
			const root = new MockEl('div', { class: 'modal' }, Array.isArray(body) ? body : [body]);
			modals.push({ title, root, body });
			return root;
		},
		hideModal() { hideModalCalls++; }
	};
	const L = {
		bind: (fn, self, ...args) => fn.bind(self, ...args)
	};
	const fsApi = {
		exec: async () => ({ code: 0, stdout: '{}', stderr: '' }),
		exec_direct: async () => ({ code: 0, stdout: '{}', stderr: '' })
	};

	const ctx = vm.createContext({
		E, ui, L, fs: fsApi, document, window: windowObj, localStorage,
		console: { log() {}, warn() {}, error() {} },
		Promise, Object, Array, String, Number, Boolean, Math, Date, RegExp, JSON, Error, Set, Map,
		Node: MockEl,
		Event: class MockEvent { constructor(type) { this.type = type; this.preventDefault = () => {}; this.stopPropagation = () => {}; } },
		_t: s => s,
		arkEscapeHtml: s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])),
		closeModal: () => { ui.hideModal(); },
		reloadSoon: () => {},
		reloadAfterExpectedDisconnect: () => false,
		values: cfg => (cfg && cfg.values) || {},
		isSatelliteOrAp: () => false,
		sqmWanProfiles: d => (d && d._profiles) || [{ section: 'wan', iface: 'wan', label: 'WAN', proto: 'dhcp', device: 'eth1' }],
		wanGateway: i => (i && i._gw) || '',
		portDomId: s => String(s || '').replace(/[^a-z0-9]/gi, '_'),
		setupCardAccordion: () => ({ expandBtn: E('button', {}, ['Expandir']), isExpanded: () => true, setExpanded: () => {} }),
		checkControlResult: (r, fallback) => {
			if (!r || r.code) throw new Error((r && (r.stderr || r.stdout)) || fallback || 'erro');
			return r;
		}
	});

	// Expose real WAN media/framing helpers from src/core/helpers.js when not loaded explicitly
	if (!files.includes('src/core/helpers.js')) {
		const helpersCode = fs.readFileSync(path.join(REPO, 'src/core/helpers.js'), 'utf8');
		const helperCtx = vm.createContext({ _t: s => s, E, values: cfg => (cfg && cfg.values) || {}, Object, Array, String, Number, Boolean, Math, RegExp, JSON });
		vm.runInContext(
			helpersCode + '\nthis._exports = { ARK_SUPPORTED_WAN_PROTO_RE, ARK_TUNNEL_WAN_PROTO_RE, ARK_WAN_MEDIA_OPTIONS, arkNormalizeWanMedia, arkWanMediaLabel, arkWanMediaSelectItems, arkWanProtoLabel, arkDetectWanTunnel, arkResolveWanShapeDev, arkWanRecommendedFraming, arkWanAutoSummaryText, arkCreateMeshPairButton };',
			helperCtx,
			{ filename: 'src/core/helpers.js' }
		);
		Object.assign(ctx, helperCtx._exports);
	}
	Object.assign(ctx, extra);

	for (const rel of files) {
		const code = fs.readFileSync(path.join(REPO, rel), 'utf8');
		const m = code.match(/\bconst\s+(\w+Methods)\s*=/);
		const suffix = m ? `\nthis.${m[1]} = ${m[1]};` : '';
		vm.runInContext(code + suffix, ctx, { filename: rel });
	}
	return {
		ctx, E, ui, fsApi, document, windowObj, localStorage, storageMap,
		notifications, modals, timers, elementsById,
		getHideModalCalls: () => hideModalCalls
	};
}

function clickEl(el) {
	return el.dispatchEvent({ type: 'click', preventDefault() {}, stopPropagation() {} });
}

function changeEl(el) {
	return el.dispatchEvent({ type: 'change', preventDefault() {}, stopPropagation() {} });
}

function inputEl(el) {
	return el.dispatchEvent({ type: 'input', preventDefault() {}, stopPropagation() {} });
}

async function flushMicrotasks(n = 8) {
	for (let i = 0; i < n; i++) await Promise.resolve();
}

/* =====================================================================
 * 1. L6A-P0-40: ark-theme.js recoverProcessList uses Promise.all(L.require(str)) & resets flag
 * ===================================================================== */
await test('L6A-P0-40: recoverProcessList calls L.require with strings via Promise.all and resets _recoveringProcesses', async () => {
	const themeCode = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/ark-theme.js'), 'utf8');
	const requiredNames = [];
	let updatedRows = null;

	const table = new MockEl('table', { class: 'table' });
	const view = new MockEl('div', { id: 'view' }, [table]);

	const makeThemeCtx = (failRequire) => {
		const doc = {
			readyState: 'complete',
			documentElement: new MockEl('html'),
			head: new MockEl('head'),
			body: new MockEl('body', {}, [view]),
			createElement: t => new MockEl(t),
			createTextNode: s => String(s),
			getElementById: () => null,
			querySelector: () => null,
			querySelectorAll: () => [],
			addEventListener() {}
		};
		const L = {
			require(name) {
				// Enforce real LuCI upstream contract: L.require only accepts string!
				if (typeof name !== 'string') {
					throw new TypeError('name.replace is not a function');
				}
				requiredNames.push(name);
				if (failRequire === 'sync') throw new Error('sync require failure');
				if (failRequire === 'async') return Promise.reject(new Error('async require failure'));
				if (name === 'rpc') {
					return Promise.resolve({
						declare: () => () => Promise.resolve([
							{ PID: 101, USER: 'root', COMMAND: '<img onerror=1>dnsmasq', '%CPU': '1%', '%MEM': '2%' }
						])
					});
				}
				if (name === 'ui') return Promise.resolve({ addNotification() {} });
				if (name === 'fs') return Promise.resolve({ exec: async () => ({ code: 0 }) });
				return Promise.resolve({});
			}
		};
		const win = {
			location: { pathname: '/cgi-bin/luci/admin/status/processes', search: '', href: '' },
			history: { replaceState() {} },
			addEventListener() {},
			setTimeout: () => 1,
			setInterval: () => 1,
			clearTimeout() {},
			clearInterval() {},
			cbi_update_table: (_tbl, rows) => { updatedRows = rows; },
			L
		};
		const ctx = vm.createContext({
			window: win, document: doc, location: win.location, history: win.history, L, E: makeE(),
			console: { log() {}, warn() {}, error() {} },
			Promise, Date, Array, Object, String, Number, RegExp, JSON, Error,
			setTimeout: win.setTimeout, clearTimeout: win.clearTimeout,
			setInterval: win.setInterval, clearInterval: win.clearInterval,
			MutationObserver: class { observe() {} disconnect() {} },
			URLSearchParams
		});
		vm.runInContext(themeCode, ctx, { filename: 'ark-theme.js' });
		ctx.window.ArkTheme.transformStatusProcesses = () => {};
		return ctx.window.ArkTheme;
	};

	const themeOk = makeThemeCtx(false);
	themeOk._lastProcessRecovery = 0;
	await themeOk.recoverProcessList(view);
	assert.deepEqual(requiredNames, ['rpc', 'ui', 'fs'], 'L.require must be called separately with string args');
	assert.equal(themeOk._recoveringProcesses, false, '_recoveringProcesses must reset to false on success');
	assert.ok(Array.isArray(updatedRows) && updatedRows.length === 1, 'table must be repopulated');

	// Async rejection still resets flag
	const themeAsyncFail = makeThemeCtx('async');
	themeAsyncFail._lastProcessRecovery = 0;
	await themeAsyncFail.recoverProcessList(view);
	assert.equal(themeAsyncFail._recoveringProcesses, false, '_recoveringProcesses must reset on async error');

	// Sync throw still resets flag
	const themeSyncFail = makeThemeCtx('sync');
	themeSyncFail._lastProcessRecovery = 0;
	themeSyncFail.recoverProcessList(view);
	assert.equal(themeSyncFail._recoveringProcesses, false, '_recoveringProcesses must reset on sync error');
});

/* =====================================================================
 * 2. L6A-P0-45: ark-theme.js transformSystemLeds validates hex & res.code === 0
 * ===================================================================== */
await test('L6A-P0-45: transformSystemLeds validates #ark-rgb-hex-manual and res.code === 0 in apply & preset', async () => {
	const themeCode = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/ark-theme.js'), 'utf8');

	// Build a minimal DOM tree supporting querySelector on container constructed in transformSystemLeds
	const E = makeE();
	const table = E('table', { class: 'table' });
	const view = E('div', { id: 'view' }, [table]);

	const colorNative = E('input', { id: 'ark-rgb-color-native', type: 'color', value: '#00ff00' });
	const hexManual = E('input', { id: 'ark-rgb-hex-manual', type: 'text', value: '#00FF00' });
	const previewDot = E('span', { id: 'ark-rgb-preview-dot' });
	const previewText = E('span', { id: 'ark-rgb-preview-text' });
	const effectSelect = E('select', { id: 'ark-rgb-effect-select', value: 'solid' });
	const speedSelect = E('select', { id: 'ark-rgb-speed-select', value: 'normal' });
	const speedGroup = E('div', { id: 'ark-rgb-speed-group' });
	const applyBtn = E('button', { id: 'ark-rgb-apply-btn' });
	const feedback = E('div', { id: 'ark-led-feedback' });
	const nightBtn = E('button', { class: 'ark-preset-tile', 'data-led-preset': 'night' });
	const rgbInd = E('span', { id: 'ind-rgb_status', class: 'ark-led-indicator' });

	const execCalls = [];
	let nextExecResult = { code: 0, stdout: '{}', stderr: '' };

	const doc = {
		readyState: 'complete',
		documentElement: new MockEl('html'),
		head: new MockEl('head'),
		body: new MockEl('body', {}, [view, feedback, rgbInd]),
		createElement(tag) {
			const el = new MockEl(tag);
			Object.defineProperty(el, 'innerHTML', {
				get() { return this._innerHTML; },
				set(v) {
					this._innerHTML = String(v);
					if (this.id === 'ark-led-control-center') {
						this.children = [colorNative, hexManual, previewDot, previewText, effectSelect, speedSelect, speedGroup, applyBtn, feedback, nightBtn];
					}
				}
			});
			return el;
		},
		createTextNode: s => String(s),
		getElementById(id) {
			const map = {
				'view': view,
				'ark-led-feedback': feedback,
				'ind-rgb_status': rgbInd,
				'ark-led-tiles': E('div', { id: 'ark-led-tiles' })
			};
			return map[id] || view.findOne(e => e.id === id) || null;
		},
		querySelector: sel => (sel === '#view' ? view : view.querySelector(sel)),
		querySelectorAll: () => [],
		addEventListener() {}
	};
	const L = {
		rpc: {
			declare: () => (cmd, params) => {
				execCalls.push({ cmd, params });
				return Promise.resolve(nextExecResult);
			}
		}
	};
	const win = {
		location: { pathname: '/cgi-bin/luci/admin/system/leds', search: '', href: '' },
		history: { replaceState() {} },
		addEventListener() {},
		setTimeout: () => 1,
		setInterval: () => 1,
		clearTimeout() {},
		clearInterval() {},
		L
	};
	const ctx = vm.createContext({
		window: win, document: doc, location: win.location, history: win.history, L, E,
		console: { log() {}, warn() {}, error() {} },
		Promise, Date, Array, Object, String, Number, RegExp, JSON, Error,
		setTimeout: win.setTimeout, clearTimeout: win.clearTimeout,
		setInterval: win.setInterval, clearInterval: win.clearInterval,
		MutationObserver: class { observe() {} disconnect() {} },
		URLSearchParams
	});
	vm.runInContext(themeCode, ctx, { filename: 'ark-theme.js' });
	execCalls.length = 0; // clear initial get-led-hardware-info

	// 1. Invalid hex must be blocked without RPC call
	hexManual.value = 'not-a-hex';
	clickEl(applyBtn);
	await flushMicrotasks();
	assert.equal(execCalls.length, 0, 'invalid hex must not call RPC');
	assert.match(feedback.textContent, /inválida/i);
	assert.equal(feedback.style.color, '#f87171');

	// 2. Valid hex without # normalized to #AABBCC; res.code !== 0 must report red error & not paint indicator
	hexManual.value = 'aabbcc';
	nextExecResult = { code: 1, stderr: 'sysfs write denied', stdout: '' };
	clickEl(applyBtn);
	await flushMicrotasks();
	assert.equal(execCalls.length, 1);
	assert.equal(execCalls[0].params[1], '#AABBCC');
	assert.match(feedback.textContent, /Erro ao aplicar:.*sysfs write denied/);
	assert.equal(feedback.style.color, '#f87171');
	assert.notEqual(rgbInd.style.background, '#AABBCC', 'indicator must not be painted on failure');

	// 3. applyPreset res.code !== 0 must report red error, never green success
	nextExecResult = { code: 2, stderr: 'preset unsupported', stdout: '' };
	clickEl(nightBtn);
	await flushMicrotasks();
	assert.match(feedback.textContent, /Erro ao aplicar:.*preset unsupported/);
	assert.equal(feedback.style.color, '#f87171');
	assert.doesNotMatch(feedback.textContent, /✅/);

	// 4. applyPreset res.code === 0 shows green success
	nextExecResult = { code: 0, stdout: '{}', stderr: '' };
	clickEl(nightBtn);
	await flushMicrotasks();
	assert.match(feedback.textContent, /✅/);
	assert.equal(feedback.style.color, '#34d399');
});

/* =====================================================================
 * 3. L6A-P0-43: cascade.css preserves body > .cbi-tooltip & theme gzip < 60 KiB
 * ===================================================================== */
await test('L6A-P0-43: cascade.css scopes hover tooltip to .cbi-tooltip-container, enables body > .cbi-tooltip, theme gzip < 60 KiB', () => {
	const css = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/cascade.css'), 'utf8');
	assert.doesNotMatch(css, /(?:^|\n)\.cbi-tooltip\s*,\s*\n\.cbi-tooltip\.ifacebadge\s*\{[^}]*display:\s*none\s*!important/,
		'unscoped .cbi-tooltip must not force display:none !important');
	assert.match(css, /\.cbi-tooltip-container\s+\.cbi-tooltip\s*,\s*\n\.cbi-tooltip-container\s+\.cbi-tooltip\.ifacebadge\s*\{/,
		'hover popover rule must be scoped inside .cbi-tooltip-container');
	const bodyRule = css.match(/body\s*>\s*\.cbi-tooltip\s*\{([^}]+)\}/);
	assert.ok(bodyRule, 'cascade.css must declare explicit body > .cbi-tooltip rule');
	assert.match(bodyRule[1], /display:\s*block\s*;/);
	assert.doesNotMatch(bodyRule[1], /display:\s*none/i);
	assert.doesNotMatch(bodyRule[1], /opacity:\s*0\s*!important/i);

	const themeFiles = [
		'dist/minified/www/luci-static/ark/ark-theme.js',
		'dist/minified/www/luci-static/ark/cascade.css',
		'dist/minified/www/luci-static/ark/mobile.css'
	];
	let totalGzip = 0;
	for (const f of themeFiles) {
		const raw = fs.readFileSync(path.join(REPO, f));
		totalGzip += zlib.gzipSync(raw, { level: 9 }).length;
	}
	assert.ok(totalGzip < 60 * 1024, `Theme minified core gzip (${totalGzip}B) must stay < 60 KiB`);
});

/* =====================================================================
 * 4. L6B-P0-02: ezsetup.js saveDraft rejects on failure so applySetup & installModules abort
 * ===================================================================== */
await test('L6B-P0-02: ezsetup saveDraft propagates rejection so applySetup and installModules abort', async () => {
	const sb = makeModuleSandbox(['src/modules/ezsetup.js'], {
		dashboardLanguage: 'pt-br',
		safe: (p, fb) => Promise.resolve(p).catch(() => fb),
		netList: () => [],
		isDualBand: () => false,
		values: cfg => (cfg && cfg.values) || {},
		net: () => ({}),
		iface: () => ({}),
		wifiConfig: () => ({ main: { ssid: 'ARKNet', key: '12345678' }, guest: {} }),
		lanBase: () => '192.168.1.',
		formatIp: () => '192.168.1.1',
		wanGateway: () => '',
		portLabel: p => p,
		kbpsToMbpsInput: v => String(Math.round(Number(v || 0) / 1000)),
		mbpsToKbps: v => String(Math.round(Number(v || 0) * 1000)),
		getActiveWanList: () => [{ iface: 'wan', label: 'WAN', domId: 'wan' }],
		isSatelliteOrAp: () => false
	});
	let saveCode = 1;
	const calls = [];
	sb.fsApi.exec = async (_bin, args) => {
		calls.push(args);
		if (args[0] === 'ez-setup-status') {
			return { code: 0, stdout: JSON.stringify({ configured: false, saved: { wan_proto: 'dhcp', main_ssid: 'ARKNet', main_key: '12345678', lan_ip: '192.168.1.1' }, modules: [{ id: 'adblock', label: 'AdBlock', installed: false, selected: true }] }) };
		}
		if (args[0] === 'ez-setup-save') {
			return { code: saveCode, stdout: '', stderr: 'disk full' };
		}
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign(Object.create(sb.ctx.ezsetupMethods), {
		currentData: { interfaces: { interface: [] }, network: { values: { lan: { ipaddr: '192.168.1.1' }, wan: { proto: 'dhcp' } } }, wireless: { values: {} }, sqm: { values: {} }, equipeDashboardConfig: { values: {} } },
		capabilities: { features: {} },
		feature: () => ({}),
		showPackageInstallProgressModal() {}
	});

	await view.showEzSetup();
	assert.ok(sb.modals.length >= 1, 'initial Ark - Setup modal opened');
	const setupModal = sb.modals.at(-1).root;
	const initialModalCount = sb.modals.length;
	const applyBtn = setupModal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar e aplicar'));
	assert.ok(applyBtn, 'applySetup button must exist');

	// When ez-setup-save fails, applySetup must NOT open 'Aplicar Ark - Setup' modal
	await clickEl(applyBtn);
	await flushMicrotasks();
	assert.equal(sb.modals.length, initialModalCount, 'applySetup must abort and NOT open confirmation modal when saveDraft fails');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('disk full')));

	// When ez-setup-save fails, installModules (if rendered) must also abort
	const installBtn = setupModal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Instalar módulos'));
	if (installBtn) {
		await clickEl(installBtn);
		await flushMicrotasks();
		assert.equal(sb.modals.length, initialModalCount, 'installModules must abort when saveDraft fails');
	}

	// When ez-setup-save succeeds, applySetup DOES open confirmation modal
	saveCode = 0;
	await clickEl(applyBtn);
	await flushMicrotasks();
	assert.equal(sb.modals.length, initialModalCount + 1, 'applySetup must open confirmation modal after successful saveDraft');
	assert.equal(sb.modals.at(-1).title, 'Aplicar Ark - Setup');
});

/* =====================================================================
 * 5. L6B-P0-03: render.js passes { features, detectionData } to starlinkCard
 * ===================================================================== */
await test('L6B-P0-03: render.js passes features/detectionData and starlinkCard detects Starlink WANs', () => {
	const renderSrc = fs.readFileSync(path.join(REPO, 'src/modules/render.js'), 'utf8');
	assert.match(renderSrc, /this\.starlinkCard\(\{\s*features:/, 'render.js must pass { features, detectionData } to starlinkCard');

	const sb = makeModuleSandbox(['src/modules/starlink.js']);
	const view = Object.assign(Object.create(sb.ctx.starlinkMethods), {
		capabilities: { features: { speedify: { adapters: [] }, starlink_public: { enabled: false }, starlink_telemetry: {} } },
		starlinkResults: {},
		updateStarlinkTelemetryStatusBadge() {}
	});
	const fetchSnapshot = {
		interfaces: {
			interface: [
				{
					interface: 'wan',
					up: true,
					device: 'eth1',
					route: [{ target: '0.0.0.0', mask: 0 }],
					'ipv4-address': [{ address: '100.64.12.34' }],
					_gw: '100.64.0.1',
					'dns-server': ['198.54.100.1']
				}
			]
		}
	};

	// Contract A: structured { features, detectionData } as passed by render.js
	const card = view.starlinkCard({ features: view.capabilities.features, detectionData: fetchSnapshot });
	assert.deepEqual(view.starlinkWanOrder, ['wan'], 'starlinkWanOrder must contain detected Starlink WAN');
	assert.ok(card.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Consultar esta antena')));

	// Contract B: fallback when called with raw fetchData() snapshot directly
	view.starlinkWanOrder = [];
	view.starlinkCard(fetchSnapshot);
	assert.deepEqual(view.starlinkWanOrder, ['wan'], 'starlinkCard must also work with direct detectionData');
});

/* =====================================================================
 * 6. L6B-P0-04: starlink.js preserves email_interval='0' end-to-end
 * ===================================================================== */
await test('L6B-P0-04: starlink telemetry UI preserves email_interval=0 (numeric and string) and saves email_interval=0', async () => {
	const sb = makeModuleSandbox(['src/modules/starlink.js']);
	const execArgs = [];
	sb.fsApi.exec = async (_bin, args) => { execArgs.push(args); return { code: 0, stdout: 'ok' }; };

	const view = Object.assign(Object.create(sb.ctx.starlinkMethods), {
		capabilities: {
			features: {
				starlink_telemetry: { enabled: true, email_enabled: true, email_interval: 0 }
			}
		}
	});
	const section = view.renderStarlinkTelemetrySection();
	const selects = section.findAll(el => el.tagName === 'SELECT');
	const intervalSelect = selects.find(s => s.findOne(o => o.value === '0' && o.textContent.includes('Desativado')));
	assert.ok(intervalSelect, 'email interval select must exist');
	assert.equal(intervalSelect.value, '0', 'numeric email_interval 0 must NOT coerce to "24"');

	const saveBtn = section.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar Configurações'));
	clickEl(saveBtn);
	await flushMicrotasks();
	const setCall = execArgs.find(a => a[0] === 'starlink-telemetry-config-set');
	assert.ok(setCall && setCall.includes('email_interval=0'), 'must send email_interval=0 to backend');
	assert.equal(view.capabilities.features.starlink_telemetry.email_interval, '0');
});

/* =====================================================================
 * 7. L6B-P0-202: wifi.js captures ev.currentTarget synchronously before Promise in wifi-mesh-set 0
 * ===================================================================== */
await test('L6B-P0-202: wifi-mesh-set 0 captures btn synchronously and restores button without TypeError on error', async () => {
	const sb = makeModuleSandbox(['src/modules/wifi.js'], {
		wifiConfig: () => ({ meshActive: true, radios: [], main: {}, guest: {} })
	});
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'wifi-mesh-status') return { code: 0, stdout: JSON.stringify({ enabled: true, mesh_id: 'ARKMesh', has_mesh_support: true }) };
		if (args[0] === 'wifi-mesh-set') return { code: 1, stdout: '', stderr: 'mesh driver error' };
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign(Object.create(sb.ctx.wifiMethods), {
		currentData: { wireless: { values: {} } },
		capabilities: { features: {} },
		confirmMultiRouterAction() {}
	});

	await view.showMeshModal();
	const modal = sb.modals.at(-1).root;
	const disableBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Desativar Enlace Mesh');
	assert.ok(disableBtn, 'Desativar Enlace Mesh button must exist');

	await clickEl(disableBtn);
	await flushMicrotasks();
	assert.equal(disableBtn.disabled, false, 'button must be re-enabled in .catch() despite ev.currentTarget === null');
	assert.equal(disableBtn.textContent, 'Desativar Enlace Mesh');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('mesh driver error')));
});

/* =====================================================================
 * 8. L6B-P0-205: system.js captures ev.currentTarget in ntp-intercept-toggle & reverts .checked
 * ===================================================================== */
await test('L6B-P0-205: ntp-intercept-toggle captures el synchronously, re-enables and reverts .checked on failure', async () => {
	const sb = makeModuleSandbox(['src/modules/system.js', 'src/modules/render_tabs.js']);
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'ntp-status') return { code: 0, stdout: JSON.stringify({ intercept_active: false, clock_preserver_active: true, servers: ['pool.ntp.org'] }) };
		if (args[0] === 'ntp-intercept-toggle') return { code: 1, stdout: '', stderr: 'fw4 reload fail' };
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign({}, sb.ctx.systemMethods, sb.ctx.renderTabsMethods, {
		currentData: {},
		capabilities: { features: {} }
	});

	await view.showNtpModal();
	const modal = sb.modals.at(-1).root;
	const chk = modal.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');
	assert.ok(chk, 'interceptCheckbox must exist');
	assert.equal(chk.checked, false);

	chk.checked = true;
	await changeEl(chk);
	await flushMicrotasks();
	assert.equal(chk.disabled, false, 'checkbox must be re-enabled without TypeError');
	assert.equal(chk.checked, false, 'checkbox must revert to previous unchecked state on failure');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('fw4 reload fail')));
});

/* =====================================================================
 * 9. L6B-P0-207: network_modals.js captures ev.currentTarget in ipv6-relay-toggle & reverts .checked
 * ===================================================================== */
await test('L6B-P0-207: ipv6-relay-toggle captures el synchronously, re-enables and reverts .checked on failure', async () => {
	const sb = makeModuleSandbox(['src/modules/network_modals.js']);
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'ipv6-status') return { code: 0, stdout: JSON.stringify({ mode: 'dual_stack', relay: false, wan6_prefix: '2001:db8::/56' }) };
		if (args[0] === 'ipv6-relay-toggle') return { code: 1, stdout: '', stderr: 'odhcpd busy' };
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign(Object.create(sb.ctx.networkModalsMethods), {
		currentData: {},
		capabilities: { features: {} }
	});

	await view.showIpv6Modal();
	const modal = sb.modals.at(-1).root;
	const chk = modal.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');
	assert.ok(chk, 'relayToggle must exist');
	assert.equal(chk.checked, false);

	chk.checked = true;
	await changeEl(chk);
	await flushMicrotasks();
	assert.equal(chk.disabled, false, 'switch must be re-enabled without TypeError');
	assert.equal(chk.checked, false, 'switch must revert to unchecked on failure');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('odhcpd busy')));
});

/* =====================================================================
 * 10. L6B-P0-301: network.js setMwanMode does not clobber balanced_devices/failover_wan2
 * ===================================================================== */
await test('L6B-P0-301: setMwanMode skips autowan-policy-set for balanced_devices/failover_wan2 and awaits it for balanced', async () => {
	const sb = makeModuleSandbox(['src/modules/network.js']);
	const timeline = [];
	sb.fsApi.exec = async (_bin, args) => {
		timeline.push(args.join(' '));
		return { code: 0, stdout: 'ok' };
	};
	const view = Object.assign(Object.create(sb.ctx.networkMethods), {
		fetchData: async () => { timeline.push('fetchData'); return {}; },
		update: () => { timeline.push('update'); }
	});

	// balanced_devices: MUST NOT call autowan-policy-set
	view.setMwanMode('balanced_devices', 'Balancear por Aparelho');
	let applyBtn = sb.modals.at(-1).root.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Aplicar');
	await clickEl(applyBtn);
	await flushMicrotasks();
	assert.deepEqual(timeline, ['mwan balanced_devices', 'fetchData', 'update']);

	// failover_wan2: MUST NOT call autowan-policy-set
	timeline.length = 0;
	view.setMwanMode('failover_wan2', 'Failover WAN2');
	applyBtn = sb.modals.at(-1).root.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Aplicar');
	await clickEl(applyBtn);
	await flushMicrotasks();
	assert.deepEqual(timeline, ['mwan failover_wan2', 'fetchData', 'update']);

	// balanced: MUST await autowan-policy-set BEFORE fetchData
	timeline.length = 0;
	view.setMwanMode('balanced', 'Balancear por Conexão');
	applyBtn = sb.modals.at(-1).root.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Aplicar');
	await clickEl(applyBtn);
	await flushMicrotasks();
	assert.deepEqual(timeline, ['mwan balanced', 'autowan-policy-set balanced', 'fetchData', 'update']);
});

/* =====================================================================
 * 11. L6B-P0-302: network.js isGamerSqmEnabled respects values(d.equipeDashboardConfig).sqm
 * ===================================================================== */
await test('L6B-P0-302: isGamerSqmEnabled reads values(equipeDashboardConfig).sqm and respects user_disabled/user_removed', () => {
	const sb = makeModuleSandbox(['src/modules/network.js']);
	const view = Object.create(sb.ctx.networkMethods);

	const base = { sqm: { values: { wan: { enabled: '1' } } } };
	assert.equal(view.isGamerSqmEnabled({ ...base, equipeDashboardConfig: { values: { sqm: { user_disabled: '1' } } } }), false);
	assert.equal(view.isGamerSqmEnabled({ ...base, equipeDashboardConfig: { values: { sqm: { user_removed: '1' } } } }), false);
	assert.equal(view.isGamerSqmEnabled({ ...base, equipeDashboardConfig: { values: { sqm: { user_disabled: '0' } } } }), true);
});

/* =====================================================================
 * 12. L6B-P0-303: network.js editSqmLimits uses exact token regex for ack-filter
 * ===================================================================== */
await test('L6B-P0-303: editSqmLimits does not falsely check ack-filter when UCI has no-ack-filter', () => {
	const netSrc = fs.readFileSync(path.join(REPO, 'src/modules/network.js'), 'utf8');
	assert.doesNotMatch(netSrc, /curEqdisc\.indexOf\(['"]ack-filter['"]\)/, 'must not use substring indexOf("ack-filter")');
	const m = netSrc.match(/const chkAck = E\('input', \{ type: 'checkbox', checked: \(?(\/[^/]+\/)\.test\(curEqdisc\)/);
	assert.ok(m, 'chkAck must use regex token test on curEqdisc');
	const re = vm.runInNewContext(m[1]);
	assert.equal(re.test('diffserv4 nat dual-srchost no-ack-filter wash'), false, 'no-ack-filter must NOT match');
	assert.equal(re.test('diffserv4 nat dual-srchost ack-filter wash'), true, 'ack-filter token must match');
	assert.equal(re.test('ack-filter'), true, 'standalone ack-filter must match');
	assert.equal(re.test('diffserv4 ack-filter'), true, 'trailing ack-filter must match');

	// Also verify chkWash uses exact token regex (never matches 'nowash') and iqOpts always keeps 'wash'
	assert.doesNotMatch(netSrc, /curEqdisc\.indexOf\(['"]wash['"]\)/, 'chkWash must not use substring indexOf("wash")');
	const mw = netSrc.match(/const chkWash = E\('input', \{ type: 'checkbox', checked: (\/[^/]+\/)\.test\(curEqdisc\)/);
	assert.ok(mw, 'chkWash must use regex token test on curEqdisc');
	const rew = vm.runInNewContext(mw[1]);
	assert.equal(rew.test('diffserv4 nat dual-srchost nowash memlimit 4M'), false, 'nowash must NOT match wash');
	assert.equal(rew.test('diffserv4 nat dual-srchost wash memlimit 4M'), true, 'wash token must match');
	assert.match(netSrc, /eqOpts\.push\(editor\.chkWash\.checked \? 'wash' : 'nowash'\);/, 'eqOpts must emit wash/nowash from chkWash');
	assert.match(netSrc, /iqOpts\.push\('wash'\);/, 'iqOpts must always retain wash on ingress');
});

/* =====================================================================
 * 13. L6B-P0-304: network.js showLatencyTargetModal updates state/localStorage only after res.code === 0
 * ===================================================================== */
await test('L6B-P0-304: showLatencyTargetModal commits currentData/localStorage only on res.code === 0 and notifies on error', async () => {
	const sb = makeModuleSandbox(['src/modules/network.js'], {
		PING_TARGET_PRESETS: [
			{ id: 'cloudflare', title: 'Cloudflare', shortLabel: '☁️ 1.1.1.1', ip: '1.1.1.1', desc: 'Cloudflare' },
			{ id: 'google', title: 'Google', shortLabel: '🌐 8.8.8.8', ip: '8.8.8.8', desc: 'Google' }
		],
		getPingTargetInfo: () => ({ target: 'cloudflare', customIp: '' }),
		getPingTargetShortLabel: t => (t === 'google' ? '8.8.8.8' : '1.1.1.1'),
		getActiveWanList: () => [{ domId: 'wan', label: 'WAN', iface: 'wan' }]
	});
	const badge = sb.E('span', { id: 'ex-wan-latency-target' }, ['1.1.1.1']);
	sb.elementsById.set('ex-wan-latency-target', badge);

	let pingRes = { code: 1, stderr: 'uci commit failed', stdout: '' };
	sb.fsApi.exec = async () => pingRes;

	const view = Object.assign(Object.create(sb.ctx.networkMethods), {
		currentData: { equipeDashboardConfig: { values: { main: { ping_target: 'cloudflare', ping_custom_ip: '' } } } },
		scheduleAdaptiveRefresh() {}
	});

	view.showLatencyTargetModal();
	const modal = sb.modals.at(-1).root;
	const googleCard = modal.findOne(el => el.getAttribute('data-target') === 'google');
	assert.ok(googleCard, 'google target card must exist');
	clickEl(googleCard);
	const saveBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Salvar Servidor');

	// Failure path
	await clickEl(saveBtn);
	await flushMicrotasks();
	assert.equal(view.currentData.equipeDashboardConfig.values.main.ping_target, 'cloudflare', 'currentData must NOT mutate on failure');
	assert.equal(sb.localStorage.getItem('ark_wan_ping_target'), null, 'localStorage must NOT mutate on failure');
	assert.equal(badge.textContent, '1.1.1.1', 'badge must NOT mutate on failure');
	assert.equal(sb.getHideModalCalls(), 0, 'modal must stay open on failure');
	assert.equal(saveBtn.disabled, false);
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('uci commit failed')));

	// Success path
	pingRes = { code: 0, stdout: 'ok', stderr: '' };
	await clickEl(saveBtn);
	await flushMicrotasks();
	assert.equal(view.currentData.equipeDashboardConfig.values.main.ping_target, 'google');
	assert.equal(sb.localStorage.getItem('ark_wan_ping_target'), 'google');
	assert.equal(badge.textContent, '8.8.8.8');
	assert.equal(sb.getHideModalCalls(), 1);
});

/* =====================================================================
 * 14. L6B-P0-309: network.js pppoe-profile-delete checks r.code and unlocks button
 * ===================================================================== */
await test('L6B-P0-309: pppoe-profile-delete checks r.code before wiping savedProfiles and restores deleteProfileBtn', async () => {
	const sb = makeModuleSandbox(['src/modules/network.js'], {
		net: () => ({ proto: 'pppoe', device: 'eth1', username: 'u1', password: 'p1' }),
		iface: () => ({ up: true, device: 'eth1', 'ipv4-address': [] }),
		sqmWanProfiles: () => [],
		safe: (p, fb) => Promise.resolve(p).catch(() => fb),
		wanGateway: () => '',
		formatIp: () => '',
		wanLabel: () => 'WAN',
		getNativeWanPort: () => 'eth1',
		isWan1DisabledAllLan: () => false,
		portLabel: p => p,
		getPortMeta: p => ({ name: p, label: p, speed: '1000', up: true, badge: '' }),
		getPortTopology: () => ({ ordered_ports: ['eth1'] }),
		arkParseSqmMargin: () => ({ mode: 'auto', pct: 90 }),
		kbpsToMbpsInput: v => String(Math.round(Number(v || 0) / 1000)),
		field: (lbl, ctrl) => sb.E('div', {}, [lbl, ctrl])
	});
	const initialProfiles = [
		{ id: 'p1', name: 'Vivo Fibra', username: 'vivo@isp' },
		{ id: 'p2', name: 'Claro', username: 'claro@isp' }
	];
	let deleteRes = { code: 2, stdout: '', stderr: 'lock busy' };
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'pppoe-profiles-list') return { code: 0, stdout: JSON.stringify({ profiles: initialProfiles }) };
		if (args[0] === 'pppoe-profile-delete') return deleteRes;
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign(Object.create(sb.ctx.networkMethods), {
		currentData: {
			network: { values: { wan: { proto: 'pppoe', device: 'eth1' } } },
			interfaces: { interface: [] },
			sqm: { values: {} },
			equipeDashboardConfig: { values: {} }
		},
		capabilities: { features: {} },
		feature: () => ({})
	});

	await view.editWan('wan');
	await flushMicrotasks();
	const modal = sb.modals.at(-1).root;
	const delBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.getAttribute('title') === 'Excluir perfil salvo');
	const profSelect = modal.findOne(el => el.tagName === 'SELECT' && el.findOne(o => o.value === 'p1'));
	assert.ok(delBtn && profSelect, 'PPPoE profile select and delete button must exist');

	profSelect.value = 'p1';
	changeEl(profSelect);
	assert.equal(delBtn.disabled, false);

	await clickEl(delBtn);
	await flushMicrotasks();
	assert.equal(delBtn.disabled, false, 'deleteProfileBtn must re-enable after failed delete');
	assert.equal(profSelect.findAll(o => o.tagName === 'OPTION' && o.value).length, 2, 'savedProfiles must NOT be wiped on failure');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('lock busy')));
	assert.ok(!sb.notifications.some(n => n.text.includes('Perfil PPPoE excluído')));
});

/* =====================================================================
 * 15. L6B-P0-305: doctor_perf.js savePerf rollback for isNegated=true and ram_trim_interval
 * ===================================================================== */
await test('L6B-P0-305: savePerf rolls back isNegated speedify_encryption and string ram_trim_interval accurately', async () => {
	const sb = makeModuleSandbox(['src/modules/doctor_perf.js']);
	sb.fsApi.exec = async () => ({ code: 1, stdout: '', stderr: 'sysctl failed' });

	const view = Object.assign(Object.create(sb.ctx.doctorPerfMethods), {
		perfState: {
			conntrack_recycle: false,
			ram_autopurge: false,
			speedify_installed: true,
			speedify_encryption: true,
			speedify_log_cap: true,
			nlbwmon_lite: false,
			dns_allservers: false,
			ram_trim_interval: '6h',
			igmp_snooping: false
		},
		capabilities: { features: { speedify: { installed: true } } },
		feature: k => (k === 'speedify' ? { installed: true } : {})
	});

	const card = view.systemPerfCard({
		board: { model: 'TestRouter', kernel: '6.6' },
		sysinfo: { memory: { total: 512 * 1024 * 1024 } },
		equipeDashboardConfig: { values: {} },
		perfStatus: {
			conntrack_recycle: false,
			ram_autopurge: false,
			speedify_installed: true,
			speedify_encryption: true,
			speedify_log_cap: true,
			nlbwmon_lite: false,
			dns_allservers: false,
			ram_trim_interval: '6h',
			igmp_snooping: false
		}
	});

	// A. isNegated=true (speedify_encryption): starts encryption=true => Turbo checkbox unchecked (false)
	const speedifyChk = card.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox' && (el.getAttribute('aria-label') || '').includes('Speedify') && (el.getAttribute('aria-label') || '').includes('Turbo'));
	assert.ok(speedifyChk, 'Speedify Turbo checkbox must exist');
	assert.equal(speedifyChk.checked, false);

	speedifyChk.checked = true;
	changeEl(speedifyChk);
	await flushMicrotasks();
	assert.equal(view.perfState.speedify_encryption, true, 'speedify_encryption state must roll back to true');
	assert.equal(speedifyChk.checked, false, 'negated checkbox must roll back to unchecked (false)');

	// B. SYS-16: placebo ram_trim_interval <select> must be removed from systemPerfCard
	const trimSel = card.findOne(el => el.tagName === 'SELECT' && el.findOne(o => o.value === '24h'));
	assert.equal(trimSel, null, 'placebo ram_trim_interval select must not be rendered (SYS-16)');
});

/* =====================================================================
 * 16. L6B-P0-311: doctor_perf.js runDoctorAudit & runDoctorFix check r.code before overwriting doctorStatus
 * ===================================================================== */
await test('L6B-P0-311: runDoctorAudit and runDoctorFix check r.code and preserve doctorStatus on error', async () => {
	const sb = makeModuleSandbox(['src/modules/doctor_perf.js']);
	sb.fsApi.exec = async () => ({ code: 1, stdout: '', stderr: 'doctor lock busy' });

	let modalOpened = 0;
	const origStatus = { score: 62, issues: [{ id: 'dns', severity: 'critical' }] };
	const view = Object.assign(Object.create(sb.ctx.doctorPerfMethods), {
		currentData: { doctorStatus: origStatus },
		updateDoctorStatus() { throw new Error('must not updateDoctorStatus on error'); },
		showDoctorModal() { modalOpened++; }
	});

	const auditBtn = sb.E('button', {}, ['Executar Diagnóstico']);
	await view.runDoctorAudit(auditBtn);
	assert.deepEqual(view.currentData.doctorStatus, origStatus, 'runDoctorAudit must preserve doctorStatus on failure');
	assert.equal(modalOpened, 0);
	assert.equal(auditBtn.disabled, false);
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('doctor lock busy')));

	sb.notifications.length = 0;
	const fixBtn = sb.E('button', {}, ['Reparar Tudo (--fix)']);
	await view.runDoctorFix(fixBtn);
	assert.deepEqual(view.currentData.doctorStatus, origStatus, 'runDoctorFix must preserve doctorStatus on failure');
	assert.equal(modalOpened, 0);
	assert.equal(fixBtn.disabled, false);
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('doctor lock busy')));
	assert.ok(!sb.notifications.some(n => n.text.includes('reparos com sucesso')));
});

/* =====================================================================
 * 17. L6B-P0-307: storage_wol.js triggerWolWake checks r.code before changing label & scheduling timer
 * ===================================================================== */
await test('L6B-P0-307: triggerWolWake checks r.code before showing success/timer and preserves original button label', async () => {
	const sb = makeModuleSandbox(['src/modules/storage_wol.js']);
	let wakeRes = { code: 3, stdout: '', stderr: 'etherwake not installed' };
	sb.fsApi.exec = async () => wakeRes;

	const view = Object.create(sb.ctx.storageWolMethods);
	const btn = sb.E('button', {}, ['⚡ Disparar Magic Packet Agora']);

	// Failure: no timer scheduled, original label preserved
	await view.triggerWolWake('AA:BB:CC:DD:EE:FF', 'PC Gamer', 'br-lan', btn);
	assert.equal(sb.timers.length, 0, 'must NOT schedule 2500ms timer when wol-wake fails');
	assert.equal(btn.disabled, false);
	assert.equal(btn.textContent, '⚡ Disparar Magic Packet Agora', 'must preserve original button label');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('etherwake not installed')));

	// Success: sets sent label, schedules timer that restores original label
	wakeRes = { code: 0, stdout: 'ok', stderr: '' };
	await view.triggerWolWake('AA:BB:CC:DD:EE:FF', 'PC Gamer', 'br-lan', btn);
	assert.equal(btn.textContent, '✅ Pacote Enviado!');
	assert.equal(sb.timers.length, 1);
	sb.timers[0].fn();
	assert.equal(btn.textContent, '⚡ Disparar Magic Packet Agora', 'timer must restore original label');
});

/* =====================================================================
 * 18. L6B-P0-310: storage_wol.js (4 calls) + netwatch.js (5 calls) check r.code and handle .catch()
 * ===================================================================== */
await test('L6B-P0-310 (storage_wol.js): all 4 fs.exec handlers check r.code, notify error, and revert keepalive switch', async () => {
	const sb = makeModuleSandbox(['src/modules/storage_wol.js']);
	let failNext = true;
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'ksmbd-status') {
			return { code: 0, stdout: JSON.stringify({ installed: true, running: true, keepalive: false, disks: [], users: [], shares: [] }) };
		}
		if (args[0] === 'wol-status') {
			return { code: 0, stdout: JSON.stringify({ installed: true, lan_iface: 'br-lan', devices: [{ mac: 'AA:BB:CC:DD:EE:01', name: 'Server', ip: '192.168.1.50', favorite: false }] }) };
		}
		if (failNext) return { code: 1, stdout: '', stderr: 'backend err ' + args[0] };
		return { code: 0, stdout: 'ok', stderr: '' };
	};
	const view = Object.assign(Object.create(sb.ctx.storageWolMethods), {
		feature: () => ({ installed: true, active: true }),
		capabilities: { features: { ksmbd: { installed: true, active: true }, wol: { installed: true, active: true } } },
		_ksmbdRunning: true
	});

	// 1) ksmbd quick toggle (L72)
	const ksmbdCard = view.ksmbdCard();
	const quickBtn = ksmbdCard.findOne(el => el.id === 'ex-ksmbd-quick-toggle-btn');
	assert.ok(quickBtn);
	await clickEl(quickBtn);
	await flushMicrotasks();
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('backend err ksmbd-control')));
	assert.ok(!sb.notifications.some(n => n.text.includes('Servidor KSMBD pausado')));

	// 2) keepalive toggle + 3) sync_shares in openKsmbdModal
	sb.notifications.length = 0;
	await view.openKsmbdModal();
	const kModal = sb.modals.at(-1).root;
	const kaChk = kModal.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');
	assert.ok(kaChk);
	kaChk.checked = true;
	await changeEl(kaChk);
	await flushMicrotasks();
	assert.equal(kaChk.checked, false, 'keepalive checkbox must revert on error');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('backend err ksmbd-control')));

	sb.notifications.length = 0;
	const syncBtn = kModal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Sincronizar /mnt'));
	assert.ok(syncBtn);
	await clickEl(syncBtn);
	await flushMicrotasks();
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('backend err ksmbd-disk-action')));

	// 4) wol favorite toggle in openWolModal
	sb.notifications.length = 0;
	await view.openWolModal();
	const wModal = sb.modals.at(-1).root;
	const favBtn = wModal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Favoritar'));
	assert.ok(favBtn);
	await clickEl(favBtn);
	await flushMicrotasks();
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('backend err wol-target-save')));
});

await test('L6B-P0-310 (netwatch.js): all 5 fs.exec handlers check r.code, preserve _netwatchLastStatus, and revert probeModeSel', async () => {
	const sb = makeModuleSandbox(['src/modules/netwatch.js'], {
		getActiveWanList: () => [{ iface: 'wan', label: 'WAN' }]
	});
	sb.fsApi.exec = async (_bin, args) => ({ code: 1, stdout: '', stderr: 'netwatch fail ' + args[0] });

	const origState = { running: true, config: { probe_mode: 'both' }, summary: { total_samples: 42 } };
	let renderCalls = 0;
	const view = Object.assign(Object.create(sb.ctx.netwatchMethods), {
		_netwatchLastStatus: origState,
		currentData: {},
		_netwatchRenderDashboardState(st) { renderCalls++; this._netwatchLastStatus = st; },
		refreshNetwatchSummary: async () => {}
	});

	// 1) netwatch-stop
	await view._netwatchToggleMonitoring(sb.E('button'));
	assert.equal(renderCalls, 0, 'netwatch-stop failure must not overwrite _netwatchLastStatus');
	assert.strictEqual(view._netwatchLastStatus, origState);
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('netwatch fail netwatch-stop')));

	// 2) netwatch-start
	sb.notifications.length = 0;
	origState.running = false;
	await view._netwatchToggleMonitoring(sb.E('button'));
	assert.equal(renderCalls, 0, 'netwatch-start failure must not overwrite _netwatchLastStatus');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('netwatch fail netwatch-start')));

	// 3) netwatch-probe-once
	sb.notifications.length = 0;
	await view._netwatchProbeOnce(sb.E('button'));
	assert.equal(renderCalls, 0, 'netwatch-probe-once failure must not overwrite _netwatchLastStatus');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('netwatch fail netwatch-probe-once')));

	// 4) probe_mode select + 5) clear button in netwatchCard
	const card = view.netwatchCard({});
	const probeSel = card.findOne(el => el.id === 'ex-netwatch-probemode-sel');
	const clearBtn = card.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Limpar Dados'));
	assert.ok(probeSel && clearBtn);

	sb.notifications.length = 0;
	probeSel.value = 'icmp';
	changeEl(probeSel);
	await flushMicrotasks();
	assert.equal(probeSel.value, 'both', 'probeModeSel must revert on netwatch-config-set error');
	assert.equal(renderCalls, 0);
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('netwatch fail netwatch-config-set')));

	sb.notifications.length = 0;
	await clickEl(clearBtn);
	await flushMicrotasks();
	assert.equal(renderCalls, 0, 'netwatch-clear failure must not wipe _netwatchLastStatus');
	assert.ok(sb.notifications.some(n => n.type === 'danger' && n.text.includes('netwatch fail netwatch-clear')));
});

/* =====================================================================
 * 19. L6B-P0-308: devices.js validates IPv4 strictly for wol-target-save and device-save
 * ===================================================================== */
await test('L6B-P0-308: devices.js sends empty string instead of "IPv6 Puro", "—", or IPv6 to wol-target-save and device-save', async () => {
	const sb = makeModuleSandbox(['src/modules/devices.js'], {
		safe: (p, fb) => Promise.resolve(p).catch(() => fb),
		getActiveWanList: () => [{ iface: 'wan', label: 'WAN', domId: 'wan' }],
		lanBase: () => '192.168.1.',
		lanPrefix: () => '192.168.1',
		deviceIpProtocolMap: () => ({}),
		buildGlobalIpv6Mode: () => 'dual_stack'
	});
	const calls = [];
	sb.fsApi.exec = async (_bin, args) => {
		calls.push(args);
		if (args[0] === 'device-status') {
			return { code: 0, stdout: JSON.stringify({ name: 'Pixel', mode: 'automatic', ip: '2001:db8::9', priority: 'none', wan_route: 'default', ip_protocol: 'dual_stack' }) };
		}
		return { code: 0, stdout: 'ok', stderr: '' };
	};
	const view = Object.assign(Object.create(sb.ctx.devicesMethods), {
		currentData: {
			network: { values: { lan: { ipaddr: '192.168.1.1' } } },
			dhcp: { values: {} },
			equipeDashboardConfig: { values: {} },
			interfaces: { interface: [] }
		},
		capabilities: { features: {} },
		feature: () => ({ installed: false, active: false }),
		refreshWolCardSummary() {},
		fetchData: async () => ({}),
		update() {}
	});

	// Test with 'IPv6 Puro' and IPv6 state.ip
	await view.configureDevice({ mac: 'AA:BB:CC:11:22:33', name: 'Pixel', ip: 'IPv6 Puro' });
	const modal = sb.modals.at(-1).root;
	const wolBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Fixar no WoL'));
	const saveBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Salvar configurações');
	assert.ok(wolBtn && saveBtn);

	clickEl(wolBtn);
	await flushMicrotasks();
	const wolCall = calls.find(a => a[0] === 'wol-target-save');
	assert.ok(wolCall, 'wol-target-save must be invoked');
	assert.equal(wolCall[3], '', 'wol-target-save IPv4 arg must be empty string for non-IPv4 device');

	await clickEl(saveBtn);
	await flushMicrotasks();
	const saveCall = calls.find(a => a[0] === 'device-save');
	assert.ok(saveCall, 'device-save must be invoked');
	assert.equal(saveCall[4], '', 'device-save IPv4 arg must be empty string for "IPv6 Puro" / IPv6');

	// Test with '—' and valid IPv4 fallback
	calls.length = 0;
	sb.fsApi.exec = async (_bin, args) => {
		calls.push(args);
		if (args[0] === 'device-status') {
			return { code: 0, stdout: JSON.stringify({ name: 'Desktop', mode: 'automatic', ip: '192.168.1.77', priority: 'none', wan_route: 'default', ip_protocol: 'dual_stack' }) };
		}
		return { code: 0, stdout: 'ok', stderr: '' };
	};
	await view.configureDevice({ mac: 'AA:BB:CC:11:22:44', name: 'Desktop', ip: '—' });
	const modal2 = sb.modals.at(-1).root;
	const saveBtn2 = modal2.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Salvar configurações');
	await clickEl(saveBtn2);
	await flushMicrotasks();
	const saveCall2 = calls.find(a => a[0] === 'device-save');
	assert.equal(saveCall2[4], '192.168.1.77', 'valid IPv4 from state.ip must be preserved when device.ip is "—"');
});

/* =====================================================================
 * 21. PPPoE profile VLAN + Download/Upload speeds save and restore
 * ===================================================================== */
await test('PPPoE profiles save and restore VLAN (including clearing VLAN) and Down/Up speeds', async () => {
	const sb = makeModuleSandbox(['src/modules/network.js'], {
		net: () => ({ proto: 'pppoe', device: 'eth1.100', ark_vlan: '100', ark_vlan_device: 'eth1.100', ark_plan_dl_kbps: '1000000', ark_plan_ul_kbps: '500000', username: 'tim@isp', password: 'p1' }),
		iface: () => ({ up: true, device: 'eth1.100', 'ipv4-address': [] }),
		sqmWanProfiles: () => [],
		safe: (p, fb) => Promise.resolve(p).catch(() => fb),
		wanGateway: () => '',
		formatIp: () => '',
		wanLabel: () => 'WAN',
		getNativeWanPort: () => 'eth1',
		isWan1DisabledAllLan: () => false,
		portLabel: p => p,
		getPortMeta: p => ({ name: p, label: p, speed: '1000', up: true, badge: '' }),
		getPortTopology: () => ({ ordered_ports: ['eth1'] }),
		arkParseSqmMargin: () => ({ mode: 'auto', pct: 10 }),
		kbpsToMbpsInput: v => String(Math.round(Number(v || 0) / 1000)),
		mbpsToKbps: v => {
			if (v == null || String(v).trim() === '') return '';
			const n = Number(v);
			return (!isFinite(n) || n < 0) ? null : String(Math.round(n * 1000));
		},
		field: (lbl, ctrl) => sb.E('div', {}, [lbl, ctrl])
	});
	const initialProfiles = [
		{ id: 'prof_tim', name: 'TIM', username: 'tim@isp', password: 'p1', macaddr: '', modem_ip: '', vlan: '100', vlan_saved: true, plan_dl: '1000000', plan_ul: '500000' },
		{ id: 'prof_sim', name: 'SimTelecom', username: 'sim@isp', password: 'p2', macaddr: '', modem_ip: '', vlan: '', vlan_saved: true, plan_dl: '800000', plan_ul: '800000' },
		{ id: 'prof_old', name: 'Legado', username: 'old@isp', password: 'p3', macaddr: '', modem_ip: '', vlan: '', vlan_saved: false, plan_dl: '', plan_ul: '' }
	];
	const saveCalls = [];
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'pppoe-profiles-list') return { code: 0, stdout: JSON.stringify({ profiles: initialProfiles }) };
		if (args[0] === 'pppoe-profile-save') {
			saveCalls.push(args);
			return { code: 0, stdout: JSON.stringify({ profiles: initialProfiles }) };
		}
		return { code: 0, stdout: '{}' };
	};
	const view = Object.assign(Object.create(sb.ctx.networkMethods), {
		currentData: {
			network: { values: { wan: { proto: 'pppoe', device: 'eth1.100', ark_vlan: '100', ark_vlan_device: 'eth1.100', ark_plan_dl_kbps: '1000000', ark_plan_ul_kbps: '500000', username: 'tim@isp', password: 'p1' } } },
			interfaces: { interface: [] },
			sqm: { values: {} },
			equipeDashboardConfig: { values: {} }
		},
		capabilities: { features: {} },
		feature: () => ({})
	});

	await view.editWan('wan');
	await flushMicrotasks();
	const modal = sb.modals.at(-1).root;
	const profSelect = modal.findOne(el => el.tagName === 'SELECT' && el.findOne(o => o.value === 'prof_tim'));
	const vlanSelect = modal.findOne(el => el.tagName === 'SELECT' && el.getAttribute('aria-label') === 'Tag de VLAN da Operadora / Fibra');
	const vlanInput = modal.findOne(el => el.tagName === 'INPUT' && el.getAttribute('placeholder') === 'Ex: 10, 35, 100');
	const speedInputs = modal.findAll(el => el.tagName === 'INPUT' && el.getAttribute('placeholder') === 'Ex: 800');
	assert.ok(profSelect && vlanSelect && vlanInput && speedInputs.length === 2, 'WAN profile, VLAN, and speed inputs must exist');
	const [dlInput, ulInput] = speedInputs;

	const timOpt = profSelect.findOne(o => o.value === 'prof_tim');
	const simOpt = profSelect.findOne(o => o.value === 'prof_sim');
	assert.ok(timOpt.textContent.includes('VLAN 100') && timOpt.textContent.includes('↓1000/↑500 Mbps'), `TIM option label mismatch: ${timOpt.textContent}`);
	assert.ok(simOpt.textContent.includes('sem VLAN') && simOpt.textContent.includes('↓800/↑800 Mbps'), `SimTelecom option label mismatch: ${simOpt.textContent}`);

	// Switch from TIM (VLAN 100, 1000/500) to SimTelecom (sem VLAN, 800/800)
	profSelect.value = 'prof_sim';
	changeEl(profSelect);
	assert.equal(vlanSelect.value, '', 'SimTelecom must disable VLAN');
	assert.equal(vlanInput.value, '', 'SimTelecom must clear VLAN input');
	assert.equal(dlInput.value, '800', 'SimTelecom must set download speed to 800');
	assert.equal(ulInput.value, '800', 'SimTelecom must set upload speed to 800');

	// Switch back to TIM (VLAN 100, 1000/500)
	profSelect.value = 'prof_tim';
	changeEl(profSelect);
	assert.equal(vlanSelect.value, 'custom', 'TIM must enable custom VLAN');
	assert.equal(vlanInput.value, '100', 'TIM must set VLAN 100');
	assert.equal(dlInput.value, '1000', 'TIM must set download speed to 1000');
	assert.equal(ulInput.value, '500', 'TIM must set upload speed to 500');

	// Legacy profile without saved VLAN/speed preserves existing VLAN and speeds
	profSelect.value = 'prof_old';
	changeEl(profSelect);
	assert.equal(vlanSelect.value, 'custom', 'Legacy profile must keep existing VLAN mode');
	assert.equal(vlanInput.value, '100', 'Legacy profile must keep existing VLAN value');
	assert.equal(dlInput.value, '1000', 'Legacy profile must keep existing download speed');
	assert.equal(ulInput.value, '500', 'Legacy profile must keep existing upload speed');

	// Save current modal state with VLAN 200 and 600/300 Mbps
	const saveOpenBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar perfil'));
	const savePrompt = modal.findOne(el => el.className === 'ex-save-profile-prompt');
	const saveNameInput = savePrompt.findOne(el => el.tagName === 'INPUT');
	const saveConfirmBtn = savePrompt.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Confirmar');

	vlanSelect.value = 'custom';
	vlanInput.value = '200';
	dlInput.value = '600';
	ulInput.value = '300';
	await clickEl(saveOpenBtn);
	saveNameInput.value = 'Vivo';
	await clickEl(saveConfirmBtn);
	await flushMicrotasks();
	assert.equal(saveCalls.length, 1);
	assert.ok(saveCalls[0].includes('vlan=200'), `Expected vlan=200 in ${JSON.stringify(saveCalls[0])}`);
	assert.ok(saveCalls[0].includes('plan_dl=600000'), `Expected plan_dl=600000 in ${JSON.stringify(saveCalls[0])}`);
	assert.ok(saveCalls[0].includes('plan_ul=300000'), `Expected plan_ul=300000 in ${JSON.stringify(saveCalls[0])}`);

	// Save without VLAN and 800/800 Mbps
	vlanSelect.value = '';
	dlInput.value = '800';
	ulInput.value = '800';
	await clickEl(saveOpenBtn);
	saveNameInput.value = 'Sim2';
	await clickEl(saveConfirmBtn);
	await flushMicrotasks();
	assert.equal(saveCalls.length, 2);
	assert.ok(saveCalls[1].includes('vlan='), `Expected empty vlan= in ${JSON.stringify(saveCalls[1])}`);
	assert.ok(saveCalls[1].includes('plan_dl=800000'), `Expected plan_dl=800000 in ${JSON.stringify(saveCalls[1])}`);
	assert.ok(saveCalls[1].includes('plan_ul=800000'), `Expected plan_ul=800000 in ${JSON.stringify(saveCalls[1])}`);
});

await test('SQM asymmetric margin helpers & _buildMarginControlBar split/unify workflow', async () => {
	const sb = makeModuleSandbox(['src/core/formatters.js', 'src/core/helpers.js', 'src/modules/network.js']);
	const { arkParseSqmMargin, arkCalcSqmMarginMbps, arkFormatSqmPlanDisplay, networkMethods } = sb.ctx;

	// Helper parsing & normalization
	assert.deepEqual({ ...arkParseSqmMargin('pct_10_15', true) }, {
		mode: 'pct_10_15', isManual: false, pct: 10, dlPct: 10, ulPct: 15, isSplit: true
	});
	assert.deepEqual({ ...arkParseSqmMargin('pct_10_10', true) }, {
		mode: 'pct_10', isManual: false, pct: 10, dlPct: 10, ulPct: 10, isSplit: false
	});
	assert.deepEqual({ ...arkParseSqmMargin('', true) }, {
		mode: 'pct_10', isManual: false, pct: 10, dlPct: 10, ulPct: 10, isSplit: false
	});
	assert.deepEqual({ ...arkParseSqmMargin('pct_0_15', true) }, {
		mode: 'pct_0_15', isManual: false, pct: 0, dlPct: 0, ulPct: 15, isSplit: true
	});

	// Calculation
	assert.equal(arkCalcSqmMarginMbps(800, 'download', 'pct_10_15'), 720);
	assert.equal(arkCalcSqmMarginMbps(800, 'upload', 'pct_10_15'), 680);
	assert.equal(arkCalcSqmMarginMbps(800, 'download', 'pct_0_15'), 800);
	assert.equal(arkCalcSqmMarginMbps(800, 'upload', 'pct_0_15'), 680);
	assert.equal(arkCalcSqmMarginMbps(800, 'upload', 'pct_10'), 720);

	// Plan display formatting
	const netSec = { ark_plan_dl_kbps: '800000', ark_plan_ul_kbps: '800000' };
	assert.equal(arkFormatSqmPlanDisplay(netSec, { ark_margin_mode: 'pct_10' }, false), '↓ 800 Mbps  •  ↑ 800 Mbps  •  -10%');
	assert.equal(arkFormatSqmPlanDisplay(netSec, { ark_margin_mode: 'pct_10_15' }, false), '↓ 800 Mbps (-10%)  •  ↑ 800 Mbps (-15%)');
	assert.equal(arkFormatSqmPlanDisplay(netSec, { ark_margin_mode: 'pct_0_15' }, false), '↓ 800 Mbps (0%)  •  ↑ 800 Mbps (-15%)');
	assert.equal(arkFormatSqmPlanDisplay(netSec, { ark_margin_mode: 'pct_10_15' }, true), '800 / 800 Mbps');

	// Interactive UI control: default starts unified at 10%
	let changes = 0;
	const ctrl = networkMethods._buildMarginControlBar(arkParseSqmMargin('pct_10', true), () => { changes++; });
	assert.equal(ctrl.getMode(), 'pct_10');
	assert.equal(ctrl.isSplit(), false);
	const toggleBtn = ctrl.el.findOne(el => el.classList.contains('ark-margin-split-toggle'));
	const splitGrid = ctrl.el.findOne(el => el.classList.contains('ark-margin-split-grid'));
	const hintEl = ctrl.el.findOne(el => el.tagName === 'SMALL');
	assert.equal(toggleBtn.textContent, 'Separar ↓ / ↑');
	assert.equal(splitGrid.style.display, 'none');

	// Expand split controls and adjust Upload to 15%
	await clickEl(toggleBtn);
	assert.equal(ctrl.isSplit(), true);
	assert.equal(toggleBtn.textContent, 'Unificar ↓ = ↑');
	assert.equal(splitGrid.style.display, 'grid');
	assert.equal(ctrl.getMode(), 'pct_10'); // still equal -> clean pct_10

	const ulPlus = ctrl.el.findOne(el => el.getAttribute('aria-label') === 'Aumentar desconto de Upload em 1%');
	for (let i = 0; i < 5; i++) await clickEl(ulPlus);
	assert.equal(ctrl.getDlPct(), 10);
	assert.equal(ctrl.getUlPct(), 15);
	assert.equal(ctrl.getMode(), 'pct_10_15');
	assert.ok(changes >= 5);
	assert.ok(hintEl.textContent.includes('-10%') && hintEl.textContent.includes('-15%'));

	// Unify collapses back to symmetric Download %
	await clickEl(toggleBtn);
	assert.equal(ctrl.isSplit(), false);
	assert.equal(ctrl.getDlPct(), 10);
	assert.equal(ctrl.getUlPct(), 10);
	assert.equal(ctrl.getMode(), 'pct_10');
	assert.equal(splitGrid.style.display, 'none');

	// Pre-loaded asymmetric state opens already expanded
	const splitCtrl = networkMethods._buildMarginControlBar(arkParseSqmMargin('pct_10_15', true), null);
	assert.equal(splitCtrl.isSplit(), true);
	assert.equal(splitCtrl.getMode(), 'pct_10_15');
	assert.equal(splitCtrl.el.findOne(el => el.classList.contains('ark-margin-split-grid')).style.display, 'grid');

	// Clicking a preset unifies and collapses
	const preset15 = splitCtrl.el.findOne(el => el.tagName === 'BUTTON' && el.textContent === '-15%');
	await clickEl(preset15);
	assert.equal(splitCtrl.isSplit(), false);
	assert.equal(splitCtrl.getMode(), 'pct_15');

	// Manual mode hides split toggle and grid
	const manualBtn = splitCtrl.el.findOne(el => el.tagName === 'BUTTON' && el.textContent === 'Ajuste Manual');
	await clickEl(manualBtn);
	assert.equal(splitCtrl.isManual(), true);
	assert.equal(splitCtrl.getMode(), 'custom');
	assert.equal(splitCtrl.el.findOne(el => el.classList.contains('ark-margin-split-toggle')).style.display, 'none');
});

/* =====================================================================
 * 23. Wave 1: OOTB Browser Language Detection & EZ Setup Language/SQM UX
 * ===================================================================== */
await test('Wave 1: ark-theme arkLang resolves browser navigator when auto and ezsetup draft switches lang cleanly', async () => {
	const themeCode = fs.readFileSync(path.join(REPO, 'root/www/luci-static/ark/ark-theme.js'), 'utf8')
		.replace(/\}\)\(\);\s*$/, '\nwindow.__arkLang = arkLang; window.__arkT = T;\n})();');

	const runTheme = (htmlLang, navLangs, navLang, stored) => {
		const win = {
			location: { pathname: '/cgi-bin/luci/', search: '', href: '' },
			localStorage: { getItem: k => (k === 'ark_lang' ? stored : null) },
			addEventListener() {},
			setTimeout: () => 1,
			setInterval: () => 1,
			clearTimeout() {},
			clearInterval() {},
			L: null
		};
		const doc = {
			readyState: 'loading',
			cookie: '',
			documentElement: Object.assign(new MockEl('html'), { lang: htmlLang }),
			head: new MockEl('head'),
			body: new MockEl('body'),
			addEventListener() {},
			querySelector: () => null,
			querySelectorAll: () => [],
			getElementById: () => null
		};
		const ctx = vm.createContext({
			window: win, document: doc, location: win.location, localStorage: win.localStorage,
			navigator: { languages: navLangs, language: navLang },
			console: { log() {}, warn() {}, error() {} },
			Promise, Date, Array, Object, String, Number, RegExp, JSON, Error, URLSearchParams,
			setTimeout: win.setTimeout, clearTimeout: win.clearTimeout,
			setInterval: win.setInterval, clearInterval: win.clearInterval,
			MutationObserver: class { observe() {} disconnect() {} }
		});
		vm.runInContext(themeCode, ctx, { filename: 'ark-theme.js' });
		return win.__arkLang();
	};

	assert.equal(runTheme('auto', ['en-US', 'en'], 'en-US', ''), 'en');
	assert.equal(runTheme('', ['es-419'], 'es-419', null), 'es');
	assert.equal(runTheme('auto', ['pt-BR'], 'pt-BR', ''), 'pt');
	assert.equal(runTheme('', [], '', ''), 'pt');

	// ezsetup draft save syncs <html lang>, localStorage.ark_lang, and translates cleanly + SQM strategy clarity
	const loadedLangs = [];
	let translateCalls = 0;
	let updateCalls = 0;
	const docHtml = { lang: 'pt-br' };
	const sb = makeModuleSandbox(['src/modules/ezsetup.js'], {
		dashboardLanguage: 'pt-br',
		safe: (p, fb) => Promise.resolve(p).catch(() => fb),
		netList: () => [],
		isDualBand: () => false,
		values: cfg => (cfg && cfg.values) || {},
		net: () => ({}),
		iface: () => ({}),
		wifiConfig: () => ({ main: { ssid: 'ARKNet', key: '12345678' }, guest: {} }),
		lanBase: () => '192.168.1.',
		formatIp: () => '192.168.1.1',
		wanGateway: () => '',
		portLabel: p => p,
		kbpsToMbpsInput: v => String(Math.round(Number(v || 0) / 1000)),
		mbpsToKbps: v => String(Math.round(Number(v || 0) * 1000)),
		getActiveWanList: () => [{ iface: 'wan', label: 'WAN', domId: 'wan' }],
		isSatelliteOrAp: () => false,
		loadDashboardLanguage: async lang => { loadedLangs.push(lang); sb.ctx.dashboardLanguage = lang; },
		translateTree: () => { translateCalls++; }
	});
	sb.ctx.document.documentElement = docHtml;
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'ez-setup-status') {
			return { code: 0, stdout: JSON.stringify({ configured: false, saved: { language: 'pt-br', wan_proto: 'dhcp', main_ssid: 'ARKNet', main_key: '12345678', lan_ip: '192.168.1.1', sqm_strategy: 'calibrate_later', sqm_enabled: false }, modules: [] }) };
		}
		return { code: 0, stdout: '{}' };
	};
	const ezView = Object.assign(Object.create(sb.ctx.ezsetupMethods), {
		currentData: { interfaces: { interface: [] }, network: { values: { lan: { ipaddr: '192.168.1.1' }, wan: { proto: 'dhcp' } } }, wireless: { values: {} }, sqm: { values: {} }, equipeDashboardConfig: { values: {} } },
		capabilities: { features: {} },
		feature: () => ({}),
		showPackageInstallProgressModal() {},
		update() { updateCalls++; }
	});
	await ezView.showEzSetup();
	const setupModal = sb.modals.at(-1).root;
	const langSel = setupModal.findOne(el => el.tagName === 'SELECT' && el.children.some(opt => opt && opt.value === 'en'));
	assert.ok(langSel, 'language selector must exist in ezsetup');
	langSel.value = 'en';
	const saveDraftBtn = setupModal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar rascunho'));
	assert.ok(saveDraftBtn);
	await clickEl(saveDraftBtn);
	await flushMicrotasks();
	assert.equal(docHtml.lang, 'en');
	assert.equal(sb.localStorage.getItem('ark_lang'), 'en');
	assert.deepEqual(loadedLangs, ['en']);
	assert.ok(translateCalls >= 1 && updateCalls >= 1);

	const strategySel = setupModal.findOne(el => el.tagName === 'SELECT' && el.children.some(opt => opt && opt.value === 'calibrate_later'));
	const sqmCheck = setupModal.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox' && el.parentNode && el.parentNode.textContent.includes('7. Anti-Lag'));
	assert.ok(strategySel && sqmCheck, 'SQM strategy selector and checkbox must exist');
	strategySel.value = 'off';
	await changeEl(strategySel);
	assert.equal(sqmCheck.checked, false, 'selecting off strategy must uncheck SQM');
	sqmCheck.checked = true;
	await changeEl(sqmCheck);
	assert.equal(strategySel.value, 'manual', 're-checking SQM from off switches to manual speed entry');
});

/* =====================================================================
 * 24. Wave 1: system.js Self-Update URL, No Blind Force, & Translation
 * ===================================================================== */
await test('Wave 1: system.js fixes fallback URL, skips force on normal update, and translates errors/logs', async () => {
	const sb = makeModuleSandbox(['src/core/formatters.js', 'src/core/i18n/loader.js', 'src/modules/system.js']);
	sb.ctx.window.ARK_I18N_EN = {
		'Erro: %s': 'Error: %s',
		'Falha ao iniciar atualização': 'Failed to start update',
		'A atualização não foi concluída.': 'Update failed.'
	};
	await sb.ctx.loadDashboardLanguage('en');

	const execCalls = [];
	sb.fsApi.exec = async (_bin, args) => {
		execCalls.push(args);
		if (args[0] === 'self-update-log') {
			return { code: 0, stdout: 'TLS_CLOCK\nErro fatal: Não foi possível baixar o arquivo pkg.apk com verificação TLS válida.' };
		}
		return { code: 0, stdout: JSON.stringify({ state: 'error' }) };
	};
	const resultHost = sb.E('div', { id: 'ex-self-update-result' });
	sb.elementsById.set('ex-self-update-result', resultHost);
	const sysView = Object.assign(Object.create(sb.ctx.systemMethods), {
		capabilities: { package_manager: 'apk', profile: 'lite', actual_profile: 'lite', update: { repo: 'Despensativo/ark-router', current: '2.2.37' } }
	});

	sysView.renderSelfUpdateResult({ error: 'TLS_NO_CA', repo: 'Despensativo/ark-router', manager: 'apk', profile: 'lite' });
	assert.match(resultHost.textContent, /System CA certificates missing/, 'inline error must translate TLS_NO_CA to English');
	const dlAnchor = resultHost.findOne(el => el.tagName === 'A' && el.getAttribute('href') && el.getAttribute('href').includes('.apk'));
	assert.ok(dlAnchor, 'manual download link must render on error');
	assert.ok(dlAnchor.getAttribute('href').includes('/releases/latest/download/'), 'fallback URL must use releases/latest/download');
	assert.ok(!dlAnchor.getAttribute('href').includes('/raw/main/dist/sdk/'), 'must never point to raw/main/dist/sdk');

	sysView.openManualUpdateModal({ repo: 'Despensativo/ark-router', manager: 'apk', profile: 'lite' });
	const manualHref = sb.modals.at(-1).root.findOne(el => el.tagName === 'A' && el.getAttribute('href') && el.getAttribute('href').includes('.apk')).getAttribute('href');
	assert.ok(manualHref.includes('/releases/latest/download/'));
	assert.ok(!manualHref.includes('/raw/main/dist/sdk/'));

	// Normal version upgrade 2.2.37 -> 2.2.38 must NOT pass force
	execCalls.length = 0;
	sysView.showUpdateConfirmModal({ current: '2.2.37', latest: '2.2.38', space_ok: true, overlay_free_kb: 2048, available: true, manager: 'apk', profile: 'lite', actual_profile: 'lite' });
	const confirmUpgradeBtn = sb.modals.at(-1).root.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Confirmar e Atualizar'));
	assert.ok(confirmUpgradeBtn);
	await clickEl(confirmUpgradeBtn);
	await flushMicrotasks();
	assert.deepEqual([...execCalls[0]], ['self-update-start'], 'normal upgrade must NOT pass blind force');

	// Same version repair 2.2.38 -> 2.2.38 passes force
	execCalls.length = 0;
	sysView.showUpdateConfirmModal({ current: '2.2.38', latest: '2.2.38', space_ok: true, overlay_free_kb: 2048, available: false, manager: 'apk', profile: 'lite', actual_profile: 'lite' });
	const repairBtn = sb.modals.at(-1).root.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Reinstalar / Reparar'));
	assert.ok(repairBtn);
	await clickEl(repairBtn);
	await flushMicrotasks();
	assert.deepEqual([...execCalls[0]], ['self-update-start', 'force'], 'same-version repair passes force');

	// pollSelfUpdate translates self-update-log lines
	const liveNode = sb.E('div');
	await sysView.pollSelfUpdate(0, liveNode, null, 0);
	assert.match(liveNode.textContent, /Router clock out of sync/);
	assert.match(liveNode.textContent, /Fatal error: Could not download file pkg\.apk/);
});

/* =====================================================================
 * 25. Wave 1: render.js Cockpit SQM shortcut + SQM card CTA affordance
 * ===================================================================== */
await test('Wave 1: render.js Cockpit SQM shortcut jumps to sqm_perf/#ex-qos-section and SQM CTA is clear', async () => {
	const sb = makeModuleSandbox(['src/modules/render.js'], {
		isHubMode: () => false,
		isSatelliteOrAp: () => false
	});
	const switchCalls = [];
	const rView = Object.assign(Object.create(sb.ctx.renderMethods), {
		switchV2Panel: (panel, targetId) => switchCalls.push({ panel, targetId })
	});
	const cockpitEl = rView.renderV2CockpitStatusOverview({ dhcpConfig: { values: { lan: { ignore: '0' } } } });
	const statSqmBtn = cockpitEl.findOne(el => el.id === 'ex-v2-stat-sqm-btn');
	const jumpSqmBtn = cockpitEl.findOne(el => el.id === 'ex-v2-jump-sqm-btn');
	assert.ok(statSqmBtn && jumpSqmBtn, 'Cockpit SQM jump buttons must exist');
	assert.ok(cockpitEl.findOne(el => el.id === 'ex-v2-stat-sqm'), 'ex-v2-stat-sqm value span must remain present');
	await clickEl(statSqmBtn);
	await clickEl(jumpSqmBtn);
	assert.deepEqual(switchCalls, [
		{ panel: 'wan', targetId: 'ex-qos-section' },
		{ panel: 'wan', targetId: 'ex-qos-section' }
	]);
	const renderSrc = fs.readFileSync(path.join(REPO, 'src/modules/render.js'), 'utf8');
	assert.match(renderSrc, /_t\('Configurar Velocidade e SQM'\)/);
});

/* =====================================================================
 * 26. Wave 1: network.js editSqmLimits order, auto-arm queue, & ARM64 Hybrid Offload
 * ===================================================================== */
await test('Wave 1: network.js editSqmLimits puts WAN list first, auto-arms queue safely, and shows ARM64 hybrid toggle', async () => {
	const sb = makeModuleSandbox(['src/core/formatters.js', 'src/core/helpers.js', 'src/modules/network.js'], {
		isSatelliteOrAp: () => false,
		netList: () => [],
		iface: () => ({}),
		net: () => ({})
	});
	const savedCmds = [];
	sb.fsApi.exec = async (_bin, args) => {
		savedCmds.push(args);
		if (args[0] === 'system-hardware-sqm-audit') {
			return {
				code: 0,
				stdout: JSON.stringify({
					cpu_arch: 'aarch64',
					cpu_cores: 4,
					cpu_model: 'MediaTek Filogic 820',
					cake_mq_capable: false,
					cake_mq_active: false,
					cpu_cake_ceiling_kbps: 550000,
					hybrid_flow_offload: '0',
					upload_only_recommended: true,
					waveform_aplus_mode: true
				})
			};
		}
		return { code: 0, stdout: '{}' };
	};
	const nView = Object.assign(Object.create(sb.ctx.networkMethods), {
		currentData: {
			networkConfig: { values: { wan: { '.type': 'interface', proto: 'dhcp', device: 'eth1', ark_plan_dl_kbps: '0', ark_plan_ul_kbps: '0' } } },
			interfaces: { interface: [{ interface: 'wan', up: true, l3_device: 'eth1', device: 'eth1' }] },
			sqm: { values: { wan: { '.type': 'queue', enabled: '0', interface: 'eth1', download: '0', upload: '0' } } },
			qos: { values: {} },
			firewallConfig: { values: { cfg01: { '.type': 'defaults', flow_offloading: '0' } } }
		},
		triggerImmediateRefresh() {}
	});

	await nView.editSqmLimits();
	const modal = sb.modals.at(-1).root;

	// Verify ex-qos-wan-list comes BEFORE secondary engine/upload-only notices
	const wanList = modal.findOne(el => el.classList.contains('ex-qos-wan-list'));
	assert.ok(wanList, 'ex-qos-wan-list must exist');
	const wanListIdx = modal.children.indexOf(wanList);
	const engineIdx = modal.children.findIndex(el => el && typeof el.textContent === 'string' && el.textContent.includes('Escolha o Motor de QoS'));
	assert.ok(wanListIdx >= 0 && engineIdx > wanListIdx, 'ex-qos-wan-list must render before secondary engine banners');

	const toggleLbl = modal.findOne(el => el.classList.contains('ex-qos-edit-toggle'));
	const queueChk = toggleLbl.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');
	const planDlInput = modal.findOne(el => el.tagName === 'INPUT' && el.type === 'number' && el.parentNode && el.parentNode.textContent.includes('Plano Download'));
	const planUlInput = modal.findOne(el => el.tagName === 'INPUT' && el.type === 'number' && el.parentNode && el.parentNode.textContent.includes('Plano Upload'));
	const hybridCallout = modal.findOne(el => el.classList.contains('ex-qos-hybrid-inline-callout'));
	const hybridChk = hybridCallout.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');

	assert.equal(queueChk.checked, false, 'queue starts unchecked when enabled=0');
	assert.equal(hybridCallout.style.display, 'none', 'hybrid callout hidden when plan_dl < 550');

	// Typing 600 Mbps Download auto-arms queue toggle and reveals ARM64 Hybrid Flow Offload callout
	planDlInput.value = '600';
	await inputEl(planDlInput);
	assert.equal(queueChk.checked, true, 'entering positive speed must auto-arm unchecked WAN queue');
	assert.equal(hybridCallout.style.display, 'flex', 'ARM64 >=550 Mbps without cake_mq RSS shows hybrid callout');

	// User can still intentionally uncheck queue to disable; further speed edits must respect intentional uncheck
	queueChk.checked = false;
	await changeEl(queueChk);
	planUlInput.value = '300';
	await inputEl(planUlInput);
	assert.equal(queueChk.checked, false, 'manual uncheck must not be overridden on subsequent upload edit');

	// Re-arm, enable inline Hybrid Flow Offload switch, and save -> sends hybrid_flow_offload=auto
	queueChk.checked = true;
	await changeEl(queueChk);
	hybridChk.checked = true;
	await changeEl(hybridChk);
	const saveBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar e reiniciar SQM'));
	await clickEl(saveBtn);
	await flushMicrotasks();
	const saveCall = savedCmds.find(a => a[0] === 'sqm-save-v2');
	assert.ok(saveCall, 'sqm-save-v2 must be invoked');
	assert.ok(saveCall.includes('hybrid_flow_offload=auto'), 'sqm-save-v2 must send hybrid_flow_offload=auto when toggled inline');

	// Verify Hybrid Wi-Fi SQM selector + optional Wi-Fi download limit input
	const wifiBox = hybridCallout.findOne(el => el.classList.contains('ex-qos-hybrid-wifi-box'));
	assert.ok(wifiBox, 'ex-qos-hybrid-wifi-box must exist inside hybrid callout');
	assert.equal(wifiBox.style.display, 'grid', 'hybrid Wi-Fi box visible when hybrid offload is active');
	const wifiSel = wifiBox.findOne(el => el.tagName === 'SELECT');
	const wifiDlInput = wifiBox.findOne(el => el.tagName === 'INPUT' && el.type === 'number');
	assert.ok(wifiSel && wifiDlInput, 'hybrid Wi-Fi mode select and download input must exist');
	wifiSel.value = 'sqm';
	await changeEl(wifiSel);
	wifiDlInput.value = '650';
	await inputEl(wifiDlInput);
	savedCmds.length = 0;
	await clickEl(saveBtn);
	await flushMicrotasks();
	const saveCallWifi = savedCmds.find(a => a[0] === 'sqm-save-v2');
	assert.ok(saveCallWifi, 'second sqm-save-v2 must be invoked');
	assert.ok(saveCallWifi.includes('hybrid_wifi_mode=sqm'), 'sqm-save-v2 must send hybrid_wifi_mode=sqm');
	assert.ok(saveCallWifi.includes('hybrid_wifi_dl_kbps=650000'), 'sqm-save-v2 must send hybrid_wifi_dl_kbps=650000');

	// Verify Stock Kernel profile banner has no A/B switch
	const stockBanner = modal.findOne(el => el.classList.contains('ex-qos-kernel-profile-banner'));
	assert.ok(stockBanner && stockBanner.textContent.includes('Kernel Stock OpenWrt'), 'Stock kernel shows stock profile banner');
	assert.equal(stockBanner.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox'), null, 'Stock kernel hides A/B switch');
});

await test('Etapa 1: network.js separates ARK Custom Kernel UI (badge, native SFO note, A/B Stock toggle)', async () => {
	const sb = makeModuleSandbox(['src/core/formatters.js', 'src/core/helpers.js', 'src/modules/network.js'], {
		isSatelliteOrAp: () => false,
		netList: () => [],
		iface: () => ({}),
		net: () => ({}),
		sqmWanProfiles: () => [{
			section: 'wan1', network: 'wan', label: 'WAN1', device: 'pppoe-wan',
			wanMedia: 'ftth_pon', recLayer: 'ethernet', recOverhead: 44
		}]
	});
	const savedCmds = [];
	sb.fsApi.exec = async (_bin, args) => {
		if (args[0] === 'system-hardware-sqm-audit') {
			return {
				code: 0,
				stdout: JSON.stringify({
					cpu_arch: 'aarch64', cpu_cores: 4, cake_mq_active: true, cake_memlimit: '26214K',
					waveform_aplus_mode: true, gaming_ports_enabled: true, packet_steering_enabled: true,
					sqm_engine: 'cake', cake_ingress_mode: 'auto', cake_ingress_cutoff_mbps: 2500,
					hybrid_flow_offload: 'auto', hybrid_wifi_mode: 'fast', hybrid_wifi_dl_kbps: 0,
					ark_kernel_custom: true, ark_kernel_accel: 'auto', ark_kernel_sfo_post_ifb: true,
					ark_kernel_cake_mq_safe: true, ark_kernel_mtk_wan_tx_mq: true, ark_kernel_profile: 'ark-25.12'
				})
			};
		}
		if (args[0] === 'sqm-save-v2') {
			savedCmds.push(args);
			return { code: 0, stdout: 'ok' };
		}
		return { code: 0, stdout: '{}' };
	};
	const nView = Object.assign(Object.create(sb.ctx.networkMethods), {
		currentData: {
			networkConfig: { values: { wan: { proto: 'pppoe', device: 'eth1', ark_plan_dl_kbps: '800000', ark_plan_ul_kbps: '558000' } } },
			sqm: { values: { wan1: { enabled: '1', download: '720000', upload: '502200', interface: 'pppoe-wan', linklayer: 'ethernet', overhead: '44' } } },
			qos: { values: {} }, firewallConfig: { values: {} }
		},
		fetchData: async () => ({}),
		update: () => {}
	});

	await nView.editSqmLimits();
	const modal = sb.modals.at(-1).root;
	const kBanner = modal.findOne(el => el.classList.contains('ex-qos-kernel-profile-banner'));
	assert.ok(kBanner && kBanner.textContent.includes('ARK Turbo Kernel'), 'ARK Custom Kernel shows turbo banner');
	const kSwitch = kBanner.findOne(el => el.tagName === 'INPUT' && el.type === 'checkbox');
	assert.ok(kSwitch && kSwitch.checked === true, 'ARK Custom Kernel A/B switch starts checked (auto)');

	const hybridCallout = modal.findOne(el => el.classList.contains('ex-qos-hybrid-inline-callout'));
	const arkNote = hybridCallout.findOne(el => el.classList.contains('ex-qos-hybrid-ark-kernel-note'));
	const wifiBox = hybridCallout.findOne(el => el.classList.contains('ex-qos-hybrid-wifi-box'));
	assert.equal(arkNote.style.display, 'block', 'Native SFO post-IFB note visible on ARK Kernel');
	assert.equal(wifiBox.style.display, 'none', 'Redundant Hybrid Wi-Fi selector hidden under native SFO post-IFB');

	// Toggle A/B switch OFF -> switches banner to Stock Compatibility Mode, reveals Hybrid Wi-Fi box, sends ark_kernel_accel=off
	kSwitch.checked = false;
	await changeEl(kSwitch);
	assert.ok(kBanner.textContent.includes('Modo Compatibilidade Stock'), 'Paused banner updates immediately');
	assert.equal(arkNote.style.display, 'none', 'Native SFO note hides in Stock A/B mode');
	assert.equal(wifiBox.style.display, 'grid', 'Hybrid Wi-Fi selector reappears in Stock A/B mode');

	const saveBtn = modal.findOne(el => el.tagName === 'BUTTON' && el.textContent.includes('Salvar e reiniciar SQM'));
	await clickEl(saveBtn);
	await flushMicrotasks();
	const saveCall = savedCmds.find(a => a[0] === 'sqm-save-v2');
	assert.ok(saveCall && saveCall.includes('ark_kernel_accel=off'), 'sqm-save-v2 must send ark_kernel_accel=off');
});

await test('ARK Kernel hero chip, per-core CPU tiles and System Info modal render custom kernel badge', async () => {
	const sb = makeModuleSandbox(['src/core/formatters.js', 'src/core/helpers.js', 'src/modules/system.js'], {
		isSatelliteOrAp: () => false
	});
	const makeView = (hwInfo) => Object.assign(
		Object.create(sb.ctx.systemMethods),
		{
			board: { model: 'Acer Predator W6x', kernel: '6.12.112', release: { description: 'OpenWrt 25.12.6' } },
			capabilities: { profile: 'full', actual_profile: 'full', features: {}, update: { current: '2.2.41' }, hardware: {} },
			feature: () => ({}),
			currentData: {
				hardwareInfo: hwInfo,
				system: { uptime: 3600, load: [16384, 16384, 16384], memory: { total: 1024 * 1024 * 1024, free: 512 * 1024 * 1024 } },
				perfStatus: {}
			}
		}
	);
	const customHw = {
		model: 'Acer Predator W6x', board: 'acer,predator-w6x-stock', target: 'mediatek/filogic',
		release: 'OpenWrt 25.12.6', kernel: '6.12.112',
		cpu: { cores: 4, arch: 'aarch64', arch_desc: 'ARM64', model: 'MT7986AV', freq_mhz: 2000, freq_str: '2.0 GHz', usage_pct: 28, per_core: [31, 22, 6, 44] },
		memory: { total_kb: 1048576, free_kb: 524288, avail_kb: 786432, cached_kb: 131072, buffers_kb: 32768, total_mb: 1024, avail_mb: 768 },
		storage: { flash_type: 'NAND Flash (UBI)', overlay_total_kb: 55000, overlay_avail_kb: 52000, overlay_avail_mb: 51, tmp_total_kb: 512000, tmp_avail_kb: 500000, tmp_avail_mb: 488 },
		thermal_sensors: [],
		firewall: { engine: 'fw4', desc: 'Moderno (nftables puro)' },
		ark_kernel: { custom: true, accel: 'auto', profile: 'ark-25.12', cake_mq_safe: true, sfo_post_ifb: true, pppoe_rcu: true, mtk_wan_tx_mq: true, mtk_wan_tx_queues: 4, direct_xmit: true }
	};
	const view = makeView(customHw);
	view.showHardwareModal();
	const hwModal = sb.modals.at(-1).root;
	assert.ok(hwModal.textContent.includes('ARK KERNEL'), 'System modal displays ARK KERNEL badge');
	assert.ok(hwModal.textContent.includes('Acelerações do Kernel ARK'), 'System modal displays ARK Kernel Accelerations row');
	assert.ok(hwModal.textContent.includes('cake_mq (701-03)') && hwModal.textContent.includes('IFB Direct-Xmit') && hwModal.textContent.includes('4× WAN TX MQ'), 'System modal lists active kernel modules');
	assert.ok(hwModal.textContent.includes('CPU0: 31%') && hwModal.textContent.includes('CPU3: 44%'), 'System modal lists per-core CPU percentages');

	// Verify paused Stock A/B state renders STOCK A/B badge
	const pausedView = makeView(Object.assign({}, customHw, { ark_kernel: Object.assign({}, customHw.ark_kernel, { accel: 'off' }) }));
	pausedView.showHardwareModal();
	const pausedModal = sb.modals.at(-1).root;
	assert.ok(pausedModal.textContent.includes('STOCK A/B') && pausedModal.textContent.includes('Modo Compatibilidade Stock A/B'), 'Paused ARK kernel shows STOCK A/B badge in System modal');

	// Verify Stock OpenWrt hides ARK Kernel rows
	const stockView = makeView(Object.assign({}, customHw, { ark_kernel: { custom: false, accel: 'auto' } }));
	stockView.showHardwareModal();
	const stockModal = sb.modals.at(-1).root;
	assert.ok(!stockModal.textContent.includes('ARK KERNEL') && !stockModal.textContent.includes('Acelerações do Kernel ARK'), 'Stock OpenWrt hides ARK kernel badge and row');
});

console.log(`\nSummary: ${passed} passed, ${failed} failed`);
if (failed > 0) process.exit(1);
