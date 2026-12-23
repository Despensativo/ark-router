var _t = (typeof _t === 'function') ? _t : function(s) { return typeof translateText === 'function' ? translateText(s) : s; };
function iface(dump, name) {
	if (!dump) return {};
	if (Array.isArray(dump.interface)) return dump.interface.find(function(x) { return x && x.interface === name; }) || {};
	if (Array.isArray(dump)) return dump.find(function(x) { return x && x.interface === name; }) || {};
	if (dump[name] && typeof dump[name] === 'object') return dump[name];
	return {};
}
function values(config) { return config && config.values || {}; }
function formatPortSpeedMbps(mbps) {
	const n = Number(mbps) || 0;
	if (n <= 0) return '';
	if (n >= 1000) {
		const g = n / 1000;
		const str = (Math.abs(g - Math.round(g)) < 0.01) ? String(Math.round(g)) : g.toFixed(1).replace(/\.0$/, '');
		return str + ' Gbps';
	}
	return String(Math.round(n)) + ' Mbps';
}
function maxSpeedLabelFromMbps(mbps) {
	const n = Number(mbps) || 0;
	if (n >= 100000) return '100G';
	if (n >= 40000) return '40G';
	if (n >= 25000) return '25G';
	if (n >= 10000) return '10G';
	if (n >= 5000) return '5G';
	if (n >= 2500) return '2.5G';
	if (n >= 1000) return '1G';
	if (n >= 100) return '100M';
	if (n >= 10) return '10M';
	return '1G';
}
function portSpeedBadgeClass(maxSpeed) {
	const s = String(maxSpeed || '1G').toUpperCase();
	if (s === '100G' || s === '40G' || s === '25G' || s === '10G') return 'speed-10000';
	if (s === '5G') return 'speed-5000';
	if (s === '2.5G') return 'speed-2500';
	if (s === '100M') return 'speed-100';
	if (s === '10M') return 'speed-10';
	return 'speed-1000';
}
function naturalPortCompare(a, b, orderMap) {
	const sa = String(a || ''), sb = String(b || '');
	if (orderMap && orderMap[sa] != null && orderMap[sb] != null && orderMap[sa] !== orderMap[sb]) {
		return Number(orderMap[sa]) - Number(orderMap[sb]);
	}
	const ra = sa.split(/([0-9]+)/), rb = sb.split(/([0-9]+)/);
	const len = Math.max(ra.length, rb.length);
	for (let i = 0; i < len; i++) {
		const pa = ra[i] || '', pb = rb[i] || '';
		if (pa === pb) continue;
		const na = /^[0-9]+$/.test(pa), nb = /^[0-9]+$/.test(pb);
		if (na && nb) return Number(pa) - Number(pb);
		return pa < pb ? -1 : 1;
	}
	return 0;
}
function isWan1DisabledAllLan(data) {
	const net = values((data || {}).networkConfig);
	return !!(net.ark_ports && String(net.ark_ports.wan1_disabled) === '1');
}
function getPortTopology(data) {
	const hwInfo = (data && data.hardwareInfo) || {};
	return hwInfo.port_topology || {};
}
function getNativeWanPort(data) {
	const topo = getPortTopology(data);
	if (topo && topo.native_wan_dev) return topo.native_wan_dev;
	const net = values((data || {}).networkConfig);
	if (net.ark_ports && net.ark_ports.saved_native_wan_dev) {
		return (topo.arch === 'swconfig' || Object.keys(net).some(function(k){ return net[k] && net[k]['.type'] === 'switch_vlan'; }))
			? 'wan' : net.ark_ports.saved_native_wan_dev;
	}
	const hwPorts = (data && data.hardwareInfo && data.hardwareInfo.ports) || {};
	const hwNative = Object.keys(hwPorts).find(function(k) { return hwPorts[k] && hwPorts[k].native_role === 'wan'; });
	if (hwNative) return hwNative;
	const lp = (data && data.lanPorts) || [];
	for (let i = 0; i < lp.length; i++) {
		if (lp[i] === 'eth1' || lp[i] === 'lan5' || lp[i] === 'port5' || lp[i] === 'wan' || lp[i] === 'eth0.2') return lp[i];
	}
	if (hwPorts.eth1 || (net.wan && net.wan.device === 'eth1')) return 'eth1';
	if (hwPorts.wan) return 'wan';
	return 'eth1';
}
function getPortMeta(data, device) {
	const hwPorts = (data && data.hardwareInfo && data.hardwareInfo.ports) || {};
	const topo = getPortTopology(data);
	const nativeWan = topo.native_wan_dev || '';
	const raw = String(device || '').replace(/@.+/, '');
	const base = /^([^.]+)\.[0-9]+$/.test(raw) ? raw.split('.')[0] : raw;
	let p = hwPorts[raw] || hwPorts[base] || null;
	if (!p && (raw === 'wan' || raw === 'wan1' || raw === 'eth0.2')) {
		p = (nativeWan && hwPorts[nativeWan]) || hwPorts.wan || hwPorts.eth1 || hwPorts.port5 || hwPorts.lan5 || null;
	}
	if (!p && raw === 'eth1.1') p = hwPorts.lan1 || hwPorts.port1 || null;
	if (!p && raw === 'eth1.2') p = hwPorts.lan2 || hwPorts.port2 || null;
	const rawSpdMatch = p && String(p.speed || '').match(/[0-9]+/);
	const speedMbps = Number((p && p.speed_mbps) || (rawSpdMatch ? rawSpdMatch[0] : 0)) || 0;
	const maxMbps = Number((p && p.max_speed_mbps) || 0) || (p && p.max_speed === '10G' ? 10000 : (p && p.max_speed === '5G' ? 5000 : (p && p.max_speed === '2.5G' ? 2500 : (p && p.max_speed === '100M' ? 100 : (p && p.max_speed === '10M' ? 10 : 0)))));
	const maxSpeed = (p && p.max_speed) || (maxMbps > 0 ? maxSpeedLabelFromMbps(maxMbps) : ((raw === 'eth1' || base === 'eth1' || raw.indexOf('2.5') >= 0) ? '2.5G' : '1G'));
	const effMaxMbps = maxMbps || (maxSpeed === '2.5G' ? 2500 : 1000);
	const carrier = !!(p && p.carrier);
	const degraded = !!(p && (p.link_degraded === true || (carrier && speedMbps > 0 && effMaxMbps > 0 && speedMbps < effMaxMbps)));
	return {
		dev: base || raw,
		label: (p && p.label) || '',
		max_speed: maxSpeed,
		max_speed_mbps: effMaxMbps,
		speed: p ? p.speed : '',
		speed_mbps: speedMbps,
		carrier: carrier,
		duplex: (p && p.duplex) || '',
		link_degraded: degraded,
		native_role: (p && p.native_role) || '',
		current_role: (p && p.current_role) || '',
		wan_iface: (p && p.wan_iface) || '',
		bus: (p && p.bus) || '',
		order: (p && p.order) || null,
		remapped: !!(p && p.remapped)
	};
}
function lanPortsFromNetwork(networkConfig, hardwareInfo) {
	const net=values(networkConfig), ports=[], seen={};
	Object.keys(net).forEach(function(k) {
		const s=net[k]||{};
		if(s['.type']==='device'&&s.name==='br-lan') {
			const p=Array.isArray(s.ports)?s.ports:String(s.ports||'').split(/\s+/);
			p.forEach(function(port){ if(port&&!seen[port]){seen[port]=1;ports.push(port);} });
		} else if(s['.type']==='interface'&&k==='lan'&&s.ifname) {
			const p=Array.isArray(s.ifname)?s.ifname:String(s.ifname||'').split(/\s+/);
			p.forEach(function(port){ if(port&&!seen[port]){seen[port]=1;ports.push(port);} });
		} else if(s['.type']==='switch_vlan') {
			const p=Array.isArray(s.ports)?s.ports:String(s.ports||'').split(/\s+/);
			p.forEach(function(port){
				const clean=String(port||'').replace(/t$/,'');
				if(clean && clean !== '0' && !seen['lan'+clean]) {
					seen['lan'+clean]=1;
					ports.push('lan'+clean);
				}
			});
		}
	});
	// Se existirem interfaces físicas particionadas (ex: eth1.1 e eth1.2 no IPQ5332)
	// remove os aliases redundantes de switch (lan1, lan2) mantendo os nomes reais de interface
	const hasVlanDevs = ports.some(function(p){ return /^eth[0-9]+\.[0-9]+$/i.test(p); });
	let result = ports;
	if (hasVlanDevs) {
		result = ports.filter(function(p){ return !/^lan[0-9]+$/i.test(p); });
	}
	if(!result.length) ['lan1','lan2','lan3','lan4'].forEach(function(port){result.push(port);});
	const isWanToLan = !!(net.autowan && String(net.autowan.wan_to_lan) === '1');
	const isWanPromoted = !!(net.autowan && String(net.autowan.wan_promoted) === '1');
	const isAllLan = !!(net.ark_ports && String(net.ark_ports.wan1_disabled) === '1');
	if ((isWanToLan && !isWanPromoted) || isAllLan) {
		const wanDev = (net.ark_ports && net.ark_ports.saved_wan_dev) || (net.wan && (net.wan.ark_phys_port || net.wan.device || net.wan.ifname)) || '';
		const cleanWanDev = String(wanDev).replace(/\.[0-9]+$/, '');
		const targetPort = (wanDev === 'eth0.2' || !wanDev) ? 'wan' : cleanWanDev;
		if (targetPort && result.indexOf(targetPort) === -1 && result.indexOf(wanDev) === -1) {
			result.push(targetPort);
		}
	}
	const hwPorts = (hardwareInfo && hardwareInfo.ports) || {};
	const orderedList = (hardwareInfo && hardwareInfo.port_topology && hardwareInfo.port_topology.ordered_ports) || [];
	const orderMap = {};
	orderedList.forEach(function(name, i) { orderMap[name] = i + 1; });
	Object.keys(hwPorts).forEach(function(name) {
		if (hwPorts[name] && hwPorts[name].order && !orderMap[name]) {
			orderMap[name] = hwPorts[name].order;
		}
	});
	return result.slice().sort(function(a, b) {
		return naturalPortCompare(a, b, orderMap);
	});
}
function portLabel(port, data) {
	if (!port) return _t('PORTA');
	if (data) {
		const meta = getPortMeta(data, port);
		if (meta && meta.label) return _t(meta.label);
	}
	if (port === 'eth1.1') return 'LAN 1';
	if (port === 'eth1.2') return 'LAN 2';
	if (port === 'lan5' || port === 'port5' || port === 'wan' || port === 'eth0.2') return _t('PORTA WAN');
	if (port === 'eth1') return _t('PORTA WAN (ETH1)');
	const m=String(port||'').match(/^lan([0-9]+)$/i);
	if (m) return 'LAN '+m[1];
	const pm=String(port||'').match(/^port([0-9]+)$/i);
	if (pm) return _t('Porta %s').replace('%s', pm[1]);
	const sm=String(port||'').match(/^sfp([0-9]+)$/i);
	if (sm) return 'SFP '+sm[1];
	const um=String(port||'').match(/^usb([0-9]+)$/i);
	if (um) return 'USB '+um[1];
	return String(port||_t('porta')).toUpperCase();
}
function portDomId(port) { return String(port||'port').replace(/[^A-Za-z0-9_-]/g,'_'); }
function isCompanionOrVirtualIpv6Wan(name, cfg, live) {
	const n = String(name || '').toLowerCase();
	if (n === 'wan6' || /_6$/i.test(n) || /^wan[0-9]*_6$/i.test(n)) return true;
	const proto = String((cfg && cfg.proto) || (live && live.proto) || '').toLowerCase();
	if (proto === 'dhcpv6' || proto === '6to4') return true;
	if ((proto === '6in4' || proto === '6rd') && /6$/i.test(n)) return true;
	const dev = String((cfg && cfg.device) || (live && (live.l3_device || live.device)) || '');
	if (dev.charAt(0) === '@') return true;
	return false;
}

const ARK_SUPPORTED_WAN_PROTO_RE = /^(dhcp|pppoe|static|dslite|map|464xlat|6rd|6in4|qmi|mbim|ncm|modemmanager|wwan|pppoa)$/i;
const ARK_TUNNEL_WAN_PROTO_RE = /^(dslite|map|464xlat|6rd|6in4)$/i;

const ARK_WAN_MEDIA_OPTIONS = [
	{ value: 'auto', get label() { return _t('Automático (Padrão Seguro)'); } },
	{ value: 'ftth_pon', get label() { return _t('Fibra Óptica (FTTH / GPON / XGS-PON)'); } },
	{ value: 'docsis', get label() { return _t('Cabo Coaxial (DOCSIS — Claro/NET, Xfinity, Vodafone)'); } },
	{ value: 'vdsl_ptm', get label() { return _t('VDSL2 / G.fast (PTM)'); } },
	{ value: 'adsl_atm', get label() { return _t('ADSL / ADSL2+ (ATM Antigo)'); } },
	{ value: 'starlink_leo', get label() { return _t('Starlink (Satélite LEO)'); } },
	{ value: 'lte_5g_fwa', get label() { return _t('4G / 5G FWA (Modem Celular)'); } },
	{ value: 'wisp_radio', get label() { return _t('Rádio Fixo / WISP'); } },
	{ value: 'ethernet_direct', get label() { return _t('Ethernet Direta / Link Dedicado'); } }
];

