// /src/modules/starlink.js - ARK Router LuCI View Module
const starlinkMethods = {
	starlinkCard: function(data){
		const d = data || {};
		const features = d.features || (this.capabilities && this.capabilities.features) || {};
		const f = features.speedify || {};
		const detectionData = d.detectionData || d;
		const adapters = Array.isArray(f.adapters) ? f.adapters : [];
		const starlinkAdapters = adapters.filter(function(a){
			return /starlink|spacex/i.test([a.isp, a.ispType, a.description, a.name, a.connectedNetworkName].join(' '));
		});
		const allNetworkInterfaces = ((detectionData.interfaces && detectionData.interfaces.interface) || []),
			wanCandidates = allNetworkInterfaces.filter(function(i){
				const routes = Array.isArray(i.route) ? i.route : [],
					hasDefault = routes.some(function(r){ return r && (r.target === '0.0.0.0' || Number(r.mask) === 0); }),
					name = String(i.interface || '');
				return !!i.up && hasDefault && Array.isArray(i['ipv4-address']) && i['ipv4-address'].length > 0 && !/^(lan|loopback|guest|wg|zerotier)/i.test(name);
			}).map(function(i){
				const name = String(i.interface || ''),
					address = String(i['ipv4-address'][0].address || ''),
					gateway = wanGateway(i),
					dns = (i['dns-server'] || i.dns_server || []),
					ipParts = address.split('.').map(Number),
					cgnatIp = ipParts.length === 4 && ipParts[0] === 100 && ipParts[1] >= 64 && ipParts[1] <= 127,
					starlinkGateway = String(gateway) === '100.64.0.1',
					starlinkRouterMode = String(gateway) === '192.168.1.1',
					starlinkDns = Array.isArray(dns) && dns.some(function(server){ return /^198\.54\.100\./.test(String(server)); }),
					device = String(i.l3_device || i.device || ''),
					confirmed = starlinkDns || (cgnatIp && starlinkGateway);
				return { name: name, label: name.toUpperCase(), address: address, gateway: gateway, dns: dns, device: device, likely: confirmed || starlinkRouterMode, strong: confirmed };
			});
		let starlinkWans = wanCandidates.filter(function(w){
			if (w.likely) return true;
			return starlinkAdapters.some(function(a){
				const haystack = [a.adapterID, a.name, a.description, a.connectedNetworkName].join(' ').toLowerCase();
				return haystack.indexOf(w.name.toLowerCase()) >= 0 || (w.device && haystack.indexOf(w.device.toLowerCase()) >= 0);
			});
		});
		if (!starlinkWans.length && starlinkAdapters.length) starlinkWans = wanCandidates.slice(0, Math.max(1, starlinkAdapters.length));
		const starlinkDetected = starlinkWans.length > 0,
			starlinkProblem = starlinkAdapters.length > 0 && !starlinkAdapters.some(function(a){ return !a.offline && String(a.state || '').toLowerCase() === 'connected'; });
		this.starlinkWanOrder = starlinkWans.map(function(w){ return w.name; });
		const starlinkPublic = (this.capabilities.features && this.capabilities.features.starlink_public) || {},
			starlinkPublicInput = E('input', { type: 'checkbox', 'aria-label': _t('Permitir visualização Starlink sem login'), 'change': L.bind(function(ev){ this.toggleStarlinkPublic(ev.currentTarget); }, this) });
		starlinkPublicInput.checked = !!starlinkPublic.enabled;
		const activeStarlinkWan = (starlinkPublic.active_wan) || (starlinkWans[0] && starlinkWans[0].name) || 'wan';
		const starlinkWanCards = starlinkWans.map(L.bind(function(w, index){
			const wanId = portDomId(w.name),
				saved = this.starlinkResults[w.name],
				resultClass = saved ? (saved.aligned ? 'online' : 'offline') : 'standby',
				resultLabel = saved ? (saved.aligned ? _t('ALINHADA') : _t('AJUSTAR')) : (w.strong ? _t('DETECTADA') : _t('PROVÁVEL'));
			const isActiveRoute = (w.name === activeStarlinkWan);
			let panel = null;
			const actions = [
				E('button', { class: 'ex-mini-button', 'click': L.bind(this.readStarlinkTelemetry, this, w.name) }, [_t('Consultar esta antena')]),
				E('button', { id: 'ex-starlink-live-' + wanId, class: 'ex-mini-button', 'click': L.bind(function(){ this.starlinkTelemetryActive && this.starlinkTelemetryWan === w.name ? this.stopStarlinkAlignment() : this.startStarlinkAlignment(w.name); }, this) }, [_t('Ajuste ao vivo (1 s)')]),
				E('button', { class: 'ex-mini-button', 'click': L.bind(this.finishStarlinkAndNext, this, w.name) }, [_t('Finalizar e ir para próxima')])
			];
			if (!isActiveRoute) {
				actions.push(E('button', {
					class: 'ex-mini-button',
					style: 'border-color: rgba(56, 189, 248, 0.45); color: #38bdf8;',
					click: L.bind(function(){
						fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-active-wan-set', w.name]).then(L.bind(function(r){
							if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao ativar rota'));
							try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
							if (this.capabilities && this.capabilities.features) {
								this.capabilities.features.starlink_public = Object.assign({}, this.capabilities.features.starlink_public || {}, { active_wan: w.name });
							}
							if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features) {
								window._arkCapabilities.features.starlink_public = Object.assign({}, window._arkCapabilities.features.starlink_public || {}, { active_wan: w.name });
							}
							const oldPanel = document.getElementById('ex-starlink-global-panel');
							if (oldPanel && oldPanel.parentNode) {
								const wasOpen = !!oldPanel.open;
								const freshPanel = this.starlinkCard({ features: this.capabilities && this.capabilities.features, detectionData: this.currentData || detectionData });
								if (freshPanel) {
									freshPanel.open = wasOpen;
									oldPanel.parentNode.replaceChild(freshPanel, oldPanel);
								}
							}
							ui.addNotification(null, E('p', {}, [_t('Rota 192.168.100.1 e App Starlink apontados para %s!').replace('%s', w.label)]), 'info');
							if (typeof this.triggerImmediateRefresh === 'function') {
								this.triggerImmediateRefresh(null, 'info');
							}
						}, this)).catch(function(e){
							ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
						});
					}, this)
				}, [_t('🎯 Definir como Antena Ativa')]));
			}
			panel = E('details', { id: 'ex-starlink-wan-' + wanId, class: 'ex-starlink-wan', 'toggle': L.bind(function(){ this.activateStarlinkPanel(w.name, panel); }, this) }, [
				E('summary', {}, [
					E('span', {}, [
						E('strong', {}, ['Starlink ' + (index + 1) + ' • ' + w.label]),
						isActiveRoute ? E('span', { class: 'ex-perf-badge badge-green', style: 'margin-left: 8px;' }, [_t('🎯 ROTA ATIVA (192.168.100.1)')]) : '',
						E('small', { class: 'ex-muted' }, [_t('IP %s • gateway %s • interface %s').replace('%s', w.address).replace('%s', w.gateway).replace('%s', w.device || '—')])
					]),
					E('span', { id: 'ex-starlink-result-' + wanId, class: 'ex-pill ' + resultClass }, [resultLabel])
				]),
				E('div', { class: 'ex-starlink-wan-body' }, [
					E('div', { class: 'ex-starlink-telemetry-actions' }, actions),
					E('small', { id: 'ex-starlink-telemetry-' + wanId, class: 'ex-muted ex-starlink-telemetry-copy' }, [isActiveRoute ? _t('Esta antena é a rota ativa para o App Starlink e 192.168.100.1.') : _t('Leitura isolada pela %s • clique em "Definir como Antena Ativa" para usar no App oficial.').replace('%s', w.label)]),
					E('div', { id: 'ex-starlink-orientation-' + wanId, class: 'ex-starlink-orientation' }, [_t('Os mostradores aparecerão após consultar esta antena.')])
				])
			]);
			return panel;
		}, this));
		const uciAlwaysShow = (this.capabilities && this.capabilities.features && this.capabilities.features.starlink_always_show !== undefined)
			? (this.capabilities.features.starlink_always_show === 1 || this.capabilities.features.starlink_always_show === true || this.capabilities.features.starlink_always_show === '1')
			: null;
		const starlinkAlwaysShow = (uciAlwaysShow !== null) ? uciAlwaysShow : (typeof localStorage !== 'undefined' && localStorage.getItem('ark_starlink_always_show') === '1');
		if (uciAlwaysShow !== null) {
			try { localStorage.setItem('ark_starlink_always_show', uciAlwaysShow ? '1' : '0'); } catch(e) {}
		}
		const showStarlinkPanel = starlinkDetected || starlinkAlwaysShow;
		const luci = !!(f && f.luci);
		const starlinkPanel = E('details', { id: 'ex-starlink-global-panel', class: 'ex-starlink-panel ' + (starlinkProblem ? 'problem' : (starlinkDetected ? 'detected' : 'idle')), style: showStarlinkPanel ? '' : 'display:none;' }, [
			E('summary', {}, [
				E('span', { class: 'ex-starlink-summary-main' }, [
					E('span', { class: 'ex-starlink-icon' }, ['◉']),
					E('span', {}, [E('strong', {}, ['Starlink']), E('small', { class: 'ex-muted' }, [starlinkDetected ? (starlinkWans.length === 1 ? _t('1 entrada Starlink detectada • ajuste sequencial') : _t('%s entradas Starlink detectadas • ajuste sequencial').replace('%s', starlinkWans.length)) : (starlinkAlwaysShow ? _t('Exibição forçada via configuração • Nenhuma antena física conectada') : _t('Nenhuma entrada Starlink detectada'))])])
				]),
				E('span', { class: 'ex-pill ' + (starlinkProblem ? 'offline' : (starlinkDetected ? 'online' : 'standby')) }, [starlinkProblem ? _t('SEM CONEXÃO') : (starlinkDetected ? _t('DETECTADA') : _t('AGUARDANDO'))])
			]),
			E('div', { class: 'ex-starlink-body' }, [
				starlinkWans.length >= 2 ? E('div', { class: 'ex-starlink-multi-warning' }, [
					E('strong', {}, [_t('Duas ou mais Starlink detectadas')]),
					E('span', {}, [_t('Se possível, instale as antenas afastadas e aponte-as para lados diferentes. Não é uma disputa direta por satélite, mas essa separação reduz obstruções compartilhadas e possível interferência, melhorando a diversidade dos enlaces.')])
				]) : '',
				starlinkDetected ? E('div', { class: 'ex-starlink-list ex-starlink-wan-list' }, starlinkWanCards) : E('p', { class: 'ex-muted' }, [starlinkAlwaysShow ? _t('Painel exibido conforme configuração de preferência. Quando uma WAN Starlink for conectada, os mostradores de alinhamento 3D aparecerão aqui automaticamente.') : _t('Quando uma WAN compatível for detectada, o ARK criará um card independente para consultar e alinhar cada antena.')]),
				E('div', { class: 'ex-starlink-public' }, [
					E('div', {}, [E('strong', {}, [_t('Visualização sem login')]), E('small', { class: 'ex-muted' }, [_t('Libera apenas telemetria e alinhamento em /starlink/ para dispositivos da LAN. Não permite alterar nenhuma configuração.')]), E('a', { id: 'ex-starlink-public-link', class: 'ex-text-link', href: '/starlink/', target: '_blank', rel: 'noopener noreferrer', hidden: !starlinkPublic.enabled }, [_t('Abrir painel somente leitura →')])]),
					E('div', { class: 'ex-device-switch-control' }, [E('strong', { id: 'ex-starlink-public-state', class: 'ex-device-switch-state' }, [starlinkPublic.enabled ? _t('LIGADO') : _t('DESLIGADO')]), E('label', { class: 'ex-switch' }, [starlinkPublicInput, E('span', { class: 'ex-switch-slider' })])])
				]),
				E('div', { class: 'ex-starlink-note' }, [
					E('strong', {}, [_t('Central de Antenas Starlink (Alinhamento 3D)')]),
					E('small', { class: 'ex-muted' }, [_t('Uma antena é consultada por vez através de uma rota temporária exclusiva para 192.168.100.1. Internet, mwan3 e Speedify permanecem inalterados.')]),
					luci && f.active ? E('a', { class: 'ex-text-link', href: L.url('admin/speedify'), target: '_blank', rel: 'noopener noreferrer' }, [_t('Abrir Central Starlink / Speedify →')]) : (luci ? E('small', { class: 'ex-muted' }, [_t('Ligue o BONDING REAL para iniciar a Central Starlink oficial.')]) : '')
				]),
				this.renderStarlinkTelemetrySection()
			])
		]);
		this._starlinkPanel = starlinkPanel;
		return starlinkPanel;
	},
	activateStarlinkPanel: function(wanName,panel){
		if(!panel||!panel.open)return;document.querySelectorAll('.ex-starlink-wan').forEach(function(other){if(other!==panel)other.open=false;});if(this.starlinkTelemetryActive&&this.starlinkTelemetryWan!==wanName)this.stopStarlinkAlignment();
	},
	toggleStarlinkPublic: function(input){
		const desired=!!input.checked;input.disabled=true;
		return fs.exec('/usr/sbin/equipe-dashboard-control',['starlink-public-toggle',desired?'1':'0']).then(L.bind(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar o acesso sem login'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			const feature=(this.capabilities.features&&this.capabilities.features.starlink_public)||{};
			feature.enabled=desired;
			if(this.capabilities.features)this.capabilities.features.starlink_public=feature;
			const state=document.getElementById('ex-starlink-public-state'),link=document.getElementById('ex-starlink-public-link');
			if(state)state.textContent=desired?_t('LIGADO'):_t('DESLIGADO');
			if(link)link.hidden=!desired;
			ui.addNotification(null,E('p',{},[desired?_t('Página /starlink/ liberada somente para dispositivos da LAN.'):_t('Página /starlink/ bloqueada.')]));
		},this)).catch(function(e){input.checked=!desired;ui.addNotification(null,E('p',{},[e.message]),'danger');}).finally(function(){input.disabled=false;});
	},
	toggleStarlinkAlwaysShow: function(input){
		const desired = !!input.checked; input.disabled = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-always-show-toggle', desired ? '1' : '0']).then(L.bind(function(r){
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar visibilidade do painel Starlink'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			if (this.capabilities.features) this.capabilities.features.starlink_always_show = desired;
			if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features) {
				window._arkCapabilities.features.starlink_always_show = desired;
			}
			try { localStorage.setItem('ark_starlink_always_show', desired ? '1' : '0'); } catch(e){}
			const panel = document.getElementById('ex-starlink-global-panel');
			if (panel) {
				const isDetected = panel.classList.contains('detected') || panel.classList.contains('problem');
				panel.style.display = (isDetected || desired) ? '' : 'none';
			}
			const modalState = document.getElementById('ex-starlink-always-show-modal-state');
			if (modalState) {
				modalState.textContent = desired ? _t('LIGADO') : _t('DESLIGADO');
				modalState.className = 'ex-https-switch-state ' + (desired ? 'online' : 'standby');
			}
			const modalPanel = document.getElementById('ex-starlink-always-show-modal-panel') || (modalState && modalState.closest('.ex-https-panel'));
			if (modalPanel) modalPanel.classList.toggle('is-enabled', desired);

			const cardState = document.getElementById('ex-starlink-always-show-card-state');
			if (cardState) {
				cardState.textContent = desired ? _t('LIGADO') : _t('DESLIGADO');
				cardState.className = 'ex-https-switch-state ' + (desired ? 'online' : 'standby');
			}
			const cardPanel = document.getElementById('ex-starlink-always-show-card') || (cardState && cardState.closest('.ex-https-panel'));
			if (cardPanel) cardPanel.classList.toggle('is-enabled', desired);

			const cardInput = document.getElementById('ex-starlink-always-show-card-input');
			if (cardInput && cardInput !== input) cardInput.checked = desired;
			const modalInput = document.getElementById('ex-starlink-always-show-modal-input');
			if (modalInput && modalInput !== input) modalInput.checked = desired;
			ui.addNotification(null, E('p', {}, [desired ? _t('Painel Starlink fixado como visível no Visão Geral.') : _t('Painel Starlink voltará a ser exibido apenas quando uma antena física for detectada.')]), 'info');
		}, this)).catch(function(e){
			input.checked = !desired;
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		}).finally(function(){ input.disabled = false; });
	},
	saveStarlinkTelemetrySettings: function(params, btn){
		if (btn) { btn.disabled = true; btn.textContent = _t('Salvando…'); }
		const args = ['starlink-telemetry-config-set'];
		Object.keys(params).forEach(function(k){
			args.push(k + '=' + params[k]);
		});
		return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(L.bind(function(r){
			if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar configurações'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			const isTelActive = (params.enabled === '1' || params.enabled === 1 || params.enabled === true);
			const isEmailActive = (params.email_enabled === '1' || params.email_enabled === 1 || params.email_enabled === true);
			const isAttachCsv = (params.attach_csv === '1' || params.attach_csv === 1 || params.attach_csv === true);
			const isPurgeBoot = (params.purge_boot_email === '1' || params.purge_boot_email === 1 || params.purge_boot_email === true);
			const isAlwaysShow = (params.always_show === '1' || params.always_show === 1 || params.always_show === true);
			// SL-01: Nunca armazenar segredos (resend_api_key / smtp_pass) em memoria global / window._arkCapabilities
			const normalized = Object.assign({}, params, {
				enabled: isTelActive,
				email_enabled: isEmailActive,
				attach_csv: isAttachCsv,
				purge_boot_email: isPurgeBoot,
				always_show: isAlwaysShow,
				email_interval: (params.email_interval !== undefined && params.email_interval !== null && params.email_interval !== '') ? String(params.email_interval) : '24'
			});
			if (params.resend_api_key !== undefined) {
				normalized.resend_api_key_configured = (params.resend_api_key !== '' && params.resend_api_key !== '__CLEAR__');
			}
			if (params.smtp_pass !== undefined) {
				normalized.smtp_pass_configured = (params.smtp_pass !== '' && params.smtp_pass !== '__CLEAR__');
			}
			delete normalized.resend_api_key;
			delete normalized.smtp_pass;

			if (this.capabilities && this.capabilities.features) {
				this.capabilities.features.starlink_telemetry = Object.assign(this.capabilities.features.starlink_telemetry || {}, normalized);
				delete this.capabilities.features.starlink_telemetry.resend_api_key;
				delete this.capabilities.features.starlink_telemetry.smtp_pass;
				this.capabilities.features.starlink_always_show = isAlwaysShow;
			}
			if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features) {
				window._arkCapabilities.features.starlink_telemetry = Object.assign(window._arkCapabilities.features.starlink_telemetry || {}, normalized);
				delete window._arkCapabilities.features.starlink_telemetry.resend_api_key;
				delete window._arkCapabilities.features.starlink_telemetry.smtp_pass;
				window._arkCapabilities.features.starlink_always_show = isAlwaysShow;
			}
			if (btn) {
				ui.addNotification(null, E('p', {}, [_t('Configurações de telemetria e e-mail salvas com sucesso!')]), 'info');
			}
			this.updateStarlinkTelemetryStatusBadge();
			return true;
		}, this)).catch(function(e){
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
			return false;
		}).finally(function(){
			if (btn) { btn.disabled = false; btn.textContent = _t('💾 Salvar Configurações'); }
		});
	},
	triggerStarlinkTestEmail: function(btn){
		if (btn) { btn.disabled = true; btn.textContent = _t('✉️ Disparando e-mail de teste…'); }
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry-send-test']).then(L.bind(function(r){
			if (r && r.code) {
				let errRes = {};
				try { errRes = JSON.parse(r.stdout || '{}'); } catch(e){}
				const rawErr = (errRes.message || r.stderr || r.stdout || '').trim(); throw new Error(rawErr ? _t(rawErr) : _t('Falha ao iniciar envio de e-mail de teste.'));
			}
			let res = {};
			try { res = JSON.parse((r && r.stdout) || '{}'); } catch(e){}
			// Se já respondeu finalizado (modo síncrono/erro imediato)
			if (res.success !== undefined) {
				if (res.success) {
					ui.addNotification(null, E('p', {}, [res.message ? _t(res.message) : _t('Relatório executivo enviado com sucesso por e-mail!')]), 'info');
				} else {
					ui.addNotification(null, E('p', {}, [res.message ? _t(res.message) : (res.output ? _t(res.output) : _t('Falha ao enviar e-mail. Verifique a chave Resend API e conexão.'))]), 'danger');
				}
				if (btn) { btn.disabled = false; btn.textContent = _t('✉️ Disparar E-mail de Teste Agora'); }
				return;
			}
			if (!res.started) {
				throw new Error(res.message ? _t(res.message) : _t('Resposta inesperada ao iniciar envio de e-mail de teste.'));
			}
			// Processo disparado em segundo plano: efetua polling reativo correlacionado por run_id
			this.pollStarlinkTestEmail(btn, 0, res.run_id || '');
		}, this)).catch(L.bind(function(e){
			ui.addNotification(null, E('p', {}, [_t('Erro ao disparar e-mail: %s').replace('%s', _t(e.message))]), 'danger');
			if (btn) { btn.disabled = false; btn.textContent = _t('✉️ Disparar E-mail de Teste Agora'); }
		}, this));
	},
	pollStarlinkTestEmail: function(btn, attempt, runId){
		if (attempt > 30) { // 30 * 1.5s = 45s máx de espera
			ui.addNotification(null, E('p', {}, [_t('O envio está demorando mais do que o esperado e continua rodando em segundo plano no roteador. Verifique o log do sistema (logread -t starlink-mailer).')]), 'warning');
			if (btn) { btn.disabled = false; btn.textContent = _t('✉️ Disparar E-mail de Teste Agora'); }
			return;
		}
		if (btn) {
			const elapsed = Math.round((attempt + 1) * 1.5);
			btn.textContent = _t('✉️ Transmitindo e-mail (%ss)…').replace('%s', elapsed);
		}
		window.setTimeout(L.bind(function(){
			fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry-test-status']).then(L.bind(function(r){
				let st = {};
				try { st = JSON.parse((r && r.stdout) || '{}'); } catch(e){}
				if (runId && st.run_id && st.run_id !== runId) {
					this.pollStarlinkTestEmail(btn, attempt + 1, runId);
					return;
				}
				if (st.status === 'done') {
					if (st.success) {
						ui.addNotification(null, E('p', {}, [st.message ? _t(st.message) : _t('Relatório executivo enviado com sucesso por e-mail!')]), 'info');
					} else {
						ui.addNotification(null, E('p', {}, [(st.message ? _t(st.message) : _t('Falha ao enviar e-mail')) + (st.output ? ': ' + _t(st.output) : '')]), 'danger');
					}
					if (btn) { btn.disabled = false; btn.textContent = _t('✉️ Disparar E-mail de Teste Agora'); }
					return;
				}
				this.pollStarlinkTestEmail(btn, attempt + 1, runId);
			}, this)).catch(L.bind(function(){
				this.pollStarlinkTestEmail(btn, attempt + 1, runId);
			}, this));
		}, this), 1500);
	},
	flushStarlinkTelemetryRam: function(btn){
		if (btn) { btn.disabled = true; btn.textContent = _t('Compactando…'); }
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry-flush']).then(function(r){
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao descarregar RAM'));
			ui.addNotification(null, E('p', {}, [_t('Amostras em RAM sincronizadas e compactadas na Flash com sucesso!')]), 'info');
		}).catch(function(e){
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		}).finally(function(){
			if (btn) { btn.disabled = false; btn.textContent = _t('⚡ Sincronizar RAM para Flash'); }
		});
	},
	updateStarlinkTelemetryStatusBadge: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry-status']).then(function(r){
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e){}
			const badge = document.getElementById('ex-starlink-telemetry-status-badge');
			if (badge) {
				if (st.enabled && st.running) {
					badge.className = 'ex-pill online';
					badge.textContent = _t('COLETANDO (%sh salvas)').replace('%s', st.hours_saved || 0);
				} else if (st.enabled) {
					badge.className = 'ex-pill standby';
					badge.textContent = _t('ATIVO / AGUARDANDO');
				} else {
					badge.className = 'ex-pill offline';
					badge.textContent = _t('DESATIVADO');
				}
			}
			const flashInfo = document.getElementById('ex-starlink-telemetry-flash-info');
			if (flashInfo && st.flash_bytes !== undefined) {
				const kb = Math.round(st.flash_bytes / 1024);
				flashInfo.textContent = _t('Histórico: %sh compactadas na Flash (~%s)').replace('%s', st.hours_saved || 0).replace('%s', kb < 1024 ? kb + ' KB' : (kb / 1024).toFixed(1) + ' MB');
			}
		}).catch(function(){});
	},
	renderStarlinkTelemetrySection: function(){
		const telData = (this.capabilities.features && this.capabilities.features.starlink_telemetry) || {};
		const uciTelAlwaysShow = (this.capabilities && this.capabilities.features && this.capabilities.features.starlink_always_show !== undefined)
			? (this.capabilities.features.starlink_always_show === 1 || this.capabilities.features.starlink_always_show === true || this.capabilities.features.starlink_always_show === '1')
			: null;
		const telAlwaysShow = (uciTelAlwaysShow !== null) ? uciTelAlwaysShow : (typeof localStorage !== 'undefined' && localStorage.getItem('ark_starlink_always_show') === '1');
		const telEnabled = !!telData.enabled;
		const sampleMode = telData.sample_mode || 'auto';
		const maxHistoryHours = String(telData.max_history_hours || 25);
		const purgeBootEmail = (telData.purge_boot_email !== false && telData.purge_boot_email !== '0');
		const emailEnabled = !!telData.email_enabled;
		const provider = telData.provider || 'resend';
		const resendApiKeyConfigured = !!telData.resend_api_key_configured;
		const emailTo = telData.email_to || '';
		const emailFrom = telData.email_from || 'onboarding@resend.dev';
		const attachCsv = (telData.attach_csv !== false && telData.attach_csv !== '0');
		const smtpServer = telData.smtp_server || 'smtp.gmail.com';
		const smtpPort = telData.smtp_port || '587';
		const smtpTls = (telData.smtp_tls !== false && telData.smtp_tls !== '0');
		const smtpUser = telData.smtp_user || '';
		const smtpPassConfigured = !!telData.smtp_pass_configured;
		const emailInterval = (telData.email_interval !== undefined && telData.email_interval !== null && telData.email_interval !== '') ? String(telData.email_interval) : '24';

		const statusBadge = E('span', { id: 'ex-starlink-telemetry-status-badge', class: 'ex-pill ' + (telEnabled ? 'online' : 'offline') }, [telEnabled ? _t('ATIVO') : _t('DESLIGADO')]);
		const flashInfo = E('small', { id: 'ex-starlink-telemetry-flash-info', class: 'ex-muted', style: 'font-size: 12px; display: block; margin-top: 2px;' }, [_t('Histórico: consultando…')]);

		// 1. Always Show Toggle Card
		const alwaysShowCardState = E('span', {
			id: 'ex-starlink-always-show-card-state',
			class: 'ex-https-switch-state ' + (telAlwaysShow ? 'online' : 'standby')
		}, [telAlwaysShow ? _t('LIGADO') : _t('DESLIGADO')]);

		const alwaysShowInput = E('input', {
			id: 'ex-starlink-always-show-card-input',
			type: 'checkbox',
			'aria-label': _t('Sempre exibir painel Starlink'),
			change: L.bind(function(ev) {
				this.toggleStarlinkAlwaysShow(ev.currentTarget);
			}, this)
		});
		alwaysShowInput.checked = telAlwaysShow;

		const alwaysShowCard = E('div', {
			id: 'ex-starlink-always-show-card',
			class: 'ex-https-panel' + (telAlwaysShow ? ' is-enabled' : ''),
			style: 'margin: 0; padding: 10px 14px; border-radius: 10px;'
		}, [
			E('div', { class: 'ex-https-toggle-row' }, [
				E('div', {}, [
					E('strong', { style: 'display: block; font-size: 13.5px; margin-bottom: 2px;' }, [_t('Sempre exibir painel Starlink')]),
					E('small', { class: 'ex-muted' }, [_t('Mantém este painel e as ferramentas Starlink visíveis no Visão Geral mesmo sem antena física detectada na WAN.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					alwaysShowCardState,
					E('label', { class: 'ex-switch' }, [alwaysShowInput, E('span', { class: 'ex-switch-slider' })])
				])
			])
		]);

		// 2. Master Toggle: Coleta de Telemetria (Amostras 1s em RAM)
		const masterSwitchState = E('span', {
			id: 'ex-starlink-master-switch-state',
			class: 'ex-https-switch-state ' + (telEnabled ? 'online' : 'standby')
		}, [telEnabled ? _t('ATIVO') : _t('DESLIGADO')]);

		const telEnabledInput = E('input', {
			id: 'ex-starlink-telemetry-master-input',
			type: 'checkbox',
			'aria-label': _t('Ativar registro e coleta de telemetria')
		});
		telEnabledInput.checked = telEnabled;

		const masterToggleCard = E('div', {
			id: 'ex-starlink-master-toggle-card',
			class: 'ex-https-panel' + (telEnabled ? ' is-enabled' : ''),
			style: 'margin: 0; padding: 12px 14px; border-radius: 12px;'
		}, [
			E('div', { class: 'ex-https-toggle-row' }, [
				E('div', {}, [
					E('strong', { style: 'display: block; font-size: 14px; margin-bottom: 2px; color: ' + (telEnabled ? '#38bdf8' : 'inherit') + ';' }, [_t('⚡ Coleta de Telemetria (Amostras 1s em RAM)')]),
					E('small', { class: 'ex-muted' }, [_t('Grava métricas segundo a segundo na RAM (/tmp/starlink_telemetry) e compacta na Flash a cada 15 min. Protege a vida útil da memória.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					masterSwitchState,
					E('label', { class: 'ex-switch' }, [telEnabledInput, E('span', { class: 'ex-switch-slider' })])
				])
			])
		]);

		// Sub-options (derived from telemetry collection):
		const sampleModeSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; max-width: 320px; font-weight: 600;' }, [
			E('option', { value: 'auto' }, [_t('🛰️ Automático (antena real / probes WAN)')]),
			E('option', { value: 'simulate' }, [_t('🧪 Simulação (gerar dados Starlink para testes)')])
		]);
		sampleModeSelect.value = sampleMode;

		const maxHoursSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; max-width: 320px; font-weight: 600;' }, [
			E('option', { value: '25' }, [_t('25 horas (Padrão recomendado ~850 KB na flash)')]),
			E('option', { value: '12' }, [_t('12 horas (~400 KB na flash)')]),
			E('option', { value: '48' }, [_t('48 horas (~1.6 MB na flash)')]),
			E('option', { value: '72' }, [_t('72 horas (~2.4 MB na flash)')])
		]);
		maxHoursSelect.value = maxHistoryHours;

		const purgeBootState = E('span', {
			class: 'ex-https-switch-state ' + (purgeBootEmail ? 'online' : 'standby')
		}, [purgeBootEmail ? _t('ATIVO') : _t('DESLIGADO')]);

		const purgeBootInput = E('input', { type: 'checkbox', 'aria-label': _t('Enviar por e-mail antes de apagar log') });
		purgeBootInput.checked = purgeBootEmail;
		purgeBootInput.addEventListener('change', function() {
			purgeBootState.textContent = purgeBootInput.checked ? _t('ATIVO') : _t('DESLIGADO');
			purgeBootState.className = 'ex-https-switch-state ' + (purgeBootInput.checked ? 'online' : 'standby');
		});

		const purgeBootRow = E('div', { class: 'ex-https-toggle-row', style: 'padding: 8px 10px; background: rgba(127,127,127,0.06); border-radius: 8px;' }, [
			E('div', {}, [
				E('strong', { style: 'display:block; font-size:13px;' }, [_t('Enviar por e-mail antes de apagar log antigo')]),
				E('small', { class: 'ex-muted' }, [_t('Se o roteador ficar desligado por dias ou o histórico exceder o prazo, aguarda conexão e envia os logs por e-mail antes de descartar.')])
			]),
			E('div', { class: 'ex-https-switch-wrap' }, [
				purgeBootState,
				E('label', { class: 'ex-switch' }, [purgeBootInput, E('span', { class: 'ex-switch-slider' })])
			])
		]);

		// Email settings section
		const emailSwitchState = E('span', {
			class: 'ex-https-switch-state ' + (emailEnabled ? 'online' : 'standby')
		}, [emailEnabled ? _t('ATIVO') : _t('DESLIGADO')]);

		const emailEnabledInput = E('input', { type: 'checkbox', 'aria-label': _t('Enviar logs por e-mail') });
		emailEnabledInput.checked = emailEnabled;

		const providerSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; max-width: 320px; font-weight: 600;' }, [
			E('option', { value: 'resend' }, [_t('🚀 API Resend (Gratuito, Sem Senha)')]),
			E('option', { value: 'smtp' }, [_t('✉️ SMTP Tradicional (msmtp)')])
		]);
		providerSelect.value = provider;

		const apiKeyInput = E('input', { class: 'cbi-input-text', type: 'password', value: '', placeholder: resendApiKeyConfigured ? _t('Chave salva (deixe vazio para manter)') : 're_xxxxxxxxx', style: 'width: 100%; max-width: 280px; font-family: monospace; font-size: 13px;' });
		const toggleApiKeyBtn = E('button', { class: 'ex-mini-button', type: 'button', style: 'margin-left: 8px;' }, [_t('Ver')]);
		toggleApiKeyBtn.addEventListener('click', function() {
			if (apiKeyInput.type === 'password') {
				apiKeyInput.type = 'text';
				toggleApiKeyBtn.textContent = _t('Ocultar');
			} else {
				apiKeyInput.type = 'password';
				toggleApiKeyBtn.textContent = _t('Ver');
			}
		});

		const emailToInput = E('input', { class: 'cbi-input-text', type: 'text', value: emailTo, placeholder: 'seu-email@gmail.com', style: 'width: 100%; max-width: 320px;' });
		const emailFromInput = E('input', { class: 'cbi-input-text', type: 'text', value: emailFrom, placeholder: 'onboarding@resend.dev', style: 'width: 100%; max-width: 320px;' });

		const attachCsvState = E('span', {
			class: 'ex-https-switch-state ' + (attachCsv ? 'online' : 'standby')
		}, [attachCsv ? _t('ATIVO') : _t('DESLIGADO')]);

		const attachCsvInput = E('input', { type: 'checkbox', 'aria-label': _t('Anexar planilha .csv.gz') });
		attachCsvInput.checked = attachCsv;
		attachCsvInput.addEventListener('change', function() {
			attachCsvState.textContent = attachCsvInput.checked ? _t('ATIVO') : _t('DESLIGADO');
			attachCsvState.className = 'ex-https-switch-state ' + (attachCsvInput.checked ? 'online' : 'standby');
		});

		// SMTP specific inputs
		const smtpServerInput = E('input', { class: 'cbi-input-text', type: 'text', value: smtpServer, placeholder: 'smtp.gmail.com', style: 'width: 100%; max-width: 320px;' });
		const smtpPortInput = E('input', { class: 'cbi-input-text', type: 'number', value: smtpPort, placeholder: '587', style: 'width: 100%; max-width: 100px;' });
		const smtpUserInput = E('input', { class: 'cbi-input-text', type: 'text', value: smtpUser, placeholder: 'seu-email@gmail.com', style: 'width: 100%; max-width: 320px;' });
		const smtpPassInput = E('input', { class: 'cbi-input-text', type: 'password', value: '', placeholder: smtpPassConfigured ? _t('Senha salva (deixe vazio para manter)') : _t('Senha de app (16 dígitos)'), style: 'width: 100%; max-width: 280px; font-family: monospace; font-size: 13px;' });
		const toggleSmtpPassBtn = E('button', { class: 'ex-mini-button', type: 'button', style: 'margin-left: 8px;' }, [_t('Ver')]);
		toggleSmtpPassBtn.addEventListener('click', function() {
			if (smtpPassInput.type === 'password') {
				smtpPassInput.type = 'text';
				toggleSmtpPassBtn.textContent = _t('Ocultar');
			} else {
				smtpPassInput.type = 'password';
				toggleSmtpPassBtn.textContent = _t('Ver');
			}
		});

		const smtpTlsState = E('span', { class: 'ex-https-switch-state ' + (smtpTls ? 'online' : 'standby') }, [smtpTls ? _t('ATIVO') : _t('DESLIGADO')]);
		const smtpTlsInput = E('input', { type: 'checkbox', 'aria-label': _t('Conexão Segura TLS') });
		smtpTlsInput.checked = smtpTls;
		smtpTlsInput.addEventListener('change', function() {
			smtpTlsState.textContent = smtpTlsInput.checked ? _t('ATIVO') : _t('DESLIGADO');
			smtpTlsState.className = 'ex-https-switch-state ' + (smtpTlsInput.checked ? 'online' : 'standby');
		});

		const intervalSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; max-width: 320px; font-weight: 600;' }, [
			E('option', { value: '24' }, [_t('A cada 24 horas (Relatório Diário)')]),
			E('option', { value: '12' }, [_t('A cada 12 horas')]),
			E('option', { value: '6' }, [_t('A cada 6 horas')]),
			E('option', { value: '0' }, [_t('Desativado (Apenas manual ou pós-boot)')])
		]);
		intervalSelect.value = emailInterval;

		const smtpFieldsContainer = E('div', { id: 'ex-starlink-smtp-rows', style: (provider === 'smtp') ? 'display:grid; gap:10px;' : 'display:none; gap:10px;' }, [
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Servidor SMTP (Host)')]),
					E('small', { class: 'ex-muted' }, [_t('Ex: smtp.gmail.com, smtp.office365.com, etc.')])
				]),
				smtpServerInput
			]),
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Porta SMTP')]),
					E('small', { class: 'ex-muted' }, [_t('587 para STARTTLS (recomendado) ou 465 para SSL/TLS direto.')])
				]),
				smtpPortInput
			]),
			E('div', { class: 'ex-https-toggle-row', style: 'padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Criptografia TLS (STARTTLS)')]),
					E('small', { class: 'ex-muted' }, [_t('Conexão segura obrigatória para Gmail, Outlook e provedores modernos.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					smtpTlsState,
					E('label', { class: 'ex-switch' }, [smtpTlsInput, E('span', { class: 'ex-switch-slider' })])
				])
			]),
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Usuário / E-mail de Login SMTP')]),
					E('small', { class: 'ex-muted' }, [_t('Seu endereço completo de e-mail da conta de envio.')])
				]),
				smtpUserInput
			]),
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Senha de Aplicativo (SMTP Password)')]),
					E('small', { class: 'ex-muted' }, [_t('No Gmail/Outlook, gere uma "Senha de App" de 16 caracteres nas configurações de segurança.')])
				]),
				E('div', { style: 'display:flex; align-items:center;' }, [smtpPassInput, toggleSmtpPassBtn])
			])
		]);

		const emailFieldsContainer = E('div', { id: 'ex-starlink-email-fields', style: emailEnabled ? 'display:grid; gap:10px; margin-top:10px;' : 'display:none; gap:10px; margin-top:10px;' }, [
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Provedor de E-mail')]),
					E('small', { class: 'ex-muted' }, [_t('API REST Resend (sem necessidade de senhas) ou SMTP tradicional.')])
				]),
				providerSelect
			]),
			E('div', { id: 'ex-starlink-resend-key-row', style: (provider === 'resend') ? 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' : 'display:none; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Chave da API Resend (Token)')]),
					E('small', { class: 'ex-muted' }, [_t('Chave gerada no resend.com (ex: re_xxxxxxxxx). Risco zero para suas contas pessoais.')])
				]),
				E('div', { style: 'display:flex; align-items:center;' }, [apiKeyInput, toggleApiKeyBtn])
			]),
			smtpFieldsContainer,
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Intervalo de Envio Automático')]),
					E('small', { class: 'ex-muted' }, [_t('Frequência com que o relatório consolidado das últimas horas será enviado.')])
				]),
				intervalSelect
			]),
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('E-mail de Destino (Para)')]),
					E('small', { class: 'ex-muted' }, [_t('Endereço que receberá o relatório executivo com os anexos.')])
				]),
				emailToInput
			]),
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Remetente do E-mail (De)')]),
					E('small', { class: 'ex-muted' }, [_t('Padrão de testes: onboarding@resend.dev ou seu usuário SMTP.')])
				]),
				emailFromInput
			]),
			E('div', { class: 'ex-https-toggle-row', style: 'padding:10px 12px; background:rgba(0,0,0,0.18); border-radius:10px;' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13px;' }, [_t('Anexar Planilha (.csv.gz)')]),
					E('small', { class: 'ex-muted' }, [_t('Inclui arquivo compactado segundo a segundo com todos os dados da viagem.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					attachCsvState,
					E('label', { class: 'ex-switch' }, [attachCsvInput, E('span', { class: 'ex-switch-slider' })])
				])
			])
		]);

		const emailPanel = E('div', {
			id: 'ex-starlink-email-panel',
			class: 'ex-https-panel' + (emailEnabled ? ' is-enabled' : ''),
			style: 'margin: 0; padding: 12px; border-radius: 10px;'
		}, [
			E('div', { class: 'ex-https-toggle-row' }, [
				E('div', {}, [
					E('strong', { style: 'display:block; font-size:13.5px;' }, [_t('Enviar relatórios e logs por e-mail')]),
					E('small', { class: 'ex-muted' }, [_t('Dispara relatórios executivos consolidados com tabela formatada e planilha compactada (.csv.gz) em anexo.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					emailSwitchState,
					E('label', { class: 'ex-switch' }, [emailEnabledInput, E('span', { class: 'ex-switch-slider' })])
				])
			]),
			emailFieldsContainer
		]);

		const collectParams = function() {
			const params = {
				always_show: alwaysShowInput.checked ? '1' : '0',
				enabled: telEnabledInput.checked ? '1' : '0',
				sample_mode: sampleModeSelect.value,
				max_history_hours: maxHoursSelect.value,
				purge_boot_email: purgeBootInput.checked ? '1' : '0',
				email_enabled: emailEnabledInput.checked ? '1' : '0',
				provider: providerSelect.value,
				email_to: emailToInput.value.trim(),
				email_from: emailFromInput.value.trim(),
				attach_csv: attachCsvInput.checked ? '1' : '0',
				smtp_server: smtpServerInput.value.trim(),
				smtp_port: smtpPortInput.value.trim(),
				smtp_tls: smtpTlsInput.checked ? '1' : '0',
				smtp_user: smtpUserInput.value.trim(),
				email_interval: intervalSelect.value
			};
			const newApiKey = apiKeyInput.value.trim();
			const newSmtpPass = smtpPassInput.value.trim();
			if (newApiKey) params.resend_api_key = newApiKey;
			if (newSmtpPass) params.smtp_pass = newSmtpPass;
			return params;
		};

		const clearSecretInputsOnSuccess = function(params) {
			if (params.resend_api_key) {
				apiKeyInput.value = '';
				apiKeyInput.type = 'password';
				toggleApiKeyBtn.textContent = _t('Ver');
				apiKeyInput.placeholder = _t('Chave salva (deixe vazio para manter)');
			}
			if (params.smtp_pass) {
				smtpPassInput.value = '';
				smtpPassInput.type = 'password';
				toggleSmtpPassBtn.textContent = _t('Ver');
				smtpPassInput.placeholder = _t('Senha salva (deixe vazio para manter)');
			}
		};

		emailEnabledInput.addEventListener('change', L.bind(function() {
			const isEmailActive = emailEnabledInput.checked;
			emailEnabledInput.disabled = true;
			emailFieldsContainer.style.display = isEmailActive ? 'grid' : 'none';
			emailSwitchState.textContent = isEmailActive ? _t('ATIVO') : _t('DESLIGADO');
			emailSwitchState.className = 'ex-https-switch-state ' + (isEmailActive ? 'online' : 'standby');
			emailPanel.classList.toggle('is-enabled', isEmailActive);
			const params = collectParams();
			this.saveStarlinkTelemetrySettings(params).then(function(ok) {
				if (ok === true) {
					clearSecretInputsOnSuccess(params);
				} else {
					const prev = !isEmailActive;
					emailEnabledInput.checked = prev;
					emailFieldsContainer.style.display = prev ? 'grid' : 'none';
					emailSwitchState.textContent = prev ? _t('ATIVO') : _t('DESLIGADO');
					emailSwitchState.className = 'ex-https-switch-state ' + (prev ? 'online' : 'standby');
					emailPanel.classList.toggle('is-enabled', prev);
				}
			}).finally(function() {
				emailEnabledInput.disabled = false;
			});
		}, this));

		providerSelect.addEventListener('change', function() {
			const isResend = providerSelect.value === 'resend';
			const resendRow = document.getElementById('ex-starlink-resend-key-row');
			const smtpRows = document.getElementById('ex-starlink-smtp-rows');
			if (resendRow) resendRow.style.display = isResend ? 'flex' : 'none';
			if (smtpRows) smtpRows.style.display = isResend ? 'none' : 'grid';
		});

		// Action buttons
		const saveBtn = E('button', {
			class: 'ex-hero-feature-button',
			type: 'button',
			style: 'padding: 8px 18px !important; background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important; font-weight: 750 !important; cursor: pointer;'
		}, [_t('💾 Salvar Configurações')]);

		saveBtn.addEventListener('click', L.bind(function() {
			const params = collectParams();
			this.saveStarlinkTelemetrySettings(params, saveBtn).then(function(ok) {
				if (ok === true) clearSecretInputsOnSuccess(params);
			});
		}, this));

		const saveBtnTop = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 5px 12px; background: #0284c7; border-color: #38bdf8; color: #fff; font-weight: 700; cursor: pointer;'
		}, [_t('💾 Salvar Configurações')]);

		saveBtnTop.addEventListener('click', L.bind(function() {
			const params = collectParams();
			this.saveStarlinkTelemetrySettings(params, saveBtnTop).then(function(ok) {
				if (ok === true) clearSecretInputsOnSuccess(params);
			});
		}, this));

		const testEmailBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 8px 14px; font-weight: 700; border-color: rgba(56, 189, 248, 0.4); color: #38bdf8;'
		}, [_t('✉️ Disparar E-mail de Teste Agora')]);

		testEmailBtn.addEventListener('click', L.bind(function() {
			this.triggerStarlinkTestEmail(testEmailBtn);
		}, this));

		const flushBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 8px 14px; font-weight: 700;'
		}, [_t('⚡ Sincronizar RAM para Flash')]);

		flushBtn.addEventListener('click', L.bind(function() {
			this.flushStarlinkTelemetryRam(flushBtn);
		}, this));

		// 3. Collapsible Details Container (Controlled strictly by Master Toggle)
		const detailsContainer = E('div', {
			id: 'ex-starlink-telemetry-details',
			style: telEnabled ? 'display:grid; gap:12px; margin-top:2px;' : 'display:none; gap:12px; margin-top:2px;'
		}, [
			E('div', { style: 'display:grid; gap:8px; padding:12px; background:rgba(127,127,127,0.05); border-radius:10px; border:1px solid rgba(127,127,127,0.12);' }, [
				E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:8px;' }, [
					E('strong', { style: 'font-size:12.5px; color:#38bdf8; text-transform:uppercase; letter-spacing:0.04em;' }, [_t('⏱️ Armazenamento e Retenção')]),
					saveBtnTop
				]),
				E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:8px 10px; background:rgba(127,127,127,0.06); border-radius:8px;' }, [
					E('div', {}, [
						E('strong', { style: 'display:block; font-size:13px;' }, [_t('Modo da Telemetria')]),
						E('small', { class: 'ex-muted' }, [_t('Escolha entre consultar antenas físicas reais ou simular comportamento Starlink com handovers para testes em bancada.')])
					]),
					sampleModeSelect
				]),
				E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px; padding:8px 10px; background:rgba(127,127,127,0.06); border-radius:8px;' }, [
					E('div', {}, [
						E('strong', { style: 'display:block; font-size:13px;' }, [_t('Prazo para guardar logs (Retenção na Flash)')]),
						E('small', { class: 'ex-muted' }, [_t('Tempo máximo de histórico preservado na memória interna do roteador.')])
					]),
					maxHoursSelect
				]),
				purgeBootRow
			]),
			emailPanel,
			E('div', { style: 'display:flex; align-items:center; justify-content:flex-end; flex-wrap:wrap; gap:10px; padding-top:8px; border-top:1px solid rgba(127,127,127,0.18);' }, [
				flushBtn,
				testEmailBtn,
				saveBtn
			])
		]);

		// Master Toggle behavior: expands/collapses details, uses dedicated toggle endpoint and rolls back on error
		const applyMasterUi = function(active, pending) {
			masterSwitchState.textContent = active ? _t('ATIVO') : _t('DESLIGADO');
			masterSwitchState.className = 'ex-https-switch-state ' + (active ? 'online' : 'standby');
			masterToggleCard.classList.toggle('is-enabled', active);
			const title = masterToggleCard.querySelector('strong');
			if (title) title.style.color = active ? '#38bdf8' : 'inherit';
			detailsContainer.style.display = active ? 'grid' : 'none';
			if (pending) {
				statusBadge.textContent = active ? _t('ATIVANDO…') : _t('DESATIVANDO…');
				statusBadge.className = 'ex-pill standby';
			} else {
				statusBadge.textContent = active ? _t('ATIVO') : _t('DESLIGADO');
				statusBadge.className = 'ex-pill ' + (active ? 'online' : 'offline');
			}
		};

		telEnabledInput.addEventListener('change', L.bind(function() {
			const active = telEnabledInput.checked;
			telEnabledInput.disabled = true;
			applyMasterUi(active, true);
			fs.exec('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry-toggle', active ? '1' : '0']).then(L.bind(function(r) {
				if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar coleta de telemetria'));
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				if (this.capabilities && this.capabilities.features) {
					this.capabilities.features.starlink_telemetry = Object.assign(this.capabilities.features.starlink_telemetry || {}, { enabled: active });
				}
				if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features) {
					window._arkCapabilities.features.starlink_telemetry = Object.assign(window._arkCapabilities.features.starlink_telemetry || {}, { enabled: active });
				}
				this.updateStarlinkTelemetryStatusBadge();
			}, this)).catch(function(e) {
				const prev = !active;
				telEnabledInput.checked = prev;
				applyMasterUi(prev, false);
				ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
			}).finally(function() {
				telEnabledInput.disabled = false;
			});
		}, this));

		window.setTimeout(L.bind(this.updateStarlinkTelemetryStatusBadge, this), 100);

		return E('div', {
			class: 'ex-starlink-telemetry-config',
			style: 'margin-top: 14px; padding: 16px; background: rgba(15, 23, 42, 0.55); border-radius: 14px; border: 1px solid rgba(56, 189, 248, 0.22); display: grid; gap: 12px;'
		}, [
			E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:8px; border-bottom: 1px solid rgba(127,127,127,0.18); padding-bottom: 10px;' }, [
				E('div', {}, [
					E('strong', { style: 'font-size: 1rem; color: #38bdf8; display:flex; align-items:center; gap:6px;' }, [
						_t('📡 Telemetria, Logs e Envio por E-mail')
					]),
					flashInfo
				]),
				statusBadge
			]),
			alwaysShowCard,
			masterToggleCard,
			detailsContainer
		]);
	},
	stopStarlinkAlignment: function(){
		const oldWan=this.starlinkTelemetryWan, oldId=portDomId(oldWan||'wan');this.starlinkTelemetryActive=false;this.starlinkTelemetryWan=null;if(this.starlinkTelemetryTimer)window.clearTimeout(this.starlinkTelemetryTimer);if(this.starlinkTelemetryStopTimer)window.clearTimeout(this.starlinkTelemetryStopTimer);this.starlinkTelemetryTimer=null;this.starlinkTelemetryStopTimer=null;const b=document.getElementById('ex-starlink-live-'+oldId);if(b)b.textContent=_t('Ajuste ao vivo (1 s)');
	},
	startStarlinkAlignment: function(wanName){
		wanName=String(wanName||'wan');this.stopStarlinkAlignment();this.starlinkTelemetryActive=true;this.starlinkTelemetryWan=wanName;if(!this._starlinkVisibilityBound){this._starlinkVisibilityBound=true;document.addEventListener('visibilitychange',L.bind(function(){if(document.hidden)this.stopStarlinkAlignment();},this));window.addEventListener('pagehide',L.bind(this.stopStarlinkAlignment,this));}const b=document.getElementById('ex-starlink-live-'+portDomId(wanName));if(b)b.textContent=_t('Finalizar ajuste');this.starlinkTelemetryStopTimer=window.setTimeout(L.bind(this.stopStarlinkAlignment,this),300000);this.readStarlinkTelemetry(wanName);
	},
	finishStarlinkAndNext: function(wanName){
		wanName=String(wanName||this.starlinkTelemetryWan||'wan');this.stopStarlinkAlignment();const current=document.getElementById('ex-starlink-wan-'+portDomId(wanName));if(current)current.open=false;const order=this.starlinkWanOrder||[],index=order.indexOf(wanName);let next=null;for(let offset=1;offset<=order.length;offset++){const candidate=order[(Math.max(index,0)+offset)%order.length],result=this.starlinkResults[candidate];if(candidate!==wanName&&(!result||!result.aligned)){next=candidate;break;}}if(next){const panel=document.getElementById('ex-starlink-wan-'+portDomId(next));if(panel)panel.open=true;this.startStarlinkAlignment(next);}else ui.addNotification(null,E('p',{},[_t('Todas as antenas detectadas foram verificadas.')]));
	},
	readStarlinkTelemetry: function(wanName){
		wanName=String(wanName||this.starlinkTelemetryWan||'wan');const wanId=portDomId(wanName),box=document.getElementById('ex-starlink-telemetry-'+wanId);
		if(box && !this.starlinkTelemetryActive)box.textContent=_t('Consultando a antena…');
		return fs.exec('/usr/sbin/equipe-dashboard-control',['starlink-telemetry',wanName]).then(L.bind(function(r){
			if(!r || typeof r !== 'object')throw new Error(_t('A antena não respondeu'));
			if(r.code)throw new Error((r.stderr||'').trim()?_t((r.stderr||'').trim()):_t('A antena não respondeu'));
			let d={};try{if(r.stdout)d=JSON.parse(r.stdout);else d=(r.telemetry)||r||{};}catch(e){throw new Error(_t('Resposta de telemetria inválida'));}
			if(!d || typeof d !== 'object' || (d.state === undefined && d.bore_azimuth_deg === undefined && d.elevation_deg === undefined)){
				throw new Error(_t('Telemetria Starlink incompleta ou antena inacessível'));
			}
			this._starlinkLiveErrors = 0;
			const azTolerance=10, elTolerance=8, pct=(Number(d.fraction_obstructed||0)*100).toFixed(1), down=(Number(d.downlink_bps||0)/1000000).toFixed(1), up=(Number(d.uplink_bps||0)/1000000).toFixed(1), azValue=Number(d.bore_azimuth_deg||0), azTargetValue=Number(d.desired_azimuth_deg||0), elValue=Number(d.elevation_deg||0), elTargetValue=Number(d.desired_elevation_deg||0), az=(((azValue%360)+360)%360).toFixed(1), azTarget=(((azTargetValue%360)+360)%360).toFixed(1), el=elValue.toFixed(1), elTarget=elTargetValue.toFixed(1), tilt=Number(d.tilt_angle_deg||0).toFixed(1), attitude=String(d.attitude||'—').replace(/_/g,' '), azDiff=Math.abs(((azValue-azTargetValue+540)%360)-180), elDiff=Math.abs(elValue-elTargetValue), alignmentHint=(azDiff<=azTolerance&&elDiff<=elTolerance)?_t('ALINHADA • dentro da margem'):_t('AJUSTE RECOMENDADO');
			if(box)box.innerHTML=arkEscapeHtml(_t('Obstrução'))+' <strong>'+arkEscapeHtml(pct)+'%</strong>  •  '+arkEscapeHtml(_t('Latência'))+' <strong>'+arkEscapeHtml(Number(d.latency_ms||0).toFixed(0))+' ms</strong>  •  ↓ '+arkEscapeHtml(down)+' Mbps  •  ↑ '+arkEscapeHtml(up)+' Mbps  •  GPS '+arkEscapeHtml(Number(d.gps_sats||0))+' '+arkEscapeHtml(_t('satélites'))+'  •  '+arkEscapeHtml(_t('Atitude'))+' <strong>'+arkEscapeHtml(attitude)+'</strong>  •  <strong>'+arkEscapeHtml(alignmentHint)+'</strong>  •  '+arkEscapeHtml(_t('Azimute'))+' '+arkEscapeHtml(az)+'° ('+arkEscapeHtml(_t('alvo'))+' '+arkEscapeHtml(azTarget)+'°)  •  '+arkEscapeHtml(_t('Elevação'))+' '+arkEscapeHtml(el)+'° ('+arkEscapeHtml(_t('alvo'))+' '+arkEscapeHtml(elTarget)+'°)  •  '+arkEscapeHtml(_t('Inclinação'))+' '+arkEscapeHtml(tilt)+'°  •  Firmware '+arkEscapeHtml(d.software||'—');
			const orientation=document.getElementById('ex-starlink-orientation-'+wanId);
			if(orientation){
				const norm=function(v){return ((v%360)+360)%360;}, current=norm(azValue), target=norm(azTargetValue), turn=((target-current+540)%360)-180, turnDeg=Math.round(Math.abs(turn)), verticalDeg=Math.round(elDiff), horizontalOk=azDiff<=azTolerance, verticalOk=elDiff<=elTolerance, allOk=horizontalOk&&verticalOk;
				const sector=function(cx,cy,r,centerDeg,spanDeg){const rad=Math.PI/180,start=(centerDeg-spanDeg/2)*rad,end=(centerDeg+spanDeg/2)*rad,x1=cx+r*Math.cos(start),y1=cy+r*Math.sin(start),x2=cx+r*Math.cos(end),y2=cy+r*Math.sin(end);return 'M'+cx+','+cy+' L'+x1.toFixed(2)+','+y1.toFixed(2)+' A'+r+','+r+' 0 '+(spanDeg>180?1:0)+' 1 '+x2.toFixed(2)+','+y2.toFixed(2)+' Z';};
				let rotationDots='',tiltDots='';for(let i=0;i<72;i++){const pos=i%18;if(pos!==0&&pos!==1&&pos!==17){const a=(i*5-90)*Math.PI/180;rotationDots+='<circle cx="'+(100+78*Math.cos(a)).toFixed(2)+'" cy="'+(100+78*Math.sin(a)).toFixed(2)+'" r="1.4"/>';}}for(let i=0;i<=18;i++){const a=i*5*Math.PI/180;tiltDots+='<circle cx="'+(34+132*Math.cos(a)).toFixed(2)+'" cy="'+(166-132*Math.sin(a)).toFixed(2)+'" r="1.4"/>';}
				const direction=horizontalOk?_t('Dentro da faixa — não gire'):(turn>0?_t('Gire a base para a DIREITA'):_t('Gire a base para a ESQUERDA')), vertical=verticalOk?_t('Dentro da faixa — não incline'):(elValue>elTargetValue?_t('ABAIXE a borda da frente'):_t('LEVANTE a borda da frente')), finish=allOk?_t('Tudo certo: alinhamento dentro da margem aceita pelo aplicativo'):_t('Ajuste somente o mostrador vermelho e consulte novamente');
				const azRangeTxt = _t('Atual %s° • faixa aceita %s° a %s°').replace('%s', az).replace('%s', norm(target-azTolerance).toFixed(0)).replace('%s', norm(target+azTolerance).toFixed(0));
				const elRangeTxt = _t('Atual %s° • faixa aceita %s° a %s°').replace('%s', el).replace('%s', Math.max(0,elTargetValue-elTolerance).toFixed(0)).replace('%s', Math.min(90,elTargetValue+elTolerance).toFixed(0));
				orientation.innerHTML='<div class="ex-alignment-head"><strong>'+arkEscapeHtml(alignmentHint)+'</strong><small>'+arkEscapeHtml(_t('Faixa sombreada = posição aceita • agulha laranja = posição atual'))+'</small></div><div class="ex-alignment-dials"><section class="ex-alignment-dial '+(horizontalOk?'ok':'bad')+'"><div class="ex-dial-head"><b>'+arkEscapeHtml(_t('1. ROTAÇÃO HORIZONTAL'))+'</b><span>'+arkEscapeHtml(horizontalOk?_t('ALINHADA'):_t('AJUSTAR'))+'</span></div><svg viewBox="0 0 200 200" role="img" aria-label="'+arkEscapeHtml(_t('Mostrador de rotação horizontal'))+'">'+rotationDots+'<path class="ex-dial-wedge" d="'+sector(100,100,77,target-90,azTolerance*2)+'"/><text x="100" y="16">N</text><text x="184" y="104">'+arkEscapeHtml(_t('L'))+'</text><text x="100" y="193">S</text><text x="16" y="104">'+arkEscapeHtml(_t('O'))+'</text><g class="ex-dial-pointer" transform="rotate('+current+' 100 100)"><rect x="83" y="77" width="34" height="46" rx="3"/><line x1="100" y1="100" x2="100" y2="24"/></g><circle class="ex-dial-pivot" cx="100" cy="100" r="5"/></svg><em>'+arkEscapeHtml(direction)+(horizontalOk?'':' • ~'+turnDeg+'°')+'</em><small>'+arkEscapeHtml(azRangeTxt)+'</small></section><section class="ex-alignment-dial '+(verticalOk?'ok':'bad')+'"><div class="ex-dial-head"><b>'+arkEscapeHtml(_t('2. INCLINAÇÃO VERTICAL'))+'</b><span>'+arkEscapeHtml(verticalOk?_t('ALINHADA'):_t('AJUSTAR'))+'</span></div><svg viewBox="0 0 200 200" role="img" aria-label="'+arkEscapeHtml(_t('Vista lateral da inclinação da antena'))+'">'+tiltDots+'<path class="ex-dial-wedge" d="'+sector(34,166,130,-elTargetValue,elTolerance*2)+'"/><text x="28" y="190">'+arkEscapeHtml(_t('HORIZONTE 0°'))+'</text><text x="157" y="32">'+arkEscapeHtml(_t('CÉU 90°'))+'</text><line class="ex-dial-ground" x1="8" y1="183" x2="82" y2="183"/><line class="ex-dial-mast" x1="34" y1="183" x2="34" y2="166"/><g class="ex-dial-pointer" transform="rotate('+(-elValue)+' 34 166)"><line x1="34" y1="166" x2="166" y2="166"/></g><g class="ex-dial-dish" transform="rotate('+(90-elValue)+' 34 166)"><rect x="0" y="159" width="68" height="14" rx="4"/></g><circle class="ex-dial-pivot" cx="34" cy="166" r="5"/></svg><em>'+arkEscapeHtml(vertical)+(verticalOk?'':' • ~'+verticalDeg+'°')+'</em><small>'+arkEscapeHtml(_t('A placa branca inclina; a agulha laranja mostra para onde ela aponta'))+'</small><small>'+arkEscapeHtml(elRangeTxt)+'</small></section></div><small class="ex-align-finish">3. '+arkEscapeHtml(finish)+'</small>';
				const dropRate=(d.drop_rate!==undefined&&d.drop_rate!==null&&d.drop_rate!=='')?Number(d.drop_rate):NaN,obstructionNow=String(d.currently_obstructed||'').toLowerCase()==='true',uptime=Number(d.uptime||0),obDur=Number(d.avg_obstruction_dur),snr=String(d.snr_above_noise||'').toLowerCase()==='true',eth=Number(d.eth_speed_mbps),alerts=['al_heating','al_motors','al_psu_throttle','al_throttle','al_slow_eth','al_unexpected_location'].filter(function(k){return String(d[k]||'').toLowerCase()==='true';});
				if(box){const old=box.querySelector('.ex-starlink-diagnostics');if(old)old.remove();const fmtUp=uptime?Math.floor(uptime/3600)+' h '+Math.floor((uptime%3600)/60)+' min':'—',fmtDur=Number.isFinite(obDur)&&obDur?obDur.toFixed(1)+' s':'—',fmtDrop=Number.isFinite(dropRate)?dropRate.toFixed(2)+'%':'—';box.insertAdjacentHTML('beforeend','<div class="ex-starlink-diagnostics"><strong>'+arkEscapeHtml(_t('Diagnóstico'))+'</strong><span>'+arkEscapeHtml(_t('Perda'))+' <b>'+fmtDrop+'</b></span><span>'+arkEscapeHtml(_t('Obstruída agora'))+' <b>'+arkEscapeHtml(obstructionNow?_t('sim'):_t('não'))+'</b></span><span>'+arkEscapeHtml(_t('Tempo obstrução'))+' <b>'+fmtDur+'</b></span><span>Uptime <b>'+fmtUp+'</b></span><span>SNR <b>'+arkEscapeHtml(snr?_t('normal'):_t('baixo/não informado'))+'</b></span><span>Ethernet <b>'+(eth>0?eth+' Mbps':'—')+'</b></span><span>'+arkEscapeHtml(_t('Alertas'))+' <b>'+arkEscapeHtml(alerts.length?alerts.join(', '):_t('nenhum'))+'</b></span></div>');}
			}
			this.starlinkResults[wanName]={aligned:azDiff<=azTolerance&&elDiff<=elTolerance,at:Date.now(),obstruction:pct};const statusPill=document.getElementById('ex-starlink-result-'+wanId);if(statusPill){statusPill.className='ex-pill '+(this.starlinkResults[wanName].aligned?'online':'offline');statusPill.textContent=this.starlinkResults[wanName].aligned?_t('ALINHADA'):_t('AJUSTAR');}if(this.starlinkTelemetryActive&&this.starlinkTelemetryWan===wanName)this.starlinkTelemetryTimer=window.setTimeout(L.bind(this.readStarlinkTelemetry,this,wanName),1000);
		},this)).catch(L.bind(function(e){
			const msg=(e&&e.message)?e.message:String(e||_t('Falha ao consultar antena'));
			if(box)box.textContent=_t('Telemetria indisponível: %s').replace('%s', msg);
			if(this.starlinkTelemetryActive&&this.starlinkTelemetryWan===wanName){
				this._starlinkLiveErrors=(this._starlinkLiveErrors||0)+1;
				if(this._starlinkLiveErrors<3){
					this.starlinkTelemetryTimer=window.setTimeout(L.bind(this.readStarlinkTelemetry,this,wanName),2500);
					return;
				}
				this.stopStarlinkAlignment();
			}
			ui.addNotification(null,E('p',{},[msg]),'danger');
		},this));
	}
};
