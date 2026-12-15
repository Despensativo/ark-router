// /src/modules/adblock.js - ARK Router LuCI View Module
const adblockMethods = {
	adblockCard: function(){
		const f = this.feature('adblock') || {};
		const installed = !!f.installed;
		const active = !!f.active;
		const mode = f.mode || 'none';
		const profile = f.supported_profile || 'lite';
		const rules = f.rules_count || 0;
		const isFull = (profile === 'full');
		const self = this;

		let statusText = _t('OPCIONAL');
		let pillClass = 'standby';
		if (active) {
			statusText = (mode === 'local') ? _t('ATIVO (LOCAL)') : _t('ATIVO (NUVEM)');
			pillClass = 'online';
		} else if (installed) {
			statusText = _t('DESLIGADO');
			pillClass = 'standby';
		}

		const hasAdguard = (typeof f.adguard_installed === 'boolean') ? f.adguard_installed : !!(f.installed || f.local_installed || mode === 'local');

		const toggleInput = E('input', {
			type: 'checkbox',
			checked: active ? '' : null,
			change: function(ev) {
				const input = ev.currentTarget;
				const desired = !!input.checked;
				input.disabled = true;
				self.runFeatureMutation('adblock', ['feature-toggle', 'adblock', desired ? '1' : '0'],
					{ active: desired, user_disabled: !desired },
					desired ? _t('Bloqueador ativado e painel sincronizado.') : _t('Bloqueador desativado, DNS restaurado e painel sincronizado.'), false
				).then(function(confirmed) {
					if (!confirmed && input.isConnected) {
						input.checked = !desired;
						input.disabled = false;
					}
				});
			}
		});
		toggleInput.checked = !!active;

		const switchControl = E('div', { class: 'ex-device-switch-control' }, [
			E('strong', { class: 'ex-device-switch-state' }, [active ? _t('LIGADA') : _t('DESLIGADA')]),
			E('label', { class: 'ex-switch' }, [
				toggleInput,
				E('span', { class: 'ex-switch-slider' })
			])
		]);

		const cacheLabel = (mode === 'local') ?
			_t('%s MB em RAM').replace('%s', f.cache_size_mb || 64) :
			_t('%s domínios (0ms)').replace('%s', f.cloud_cache ? Number(f.cloud_cache).toLocaleString('pt-BR') : '25.000');

		const activeProtections = [];
		if (f.protection_enabled !== false) activeProtections.push(_t('🛡️ Malware'));
		if (f.parental_enabled) activeProtections.push(_t('👨‍👩‍👧 Adulto'));
		if (f.safesearch_enabled) activeProtections.push(_t('🔍 SafeSearch'));
		if (f.dns_intercept !== false) activeProtections.push(_t('📺 Smart TVs'));
		const protectionsText = activeProtections.length ? activeProtections.join(' • ') : _t('Padrão');

		const adblockPill = E('span', { class: 'ex-pill ' + pillClass }, [statusText]);
		const adblockTitleActions = E('div', { class: 'ex-card-title-actions' }, [
			adblockPill
		]);
		const adblockTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('SEGURANÇA & PRIVACIDADE')]),
				E('h3', {}, [_t('Bloqueador de Anúncios')])
			]),
			adblockTitleActions
		]);

		const adblockBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				E('p', { class: 'ex-muted' }, [
					_t('Bloqueia propagandas, popups invasivos, anúncios em Smart TVs e rastreadores na rede inteira antes mesmo de chegarem aos aparelhos.')
				]),
				active ? E('div', { class: 'ex-grid ex-grid-4 ex-qos-grid', style: 'margin-bottom: 12px;' }, [
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Modo')]),
						E('strong', {}, [mode === 'local' ? (hasAdguard ? _t('AdGuard Home (Local)') : _t('Adblock (Local)')) : _t('Anycast (Nuvem)')])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Filtragem')]),
						E('strong', {}, [rules > 0 ? _t('%s regras').replace('%s', rules.toLocaleString('pt-BR')) : _t('Ativa')])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Cache em RAM')]),
						E('strong', {}, [cacheLabel])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Proteções')]),
						E('strong', {}, [protectionsText])
					])
				]) : '',
				(active && mode === 'local' && f.stat_running) ? E('div', {
					class: 'ex-grid ex-grid-4 ex-qos-grid',
					style: 'margin-bottom: 12px; background: rgba(16, 185, 129, 0.06); border: 1px solid rgba(16, 185, 129, 0.2); border-radius: 8px; padding: 10px 12px;'
				}, [
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Status DNS')]),
						E('strong', { style: 'color: #10b981;' }, ['🟢 Online (127.0.0.1:5335)'])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Consultas DNS')]),
						E('strong', {}, [(Number(f.stat_queries || 0)).toLocaleString('pt-BR')])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Anúncios Bloqueados')]),
						E('strong', { style: 'color: #ef4444;' }, [
							(Number(f.stat_blocked || 0)).toLocaleString('pt-BR') + 
							(f.stat_blocked_pct ? (' (' + f.stat_blocked_pct + '%)') : '')
						])
					]),
					E('div', { class: 'ex-row' }, [
						E('span', {}, [_t('Tempo de Resposta')]),
						E('strong', {}, [(f.stat_avg_ms || '0.0') + ' ms'])
					])
				]) : '',
				E('div', { class: 'ex-speedify-actions' }, [
					!active ? E('button', {
						class: 'ex-mini-button',
						style: 'font-weight: 700;',
						click: function() { self.openAdblockSetupModal(f); }
					}, [_t('▶ Ativar Bloqueador')]) : switchControl,
					(active && mode === 'local' && hasAdguard) ? E('button', {
						class: 'ex-mini-button',
						style: 'font-weight: 700;',
						click: function() { self.openAdguardWithSSO(f); }
					}, [_t('Abrir Painel AdGuard ↗')]) : '',
					(active && mode === 'local' && hasAdguard && f.zt_web_url) ? E('a', {
						class: 'ex-mini-button',
						style: 'background: rgba(16, 185, 129, 0.18); border-color: rgba(16, 185, 129, 0.4);',
						href: f.zt_web_url,
						target: '_blank',
						rel: 'noopener noreferrer'
					}, [_t('Abrir via ZeroTier ↗')]) : '',
					active ? E('button', {
						class: 'ex-mini-button',
						style: 'font-weight: 750; padding: 7px 12px; margin-left: 6px;',
						click: function() { self.openAdblockSetupModal(f); }
					}, [_t('⚙️ Configurar Bloqueio')]) : '',
					hasAdguard ? E('button', {
						class: 'ex-mini-button',
						style: 'color: #ef4444; border-color: rgba(239, 68, 68, 0.35); margin-left: auto; font-weight: 700;',
						click: function() { self.openAdguardUninstallModal(f); }
					}, [_t('🗑️ Desinstalar AdGuard Home')]) : ''
				]),
				E('small', { class: 'ex-muted' }, [
					active ? (mode === 'local' ? _t('AdGuard Home operando em RAM com cache de %s MB e DoH.').replace('%s', f.cache_size_mb || 64) : _t('Nuvem filtrada ativa com super cache dnsmasq respondendo em 0ms.')) : (isFull ? _t('💡 Hardware potente (%s MB RAM): suporte completo ao AdGuard Home local em RAM.').replace('%s', f.mem_total_mb || '1024') : ((f.mem_total_mb >= 300) ? _t('⚠️ RAM compatível (%s MB), mas armazenamento interno livre (%s MB) menor que 15 MB. Libere espaço na Flash para desbloquear o AdGuard Home local completo.').replace('%s', f.mem_total_mb).replace('%s', f.overlay_free_mb || Math.round((f.overlay_free_kb || 0)/1024)) : _t('💡 Hardware compacto: filtragem em nuvem com super-cache dnsmasq em 0ms.')))
				])
			])
		]);

		const adblockCardEl = E('section', { class: 'ex-card ex-adblock-card' }, [
			adblockTitle,
			adblockBody
		]);

		const adblockAccordion = setupCardAccordion({
			id: 'adblock',
			cardEl: adblockCardEl,
			titleEl: adblockTitle,
			bodyEl: adblockBody,
			isActive: active
		});
		adblockTitleActions.appendChild(adblockAccordion.expandBtn);

		return adblockCardEl;
	},
	_setAdguardSessionCookie: function(token, targetUrl) {
		const cleanToken = String(token || '').trim();
		if (!cleanToken || !/^[A-Za-z0-9._-]+$/.test(cleanToken)) return false;
		const isTargetHttps = (typeof targetUrl === 'string' && targetUrl)
			? /^https:\/\//i.test(targetUrl)
			: (typeof window !== 'undefined' && window.location && window.location.protocol === 'https:');
		const secureAttr = isTargetHttps ? '; Secure' : '';
		document.cookie = 'agh_session=' + cleanToken + '; path=/; max-age=43200; SameSite=Strict' + secureAttr;
		return true;
	},
	openAdguardWithSSO: function(f) {
		const self = this;
		const rawHost = window.location.hostname || '192.168.1.1';
		const cleanHost = rawHost.replace(/\/.*$/, '').replace(/%[0-9a-zA-Z]+$/, '');
		const port = f.web_port || 3000;
		let targetUrl = 'http://' + cleanHost + ':' + port;
		if (f.web_url && !f.web_url.includes('/24') && !f.web_url.includes('/16') && /^https?:\/\//i.test(f.web_url)) {
			targetUrl = f.web_url.replace(/\/[0-9]+:/, ':');
		}

		fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-sso-login']).then(function(r) {
			let res = {};
			try { res = JSON.parse(r.stdout || '{}'); } catch(e) {}
			if (res.status === 'ok') {
				if (res.token) {
					self._setAdguardSessionCookie(res.token, targetUrl);
				}
				window.open(targetUrl, '_blank', 'noopener,noreferrer');
				return;
			}
			self.openAdguardSSOModal(f, targetUrl);
		}).catch(function() {
			window.open(targetUrl, '_blank', 'noopener,noreferrer');
		});
	},
	openAdguardSSOModal: function(f, targetUrl) {
		const self = this;
		const pwdInput = E('input', {
			type: 'password',
			class: 'cbi-input-text',
			style: 'width: 100%; margin-top: 6px;',
			placeholder: _t('Digite a senha do AdGuard / Roteador')
		});
		const statusMsg = E('div', { style: 'color: #ef4444; font-size: 13px; margin-top: 6px; display: none;' });

		const submitBtn = E('button', {
			class: 'btn cbi-button cbi-button-positive',
			click: function() {
				const pass = pwdInput.value.trim();
				if (!pass) return;
				submitBtn.disabled = true;
				submitBtn.textContent = _t('Conectando…');
				statusMsg.style.display = 'none';

				fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-sso-login', '--env'], { ARK_ADGUARD_SSO_PASS: pass }).then(function(r) {
					let res = {};
					try { res = JSON.parse(r.stdout || '{}'); } catch(e) {}
					if (res.status === 'ok') {
						if (res.token) {
							self._setAdguardSessionCookie(res.token, targetUrl);
						}
						ui.hideModal();
						window.open(targetUrl, '_blank', 'noopener,noreferrer');
					} else {
						submitBtn.disabled = false;
						submitBtn.textContent = _t('Conectar e Abrir Painel');
						statusMsg.textContent = res.message ? _t(res.message) : _t('Senha incorreta. Tente novamente.');
						statusMsg.style.display = 'block';
					}
				}).catch(function(err) {
					submitBtn.disabled = false;
					submitBtn.textContent = _t('Conectar e Abrir Painel');
					statusMsg.textContent = _t('Erro ao conectar: %s').replace('%s', _t(err && err.message ? err.message : err));
					statusMsg.style.display = 'block';
				});
			}
		}, [_t('Conectar e Abrir Painel')]);

		ui.showModal(_t('Acesso Direto AdGuard Home (1-Clique)'), [
			E('p', {}, [_t('Para sincronizar o acesso direto com 1 clique a partir do ARK Router, digite a senha da conta'), ' ', E('b', {}, ['admin']), ' ', _t('do AdGuard Home (geralmente a mesma senha do roteador):')]),
			E('div', { class: 'cbi-value' }, [
				E('label', { class: 'cbi-value-title' }, [_t('Senha do AdGuard:')]),
				E('div', { class: 'cbi-value-field' }, [pwdInput, statusMsg])
			]),
			E('p', { class: 'ex-muted', style: 'margin-top: 10px; font-size: 12px;' }, [
				(f && f.auth_configured === false)
					? _t('⚠️ Nenhuma senha de administrador foi detectada no AdGuard Home. Defina uma senha na tela do AdGuard Home para proteger a porta 3000.')
					: _t('💡 A senha é armazenada de forma protegida e segura pelo sistema (root). Dispositivos que acessarem a porta 3000 por fora continuarão sendo barrados na tela de login por senha.')
			]),
			E('div', { class: 'right', style: 'margin-top: 16px;' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					click: ui.hideModal
				}, [_t('Cancelar')]),
				' ',
				E('a', {
					class: 'btn cbi-button',
					style: 'margin-right: 8px;',
					href: targetUrl,
					target: '_blank',
					rel: 'noopener noreferrer',
					click: ui.hideModal
				}, [_t('Abrir tela de login tradicional ↗')]),
				' ',
				submitBtn
			])
		]);
		if (window.innerWidth > 854 && !(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) pwdInput.focus();
	},
	openAdguardUninstallModal: function(f) {
		const self = this;
		let countdown = 5;
		let timer = null;

		const confirmBtn = E('button', {
			class: 'btn cbi-button cbi-button-negative',
			disabled: true,
			style: 'opacity: 0.55; cursor: not-allowed; font-weight: 700;',
			click: function() {
				if (countdown > 0) return;
				if (timer) { clearInterval(timer); timer = null; }
				confirmBtn.disabled = true;

				ui.showModal(_t('Desinstalando AdGuard Home'), [
					E('p', {}, [_t('Encerrando serviços, removendo pacotes/arquivos e religando o DNS padrão e DNS Turbo (All-Servers)…')]),
					E('div', { class: 'spinning', style: 'margin: 16px auto; text-align: center;' }, [_t('Aguarde…')])
				]);

				fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-uninstall']).then(function(r) {
					if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao desinstalar AdGuard Home'));
					ui.addNotification(null, E('p', {}, [_t('AdGuard Home desinstalado com sucesso. DNS padrão e DNS Turbo (All-Servers) religados. Recarregando painel…')]));
					window.setTimeout(function(){
						window.location.reload();
					}, 1600);
				}).catch(function(err) {
					var msg = (err && err.message) ? err.message : String(err || '');
					if (msg.indexOf('XHR') !== -1 || msg.indexOf('NetworkError') !== -1 || msg.indexOf('Failed to fetch') !== -1) {
						ui.addNotification(null, E('p', {}, [_t('Conexão interrompida durante o reinício de serviços. Recarregando para verificar o estado real do roteador…')]), 'warning');
						window.setTimeout(function(){
							window.location.reload();
						}, 2400);
						return;
					}
					ui.hideModal();
					ui.addNotification(null, E('p', {}, [_t('Erro ao desinstalar AdGuard Home: %s').replace('%s', _t(msg))]), 'danger');
				});
			}
		}, [_t('Desinstalar agora (%ss)').replace('%s', 5)]);

		const cancelBtn = E('button', {
			class: 'btn cbi-button cbi-button-neutral',
			click: function() {
				if (timer) { clearInterval(timer); timer = null; }
				ui.hideModal();
			}
		}, [_t('Cancelar')]);

		timer = setInterval(function() {
			if (!document.contains(confirmBtn)) {
				clearInterval(timer);
				timer = null;
				return;
			}
			countdown--;
			if (countdown > 0) {
				confirmBtn.textContent = _t('Desinstalar agora (%ss)').replace('%s', countdown);
			} else {
				clearInterval(timer);
				timer = null;
				confirmBtn.disabled = false;
				confirmBtn.style.opacity = '1';
				confirmBtn.style.cursor = 'pointer';
				confirmBtn.textContent = _t('Confirmar Desinstalação');
			}
		}, 1000);

		ui.showModal(_t('⚠️ Desinstalar AdGuard Home Completamente'), [
			E('div', { class: 'alert-message danger', style: 'margin-bottom: 14px;' }, [
				E('strong', {}, [_t('⚠️ Atenção:')]),
				' ',
				_t('Esta ação removerá completamente o AdGuard Home deste roteador.')
			]),
			E('ul', { style: 'margin-left: 20px; line-height: 1.6; font-size: 13px;' }, [
				E('li', {}, [_t('O serviço AdGuard Home será encerrado e desativado imediatamente.')]),
				E('li', {}, [_t('O binário executável, configurações, regras salvas e diretórios em Flash/RAM serão excluídos.')]),
				E('li', {}, [_t('Todas as regras personalizadas e portas de firewall serão limpas sem resíduos.')]),
				E('li', {}, [
					E('b', {}, [_t('O DNS do sistema será religado automaticamente')]),
					' ',
					_t('para os servidores padrão ultra-rápidos (Cloudflare / Google) e o'),
					' ',
					E('b', { style: 'color: #10b981;' }, [_t('DNS Turbo Paralelo (All-Servers) será reativado')]),
					'.'
				])
			]),
			E('p', { class: 'ex-muted', style: 'margin-top: 14px; font-size: 12px;' }, [
				_t('Para evitar cliques acidentais, aguarde 5 segundos para liberar a confirmação.')
			]),
			E('div', { class: 'right', style: 'margin-top: 18px; display: flex; gap: 8px; justify-content: flex-end;' }, [
				cancelBtn,
				confirmBtn
			])
		]);
	},
	openAdblockSetupModal: function(f){
		const self = this;
		const isFull = (f.supported_profile === 'full');
		const active = !!f.active;
		let chosenMode = f.mode && f.mode !== 'none' ? f.mode : (isFull ? 'local' : 'cloud');
		let chosenProvider = f.cloud_provider || 'adguard_dns';

		const localRadio = E('input', { type: 'radio', name: 'adblock_mode', value: 'local' });
		const cloudRadio = E('input', { type: 'radio', name: 'adblock_mode', value: 'cloud' });
		if (chosenMode === 'local') {
			localRadio.checked = true;
			cloudRadio.checked = false;
		} else {
			cloudRadio.checked = true;
			localRadio.checked = false;
		}

		// Cache em RAM do AdGuard Home Local
		const recCache = f.recommended_cache_mb || (f.mem_total_mb >= 700 ? 64 : (f.mem_total_mb >= 380 ? 32 : 16));
		const curCache = f.cache_size_mb || recCache;
		const cacheSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; margin-top: 6px;' }, [
			E('option', { value: '8' }, [_t('8 MB em RAM (Econômico — Roteadores de 256MB a 300MB)')]),
			E('option', { value: '16' }, [_t('16 MB em RAM (Equilibrado — Roteadores de 300MB a 512MB)')]),
			E('option', { value: '32' }, [_t('32 MB em RAM (Ideal para roteadores de 512MB)')]),
			E('option', { value: '64' }, [_t('64 MB em RAM (Alto Desempenho — Roteadores de 1GB)')]),
			E('option', { value: '128' }, [_t('128 MB em RAM (Extremo — 1GB+ e x86)')])
		]);
		cacheSelect.value = String(curCache);

		// Helper para criar Toggles visuais modernos
		const makeToggleRow = function(title, desc, checked) {
			const input = E('input', { type: 'checkbox' });
			input.checked = !!checked;
			const label = E('label', { class: 'ex-switch', style: 'flex: 0 0 auto;' }, [
				input,
				E('span', { class: 'ex-switch-slider' })
			]);
			const titleNodes = Array.isArray(title) ? title : [title];
			const descNodes = Array.isArray(desc) ? desc : [desc];
			const row = E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-top: 10px; padding: 10px 12px; background: rgba(255,255,255,.03); border-radius: 8px;' }, [
				E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
					E('strong', { style: 'font-size: 0.88rem; display: block;' }, titleNodes),
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px; line-height: 1.35;' }, descNodes)
				]),
				label
			]);
			return { row: row, input: input };
		};

		const protMalware = makeToggleRow(
			[
				_t('🛡️ Navegação Segura (Anti-Malware & Phishing)'),
				' ',
				E('span', {
					class: 'ex-pill warning',
					style: 'font-size: 0.68rem; margin-left: 6px; padding: 2px 7px; vertical-align: middle; background: rgba(234,179,8,0.18); border: 1px solid rgba(234,179,8,0.4); color: #facc15; font-weight: 700; border-radius: 4px;'
				}, [_t('Nuvem Externa')])
			],
			[
				_t('Bloqueia sites maliciosos e golpes antes que sejam abertos via checagem em servidores online.'),
				' ',
				E('span', { style: 'color: #f59e0b; font-weight: 600;' }, [_t('Atenção:')]),
				' ',
				E('span', { style: 'color: #fbbf24;' }, [_t('Pode elevar o tempo de resposta do DNS e reduzir a velocidade durante uso pesado de torrents.')])
			],
			f.protection_enabled !== false
		);

		const protParental = makeToggleRow(
			[
				_t('👨‍👩‍👧 Controle Parental (Bloqueio Adulto)'),
				' ',
				E('span', {
					class: 'ex-pill warning',
					style: 'font-size: 0.68rem; margin-left: 6px; padding: 2px 7px; vertical-align: middle; background: rgba(234,179,8,0.18); border: 1px solid rgba(234,179,8,0.4); color: #facc15; font-weight: 700; border-radius: 4px;'
				}, [_t('Nuvem Externa')])
			],
			[
				_t('Bloqueia automaticamente pornografia e conteúdos impróprios para menores na rede toda via servidores online.'),
				' ',
				E('span', { style: 'color: #f59e0b; font-weight: 600;' }, [_t('Atenção:')]),
				' ',
				E('span', { style: 'color: #fbbf24;' }, [_t('Pode causar lentidão no DNS em redes com alto volume de conexões.')])
			],
			!!f.parental_enabled
		);

		const protSafeSearch = makeToggleRow(
			_t('🔍 Busca Segura Forçada (SafeSearch)'),
			_t('Obriga o filtro de família no Google, Bing, YouTube e DuckDuckGo para proteger crianças.'),
			!!f.safesearch_enabled
		);

		const protDnsIntercept = makeToggleRow(
			[
				_t('📺 Blindagem de Smart TVs & Android (Porta 53 + Bloquear DoT 853)'),
				' ',
				E('span', {
					class: 'ex-pill online',
					style: 'font-size: 0.68rem; margin-left: 6px; padding: 2px 7px; vertical-align: middle; background: rgba(16,185,129,0.18); border: 1px solid rgba(16,185,129,0.4); color: #34d399; font-weight: 700; border-radius: 4px;'
				}, [_t('DNAT + RFC 7858 REJECT')])
			],
			_t('Força Smart TVs, Chromecasts e celulares com DNS privado a passarem pelo bloqueador do roteador (redireciona porta 53 em 0ms e rejeita evasão DoT na porta 853).'),
			active ? (f.dns_intercept !== false && f.prot_dns_intercept !== false) : (f.dns_intercept_pref !== false)
		);

		const dnsInterceptWarn = E('div', {
			class: 'alert-message warning',
			style: 'margin-top: 8px; font-size: 0.8rem; line-height: 1.45; display: ' + (protDnsIntercept.input.checked ? 'none' : 'block') + ';'
		}, [
			E('div', { style: 'width: 100%;' }, [
				E('strong', {}, ['⚠️ ' + _t('Alerta de Evasão de DNS:') + ' ']),
				_t('Com esta blindagem desligada, Smart TVs (LG/Samsung/Android TV), Chromecasts e celulares que trazem DNS fixo de fábrica (8.8.8.8 ou DoT 853) ignorarão as listas de bloqueio e continuarão exibindo anúncios.')
			])
		]);
		protDnsIntercept.input.addEventListener('change', function() {
			dnsInterceptWarn.style.display = protDnsIntercept.input.checked ? 'none' : 'block';
		});

		const sharedInterceptBlock = E('div', {
			class: 'ex-device-config-block',
			style: 'margin-top: 10px; padding: 10px 12px; border-radius: 10px; background: rgba(16,185,129,.04); border: 1px solid rgba(16,185,129,.22);'
		}, [
			protDnsIntercept.row,
			dnsInterceptWarn
		]);

		const portInput = E('input', {
			type: 'number',
			class: 'cbi-input-text',
			style: 'width: 110px; text-align: center; font-weight: 600;',
			min: '80',
			max: '65535',
			value: String(f.web_port || 3000)
		});

		const portRow = E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 12px; margin-top: 10px; padding: 10px 12px; background: rgba(255,255,255,.03); border-radius: 8px;' }, [
			E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
				E('strong', { style: 'font-size: 0.88rem; display: block;' }, [_t('🔌 Porta Web do AdGuard')]),
				E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px; line-height: 1.35;' }, [
					_t('Porta usada para acessar a interface administrativa local (padrão: 3000).')
				])
			]),
			portInput
		]);

		const protZeroTier = makeToggleRow(
			_t('🌐 Permitir Acesso Remoto via ZeroTier'),
			_t('Abre a porta do AdGuard no firewall para conexões vindas da sua rede virtual ZeroTier. Quando desativado, apenas a rede local (LAN) consegue abrir o painel.'),
			!!f.zerotier_access
		);

		const localConfigWrap = E('div', { style: 'margin-top: 10px; padding: 12px; background: rgba(255,255,255,.02); border-radius: 8px;' }, [
			E('label', { style: 'font-size: 0.85rem; font-weight: 600;' }, [_t('Tamanho do Cache DNS em RAM')]),
			cacheSelect,
			E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px;' }, [
				f.mem_total_mb
					? _t('💡 Hardware: %s MB de RAM total detectada. Recomendado para este modelo: %s MB.').replace('%s', f.mem_total_mb).replace('%s', recCache)
					: _t('💡 Hardware: Recomendado para este modelo: %s MB.').replace('%s', recCache)
			]),
			E('div', { style: 'margin-top: 14px; font-size: 0.85rem; font-weight: 600;' }, [_t('Acesso & Rede')]),
			portRow,
			protZeroTier.row,
			E('div', { style: 'margin-top: 14px; font-size: 0.85rem; font-weight: 600;' }, [_t('Proteções Essenciais')]),
			protMalware.row,
			protParental.row,
			protSafeSearch.row
		]);

		// Nuvem (Lite)
		const providerSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; margin-top: 6px;' }, [
			E('option', { value: 'adguard_dns' }, [_t('AdGuard DNS (Anúncios + Rastreadores — Anycast SP ~14ms)')]),
			E('option', { value: 'cloudflare_security' }, [_t('Cloudflare 1.1.1.2 Segurança (Malware & Phishing — ~6ms)')]),
			E('option', { value: 'cloudflare_family' }, [_t('Cloudflare 1.1.1.3 Família (Malware + Pornografia/Adulto — ~6ms)')]),
			E('option', { value: 'quad9' }, [_t('Quad9 9.9.9.9 Segurança (Cibersegurança +20 Órgãos Globais — ~8ms)')]),
			E('option', { value: 'opendns_family' }, [_t('OpenDNS FamilyShield (Cisco Anycast Adulto + Phishing — ~12ms)')]),
			E('option', { value: 'cleanbrowsing_adult' }, [_t('CleanBrowsing Adult Filter (Pornografia e Explícito — ~18ms)')]),
			E('option', { value: 'cleanbrowsing_family' }, [_t('CleanBrowsing Family Filter (Adulto + Apostas/Bets + SafeSearch — ~18ms)')]),
			E('option', { value: 'controld_full' }, [_t('Control D Full Blocker (Anúncios + Pornografia + Cassinos/Apostas — ~15ms)')]),
			E('option', { value: 'nextdns' }, [_t('NextDNS Personalizado (Seu Perfil com ID — Anycast BR ~12ms)')])
		]);
		providerSelect.value = chosenProvider;

		const nextdnsIdInput = E('input', {
			type: 'text',
			class: 'cbi-input-text',
			style: 'width: 100%; margin-top: 6px; font-family: monospace; font-weight: 700;',
			placeholder: _t('Ex: a1b2c3'),
			value: f.nextdns_id || ''
		});

		const nextdnsWarn = E('div', {
			class: 'alert-message warning',
			style: 'margin-top: 6px; font-size: 0.78rem; line-height: 1.35; display: ' + ((f.nextdns_id || '').trim() ? 'none' : 'block') + ';'
		}, [
			_t('⚠️ Digite o ID de 6 caracteres do seu perfil NextDNS para aplicar suas listas personalizadas (via DoH https://dns.nextdns.io/<id> quando https-dns-proxy estiver instalado).')
		]);
		nextdnsIdInput.addEventListener('input', function() {
			nextdnsWarn.style.display = nextdnsIdInput.value.trim() ? 'none' : 'block';
		});

		const nextdnsWrap = E('div', {
			style: 'margin-top: 10px; padding: 10px 12px; background: rgba(59,130,246,.08); border-radius: 8px; border: 1px solid rgba(59,130,246,.25);'
		}, [
			E('label', { style: 'font-size: 0.82rem; font-weight: 700; color: var(--ex-primary-safe, #3b82f6);' }, [_t('ID de Configuração do NextDNS')]),
			nextdnsIdInput,
			nextdnsWarn,
			E('small', { class: 'ex-muted', style: 'display: block; margin-top: 5px; font-size: 0.78rem; line-height: 1.35;' }, [
				_t('💡 O NextDNS opera com servidores Anycast de baixíssima latência no Brasil (SP, RJ, Fortaleza e Curitiba — ~12ms). Requer criar uma conta gratuita no site'),
				' ',
				E('a', { href: 'https://nextdns.io', target: '_blank', rel: 'noopener noreferrer', style: 'font-weight: 700; text-decoration: underline;' }, ['nextdns.io']),
				' ',
				_t('para gerar o seu ID de perfil personalizado.')
			])
		]);

		const cloudParental = makeToggleRow(
			_t('👨‍👩‍👧 Controle Parental (AdGuard DNS Família)'),
			_t('Usa os servidores AdGuard Family (94.140.14.15) para bloquear conteúdo adulto além de anúncios.'),
			(f.mode === 'cloud') ? !!f.parental_enabled : false
		);

		const updateNextDnsVisibility = function() {
			nextdnsWrap.style.display = (providerSelect.value === 'nextdns') ? 'block' : 'none';
			cloudParental.row.style.display = (providerSelect.value === 'adguard_dns') ? 'flex' : 'none';
		};
		providerSelect.addEventListener('change', updateNextDnsVisibility);
		updateNextDnsVisibility();

		const cloudCacheSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; margin-top: 6px;' }, [
			E('option', { value: '10000' }, [_t('10.000 domínios (~1 MB RAM — Roteadores de 128MB)')]),
			E('option', { value: '25000' }, [_t('25.000 domínios (~2.5 MB RAM — Recomendado)')]),
			E('option', { value: '50000' }, [_t('50.000 domínios (~5 MB RAM — Roteadores com folga)')])
		]);
		cloudCacheSelect.value = String(f.cloud_cache || 25000);

		const cloudDohNote = f.doh_installed ? E('div', {
			class: 'alert-message success',
			style: 'margin-bottom: 8px; font-size: 0.79rem; padding: 7px 10px; line-height: 1.45;'
		}, [
			E('div', { style: 'width: 100%;' }, [
				E('strong', {}, [_t('🔒 DoH Criptografado Ativo (https-dns-proxy):')]),
				' ',
				_t('O provedor em nuvem selecionado será consultado via HTTPS/TLS 1.3 (portas locais 5053/5054) com super-cache em RAM.')
			])
		]) : '';

		const cloudWrap = E('div', { style: 'margin-top: 10px; padding: 12px; background: rgba(255,255,255,.03); border-radius: 8px;' }, [
			cloudDohNote,
			E('label', { style: 'font-size: 0.85rem; font-weight: 600;' }, [_t('Provedor em Nuvem')]),
			providerSelect,
			nextdnsWrap,
			cloudParental.row,
			E('label', { style: 'font-size: 0.85rem; font-weight: 600; display: block; margin-top: 10px;' }, [_t('Super-Cache dnsmasq em RAM')]),
			cloudCacheSelect,
			E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px;' }, [_t('O super-cache no dnsmasq responde em 0ms para todas as consultas repetidas da casa.')])
		]);

		const updateVisibility = function() {
			if (localConfigWrap) localConfigWrap.style.display = localRadio.checked ? 'block' : 'none';
			if (cloudWrap) cloudWrap.style.display = cloudRadio.checked ? 'block' : 'none';
		};

		localRadio.addEventListener('change', updateVisibility);
		cloudRadio.addEventListener('change', updateVisibility);
		updateVisibility();

		const blacklistSyncBtn = E('button', {
			class: 'btn cbi-button cbi-button-action',
			style: 'padding: 6px 14px; font-weight: 700; font-size: 0.82rem; background: rgba(239,68,68,.15); border: 1px solid rgba(239,68,68,.35); color: #f87171; white-space: nowrap;',
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('🔄 Sincronizando…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-blacklist-sync']).then(function(r) {
					btn.disabled = false;
					btn.textContent = _t('🔄 Sincronizar Bets & Ameaças');
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao sincronizar lista negra'));
					let data = {};
					try { data = JSON.parse(r.stdout || '{}'); } catch(e) { throw new Error(_t('Resposta inválida ao sincronizar lista negra')); }
					if (data.status === 'error' || data.ok === false) throw new Error((data.message || data.error) ? _t(data.message || data.error) : _t('Falha ao sincronizar lista negra'));
					const added = data.added || 0;
					const total = data.total || 0;
					if (data.blacklist) {
						blacklistTextarea.value = data.blacklist.replace(/,/g, ', ');
					}
					ui.addNotification(null, E('p', {}, [
						added > 0
							? _t('✅ Lista de bloqueios sincronizada: %s novas regras adicionadas sem duplicatas! (%s regras ativas).').replace('%s', added).replace('%s', total)
							: _t('✅ Lista de bloqueios atualizada! Todos os domínios de apostas e golpes já constam na lista (%s regras ativas). Nenhuma duplicata criada.').replace('%s', total)
					]), 'success');
				}).catch(function(err) {
					btn.disabled = false;
					btn.textContent = _t('🔄 Sincronizar Bets & Ameaças');
					ui.addNotification(null, E('p', {}, [_t('Erro ao sincronizar lista negra: %s').replace('%s', _t(err.message))]), 'danger');
				});
			}
		}, [_t('🔄 Sincronizar Bets & Ameaças')]);

		const blacklistText = (f.custom_blacklist || '').replace(/,/g, ', ');
		const blacklistTextarea = E('textarea', {
			class: 'ex-blacklist-input',
			rows: 3,
			style: 'width: 100%; box-sizing: border-box; margin-top: 8px; padding: 8px 10px; border-radius: 8px; background: rgba(0,0,0,.25); border: 1px solid rgba(148,163,184,.25); color: #f8fafc; font-family: monospace; font-size: 0.82rem; resize: vertical; line-height: 1.4;',
			placeholder: _t('Ex: bet365.com, blaze.com, tigrinho.vip, tiktok.com')
		}, [ blacklistText ]);
		blacklistTextarea.value = blacklistText;

		const blacklistBlock = E('div', {
			class: 'ex-device-config-block',
			style: 'margin-top: 12px; padding: 12px; border-radius: 10px; background: rgba(239,68,68,.05); border: 1px solid rgba(239,68,68,.22);'
		}, [
			E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 6px; flex-wrap: wrap;' }, [
				E('strong', { style: 'font-size: 0.88rem; color: #ef4444;' }, [_t('🚫 Bloquear Sites Específicos (Lista Negra da Rede)')]),
				blacklistSyncBtn
			]),
			E('p', { class: 'ex-muted', style: 'margin: 0; font-size: 0.81rem; line-height: 1.4;' }, [
				_t('Corta o domínio principal e todos os seus subdomínios instantaneamente em 0ms para todos os aparelhos da casa. Separe múltiplos domínios por vírgula ou espaço.'),
				E('span', { style: 'display: block; margin-top: 4px; font-size: 0.77rem; color: #94a3b8;' }, [
					_t('💡 O botão baixa e adiciona novos domínios catalogados (Bets, Cassinos e Golpes BR) sem apagar as suas regras existentes e sem duplicar.')
				])
			]),
			blacklistTextarea
		]);

		const whitelistSyncBtn = E('button', {
			class: 'btn cbi-button cbi-button-action',
			style: 'padding: 6px 14px; font-weight: 700; font-size: 0.82rem; background: rgba(59,130,246,.15); border: 1px solid rgba(59,130,246,.35); color: #60a5fa; white-space: nowrap;',
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('🔄 Sincronizando…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-whitelist-sync']).then(function(r) {
					btn.disabled = false;
					btn.textContent = _t('🔄 Sincronizar Regras de Exceção');
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao sincronizar lista branca'));
					let data = {};
					try { data = JSON.parse(r.stdout || '{}'); } catch(e) { throw new Error(_t('Resposta inválida ao sincronizar lista branca')); }
					if (data.status === 'error' || data.ok === false) throw new Error((data.message || data.error) ? _t(data.message || data.error) : _t('Falha ao sincronizar lista branca'));
					const added = data.added || 0;
					const total = data.total || 0;
					if (data.whitelist) {
						whitelistTextarea.value = data.whitelist.replace(/,/g, ', ');
					}
					ui.addNotification(null, E('p', {}, [
						added > 0
							? _t('✅ Lista de exceções sincronizada: %s novas regras adicionadas sem duplicatas! (%s regras ativas).').replace('%s', added).replace('%s', total)
							: _t('✅ Lista atualizada! Todas as regras oficiais já estão ativas (%s regras). Nenhuma duplicata criada.').replace('%s', total)
					]), 'success');
				}).catch(function(err) {
					btn.disabled = false;
					btn.textContent = _t('🔄 Sincronizar Regras de Exceção');
					ui.addNotification(null, E('p', {}, [_t('Erro ao sincronizar lista branca: %s').replace('%s', _t(err.message))]), 'danger');
				});
			}
		}, [_t('🔄 Sincronizar Regras de Exceção')]);

		const whitelistText = (f.custom_whitelist || '').replace(/,/g, ', ');
		const whitelistTextarea = E('textarea', {
			class: 'ex-whitelist-input',
			rows: 3,
			style: 'width: 100%; box-sizing: border-box; margin-top: 8px; padding: 8px 10px; border-radius: 8px; background: rgba(0,0,0,.25); border: 1px solid rgba(148,163,184,.25); color: #f8fafc; font-family: monospace; font-size: 0.82rem; resize: vertical; line-height: 1.4;',
			placeholder: _t('Ex: apple.com, play.google.com, github.com, whatsapp.com, gov.br, bb.com.br')
		}, [ whitelistText ]);
		whitelistTextarea.value = whitelistText;

		const whitelistBlock = E('div', {
			class: 'ex-device-config-block',
			style: 'margin-top: 12px; padding: 12px; border-radius: 10px; background: rgba(59,130,246,.05); border: 1px solid rgba(59,130,246,.22);'
		}, [
			E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 6px; flex-wrap: wrap;' }, [
				E('strong', { style: 'font-size: 0.88rem; color: #38bdf8;' }, [_t('✅ Lista Branca de Serviços Essenciais (Brasil & Mundial)')]),
				whitelistSyncBtn
			]),
			E('p', { class: 'ex-muted', style: 'margin: 0; font-size: 0.81rem; line-height: 1.4;' }, [
				_t('Desbloqueia automaticamente serviços críticos (Apple App Store, Google Play, WhatsApp, GitHub, Gov.br, Bancos BR e PIX) para que filtros agressivos não causem falso-positivos.'),
				E('span', { style: 'display: block; margin-top: 4px; font-size: 0.77rem; color: #94a3b8;' }, [
					_t('💡 O botão compara o que há de novo e adiciona somente as regras faltantes, sem remover suas regras personalizadas e sem criar duplicatas.')
				])
			]),
			whitelistTextarea
		]);

		const modalContent = [
			E('p', {}, [active ? _t('Ajuste a memória RAM alocada e as proteções do bloqueador de anúncios:') : _t('Escolha como deseja ativar o bloqueio de anúncios e rastreadores neste roteador:')]),
			E('div', {
				class: 'ex-device-config-block' + (!isFull ? ' is-restricted' : ''),
				style: 'margin-bottom: 10px; cursor: pointer;' + (!isFull ? ' opacity: 0.88; border: 1px dashed rgba(245, 158, 11, 0.4);' : ''),
				click: function(ev){
					if (!isFull) {
						ui.addNotification(null, E('p', {}, [
							(f.mem_total_mb < 300)
								? _t('O AdGuard Home local exige pelo menos 300 MB de RAM física (detectado: %s MB). Recomendamos a Proteção em Nuvem para este roteador.').replace('%s', f.mem_total_mb)
								: _t('O AdGuard Home local exige pelo menos 15 MB de espaço livre no armazenamento interno para download e instalação (espaço livre atual: %s MB). Libere espaço na Flash para desbloquear a versão completa.').replace('%s', f.overlay_free_mb || Math.round((f.overlay_free_kb || 0) / 1024))
						]), 'warning');
						return;
					}
					if (ev.target && (ev.target.tagName === 'SELECT' || ev.target.tagName === 'INPUT' || ev.target.closest('label.ex-switch'))) return;
					localRadio.checked = true;
					cloudRadio.checked = false;
					updateVisibility();
				}
			}, [
				E('div', { style: 'display: flex; align-items: flex-start; gap: 10px;' }, [
					isFull ? localRadio : E('span', { class: 'ex-pill standby', style: 'font-size: 0.7rem;' }, [_t('BLOQUEADO')]),
					E('div', {}, [
						E('strong', {}, [
							_t('🏋️ Motor Local (AdGuard Home) — Versão Completa'),
							(active && f.mode === 'local') ? E('span', { class: 'ex-pill online', style: 'margin-left: 8px; font-size: 0.72rem; vertical-align: middle;' }, [_t('ATIVO NO ROTEADOR')]) : '',
							!isFull ? E('span', { class: 'ex-pill offline', style: 'margin-left: 8px; font-size: 0.7rem; vertical-align: middle;' }, [
								f.mem_total_mb < 300 ? _t('REQUER 300MB RAM') : _t('REQUER 15MB LIVRES (%sMB DISPONÍVEIS)').replace('%s', f.overlay_free_mb || Math.round((f.overlay_free_kb || 0)/1024))
							]) : ''
						]),
						E('p', { style: 'margin: 4px 0 0 0; font-size: 0.83rem; line-height: 1.4;' }, [
							isFull
								? _t('Roda 100% dentro da memória RAM do seu roteador. Mais de 100.000 regras ativas, cache local em 0ms, DoH criptografado e painel avançado.')
								: (f.mem_total_mb < 300
									? _t('Versão completa com painel local, estatísticas e listas personalizadas. Requer roteador com 300MB+ de RAM (este possui %s MB).').replace('%s', f.mem_total_mb)
									: _t('Versão completa com painel local, estatísticas e listas personalizadas. Requer 15 MB livres no disco interno para baixar o binário (atualmente %s MB livres). Libere espaço para ativar.').replace('%s', f.overlay_free_mb || Math.round((f.overlay_free_kb || 0)/1024)))
						])
					])
				]),
				isFull ? localConfigWrap : ''
			]),
			E('div', {
				class: 'ex-device-config-block',
				style: 'cursor: pointer;',
				click: function(ev){
					if (ev.target && (ev.target.tagName === 'SELECT' || ev.target.tagName === 'INPUT' || ev.target.closest('label.ex-switch'))) return;
					cloudRadio.checked = true;
					localRadio.checked = false;
					updateVisibility();
				}
			}, [
				E('div', { style: 'display: flex; align-items: flex-start; gap: 10px;' }, [
					cloudRadio,
					E('div', {}, [
						E('strong', {}, [
							_t('🪶 Proteção em Nuvem (Anycast Brasil)'),
							(active && f.mode === 'cloud') ? E('span', { class: 'ex-pill online', style: 'margin-left: 8px; font-size: 0.72rem; vertical-align: middle;' }, [_t('ATIVO NO ROTEADOR')]) : ''
						]),
						E('p', { style: 'margin: 4px 0 0 0; font-size: 0.83rem; line-height: 1.4;' }, [
							_t('Ultraleve, consome zero espaço flash. Utiliza servidores seguros no Brasil em conjunto com o super-cache em RAM do dnsmasq.')
						])
					])
				]),
				cloudWrap
			]),
			sharedInterceptBlock,
			blacklistBlock,
			whitelistBlock,
			E('p', { class: 'alert-message warning', style: 'margin-top: 14px;' }, [
				_t('O modo All-Servers do DNS Turbo permanece protegido para que consultas paralelas não vazem requisições não filtradas.')
			]),
			E('div', { class: 'right', style: 'margin-top: 16px; display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
				((typeof f.adguard_installed === 'boolean') ? f.adguard_installed : !!(f.installed || f.local_installed || f.mode === 'local')) ? E('button', {
					class: 'btn cbi-button cbi-button-negative',
					style: 'font-weight: 700;',
					click: function() { closeModal(); self.openAdguardUninstallModal(f); }
				}, [_t('🗑️ Desinstalar AdGuard Home')]) : E('span', {}),
				E('div', { style: 'margin-left: auto; display: flex; gap: 8px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]),
					E('button', {
					class: 'btn cbi-button cbi-button-positive',
					click: function(ev) {
						const b = ev.currentTarget;
						b.disabled = true;
						b.textContent = active ? _t('Salvando…') : _t('Ativando…');
						const mode = localRadio.checked ? 'local' : 'cloud';
						const cacheMb = cacheSelect.value;
						const prot = protMalware.input.checked ? '1' : '0';
						const prov = providerSelect.value;
						const par = (mode === 'local' ? protParental.input.checked : (prov === 'adguard_dns' && cloudParental.input.checked)) ? '1' : '0';
						const ss = protSafeSearch.input.checked ? '1' : '0';
						const cCache = cloudCacheSelect.value;
						const webPort = parseInt(portInput.value, 10) || 3000;
						const ztAcc = protZeroTier.input.checked ? '1' : '0';
						const rawBlacklist = blacklistTextarea.value.trim() || '__CLEAR__';
						const rawWhitelist = whitelistTextarea.value.trim() || '__CLEAR__';
						const nextdnsId = nextdnsIdInput.value.trim();
						const dnsIntercept = protDnsIntercept.input.checked ? '1' : '0';

						const cmd = active ? 'adblock-configure' : 'adblock-enable';
						const args = [cmd, mode, cacheMb, prot, par, ss, prov, cCache, String(webPort), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept];

						fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
							if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao configurar bloqueador'));
							if (r.stdout && r.stdout.trim().charAt(0) === '{') {
								let parsed = {};
								try { parsed = JSON.parse(r.stdout); } catch(e) {}
								if (parsed.status === 'error' || parsed.ok === false) {
									throw new Error((parsed.message || parsed.error) ? _t(parsed.message || parsed.error) : _t('Falha ao configurar bloqueador'));
								}
							}
							closeModal();
							self.confirmFeatureChange('adblock', { active: true, mode: mode },
								active ? _t('Configurações do bloqueador salvas e painel sincronizado!') : _t('Bloqueador de anúncios ativado e painel sincronizado!'), false);
						}).catch(function(e) {
							b.disabled = false;
							b.textContent = active ? _t('Salvar Alterações') : _t('Confirmar e Ativar');
							ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
						});
					}
				}, [active ? _t('Salvar Alterações') : _t('Confirmar e Ativar')])
				])
			])
		];

		ui.showModal(active ? _t('🛡️ Configurações do Bloqueador de Anúncios') : _t('🛡️ Ativar Bloqueador de Anúncios'), modalContent);
	}
};