function arkNormalizeWanMedia(val) {
	const raw = String(val || '').trim().toLowerCase();
	if (!raw || raw === 'auto' || raw === 'custom') return 'auto';
	if (raw === 'ftth_pon' || raw === 'xpon_bridge' || raw === 'xpon_vlan' || raw === 'ftth' || raw === 'fiber' || raw === 'fibra') return 'ftth_pon';
	if (raw === 'docsis' || raw === 'dhcp_cable' || raw === 'cable' || raw === 'hfc') return 'docsis';
	if (raw === 'vdsl_ptm' || raw === 'vdsl' || raw === 'vdsl2' || raw === 'gfast' || raw === 'ptm') return 'vdsl_ptm';
	if (raw === 'adsl_atm' || raw === 'adsl' || raw === 'adsl2' || raw === 'atm') return 'adsl_atm';
	if (raw === 'starlink_leo' || raw === 'mobile_starlink' || raw === 'starlink') return 'starlink_leo';
	if (raw === 'lte_5g_fwa' || raw === 'lte' || raw === '5g' || raw === '4g' || raw === 'cellular' || raw === 'fwa' || raw === 'mobile') return 'lte_5g_fwa';
	if (raw === 'wisp_radio' || raw === 'wisp' || raw === 'radio') return 'wisp_radio';
	if (raw === 'ethernet_direct' || raw === 'ethernet' || raw === 'direct' || raw === 'dedicated_static') return 'ethernet_direct';
	return 'auto';
}

function arkWanMediaLabel(val) {
	const norm = arkNormalizeWanMedia(val);
	const found = ARK_WAN_MEDIA_OPTIONS.find(function(opt) { return opt.value === norm; });
	return found ? found.label : ARK_WAN_MEDIA_OPTIONS[0].label;
}

function arkWanMediaSelectItems() {
	return ARK_WAN_MEDIA_OPTIONS.map(function(opt) { return [opt.value, opt.label]; });
}

function arkWanProtoLabel(proto) {
	const p = String(proto || 'dhcp').trim().toLowerCase();
	if (p === 'dhcp') return _t('DHCP automático');
	if (p === 'pppoe') return 'PPPoE';
	if (p === 'static') return _t('IP fixo / estático');
	if (p === 'dslite') return _t('DS-Lite (IPv4 sobre IPv6)');
	if (p === 'map') return _t('MAP-E / MAP-T (Túnel IPv6)');
	if (p === '464xlat') return _t('464XLAT (CLAT IPv6)');
	if (p === '6rd') return '6rd';
	if (p === '6in4') return '6in4';
	if (p === 'qmi') return _t('Modem Celular (QMI)');
	if (p === 'mbim') return _t('Modem Celular (MBIM)');
	if (p === 'ncm') return _t('Modem Celular (NCM)');
	if (p === 'modemmanager') return _t('Modem Celular (ModemManager)');
	if (p === 'wwan') return _t('Modem Celular (WWAN)');
	if (p === 'pppoa') return _t('ADSL (PPPoA)');
	return p.toUpperCase();
}

function arkDetectWanTunnel(wanName, netCfg) {
	const net = netCfg || {};
	const cfg = net[wanName] || {};
	const checkProto = function(sec) {
		const p = String((sec && sec.proto) || '').toLowerCase();
		if (p === 'dslite') return 'dslite';
		if (p === 'map') return String((sec && sec.type) || '').toLowerCase() === 'map-t' ? 'mapt' : 'mape';
		if (p === '464xlat') return '464xlat';
		if (p === '6rd') return '6rd';
		if (p === '6in4') return '6in4';
		return 'none';
	};
	const direct = checkProto(cfg);
	if (direct !== 'none') return direct;
	const keys = Object.keys(net);
	for (let i = 0; i < keys.length; i++) {
		const sec = net[keys[i]] || {};
		const t = checkProto(sec);
		if (t === 'none') continue;
		const tl = String(sec.tunlink || '').toLowerCase();
		if (!tl || tl === wanName || (wanName === 'wan' && (tl === 'wan6' || tl === 'wan_6')) || tl === (wanName + '6') || tl === (wanName + '_6')) {
			return t;
		}
	}
	return 'none';
}

function arkResolveWanShapeDev(wanName, cfg, live, netCfg, dump) {
	const c = cfg || {};
	const l = live || {};
	const net = netCfg || {};
	const p = String(c.proto || l.proto || '').toLowerCase();
	if (ARK_TUNNEL_WAN_PROTO_RE.test(p)) {
		const tlName = String(c.tunlink || (wanName === 'wan' ? 'wan6' : (wanName + '6')));
		const tlCfg = net[tlName] || {};
		const tlLive = iface(dump || {}, tlName);
		let outerDev = String(tlLive.l3_device || tlLive.device || tlCfg.device || '');
		if (outerDev.charAt(0) === '@') {
			const parentName = outerDev.slice(1);
			const pLive = iface(dump || {}, parentName);
			const pCfg = net[parentName] || {};
			outerDev = String(pLive.l3_device || pLive.device || pCfg.device || outerDev);
		}
		if (outerDev && outerDev.charAt(0) !== '@') return outerDev;
	}
	const isUp = !!l.up || (Array.isArray(l['ipv4-address']) && l['ipv4-address'].length > 0);
	return String(l.l3_device || (p === 'pppoe' && isUp ? ('pppoe-' + wanName) : '') || l.device || c.device || c.ifname || wanName);
}

function arkWanRecommendedFraming(media, proto, hasVlan) {
	const m = arkNormalizeWanMedia(media);
	const p = String(proto || 'dhcp').toLowerCase();
	const vlanAdd = hasVlan ? 4 : 0;
	let linklayer = 'ethernet', overhead = 18, mpu = 64, extra = 'none';
	if (m === 'docsis') {
		overhead = 18 + vlanAdd + (p === 'pppoe' ? 8 : 0);
		mpu = 64;
	} else if (m === 'ftth_pon') {
		overhead = (p === 'pppoe' ? 44 : 38) + vlanAdd;
		mpu = 84;
	} else if (m === 'vdsl_ptm') {
		overhead = (p === 'pppoe' ? 30 : 22) + vlanAdd;
		mpu = 64;
		extra = 'ptm';
	} else if (m === 'adsl_atm') {
		linklayer = 'atm';
		overhead = (p === 'pppoa') ? 10 : (p === 'pppoe' ? 44 : 32);
		mpu = 0;
	} else if (m === 'starlink_leo' || m === 'lte_5g_fwa' || m === 'wisp_radio') {
		overhead = 18 + vlanAdd + (p === 'pppoe' ? 8 : 0);
		mpu = 64;
	} else if (m === 'ethernet_direct') {
		overhead = 38 + vlanAdd + (p === 'pppoe' ? 8 : 0);
		mpu = 84;
	} else {
		if (p === 'pppoe') {
			overhead = 44 + vlanAdd;
			mpu = 84;
		} else {
			overhead = 18 + vlanAdd;
			mpu = 64;
		}
	}
	let overheadVal = (linklayer === 'atm') ? ('atm|' + overhead) : (extra === 'ptm' ? ('ptm|' + overhead) : ('ethernet|' + overhead));
	return { linklayer: linklayer, overhead: overhead, mpu: mpu, extra_keyword: extra, overheadVal: overheadVal };
}

function arkWanAutoSummaryText(media, proto, hasVlan, tunnelType) {
	const m = arkNormalizeWanMedia(media);
	const f = arkWanRecommendedFraming(m, proto, hasVlan);
	let base = '';
	if (m === 'adsl_atm') {
		base = _t('SQM automático: ATM %sB (célula 53B) • rtt 100ms').replace('%s', f.overhead);
	} else if (m === 'vdsl_ptm') {
		base = _t('SQM automático: VDSL2 PTM %sB / MPU %s • rtt 100ms').replace('%s', f.overhead).replace('%s', f.mpu);
	} else if (m === 'starlink_leo') {
		base = _t('SQM automático: %sB / MPU %s • rtt 150ms • banda variável (autorate recomendado)').replace('%s', f.overhead).replace('%s', f.mpu);
	} else if (m === 'lte_5g_fwa') {
		base = _t('SQM automático: %sB / MPU %s • rtt 150ms • banda variável (4G/5G)').replace('%s', f.overhead).replace('%s', f.mpu);
	} else {
		base = _t('SQM automático: %sB / MPU %s • rtt 100ms').replace('%s', f.overhead).replace('%s', f.mpu);
	}
	if (tunnelType && tunnelType !== 'none') {
		base += ' • ' + _t('PPE desativado automaticamente para compatibilidade com túnel');
	}
	return base;
}

function getActiveWanList(data) {
	if (isSatelliteOrAp(data)) return [];
	if (data && Array.isArray(data.activeWans) && data.activeWans.length > 0) return data.activeWans;
	const net=values((data||{}).networkConfig), dump=(data||{}).interfaces||{}, list=[], seen={};
	const isWanToLan = !!(net.autowan && String(net.autowan.wan_to_lan) === '1');
	const isWanPromoted = !!(net.autowan && String(net.autowan.wan_promoted) === '1');
	const isAllLan = !!(net.ark_ports && String(net.ark_ports.wan1_disabled) === '1');
	const wanDisabled = isAllLan || (isWanToLan && !isWanPromoted);
	const otherWans = Object.keys(net).filter(function(k){
		if (!/^(?:wan|wwan)([0-9]*)$/i.test(k) || k === 'wan') return false;
		const cfg = net[k] || {}, live = iface(dump, k);
		if (isCompanionOrVirtualIpv6Wan(k, cfg, live)) return false;
		const proto = String(cfg.proto || live.proto || ''), dev = arkResolveWanShapeDev(k, cfg, live, net, dump);
		return proto !== 'none' && proto && (dev || ARK_TUNNEL_WAN_PROTO_RE.test(proto));
	});
	// Se a porta WAN1 opera como LAN (tudo LAN ou Auto-WAN) e existe outra WAN (ex: WAN2),
	// não exibe a WAN1 como um card vazio no topo. Caso contrário, exibe para permitir reativação em 1 clique.
	if (!wanDisabled || !otherWans.length) {
		const w1Cfg = net.wan || {}, w1Live = iface(dump, 'wan');
		list.push({
			iface:'wan',
			label:'WAN1',
			domId:'wan1',
			isPrimary:true,
			disabledAllLan: isAllLan,
			device:(w1Cfg.ark_phys_port||w1Cfg.device||w1Cfg.ifname)||arkResolveWanShapeDev('wan', w1Cfg, w1Live, net, dump)||'wan',
			shape_dev: arkResolveWanShapeDev('wan', w1Cfg, w1Live, net, dump),
			ark_wan_media: arkNormalizeWanMedia(w1Cfg.ark_wan_media),
			tunnel_type: arkDetectWanTunnel('wan', net)
		});
		seen.wan=1;
	}
	Object.keys(net).filter(function(k){
		if (!/^(?:wan|wwan)([0-9]*)$/i.test(k) || k === 'wan') return false;
		const cfg = net[k] || {}, live = iface(dump, k);
		if (isCompanionOrVirtualIpv6Wan(k, cfg, live)) return false;
		return true;
	})
		.sort(function(a,b){ return Number(a.replace(/\D/g,'')) - Number(b.replace(/\D/g,'')); })
		.forEach(function(name){
			const cfg=net[name]||{}, live=iface(dump,name);
			const proto=String(cfg.proto||live.proto||'');
			const dev=arkResolveWanShapeDev(name, cfg, live, net, dump);
			if(proto==='none' || proto==='dhcpv6' || !proto || (!dev && !ARK_TUNNEL_WAN_PROTO_RE.test(proto)) || dev.charAt(0) === '@') return;
			const num=name.replace(/\D/g,'');
			const ifaceKey=name.toLowerCase();
			const lbl = /^wwan/i.test(name) ? name.toUpperCase() : ('WAN' + (num || ''));
			if(!seen[ifaceKey]){
				seen[ifaceKey]=1;
				list.push({
					iface:ifaceKey,
					label:lbl,
					domId:ifaceKey,
					isPrimary:false,
					device:dev,
					shape_dev:dev,
					ark_wan_media: arkNormalizeWanMedia(cfg.ark_wan_media),
					tunnel_type: arkDetectWanTunnel(name, net)
				});
			}
		});
	return list;
}
function getNextAvailableWan(data) {
	const net=values((data||{}).networkConfig);
	let n = 2;
	while (true) {
		if (n === 6) { n++; continue; }
		const name = 'wan' + n;
		const cfg = net[name] || {};
		const proto = String(cfg.proto || '');
		const dev = String(cfg.device || '');
		if (proto === 'none' || !proto || !dev) {
			return { iface: name, label: 'WAN' + n, num: n };
		}
		n++;
	}
}
function wan2IsLan(data) {
	const cfg=(values((data||{}).networkConfig).wan2)||{}, i=iface((data||{}).interfaces,'wan2');
	return !i.up&&(cfg.proto==='none'||!cfg.proto||!cfg.device);
}
function isHubMode(data) {
	const globalCaps = (typeof window !== 'undefined' && (window.EQUIPE_CAPABILITIES || window._arkCapabilities)) || null;
	if (!data && globalCaps) {
		return globalCaps.role === 'hub' || globalCaps.network_mode === 'hub';
	}
	if (!data) return false;
	const dashboardCfg = values((data || {}).equipeDashboardConfig || (data || {}).dashboardConfig);
	const generalRole = (dashboardCfg.general && dashboardCfg.general.role) || (dashboardCfg.mesh && dashboardCfg.mesh.role) || (dashboardCfg.main && dashboardCfg.main.role) || '';
	if (generalRole === 'hub') return true;
	const dashNetMode = (dashboardCfg.main && dashboardCfg.main.network_mode) || (dashboardCfg.general && dashboardCfg.general.network_mode) || '';
	if (dashNetMode === 'hub') return true;
	const netCfg = values((data || {}).networkConfig);
	if (netCfg && netCfg.general && netCfg.general.network_mode === 'hub') return true;
	let lanStatus = (data || {}).lanStatus;
	if (lanStatus && typeof lanStatus.stdout === 'string') {
		try { lanStatus = JSON.parse(lanStatus.stdout); } catch(e) {}
	}
	if (lanStatus && (lanStatus.mode === 'hub' || lanStatus.network_mode === 'hub')) return true;
	if (globalCaps && (globalCaps.role === 'hub' || globalCaps.network_mode === 'hub')) return true;
	return false;
}

