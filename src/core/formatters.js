function arkEscapeHtml(val){
	return String(val == null ? '' : val)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;')
		.replace(/'/g, '&#39;');
}
function _arkDictLookup(dict, key) {
	if (typeof arkI18nLookup === 'function') return arkI18nLookup(dict, key);
	if (!dict || key == null || !Object.prototype.hasOwnProperty.call(dict, key)) return undefined;
	const v = dict[key];
	return typeof v === 'string' && v ? v : undefined;
}
function translateText(value){
	let s=String(value==null?'':value);
	if (dashboardLanguage === 'pt-br' || !s) return s;

	const leadMatch = s.match(/^\s*/);
	const trailMatch = s.match(/\s*$/);
	const lead = leadMatch ? leadMatch[0] : '';
	const trail = trailMatch ? trailMatch[0] : '';
	const trimmed = s.slice(lead.length, s.length - (trail ? trail.length : 0));
	if (!trimmed) return s;

	const iconMatch = trimmed.match(/^((?:[\uD800-\uDBFF][\uDC00-\uDFFF]|\uFE0F|[\u2000-\u3300]|\uD83C[\uDF00-\uDFFF]|\uD83D[\uDC00-\uDE4F]|\uD83E[\uDD00-\uDDFF]|[\u2600-\u27BF]|●|↓|↑)\s*)+/);
	const iconPrefix = iconMatch ? iconMatch[0] : '';
	const coreText = iconPrefix ? trimmed.slice(iconPrefix.length) : trimmed;
	const normCore = coreText.replace(/\u2011/g, '-');
	const normTrimmed = trimmed.replace(/\u2011/g, '-');

	if (dashboardLanguage === 'en') {
		let hit;
		if ((hit = _arkDictLookup(EN, s))) return hit;
		if ((hit = _arkDictLookup(EN, trimmed))) return lead + hit + trail;
		if ((hit = _arkDictLookup(EN, normTrimmed))) return lead + hit + trail;
		if (iconPrefix && (hit = _arkDictLookup(EN, coreText))) return lead + iconPrefix + hit + trail;
		if (iconPrefix && (hit = _arkDictLookup(EN, normCore))) return lead + iconPrefix + hit + trail;
		s=s.replace(/^Total recebido: /,'Total received: ').replace(/^Total enviado: /,'Total sent: ').replace(/^Pico /,'Peak ').replace(/ amostras • /,' samples • ').replace(/ amostra • /,' sample • ').replace(/ até agora$/,' to now');
		s=s.replace(/ conectado(s)?$/,' connected').replace(/ conectado(s)? no Wi-Fi$/,' connected on Wi-Fi').replace(/ neste ponto • /,' on this node • ').replace(/ na rede$/,' on network').replace(/ no Wi-Fi$/,' on Wi-Fi').replace(/Canal /g,'Channel ').replace(/ • automático/g,' • automatic').replace(/ • manual/g,' • manual').replace(/ • ocupação /g,' • occupancy ').replace(/^Ruído:/,'Noise:').replace(/ visitantes$/,' guests').replace(/ ATIVA$/,' ACTIVE').replace(/ ATIVAS$/,' ACTIVE');
		s=s.replace(/^Ligado • /,'On • ').replace(/^Desligado • /,'Off • ').replace(/ canais definidos manualmente/,' manually selected channels').replace(/ o roteador escolhe os canais/,' the router selects channels');
		s=s.replace(/^LIGADA$/,'ON').replace(/^DESLIGADA$/,'OFF').replace(/Recolher\s*[▴▲^]?/g,'Collapse ▴').replace(/Expandir\s*[▾▼v]?/g,'Expand ▾').replace(/^PADRÃO$/,'DEFAULT');
		s=s.replace(/^Ativo • /,'Active • ').replace(/^Desativado • /,'Disabled • ');
		s=s.replace(/^● Conectado$/,'● Connected').replace(/^Ativo \((:\d+)\)$/,'Active ($1)').replace(/^(\d+) ativos \((\d+) total\)$/,'$1 active ($2 total)');
		s=s.replace(/^🌐 Cliente VPN \(Conectado\)$/,'🌐 VPN Client (Connected)');
		s=s.replace(/^Túnel Cliente conectado a (.+?)\. O tráfego do roteador está protegido via VPN\.$/,'Client tunnel connected to $1. Router traffic is protected via VPN.');
		s=s.replace(/^WAN(\d+) limites$/,'WAN$1 limits');
		s=s.replace(/^Visitantes com upload limitado/,'Guests with limited upload');
		s=s.replace(/^ATIVO \(LOCAL\)$/,'ACTIVE (LOCAL)').replace(/^CLIENTE CONECTADO$/,'CLIENT CONNECTED');
		s=s.replace(/(\d+)\s+otimizaç(ão ativa|ões ativas) • toque para configurar/g,'$1 active optimizations • tap to configure');
		s=s.replace(/Controles de estabilidade e memória para eventos • toque para configurar/g,'Stability and memory controls for events • tap to configure');
		s=s.replace(/(\d+)\s+conexões ativas no NAT • (\d+)% da tabela/g,'$1 active NAT connections • $2% of table');
		s=s.replace(/Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas \(padrão de 1 hora ativo\)\./g,'Controls active firewall connections table and recycling of dead connections (1-hour default active).');
		s=s.replace(/Tabela dimensionada para ([\d\.]+) conexões\./g,'Table sized for $1 connections.');
		s=s.replace(/Expande a tabela para ([\d\.]+) conexões simultâneas\./g,'Expands table to $1 concurrent connections.');
		s=s.replace(/• lista aberta/g,'• open list').replace(/• lista recolhida/g,'• collapsed list');
		s=s.replace(/• modo econômico/g,'• eco mode').replace(/• modo turbo/g,'• turbo mode');
		s=s.replace(/sessão de (\d+) horas • atualização a cada (\d+) segundo(s)?/g,'$1-hour session • updates every $2 second$3');
		s=s.replace(/Encendido hace /g,'Up for ').replace(/Ligado há /g,'Up for ');
		s=s.replace(/(\d+)% em uso • (.+)/g,'$1% in use • $2');
		s=s.replace(/livre ([\d\.]+\s+[KMGTP]?B) \/ total ([\d\.]+\s+[KMGTP]?B)/g,'free $1 / total $2');
		s=s.replace(/Flash Interna • livre ([\d\.]+\s+[KMGTP]?B)/g,'Internal Flash • free $1');
		s=s.replace(/^CRÍTICO PARA (.*)$/,'CRITICAL FOR $1').replace(/^RECOMENDADO PARA (.*)$/,'RECOMMENDED FOR $1');
		s=s.replace(/^ROTEADORES <= 16MB(.*)$/,'ROUTERS <= 16MB$1');
		s=s.replace(/Resolução local gerenciada pelo (.+?)\. O modo All-Servers está desativado para impedir que servidores públicos recebam requisições simultâneas e burlem suas listas de filtros\./g,'Local resolution managed by $1. All-Servers mode is disabled to prevent public servers from receiving simultaneous requests and bypassing filter lists.');
		s=s.replace(/A distribuição já está ativa na (WAN\d*)\. Desative na \1 primeiro para ativar aqui\./g,'IPv6 distribution is already active on $1. Disable it on $1 first to enable here.');
		return s;
	}
	if (dashboardLanguage === 'es') {
		let hit;
		if ((hit = _arkDictLookup(ES, s))) return hit;
		if ((hit = _arkDictLookup(ES, trimmed))) return lead + hit + trail;
		if ((hit = _arkDictLookup(ES, normTrimmed))) return lead + hit + trail;
		if (iconPrefix && (hit = _arkDictLookup(ES, coreText))) return lead + iconPrefix + hit + trail;
		if (iconPrefix && (hit = _arkDictLookup(ES, normCore))) return lead + iconPrefix + hit + trail;
		s=s.replace(/^Total recebido: /,'Total recibido: ').replace(/^Total enviado: /,'Total enviado: ').replace(/^Pico /,'Pico ').replace(/ amostras • /,' muestras • ').replace(/ amostra • /,' muestra • ').replace(/ até agora$/,' hasta ahora');
		s=s.replace(/ conectado(s)?$/,' conectado(s)').replace(/ conectado(s)? no Wi-Fi$/,' conectado(s) en Wi-Fi').replace(/ neste ponto • /,' en este nodo • ').replace(/ na rede$/,' en red').replace(/ no Wi-Fi$/,' en Wi-Fi').replace(/Canal /g,'Canal ').replace(/ • automático/g,' • automático').replace(/ • manual/g,' • manual').replace(/ • ocupação /g,' • ocupación ').replace(/^Ruído:/,'Ruido:').replace(/ visitantes$/,' invitados').replace(/ ATIVA$/,' ACTIVA').replace(/ ATIVAS$/,' ACTIVAS');
		s=s.replace(/^Ligado • /,'Encendido • ').replace(/^Desligado • /,'Apagado • ').replace(/ canais definidos manualmente/,' canales seleccionados manualmente').replace(/ o roteador escolhe os canais/,' el router elige los canales');
		s=s.replace(/^LIGADA$/,'ACTIVADA').replace(/^DESLIGADA$/,'DESACTIVADA').replace(/Recolher\s*[▴▲^]?/g,'Colapsar ▴').replace(/Expandir\s*[▾▼v]?/g,'Expandir ▾').replace(/^PADRÃO$/,'POR DEFECTO');
		s=s.replace(/^Ativo • /,'Activo • ').replace(/^Desativado • /,'Desactivado • ');
		s=s.replace(/^● Conectado$/,'● Conectado').replace(/^Ativo \((:\d+)\)$/,'Activo ($1)').replace(/^(\d+) ativos \((\d+) total\)$/,'$1 activos ($2 total)');
		s=s.replace(/^🌐 Cliente VPN \(Conectado\)$/,'🌐 Cliente VPN (Conectado)');
		s=s.replace(/^Túnel Cliente conectado a (.+?)\. O tráfego do roteador está protegido via VPN\.$/,'Túnel Cliente conectado a $1. El tráfico del enrutador está protegido vía VPN.');
		s=s.replace(/^WAN(\d+) limites$/,'Límites WAN$1');
		s=s.replace(/^Visitantes com upload limitado/,'Invitados con subida limitada');
		s=s.replace(/^ATIVO \(LOCAL\)$/,'ACTIVO (LOCAL)').replace(/^CLIENTE CONECTADO$/,'CLIENTE CONECTADO');
		s=s.replace(/(\d+)\s+otimizaç(ão ativa|ões ativas) • toque para configurar/g,'$1 optimizaciones activas • toque para configurar');
		s=s.replace(/Controles de estabilidade e memória para eventos • toque para configurar/g,'Controles de estabilidad y memoria para eventos • toque para configurar');
		s=s.replace(/(\d+)\s+conexões ativas no NAT • (\d+)% da tabela/g,'$1 conexiones activas en NAT • $2% de la tabla');
		s=s.replace(/Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas \(padrão de 1 hora ativo\)\./g,'Controla la tabla de conexiones activas del cortafuegos y el reciclaje de conexiones muertas (estándar de 1 hora activo).');
		s=s.replace(/Tabela dimensionada para ([\d\.]+) conexões\./g,'Tabla dimensionada para $1 conexiones.');
		s=s.replace(/Expande a tabela para ([\d\.]+) conexões simultâneas\./g,'Expande la tabla a $1 conexiones simultáneas.');
		s=s.replace(/• lista aberta/g,'• lista abierta').replace(/• lista recolhida/g,'• lista plegada');
		s=s.replace(/• modo econômico/g,'• modo económico').replace(/• modo turbo/g,'• modo turbo');
		s=s.replace(/sessão de (\d+) horas • atualização a cada (\d+) segundo(s)?/g,'sesión de $1 horas • actualización cada $2 segundo$3');
		s=s.replace(/Ligado há /g,'Encendido hace ');
		s=s.replace(/(\d+)% em uso • (.+)/g,'$1% en uso • $2');
		s=s.replace(/livre ([\d\.]+\s+[KMGTP]?B) \/ total ([\d\.]+\s+[KMGTP]?B)/g,'libre $1 / total $2');
		s=s.replace(/Flash Interna • livre ([\d\.]+\s+[KMGTP]?B)/g,'Flash Interna • libre $1');
		s=s.replace(/^CRÍTICO PARA (.*)$/,'CRÍTICO PARA $1').replace(/^RECOMENDADO PARA (.*)$/,'RECOMENDADO PARA $1');
		s=s.replace(/^ROTEADORES <= 16MB(.*)$/,'ENRUTADORES <= 16MB$1');
		s=s.replace(/Resolução local gerenciada pelo (.+?)\. O modo All-Servers está desativado para impedir que servidores públicos recebam requisições simultâneas e burlem suas listas de filtros\./g,'Resolución local gestionada por $1. El modo All-Servers está desactivado para evitar que servidores públicos reciban solicitudes simultáneas y evadan sus listas de filtros.');
		s=s.replace(/A distribuição já está ativa na (WAN\d*)\. Desative na \1 primeiro para ativar aqui\./g,'La distribución ya está activa en $1. Desactívela en $1 primero para activarla aquí.');
		return s;
	}
	return s;
}
function translateAttributes(el){
	if(!el||el.nodeType!==Node.ELEMENT_NODE)return;
	if(el.hasAttribute('title')){
		const t=translateText(el.getAttribute('title'));
		if(t!==el.getAttribute('title'))el.setAttribute('title',t);
	}
	if(el.hasAttribute('placeholder')){
		const p=translateText(el.getAttribute('placeholder'));
		if(p!==el.getAttribute('placeholder'))el.setAttribute('placeholder',p);
	}
	if(el.hasAttribute('aria-label')){
		const a=translateText(el.getAttribute('aria-label'));
		if(a!==el.getAttribute('aria-label'))el.setAttribute('aria-label',a);
	}
	if(el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type) && el.value){
		const v=translateText(el.value);
		if(v!==el.value)el.value=v;
	}
}
function translateTree(root){
	if(dashboardLanguage==='pt-br'||!root)return;
	if(root.nodeType===Node.TEXT_NODE){
		if(!root.parentNode||!/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(root.parentNode.nodeName)){
			const v=translateText(root.nodeValue);
			if(v!==root.nodeValue)root.nodeValue=v;
		}
		return;
	}
	if(root.nodeType===Node.ELEMENT_NODE){
		translateAttributes(root);
		if(root.querySelectorAll){
			const tagged=root.querySelectorAll('[title],[placeholder],[aria-label],input[type="button"],input[type="submit"],input[type="reset"]');
			for(let i=0;i<tagged.length;i++)translateAttributes(tagged[i]);
		}
	}
	const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT);
	let n;
	while((n=walker.nextNode())){
		if(n.parentNode&&/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(n.parentNode.nodeName))continue;
		const v=translateText(n.nodeValue);
		if(v!==n.nodeValue)n.nodeValue=v;
	}
}
function enableTranslation(){
	if(dashboardLanguage==='pt-br')return;
	translateTree(document.body);
	if(translationObserver)return;
	translationObserver=new MutationObserver(function(records){
		records.forEach(function(r){
			r.addedNodes.forEach(function(n){translateTree(n);});
			if(r.type==='characterData'&&r.target){
				if(r.target.parentNode&&/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA)$/.test(r.target.parentNode.nodeName))return;
				const v=translateText(r.target.nodeValue);
				if(v!==r.target.nodeValue)r.target.nodeValue=v;
			}
		});
	});
	translationObserver.observe(document.body,{subtree:true,childList:true,characterData:true});
}

