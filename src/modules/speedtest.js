// /src/modules/speedtest.js - ARK Router LuCI View Module
const speedtestMethods = {
	openFastCom: function(){
		const data = this.currentData || {};
		const activeWans = getActiveWanList(data);
		const connectedWans = activeWans.filter(function(w) {
			const ifc = iface(data.interfaces, w.iface);
			return ifc && ifc.up;
		});

		if (connectedWans.length <= 1) {
			const target = connectedWans.length === 1 ? connectedWans[0].iface : ((activeWans[0] && activeWans[0].iface) || 'wan');
			this.showEmbedSpeedtest(target);
			return;
		}

		this.promptSelectWanForSpeedtest(connectedWans);
	},
	promptSelectWanForSpeedtest: function(connectedWans){
		const self = this;
		const net = values((this.currentData || {}).networkConfig);
		const dump = (this.currentData || {}).interfaces || {};

		const wanCards = connectedWans.map(function(w){
			const ifc = iface(dump, w.iface) || {};
			const cfg = net[w.iface] || {};
			const proto = String(cfg.proto || ifc.proto || 'dhcp').toLowerCase();
			const ip = (ifc['ipv4-address'] && ifc['ipv4-address'][0] && ifc['ipv4-address'][0].address) || (ifc.ipv4_address && ifc.ipv4_address[0] && ifc.ipv4_address[0].address) || '';
			const port = portLabel(w.device || ifc.l3_device || ifc.device || 'eth1');

			let icon = '🌐';
			let typeLabel = _t('Modem da Operadora (DHCP)');
			if (proto === 'pppoe') {
				icon = '⚡';
				typeLabel = _t('Fibra Óptica Direta (PPPoE)');
			} else if (proto === 'static') {
				icon = '🏢';
				typeLabel = _t('IP Fixo Estático');
			} else if (proto && proto !== 'dhcp') {
				typeLabel = arkWanProtoLabel(proto);
			}

			const titleSpan = E('span', {style:'font-weight:700;font-size:14px;color:#fff;display:flex;align-items:center;gap:6px;'}, [
				icon + ' ' + w.label + ' — ' + typeLabel
			]);

			const detailSpan = E('span', {class:'ex-muted', style:'font-size:11.5px;display:block;margin-top:3px;'}, [
				(ip ? 'IP: ' + ip + ' • ' : '') + _t('Porta') + ': ' + port + (ifc.l3_device ? ' (' + ifc.l3_device + ')' : '')
			]);

			const actionBtn = E('button', {
				class:'ex-mini-button',
				type:'button',
				style:'margin:0;pointer-events:none;font-weight:600;'
			}, [_t('Testar esta conexão →')]);

			const card = E('div', {
				class:'ex-wan-test-choice',
				style:'display:flex;align-items:center;justify-content:space-between;padding:12px 14px;background:rgba(255,255,255,.05);border:1px solid rgba(255,255,255,.1);border-radius:10px;cursor:pointer;transition:all 0.15s ease;margin-bottom:8px;',
				'click': function(){
					self.showEmbedSpeedtest(w.iface);
				}
			}, [
				E('div', {}, [titleSpan, detailSpan]),
				actionBtn
			]);

			card.addEventListener('mouseenter', function(){
				card.style.background = 'rgba(59,130,246,0.12)';
				card.style.borderColor = 'rgba(59,130,246,0.4)';
			});
			card.addEventListener('mouseleave', function(){
				card.style.background = 'rgba(255,255,255,.05)';
				card.style.borderColor = 'rgba(255,255,255,.1)';
			});

			return card;
		});

		ui.showModal(_t('🎬 Testar Velocidade da Internet'), [
			E('p', {class:'ex-muted', style:'margin-bottom:14px;line-height:1.45;'}, [
				_t('Identificamos múltiplas conexões de internet ativas no roteador. Selecione qual conexão você deseja testar agora:')
			]),
			E('div', {style:'display:flex;flex-direction:column;gap:4px;'}, wanCards),
			E('div', {class:'right', style:'margin-top:14px;'}, [
				E('button', {class:'btn cbi-button cbi-button-neutral', click:closeModal}, [_t('Cancelar')])
			])
		]);
	},
	showEmbedSpeedtest: function(targetWan){
		targetWan = targetWan || 'wan';
		const self = this;
		const data = this.currentData || {};
		const activeWans = getActiveWanList(data);
		const targetWanObj = activeWans.find(function(w){ return w.iface === targetWan; });
		const targetWanLabel = (targetWanObj && targetWanObj.label) || (targetWan === 'wan2' ? 'WAN2' : 'WAN1');
		const targetIface = iface(data.interfaces, targetWan);
		const targetWanIp = (targetIface && targetIface['ipv4-address'] && targetIface['ipv4-address'][0] && targetIface['ipv4-address'][0].address) || (targetIface && targetIface.ipv4_address && targetIface.ipv4_address[0] && targetIface.ipv4_address[0].address) || '';
		const connectedWans = activeWans.filter(function(w) {
			const ifc = iface(data.interfaces, w.iface);
			return ifc && ifc.up;
		});

		const targetNetCfg = (values(data.networkConfig)[targetWan]) || {};
		const targetWanMedia = arkNormalizeWanMedia((targetWanObj && targetWanObj.ark_wan_media) || targetNetCfg.ark_wan_media || '');
		const isDocsisLike = (targetWanMedia === 'docsis' || targetWanMedia === 'auto');
		const PHASE_DURATION_MS = 15000;
		const WARMUP_MS = 5000;

		const statusPill = E('span', {class:'ex-pill standby'}, [_t('⏳ CONECTANDO')]);
		const wanBadge = E('span', {
			class:'ex-pill online',
			style:'font-size:11px;font-weight:700;letter-spacing:0.5px;'
		}, ['🎯 ' + targetWanLabel + (targetWanIp ? ' (' + targetWanIp + ')' : '')]);

		const switchWanBtn = connectedWans.length >= 2 ? E('button', {
			class: 'btn cbi-button cbi-button-neutral',
			style: 'font-size:11px;font-weight:600;padding:2px 8px;',
			title: _t('Selecionar outra conexão WAN para testar'),
			'click': L.bind(function(){
				if (activeAbort) activeAbort.abort();
				this.promptSelectWanForSpeedtest(connectedWans);
			}, this)
		}, ['🔄 ' + _t('Trocar WAN')]) : null;

		const clientInfo = E('span', {class:'ex-muted', style:'font-size:12px;'}, [_t('Identificando rota…')]);
		
		const speedNumber = E('span', {style:'font-size:64px;font-weight:850;font-family:monospace;letter-spacing:-1px;color:#3b82f6;line-height:1;'}, ['0']);
		const speedUnit = E('span', {style:'font-size:20px;font-weight:700;color:#94a3b8;margin-left:6px;'}, ['Mbps']);
		const phaseBadge = E('div', {style:'margin-top:6px;font-size:13px;font-weight:750;text-transform:uppercase;letter-spacing:1px;color:#10b981;'}, [_t('Conectando ao CDN Netflix')]);
		const burstNote = E('div', {style:'margin-top:4px;font-size:11.5px;color:#94a3b8;min-height:16px;'}, ['']);
		
		const pingVal = E('strong', {style:'font-size:20px;color:#fff;'}, ['—']);
		const downVal = E('strong', {style:'font-size:20px;color:#3b82f6;'}, ['—']);
		const upVal = E('strong', {style:'font-size:20px;color:#a855f7;'}, ['—']);
		const serverVal = E('strong', {style:'font-size:13px;color:#e2e8f0;word-break:break-all;'}, ['Netflix OCA']);
		
		const progressBar = E('div', {style:'width:0%;height:4px;background:linear-gradient(90deg,#3b82f6,#a855f7);border-radius:2px;transition:width 0.2s linear;'});
		const progressWrap = E('div', {style:'width:100%;height:4px;background:rgba(255,255,255,.08);border-radius:2px;margin:16px 0 14px;overflow:hidden;'}, [progressBar]);
		
		let lastDown = 0, lastUp = 0;
		const applySqmBtn = E('button', {class:'btn cbi-button cbi-button-action', style:'display:none;font-weight:700;', 'click': L.bind(function(){
			ui.hideModal();
			this.editSqmLimits(lastDown, lastUp, targetWan);
		}, this)}, [_t('⚙️ Aplicar limites no SQM (%s -10%)').replace('%s', targetWanLabel)]);
		
		const restartBtn = E('button', {class:'btn cbi-button cbi-button-neutral', disabled:true, 'click': function(){
			runEngine();
		}}, [_t('🔄 Repetir Teste')]);
		
		let activeAbort = null;
		
		const runEngine = async () => {
			restartBtn.disabled = true;
			applySqmBtn.style.display = 'none';
			speedNumber.textContent = '0';
			speedNumber.style.color = '#3b82f6';
			pingVal.textContent = '…';
			downVal.textContent = '…';
			upVal.textContent = '…';
			progressBar.style.width = '5%';
			phaseBadge.textContent = _t('Obtendo servidores Netflix OCA…');
			burstNote.textContent = '';
			statusPill.className = 'ex-pill standby';
			statusPill.textContent = _t('CONECTANDO');
			
			const abortCtrl = new AbortController();
			activeAbort = abortCtrl;
			
			try {
				const metaRes = await fs.exec('/usr/sbin/equipe-dashboard-control', ['fast-targets', '8', targetWan]);
				let metaData = {};
				try { metaData = JSON.parse(metaRes.stdout || '{}'); } catch(e) {}
				const targets = (metaData.targets || []).map(function(t){ return t.url; });
				if (!targets.length) throw new Error(_t('Não foi possível obter servidores Netflix OCA no momento.'));
				
				if (metaData.client) {
					clientInfo.textContent = (metaData.client.ip || '') + ' (' + (metaData.client.asn ? 'AS' + metaData.client.asn : '') + (metaData.client.location && metaData.client.location.city ? ' • ' + metaData.client.location.city : '') + ')';
					serverVal.textContent = 'Netflix CDN (' + (metaData.client.location && metaData.client.location.city ? metaData.client.location.city : _t('Automático')) + ')';
				}
				
				// 1. PING
				phaseBadge.textContent = _t('1/3 • Medindo Latência e Jitter…');
				statusPill.textContent = _t('LATÊNCIA');
				statusPill.className = 'ex-pill online';
				progressBar.style.width = '15%';
				
				const pings = [];
				for (let i = 0; i < 4; i++) {
					if (abortCtrl.signal.aborted) return;
					const t0 = performance.now();
					await fetch(targets[0] + '&ping=' + i, { method: 'HEAD', cache: 'no-store', signal: abortCtrl.signal });
					pings.push(performance.now() - t0);
				}
				const avgPing = Math.round(pings.reduce(function(a, b){ return a + b; }, 0) / pings.length);
				pingVal.textContent = avgPing + ' ms';
				progressBar.style.width = '25%';
				
				// 2. DOWNLOAD (Multi-stream 15s descartando primeiros 5s de aquecimento/PowerBoost)
				phaseBadge.textContent = _t('2/3 • Testando Download (15s pós-burst)…');
				burstNote.textContent = _t('Aquecendo link (descartando primeiros 5s de burst inicial)…');
				statusPill.textContent = _t('DOWNLOAD');
				statusPill.className = 'ex-pill online';
				speedNumber.style.color = '#3b82f6';
				
				let bytesDown = 0;
				let downWarmupBytes = -1;
				let downWarmupTs = 0;
				let downRunning = true;
				const tStartDown = performance.now();
				const downPromises = [];
				
				for (let i = 0; i < 10; i++) {
					const url = targets[i % targets.length] + '&range=0-52428800&_=' + Date.now() + '_' + i;
					const p = (async function(){
						while (downRunning && !abortCtrl.signal.aborted) {
							try {
								const resp = await fetch(url, { signal: abortCtrl.signal, cache: 'no-store' });
								const reader = resp.body.getReader();
								while (downRunning && !abortCtrl.signal.aborted) {
									const chunk = await reader.read();
									if (chunk.done) break;
									bytesDown += chunk.value.byteLength;
								}
							} catch(e) { break; }
						}
					})();
					downPromises.push(p);
				}
				
				const downInterval = setInterval(function(){
					const now = performance.now();
					const elMs = now - tStartDown;
					const el = elMs / 1000;
					if (elMs >= WARMUP_MS && downWarmupTs === 0) {
						downWarmupTs = now;
						downWarmupBytes = bytesDown;
						burstNote.textContent = _t('Medindo taxa sustentada (pós-burst)...');
					}
					if (el > 0.4) {
						let curMbps = 0;
						if (downWarmupTs > 0 && (now - downWarmupTs) >= 400 && bytesDown > downWarmupBytes) {
							curMbps = Math.round(((bytesDown - downWarmupBytes) * 8) / (((now - downWarmupTs) / 1000) * 1000000));
						} else {
							curMbps = Math.round((bytesDown * 8) / (el * 1000000));
						}
						speedNumber.textContent = curMbps;
						downVal.textContent = curMbps + ' Mbps';
						progressBar.style.width = Math.min(60, 25 + (elMs / PHASE_DURATION_MS) * 35) + '%';
					}
				}, 120);
				
				const waitAbortable = function(ms, sig) {
					return new Promise(function(resolve) {
						if (sig && sig.aborted) { resolve(); return; }
						const t = setTimeout(resolve, ms);
						if (sig) sig.addEventListener('abort', function() { clearTimeout(t); resolve(); }, { once: true });
					});
				};

				await waitAbortable(PHASE_DURATION_MS, abortCtrl.signal);
				downRunning = false;
				clearInterval(downInterval);
				if (abortCtrl.signal.aborted) return;
				
				const tEndDown = performance.now();
				const finalDownEl = (tEndDown - tStartDown) / 1000;
				const sustainedDownEl = downWarmupTs > 0 ? ((tEndDown - downWarmupTs) / 1000) : 0;
				const sustainedDownBytes = downWarmupTs > 0 ? Math.max(0, bytesDown - downWarmupBytes) : 0;
				const finalDownMbps = (sustainedDownEl >= 1 && sustainedDownBytes > 0)
					? Math.round((sustainedDownBytes * 8) / (sustainedDownEl * 1000000))
					: Math.round((bytesDown * 8) / (Math.max(0.1, finalDownEl) * 1000000));
				speedNumber.textContent = finalDownMbps;
				downVal.textContent = finalDownMbps + ' Mbps';
				progressBar.style.width = '60%';
				
				// 3. UPLOAD AUTOMATICO (Multi-stream POST 15s descartando primeiros 5s de burst)
				phaseBadge.textContent = _t('3/3 • Testando Upload (15s pós-burst)…');
				burstNote.textContent = _t('Aquecendo upload (descartando primeiros 5s de burst inicial)…');
				statusPill.textContent = _t('UPLOAD');
				statusPill.className = 'ex-pill online';
				speedNumber.style.color = '#a855f7';
				
				let bytesUp = 0;
				let upWarmupBytes = -1;
				let upWarmupTs = 0;
				let upRunning = true;
				const tStartUp = performance.now();
				const payload = new Uint8Array(1024 * 512); // 512KB para amostragem pós-burst precisa
				
				for (let i = 0; i < 8; i++) {
					const url = targets[i % targets.length];
					(async function(){
						while (upRunning && !abortCtrl.signal.aborted) {
							try {
								await fetch(url, {
									method: 'POST',
									body: payload,
									signal: abortCtrl.signal,
									cache: 'no-store',
									mode: 'cors'
								});
								bytesUp += payload.byteLength;
							} catch(e) { break; }
						}
					})();
				}
				
				const upInterval = setInterval(function(){
					const now = performance.now();
					const elMs = now - tStartUp;
					const el = elMs / 1000;
					if (elMs >= WARMUP_MS && upWarmupTs === 0) {
						upWarmupTs = now;
						upWarmupBytes = bytesUp;
						burstNote.textContent = _t('Medindo taxa sustentada (pós-burst)...');
					}
					if (el > 0.4) {
						let curMbps = 0;
						if (upWarmupTs > 0 && (now - upWarmupTs) >= 400 && bytesUp > upWarmupBytes) {
							curMbps = Math.round(((bytesUp - upWarmupBytes) * 8) / (((now - upWarmupTs) / 1000) * 1000000));
						} else {
							curMbps = Math.round((bytesUp * 8) / (el * 1000000));
						}
						speedNumber.textContent = curMbps;
						upVal.textContent = curMbps + ' Mbps';
						progressBar.style.width = Math.min(100, 60 + (elMs / PHASE_DURATION_MS) * 40) + '%';
					}
				}, 120);
				
				await waitAbortable(PHASE_DURATION_MS, abortCtrl.signal);
				upRunning = false;
				clearInterval(upInterval);
				if (abortCtrl.signal.aborted) return;
				
				const tEndUp = performance.now();
				const finalUpEl = (tEndUp - tStartUp) / 1000;
				const sustainedUpEl = upWarmupTs > 0 ? ((tEndUp - upWarmupTs) / 1000) : 0;
				const sustainedUpBytes = upWarmupTs > 0 ? Math.max(0, bytesUp - upWarmupBytes) : 0;
				const finalUpMbps = (sustainedUpEl >= 1 && sustainedUpBytes > 0)
					? Math.round((sustainedUpBytes * 8) / (sustainedUpEl * 1000000))
					: Math.round((bytesUp * 8) / (Math.max(0.1, finalUpEl) * 1000000));
				upVal.textContent = finalUpMbps + ' Mbps';
				speedNumber.textContent = finalDownMbps;
				speedNumber.style.color = '#10b981';
				progressBar.style.width = '100%';
				
				lastDown = finalDownMbps;
				lastUp = finalUpMbps;
				window._lastSpeedtestResult = { down: finalDownMbps, up: finalUpMbps, ping: avgPing, sustained: true };

				phaseBadge.textContent = _t('Teste Completo Finalizado!');
				burstNote.textContent = isDocsisLike
					? _t('Taxa sustentada pós-burst (janela 5s–15s) calculada sem o pico inicial para calibrar o SQM com precisão.')
					: _t('Taxa sustentada (janela 5s–15s) pronta para calibrar o SQM com precisão.');
				statusPill.className = 'ex-pill online';
				statusPill.textContent = _t('CONCLUÍDO');
				applySqmBtn.style.display = 'inline-block';
			} catch(err) {
				if (abortCtrl.signal.aborted) return;
				phaseBadge.textContent = _t('Falha no teste: %s').replace('%s', _t(err.message || String(err)));
				statusPill.className = 'ex-pill offline';
				statusPill.textContent = _t('ERRO');
			} finally {
				restartBtn.removeAttribute('disabled');
				restartBtn.disabled = false;
			}
		};

		ui.showModal('🚀 ' + _t('Teste de Velocidade Turbo') + ' — ' + targetWanLabel, [
			E('div', {style:'display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px;margin-bottom:12px;'}, [
				E('div', {style:'display:flex;align-items:center;gap:6px;flex-wrap:wrap;'}, [
					E('strong', {style:'color:#e2e8f0;font-size:14px;'}, [_t('Servidor CDN Netflix OCA')]),
					wanBadge,
					statusPill,
					switchWanBtn
				].filter(Boolean)),
				E('div', {style:'display:flex;gap:6px;'}, [
					E('button', {class:'btn cbi-button cbi-button-action', style:'font-size:11px;font-weight:650;', 'click': function(){ window.open('https://fast.com/', '_blank', 'noopener'); }}, ['↗ Fast.com']),
					E('button', {class:'btn cbi-button cbi-button-neutral', style:'font-size:11px;', 'click': function(){ window.open('https://www.speedtest.net/', '_blank', 'noopener'); }}, ['🌐 Ookla'])
				])
			]),
			E('div', {style:'background:#0f172a;border:1px solid rgba(255,255,255,.08);border-radius:14px;padding:22px;text-align:center;box-shadow:inset 0 2px 10px rgba(0,0,0,.5);'}, [
				phaseBadge,
				burstNote,
				E('div', {style:'margin:12px 0;display:flex;align-items:baseline;justify-content:center;'}, [
					speedNumber,
					speedUnit
				]),
				progressWrap,
				E('div', {style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(120px,1fr));gap:10px;margin-top:14px;text-align:left;'}, [
					E('div', {style:'background:rgba(255,255,255,.04);border-radius:10px;padding:10px 12px;border:1px solid rgba(255,255,255,.06);'}, [
						E('small', {class:'ex-muted', style:'display:block;font-size:11px;'}, [_t('⚡ Latência')]),
						pingVal
					]),
					E('div', {style:'background:rgba(255,255,255,.04);border-radius:10px;padding:10px 12px;border:1px solid rgba(255,255,255,.06);'}, [
						E('small', {class:'ex-muted', style:'display:block;font-size:11px;'}, [_t('⬇️ Download')]),
						downVal
					]),
					E('div', {style:'background:rgba(255,255,255,.04);border-radius:10px;padding:10px 12px;border:1px solid rgba(255,255,255,.06);'}, [
						E('small', {class:'ex-muted', style:'display:block;font-size:11px;'}, [_t('⬆️ Upload')]),
						upVal
					]),
					E('div', {style:'background:rgba(255,255,255,.04);border-radius:10px;padding:10px 12px;border:1px solid rgba(255,255,255,.06);'}, [
						E('small', {class:'ex-muted', style:'display:block;font-size:11px;'}, [_t('🏢 Servidor / ISP')]),
						serverVal
					])
				]),
				E('div', {style:'margin-top:12px;'}, [clientInfo])
			]),
			E('div', {style:'display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px;margin-top:14px;'}, [
				E('div', {style:'display:flex;gap:8px;'}, [
					restartBtn,
					applySqmBtn
				]),
				E('button', {class:'btn cbi-button cbi-button-neutral', 'click': function(){
					if (activeAbort) activeAbort.abort();
					closeModal();
				}}, [_t('Fechar')])
			])
		]);

		const onAnyModalClose = function() {
			if (!document.body.classList.contains('modal-overlay-active')) {
				if (activeAbort) activeAbort.abort();
				if (modalObs) modalObs.disconnect();
				document.removeEventListener('keydown', escAbortListener, true);
			}
		};
		const escAbortListener = function(ev) {
			if (ev.key === 'Escape' || ev.keyCode === 27) {
				if (activeAbort) activeAbort.abort();
				if (modalObs) modalObs.disconnect();
				document.removeEventListener('keydown', escAbortListener, true);
			}
		};
		const modalObs = (typeof MutationObserver !== 'undefined') ? new MutationObserver(onAnyModalClose) : null;
		if (modalObs) modalObs.observe(document.body, { attributes: true, attributeFilter: ['class'] });
		document.addEventListener('keydown', escAbortListener, true);

		setTimeout(runEngine, 200);
	},

	runSpeedtest: function(wan){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedtest-start',wan]).then(L.bind(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar o teste'));
			const n=document.getElementById('ex-speedtest-'+wan+'-result');
			if(n)this.renderSpeedtestProgress(wan,5,_t('Preparando teste'));
			this.pollSpeedtest(wan,0);
		},this));
	},
	renderSpeedtestProgress: function(wan,percent,message){
		const node=document.getElementById('ex-speedtest-'+wan+'-result');if(!node)return;
		percent=Math.max(0,Math.min(99,Number(percent)||0));
		node.replaceChildren(E('div',{class:'ex-speedtest-progress'},[
			E('div',{class:'ex-speedtest-progress-head'},[E('strong',{},[percent+'%']),E('span',{},[message||_t('Teste em andamento…')])]),
			E('div',{class:'ex-speedtest-progress-bar'},[E('i',{style:'width:'+percent+'%'})]),
			E('small',{class:'ex-muted'},[_t('Não feche esta tela se quiser acompanhar o progresso. O teste continua no roteador.')])
		]));
	},
	startSpeedtest: function(wan,label){
		const sf=this.feature('speedify')||{}, speedifyOn=sf&&sf.state==='CONNECTED';
		ui.showModal(_t('Iniciar teste'),[E('p',{},[label]),speedifyOn?E('p',{class:'alert-message warning'},[_t('Speedify está conectado. Para calibrar WAN/SQM real, desconecte antes; caso contrário o teste pode medir o túnel ou uma rota alterada.')]):'',E('p',{class:'alert-message warning'},[_t('O teste faz uma medição completa e mais duas de upload. O SQM desta WAN será pausado e restaurado automaticamente. Durante o teste, o link ficará ocupado.')]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){return this.runSpeedtest(wan).then(function(){ui.hideModal();}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[e.message]));});},this)},[_t('Iniciar teste')])])]);
	},
	startConnectedSpeedtests: function(){
		const data=this.currentData||{};
		const activeWans=(typeof getActiveWanList==='function'?getActiveWanList(data):[{iface:'wan',label:'WAN1'},{iface:'wan2',label:'WAN2'}]);
		const wans=activeWans.map(function(w){
			const ifc=iface(data.interfaces,w.iface);
			return [w.iface, w.label||String(w.iface||'').toUpperCase(), !!(ifc&&ifc.up)];
		}).filter(function(x){return x[2];});
		const sf=this.feature('speedify')||{}, speedifyOn=sf&&sf.state==='CONNECTED';
		if(!wans.length){ui.addNotification(null,E('p',{},[_t('Nenhuma WAN conectada para testar.')]),'warning');return;}
		ui.showModal(_t('Testar WANs conectadas'),[
			E('p',{},[_t('Serão testadas individualmente: %s.').replace('%s', wans.map(function(x){return x[1];}).join(', '))]),
			speedifyOn?E('p',{class:'alert-message warning'},[_t('Speedify está conectado. Para calibrar WAN/SQM real, desconecte antes de rodar os testes.')]):'',
			E('p',{class:'alert-message warning'},[_t('Os testes rodam em paralelo visualmente, mas cada WAN é medida pela sua interface/IP. O link ficará ocupado durante a medição.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
				ui.hideModal();
				wans.forEach(L.bind(function(w){this.runSpeedtest(w[0]).catch(function(e){ui.addNotification(null,E('p',{},[w[1]+': '+_t(e.message)]),'danger');});},this));
			},this)},[_t('Iniciar testes')])])
		]);
	},
	pollSpeedtest: function(wan,attempt){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedtest-status',wan]).then(L.bind(function(r){
			const raw=String(r.stdout||'').trim(), parts=raw.split('|'), state=parts[0];
			if(state==='done')return this.loadSpeedtestResult(wan).then(function(){ui.addNotification(null,E('p',{},[_t('Teste concluído.')]));});
			if(state==='error'||attempt>300){ui.addNotification(null,E('p',{},[_t('O teste não foi concluído. O SQM já foi restaurado.')]));return;}
			if(state==='running')this.renderSpeedtestProgress(wan,parts[1]||15,parts[2]?_t(parts[2]):_t('Teste em andamento…'));
			window.setTimeout(L.bind(this.pollSpeedtest,this,wan,attempt+1),2000);
		},this));
	},
	loadSpeedtestResult: function(wan){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedtest-result',wan]).then(L.bind(function(r){try{const data=JSON.parse(r.stdout||'{}');if(data&&(data.suggested_kbps||data.history||data.upload_failed||data.error)){this.speedResults[wan]=data;this.renderSpeedtestResult(wan,data);}}catch(e){}},this));
	},
	renderSpeedtestResult: function(wan,data){
		const node=document.getElementById('ex-speedtest-'+wan+'-result');if(!node)return;const runs=(data.upload_runs_mbps||[]).map(function(v){return Number(v).toFixed(2)+' Mbps';}).join(' • '), suggestions=data.suggested_kbps||{};
		const history=data.history||{}, avg=history.average||{}, items=history.items||[];
		const blocks=[];
		const uploadFailed=!!data.upload_failed;
		const hasValidSuggestion=!uploadFailed&&(Number(suggestions.conservative||0)>0||Number(suggestions.balanced||0)>0||Number(suggestions.aggressive||0)>0);
		if(uploadFailed){
			blocks.push(E('div',{class:'ex-speedtest-metrics'},[E('div',{},[E('span',{},[_t('Medições de upload')]),E('strong',{style:'color:#f87171;'},[_t('Falha no upload')])]),E('div',{},[E('span',{},[_t('Download medido')]),E('strong',{},[Number(data.download_mbps||0).toFixed(2)+' Mbps'])]),E('div',{},[E('span',{},[_t('Latência')]),E('strong',{},[Number(data.latency_ms||0).toFixed(1)+' ms'])])]));
			blocks.push(E('div',{class:'alert-message warning',style:'margin-top:8px;padding:8px 10px;border-radius:8px;font-size:12px;'},[data.error?_t(data.error):_t('Não foi possível medir o upload desta WAN. Verifique a conexão e tente novamente.')]));
		}else if(data.suggested_kbps){
			blocks.push(E('div',{class:'ex-speedtest-metrics'},[E('div',{},[E('span',{},[_t('Medições de upload')]),E('strong',{},[runs||'—'])]),E('div',{},[E('span',{},[_t('Download medido')]),E('strong',{},[Number(data.download_mbps||0).toFixed(2)+' Mbps'])]),E('div',{},[E('span',{},[_t('Latência')]),E('strong',{},[Number(data.latency_ms||0).toFixed(1)+' ms'])])]));
			if(hasValidSuggestion){
				blocks.push(E('div',{class:'ex-speedtest-suggestion'},[E('span',{},[_t('Sugestão conservadora')]),E('strong',{},[formatRate(Number(suggestions.conservative||0)*1000)]),E('div',{},[['conservative',_t('Aplicar 85%')],['balanced',_t('Aplicar 90%')],['aggressive',_t('Aplicar 95%')]].map(L.bind(function(item){return E('button',{class:'ex-mini-button','click':L.bind(this.applySpeedtestSuggestion,this,wan,suggestions[item[0]])},[item[1]]);},this))) ]));
			}
		}
		if(items.length)blocks.push(E('div',{class:'ex-speedtest-history'},[E('strong',{},[_t('Últimos %s testes').replace('%s', items.length)]),E('small',{class:'ex-muted'},[_t('Média: ↓ %s Mbps • ↑ %s • %s ms').replace('%s', Number(avg.download_mbps||0).toFixed(2)).replace('%s', formatRate(Number((avg.suggested_kbps||{}).balanced||0)*1000)).replace('%s', Number(avg.latency_ms||0).toFixed(1))]),E('div',{},items.map(function(it){return E('small',{},[(it.time||'').replace('T',' ').replace(/[+-][0-9]{4}$/,''),' • ↓ ',Number(it.download_mbps||0).toFixed(2),' Mbps • ↑ ',formatRate(Number(((it.suggested_kbps||{}).balanced)||0)*1000),' • ',Number(it.latency_ms||0).toFixed(1),' ms']);}))]));
		node.replaceChildren.apply(node,blocks.length?blocks:[E('span',{class:'ex-muted'},[_t('Sem resultado nesta sessão.')])]);translateTree(node);
	},
	applySpeedtestSuggestion: function(wan,kbps){
		kbps=Math.round(Number(kbps)||0);if(!kbps)return;
		const activeWans=(typeof getActiveWanList==='function'?getActiveWanList(this.currentData||{}):[]);
		const wanObj=activeWans.find(function(w){return w.iface===wan;});
		const wanLabel=(wanObj&&wanObj.label)||(wan==='wan'?'WAN1':String(wan||'').toUpperCase());
		ui.showModal(_t('Aplicar sugestão ao SQM'),[E('p',{},[wanLabel+': '+formatRate(kbps*1000)]),E('p',{class:'alert-message warning'},[_t('O novo limite será salvo e o SQM será reiniciado.')]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){return fs.exec('/usr/sbin/equipe-dashboard-control',['speedtest-apply',wan,String(kbps)]).then(L.bind(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao aplicar'));ui.hideModal();this.triggerImmediateRefresh(_t('Sugestão de velocidade aplicada ao SQM com sucesso!'),'info');},this)).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});},this)},[_t('Aplicar')])])]);
	}
};