function isSatelliteOrAp(data) {
	const globalCaps = (typeof window !== 'undefined' && (window.EQUIPE_CAPABILITIES || window._arkCapabilities)) || null;
	const evalCaps = function(caps) {
		if (!caps) return null;
		if (caps.network_mode === 'ap' || caps.network_mode === 'hub' || caps.network_mode === 'satellite') return true;
		if (caps.network_mode === 'router') return false;
		if (caps.operation_profile === 'ap' || caps.operation_profile === 'hub' || caps.operation_profile === 'satellite') return true;
		if (caps.role === 'secondary' || caps.role === 'satellite' || caps.role === 'ap' || caps.role === 'hub') return true;
		if (caps.role === 'master' || caps.role === 'primary' || caps.role === 'gateway') return false;
		return null;
	};
	if (!data) {
		return evalCaps(globalCaps) === true;
	}
	const dashboardCfg = values((data || {}).equipeDashboardConfig || (data || {}).dashboardConfig);
	const dashNetMode = (dashboardCfg.main && dashboardCfg.main.network_mode) || (dashboardCfg.general && dashboardCfg.general.network_mode) || '';
	if (dashNetMode === 'ap' || dashNetMode === 'hub' || dashNetMode === 'satellite') return true;
	if (dashNetMode === 'router') return false;
	const netCfg = values((data || {}).networkConfig);
	if (netCfg && netCfg.general && (netCfg.general.network_mode === 'ap' || netCfg.general.network_mode === 'hub' || netCfg.general.network_mode === 'satellite')) return true;
	if (netCfg && netCfg.general && netCfg.general.network_mode === 'router') return false;
	let lanStatus = (data || {}).lanStatus;
	if (lanStatus && typeof lanStatus.stdout === 'string') {
		try { lanStatus = JSON.parse(lanStatus.stdout); } catch(e) {}
	}
	if (lanStatus && (lanStatus.network_mode === 'ap' || lanStatus.network_mode === 'hub' || lanStatus.mode === 'ap' || lanStatus.mode === 'hub')) return true;
	const dashOpProfile = (dashboardCfg.main && dashboardCfg.main.operation_profile) || (dashboardCfg.general && dashboardCfg.general.operation_profile) || '';
	if (dashOpProfile === 'ap' || dashOpProfile === 'hub' || dashOpProfile === 'satellite') return true;
	const generalRole = (dashboardCfg.general && dashboardCfg.general.role) || (dashboardCfg.mesh && dashboardCfg.mesh.role) || (dashboardCfg.main && dashboardCfg.main.role) || '';
	if (generalRole === 'secondary' || generalRole === 'satellite' || generalRole === 'ap' || generalRole === 'hub') return true;
	if (generalRole === 'master' || generalRole === 'primary' || generalRole === 'gateway') return false;
	const lanGw = (lanStatus && lanStatus.gateway) || (netCfg && netCfg.lan && netCfg.lan.gateway) || '';
	if (lanStatus && (lanStatus.dhcp_disabled || lanStatus.dhcp_enabled === false) && lanGw) return true;
	const dhcpCfg = values((data || {}).dhcpConfig || (data || {}).dhcpLeasesConfig || (data || {}).dhcp);
	const dhcpLanIgnore = dhcpCfg && dhcpCfg.lan && String(dhcpCfg.lan.ignore) === '1';
	if (dhcpLanIgnore && lanGw) return true;
	const capsRes = evalCaps(globalCaps);
	if (capsRes !== null) return capsRes;
	return false;
}