function safe(promise, fallback, timeoutMs) {
	if (!promise || typeof promise.then !== 'function') return Promise.resolve(fallback);
	var timeout = timeoutMs || 12000;
	var timer = null;
	var timeoutPromise = new Promise(function(_, reject) {
		timer = window.setTimeout(function() {
			reject(new Error('Operation timed out'));
		}, timeout);
	});
	return L.resolveDefault(
		Promise.race([promise, timeoutPromise]).finally(function() {
			if (timer) window.clearTimeout(timer);
		}),
		fallback
	);
}

function getDeviceIcon(name) {
	const n = String(name || '').toLowerCase();
	if (n.indexOf('gamer') >= 0 || n.indexOf('playstation') >= 0 || n.indexOf('ps5') >= 0 || n.indexOf('ps4') >= 0 || n.indexOf('xbox') >= 0 || n.indexOf('nintendo') >= 0 || n.indexOf('switch') >= 0 || n.indexOf('game') >= 0) return '🎮';
	if (n.indexOf('tv') >= 0 || n.indexOf('box') >= 0 || n.indexOf('chromecast') >= 0 || n.indexOf('roku') >= 0 || n.indexOf('fire') >= 0 || n.indexOf('smart') >= 0) return '📺';
	if (n.indexOf('pc') >= 0 || n.indexOf('desktop') >= 0 || n.indexOf('computador') >= 0 || n.indexOf('notebook') >= 0 || n.indexOf('macbook') >= 0 || n.indexOf('laptop') >= 0 || n.indexOf('dell') >= 0 || n.indexOf('lenovo') >= 0) return '💻';
	if (n.indexOf('iphone') >= 0 || n.indexOf('ipad') >= 0 || n.indexOf('galaxy') >= 0 || n.indexOf('s23') >= 0 || n.indexOf('celular') >= 0 || n.indexOf('phone') >= 0 || n.indexOf('redmi') >= 0 || n.indexOf('xiaomi') >= 0 || n.indexOf('motorola') >= 0 || n.indexOf('apple') >= 0) return '📱';
	if (n.indexOf('alexa') >= 0 || n.indexOf('echo') >= 0 || n.indexOf('sound') >= 0 || n.indexOf('som') >= 0) return '🔊';
	if (n.indexOf('camera') >= 0 || n.indexOf('câmera') >= 0 || n.indexOf('porteiro') >= 0 || n.indexOf('intelbras') >= 0 || n.indexOf('icomm') >= 0) return '📹';
	if (n.indexOf('lamp') >= 0 || n.indexOf('luz') >= 0 || n.indexOf('apagador') >= 0 || n.indexOf('tomada') >= 0 || n.indexOf('medidor') >= 0) return '💡';
	return '🖥️';
}

