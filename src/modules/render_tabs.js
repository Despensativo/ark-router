'use strict';

// ARK Router — Cockpit V2 Drawer, Status Updater & NTP Modal helpers
const renderTabsMethods = {
	hydrateLazyCardsIn: function(container, arg2, arg3, arg4) {
		if (typeof window !== 'undefined' && typeof window.hydrateLazyCardsIn === 'function') {
			const inst = (arg2 && typeof arg2 === 'object') ? arg2 : this;
			const onlyChunk = (arg2 && typeof arg2 === 'object') ? (typeof arg3 === 'string' && arg3 ? arg3 : null) : (typeof arg2 === 'string' && arg2 ? arg2 : null);
			const onlyVisible = (arg2 && typeof arg2 === 'object') ? !!arg4 : (typeof arg2 === 'string' ? !!arg3 : !!arg3);
			return window.hydrateLazyCardsIn(container || this.dashboardRoot, inst, onlyChunk, onlyVisible);
		}
		return Promise.resolve(0);
	},
	renderV2LuciDrawer: function() {
		const self = this;
		const buildUrl = function(route) {
			if (typeof L !== 'undefined' && typeof L.url === 'function') {
				return L.url('admin/' + route);
			}
			return '/cgi-bin/luci/admin/' + route;
		};
		const categories = [
			{
				title: _t('📊 Status do Roteador'),
				items: [
					{ label: _t('Telemetria em Tempo Real (ARK Zero-Fork)'), route: 'status/ark-telemetry', meta: '/status/ark-telemetry' },
					{ label: _t('Visão Geral do Sistema (LuCI)'), route: 'status/overview', meta: '/status/overview' },
					{ label: _t('Firewall & Tabelas nftables (fw4)'), route: 'status/nftables', meta: '/status/nftables' },
					{ label: _t('Tabela de Roteamento Kernel'), route: 'status/routes', meta: '/status/routes' },
					{ label: _t('Registro do Sistema (Syslog)'), route: 'status/syslog', meta: '/status/syslog' },
					{ label: _t('Registro do Kernel (Dmesg)'), route: 'status/dmesg', meta: '/status/dmesg' },
					{ label: _t('Processos Ativos & Uso de CPU'), route: 'status/processes', meta: '/status/processes' },
					{ label: _t('Gráficos em Tempo Real'), route: 'status/realtime', meta: '/status/realtime' },
					{ label: _t('Análise de Canais Wi-Fi (Espectro)'), route: 'status/channel_analysis', meta: '/status/channel_analysis' }
				]
			},
			{
				title: _t('⚙️ Sistema & Administração'),
				items: [
					{ label: _t('Propriedades do Sistema, Fuso & Tema'), route: 'system/system', meta: '/system/system' },
					{ label: _t('Administração, Senha & Chaves SSH'), route: 'system/admin', meta: '/system/admin' },
					{ label: _t('Gerenciador de Pacotes (apk / opkg)'), route: 'system/opkg', meta: '/system/opkg' },
					{ label: _t('Serviços de Inicialização (Initscripts)'), route: 'system/startup', meta: '/system/startup' },
					{ label: _t('Tarefas Agendadas (Crontab)'), route: 'system/crontab', meta: '/system/crontab' },
					{ label: _t('Pontos de Montagem (USB / Overlay)'), route: 'system/mounts', meta: '/system/mounts' },
					{ label: _t('Configuração de LEDs'), route: 'system/leds', meta: '/system/leds' },
					{ label: _t('Backup & Gravar Firmware (Sysupgrade)'), route: 'system/flash', meta: '/system/flash' },
					{ label: _t('Reiniciar Sistema (Nativo)'), route: 'system/reboot', meta: '/system/reboot' }
				]
			},
			{
				title: _t('🌐 Rede & Firewall'),
				items: [
					{ label: _t('Interfaces de Rede (LAN, WAN, WAN2)'), route: 'network/network', meta: '/network/network' },
					{ label: _t('Rádios Wi-Fi & Pontos de Acesso'), route: 'network/wireless', meta: '/network/wireless' },
					{ label: _t('Switch / DSA VLANs (802.1Q)'), route: 'network/switch', meta: '/network/switch' },
					{ label: _t('Servidor DHCP e DNS (dnsmasq)'), route: 'network/dhcp', meta: '/network/dhcp' },
					{ label: _t('Firewall, Zonas & Port Forwards'), route: 'network/firewall', meta: '/network/firewall' },
					{ label: _t('Diagnósticos de Rede (Ping / Trace / DNS)'), route: 'network/diagnostics', meta: '/network/diagnostics' },
					{ label: _t('Multi-WAN Balanceamento (mwan3)'), route: 'network/mwan3', meta: '/network/mwan3', feature: 'mwan3' },
					{ label: _t('Controle de Bufferbloat (SQM CAKE)'), route: 'network/sqm', meta: '/network/sqm', feature: 'sqm' }
				]
			},
			{
				title: _t('🛡️ Serviços, Armazenamento & VPN'),
				items: [
					{ label: 'AdBlock DNS Sinkhole', route: 'services/adblock', meta: '/services/adblock', feature: 'adblock' },
					{ label: _t('Servidor de Arquivos USB (KSMBD)'), route: 'services/ksmbd', meta: '/services/ksmbd', feature: 'ksmbd' },
					{ label: 'Wake-on-LAN (Magic Packet L2)', route: 'services/wol', meta: '/services/wol', feature: 'wol' },
					{ label: 'UPnP / NAT-PMP IGD', route: 'services/upnp', meta: '/services/upnp', feature: 'upnp' },
					{ label: 'WireGuard VPN Status', route: 'vpn/wireguard', meta: '/vpn/wireguard', feature: 'wireguard' }
				]
			}
		];

		const listChildren = [];
		categories.forEach(function(cat) {
			listChildren.push(E('div', { class: 'ex-v2-drawer-cat' }, [cat.title]));
			cat.items.forEach(function(item) {
				const linkAttrs = {
					class: 'ex-v2-drawer-link',
					href: buildUrl(item.route),
					'data-search': (item.label + ' ' + item.meta + ' ' + item.route).toLowerCase()
				};
				if (item.feature) linkAttrs['data-ark-menu-feature'] = item.feature;
				listChildren.push(E('a', linkAttrs, [
					E('span', { class: 'ex-v2-drawer-link-label' }, [item.label]),
					E('code', { class: 'ex-v2-drawer-link-meta' }, [item.meta])
				]));
			});
		});

		const backdrop = E('div', {
			id: 'ex-v2-luci-drawer-backdrop',
			class: 'ex-v2-luci-drawer-backdrop',
			click: function() { self.toggleV2LuciDrawer(false); }
		});
		const drawer = E('aside', {
			id: 'ex-v2-luci-drawer',
			class: 'ex-v2-luci-drawer',
			'aria-label': _t('Gaveta de Navegação OpenWrt LuCI')
		}, [
			E('div', { class: 'ex-v2-drawer-head' }, [
				E('div', {}, [
					E('strong', { class: 'ex-v2-drawer-title' }, [_t('🧭 Navegação OpenWrt LuCI (Tema Ark Integrado)')]),
					E('span', { class: 'ex-v2-drawer-sub' }, [_t('Acesso direto às telas nativas do OpenWrt estilizadas com o Tema Ark (Modo Básico / Avançado)')])
				]),
				E('button', {
					type: 'button',
					class: 'ex-v2-drawer-close',
					click: function() { self.toggleV2LuciDrawer(false); }
				}, ['✕'])
			]),
			E('div', { class: 'ex-v2-drawer-cta-bar' }, [
				E('a', {
					class: 'ex-v2-drawer-main-cta',
					href: buildUrl('status/overview')
				}, [_t('💻 Abrir Interface Nativa do OpenWrt (Visão Geral com Tema Ark) ↗')])
			]),
			E('div', { class: 'ex-v2-drawer-search-wrap' }, [
				E('input', {
					type: 'text',
					id: 'ex-v2-drawer-search',
					class: 'ex-v2-drawer-search',
					placeholder: _t('🔍 Filtrar menus, rotas ou ajustes UCI (ex: firewall, dhcp, syslog, pacotes)...'),
					input: function(ev) { self.filterV2LuciDrawer(ev.target.value); }
				})
			]),
			E('div', { id: 'ex-v2-drawer-links', class: 'ex-v2-drawer-links' }, listChildren)
		]);
		return { backdrop: backdrop, drawer: drawer };
	},
	toggleV2LuciDrawer: function(forceState) {
		const drawer = document.getElementById('ex-v2-luci-drawer');
		const backdrop = document.getElementById('ex-v2-luci-drawer-backdrop');
		if (!drawer || !backdrop) return;
		const isOpen = drawer.classList.contains('is-open');
		const next = (typeof forceState === 'boolean') ? forceState : !isOpen;
		drawer.classList.toggle('is-open', next);
		backdrop.classList.toggle('is-open', next);
		if (next) {
			const inp = document.getElementById('ex-v2-drawer-search');
			if (inp) {
				inp.value = '';
				this.filterV2LuciDrawer('');
				setTimeout(function() { try { inp.focus(); } catch(e) {} }, 60);
			}
		}
	},
	filterV2LuciDrawer: function(query) {
		const term = String(query || '').toLowerCase().trim();
		const links = document.querySelectorAll('#ex-v2-drawer-links .ex-v2-drawer-link');
		const cats = document.querySelectorAll('#ex-v2-drawer-links .ex-v2-drawer-cat');
		links.forEach(function(el) {
			const hay = el.getAttribute('data-search') || el.textContent.toLowerCase();
			el.style.display = (!term || hay.indexOf(term) !== -1) ? 'flex' : 'none';
		});
		cats.forEach(function(el) {
			el.style.display = (!term) ? 'block' : 'none';
		});
	},
	updateV2CockpitStatus: function(data) {
		if (!data) return;
		const self = this;
		if (typeof this.applyFeatureVisibilityAndLifecycle === 'function') {
			this.applyFeatureVisibilityAndLifecycle(this.dashboardRoot);
		}
		// 1. Update Devices, WAN and SQM badges in sidebar
		const devCountEl = document.getElementById('ex-device-count');
		const navDevBadge = document.getElementById('ex-v2-nav-devices-badge');
		if (devCountEl && navDevBadge) {
			const m = String(devCountEl.textContent || '').match(/\d+/);
			navDevBadge.textContent = m ? m[0] : '0';
		}
		const isApCockpit = isSatelliteOrAp(data);
		const isHubCockpit = isHubMode(data);
		const navWanBadge = document.getElementById('ex-v2-nav-wan-badge');
		if (navWanBadge) {
			if (isHubCockpit) navWanBadge.textContent = 'HUB';
			else if (isApCockpit) navWanBadge.textContent = 'AP';
			else {
				const wCount = getActiveWanList(data).length;
				navWanBadge.textContent = wCount >= 2 ? (wCount === 2 ? 'DUAL' : (wCount + ' WAN')) : 'SINGLE';
			}
		}
		const navSqmBadge = document.getElementById('ex-v2-nav-sqm-badge');
		if (navSqmBadge) {
			if (isApCockpit) navSqmBadge.textContent = 'L2';
			else {
				const sqmActiveNav = (typeof this.isGamerSqmEnabled === 'function') ? this.isGamerSqmEnabled(data) : false;
				navSqmBadge.textContent = sqmActiveNav ? _t('ATIVO') : 'OFF';
			}
		}

		// 2. Update Quick Status Strip Pills
		const capsFailed = !!(this.capabilities && this.capabilities._failed);
		const adblockFeat = (this.feature && this.feature('adblock')) || {};
		const adEl = document.getElementById('ex-v2-pill-adblock');
		if (adEl) {
			adEl.textContent = capsFailed ? _t('Verificando…') : (!adblockFeat.installed ? _t('🛠️ Instalar') : (adblockFeat.active ? _t('Ativo (DNS)') : _t('Standby')));
			adEl.className = 'ex-v2-qp-val ' + (!capsFailed && adblockFeat.active ? 'is-online' : '');
		}

		const sqmFeat = (this.feature && this.feature('sqm')) || {};
		const qosPill = document.getElementById('ex-qos-status');
		const sqmEl = document.getElementById('ex-v2-pill-sqm');
		const activeEng = (typeof this.resolveSqmEngine === 'function')
			? this.resolveSqmEngine(data)
			: ((Object.keys(values((data && data.sqm) || {})).some(function(k) {
				const q = values((data && data.sqm) || {})[k];
				return !!(q && typeof q === 'object' && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos'));
			}) || !!(this.arkSqmAuditCache && this.arkSqmAuditCache.sqm_engine === 'hfsc_fq_codel')) ? 'hfsc_fq_codel' : 'cake');
		const navSqmLabel = document.querySelector('#ex-v2-nav-sqm_perf .ex-v2-nav-label');
		if (navSqmLabel) {
			const desiredSqmLabel = activeEng === 'ark_shaper' ? _t('ARK Shaper v2') : _t('SQM & Desempenho');
			if (navSqmLabel.textContent !== desiredSqmLabel) navSqmLabel.textContent = desiredSqmLabel;
		}
		if (sqmEl) {
			const isSqmOn = ((typeof this.isGamerSqmEnabled === 'function' && this.isGamerSqmEnabled(data)) || (qosPill && qosPill.classList.contains('online')) || (sqmFeat.installed && sqmFeat.active));
			const activeModelLabel = activeEng === 'ark_shaper'
				? _t('ARK Shaper v2 (Ativo)')
				: (activeEng === 'hfsc_fq_codel' ? _t('HFSC + FQ-CoDel (Ativo)') : _t('CAKE Layer Cake (Ativo)'));
			sqmEl.textContent = (capsFailed && !isSqmOn) ? _t('Verificando…') : ((!sqmFeat.installed && !isSqmOn) ? _t('🛠️ Instalar') : (isSqmOn ? activeModelLabel : _t('Standby')));
			sqmEl.className = 'ex-v2-qp-val ' + (isSqmOn ? 'is-online' : '');
		}

		const wgFeat = (this.feature && this.feature('wireguard')) || {};
		const wgEl = document.getElementById('ex-v2-pill-wg');
		if (wgEl) {
			wgEl.textContent = capsFailed ? _t('Verificando…') : (!wgFeat.installed ? _t('🛠️ Instalar') : (wgFeat.active ? _t('wg0 Ativo') : _t('Standby')));
			wgEl.className = 'ex-v2-qp-val ' + (!capsFailed && wgFeat.active ? 'is-online' : '');
		}

		const ksmbdFeat = (this.feature && this.feature('ksmbd')) || {};
		const ksmbdEl = document.getElementById('ex-v2-pill-ksmbd');
		if (ksmbdEl) {
			ksmbdEl.textContent = capsFailed ? _t('Verificando…') : (ksmbdFeat.active ? _t('SMB 3.1.1 Ativo') : (ksmbdFeat.installed ? _t('Pronto') : _t('🛠️ Instalar')));
			ksmbdEl.className = 'ex-v2-qp-val ' + (!capsFailed && ksmbdFeat.active ? 'is-online' : '');
		}

		const wolFeat = (this.feature && this.feature('wol')) || {};
		const wolEl = document.getElementById('ex-v2-pill-wol');
		if (wolEl) {
			wolEl.textContent = capsFailed ? _t('Verificando…') : (wolFeat.installed ? (wolFeat.active ? _t('Pronto') : _t('Pausado')) : _t('🛠️ Instalar'));
			wolEl.className = 'ex-v2-qp-val ' + (!capsFailed && wolFeat.installed && wolFeat.active ? 'is-online' : '');
		}

		const hw = (data && data.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const sil = hw.silicon || {};
		const fwDefs = Object.values(values(data && data.firewallConfig)).find(function(s) { return s && s['.type'] === 'defaults'; }) || {};
		const isSwOffloadOn = String(fwDefs.flow_offloading || '') === '1';
		const isHwOffloadOn = isSwOffloadOn && String(fwDefs.flow_offloading_hw || '') === '1';
		const off = hw.offload || {}, isPpeBound = !!(off.ppe_bound_flows > 0 || (off.ppe_present && isHwOffloadOn));
		const isSfoPostActive = !!(off.sfo_post_ifb_active || off.ark_hybrid_ft_active), isBridgerActive = !!(isSatelliteOrAp(data) && (off.bridger_active || ((this.feature && this.feature('bridger')) || {}).active));
		const isSqmActiveNow = !!(sqmFeat.installed && ((qosPill && qosPill.classList.contains('online')) || sqmFeat.active));
		const accelEl = document.getElementById('ex-v2-pill-accel');
		if (accelEl) {
			if (isPpeBound || (isHwOffloadOn && sil.hw_offload_capable)) { accelEl.textContent = _t('PPE Hardware Ativo'); accelEl.className = 'ex-v2-qp-val is-online'; }
			else if (isSfoPostActive) { accelEl.textContent = _t('SFO pós-IFB Ativo'); accelEl.className = 'ex-v2-qp-val is-online'; }
			else if (isBridgerActive) { accelEl.textContent = _t('Bridger L2 Ativo'); accelEl.className = 'ex-v2-qp-val is-online'; }
			else if (isSwOffloadOn) { accelEl.textContent = _t('Flowtable Ativo'); accelEl.className = 'ex-v2-qp-val is-online'; }
			else if (isSqmActiveNow) { accelEl.textContent = _t('Pausado (SQM)'); accelEl.className = 'ex-v2-qp-val'; }
			else { accelEl.textContent = _t('Desativado'); accelEl.className = 'ex-v2-qp-val'; }
		}

		// 3. Update Ark Doctor Banner in Cockpit
		const docPillText = document.getElementById('ex-doctor-pill-text');
		const docTitle = document.getElementById('ex-v2-doc-title');
		if (docPillText && docTitle && docPillText.textContent) {
			const raw = docPillText.textContent.trim();
			docTitle.textContent = raw.indexOf('Ark Doctor') === 0 ? _t('%s • Subsistemas Auditados').replace('%s', raw) : ('Ark Doctor: ' + raw);
		}

		// 4. Update Physical Switch Ports Grid
		const portsGrid = document.getElementById('ex-v2-switch-ports-grid');
		if (portsGrid) {
			const topo = getPortTopology(data);
			const netValues = values(data.networkConfig);
			const isWanToLan = !!(netValues.autowan && String(netValues.autowan.wan_to_lan) === '1');
			const isWanPromoted = !!(netValues.autowan && String(netValues.autowan.wan_promoted) === '1');
			const isAllLan = isWan1DisabledAllLan(data);
			const isApNode = isSatelliteOrAp(data);
			const nativeWanPort = getNativeWanPort(data);
			const portDefs = [];
			const seenPorts = {};

			const getPortMaxSpeed = function(dev, hw) {
				if (hw && hw.max_speed) return hw.max_speed;
				return getPortMeta(data, dev).max_speed || '1G';
			};

			if (isApNode) {
				let lanStatusObj = {};
				try { lanStatusObj = JSON.parse((data.lanStatus && data.lanStatus.stdout) || '{}'); } catch(e) {}
				const uplinkDev = lanStatusObj.uplink_dev || data.apUplink || 'eth0';
				const dev = (data.wanDevicesMap && (data.wanDevicesMap[uplinkDev] || data.wanDevicesMap.eth0 || data.wanDevicesMap.lan)) || {};
				const hw = getPortMeta(data, uplinkDev);
				const isUp = !!(dev.carrier || hw.carrier || (Number(dev.speed) > 0) || (Number(hw.speed_mbps) > 0));
				const maxSpd = getPortMaxSpeed(uplinkDev, hw);
				seenPorts[uplinkDev] = 1;
				portDefs.push({
					key: uplinkDev,
					targetId: 'ex-ap-uplink-card',
					label: portLabel(uplinkDev, data),
					role: 'UPLINK',
					isWan: true,
					isUp: isUp,
					speed: (hw.speed_mbps > 0 ? hw.speed_mbps : dev.speed),
					maxSpeed: maxSpd,
					maxMbps: hw.max_speed_mbps,
					degraded: hw.link_degraded,
					duplex: hw.duplex || dev.duplex || 'full'
				});
			} else {
				const activeWans = getActiveWanList(data);
				activeWans.forEach(function(w) {
					if (w.disabledAllLan) return;
					const cfg = netValues[w.iface] || {};
					if (w.iface === 'wan' && isWanToLan && !isWanPromoted) return;
					const i = iface(data.interfaces, w.iface);
					const d = (data.wanDevicesMap && data.wanDevicesMap[w.iface]) || (w.iface === 'wan' ? data.wanDevice : (w.iface === 'wan2' ? data.wan2Device : {})) || {};
					let phy = (data.wanPhysicalDevicesMap && data.wanPhysicalDevicesMap[w.iface]) || (w.iface === 'wan' ? data.wanPhysicalDevice : (w.iface === 'wan2' ? data.wan2PhysicalDevice : d)) || d || {};
					const rawDev = String(w.device || cfg.device || i.device || w.iface || '').replace(/@.+/, '').replace(/\.[0-9]+$/, '');
					const hw = getPortMeta(data, rawDev || w.device);
					const isPhysWanDev = (rawDev === nativeWanPort || rawDev === 'wan' || rawDev === 'wan1' || rawDev === 'eth1' || rawDev === 'lan5' || rawDev === 'port5' || rawDev === 'eth0.2');
					if (hw && (hw.carrier !== undefined || hw.speed_mbps > 0)) {
						phy = Object.assign({}, phy, {
							carrier: (hw.carrier !== undefined ? !!hw.carrier : !!phy.carrier),
							speed: (hw.speed_mbps > 0) ? hw.speed_mbps : phy.speed,
							duplex: (hw.duplex && hw.duplex !== 'unknown') ? hw.duplex : phy.duplex,
							max_speed: hw.max_speed || phy.max_speed
						});
					}
					if (rawDev) seenPorts[rawDev] = 1;
					const maxSpd = getPortMaxSpeed(rawDev, hw);
					const physLbl = isPhysWanDev ? maxSpd : (portLabel(rawDev, data) + ' • ' + maxSpd);
					const roleLbl = String(w.label || 'WAN').replace(/^WAN(\d+)$/i, 'WAN $1');
					const isUp = !!(phy.carrier || (i && i.up && Number(phy.speed) > 0));
					portDefs.push({
						key: rawDev || w.iface,
						targetId: 'ex-' + w.domId + '-card',
						label: w.label + ' (' + physLbl + ')',
						role: roleLbl,
						isWan: true,
						isUp: isUp,
						speed: phy.speed,
						maxSpeed: maxSpd,
						maxMbps: hw.max_speed_mbps,
						degraded: !!(isUp && Number(phy.speed) > 0 && hw.max_speed_mbps > 0 && Number(phy.speed) < hw.max_speed_mbps),
						duplex: phy.duplex
					});
				});
			}

			const rawLanPorts = (data.lanPorts && data.lanPorts.length) ? data.lanPorts : lanPortsFromNetwork(data.networkConfig, data.hardwareInfo);
			const lanPorts = isApNode ? rawLanPorts.filter(function(port) { return !seenPorts[port] && port !== 'eth0'; }) : rawLanPorts;
			lanPorts.forEach(function(port) {
				if (seenPorts[port]) return;
				seenPorts[port] = 1;
				const rawIdx = rawLanPorts.indexOf(port);
				let dev = (rawIdx >= 0 && data.lanDevices && data.lanDevices[rawIdx]) ? data.lanDevices[rawIdx] : {};
				const hw = getPortMeta(data, port);
				const isWanPort = (port === nativeWanPort || port === 'lan5' || port === 'port5' || port === 'eth1' || port === 'wan' || port === 'eth0.2');
				if (hw && (hw.carrier !== undefined || hw.speed_mbps > 0)) {
					dev = Object.assign({}, dev, {
						carrier: !!hw.carrier,
						speed: hw.speed_mbps || dev.speed,
						duplex: hw.duplex || dev.duplex,
						max_speed: hw.max_speed || dev.max_speed
					});
				}
				const maxSpd = getPortMaxSpeed(port, hw);
				const baseLbl = portLabel(port, data);
				const isUp = !!dev.carrier;
				const actNumMatch = String(dev.speed || '').match(/^[0-9]+/);
				const actMbps = actNumMatch ? Number(actNumMatch[0]) : 0;
				portDefs.push({
					key: port,
					targetId: 'ex-lan-' + portDomId(port) + '-card',
					label: baseLbl,
					role: isWanPort ? 'WAN → LAN' : 'LAN',
					isWan: false,
					isUp: isUp,
					speed: dev.speed,
					maxSpeed: maxSpd,
					maxMbps: hw.max_speed_mbps,
					degraded: !!(isUp && actMbps > 0 && hw.max_speed_mbps > 0 && actMbps < hw.max_speed_mbps),
					duplex: dev.duplex
				});
			});

			let upCount = 0;
			const boxes = portDefs.map(function(pd) {
				const isUp = !!pd.isUp;
				if (isUp) upCount++;
				const rawSpd = String(pd.speed || '').match(/^[0-9]+/);
				const actMbps = rawSpd ? Number(rawSpd[0]) : 0;
				const speedStr = (actMbps > 0) ? (formatPortSpeedMbps(actMbps) || (actMbps + ' Mbps')) : _t('Conectada');
				const rawDup = String(pd.duplex || '').trim();
				const duplexStr = (rawDup && rawDup !== 'unknown') ? rawDup : 'Full Duplex';
				const maxSpd = pd.maxSpeed || '1G';
				const badgeCls = portSpeedBadgeClass(maxSpd);
				const targetSection = pd.targetId || (pd.isWan ? 'ex-wans-grid-section' : 'ex-lan-ports-section');
				return E('div', {
					class: 'ex-v2-port-box ' + (isUp ? 'port-up' : 'port-down'),
					click: L.bind(function() { self.switchV2Panel('wan', targetSection); }, self),
					title: _t('Clique para gerenciar portas e velocidade')
				}, [
					E('div', { style: 'display:flex; align-items:center; justify-content:center; gap:4px; flex-wrap:wrap;' }, [
						E('span', { class: 'ex-v2-port-role ' + (pd.isWan ? 'is-wan' : 'is-lan') }, [pd.role]),
						E('span', { class: 'ex-port-badge ' + badgeCls }, [maxSpd])
					]),
					E('div', { class: 'ex-v2-port-jack' }, [
						E('div', { class: 'ex-v2-port-leds' }, [
							E('span', { class: 'ex-v2-led ' + (isUp ? 'led-green' : 'led-off') }),
							E('span', { class: 'ex-v2-led ' + (isUp ? 'led-amber' : 'led-off') })
						]),
						E('span', { class: 'ex-v2-port-pins' }, ['||||'])
					]),
					E('strong', { class: 'ex-v2-port-name' }, [pd.label]),
					E('small', {
						class: 'ex-v2-port-speed' + (pd.degraded ? ' is-degraded' : ''),
						title: pd.degraded ? _t('Link ativo abaixo da capacidade máxima da porta — verifique cabo ou dispositivo conectado') : ''
					}, [isUp ? (speedStr + (pd.degraded ? ' ⚠️' : '') + ' • ' + duplexStr) : _t('Sem Cabo')]),
					E('small', { class: 'ex-v2-port-cap' }, [_t('Máx %s').replace('%s', maxSpd)])
				]);
			});
			portsGrid.replaceChildren.apply(portsGrid, boxes);
			const sumPill = document.getElementById('ex-v2-ports-summary-pill');
			if (sumPill) {
				sumPill.textContent = (isAllLan ? _t('%s / %s PORTAS ATIVAS • TUDO LAN') : _t('%s / %s PORTAS ATIVAS')).replace('%s', upCount).replace('%s', portDefs.length);
			}
		}

		// 5. Update Compact Cockpit Status Overview Cards (Read-Only Summary)
		const setTxt = function(id, val) {
			const el = document.getElementById(id);
			if (el && val) el.textContent = val;
		};
		const wan1IpEl = document.getElementById('ex-wan1-ip') || document.getElementById('ex-wan-ip');
		const wan1PingEl = document.getElementById('ex-wan1-latency') || document.getElementById('ex-wan-latency') || document.getElementById('ex-wan-ping');
		const wan1PillEl = document.getElementById('ex-wan1-status') || document.getElementById('ex-wan-status');
		const w1Status = (wan1PillEl && wan1PillEl.textContent) ? wan1PillEl.textContent.trim() : _t('ONLINE');
		const w1Ip = (wan1IpEl && wan1IpEl.textContent) ? wan1IpEl.textContent.trim() : '';
		const w1Ping = (wan1PingEl && wan1PingEl.textContent) ? wan1PingEl.textContent.trim().replace(/\s+/g, '\u00A0') : '';
		setTxt('ex-v2-stat-wan1', w1Status + (w1Ip && w1Ip !== '—' ? (' • ' + w1Ip) : '') + (w1Ping && w1Ping !== '—' ? (' (' + w1Ping + ')') : ''));

		const wan2IpEl = document.getElementById('ex-wan2-ip');
		const wan2PingEl = document.getElementById('ex-wan2-latency');
		const wan2PillEl = document.getElementById('ex-wan2-status');
		const w2Status = (wan2PillEl && wan2PillEl.textContent) ? wan2PillEl.textContent.trim() : _t('STANDBY');
		const w2Ip = (wan2IpEl && wan2IpEl.textContent) ? wan2IpEl.textContent.trim() : '';
		const w2Ping = (wan2PingEl && wan2PingEl.textContent) ? wan2PingEl.textContent.trim().replace(/\s+/g, '\u00A0') : '';
		setTxt('ex-v2-stat-wan2', w2Status + (w2Ip && w2Ip !== '—' ? (' • ' + w2Ip) : '') + (w2Ping && w2Ping !== '—' ? (' (' + w2Ping + ')') : ''));

		const mwanModeSpan = document.getElementById('ex-mwan-mode');
		const mwanTitleEl = document.querySelector('#ex-mwan-section h3');
		if (mwanModeSpan && mwanModeSpan.textContent) {
			setTxt('ex-v2-stat-mwan', mwanModeSpan.textContent.trim());
		} else if (mwanTitleEl && mwanTitleEl.textContent) {
			setTxt('ex-v2-stat-mwan', mwanTitleEl.textContent.replace(/^(?:Modo atual|Current mode|Modo actual):\s*/i, '').trim());
		}

		const wanStatPill = document.getElementById('ex-v2-stat-wan-pill');
		if (wanStatPill) {
			const globalPill = document.getElementById('ex-global-status');
			const w1Online = !!(wan1PillEl && wan1PillEl.classList.contains('online'));
			const w2Online = !!(wan2PillEl && wan2PillEl.classList.contains('online'));
			const globOnline = !!(globalPill && globalPill.classList.contains('online'));
			const anyStandby = !!((wan1PillEl && wan1PillEl.classList.contains('standby')) || (globalPill && globalPill.classList.contains('standby')));
			if (w1Online || w2Online || globOnline) {
				wanStatPill.className = 'ex-pill online';
				wanStatPill.textContent = (w1Online && w2Online) ? _t('DUAL WAN') : _t('ONLINE');
			} else if (anyStandby) {
				wanStatPill.className = 'ex-pill standby';
				wanStatPill.textContent = _t('STANDBY');
			} else {
				wanStatPill.className = 'ex-pill offline';
				wanStatPill.textContent = _t('OFFLINE');
			}
		}

		const mainSsidEl = document.getElementById('ex-main-ssid');
		const guestSsidEl = document.getElementById('ex-guest-ssid');
		const wifiCfgVals = values(data && data.wireless);
		const wifiRadioCount = Object.keys(wifiCfgVals).filter(function(k) {
			return wifiCfgVals[k] && wifiCfgVals[k]['.type'] === 'wifi-device';
		}).length;
		const mainWifiPill = document.getElementById('ex-main-wifi-status');
		const wifiStatPill = document.getElementById('ex-v2-stat-wifi-pill');
		if (wifiRadioCount === 0 && !mainWifiPill) {
			if (wifiStatPill) {
				wifiStatPill.className = 'ex-pill standby';
				wifiStatPill.textContent = _t('SEM RÁDIO');
			}
			setTxt('ex-v2-stat-ssid', _t('Sem rádio Wi-Fi'));
			setTxt('ex-v2-stat-guest', _t('Indisponível'));
			setTxt('ex-v2-stat-wifi-clients', _t('%s clientes sem fio').replace('%s', 0));
		} else {
			if (wifiStatPill) {
				if (mainWifiPill && mainWifiPill.classList.contains('offline')) {
					wifiStatPill.className = 'ex-pill offline';
					wifiStatPill.textContent = (mainWifiPill.textContent || '').trim() || _t('DESLIGADO');
				} else if (mainWifiPill && mainWifiPill.classList.contains('standby')) {
					wifiStatPill.className = 'ex-pill standby';
					wifiStatPill.textContent = (mainWifiPill.textContent || '').trim() || _t('STANDBY');
				} else if (mainWifiPill && mainWifiPill.classList.contains('online')) {
					wifiStatPill.className = 'ex-pill online';
					wifiStatPill.textContent = _t('ATIVO');
				} else {
					wifiStatPill.className = 'ex-pill standby';
					wifiStatPill.textContent = _t('VERIFICANDO');
				}
			}
			if (mainSsidEl && mainSsidEl.textContent) setTxt('ex-v2-stat-ssid', mainSsidEl.textContent.trim());
			if (guestSsidEl && guestSsidEl.textContent) setTxt('ex-v2-stat-guest', guestSsidEl.textContent.trim());
			let wifiClientsCount = 0;
			if (typeof this._lastWifiClientsCount === 'number') {
				wifiClientsCount = this._lastWifiClientsCount;
			} else {
				const ds = (data && data.deviceStations) || {};
				const mAssoc = Object.keys(assocMap((data && data.mainAssoc) || [])).length;
				const gAssoc = Object.keys(assocMap((data && data.guestAssoc) || [])).length;
				const mWifi = (ds.main_wifi_count != null && ds.main_wifi_count > mAssoc) ? ds.main_wifi_count : mAssoc;
				const gWifi = (ds.guest_wifi_count != null && ds.guest_wifi_count > gAssoc) ? ds.guest_wifi_count : gAssoc;
				wifiClientsCount = mWifi + gWifi;
			}
			setTxt('ex-v2-stat-wifi-clients', _t('%s clientes sem fio').replace('%s', wifiClientsCount));
		}

		const lanIpEl = document.getElementById('ex-lan-ip');
		const lanIpDom = (lanIpEl && lanIpEl.textContent) ? lanIpEl.textContent.trim() : '';
		const lanIp = (lanIpDom && lanIpDom !== '—')
			? lanIpDom
			: ((data.networkConfig && data.networkConfig.values && data.networkConfig.values.lan && data.networkConfig.values.lan.ipaddr) || (data.lan && data.lan.ipaddr) || '192.168.1.1');
		const dhcpCfgCockpit = values(data && data.dhcpConfig);
		let lanStatCockpit = {};
		try { lanStatCockpit = JSON.parse((data && data.lanStatus && data.lanStatus.stdout) || '{}'); } catch(e) {}
		const dhcpOffCockpit = isApCockpit || isHubCockpit || !!(dhcpCfgCockpit && dhcpCfgCockpit.lan && String(dhcpCfgCockpit.lan.ignore) === '1') || lanStatCockpit.dhcp_enabled === false || lanStatCockpit.dhcp_disabled === true;
		const lanStatPill = document.getElementById('ex-v2-stat-lan-pill');
		if (lanStatPill) {
			if (isHubCockpit) {
				lanStatPill.className = 'ex-pill standby';
				lanStatPill.textContent = _t('MODO HUB L2');
			} else if (isApCockpit) {
				lanStatPill.className = 'ex-pill standby';
				lanStatPill.textContent = _t('PONTE L2');
			} else if (dhcpOffCockpit) {
				lanStatPill.className = 'ex-pill standby';
				lanStatPill.textContent = _t('DHCP DESATIVADO');
			} else {
				lanStatPill.className = 'ex-pill online';
				lanStatPill.textContent = _t('DHCP ATIVO');
			}
		}
		setTxt('ex-v2-stat-lan-ip', (dhcpOffCockpit ? _t('%s (DHCP Desativado)') : _t('%s (DHCP Ativo)')).replace('%s', lanIp));
		if (devCountEl && devCountEl.textContent) {
			const dm = String(devCountEl.textContent).match(/\d+/);
			setTxt('ex-v2-stat-dev-count', _t('%s dispositivos na rede').replace('%s', dm ? dm[0] : '0'));
		}
		if (isApCockpit) {
			setTxt('ex-v2-stat-sqm', _t('MESTRE GERENCIA'));
		} else if (sqmEl && sqmEl.textContent) {
			setTxt('ex-v2-stat-sqm', sqmEl.textContent.trim());
		}
	},
	showNtpModal: function() {
		const self = this;
		ui.showModal(_t('⏰ Sincronização Inteligente de Horário & NTP'), [
			E('p', { class: 'ex-muted' }, [_t('Consultando status de relógio e servidores NTP do roteador…')])
		]);

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}

			const browserTz = (Intl && Intl.DateTimeFormat) ? Intl.DateTimeFormat().resolvedOptions().timeZone : 'America/Sao_Paulo';
			const browserOffsetMin = new Date().getTimezoneOffset();
			const curLang = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage) || (self.capabilities && self.capabilities.language) || 'pt-br';
			const browserDateStr = new Date().toLocaleString(curLang === 'en' ? 'en-US' : (curLang === 'es' ? 'es-ES' : 'pt-BR'));

			const statusBox = E('div', {
				class: 'ex-priority-desc-box',
				style: 'margin-bottom: 16px; border: 1px solid rgba(255,255,255,.1); padding: 14px; border-radius: 10px; background: rgba(15,23,42,.6);'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px; margin-bottom: 12px;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
						E('strong', { style: 'font-size: 0.95rem; color: #f8fafc;' }, [_t('Relógio do Roteador:')]),
						E('span', {
							class: 'ex-device-badge',
							style: 'font-weight: 700; font-size: 0.85rem; padding: 3px 10px; border-radius: 8px; color: #10b981; background: rgba(16,185,129,.15); border: 1px solid rgba(16,185,129,.35);'
						}, [ st.date_formatted || _t('Desconhecido') ])
					]),
					E('span', {
						class: 'ex-pill ' + (st.server_active ? 'online' : 'standby'),
						style: 'font-size: 0.75rem;'
					}, [ st.server_active ? _t('Servidor NTP Local Ativo (Porta 123)') : _t('Modo Cliente Apenas') ])
				]),
				E('div', { class: 'ex-grid ex-grid-2', style: 'gap: 8px; font-size: 0.8rem;' }, [
					E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('Fuso Configurado:') + ' ']),
						E('strong', { style: 'color: #38bdf8;' }, [ (st.zonename || 'America/Sao_Paulo') + ' (' + (st.timezone || '<-03>3') + ')' ])
					]),
					E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('Fuso do seu Aparelho:') + ' ']),
						E('strong', { style: 'color: #a78bfa;' }, [ browserTz + ' (' + browserDateStr + ')' ])
					]),
					((isSatelliteOrAp(self.currentData || self.capabilities) || (typeof isHubMode === 'function' && isHubMode(self.currentData || self.capabilities))) ? '' : E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('Interceptação UDP 123:') + ' ']),
						E('strong', { style: 'color: ' + (st.intercept_active ? '#10b981' : '#f59e0b') }, [ st.intercept_active ? _t('Ativa (1ms de resposta p/ IoT)') : _t('Desativada') ])
					])),
					E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('Fake RTC Clock Preserver:') + ' ']),
						E('strong', { style: 'color: ' + (st.clock_preserver_active ? '#10b981' : '#94a3b8') }, [ st.clock_preserver_active ? _t('Ativo (timestamp salvo)') : _t('Aguardando primeiro boot') ])
					])
				])
			]);

			const interceptCheckbox = E('input', {
				type: 'checkbox',
				checked: st.intercept_active ? '' : null,
				change: function(ev) {
					const el = ev.currentTarget;
					const desired = el.checked ? '1' : '0';
					el.disabled = true;
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-intercept-toggle', desired]).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao alterar interceptação NTP'));
						ui.addNotification(null, E('p', {}, [desired === '1' ? _t('Interceptação NTP UDP 123 ativada.') : _t('Interceptação NTP desativada.')]));
						self.showNtpModal();
					}).catch(function(e) {
						el.disabled = false;
						el.checked = (desired !== '1');
						ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
					});
				}
			});
			interceptCheckbox.checked = !!st.intercept_active;

			const interceptCard = E('section', {
				class: 'ex-cleanup-entry',
				style: 'margin-bottom: 12px; padding: 14px; border-radius: 10px; border: 1px solid rgba(255,255,255,.08); background: rgba(255,255,255,.02); align-items: center;'
			}, [
				E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin-bottom: 4px;' }, [
						E('strong', { style: 'font-size: 0.92rem; color: #f8fafc;' }, [_t('🛡️ Interceptação Anycast LAN (UDP 123)')]),
						E('span', { class: 'ex-pill ' + (st.intercept_active ? 'online' : 'standby'), style: 'font-size: 0.7rem;' }, [ st.intercept_active ? _t('REDIRECIONAMENTO ATIVO') : _t('DESLIGADO') ])
					]),
					E('p', { class: 'ex-muted', style: 'font-size: 0.8rem; line-height: 1.4; margin: 4px 0 0;' }, [
						_t('Intercepta silenciosamente qualquer consulta NTP de câmeras IP, TVs e tomadas IoT na rede local e responde em menos de 1ms pelo próprio roteador. Aparelhos nunca mais perdem a hora mesmo com servidores externos bloqueados.')
					])
				]),
				E('div', { style: 'flex: 0 0 auto; margin-left: 14px;' }, [
					E('label', { class: 'ex-switch' }, [
						interceptCheckbox,
						E('span', { class: 'ex-switch-slider' })
					])
				])
			]);

			const serversList = (st.servers && st.servers.length) ? st.servers : ['a.st1.ntp.br', 'b.st1.ntp.br', 'time.cloudflare.com', 'time.google.com'];
			const serversCard = E('div', {
				class: 'ex-cleanup-entry',
				style: 'margin-bottom: 16px; padding: 14px; border-radius: 10px; border: 1px solid rgba(255,255,255,.08); background: rgba(255,255,255,.02);'
			}, [
				E('div', { style: 'flex: 1 1 auto;' }, [
					E('strong', { style: 'font-size: 0.92rem; color: #f8fafc; display: block; margin-bottom: 4px;' }, [_t('🌐 Servidores Upstream em Uso (Pool Resiliente)')]),
					E('div', { style: 'display: flex; gap: 6px; flex-wrap: wrap; margin-top: 6px;' }, serversList.map(function(srv) {
						return E('code', { style: 'font-size: 0.78rem; padding: 3px 8px; border-radius: 6px; background: rgba(255,255,255,.06); color: #38bdf8;' }, [ srv ]);
					}))
				])
			]);

			const syncBrowserBtn = E('button', {
				class: 'btn cbi-button cbi-button-positive',
				style: 'min-height: 40px; font-weight: 700;',
				click: function(ev) {
					const b = ev.currentTarget;
					b.disabled = true;
					b.textContent = _t('Sincronizando…');
					const nowEpoch = Math.floor(Date.now() / 1000);
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-sync-browser', String(nowEpoch), browserTz, String(browserOffsetMin)]).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao sincronizar relógio'));
						ui.addNotification(null, E('p', {}, [_t('Relógio do roteador e fuso horário (%s) sincronizados com sucesso.').replace('%s', browserTz)]));
						self.showNtpModal();
					}).catch(function(err) {
						b.disabled = false;
						b.textContent = _t('⏱️ Sincronizar com Navegador Agora');
						ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
					});
				}
			}, [_t('⏱️ Sincronizar Fuso & Relógio com este Navegador')]);

			const resetPoolBtn = E('button', {
				class: 'btn cbi-button cbi-button-neutral',
				style: 'min-height: 40px;',
				click: function(ev) {
					const b = ev.currentTarget;
					b.disabled = true;
					b.textContent = _t('Aplicando…');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-configure-smart']).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao reconfigurar pool'));
						ui.addNotification(null, E('p', {}, [_t('Pool resiliente (NTP.br + Cloudflare + Google) e Interceptação aplicados.')]));
						self.showNtpModal();
					}).catch(function(err) {
						b.disabled = false;
						b.textContent = _t('⚡ Aplicar Pool Resiliente Padrão');
						ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
					});
				}
			}, [_t('⚡ Aplicar Pool Resiliente Padrão')]);

			const isBridgeNtp = isSatelliteOrAp(self.currentData || self.capabilities) || (typeof isHubMode === 'function' && isHubMode(self.currentData || self.capabilities));
			ui.showModal(_t('⏰ Sincronização Inteligente de Horário & NTP'), [
				statusBox,
				isBridgeNtp ? '' : interceptCard,
				serversCard,
				E('div', { class: 'right', style: 'display: flex; gap: 8px; justify-content: flex-end; flex-wrap: wrap;' }, [
					resetPoolBtn,
					syncBrowserBtn,
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])
				])
			]);
		}).catch(function(e) {
			ui.showModal(_t('⏰ Sincronização de Horário'), [
				E('p', { class: 'alert-message warning' }, [ _t(e.message) ]),
				E('div', { class: 'right' }, [ E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')]) ])
			]);
		});
	}
};