function sqmWanProfiles(data) {
	const net=values((data||{}).networkConfig), dump=(data||{}).interfaces||{}, result=[], seen={};
	const dashCfg = values((data||{}).equipeDashboardConfig || (data||{}).dashboardConfig);
	const dashMain = dashCfg.main || {};
	const dashStarlink = String(dashMain.starlink_mode || '') === '1';
	const dashWanProf = dashMain.wan_profile || '';
	const apiWans = (data && Array.isArray(data.activeWans)) ? data.activeWans : [];
	const apiMap = {};
	apiWans.forEach(function(item) { if (item && item.iface) apiMap[item.iface] = item; });
	const audit = (data && (data.sqmAudit || data.sqmStatus)) || null;
	Object.keys(net).filter(function(name){return /^(?:wan|wwan)(?:[0-9]+)?$/i.test(name);}).sort(function(a,b){
		if(a==='wan')return -1;
		if(b==='wan')return 1;
		const aW = /^wwan/i.test(a) ? 1 : 0, bW = /^wwan/i.test(b) ? 1 : 0;
		if (aW !== bW) return aW - bW;
		return Number(a.replace(/\D/g,'')) - Number(b.replace(/\D/g,''));
	}).forEach(function(name){
		const cfg=net[name]||{}, live=iface(dump,name), proto=String(cfg.proto||live.proto||'').toLowerCase();
		const hasIpv4=Array.isArray(live['ipv4-address'])&&live['ipv4-address'].length>0;
		const hasIpv6=Array.isArray(live['ipv6-address'])&&live['ipv6-address'].length>0;
		if(isCompanionOrVirtualIpv6Wan(name, cfg, live) || proto==='none'||proto==='dhcpv6'||(!ARK_SUPPORTED_WAN_PROTO_RE.test(proto)&&!hasIpv4))return;
		const section=name==='wan'?'wan1':name.toLowerCase();if(seen[section])return;seen[section]=1;
		const isUp=!!live.up||hasIpv4||hasIpv6;
		const apiWan = apiMap[name] || {};
		const auditMatch = (audit && name === 'wan') ? audit : {};
		const shapeDev = String(apiWan.shape_dev || auditMatch.shape_dev || arkResolveWanShapeDev(name, cfg, live, net, dump));
		const wanMedia = arkNormalizeWanMedia(apiWan.ark_wan_media || cfg.ark_wan_media || auditMatch.ark_wan_media || (dashStarlink && name === 'wan' ? 'starlink_leo' : '') || (name === 'wan' ? dashWanProf : ''));
		const tunnelType = String(apiWan.tunnel_type || auditMatch.tunnel_type || arkDetectWanTunnel(name, net) || 'none');
		result.push({
			network: name,
			section: section,
			label: name==='wan' ? 'WAN1' : name.toUpperCase(),
			device: shapeDev,
			shape_dev: shapeDev,
			online: isUp,
			proto: proto,
			ark_wan_media: wanMedia,
			tunnel_type: tunnelType
		});
	});
	if (!result.length) {
		const wCfg = net.wan || {};
		const wLive = iface(dump, 'wan');
		const apiWan = apiMap.wan || {};
		const auditMatch = audit || {};
		const defaultDev = String(apiWan.shape_dev || auditMatch.shape_dev || arkResolveWanShapeDev('wan', wCfg, wLive, net, dump) || 'eth0');
		result.push({
			network: 'wan',
			section: 'wan1',
			label: 'WAN1',
			device: defaultDev,
			shape_dev: defaultDev,
			online: false,
			proto: String(wCfg.proto || 'dhcp').toLowerCase(),
			ark_wan_media: arkNormalizeWanMedia(apiWan.ark_wan_media || wCfg.ark_wan_media || auditMatch.ark_wan_media || (dashStarlink ? 'starlink_leo' : '') || dashWanProf),
			tunnel_type: String(apiWan.tunnel_type || auditMatch.tunnel_type || arkDetectWanTunnel('wan', net) || 'none')
		});
	}
	return result;
}
function arkParseSqmMargin(rawMode, hasPlan) {
	const raw = String(rawMode || '').trim();
	if (raw === 'custom' || raw === 'manual') return { mode: 'custom', isManual: true, pct: 10, dlPct: 10, ulPct: 10, isSplit: false };
	const mSplit = raw.match(/^pct_([0-9]{1,2})_([0-9]{1,2})$/);
	if (mSplit) {
		const dl = Math.max(0, Math.min(50, parseInt(mSplit[1], 10) || 0));
		const ul = Math.max(0, Math.min(50, parseInt(mSplit[2], 10) || 0));
		const split = dl !== ul;
		return {
			mode: split ? ('pct_' + dl + '_' + ul) : ('pct_' + dl),
			isManual: false,
			pct: dl,
			dlPct: dl,
			ulPct: ul,
			isSplit: split
		};
	}
	const mPct = raw.match(/^pct_([0-9]{1,2})$/);
	if (mPct) {
		const n = Math.max(0, Math.min(50, parseInt(mPct[1], 10) || 0));
		return { mode: 'pct_' + n, isManual: false, pct: n, dlPct: n, ulPct: n, isSplit: false };
	}
	if (raw === 'exact') return { mode: 'pct_0', isManual: false, pct: 0, dlPct: 0, ulPct: 0, isSplit: false };
	if (raw === 'auto') return { mode: 'pct_10', isManual: false, pct: 10, dlPct: 10, ulPct: 10, isSplit: false };
	if (raw === 'conservative') return { mode: 'pct_15', isManual: false, pct: 15, dlPct: 15, ulPct: 15, isSplit: false };
	return hasPlan
		? { mode: 'pct_10', isManual: false, pct: 10, dlPct: 10, ulPct: 10, isSplit: false }
		: { mode: 'custom', isManual: true, pct: 10, dlPct: 10, ulPct: 10, isSplit: false };
}
function arkCalcSqmMarginMbps(planMbps, dir, mode) {
	const val = Number(planMbps);
	if (!isFinite(val) || val < 0) return null;
	if (val === 0) return 0;
	const m = String(mode || 'pct_10').trim();
	if (m === 'custom' || m === 'manual') return null;
	let factor = 1;
	const mSplit = m.match(/^pct_([0-9]{1,2})_([0-9]{1,2})$/);
	if (mSplit) {
		const dl = Math.max(0, Math.min(50, parseInt(mSplit[1], 10) || 0));
		const ul = Math.max(0, Math.min(50, parseInt(mSplit[2], 10) || 0));
		const n = (dir === 'upload') ? ul : dl;
		factor = (100 - n) / 100;
	} else {
		const mPct = m.match(/^pct_([0-9]{1,2})$/);
		if (mPct) {
			const n = Math.max(0, Math.min(50, parseInt(mPct[1], 10) || 0));
			factor = (100 - n) / 100;
		} else if (m === 'conservative') {
			factor = (dir === 'upload') ? 0.93 : 0.875;
		} else if (m === 'auto') {
			factor = (dir === 'upload') ? 0.93 : 0.90;
		}
	}
	return Math.round(val * factor * 10) / 10;
}
function arkFormatSqmPlanDisplay(netSec, queue, compact) {
	const planDl = Number((netSec && netSec.ark_plan_dl_kbps) || 0);
	const planUl = Number((netSec && netSec.ark_plan_ul_kbps) || 0);
	const hasPlan = (planDl > 0 || planUl > 0);
	const parsed = arkParseSqmMargin(queue && queue.ark_margin_mode, hasPlan);
	const fmtKbps = function(v) {
		const n = Number(v) || 0;
		return n > 0 ? (kbpsToMbpsInput(n) + ' Mbps') : _t('Ilimitado');
	};
	if (hasPlan && !parsed.isManual) {
		const dStr = planDl > 0 ? kbpsToMbpsInput(planDl) : '0';
		const uStr = planUl > 0 ? kbpsToMbpsInput(planUl) : '0';
		if (compact) return dStr + ' / ' + uStr + ' Mbps';
		if (parsed.dlPct !== parsed.ulPct) {
			const dlTag = parsed.dlPct > 0 ? (' (-' + parsed.dlPct + '%)') : ' (0%)';
			const ulTag = parsed.ulPct > 0 ? (' (-' + parsed.ulPct + '%)') : ' (0%)';
			return '↓ ' + fmtKbps(planDl) + (planDl > 0 ? dlTag : '') + '  •  ↑ ' + fmtKbps(planUl) + (planUl > 0 ? ulTag : '');
		}
		return '↓ ' + fmtKbps(planDl) + '  •  ↑ ' + fmtKbps(planUl) + (parsed.dlPct > 0 ? ('  •  -' + parsed.dlPct + '%') : '');
	}
	const qDl = Number((queue && queue.download) || 0);
	const qUl = Number((queue && queue.upload) || 0);
	if (compact) {
		const dTxt = kbpsToMbpsInput(qDl);
		const uTxt = kbpsToMbpsInput(qUl);
		return (dTxt || uTxt) ? ((dTxt || '0') + ' / ' + (uTxt || '0') + ' Mbps') : _t('Ativo na WAN');
	}
	return '↓ ' + fmtKbps(qDl) + '  •  ↑ ' + fmtKbps(qUl) + ((parsed.isManual && (qDl > 0 || qUl > 0)) ? ('  •  ' + _t('Manual')) : '');
}
function parsePing(r) { const m = ((r && r.stdout) || '').match(/time[=<]([0-9.]+)/); return r && r.code === 0 && m ? Number(m[1]) : null; }
const PING_TARGET_PRESETS = [
	{
		id: 'cloudflare',
		title: 'Cloudflare DNS',
		shortLabel: '⚡ Cloudflare',
		ip: '1.1.1.1',
		get desc() { return _t('Rede Anycast global com centenas de PoPs mundiais e altíssima velocidade para CDN e web.'); },
		get badge() { return _t('Recomendado'); }
	},
	{
		id: 'google',
		title: 'Google Public DNS',
		shortLabel: '🌐 Google',
		ip: '8.8.8.8',
		get desc() { return _t('Serviço global do Google, padrão consagrado para testes de estabilidade e rotas internacionais.'); },
		badge: 'Global'
	},
	{
		id: 'quad9',
		title: 'Quad9 Security DNS',
		shortLabel: '🛡️ Quad9',
		ip: '9.9.9.9',
		get desc() { return _t('Anycast seguro com bloqueio automático contra malwares, phishing e ameaças.'); },
		get badge() { return _t('Segurança'); }
	},
	{
		id: 'isp',
		get title() { return _t('DNS da Operadora (Dinâmico)'); },
		get shortLabel() { return _t('📡 Operadora'); },
		get ip() { return _t('dinâmico'); },
		get desc() { return _t('Mede o tempo de resposta do primeiro salto até a infraestrutura do seu provedor de internet.'); },
		badge: 'Local'
	},
	{
		id: 'cloudflare_v6',
		title: 'Cloudflare DNS (IPv6)',
		shortLabel: '⚡ Cloudflare v6',
		ip: '2606:4700:4700::1111',
		get desc() { return _t('Rede Anycast global da Cloudflare via IPv6 nativo com altíssima velocidade para CDN e web.'); },
		badge: 'IPv6'
	},
	{
		id: 'google_v6',
		title: 'Google Public DNS (IPv6)',
		shortLabel: '🌐 Google v6',
		ip: '2001:4860:4860::8888',
		get desc() { return _t('Serviço Anycast do Google via IPv6, padrão mundial para aferição de rotas de próxima geração.'); },
		badge: 'IPv6'
	},
	{
		id: 'quad9_v6',
		title: 'Quad9 Security DNS (IPv6)',
		shortLabel: '🛡️ Quad9 v6',
		ip: '2620:fe::fe',
		get desc() { return _t('Anycast seguro via IPv6 com proteção integrada contra malwares, phishing e ameaças.'); },
		badge: 'IPv6'
	},
	{
		id: 'custom',
		get title() { return _t('Servidor Personalizado'); },
		get shortLabel() { return _t('✍️ Custom'); },
		get ip() { return _t('personalizado'); },
		get desc() { return _t('Insira qualquer IP ou domínio (IPv4 ou IPv6: 1.0.0.1, 2606:4700::1111, jogos ou VPNs).'); },
		get badge() { return _t('Manual'); }
	}
];
function getPingTargetInfo(data) {
	const eqCfg = (data && data.equipeDashboardConfig && data.equipeDashboardConfig.values && data.equipeDashboardConfig.values.main) ||
		(data && data.capabilities && data.capabilities.ping_target ? data.capabilities : null) ||
		(typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.ping_target ? window._arkCapabilities : null);
	let target = (eqCfg && eqCfg.ping_target) || '';
	let customIp = (eqCfg && eqCfg.ping_custom_ip != null) ? eqCfg.ping_custom_ip : '';

	// Migrate legacy registro_br to cloudflare
	if (target === 'registro_br') target = 'cloudflare';

	// Router UCI config is the authoritative single source of truth across reboots & devices
	if (target) {
		try {
			if (typeof window !== 'undefined' && window.localStorage) {
				window.localStorage.setItem('ark_wan_ping_target', target);
				if (customIp != null) window.localStorage.setItem('ark_wan_ping_custom_ip', customIp);
			}
		} catch(e) {}
		return { target: target, customIp: customIp };
	}

	// Fallback to localStorage if router UCI data hasn't loaded yet
	try {
		if (typeof window !== 'undefined' && window.localStorage) {
			const st = window.localStorage.getItem('ark_wan_ping_target');
			const sc = window.localStorage.getItem('ark_wan_ping_custom_ip');
			if (st) target = st;
			if (sc != null) customIp = sc;
			if (target === 'registro_br') target = 'cloudflare';
		}
	} catch(e) {}

	return { target: target || 'cloudflare', customIp: customIp || '' };
}
function getPingTargetShortLabel(target, customIp) {
	if (target === 'custom') {
		const clean = (customIp || '').trim();
		return clean ? ('✍️ ' + clean) : _t('✍️ Custom');
	}
	const p = PING_TARGET_PRESETS.find(function(item) { return item.id === target; });
	return p ? p.shortLabel : '⚡ Cloudflare';
}
function resolvePingTarget(target, customIp, live, cfg) {
	if (target === 'cloudflare' || target === 'registro_br') return '1.1.1.1';
	if (target === 'google') return '8.8.8.8';
	if (target === 'quad9') return '9.9.9.9';
	if (target === 'cloudflare_v6') return '2606:4700:4700::1111';
	if (target === 'google_v6') return '2001:4860:4860::8888';
	if (target === 'quad9_v6') return '2620:fe::fe';
	if (target === 'custom' && customIp && customIp.trim()) return customIp.trim();
	if (target === 'isp') {
		// 1. Point-to-point gateway (PPPoE concentrator / BRAS)
		const addrs = (live && Array.isArray(live['ipv4-address'])) ? live['ipv4-address'] : [];
		for (let i = 0; i < addrs.length; i++) {
			if (addrs[i] && addrs[i].ptpaddress && addrs[i].ptpaddress !== '0.0.0.0') {
				return addrs[i].ptpaddress;
			}
		}
		// 2. Default route gateway / nexthop
		const routes = Array.isArray(live && live.route) ? live.route : [];
		const def = routes.find(function(r) { return r && (r.target === '0.0.0.0' || Number(r.mask) === 0) && r.nexthop && r.nexthop !== '0.0.0.0'; }) ||
			routes.find(function(r) { return r && r.nexthop && r.nexthop !== '0.0.0.0'; });
		if (def && def.nexthop && def.nexthop !== '0.0.0.0') return def.nexthop;
		// 3. Configured static gateway
		if (cfg && cfg.gateway && cfg.gateway !== '0.0.0.0') return cfg.gateway;
		// 4. Carrier dynamic DNS
		const dnsList = (live && (live['dns-server'] || live.dns_server)) || (live && live.inactive && live.inactive['dns-server']) || (cfg && cfg.dns) || [];
		if (Array.isArray(dnsList) && dnsList.length && dnsList[0] && dnsList[0] !== '0.0.0.0') {
			return dnsList[0];
		}
		return '1.1.1.1';
	}
	return '1.1.1.1';
}
function bigIcon(svgHtml) { const span = E('span', { 'class': 'ex-big-icon', 'aria-hidden': 'true' }); span.innerHTML = svgHtml; return span; }
function infoRow(label, id) { return E('div', { 'class': 'ex-row' }, [ E('span', {}, [ label ]), E('strong', { 'id': id }, [ '—' ]) ]); }
function cidrMask(bits) {
	bits = Number(bits);
	if (!(bits >= 0 && bits <= 32)) return '—';
	const out = [];
	for (let i = 0; i < 4; i++) {
		const used = Math.max(0, Math.min(8, bits - (i * 8)));
		out.push(used === 0 ? 0 : (256 - Math.pow(2, 8 - used)));
	}
	return out.join('.');
}
function wanGateway(i) {
	const routes = Array.isArray(i && i.route) ? i.route : [];
	const def = routes.find(function(r) { return r && (r.target === '0.0.0.0' || Number(r.mask) === 0) && r.nexthop; }) ||
		routes.find(function(r) { return r && r.nexthop; });
	return def && def.nexthop ? def.nexthop : '—';
}
function wanDns(i) {
	const active = (i && (i['dns-server'] || i.dns_server)) || [];
	const inactive = (i && i.inactive && (i.inactive['dns-server'] || i.inactive.dns_server)) || [];
	const dns = Array.isArray(active) && active.length ? active : inactive;
	return Array.isArray(dns) && dns.length ? dns.join(' • ') : '—';
}
function wanProtoLabel(i, cfg) {
	const proto=String((i&&i.proto)||(cfg&&cfg.proto)||'').toLowerCase();
	const labels={dhcp:_t('DHCP automático'),pppoe:'PPPoE',static:_t('IP fixo / estático'),qmi:_t('Modem móvel (QMI)'),mbim:_t('Modem móvel (MBIM)'),ncm:_t('Modem móvel (NCM)'),wwan:_t('Wi-Fi como internet'),none:_t('Desativada')};
	return labels[proto]||proto.toUpperCase()||'—';
}
function metricCard(icon, label, valueId, hintId, color) {
	return E('div', { 'class': 'ex-card ex-metric', 'style': '--accent:' + color }, [
		E('div', { 'class': 'ex-metric-icon' }, [ icon ]),
		E('div', { 'class': 'ex-metric-copy' }, [ E('span', { 'class': 'ex-label' }, [ label ]), E('strong', { 'id': valueId, 'class': 'ex-value' }, [ '—' ]), E('small', { 'id': hintId, 'class': 'ex-muted' }, [ _t('aguardando leitura') ]) ])
	]);
}
function assocMap(groups) {
	const out = {};
	(groups || []).forEach(function(g) {
		const meta = (g && g.meta) || {};
		const ifname = (g && g.ifname) || meta.ifname || '';
		((g && g.results) || []).forEach(function(r) {
			if (r && r.mac) {
				const u = String(r.mac).toUpperCase();
				const rx = r.rx || {};
				const tx = r.tx || {};
				const mhz = rx.mhz || tx.mhz || 0;
				const isVht = !!(rx.vht || tx.vht);
				const isHeWide = !!((rx.he || tx.he) && mhz >= 80);
				const freq = Number(meta.frequency || meta.freq || (g && (g.frequency || g.freq)) || r.frequency || r.freq || 0);
				const is6gFreq = (freq === 5935 || (freq >= 5955 && freq <= 7115));
				const is5gFreq = (freq >= 5000 && freq <= 5900);
				const is2gFreq = (freq >= 2400 && freq <= 2500);
				const is6gMhz = (mhz === 320) || is6gFreq;
				const ifLower = ifname.toLowerCase();

				let detectedBand = meta.band || '';
				if (is6gFreq) {
					detectedBand = '6g';
				} else if (!detectedBand) {
					if (is6gMhz || ifLower.indexOf('phy2') >= 0 || ifLower.indexOf('radio2') >= 0 || ifLower.indexOf('6g') >= 0) {
						detectedBand = '6g';
					} else if (is5gFreq || mhz >= 80 || isVht || isHeWide || ifLower.indexOf('phy1') >= 0 || ifLower.indexOf('radio1') >= 0 || ifLower.indexOf('5g') >= 0 || ifLower.indexOf('wlan1') >= 0) {
						detectedBand = '5g';
					} else if (is2gFreq || ifLower.indexOf('phy0') >= 0 || ifLower.indexOf('radio0') >= 0 || ifLower.indexOf('2g') >= 0 || ifLower.indexOf('wlan0') >= 0) {
						detectedBand = '2g';
					}
				}
				if (detectedBand !== '6g') {
					if (is6gMhz) {
						detectedBand = '6g';
					} else if (!is2gFreq && (mhz >= 80 || isVht || isHeWide)) {
						detectedBand = '5g';
					}
				}

				const bandLabel = is6gFreq ? '6 GHz' : (meta.bandLabel || (detectedBand === '5g' ? '5 GHz' : (detectedBand === '6g' ? '6 GHz' : '2,4 GHz')));
				r.band = detectedBand || '2g';
				r.bandLabel = bandLabel;
				r.ssid = meta.ssid || '';
				r.ifname = ifname;
				out[u] = r;
			}
		});
	});
	return out;
}
function friendlyMap(config) {
	const out = {};
	Object.keys(values(config)).forEach(function(k) { const x = values(config)[k]; if (x && x.mac && x.name) out[x.mac.toUpperCase()] = x.name; });
	return out;
}
function deviceLimitsMap(config) {
	const out = {};
	const v = values(config);
	Object.keys(v).forEach(function(k) {
		const x = v[k];
		if (x && x.mac) {
			const mac = String(x.mac).toUpperCase();
			const enabled = String(x.limit_enabled) === '1';
			const down = Number(x.limit_down) || 0;
			const up = Number(x.limit_up) || 0;
			const lanBypass = (x.limit_lan_bypass == null || x.limit_lan_bypass === '' || String(x.limit_lan_bypass) === '1');
			out[mac] = { enabled: enabled, down: down, up: up, lanBypass: lanBypass };
		}
	});
	return out;
}
function deviceIpProtocolMap(config, globalIpv6Mode, dhcpConfig) {
	const out = {};
	const v = values(config);
	const isSelective = (globalIpv6Mode === 'selective');
	Object.keys(v).forEach(function(k) {
		const x = v[k];
		if (x && x.mac) {
			const mac = String(x.mac).toUpperCase();
			if (x.ip_protocol === 'ipv6_only' || x.ip_protocol === 'ipv4_only' || x.ip_protocol === 'dual_stack') {
				out[mac] = x.ip_protocol;
			} else if (isSelective) {
				out[mac] = (String(x.ipv6_allowed) === '1' || x.ipv6_allowed === true) ? 'dual_stack' : 'ipv4_only';
			} else {
				out[mac] = (String(x.ipv6_allowed) === '0' || x.ipv6_allowed === false) ? 'ipv4_only' : 'dual_stack';
			}
		}
	});
	if (dhcpConfig && globalIpv6Mode !== 'ipv4_only') {
		const dv = values(dhcpConfig);
		Object.keys(dv).forEach(function(k) {
			const h = dv[k];
			if (!h || h['.type'] !== 'host' || !h.mac || !h.tag) return;
			const tags = Array.isArray(h.tag) ? h.tag : String(h.tag).split(/\s+/);
			if (tags.indexOf('ark_v6only') < 0) return;
			const macs = Array.isArray(h.mac) ? h.mac : String(h.mac).split(/\s+/);
			macs.forEach(function(m) {
				const u = String(m || '').toUpperCase();
				if (u && !out[u]) out[u] = 'ipv6_only';
			});
		});
	}
	return out;
}
function deviceIpv6Map(config, globalIpv6Mode, dhcpConfig) {
	const protoMap = deviceIpProtocolMap(config, globalIpv6Mode, dhcpConfig);
	const out = {};
	Object.keys(protoMap).forEach(function(mac) {
		out[mac] = (protoMap[mac] === 'dual_stack' || protoMap[mac] === 'ipv6_only');
	});
	return out;
}
function deviceParentalMap(config) {
	const out = {};
	const v = values(config);
	Object.keys(v).forEach(function(k) {
		const x = v[k];
		if (x && x.mac) {
			const mac = String(x.mac).toUpperCase();
			out[mac] = {
				mode: x.parental_mode || 'default',
				block: String(x.parental_block) === '1',
				safesearch: String(x.safesearch) === '1',
				blocked_services: x.blocked_services || ''
			};
		}
	});
	return out;
}
function wifiConfig(config, dashboardConfig) {
	const v = values(config);
	const bandOfSection=function(section){
		const radio=v[section.device]||{}, band=String(radio.band||'').toLowerCase(), ht=String(radio.htmode||'').toLowerCase(), hw=String(radio.hwmode||'').toLowerCase(), dev=String(section.device||'').toLowerCase();
		if(band.indexOf('6')===0||band==='3'||hw.indexOf('6g')>=0||ht.indexOf('320')>=0||dev.indexOf('6g')>=0)return '6g';
		if(band.indexOf('2')===0||band==='1'||hw==='11g'||hw==='11b'||hw==='11ng'||hw.indexOf('beg')>=0||hw.indexOf('axg')>=0||dev.indexOf('2g')>=0)return '2g';
		if(band.indexOf('5')===0||band==='2'||hw==='11a'||hw==='11na'||hw==='11ac'||hw.indexOf('bea')>=0||hw.indexOf('axa')>=0||ht.indexOf('80')>=0||ht.indexOf('160')>=0||dev.indexOf('5g')>=0)return '5g';
		if(dev==='wifi2'||dev==='radio2')return '6g';
		if(dev==='wifi0'||dev==='radio0')return '2g';
		if(dev==='wifi1'||dev==='radio1')return '5g';
		return '';
	};

	let dev2g = null, dev5g = null, dev6g = null;
	const devList = Object.keys(v).filter(function(k){ return v[k] && v[k]['.type'] === 'wifi-device'; });
	devList.forEach(function(k){
		const s = v[k] || {};
		const band = String(s.band || '').toLowerCase();
		const hw = String(s.hwmode || '').toLowerCase();
		const ht = String(s.htmode || '').toLowerCase();
		const name = String(k).toLowerCase();
		if (band.indexOf('6') === 0 || band === '3' || hw.indexOf('6g') >= 0 || ht.indexOf('320') >= 0 || name.indexOf('6g') >= 0) {
			if (!dev6g) dev6g = k;
		} else if (band.indexOf('2') === 0 || band === '1' || hw === '11g' || hw === '11b' || hw === '11ng' || hw.indexOf('beg') >= 0 || hw.indexOf('axg') >= 0 || name.indexOf('2g') >= 0) {
			if (!dev2g) dev2g = k;
		} else if (band.indexOf('5') === 0 || band === '2' || hw === '11a' || hw === '11na' || hw === '11ac' || hw.indexOf('bea') >= 0 || hw.indexOf('axa') >= 0 || ht.indexOf('80') >= 0 || ht.indexOf('160') >= 0 || name.indexOf('5g') >= 0) {
			if (!dev5g) dev5g = k;
		}
	});
	devList.forEach(function(k){
		if (k === dev2g || k === dev5g || k === dev6g) return;
		const name = String(k).toLowerCase();
		if (!dev6g && (name === 'wifi2' || name === 'radio2')) dev6g = k;
		else if (!dev2g && (name === 'wifi0' || name === 'radio0')) dev2g = k;
		else if (!dev5g && (name === 'wifi1' || name === 'radio1')) dev5g = k;
	});
	if (!dev2g && !dev5g && !dev6g) {
		dev2g = devList[0] || 'radio0';
		dev5g = devList[1] || 'radio1';
		dev6g = devList[2] || null;
	} else if (!dev2g) {
		dev2g = devList.find(function(k){ return k !== dev5g && k !== dev6g; }) || 'radio0';
	} else if (!dev5g) {
		dev5g = devList.find(function(k){ return k !== dev2g && k !== dev6g; }) || 'radio1';
	}

	const pick=function(network, targetDevice, targetBand){
		let found = null;
		if (targetDevice) {
			Object.keys(v).some(function(k){
				const s = v[k] || {};
				if (s['.type'] !== 'wifi-iface' || s.mode !== 'ap' || !s.ssid) return false;
				const nets = String(s.network || '').split(/\s+/);
				if (nets.indexOf(network) < 0) return false;
				if (s.device === targetDevice) {
					found = s;
					return true;
				}
				return false;
			});
		}
		if (!found && targetBand) {
			Object.keys(v).some(function(k){
				const s = v[k] || {};
				if (s['.type'] !== 'wifi-iface' || s.mode !== 'ap' || !s.ssid) return false;
				const nets = String(s.network || '').split(/\s+/);
				if (nets.indexOf(network) < 0) return false;
				if (bandOfSection(s) === targetBand) {
					found = s;
					return true;
				}
				return false;
			});
		}
		if (!found && targetDevice) {
			const prefKey = (network === 'guest' ? 'guest_' : 'default_') + targetDevice;
			if (v[prefKey] && v[prefKey].mode === 'ap' && v[prefKey].ssid) found = v[prefKey];
		}
		return found || {};
	};

	const main2 = pick('lan', dev2g, '2g'), main5 = pick('lan', dev5g, '5g'), main6 = dev6g ? pick('lan', dev6g, '6g') : null, guest2 = pick('guest', dev2g, '2g'), guest5 = pick('guest', dev5g, '5g'), guest6 = dev6g ? pick('guest', dev6g, '6g') : null;
	const mergeWifi=function(a,b,id,kindLabel,c){
		const out=Object.assign({}, c || {}, b || {}, a || {});
		out.id = id;
		out.kind = kindLabel || 'extra';
		out.sec2=(a&&a['.name'])||'';
		out.sec5=(b&&b['.name'])||'';
		out.sec6=(c&&c['.name'])||'';
		out.dev2=(a&&a.device)||dev2g;
		out.dev5=(b&&b.device)||dev5g;
		out.dev6=(c&&c.device)||dev6g;
		out.ssid2=(a&&a.ssid)||'';
		out.ssid5=(b&&b.ssid)||'';
		out.ssid6=(c&&c.ssid)||'';
		out.key=(a&&a.key)||(b&&b.key)||(c&&c.key)||'';

		const r2Disabled = !!(dev2g && v[dev2g] && v[dev2g].disabled === '1');
		const r5Disabled = !!(dev5g && v[dev5g] && v[dev5g].disabled === '1');
		const r6Disabled = !!(dev6g && v[dev6g] && v[dev6g].disabled === '1');

		out.disabled2 = (r2Disabled || !a || !a.ssid || a.disabled === '1') ? '1' : '0';
		out.disabled5 = (r5Disabled || !b || !b.ssid || b.disabled === '1') ? '1' : '0';
		out.disabled6 = (r6Disabled || !c || !c.ssid || c.disabled === '1') ? '1' : '0';

		const anyEnabled = (a && a.ssid && out.disabled2 !== '1') ||
		                   (b && b.ssid && out.disabled5 !== '1') ||
		                   (c && c.ssid && out.disabled6 !== '1');
		out.disabled = anyEnabled ? '0' : '1';
		out.encryption=(b&&b.encryption)||(a&&a.encryption)||(c&&c.encryption)||'sae-mixed';
		out.encryption2=(a&&a.encryption)||out.encryption||'sae-mixed';
		out.encryption5=(b&&b.encryption)||out.encryption||'sae-mixed';
		out.encryption6=(c&&c.encryption)||'sae';
		out.splitEnc=!!(a&&b&&a.encryption&&b.encryption&&a.encryption!==b.encryption);
		out.ssid=out.ssid2||out.ssid5||out.ssid6||out.ssid||'';
		out.split=!!(out.ssid2&&out.ssid5&&out.ssid2!==out.ssid5);
		out.network=(a&&a.network)||(b&&b.network)||(c&&c.network)||'lan';
		out.hidden = ((a && a.hidden === '1') || (b && b.hidden === '1') || (c && c.hidden === '1')) ? '1' : '0';
		out.has2g=!!(a&&a.ssid);
		out.has5g=!!(b&&b.ssid);
		out.has6g=!!(c&&c.ssid);
		return out;
	};
	const hasRadios = devList.length > 0;
	const extrasMap = {};
	Object.keys(v).forEach(function(k){
		const s = v[k] || {};
		if(s['.type'] !== 'wifi-iface' || s.mode !== 'ap' || !s.ssid) return;
		if(k === 'default_radio0' || k === 'default_radio1' || k === 'default_radio2' ||
		   k === 'guest_radio0' || k === 'guest_radio1' || k === 'guest_radio2' ||
		   k === 'wifi0_ap' || k === 'wifi1_ap' || k === 'wifi2_ap' ||
		   k === 'wifi0_guest' || k === 'wifi1_guest' || k === 'wifi2_guest' ||
		   (dev2g && (k === 'default_' + dev2g || k === 'guest_' + dev2g || k === dev2g + '_ap' || k === dev2g + '_guest')) ||
		   (dev5g && (k === 'default_' + dev5g || k === 'guest_' + dev5g || k === dev5g + '_ap' || k === dev5g + '_guest')) ||
		   (dev6g && (k === 'default_' + dev6g || k === 'guest_' + dev6g || k === dev6g + '_ap' || k === dev6g + '_guest'))) return;
		const groupKey = k.replace(/_r[012]$/, '').replace(/_radio[012]$/, '');
		if(!extrasMap[groupKey]) extrasMap[groupKey] = { r0: null, r1: null, r2: null, name: groupKey };
		const band = bandOfSection(s);
		if(band === '2g' || s.device === dev2g) extrasMap[groupKey].r0 = s;
		else if(band === '6g' || s.device === dev6g) extrasMap[groupKey].r2 = s;
		else extrasMap[groupKey].r1 = s;
	});
	const extras = Object.keys(extrasMap).map(function(gk){
		const g = extrasMap[gk];
		return mergeWifi(g.r0, g.r1, gk, 'extra', g.r2);
	});
	const radio2g = (dev2g && v[dev2g]) || {};
	const radio5g = (dev5g && v[dev5g]) || {};
	const radio6g = (dev6g && v[dev6g]) || {};
	const isWpsEnabled = Object.keys(v).some(function(k){ return v[k] && v[k]['.type'] === 'wifi-iface' && String(v[k].wps_pushbutton || '') === '1'; });
	const isRoamingEnabled = Object.keys(v).some(function(k){
		const s = v[k];
		if (!s || s['.type'] !== 'wifi-iface' || (s.mode && s.mode !== 'ap') || s.network === 'guest' || String(s.disabled || '0') === '1') return false;
		return String(s.ieee80211r || '') === '1' || (String(s.ieee80211k || '') === '1' && String(s.bss_transition || '') === '1');
	});
	const isMeshActive = Object.keys(v).some(function(k){ return v[k] && v[k]['.type'] === 'wifi-iface' && v[k].mode === 'mesh' && String(v[k].disabled || '0') !== '1'; });
	const isMloEnabled = Object.keys(v).some(function(k){
		const s = v[k];
		if (!s || String(s.disabled || '0') === '1') return false;
		return (s['.type'] === 'wifi-mld') || (s['.type'] === 'wifi-iface' && String(s.mlo || '') === '1');
	});
	const dashWifi = (function(){
		const dCfg = dashboardConfig || (typeof window !== 'undefined' && window._arkViewInstance && window._arkViewInstance.currentData && window._arkViewInstance.currentData.equipeDashboardConfig) || null;
		const dv = values(dCfg);
		return (dv && dv.wifi) || {};
	})();
	const txFlag = String(dashWifi.txbalance_enabled != null ? dashWifi.txbalance_enabled : (dashWifi.txpower_balanced != null ? dashWifi.txpower_balanced : ''));
	const tx2 = String(radio2g.txpower || ''), tx5 = String(radio5g.txpower || ''), tx6 = String(radio6g.txpower || '');
	const tx6Balanced = !dev6g || tx6 === '23' || tx6 === '24';
	const isTxBalanced = txFlag === '1'
		? true
		: (txFlag === '0' ? false : !!(
			(tx2 && tx5 && tx6Balanced && (
				(tx2 === '17' && tx5 === '20') ||
				(tx2 === '15' && tx5 === '20') ||
				(tx2 === '17' && tx5 === '24')
			)) ||
			(tx2 && !dev5g && !dev6g && (tx2 === '17' || tx2 === '15'))
		));
	return {
		hasRadios: hasRadios,
		main: mergeWifi(main2, main5, 'main', 'main', main6),
		guest: mergeWifi(guest2, guest5, 'guest', 'guest', guest6),
		extras: extras,
		dev2g: dev2g,
		dev5g: dev5g,
		dev6g: dev6g,
		device2g: dev2g,
		device5g: dev5g,
		device6g: dev6g,
		r2g: radio2g,
		r5g: radio5g,
		r6g: radio6g,
		r0: radio2g,
		r1: radio5g,
		r2: radio6g,
		rawRadio0: v.radio0 || {},
		rawRadio1: v.radio1 || {},
		rawRadio2: (dev6g && v[dev6g]) || v.radio2 || {},
		has2g: !!(hasRadios && dev2g && v[dev2g] && v[dev2g]['.type'] === 'wifi-device'),
		has5g: !!(hasRadios && dev5g && v[dev5g] && v[dev5g]['.type'] === 'wifi-device'),
		has6g: !!(hasRadios && dev6g && v[dev6g] && v[dev6g]['.type'] === 'wifi-device'),
		wpsEnabled: isWpsEnabled,
		roamingEnabled: isRoamingEnabled,
		meshActive: isMeshActive,
		mloEnabled: isMloEnabled,
		txBalanced: isTxBalanced
	};
}
function getWifiRuntimeState(cfg, wirelessConfig, wirelessStatus) {
	cfg = cfg || {};
	const isUciDisabled = String(cfg.disabled || '0') === '1';
	const statusKeys = Object.keys(wirelessStatus || {});
	if (!statusKeys.length) {
		return {
			state: isUciDisabled ? 'disabled' : 'active',
			label: isUciDisabled ? _t('DESLIGADA') : _t('ATIVA'),
			pillClass: isUciDisabled ? 'standby' : 'online',
			checked: !isUciDisabled
		};
	}

	let driverFailed = false;
	let anyRadioUp = false;
	let anyIfaceUp = false;
	let hasIfaceReport = false;

	const dev2 = cfg.dev2 || 'radio0';
	const dev5 = cfg.dev5 || 'radio1';
	const dev6 = cfg.dev6;
	const targetedRadios = [];
	const hasBandHints = !!(cfg.has2g || cfg.has5g || cfg.has6g || cfg.sec2 || cfg.sec5 || cfg.sec6 || cfg.ssid2 || cfg.ssid5 || cfg.ssid6);
	if (hasBandHints) {
		if ((cfg.has2g || cfg.sec2 || cfg.ssid2) && cfg.disabled2 !== '1' && dev2) targetedRadios.push(dev2);
		if ((cfg.has5g || cfg.sec5 || cfg.ssid5) && cfg.disabled5 !== '1' && dev5) targetedRadios.push(dev5);
		if ((cfg.has6g || cfg.sec6 || cfg.ssid6) && cfg.disabled6 !== '1' && dev6) targetedRadios.push(dev6);
	}
	const rawRadios = targetedRadios.length ? targetedRadios : [dev2, dev5, dev6].filter(Boolean);
	const relevantRadios = [];
	rawRadios.forEach(function(rName) {
		if (rName && relevantRadios.indexOf(rName) < 0) relevantRadios.push(rName);
	});
	const isMainCfg = (cfg.kind === 'main' || cfg.id === 'main');
	const isGuestCfg = (cfg.kind === 'guest' || cfg.id === 'guest');

	relevantRadios.forEach(function(rName) {
		const rStat = wirelessStatus[rName];
		if (rStat) {
			if (rStat.retry_setup_failed) driverFailed = true;
			if (rStat.up) anyRadioUp = true;
			if (Array.isArray(rStat.interfaces)) hasIfaceReport = true;
			const ifaces = rStat.interfaces || [];
			ifaces.forEach(function(ifc) {
				if (!ifc) return;
				const m = String((ifc.config && ifc.config.mode) || 'ap').toLowerCase();
				if (m === 'mesh' || m === 'sta' || m === 'monitor' || m === 'adhoc') return;
				const sec = ifc.section;
				const matchSec = !!(sec && (
					(cfg.sec2 && sec === cfg.sec2) ||
					(cfg.sec5 && sec === cfg.sec5) ||
					(cfg.sec6 && sec === cfg.sec6) ||
					(cfg.id && sec === cfg.id) ||
					(isMainCfg && sec === ('default_' + rName)) ||
					(isGuestCfg && sec === ('guest_' + rName))
				));
				const ifSsid = ifc.config && ifc.config.ssid;
				const matchSsid = !!(ifSsid && (
					(cfg.ssid && ifSsid === cfg.ssid) ||
					(cfg.ssid2 && ifSsid === cfg.ssid2) ||
					(cfg.ssid5 && ifSsid === cfg.ssid5) ||
					(cfg.ssid6 && ifSsid === cfg.ssid6)
				));
				if ((matchSec || matchSsid) && ifc.ifname) anyIfaceUp = true;
			});
		}
	});

	if (driverFailed) {
		return {
			state: 'error',
			label: _t('ERRO NO DRIVER'),
			pillClass: 'offline',
			checked: false,
			error: true
		};
	}

	if (isUciDisabled) {
		return {
			state: 'disabled',
			label: _t('DESLIGADA'),
			pillClass: 'standby',
			checked: false
		};
	}

	if (anyIfaceUp || (anyRadioUp && !hasIfaceReport && !driverFailed)) {
		return {
			state: 'active',
			label: _t('ATIVA'),
			pillClass: 'online',
			checked: true
		};
	}

	if (anyRadioUp && hasIfaceReport) {
		return {
			state: 'stopped',
			label: _t('PARADA'),
			pillClass: 'standby',
			checked: true
		};
	}

	return {
		state: 'starting',
		label: _t('INICIANDO (DFS / RADAR)'),
		pillClass: 'standby',
		checked: true
	};
}
function wifiBand(radioName, radio) {
	const c=(radio&&radio.config)||{}, band=String(c.band||'').toLowerCase(), ht=String(c.htmode||'').toLowerCase(), hw=String(c.hwmode||'').toLowerCase(), name=String(radioName||'').toLowerCase();
	if (band.indexOf('6') === 0 || hw.indexOf('6g') >= 0 || ht.indexOf('320') >= 0 || name.indexOf('6g') >= 0) return '6g';
	if (band.indexOf('2') === 0 || hw === '11g' || ht.indexOf('g') >= 0 || name.indexOf('2g') >= 0) return '2g';
	if (band.indexOf('5') === 0 || hw === '11a' || ht.indexOf('80') >= 0 || ht.indexOf('160') >= 0 || name.indexOf('5g') >= 0) return '5g';
	return '';
}
function wifiTopology(status, wirelessUci) {
	const topo={ mainIfnames:[], guestIfnames:[], ifaceMeta:{}, survey2:'phy0-ap0', survey5:'phy1-ap0', survey6:'', scan2:'phy0-ap0', scan5:'phy1-ap0', scan6:'', dynamic:false };
	const uciMeta = {};
	let hasWirelessUci = false;
	let hasGuestUci = false, guestHas2g = false, guestHas5g = false;
	let dev6gUci = '', uciIf6 = '';
	if (wirelessUci) {
		try {
			const wUciVals = values(wirelessUci);
			hasWirelessUci = Object.keys(wUciVals).length > 0;
			const w = wifiConfig(wirelessUci);
			if (w.has6g && w.dev6g) dev6gUci = w.dev6g;
			if (w.r2g && w.r2g.ssid) uciMeta['2g_main'] = w.r2g.ssid;
			if (w.r5g && w.r5g.ssid) uciMeta['5g_main'] = w.r5g.ssid;
			if (w.r6g && w.r6g.ssid) uciMeta['6g_main'] = w.r6g.ssid;
			if (w.main && w.main.ssid2) uciMeta['2g_main'] = w.main.ssid2;
			if (w.main && w.main.ssid5) uciMeta['5g_main'] = w.main.ssid5;
			if (w.main && w.main.ssid6) uciMeta['6g_main'] = w.main.ssid6;
			if (w.guest && w.guest.ssid) uciMeta['guest'] = w.guest.ssid;

			Object.keys(wUciVals).forEach(function(k) {
				const ifc = wUciVals[k];
				if (!ifc || ifc['.type'] !== 'wifi-iface') return;
				const ifMode = String(ifc.mode || 'ap').toLowerCase();
				if (ifMode === 'mesh' || ifMode === 'sta' || ifMode === 'monitor' || ifMode === 'adhoc') return;
				const nets = Array.isArray(ifc.network) ? ifc.network : String(ifc.network || '').split(/\s+/).filter(Boolean);
				const isG = (nets.indexOf('guest') >= 0);
				if (isG && String(ifc.disabled || '0') !== '1' && ifMode === 'ap') {
					hasGuestUci = true;
					const devSec = (ifc.device && wUciVals[ifc.device]) || {};
					const b = String(devSec.band || '').toLowerCase();
					if (b.indexOf('2') === 0 || ifc.device === w.dev2g) guestHas2g = true;
					else if (b.indexOf('5') === 0 || ifc.device === w.dev5g) guestHas5g = true;
				}
				const ifn = ifc.ifname;
				if (ifn && typeof ifn === 'string') {
					if (isG && topo.guestIfnames.indexOf(ifn) < 0) topo.guestIfnames.push(ifn);
					else if (!isG && topo.mainIfnames.indexOf(ifn) < 0) topo.mainIfnames.push(ifn);
					if (!isG && dev6gUci && ifc.device === dev6gUci && !uciIf6) uciIf6 = ifn;
				}
			});
		} catch(e) {}
	}
	Object.keys(status||{}).forEach(function(radioName) {
		const radio=status[radioName]||{}, band=(dev6gUci && radioName === dev6gUci) ? '6g' : wifiBand(radioName, radio), ifaces=radio.interfaces||[];
		const bandLabel = (band === '5g' ? '5 GHz' : (band === '6g' ? '6 GHz' : '2,4 GHz'));
		let firstAp='';
		ifaces.forEach(function(iface) {
			if (!iface) return;
			const ifname=iface.ifname, cfg=iface.config||{}, networks=Array.isArray(cfg.network)?cfg.network:[cfg.network].filter(Boolean);
			const ifMode = String(cfg.mode || 'ap').toLowerCase();
			if (!ifname || ifMode === 'mesh' || ifMode === 'sta' || ifMode === 'monitor' || ifMode === 'adhoc') return;
			if (!firstAp) firstAp=ifname;
			const isGuest = (networks.indexOf('guest') >= 0);
			if (isGuest) {
				if (topo.guestIfnames.indexOf(ifname) < 0) topo.guestIfnames.push(ifname);
			} else if (networks.indexOf('lan') >= 0 || networks.length === 0) {
				if (topo.mainIfnames.indexOf(ifname) < 0) topo.mainIfnames.push(ifname);
			}
			const fallbackSsid = isGuest ? (uciMeta['guest'] || '') : (band === '6g' ? (uciMeta['6g_main'] || uciMeta['5g_main'] || '') : (band === '5g' ? (uciMeta['5g_main'] || '') : (uciMeta['2g_main'] || '')));
			topo.ifaceMeta[ifname] = {
				ifname: ifname,
				radio: radioName,
				band: band,
				bandLabel: bandLabel,
				ssid: cfg.ssid || fallbackSsid,
				isGuest: isGuest
			};
		});
		if (firstAp && band === '2g') topo.survey2=topo.scan2=firstAp;
		if (firstAp && band === '5g') topo.survey5=topo.scan5=firstAp;
		if (firstAp && band === '6g') topo.survey6=topo.scan6=firstAp;
	});
	if (!topo.survey6 && (uciIf6 || dev6gUci)) topo.survey6 = topo.scan6 = (uciIf6 || dev6gUci);
	topo.dynamic = topo.mainIfnames.length > 0 || topo.guestIfnames.length > 0;
	if (!topo.mainIfnames.length) {
		topo.mainIfnames=['wlan0','wlan1','phy0-ap0','phy1-ap0'].filter(function(n) { return topo.guestIfnames.indexOf(n) < 0; });
	}
	if (!topo.guestIfnames.length && (!hasWirelessUci || hasGuestUci)) {
		const candGuest = [];
		if (!hasWirelessUci || guestHas2g || (!guestHas2g && !guestHas5g)) candGuest.push('wlan0-1', 'phy0-ap1');
		if (!hasWirelessUci || guestHas5g || (!guestHas2g && !guestHas5g)) candGuest.push('wlan1-1', 'phy1-ap1');
		topo.guestIfnames = candGuest.filter(function(n) { return topo.mainIfnames.indexOf(n) < 0; });
	}

	['wlan0', 'wlan1', 'phy0-ap0', 'phy1-ap0'].forEach(function(name, idx) {
		if (!topo.ifaceMeta[name]) {
			const is5g = (idx % 2 === 1);
			topo.ifaceMeta[name] = { ifname: name, radio: is5g ? 'radio1' : 'radio0', band: is5g ? '5g' : '2g', bandLabel: is5g ? '5 GHz' : '2,4 GHz', ssid: is5g ? (uciMeta['5g_main'] || '') : (uciMeta['2g_main'] || ''), isGuest: false };
		}
	});
	['wlan0-1', 'wlan1-1', 'phy0-ap1', 'phy1-ap1'].forEach(function(name, idx) {
		if (!topo.ifaceMeta[name] && topo.guestIfnames.indexOf(name) >= 0) {
			const is5g = (idx % 2 === 1);
			topo.ifaceMeta[name] = { ifname: name, radio: is5g ? 'radio1' : 'radio0', band: is5g ? '5g' : '2g', bandLabel: is5g ? '5 GHz' : '2,4 GHz', ssid: uciMeta['guest'] || '', isGuest: true };
		}
	});
	return topo;
}
function isWifiNoscanActive(radioObj) {
	if (!radioObj) return false;
	const ht = String(radioObj.htmode || '').toUpperCase();
	if (!/(?:^|[^0-9])40(?:$|[^0-9])/.test(ht)) return false;
	const isTruthyFlag = function(v) {
		if (v === true || v === 1) return true;
		const s = String(v == null ? '' : v).trim().toLowerCase();
		return s === '1' || s === 'true' || s === 'yes' || s === 'on';
	};
	return isTruthyFlag(radioObj.noscan) || isTruthyFlag(radioObj.disablecoext);
}
function resolveBandLiveApIfname(band, wirelessConfig, wirelessStatus) {
	const w = wifiConfig(wirelessConfig || {});
	const devName = band === '2g' ? w.dev2g : (band === '5g' ? w.dev5g : w.dev6g);
	if (!devName) return { hasHw: false, radioUp: false, pending: false, ifname: '' };
	const rUci = band === '2g' ? w.r2g : (band === '5g' ? w.r5g : w.r6g);
	if (String((rUci && rUci.disabled) || '0') === '1') {
		return { hasHw: true, radioUp: false, pending: false, ifname: '' };
	}
	const rStat = wirelessStatus && wirelessStatus[devName];
	if (rStat && typeof rStat === 'object') {
		if (rStat.up === false || rStat.disabled === true || rStat.retry_setup_failed === true) {
			return { hasHw: true, radioUp: false, pending: !!rStat.pending, ifname: '' };
		}
		const ifaces = Array.isArray(rStat.interfaces) ? rStat.interfaces : [];
		let found = '';
		for (let i = 0; i < ifaces.length; i++) {
			const ifc = ifaces[i];
			if (!ifc || !ifc.ifname) continue;
			const cfg = ifc.config || {};
			if (cfg.disabled === true || String(cfg.disabled || '') === '1') continue;
			if (cfg.mode && cfg.mode !== 'ap') continue;
			found = String(ifc.ifname);
			break;
		}
		return { hasHw: true, radioUp: !!rStat.up, pending: !!rStat.pending, ifname: found };
	}
	const uciVals = values(wirelessConfig || {});
	let explicitIfn = '';
	const keys = Object.keys(uciVals);
	for (let i = 0; i < keys.length; i++) {
		const sec = uciVals[keys[i]];
		if (!sec || sec['.type'] !== 'wifi-iface') continue;
		const secDev = Array.isArray(sec.device) ? sec.device[0] : sec.device;
		if (secDev !== devName) continue;
		if (String(sec.disabled || '0') === '1') continue;
		if (sec.mode && sec.mode !== 'ap') continue;
		if (sec.ifname && typeof sec.ifname === 'string') {
			explicitIfn = sec.ifname;
			break;
		}
	}
	return { hasHw: true, radioUp: null, pending: false, ifname: explicitIfn };
}
function parseLiveAirWidth(iwInfoObj, band) {
	const info = iwInfoObj || {};
	const ch = Number(info.channel) || 0;
	const freq = Number(info.frequency) || 0;
	const hasBssid = typeof info.bssid === 'string' && info.bssid.length >= 11 && info.bssid !== '00:00:00:00:00:00';
	if (ch <= 0 || (freq <= 0 && !hasBssid)) {
		return { active: false, widthMhz: '', htmode: '', channel: 0, center1: 0 };
	}
	let rawHt = String(info.htmode || '').toUpperCase().trim();
	let widthMhz = '';
	if (rawHt === 'NOHT') {
		widthMhz = '20';
	} else if (rawHt === 'VHT80+80') {
		widthMhz = '160';
	} else {
		const m = rawHt.match(/(320|160|80|40|20)/);
		if (m) widthMhz = m[1];
	}
	const c1 = Number(info.center_chan1) || 0;
	const c2 = Number(info.center_chan2) || 0;
	if (c1 > 0 && c1 === ch && c2 === 0) {
		widthMhz = '20';
		rawHt = rawHt ? rawHt.replace(/(320|160|80|40)/, '20') : 'HT20';
	} else if (band === '2g' && !widthMhz && c1 > 0) {
		widthMhz = Math.abs(c1 - ch) === 2 ? '40' : '20';
	}
	if (!widthMhz) {
		return { active: false, widthMhz: '', htmode: '', channel: ch, center1: c1 };
	}
	return { active: true, widthMhz: widthMhz, htmode: rawHt || ('HT' + widthMhz), channel: ch, center1: c1 };
}
function describeBandWidthRuntime(band, radioUci, iwInfoObj, liveState) {
	const uciHt = String((radioUci && radioUci.htmode) || '').toUpperCase();
	const uciMatch = uciHt.match(/(320|160|80|40|20)/);
	const uciWidth = uciMatch ? uciMatch[1] : '';
	const noscanActive = (band === '2g') ? isWifiNoscanActive(radioUci) : false;
	const selectedWidth2g = (uciWidth === '40' && noscanActive) ? '40' : '20';
	const air = parseLiveAirWidth(iwInfoObj, band);
	let cardModeText = uciHt || '';
	let modalBadgeClass = 'info';
	let modalBadgeText = '';

	if (air.active) {
		const chInfo = (air.center1 && air.center1 !== air.channel)
			? _t('Canal %s, Centro %s').replace('%s', String(air.channel)).replace('%s', String(air.center1))
			: _t('Canal %s').replace('%s', String(air.channel));
		if (band === '2g') {
			if (air.widthMhz === '40' && noscanActive) {
				cardModeText = _t('%s (40 MHz no ar • noscan=1)').replace('%s', air.htmode);
				modalBadgeClass = 'success';
				modalBadgeText = _t('📡 Largura real negociada no ar: 40 MHz (%s • %s) — Trava noscan=1 confirmada no UCI e ativa no rádio.').replace('%s', air.htmode).replace('%s', chInfo);
			} else if (air.widthMhz === '40' && !noscanActive) {
				cardModeText = _t('%s (40 MHz no ar • auto s/ noscan)').replace('%s', air.htmode);
				modalBadgeClass = 'info';
				modalBadgeText = _t('📡 Largura real negociada no ar: 40 MHz (%s • %s) — Operando em 20/40 MHz Automático (sem trava noscan=1 no UCI; pode recuar para 20 MHz se surgir interferência).').replace('%s', air.htmode).replace('%s', chInfo);
			} else if (air.widthMhz === '20' && uciWidth === '40' && !noscanActive) {
				cardModeText = _t('%s (20 MHz no ar • recuo OBSS)').replace('%s', air.htmode);
				modalBadgeClass = 'info';
				modalBadgeText = _t('📡 Largura real negociada no ar: 20 MHz (%s • %s) — UCI em %s Automático (sem noscan=1); o rádio recuou sozinho para 20 MHz por coexistência com redes vizinhas.').replace('%s', air.htmode).replace('%s', chInfo).replace('%s', uciHt);
			} else if (air.widthMhz === '20' && uciWidth === '40' && noscanActive) {
				cardModeText = _t('%s (20 MHz no ar • limitado pelo driver)').replace('%s', air.htmode);
				modalBadgeClass = 'warning';
				modalBadgeText = _t('⚠️ Largura real negociada no ar: 20 MHz (%s • %s) — Apesar de %s + noscan=1 no UCI, o driver ou domínio regulatório limitou a portadora a 20 MHz.').replace('%s', air.htmode).replace('%s', chInfo).replace('%s', uciHt);
			} else {
				cardModeText = _t('%s (20 MHz no ar)').replace('%s', air.htmode);
				modalBadgeClass = 'success';
				modalBadgeText = _t('📡 Largura real negociada no ar: 20 MHz (%s • %s) — Sincronizado com o UCI.').replace('%s', air.htmode).replace('%s', chInfo);
			}
		} else {
			if (uciWidth && air.widthMhz !== uciWidth) {
				cardModeText = _t('%s (%s MHz no ar • UCI %s)').replace('%s', air.htmode).replace('%s', air.widthMhz).replace('%s', uciHt);
				modalBadgeClass = 'warning';
				modalBadgeText = _t('📡 Largura real negociada no ar: %s MHz (%s • %s) — Configurado como %s no UCI, mas operando em %s MHz no ar (ajuste automático de canal/DFS/hardware).').replace('%s', air.widthMhz).replace('%s', air.htmode).replace('%s', chInfo).replace('%s', uciHt).replace('%s', air.widthMhz);
			} else {
				cardModeText = _t('%s (%s MHz no ar)').replace('%s', air.htmode).replace('%s', air.widthMhz);
				modalBadgeClass = 'success';
				modalBadgeText = _t('📡 Largura real negociada no ar: %s MHz (%s • %s) — Sincronizado com o UCI.').replace('%s', air.widthMhz).replace('%s', air.htmode).replace('%s', chInfo);
			}
		}
	} else if (liveState && liveState.pending) {
		modalBadgeClass = 'info';
		modalBadgeText = _t('⏳ Rádio iniciando ou em escuta regulatória (DFS/CAC) — largura real no ar aguardando ativação da portadora (UCI: %s).').replace('%s', uciHt || _t('padrão'));
	} else {
		modalBadgeClass = 'info';
		modalBadgeText = _t('ℹ️ Largura real no ar indisponível no momento (rádio desligado ou sem portadora ativa • UCI: %s).').replace('%s', uciHt || _t('padrão'));
	}

	return {
		uciHt: uciHt,
		uciWidth: uciWidth,
		noscanActive: noscanActive,
		selectedWidth2g: selectedWidth2g,
		air: air,
		cardModeText: cardModeText,
		modalBadgeClass: modalBadgeClass,
		modalBadgeText: modalBadgeText
	};
}
function speedifyModeLabel(mode) {
	return ({ speed: _t('Velocidade'), streaming: 'Streaming', redundant: _t('Redundante') })[mode] || mode || '—';
}
function trafficMap(report) {
	const out = {}, cols = {};
	if (!report || !Array.isArray(report.columns)) return out;
	report.columns.forEach(function(c, i) { cols[c] = i; });
	(report.data || []).forEach(function(r) {
		if (!r) return;
		const mac = String(r[cols.mac] || '').toUpperCase();
		if (!mac || mac === '00:00:00:00:00:00') return;
		if (!out[mac]) out[mac] = { rx: 0, tx: 0 };
		out[mac].rx += Number(r[cols.rx_bytes]) || 0; out[mac].tx += Number(r[cols.tx_bytes]) || 0;
	});
	return out;
}
function surveyChannelFromMhz(mhz) {
	mhz = Number(mhz) || 0;
	if (mhz === 2484) return 14;
	if (mhz >= 2412 && mhz <= 2472) return Math.round((mhz - 2407) / 5);
	if (mhz >= 5000 && mhz <= 5900) return Math.round((mhz - 5000) / 5);
	if (mhz === 5935) return 2;
	if (mhz >= 5955 && mhz <= 7115) return Math.round((mhz - 5950) / 5);
	return null;
}
function wifi6gPscPool(country) {
	const cc = String(country || '00').toUpperCase();
	if (cc === 'US' || cc === 'CA' || cc === 'PR' || cc === 'KR' || cc === 'SA') {
		return [5, 21, 37, 53, 69, 85, 101, 117, 133, 149, 165, 181, 197, 213];
	}
	return [5, 21, 37, 53, 69, 85];
}
function surveyExtUtilMap(s) {
	const out = {};
	const rows = (s && Array.isArray(s.results)) ? s.results : [];
	rows.forEach(function(r) {
		if (!r) return;
		const ch = r.channel ? Number(r.channel) : surveyChannelFromMhz(r.mhz);
		const act = Number(r.active_time), busy = Number(r.busy_time);
		if (!ch || !isFinite(act) || act <= 0 || !isFinite(busy)) return;
		const tx = (r.tx_time != null && r.tx_time !== '' && isFinite(Number(r.tx_time))) ? Math.max(0, Number(r.tx_time)) : 0;
		const uExt = Math.min(1, Math.max(0, busy - tx) / Math.max(1, act - tx));
		const rawN = (r.noise != null && r.noise !== '' && isFinite(Number(r.noise))) ? Number(r.noise) : NaN;
		const signedN = isFinite(rawN) ? (rawN > 127 ? rawN - 256 : rawN) : NaN;
		out[ch] = { uExt: uExt, noisePen: isFinite(signedN) ? Math.max(0, signedN + 95) : 0 };
	});
	return out;
}
function surveyInfo(s, activeMhz) {
	const rows = (s && s.results) || [];
	const targetMhz = Number(activeMhz) || 0;
	let active = null;
	if (targetMhz > 0) {
		active = rows.find(function(x) { return x && Number(x.mhz) === targetMhz; }) || null;
	}
	if (!active) {
		active = rows.find(function(x) { return x && (x.active || x.in_use); }) || null;
	}
	if (!active && rows.length > 0) {
		active = rows.reduce(function(best, x) {
			if (!x) return best;
			if (!best) return x;
			return (Number(x.active_time) || 0) > (Number(best.active_time) || 0) ? x : best;
		}, null);
	}
	active = active || {};
	const rawNoise = active.noise;
	const noise = (rawNoise == null || rawNoise === '') ? NaN : Number(rawNoise);
	const busy = Number(active.busy_time), time = Number(active.active_time), mhz = Number(active.mhz);
	const channel = surveyChannelFromMhz(mhz);
	return { noise: isFinite(noise) ? (noise > 127 ? noise - 256 : noise) : NaN, busy: time > 0 ? busy * 100 / time : 0, channel: channel };
}
function prefix24(ip) {
	const m = String(ip || '').match(/^(\d{1,3}\.\d{1,3}\.\d{1,3})\.\d{1,3}$/);
	return m ? m[1] + '.' : '';
}
function dhcpStartSuggestion(ip) { const p=prefix24(ip); return p ? p + '10' : ''; }
function dhcpEndSuggestion(ip) { const p=prefix24(ip); return p ? p + '254' : ''; }
function currentChannelValue(configured, survey) {
	const c = String(configured == null ? '' : configured);
	if (c && c !== 'auto') return c;
	return survey && survey.channel ? String(survey.channel) : c;
}