function formatRate(bits) {
	bits = Number(bits) || 0;
	if (bits >= 1000000000) return (bits / 1000000000).toFixed(bits >= 10000000000 ? 1 : 2) + ' Gbps';
	if (bits >= 1000000) return (bits / 1000000).toFixed(bits >= 10000000 ? 1 : 2) + ' Mbps';
	if (bits >= 1000) return (bits / 1000).toFixed(1) + ' Kbps';
	return bits.toFixed(0) + ' bps';
}
function kbpsToMbpsInput(kbps) {
	if (kbps == null || String(kbps).trim() === '') return '';
	const value = Number(kbps);
	if (!isFinite(value) || value <= 0) return '0';
	return String(Math.round(value) / 1000);
}
function mbpsToKbps(value) {
	if (value == null || String(value).trim() === '') return '';
	const rate = Number(value);
	if (!isFinite(rate) || rate < 0) return null;
	return String(Math.round(rate * 1000));
}
function formatBytes(bytes) {
	bytes = Number(bytes) || 0;
	const units = [ 'B', 'KB', 'MB', 'GB', 'TB' ]; let unit = 0;
	while (bytes >= 1024 && unit < units.length - 1) { bytes /= 1024; unit++; }
	return bytes.toFixed(unit > 1 ? 1 : 0) + ' ' + units[unit];
}
if (!String.prototype.format) {
	String.prototype.format = function() {
		var args = arguments;
		var i = 0;
		return this.replace(/%[sdh]/g, function() { return args[i++]; });
	};
}
function formatUptime(seconds) {
	seconds = Math.max(0, Number(seconds) || 0);
	const d = Math.floor(seconds / 86400), h = Math.floor((seconds % 86400) / 3600), m = Math.floor((seconds % 3600) / 60);
	return d ? (d + 'd ' + h + 'h ' + m + 'm') : (h ? (h + 'h ' + m + 'm') : (m + 'm'));
}
function text(id, value) { const n = document.getElementById(id); if (n) n.textContent = value == null ? '—' : String(value); }
function setPill(id, state, label) { const n = document.getElementById(id); if (n) { n.className = 'ex-pill ' + state; n.textContent = label; } }

