'use strict';
'require view';
'require dom';
'require rpc';
'require poll';
'require fs';
'require ui';

const callTmBoard = rpc.declare({ object: 'system', method: 'board' });
const callTmInterfaceDump = rpc.declare({ object: 'network.interface', method: 'dump' });
const callTmWirelessStatus = rpc.declare({ object: 'network.wireless', method: 'status', expect: { '': {} } });
const callTmHostHints = rpc.declare({ object: 'luci-rpc', method: 'getHostHints', expect: { '': {} } });
const callTmDHCPLeases = rpc.declare({ object: 'luci-rpc', method: 'getDHCPLeases', expect: { '': {} } });
const callTmAssocList = rpc.declare({ object: 'iwinfo', method: 'assoclist', params: [ 'device' ], expect: { '': {} } });
const callTmUciGet = rpc.declare({ object: 'uci', method: 'get', params: [ 'config' ], expect: { '': {} } });

function tmSafe(promise, fallback) {
	return Promise.resolve(promise).catch(function() { return fallback; });
}

function _tLookup(dict, key) {
	if (!dict || key == null || !Object.prototype.hasOwnProperty.call(dict, key)) return undefined;
	const v = dict[key];
	return (typeof v === 'string' && v) ? v : undefined;
}

function _t(text) {
	const s = String(text == null ? '' : text);
	const lang = (typeof window !== 'undefined' && window.dashboardLanguage) || 'pt-br';
	if (lang === 'pt-br' || !s) return s;
	const dict = (lang === 'en') ? (typeof window !== 'undefined' && window.ARK_I18N_EN) : (lang === 'es' ? (typeof window !== 'undefined' && window.ARK_I18N_ES) : null);
	if (!dict) return s;

	const leadMatch = s.match(/^\s*/);
	const trailMatch = s.match(/\s*$/);
	const lead = leadMatch ? leadMatch[0] : '';
	const trail = trailMatch ? trailMatch[0] : '';
	const trimmed = s.slice(lead.length, s.length - (trail ? trail.length : 0));
	if (!trimmed) return s;

	const iconMatch = trimmed.match(/^((?:[\uD800-\uDBFF][\uDC00-\uDFFF]|\uFE0F|[\u2000-\u3300]|\uD83C[\uDF00-\uDFFF]|\uD83D[\uDC00-\uDE4F]|\uD83E[\uDD00-\uDDFF]|[\u2600-\u27BF]|●|↓|↑)\s*)+/);
	const iconPrefix = iconMatch ? iconMatch[0] : '';
	const coreText = iconPrefix ? trimmed.slice(iconPrefix.length) : trimmed;
	const normTrimmed = trimmed.replace(/\u2011/g, '-');
	const normCore = coreText.replace(/\u2011/g, '-');

	let hit;
	if ((hit = _tLookup(dict, s))) return hit;
	if ((hit = _tLookup(dict, trimmed))) return lead + hit + trail;
	if ((hit = _tLookup(dict, normTrimmed))) return lead + hit + trail;
	if (iconPrefix && (hit = _tLookup(dict, coreText))) return lead + iconPrefix + hit + trail;
	if (iconPrefix && (hit = _tLookup(dict, normCore))) return lead + iconPrefix + hit + trail;
	return s;
}

function tmLoadCss() {
	if (typeof document === 'undefined') return;
	const head = document.head || document.querySelector('head') || document.documentElement;
	if (!head || document.querySelector('link[href*="equipe-dashboard/telemetry.css"]')) return;
	const ver = (typeof window !== 'undefined' && window.ARK_ASSET_REV) ? window.ARK_ASSET_REV : '2.2.46';
	const href = ((typeof L !== 'undefined' && L.resource) ? L.resource('view/equipe-dashboard/telemetry.css') : '/luci-static/resources/view/equipe-dashboard/telemetry.css') + '?v=' + ver;
	const link = document.createElement('link');
	link.rel = 'stylesheet';
	link.type = 'text/css';
	link.href = href;
	head.appendChild(link);
}

function tmLoadLanguage(lang) {
	if (typeof window === 'undefined') return Promise.resolve();
	const normalized = (lang === 'en' || lang === 'es') ? lang : 'pt-br';
	window.dashboardLanguage = normalized;
	if (normalized === 'pt-br') return Promise.resolve();
	if (normalized === 'en' && window.ARK_I18N_EN && Object.keys(window.ARK_I18N_EN).length > 0) return Promise.resolve();
	if (normalized === 'es' && window.ARK_I18N_ES && Object.keys(window.ARK_I18N_ES).length > 0) return Promise.resolve();
	if (typeof document === 'undefined') return Promise.resolve();
	return new Promise(function(resolve) {
		const s = document.createElement('script');
		const ver = window.ARK_ASSET_REV || window.ARK_BUILD_VERSION || '2.2.46';
		const srcBase = (typeof L !== 'undefined' && L.resource) ? L.resource('view/equipe-dashboard/i18n.' + normalized + '.js') : ('/luci-static/resources/view/equipe-dashboard/i18n.' + normalized + '.js');
		s.type = 'text/javascript';
		s.src = srcBase + '?v=' + ver;
		s.onload = function() { resolve(); };
		s.onerror = function() { resolve(); };
		(document.head || document.documentElement).appendChild(s);
	});
}

function tmFormatBps(bps) {
	const v = Math.max(0, Number(bps) || 0);
	if (v >= 1e9) return (v / 1e9).toFixed(2) + ' Gbps';
	if (v >= 1e6) return (v / 1e6).toFixed(1) + ' Mbps';
	if (v >= 1e3) return (v / 1e3).toFixed(0) + ' Kbps';
	return v.toFixed(0) + ' bps';
}

function tmFormatBytes(bytes) {
	const b = Math.max(0, Number(bytes) || 0);
	if (b >= 1099511627776) return (b / 1099511627776).toFixed(2) + ' TB';
	if (b >= 1073741824) return (b / 1073741824).toFixed(2) + ' GB';
	if (b >= 1048576) return (b / 1048576).toFixed(1) + ' MB';
	if (b >= 1024) return (b / 1024).toFixed(0) + ' KB';
	return b.toFixed(0) + ' B';
}

function tmFormatKb(kb) {
	const v = Math.max(0, Number(kb) || 0);
	if (v >= 1048576) return (v / 1048576).toFixed(2) + ' GB';
	if (v >= 1024) return (v / 1024).toFixed(1) + ' MB';
	return v.toFixed(0) + ' KB';
}

function tmFormatPps(pps) {
	const v = Math.max(0, Number(pps) || 0);
	if (v >= 1e6) return (v / 1e6).toFixed(2) + ' Mpps';
	if (v >= 1e3) return (v / 1e3).toFixed(1) + ' kpps';
	return Math.round(v) + ' pps';
}