function getCookie(name) {
	try {
		if (typeof document === 'undefined' || !document.cookie) return null;
		const m = document.cookie.match(new RegExp('(?:^|; )' + name.replace(/([\.$?*|{}\(\)\[\]\\\/\+^])/g, '\\$1') + '=([^;]*)'));
		return m ? decodeURIComponent(m[1]) : null;
	} catch(e) {
		return null;
	}
}

function setCookie(name, val, maxAgeSeconds) {
	try {
		if (typeof document === 'undefined') return;
		const maxAge = maxAgeSeconds || 31536000;
		document.cookie = name + '=' + encodeURIComponent(val) + '; max-age=' + maxAge + '; path=/; SameSite=Lax';
	} catch(e) {}
}

const _arkCardStatesCache = {};
let _arkUciCardStatesInitialized = false;
const _saveCardStateTimers = Object.create(null);

function parseCardStatesString(str) {
	const res = {};
	if (!str || typeof str !== 'string') return res;
	const parts = str.split(',');
	for (let i = 0; i < parts.length; i++) {
		const pair = parts[i].trim();
		if (!pair) continue;
		const colon = pair.indexOf(':');
		if (colon > 0) {
			const k = pair.substring(0, colon).trim();
			const v = pair.substring(colon + 1).trim();
			res[k] = (v === '1' || v === 'true' || v === 'expanded') ? 1 : 0;
		}
	}
	return res;
}