if (typeof window !== 'undefined' && !window._arkTxState) {
	window._arkTxState = {
		activeCount: 0,
		epoch: 0,
		cooldownUntil: 0,
		currentCmd: null,
		startedAt: 0,
		watchdogTimer: null,
		escapeTimer: null,
		reloadPending: false,
		lastBusyToastAt: 0
	};
}

function isMutationLocked() {
	if (typeof window === 'undefined' || !window._arkTxState) return false;
	const st = window._arkTxState;
	if (st.activeCount > 0 && st.startedAt > 0 && (Date.now() - st.startedAt > 45000)) {
		forceReleaseMutationLock('watchdog_safety_cap');
		return false;
	}
	return st.activeCount > 0;
}

function isPollingSuppressed() {
	if (typeof window === 'undefined' || !window._arkTxState) return false;
	const st = window._arkTxState;
	return isMutationLocked() || Date.now() < (st.cooldownUntil || 0) || !!st.reloadPending;
}

function forceReleaseMutationLock(reason) {
	if (typeof window === 'undefined' || !window._arkTxState) return;
	const st = window._arkTxState;
	const now = Date.now();
	st.activeCount = 0;
	st.currentCmd = null;
	st.startedAt = 0;
	st.reloadPending = false;
	// L6A-P1-04: preservar cooldown ativo de mutacao real (nao sobrescrever nem estender)
	if (!st.cooldownUntil || st.cooldownUntil <= now) {
		if (reason && reason !== 'completed' && reason !== 'manual_escape') {
			st.cooldownUntil = now + 800;
		}
	}
	if (st.watchdogTimer) { window.clearTimeout(st.watchdogTimer); st.watchdogTimer = null; }
	if (st.escapeTimer) { window.clearTimeout(st.escapeTimer); st.escapeTimer = null; }
	if (typeof document !== 'undefined' && document.body) {
		document.body.classList.remove('ark-mutation-busy');
		const banner = document.getElementById('ark-tx-banner');
		if (banner) banner.classList.remove('is-visible');
	}
}

