// /src/modules/speedify.js - ARK Router LuCI View Module
const speedifyMethods = {
	prepareSpeedifyWans: function(){
		ui.showModal(_t('Preparar WANs para Speedify'),[
			E('p',{},[_t('Essa ação cria backup, ajusta métricas das WANs já configuradas (WAN1/WAN2/WAN3/WAN4) e garante que elas estejam na zona de firewall WAN. Interfaces WAN adicionais devem ser configuradas previamente no painel de rede.')]),
			E('p',{class:'ex-muted'},[_t('Métrica é prioridade de rota: número menor vence. WAN1 fica 10 e WAN2 fica 20, então a WAN1 continua preferida pelo OpenWrt enquanto a WAN2 fica pronta para failover/Speedify.')]),
			E('p',{class:'alert-message warning'},[_t('A rede pode pausar por alguns segundos. Isso não instala nem conecta o Speedify.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
				return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-prepare']).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao preparar WANs'));try{sessionStorage.removeItem('ark_caps');}catch(e){}ui.hideModal();reloadSoon(_t('WANs preparadas para Speedify. Recarregando…'),1800,false,true);}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
			},this)},[_t('Preparar WANs')])])
		]);
	},
	installSpeedifyMode: function(mode){
		const labels={internal:_t('Instalar internamente'),external:_t('Usar armazenamento externo'),ram:_t('Carregar na RAM')};
		const warnings={
			internal:_t('Instala o Speedify na overlay interna. Use apenas se houver espaço livre suficiente.'),
			external:_t('Reservado para extroot/USB. O ARK Router verifica o armazenamento externo antes de continuar.'),
			ram:_t('Modo experimental. Usa /tmp quando houver RAM suficiente e mantém configurações salvas internamente para recarregar depois.')
		};
		ui.showModal(labels[mode]||_t('Instalar Speedify'),[
			E('p',{},[warnings[mode]||'']),
			E('p',{class:'alert-message warning'},[_t('O Speedify exige licença Speedify Router. O modo interno usa o instalador oficial; externo/RAM dependem de armazenamento adequado.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
				return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-install-mode',mode]).then(L.bind(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar'));ui.hideModal();ui.addNotification(null,E('p',{},[_t('Processo Speedify iniciado.')]));this.pollFeatureInstall('speedify',0);},this)).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
			},this)},[_t('Confirmar')])])
		]);
	},
	saveSpeedifyConfig: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-save-config']).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar configurações'));ui.addNotification(null,E('p',{},[_t('Configurações Speedify salvas quando disponíveis.')]));}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
	},
	pairSpeedify: function(){
		ui.showModal(_t('Parear Speedify Router'),[
			E('p',{},[_t('Gerando código de ativação no roteador…')])
		]);
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-pairing']).then(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao gerar pareamento'));
			let data={}; try{ data=JSON.parse(r.stdout||'{}'); }catch(e){}
			const rawUrl=String(data.activationUrl||'').trim(), code=String(data.activationCode||'');
			const safeUrl=/^https:\/\/[^\s]+$/i.test(rawUrl)?rawUrl:'';
			ui.showModal(_t('Parear Speedify Router'),[
				E('p',{},[_t('Abra o link abaixo em qualquer navegador, faça login na sua conta Speedify e conclua a ativação. O token fica salvo localmente no roteador.')]),
				code?E('div',{class:'ex-row'},[E('span',{},[_t('Código')]),E('strong',{},[code])]):'',
				E('p',{},[safeUrl?E('a',{class:'ex-text-link',href:safeUrl,target:'_blank',rel:'noopener noreferrer'},[safeUrl]):E('span',{class:'ex-muted'},[_t('Link indisponível')])]),
				E('p',{class:'alert-message warning'},[_t('Não coloque senha aqui. O login acontece no portal da Speedify; o ARK Router só recebe o resultado do pareamento.')]),
				E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')]),safeUrl?' ':'',safeUrl?E('button',{class:'btn cbi-button cbi-button-positive','click':function(){window.open(safeUrl,'_blank','noopener,noreferrer');}},[_t('Abrir link')]):''])
			]);
		}).catch(function(e){ui.showModal(_t('Parear Speedify Router'),[E('p',{class:'alert-message warning'},[e.message]),E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')])])]);});
	},
	checkSpeedifyUser: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-user']).then(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao verificar login'));
			let data={}; try{ data=JSON.parse(r.stdout||'{}'); }catch(e){}
			ui.showModal(_t('Conta Speedify'),[
				E('div',{class:'ex-grid ex-grid-2 ex-qos-grid'},[
					E('div',{class:'ex-row'},[E('span',{},[_t('Login')]),E('strong',{},[data.logged_in?_t('Conectado'):_t('Não conectado')])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('Licença')]),E('strong',{},[data.licensed?_t('Liberada'):_t('Não confirmada')])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('Conta')]),E('strong',{},[data.email_masked||'—'])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('Plano')]),E('strong',{},[data.paymentType||'—'])])
				]),
				E('p',{class:'ex-muted'},[_t('Quando bytesAvailable aparece como -1 no Speedify, a licença está liberada para uso contínuo.')]),
				E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')])])
			]);
		}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[e.message]),'danger');});
	},
	toggleSpeedifyAutostart: function(input){
		const desired=input.checked?'1':'0';
		input.disabled=true;
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-autostart',desired]).then(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar auto recuperação'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			ui.addNotification(null,E('p',{},[desired==='1'?_t('Auto recuperação ativada. Se o BONDING REAL estiver ligado, ele voltará após o próximo reboot.'):_t('Auto recuperação desativada; o Speedify não iniciará no próximo reboot.')]));
			input.disabled=false;
		}).catch(function(e){
			input.checked=!input.checked;
			ui.addNotification(null,E('p',{},[e.message]),'danger');
		}).finally(function(){input.disabled=false;});
	},
	pollSpeedifyPower: function(input, attempt){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-power-status']).then(L.bind(function(r){
			let st={};
			try { st=JSON.parse((r&&r.stdout)||'{}'); } catch(e) {}
			const state=String(st.state||'');
			if(state==='connected'){
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				ui.addNotification(null,E('p',{},[_t('BONDING REAL conectado com sucesso. Recarregando painel…')]));
				window.setTimeout(function(){ window.location.reload(); }, 1200);
				return;
			}
			if(state==='awaiting_login'){
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				ui.addNotification(null,E('p',{},[st.message?_t(st.message):_t('Daemon Speedify iniciado, mas aguardando pareamento/login na conta Speedify.')]),'warning');
				window.setTimeout(function(){ window.location.reload(); }, 1500);
				return;
			}
			if(state==='error'){
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				if(input){ input.checked=false; input.disabled=false; }
				ui.addNotification(null,E('p',{},[st.message?_t(st.message):_t('Falha ao conectar o Speedify. WAN normal restaurada.')]),'danger');
				return;
			}
			if(attempt>=35){
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
				if(input){ input.disabled=false; }
				ui.addNotification(null,E('p',{},[_t('A ativação do Speedify ainda está em andamento. Atualize o painel em instantes para confirmar o estado.')]),'warning');
				return;
			}
			window.setTimeout(L.bind(this.pollSpeedifyPower,this,input,attempt+1),2000);
		},this)).catch(L.bind(function(e){
			if(attempt<35){
				window.setTimeout(L.bind(this.pollSpeedifyPower,this,input,attempt+1),2000);
				return;
			}
			if(input){ input.disabled=false; }
			ui.addNotification(null,E('p',{},[(e&&e.message)||_t('Não foi possível verificar o estado do Speedify.')]),'warning');
		},this));
	},
	toggleSpeedifyPower: function(input){
		if (isSatelliteOrAp(this.currentData)) {
			input.checked = false;
			input.disabled = true;
			ui.showModal(_t('Blindagem de Ponto de Acesso'), [
				E('div', { class: 'alert-message warning' }, [
					E('p', { style: 'margin-bottom: 8px; font-weight: 600;' }, [
						_t('🛡️ O serviço Speedify (Bonding de WANs) é exclusivo do Roteador Mestre.')
					]),
					E('p', {}, [
						_t('Pontos de Acesso (APs) operam como pontes transparentes na rede local. A agregação de links de internet (Speedify Bonding) deve rodar diretamente no roteador de borda principal (Gateway).')
					])
				]),
				E('div', { class: 'right', style: 'margin-top: 14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Entendido')])
				])
			]);
			return;
		}
		const desired=input.checked?'1':'0';
		const f=this.feature('speedify')||{}, storage=f.storage||{}, rec=storage.recommended||'none';
		if(desired==='1'&&!f.installed){
			input.checked=false;
			if(!f.supported){ui.addNotification(null,E('p',{},[_t('Este roteador não suporta Speedify. Requer aarch64 ou x86_64.')]),'danger');return;}
			if(!/^(internal|external|ram)$/.test(rec)){ui.addNotification(null,E('p',{},[_t('Sem espaço suficiente para instalar o BONDING REAL / Speedify agora.')]),'danger');return;}
			const label=rec==='internal'?_t('interno'):(rec==='external'?_t('externo'):_t('RAM experimental'));
			ui.showModal(_t('Instalar e ativar BONDING REAL'),[
				E('p',{},[_t('O Speedify ainda não está instalado. O ARK Router pode instalar no modo recomendado: %s.').replace('%s', label)]),
				E('p',{class:'alert-message warning'},[_t('Depois da instalação, ainda pode ser necessário parear/login na conta Speedify Router. Se já estiver pareado, o ARK Router tentará conectar automaticamente.')]),
				E('div',{class:'right'},[
					E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',
					E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
						input.disabled=true;
						return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-prepare']).then(L.bind(function(r){
							if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao preparar WANs'));
							return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-install-mode',rec]);
						},this)).then(L.bind(function(r){
							if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao iniciar instalação do Speedify'));
							ui.hideModal();
							ui.addNotification(null,E('p',{},[_t('Instalação do BONDING REAL iniciada. Ao terminar, o painel tentará atualizar o estado.')]));
							this.pollFeatureInstall('speedify',0);
						},this)).catch(function(e){
							input.disabled=false;
							ui.addNotification(null,E('p',{},[e.message]),'danger');
						});
					},this)},[_t('Instalar BONDING REAL')])
				])
			]);
			return;
		}
		input.disabled=true;
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-power',desired]).then(L.bind(function(r){
			if(r&&r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar Speedify'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			if(desired==='1'){
				ui.addNotification(null,E('p',{},[_t('Iniciando BONDING REAL em segundo plano… Aguardando confirmação do túnel.')]),'info');
				this.pollSpeedifyPower(input,0);
			} else {
				ui.addNotification(null,E('p',{},[_t('BONDING REAL desligado; rotas restauradas e daemon encerrado. Recarregando painel…')]));
				window.setTimeout(function(){
					window.location.reload();
				}, 1400);
			}
		},this)).catch(function(e){
			input.checked=!input.checked;
			ui.addNotification(null,E('p',{},[e.message]),'danger');
			input.disabled=false;
		});
	},
	speedifyCommand: function(action,label){
		ui.showModal('Speedify',[
			E('p',{},[label]),
			E('p',{class:'alert-message warning'},[_t('Essa ação chama o Speedify CLI local. É necessário que o Speedify esteja instalado e ativado/licenciado.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){
				return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify',action]).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha no Speedify'));try{sessionStorage.removeItem('ark_caps');}catch(e){}ui.hideModal();ui.addNotification(null,E('p',{},[_t('Comando enviado ao Speedify.')]));window.setTimeout(function(){window.location.reload();},1400);}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
			},this)},[_t('Executar')])])
		]);
	},
	toggleSpeedifyBypass: function(title,input,row){
		const desired=!!input.checked;input.disabled=true;
		if(row) row.classList.toggle('is-active', desired);
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-bypass-service',title,desired?'on':'off']).then(L.bind(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar o Bypass'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			return this.fetchCapabilities(true).then(L.bind(function(c){
				this.capabilities=c;
				const data=(c.features&&c.features.speedify_bypass)||{}, item=(data.services||[]).find(function(s){return String(s.title||'')===title;}), actual=item?!!item.enabled:desired;
				input.checked=actual;
				if(row) row.classList.toggle('is-active', actual);
				ui.addNotification(null,E('p',{},[actual?_t('%s: bypass ligado; tráfego sai diretamente por uma WAN.').replace('%s', title):_t('%s: bypass desligado; pode usar o túnel Speedify.').replace('%s', title)]));
			},this));
		},this)).catch(function(e){input.checked=!desired;if(row) row.classList.toggle('is-active', !desired);ui.addNotification(null,E('p',{},[e.message]),'danger');}).finally(function(){input.disabled=false;});
	},
	toggleSpeedifyBypassMaster: function(input){
		const desired=!!input.checked; input.disabled=true;
		const stateEl=document.getElementById('ex-speedify-bypass-state');
		if(stateEl){
			stateEl.textContent=desired?_t('BYPASS ATIVO'):_t('BYPASS DESLIGADO');
			stateEl.style.color=desired?'#f59e0b':'';
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-bypass-master',desired?'on':'off']).then(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar Bypass geral'));
			try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			ui.addNotification(null,E('p',{},[desired?_t('Bypass geral ligado.'):_t('Bypass geral desligado.')]));
		}).catch(function(e){
			input.checked=!desired;
			if(stateEl){
				stateEl.textContent=(!desired)?_t('BYPASS ATIVO'):_t('BYPASS DESLIGADO');
				stateEl.style.color=(!desired)?'#f59e0b':'';
			}
			ui.addNotification(null,E('p',{},[e.message]),'danger');
		}).finally(function(){input.disabled=false;});
	},
	saveSpeedifyAdapterPriority: function(id, value){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-adapter-priority',id,value]).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar prioridade'));try{sessionStorage.removeItem('ark_caps');}catch(e){}ui.addNotification(null,E('p',{},[_t('Prioridade de %s salva: %s').replace('%s', id).replace('%s', value)]));}).catch(function(e){ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
	},
	saveSpeedifyAdapterRate: function(id, down, up){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-adapter-rate',id,down||'unlimited',up||'unlimited']).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar limites'));try{sessionStorage.removeItem('ark_caps');}catch(e){}ui.addNotification(null,E('p',{},[_t('Limites de %s salvos.').replace('%s', id)]));}).catch(function(e){ui.addNotification(null,E('p',{},[_t(e.message)]),'danger');});
	},
	uninstallSpeedify: function(){
		var remaining = 5;
		var timer = null;
		var confirmBtn = E('button', {
			class: 'btn cbi-button cbi-button-negative',
			disabled: true,
			click: L.bind(function(){
				if(timer) clearInterval(timer);
				ui.showModal(_t('Desinstalando Speedify'), [
					E('p', {}, [_t('Removendo pacotes, arquivos e restaurando configurações de rede…')]),
					E('div', { class: 'spinning', style: 'margin: 16px auto; text-align: center;' }, [_t('Aguarde…')])
				]);
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['speedify-uninstall']).then(function(r){
					if(r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao desinstalar Speedify'));
					try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
					ui.addNotification(null, E('p', {}, [_t('Speedify desinstalado com sucesso. Memória e espaço em disco liberados. Recarregando painel…')]));
					window.setTimeout(function(){
						window.location.reload();
					}, 1600);
				}).catch(function(e){
					var msg = (e && e.message) ? e.message : String(e || '');
					try { sessionStorage.removeItem('ark_caps'); } catch(err) {}
					if (reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) {
						return;
					}
					ui.hideModal();
					ui.addNotification(null, E('p', {}, [msg]), 'danger');
				});
			}, this)
		}, [_t('Desinstalar agora (%ss)').replace('%s', 5)]);

		var cancelBtn = E('button', {
			class: 'btn cbi-button cbi-button-neutral',
			click: function(){
				if(timer) clearInterval(timer);
				ui.hideModal();
			}
		}, [_t('Cancelar')]);

		timer = window.setInterval(function(){
			if(!document.contains(confirmBtn)){
				clearInterval(timer);
				return;
			}
			remaining -= 1;
			if(remaining > 0){
				confirmBtn.textContent = _t('Desinstalar agora (%ss)').replace('%s', remaining);
			} else {
				clearInterval(timer);
				confirmBtn.disabled = false;
				confirmBtn.textContent = _t('Confirmar Desinstalação');
			}
		}, 1000);

		ui.showModal(_t('Desinstalar BONDING REAL (Speedify)'), [
			E('div', { class: 'alert-message danger', style: 'margin-bottom: 14px;' }, [
				E('strong', {}, [_t('⚠️ Atenção:')]),
				' ',
				_t('Esta ação removerá completamente o Speedify deste roteador.')
			]),
			E('p', {}, [
				_t('Serão removidos todos os binários, daemons em execução, configurações salvas e arquivos de login.'),
				' ',
				_t('As rotas de rede e o firewall voltarão 100% para o modo padrão (WAN/Multi-WAN nativo).')
			]),
			E('p', { class: 'ex-muted' }, [
				_t('Para evitar cliques acidentais, aguarde 5 segundos para liberar a confirmação.')
			]),
			E('div', { class: 'right', style: 'margin-top: 16px; display: flex; gap: 8px; justify-content: flex-end;' }, [
				cancelBtn,
				confirmBtn
			])
		]);
	},

	speedifyCard: function(data){
		const detectionData=data||this.currentData||{};
		const f=this.feature('speedify')||{}, installed=!!f.installed, supported=f.supported!==false, prepared=!!f.prepared, state=(f.state||'unavailable'), luci=!!f.luci, storage=f.storage||{}, rec=storage.recommended||'none', installedMode=String(f.install_mode||'');
		const arch = (this.capabilities.hardware && this.capabilities.hardware.cpu_arch) || '';
		const is64bit = arch === 'aarch64' || arch === 'x86_64';
		const memMb = (this.capabilities.hardware && this.capabilities.hardware.mem_total_mb) || 128;
		const isUnsupportedArch = !is64bit;
		const isTooLowRam = memMb < 160;

		const isWeakOrUnsupported = !installed && (isUnsupportedArch || isTooLowRam);
		if (isWeakOrUnsupported) {
			const reasonText = isUnsupportedArch
				? _t('O motor Speedify Router é um serviço 64-bit que exige processador ARM64 ou x86_64. Este roteador opera com arquitetura %s e não possui binários oficiais compilados pelo desenvolvedor.').replace('%s', arch || 'MIPS 32-bit')
				: _t('O motor Speedify exige no mínimo 160 MB de RAM para carregar em memória. Este roteador possui apenas %s MB de RAM.').replace('%s', memMb);

			return E('section', { class: 'ex-card ex-speedify-card is-unsupported' }, [
				E('div', { class: 'ex-card-title' }, [
					E('div', {}, [
						E('span', { class: 'ex-kicker' }, [_t('BONDING REAL (SPEEDIFY)')]),
						E('h3', {}, [_t('Hardware Incompatível')])
					]),
					E('div', { style: 'display:flex;align-items:center;gap:8px;' }, [
						E('span', { class: 'ex-pill offline' }, [_t('NÃO SUPORTADO')]),
						E('button', {
							class: 'ex-mini-button',
							style: 'padding:3px 8px;font-size:11px;',
							click: L.bind(function() { this.setFeatureHidden('speedify', true); }, this)
						}, [_t('Ocultar')])
					])
				]),
				E('div', { style: 'background:rgba(239,68,68,0.08);border:1px solid rgba(239,68,68,0.22);border-radius:14px;padding:14px 16px;margin-top:10px;' }, [
					E('p', { style: 'margin:0 0 6px;font-weight:700;color:#f87171;font-size:13px;' }, [
						_t('⚠️ Este roteador não atende aos requisitos mínimos para Bonding Real (Speedify).')
					]),
					E('p', { class: 'ex-muted', style: 'margin:0;font-size:12.5px;line-height:1.5;' }, [
						reasonText,
						E('br'),
						_t('A redundância e distribuição de tráfego neste hardware é gerenciada nativamente com altíssima eficiência pelo'),
						' ',
						E('strong', { style: 'color:#38bdf8;' }, [_t('Multi-WAN leve (mwan3)')]),
						' ',
						_t('(Failover automático e Balanceamento inteligente).')
					])
				])
			]);
		}
		const storageMode = installed
			? (/^(internal|external|ram)$/.test(installedMode) ? installedMode : 'internal')
			: rec;
		const accountLabel=f.account_logged_in?(f.account_licensed?_t('LOGADO / LICENCIADO'):_t('LOGADO')):_t('NÃO LOGADO');
		const accountClass=f.account_logged_in?'online':'standby';
		const selectedMode=f.bonding_mode||'speed';
		const bypassData=(this.capabilities.features&&this.capabilities.features.speedify_bypass)||{};
		const bypassServices=(bypassData.services||[]).filter(function(s){return s.enabled||/whatsapp|instagram|youtube|starlink|netflix|chatgpt/i.test(String(s.title||''));}).slice(0,24);
		const bypassMaster=E('input',{type:'checkbox','aria-label':_t('Ativar Bypass geral'),'change':L.bind(function(ev){this.toggleSpeedifyBypassMaster(ev.currentTarget);},this)});
		bypassMaster.checked=!!bypassData.domainWatchlistEnabled;
		const bypassRows=bypassServices.map(L.bind(function(s){
			const title=String(s.title||'');
			const input=E('input',{type:'checkbox','aria-label':_t('Bypass %s').replace('%s', title)});
			input.checked=!!s.enabled;
			const row = E('label',{class:'ex-speedify-bypass-row' + (s.enabled ? ' is-active' : '')},[
				E('span',{},[title]),
				input,
				E('span',{class:'ex-bypass-slider'})
			]);
			input.addEventListener('change',L.bind(function(){
				this.toggleSpeedifyBypass(title,input,row);
			},this));
			return row;
		},this));
		const isBypassActive=!!bypassData.domainWatchlistEnabled;
		const bypassStateEl=E('strong',{
			id:'ex-speedify-bypass-state',
			class:'ex-device-switch-state',
			style:isBypassActive?'color:#f59e0b;':''
		},[isBypassActive?_t('BYPASS ATIVO'):_t('BYPASS DESLIGADO')]);
		const bypassMasterControl=E('div',{class:'ex-device-switch-control'},[
			bypassStateEl,
			E('label',{class:'ex-switch',style:'flex:0 0 auto;'},[
				bypassMaster,
				E('span',{class:'ex-switch-slider'})
			])
		]);
		const bypassPanel=installed&&bypassServices.length?E('div',{class:'ex-speedify-bypass'},[
			E('div',{class:'ex-speedify-bypass-head'},[
				E('div',{class:'ex-speedify-bypass-title'},[
					E('strong',{},[_t('Bypass de Serviços (Streaming & Apps)')]),
					E('small',{class:'ex-muted'},[_t('Ligado = o tráfego do serviço sai diretamente por uma WAN física sem passar pelo túnel Speedify. Desligado = pode passar pelo túnel somado.')])
				]),
				bypassMasterControl
			]),
			E('div',{class:'ex-speedify-bypass-list'},bypassRows)
		]):'';
		const adapters=Array.isArray(f.adapters)?f.adapters:[];
		const speedifyAdvanced=installed?E('details',{class:'ex-speedify-advanced'},[
			E('summary',{},[_t('Configurações avançadas do Speedify')]),
			E('p',{class:'ex-muted'},[_t('Defina quais placas são Primárias/Secundárias e limites opcionais. Deixe ilimitado para não aplicar teto.')]),
			E('div',{class:'ex-speedify-adapter-list'},adapters.length?adapters.map(L.bind(function(a){
				const id=String(a.adapterID||a.name||''), rate=a.rateLimit||{};
				const priorityInput=E('select',{class:'cbi-input-select'},['automatic','always','secondary','backup','never'].map(function(p){return E('option',{value:p},[p]);}));
				priorityInput.value=a.priority||'automatic';
				const downInput=E('input',{class:'cbi-input-text',type:'text',value:String(rate.downloadBps||0)==='0'?'unlimited':String(rate.downloadBps),placeholder:_t('download Bps')});
				const upInput=E('input',{class:'cbi-input-text',type:'text',value:String(rate.uploadBps||0)==='0'?'unlimited':String(rate.uploadBps),placeholder:_t('upload Bps')});
				return E('section',{class:'ex-speedify-adapter'},[
					E('strong',{},[id+' • '+(a.description||a.name||'WAN')]),
					E('small',{class:'ex-muted'},[_t('Estado: %s • prioridade efetiva: %s').replace('%s', a.state||'—').replace('%s', a.workingPriority||'—')]),
					E('div',{class:'ex-speedify-adapter-grid'},[E('label',{},[_t('Prioridade'),priorityInput]),E('label',{},[_t('Download (Bps)'),downInput]),E('label',{},[_t('Upload (Bps)'),upInput])]),
					E('div',{class:'ex-speedify-adapter-actions'},[
						E('button',{class:'ex-mini-button','click':L.bind(function(){this.saveSpeedifyAdapterPriority(id,priorityInput.value);},this)},[_t('Salvar prioridade')]),
						E('button',{class:'ex-mini-button','click':L.bind(function(){this.saveSpeedifyAdapterRate(id,downInput.value,upInput.value);},this)},[_t('Salvar limites')])
					])
				]);
			},this)):E('span',{class:'ex-muted'},[_t('Nenhuma placa Speedify detectada.')]))
		]):'';
		const modeInfo=[
			{key:'speed',title:_t('Velocidade'),badge:_t('PADRÃO'),action:'mode-speed',text:_t('Foco em somar banda. Usa os links ao mesmo tempo para tentar aumentar download/upload total.'),best:_t('Melhor para arquivos grandes, fotos, vídeos, backup e WhatsApp com muita mídia.'),risk:_t('Se um link oscila muito, pode haver mais variação.')},
			{key:'streaming',title:_t('Streaming'),badge:_t('EVENTO'),action:'mode-streaming',text:_t('Foco em estabilidade em tempo real. Tenta manter chamadas, lives, vídeo, áudio e tráfego contínuo mais estáveis.'),best:_t('Melhor para live, reunião, transmissão, chamada de vídeo e áudio ao vivo.'),risk:_t('Mais equilibrado para evento, mas nem sempre entrega a maior velocidade bruta.')},
			{key:'redundant',title:_t('Redundante'),badge:_t('CRÍTICO'),action:'mode-redundant',text:_t('Foco em confiabilidade máxima. Envia dados duplicados por mais de um link.'),best:_t('Melhor quando não pode cair de jeito nenhum.'),risk:_t('Não soma velocidade; gasta mais dados e reduz eficiência.')}
		];
		const isRunning = !!f.runtime_running;
		const isConnected = state==='CONNECTED'||state==='CONNECTING';
		const isPowerOn = isConnected||String(f.desired_state||'')==='connected'||isRunning;
		const powerInput=E('input',{type:'checkbox','aria-label':_t('Ligar Speedify agora'),'change':L.bind(function(ev){this.toggleSpeedifyPower(ev.currentTarget);},this)});
		powerInput.checked=isPowerOn;
		if(!supported)powerInput.disabled=true;
		const autoInput=E('input',{type:'checkbox','aria-label':_t('Auto recuperar Speedify após reboot'),'change':L.bind(function(ev){this.toggleSpeedifyAutostart(ev.currentTarget);},this)});
		autoInput.checked=!!f.autostart;
		if(!supported)autoInput.disabled=true;
		const actions=[];
		const links=[E('a',{class:'ex-text-link',href:'https://support.speedify.com/article/918-openwrt',target:'_blank',rel:'noopener noreferrer'},[_t('Guia oficial →')])];
		if(luci)links.unshift(E('a',{class:'ex-text-link',href:L.url('admin/speedify')},[_t('Abrir painel oficial Speedify →')]));
		else if(installed)links.unshift(E('span',{class:'ex-muted'},[_t('Painel LuCI legado (luci-app-speedify) não instalado. O Speedify é gerenciado diretamente pelos controles nativos do ARK Router.')]));
		if(!supported){
			actions.push(E('span',{class:'ex-muted'},[_t('Arquitetura não suportada. Requer aarch64 ou x86_64.')]));
		} else {
			if(!installed){
				const modes=[];
				if(storage.internal_ok)modes.push(['internal',_t('Instalar interno'),_t('Instala pelo instalador oficial usando a memória interna/overlay.')]);
				if(storage.external_ok)modes.push(['external',_t('Usar externo'),_t('Usa armazenamento externo/extroot já preparado para evitar ocupar a flash interna.')]);
				if(storage.ram_ok)modes.push(['ram',_t('RAM experimental'),_t('Usa a memória temporária. Precisa recarregar após reiniciar e preserva apenas a configuração.')]);
				if(modes.length){
					actions.push(E('div',{class:'ex-speedify-mode-list'},modes.map(L.bind(function(m){
						return E('button',{class:'ex-mini-button ex-speedify-mode','click':L.bind(this.installSpeedifyMode,this,m[0]),'title':m[2]},[
							E('strong',{},[m[1]]),
							E('span',{},[m[2]])
						]);
					},this))));
				} else {
					actions.push(E('span',{class:'ex-muted'},[_t('Sem armazenamento suficiente para instalar o Speedify neste momento.')]));
				}
			}
			actions.push(E('button',{class:'ex-mini-button','click':L.bind(this.prepareSpeedifyWans,this)},[_t('Preparar WAN1/WAN2')]));
			if(installed){
				if(isRunning){
					actions.push(E('button',{class:'ex-mini-button','click':L.bind(this.pairSpeedify,this)},[_t('Parear / login')]));
					actions.push(E('button',{class:'ex-mini-button','click':L.bind(this.checkSpeedifyUser,this)},[_t('Verificar conta')]));
				}
				actions.push(E('button',{class:'ex-mini-button','click':L.bind(this.saveSpeedifyConfig,this)},[_t('Salvar config')]));
				if(isRunning){
					actions.push(E('button',{
						class:'ex-mini-button',
						style:'color:#f87171;border-color:rgba(248,113,113,0.3);',
						click:L.bind(function(){
							ui.showModal(_t('Encerrar Speedify'),[
								E('p',{},[_t('Deseja encerrar imediatamente o processo do Speedify e liberar a memória RAM alocada?')]),
								E('div',{class:'right'},[
									E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',
									E('button',{class:'btn cbi-button cbi-button-negative','click':L.bind(function(){
										ui.hideModal();
										return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-power','0']).then(L.bind(function(r){
											if(r&&r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao encerrar daemon do Speedify'));
											try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
											ui.addNotification(null,E('p',{},[_t('Processo do Speedify encerrado e memória liberada. Recarregando…')]));
											window.setTimeout(function(){ window.location.reload(); }, 1200);
										},this)).catch(function(e){
											ui.addNotification(null,E('p',{},[e.message]),'danger');
										});
									},this)},[_t('Encerrar processo')])
								])
							]);
						},this)
					},[_t('Encerrar daemon')]));
				}
				actions.push(E('button',{
					class:'ex-mini-button',
					style:'color:#ef4444;border-color:rgba(239,68,68,0.35);margin-left:auto;',
					click:L.bind(this.uninstallSpeedify,this)
				},[_t('🗑️ Desinstalar Speedify')]));
			}
		}
		const isSatNode = isSatelliteOrAp(data);
		if (isSatNode) {
			powerInput.disabled = true;
			autoInput.disabled = true;
		}
		const isSpeedifyActive = !isSatNode && !!(f.active || (installed && isRunning) || state === 'CONNECTED');
		const speedifyPill = E('span',{class:'ex-pill '+(isSatNode ? 'standby' : (installed?(f.active?'online':'standby'):'offline'))},[isSatNode ? _t('MESTRE GERENCIA') : (installed?(f.active?_t('ATIVO'):_t('INSTALADO')):(supported?_t('OPCIONAL'):_t('INDISPONÍVEL')))]);
		const speedifyTitleActions = E('div', { class: 'ex-card-title-actions' }, [
			speedifyPill
		]);
		const speedifyTitle = E('div',{class:'ex-card-title'},[
			E('div',{},[
				E('span',{class:'ex-kicker'},[_t('BONDING REAL')]),
				E('h3',{},['Speedify'])
			]),
			speedifyTitleActions
		]);
		const speedifyBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				isSatNode ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; font-size: 12px; line-height: 1.45;' }, [
					E('strong', { style: 'display: block; margin-bottom: 3px;' }, [_t('🛡️ Speedify Gerenciado no Mestre')]),
					_t('A agregação de links de internet (Speedify Bonding) atua nas portas WAN do Roteador Mestre (Gateway). Pontos de Acesso (APs) mantêm tráfego local transparente.')
				]) : '',
				E('p',{class:'ex-muted'},[_t('Opcional. Permite somar WAN1/WAN2 usando a licença Speedify Router. Sem ele, o ARK Router continua usando failover/balanceamento normal.')]),
				E('div',{class:'ex-grid ex-grid-3 ex-qos-grid'},[
					E('div',{class:'ex-row'},[E('span',{},[_t('Estado')]),E('strong',{},[state])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('Conta')]),E('strong',{},[E('span',{class:'ex-pill '+accountClass},[accountLabel]),f.account_email_masked?E('small',{class:'ex-muted ex-speedify-account-email'},[' '+f.account_email_masked]):''])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('WANs')]),E('strong',{},[prepared?_t('Preparadas'):_t('Não preparadas')])])
				]),
				E('div',{class:'ex-grid ex-grid-3 ex-qos-grid ex-speedify-live-grid'},[
					E('div',{class:'ex-row'},[E('span',{},[_t('Conexão')]),E('strong',{},[state==='CONNECTED'?_t('Conectado'):state])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('Modo ativo')]),E('strong',{},[speedifyModeLabel(f.runtime_mode||selectedMode)])]),
					E('div',{class:'ex-row'},[E('span',{},[_t('IP Speedify')]),E('strong',{},[f.tunnel_ip||'—'])])
				]),
				E('div',{class:'ex-speedify-autostart ex-speedify-power'},[
					E('div',{},[
						E('strong',{},[_t('BONDING REAL ativo agora')]),
						E('small',{class:'ex-muted'},[
							powerInput.checked
								? (state==='CONNECTED'
									? _t('Ligado. O tráfego sai pelo túnel Speedify.')
									: (isRunning
										? _t('Daemon em execução em segundo plano; tráfego em WAN normal até conectar.')
										: _t('Iniciando e validando o túnel em segundo plano; se falhar, o ARK restaura a WAN normal.')))
								: (installed
									? (isRunning
										? _t('Daemon ativo em segundo plano. Desligue para encerrar o processo e liberar a RAM.')
										: _t('Desligado. A internet usa WAN/Multi‑WAN normal e o processo está totalmente encerrado.'))
									: _t('Speedify ainda não instalado. Ao ligar, o ARK Router oferece instalar no modo recomendado.'))
						])
					]),
					E('div',{class:'ex-device-switch-control'},[
						E('strong',{class:'ex-device-switch-state'},[powerInput.checked?_t('LIGADO'):_t('DESLIGADO')]),
						E('label',{class:'ex-switch'},[powerInput,E('span',{class:'ex-switch-slider'})])
					])
				]),
				E('div',{class:'ex-speedify-autostart'},[
					E('div',{},[
						E('strong',{},[_t('Auto recuperar após reboot')]),
						E('small',{class:'ex-muted'},[
							f.autostart
								? _t('Ligado. No próximo boot o ARK Router tentará recarregar o Speedify no modo salvo.')
								: _t('Desligado. Após reboot, RAM precisa ser recarregada manualmente.')
						]),
						f.last_autostart?E('small',{class:'ex-muted'},[_t('Último boot: %s').replace('%s', f.last_autostart)]):''
					]),
					E('div',{class:'ex-device-switch-control'},[
						E('strong',{class:'ex-device-switch-state'},[f.autostart?_t('LIGADO'):_t('DESLIGADO')]),
						E('label',{class:'ex-switch'},[autoInput,E('span',{class:'ex-switch-slider'})])
					])
				]),
				E('div',{class:'ex-speedify-storage'},[
					E('div',{},[E('span',{},[_t('Interno livre')]),E('strong',{},[Math.round((storage.overlay_avail_kb||0)/1024)+' MB'])]),
					E('div',{},[E('span',{},[_t('RAM /tmp livre')]),E('strong',{},[Math.round((storage.tmp_avail_kb||0)/1024)+' MB'])]),
					E('div',{},[
						E('span',{},[installed?_t('Instalado em'):_t('Recomendado')]),
						E('strong',{
							style: storageMode==='internal' ? 'color:#10b981;' : (storageMode==='ram' ? 'color:#f59e0b;' : (storageMode==='external' ? 'color:#38bdf8;' : 'color:#ef4444;'))
						},[
							storageMode==='internal'?_t('Interno'):(storageMode==='external'?_t('Externo'):(storageMode==='ram'?_t('RAM experimental'):_t('Sem espaço')))
						])
					])
				]),
				installed?E('div',{class:'ex-speedify-mode-help'},[
					E('div',{class:'ex-speedify-mode-head'},[E('strong',{},[_t('Modo de uso')]),E('small',{class:'ex-muted'},[_t('Padrão: Velocidade. Escolha antes de conectar ou altere durante o uso.')])]),
					E('div',{class:'ex-speedify-mode-cards'},modeInfo.map(L.bind(function(m){
						const active=selectedMode===m.key;
						return E('button',{class:'ex-speedify-choice '+(active?'active':''),'click':L.bind(this.speedifyCommand,this,m.action,_t('Usar modo %s no Speedify?').replace('%s', m.title))},[
							E('span',{class:'ex-speedify-choice-top'},[E('strong',{},[m.title]),E('em',{},[active?_t('SELECIONADO'):m.badge])]),
							E('span',{class:'ex-speedify-choice-text'},[
								E('small',{},[m.text]),
								E('small',{},[m.best]),
								E('small',{class:'ex-speedify-risk'},[m.risk])
							])
						]);
					},this)))
				]):'',
				bypassPanel,
				speedifyAdvanced,
				E('div',{class:'ex-speedify-actions'},actions),
				E('div',{class:'ex-speedify-links'},links)
			])
		]);
		const speedifyCardEl = E('section',{class:'ex-card ex-speedify-card'},[
			speedifyTitle,
			speedifyBody
		]);
		const speedifyAccordion = setupCardAccordion({
			id: 'speedify',
			cardEl: speedifyCardEl,
			titleEl: speedifyTitle,
			bodyEl: speedifyBody,
			isActive: isSpeedifyActive
		});
		speedifyTitleActions.appendChild(speedifyAccordion.expandBtn);
		return speedifyCardEl;
	}
};