function serializeCardStates(obj) {
	if (!obj || typeof obj !== 'object') return '';
	const pairs = [];
	for (const k in obj) {
		if (Object.prototype.hasOwnProperty.call(obj, k)) {
			pairs.push(k + ':' + (obj[k] ? '1' : '0'));
		}
	}
	return pairs.join(',');
}

function initCardStatesFromUci(equipeDashboardConfig) {
	try {
		const vals = (equipeDashboardConfig && equipeDashboardConfig.values) ? equipeDashboardConfig.values : (equipeDashboardConfig || {});
		const main = vals.main || {};
		const uciStr = main.card_states || '';
		if (uciStr) {
			const parsed = parseCardStatesString(uciStr);
			for (const k in parsed) {
				if (_arkCardStatesCache[k] === undefined) {
					_arkCardStatesCache[k] = parsed[k];
				}
			}
		}
		_arkUciCardStatesInitialized = true;
	} catch(e) {}
}

function getCardAccordionState(cardId, defaultActive) {
	// 1. In-memory cache
	if (_arkCardStatesCache[cardId] !== undefined) {
		return { isExpanded: _arkCardStatesCache[cardId] === 1, hasUserPreference: true };
	}

	// 2. LocalStorage individual key
	if (typeof window !== 'undefined' && window.localStorage) {
		try {
			const saved = window.localStorage.getItem('ark_card_' + cardId);
			if (saved === '1' || saved === 'expanded' || saved === 'true' || saved === true) {
				_arkCardStatesCache[cardId] = 1;
				return { isExpanded: true, hasUserPreference: true };
			} else if (saved === '0' || saved === 'collapsed' || saved === 'false' || saved === false) {
				_arkCardStatesCache[cardId] = 0;
				return { isExpanded: false, hasUserPreference: true };
			}
		} catch(e) {}

		// LocalStorage bulk dictionary
		try {
			const bulk = JSON.parse(window.localStorage.getItem('ark_card_states') || '{}');
			if (bulk && bulk[cardId] !== undefined) {
				const exp = (bulk[cardId] === 1 || bulk[cardId] === true || bulk[cardId] === '1');
				_arkCardStatesCache[cardId] = exp ? 1 : 0;
				return { isExpanded: exp, hasUserPreference: true };
			}
		} catch(e) {}
	}

	// 3. Cookie fallback
	const cookieStr = getCookie('ark_card_states');
	if (cookieStr) {
		const parsed = parseCardStatesString(cookieStr);
		if (parsed[cardId] !== undefined) {
			const exp = (parsed[cardId] === 1);
			_arkCardStatesCache[cardId] = exp ? 1 : 0;
			try {
				if (typeof window !== 'undefined' && window.localStorage) {
					window.localStorage.setItem('ark_card_' + cardId, exp ? '1' : '0');
				}
			} catch(e) {}
			return { isExpanded: exp, hasUserPreference: true };
		}
	}

	// 4. Default active fallback
	return { isExpanded: !!defaultActive, hasUserPreference: false };
}