function classifyArkMutation(cmd, args) {
	if (String(cmd || '').indexOf('equipe-dashboard-control') === -1) {
		return { readOnly: true };
	}
	const act = String((args && args[0]) || '');
	const sub = String((args && args[1]) || '');
	if (act === 'audit-system' || act === 'ark-doctor') {
		const isFix = Array.isArray(args) && args.slice(1).some(function(a) {
			return /^(--auto|auto|--fix|fix|fix-run|doctor-fix|fix=1)$/.test(String(a || ''));
		});
		if (!isFix) return { readOnly: true };
		return { readOnly: false, estSec: 12, ttlMs: 40000, cooldownMs: 2800, label: 'Executando operação de sistema (~10–15s)…' };
	}
	if (
		!act ||
		/(-status|-status-.*|-get|-list|-check|-audit|-info|-discover|-fingerprints|-stations|-processes|-logs|-log|-telemetry|-qr|-stage)$/.test(act) ||
		/^(features|fast-targets|doctor-run|card-state-save|starlink-telemetry|autowan-can-convert|autowan-can-convert-wan|speedify-user|led-detect-topology|led-calibrate-curves|update-wan-led|update-led-alert|nat-stun-probe)$/.test(act) ||
		/^netwatch-(status|history|export|probe-once|start|stop|clear|config-set|flush)$/.test(act) ||
		/^speedtest-(status|result|start|stop)$/.test(act) ||
		(act === 'ksmbd-disk-action' && sub === 'format-prepare') ||
		/^(status|get|list|check|scan|discover|audit|info)$/.test(sub)
	) {
		return { readOnly: true };
	}
	if (/^(doctor-fix|fix-run|adblock-install|adblock-uninstall|feature-install|feature-remove|self-update-apply|manual-update-apply|ez-setup-|transmission-install|speedify|reboot-|safe-storage-reboot)/.test(act)) {
		return { readOnly: false, estSec: 12, ttlMs: 40000, cooldownMs: 2800, label: 'Executando operação de sistema (~10–15s)…' };
	}
	if (/^(wifi|channels|country|wan-|lan-|mwan|autowan-|system-network-mode-|pppoe-|ipv6-|sync-ipv6-firewall|system-hardware-tune)/.test(act) && !/^wifi-(iot-optimize|dfs-optimize|toggle|wps|roaming|txpower)/.test(act)) {
		return { readOnly: false, estSec: 6, ttlMs: 24000, cooldownMs: 2200, label: 'Sincronizando rádio / interfaces de rede (~5–8s)…' };
	}
	if (/^(sqm-|speedtest-apply|asu-check-toggle|irqbalance-|dns-turbo|adblock|zram-|dmz|upnp-|nat-fullcone-|network-capacity|profile|zerotier|wireguard|ntp-|time-|clock-|wifi-)/.test(act)) {
		return { readOnly: false, estSec: 4, ttlMs: 18000, cooldownMs: 1800, label: 'Aplicando regras e reiniciando serviço (~3–5s)…' };
	}
	return { readOnly: false, estSec: 2, ttlMs: 12000, cooldownMs: 1200, label: 'Aplicando configuração (~1–2s)…' };
}

