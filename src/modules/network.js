// /src/modules/network.js - ARK Router LuCI View Module
const networkMethods = {
	updateWan: function(prefix, i, d, physical, m, ping, cfg, daily) {
		let phy=(physical&&Object.keys(physical).length)?physical:d;
		const physKey = (cfg && (cfg.ark_phys_port || cfg.device)) || (i && i.device) || (prefix === 'ex-wan1' ? 'wan' : '');
		const hwMeta = this.currentData ? getPortMeta(this.currentData, physKey) : null;
		if(!phy.carrier && hwMeta && hwMeta.carrier){
			phy=Object.assign({},phy,{carrier:true, speed:hwMeta.speed||phy.speed, speed_mbps:hwMeta.speed_mbps||phy.speed_mbps, duplex:hwMeta.duplex||phy.duplex, max_speed:hwMeta.max_speed, max_speed_mbps:hwMeta.max_speed_mbps, link_degraded:hwMeta.link_degraded});
		}
		const netValues = values((this.currentData||{}).networkConfig);
		const isWanToLan = !!(netValues.autowan && String(netValues.autowan.wan_to_lan) === '1');
		const isWanPromoted = !!(netValues.autowan && String(netValues.autowan.wan_promoted) === '1');
		const isAllLan = !!(prefix === 'ex-wan1' && netValues.ark_ports && String(netValues.ark_ports.wan1_disabled) === '1');
		if (isAllLan) {
			setPill(prefix+'-status','standby',_t('TODAS EM LAN'));
			text(prefix+'-mode',_t('WAN1 desativada (Todas as portas em LAN)'));
			text(prefix+'-ip','—');
			text(prefix+'-ipv6','—');
			text(prefix+'-gateway','—');
			text(prefix+'-mask','—');
			text(prefix+'-dns','—');
			text(prefix+'-link',_t('Operando na rede local (LAN)'));
			text(prefix+'-plan','—');
			text(prefix+'-latency','—');
			text(prefix+'-latency-target','—');
			text(prefix+'-rx-day','—');
			text(prefix+'-tx-day','—');
			text(prefix+'-session','—');
			text(prefix+'-uptime','—');
			return;
		}
		if (prefix === 'ex-wan1' && isWanToLan && !isWanPromoted) {
			setPill(prefix+'-status','standby',_t('EM REDE LOCAL (LAN)'));
			text(prefix+'-mode',_t('Operando como LAN (Auto-Sensing)'));
			text(prefix+'-ip','—');
			text(prefix+'-ipv6','—');
			text(prefix+'-gateway','—');
			text(prefix+'-mask','—');
			text(prefix+'-dns','—');
			text(prefix+'-link',phy.carrier ? _t('Conectado (em LAN)') : _t('Sem cabo'));
			text(prefix+'-plan','—');
			text(prefix+'-latency','—');
			text(prefix+'-latency-target','—');
			text(prefix+'-rx-day','—');
			text(prefix+'-tx-day','—');
			text(prefix+'-session','—');
			text(prefix+'-uptime','—');
			return;
		}
		const mwanInterfaces=((this.currentData||{}).mwan||{}).interfaces||{}, mwanRunning=Object.keys(mwanInterfaces).some(function(k){return !!mwanInterfaces[k].running;}), online=!!i.up&&(!mwanRunning||(m&&(m.status==='online'||m.status==='unknown'||!m.running))), disabled=!phy.carrier||(mwanRunning&&m&&m.status==='disabled');
		setPill(prefix+'-status',online?'online':(disabled?'standby':'offline'),online?_t('ONLINE'):(disabled?_t('SEM CABO'):_t('OFFLINE')));
		const a=i['ipv4-address']&&i['ipv4-address'][0], speed=String(phy.speed_mbps||phy.speed||'').match(/[0-9]+/), actMbps=speed?Number(speed[0]):0, full=String(phy.duplex||phy.speed||'').toUpperCase().indexOf('FULL')>=0||String(phy.speed||'').toUpperCase().indexOf('F')>=0;
		const maxSpd=(hwMeta&&hwMeta.max_speed)||phy.max_speed||'1G';
		const maxMbps=(hwMeta&&hwMeta.max_speed_mbps)||0;
		const degraded=!!(phy.carrier && actMbps>0 && maxMbps>0 && actMbps<maxMbps);
		const spdHuman=actMbps>0?(formatPortSpeedMbps(actMbps)||(actMbps+' Mbps')):_t('conectado');
		const link=phy.carrier?(spdHuman+(full?' • Full':'')+(degraded?' ⚠️':'')+' '+_t('(Máx %s)').replace('%s', maxSpd)):(i.up?_t('interface ativa (Máx %s)').replace('%s', maxSpd):_t('sem cabo (Máx %s)').replace('%s', maxSpd)), stats=d.statistics||{};
		let ip6Str = '—';
		const ip6Arr = i['ipv6-address'];
		if (Array.isArray(ip6Arr) && ip6Arr.length > 0) {
			const globalV6 = ip6Arr.find(function(a) { return a && a.address && !a.address.toLowerCase().startsWith('fe80:'); });
			if (globalV6) ip6Str = globalV6.address;
		}
		if (ip6Str === '—' && this.currentData && this.currentData.interfaces) {
			const ifaceName = (cfg && (cfg.section || cfg.iface)) || (prefix.replace(/^ex-/, '').replace(/1$/, ''));
			const candidates = [
				(ifaceName === 'wan' ? 'wan6' : (ifaceName + '_6')),
				ifaceName + '6',
				ifaceName
			];
			for (let idx = 0; idx < candidates.length; idx++) {
				const candidate = iface(this.currentData.interfaces, candidates[idx]);
				if (candidate && candidate.interface) {
					const compArr = candidate['ipv6-address'];
					if (Array.isArray(compArr)) {
						const compGlobalV6 = compArr.find(function(a) { return a && a.address && !a.address.toLowerCase().startsWith('fe80:'); });
						if (compGlobalV6) {
							ip6Str = compGlobalV6.address;
							break;
						}
					}
					if (ip6Str === '—' && Array.isArray(candidate['ipv6-prefix']) && candidate['ipv6-prefix'].length > 0) {
						ip6Str = candidate['ipv6-prefix'][0].address + '/' + candidate['ipv6-prefix'][0].mask;
						break;
					}
				}
			}
		}
		if (ip6Str === '—' && Array.isArray(ip6Arr) && ip6Arr.length > 0) {
			ip6Str = ip6Arr[0].address;
		}
		const pInfo = getPingTargetInfo(this.currentData);
		const pTargetLabel = getPingTargetShortLabel(pInfo.target, pInfo.customIp);
		const isInitPing = !!(this.currentData && this.currentData._initialLoad);
		const planDlKbps = Number((cfg && cfg.ark_plan_dl_kbps) || 0);
		const planUlKbps = Number((cfg && cfg.ark_plan_ul_kbps) || 0);
		const planText = (planDlKbps > 0 || planUlKbps > 0)
			? ('↓ ' + (planDlKbps > 0 ? (kbpsToMbpsInput(planDlKbps) + ' Mbps') : '—') + '  •  ↑ ' + (planUlKbps > 0 ? (kbpsToMbpsInput(planUlKbps) + ' Mbps') : '—'))
			: '—';
		text(prefix+'-mode',wanProtoLabel(i,cfg)); text(prefix+'-ip',a?a.address:'—'); text(prefix+'-ipv6',ip6Str); text(prefix+'-gateway',wanGateway(i)); text(prefix+'-mask',a?cidrMask(a.mask):'—'); text(prefix+'-dns',wanDns(i)); text(prefix+'-link',link); text(prefix+'-plan',planText); text(prefix+'-latency-target',pTargetLabel); text(prefix+'-latency',(online&&ping!=null)?ping.toFixed(0)+' ms':(online?(isInitPing?_t('Medindo…'):_t('Tempo esgotado')):'—')); text(prefix+'-rx-day',daily?formatBytes(daily.rx):_t('Coletando…')); text(prefix+'-tx-day',daily?formatBytes(daily.tx):_t('Coletando…')); text(prefix+'-session','↓ '+formatBytes(Number(stats.rx_bytes)||0)+'  •  ↑ '+formatBytes(Number(stats.tx_bytes)||0)); text(prefix+'-uptime',i.up?formatUptime(i.uptime):'—');
	},
	updateLan: function(prefix, device) {
		const connected=!!device.carrier, speed=String(device.speed_mbps||device.speed||'').match(/[0-9]+/), actMbps=speed?Number(speed[0]):0, stats=device.statistics||{}, full=String(device.speed||'').toUpperCase().indexOf('F')>=0;
		const maxSpd = device.max_speed || '1G';
		const degraded = !!device.link_degraded;
		setPill(prefix+'-status',connected?'online':'standby',connected?_t('CONECTADA'):_t('SEM CABO'));
		const speedLabel = connected
			? ((actMbps>0?(formatPortSpeedMbps(actMbps)||(actMbps+' Mbps')):_t('conectada')) + (degraded ? ' ⚠️' : '') + ' ' + _t('(Máx %s)').replace('%s', maxSpd))
			: ('— ' + _t('(Máx %s)').replace('%s', maxSpd));
		text(prefix+'-speed', speedLabel);
		text(prefix+'-duplex',connected?(device.duplex?String(device.duplex):(full?'Full duplex':_t('Automático'))):'—');
		text(prefix+'-rx',connected?formatBytes(stats.rx_bytes):'—'); text(prefix+'-tx',connected?formatBytes(stats.tx_bytes):'—');
	},

	updateMwanMode: function(data) {
		const v=values(data.mwanConfig), p=(v.default_rule_v4||{}).use_policy||(v.https||{}).use_policy||'wan_then_wan2';
		const activeWans = getActiveWanList(data);
		const devPool1 = v.dev_pool1, devPool2 = v.dev_pool2;
		const isDeviceBalanced = !!(devPool1 && String(devPool1.enabled) === '1' && devPool2 && String(devPool2.enabled) === '1');
		let mode = 'failover';
		if (isDeviceBalanced) {
			mode = 'balanced_devices';
		} else if (p === 'balanced') {
			mode = 'balanced';
		} else if (p === 'wan2_then_wan' || p === 'failover_wan2') {
			mode = 'failover_wan2';
		} else if (p === 'wan_then_wan2' || p === 'failover') {
			mode = 'failover';
		} else if (p.indexOf('_only') > 0) {
			mode = p.replace('_only', '');
			if (mode === 'wan') mode = 'wan1';
		}
		const allModeButtons = document.querySelectorAll('.ex-mode-button');
		allModeButtons.forEach(function(b) {
			b.classList.toggle('active', b.id === ('ex-mode-' + mode));
		});
		let modeLabel = 'Failover (WAN1 → WAN2)';
		if (mode === 'balanced_devices') {
			modeLabel = _t('Balanceamento por Aparelho (Recomendado)');
		} else if (mode === 'balanced') {
			modeLabel = _t('Balanceamento por Conexão');
		} else if (mode === 'failover') {
			modeLabel = activeWans.length > 1 ? ('Failover (' + activeWans.map(function(w){return w.label;}).join(' → ') + ')') : 'Failover (WAN1 → WAN2)';
		} else if (mode === 'failover_wan2') {
			modeLabel = 'Failover (WAN2 → WAN1)';
		} else {
			const matched = activeWans.find(function(w){return w.domId === mode || w.iface === mode;});
			modeLabel = _t('Somente %s').replace('%s', matched ? matched.label : mode.toUpperCase());
		}
		const netCfg = values(data.networkConfig);
		const isAutoWanActive = !!(netCfg.autowan && String(netCfg.autowan.enabled) === '1');
		const autowanPolicy = (netCfg.autowan && netCfg.autowan.policy) || 'balanced';

		if (isSatelliteOrAp(data)) {
			text('ex-mwan-mode', _t('Modo Ponto de Acesso (Bridge)'));
			const toggle = document.getElementById('ex-mwan-toggle');
			if (toggle) {
				toggle.checked = false;
				toggle.disabled = true;
				toggle.title = _t('Multi-WAN desativado em Pontos de Acesso (AP).');
			}
			text('ex-mwan-toggle-state', _t('INATIVO EM MODO AP'));
			setPill('ex-mwan-status', 'standby', _t('MESTRE GERENCIA'));
			const subEl = document.getElementById('ex-mwan-toggle-desc');
			if (subEl) subEl.textContent = _t('Este roteador opera como Ponto de Acesso (AP) em ponte transparente. O gerenciamento de tráfego de internet e multi-WAN pertencem exclusivamente ao Roteador Mestre.');
			return;
		}

		if (isAutoWanActive) {
			const dump = data.interfaces || {};
			const connectedWans = activeWans.filter(function(w){
				const live = iface(dump, w.iface);
				return live && live.up;
			});
			const mwanInterfaces=(data.mwan&&data.mwan.interfaces)||{}, mwanRunning=Object.keys(mwanInterfaces).some(function(k){return !!mwanInterfaces[k].running;});
			const toggle = document.getElementById('ex-mwan-toggle');
			if (toggle) {
				toggle.checked = mwanRunning;
				toggle.disabled = true;
				toggle.title = _t('Gerenciado dinamicamente pelo Piloto Automático de Portas (Auto-WAN).');
			}
			if (connectedWans.length >= 2) {
				const autowanModeLabel = (autowanPolicy === 'balanced') ? _t('Balanceamento Inteligente (Auto-WAN)') : _t('Failover Automático (Auto-WAN)');
				text('ex-mwan-mode', _t('%s • %s Links').replace('%s', autowanModeLabel).replace('%s', connectedWans.length));
				text('ex-mwan-toggle-state', mwanRunning ? _t('ATIVO (%s LINKS)').replace('%s', connectedWans.length) : _t('SINCRONIZANDO'));
				setPill('ex-mwan-status', mwanRunning ? 'online' : 'standby', mwanRunning ? _t('MULTI-WAN ATIVO (%s)').replace('%s', connectedWans.length) : _t('SINCRONIZANDO'));
				const subEl = document.getElementById('ex-mwan-toggle-desc');
				if (subEl) subEl.textContent = _t('Multi-WAN em operação distribuindo tráfego dinamicamente entre as portas conectadas (%s).').replace('%s', connectedWans.map(function(w){return w.label;}).join(', '));
			} else if (connectedWans.length === 1) {
				const singleWan = connectedWans[0];
				text('ex-mwan-mode', _t('Modo Single-WAN (%s via DHCP)').replace('%s', singleWan.label));
				text('ex-mwan-toggle-state', _t('STANDBY (1 LINK)'));
				setPill('ex-mwan-status', 'standby', 'SINGLE-WAN');
				const subEl = document.getElementById('ex-mwan-toggle-desc');
				if (subEl) subEl.textContent = _t('Operando com 1 cabo de internet (%s). Balanceamento pausado para economizar RAM/CPU. Ativará automaticamente ao plugar um 2º cabo.').replace('%s', singleWan.label);
			} else {
				text('ex-mwan-mode', _t('Piloto Automático (Auto-WAN)'));
				text('ex-mwan-toggle-state', _t('AGUARDANDO CABO'));
				setPill('ex-mwan-status', 'offline', _t('SEM CABO'));
				const subEl = document.getElementById('ex-mwan-toggle-desc');
				if (subEl) subEl.textContent = _t('Nenhum cabo de modem detectado com sinal DHCP. Conecte um cabo de internet em qualquer porta para iniciar.');
			}
		} else if (activeWans.length < 2) {
			text('ex-mwan-mode', _t('Link Único (Single-WAN)'));
			const toggle = document.getElementById('ex-mwan-toggle');
			const mwanFeature = (this.capabilities.features && this.capabilities.features.mwan3) || {};
			const mwanEnabled = !!(mwanFeature.active || (data.mwan && data.mwan.interfaces && Object.keys(data.mwan.interfaces).length > 0));
			if (toggle) {
				toggle.checked = mwanEnabled;
				toggle.disabled = true;
				toggle.title = mwanEnabled ? _t('Multi-WAN em espera: ativará balanceamento/failover automaticamente ao plugar um 2º cabo.') : _t('Requer pelo menos 2 conexões WAN ativas para ativar o Multi-WAN.');
			}
			text('ex-mwan-toggle-state', mwanEnabled ? _t('STANDBY (1 LINK)') : _t('DESATIVADO'));
			setPill('ex-mwan-status', 'standby', mwanEnabled ? _t('STANDBY (1 LINK)') : _t('DESATIVADO'));
			const subEl = document.getElementById('ex-mwan-toggle-desc');
			if (subEl) {
				subEl.textContent = mwanEnabled
					? _t('Multi-WAN configurado e ativo. Operando em espera com 1 link conectado (%s). O balanceamento/failover engatará automaticamente quando o 2º cabo for conectado.').replace('%s', activeWans[0] ? activeWans[0].label : 'WAN')
					: _t('O balanceamento e failover requerem pelo menos 2 conexões WAN ativas para operar. Com apenas 1 link, todo o tráfego flui normalmente por ele.');
			}
		} else {
			text('ex-mwan-mode', modeLabel);
			const mwanInterfaces=(data.mwan&&data.mwan.interfaces)||{}, mwanRunning=Object.keys(mwanInterfaces).some(function(k){return !!mwanInterfaces[k].running;});
			const speedify=(this.capabilities.features&&this.capabilities.features.speedify)||{}, paused=String(speedify.desired_state||'')==='connected'&&!mwanRunning;
			const toggle=document.getElementById('ex-mwan-toggle');
			if(toggle){
				toggle.checked=mwanRunning;
				toggle.disabled=paused;
				toggle.title = '';
			}
			text('ex-mwan-toggle-state',paused?_t('PAUSADO PELO SPEEDIFY'):(mwanRunning?_t('LIGADO'):_t('DESLIGADO')));
			setPill('ex-mwan-status',mwanRunning?'online':(paused?'standby':'offline'),paused?_t('PAUSADO'):(mwanRunning?_t('ATIVO'):_t('DESLIGADO')));
			const subEl = document.getElementById('ex-mwan-toggle-desc');
			if (subEl) subEl.textContent = paused?_t('Pausado automaticamente enquanto o Speedify controla as rotas.'):_t('Liga failover/balanceamento sem alterar o modo escolhido.');
		}
	},
	updateHistory: function(raw) {
		const cutoff=Math.floor(Date.now()/1000)-86400;
		const rows=String(raw||'').trim().split(/\n/).map(function(line){const p=line.split(',').map(Number);return {time:p[0],down:p[1],up:p[2]};}).filter(function(x){return isFinite(x.time)&&x.time>=cutoff&&isFinite(x.down)&&isFinite(x.up)&&x.down<=5000000000&&x.up<=5000000000;});
		const draw=function(kind,color,fillColor){
			const values=rows.map(function(x){return x[kind];}), peak=values.length?Math.max.apply(null,values):0, magnitude=peak>0?Math.pow(10,Math.floor(Math.log(peak)/Math.LN10)):1, normalized=peak/magnitude, nice=normalized<=1?1:(normalized<=2?2:(normalized<=5?5:10)), max=Math.max(1000,nice*magnitude), canvas=document.getElementById('ex-history-'+kind);
			text('ex-history-'+kind+'-peak',values.length?_t('Pico %s').replace('%s', formatRate(peak)):_t('Coletando…'));
			if(!canvas||!canvas.getContext)return;
			const width=Math.max(280,Math.floor(canvas.clientWidth||600)),height=126,dpr=Math.min(window.devicePixelRatio||1,2),ctx=canvas.getContext('2d'),right=7,top=9,bottom=22,usable=height-top-bottom;
			if(canvas.width!==Math.floor(width*dpr)||canvas.height!==Math.floor(height*dpr)){canvas.width=Math.floor(width*dpr);canvas.height=Math.floor(height*dpr);}
			ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,width,height);
			ctx.font='9px sans-serif';
			const axisLabels=[formatRate(max),formatRate(max/2),formatRate(0)],left=Math.max(56,Math.ceil(Math.max.apply(null,axisLabels.map(function(label){return ctx.measureText(label).width;})))+12),plotWidth=width-left-right;
			ctx.strokeStyle='rgba(148,163,184,.18)';ctx.lineWidth=1;ctx.fillStyle='rgba(148,163,184,.72)';ctx.textBaseline='middle';ctx.textAlign='right';
			[ {y:top,value:max},{y:top+usable/2,value:max/2},{y:top+usable,value:0} ].forEach(function(mark){ctx.beginPath();ctx.moveTo(left,mark.y+.5);ctx.lineTo(width-right,mark.y+.5);ctx.stroke();ctx.fillText(formatRate(mark.value),left-7,mark.y);});
			ctx.textBaseline='bottom';ctx.textAlign='left';ctx.fillText(rows.length?new Date(rows[0].time*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}):_t('24h atrás'),left,height);
			ctx.textAlign='right';ctx.fillText(_t('agora'),width-right,height);ctx.textAlign='left';
			if(!values.length){ctx.fillStyle='rgba(148,163,184,.7)';ctx.font='12px sans-serif';ctx.textAlign='center';ctx.fillText(_t('Coletando dados…'),left+plotWidth/2,top+usable/2);return;}
			const coords=values.map(function(v,i){return {x:values.length===1?width-right:left+i*plotWidth/(values.length-1),y:top+usable-Math.min(v,max)*usable/max};});
			if(values.length===1)coords.unshift({x:left,y:coords[0].y});
			ctx.beginPath();ctx.moveTo(coords[0].x,top+usable);coords.forEach(function(p){ctx.lineTo(p.x,p.y);});ctx.lineTo(coords[coords.length-1].x,top+usable);ctx.closePath();
			const gradient=ctx.createLinearGradient(0,top,0,top+usable);gradient.addColorStop(0,fillColor);gradient.addColorStop(1,'rgba(0,0,0,0)');ctx.fillStyle=gradient;ctx.fill();
			ctx.beginPath();coords.forEach(function(p,i){if(i===0)ctx.moveTo(p.x,p.y);else ctx.lineTo(p.x,p.y);});ctx.strokeStyle=color;ctx.lineWidth=2.7;ctx.lineJoin='round';ctx.lineCap='round';ctx.stroke();
			const last=coords[coords.length-1];ctx.beginPath();ctx.arc(last.x,last.y,4,0,Math.PI*2);ctx.fillStyle=color;ctx.fill();ctx.strokeStyle='rgba(255,255,255,.8)';ctx.lineWidth=1.5;ctx.stroke();
		};
		draw('down','#3b82f6','rgba(59,130,246,.34)'); draw('up','#a855f7','rgba(168,85,247,.32)');
		const firstTime = rows.length ? new Date(rows[0].time*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}) : '';
		text('ex-history-samples',rows.length?(rows.length===1?_t('%s amostra • %s até agora').replace('%s', rows.length).replace('%s', firstTime):_t('%s amostras • %s até agora').replace('%s', rows.length).replace('%s', firstTime)):_t('A primeira amostra aparecerá em até 1 minuto'));
	},

	setMwanMode: function(mode,label) {
		ui.showModal(_t('Alterar o Multi‑WAN'),[E('p',{},[_t('Aplicar “%s”? A internet pode pausar por alguns segundos.').replace('%s', label)]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
			const btn = ev.currentTarget;
			btn.disabled = true;
			btn.textContent = _t('Aplicando…');
			return fs.exec('/usr/sbin/equipe-dashboard-control',['mwan',mode]).then(L.bind(function(r){
				if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao aplicar'));
				const syncAutoWan = (mode === 'balanced' || mode === 'failover')
					? fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-policy-set', mode]).catch(function(){})
					: Promise.resolve();
				return syncAutoWan.then(L.bind(function(){
					ui.hideModal();
					ui.addNotification(null,E('p',{},[_t('Modo Multi‑WAN alterado para %s.').replace('%s', label)]));
					return this.fetchData().then(L.bind(this.update,this));
				}, this));
			},this)).catch(function(e){
				btn.disabled = false;
				btn.textContent = _t('Aplicar');
				if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
				ui.addNotification(null,E('p',{},[e.message]),'danger');
			});
		},this)},[_t('Aplicar')])])]);
	},
	toggleMwan3: function(input) {
		if (isSatelliteOrAp(this.currentData)) {
			input.checked = false;
			input.disabled = true;
			ui.showModal(_t('Blindagem de Ponto de Acesso'), [
				E('div', { class: 'alert-message warning' }, [
					E('p', { style: 'margin-bottom: 8px; font-weight: 600;' }, [
						_t('🛡️ O serviço Multi-WAN é exclusivo do Roteador Mestre.')
					]),
					E('p', {}, [
						_t('Pontos de Acesso (APs) operam em ponte transparente e não realizam balanceamento ou failover de conexões WAN. O gerenciamento de tráfego é realizado exclusivamente pelo Roteador Mestre.')
					])
				]),
				E('div', { class: 'right', style: 'margin-top: 14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Entendido')])
				])
			]);
			return;
		}
		const activeWans = getActiveWanList(this.currentData || {});
		if (input.checked && activeWans.length < 2) {
			input.checked = false;
			input.disabled = true;
			ui.addNotification(null, E('p', {}, [_t('Multi-WAN requer pelo menos 2 conexões WAN ativas (ex: Fibra + Starlink ou Auto-WAN) para operar.')]), 'warning');
			return;
		}
		const desired=!!input.checked;input.disabled=true;
		return fs.exec('/usr/sbin/equipe-dashboard-control',['mwan3-toggle',desired?'1':'0']).then(L.bind(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar o Multi-WAN'));
			ui.addNotification(null,E('p',{},[String(r.stdout||'').trim()==='paused'?_t('Preferência salva. O Multi-WAN continuará pausado enquanto o Speedify estiver ativo.'):(desired?_t('Multi-WAN ativado.'):_t('Multi-WAN desativado.'))]));
			return this.fetchData().then(L.bind(this.update,this));
		},this)).catch(L.bind(function(e){
			input.checked=!desired;
			const msg = String(e && e.message || e || '');
			if (/não está instalado|nao instalado|not installed|no est[aá] instalado/i.test(msg)) {
				ui.showModal(_t('Módulo Multi-WAN (mwan3) Não Instalado'), [
					E('div', { class: 'alert-message warning', style: 'margin-bottom: 14px;' }, [
						E('h4', { style: 'margin: 0 0 6px;' }, [_t('⚠️ Recurso Opcional Indisponível')]),
						E('p', { style: 'margin: 0; line-height: 1.5;' }, [
							_t('O serviço '), E('strong', {}, ['Multi-WAN (luci-app-mwan3)']), _t(' é necessário para gerenciar múltiplos links de internet (Failover automático e Balanceamento de Carga), mas ainda não está instalado neste firmware.')
						])
					]),
					E('p', {}, [_t('Deseja baixar e instalar o pacote oficial do Multi-WAN agora pelo repositório do roteador?')]),
					E('div', { class: 'right', style: 'margin-top: 18px;' }, [
						E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Agora não')]),
						' ',
						E('button', {
							class: 'btn cbi-button cbi-button-positive',
							click: L.bind(function(ev) {
								const btn = ev.currentTarget;
								btn.disabled = true;
								btn.textContent = _t('Iniciando instalação…');
								return fs.exec('/usr/sbin/equipe-dashboard-control', ['feature-install', 'mwan3']).then(L.bind(function(r) {
									ui.hideModal();
									this.pollFeatureInstall('mwan3', 0);
								}, this)).catch(function(err) {
									btn.disabled = false;
									btn.textContent = _t('Instalar Multi-WAN');
									ui.addNotification(null, E('p', {}, [err.message]), 'danger');
								});
							}, this)
						}, [_t('📦 Instalar Multi-WAN (mwan3)')])
					])
				]);
			} else {
				ui.addNotification(null,E('p',{},[msg]),'danger');
			}
		},this)).finally(function(){input.disabled=false;});
	},
	toggleIgmp: function(input){
		const desired = !!input.checked;
		input.disabled = true;
		const descEl = document.getElementById('ex-lan-igmp-desc');
		const oldDesc = descEl ? descEl.textContent : '';
		if (descEl) descEl.textContent = _t('Aplicando configuração de IGMP Snooping…');

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['lan-igmp-toggle', desired ? '1' : '0'])
			.then(L.bind(function(r){
				input.disabled = false;
				let res = {};
				try { res = JSON.parse(r.stdout || '{}'); } catch(e) {}
				if (r.code && !res.success) {
					throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar IGMP Snooping'));
				}
				const isNowActive = (res.igmp_snooping === 1 || res.igmp_snooping === true || desired);
				input.checked = isNowActive;

				const stateEl = document.getElementById('ex-lan-igmp-state');
				if (stateEl) stateEl.textContent = isNowActive ? _t('ATIVO') : _t('DESLIGADO');

				const pillEl = document.getElementById('ex-lan-igmp-pill');
				if (pillEl) {
					pillEl.className = 'ex-pill ' + (isNowActive ? 'online' : 'standby');
					pillEl.textContent = isNowActive ? _t('ATIVO (PROTEGIDO)') : _t('DESATIVADO');
				}

				const infoEl = document.getElementById('ex-lan-igmp-info');
				if (infoEl) infoEl.textContent = isNowActive ? _t('Ativado (Proteção Wi-Fi)') : _t('Desativado (Broadcast)');

				if (descEl) {
					descEl.textContent = isNowActive
						? _t('Ativado • Tráfego multicast (IPTV/AirPlay) filtrado e direcionado apenas aos dispositivos solicitantes, protegendo o Wi-Fi contra saturação.')
						: _t('Desativado • Tráfego multicast transmitido em broadcast para todas as portas e antenas Wi-Fi (pode causar lentidão em streaming/IPTV).');
				}

				ui.addNotification(null, E('p', {}, [
					isNowActive
						? _t('Proteção Multicast (IGMP Snooping) ativada com sucesso!')
						: _t('IGMP Snooping desativado.')
				]), 'info');
			}, this))
			.catch(L.bind(function(e){
				input.disabled = false;
				input.checked = !desired;
				if (descEl) descEl.textContent = oldDesc;
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
			}, this));
	},
	isGamerSqmEnabled: function(data) {
		const d = data || this.currentData || {};
		if (isSatelliteOrAp(d)) return false;
		const asVals = values(d.arkShaperConfig);
		if (asVals && asVals.main && asVals.main.enabled === '1') return true;
		const ed = values(d.equipeDashboardConfig);
		const edSqm = ed.sqm || (d.equipeDashboardConfig && d.equipeDashboardConfig.sqm) || {};
		if (edSqm.user_disabled === '1' || edSqm.user_removed === '1') return false;
		const sqm = values(d.sqm);
		return sqmWanProfiles(d).some(function(profile) {
			return !!(sqm[profile.section] && sqm[profile.section].enabled === '1');
		});
	},
	syncGamerSqmUi: function(data) {
		const d = data || this.currentData || {};
		const isSat = isSatelliteOrAp(d);
		const sqmFeat = (typeof this.feature === 'function') ? this.feature('sqm') : {};
		const sqmInstalled = !!sqmFeat.installed;
		const qe = this.isGamerSqmEnabled(d);
		if (this.capabilities && this.capabilities.features && this.capabilities.features.sqm) {
			this.capabilities.features.sqm.active = qe;
			this.capabilities.features.sqm.user_disabled = !qe;
		}
		if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features && window._arkCapabilities.features.sqm) {
			window._arkCapabilities.features.sqm.active = qe;
			window._arkCapabilities.features.sqm.user_disabled = !qe;
		}
		const sqm = values(d.sqm);
		const profiles = sqmWanProfiles(d);
		const activeEng = (typeof this.resolveSqmEngine === 'function')
			? this.resolveSqmEngine(d)
			: (profiles.some(function(p) {
				const q = sqm[p.section];
				return !!(q && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos'));
			}) ? 'hfsc_fq_codel' : 'cake');
		const isArkShaper = activeEng === 'ark_shaper';
		const isHfsc = activeEng === 'hfsc_fq_codel';
		const activeProfile = profiles.find(function(p) { return sqm[p.section] && sqm[p.section].enabled === '1'; }) || profiles[0];
		const activeQueue = (activeProfile && sqm[activeProfile.section]) || {};
		const activeNetSec = (activeProfile && values(d.networkConfig)[activeProfile.network]) || {};
		const asMain = (values(d.arkShaperConfig) && values(d.arkShaperConfig).main) || {};
		const rateSummary = (isArkShaper && asMain.download_mbps && asMain.upload_mbps)
			? ('↓ ' + asMain.download_mbps + ' / ↑ ' + asMain.upload_mbps + ' Mbps')
			: arkFormatSqmPlanDisplay(activeNetSec, activeQueue, true);

		const heroBtn = document.getElementById('ex-hero-gamer-sqm-btn');
		if (heroBtn) {
			if (isSat || !sqmInstalled) {
				heroBtn.style.setProperty('display', 'none', 'important');
			} else {
				heroBtn.style.removeProperty('display');
			}
			if (!this._sqmToggleBusy) {
				heroBtn.disabled = false;
				heroBtn.classList.remove('is-busy');
				heroBtn.classList.toggle('is-active', qe);
				heroBtn.classList.toggle('is-off', !qe);
				heroBtn.setAttribute('aria-pressed', qe ? 'true' : 'false');
				heroBtn.title = qe
					? _t('Modo Gamer SQM ligado: filas ativas. Toque para pausar o SQM e voltar à aceleração de hardware.')
					: _t('Modo Gamer SQM desligado (hardware nativo). Toque para ligar o SQM configurado.');
				const lblEl = heroBtn.querySelector('.ex-hero-gamer-label');
				if (lblEl) lblEl.textContent = '🎮 ' + _t('Modo Gamer SQM');
				const stEl = document.getElementById('ex-hero-gamer-state');
				if (stEl) stEl.textContent = qe ? 'ON' : 'OFF';
			}
		}
		const heroChip = document.getElementById('ex-gamer-sqm-top');
		if (heroChip) {
			heroChip.style.display = (!isSat && sqmInstalled && qe) ? 'inline-flex' : 'none';
			const engEl = document.getElementById('ex-hero-gamer-top-engine');
			if (engEl) engEl.textContent = isArkShaper ? _t('ARK Shaper v2') : (isHfsc ? 'HFSC + FQ-CoDel Turbo' : 'CAKE Layer Cake');
			const rateEl = document.getElementById('ex-hero-gamer-top-rates');
			if (rateEl) rateEl.textContent = rateSummary;
		}
		const badgeEl = document.getElementById('ex-qos-gamer-badge');
		if (badgeEl) {
			badgeEl.className = 'ex-qos-gamer-pill ' + (qe ? 'is-active' : 'is-off');
			badgeEl.textContent = isSat ? _t('MESTRE GERENCIA') : (qe ? _t('🟢 MODO GAMER ATIVO') : _t('⚡ HARDWARE NATIVO (PAUSADO)'));
		}
	},
	_executeGamerSqmToggle: function(desired) {
		if (this._sqmToggleBusy) return Promise.resolve(false);
		this._sqmToggleBusy = true;
		const heroBtn = document.getElementById('ex-hero-gamer-sqm-btn');
		const qosToggle = document.getElementById('ex-qos-toggle');
		const qosToggleState = document.getElementById('ex-qos-toggle-state');
		if (heroBtn) {
			heroBtn.disabled = true;
			heroBtn.classList.add('is-busy');
			const lblEl = heroBtn.querySelector('.ex-hero-gamer-label');
			if (lblEl) lblEl.textContent = desired ? ('⏳ ' + _t('Ativando…')) : ('⏳ ' + _t('Pausando…'));
		}
		if (qosToggle) qosToggle.disabled = true;
		if (qosToggleState) qosToggleState.textContent = desired ? _t('Ativando…') : _t('Pausando…');

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-toggle', desired ? '1' : '0'])
			.then(L.bind(function(res) {
				res = res || {};
				let parsed = null;
				try { parsed = JSON.parse(String(res.stdout || '').trim()); } catch(e) {}
				if (parsed && parsed.needs_rates) {
					this._sqmToggleBusy = false;
					this.syncGamerSqmUi(this.currentData);
					if (qosToggle) {
						qosToggle.disabled = false;
						qosToggle.checked = this.isGamerSqmEnabled(this.currentData);
					}
					if (qosToggleState) qosToggleState.textContent = (qosToggle && qosToggle.checked) ? _t('Ligado') : _t('Desativado');
					ui.addNotification(null, E('p', {}, [
						_t('Informe primeiro a velocidade do seu plano (Download e Upload) para ativar o SQM com segurança.')
					]), 'warning');
					this.editSqmLimits();
					return { _needsRatesHandled: true };
				}
				if (res.code) throw new Error((parsed && parsed.error) ? _t(parsed.error) : (res.stderr ? _t(res.stderr) : _t('Falha ao alterar o Modo Gamer SQM')));
				return this.triggerImmediateRefresh(null, 'info', true, true);
			}, this))
			.then(L.bind(function(refreshResult) {
				if (refreshResult && refreshResult._needsRatesHandled) return false;
				this._sqmToggleBusy = false;
				const actual = this.isGamerSqmEnabled(this.currentData);
				this.syncGamerSqmUi(this.currentData);
				if (qosToggle) {
					qosToggle.disabled = false;
					qosToggle.checked = actual;
				}
				if (qosToggleState) qosToggleState.textContent = actual ? _t('Ligado') : _t('Desativado');
				if (actual !== desired) {
					ui.addNotification(null, E('p', {}, [
						'⚠️ ' + _t('O estado real do SQM no roteador não confirmou a alteração solicitada.')
					]), 'warning');
					return false;
				}
				const msg = actual
					? ('🎮 ' + _t('Modo Gamer SQM ativado!'))
					: ('⚡ ' + _t('Modo Gamer SQM desligado! Otimização de hardware restaurada.'));
				ui.addNotification(null, E('p', {}, [msg]), 'info');
				return true;
			}, this))
			.catch(L.bind(function(e) {
				this._sqmToggleBusy = false;
				this.syncGamerSqmUi(this.currentData);
				if (qosToggle) {
					qosToggle.disabled = false;
					qosToggle.checked = this.isGamerSqmEnabled(this.currentData);
				}
				if (qosToggleState) qosToggleState.textContent = (qosToggle && qosToggle.checked) ? _t('Ligado') : _t('Desativado');
				if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return false;
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
				return false;
			}, this));
	},
	setGamerSqmState: function(desired) {
		if (isSatelliteOrAp(this.currentData)) {
			const qosToggle = document.getElementById('ex-qos-toggle');
			if (qosToggle) { qosToggle.checked = false; qosToggle.disabled = true; }
			ui.showModal(_t('Blindagem de Ponto de Acesso'), [
				E('div', { class: 'alert-message warning' }, [
					E('p', { style: 'margin-bottom: 8px; font-weight: 600;' }, [
						_t('🛡️ O controle de Bufferbloat (SQM / CAKE) é exclusivo do Roteador Mestre.')
					]),
					E('p', {}, [
						_t('Este roteador opera como Ponto de Acesso (AP) em ponte transparente. O gerenciamento de tráfego de internet e filas SQM deve ser feito diretamente no roteador principal para evitar degradação de desempenho local.')
					])
				]),
				E('div', { class: 'right', style: 'margin-top: 14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Entendido')])
				])
			]);
			return Promise.resolve(false);
		}
		if (this._sqmToggleBusy) return Promise.resolve(false);

		const isEconomic = this.isEconomicHardware ? this.isEconomicHardware(this.currentData) : false;
		if (!desired || !isEconomic) {
			return this._executeGamerSqmToggle(!!desired);
		}

		const hw = (this.currentData && this.currentData.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const cpuModel = (hw.cpu && (hw.cpu.model || hw.cpu.arch)) || 'Single-Core';
		let timer = null;
		const clearSqmTimer = function() {
			if (timer) {
				window.clearInterval(timer);
				timer = null;
			}
		};
		const confirmBtn = E('button', {
			class: 'btn cbi-button cbi-button-positive',
			style: 'font-weight: bold;',
			disabled: ''
		}, [_t('Aguarde 3 s')]);

		const started = Date.now();
		timer = window.setInterval(function() {
			const left = Math.ceil((3000 - (Date.now() - started)) / 1000);
			if (left > 0) {
				confirmBtn.textContent = _t('Aguarde') + ' ' + left + ' s';
				return;
			}
			clearSqmTimer();
			confirmBtn.removeAttribute('disabled');
			confirmBtn.disabled = false;
			confirmBtn.textContent = '⚠️ ' + _t('Estou ciente e quero ativar SQM');
		}, 100);

		confirmBtn.addEventListener('click', L.bind(function() {
			clearSqmTimer();
			closeModal();
			this._executeGamerSqmToggle(true);
		}, this));

		ui.showModal(_t('⚠️ Atenção: Impacto de CPU em Hardware Econômico'), [
			E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 13px; line-height: 1.55;' }, [
				E('strong', { style: 'display: block; margin-bottom: 6px; font-size: 14px;' }, [
					'⚠️ ' + _t('Processador de 1 Núcleo / MIPS Detectado') + ' (' + cpuModel + ')'
				]),
				E('p', { style: 'margin: 0 0 8px 0;' }, [
					_t('O algoritmo CAKE roda via software e nesta CPU é recomendado para conexões de até ~80–100 Mbps. Em planos mais rápidos (200M, 500M+), o SQM causará gargalo de CPU a 100% e limitará a velocidade do seu link.')
				]),
				E('div', { style: 'padding: 8px 10px; background: rgba(0,0,0,0.18); border-radius: 6px; border-left: 3px solid #3b82f6;' }, [
					E('strong', { style: 'color: #60a5fa;' }, ['💡 ' + _t('Dica Recomendada:') + ' ']),
					_t('Se o seu plano for de alta velocidade e você quiser eliminar lag em jogos (Bufferbloat), ative e defina o Download em 0 (ilimitado) em "Editar limites" para moldar apenas o Upload, mantendo a CPU livre.')
				])
			]),
			E('div', { class: 'right', style: 'margin-top: 14px;' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					click: function() { clearSqmTimer(); closeModal(); }
				}, [_t('Cancelar')]),
				' ',
				confirmBtn
			])
		]);
		return Promise.resolve(true);
	},
	toggleSqm: function(input){
		const desired = !!(input && input.checked);
		if (input) input.checked = !desired;
		return this.setGamerSqmState(desired);
	},
	selectSqmEngine: function(engine) {
		if (isSatelliteOrAp(this.currentData)) return Promise.resolve();
		const targetEngine = (engine === 'ark_shaper') ? 'ark_shaper' : ((engine === 'hfsc_fq_codel') ? 'hfsc_fq_codel' : 'cake');
		if (targetEngine === 'ark_shaper' && this.arkSqmAuditCache && this.arkSqmAuditCache.ark_shaper_capable === false) {
			const miss = this.arkSqmAuditCache.ark_shaper_missing || '';
			ui.addNotification(null, E('p', {}, [miss ? (_t('ARK Shaper v2 bloqueado — dependências ausentes:') + ' ' + miss) : _t('ARK Shaper v2 nao instalado neste roteador')]), 'danger');
			return Promise.resolve();
		}
		const btnCake = document.getElementById('ex-qos-engine-btn-cake');
		const btnHfsc = document.getElementById('ex-qos-engine-btn-hfsc');
		const btnArk = document.getElementById('ex-qos-engine-btn-arkshaper');
		const pillEl = document.getElementById('ex-qos-engine-active-pill');
		if ((btnCake && btnCake.getAttribute('data-busy') === '1') || (btnHfsc && btnHfsc.getAttribute('data-busy') === '1') || (btnArk && btnArk.getAttribute('data-busy') === '1')) {
			return Promise.resolve();
		}
		if (btnCake) { btnCake.setAttribute('data-busy', '1'); btnCake.style.opacity = '0.65'; }
		if (btnHfsc) { btnHfsc.setAttribute('data-busy', '1'); btnHfsc.style.opacity = '0.65'; }
		if (btnArk) { btnArk.setAttribute('data-busy', '1'); btnArk.style.opacity = '0.65'; }
		if (pillEl) pillEl.textContent = _t('⏳ Aplicando motor de QoS…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-engine-select', targetEngine])
			.then(L.bind(function(res) {
				if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao alternar motor de QoS'));
				const isArk = targetEngine === 'ark_shaper';
				const isHfsc = targetEngine === 'hfsc_fq_codel';
				const isCake = targetEngine === 'cake';
				if (this.arkSqmAuditCache) this.arkSqmAuditCache.sqm_engine = targetEngine;
				if (btnCake) {
					btnCake.removeAttribute('data-busy');
					btnCake.style.opacity = '1';
					btnCake.style.background = isCake ? 'linear-gradient(135deg, rgba(16, 185, 129, 0.18), rgba(6, 78, 59, 0.25))' : 'rgba(15, 23, 42, 0.45)';
					btnCake.style.border = isCake ? '2px solid #10b981' : '1px solid rgba(148, 163, 184, 0.18)';
					btnCake.style.boxShadow = isCake ? '0 0 18px rgba(16, 185, 129, 0.18)' : 'none';
				}
				if (btnHfsc) {
					btnHfsc.removeAttribute('data-busy');
					btnHfsc.style.opacity = '1';
					btnHfsc.style.background = isHfsc ? 'linear-gradient(135deg, rgba(56, 189, 248, 0.18), rgba(12, 74, 110, 0.28))' : 'rgba(15, 23, 42, 0.45)';
					btnHfsc.style.border = isHfsc ? '2px solid #38bdf8' : '1px solid rgba(148, 163, 184, 0.18)';
					btnHfsc.style.boxShadow = isHfsc ? '0 0 18px rgba(56, 189, 248, 0.18)' : 'none';
				}
				if (btnArk) {
					btnArk.removeAttribute('data-busy');
					btnArk.style.opacity = '1';
					btnArk.style.background = isArk ? 'linear-gradient(135deg, rgba(139, 92, 246, 0.22), rgba(49, 46, 129, 0.30))' : 'rgba(15, 23, 42, 0.45)';
					btnArk.style.border = isArk ? '2px solid #8b5cf6' : '1px solid rgba(148, 163, 184, 0.18)';
					btnArk.style.boxShadow = isArk ? '0 0 18px rgba(139, 92, 246, 0.22)' : 'none';
				}
				const stCake = document.getElementById('ex-qos-engine-state-cake');
				const stHfsc = document.getElementById('ex-qos-engine-state-hfsc');
				const stArk = document.getElementById('ex-qos-engine-state-arkshaper');
				if (stCake) {
					stCake.textContent = isCake ? _t('● ATIVO AGORA') : _t('○ Ativar');
					stCake.style.background = isCake ? '#10b981' : 'rgba(148, 163, 184, 0.14)';
					stCake.style.color = isCake ? '#052e16' : '#94a3b8';
					stCake.style.fontWeight = isCake ? '800' : '600';
				}
				if (stHfsc) {
					stHfsc.textContent = isHfsc ? _t('● ATIVO AGORA') : _t('○ Ativar');
					stHfsc.style.background = isHfsc ? '#38bdf8' : 'rgba(148, 163, 184, 0.14)';
					stHfsc.style.color = isHfsc ? '#082f49' : '#94a3b8';
					stHfsc.style.fontWeight = isHfsc ? '800' : '600';
				}
				if (stArk) {
					stArk.textContent = isArk ? _t('● ATIVO AGORA') : _t('○ Ativar');
					stArk.style.background = isArk ? '#a78bfa' : 'rgba(148, 163, 184, 0.14)';
					stArk.style.color = isArk ? '#1e1b4b' : '#94a3b8';
					stArk.style.fontWeight = isArk ? '800' : '600';
				}
				if (pillEl) {
					pillEl.textContent = isArk ? _t('✅ MODELO ATIVO: ARK Shaper v2 (eBPF + Multi-Core)') : (isHfsc ? _t('✅ MODELO ATIVO: HFSC + FQ-CoDel Turbo') : _t('✅ MODELO ATIVO: CAKE (Layer Cake)'));
					pillEl.style.color = isArk ? '#a78bfa' : (isHfsc ? '#38bdf8' : '#34d399');
					pillEl.style.background = isArk ? 'rgba(139, 92, 246, 0.18)' : (isHfsc ? 'rgba(56, 189, 248, 0.18)' : 'rgba(16, 185, 129, 0.18)');
					pillEl.style.borderColor = isArk ? 'rgba(167, 139, 250, 0.48)' : (isHfsc ? 'rgba(56, 189, 248, 0.45)' : 'rgba(16, 185, 129, 0.45)');
				}
				const qosCardHeading = document.getElementById('ex-qos-card-heading');
				if (qosCardHeading) qosCardHeading.textContent = isArk ? _t('SQM / QoS (ARK Shaper v2 eBPF)') : (isHfsc ? _t('SQM / QoS (HFSC + FQ-CoDel Turbo)') : _t('SQM / QoS (CAKE Layer Cake)'));
				const v2SqmPill = document.getElementById('ex-v2-pill-sqm');
				if (v2SqmPill && v2SqmPill.classList.contains('is-online')) {
					v2SqmPill.textContent = isArk ? _t('ARK Shaper v2 (Ativo)') : (isHfsc ? _t('HFSC + FQ-CoDel (Ativo)') : _t('CAKE Layer Cake (Ativo)'));
				}
				const msg = isArk
					? _t('⚡ Motor ARK Shaper v2 (eBPF + Multi-Core) ativado! Pacing EDT em microssegundos, VIP Full-MTU, Escudo Anti-Torrent e cake_mq 4 filas em operação.')
					: (isHfsc
						? _t('🚀 Motor HFSC + FQ-CoDel Turbo ativado! Curva Real-Time Gamer (< 1 ms) + FQ-CoDel Gigabit (quantum 1514, menor uso de CPU) + Bulk elástico em operação.')
						: _t('🛡️ Motor CAKE (Layer Cake) ativado! Isolamento justo por dispositivo (dual-srchost/dsthost) e 4 prioridades DiffServ em operação.'));
				this.triggerImmediateRefresh(msg, 'info', true, true);
			}, this))
			.catch(function(e) {
				if (btnCake) { btnCake.removeAttribute('data-busy'); btnCake.style.opacity = '1'; }
				if (btnHfsc) { btnHfsc.removeAttribute('data-busy'); btnHfsc.style.opacity = '1'; }
				if (btnArk) { btnArk.removeAttribute('data-busy'); btnArk.style.opacity = '1'; }
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
			});
	},
	toggleWaveformAplus: function(input) {
		if (isSatelliteOrAp(this.currentData)) {
			if (input) input.checked = false;
			return Promise.resolve();
		}
		const desired = !!(input && input.checked);
		const stateEl = document.getElementById('ex-qos-waveform-aplus-state');
		if (input) input.disabled = true;
		if (stateEl) stateEl.textContent = _t('Aplicando…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-waveform-aplus', desired ? '1' : '0'])
			.then(L.bind(function(res) {
				if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao alternar Modo A+ Waveform'));
				if (input) input.disabled = false;
				if (stateEl) {
					stateEl.textContent = desired ? _t('Sobrepõe Ajustes') : _t('Manual');
					stateEl.style.color = desired ? '#34d399' : '#94a3b8';
				}
				const msg = desired
					? _t('🏆 Modo A+ Waveform ativado! Ajustes manuais sobrepostos com a calibragem oficial ARK (memlimit progressivo, Cobalt AQM, Ingress adaptativo por CPU, diffserv4 no-ack-filter, WAN DSCP Wash & Wi-Fi AQL).')
					: _t('Modo A+ Waveform desativado. Os parâmetros avançados do CAKE agora podem ser customizados manualmente.');
				this.triggerImmediateRefresh(msg, 'info');
			}, this))
			.catch(function(e) {
				if (input) {
					input.disabled = false;
					input.checked = !desired;
				}
				if (stateEl) {
					stateEl.textContent = !desired ? _t('Sobrepõe Ajustes') : _t('Manual');
					stateEl.style.color = !desired ? '#34d399' : '#94a3b8';
				}
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
			});
	},
	toggleGamingPorts: function(input) {
		if (isSatelliteOrAp(this.currentData)) {
			if (input) input.checked = false;
			return Promise.resolve();
		}
		const desired = !!(input && input.checked);
		const stateEl = document.getElementById('ex-qos-gaming-ports-state');
		const qosToggle = document.getElementById('ex-qos-toggle');
		const isSqmOn = !!(qosToggle && qosToggle.checked);
		if (input) input.disabled = true;
		if (stateEl) stateEl.textContent = _t('Aplicando…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-gaming-ports', desired ? '1' : '0'])
			.then(L.bind(function(res) {
				if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao alternar Portas de Jogos & NAT Aberto'));
				if (input) input.disabled = false;
				if (stateEl) {
					stateEl.textContent = desired ? (isSqmOn ? _t('ATIVO (Fila < 1 ms)') : _t('Lembrado (Standby)')) : _t('Desativado');
					stateEl.style.color = desired ? (isSqmOn ? '#38bdf8' : '#fbbf24') : '#94a3b8';
				}
				const msg = desired
					? _t('🎮 Portas de Jogos & NAT Aberto Inteligente ativados! 80+ jogos competitivos, Consoles (PS5/Xbox/Switch) e Cloud Gaming marcados com CS4 + Conntrack 0xa0 (via exclusiva < 1 ms Upload/Download) + BQL Físico 64 KB calibrado.')
					: _t('⏸️ Portas de Jogos & NAT Aberto desativados. Cadeias ark_gaming_ports / ark_gaming_forward limpas e BQL físico restaurado ao padrão do kernel.');
				this.triggerImmediateRefresh(msg, 'info');
			}, this))
			.catch(function(e) {
				if (input) {
					input.disabled = false;
					input.checked = !desired;
				}
				if (stateEl) {
					stateEl.textContent = !desired ? (isSqmOn ? _t('ATIVO (Fila < 1 ms)') : _t('Lembrado (Standby)')) : _t('Desativado');
					stateEl.style.color = !desired ? (isSqmOn ? '#38bdf8' : '#fbbf24') : '#94a3b8';
				}
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
			});
	},
	togglePacketSteering: function(input) {
		if (isSatelliteOrAp(this.currentData)) {
			if (input) input.checked = false;
			return Promise.resolve();
		}
		const desired = !!(input && input.checked);
		const stateEl = document.getElementById('ex-qos-packet-steering-state');
		if (input) input.disabled = true;
		if (stateEl) stateEl.textContent = _t('Aplicando…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-packet-steering', desired ? '1' : '0'])
			.then(L.bind(function(res) {
				if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao alternar Packet Steering Multi-Core'));
				if (input) input.disabled = false;
				if (stateEl) {
					stateEl.textContent = desired ? _t('ATIVO (RPS Multi-Core)') : _t('Desativado');
					stateEl.style.color = desired ? '#2dd4bf' : '#94a3b8';
				}
				const msg = desired
					? _t('Packet Steering Multi-Core ativado (RPS ARK Tune)! Recepção física distribuída entre os núcleos da CPU para máximo throughput Gigabit e menor latência.')
					: _t('Packet Steering Multi-Core desativado. Filas RPS físicas retornadas à afinidade manual.');
				this.triggerImmediateRefresh(msg, 'info');
			}, this))
			.catch(function(e) {
				if (input) {
					input.disabled = false;
					input.checked = !desired;
				}
				if (stateEl) {
					stateEl.textContent = !desired ? _t('ATIVO (RPS Multi-Core)') : _t('Desativado');
					stateEl.style.color = !desired ? '#2dd4bf' : '#94a3b8';
				}
				ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger');
			});
	},
	_buildMarginControlBar: function(initialParsed, onChange) {
		const clampPct = function(v) {
			const n = Math.round(Number(v));
			return isFinite(n) ? Math.max(0, Math.min(50, n)) : 10;
		};
		const basePct = clampPct(initialParsed && initialParsed.pct != null ? initialParsed.pct : 10);
		const initDl = clampPct(initialParsed && initialParsed.dlPct != null ? initialParsed.dlPct : basePct);
		const initUl = clampPct(initialParsed && initialParsed.ulPct != null ? initialParsed.ulPct : basePct);
		const state = {
			isManual: !!(initialParsed && initialParsed.isManual),
			dlPct: initDl,
			ulPct: initUl,
			isSplit: !!(initialParsed && (initialParsed.isSplit || initDl !== initUl)),
			disabled: false
		};
		const fmtPct = function(p) { return p > 0 ? ('-' + p + '%') : '0%'; };
		const setImp = function(el, prop, val) {
			if (!el || !el.style) return;
			const camel = prop.replace(/-([a-z])/g, function(_, c) { return c.toUpperCase(); });
			el.style[camel] = val;
			if (typeof el.style.setProperty === 'function') {
				el.style.setProperty(prop, val, 'important');
			}
		};
		const presets = [
			{ pct: 0, label: _t('0% (Sem desconto)') },
			{ pct: 5, label: '-5%' },
			{ pct: 10, label: _t('-10% (Ideal)') },
			{ pct: 15, label: '-15%' }
		];
		const presetBtns = [];
		const splitToggleBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button ex-mini-button ark-margin-split-toggle',
			style: 'min-height:40px; padding:4px 12px; font-size:12px; font-weight:700; border-radius:8px; cursor:pointer;'
		}, [_t('Separar ↓ / ↑')]);
		const manualBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button ex-mini-button',
			style: 'min-height:40px; padding:4px 12px; font-size:12px; font-weight:650; border-radius:8px; cursor:pointer;'
		}, [_t('Ajuste Manual')]);
		const minusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Diminuir desconto em 1%')
		}, ['−']);
		const pctBadge = E('span', {
			style: 'font-size:12px; font-weight:700; color:#93c5fd; min-width:96px; text-align:center; padding:8px 10px; border-radius:8px; background:rgba(59,130,246,0.14); border:1px solid rgba(59,130,246,0.30);'
		}, ['']);
		const plusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Aumentar desconto em 1%')
		}, ['+']);
		const stepperWrap = E('div', {
			style: 'display:inline-flex; align-items:center; gap:6px; margin-left:auto;'
		}, [minusBtn, pctBadge, plusBtn]);

		const dlMinusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Diminuir desconto de Download em 1%')
		}, ['−']);
		const dlBadge = E('span', {
			style: 'font-size:12.5px; font-weight:750; color:#93c5fd; min-width:54px; text-align:center; padding:7px 8px; border-radius:8px; background:rgba(59,130,246,0.16); border:1px solid rgba(59,130,246,0.34);'
		}, ['']);
		const dlPlusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Aumentar desconto de Download em 1%')
		}, ['+']);
		const ulMinusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Diminuir desconto de Upload em 1%')
		}, ['−']);
		const ulBadge = E('span', {
			style: 'font-size:12.5px; font-weight:750; color:#93c5fd; min-width:54px; text-align:center; padding:7px 8px; border-radius:8px; background:rgba(59,130,246,0.16); border:1px solid rgba(59,130,246,0.34);'
		}, ['']);
		const ulPlusBtn = E('button', {
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral ex-mini-button',
			style: 'min-width:40px; min-height:40px; padding:0 10px; font-size:15px; font-weight:800; border-radius:8px; cursor:pointer;',
			'aria-label': _t('Aumentar desconto de Upload em 1%')
		}, ['+']);

		const splitWrap = E('div', {
			class: 'ark-margin-split-grid',
			style: 'display:none; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); gap:8px; margin-top:8px;'
		}, [
			E('div', {
				style: 'display:flex; align-items:center; justify-content:space-between; gap:8px; min-width:0; padding:8px 10px; border-radius:10px; background:rgba(15,23,42,0.45); border:1px solid rgba(59,130,246,0.28);'
			}, [
				E('span', { style: 'font-size:12.5px; font-weight:700; color:#e2e8f0; white-space:nowrap;' }, ['📥 ' + _t('Download')]),
				E('div', { style: 'display:inline-flex; align-items:center; gap:6px; flex-shrink:0;' }, [dlMinusBtn, dlBadge, dlPlusBtn])
			]),
			E('div', {
				style: 'display:flex; align-items:center; justify-content:space-between; gap:8px; min-width:0; padding:8px 10px; border-radius:10px; background:rgba(15,23,42,0.45); border:1px solid rgba(59,130,246,0.28);'
			}, [
				E('span', { style: 'font-size:12.5px; font-weight:700; color:#e2e8f0; white-space:nowrap;' }, ['📤 ' + _t('Upload')]),
				E('div', { style: 'display:inline-flex; align-items:center; gap:6px; flex-shrink:0;' }, [ulMinusBtn, ulBadge, ulPlusBtn])
			])
		]);

		const hintEl = E('small', {
			class: 'ex-muted',
			style: 'display:block; margin-top:6px; font-size:11.5px; line-height:1.4;'
		}, ['']);

		const styleChip = function(btn, active, variant) {
			if (active) {
				if (variant === 'manual') {
					setImp(btn, 'background', 'rgba(245,158,11,0.22)');
					setImp(btn, 'border-color', '#f59e0b');
					setImp(btn, 'color', '#fde68a');
				} else if (variant === 'split') {
					setImp(btn, 'background', 'rgba(56,189,248,0.22)');
					setImp(btn, 'border-color', '#38bdf8');
					setImp(btn, 'color', '#e0f2fe');
				} else {
					setImp(btn, 'background', 'rgba(59,130,246,0.28)');
					setImp(btn, 'border-color', '#3b82f6');
					setImp(btn, 'color', '#eff6ff');
				}
			} else {
				setImp(btn, 'background', 'rgba(255,255,255,0.04)');
				setImp(btn, 'border-color', 'rgba(148,163,184,0.28)');
				setImp(btn, 'color', '#cbd5e1');
			}
		};

		const renderState = function(notify) {
			const isSymmetric = state.dlPct === state.ulPct;
			presetBtns.forEach(function(item) {
				styleChip(item.btn, !state.isManual && isSymmetric && state.dlPct === item.pct, 'preset');
				item.btn.disabled = state.disabled;
			});
			styleChip(manualBtn, state.isManual, 'manual');
			manualBtn.disabled = state.disabled;

			setImp(splitToggleBtn, 'display', state.isManual ? 'none' : 'inline-flex');
			splitToggleBtn.disabled = state.disabled;
			splitToggleBtn.textContent = state.isSplit ? _t('Unificar ↓ = ↑') : _t('Separar ↓ / ↑');
			splitToggleBtn.setAttribute('title', state.isSplit
				? _t('Aplicar o mesmo desconto em Download e Upload')
				: _t('Definir descontos diferentes para Download e Upload'));
			styleChip(splitToggleBtn, state.isSplit, 'split');

			minusBtn.disabled = state.disabled || state.dlPct <= 0;
			plusBtn.disabled = state.disabled || state.dlPct >= 50;
			stepperWrap.style.display = (!state.isManual && !state.isSplit) ? 'inline-flex' : 'none';
			pctBadge.textContent = _t('Desconto:') + ' ' + fmtPct(state.dlPct);

			dlMinusBtn.disabled = state.disabled || state.dlPct <= 0;
			dlPlusBtn.disabled = state.disabled || state.dlPct >= 50;
			ulMinusBtn.disabled = state.disabled || state.ulPct <= 0;
			ulPlusBtn.disabled = state.disabled || state.ulPct >= 50;
			dlBadge.textContent = fmtPct(state.dlPct);
			ulBadge.textContent = fmtPct(state.ulPct);
			splitWrap.style.display = (!state.isManual && state.isSplit) ? 'grid' : 'none';

			if (state.isManual) {
				hintEl.textContent = _t('Modo manual: você define Download e Upload livres nas filas sem alterar o valor do seu plano contratado.');
			} else if (state.dlPct === 0 && state.ulPct === 0) {
				hintEl.textContent = _t('100% da velocidade do plano aplicada em Download e Upload (sem desconto).');
			} else if (isSymmetric) {
				hintEl.textContent = _t('O painel mantém a velocidade do plano visível e aplica -%s% internamente em Download e Upload contra bufferbloat.').replace('%s', String(state.dlPct));
			} else {
				hintEl.textContent = _t('O painel mantém a velocidade do plano visível e aplica %1 no Download e %2 no Upload contra bufferbloat.')
					.replace('%1', fmtPct(state.dlPct))
					.replace('%2', fmtPct(state.ulPct));
			}
			if (notify && typeof onChange === 'function') onChange();
		};

		presets.forEach(function(p) {
			const b = E('button', {
				type: 'button',
				class: 'btn cbi-button ex-mini-button',
				style: 'min-height:40px; padding:4px 12px; font-size:12px; font-weight:650; border-radius:8px; cursor:pointer;',
				click: function() {
					state.isManual = false;
					state.isSplit = false;
					state.dlPct = p.pct;
					state.ulPct = p.pct;
					renderState(true);
				}
			}, [p.label]);
			presetBtns.push({ pct: p.pct, btn: b });
		});
		splitToggleBtn.addEventListener('click', function() {
			state.isManual = false;
			if (state.isSplit) {
				state.isSplit = false;
				state.ulPct = state.dlPct;
				renderState(true);
			} else {
				state.isSplit = true;
				renderState(false);
			}
		});
		manualBtn.addEventListener('click', function() {
			state.isManual = true;
			renderState(true);
		});
		minusBtn.addEventListener('click', function() {
			state.isManual = false;
			const next = Math.max(0, state.dlPct - 1);
			state.dlPct = next;
			state.ulPct = next;
			renderState(true);
		});
		plusBtn.addEventListener('click', function() {
			state.isManual = false;
			const next = Math.min(50, state.dlPct + 1);
			state.dlPct = next;
			state.ulPct = next;
			renderState(true);
		});
		dlMinusBtn.addEventListener('click', function() {
			state.isManual = false;
			state.dlPct = Math.max(0, state.dlPct - 1);
			renderState(true);
		});
		dlPlusBtn.addEventListener('click', function() {
			state.isManual = false;
			state.dlPct = Math.min(50, state.dlPct + 1);
			renderState(true);
		});
		ulMinusBtn.addEventListener('click', function() {
			state.isManual = false;
			state.ulPct = Math.max(0, state.ulPct - 1);
			renderState(true);
		});
		ulPlusBtn.addEventListener('click', function() {
			state.isManual = false;
			state.ulPct = Math.min(50, state.ulPct + 1);
			renderState(true);
		});

		const headerRow = E('div', {
			style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:6px; margin-bottom:6px;'
		}, [
			E('span', { style: 'font-size:11.5px; font-weight:650; color:#cbd5e1;' }, [_t('Folga anti-bufferbloat (Download e Upload)')]),
			splitToggleBtn
		]);

		const row = E('div', {
			style: 'display:flex; flex-wrap:wrap; align-items:center; gap:6px;'
		}, presetBtns.map(function(i) { return i.btn; }).concat([manualBtn, stepperWrap]));

		const wrap = E('div', { style: 'margin-top:8px;' }, [
			headerRow,
			row,
			splitWrap,
			hintEl
		]);

		renderState(false);
		return {
			el: wrap,
			getMode: function() {
				if (state.isManual) return 'custom';
				return state.dlPct === state.ulPct ? ('pct_' + state.dlPct) : ('pct_' + state.dlPct + '_' + state.ulPct);
			},
			isManual: function() { return state.isManual; },
			isSplit: function() { return state.isSplit; },
			getPct: function() { return state.dlPct; },
			getDlPct: function() { return state.dlPct; },
			getUlPct: function() { return state.ulPct; },
			setManual: function() { state.isManual = true; renderState(true); },
			setPct: function(n) {
				const v = clampPct(n);
				state.isManual = false;
				state.isSplit = false;
				state.dlPct = v;
				state.ulPct = v;
				renderState(true);
			},
			setPcts: function(dl, ul) {
				const d = clampPct(dl);
				const u = clampPct(ul);
				state.isManual = false;
				state.dlPct = d;
				state.ulPct = u;
				state.isSplit = d !== u;
				renderState(true);
			},
			setDisabled: function(dis) { state.disabled = !!dis; renderState(false); }
		};
	},
	editSqmLimits: function(presetDown, presetUp, targetWan){
		if (isSatelliteOrAp(this.currentData)) {
			ui.showModal(_t('Blindagem de Ponto de Acesso'), [
				E('div', { class: 'alert-message warning' }, [
					E('p', { style: 'margin-bottom: 8px; font-weight: 600;' }, [
						_t('🛡️ O controle de Bufferbloat (SQM / CAKE) é exclusivo do Roteador Mestre.')
					]),
					E('p', {}, [
						_t('Este roteador opera como Ponto de Acesso (AP) em ponte transparente. O gerenciamento de tráfego de internet e filas SQM deve ser feito diretamente no roteador principal para evitar degradação de desempenho local.')
					])
				]),
				E('div', { class: 'right', style: 'margin-top: 14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Entendido')])
				])
			]);
			return Promise.resolve();
		}
		if ((!presetDown || !presetUp) && window._lastSpeedtestResult) {
			presetDown = presetDown || window._lastSpeedtestResult.down;
			presetUp = presetUp || window._lastSpeedtestResult.up;
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-sqm-audit'])
		.then(L.bind(function(auditRes) {
			let audit = {};
			try { audit = JSON.parse(auditRes.stdout || '{}'); } catch(e) {}
			const data=this.currentData||{}, netMap=values(data.networkConfig), sqm=values(data.sqm), qosValues=values(data.qos), qos=qosValues.main||{}, qosGuest=qosValues.guest||{};
			const field=function(label,value,hint){const node=E('input',{type:'number',class:'cbi-input-text',min:0,max:100000,step:'0.1',placeholder:_t('0 (ilimitado)'),value:kbpsToMbpsInput(value)});return {node:node,row:E('label',{class:'ex-qos-edit-field'},[E('span',{},[label+' (Mbps)']),node,E('small',{class:'ex-muted'},[hint||_t('Mbps • 0 ou vazio = ilimitado')])])};};
			const profiles=sqmWanProfiles(Object.assign({}, data, { sqmAudit: audit }));
			const guestDownloadLimit=qosGuest.download_kbps||qos.guest_download_kbps||0, guestUploadLimit=qosGuest.upload_kbps||qos.guest_upload_kbps||0;
			const fwDefs = Object.values(values(data.firewallConfig)).find(function(s) { return s && s['.type'] === 'defaults'; }) || {};
			const isFlowOffloadActive = fwDefs.flow_offloading === '1';
			const cakeMemlimit = audit.cake_memlimit || '32M';
			const initialWaveformAplus = (audit.waveform_aplus_mode !== false) && !profiles.some(function(p) {
				return sqm[p.section] && sqm[p.section].waveform_aplus === '0';
			});
			const initialGamingPorts = (audit.gaming_ports_enabled !== false) && !profiles.some(function(p) {
				return sqm[p.section] && sqm[p.section].gaming_ports === '0';
			});
			const initialPacketSteering = (audit.packet_steering_enabled !== false) && !profiles.some(function(p) {
				return sqm[p.section] && sqm[p.section].packet_steering === '0';
			});
			const modalArkShaperCapable = (typeof this.isArkShaperCapable === 'function')
				? this.isArkShaperCapable(data, audit)
				: !!audit.ark_shaper_capable;
			let selectedModalEngine = (typeof this.resolveSqmEngine === 'function')
				? this.resolveSqmEngine(data, audit)
				: ((audit.sqm_engine === 'hfsc_fq_codel' || profiles.some(function(p) {
					const q = sqm[p.section];
					return q && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos');
				})) ? 'hfsc_fq_codel' : 'cake');
			const cakeCutoffMbps = parseInt(audit.cake_ingress_cutoff_mbps, 10) || 330;
			const firstQueueMode = (profiles[0] && sqm[profiles[0].section] && sqm[profiles[0].section].cake_ingress_mode) || '';
			const initialCakeIngressMode = (audit.cake_ingress_mode === 'turbo' || audit.cake_ingress_mode === 'full' || audit.cake_ingress_mode === 'auto')
				? audit.cake_ingress_mode
				: ((firstQueueMode === 'turbo' || firstQueueMode === 'full' || firstQueueMode === 'auto') ? firstQueueMode : 'auto');
			let updateCakeIngressHint = function() {};
			let cakeIngressModeBanner = null;
			const rawCpuArch = String(audit.cpu_arch || '').toLowerCase();
			const isArm64NoCakeMqRss = (rawCpuArch.indexOf('aarch64') !== -1 || rawCpuArch.indexOf('arm64') !== -1 || rawCpuArch.indexOf('armv8') !== -1) && !audit.cake_mq_active;
			const isArkKernelCustom = !!audit.ark_kernel_custom;
			let selectedKernelAccel = (audit.ark_kernel_accel === 'off') ? 'off' : 'auto';
			let kernelAccelTouched = false;
			const isEffectiveSfoPostIfb = function() {
				return !!((audit.ark_kernel_sfo_post_ifb || (isArkKernelCustom && kernelAccelTouched)) && selectedKernelAccel !== 'off');
			};
			let selectedHybridOffload = (audit.hybrid_flow_offload && String(audit.hybrid_flow_offload) !== '0') ? 'auto' : '0';
			let hybridOffloadTouched = false;
			let selectedHybridWifiMode = (audit.hybrid_wifi_mode === 'sqm') ? 'sqm' : 'fast';
			const initHybridWifiDlKbps = parseInt(audit.hybrid_wifi_dl_kbps, 10) || 0;
			let selectedHybridWifiDlMbps = initHybridWifiDlKbps > 0 ? kbpsToMbpsInput(initHybridWifiDlKbps) : '';
			let hybridWifiTouched = false;
			const hybridSyncCbs = [];
			const syncAllHybridCallouts = function() {
				hybridSyncCbs.forEach(function(cb) { cb(); });
			};

			const editors=profiles.map(L.bind(function(profile){
				const netSec=netMap[profile.network]||{};
				const queue=sqm[profile.section]||{},enabled=E('input',{type:'checkbox'}),download=field(_t('Limite Manual Download'),queue.download),upload=field(_t('Limite Manual Upload'),queue.upload);
				enabled.checked=queue.enabled==='1';
				let userTouchedEnabled = false;
				let autoArmedQueue = false;
				const queueStateHint = E('small', { class: 'ex-qos-queue-hint', style: 'font-size: 11px; color: #94a3b8;' }, []);

				const initPlanDl = Number(netSec.ark_plan_dl_kbps || 0) > 0 ? kbpsToMbpsInput(netSec.ark_plan_dl_kbps) : '';
				const initPlanUl = Number(netSec.ark_plan_ul_kbps || 0) > 0 ? kbpsToMbpsInput(netSec.ark_plan_ul_kbps) : '';
				const hasInitPlan = !!(initPlanDl || initPlanUl);
				const hasManualRatesOnly = !hasInitPlan && (Number(queue.download || 0) > 0 || Number(queue.upload || 0) > 0);
				const parsedMargin = arkParseSqmMargin(queue.ark_margin_mode, !hasManualRatesOnly);
				const planDlInput = E('input', { type: 'number', class: 'cbi-input-text', min: 0, max: 100000, step: '0.1', placeholder: _t('Ex: 800'), value: initPlanDl, style: 'min-width:0;min-height:40px;' });
				const planUlInput = E('input', { type: 'number', class: 'cbi-input-text', min: 0, max: 100000, step: '0.1', placeholder: _t('Ex: 800'), value: initPlanUl, style: 'min-width:0;min-height:40px;' });

				const manualDirGrid = E('div', { class: 'ex-qos-dir-grid', style: 'display: none; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 14px; margin-top: 12px;' }, [
					E('div', { class: 'ex-qos-dir-box', style: 'background: rgba(245,158,11,0.06); border: 1px solid rgba(245,158,11,0.22); border-radius: 10px; padding: 12px;' }, [
						E('div', { style: 'display: flex; align-items: center; gap: 6px; margin-bottom: 6px;' }, [
							E('span', { style: 'font-size: 15px;' }, ['📥']),
							E('strong', { style: 'font-size: 13px; color: var(--ark-text-main, #fff);' }, [_t('Download Manual')])
						]),
						download.row
					]),
					E('div', { class: 'ex-qos-dir-box', style: 'background: rgba(245,158,11,0.06); border: 1px solid rgba(245,158,11,0.22); border-radius: 10px; padding: 12px;' }, [
						E('div', { style: 'display: flex; align-items: center; gap: 6px; margin-bottom: 6px;' }, [
							E('span', { style: 'font-size: 15px;' }, ['📤']),
							E('strong', { style: 'font-size: 13px; color: var(--ark-text-main, #fff);' }, [_t('Upload Manual')])
						]),
						upload.row
					])
				]);

				const syncEffectiveRates = function() {
					const isMan = marginCtrl.isManual();
					manualDirGrid.style.display = isMan ? 'grid' : 'none';
					if (!isMan) {
						const modeStr = marginCtrl.getMode();
						const pDl = String(planDlInput.value || '').trim();
						const pUl = String(planUlInput.value || '').trim();
						if (pDl !== '') {
							const cDl = arkCalcSqmMarginMbps(pDl, 'download', modeStr);
							if (cDl != null) download.node.value = String(cDl);
						} else {
							download.node.value = '0';
						}
						if (pUl !== '') {
							const cUl = arkCalcSqmMarginMbps(pUl, 'upload', modeStr);
							if (cUl != null) upload.node.value = String(cUl);
						} else {
							upload.node.value = '0';
						}
					}
					updateCakeIngressHint();
				};

				const hybridInlineInput = E('input', {
					type: 'checkbox',
					checked: selectedHybridOffload !== '0' ? '' : null,
					change: function(ev) {
						selectedHybridOffload = ev.currentTarget.checked ? 'auto' : '0';
						hybridOffloadTouched = true;
						syncAllHybridCallouts();
					}
				});
				const hybridInlineState = E('strong', { style: 'font-size: 11.5px;' }, []);
				const hybridWifiModeSelect = E('select', {
					class: 'cbi-input-select',
					style: 'width:100%;min-height:40px;',
					change: function(ev) {
						selectedHybridWifiMode = ev.currentTarget.value === 'sqm' ? 'sqm' : 'fast';
						hybridWifiTouched = true;
						syncAllHybridCallouts();
					}
				}, [
					E('option', { value: 'fast' }, [_t('Velocidade Máxima no Wi-Fi (Fastpath + AQL 2.5 ms)')]),
					E('option', { value: 'sqm' }, [_t('SQM Dedicado no Wi-Fi (Nota A+ • Cabo em Fastpath)')])
				]);
				hybridWifiModeSelect.value = selectedHybridWifiMode;
				const hybridWifiDlInput = E('input', {
					type: 'number',
					class: 'cbi-input-text',
					min: 0,
					max: 100000,
					step: '0.1',
					placeholder: _t('Padrão: mesmo do SQM WAN'),
					value: selectedHybridWifiDlMbps,
					style: 'width:100%;min-height:40px;',
					input: function(ev) {
						selectedHybridWifiDlMbps = String(ev.currentTarget.value || '').trim();
						hybridWifiTouched = true;
						syncAllHybridCallouts();
					}
				});
				const hybridWifiDlWrap = E('label', { style: 'display:none;flex-direction:column;gap:4px;min-width:0;' }, [
					E('span', { style: 'font-size:11.5px;font-weight:600;color:#cbd5e1;' }, [_t('Limite Download Wi-Fi (Mbps)')]),
					hybridWifiDlInput,
					E('small', { class: 'ex-muted', style: 'font-size:10.5px;line-height:1.35;' }, [_t('Zero peso extra de RAM/CPU: reutiliza o CAKE da WAN só para o Wi-Fi enquanto o cabo usa Fastpath.')])
				]);
				const hybridWifiBox = E('div', {
					class: 'ex-qos-hybrid-wifi-box',
					style: 'display:none;width:100%;padding-top:10px;border-top:1px solid rgba(245,158,11,0.22);grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:10px;align-items:start;'
				}, [
					E('label', { style: 'display:flex;flex-direction:column;gap:4px;min-width:0;' }, [
						E('span', { style: 'font-size:11.5px;font-weight:600;color:#cbd5e1;' }, [_t('Modo Wi-Fi no Híbrido')]),
						hybridWifiModeSelect
					]),
					hybridWifiDlWrap
				]);
				const hybridArkKernelNote = E('div', {
					class: 'ex-qos-hybrid-ark-kernel-note',
					style: 'display:none;width:100%;padding:8px 10px;border-radius:8px;background:rgba(16,185,129,0.12);border:1px solid rgba(16,185,129,0.34);font-size:11.5px;color:#a7f3d0;line-height:1.4;'
				}, [_t('⚡ Kernel ARK ativo: Wi-Fi + Cabo já protegidos nativamente por cake_mq + SFO pós-IFB (sem perda de velocidade nem modo separado).')]);
				const hybridInlineCallout = E('div', {
					class: 'ex-qos-hybrid-inline-callout',
					style: 'display:none;margin-top:10px;padding:10px 12px;border-radius:10px;background:rgba(245,158,11,0.10);border:1px solid rgba(245,158,11,0.34);align-items:center;justify-content:space-between;flex-wrap:wrap;gap:10px;'
				}, [
					E('div', { style: 'flex:1 1 260px;min-width:0;' }, [
						E('strong', { style: 'display:block;font-size:12px;color:#fbbf24;' }, [_t('⚡ Modo Híbrido (Hybrid Flow Offload)')]),
						E('small', { class: 'ex-muted', style: 'display:block;font-size:11px;line-height:1.4;' }, [_t('Plano >= 550 Mbps em ARM64 sem cake_mq RSS: ative para manter a velocidade total do download sem saturar a CPU.')])
					]),
					E('div', { style: 'display:flex;align-items:center;gap:8px;' }, [
						hybridInlineState,
						E('label', { class: 'ex-switch' }, [hybridInlineInput, E('span', { class: 'ex-switch-slider' })])
					]),
					hybridArkKernelNote,
					hybridWifiBox
				]);

				const syncHybridInline = function() {
					const effDl = Math.max(parseFloat(planDlInput.value || 0) || 0, parseFloat(download.node.value || 0) || 0);
					const on = selectedHybridOffload !== '0';
					const nativePostIfb = isEffectiveSfoPostIfb();
					const effectiveOn = hybridOffloadTouched ? on : (on || (nativePostIfb && (audit.hybrid_flow_offload == null || kernelAccelTouched)));
					hybridInlineCallout.style.display = ((isArm64NoCakeMqRss && effDl >= 550) || effectiveOn || nativePostIfb || hybridOffloadTouched) ? 'flex' : 'none';
					hybridInlineInput.checked = effectiveOn;
					hybridInlineState.textContent = effectiveOn ? _t('Ativo') : _t('Desativado');
					hybridInlineState.style.color = effectiveOn ? '#34d399' : '#94a3b8';
					hybridArkKernelNote.style.display = (nativePostIfb && effectiveOn) ? 'block' : 'none';
					hybridWifiBox.style.display = (effectiveOn && !nativePostIfb) ? 'grid' : 'none';
					if (hybridWifiModeSelect.value !== selectedHybridWifiMode) hybridWifiModeSelect.value = selectedHybridWifiMode;
					if (document.activeElement !== hybridWifiDlInput && hybridWifiDlInput.value !== selectedHybridWifiDlMbps) hybridWifiDlInput.value = selectedHybridWifiDlMbps;
					hybridWifiDlWrap.style.display = (effectiveOn && !nativePostIfb && selectedHybridWifiMode === 'sqm') ? 'flex' : 'none';
				};
				hybridSyncCbs.push(syncHybridInline);

				const updateQueueToggleFeedback = function() {
					const hasPos = (parseFloat(planDlInput.value || 0) || 0) > 0 || (parseFloat(planUlInput.value || 0) || 0) > 0 || (parseFloat(download.node.value || 0) || 0) > 0 || (parseFloat(upload.node.value || 0) || 0) > 0;
					if (enabled.checked && autoArmedQueue) {
						queueStateHint.textContent = _t('Ativada automaticamente ao definir velocidade');
						queueStateHint.style.color = '#34d399';
					} else if (enabled.checked) {
						queueStateHint.textContent = _t('Fila ativa ao salvar');
						queueStateHint.style.color = '#93c5fd';
					} else if (!enabled.checked && userTouchedEnabled && hasPos) {
						queueStateHint.textContent = _t('Desativada manualmente (limites salvos em espera)');
						queueStateHint.style.color = '#fbbf24';
					} else {
						queueStateHint.textContent = _t('Desativada');
						queueStateHint.style.color = '#94a3b8';
					}
				};

				const maybeAutoArmQueue = function(isUserEdit) {
					const hasPos = (parseFloat(planDlInput.value || 0) || 0) > 0 || (parseFloat(planUlInput.value || 0) || 0) > 0 || (parseFloat(download.node.value || 0) || 0) > 0 || (parseFloat(upload.node.value || 0) || 0) > 0;
					if (isUserEdit && hasPos && !enabled.checked && !userTouchedEnabled) {
						enabled.checked = true;
						autoArmedQueue = true;
					}
					updateQueueToggleFeedback();
					syncHybridInline();
				};

				enabled.addEventListener('change', function() {
					userTouchedEnabled = true;
					autoArmedQueue = false;
					updateQueueToggleFeedback();
				});

				const marginCtrl = this._buildMarginControlBar(parsedMargin, syncEffectiveRates);
				planDlInput.addEventListener('input', function() { syncEffectiveRates(); maybeAutoArmQueue(true); });
				planUlInput.addEventListener('input', function() { syncEffectiveRates(); maybeAutoArmQueue(true); });
				download.node.addEventListener('input', function() { updateCakeIngressHint(); maybeAutoArmQueue(true); });
				upload.node.addEventListener('input', function() { maybeAutoArmQueue(true); });
				syncEffectiveRates();
				maybeAutoArmQueue(false);

				const planSyncBar = E('div', { style: 'padding: 12px 14px; border-radius: 12px; background: rgba(59,130,246,0.08); border: 1px solid rgba(59,130,246,0.24);' }, [
					E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:6px; margin-bottom:10px;' }, [
						E('strong', { style: 'font-size:12.5px; color:#93c5fd;' }, ['🔗 ' + _t('Plano Contratado (Sincronizado com WAN)')]),
						E('small', { class: 'ex-muted', style: 'font-size:11px;' }, [_t('Editar aqui atualiza a WAN e vice-versa.')])
					]),
					E('div', { style: 'display:grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap:12px;' }, [
						E('label', { class: 'ex-qos-edit-field', style: 'margin:0;' }, [E('span', {}, ['📥 ' + _t('Plano Download (Mbps)')]), planDlInput]),
						E('label', { class: 'ex-qos-edit-field', style: 'margin:0;' }, [E('span', {}, ['📤 ' + _t('Plano Upload (Mbps)')]), planUlInput])
					]),
					hybridInlineCallout,
					marginCtrl.el
				]);

				// 3. Link Layer Overhead & CAKE Parameters
				const curLinklayer = queue.linklayer || 'none';
				const curOverhead = parseInt(queue.overhead || 0, 10);
				const curEqdisc = queue.eqdisc_opts || ('diffserv4 nat dual-srchost no-ack-filter wash memlimit ' + cakeMemlimit);
				const curIqdisc = queue.iqdisc_opts || ('besteffort nat dual-dsthost wash ingress rtt 100ms memlimit ' + cakeMemlimit);

				const isPppoe = profile.proto === 'pppoe' || String(profile.device || '').indexOf('pppoe') === 0;
				const hasVlan = /\.[0-9]+$/.test(String(netSec.device || profile.shape_dev || profile.device || '')) || /^[1-9][0-9]*$/.test(String(netSec.ark_vlan || ''));
				const wanMedia = arkNormalizeWanMedia(profile.ark_wan_media || netSec.ark_wan_media || '');
				const recommendedFraming = arkWanRecommendedFraming(wanMedia, profile.proto, hasVlan);
				const optimalOverheadVal = recommendedFraming.overheadVal;
				const curHasPtm = /(?:^|\s)ptm(?:\s|$)/.test(curEqdisc + ' ' + curIqdisc);
				let targetOverheadVal = optimalOverheadVal;
				if (curLinklayer === 'atm') {
					targetOverheadVal = (curOverhead === 10 || curOverhead === 14 || curOverhead === 32 || curOverhead === 44) ? ('atm|' + curOverhead) : 'atm|44';
				} else if (curLinklayer === 'ethernet' && curHasPtm) {
					targetOverheadVal = (curOverhead === 22 || curOverhead === 30 || curOverhead === 34) ? ('ptm|' + curOverhead) : 'ptm|30';
				} else if (curLinklayer === 'ethernet' && (curOverhead === 18 || curOverhead === 28 || curOverhead === 34 || curOverhead === 38 || curOverhead === 42 || curOverhead === 44 || curOverhead === 48)) {
					targetOverheadVal = 'ethernet|' + curOverhead;
				} else if (curLinklayer === 'none' && !queue.linklayer) {
					targetOverheadVal = optimalOverheadVal;
				} else if (curLinklayer === 'none') {
					targetOverheadVal = 'none|0';
				}

				const overheadSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; margin-top: 4px; min-height: 40px;' }, [
					E('option', { value: 'none|0' }, [_t('Nenhum / Ethernet Pura (0 bytes overhead)')]),
					E('option', { value: 'ethernet|18' }, [_t('Cabo DOCSIS / Ethernet Padrão (18 bytes)') + (optimalOverheadVal === 'ethernet|18' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ptm|22' }, [_t('VDSL2 / G.fast IPoE (PTM 22 bytes)') + (optimalOverheadVal === 'ptm|22' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ethernet|28' }, [_t('Fibra GPON / PPPoE Direto (28 bytes)')]),
					E('option', { value: 'ptm|30' }, [_t('VDSL2 / G.fast PPPoE (PTM 30 bytes)') + (optimalOverheadVal === 'ptm|30' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ptm|34' }, [_t('VDSL2 / G.fast PPPoE + VLAN (PTM 34 bytes)') + (optimalOverheadVal === 'ptm|34' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ethernet|34' }, [_t('Fibra PPPoE / VLAN (34 bytes)')]),
					E('option', { value: 'ethernet|38' }, [_t('Fibra FTTH IPoE / Ethernet Direta (38 bytes)') + (optimalOverheadVal === 'ethernet|38' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ethernet|42' }, [_t('Fibra FTTH IPoE + VLAN (42 bytes)') + (optimalOverheadVal === 'ethernet|42' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ethernet|44' }, [_t('Fibra FTTH / GPON PPPoE (44 bytes)') + (optimalOverheadVal === 'ethernet|44' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'ethernet|48' }, [_t('Fibra FTTH PPPoE + VLAN (48 bytes)') + (optimalOverheadVal === 'ethernet|48' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'atm|10' }, [_t('ADSL PPPoA VC-Mux (ATM 10 bytes)') + (optimalOverheadVal === 'atm|10' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'atm|14' }, [_t('ADSL PPPoA LLC (ATM 14 bytes)')]),
					E('option', { value: 'atm|32' }, [_t('ADSL IPoE / Bridge (ATM 32 bytes)') + (optimalOverheadVal === 'atm|32' ? ' — ' + _t('Recomendado para esta WAN') : '')]),
					E('option', { value: 'atm|44' }, [_t('ADSL / ADSL2+ PPPoE (ATM 44 bytes)') + (optimalOverheadVal === 'atm|44' ? ' — ' + _t('Recomendado para esta WAN') : '')])
				]);
				overheadSelect.value = targetOverheadVal;

				const shouldAutoAckFilter = function() {
					const dVal = parseFloat(download.node.value || planDlInput.value || 0) || 0;
					const uVal = parseFloat(upload.node.value || planUlInput.value || 0) || 0;
					if (uVal <= 0 || dVal <= 0) return false;
					const ratio = (wanMedia === 'docsis' || wanMedia === 'adsl_atm' || wanMedia === 'vdsl_ptm') ? 4 : 5;
					return dVal >= uVal * ratio;
				};

				const chkNat = E('input', { type: 'checkbox', checked: /(?:^|\s)nat(?:\s|$)/.test(curEqdisc) ? '' : null });
				const chkHostFair = E('input', { type: 'checkbox', checked: (curEqdisc.indexOf('dual-srchost') !== -1 || curIqdisc.indexOf('dual-dsthost') !== -1) ? '' : null });
				const chkAck = E('input', { type: 'checkbox', checked: (/(?:^|\s)ack-filter(?:\s|$)/.test(curEqdisc) || (initialWaveformAplus && shouldAutoAckFilter())) ? '' : null });
				const chkWash = E('input', { type: 'checkbox', checked: /(?:^|\s)wash(?:\s|$)/.test(curEqdisc) ? '' : null });
				const chkDiffserv = E('input', { type: 'checkbox', checked: curEqdisc.indexOf('diffserv4') !== -1 ? '' : null });
				const aplusLockBadge = E('div', {
					style: 'display: ' + (initialWaveformAplus ? 'block' : 'none') + '; padding: 6px 10px; border-radius: 8px; background: rgba(16, 185, 129, 0.12); border: 1px solid rgba(16, 185, 129, 0.35); color: #34d399; font-size: 11.5px; font-weight: 600;'
				}, [
					_t('Parâmetros calibrados pelo Modo A+ Waveform (memlimit %s, Cobalt AQM rtt 100ms / 150ms Starlink, ack-filter automático em links assimétricos, preserva ATM/PTM). Desative o Modo A+ acima para ajuste manual livre.').replace('%s', cakeMemlimit)
				]);

				const advancedDetails = E('details', { style: 'margin-top: 12px; padding: 12px 14px; background: rgba(255,255,255,0.02); border: 1px solid rgba(255,255,255,0.08); border-radius: 10px;' }, [
					E('summary', { style: 'cursor: pointer; font-weight: 700; font-size: 12px; color: #93c5fd;' }, [_t('Parâmetros Avançados do CAKE & Enquadramento (Overhead)')]),
					E('div', { style: 'margin-top: 10px; display: flex; flex-direction: column; gap: 8px;' }, [
						aplusLockBadge,
						E('label', { style: 'display: block;' }, [
							E('span', { style: 'font-weight: 600; font-size: 11.5px; display: block;' }, [_t('Tipo de Link / Overhead de Linha:')]),
							overheadSelect,
							E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Compensa cabeçalhos de Cabo DOCSIS (18B), VDSL2 PTM (30–34B), ADSL ATM (44B) ou Fibra FTTH (38–44B) para precisão anti-bufferbloat.')])
						]),
						E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 8px; margin-top: 4px;' }, [
							E('label', { style: 'display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer;' }, [
								chkNat,
								E('span', {}, [E('strong', {}, ['NAT Lookup (nat): ']), _t('Permite ao CAKE ver o IP real de cada aparelho da casa antes do NAT.')])
							]),
							E('label', { style: 'display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer;' }, [
								chkHostFair,
								E('span', {}, [E('strong', {}, ['Host Isolation (dual-srchost/dsthost): ']), _t('Divisão igualitária de banda por dispositivo (impede que um download sufoque os outros).')])
							]),
							E('label', { style: 'display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer;' }, [
								chkAck,
								E('span', {}, [E('strong', {}, [_t('Filtro de ACK TCP (ack-filter): ')]), _t('Ativado automaticamente em links assimétricos (razão ≥ 4–5:1, como DOCSIS/ADSL) e desativado em fibra simétrica.')])
							]),
							E('label', { style: 'display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer;' }, [
								chkWash,
								E('span', {}, [E('strong', {}, [_t('Limpeza DSCP (wash): ')]), _t('Higieniza marcações DSCP incorretas vindas da operadora.')])
							]),
							E('label', { style: 'display: flex; align-items: center; gap: 6px; font-size: 12px; cursor: pointer;' }, [
								chkDiffserv,
								E('span', {}, [E('strong', {}, [_t('Diffserv 4-Tiers (Upload + Download adaptativo): ')]), _t('Priorização completa no Upload e controle adaptativo por CPU no Download.')])
							])
						])
					])
				]);

				const applyAplusLock = function(locked) {
					aplusLockBadge.style.display = locked ? 'block' : 'none';
					const curOvVal = String(overheadSelect.value || '');
					const keepAtmOrPtm = curOvVal.indexOf('atm|') === 0 || curOvVal.indexOf('ptm|') === 0 || wanMedia === 'adsl_atm' || wanMedia === 'vdsl_ptm';
					if (locked) {
						if (!keepAtmOrPtm) {
							overheadSelect.value = optimalOverheadVal;
						}
						chkNat.checked = true;
						chkHostFair.checked = true;
						chkAck.checked = shouldAutoAckFilter();
						chkWash.checked = !(audit.docsis_lld_compat && wanMedia === 'docsis');
						chkDiffserv.checked = true;
					}
					overheadSelect.disabled = locked && !keepAtmOrPtm;
					chkNat.disabled = locked;
					chkHostFair.disabled = locked;
					chkAck.disabled = locked;
					chkWash.disabled = locked;
					chkDiffserv.disabled = locked;
				};
				applyAplusLock(initialWaveformAplus);
				const syncAutoAckWhenLocked = function() {
					if (chkAck.disabled) chkAck.checked = shouldAutoAckFilter();
				};
				planDlInput.addEventListener('input', syncAutoAckWhenLocked);
				planUlInput.addEventListener('input', syncAutoAckWhenLocked);
				download.node.addEventListener('input', syncAutoAckWhenLocked);
				upload.node.addEventListener('input', syncAutoAckWhenLocked);

				return {
					profile: profile,
					wanMedia: wanMedia,
					curIqdisc: curIqdisc,
					enabled: enabled,
					download: download,
					upload: upload,
					planDlInput: planDlInput,
					planUlInput: planUlInput,
					marginCtrl: marginCtrl,
					syncEffectiveRates: syncEffectiveRates,
					overheadSelect: overheadSelect,
					chkNat: chkNat,
					chkHostFair: chkHostFair,
					chkAck: chkAck,
					chkWash: chkWash,
					chkDiffserv: chkDiffserv,
					applyAplusLock: applyAplusLock,
					maybeAutoArmQueue: maybeAutoArmQueue,
					section: E('section', { class: 'ex-qos-wan-section', style: 'padding: 16px; border: 1px solid rgba(127,127,127,.18); border-radius: 14px; background: rgba(127,127,127,.05); margin-bottom: 14px;' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; margin-bottom: 12px; padding-bottom: 10px; border-bottom: 1px solid rgba(127,127,127,.12);' }, [
							E('div', { style: 'min-width: 0;' }, [
								E('h3', { style: 'margin: 0; font-size: 1.1rem; display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
									profile.label,
									E('span', { class: 'ex-pill ' + (profile.online ? 'online' : 'standby'), style: 'font-size: 0.75rem;' }, [
										profile.online ? _t('Online') : _t('Sem link')
									]),
									wanMedia !== 'auto' ? E('span', { class: 'ex-pill standby', style: 'font-size: 0.72rem;' }, [arkWanMediaLabel(wanMedia)]) : '',
									(profile.tunnel_type && profile.tunnel_type !== 'none') ? E('span', { class: 'ex-pill standby', style: 'font-size: 0.72rem;' }, [String(profile.tunnel_type).toUpperCase()]) : ''
								]),
								E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [
									_t('Interface %s • dispositivo %s').replace('%s', profile.network).replace('%s', profile.shape_dev || profile.device)
								])
							]),
							E('div', { style: 'display: flex; flex-direction: column; align-items: flex-end; gap: 4px;' }, [
								E('label', { class: 'ex-qos-edit-toggle', style: 'margin: 0; min-height: 40px; cursor: pointer; display: flex; align-items: center; gap: 8px; background: rgba(255,255,255,0.04); padding: 6px 12px; border-radius: 8px; border: 1px solid rgba(255,255,255,0.08);' }, [
									enabled,
									E('span', { style: 'font-weight: 650; font-size: 13px;' }, [_t('Ativar fila %s').replace('%s', profile.label)])
								]),
								queueStateHint
							])
						]),
						planSyncBar,
						manualDirGrid,
						advancedDetails
					])
				};
			}, this));

			const modalWaveformInput = E('input', {
				type: 'checkbox',
				checked: initialWaveformAplus ? '' : null,
				change: function(ev) {
					const on = !!ev.currentTarget.checked;
					modalWaveformState.textContent = on ? _t('ATIVO (Sobrepõe Ajustes)') : _t('Manual');
					modalWaveformState.style.color = on ? '#34d399' : '#94a3b8';
					editors.forEach(function(ed) { ed.applyAplusLock(on); });
				}
			});
			modalWaveformInput.checked = !!initialWaveformAplus;
			const modalWaveformState = E('strong', {
				class: 'ex-device-switch-state',
				style: 'color: ' + (initialWaveformAplus ? '#34d399' : '#94a3b8') + '; font-size: 12px;'
			}, [initialWaveformAplus ? _t('ATIVO (Sobrepõe Ajustes)') : _t('Manual')]);

			const waveformAplusBanner = E('div', {
				style: 'margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(16, 185, 129, 0.11), rgba(59, 130, 246, 0.09)); border: 1px solid rgba(16, 185, 129, 0.35);'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;' }, [
					E('div', { style: 'flex: 1 1 260px; min-width: 0;' }, [
						E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
							E('strong', { style: 'color: #34d399; font-size: 13.5px;' }, [_t('🏆 Modo A+ no Waveform (Calibragem Oficial ARK)')]),
							E('a', {
								href: 'https://www.waveform.com/tools/bufferbloat',
								target: '_blank',
								rel: 'noopener noreferrer',
								style: 'font-size: 11.5px; font-weight: 700; color: #60a5fa; text-decoration: none; padding: 2px 8px; border-radius: 6px; background: rgba(59, 130, 246, 0.16); border: 1px solid rgba(59, 130, 246, 0.38);'
							}, [_t('🔗 Abrir Teste Waveform Bufferbloat ↗')])
						]),
						E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
							_t('Quando ativo, aplica as otimizações oficiais ARK (memlimit %s, Cobalt AQM rtt 100ms / 150ms Starlink, Ingress adaptativo por CPU, diffserv4 com ack-filter automático em links assimétricos, preservação de ATM/PTM, WAN DSCP Wash e Wi-Fi AQL).').replace('%s', cakeMemlimit)
						])
					]),
					E('div', { class: 'ex-device-switch-control' }, [
						modalWaveformState,
						E('label', { class: 'ex-switch' }, [modalWaveformInput, E('span', { class: 'ex-switch-slider' })])
					])
				]),
				E('details', { style: 'margin-top: 10px; padding-top: 8px; border-top: 1px solid rgba(255,255,255,0.08); font-size: 12px; line-height: 1.5;' }, [
					E('summary', { style: 'cursor: pointer; font-weight: 700; color: #93c5fd; user-select: none;' }, [
						_t('Detalhes Técnicos da Engenharia Modo A+ (memlimit progressivo %s, rtt 100ms / 150ms Starlink, Cobalt AQM & Wi-Fi AQL)').replace('%s', cakeMemlimit)
					]),
					E('div', { style: 'margin-top: 8px; display: flex; flex-direction: column; gap: 8px; color: rgba(255,255,255,0.88);' }, [
						E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: rgba(0,0,0,0.22); border-left: 3px solid #f59e0b;' }, [
							E('strong', { style: 'display: block; color: #fbbf24; margin-bottom: 2px;' }, [_t('Por que o memlimit progressivo (%s) é a escala ideal?').replace('%s', cakeMemlimit)]),
							_t('No Linux 6.12 com Page Pool e skb->truesize ~4KB, conexões gigabit (>700M) com múltiplos fluxos simultâneos demandam cerca de 30-40 MB de buffer transitório. O memlimit antigo de 32M forçava descartes prematuros em rajadas. A calibração progressiva aloca %s de forma proporcional à memória RAM instalada, garantindo 0ms de fila e eliminando qualquer queda de velocidade.').replace('%s', cakeMemlimit)
						]),
						E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: rgba(0,0,0,0.22); border-left: 3px solid #10b981;' }, [
							E('strong', { style: 'display: block; color: #34d399; margin-bottom: 2px;' }, [_t('Ingress rtt 100ms (padrão seguro) / 150ms (Starlink e 4G/5G):')]),
							_t('Usa rtt 100ms com modo ingress como padrão seguro para Fibra FTTH, Cabo DOCSIS e xDSL (evitando descartes prematuros em rotas internacionais), e ajusta automaticamente para rtt 150ms em Starlink e 4G/5G FWA.')
						])
					])
				])
			]);

			const guestDown=field(_t('Visitantes download total'),guestDownloadLimit,_t('Mbps • 0 ou vazio = ilimitado')), guestUp=field(_t('Visitantes upload total'),guestUploadLimit,_t('Mbps • exemplo: 1,5 • 0 ou vazio = ilimitado'));
			const guestSection = E('section', {
				class: 'ex-qos-guest-section',
				style: 'padding: 14px 16px; border: 1px solid rgba(127,127,127,.18); border-radius: 14px; background: rgba(127,127,127,.05); margin-bottom: 16px;'
			}, [
				E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; margin-bottom: 10px; padding-bottom: 8px; border-bottom: 1px solid rgba(127,127,127,.12);' }, [
					E('div', {}, [
						E('h3', { style: 'margin: 0; font-size: 1rem; display: flex; align-items: center; gap: 6px;' }, [
							'👥 ' + _t('Rede de Visitantes (QoS Secundário)')
						]),
						E('small', { class: 'ex-muted' }, [_t('Limite máximo de velocidade que todos os aparelhos de visitas podem usar juntos.')])
					])
				]),
				E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); gap: 14px;' }, [
					guestDown.row,
					guestUp.row
				])
			]);
			const mipsNotice = audit.is_low_end_mips ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 12.5px; line-height: 1.5;' }, [
				E('strong', { style: 'display:block; margin-bottom:4px;' }, ['⚠️ ' + _t('Recomendação de Hardware: Processador MIPS') + ' (' + (audit.cpu_model || 'Single-Core 720 MHz') + ')']),
				_t('Para velocidades de download superiores a 100 Mbps, o algoritmo CAKE pode saturar a CPU (100%), reduzindo a velocidade real do link.') + ' ',
				E('div', { style: 'margin-top: 8px;' }, [
					E('button', {
						type: 'button',
						class: 'btn cbi-button cbi-button-neutral',
						style: 'font-weight: 600; font-size: 11.5px; padding: 3px 8px;',
						'click': function() {
							editors.forEach(function(ed) {
								if (ed.marginCtrl) ed.marginCtrl.setManual();
								ed.download.node.value = '0';
							});
							ui.addNotification(null, E('p', {}, [_t('Download ajustado para 0 (ilimitado). O SQM atuará apenas no Upload, eliminando o bufferbloat sem sobrecarregar a CPU.')]), 'info');
						}
					}, ['⚡ ' + _t('Otimizar: Limitar somente Upload (Zero lag sem gargalo de CPU)')])
				])
			]) : '';

			const flowOffloadNotice = isFlowOffloadActive ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 12.5px; line-height: 1.45;' }, [
				E('strong', { style: 'display: block; margin-bottom: 3px;' }, ['⚠️ ' + _t('Fastpath (Flow Offload) Ativo no Firewall')]),
				_t('O Fastpath desvia os pacotes do kernel e impede o funcionamento do SQM/CAKE. Ao salvar o SQM, o Fastpath será automaticamente desativado para garantir o controle anti-bufferbloat.')
			]) : '';

			const hasSpeedtest = (presetDown > 0 || presetUp > 0);
			const speedtestBanner = hasSpeedtest ? E('div', {
				class: 'alert-message info',
				style: 'margin-bottom: 12px; background: rgba(59, 130, 246, 0.1); border-color: rgba(59, 130, 246, 0.35); display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; border-radius: 8px; padding: 10px 14px;'
			}, [
				E('div', {}, [
					E('strong', { style: 'display: block; color: #60a5fa; font-size: 13px;' }, [_t('🎬 Medição Recente do Fast.com')]),
					E('span', { style: 'font-size: 12.5px;' }, [
						'Download: ', E('strong', {}, [presetDown + ' Mbps']), ' • Upload: ', E('strong', {}, [presetUp + ' Mbps'])
					])
				]),
				E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-action ex-mini-button',
					style: 'font-weight: 700; padding: 6px 12px;',
					click: function() {
						editors.forEach(function(ed) {
							if (targetWan && ed.profile.network !== targetWan) return;
							if (presetDown > 0 && ed.planDlInput) ed.planDlInput.value = String(Math.round(presetDown * 10) / 10);
							if (presetUp > 0 && ed.planUlInput) ed.planUlInput.value = String(Math.round(presetUp * 10) / 10);
							if (ed.marginCtrl) ed.marginCtrl.setPct(10);
							if (ed.maybeAutoArmQueue) ed.maybeAutoArmQueue(true);
						});
						updateCakeIngressHint();
						ui.addNotification(null, E('p', {}, [_t('Velocidade medida aplicada ao plano com -10% de folga anti-bufferbloat!')]), 'info');
					}
				}, [_t('🎯 Aplicar nos Limites')])
			]) : '';

			const modalStateCake = E('span', { style: 'font-size: 10.5px; padding: 3px 9px; border-radius: 999px; white-space: nowrap;' }, []);
			const modalStateHfsc = E('span', { style: 'font-size: 10.5px; padding: 3px 9px; border-radius: 999px; white-space: nowrap;' }, []);
			const modalStateArkShaper = E('span', { style: 'font-size: 10.5px; padding: 3px 9px; border-radius: 999px; white-space: nowrap;' }, []);
			const modalEngineActiveBadge = E('span', { style: 'font-size: 11.5px; font-weight: 800; padding: 4px 10px; border-radius: 999px; max-width: 100%; overflow-wrap: break-word;' }, []);

			const modalBtnCake = E('div', {
				role: 'button',
				tabindex: '0',
				style: 'min-width: 0; min-height: 40px; box-sizing: border-box; display: flex; flex-direction: column; justify-content: space-between; gap: 8px; text-align: left; padding: 14px 16px; border-radius: 12px; cursor: pointer; color: #f8fafc; transition: all .18s ease;',
				click: function() {
					selectedModalEngine = 'cake';
					updateModalEngineButtons();
				}
			}, [
				E('div', { style: 'display: flex; align-items: flex-start; justify-content: space-between; gap: 6px; flex-wrap: wrap; min-width: 0;' }, [
					E('strong', { style: 'font-size: 13.5px; font-weight: 700; color: #34d399; min-width: 0; overflow-wrap: break-word;' }, [_t('🛡️ Opção 1: CAKE (Layer Cake)')]),
					modalStateCake
				]),
				E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px; min-width: 0;' }, [
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.14); color: #6ee7b7; border: 1px solid rgba(16, 185, 129, 0.30);' }, [_t('👥 Isolamento Justo por IP')]),
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.10); color: #a7f3d0; border: 1px solid rgba(16, 185, 129, 0.22);' }, [_t('📊 4 Filas DiffServ')]),
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.10); color: #a7f3d0; border: 1px solid rgba(16, 185, 129, 0.22);' }, [_t('👨‍👩‍👧‍👦 Ideal Residências')])
				]),
				E('div', { style: 'font-size: 12px; line-height: 1.45; color: #e2e8f0; min-width: 0;' }, [
					_t('Divide a internet cirurgicamente por aparelho da casa (dual-srchost / dual-dsthost), impedindo que um streaming 4K ou download puxe toda a banda. '),
					E('strong', { style: 'color: #34d399;' }, [_t('Recomendado para casas com muitos usuários e dezenas de aparelhos em conexões de até ~700–800 Mbps.')])
				])
			]);
			const modalBtnHfsc = E('div', {
				role: 'button',
				tabindex: '0',
				style: 'min-width: 0; min-height: 40px; box-sizing: border-box; display: flex; flex-direction: column; justify-content: space-between; gap: 8px; text-align: left; padding: 14px 16px; border-radius: 12px; cursor: pointer; color: #f8fafc; transition: all .18s ease;',
				click: function() {
					selectedModalEngine = 'hfsc_fq_codel';
					updateModalEngineButtons();
				}
			}, [
				E('div', { style: 'display: flex; align-items: flex-start; justify-content: space-between; gap: 6px; flex-wrap: wrap; min-width: 0;' }, [
					E('strong', { style: 'font-size: 13.5px; font-weight: 700; color: #38bdf8; min-width: 0; overflow-wrap: break-word;' }, [_t('🚀 Opção 2: HFSC + FQ-CoDel Turbo')]),
					modalStateHfsc
				]),
				E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px; min-width: 0;' }, [
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(56, 189, 248, 0.16); color: #7dd3fc; border: 1px solid rgba(56, 189, 248, 0.32);' }, [_t('🎮 Curva Gamer < 1 ms')]),
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(56, 189, 248, 0.10); color: #bae6fd; border: 1px solid rgba(56, 189, 248, 0.22);' }, ['⚡ -40% CPU']),
					E('span', { style: 'font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 6px; background: rgba(245, 158, 11, 0.20); color: #fbbf24; border: 1px solid rgba(245, 158, 11, 0.40);' }, [_t('🔥 Essencial ≥ 800M / 1 Gbps')])
				]),
				E('div', { style: 'font-size: 12px; line-height: 1.45; color: #e2e8f0; min-width: 0;' }, [
					_t('Reserva canal em Tempo Real (< 1 ms) para Jogos, VoIP e Ping com zero descarte, e usa FQ-CoDel Turbo (quantum 1514). '),
					E('strong', { style: 'color: #fbbf24;' }, [_t('Essencial a partir de 800 Mbps, 1 Gbps ou Multi-Gigabit')]),
					_t(', onde o CAKE satura a CPU em 100% e causa gargalo de processamento no roteador.')
				])
			]);
			const modalBtnArkShaper = E('div', {
				role: 'button',
				tabindex: '0',
				style: 'min-width: 0; min-height: 40px; box-sizing: border-box; display: ' + (modalArkShaperCapable ? 'flex' : 'none') + '; flex-direction: column; justify-content: space-between; gap: 8px; text-align: left; padding: 14px 16px; border-radius: 12px; cursor: pointer; color: #f8fafc; transition: all .18s ease;',
				click: function() {
					selectedModalEngine = 'ark_shaper';
					updateModalEngineButtons();
				}
			}, [
				E('div', { style: 'display: flex; align-items: flex-start; justify-content: space-between; gap: 6px; flex-wrap: wrap; min-width: 0;' }, [
					E('strong', { style: 'font-size: 13.5px; font-weight: 700; color: #c4b5fd; line-height: 1.3; min-width: 0; overflow-wrap: break-word;' }, [_t('⚡ Opção 3: ARK Shaper v2 (eBPF + Multi-Core)')]),
					modalStateArkShaper
				]),
				E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px; min-width: 0;' }, [
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(139, 92, 246, 0.20); color: #ddd6fe; border: 1px solid rgba(167, 139, 250, 0.36);' }, [_t('🧠 EDT + VIP Full-MTU')]),
					E('span', { style: 'font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 6px; background: rgba(139, 92, 246, 0.14); color: #ddd6fe; border: 1px solid rgba(167, 139, 250, 0.28);' }, [_t('🛡️ Anti-Torrent Swarm')]),
					E('span', { style: 'font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 6px; background: rgba(167, 139, 250, 0.22); color: #ede9fe; border: 1px solid rgba(167, 139, 250, 0.44);' }, [_t('🚀 1G–10G (~35% CPU0)')])
				]),
				E('div', { style: 'font-size: 12px; line-height: 1.45; color: #e2e8f0; min-width: 0;' }, [
					_t('Motor híbrido em eBPF TCX + 4 filas PPPoE sem trava (lockless), com proteção VIP para jogos/chamadas até 1600 B e escudo automático contra enxames BitTorrent. '),
					E('strong', { style: 'color: #c4b5fd;' }, [_t('Nota A+ (+0.0 ms) de 100 Mbps a 10 Gbps com NAT acelerado (EINAT) ativo.')])
				]),
				E('button', {
					type: 'button',
					class: 'btn cbi-button',
					style: 'min-height: 40px; width: 100%; box-sizing: border-box; margin-top: 2px; padding: 8px 12px; border-radius: 9px; display: inline-flex; align-items: center; justify-content: center; gap: 6px; font-size: 12px; font-weight: 700; background: rgba(139, 92, 246, 0.24); color: #ede9fe; border: 1px solid rgba(167, 139, 250, 0.50); cursor: pointer;',
					click: function(ev) {
						ev.stopPropagation();
						ev.preventDefault();
						window.location.href = '/cgi-bin/luci/admin/ark-shaper';
					}
				}, [_t('🎛️ Painel Avançado ARK Shaper (ms & Autorate)')])
			]);
			const updateModalEngineButtons = function() {
				const isArk = selectedModalEngine === 'ark_shaper';
				const isHfsc = selectedModalEngine === 'hfsc_fq_codel';
				const isCake = selectedModalEngine === 'cake';
				modalBtnCake.style.background = isCake ? 'linear-gradient(135deg, rgba(16, 185, 129, 0.18), rgba(6, 78, 59, 0.25))' : 'rgba(15, 23, 42, 0.45)';
				modalBtnCake.style.border = isCake ? '2px solid #10b981' : '1px solid rgba(148, 163, 184, 0.18)';
				modalBtnCake.style.boxShadow = isCake ? '0 0 18px rgba(16, 185, 129, 0.18)' : 'none';
				modalBtnHfsc.style.background = isHfsc ? 'linear-gradient(135deg, rgba(56, 189, 248, 0.18), rgba(12, 74, 110, 0.28))' : 'rgba(15, 23, 42, 0.45)';
				modalBtnHfsc.style.border = isHfsc ? '2px solid #38bdf8' : '1px solid rgba(148, 163, 184, 0.18)';
				modalBtnHfsc.style.boxShadow = isHfsc ? '0 0 18px rgba(56, 189, 248, 0.18)' : 'none';
				modalBtnArkShaper.style.background = isArk ? 'linear-gradient(135deg, rgba(139, 92, 246, 0.22), rgba(49, 46, 129, 0.32))' : 'rgba(15, 23, 42, 0.45)';
				modalBtnArkShaper.style.border = isArk ? '2px solid #8b5cf6' : '1px solid rgba(148, 163, 184, 0.18)';
				modalBtnArkShaper.style.boxShadow = isArk ? '0 0 18px rgba(139, 92, 246, 0.22)' : 'none';

				modalStateCake.textContent = isCake ? _t('● SELECIONADO') : _t('○ Escolher');
				modalStateCake.style.background = isCake ? '#10b981' : 'rgba(148, 163, 184, 0.14)';
				modalStateCake.style.color = isCake ? '#052e16' : '#94a3b8';
				modalStateCake.style.fontWeight = isCake ? '800' : '600';

				modalStateHfsc.textContent = isHfsc ? _t('● SELECIONADO') : _t('○ Escolher');
				modalStateHfsc.style.background = isHfsc ? '#38bdf8' : 'rgba(148, 163, 184, 0.14)';
				modalStateHfsc.style.color = isHfsc ? '#082f49' : '#94a3b8';
				modalStateHfsc.style.fontWeight = isHfsc ? '800' : '600';

				modalStateArkShaper.textContent = isArk ? _t('● SELECIONADO') : _t('○ Escolher');
				modalStateArkShaper.style.background = isArk ? '#a78bfa' : 'rgba(148, 163, 184, 0.14)';
				modalStateArkShaper.style.color = isArk ? '#1e1b4b' : '#94a3b8';
				modalStateArkShaper.style.fontWeight = isArk ? '800' : '600';

				modalEngineActiveBadge.textContent = isArk ? _t('✅ SELECIONADO: ARK Shaper v2 (eBPF + Multi-Core)') : (isHfsc ? _t('✅ SELECIONADO: HFSC + FQ-CoDel Turbo') : _t('✅ SELECIONADO: CAKE (Layer Cake)'));
				modalEngineActiveBadge.style.background = isArk ? 'rgba(139, 92, 246, 0.20)' : (isHfsc ? 'rgba(56, 189, 248, 0.18)' : 'rgba(16, 185, 129, 0.18)');
				modalEngineActiveBadge.style.color = isArk ? '#c4b5fd' : (isHfsc ? '#38bdf8' : '#34d399');
				modalEngineActiveBadge.style.border = '1px solid ' + (isArk ? 'rgba(167, 139, 250, 0.48)' : (isHfsc ? 'rgba(56, 189, 248, 0.45)' : 'rgba(16, 185, 129, 0.45)'));
				if (cakeIngressModeBanner) {
					cakeIngressModeBanner.style.display = isCake ? 'block' : 'none';
				}
			};
			updateModalEngineButtons();

			const engineComparisonGuide = E('div', {
				style: 'margin-top: 12px; padding: 10px 14px; border-radius: 10px; background: rgba(0, 0, 0, 0.28); border-left: 3px solid #8b5cf6; font-size: 11.5px; line-height: 1.5; color: #cbd5e1; min-width: 0;'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 6px; margin-bottom: 6px; min-width: 0;' }, [
					E('strong', { style: 'color: #f8fafc; font-size: 12px;' }, [_t('💡 Guia de Engenharia: Quando escolher cada motor?')]),
					E('span', { style: 'color: #c4b5fd; font-weight: 700; font-size: 11px;' }, [modalArkShaperCapable ? _t('⚡ Fibra Gigabit+ / PPPoE Multi-Core: Use ARK Shaper v2') : _t('⚡ A partir de 800 Mbps / 1 Gbps: Use HFSC Turbo')])
				]),
				E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 240px), 1fr)); gap: 10px; min-width: 0;' }, [
					E('div', { style: 'min-width: 0;' }, [
						E('strong', { style: 'color: #34d399;' }, ['🛡️ CAKE (Layer Cake): ']),
						_t('Melhor para '), E('strong', {}, [_t('casas com muitos usuários')]), _t('. Divide a banda igualmente por aparelho (IP), impedindo que um único download de TV ou celular abafe os demais. Ideal em conexões de até ~700–800 Mbps.')
					]),
					E('div', { style: 'min-width: 0;' }, [
						E('strong', { style: 'color: #38bdf8;' }, ['🚀 HFSC + FQ-CoDel Turbo: ']),
						_t('Melhor para '), E('strong', {}, [_t('Jogos (< 1 ms), chamadas e velocidade pura')]), _t('. Economiza ~40% de CPU. '),
						E('strong', { style: 'color: #fbbf24;' }, [_t('Essencial a partir de 800 Mbps a 1 Gbps+')]),
						_t(', onde o cálculo do CAKE satura os núcleos do roteador em 100% e limita a velocidade da sua fibra.')
					]),
					modalArkShaperCapable ? E('div', { style: 'min-width: 0;' }, [
						E('strong', { style: 'color: #c4b5fd;' }, ['⚡ ARK Shaper v2 (eBPF): ']),
						_t('Melhor para '), E('strong', {}, [_t('fibra Gigabit / Multi-Gigabit, jogos competitivos e torrents intensos')]), _t('. Combina eBPF EDT no Upload + cake_mq 4 filas no Download com ~35% de CPU0, zero perda sob enxames P2P e Autorate híbrido.')
					]) : ''
				])
			]);

			const kernelProfileTitle = E('strong', { style: 'font-size: 12.5px;' }, []);
			const kernelProfileDesc = E('small', { class: 'ex-muted', style: 'display:block;font-size:11px;line-height:1.4;' }, []);
			const kernelAccelState = E('strong', { style: 'font-size: 11.5px;' }, []);
			const kernelAccelInput = E('input', {
				type: 'checkbox',
				checked: selectedKernelAccel !== 'off' ? '' : null,
				change: function(ev) {
					selectedKernelAccel = ev.currentTarget.checked ? 'auto' : 'off';
					kernelAccelTouched = true;
					syncKernelProfileBanner();
					syncAllHybridCallouts();
				}
			});
			const kernelProfileBanner = E('div', {
				class: 'ex-qos-kernel-profile-banner',
				style: 'margin-bottom: 14px; padding: 10px 14px; border-radius: 12px; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;'
			}, [
				E('div', { style: 'flex: 1 1 260px; min-width: 0;' }, [
					kernelProfileTitle,
					kernelProfileDesc
				]),
				isArkKernelCustom ? E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
					E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [_t('Acelerações Kernel ARK')]),
					kernelAccelState,
					E('label', { class: 'ex-switch' }, [kernelAccelInput, E('span', { class: 'ex-switch-slider' })])
				]) : ''
			]);
			const syncKernelProfileBanner = function() {
				if (isArkKernelCustom && selectedKernelAccel !== 'off') {
					kernelProfileBanner.style.background = 'rgba(16, 185, 129, 0.10)';
					kernelProfileBanner.style.border = '1px solid rgba(16, 185, 129, 0.35)';
					kernelProfileTitle.style.color = '#34d399';
					kernelProfileTitle.textContent = _t('⚡ ARK Turbo Kernel');
					kernelProfileDesc.textContent = _t('cake_mq + SFO pós-IFB ativos: Wi-Fi e cabo recebem SQM completo com CPU aliviada.');
					kernelAccelState.textContent = _t('Ativo (Auto)');
					kernelAccelState.style.color = '#34d399';
				} else if (isArkKernelCustom) {
					kernelProfileBanner.style.background = 'rgba(245, 158, 11, 0.10)';
					kernelProfileBanner.style.border = '1px solid rgba(245, 158, 11, 0.35)';
					kernelProfileTitle.style.color = '#fbbf24';
					kernelProfileTitle.textContent = _t('⏸️ ARK Kernel (Modo Compatibilidade Stock)');
					kernelProfileDesc.textContent = _t('Acelerações exclusivas do Kernel ARK pausadas para teste A/B no comportamento Stock.');
					kernelAccelState.textContent = _t('Pausado (Stock A/B)');
					kernelAccelState.style.color = '#fbbf24';
				} else {
					kernelProfileBanner.style.background = 'rgba(15, 23, 42, 0.45)';
					kernelProfileBanner.style.border = '1px solid rgba(148, 163, 184, 0.22)';
					kernelProfileTitle.style.color = '#cbd5e1';
					kernelProfileTitle.textContent = _t('🐧 Kernel Stock OpenWrt');
					kernelProfileDesc.textContent = _t('Perfil padrão estável (Opção A/B). Nenhuma aceleração de kernel customizado ativa.');
				}
			};
			syncKernelProfileBanner();

			const modalEngineBanner = E('div', {
				style: 'margin-bottom: 14px; padding: 14px 16px; border-radius: 12px; background: rgba(15, 23, 42, 0.55); border: 1px solid rgba(148, 163, 184, 0.18); min-width: 0; box-sizing: border-box;'
			}, [
				E('div', { style: 'margin-bottom: 12px; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; min-width: 0;' }, [
					E('strong', { style: 'font-size: 13.5px; color: #f8fafc; min-width: 0;' }, [modalArkShaperCapable ? _t('⚙️ Escolha o Motor de QoS (3 Opções Inteligentes):') : _t('⚙️ Escolha o Motor de QoS (2 Opções Inteligentes):')]),
					modalEngineActiveBadge
				]),
				E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 260px), 1fr)); gap: 12px; min-width: 0;' }, [
					modalBtnCake,
					modalBtnHfsc,
					modalBtnArkShaper
				]),
				engineComparisonGuide
			]);

			const modalCakeIngressSelect = E('select', {
				class: 'cbi-input-select',
				style: 'width: 100%; margin-top: 8px; min-height: 40px;',
				change: function() { updateCakeIngressHint(); }
			}, [
				E('option', { value: 'auto' }, [_t('Automático por Hardware (Recomendado)')]),
				E('option', { value: 'turbo' }, [_t('Alto Desempenho / Menos CPU (besteffort flows)')]),
				E('option', { value: 'full' }, [_t('Isolamento Completo (diffserv4 + por aparelho)')])
			]);
			modalCakeIngressSelect.value = initialCakeIngressMode;

			const cakeIngressHintText = E('div', { style: 'margin-top: 8px; padding: 8px 10px; border-radius: 8px; background: rgba(0, 0, 0, 0.24); border-left: 3px solid #34d399; font-size: 11.5px; line-height: 1.45; color: #e2e8f0;' }, []);

			updateCakeIngressHint = function() {
				const mode = modalCakeIngressSelect.value || 'auto';
				const maxDown = editors.reduce(function(mx, ed) {
					const v = parseFloat(ed.download && ed.download.node ? ed.download.node.value : 0) || 0;
					return v > mx ? v : mx;
				}, 0);
				cakeIngressHintText.innerHTML = '';
				if (mode === 'turbo') {
					cakeIngressHintText.style.borderLeftColor = '#38bdf8';
					cakeIngressHintText.appendChild(E('span', {}, [
						E('strong', { style: 'color: #38bdf8;' }, [_t('Modo Turbo ativo:') + ' ']),
						_t('usa besteffort flows no Download em qualquer velocidade para reduzir CPU/IRQ e liberar mais banda.'),
						' ',
						_t('Jogos e VoIP continuam com prioridade para pacotes pequenos (sparse flow boost).')
					]));
				} else if (mode === 'full') {
					cakeIngressHintText.style.borderLeftColor = '#fbbf24';
					cakeIngressHintText.appendChild(E('span', {}, [
						E('strong', { style: 'color: #fbbf24;' }, [_t('Isolamento Completo ativo:') + ' ']),
						_t('força diffserv4 + dual-dsthost no Download para dividir banda por aparelho mesmo acima do corte.'),
						maxDown > cakeCutoffMbps ? (' ⚠️ ' + _t('Velocidade acima do corte da CPU: %s > %s Mbps.').replace('%s', maxDown).replace('%s', cakeCutoffMbps)) : ''
					]));
				} else {
					cakeIngressHintText.style.borderLeftColor = '#34d399';
					const willUseTurbo = maxDown > cakeCutoffMbps;
					cakeIngressHintText.appendChild(E('span', {}, [
						E('strong', { style: 'color: #34d399;' }, [_t('Inteligente por Hardware:') + ' ']),
						_t('usa diffserv4 + por aparelho até o corte da CPU e muda para besteffort flows acima disso.'),
						' ',
						E('strong', {}, [
							(maxDown > 0 ? (maxDown + ' Mbps → ') : '') +
							(willUseTurbo ? _t('Ativo agora: Alto Desempenho (besteffort flows)') : _t('Ativo agora: Isolamento Completo (diffserv4)'))
						])
					]));
				}
			};
			updateCakeIngressHint();

			cakeIngressModeBanner = E('div', {
				style: 'display: ' + (selectedModalEngine === 'cake' ? 'block' : 'none') + '; margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; background: rgba(15, 23, 42, 0.55); border: 1px solid rgba(52, 211, 153, 0.30);'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px;' }, [
					E('strong', { style: 'color: #34d399; font-size: 13.5px;' }, ['⚡ ' + _t('Modo de Download do CAKE (Ingress Inteligente)')]),
					E('span', { style: 'font-size: 11px; font-weight: 700; color: #6ee7b7; padding: 3px 9px; border-radius: 999px; background: rgba(16, 185, 129, 0.14); border: 1px solid rgba(16, 185, 129, 0.32); white-space: nowrap;' }, [
						_t('Corte da CPU: %s Mbps').replace('%s', cakeCutoffMbps)
					])
				]),
				modalCakeIngressSelect,
				cakeIngressHintText,
				E('small', { class: 'ex-muted', style: 'display: block; margin-top: 6px; font-size: 11px; line-height: 1.35;' }, [
					_t('Afeta apenas o Download. O Upload mantém sempre diffserv4 + dual-srchost para proteger jogos e chamadas.')
				])
			]);

			const modalGamingPortsInput = E('input', {
				type: 'checkbox',
				checked: initialGamingPorts ? '' : null,
				change: function(ev) {
					const on = !!ev.currentTarget.checked;
					modalGamingPortsState.textContent = on ? _t('ATIVO (Fila < 1 ms)') : _t('Desativado');
					modalGamingPortsState.style.color = on ? '#38bdf8' : '#94a3b8';
				}
			});
			modalGamingPortsInput.checked = !!initialGamingPorts;
			const modalGamingPortsState = E('strong', {
				class: 'ex-device-switch-state',
				style: 'color: ' + (initialGamingPorts ? '#38bdf8' : '#94a3b8') + '; font-size: 12px;'
			}, [initialGamingPorts ? _t('ATIVO (Fila < 1 ms)') : _t('Desativado')]);

			const gamingPortsBanner = E('div', {
				style: 'margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(56, 189, 248, 0.12), rgba(139, 92, 246, 0.08)); border: 1px solid rgba(56, 189, 248, 0.35);'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;' }, [
					E('div', { style: 'flex: 1 1 260px; min-width: 0;' }, [
						E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
							E('strong', { style: 'color: #38bdf8; font-size: 13.5px;' }, [_t('🎮 Portas de Jogos & NAT Aberto Inteligente (80+ Jogos + BQL Físico)')]),
							E('span', {
								style: 'font-size: 10.5px; font-weight: 700; color: #c4b5fd; padding: 2px 8px; border-radius: 6px; background: rgba(139, 92, 246, 0.18); border: 1px solid rgba(139, 92, 246, 0.38);'
							}, ['Auto CS4 + Conntrack 0xa0'])
						]),
						E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
							_t('Prioriza 80+ jogos competitivos, Consoles (PS5/Xbox/Switch) e Cloud Gaming na fila < 1 ms (Upload & Download), mantém sessões NAT UDP abertas (180s) e calibra o BQL físico (limit_min 512 KB + RPS Multi-Core 7/3 + quantum 1514). Lembra sua escolha e limpa tudo ao desligar.')
						])
					]),
					E('div', { class: 'ex-device-switch-control' }, [
						modalGamingPortsState,
						E('label', { class: 'ex-switch' }, [modalGamingPortsInput, E('span', { class: 'ex-switch-slider' })])
					])
				])
			]);

			const modalPacketSteeringInput = E('input', {
				type: 'checkbox',
				checked: initialPacketSteering ? '' : null,
				change: function(ev) {
					const on = !!ev.currentTarget.checked;
					modalPacketSteeringState.textContent = on ? _t('ATIVO (RPS Multi-Core)') : _t('Desativado');
					modalPacketSteeringState.style.color = on ? '#2dd4bf' : '#94a3b8';
				}
			});
			modalPacketSteeringInput.checked = !!initialPacketSteering;
			const modalPacketSteeringState = E('strong', {
				class: 'ex-device-switch-state',
				style: 'color: ' + (initialPacketSteering ? '#2dd4bf' : '#94a3b8') + '; font-size: 12px;'
			}, [initialPacketSteering ? _t('ATIVO (RPS Multi-Core)') : _t('Desativado')]);

			const packetSteeringBanner = E('div', {
				style: 'margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; background: linear-gradient(135deg, rgba(20, 184, 166, 0.12), rgba(56, 189, 248, 0.08)); border: 1px solid rgba(45, 212, 191, 0.35);'
			}, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;' }, [
					E('div', { style: 'flex: 1 1 260px; min-width: 0;' }, [
						E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
							E('strong', { style: 'color: #2dd4bf; font-size: 13.5px;' }, [_t('⚡ Packet Steering Multi-Core (RPS Físico WAN/LAN)')]),
							E('span', {
								style: 'font-size: 10.5px; font-weight: 700; color: #99f6e4; padding: 2px 8px; border-radius: 6px; background: rgba(20, 184, 166, 0.18); border: 1px solid rgba(45, 212, 191, 0.38);'
							}, [_t('RPS Multi-Core (ARK Tune)')])
						]),
						E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px; line-height: 1.4;' }, [
							_t('Distribui a recepção física (eth0/eth1 e portas LAN) entre os múltiplos núcleos da CPU antes do desencapsulamento VLAN/PPPoE, destravando o download Gigabit e reduzindo a latência sob carga. Ativo por padrão.')
						])
					]),
					E('div', { class: 'ex-device-switch-control' }, [
						modalPacketSteeringState,
						E('label', { class: 'ex-switch' }, [modalPacketSteeringInput, E('span', { class: 'ex-switch-slider' })])
					])
				])
			]);

			const dscpMatrixBanner = E('details', {
				class: 'ex-qos-matrix-details',
				style: 'margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(148, 163, 184, 0.22); font-size: 12px; line-height: 1.45;'
			}, [
				E('summary', { style: 'cursor: pointer; display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; user-select: none;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
						E('strong', { style: 'font-size: 13.5px; color: #f8fafc;' }, ['📊 ' + _t('Matriz de Classificação por Aplicação (L7 / DSCP)')]),
						E('span', {
							style: 'font-size: 10.5px; font-weight: 700; color: #34d399; padding: 2px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.16); border: 1px solid rgba(16, 185, 129, 0.35);'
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
								E('strong', { style: 'color: #f87171; font-size: 12.5px;' }, ['🔴 ' + _t('Fila 1: Latência Zero / Voice (< 1 ms)')]),
								E('span', { style: 'font-size: 10px; font-weight: 700; color: #fca5a5; padding: 1px 6px; border-radius: 4px; background: rgba(239, 68, 68, 0.2);' }, ['CS6 / CS5 / CS4 / EF'])
							]),
							E('div', { style: 'font-size: 11.5px; color: #e2e8f0; line-height: 1.4;' }, [
								E('strong', { style: 'color: #fca5a5;' }, [_t('Destino: ')]), _t('CAKE Voice Tin • HFSC Classe 1:10 (Real-Time)'), E('br'),
								E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
									_t('🎮 80+ Jogos (CS2, Valorant, LoL, Dota, CoD, Fortnite), Consoles (PS5/Xbox/Switch), Discord RTC, VoIP (SIP/RTP), ICMP Ping, DNS (53/853), Handshakes TCP e L4S ECT(1).')
								])
							])
						]),
						E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(245, 158, 11, 0.08); border: 1px solid rgba(245, 158, 11, 0.25);' }, [
							E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
								E('strong', { style: 'color: #fbbf24; font-size: 12.5px;' }, ['🟡 ' + _t('Fila 2: Interativo / Videoconferência')]),
								E('span', { style: 'font-size: 10px; font-weight: 700; color: #fde68a; padding: 1px 6px; border-radius: 4px; background: rgba(245, 158, 11, 0.2);' }, ['AF41 / CS5'])
							]),
							E('div', { style: 'font-size: 11.5px; color: #e2e8f0; line-height: 1.4;' }, [
								E('strong', { style: 'color: #fde68a;' }, [_t('Destino: ')]), _t('CAKE Video Tin • HFSC Classe 1:20 (Turbo)'), E('br'),
								E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
									_t('👥 Zoom, Microsoft Teams, Google Meet, Webex, WhatsApp Voz & Vídeo, STUN/TURN e tráfego interativo WebRTC.')
								])
							])
						]),
						E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(16, 185, 129, 0.08); border: 1px solid rgba(16, 185, 129, 0.25);' }, [
							E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
								E('strong', { style: 'color: #34d399; font-size: 12.5px;' }, ['🟢 ' + _t('Fila 3: Navegação Geral & Streaming')]),
								E('span', { style: 'font-size: 10px; font-weight: 700; color: #a7f3d0; padding: 1px 6px; border-radius: 4px; background: rgba(16, 185, 129, 0.2);' }, [_t('CS0 (Padrão)')])
							]),
							E('div', { style: 'font-size: 11.5px; color: #e2e8f0; line-height: 1.4;' }, [
								E('strong', { style: 'color: #a7f3d0;' }, [_t('Destino: ')]), _t('CAKE Best Effort • HFSC Classe 1:20 (Geral)'), E('br'),
								E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
									_t('🌐 Navegação Web (HTTP/HTTPS/QUIC), Redes Sociais (Instagram, TikTok, X), Streaming de Vídeo (YouTube, Netflix, Prime Video, Twitch).')
								])
							])
						]),
						E('div', { style: 'padding: 10px 12px; border-radius: 10px; background: rgba(59, 130, 246, 0.08); border: 1px solid rgba(59, 130, 246, 0.25);' }, [
							E('div', { style: 'display: flex; align-items: center; justify-content: space-between; margin-bottom: 6px;' }, [
								E('strong', { style: 'color: #60a5fa; font-size: 12.5px;' }, ['🔵 ' + _t('Fila 4: Fila de Fundo (Bulk / Scavenger)')]),
								E('span', { style: 'font-size: 10px; font-weight: 700; color: #bfdbfe; padding: 1px 6px; border-radius: 4px; background: rgba(59, 130, 246, 0.2);' }, ['CS1 (Scavenger)'])
							]),
							E('div', { style: 'font-size: 11.5px; color: #e2e8f0; line-height: 1.4;' }, [
								E('strong', { style: 'color: #bfdbfe;' }, [_t('Destino: ')]), _t('CAKE Bulk Tin • HFSC Classe 1:30 (Elástico)'), E('br'),
								E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [
									_t('📥 BitTorrent, qBittorrent, Transmission, downloads pesados em segundo plano. Cede 100% da banda instantaneamente quando qualquer outra fila solicita tráfego.')
								])
							])
						])
					]),
					E('div', { style: 'padding: 8px 10px; border-radius: 8px; background: rgba(0, 0, 0, 0.25); border-left: 3px solid #38bdf8; font-size: 11.5px; color: #94a3b8;' }, [
						E('strong', { style: 'color: #38bdf8;' }, ['💡 Fast-Path Conntrack: ']),
						_t('Uma vez classificado o primeiro pacote da conexão, o kernel memoriza a prioridade no conntrack mark (0x80 | DSCP). Pacotes Gigabit subsequentes fluem direto sem reavaliar as tabelas, mantendo taxa de linha total.')
					])
				])
			]);

			let saveSqmBtn = null;
			const submitSqmForm = L.bind(function(opts) {
				opts = opts || {};
				const btn = opts.btn || saveSqmBtn;
				const origText = opts.origText || _t('Salvar e reiniciar SQM');
				const args = [
					'sqm-save-v2',
					'waveform_aplus=' + (modalWaveformInput.checked ? '1' : '0'),
					'sqm_engine=' + selectedModalEngine,
					'cake_ingress_mode=' + (modalCakeIngressSelect.value || 'auto'),
					'gaming_ports=' + (modalGamingPortsInput.checked ? '1' : '0'),
					'packet_steering=' + (modalPacketSteeringInput.checked ? '1' : '0')
				];
				const hybridVal = opts.hybridFlowOffload || (hybridOffloadTouched ? selectedHybridOffload : '');
				if (hybridVal) args.push('hybrid_flow_offload=' + hybridVal);
				if (kernelAccelTouched || opts.arkKernelAccel != null) {
					args.push('ark_kernel_accel=' + (opts.arkKernelAccel || selectedKernelAccel));
				}
				if (opts.uploadOnly) args.push('upload_only=' + opts.uploadOnly);
				let invalid = false;
				if (hybridWifiTouched || opts.hybridWifiMode != null) {
					const wMode = (opts.hybridWifiMode || selectedHybridWifiMode) === 'sqm' ? 'sqm' : 'fast';
					const wRaw = String(opts.hybridWifiDlMbps != null ? opts.hybridWifiDlMbps : (selectedHybridWifiDlMbps || '')).trim();
					const wKbps = (wRaw === '' || wRaw === '0') ? '0' : mbpsToKbps(wRaw);
					if (wKbps == null) invalid = true;
					args.push('hybrid_wifi_mode=' + wMode);
					args.push('hybrid_wifi_dl_kbps=' + (wKbps || '0'));
				}
				let zeroRateEnabled = false;
				editors.forEach(function(editor) {
					if (editor.syncEffectiveRates) editor.syncEffectiveRates();
					const profile = editor.profile;
					const dRaw = String(editor.download.node.value || '').trim();
					const uRaw = String(editor.upload.node.value || '').trim();
					const download = (dRaw === '' || dRaw === '0') ? '0' : mbpsToKbps(dRaw);
					const upload = (uRaw === '' || uRaw === '0') ? '0' : mbpsToKbps(uRaw);
					if (download == null || upload == null) invalid = true;
					if (editor.enabled.checked && Number(download) === 0 && Number(upload) === 0) zeroRateEnabled = true;

					const parts = (editor.overheadSelect.value || 'none|0').split('|');
					const rawLayer = parts[0] || 'none';
					const isPtm = (rawLayer === 'ptm');
					const linklayer = isPtm ? 'ethernet' : rawLayer;
					const overhead = parts[1] || '0';
					let eqOpts = [];
					let iqOpts = [];
					const saveMemlimit = audit.cake_memlimit || '32M';
					const defaultRtt = (editor.wanMedia === 'starlink_leo' || editor.wanMedia === 'lte_5g_fwa') ? '150ms' : '100ms';
					const isAplusOn = !!(modalWaveformInput && modalWaveformInput.checked);
					const isLocalLowRtt = !!(isAplusOn && audit.sqm_local_low_rtt && (editor.wanMedia === 'ftth_pon' || editor.wanMedia === 'ethernet_direct') && Number(download || 0) > 500000);
					let rttToken = 'rtt ' + defaultRtt;
					if (!isAplusOn) {
						const mRtt = String(editor.curIqdisc || '').match(/(?:^|\s)(rtt\s+[0-9]+ms|regional|metro|lan|datacentre|internet|oceanic|satellite|interplanetary)(?:\s|$)/);
						if (mRtt && mRtt[1]) rttToken = mRtt[1];
					} else if (isLocalLowRtt) {
						rttToken = 'rtt 30ms';
					}
					const ingressPrefix = isLocalLowRtt ? '' : 'ingress ';
					if (editor.chkDiffserv.checked) { eqOpts.push('diffserv4'); iqOpts.push((modalCakeIngressSelect.value || 'auto') === 'turbo' ? 'besteffort' : 'diffserv4'); } else { eqOpts.push('besteffort'); iqOpts.push('besteffort'); }
					if (editor.chkNat.checked) { eqOpts.push('nat'); iqOpts.push('nat'); }
					if (editor.chkHostFair.checked) { eqOpts.push('dual-srchost'); iqOpts.push('dual-dsthost'); }
					if (editor.chkAck.checked) { eqOpts.push('ack-filter'); } else { eqOpts.push('no-ack-filter'); }
					eqOpts.push(editor.chkWash.checked ? 'wash' : 'nowash');
					if (!isAplusOn && !editor.chkWash.checked) {
						iqOpts.push('nowash');
					} else {
						iqOpts.push('wash');
					}
					if (isPtm) { eqOpts.push('ptm'); iqOpts.push('ptm'); }
					eqOpts.push('memlimit ' + saveMemlimit);
					iqOpts.push((ingressPrefix + rttToken + ' memlimit ' + saveMemlimit).trim());
					const eqStr = eqOpts.join(' ');
					const iqStr = iqOpts.join(' ');

					const pDRaw = String(editor.planDlInput ? editor.planDlInput.value : '').trim();
					const pURaw = String(editor.planUlInput ? editor.planUlInput.value : '').trim();
					const planDl = (pDRaw === '' || pDRaw === '0') ? '0' : mbpsToKbps(pDRaw);
					const planUl = (pURaw === '' || pURaw === '0') ? '0' : mbpsToKbps(pURaw);
					if (planDl == null || planUl == null) invalid = true;
					// WAN-09: enviar wan= antes de plan= para garantir criacao da secao sqm antes do sync de ark_margin_mode
					args.push('wan=' + [
						profile.section,
						profile.network,
						profile.shape_dev || profile.device,
						editor.enabled.checked ? '1' : '0',
						download,
						upload,
						linklayer,
						overhead,
						eqStr,
						iqStr
					].join('|'));
					args.push('plan=' + [
						profile.section,
						planDl || '0',
						planUl || '0',
						(editor.marginCtrl && editor.marginCtrl.getMode()) || 'pct_10'
					].join('|'));
				});
				const gDRaw = String(guestDown.node.value || '').trim();
				const gURaw = String(guestUp.node.value || '').trim();
				const guestDownload = (gDRaw === '' || gDRaw === '0') ? '0' : mbpsToKbps(gDRaw);
				const guestUpload = (gURaw === '' || gURaw === '0') ? '0' : mbpsToKbps(gURaw);
				if (zeroRateEnabled) {
					ui.addNotification(null, E('p', {}, [_t('Defina a velocidade de download ou upload antes de ativar a fila SQM.')]), 'warning');
					return;
				}
				if (invalid || guestDownload == null || guestUpload == null) {
					ui.addNotification(null, E('p', {}, [_t('Informe velocidades válidas em Mbps ou 0 para ilimitado.')]), 'danger');
					return;
				}
				if (btn) {
					btn.disabled = true;
					btn.classList.add('is-busy');
					btn.innerHTML = '<span class="ex-spinner-inline"></span> ' + _t('Salvando SQM…');
				}
				args.push('guest_download=' + guestDownload, 'guest_upload=' + guestUpload);
				return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(L.bind(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar limites'));
					if (btn) {
						btn.classList.remove('is-busy');
						btn.classList.add('is-success');
						btn.textContent = _t('SQM Salvo!');
					}
					window.setTimeout(L.bind(function() {
						ui.hideModal();
						this.triggerImmediateRefresh(opts.successMsg || _t('Limites de velocidade SQM / CAKE salvos com sucesso!'), 'info');
					}, this), 600);
				}, this)).catch(function(e) {
					if (btn) {
						btn.classList.remove('is-busy');
						btn.removeAttribute('disabled');
						btn.disabled = false;
						btn.textContent = origText;
					}
					if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				});
			}, this);

			const cpuCeilingMbps = Math.round((Number(audit.cpu_cake_ceiling_kbps) || 0) / 1000);
			const hybridCurrentlyOn = !!(audit.hybrid_flow_offload && String(audit.hybrid_flow_offload) !== '0');
			const uploadOnlyRecommendedCard = audit.upload_only_recommended ? (function() {
				const hybridBtnLabel = _t('Ativar Modo Híbrido SW (ark_hybrid_ft)');
				const uploadOnlyBtnLabel = _t('SQM Apenas no Upload');
				const hybridBtn = E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-action',
					style: 'min-height: 40px; font-weight: 700; padding: 8px 14px; user-select: none; -webkit-tap-highlight-color: transparent;',
					click: function(ev) {
						editors.forEach(function(ed) {
							ed.enabled.checked = true;
							const curDl = parseFloat(ed.download.node.value || 0) || 0;
							const planDlVal = parseFloat(ed.planDlInput && ed.planDlInput.value || 0) || 0;
							if (curDl <= 0 && planDlVal > 0) {
								const rawMode = (ed.marginCtrl && ed.marginCtrl.getMode) ? ed.marginCtrl.getMode() : 'pct_10';
								const mode = (rawMode && rawMode !== 'manual' && rawMode !== 'custom' && rawMode !== 'upload_only') ? rawMode : 'pct_10';
								const cDl = arkCalcSqmMarginMbps(planDlVal, 'download', mode);
								if (cDl != null) ed.download.node.value = String(cDl);
							}
						});
						submitSqmForm({
							btn: ev.currentTarget,
							origText: hybridBtnLabel,
							hybridFlowOffload: 'auto',
							uploadOnly: '0',
							successMsg: _t('Modo Híbrido SW (ark_hybrid_ft) ativado com sucesso!')
						});
					}
				}, [hybridBtnLabel]);
				const uploadOnlyBtn = E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-neutral',
					style: 'min-height: 40px; font-weight: 700; padding: 8px 14px; user-select: none; -webkit-tap-highlight-color: transparent;',
					click: function(ev) {
						editors.forEach(function(ed) {
							if (ed.marginCtrl) ed.marginCtrl.setManual();
							ed.download.node.value = '0';
							const curUl = parseFloat(ed.upload.node.value || 0) || 0;
							const planUlVal = parseFloat(ed.planUlInput && ed.planUlInput.value || 0) || 0;
							if (curUl <= 0 && planUlVal > 0) {
								const cUl = arkCalcSqmMarginMbps(planUlVal, 'upload', 'pct_10');
								if (cUl != null) ed.upload.node.value = String(cUl);
							}
							ed.enabled.checked = true;
						});
						submitSqmForm({
							btn: ev.currentTarget,
							origText: uploadOnlyBtnLabel,
							uploadOnly: '1',
							successMsg: _t('SQM Apenas no Upload aplicado! Download liberado e upload com latência controlada.')
						});
					}
				}, [uploadOnlyBtnLabel]);
				return E('div', {
					class: 'alert-message warning',
					style: 'margin-bottom: 14px; padding: 12px 14px; border-radius: 12px; border-left: 4px solid #f59e0b; font-size: 12.5px; line-height: 1.45;'
				}, [
					E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 6px;' }, [
						E('strong', { style: 'font-size: 13px;' }, [
							cpuCeilingMbps > 0
								? _t('Plano de download acima do teto de CPU do roteador (%s Mbps)').replace('%s', cpuCeilingMbps)
								: _t('Plano de download acima do teto de CPU do roteador')
						]),
						hybridCurrentlyOn ? E('span', { class: 'ex-pill online', style: 'font-size: 10.5px;' }, [_t('Modo Híbrido SW ativo')]) : ''
					]),
					E('p', { style: 'margin: 0 0 10px 0;' }, [
						_t('Mantenha a velocidade total de download e zere a latência do upload sem saturar a CPU escolhendo uma ação rápida:')
					]),
					E('div', { style: 'display: flex; flex-wrap: wrap; gap: 8px;' }, [
						hybridBtn,
						uploadOnlyBtn
					])
				]);
			})() : '';

			saveSqmBtn = E('button', {
				class: 'btn cbi-button cbi-button-positive',
				style: 'min-height: 40px;',
				'click': function(ev) {
					submitSqmForm({ btn: ev.currentTarget, origText: _t('Salvar e reiniciar SQM') });
				}
			}, [_t('Salvar e reiniciar SQM')]);

			ui.showModal(_t('Editar SQM / CAKE'),[
				E('div',{style:'display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px;margin-bottom:12px;'},[
					E('p',{class:'ex-muted',style:'margin:0;'},[_t('Defina os limites em Mbps. Exemplo: 1,2 Gbps = 1200 Mbps. Use 0 ou deixe em branco quando não quiser limitar aquela direção (ilimitado).')]),
					E('div',{style:'display:flex;gap:8px;flex-wrap:wrap;'},[
						E('button',{class:'ex-mini-button','click':L.bind(function(){ui.hideModal();this.openFastCom();},this)},['🎬 ' + _t('Medir no Fast.com')]),
						E('a',{href:'https://www.waveform.com/tools/bufferbloat',target:'_blank',rel:'noopener noreferrer',class:'ex-mini-button',style:'text-decoration:none;background:rgba(16,185,129,.16);border-color:rgba(16,185,129,.4);color:#34d399;font-weight:700;'},[_t('🏆 Testar no Waveform ↗')]),
						E('a',{href:'https://bufferspeed.com/',target:'_blank',rel:'noopener noreferrer',class:'ex-mini-button',style:'text-decoration:none;background:rgba(56,189,248,.16);border-color:rgba(56,189,248,.4);color:#38bdf8;font-weight:700;'},[_t('⚡ Testar no BufferSpeed ↗')])
					])
				]),
				speedtestBanner,
				E('div',{class:'ex-qos-wan-list',style:'display:flex;flex-direction:column;gap:14px;'},editors.map(function(editor){return editor.section;})),
				uploadOnlyRecommendedCard,
				flowOffloadNotice,
				mipsNotice,
				kernelProfileBanner,
				modalEngineBanner,
				cakeIngressModeBanner,
				waveformAplusBanner,
				gamingPortsBanner,
				packetSteeringBanner,
				dscpMatrixBanner,
				guestSection,
				E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral',style:'min-height: 40px;','click':closeModal},[_t('Cancelar')]),' ',saveSqmBtn])
			]);
		}, this));
	},
	editWan: function(which, preferredDevice){
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-profiles-list']).then(L.bind(function(profRes){
			let profData = { profiles: [] };
			try { profData = JSON.parse(profRes.stdout || '{}'); } catch(e) {}
			let savedProfiles = profData.profiles || [];
			const isPrimary = (which === 'wan' || which === 'wan1');
			const net = values((this.currentData||{}).networkConfig);
			const cfg = net[which] || {};
			const whichNum = which.replace(/\D/g,'') || '1';
			const whichLabel = 'WAN' + whichNum;
			const makeSelect=function(value,items){const s=E('select',{class:'cbi-input-select'},items.map(function(i){const opt=E('option',{value:i[0]},[i[1]]);if(i[2])opt.disabled=true;return opt;}));s.value=value;return s;};
			const rawDev=cfg.device||cfg.ifname||((iface((this.currentData||{}).interfaces,which)||{}).device)||((iface((this.currentData||{}).interfaces,which)||{}).l3_device)||'';
			const hasSwitchVlan = Object.keys(net).some(function(k){ return net[k] && net[k]['.type'] === 'switch_vlan'; });
			let vlanDevSec = null;
			for (let k in net) {
				const sec = net[k];
				if (sec && sec['.type'] === 'device' && sec.type === '8021q' && sec.name === rawDev) {
					vlanDevSec = sec;
					break;
				}
			}
			const isSwconfigVlan = hasSwitchVlan && /^eth0\.[0-9]+$/.test(rawDev) && !vlanDevSec;
			let currentVlan = '';
			if (cfg && /^[1-9][0-9]*$/.test(String(cfg.ark_vlan || ''))) {
				currentVlan = String(cfg.ark_vlan);
			} else if (vlanDevSec && /^[1-9][0-9]*$/.test(String(vlanDevSec.vid || ''))) {
				currentVlan = String(vlanDevSec.vid);
			} else if (!isSwconfigVlan && /^[^.]+\.([1-9][0-9]*)$/.test(rawDev)) {
				currentVlan = rawDev.split('.')[1];
			}
			let basePhysDev = '';
			if (preferredDevice) {
				basePhysDev = preferredDevice;
			} else if (cfg && cfg.saved_vlan_base_dev) {
				basePhysDev = cfg.saved_vlan_base_dev;
			} else if (vlanDevSec && vlanDevSec.ifname) {
				basePhysDev = vlanDevSec.ifname;
			} else if (cfg && cfg.ark_phys_port) {
				basePhysDev = (!isSwconfigVlan && /^([^.]+)\.[0-9]+$/.test(cfg.ark_phys_port)) ? cfg.ark_phys_port.split('.')[0] : cfg.ark_phys_port;
			} else if (!isSwconfigVlan && /^([^.]+)\.[0-9]+$/.test(rawDev)) {
				basePhysDev = rawDev.split('.')[0];
			} else {
				basePhysDev = rawDev;
			}
			let currentConfiguredPhys = '';
			if (cfg && cfg.ark_phys_port) {
				currentConfiguredPhys = (!isSwconfigVlan && /^([^.]+)\.[0-9]+$/.test(cfg.ark_phys_port)) ? cfg.ark_phys_port.split('.')[0] : cfg.ark_phys_port;
			} else if (cfg && cfg.saved_vlan_base_dev) {
				currentConfiguredPhys = cfg.saved_vlan_base_dev;
			} else if (!isSwconfigVlan && /^([^.]+)\.[0-9]+$/.test(rawDev)) {
				currentConfiguredPhys = rawDev.split('.')[0];
			} else {
				currentConfiguredPhys = rawDev;
			}
			const nativeWanPort = getNativeWanPort(this.currentData);
			if (isSwconfigVlan && (!basePhysDev || basePhysDev === 'eth0.2')) basePhysDev = nativeWanPort;
			if (isSwconfigVlan && (!currentConfiguredPhys || currentConfiguredPhys === 'eth0.2')) currentConfiguredPhys = nativeWanPort;
			const targetDev = basePhysDev;
			const isAllLanNow = isPrimary && isWan1DisabledAllLan(this.currentData);
			const chosenPortLabel = portLabel(targetDev || (!isPrimary ? 'lan1' : nativeWanPort), this.currentData);
			const topo = getPortTopology(this.currentData);
			const hwPorts = (this.currentData && this.currentData.hardwareInfo && this.currentData.hardwareInfo.ports) || {};
			const orderMap = {};
			(topo.ordered_ports || []).forEach(function(p, idx) { orderMap[p] = idx + 1; });
			let wanPorts = [];
			if (isPrimary) {
				const allPhysSet = {};
				const allPhysList = [];
				const addPhysCandidate = function(p) {
					const cleanP = String(p || '').replace(/@.+/, '').replace(/\.[0-9]+$/, '');
					if (!cleanP || cleanP === 'br-lan' || cleanP === 'eth0.2' || allPhysSet[cleanP]) return;
					allPhysSet[cleanP] = 1;
					allPhysList.push(cleanP);
				};
				(topo.ordered_ports || Object.keys(hwPorts) || []).forEach(addPhysCandidate);
				((this.currentData && this.currentData.lanPorts) || []).forEach(addPhysCandidate);
				addPhysCandidate(nativeWanPort);
				addPhysCandidate(currentConfiguredPhys);
				addPhysCandidate(targetDev);
				allPhysList.sort(function(a, b) { return naturalPortCompare(a, b, orderMap); });
				wanPorts = allPhysList.map(L.bind(function(p) {
					const pm = getPortMeta(this.currentData, p);
					const inUseByOther = (pm.wan_iface && pm.wan_iface !== 'wan') ? pm.wan_iface : (function() {
						for (let ok in net) {
							if (ok !== 'wan' && /^wan[0-9]+$/i.test(ok) && ok !== 'wan6') {
								const ocfg = net[ok] || {};
								if (ocfg.proto && ocfg.proto !== 'none') {
									const od = String(ocfg.ark_phys_port || ocfg.device || ocfg.ifname || '').replace(/\.[0-9]+$/, '');
									if (od === p) return ok;
								}
							}
						}
						return '';
					})();
					const speedText = (pm.carrier && pm.speed_mbps > 0) ? _t('Ativa %s').replace('%s', formatPortSpeedMbps(pm.speed_mbps)) : _t('Sem cabo');
					const statusTag = (p === currentConfiguredPhys && !isAllLanNow)
						? _t('Atual')
						: (inUseByOther ? _t('Em uso: %s').replace('%s', inUseByOther.toUpperCase()) : _t('Em LAN'));
					const optTxt = portLabel(p, this.currentData) + ' (' + p + ') — ' + _t('Máx %s').replace('%s', pm.max_speed) + ' • ' + speedText + ' [' + statusTag + ']';
					return [p, optTxt, !!inUseByOther];
				}, this));
			} else {
				wanPorts = [[targetDev || 'lan1', chosenPortLabel, false]];
			}
			const roleOptions = !isPrimary
				? [['wan',_t('Usar como internet / %s').replace('%s', whichLabel)],['lan',_t('Voltar porta para LAN')]]
				: [['wan',_t('Usar como internet principal (WAN1)')],['all_lan',_t('Desativar WAN1 (Todas as portas em LAN)')]];
			const initialRole = isPrimary
				? ((isAllLanNow && !preferredDevice) ? 'all_lan' : 'wan')
				: ((!isPrimary && cfg.proto === 'none' && !preferredDevice) ? 'lan' : 'wan');
			const role=makeSelect(initialRole, roleOptions);
			const device=makeSelect(targetDev||(!isPrimary?'lan1':nativeWanPort),wanPorts);
			device.disabled = isPrimary ? (role.value !== 'wan') : true;
			const curProtoRaw = String(cfg.proto || 'dhcp').toLowerCase();
			const baseProtoOptions = [
				['dhcp', _t('DHCP automático')],
				['pppoe', 'PPPoE'],
				['static', _t('IP fixo / estático')],
				['dslite', _t('DS-Lite (IPv4 sobre IPv6)')]
			];
			const isBaseProto = baseProtoOptions.some(function(item) { return item[0] === curProtoRaw; });
			if (curProtoRaw && curProtoRaw !== 'none' && !isBaseProto && ARK_SUPPORTED_WAN_PROTO_RE.test(curProtoRaw)) {
				baseProtoOptions.push([curProtoRaw, arkWanProtoLabel(curProtoRaw)]);
			}
			const initialProtoVal = (curProtoRaw && curProtoRaw !== 'none' && baseProtoOptions.some(function(item) { return item[0] === curProtoRaw; })) ? curProtoRaw : 'dhcp';
			const proto = makeSelect(initialProtoVal, baseProtoOptions);
			const dashCfg = values((this.currentData || {}).equipeDashboardConfig || (this.currentData || {}).dashboardConfig);
			const dashMain = dashCfg.main || {};
			const initWanMedia = arkNormalizeWanMedia(
				cfg.ark_wan_media ||
				(isPrimary && String(dashMain.starlink_mode || '') === '1' ? 'starlink_leo' : '') ||
				(isPrimary ? dashMain.wan_profile : '')
			);
			const wanMedia = makeSelect(initWanMedia, arkWanMediaSelectItems());
			const wanMediaSummary = E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.35;' }, ['']);
			const arkFormatDhcpClientIdForInput = function(rawVal) {
				const s = String(rawVal || '').trim();
				if (!s || s.length < 4 || (s.length % 2) !== 0 || !/^[0-9a-fA-F]+$/.test(s)) return s;
				let ascii = '';
				for (let i = 0; i < s.length; i += 2) {
					const b = parseInt(s.slice(i, i + 2), 16);
					if (b < 0x20 || b > 0x7e) return s;
					ascii += String.fromCharCode(b);
				}
				if (ascii.length >= 12 && (ascii.length % 2) === 0 && /^[0-9a-fA-F]+$/.test(ascii)) return s;
				return ascii;
			};
			const dhcpClientId = E('input', {
				class: 'cbi-input-text',
				maxlength: '128',
				value: arkFormatDhcpClientIdForInput(cfg.clientid || ''),
				placeholder: _t('Ex: usuario@skydsl|senha ou hex (opcional)')
			});
			const dslitePeeraddr = E('input', { class: 'cbi-input-text', value: cfg.peeraddr || '', placeholder: _t('Ex: aftr.operadora.com ou 2001:db8::1') });
			const dsliteTunlink = E('input', { class: 'cbi-input-text', value: cfg.tunlink || (isPrimary ? 'wan6' : (which + '_6')), placeholder: isPrimary ? 'wan6' : (which + '_6') });
			const username=E('input',{class:'cbi-input-text',value:cfg.username||'',placeholder:_t('usuário PPPoE')});
			const password=E('input',{type:'password',class:'cbi-input-text',value:cfg.password||'',placeholder:_t('senha PPPoE')});
			const passToggleBtn=E('button',{
				type:'button',
				class:'ex-mini-button',
				click:function(){
					const isPass = password.type === 'password';
					password.type = isPass ? 'text' : 'password';
					passToggleBtn.textContent = isPass ? _t('👁️ Ocultar') : _t('👁️ Ver senha');
				}
			},[_t('👁️ Ver senha')]);
			const passWrap=E('div',{class:'ex-wan-pass-wrap'},[password,passToggleBtn]);
			const ipaddr=E('input',{class:'cbi-input-text',value:cfg.ipaddr||'',placeholder:'192.0.2.10'});
			const netmask=E('input',{class:'cbi-input-text',value:cfg.netmask||'255.255.255.0',placeholder:'255.255.255.0'});
			const gateway=E('input',{class:'cbi-input-text',value:cfg.gateway||'',placeholder:'192.0.2.1'});
			// WAN-21: preservar peerdns=1 deixando DNS vazios com placeholder quando cfg.dns estiver ausente
			const hasCustomDns = !!(cfg.dns && (Array.isArray(cfg.dns) ? cfg.dns.filter(Boolean).length : String(cfg.dns).trim())) && String(cfg.peerdns) !== '1';
			const dnsList = hasCustomDns ? (Array.isArray(cfg.dns) ? cfg.dns : String(cfg.dns).trim().split(/\s+/)) : [];
			const dns1=E('input',{class:'cbi-input-text',value:dnsList[0]||'',placeholder:_t('Automático (ISP) — ex: 1.1.1.1')}), dns2=E('input',{class:'cbi-input-text',value:dnsList[1]||'',placeholder:_t('Automático (ISP) — ex: 8.8.8.8')}), dns3=E('input',{class:'cbi-input-text',value:dnsList[2]||'',placeholder:_t('opcional')});
			let clonedMac=cfg.macaddr||'';
			if(!clonedMac && rawDev) {
				for(let k in net) {
					const sec = net[k];
					if(sec && (sec['.type'] === 'device' || sec.name) && sec.name === rawDev && sec.macaddr) {
						clonedMac = sec.macaddr;
						break;
					}
				}
			}
			if(!clonedMac && targetDev) {
				for(let k in net) {
					const sec = net[k];
					if(sec && (sec['.type'] === 'device' || sec.name) && sec.name === targetDev && sec.macaddr) {
						clonedMac = sec.macaddr;
						break;
					}
				}
			}
			const macaddr=E('input',{class:'cbi-input-text',value:clonedMac,placeholder:_t('vazio = MAC físico do roteador')});
			const macClear=E('button',{class:'ex-feature-link',type:'button','click':function(){macaddr.value='';}},[_t('Usar MAC físico')]);
			const modemIp=E('input',{class:'cbi-input-text',value:cfg.modem_ip||'',placeholder:_t('ex: 192.168.100.1 (opcional)')});
			const modemIpHint=E('small',{class:'ex-muted'},['']);
			const sqmMap=values((this.currentData||{}).sqm);
			const wanSqmSec=(which==='wan'?'wan1':which);
			const wanSqmCfg=sqmMap[wanSqmSec]||{};
			const initWanPlanDl=Number(cfg.ark_plan_dl_kbps||0)>0?kbpsToMbpsInput(cfg.ark_plan_dl_kbps):'';
			const initWanPlanUl=Number(cfg.ark_plan_ul_kbps||0)>0?kbpsToMbpsInput(cfg.ark_plan_ul_kbps):'';
			const parsedWanMargin=arkParseSqmMargin(wanSqmCfg.ark_margin_mode,true);
			const wanPlanDl=E('input',{type:'number',class:'cbi-input-text',min:0,max:100000,step:'0.1',placeholder:_t('Ex: 800'),value:initWanPlanDl});
			const wanPlanUl=E('input',{type:'number',class:'cbi-input-text',min:0,max:100000,step:'0.1',placeholder:_t('Ex: 800'),value:initWanPlanUl});
			const wanMarginCtrl=this._buildMarginControlBar(parsedWanMargin,null);
			const wanMarginWrap=E('div',{style:'grid-column:1 / -1;'},[wanMarginCtrl.el]);
			const defaultMetric=String(cfg.metric||(parseInt(whichNum,10)*10));
			const metricInput=E('input',{class:'cbi-input-text',type:'number',min:'1',max:'255',value:defaultMetric,placeholder:_t('Ex: 10, 20, 30')});
			const ipv6Enabled=(cfg.ipv6==='1'||cfg.ipv6===1||cfg.ipv6===true||(isPrimary&&cfg.ipv6===undefined));
			const ipv6Input=E('input',{type:'checkbox',class:'cbi-input-checkbox',checked:ipv6Enabled ? '' : null});
			ipv6Input.checked = !!ipv6Enabled;
			const ipv6Switch=E('label',{class:'ex-switch'},[ipv6Input,E('span',{class:'ex-switch-slider'})]);

			const which6Cfg = net[which === 'wan' ? 'wan6' : (which + '_6')] || net[which + '6'] || {};
			let otherDelegatingWan = null;
			for (let ifaceKey in net) {
				if (ifaceKey !== which && /^wan[0-9]*$/.test(ifaceKey) && ifaceKey !== 'wan6') {
					const otherCfg = net[ifaceKey] || {};
					const other6Key = (ifaceKey === 'wan' ? 'wan6' : (ifaceKey + '_6'));
					const other6Cfg = net[other6Key] || net[ifaceKey + '6'] || {};
					const otherProto = otherCfg.proto;
					if (otherProto && otherProto !== 'none') {
						const isOtherPrimary = (ifaceKey === 'wan' || ifaceKey === 'wan1');
						const otherDelegated = (otherCfg.delegate === '1' || otherCfg.delegate === 1 || other6Cfg.delegate === '1' || other6Cfg.delegate === 1 ||
							(isOtherPrimary && otherCfg.delegate !== '0' && other6Cfg.delegate !== '0' && otherCfg.ipv6 !== '0' && cfg.delegate !== '1' && which6Cfg.delegate !== '1'));
						if (otherDelegated) {
							const otherNum = ifaceKey.replace(/\D/g, '') || '1';
							otherDelegatingWan = 'WAN' + otherNum;
							break;
						}
					}
				}
			}

			const isCurrentlyDelegating = (cfg.delegate === '1' || cfg.delegate === 1 || cfg.delegate === true ||
				which6Cfg.delegate === '1' || which6Cfg.delegate === 1 || which6Cfg.delegate === true ||
				(isPrimary && cfg.delegate !== '0' && which6Cfg.delegate !== '0' && ipv6Enabled && !otherDelegatingWan));

			const delegateInput = E('input', { type: 'checkbox', class: 'cbi-input-checkbox', checked: (isCurrentlyDelegating && !otherDelegatingWan) ? '' : null });
			delegateInput.checked = !!(isCurrentlyDelegating && !otherDelegatingWan);
			const delegateSwitch = E('label', { class: 'ex-switch' }, [delegateInput, E('span', { class: 'ex-switch-slider' })]);
			const delegateHint = E('small', { class: 'ex-muted' }, ['']);

			const updateDelegateState = function() {
				if (!ipv6Input.checked) {
					delegateInput.checked = false;
					delegateInput.disabled = true;
					delegateHint.textContent = _t("Requer 'Conectividade IPv6' ativa nesta WAN.");
					delegateHint.style.color = 'var(--text-muted, #94a3b8)';
				} else if (otherDelegatingWan) {
					delegateInput.checked = false;
					delegateInput.disabled = true;
					const template = _t("A distribuição já está ativa na %s. Desative na %s primeiro para ativar aqui.");
					delegateHint.textContent = template.replace(/%s/g, otherDelegatingWan);
					delegateHint.style.color = '#f59e0b';
				} else {
					delegateInput.disabled = false;
					delegateHint.textContent = _t("Distribui o bloco IPv6 público desta operadora para os dispositivos locais (DHCPv6-PD). Apenas uma WAN pode distribuir por vez para evitar conflitos.");
					delegateHint.style.color = '';
				}
			};
			ipv6Input.addEventListener('change', updateDelegateState);
			updateDelegateState();

			const activeVlanDev = (cfg && cfg.ark_vlan_device) || (currentVlan ? ((rawDev && rawDev.indexOf('.') !== -1) ? rawDev : ((targetDev || (!isPrimary ? 'lan1' : 'eth1')) + '.' + currentVlan)) : '');
			const vlanRemoveNotice = E('small', {
				style: 'display: none; margin-top: 6px; color: #f59e0b; line-height: 1.35;'
			}, [currentVlan ? _t('Ao salvar, a VLAN %s (%s) será removida.').replace('%s', currentVlan).replace('%s', activeVlanDev) : '']);

			const vlanCustomInput = E('input', {
				type: 'number',
				class: 'cbi-input-text',
				min: '1',
				max: '4094',
				placeholder: _t('Ex: 10, 35, 100'),
				value: currentVlan,
				style: 'margin-top: 6px; width: 100%;'
			});

			const vlanCustomWrap = E('div', {
				style: 'display: none; margin-top: 6px;'
			}, [
				E('label', { style: 'font-size: 11px; color: #94a3b8; display: block; margin-bottom: 2px;' }, [_t('Digite o número da VLAN (1 a 4094):')]),
				vlanCustomInput
			]);

			const vlanPreset = E('select', {
				class: 'cbi-input-select',
				'aria-label': _t('Tag de VLAN da Operadora / Fibra')
			}, [
				E('option', { value: '' }, [_t('Desativado')]),
				E('option', { value: 'custom' }, [_t('Personalizado')])
			]);

			const syncVlanControls = function() {
				const isCustom = (vlanPreset.value === 'custom');
				vlanCustomWrap.style.display = isCustom ? 'block' : 'none';
				vlanRemoveNotice.style.display = (!isCustom && currentVlan) ? 'block' : 'none';
			};

			vlanPreset.addEventListener('change', function() {
				syncVlanControls();
				if (vlanPreset.value === 'custom') {
					vlanCustomInput.focus();
				}
			});

			if (currentVlan) {
				vlanPreset.value = 'custom';
				vlanCustomInput.value = currentVlan;
			} else {
				vlanPreset.value = '';
			}
			syncVlanControls();

			const pppoeProfileSelect = E('select', { class: 'cbi-input-select', style: 'flex:1;' }, [
				E('option', { value: '' }, [_t('-- Escolher perfil PPPoE salvo --')])
			]);
			const profileStatus = E('span', { class: 'ex-pill online', style: 'display:none;font-size:0.75rem;' }, ['']);
			const deleteProfileBtn = E('button', {
				type: 'button',
				class: 'ex-mini-button',
				disabled: true,
				title: _t('Excluir perfil salvo'),
				click: function() {
					const selId = pppoeProfileSelect.value;
					const found = savedProfiles.find(function(p){ return p.id === selId; });
					if (!found) return;
					deleteProfileBtn.disabled = true;
					deleteProfileBtn.textContent = _t('Excluindo…');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-profile-delete', found.id]).then(function(r){
						if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao excluir perfil PPPoE'));
						let data = {}; try { data = JSON.parse(r.stdout || '{}'); } catch(e) {}
						if (Array.isArray(data.profiles)) {
							savedProfiles = data.profiles;
						} else {
							savedProfiles = savedProfiles.filter(function(p){ return p.id !== found.id; });
						}
						renderProfileOptions();
						profileStatus.style.display = 'none';
						ui.addNotification(null, E('p', {}, [_t('Perfil PPPoE excluído.')]));
					}).catch(function(e){
						ui.addNotification(null, E('p', {}, [(e && e.message) ? e.message : String(e)]), 'danger');
					}).finally(function(){
						deleteProfileBtn.textContent = _t('🗑️ Excluir');
						deleteProfileBtn.disabled = !pppoeProfileSelect.value;
					});
				}
			}, [_t('🗑️ Excluir')]);

			const renderProfileOptions = function(selectIdToPick) {
				pppoeProfileSelect.replaceChildren(
					E('option', { value: '' }, [_t('-- Escolher perfil PPPoE salvo (%s) --').replace('%s', savedProfiles.length)])
				);
				savedProfiles.forEach(function(p){
					const parts = [p.username || _t('sem usuário')];
					if (p.vlan) {
						parts.push('VLAN ' + p.vlan);
					} else if (p.vlan_saved) {
						parts.push(_t('sem VLAN'));
					}
					const dlKbps = Number(p.plan_dl || 0);
					const ulKbps = Number(p.plan_ul || 0);
					if (dlKbps > 0 || ulKbps > 0) {
						parts.push('↓' + (dlKbps > 0 ? kbpsToMbpsInput(dlKbps) : '—') + '/↑' + (ulKbps > 0 ? kbpsToMbpsInput(ulKbps) : '—') + ' Mbps');
					}
					if (p.macaddr) parts.push('MAC ' + p.macaddr);
					if (p.modem_ip) parts.push('ONU ' + p.modem_ip);
					const optLabel = p.name + ' (' + parts.join(' • ') + ')';
					pppoeProfileSelect.appendChild(E('option', { value: p.id }, [optLabel]));
				});
				if (selectIdToPick) {
					pppoeProfileSelect.value = selectIdToPick;
					deleteProfileBtn.disabled = false;
				} else {
					pppoeProfileSelect.value = '';
					deleteProfileBtn.disabled = true;
				}
			};
			renderProfileOptions();

			pppoeProfileSelect.addEventListener('change', function(){
				const selId = pppoeProfileSelect.value;
				const found = savedProfiles.find(function(p){ return p.id === selId; });
				if (found) {
					username.value = found.username || '';
					password.value = found.password || '';
					macaddr.value = found.macaddr || '';
					modemIp.value = found.modem_ip || '';
					if (found.vlan_saved || found.vlan) {
						if (found.vlan) {
							vlanPreset.value = 'custom';
							vlanCustomInput.value = String(found.vlan);
						} else {
							vlanPreset.value = '';
							vlanCustomInput.value = '';
						}
						syncVlanControls();
					}
					const profDl = Number(found.plan_dl || 0);
					const profUl = Number(found.plan_ul || 0);
					if (profDl > 0) wanPlanDl.value = kbpsToMbpsInput(profDl);
					if (profUl > 0) wanPlanUl.value = kbpsToMbpsInput(profUl);
					deleteProfileBtn.disabled = false;
					profileStatus.textContent = _t('✓ %s aplicado').replace('%s', found.name);
					profileStatus.style.display = 'inline-block';
				} else {
					deleteProfileBtn.disabled = true;
					profileStatus.style.display = 'none';
				}
			});

			const savePromptInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				placeholder: _t('Ex: Fibra Vivo, Fibra Claro, Provedor X'),
				maxlength: 32,
				style: 'flex: 1 1 200px; min-width: 0; min-height: 40px; padding: 0 10px;'
			});

			const saveConfirmBtn = E('button', {
				type: 'button',
				class: 'btn cbi-button cbi-button-positive',
				style: 'min-height: 40px; padding: 0 16px; font-weight: 600; user-select: none; -webkit-tap-highlight-color: transparent;',
				click: function() { doSaveProfile(); }
			}, [_t('Confirmar')]);

			const saveCancelBtn = E('button', {
				type: 'button',
				class: 'btn cbi-button cbi-button-neutral',
				style: 'min-height: 40px; padding: 0 12px; user-select: none; -webkit-tap-highlight-color: transparent;',
				click: function() {
					savePromptBox.style.display = 'none';
					saveProfileBtn.disabled = false;
				}
			}, [_t('Cancelar')]);

			const savePromptSummary = E('div', {
				style: 'font-size: 0.78rem; color: #cbd5e1; margin-bottom: 8px; padding: 5px 8px; background: rgba(15,23,42,0.65); border: 1px solid rgba(148,163,184,0.2); border-radius: 6px;'
			}, ['']);

			const updateSavePromptSummary = function() {
				const snapVlan = (vlanPreset.value === 'custom' && vlanCustomInput.value.trim())
					? ('VLAN ' + vlanCustomInput.value.trim())
					: _t('Sem VLAN');
				const snapDl = String(wanPlanDl.value || '').trim();
				const snapUl = String(wanPlanUl.value || '').trim();
				const snapSpeed = (Number(snapDl) > 0 || Number(snapUl) > 0)
					? ('↓' + (Number(snapDl) > 0 ? snapDl : '—') + ' / ↑' + (Number(snapUl) > 0 ? snapUl : '—') + ' Mbps')
					: _t('Velocidade não definida');
				savePromptSummary.textContent = snapVlan + ' • ' + snapSpeed;
			};

			vlanPreset.addEventListener('change', updateSavePromptSummary);
			vlanCustomInput.addEventListener('input', updateSavePromptSummary);
			wanPlanDl.addEventListener('input', updateSavePromptSummary);
			wanPlanUl.addEventListener('input', updateSavePromptSummary);

			const savePromptBox = E('div', {
				class: 'ex-save-profile-prompt',
				style: 'display: none; margin-top: 8px; padding: 10px 12px; background: rgba(30,41,59,0.9); border: 1px solid rgba(59,130,246,0.4); border-radius: 8px;'
			}, [
				E('strong', { style: 'font-size: 0.85rem; color: #60a5fa; display: block; margin-bottom: 4px;' }, [
					_t('💾 Salvar Perfil PPPoE Atual')
				]),
				E('small', { class: 'ex-muted', style: 'display: block; margin-bottom: 8px; line-height: 1.3;' }, [
					_t('Dê um nome para salvar o perfil atual (usuário, senha, VLAN, velocidades, MAC e IP da ONU):')
				]),
				savePromptSummary,
				E('div', { style: 'display: flex; gap: 8px; align-items: center; flex-wrap: wrap;' }, [
					savePromptInput,
					saveConfirmBtn,
					saveCancelBtn
				])
			]);

			savePromptInput.addEventListener('keydown', function(ev) {
				if (ev.key === 'Enter') {
					ev.preventDefault();
					doSaveProfile();
				} else if (ev.key === 'Escape') {
					ev.preventDefault();
					savePromptBox.style.display = 'none';
					saveProfileBtn.disabled = false;
				}
			});

			const doSaveProfile = function() {
				const profName = savePromptInput.value.trim();
				if (!profName) {
					ui.addNotification(null, E('p', {}, [_t('Informe um nome para o perfil.')]), 'warning');
					savePromptInput.focus();
					return;
				}
				const u = username.value.trim();
				const p = password.value;
				const m = macaddr.value.trim();
				const mip = modemIp.value.trim();
				let profVlan = '';
				if (vlanPreset.value === 'custom') {
					const rawVlan = vlanCustomInput.value.trim();
					const vNum = /^[1-9][0-9]*$/.test(rawVlan) ? parseInt(rawVlan, 10) : 0;
					if (!vNum || vNum < 1 || vNum > 4094) {
						ui.addNotification(null, E('p', {}, [_t('VLAN ID inválido. Deve ser um número entre 1 e 4094.')]), 'warning');
						return;
					}
					profVlan = String(vNum);
				}
				const pDlRaw = String(wanPlanDl.value || '').trim();
				const pUlRaw = String(wanPlanUl.value || '').trim();
				const pDlKbps = (pDlRaw === '' || pDlRaw === '0') ? '0' : mbpsToKbps(pDlRaw);
				const pUlKbps = (pUlRaw === '' || pUlRaw === '0') ? '0' : mbpsToKbps(pUlRaw);
				if (pDlKbps == null || pUlKbps == null) {
					ui.addNotification(null, E('p', {}, [_t('Velocidade contratada inválida. Informe valores positivos em Mbps ou 0.')]), 'warning');
					return;
				}

				saveConfirmBtn.disabled = true;
				saveConfirmBtn.textContent = _t('Salvando…');
				fs.exec('/usr/sbin/equipe-dashboard-control', [
					'pppoe-profile-save',
					'name=' + profName,
					'username=' + u,
					'password=' + p,
					'macaddr=' + m,
					'modem_ip=' + mip,
					'vlan=' + profVlan,
					'plan_dl=' + pDlKbps,
					'plan_ul=' + pUlKbps
				]).then(function(r){
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar perfil'));
					let data = {}; try { data = JSON.parse(r.stdout || '{}'); } catch(e) {}
					savedProfiles = data.profiles || [];
					const newly = savedProfiles.find(function(item){ return item.name === profName; });
					renderProfileOptions(newly ? newly.id : '');
					profileStatus.textContent = _t('✓ %s salvo').replace('%s', profName);
					profileStatus.style.display = 'inline-block';
					savePromptBox.style.display = 'none';
					ui.addNotification(null, E('p', {}, [_t('Perfil PPPoE salvo com sucesso!') + ' ("' + profName + '")']));
				}).catch(function(e){
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				}).finally(function(){
					saveConfirmBtn.disabled = false;
					saveConfirmBtn.textContent = _t('Confirmar');
					saveProfileBtn.disabled = false;
				});
			};

			const saveProfileBtn = E('button', {
				type: 'button',
				class: 'ex-mini-button',
				click: function(){
					const u = username.value.trim();
					if (!u) {
						ui.addNotification(null, E('p', {}, [_t('Preencha ao menos o Usuário PPPoE antes de salvar o perfil.')]), 'warning');
						return;
					}
					const curSelProf = savedProfiles.find(function(item){ return item.id === pppoeProfileSelect.value; });
					savePromptInput.value = (curSelProf && curSelProf.name) ? curSelProf.name : (u.split('@')[0] || _t('Novo Perfil'));
					updateSavePromptSummary();
					savePromptBox.style.display = 'block';
					savePromptInput.focus();
					savePromptInput.select();
				}
			}, [_t('💾 Salvar perfil')]);

			const viewPppoeLogsBtn = E('button', {
				class: 'btn cbi-button',
				type: 'button',
				style: 'font-size:0.8rem; padding:3px 8px; background:rgba(59,130,246,0.15); color:#60a5fa; border:1px solid rgba(59,130,246,0.35); font-weight:600; border-radius:4px;',
				title: _t('Ver histórico e diagnóstico da conexão PPPoE'),
				click: L.bind(function() {
					this.showPppoeLogsModal(which, whichLabel);
				}, this)
			}, [_t('📜 Logs PPPoE')]);

			const pppoeProfileBar = E('div', { class: 'ex-pppoe-profile-bar', style: 'grid-column: 1 / -1; margin-bottom: 8px; padding: 10px; background: rgba(59,130,246,0.06); border: 1px solid rgba(59,130,246,0.2); border-radius: 8px;' }, [
				E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-bottom:6px;' }, [
					E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
						E('strong', { style: 'font-size:0.85rem;' }, [_t('🏷️ Perfis PPPoE Salvos')]),
						profileStatus
					]),
					E('div', { style: 'display:flex; gap:6px;' }, [
						viewPppoeLogsBtn,
						saveProfileBtn,
						deleteProfileBtn
					])
				]),
				E('div', { style: 'display:flex; gap:8px; align-items:center;' }, [
					pppoeProfileSelect
				]),
				E('small', { class: 'ex-muted', style: 'margin-top:4px; display:block;' }, [_t('Salva e preenche Usuário, Senha, VLAN, Velocidades (Down/Up), MAC Clonado e IP da ONU em 1 clique para qualquer WAN.')]),
				savePromptBox
			]);

			const field=function(label,node,hint,extraClass){return E('label',{class:'ex-wan-edit-field'+(extraClass?(' '+extraClass):'')},[E('span',{},[label]),node,(hint instanceof Node)?hint:(hint?E('small',{class:'ex-muted'},[hint]):'')]);};
			const vlanField = field(_t('VLAN de Internet (Operadora)'), E('div', {}, [vlanPreset, vlanCustomWrap, vlanRemoveNotice]), _t('Necessário em conexões de fibra com modem em Bridge quando a operadora exige tag VLAN.'));
			const dhcpBlock=E('div',{class:'ex-wan-proto-block'},[
				field(_t('DHCP Option 61 (Client ID)'),dhcpClientId,_t('Opcional (Sky UK / FTTH): aceita texto ASCII ou hexadecimal.'),'ex-wan-field-wide')
			]);
			const pppoeBlock=E('div',{class:'ex-wan-proto-block'},[
				pppoeProfileBar,
				field(_t('Usuário PPPoE'),username),
				field(_t('Senha PPPoE'),passWrap,_t('Deixe vazio para manter/definir vazia conforme operadora'),'ex-wan-field-wide')
			]);
			const staticBlock=E('div',{class:'ex-wan-proto-block'},[field('IPv4',ipaddr),field(_t('Máscara'),netmask),field('Gateway',gateway)]);
			const dsliteBlock=E('div',{class:'ex-wan-proto-block'},[
				field(_t('Servidor AFTR (peeraddr)'),dslitePeeraddr,_t('Endereço IPv6 ou hostname AFTR informado pela operadora (opcional se automático via DHCPv6).')),
				field(_t('Interface IPv6 (tunlink)'),dsliteTunlink,_t('Interface IPv6 portadora do túnel (padrão: wan6).'))
			]);
			const isNewWan = !!(preferredDevice && (!cfg.proto || cfg.proto === 'none'));
			const isExistingWan = !isNewWan && !!(cfg.proto && cfg.proto !== 'none');
			const optButton = isExistingWan ? E('div', { class: 'ex-wan-opt-wrap', style: 'grid-column: 1 / -1; margin-top: 6px; padding-top: 10px; border-top: 1px solid rgba(127,127,127,.15);' }, [
				E('button', {
					class: 'ex-mini-button',
					type: 'button',
					style: 'width:100%;justify-content:center;font-weight:700;padding:8px;',
					click: L.bind(function() {
						closeModal();
						this.showWanOptimizationsModal(which);
					}, this)
				}, [_t('⚡ Otimizar Velocidade e Desempenho desta WAN →')])
			]) : null;
			const swapInfoBox = E('div', { style: 'grid-column: 1 / -1; display: none;' }, []);
			const updateWanMediaSummary = function() {
				const hasVlan = (vlanPreset.value === 'custom' && !!vlanCustomInput.value.trim());
				const curProtoVal = String(proto.value || 'dhcp').toLowerCase();
				let effTunnel = 'none';
				if (curProtoVal === 'dslite') effTunnel = 'dslite';
				else if (curProtoVal === 'map') effTunnel = (String(cfg.type || '').toLowerCase() === 'map-t') ? 'mapt' : 'mape';
				else if (ARK_TUNNEL_WAN_PROTO_RE.test(curProtoVal)) effTunnel = curProtoVal;
				else effTunnel = arkDetectWanTunnel(which, net);
				wanMediaSummary.textContent = arkWanAutoSummaryText(wanMedia.value, curProtoVal, hasVlan, effTunnel);
				wanMediaSummary.style.color = (effTunnel !== 'none') ? '#fbbf24' : '';
				const isDocsisOrStarlink = (wanMedia.value === 'docsis' || wanMedia.value === 'starlink_leo');
				modemIp.placeholder = isDocsisOrStarlink ? _t('ex: 192.168.100.1 (opcional)') : _t('ex: 192.168.1.1 ou 192.168.100.1 (opcional)');
				modemIpHint.textContent = isDocsisOrStarlink
					? _t('Opcional: permite acessar o modem DOCSIS/Starlink em Bridge (ex: 192.168.100.1).')
					: _t('Opcional: permite abrir o painel web do modem/ONU em Bridge sem trocar cabos.');
			};
			const sync=L.bind(function(){
				const lanMode = (!isPrimary && role.value === 'lan') || (isPrimary && role.value === 'all_lan');
				if (isPrimary) {
					device.disabled = (role.value !== 'wan');
				}
				proto.disabled=lanMode;
				wanMedia.disabled=lanMode;
				dhcpClientId.disabled=lanMode;
				dslitePeeraddr.disabled=lanMode;
				dsliteTunlink.disabled=lanMode;
				macaddr.disabled=lanMode;
				macClear.disabled=lanMode;
				modemIp.disabled=lanMode;
				vlanPreset.disabled=lanMode;
				vlanCustomInput.disabled=lanMode;
				metricInput.disabled=lanMode;
				wanPlanDl.disabled=lanMode;
				wanPlanUl.disabled=lanMode;
				wanMarginCtrl.setDisabled(lanMode);
				ipv6Input.disabled=lanMode;
				if (!lanMode && proto.value === 'dslite' && !ipv6Input.checked) {
					ipv6Input.checked = true;
				}
				if (lanMode) delegateInput.disabled = true; else updateDelegateState();
				dhcpBlock.style.display=(!lanMode&&proto.value==='dhcp')?'contents':'none';
				pppoeBlock.style.display=(!lanMode&&proto.value==='pppoe')?'contents':'none';
				staticBlock.style.display=(!lanMode&&proto.value==='static')?'contents':'none';
				dsliteBlock.style.display=(!lanMode&&proto.value==='dslite')?'contents':'none';
				updateWanMediaSummary();
				const optWrap = document.querySelector('.ex-wan-opt-wrap');
				if (optWrap) optWrap.style.display = lanMode ? 'none' : 'block';

				if (isPrimary && role.value === 'all_lan') {
					swapInfoBox.style.display = 'block';
					swapInfoBox.replaceChildren(E('div', {
						class: 'alert-message notice',
						style: 'border-left: 4px solid #38bdf8; background: rgba(56,189,248,0.10); padding: 12px 14px; border-radius: 10px;'
					}, [
						E('strong', { style: 'display:block; color:#38bdf8; margin-bottom:4px;' }, [_t('🌐 Modo Todas as Portas em LAN (Sem WAN cabeada)')]),
						E('p', { style: 'margin:0 0 8px 0; font-size:0.88rem; line-height:1.45;' }, [
							_t('Mantém o Modo Roteador (servidor DHCP local ativo) com todas as portas Ethernet em LAN — ideal se a internet entrar via USB/4G, Wi-Fi (WWAN) ou VPN. Suas credenciais WAN ficam salvas para reativar depois.')
						]),
						E('button', {
							type: 'button',
							class: 'ex-mini-button',
							click: L.bind(function() {
								closeModal();
								this.showNetworkModeModal();
							}, this)
						}, [_t('🔀 Se vai ligar em outro roteador (sem DHCP), abrir Modo HUB / Switch L2 →')])
					]));
				} else if (isPrimary && role.value === 'wan' && device.value && device.value !== currentConfiguredPhys && !isAllLanNow) {
					const newM = getPortMeta(this.currentData, device.value);
					const oldM = getPortMeta(this.currentData, currentConfiguredPhys);
					swapInfoBox.style.display = 'block';
					swapInfoBox.replaceChildren(E('div', {
						class: 'alert-message notice',
						style: 'border-left: 4px solid #38bdf8; background: rgba(56,189,248,0.10); padding: 12px 14px; border-radius: 10px;'
					}, [
						E('strong', { style: 'display:block; color:#38bdf8; margin-bottom:4px;' }, [_t('🔄 Troca Atômica de Porta (Swap WAN1 ↔ LAN)')]),
						E('p', { style: 'margin:0; font-size:0.88rem; line-height:1.45;' }, [
							E('strong', {}, [portLabel(device.value, this.currentData) + ' (' + newM.max_speed + ')']),
							_t(' assumirá a WAN1 mantendo 100% do PPPoE/DHCP, VLAN e SQM. A porta atual '),
							E('strong', {}, [portLabel(currentConfiguredPhys, this.currentData) + ' (' + oldM.max_speed + ')']),
							_t(' voltará automaticamente para a LAN.')
						])
					]));
				} else {
					swapInfoBox.style.display = 'none';
				}
			}, this);
			role.addEventListener('change',sync);device.addEventListener('change',sync);proto.addEventListener('change',sync);wanMedia.addEventListener('change',updateWanMediaSummary);vlanPreset.addEventListener('change',updateWanMediaSummary);vlanCustomInput.addEventListener('input',updateWanMediaSummary);sync();
			const modalTitle = isNewWan ? _t('Configurar %s como %s').replace('%s', chosenPortLabel).replace('%s', whichLabel) : _t('Editar %s (%s)').replace('%s', whichLabel).replace('%s', chosenPortLabel);
			const gridChildren = [
				field(_t('Função'),role),
				field(_t('Porta física'),device, isPrimary ? _t('Qualquer porta livre pode assumir a WAN1; a porta anterior vira LAN.') : _t('Porta vinculada ao card selecionado')),
				swapInfoBox,
				field(_t('Protocolo'),proto),
				field(_t('Tipo de Internet (Acesso)'),wanMedia,wanMediaSummary),
				dhcpBlock,
				dsliteBlock,
				pppoeBlock,
				staticBlock,
				vlanField,
				field(_t('Prioridade / Métrica (Peso)'),metricInput,_t('Menor número = maior prioridade (ex: WAN1=10, WAN2=20). Não pode haver WANs com o mesmo peso.')),
				field(_t('Conectividade IPv6'),ipv6Switch,_t('Habilita requisição de endereço e rota IPv6 nesta conexão WAN.')),
				field(_t('Distribuir IPv6 na LAN'),delegateSwitch,delegateHint),
				field('DNS 1',dns1),
				field('DNS 2',dns2),
				field('DNS 3',dns3,_t('Opcional')),
				field(_t('IP de Acesso ao Modem / ONU'),modemIp,modemIpHint),
				field(_t('Clonar MAC da WAN'),E('div',{class:'ex-wan-mac-control'},[macaddr,macClear]),clonedMac?_t('MAC clonado atual. Apague para voltar ao físico.'):_t('Sem clone: usa o MAC físico da porta.'),'ex-wan-field-wide'),
				field(_t('Velocidade Contratada — Download (Mbps)'),wanPlanDl,_t('Sincroniza automaticamente com o SQM desta WAN.')),
				field(_t('Velocidade Contratada — Upload (Mbps)'),wanPlanUl,_t('Sincroniza automaticamente com o SQM desta WAN.')),
				wanMarginWrap,
				optButton
			].filter(Boolean);
			const warningNotice = isNewWan ? E('div', { class: 'alert-message warning', style: 'border-left: 4px solid #f59e0b; margin-bottom: 12px;' }, [
				E('strong', {}, [_t('⚠️ Atenção: A porta %s deixará de ser LAN e virará %s. ').replace('%s', chosenPortLabel).replace('%s', whichLabel)]),
				_t('Fique atento à escolha para não perder o acesso ao roteador (conecte-se via Wi-Fi ou por outra porta LAN).')
			]) : E('p', { class: 'alert-message warning' }, [_t('Alterar internet/porta pode derrubar o painel por alguns segundos. O ARK cria um backup antes de aplicar.')]);

			ui.showModal(modalTitle,[
				warningNotice,
				E('div',{class:'ex-wan-edit-grid'},gridChildren),
				E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
					const selectedPortLabel = portLabel(device.value || targetDev, this.currentData);
					const isPrimaryAllLanSubmit = isPrimary && role.value === 'all_lan';
					const isPrimarySwap = isPrimary && role.value === 'wan' && ((device.value && device.value !== currentConfiguredPhys && !isAllLanNow) || (isAllLanNow && role.value === 'wan'));
					const isConvertingToWan = (!isPrimary && role.value === 'wan' && (isNewWan || preferredDevice)) || isPrimarySwap;
					const doApply = function(ev) {
						const btn = ev && ev.currentTarget;
						if (btn) {
							btn.disabled = true;
							btn.textContent = _t('Salvando internet…');
						}
						if (isPrimaryAllLanSubmit) {
							return fs.exec('/usr/sbin/equipe-dashboard-control', ['wan-save', 'iface=wan', 'mode=all_lan'])
								.then(checkControlResult)
								.then(function() {
									ui.hideModal();
									reloadSoon(_t('Todas as portas configuradas como LAN em Modo Roteador. Recarregando…'), 1500, false, true);
								}).catch(function(e) {
									if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar alteração'); }
									if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. Recarregando painel…'), 4200)) return;
									ui.addNotification(null, E('p', {}, [e.message]), 'danger');
								});
						}
						const chosenMetric = parseInt(metricInput.value, 10);
						if (!chosenMetric || chosenMetric < 1 || chosenMetric > 255) {
							if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar alteração'); }
							ui.addNotification(null, E('p', {}, [_t('A métrica / prioridade da WAN deve ser um número entre 1 e 255.')]), 'warning');
							return;
						}
						for (let otherIface in net) {
							if (otherIface !== which && /^wan[0-9]*$/.test(otherIface) && otherIface !== 'wan6') {
								const otherCfg = net[otherIface];
								if (otherCfg && otherCfg.proto && otherCfg.proto !== 'none') {
									const otherMetric = parseInt(otherCfg.metric, 10);
									if (otherMetric === chosenMetric) {
										if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar alteração'); }
										ui.addNotification(null, E('p', {}, [_t('Conflito de prioridade: A conexão %s já utiliza a métrica %s. Cada conexão precisa ter um peso exclusivo para evitar instabilidade de rotas.').replace('%s', otherIface.toUpperCase()).replace('%s', chosenMetric)]), 'danger');
										return;
									}
									const typedMac = macaddr.value.trim().toUpperCase();
									if (typedMac) {
										const otherMac = String(otherCfg.macaddr || '').trim().toUpperCase();
										if (otherMac && otherMac === typedMac) {
											if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar alteração'); }
											ui.addNotification(null, E('p', {}, [_t('Conflito de MAC: O endereço %s já está clonado na conexão %s. Cada conexão WAN deve possuir um MAC exclusivo.').replace('%s', typedMac).replace('%s', otherIface.toUpperCase())]), 'danger');
											return;
										}
									}
								}
							}
						}
						const chosenIpv6 = ipv6Input.checked ? '1' : '0';
						const chosenDelegate = (ipv6Input.checked && delegateInput.checked) ? '1' : '0';
						let chosenVlan = '';
						if (vlanPreset.value === 'custom') {
							const rawVlan = vlanCustomInput.value.trim();
							const vNum = /^[1-9][0-9]*$/.test(rawVlan) ? parseInt(rawVlan, 10) : 0;
							if (!vNum || vNum < 1 || vNum > 4094) {
								if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar alteração'); }
								ui.addNotification(null, E('p', {}, [_t('VLAN ID inválido. Deve ser um número entre 1 e 4094.')]), 'warning');
								return;
							}
							chosenVlan = String(vNum);
						}
						const pDlRaw=String(wanPlanDl.value||'').trim(), pUlRaw=String(wanPlanUl.value||'').trim();
						const pDlKbps=(pDlRaw===''||pDlRaw==='0')?'0':mbpsToKbps(pDlRaw);
						const pUlKbps=(pUlRaw===''||pUlRaw==='0')?'0':mbpsToKbps(pUlRaw);
						if(pDlKbps==null||pUlKbps==null){
							if(btn){btn.removeAttribute('disabled');btn.disabled=false;btn.textContent=_t('Confirmar alteração');}
							ui.addNotification(null,E('p',{},[_t('Velocidade contratada inválida. Informe valores positivos em Mbps ou 0.')]),'warning');
							return;
						}
						const dns = [dns1.value.trim(), dns2.value.trim(), dns3.value.trim()].filter(Boolean).join(' ');
						const chosenPeeraddr = (proto.value === 'dslite') ? dslitePeeraddr.value.trim() : '';
						const chosenTunlink = (proto.value === 'dslite') ? (dsliteTunlink.value.trim() || (isPrimary ? 'wan6' : (which + '_6'))) : '';
						const args = ['wan-save', 'iface=' + which, 'mode=' + role.value, 'device=' + device.value, 'proto=' + proto.value, 'ark_wan_media=' + wanMedia.value, 'peeraddr=' + chosenPeeraddr, 'tunlink=' + chosenTunlink, 'metric=' + chosenMetric, 'ipv6=' + chosenIpv6, 'delegate=' + chosenDelegate, 'username=' + username.value, 'password=' + password.value, 'ipaddr=' + ipaddr.value, 'netmask=' + netmask.value, 'gateway=' + gateway.value, 'dns=' + dns, 'macaddr=' + macaddr.value.trim(), 'modem_ip=' + modemIp.value.trim(), 'vlan=' + chosenVlan, 'plan_dl=' + pDlKbps, 'plan_ul=' + pUlKbps, 'margin_mode=' + wanMarginCtrl.getMode()];
						if (proto.value === 'dhcp') args.push('clientid=' + dhcpClientId.value.trim());
						return fs.exec('/usr/sbin/equipe-dashboard-control', args)
							.then(checkControlResult)
							.then(function(r) {
								ui.hideModal();
								reloadSoon(_t('Configuração de internet salva. Recarregando após estabilizar a rede…'), 1500, false, true);
							}).catch(function(e) {
							if (btn) {
								btn.removeAttribute('disabled');
								btn.disabled = false;
								btn.textContent = _t('Confirmar alteração');
							}
							if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
							ui.addNotification(null, E('p', {}, [e.message]), 'danger');
						});
					};

					if (isConvertingToWan) {
						const swapFromTxt = (!isAllLanNow && isPrimary && currentConfiguredPhys && device.value !== currentConfiguredPhys)
							? _t(' e a porta atual %s passará a operar como rede local (LAN)').replace('%s', portLabel(currentConfiguredPhys, this.currentData))
							: '';
						ui.showModal(_t('⚠️ Confirmar Alteração da Porta %s').replace('%s', selectedPortLabel), [
							E('div', { class: 'alert-message warning', style: 'border-left: 4px solid #f59e0b; background: rgba(245, 158, 11, 0.14); padding: 14px 16px; border-radius: 10px; margin-bottom: 16px;' }, [
								E('h4', { style: 'margin: 0 0 8px 0; color: #f59e0b; font-size: 1.05rem; font-weight: 700;' }, [
									isPrimarySwap ? _t('🔄 Troca de Porta da WAN1 — Verifique onde está conectado!') : _t('⚠️ A porta deixará de ser LAN e virará WAN!')
								]),
								E('p', { style: 'margin: 0 0 10px 0; line-height: 1.5; font-size: 0.95rem;' }, [
									_t('A porta '), E('strong', {}, [selectedPortLabel]), _t(' deixará de fornecer rede local (LAN) e passará a funcionar como entrada de internet ('), E('strong', {}, [whichLabel]), ')', swapFromTxt, '.'
								]),
								E('p', { style: 'margin: 0; line-height: 1.5; font-size: 0.95rem; color: #fef08a;' }, [
									'🛑 ', E('strong', {}, [_t('Fique atento para não perder o acesso ao roteador:')]),
									' ' + _t('Certifique-se de que o computador ou aparelho que você está usando para gerenciar o roteador '),
									E('strong', { style: 'text-decoration: underline;' }, [_t('NÃO está conectado nesta porta %s').replace('%s', selectedPortLabel)]),
									_t('. Para não perder o acesso ao painel, conecte-se através do '),
									E('strong', {}, ['Wi-Fi']),
									_t(' ou de '),
									E('strong', {}, [_t('outra porta LAN')]),
									'.'
								])
							]),
							E('div', { class: 'ex-qos-edit-grid', style: 'margin-bottom: 14px;' }, [
								E('section', {}, [
									E('h3', {}, [_t('Porta de internet (%s)').replace('%s', whichLabel)]),
									E('p', {}, [E('strong', { style: 'color: #38bdf8;' }, [selectedPortLabel + ' (' + device.value + ')'])])
								]),
								E('section', {}, [
									E('h3', {}, [_t('Nova função')]),
									E('p', {}, [E('strong', { style: 'color: #34d399;' }, [whichLabel + ' (' + arkWanProtoLabel(proto.value) + ')'])])
								]),
								E('section', {}, [
									E('h3', {}, [_t('Acesso local (LAN)')]),
									E('p', {}, [(!isAllLanNow && isPrimary && currentConfiguredPhys && device.value !== currentConfiguredPhys)
										? _t('Ativo no Wi-Fi, demais LANs e na porta liberada %s').replace('%s', portLabel(currentConfiguredPhys, this.currentData))
										: _t('Permanece ativo no Wi-Fi e nas demais portas LAN')])
								])
							]),
							E('p', { class: 'ex-muted' }, [
								_t('O ARK Router cria um backup automático antes de aplicar. Deseja prosseguir com a conversão desta porta em WAN?')
							]),
							E('div', { class: 'right' }, [
								E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': L.bind(function() {
									this.editWan(which, preferredDevice);
								}, this) }, [_t('Voltar e revisar')]),
								' ',
								E('button', { class: 'btn cbi-button cbi-button-positive', style: 'background: #2563eb !important; font-weight: 700;', 'click': doApply }, [_t('Entendi, converter para WAN')])
							])
						]);
						return;
					}

					return doApply();
				},this)},[_t('Confirmar alteração')])])
			]);
		}, this));
	},
	showPppoeLogsModal: function(iface, label) {
		const wanLabel = label || (iface === 'wan' ? 'WAN1' : String(iface || '').toUpperCase());
		const logContainer = E('div', {
			class: 'ex-pppoe-log-box',
			style: 'background:#090d16; color:#94a3b8; padding:12px; border-radius:8px; font-family:Consolas,Monaco,"Courier New",monospace; font-size:0.78rem; line-height:1.5; max-height:380px; overflow-y:auto; white-space:pre-wrap; word-break:break-all; border:1px solid rgba(255,255,255,0.08); margin:10px 0;'
		}, [E('span', { class: 'ex-muted' }, [_t('Carregando logs do PPPoE…')])]);

		const statusBadge = E('span', {
			class: 'ex-pill standby',
			style: 'font-size:0.75rem; margin-left:8px; vertical-align:middle;'
		}, [_t('Consultando…')]);

		const linesSelect = E('select', { class: 'cbi-input-select', style: 'font-size:0.8rem; padding:2px 6px;' }, [
			E('option', { value: '50' }, [_t('Últimas 50 linhas')]),
			E('option', { value: '120', selected: 'selected' }, [_t('Últimas 120 linhas')]),
			E('option', { value: '250' }, [_t('Últimas 250 linhas')]),
			E('option', { value: '500' }, [_t('Últimas 500 linhas')])
		]);

		const refreshBtn = E('button', {
			class: 'btn cbi-button cbi-button-action',
			type: 'button',
			style: 'font-size:0.8rem; padding:3px 10px;'
		}, [_t('🔄 Atualizar')]);

		const copyBtn = E('button', {
			class: 'btn cbi-button cbi-button-neutral',
			type: 'button',
			style: 'font-size:0.8rem; padding:3px 10px;'
		}, [_t('📋 Copiar')]);

		let rawLogText = '';

		const fetchLogs = L.bind(function() {
			refreshBtn.disabled = true;
			refreshBtn.textContent = _t('Carregando…');
			statusBadge.textContent = _t('Buscando…');
			statusBadge.className = 'ex-pill standby';

			const lines = linesSelect.value || '120';
			// WAN-17: filtrar pppoe-log por interface e detectar logs vazios mesmo com prefixo [Diagnostico ARK:]
			const logArgs = iface ? ['pppoe-log', iface, lines] : ['pppoe-log', lines];
			return fs.exec('/usr/sbin/equipe-dashboard-control', logArgs).then(function(res) {
				refreshBtn.disabled = false;
				refreshBtn.textContent = _t('🔄 Atualizar');
				rawLogText = (res.stdout || '').trim();

				if (!rawLogText || rawLogText.indexOf('(Nenhum evento') !== -1 || /\((No PPPoE event|Ning[uú]n evento)/i.test(rawLogText)) {
					logContainer.innerHTML = '';
					const isCleanActive = !!(rawLogText && (rawLogText.indexOf('SESSION_UP') !== -1 || rawLogText.indexOf('ativa e estável') !== -1 || /active and stable|activa y estable/i.test(rawLogText)));
					if (isCleanActive) {
						statusBadge.textContent = _t('● Conectado & Estável (0 erros)');
						statusBadge.className = 'ex-pill online';
						logContainer.appendChild(E('div', { style: 'color:#34d399; font-weight:600; margin-bottom:6px;' }, [
							_t('✓ Sessão PPPoE Ativa e 100% Estável')
						]));
						logContainer.appendChild(E('div', { class: 'ex-muted' }, [
							_t('Nenhuma queda, timeout ou erro de autenticação registrado no log.'),
							E('br'),
							_t('A conexão está funcionando normalmente sem interrupções.')
						]));
					} else {
						statusBadge.textContent = _t('Sem eventos recentes');
						statusBadge.className = 'ex-pill standby';
						logContainer.appendChild(E('span', { class: 'ex-muted' }, [rawLogText ? _t(rawLogText) : _t('(Nenhum evento PPPoE encontrado no buffer de log)')]));
					}
					return;
				}

				const recentLines = rawLogText.split('\n').slice(-5).join(' ');
				if (/local\s+IP address|CHAP authentication succeeded|SESSION_UP/i.test(recentLines)) {
					statusBadge.textContent = _t('● Autenticado & Conectado');
					statusBadge.className = 'ex-pill online';
				} else if (/Modem hangup|Connection terminated|Timeout waiting|failed|AUTH_FAILED|PADO_TIMEOUT/i.test(recentLines)) {
					statusBadge.textContent = _t('▲ Desconectado / Reconectando');
					statusBadge.className = 'ex-pill offline';
				} else if (/Diagnostico ARK:\s*UNKNOWN/i.test(rawLogText)) {
					statusBadge.textContent = _t('Sem eventos recentes');
					statusBadge.className = 'ex-pill standby';
				} else {
					statusBadge.textContent = _t('● Ativo');
					statusBadge.className = 'ex-pill online';
				}

				logContainer.innerHTML = '';
				const linesArr = rawLogText.split('\n');
				linesArr.forEach(function(line) {
					const lineDiv = E('div', { style: 'padding:1px 0;' });
					if (/succeeded|authorized|local\s+IP address/i.test(line)) {
						lineDiv.style.color = '#34d399';
						lineDiv.style.fontWeight = '600';
					} else if (/failed|terminated|hangup|Permission denied|timed? ?out/i.test(line)) {
						lineDiv.style.color = '#f87171';
						lineDiv.style.fontWeight = '600';
					} else if (/Connected to|Connect:|session is/i.test(line)) {
						lineDiv.style.color = '#60a5fa';
					} else if (/remote IP|primary\s+DNS|secondary\s+DNS/i.test(line)) {
						lineDiv.style.color = '#38bdf8';
					} else {
						lineDiv.style.color = '#94a3b8';
					}
					lineDiv.textContent = line;
					logContainer.appendChild(lineDiv);
				});

				window.setTimeout(function() {
					logContainer.scrollTop = logContainer.scrollHeight;
				}, 50);
			}).catch(function(err) {
				refreshBtn.disabled = false;
				refreshBtn.textContent = _t('🔄 Atualizar');
				statusBadge.textContent = _t('Erro');
				statusBadge.className = 'ex-pill offline';
				logContainer.innerHTML = '';
				logContainer.appendChild(E('span', { style: 'color:#f87171;' }, [_t('Erro ao consultar logs: %s').replace('%s', _t(err.message || err))]));
			});
		}, this);

		refreshBtn.addEventListener('click', fetchLogs);
		linesSelect.addEventListener('change', fetchLogs);

		copyBtn.addEventListener('click', function() {
			if (!rawLogText) return;
			if (navigator.clipboard && navigator.clipboard.writeText) {
				navigator.clipboard.writeText(rawLogText).then(function() {
					ui.addNotification(null, E('p', {}, [_t('Logs PPPoE copiados para a área de transferência!')]));
				});
			} else {
				const ta = E('textarea', { style: 'position:absolute; left:-9999px;' }, [rawLogText]);
				document.body.appendChild(ta);
				ta.select();
				document.execCommand('copy');
				document.body.removeChild(ta);
				ui.addNotification(null, E('p', {}, [_t('Logs PPPoE copiados!')]));
			}
		});

		const modalContent = [
			E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-bottom:8px; flex-wrap:wrap; gap:8px;' }, [
				E('div', { style: 'display:flex; align-items:center;' }, [
					E('strong', { style: 'font-size:0.9rem;' }, [_t('Histórico de Conexão & Sessão')]),
					statusBadge
				]),
				E('div', { style: 'display:flex; align-items:center; gap:6px;' }, [
					linesSelect,
					refreshBtn,
					copyBtn
				])
			]),
			logContainer,
			E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-top:8px; flex-wrap:wrap; gap:8px;' }, [
				E('small', { class: 'ex-muted' }, [
					_t('💡 Linhas em '),
					E('span', { style: 'color:#34d399; font-weight:bold;' }, [_t('verde')]),
					_t(' indicam sucesso e IPs obtidos. Linhas em '),
					E('span', { style: 'color:#f87171; font-weight:bold;' }, [_t('vermelho')]),
					_t(' indicam desconexão ou falha de autenticação.')
				]),
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					type: 'button',
					click: function() { ui.hideModal(); }
				}, [_t('Fechar')])
			])
		];

		ui.showModal(_t('📜 Logs e Diagnóstico PPPoE — %s').replace('%s', wanLabel), modalContent);
		fetchLogs();
	},
	showLatencyTargetModal: function() {
		const currentInfo = getPingTargetInfo(this.currentData);
		let selectedTarget = currentInfo.target || 'cloudflare';
		let customIpVal = currentInfo.customIp || '';

		const activeWans = getActiveWanList(this.currentData || {});

		const modalBody = [];

		modalBody.push(E('p', { class: 'ex-muted', style: 'margin-bottom:12px; font-size:0.86rem; line-height:1.45;' }, [
			_t('Selecione o servidor de destino para a medição contínua de latência (ping) das conexões WAN no painel. Servidores Anycast globais como '),
			E('strong', { style: 'color:#60a5fa;' }, ['Cloudflare (1.1.1.1)']),
			_t(' garantem a menor latência conectando-se ao ponto de presença mais próximo da sua região.')
		]));

		const cardsContainer = E('div', { class: 'ex-ping-target-grid' });
		const customInputContainer = E('div', {
			id: 'ex-ping-custom-container',
			style: (selectedTarget === 'custom' ? 'display:block;' : 'display:none;') + 'margin-bottom:14px; padding:12px; border-radius:10px; background:rgba(127,127,127,0.08); border:1px solid rgba(127,127,127,0.15);'
		}, [
			E('label', { style: 'display:block; font-weight:700; font-size:0.85rem; margin-bottom:6px; color:#e2e8f0;' }, [_t('Endereço IP ou Domínio Personalizado:')]),
			E('input', {
				id: 'ex-ping-custom-input',
				type: 'text',
				class: 'cbi-input-text',
				style: 'width:100%; min-height:40px; font-size:0.92rem; padding:8px 12px; border-radius:8px;',
				placeholder: _t('ex: 1.0.0.1, 8.8.4.4 ou ping.seuservidor.com'),
				value: customIpVal
			}),
			E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px;' }, [
				_t('Dica: Útil para testar a rota direta até o servidor do seu jogo favorito (Riot/Steam), VPN corporativa ou filial.')
			])
		]);

		const liveResultBox = E('div', {
			id: 'ex-ping-live-box',
			class: 'ex-ping-live-result',
			style: 'display:none;'
		}, [
			E('span', { id: 'ex-ping-live-text', style: 'font-size:0.85rem; font-weight:600; color:#e2e8f0;' }, [_t('Testando latência…')]),
			E('span', { id: 'ex-ping-live-badge', style: 'font-family:monospace; font-size:0.85rem; color:#60a5fa;' }, ['…'])
		]);

		const updateCardsSelection = function(targetKey) {
			selectedTarget = targetKey;
			const cards = cardsContainer.querySelectorAll('.ex-ping-target-card');
			cards.forEach(function(card) {
				const isIt = card.getAttribute('data-target') === targetKey;
				card.classList.toggle('is-active', isIt);
			});
			if (customInputContainer) {
				customInputContainer.style.display = (targetKey === 'custom' ? 'block' : 'none');
				if (targetKey === 'custom') {
					const inp = customInputContainer.querySelector('#ex-ping-custom-input');
					if (inp) inp.focus();
				}
			}
			if (liveResultBox) liveResultBox.style.display = 'none';
		};

		PING_TARGET_PRESETS.forEach(function(preset) {
			const isActive = (preset.id === selectedTarget);
			const latencyBadge = E('span', {
				id: 'ex-ping-card-val-' + preset.id,
				class: 'ex-ping-card-metric',
				style: 'display:none; font-family:monospace; font-size:0.75rem; font-weight:750; padding:2px 7px; border-radius:6px; transition:all 0.2s ease;'
			}, ['-- ms']);

			const card = E('div', {
				class: 'ex-ping-target-card' + (isActive ? ' is-active' : ''),
				'data-target': preset.id,
				click: function() { updateCardsSelection(preset.id); }
			}, [
				E('div', { class: 'ex-ping-target-card-header' }, [
					E('div', { class: 'ex-ping-target-card-title' }, [
						preset.shortLabel.split(' ')[0] + ' ',
						_t(preset.title)
					]),
					E('div', { style: 'display:flex; align-items:center; gap:6px; flex-shrink:0;' }, [
						latencyBadge,
						preset.badge ? E('span', {
							class: 'ex-ping-target-card-badge',
							style: preset.badge === 'IPv6' ? 'background:rgba(168,85,247,0.2); color:#c084fc; border-color:rgba(168,85,247,0.35);' : ''
						}, [ _t(preset.badge) ]) : ''
					])
				]),
				E('div', { class: 'ex-ping-target-card-ip' }, [ _t('Alvo: %s').replace('%s', _t(preset.ip)) ]),
				E('div', { class: 'ex-ping-target-card-desc' }, [ _t(preset.desc) ])
			]);
			cardsContainer.appendChild(card);
		});

		modalBody.push(cardsContainer);
		modalBody.push(customInputContainer);
		modalBody.push(liveResultBox);

		const testBtn = E('button', {
			class: 'btn cbi-button',
			style: 'min-height:40px; padding:0 14px; background:rgba(59,130,246,0.15); color:#60a5fa; border:1px solid rgba(59,130,246,0.3); font-weight:700; user-select:none; -webkit-tap-highlight-color:transparent;',
			click: L.bind(function() {
				const customInp = document.getElementById('ex-ping-custom-input');
				const customVal = (customInp && customInp.value) ? customInp.value.trim() : '';

				testBtn.disabled = true;
				testBtn.textContent = _t('⏳ Comparando todos os alvos…');
				if (liveResultBox) {
					liveResultBox.style.display = 'flex';
					const lt = document.getElementById('ex-ping-live-text');
					const lb = document.getElementById('ex-ping-live-badge');
					if (lt) lt.textContent = _t('Disparando ping simultâneo para todos os alvos…');
					if (lb) lb.textContent = _t('Aguarde');
				}

				PING_TARGET_PRESETS.forEach(function(p) {
					const b = document.getElementById('ex-ping-card-val-' + p.id);
					if (b) {
						if (p.id === 'custom' && !customVal) {
							b.style.display = 'none';
						} else {
							b.style.display = 'inline-flex';
							b.textContent = '…';
							b.style.background = 'rgba(148,163,184,0.15)';
							b.style.color = '#94a3b8';
							b.style.border = '1px solid rgba(148,163,184,0.3)';
						}
					}
				});

				const allPresetPromises = PING_TARGET_PRESETS.map(function(preset) {
					if (preset.id === 'custom' && (!customVal || !/^[a-zA-Z0-9][a-zA-Z0-9.:_-]{0,63}$/.test(customVal))) {
						return Promise.resolve({ presetId: preset.id, skip: true });
					}
					const wanPromises = activeWans.map(function(w) {
						const live = iface((this.currentData||{}).interfaces, w.iface);
						const cfg = ((values((this.currentData||{}).networkConfig))[w.iface]) || {};
						const logicalDev = live ? (live.l3_device || live.device || cfg.device || w.iface) : w.iface;
						const targetHost = resolvePingTarget(preset.id, customVal, live, cfg);
						if (!targetHost || !/^[a-zA-Z0-9][a-zA-Z0-9.:_-]{0,63}$/.test(targetHost)) {
							return Promise.resolve({ wan: w.label, ping: null });
						}
						const isV6 = targetHost.indexOf(':') !== -1;
						const ip = (live && live['ipv4-address'] && live['ipv4-address'][0] && live['ipv4-address'][0].address) || '';
						const bindTarget = isV6 ? logicalDev : (ip || logicalDev);
						return safe(fs.exec('/bin/ping', ['-c', '1', '-W', '2', '-I', bindTarget, '--', targetHost]), {}).then(function(res) {
							return { wan: w.label, ping: parsePing(res) };
						});
					}, this);

					return Promise.all(wanPromises).then(function(wanResults) {
						const validPings = wanResults.map(function(r){ return r.ping; }).filter(function(p){ return p != null; });
						const avgPing = validPings.length ? (validPings.reduce(function(a,b){ return a+b; }, 0) / validPings.length) : null;
						return {
							presetId: preset.id,
							presetTitle: preset.title,
							wanResults: wanResults,
							avgPing: avgPing
						};
					});
				}, this);

				Promise.all(allPresetPromises).then(function(allResults) {
					testBtn.disabled = false;
					testBtn.textContent = _t('⚡ Testar Todas as Rotas Novamente');

					let bestResult = null;

					allResults.forEach(function(res) {
						if (!res) return;
						const badge = document.getElementById('ex-ping-card-val-' + res.presetId);
						if (!badge) return;

						if (res.skip) {
							badge.style.display = 'none';
							return;
						}

						if (res.avgPing == null) {
							badge.textContent = _t('Falha');
							badge.style.background = 'rgba(248,113,113,0.18)';
							badge.style.color = '#f87171';
							badge.style.border = '1px solid rgba(248,113,113,0.35)';
							return;
						}

						if (!bestResult || res.avgPing < bestResult.avgPing) {
							bestResult = res;
						}

						const pVal = res.avgPing < 10 ? res.avgPing.toFixed(1) : res.avgPing.toFixed(0);
						let label = '';
						if (res.wanResults.length > 1) {
							label = res.wanResults.map(function(w){
								return (w.wan || 'W') + ': ' + (w.ping != null ? (w.ping < 10 ? w.ping.toFixed(1) : w.ping.toFixed(0)) + 'ms' : 'X');
							}).join(' | ');
						} else {
							label = pVal + ' ms';
						}

						badge.textContent = label;
						if (res.avgPing < 25) {
							badge.style.background = 'rgba(52,211,153,0.2)';
							badge.style.color = '#34d399';
							badge.style.border = '1px solid rgba(52,211,153,0.4)';
						} else if (res.avgPing < 60) {
							badge.style.background = 'rgba(96,165,250,0.2)';
							badge.style.color = '#60a5fa';
							badge.style.border = '1px solid rgba(96,165,250,0.4)';
						} else if (res.avgPing < 120) {
							badge.style.background = 'rgba(251,191,36,0.2)';
							badge.style.color = '#fbbf24';
							badge.style.border = '1px solid rgba(251,191,36,0.4)';
						} else {
							badge.style.background = 'rgba(248,113,113,0.2)';
							badge.style.color = '#f87171';
							badge.style.border = '1px solid rgba(248,113,113,0.4)';
						}
					});

					if (bestResult && bestResult.avgPing != null) {
						const winnerBadge = document.getElementById('ex-ping-card-val-' + bestResult.presetId);
						if (winnerBadge) {
							const pVal = bestResult.avgPing < 10 ? bestResult.avgPing.toFixed(1) : bestResult.avgPing.toFixed(0);
							winnerBadge.textContent = _t('🏆 %s ms (Mais Rápido)').replace('%s', pVal);
							winnerBadge.style.background = 'rgba(52,211,153,0.3)';
							winnerBadge.style.color = '#10b981';
							winnerBadge.style.border = '1px solid #10b981';
							winnerBadge.style.fontWeight = '800';
						}
						const lt = document.getElementById('ex-ping-live-text');
						const lb = document.getElementById('ex-ping-live-badge');
						if (lt && lb) {
							lt.textContent = _t('🏆 Melhor rota: %s (%s ms)').replace('%s', _t(bestResult.presetTitle)).replace('%s', bestResult.avgPing.toFixed(1));
							lb.textContent = _t('Clique no cartão para selecionar');
						}
					}
				}).catch(function(e) {
					testBtn.disabled = false;
					testBtn.textContent = _t('⚡ Testar Todas as Rotas');
					const lt = document.getElementById('ex-ping-live-text');
					if (lt) lt.textContent = _t('Erro ao executar teste comparativo: %s').replace('%s', _t(e.message || e));
				});
			}, this)
		}, [ _t('⚡ Testar Todas as Rotas') ]);

		const saveBtn = E('button', {
			class: 'btn cbi-button cbi-button-positive',
			style: 'min-height:40px; padding:0 18px; font-weight:750; user-select:none; -webkit-tap-highlight-color:transparent;',
			click: L.bind(function() {
				const customInp = document.getElementById('ex-ping-custom-input');
				const customVal = (customInp && customInp.value) ? customInp.value.trim() : '';
				if (selectedTarget === 'custom') {
					if (!customVal) {
						ui.addNotification(null, E('p', {}, [_t('Informe um IP ou domínio válido para o servidor personalizado.')]), 'warning');
						return;
					}
					if (!/^[a-zA-Z0-9][a-zA-Z0-9.:_-]{0,63}$/.test(customVal)) {
						ui.addNotification(null, E('p', {}, [_t('O endereço inserido contém caracteres inválidos ou começa com hífen.')]), 'warning');
						return;
					}
				}

				saveBtn.disabled = true;
				saveBtn.textContent = _t('Salvando…');

				const shortLbl = getPingTargetShortLabel(selectedTarget, customVal);

				return fs.exec('/usr/sbin/equipe-dashboard-control', ['ping-target-set', selectedTarget, customVal]).then(L.bind(function(res) {
					if (!res || res.code !== 0) {
						throw new Error((res && ((res.stderr || '').trim() || (res.stdout || '').trim())) ? _t((res.stderr || '').trim() || (res.stdout || '').trim()) : _t('Falha ao salvar servidor de latência'));
					}
					if (this.currentData) {
						if (!this.currentData.equipeDashboardConfig) this.currentData.equipeDashboardConfig = { values: {} };
						if (!this.currentData.equipeDashboardConfig.values) this.currentData.equipeDashboardConfig.values = {};
						if (!this.currentData.equipeDashboardConfig.values.main) this.currentData.equipeDashboardConfig.values.main = {};
						this.currentData.equipeDashboardConfig.values.main.ping_target = selectedTarget;
						this.currentData.equipeDashboardConfig.values.main.ping_custom_ip = customVal;
					}
					try {
						if (typeof window !== 'undefined' && window.localStorage) {
							window.localStorage.setItem('ark_wan_ping_target', selectedTarget);
							window.localStorage.setItem('ark_wan_ping_custom_ip', customVal);
						}
					} catch(e) {}
					activeWans.forEach(function(w) {
						const b = document.getElementById('ex-' + w.domId + '-latency-target');
						if (b) b.textContent = shortLbl;
					});
					ui.hideModal();
					ui.addNotification(null, E('p', {}, [
						_t('Servidor de teste de latência e monitoramento configurado para: '),
						E('strong', {}, [ shortLbl ]),
						_t(' (salvo na memória permanente à prova de reinício)')
					]), 'info');
					this.scheduleAdaptiveRefresh(50);
				}, this)).catch(L.bind(function(err) {
					saveBtn.disabled = false;
					saveBtn.textContent = _t('Salvar Servidor');
					ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
				}, this));
			}, this)
		}, [ _t('Salvar Servidor') ]);

		const cancelBtn = E('button', {
			class: 'btn cbi-button cbi-button-neutral',
			style: 'min-height:40px; padding:0 16px; user-select:none; -webkit-tap-highlight-color:transparent;',
			click: closeModal
		}, [ _t('Cancelar') ]);

		const footer = E('div', {
			style: 'display:flex; align-items:center; justify-content:space-between; gap:10px; margin-top:16px; flex-wrap:wrap;'
		}, [
			testBtn,
			E('div', { style: 'display:flex; gap:8px;' }, [ cancelBtn, saveBtn ])
		]);

		modalBody.push(footer);

		ui.showModal(_t('🎯 Servidor de Teste de Latência da WAN'), modalBody);
	}
};
