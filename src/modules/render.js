// /src/modules/render.js - ARK Router LuCI View Module
const renderMethods = {
	render: function(loaded) {
		const self = this;
		if (typeof window !== 'undefined') window._arkViewInstance = this;
		this.board=loaded[0]||{}; this.countries=(loaded[1]&&loaded[1].results)||[]; this.capabilities=loaded[2]||{features:{}}; dashboardLanguage=this.capabilities.language||'pt-br';if(typeof window!=='undefined'){window.dashboardLanguage=dashboardLanguage;}this.applyAppearance();this.applyBrand(this.capabilities.title);if(typeof loadDashboardLanguage==='function'){loadDashboardLanguage(dashboardLanguage).then(enableTranslation);}else{enableTranslation();} const data=loaded[3]; if(typeof initCardStatesFromUci==='function'&&data&&data.equipeDashboardConfig){initCardStatesFromUci(data.equipeDashboardConfig);} const w=wifiConfig(data.wireless, data.equipeDashboardConfig), release=((this.board.release||{}).description||'').split(' ').slice(0,2).join(' '), panelTitle=this.capabilities.title||'ARK Router';
		try {
			if (typeof window !== 'undefined' && window.history && window.history.replaceState && window.location.search) {
				var sp = new URLSearchParams(window.location.search);
				if (sp.has('_v') || sp.has('_ts')) {
					sp.delete('_v');
					sp.delete('_ts');
					var qs = sp.toString();
					window.history.replaceState(null, document.title, window.location.pathname + (qs ? '?' + qs : '') + window.location.hash);
				}
			}
		} catch(e) {}
		const serverVersion = (this.capabilities && this.capabilities.update && this.capabilities.update.current) || '';
		if (serverVersion && typeof ARK_BUILD_VERSION !== 'undefined' && serverVersion !== '—' && serverVersion !== ARK_BUILD_VERSION) {
			const reloadKey = 'ark_version_reload_' + serverVersion;
			const reloadCount = parseInt((typeof sessionStorage !== 'undefined' && sessionStorage.getItem(reloadKey)) || '0', 10);
			if (reloadCount >= 1) {
				console.warn('[ARK Router] Cache persistente do navegador detectado (JS ' + ARK_BUILD_VERSION + ' vs Sistema ' + serverVersion + '). Loop evitado.');
				if (typeof ui !== 'undefined' && ui.addNotification) {
					ui.addNotification(null, E('div', { class: 'alert-message warning' }, [
						E('strong', {}, [_t('Atualização detectada (%s)!').replace('%s', 'v' + serverVersion)]),
						E('p', { style: 'margin: 4px 0 0;' }, [
							_t('Seu navegador ainda está executando arquivos em cache da versão anterior (%s). Clique abaixo para carregar os novos arquivos.').replace('%s', 'v' + ARK_BUILD_VERSION)
						]),
						E('button', {
							class: 'cbi-button cbi-button-action',
							style: 'margin-top: 8px;',
							click: function() {
								try {
									if (typeof sessionStorage !== 'undefined') sessionStorage.clear();
									if (typeof localStorage !== 'undefined') {
										localStorage.removeItem('ark_caps');
										localStorage.removeItem('ark_last_update_check_data');
										localStorage.removeItem('ark_last_update_check_time');
									}
									if ('caches' in window) {
										caches.keys().then(function(names) { names.forEach(function(n) { caches.delete(n); }); });
									}
									if (typeof fetch === 'function' && typeof L !== 'undefined' && L.resource) {
										fetch(L.resource('view/equipe-dashboard/overview.js'), { cache: 'reload' }).catch(function(){});
									}
								} catch(e) {}
								window.location.href = window.location.pathname + '?_v=' + encodeURIComponent(serverVersion) + '&_ts=' + Date.now() + window.location.hash;
							}
						}, [_t('🔄 Atualizar Agora')])
					]), 'warning');
				}
			} else if (!window._arkReloading) {
				window._arkReloading = true;
				try {
					if (typeof sessionStorage !== 'undefined') {
						sessionStorage.removeItem('ark_caps');
						sessionStorage.setItem(reloadKey, '1');
					}
					if (typeof localStorage !== 'undefined') {
						localStorage.removeItem('ark_caps');
						localStorage.removeItem('ark_last_update_check_data');
						localStorage.removeItem('ark_last_update_check_time');
					}
					if (typeof fetch === 'function' && typeof L !== 'undefined' && L.resource) {
						fetch(L.resource('view/equipe-dashboard/overview.js'), { cache: 'reload' }).catch(function(){});
					}
				} catch(e) {}
				console.warn('[ARK Router] Versão do sistema (' + serverVersion + ') difere da versão em cache JS (' + ARK_BUILD_VERSION + '). Atualizando painel...');
				if (typeof ui !== 'undefined' && ui.addNotification) {
					ui.addNotification(null, E('p', { class: 'alert-message notice' }, [
						_t('Nova versão do ARK Router instalada! Atualizando painel...')
					]), 'info');
				}
				window.setTimeout(function() {
					if ('caches' in window) {
						try { caches.keys().then(function(names) { names.forEach(function(n) { caches.delete(n); }); }); } catch(e) {}
					}
					window.location.href = window.location.pathname + '?_v=' + encodeURIComponent(serverVersion) + '&_ts=' + Date.now() + window.location.hash;
				}, 1000);
			}
		} else if (typeof sessionStorage !== 'undefined' && serverVersion && serverVersion === ARK_BUILD_VERSION) {
			try {
				sessionStorage.removeItem('ark_version_reload_' + serverVersion);
			} catch(e) {}
		}
		if (dashboardLanguage === 'pt-br') {
			var noPassH4 = document.querySelector('.alert-message.warning h4');
			if (noPassH4 && noPassH4.textContent.indexOf('No password set') !== -1) {
				noPassH4.textContent = 'Nenhuma senha definida!';
				var noPassP = noPassH4.parentElement ? noPassH4.parentElement.querySelector('p') : null;
				if (noPassP && noPassP.textContent.indexOf('There is no password set') !== -1) {
					noPassP.textContent = 'Não há nenhuma senha configurada neste roteador. Por favor, configure uma senha para o usuário root a fim de proteger o painel.';
				}
				var noPassA = noPassH4.parentElement ? noPassH4.parentElement.querySelector('a') : null;
				if (noPassA && (noPassA.textContent.indexOf('password configuration') !== -1 || noPassA.textContent.indexOf('Go to') !== -1)) {
					noPassA.textContent = 'Configurar senha de acesso…';
				}
			}
		}
		const netModeCap=(this.capabilities&&this.capabilities.network_mode)||'';
		const isHub=(netModeCap==='hub')||isHubMode(data);
		const isApMode=(netModeCap==='ap')||isHub;
		const hw = (data && data.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const capHw = (this.capabilities && this.capabilities.hardware) || {};
		const silicon = hw.silicon || capHw.silicon || {};
		const silClass = silicon.class || '';
		const isWedSupported = !!(hw.wifi_wed_supported || capHw.wifi_wed_supported || (hw.wifi && hw.wifi.wifi_wed_supported) || silicon.wed_capable);
		const isWedEnabled = !!(hw.wifi_wed_enabled !== undefined ? hw.wifi_wed_enabled : (hw.wifi && hw.wifi.wifi_wed_enabled !== undefined ? hw.wifi.wifi_wed_enabled : capHw.wifi_wed_enabled));
		const isWifi6PlusSupported = !!(hw.wifi_ax_supported || capHw.wifi_ax_supported || (hw.wifi && hw.wifi.wifi_ax) || hw.wifi_be_supported || capHw.wifi_be_supported || (hw.wifi && hw.wifi.wifi_be));
		const isWifi7 = !!(hw.wifi_be_supported || capHw.wifi_be_supported || (hw.wifi && hw.wifi.wifi_be) || silClass === 'qualcomm_ipq');
		const has6gBand = !!(hw.wifi_6g_supported || capHw.wifi_6g_supported || (hw.wifi && hw.wifi.wifi_6g) || w.has6g);
		const heroEyebrow=isHub?_t('🔀 MODO HUB • SWITCH GIGABIT & PONTE L2'):(isApMode?_t('📡 ROTEADOR SECUNDÁRIO • PONTO ADICIONAL & SWITCH'):_t('CENTRAL DE OPERAÇÕES'));
		const opModeButton=E('button',{class:'ex-hero-feature-button ex-hero-opmode-btn',style:isHub?'border-color:#10b981;color:#34d399;font-weight:700;':(isApMode?'border-color:#3b82f6;color:#60a5fa;font-weight:700;':'font-weight:650;'),'click':L.bind(this.showNetworkModeModal,this)},[isHub?_t('🔀 Modo HUB / Switch'):(isApMode?_t('📡 Roteador Secundário / AP'):_t('🌐 Modo Roteador'))]);
		const initSqmFeat = (typeof this.feature === 'function') ? (this.feature('sqm') || {}) : {};
		const initSqmInstalled = !!initSqmFeat.installed;
		const initSqmOn = (typeof this.isGamerSqmEnabled === 'function') ? this.isGamerSqmEnabled(data) : false;
		const initHeroSat = isSatelliteOrAp(data);
		const gamerSqmButton = E('button', {
			id: 'ex-hero-gamer-sqm-btn',
			type: 'button',
			class: 'ex-hero-feature-button ex-hero-gamer-sqm-btn ' + (initSqmOn ? 'is-active' : 'is-off'),
			style: (!initHeroSat && initSqmInstalled) ? '' : 'display:none !important;',
			'aria-pressed': initSqmOn ? 'true' : 'false',
			title: _t('Atalho rápido: liga o SQM atual ou pausa devolvendo a aceleração de hardware (PPE/Fastpath).'),
			click: L.bind(function() {
				const cur = (typeof this.isGamerSqmEnabled === 'function') ? this.isGamerSqmEnabled(this.currentData) : false;
				this.setGamerSqmState(!cur);
			}, this)
		}, [
			E('span', { class: 'ex-hero-gamer-dot' }),
			E('span', { class: 'ex-hero-gamer-label' }, [_t('🎮 Modo Gamer SQM')]),
			E('span', { id: 'ex-hero-gamer-state', class: 'ex-hero-gamer-state' }, [initSqmOn ? 'ON' : 'OFF'])
		]);
		const langBadge = dashboardLanguage === 'en' ? '🌐 🇺🇸 EN' : (dashboardLanguage === 'es' ? '🌐 🇪🇸 ES' : '🌐 🇧🇷 PT');
		const languageButton = E('button', {
			class: 'ex-hero-feature-button ex-hero-lang-btn',
			style: 'font-weight:700;',
			title: _t('Alterar idioma do painel'),
			click: L.bind(this.showLanguageModal, this)
		}, [langBadge]);
		const wifiCard=L.bind(function(kind,title,cfg,isExtra){
			const ssid=cfg.ssid||(kind==='guest'?_t('ARK Router Visitantes'):'ARK Router'),
			      key=cfg.key||'',
			      runtime=getWifiRuntimeState(cfg, data.wireless, data.wirelessStatus),
			      keyId='ex-'+kind+'-key';
			const kickerText = isExtra ? (cfg.network === 'guest' ? _t('REDE ADICIONAL (ISOLADA)') : _t('REDE ADICIONAL')) : (cfg.split ? _t('REDE WI‑FI (SEPARADA)') : _t('REDE WI‑FI'));
			const titleElements = [
				E('span',{class:'ex-kicker'},[kickerText]),
				E('h3',{id:'ex-'+kind+'-ssid'},[
					ssid,
					(cfg.hidden === '1') ? E('span', { class: 'ex-wifi-hidden-badge', style: 'margin-left: 8px; font-size: 11px; padding: 2px 7px; background: rgba(239,68,68,0.15); color: #f87171; border: 1px solid rgba(239,68,68,0.25); border-radius: 6px; font-weight: 700; vertical-align: middle;' }, [_t('Oculta')]) : ''
				])
			];
			let bandSubtitle = '';
			const is2gOff = cfg.disabled2 === '1';
			const is5gOff = cfg.disabled5 === '1';
			const is6gOff = cfg.has6g && cfg.disabled6 === '1';

			if (is2gOff && !is5gOff && !is6gOff) {
				bandSubtitle = _t('apenas 5 GHz (2,4 GHz desativado)') + ' • ';
			} else if (is5gOff && !is2gOff && !is6gOff) {
				bandSubtitle = _t('apenas 2,4 GHz (5 GHz desativado)') + ' • ';
			} else if (cfg.has6g && !is6gOff && is2gOff && is5gOff) {
				bandSubtitle = _t('apenas 6 GHz (2,4 e 5 GHz desativados)') + ' • ';
			} else if (cfg.has6g && !is6gOff && !is2gOff && is5gOff) {
				bandSubtitle = _t('disponível em 2,4 e 6 GHz (5 GHz desativado)') + ' • ';
			} else if (cfg.has6g && !is6gOff && is2gOff && !is5gOff) {
				bandSubtitle = _t('disponível em 5 e 6 GHz (2,4 GHz desativado)') + ' • ';
			} else if (cfg.has6g && !is6gOff) {
				bandSubtitle = _t('disponível em 2,4, 5 e 6 GHz') + ' • ';
			} else if (cfg.has2g && cfg.has5g) {
				bandSubtitle = _t('disponível em 2,4 e 5 GHz') + ' • ';
			} else if (cfg.has5g) {
				bandSubtitle = _t('apenas 5 GHz') + ' • ';
			} else {
				bandSubtitle = _t('apenas 2,4 GHz') + ' • ';
			}

			const splitChips = [
				E('div', { class: 'ex-wifi-band-chip band-24' + (is2gOff ? ' is-disabled' : '') }, [
					E('span', { class: 'ex-wifi-band-badge' }, [is2gOff ? _t('2.4 GHz (Desativada)') : '2.4 GHz']),
					E('strong', { class: 'ex-wifi-band-name' }, [is2gOff ? _t('Desativada') : (cfg.ssid2 || '—')])
				]),
				E('div', { class: 'ex-wifi-band-chip band-50' + (is5gOff ? ' is-disabled' : '') }, [
					E('span', { class: 'ex-wifi-band-badge' }, [is5gOff ? _t('5 GHz (Desativada)') : '5 GHz']),
					E('strong', { class: 'ex-wifi-band-name' }, [is5gOff ? _t('Desativada') : (cfg.ssid5 || '—')])
				])
			];
			if (cfg.has6g) {
				splitChips.push(E('div', { class: 'ex-wifi-band-chip band-60' + (is6gOff ? ' is-disabled' : '') }, [
					E('span', { class: 'ex-wifi-band-badge' }, [is6gOff ? _t('6 GHz (Desativada)') : '6 GHz']),
					E('strong', { class: 'ex-wifi-band-name' }, [is6gOff ? _t('Desativada') : (cfg.ssid6 || cfg.ssid || '—')])
				]));
			}

			const bandContent = cfg.split ? E('div', { class: 'ex-wifi-split-grid' }, splitChips) : E('small', { class: 'ex-muted ex-wifi-subtitle' }, [
				title + ' • ' + bandSubtitle,
				E('span', { class: 'ex-wifi-unified-pill' }, [cfg.network === 'guest' ? _t('Isolada') : _t('Rede Unificada')])
			]);
			const extraGuestRow = (kind === 'guest') ? E('div',{class:'ex-wifi-guest-limit-row'},[
				E('span',{},[_t('Limite de velocidade')]),
				E('strong',{id:'ex-wifi-guest-limit-val'},['—'])
			]) : '';
			return E('section',{class:'ex-card ex-wifi-card'},[
				E('div',{class:'ex-card-title'},[
					E('div',{},titleElements),
					E('div',{style:'display:flex;align-items:center;gap:10px;'},[
						E('span',{id:'ex-'+kind+'-wifi-status',class:'ex-pill '+runtime.pillClass},[runtime.label]),
						E('label',{class:'ex-switch',title:_t('Ligar ou desligar Wi‑Fi %s').replace('%s', function(){ return ssid; })},[
							E('input',{
								id:'ex-'+kind+'-wifi-toggle',
								type:'checkbox',
								checked: runtime.checked ? '' : null,
								'aria-label':_t('Ligar ou desligar Wi‑Fi %s').replace('%s', function(){ return ssid; }),
								'change':L.bind(function(ev){ this.toggleWifiNetwork(ev.currentTarget, kind, cfg); }, this)
							}),
							E('span',{class:'ex-switch-slider'})
						])
					])
				]),
				E('div',{class:'ex-secret'},[
					E('code',{id:keyId,'data-hidden':'1',style:'filter:blur(5px)'},[key||_t('sem senha')]),
					E('button',{class:'ex-mini-button','click':function(ev){this.togglePassword(keyId,ev.currentTarget);}.bind(this)},[_t('Ver senha')])
				]),
				bandContent,
				extraGuestRow,
				E('button',{class:'ex-mini-button ex-wifi-config-button',style:'margin-top:12px;width:100%;justify-content:center;font-weight:750;padding:8px 12px;display:flex;align-items:center;gap:6px;font-size:13px;','click':L.bind(function(){this.editWifiNetwork(kind,cfg);},this)},[_t('⚙ Configurar Wi‑Fi (Nome, Senha e Status)')])
			]);
		},this);
		const modeButton=L.bind(function(mode,label){return E('button',{id:'ex-mode-'+mode,class:'ex-mode-button','click':L.bind(this.setMwanMode,this,mode,label)},[label]);},this);
		const historyCard=function(kind,title,color){return E('section',{class:'ex-card ex-history-card','style':'--history-color:'+color},[E('div',{class:'ex-card-title'},[E('div',{},[E('span',{class:'ex-kicker'},[_t('HISTÓRICO 24 HORAS')]),E('h3',{},[title])]),E('strong',{id:'ex-history-'+kind+'-peak',class:'ex-history-peak'},[_t('Coletando…')])]),E('canvas',{id:'ex-history-'+kind,class:'ex-history-chart',width:600,height:126})]);};
		const healthItem=function(icon,label,valueId,barId,color,detailId,onClick){
			const attrs={class:'ex-health-item'+(onClick?' clickable':''),style:'--health-color:'+color};
			if(onClick){attrs.click=onClick;attrs.role='button';attrs.tabindex='0';}
			return E('div',attrs,[
				E('span',{class:'ex-health-icon'},[icon]),
				E('div',{class:'ex-health-copy'},[
					E('span',{class:'ex-label'},[label]),
					E('strong',{id:valueId},['—']),
					barId?E('div',{class:'ex-health-bar'},[E('i',{id:barId})]):E('small',{class:'ex-health-steady'},[_t('atividade do sistema')]),
					detailId?E('small',{id:detailId,class:'ex-health-detail'},['—']):'',
					valueId==='ex-cpu'?E('div',{id:'ex-cpu-cores',class:'ex-cpu-cores',style:'display:none;'},[]):''
				])
			]);
		};
		const speedWanCard=L.bind(function(wan,label,available){const attrs={class:'ex-mini-button','click':L.bind(this.startSpeedtest,this,wan,label)};if(!available)attrs.disabled=true;return E('div',{class:'ex-speedtest-wan'},[E('div',{class:'ex-card-title'},[E('h3',{},[label]),E('button',attrs,[_t('Executar teste')])]),E('div',{id:'ex-speedtest-'+wan+'-result',class:'ex-speedtest-result'},[E('span',{class:'ex-muted'},[available?_t('Sem resultado nesta sessão.'):_t('SEM CABO')])])]);},this);
		const sortSelect=E('select',{id:'ex-device-sort-key',class:'cbi-input-select ex-device-sort-select','change':L.bind(function(ev){this.setDeviceSort(ev.currentTarget.value);},this)},[E('option',{value:'total'},[_t('Total consumido')]),E('option',{value:'now'},[_t('Agora (velocidade)')]),E('option',{value:'name'},[_t('Nome do aparelho')])]);sortSelect.value=this.deviceSortKey||'total';
		const deviceSortControls=E('div',{class:'ex-device-sort-controls'},[E('span',{class:'ex-muted ex-device-sort-label'},[_t('Ordenar')]),sortSelect,E('button',{id:'ex-device-sort-dir',class:'ex-mini-button','click':L.bind(function(ev){this.toggleDeviceSortDirection(ev.currentTarget);},this)},[this.deviceSortKey==='name'?(this.deviceSortDir==='asc'?'A → Z':'Z → A'):(this.deviceSortDir==='desc'?_t('Maior primeiro'):_t('Menor primeiro'))])]);
		const arkVersion=((this.capabilities.update||{}).current)||'—';
		const mwanInterfaces=(data.mwan&&data.mwan.interfaces)||{}, mwanRunning=Object.keys(mwanInterfaces).some(function(k){return !!mwanInterfaces[k].running;});
		const speedifyFeature=(this.capabilities.features&&this.capabilities.features.speedify)||{};
		const mwanPaused=String(speedifyFeature.desired_state||'')==='connected'&&!mwanRunning;
		const netCfgValues = values(data.networkConfig);
		const isAutoWanActiveGlobal = !!(netCfgValues.autowan && String(netCfgValues.autowan.enabled) === '1');
		const activeWans=getActiveWanList(data);
		const hasMultipleWans = activeWans.length >= 2;
		const mwanInput=E('input',{id:'ex-mwan-toggle',type:'checkbox','aria-label':_t('Ativar Multi-WAN'),'change':L.bind(function(ev){this.toggleMwan3(ev.currentTarget);},this)});
		mwanInput.checked = hasMultipleWans && (isAutoWanActiveGlobal || mwanRunning);
		mwanInput.disabled = !hasMultipleWans || isAutoWanActiveGlobal || mwanPaused;
		if (!hasMultipleWans) {
			mwanInput.title = _t('Requer pelo menos 2 conexões WAN ativas (ex: Fibra + Starlink ou Auto-WAN) para ativar o Multi-WAN.');
		} else if (isAutoWanActiveGlobal) {
			mwanInput.title = _t('Gerenciado pelo Piloto Automático Auto-WAN. Para controle manual, desative o Auto-WAN.');
		}
		const nextWan=getNextAvailableWan(data);
		const qosWanProfiles=sqmWanProfiles(data), qosWanRows=qosWanProfiles.map(function(profile){return infoRow(_t('%s limites').replace('%s', profile.label),'ex-qos-wan-'+portDomId(profile.network));});
		const nativeWanPort = getNativeWanPort(data);
		const isAllLanMode = isWan1DisabledAllLan(data);
		const getPortBadge=function(device,isLan){
			if(!device)return null;
			const meta = getPortMeta(data, device);
			const maxSpeed = meta.max_speed || '1G';
			const cls = portSpeedBadgeClass(maxSpeed);
			return E('span',{class:'ex-port-badge '+cls, title:_t('Capacidade máxima do barramento: %s').replace('%s', maxSpeed)},[maxSpeed]);
		};
		const wanCards=activeWans.map(L.bind(function(w){
			const id='ex-'+w.domId;
			const physClean = String(w.device || '').replace(/@.+/, '').replace(/\.[0-9]+$/, '');
			const physText = w.disabledAllLan ? _t('Todas em LAN') : portLabel(physClean || w.iface, data);
			return E('section',{id: id+'-card', class:'ex-card ex-wan-card'},[
				E('div',{class:'ex-card-title'},[
					E('div',{style:'display:flex;align-items:center;gap:6px;flex-wrap:wrap;'},[
						E('h3',{},[w.label]),
						E('span',{class:'ex-port-phys-pill',title:_t('Porta física vinculada')},[physText]),
						w.disabledAllLan ? null : (getPortBadge(w.device,false)||'')
					].filter(Boolean)),
					E('span',{id:id+'-status',class:'ex-pill standby'},['—'])
				]),
				infoRow(_t('Modo de conexão'),id+'-mode'),
				infoRow(_t('Endereço IPv4'),id+'-ip'),
				infoRow(_t('Endereço IPv6'),id+'-ipv6'),
				infoRow(_t('Gateway'),id+'-gateway'),
				infoRow(_t('Máscara'),id+'-mask'),
				infoRow(_t('DNS recebidos'),id+'-dns'),
				infoRow(_t('Link físico'),id+'-link'),
				infoRow(_t('Plano contratado'),id+'-plan'),
				E('div', { class: 'ex-row ex-row-clickable', style: 'cursor:pointer; min-height:40px; user-select:none; -webkit-tap-highlight-color:transparent;', title: _t('Clique para escolher o servidor de teste de latência (Cloudflare, Google, Quad9, etc.)'), click: L.bind(function(){ this.showLatencyTargetModal(); }, this) }, [
					E('span', { style: 'display:inline-flex; align-items:center; gap:6px; min-width:0;' }, [_t('Latência'), E('span', { id: id+'-latency-target', class: 'ex-latency-badge', title: _t('Servidor de teste de latência ativo') }, [ getPingTargetShortLabel(getPingTargetInfo(data).target, getPingTargetInfo(data).customIp) ])]),
					E('strong', { id: id+'-latency' }, [ '—' ])
				]),
				(w.isPrimary && !w.disabledAllLan) ? E('div', { class: 'ex-row ex-row-clickable', style: 'cursor:pointer; min-height:40px; user-select:none; -webkit-tap-highlight-color:transparent;', title: _t('Clique para configurar o motor NAT e ativar ou desativar o Full Cone NAT'), click: L.bind(function(){ this.switchV2Panel('wan', 'ex-nat-section'); }, this) }, [
					E('span', {}, [_t('NAT / Full Cone')]),
					E('strong', { id: 'ex-wan-nat-summary', style: 'font-weight:700;' }, ['—'])
				]) : null,
				infoRow(_t('Recebido hoje'),id+'-rx-day'),
				infoRow(_t('Enviado hoje'),id+'-tx-day'),
				infoRow(_t('Sessão atual'),id+'-session'),
				infoRow(_t('Tempo online'),id+'-uptime'),
				E('div', { class: 'ex-wan-card-actions', style: 'display:flex; gap:6px; margin-top:8px;' }, [
					E('button', {
						class: 'ex-mini-button ex-wan-edit-button',
						style: 'flex:1;',
						click: L.bind(function(){ this.editWan(w.iface); }, this)
					}, [w.disabledAllLan ? _t('🔌 Escolher Porta para WAN1') : (w.isPrimary ? _t('Editar internet / porta') : _t('Editar porta / internet'))]),
					((!w.disabledAllLan && ((values((data||{}).networkConfig)[w.iface] || {}).proto === 'pppoe' || (w.isPrimary && !((values((data||{}).networkConfig)[w.iface] || {}).proto))))) ? E('button', {
						class: 'ex-mini-button ex-wan-log-button',
						style: 'background:rgba(59,130,246,0.12); color:#60a5fa; border:1px solid rgba(59,130,246,0.3); font-weight:600; padding:6px 10px; white-space:nowrap;',
						title: _t('Ver histórico e diagnóstico da conexão PPPoE'),
						click: L.bind(function(){ this.showPppoeLogsModal(w.iface, w.label); }, this)
					}, [_t('📜 Logs PPPoE')]) : null
				].filter(Boolean))
			].filter(Boolean));
		},this));
		const isApNode = isSatelliteOrAp(data);
		const lanStatusObj = (function(){ try { return JSON.parse((data.lanStatus && data.lanStatus.stdout) || '{}'); } catch(e) { return {}; } })();
		const apUplinkDev = lanStatusObj.uplink_dev || data.apUplink || 'eth0';
		const rawLanPorts = (data.lanPorts && data.lanPorts.length) ? data.lanPorts : lanPortsFromNetwork(data.networkConfig, data.hardwareInfo);
		const lanPorts = isApNode ? rawLanPorts.filter(function(port){ return port !== apUplinkDev && port !== 'eth0'; }) : rawLanPorts;
		const lanCards=lanPorts.map(L.bind(function(port){
			const id='ex-lan-'+portDomId(port), label=portLabel(port, data);
			const isPhysicalWanAsLan = (port === nativeWanPort || port === 'eth1' || port === 'lan5' || port === 'port5' || port === 'wan' || port === 'eth0.2');
			const wan1Cfg = (netCfgValues && netCfgValues.wan) || {};
			const wan1CurDev = String(wan1Cfg.ark_phys_port || wan1Cfg.device || wan1Cfg.ifname || '').replace(/\.[0-9]+$/, '');
			const wan1OnOtherPort = !isAllLanMode && !!(wan1CurDev && wan1CurDev !== port && wan1CurDev !== nativeWanPort && wan1CurDev !== 'wan' && wan1CurDev !== 'eth0.2');
			const actionBtn = isApNode ? null : (isPhysicalWanAsLan ? E('div', { class: 'ex-lan-actions-row' }, [
				E('button', {
					class: 'ex-mini-button ex-wan-edit-button',
					click: L.bind(function(ev) {
						const btn = ev.currentTarget;
						let restoredMac = wan1Cfg.macaddr || '';
						if (!restoredMac) {
							Object.keys(netCfgValues || {}).some(function(k) {
								const sec = netCfgValues[k];
								if (sec && (sec['.type'] === 'device' || sec.name) && (sec.name === wan1CurDev || sec.name === port) && sec.macaddr) {
									restoredMac = sec.macaddr;
									return true;
								}
								return false;
							});
						}
						const rawProto = String(wan1Cfg.proto || 'dhcp').toLowerCase();
						const wanProto = (rawProto && rawProto !== 'none' && typeof ARK_SUPPORTED_WAN_PROTO_RE !== 'undefined' && ARK_SUPPORTED_WAN_PROTO_RE.test(rawProto))
							? rawProto
							: ((rawProto === 'pppoe' || rawProto === 'static') ? rawProto : 'dhcp');
						const doRestoreWan1 = function(confirmEv) {
							const confirmBtn = confirmEv && confirmEv.currentTarget;
							if (confirmBtn && confirmBtn.disabled) return;
							if (btn && !confirmBtn && btn.disabled) return;
							if (btn) { btn.disabled = true; btn.textContent = _t('Restaurando WAN1…'); }
							if (confirmBtn) { confirmBtn.disabled = true; confirmBtn.textContent = _t('Restaurando WAN1…'); }
							const restoreArgs = ['wan-save', 'iface=wan', 'mode=wan', 'device=' + port, 'proto=' + wanProto];
							if (wanProto === 'pppoe') {
								if (wan1Cfg.username) restoreArgs.push('username=' + wan1Cfg.username);
								if (wan1Cfg.password) restoreArgs.push('password=' + wan1Cfg.password);
								if (wan1Cfg.host_uniq) restoreArgs.push('host_uniq=' + wan1Cfg.host_uniq);
								if (wan1Cfg.ac) restoreArgs.push('ac=' + wan1Cfg.ac);
								if (wan1Cfg.service) restoreArgs.push('service=' + wan1Cfg.service);
							} else if (wanProto === 'static' && wan1Cfg.ipaddr && wan1Cfg.netmask) {
								restoreArgs.push('ipaddr=' + wan1Cfg.ipaddr, 'netmask=' + wan1Cfg.netmask);
								if (wan1Cfg.gateway) restoreArgs.push('gateway=' + wan1Cfg.gateway);
							}
							if (restoredMac) restoreArgs.push('macaddr=' + restoredMac);
							if (wan1Cfg.modem_ip) restoreArgs.push('modem_ip=' + wan1Cfg.modem_ip);
							const rawDns = Array.isArray(wan1Cfg.dns) ? wan1Cfg.dns.filter(Boolean).join(' ') : String(wan1Cfg.dns || '').trim();
							if (rawDns) restoreArgs.push('dns=' + rawDns);
							let wanVlan = String(wan1Cfg.ark_vlan || wan1Cfg.vlan || '').trim();
							if (!wanVlan) {
								const vMatch = String(wan1Cfg.device || wan1Cfg.ifname || '').match(/\.([0-9]+)$/);
								if (vMatch) wanVlan = vMatch[1];
							}
							if (wanVlan) restoreArgs.push('vlan=' + wanVlan);
							if (wan1Cfg.ark_wan_media) restoreArgs.push('ark_wan_media=' + wan1Cfg.ark_wan_media);
							if (wan1Cfg.peeraddr) restoreArgs.push('peeraddr=' + wan1Cfg.peeraddr);
							if (wan1Cfg.tunlink) restoreArgs.push('tunlink=' + wan1Cfg.tunlink);
							if (wan1Cfg.metric) restoreArgs.push('metric=' + wan1Cfg.metric);
							if (wan1Cfg.ipv6 !== undefined && wan1Cfg.ipv6 !== '') restoreArgs.push('ipv6=' + (String(wan1Cfg.ipv6) === '0' ? '0' : '1'));
							const wan6Cfg = (netCfgValues && netCfgValues.wan6) || {};
							const delVal = (wan1Cfg.delegate !== undefined && wan1Cfg.delegate !== '') ? wan1Cfg.delegate : wan6Cfg.delegate;
							if (delVal !== undefined && delVal !== '') restoreArgs.push('delegate=' + (String(delVal) === '0' ? '0' : '1'));
							if (wan1Cfg.ark_plan_dl_kbps) restoreArgs.push('plan_dl=' + wan1Cfg.ark_plan_dl_kbps);
							if (wan1Cfg.ark_plan_ul_kbps) restoreArgs.push('plan_ul=' + wan1Cfg.ark_plan_ul_kbps);
							fs.exec('/usr/sbin/equipe-dashboard-control', restoreArgs).then(checkControlResult).then(function(r) {
								ui.hideModal();
								reloadSoon(_t('Porta WAN física restaurada como WAN1 com todas as configurações mantidas! Recarregando…'), 1500, false, true);
							}).catch(function(e) {
								if (btn) { btn.disabled = false; btn.textContent = _t('Restaurar como WAN1'); }
								if (confirmBtn) { confirmBtn.disabled = false; confirmBtn.textContent = _t('Confirmar e Restaurar WAN1'); }
								if (reloadAfterExpectedDisconnect(e, _t('Restaurando porta WAN1… Recarregando painel…'), 3500)) return;
								ui.addNotification(null, E('p', {}, [e.message || _t('Erro ao restaurar WAN1')]), 'danger');
							});
						};
						if (!wan1OnOtherPort && !isAllLanMode) {
							doRestoreWan1();
							return;
						}
						const oldPortLbl = portLabel(wan1CurDev, data);
						const protoLbl = wanProto === 'pppoe'
							? (wan1Cfg.username ? _t('PPPoE (%s)').replace('%s', wan1Cfg.username) : 'PPPoE')
							: (wanProto === 'static'
								? _t('IP Fixo (%s)').replace('%s', wan1Cfg.ipaddr || '')
								: (wanProto === 'dhcp' ? _t('DHCP Automático') : (typeof arkWanProtoLabel === 'function' ? arkWanProtoLabel(wanProto) : wanProto.toUpperCase())));
						ui.showModal(_t('🔄 Restaurar Porta WAN Física como WAN1'), [
							E('div', { class: 'alert-message notice', style: 'border-left: 4px solid #38bdf8; background: rgba(56, 189, 248, 0.12); padding: 14px 16px; border-radius: 10px; margin-bottom: 14px;' }, [
								E('strong', { style: 'display:block; margin-bottom:6px; color:#38bdf8; font-size:1rem;' }, [
									_t('✨ Migração Inteligente sem Perda de Dados')
								]),
								E('p', { style: 'margin:0 0 8px 0; line-height:1.5;' }, [
									_t('A conexão '), E('strong', {}, ['WAN1']), _t(' voltará para a '), E('strong', {}, [_t('Porta WAN Física (%s)').replace('%s', port.toUpperCase())]),
									isAllLanMode
										? _t(' mantendo 100% das configurações salvas anteriormente.')
										: _t(' mantendo 100% das configurações atuais, e a porta %s voltará automaticamente para a rede local (LAN).').replace('%s', oldPortLbl)
								]),
								E('ul', { style: 'margin:0; padding-left:18px; line-height:1.5; font-size:0.9rem;' }, [
									E('li', {}, [_t('Conexão preservada: '), E('strong', {}, [protoLbl])]),
									restoredMac ? E('li', {}, [_t('MAC Clonado preservado: '), E('strong', {}, [restoredMac])]) : null,
									wan1Cfg.modem_ip ? E('li', {}, [_t('Acesso à ONU preservado: '), E('strong', {}, [wan1Cfg.modem_ip])]) : null,
									E('li', {}, [_t('Após confirmar, conecte o cabo de internet na '), E('strong', {}, [portLabel(port, data)])])
								].filter(Boolean))
							]),
							E('div', { class: 'right', style: 'display:flex; justify-content:flex-end; gap:8px; margin-top:14px;' }, [
								E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]),
								E('button', { class: 'btn cbi-button cbi-button-positive', style: 'font-weight:700;', click: doRestoreWan1 }, [_t('Confirmar e Restaurar WAN1')])
							])
						]);
					}, this)
				}, [_t('Restaurar como WAN1')]),
				wan1OnOtherPort ? E('button', {
					class: 'ex-mini-button ex-wan-edit-button',
					click: L.bind(function(){ this.editWan(nextWan.iface, port); }, this)
				}, [_t('Usar como %s').replace('%s', nextWan.label)]) : null
			].filter(Boolean)) : E('div', { class: 'ex-lan-actions-row' }, [
				E('button', {
					class: 'ex-mini-button ex-wan-edit-button',
					title: isAllLanMode ? _t('Ativar esta porta como WAN1 principal') : _t('Trocar a WAN1 atual para esta porta (a WAN anterior vira LAN)'),
					click: L.bind(function(){ this.editWan('wan', port); }, this)
				}, [isAllLanMode ? _t('Ativar como WAN1') : _t('Usar como WAN1')]),
				E('button', {
					class: 'ex-mini-button ex-wan-edit-button',
					click: L.bind(function(){ this.editWan(nextWan.iface, port); }, this)
				}, [_t('Usar como %s').replace('%s', nextWan.label)])
			]));
			return E('section',{id: id+'-card', class:'ex-card ex-lan-card'},[
				E('div',{class:'ex-card-title'},[
					E('div',{style:'display:flex;align-items:center;gap:6px;'},[
						E('h3',{},[label]),
						getPortBadge(port,true)||''
					]),
					E('span',{id:id+'-status',class:'ex-pill standby'},['—'])
				]),
				infoRow(_t('Velocidade'),id+'-speed'),
				infoRow(_t('Modo'),id+'-duplex'),
				infoRow(_t('Recebido'),id+'-rx'),
				infoRow(_t('Enviado'),id+'-tx'),
				actionBtn || ''
			]);
		},this));
		const apUplinkCard = (function(){
			if (!isApNode) return '';
			const uplinkDev = apUplinkDev;
			const gwIp = lanStatusObj.gateway || (data.networkConfig && data.networkConfig.values && data.networkConfig.values.lan && data.networkConfig.values.lan.gateway) || '192.168.73.1';
			const localIp = (data.networkConfig && data.networkConfig.values && data.networkConfig.values.lan && data.networkConfig.values.lan.ipaddr) || '192.168.73.2';
			const uplinkPortInfo = (data.hardwareInfo && data.hardwareInfo.ports && (data.hardwareInfo.ports[uplinkDev] || data.hardwareInfo.ports.eth0)) || {};
			const maxSpeed = uplinkPortInfo.max_speed || '1G';
			const speedBadge = E('span', { class: 'ex-port-badge ' + portSpeedBadgeClass(maxSpeed) }, [maxSpeed]);
			
			return E('section', { id: 'ex-ap-uplink-card', class: 'ex-card ex-wan-card ex-ap-uplink-card' }, [
				E('div', { class: 'ex-card-title' }, [
					E('div', { style: 'display:flex;align-items:center;gap:6px;' }, [
						E('h3', {}, [_t('Enlace de Entrada (Uplink)')]),
						speedBadge
					]),
					E('span', { id: 'ex-ap-uplink-status', class: 'ex-pill online' }, [_t('CONECTADO')])
				]),
				infoRow(_t('Modo de operação'), 'ex-ap-uplink-mode'),
				infoRow(_t('Roteador Mestre (Gateway)'), 'ex-ap-uplink-gw'),
				infoRow(_t('Endereço IP deste AP'), 'ex-ap-uplink-ip'),
				infoRow(_t('Porta física de entrada'), 'ex-ap-uplink-port'),
				infoRow(_t('Velocidade e link'), 'ex-ap-uplink-link'),
				infoRow(_t('Tráfego recebido hoje'), 'ex-ap-uplink-rx-day'),
				infoRow(_t('Tráfego enviado hoje'), 'ex-ap-uplink-tx-day'),
				infoRow(_t('Tempo ativo em rede'), 'ex-ap-uplink-uptime'),
				E('div', { class: 'ex-wan-card-actions', style: 'display:flex; gap:6px; margin-top:8px;' }, [
					E('button', {
						class: 'ex-mini-button ex-wan-edit-button',
						style: 'flex:1;',
						click: L.bind(function(){ self.editLan(); }, self)
					}, [_t('Editar IP & Gateway deste AP')])
				])
			]);
		})();
		const mwanModeButtons = [];
		if (activeWans.length >= 2) {
			mwanModeButtons.push(modeButton('balanced_devices', _t('⚖️ Balancear por Aparelho (Recomendado)')));
			mwanModeButtons.push(modeButton('failover', _t('Failover (WAN1 principal)')));
			mwanModeButtons.push(modeButton('failover_wan2', _t('Failover (WAN2 principal)')));
			mwanModeButtons.push(modeButton('balanced', _t('Balancear por Conexão')));
		}
		activeWans.forEach(function(w) {
			mwanModeButtons.push(modeButton(w.domId, _t('Só %s').replace('%s', w.label)));
		});
		const speedifySection = this.speedifyCard(data);
		const starlinkSection = (typeof this.starlinkCard === 'function')
			? this.starlinkCard({ features: (this.capabilities && this.capabilities.features) || {}, detectionData: data })
			: (this._starlinkPanel || '');
		const allWifiCards = [
			wifiCard('main',_t('Acesso principal'),w.main),
			wifiCard('guest',_t('Visitantes com upload limitado'),w.guest)
		].concat((w.extras||[]).map(function(e){ return wifiCard(e.id, (e.network === 'guest' ? _t('Rede isolada') : _t('Rede adicional')), e, true); }));

		const wpsPill = E('span', {
			id: 'ex-wps-status-pill',
			class: 'ex-pill ' + (w.wpsEnabled ? 'online' : 'standby')
		}, [w.wpsEnabled ? _t('ATIVO') : _t('DESLIGADO')]);
		const wpsTitleActions = E('div', { class: 'ex-card-title-actions' }, [
			wpsPill
		]);
		const wpsTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('CONEXÃO SIMPLIFICADA')]),
				E('h3', {}, ['WPS (Wi-Fi Protected Setup)'])
			]),
			wpsTitleActions
		]);
		const wpsBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				E('div', { style: 'margin-bottom: 12px; display: flex; align-items: center;' }, [
					E('button', {
						id: 'ex-wps-pbc-btn',
						class: 'ex-mini-button',
						style: 'font-weight: 750; padding: 8px 16px; min-height: 40px;',
						disabled: !w.wpsEnabled ? '' : null,
						click: L.bind(function(ev){ this.triggerWpsPbc(ev.currentTarget); }, this)
					}, [_t('🔘 Iniciar Pareamento WPS (2 min)')])
				]),
				E('div', { class: 'ex-channel-mode-control', style: 'margin-top: 8px;' }, [
					E('div', {}, [
						E('strong', {}, [_t('Pareamento Rápido por Botão (WPS PBC)')]),
						E('small', { id: 'ex-wps-summary', class: 'ex-muted' }, [
							w.wpsEnabled
								? _t('Ativo • Pareamento rápido por botão (PBC) habilitado nos rádios.')
								: _t('Desativado • Conexões exigem senha manualmente.')
						])
					]),
					E('label', { class: 'ex-switch' }, [
						E('input', {
							id: 'ex-wps-toggle',
							type: 'checkbox',
							checked: w.wpsEnabled ? '' : null,
							'aria-label': _t('Ativar ou desativar WPS'),
							change: L.bind(function(ev){ this.toggleWps(ev.currentTarget); }, this)
						}),
						E('span', { class: 'ex-switch-slider' })
					])
				]),
				E('p', { class: 'ex-muted', style: 'margin: 8px 0 0; line-height: 1.45; font-size: 12.5px;' }, [
					_t('Permite conectar novos aparelhos (como impressoras Wi-Fi, smart TVs, repetidores ou celulares) sem digitar senha, bastando pressionar o botão acima e o botão no aparelho em até 2 minutos. '),
					E('b', { style: 'color: #10b981;' }, [_t('Segurança ARK: ')]),
					_t('O modo WPS por PIN vulnerável a invasões permanece permanentemente desativado; apenas o pareamento físico temporário é permitido.')
				])
			])
		]);
		const wpsCard = E('section', { class: 'ex-card ex-wifi-wps-card', style: 'margin-top: 14px;' }, [
			wpsTitle,
			wpsBody
		]);
		const wpsAccordion = setupCardAccordion({
			id: 'wps',
			cardEl: wpsCard,
			titleEl: wpsTitle,
			bodyEl: wpsBody,
			isActive: !!w.wpsEnabled
		});
		wpsTitleActions.appendChild(wpsAccordion.expandBtn);

		const wifiBlock = w.hasRadios ? E('div', { class: 'ex-wifi-block' }, [
			E('div', { class: 'ex-wifi-block-head', style: 'display:flex;align-items:center;justify-content:space-between;margin:22px 0 10px;' }, [
				E('div', {}, [
					E('span', { class: 'ex-kicker' }, [_t('CONECTIVIDADE SEM FIO')]),
					E('h3', { style: 'margin:0;font-size:1.15rem;' }, [_t('Redes Wi‑Fi')])
				]),
				E('button', { class: 'ex-mini-button ex-wifi-add-btn', 'click': L.bind(this.showAddWifiModal, this) }, [_t('+ Adicionar Rede Wi‑Fi')])
			]),
			E('div', { class: 'ex-grid ex-grid-2 ex-wifi-grid' }, allWifiCards),
			wpsCard
		]) : E('section', { class: 'ex-card ex-wifi-card ex-center-card', style: 'grid-column: 1 / -1; margin: 18px 0;' }, [
			bigIcon('<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><line x1="1" y1="1" x2="23" y2="23"/><path d="M16.72 11.06A10.94 10.94 0 0 1 19 12.55"/><path d="M5 12.55a10.94 10.94 0 0 1 5.17-2.39"/><path d="M10.71 5.05A16 16 0 0 1 22.58 9"/><path d="M1.42 9a15.91 15.91 0 0 1 4.7-2.88"/><path d="M8.53 16.11a6 6 0 0 1 6.95 0"/><line x1="12" y1="20" x2="12.01" y2="20"/></svg>'),
			E('strong', { style: 'font-size: 1.05rem; margin-top: 8px;' }, [_t('Hardware Wi‑Fi não detectado')]),
			E('small', { class: 'ex-muted' }, [_t('Este dispositivo opera como roteador / gateway cabeado. Nenhuma placa de rede sem fio foi encontrada no sistema.')])
		]);

		const root=E('div',{class:'ex-dashboard'},[
			E('section',{class:'ex-hero'},[E('div',{},[E('span',{class:'ex-eyebrow'},[heroEyebrow]),E('h2',{},[panelTitle]),E('p',{},[this.board.model||'OpenWrt','  •  ',release,'  •  ARK Router ',arkVersion]),E('div',{style:'display:flex;flex-wrap:wrap;gap:8px;align-items:center;'},[E('div',{id:'ex-gamer-sqm-top',class:'ex-hero-speedify online ex-hero-gamer-chip',style:(!initHeroSat&&initSqmInstalled&&initSqmOn)?'':'display:none'},[E('span',{},[_t('Modo Gamer SQM')]),E('strong',{id:'ex-hero-gamer-top-engine'},[_t('ATIVO')]),E('small',{id:'ex-hero-gamer-top-rates'},['—'])]),E('button',{type:'button',id:'ex-ark-kernel-top',class:'ex-hero-speedify '+(hw.ark_kernel&&hw.ark_kernel.accel==='off'?'standby':'online')+' ex-hero-kernel-chip',style:(hw.ark_kernel&&hw.ark_kernel.custom)?'':'display:none',title:_t('Ver detalhes e acelerações ativas do Kernel customizado ARK'),'click':L.bind(this.showHardwareModal,this)},[E('span',{},['ARK Kernel']),E('strong',{id:'ex-ark-kernel-top-state'},[hw.ark_kernel&&hw.ark_kernel.accel==='off'?_t('STOCK A/B'):('CUSTOM'+(hw.kernel||this.board.kernel?(' '+String(hw.kernel||this.board.kernel).split('-')[0]):''))]),E('small',{id:'ex-ark-kernel-top-caps'},['—'])]),E('div',{id:'ex-speedify-top',class:'ex-hero-speedify standby',style:'display:none'},[E('span',{},['Speedify']),E('strong',{},['—']),E('small',{},['—'])])])]),E('div',{class:'ex-hero-status'},[E('span',{id:'ex-global-status',class:'ex-pill standby'},[_t('VERIFICANDO')]),E('div',{id:'ex-clock-wrap',class:'ex-clock-wrap',style:'cursor:pointer;display:flex;flex-direction:column;align-items:inherit;gap:2px;margin:2px 0;',title:_t('Ajustar relógio e fuso horário do roteador'),'click':L.bind(this.showNtpModal,this)},[E('span',{id:'ex-date',style:'font-size:0.78rem;font-weight:600;opacity:0.85;letter-spacing:0.02em;'},['--/--/----']),E('strong',{id:'ex-clock',style:'font-size:1.45rem;font-variant-numeric:tabular-nums;line-height:1.15;'},['--:--:--'])]),E('small',{id:'ex-refresh-summary'},[_t('sessão de 12 horas • atualização a cada 3 segundos')]),E('div',{class:'ex-hero-actions'},[opModeButton,gamerSqmButton,languageButton,(!initHeroSat?E('button',{class:'ex-hero-feature-button ex-hero-setup-button','click':L.bind(this.showEzSetup,this)},['Ark - Setup']):null),E('button',{class:'ex-hero-feature-button','click':L.bind(this.showFeatureCenter,this)},[_t('Recursos')])].filter(Boolean))])]),
			E('div',{id:'ex-update-banner-container'}),
			E('div',{id:'ex-doctor-banner',class:'ex-doctor-banner',style:'display:none;'}),
			E('section',{class:'ex-card ex-health-strip'},[
				E('div',{class:'ex-health-head'},[
					E('div',{},[
						E('span',{class:'ex-kicker'},[_t('SAÚDE DO ROTEADOR')]),
						E('small',{},[_t('Ligado há '),E('strong',{id:'ex-uptime'},['—'])])
					]),
					E('div',{style:'display:flex;align-items:center;gap:10px;flex-wrap:wrap;'},[
						E('button',{type:'button',id:'ex-health-telemetry-btn',class:'ex-health-specs-btn',title:_t('Abrir painel dedicado de Telemetria em Tempo Real (Zero-Fork)'),click:L.bind(function(){if(typeof this._stopLifecycleTimers==='function')this._stopLifecycleTimers();window.location.href=(typeof L!=='undefined'&&typeof L.url==='function')?L.url('admin/status/ark-telemetry'):'/cgi-bin/luci/admin/status/ark-telemetry';},this)},[_t('📈 Telemetria')]),
						E('button',{class:'ex-health-specs-btn','click':L.bind(this.showHardwareModal,this),title:_t('Ver especificações técnicas completas do hardware')},[_t('🔍 Especificações')]),
						E('button',{id:'ex-doctor-pill',class:'ex-pill standby ex-doctor-pill-btn','click':L.bind(this.showDoctorModal,this,'diagnosis'),title:_t('Auditoria contínua e autocura do sistema (Ark Doctor)')},[
							E('span',{id:'ex-doctor-pill-icon'},['🩺 ']),
							E('span',{id:'ex-doctor-pill-text'},['Ark Doctor: …'])
						]),
						E('span',{id:'ex-health-status',class:'ex-pill standby'},[_t('VERIFICANDO')])
					])
				]),
				E('div',{class:'ex-health-items'},[
					healthItem('⚡',_t('Processador'),'ex-cpu','ex-cpu-bar','#10b981','ex-cpu-detail',L.bind(this.showHardwareModal,this)),
					healthItem('℃',_t('Temperatura'),'ex-temperature',null,'#f59e0b','ex-temperature-detail',L.bind(this.showThermalModal,this)),
					healthItem('▦',_t('Memória'),'ex-memory','ex-memory-bar','#3b82f6','ex-memory-detail',L.bind(this.showHardwareModal,this)),
					healthItem('▣',_t('Armazenamento'),'ex-storage','ex-storage-bar','#8b5cf6','ex-storage-detail',L.bind(this.showHardwareModal,this)),
					healthItem('⌁',_t('Carga'),'ex-load',null,'#6366f1','ex-load-detail')
				])
			]),
			this.systemPerfCard(data),
			E('div',{class:'ex-grid ex-grid-2'},[metricCard('↓',_t('Download agora'),'ex-download','ex-down-total','#3b82f6'),metricCard('↑',_t('Upload agora'),'ex-upload','ex-up-total','#a855f7')]),
			E('div',{class:'ex-grid ex-grid-2 ex-history-grid'},[historyCard('down',_t('Download ao longo do dia'),'#3b82f6'),historyCard('up',_t('Upload ao longo do dia'),'#a855f7')]),
			E('p',{id:'ex-history-samples',class:'ex-history-caption'},[_t('A primeira amostra aparecerá em até 1 minuto')]),
			isApNode ? '' : (function(){
				const netCfg = values(data.networkConfig);
				const isAutoWanActive = !!(netCfg.autowan && String(netCfg.autowan.enabled) === '1');
				const isWanToLanActive = !!(netCfg.autowan && String(netCfg.autowan.wan_to_lan) === '1');

				const wanToLanSummaryEl = E('small', { id: 'ex-autowan-wan-to-lan-summary', class: 'ex-muted', style: 'display:block; margin-top:2px;' }, [
					isWanToLanActive
						? _t('Ativo • A porta WAN física opera como rede local (LAN) com detecção automática de internet.')
						: _t('Desativado • A porta WAN física opera exclusivamente como entrada de internet principal.')
				]);
				const wanToLanAttrs = { id: 'ex-autowan-wan-to-lan-toggle', type: 'checkbox', 'aria-label': _t('Converter porta WAN em LAN') };
				if (isWanToLanActive) wanToLanAttrs.checked = '';
				const wanToLanInput = E('input', wanToLanAttrs);

				const toggleWanToLan = function(chk) {
					if (!chk.checked) {
						chk.disabled = true;
						wanToLanSummaryEl.textContent = _t('Restaurando porta WAN para modo padrão…');
						fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-wan-to-lan', '0'])
						.then(function(r) {
							checkControlResult(r, _t('Falha ao aplicar configuração de Auto-WAN.'));
							chk.disabled = false;
							chk.checked = false;
							wanToLanSummaryEl.textContent = _t('Desativado • A porta WAN física opera exclusivamente como entrada de internet principal.');
							self.triggerImmediateRefresh(_t('Porta WAN física restaurada para conexão de modem/internet padrão.'), 'info');
						}).catch(function(e) {
							chk.disabled = false;
							chk.checked = true;
							wanToLanSummaryEl.textContent = _t('Ativo • A porta WAN física opera como rede local (LAN) com detecção automática de internet.');
							ui.addNotification(null, E('p', {}, [e.message]), 'danger');
						});
						return;
					}

					chk.checked = false;
					chk.disabled = true;

					fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-can-convert-wan'])
					.then(function(res) {
						chk.disabled = false;
						let diag = {};
						try { diag = JSON.parse(res.stdout || '{}'); } catch(e){}

						const warningItems = [
							E('li', {}, [_t('A porta WAN física será adicionada à rede local (LAN), podendo ser usada para conectar computadores, TVs ou switches.')]),
							E('li', {}, [_t('O Piloto Automático (Auto-WAN) passará a monitorar a porta WAN: se um cabo com sinal de internet (DHCP) for inserido nela, ela voltará a ser WAN dinamicamente.')]),
							E('li', {}, [_t('Se a sua internet principal estiver nesta porta e for via DHCP, o Auto-WAN continuará detectando-a. Caso use PPPoE, configure-a como WAN antes de conectar.')])
						];

						if (diag.carrier && !diag.has_other_wan) {
							warningItems.unshift(E('li', { style: 'color: #f59e0b; font-weight: bold;' }, [
								_t('⚠️ Detectamos cabo conectado na porta WAN no momento. Certifique-se de que possui acesso via Wi-Fi ou outra porta LAN.')
							]));
						}

						const modalBody = [
							E('div', { class: 'alert-message warning', style: 'margin-bottom: 14px; font-size: 12.5px; line-height: 1.55;' }, [
								E('strong', { style: 'display:block; margin-bottom:8px; font-size:13.5px;' }, [_t('Converter porta WAN física em LAN (Auto-Sensing)?')]),
								E('ul', { style: 'margin: 0; padding-left: 18px;' }, warningItems)
							]),
							E('div', { style: 'display:flex; justify-content:flex-end; gap:10px; margin-top:16px;' }, [
								E('button', {
									class: 'btn cbi-button cbi-button-neutral',
									'click': function() { ui.hideModal(); }
								}, [_t('Cancelar')]),
								E('button', {
									class: 'btn cbi-button cbi-button-positive',
									style: 'font-weight:bold;',
									'click': function(ev) {
										const cBtn = ev && ev.currentTarget;
										if (cBtn && cBtn.disabled) return;
										if (cBtn) cBtn.disabled = true;
										ui.hideModal();
										chk.disabled = true;
										wanToLanSummaryEl.textContent = _t('Convertendo porta WAN em LAN…');
										fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-wan-to-lan', '1'])
										.then(function(r) {
											checkControlResult(r, _t('Falha ao aplicar configuração de Auto-WAN.'));
											chk.disabled = false;
											chk.checked = true;
											wanToLanSummaryEl.textContent = _t('Ativo • A porta WAN física opera como rede local (LAN) com detecção automática de internet.');
											self.triggerImmediateRefresh(_t('Porta WAN física convertida com sucesso em rede local (LAN)!'), 'success');
										}).catch(function(e) {
											chk.disabled = false;
											chk.checked = false;
											wanToLanSummaryEl.textContent = _t('Desativado • A porta WAN física opera exclusivamente como entrada de internet principal.');
											ui.addNotification(null, E('p', {}, [e.message]), 'danger');
										});
									}
								}, [_t('Confirmar e Converter')])
							])
						];

						ui.showModal(_t('Converter porta WAN em LAN?'), modalBody);
					}).catch(function(e) {
						chk.disabled = false;
						ui.addNotification(null, E('p', {}, [_t('Falha ao verificar status da porta WAN: %s').replace('%s', _t(e.message))]), 'danger');
					});
				};

				wanToLanInput.addEventListener('change', function(ev) {
					toggleWanToLan(ev.currentTarget);
				});

				const toggleAutoWan = function(chk, summaryEl, pillEl) {
					if (!chk.checked) {
						chk.disabled = true;
						if (summaryEl) summaryEl.textContent = _t('Desativando Auto-WAN…');
						fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-toggle', '0'])
						.then(function(r) {
							checkControlResult(r, _t('Falha ao aplicar configuração de Auto-WAN.'));
							chk.disabled = false;
							if (summaryEl) summaryEl.textContent = _t('Desativado • As portas físicas permanecem fixas conforme a topologia padrão.');
							if (pillEl) { pillEl.className = 'ex-pill standby'; pillEl.textContent = _t('STANDBY'); }
							if (policyBox) policyBox.style.display = 'none';
							if (wanToLanInput) wanToLanInput.checked = false;
							wanToLanSummaryEl.textContent = _t('Desativado • A porta WAN física opera exclusivamente como entrada de internet principal.');
							const mwanToggle = document.getElementById('ex-mwan-toggle');
							if (mwanToggle) { mwanToggle.disabled = false; mwanToggle.title = ''; }
							const mwanDesc = document.getElementById('ex-mwan-toggle-desc');
							if (mwanDesc) mwanDesc.textContent = _t('Liga failover/balanceamento sem alterar o modo escolhido.');
							const mwanState = document.getElementById('ex-mwan-toggle-state');
							if (mwanState) mwanState.textContent = (mwanToggle && mwanToggle.checked) ? _t('LIGADO') : _t('DESLIGADO');
							self.triggerImmediateRefresh(_t('Piloto Automático (Auto-WAN) desativado. Porta WAN restaurada e Failover garantido.'), 'info');
						}).catch(function(e) {
							chk.disabled = false;
							chk.checked = true;
							if (summaryEl) summaryEl.textContent = _t('Ativo • Portas vagas monitoradas para detecção inteligente de novas conexões.');
							ui.addNotification(null, E('p', {}, [e.message]), 'danger');
						});
						return;
					}

					chk.checked = false;

					const modalBody = [
						E('div', { class: 'alert-message warning', style: 'margin-bottom: 14px; font-size: 12.5px; line-height: 1.55;' }, [
							E('strong', { style: 'display:block; margin-bottom:8px; font-size:13.5px;' }, [_t('⚠️ Importante: Entenda como o Auto-WAN opera')]),
							E('ul', { style: 'margin: 0; padding-left: 18px;' }, [
								E('li', {}, [_t('Ao ativar, o roteador passará a monitorar continuamente a inserção de novos cabos nas portas de rede livres.')]),
								E('li', {}, [_t('Ao detectar um cabo recém-espetado, ele envia uma sondagem DHCP. Se receber resposta de internet/modem, a porta será promovida automaticamente para WAN (Load Balance ou Failover).')]),
								E('li', {}, [_t('Se for um PC, TV ou console de jogos (sem DHCP upstream), a porta continuará funcionando normalmente na rede local (LAN).')]),
								E('li', {}, [_t('Atenção a modems em Modo Bridge (PPPoE): eles não fornecem IP por DHCP. Se sua internet exigir usuário e senha, configure a WAN manualmente na barra abaixo.')]),
								E('li', {}, [_t('Garantia Salva-Vidas (Fail-Safe Inteligente): Todas as portas (inclusive a Porta 1) são inteligentes e podem virar WAN. Porém, se o Wi-Fi estiver desligado e nenhuma outra porta tiver conexão local ativa, o sistema protege a última porta conectada para garantir que você nunca perca o acesso ao painel.')])
							])
						]),
						E('div', { style: 'display:flex; justify-content:flex-end; gap:10px; margin-top:16px;' }, [
							E('button', {
								class: 'btn cbi-button cbi-button-neutral',
								'click': function() { ui.hideModal(); }
							}, [_t('Cancelar')]),
							E('button', {
								class: 'btn cbi-button cbi-button-positive',
								style: 'font-weight:bold;',
								'click': function(ev) {
									const cBtn = ev && ev.currentTarget;
									if (cBtn && cBtn.disabled) return;
									if (cBtn) cBtn.disabled = true;
									ui.hideModal();
									chk.disabled = true;
									if (summaryEl) summaryEl.textContent = _t('Ativando Auto-WAN…');
									fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-toggle', '1'])
									.then(function(r) {
										checkControlResult(r, _t('Falha ao aplicar configuração de Auto-WAN.'));
										chk.disabled = false;
										chk.checked = true;
										if (summaryEl) summaryEl.textContent = _t('Ativo • Portas vagas monitoradas para detecção inteligente de novas conexões.');
										if (pillEl) { pillEl.className = 'ex-pill online'; pillEl.textContent = _t('VIGILÂNCIA ATIVA'); }
										if (policyBox) policyBox.style.display = 'block';
										const mwanToggle = document.getElementById('ex-mwan-toggle');
										if (mwanToggle) {
											mwanToggle.checked = true;
											mwanToggle.disabled = true;
											mwanToggle.title = _t('Gerenciado pelo Piloto Automático Auto-WAN. Para controle manual, desative o Auto-WAN.');
										}
										const mwanDesc = document.getElementById('ex-mwan-toggle-desc');
										if (mwanDesc) mwanDesc.textContent = _t('Gerenciado dinamicamente pelo Piloto Automático de Portas conforme cabos de internet são inseridos ou removidos.');
										const mwanState = document.getElementById('ex-mwan-toggle-state');
										if (mwanState) mwanState.textContent = _t('PILOTO AUTOMÁTICO');
										setPill('ex-mwan-status', 'online', _t('PILOTO AUTOMÁTICO'));
										ui.addNotification(null, E('p', {}, [_t('Piloto Automático (Auto-WAN) ativado com sucesso!')]), 'success');
									}).catch(function(e) {
										chk.disabled = false;
										chk.checked = false;
										if (summaryEl) summaryEl.textContent = _t('Desativado • As portas físicas permanecem fixas conforme a topologia padrão.');
										ui.addNotification(null, E('p', {}, [e.message]), 'danger');
									});
								}
							}, [_t('Entendi, Ativar Auto-WAN')])
						])
					];

					ui.showModal(_t('Ativar Piloto Automático de Portas (Auto-WAN)?'), modalBody);
				};

				const currentPolicy = (netCfg.autowan && netCfg.autowan.policy) || 'balanced';
				const setAutoWanPolicy = function(pol) {
					const btnBal = document.getElementById('ex-autowan-pol-balanced');
					const btnFail = document.getElementById('ex-autowan-pol-failover');
					if (btnBal) btnBal.disabled = true;
					if (btnFail) btnFail.disabled = true;
					fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-policy-set', pol])
					.then(function(r) {
						checkControlResult(r, _t('Falha ao aplicar configuração de Auto-WAN.'));
						if (btnBal) {
							btnBal.disabled = false;
							btnBal.className = 'btn cbi-button ' + (pol === 'balanced' ? 'cbi-button-positive' : 'cbi-button-neutral');
						}
						if (btnFail) {
							btnFail.disabled = false;
							btnFail.className = 'btn cbi-button ' + (pol === 'failover' ? 'cbi-button-positive' : 'cbi-button-neutral');
						}
						text('ex-mwan-mode', pol === 'balanced' ? _t('Balanceamento Inteligente (Auto-WAN)') : _t('Failover Automático (Auto-WAN)'));
						ui.addNotification(null, E('p', {}, [
							pol === 'balanced'
								? _t('Multi-WAN configurado para Balanceamento (tráfego distribuído entre conexões).')
								: _t('Multi-WAN configurado para Failover (WAN1 prioritária e as demais como reserva).')
						]), 'info');
					}).catch(function(e) {
						if (btnBal) btnBal.disabled = false;
						if (btnFail) btnFail.disabled = false;
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					});
				};

				const pillEl = E('span',{class:'ex-pill ' + (isAutoWanActive ? 'online' : 'standby')},[isAutoWanActive ? _t('VIGILÂNCIA ATIVA') : _t('STANDBY')]);
				const summaryEl = E('small',{id:'ex-autowan-mode-summary',class:'ex-muted'},[
					isAutoWanActive
						? _t('Ativo • Portas vagas monitoradas para detecção inteligente de novas conexões.')
						: _t('Desativado • As portas físicas permanecem fixas conforme a topologia padrão.')
				]);

				const policyBox = E('div', {
					id: 'ex-autowan-policy-box',
					style: 'display:' + (isAutoWanActive ? 'block' : 'none') + '; margin-top: 14px; padding-top: 12px; border-top: 1px solid rgba(255,255,255,0.08);'
				}, [
					E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-bottom:8px;' }, [
						E('div', {}, [
							E('strong', { style: 'font-size:13px;' }, [_t('Comportamento Multi-WAN automático')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Quando houver 2 ou mais conexões de internet ativas detectadas.')])
						])
					]),
					E('div', { style: 'display:flex; gap:10px; flex-wrap:wrap;' }, [
						E('button', {
							id: 'ex-autowan-pol-balanced',
							type: 'button',
							class: 'btn cbi-button ' + (currentPolicy === 'balanced' ? 'cbi-button-positive' : 'cbi-button-neutral'),
							style: 'flex:1; min-width:160px; font-weight:600;',
							click: function() { setAutoWanPolicy('balanced'); }
						}, [_t('⚡ Balancear Carga (Soma/Distribuição)')]),
						E('button', {
							id: 'ex-autowan-pol-failover',
							type: 'button',
							class: 'btn cbi-button ' + (currentPolicy === 'failover' ? 'cbi-button-positive' : 'cbi-button-neutral'),
							style: 'flex:1; min-width:160px; font-weight:600;',
							click: function() { setAutoWanPolicy('failover'); }
						}, [_t('🛡️ Failover Inteligente (Backup)')])
					]),
					E('div', {
						class: 'ex-channel-mode-control',
						style: 'margin-top: 16px; padding-top: 14px; border-top: 1px solid rgba(255,255,255,0.06);'
					}, [
						E('div', {}, [
							E('strong', {}, [_t('Converter porta WAN em LAN (Auto-Sensing Total)')]),
							wanToLanSummaryEl
						]),
						E('label', { class: 'ex-switch' }, [
							wanToLanInput,
							E('span', { class: 'ex-switch-slider' })
						])
					])
				]);

				const inpAttrs = { id:'ex-autowan-toggle', type:'checkbox', 'aria-label':_t('Piloto Automático Auto-WAN') };
				if (isAutoWanActive) inpAttrs.checked = '';
				const chkInput = E('input', inpAttrs);
				chkInput.addEventListener('change', function(ev) {
					toggleAutoWan(ev.currentTarget, summaryEl, pillEl);
				});

				return E('section',{class:'ex-card ex-autowan-card', style:'margin-bottom: 20px;'},[
					E('div',{class:'ex-card-title'},[
						E('div',{},[
							E('span',{class:'ex-kicker'},[_t('CONECTIVIDADE FÍSICA')]),
							E('h3',{},[_t('Portas e Auto-WAN')])
						]),
						pillEl
					]),
					E('p',{class:'ex-muted', style:'margin: 6px 0 12px; line-height: 1.45; font-size: 13px;'},[
						_t('O sistema analisa os cabos conectados nas portas Ethernet. Se uma porta receber sinal de internet/modem (DHCP), ela é automaticamente configurada como WAN adicional para Multi-WAN. Se for um computador, videogame ou TV, opera normalmente como rede local (LAN).')
					]),
					E('div',{class:'ex-channel-mode-control'},[
						E('div',{},[
							E('strong',{},[_t('Piloto Automático de Portas (Auto-WAN)')]),
							summaryEl
						]),
						E('label',{class:'ex-switch'},[
							chkInput,
							E('span',{class:'ex-switch-slider'})
						])
					]),
					policyBox
				]);
			})(),
			starlinkSection || '',
			isSatelliteOrAp(data) ? E('div', {
				class: 'alert-message info',
				style: 'margin-bottom: 14px; display: flex; align-items: center; gap: 12px; border-left: 4px solid ' + (isHub ? '#10b981' : 'var(--ex-primary)') + ';'
			}, [
				E('span', { style: 'font-size: 22px;' }, [isHub ? '🔀' : '🛡️']),
				E('div', {}, [
					E('strong', { style: 'display: block; font-size: 13.5px; margin-bottom: 2px;' }, [isHub ? _t('Modo HUB (Switch Gigabit L2 & Wi-Fi Livre)') : _t('Modo Ponto de Acesso (AP)')]),
					E('span', { class: 'ex-muted', style: 'font-size: 12px; line-height: 1.4;' }, [
						isHub
							? _t('Este aparelho opera como HUB / Switch Gigabit L2 puro otimizado, com todas as portas unidas em ponte e Wi-Fi opcional sob seu controle.')
							: _t('Este nó opera como extensor em ponte transparente. O tráfego de saída, Multi-WAN e controle de Bufferbloat (SQM) são centralizados no Roteador Mestre.')
					])
				])
			]) : '',
			isApNode ? E('div', { class: 'ex-grid ex-grid-2' }, [apUplinkCard]) : E('div', { class: 'ex-grid ex-grid-2' }, wanCards),
			isApNode ? '' : this.natCard(),
			(function(){
				const connectedWansInitial = activeWans.filter(function(w){
					const live = iface(data.interfaces, w.iface);
					return live && live.up;
				});
				let initialMwanModeLabel = _t('Failover WAN1 → WAN2');
				let initialMwanPillClass = mwanRunning ? 'online' : (mwanPaused ? 'standby' : 'offline');
				let initialMwanPillText = mwanPaused ? _t('PAUSADO') : (mwanRunning ? _t('ATIVO') : _t('DESLIGADO'));
				let initialMwanToggleState = mwanPaused ? _t('PAUSADO PELO SPEEDIFY') : (mwanRunning ? _t('LIGADO') : _t('DESLIGADO'));
				let initialMwanToggleDesc = mwanPaused ? _t('Pausado automaticamente enquanto o Speedify controla as rotas.') : _t('Liga failover/balanceamento sem alterar o modo escolhido.');

				const isSatNode = isSatelliteOrAp(data);
				if (isSatNode) {
					initialMwanModeLabel = _t('Modo Ponto de Acesso (Bridge)');
					initialMwanPillClass = 'standby';
					initialMwanPillText = _t('MESTRE GERENCIA');
					initialMwanToggleState = _t('INATIVO EM MODO AP');
					initialMwanToggleDesc = _t('Este roteador atua como extensor de rede (bridge transparente). O balanceamento e failover de internet operam exclusivamente no Roteador Mestre.');
					mwanInput.disabled = true;
					mwanInput.checked = false;
					mwanInput.title = _t('Multi-WAN desativado em nós em Modo Ponto de Acesso (AP).');
				} else if (!hasMultipleWans) {
					initialMwanModeLabel = _t('Link Único (Single-WAN)');
					initialMwanPillClass = 'standby';
					initialMwanPillText = _t('DESATIVADO');
					initialMwanToggleState = _t('INDISPONÍVEL (1 WAN)');
					initialMwanToggleDesc = _t('O balanceamento e failover requerem pelo menos 2 conexões WAN ativas para operar. Com apenas 1 link, todo o tráfego flui normalmente por ele.');
				} else if (isAutoWanActiveGlobal) {
					if (connectedWansInitial.length >= 2) {
						initialMwanModeLabel = ((netCfgValues.autowan && netCfgValues.autowan.policy === 'failover')
							? _t('Failover Automático (Auto-WAN) • %s Links')
							: _t('Balanceamento Inteligente (Auto-WAN) • %s Links')).replace('%s', connectedWansInitial.length);
						initialMwanPillClass = mwanRunning ? 'online' : 'standby';
						initialMwanPillText = mwanRunning ? _t('MULTI-WAN ATIVO (%s)').replace('%s', connectedWansInitial.length) : _t('SINCRONIZANDO');
						initialMwanToggleState = mwanRunning ? _t('ATIVO (%s LINKS)').replace('%s', connectedWansInitial.length) : _t('SINCRONIZANDO');
						initialMwanToggleDesc = _t('Multi-WAN em operação distribuindo tráfego dinamicamente entre as portas conectadas (%s).').replace('%s', connectedWansInitial.map(function(w){return w.label;}).join(', '));
					} else if (connectedWansInitial.length === 1) {
						initialMwanModeLabel = _t('Modo Single-WAN (%s via DHCP)').replace('%s', connectedWansInitial[0].label);
						initialMwanPillClass = 'standby';
						initialMwanPillText = _t('SINGLE-WAN');
						initialMwanToggleState = _t('STANDBY (1 LINK)');
						initialMwanToggleDesc = _t('Operando com 1 cabo de internet (%s). Balanceamento pausado para economizar RAM/CPU. Ativará automaticamente ao plugar um 2º cabo.').replace('%s', connectedWansInitial[0].label);
					} else {
						initialMwanModeLabel = _t('Piloto Automático (Auto-WAN)');
						initialMwanPillClass = 'offline';
						initialMwanPillText = _t('SEM CABO');
						initialMwanToggleState = _t('AGUARDANDO CABO');
						initialMwanToggleDesc = _t('Nenhum cabo de modem detectado com sinal DHCP. Conecte um cabo de internet em qualquer porta para iniciar.');
					}
				}

				const isMwanActive = !isSatNode && hasMultipleWans && (initialMwanPillClass === 'online' || mwanRunning);
				const mwanPill = E('span',{id:'ex-mwan-status',class:'ex-pill ' + initialMwanPillClass},[initialMwanPillText]);
				const mwanTitleActions = E('div', { class: 'ex-card-title-actions' }, [
					mwanPill
				]);
				const mwanTitle = E('div',{class:'ex-card-title'},[
					E('div',{},[
						E('span',{class:'ex-kicker'},['MULTI‑WAN']),
						E('h3',{},[_t('Modo atual: '),E('span',{id:'ex-mwan-mode'},[initialMwanModeLabel])])
					]),
					mwanTitleActions
				]);
				const mwanBody = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, [
						isSatNode ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 12px; line-height: 1.45;' }, [
							E('strong', { style: 'display: block; margin-bottom: 3px;' }, [_t('🛡️ Multi-WAN Gerenciado no Mestre')]),
							_t('O balanceamento e failover de conexões de internet pertencem ao Roteador Mestre (Gateway). Em nós em Modo Ponto de Acesso (AP), todo o tráfego é encaminhado diretamente via enlace local.')
						]) : '',
						E('div',{class:'ex-qos-toggle-row ex-mwan-toggle-row'},[
							E('div',{},[
								E('strong',{},[_t('Serviço Multi-WAN')]),
								E('small',{id:'ex-mwan-toggle-desc',class:'ex-muted'},[initialMwanToggleDesc])
							]),
							E('div',{class:'ex-device-switch-control'},[
								E('strong',{id:'ex-mwan-toggle-state',class:'ex-device-switch-state'},[initialMwanToggleState]),
								E('label',{class:'ex-switch'},[mwanInput,E('span',{class:'ex-switch-slider'})])
							])
						]),
						E('details',{class:'ex-mwan-editor'},[
							E('summary',{},[_t('Editar modo do Multi‑WAN')]),
							E('div',{class:'ex-mwan-editor-body'},[
								E('p',{class:'ex-muted'},[activeWans.length>=2?_t('Escolha um modo abaixo. Depois do clique, ainda será necessário confirmar antes que qualquer alteração seja aplicada.'):_t('Quando houver 2 ou mais conexões WAN ativas, você poderá alternar entre Failover e Balanceamento.')]),
								E('div',{class:'ex-mode-grid'},mwanModeButtons),
								E('small',{class:'ex-muted'},[_t('Balanceamento distribui conexões entre os links; não soma a velocidade de um único envio.')])
							])
						]),
						self.renderMwanRulesSection(data)
					])
				]);
				const mwanCard = E('section',{class:'ex-card ex-mwan-control'},[
					mwanTitle,
					mwanBody
				]);
				const mwanAccordion = setupCardAccordion({
					id: 'multiwan',
					cardEl: mwanCard,
					titleEl: mwanTitle,
					bodyEl: mwanBody,
					isActive: isMwanActive
				});
				mwanTitleActions.appendChild(mwanAccordion.expandBtn);
				return mwanCard;
			})(),
			this.netwatchCard(data),
			(function(){
				const isSatNode = isSatelliteOrAp(data);
				const sqmVals = values(data.sqm);
				const isSqmActive = !isSatNode && qosWanProfiles.some(function(profile){
					return !!(sqmVals[profile.section] && sqmVals[profile.section].enabled === '1');
				});
				const isHfscEngineInit = !isSatNode && (qosWanProfiles.some(function(profile){
					const q = sqmVals[profile.section];
					return !!(q && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos'));
				}) || !!(self.arkSqmAuditCache && self.arkSqmAuditCache.sqm_engine === 'hfsc_fq_codel'));
				const sqmPill = E('span',{id:'ex-qos-status',class:'ex-pill ' + (isSatNode ? 'standby' : (isSqmActive ? 'online' : 'standby'))},[isSatNode ? _t('MESTRE GERENCIA') : (isSqmActive ? (isHfscEngineInit ? _t('ATIVO • HFSC + FQ-CoDel') : _t('ATIVO • CAKE')) : _t('DESLIGADO'))]);
				const sqmTitleActions = E('div', { class: 'ex-card-title-actions' }, [
					sqmPill
				]);
				const sqmTitle = E('div',{class:'ex-card-title'},[
					E('div',{},[E('span',{class:'ex-kicker'},[_t('CONTROLE DE FILAS & LATÊNCIA')]),E('h3',{id:'ex-qos-card-heading'},[isHfscEngineInit ? _t('SQM / QoS (HFSC + FQ-CoDel Turbo)') : _t('SQM / QoS (CAKE Layer Cake)')]),E('small',{class:'ex-muted',style:'display:block;margin-top:2px;font-size:0.78rem;'},[isSqmActive ? _t('Filas ativas. Ajuste velocidades ou motor de QoS abaixo.') : _t('Defina a velocidade do seu plano de internet para eliminar o bufferbloat.')])]),
					sqmTitleActions
				]);
				const sqmToggleInput = E('input',{id:'ex-qos-toggle',type:'checkbox','change':L.bind(function(ev){self.toggleSqm(ev.currentTarget);},self)});
				const isWaveformAplusInit = !isSatNode && !qosWanProfiles.some(function(profile){
					return !!(sqmVals[profile.section] && sqmVals[profile.section].waveform_aplus === '0');
				});
				const eqValsInit = values(data.equipeDashboardConfig);
				const isGamingPortsInit = !isSatNode && !qosWanProfiles.some(function(profile){
					return !!(sqmVals[profile.section] && sqmVals[profile.section].gaming_ports === '0');
				}) && !((eqValsInit.settings && eqValsInit.settings.sqm_gaming_ports === '0'));
				const isPacketSteeringInit = !isSatNode && !qosWanProfiles.some(function(profile){
					return !!(sqmVals[profile.section] && sqmVals[profile.section].packet_steering === '0');
				}) && !((eqValsInit.settings && eqValsInit.settings.sqm_packet_steering === '0'));
				const ipv6ModeInit = (eqValsInit.ipv6 && eqValsInit.ipv6.mode) || '';
				const waveformToggleInput = E('input',{id:'ex-qos-waveform-aplus-toggle',type:'checkbox','change':L.bind(function(ev){self.toggleWaveformAplus(ev.currentTarget);},self)});
				waveformToggleInput.checked = isWaveformAplusInit;
				const gamingPortsToggleInput = E('input',{id:'ex-qos-gaming-ports-toggle',type:'checkbox','change':L.bind(function(ev){self.toggleGamingPorts(ev.currentTarget);},self)});
				gamingPortsToggleInput.checked = isGamingPortsInit;
				const packetSteeringToggleInput = E('input',{id:'ex-qos-packet-steering-toggle',type:'checkbox','change':L.bind(function(ev){self.togglePacketSteering(ev.currentTarget);},self)});
				packetSteeringToggleInput.checked = isPacketSteeringInit;
				if (isSatNode) {
					sqmToggleInput.disabled = true;
					sqmToggleInput.checked = false;
					sqmToggleInput.title = _t('SQM / CAKE é exclusivo do Roteador Mestre em Modo Ponto de Acesso (AP).');
					waveformToggleInput.disabled = true;
					waveformToggleInput.checked = false;
					gamingPortsToggleInput.disabled = true;
					gamingPortsToggleInput.checked = false;
					packetSteeringToggleInput.disabled = true;
					packetSteeringToggleInput.checked = false;
				}
				const sqmBody = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, [
						isSatNode ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 12px; line-height: 1.45;' }, [
							E('strong', { style: 'display: block; margin-bottom: 3px;' }, [_t('🛡️ Fila Exclusiva do Roteador Mestre')]),
							_t('O controle de Bufferbloat (SQM / CAKE) atua exclusivamente na porta de internet (WAN) do Roteador Mestre (Gateway). Em nós em Modo Ponto de Acesso (AP), todo o tráfego passa em ponte direta (L2) para não limitar nem degradar a velocidade local do Wi-Fi.')
						]) : '',
						!isSatNode ? E('div', {
							id: 'ex-qos-clat-warning',
							style: 'display: ' + (ipv6ModeInit === 'ipv6_clat' ? 'flex' : 'none') + '; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px; margin-bottom: 12px; padding: 12px 14px; border-radius: 12px; background: rgba(245, 158, 11, 0.14); border: 1px solid rgba(245, 158, 11, 0.45); color: var(--ex-ink, inherit); font-size: 12.5px; line-height: 1.45;'
						}, [
							E('div', { style: 'flex: 1 1 260px;' }, [
								E('strong', { style: 'display: block; color: var(--ex-warn-ink, #d97706); margin-bottom: 2px;' }, [_t('⚠️ Conflito Detectado: Modo 6 IPv6 (Túnel 464XLAT / Cloudflare) Ativo')]),
								_t('O túnel virtual ark_clat6 encapsula o tráfego IPv4 por fora do Ingress do SQM e adiciona ~25 ms de latência base. Para Nota A+ real (+0 ms Download/Upload), utilize o Modo 2 (Pilha Dupla Global).')
							]),
							E('button', {
								type: 'button',
								class: 'btn cbi-button cbi-button-action ex-mini-button',
								style: 'font-weight: 700; white-space: nowrap;',
								click: L.bind(function(ev) {
									self.applyIpv6Mode('dual_stack', ev && ev.currentTarget);
								}, self)
							}, [_t('⚡ Mudar para Modo 2 (Pilha Dupla)')])
						]) : '',
						E('div',{class:'ex-qos-toggle-row'},[
							E('div',{style:'min-width:0;flex:1 1 240px;'},[
								E('div',{style:'display:flex;align-items:center;flex-wrap:wrap;gap:8px;margin-bottom:3px;'},[
									E('strong',{},[_t('🎮 Modo Gamer SQM (Controle de Filas)')]),
									E('span',{id:'ex-qos-gamer-badge',class:'ex-qos-gamer-pill ' + (initSqmOn?'is-active':'is-off')},[isSatNode?_t('MESTRE GERENCIA'):(initSqmOn?_t('🟢 MODO GAMER ATIVO'):_t('⚡ HARDWARE NATIVO (PAUSADO)'))])
								]),
								E('small',{class:'ex-muted',style:'display:block;line-height:1.4;'},[isSatNode ? _t('Desativado e gerenciado centralmente pelo Roteador Mestre') : _t('Mesmo comando do atalho do topo: liga o SQM configurado abaixo ou pausa restaurando o Fastpath/PPE nativo.')])
							]),
							E('div',{class:'ex-qos-unified-actions'},[
								E('div',{class:'ex-device-switch-control'},[
									E('strong',{id:'ex-qos-toggle-state',class:'ex-device-switch-state'},[isSatNode ? _t('MESTRE GERENCIA') : '—']),
									E('label',{class:'ex-switch'},[sqmToggleInput,E('span',{class:'ex-switch-slider'})])
								]),
								(!isSatNode && initSqmInstalled) ? E('button', {
									type: 'button',
									class: 'ex-plc-btn remove',
									title: _t('Desativar com segurança, reverter regras e desinstalar pacote do roteador'),
									click: function(ev) {
										ev.stopPropagation();
										self.removeFeature('sqm');
									}
								}, [_t('🗑️ Remover')]) : ''
							])
						]),
						!isSatNode ? E('div', {
							id: 'ex-qos-engine-selector-box',
							style: 'margin: 12px 0; padding: 14px 16px; border-radius: 12px; background: var(--ex-surface, rgba(127, 127, 127, 0.08)); border: 1px solid rgba(127, 127, 127, 0.24);'
						}, [
							E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 12px;' }, [
								E('strong', { style: 'font-size: 13.5px; color: var(--ex-ink, inherit);' }, [_t('⚙️ Motor de QoS (Escolha entre as 2 Opções):')]),
								E('span', {
									id: 'ex-qos-engine-active-pill',
									style: 'font-size: 11.5px; font-weight: 800; padding: 4px 10px; border-radius: 999px; white-space: nowrap; background: ' + (isHfscEngineInit ? 'rgba(56, 189, 248, 0.18)' : 'rgba(16, 185, 129, 0.18)') + '; color: ' + (isHfscEngineInit ? '#0284c7' : '#059669') + '; border: 1px solid ' + (isHfscEngineInit ? 'rgba(56, 189, 248, 0.45)' : 'rgba(16, 185, 129, 0.45)') + ';'
								}, [isHfscEngineInit ? _t('✅ MODELO ATIVO: HFSC + FQ-CoDel Turbo') : _t('✅ MODELO ATIVO: CAKE (Layer Cake)')])
							]),
							E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 12px;' }, [
								E('div', {
									role: 'button',
									tabindex: '0',
									id: 'ex-qos-engine-btn-cake',
									style: 'display: flex; flex-direction: column; justify-content: space-between; gap: 8px; text-align: left; padding: 14px 16px; border-radius: 12px; cursor: pointer; color: var(--ex-ink, inherit); transition: all .18s ease; background: ' + (!isHfscEngineInit ? 'linear-gradient(135deg, rgba(16, 185, 129, 0.16), rgba(6, 78, 59, 0.12))' : 'var(--ex-surface, rgba(127, 127, 127, 0.06))') + '; border: ' + (!isHfscEngineInit ? '2px solid #10b981' : '1px solid rgba(127, 127, 127, 0.24)') + '; box-shadow: ' + (!isHfscEngineInit ? '0 0 18px rgba(16, 185, 129, 0.18)' : 'none') + ';',
									click: L.bind(function() { self.selectSqmEngine('cake'); }, self)
								}, [
									E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: nowrap;' }, [
										E('strong', { style: 'font-size: 13.5px; font-weight: 700; color: #10b981; white-space: nowrap;' }, [_t('🛡️ Opção 1: CAKE (Layer Cake)')]),
										E('span', {
											id: 'ex-qos-engine-state-cake',
											style: !isHfscEngineInit
												? 'font-size: 10.5px; font-weight: 800; padding: 3px 9px; border-radius: 999px; white-space: nowrap; background: #10b981; color: #052e16;'
												: 'font-size: 10.5px; font-weight: 600; padding: 3px 9px; border-radius: 999px; white-space: nowrap; background: rgba(127, 127, 127, 0.14); color: var(--ex-muted, inherit);'
										}, [!isHfscEngineInit ? _t('● ATIVO AGORA') : _t('○ Ativar')])
									]),
									E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px;' }, [
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.14); color: #10b981; border: 1px solid rgba(16, 185, 129, 0.30);' }, [_t('👥 Isolamento Justo por IP')]),
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.10); color: #10b981; border: 1px solid rgba(16, 185, 129, 0.25);' }, [_t('📊 4 Filas DiffServ')]),
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.10); color: #10b981; border: 1px solid rgba(16, 185, 129, 0.25);' }, [_t('👨‍👩‍👧‍👦 Ideal Residências')])
									]),
									E('div', { style: 'font-size: 12px; line-height: 1.45; color: var(--ex-ink, inherit);' }, [
										_t('Divide a internet cirurgicamente por aparelho da casa (dual-srchost / dual-dsthost), impedindo que um streaming 4K ou download puxe toda a banda. '),
										E('strong', { style: 'color: #10b981;' }, [_t('Recomendado para casas com muitos usuários e dezenas de aparelhos em conexões de até ~700–800 Mbps.')])
									])
								]),
								E('div', {
									role: 'button',
									tabindex: '0',
									id: 'ex-qos-engine-btn-hfsc',
									style: 'display: flex; flex-direction: column; justify-content: space-between; gap: 8px; text-align: left; padding: 14px 16px; border-radius: 12px; cursor: pointer; color: var(--ex-ink, inherit); transition: all .18s ease; background: ' + (isHfscEngineInit ? 'linear-gradient(135deg, rgba(56, 189, 248, 0.16), rgba(12, 74, 110, 0.14))' : 'var(--ex-surface, rgba(127, 127, 127, 0.06))') + '; border: ' + (isHfscEngineInit ? '2px solid #38bdf8' : '1px solid rgba(127, 127, 127, 0.24)') + '; box-shadow: ' + (isHfscEngineInit ? '0 0 18px rgba(56, 189, 248, 0.18)' : 'none') + ';',
									click: L.bind(function() { self.selectSqmEngine('hfsc_fq_codel'); }, self)
								}, [
									E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 6px; flex-wrap: nowrap;' }, [
										E('strong', { style: 'font-size: 13.5px; font-weight: 700; color: #0ea5e9; white-space: nowrap;' }, [_t('🚀 Opção 2: HFSC + FQ-CoDel Turbo')]),
										E('span', {
											id: 'ex-qos-engine-state-hfsc',
											style: isHfscEngineInit
												? 'font-size: 10.5px; font-weight: 800; padding: 3px 9px; border-radius: 999px; white-space: nowrap; background: #38bdf8; color: #082f49;'
												: 'font-size: 10.5px; font-weight: 600; padding: 3px 9px; border-radius: 999px; white-space: nowrap; background: rgba(127, 127, 127, 0.14); color: var(--ex-muted, inherit);'
										}, [isHfscEngineInit ? _t('● ATIVO AGORA') : _t('○ Ativar')])
									]),
									E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px;' }, [
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(56, 189, 248, 0.16); color: #0284c7; border: 1px solid rgba(56, 189, 248, 0.32);' }, [_t('🎮 Curva Gamer < 1 ms')]),
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(56, 189, 248, 0.10); color: #0284c7; border: 1px solid rgba(56, 189, 248, 0.25);' }, ['⚡ -40% CPU']),
										E('span', { style: 'white-space: nowrap; font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 6px; background: rgba(245, 158, 11, 0.18); color: #d97706; border: 1px solid rgba(245, 158, 11, 0.40);' }, [_t('🔥 Essencial ≥ 800M / 1 Gbps')])
									]),
									E('div', { style: 'font-size: 12px; line-height: 1.45; color: var(--ex-ink, inherit);' }, [
										_t('Reserva canal em Tempo Real (< 1 ms) para Jogos, VoIP e Ping com zero descarte, e usa FQ-CoDel Turbo (quantum 1514). '),
										E('strong', { style: 'color: #d97706;' }, [_t('Essencial a partir de 800 Mbps, 1 Gbps ou Multi-Gigabit')]),
										_t(', onde o CAKE satura a CPU em 100% e causa gargalo de processamento no roteador.')
									])
								])
							]),
							E('div', {
								style: 'margin-top: 12px; padding: 10px 14px; border-radius: 10px; background: var(--ex-surface, rgba(127, 127, 127, 0.08)); border-left: 3px solid #38bdf8; font-size: 11.5px; line-height: 1.5; color: var(--ex-ink, inherit);'
							}, [
								E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 6px; margin-bottom: 6px;' }, [
									E('strong', { style: 'color: var(--ex-ink, inherit); font-size: 12px;' }, [_t('💡 Guia de Engenharia: Quando escolher cada motor?')]),
									E('span', { style: 'color: #d97706; font-weight: 700; font-size: 11px;' }, [_t('⚡ A partir de 800 Mbps / 1 Gbps: Use HFSC Turbo')])
								]),
								E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 10px;' }, [
									E('div', {}, [
										E('strong', { style: 'color: #10b981;' }, ['🛡️ CAKE (Layer Cake): ']),
										_t('Melhor para '), E('strong', {}, [_t('casas com muitos usuários')]), _t('. Divide a banda igualmente por aparelho (IP), impedindo que um único download de TV ou celular abafe os demais. Ideal em conexões de até ~700–800 Mbps.')
									]),
									E('div', {}, [
										E('strong', { style: 'color: #0ea5e9;' }, ['🚀 HFSC + FQ-CoDel Turbo: ']),
										_t('Melhor para '), E('strong', {}, [_t('Jogos (< 1 ms), chamadas e velocidade pura')]), _t('. Economiza ~40% de CPU. '),
										E('strong', { style: 'color: #d97706;' }, [_t('Essencial a partir de 800 Mbps a 1 Gbps+')]),
										_t(', onde o cálculo do CAKE satura os núcleos do roteador em 100% e limita a velocidade da sua fibra.')
									])
								])
							]),
							E('details', {
								class: 'ex-qos-matrix-details',
								style: 'margin-top: 12px; padding: 12px 14px; border-radius: 12px; background: var(--ex-surface, rgba(127, 127, 127, 0.06)); border: 1px solid rgba(127, 127, 127, 0.22); font-size: 12px; line-height: 1.45;'
							}, [
								E('summary', { style: 'cursor: pointer; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; user-select: none;' }, [
									E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
										E('strong', { style: 'font-size: 13.5px; color: var(--ex-ink, inherit);' }, [_t('📊 Matriz de Classificação por Aplicação (L7 / DSCP)')]),
										E('span', {
											style: 'font-size: 10.5px; font-weight: 700; color: #10b981; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.16); border: 1px solid rgba(16, 185, 129, 0.35);'
										}, [_t('4 Filas DiffServ & HFSC RT')])
									]),
									E('span', { class: 'ex-pill online', style: 'font-size: 11px;' }, [_t('Ativo em Hardware (fw4 / nftables)')])
								]),
								E('div', { style: 'margin-top: 10px; display: flex; flex-direction: column; gap: 10px;' }, [
									E('p', { class: 'ex-muted', style: 'margin: 0; font-size: 12px; line-height: 1.4;' }, [
										_t('Os pacotes são classificados nativamente pelo kernel nftables em microssegundos com persistência Conntrack (0% overhead de CPU). O motor de QoS ativo (CAKE ou HFSC Turbo) despacha cada aplicação para sua respectiva fila:')
									]),
									E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 10px;' }, [
										E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(239, 68, 68, 0.08); border: 1px solid rgba(239, 68, 68, 0.25);' }, [
											E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
												E('strong', { style: 'color: #ef4444; font-size: 12.5px;' }, [_t('🔴 Fila 1: Latência Zero / Voice (< 1 ms)')]),
												E('span', { style: 'font-size: 10px; font-weight: 700; color: #dc2626; padding: 1px 6px; border-radius: 4px; background: rgba(239, 68, 68, 0.16);' }, ['CS6 / CS5 / CS4 / EF'])
											]),
											E('div', { style: 'font-size: 11.5px; color: var(--ex-ink, inherit); line-height: 1.4;' }, [
												E('strong', { style: 'color: #ef4444;' }, [_t('Destino: ')]), _t('CAKE Voice Tin • HFSC Classe 1:10 (Real-Time)'), E('br'),
												E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
													_t('🎮 80+ Jogos (CS2, Valorant, LoL, Dota, CoD, Fortnite), Consoles (PS5/Xbox/Switch), Discord RTC, VoIP (SIP/RTP), ICMP Ping, DNS (53/853), Handshakes TCP e L4S ECT(1).')
												])
											])
										]),
										E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(245, 158, 11, 0.08); border: 1px solid rgba(245, 158, 11, 0.25);' }, [
											E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
												E('strong', { style: 'color: #d97706; font-size: 12.5px;' }, [_t('🟡 Fila 2: Interativo / Videoconferência')]),
												E('span', { style: 'font-size: 10px; font-weight: 700; color: #b45309; padding: 1px 6px; border-radius: 4px; background: rgba(245, 158, 11, 0.18);' }, ['AF41 / CS5'])
											]),
											E('div', { style: 'font-size: 11.5px; color: var(--ex-ink, inherit); line-height: 1.4;' }, [
												E('strong', { style: 'color: #d97706;' }, [_t('Destino: ')]), _t('CAKE Video Tin • HFSC Classe 1:20 (Turbo)'), E('br'),
												E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
													_t('👥 Zoom, Microsoft Teams, Google Meet, Webex, WhatsApp Voz & Vídeo, STUN/TURN e tráfego interativo WebRTC.')
												])
											])
										]),
										E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(16, 185, 129, 0.08); border: 1px solid rgba(16, 185, 129, 0.25);' }, [
											E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
												E('strong', { style: 'color: #10b981; font-size: 12.5px;' }, [_t('🟢 Fila 3: Navegação Geral & Streaming')]),
												E('span', { style: 'font-size: 10px; font-weight: 700; color: #059669; padding: 1px 6px; border-radius: 4px; background: rgba(16, 185, 129, 0.16);' }, [_t('CS0 (Padrão)')])
											]),
											E('div', { style: 'font-size: 11.5px; color: var(--ex-ink, inherit); line-height: 1.4;' }, [
												E('strong', { style: 'color: #10b981;' }, [_t('Destino: ')]), _t('CAKE Best Effort • HFSC Classe 1:20 (Geral)'), E('br'),
												E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
													_t('🌐 Navegação Web (HTTP/HTTPS/QUIC), Redes Sociais (Instagram, TikTok, X), Streaming de Vídeo (YouTube, Netflix, Prime Video, Twitch).')
												])
											])
										]),
										E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(59, 130, 246, 0.08); border: 1px solid rgba(59, 130, 246, 0.25);' }, [
											E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
												E('strong', { style: 'color: #3b82f6; font-size: 12.5px;' }, [_t('🔵 Fila 4: Fila de Fundo (Bulk / Scavenger)')]),
												E('span', { style: 'font-size: 10px; font-weight: 700; color: #2563eb; padding: 1px 6px; border-radius: 4px; background: rgba(59, 130, 246, 0.16);' }, ['CS1 (Scavenger)'])
											]),
											E('div', { style: 'font-size: 11.5px; color: var(--ex-ink, inherit); line-height: 1.4;' }, [
												E('strong', { style: 'color: #3b82f6;' }, [_t('Destino: ')]), _t('CAKE Bulk Tin • HFSC Classe 1:30 (Elástico)'), E('br'),
												E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
													_t('📥 BitTorrent, qBittorrent, Transmission, downloads pesados em segundo plano. Cede 100% da banda instantaneamente quando qualquer outra fila solicita tráfego.')
												])
											])
										])
									]),
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127, 127, 127, 0.08)); border-left: 3px solid #38bdf8; font-size: 11.5px; color: var(--ex-muted, inherit);' }, [
										E('strong', { style: 'color: #0ea5e9;' }, [_t('💡 Fast-Path Conntrack: ')]),
										_t('Uma vez classificado o primeiro pacote da conexão, o kernel memoriza a prioridade no conntrack mark (0x80 | DSCP). Pacotes Gigabit subsequentes fluem direto sem reavaliar as tabelas, mantendo taxa de linha total.')
									])
								])
							])
						]) : '',
						!isSatNode ? E('div', {
							class: 'ex-qos-waveform-aplus-box',
							style: 'margin: 10px 0 12px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(16, 185, 129, 0.10), rgba(59, 130, 246, 0.08)); border: 1px solid rgba(16, 185, 129, 0.32);'
						}, [
							E('div', { class: 'ex-qos-toggle-row', style: 'padding: 0; border: 0; background: transparent;' }, [
								E('div', { style: 'flex: 1 1 240px; min-width: 0;' }, [
									E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
										E('strong', { style: 'color: #34d399; font-size: 13.5px;' }, [_t('🏆 Modo A+ no Waveform (Calibragem Oficial ARK)')]),
										E('a', {
											href: 'https://www.waveform.com/tools/bufferbloat',
											target: '_blank',
											rel: 'noopener noreferrer',
											style: 'font-size: 11.5px; font-weight: 700; color: #60a5fa; text-decoration: none; padding: 2px 8px; border-radius: 6px; background: rgba(59, 130, 246, 0.14); border: 1px solid rgba(59, 130, 246, 0.35);'
										}, [_t('🔗 Testar no Waveform ↗')]),
										E('a', {
											href: 'https://bufferspeed.com/',
											target: '_blank',
											rel: 'noopener noreferrer',
											style: 'font-size: 11.5px; font-weight: 700; color: #38bdf8; text-decoration: none; padding: 2px 8px; border-radius: 6px; background: rgba(56, 189, 248, 0.14); border: 1px solid rgba(56, 189, 248, 0.35);'
										}, [_t('⚡ Testar no BufferSpeed ↗')])
									]),
									E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
										_t('Quando ativo, sobrepõe ajustes manuais do usuário utilizando todas as otimizações oficiais ARK para garantir Nota A+ (+0 ms Download / +0 ms Upload).')
									])
								]),
								E('div', { class: 'ex-device-switch-control' }, [
									E('strong', { id: 'ex-qos-waveform-aplus-state', class: 'ex-device-switch-state', style: 'color: #34d399;' }, [isWaveformAplusInit ? _t('Sobrepõe Ajustes') : _t('Manual')]),
									E('label', { class: 'ex-switch' }, [waveformToggleInput, E('span', { class: 'ex-switch-slider' })])
								])
							]),
							E('details', { style: 'margin-top: 10px; padding-top: 8px; border-top: 1px solid rgba(127,127,127,0.18); font-size: 12px; line-height: 1.5;' }, [
								E('summary', { style: 'cursor: pointer; font-weight: 700; color: var(--ex-primary-safe, #2563eb); user-select: none;' }, [
									_t('🔬 Detalhes Técnicos da Engenharia Modo A+ (memlimit progressivo 64M, rtt 50ms, Cobalt AQM & Wi-Fi AQL)')
								]),
								E('div', { style: 'margin-top: 8px; display: flex; flex-direction: column; gap: 8px; color: var(--ex-ink, inherit);' }, [
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127,127,127,0.08)); border-left: 3px solid #f59e0b;' }, [
										E('strong', { style: 'display: block; color: #d97706; margin-bottom: 2px;' }, [_t('1. Por que o memlimit progressivo (64M em 1GB RAM) é a escala ideal?')]),
										_t('No Linux 6.12 com Page Pool e skb->truesize ~4KB, conexões gigabit (>700M) demandam cerca de 30-40 MB de buffer transitório. O memlimit 32M forçava descartes prematuros em rajadas. A calibração progressiva aloca 64M no hardware de 1GB RAM (como o Acer W6x), escalando até 128M/256M em roteadores maiores e 16M-32M em hardwares compactos, garantindo vazão máxima estável e 0ms de fila sem estouro de memória.')
									]),
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127,127,127,0.08)); border-left: 3px solid #10b981;' }, [
										E('strong', { style: 'display: block; color: #10b981; margin-bottom: 2px;' }, [_t('2. Ingress rtt 50ms (target 2.5ms):')]),
										_t('Em conexões de fibra óptica modernas, o perfil rtt 50ms no Ingress calibra o relógio do Cobalt AQM para target 2.5ms e intervalo 50ms (o dobro da velocidade de reação do padrão de 100ms), eliminando o atraso de fila em downloads intensos e garantindo 0ms no cabo e <5ms no Wi-Fi.')
									]),
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127,127,127,0.08)); border-left: 3px solid #3b82f6;' }, [
										E('strong', { style: 'display: block; color: #2563eb; margin-bottom: 2px;' }, [_t('3. Parâmetros que o Modo A+ sobrepõe e crava automaticamente:')]),
										E('ul', { style: 'margin: 4px 0 0 16px; padding: 0;' }, [
											E('li', {}, [E('strong', {}, ['Download (iqdisc_opts): ']), _t('adaptativo por CPU — diffserv4 nat dual-dsthost até o corte do hardware e besteffort flows em altas taxas, com memlimit progressivo (64M).')]),
											E('li', {}, [E('strong', {}, ['Upload (eqdisc_opts): ']), _t('diffserv4 nat dual-srchost no-ack-filter wash memlimit progressivo (64M) + NOECN — 4 prioridades (Voz/Jogos > Vídeo > Normal > Bulk), rtt padrão 100ms para TCP Slow-Start e no-ack-filter para conexões simétricas (evitando ACK compression e stalls).')]),
											E('li', {}, [E('strong', {}, [_t('Enquadramento Físico: ')]), _t('linklayer ethernet, mpu 64 e overhead 44 (Fibra GPON/PPPoE) ou 18 (Cabo/DHCP).')]),
											E('li', {}, [E('strong', {}, ['WAN DSCP Wash & Wi-Fi 6 AQL: ']), _t('Limpa marcações DSCP falsas da operadora (!= CS0 -> CS0) antes do Wi-Fi WMM e calibra o Airtime Queue Limit (1500/2500 us, threshold 12000 us e fq_limit 1024 em 5 GHz/6 GHz) para evitar o deadlock de fila do mac80211 e garantir +0 ms no cabo e < 5 ms no Wi-Fi.')])
										])
									])
								])
							])
						]) : '',
						!isSatNode ? E('div', {
							class: 'ex-qos-gaming-ports-box',
							style: 'margin: 0 0 12px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(56, 189, 248, 0.12), rgba(139, 92, 246, 0.08)); border: 1px solid rgba(56, 189, 248, 0.35);'
						}, [
							E('div', { class: 'ex-qos-toggle-row', style: 'padding: 0; border: 0; background: transparent;' }, [
								E('div', { style: 'flex: 1 1 240px; min-width: 0;' }, [
									E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
										E('strong', { style: 'color: #38bdf8; font-size: 13.5px;' }, [_t('🎮 Portas de Jogos & NAT Aberto Inteligente (80+ Jogos + BQL Físico)')]),
										E('span', {
											style: 'font-size: 10.5px; font-weight: 700; color: #c4b5fd; padding: 2px 8px; border-radius: 6px; background: rgba(139, 92, 246, 0.18); border: 1px solid rgba(139, 92, 246, 0.38);'
										}, ['Auto CS4 + Conntrack 0xa0'])
									]),
									E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
										_t('Ativa o Relay Dinâmico UDP de portas altas, Fast-Return Open NAT no Firewall, aceleração RPS Multi-Core e calibra o BQL físico da placa de rede. Portas de jogos competitivos padrão permanecem ativas na matriz do sistema. Lembra sua escolha ao desligar.')
									])
								]),
								E('div', { class: 'ex-device-switch-control' }, [
									E('strong', {
										id: 'ex-qos-gaming-ports-state',
										class: 'ex-device-switch-state',
										style: 'color: ' + (isGamingPortsInit ? (isSqmActive ? '#38bdf8' : '#fbbf24') : '#94a3b8') + ';'
									}, [isGamingPortsInit ? (isSqmActive ? _t('ATIVO (Fila < 1 ms)') : _t('Lembrado (Standby)')) : _t('Desativado')]),
									E('label', { class: 'ex-switch' }, [gamingPortsToggleInput, E('span', { class: 'ex-switch-slider' })])
								])
							]),
							E('details', { style: 'margin-top: 10px; padding-top: 8px; border-top: 1px solid rgba(127,127,127,0.18); font-size: 12px; line-height: 1.5;' }, [
								E('summary', { style: 'cursor: pointer; font-weight: 700; color: var(--ex-primary-safe, #0284c7); user-select: none;' }, [
									_t('🎯 Ver lista de Jogos, Consoles, Portas e Calibração BQL Físico (eth0/eth1)')
								]),
								E('div', { style: 'margin-top: 8px; display: flex; flex-direction: column; gap: 6px; color: var(--ex-ink, inherit);' }, [
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127,127,127,0.08)); border-left: 3px solid #38bdf8;' }, [
										E('strong', { style: 'display: block; color: #0284c7; margin-bottom: 2px;' }, [_t('1. Base BufferSpeed de 80+ Jogos & Consoles (Marcação Bidirecional CS4 + 0xa0):')]),
										_t('Identifica automaticamente PS5/PSN (UDP 3478-3480, 3658), Xbox Live (UDP/TCP 3074), Nintendo Switch, Steam/CS2/Dota 2 (UDP 27000-27100), Valorant (UDP 7000-8000), Call of Duty/Warzone (UDP 3074-3076, 30000-45000), Fortnite/Epic, EA FC/FIFA/Apex (UDP 3659), League of Legends (UDP 5000-5500), Overwatch 2, Rainbow Six Siege, Roblox, Minecraft, Discord Voz (UDP 50000-65535) e Cloud Gaming (GeForce NOW, Xbox Cloud, PS Remote Play, Parsec).')
									]),
									E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: var(--ex-surface, rgba(127,127,127,0.08)); border-left: 3px solid #a78bfa;' }, [
										E('strong', { style: 'display: block; color: #7c3aed; margin-bottom: 2px;' }, [_t('2. NAT Aberto Assistido, RPS Multi-Core 7/3 & BQL Físico abaixo do PPPoE (512 KB + quantum 1514):')]),
										_t('Acelera o retorno de pacotes UDP de jogos no Firewall (ark_gaming_forward), amplia o timeout de sessões UDP de jogos para 180s (evitando quedas de lobby/party), distribui o tráfego bidirecional entre os núcleos (RPS LAN=7 / WAN=3 + NAPI 256/1200), isola Pause Frames IEEE 802.3x e calibra o Byte Queue Limits (BQL) das portas físicas eth0/eth1 em 512 KB com target 50ms e quantum 1514, zerando descartes secundários e o atraso oculto abaixo do PPPoE.')
									])
								])
							])
						]) : '',
						!isSatNode ? E('div', {
							class: 'ex-qos-packet-steering-box',
							style: 'margin: 0 0 12px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(20, 184, 166, 0.12), rgba(56, 189, 248, 0.08)); border: 1px solid rgba(45, 212, 191, 0.35);'
						}, [
							E('div', { class: 'ex-qos-toggle-row', style: 'padding: 0; border: 0; background: transparent;' }, [
								E('div', { style: 'flex: 1 1 240px; min-width: 0;' }, [
									E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
										E('strong', { style: 'color: #2dd4bf; font-size: 13.5px;' }, [_t('⚡ Packet Steering Multi-Core (RPS Físico WAN/LAN)')]),
										E('span', {
											style: 'font-size: 10.5px; font-weight: 700; color: #99f6e4; padding: 2px 8px; border-radius: 6px; background: rgba(20, 184, 166, 0.18); border: 1px solid rgba(45, 212, 191, 0.38);'
										}, ['network.globals.packet_steering=1'])
									]),
									E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
										_t('Distribui a recepção física (eth0/eth1 e portas LAN) entre os múltiplos núcleos da CPU antes do desencapsulamento VLAN/PPPoE, destravando o download Gigabit e reduzindo a latência sob carga. Ativo por padrão.')
									])
								]),
								E('div', { class: 'ex-device-switch-control' }, [
									E('strong', {
										id: 'ex-qos-packet-steering-state',
										class: 'ex-device-switch-state',
										style: 'color: ' + (isPacketSteeringInit ? '#2dd4bf' : '#94a3b8') + ';'
									}, [isPacketSteeringInit ? _t('ATIVO (RPS Multi-Core)') : _t('Desativado')]),
									E('label', { class: 'ex-switch' }, [packetSteeringToggleInput, E('span', { class: 'ex-switch-slider' })])
								])
							])
						]) : '',
						E('p',{class:'ex-muted',style:'margin:6px 0 10px;line-height:1.45;'},[
							_t('O CAKE (Smart Queue Management) combate o bufferbloat, gerencia a latência em tempo real e impede que downloads ou vídeos pesados aumentem o ping de jogos e travem chamadas de voz de toda a rede.')
						]),
						(function(){
							if (isSatNode) return '';
							const isEco = self.isEconomicHardware ? self.isEconomicHardware(data) : false;
							const hw = (data && data.hardwareInfo) || {};
							const sil = hw.silicon || {};
							if (isEco) {
								return E('div', { class: 'alert-message warning', style: 'margin: 6px 0 10px; font-size: 11.5px; line-height: 1.4;' }, [
									E('strong', {}, [_t('⚠️ Hardware Single-Core Detectado: ')]),
									_t('O SQM por software nesta CPU é recomendado para conexões de até ~80–100 Mbps. Em planos superiores, prefira limitar apenas o Upload para manter o ping baixo sem afunilar a CPU.')
								]);
							} else if (sil.hw_offload_capable) {
								return E('div', { class: 'alert-message info', style: 'margin: 6px 0 10px; font-size: 11.5px; line-height: 1.4;' }, [
									E('strong', {}, [_t('⚡ Processador Multicore com Silício PPE: ')]),
									_t('Capacidade total para moldagem de tráfego CAKE em alta velocidade com proteção anti-lag.')
								]);
							}
							return '';
						})(),
						E('div',{class:'ex-grid ex-grid-3 ex-qos-grid'},qosWanRows.concat([infoRow(_t('Rede visitante'),'ex-qos-guest'),infoRow(_t('DNS do roteador'),'ex-dns')])),
						!isSatNode ? E('p',{class:'ex-muted',style:'margin:12px 0 0 0;font-size:0.8rem;'},[_t('Informe Download e Upload contratados para ativar o controle anti-bufferbloat e liberar a vazão máxima.')]) : null,
						E('div',{style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(195px,1fr));margin-top:10px;gap:10px;'},[
							!isSatNode ? E('button',{class:'ex-button cbi-button-action ex-qos-edit-button',style:'margin-top:0;min-height:40px;font-weight:750;','click':L.bind(function(){
								Promise.resolve().then(L.bind(self.editSqmLimits, self)).catch(function(e){
									ui.addNotification(null,E('p',{},[e.message||String(e)]),'danger');
								});
							},self)},[_t('Configurar Velocidade e SQM')]) : null,
							E('button',{class:'ex-button',style:'margin-top:0;background:var(--ex-surface,rgba(127,127,127,.10));border:1px solid rgba(127,127,127,.24);font-weight:650;cursor:pointer;','click':L.bind(self.openFastCom,self)},[_t('🎬 Testar velocidade (Fast.com)')]),
							E('a',{href:'https://www.waveform.com/tools/bufferbloat',target:'_blank',rel:'noopener noreferrer',class:'ex-button',style:'margin-top:0;display:flex;align-items:center;justify-content:center;text-decoration:none;background:rgba(16,185,129,.15);border:1px solid rgba(16,185,129,.38);color:#10b981;font-weight:700;cursor:pointer;'},[_t('🏆 Testar no Waveform ↗')]),
							E('a',{href:'https://bufferspeed.com/',target:'_blank',rel:'noopener noreferrer',class:'ex-button',style:'margin-top:0;display:flex;align-items:center;justify-content:center;text-decoration:none;background:rgba(56,189,248,.16);border:1px solid rgba(56,189,248,.42);color:#0284c7;font-weight:700;cursor:pointer;'},[_t('⚡ Testar no BufferSpeed ↗')])
						].filter(Boolean))
					])
				]);
				const sqmCard = E('section',{class:'ex-card ex-qos-card', id:'ex-qos-section'},[
					sqmTitle,
					sqmBody
				]);
				const sqmAccordion = setupCardAccordion({
					id: 'sqm',
					cardEl: sqmCard,
					titleEl: sqmTitle,
					bodyEl: sqmBody,
					isActive: isSqmActive
				});
				sqmTitleActions.appendChild(sqmAccordion.expandBtn);
				return sqmCard;
			})(),
			E('section',{class:'ex-card ex-lan-config-card'},[
				E('div',{class:'ex-card-title'},[
					E('div',{},[
						E('span',{class:'ex-kicker'},[_t('REDE PRINCIPAL')]),
						E('h3',{},['LAN / DHCP'])
					]),
					E('div',{style:'display:flex;align-items:center;gap:8px;flex-wrap:wrap;'},[
						!isApNode ? E('button',{
							class:'ex-mini-button btn-ipv6',
							title:_t('Alternar modo IPv6 (Pilha Dupla, Seletivo por MAC, Cascata NDP Relay ou IPv4)'),
							click:L.bind(function(){this.showIpv6Modal();},this)
						},[_t('🌐 Ajustes IPv6')]) : null,
						E('button',{class:'ex-mini-button',click:L.bind(function(){this.editLan();},this)},[_t('Editar IP & DHCP')])
					].filter(Boolean))
				]),
				E('div',{class:'ex-grid ex-grid-3 ex-qos-grid'},[
					infoRow(_t('IP do roteador'),'ex-lan-ip'),
					infoRow(_t('Faixa DHCP'),'ex-lan-dhcp'),
					infoRow(_t('Máscara'),'ex-lan-mask'),
					infoRow(_t('DNS enviado'),'ex-lan-dns'),
					isApNode ? infoRow(_t('Modo IPv6'), 'ex-lan-ipv6') : E('div', {
						class: 'ex-row ex-row-clickable',
						style: 'cursor:pointer;',
						title: _t('Clique para alternar modos IPv6 (Pilha Dupla, NPTv6, Seletivo por MAC, Cascata ou IPv4 Puro)'),
						click: L.bind(function(){ this.showIpv6Modal(); }, this)
					}, [
						E('span', {}, [_t('Modo IPv6')]),
						E('strong', { id: 'ex-lan-ipv6', style: 'color:#9333ea;font-weight:700;' }, ['—'])
					]),
					isApNode ? infoRow(_t('Prefixo IPv6 (PD)'), 'ex-lan-ipv6-prefix') : E('div', {
						class: 'ex-row ex-row-clickable',
						style: 'cursor:pointer;',
						title: _t('Clique para gerenciar o prefixo IPv6 e modos de rede'),
						click: L.bind(function(){ this.showIpv6Modal(); }, this)
					}, [
						E('span', {}, [_t('Prefixo IPv6 (PD)')]),
						E('strong', { id: 'ex-lan-ipv6-prefix', style: 'font-weight:600;' }, ['—'])
					])
				]),
				E('p',{class:'ex-muted'},[_t('Use para trocar entre redes 192.168.x.x, 10.0.x.x ou gerenciar a distribuição de IP, DNS e o protocolo IPv6.')]),
				E('div', { class: 'ex-qos-toggle-row', style: 'margin-top: 14px; padding-top: 14px; border-top: 1px solid rgba(255,255,255,0.08);' }, [
					E('div', {}, [
						E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
							E('strong', {}, [_t('🛡️ Proteção Multicast & Wi-Fi (IGMP Snooping)')]),
							E('span', { id: 'ex-lan-igmp-pill', class: 'ex-pill standby' }, [_t('DESLIGADO')])
						]),
						E('small', { id: 'ex-lan-igmp-desc', class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.45;' }, [
							_t('Monitora e filtra fluxos multicast (IPTV, TV Box, transmissões de vídeo, AirPlay e Chromecast). Ao ligar, o roteador envia o sinal apenas aos dispositivos solicitantes, impedindo que o tráfego inunde a rede local e degrade o Wi-Fi.')
						])
					]),
					E('div', { class: 'ex-device-switch-control' }, [
						E('strong', { id: 'ex-lan-igmp-state', class: 'ex-device-switch-state' }, ['—']),
						E('label', { class: 'ex-switch' }, [
							E('input', {
								id: 'ex-lan-igmp-toggle',
								type: 'checkbox',
								'aria-label': _t('Alternar IGMP Snooping'),
								change: L.bind(function(ev) {
									self.toggleIgmp(ev.currentTarget);
								}, self)
							}),
							E('span', { class: 'ex-switch-slider' })
						])
					])
				]),
				E('div', { style: 'margin-top: 10px; padding: 10px 12px; background: rgba(59, 130, 246, 0.08); border: 1px solid rgba(59, 130, 246, 0.24); border-radius: 6px; font-size: 12px; line-height: 1.45; color: var(--ex-ink, inherit);' }, [
					E('strong', { style: 'color: #2563eb;' }, [_t('💡 Por que ativar o IGMP Snooping? ')]),
					_t('Em redes com TV Box, IPTV ou caixas de som inteligentes, sem o IGMP Snooping a ponte L2 (br-lan) replica todo o fluxo multimídia como broadcast para todas as portas e antenas simultaneamente, causando saturação severa e travamentos no Wi-Fi.')
				])
			]),
			isApNode ? '' : this.upnpCard(),
			isApNode ? '' : this.dmzCard(),
			E('div',{class:'ex-lan-block'},[E('div',{class:'ex-lan-title'},[E('div',{},[E('span',{class:'ex-kicker'},[_t('PORTAS CABEADAS')]),E('h3',{},[_t('LAN disponíveis')])]),E('small',{class:'ex-muted'},[isApNode ? _t('Portas locais em modo switch transparente conectadas aos seus aparelhos.') : _t('Portas em modo LAN aparecem aqui; ao converter uma porta em %s, ela sai desta lista e vira uma nova conexão de internet.').replace('%s', nextWan.label)])]),E('div',{class:'ex-grid ex-grid-2'},lanCards.length?lanCards:[E('section',{class:'ex-card ex-lan-card ex-center-card'},[E('strong',{},[_t('Nenhuma porta LAN disponível')]),E('small',{class:'ex-muted'},[_t('Todas as portas cabeadas livres estão em uso como WAN ou não foram detectadas.')])])])]),
			wifiBlock,
			E('div',{class:'ex-grid ex-grid-2',style:'margin:10px 0 16px;'},[
				E('section',{class:'ex-card ex-center-card'},[bigIcon('<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.55a11 11 0 0 1 14.08 0"/><path d="M1.42 9a16 16 0 0 1 21.16 0"/><path d="M8.53 16.11a6 6 0 0 1 6.95 0"/><circle cx="12" cy="20" r="1.2" fill="currentColor"/></svg>'),E('span',{class:'ex-label'},[w.main.ssid||_t('Rede principal')]),E('strong',{id:'ex-main-clients',class:'ex-number'},['0']),E('small',{id:'ex-main-wifi',class:'ex-muted'},[_t('0 no Wi-Fi')])]),
				E('section',{class:'ex-card ex-center-card'},[bigIcon('<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/></svg>'),E('span',{class:'ex-label'},[w.guest.ssid||_t('Visitantes')]),E('strong',{id:'ex-guest-clients',class:'ex-number'},['0']),E('small',{id:'ex-guest-wifi',class:'ex-muted'},[_t('0 no Wi-Fi')])])
			]),
			(function(){
				const isWifiEnvActive = !!(w.hasRadios && (w.main.ssid || (w.r2g && !w.r2g.disabled) || (w.r5g && !w.r5g.disabled)));
				const wifiEnvPill = E('span', {
					id: 'ex-wifi-env-status',
					class: 'ex-pill ' + (w.hasRadios ? (isWifiEnvActive ? 'online' : 'standby') : 'neutral')
				}, [w.hasRadios ? (isWifiEnvActive ? _t('ATIVO') : _t('DESLIGADO')) : _t('DISPOSITIVO CABEADO')]);
				const wifiEnvTitleActions = E('div', { class: 'ex-card-title-actions' }, [
					wifiEnvPill
				]);
				const wifiEnvTitle = E('div',{class:'ex-card-title'},[
					E('div',{},[
						E('span',{class:'ex-kicker'},[_t('AMBIENTE WI‑FI')]),
						E('h3',{},[_t('Canais e interferência')])
					]),
					wifiEnvTitleActions
				]);

				const hwAccelControl = (function(){
					if (isWedSupported) {
						const offloadInfo = (hw && hw.offload) || {};
						const bridgerFeat = (self.feature && self.feature('bridger')) || {};
						const bridgerInstalled = !!(offloadInfo.bridger_installed || bridgerFeat.installed);
						const bridgerActive = !!(offloadInfo.bridger_active || bridgerFeat.active);
						const sfoPostActive = !!(offloadInfo.sfo_post_ifb_active || offloadInfo.ark_hybrid_ft_active);
						const wedActiveText = (isApNode && bridgerActive)
							? _t('Ativo (+ bridger na bridge L2) • Despacho direto PPE + WED no silício MediaTek Filogic, liberando os núcleos de CPU.')
							: _t('Ativo • Despacho direto de pacotes Wi-Fi via DMA/PPE no hardware MediaTek Filogic, liberando os núcleos de CPU.');
						const wedOffText = (isApNode && bridgerActive) ? _t('Desativado (WED off) • Bridger L2 ativo acelerando a bridge Ethernet/Wi-Fi sem risco WO RRO.') : (sfoPostActive ? _t('Desativado (WED off) • ARK SFO pós-IFB (ark_hybrid_ft) ativo em conjunto com SQM/CAKE.') : _t('Desativado • Pacotes Wi-Fi processados pelas filas de software da CPU.'));
						const apBridgerHint = (isApNode && isWedEnabled && !bridgerActive && (bridgerInstalled || bridgerFeat.installable))
							? E('div', { style: 'margin-top:6px;display:flex;align-items:center;gap:8px;flex-wrap:wrap;' }, [
								E('small', { style: 'color:#f59e0b;font-weight:600;' }, [
									bridgerInstalled
										? _t('Modo AP com WED ativo: ative o serviço bridger para acelerar a bridge L2 sem engasgar o upload.')
										: _t('Modo AP com WED ativo: instale o pacote bridger (~200 KB) para acoplar a bridge L2 ao PPE + WED.')
								]),
								E('button', {
									type: 'button',
									class: 'ex-mini-button',
									'click': L.bind(function() {
										if (bridgerInstalled) self.toggleFeatureState('bridger', true);
										else self.installFeature('bridger');
									}, self)
								}, [bridgerInstalled ? _t('Ativar bridger') : _t('Instalar bridger')])
							])
							: '';
						const wedRiskHint = (isWedEnabled && (offloadInfo.wed_conflict_sqm || offloadInfo.wed_wo_rro_risk))
							? E('div', { style: 'margin-top:6px;' }, [E('small', { style: 'color:#f59e0b;font-weight:600;' }, [
								offloadInfo.wed_conflict_sqm
									? _t('SQM ativo (0 fluxos PPE BND): MediaTek WED não acelera pacotes e força bate-volta WO RRO no upload Wi-Fi — recomenda-se desativar.')
									: _t('Risco WED WO RRO sem PPE BND (ex.: MT7981 em modo AP): pode limitar o upload Wi-Fi e gerar picos — recomenda-se desativar o WED e manter apenas o bridger.')
							])])
							: '';
						return E('div',{class:'ex-channel-mode-control'},[
							E('div',{},[
								E('strong',{},[_t('Aceleração de Hardware Wi-Fi (MediaTek WED)')]),
								E('small',{id:'ex-wed-mode-summary',class:'ex-muted'},[
									isWedEnabled ? wedActiveText : wedOffText
								]),
								wedRiskHint,
								apBridgerHint
							]),
							E('label',{class:'ex-switch'},[
								E('input',{
									id:'ex-wed-toggle',
									type:'checkbox',
									checked: isWedEnabled ? '' : null,
									'aria-label':_t('Aceleração de Hardware Wi-Fi MediaTek WED'),
									'change': L.bind(function(ev){
										const chk = ev.currentTarget;
										const enable = chk.checked;
										chk.disabled = true;
										const summary = document.getElementById('ex-wed-mode-summary');
										if (summary) summary.textContent = _t('Aplicando alteração…');
										fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-wed-toggle', enable ? '1' : '0'])
										.then(L.bind(function(r){
											chk.disabled = false;
											if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar aceleração WED'));
											const out = String(r.stdout || '').trim();
											const needsReboot = out.indexOf('reboot_required') !== -1;
											if (self.capabilities && self.capabilities.hardware) self.capabilities.hardware.wifi_wed_enabled = enable;
											if (self.currentData && self.currentData.hardwareInfo) {
												self.currentData.hardwareInfo.wifi_wed_enabled = enable;
												if (self.currentData.hardwareInfo.wifi) self.currentData.hardwareInfo.wifi.wifi_wed_enabled = enable;
											}
											if (summary) summary.textContent = enable ? wedActiveText : wedOffText;
											ui.addNotification(null, E('p', {}, [
												enable
													? (needsReboot ? _t('Aceleração de Hardware Wi-Fi (WED) configurada! Reinicie o roteador para aplicar no driver.') : _t('Aceleração de Hardware Wi-Fi (WED) ativada!'))
													: (needsReboot ? _t('Aceleração de Hardware Wi-Fi (WED) desativada na configuração. Reinicie o roteador para aplicar.') : _t('Aceleração de Hardware Wi-Fi (WED) desativada.'))
											]), 'info');
										}, self))
										.catch(function(e){
											chk.disabled = false;
											chk.checked = !enable;
											if (summary) summary.textContent = (!enable) ? wedActiveText : wedOffText;
											ui.addNotification(null, E('p', {}, [e.message]), 'danger');
										});
									}, self)
								}),
								E('span',{class:'ex-switch-slider'})
							])
						]);
					}
					if (silClass === 'qualcomm_ipq') {
						return E('div', { class: 'ex-channel-mode-control' }, [
							E('div', {}, [
								E('strong', {}, [_t('Aceleração de Rede & Wi-Fi (Qualcomm PPE / SFE)')]),
								E('small', { class: 'ex-muted' }, [
									_t('Ativo nativamente • O silício Qualcomm IPQ despacha tráfego de rede e Wi-Fi diretamente pelo motor de hardware Packet Processing Engine (PPE), com latência ultrabaixa e offload total de CPU.')
								])
							]),
							E('span', { class: 'ex-pill online' }, [_t('⚡ NATIVO EM SILÍCIO')])
						]);
					}
					if (silClass === 'x86_pc') {
						return E('div', { class: 'ex-channel-mode-control' }, [
							E('div', {}, [
								E('strong', {}, [_t('Processamento de Rede (x86_64 Multicore)')]),
								E('small', { class: 'ex-muted' }, [
									_t('Arquitetura x86_64 de alta performance. O processamento de pacotes é distribuído nativamente entre os núcleos de CPU via SMP/Fastpath, dispensando coprocessadores de aceleração embarcados.')
								])
							]),
							E('span', { class: 'ex-pill neutral' }, ['MULTICORE X86'])
						]);
					}
					if (silClass === 'mips_legacy') {
						return E('div', { class: 'ex-channel-mode-control' }, [
							E('div', {}, [
								E('strong', {}, [_t('Aceleração de Rede (Fastpath Software / MIPS)')]),
								E('small', { class: 'ex-muted' }, [
									_t('Dispositivo MIPS com memória compacta. Opera com aceleração de fluxo por software (Software Flowtable). Motores de hardware offload não são aplicáveis para garantir estabilidade operacional.')
								])
							]),
							E('span', { class: 'ex-pill standby' }, ['FASTPATH SOFTWARE'])
						]);
					}
					const off = (hw && hw.offload) || {}, fwD = Object.values((typeof values === 'function' ? values(data && data.firewallConfig) : {}) || {}).find(function(s) { return s && s['.type'] === 'defaults'; }) || {};
					const swOn = String(fwD.flow_offloading || '') === '1', hwOn = swOn && String(fwD.flow_offloading_hw || '') === '1', ppeOn = !!(off.ppe_bound_flows > 0 || (off.ppe_present && hwOn) || (hwOn && silicon.hw_offload_capable));
					const sfoPostOn = !!(off.sfo_post_ifb_active || off.ark_hybrid_ft_active), bridgerOn = !!(isApNode && (off.bridger_active || ((self.feature && self.feature('bridger')) || {}).active));
					const pillCls = (ppeOn || sfoPostOn || bridgerOn || swOn) ? 'online' : 'standby';
					const pillLbl = ppeOn ? _t('PPE Hardware Ativo') : (sfoPostOn ? _t('SFO pós-IFB Ativo') : (bridgerOn ? _t('Bridger L2 Ativo') : (swOn ? _t('Flowtable Ativo') : (silicon.hw_offload_capable ? _t('STANDBY') : 'FLOWTABLE'))));
					const offDesc = sfoPostOn ? _t('ARK SFO pós-IFB (ark_hybrid_ft) ativo em conjunto com SQM/CAKE.') : (bridgerOn ? _t('Bridger L2 ativo acelerando a bridge Ethernet/Wi-Fi no modo Ponto de Acesso.') : (silicon.hw_offload_capable ? _t('Aceleração de pacotes em silício suportada e gerenciada pelo kernel.') : _t('Processamento de rede multithread com aceleração Software Flowtable.')));
					return E('div', { class: 'ex-channel-mode-control' }, [
						E('div', {}, [E('strong', {}, [_t('Aceleração de Rede (%s)').replace('%s', silicon.name ? _t(silicon.name) : _t('Arquitetura Universal'))]), E('small', { class: 'ex-muted' }, [offDesc])]),
						E('span', { class: 'ex-pill ' + pillCls }, [pillLbl])
					]);
				})();

				const isIotInit = String((w.r2g && w.r2g.iot_stability) || '') === '1';
				const iotControl = w.has2g ? E('div',{class:'ex-channel-mode-control'},[
					E('div',{},[
						E('strong',{},[_t('Modo Estabilidade Casa Inteligente / Alexas (2,4 GHz)')]),
						E('small',{id:'ex-iot-mode-summary',class:'ex-muted'},[
							isIotInit
								? _t('Ativo • Proteção anti-desconexão (disassoc_low_ack=0), DTIM sincronizado e rota estável AWS IoT.')
								: _t('Desativado • Configuração padrão do OpenWrt.')
						])
					]),
					E('label',{class:'ex-switch'},[
						E('input',{
							id:'ex-iot-toggle',
							type:'checkbox',
							checked: isIotInit ? '' : null,
							'aria-label':_t('Modo Estabilidade Casa Inteligente Alexas'),
							'change': L.bind(function(ev){
								const chk = ev.currentTarget;
								const enable = chk.checked;
								chk.disabled = true;
								const summary = document.getElementById('ex-iot-mode-summary');
								if (summary) summary.textContent = _t('Aplicando alteração…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-iot-optimize', enable ? '1' : '0'])
								.then(L.bind(function(r){
									chk.disabled = false;
									if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar modo IoT'));
									if (summary) summary.textContent = enable
										? _t('Ativo • Proteção anti-desconexão (disassoc_low_ack=0), DTIM sincronizado e rota estável AWS IoT.')
										: _t('Desativado • Configuração padrão do OpenWrt.');
									ui.addNotification(null, E('p', {}, [enable ? _t('Modo Casa Inteligente ativado! Proteção anti-desconexão e estabilidade aplicadas para Alexas e IoT.') : _t('Modo Casa Inteligente desativado.')]), 'info');
								}, self))
								.catch(function(e){
									chk.disabled = false;
									chk.checked = !enable;
									if (summary) summary.textContent = (!enable)
										? _t('Ativo • Proteção anti-desconexão (disassoc_low_ack=0), DTIM sincronizado e rota estável AWS IoT.')
										: _t('Desativado • Configuração padrão do OpenWrt.');
									ui.addNotification(null, E('p', {}, [e.message]), 'danger');
								});
							}, self)
						}),
						E('span',{class:'ex-switch-slider'})
					])
				]) : E('div', { class: 'ex-channel-mode-control' }, [
					E('div', {}, [
						E('strong', {}, [_t('Modo Estabilidade Casa Inteligente / Alexas (2,4 GHz)')]),
						E('small', { class: 'ex-muted' }, [_t('Não aplicável • Dispositivo operando sem rádio 2,4 GHz ativo.')])
					]),
					E('span', { class: 'ex-pill standby' }, [_t('SEM RÁDIO 2.4G')])
				]);

				const dfsControl = w.has5g ? E('div',{class:'ex-channel-mode-control'},[
					E('div',{},[
						E('strong',{},[_t('Prevenção de Quedas Radar DFS (5 GHz)')]),
						E('small',{id:'ex-dfs-mode-summary',class:'ex-muted'},[
							(String((w.r5g && w.r5g.ieee80211h) || '') === '1')
								? _t('Ativo • Protocolo 802.11h CSA migra aparelhos sem desconectar ao detectar radar nos canais DFS (52 a 144).')
								: _t('Desativado • Rádio pode interromper conexão ao detectar radar nos canais DFS (52 a 144). Canais 36-48 e 149-165 não usam radar.')
						])
					]),
					E('label',{class:'ex-switch'},[
						E('input',{
							id:'ex-dfs-toggle',
							type:'checkbox',
							checked: (String((w.r5g && w.r5g.ieee80211h) || '') === '1') ? '' : null,
							'aria-label':_t('Prevenção de Quedas Radar DFS'),
							'change': L.bind(function(ev){
								const chk = ev.currentTarget;
								const enable = chk.checked;
								chk.disabled = true;
								const summary = document.getElementById('ex-dfs-mode-summary');
								if (summary) summary.textContent = _t('Aplicando alteração…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-dfs-optimize', enable ? '1' : '0'])
								.then(L.bind(function(r){
									chk.disabled = false;
									if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar proteção DFS'));
									if (summary) summary.textContent = enable
										? _t('Ativo • Protocolo 802.11h CSA migra aparelhos sem desconectar ao detectar radar nos canais DFS (52 a 144).')
										: _t('Desativado • Rádio pode interromper conexão ao detectar radar nos canais DFS (52 a 144). Canais 36-48 e 149-165 não usam radar.');
									ui.addNotification(null, E('p', {}, [enable ? _t('Proteção 802.11h CSA ativada no rádio 5 GHz (canais DFS 52-144).') : _t('Proteção 802.11h CSA desativada.')]), 'info');
								}, self))
								.catch(function(e){
									chk.disabled = false;
									chk.checked = !enable;
									if (summary) summary.textContent = (!enable)
										? _t('Ativo • Protocolo 802.11h CSA migra aparelhos sem desconectar ao detectar radar nos canais DFS (52 a 144).')
										: _t('Desativado • Rádio pode interromper conexão ao detectar radar nos canais DFS (52 a 144). Canais 36-48 e 149-165 não usam radar.');
									ui.addNotification(null, E('p', {}, [e.message]), 'danger');
								});
							}, self)
						}),
						E('span',{class:'ex-switch-slider'})
					])
				]) : E('div', { class: 'ex-channel-mode-control' }, [
					E('div', {}, [
						E('strong', {}, [_t('Prevenção de Quedas Radar DFS (5 GHz)')]),
						E('small', { class: 'ex-muted' }, [_t('Não aplicável • Dispositivo mono-band 2,4 GHz (canais DFS existem apenas em 5 GHz).')])
					]),
					E('span', { class: 'ex-pill standby' }, ['MONO-BAND'])
				]);

				const channelGrid = (function(){
					const cols = [];
					if (w.has2g) {
						cols.push(E('div',{},[
							E('div',{class:'ex-channel-band-head'},[E('b',{},['2,4 GHz']),E('span',{id:'ex-wifi-2-mode',class:'ex-pill standby'},['—'])]),
							E('span',{id:'ex-wifi-2'},['—'])
						]));
					}
					if (w.has5g) {
						cols.push(E('div',{},[
							E('div',{class:'ex-channel-band-head'},[E('b',{},['5 GHz']),E('span',{id:'ex-wifi-5-mode',class:'ex-pill standby'},['—'])]),
							E('span',{id:'ex-wifi-5'},['—'])
						]));
					}
					if (has6gBand) {
						cols.push(E('div',{},[
							E('div',{class:'ex-channel-band-head'},[E('b',{},['6 GHz']),E('span',{id:'ex-wifi-6-mode',class:'ex-pill standby'},['—'])]),
							E('span',{id:'ex-wifi-6'},['—'])
						]));
					}
					if (cols.length === 0) {
						return E('div', { class: 'ex-muted', style: 'padding: 8px 0;' }, [_t('Nenhum rádio Wi-Fi ativo para exibição de canais.')]);
					}
					const gridClass = cols.length === 3 ? 'ex-grid-3' : (cols.length === 2 ? 'ex-grid-2' : 'ex-grid-1');
					return E('div', { class: 'ex-grid ' + gridClass + ' ex-channel-grid' }, cols);
				})();

				const wifiEnvBody = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, (function(){
						if (!w.hasRadios) {
							return [
								E('div', { class: 'alert-message notice', style: 'margin: 6px 0 14px; font-size: 12.5px; line-height: 1.5; border-radius: 8px;' }, [
									E('strong', {}, [_t('🖧 Dispositivo em Operação Cabeada / Sem Rádios Wi-Fi: ')]),
									_t('Este equipamento não possui interfaces de rádio Wi-Fi físicas ativas (ou está operando em máquina virtual / appliance cabeado). O gerenciamento de canais, espectro, radar DFS e potência sem fio aplica-se exclusivamente a Pontos de Acesso (APs) conectados à sua rede.')
								]),
								hwAccelControl
							];
						}
						return [
							E('div', { style: 'display:flex; justify-content:flex-end; margin-bottom:12px;' }, [
								E('button',{class:'ex-button ex-inline-button','click':L.bind(function(ev){self.analyzeChannels(ev.currentTarget);},self)},[_t('Analisar canais agora')])
							]),
							E('div',{class:'ex-country-control'},[
								E('div',{},[
									E('span',{class:'ex-label'},[_t('PAÍS / DOMÍNIO REGULATÓRIO')]),
									E('strong',{id:'ex-country-current'},['—'])
								]),
								E('button',{class:'ex-mini-button','click':L.bind(function(){self.changeCountry();},self)},[_t('Alterar país')])
							]),
							E('div',{class:'ex-channel-mode-control'},[
								E('div',{},[
									E('strong',{},[_t('Seleção automática inteligente de canais')]),
									E('small',{id:'ex-channel-mode-summary',class:'ex-muted'},[_t('Verificando…')])
								]),
								E('label',{class:'ex-switch'},[
									E('input',{id:'ex-channel-auto-toggle',type:'checkbox','aria-label':_t('Seleção automática inteligente de canais'),'change':L.bind(function(ev){self.toggleAutoChannels(ev.currentTarget);},self)}),
									E('span',{class:'ex-switch-slider'})
								])
							]),
							iotControl,
							dfsControl,
							hwAccelControl,
							channelGrid,
							E('p',{id:'ex-wifi-noise',class:'ex-muted'},['—']),
							E('p',{id:'ex-scan-result',class:'ex-scan-result'},[_t('A análise é manual e apenas recomenda canais; não interrompe os usuários.')]),
							E('div',{class:'ex-channel-actions'},[
								E('button',{class:'ex-channel-action','click':L.bind(self.showManualChannelsModal,self)},[_t('Escolher canais')]),
								E('button',{id:'ex-apply-channels',class:'ex-channel-action primary',disabled:true,'click':L.bind(function(){self.changeChannels('fixed');},self)},[_t('Analisar antes de aplicar')]),
								E('button',{class:'ex-channel-action','click':L.bind(function(){self.changeWifiWidth();},self)},[_t('Largura / desempenho')]),
								E('button',{class:'ex-channel-action','click':L.bind(function(){self.showTxPowerModal();},self)},[_t('Potência (dBm)')])
							])
						];
					})())
				]);
				const channelCard = E('section',{class:'ex-card ex-channel-card'},[
					wifiEnvTitle,
					wifiEnvBody
				]);
				const wifiEnvAccordion = setupCardAccordion({
					id: 'wifi_env',
					cardEl: channelCard,
					titleEl: wifiEnvTitle,
					bodyEl: wifiEnvBody,
					isActive: isWifiEnvActive
				});
				wifiEnvTitleActions.appendChild(wifiEnvAccordion.expandBtn);
				return channelCard;
			})(),
			(isWifi6PlusSupported ? (function(){
				const isWifi6Active = [w.r2g, w.r5g, w.r6g].some(function(r){
					return r && (String(r.he_bss_color_enabled || '') === '1' || (Number(r.he_bss_color || 0) >= 1 && String(r.he_bss_color_enabled || '') !== '0') || r.bss_color === 'auto');
				});
				const wifi6Pill = E('span', { id: 'ex-wifi6-pill', class: 'ex-pill ' + (isWifi6Active ? 'online' : 'standby') }, [isWifi6Active ? _t('ACELERAÇÃO ATIVA') : (isWifi7 ? 'WI-FI 7 READY' : 'WI-FI 6')]);
				const wifi6TitleActions = E('div', { class: 'ex-card-title-actions' }, [
					wifi6Pill
				]);
				const wifi6Title = E('div', { class: 'ex-card-title' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('TECNOLOGIA DE PRÓXIMA GERAÇÃO')]),
						E('h3', {}, [isWifi7 ? _t('Aceleração Wi-Fi 7 & Wi-Fi 6 (802.11be / 802.11ax)') : _t('Aceleração Wi-Fi 6 (802.11ax)')])
					]),
					wifi6TitleActions
				]);
				const wifi6Body = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, [
						E('p', { class: 'ex-muted', style: 'margin: 6px 0 14px; line-height: 1.45; font-size: 13px;' }, [
							_t('Otimizações de protocolo para redes densas e aparelhos modernos. Aumenta a velocidade real, reduz a latência e protege o tempo de ar contra clientes legados.')
						]),
						E('div', { class: 'ex-channel-mode-control' }, [
							E('div', {}, [
								E('strong', {}, [isWifi7 ? _t('Aceleração Completa Wi-Fi 6 / 7') : _t('Aceleração Completa Wi-Fi 6')]),
								E('small', { id: 'ex-wifi6-summary', class: 'ex-muted' }, [
									_t('Ativa BSS Coloring, Spatial Reuse (OBSS PD), SU Beamforming, Airtime Fairness (AQL) e proteção PMF nos rádios.')
								])
							]),
							E('label', { class: 'ex-switch' }, [
								E('input', {
									id: 'ex-wifi6-toggle',
									type: 'checkbox',
									'aria-label': _t('Ativar Aceleração Wi-Fi 6 / Wi-Fi 7'),
									change: L.bind(function(ev){ self.toggleWifi6Accel(ev.currentTarget); }, self)
								}),
								E('span', { class: 'ex-switch-slider' })
							])
						]),
						(isWifi7 ? E('div', { class: 'ex-channel-mode-control', style: 'margin-top: 14px; padding-top: 14px; border-top: 1px solid rgba(127,127,127,0.18);' }, [
							E('div', {}, [
								E('div', { style: 'display:flex; align-items:center; gap:8px; flex-wrap:wrap;' }, [
									E('strong', { style: 'color: #0ea5e9;' }, ['⚡ Multi-Link Operation (MLO — STR / EMLSR)']),
									E('span', { id: 'ex-wifi-mlo-pill', class: 'ex-pill ' + (w.mloEnabled ? 'online' : 'standby') }, [w.mloEnabled ? _t('MLO ATIVO') : _t('STANDBY')])
								]),
								E('small', { id: 'ex-wifi-mlo-summary', class: 'ex-muted' }, [
									_t('Agregação multi-banda simultânea (5 GHz + 6 GHz) para throughput de pico e comutação instantânea anti-lag.')
								])
							]),
							E('label', { class: 'ex-switch' }, [
								E('input', {
									id: 'ex-wifi-mlo-toggle',
									type: 'checkbox',
									checked: w.mloEnabled ? '' : null,
									'aria-label': _t('Ativar Multi-Link Operation (MLO)'),
									change: L.bind(function(ev){ self.toggleWifiMlo(ev.currentTarget); }, self)
								}),
								E('span', { class: 'ex-switch-slider' })
							])
						]) : ''),
						E('div', { class: 'ex-grid ex-grid-2', style: 'margin-top: 14px; gap: 10px;' }, [
							E('div', { style: 'background: var(--ex-surface, rgba(127,127,127,0.06)); padding: 10px 12px; border-radius: 6px; border: 1px solid rgba(127,127,127,0.16);' }, [
								E('strong', { style: 'font-size: 12.5px; display: block; margin-bottom: 2px;' }, ['🎨 BSS Coloring & Spatial Reuse (OBSS PD)']),
								E('span', { class: 'ex-muted', style: 'font-size: 12px; line-height: 1.4;' }, [_t('Marca quadros com cor de célula (he_bss_color) e reusa o espectro ignorando redes vizinhas distantes.')])
							]),
							E('div', { style: 'background: var(--ex-surface, rgba(127,127,127,0.06)); padding: 10px 12px; border-radius: 6px; border: 1px solid rgba(127,127,127,0.16);' }, [
								E('strong', { style: 'font-size: 12.5px; display: block; margin-bottom: 2px;' }, [_t('⚖️ Airtime Fairness & Controle AQL')]),
								E('span', { class: 'ex-muted', style: 'font-size: 12px; line-height: 1.4;' }, [_t('Contabiliza TX/RX no kernel (airtime_flags=3 e AQL) para impedir que clientes 1x1 lentos roubem tempo de ar.')])
							]),
							E('div', { style: 'background: var(--ex-surface, rgba(127,127,127,0.06)); padding: 10px 12px; border-radius: 6px; border: 1px solid rgba(127,127,127,0.16);' }, [
								E('strong', { style: 'font-size: 12.5px; display: block; margin-bottom: 2px;' }, [_t('📡 SU Beamforming Direcional (iBF / eBF)')]),
								E('span', { class: 'ex-muted', style: 'font-size: 12px; line-height: 1.4;' }, [_t('Focaliza o feixe de rádio Single-User diretamente no cliente sem perdas de sounding MU-MIMO em 160 MHz.')])
							]),
							E('div', { style: 'background: var(--ex-surface, rgba(127,127,127,0.06)); padding: 10px 12px; border-radius: 6px; border: 1px solid rgba(127,127,127,0.16);' }, [
								E('strong', { style: 'font-size: 12.5px; display: block; margin-bottom: 2px;' }, [_t('🛡️ Proteção PMF (802.11w) & Sono Mobile')]),
								E('span', { class: 'ex-muted', style: 'font-size: 12px; line-height: 1.4;' }, [_t('Criptografa quadros de gerência e blinda sessões em repouso (TWT desligado e inatividade 24h) para iOS/Android.')])
							])
						])
					])
				]);
				const wifi6Card = E('section', { class: 'ex-card ex-wifi6-card', style: 'margin-bottom: 20px;' }, [
					wifi6Title,
					wifi6Body
				]);
				const wifi6Accordion = setupCardAccordion({
					id: 'wifi6',
					cardEl: wifi6Card,
					titleEl: wifi6Title,
					bodyEl: wifi6Body,
					isActive: isWifi6Active
				});
				wifi6TitleActions.appendChild(wifi6Accordion.expandBtn);
				return wifi6Card;
			})() : ''),
			(w.hasRadios ? (function(){
				const isMeshActive = !!(w.roamingEnabled || w.meshActive);
				const meshPill = E('span', { id: 'ex-mesh-roaming-pill', class: 'ex-pill ' + (isMeshActive ? 'online' : 'standby') }, [
					isMeshActive ? _t('ATIVO') : _t('DESLIGADO')
				]);
				const meshTitleActions = E('div', { class: 'ex-card-title-actions' }, [
					meshPill
				]);
				const meshTitle = E('div', { class: 'ex-card-title' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('MÚLTIPLOS ROTEADORES & PERFORMANCE')]),
						E('h3', {}, [_t('Rede Mesh & Roaming Rápido')])
					]),
					meshTitleActions
				]);
				const meshBody = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, [
						E('p', { class: 'ex-muted', style: 'margin: 6px 0 14px; line-height: 1.45; font-size: 13px;' }, [
							_t('Recursos avançados para residências e escritórios com múltiplos pontos de acesso. Garante transições instantâneas entre cômodos sem queda de chamadas e impede que aparelhos fiquem presos em sinais fracos.')
						]),
						E('div', {
							class: 'ex-alert-box',
							style: 'background: rgba(234, 179, 8, 0.09); border-left: 4px solid #eab308; padding: 12px 16px; border-radius: 6px; margin: 4px 0 16px;'
						}, [
							E('div', { style: 'font-weight: 700; color: var(--ex-warn-ink, #d97706); font-size: 13px; display: flex; align-items: center; gap: 6px;' }, [
								_t('⚠️ ATENÇÃO: RECURSOS RECOMENDADOS PARA RESIDÊNCIAS COM 2 OU MAIS ROTEADORES')
							]),
							E('p', { style: 'margin: 6px 0 0; font-size: 12.5px; color: var(--ex-ink, inherit); line-height: 1.45;' }, [
								'• ', E('strong', {}, [_t('Usa apenas 1 roteador?')]), _t(' Mantenha a Potência Balanceada e o Mesh '), E('strong', {}, [_t('DESLIGADOS')]), _t(' para ter o alcance máximo das suas antenas.'), E('br', {}),
								'• ', E('strong', {}, [_t('Passou cabo de rede entre os cômodos?')]), _t(' Excelente! O cabo (Backhaul Ethernet) já entrega velocidade máxima Gigabit com zero perda pelo ar. '),
								E('strong', { style: 'color: #38bdf8;' }, [_t('Não ative o Mesh sem fio pelo ar')]), _t(' neste caso — basta usar o Roaming Rápido com o mesmo nome de rede e senha em ambos os aparelhos!')
							])
						]),
						// 1. Roaming Rápido 802.11k/v/r
						E('div', { class: 'ex-channel-mode-control' }, [
							E('div', {}, [
								E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
									E('strong', {}, [_t('Roaming Rápido Inteligente (802.11k / 802.11v / 802.11r)')]),
									E('span', { id: 'ex-roaming-pill', class: 'ex-pill ' + (w.roamingEnabled ? 'online' : 'standby') }, [
										w.roamingEnabled ? _t('802.11k/v/r ATIVO') : _t('DESLIGADO')
									])
								]),
								E('small', { id: 'ex-roaming-summary', class: 'ex-muted' }, [
									w.roamingEnabled
										? _t('Ativo • Transições em < 50ms no 5 GHz (802.11r), relatórios de vizinhos (802.11k) e migração assistida (802.11v).')
										: _t('Desativado • Aparelhos realizam reautenticação completa WPA ao trocar de ponto de acesso.')
								])
							]),
							E('label', { class: 'ex-switch' }, [
								E('input', {
									id: 'ex-roaming-toggle',
									type: 'checkbox',
									checked: w.roamingEnabled ? '' : null,
									'aria-label': _t('Ativar Roaming Rápido 802.11k/v/r'),
									change: L.bind(function(ev){ self.toggleRoaming(ev.currentTarget); }, self)
								}),
								E('span', { class: 'ex-switch-slider' })
							])
						]),
						E('p', { class: 'ex-muted', style: 'margin: 4px 0 12px; line-height: 1.4; font-size: 12px; padding-left: 2px;' }, [
							_t('Permite que celulares, tablets e notebooks troquem de roteador em menos de 50 milissegundos enquanto você anda pela casa, sem cortar chamadas de voz e vídeo (WhatsApp, Teams, Zoom) e sem desconectar jogos online. '),
							E('b', { style: 'color:#10b981;' }, [_t('Blindagem de Automação IoT: ')]),
							_t('O 802.11r opera no rádio de 5 GHz (para roaming ultrarrápido em smartphones), enquanto a rede 2,4 GHz mantém 802.11k/v ativos com compatibilidade WPA2 padrão. Isso garante que celulares antigos troquem de ponto suavemente e que 100% das lâmpadas e tomadas inteligentes continuem conectadas sem quedas.')
						]),
						// 2. Assistente de Roaming usteer
						(function(){
							const usteerFeat = (self.capabilities && self.capabilities.features && self.capabilities.features.usteer) || {};
							const isInstalled = !!usteerFeat.installed;
							const isActive = !!usteerFeat.active;
							const isInstalling = !!(usteerFeat.installing || w.usteerInstalling);

							const control = E('label', { class: 'ex-switch' }, [
								E('input', {
									id: 'ex-usteer-toggle',
									type: 'checkbox',
									checked: (isActive || isInstalling) ? '' : null,
									disabled: isInstalling ? '' : null,
									'aria-label': _t('Ativar Assistente de Roaming usteer'),
									change: L.bind(function(ev){ self.toggleUsteer(ev.currentTarget); })
								}),
								E('span', { class: 'ex-switch-slider' })
							]);

							let pillText = _t('STANDBY');
							let pillClass = 'standby';
							if (isInstalling) {
								pillText = _t('INSTALANDO EM 2º PLANO...');
								pillClass = 'warning';
							} else if (isActive) {
								pillText = _t('DAEMON ATIVO (< 1.5 MB RAM)');
								pillClass = 'online';
							} else if (!isInstalled) {
								pillText = _t('AUTO-DOWNLOAD NATIVO (STANDBY)');
								pillClass = 'standby';
							}

							let summaryText = _t('Desativado • O roteador não realiza assistência ativa de roaming.');
							if (isInstalling) {
								summaryText = _t('Instalando módulo usteer em segundo plano via repositório OpenWrt…');
							} else if (isActive) {
								summaryText = _t('Ativo • Monitora o sinal de cada dispositivo e orquestra a troca entre roteadores e frequências 2,4 / 5 GHz.');
							} else if (!isInstalled) {
								summaryText = _t('Desativado • Ao ligar, o sistema baixa e ativa o usteer (~73 KB) automaticamente.');
							}

							return E('div', {
								class: 'ex-channel-mode-control',
								style: 'border-top: 1px solid rgba(127,127,127,.12); padding-top: 12px; margin-top: 12px;'
							}, [
								E('div', {}, [
									E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
										E('strong', {}, [_t('Assistente de Roaming e Band Steering (usteer)')]),
										E('span', { id: 'ex-usteer-pill', class: 'ex-pill ' + pillClass }, [
											pillText
										])
									]),
									E('small', { id: 'ex-usteer-summary', class: 'ex-muted' }, [
										summaryText
									]),
									E('p', { class: 'ex-muted', style: 'margin: 4px 0 0; line-height: 1.4; font-size: 12px;' }, [
										_t('Módulo ultraleve oficial do OpenWrt que roda em segundo plano consumindo quase zero de memória. Ele monitora a força do sinal de cada dispositivo conectado na casa e orquestra a troca suave entre múltiplos roteadores e entre as frequências de 2,4 GHz e 5 GHz (Band Steering).')
									])
								]),
								control
							]);
						})(),
						// 3. Potência Balanceada Anti-Sticky Client
						E('div', { class: 'ex-channel-mode-control', style: 'border-top: 1px solid rgba(127,127,127,.12); padding-top: 12px; margin-top: 12px;' }, [
							E('div', {}, [
								E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
									E('strong', {}, [_t('Potência Balanceada Anti-Sobreposição (Anti-Sticky Client)')]),
									E('span', { id: 'ex-txbalance-pill', class: 'ex-pill ' + (w.txBalanced ? 'online' : 'standby') }, [
										w.txBalanced ? _t('2.4G (15 dBm) / 5G (20 dBm)') : _t('PADRÃO')
									])
								]),
								E('small', { id: 'ex-txbalance-summary', class: 'ex-muted' }, [
									w.txBalanced
										? _t('Ativo • 2,4 GHz em potência moderada (15 dBm) e 5 GHz no máximo (20 dBm) para prevenir clientes presos.')
										: _t('Desativado • Rádios operando na potência padrão máxima do país.')
								]),
								E('p', { class: 'ex-muted', style: 'margin: 4px 0 0; line-height: 1.4; font-size: 12px;' }, [
									_t('Em casas com mais de um roteador, manter o 2,4 GHz no volume máximo faz com que o sinal atravesse várias paredes e "prenda" o celular em conexões lentas. Esta opção reduz a potência do 2,4 GHz para um nível moderado e eleva o 5 GHz para a potência máxima, equilibrando a cobertura e incentivando os aparelhos a utilizarem a banda mais rápida.')
								])
							]),
							E('label', { class: 'ex-switch' }, [
								E('input', {
									id: 'ex-txbalance-toggle',
									type: 'checkbox',
									checked: w.txBalanced ? '' : null,
									'aria-label': _t('Ativar Potência Balanceada'),
									change: L.bind(function(ev){ self.toggleTxBalance(ev.currentTarget); }, self)
								}),
								E('span', { class: 'ex-switch-slider' })
							])
						]),
						// 4. Enlace Mesh Sem Fio (802.11s)
						E('div', {
							class: 'ex-channel-mode-control ex-has-action',
							style: 'border-top: 1px solid rgba(127,127,127,.12); padding-top: 12px; margin-top: 12px;'
						}, [
							E('div', {}, [
								E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
									E('strong', {}, [_t('Enlace Mesh Sem Fio (802.11s)')]),
									E('span', { class: 'ex-pill ' + (w.meshActive ? 'online' : 'standby') }, [
										w.meshActive ? _t('MESH SEM FIO ATIVO') : _t('BACKHAUL CABEADO / STANDBY')
									])
								]),
								E('small', { class: 'ex-muted' }, [
									w.meshActive
										? _t('Ativo • Enlace criptografado pelo ar operando no rádio de 5 GHz.')
										: _t('Recomendação: Cabos Ethernet entre os roteadores garantem velocidade Gigabit total sem perda de rádio.')
								]),
								E('p', { class: 'ex-muted', style: 'margin: 4px 0 0; line-height: 1.4; font-size: 12px;' }, [
									_t('Se você puder passar um cabo de rede entre os roteadores (Backhaul Ethernet), essa sempre será a melhor opção. Se não houver como passar cabos, o enlace Mesh sem fio 802.11s interliga os aparelhos ARK Router automaticamente pelo ar.')
								])
							]),
							E('div', { class: 'ex-channel-mode-actions' }, [
								E('button', {
									class: 'ex-mini-button',
									style: 'font-weight: 700; white-space: nowrap;',
									click: L.bind(function(){ self.showMeshModal(); }, self)
								}, [w.meshActive ? _t('⚙ Gerenciar Mesh Sem Fio') : _t('🔗 Configurar Mesh Sem Fio')])
							])
						]),
						// 5. Motor do Sistema Wi-Fi (Smart Wi-Fi Enhancer)
						E('div', {
							id: 'ex-wifi-enhancer-container',
							class: 'ex-channel-mode-control ex-has-action',
							style: 'border-top: 1px solid rgba(127,127,127,.12); padding-top: 12px; margin-top: 12px;'
						}, [
							E('div', {}, [
								E('div', { style: 'display:flex; align-items:center; gap:8px; flex-wrap:wrap;' }, [
									E('strong', {}, [_t('Motor Avançado Wi-Fi (Daemon Hostapd & 802.11v)')]),
									E('span', { id: 'ex-enhancer-pill', class: 'ex-pill standby' }, [_t('CARREGANDO...')])
								]),
								E('small', { id: 'ex-enhancer-summary', class: 'ex-muted' }, [
									_t('Verificando arquitetura do daemon de rádio e suporte a BSS Transition...')
								]),
								E('p', { class: 'ex-muted', style: 'margin: 4px 0 0; line-height: 1.4; font-size: 12px;' }, [
									_t('Roteadores OpenWrt vêm de fábrica com o pacote básico (wpad-basic) sem 802.11v WNM compilado. O Smart Wi-Fi Enhancer detecta se o seu hardware possui memória RAM e Flash de sobra para promover o sistema para o motor completo wpad-mbedtls com roaming suave.')
								])
							]),
							E('div', { class: 'ex-channel-mode-actions', id: 'ex-enhancer-actions' }, [
								E('button', {
									id: 'ex-enhancer-btn',
									class: 'ex-mini-button',
									style: 'display:none; font-weight: 700; white-space: nowrap;',
									click: L.bind(function(){ self.showWifiEnhancerModal(); }, self)
								}, [_t('🚀 Turbinar Motor Wi-Fi')])
							])
						])
					])
				]);
				const meshCard = E('section', { class: 'ex-card ex-mesh-roaming-card', style: 'margin-bottom: 20px;' }, [
					meshTitle,
					meshBody
				]);
				const meshAccordion = setupCardAccordion({
					id: 'mesh',
					cardEl: meshCard,
					titleEl: meshTitle,
					bodyEl: meshBody,
					isActive: isMeshActive
				});
				meshTitleActions.appendChild(meshAccordion.expandBtn);
				return meshCard;
			})() : ''),
			(w.hasAnyWifi && typeof this.rrmCard === 'function' ? this.rrmCard(data) : ''),
			(function(){
				const isDevicesActive = true;
				const devicePill = E('span',{id:'ex-device-count',class:'ex-pill online'},[_t('0 conectados')]);
				const devicesTitleActions = E('div',{class:'ex-device-title-actions ex-card-title-actions'},[
					deviceSortControls,
					E('button',{
						id:'ex-device-flush-btn',
						class:'ex-mini-button ex-flush-btn',
						style:'display:none;align-items:center;gap:4px;min-height:40px;padding:0 12px;cursor:pointer;font-weight:600;font-size:0.75rem;border-radius:8px;background:rgba(239,68,68,0.12);color:#ef4444;border:1px solid rgba(239,68,68,0.25);user-select:none;-webkit-tap-highlight-color:transparent;',
						'title':_t('Limpar concessões de aparelhos desconectados ou MACs antigos'),
						'click':L.bind(function(){self.flushStaleLeases();},self)
					},[_t('🧹 Limpar inativos')]),
					devicePill
				]);
				const devicesTitle = E('div',{class:'ex-card-title'},[
					E('div',{},[
						E('span',{class:'ex-kicker'},[_t('DISPOSITIVOS')]),
						E('h3',{},[_t('Quem está conectado')])
					]),
					devicesTitleActions
				]);
				const devicesDetailsEl = E('details',{id:'ex-device-details',open:true,style:'border:none;background:transparent;padding:0;margin:0;'},[
					E('summary',{style:'display:none;'},[_t('Dispositivos')]),
					E('div',{id:'ex-secondary-routers-banner',style:'display:none;margin-bottom:12px;'}),
					E('div',{class:'ex-table-wrap'},[
						E('table',{class:'ex-device-table'},[
							E('thead',{},[
								E('tr',{},[
									E('th',{},[_t('Dispositivo')]),
									E('th',{class:'ex-hide-mobile'},[_t('Rede / sinal')]),
									E('th',{},[_t('Tráfego')]),
									E('th',{class:'ex-hide-mobile'},[_t('Total')]),
									E('th',{class:'ex-device-action-th'},[''])
								])
							]),
							E('tbody',{id:'ex-device-body'}),
							E('tbody',{id:'ex-device-empty'},[
								E('tr',{},[
									E('td',{colspan:5},[_t('Nenhum dispositivo conectado.')])
								])
							])
						])
					]),
					E('p',{class:'ex-muted ex-table-note'},[_t('A velocidade instantânea vem dos contadores do roteador; o total acumulado vem do nlbwmon. Quando esta lista está aberta, o ARK Router acelera a atualização automaticamente conforme a RAM disponível.')])
				]);
				const devicesBody = E('div', { class: 'ex-card-collapse-body' }, [
					E('div', { class: 'ex-card-collapse-inner' }, [
						devicesDetailsEl
					])
				]);
				const devicesCard = E('section',{class:'ex-card ex-devices'},[
					devicesTitle,
					devicesBody
				]);
				const devicesAccordion = setupCardAccordion({
					id: 'devices',
					cardEl: devicesCard,
					titleEl: devicesTitle,
					bodyEl: devicesBody,
					isActive: isDevicesActive,
					onToggle: function(expanded) {
						devicesDetailsEl.open = expanded;
						if (self.currentData) self.updateRefreshSummary(self.currentData);
						self.scheduleAdaptiveRefresh(0);
					}
				});
				devicesTitleActions.appendChild(devicesAccordion.expandBtn);
				return devicesCard;
			})(),
			this.adblockCard(),
			this.ksmbdCard(),
			this.wolCard(),
			this.wireguardCard(),
			this.zerotierCard(),
			speedifySection || '',
			E('section',{class:'ex-card ex-reboot-card'},[E('div',{},[E('span',{class:'ex-kicker'},[_t('SISTEMA')]),E('h3',{},[_t('Reiniciar o roteador')]),E('p',{class:'ex-muted'},[_t('Interrompe a internet por alguns minutos e encerra as sessões abertas.')])]),E('button',{class:'ex-reboot-button','click':L.bind(function(){this.requestReboot();},this)},[_t('Reiniciar…')])])
		]);
		if(!(this.feature('wifi')||{}).installed){const g=root.querySelector('.ex-wifi-grid'),c=root.querySelector('.ex-channel-card');if(g)g.remove();if(c)c.remove();}
		if(!(this.feature('temperature')||{}).installed){const t=root.querySelector('#ex-temperature');if(t&&t.closest('.ex-health-item'))t.closest('.ex-health-item').remove();const hi=root.querySelector('.ex-health-items');if(hi)hi.classList.add('compact-3');}
		if(!(this.feature('custom_qos')||{}).installed){const q=root.querySelector('#ex-qos-guest');if(q&&q.closest('.ex-row'))q.closest('.ex-row').remove();}
		if(!(this.feature('nlbwmon')||{}).installed){const note=root.querySelector('.ex-table-note');if(note)note.textContent=_t('O monitor de consumo não está instalado; a lista de dispositivos continua disponível, sem velocidade individual.');}
		this.setupV2CockpitLayout(root, data);
		translateTree(root);
		this.dashboardRoot=root;
		this._lastUserActivityAt = Date.now();
		if (this._lifecycleAbort) {
			try { this._lifecycleAbort.abort(); } catch(e) {}
		}
		if (typeof AbortController === 'function' && typeof document !== 'undefined') {
			this._lifecycleAbort = new AbortController();
			const actSig = this._lifecycleAbort.signal;
			let lastMoveCheck = 0;
			const markUserActive = L.bind(function(isMove) {
				const now = Date.now();
				if (isMove && (now - lastMoveCheck) < 2000) return;
				lastMoveCheck = now;
				const wasIdle = this._getIdleMs && this._getIdleMs() >= 180000;
				this._lastUserActivityAt = now;
				if (wasIdle && this.currentData) {
					this.updateRefreshSummary(this.currentData);
					this.scheduleAdaptiveRefresh(0);
				}
			}, this);
			['pointerdown', 'keydown', 'touchstart', 'wheel'].forEach(function(evName) {
				document.addEventListener(evName, function() { markUserActive(false); }, { passive: true, signal: actSig });
			});
			document.addEventListener('pointermove', function() { markUserActive(true); }, { passive: true, signal: actSig });
		}
		if(typeof window !== 'undefined'){ window.arkDashboard = this; window._arkActiveDashboard = this; }
		const deviceDetails=root.querySelector('#ex-device-details');
		if(deviceDetails)deviceDetails.addEventListener('toggle',L.bind(function(){if(this.currentData)this.updateRefreshSummary(this.currentData);this.scheduleAdaptiveRefresh(0);},this));
		if(typeof document !== 'undefined' && !window._arkVisibilityListenerAttached){
			window._arkVisibilityListenerAttached = true;
			document.addEventListener('visibilitychange', function(){
				const inst = window._arkActiveDashboard || window.arkDashboard;
				if (!inst) return;
				if(!document.hidden){
					inst._lastUserActivityAt = Date.now();
					if (typeof inst.updateClockAndDate === 'function') inst.updateClockAndDate();
					if(inst.refreshPaused){
						inst.refreshPaused = false;
						inst.scheduleAdaptiveRefresh(0);
					}
				}
				if (!document.hidden && !Object.keys(inst._featureMutationPending || {}).length) {
					const now = Date.now();
					if (!inst._lastVisibilityCapabilityCheck || now - inst._lastVisibilityCapabilityCheck > 5000) {
						inst._lastVisibilityCapabilityCheck = now;
						const request = inst.fetchCapabilities(true);
						const generation = inst._capabilityGeneration;
						request.then(function(caps) {
							if (inst._capabilityGeneration !== generation || Object.keys(inst._featureMutationPending || {}).length) return;
							inst.capabilities = caps;
							if (inst.currentData) inst.update(inst.currentData);
							if (typeof inst.refreshFeatureCenterRows === 'function') inst.refreshFeatureCenterRows();
						}).catch(function() {});
					}
				}
			});
		}
		this.update(data); this.scheduleAdaptiveRefresh();
		window.setTimeout(L.bind(function() {
			if (this.currentData) this.update(this.currentData);
		}, this), 0);
		if (typeof this.startClockTicker === 'function') {
			this.startClockTicker();
		}
		if (dashboardLanguage !== 'pt-br' && typeof translateTree === 'function') {
			translateTree(root);
		}
		if (typeof this.checkBackgroundUpdate === 'function') {
			window.setTimeout(L.bind(function() {
				this.checkBackgroundUpdate();
			}, this), 1000);
		}
		return root;
	},
	renderMwanRulesSection: function(data) {
		const self = this;
		const mwanCfg = values(data && data.mwanConfig);
		const torrentRule = mwanCfg.tor_src_tcp || mwanCfg.torrent_rule;
		const isTorrentActive = !!(torrentRule && String(torrentRule.enabled) !== '0');
		const rawTorrentPorts = (torrentRule && (torrentRule.dest_port || torrentRule.src_port)) || (mwanCfg.globals && mwanCfg.globals.torrent_ports) || '1024:8079,8081:8442,8444:65535';
		const rawTorrentIp = (torrentRule && torrentRule.src_ip) || (mwanCfg.globals && mwanCfg.globals.torrent_ip) || '0.0.0.0';
		const isWideMode = rawTorrentPorts.indexOf('1024') >= 0 && rawTorrentPorts.indexOf('65535') >= 0;
		const isClassicMode = rawTorrentPorts === '51413,6881:6999';
		let torrentSubtitle = '';
		if (isWideMode) {
			torrentSubtitle = _t('Modo Amplo Seguro (>64.500 portas com blindagem de serviços nobres) ativo nas 2 internets.');
		} else if (isClassicMode) {
			torrentSubtitle = _t('Modo Clássico (portas 51413 e 6881-6999) ativo nas 2 internets.');
		} else {
			torrentSubtitle = _t('Portas personalizadas ativas: %s').replace('%s', rawTorrentPorts);
		}

		if (rawTorrentIp && rawTorrentIp !== '0.0.0.0' && rawTorrentIp !== '0.0.0.0/0') {
			torrentSubtitle += _t(' • 🎯 Aparelho: %s').replace('%s', rawTorrentIp);
		} else {
			torrentSubtitle += _t(' • 🌐 Toda a Rede (0.0.0.0)');
		}

		const seen = {};
		const customRules = [];
		Object.keys(mwanCfg).forEach(function(k) {
			if (k.indexOf('ark_rule_') !== 0 && k.indexOf('pbr_') !== 0) return;
			const baseId = k.replace(/_[tu]$/, '');
			if (seen[baseId]) return;
			seen[baseId] = true;
			const r = Object.assign({}, mwanCfg[k]);
			r._id = baseId;
			if (k.match(/_[tu]$/)) {
				r.proto = 'tcp udp';
			}
			customRules.push(r);
		});

		const policyLabels = {
			'balanced': _t('⚖️ Balanceado (2 Links)'),
			'wan_only': _t('🔵 Somente WAN1'),
			'wan2_only': _t('🟣 Somente WAN2'),
			'wan_then_wan2': '🛡️ WAN1 ➔ WAN2',
			'wan2_then_wan': '🛡️ WAN2 ➔ WAN1'
		};

		const rulesElements = [];
		if (customRules.length === 0) {
			rulesElements.push(E('div', { class: 'ex-empty-state', style: 'padding: 14px; text-align: center; background: rgba(255,255,255,0.02); border-radius: 8px; border: 1px dashed rgba(255,255,255,0.08); margin-top: 8px;' }, [
				E('small', { class: 'ex-muted' }, [_t('Nenhuma regra personalizada cadastrada. Clique em "+ Nova Regra" para direcionar portas ou aparelhos específicos.')])
			]));
		} else {
			customRules.forEach(function(r) {
				const isEnabled = String(r.enabled) !== '0';
				const name = r.description || r._id.replace('ark_rule_', '').replace('pbr_', '');
				const proto = (r.proto || 'tcp udp').toUpperCase();
				const portText = r.dest_port ? _t('Portas: %s').replace('%s', r.dest_port) : (r.src_port ? _t('Porta Origem: %s').replace('%s', r.src_port) : _t('Todas as portas'));
				const ipText = r.src_ip ? ('IP: ' + r.src_ip) : _t('Todos os aparelhos');
				const polLabel = policyLabels[r.use_policy] || r.use_policy;

				rulesElements.push(E('div', {
					class: 'ex-channel-mode-control',
					style: 'margin-top: 8px; padding: 10px 12px; background: var(--ex-surface, rgba(127,127,127,0.06)); border: 1px solid rgba(127,127,127,0.16); border-radius: 8px; display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap;'
				}, [
					E('div', { style: 'flex: 1 1 auto; min-width: 200px;' }, [
						E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin-bottom: 3px;' }, [
							E('strong', { style: 'font-size: 13px; color: var(--ex-ink, inherit);' }, [name]),
							E('span', { class: 'ex-pill ' + (r.use_policy === 'balanced' ? 'online' : 'standby'), style: 'font-size: 11px; padding: 2px 8px;' }, [polLabel])
						]),
						E('small', { class: 'ex-muted', style: 'display: block; font-size: 12px;' }, [
							ipText + ' • ' + proto + ' • ' + portText
						])
					]),
					E('div', { style: 'display: flex; align-items: center; gap: 12px; flex: 0 0 auto;' }, [
						E('label', { class: 'ex-switch', style: 'margin: 0;' }, [
							E('input', {
								type: 'checkbox',
								checked: isEnabled ? '' : null,
								'aria-label': _t('Ativar ou desativar regra %s').replace('%s', function(){ return name; }),
								change: L.bind(function(ev){
									if (typeof self.toggleMwanRule === 'function') {
										self.toggleMwanRule(r._id, ev.currentTarget.checked, ev.currentTarget);
									}
								}, self)
							}),
							E('span', { class: 'ex-switch-slider' })
						]),
						E('button', {
							class: 'ex-mini-button',
							style: 'padding: 8px 12px; min-width: 44px; min-height: 44px; display: inline-flex; align-items: center; justify-content: center; background: rgba(239, 68, 68, 0.12); color: #ef4444; border: 1px solid rgba(239, 68, 68, 0.28); border-radius: 6px;',
							title: _t('Excluir regra %s').replace('%s', function(){ return name; }),
							click: L.bind(function(){
								if (typeof self.deleteMwanRule === 'function') {
									self.deleteMwanRule(r._id, name);
								}
							}, self)
						}, ['🗑️'])
					])
				]));
			}, self);
		}

		return E('details', { class: 'ex-mwan-rules-editor' }, [
			E('summary', { class: 'ex-mwan-rules-summary' }, [
				E('div', { style: 'display: flex; align-items: center; gap: 10px;' }, [
					E('span', { class: 'ex-mwan-summary-icon' }, ['🔀']),
					E('strong', {}, [_t('Regras Avançadas de Roteamento (Portas e IPs)')])
				]),
				E('span', { class: 'ex-mwan-summary-toggle' }, [
					E('span', { class: 'ex-mwan-summary-badge' }, [_t('Configurar')]),
					E('span', { class: 'ex-mwan-summary-arrow' }, ['▾'])
				])
			]),
			E('div', { class: 'ex-mwan-rules-body' }, [
				E('div', { style: 'display:flex;align-items:center;justify-content:space-between;gap:10px;margin-bottom:12px;flex-wrap:wrap;' }, [
					E('div', {}, [
						E('strong', { style: 'display:block;font-size:13px;' }, [_t('Roteamento por Política (PBR)')]),
						E('small', { class: 'ex-muted' }, [_t('Direcione portas específicas ou aparelhos para balanceamento ou para um link dedicado.')])
					]),
					E('button', {
						class: 'ex-mini-button',
						style: 'font-weight:700;padding:6px 14px;',
						click: L.bind(function() {
							if (typeof self.showAddMwanRuleModal === 'function') {
								self.showAddMwanRuleModal();
							}
						}, self)
					}, [_t('+ Nova Regra')])
				]),
				E('div', { class: 'ex-channel-mode-control', style: 'margin-bottom:10px;padding:10px 12px;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.07);border-radius:8px;display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;' }, [
					E('div', { style: 'flex: 1 1 auto; min-width: 220px;' }, [
						E('strong', {}, [_t('⚡ Acelerar BitTorrent / P2P nas 2 Internets')]),
						E('small', { class: 'ex-muted', style: 'display:block;margin-top:2px;' }, [
							isTorrentActive ? torrentSubtitle : _t('Balanceia conexões BitTorrent/P2P pelas 2 conexões simultaneamente.')
						])
					]),
					E('div', { style: 'display:flex;align-items:center;gap:10px;flex:0 0 auto;' }, [
						E('button', {
							class: 'ex-mini-button',
							style: 'padding: 4px 10px; font-size: 11.5px; font-weight: 700;',
							title: _t('Configurar portas e aparelho de aceleração BitTorrent'),
							click: L.bind(function() {
								if (typeof self.showMwanTorrentModal === 'function') {
									self.showMwanTorrentModal(rawTorrentPorts, rawTorrentIp);
								}
							}, self)
						}, [_t('⚙️ Portas')]),
						E('label', { class: 'ex-switch', style: 'margin:0;' }, [
							E('input', {
								id: 'ex-mwan-torrent-toggle',
								type: 'checkbox',
								checked: isTorrentActive ? '' : null,
								'aria-label': _t('Ativar ou desativar aceleração P2P'),
								change: L.bind(function(ev){
									if (typeof self.toggleMwanTorrentPreset === 'function') {
										self.toggleMwanTorrentPreset(ev.currentTarget, rawTorrentPorts, rawTorrentIp);
									}
								}, self)
							}),
							E('span', { class: 'ex-switch-slider' })
						])
					])
				]),
				E('div', { id: 'ex-mwan-custom-rules-list' }, rulesElements)
			])
		]);
	},
	renderV2DoctorStrip: function(data) {
		const self = this;
		const hw = (data && data.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const sil = hw.silicon || {};
		const silBadge = sil.hw_offload_capable ? 'PPE Offload' : 'Flowtable';
		return E('section', {
			id: 'ex-v2-doctor-strip',
			class: 'ex-v2-doctor-strip',
			'data-ark-panels': 'cockpit all'
		}, [
			E('div', { class: 'ex-v2-doctor-left' }, [
				E('span', { class: 'ex-v2-doctor-icon' }, ['🩺']),
				E('div', { class: 'ex-v2-doctor-copy' }, [
					E('strong', { id: 'ex-v2-doc-title' }, [_t('Ark Doctor: Subsistemas Saudáveis')]),
					E('small', { id: 'ex-v2-doc-sub' }, [_t('Kernel • %s • Auditoria contínua de subsistemas').replace('%s', silBadge)])
				])
			]),
			E('div', { class: 'ex-v2-doctor-actions' }, [
				E('button', {
					type: 'button',
					class: 'ex-v2-doc-btn secondary',
					click: L.bind(function() { self.showDoctorModal('diagnosis'); }, self)
				}, [_t('🔄 Diagnosticar')]),
				E('button', {
					type: 'button',
					class: 'ex-v2-doc-btn primary',
					click: L.bind(function() { self.showDoctorModal('diagnosis'); }, self)
				}, [_t('Ver Painel Ark Doctor ↗')])
			])
		]);
	},
	renderV2QuickStatusStrip: function(data) {
		const self = this;
		const isApQuick = isSatelliteOrAp(data);
		const makePill = function(icon, label, valueId, defaultVal, onClick, featureKey) {
			const attrs = {
				type: 'button',
				class: 'ex-v2-quick-pill',
				click: onClick
			};
			if (featureKey) attrs['data-ark-menu-feature'] = featureKey;
			return E('button', attrs, [
				E('span', { class: 'ex-v2-qp-icon' }, [icon]),
				E('span', { class: 'ex-v2-qp-label' }, [label + ':']),
				E('strong', { id: valueId, class: 'ex-v2-qp-val' }, [defaultVal])
			]);
		};
		return E('div', {
			id: 'ex-v2-quick-strip',
			class: 'ex-v2-quick-strip',
			'data-ark-panels': 'always'
		}, [
			!isApQuick ? makePill('🛡️', 'AdBlock', 'ex-v2-pill-adblock', _t('Ativo'), L.bind(function() { self.switchV2Panel('adblock', 'ex-adblock-section'); }, self), 'adblock') : null,
			!isApQuick ? makePill('⚡', 'QoS SQM', 'ex-v2-pill-sqm', _t('Ativo'), L.bind(function() { self.switchV2Panel('sqm_perf', 'ex-qos-section'); }, self), 'sqm') : null,
			makePill('📡', _t('Estabilidade'), 'ex-v2-pill-netwatch', _t('Pronto'), L.bind(function() { self.switchV2Panel('wan', 'ex-netwatch-section'); }, self), null),
			!isApQuick ? makePill('🧠', _t('Cache DNS'), 'ex-v2-pill-dns', 'RAM 0ms', L.bind(function() { self.openDnsTurboModal(); }, self), null) : null,
			makePill('🔒', 'WireGuard', 'ex-v2-pill-wg', _t('Standby'), L.bind(function() { self.switchV2Panel('wireguard', 'ex-wireguard-section'); }, self), 'wireguard'),
			makePill('🗄️', 'USB KSMBD', 'ex-v2-pill-ksmbd', _t('Pronto'), L.bind(function() { self.switchV2Panel('ksmbd', 'ex-ksmbd-section'); }, self), 'ksmbd'),
			makePill('⚡', 'Wake-on-LAN', 'ex-v2-pill-wol', _t('Pronto'), L.bind(function() { self.switchV2Panel('wol', 'ex-wol-section'); }, self), 'wol'),
			makePill('🚀', _t('Aceleração'), 'ex-v2-pill-accel', 'Flow Offload', L.bind(function() { self.showHardwareModal(); }, self), 'hardware_tune')
		].filter(Boolean));
	},
	renderV2SwitchPortsCard: function(data) {
		const portsGrid = E('div', { id: 'ex-v2-switch-ports-grid', class: 'ex-v2-switch-ports-grid' }, []);
		const card = E('section', {
			id: 'ex-v2-switch-ports-card',
			class: 'ex-card ex-v2-switch-ports-card',
			'data-ark-panels': 'cockpit wan all'
		}, [
			E('div', { class: 'ex-card-title' }, [
				E('div', {}, [
					E('span', { class: 'ex-kicker' }, [_t('TOPOLOGIA FÍSICA ETHERNET')]),
					E('h3', {}, [_t('🔌 Portas Físicas de Switch Ethernet & Conexões de Rede')]),
					E('small', { class: 'ex-muted' }, [_t('Status de enlace físico, duplex e velocidade negociada em hardware')])
				]),
				E('span', { id: 'ex-v2-ports-summary-pill', class: 'ex-pill online' }, [_t('PORTAS ATIVAS')])
			]),
			portsGrid
		]);
		return card;
	},
	renderV2CategoryTabs: function() {
		const self = this;
		const tabs = [
			{ id: 'all', icon: '🌟', label: _t('Todos') },
			{ id: 'wan', icon: '🌐', label: _t('Internet & WAN') },
			{ id: 'wifi', icon: '📶', label: _t('Wi-Fi & Redes') },
			{ id: 'devices', icon: '📱', label: _t('Dispositivos') },
			{ id: 'sqm_perf', icon: '⚡', label: _t('SQM & Desempenho') },
			{ id: 'security_usb', icon: '🛡️', label: _t('Segurança & USB') }
		];
		let currentActive = 'cockpit';
		try {
			currentActive = sessionStorage.getItem('ark_v2_active_panel') || 'cockpit';
		} catch(e) {}

		const tabButtons = tabs.map(function(t) {
			const isAct = (t.id === currentActive) || (t.id === 'all' && currentActive === 'cockpit');
			return E('button', {
				type: 'button',
				class: 'ex-cat-tab' + (isAct ? ' is-active' : ''),
				'data-cat': t.id,
				click: function() {
					self.switchV2Panel(t.id === 'all' ? 'all' : t.id);
				}
			}, [
				E('span', { class: 'ex-cat-tab-icon' }, [t.icon]),
				E('span', { class: 'ex-cat-tab-label' }, [t.label])
			]);
		});

		return E('nav', {
			id: 'ex-v2-category-tabs',
			class: 'ex-category-tabs',
			'data-ark-panels': 'always',
			'aria-label': _t('Filtro de seções do painel')
		}, tabButtons);
	},
	toggleV2MobileSidebar: function(forceState) {
		const sb = document.getElementById('ex-v2-sidebar');
		const bd = document.getElementById('ex-v2-sidebar-backdrop');
		if (!sb || !bd) return;
		const isOpen = sb.classList.contains('is-mobile-open');
		const next = (typeof forceState === 'boolean') ? forceState : !isOpen;
		sb.classList.toggle('is-mobile-open', next);
		bd.classList.toggle('is-open', next);
	},
	switchV2Panel: function(panelId, scrollTargetId) {
		const root = this.dashboardRoot || document.querySelector('.ex-dashboard');
		if (!root) return;
		const targetPanel = panelId || 'cockpit';
		root.setAttribute('data-active-v2-panel', targetPanel);
		try { sessionStorage.setItem('ark_v2_active_panel', targetPanel); } catch(e) {}
		this.toggleV2MobileSidebar(false);

		const panelLabels = {
			'cockpit': _t('📊 Cockpit Geral'),
			'wan': _t('🌐 Internet & Multi-WAN'),
			'wifi': '📶 Wi-Fi',
			'devices': _t('📱 Dispositivos'),
			'sqm_perf': _t('⚡ SQM CAKE & Desempenho'),
			'adblock': _t('🛡️ Bloqueador AdBlock'),
			'upnp_dmz': _t('🎮 NAT, Full Cone & Portas'),
			'wireguard': '🔒 WireGuard VPN',
			'zerotier': '🌐 ZeroTier SD-WAN',
			'speedify': '🚀 Speedify Bonding',
			'ksmbd': _t('🗄️ Servidor USB (NAS)'),
			'wol': '⚡ Wake-on-LAN (WoL)',
			'security_usb': _t('🛡️ Segurança, VPN & USB'),
			'all': _t('📋 Todos os Painéis')
		};
		const mobCurEl = document.getElementById('ex-v2-mobile-active-panel');
		if (mobCurEl && panelLabels[targetPanel]) {
			mobCurEl.textContent = panelLabels[targetPanel];
		}

		const navBtns = root.querySelectorAll('.ex-v2-nav-btn[data-panel]');
		Array.prototype.forEach.call(navBtns, function(btn) {
			if (btn.getAttribute('data-panel') === targetPanel) {
				btn.classList.add('is-active');
			} else {
				btn.classList.remove('is-active');
			}
		});

		const catTabs = root.querySelectorAll('.ex-cat-tab[data-cat]');
		Array.prototype.forEach.call(catTabs, function(tab) {
			const cat = tab.getAttribute('data-cat');
			const match = (cat === targetPanel) || (cat === 'all' && (targetPanel === 'all' || targetPanel === 'cockpit'));
			tab.classList.toggle('is-active', match);
		});

		const singleModulePanels = {
			'adblock': true,
			'upnp_dmz': true,
			'wireguard': true,
			'zerotier': true,
			'speedify': true,
			'ksmbd': true,
			'wol': true
		};
		const mainEl = root.querySelector('.ex-v2-main') || root;
		const items = mainEl.querySelectorAll('[data-ark-panels]');
		Array.prototype.forEach.call(items, function(el) {
			const panelsStr = el.getAttribute('data-ark-panels') || 'all';
			const list = panelsStr.split(/\s+/);
			const visible = (targetPanel === 'all') || (list.indexOf('always') !== -1) || (list.indexOf(targetPanel) !== -1);
			if (visible) {
				el.classList.remove('ark-v2-panel-hidden');
				if (singleModulePanels[targetPanel] && list.indexOf(targetPanel) !== -1 && el.classList.contains('is-collapsed')) {
					const toggleBtn = el.querySelector('.ex-accordion-toggle-btn');
					if (toggleBtn) toggleBtn.click();
				}
			} else {
				el.classList.add('ark-v2-panel-hidden');
			}
		});
		if ((targetPanel === 'wan' || targetPanel === 'upnp_dmz' || targetPanel === 'all') && typeof this.updateNatStatus === 'function') this.updateNatStatus();

		if (scrollTargetId) {
			window.setTimeout(function() {
				let targetEl = document.getElementById(scrollTargetId);
				if (!targetEl && scrollTargetId.indexOf('-card') !== -1) {
					targetEl = document.getElementById(scrollTargetId.indexOf('wan') !== -1 ? 'ex-wans-grid-section' : 'ex-lan-ports-section');
				}
				if (targetEl) {
					if (targetEl.classList.contains('is-collapsed')) {
						const toggleBtn = targetEl.querySelector('.ex-accordion-toggle-btn');
						if (toggleBtn) toggleBtn.click();
					}
					targetEl.scrollIntoView({ behavior: 'smooth', block: 'start' });
					targetEl.classList.remove('ex-card-target-flash');
					void targetEl.offsetWidth;
					targetEl.classList.add('ex-card-target-flash');
					window.setTimeout(function() {
						targetEl.classList.remove('ex-card-target-flash');
					}, 2400);
				}
			}, 40);
		}
	},
	renderV2CockpitStatusOverview: function(data) {
		const self = this;
		const isApOverview = isSatelliteOrAp(data);
		const isHubOverview = isHubMode(data);
		const dhcpValsOverview = values(data && data.dhcpConfig);
		const dhcpOffOverview = isApOverview || isHubOverview || !!(dhcpValsOverview && dhcpValsOverview.lan && String(dhcpValsOverview.lan.ignore) === '1');
		const lanPillInitClass = dhcpOffOverview ? 'standby' : 'online';
		const lanPillInitText = isHubOverview ? _t('MODO HUB L2') : (isApOverview ? _t('PONTE L2') : (dhcpOffOverview ? _t('DHCP DESATIVADO') : _t('DHCP ATIVO')));
		const makeRow = function(label, valId, defaultVal) {
			return E('div', { class: 'ex-v2-stat-row' }, [
				E('span', { class: 'ex-v2-stat-k' }, [label]),
				E('strong', { id: valId, class: 'ex-v2-stat-v' }, [defaultVal])
			]);
		};
		return E('section', {
			id: 'ex-v2-cockpit-status-overview',
			class: 'ex-v2-cockpit-status-overview',
			'data-ark-panels': 'cockpit'
		}, [
			E('div', { class: 'ex-card ex-v2-stat-card' }, [
				E('div', { class: 'ex-v2-stat-head' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('CONECTIVIDADE EXTERNA')]),
						E('h3', {}, [_t('🌐 Status da Internet & Multi-WAN')])
					]),
					E('span', { id: 'ex-v2-stat-wan-pill', class: 'ex-pill online' }, [_t('ONLINE')])
				]),
				E('div', { class: 'ex-v2-stat-body' }, [
					makeRow(_t('WAN 1 (Principal)'), 'ex-v2-stat-wan1', _t('Conectado')),
					makeRow(_t('WAN 2 (Secundária)'), 'ex-v2-stat-wan2', _t('Standby / Failover')),
					makeRow(_t('Modo Multi-WAN'), 'ex-v2-stat-mwan', _t('Failover Automático'))
				]),
				E('button', {
					type: 'button',
					class: 'ex-v2-stat-jump-btn',
					click: L.bind(function() { self.switchV2Panel('wan'); }, self)
				}, [_t('⚙️ Editar em Internet & Multi-WAN →')])
			]),
			E('div', { class: 'ex-card ex-v2-stat-card' }, [
				E('div', { class: 'ex-v2-stat-head' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('RÁDIOS SEM FIO')]),
						E('h3', {}, [_t('📶 Status do Wi-Fi')])
					]),
					E('span', { id: 'ex-v2-stat-wifi-pill', class: 'ex-pill online' }, [_t('ATIVO')])
				]),
				E('div', { class: 'ex-v2-stat-body' }, [
					makeRow(_t('Rede Principal (SSID)'), 'ex-v2-stat-ssid', 'ARK Router'),
					makeRow(_t('Rede de Visitantes'), 'ex-v2-stat-guest', _t('Isolada')),
					makeRow(_t('Clientes Sem Fio'), 'ex-v2-stat-wifi-clients', _t('0 conectados'))
				]),
				E('button', {
					type: 'button',
					class: 'ex-v2-stat-jump-btn',
					click: L.bind(function() { self.switchV2Panel('wifi'); }, self)
				}, [_t('⚙️ Editar em Wi-Fi →')])
			]),
			E('div', { class: 'ex-card ex-v2-stat-card' }, [
				E('div', { class: 'ex-v2-stat-head' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('REDE LOCAL & CLIENTES')]),
						E('h3', {}, [_t('📱 Dispositivos & LAN')])
					]),
					E('span', { id: 'ex-v2-stat-lan-pill', class: 'ex-pill ' + lanPillInitClass }, [lanPillInitText])
				]),
				E('div', { class: 'ex-v2-stat-body' }, [
					makeRow(_t('Gateway LAN'), 'ex-v2-stat-lan-ip', '192.168.1.1'),
					makeRow(_t('Dispositivos Ativos'), 'ex-v2-stat-dev-count', _t('0 online')),
					E('button', {
						type: 'button',
						id: 'ex-v2-stat-sqm-btn',
						class: 'ex-v2-stat-row ex-v2-stat-row-link',
						style: 'width:100%;background:transparent;border:none;padding:6px 0;min-height:40px;display:flex;align-items:center;justify-content:space-between;gap:8px;cursor:pointer;text-align:left;color:inherit;',
						click: L.bind(function() { self.switchV2Panel('sqm_perf', 'ex-qos-section'); }, self)
					}, [
						E('span', { class: 'ex-v2-stat-k' }, [_t('Controle de Filas (SQM)')]),
						E('span', { style: 'display:inline-flex;align-items:center;gap:6px;' }, [
							E('strong', { id: 'ex-v2-stat-sqm', class: 'ex-v2-stat-v' }, [_t('CAKE Ativo')]),
							E('span', { class: 'ex-muted', 'aria-hidden': 'true' }, ['→'])
						])
					])
				]),
				E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;' }, [
					E('button', {
						type: 'button',
						id: 'ex-v2-jump-sqm-btn',
						class: 'ex-v2-stat-jump-btn',
						style: 'min-height:40px;',
						click: L.bind(function() { self.switchV2Panel('sqm_perf', 'ex-qos-section'); }, self)
					}, [_t('⚡ Configurar SQM →')]),
					E('button', {
						type: 'button',
						class: 'ex-v2-stat-jump-btn',
						style: 'min-height:40px;',
						click: L.bind(function() { self.switchV2Panel('devices'); }, self)
					}, [_t('⚙️ Gerenciar em Dispositivos →')])
				])
			])
		]);
	},
	setupV2CockpitLayout: function(root, data) {
		if (!root || root.classList.contains('ex-v2-cockpit-layout')) return;
		const self = this;
		this.dashboardRoot = root;
		root.classList.add('ex-v2-cockpit-layout');

		const children = Array.prototype.slice.call(root.children);
		children.forEach(function(el) {
			if (!el || !el.classList) return;
			let panels = 'all';
			let assignId = '';
			let featureKey = '';
			const txt = el.textContent || '';
			if (el.classList.contains('ex-hero') || el.id === 'ex-update-banner-container' || el.id === 'ex-doctor-banner' || el.classList.contains('ex-health-strip')) {
				panels = 'always';
			} else if (el.querySelector && (el.querySelector('#ex-perf-active-badge') || el.querySelector('#ex-dns-turbo-toggle'))) {
				panels = 'sqm_perf all';
				assignId = 'ex-perf-section';
			} else if (el.querySelector && el.querySelector('#ex-download')) {
				panels = 'cockpit all';
				assignId = 'ex-live-rates-grid';
			} else if (el.classList.contains('ex-history-grid') || el.id === 'ex-history-samples') {
				panels = 'cockpit all';
				featureKey = 'history';
			} else if (el.classList.contains('ex-autowan-card')) {
				panels = 'wan all';
				assignId = 'ex-autowan-section';
				featureKey = 'autowan';
			} else if (el.id === 'ex-starlink-global-panel' || el.classList.contains('ex-starlink-panel')) {
				panels = 'wan all';
			} else if (el.querySelector && (el.querySelector('.ex-wan-card') || el.querySelector('#ex-ap-uplink-status'))) {
				panels = 'wan all';
				assignId = 'ex-wans-grid-section';
			} else if (el.classList.contains('ex-mwan-control')) {
				panels = 'wan all';
				assignId = 'ex-mwan-section';
				featureKey = 'mwan3';
			} else if (el.id === 'ex-netwatch-section' || el.classList.contains('ex-netwatch-card')) {
				panels = 'wan all';
				assignId = 'ex-netwatch-section';
			} else if (el.id === 'ex-qos-section' || el.classList.contains('ex-qos-card')) {
				panels = 'sqm_perf all';
				assignId = 'ex-qos-section';
				featureKey = 'sqm';
			} else if (el.classList.contains('ex-lan-config-card')) {
				panels = 'wan all';
				assignId = 'ex-lan-config-section';
			} else if (el.classList.contains('ex-nat-card')) {
				panels = 'upnp_dmz wan security_usb all';
				assignId = 'ex-nat-section';
			} else if (el.classList.contains('ex-upnp-card')) {
				panels = 'upnp_dmz wan security_usb all';
				assignId = 'ex-upnp-section';
				featureKey = 'upnp';
			} else if (el.classList.contains('ex-dmz-card')) {
				panels = 'upnp_dmz wan security_usb all';
				assignId = 'ex-dmz-section';
			} else if (el.classList.contains('ex-lan-block')) {
				panels = 'wan all';
				assignId = 'ex-lan-ports-section';
			} else if (el.classList.contains('ex-wifi-block') || el.classList.contains('ex-wifi-card')) {
				panels = 'wifi all';
				assignId = 'ex-wifi-networks-section';
			} else if (el.querySelector && el.querySelector('#ex-main-clients')) {
				panels = 'wifi devices all';
				assignId = 'ex-wifi-clients-summary';
			} else if (el.classList.contains('ex-channel-card')) {
				panels = 'wifi all';
				assignId = 'ex-wifi-channels-section';
			} else if (el.classList.contains('ex-wifi6-card')) {
				panels = 'wifi all';
				assignId = 'ex-wifi6-accel-section';
			} else if (el.classList.contains('ex-mesh-roaming-card')) {
				panels = 'wifi all';
				assignId = 'ex-wifi-mesh-section';
			} else if (el.id === 'ex-wifi-rrm-section' || el.classList.contains('ex-rrm-card')) {
				panels = 'wifi all';
				assignId = 'ex-wifi-rrm-section';
			} else if (el.classList.contains('ex-devices')) {
				panels = 'devices all';
				assignId = 'ex-devices-section';
			} else if (el.id === 'ex-ksmbd-card' || el.classList.contains('ex-ksmbd-card')) {
				panels = 'ksmbd security_usb all';
				assignId = 'ex-ksmbd-section';
				featureKey = 'ksmbd';
			} else if (el.id === 'ex-wol-card' || el.classList.contains('ex-wol-card')) {
				panels = 'wol devices security_usb all';
				assignId = 'ex-wol-section';
				featureKey = 'wol';
			} else if (txt.indexOf('WireGuard') !== -1) {
				panels = 'wireguard security_usb all';
				assignId = 'ex-wireguard-section';
				featureKey = 'wireguard';
			} else if (el.classList.contains('ex-remote-card') || txt.indexOf('ZeroTier') !== -1) {
				panels = 'zerotier security_usb all';
				assignId = 'ex-zerotier-section';
				featureKey = 'zerotier';
			} else if (el.classList.contains('ex-speedify-card')) {
				panels = 'speedify wan security_usb all';
				assignId = 'ex-speedify-section';
				featureKey = 'speedify';
			} else if (el.classList.contains('ex-reboot-card')) {
				panels = 'sqm_perf security_usb all';
				assignId = 'ex-reboot-section';
			} else if (el.classList.contains('ex-adblock-card') || txt.indexOf('Bloqueador de Anúncios') !== -1 || txt.indexOf('Ad Blocker') !== -1 || txt.indexOf('Bloqueador de Anuncios') !== -1) {
				panels = 'adblock security_usb all';
				assignId = 'ex-adblock-section';
				featureKey = 'adblock';
			}
			el.setAttribute('data-ark-panels', panels);
			if (assignId && !el.id) el.id = assignId;
			if (featureKey) el.setAttribute('data-ark-feature', featureKey);
		});

		const arkVersion = ((this.capabilities && this.capabilities.update) || {}).current || '2.0.1';
		const luciOverviewHref = (typeof L !== 'undefined' && typeof L.url === 'function') ? L.url('admin/status/overview') : '/cgi-bin/luci/admin/status/overview';
		const arkTelemetryHref = (typeof L !== 'undefined' && typeof L.url === 'function') ? L.url('admin/status/ark-telemetry') : '/cgi-bin/luci/admin/status/ark-telemetry';

		const mobileBarEl = E('div', {
			class: 'ex-v2-mobile-bar',
			'data-ark-panels': 'always'
		}, [
			E('button', {
				type: 'button',
				class: 'ex-v2-mobile-menu-btn',
				click: function() { self.toggleV2MobileSidebar(); }
			}, [_t('☰ Menu')]),
			E('span', { id: 'ex-v2-mobile-active-panel', class: 'ex-v2-mobile-active-panel' }, [_t('📊 Cockpit Geral')]),
			E('a', {
				class: 'ex-v2-mobile-luci-btn',
				href: luciOverviewHref,
				style: 'text-decoration:none;'
			}, ['💻 LuCI ↗'])
		]);

		const mainEl = E('div', { class: 'ex-v2-main' }, [mobileBarEl]);
		const quickStripEl = this.renderV2QuickStatusStrip(data);
		const categoryTabsEl = this.renderV2CategoryTabs();
		const statusOverviewEl = this.renderV2CockpitStatusOverview(data);
		const switchPortsCardEl = this.renderV2SwitchPortsCard(data);

		children.forEach(function(el) {
			mainEl.appendChild(el);
			if (el.classList && el.classList.contains('ex-health-strip')) {
				mainEl.appendChild(quickStripEl);
				mainEl.appendChild(categoryTabsEl);
				mainEl.appendChild(statusOverviewEl);
			}
			if (el.id === 'ex-history-samples') {
				mainEl.appendChild(switchPortsCardEl);
			}
		});
		if (!switchPortsCardEl.parentNode) {
			const ratesGrid = mainEl.querySelector('#ex-live-rates-grid');
			if (ratesGrid && ratesGrid.nextSibling) {
				mainEl.insertBefore(switchPortsCardEl, ratesGrid.nextSibling);
			} else {
				mainEl.appendChild(switchPortsCardEl);
			}
		}

		const heroActions = mainEl.querySelector('.ex-hero-actions');
		if (heroActions) {
			heroActions.appendChild(E('button', {
				type: 'button',
				id: 'ex-hero-dev-mode-btn',
				class: 'ex-hero-feature-button ex-hero-dev-badge',
				style: 'display:none;background:rgba(245,158,11,0.18);color:#fbbf24;border-color:rgba(245,158,11,0.5);font-weight:800;',
				title: _t('Modo Desenvolvedor (DEV Mode) ativo: exibindo todos os menus ocultos e plugins não instalados. Clique para gerenciar em Recursos.'),
				click: function() { self.showFeatureCenter(); }
			}, ['🛠️ DEV ON']));
		}

		const navBtn = function(panelId, icon, label, badgeId, badgeText, featureKey) {
			const attrs = {
				type: 'button',
				id: 'ex-v2-nav-' + panelId,
				class: 'ex-v2-nav-btn' + (panelId === 'cockpit' ? ' is-active' : ''),
				'data-panel': panelId,
				click: L.bind(function() { self.switchV2Panel(panelId); }, self)
			};
			if (featureKey) {
				attrs['data-ark-menu-feature'] = featureKey;
				attrs['data-default-badge'] = badgeText || '';
			}
			return E('button', attrs, [
				E('span', { class: 'ex-v2-nav-left' }, [
					E('span', { class: 'ex-v2-nav-icon' }, [icon]),
					E('span', { class: 'ex-v2-nav-label' }, [label])
				]),
				(badgeText || featureKey) ? E('span', { id: badgeId || null, class: 'ex-v2-nav-badge' }, [badgeText || '']) : ''
			]);
		};
		const actionNavBtn = function(icon, label, badgeText, onClick, badgeId) {
			return E('button', {
				type: 'button',
				class: 'ex-v2-nav-btn ex-v2-nav-action',
				click: function() { self.toggleV2MobileSidebar(false); onClick(); }
			}, [
				E('span', { class: 'ex-v2-nav-left' }, [
					E('span', { class: 'ex-v2-nav-icon' }, [icon]),
					E('span', { class: 'ex-v2-nav-label' }, [label])
				]),
				badgeText ? E('span', { id: badgeId || null, class: 'ex-v2-nav-badge action' }, [badgeText]) : ''
			]);
		};

		const sidebarBackdropEl = E('div', {
			id: 'ex-v2-sidebar-backdrop',
			class: 'ex-v2-sidebar-backdrop',
			click: function() { self.toggleV2MobileSidebar(false); }
		});

		const sidebarEl = E('aside', { id: 'ex-v2-sidebar', class: 'ex-v2-sidebar', 'aria-label': _t('Menu Lateral ARK Router') }, [
			E('div', { class: 'ex-v2-brand' }, [
				E('div', { class: 'ex-v2-brand-logo' }, ['⚡']),
				E('div', { class: 'ex-v2-brand-copy' }, [
					E('div', { style: 'display:flex;align-items:center;gap:6px;flex-wrap:wrap;' }, [
						E('strong', {}, ['ARK Router']),
						E('span', { id: 'ex-v2-dev-mode-pill', class: 'ex-v2-dev-pill', style: 'display:none;' }, ['🛠️ DEV'])
					]),
					E('span', { class: 'ex-v2-brand-ver' }, ['v' + arkVersion + ' Pro (V2)'])
				]),
				E('button', {
					type: 'button',
					class: 'ex-v2-sidebar-close-btn',
					click: function() { self.toggleV2MobileSidebar(false); }
				}, ['✕'])
			]),
			E('div', { class: 'ex-v2-nav-group' }, [
				E('div', { class: 'ex-v2-nav-group-title' }, [_t('PAINÉIS OPERACIONAIS')]),
				navBtn('cockpit', '📊', _t('Cockpit Geral'), 'ex-v2-nav-cockpit-badge', _t('AO VIVO')),
				E('a', {
					id: 'ex-v2-nav-telemetry',
					class: 'ex-v2-nav-btn ex-v2-nav-action',
					href: arkTelemetryHref,
					style: 'text-decoration:none;',
					click: function() {
						self.toggleV2MobileSidebar(false);
						if (typeof self._stopLifecycleTimers === 'function') self._stopLifecycleTimers();
					}
				}, [
					E('span', { class: 'ex-v2-nav-left' }, [
						E('span', { class: 'ex-v2-nav-icon' }, ['📈']),
						E('span', { class: 'ex-v2-nav-label' }, [_t('Telemetria em Tempo Real')])
					]),
					E('span', { class: 'ex-v2-nav-badge action' }, ['LIVE ↗'])
				]),
				navBtn('wan', '🌐', _t('Internet & Multi-WAN'), 'ex-v2-nav-wan-badge', isSatelliteOrAp(data) ? (isHubMode(data) ? 'HUB' : 'AP') : (getActiveWanList(data).length >= 2 ? 'DUAL' : 'WAN')),
				navBtn('wifi', '📶', 'Wi-Fi', 'ex-v2-nav-wifi-badge', ''),
				navBtn('devices', '📱', _t('Dispositivos'), 'ex-v2-nav-devices-badge', '0')
			]),
			E('div', { class: 'ex-v2-nav-group' }, [
				E('div', { class: 'ex-v2-nav-group-title' }, [_t('OTIMIZAÇÃO, REDE & SEGURANÇA')]),
				navBtn('sqm_perf', '⚡', _t('SQM CAKE & Desempenho'), 'ex-v2-nav-sqm-badge', isSatelliteOrAp(data) ? 'L2' : ((typeof this.isGamerSqmEnabled === 'function' && this.isGamerSqmEnabled(data)) ? _t('ATIVO') : 'OFF')),
				navBtn('adblock', '🛡️', _t('Bloqueador AdBlock'), 'ex-v2-nav-adblock-badge', 'DNS', 'adblock'),
				navBtn('upnp_dmz', '🎮', _t('NAT, Full Cone & Portas'), 'ex-v2-nav-upnp-badge', 'NAT', 'upnp'),
				navBtn('wireguard', '🔒', 'WireGuard VPN', 'ex-v2-nav-wg-badge', 'VPN', 'wireguard'),
				navBtn('zerotier', '🌐', 'ZeroTier SD-WAN', 'ex-v2-nav-zt-badge', 'MESH', 'zerotier'),
				navBtn('speedify', '🚀', 'Speedify Bonding', 'ex-v2-nav-sp-badge', 'BOND', 'speedify'),
				navBtn('ksmbd', '🗄️', _t('Servidor USB (NAS)'), 'ex-v2-nav-ksmbd-badge', 'SMB', 'ksmbd'),
				navBtn('wol', '⚡', 'Wake-on-LAN (WoL)', 'ex-v2-nav-wol-badge', 'WOL', 'wol'),
				navBtn('all', '📋', _t('Mostrar Tudo (Lista)'), 'ex-v2-nav-all-badge', _t('TODOS'))
			]),
			E('div', { class: 'ex-v2-nav-group' }, [
				E('div', { class: 'ex-v2-nav-group-title' }, [_t('MÓDULOS & SISTEMA')]),
				actionNavBtn('🩺', _t('Ark Doctor & Autocura'), 'CHECKS', L.bind(function() { self.showDoctorModal('diagnosis'); }, self), 'ex-v2-nav-doctor-badge'),
				actionNavBtn('📦', _t('Central de Plugins'), _t('LOJA'), L.bind(function() { self.showFeatureCenter(); }, self)),
				actionNavBtn('🔍', _t('Hardware & Silício'), 'SPECS', L.bind(function() { self.showHardwareModal(); }, self))
			]),
			E('div', { class: 'ex-v2-nav-group' }, [
				E('div', { class: 'ex-v2-nav-group-title' }, [_t('OPENWRT NATIVO (LUCI)')]),
				E('a', {
					id: 'ex-v2-nav-openwrt-native',
					class: 'ex-v2-nav-btn ex-v2-nav-action ex-v2-nav-luci-link',
					href: luciOverviewHref,
					style: 'text-decoration:none;'
				}, [
					E('span', { class: 'ex-v2-nav-left' }, [
						E('span', { class: 'ex-v2-nav-icon' }, ['💻']),
						E('span', { class: 'ex-v2-nav-label' }, [_t('Interface OpenWrt (Tema Ark)')])
					]),
					E('span', { class: 'ex-v2-nav-badge luci' }, ['↗'])
				])
			]),
			E('div', { class: 'ex-v2-sidebar-footer' }, [
				E('button', {
					type: 'button',
					class: 'ex-v2-reboot-btn',
					click: L.bind(function() { self.toggleV2MobileSidebar(false); self.requestReboot(); }, self)
				}, [_t('🔄 Reiniciar Roteador')])
			])
		]);

		const luciDrawerNodes = this.renderV2LuciDrawer();

		root.appendChild(sidebarBackdropEl);
		root.appendChild(sidebarEl);
		root.appendChild(mainEl);
		root.appendChild(luciDrawerNodes.backdrop);
		root.appendChild(luciDrawerNodes.drawer);

		if (typeof window !== 'undefined') {
			window.arkSwitchV2Panel = L.bind(this.switchV2Panel, this);
			window.toggleLuciDrawer = L.bind(this.toggleV2LuciDrawer, this);
		}
		this.applyFeatureVisibilityAndLifecycle(root);
		let savedPanel = 'cockpit';
		try {
			savedPanel = sessionStorage.getItem('ark_v2_active_panel') || 'cockpit';
		} catch(e) {}
		this.switchV2Panel(savedPanel);
		this.updateV2CockpitStatus(data);
	},
	_pluginLifecycleSig: function(key, compact) {
		const f = (this.feature && this.feature(key)) || {};
		const devMode = (typeof this.isDevMode === 'function') ? this.isDevMode() : false;
		const langNow = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage) || 'pt-br';
		return [
			key,
			compact ? '1' : '0',
			f.installed ? '1' : '0',
			f.active ? '1' : '0',
			f.user_disabled ? '1' : '0',
			f.user_removed ? '1' : '0',
			f.installable === false ? '0' : '1',
			f.package || '',
			devMode ? '1' : '0',
			langNow
		].join('|');
	},
	renderPluginLifecycleBar: function(key, compact) {
		const self = this;
		const meta = (typeof FEATURE_META !== 'undefined' && FEATURE_META[key]) || { name: key, canToggle: true, canRemove: true };
		const f = (this.feature && this.feature(key)) || {};
		const installed = !!f.installed;
		const active = !!f.active;
		const devMode = (typeof this.isDevMode === 'function') ? this.isDevMode() : false;
		const sig = this._pluginLifecycleSig(key, compact);

		if (!installed) {
			return E('div', {
				class: 'ex-plugin-lifecycle-bar is-uninstalled' + (compact ? ' is-compact' : ''),
				'data-lifecycle-key': key,
				'data-ark-lc-sig': sig
			}, [
				E('div', { class: 'ex-plc-copy' }, [
					E('div', { class: 'ex-plc-badges' }, [
						E('span', { class: 'ex-plc-badge uninstalled' }, [_t('📦 PLUGIN NÃO INSTALADO')]),
						devMode ? E('span', { class: 'ex-plc-badge dev' }, [_t('🛠️ VISÍVEL EM MODO DEV')]) : '',
						f.user_removed ? E('span', { class: 'ex-plc-badge memory' }, [_t('💾 REMOVIDO PELO USUÁRIO')]) : ''
					]),
					E('strong', { class: 'ex-plc-title' }, [_t('Deseja instalar %s nesta seção?').replace('%s', meta.name)]),
					E('small', { class: 'ex-plc-desc' }, [
						f.package ? _t('%s • Pacote: %s').replace('%s', meta.description || '').replace('%s', f.package) : (meta.description || '')
					])
				]),
				E('div', { class: 'ex-plc-actions' }, [
					E('button', {
						type: 'button',
						class: 'ex-plc-btn install',
						click: function(ev) {
							ev.stopPropagation();
							self.installFeature(key);
						}
					}, [_t('📥 Instalar %s').replace('%s', meta.name)])
				])
			]);
		}

		const statusLabel = active
			? _t('🟢 Recurso Instalado & Ativo')
			: (f.user_disabled ? _t('⏸️ Desativado pelo Usuário (Escolha Lembrada)') : _t('⏸️ Instalado (Em Espera / Standby)'));
		const statusClass = active ? 'online' : 'standby';

		const actionBtns = [];
		if (meta.canToggle) {
			actionBtns.push(E('button', {
				type: 'button',
				class: 'ex-plc-btn ' + (active ? 'disable' : 'enable'),
				title: active ? _t('Desativar com limpeza segura de filas/regras e lembrar após atualização') : _t('Ativar recurso e sincronizar subsistemas'),
				click: function(ev) {
					ev.stopPropagation();
					self.toggleFeatureState(key, !active);
				}
			}, [active ? _t('⏸️ Desativar') : _t('▶️ Ativar')]));
		}
		if (meta.canRemove && !meta.nativeDaemon) {
			actionBtns.push(E('button', {
				type: 'button',
				class: 'ex-plc-btn remove',
				title: _t('Desativar com segurança, reverter regras e desinstalar pacote do roteador'),
				click: function(ev) {
					ev.stopPropagation();
					self.removeFeature(key);
				}
			}, [_t('🗑️ Remover')]));
		}

		return E('div', {
			class: 'ex-plugin-lifecycle-bar is-installed' + (compact ? ' is-compact' : ''),
			'data-lifecycle-key': key,
			'data-ark-lc-sig': sig
		}, [
			E('div', { class: 'ex-plc-copy' }, [
				E('div', { class: 'ex-plc-badges' }, [
					E('span', { class: 'ex-plc-badge ' + statusClass }, [statusLabel]),
					devMode ? E('span', { class: 'ex-plc-badge dev' }, ['🛠️ DEV']) : ''
				]),
				E('small', { class: 'ex-plc-desc' }, [
					meta.cautionNote || _t('Ajustes de ativação e desativação gerenciados com segurança e memória pós-atualização.')
				])
			]),
			E('div', { class: 'ex-plc-actions' }, actionBtns)
		]);
	},
	applyFeatureVisibilityAndLifecycle: function(rootEl) {
		const root = rootEl || this.dashboardRoot || document.querySelector('.ex-dashboard');
		if (!root) return;
		const self = this;
		const devMode = (typeof this.isDevMode === 'function') ? this.isDevMode() : false;
		const showUninst = (typeof this.isShowUninstalledMenus === 'function') ? this.isShowUninstalledMenus() : false;

		root.classList.toggle('is-ark-dev-mode', devMode);

		const heroDevBtn = root.querySelector('#ex-hero-dev-mode-btn');
		if (heroDevBtn) heroDevBtn.style.display = devMode ? 'inline-flex' : 'none';
		const sbDevPill = root.querySelector('#ex-v2-dev-mode-pill');
		if (sbDevPill) sbDevPill.style.display = devMode ? 'inline-flex' : 'none';

		// 1. Inject/update lifecycle bars and visibility on [data-ark-feature] sections
		const featureSections = root.querySelectorAll('[data-ark-feature]');
		Array.prototype.forEach.call(featureSections, function(sec) {
			const key = sec.getAttribute('data-ark-feature');
			if (!key) return;
			const meta = (typeof FEATURE_META !== 'undefined' && FEATURE_META[key]) || {};
			const f = (self.feature && self.feature(key)) || {};
			const installed = !!f.installed;
			const active = !!f.active;

			if (key === 'history') {
				const shouldHideHist = !devMode && (!installed || !active);
				sec.classList.toggle('ark-feature-uninstalled-hidden', shouldHideHist);
				return;
			}

			// Determine if this section should be hidden when uninstalled/disabled
			let shouldHide = false;
			if (!devMode) {
				if (meta.nativeDaemon) {
					shouldHide = !!f.user_disabled || !!f.user_removed;
				} else if (!installed) {
					if (key === 'upnp') {
						shouldHide = !!f.user_removed || !!f.hidden;
					} else {
						shouldHide = !showUninst || !!f.user_removed || !!f.hidden;
					}
				}
			}
			sec.classList.toggle('ark-feature-uninstalled-hidden', shouldHide);
			sec.classList.toggle('is-dev-uninstalled', devMode && !installed);

			// Inject or update the inline lifecycle bar inside the card (SQM uses its own unified control + Hero shortcut when installed)
			const oldBar = sec.querySelector('.ex-plugin-lifecycle-bar[data-lifecycle-key="' + key + '"]');
			if (key === 'sqm' && installed) {
				if (oldBar && oldBar.parentNode) oldBar.parentNode.removeChild(oldBar);
				return;
			}
			const nextSig = self._pluginLifecycleSig(key, false);
			if (oldBar && oldBar.getAttribute('data-ark-lc-sig') === nextSig) {
				return;
			}
			const newBar = self.renderPluginLifecycleBar(key, false);
			if (oldBar && oldBar.parentNode) {
				oldBar.parentNode.replaceChild(newBar, oldBar);
			} else {
				const collapseInner = sec.querySelector('.ex-card-collapse-inner');
				const cardTitle = sec.querySelector('.ex-card-title');
				if ( !installed && cardTitle && cardTitle.parentNode === sec ) {
					if (cardTitle.nextSibling) {
						sec.insertBefore(newBar, cardTitle.nextSibling);
					} else {
						sec.appendChild(newBar);
					}
				} else if (collapseInner) {
					collapseInner.insertBefore(newBar, collapseInner.firstChild);
				} else if (cardTitle && cardTitle.nextSibling) {
					sec.insertBefore(newBar, cardTitle.nextSibling);
				} else {
					sec.appendChild(newBar);
				}
			}
		});

		// 2. Also inject compact lifecycle bar for usteer inside #ex-wifi-mesh-section
		const meshSec = root.querySelector('#ex-wifi-mesh-section');
		if (meshSec) {
			const oldUsteerBar = meshSec.querySelector('.ex-plugin-lifecycle-bar[data-lifecycle-key="usteer"]');
			const nextUsteerSig = self._pluginLifecycleSig('usteer', true);
			if (!oldUsteerBar || oldUsteerBar.getAttribute('data-ark-lc-sig') !== nextUsteerSig) {
				const newUsteerBar = self.renderPluginLifecycleBar('usteer', true);
				if (oldUsteerBar && oldUsteerBar.parentNode) {
					oldUsteerBar.parentNode.replaceChild(newUsteerBar, oldUsteerBar);
				} else {
					const usteerCtrl = meshSec.querySelector('#ex-usteer-pill');
					const usteerRow = usteerCtrl ? usteerCtrl.closest('.ex-channel-mode-control') : null;
					if (usteerRow && usteerRow.parentNode) {
						usteerRow.parentNode.insertBefore(newUsteerBar, usteerRow.nextSibling);
					}
				}
			}
		}

		// 3. Update visibility & DEV badges on menu items ([data-ark-menu-feature])
		const menuItems = root.querySelectorAll('[data-ark-menu-feature]');
		Array.prototype.forEach.call(menuItems, function(item) {
			const key = item.getAttribute('data-ark-menu-feature');
			if (!key) return;
			const meta = (typeof FEATURE_META !== 'undefined' && FEATURE_META[key]) || {};
			const f = (self.feature && self.feature(key)) || {};
			const installed = !!f.installed;
			let hideMenu = false;
			if (!devMode) {
				if (item.getAttribute('data-panel') === 'upnp_dmz') {
					hideMenu = false;
				} else if (meta.nativeDaemon) {
					hideMenu = !!f.user_disabled || !!f.user_removed;
				} else if (!installed) {
					hideMenu = !showUninst || !!f.user_removed || !!f.hidden;
				}
			}
			item.classList.toggle('ark-feature-uninstalled-hidden', hideMenu);
			item.classList.toggle('is-dev-uninstalled-menu', devMode && !installed);

			const navBadge = item.querySelector && item.querySelector('.ex-v2-nav-badge');
			const defaultBadge = item.getAttribute('data-default-badge');
			if (navBadge && defaultBadge !== null) {
				if (!installed && (devMode || showUninst)) {
					navBadge.textContent = _t('🛠️ INSTALAR');
				} else if (installed && !f.active && f.user_disabled) {
					navBadge.textContent = _t('PAUSADO');
				} else {
					navBadge.textContent = defaultBadge;
				}
			}
		});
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
					'data-search': (item.label + ' ' + item.meta + ' ' + cat.title).toLowerCase()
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
		const adblockFeat = (this.feature && this.feature('adblock')) || {};
		const adEl = document.getElementById('ex-v2-pill-adblock');
		if (adEl) {
			adEl.textContent = !adblockFeat.installed ? _t('🛠️ Instalar') : (adblockFeat.active ? _t('Ativo (DNS)') : _t('Standby'));
			adEl.className = 'ex-v2-qp-val ' + (adblockFeat.active ? 'is-online' : '');
		}

		const sqmFeat = (this.feature && this.feature('sqm')) || {};
		const qosPill = document.getElementById('ex-qos-status');
		const sqmEl = document.getElementById('ex-v2-pill-sqm');
		if (sqmEl) {
			const isSqmOn = sqmFeat.installed && ((qosPill && qosPill.classList.contains('online')) || sqmFeat.active);
			const sqmCfg = values((data && data.sqm) || {});
			const isHfscOn = Object.keys(sqmCfg).some(function(k) {
				const q = sqmCfg[k];
				return !!(q && typeof q === 'object' && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos'));
			}) || !!(this.arkSqmAuditCache && this.arkSqmAuditCache.sqm_engine === 'hfsc_fq_codel');
			const activeModelLabel = isHfscOn ? _t('HFSC + FQ-CoDel (Ativo)') : _t('CAKE Layer Cake (Ativo)');
			sqmEl.textContent = !sqmFeat.installed ? _t('🛠️ Instalar') : (isSqmOn ? activeModelLabel : _t('Standby'));
			sqmEl.className = 'ex-v2-qp-val ' + (isSqmOn ? 'is-online' : '');
		}

		const wgFeat = (this.feature && this.feature('wireguard')) || {};
		const wgEl = document.getElementById('ex-v2-pill-wg');
		if (wgEl) {
			wgEl.textContent = !wgFeat.installed ? _t('🛠️ Instalar') : (wgFeat.active ? _t('wg0 Ativo') : _t('Standby'));
			wgEl.className = 'ex-v2-qp-val ' + (wgFeat.active ? 'is-online' : '');
		}

		const ksmbdFeat = (this.feature && this.feature('ksmbd')) || {};
		const ksmbdEl = document.getElementById('ex-v2-pill-ksmbd');
		if (ksmbdEl) {
			ksmbdEl.textContent = ksmbdFeat.active ? _t('SMB 3.1.1 Ativo') : (ksmbdFeat.installed ? _t('Pronto') : _t('🛠️ Instalar'));
			ksmbdEl.className = 'ex-v2-qp-val ' + (ksmbdFeat.active ? 'is-online' : '');
		}

		const wolFeat = (this.feature && this.feature('wol')) || {};
		const wolEl = document.getElementById('ex-v2-pill-wol');
		if (wolEl) {
			wolEl.textContent = wolFeat.installed ? (wolFeat.active ? _t('Pronto') : _t('Pausado')) : _t('🛠️ Instalar');
			wolEl.className = 'ex-v2-qp-val ' + (wolFeat.installed && wolFeat.active ? 'is-online' : '');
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
	applyIpv6Mode: function(mode, triggerBtn) {
		const targetMode = String(mode || 'dual_stack').trim();
		if (!targetMode) return Promise.resolve();
		if (triggerBtn && triggerBtn.disabled) return Promise.resolve();
		const origLabel = triggerBtn ? triggerBtn.textContent : '';
		if (triggerBtn) {
			triggerBtn.disabled = true;
			triggerBtn.textContent = _t('Aplicando…');
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['ipv6-mode-set', targetMode])
			.then(function(res) {
				checkControlResult(res, _t('Falha ao aplicar modo IPv6'));
				reloadSoon(_t('Modo IPv6 alterado com sucesso.'), 1800, false, true);
			})
			.catch(function(e) {
				if (triggerBtn) {
					triggerBtn.disabled = false;
					triggerBtn.textContent = origLabel;
				}
				if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
				ui.addNotification(null, E('p', {}, [(e && e.message) || _t('Falha ao aplicar modo IPv6')]), 'danger');
			});
	},
	handleSaveApply:null, handleSave:null, handleReset:null
};