function ensureArkTxBanner(profile) {
	if (typeof document === 'undefined' || !document.body || typeof document.createElement !== 'function') return;
	if (!document.getElementById('ark-tx-style') && document.head && typeof document.head.appendChild === 'function') {
		const styleEl = document.createElement('style');
		styleEl.id = 'ark-tx-style';
		styleEl.textContent =
			'.ark-tx-banner{position:fixed;top:50%;left:50%;transform:translate(-50%,-50%) scale(0.92);z-index:2147483640;min-width:280px;width:min(480px,calc(100vw - 28px));box-sizing:border-box;background:rgba(15,23,42,0.96);border:1px solid rgba(56,189,248,0.5);border-radius:16px;box-shadow:0 24px 64px rgba(0,0,0,0.75),0 0 0 1px rgba(56,189,248,0.2);padding:18px 22px;color:#f8fafc;opacity:0;pointer-events:none;transition:opacity .24s cubic-bezier(0.16,1,0.3,1),transform .24s cubic-bezier(0.16,1,0.3,1);backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);}' +
			'.ark-tx-banner.is-visible{opacity:1;transform:translate(-50%,-50%) scale(1);pointer-events:auto;}' +
			'.ark-tx-banner-row{display:flex;align-items:center;gap:14px;justify-content:space-between;}' +
			'.ark-tx-spinner{width:22px;height:22px;border:2.5px solid rgba(56,189,248,0.22);border-top-color:#38bdf8;border-radius:50%;animation:arkTxSpin .75s linear infinite;flex:0 0 auto;}' +
			'@keyframes arkTxSpin{to{transform:rotate(360deg);}}' +
			'.ark-tx-copy{flex:1 1 auto;min-width:0;}' +
			'.ark-tx-title{font-size:13.5px;font-weight:700;color:#f0f9ff;line-height:1.3;letter-spacing:-0.01em;}' +
			'.ark-tx-sub{font-size:11.5px;color:#94a3b8;margin-top:3px;line-height:1.35;}' +
			'.ark-tx-unlock-btn{background:rgba(245,158,11,0.18);border:1px solid rgba(245,158,11,0.5);color:#fbbf24;border-radius:8px;padding:4px 10px;font-size:11.5px;font-weight:700;cursor:pointer;flex:0 0 auto;transition:background .15s ease;}' +
			'.ark-tx-unlock-btn:hover{background:rgba(245,158,11,0.3);}' +
			'.ark-tx-track{height:4px;background:rgba(148,163,184,0.18);border-radius:4px;overflow:hidden;margin-top:12px;}' +
			'.ark-tx-bar{height:100%;width:10%;background:linear-gradient(90deg,#38bdf8,#10b981);border-radius:4px;}' +
			'body.ark-mutation-busy::after{content:"";position:fixed;inset:0;background:rgba(0,0,0,0.38);backdrop-filter:blur(2px);-webkit-backdrop-filter:blur(2px);z-index:2147483630;pointer-events:none;animation:arkTxFadeIn .2s ease forwards;}' +
			'@keyframes arkTxFadeIn{from{opacity:0;}to{opacity:1;}}' +
			'body.ark-mutation-busy .cbi-button:not(#ark-tx-unlock-btn),body.ark-mutation-busy .ex-mini-button:not(#ark-tx-unlock-btn),body.ark-mutation-busy .ex-hero-feature-button,body.ark-mutation-busy .ex-switch{opacity:0.68;cursor:wait;}';
		document.head.appendChild(styleEl);
	}
	let banner = document.getElementById('ark-tx-banner');
	if (!banner) {
		banner = E('div', { id: 'ark-tx-banner', class: 'ark-tx-banner', role: 'status', 'aria-live': 'polite' }, [
			E('div', { class: 'ark-tx-banner-row' }, [
				E('span', { class: 'ark-tx-spinner' }),
				E('div', { class: 'ark-tx-copy' }, [
					E('div', { id: 'ark-tx-title', class: 'ark-tx-title' }, ['Aplicando alterações…']),
					E('div', { id: 'ark-tx-eta', class: 'ark-tx-sub' }, ['Aguarde concluir para evitar conflitos'])
				]),
				E('button', {
					type: 'button',
					id: 'ark-tx-unlock-btn',
					class: 'ark-tx-unlock-btn',
					style: 'display:none;',
					click: function(ev) {
						if (ev && ev.stopPropagation) ev.stopPropagation();
						forceReleaseMutationLock('manual_escape');
						if (typeof ui !== 'undefined' && ui.addNotification) {
							ui.addNotification(null, E('p', {}, ['Interface destravada manualmente.']), 'info');
						}
					}
				}, ['Destravar'])
			]),
			E('div', { class: 'ark-tx-track' }, [
				E('div', { id: 'ark-tx-bar', class: 'ark-tx-bar' })
			])
		]);
		document.body.appendChild(banner);
	}
	const titleEl = document.getElementById('ark-tx-title');
	const etaEl = document.getElementById('ark-tx-eta');
	const barEl = document.getElementById('ark-tx-bar');
	const unlockBtn = document.getElementById('ark-tx-unlock-btn');
	if (titleEl) titleEl.textContent = (profile && profile.label) || 'Aplicando alterações…';
	if (etaEl) etaEl.textContent = 'Tempo estimado: ~' + ((profile && profile.estSec) || 3) + 's • Outras ações bloqueadas até concluir';
	if (unlockBtn) unlockBtn.style.display = 'none';
	if (barEl && barEl.style) {
		barEl.style.transition = 'none';
		barEl.style.width = '10%';
		if (typeof window !== 'undefined' && window.setTimeout) {
			window.setTimeout(function() {
				if (barEl && barEl.style) {
					barEl.style.transition = 'width ' + (((profile && profile.estSec) || 3) * 1000) + 'ms cubic-bezier(0.22, 1, 0.36, 1)';
					barEl.style.width = '92%';
				}
			}, 30);
		}
	}
	if (banner.classList) banner.classList.add('is-visible');
	if (document.body.classList) document.body.classList.add('ark-mutation-busy');
}