function tmFormatUptime(sec) {
	const s = Math.max(0, Math.floor(Number(sec) || 0));
	const d = Math.floor(s / 86400);
	const h = Math.floor((s % 86400) / 3600);
	const m = Math.floor((s % 3600) / 60);
	if (d > 0) return d + 'd ' + h + 'h ' + m + 'm';
	if (h > 0) return h + 'h ' + m + 'm';
	return m + 'm ' + (s % 60) + 's';
}

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	_parseProcUptime: function(raw) {
		const parts = String(raw || '').trim().split(/\s+/);
		const u = parseFloat(parts[0]);
		const idle = parseFloat(parts[1]);
		return {
			uptimeSec: isFinite(u) && u >= 0 ? u : 0,
			idleSec: isFinite(idle) && idle >= 0 ? idle : 0
		};
	},

	_parseProcLoadavg: function(raw) {
		const parts = String(raw || '').trim().split(/\s+/);
		const l1 = parseFloat(parts[0]);
		const l5 = parseFloat(parts[1]);
		const l15 = parseFloat(parts[2]);
		const tasks = String(parts[3] || '0/0').split('/');
		return {
			l1: isFinite(l1) ? l1 : 0,
			l5: isFinite(l5) ? l5 : 0,
			l15: isFinite(l15) ? l15 : 0,
			running: parseInt(tasks[0], 10) || 0,
			totalTasks: parseInt(tasks[1], 10) || 0
		};
	},

	_parseProcStat: function(raw) {
		const lines = String(raw || '').split(/\r?\n/);
		let total = null;
		const cores = [];
		for (let i = 0; i < lines.length; i++) {
			const line = lines[i].trim();
			if (!line) continue;
			const m = /^(cpu(\d+)?)\s+(.+)$/.exec(line);
			if (!m) continue;
			const nums = m[3].trim().split(/\s+/).map(function(x) { return parseInt(x, 10) || 0; });
			const user = nums[0] || 0;
			const nice = nums[1] || 0;
			const system = nums[2] || 0;
			const idle = nums[3] || 0;
			const iowait = nums[4] || 0;
			const irq = nums[5] || 0;
			const softirq = nums[6] || 0;
			const steal = nums[7] || 0;
			const sum = user + nice + system + idle + iowait + irq + softirq + steal;
			const entry = {
				name: m[1],
				coreIdx: m[2] != null ? parseInt(m[2], 10) : -1,
				user: user + nice,
				system: system,
				idleAll: idle + iowait,
				irqAll: irq + softirq,
				steal: steal,
				total: sum
			};
			if (m[2] == null) {
				total = entry;
			} else {
				cores[entry.coreIdx] = entry;
			}
		}
		return {
			total: total,
			cores: cores.filter(Boolean)
		};
	},

	_calcCpuDelta: function(prevEntry, currEntry) {
		if (!prevEntry || !currEntry) {
			return { usedPct: 0, sirqPct: 0, sysPct: 0, userPct: 0, appPct: 0 };
		}
		const dt = currEntry.total - prevEntry.total;
		if (dt <= 0) {
			return { usedPct: 0, sirqPct: 0, sysPct: 0, userPct: 0, appPct: 0 };
		}
		const dIdle = Math.max(0, currEntry.idleAll - prevEntry.idleAll);
		const dIrq = Math.max(0, currEntry.irqAll - prevEntry.irqAll);
		const dSys = Math.max(0, currEntry.system - prevEntry.system);
		const usedPct = Math.min(100, Math.max(0, ((dt - dIdle) * 100) / dt));
		const sirqPct = Math.min(usedPct, Math.max(0, (dIrq * 100) / dt));
		const sysPct = Math.min(usedPct, Math.max(0, (dSys * 100) / dt));
		const appPct = Math.max(0, usedPct - sirqPct);
		const userPct = Math.max(0, usedPct - sirqPct - sysPct);
		return {
			usedPct: usedPct,
			sirqPct: sirqPct,
			sysPct: sysPct,
			userPct: userPct,
			appPct: appPct
		};
	},

	_calcCpuStats: function(prevStat, currStat) {
		if (!currStat) return { total: { usedPct: 0, sirqPct: 0, sysPct: 0, userPct: 0, appPct: 0 }, cores: [], bottleneckCore: null };
		const total = this._calcCpuDelta(prevStat && prevStat.total, currStat.total);
		const prevByIdx = {};
		if (prevStat && Array.isArray(prevStat.cores)) {
			prevStat.cores.forEach(function(c) { prevByIdx[c.coreIdx] = c; });
		}
		const cores = (currStat.cores || []).map(function(c) {
			const d = this._calcCpuDelta(prevByIdx[c.coreIdx], c);
			return Object.assign({ coreIdx: c.coreIdx, name: c.name }, d);
		}, this);
		let bottleneckCore = null;
		if (cores.length >= 2) {
			let maxIdx = 0;
			for (let i = 1; i < cores.length; i++) {
				if (cores[i].sirqPct > cores[maxIdx].sirqPct) maxIdx = i;
			}
			let otherSum = 0;
			for (let j = 0; j < cores.length; j++) {
				if (j !== maxIdx) otherSum += cores[j].sirqPct;
			}
			const otherAvg = otherSum / (cores.length - 1);
			if (cores[maxIdx].sirqPct >= 75 && otherAvg <= 35) {
				bottleneckCore = cores[maxIdx].coreIdx;
			}
		}
		return { total: total, cores: cores, bottleneckCore: bottleneckCore };
	},

	_parseProcMeminfo: function(raw) {
		const map = {};
		String(raw || '').split(/\r?\n/).forEach(function(line) {
			const m = /^([A-Za-z0-9_()]+):\s+(\d+)/.exec(line.trim());
			if (m) map[m[1]] = parseInt(m[2], 10) || 0;
		});
		const totalKb = map.MemTotal || 0;
		const freeKb = map.MemFree || 0;
		const buffersKb = map.Buffers || 0;
		const rawCached = map.Cached || 0;
		const reclaimKb = map.SReclaimable || 0;
		const shmemKb = map.Shmem || 0;
		const cachedKb = Math.max(0, rawCached + reclaimKb - shmemKb);
		const availKb = (map.MemAvailable && map.MemAvailable > 0) ? map.MemAvailable : (freeKb + buffersKb + rawCached);
		const usedRealKb = Math.max(0, totalKb - availKb);
		const cacheReclaimKb = Math.max(0, buffersKb + cachedKb);
		const swapTotalKb = map.SwapTotal || 0;
		const swapFreeKb = map.SwapFree || 0;
		const swapUsedKb = Math.max(0, swapTotalKb - swapFreeKb);
		const usedPct = totalKb > 0 ? Math.min(100, (usedRealKb * 100) / totalKb) : 0;
		return {
			totalKb: totalKb,
			freeKb: freeKb,
			availKb: availKb,
			buffersKb: buffersKb,
			cachedKb: cachedKb,
			usedRealKb: usedRealKb,
			cacheReclaimKb: cacheReclaimKb,
			swapTotalKb: swapTotalKb,
			swapFreeKb: swapFreeKb,
			swapUsedKb: swapUsedKb,
			usedPct: usedPct
		};
	},

	_parseProcNetDev: function(raw) {
		const out = {};
		String(raw || '').split(/\r?\n/).forEach(function(line) {
			const idx = line.indexOf(':');
			if (idx <= 0) return;
			const dev = line.slice(0, idx).trim();
			if (!dev || dev === 'lo') return;
			const cols = line.slice(idx + 1).trim().split(/\s+/).map(function(x) { return Number(x) || 0; });
			if (cols.length < 16) return;
			out[dev] = {
				rxBytes: cols[0],
				rxPackets: cols[1],
				rxErrs: cols[2],
				rxDrop: cols[3],
				txBytes: cols[8],
				txPackets: cols[9],
				txErrs: cols[10],
				txDrop: cols[11]
			};
		});
		return out;
	},

	_computeNetRates: function(prevNet, currNet, dtSec) {
		const out = {};
		const validDt = isFinite(dtSec) && dtSec > 0.05 && dtSec <= 60;
		Object.keys(currNet || {}).forEach(function(dev) {
			const c = currNet[dev];
			const p = prevNet && prevNet[dev];
			let rxBps = 0, txBps = 0, rxPps = 0, txPps = 0, rxDropDelta = 0, txDropDelta = 0;
			if (validDt && p) {
				const dRx = c.rxBytes >= p.rxBytes ? (c.rxBytes - p.rxBytes) : 0;
				const dTx = c.txBytes >= p.txBytes ? (c.txBytes - p.txBytes) : 0;
				const dRxP = c.rxPackets >= p.rxPackets ? (c.rxPackets - p.rxPackets) : 0;
				const dTxP = c.txPackets >= p.txPackets ? (c.txPackets - p.txPackets) : 0;
				rxDropDelta = c.rxDrop >= p.rxDrop ? (c.rxDrop - p.rxDrop) : 0;
				txDropDelta = c.txDrop >= p.txDrop ? (c.txDrop - p.txDrop) : 0;
				const rawRxBps = (dRx * 8) / dtSec;
				const rawTxBps = (dTx * 8) / dtSec;
				rxBps = rawRxBps <= 1e11 ? rawRxBps : 0;
				txBps = rawTxBps <= 1e11 ? rawTxBps : 0;
				rxPps = dRxP / dtSec;
				txPps = dTxP / dtSec;
			}
			out[dev] = {
				dev: dev,
				rxBps: rxBps,
				txBps: txBps,
				rxPps: rxPps,
				txPps: txPps,
				rxDropDelta: rxDropDelta,
				txDropDelta: txDropDelta,
				rxBytes: c.rxBytes,
				txBytes: c.txBytes,
				rxDrop: c.rxDrop,
				txDrop: c.txDrop,
				rxErrs: c.rxErrs,
				txErrs: c.txErrs
			};
		});
		return out;
	},

	_resolveWanTopology: function(interfacesDump, networkUci, apUplink) {
		const ifaces = (interfacesDump && Array.isArray(interfacesDump.interface)) ? interfacesDump.interface : [];
		const netVals = (networkUci && networkUci.values) ? networkUci.values : {};
		const wans = [];
		const physCount = {};
		const liveByName = {};
		ifaces.forEach(function(item) {
			if (item && item.interface) liveByName[item.interface] = item;
		});
		Object.keys(netVals).forEach(function(key) {
			const cfg = netVals[key];
			if (!cfg || cfg['.type'] !== 'interface') return;
			if (!/^(?:wan|wwan|modem)([0-9]+)?$/.test(key) || key === 'wan6' || key === 'wwan6' || /_6$/.test(key)) return;
			if (!cfg.proto || cfg.proto === 'none' || cfg.proto === 'dhcpv6') return;
			const live = liveByName[key] || {};
			const logicalDev = live.l3_device || live.device || cfg.device || cfg.ifname || key;
			const physicalDev = cfg.device || cfg.ifname || live.device || logicalDev;
			physCount[physicalDev] = (physCount[physicalDev] || 0) + 1;
			wans.push({
				iface: key,
				up: !!live.up,
				proto: cfg.proto,
				logicalDev: logicalDev,
				physicalDev: physicalDev
			});
		});
		wans.sort(function(a, b) {
			return a.iface.localeCompare(b.iface, undefined, { numeric: true, sensitivity: 'base' });
		});
		wans.forEach(function(w) {
			w.exclusivePhys = (w.physicalDev !== w.logicalDev) && (physCount[w.physicalDev] === 1);
		});
		let lanDev = 'br-lan';
		if (liveByName.lan) {
			lanDev = liveByName.lan.l3_device || liveByName.lan.device || 'br-lan';
		}
		return {
			wans: wans,
			lanDev: lanDev,
			apUplink: apUplink || lanDev
		};
	},

	_resolveWanRates: function(ratesByDev, wanTopo) {
		let totalDownBps = 0, totalUpBps = 0, totalRxPps = 0, totalTxPps = 0;
		const perWan = [];
		const wans = (wanTopo && wanTopo.wans) || [];
		if (wans.length > 0) {
			wans.forEach(function(w) {
				const logR = (ratesByDev && ratesByDev[w.logicalDev]) || null;
				const phyR = (w.exclusivePhys && ratesByDev && ratesByDev[w.physicalDev]) || null;
				const rxBps = Math.max(logR ? logR.rxBps : 0, phyR ? phyR.rxBps : 0);
				const txBps = Math.max(logR ? logR.txBps : 0, phyR ? phyR.txBps : 0);
				const rxPps = Math.max(logR ? logR.rxPps : 0, phyR ? phyR.rxPps : 0);
				const txPps = Math.max(logR ? logR.txPps : 0, phyR ? phyR.txPps : 0);
				totalDownBps += rxBps;
				totalUpBps += txBps;
				totalRxPps += rxPps;
				totalTxPps += txPps;
				perWan.push({
					iface: w.iface,
					dev: w.logicalDev,
					physicalDev: w.physicalDev,
					up: w.up,
					rxBps: rxBps,
					txBps: txBps,
					rxPps: rxPps,
					txPps: txPps,
					offloadBypassed: !!(phyR && logR && (phyR.rxBps > (logR.rxBps * 1.2 + 100000)))
				});
			});
		} else {
			const uplink = (wanTopo && (wanTopo.apUplink || wanTopo.lanDev)) || 'br-lan';
			const r = (ratesByDev && ratesByDev[uplink]) || { rxBps: 0, txBps: 0, rxPps: 0, txPps: 0 };
			totalDownBps = r.rxBps;
			totalUpBps = r.txBps;
			totalRxPps = r.rxPps;
			totalTxPps = r.txPps;
		}
		return {
			totalDownBps: totalDownBps,
			totalUpBps: totalUpBps,
			totalRxPps: totalRxPps,
			totalTxPps: totalTxPps,
			perWan: perWan
		};
	},

	_resolveWifiRadios: function(wirelessStatus, wirelessUci) {
		const ws = wirelessStatus || {};
		const wVals = (wirelessUci && wirelessUci.values) ? wirelessUci.values : {};
		const radios = [];
		Object.keys(ws).sort().forEach(function(radioKey) {
			const r = ws[radioKey] || {};
			const cfg = r.config || wVals[radioKey] || {};
			const rawBand = String(cfg.band || '').toLowerCase();
			const ch = Number(cfg.channel) || 0;
			let band = rawBand;
			if (!band) {
				if (ch >= 1 && ch <= 14) band = '2g';
				else if (ch >= 32 && ch <= 177) band = '5g';
				else if (ch > 0) band = '6g';
			}
			const bandLabel = (band === '6g') ? '6 GHz' : (band === '5g' || band === '5') ? '5 GHz' : '2.4 GHz';
			const ifaces = Array.isArray(r.interfaces) ? r.interfaces : [];
			const apIfs = [];
			ifaces.forEach(function(ifaceObj) {
				if (!ifaceObj || !ifaceObj.ifname) return;
				const icfg = ifaceObj.config || {};
				if (icfg.mode && icfg.mode !== 'ap') return;
				apIfs.push({
					ifname: ifaceObj.ifname,
					ssid: icfg.ssid || ifaceObj.ifname,
					isGuest: /guest|visit/i.test(String(ifaceObj.section || icfg.network || icfg.ssid || ''))
				});
			});
			radios.push({
				radio: radioKey,
				up: !!r.up,
				band: band || '2g',
				bandLabel: bandLabel,
				channel: cfg.channel || 'auto',
				htmode: cfg.htmode || '',
				ifnames: apIfs
			});
		});
		return radios;
	},

	_isEconomicHardware: function(hwInfo, memInfo) {
		const cpu = (hwInfo && hwInfo.cpu) || {};
		const silicon = (hwInfo && hwInfo.silicon) || {};
		const memMb = ((memInfo && memInfo.totalKb) || (hwInfo && hwInfo.memory && hwInfo.memory.total_kb) || 0) / 1024;
		if (cpu.cores === 1) return true;
		if (cpu.arch && cpu.arch.indexOf('mips') >= 0) return true;
		if (silicon.class === 'mips_legacy') return true;
		if (cpu.freq_mhz && cpu.freq_mhz < 1000) return true;
		if (memMb > 0 && memMb <= 140) return true;
		return false;
	},

	_shouldPauseForIdle: function(idleMs, nocMode) {
		if (nocMode) return 'active';
		if (idleMs >= 1200000) return 'idle_paused';
		if (idleMs >= 300000) return 'idle_slow';
		return 'active';
	},

	_buildMacHostMap: function(hostHints, dhcpLeases) {
		const map = {};
		const hints = hostHints || {};
		Object.keys(hints).forEach(function(mac) {
			const h = hints[mac];
			if (h && h.name) map[String(mac).toUpperCase()] = h.name;
		});
		const leases = (dhcpLeases && Array.isArray(dhcpLeases.dhcp_leases)) ? dhcpLeases.dhcp_leases : [];
		leases.forEach(function(l) {
			if (l && l.macaddr && l.hostname && !map[String(l.macaddr).toUpperCase()]) {
				map[String(l.macaddr).toUpperCase()] = l.hostname;
			}
		});
		return map;
	},

	load: function() {
		tmLoadCss();
		return Promise.all([
			tmSafe(callTmBoard(), {}),
			tmSafe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-hardware-info' ]), {}),
			tmSafe(callTmInterfaceDump(), { interface: [] }),
			tmSafe(callTmWirelessStatus(), {}),
			tmSafe(callTmUciGet('network'), { values: {} }),
			tmSafe(callTmUciGet('wireless'), { values: {} }),
			tmSafe(callTmUciGet('equipe_dashboard'), { values: {} }),
			tmSafe(callTmUciGet('sqm'), { values: {} }),
			tmSafe(callTmHostHints(), {}),
			tmSafe(callTmDHCPLeases(), { dhcp_leases: [] }),
			tmSafe(fs.read('/proc/sys/net/netfilter/nf_conntrack_max'), '16384'),
			tmSafe(fs.read('/proc/uptime'), '0 0'),
			tmSafe(fs.read('/proc/stat'), ''),
			tmSafe(fs.read('/proc/meminfo'), ''),
			tmSafe(fs.read('/proc/loadavg'), '0 0 0 0/0'),
			tmSafe(fs.read('/proc/net/dev'), ''),
			tmSafe(fs.read('/proc/sys/net/netfilter/nf_conntrack_count'), '0'),
			tmSafe(fs.read('/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq'), ''),
			tmSafe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-processes-telemetry' ]), {})
		]).then(function(res) {
			const eqCfg = (res[6] && res[6].values) || {};
			const rawCfgLang = (eqCfg.main && eqCfg.main.language) ? String(eqCfg.main.language).trim().toLowerCase().replace(/_/g, '-') : '';
			const normCfgLang = (rawCfgLang && rawCfgLang !== 'auto')
				? (rawCfgLang.indexOf('en') === 0 ? 'en' : (rawCfgLang.indexOf('es') === 0 ? 'es' : (rawCfgLang.indexOf('pt') === 0 ? 'pt-br' : '')))
				: '';
			let docLang = '';
			if (typeof document !== 'undefined' && document.documentElement && document.documentElement.lang) {
				const rawDoc = String(document.documentElement.lang).trim().toLowerCase().replace(/_/g, '-');
				if (rawDoc.indexOf('en') === 0) docLang = 'en';
				else if (rawDoc.indexOf('es') === 0) docLang = 'es';
				else if (rawDoc.indexOf('pt') === 0) docLang = 'pt-br';
			}
			const baseLang = normCfgLang || 'pt-br';
			const normLang = (docLang && docLang !== baseLang) ? docLang : baseLang;
			return tmLoadLanguage(normLang).then(function() {
				let hwInfo = {};
				try { hwInfo = JSON.parse((res[1] && res[1].stdout) || '{}'); } catch(e) {}
				return {
					board: res[0] || {},
					hwInfo: hwInfo,
					interfaces: res[2] || { interface: [] },
					wirelessStatus: res[3] || {},
					networkUci: res[4] || { values: {} },
					wirelessUci: res[5] || { values: {} },
					eqUci: res[6] || { values: {} },
					sqmUci: res[7] || { values: {} },
					hostHints: res[8] || {},
					dhcpLeases: res[9] || { dhcp_leases: [] },
					conntrackMax: parseInt(String(res[10] || '16384').trim(), 10) || 16384,
					uptimeRaw: res[11] || '0 0',
					statRaw: res[12] || '',
					memRaw: res[13] || '',
					loadRaw: res[14] || '0 0 0 0/0',
					netDevRaw: res[15] || '',
					conntrackCount: parseInt(String(res[16] || '0').trim(), 10) || 0,
					cpu0FreqRaw: String(res[17] || '').trim(),
					procRaw: (res[18] && res[18].stdout) || ''
				};
			});
		});
	},

	_drawSparkChart: function(canvas, seriesList, fixedMax, formatValFn) {
		if (!canvas || typeof canvas.getContext !== 'function') return;
		const cssW = canvas.clientWidth || (canvas.parentElement && canvas.parentElement.clientWidth) || 320;
		const cssH = canvas.clientHeight || 150;
		if (cssW <= 0 || cssH <= 0) return;
		const dpr = Math.min(2, (typeof window !== 'undefined' && window.devicePixelRatio) || 1);
		const targetW = Math.round(cssW * dpr);
		const targetH = Math.round(cssH * dpr);
		if (canvas.width !== targetW || canvas.height !== targetH) {
			canvas.width = targetW;
			canvas.height = targetH;
		}
		const ctx = canvas.getContext('2d');
		ctx.save();
		ctx.scale(dpr, dpr);
		ctx.clearRect(0, 0, cssW, cssH);

		const padL = 8, padR = 8, padT = 18, padB = 14;
		const plotW = Math.max(10, cssW - padL - padR);
		const plotH = Math.max(10, cssH - padT - padB);

		let maxVal = fixedMax || 0;
		if (!fixedMax) {
			seriesList.forEach(function(s) {
				(s.data || []).forEach(function(v) {
					if (v > maxVal) maxVal = v;
				});
			});
			maxVal = Math.max(100000, maxVal * 1.15);
		}

		ctx.strokeStyle = 'rgba(148, 163, 184, 0.14)';
		ctx.lineWidth = 1;
		for (let g = 0; g <= 3; g++) {
			const gy = padT + (plotH * g) / 3;
			ctx.beginPath();
			ctx.moveTo(padL, gy);
			ctx.lineTo(cssW - padR, gy);
			ctx.stroke();
		}

		ctx.fillStyle = '#94a3b8';
		ctx.font = '600 10px -apple-system, BlinkMacSystemFont, sans-serif';
		ctx.textAlign = 'right';
		ctx.fillText(formatValFn ? formatValFn(maxVal) : String(Math.round(maxVal)), cssW - padR, 12);

		seriesList.forEach(function(s) {
			const arr = s.data || [];
			if (arr.length < 2) return;
			const maxPts = s.capacity || 60;
			const stepX = plotW / Math.max(1, maxPts - 1);
			const startX = padL + (maxPts - arr.length) * stepX;

			ctx.beginPath();
			for (let i = 0; i < arr.length; i++) {
				const x = startX + i * stepX;
				const ratio = Math.min(1, Math.max(0, arr[i] / maxVal));
				const y = padT + plotH - ratio * plotH;
				if (i === 0) ctx.moveTo(x, y);
				else ctx.lineTo(x, y);
			}
			ctx.strokeStyle = s.color;
			ctx.lineWidth = 2;
			ctx.lineJoin = 'round';
			ctx.stroke();

			if (s.fill) {
				ctx.lineTo(startX + (arr.length - 1) * stepX, padT + plotH);
				ctx.lineTo(startX, padT + plotH);
				ctx.closePath();
				ctx.fillStyle = s.fill;
				ctx.fill();
			}
		});
		ctx.restore();
	},

	_pushRing: function(arr, val, maxLen) {
		arr.push(val);
		if (arr.length > (maxLen || 60)) arr.shift();
	},

	_getSelectedRateSeries: function(historyItem) {
		const target = this._netScope || 'wan_all';
		if (target === 'wan_all') return { down: historyItem.wanDown, up: historyItem.wanUp };
		if (target === 'lan') return historyItem.byDev[this._wanTopo.lanDev] || { down: 0, up: 0 };
		if (target.indexOf('wan:') === 0) {
			const wName = target.slice(4);
			return historyItem.byWan[wName] || { down: 0, up: 0 };
		}
		return historyItem.byDev[target] || { down: 0, up: 0 };
	},

	_redrawNetChart: function() {
		const dHist = [], uHist = [];
		let peakDown = 0, peakUp = 0;
		for (let i = 0; i < this._histNet.length; i++) {
			const pt = this._getSelectedRateSeries(this._histNet[i]);
			dHist.push(pt.down || 0);
			uHist.push(pt.up || 0);
			if (pt.down > peakDown) peakDown = pt.down;
			if (pt.up > peakUp) peakUp = pt.up;
		}
		this._drawSparkChart(this._dom.netCanvas, [
			{ data: dHist, color: '#38bdf8', fill: 'rgba(56, 189, 248, 0.14)', capacity: 60 },
			{ data: uHist, color: '#34d399', fill: 'rgba(52, 211, 153, 0.10)', capacity: 60 }
		], null, tmFormatBps);
		if (this._dom.netPeakMeta) {
			this._dom.netPeakMeta.textContent = _t('Pico:') + ' ↓ ' + tmFormatBps(peakDown) + ' · ↑ ' + tmFormatBps(peakUp);
		}
	},

	_renderThermalSensors: function(sensors) {
		const box = this._dom.thermalGrid;
		if (!box) return;
		if (!sensors || sensors.length === 0) {
			if (!box.dataset.emptyRendered) {
				box.dataset.emptyRendered = '1';
				box.replaceChildren(E('div', { class: 'ark-tm-card-meta' }, [
					_t('Este hardware não expõe sensor térmico físico no kernel.')
				]));
			}
			return;
		}
		delete box.dataset.emptyRendered;
		if (!this._dom.sensorCards || this._dom.sensorCards.length !== sensors.length) {
			this._dom.sensorCards = [];
			const frag = document.createDocumentFragment();
			sensors.forEach(function(s, idx) {
				const sName = s.name || s.label || s.zone || _t('Sensor');
				const valEl = E('div', { class: 'ark-tm-sensor-val' }, [ (s.temp_c || 0) + ' °C' ]);
				const metaEl = E('div', { class: 'ark-tm-sensor-meta' }, [ '' ]);
				const card = E('div', { class: 'ark-tm-sensor' }, [
					E('div', { class: 'ark-tm-sensor-name', title: sName }, [ sName ]),
					valEl,
					metaEl
				]);
				this._dom.sensorCards[idx] = { valEl: valEl, metaEl: metaEl };
				frag.appendChild(card);
			}, this);
			box.replaceChildren(frag);
		}
		sensors.forEach(function(s, idx) {
			const c = this._dom.sensorCards[idx];
			if (!c) return;
			const t = Number(s.temp_c) || 0;
			const warnC = Number(s.warn_c) || 75;
			const critC = Number(s.crit_c) || 90;
			const key = s.path || s.name || String(idx);
			this._maxTempByKey[key] = Math.max(this._maxTempByKey[key] || 0, t);
			c.valEl.textContent = t > 0 ? (t + ' °C') : '—';
			c.valEl.className = 'ark-tm-sensor-val' + (t >= critC ? ' ark-tm-danger-txt' : (t >= warnC ? ' ark-tm-warn-txt' : ''));
			c.metaEl.textContent = _t('Máx:') + ' ' + (this._maxTempByKey[key] || t) + ' °C · ' + _t('Alerta') + ' ' + warnC + '°C';
		}, this);
	},

	_renderIfaceRows: function(ratesByDev) {
		const tbody = this._dom.ifaceTbody;
		if (!tbody) return;
		const devs = Object.keys(ratesByDev || {}).filter(function(d) {
			return !/^(ifb|teql|gre|sit)/.test(d);
		});
		devs.sort(function(a, b) {
			const ra = ratesByDev[a], rb = ratesByDev[b];
			const sa = (ra.rxBps || 0) + (ra.txBps || 0);
			const sb = (rb.rxBps || 0) + (rb.txBps || 0);
			if (sb !== sa) return sb - sa;
			return a.localeCompare(b);
		});
		const frag = document.createDocumentFragment();
		devs.forEach(function(dev) {
			const r = ratesByDev[dev];
			const role = this._devRoleMap[dev] || '';
			frag.appendChild(E('tr', {}, [
				E('td', {}, [
					E('strong', {}, [ dev ]),
					role ? E('span', { class: 'ark-tm-card-meta', style: 'margin-left:6px;' }, [ role ]) : ''
				]),
				E('td', { class: 'ark-tm-down' }, [ tmFormatBps(r.rxBps) ]),
				E('td', { class: 'ark-tm-up' }, [ tmFormatBps(r.txBps) ]),
				E('td', {}, [ tmFormatPps(r.rxPps) + ' / ' + tmFormatPps(r.txPps) ]),
				E('td', {}, [ '↓ ' + tmFormatBytes(r.rxBytes) + ' · ↑ ' + tmFormatBytes(r.txBytes) ]),
				E('td', { class: (r.rxDrop + r.txDrop + r.rxErrs + r.txErrs) > 0 ? 'ark-tm-warn-txt' : '' }, [
					String(r.rxDrop + r.txDrop) + ' / ' + String(r.rxErrs + r.txErrs)
				])
			]));
		}, this);
		tbody.replaceChildren(frag);
	},

	_renderWifiRadiosAndStations: function(ratesByDev, stationsList) {
		const radioGrid = this._dom.radioGrid;
		if (radioGrid) {
			if (!this._radios || this._radios.length === 0) {
				if (!radioGrid.dataset.emptyRendered) {
					radioGrid.dataset.emptyRendered = '1';
					radioGrid.replaceChildren(E('div', { class: 'ark-tm-card-meta' }, [
						_t('Nenhum rádio Wi-Fi ativo detectado.')
					]));
				}
			} else {
				delete radioGrid.dataset.emptyRendered;
				if (!this._dom.radioCards || this._dom.radioCards.length !== this._radios.length) {
					this._dom.radioCards = [];
					const frag = document.createDocumentFragment();
					this._radios.forEach(function(rad, idx) {
						const downEl = E('span', { class: 'ark-tm-down' }, [ '↓ 0 bps' ]);
						const upEl = E('span', { class: 'ark-tm-up' }, [ '↑ 0 bps' ]);
						const metaEl = E('div', { class: 'ark-tm-card-meta' }, [ '' ]);
						const ppsEl = E('div', { class: 'ark-tm-card-meta' }, [ '' ]);
						const card = E('div', { class: 'ark-tm-radio-card' }, [
							E('div', { class: 'ark-tm-card-head' }, [
								E('strong', {}, [ 'Wi-Fi ' + rad.bandLabel ]),
								E('span', { class: 'ark-tm-badge ' + (rad.up ? 'is-live' : 'is-paused') }, [
									rad.up ? ('CH ' + rad.channel + (rad.htmode ? (' · ' + rad.htmode) : '')) : _t('Desligado')
								])
							]),
							E('div', { class: 'ark-tm-radio-rates' }, [ downEl, upEl ]),
							ppsEl,
							metaEl
						]);
						this._dom.radioCards[idx] = { downEl: downEl, upEl: upEl, ppsEl: ppsEl, metaEl: metaEl };
						frag.appendChild(card);
					}, this);
					radioGrid.replaceChildren(frag);
				}
				this._radios.forEach(function(rad, idx) {
					const c = this._dom.radioCards[idx];
					if (!c) return;
					let downBps = 0, upBps = 0, downPps = 0, upPps = 0;
					const ssids = [];
					rad.ifnames.forEach(function(iObj) {
						if (iObj.ssid && ssids.indexOf(iObj.ssid) < 0) ssids.push(iObj.ssid);
						const r = ratesByDev && ratesByDev[iObj.ifname];
						if (r) {
							// AP TX -> Download cliente; AP RX -> Upload cliente
							downBps += r.txBps || 0;
							upBps += r.rxBps || 0;
							downPps += r.txPps || 0;
							upPps += r.rxPps || 0;
						}
					});
					const cliCount = (stationsList || []).filter(function(st) {
						return st.radio ? (st.radio === rad.radio) : (st.bandLabel === rad.bandLabel);
					}).length;
					c.downEl.textContent = '↓ ' + tmFormatBps(downBps);
					c.upEl.textContent = '↑ ' + tmFormatBps(upBps);
					c.ppsEl.textContent = _t('Pacotes/s:') + ' ↓ ' + tmFormatPps(downPps) + ' · ↑ ' + tmFormatPps(upPps);
					c.metaEl.textContent = (ssids.length ? ssids.join(', ') : rad.radio) + ' · ' + cliCount + ' ' + _t('clientes');
				}, this);
			}
		}

		const stBody = this._dom.wifiTbody;
		if (stBody && Array.isArray(stationsList)) {
			if (stationsList.length === 0) {
				stBody.replaceChildren(E('tr', {}, [
					E('td', { colspan: 5, class: 'ark-tm-card-meta' }, [ _t('Nenhum cliente Wi-Fi conectado no momento.') ])
				]));
				return;
			}
			const frag = document.createDocumentFragment();
			stationsList.slice().sort(function(a, b) {
				return ((b.rxBps + b.txBps) - (a.rxBps + a.txBps)) || ((b.signal || -100) - (a.signal || -100));
			}).forEach(function(st) {
				const snr = (st.signal != null && st.noise != null) ? (st.signal - st.noise) : null;
				const sigCls = (st.signal != null && st.signal < -75) ? 'ark-tm-warn-txt' : '';
				const phyDown = st.txRate ? ((st.txRate / 1000).toFixed(0) + ' Mbps') : '—';
				const phyUp = st.rxRate ? ((st.rxRate / 1000).toFixed(0) + ' Mbps') : '—';
				frag.appendChild(E('tr', {}, [
					E('td', {}, [
						E('strong', {}, [ st.host || st.mac ]),
						st.host ? E('div', { class: 'ark-tm-card-meta' }, [ st.mac ]) : ''
					]),
					E('td', {}, [ st.bandLabel + (st.isGuest ? (' · ' + _t('Visitantes')) : '') ]),
					E('td', { class: sigCls }, [
						(st.signal != null ? (st.signal + ' dBm') : '—') + (snr != null ? (' (SNR ' + snr + ' dB)') : '')
					]),
					E('td', {}, [ '↓ ' + phyDown + ' / ↑ ' + phyUp + (st.mhz ? (' · ' + st.mhz + ' MHz') : '') ]),
					E('td', {}, [
						E('span', { class: 'ark-tm-down' }, [ '↓ ' + tmFormatBps(st.downBps) ]),
						' · ',
						E('span', { class: 'ark-tm-up' }, [ '↑ ' + tmFormatBps(st.upBps) ])
					])
				]));
			});
			stBody.replaceChildren(frag);
		}
	},

	_pollMediumMetrics: function(nowMs, dtSecFallback) {
		const self = this;
		const reqs = [];
		const sensorIdxs = [];
		(this._sensors || []).forEach(function(s, idx) {
			if (s && s.path) {
				sensorIdxs.push(idx);
				reqs.push(tmSafe(fs.read(s.path), ''));
			}
		});
		const freqStart = reqs.length;
		const coreCount = (this._lastCpuStat && this._lastCpuStat.cores && this._lastCpuStat.cores.length) || 1;
		if (this._hasCpufreq) {
			for (let c = 0; c < coreCount; c++) {
				reqs.push(tmSafe(fs.read('/sys/devices/system/cpu/cpu' + c + '/cpufreq/scaling_cur_freq'), ''));
			}
		}
		const wifiStart = reqs.length;
		const wifiIfs = [];
		(this._radios || []).forEach(function(rad) {
			(rad.ifnames || []).forEach(function(iObj) {
				wifiIfs.push({ radio: rad, meta: iObj });
				reqs.push(tmSafe(callTmAssocList(iObj.ifname), { results: [] }));
			});
		});
		if (reqs.length === 0) return Promise.resolve();

		return Promise.all(reqs).then(function(res) {
			sensorIdxs.forEach(function(sIdx, rPos) {
				const raw = parseInt(String(res[rPos] || '').trim(), 10);
				if (isFinite(raw) && raw > 0) {
					self._sensors[sIdx].temp_c = raw > 1000 ? Math.round(raw / 1000) : raw;
				}
			});
			self._renderThermalSensors(self._sensors);

			if (self._hasCpufreq) {
				for (let c = 0; c < coreCount; c++) {
					const khz = parseInt(String(res[freqStart + c] || '').trim(), 10);
					if (isFinite(khz) && khz > 0) {
						self._coreFreqMhz[c] = Math.round(khz / 1000);
					}
				}
			}

			const stByMac = {};
			const elapsed = self._lastWifiAt ? Math.max(0.2, (nowMs - self._lastWifiAt) / 1000) : Math.max(1, dtSecFallback || 3);
			const nextWifiPrev = {};
			wifiIfs.forEach(function(entry, idx) {
				const assoc = res[wifiStart + idx] || {};
				const results = Array.isArray(assoc.results) ? assoc.results : [];
				results.forEach(function(st) {
					if (!st || !st.mac) return;
					const mac = String(st.mac).toUpperCase();
					const prevKey = entry.meta.ifname + '|' + mac;
					const rxBytes = Number(st.rx && st.rx.bytes) || 0;
					const txBytes = Number(st.tx && st.tx.bytes) || 0;
					const prev = self._wifiPrevBytes[prevKey] || self._wifiPrevBytes[mac];
					let downBps = 0, upBps = 0;
					if (prev && elapsed > 0 && elapsed <= 30) {
						downBps = txBytes >= prev.txBytes ? ((txBytes - prev.txBytes) * 8) / elapsed : 0;
						upBps = rxBytes >= prev.rxBytes ? ((rxBytes - prev.rxBytes) * 8) / elapsed : 0;
					}
					nextWifiPrev[prevKey] = { rxBytes: rxBytes, txBytes: txBytes };
					const txInfo = st.tx || {};
					const rxInfo = st.rx || {};
					const candidate = {
						mac: mac,
						host: self._macHostMap[mac] || '',
						radio: entry.radio.radio,
						ifname: entry.meta.ifname,
						bandLabel: entry.radio.bandLabel,
						isGuest: entry.meta.isGuest,
						signal: st.signal != null ? Number(st.signal) : null,
						noise: st.noise != null ? Number(st.noise) : null,
						txRate: Number(txInfo.rate) || 0,
						rxRate: Number(rxInfo.rate) || 0,
						mhz: Number(txInfo.mhz || rxInfo.mhz) || 0,
						downBps: downBps,
						upBps: upBps,
						rxBps: upBps,
						txBps: downBps
					};
					// Deduplicate clients across dual-5GHz / roaming VIFs by MAC, preferring active traffic or stronger signal
					const existing = stByMac[mac];
					if (!existing) {
						stByMac[mac] = candidate;
					} else {
						const curScore = (candidate.downBps + candidate.upBps) > 0 ? 1 : 0;
						const prevScore = (existing.downBps + existing.upBps) > 0 ? 1 : 0;
						const curSig = candidate.signal != null ? candidate.signal : -999;
						const prevSig = existing.signal != null ? existing.signal : -999;
						if (curScore > prevScore || (curScore === prevScore && curSig > prevSig)) {
							stByMac[mac] = candidate;
						}
					}
				});
			});
			const stList = Object.keys(stByMac).map(function(mac) { return stByMac[mac]; });
			self._wifiPrevBytes = nextWifiPrev;
			self._lastWifiAt = nowMs;
			self._lastStationsList = stList;
			self._renderWifiRadiosAndStations(self._lastRatesByDev, stList);
		});
	},

	_applyProcessSnapshot: function(d) {
		if (!d || typeof d !== 'object') return [];
		const list = Array.isArray(d.processes) && d.processes.length ? d.processes : (d.top_rss || []);
		const totalTicks = Number(d.cpu_total_ticks) || 0;
		const cores = Math.max(1, Number(d.cores) || 1);
		const prevTotal = Number(this._prevProcTotalTicks) || 0;
		const deltaTotal = (prevTotal > 0 && totalTicks > prevTotal) ? (totalTicks - prevTotal) : 0;
		const hasDelta = deltaTotal > 0;
		if (hasDelta) this._procHasCpuDelta = true;
		else if (prevTotal === 0) this._procHasCpuDelta = false;

		const prevMap = this._prevProcTicks || {};
		const nextMap = {};
		const items = [];
		for (let i = 0; i < list.length; i++) {
			const p = list[i] || {};
			const pid = Number(p.pid) || 0;
			const ticks = Number(p.ticks) || 0;
			if (pid > 0) nextMap[pid] = ticks;
			let cpuPct = 0;
			let corePct = 0;
			if (hasDelta && Object.prototype.hasOwnProperty.call(prevMap, pid)) {
				const prevT = Number(prevMap[pid]) || 0;
				if (ticks >= prevT) {
					cpuPct = Math.min(100, ((ticks - prevT) * 100) / deltaTotal);
					corePct = Math.min(100 * cores, cpuPct * cores);
				}
			}
			items.push({
				pid: pid,
				ppid: Number(p.ppid) || 0,
				name: String(p.name || '—'),
				state: String(p.state || 'S'),
				threads: Math.max(1, Number(p.threads) || 1),
				ticks: ticks,
				rss_kb: Math.max(0, Number(p.rss_kb) || 0),
				vsz_kb: Math.max(0, Number(p.vsz_kb) || 0),
				percent: Number(p.percent) || 0,
				cpuPct: cpuPct,
				corePct: corePct
			});
		}
		this._prevProcTotalTicks = totalTicks;
		this._prevProcTicks = nextMap;
		this._procItems = items;
		this._procSummary = {
			total: Number(d.total_count) || items.length,
			running: Number(d.running_count) || 0,
			sleeping: Number(d.sleeping_count) || 0,
			cores: cores
		};
		return items;
	},

	_sortAndFilterProcesses: function(items, sortMode, filterText) {
		const q = String(filterText || '').trim().toLowerCase();
		const filtered = q ? (items || []).filter(function(p) {
			return p.name.toLowerCase().indexOf(q) !== -1 || String(p.pid).indexOf(q) !== -1;
		}) : (items || []).slice();

		filtered.sort(function(a, b) {
			if (sortMode === 'ram') {
				if (b.rss_kb !== a.rss_kb) return b.rss_kb - a.rss_kb;
				if (b.cpuPct !== a.cpuPct) return b.cpuPct - a.cpuPct;
				return a.pid - b.pid;
			}
			if (sortMode === 'name') {
				const cmp = a.name.localeCompare(b.name);
				return cmp !== 0 ? cmp : (a.pid - b.pid);
			}
			if (Math.abs(b.cpuPct - a.cpuPct) > 0.01) return b.cpuPct - a.cpuPct;
			const ra = a.state === 'R' ? 1 : 0;
			const rb = b.state === 'R' ? 1 : 0;
			if (rb !== ra) return rb - ra;
			if (b.ticks !== a.ticks) return b.ticks - a.ticks;
			if (b.rss_kb !== a.rss_kb) return b.rss_kb - a.rss_kb;
			return a.pid - b.pid;
		});
		return filtered;
	},

	_renderProcessesTable: function() {
		const dom = this._dom || {};
		const tbody = dom.procTbody;
		if (!tbody) return;
		const sum = this._procSummary || { total: 0, running: 0, sleeping: 0, cores: 1 };
		if (dom.procMeta) {
			const cadText = this._procHasCpuDelta ? _t('Atualização 3s') : _t('Calculando CPU…');
			dom.procMeta.textContent = _t('Total:') + ' ' + sum.total + ' · ' + _t('Ativos:') + ' ' + sum.running + ' · ' + cadText;
		}
		const filtered = this._sortAndFilterProcesses(this._procItems || [], this._procSort || 'cpu', this._procFilter || '');
		const limit = this._procShowAll ? filtered.length : 25;
		const visible = filtered.slice(0, limit);

		if (dom.procMoreBtn) {
			if (filtered.length > 25) {
				dom.procMoreBtn.style.display = 'inline-flex';
				dom.procMoreBtn.textContent = this._procShowAll
					? (_t('Mostrar top 25'))
					: (_t('Mostrar todos') + ' (' + filtered.length + ')');
			} else {
				dom.procMoreBtn.style.display = 'none';
			}
		}

		if (!visible.length) {
			tbody.replaceChildren(E('tr', {}, [
				E('td', { colspan: 4, class: 'ark-tm-card-meta' }, [
					this._procFilter ? _t('Nenhum processo corresponde ao filtro atual.') : _t('Nenhum processo em execução registrado.')
				])
			]));
			return;
		}

		const frag = document.createDocumentFragment();
		const hasDelta = !!this._procHasCpuDelta;
		const cores = sum.cores || 1;
		visible.forEach(function(p) {
			const isKernel = p.rss_kb === 0 && (p.ppid === 2 || p.pid === 2);
			let stCls = 'is-sleep', stLabel = _t('Dormindo');
			if (p.state === 'R') {
				stCls = 'is-run';
				stLabel = _t('Ativo');
			} else if (p.state === 'D') {
				stCls = 'is-wait';
				stLabel = _t('Disco');
			}

			let cpuNode;
			if (!hasDelta) {
				cpuNode = E('span', { class: 'ark-tm-card-meta' }, [ _t('Medindo…') ]);
			} else {
				const cpuCls = p.cpuPct >= 50 ? 'ark-tm-danger-txt' : (p.cpuPct >= 15 ? 'ark-tm-warn-txt' : '');
				const coreHint = (cores > 1 && p.corePct >= 1) ? (' · ' + Math.round(p.corePct) + '% 1c') : '';
				cpuNode = E('div', { class: 'ark-tm-proc-metric' }, [
					E('div', { class: 'ark-tm-proc-val ' + cpuCls }, [
						p.cpuPct.toFixed(1) + '%',
						coreHint ? E('span', { class: 'ark-tm-card-meta' }, [ coreHint ]) : ''
					]),
					E('div', { class: 'ark-tm-proc-bar' }, [
						E('div', {
							class: 'ark-tm-bar-fill ' + (p.cpuPct >= 25 ? 'ark-tm-bar-sirq' : 'ark-tm-bar-app'),
							style: 'width:' + Math.min(100, p.cpuPct).toFixed(1) + '%;'
						})
					])
				]);
			}

			const ramNode = p.rss_kb > 0 ? E('div', { class: 'ark-tm-proc-metric' }, [
				E('div', { class: 'ark-tm-proc-val' }, [
					tmFormatKb(p.rss_kb) + ' ',
					E('span', { class: 'ark-tm-card-meta' }, [ '(' + p.percent.toFixed(1) + '%)' ])
				]),
				E('div', { class: 'ark-tm-proc-bar' }, [
					E('div', {
						class: 'ark-tm-bar-fill ark-tm-bar-cache',
						style: 'width:' + Math.min(100, p.percent).toFixed(1) + '%;'
					})
				])
			]) : E('span', { class: 'ark-tm-card-meta' }, [ '0 KB (' + _t('Kernel') + ')' ]);

			frag.appendChild(E('tr', {}, [
				E('td', {}, [
					E('div', { class: 'ark-tm-proc-name' }, [
						E('strong', {}, [ p.name ]),
						isKernel ? E('span', { class: 'ark-tm-proc-tag' }, [ _t('Kernel') ]) : '',
						p.threads > 1 ? E('span', { class: 'ark-tm-card-meta' }, [ ' · ' + p.threads + ' thr' ]) : ''
					])
				]),
				E('td', {}, [
					E('div', { class: 'ark-tm-proc-pid' }, [
						E('span', {}, [ String(p.pid) ]),
						E('span', { class: 'ark-tm-state-pill ' + stCls }, [ stLabel ])
					])
				]),
				E('td', {}, [ cpuNode ]),
				E('td', {}, [ ramNode ])
			]));
		});
		tbody.replaceChildren(frag);
	},

	_pollProcessesIfOpen: function() {
		const det = this._dom.procDetails;
		if (!det || !det.open) return Promise.resolve();
		const nowMs = Date.now();
		const minGap = this._procHasCpuDelta ? 2800 : 200;
		if (this._lastProcAt && (nowMs - this._lastProcAt) < minGap) return Promise.resolve();
		this._lastProcAt = nowMs;
		const self = this;
		return tmSafe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-processes-telemetry' ]), {}).then(function(res) {
			let d = {};
			try { d = JSON.parse((res && res.stdout) || '{}'); } catch(e) {}
			self._applyProcessSnapshot(d);
			self._renderProcessesTable();
		});
	},

	_pollSlowState: function() {
		const self = this;
		const offload = (this._hwInfo && this._hwInfo.offload) || {};
		const checkOffload = !!(offload.ppe_present || offload.wed_supported);
		return Promise.all([
			tmSafe(callTmInterfaceDump(), null),
			checkOffload ? tmSafe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-hardware-info' ]), null) : Promise.resolve(null),
			tmSafe(callTmHostHints(), null),
			tmSafe(callTmDHCPLeases(), null)
		]).then(function(res) {
			if (res[0] && Array.isArray(res[0].interface)) {
				self._wanTopo = self._resolveWanTopology(res[0], self._networkUci, self._apUplink);
			}
			if (res[1] && res[1].stdout) {
				try {
					const hw = JSON.parse(res[1].stdout);
					if (hw && hw.offload) {
						self._hwInfo = hw;
						self._updateOffloadBadge();
					}
				} catch(e) {}
			}
			if (res[2] || res[3]) {
				self._macHostMap = self._buildMacHostMap(res[2] || {}, res[3] || {});
			}
		});
	},

	_updateOffloadBadge: function() {
		const el = this._dom.offloadBadge;
		if (!el) return;
		const offload = (this._hwInfo && this._hwInfo.offload) || {};
		const sqmVals = (this._sqmUci && this._sqmUci.values) || {};
		const sqmOn = Object.keys(sqmVals).some(function(k) { return sqmVals[k] && sqmVals[k].enabled === '1'; });
		if (offload.ppe_present || offload.wed_runtime_enabled) {
			const flows = Number(offload.ppe_bound_flows) || 0;
			el.className = 'ark-tm-badge is-hw';
			el.textContent = _t('Hardware Offload (PPE/WED)') + ' · ' + flows + ' ' + _t('fluxos');
		} else if (sqmOn) {
			el.className = 'ark-tm-badge is-live';
			el.textContent = _t('SQM CAKE Ativo');
		} else {
			el.className = 'ark-tm-badge';
			el.textContent = _t('Encaminhamento Kernel');
		}
	},

	_updateStatusUi: function() {
		const badge = this._dom.statusBadge;
		const statusText = this._dom.statusText;
		const banner = this._dom.idleBanner;
		const bannerMsg = this._dom.idleBannerMsg;
		const state = this._pauseState || 'active';
		if (badge) {
			if (this._manualPaused || state === 'idle_paused') {
				badge.className = 'ark-tm-badge is-paused';
				if (statusText) statusText.textContent = this._manualPaused ? _t('PAUSADO') : _t('PAUSA POR INATIVIDADE');
			} else if (state === 'idle_slow') {
				badge.className = 'ark-tm-badge is-warn';
				if (statusText) statusText.textContent = _t('REPOUSO (5s)');
			} else {
				badge.className = 'ark-tm-badge is-live';
				if (statusText) statusText.textContent = _t('AO VIVO') + ' · ' + Math.round(this._intervalMs / 1000) + 's';
			}
		}
		if (banner && bannerMsg) {
			if (state === 'idle_paused' && !this._manualPaused) {
				bannerMsg.textContent = _t('Monitoramento pausado após 20 minutos sem interação para economizar recursos do roteador.');
				banner.classList.add('is-visible');
			} else if (state === 'idle_slow' && !this._manualPaused) {
				bannerMsg.textContent = _t('Modo repouso automático (5s) após 5 minutos sem interação.');
				banner.classList.add('is-visible');
			} else {
				banner.classList.remove('is-visible');
			}
		}
	},

	_applyTickSnapshot: function(snap, rpcMs) {
		const uptime = this._parseProcUptime(snap.uptimeRaw);
		const currStat = this._parseProcStat(snap.statRaw);
		const mem = this._parseProcMeminfo(snap.memRaw);
		const load = this._parseProcLoadavg(snap.loadRaw);
		const currNet = this._parseProcNetDev(snap.netDevRaw);
		const ctCount = parseInt(String(snap.conntrackCountRaw || '0').trim(), 10) || 0;

		const cpuStats = this._calcCpuStats(this._lastCpuStat, currStat);
		const dtSec = this._lastUptimeSec != null ? (uptime.uptimeSec - this._lastUptimeSec) : 0;
		const ratesByDev = this._computeNetRates(this._lastNetDev, currNet, dtSec);
		const wanRates = this._resolveWanRates(ratesByDev, this._wanTopo);

		const hasDelta = !!(this._lastCpuStat && dtSec > 0.05);
		this._lastCpuStat = currStat;
		this._lastUptimeSec = uptime.uptimeSec;
		this._lastNetDev = currNet;
		this._lastRatesByDev = ratesByDev;

		if (hasDelta) {
			this._pushRing(this._histCpuTotal, cpuStats.total.usedPct, 60);
			this._pushRing(this._histCpuSirq, cpuStats.total.sirqPct, 60);
			const byWan = {};
			wanRates.perWan.forEach(function(w) { byWan[w.iface] = { down: w.rxBps, up: w.txBps }; });
			const byDev = {};
			Object.keys(ratesByDev).forEach(function(d) { byDev[d] = { down: ratesByDev[d].rxBps, up: ratesByDev[d].txBps }; });
			this._pushRing(this._histNet, { wanDown: wanRates.totalDownBps, wanUp: wanRates.totalUpBps, byWan: byWan, byDev: byDev }, 60);
		}

		// KPIs
		const dom = this._dom;
		if (dom.kpiCpuVal) dom.kpiCpuVal.textContent = cpuStats.total.usedPct.toFixed(1) + '%';
		if (dom.kpiCpuSub) dom.kpiCpuSub.textContent = 'SoftIRQ: ' + cpuStats.total.sirqPct.toFixed(1) + '% · Load: ' + load.l1.toFixed(2);
		if (dom.kpiRamVal) dom.kpiRamVal.textContent = mem.usedPct.toFixed(0) + '%';
		if (dom.kpiRamSub) dom.kpiRamSub.textContent = tmFormatKb(mem.usedRealKb) + ' / ' + tmFormatKb(mem.totalKb);
		if (dom.kpiNetVal) dom.kpiNetVal.textContent = '↓ ' + tmFormatBps(wanRates.totalDownBps);
		if (dom.kpiNetSub) dom.kpiNetSub.textContent = '↑ ' + tmFormatBps(wanRates.totalUpBps) + ' · ' + tmFormatPps(wanRates.totalRxPps + wanRates.totalTxPps);
		const maxTemp = (this._sensors || []).reduce(function(acc, s) { return Math.max(acc, Number(s.temp_c) || 0); }, 0);
		if (dom.kpiTempVal) dom.kpiTempVal.textContent = maxTemp > 0 ? (maxTemp + ' °C') : '—';
		if (dom.kpiTempSub) dom.kpiTempSub.textContent = maxTemp > 0 ? ((this._sensors.length) + ' ' + _t('sensores ativos')) : _t('Sem sensor térmico');
		if (dom.kpiCtVal) dom.kpiCtVal.textContent = String(ctCount);
		const ctPct = this._conntrackMax > 0 ? Math.min(100, (ctCount * 100) / this._conntrackMax) : 0;
		if (dom.kpiCtSub) dom.kpiCtSub.textContent = ctPct.toFixed(1) + '% ' + _t('de') + ' ' + this._conntrackMax;
		if (dom.rpcMeta) {
			dom.rpcMeta.textContent = 'RPC: ' + (rpcMs != null ? rpcMs : 0) + ' ms · Uptime: ' + tmFormatUptime(uptime.uptimeSec);
		}

		// CPU Chart & Cores
		this._drawSparkChart(dom.cpuCanvas, [
			{ data: this._histCpuTotal, color: '#3b82f6', fill: 'rgba(59, 130, 246, 0.16)', capacity: 60 },
			{ data: this._histCpuSirq, color: '#f59e0b', fill: 'rgba(245, 158, 11, 0.12)', capacity: 60 }
		], 100, function(v) { return Math.round(v) + '%'; });

		if (dom.cpuMeta) {
			dom.cpuMeta.textContent = 'Load 1m/5m/15m: ' + load.l1.toFixed(2) + ' / ' + load.l5.toFixed(2) + ' / ' + load.l15.toFixed(2);
		}
		if (dom.cpuBottleneck) {
			if (cpuStats.bottleneckCore != null) {
				dom.cpuBottleneck.style.display = 'inline-flex';
				dom.cpuBottleneck.textContent = _t('Gargalo SoftIRQ no Núcleo') + ' ' + cpuStats.bottleneckCore;
			} else {
				dom.cpuBottleneck.style.display = 'none';
			}
		}

		if (dom.coreNodes && dom.coreNodes.length === cpuStats.cores.length) {
			cpuStats.cores.forEach(function(c, i) {
				const node = dom.coreNodes[i];
				if (!node) return;
				node.pctEl.textContent = c.usedPct.toFixed(0) + '%';
				node.appBar.style.width = Math.min(100, c.appPct).toFixed(1) + '%';
				node.sirqBar.style.width = Math.min(100 - Math.min(100, c.appPct), c.sirqPct).toFixed(1) + '%';
				const mhz = this._coreFreqMhz[c.coreIdx];
				node.subLeft.textContent = 'SIRQ ' + c.sirqPct.toFixed(0) + '% · Sys ' + c.sysPct.toFixed(0) + '%';
				node.subRight.textContent = mhz ? (mhz + ' MHz') : '';
				node.card.classList.toggle('is-hot', c.sirqPct >= 75);
			}, this);
		}

		// Memory & Conntrack bars
		if (dom.memUsedLabel) dom.memUsedLabel.textContent = tmFormatKb(mem.usedRealKb) + ' (' + mem.usedPct.toFixed(1) + '%)';
		if (dom.memUsedBar) dom.memUsedBar.style.width = Math.min(100, mem.usedPct).toFixed(1) + '%';
		const cachePct = mem.totalKb > 0 ? Math.min(100, (mem.cacheReclaimKb * 100) / mem.totalKb) : 0;
		if (dom.memCacheLabel) dom.memCacheLabel.textContent = tmFormatKb(mem.cacheReclaimKb) + ' (' + cachePct.toFixed(1) + '%)';
		if (dom.memCacheBar) dom.memCacheBar.style.width = cachePct.toFixed(1) + '%';
		if (dom.memAvailLabel) dom.memAvailLabel.textContent = tmFormatKb(mem.availKb);
		if (dom.memSwapRow) {
			if (mem.swapTotalKb > 0) {
				dom.memSwapRow.style.display = 'flex';
				const swPct = Math.min(100, (mem.swapUsedKb * 100) / mem.swapTotalKb);
				dom.memSwapLabel.textContent = tmFormatKb(mem.swapUsedKb) + ' / ' + tmFormatKb(mem.swapTotalKb);
				dom.memSwapBar.style.width = swPct.toFixed(1) + '%';
			} else {
				dom.memSwapRow.style.display = 'none';
			}
		}
		if (dom.ctBarLabel) dom.ctBarLabel.textContent = ctCount + ' / ' + this._conntrackMax + ' (' + ctPct.toFixed(1) + '%)';
		if (dom.ctBar) dom.ctBar.style.width = ctPct.toFixed(1) + '%';

		// Network chart & table
		this._redrawNetChart();
		this._renderIfaceRows(ratesByDev);
		this._renderWifiRadiosAndStations(ratesByDev, this._lastStationsList);
	},

	_pollOnce: function() {
		if (this._pollInFlight) return Promise.resolve();
		if (typeof document !== 'undefined') {
			if (document.hidden) return Promise.resolve();
			if (this._rootEl && document.body && !document.body.contains(this._rootEl)) {
				this._stopPolling();
				return Promise.resolve();
			}
		}
		const idleMs = Date.now() - (this._lastActivityAt || Date.now());
		const pState = this._shouldPauseForIdle(idleMs, this._nocMode);
		this._pauseState = pState;
		this._updateStatusUi();
		if (this._manualPaused || pState === 'idle_paused') {
			return Promise.resolve();
		}

		this._pollInFlight = true;
		const self = this;
		const t0 = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
		return Promise.all([
			tmSafe(fs.read('/proc/uptime'), '0 0'),
			tmSafe(fs.read('/proc/stat'), ''),
			tmSafe(fs.read('/proc/meminfo'), ''),
			tmSafe(fs.read('/proc/loadavg'), '0 0 0 0/0'),
			tmSafe(fs.read('/proc/net/dev'), ''),
			tmSafe(fs.read('/proc/sys/net/netfilter/nf_conntrack_count'), '0')
		]).then(function(res) {
			const t1 = (typeof performance !== 'undefined' && performance.now) ? performance.now() : Date.now();
			const rpcMs = Math.max(0, Math.round(t1 - t0));
			const nowMs = Date.now();
			self._applyTickSnapshot({
				uptimeRaw: res[0],
				statRaw: res[1],
				memRaw: res[2],
				loadRaw: res[3],
				netDevRaw: res[4],
				conntrackCountRaw: res[5]
			}, rpcMs);

			const extra = [];
			if (!self._lastMediumAt || (nowMs - self._lastMediumAt) >= 2800) {
				self._lastMediumAt = nowMs;
				extra.push(self._pollMediumMetrics(nowMs, 3));
			}
			if (!self._lastSlowAt || (nowMs - self._lastSlowAt) >= 15000) {
				self._lastSlowAt = nowMs;
				extra.push(self._pollSlowState());
			}
			if (self._dom.procDetails && self._dom.procDetails.open) {
				extra.push(self._pollProcessesIfOpen());
			}
			return extra.length ? Promise.all(extra) : null;
		}).catch(function() {}).finally(function() {
			self._pollInFlight = false;
			self._scheduleNext();
		});
	},

	_scheduleNext: function() {
		if (this._timer) {
			window.clearTimeout(this._timer);
			this._timer = null;
		}
		if (this._stopped) return;
		if (this._manualPaused || this._pauseState === 'idle_paused') return;
		if (typeof document !== 'undefined' && document.hidden) return;
		const waitMs = (this._pauseState === 'idle_slow') ? Math.max(5000, this._intervalMs) : this._intervalMs;
		this._timer = window.setTimeout(L.bind(this._pollOnce, this), waitMs);
	},

	_stopPolling: function(preservePageShow) {
		this._stopped = true;
		if (this._timer) {
			window.clearTimeout(this._timer);
			this._timer = null;
		}
		if (this._abortCtrl) {
			try { this._abortCtrl.abort(); } catch(e) {}
			this._abortCtrl = null;
		}
		if (!preservePageShow && this._onPageShow && typeof window !== 'undefined') {
			window.removeEventListener('pageshow', this._onPageShow);
			this._onPageShow = null;
		}
	},

	_bindLifecycleListeners: function() {
		const self = this;
		if (typeof AbortController !== 'function' || typeof document === 'undefined') return;
		if (this._abortCtrl) {
			try { this._abortCtrl.abort(); } catch(e) {}
		}
		this._abortCtrl = new AbortController();
		const sig = this._abortCtrl.signal;
		const onActivity = function() {
			const wasIdle = self._pauseState && self._pauseState !== 'active';
			self._lastActivityAt = Date.now();
			if (wasIdle && !self._manualPaused) {
				self._pauseState = 'active';
				self._updateStatusUi();
				self._pollOnce();
			}
		};
		['pointerdown', 'keydown', 'touchstart', 'wheel'].forEach(function(ev) {
			document.addEventListener(ev, onActivity, { passive: true, signal: sig });
		});
		document.addEventListener('visibilitychange', function() {
			if (document.hidden) {
				if (self._timer) {
					window.clearTimeout(self._timer);
					self._timer = null;
				}
			} else if (!self._stopped && !self._manualPaused && self._pauseState !== 'idle_paused') {
				self._lastActivityAt = Date.now();
				self._pollOnce();
			}
		}, { signal: sig });
		if (typeof window !== 'undefined') {
			window.addEventListener('pagehide', function(ev) {
				self._stopPolling(!!(ev && ev.persisted));
			}, { signal: sig });
			if (!this._onPageShow) {
				this._onPageShow = function(ev) {
					if (!ev || !ev.persisted) return;
					if (self._rootEl && document.body && !document.body.contains(self._rootEl)) {
						self._stopPolling(false);
						return;
					}
					if (self._stopped) {
						self._stopped = false;
						self._pollInFlight = false;
						self._lastActivityAt = Date.now();
						self._bindLifecycleListeners();
						if (!self._manualPaused && self._pauseState !== 'idle_paused') {
							self._pollOnce();
						}
					}
				};
				window.addEventListener('pageshow', this._onPageShow);
			}
		}
	},

	render: function(loaded) {
		this._stopPolling();
		this._stopped = false;
		this._hwInfo = (loaded && loaded.hwInfo) || {};
		this._networkUci = (loaded && loaded.networkUci) || { values: {} };
		this._sqmUci = (loaded && loaded.sqmUci) || { values: {} };
		this._conntrackMax = (loaded && loaded.conntrackMax) || 16384;
		this._sensors = Array.isArray(this._hwInfo.thermal_sensors) ? this._hwInfo.thermal_sensors.map(function(s) { return Object.assign({}, s); }) : [];
		this._maxTempByKey = {};
		this._coreFreqMhz = {};
		this._hasCpufreq = !!(loaded && loaded.cpu0FreqRaw && /^\d+$/.test(loaded.cpu0FreqRaw));
		this._macHostMap = this._buildMacHostMap(loaded && loaded.hostHints, loaded && loaded.dhcpLeases);
		this._wanTopo = this._resolveWanTopology(loaded && loaded.interfaces, this._networkUci, '');
		this._radios = this._resolveWifiRadios(loaded && loaded.wirelessStatus, loaded && loaded.wirelessUci);

		this._devRoleMap = {};
		this._wanTopo.wans.forEach(function(w) {
			this._devRoleMap[w.logicalDev] = w.iface.toUpperCase();
			if (w.exclusivePhys) this._devRoleMap[w.physicalDev] = w.iface.toUpperCase() + ' PHY';
		}, this);
		this._devRoleMap[this._wanTopo.lanDev] = 'LAN';
		this._radios.forEach(function(rad) {
			rad.ifnames.forEach(function(iObj) {
				this._devRoleMap[iObj.ifname] = 'Wi-Fi ' + rad.bandLabel;
			}, this);
		}, this);

		const initStat = this._parseProcStat(loaded && loaded.statRaw);
		const initMem = this._parseProcMeminfo(loaded && loaded.memRaw);
		const isEco = this._isEconomicHardware(this._hwInfo, initMem);
		this._intervalMs = isEco ? 2000 : 1000;
		this._manualPaused = false;
		this._nocMode = false;
		this._pauseState = 'active';
		this._lastActivityAt = Date.now();
		this._histCpuTotal = [];
		this._histCpuSirq = [];
		this._histNet = [];
		this._wifiPrevBytes = {};
		this._lastStationsList = [];
		this._netScope = 'wan_all';
		this._procSort = 'cpu';
		this._procFilter = '';
		this._procShowAll = false;
		this._prevProcTotalTicks = 0;
		this._prevProcTicks = {};
		this._procHasCpuDelta = false;
		this._procItems = [];
		this._procSummary = { total: 0, running: 0, sleeping: 0, cores: 1 };
		this._lastProcAt = Date.now();
		this._dom = {};

		const self = this;
		const modelName = (this._hwInfo && this._hwInfo.model) || (loaded && loaded.board && loaded.board.model) || 'ARK Router';
		const cpuInfo = (this._hwInfo && this._hwInfo.cpu) || {};
		const coresList = (initStat && initStat.cores && initStat.cores.length) ? initStat.cores : [ { coreIdx: 0, name: 'cpu0' } ];

		// Header controls
		const statusText = E('span', {}, [ _t('AO VIVO') ]);
		const statusBadge = E('span', { class: 'ark-tm-badge is-live' }, [ E('span', { class: 'ark-tm-dot' }), statusText ]);
		const offloadBadge = E('span', { class: 'ark-tm-badge' }, [ '' ]);
		const rpcMeta = E('span', { class: 'ark-tm-card-meta' }, [ 'RPC: —' ]);

		const cadButtons = [];
		const cadSeg = E('div', { class: 'ark-tm-seg', role: 'group', 'aria-label': _t('Intervalo de atualização') },
			[
				{ ms: 1000, label: '1s' },
				{ ms: 2000, label: '2s' },
				{ ms: 5000, label: '5s' }
			].map(function(opt) {
				const btn = E('button', {
					type: 'button',
					class: 'ark-tm-btn' + (self._intervalMs === opt.ms ? ' is-active' : ''),
					click: function() {
						self._intervalMs = opt.ms;
						self._manualPaused = false;
						self._lastActivityAt = Date.now();
						self._pauseState = 'active';
						cadButtons.forEach(function(b) { b.classList.toggle('is-active', b === btn); });
						pauseBtn.classList.remove('is-active');
						pauseBtn.textContent = '⏸ ' + _t('Pausar');
						self._updateStatusUi();
						self._pollOnce();
					}
				}, [ opt.label ]);
				cadButtons.push(btn);
				return btn;
			})
		);

		const pauseBtn = E('button', {
			type: 'button',
			class: 'ark-tm-btn ark-tm-btn-outline',
			click: function() {
				self._manualPaused = !self._manualPaused;
				pauseBtn.classList.toggle('is-active', self._manualPaused);
				pauseBtn.textContent = self._manualPaused ? ('▶ ' + _t('Retomar')) : ('⏸ ' + _t('Pausar'));
				self._updateStatusUi();
				if (!self._manualPaused) {
					self._lastActivityAt = Date.now();
					self._pollOnce();
				}
			}
		}, [ '⏸ ' + _t('Pausar') ]);

		const nocBtn = E('button', {
			type: 'button',
			class: 'ark-tm-btn ark-tm-btn-outline',
			title: _t('Mantém atualização contínua sem pausa por inatividade enquanto a aba estiver visível'),
			click: function() {
				self._nocMode = !self._nocMode;
				nocBtn.classList.toggle('is-active', self._nocMode);
				self._lastActivityAt = Date.now();
				self._pauseState = 'active';
				self._updateStatusUi();
				if (!self._manualPaused) self._scheduleNext();
			}
		}, [ _t('Modo NOC') ]);

		const arkCockpitHref = (typeof L !== 'undefined' && typeof L.url === 'function')
			? L.url('admin/equipe-dashboard')
			: '/cgi-bin/luci/admin/equipe-dashboard';
		const backCockpitBtn = E('a', {
			id: 'ark-tm-back-cockpit',
			class: 'ark-tm-btn ark-tm-btn-outline',
			href: arkCockpitHref,
			style: 'text-decoration:none;',
			title: _t('Voltar ao painel principal do ARK Router'),
			click: function() {
				self._manualPaused = true;
				if (self._timer) { clearTimeout(self._timer); self._timer = null; }
			}
		}, [ '← ' + _t('ARK Router') ]);

		const idleBannerMsg = E('span', {}, [ '' ]);
		const idleBanner = E('div', { class: 'ark-tm-banner' }, [
			idleBannerMsg,
			E('button', {
				type: 'button',
				class: 'ark-tm-btn ark-tm-btn-outline',
				click: function() {
					self._lastActivityAt = Date.now();
					self._pauseState = 'active';
					self._manualPaused = false;
					self._updateStatusUi();
					self._pollOnce();
				}
			}, [ _t('Retomar agora') ])
		]);

		// KPI strip
		function makeKpi(labelText) {
			const valEl = E('div', { class: 'ark-tm-kpi-val' }, [ '—' ]);
			const subEl = E('div', { class: 'ark-tm-kpi-sub' }, [ '—' ]);
			const card = E('div', { class: 'ark-tm-kpi' }, [
				E('div', { class: 'ark-tm-kpi-label' }, [ labelText ]),
				valEl,
				subEl
			]);
			return { card: card, valEl: valEl, subEl: subEl };
		}
		const kCpu = makeKpi(_t('CPU Total'));
		const kRam = makeKpi(_t('RAM em Uso'));
		const kNet = makeKpi(_t('Throughput WAN'));
		const kTemp = makeKpi(_t('Temperatura Máx.'));
		const kCt = makeKpi(_t('Sessões Conntrack'));

		// CPU Card
		const cpuCanvas = E('canvas', { class: 'ark-tm-canvas' });
		const cpuMeta = E('span', { class: 'ark-tm-card-meta' }, [ '' ]);
		const cpuBottleneck = E('span', { class: 'ark-tm-badge is-warn', style: 'display:none;' }, [ '' ]);
		const coreNodes = [];
		const coresGrid = E('div', { class: 'ark-tm-cores-grid' }, coresList.map(function(c) {
			const pctEl = E('span', { class: 'ark-tm-core-pct' }, [ '0%' ]);
			const appBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-app', style: 'width:0%;' });
			const sirqBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-sirq', style: 'width:0%;' });
			const subLeft = E('span', {}, [ 'SIRQ 0%' ]);
			const subRight = E('span', {}, [ '' ]);
			const card = E('div', { class: 'ark-tm-core' }, [
				E('div', { class: 'ark-tm-core-top' }, [
					E('span', { class: 'ark-tm-core-name' }, [ _t('Núcleo') + ' ' + c.coreIdx ]),
					pctEl
				]),
				E('div', { class: 'ark-tm-bar-track' }, [ appBar, sirqBar ]),
				E('div', { class: 'ark-tm-core-sub' }, [ subLeft, subRight ])
			]);
			coreNodes.push({ card: card, pctEl: pctEl, appBar: appBar, sirqBar: sirqBar, subLeft: subLeft, subRight: subRight });
			return card;
		}));

		// RAM + Thermal Card
		const memUsedLabel = E('span', {}, [ '—' ]);
		const memUsedBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-app', style: 'width:0%;' });
		const memCacheLabel = E('span', {}, [ '—' ]);
		const memCacheBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-cache', style: 'width:0%;' });
		const memAvailLabel = E('strong', {}, [ '—' ]);
		const memSwapLabel = E('span', {}, [ '—' ]);
		const memSwapBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-sirq', style: 'width:0%;' });
		const memSwapRow = E('div', { class: 'ark-tm-mem-row', style: 'display:none;' }, [
			E('div', { class: 'ark-tm-mem-head' }, [ E('span', {}, [ _t('Swap / ZRAM') ]), memSwapLabel ]),
			E('div', { class: 'ark-tm-bar-track' }, [ memSwapBar ])
		]);
		const ctBarLabel = E('span', {}, [ '—' ]);
		const ctBar = E('div', { class: 'ark-tm-bar-fill ark-tm-bar-ok', style: 'width:0%;' });
		const thermalGrid = E('div', { class: 'ark-tm-thermal-grid' });

		// Network Card
		const netCanvas = E('canvas', { class: 'ark-tm-canvas' });
		const netPeakMeta = E('span', { class: 'ark-tm-card-meta' }, [ '' ]);
		const scopeOpts = [ E('option', { value: 'wan_all' }, [ _t('WAN Total (Agregado)') ]) ];
		this._wanTopo.wans.forEach(function(w) {
			scopeOpts.push(E('option', { value: 'wan:' + w.iface }, [ w.iface.toUpperCase() + ' (' + w.logicalDev + ')' ]));
		});
		scopeOpts.push(E('option', { value: 'lan' }, [ 'LAN (' + this._wanTopo.lanDev + ')' ]));
		this._radios.forEach(function(rad) {
			rad.ifnames.forEach(function(iObj) {
				scopeOpts.push(E('option', { value: iObj.ifname }, [ 'Wi-Fi ' + rad.bandLabel + ' (' + iObj.ifname + ')' ]));
			});
		});
		const netScopeSelect = E('select', {
			class: 'ark-tm-select',
			'aria-label': _t('Selecionar interface do gráfico'),
			change: function(ev) {
				self._netScope = ev.target.value;
				self._redrawNetChart();
			}
		}, scopeOpts);

		const ifaceTbody = E('tbody');
		const radioGrid = E('div', { class: 'ark-tm-radio-grid' });
		const wifiTbody = E('tbody');
		const procTbody = E('tbody');
		const procMeta = E('span', { class: 'ark-tm-card-meta' }, [ _t('Calculando CPU…') ]);
		const procSortBtns = [];
		const procSortSeg = E('div', { class: 'ark-tm-seg', role: 'group', 'aria-label': _t('Ordenar processos') },
			[
				{ key: 'cpu', label: '🔥 ' + _t('Maior CPU') },
				{ key: 'ram', label: '💾 ' + _t('Maior RAM') },
				{ key: 'name', label: '📋 ' + _t('Todos (A–Z)') }
			].map(function(opt) {
				const btn = E('button', {
					type: 'button',
					'data-proc-sort': opt.key,
					class: 'ark-tm-btn' + (self._procSort === opt.key ? ' is-active' : ''),
					click: function() {
						self._procSort = opt.key;
						procSortBtns.forEach(function(b) { b.classList.toggle('is-active', b === btn); });
						self._renderProcessesTable();
					}
				}, [ opt.label ]);
				procSortBtns.push(btn);
				return btn;
			})
		);
		const procSearch = E('input', {
			type: 'search',
			id: 'ark-tm-proc-search',
			class: 'ark-tm-search',
			placeholder: _t('Filtrar processo ou PID…'),
			'aria-label': _t('Filtrar processo ou PID'),
			input: function(ev) {
				self._procFilter = ev.target.value || '';
				self._renderProcessesTable();
			}
		});
		const procMoreBtn = E('button', {
			type: 'button',
			id: 'ark-tm-proc-more',
			class: 'ark-tm-btn ark-tm-btn-outline',
			style: 'display:none;',
			click: function() {
				self._procShowAll = !self._procShowAll;
				self._renderProcessesTable();
			}
		}, [ _t('Mostrar todos') ]);
		const procDetails = E('details', { open: '', class: 'ark-tm-acc-details ark-tm-proc-card' }, [
			E('summary', { class: 'ark-tm-acc-summary' }, [
				E('span', {}, [ _t('Processos Ativos & Consumo (CPU e RAM)') ]),
				procMeta
			]),
			E('div', { class: 'ark-tm-proc-toolbar' }, [
				procSortSeg,
				procSearch
			]),
			E('div', { class: 'ark-table-swipe-hint' }, [ '↔ ' + _t('Deslize a tabela para ver PID, % CPU e RAM RSS') ]),
			E('div', { class: 'ark-table-responsive', style: 'margin-top:8px;' }, [
				E('table', { class: 'ark-tm-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, [ _t('Processo') ]),
							E('th', {}, [ _t('PID / Estado') ]),
							E('th', {}, [ _t('Uso de CPU') ]),
							E('th', {}, [ _t('RAM Real (RSS)') ])
						])
					]),
					procTbody
				])
			]),
			E('div', { class: 'ark-tm-proc-foot' }, [ procMoreBtn ])
		]);
		procDetails.addEventListener('toggle', function() {
			if (procDetails.open) {
				self._lastProcAt = 0;
				self._pollProcessesIfOpen();
			}
		});

		const rootEl = E('div', { id: 'ark-tm-root', class: 'ark-tm-wrap' }, [
			E('div', { class: 'ark-tm-header' }, [
				E('div', { class: 'ark-tm-title-block' }, [
					E('div', { class: 'ark-tm-title-row' }, [
						E('h2', { class: 'ark-tm-title' }, [ _t('Telemetria em Tempo Real') ]),
						statusBadge,
						offloadBadge
					]),
					E('div', { class: 'ark-tm-subtitle' }, [
						modelName + ' · ' + (cpuInfo.cores || coresList.length) + ' ' + _t('núcleos') +
						(cpuInfo.freq_str ? (' · ' + cpuInfo.freq_str) : '') + ' · ' +
						(isEco ? _t('Perfil Econômico') : _t('Leitura Direta Zero-Fork'))
					]),
					rpcMeta
				]),
				E('div', { class: 'ark-tm-controls' }, [
					backCockpitBtn,
					cadSeg,
					pauseBtn,
					nocBtn
				])
			]),
			idleBanner,
			E('div', { class: 'ark-tm-kpi-grid' }, [ kCpu.card, kRam.card, kNet.card, kTemp.card, kCt.card ]),
			E('div', { class: 'ark-tm-grid-2' }, [
				E('div', { class: 'ark-tm-card' }, [
					E('div', { class: 'ark-tm-card-head' }, [
						E('h3', { class: 'ark-tm-card-title' }, [ _t('Processador e Carga por Núcleo') ]),
						cpuMeta
					]),
					E('div', { class: 'ark-tm-legend' }, [
						E('span', { class: 'ark-tm-legend-item' }, [ E('span', { class: 'ark-tm-swatch', style: 'background:#3b82f6;' }), [ _t('CPU Total') ] ]),
						E('span', { class: 'ark-tm-legend-item' }, [ E('span', { class: 'ark-tm-swatch', style: 'background:#f59e0b;' }), [ _t('SoftIRQ (Rede)') ] ]),
						cpuBottleneck
					]),
					E('div', { class: 'ark-tm-canvas-box' }, [ cpuCanvas ]),
					coresGrid
				]),
				E('div', { class: 'ark-tm-card' }, [
					E('div', { class: 'ark-tm-card-head' }, [
						E('h3', { class: 'ark-tm-card-title' }, [ _t('Memória RAM, Conntrack e Temperatura') ]),
						E('span', { class: 'ark-tm-card-meta' }, [ _t('Disponível:') + ' ', memAvailLabel ])
					]),
					E('div', { class: 'ark-tm-mem-rows' }, [
						E('div', { class: 'ark-tm-mem-row' }, [
							E('div', { class: 'ark-tm-mem-head' }, [ E('span', {}, [ _t('Uso Real (Processos & Kernel)') ]), memUsedLabel ]),
							E('div', { class: 'ark-tm-bar-track' }, [ memUsedBar ])
						]),
						E('div', { class: 'ark-tm-mem-row' }, [
							E('div', { class: 'ark-tm-mem-head' }, [ E('span', {}, [ _t('Buffers & Cache Reivindicável') ]), memCacheLabel ]),
							E('div', { class: 'ark-tm-bar-track' }, [ memCacheBar ])
						]),
						memSwapRow,
						E('div', { class: 'ark-tm-mem-row' }, [
							E('div', { class: 'ark-tm-mem-head' }, [ E('span', {}, [ _t('Tabela NAT (Conntrack)') ]), ctBarLabel ]),
							E('div', { class: 'ark-tm-bar-track' }, [ ctBar ])
						])
					]),
					E('div', { class: 'ark-tm-card-head', style: 'margin-top:4px;' }, [
						E('strong', { style: 'font-size:0.86rem;' }, [ _t('Sensores Térmicos ao Vivo') ]),
						E('span', { class: 'ark-tm-card-meta' }, [ _t('Atualização a cada 3s') ])
					]),
					thermalGrid
				])
			]),
			E('div', { class: 'ark-tm-card' }, [
				E('div', { class: 'ark-tm-card-head' }, [
					E('div', {}, [
						E('h3', { class: 'ark-tm-card-title' }, [ _t('Velocidade Real de Rede e Interfaces') ]),
						netPeakMeta
					]),
					netScopeSelect
				]),
				E('div', { class: 'ark-tm-legend' }, [
					E('span', { class: 'ark-tm-legend-item' }, [ E('span', { class: 'ark-tm-swatch', style: 'background:#38bdf8;' }), [ _t('Download (RX)') ] ]),
					E('span', { class: 'ark-tm-legend-item' }, [ E('span', { class: 'ark-tm-swatch', style: 'background:#34d399;' }), [ _t('Upload (TX)') ] ])
				]),
				E('div', { class: 'ark-tm-canvas-box' }, [ netCanvas ]),
				E('div', { class: 'ark-table-swipe-hint' }, [ '↔ ' + _t('Deslize a tabela para ver PPS, acumulado e drops') ]),
				E('div', { class: 'ark-table-responsive' }, [
					E('table', { class: 'ark-tm-table' }, [
						E('thead', {}, [
							E('tr', {}, [
								E('th', {}, [ _t('Interface') ]),
								E('th', {}, [ _t('Download') ]),
								E('th', {}, [ _t('Upload') ]),
								E('th', {}, [ _t('Pacotes/s (RX / TX)') ]),
								E('th', {}, [ _t('Acumulado') ]),
								E('th', {}, [ _t('Drops / Erros') ])
							])
						]),
						ifaceTbody
					])
				])
			]),
			E('div', { class: 'ark-tm-card' }, [
				E('div', { class: 'ark-tm-card-head' }, [
					E('h3', { class: 'ark-tm-card-title' }, [ _t('Wi-Fi em Tempo Real (Throughput no Ar & Clientes)') ]),
					E('span', { class: 'ark-tm-card-meta' }, [ _t('Rádios 1s · Estações 3s (sem scan ativo)') ])
				]),
				radioGrid,
				E('div', { class: 'ark-table-swipe-hint' }, [ '↔ ' + _t('Deslize a tabela para ver sinal, taxa PHY e tráfego') ]),
				E('div', { class: 'ark-table-responsive' }, [
					E('table', { class: 'ark-tm-table' }, [
						E('thead', {}, [
							E('tr', {}, [
								E('th', {}, [ _t('Cliente') ]),
								E('th', {}, [ _t('Banda') ]),
								E('th', {}, [ _t('Sinal / SNR') ]),
								E('th', {}, [ _t('Link PHY RX / TX') ]),
								E('th', {}, [ _t('Taxa Real Agora') ])
							])
						]),
						wifiTbody
					])
				])
			]),
			procDetails
		]);

		this._rootEl = rootEl;
		this._dom = {
			statusBadge: statusBadge,
			statusText: statusText,
			offloadBadge: offloadBadge,
			rpcMeta: rpcMeta,
			idleBanner: idleBanner,
			idleBannerMsg: idleBannerMsg,
			kpiCpuVal: kCpu.valEl,
			kpiCpuSub: kCpu.subEl,
			kpiRamVal: kRam.valEl,
			kpiRamSub: kRam.subEl,
			kpiNetVal: kNet.valEl,
			kpiNetSub: kNet.subEl,
			kpiTempVal: kTemp.valEl,
			kpiTempSub: kTemp.subEl,
			kpiCtVal: kCt.valEl,
			kpiCtSub: kCt.subEl,
			cpuCanvas: cpuCanvas,
			cpuMeta: cpuMeta,
			cpuBottleneck: cpuBottleneck,
			coreNodes: coreNodes,
			memUsedLabel: memUsedLabel,
			memUsedBar: memUsedBar,
			memCacheLabel: memCacheLabel,
			memCacheBar: memCacheBar,
			memAvailLabel: memAvailLabel,
			memSwapRow: memSwapRow,
			memSwapLabel: memSwapLabel,
			memSwapBar: memSwapBar,
			ctBarLabel: ctBarLabel,
			ctBar: ctBar,
			thermalGrid: thermalGrid,
			netCanvas: netCanvas,
			netPeakMeta: netPeakMeta,
			ifaceTbody: ifaceTbody,
			radioGrid: radioGrid,
			wifiTbody: wifiTbody,
			procDetails: procDetails,
			procMeta: procMeta,
			procMoreBtn: procMoreBtn,
			procTbody: procTbody
		};

		this._updateOffloadBadge();
		this._updateStatusUi();
		this._renderThermalSensors(this._sensors);

		if (loaded) {
			if (loaded.procRaw) {
				try {
					this._applyProcessSnapshot(JSON.parse(loaded.procRaw));
					this._renderProcessesTable();
				} catch(e) {}
			}
			this._applyTickSnapshot({
				uptimeRaw: loaded.uptimeRaw,
				statRaw: loaded.statRaw,
				memRaw: loaded.memRaw,
				loadRaw: loaded.loadRaw,
				netDevRaw: loaded.netDevRaw,
				conntrackCountRaw: loaded.conntrackCount
			}, 0);
		}

		// Listeners limpos com AbortController (+ suporte a bfcache via pageshow)
		this._bindLifecycleListeners();

		// Dispara 1º ciclo rápido após 250ms para obter deltas de taxa imediatamente
		if (typeof window !== 'undefined' && window.setTimeout) {
			this._timer = window.setTimeout(L.bind(this._pollOnce, this), 250);
		}
		return rootEl;
	}
});
