// /src/modules/system.js - ARK Router LuCI View Module
const systemMethods = {
	setDashboardLanguage: function(language){
		try {
			if (typeof sessionStorage !== 'undefined') sessionStorage.removeItem('ark_caps');
			if (typeof localStorage !== 'undefined') localStorage.setItem('ark_lang', language);
			if (typeof document !== 'undefined' && document.documentElement) document.documentElement.lang = language;
			if (typeof window !== 'undefined') {
				delete window._arkCapabilities;
				window.dashboardLanguage = language;
			}
			dashboardLanguage = language;
			if (this.capabilities) this.capabilities.language = language;
		} catch(e) {}
		return fs.exec('/usr/sbin/equipe-dashboard-control',['language',language]).then(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar o idioma'));
			window.location.reload();
		}).catch(function(e){
			if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
			ui.addNotification(null,E('p',{},[_t(e.message)]));
		});
	},
	showLanguageModal: function(){
		const current = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage) || ((this.capabilities && this.capabilities.language && this.capabilities.language !== 'auto') ? this.capabilities.language : 'pt-br');
		const languages = [
			{ code: 'pt-br', flag: '🇧🇷', name: 'Português (Brasil)', desc: _t('Idioma nativo padrão do ARK Router') },
			{ code: 'en', flag: '🇺🇸', name: 'English', desc: _t('International English with technical networking terms') },
			{ code: 'es', flag: '🇪🇸', name: 'Español', desc: _t('Español neutro para routers y administración de red') }
		];

		const langCards = languages.map(function(l){
			const isCurrent = (l.code === current);
			return E('div', {
				class: 'ex-card ex-lang-choice-card' + (isCurrent ? ' is-selected' : ''),
				style: 'display:flex; align-items:center; gap:14px; padding:14px; margin-bottom:10px; cursor:pointer; border-radius:12px; border:2px solid ' + (isCurrent ? 'var(--ex-primary-safe, #3b82f6)' : 'rgba(127,127,127,0.2)') + '; background:' + (isCurrent ? 'color-mix(in srgb, var(--ex-primary-safe, #3b82f6) 12%, transparent)' : 'transparent') + '; transition:all 0.15s ease;',
				click: L.bind(function(){
					if (l.code === current) {
						ui.hideModal();
						return;
					}
					ui.hideModal();
					this.setDashboardLanguage(l.code);
				}, this)
			}, [
				E('span', { style: 'font-size:2rem; line-height:1;' }, [l.flag]),
				E('div', { style: 'flex:1; min-width:0;' }, [
					E('strong', { style: 'display:block; font-size:1.05rem;' }, [
						l.name,
						isCurrent ? E('span', { class: 'ex-pill online', style: 'margin-left:8px; font-size:0.75rem;' }, [_t('ATIVO')]) : ''
					]),
					E('small', { class: 'ex-muted' }, [l.desc])
				]),
				E('button', {
					class: 'ex-mini-button ' + (isCurrent ? 'cbi-button-positive' : 'cbi-button-action'),
					style: 'pointer-events:none;'
				}, [isCurrent ? _t('Selecionado') : _t('Selecionar')])
			]);
		}, this);

		ui.showModal(_t('Alterar Idioma do Painel'), [
			E('p', { class: 'ex-muted', style: 'margin-bottom:14px;' }, [
				_t('Escolha o idioma de exibição do ARK Router e da interface administrativa do LuCI:')
			]),
			E('div', { class: 'ex-lang-choices' }, langCards),
			E('div', { class: 'right', style: 'margin-top:14px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])
			])
		]);
	},
	setDashboardTitle: function(title){
		title=String(title||'').trim();return fs.exec('/usr/sbin/equipe-dashboard-control',['title',title]).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar o nome'));ui.addNotification(null,E('p',{},[_t('Nome salvo. Recarregando o painel…')]));window.setTimeout(function(){window.location.reload();},500);}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]));});
	},
	setAppearance: function(mode,primary,secondary){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['appearance',mode,primary,secondary]).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar a aparência'));ui.addNotification(null,E('p',{},[_t('Aparência salva. Recarregando o painel…')]));window.setTimeout(function(){window.location.reload();},500);}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]));});
	},
	changeHttpsRedirect: function(input){
		const desired=!!input.checked;input.checked=!desired;
		ui.showModal(desired?_t('Ativar redirecionamento HTTPS'):_t('Desativar redirecionamento HTTPS'),[E('p',{},[desired?_t('Depois de ativar, o navegador abrirá o painel em HTTPS e poderá exibir um aviso sobre o certificado local.'):_t('O HTTP continuará disponível sem redirecionamento. O HTTPS permanecerá funcionando.')]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){return fs.exec('/usr/sbin/equipe-dashboard-control',['https-redirect',desired?'1':'0']).then(L.bind(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar o HTTPS'));input.checked=desired;input.setAttribute('aria-checked',desired?'true':'false');this.capabilities.https=this.capabilities.https||{};this.capabilities.https.redirect=desired;const panel=input.closest('.ex-https-panel'),summary=panel&&panel.querySelector('.ex-https-summary'),state=panel&&panel.querySelector('.ex-https-switch-state');if(panel)panel.classList.toggle('is-enabled',desired);if(summary)summary.textContent=desired?_t('Ligado • todo acesso HTTP vai para HTTPS'):_t('Desligado • HTTP e HTTPS disponíveis');if(state){state.textContent=desired?_t('ATIVO'):_t('DESLIGADO');state.className='ex-https-switch-state '+(desired?'online':'standby');}ui.hideModal();ui.addNotification(null,E('p',{},[desired?_t('Redirecionamento HTTPS ativado.'):_t('Redirecionamento HTTPS desativado.')]));if(desired&&window.location.protocol!=='https:')window.setTimeout(function(){window.location.href='https://'+window.location.hostname+window.location.pathname;},1600);},this)).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]));});},this)},[_t('Confirmar alteração')])])]);
	},
	showCertificateHelp: function(){
		const https=this.capabilities.https||{}, fingerprint=String(https.ca_fingerprint||'').replace(/(.{4})/g,'$1 ').trim();
		ui.showModal(_t('INSTALAÇÃO DO CERTIFICADO'),[E('p',{class:'alert-message warning'},[_t('Instale apenas em aparelhos administrativos nos quais você confia. Nunca é necessário instalar a chave privada.')]),E('ol',{class:'ex-cert-steps'},[E('li',{},[_t('Windows: abra o arquivo e instale-o em Autoridades de Certificação Raiz Confiáveis.')]),E('li',{},[_t('Android: em Segurança, procure Instalar certificado de CA e selecione o arquivo.')]),E('li',{},[_t('iPhone/iPad: instale o perfil baixado e depois habilite confiança total nos Ajustes de Certificados.')]),E('li',{},[_t('Depois da instalação, feche e abra novamente o navegador e acesse novamente o endereço HTTPS do roteador.')])]),fingerprint?E('p',{class:'ex-cert-fingerprint'},[E('span',{},[_t('Impressão digital SHA-256')]),E('code',{},[fingerprint])]):'',E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')])])]);
	},
	setFeatureHidden: function(key,hidden){
		return this.runFeatureMutation(key, ['feature-hide', key, hidden ? '1' : '0'], { hidden: hidden }, hidden ? _t('Sugestão oculta.') : _t('Sugestão visível.'), false);
	},
	loadFeatureInstallLog: function(key){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['feature-install-log',key]).then(function(r){return String(r.stdout||'').trim();}).catch(function(){return '';});
	},
	renderSelfUpdateResult: function(info){
		const node=document.getElementById('ex-self-update-result'); if(!node)return;
		info=info||{};
		const update=this.capabilities.update||{}, manager=info.manager||update.manager||this.capabilities.package_manager||'opkg';
		const current=info.current||update.current||'—', latest=info.latest||'—';
		const profileUpgrade=!!info.available&&info.profile==='full'&&info.actual_profile!=='full'&&info.actual_profile!=='ap'&&current===latest;
		const state=info.error?_t('Erro: %s').replace('%s', _t(info.error)):(info.available?(profileUpgrade?_t('Upgrade para Full disponível'):_t('Atualização disponível')):_t('Sem atualização mais nova'));
		const stateClass=info.error?'offline':(info.available?'online':'standby');
		const actions=[];
		if(info.available){
			actions.push(E('button',{class:'ex-mini-button','click':L.bind(this.showUpdateConfirmModal,this,info)},[_t('Atualizar agora')]));
		}
		actions.push(E('button',{class:'ex-mini-button','style':'background: rgba(127,127,127,.12);','click':L.bind(this.openManualUpdateModal,this,info)},[_t('📦 Instalar manual/offline')]));

		const children = [
			E('div',{class:'ex-feature-copy'},[
				E('div',{class:'ex-feature-name-row'},[
					E('strong',{},[state]),
					latest && latest !== '—' ? E('span',{class:'ex-pill '+stateClass},[latest]) : ''
				]),
				E('small',{class:'ex-muted'},[_t('Instalada: %s • Perfil: %s → %s').replace('%s', current).replace('%s', info.actual_profile||'—').replace('%s', info.profile||'—')]),
				E('small',{class:'ex-muted'},[_t('Repo: %s').replace('%s', info.repo||(update.repo||'Despensativo/ark-router'))]),
				info.asset?E('code',{},[info.asset]):''
			])
		];

		if(info.error){
			const prof = info.actual_profile || info.profile || this.capabilities.actual_profile || this.capabilities.profile || 'lite';
			const asset = info.asset || ('luci-app-ark-router' + (prof === 'ap' ? '-ap' : (prof === 'full' ? '-full' : '')) + (manager === 'apk' ? '.apk' : '.ipk'));
			const repo = info.repo || update.repo || 'Despensativo/ark-router';
			const dlUrl = info.url || ('https://github.com/' + repo + '/releases/latest/download/' + asset);
			const relUrl = 'https://github.com/' + repo + '/releases/latest';

			children.push(E('div',{class:'ex-manual-update-box'},[
				E('strong',{style:'font-size: 0.8rem; color: #f59e0b;'},[_t('💡 Não conseguiu conectar ao GitHub?')]),
				E('small',{class:'ex-muted'},[_t('Você pode baixar o arquivo do pacote no seu dispositivo e instalá-lo manualmente sem precisar de internet no roteador:')]),
				E('div',{class:'ex-manual-update-actions'},[
					E('a',{class:'ex-feature-link',href:dlUrl,target:'_blank'},[_t('📥 Baixar %s').replace('%s', asset)]),
					E('a',{class:'ex-feature-link',href:relUrl,target:'_blank'},[_t('🔗 Ver Releases')]),
					E('button',{class:'ex-mini-button','click':L.bind(this.openManualUpdateModal,this,info)},[_t('📦 Instalar pacote baixado')])
				])
			]));
		}

		children.push(E('div',{class:'ex-feature-state'},[
			E('div',{class:'ex-feature-actions',style:'flex-wrap: wrap; gap: 8px; margin-top: 6px;'},actions)
		]));

		node.replaceChildren(E('div',{class:'ex-update-card'},[
			E('div',{class:'ex-update-result-row'},children)
		]));
		translateTree(node);
	},
	checkSelfUpdate: function(button, force){
		if(button){button.disabled=true;button.textContent=_t('Verificando…');}
		const node=document.getElementById('ex-self-update-result'); if(node)node.replaceChildren(E('div',{class:'ex-update-card'},[E('small',{class:'ex-muted'},[_t('Consultando GitHub Releases…')])]));
		const args = ['self-update-check'];
		if(force !== false) args.push('force');
		return fs.exec('/usr/sbin/equipe-dashboard-control',args,20000).then(L.bind(function(r){
			if(r.code)throw new Error((r.stderr&&r.stderr.trim())?_t(r.stderr.trim()):_t('Falha ao verificar atualização'));
			let info={};
			try{
				info=JSON.parse(r.stdout||'{}');
			}catch(e){
				const raw = String(r.stdout || '');
				const mLatest = raw.match(/"latest"\s*:\s*"([^"]+)"/);
				const mAvail = raw.match(/"available"\s*:\s*(true|false)/);
				const mUrl = raw.match(/"url"\s*:\s*"([^"]+)"/);
				const mAsset = raw.match(/"asset"\s*:\s*"([^"]+)"/);
				if (mLatest) {
					info = {
						current: (this.capabilities && this.capabilities.update && this.capabilities.update.current) || (typeof window !== 'undefined' && window.ARK_VERSION) || '',
						latest: mLatest[1],
						available: mAvail ? mAvail[1] === 'true' : false,
						url: mUrl ? mUrl[1] : '',
						asset: mAsset ? mAsset[1] : '',
						changelog: '',
						error: '',
						space_ok: true
					};
				} else {
					throw new Error(_t('Resposta de atualização inválida'));
				}
			}
			try{
				localStorage.setItem('ark_last_update_check_time',String(Date.now()));
				localStorage.setItem('ark_last_update_check_data',JSON.stringify(info));
			}catch(e){}
			this.renderSelfUpdateResult(info);
			if(info.available){
				this.showUpdateConfirmModal(info);
			}
		},this)).catch(function(e){if(node)node.replaceChildren(E('div',{class:'ex-update-card'},[E('p',{class:'alert-message warning'},[(e&&e.message)?_t(e.message):_t('Falha ao verificar atualização')])]));}).finally(function(){if(button){button.disabled=false;button.textContent=_t('Verificar atualização');}});
	},
	pollSelfUpdate: function(attempt, liveContainer, updateInfo, errCount){
		const self = this;
		const restoreCloseBtn = function() {
			const modalDialog = document.querySelector('.cbi-modal') || document.querySelector('.modal');
			if (modalDialog) {
				const closeBtn = modalDialog.querySelector('.btn-close, .close, [aria-label="Close"], button.close');
				if (closeBtn) closeBtn.style.display = '';
			}
		};
		return fs.exec('/usr/sbin/equipe-dashboard-control',['self-update-status']).then(L.bind(function(r){
			let raw = String(r.stdout || '').trim();
			let data = { state: raw, percent: 30, message: _t('Atualização em andamento…') };
			if (raw.startsWith('{')) {
				try { data = JSON.parse(raw); } catch(e){}
			}
			const cardNode = document.getElementById('ex-self-update-result');
			const node = liveContainer || cardNode;

			if (data.state === 'done') {
				restoreCloseBtn();
				if (node) {
					node.replaceChildren(E('div', { class: 'ex-update-live-box', style: 'border-color:rgba(16,185,129,0.4);' }, [
						E('div', { style: 'font-size:2.2rem;margin-bottom:8px;' }, ['🎉']),
						E('strong', { style: 'color: #10b981; font-size: 1.15rem; display: block;' }, ['✅ ' + (data.message ? _t(data.message) : _t('Atualização concluída com sucesso!'))]),
						E('p', { class: 'ex-muted', style: 'font-size:0.86rem;margin:8px 0 16px 0;' }, [_t('A nova versão foi instalada e está operacional.')]),
						E('div', { class: 'ex-update-progress-bar-lg' }, [
							E('div', { class: 'ex-update-progress-fill-lg', style: 'width: 100%; background: #10b981;' })
						]),
						E('small', { id: 'ex-update-countdown', class: 'ex-muted', style: 'display: block; margin-top: 12px; font-weight:700; color:#38bdf8;' }, [_t('Recarregando a página em 3 segundos…')])
					]));
				}
				let seconds = 3;
				const timer = window.setInterval(function(){
					seconds--;
					const el = document.getElementById('ex-update-countdown');
					if (el) el.textContent = _t('Recarregando a página em %s segundo(s)…').replace('%s', seconds);
					if (seconds <= 0) {
						window.clearInterval(timer);
						try {
							if (typeof sessionStorage !== 'undefined') sessionStorage.clear();
							if (typeof localStorage !== 'undefined') {
								localStorage.removeItem('ark_caps');
								localStorage.removeItem('ark_last_update_check_data');
								localStorage.removeItem('ark_last_update_check_time');
							}
						} catch(e) {}
						window.location.href = window.location.pathname + '?_ts=' + Date.now() + window.location.hash;
					}
				}, 1000);
				return;
			}
			if (data.state === 'error' || attempt > 180) {
				restoreCloseBtn();
				return fs.exec('/usr/sbin/equipe-dashboard-control',['self-update-log']).then(L.bind(function(log){
					const lines = String(log.stdout||'').split(/\r?\n/).map(function(line){return line.trim();}).filter(Boolean);
					const detail = lines.length ? lines.slice(-5).map(function(line){return _t(line);}).join(' | ') : _t('A atualização não foi concluída.');
					if (node) {
						node.replaceChildren(E('div', { class: 'ex-update-live-box', style: 'border-color:rgba(239,68,68,0.4);' }, [
							E('div', { style: 'font-size:2.2rem;margin-bottom:8px;' }, ['⚠️']),
							E('strong', { style: 'color:#ef4444;font-size:1.1rem;display:block;' }, [_t('A atualização não pôde ser concluída')]),
							E('p', { style: 'font-size:0.85rem;color:#fca5a5;margin:8px 0 16px 0;text-align:left;max-height:140px;overflow-y:auto;background:rgba(0,0,0,0.3);padding:8px;border-radius:6px;' }, [detail]),
							E('div', { style: 'display:flex;justify-content:center;gap:10px;margin-top:14px;' }, [
								E('button', { class: 'btn cbi-button cbi-button-neutral', click: ui.hideModal }, [_t('Fechar')]),
								updateInfo ? E('button', { class: 'btn cbi-button cbi-button-action', click: L.bind(function() {
									this.showUpdateConfirmModal(updateInfo);
								}, this) }, [_t('Tentar Novamente')]) : ''
							])
						]));
					}
					ui.addNotification(null, E('p',{},[detail]), 'danger');
				}, this)).catch(function() {
					ui.addNotification(null, E('p', {}, [_t('A atualização não foi concluída.')]), 'danger');
				});
			}
			if (node) {
				const pct = data.percent || Math.min(15 + attempt * 2, 90);
				const msg = data.message ? _t(data.message) : _t('Atualização em andamento…');
				node.replaceChildren(E('div', { class: 'ex-update-live-box' }, [
					E('div', { class: 'ex-update-live-title' }, [
						E('span', { class: 'ex-spinner-inline', style: 'width:18px;height:18px;border-width:3px;' }),
						E('strong', {}, [_t('Atualizando ARK Router…')])
					]),
					E('p', { class: 'ex-muted', style: 'font-size:0.86rem;margin:6px 0 14px 0;' }, [
						_t('Por favor, não desligue o aparelho nem feche esta janela.')
					]),
					E('div', { class: 'ex-update-progress-bar-lg' }, [
						E('div', { class: 'ex-update-progress-fill-lg', style: 'width: ' + pct + '%;' })
					]),
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center; margin-top: 10px; font-size:0.86rem;' }, [
						E('small', { style: 'font-weight: 700; color:#38bdf8;' }, [msg]),
						E('small', { class: 'ex-muted', style: 'font-variant-numeric: tabular-nums; font-weight: 750;' }, [pct + '%'])
					]),
					E('div', { style: 'margin-top:16px;padding:8px 12px;background:rgba(0,0,0,0.22);border-radius:8px;font-size:0.78rem;color:#94a3b8;display:flex;justify-content:space-around;' }, [
						E('span', {}, [_t('🛡️ Backup ativo')]),
						E('span', {}, [_t('🔒 Configurações salvas')]),
						E('span', {}, [_t('🌐 Conexões operando')])
					])
				]));
			}
			window.setTimeout(L.bind(this.pollSelfUpdate, this, attempt + 1, liveContainer, updateInfo, 0), 1500);
		}, this)).catch(function(err) {
			const nextErr = (errCount || 0) + 1;
			if (nextErr < 8) {
				window.setTimeout(L.bind(self.pollSelfUpdate, self, attempt + 1, liveContainer, updateInfo, nextErr), 2000);
				return;
			}
			restoreCloseBtn();
			const cardNode = document.getElementById('ex-self-update-result');
			const node = liveContainer || cardNode;
			const msg = (err && err.message) ? _t(err.message) : _t('Conexão perdida durante a atualização. Recarregue a página para verificar a versão instalada.');
			if (node) {
				node.replaceChildren(E('div', { class: 'ex-update-live-box', style: 'border-color:rgba(245,158,11,0.45);' }, [
					E('div', { style: 'font-size:2.2rem;margin-bottom:8px;' }, ['⚠️']),
					E('strong', { style: 'color:#f59e0b;font-size:1.05rem;display:block;' }, [_t('Conexão interrompida durante o acompanhamento')]),
					E('p', { style: 'font-size:0.85rem;color:#fde68a;margin:8px 0 16px 0;' }, [msg]),
					E('div', { style: 'display:flex;justify-content:center;gap:10px;margin-top:14px;' }, [
						E('button', { class: 'btn cbi-button cbi-button-neutral', click: ui.hideModal }, [_t('Fechar')]),
						E('button', { class: 'btn cbi-button cbi-button-action', click: function() { window.location.reload(); } }, [_t('Recarregar página')])
					])
				]));
			}
			ui.addNotification(null, E('p', {}, [msg]), 'warning');
		});
	},
	showUpdateConfirmModal: function(info){
		info=info||{};
		const self=this;
		const update=this.capabilities.update||{};
		const current=info.current||update.current||'—';
		const latest=info.latest||'—';
		const manager=info.manager||update.manager||this.capabilities.package_manager||'apk';
		const prof=info.actual_profile||info.profile||this.capabilities.actual_profile||this.capabilities.profile||'lite';
		const asset=info.asset||('luci-app-ark-router'+(prof==='ap'?'-ap':(prof==='full'?'-full':''))+'.'+(manager==='apk'?'apk':'ipk'));
		const isSameVersion = (current && latest && current !== '—' && latest !== '—' && current === latest);

		const overlayFreeKb=Number(info.overlay_free_kb||0);
		const overlayFreeMb=(overlayFreeKb/1024).toFixed(1);
		const needOverlayKb=Number(info.need_overlay_kb||650);
		const tmpFreeKb=Number(info.tmp_free_kb||0);
		const tmpFreeMb=(tmpFreeKb/1024).toFixed(0);
		const spaceOk=(info.space_ok!==false)&&(overlayFreeKb>=needOverlayKb);
		const spaceWarning=info.space_warning||(overlayFreeKb>=needOverlayKb&&overlayFreeKb<1200);

		// Formatador de Changelog
		const rawChangelog=info.changelog||'';
		let changelogEls=[];
		if(rawChangelog.trim()){
			const lines=rawChangelog.split(/\r?\n/).map(function(l){return l.trim();}).filter(Boolean);
			lines.forEach(function(line){
				if(line.startsWith('###')||line.startsWith('##')){
					changelogEls.push(E('strong',{style:'display:block;margin:10px 0 4px 0;color:#3b82f6;font-size:0.95rem;'},[line.replace(/^#+\s*/,'')]));
				}else if(line.startsWith('•')||line.startsWith('-')||line.startsWith('*')){
					const clean=line.replace(/^[•\-\*]\s*/,'').replace(/\*\*(.*?)\*\*/g,'$1');
					changelogEls.push(E('div',{style:'display:flex;gap:8px;margin:4px 0;font-size:0.85rem;line-height:1.4;'},[
						E('span',{style:'color:#10b981;'},['•']),
						E('span',{},[clean])
					]));
				}else{
					changelogEls.push(E('p',{style:'margin:4px 0;font-size:0.85rem;line-height:1.4;'},[line.replace(/\*\*(.*?)\*\*/g,'$1')]));
				}
			});
		}else{
			changelogEls.push(E('p',{class:'ex-muted',style:'font-size:0.85rem;font-style:italic;'},[
				_t('Melhorias de desempenho, estabilidade de conexão e correções gerais do ecossistema ARK Router.')
			]));
		}

		// Diagnostico de Armazenamento Flash e RAM com ponto de corte no limite
		let storageBadgeText = _t('ESPAÇO SUFICIENTE');
		let storageBadgeClass = 'badge-green';
		let storageDesc = _t('Armazenamento seguro: %s MB livres na partição Flash (ponto de corte mínimo: %s KB).').replace('%s', overlayFreeMb).replace('%s', needOverlayKb);
		let storageBorderColor = 'rgba(16, 185, 129, 0.3)';
		let storageBg = 'rgba(16, 185, 129, 0.06)';

		if (!spaceOk) {
			storageBadgeText = _t('ESPAÇO INSUFICIENTE NA FLASH');
			storageBadgeClass = 'badge-red';
			storageDesc = _t('Apenas %s KB livres na partição Flash. O ponto de corte mínimo é de %s KB para evitar travamento ou corrupção de sistema. Atualização bloqueada por segurança.').replace('%s', overlayFreeKb).replace('%s', needOverlayKb);
			storageBorderColor = 'rgba(239, 68, 68, 0.4)';
			storageBg = 'rgba(239, 68, 68, 0.08)';
		} else if (spaceWarning) {
			storageBadgeText = _t('NO LIMITE DE SEGURANÇA');
			storageBadgeClass = 'badge-yellow';
			storageDesc = _t('Armazenamento compacto: %s MB livres (ponto de corte mínimo: %s KB). A atualização prosseguirá substituindo os arquivos existentes.').replace('%s', overlayFreeMb).replace('%s', needOverlayKb);
			storageBorderColor = 'rgba(245, 158, 11, 0.4)';
			storageBg = 'rgba(245, 158, 11, 0.08)';
		}

		const storageCard = E('div', {
			class: 'ex-device-config-block',
			style: 'padding:12px 14px;margin:12px 0;border-radius:10px;border:1px solid ' + storageBorderColor + ';background:' + storageBg + ';'
		}, [
			E('div', { style: 'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;' }, [
				E('strong', { style: 'font-size:0.9rem;display:flex;align-items:center;gap:6px;' }, [
					_t('💾 Diagnóstico de Espaço em Disco'),
					E('span', { class: 'ex-perf-badge ' + storageBadgeClass }, [(spaceOk ? (spaceWarning ? '⚠️ ' : '✅ ') : '❌ ') + storageBadgeText])
				]),
				E('small', { class: 'ex-muted' }, [_t('RAM (/tmp): %s MB livres').replace('%s', tmpFreeMb)])
			]),
			E('p', { style: 'margin:8px 0 0 0;font-size:0.84rem;line-height:1.4;' }, [storageDesc]),
			(!spaceOk) ? E('div', { style: 'margin-top:10px;display:flex;justify-content:flex-start;' }, [
				E('button', {
					class: 'ex-mini-button',
					type: 'button',
					style: 'padding:6px 14px;font-weight:700;',
					click: function() {
						ui.hideModal();
						fs.exec('/usr/sbin/equipe-dashboard-control', ['system-storage-purge']).then(function(r) {
							if (r && r.code) throw new Error((r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao otimizar espaço na Flash'));
							ui.addNotification(null, E('p', {}, [_t('Espaço Flash otimizado! Verificando novamente…')]));
							self.checkSelfUpdate(null, true);
						}).catch(function(e) {
							ui.addNotification(null, E('p', {}, [(e && e.message) ? _t(e.message) : _t('Falha ao otimizar espaço na Flash')]), 'danger');
						});
					}
				}, [_t('🧹 Otimizar Espaço Flash Agora')])
			]) : ''
		]);

		const confirmLabel = spaceOk
			? (isSameVersion ? _t('🔄 Reinstalar / Reparar v%s').replace('%s', latest) : _t('🚀 Confirmar e Atualizar'))
			: _t('Espaço Insuficiente');

		const confirmBtn = E('button', {
			class: 'btn cbi-button ' + (spaceOk ? 'cbi-button-positive' : 'cbi-button-neutral'),
			disabled: (!spaceOk) ? '' : null,
			style: 'font-weight:750;',
			click: L.bind(function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.innerHTML = '<span class="ex-spinner-inline"></span> ' + _t('Iniciando…');
				try {
					if (typeof sessionStorage !== 'undefined') sessionStorage.removeItem('ark_caps');
					if (typeof localStorage !== 'undefined') {
						localStorage.removeItem('ark_caps');
						localStorage.removeItem('ark_last_update_check_data');
						localStorage.removeItem('ark_last_update_check_time');
					}
				} catch(e) {}

				const modalDialog = document.querySelector('.cbi-modal') || document.querySelector('.modal');
				let liveContainer = null;
				if (modalDialog) {
					const closeBtn = modalDialog.querySelector('.btn-close, .close, [aria-label="Close"], button.close');
					if (closeBtn) closeBtn.style.display = 'none';
					liveContainer = modalDialog.querySelector('.cbi-modal-body') || modalDialog;
					liveContainer.replaceChildren(E('div', { class: 'ex-update-live-box' }, [
						E('div', { class: 'ex-update-live-title' }, [
							E('span', { class: 'ex-spinner-inline', style: 'width:18px;height:18px;border-width:3px;' }),
							E('strong', {}, [_t('Iniciando atualização do ARK Router…')])
						]),
						E('p', { class: 'ex-muted', style: 'font-size:0.86rem;margin-top:6px;' }, [_t('Estabelecendo conexão e preparando ambiente…')])
					]));
				}

				const allowForceReinstall = !!(info.force || isSameVersion);
				const cmdArgs = allowForceReinstall ? ['self-update-start', 'force'] : ['self-update-start'];

				fs.exec('/usr/sbin/equipe-dashboard-control', cmdArgs).then(L.bind(function(r) {
					if (r.code) throw new Error((r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao iniciar atualização'));
					this.pollSelfUpdate(0, liveContainer, info);
				}, this)).catch(L.bind(function(e) {
					if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel recarregará quando o roteador concluir a atualização.'), 4500)) return;
					const errText = (e && e.message) ? _t(e.message) : _t('Falha ao iniciar atualização');
					if (liveContainer) {
						liveContainer.replaceChildren(E('div', { class: 'ex-update-live-box', style: 'border-color:rgba(239,68,68,0.4);' }, [
							E('strong', { style: 'color:#ef4444;font-size:1.05rem;display:block;' }, [_t('Erro ao iniciar atualização')]),
							E('p', { style: 'font-size:0.85rem;color:#fca5a5;margin:8px 0 16px 0;' }, [errText]),
							E('button', { class: 'btn cbi-button cbi-button-neutral', click: ui.hideModal }, [_t('Fechar')])
						]));
					} else {
						ui.addNotification(null, E('p', {}, [errText]), 'danger');
					}
				}, this));
			}, this)
		}, [confirmLabel]);

		const promptMsg = isSameVersion
			? _t('Você já está com a versão v%s instalada. Deseja reinstalar ou reparar o pacote agora?').replace('%s', latest)
			: _t('Deseja realmente atualizar o ARK Router para a versão v%s agora?').replace('%s', latest);

		const modalContent = [
			E('div', { style: 'display:flex;justify-content:space-between;align-items:center;margin-bottom:12px;padding-bottom:10px;border-bottom:1px solid rgba(255,255,255,0.08);flex-wrap:wrap;gap:8px;' }, [
				E('div', { style: 'display:flex;align-items:center;gap:8px;' }, [
					E('span', { style: 'font-size:0.85rem;color:#94a3b8;' }, [_t('Versão Instalada:')]),
					E('strong', { class: 'ex-pill standby', style: 'padding:4px 10px;' }, ['v' + current]),
					E('span', { style: 'color:#94a3b8;' }, ['➔']),
					E('span', { style: 'font-size:0.85rem;color:#10b981;font-weight:700;' }, [isSameVersion ? _t('Status:') : _t('Nova Versão:')]),
					E('strong', { class: 'ex-pill online', style: 'padding:4px 10px;' }, [isSameVersion ? ('v' + latest + ' ' + _t('(Atual)')) : ('v' + latest)])
				]),
				E('code', { style: 'font-size:0.82rem;font-weight:700;' }, [asset])
			]),

			E('div', { class: 'ex-device-config-block', style: 'margin-bottom:12px;' }, [
				E('strong', { style: 'font-size:0.9rem;display:block;margin-bottom:6px;' }, [_t('📋 O que há de novo na versão v%s:').replace('%s', latest)]),
				E('div', { style: 'max-height:220px;overflow-y:auto;padding:10px 14px;background:rgba(0,0,0,0.22);border-radius:8px;border:1px solid rgba(255,255,255,0.06);' }, changelogEls)
			]),

			storageCard,

			E('div', { class: 'ex-device-config-block', style: 'margin-bottom:14px;background:rgba(59,130,246,0.06);border-color:rgba(59,130,246,0.2);' }, [
				E('strong', { style: 'font-size:0.88rem;color:#3b82f6;' }, [_t('🛡️ Blindagem & Garantias de Segurança:')]),
				E('ul', { style: 'margin:6px 0 0 16px;padding:0;font-size:0.82rem;color:#cbd5e1;line-height:1.45;' }, [
					E('li', {}, [_t('Backup automático de segurança das configurações antes da gravação.')]),
					E('li', {}, [_t('Senhas, redes Wi-Fi, regras de firewall e conexões são 100% preservadas.')]),
					E('li', {}, [_t('Zero interrupção de tráfego de internet durante o processo.')])
				])
			]),

			E('p', { style: 'font-size:0.92rem;font-weight:700;text-align:center;margin:14px 0 8px 0;' }, [promptMsg]),

			E('div', { style: 'display:flex;justify-content:flex-end;gap:10px;margin-top:14px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', click: ui.hideModal }, [_t('Cancelar')]),
				confirmBtn
			])
		];

		ui.showModal(_t('🚀 Atualização do ARK Router'), modalContent);
		translateTree(document.querySelector('.cbi-modal') || document.body);
	},
	startSelfUpdate: function(info){
		return this.showUpdateConfirmModal(info);
	},
	checkBackgroundUpdate: function(){
		const self=this;
		const now=Date.now();
		const curVer = (this.capabilities && this.capabilities.update && this.capabilities.update.current) || (typeof window !== 'undefined' && window.ARK_VERSION) || (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '');
		const lastCheckTime=Number(localStorage.getItem('ark_last_update_check_time')||0);
		const cachedDataStr=localStorage.getItem('ark_last_update_check_data');

		if(now-lastCheckTime<43200000&&cachedDataStr){
			try{
				const data=JSON.parse(cachedDataStr);
				if (data && curVer && (data.current !== curVer || data.latest === curVer)) {
					localStorage.removeItem('ark_last_update_check_data');
					localStorage.removeItem('ark_last_update_check_time');
				} else if(data&&data.available){
					self.renderUpdateBanner(data);
					return;
				} else {
					return;
				}
			}catch(e){}
		}

		window.setTimeout(function(){
			fs.exec('/usr/sbin/equipe-dashboard-control',['self-update-check']).then(function(r){
				if(r.code)return;
				let info={};
				try{
					info=JSON.parse(r.stdout||'{}');
				}catch(e){
					const raw = String(r.stdout || '');
					const mLatest = raw.match(/"latest"\s*:\s*"([^"]+)"/);
					const mAvail = raw.match(/"available"\s*:\s*(true|false)/);
					if (mLatest) {
						info = {
							latest: mLatest[1],
							available: mAvail ? mAvail[1] === 'true' : false
						};
					} else {
						return;
					}
				}
				localStorage.setItem('ark_last_update_check_time',String(Date.now()));
				localStorage.setItem('ark_last_update_check_data',JSON.stringify(info));
				if(info&&info.available&&(!curVer || info.latest !== curVer)){
					self.renderUpdateBanner(info);
				}
			}).catch(function(){});
		},4500);
	},
	renderUpdateBanner: function(info){
		const curVer = (this.capabilities && this.capabilities.update && this.capabilities.update.current) || (typeof window !== 'undefined' && window.ARK_VERSION) || (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '');
		if(!info||!info.available||!info.latest||(curVer && info.latest === curVer))return;
		const dismissed=localStorage.getItem('ark_dismissed_update');
		if(dismissed===info.latest)return;

		const container=document.getElementById('ex-update-banner-container');
		if(!container)return;

		const banner=E('div',{
			class:'ex-update-banner',
			style:'display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap;padding:12px 18px;margin:12px 0 16px 0;border-radius:12px;background:linear-gradient(90deg,rgba(59,130,246,0.12) 0%,rgba(139,92,246,0.12) 100%);border:1px solid rgba(59,130,246,0.35);box-shadow:0 4px 16px rgba(0,0,0,0.15);'
		},[
			E('div',{style:'display:flex;align-items:center;gap:12px;'},[
				E('span',{style:'font-size:1.4rem;'},['🚀']),
				E('div',{},[
					E('div',{style:'display:flex;align-items:center;gap:8px;'},[
						E('strong', { style: 'font-size:0.95rem;' }, [_t('Nova versão disponível: ARK Router v%s').replace('%s', info.latest)]),
						E('span', { class: 'ex-pill online', style: 'padding:2px 8px;font-size:0.75rem;font-weight:700;' }, [_t('ATUALIZAÇÃO')])
					]),
					E('small', { class: 'ex-muted', style: 'display:block;margin-top:2px;' }, [
						_t('Versão atual: v%s').replace('%s', info.current || '—') + ' • ' + _t('Atualização com backup de segurança automático.')
					])
				])
			]),
			E('div', { style: 'display:flex;align-items:center;gap:8px;' }, [
				E('button', {
					class: 'ex-mini-button',
					type: 'button',
					style: 'padding:8px 14px;font-weight:750;font-size:0.85rem;',
					click: L.bind(function() {
						this.showUpdateConfirmModal(info);
					}, this)
				}, [_t('Ver Novidades & Atualizar')]),
				E('button', {
					class: 'ex-mini-button',
					type: 'button',
					style: 'padding:8px 12px;background:rgba(127,127,127,0.15);color:#94a3b8;font-size:0.82rem;',
					title: _t('Ocultar aviso para esta versão'),
					click: function() {
						localStorage.setItem('ark_dismissed_update', info.latest);
						banner.style.transition = 'all 0.3s ease';
						banner.style.opacity = '0';
						banner.style.transform = 'translateY(-10px)';
						window.setTimeout(function() { banner.remove(); }, 300);
					}
				}, [_t('Ocultar ✕')])
			])
		]);

		container.replaceChildren(banner);
		translateTree(container);
	},
	openManualUpdateModal: function(info){
		info=info||{};
		const update=this.capabilities.update||{}, manager=info.manager||update.manager||this.capabilities.package_manager||'opkg';
		const ext=(manager==='apk')?'.apk':'.ipk';
		const prof = info.actual_profile || info.profile || this.capabilities.actual_profile || this.capabilities.profile || 'lite';
		const asset = info.asset || ('luci-app-ark-router' + (prof === 'ap' ? '-ap' : (prof === 'full' ? '-full' : '')) + ext);
		const repo=info.repo||update.repo||'Despensativo/ark-router';
		const dlUrl=info.url || ('https://github.com/' + repo + '/releases/latest/download/' + asset);
		const relUrl='https://github.com/' + repo + '/releases/latest';
		const self=this;

		ui.showModal(_t('Instalação Manual / Offline do ARK Router'),[
			E('p',{},[_t('Se a consulta online falhar ou o roteador não tiver internet no momento, você pode baixar o pacote pelo celular ou PC e instalá-lo manualmente aqui:')]),
			E('div',{class:'ex-manual-update-box',style:'margin: 12px 0;'},[
				E('strong',{style:'font-size: 0.88rem;'},[_t('Pacote compatível com este roteador:')]),
				E('div',{style:'display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin: 4px 0;'},[
					E('code',{style:'font-size: 0.85rem; font-weight: 700;'},[asset]),
					E('span',{class:'ex-pill online'},[manager])
				]),
				E('div',{class:'ex-manual-update-actions',style:'margin-top: 6px;'},[
					E('a',{class:'ex-feature-link',href:dlUrl,target:'_blank'},[_t('📥 Baixar pacote direto (%s)').replace('%s', asset)]),
					E('a',{class:'ex-feature-link',href:relUrl,target:'_blank'},[_t('🔗 Abrir GitHub Releases')])
				])
			]),
			E('p',{class:'alert-message info',style:'margin-top: 10px;'},[_t('Selecione o arquivo (%s). O sistema criará backup de segurança automático, preservará todas as configurações de Wi-Fi e rede, e aplicará com logs e barra de progresso em tempo real.').replace('%s', ext)]),
			E('div',{class:'right',style:'margin-top: 16px;'},[
				E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',
				E('button',{class:'btn cbi-button cbi-button-action important','click':function(){
					closeModal();
					self.startManualPackageUpload(asset, manager);
				}},[_t('Selecionar arquivo e instalar')])
			])
		]);
	},
	startManualPackageUpload: function(expectedAsset, manager){
		const targetPath = (manager === 'apk') ? '/tmp/upload.apk' : '/tmp/upload.ipk';
		const self = this;
		ui.uploadFile(targetPath).then(function(reply){
			const filename = (reply && reply.name) ? reply.name : (expectedAsset || _t('pacote'));
			ui.showModal(_t('Confirmar Instalação Manual'),[
				E('p',{},[_t('Arquivo carregado com sucesso:') + ' ', E('strong',{},[filename])]),
				E('p',{class:'alert-message warning'},[_t('A instalação criará backup automático, substituirá com segurança os arquivos da versão e recarregará a interface web. Configurações de rede serão preservadas.')]),
				E('div',{class:'right'},[
					E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',
					E('button',{class:'btn cbi-button cbi-button-positive','click':function(){
						closeModal();
						ui.addNotification(null,E('p',{},[_t('Instalação manual iniciada. O painel avisará quando terminar.')]));
						return fs.exec('/usr/sbin/equipe-dashboard-control',['manual-update-start', targetPath]).then(function(r){
							if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar instalação manual'));
							self.pollSelfUpdate(0);
						}).catch(function(e){
							if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
							ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');
						});
					}},[_t('Confirmar e Instalar')])
				])
			]);
		}).catch(function(err){
			if(err && err.message && err.message.includes('cancelled')) return;
			ui.addNotification(null, E('p',{},[_t('Upload cancelado ou falhou: %s').replace('%s', err && err.message ? _t(err.message) : '')]), 'warning');
		});
	},
	selfUpdatePanel: function(){
		const update=this.capabilities.update||{}, manager=update.manager||this.capabilities.package_manager||'—';
		const asuEnabled = !!(update.asu_check);

		const asuStatePill = E('strong', { class: 'ex-device-switch-state ' + (asuEnabled ? 'online' : 'standby') }, [
			asuEnabled ? _t('LIGADA (AVISOS ATIVOS)') : _t('DESLIGADA (RECOMENDADO)')
		]);

		const asuDesc = E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [
			asuEnabled 
				? _t('⚠️ O painel buscará atualizações do OpenWrt genérico a cada login. Atenção: atualizar por lá remove o ARK Router.')
				: _t('✅ Pop-ups do OpenWrt genérico bloqueados para evitar que o ARK Router seja sobrescrito por engano.')
		]);

		const asuToggleInput = E('input', {
			type: 'checkbox',
			checked: asuEnabled ? '' : null,
			change: L.bind(function(ev) {
				const input = ev.currentTarget;
				const desired = !!input.checked;
				input.disabled = true;
				asuStatePill.textContent = desired ? _t('LIGADA (AVISOS ATIVOS)') : _t('DESLIGADA (RECOMENDADO)');
				asuStatePill.className = 'ex-device-switch-state ' + (desired ? 'online' : 'standby');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['asu-check-toggle', desired ? '1' : '0']).then(L.bind(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar preferência'));
					if (this.capabilities && this.capabilities.update) {
						this.capabilities.update.asu_check = desired;
					}
					input.disabled = false;
					asuDesc.textContent = desired 
						? _t('⚠️ O painel buscará atualizações do OpenWrt genérico a cada login. Atenção: atualizar por lá remove o ARK Router.')
						: _t('✅ Pop-ups do OpenWrt genérico bloqueados para evitar que o ARK Router seja sobrescrito por engano.');
					ui.addNotification(null, E('p', {}, [desired ? _t('Verificação do OpenWrt ativada. Pop-ups do OpenWrt genérico serão exibidos no login.') : _t('Verificação do OpenWrt desativada. O ARK Router está protegido contra sobrescrita.')]));
				}, this)).catch(L.bind(function(err) {
					input.checked = !desired;
					input.disabled = false;
					asuStatePill.textContent = (!desired) ? _t('LIGADA (AVISOS ATIVOS)') : _t('DESLIGADA (RECOMENDADO)');
					asuStatePill.className = 'ex-device-switch-state ' + ((!desired) ? 'online' : 'standby');
					ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
				}, this));
			}, this)
		});

		const asuSwitchControl = E('div', {
			class: 'ex-device-switch-control',
			style: 'cursor: pointer; user-select: none;',
			click: function(ev) {
				ev.preventDefault();
				ev.stopPropagation();
				if (asuToggleInput.disabled) return;
				asuToggleInput.checked = !asuToggleInput.checked;
				asuToggleInput.dispatchEvent(new Event('change', { bubbles: true }));
			}
		}, [
			asuStatePill,
			E('label', { class: 'ex-switch', style: 'pointer-events: none;' }, [
				asuToggleInput,
				E('span', { class: 'ex-switch-slider' })
			])
		]);

		const asuRow = E('div', { class: 'ex-asu-toggle-row', style: 'margin-top: 14px; padding: 12px 14px; background: rgba(127,127,127,0.06); border-radius: 8px; display: flex; align-items: center; justify-content: space-between; gap: 12px;' }, [
			E('div', { style: 'flex: 1;' }, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
					E('strong', {}, [_t('Verificação do OpenWrt Base')]),
					E('span', { class: 'ex-pill standby', style: 'font-size: 0.7rem;' }, ['Attended Sysupgrade'])
				]),
				asuDesc
			]),
			asuSwitchControl
		]);

		return E('section',{class:'ex-update-panel'},[
			E('div',{class:'ex-update-header'},[
				E('div',{},[
					E('strong',{},[_t('Atualização do ARK Router')]),
					E('small',{class:'ex-muted'},[_t('Verifica o GitHub Releases e instala com segurança após confirmação.')])
				]),
				E('span',{class:'ex-pill '+(manager==='none'?'offline':'online')},[manager])
			]),
			E('div',{class:'ex-update-cards-grid'},[
				E('div',{class:'ex-update-card'},[
					E('div',{class:'ex-feature-copy'},[
						E('div',{class:'ex-feature-name-row'},[
							E('strong',{},[_t('Versão instalada:') + ' ']),
							E('span',{class:'ex-pill online'},[update.current||window.ARK_VERSION||'1.5.6'])
						]),
						E('small',{class:'ex-muted'},[_t('Repositório: %s').replace('%s', update.repo||'Despensativo/ark-router')]),
						E('small',{class:'ex-muted'},[_t('Gerenciador: %s').replace('%s', manager)])
					]),
					E('div',{class:'ex-feature-actions',style:'margin-top: 8px; flex-wrap: wrap; gap: 8px;'},[
						E('button',{class:'ex-mini-button','click':L.bind(function(ev){this.checkSelfUpdate(ev.currentTarget,true);},this)},[_t('Verificar atualização')]),
						E('button',{class:'ex-mini-button','style':'background: rgba(127,127,127,.12);','click':L.bind(this.openManualUpdateModal,this)},[_t('📦 Instalar manual/offline')])
					])
				]),
				E('div',{id:'ex-self-update-result',class:'ex-update-result'},[
					E('div',{class:'ex-update-card'},[
						E('div',{class:'ex-feature-copy'},[
							E('strong',{},[_t('Status de atualização')]),
							E('small',{class:'ex-muted'},[_t('Nenhuma verificação executada nesta sessão.')]),
							E('small',{class:'ex-muted'},[_t('Clique em "Verificar atualização" ou use a opção manual abaixo se estiver sem internet no aparelho.')])
						]),
						E('div',{class:'ex-feature-actions',style:'margin-top: 8px;'},[
							E('button',{class:'ex-mini-button','click':L.bind(this.openManualUpdateModal,this)},[_t('Instalar pacote offline')])
						])
					])
				])
			]),
			this.kernelOtaPanel(),
			asuRow
		]);
	},
	pollFeatureInstall: function(key,attempt,errCount){
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control',['feature-install-status',key]).then(L.bind(function(r){
			const state=String(r.stdout||'').trim();
			if(state==='done'){
				ui.addNotification(null,E('p',{},[key==='speedtest'?_t('Medidor pronto na memória. Recarregando o painel…'):_t('Recurso instalado com sucesso. Recarregando o painel…')]));
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				window.setTimeout(function(){window.location.reload();},1200);
				return;
			}
			if(state==='error'||attempt>150){
				return this.loadFeatureInstallLog(key).then(function(log){
					const lines=(log||'').split(/\r?\n/).map(function(line){return line.trim();}).filter(Boolean);
					const detail=lines.length ? lines.slice(-4).map(function(line){return _t(line);}).join(' | ') : _t('A instalação não foi concluída.');
					ui.addNotification(null,E('p',{},[detail]),'danger');
				}).catch(function(){
					ui.addNotification(null,E('p',{},[_t('A instalação não foi concluída.')]),'danger');
				});
			}
			window.setTimeout(L.bind(this.pollFeatureInstall,this,key,attempt+1,0),2000);
		},this)).catch(function(err){
			const nextErr = (errCount || 0) + 1;
			if (nextErr < 8) {
				window.setTimeout(L.bind(self.pollFeatureInstall, self, key, attempt + 1, nextErr), 2500);
				return;
			}
			ui.addNotification(null, E('p', {}, [(err && err.message) ? _t(err.message) : _t('Conexão perdida ao acompanhar a instalação. Recarregue a página para verificar o status.')]), 'warning');
		});
	},
	showPackageInstallProgressModal: function(opts){
		opts = opts || {};
		const title = opts.title || _t('Instalando Pacotes e Recursos');
		const stageCmd = opts.stageCmd || 'feature-install-missing-stage';
		const logCmd = opts.logCmd || 'feature-install-missing-log';
		const statusCmd = opts.statusCmd || 'feature-install-missing-status';
		const successMsg = opts.successMsg || _t('Instalação concluída com sucesso!');

		const stepBadge = E('span', { class: 'ex-install-step-badge' }, [_t('Iniciando…')]);
		const percentLabel = E('span', { style: 'font-size:0.85rem; font-weight:700; color:#94a3b8;' }, ['0%']);
		const progressBar = E('div', { class: 'ex-install-progress-fill', style: 'width: 5%' });
		const progressTrack = E('div', { class: 'ex-install-progress-track' }, [progressBar]);
		const actionText = E('div', { class: 'ex-install-current-action' }, [
			E('span', { class: 'ex-spinner', style: 'font-size:1.1rem;' }, ['⏳']),
			E('span', { id: 'ex-install-msg' }, [_t('Preparando gerenciador de pacotes…')])
		]);
		const terminalBox = E('pre', { class: 'ex-install-terminal' }, [_t('Aguardando saída do gerenciador de pacotes…')]);
		const noteText = E('p', { class: 'ex-install-note' }, [
			_t('O roteador está baixando e configurando os pacotes necessários. Isso pode levar de 30 segundos a alguns minutos dependendo da sua velocidade de internet. Por favor, mantenha esta tela aberta.')
		]);

		const actionBtn = E('button', { class: 'btn cbi-button cbi-button-neutral', disabled: true }, [_t('Instalação em andamento…')]);
		let isFinished = false;
		let pollTimer = null;

		const updateTerminalLog = function(){
			return fs.exec('/usr/sbin/equipe-dashboard-control', [logCmd]).then(function(r){
				const text = String(r.stdout || '').trim();
				if(text){
					terminalBox.textContent = text;
					terminalBox.scrollTop = terminalBox.scrollHeight;
				}
			}).catch(function(){});
		};

		const finishSuccess = function(msg){
			if(isFinished) return;
			isFinished = true;
			if(pollTimer) window.clearTimeout(pollTimer);
			stepBadge.textContent = _t('Concluído');
			stepBadge.className = 'ex-install-step-badge done';
			percentLabel.textContent = '100%';
			percentLabel.style.color = '#34d399';
			progressBar.style.width = '100%';
			progressBar.className = 'ex-install-progress-fill done';
			actionText.replaceChildren(E('span', {}, ['✅']), ' ', E('span', {}, [msg ? _t(msg) : successMsg]));
			updateTerminalLog();

			let countdown = 3;
			actionBtn.disabled = false;
			actionBtn.className = 'btn cbi-button cbi-button-positive';
			actionBtn.textContent = _t('Concluir e recarregar (%ss)').replace('%s', countdown);
			actionBtn.onclick = function(){
				window.location.reload();
			};

			const cdInterval = window.setInterval(function(){
				countdown--;
				if(countdown > 0){
					actionBtn.textContent = _t('Concluir e recarregar (%ss)').replace('%s', countdown);
				} else {
					window.clearInterval(cdInterval);
					window.location.reload();
				}
			}, 1000);
		};

		const finishError = function(errMsg){
			if(isFinished) return;
			isFinished = true;
			if(pollTimer) window.clearTimeout(pollTimer);
			stepBadge.textContent = _t('Erro');
			stepBadge.className = 'ex-install-step-badge error';
			progressBar.className = 'ex-install-progress-fill error';
			actionText.replaceChildren(E('span', {}, ['❌']), ' ', E('span', { style: 'color:#f87171;' }, [errMsg ? _t(errMsg) : _t('Falha na instalação dos pacotes.')]));
			updateTerminalLog();

			actionBtn.disabled = false;
			actionBtn.className = 'btn cbi-button cbi-button-neutral';
			actionBtn.textContent = _t('Fechar');
			actionBtn.onclick = function(){
				ui.hideModal();
			};
		};

		const poll = function(attempt){
			if(isFinished) return;
			if(attempt > 240){
				finishError(_t('Tempo limite excedido na instalação.'));
				return;
			}

			Promise.all([
				fs.exec('/usr/sbin/equipe-dashboard-control', [statusCmd]).catch(function(){ return { stdout: '' }; }),
				fs.exec('/usr/sbin/equipe-dashboard-control', [stageCmd]).catch(function(){ return { stdout: '{}' }; })
			]).then(function(results){
				if(isFinished) return;
				const statusStr = String(results[0].stdout || '').trim();
				let stageData = {};
				try { stageData = JSON.parse(results[1].stdout || '{}'); } catch(e){}

				const step = stageData.step || 0;
				const total = stageData.total || 0;
				const pct = stageData.percent || 10;
				const message = stageData.message ? _t(stageData.message) : _t('Instalando pacotes…');

				if(total > 0 && step > 0){
					stepBadge.textContent = _t('Etapa %s de %s').replace('%s', step).replace('%s', total);
				}
				percentLabel.textContent = pct + '%';
				progressBar.style.width = pct + '%';
				const msgSpan = actionText.querySelector('#ex-install-msg');
				if(msgSpan && message) msgSpan.textContent = message;

				updateTerminalLog();

				if(statusStr === 'done' || stageData.stage === 'done'){
					finishSuccess(stageData.message || successMsg);
					return;
				}
				if(statusStr === 'error' || stageData.stage === 'error'){
					finishError(stageData.message || _t('Falha durante o processo de instalação.'));
					return;
				}

				pollTimer = window.setTimeout(function(){ poll(attempt + 1); }, 1500);
			}).catch(function(e){
				if(reloadAfterExpectedDisconnect(e, _t('O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
				pollTimer = window.setTimeout(function(){ poll(attempt + 1); }, 2000);
			});
		};

		const modalContent = E('div', { class: 'ex-install-progress-wrap' }, [
			E('div', { class: 'ex-install-header' }, [
				stepBadge,
				percentLabel
			]),
			progressTrack,
			actionText,
			terminalBox,
			noteText,
			E('div', { class: 'right', style: 'margin-top:10px;' }, [actionBtn])
		]);

		ui.showModal(title, [modalContent]);
		poll(0);
	},
	loadMissingInstallLog: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['feature-install-missing-log']).then(function(r){return String(r.stdout||'').trim();}).catch(function(){return '';});
	},
	pollMissingInstall: function(attempt){
		this.showPackageInstallProgressModal({
			title: _t('Instalação de Recursos em Lote'),
			stageCmd: 'feature-install-missing-stage',
			logCmd: 'feature-install-missing-log',
			statusCmd: 'feature-install-missing-status',
			successMsg: _t('Todos os recursos foram instalados com sucesso! Recarregando painel…')
		});
	},
	installMissingFeatures: function(keys){
		keys=keys||[];
		if(!keys.length){ui.addNotification(null,E('p',{},[_t('Não há recursos leves faltando para instalar.')]));return;}
		const names=keys.map(function(k){return (FEATURE_META[k]&&_t(FEATURE_META[k].name))||k;}).join(' • ');
		ui.showModal(_t('Instalar todos os recursos'),[
			E('p',{},[_t('Serão instalados os recursos recomendados que ainda faltam:') + ' ',E('strong',{},[names])]),
			E('p',{class:'alert-message warning'},[_t('O ARK Router atualizará a lista de pacotes e instalará os módulos em sequência. Nenhuma configuração de WAN, LAN, Wi‑Fi, SQM ou Multi‑WAN será aplicada automaticamente.')]),
			E('p',{class:'ex-muted'},[_t('BONDING REAL / Speedify não entra neste botão porque depende de licença, arquitetura e escolha de armazenamento. Use a seção própria dele.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
				const btn = ev && ev.currentTarget;
				if (btn) { btn.disabled = true; btn.textContent = _t('Iniciando…'); }
				return fs.exec('/usr/sbin/equipe-dashboard-control',['feature-install-missing']).then(L.bind(function(r){
					const state=String(r.stdout||'').trim();
					if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar instalação em lote'));
					if(state==='installed'){
						ui.hideModal();
						ui.addNotification(null,E('p',{},[_t('Todos os recursos leves já estavam instalados.')]));
						window.setTimeout(function(){window.location.reload();},900);
						return;
					}
					this.showPackageInstallProgressModal({
						title: _t('Instalação de Recursos em Lote'),
						stageCmd: 'feature-install-missing-stage',
						logCmd: 'feature-install-missing-log',
						statusCmd: 'feature-install-missing-status',
						successMsg: _t('Todos os recursos foram instalados com sucesso! Recarregando painel…')
					});
				},this)).catch(function(e){
					if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Instalar tudo'); }
					if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
					ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');
				});
			},this)},[_t('Instalar tudo')])])
		]);
	},

	installFeature: function(key){
		const meta=FEATURE_META[key], feature=this.feature(key);
		if(feature && feature.installable === false){
			ui.addNotification(null, E('p', {}, [feature.reason ? _t(feature.reason) : _t('Este recurso não está disponível para instalação neste roteador.')]), 'warning');
			return;
		}
		if(key==='speedtest' && feature.storage && feature.storage.recommended==='fast_manual'){
			ui.showModal(_t('Medidor leve / Fast.com'),[
				E('p',{},[_t('Este roteador tem pouca RAM livre para o medidor automático. Recomendação: usar Fast.com pelo navegador e informar o resultado manualmente no SQM.')]),
				E('p',{class:'alert-message warning'},[_t('Fast.com mede o caminho do aparelho que abriu o teste. Para calibrar WAN pura, rode pelo cabo/rede principal e, se Speedify estiver ativo, lembre que ele medirá o túnel.')]),
				E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){this.openFastCom();},this)},[_t('Abrir Fast.com')])])
			]);
			return;
		}
		ui.showModal(key==='speedtest'?_t('Preparar medidor'):(key==='speedify'?_t('Instalar Speedify'):_t('Instalar recurso')),[
			E('p',{},[(meta&&_t(meta.name))||key,' — ',(meta&&_t(meta.description))||'']),
			E('p',{class:'ex-package-name'},[_t('Pacote:') + ' ',E('code',{},[feature.package||'—'])]),
			E('p',{class:'alert-message warning'},[key==='speedtest'?_t('O executável oficial será baixado para a memória temporária. Ele não ocupará a flash e desaparecerá ao reiniciar.'):(key==='speedify'?_t('Será executado o instalador oficial get.speedify.com. Ele exige licença Speedify Router e pode instalar luci-app-speedify/Nginx. Nenhuma WAN será alterada automaticamente.'):_t('Essa ação atualizará a lista de pacotes e instalará somente o pacote indicado e suas dependências. Nenhuma configuração de rede será alterada automaticamente.'))]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
				const btn = ev && ev.currentTarget;
				if (btn) { btn.disabled = true; btn.textContent = _t('Iniciando…'); }
				return fs.exec('/usr/sbin/equipe-dashboard-control',['feature-install',key]).then(L.bind(function(r){
					const state=String(r.stdout||'').trim();
					if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar a instalação'));
					ui.hideModal();
					if(state==='installed'){
						ui.addNotification(null,E('p',{},[key==='speedtest'?_t('Medidor já estava pronto na memória.'):(key==='speedify'?_t('Speedify já estava disponível.'):(key==='usteer'?_t('Assistente usteer ativado com sucesso.'):_t('Esse recurso já estava disponível e foi ativado.')))]));
						try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
						window.setTimeout(function(){window.location.reload();},900);
						return;
					}
					if(state==='running'){
						ui.addNotification(null,E('p',{},[_t('A instalação já está em andamento.')]));
					} else {
						ui.addNotification(null,E('p',{},[key==='speedtest'?_t('Preparação iniciada. O painel avisará quando terminar.'):_t('Instalação iniciada. O painel avisará quando terminar.')]));
					}
					this.pollFeatureInstall(key,0);
				},this)).catch(function(e){
					if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar instalação'); }
					if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
					ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');
				});
			},this)},[_t('Confirmar instalação')])])
		]);
	},
	useTheme: function(key){
		const names = { ark: _t('Tema ARK (Nativo)'), bootstrap: _t('Tema Bootstrap (Padrão)') };
		const name = names[key] || key;
		ui.showModal(_t('Usar tema'),[
			E('p',{},[name]),
			E('p',{class:'alert-message warning'},[_t('O tema visual do LuCI será alterado para %s. Nenhuma configuração de rede será modificada.').replace('%s', name)]),
			E('div',{class:'right'},[
				E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),
				' ',
				E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
					return fs.exec('/usr/sbin/equipe-dashboard-control',['theme',key]).then(function(r){
						if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao selecionar o tema'));
						ui.hideModal();
						reloadSoon(_t('Tema %s ativado. Recarregando…').replace('%s', name),400,false,true);
					}).catch(function(e){
						if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
						ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');
					});
				},this)},[_t('Usar tema')])
			])
		]);
	},

	requestReboot: function(){
		ui.showModal(_t('Primeira confirmação'),[E('p',{},[_t('Deseja preparar o reinício do roteador? Nenhuma configuração será apagada.')]),E('p',{class:'alert-message warning'},[_t('A internet e o painel ficarão indisponíveis por alguns minutos.')]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
			return fs.exec('/usr/sbin/equipe-dashboard-control',['reboot-prepare']).then(L.bind(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao preparar o reinício'));const token=String(r.stdout||'').trim();if(!/^[0-9a-f]{8,64}$/.test(token))throw new Error(_t('Confirmação inválida recebida do roteador'));this.showRebootConfirmation(token);},this)).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
		},this)},[_t('Continuar')])])]);
	},
	showRebootConfirmation: function(token){
		const finalButton=E('button',{class:'btn cbi-button cbi-button-negative',disabled:true},[_t('Aguarde %s s').replace('%s', 2)]);
		const started=Date.now(), timer=window.setInterval(function(){const left=Math.ceil((2000-(Date.now()-started))/1000);if(left>0){finalButton.textContent=_t('Aguarde %s s').replace('%s', left);return;}window.clearInterval(timer);finalButton.removeAttribute('disabled');finalButton.disabled=false;finalButton.textContent=_t('Reiniciar agora');},100);
		finalButton.addEventListener('click',L.bind(function(){finalButton.disabled=true;finalButton.textContent=_t('Salvando dados e reiniciando…');return fs.exec('/usr/sbin/equipe-dashboard-control',['reboot-confirm',token]).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao reiniciar'));ui.hideModal();ui.addNotification(null,E('p',{},[_t('Protegendo unidades externas e reiniciando o roteador. A conexão será interrompida.')]));}).catch(function(e){finalButton.removeAttribute('disabled');finalButton.disabled=false;finalButton.textContent=_t('Reiniciar agora');ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});},this));
		ui.showModal(_t('Confirmação final'),[
			E('p',{class:'alert-message warning'},[_t('O roteador será reiniciado imediatamente. Aguarde a rede voltar antes de abrir o painel novamente.')]),
			E('p',{class:'alert-message info',style:'margin-top:8px;font-size:0.9rem;'},[_t('Proteção de armazenamento ativa: o roteador pausará serviços em execução (servidores, downloads e compartilhamentos), descarregará dados da memória RAM e protegerá unidades externas contra corrupção antes de reiniciar.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':function(){window.clearInterval(timer);ui.hideModal();}},[_t('Cancelar')]),' ',finalButton])
		]);
	},
	natCard: function() {
		const self = this;
		const pillEl = E('span', { id: 'ex-nat-grade-pill', class: 'ex-pill standby' }, [_t('CONSULTANDO…')]);
		const summaryEl = E('p', { class: 'ex-muted', style: 'margin: 6px 0 12px; line-height: 1.45; font-size: 13px;' }, [
			_t('Exibe o estado real do motor NAT do roteador, detecta CGNAT ou Double NAT na WAN e controla o Full Cone NAT (quando suportado pelo kernel).')
		]);

		const metricsGrid = E('div', { class: 'ex-grid ex-grid-2', style: 'gap: 10px; margin-bottom: 12px;' }, [
			E('div', { style: 'background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; padding: 12px; min-width: 0;' }, [
				E('small', { class: 'ex-muted', style: 'display: block; font-size: 11px; text-transform: uppercase; letter-spacing: 0.04em; margin-bottom: 4px;' }, [_t('Endereço WAN & Escopo')]),
				E('strong', { id: 'ex-nat-wan-val', style: 'display: block; font-size: 14px; color: #f8fafc; word-break: break-word;' }, [_t('Verificando interface WAN…')]),
				E('small', { id: 'ex-nat-wan-sub', class: 'ex-muted', style: 'display: block; margin-top: 3px; font-size: 12px; line-height: 1.35;' }, [_t('Aguardando leitura da topologia IPv4/IPv6')])
			]),
			E('div', { style: 'background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; padding: 12px; min-width: 0;' }, [
				E('small', { class: 'ex-muted', style: 'display: block; font-size: 11px; text-transform: uppercase; letter-spacing: 0.04em; margin-bottom: 4px;' }, [_t('Motor NAT Ativo')]),
				E('strong', { id: 'ex-nat-engine-val', style: 'display: block; font-size: 14px; color: #f8fafc; word-break: break-word;' }, [_t('Analisando firewall…')]),
				E('small', { id: 'ex-nat-engine-sub', class: 'ex-muted', style: 'display: block; margin-top: 3px; font-size: 12px; line-height: 1.35;' }, [_t('Verificando EIM, UPnP, DMZ e suporte a Full Cone')])
			])
		]);

		const alertsBox = E('div', { id: 'ex-nat-alerts', style: 'display: flex; flex-direction: column; gap: 8px; margin-bottom: 12px;' });
		const fullconeWrap = E('div', { id: 'ex-nat-fullcone-wrap', style: 'margin-bottom: 12px;' }, [
			E('div', { class: 'ex-muted', style: 'font-size: 12px; padding: 10px 12px; border-radius: 8px; background: rgba(15, 23, 42, 0.35); border: 1px dashed rgba(255, 255, 255, 0.12);' }, [_t('Carregando controles de Full Cone NAT…')])
		]);

		const stunBtn = E('button', {
			id: 'ex-nat-stun-btn',
			type: 'button',
			class: 'btn cbi-button cbi-button-neutral',
			style: 'min-height: 40px; font-weight: 700; border-radius: 10px; padding: 8px 16px;',
			click: function() { self.runNatStunProbe(); }
		}, [_t('🔍 Testar NAT ao Vivo (STUN)')]);
		const stunResultEl = E('div', { id: 'ex-nat-stun-result', class: 'ex-muted', style: 'font-size: 12.5px; line-height: 1.45; margin-top: 8px;' }, [
			_t('Executa uma sondagem UDP STUN em tempo real para conferir IP externo e mapeamento de porta.')
		]);

		const stunBox = E('div', { style: 'background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; padding: 12px;' }, [
			E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;' }, [
				E('strong', { style: 'font-size: 13px; color: #e2e8f0;' }, [_t('📡 Diagnóstico STUN em Tempo Real')]),
				stunBtn
			]),
			stunResultEl
		]);

		window.setTimeout(function() { self.updateNatStatus(); }, 180);

		const titleActions = E('div', { class: 'ex-card-title-actions' }, [pillEl]);
		const natTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('REDE & JOGOS • MOTOR DE TRADUÇÃO DE ENDEREÇOS')]),
				E('h3', {}, [_t('🌐 Motor NAT & Full Cone (NAT Aberto)')])
			]),
			titleActions
		]);
		const natBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				summaryEl,
				metricsGrid,
				alertsBox,
				fullconeWrap,
				stunBox
			])
		]);
		const natCardEl = E('section', { class: 'ex-card ex-nat-card', style: 'margin-bottom: 20px;' }, [
			natTitle,
			natBody
		]);
		const natAccordion = setupCardAccordion({
			id: 'nat',
			cardEl: natCardEl,
			titleEl: natTitle,
			bodyEl: natBody,
			isActive: true
		});
		titleActions.appendChild(natAccordion.expandBtn);
		self._natAccordion = natAccordion;
		return natCardEl;
	},
	updateNatStatus: function() {
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['nat-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			const gradeMap = {
				FULL_CONE_NAT1: { label: _t('FULL CONE (NAT1)'), cls: 'online' },
				OPEN_NAT: { label: _t('NAT ABERTO'), cls: 'online' },
				MODERATE_CONE: { label: _t('CONE ESTÁVEL (EIM)'), cls: 'standby' },
				RESTRICTED: { label: _t('NAT RESTRITO'), cls: 'standby' },
				DOUBLE_NAT: { label: _t('NAT DUPLO (ONT)'), cls: 'offline' },
				CGNAT: { label: _t('BLOQUEADO (CGNAT)'), cls: 'offline' },
				NO_WAN: { label: _t('SEM WAN IPv4'), cls: 'neutral' }
			};
			const g = gradeMap[st.effective_nat_grade] || { label: _t('NAT PADRÃO'), cls: 'standby' };
			const pill = document.getElementById('ex-nat-grade-pill');
			if (pill) {
				pill.className = 'ex-pill ' + g.cls;
				pill.textContent = g.label;
			}

			const wanVal = document.getElementById('ex-nat-wan-val');
			const wanSub = document.getElementById('ex-nat-wan-sub');
			const scopeLabels = { public: _t('IPv4 Público'), private: _t('Double NAT (ONT em roteador)'), cgnat: _t('CGNAT (100.64.0.0/10)'), none: _t('Sem IPv4 na WAN') };
			if (wanVal) wanVal.textContent = (st.wan_ip || '—') + ' • ' + (scopeLabels[st.wan_scope] || _t('Desconhecido'));
			if (wanSub) wanSub.textContent = st.wan_ipv6 ? _t('IPv6 global ativo na WAN (ajuda jogos/P2P com pilha dupla)') : _t('Sem endereço IPv6 global ativo na WAN');

			const engVal = document.getElementById('ex-nat-engine-val'), engSub = document.getElementById('ex-nat-engine-sub'), wanNatEl = document.getElementById('ex-wan-nat-summary'), fcEng = st.kernel_fullcone_engine || 'none', einatMode = st.einat_mode || 'off';
			const engLabel = st.kernel_fullcone_active ? ((fcEng === 'einat_ebpf') ? ((einatMode === 'full') ? _t('Full Cone eBPF (TCP + UDP)') : _t('Full Cone eBPF (Híbrido UDP)')) : _t('Full Cone Kernel (%s)').replace('%s', fcEng)) : (st.eim_persistent_active ? _t('OpenWrt Oficial • Cone EIM (persistent)') : _t('%s • NAT Padrão').replace('%s', (st.fw_engine || 'fw4').toUpperCase()));
			if (engVal) engVal.textContent = engLabel;
			if (wanNatEl) {
				wanNatEl.textContent = st.kernel_fullcone_active ? engLabel : (g.label + ' ↗');
				wanNatEl.style.color = (g.cls === 'online') ? '#34d399' : (g.cls === 'offline' ? '#f87171' : '#f59e0b');
			}
			if (engSub) {
				const parts = [];
				if (st.kernel_fullcone_active && fcEng === 'einat_ebpf' && st.einat_sfo_coexist) parts.push(_t('SFO + SQM/CAKE preservados'));
				if (st.eim_persistent_active && !(st.kernel_fullcone_active && fcEng === 'einat_ebpf')) parts.push(_t('UDP EIM ativo'));
				if (st.upnp_active) parts.push(st.igdv1_enabled ? _t('UPnP + IGDv1') : _t('UPnP ativo'));
				if (st.dmz_active) parts.push('DMZ -> ' + (st.dmz_dest_ip || 'LAN'));
				if (!parts.length) parts.push(_t('Ative Full Cone eBPF, UPnP/IGDv1 ou DMZ para abrir portas automaticamente'));
				engSub.textContent = parts.join(' • ');
			}

			const alertsEl = document.getElementById('ex-nat-alerts');
			if (alertsEl) {
				alertsEl.innerHTML = '';
				const addAlert = function(bg, bd, color, text) { alertsEl.appendChild(E('div', { style: 'padding: 10px 12px; border-radius: 8px; font-size: 12.5px; line-height: 1.4; background:' + bg + '; border: 1px solid ' + bd + '; color:' + color + ';' }, [text])); };
				if (st.wan_scope === 'cgnat') addAlert('rgba(239,68,68,0.12)', 'rgba(239,68,68,0.38)', '#fecaca', _t('⚠️ CGNAT detectado na WAN: a operadora bloqueia conexões de entrada. Nenhuma regra local garante NAT Aberto sem IPv4 público ou IPv6.'));
				if (st.wan_scope === 'private') addAlert('rgba(245,158,11,0.12)', 'rgba(245,158,11,0.38)', '#fde68a', _t('⚠️ Double NAT detectado: a WAN recebeu IP privado da ONT/modem. Coloque a ONT em Bridge ou configure DMZ nela apontando para este roteador.'));
				if (st.dmz_upnp_conflict) addAlert('rgba(245,158,11,0.12)', 'rgba(245,158,11,0.38)', '#fde68a', _t('⚠️ DMZ e UPnP ativos juntos: múltiplos consoles podem disputar a mesma porta (ex.: UDP 3074). Prefira apenas UPnP + IGDv1 para 2+ consoles.'));
				if (st.offload_conflict) addAlert('rgba(245,158,11,0.12)', 'rgba(245,158,11,0.38)', '#fde68a', _t('⚠️ Conflito com Flow Offloading: a aceleração fast-path está ativa junto ao Full Cone do kernel e pode contornar o mapeamento.'));
			}

			const fcWrap = document.getElementById('ex-nat-fullcone-wrap');
			if (fcWrap) {
				fcWrap.innerHTML = '';
				if (st.kernel_fullcone_supported) {
					const curMode = st.kernel_fullcone_active ? ((fcEng === 'einat_ebpf' || (st.fw_engine === 'fw4' && fcEng === 'nft_fullcone')) ? Number(st.fw4_fullcone_mode || 1) : 1) : 0;
					const mkBtn = function(modeVal, label) { return E('button', { type: 'button', class: 'btn cbi-button ' + (curMode === modeVal ? 'cbi-button-positive' : 'cbi-button-neutral'), style: 'min-height: 40px; font-weight: 700; border-radius: 8px; padding: 8px 14px; touch-action: manipulation; user-select: none;', click: function() { self.setNatFullconeMode(modeVal); } }, [label]); };
					const btns = [mkBtn(0, _t('Desativado (Cone EIM)'))];
					let fcTitle = _t('Modo Full Cone no Kernel (%s)').replace('%s', fcEng), fcDesc = '';
					if (fcEng === 'einat_ebpf') {
						fcTitle = _t('Full Cone NAT via eBPF (einat TCX)');
						btns.push(mkBtn(1, _t('Híbrido UDP (Recomendado)')), mkBtn(2, _t('Total (TCP + UDP)')));
						fcDesc = _t('Híbrido UDP (Recomendado): aplica Full Cone NAT1 real (RFC 4787) em todo o UDP de jogos, consoles, STUN e VoIP mantendo TCP no SFO + SQM/CAKE. Total (TCP + UDP): estende Full Cone também para TCP (ex.: Natter/natmap). No tráfego tratado pelo einat, a justiça por host no upload (dual-srchost) é delegada ao eBPF enquanto o shaping CAKE e a justiça de download (dual-dsthost) permanecem ativos; portas abaixo de 10000, redirecionamentos, WireGuard e UPnP são preservados automaticamente.');
					} else if (st.fw_engine === 'fw4' && fcEng === 'nft_fullcone') btns.push(mkBtn(2, _t('Full Cone Seguro (Modo 2)')), mkBtn(1, _t('Full Cone Global (Modo 1)')));
					else btns.push(mkBtn(1, _t('Ativar Full Cone')));
					const fcHead = [E('strong', { style: 'font-size: 13px; color: #e2e8f0;' }, [fcTitle])];
					if (fcEng === 'einat_ebpf' && st.kernel_fullcone_active && st.einat_sfo_coexist) fcHead.push(E('span', { class: 'ex-pill online', style: 'font-size: 11px;' }, [_t('SFO + SQM ATIVOS')]));
					const fcBody = [E('div', { style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 8px;' }, fcHead), E('div', { style: 'display: flex; flex-wrap: wrap; gap: 8px;' }, btns)];
					if (fcDesc) fcBody.push(E('p', { class: 'ex-muted', style: 'margin: 10px 0 0; font-size: 12px; line-height: 1.45;' }, [fcDesc]));
					fcWrap.appendChild(E('div', { style: 'background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; padding: 12px; min-width: 0;' }, fcBody));
				} else {
					const missingHint = (!st.kernel_btf)
						? _t('Full Cone NAT1 via eBPF requer kernel com suporte BTF (/sys/kernel/btf/vmlinux — disponível no ARK Kernel ark3+ para roteadores com >= 32 MB de flash) e binário einat. No kernel atual, o ARK mantém Cone EIM + UPnP IGDv1/PCP + DMZ.')
						: _t('Este kernel já possui suporte BTF (/sys/kernel/btf/vmlinux), mas o binário /usr/bin/einat não está instalado. Instale o einat-ebpf ou use uma imagem ARK Kernel ark3+ completa para ativar o Full Cone NAT1 com SFO + SQM.');
					fcWrap.appendChild(E('div', { style: 'padding: 10px 12px; border-radius: 8px; font-size: 12.5px; line-height: 1.45; background: rgba(56, 189, 248, 0.08); border: 1px solid rgba(56, 189, 248, 0.25); color: #cbd5e1;' }, [missingHint]));
				}
			}
		}).catch(function() {});
	},
	setNatFullconeMode: function(modeVal) {
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['nat-fullcone-set', String(modeVal)]).then(function(r) {
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao aplicar modo Full Cone'));
			ui.addNotification(null, E('p', {}, [_t('Modo Full Cone atualizado com sucesso.')]));
			return self.updateNatStatus();
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	runNatStunProbe: function() {
		const btn = document.getElementById('ex-nat-stun-btn');
		const out = document.getElementById('ex-nat-stun-result');
		if (btn) { btn.disabled = true; btn.textContent = _t('⏳ Testando STUN…'); }
		if (out) out.textContent = _t('Consultando servidores STUN externos via UDP…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['nat-stun-probe']).then(function(r) {
			if (btn) { btn.disabled = false; btn.textContent = _t('🔍 Testar NAT ao Vivo (STUN)'); }
			let res = {};
			try { res = JSON.parse(r.stdout || '{}'); } catch(e) {}
			if (!out) return;
			if (!res.ok) {
				out.style.color = '#fca5a5';
				out.textContent = (res.error || r.stderr) ? _t(res.error || r.stderr) : _t('Não foi possível concluir a sondagem STUN.');
				return;
			}
			const extEndpoint = (res.external_ip || '—') + (res.external_port ? (':' + res.external_port) : '');
			out.style.color = res.behind_upstream_nat ? '#fde68a' : '#86efac';
			if (res.mapping_behavior === 'LOCAL_OUTPUT_NOT_LAN_NAT') {
				out.textContent = _t('IP Externo STUN: %s • WAN pública direta (sem CGNAT/NAT da operadora). Como o STUN roda no próprio roteador, para confirmar Full Cone NAT1 da LAN execute um teste STUN a partir de um cliente/console na LAN (%s).').replace('%s', extEndpoint).replace('%s', res.probe_method || 'stun');
				return;
			}
			const mapDesc = res.mapping_behavior === 'EIM'
				? _t('Cone EIM (porta externa preservada entre destinos)')
				: (res.mapping_behavior === 'EDM_SYMMETRIC' ? _t('Simétrico (porta externa muda por destino)') : (res.mapping_behavior || _t('Parcial')));
			out.textContent = _t('IP Externo STUN: %s • Mapeamento: %s • Upstream: %s (%s)')
				.replace('%s', extEndpoint)
				.replace('%s', mapDesc)
				.replace('%s', res.behind_upstream_nat ? _t('NAT acima do roteador (CGNAT/ONT)') : _t('Direto na WAN'))
				.replace('%s', res.probe_method || 'stun');
		}).catch(function(e) {
			if (btn) { btn.disabled = false; btn.textContent = _t('🔍 Testar NAT ao Vivo (STUN)'); }
			if (out) { out.style.color = '#fca5a5'; out.textContent = e.message ? _t(e.message) : _t('Erro ao executar teste STUN.'); }
		});
	},
	upnpCard: function() {
		const self = this;
		const f = (this.feature && this.feature('upnp')) || {};
		const isInstalled = !!f.installed;
		const isActive = !!f.active;

		const pillEl = E('span', {
			id: 'ex-upnp-pill',
			class: 'ex-pill ' + (isActive ? 'online' : 'standby')
		}, [isInstalled ? (isActive ? _t('ATIVO • NAT ABERTO') : _t('MODO SEGURO')) : _t('NÃO INSTALADO')]);

		const summaryTextEl = E('p', {
			id: 'ex-upnp-summary',
			class: 'ex-muted',
			style: 'margin: 6px 0 12px; line-height: 1.45; font-size: 13px;'
		}, [
			_t('Permite que consoles (PlayStation, Xbox, Nintendo Switch), PCs Gamer (Steam, Call of Duty, EA) e clientes P2P/BitTorrent abram portas dinamicamente no firewall para alcançar NAT Aberto com IPv4 público na WAN, sem redirecionamento manual.')
		]);

		const enableInput = E('input', {
			id: 'ex-upnp-enable-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Habilitar Serviço UPnP e NAT-PMP')
		});
		enableInput.checked = isActive;

		const secureInput = E('input', {
			id: 'ex-upnp-secure-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Modo Seguro (Secure Mode)')
		});
		secureInput.checked = true;

		const igdInput = E('input', {
			id: 'ex-upnp-igd-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Protocolo UPnP IGD')
		});
		igdInput.checked = true;

		const natpmpInput = E('input', {
			id: 'ex-upnp-natpmp-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Protocolo NAT-PMP / PCP')
		});
		natpmpInput.checked = true;

		const stunInput = E('input', {
			id: 'ex-upnp-stun-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Auxílio STUN Anti-NAT Estrito')
		});
		stunInput.checked = true;

		const igdv1Input = E('input', {
			id: 'ex-upnp-igdv1-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Compatibilidade Consoles (IGDv1)')
		});
		igdv1Input.checked = false;

		const ipv6PinholesInput = E('input', {
			id: 'ex-upnp-ipv6-toggle',
			type: 'checkbox',
			switch: '',
			'aria-label': _t('Pinholes IPv6 (UPnP / PCP)')
		});
		ipv6PinholesInput.checked = true;

		[enableInput, secureInput, igdInput, natpmpInput, stunInput, igdv1Input, ipv6PinholesInput].forEach(function(inp) {
			if (!isInstalled) inp.disabled = true;
			inp.addEventListener('change', function() {
				self.saveUpnpSettings(true);
			});
		});

		const notInstalledNotice = E('div', {
			id: 'ex-upnp-not-installed-banner',
			class: 'alert-message warning',
			style: 'display:' + (isInstalled ? 'none' : 'block') + '; margin-bottom: 12px; font-size: 12.5px;'
		}, [_t('O serviço miniupnpd não está instalado neste roteador. Instale UPnP na Central de Recursos para habilitar.')]);

		const cleanIntervalInput = E('input', {
			id: 'ex-upnp-clean-interval',
			type: 'number',
			class: 'cbi-input-text',
			min: '60',
			max: '86400',
			value: '600',
			style: 'width: 100%; min-height: 40px; box-sizing: border-box;'
		});

		const listenPortInput = E('input', {
			id: 'ex-upnp-listen-port',
			type: 'number',
			class: 'cbi-input-text',
			min: '1024',
			max: '65535',
			value: '5000',
			style: 'width: 100%; min-height: 40px; box-sizing: border-box;'
		});

		const stunHostInput = E('input', {
			id: 'ex-upnp-stun-host',
			type: 'text',
			class: 'cbi-input-text',
			placeholder: 'stun.cloudflare.com',
			value: 'stun.cloudflare.com',
			style: 'width: 100%; min-height: 40px; box-sizing: border-box;'
		});

		const updateSpeedKbsHint = function() {
			const hintEl = document.getElementById('ex-upnp-speed-kbs-hint');
			const dEl = document.getElementById('ex-upnp-down-mbps');
			const uEl = document.getElementById('ex-upnp-up-mbps');
			if (!hintEl || !dEl || !uEl) return;
			const dMbps = Math.max(1, parseInt(dEl.value, 10) || 1000);
			const uMbps = Math.max(1, parseInt(uEl.value, 10) || 1000);
			hintEl.textContent = 'UCI KB/s: ↓ ' + (dMbps * 128) + ' KB/s • ↑ ' + (uMbps * 128) + ' KB/s';
		};

		const downMbpsInput = E('input', {
			id: 'ex-upnp-down-mbps',
			type: 'number',
			class: 'cbi-input-text',
			min: '1',
			max: '10000',
			value: '1000',
			style: 'width: 100%; min-height: 40px; box-sizing: border-box;',
			input: updateSpeedKbsHint,
			change: updateSpeedKbsHint
		});

		const upMbpsInput = E('input', {
			id: 'ex-upnp-up-mbps',
			type: 'number',
			class: 'cbi-input-text',
			min: '1',
			max: '10000',
			value: '1000',
			style: 'width: 100%; min-height: 40px; box-sizing: border-box;',
			input: updateSpeedKbsHint,
			change: updateSpeedKbsHint
		});

		const makeToggleItem = function(title, descId, descText, inputEl) {
			return E('div', {
				class: 'ex-channel-mode-control',
				style: 'margin-bottom: 8px; padding: 10px 12px;'
			}, [
				E('div', { style: 'min-width: 0; flex: 1; padding-right: 10px;' }, [
					E('strong', { style: 'display: block; font-size: 13.5px;' }, [title]),
					E('small', { id: descId || '', class: 'ex-muted', style: 'display: block; line-height: 1.35;' }, [descText])
				]),
				E('label', { class: 'ex-switch' }, [
					inputEl,
					E('span', { class: 'ex-switch-slider' })
				])
			]);
		};

		const settingsGrid = E('div', {
			id: 'ex-upnp-settings-wrap',
			style: 'display: flex; flex-direction: column; gap: 10px; margin-bottom: 14px;'
		}, [
			makeToggleItem(
				_t('Habilitar Daemon UPnP (miniupnpd)'),
				'ex-upnp-enable-desc',
				isActive ? _t('Ativo na rede local (respondendo a requisições SSDP / NAT-PMP)') : _t('Desativado (Modo Seguro — nenhuma porta aberta dinamicamente)'),
				enableInput
			),
			E('div', {
				class: 'ex-grid ex-grid-2',
				style: 'gap: 10px;'
			}, [
				makeToggleItem(
					_t('Modo Seguro (Secure Mode)'),
					'ex-upnp-secure-desc',
					_t('Clientes só abrem portas > 1024 para o próprio endereço IP local'),
					secureInput
				),
				makeToggleItem(
					_t('Auxílio STUN (Anti‑CGNAT / NAT Duplo)'),
					'ex-upnp-stun-desc',
					_t('Detecta IP WAN público via STUN sem travar em provedores CGNAT'),
					stunInput
				),
				makeToggleItem(
					_t('Protocolo UPnP IGD'),
					'ex-upnp-igd-desc',
					_t('Padrão para PlayStation, Xbox, Windows e jogos Steam/EA'),
					igdInput
				),
				makeToggleItem(
					_t('Protocolo NAT‑PMP / PCP'),
					'ex-upnp-natpmp-desc',
					_t('Padrão para Apple (macOS/iOS), Nintendo Switch e P2P moderno'),
					natpmpInput
				),
				makeToggleItem(
					_t('Compatibilidade Consoles (IGDv1)'),
					'ex-upnp-igdv1-desc',
					_t('Força protocolo IGDv1 para Xbox (Teredo), PS3, Switch e jogos legados que falham no IGDv2'),
					igdv1Input
				),
				makeToggleItem(
					_t('Pinholes IPv6 (UPnP / PCP)'),
					'ex-upnp-ipv6-desc',
					_t('Permite abertura segura de portas IPv6 no firewall para consoles e jogos com pilha dupla'),
					ipv6PinholesInput
				)
			]),
			E('div', {
				style: 'background: rgba(15, 23, 42, 0.45); border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; padding: 12px;'
			}, [
				E('div', {
					style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 8px;'
				}, [
					E('div', {}, [
						E('strong', { style: 'display: block; font-size: 13px; color: #e2e8f0;' }, [_t('🚀 Identificação de Velocidade do Link (UPnP IGD WANCommonInterfaceConfig)')]),
						E('small', { class: 'ex-muted', style: 'display: block; font-size: 11.5px; line-height: 1.35;' }, [
							_t('Substitui o padrão legado do OpenWrt (8/4 Mbps ADSL) anunciado via GetCommonLinkProperties para consoles (PS5/Xbox) e clientes P2P.')
						])
					]),
					E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;' }, [
						E('span', {
							id: 'ex-upnp-speed-kbs-hint',
							class: 'ex-pill standby',
							style: 'font-size: 11px; padding: 2px 8px; font-family: monospace;'
						}, ['UCI KB/s: ↓ 128000 KB/s • ↑ 128000 KB/s']),
						E('button', {
							id: 'ex-upnp-autospeed-btn',
							type: 'button',
							class: 'ex-mini-button',
							style: 'min-height: 32px; padding: 4px 10px; font-size: 12px; font-weight: 700;',
							title: _t('Preencher com a velocidade detectada do SQM ou link físico WAN'),
							click: function() {
								const autoSpd = self._upnpAutoSpeed || { down: 1000, up: 1000 };
								const dEl = document.getElementById('ex-upnp-down-mbps');
								const uEl = document.getElementById('ex-upnp-up-mbps');
								if (dEl) dEl.value = String(autoSpd.down || 1000);
								if (uEl) uEl.value = String(autoSpd.up || 1000);
								updateSpeedKbsHint();
							}
						}, [_t('⚡ Sincronizar SQM / WAN')])
					])
				]),
				E('div', {
					class: 'ex-grid ex-grid-2',
					style: 'gap: 10px; margin-bottom: 12px; padding-bottom: 12px; border-bottom: 1px solid rgba(255, 255, 255, 0.06);'
				}, [
					E('div', { style: 'min-width: 0;' }, [
						E('label', { style: 'display: block; font-size: 12px; color: #94a3b8; margin-bottom: 4px; font-weight: 600;' }, [_t('Velocidade Download Anunciada (Mbps)')]),
						downMbpsInput
					]),
					E('div', { style: 'min-width: 0;' }, [
						E('label', { style: 'display: block; font-size: 12px; color: #94a3b8; margin-bottom: 4px; font-weight: 600;' }, [_t('Velocidade Upload Anunciada (Mbps)')]),
						upMbpsInput
					])
				]),
				E('strong', { style: 'display: block; font-size: 13px; margin-bottom: 10px; color: #e2e8f0;' }, [_t('⚙️ Parâmetros Avançados do Daemon (UCI upnpd)')]),
				E('div', {
					class: 'ex-grid ex-grid-3',
					style: 'gap: 10px;'
				}, [
					E('div', { style: 'min-width: 0;' }, [
						E('label', { style: 'display: block; font-size: 12px; color: #94a3b8; margin-bottom: 4px; font-weight: 600;' }, [_t('Tempo Limite / Limpeza (TTL s)')]),
						cleanIntervalInput
					]),
					E('div', { style: 'min-width: 0;' }, [
						E('label', { style: 'display: block; font-size: 12px; color: #94a3b8; margin-bottom: 4px; font-weight: 600;' }, [_t('Porta Interna SOAP')]),
						listenPortInput
					]),
					E('div', { style: 'min-width: 0;' }, [
						E('label', { style: 'display: block; font-size: 12px; color: #94a3b8; margin-bottom: 4px; font-weight: 600;' }, [_t('Servidor STUN Externo')]),
						stunHostInput
					])
				]),
				E('div', {
					style: 'display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px; justify-content: flex-end;'
				}, [
					E('button', {
						id: 'ex-upnp-restart-btn',
						type: 'button',
						class: 'btn cbi-button cbi-button-neutral',
						disabled: !isInstalled ? '' : null,
						style: 'min-height: 40px; font-weight: 700; border-radius: 8px; padding: 6px 14px;',
						click: function() { self.restartUpnpDaemon(); }
					}, [_t('🔄 Reiniciar miniupnpd')]),
					E('button', {
						id: 'ex-upnp-save-btn',
						type: 'button',
						class: 'btn cbi-button cbi-button-positive',
						disabled: !isInstalled ? '' : null,
						style: 'min-height: 40px; font-weight: 700; border-radius: 8px; padding: 6px 16px;',
						click: function() { self.saveUpnpSettings(false); }
					}, [_t('💾 Salvar e Aplicar Ajustes UPnP')])
				])
			])
		]);

		[cleanIntervalInput, listenPortInput, stunHostInput, downMbpsInput, upMbpsInput].forEach(function(inp) {
			if (!isInstalled) inp.disabled = true;
		});

		const leasesBadge = E('span', {
			id: 'ex-upnp-leases-badge',
			class: 'ex-pill standby',
			style: 'font-size: 11.5px; padding: 2px 8px;'
		}, [_t('%s Portas Ativas').replace('%s', 0)]);

		const clearLeasesBtn = E('button', {
			id: 'ex-upnp-clear-btn',
			type: 'button',
			class: 'ex-mini-button',
			style: 'min-height: 36px; font-weight: 700;',
			click: function() { self.clearUpnpLeases(); }
		}, [_t('🧹 Limpar Todos os Mapeamentos')]);

		const leasesTableWrap = E('div', {
			id: 'ex-upnp-leases-wrap',
			style: 'overflow-x: auto !important; -webkit-overflow-scrolling: touch !important; max-width: 100%; border: 1px solid rgba(255, 255, 255, 0.08); border-radius: 10px; background: rgba(15, 23, 42, 0.35);'
		}, [
			E('div', {
				id: 'ex-upnp-leases-body',
				style: 'padding: 14px; font-size: 13px; color: #94a3b8; text-align: center;'
			}, [_t('Consultando redirecionamentos UPnP ativos…')])
		]);

		const leasesSection = E('div', { style: 'margin-top: 6px;' }, [
			E('div', {
				style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px; margin-bottom: 8px;'
			}, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;' }, [
					E('strong', { style: 'font-size: 13.5px;' }, [_t('📋 Mapeamentos Dinâmicos Ativos no Firewall')]),
					leasesBadge
				]),
				clearLeasesBtn
			]),
			leasesTableWrap
		]);

		window.setTimeout(function() { self.updateUpnpStatus(); }, 260);

		const upnpTitleActions = E('div', { class: 'ex-card-title-actions' }, [
			pillEl
		]);
		const upnpTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('REDE & JOGOS • ABERTURA AUTOMÁTICA DE PORTAS')]),
				E('h3', {}, [_t('🎮 UPnP IGD & NAT‑PMP (miniupnpd)')])
			]),
			upnpTitleActions
		]);
		const upnpBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				summaryTextEl,
				notInstalledNotice,
				settingsGrid,
				leasesSection
			])
		]);
		const upnpCardEl = E('section', {
			class: 'ex-card ex-upnp-card',
			style: 'margin-bottom: 20px;'
		}, [
			upnpTitle,
			upnpBody
		]);
		const upnpAccordion = setupCardAccordion({
			id: 'upnp',
			cardEl: upnpCardEl,
			titleEl: upnpTitle,
			bodyEl: upnpBody,
			isActive: isActive
		});
		upnpTitleActions.appendChild(upnpAccordion.expandBtn);
		self._upnpAccordion = upnpAccordion;

		return upnpCardEl;
	},
	updateUpnpStatus: function() {
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['upnp-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			const isInstalled = (st.installed !== undefined) ? !!st.installed : true;
			const isEnabled = isInstalled && !!st.enabled;
			const isRunning = isInstalled && !!st.running;
			const pid = st.pid || '';
			const leases = Array.isArray(st.leases) ? st.leases : [];
			const fwEng = st.fw_engine || 'fw4';

			const upnpFeat = (self.feature && self.feature('upnp')) || null;
			if (upnpFeat) {
				upnpFeat.active = isEnabled;
				if (st.installed !== undefined) upnpFeat.installed = isInstalled;
			}

			const notInstBanner = document.getElementById('ex-upnp-not-installed-banner');
			if (notInstBanner) notInstBanner.style.display = isInstalled ? 'none' : 'block';
			['ex-upnp-enable-toggle', 'ex-upnp-secure-toggle', 'ex-upnp-igd-toggle', 'ex-upnp-natpmp-toggle', 'ex-upnp-stun-toggle', 'ex-upnp-igdv1-toggle', 'ex-upnp-ipv6-toggle', 'ex-upnp-clean-interval', 'ex-upnp-listen-port', 'ex-upnp-stun-host', 'ex-upnp-down-mbps', 'ex-upnp-up-mbps', 'ex-upnp-save-btn', 'ex-upnp-restart-btn', 'ex-upnp-clear-btn'].forEach(function(id) {
				const ctrl = document.getElementById(id);
				if (ctrl) ctrl.disabled = !isInstalled;
			});

			if (self._upnpAccordion) {
				self._upnpAccordion.updateActiveState(isEnabled);
			}

			const pill = document.getElementById('ex-upnp-pill');
			if (pill) {
				pill.className = 'ex-pill ' + (isEnabled ? 'online' : 'standby');
				pill.textContent = !isInstalled
					? _t('NÃO INSTALADO')
					: (isEnabled
						? (pid
							? (leases.length === 1 ? _t('ATIVO (PID %s) • %s PORTA') : _t('ATIVO (PID %s) • %s PORTAS')).replace('%s', pid).replace('%s', leases.length)
							: (leases.length === 1 ? _t('ATIVO • %s PORTA') : _t('ATIVO • %s PORTAS')).replace('%s', leases.length))
						: _t('MODO SEGURO (DESATIVADO)'));
			}

			const navBadge = document.getElementById('ex-v2-nav-upnp-badge');
			if (navBadge) {
				navBadge.textContent = isEnabled ? (leases.length > 0 ? (leases.length === 1 ? _t('%s PORTA') : _t('%s PORTAS')).replace('%s', leases.length) : _t('ATIVO')) : 'NAT';
			}

			const enableToggle = document.getElementById('ex-upnp-enable-toggle');
			if (enableToggle) enableToggle.checked = isEnabled;

			const enableDesc = document.getElementById('ex-upnp-enable-desc');
			if (enableDesc) {
				enableDesc.textContent = isEnabled
					? (isRunning
						? (pid
							? _t('Em execução (PID %s) • Firewall %s respondendo a requisições SSDP / NAT-PMP').replace('%s', pid).replace('%s', fwEng.toUpperCase())
							: _t('Em execução • Firewall %s respondendo a requisições SSDP / NAT-PMP').replace('%s', fwEng.toUpperCase()))
						: _t('Habilitado no UCI (aguardando tráfego na interface WAN)'))
					: _t('Desativado (Modo Seguro — nenhuma porta é aberta sem autorização)');
			}

			const secureToggle = document.getElementById('ex-upnp-secure-toggle');
			if (secureToggle && st.secure_mode !== undefined) secureToggle.checked = !!st.secure_mode;

			const igdToggle = document.getElementById('ex-upnp-igd-toggle');
			if (igdToggle && st.enable_upnp !== undefined) igdToggle.checked = !!st.enable_upnp;

			const natpmpToggle = document.getElementById('ex-upnp-natpmp-toggle');
			if (natpmpToggle && st.enable_natpmp !== undefined) natpmpToggle.checked = !!st.enable_natpmp;

			const stunToggle = document.getElementById('ex-upnp-stun-toggle');
			if (stunToggle && st.use_stun !== undefined) stunToggle.checked = !!st.use_stun;

			const igdv1Toggle = document.getElementById('ex-upnp-igdv1-toggle');
			if (igdv1Toggle && st.igdv1 !== undefined) igdv1Toggle.checked = !!st.igdv1;

			const ipv6Toggle = document.getElementById('ex-upnp-ipv6-toggle');
			if (ipv6Toggle && st.ipv6_pinholes !== undefined) ipv6Toggle.checked = !!st.ipv6_pinholes;

			const cleanInp = document.getElementById('ex-upnp-clean-interval');
			if (cleanInp && st.clean_ruleset_interval) cleanInp.value = String(st.clean_ruleset_interval);

			const portInp = document.getElementById('ex-upnp-listen-port');
			if (portInp && st.port !== undefined) portInp.value = String(st.port);

			const stunHostInp = document.getElementById('ex-upnp-stun-host');
			if (stunHostInp && st.stun_host) stunHostInp.value = String(st.stun_host);

			self._upnpAutoSpeed = {
				down: parseInt(st.auto_down_mbps, 10) || 1000,
				up: parseInt(st.auto_up_mbps, 10) || 1000
			};
			const downMbpsVal = parseInt(st.download_mbps, 10) || self._upnpAutoSpeed.down || 1000;
			const upMbpsVal = parseInt(st.upload_mbps, 10) || self._upnpAutoSpeed.up || 1000;
			const downInp = document.getElementById('ex-upnp-down-mbps');
			if (downInp) downInp.value = String(downMbpsVal);
			const upInp = document.getElementById('ex-upnp-up-mbps');
			if (upInp) upInp.value = String(upMbpsVal);
			const hintEl = document.getElementById('ex-upnp-speed-kbs-hint');
			if (hintEl) {
				const dKbs = parseInt(st.download_kbs, 10) || (downMbpsVal * 128);
				const uKbs = parseInt(st.upload_kbs, 10) || (upMbpsVal * 128);
				hintEl.textContent = 'UCI KB/s: ↓ ' + dKbs + ' KB/s • ↑ ' + uKbs + ' KB/s';
			}

			const leasesBadge = document.getElementById('ex-upnp-leases-badge');
			if (leasesBadge) {
				leasesBadge.className = 'ex-pill ' + (leases.length > 0 ? 'online' : 'standby');
				leasesBadge.textContent = (leases.length === 1 ? _t('%s Porta Ativa') : _t('%s Portas Ativas')).replace('%s', leases.length);
			}

			const leasesBody = document.getElementById('ex-upnp-leases-body');
			if (leasesBody) {
				leasesBody.innerHTML = '';
				if (!leases.length) {
					leasesBody.style.padding = '14px';
					leasesBody.style.textAlign = 'center';
					leasesBody.textContent = isEnabled
						? _t('Nenhum redirecionamento dinâmico ativo no momento. As portas aparecerão aqui automaticamente quando um console ou jogo solicitar abertura via UPnP / NAT‑PMP.')
						: _t('O daemon UPnP está desativado (Modo Seguro). Ative acima caso seus jogos ou consoles acusem NAT Estrito / Tipo 3.');
				} else {
					leasesBody.style.padding = '0';
					leasesBody.style.textAlign = 'left';
					const rows = leases.map(function(item) {
						const proto = String(item.proto || 'UDP').toUpperCase();
						const extPort = String(item.ext_port || '');
						const intAddr = String(item.int_addr || '');
						const intPort = String(item.int_port || extPort);
						const hostLbl = item.hostname ? (intAddr + ' (' + item.hostname + ')') : intAddr;
						const descLbl = item.desc || _t('Mapeamento UPnP / NAT-PMP');
						const isTcp = proto === 'TCP';
						return E('tr', { style: 'border-top: 1px solid rgba(255,255,255,0.06);' }, [
							E('td', { style: 'padding: 10px 12px; font-weight: 700; white-space: nowrap;' }, [hostLbl]),
							E('td', { style: 'padding: 10px 12px;' }, [
								E('span', {
									class: 'ex-perf-badge ' + (isTcp ? 'badge-green' : 'badge-blue'),
									style: 'font-size: 11px; padding: 2px 7px;'
								}, [proto])
							]),
							E('td', { style: 'padding: 10px 12px; font-family: monospace; font-weight: 700; color: #38bdf8;' }, [extPort]),
							E('td', { style: 'padding: 10px 12px; font-family: monospace;' }, [intPort]),
							E('td', { style: 'padding: 10px 12px; color: #cbd5e1;' }, [descLbl]),
							E('td', { style: 'padding: 10px 12px; text-align: right;' }, [
								E('button', {
									type: 'button',
									class: 'ex-mini-button',
									style: 'min-height: 32px; padding: 4px 10px; font-size: 12px;',
									title: _t('Revogar esta porta do firewall'),
									click: function() { self.deleteUpnpLease(proto, extPort); }
								}, [_t('🗑️ Revogar')])
							])
						]);
					});
					const tbl = E('table', {
						style: 'width: 100%; border-collapse: collapse; font-size: 12.5px; min-width: 520px;'
					}, [
						E('thead', {}, [
							E('tr', { style: 'background: rgba(255,255,255,0.04); text-align: left; color: #94a3b8; font-size: 11.5px; text-transform: uppercase;' }, [
								E('th', { style: 'padding: 9px 12px;' }, [_t('Dispositivo Cliente')]),
								E('th', { style: 'padding: 9px 12px;' }, [_t('Protocolo')]),
								E('th', { style: 'padding: 9px 12px;' }, [_t('Porta Externa')]),
								E('th', { style: 'padding: 9px 12px;' }, [_t('Porta Interna')]),
								E('th', { style: 'padding: 9px 12px;' }, [_t('Aplicação / Jogo')]),
								E('th', { style: 'padding: 9px 12px; text-align: right;' }, [_t('Ação')])
							])
						]),
						E('tbody', {}, rows)
					]);
					leasesBody.appendChild(tbl);
				}
			}
		}).catch(function() {});
	},
	saveUpnpSettings: function(silentToggle) {
		const self = this;
		const upnpFeat = (this.feature && this.feature('upnp')) || null;
		if (upnpFeat && upnpFeat.installed === false) {
			ui.addNotification(null, E('p', {}, [_t('O serviço miniupnpd não está instalado neste roteador. Instale UPnP na Central de Recursos para habilitar.')]), 'warning');
			return Promise.resolve();
		}
		const enableToggle = document.getElementById('ex-upnp-enable-toggle');
		const secureToggle = document.getElementById('ex-upnp-secure-toggle');
		const igdToggle = document.getElementById('ex-upnp-igd-toggle');
		const natpmpToggle = document.getElementById('ex-upnp-natpmp-toggle');
		const stunToggle = document.getElementById('ex-upnp-stun-toggle');
		const igdv1Toggle = document.getElementById('ex-upnp-igdv1-toggle');
		const ipv6Toggle = document.getElementById('ex-upnp-ipv6-toggle');
		const cleanInp = document.getElementById('ex-upnp-clean-interval');
		const portInp = document.getElementById('ex-upnp-listen-port');
		const stunHostInp = document.getElementById('ex-upnp-stun-host');
		const downInp = document.getElementById('ex-upnp-down-mbps');
		const upInp = document.getElementById('ex-upnp-up-mbps');
		const saveBtn = document.getElementById('ex-upnp-save-btn');

		const enabled = (enableToggle && enableToggle.checked) ? '1' : '0';
		const enableUpnp = (igdToggle && !igdToggle.checked) ? '0' : '1';
		const enableNatpmp = (natpmpToggle && !natpmpToggle.checked) ? '0' : '1';
		const secureMode = (secureToggle && !secureToggle.checked) ? '0' : '1';
		const useStun = (stunToggle && !stunToggle.checked) ? '0' : '1';
		const igdv1 = (igdv1Toggle && igdv1Toggle.checked) ? '1' : '0';
		const ipv6Pinholes = (ipv6Toggle && !ipv6Toggle.checked) ? '0' : '1';
		const stunHost = (stunHostInp && stunHostInp.value.trim()) || 'stun.cloudflare.com';
		const cleanInterval = (cleanInp && cleanInp.value.trim()) || '600';
		const listenPort = (portInp && portInp.value.trim()) || '5000';
		const downMbps = (downInp && downInp.value.trim()) || '1000';
		const upMbps = (upInp && upInp.value.trim()) || '1000';

		if (saveBtn && !silentToggle) {
			saveBtn.disabled = true;
			saveBtn.textContent = _t('⏳ Aplicando…');
		}

		return fs.exec('/usr/sbin/equipe-dashboard-control', [
			'upnp-save',
			enabled,
			enableUpnp,
			enableNatpmp,
			secureMode,
			useStun,
			stunHost,
			cleanInterval,
			listenPort,
			downMbps,
			upMbps,
			igdv1,
			ipv6Pinholes
		]).then(function(r) {
			if (saveBtn && !silentToggle) {
				saveBtn.disabled = false;
				saveBtn.textContent = _t('💾 Salvar e Aplicar Ajustes UPnP');
			}
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar ajustes do UPnP'));
			if (!silentToggle) {
				ui.addNotification(null, E('p', {}, [_t('Ajustes do UPnP / NAT‑PMP salvos e aplicados com sucesso.')]));
			}
			if (typeof self.applyFeatureVisibilityAndLifecycle === 'function') {
				const f = self.feature && self.feature('upnp');
				if (f) f.active = (enabled === '1');
				self.applyFeatureVisibilityAndLifecycle(self.dashboardRoot);
			}
			if (typeof self.updateNatStatus === 'function') self.updateNatStatus();
			return self.updateUpnpStatus();
		}).catch(function(e) {
			if (saveBtn && !silentToggle) {
				saveBtn.disabled = false;
				saveBtn.textContent = _t('💾 Salvar e Aplicar Ajustes UPnP');
			}
			ui.addNotification(null, E('p', {}, [e.message || _t('Erro ao aplicar UPnP')]), 'danger');
			self.updateUpnpStatus();
		});
	},
	deleteUpnpLease: function(proto, extPort) {
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['upnp-delete-lease', String(proto), String(extPort)]).then(function(r) {
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao revogar porta UPnP'));
			ui.addNotification(null, E('p', {}, [_t('Porta %s %s revogada do firewall com sucesso.').replace('%s', proto).replace('%s', extPort)]));
			return self.updateUpnpStatus();
		}).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	clearUpnpLeases: function() {
		const self = this;
		const btn = document.getElementById('ex-upnp-clear-btn');
		if (btn) btn.disabled = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['upnp-clear-leases']).then(function(r) {
			if (btn) btn.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao limpar mapeamentos UPnP'));
			ui.addNotification(null, E('p', {}, [_t('Todos os redirecionamentos dinâmicos UPnP foram limpos com sucesso.')]));
			return self.updateUpnpStatus();
		}).catch(function(e) {
			if (btn) btn.disabled = false;
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	restartUpnpDaemon: function() {
		const self = this;
		const btn = document.getElementById('ex-upnp-restart-btn');
		if (btn) {
			btn.disabled = true;
			btn.textContent = _t('⏳ Reiniciando…');
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['upnp-restart']).then(function(r) {
			if (btn) {
				btn.disabled = false;
				btn.textContent = _t('🔄 Reiniciar miniupnpd');
			}
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao reiniciar miniupnpd'));
			ui.addNotification(null, E('p', {}, [_t('Daemon miniupnpd reiniciado com sucesso.')]));
			return self.updateUpnpStatus();
		}).catch(function(e) {
			if (btn) {
				btn.disabled = false;
				btn.textContent = _t('🔄 Reiniciar miniupnpd');
			}
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	dmzCard: function() {
		const self = this;
		const pillEl = E('span', { id: 'ex-dmz-pill', class: 'ex-pill standby' }, [_t('CONSULTANDO…')]);
		const summaryTextEl = E('p', { id: 'ex-dmz-summary', class: 'ex-muted', style: 'margin: 6px 0 12px; line-height: 1.45; font-size: 13px;' }, [
			_t('Encaminha todas as portas e conexões não mapeadas recebidas da internet diretamente para um único aparelho (PC Gamer, Console ou Servidor), garantindo NAT Tipo 1 / Aberto.')
		]);

		const hostPreviewEl = E('div', { id: 'ex-dmz-host-preview', style: 'margin-bottom: 14px;' }, [
			E('div', { class: 'ex-muted', style: 'font-size: 13px; font-style: italic;' }, [_t('Carregando dados da DMZ…')])
		]);

		const toggleInput = E('input', { id: 'ex-dmz-toggle', type: 'checkbox', 'aria-label': _t('Ativar ou Desativar DMZ') });
		toggleInput.addEventListener('change', function(ev) {
			const chk = ev.currentTarget;
			const enable = chk.checked;
			if (enable) {
				chk.checked = false;
				self.showDmzModal();
			} else {
				chk.disabled = true;
				fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-set', '0']).then(function(r) {
					chk.disabled = false;
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao desativar DMZ'));
					ui.addNotification(null, E('p', {}, [_t('DMZ desativada com sucesso.')]));
					self.updateDmzStatus();
					if (typeof self.updateNatStatus === 'function') self.updateNatStatus();
				}).catch(function(e) {
					chk.disabled = false;
					chk.checked = true;
					ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
				});
			}
		});

		const toggleRow = E('div', { class: 'ex-channel-mode-control', style: 'margin-bottom: 12px;' }, [
			E('div', {}, [
				E('strong', {}, [_t('Zona Desmilitarizada Ativa')]),
				E('small', { id: 'ex-dmz-toggle-desc', class: 'ex-muted' }, [_t('Nenhum tráfego exposto no momento')])
			]),
			E('label', { class: 'ex-switch' }, [
				toggleInput,
				E('span', { class: 'ex-switch-slider' })
			])
		]);

		const actionBtn = E('button', {
			id: 'ex-dmz-action-btn',
			class: 'btn cbi-button cbi-button-neutral',
			style: 'width: 100%; min-height: 40px; font-weight: 700; border-radius: 10px; display: flex; align-items: center; justify-content: center; gap: 8px;',
			click: function() { self.showDmzModal(); }
		}, [ _t('🎯 Escolher Dispositivo para DMZ (Host Aberto)') ]);

		window.setTimeout(function() { self.updateDmzStatus(); }, 300);

		const dmzTitleActions = E('div', { class: 'ex-card-title-actions' }, [
			pillEl
		]);
		const dmzTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('REDE & JOGOS • CONECTIVIDADE')]),
				E('h3', {}, [_t('Zona Desmilitarizada (DMZ)')])
			]),
			dmzTitleActions
		]);
		const dmzBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				summaryTextEl,
				toggleRow,
				hostPreviewEl,
				actionBtn
			])
		]);
		const dmzCard = E('section', { class: 'ex-card ex-dmz-card', style: 'margin-bottom: 20px;' }, [
			dmzTitle,
			dmzBody
		]);
		const dmzAccordion = setupCardAccordion({
			id: 'dmz',
			cardEl: dmzCard,
			titleEl: dmzTitle,
			bodyEl: dmzBody,
			isActive: !!self.dmzActive
		});
		dmzTitleActions.appendChild(dmzAccordion.expandBtn);
		self._dmzAccordion = dmzAccordion;

		return dmzCard;
	},
	updateDmzStatus: function() {
		const self = this;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			const isEnabled = !!st.enabled;
			const destIp = st.dest_ip || '';
			const mac = st.mac || '';
			const devName = st.name || (destIp ? 'Host ' + destIp : '');

			self.dmzActive = isEnabled;
			self.dmzDestIp = destIp;
			self.dmzMac = mac;

			if (self._dmzAccordion) {
				self._dmzAccordion.updateActiveState(isEnabled);
			}

			const pill = document.getElementById('ex-dmz-pill');
			if (pill) {
				pill.className = 'ex-pill ' + (isEnabled ? 'online' : 'standby');
				pill.textContent = isEnabled ? _t('ATIVO • %s').replace('%s', devName || destIp) : _t('DESATIVADO');
			}

			const toggle = document.getElementById('ex-dmz-toggle');
			if (toggle) {
				toggle.checked = isEnabled;
			}

			const toggleDesc = document.getElementById('ex-dmz-toggle-desc');
			if (toggleDesc) {
				toggleDesc.textContent = isEnabled
					? _t('Direcionado para %s (%s)').replace('%s', devName || destIp).replace('%s', destIp)
					: _t('Nenhum tráfego exposto no momento');
			}

			const preview = document.getElementById('ex-dmz-host-preview');
			if (preview) {
				if (isEnabled && destIp) {
					const icon = getDeviceIcon(devName);
					preview.innerHTML = '';
					preview.appendChild(E('div', { class: 'ex-dmz-host-box' }, [
						E('div', { class: 'ex-dmz-host-info' }, [
							E('span', { class: 'ex-dmz-host-icon' }, [ icon ]),
							E('div', { class: 'ex-dmz-host-details' }, [
								E('span', { class: 'ex-dmz-host-name' }, [
									devName || _t('Host DMZ'),
									E('span', { class: 'ex-device-badge badge-ipv6', style: 'background:rgba(244,63,94,0.18);color:#f43f5e;border:1px solid rgba(244,63,94,0.35);font-size:0.68rem;padding:2px 6px;border-radius:6px;' }, [ _t('⚡ NAT TIPO 1 / ABERTO') ])
								]),
								E('span', { class: 'ex-dmz-host-ip' }, [ destIp + (mac ? ' • ' + mac : '') ])
							])
						]),
						E('button', {
							class: 'ex-mini-button',
							style: 'background:rgba(239,68,68,0.14);color:#f87171;border:1px solid rgba(239,68,68,0.3);min-height:36px;padding:6px 12px;',
							title: _t('Desativar DMZ'),
							click: function() {
								fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-set', '0']).then(function(res) {
									if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao desativar DMZ'));
									ui.addNotification(null, E('p', {}, [_t('DMZ desativada.')]));
									self.updateDmzStatus();
									if (typeof self.updateNatStatus === 'function') self.updateNatStatus();
								}).catch(function(err) {
									ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
								});
							}
						}, [ _t('Desativar') ])
					]));
				} else {
					preview.innerHTML = '';
					preview.appendChild(E('div', {
						style: 'padding: 12px 14px; border-radius: 10px; background: rgba(127,127,127,0.06); border: 1px dashed rgba(127,127,127,0.22); font-size: 0.82rem; color: #94a3b8; display:flex; align-items:center; gap:8px;'
					}, [
						E('span', { style: 'font-size: 1rem;' }, ['🛡️']),
						E('span', {}, [_t('Nenhum dispositivo na DMZ. Todas as conexões externas não solicitadas são bloqueadas pelo firewall do roteador.')])
					]));
				}
			}

			const actionBtn = document.getElementById('ex-dmz-action-btn');
			if (actionBtn) {
				actionBtn.textContent = isEnabled
					? _t('🎯 Trocar Dispositivo DMZ (Host Aberto)')
					: _t('🎯 Escolher Dispositivo para DMZ (Host Aberto)');
			}
		}).catch(function() {});
	},
	showDmzModal: function() {
		const self = this;
		ui.showModal(_t('Zona Desmilitarizada (DMZ) • Host Gamer'), [
			E('p', { class: 'ex-muted' }, [_t('Carregando dados da rede e dispositivos…')])
		]);

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-status']).then(function(r) {
			let curDmz = {};
			try { curDmz = JSON.parse(r.stdout || '{}'); } catch(e) {}
			const isCurrentlyActive = !!curDmz.enabled;
			let selectedIp = curDmz.dest_ip || '';
			let selectedMac = curDmz.mac || '';
			let selectedName = curDmz.name || '';

			const knownDevices = [];
			const seenMacs = {};

			if (self.devices && self.devices.length) {
				self.devices.forEach(function(d) {
					const m = String(d.mac || '').toUpperCase();
					if (m && !seenMacs[m]) {
						seenMacs[m] = true;
						const validIp = (d.ip && d.ip !== '—') ? d.ip : '';
						knownDevices.push({
							mac: m,
							ip: validIp,
							name: d.name || _t('Dispositivo %s').replace('%s', validIp || m),
							isWifi: !!d.isWifi,
							band: d.band || ''
						});
					}
				});
			}

			if (self.currentData) {
				const leases = (self.currentData.leases && self.currentData.leases.dhcp_leases) || [];
				const names = friendlyMap(self.currentData.names || {});
				const dhcpValues = values(self.currentData.dhcpConfig || {});

				leases.forEach(function(l) {
					const m = String(l.mac || l.macaddr || '').toUpperCase();
					const devIp = l.ipaddr || l.ip || '';
					if (m && !seenMacs[m]) {
						seenMacs[m] = true;
						const devName = names[m] || l.hostname || _t('Dispositivo %s').replace('%s', devIp || m);
						knownDevices.push({
							mac: m,
							ip: devIp,
							name: devName,
							isWifi: false
						});
					} else if (m && seenMacs[m] && devIp) {
						const dev = knownDevices.find(function(d){ return d.mac === m; });
						if (dev && !dev.ip) dev.ip = devIp;
					}
				});

				const main = assocMap(self.currentData.mainAssoc || {});
				Object.keys(main).forEach(function(m) {
					const u = m.toUpperCase();
					if (!seenMacs[u]) {
						seenMacs[u] = true;
						knownDevices.push({
							mac: u,
							ip: main[m].ip || '',
							name: names[u] || _t('Dispositivo Wi-Fi'),
							isWifi: true,
							band: main[m].band || '5g'
						});
					} else {
						const found = knownDevices.find(function(d){ return d.mac === u; });
						if (found) { found.isWifi = true; found.band = main[m].band || '5g'; }
					}
				});

				Object.keys(dhcpValues).forEach(function(k) {
					const h = dhcpValues[k];
					if (h && h['.type'] === 'host' && h.mac) {
						const macs = Array.isArray(h.mac) ? h.mac : String(h.mac).split(/\s+/);
						macs.forEach(function(m) {
							const u = String(m).toUpperCase();
							if (!seenMacs[u] && h.ip) {
								seenMacs[u] = true;
								knownDevices.push({
									mac: u,
									ip: h.ip,
									name: names[u] || h.name || _t('Dispositivo Fixo'),
									isWifi: false
								});
							} else if (seenMacs[u] && h.ip) {
								const dev = knownDevices.find(function(d){ return d.mac === u; });
								if (dev && !dev.ip) dev.ip = h.ip;
							}
						});
					}
				});

				const arpText = String(self.currentData.arpTable || '');
				if (arpText) {
					const arpLines = arpText.split('\n');
					for (let i = 1; i < arpLines.length; i++) {
						const cols = arpLines[i].trim().split(/\s+/);
						if (cols.length >= 6) {
							const aIp = cols[0];
							const aMac = String(cols[3] || '').toUpperCase();
							if (aMac && aMac !== '00:00:00:00:00:00' && cols[2] === '0x2') {
								const dev = knownDevices.find(function(d){ return d.mac === aMac; });
								if (dev && !dev.ip) dev.ip = aIp;
							}
						}
					}
				}
			}

			if (selectedIp && !knownDevices.find(function(d){ return d.ip === selectedIp; })) {
				knownDevices.unshift({
					mac: selectedMac || '',
					ip: selectedIp,
					name: selectedName || _t('Host DMZ (%s)').replace('%s', selectedIp),
					isWifi: false
				});
			}

			const infoBox = E('div', {
				class: 'ex-priority-desc-box',
				style: 'margin-bottom: 14px; border: 1px solid rgba(255,255,255,.1); padding: 14px; border-radius: 12px; background: rgba(15,23,42,.6);'
			}, [
				E('div', { style: 'display:flex; align-items:center; gap:8px; margin-bottom:8px;' }, [
					E('span', { style: 'font-size:1.3rem;' }, ['🎮']),
					E('strong', { style: 'font-size:0.95rem; color:#f8fafc;' }, [_t('Como Funciona a DMZ no ARK Router:')])
				]),
				E('p', { class: 'ex-muted', style: 'margin:0 0 10px; font-size:0.83rem; line-height:1.45;' }, [
					_t('A DMZ (Zona Desmilitarizada) encaminha todas as portas e conexões não mapeadas recebidas da internet para o aparelho selecionado. Isso garante NAT Tipo 1 / Aberto em consoles (PS5, Xbox Series, Switch) e jogos de PC (Call of Duty, FIFA, GTA), eliminando quedas em salas e partidas online.')
				]),
				E('div', { style: 'padding:8px 10px; border-radius:8px; background:rgba(244,63,94,0.12); border:1px solid rgba(244,63,94,0.3); font-size:0.8rem; color:#fca5a5; line-height:1.35;' }, [
					_t('🛡️ Segurança Preservada: Apenas o aparelho escolhido recebe as conexões diretas da WAN. Todos os demais dispositivos da sua casa continuam 100% isolados e protegidos pelo firewall do roteador.')
				])
			]);

			const ipInput = E('input', {
				class: 'cbi-input-text',
				value: selectedIp,
				placeholder: _t('Ex.: 192.168.73.90'),
				style: 'width: 100%; font-family: monospace; font-size: 0.95rem;',
				inputmode: 'decimal'
			});

			const cardsContainer = E('div', { class: 'ex-dmz-device-grid' });
			const deviceCardEls = [];

			const updateSelection = function(targetIp, targetMac, targetName) {
				selectedIp = targetIp || '';
				selectedMac = targetMac || '';
				selectedName = targetName || '';
				ipInput.value = selectedIp;
				deviceCardEls.forEach(function(item) {
					const match = (selectedIp && item.ip && item.ip === selectedIp) ||
					              (!selectedIp && selectedMac && item.mac && item.mac === selectedMac);
					item.el.classList.toggle('is-active', !!match);
				});
				if (!selectedIp) {
					ipInput.focus();
				}
			};

			ipInput.addEventListener('input', function() {
				selectedIp = ipInput.value.trim();
				const exact = knownDevices.find(function(d){ return d.ip && d.ip === selectedIp; });
				if (exact) {
					selectedMac = exact.mac || '';
					selectedName = exact.name || '';
				} else {
					selectedMac = '';
					selectedName = '';
				}
				deviceCardEls.forEach(function(item) {
					const match = (selectedIp && item.ip && item.ip === selectedIp);
					item.el.classList.toggle('is-active', !!match);
				});
			});

			knownDevices.forEach(function(d) {
				const isIt = (d.ip && d.ip === selectedIp) || (!selectedIp && d.mac && d.mac === selectedMac);
				const icon = getDeviceIcon(d.name);
				const card = E('div', {
					class: 'ex-dmz-device-card' + (isIt ? ' is-active' : ''),
					click: function() { updateSelection(d.ip, d.mac, d.name); }
				}, [
					E('span', { class: 'ex-dmz-device-card-icon' }, [ icon ]),
					E('div', { class: 'ex-dmz-device-card-details' }, [
						E('span', { class: 'ex-dmz-device-card-name' }, [ d.name ]),
						E('span', { class: 'ex-dmz-device-card-ip' }, [ d.ip ? d.ip : d.mac ]),
						E('span', { class: 'ex-dmz-device-card-badge' }, [ d.isWifi ? ('Wi-Fi ' + (d.band === '5g' ? '5 GHz' : '2.4 GHz')) : _t('Cabo / LAN') ])
					])
				]);
				deviceCardEls.push({ ip: d.ip, mac: d.mac, name: d.name, el: card });
				cardsContainer.appendChild(card);
			});

			const manualBlock = E('div', { style: 'margin-top: 14px; padding-top: 12px; border-top: 1px solid rgba(255,255,255,0.08);' }, [
				E('label', { style: 'display:flex; flex-direction:column; gap:4px; font-weight:650; font-size:0.85rem;' }, [
					E('span', {}, [_t('Endereço IPv4 do Dispositivo em DMZ:')]),
					ipInput
				]),
				E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px;' }, [
					_t('Dica: Ao selecionar um dispositivo acima ou digitar o IP, o ARK Router manterá a concessão estática do DHCP para que o aparelho nunca mude de IP.')
				])
			]);

			const btnCancel = E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]);
			const btnDisable = isCurrentlyActive ? E('button', {
				class: 'btn cbi-button cbi-button-negative',
				style: 'min-height: 40px;',
				click: function(ev) {
					const btn = ev.currentTarget;
					btn.disabled = true;
					btn.textContent = _t('Desativando…');
					fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-set', '0']).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao desativar DMZ'));
						closeModal();
						ui.addNotification(null, E('p', {}, [_t('DMZ desativada com sucesso.')]));
						self.updateDmzStatus();
						if (typeof self.updateNatStatus === 'function') self.updateNatStatus();
					}).catch(function(err) {
						btn.disabled = false;
						btn.textContent = _t('Desativar DMZ');
						ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
					});
				}
			}, [_t('Desativar DMZ')]) : '';

			const btnSave = E('button', {
				class: 'btn cbi-button cbi-button-positive',
				style: 'min-height: 40px; font-weight: 700;',
				click: function(ev) {
					const btn = ev.currentTarget;
					const finalIp = ipInput.value.trim();
					if (!finalIp) {
						ui.addNotification(null, E('p', {}, [_t('Informe o endereço IP do dispositivo para a DMZ.')]), 'danger');
						return;
					}
					btn.disabled = true;
					btn.textContent = _t('Aplicando DMZ…');

					const matched = knownDevices.find(function(d){ return d.ip === finalIp; });
					const finalMac = matched ? (matched.mac || '') : ((finalIp && st && finalIp === st.dest_ip) ? selectedMac : '');
					const finalName = matched ? (matched.name || '') : ((finalIp && st && finalIp === st.dest_ip) ? selectedName : '');

					fs.exec('/usr/sbin/equipe-dashboard-control', ['dmz-set', '1', finalIp, finalMac, finalName]).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao salvar DMZ'));
						closeModal();
						ui.addNotification(null, E('p', {}, [_t('DMZ ativada com sucesso para %s!').replace('%s', finalName || finalIp)]));
						self.updateDmzStatus();
						if (typeof self.updateNatStatus === 'function') self.updateNatStatus();
					}).catch(function(err) {
						btn.disabled = false;
						btn.textContent = _t('Salvar e Ativar DMZ');
						ui.addNotification(null, E('p', {}, [_t(err.message)]), 'danger');
					});
				}
			}, [_t('Salvar e Ativar DMZ')]);

			const modalBody = [
				infoBox,
				E('div', { style: 'font-weight:700; font-size:0.88rem; margin-bottom:6px;' }, [_t('Selecione o Dispositivo da Rede com 1 Clique:')]),
				cardsContainer,
				manualBlock,
				E('div', { class: 'right', style: 'display:flex; justify-content:flex-end; gap:8px; margin-top:16px;' }, [
					btnCancel,
					btnDisable,
					btnSave
				])
			];

			ui.showModal(_t('Zona Desmilitarizada (DMZ) • Host Gamer'), modalBody);
		}).catch(function(e) {
			ui.hideModal();
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},

	showThermalModal: function() {
		const hwInfo = (this.currentData && this.currentData.hardwareInfo) || {};
		const sensors = hwInfo.thermal_sensors || [];
		if (!sensors.length) {
			ui.showModal(_t('Sensores Térmicos'), [
				E('p', { class: 'ex-muted' }, [_t('Este roteador não possui sensores térmicos expostos pelo hardware ou kernel.')]),
				E('div', { class: 'right', style: 'margin-top: 20px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', style: 'min-height: 40px; padding: 0 20px; user-select: none;', 'click': ui.hideModal }, [_t('Fechar')])
				])
			]);
			return;
		}
		const sensorCards = sensors.map(function(s) {
			const temp = s.temp_c || 0;
			const warn = Number(s.warn_c) || 75;
			const crit = Number(s.crit_c) || 90;
			const isCrit = temp >= crit;
			const isWarn = temp >= warn;
			const color = isCrit ? '#ef4444' : (isWarn ? '#f59e0b' : '#10b981');
			const statusText = isCrit ? _t('Temperatura crítica') : (isWarn ? _t('Temperatura elevada') : _t('Temperatura ideal / estável'));
			const limitText = (s.warn_c && s.crit_c) ? (' • ' + _t('alerta %s°C / limite %s°C').replace('%s', s.warn_c).replace('%s', s.crit_c)) : '';
			return E('div', {
				class: 'ex-card',
				style: 'padding:14px 16px;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.08);border-radius:10px;display:flex;align-items:center;justify-content:space-between;margin-bottom:8px;'
			}, [
				E('div', {}, [
					E('strong', { style: 'display:block;font-size:0.95rem;color:#fff;' }, [_t(s.name)]),
					E('small', { style: 'color:var(--ark-text-muted, #94a3b8);' }, [_t('Tipo: %s • %s').replace('%s', s.type || _t('genérico')).replace('%s', statusText) + limitText])
				]),
				E('div', { style: 'text-align:right;' }, [
					E('span', { style: 'font-size:1.45rem;font-weight:800;color:' + color + ';' }, [temp + ' °C'])
				])
			]);
		});

		ui.showModal(_t('Sensores Térmicos do Hardware'), [
			E('p', { class: 'ex-muted' }, [_t('Leituras térmicas em tempo real coletadas diretamente dos sensores físicos da placa do roteador.')]),
			E('div', { style: 'display:flex;flex-direction:column;gap:6px;margin:16px 0;' }, sensorCards),
			E('div', { class: 'right', style: 'margin-top: 15px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', style: 'min-height: 40px; padding: 0 20px; user-select: none;', 'click': ui.hideModal }, [_t('Fechar')])
			])
		]);
	},
	showNetworkModeModal: function() {
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['system-network-mode-get'])
		.then(L.bind(function(res) {
			let diag = {};
			try { diag = JSON.parse(res.stdout || '{}'); } catch(e) {}
			const currentRole = diag.role || '';
			const isCurrentlyHub = (diag.mode === 'hub' || currentRole === 'hub');
			const isCurrentlyAp = !isCurrentlyHub && (diag.mode === 'ap' || currentRole === 'secondary' || currentRole === 'satellite' || (diag.dhcp_disabled && diag.gateway));
			const isBridgeMode = isCurrentlyAp || isCurrentlyHub;
			const currentMode = isCurrentlyHub ? 'hub' : (isCurrentlyAp ? 'ap' : 'router');

			const modeRouterRadio = E('input', { type: 'radio', name: 'ark_net_mode', value: 'router', id: 'ark-opmode-router' });
			const modeApRadio = E('input', { type: 'radio', name: 'ark_net_mode', value: 'ap', id: 'ark-opmode-ap' });
			const modeHubRadio = E('input', { type: 'radio', name: 'ark_net_mode', value: 'hub', id: 'ark-opmode-hub' });
			modeRouterRadio.checked = (currentMode === 'router');
			modeApRadio.checked = (currentMode === 'ap');
			modeHubRadio.checked = (currentMode === 'hub');

			const apIpDhcpRadio = E('input', { type: 'radio', name: 'ark_ap_ip_type', value: 'dhcp', id: 'ark-ap-ip-dhcp' });
			const apIpStaticRadio = E('input', { type: 'radio', name: 'ark_ap_ip_type', value: 'static', id: 'ark-ap-ip-static' });
			if (diag.lan_proto === 'static' || isBridgeMode) {
				apIpStaticRadio.checked = true;
				apIpDhcpRadio.checked = false;
			} else {
				apIpDhcpRadio.checked = true;
				apIpStaticRadio.checked = false;
			}

			const hubWifiKeepRadio = E('input', { type: 'radio', name: 'ark_hub_wifi_policy', value: 'keep', id: 'ark-hub-wifi-keep', checked: true });
			const hubWifiOffRadio = E('input', { type: 'radio', name: 'ark_hub_wifi_policy', value: 'off', id: 'ark-hub-wifi-off' });
			const hubWifiOnRadio = E('input', { type: 'radio', name: 'ark_hub_wifi_policy', value: 'on', id: 'ark-hub-wifi-on' });

			let suggestedGw = diag.gateway || diag.current_gw || '';
			let suggestedApIp = '';
			if (isBridgeMode && diag.lan_proto === 'static' && diag.lan_ip) {
				suggestedApIp = diag.lan_ip;
			} else if (suggestedGw && /^(\d{1,3}\.){3}\d{1,3}$/.test(suggestedGw)) {
				const parts = suggestedGw.split('.');
				const lastOctet = parseInt(parts[3], 10);
				const candidate = (lastOctet === 1) ? 2 : (lastOctet === 254 ? 253 : (lastOctet < 100 ? lastOctet + 1 : 2));
				parts[3] = String(candidate);
				suggestedApIp = parts.join('.');
			} else {
				suggestedApIp = (diag.lan_ip && diag.lan_ip !== '192.168.1.1') ? diag.lan_ip.replace(/\.\d+$/, '.2') : '192.168.73.2';
				if (!suggestedGw) suggestedGw = suggestedApIp.replace(/\.\d+$/, '.1');
			}
			const suggestedDns = diag.dns || suggestedGw || '1.1.1.1 8.8.8.8';

			const staticIpInput = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:100%; box-sizing:border-box;', placeholder: _t('Ex.: %s').replace('%s', suggestedApIp), value: (isBridgeMode && diag.lan_proto === 'static' ? diag.lan_ip : suggestedApIp) });
			const staticMaskInput = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:100%; box-sizing:border-box;', placeholder: '255.255.255.0', value: diag.netmask || '255.255.255.0' });
			const staticGwInput = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:100%; box-sizing:border-box;', placeholder: _t('Ex.: %s').replace('%s', suggestedGw || '192.168.73.1'), value: suggestedGw });
			const staticDnsInput = E('input', { type: 'text', class: 'cbi-input-text', style: 'width:100%; box-sizing:border-box;', placeholder: _t('Ex.: 1.1.1.1 8.8.8.8'), value: suggestedDns });

			const staticFieldsBox = E('div', { id: 'ark-ap-static-fields', style: 'display:' + (apIpStaticRadio.checked ? 'grid' : 'none') + '; grid-template-columns: 1fr 1fr; gap: 10px; margin-top: 10px;' }, [
				E('div', {}, [
					E('label', { style: 'display:block; font-size:12px; font-weight:600; margin-bottom:3px; color:#e2e8f0;' }, [_t('1. IP deste Aparelho (Secundário / HUB):')]),
					staticIpInput,
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:3px; font-size:11px;' }, [_t('O IP que este roteador terá na rede local do mestre.')])
				]),
				E('div', {}, [
					E('label', { style: 'display:block; font-size:12px; font-weight:600; margin-bottom:3px; color:#e2e8f0;' }, [_t('2. Máscara de sub-rede:')]),
					staticMaskInput,
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:3px; font-size:11px;' }, [_t('Geralmente 255.255.255.0 para redes residenciais.')])
				]),
				E('div', {}, [
					E('label', { style: 'display:block; font-size:12px; font-weight:600; margin-bottom:3px; color:#e2e8f0;' }, [_t('3. Gateway (IP do Roteador Mestre):')]),
					staticGwInput,
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:3px; font-size:11px;' }, [_t('O endereço do roteador principal onde a internet chega.')])
				]),
				E('div', {}, [
					E('label', { style: 'display:block; font-size:12px; font-weight:600; margin-bottom:3px; color:#e2e8f0;' }, [_t('4. Servidor(es) DNS:')]),
					staticDnsInput,
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:3px; font-size:11px;' }, [_t('Para este roteador sincronizar horário e checar atualizações.')])
				])
			]);

			const computeSafeRescueIp = function(proto, ipVal, gwVal) {
				const ipv4Re = /^(\d{1,3}\.){3}\d{1,3}$/;
				const subOf = function(v) { return (v && ipv4Re.test(v)) ? v.split('.').slice(0, 3).join('.') : ''; };
				const collides = function(cand) {
					const cSub = subOf(cand);
					const ipSub = subOf(ipVal), gwSub = subOf(gwVal), curSub = subOf(diag.current_gw || '');
					if (ipVal && (cand === ipVal || (ipSub && cSub === ipSub))) return true;
					if (gwVal && (cand === gwVal || (gwSub && cSub === gwSub))) return true;
					if (proto === 'dhcp') {
						if (curSub && cSub === curSub) return true;
						if (cSub === '192.168.1' || cSub === '192.168.0') return true;
					}
					return false;
				};
				const initial = diag.rescue_ip || diag.lan_ip || '192.168.12.1';
				if (!collides(initial)) return { ip: initial, adjusted: false };
				const fallbacks = ['192.168.12.1', '192.168.13.1', '192.168.254.1', '192.168.254.254'];
				for (let i = 0; i < fallbacks.length; i++) {
					if (!collides(fallbacks[i])) return { ip: fallbacks[i], adjusted: true };
				}
				return { ip: '192.168.254.254', adjusted: true };
			};

			const rescueInfoText = E('span', { id: 'ark-rescue-ip-text' }, []);
			const updateRescuePreview = function() {
				const proto = apIpStaticRadio.checked ? 'static' : 'dhcp';
				const ipVal = apIpStaticRadio.checked ? String(staticIpInput.value || '').trim() : '';
				const gwVal = apIpStaticRadio.checked ? String(staticGwInput.value || '').trim() : '';
				const res = computeSafeRescueIp(proto, ipVal, gwVal);
				rescueInfoText.textContent = res.adjusted
					? _t('Para evitar colisão de IP com a rede do Mestre, o IP de Resgate será ajustado automaticamente para %s no switch. Se desconectar do mestre e plugar o PC direto nele com IP manual nessa faixa, sempre conseguirá abrir este painel!').replace('%s', res.ip)
					: _t('Mesmo operando na rede do Mestre, o ARK Router manterá o IP de Resgate fixo (%s) ativo no switch. Se você desconectar do mestre e plugar o PC direto nele com IP manual, sempre conseguirá abrir este painel!').replace('%s', res.ip);
			};

			apIpDhcpRadio.addEventListener('change', function() { staticFieldsBox.style.display = 'none'; updateRescuePreview(); });
			apIpStaticRadio.addEventListener('change', function() { staticFieldsBox.style.display = 'grid'; updateRescuePreview(); });
			staticIpInput.addEventListener('input', updateRescuePreview);
			staticGwInput.addEventListener('input', updateRescuePreview);
			updateRescuePreview();

			const hubWifiBox = E('div', {
				id: 'ark-hub-wifi-box',
				style: 'display:' + (isCurrentlyHub ? 'block' : 'none') + '; margin-bottom: 14px; padding-bottom: 12px; border-bottom: 1px solid rgba(255,255,255,0.08);'
			}, [
				E('strong', { style: 'display:block; font-size:13px; margin-bottom:8px; color:#34d399;' }, [_t('📶 Comportamento do Wi-Fi no Modo HUB')]),
				E('div', { style: 'display:flex; flex-direction:column; gap:8px;' }, [
					E('label', { style: 'display:flex; align-items:flex-start; gap:8px; cursor:pointer;' }, [
						hubWifiKeepRadio,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px;' }, [_t('Manter Wi-Fi como está (Controle livre nas Configurações de Wi-Fi)')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Preserva o estado atual das suas redes Wi-Fi. Você pode ligar, desligar ou trocar senha quando quiser direto na aba Wi-Fi, sem precisar clonar o Mestre.')])
						])
					]),
					E('label', { style: 'display:flex; align-items:flex-start; gap:8px; cursor:pointer;' }, [
						hubWifiOffRadio,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px; color:#38bdf8;' }, [_t('Desligar rádios Wi-Fi agora (Modo Switch Cabeado Puro / Frio)')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Desativa a transmissão sem fio para zero consumo de RF e menor aquecimento. Se precisar de Wi-Fi no futuro, basta ligar o interruptor na aba Wi-Fi.')])
						])
					]),
					E('label', { style: 'display:flex; align-items:flex-start; gap:8px; cursor:pointer;' }, [
						hubWifiOnRadio,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px; color:#10b981;' }, [_t('Ativar rádios Wi-Fi agora (HUB Gigabit + Ponto Wi-Fi Independente)')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Garante que os rádios Wi-Fi estejam ligados em ponte transparente com todas as portas Ethernet.')])
						])
					])
				])
			]);

			const optionsBoxTitle = E('strong', {
				id: 'ark-bridge-options-title',
				style: 'display:block; font-size:13px; margin-bottom:8px; color:#60a5fa;'
			}, [isCurrentlyHub ? _t('⚙️ Configuração de IP no Modo HUB / Switch') : _t('⚙️ Configuração de IP no Modo Ponto de Acesso')]);

			const apOptionsBox = E('div', {
				id: 'ark-ap-options-box',
				style: 'display:' + (isBridgeMode ? 'block' : 'none') + '; margin-top: 14px; padding: 14px; background: rgba(0,0,0,0.25); border-radius: 8px; border: 1px solid rgba(255,255,255,0.08);'
			}, [
				hubWifiBox,
				optionsBoxTitle,
				E('div', { style: 'display:flex; flex-direction:column; gap:8px;' }, [
					E('label', { style: 'display:flex; align-items:center; gap:8px; cursor:pointer;' }, [
						apIpDhcpRadio,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px;' }, [_t('Automático via DHCP (Recomendado)')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Recebe IP, Gateway e DNS do roteador principal como um cliente. O IP de Resgate permanece sempre ativo.')])
						])
					]),
					E('label', { style: 'display:flex; align-items:center; gap:8px; cursor:pointer;' }, [
						apIpStaticRadio,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px;' }, [_t('IP Fixo / Estático')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('Você define manualmente o IP deste aparelho, gateway do mestre e DNS.')])
						])
					])
				]),
				staticFieldsBox,
				E('div', { class: 'alert-message info', style: 'margin-top: 12px; margin-bottom: 0; font-size: 12px; line-height: 1.5;' }, [
					E('div', {}, [
						E('strong', { style: 'display:block; margin-bottom:4px;' }, [_t('🛡️ Salvaguarda Anti-Lockout (IP de Resgate Permanente):')]),
						rescueInfoText
					])
				])
			]);

			const cardRouter = E('label', {
				id: 'ark-card-mode-router',
				class: 'ex-opmode-card',
				style: 'display:flex; gap:12px; align-items:flex-start; padding:14px; background:' + (currentMode === 'router' ? 'rgba(56, 189, 248, 0.08)' : 'rgba(255,255,255,0.03)') + '; border:1px solid ' + (currentMode === 'router' ? 'rgba(56, 189, 248, 0.45)' : 'rgba(255,255,255,0.1)') + '; border-radius:8px; cursor:pointer;'
			}, [
				modeRouterRadio,
				E('div', { style: 'flex:1;' }, [
					E('div', { style: 'display:flex; justify-content:space-between; align-items:center;' }, [
						E('strong', { style: 'font-size:14px;' }, [_t('🌐 Modo Roteador Principal (Gateway)')]),
						(currentMode === 'router' ? E('span', { class: 'ex-pill online', style: 'font-size:11px;' }, [_t('ATIVO')]) : '')
					]),
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px; line-height:1.4;' }, [
						_t('O ARK Router atua como o mestre da rede conectado direto ao modem ou fibra. Gerencia distribuição de IPs (DHCP), firewall, NAT, Wi-Fi, SQM CAKE e Multi-WAN.')
					])
				])
			]);

			const cardAp = E('label', {
				id: 'ark-card-mode-ap',
				class: 'ex-opmode-card',
				style: 'display:flex; gap:12px; align-items:flex-start; padding:14px; background:' + (currentMode === 'ap' ? 'rgba(56, 189, 248, 0.08)' : 'rgba(255,255,255,0.03)') + '; border:1px solid ' + (currentMode === 'ap' ? 'rgba(56, 189, 248, 0.45)' : 'rgba(255,255,255,0.1)') + '; border-radius:8px; cursor:pointer;'
			}, [
				modeApRadio,
				E('div', { style: 'flex:1;' }, [
					E('div', { style: 'display:flex; justify-content:space-between; align-items:center;' }, [
						E('strong', { style: 'font-size:14px; color:' + (currentMode === 'ap' ? '#38bdf8' : '#fff') + ';' }, [_t('📡 Roteador Secundário / Ponto Adicional (Extensor de Wi-Fi)')]),
						(currentMode === 'ap' ? E('span', { class: 'ex-pill online', style: 'font-size:11px;' }, [_t('ATIVO')]) : '')
					]),
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px; line-height:1.4;' }, [
						_t('Ideal para expandir a rede do Roteador Principal via cabo ou sem fio. Desativa o servidor DHCP, firewall e NAT deste aparelho, transformando todas as portas e o Wi-Fi em uma extensão transparente da sua rede.')
					]),
					currentMode === 'ap' ? E('div', {
						style: 'margin-top: 10px; padding: 8px 12px; background: rgba(0,0,0,0.3); border-radius: 6px; border: 1px solid rgba(56, 189, 248, 0.25); font-size: 11.5px; display: grid; gap: 4px;'
					}, [
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('Tipo de Conexão:') + ' ']),
							E('strong', { style: 'color: #38bdf8;' }, [diag.backhaul === 'air' ? _t('📶 Sem Fio (Enlace Mesh 802.11s)') : _t('🔌 Cabo de Rede (Ethernet Gigabit)')]),
							diag.mesh_id ? E('span', { class: 'ex-muted', style: 'margin-left: 6px;' }, ['(Mesh ID: ' + diag.mesh_id + ')']) : ''
						]),
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('IP deste Aparelho:') + ' ']),
							E('code', { style: 'color: #f8fafc; font-weight: 700;' }, [diag.current_ip || diag.lan_ip || '192.168.73.2']),
							E('span', { class: 'ex-muted', style: 'margin-left: 10px;' }, [_t('Roteador Mestre:') + ' ']),
							E('code', { style: 'color: #38bdf8;' }, [diag.gateway || diag.current_gw || '192.168.73.1'])
						]),
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('Estado DHCP:') + ' ']),
							E('span', { style: 'color: #22c55e; font-weight: 600;' }, [_t('Desativado (Sem NAT Duplo / Modo Bridge)')])
						])
					]) : '',
					E('div', { style: 'margin-top: 10px;' }, [
						E('button', {
							class: 'btn cbi-button cbi-button-action',
							style: 'font-size: 12px; padding: 4px 12px; font-weight: 700; background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important;',
							click: L.bind(function(ev) {
								ev.preventDefault();
								ev.stopPropagation();
								ui.hideModal();
								this.showSatelliteWizardModal();
							}, this)
						}, [_t('🪄 Assistente de Roteador Secundário…')])
					])
				])
			]);

			const cardHub = E('label', {
				id: 'ark-card-mode-hub',
				class: 'ex-opmode-card',
				style: 'display:flex; gap:12px; align-items:flex-start; padding:14px; background:' + (currentMode === 'hub' ? 'rgba(16, 185, 129, 0.09)' : 'rgba(255,255,255,0.03)') + '; border:1px solid ' + (currentMode === 'hub' ? 'rgba(16, 185, 129, 0.5)' : 'rgba(255,255,255,0.1)') + '; border-radius:8px; cursor:pointer;'
			}, [
				modeHubRadio,
				E('div', { style: 'flex:1;' }, [
					E('div', { style: 'display:flex; justify-content:space-between; align-items:center;' }, [
						E('strong', { style: 'font-size:14px; color:' + (currentMode === 'hub' ? '#34d399' : '#fff') + ';' }, [_t('🔀 Modo HUB (Switch Gigabit L2 & Wi-Fi Sob Demanda)')]),
						(currentMode === 'hub' ? E('span', { class: 'ex-pill online', style: 'font-size:11px;' }, [_t('ATIVO')]) : '')
					]),
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px; line-height:1.4;' }, [
						_t('Otimiza o aparelho para atuar como um HUB / Switch Gigabit puro de ultra-baixa latência (IGMP Snooping, Zero L3 Overhead, todas as portas unidas sem NAT/DHCP). Diferente do Extensor, você decide livremente se deixa o Wi-Fi desligado ou ativo pelas Configurações de Wi-Fi.')
					]),
					currentMode === 'hub' ? E('div', {
						style: 'margin-top: 10px; padding: 8px 12px; background: rgba(0,0,0,0.3); border-radius: 6px; border: 1px solid rgba(16, 185, 129, 0.3); font-size: 11.5px; display: grid; gap: 4px;'
					}, [
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('Arquitetura Ativa:') + ' ']),
							E('strong', { style: 'color: #34d399;' }, [_t('🔀 Switch Gigabit L2 Puro (IGMP Snooping + Zero L3 Filter)')])
						]),
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('IP deste Aparelho:') + ' ']),
							E('code', { style: 'color: #f8fafc; font-weight: 700;' }, [diag.current_ip || diag.lan_ip || '192.168.73.2']),
							E('span', { class: 'ex-muted', style: 'margin-left: 10px;' }, [_t('Roteador Mestre:') + ' ']),
							E('code', { style: 'color: #34d399;' }, [diag.gateway || diag.current_gw || '192.168.73.1'])
						]),
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('Rádios Wi-Fi:') + ' ']),
							E('span', { style: 'color: ' + (diag.wifi_enabled !== false ? '#38bdf8' : '#94a3b8') + '; font-weight: 600;' }, [
								diag.wifi_enabled !== false ? _t('📶 Ativos (Controlados livremente na aba Wi-Fi)') : _t('🔇 Desligados (Operando 100% via Cabo Ethernet)')
							])
						]),
						E('div', {}, [
							E('span', { class: 'ex-muted' }, [_t('Estado DHCP / NAT:') + ' ']),
							E('span', { style: 'color: #22c55e; font-weight: 600;' }, [_t('Desativado (Comutação Direta L2)')])
						])
					]) : ''
				])
			]);

			const syncModeCards = function() {
				const sel = modeHubRadio.checked ? 'hub' : (modeApRadio.checked ? 'ap' : 'router');
				apOptionsBox.style.display = (sel === 'ap' || sel === 'hub') ? 'block' : 'none';
				hubWifiBox.style.display = (sel === 'hub') ? 'block' : 'none';
				optionsBoxTitle.textContent = (sel === 'hub')
					? _t('⚙️ Configuração de IP no Modo HUB / Switch')
					: _t('⚙️ Configuração de IP no Modo Ponto de Acesso');

				cardRouter.style.background = (sel === 'router') ? 'rgba(56, 189, 248, 0.08)' : 'rgba(255,255,255,0.03)';
				cardRouter.style.borderColor = (sel === 'router') ? 'rgba(56, 189, 248, 0.45)' : 'rgba(255,255,255,0.1)';

				cardAp.style.background = (sel === 'ap') ? 'rgba(56, 189, 248, 0.08)' : 'rgba(255,255,255,0.03)';
				cardAp.style.borderColor = (sel === 'ap') ? 'rgba(56, 189, 248, 0.45)' : 'rgba(255,255,255,0.1)';

				cardHub.style.background = (sel === 'hub') ? 'rgba(16, 185, 129, 0.09)' : 'rgba(255,255,255,0.03)';
				cardHub.style.borderColor = (sel === 'hub') ? 'rgba(16, 185, 129, 0.5)' : 'rgba(255,255,255,0.1)';
			};

			modeRouterRadio.addEventListener('change', syncModeCards);
			modeApRadio.addEventListener('change', syncModeCards);
			modeHubRadio.addEventListener('change', syncModeCards);

			const modalBody = [
				E('p', { class: 'ex-muted', style: 'margin-top:0; font-size:13px;' }, [
					_t('Alterne como este ARK Router atua na topologia da sua rede residencial ou corporativa.')
				]),
				E('div', { style: 'display:flex; flex-direction:column; gap:12px; margin: 16px 0;' }, [
					cardRouter,
					cardAp,
					cardHub
				]),
				apOptionsBox,
				E('div', { style: 'display:flex; justify-content:flex-end; gap:10px; margin-top:18px;' }, [
					E('button', {
						class: 'btn cbi-button cbi-button-neutral',
						'click': function() { ui.hideModal(); }
					}, [_t('Cancelar')]),
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						style: 'font-weight:bold;',
						'click': L.bind(function(ev) {
							const selectedMode = modeHubRadio.checked ? 'hub' : (modeApRadio.checked ? 'ap' : 'router');
							const wifiPolicy = hubWifiOffRadio.checked ? 'off' : (hubWifiOnRadio.checked ? 'on' : 'keep');
							if (selectedMode === 'router' && currentMode === 'router') {
								ui.hideModal();
								return;
							}

							const cmdArgs = ['system-network-mode-set', selectedMode];
							let effRescueIp = diag.rescue_ip || diag.lan_ip || '192.168.12.1';
							if (selectedMode === 'ap' || selectedMode === 'hub') {
								if (apIpStaticRadio.checked) {
									const ip = String(staticIpInput.value || '').trim();
									const mask = String(staticMaskInput.value || '').trim() || '255.255.255.0';
									const gw = String(staticGwInput.value || '').trim();
									const dns = String(staticDnsInput.value || '').trim();
									if (!ip) {
										ui.addNotification(null, E('p', {}, [_t('Informe um endereço IP válido para o modo estático.')]), 'danger');
										return;
									}
									if (gw && ip === gw) {
										ui.addNotification(null, E('p', {}, [_t('O IP deste aparelho não pode ser igual ao Gateway do Roteador Mestre (%s).').replace('%s', gw)]), 'danger');
										return;
									}
									effRescueIp = computeSafeRescueIp('static', ip, gw).ip;
									cmdArgs.push('static', ip, mask, gw, dns);
								} else {
									effRescueIp = computeSafeRescueIp('dhcp', '', '').ip;
									cmdArgs.push('dhcp');
								}
								if (selectedMode === 'hub') {
									cmdArgs.push(wifiPolicy);
								}
							}

							const loadingMsg = selectedMode === 'hub'
								? _t('Ativando Modo HUB (Switch Gigabit L2 Otimizado). IP de resgate: %s').replace('%s', effRescueIp)
								: (selectedMode === 'ap'
									? _t('Convertendo para Ponto de Acesso e Switch. O roteador reiniciará a rede. IP de resgate: %s').replace('%s', effRescueIp)
									: _t('Restaurando Modo Roteador Principal. O servidor DHCP e a porta WAN padrão foram reativados…'));

							this.showNetworkModeConfirmation(selectedMode, cmdArgs, Object.assign({}, diag, { rescue_ip: effRescueIp }), loadingMsg);
						}, this)
					}, [_t('Continuar para Confirmação')])
				])
			];

			ui.showModal(_t('Modo de Operação de Rede'), modalBody);
		}, this)).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t('Falha ao carregar modos de rede: %s').replace('%s', _t(e.message))]), 'danger');
		});
	},
	showNetworkModeConfirmation: function(selectedMode, cmdArgs, diag, loadingMsg) {
		const isHub = (selectedMode === 'hub');
		const isAp = (selectedMode === 'ap');
		const isBridge = isAp || isHub;
		const rescueIp = diag.rescue_ip || diag.lan_ip || '192.168.12.1';

		const warningItems = isHub ? [
			E('li', { style: 'color: #34d399; font-weight: bold;' }, [_t('OTIMIZAÇÃO DE SWITCH L2 PURO: Todas as portas Ethernet (inclusive a WAN física) serão unidas com IGMP Snooping ativo, STP Zero-Delay e sem filtragem L3/NAT.')]),
			E('li', { style: 'color: #f59e0b; font-weight: bold;' }, [_t('O servidor DHCP local e serviços L3 (Multi-WAN, SQM, UPnP) serão DESATIVADOS para liberar 100% de CPU e RAM.')]),
			E('li', {}, [_t('WI-FI LIVRE SOB SEU CONTROLE: Você pode manter o Wi-Fi desligado ou ligá-lo/desligá-lo a qualquer momento diretamente nas Configurações de Wi-Fi da tela principal.')]),
			E('li', { style: 'color: #3b82f6; font-weight: bold;' }, [_t('SALVAGUARDA ANTI-LOCKOUT: O IP de Resgate (%s) permanecerá sempre ativo no switch.').replace('%s', rescueIp)])
		] : (isAp ? [
			E('li', { style: 'color: #f59e0b; font-weight: bold;' }, [_t('O servidor DHCP deste roteador será DESLIGADO. Os aparelhos passarão a receber IP diretamente do roteador mestre.')]),
			E('li', {}, [_t('Todas as portas Ethernet (inclusive a porta WAN) e o Wi-Fi se tornarão um único switch local transparente.')]),
			E('li', {}, [_t('Você deve conectar um cabo de rede vindo do roteador principal em qualquer porta deste roteador para distribuir internet.')]),
			E('li', { style: 'color: #3b82f6; font-weight: bold;' }, [_t('SALVAGUARDA ANTI-LOCKOUT: O IP de Resgate (%s) permanecerá sempre ativo no switch. Se você desconectar do mestre ou não souber o IP recebido, coloque IP manual no computador e abra http://%s!').replace('%s', rescueIp).replace('%s', rescueIp)])
		] : [
			E('li', { style: 'color: #10b981; font-weight: bold;' }, [_t('O servidor DHCP local deste roteador será REATIVADO na rede local.')]),
			E('li', {}, [_t('A porta WAN física voltará a operar como entrada de internet dedicada e o firewall com NAT será restabelecido.')]),
			E('li', {}, [_t('O endereço IP do roteador será restaurado para o padrão (%s).').replace('%s', rescueIp)])
		]);

		const finalButton = E('button', {
			class: 'btn cbi-button ' + (isBridge ? 'cbi-button-negative' : 'cbi-button-positive'),
			style: 'font-weight: bold;',
			disabled: true
		}, [_t('Aguarde %s s').replace('%s', 3)]);

		let timer = null;
		const started = Date.now();
		timer = window.setInterval(function() {
			const left = Math.ceil((3000 - (Date.now() - started)) / 1000);
			if (left > 0) {
				finalButton.textContent = _t('Aguarde %s s').replace('%s', left);
				return;
			}
			window.clearInterval(timer);
			finalButton.removeAttribute('disabled');
			finalButton.disabled = false;
			finalButton.textContent = isHub
				? _t('🔀 Confirmar e Ativar Modo HUB')
				: (isAp ? _t('⚠️ Confirmar e Ativar Modo Ponto de Acesso') : _t('Confirmar e Restaurar Modo Roteador'));
		}, 100);

		let dhcpRestoreChoice = '1';
		let dhcpChoiceBox = null;

		if (!isBridge) {
			const radioDhcpOn = E('input', { type: 'radio', name: 'ark_restore_dhcp', value: '1', checked: true });
			const radioDhcpOff = E('input', { type: 'radio', name: 'ark_restore_dhcp', value: '0' });
			radioDhcpOn.addEventListener('change', function() { if (radioDhcpOn.checked) dhcpRestoreChoice = '1'; });
			radioDhcpOff.addEventListener('change', function() { if (radioDhcpOff.checked) dhcpRestoreChoice = '0'; });

			dhcpChoiceBox = E('div', {
				style: 'margin-top: 14px; padding: 12px 14px; background: rgba(0,0,0,0.25); border-radius: 8px; border: 1px solid rgba(255,255,255,0.08);'
			}, [
				E('strong', { style: 'display:block; font-size:13px; margin-bottom:8px; color:#38bdf8;' }, [_t('Configuração do Servidor DHCP ao Restaurar:')]),
				E('div', { style: 'display:flex; flex-direction:column; gap:8px;' }, [
					E('label', { style: 'display:flex; align-items:flex-start; gap:8px; cursor:pointer;' }, [
						radioDhcpOn,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px; color:#10b981;' }, [_t('Reativar Servidor DHCP local (Recomendado)')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('O roteador volta a distribuir endereços IP automaticamente para os seus aparelhos conectados via cabo ou Wi-Fi.')])
						])
					]),
					E('label', { style: 'display:flex; align-items:flex-start; gap:8px; cursor:pointer;' }, [
						radioDhcpOff,
						E('div', {}, [
							E('span', { style: 'font-weight:600; font-size:13px; color:#f59e0b;' }, [_t('Manter Servidor DHCP desativado')]),
							E('small', { class: 'ex-muted', style: 'display:block;' }, [_t('A porta WAN e o NAT voltam a operar como Gateway, mas nenhum IP será distribuído localmente. Ideal se você possui outro servidor DHCP na rede ou usa IPs estáticos.')])
						])
					])
				])
			]);
		}

		const cancelModal = function() {
			if (timer) window.clearInterval(timer);
			ui.hideModal();
		};

		finalButton.addEventListener('click', L.bind(function() {
			if (timer) window.clearInterval(timer);
			finalButton.disabled = true;
			finalButton.textContent = _t('Aplicando alteração de modo…');

			ui.hideModal();
			const finalCmdArgs = isBridge ? cmdArgs : ['system-network-mode-set', 'router', dhcpRestoreChoice];
			fs.exec('/usr/sbin/equipe-dashboard-control', finalCmdArgs)
			.then(function(r) {
				if (r && r.code !== 0) {
					throw new Error((r.stderr && r.stderr.trim()) || (r.stdout && r.stdout.trim()) ? _t((r.stderr && r.stderr.trim()) || (r.stdout && r.stdout.trim())) : _t('Falha ao alterar o modo de operação de rede.'));
				}
				reloadSoon(loadingMsg, 1500, false, true);
			}).catch(function(e) {
				if (reloadAfterExpectedDisconnect(e, loadingMsg, 4500)) return;
				ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
			});
		}, this), true);

		const modalContent = [
			E('div', { class: 'alert-message ' + (isBridge ? 'warning' : 'info'), style: 'margin-bottom: 14px; font-size: 13px; line-height: 1.55;' }, [
				E('strong', { style: 'display:block; margin-bottom:8px; font-size:14px;' }, [
					isHub
						? _t('Confirme os efeitos da ativação do Modo HUB (Switch Gigabit L2):')
						: (isAp ? _t('Atenção aos efeitos da conversão em Ponto de Acesso (Dumb AP):') : _t('Restaurar modo padrão de roteador mestre:'))
				]),
				E('ul', { style: 'margin: 0; padding-left: 18px;' }, warningItems)
			])
		];
		if (dhcpChoiceBox) modalContent.push(dhcpChoiceBox);
		modalContent.push(E('div', { style: 'display:flex; justify-content:flex-end; gap:10px; margin-top:16px;' }, [
			E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': cancelModal }, [_t('Cancelar')]),
			finalButton
		]));

		ui.showModal(isHub ? _t('🔀 Confirmação Final: Modo HUB & Switch Gigabit') : (isAp ? _t('⚠️ Confirmação Final: Modo Ponto de Acesso & Switch') : _t('Confirmação Final: Restaurar Modo Roteador Principal')), modalContent);
	},
	showHardwareModal: function() {
		const self = this;
		const hwInfo = (this.currentData && this.currentData.hardwareInfo) || {};
		const cpu = hwInfo.cpu || {};
		const mem = hwInfo.memory || {};
		const st = hwInfo.storage || {};
		const wf = hwInfo.wifi || {};
		const ports = hwInfo.ports || {};
		const sensors = hwInfo.thermal_sensors || [];

		const sectionBlock = function(title, icon, rows) {
			return E('div', {
				class: 'ex-card',
				style: 'margin-bottom:14px;padding:14px 16px;background:rgba(255,255,255,0.025);border:1px solid rgba(255,255,255,0.08);border-radius:10px;'
			}, [
				E('div', { style: 'display:flex;align-items:center;gap:8px;margin-bottom:12px;' }, [
					E('span', { style: 'font-size:1.2rem;' }, [icon]),
					E('strong', { style: 'font-size:0.95rem;color:#fff;' }, [title])
				]),
				E('div', { style: 'display:grid;grid-template-columns:repeat(auto-fit, minmax(200px, 1fr));gap:10px;' }, rows)
			]);
		};

		const infoItem = function(label, value, badge, badgeTone, wide) {
			const bStyle = badgeTone === 'green' ? 'background:rgba(16,185,129,0.20);color:#34d399;' : (badgeTone === 'amber' ? 'background:rgba(245,158,11,0.20);color:#fbbf24;' : 'background:rgba(59,130,246,0.18);color:#60a5fa;');
			return E('div', { style: 'background:rgba(127,127,127,0.06);padding:8px 12px;border-radius:6px;min-width:0;' + (wide ? 'grid-column:1/-1;' : '') }, [
				E('span', { class: 'ex-label', style: 'display:block;margin-bottom:2px;' }, [label]),
				E('div', { style: 'display:flex;align-items:center;flex-wrap:wrap;gap:6px;' }, [
					E('strong', { style: 'font-size:0.95rem;color:#fff;word-break:break-word;' }, [value || '—']),
					badge ? E('span', { style: 'font-size:0.68rem;padding:2px 6px;border-radius:4px;font-weight:700;' + bStyle }, [badge]) : ''
				])
			]);
		};

		const profileName = (this.capabilities.actual_profile || this.capabilities.profile || 'full').toUpperCase();
		const fwEngine = (hwInfo.firewall && hwInfo.firewall.engine) || 'fw4';
		const fwDesc = (hwInfo.firewall && hwInfo.firewall.desc) ? _t(hwInfo.firewall.desc) : (fwEngine === 'fw4' ? _t('Moderno (nftables puro)') : _t('Legado (iptables)'));
		const akInfo = hwInfo.ark_kernel || {}, isAkCustom = !!akInfo.custom, isAkPaused = isAkCustom && String(akInfo.accel || '') === 'off';
		const akFeatureList = [
			akInfo.cake_mq_safe ? 'cake_mq (701-03)' : '', akInfo.sfo_post_ifb ? _t('SFO pós-IFB') : '', akInfo.direct_xmit ? 'IFB Direct-Xmit' : '',
			akInfo.dsa_gro ? 'DSA GRO' : '', akInfo.pppoe_rcu ? 'PPPoE RCU' : '', akInfo.btf ? 'BTF/eBPF' : '', akInfo.mtk_wan_tx_mq ? ((Number(akInfo.mtk_wan_tx_queues) > 0 ? (akInfo.mtk_wan_tx_queues + '× ') : '') + 'WAN TX MQ') : ''
		].filter(Boolean);
		const sysRows = [
			infoItem(_t('Modelo do Equipamento'), hwInfo.model || this.board.model || 'ARK Router'),
			infoItem(_t('Perfil ARK Router'), profileName === 'AP' ? _t('Modo Ponto de Acesso (AP)') : (profileName === 'FULL' ? _t('FULL (Alto Desempenho)') : _t('LITE (Compacto)')), _t('ATIVO')),
			infoItem(_t('Motor de Firewall'), fwDesc, fwEngine.toUpperCase()),
			infoItem(_t('Placa / Target'), (hwInfo.board || this.board.board_name || '') + ' (' + (hwInfo.target || '') + ')'),
			infoItem(_t('Sistema Operacional'), hwInfo.release || 'OpenWrt'),
			infoItem(_t('Versão do Kernel'), hwInfo.kernel || this.board.kernel || 'Linux', isAkCustom ? (isAkPaused ? _t('STOCK A/B') : 'ARK KERNEL') : null, isAkCustom ? (isAkPaused ? 'amber' : 'green') : null)
		];
		if (isAkCustom) sysRows.push(infoItem(_t('Acelerações do Kernel ARK'), isAkPaused ? _t('Pausadas (Modo Compatibilidade Stock A/B)') : (akFeatureList.length ? akFeatureList.join(' • ') : _t('Kernel customizado ARK ativo')), isAkPaused ? _t('PAUSADO') : _t('ATIVO'), isAkPaused ? 'amber' : 'green', true));

		const perCoreArr = Array.isArray(cpu.per_core) ? cpu.per_core : [];
		const cpuRows = [
			infoItem(_t('Processador'), cpu.model || 'ARM Cortex / MIPS'),
			infoItem(_t('Frequência de Clock'), cpu.freq_str ? _t(cpu.freq_str) : _t('Padrão'), (cpu.freq_mhz > 0 && cpu.freq_str !== (cpu.freq_mhz + ' MHz') ? (cpu.freq_mhz + ' MHz') : null)),
			infoItem(_t('Núcleos Físicos'), (Number(cpu.cores) === 1 ? _t('%s Núcleo') : _t('%s Núcleos')).replace('%s', cpu.cores || 1)),
			infoItem(_t('Arquitetura'), cpu.arch_desc ? _t(cpu.arch_desc) : (cpu.arch || '64-bit')),
			infoItem(_t('Uso Instantâneo'), (cpu.usage_pct != null ? cpu.usage_pct : 0) + '%'),
			infoItem(_t('Carga Média (Load)'), (this.currentData && this.currentData.system && this.currentData.system.load && this.currentData.system.load.length >= 3) ? ((this.currentData.system.load[0]/65535).toFixed(2) + ' • ' + (this.currentData.system.load[1]/65535).toFixed(2) + ' • ' + (this.currentData.system.load[2]/65535).toFixed(2)) : '—')
		];
		if (perCoreArr.length > 1) cpuRows.push(infoItem(_t('Uso por Núcleo'), perCoreArr.map(function(v, idx) { return 'CPU' + idx + ': ' + (Number(v) || 0) + '%'; }).join(' • '), null, null, true));

		const memRows = [
			infoItem(_t('RAM Total'), (mem.total_mb || 0) + ' MB (' + formatBytes((mem.total_kb || 0) * 1024) + ')'),
			infoItem(_t('RAM Disponível'), (mem.avail_mb || 0) + ' MB (' + formatBytes((mem.avail_kb || 0) * 1024) + ')'),
			infoItem(_t('RAM Livre'), formatBytes((mem.free_kb || 0) * 1024)),
			infoItem(_t('Cache & Buffers'), formatBytes(((mem.cached_kb || 0) + (mem.buffers_kb || 0)) * 1024))
		];

		const stRows = [
			infoItem(_t('Mídia da Flash'), st.flash_type ? _t(st.flash_type) : _t('Flash Interna')),
			infoItem(_t('Espaço Flash Overlay (Livre)'), _t('%s MB livres de %s MB').replace('%s', st.overlay_avail_mb || 0).replace('%s', Math.round((st.overlay_total_kb || 0)/1024))),
			infoItem(_t('Memória Volátil (/tmp RAM)'), _t('%s MB livres de %s MB').replace('%s', st.tmp_avail_mb || 0).replace('%s', Math.round((st.tmp_total_kb || 0)/1024)))
		];

		const thermalRows = sensors.length ? sensors.map(function(s) {
			const temp = s.temp_c || 0;
			const warn = Number(s.warn_c) || 75;
			const crit = Number(s.crit_c) || 90;
			const badge = temp >= crit ? _t('CRÍTICO') : (temp >= warn ? _t('ELEVADO') : _t('NORMAL'));
			return infoItem(_t(s.name), temp + ' °C', badge);
		}) : [ infoItem(_t('Sensores Térmicos'), _t('Nenhum sensor físico integrado neste modelo')) ];

		const portNames = Object.keys(ports);
		const portRows = portNames.length ? portNames.map(function(p) {
			const info = ports[p];
			const isUp = !!info.carrier;
			const speedText = isUp ? ((info.speed ? info.speed + ' Mbps' : _t('Conectada')) + (info.duplex ? (' ' + info.duplex) : '')) : _t('Sem cabo conectado');
			return infoItem(p.toUpperCase(), speedText, _t('Suporta %s').replace('%s', info.max_speed || '1G'));
		}) : [ infoItem(_t('Portas de Rede'), _t('Detectadas automaticamente pela bridge LAN')) ];

		const wifiStandards = [];
		if (wf.wifi_be) wifiStandards.push('Wi-Fi 7 (be)');
		if (wf.wifi_ax) wifiStandards.push('Wi-Fi 6/6E (ax)');
		if (wf.wifi_ac) wifiStandards.push('Wi-Fi 5 (ac)');
		if (wf.wifi_n) wifiStandards.push('Wi-Fi 4 (n)');
		if (!wifiStandards.length) wifiStandards.push(_t('Wi-Fi Padrão'));

		let maxWidthStr = '80 MHz (VHT80)';
		if (wf.wifi_320 || wf.wifi_be || (wf.wifi_6g && wf.wifi_ax)) maxWidthStr = '320 MHz (EHT320 / Wi-Fi 7)';
		else if (wf.wifi_160) maxWidthStr = _t('160 MHz (Ultra Rápido)');

		let bandsStr = '2.4 GHz + 5.0 GHz (Dual-Band)';
		if (wf.wifi_6g) bandsStr = '2.4 GHz + 5 GHz + 6 GHz (Tri-Band)';

		const wifiRows = [
			infoItem(_t('Padrões Suportados'), wifiStandards.join(' • ')),
			infoItem(_t('Largura Máxima do Canal'), maxWidthStr),
			infoItem(_t('Bandas Simultâneas'), bandsStr)
		];

		const silicon = hwInfo.silicon || {};
		const wedDesc = silicon.wed_capable
			? _t('Suportado (DMA Direto Wi-Fi/Ethernet)')
			: (silicon.class === 'qualcomm_ipq'
				? _t('Integrado nativo (Qualcomm PPE / SFE Flow)')
				: (silicon.class === 'x86_pc'
					? _t('Não aplicável (SMP Multicore x86_64)')
					: (silicon.class === 'mips_legacy'
						? _t('Não aplicável (MIPS Fastpath Software)')
						: _t('Padrão mac80211'))));
		const wedBadge = silicon.wed_capable
			? 'WED'
			: (silicon.class === 'qualcomm_ipq' ? 'PPE' : null);
		const off = hwInfo.offload || {}, fwD = Object.values((typeof values === 'function' ? values(this.currentData && this.currentData.firewallConfig) : {}) || {}).find(function(s) { return s && s['.type'] === 'defaults'; }) || {};
		const swOn = String(fwD.flow_offloading || '') === '1', hwOn = swOn && String(fwD.flow_offloading_hw || '') === '1', ppeOn = !!(off.ppe_bound_flows > 0 || (off.ppe_present && hwOn) || (hwOn && silicon.hw_offload_capable));
		const sfoPostOn = !!(off.sfo_post_ifb_active || off.ark_hybrid_ft_active), bridgerOn = !!(typeof isSatelliteOrAp === 'function' && isSatelliteOrAp(this.currentData) && (off.bridger_active || ((this.feature && this.feature('bridger')) || {}).active));
		const offVal = ppeOn ? _t('PPE Hardware Ativo') : (sfoPostOn ? _t('ARK SFO pós-IFB (ark_hybrid_ft)') : (bridgerOn ? _t('Bridger L2 Ativo (Modo AP)') : (swOn ? _t('Flowtable Software Ativo') : (silicon.hw_offload_capable ? _t('Suportada (PPE em espera)') : (silicon.class === 'x86_pc' ? _t('Processamento Multicore Nativo') : _t('Não aplicável (Software Flowtable)'))))));
		const offBadge = ppeOn ? _t('PPE ATIVO') : (sfoPostOn ? _t('SFO PÓS-IFB') : (bridgerOn ? 'BRIDGER L2' : (swOn ? 'FLOWTABLE' : (silicon.hw_offload_capable ? _t('STANDBY') : null))));
		const siliconRows = [
			infoItem(_t('Família de Silício'), silicon.name ? _t(silicon.name) : _t('Arquitetura Universal'), _t('DETECTADO')),
			infoItem(_t('Aceleração em Silício (PPE)'), offVal, offBadge, (ppeOn || sfoPostOn || bridgerOn || swOn) ? 'green' : (silicon.hw_offload_capable ? 'amber' : null)),
			infoItem(_t('Despacho Wi-Fi Direto (WED)'), wedDesc, wedBadge),
			infoItem(_t('Faixa de Memória (Tier)'), silicon.ram_tier_desc ? _t(silicon.ram_tier_desc) : _t('Padrão'), (silicon.ram_tier || 'standard').toUpperCase()),
			infoItem(_t('Perfil de Ajuste Recomendado'), silicon.tuning_profile ? _t(silicon.tuning_profile) : _t('Universal Multicore'))
		];

		const autoTuneModalBtn = E('button', {
			class: 'btn cbi-button cbi-button-action',
			style: 'display:inline-flex;align-items:center;gap:6px;font-weight:750;',
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('Otimizando hardware…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-auto-tune']).then(function(r) {
					let res = {};
					try { res = JSON.parse(r.stdout || '{}'); } catch(e){}
					if (res.ok) {
						let svcsText = '';
						if (res.services_detected && res.services_detected.length > 0) {
							svcsText = ' • ' + _t('Serviços: %s').replace('%s', res.services_detected.join(', '));
						}
						ui.addNotification(null, E('p', {}, [
							_t('Hardware calibrado com sucesso! Perfil: %s').replace('%s', _t(res.tuning_profile || res.silicon_name || '')) +
							' • ' + _t(res.offload_reason || '') +
							' • ' + _t(res.irq_action || '') +
							svcsText
						]));
						ui.hideModal();
						self.triggerImmediateRefresh(_t('Hardware calibrado com sucesso!'), 'info', false);
					} else {
						throw new Error(r.stderr ? _t(r.stderr) : _t('Falha na calibração de hardware'));
					}
				}).catch(function(e) {
					ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
				}).finally(function() {
					btn.disabled = false;
					btn.textContent = _t('⚡ Otimizar Automaticamente por Hardware');
				});
			}
		}, [_t('⚡ Otimizar Automaticamente por Hardware')]);

		const topProcContainer = E('div', {
			style: 'display:grid;grid-template-columns:repeat(auto-fit, minmax(200px, 1fr));gap:10px;width:100%;'
		}, [
			E('small', { class: 'ex-muted' }, [_t('Carregando consumo real de processos…')])
		]);

		fs.exec('/usr/sbin/equipe-dashboard-control', ['system-processes-telemetry']).then(function(r) {
			if (!r || r.code !== 0 || !r.stdout) return;
			try {
				const d = JSON.parse(r.stdout);
				const top = d.top_rss || [];
				if (!top.length) {
					topProcContainer.replaceChildren(E('span', { class: 'ex-muted' }, [_t('Nenhum processo em execução registrado.')]));
					return;
				}
				topProcContainer.innerHTML = '';
				top.slice(0, 6).forEach(function(p) {
					const mb = (p.rss_kb / 1024).toFixed(1) + ' MB';
					const isGoOrHeavy = p.vsz_kb > 200000;
					const badge = isGoOrHeavy ? 'GO: ' + (p.vsz_kb / 1024).toFixed(0) + 'MB VSZ' : p.percent + '% RAM';
					topProcContainer.appendChild(infoItem(p.name + ' (PID ' + p.pid + ')', mb, badge));
				});
			} catch(e) {}
		});

		ui.showModal(_t('Especificações Técnicas do Hardware'), [
			E('p', { class: 'ex-muted' }, [_t('Diagnóstico abrangente e dinâmico dos componentes físicos, sensores térmicos e capacidades do seu roteador.')]),
			E('div', { style: 'max-height: 72vh; overflow-y: auto; padding-right: 4px;' }, [
				sectionBlock(_t('Identificação do Equipamento'), '💻', sysRows),
				sectionBlock(_t('Aceleração em Silício & Perfil de Ajuste'), '🚀', siliconRows),
				sectionBlock(_t('Processador e Desempenho'), '⚡', cpuRows),
				sectionBlock(_t('Sensores Térmicos ao Vivo'), '🌡️', thermalRows),
				sectionBlock(_t('Memória RAM'), '💾', memRows),
				sectionBlock(_t('Maiores Consumidores de RAM (Memória Real RSS)'), '⚡', [
					topProcContainer,
					E('div', { style: 'margin-top:8px;display:flex;flex-wrap:wrap;gap:8px;justify-content:flex-end;' }, [
						E('a', { class: 'ex-mini-button', href: (typeof L !== 'undefined' && L.url) ? L.url('admin/status/ark-telemetry') : '/cgi-bin/luci/admin/status/ark-telemetry', style: 'text-decoration:none;' }, [_t('Abrir Telemetria em Tempo Real ➔')]),
						E('a', { class: 'ex-mini-button', href: '/cgi-bin/luci/admin/status/processes', style: 'text-decoration:none;' }, [_t('Ver Tabela Completa de Processos ➔')])
					])
				]),
				sectionBlock(_t('Armazenamento Flash & RAM'), '💽', stRows),
				sectionBlock(_t('Portas Físicas Ethernet'), '🌐', portRows),
				sectionBlock(_t('Recursos de Rede Sem Fio (Wi-Fi)'), '📶', wifiRows)
			]),
			E('div', { style: 'display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:8px;margin-top:14px;' }, [
				E('div', { style: 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;' }, [
					autoTuneModalBtn,
					E('button', {
						type: 'button',
						class: 'btn cbi-button cbi-button-apply',
						style: 'display:inline-flex;align-items:center;gap:6px;font-weight:750;min-height:40px;',
						click: L.bind(function() { this.openKernelOtaModal(); }, this)
					}, [_t('Gerenciar / Atualizar Kernel')])
				]),
				E('button', { class: 'btn cbi-button cbi-button-neutral', style: 'min-height:40px;', 'click': ui.hideModal }, [_t('Fechar')])
			])
		]);
	},
	showFeatureCenter: function(){
		const language=E('select',{class:'cbi-input-select'},[E('option',{value:'pt-br'},['Português (Brasil)']),E('option',{value:'en'},[_t('Inglês')]),E('option',{value:'es'},['Español'])]);language.value=this.capabilities.language||'pt-br';
		const brandName=E('input',{class:'cbi-input-text',type:'text',maxlength:40,value:this.capabilities.title||'ARK Router','aria-label':_t('Nome do painel')});
		const appearance=this.capabilities.appearance||{mode:'auto',primary:'#3b82f6',secondary:'#8b5cf6'}, appearanceMode=E('select',{class:'cbi-input-select'},[E('option',{value:'auto'},[_t('Automático (seguir o tema)')]),E('option',{value:'equipe'},['ARK Router']),E('option',{value:'custom'},[_t('Personalizado')])]), primary=E('input',{type:'color',value:appearance.primary||'#3b82f6','aria-label':_t('Cor principal')}), secondary=E('input',{type:'color',value:appearance.secondary||'#8b5cf6','aria-label':_t('Cor secundária')}); appearanceMode.value=appearance.mode||'auto';
		const appearanceColors=E('div',{class:'ex-color-fields'},[E('label',{},[E('span',{},[_t('Cor principal')]),primary]),E('label',{},[E('span',{},[_t('Cor secundária')]),secondary])]);
		const isLegacy = !!(this.capabilities && this.capabilities.hardware && this.capabilities.hardware.is_legacy_owrt);
		const currentTheme = this.capabilities.current_theme || 'bootstrap';
		const rawAvailable = (this.capabilities.available_themes && this.capabilities.available_themes.length) ? this.capabilities.available_themes.slice() : ['ark', 'bootstrap'];
		if (rawAvailable.indexOf('ark') === -1) rawAvailable.unshift('ark');
		if (rawAvailable.indexOf('bootstrap') === -1) rawAvailable.push('bootstrap');

		const themeLabels = {
			ark: _t('⚡ Tema ARK (Nativo)'),
			bootstrap: _t('Tema Bootstrap (Padrão)'),
			material: _t('Tema Material'),
			openwrt: _t('Tema OpenWrt')
		};
		const themeOptions = rawAvailable.map(function(t) {
			const label = themeLabels[t] || _t('Tema %s').replace('%s', t.charAt(0).toUpperCase() + t.slice(1));
			return E('option', { value: t }, [label]);
		});
		const themeSelect = E('select', { class: 'cbi-input-select' }, themeOptions);
		themeSelect.value = currentTheme;

		const updateColorFields = function() {
			const isCustom = appearanceMode.value === 'custom';
			primary.disabled = !isCustom;
			secondary.disabled = !isCustom;
			if (appearanceColors) appearanceColors.classList.toggle('is-disabled', !isCustom);
		};
		appearanceMode.addEventListener('change', updateColorFields);
		updateColorFields();

		const themeRow = E('div', { class: 'ex-theme-row' }, [
			E('div', {}, [
				E('strong', {}, [_t('Tema da Interface (LuCI)')]),
				E('small', { class: 'ex-muted' }, [_t('Alterne entre o Tema ARK e o Tema Bootstrap padrão do sistema.')])
			]),
			E('div', { class: 'ex-theme-actions' }, [
				themeSelect,
				E('button', {
					class: 'ex-mini-button',
					'click': L.bind(function() {
						this.useTheme(themeSelect.value);
					}, this)
				}, [_t('Aplicar tema')])
			])
		]);

		const self = this;

		const buildFeatureRow = function(key) {
			const meta = FEATURE_META[key], f = self.feature(key) || {};
			if (!meta) return null;
			const isSat = isSatelliteOrAp(self.currentData || (self.capabilities && self.capabilities));
			const isShieldedOnSat = isSat && (key === 'sqm' || key === 'mwan3' || key === 'speedify' || key === 'upnp' || key === 'adblock' || key === 'nlbwmon');
			const reasonLow = String(f.reason || '').toLowerCase();
			const isNativeHw = key === 'irqbalance' && (
				!!f.native_hw ||
				f.reason_code === 'native_hw' ||
				(!f.installable && !!f.reason && (
					reasonLow.indexOf('nativamente') !== -1 ||
					reasonLow.indexOf('natively') !== -1 ||
					reasonLow.indexOf('desnecessário') !== -1 ||
					reasonLow.indexOf('unnecessary') !== -1 ||
					reasonLow.indexOf('innecesario') !== -1 ||
					reasonLow.indexOf('hardware/driver') !== -1
				))
			);
			let state = f.installed ? (f.temporary ? _t('Pronto na memória') : (f.active ? _t('Instalado e ativo') : (f.user_disabled ? _t('Desativado pelo usuário') : _t('Instalado (Em espera)')))) : (f.user_removed ? _t('Removido pelo usuário') : (f.installable ? _t('Não instalado') : _t('Não disponível')));
			let pillClass = f.installed ? (isShieldedOnSat ? 'standby' : (f.active ? 'online' : 'standby')) : (f.hidden ? 'standby' : 'offline');
			if (meta.nativeDaemon) {
				state = f.active ? _t('Serviço Nativo Ativo') : _t('Desativado (Persistido)');
				pillClass = f.active ? 'online' : 'standby';
			} else if (isNativeHw) {
				if (f.active) {
					state = _t('Nativo (IRQ Balance ativo)');
					pillClass = 'standby';
				} else {
					state = _t('Nativo por Hardware');
					pillClass = 'online';
				}
			} else if (isShieldedOnSat) {
				state = f.installed ? _t('Inativo (Modo AP)') : _t('Desativado em Modo AP');
				pillClass = 'standby';
			} else if (key === 'zram' && f.installed) {
				state = f.active ? (f.zram_size_mb ? _t('Ativo (%s MB)').replace('%s', f.zram_size_mb) : _t('Ativo')) : _t('Desativado');
				pillClass = f.active ? 'online' : 'standby';
			} else if (!f.installed && f.hidden && !f.user_removed) {
				state = _t('Sugestão oculta');
			}
			const actions = [];
			if (!isShieldedOnSat && !isNativeHw) {
				if (meta.nativeDaemon) {
					actions.push(E('button', {
						class: 'ex-mini-button ' + (f.active ? 'ex-btn-caution-disable' : 'ex-btn-caution-enable'),
						'click': L.bind(function() { self.toggleFeatureState(key, !f.active); }, self)
					}, [f.active ? _t('⏸️ Desativar') : _t('▶️ Ativar')]));
				} else if (!f.installed && (f.installable || f.user_removed)) {
					if (f.hidden && !f.user_removed) {
						actions.push(E('button', { class: 'ex-mini-button', 'click': L.bind(self.setFeatureHidden, self, key, false) }, [_t('Mostrar sugestão')]));
					} else {
						if (key !== 'speedtest') {
							actions.push(E('button', {
								class: 'ex-mini-button ex-btn-caution-enable',
								'click': L.bind(self.installFeature, self, key)
							}, [_t('📥 Instalar')]));
						}
						if (!f.user_removed) {
							actions.push(E('button', { class: 'ex-feature-link', 'click': L.bind(self.setFeatureHidden, self, key, true) }, [_t('Ocultar sugestão')]));
						}
					}
				} else if (f.installed) {
					if (key === 'ksmbd') actions.push(E('button', { class: 'ex-mini-button', 'click': L.bind(function() { closeModal(); self.openKsmbdModal(); }, self) }, [_t('⚙️ Painel KSMBD')]));
					if (key === 'wol') actions.push(E('button', { class: 'ex-mini-button', 'click': L.bind(function() { closeModal(); self.openWolModal(); }, self) }, [_t('⚡ Central WoL')]));
					if (meta.canToggle) {
						actions.push(E('button', {
							class: 'ex-mini-button ' + (f.active ? 'ex-btn-caution-disable' : 'ex-btn-caution-enable'),
							'click': L.bind(function() {
								if (key === 'zram' && !f.active) {
									if (f.is_high_ram) return self.showHighRamZramConfirmModal(f);
									if (f.is_low_end_mips) return self.showLowEndMipsZramConfirmModal(f);
								}
								self.toggleFeatureState(key, !f.active);
							}, self)
						}, [f.active ? _t('⏸️ Desativar') : _t('▶️ Ativar')]));
					}
					if (meta.canRemove) {
						actions.push(E('button', {
							class: 'ex-mini-button ex-btn-caution-remove',
							title: _t('Desativar com segurança, limpar configurações órfãs e desinstalar pacote'),
							'click': L.bind(function() { self.removeFeature(key); }, self)
						}, [_t('🗑️ Remover')]));
					}
				}
			} else if (isNativeHw && f.installed && f.active) {
				actions.push(E('button', {
					class: 'ex-mini-button',
					'click': L.bind(function() { self.toggleFeatureState('irqbalance', false); }, self)
				}, [_t('Desativar (Restaurar Nativo)')]));
			}

			let reasonEl = '';
			if (isNativeHw) {
				if (f.active) {
					reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#f59e0b;font-weight:600;display:block;margin-top:4px;' }, [_t('⚠️ Alerta: IRQ Balance em execução em hardware que já possui anéis de DMA no silício. Desative para evitar jitter.')]);
				} else {
					reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#10b981;font-weight:600;display:block;margin-top:4px;' }, ['✨ ' + (f.reason ? _t(f.reason) : _t('Processamento multicore já distribuído nativamente por hardware/driver.'))]);
				}
			} else if (isShieldedOnSat) {
				const satReason = f.reason ? _t(f.reason) : _t('Exclusivo do Roteador Mestre (Gateway principal).');
				const hasPrefix = satReason.startsWith('🛡️') || /^(Desnecessário|Unnecessary|Innecesario)/i.test(satReason);
				reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#3b82f6;font-weight:600;display:block;margin-top:4px;' }, [hasPrefix ? satReason : ('🛡️ ' + satReason)]);
			} else if (f.user_disabled || f.user_removed) {
				reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#38bdf8;font-weight:600;display:block;margin-top:4px;' }, [
					f.user_removed
						? _t('🔒 Escolha lembrada pelo ARK Router: este pacote foi removido e não será reinstalado nem exibido nos menus (exceto em Modo DEV).')
						: _t('🔒 Escolha lembrada pelo ARK Router: este recurso permanece desativado mesmo após atualizar o ARK Router.')
				]);
			} else if (key === 'upnp' && f.installed) {
				if (f.active) {
					reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#f59e0b;font-weight:600;display:block;margin-top:4px;' }, [_t('⚠️ Risco de Segurança: Ativo. Qualquer aplicativo na rede pode abrir portas na WAN sem senha. Desative se não usar jogos P2P.')]);
				} else {
					reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#10b981;font-weight:600;display:block;margin-top:4px;' }, [_t('🛡️ Modo Seguro: Desativado. Nenhuma porta é aberta automaticamente. Máxima proteção e economia de RAM.')]);
				}
			} else if (key === 'zram' && f.installed) {
				const memStr = (f.mem_total_mb || '512+') + ' MB';
				const sizeStr = (f.zram_size_mb || (f.is_low_end_mips ? '32' : '128')) + ' MB';
				if (f.active) {
					if (f.is_high_ram) {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#3b82f6;font-weight:600;display:block;margin-top:4px;' }, [_t('ℹ️ Desnecessário (RAM Abundante): Ativo manualmente. Este roteador possui %s de RAM física e dispensa compressão.').replace('%s', memStr)]);
					} else if (f.is_low_end_mips) {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#f59e0b;font-weight:600;display:block;margin-top:4px;' }, [_t('⚡ Modo Protegido (CPU Mononúcleo): Ativo com swappiness=15 e limite de %s para poupar a CPU.').replace('%s', sizeStr)]);
					} else {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#10b981;font-weight:600;display:block;margin-top:4px;' }, [_t('🛡️ Proteção Ativa: Memória comprimida em tempo real (%s ZRAM). Evita falhas por memória cheia (OOM).').replace('%s', sizeStr)]);
					}
				} else {
					if (f.is_high_ram) {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#3b82f6;font-weight:600;display:block;margin-top:4px;' }, [_t('✨ Recomendado Desativado: Memória abundante (%s). Manter desativado economiza 100% de CPU.').replace('%s', memStr)]);
					} else if (f.is_low_end_mips) {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#f59e0b;font-weight:600;display:block;margin-top:4px;' }, [_t('⚠️ Recomendado Desativado: Processador single-core MIPS. ZRAM pode causar lentidão se ativado sem extrema necessidade.')]);
					} else {
						reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#10b981;font-weight:600;display:block;margin-top:4px;' }, [_t('💡 Altamente Recomendado: Roteador com %s de RAM. Ative para evitar falhas por falta de memória.').replace('%s', memStr)]);
					}
				}
			} else if (!f.installed && f.reason) {
				reasonEl = E('small', { class: 'ex-feature-reason', style: 'color:#ef4444;font-weight:600;display:block;margin-top:4px;' }, ['⚠️ ' + _t(f.reason)]);
			}
			const cautionEl = meta.cautionNote ? E('small', { class: 'ex-feature-caution-note', style: 'display:block;margin-top:4px;font-size:11.5px;color:#94a3b8;line-height:1.4;' }, [_t('🛡️ Ajuste seguro: %s').replace('%s', _t(meta.cautionNote))]) : '';
			const row = E('div', { class: 'ex-feature-row', 'data-feature-key': key }, [
				E('div', { class: 'ex-feature-copy' }, [
					E('div', { class: 'ex-feature-name-row' }, [
						E('strong', {}, [_t(meta.name)]),
						meta.nativeDaemon ? E('span', { class: 'ex-recommended-badge', style: 'background:rgba(59,130,246,0.18);color:#60a5fa;border:1px solid rgba(59,130,246,0.35);' }, [_t('NATIVO ARK')]) : (meta.recommended ? E('span', { class: 'ex-recommended-badge' }, [_t('RECOMENDADO')]) : '')
					]),
					E('small', { class: 'ex-muted' }, [_t(meta.description)]),
					f.package ? E('code', {}, [f.package]) : '',
					cautionEl,
					reasonEl
				]),
				E('div', { class: 'ex-feature-state' }, [
					E('span', { class: 'ex-pill ' + pillClass }, [state]),
					E('div', { class: 'ex-feature-actions' }, actions)
				])
			]);
			row._arkFeatureSignature = JSON.stringify([f.installed, f.active, f.hidden, f.installable, f.temporary, f.user_disabled, f.user_removed, f.reason, f.native_hw, f.zram_size_mb, isSat]);
			return row;
		};

		const nativeKeys = Object.keys(FEATURE_META).filter(function(k) { return !!FEATURE_META[k].nativeDaemon; });
		const pluginKeys = Object.keys(FEATURE_META).filter(function(k) { return !FEATURE_META[k].nativeDaemon; });
		const nativeRows = nativeKeys.map(buildFeatureRow).filter(Boolean);
		const pluginRows = pluginKeys.map(buildFeatureRow).filter(Boolean);

		const devModeVal = this.isDevMode();
		const showUninstVal = this.isShowUninstalledMenus();
		const devModeInput = E('input', {
			id: 'ex-dev-mode-modal-input',
			type: 'checkbox',
			'aria-label': _t('Ativar Modo Desenvolvedor (DEV Mode)'),
			change: L.bind(function(ev) {
				this.toggleDevMode(ev.currentTarget);
			}, this)
		});
		devModeInput.checked = devModeVal;

		const showUninstInput = E('input', {
			id: 'ex-show-uninstalled-menus-input',
			type: 'checkbox',
			'aria-label': _t('Exibir recursos não instalados nos menus'),
			change: L.bind(function(ev) {
				this.toggleShowUninstalledMenus(ev.currentTarget);
			}, this)
		});
		showUninstInput.checked = showUninstVal;

		const devModePanel = E('section', {
			id: 'ex-dev-mode-modal-panel',
			class: 'ex-https-panel ex-dev-mode-panel' + (devModeVal ? ' is-enabled' : ''),
			style: 'margin-bottom: 12px; border: 1px solid ' + (devModeVal ? 'rgba(245,158,11,0.55)' : 'rgba(59,130,246,0.28)') + '; background: ' + (devModeVal ? 'rgba(245,158,11,0.09)' : 'rgba(15,23,42,0.65)') + ';'
		}, [
			E('div', { class: 'ex-https-toggle-row' }, [
				E('div', {}, [
					E('div', { style: 'display:flex;align-items:center;gap:8px;margin-bottom:3px;flex-wrap:wrap;' }, [
						E('strong', { style: 'font-size:14px;color:#f8fafc;' }, [_t('🛠️ Modo Desenvolvedor (DEV Mode — Menus Ocultos & Validação)')]),
						E('span', { class: 'ex-pill ' + (devModeVal ? 'online' : 'standby'), style: devModeVal ? 'background:rgba(245,158,11,0.2);color:#fbbf24;border-color:rgba(245,158,11,0.45);' : '' }, [devModeVal ? _t('DEV MODE ATIVO') : _t('MODO NORMAL')])
					]),
					E('small', { class: 'ex-muted', style: 'display:block;line-height:1.45;' }, [
						_t('Faz aparecer automaticamente todos os menus, cartões e seções de plugins não instalados ou ocultos para validação visual durante o desenvolvimento. Dentro de cada seção não instalada, exibe o botão direto para instalar o plugin.')
					])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					E('span', {
						id: 'ex-dev-mode-modal-state',
						class: 'ex-https-switch-state ' + (devModeVal ? 'online' : 'standby')
					}, [devModeVal ? _t('LIGADO') : _t('DESLIGADO')]),
					E('label', { class: 'ex-switch' }, [devModeInput, E('span', { class: 'ex-switch-slider' })])
				])
			]),
			E('div', { class: 'ex-https-toggle-row', style: 'margin-top:10px;padding-top:10px;border-top:1px solid rgba(255,255,255,0.08);' }, [
				E('div', {}, [
					E('strong', { style: 'display:block;margin-bottom:2px;font-size:13px;' }, [_t('📋 Exibir plugins não instalados nos menus (Modo Normal)')]),
					E('small', { class: 'ex-muted' }, [_t('Quando desligado (recomendado), plugins removidos ou não instalados ficam ocultos nos menus e painéis, mantendo a interface limpa.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					E('span', {
						id: 'ex-show-uninstalled-modal-state',
						class: 'ex-https-switch-state ' + (showUninstVal ? 'online' : 'standby')
					}, [showUninstVal ? _t('MOSTRAR') : _t('OCULTAR')]),
					E('label', { class: 'ex-switch' }, [showUninstInput, E('span', { class: 'ex-switch-slider' })])
				])
			])
		]);

		const isSat = isSatelliteOrAp(this.currentData || this.capabilities) || (typeof isHubMode === 'function' && isHubMode(this.currentData || this.capabilities));
		const bulkKeys=['sqm','mwan3','nlbwmon','upnp'].filter(L.bind(function(key){const f=this.feature(key)||{};return !f.installed&&f.installable&&!(isSat&&(key==='sqm'||key==='mwan3'||key==='speedify'||key==='upnp'||key==='adblock'||key==='nlbwmon'));},this));
		const bulkPanel=E('section',{class:'ex-cleanup-entry'},[E('div',{},[E('strong',{},[_t('Instalação rápida')]),E('small',{class:'ex-muted'},[bulkKeys.length?_t('Instala todos os recursos leves faltantes: %s').replace('%s', bulkKeys.map(function(k){return (FEATURE_META[k]&&_t(FEATURE_META[k].name))||k;}).join(', ')):_t('Todos os recursos leves compatíveis já estão instalados ou indisponíveis neste roteador.')])]),E('button',{class:'ex-mini-button','click':L.bind(this.installMissingFeatures,this,bulkKeys),disabled:!bulkKeys.length ? '' : null},[_t('Instalar tudo')])]);
		const ipv6Panel=E('section',{class:'ex-cleanup-entry'},[
			E('div',{},[
				E('strong',{},[_t('🌐 Central de Conectividade IPv6')]),
				E('small',{class:'ex-muted'},[_t('Modos de operação: Pilha Dupla Global, NPTv6 Inteligente (Multi-WAN), IPv6 Seletivo por MAC, IPv4 Apenas ou IPv6-Only.')])
			]),
			E('button',{class:'ex-mini-button btn-ipv6','click':L.bind(function(){
				closeModal();
				this.showIpv6Modal();
			},this)},[_t('Ajustes IPv6')])
		]);
		const ntpPanel=E('section',{class:'ex-cleanup-entry'},[
			E('div',{},[
				E('strong',{},[_t('⏰ Sincronização de Horário & NTP Inteligente')]),
				E('small',{class:'ex-muted'},[_t('Pool resiliente (NTP.br + Cloudflare + Google), Interceptação UDP 123 na LAN (1ms para IoT) e Fake RTC Preserver contra ano 1970.')])
			]),
			E('button',{class:'ex-mini-button',style:'background:rgba(16,185,129,0.15);color:#10b981;border:1px solid rgba(16,185,129,0.3);font-weight:700;','click':L.bind(function(){
				closeModal();
				this.showNtpModal();
			},this)},[_t('Ajustes NTP & Fuso')])
		]);
		const wanOptPanel=E('section',{class:'ex-cleanup-entry'},[
			E('div',{},[
				E('strong',{},[_t('⚡ Otimização de Conexão e Desempenho da Internet')]),
				E('small',{class:'ex-muted'},[_t('Calibração inteligente para Modem/DHCP, Fibra PPPoE, 4G/5G e Starlink. Aceleração Fastpath e proteção de memória RAM.')])
			]),
			E('button',{class:'ex-mini-button','click':L.bind(function(){
				closeModal();
				this.showWanOptimizationsModal();
			},this)},[_t('Otimizar internet')])
		]);
		const doctorPanel=E('section',{class:'ex-cleanup-entry'},[
			E('div',{},[
				E('strong',{},[_t('🩺 Diagnóstico do Sistema & Logs (Ark Doctor)')]),
				E('small',{class:'ex-muted'},[_t('Auditoria contínua de 25+ itens vitais do roteador, visualizador de logs (/var/log/ark-doctor.log) e ferramentas de autocura.')])
			]),
			E('div',{style:'display:flex;gap:8px;align-items:center;'},[
				E('button',{class:'ex-mini-button','click':L.bind(function(){
					closeModal();
					this.showDoctorModal('diagnosis');
				},this)},[_t('Diagnóstico')]),
				E('button',{class:'ex-mini-button',style:'background:rgba(59,130,246,0.15);color:#3b82f6;border:1px solid rgba(59,130,246,0.3);font-weight:700;','click':L.bind(function(){
					closeModal();
					this.showDoctorModal('log');
				},this)},[_t('📜 Ver Logs')])
			])
		]);
		this._featureCenterRowBuilder = buildFeatureRow;
		const starlinkAlwaysShowModalVal = !!(this.capabilities.features && (this.capabilities.features.starlink_always_show === 1 || this.capabilities.features.starlink_always_show === true || this.capabilities.features.starlink_always_show === '1')) || (localStorage.getItem('ark_starlink_always_show') === '1');
		const starlinkAlwaysShowModalInput = E('input', {
			id: 'ex-starlink-always-show-modal-input',
			type: 'checkbox',
			'aria-label': _t('Sempre exibir painel Starlink'),
			change: L.bind(function(ev) {
				this.toggleStarlinkAlwaysShow(ev.currentTarget);
			}, this)
		});
		starlinkAlwaysShowModalInput.checked = starlinkAlwaysShowModalVal;

		const starlinkModalPanel = E('section', {
			id: 'ex-starlink-always-show-modal-panel',
			class: 'ex-https-panel' + (starlinkAlwaysShowModalVal ? ' is-enabled' : ''),
			style: 'margin-bottom: 10px;'
		}, [
			E('div', { class: 'ex-https-toggle-row' }, [
				E('div', {}, [
					E('strong', { style: 'display: block; margin-bottom: 2px;' }, [_t('📡 Painel Starlink e Central de Telemetria')]),
					E('small', { class: 'ex-muted' }, [_t('Sempre exibir o painel Starlink no início, permitindo testar e configurar telemetria mesmo sem antena física detectada.')])
				]),
				E('div', { class: 'ex-https-switch-wrap' }, [
					E('span', {
						id: 'ex-starlink-always-show-modal-state',
						class: 'ex-https-switch-state ' + (starlinkAlwaysShowModalVal ? 'online' : 'standby')
					}, [starlinkAlwaysShowModalVal ? _t('LIGADO') : _t('DESLIGADO')]),
					E('label', { class: 'ex-switch' }, [starlinkAlwaysShowModalInput, E('span', { class: 'ex-switch-slider' })])
				])
			])
		]);

		ui.showModal(_t('RECURSOS E COMPATIBILIDADE'),[
			devModePanel,
			isSat ? '' : wanOptPanel,
			doctorPanel,
			E('div',{class:'ex-brand-row'},[E('label',{},[_t('Nome do painel')]),brandName,E('button',{class:'ex-mini-button','click':L.bind(function(){this.setDashboardTitle(brandName.value);},this)},[_t('Salvar nome')])]),
			E('div',{class:'ex-language-row'},[E('label',{},[_t('Idioma do painel')]),language,E('button',{class:'ex-mini-button','click':L.bind(function(){this.setDashboardLanguage(language.value);},this)},[_t('Salvar idioma')])]),
			this.selfUpdatePanel(),
			bulkPanel,
			isSat ? '' : ipv6Panel,
			ntpPanel,
			isSat ? '' : starlinkModalPanel,
			E('section', { class: 'ex-appearance-panel' }, [
				E('div', { class: 'ex-appearance-heading' }, [
					E('div', {}, [
						E('strong', {}, [_t('Aparência')]),
						E('small', { class: 'ex-muted' }, [_t('No modo automático, o painel acompanha as cores e o modo claro ou escuro do tema LuCI.')])
					]),
					appearanceMode
				]),
				E('div', { class: 'ex-appearance-colors-row' }, [
					appearanceColors,
					E('button', {
						class: 'ex-mini-button ex-save-appearance',
						'click': L.bind(function() {
							this.setAppearance(appearanceMode.value, primary.value, secondary.value);
						}, this)
					}, [_t('Salvar aparência')])
				]),
				E('div', { class: 'ex-appearance-divider' }),
				themeRow
			]),
			E('div', { class: 'ex-feature-group-head', style: 'margin:16px 0 8px;padding:8px 12px;border-radius:8px;background:rgba(59,130,246,0.1);border-left:4px solid #3b82f6;' }, [
				E('strong', { style: 'display:block;font-size:13.5px;color:#f8fafc;' }, [_t('⚙️ Serviços Nativos do ARK Router (Memória Persistente Pós-Atualização)')]),
				E('small', { class: 'ex-muted' }, [_t('Você pode desativar qualquer serviço nativo abaixo. O ARK Router reverte os ajustes automaticamente e lembra sua escolha quando atualizado.')])
			]),
			E('div', { class: 'ex-feature-list' }, nativeRows),
			E('div', { class: 'ex-feature-group-head', style: 'margin:18px 0 8px;padding:8px 12px;border-radius:8px;background:rgba(16,185,129,0.1);border-left:4px solid #10b981;' }, [
				E('strong', { style: 'display:block;font-size:13.5px;color:#f8fafc;' }, [_t('📦 Plugins, Módulos e Pacotes Opcionais (Ativar, Desativar ou Remover)')]),
				E('small', { class: 'ex-muted' }, [_t('Ao desativar ou remover um plugin, o ARK Router limpa filas, rotas e regras dependentes para que nada fique órfão ou quebrado.')])
			]),
			E('div', { class: 'ex-feature-list' }, pluginRows),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')])])
		]);
	},
	refreshFeatureCenterRows: function() {
		const wolPill = document.getElementById('ex-wol-pill');
		if (wolPill) {
			const wol = this.feature('wol');
			wolPill.className = 'ex-pill ' + (wol.installed && wol.active ? 'online' : 'standby');
			wolPill.textContent = wol.installed ? (wol.active ? _t('PRONTO (ETHERWAKE)') : _t('PAUSADO')) : _t('OPCIONAL');
		}
		const build = this._featureCenterRowBuilder;
		if (typeof build !== 'function') return;
		const rows = document.querySelectorAll('.ex-feature-list .ex-feature-row[data-feature-key]');
		rows.forEach(function(row) {
			const fresh = build(row.getAttribute('data-feature-key'));
			if (!fresh || fresh._arkFeatureSignature === row._arkFeatureSignature) return;
			const buttons = Array.prototype.slice.call(row.querySelectorAll('button'));
			const focusedButton = buttons.indexOf(document.activeElement);
			const list = row.closest('.ex-feature-list');
			const previousScroll = list ? list.scrollTop : 0;
			row.replaceWith(fresh);
			if (list) list.scrollTop = previousScroll;
			if (focusedButton >= 0) {
				const replacement = fresh.querySelectorAll('button')[focusedButton];
				if (replacement) replacement.focus({ preventScroll: true });
			}
		});
	},
	isDevMode: function() {
		if (this.capabilities && (this.capabilities.dev_mode === true || this.capabilities.dev_mode === 1 || this.capabilities.dev_mode === '1')) return true;
		try {
			return typeof localStorage !== 'undefined' && localStorage.getItem('ark_dev_mode') === '1';
		} catch (e) { return false; }
	},
	isShowUninstalledMenus: function() {
		if (this.capabilities && (this.capabilities.show_uninstalled_menus === true || this.capabilities.show_uninstalled_menus === 1 || this.capabilities.show_uninstalled_menus === '1')) return true;
		try {
			return typeof localStorage !== 'undefined' && localStorage.getItem('ark_show_uninstalled_menus') === '1';
		} catch (e) { return false; }
	},
	toggleDevMode: function(inputEl) {
		const desired = inputEl ? !!inputEl.checked : !this.isDevMode();
		if (inputEl) inputEl.disabled = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['feature-dev-mode', desired ? '1' : '0']).then(L.bind(function(r) {
			if (inputEl) inputEl.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alternar Modo DEV'));
			if (!this.capabilities) this.capabilities = {};
			this.capabilities.dev_mode = desired;
			try {
				if (typeof localStorage !== 'undefined') localStorage.setItem('ark_dev_mode', desired ? '1' : '0');
			} catch (e) {}
			const stateEl = document.getElementById('ex-dev-mode-modal-state');
			if (stateEl) {
				stateEl.textContent = desired ? _t('LIGADO') : _t('DESLIGADO');
				stateEl.className = 'ex-https-switch-state ' + (desired ? 'online' : 'standby');
			}
			const panelEl = document.getElementById('ex-dev-mode-modal-panel');
			if (panelEl) {
				panelEl.classList.toggle('is-enabled', desired);
			}
			if (typeof this.applyFeatureVisibilityAndLifecycle === 'function') {
				this.applyFeatureVisibilityAndLifecycle(this.dashboardRoot);
			}
			ui.addNotification(null, E('p', {}, [
				desired
					? _t('🛠️ Modo DEV ativado! Todos os menus ocultos e seções de plugins não instalados estão visíveis para validação.')
					: _t('Modo DEV desativado. Os menus de plugins não instalados voltaram a ficar ocultos.')
			]), 'info');
		}, this)).catch(function(e) {
			if (inputEl) {
				inputEl.disabled = false;
				inputEl.checked = !desired;
			}
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	toggleShowUninstalledMenus: function(inputEl) {
		const desired = inputEl ? !!inputEl.checked : !this.isShowUninstalledMenus();
		if (inputEl) inputEl.disabled = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['feature-menu-policy', desired ? '1' : '0']).then(L.bind(function(r) {
			if (inputEl) inputEl.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar política de menus'));
			if (!this.capabilities) this.capabilities = {};
			this.capabilities.show_uninstalled_menus = desired;
			try {
				if (typeof localStorage !== 'undefined') localStorage.setItem('ark_show_uninstalled_menus', desired ? '1' : '0');
			} catch (e) {}
			const stateEl = document.getElementById('ex-show-uninstalled-modal-state');
			if (stateEl) {
				stateEl.textContent = desired ? _t('MOSTRAR') : _t('OCULTAR');
				stateEl.className = 'ex-https-switch-state ' + (desired ? 'online' : 'standby');
			}
			if (typeof this.applyFeatureVisibilityAndLifecycle === 'function') {
				this.applyFeatureVisibilityAndLifecycle(this.dashboardRoot);
			}
			ui.addNotification(null, E('p', {}, [
				desired
					? _t('Política atualizada: recursos não instalados agora permanecem visíveis nos menus.')
					: _t('Política atualizada: recursos não instalados ficam ocultos nos menus (exceto quando o Modo DEV estiver ativo).')
			]), 'info');
		}, this)).catch(function(e) {
			if (inputEl) {
				inputEl.disabled = false;
				inputEl.checked = !desired;
			}
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
		});
	},
	confirmFeatureChange: function(key, expected, message, reopenCenter) {
		const self = this;
		const verify = function(attempt) {
			return self.triggerImmediateRefresh(null, 'info', false, true).then(function(synced) {
				const actual = self.feature(key);
				const confirmed = synced === true && Object.keys(expected).every(function(field) { return actual[field] === expected[field]; });
				if (confirmed) {
					self.refreshChangedFeatureCard(key);
					if (reopenCenter) {
						self.showFeatureCenter();
						window.setTimeout(function() {
							const row = document.querySelector('.ex-feature-row[data-feature-key="' + key + '"]');
							if (row) row.scrollIntoView({ block: 'center' });
						}, 60);
					}
					ui.addNotification(null, E('p', {}, [message]), 'info');
					return true;
				}
				if (attempt < 3) return new Promise(function(resolve) { window.setTimeout(resolve, 800); }).then(function() { return verify(attempt + 1); });
				ui.addNotification(null, E('p', {}, [_t('A alteração foi enviada, mas o estado de %s ainda não foi confirmado. Confira o recurso antes de repetir a ação.').replace('%s', key)]), 'warning');
				return false;
			});
		};
		return verify(1);
	},
	refreshChangedFeatureCard: function(key) {
		if (key !== 'adblock' && key !== 'speedify') return;
		const oldCard = document.getElementById(key === 'adblock' ? 'ex-adblock-section' : 'ex-speedify-section');
		if (!oldCard) return;
		const newCard = key === 'adblock' ? this.adblockCard() : this.speedifyCard(this.currentData);
		newCard.id = oldCard.id;
		newCard.setAttribute('data-ark-panels', oldCard.getAttribute('data-ark-panels') || key + ' all');
		newCard.setAttribute('data-ark-feature', key);
		if (oldCard.classList.contains('ark-v2-panel-hidden')) newCard.classList.add('ark-v2-panel-hidden');
		oldCard.replaceWith(newCard);
		if (oldCard.classList.contains('is-expanded') && newCard.classList.contains('is-collapsed')) {
			const expandButton = newCard.querySelector('.ex-accordion-toggle-btn');
			if (expandButton) expandButton.click();
		}
	},
	runFeatureMutation: function(key, args, expected, message, reopenCenter) {
		const pending = this._featureMutationPending || (this._featureMutationPending = {});
		if (pending[key]) return Promise.resolve(false);
		pending[key] = true;
		return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(L.bind(function(r) {
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar recurso'));
			if (reopenCenter) ui.hideModal();
			return this.confirmFeatureChange(key, expected, message, reopenCenter);
		}, this)).catch(function(e) {
			if (reloadAfterExpectedDisconnect(e, null, 3500)) return false;
			ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
			return false;
		}).then(function(result) {
			delete pending[key];
			return result;
		});
	},
	toggleFeatureState: function(key, desired) {
		if (key === 'sqm' && typeof this.setGamerSqmState === 'function') {
			return this.setGamerSqmState(!!desired);
		}
		const self = this;
		const meta = FEATURE_META[key] || { name: key };
		const featName = _t(meta.name);
		if (desired) {
			return this.runFeatureMutation(key, ['feature-toggle', key, '1'], { active: true, user_disabled: false }, _t('✅ %s ativado e sincronizado.').replace('%s', featName), false);
		}
		ui.showModal(_t('⏸️ Desativar %s com Segurança').replace('%s', featName), [
			E('p', {}, [_t('Deseja desativar %s?').replace('%s', featName)]),
			E('div', { class: 'alert-message warning', style: 'margin:10px 0;font-size:12.5px;line-height:1.5;' }, [
				E('strong', { style: 'display:block;margin-bottom:4px;' }, [_t('🛡️ Ajustes Cautelosos de Desativação Automática:')]),
				E('span', {}, [meta.cautionNote ? _t(meta.cautionNote) : _t('O serviço será encerrado de forma limpa sem deixar processos ou regras órfãs no sistema.')])
			]),
			E('div', { class: 'alert-message notice', style: 'margin:10px 0;font-size:12.5px;line-height:1.5;' }, [
				E('strong', { style: 'display:block;margin-bottom:4px;' }, [_t('💾 Memória Persistente Pós-Atualização:')]),
				E('span', {}, [_t('Sua escolha será gravada em /etc/config/equipe_dashboard. Quando o ARK Router for atualizado para novas versões, ele respeitará esta decisão e não reativará este recurso sozinho.')])
			]),
			E('div', { class: 'right', style: 'display:flex;justify-content:flex-end;gap:10px;margin-top:14px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
				E('button', {
					class: 'btn cbi-button cbi-button-negative',
					'click': function(ev) {
						const btn = ev && ev.currentTarget;
						if (btn) { btn.disabled = true; btn.textContent = _t('Desativando…'); }
						return self.runFeatureMutation(key, ['feature-toggle', key, '0'], { active: false, user_disabled: true }, _t('⏸️ %s desativado com segurança e preferência salva.').replace('%s', featName), true).then(function(confirmed) {
							if (!confirmed && btn && btn.isConnected) { btn.disabled = false; btn.textContent = _t('Confirmar Desativação Segura'); }
						});
					}
				}, [_t('Confirmar Desativação Segura')])
			])
		]);
	},
	removeFeature: function(key) {
		const self = this;
		const meta = FEATURE_META[key] || { name: key };
		const featName = _t(meta.name);
		const f = this.feature(key) || {};
		ui.showModal(_t('🗑️ Remover / Desinstalar %s').replace('%s', featName), [
			E('p', {}, [_t('Deseja desativar e remover completamente o pacote %s (%s)?').replace('%s', featName).replace('%s', f.package || key)]),
			E('div', { class: 'alert-message warning', style: 'margin:10px 0;font-size:12.5px;line-height:1.5;' }, [
				E('strong', { style: 'display:block;margin-bottom:4px;' }, [_t('🛡️ 1. Limpeza Cautelosa Antes da Remoção:')]),
				E('span', {}, [meta.cautionNote ? _t(meta.cautionNote) : _t('O serviço será parado e todas as regras dependentes serão revertidas antes de remover o pacote.')])
			]),
			E('div', { class: 'alert-message notice', style: 'margin:10px 0;font-size:12.5px;line-height:1.5;' }, [
				E('strong', { style: 'display:block;margin-bottom:4px;' }, [_t('💾 2. Menus Ocultos & Memória Pós-Atualização:')]),
				E('span', {}, [_t('O pacote será desinstalado para liberar espaço, seu menu ficará oculto no Modo Normal (podendo ser visualizado a qualquer momento ligando o 🛠️ Modo DEV em Recursos) e o ARK Router lembrará de não reinstalá-lo em atualizações futuras.')])
			]),
			E('div', { class: 'right', style: 'display:flex;justify-content:flex-end;gap:10px;margin-top:14px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
				E('button', {
					class: 'btn cbi-button cbi-button-negative',
					'click': function(ev) {
						const btn = ev && ev.currentTarget;
						if (btn) { btn.disabled = true; btn.textContent = _t('Removendo pacote…'); }
						return self.runFeatureMutation(key, ['feature-remove', key], { installed: false, active: false, user_removed: true }, _t('🗑️ %s removido com segurança e limpeza concluída.').replace('%s', featName), true).then(function(confirmed) {
							if (!confirmed && btn && btn.isConnected) { btn.disabled = false; btn.textContent = _t('Confirmar Remoção Completa'); }
						});
					}
				}, [_t('Confirmar Remoção Completa')])
			])
		]);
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