function installArkTransactionCoordinator() {
	if (typeof window === 'undefined') return;
	const stInit = window._arkTxState;
	if (stInit && typeof stInit.modalSeq !== 'number') {
		stInit.modalSeq = 0;
		stInit.modalOpen = false;
		stInit.staleModalCallbackDepth = 0;
	}
	const uiObj = (typeof ui !== 'undefined' && ui) || (window.L && window.L.ui) || window.ui;
	if (uiObj && typeof uiObj.showModal === 'function' && !uiObj._arkModalSeqWrapped) {
		uiObj._arkModalSeqWrapped = true;
		const origShowModal = uiObj.showModal;
		const origHideModal = uiObj.hideModal;
		uiObj.showModal = function() {
			const st = window._arkTxState;
			if (st && st.staleModalCallbackDepth > 0) {
				return null;
			}
			if (st) {
				st.modalOpen = true;
				st.modalSeq = (st.modalSeq || 0) + 1;
			}
			return origShowModal.apply(this, arguments);
		};
		if (typeof origHideModal === 'function') {
			uiObj.hideModal = function() {
				const st = window._arkTxState;
				if (st) {
					st.modalOpen = false;
					st.modalSeq = (st.modalSeq || 0) + 1;
					st.staleModalCallbackDepth = 0;
				}
				return origHideModal.apply(this, arguments);
			};
		}
	}
	if (typeof fs !== 'undefined' && fs && typeof fs.exec === 'function' && !fs._arkTxWrapped) {
		const origExec = fs.exec;
		fs._arkTxWrapped = true;
		fs.exec = function(cmd, args) {
			const profile = classifyArkMutation(cmd, args);
			const st = window._arkTxState;
			if (profile.readOnly) {
				const hasContains = typeof document !== 'undefined' && document.body && document.body.classList && typeof document.body.classList.contains === 'function';
				const bodyHasModal = hasContains && document.body.classList.contains('modal-overlay-active');
				const startModalOpen = !!((st && st.modalOpen) || bodyHasModal);
				const startModalSeq = (st && st.modalSeq) || 0;
				return origExec.apply(this, arguments).then(function(res) {
					const nowBodyModal = hasContains ? document.body.classList.contains('modal-overlay-active') : !!(st && st.modalOpen);
					if (startModalOpen && st && (!nowBodyModal || !st.modalOpen || st.modalSeq !== startModalSeq)) {
						st.staleModalCallbackDepth = (st.staleModalCallbackDepth || 0) + 1;
						if (typeof window !== 'undefined' && window.setTimeout) {
							window.setTimeout(function() {
								st.staleModalCallbackDepth = Math.max(0, (st.staleModalCallbackDepth || 1) - 1);
							}, 0);
						}
					}
					return res;
				});
			}
			const now = Date.now();
			if (isMutationLocked() && (now - st.startedAt > 120)) {
				if (now - (st.lastBusyToastAt || 0) > 1500 && typeof ui !== 'undefined' && ui.addNotification) {
					st.lastBusyToastAt = now;
					ui.addNotification(null, E('p', {}, ['⏳ Aguarde a operação atual concluir antes de enviar outra alteração.']), 'warning');
				}
				return Promise.reject(new Error('Operação em andamento. Aguarde concluir.'));
			}
			if (st.activeCount === 0) {
				st.startedAt = now;
				st.currentCmd = String((args && args[0]) || 'config');
				ensureArkTxBanner(profile);
				if (st.escapeTimer) window.clearTimeout(st.escapeTimer);
				st.escapeTimer = window.setTimeout(function() {
					const unlockBtn = typeof document !== 'undefined' && document.getElementById('ark-tx-unlock-btn');
					if (unlockBtn && isMutationLocked()) unlockBtn.style.display = 'inline-block';
				}, Math.max(6000, profile.estSec * 1500));
			}
			st.activeCount++;
			st.epoch++;
			if (st.watchdogTimer) window.clearTimeout(st.watchdogTimer);
			st.watchdogTimer = window.setTimeout(function() {
				forceReleaseMutationLock('watchdog_ttl');
			}, profile.ttlMs || 25000);

			const finalize = function() {
				st.activeCount = Math.max(0, st.activeCount - 1);
				st.epoch++;
				st.cooldownUntil = Math.max(st.cooldownUntil || 0, Date.now() + (profile.cooldownMs || 1500));
				if (st.activeCount === 0 && !st.reloadPending) {
					if (st.watchdogTimer) { window.clearTimeout(st.watchdogTimer); st.watchdogTimer = null; }
					if (st.escapeTimer) { window.clearTimeout(st.escapeTimer); st.escapeTimer = null; }
					const barEl = typeof document !== 'undefined' && document.getElementById('ark-tx-bar');
					if (barEl && barEl.style) {
						barEl.style.transition = 'width 180ms ease';
						barEl.style.width = '100%';
					}
					window.setTimeout(function() {
						if (!isMutationLocked() && !st.reloadPending) {
							forceReleaseMutationLock('completed');
						}
					}, 220);
				}
			};

			return origExec.apply(this, arguments).then(
				function(res) { finalize(); return res; },
				function(err) { finalize(); throw err; }
			);
		};
	}

	if (typeof document !== 'undefined' && typeof document.addEventListener === 'function' && !window._arkDomGuardInstalled) {
		window._arkDomGuardInstalled = true;
		const guardHandler = function(ev) {
			if (!isMutationLocked()) return;
			const st = window._arkTxState;
			if (!st || (Date.now() - st.startedAt <= 120)) return;
			const t = ev && ev.target;
			if (!t || typeof t.closest !== 'function') return;
			if (t.closest('#ark-tx-banner, .ex-toast-close, .ex-accordion-toggle-btn, .cbi-button-neutral, .ex-doctor-tab-btn, #ark-emulator-bar, .ex-v2-sidebar, .ex-v2-nav-btn, .ex-v2-quick-pill, .ex-v2-modules-wrap, .modal, #modal_overlay, [role="dialog"], .cbi-modal, .ark-modal-backdrop')) return;
			const interactive = t.closest('button, input[type="checkbox"], input[type="radio"], .cbi-button, .ex-mini-button, .ex-switch');
			if (interactive) {
				if (ev.type === 'change' && (t.type === 'checkbox' || t.type === 'radio')) {
					t.checked = !t.checked;
				}
				if (ev.preventDefault) ev.preventDefault();
				if (ev.stopPropagation) ev.stopPropagation();
				const now = Date.now();
				if (now - (st.lastBusyToastAt || 0) > 1500 && typeof ui !== 'undefined' && ui.addNotification) {
					st.lastBusyToastAt = now;
					ui.addNotification(null, E('p', {}, ['⏳ Uma configuração está sendo aplicada no roteador. Aguarde concluir para evitar conflitos.']), 'warning');
				}
			}
		};
		document.addEventListener('click', guardHandler, true);
		document.addEventListener('change', guardHandler, true);
	}
}