function saveCardAccordionState(cardId, isExpanded) {
	const val = isExpanded ? 1 : 0;
	_arkCardStatesCache[cardId] = val;

	// 1. LocalStorage
	if (typeof window !== 'undefined' && window.localStorage) {
		try {
			window.localStorage.setItem('ark_card_' + cardId, val ? '1' : '0');
			let bulk = {};
			try { bulk = JSON.parse(window.localStorage.getItem('ark_card_states') || '{}'); } catch(e) {}
			bulk[cardId] = val;
			window.localStorage.setItem('ark_card_states', JSON.stringify(bulk));
		} catch(e) {}
	}

	// 2. Cookie (1 year)
	try {
		const cookieStr = getCookie('ark_card_states') || '';
		const currentObj = parseCardStatesString(cookieStr);
		for (const k in _arkCardStatesCache) {
			currentObj[k] = _arkCardStatesCache[k];
		}
		currentObj[cardId] = val;
		const serialized = serializeCardStates(currentObj);
		setCookie('ark_card_states', serialized, 31536000);
	} catch(e) {}

	// 3. Router UCI (debounced background RPC per cardId)
	if (typeof fs !== 'undefined' && typeof fs.exec === 'function') {
		if (_saveCardStateTimers[cardId] && typeof window !== 'undefined' && typeof window.clearTimeout === 'function') {
			window.clearTimeout(_saveCardStateTimers[cardId]);
			delete _saveCardStateTimers[cardId];
		}
		const saveTask = function() {
			delete _saveCardStateTimers[cardId];
			try {
				fs.exec('/usr/sbin/equipe-dashboard-control', ['card-state-save', cardId, val ? '1' : '0']).catch(function() {});
			} catch(e) {}
		};
		if (typeof window !== 'undefined' && typeof window.setTimeout === 'function') {
			_saveCardStateTimers[cardId] = window.setTimeout(saveTask, 300);
		} else {
			saveTask();
		}
	}
}