function reloadSoon(message, delay, uncertain, structural) {
	ui.addNotification(null, E('p', {}, [ 'Sincronizando o painel com o roteador…' ]), 'info');
	const st = (typeof window !== 'undefined' && window._arkTxState) || null;
	const waitMs = delay || 800;
	if (st) {
		st.reloadPending = true;
		st.cooldownUntil = Date.now() + waitMs + 5000;
		ensureArkTxBanner({ estSec: Math.max(2, Math.ceil(waitMs / 1000) + 1), label: 'Sincronizando painel com o roteador…' });
	}
	window.setTimeout(function() {
		if (structural) {
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			forceReleaseMutationLock('structural_reload');
			window.location.reload();
			return;
		}
		// Se a instância ativa do painel suportar Hot State Refresh, sincroniza sem piscar a tela nem cair em ERR_CONNECTION_REFUSED
		if (typeof window !== 'undefined' && window._arkViewInstance && typeof window._arkViewInstance.triggerImmediateRefresh === 'function') {
			let attempts = 0;
			const tryHotSync = function() {
				attempts++;
				Promise.resolve(window._arkViewInstance.triggerImmediateRefresh(null, 'info', true, true))
					.then(function(synced) {
						if (synced !== true) throw new Error('Estado ainda não confirmado');
						forceReleaseMutationLock('hot_sync_ok');
						ui.addNotification(null, E('p', {}, [uncertain ? 'Painel sincronizado. Confira o estado antes de repetir a ação.' : (message || 'Painel atualizado com sucesso.')]), 'info');
					})
					.catch(function() {
						if (attempts < 5) {
							window.setTimeout(tryHotSync, 800);
						} else {
							forceReleaseMutationLock('hot_sync_fallback');
							ui.addNotification(null, E('p', {}, ['Não foi possível confirmar o estado no roteador. Verifique a conexão antes de repetir a ação.']), 'warning');
						}
					});
			};
			tryHotSync();
			return;
		}
		try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
		forceReleaseMutationLock('hard_reload');
		window.location.reload();
	}, waitMs);
}
function isExpectedApplyDisconnect(e) { return /xhr|timeout|timed out|network|failed to fetch|request/i.test(String((e && e.message) || e || '')); }
function reloadAfterExpectedDisconnect(e, message, delay) {
	if (!isExpectedApplyDisconnect(e)) return false;
	try { ui.hideModal(); } catch (err) {}
	reloadSoon(null, delay || 1500, true);
	return true;
}
function closeModal(ev) {
	if (ev && ev.preventDefault) ev.preventDefault();
	if (ev && ev.stopPropagation) ev.stopPropagation();
	if (typeof window !== 'undefined' && window._arkTxState) {
		window._arkTxState.modalOpen = false;
		window._arkTxState.modalSeq = (window._arkTxState.modalSeq || 0) + 1;
		window._arkTxState.staleModalCallbackDepth = 0;
	}
	try { ui.hideModal(); } catch (e) {}
	document.body.classList.remove('modal-open');
	document.body.classList.remove('modal-overlay-active');
	if (window.ArkTheme && typeof window.ArkTheme.restoreScroll === 'function') {
		window.ArkTheme.restoreScroll();
	}
}
function redirectToRouter(ip, message, delay) {
	const path = window.location.pathname || '/cgi-bin/luci/admin/equipe-dashboard';
	ui.addNotification(null, E('p', {}, [ message || ('Abrindo novo endereço: ' + ip) ]));
	window.setTimeout(function() { window.location.href = window.location.protocol + '//' + ip + path; }, delay || 1000);
}

function checkControlResult(res, fallbackErrorMsg) {
	if (!res) {
		throw new Error(fallbackErrorMsg || 'Falha na comunicação com o roteador.');
	}
	if (typeof res.code === 'number' && res.code !== 0) {
		const detail = (res.stderr && res.stderr.trim()) || (res.stdout && res.stdout.trim()) || ('Código de saída ' + res.code);
		throw new Error((fallbackErrorMsg ? fallbackErrorMsg + ': ' : '') + detail);
	}
	if (typeof res.stdout === 'string' && res.stdout.trim().charAt(0) === '{') {
		let parsed = null;
		try {
			parsed = JSON.parse(res.stdout.trim());
		} catch (e) {
			parsed = null;
		}
		if (parsed && (parsed.ok === false || parsed.status === 'error' || parsed.error)) {
			throw new Error(parsed.error || parsed.message || fallbackErrorMsg || 'Erro retornado pelo roteador.');
		}
	}
	return res;
}

installArkTransactionCoordinator();

if (typeof window !== 'undefined') {
	window.translateText = translateText;
	window.translateTree = translateTree;
	window.enableTranslation = enableTranslation;
	window.isMutationLocked = isMutationLocked;
	window.isPollingSuppressed = isPollingSuppressed;
	window.forceReleaseMutationLock = forceReleaseMutationLock;
	window.installArkTransactionCoordinator = installArkTransactionCoordinator;
	window.checkControlResult = checkControlResult;
}