function setupCardAccordion(options) {
	const cardId = options.id;
	const cardEl = options.cardEl;
	const titleEl = options.titleEl;
	const bodyEl = options.bodyEl;
	const isActive = !!options.isActive;
	const onToggle = options.onToggle;

	const stateInfo = getCardAccordionState(cardId, isActive);
	let isExpanded = stateInfo.isExpanded;
	let hasSavedState = stateInfo.hasUserPreference;

	const getAccordionAriaLabel = function(exp) {
		return exp ? _t('Recolher painel') : _t('Expandir painel');
	};
	const getAccordionBtnText = function(exp) {
		return exp ? _t('Recolher ▴') : _t('Expandir ▾');
	};

	const expandBtn = E('button', {
		class: 'ex-mini-button ex-accordion-toggle-btn',
		type: 'button',
		'aria-expanded': isExpanded ? 'true' : 'false',
		'aria-label': getAccordionAriaLabel(isExpanded)
	}, [getAccordionBtnText(isExpanded)]);

	function applyState(expanded, userInitiated) {
		isExpanded = !!expanded;
		if (expandBtn) {
			expandBtn.textContent = getAccordionBtnText(isExpanded);
			if (typeof expandBtn.setAttribute === 'function') {
				expandBtn.setAttribute('aria-expanded', isExpanded ? 'true' : 'false');
				expandBtn.setAttribute('aria-label', getAccordionAriaLabel(isExpanded));
			}
		}

		if (cardEl && cardEl.classList) {
			if (isExpanded) {
				cardEl.classList.remove('is-collapsed');
				cardEl.classList.add('is-expanded');
			} else {
				cardEl.classList.remove('is-expanded');
				cardEl.classList.add('is-collapsed');
			}
		}

		if (bodyEl) {
			if (typeof bodyEl.setAttribute === 'function') {
				bodyEl.setAttribute('aria-hidden', isExpanded ? 'false' : 'true');
			}
			if (bodyEl.classList) {
				if (isExpanded) {
					bodyEl.classList.remove('collapsed');
					bodyEl.classList.add('expanded');
				} else {
					bodyEl.classList.remove('expanded');
					bodyEl.classList.add('collapsed');
				}
			}
		}

		if (typeof onToggle === 'function') {
			try { onToggle(isExpanded, userInitiated); } catch(e) {}
		}
	}

	function toggle() {
		const nextState = !isExpanded;
		hasSavedState = true;
		saveCardAccordionState(cardId, nextState);
		applyState(nextState, true);
	}

	expandBtn.addEventListener('click', function(ev) {
		ev.preventDefault();
		ev.stopPropagation();
		toggle();
	});

	if (titleEl) {
		titleEl.classList.add('ex-accordion-header');
		titleEl.addEventListener('click', function(ev) {
			if (ev.target && ev.target.closest('button, a, input, select, label, .ex-switch, .ex-card-title-actions')) {
				return;
			}
			toggle();
		});
	}

	applyState(isExpanded, false);

	return {
		expandBtn: expandBtn,
		applyState: applyState,
		toggle: toggle,
		isExpanded: function() { return isExpanded; },
		updateActiveState: function(newActive) {
			if (!hasSavedState) {
				applyState(!!newActive, false);
			}
		}
	};
}

function withButtonFeedback(button, actionFn, options) {
	if (!button || button.disabled) return Promise.resolve();
	options = options || {};
	const origNodes = Array.prototype.slice.call(button.childNodes || []).map(function(n) {
		return (n && typeof n.cloneNode === 'function') ? n.cloneNode(true) : n;
	});
	const origText = (button.textContent || '').trim();
	const loadingText = options.loadingText ? _t(options.loadingText) : (origText + '…');
	const successText = options.successText ? _t(options.successText) : ('✓ ' + _t(options.doneText || 'Concluído'));
	const restoreOrig = function() {
		button.textContent = '';
		if (origNodes.length > 0 && typeof button.appendChild === 'function') {
			origNodes.forEach(function(n) {
				button.appendChild((n && typeof n.cloneNode === 'function') ? n.cloneNode(true) : n);
			});
		} else {
			button.textContent = origText;
		}
	};

	button.disabled = true;
	button.classList.add('is-busy');
	button.textContent = '';
	const spinner = (typeof E === 'function') ? E('span', { class: 'ex-spinner-inline' }) : (typeof document !== 'undefined' && typeof document.createElement === 'function' ? (function(){ const s = document.createElement('span'); s.className = 'ex-spinner-inline'; return s; })() : null);
	if (spinner && typeof button.appendChild === 'function') {
		button.appendChild(spinner);
		button.appendChild(document.createTextNode(' ' + loadingText));
	} else {
		button.textContent = loadingText;
	}

	return Promise.resolve()
		.then(function() { return actionFn(); })
		.then(function(res) {
			button.classList.remove('is-busy');
			button.classList.add('is-success');
			button.textContent = successText;
			if (options.successToast) {
				ui.addNotification(null, E('p', {}, [_t(options.successToast)]), 'info');
			}
			window.setTimeout(function() {
				button.classList.remove('is-success');
				restoreOrig();
				button.disabled = false;
				if (typeof options.onSuccess === 'function') options.onSuccess(res);
			}, options.resetDelay || 1500);
			return res;
		})
		.catch(function(err) {
			button.classList.remove('is-busy');
			button.classList.add('is-error');
			button.textContent = '❌ ' + _t(options.errorText || 'Erro');
			const msg = (err && (err.message || err.stderr)) ? _t(err.message || err.stderr) : _t('Falha ao executar operação');
			ui.addNotification(null, E('p', {}, [msg]), 'danger');
			window.setTimeout(function() {
				button.classList.remove('is-error');
				restoreOrig();
				button.disabled = false;
				if (typeof options.onError === 'function') options.onError(err);
			}, 2500);
			throw err;
		});
}

function arkCreateMeshPairButton(fsRef, uiRef, checkFn, tFn, isCompact) {
	let activeToken = null;
	let clearTimer = null;
	const defaultLabel = tFn(isCompact ? '🔑 Parear Ponto (3 min)' : '🔑 Gerar Código (3 min)');
	const attrs = {
		class: isCompact ? 'ex-mini-button' : 'btn cbi-button cbi-button-action',
		type: 'button',
		style: isCompact ? 'font-size: 11.5px; font-weight: 700; white-space: nowrap;' : 'font-size: 12px; font-weight: 700;',
		title: isCompact ? tFn('Gerar código temporário (3 min) para um Ponto de Acesso / Satélite importar o Wi-Fi deste Mestre') : null,
		click: function(ev) {
			if (isCompact && ev && typeof ev.stopPropagation === 'function') ev.stopPropagation();
			const btn = ev.currentTarget;
			if (activeToken) {
				if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
					navigator.clipboard.writeText(activeToken).catch(function() {});
				}
				uiRef.addNotification(null, E('p', {}, [tFn('Código de pareamento copiado: %s').replace('%s', activeToken)]), 'info');
				return;
			}
			btn.disabled = true;
			btn.textContent = tFn('Gerando código…');
			fsRef.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-pair-open']).then(checkFn).then(function(res) {
				btn.disabled = false;
				const data = JSON.parse((res && res.stdout) || '{}');
				if (!data.ok || !data.token) throw new Error(tFn('Falha ao gerar código de pareamento'));
				activeToken = data.token;
				if (clearTimer) window.clearTimeout(clearTimer);
				clearTimer = window.setTimeout(function() {
					activeToken = null;
					btn.textContent = defaultLabel;
				}, (data.expires_in || 180) * 1000);
				btn.textContent = tFn('🔑 Código ativo: %s (copiar)').replace('%s', data.token);
				if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
					navigator.clipboard.writeText(data.token).catch(function() {});
				}
				uiRef.addNotification(null, E('p', {}, [tFn('Janela de pareamento aberta por 3 minutos! Código: %s').replace('%s', data.token)]), 'info');
			}).catch(function(err) {
				btn.disabled = false;
				btn.textContent = defaultLabel;
				uiRef.addNotification(null, E('p', {}, [String((err && err.message) || err)]), 'danger');
			});
		}
	};
	if (!attrs.title) delete attrs.title;
	return E('button', attrs, [defaultLabel]);
}




