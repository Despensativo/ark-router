// /src/modules/wifi.js - ARK Router LuCI View Module
const wifiMethods = {
	updateWifi: function(data) {
		const w=wifiConfig(data.wireless);
		let s2=surveyInfo(data.survey2), s5=surveyInfo(data.survey5);
		const s6=surveyInfo(data.survey6);
		if (s2.channel && Number(s2.channel) >= 36 && (!s5.channel || Number(s5.channel) <= 14)) {
			const tmp = s2; s2 = s5; s5 = tmp;
		}
		text('ex-main-ssid',w.main.ssid||_t('Rede principal'));
		text('ex-guest-ssid',w.guest.ssid||_t('Visitantes'));
		text('ex-main-key',w.main.key||_t('sem senha')); text('ex-guest-key',w.guest.key||_t('sem senha'));

		const mainRuntime = getWifiRuntimeState(w.main, data.wireless, data.wirelessStatus);
		setPill('ex-main-wifi-status', mainRuntime.pillClass, mainRuntime.label);
		const mainToggle = document.getElementById('ex-main-wifi-toggle');
		if (mainToggle && !mainToggle.disabled) mainToggle.checked = mainRuntime.checked;

		const guestRuntime = getWifiRuntimeState(w.guest, data.wireless, data.wirelessStatus);
		setPill('ex-guest-wifi-status', guestRuntime.pillClass, guestRuntime.label);
		const guestToggle = document.getElementById('ex-guest-wifi-toggle');
		if (guestToggle && !guestToggle.disabled) guestToggle.checked = guestRuntime.checked;

		(w.extras||[]).forEach(function(e) {
			const extraRuntime = getWifiRuntimeState(e, data.wireless, data.wirelessStatus);
			setPill('ex-' + e.id + '-wifi-status', extraRuntime.pillClass, extraRuntime.label);
			const extraToggle = document.getElementById('ex-' + e.id + '-wifi-toggle');
			if (extraToggle && !extraToggle.disabled) extraToggle.checked = extraRuntime.checked;
		});

		const r2 = w.r2g || w.r0 || {}, r5 = w.r5g || w.r1 || {}, r6 = w.r6g || w.r2 || {};
		const auto2=String(r2.channel||'auto')==='auto', auto5=String(r5.channel||'auto')==='auto', auto6=String(r6.channel||'auto')==='auto';
		const country=String(r2.country||r5.country||r6.country||'00').toUpperCase(), countryInfo=this.countries.find(function(x){return String(x.code||x.iso3166).toUpperCase()===country;}); text('ex-country-current',(countryInfo&&countryInfo.country?_t(countryInfo.country):_t('País'))+' ('+country+')');
		const autoFlags=[];
		if(w.has2g!==false)autoFlags.push(auto2); if(w.has5g)autoFlags.push(auto5); if(w.has6g)autoFlags.push(auto6);
		const allAuto=autoFlags.length?autoFlags.every(Boolean):(auto2&&auto5), mixed=autoFlags.some(Boolean)&&!allAuto, toggle=document.getElementById('ex-channel-auto-toggle');
		if(toggle){toggle.checked=allAuto;toggle.indeterminate=mixed;toggle.setAttribute('aria-checked',mixed?'mixed':String(allAuto));}
		text('ex-channel-mode-summary',mixed?_t('Configuração mista entre as bandas'):(allAuto?_t('Ligado • Auto Inteligente (1, 6, 11 no 2,4 GHz • Sem radar DFS no 5 GHz)'):_t('Desligado • canais definidos manualmente')));
		setPill('ex-wifi-2-mode',auto2?'online':'standby',auto2?_t('AUTO'):_t('MANUAL')); setPill('ex-wifi-5-mode',auto5?'online':'standby',auto5?_t('AUTO'):_t('MANUAL'));
		const live2St = resolveBandLiveApIfname('2g', data.wireless, data.wirelessStatus);
		const live5St = resolveBandLiveApIfname('5g', data.wireless, data.wirelessStatus);
		const rt2Mode = describeBandWidthRuntime('2g', r2, data.iwInfo2, live2St).cardModeText;
		const rt5Mode = describeBandWidthRuntime('5g', r5, data.iwInfo5, live5St).cardModeText;
		text('ex-wifi-2',_t('Canal %s • %s • %s • ocupação %s%')
			.replace('%s', auto2?(s2.channel||_t('em seleção')):(r2.channel||'—'))
			.replace('%s', auto2?_t('automático'):_t('manual'))
			.replace('%s', rt2Mode)
			.replace('%s', s2.busy.toFixed(0)));
		text('ex-wifi-5',_t('Canal %s • %s • %s • ocupação %s%')
			.replace('%s', auto5?(s5.channel||_t('em seleção')):(r5.channel||'—'))
			.replace('%s', auto5?_t('automático'):_t('manual'))
			.replace('%s', rt5Mode)
			.replace('%s', s5.busy.toFixed(0)));
		if(document.getElementById('ex-wifi-6')){
			const live6St = resolveBandLiveApIfname('6g', data.wireless, data.wirelessStatus);
			const rt6Mode = describeBandWidthRuntime('6g', r6, data.iwInfo6, live6St).cardModeText;
			setPill('ex-wifi-6-mode', auto6 ? 'online' : 'standby', auto6 ? _t('AUTO') : _t('MANUAL'));
			text('ex-wifi-6', _t('Canal %s • %s • %s • ocupação %s%')
				.replace('%s', auto6 ? (s6.channel || (data.iwInfo6 && data.iwInfo6.channel) || _t('em seleção')) : (r6.channel || '—'))
				.replace('%s', auto6 ? _t('automático') : _t('manual'))
				.replace('%s', rt6Mode)
				.replace('%s', s6.busy.toFixed(0)));
		}
		const tx2Val = (r2.txpower !== undefined && r2.txpower !== '') ? (r2.txpower + ' dBm') : _t('Padrão');
		const tx5Val = (r5.txpower !== undefined && r5.txpower !== '') ? (r5.txpower + ' dBm') : _t('Padrão');
		let noiseText = _t('Ruído: 2,4 GHz %s • 5 GHz %s • Potência TX: 2.4G %s / 5G %s')
			.replace('%s', isFinite(s2.noise)?s2.noise+' dBm':'—')
			.replace('%s', isFinite(s5.noise)?s5.noise+' dBm':'—')
			.replace('%s', tx2Val)
			.replace('%s', tx5Val);
		if (w.has6g) {
			const tx6Val = (r6.txpower !== undefined && r6.txpower !== '') ? (r6.txpower + ' dBm') : _t('Padrão');
			noiseText += ' / 6G ' + tx6Val + (isFinite(s6.noise) ? (' (' + s6.noise + ' dBm)') : '');
		}
		text('ex-wifi-noise', noiseText);

		const wedToggle = document.getElementById('ex-wed-toggle');
		if(wedToggle && !wedToggle.disabled){
			const hwData = (data && data.hardwareInfo) || {};
			const capHw = (this.capabilities && this.capabilities.hardware) || {};
			const wedOn = !!(hwData.wifi_wed_enabled !== undefined ? hwData.wifi_wed_enabled : (hwData.wifi && hwData.wifi.wifi_wed_enabled !== undefined ? hwData.wifi.wifi_wed_enabled : capHw.wifi_wed_enabled));
			wedToggle.checked = wedOn;
			const wedSummary = document.getElementById('ex-wed-mode-summary');
			if(wedSummary){
				wedSummary.textContent = wedOn
					? _t('Ativo • Despacho direto de pacotes Wi-Fi via DMA/PPE no hardware MediaTek Filogic, liberando os núcleos de CPU.')
					: _t('Desativado • Pacotes Wi-Fi processados pelas filas de software da CPU.');
			}
		}

		const wifi6Toggle = document.getElementById('ex-wifi6-toggle');
		if(wifi6Toggle && !wifi6Toggle.disabled){
			const isWifi6Active = [w.r2g, w.r5g, w.r6g].some(function(r){
				return r && (String(r.he_bss_color_enabled || '') === '1' || (Number(r.he_bss_color || 0) >= 1 && String(r.he_bss_color_enabled || '') !== '0') || r.bss_color === 'auto');
			});
			wifi6Toggle.checked = isWifi6Active;
			setPill('ex-wifi6-pill', isWifi6Active ? 'online' : 'standby', isWifi6Active ? _t('ACELERAÇÃO ATIVA') : _t('STANDBY'));
			const wifi6Summary = document.getElementById('ex-wifi6-summary');
			if(wifi6Summary){
				wifi6Summary.textContent = isWifi6Active
					? _t('Ativo • BSS Coloring, Spatial Reuse (OBSS PD), SU Beamforming, Airtime Fairness (AQL) e PMF ativos (TWT desligado para estabilidade iOS/Android; Preamble Puncturing gerenciado via Wi-Fi 7/RRM).')
					: _t('Desativado • Recursos avançados de agregação, reúso espacial e justiça de tempo de ar em espera.');
			}
		}

		const wpsToggle = document.getElementById('ex-wps-toggle');
		if(wpsToggle && !wpsToggle.disabled) wpsToggle.checked = !!w.wpsEnabled;
		const wpsPbcBtn = document.getElementById('ex-wps-pbc-btn');
		if(wpsPbcBtn && !window._arkWpsInterval) wpsPbcBtn.disabled = !w.wpsEnabled;
		const wpsPill = document.getElementById('ex-wps-status-pill');
		if(wpsPill) setPill('ex-wps-status-pill', w.wpsEnabled ? 'online' : 'standby', w.wpsEnabled ? _t('ATIVO') : _t('DESLIGADO'));
		const wpsSummary = document.getElementById('ex-wps-summary');
		if(wpsSummary && !window._arkWpsInterval){
			wpsSummary.textContent = w.wpsEnabled
				? _t('Ativo • Pareamento rápido por botão (PBC) habilitado nos rádios.')
				: _t('Desativado • Conexões exigem senha manualmente.');
		}

		const wirelessVals = (data && data.wireless && data.wireless.values) || {};
		const dashWifi = (data && data.equipeDashboard && data.equipeDashboard.values && data.equipeDashboard.values.wifi) || {};
		const roamOn = !!(w.roamingEnabled || Object.keys(wirelessVals).some(function(k) {
			const s = wirelessVals[k];
			if (!s || s['.type'] !== 'wifi-iface' || s.mode !== 'ap' || s.network === 'guest' || String(s.disabled || '0') === '1') return false;
			return String(s.ieee80211r || '') === '1' || (String(s.ieee80211k || '') === '1' && String(s.bss_transition || '') === '1');
		}));
		const roamToggle = document.getElementById('ex-roaming-toggle');
		if(roamToggle && !roamToggle.disabled) roamToggle.checked = roamOn;
		setPill('ex-roaming-pill', roamOn ? 'online' : 'standby', roamOn ? _t('802.11k/v/r ATIVO') : _t('DESLIGADO'));
		const roamSummary = document.getElementById('ex-roaming-summary');
		if(roamSummary){
			roamSummary.textContent = roamOn
				? _t('Ativo • Transições rápidas com relatórios de vizinhos (802.11k), migração assistida (802.11v) e 802.11r (WPA2).')
				: _t('Desativado • Aparelhos realizam reautenticação completa WPA ao trocar de ponto de acesso.');
		}

		const txBalOn = !!(w.txBalanced || String(dashWifi.txbalance_enabled || '') === '1' || String(dashWifi.txpower_balanced || '') === '1');
		const txBalToggle = document.getElementById('ex-txbalance-toggle');
		if(txBalToggle && !txBalToggle.disabled) txBalToggle.checked = txBalOn;
		const txBalParts = [];
		if (txBalOn) {
			if (w.has2g !== false) txBalParts.push('2.4G (' + ((w.r2g && w.r2g.txpower) || '17') + ' dBm)');
			if (w.has5g) txBalParts.push('5G (' + ((w.r5g && w.r5g.txpower) || '20') + ' dBm)');
			if (w.has6g) txBalParts.push('6G (' + ((w.r6g && w.r6g.txpower) || '23') + ' dBm)');
		}
		const txBalLabel = txBalOn ? (txBalParts.join(' / ') || '2.4G (17 dBm) / 5G (20 dBm)') : _t('PADRÃO');
		setPill('ex-txbalance-pill', txBalOn ? 'online' : 'standby', txBalLabel);
		const txBalSummary = document.getElementById('ex-txbalance-summary');
		if(txBalSummary){
			txBalSummary.textContent = txBalOn
				? (w.has6g
					? _t('Ativo • Potência equilibrada entre 2,4 GHz, 5 GHz e 6 GHz para prevenir clientes presos no sinal fraco.')
					: _t('Ativo • Potência equilibrada entre 2,4 GHz e 5 GHz para prevenir clientes presos no sinal fraco.'))
				: _t('Desativado • Rádios operando na potência padrão máxima do país.');
		}

		// WIF-25: sincronizar switch MLO com estado real na UCI (wifi-mld ou option mlo='1')
		const mloToggle = document.getElementById('ex-wifi-mlo-toggle');
		if (mloToggle && !mloToggle.disabled) {
			const mloOn = Object.keys(wirelessVals).some(function(k) {
				const s = wirelessVals[k];
				if (!s || String(s.disabled || '0') === '1') return false;
				return (s['.type'] === 'wifi-mld') || (s['.type'] === 'wifi-iface' && String(s.mlo || '') === '1');
			});
			mloToggle.checked = mloOn;
			setPill('ex-wifi-mlo-pill', mloOn ? 'online' : 'standby', mloOn ? _t('MLO ATIVO') : _t('STANDBY'));
		}

		// WIF-29: sincronizar switch Estabilidade IoT baseado na flag real iot_stability='1'
		const iotToggle = document.getElementById('ex-iot-toggle');
		if (iotToggle && !iotToggle.disabled) {
			const iotOn = String((w.r2g && w.r2g.iot_stability) || '') === '1';
			iotToggle.checked = iotOn;
			const iotSum = document.getElementById('ex-iot-mode-summary');
			if (iotSum) {
				iotSum.textContent = iotOn
					? _t('Ativo • Proteção anti-desconexão para tomadas, lâmpadas e câmeras 2,4 GHz.')
					: _t('Desativado • Rádio 2,4 GHz operando em perfil padrão de desempenho.');
			}
		}

		const usteerFeat = (this.capabilities && this.capabilities.features && this.capabilities.features.usteer) || {};
		const usteerToggle = document.getElementById('ex-usteer-toggle');
		if(usteerToggle && !usteerToggle.disabled) usteerToggle.checked = !!usteerFeat.active;
		setPill('ex-usteer-pill', usteerFeat.active ? 'online' : 'standby', usteerFeat.active ? _t('DAEMON ATIVO (< 1 MB RAM)') : (usteerFeat.installed ? _t('STANDBY') : _t('NÃO INSTALADO')));
		const usteerSummary = document.getElementById('ex-usteer-summary');
		if (usteerSummary) {
			usteerSummary.textContent = usteerFeat.active
				? _t('Ativo • Monitora o sinal de cada dispositivo e orquestra a troca entre roteadores e frequências 2,4 / 5 GHz.')
				: (usteerFeat.installed ? _t('Desativado • O roteador não realiza assistência ativa de roaming.') : _t('Módulo ultraleve oficial do OpenWrt disponível para instalação.'));
		}
		this.updateWifiEnhancerUI();
		this.updateRoamRebindUI();
		if (typeof this.updateRrmUI === 'function') {
			this.updateRrmUI(data);
		}
	},
	currentWifiChannels: function() {
		const data=this.currentData||{}, w=wifiConfig(data.wireless);
		let s2=surveyInfo(data.survey2), s5=surveyInfo(data.survey5);
		const s6=surveyInfo(data.survey6);
		if (s2.channel && Number(s2.channel) >= 36 && (!s5.channel || Number(s5.channel) <= 14)) {
			const tmp = s2; s2 = s5; s5 = tmp;
		}
		const r2 = w.r2g || w.r0 || {}, r5 = w.r5g || w.r1 || {}, r6 = w.r6g || w.r2 || {};
		return {
			two: currentChannelValue(r2.channel, s2),
			five: currentChannelValue(r5.channel, s5),
			six: currentChannelValue(r6.channel, s6) || (r6.channel || 'auto'),
			auto2: String(r2.channel||'auto')==='auto',
			auto5: String(r5.channel||'auto')==='auto',
			auto6: String(r6.channel||'auto')==='auto'
		};
	},

	changeWifiPassword: function(kind, ssid) {
		const first=E('input',{type:'password',class:'cbi-input-text',placeholder:_t('Nova senha'),maxlength:63,autocomplete:'new-password',style:'width:100%'});
		const second=E('input',{type:'password',class:'cbi-input-text',placeholder:_t('Repita a nova senha'),maxlength:63,autocomplete:'new-password',style:'width:100%;margin-top:10px'});
		const show=E('input',{type:'checkbox'});
		show.addEventListener('change',function(){first.type=second.type=show.checked?'text':'password';});
		ui.showModal(_t('Alterar senha — %s').replace('%s', String(ssid || '')), [
			E('p',{},[_t('A nova senha será aplicada ao 2,4 e ao 5 GHz desta rede.')]),
			first,second,
			E('label',{class:'ex-show-password'},[show,E('span',{},[_t('Mostrar senha digitada')])]),
			E('p',{class:'alert-message warning'},[_t('Ao salvar, o Wi‑Fi reiniciará e os aparelhos serão desconectados. Depois, será necessário conectar novamente usando a nova senha.')]),
			E('div',{class:'right'},[
				E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',
				E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
					const btn = ev && ev.currentTarget;
					const password=first.value;
					if(password.length<8||password.length>63){ui.addNotification(null,E('p',{},[_t('A senha precisa ter entre 8 e 63 caracteres.')]));return;}
					if(password!==second.value){ui.addNotification(null,E('p',{},[_t('As duas senhas digitadas não são iguais.')]));return;}
					if (btn) { btn.disabled = true; btn.textContent = _t('Salvando nova senha…'); }
					return fs.exec('/usr/sbin/equipe-dashboard-control',['wifi',kind,password]).then(function(r){
						if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar a senha'));
						ui.hideModal(); ui.addNotification(null,E('p',{},[_t('Senha salva. O Wi‑Fi reiniciará em alguns segundos.')]));
					}).catch(function(e){
						if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Salvar nova senha'); }
						if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;
						ui.addNotification(null,E('p',{},[e.message]),'danger');
					});
				},this)},[_t('Salvar nova senha')])
			])
		]);
		if (window.innerWidth > 854 && !(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) first.focus();
	},
	showAddWifiModal: function() {
		const ssid = E('input', { class: 'cbi-input-text', placeholder: _t('Ex: MinhaRede_IoT'), maxlength: 32, style: 'width:100%' });
		const encSelect = E('select', { class: 'cbi-input-select', style: 'width:100%' }, [
			E('option', { value: 'sae-mixed' }, [_t('WPA2 / WPA3 Misto (Mais Seguro)')]),
			E('option', { value: 'psk2' }, [_t('WPA2-PSK (Máxima Compatibilidade IoT)')]),
			E('option', { value: 'sae' }, [_t('WPA3-SAE Puro (Máxima Segurança Moderna)')]),
			E('option', { value: 'none' }, [_t('Sem Senha (Rede Aberta)')])
		]);
		const password = E('input', { type: 'password', class: 'cbi-input-text', placeholder: _t('senha (mínimo 8 caracteres)'), maxlength: 63, style: 'width:100%' });
		const passwordConfirm = E('input', { type: 'password', class: 'cbi-input-text', placeholder: _t('repita a senha'), maxlength: 63, style: 'width:100%' });
		const show = E('input', { type: 'checkbox' });
		show.addEventListener('change', function() { password.type = passwordConfirm.type = show.checked ? 'text' : 'password'; });
		const netSelect = E('select', { class: 'cbi-input-select', style: 'width:100%' }, [
			E('option', { value: 'lan' }, [_t('Rede Principal / LAN (mesma faixa de computadores e impressoras)')]),
			E('option', { value: 'guest' }, [_t('Rede Isolada / Visitantes (sem acesso aos computadores locais)')])
		]);
		const hw = (this.capabilities && this.capabilities.hardware) || {};
		const has6g = !!(hw.wifi && hw.wifi.wifi_6g);
		const bandOptions = [
			E('option', { value: 'both' }, [has6g ? _t('Todas as Bandas (2.4 GHz + 5 GHz + 6 GHz)') : _t('Unificada (2.4 GHz + 5 GHz com mesmo nome)')]),
			E('option', { value: '2g' }, [_t('Apenas 2.4 GHz')]),
			E('option', { value: '5g' }, [_t('Apenas 5 GHz')])
		];
		if (has6g) {
			bandOptions.push(E('option', { value: '6g' }, [_t('Apenas 6 GHz (Wi-Fi 6E / Wi-Fi 7)')]));
		}
		const bandSelect = E('select', { class: 'cbi-input-select', style: 'width:100%' }, bandOptions);

		const passRow1 = E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Senha')]), password ]);
		const passRow2 = E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Confirmar senha')]), passwordConfirm ]);
		const showRow = E('label', { class: 'ex-show-password' }, [ show, E('span', {}, [_t('Mostrar senha digitada')]) ]);
		const hiddenAddInput = E('input', { type: 'checkbox' });
		const hiddenAddRow = E('label', { class: 'ex-show-password', style: 'margin-top: 6px;' }, [
			hiddenAddInput,
			E('span', {}, [_t('Ocultar nome da rede Wi‑Fi (SSID Oculto)')])
		]);

		const encAlert = E('div', { class: 'alert-message', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const updateEncVisibility = function() {
			const encVal = encSelect.value;
			const isNone = encVal === 'none';
			passRow1.style.display = isNone ? 'none' : 'block';
			passRow2.style.display = isNone ? 'none' : 'block';
			showRow.style.display = isNone ? 'none' : 'flex';
			
			const is6gActive = (bandSelect.value === '6g') || (bandSelect.value === 'both' && has6g);
			let note6g = '';
			if (is6gActive) {
				if (encVal === 'psk2') {
					note6g = '<div style="margin-top: 5px; font-weight: 600; color: #38bdf8;">' + _t('ℹ️ Banda de 6 GHz: por exigência do padrão Wi-Fi 6E/7, operará automaticamente em WPA3-SAE com PMF obrigatório.') + '</div>';
				} else if (encVal === 'none') {
					note6g = '<div style="margin-top: 5px; font-weight: 600; color: #ef4444;">' + _t('⚠️ Aviso 6 GHz: redes sem senha são proibidas no 6 GHz. A transmissão em 6 GHz será mantida desativada para esta rede.') + '</div>';
				}
			}

			if (encVal === 'psk2') {
				encAlert.className = 'alert-message success';
				encAlert.style.display = 'block';
				encAlert.innerHTML = '<strong>' + _t('PMF Desativado:') + '</strong> ' + _t('Recomendado para Casa Inteligente. Garante a conexão de dispositivos IoT antigos e modernos sem falhas de autenticação.') + note6g;
			} else if (encVal === 'sae-mixed' || encVal === 'sae') {
				encAlert.className = 'alert-message warning';
				encAlert.style.display = 'block';
				encAlert.innerHTML = '<strong>' + _t('Atenção ao WPA3 e PMF:') + '</strong> ' + _t('A segurança WPA3 exige o uso de PMF. Vários dispositivos IoT/Smart Home recusarão conexão na rede.');
			} else if (encVal === 'none') {
				encAlert.className = 'alert-message danger';
				encAlert.style.display = is6gActive ? 'block' : 'none';
				encAlert.innerHTML = '<strong>' + _t('Rede Aberta:') + '</strong> ' + _t('Sem senha.') + note6g;
			} else {
				encAlert.style.display = 'none';
			}
		};
		encSelect.addEventListener('change', updateEncVisibility);
		bandSelect.addEventListener('change', updateEncVisibility);
		updateEncVisibility();

		const rows = [
			E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Nome da nova rede Wi‑Fi (SSID)')]), ssid ]),
			E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Segurança / Criptografia')]), encSelect, encAlert ]),
			E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Tipo de rede e isolamento')]), netSelect, E('small', { class: 'ex-muted' }, [_t('Escolha se os aparelhos desta rede podem conversar com outros computadores da casa ou se ficam isolados.')]) ]),
			E('label', { class: 'ex-device-config-block' }, [ E('strong', {}, [_t('Frequência / Bandas')]), bandSelect ]),
			passRow1,
			passRow2,
			showRow,
			hiddenAddRow,
			E('p', { class: 'alert-message warning' }, [_t('Ao salvar, o Wi‑Fi reiniciará para criar os novos pontos de acesso sem fio.')]),
			E('div', { class: 'right' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
				' ',
				E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(ev) {
					const btn = ev.currentTarget;
					const name = ssid.value.trim(), pass = password.value, enc = encSelect.value;
					if (!name || name.length > 32) { ui.addNotification(null, E('p', {}, [_t('O nome da rede precisa ter entre 1 e 32 caracteres.')]), 'danger'); return; }
					if (enc !== 'none') {
						if (pass.length < 8 || pass.length > 63) { ui.addNotification(null, E('p', {}, [_t('A senha precisa ter entre 8 e 63 caracteres.')]), 'danger'); return; }
						if (pass !== passwordConfirm.value) { ui.addNotification(null, E('p', {}, [_t('As duas senhas digitadas não conferem.')]), 'danger'); return; }
					}
					btn.disabled = true;
					btn.textContent = _t('Criando rede Wi‑Fi…');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-add', name, (enc === 'none' ? '' : pass), netSelect.value, bandSelect.value, enc, (hiddenAddInput.checked ? '1' : '0')]).then(function(r) {
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao criar rede Wi-Fi'));
						ui.hideModal();
						reloadSoon(_t('Nova rede Wi-Fi criada. Reiniciando o rádio…'), 1500, false, true);
					}).catch(function(e) {
						btn.disabled = false;
						btn.textContent = _t('Criar Rede Wi-Fi');
						ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
					});
				}, this) }, [_t('Criar Rede Wi-Fi')])
			])
		];
		ui.showModal(_t('Adicionar nova rede Wi‑Fi'), rows);
		if (window.innerWidth > 854 && !(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) ssid.focus();
	},
	toggleWifiNetwork: function(chk, kind, cfg) {
		const desired = chk.checked;
		const ssidName = (cfg && (cfg.ssid || cfg.ssid2 || cfg.ssid5)) || (kind === 'guest' ? _t('Visitantes') : _t('Rede principal'));

		// Fail-Safe: Se tentar desligar a rede principal, alertar que o acesso sem fio será interrompido
		if (kind === 'main' && !desired) {
			chk.checked = true;
			const modalBody = [
				E('div', { class: 'alert-message warning', style: 'font-size:13px;line-height:1.55;' }, [
					E('strong', { style: 'display:block;margin-bottom:6px;' }, [_t('⚠️ Desligar a rede Wi‑Fi principal?')]),
					E('p', {}, [_t('Se você estiver conectado ao roteador através desta rede Wi‑Fi, sua conexão sem fio cairá imediatamente.')]),
					E('p', {}, [_t('Para voltar a acessar o painel ou religar o sinal Wi‑Fi, você precisará conectar um cabo de rede em uma das portas LAN.')]),
					E('p', { style: 'margin-bottom:0;font-weight:600;' }, [_t('Deseja realmente desligar o sinal Wi‑Fi agora?')])
				]),
				E('div', { style: 'display:flex;justify-content:flex-end;gap:10px;margin-top:16px;' }, [
					E('button', {
						class: 'btn cbi-button cbi-button-neutral',
						'click': function() { if (window.L && L.ui) L.ui.hideModal(); }
					}, [_t('Cancelar')]),
					E('button', {
						class: 'btn cbi-button cbi-button-reset',
						style: 'font-weight:bold;',
						'click': L.bind(function() {
							if (window.L && L.ui) L.ui.hideModal();
							chk.checked = false;
							this._executeWifiToggle(chk, kind, cfg, false);
						}, this)
					}, [_t('Sim, Desligar Wi‑Fi')])
				])
			];
			ui.showModal(_t('Confirmar desligamento do Wi‑Fi'), modalBody);
			return;
		}

		this._executeWifiToggle(chk, kind, cfg, desired);
	},
	_executeWifiToggle: function(chk, kind, cfg, desired) {
		chk.disabled = true;
		const pill = document.getElementById('ex-' + kind + '-wifi-status');
		if (pill) {
			pill.className = 'ex-pill standby';
			pill.textContent = desired ? _t('LIGANDO…') : _t('DESLIGANDO…');
		}
		const ssidName = (cfg && (cfg.ssid || cfg.ssid2 || cfg.ssid5)) || (kind === 'guest' ? _t('Visitantes') : _t('Rede principal'));
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-toggle', kind, desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar estado do Wi-Fi'));
			if (pill) {
				pill.className = 'ex-pill ' + (desired ? 'online' : 'standby');
				pill.textContent = desired ? _t('ATIVA') : _t('DESLIGADA');
			}
			ui.addNotification(null, E('p', {}, [
				(desired ? _t('Wi‑Fi "%s" ligado com sucesso!') : _t('Wi‑Fi "%s" desligado.')).replace('%s', function() { return ssidName; })
			]), desired ? 'success' : 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			if (pill) {
				pill.className = 'ex-pill ' + (!desired ? 'online' : 'standby');
				pill.textContent = !desired ? _t('ATIVA') : _t('DESLIGADA');
			}
			const msg = String(e && e.message || e || '');
			if (reloadAfterExpectedDisconnect(msg, _t('Wi‑Fi reiniciando. Reconecte caso tenha alterado o sinal sem fio.'), 4000)) return;
			ui.addNotification(null, E('p', {}, [msg]), 'danger');
		}, this));
	},
	editWifiNetwork: function(kind, current) {
		current=current||{};
		const isGuest=kind==='guest', enabled=E('input', { type:'checkbox' });
		enabled.checked=String(current.disabled||'0')!=='1';
		const has6g = !!(current.has6g || current.dev6 || (this.currentData && this.currentData.has6g) || (this.capabilities && this.capabilities.has6g));
		const wAll = wifiConfig(this.currentData && this.currentData.wireless || {});
		const has2gHw = wAll.has2g !== false;
		const has5gHw = !!wAll.has5g;
		const hwBandCount = (has2gHw ? 1 : 0) + (has5gHw ? 1 : 0) + (has6g ? 1 : 0);

		const hw = (this.currentData && this.currentData.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const silicon = hw.silicon || {};
		const cpu = hw.cpu || {};
		const isLegacyMips = (cpu.arch && cpu.arch.indexOf('mips') >= 0) || silicon.class === 'mips_legacy';
		const isFilogic = silicon.class === 'mediatek_filogic';
		const hasWed = !!silicon.wed_capable;
		const isModernArm = isFilogic || silicon.class === 'broadcom_arm' || (cpu.cores > 1) || (cpu.arch === 'aarch64' || cpu.arch === 'arm');

		let hwWifiBanner = null;
		if (isLegacyMips) {
			hwWifiBanner = E('div', { class: 'alert-message info', style: 'margin-bottom: 12px; font-size: 12px; line-height: 1.45;' }, [
				E('strong', { style: 'display: block; margin-bottom: 3px;' }, [_t('🔒 Silício MIPS / Atheros Detectado')]),
				_t('Os chips Atheros possuem aceleração de criptografia AES em hardware. O modo WPA2-PSK (AES) entrega a velocidade máxima da rede sem sobrecarregar a CPU. Em 2,4 GHz, recomendamos manter a largura em 20 MHz para evitar retransmissões que afetam a CPU de 1 núcleo.')
			]);
		} else if (isModernArm) {
			const has320 = !!(hw.wifi && (hw.wifi.wifi_320 || hw.wifi.wifi_be)) || !!hw.wifi_320_supported || !!hw.wifi_be_supported || (current.htmode && current.htmode.indexOf('320') >= 0);
			const bannerDesc = has320
				? _t('Processador com capacidade multicore e aceleração moderna. Suporte nativo a WPA3-SAE com PMF e canais de alta velocidade (80/160/320 MHz) com baixa latência.')
				: _t('Processador com capacidade multicore e aceleração moderna. Suporte nativo a WPA3-SAE com PMF e canais de alta velocidade (80/160 MHz) com baixa latência.');
			hwWifiBanner = E('div', { class: 'alert-message info', style: 'margin-bottom: 12px; font-size: 12px; line-height: 1.45;' }, [
				E('strong', { style: 'display: block; margin-bottom: 3px;' }, [hasWed ? _t('⚡ Silício Wi-Fi de Alta Performance (WED / DMA Direto)') : _t('⚡ Silício Wi-Fi de Alta Performance')]),
				bannerDesc
			]);
		}

		let init2g = has2gHw && String(current.disabled2 || '0') !== '1' && (current.has2g !== false);
		let init5g = has5gHw && String(current.disabled5 || '0') !== '1' && (current.has5g !== false);
		let init6g = has6g && String(current.disabled6 || '0') !== '1' && (current.has6g !== false);
		if (!init2g && !init5g && !init6g) {
			if (has6g && current.has6g) init6g = true;
			else if (has5gHw) init5g = true;
			else if (has2gHw) init2g = true;
		}

		const band2Input = E('input', { type: 'checkbox' });
		band2Input.checked = init2g;
		const band5Input = E('input', { type: 'checkbox' });
		band5Input.checked = init5g;
		const band6Input = has6g ? E('input', { type: 'checkbox' }) : null;
		if (band6Input) band6Input.checked = init6g;

		const state2Text = E('strong', { class: 'ex-device-switch-state' }, [band2Input.checked ? _t('Ativa') : _t('Desativada')]);
		const state5Text = E('strong', { class: 'ex-device-switch-state' }, [band5Input.checked ? _t('Ativa') : _t('Desativada')]);
		const state6Text = has6g ? E('strong', { class: 'ex-device-switch-state' }, [band6Input.checked ? _t('Ativa') : _t('Desativada')]) : null;

		const split=E('input',{type:'checkbox'});
		split.checked=!!current.split;
		const curEnc=current.encryption||'sae-mixed';
		const curEnc2=current.encryption2||curEnc;
		const curEnc5=current.encryption5||curEnc;
		const curEnc6=current.encryption6||'sae';
		const splitEnc=E('input',{type:'checkbox'});
		splitEnc.checked=!!current.splitEnc;

		const makeEncSelect = function(val, bandType) {
			const sel = E('select', { class: 'cbi-input-select', style: 'width:100%' });
			if (bandType === '6g') {
				sel.appendChild(E('option', { value: 'sae' }, [_t('WPA3 Pessoal Puro (Obrigatório Wi-Fi 6E/7)')]));
				sel.appendChild(E('option', { value: 'none' }, [_t('Sem Senha (Desativa 6 GHz)')]));
				sel.value = val || 'sae';
			} else if (bandType === '2g') {
				sel.appendChild(E('option', { value: 'psk2' }, [_t('WPA2 Pessoal (Recomendado para 2,4 GHz e IoT)')]));
				sel.appendChild(E('option', { value: 'sae-mixed' }, [_t('WPA2 / WPA3 Transição (Modo Misto)')]));
				sel.appendChild(E('option', { value: 'sae' }, [_t('WPA3 Pessoal Puro (Aparelhos Modernos - Incompatível com IoT)')]));
				sel.appendChild(E('option', { value: 'none' }, [_t('Sem Senha (Rede Aberta)')]));
				sel.value = val || 'psk2';
			} else if (bandType === '5g') {
				sel.appendChild(E('option', { value: 'sae-mixed' }, [_t('WPA2 / WPA3 Transição (Recomendado 5 GHz)')]));
				sel.appendChild(E('option', { value: 'psk2' }, [_t('WPA2-PSK (Compatibilidade Geral)')]));
				sel.appendChild(E('option', { value: 'sae' }, [_t('WPA3 Pessoal Puro (Máxima Segurança)')]));
				sel.appendChild(E('option', { value: 'none' }, [_t('Sem Senha (Rede Aberta)')]));
				sel.value = val || 'sae-mixed';
			} else {
				sel.appendChild(E('option', { value: 'sae-mixed' }, [_t('WPA2 / WPA3 Transição (Recomendado - Modo Misto)')]));
				sel.appendChild(E('option', { value: 'psk2' }, [_t('WPA2-PSK (Compatibilidade IoT / Legado)')]));
				sel.appendChild(E('option', { value: 'sae' }, [_t('WPA3 Pessoal Puro (Apenas Aparelhos Modernos)')]));
				sel.appendChild(E('option', { value: 'none' }, [_t('Sem Senha (Rede Aberta)')]));
				sel.value = val || 'sae-mixed';
			}
			return sel;
		};

		const encSelect = makeEncSelect(curEnc, 'unified');
		const encSelect2 = makeEncSelect(curEnc2, '2g');
		const encSelect5 = makeEncSelect(curEnc5, '5g');
		const encSelect6 = has6g ? makeEncSelect(curEnc6, '6g') : null;
		const ssid=E('input',{class:'cbi-input-text',value:current.ssid||'',placeholder:isGuest?_t('Visitantes'):_t('Rede principal'),maxlength:32,style:'width:100%'});
		const ssid2=E('input',{class:'cbi-input-text',value:current.ssid2||current.ssid||'',placeholder:isGuest?_t('Visitantes-2G'):_t('Rede-2G'),maxlength:32,style:'width:100%'});
		const ssid5=E('input',{class:'cbi-input-text',value:current.ssid5||current.ssid||'',placeholder:isGuest?_t('Visitantes-5G'):_t('Rede-5G'),maxlength:32,style:'width:100%'});
		const ssid6=has6g ? E('input',{class:'cbi-input-text',value:current.ssid6||current.ssid||'',placeholder:isGuest?_t('Visitantes-6G'):_t('Rede-6G'),maxlength:32,style:'width:100%'}) : null;
		const password=E('input',{type:'password',class:'cbi-input-text',value:'',placeholder:_t('deixe vazio para manter a senha atual'),maxlength:63,autocomplete:'new-password',style:'width:100%'});
		const password2=E('input',{type:'password',class:'cbi-input-text',value:'',placeholder:_t('repita a nova senha se preencher'),maxlength:63,autocomplete:'new-password',style:'width:100%'});
		const show=E('input',{type:'checkbox'});
		show.addEventListener('change',function(){password.type=password2.type=show.checked?'text':'password';});

		const unifiedHint = E('small', { class: 'ex-muted' }, [_t('Aplicado ao 2,4 GHz e ao 5 GHz.')]);
		const unifiedRow=E('label',{class:'ex-device-config-block'},[E('strong',{},[_t('Nome da rede WiFi')]),ssid,unifiedHint]);

		const labelSsid2 = E('strong', {}, [_t('Nome 2,4 GHz')]);
		const labelSsid5 = E('strong', {}, [_t('Nome 5 GHz')]);
		const labelSsid6 = has6g ? E('strong', {}, [_t('Nome 6 GHz')]) : null;

		const splitElements = [];
		if (has2gHw) splitElements.push(E('label',{class:'ex-device-config-block'},[labelSsid2,ssid2]));
		if (has5gHw) splitElements.push(E('label',{class:'ex-device-config-block'},[labelSsid5,ssid5]));
		if (has6g && labelSsid6 && ssid6) {
			splitElements.push(E('label',{class:'ex-device-config-block'},[labelSsid6,ssid6]));
		}
		const splitRows=E('div',{},splitElements);

		const updateWifiHints = function() {
			const b2 = band2Input.checked;
			const b5 = band5Input.checked;
			const b6 = band6Input ? band6Input.checked : false;

			if (b2 && b5 && b6) {
				unifiedHint.textContent = _t('Transmitindo em 2,4 GHz, 5 GHz e 6 GHz.');
			} else if (b2 && b5) {
				unifiedHint.textContent = _t('Aplicado ao 2,4 GHz e ao 5 GHz.');
			} else if (b2 && !b5 && !b6) {
				unifiedHint.textContent = _t('Transmitindo apenas em 2,4 GHz (5 GHz desativado).');
			} else if (!b2 && b5 && !b6) {
				unifiedHint.textContent = _t('Transmitindo apenas em 5 GHz (2,4 GHz desativado).');
			} else if (!b2 && !b5 && b6) {
				unifiedHint.textContent = _t('Transmitindo apenas em 6 GHz.');
			} else if (b2 && b6) {
				unifiedHint.textContent = _t('Transmitindo em 2,4 GHz e 6 GHz (5 GHz desativado).');
			} else if (b5 && b6) {
				unifiedHint.textContent = _t('Transmitindo em 5 GHz e 6 GHz (2,4 GHz desativado).');
			}

			labelSsid2.textContent = b2 ? _t('Nome 2,4 GHz') : _t('Nome 2,4 GHz (Desativada)');
			ssid2.disabled = !b2;
			ssid2.style.opacity = b2 ? '1' : '0.55';

			labelSsid5.textContent = b5 ? _t('Nome 5 GHz') : _t('Nome 5 GHz (Desativada)');
			ssid5.disabled = !b5;
			ssid5.style.opacity = b5 ? '1' : '0.55';

			if (labelSsid6 && ssid6) {
				labelSsid6.textContent = b6 ? _t('Nome 6 GHz') : _t('Nome 6 GHz (Desativada)');
				ssid6.disabled = !b6;
				ssid6.style.opacity = b6 ? '1' : '0.55';
			}
		};

		const updateBandStates = function() {
			state2Text.textContent = band2Input.checked ? _t('Ativa') : _t('Desativada');
			state5Text.textContent = band5Input.checked ? _t('Ativa') : _t('Desativada');
			if (state6Text && band6Input) state6Text.textContent = band6Input.checked ? _t('Ativa') : _t('Desativada');
			updateWifiHints();
		};

		let bandNotificationActive = false;
		const validateBandUncheck = function(changedInput) {
			const b2 = band2Input.checked;
			const b5 = band5Input.checked;
			const b6 = band6Input ? band6Input.checked : false;
			if (!b2 && !b5 && !b6) {
				changedInput.checked = true;
				updateBandStates();
				if (!bandNotificationActive) {
					bandNotificationActive = true;
					ui.addNotification(null, E('p', {}, [_t('Ao menos uma frequência deve permanecer ativa nesta rede Wi‑Fi.')]), 'warning');
					setTimeout(function() { bandNotificationActive = false; }, 3000);
				}
				return false;
			}
			updateBandStates();
			return true;
		};

		band2Input.addEventListener('change', function() { validateBandUncheck(band2Input); });
		band5Input.addEventListener('change', function() { validateBandUncheck(band5Input); });
		if (band6Input) band6Input.addEventListener('change', function() { validateBandUncheck(band6Input); });

		const updateSplit=function(){unifiedRow.style.display=split.checked?'none':'block';splitRows.style.display=split.checked?'block':'none';};
		split.addEventListener('change',function(){
			if(split.checked){
				ssid2.value=ssid2.value||ssid.value;
				ssid5.value=ssid5.value||ssid.value;
				if(ssid6) ssid6.value=ssid6.value||ssid.value;
			} else {
				ssid.value=ssid.value||ssid2.value||ssid5.value||(ssid6?ssid6.value:'');
			}
			updateSplit();
		});
		ssid.addEventListener('input', function(){
			if(!split.checked){
				ssid2.value = ssid.value;
				ssid5.value = ssid.value;
				if(ssid6) ssid6.value = ssid.value;
			}
		});
		updateSplit();
		updateWifiHints();

		const passRow1 = E('label',{class:'ex-device-config-block'},[E('strong',{},[_t('Nova senha')]),password,E('small',{class:'ex-muted'},[_t('Opcional. Se preencher, use entre 8 e 63 caracteres.')])]);
		const passRow2 = E('label',{class:'ex-device-config-block'},[E('strong',{},[_t('Confirmar nova senha')]),password2]);
		const showRow = E('label',{class:'ex-show-password'},[show,E('span',{},[_t('Mostrar senha digitada')])]);

		const encAlert = E('div', { class: 'alert-message', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const encAlert2 = E('div', { class: 'alert-message', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const encAlert5 = E('div', { class: 'alert-message', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const encAlert6 = has6g ? E('div', { class: 'alert-message', style: 'margin-top: 6px; font-size: 11.5px; display: none;' }) : null;
		const splitEncAlertTip = E('div', { class: 'alert-message info', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });

		const renderEncMessage = function(alertEl, encVal, bandType) {
			if (!alertEl) return;
			if (bandType === '6g') {
				if (encVal === 'sae') {
					alertEl.className = 'alert-message success';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('WPA3-SAE (Nativo 6 GHz):') + '</strong> ' + _t('Padrão obrigatório com Protected Management Frames (PMF).');
				} else if (encVal === 'none') {
					alertEl.className = 'alert-message danger';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('⚠️ Desativada no 6 GHz:') + '</strong> ' + _t('Rede aberta não é permitida pelo padrão Wi-Fi 6E/7.');
				} else {
					alertEl.style.display = 'none';
				}
				return;
			}
			if (bandType === '2g') {
				if (encVal === 'psk2') {
					alertEl.className = 'alert-message success';
					alertEl.style.display = 'block';
					if (isLegacyMips) {
						alertEl.innerHTML = '<strong>' + _t('✅ Aceleração em Silício (AES):') + '</strong> ' + _t('Criptografia processada diretamente pelo hardware Atheros/MIPS. Máxima velocidade no ar e 100% compatível com IoT (Tuya/Sonoff) e celulares.');
					} else {
						alertEl.innerHTML = '<strong>' + _t('✅ Recomendado para 2,4 GHz:') + '</strong> ' + _t('WPA2-PSK com criptografia acelerada por hardware. 100% de estabilidade e compatibilidade com automação residencial (lâmpadas, tomadas Tuya/Sonoff, Alexa), impressoras e aparelhos legados.');
					}
				} else if (encVal === 'sae-mixed') {
					alertEl.className = 'alert-message info';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('💡 Dica para Casa Inteligente:') + '</strong> ' + _t('Modo misto (WPA2 + WPA3). Aparelhos modernos usarão WPA3 e dispositivos comuns usarão WPA2. Nota: alguns aparelhos IoT antigos podem falhar devido à proteção de quadros PMF (802.11w). Se alguma lâmpada ou tomada falhar, selecione WPA2 Pessoal.');
				} else if (encVal === 'sae') {
					alertEl.className = 'alert-message warning';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('⚠️ Cuidado com Aparelhos IoT (2,4 GHz):') + '</strong> ' + _t('A quase totalidade das lâmpadas, tomadas inteligentes, robôs aspiradores e câmeras operam em 2,4 GHz com WPA2 e NÃO suportam WPA3. Ativar WPA3 Puro nesta frequência impedirá a conexão desses aparelhos. Para automação residencial, utilize WPA2 Pessoal.');
				} else if (encVal === 'none') {
					alertEl.className = 'alert-message danger';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('⚠️ Rede Aberta (Sem Senha):') + '</strong> ' + _t('Qualquer pessoa próxima poderá se conectar e o tráfego não será criptografado.');
				} else {
					alertEl.style.display = 'none';
				}
				return;
			}
			if (bandType === '5g') {
				if (encVal === 'sae-mixed') {
					alertEl.className = 'alert-message success';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('✅ Padrão Recomendado para 5 GHz:') + '</strong> ' + _t('WPA2/WPA3 Misto. Entrega criptografia avançada WPA3 para celulares e computadores modernos, mantendo compatibilidade com clientes 5 GHz comuns.');
				} else if (encVal === 'psk2') {
					alertEl.className = 'alert-message success';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('WPA2-PSK (5 GHz):') + '</strong> ' + _t('Compatibilidade clássica com todos os dispositivos compatíveis com 5 GHz.');
				} else if (encVal === 'sae') {
					alertEl.className = 'alert-message info';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('WPA3-SAE Puro (5 GHz):') + '</strong> ' + _t('Máxima segurança criptográfica moderna com PMF obrigatório. Apenas aparelhos modernos se conectarão nesta frequência.');
				} else if (encVal === 'none') {
					alertEl.className = 'alert-message danger';
					alertEl.style.display = 'block';
					alertEl.innerHTML = '<strong>' + _t('⚠️ Rede Aberta (Sem Senha):') + '</strong> ' + _t('Qualquer pessoa próxima poderá se conectar e o tráfego não será criptografado.');
				} else {
					alertEl.style.display = 'none';
				}
				return;
			}
			// Default / unified
			if (encVal === 'psk2') {
				alertEl.className = 'alert-message success';
				alertEl.style.display = 'block';
				alertEl.innerHTML = '<strong>' + _t('WPA2-PSK (Compatibilidade Geral):') + '</strong> ' + _t('Recomendado para ambientes com muitos aparelhos de automação (IoT) e legados. Garante conexão estável sem exigir PMF 802.11w.');
			} else if (encVal === 'sae-mixed') {
				alertEl.className = isLegacyMips ? 'alert-message warning' : 'alert-message success';
				alertEl.style.display = 'block';
				alertEl.innerHTML = '<strong>' + _t('WPA2/WPA3 Misto (Recomendado):') + '</strong> ' + _t('Padrão recomendado para redes unificadas. Garante transição suave entre 2,4 GHz e 5 GHz (802.11k/v/usteer) e segurança moderna.');
			} else if (encVal === 'sae') {
				alertEl.className = 'alert-message warning';
				alertEl.style.display = 'block';
				alertEl.innerHTML = '<strong>' + _t('⚠️ Cuidado com Aparelhos IoT na Rede Unificada:') + '</strong> ' + _t('Esta rede unificada transmite também em 2,4 GHz. Lâmpadas, tomadas inteligentes e aparelhos IoT que não suportam WPA3 não conseguirão se conectar. Para manter automação residencial nesta mesma rede, prefira WPA2/WPA3 Misto ou ative a rede de convidados/IoT em WPA2.');
			} else if (encVal === 'none') {
				alertEl.className = 'alert-message danger';
				alertEl.style.display = 'block';
				alertEl.innerHTML = '<strong>' + _t('⚠️ Rede Aberta (Sem Senha):') + '</strong> ' + _t('Qualquer pessoa próxima poderá se conectar e o tráfego não será criptografado.');
			} else {
				alertEl.style.display = 'none';
			}
		};

		const unifiedEncRow = E('label', { class: 'ex-device-config-block' }, [
			E('strong', {}, [_t('Segurança / Criptografia')]),
			encSelect,
			encAlert
		]);

		const splitEncElements = [];
		if (has2gHw) {
			splitEncElements.push(E('label', { class: 'ex-device-config-block' }, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px; margin-bottom: 4px;' }, [
					E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(245,158,11,.15); color: #f59e0b; border-radius: 4px; font-weight: 750;' }, ['2.4 GHz']),
					E('strong', {}, [_t('Segurança 2,4 GHz')])
				]),
				encSelect2,
				encAlert2
			]));
		}
		if (has5gHw) {
			splitEncElements.push(E('label', { class: 'ex-device-config-block' }, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px; margin-bottom: 4px;' }, [
					E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(59,130,246,.15); color: #3b82f6; border-radius: 4px; font-weight: 750;' }, ['5 GHz']),
					E('strong', {}, [_t('Segurança 5 GHz')])
				]),
				encSelect5,
				encAlert5
			]));
		}
		if (has6g && encSelect6 && encAlert6) {
			splitEncElements.push(E('label', { class: 'ex-device-config-block' }, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px; margin-bottom: 4px;' }, [
					E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(16,185,129,.15); color: #10b981; border-radius: 4px; font-weight: 750;' }, ['6 GHz']),
					E('strong', {}, [_t('Segurança 6 GHz')])
				]),
				encSelect6,
				encAlert6
			]));
		}
		splitEncElements.push(splitEncAlertTip);
		const splitEncRows = E('div', {}, splitEncElements);

		if (hwBandCount < 2) {
			split.checked = false;
			splitEnc.checked = false;
			unifiedHint.style.display = 'none';
		}

		const splitEncToggleRow = E('label', { class: 'ex-show-password' }, [
			splitEnc,
			E('span', {}, [has6g ? _t('Separar segurança por frequência (2,4 GHz, 5 GHz e 6 GHz)') : _t('Separar segurança por frequência (2,4 GHz e 5 GHz)')])
		]);

		const updateEncVisibility = function() {
			const isSplitEnc = splitEnc.checked;
			unifiedEncRow.style.display = isSplitEnc ? 'none' : 'block';
			splitEncRows.style.display = isSplitEnc ? 'block' : 'none';

			const encVal = encSelect.value;
			const is6gActive = !!(has6g && band6Input && band6Input.checked);

			if (!isSplitEnc) {
				let note6g = '';
				if (is6gActive) {
					if (encVal === 'psk2') {
						note6g = '<div style="margin-top: 6px; font-weight: 600; color: #38bdf8;">' + _t('ℹ️ Banda de 6 GHz: por exigência do padrão Wi-Fi 6E/7, operará automaticamente em WPA3-SAE com PMF obrigatório.') + '</div>';
					} else if (encVal === 'none') {
						note6g = '<div style="margin-top: 6px; font-weight: 600; color: #ef4444;">' + _t('⚠️ Aviso 6 GHz: redes sem senha são proibidas no 6 GHz. A transmissão em 6 GHz será mantida desativada para esta rede.') + '</div>';
					}
				}
				renderEncMessage(encAlert, encVal, 'unified');
				if (note6g && encAlert.style.display !== 'none') {
					encAlert.innerHTML += note6g;
				}
				splitEncAlertTip.style.display = 'none';
				const isNone = encVal === 'none';
				passRow1.style.display = isNone ? 'none' : 'block';
				passRow2.style.display = isNone ? 'none' : 'block';
				showRow.style.display = isNone ? 'none' : 'flex';
			} else {
				renderEncMessage(encAlert2, encSelect2.value, '2g');
				renderEncMessage(encAlert5, encSelect5.value, '5g');
				if (encSelect6 && encAlert6) {
					renderEncMessage(encAlert6, encSelect6.value, '6g');
				}
				if (!split.checked && encSelect2.value !== encSelect5.value) {
					if (encSelect2.value === 'psk2' && (encSelect5.value === 'sae-mixed' || encSelect5.value === 'sae')) {
						splitEncAlertTip.className = 'alert-message warning';
						splitEncAlertTip.style.display = 'block';
						splitEncAlertTip.innerHTML = '';
						const fixUnifiedBtn = E('button', {
							type: 'button',
							class: 'btn cbi-button cbi-button-apply',
							style: 'padding: 3px 10px; font-size: 11px; margin-right: 6px; margin-top: 6px;',
							click: function() {
								encSelect2.value = 'sae-mixed';
								encSelect5.value = 'sae-mixed';
								updateEncVisibility();
							}
						}, [_t('Usar WPA2/WPA3 Misto em ambas (Recomendado)')]);
						const fixSplitSsidBtn = E('button', {
							type: 'button',
							class: 'btn cbi-button cbi-button-neutral',
							style: 'padding: 3px 10px; font-size: 11px; margin-top: 6px;',
							click: function() {
								split.checked = true;
								split.dispatchEvent(new Event('change'));
							}
						}, [_t('Separar nomes 2,4 GHz e 5 GHz')]);
						splitEncAlertTip.appendChild(E('div', { style: 'line-height: 1.45;' }, [
							E('strong', {}, [_t('⚠️ Alerta de Roaming (Android 13–15 & iOS 16–18): ')]),
							_t('Com o mesmo nome de Wi‑Fi (SSID Único), celulares modernos que conectam no 5 GHz em WPA3 gravam o perfil exigindo WPA3 e bloqueiam a transição automática para o 2,4 GHz em WPA2 Puro (proteção anti-downgrade). Para manter WPA2 Puro no 2,4 GHz sem travar o roaming, separe os nomes das bandas ou use WPA2/WPA3 Misto em ambas:'),
							E('div', { style: 'display: flex; flex-wrap: wrap; gap: 4px;' }, [fixUnifiedBtn, fixSplitSsidBtn])
						]));
					} else {
						splitEncAlertTip.className = 'alert-message info';
						splitEncAlertTip.style.display = 'block';
						splitEncAlertTip.innerHTML = '<strong>' + _t('💡 Dica de Compatibilidade:') + '</strong> ' + _t('Como o nome do Wi‑Fi é idêntico em 2,4 GHz e 5 GHz, usar seguranças distintas pode dificultar a transição suave de alguns aparelhos entre as faixas.');
					}
				} else {
					splitEncAlertTip.style.display = 'none';
				}
				const allNone = (encSelect2.value === 'none') && (encSelect5.value === 'none') && (!has6g || !encSelect6 || encSelect6.value === 'none');
				passRow1.style.display = allNone ? 'none' : 'block';
				passRow2.style.display = allNone ? 'none' : 'block';
				showRow.style.display = allNone ? 'none' : 'flex';
			}
		};

		encSelect.addEventListener('change', updateEncVisibility);
		encSelect2.addEventListener('change', updateEncVisibility);
		encSelect5.addEventListener('change', updateEncVisibility);
		if (encSelect6) encSelect6.addEventListener('change', updateEncVisibility);
		splitEnc.addEventListener('change', function() {
			if (splitEnc.checked) {
				encSelect2.value = encSelect2.value || 'psk2';
				encSelect5.value = encSelect5.value || encSelect.value || 'sae-mixed';
				if (encSelect6) encSelect6.value = encSelect6.value || 'sae';
			} else {
				encSelect.value = encSelect5.value || encSelect2.value || 'sae-mixed';
			}
			updateEncVisibility();
		});
		split.addEventListener('change', updateEncVisibility);
		if (band6Input) band6Input.addEventListener('change', updateEncVisibility);
		updateEncVisibility();

		const bandBlock = E('div', { class: 'ex-device-config-block', style: 'gap: 10px;' }, [
			E('div', {}, [
				E('strong', {}, [_t('Frequências de transmissão ativas')]),
				E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [
					_t('Escolha quais faixas de rádio transmitem esta rede. Ao menos uma deve permanecer ligada.')
				])
			]),
			has2gHw ? E('div', {
				class: 'ex-device-config-heading',
				style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,.06); border: 1px solid rgba(127,127,127,.12);'
			}, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 2px; min-width: 0;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
						E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(245,158,11,.15); color: #f59e0b; border-radius: 4px; font-weight: 750;' }, ['2.4 GHz']),
						E('strong', { style: 'font-size: 13.5px;' }, ['2,4 GHz'])
					]),
					E('small', { class: 'ex-muted', style: 'font-size: 11.5px; line-height: 1.3;' }, [_t('Maior alcance e travessia de paredes. Ideal para Smart Home / IoT.')])
				]),
				E('div', { class: 'ex-device-switch-control', style: 'flex: 0 0 auto;' }, [
					state2Text,
					E('label', { class: 'ex-switch', 'aria-label': _t('Ativar frequência 2,4 GHz') }, [
						band2Input,
						E('span', { class: 'ex-switch-slider' })
					])
				])
			]) : null,
			has5gHw ? E('div', {
				class: 'ex-device-config-heading',
				style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,.06); border: 1px solid rgba(127,127,127,.12);'
			}, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 2px; min-width: 0;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
						E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(59,130,246,.15); color: #3b82f6; border-radius: 4px; font-weight: 750;' }, ['5 GHz']),
						E('strong', { style: 'font-size: 13.5px;' }, ['5 GHz'])
					]),
					E('small', { class: 'ex-muted', style: 'font-size: 11.5px; line-height: 1.3;' }, [_t('Maior velocidade e menor interferência. Recomendado para celulares, PCs e TVs.')])
				]),
				E('div', { class: 'ex-device-switch-control', style: 'flex: 0 0 auto;' }, [
					state5Text,
					E('label', { class: 'ex-switch', 'aria-label': _t('Ativar frequência 5 GHz') }, [
						band5Input,
						E('span', { class: 'ex-switch-slider' })
					])
				])
			]) : null
		].filter(Boolean));

		if (has6g && band6Input) {
			bandBlock.appendChild(E('div', {
				class: 'ex-device-config-heading',
				style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,.06); border: 1px solid rgba(127,127,127,.12);'
			}, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 2px; min-width: 0;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
						E('span', { class: 'ex-wifi-band-badge', style: 'font-size: 11px; padding: 2px 7px; background: rgba(16,185,129,.15); color: #10b981; border-radius: 4px; font-weight: 750;' }, ['6 GHz']),
						E('strong', { style: 'font-size: 13.5px;' }, ['6 GHz (Wi‑Fi 6E / 7)'])
					]),
					E('small', { class: 'ex-muted', style: 'font-size: 11.5px; line-height: 1.3;' }, [_t('Ultra velocidade com canais de 320 MHz e baixíssima latência.')])
				]),
				E('div', { class: 'ex-device-switch-control', style: 'flex: 0 0 auto;' }, [
					state6Text,
					E('label', { class: 'ex-switch', 'aria-label': _t('Ativar frequência 6 GHz') }, [
						band6Input,
						E('span', { class: 'ex-switch-slider' })
					])
				])
			]));
		}

		const rows=[
			hwWifiBanner,
			hwBandCount >= 2 ? splitEncToggleRow : null,
			unifiedEncRow,
			hwBandCount >= 2 ? splitEncRows : null,
			hwBandCount >= 2 ? bandBlock : null,
			hwBandCount >= 2 ? E('label',{class:'ex-show-password'},[split,E('span',{},[has6g ? _t('Separar nomes 2,4 GHz, 5 GHz e 6 GHz') : _t('Separar nomes 2,4 GHz e 5 GHz')])]) : null,
			unifiedRow,
			hwBandCount >= 2 ? splitRows : null
		].filter(Boolean);
		let guestDownInput=null, guestUpInput=null;
		if(isGuest){
			rows.push(E('div',{class:'ex-device-config-block'},[E('div',{class:'ex-device-config-heading'},[E('div',{},[E('strong',{},[_t('Rede visitante')]),E('small',{class:'ex-muted'},[_t('Liga ou desliga o SSID visitante sem apagar a configuração.')])]),E('div',{class:'ex-device-switch-control'},[E('strong',{class:'ex-device-switch-state'},[enabled.checked?_t('Ligada'):_t('Desligada')]),E('label',{class:'ex-switch'},[enabled,E('span',{class:'ex-switch-slider'})])])])]));
			const qosValues=values((this.currentData||{}).qos), qosGuest=qosValues.guest||{}, qosMain=qosValues.main||{};
			const curGuestDown=qosGuest.download_kbps||qosMain.guest_download_kbps||20000;
			const curGuestUp=qosGuest.upload_kbps||qosMain.guest_upload_kbps||20000;
			guestDownInput=E('input',{type:'number',class:'cbi-input-text',value:kbpsToMbpsInput(curGuestDown),placeholder:'20',min:'0',max:'2500',step:'1',style:'width:100%'});
			guestUpInput=E('input',{type:'number',class:'cbi-input-text',value:kbpsToMbpsInput(curGuestUp),placeholder:'20',min:'0',max:'2500',step:'1',style:'width:100%'});
			rows.push(E('div',{class:'ex-device-config-block'},[
				E('strong',{},[_t('Limite de velocidade')]),
				E('div',{class:'ex-grid ex-grid-2',style:'margin-top:8px;gap:10px;'},[
					E('label',{},[E('small',{class:'ex-muted'},[_t('Download (Mbps)')]),guestDownInput]),
					E('label',{},[E('small',{class:'ex-muted'},[_t('Upload (Mbps)')]),guestUpInput])
				]),
				E('small',{class:'ex-muted'},[_t('Limita a velocidade total compartilhada entre todos os visitantes. 0 = Ilimitado.')])
			]));
		}
		rows.push(passRow1);
		rows.push(passRow2);
		rows.push(showRow);

		const hiddenInput = E('input', { type: 'checkbox' });
		hiddenInput.checked = String(current.hidden || '0') === '1';

		const hiddenRow = E('div', { class: 'ex-device-config-block', style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,.06); border: 1px solid rgba(127,127,127,.12); margin-top: 10px;' }, [
			E('div', { class: 'ex-device-config-heading' }, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 2px;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 6px;' }, [
						E('strong', {}, [_t('Ocultar nome da rede (SSID Oculto)')]),
						hiddenInput.checked ? E('span', { class: 'ex-wifi-hidden-tag', style: 'font-size: 11px; padding: 1px 6px; background: rgba(239,68,68,0.15); color: #f87171; border-radius: 4px; font-weight: 700;' }, [_t('Oculta')]) : ''
					]),
					E('small', { class: 'ex-muted', style: 'font-size: 11.5px; line-height: 1.3;' }, [
						_t('Não transmite o nome do Wi‑Fi publicamente. Aparelhos já conectados continuam funcionando normalmente. Lâmpadas e tomadas inteligentes (IoT) podem falhar ao reconectar após falta de luz se a rede estiver oculta.')
					])
				]),
				E('div', { class: 'ex-device-switch-control', style: 'flex: 0 0 auto;' }, [
					E('strong', { class: 'ex-device-switch-state' }, [hiddenInput.checked ? _t('Oculta') : _t('Visível')]),
					E('label', { class: 'ex-switch', 'aria-label': _t('Ocultar nome da rede') }, [
						hiddenInput,
						E('span', { class: 'ex-switch-slider' })
					])
				])
			])
		]);
		hiddenInput.addEventListener('change', function() {
			const st = hiddenRow.querySelector('.ex-device-switch-state');
			if (st) st.textContent = hiddenInput.checked ? _t('Oculta') : _t('Visível');
			const tag = hiddenRow.querySelector('.ex-wifi-hidden-tag');
			if (tag) tag.style.display = hiddenInput.checked ? 'inline' : 'none';
		});
		rows.push(hiddenRow);
		if(current.kind === 'extra' || String(kind).indexOf('extra_') === 0 || (kind !== 'main' && kind !== 'guest')){
			const deleteBox = E('div', { class: 'ex-device-config-block', style: 'border:1px solid rgba(239,68,68,.3);background:rgba(239,68,68,.05);padding:12px;margin-top:14px;border-radius:12px;' });
			const deleteConfirmBox = E('div', { style: 'display:none;margin-top:10px;padding:12px;border-radius:10px;background:rgba(239,68,68,.14);border:1px solid rgba(239,68,68,.35);' });
			
			const btnDeleteInitial = E('button', { class: 'btn cbi-button cbi-button-reset', type: 'button', style: 'margin-top:4px;' }, [ _t('🗑️ Excluir esta rede Wi‑Fi') ]);
			const btnDeleteConfirm = E('button', { class: 'btn cbi-button cbi-button-reset', type: 'button', style: 'font-weight:750;' }, [ _t('Sim, excluir permanentemente') ]);
			const btnDeleteCancel = E('button', { class: 'btn cbi-button cbi-button-neutral', type: 'button', style: 'margin-left:8px;' }, [ _t('Não, cancelar') ]);

			btnDeleteInitial.addEventListener('click', function() {
				btnDeleteInitial.style.display = 'none';
				deleteConfirmBox.style.display = 'block';
			});

			btnDeleteCancel.addEventListener('click', function() {
				deleteConfirmBox.style.display = 'none';
				btnDeleteInitial.style.display = 'inline-block';
			});

			btnDeleteConfirm.addEventListener('click', L.bind(function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btnDeleteCancel.disabled = true;
				btn.textContent = _t('Excluindo rede…');
				const targetId = current.id || kind;
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-delete', targetId]).then(L.bind(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao excluir rede Wi-Fi'));
					ui.hideModal();
					reloadSoon(_t('Rede Wi‑Fi excluída com sucesso. Recarregando…'), 1200, false, true);
				}, this)).catch(function(e) {
					btn.disabled = false;
					btnDeleteCancel.disabled = false;
					btn.textContent = _t('Sim, excluir permanentemente');
					if (reloadAfterExpectedDisconnect(e, _t('Rede Wi‑Fi excluída. O rádio está reiniciando…'), 2000)) return;
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				});
			}, this));

			deleteConfirmBox.appendChild(E('p', { style: 'margin:0 0 10px;font-size:0.84rem;color:#fca5a5;line-height:1.4;' }, [
				_t('⚠️ Tem certeza que deseja excluir esta rede Wi‑Fi? Esta ação removerá o SSID do rádio e desconectará os aparelhos associados a ela.')
			]));
			deleteConfirmBox.appendChild(E('div', {}, [ btnDeleteConfirm, btnDeleteCancel ]));

			deleteBox.appendChild(E('strong', { style: 'color:#ef4444;' }, [_t('Zona de exclusão')]));
			deleteBox.appendChild(E('p', { class: 'ex-muted', style: 'margin:3px 0 6px;font-size:0.83rem;' }, [_t('Esta rede Wi‑Fi adicional pode ser removida se não for mais necessária.')]));
			deleteBox.appendChild(btnDeleteInitial);
			deleteBox.appendChild(deleteConfirmBox);
			rows.push(deleteBox);
		}
		rows.push(E('p',{class:'alert-message warning'},[_t('Ao salvar, o Wi‑Fi reiniciará e aparelhos dessa rede poderão precisar reconectar.')]));
		rows.push(E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
			const btn = ev.currentTarget;
			const b2 = band2Input.checked;
			const b5 = band5Input.checked;
			const b6 = band6Input ? band6Input.checked : false;
			if (!b2 && !b5 && !b6) {
				ui.addNotification(null, E('p', {}, [_t('Ao menos uma frequência deve permanecer ativa nesta rede Wi‑Fi.')]), 'danger');
				return;
			}
			const name=ssid.value.trim(), name2=ssid2.value.trim(), name5=ssid5.value.trim(), name6=(ssid6?ssid6.value.trim():''), pass=password.value, isSplit=split.checked, isSplitEnc=splitEnc.checked, enc=encSelect.value, enc2=encSelect2.value, enc5=encSelect5.value, enc6=(encSelect6?encSelect6.value:'sae');
			if (!isSplit) {
				if (!name || name.length > 32) {
					ui.addNotification(null, E('p', {}, [_t('O nome da rede precisa ter entre 1 e 32 caracteres.')]), 'danger');
					return;
				}
			} else {
				if (b2 && (!name2 || name2.length > 32)) {
					ui.addNotification(null, E('p', {}, [_t('O nome da rede 2,4 GHz precisa ter entre 1 e 32 caracteres.')]), 'danger');
					return;
				}
				if (b5 && (!name5 || name5.length > 32)) {
					ui.addNotification(null, E('p', {}, [_t('O nome da rede 5 GHz precisa ter entre 1 e 32 caracteres.')]), 'danger');
					return;
				}
				if (b6 && (!name6 || name6.length > 32)) {
					ui.addNotification(null, E('p', {}, [_t('O nome da rede 6 GHz precisa ter entre 1 e 32 caracteres.')]), 'danger');
					return;
				}
			}
			const anyEnc = !isSplitEnc ? (enc !== 'none') : ((b2 && enc2 !== 'none') || (b5 && enc5 !== 'none') || (has6g && b6 && enc6 !== 'none'));
			const hadKey = !!(current.key || current.key2 || current.key5 || current.key6);
			const wasOpen = String(current.sec || current.encryption || '').toLowerCase() === 'none' || !hadKey;
			if(anyEnc && (pass || password2.value || wasOpen)){
				if(pass.length<8||pass.length>63){ui.addNotification(null,E('p',{},[_t('A senha precisa ter entre 8 e 63 caracteres.')]),'danger');return;}
				if(pass!==password2.value){ui.addNotification(null,E('p',{},[_t('As duas senhas digitadas não são iguais.')]),'danger');return;}
			}
			btn.disabled = true;
			btn.textContent = _t('Salvando Wi‑Fi…');
			const args=['wifi-settings',kind,'split='+(isSplit?'1':'0'),'ssid='+name,'ssid2='+(isSplit?name2:name),'ssid5='+(isSplit?name5:name),'encryption='+enc,'split_enc='+(isSplitEnc?'1':'0'),'encryption2='+(isSplitEnc?enc2:enc),'encryption5='+(isSplitEnc?enc5:enc),'enabled='+(isGuest?(enabled.checked?'1':'0'):'keep'),'hidden='+(hiddenInput.checked?'1':'0'),'enable_2g='+(has2gHw?(b2?'1':'0'):'keep'),'enable_5g='+(has5gHw?(b5?'1':'0'):'keep')];
			if (has6g) {
				args.push('enable_6g=' + (b6 ? '1' : '0'));
				args.push('ssid6=' + (isSplit ? name6 : name));
				args.push('encryption6=' + (isSplitEnc ? enc6 : enc));
			}
			if(pass)args.push('password='+pass);
			if(isGuest&&guestDownInput&&guestUpInput){
				const gDown=mbpsToKbps(guestDownInput.value)||'0', gUp=mbpsToKbps(guestUpInput.value)||'0';
				args.push('guest_download='+gDown, 'guest_upload='+gUp);
			}
			return fs.exec('/usr/sbin/equipe-dashboard-control',args).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao salvar Wi‑Fi'));ui.hideModal();reloadSoon(_t('Configuração do Wi‑Fi salva. Recarregando após reiniciar o rádio…'),1500,false,true);}).catch(function(e){btn.disabled = false; btn.textContent = _t('Salvar Wi‑Fi'); const msg=String(e&&e.message||e||'');if(reloadAfterExpectedDisconnect(msg,_t('Wi‑Fi reiniciando. Se a alteração foi aplicada, reconecte na rede nova e recarregue o painel…'),2000))return;ui.addNotification(null,E('p',{},[msg]),'danger');});
		},this)},[_t('Salvar Wi‑Fi')])]));
		ui.showModal((isGuest?_t('Editar rede visitante'):_t('Editar rede principal')),rows);
		if (window.innerWidth > 854 && !(window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) ssid.focus();
		if(isGuest){enabled.addEventListener('change',function(){const st=enabled.closest('.ex-device-config-block').querySelector('.ex-device-switch-state');if(st)st.textContent=enabled.checked?_t('Ligada'):_t('Desligada');});}
	},
	showManualChannelsModal: function() {
		const cur = this.currentWifiChannels();
		const wConf = wifiConfig(this.currentData && this.currentData.wireless || {});
		const has2gHw = wConf.has2g !== false;
		const has5gHw = !!wConf.has5g;
		const radioCountry = String((wConf.r5g && wConf.r5g.country) || (wConf.r2g && wConf.r2g.country) || (wConf.r0 && wConf.r0.country) || '00').toUpperCase();
		const allowCh1213 = ['US', 'CA', 'MX', 'TW'].indexOf(radioCountry) === -1 || cur.two === '12' || cur.two === '13';
		const unii3Countries = ['BR', 'US', 'CA', 'AU', 'MX', 'AR', 'CL', 'CO', 'PE', 'NZ', 'TW', 'IN', 'SG', 'PA'];
		const allowUnii3 = unii3Countries.indexOf(radioCountry) >= 0 || Number(cur.five) >= 149;
		const ch2Opts = [
			E('option', { value: 'auto' }, [_t('Automático Inteligente (1, 6 ou 11)')]),
			E('option', { value: '1' }, [_t('Canal 1 (2412 MHz — Recomendado / Sem sobreposição)')]),
			E('option', { value: '2' }, [_t('Canal 2 (2417 MHz — Sobreposição com canais 1 e 6)')]),
			E('option', { value: '3' }, [_t('Canal 3 (2422 MHz — Sobreposição com canais 1 e 6)')]),
			E('option', { value: '4' }, [_t('Canal 4 (2427 MHz — Sobreposição com canais 1 e 6)')]),
			E('option', { value: '5' }, [_t('Canal 5 (2432 MHz — Sobreposição com canais 1 e 6)')]),
			E('option', { value: '6' }, [_t('Canal 6 (2437 MHz — Recomendado / Sem sobreposição)')]),
			E('option', { value: '7' }, [_t('Canal 7 (2442 MHz — Sobreposição com canais 6 e 11)')]),
			E('option', { value: '8' }, [_t('Canal 8 (2447 MHz — Sobreposição com canais 6 e 11)')]),
			E('option', { value: '9' }, [_t('Canal 9 (2452 MHz — Sobreposição com canais 6 e 11)')]),
			E('option', { value: '10' }, [_t('Canal 10 (2457 MHz — Sobreposição com canais 6 e 11)')]),
			E('option', { value: '11' }, [_t('Canal 11 (2462 MHz — Recomendado / Sem sobreposição)')])
		];
		if (allowCh1213) {
			ch2Opts.push(E('option', { value: '12' }, [_t('Canal 12 (2467 MHz — Regulatório EU/BR / Sobreposição com 11)')]));
			ch2Opts.push(E('option', { value: '13' }, [_t('Canal 13 (2472 MHz — Regulatório EU/BR / Evite para IoT US)')]));
		}
		const ch2Select = E('select', { class: 'cbi-input-select', style: 'width:100%' }, ch2Opts);
		ch2Select.value = cur.two || 'auto';

		const ch2Note = E('div', { class: 'alert-message info', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const updateCh2Note = function() {
			const v = ch2Select.value;
			if (v === '1' || v === '6' || v === '11') {
				ch2Note.className = 'alert-message success';
				ch2Note.textContent = _t('✅ Canal 100% limpo de sobreposição: padrão ouro da indústria para estabilidade de IoT (lâmpadas, tomadas, câmeras) e celulares.');
				ch2Note.style.display = 'block';
			} else if (v === 'auto') {
				ch2Note.className = 'alert-message success';
				ch2Note.textContent = _t('✅ Modo Auto Inteligente: o roteador avaliará o espectro e operará estritamente nos canais 1, 6 ou 11 para eliminar sobreposições de vizinhos.');
				ch2Note.style.display = 'block';
			} else {
				ch2Note.className = 'alert-message warning';
				ch2Note.textContent = _t('⚠️ Canal com sobreposição espectral: causa interferência adjacente (ACI) com vizinhos, aumentando perda de pacotes em dispositivos fracos. Prefira 1, 6 ou 11.');
				ch2Note.style.display = 'block';
			}
		};
		ch2Select.addEventListener('change', updateCh2Note);
		updateCh2Note();

		const has160Support = !!(this.capabilities && this.capabilities.hardware && this.capabilities.hardware.wifi_160_supported);
		const unii1Label = has160Support
			? _t('UNII-1 — Livre de DFS / Recomendado (Suporta 80/160 MHz)')
			: _t('UNII-1 — Livre de DFS / Recomendado (Até 80 MHz)');
		const ch36Desc = has160Support
			? _t('Canal 36 (5180 MHz — Recomendado / Âncora 160 MHz / Sem DFS)')
			: _t('Canal 36 (5180 MHz — Recomendado / Sem DFS / Até 80 MHz)');
		const ch40Desc = has160Support
			? _t('Canal 40 (5200 MHz — Seguro / Compatível com 160 MHz)')
			: _t('Canal 40 (5200 MHz — Seguro / Sem DFS / Até 80 MHz)');
		const ch44Desc = has160Support
			? _t('Canal 44 (5220 MHz — Seguro / Compatível com 160 MHz)')
			: _t('Canal 44 (5220 MHz — Seguro / Sem DFS / Até 80 MHz)');
		const ch48Desc = has160Support
			? _t('Canal 48 (5240 MHz — Seguro / Compatível com 160 MHz)')
			: _t('Canal 48 (5240 MHz — Seguro / Sem DFS / Até 80 MHz)');

		const ch5Groups = [
			E('option', { value: 'auto' }, [_t('Automático Inteligente (Sem DFS / Inicialização imediata)')]),
			E('optgroup', { label: unii1Label }, [
				E('option', { value: '36' }, [ch36Desc]),
				E('option', { value: '40' }, [ch40Desc]),
				E('option', { value: '44' }, [ch44Desc]),
				E('option', { value: '48' }, [ch48Desc])
			])
		];
		if (allowUnii3) {
			ch5Groups.push(E('optgroup', { label: _t('UNII-3 — Livre de DFS & Alta Potência TX (Máx 80 MHz)') }, [
				E('option', { value: '149' }, [_t('Canal 149 (5745 MHz — Recomendado / Maior Potência / Sem DFS)')]),
				E('option', { value: '153' }, [_t('Canal 153 (5765 MHz — Alta Potência / Sem DFS)')]),
				E('option', { value: '157' }, [_t('Canal 157 (5785 MHz — Alta Potência / Sem DFS)')]),
				E('option', { value: '161' }, [_t('Canal 161 (5805 MHz — Alta Potência / Sem DFS)')]),
				E('option', { value: '165' }, [_t('Canal 165 (5825 MHz — Alta Potência / Somente 20 MHz)')])
			]));
		}
		ch5Groups.push(
			E('optgroup', { label: _t('Canais DFS — Espectro Limpo (Espera CAC de 60s)') }, [
				E('option', { value: '52' }, [has160Support ? _t('Canal 52 (5260 MHz — DFS Bloco 2A / Extensão 160 MHz)') : _t('Canal 52 (5260 MHz — DFS Bloco 2A)')]),
				E('option', { value: '56' }, [_t('Canal 56 (5280 MHz — DFS Bloco 2A)')]),
				E('option', { value: '60' }, [_t('Canal 60 (5300 MHz — DFS Bloco 2A)')]),
				E('option', { value: '64' }, [_t('Canal 64 (5320 MHz — DFS Bloco 2A)')]),
				E('option', { value: '100' }, [_t('Canal 100 (5500 MHz — DFS Espectro Limpo)')]),
				E('option', { value: '104' }, [_t('Canal 104 (5520 MHz — DFS Espectro Limpo)')]),
				E('option', { value: '108' }, [_t('Canal 108 (5540 MHz — DFS Espectro Limpo)')]),
				E('option', { value: '112' }, [_t('Canal 112 (5560 MHz — DFS Espectro Limpo)')]),
				E('option', { value: '116' }, [_t('Canal 116 (5580 MHz — DFS Espectro Limpo)')]),
				E('option', { value: '132' }, [_t('Canal 132 (5660 MHz — DFS Espectro Limpo / Máx 80 MHz)')]),
				E('option', { value: '136' }, [_t('Canal 136 (5680 MHz — DFS Espectro Limpo / Máx 80 MHz)')]),
				E('option', { value: '140' }, [_t('Canal 140 (5700 MHz — DFS Espectro Limpo / Máx 80 MHz)')]),
				E('option', { value: '144' }, [_t('Canal 144 (5720 MHz — DFS Espectro Limpo / Máx 80 MHz)')])
			]),
			E('optgroup', { label: _t('⚠️ TDWR — Radares Meteorológicos (EVITAR / 10 Minutos de Espera)') }, [
				E('option', { value: '120' }, [_t('Canal 120 (5600 MHz — ⚠️ Radar TDWR / Espera obrigatória de 10 min)')]),
				E('option', { value: '124' }, [_t('Canal 124 (5620 MHz — ⚠️ Radar TDWR / Espera obrigatória de 10 min)')]),
				E('option', { value: '128' }, [_t('Canal 128 (5640 MHz — ⚠️ Radar TDWR / Espera obrigatória de 10 min)')])
			])
		);
		const ch5Select = E('select', { class: 'cbi-input-select', style: 'width:100%' }, ch5Groups);
		ch5Select.value = cur.five || 'auto';
		// WIF-27 / B8: filtrar canais dinamicamente com callFreqList real + pool PSC regulatorio (6 GHz)
		const topo = (typeof wifiTopology === 'function') ? wifiTopology(this.currentData && this.currentData.wirelessStatus, this.currentData && this.currentData.wireless) : {};
		const applyOptWhitelist = function(sel, allowedMap, curVal) {
			Array.prototype.forEach.call(sel.querySelectorAll('option'), function(opt) {
				if (opt.value === 'auto' || opt.value === String(curVal)) { opt.disabled = false; return; }
				opt.disabled = !allowedMap[opt.value];
			});
		};
		const filterSelectByFreqList = function(sel, devName, curVal, regPool) {
			const regMap = {};
			if (Array.isArray(regPool) && regPool.length) {
				regPool.forEach(function(c) { regMap[String(c)] = true; });
				applyOptWhitelist(sel, regMap, curVal);
			}
			if (typeof callFreqList !== 'function' || !devName) return;
			safe(callFreqList(devName), { results: [] }).then(function(res) {
				const items = (res && Array.isArray(res.results)) ? res.results : [];
				const allowed = {};
				items.forEach(function(it) {
					if (!it || !it.channel || it.restricted) return;
					const ch = String(it.channel);
					if (!regPool || regMap[ch]) allowed[ch] = true;
				});
				if (Object.keys(allowed).length) applyOptWhitelist(sel, allowed, curVal);
			});
		};
		if (has2gHw) filterSelectByFreqList(ch2Select, topo.scan2 || wConf.dev2g, cur.two);
		if (has5gHw) filterSelectByFreqList(ch5Select, topo.scan5 || wConf.dev5g, cur.five);

		const radio5Obj = wConf.r5g || wConf.r1 || {};
		const is160Mode = String(radio5Obj.htmode || '').indexOf('160') >= 0;
		const ch5Note = E('div', { class: 'alert-message info', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
		const updateCh5Note = function() {
			const num = Number(ch5Select.value);
			if (ch5Select.value === 'auto') {
				ch5Note.className = 'alert-message success';
				ch5Note.textContent = _t('✅ Modo Auto Inteligente: o roteador selecionará dinamicamente o melhor canal nas faixas UNII-1 e UNII-3, evitando completamente radares DFS (zero espera de CAC, sem quedas e total compatibilidade com Smart TVs e consoles).');
				ch5Note.style.display = 'block';
			} else if (num === 120 || num === 124 || num === 128) {
				ch5Note.className = 'alert-message danger';
				ch5Note.textContent = _t('⚠️ ALERTA TDWR: Os canais 120 a 128 são reservados para radares meteorológicos Doppler. Por exigência regulatória estrita da Anatel, o roteador deve aguardar 10 MINUTOS (600s) de silêncio absoluto (CAC) antes de ativar o Wi-Fi. Evite estes canais para não ficar sem rede 5 GHz após reinicializações!');
				ch5Note.style.display = 'block';
			} else if (is160Mode && num >= 132) {
				ch5Note.className = 'alert-message warning';
				ch5Note.textContent = _t('ℹ️ O canal %s opera em no máximo 80 MHz. A largura do 5 GHz será ajustada automaticamente para 80 MHz ao salvar para garantir estabilidade.').replace('%s', ch5Select.value);
				ch5Note.style.display = 'block';
			} else if ([52, 56, 60, 64, 100, 104, 108, 112, 116, 132, 136, 140, 144].indexOf(num) >= 0) {
				ch5Note.className = 'alert-message info';
				ch5Note.textContent = _t('ℹ️ Canal DFS: Ao reiniciar ou aplicar, o roteador realiza 60 segundos de escuta inicial silenciosa (CAC) para checagem de radar antes de transmitir.');
				ch5Note.style.display = 'block';
			} else if ([36, 40, 44, 48].indexOf(num) >= 0) {
				ch5Note.className = 'alert-message success';
				ch5Note.textContent = (num === 44)
					? (has160Support
						? _t('✅ Faixa UNII-1 (Canal 44): 100% livre de DFS/radar (CAC = 0s), canal social Apple AWDL (awdl0) na Europa/ETSI (e alternativa limpa em FCC/BR) e compatível com 80/160 MHz.')
						: _t('✅ Faixa UNII-1 (Canal 44): 100% livre de DFS/radar (CAC = 0s), canal social Apple AWDL (awdl0) na Europa/ETSI (e alternativa limpa em FCC/BR) com estabilidade máxima em 80 MHz.'))
					: (has160Support
						? _t('✅ Faixa UNII-1: 100% livre de DFS/radar (CAC = 0s, inicialização instantânea). Recomendado como âncora para 160 MHz.')
						: _t('✅ Faixa UNII-1: 100% livre de DFS/radar (CAC = 0s, inicialização instantânea). Recomendado para máxima estabilidade em 80 MHz.'));
				ch5Note.style.display = 'block';
			} else if ([149, 153, 157, 161, 165].indexOf(num) >= 0) {
				ch5Note.className = 'alert-message success';
				ch5Note.textContent = _t('✅ Faixa UNII-3: 100% livre de DFS, permite potências de transmissão maiores (até 1W / 30 dBm) e opera na faixa nativa do protocolo awdl0 da Apple em regiões FCC/BR (Canal 149; em países ETSI/Europa, prefira o Canal 44), reduzindo saltos de canal no MacBook. Opera em até 80 MHz.');
				ch5Note.style.display = 'block';
			} else {
				ch5Note.style.display = 'none';
			}
		};
		ch5Select.addEventListener('change', updateCh5Note);
		updateCh5Note();

		const ch5HelpText = has160Support
			? _t('Canais 36-48 e 149-165 não usam DFS (sem pausas por radar). Canais 36-48 e 100-128 suportam 160 MHz; canais 149-165 operam em até 80 MHz.')
			: _t('Canais 36-48 e 149-165 não usam DFS (sem pausas por radar). Este hardware opera com canais de até 80 MHz (VHT80) para máxima estabilidade.');

		const macbookAwdlTip = E('div', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 11.5px; line-height: 1.45; display: none;' }, [
			E('div', { style: 'width: 100%;' }, [
				E('strong', {}, [_t('🍎 Linha Apple MacBook (M1/M2/M3/M4/M5) — Canais 44 / 149 vs 160 MHz (awdl0): ')]),
				_t('No macOS, a interface oculta '),
				E('code', {}, ['awdl0']),
				_t(' sincroniza no '),
				E('strong', {}, [_t('Canal 44 (países ETSI/Europa) ou Canal 44 / 149 (FCC/BR)')]),
				_t(' (mesmo desligando o AirDrop no Finder). Fora do canal social da região, o MacBook salta periodicamente para o canal do awdl0 (~60 ms a cada 0,5s), podendo limitar o Download em ~350–400 Mbps. '),
				E('br'),
				'• ',
				E('strong', {}, [allowUnii3 ? _t('Canal 44 ou 149 (80 MHz — FCC/BR):') : _t('Canal 44 (80 MHz — ETSI/Europa):')]),
				_t(' Alinha com o '),
				E('code', {}, ['awdl0']),
				_t(', zera os saltos de 500 ms (ping ~2.6 ms) e entrega ~660–740 Mbps mantendo AirDrop/Handoff ativos. '),
				E('br'),
				'• ',
				E('strong', {}, [_t('Canais 36–64 / 100–128 (160 MHz):')]),
				_t(' Para atingir ~840+ Mbps no MacBook em 160 MHz, prefira o Canal 44 (dentro da faixa UNII-1) ou execute '),
				E('code', {}, ['sudo ifconfig awdl0 down']),
				_t(' no Terminal do Mac. Desligar o '),
				E('code', {}, ['awdl0']),
				_t(' pausa temporariamente AirDrop, Copiar/Colar Universal com iPhone, Espelhamento do iPhone, Handoff e Sidecar (para religar: '),
				E('code', {}, ['sudo ifconfig awdl0 up']),
				').'
			])
		]);
		const syncMacbookAwdlTip = function() {
			const num = Number(ch5Select.value);
			const active160 = is160Mode && (ch5Select.value === 'auto' || (num > 0 && num < 132));
			macbookAwdlTip.style.display = active160 ? 'block' : 'none';
		};
		ch5Select.addEventListener('change', syncMacbookAwdlTip);
		syncMacbookAwdlTip();

		const isEcoHw = this.isEconomicHardware ? this.isEconomicHardware(this.currentData) : false;
		const ecoWifiTip = isEcoHw ? E('div', { class: 'alert-message info', style: 'margin-top: 6px; font-size: 11.5px; line-height: 1.4;' }, [
			E('strong', {}, [_t('💡 Dica para CPU de 1 Núcleo / MIPS: ')]),
			_t('Em 2,4 GHz, manter a largura em 20 MHz (HT20) evita colisões de canal de 40 MHz que sobrecarregam a CPU com erros de CRC.')
		]) : '';

		const has6gHw = !!(wConf.has6g || (this.capabilities && this.capabilities.hardware && (this.capabilities.hardware.wifi_6g_supported || (this.capabilities.hardware.wifi && this.capabilities.hardware.wifi_6g))));
		let ch6Select = null;
		let ch6Note = null;
		let ch6Block = '';
		if (has6gHw) {
			ch6Select = E('select', { class: 'cbi-input-select', style: 'width:100%' }, [
				E('option', { value: 'auto' }, [_t('Automático Inteligente (Canal PSC 37 — Âncora 320/160 MHz)')]),
				E('optgroup', { label: _t('Canais PSC — Anatel UNII-5 (5925–6425 MHz — Padrão Brasil / Sem Radar)') }, [
					E('option', { value: '37' }, [_t('Canal 37 (6135 MHz — Padrão Ouro / Centro 1º Bloco 320 MHz / PSC)')]),
					E('option', { value: '5' }, [_t('Canal 5 (5975 MHz — PSC / UNII-5)')]),
					E('option', { value: '21' }, [_t('Canal 21 (6055 MHz — PSC / UNII-5)')]),
					E('option', { value: '53' }, [_t('Canal 53 (6215 MHz — PSC / UNII-5)')]),
					E('option', { value: '69' }, [_t('Canal 69 (6295 MHz — PSC / UNII-5)')]),
					E('option', { value: '85' }, [_t('Canal 85 (6375 MHz — PSC / UNII-5)')])
				]),
				E('optgroup', { label: _t('Canais PSC — UNII-6 / UNII-7 / UNII-8 (Internacional / FCC)') }, [
					E('option', { value: '101' }, [_t('Canal 101 (6455 MHz — PSC / UNII-6)')]),
					E('option', { value: '117' }, [_t('Canal 117 (6535 MHz — PSC / UNII-7)')]),
					E('option', { value: '133' }, [_t('Canal 133 (6615 MHz — PSC / UNII-7)')]),
					E('option', { value: '149' }, [_t('Canal 149 (6695 MHz — PSC / UNII-7)')]),
					E('option', { value: '165' }, [_t('Canal 165 (6775 MHz — PSC / UNII-7)')]),
					E('option', { value: '181' }, [_t('Canal 181 (6855 MHz — PSC / UNII-7)')]),
					E('option', { value: '197' }, [_t('Canal 197 (6935 MHz — PSC / UNII-8)')]),
					E('option', { value: '213' }, [_t('Canal 213 (7015 MHz — PSC / UNII-8)')]),
					E('option', { value: '229' }, [_t('Canal 229 (7095 MHz — PSC / UNII-8)')])
				])
			]);
			ch6Select.value = cur.six || 'auto';
			const reg6Cc = String((wConf.r6g && wConf.r6g.country) || (wConf.r5g && wConf.r5g.country) || (wConf.r2g && wConf.r2g.country) || '00').toUpperCase();
			filterSelectByFreqList(ch6Select, topo.scan6 || topo.survey6 || wConf.dev6g, cur.six, wifi6gPscPool(reg6Cc));

			ch6Note = E('div', { class: 'alert-message info', style: 'margin-top: 6px; font-size: 11.5px; display: none;' });
			const updateCh6Note = function() {
				const v = ch6Select.value;
				if (v === '37' || v === 'auto') {
					ch6Note.className = 'alert-message success';
					ch6Note.textContent = _t('✅ Canal PSC 37 (Padrão Ouro): Centro exato do 1º bloco de 320 MHz (320-1) e 160 MHz na faixa UNII-5 Anatel. Dispositivos Apple (iPhone 15 Pro/16/16 Pro, Macs M-series) e Android descobrem a rede imediatamente através de quadros FILS Discovery (20 ms) e RNR nos 2,4/5 GHz.');
					ch6Note.style.display = 'block';
				} else if ([5, 21, 53, 69, 85].indexOf(Number(v)) >= 0) {
					ch6Note.className = 'alert-message success';
					ch6Note.textContent = _t('✅ Canal PSC Homologado (Anatel UNII-5): Canal de varredura preferencial com transmissão periódica de Reduced Neighbor Report (RNR) nas outras frequências para rápida associação sem consumo de bateria.');
					ch6Note.style.display = 'block';
				} else {
					ch6Note.className = 'alert-message info';
					ch6Note.textContent = _t('ℹ️ Faixas UNII-6 a UNII-8 (Canais 97–233): Disponíveis em regulamentações internacionais (FCC). Se os seus aparelhos foram homologados fora do Brasil ou suportam espectro estendido, funcionarão normalmente.');
					ch6Note.style.display = 'block';
				}
			};
			ch6Select.addEventListener('change', updateCh6Note);
			updateCh6Note();

			ch6Block = E('label', { class: 'ex-device-config-block' }, [
				E('strong', {}, [_t('Canal 6 GHz (Wi-Fi 6E / Wi-Fi 7)')]),
				ch6Select,
				ch6Note,
				E('small', { class: 'ex-muted' }, [
					_t('A banda de 6 GHz opera com canais PSC (Preferred Scanning Channels) a cada 80 MHz para descoberta instantânea sem varredura lenta. WPA3-SAE obrigatório.')
				])
			]);
		}

		const rows = [];
		if (has2gHw) {
			rows.push(E('label', { class: 'ex-device-config-block' }, [
				E('strong', {}, [_t('Canal 2,4 GHz')]),
				ch2Select,
				ch2Note,
				ecoWifiTip,
				E('small', { class: 'ex-muted' }, [_t('Canais 1, 6 e 11 são os únicos sem sobreposição no 2,4 GHz. O ARK aplica supressão anti-11b e BSS Coloring para estabilidade de IoT e celulares.')])
			]));
		}
		if (has5gHw) {
			rows.push(E('label', { class: 'ex-device-config-block' }, [
				E('strong', {}, [_t('Canal 5 GHz')]),
				ch5Select,
				ch5Note,
				macbookAwdlTip,
				E('small', { class: 'ex-muted' }, [ch5HelpText])
			]));
		}
		if (has6gHw && ch6Block) {
			rows.push(ch6Block);
		}
		rows.push(E('p', { class: 'alert-message warning' }, [_t('Ao aplicar, os rádios Wi‑Fi reiniciarão no novo canal selecionado.')]));
		rows.push(E('div', { class: 'right' }, [
			E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
			' ',
			E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('Aplicando canais…');
				const cmdArgs = ['channels', 'set', has2gHw ? ch2Select.value : '', has5gHw ? ch5Select.value : ''];
				if (has6gHw && ch6Select) {
					cmdArgs.push(ch6Select.value);
				}
				return fs.exec('/usr/sbin/equipe-dashboard-control', cmdArgs).then(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao aplicar os canais'));
					ui.hideModal();
					reloadSoon(_t('Novos canais Wi-Fi aplicados. Recarregando…'), 1500);
				}).catch(function(e) {
					btn.disabled = false;
					btn.textContent = _t('Aplicar canais');
					ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
				});
			}, this) }, [_t('Aplicar canais')])
		]));
		ui.showModal(_t('Escolher canais Wi‑Fi manualmente'), rows);
	},
	analyzeChannels: function(button) {
		const apply=document.getElementById('ex-apply-channels'); button.disabled=true; if(apply)apply.disabled=true; button.textContent=_t('Analisando…'); text('ex-scan-result',_t('O Wi‑Fi permanece ativo durante a análise.'));
		const topology=(this.currentData&&this.currentData.wifiTopology)||wifiTopology(this.currentData&&this.currentData.wirelessStatus,this.currentData&&this.currentData.wireless);
		const wCfgScan = wifiConfig(this.currentData && this.currentData.wireless || {});
		const has2gHw = wCfgScan.has2g !== false, has5gHw = !!wCfgScan.has5g, has6gHw = !!wCfgScan.has6g;
		const scan6Dev = has6gHw ? (topology.scan6 || topology.survey6 || wCfgScan.dev6g || '') : '';
		return Promise.all([
			has2gHw ? safe(callScan(topology.scan2),{results:[]}) : Promise.resolve({results:[]}),
			has5gHw ? safe(callScan(topology.scan5),{results:[]}) : Promise.resolve({results:[]}),
			has2gHw ? safe(callFreqList(topology.scan2),{results:[]}) : Promise.resolve({results:[]}),
			has5gHw ? safe(callFreqList(topology.scan5),{results:[]}) : Promise.resolve({results:[]}),
			(has6gHw && scan6Dev) ? safe(callScan(scan6Dev),{results:[]}) : Promise.resolve({results:[]}),
			(has6gHw && scan6Dev) ? safe(callFreqList(scan6Dev),{results:[]}) : Promise.resolve({results:[]}),
			(has6gHw && scan6Dev && typeof callSurvey === 'function') ? safe(callSurvey(scan6Dev),{results:[]}) : Promise.resolve((this.currentData && this.currentData.survey6) || {results:[]})
		]).then(L.bind(function(r){
			const a=r[0].results||[], b=r[1].results||[], c6=r[4].results||[];
			const u2=surveyExtUtilMap(this.currentData&&this.currentData.survey2), u5=surveyExtUtilMap(this.currentData&&this.currentData.survey5);
			const u6=surveyExtUtilMap((r[6]&&r[6].results&&r[6].results.length)?r[6]:(this.currentData&&this.currentData.survey6));
			const score2={1:0,6:0,11:0};
			a.forEach(function(n){[1,6,11].forEach(function(c){const d=Math.abs((Number(n.channel)||0)-c);if(d<5)score2[c]+=(5-d)*Math.pow(10,((Number(n.signal)||-100)+100)/20);});});
			[1,6,11].forEach(function(c){if(u2[c])score2[c]+=25*u2[c].uExt+u2[c].noisePen;});
			const allowed2=(r[2].results||[]).filter(function(x){return !x.restricted&&[1,6,11].indexOf(Number(x.channel))>=0;}).map(function(x){return String(x.channel);}); Object.keys(score2).forEach(function(c){if(allowed2.length&&allowed2.indexOf(c)<0)delete score2[c];});
			const wConf = wifiConfig(this.currentData && this.currentData.wireless || {});
			const radio5Obj = wConf.r5g || wConf.r1 || {}, radio6Obj = wConf.r6g || wConf.r2 || {};
			const is160Mode = String(radio5Obj.htmode || '').indexOf('160') >= 0;
			const allowed5Pool = is160Mode ? [36,40,44,48] : [36,40,44,48,149,153,157,161];
			let candidates=(r[3].results||[]).filter(function(x){return !x.restricted&&allowed5Pool.indexOf(Number(x.channel))>=0;}).map(function(x){return Number(x.channel);}); if(has5gHw && !candidates.length)candidates=[36,40,44,48];
			const score5={}; candidates.forEach(function(c){score5[c]=u5[c]?(25*u5[c].uExt+u5[c].noisePen):0;}); b.forEach(function(n){candidates.forEach(function(c){if(Math.abs((Number(n.channel)||0)-c)<=12)score5[c]+=Math.pow(10,((Number(n.signal)||-100)+100)/20);});});
			const psc6 = wifi6gPscPool(String(radio6Obj.country || radio5Obj.country || (wConf.r2g && wConf.r2g.country) || '00').toUpperCase());
			let cand6 = (r[5].results||[]).filter(function(x){return x && !x.restricted && psc6.indexOf(Number(x.channel))>=0;}).map(function(x){return Number(x.channel);});
			if (has6gHw && !cand6.length) cand6 = psc6.slice();
			const score6={};
			cand6.forEach(function(c){
				let iLin = 0;
				const blkC = Math.floor((c - 1) / 16);
				c6.forEach(function(n){const nCh=Number(n.channel)||0;if(nCh>0&&Math.floor((nCh-1)/16)===blkC)iLin+=Math.pow(10,((Number(n.signal)||-100)+100)/10);});
				score6[c] = (10 * Math.log10(1 + iLin)) + (u6[c] ? (25 * u6[c].uExt + u6[c].noisePen) : 0);
			});
			const best2 = has2gHw ? (Object.keys(score2).sort(function(x,y){return score2[x]-score2[y];})[0]||'1') : '';
			const best5 = has5gHw ? (candidates.sort(function(x,y){return score5[x]-score5[y];})[0]||'36') : '';
			const best6 = has6gHw ? (cand6.sort(function(x,y){return (score6[x]-score6[y]) || (x===37?-1:(y===37?1:x-y));})[0]||'37') : '';
			const current=this.currentWifiChannels();
			const already=(!has2gHw || current.two===String(best2)) && (!has5gHw || current.five===String(best5)) && (!has6gHw || current.six===String(best6));
			this.recommendedChannels={two:String(best2),five:String(best5),six:String(best6),alreadyApplied:already};
			let scanMsg = '';
			if (has2gHw && has5gHw) {
				scanMsg = _t('Encontradas %s redes em 2,4 GHz e %s em 5 GHz. Sugestão: canal %s no 2,4 GHz e %s no 5 GHz. ')
					.replace('%s', a.length).replace('%s', b.length).replace('%s', best2).replace('%s', best5);
			} else if (has2gHw) {
				scanMsg = _t('Encontradas %s redes em 2,4 GHz. Sugestão: canal %s no 2,4 GHz. ')
					.replace('%s', a.length).replace('%s', best2);
			} else if (has5gHw) {
				scanMsg = _t('Encontradas %s redes em 5 GHz. Sugestão: canal %s no 5 GHz. ')
					.replace('%s', b.length).replace('%s', best5);
			}
			if (has6gHw) scanMsg += _t('6 GHz: %s redes encontradas, sugestão canal PSC %s. ').replace('%s', c6.length).replace('%s', best6);
			text('ex-scan-result', scanMsg + (already ? _t('Esses canais já estão em uso; nenhuma alteração é necessária.') : _t('Nenhuma alteração foi feita.')));
			const btnLabel = [has2gHw?best2:'', has5gHw?best5:'', has6gHw?best6:''].filter(Boolean).join(' / ');
			if(apply){apply.disabled=already;apply.textContent=already?_t('Sugestão já aplicada'):_t('Aplicar sugestão: %s').replace('%s', btnLabel);}
		},this)).catch(function(e){text('ex-scan-result',_t('Não foi possível concluir: %s').replace('%s', _t(e.message)));}).finally(function(){button.disabled=false;button.textContent=_t('Analisar canais agora');});
	},
	toggleAutoChannels: function(toggle) {
		const w=wifiConfig(this.currentData.wireless), r2=w.r2g||w.r0||{}, r5=w.r5g||w.r1||{}, r6=w.r6g||w.r2||{};
		const isAuto=(!w.has2g || String(r2.channel||'auto')==='auto')&&(!w.has5g || String(r5.channel||'auto')==='auto')&&(!w.has6g || String(r6.channel||'auto')==='auto');
		toggle.checked=isAuto;
		if(isAuto){
			if(!this.recommendedChannels){ui.addNotification(null,E('p',{},[_t('Para desligar o automático, analise os canais primeiro. Depois, desligue esta chave ou use “Aplicar sugestão”.')]));return;}
			this.changeChannels('fixed');
		}else this.changeChannels('auto');
	},
	changeChannels: function(mode) {
		const suggested=this.recommendedChannels, fixed=mode==='fixed', w=wifiConfig(this.currentData && this.currentData.wireless || {});
		const has2gHw = w.has2g !== false, has5gHw = !!w.has5g, has6gHw = !!w.has6g;
		if(fixed&&!suggested){ui.addNotification(null,E('p',{},[_t('Execute a análise de canais antes de aplicar uma sugestão.')]));return;}
		if(fixed&&suggested.alreadyApplied){ui.addNotification(null,E('p',{},[_t('Os canais sugeridos já estão aplicados. Nenhuma alteração foi feita.')]));return;}
		let fixedDesc = '';
		if (fixed) {
			if (has2gHw && has5gHw) fixedDesc = _t('Fixar canal %s no 2,4 GHz e %s no 5 GHz?').replace('%s', suggested.two).replace('%s', suggested.five);
			else if (has2gHw) fixedDesc = _t('Fixar canal %s no 2,4 GHz?').replace('%s', suggested.two);
			else fixedDesc = _t('Fixar canal %s no 5 GHz?').replace('%s', suggested.five);
			if (has6gHw && suggested.six) fixedDesc = fixedDesc.replace(/\?$/, '') + _t(' e PSC %s no 6 GHz?').replace('%s', suggested.six);
		}
		const autoDesc = (has2gHw && has5gHw)
			? _t('Ativar o Modo Auto Inteligente nas duas bandas? O roteador selecionará os melhores canais limpos (1, 6 ou 11 no 2,4 GHz, faixas livres de radares DFS no 5 GHz e Canal PSC 37 no 6 GHz se disponível, para máxima compatibilidade e sem quedas).')
			: (has2gHw
				? _t('Ativar o Modo Auto Inteligente no 2,4 GHz? O roteador selecionará o melhor canal limpo (1, 6 ou 11) sem sobreposição.')
				: _t('Ativar o Modo Auto Inteligente no 5 GHz? O roteador selecionará os melhores canais limpos livres de radares DFS.'));
		const description=fixed?fixedDesc:autoDesc;
		ui.showModal(fixed?_t('Aplicar canais sugeridos'):_t('Ativar Seleção Automática Inteligente'),[
			E('p',{},[description]),
			E('p',{class:'alert-message warning'},[_t('A alteração reiniciará o Wi‑Fi e desconectará temporariamente os aparelhos conectados.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(){const args=['channels',mode];if(fixed){args.push(has2gHw?(suggested.two||''):'',has5gHw?(suggested.five||''):'');if(has6gHw&&suggested.six)args.push(suggested.six);}return fs.exec('/usr/sbin/equipe-dashboard-control',args).then(function(r){if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao aplicar os canais'));ui.hideModal();reloadSoon(fixed?_t('Canais sugeridos salvos. Recarregando após reiniciar o Wi‑Fi…'):_t('Modo Auto Inteligente ativado. Recarregando após reiniciar o Wi‑Fi…'),1500);}).catch(L.bind(function(e){if(reloadAfterExpectedDisconnect(e,fixed?_t('Canais enviados. O Wi‑Fi está reiniciando; recarregando o painel…'):_t('Modo automático enviado. O Wi‑Fi está reiniciando; recarregando o painel…'),2000))return;this.updateWifi(this.currentData);ui.addNotification(null,E('p',{},[e.message]));},this));},this)},[fixed?_t('Confirmar e aplicar'):_t('Confirmar modo automático')])])
		]);
	},
	optimizeIot: function() {
		ui.showModal(_t('Otimização IoT (Casa Inteligente)'), [
			E('p', { class: 'alert-message info' }, [
				_t('A otimização IoT elimina a necessidade de manutenção de taxas muito antigas (1 Mbps a 2 Mbps - padrão 802.11b) na rede de 2.4 GHz, forçando uma base mais rápida e eficiente.')
			]),
			E('ul', { style: 'margin-left: 20px;' }, [
				E('li', {}, [_t('Libera até 40% a mais de tempo de antena (airtime).')]),
				E('li', {}, [_t('Aumenta a estabilidade geral da rede Wi-Fi.')]),
				E('li', {}, [_t('Não afeta dispositivos modernos ou a maioria esmagadora de equipamentos Casa Inteligente (que usam o padrão "G" ou "N").')])
			]),
			E('div', { class: 'right', style: 'margin-top: 15px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': ui.hideModal }, [_t('Cancelar')]),
				' ',
				E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(ev) {
					const btn = ev.currentTarget;
					btn.disabled = true;
					btn.textContent = _t('Aplicando...');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-iot-optimize']).then(function(r) {
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao aplicar otimização IoT'));
						ui.hideModal();
						ui.addNotification(null, E('p', {}, [_t('Otimização IoT aplicada com sucesso! Seu Wi-Fi de 2.4 GHz agora roda com maior eficiência no ar.')]), 'info');
					}).catch(function(e) {
						btn.disabled = false;
						btn.textContent = _t('Aplicar otimização');
						ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
					});
				}, this) }, [_t('Aplicar otimização')])
			])
		]);
	},
	optimizeDfs: function() {
		ui.showModal(_t('Otimização de Quedas (Radar DFS)'), [
			E('p', { class: 'alert-message info' }, [
				_t('Ativa o protocolo "802.11h CSA (Channel Switch Announcement)" na rede 5 GHz. Se o roteador detectar um radar meteorológico, em vez de derrubar sua rede abruptamente, ele anunciará aos dispositivos para mudarem de canal sem desconectar.')
			]),
			E('ul', { style: 'margin-left: 20px;' }, [
				E('li', {}, [_t('Mantém chamadas, jogos e downloads ativos mesmo durante mudança forçada de canal.')]),
				E('li', {}, [_t('Aumenta substancialmente a estabilidade em canais DFS (52 ao 144).')]),
				E('li', {}, [_t('Compatível com qualquer celular ou placa de rede dos últimos 10 anos.')])
			]),
			E('div', { class: 'right', style: 'margin-top: 15px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': ui.hideModal }, [_t('Cancelar')]),
				' ',
				E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(ev) {
					const btn = ev.currentTarget;
					btn.disabled = true;
					btn.textContent = _t('Aplicando...');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-dfs-optimize']).then(function(r) {
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao aplicar otimização DFS'));
						ui.hideModal();
						ui.addNotification(null, E('p', {}, [_t('Protocolo 802.11h CSA ativado com sucesso no 5 GHz! Sua rede agora fará transição inteligente em caso de radares.')]), 'info');
					}).catch(function(e) {
						btn.disabled = false;
						btn.textContent = _t('Aplicar otimização');
						ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
					});
				}, this) }, [_t('Ativar Protocolo')])
			])
		]);
	},
	changeWifiWidth: function() {
		const curData = this.currentData || {};
		const w = wifiConfig(curData.wireless);
		const has2gHw = w.has2g !== false;
		const has5gHw = !!w.has5g;
		const radio2 = w.r2g || w.r0 || {};
		const radio5 = w.r5g || w.r1 || {};
		const radio6 = w.r6g || w.r2 || {};
		const curCh5 = Number(radio5.channel || 0);
		const widthFrom = function(ht){ const m = String(ht || '').match(/(20|40|80|160|320)/); return m ? m[1] : ''; };
		const live2 = resolveBandLiveApIfname('2g', curData.wireless, curData.wirelessStatus);
		const live5 = resolveBandLiveApIfname('5g', curData.wireless, curData.wirelessStatus);
		const live6 = resolveBandLiveApIfname('6g', curData.wireless, curData.wirelessStatus);
		const rt2 = describeBandWidthRuntime('2g', radio2, curData.iwInfo2, live2);
		const rt5 = describeBandWidthRuntime('5g', radio5, curData.iwInfo5, live5);
		const rt6 = describeBandWidthRuntime('6g', radio6, curData.iwInfo6, live6);
		const makeAirBadge = function(rt) {
			return E('div', {
				class: 'alert-message ' + rt.modalBadgeClass,
				style: 'margin-top: 6px; margin-bottom: 6px; font-size: 11.5px; line-height: 1.4;'
			}, [rt.modalBadgeText]);
		};
		const airBadge2 = makeAirBadge(rt2);
		const airBadge5 = makeAirBadge(rt5);
		const select = function(value, items){
			const valid = items.some(function(i){ return String(i[0]) === String(value); }) ? String(value) : String(items[0][0]);
			const s = E('select', { class: 'cbi-input-select' }, items.map(function(i){
				return E('option', { value: i[0], selected: String(i[0]) === valid ? '' : null }, [i[1]]);
			}));
			s.value = valid;
			return s;
		};
		const label40 = rt2.noscanActive
			? _t('40 MHz — mais rápido, mais interferência (Trava noscan=1 ativa)')
			: _t('40 MHz — mais rápido, mais interferência (Ativará trava noscan=1)');
		const w2 = select(rt2.selectedWidth2g, [
			['20', _t('20 MHz — mais alcance/estabilidade (Recomendado)')],
			['40', label40]
		]);
		const w2Note = E('div', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 12px; line-height: 1.4; display: none;' });
		const updateW2Note = function() {
			if (w2.value === '40') {
				w2Note.className = 'alert-message warning';
				w2Note.textContent = _t('⚠️ Em 40 MHz, o ARK aplica trava real contra queda por interferência (noscan=1 / ht_coex=0), impedindo que iPhones derrubem a rede para 20 MHz. Contudo, em locais com muitos vizinhos ou Bluetooth, 40 MHz no 2,4 GHz pode gerar colisões de canal e instabilidade em dispositivos Casa Inteligente (IoT).');
				w2Note.style.display = 'block';
			} else {
				w2Note.className = 'alert-message success';
				w2Note.textContent = _t('✅ 20 MHz (HT20): Padrão ouro de estabilidade e alcance no 2,4 GHz. Opera sem sobreposição nos canais 1, 6 ou 11 e garante 100% de compatibilidade com IoT e Bluetooth.');
				w2Note.style.display = 'block';
			}
		};
		let w2TouchedByUser = false;
		w2.addEventListener('change', function() {
			w2TouchedByUser = true;
			updateW2Note();
		});
		updateW2Note();
		
		const hw = this.capabilities.hardware || {};
		const has160 = !!(hw.wifi_160_supported || (hw.wifi && hw.wifi.wifi_160));
		const curHt6 = String(radio6.htmode || '');
		const curWidth6 = widthFrom(radio6.htmode);
		const has6g = !!(w.has6g || hw.wifi_6g_supported || (hw.wifi && hw.wifi.wifi_6g) || curHt6.indexOf('320') >= 0 || radio6.device);
		const has320 = !!(hw.wifi_320_supported || (hw.wifi && (hw.wifi.wifi_320 || hw.wifi.wifi_be)) || hw.wifi_be_supported || curWidth6 === '320' || curHt6.indexOf('320') >= 0 || curHt6.indexOf('EHT') === 0);

		// 5 GHz: No padrão IEEE 802.11, 5 GHz suporta no máximo 160 MHz (320 MHz existe apenas em 6 GHz)
		const items5 = [['80', _t('80 MHz — mais compatível/estável')]];
		if (has160) {
			items5.push(['160', _t('160 MHz — velocidade máxima perto do roteador')]);
		}
		const curWidth5 = widthFrom(radio5.htmode);
		const default5 = (has160 && curWidth5 === '160') ? '160' : '80';
		const w5 = select(default5, items5);
		const w5Note = E('div', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 12px; line-height: 1.4; display: none;' });
		const updateW5Note = function() {
			if (w5.value === '160') {
				if (curCh5 >= 132) {
					w5Note.className = 'alert-message warning';
					w5Note.textContent = _t('⚠️ 160 MHz (HE160 / VHT160): Dobra a largura de banda para velocidade máxima a curta distância. Como o Canal %s suporta até 80 MHz, o rádio será comutado automaticamente para o Canal 36 para total estabilidade.').replace('%s', curCh5);
				} else {
					w5Note.className = 'alert-message warning';
					w5Note.textContent = _t('⚡ 160 MHz (HE160 / VHT160): Largura dupla para velocidade máxima a curta distância. Ocupa 8 canais contínuos (36–64 ou 100–128), podendo sofrer maior atenuação através de paredes ou acionar varredura de radar (DFS).');
				}
				w5Note.style.display = 'block';
			} else {
				w5Note.className = 'alert-message success';
				w5Note.textContent = _t('✅ 80 MHz (HE80 / VHT80): Padrão recomendado de alta velocidade e estabilidade no 5 GHz. Entrega desempenho Gigabit real com excelente penetração de sinal e compatibilidade total com todos os canais (36–64 e 149–165) sem quedas por radar DFS.');
				w5Note.style.display = 'block';
			}
		};
		w5.addEventListener('change', updateW5Note);
		updateW5Note();

		// 6 GHz (Wi-Fi 6E / Wi-Fi 7): Suporte dedicado a 80 MHz, 160 MHz e 320 MHz (nunca ocultar 320 MHz no 6G)
		let w6 = null;
		let w6Note = null;
		let airBadge6 = null;
		if (has6g) {
			const items6 = [
				['80', _t('80 MHz — mais compatível')],
				['160', _t('160 MHz — ultra velocidade')]
			];
			if (has320) items6.push(['320', _t('320 MHz — taxa extrema de dados (Wi-Fi 7)')]);
			const default6 = (has320 && curWidth6 === '320') ? '320' : ((curWidth6 === '160' || !has320) ? '160' : '320');
			w6 = select((!has320 && curWidth6 === '320') ? '160' : (curWidth6 || default6), items6);
			airBadge6 = makeAirBadge(rt6);
			w6Note = E('div', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 12px; line-height: 1.4; display: none;' });
			const updateW6Note = function() {
				if (w6.value === '320') {
					w6Note.className = 'alert-message info';
					w6Note.textContent = _t('🚀 320 MHz (EHT320): Largura ultra-ampla exclusiva do 6 GHz para throughput extremo multi-Gigabit a curta distância (Canal PSC 37 em modo Auto).');
				} else if (w6.value === '160') {
					w6Note.className = 'alert-message success';
					w6Note.textContent = _t('✅ 160 MHz (HE160 / EHT160): Excelente equilíbrio entre ultra velocidade e estabilidade no espectro limpo de 6 GHz, compatível com todos os clientes Wi-Fi 6E e Wi-Fi 7.');
				} else {
					w6Note.className = 'alert-message success';
					w6Note.textContent = _t('✅ 80 MHz (HE80 / EHT80): Máximo alcance e densidade espectral no 6 GHz, ideal para ambientes com paredes ou múltiplos obstáculos.');
				}
				w6Note.style.display = 'block';
			};
			w6.addEventListener('change', updateW6Note);
			updateW6Note();
		}

		const field = function(label, node, hint){ return E('label', { class: 'ex-wan-edit-field' }, [E('span', {}, [label]), node, E('small', { class: 'ex-muted' }, [hint])]); };
		const gridFields = [];
		if (has2gHw) {
			gridFields.push(field('2,4 GHz', E('div', {}, [w2, airBadge2, w2Note]), _t('Recomendado: 20 MHz para maior alcance e menos interferência.')));
		}
		if (has5gHw) {
			gridFields.push(field('5 GHz', E('div', {}, [w5, airBadge5, w5Note]), has160 ? _t('80 MHz é mais estável e compatível com todos os canais; 160 MHz oferece velocidade máxima nos canais 36-64.') : _t('80 MHz é a largura máxima suportada pelo hardware deste roteador (VHT80).')));
		}
		if (has6g && w6) {
			gridFields.push(field('6 GHz', E('div', {}, [w6, airBadge6, w6Note]), _t('Suporta até 320 MHz para throughput extremo no 6 GHz (Canal PSC 37 em modo Auto).')));
		}

		const macbookWidthTip = E('div', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 11.5px; line-height: 1.45; display: none;' }, [
			E('div', { style: 'width: 100%;' }, [
				E('strong', {}, [_t('🍎 Recomendação Geral para Linha Apple MacBook (M1/M2/M3/M4/M5): ')]),
				_t('Em 160 MHz (Canais 36–64 / 100–128), o macOS interrompe o canal por ~60 ms a cada 0,5s para sintonizar a interface '),
				E('code', {}, ['awdl0']),
				_t(' no Canal 44 (ETSI/Europa) ou Canal 149 (FCC/BR), podendo limitar o Download em ~350–400 Mbps. Para máxima estabilidade sem mexer no Mac, use '),
				E('strong', {}, [_t('80 MHz no Canal 44 (ETSI) ou Canal 44 / 149 (FCC/BR)')]),
				_t(' (~660–740 Mbps, ping ~2.6 ms, AirDrop ativo). Para atingir '),
				E('strong', {}, [_t('~840+ Mbps em 160 MHz')]),
				_t(' no MacBook, use o Canal 44 ou desligue o '),
				E('code', {}, ['awdl0']),
				_t(' no Terminal ('),
				E('code', {}, ['sudo ifconfig awdl0 down']),
				_t(' — pausa AirDrop, Copiar/Colar Universal com iPhone, Espelhamento do iPhone, Handoff e Sidecar até rodar '),
				E('code', {}, ['sudo ifconfig awdl0 up']),
				').'
			])
		]);
		const syncMacbookWidthTip = function() {
			macbookWidthTip.style.display = (has5gHw && w5.value === '160') ? 'block' : 'none';
		};
		w5.addEventListener('change', syncMacbookWidthTip);
		syncMacbookWidthTip();

		ui.showModal(_t('Largura e desempenho do Wi‑Fi'), [
			E('p', { class: 'ex-muted' }, [_t('A largura maior aumenta velocidade máxima, mas também aumenta interferência e pode reduzir alcance estável. Alterar reinicia o Wi‑Fi.')]),
			E('div', { class: 'ex-wan-edit-grid' }, gridFields),
			macbookWidthTip,
			E('p', { class: 'alert-message warning' }, [_t('A alteração reinicia seletivamente o rádio modificado (aparelhos na outra frequência permanecem conectados).')]),
			E('div', { class: 'right' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
				' ',
				E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(ev){
					const btn = ev && ev.currentTarget;
					if (btn) { btn.disabled = true; btn.textContent = _t('Aplicando…'); }
					const args = ['wifi-width', has2gHw ? w2.value : '', has5gHw ? w5.value : ''];
					if (w6) args.push(w6.value);
					return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r){
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar largura do Wi‑Fi'));
						ui.hideModal();
						reloadSoon(_t('Largura salva. Aplicando alteração no Wi‑Fi…'), 1500);
					}).catch(function(e){
						if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Salvar e aplicar'); }
						if (reloadAfterExpectedDisconnect(e, _t('Wi‑Fi reiniciando. Recarregando o painel…'), 2000)) return;
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					});
				}, this) }, [_t('Salvar e aplicar')])
			])
		]);
		if (typeof callWirelessStatus === 'function' && typeof callIwInfo === 'function') {
			const applyAirBadge = function(badgeEl, rt) {
				if (!badgeEl || !badgeEl.isConnected) return;
				badgeEl.className = 'alert-message ' + rt.modalBadgeClass;
				badgeEl.textContent = rt.modalBadgeText;
			};
			safe(callWirelessStatus(), curData.wirelessStatus || {}).then(function(wStat) {
				const l2 = resolveBandLiveApIfname('2g', curData.wireless, wStat);
				const l5 = resolveBandLiveApIfname('5g', curData.wireless, wStat);
				const l6 = resolveBandLiveApIfname('6g', curData.wireless, wStat);
				return Promise.all([
					(has2gHw && l2.ifname) ? safe(callIwInfo(l2.ifname), {}) : Promise.resolve({}),
					(has5gHw && l5.ifname) ? safe(callIwInfo(l5.ifname), {}) : Promise.resolve({}),
					(has6g && w6 && l6.ifname) ? safe(callIwInfo(l6.ifname), {}) : Promise.resolve({})
				]).then(function(infos) {
					if (has2gHw) {
						const fresh2 = describeBandWidthRuntime('2g', radio2, infos[0], l2);
						applyAirBadge(airBadge2, fresh2);
						if (!w2TouchedByUser && w2.isConnected) {
							w2.value = fresh2.selectedWidth2g;
							updateW2Note();
						}
					}
					if (has5gHw) applyAirBadge(airBadge5, describeBandWidthRuntime('5g', radio5, infos[1], l5));
					if (has6g && w6 && airBadge6) applyAirBadge(airBadge6, describeBandWidthRuntime('6g', radio6, infos[2], l6));
				});
			}).catch(function() {});
		}
	},
	showTxPowerModal: function() {
		const self = this;
		const w = wifiConfig(this.currentData && this.currentData.wireless || {});
		const has2gHw = w.has2g !== false;
		const has5gHw = !!w.has5g;
		const dev2g = has2gHw ? (w.dev2g || 'radio0') : null;
		const dev5g = has5gHw ? (w.dev5g || 'radio1') : null;
		const dev6g = w.dev6g || null;
		const r2 = w.r2g || w.r0 || {};
		const r5 = w.r5g || w.r1 || {};
		const r6 = w.r6g || w.r2 || {};
		const curTx2 = String((r2.txpower !== undefined && r2.txpower !== '') ? r2.txpower : 'auto');
		const curTx5 = String((r5.txpower !== undefined && r5.txpower !== '') ? r5.txpower : 'auto');
		const curTx6 = String((r6.txpower !== undefined && r6.txpower !== '') ? r6.txpower : 'auto');

		ui.showModal(_t('Potência de Transmissão Wi‑Fi (dBm)'), [
			E('p', { class: 'spinning' }, [_t('Consultando potências suportadas pelo hardware…')])
		]);

		const promises = [
			dev2g ? safe(callTxPowerList(dev2g), { results: [] }) : Promise.resolve({ results: [] }),
			dev5g ? safe(callTxPowerList(dev5g), { results: [] }) : Promise.resolve({ results: [] })
		];
		if (dev6g) {
			promises.push(safe(callTxPowerList(dev6g), { results: [] }));
		}

		Promise.all(promises).then(function(resList) {
			const list2 = (resList[0] && resList[0].results) || [];
			const list5 = (resList[1] && resList[1].results) || [];
			const list6 = dev6g ? ((resList[2] && resList[2].results) || []) : [];

			const buildOptions = function(list, curVal, band) {
				const sel = E('select', { class: 'cbi-input-select', style: 'width:100%;' });
				sel.appendChild(E('option', { value: 'auto' }, [_t('Automático / Máximo do Hardware e País')]));
				const tagLabel = function(dbm, mw, approx) {
					const mwTxt = approx ? ('~' + mw) : String(mw);
					if (band === '2g' && dbm === '17') return _t('%s dBm (%s mW) — Equilibrado').replace('%s', dbm).replace('%s', mwTxt);
					if (band === '5g' && dbm === '20') return _t('%s dBm (%s mW) — Equilibrado').replace('%s', dbm).replace('%s', mwTxt);
					if (band === '6g' && dbm === '23') return _t('%s dBm (%s mW) — Equilibrado').replace('%s', dbm).replace('%s', mwTxt);
					if (band === '5g' && dbm === '23') return _t('%s dBm (%s mW) — Alta Potência').replace('%s', dbm).replace('%s', mwTxt);
					return dbm + ' dBm (' + mwTxt + ' mW)';
				};
				if (list && list.length) {
					list.slice().sort(function(a, b){ return a.dbm - b.dbm; }).forEach(function(item){
						const dbm = String(item.dbm);
						sel.appendChild(E('option', { value: dbm }, [tagLabel(dbm, item.mw, false)]));
					});
				} else {
					const fallbackDbm = band === '2g'
						? [10, 12, 14, 15, 17, 18, 20, 22, 23]
						: [12, 14, 15, 16, 17, 18, 20, 22, 23, 25, 27, 30];
					fallbackDbm.forEach(function(dbm){
						const dStr = String(dbm);
						sel.appendChild(E('option', { value: dStr }, [tagLabel(dStr, Math.round(Math.pow(10, dbm / 10)), true)]));
					});
				}
				if (curVal !== 'auto') {
					let exists = false;
					for (let i = 0; i < sel.options.length; i++) {
						if (sel.options[i].value === curVal) { exists = true; break; }
					}
					if (!exists) {
						sel.appendChild(E('option', { value: curVal }, [_t('%s dBm (Ativo)').replace('%s', curVal)]));
					}
				}
				sel.value = curVal;
				return sel;
			};

			const sel2 = buildOptions(list2, curTx2, '2g');
			const sel5 = buildOptions(list5, curTx5, '5g');
			let sel6 = null;
			if (dev6g) {
				sel6 = buildOptions(list6, curTx6, '6g');
			}

			const setPreset = function(v2, v5, v6) {
				if (dev2g) sel2.value = v2;
				if (dev5g) sel5.value = v5;
				if (sel6 && v6) sel6.value = v6;
			};

			const balPresetLabel = dev6g
				? _t('Equilibrada (17 / 20 / 23 dBm)')
				: (dev5g ? _t('Equilibrada (17 / 20 dBm)') : _t('Equilibrada (17 dBm)'));
			const lowPresetLabel = dev6g
				? _t('Baixa / Apartamento (12 / 16 / 18 dBm)')
				: (dev5g ? _t('Baixa / Apartamento (12 / 16 dBm)') : _t('Baixa / Apartamento (12 dBm)'));
			const presetBar = E('div', { style: 'display:flex; gap:8px; flex-wrap:wrap; margin-bottom:14px;' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					style: 'font-size:12px; min-height:40px; padding:8px 12px;',
					click: function(ev){ ev.preventDefault(); setPreset('auto', 'auto', 'auto'); }
				}, [_t('Máxima do Hardware')]),
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					style: 'font-size:12px; min-height:40px; padding:8px 12px;',
					click: function(ev){ ev.preventDefault(); setPreset('17', '20', '23'); }
				}, [balPresetLabel]),
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					style: 'font-size:12px; min-height:40px; padding:8px 12px;',
					click: function(ev){ ev.preventDefault(); setPreset('12', '16', '18'); }
				}, [lowPresetLabel])
			]);

			const field = function(label, node, hint){
				return E('label', { class: 'ex-wan-edit-field', style: 'margin-bottom:12px;' }, [
					E('span', { style: 'font-weight:700; margin-bottom:4px; display:block;' }, [label]),
					node,
					E('small', { class: 'ex-muted', style: 'display:block; margin-top:4px;' }, [hint])
				]);
			};

			const gridFields = [];
			if (dev2g) {
				gridFields.push(field(_t('2,4 GHz — Antenas de Cobertura Longa & IoT'), sel2, _t('Recomendado: 15 dBm (~31 mW) a 17 dBm (~50 mW). Potência excessiva prende celulares em conexões lentas.')));
			}
			if (dev5g) {
				gridFields.push(field(_t('5 GHz — Antenas de Alta Velocidade & Smartphones'), sel5, _t('Recomendado: 20 dBm (100 mW) a 23 dBm (~200 mW). Maior potência garante alta velocidade e roaming eficiente.')));
			}
			if (sel6) {
				gridFields.push(field(_t('6 GHz — Wi-Fi 6E / Wi-Fi 7'), sel6, _t('Recomendado: 20 dBm a 23 dBm para melhor penetração do sinal em paredes.')));
			}

			const modalContent = [
				E('p', { class: 'ex-muted', style: 'line-height:1.45; font-size:13px;' }, [
					_t('Ajuste o nível de potência de transmissão (dBm) por frequência de rádio. O valor em parênteses mostra a potência equivalente em miliwatts (mW).')
				]),
				presetBar,
				E('div', { class: 'ex-wan-edit-grid' }, gridFields),
				E('div', { class: 'alert-message info', style: 'margin-top:10px; font-size:11.5px; line-height:1.45;' }, [
					E('strong', {}, [_t('💡 Dica de Engenharia Sem Fio: ')]),
					_t('As antenas de smartphones transmitem tipicamente entre 12 e 15 dBm. Configurar o roteador em potências muito altas pode gerar assimetria (o celular mostra sinal cheio, mas a antena dele não consegue responder com força suficiente).')
				]),
				E('p', { class: 'alert-message warning', style: 'margin-top:8px;' }, [
					_t('Ao salvar, os rádios modificados reiniciam rapidamente em ~2 segundos para aplicar os novos ganhos nos amplificadores de RF.')
				]),
				E('div', { class: 'right', style: 'margin-top:14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: function(){ ui.hideModal(); } }, [_t('Cancelar')]),
					' ',
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						click: L.bind(function(ev){
							const btn = ev && ev.currentTarget;
							if (btn) { btn.disabled = true; btn.textContent = _t('Aplicando…'); }
							const val2 = dev2g ? sel2.value : '';
							const val5 = dev5g ? sel5.value : '';
							const args = ['wifi-txpower', val2, val5];
							if (sel6) args.push(sel6.value);
							return fs.exec('/usr/sbin/equipe-dashboard-control', args)
							.then(function(r){
								if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao ajustar potência das antenas'));
								ui.hideModal();
								reloadSoon(_t('Potência das antenas salva com sucesso! Recarregando…'), 1500);
							})
							.catch(function(e){
								if (btn) { btn.disabled = false; btn.textContent = _t('Salvar e aplicar'); }
								ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
							});
						}, self)
					}, [_t('Salvar e aplicar')])
				])
			];
			ui.showModal(_t('Potência de Transmissão Wi‑Fi (dBm)'), modalContent);
		}).catch(function(err){
			ui.showModal(_t('Potência de Transmissão Wi‑Fi (dBm)'), [
				E('p', { class: 'alert-message danger' }, [_t('Erro ao consultar rádios: %s').replace('%s', _t(err && err.message || err))]),
				E('div', { class: 'right' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: function(){ ui.hideModal(); } }, [_t('Fechar')])
				])
			]);
		});
	},
	changeCountry: function() {
		const wc = wifiConfig(this.currentData.wireless);
		const current=String((wc.r0 && wc.r0.country) || (wc.r1 && wc.r1.country) || (wc.r2 && wc.r2.country) || '00').toUpperCase();
		const select=E('select',{class:'cbi-input-select',style:'width:100%'});
		const populate = function(list) {
			select.innerHTML = '';
			const seen = {};
			list.slice().sort(function(a,b){return String(a.country||a.code).localeCompare(String(b.country||b.code));}).forEach(function(item){
				const code=String(item.code||item.iso3166||'').toUpperCase();
				if(!code || seen[code]) return;
				seen[code] = 1;
				select.appendChild(E('option',{value:code},[_t(item.country||code)+' ('+code+')']));
			});
			select.value=current;
		};
		const preferred = [
			['00',_t('Mundo / driver padrão')],
			['PK',_t('Paquistão (Pakistan)')],
			['BR',_t('Brasil')],
			['US',_t('Estados Unidos (United States)')],
			['PT',_t('Portugal')],
			['ES',_t('Espanha (Spain)')],
			['AR',_t('Argentina')],
			['CL',_t('Chile')],
			['UY',_t('Uruguai')],
			['PY',_t('Paraguai')],
			['BO',_t('Bolívia')],
			['PE',_t('Peru')],
			['CO',_t('Colômbia')],
			['VE',_t('Venezuela')],
			['EC',_t('Equador')],
			['MX',_t('México')],
			['CA',_t('Canadá')],
			['GB',_t('Reino Unido (United Kingdom)')],
			['DE',_t('Alemanha (Germany)')],
			['FR',_t('França (France)')],
			['IT',_t('Itália (Italy)')],
			['NL',_t('Holanda (Netherlands)')],
			['BE',_t('Bélgica (Belgium)')],
			['CH',_t('Suíça (Switzerland)')],
			['AT',_t('Áustria (Austria)')],
			['SE',_t('Suécia (Sweden)')],
			['NO',_t('Noruega (Norway)')],
			['DK',_t('Dinamarca (Denmark)')],
			['FI',_t('Finlândia (Finland)')],
			['IE',_t('Irlanda (Ireland)')],
			['PL',_t('Polônia (Poland)')],
			['CZ',_t('República Tcheca (Czechia)')],
			['RO',_t('Romênia (Romania)')],
			['GR',_t('Grécia (Greece)')],
			['TR',_t('Turquia (Türkiye)')],
			['RU',_t('Rússia (Russia)')],
			['UA',_t('Ucrânia (Ukraine)')],
			['IN',_t('Índia (India)')],
			['BD',_t('Bangladesh')],
			['ID',_t('Indonésia (Indonesia)')],
			['MY',_t('Malásia (Malaysia)')],
			['SG',_t('Singapura (Singapore)')],
			['PH',_t('Filipinas (Philippines)')],
			['TH',_t('Tailândia (Thailand)')],
			['VN',_t('Vietnã (Vietnam)')],
			['JP',_t('Japão (Japan)')],
			['KR',_t('Coreia do Sul (South Korea)')],
			['CN',_t('China')],
			['HK',_t('Hong Kong')],
			['TW',_t('Taiwan')],
			['AU',_t('Austrália (Australia)')],
			['NZ',_t('Nova Zelândia (New Zealand)')],
			['SA',_t('Arábia Saudita (Saudi Arabia)')],
			['AE',_t('Emirados Árabes (UAE)')],
			['QA',_t('Catar (Qatar)')],
			['KW',_t('Kuwait')],
			['IL',_t('Israel')],
			['EG',_t('Egito (Egypt)')],
			['ZA',_t('África do Sul (South Africa)')],
			['NG',_t('Nigéria (Nigeria)')],
			['KE',_t('Quênia (Kenya)')],
			['MA',_t('Marrocos (Morocco)')],
			['PA',_t('Panamá (Max Power)')]
		].map(function(p){ return {code:p[0], country:p[1]}; });
		populate(this.countries && this.countries.length ? this.countries : preferred);
		if(!this.countries || !this.countries.length) {
			const dev = (this.currentData && this.currentData.wireless && (
				(this.currentData.wireless.radio0 && (this.currentData.wireless.radio0.device || 'radio0')) ||
				(this.currentData.wireless.interfaces && this.currentData.wireless.interfaces[0] && this.currentData.wireless.interfaces[0].ifname)
			)) || 'phy0-ap0';
			safe(callCountryList(dev), {results:[]}).then(L.bind(function(res){
				if(res && res.results && res.results.length) {
					this.countries = res.results;
					populate(res.results);
				}
			}, this));
		}
		ui.showModal(_t('País e domínio regulatório'),[
			E('p',{},[_t('Escolha o país onde o roteador está sendo utilizado. Isso controla legalmente canais e potências disponíveis.')]),select,
			E('p',{class:'alert-message warning'},[_t('Ao alterar o país, as duas bandas voltarão ao modo automático e o Wi‑Fi será reiniciado. Selecione somente o país onde o equipamento está fisicamente instalado.')]),
			E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-positive','click':L.bind(function(ev){
				const btn = ev && ev.currentTarget;
				if (btn) { btn.disabled = true; btn.textContent = _t('Aplicando…'); }
				const code=select.value,name=select.options[select.selectedIndex].text;
				return fs.exec('/usr/sbin/equipe-dashboard-control',['country',code]).then(function(r){
					if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao alterar o país'));
					ui.hideModal();
					reloadSoon(_t('País alterado para %s. Recarregando após reiniciar o Wi‑Fi…').replace('%s', name),1500);
				}).catch(function(e){
					if (btn) { btn.removeAttribute('disabled'); btn.disabled = false; btn.textContent = _t('Confirmar país'); }
					if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),2000))return;
					ui.addNotification(null,E('p',{},[e.message]),'danger');
				});
			},this)},[_t('Confirmar país')])])
		]);
	},

	toggleWps: function(chk) {
		const desired = chk.checked;
		chk.disabled = true;
		const summary = document.getElementById('ex-wps-summary');
		const pbcBtn = document.getElementById('ex-wps-pbc-btn');
		if (summary) summary.textContent = _t('Aplicando alteração no WPS…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-wps-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar WPS'));
			if (pbcBtn) pbcBtn.disabled = !desired;
			if (summary) summary.textContent = desired
				? _t('Ativo • Pareamento rápido por botão (PBC) habilitado nos rádios.')
				: _t('Desativado • Conexões exigem senha manualmente.');
			const wpsPill = document.getElementById('ex-wps-status-pill');
			if (wpsPill) setPill('ex-wps-status-pill', desired ? 'online' : 'standby', desired ? _t('ATIVO') : _t('DESLIGADO'));
			ui.addNotification(null, E('p', {}, [desired ? _t('WPS ativado com sucesso! Pareamento por botão habilitado.') : _t('WPS desativado com sucesso.')]), 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			if (pbcBtn) pbcBtn.disabled = !chk.checked;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	triggerWpsPbc: function(btn) {
		btn.disabled = true;
		const originalText = btn.textContent;
		btn.textContent = _t('Iniciando pareamento…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-wps-pbc'])
		.then(L.bind(function(r) {
			let res = {};
			try { res = JSON.parse(r.stdout || '{}'); } catch(e){}
			if (r.code || res.ok === false) {
				throw new Error(res.error ? _t(res.error) : (r.stderr ? _t(r.stderr) : _t('WPS PBC indisponível neste roteador.')));
			}
			let remaining = res.remaining_seconds || 120;
			ui.addNotification(null, E('p', {}, [_t('Pareamento WPS ativado! Pressione o botão WPS no seu aparelho (impressora/TV) nos próximos 2 minutos.')]), 'success');
			if (window._arkWpsInterval) window.clearInterval(window._arkWpsInterval);
			btn.textContent = _t('⏳ Pareando (%ss)').replace('%s', remaining);
			window._arkWpsInterval = window.setInterval(function() {
				remaining--;
				if (remaining > 0) {
					btn.textContent = _t('⏳ Pareando (%ss)').replace('%s', remaining);
				} else {
					window.clearInterval(window._arkWpsInterval);
					window._arkWpsInterval = null;
					btn.disabled = false;
					btn.textContent = originalText;
				}
			}, 1000);
		}, this))
		.catch(L.bind(function(e) {
			btn.disabled = false;
			btn.textContent = originalText;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	toggleRoaming: function(chk) {
		const desired = chk.checked;
		chk.disabled = true;
		const summary = document.getElementById('ex-roaming-summary');
		if (summary) summary.textContent = _t('Aplicando protocolo 802.11k/v/r nos rádios…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-roaming-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar Roaming Rápido'));
			setPill('ex-roaming-pill', desired ? 'online' : 'standby', desired ? _t('802.11k/v/r ATIVO') : _t('DESLIGADO'));
			if (summary) summary.textContent = desired
				? _t('Ativo • Transições em < 50ms (802.11r), relatórios de vizinhos (802.11k) e migração de clientes teimosos (802.11v).')
				: _t('Desativado • Aparelhos realizam reautenticação completa WPA ao trocar de ponto de acesso.');
			ui.addNotification(null, E('p', {}, [desired ? _t('Roaming Rápido 802.11k/v/r ativado com sucesso!') : _t('Roaming Rápido desativado.')]), 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	toggleUsteer: function(chk) {
		const desired = chk.checked;
		chk.disabled = true;
		const summary = document.getElementById('ex-usteer-summary');
		if (summary) summary.textContent = _t('Alterando estado do assistente usteer…');
		const usteerFeat = (this.capabilities && this.capabilities.features && this.capabilities.features.usteer) || {};
		const wasInstalled = !!usteerFeat.installed;

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-usteer-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar usteer'));
			if (String((r && r.stdout) || '').trim() === 'qualcomm_son_active') {
				chk.checked = false;
				setPill('ex-usteer-pill', 'online', _t('QUALCOMM SON NATIVO'));
				if (summary) summary.textContent = _t('Gerenciado nativamente pelo motor Qualcomm SON em silício (usteer não é necessário neste hardware).');
				ui.addNotification(null, E('p', {}, [_t('Este roteador Qualcomm utiliza steering nativo em silício (Qualcomm SON); o usteer não deve ser ativado.')]), 'info');
				return;
			}
			if (this.capabilities && this.capabilities.features && this.capabilities.features.usteer) {
				this.capabilities.features.usteer.active = desired;
				if (desired && !wasInstalled) {
					this.capabilities.features.usteer.installing = true;
				}
			}
			if (desired && !wasInstalled) {
				setPill('ex-usteer-pill', 'warning', _t('INSTALANDO EM 2º PLANO...'));
				if (summary) summary.textContent = _t('Instalando módulo usteer em segundo plano via repositório OpenWrt…');
				ui.addNotification(null, E('p', {}, [_t('Assistente usteer ativado! O download e inicialização estão ocorrendo em segundo plano.')]), 'info');
			} else {
				setPill('ex-usteer-pill', desired ? 'online' : 'standby', desired ? _t('DAEMON ATIVO (< 1.5 MB RAM)') : _t('STANDBY'));
				if (summary) summary.textContent = desired
					? _t('Ativo • Monitora o sinal de cada dispositivo e orquestra a troca entre roteadores e frequências 2,4 / 5 GHz.')
					: _t('Desativado • O roteador não realiza assistência ativa de roaming.');
				ui.addNotification(null, E('p', {}, [desired ? _t('Assistente usteer iniciado com sucesso!') : _t('Assistente usteer pausado.')]), 'info');
			}
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			if (this.capabilities && this.capabilities.features && this.capabilities.features.usteer) {
				this.capabilities.features.usteer.active = !desired;
				this.capabilities.features.usteer.installing = false;
			}
			setPill('ex-usteer-pill', !desired ? 'online' : 'standby', !desired ? _t('DAEMON ATIVO (< 1.5 MB RAM)') : _t('STANDBY'));
			if (summary) summary.textContent = !desired
				? _t('Ativo • Monitora o sinal de cada dispositivo e orquestra a troca entre roteadores e frequências 2,4 / 5 GHz.')
				: _t('Desativado • O roteador não realiza assistência ativa de roaming.');
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	ensureRoamRebindSection: function() {
		let box = document.getElementById('ex-roam-rebind-container');
		if (box) return box;

		let anchor = null;
		let insertMode = 'after';
		const usteerSummary = document.getElementById('ex-usteer-summary');
		if (usteerSummary) {
			let cur = usteerSummary.parentNode;
			while (cur && cur !== document.body) {
				if (cur.className && String(cur.className).indexOf('ex-channel-mode-control') !== -1) {
					anchor = cur;
					break;
				}
				cur = cur.parentNode;
			}
		}
		if (!anchor) {
			const enh = document.getElementById('ex-wifi-enhancer-container');
			if (enh) {
				anchor = enh;
				insertMode = 'before';
			}
		}
		if (!anchor || !anchor.parentNode) return null;

		const self = this;
		const metricChip = function(labelText, valId) {
			return E('span', {
				style: 'display:inline-flex; align-items:center; gap:5px; padding:3px 8px; border-radius:6px; background:rgba(127,127,127,.10); font-size:11.5px; min-width:0;'
			}, [
				E('span', { class: 'ex-muted' }, [labelText + ':']),
				E('strong', { id: valId, style: 'font-variant-numeric:tabular-nums;' }, ['0'])
			]);
		};

		box = E('div', {
			id: 'ex-roam-rebind-container',
			class: 'ex-channel-mode-control',
			style: 'border-top: 1px solid rgba(127,127,127,.12); padding-top: 12px; margin-top: 12px; align-items: flex-start;'
		}, [
			E('div', { style: 'min-width: 0; flex: 1 1 auto;' }, [
				E('div', { style: 'display:flex; align-items:center; gap:8px; flex-wrap:wrap;' }, [
					E('strong', {}, [_t('Multi-AP Roaming & IoT Rebind (2,4 GHz)')]),
					E('span', { id: 'ex-roam-rebind-pill', class: 'ex-pill standby' }, [_t('CARREGANDO...')])
				]),
				E('small', { id: 'ex-roam-rebind-summary', class: 'ex-muted', style: 'display:block; margin-top:2px;' }, [
					_t('Consultando estado do daemon de roaming e rebalanceamento IoT…')
				]),
				E('p', { class: 'ex-muted', style: 'margin: 4px 0 8px; line-height: 1.4; font-size: 12px;' }, [
					_t('Remove clientes duplicados (zumbis) em < 6s via validação FDB e reconecta dispositivos IoT 2,4 GHz presos após reinício de um roteador, com proteção anti-loop (quarentena de 24h).')
				]),
				E('div', { id: 'ex-roam-rebind-metrics', style: 'display:flex; flex-wrap:wrap; gap:6px; margin-bottom:10px; min-width:0;' }, [
					metricChip(_t('Peers Multi-AP'), 'ex-roam-rebind-peers'),
					metricChip(_t('Zumbis limpos'), 'ex-roam-rebind-zombies'),
					metricChip(_t('Rebinds IoT'), 'ex-roam-rebind-rebinds'),
					metricChip(_t('Quarentena 24h'), 'ex-roam-rebind-quarantined')
				]),
				E('div', { style: 'display:flex; flex-wrap:wrap; gap:8px; align-items:center;' }, [
					E('button', {
						id: 'ex-roam-rebind-trigger-btn',
						type: 'button',
						class: 'btn cbi-button cbi-button-action',
						style: 'min-height: 40px; padding: 8px 14px; font-size: 12px; font-weight: 700; touch-action: manipulation;',
						click: function(ev) { self.triggerRoamRebind(ev && ev.currentTarget); }
					}, [_t('Rebalancear IoT Agora')]),
					E('button', {
						id: 'ex-roam-rebind-reset-btn',
						type: 'button',
						class: 'btn cbi-button cbi-button-neutral',
						style: 'display:none; min-height: 40px; padding: 8px 14px; font-size: 12px; font-weight: 600; touch-action: manipulation;',
						click: function(ev) { self.resetRoamRebindQuarantine(ev && ev.currentTarget); }
					}, [_t('Limpar Quarentena')])
				])
			]),
			E('label', { class: 'ex-switch', style: 'flex: 0 0 auto; touch-action: manipulation;' }, [
				E('input', {
					id: 'ex-roam-rebind-toggle',
					type: 'checkbox',
					'aria-label': _t('Ativar rebalanceamento automático IoT 2,4 GHz'),
					change: function(ev) { self.toggleRoamRebind(ev && ev.currentTarget); }
				}),
				E('span', { class: 'ex-switch-slider' })
			])
		]);

		if (insertMode === 'after') {
			anchor.parentNode.insertBefore(box, anchor.nextSibling);
		} else {
			anchor.parentNode.insertBefore(box, anchor);
		}
		return box;
	},

	updateRoamRebindUI: function(force) {
		const box = this.ensureRoamRebindSection();
		if (!box) return;

		const now = Date.now();
		if (!force && this._roamRebindLastFetch && (now - this._roamRebindLastFetch) < 5000) return;
		if (this._roamRebindFetching) return;
		this._roamRebindFetching = true;
		this._roamRebindLastFetch = now;

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-roam-rebind-status']).then(L.bind(function(res) {
			this._roamRebindFetching = false;
			if (!res || res.code !== 0 || !res.stdout) return;
			let d;
			try { d = JSON.parse(res.stdout); } catch (e) { return; }

			const supported = d.supported !== false;
			const enabled = (d.enabled !== undefined)
				? (d.enabled !== false && String(d.enabled) !== '0')
				: (d.iot_rebind_enabled !== undefined ? (d.iot_rebind_enabled !== false && String(d.iot_rebind_enabled) !== '0') : true);
			const running = !!(d.running || d.active);
			const isSolo = (d.mode === 'solo' || d.state === 'solo_idle' || String(d.local_mode || '') === '1' || d.solo === true);

			const peersSeen = Number(
				d.peers_seen != null ? d.peers_seen
				: (d.peers_count != null ? d.peers_count
				: (Array.isArray(d.peers) ? d.peers.length
				: (d.peers && typeof d.peers === 'object' ? Object.keys(d.peers).length : 0)))
			) || 0;
			const zombiesPurged = Number(
				d.zombies_purged != null ? d.zombies_purged
				: (d.stats && d.stats.zombies_purged != null ? d.stats.zombies_purged : 0)
			) || 0;
			const iotRebinds = Number(
				d.iot_rebinds != null ? d.iot_rebinds
				: (d.rebinds_total != null ? d.rebinds_total
				: (d.rebinds != null ? d.rebinds
				: (d.stats && d.stats.iot_rebinds != null ? d.stats.iot_rebinds : 0)))
			) || 0;
			const quarantinedCount = Number(
				d.quarantined_count != null ? d.quarantined_count
				: (d.quarantined != null ? d.quarantined
				: (Array.isArray(d.quarantine) ? d.quarantine.length
				: (d.quarantine && typeof d.quarantine === 'object' ? Object.keys(d.quarantine).length : 0)))
			) || 0;

			const setMetric = function(id, val) {
				const el = document.getElementById(id);
				if (el) el.textContent = String(val);
			};
			setMetric('ex-roam-rebind-peers', peersSeen);
			setMetric('ex-roam-rebind-zombies', zombiesPurged);
			setMetric('ex-roam-rebind-rebinds', iotRebinds);
			setMetric('ex-roam-rebind-quarantined', quarantinedCount);

			const toggle = document.getElementById('ex-roam-rebind-toggle');
			if (toggle && !toggle._arkBusy) {
				toggle.checked = supported && enabled;
				toggle.disabled = !supported;
			}

			const triggerBtn = document.getElementById('ex-roam-rebind-trigger-btn');
			if (triggerBtn && !triggerBtn._arkBusy) {
				triggerBtn.disabled = !supported || !enabled || isSolo;
			}

			const resetBtn = document.getElementById('ex-roam-rebind-reset-btn');
			if (resetBtn && !resetBtn._arkBusy) {
				resetBtn.style.display = (supported && quarantinedCount > 0) ? 'inline-flex' : 'none';
				resetBtn.disabled = !supported || quarantinedCount <= 0;
			}

			const summary = document.getElementById('ex-roam-rebind-summary');
			if (!supported) {
				setPill('ex-roam-rebind-pill', 'standby', _t('INDISPONÍVEL'));
				if (summary) summary.textContent = _t('Indisponível • Requer suporte a ucode/uloop (OpenWrt 23.05+) e usteer ativo.');
			} else if (isSolo) {
				setPill('ex-roam-rebind-pill', 'standby', _t('MODO SOLO'));
				if (summary) summary.textContent = _t('Standby (Modo Solo) • Ativado automaticamente quando mais de um roteador ARK compartilha a mesma rede.');
			} else if (enabled && running) {
				setPill('ex-roam-rebind-pill', 'online', _t('ATIVO (MULTI-AP)'));
				if (summary) summary.textContent = _t('Ativo • Limpeza rápida de clientes zumbis (< 6s) e retorno automático de dispositivos IoT 2,4 GHz presos.');
			} else {
				setPill('ex-roam-rebind-pill', 'standby', _t('PAUSADO'));
				if (summary) summary.textContent = _t('Pausado • Rebalanceamento automático de clientes IoT 2,4 GHz desativado pelo usuário.');
			}
		}, this)).catch(L.bind(function() {
			this._roamRebindFetching = false;
		}, this));
	},

	toggleRoamRebind: function(chk) {
		if (!chk) return;
		const desired = !!chk.checked;
		chk.disabled = true;
		chk._arkBusy = true;
		const summary = document.getElementById('ex-roam-rebind-summary');
		if (summary) summary.textContent = _t('Alterando rebalanceamento automático IoT 2,4 GHz…');

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-roam-rebind-toggle', desired ? '1' : '0'])
		.then(function(r) { return checkControlResult(r, _t('Falha ao alterar rebalanceamento IoT 2,4 GHz')); })
		.then(L.bind(function() {
			chk._arkBusy = false;
			chk.disabled = false;
			ui.addNotification(null, E('p', {}, [
				desired ? _t('Rebalanceamento automático IoT 2,4 GHz ativado!') : _t('Rebalanceamento automático IoT 2,4 GHz pausado.')
			]), 'info');
			this.updateRoamRebindUI(true);
		}, this))
		.catch(L.bind(function(e) {
			chk._arkBusy = false;
			chk.disabled = false;
			chk.checked = !desired;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
			this.updateRoamRebindUI(true);
		}, this));
	},

	triggerRoamRebind: function(btn) {
		if (!btn) return;
		btn.disabled = true;
		btn._arkBusy = true;
		btn.textContent = _t('Rebalanceando IoT…');

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-roam-rebind-trigger'])
		.then(function(r) { return checkControlResult(r, _t('Falha ao disparar rebalanceamento IoT')); })
		.then(L.bind(function() {
			btn._arkBusy = false;
			btn.disabled = false;
			btn.textContent = _t('Rebalancear IoT Agora');
			ui.addNotification(null, E('p', {}, [_t('Varredura manual de rebalanceamento IoT 2,4 GHz solicitada!')]), 'info');
			this.updateRoamRebindUI(true);
		}, this))
		.catch(L.bind(function(e) {
			btn._arkBusy = false;
			btn.disabled = false;
			btn.textContent = _t('Rebalancear IoT Agora');
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	resetRoamRebindQuarantine: function(btn) {
		if (!btn) return;
		btn.disabled = true;
		btn._arkBusy = true;
		btn.textContent = _t('Limpando quarentena…');

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-roam-rebind-reset'])
		.then(function(r) { return checkControlResult(r, _t('Falha ao limpar quarentena de clientes IoT')); })
		.then(L.bind(function() {
			btn._arkBusy = false;
			btn.disabled = false;
			btn.textContent = _t('Limpar Quarentena');
			ui.addNotification(null, E('p', {}, [_t('Quarentena de 24h limpa com sucesso!')]), 'info');
			this.updateRoamRebindUI(true);
		}, this))
		.catch(L.bind(function(e) {
			btn._arkBusy = false;
			btn.disabled = false;
			btn.textContent = _t('Limpar Quarentena');
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	toggleWifi6Accel: function(chk) {
		const desired = chk.checked;
		chk.disabled = true;
		const summary = document.getElementById('ex-wifi6-summary');
		if (summary) summary.textContent = _t('Aplicando aceleração Wi-Fi 6/7…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-wifi6-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar aceleração Wi-Fi 6/7'));
			setPill('ex-wifi6-pill', desired ? 'online' : 'standby', desired ? _t('ACELERAÇÃO ATIVA') : _t('STANDBY'));
			if (summary) {
				summary.textContent = desired
					? _t('Ativo • BSS Coloring, Spatial Reuse (OBSS PD), SU Beamforming, Airtime Fairness (AQL) e PMF ativos (TWT desligado para estabilidade iOS/Android; Preamble Puncturing gerenciado via Wi-Fi 7/RRM).')
					: _t('Desativado • Recursos avançados de agregação, reúso espacial e justiça de tempo de ar em espera.');
			}
			ui.addNotification(null, E('p', {}, [desired ? _t('Aceleração Wi-Fi 6/7 ativada com sucesso! Rádios reiniciando…') : _t('Aceleração Wi-Fi 6/7 desativada.')]), 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	toggleWifiMlo: function(chk) {
		const desired = chk.checked;
		chk.disabled = true;
		const summary = document.getElementById('ex-wifi-mlo-summary');
		if (summary) summary.textContent = _t('Aplicando Multi-Link Operation (MLO)…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mlo-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar Multi-Link Operation (MLO)'));
			if (summary) {
				summary.textContent = desired
					? _t('Ativo • Agregação multi-banda simultânea (STR / EMLSR) em 5 GHz e 6 GHz.')
					: _t('Desativado • Rádios 5 GHz e 6 GHz operando como pontos de acesso individuais.');
			}
			ui.addNotification(null, E('p', {}, [desired ? _t('Multi-Link Operation (MLO) ativado com sucesso!') : _t('MLO desativado.')]), 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	confirmMultiRouterAction: function(title, messageHtml, onConfirm, onCancel) {
		let countdown = 3;
		const confirmBtn = E('button', {
			class: 'btn cbi-button cbi-button-positive',
			disabled: true,
			style: 'min-width: 250px; font-weight: 700;'
		}, [_t('⏳ Aguarde (%ss)...').replace('%s', countdown)]);

		const timer = window.setInterval(function() {
			countdown--;
			if (countdown > 0) {
				confirmBtn.textContent = _t('⏳ Aguarde (%ss)...').replace('%s', countdown);
			} else {
				window.clearInterval(timer);
				confirmBtn.removeAttribute('disabled');
				confirmBtn.disabled = false;
				confirmBtn.textContent = _t('Sim, possuo múltiplos roteadores (Ativar)');
			}
		}, 1000);

		const cancelAction = function() {
			window.clearInterval(timer);
			ui.hideModal();
			if (typeof onCancel === 'function') onCancel();
		};

		confirmBtn.addEventListener('click', function() {
			window.clearInterval(timer);
			ui.hideModal();
			if (typeof onConfirm === 'function') onConfirm();
		});

		const body = [
			E('div', { class: 'alert-message warning', style: 'margin-bottom: 16px;' }, [
				E('h4', { style: 'margin-top: 0; display: flex; align-items: center; gap: 8px;' }, [
					_t('⚠️ ATENÇÃO: RECURSO EXCLUSIVO PARA 2 OU MAIS ROTEADORES')
				]),
				E('div', { style: 'font-size: 13px; line-height: 1.5;' }, messageHtml)
			]),
			E('div', { class: 'right', style: 'margin-top: 20px; display: flex; gap: 10px; justify-content: flex-end; flex-wrap: wrap;' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					style: 'font-weight: 600;',
					click: cancelAction
				}, [_t('Cancelar (Uso apenas 1 roteador)')]),
				confirmBtn
			])
		];

		ui.showModal(title, body);
	},

	toggleTxBalance: function(chk) {
		const desired = chk.checked;
		if (desired) {
			chk.checked = false;
			const warningContent = [
				E('p', {}, [
					_t('Se você utiliza '), E('strong', {}, [_t('apenas este roteador')]), _t(' na sua residência, ativar a Potência Balanceada reduzirá o alcance da sua rede 2,4 GHz em cerca de 40%, podendo derrubar dispositivos inteligentes na garagem ou nos quartos distantes.')
				]),
				E('p', { style: 'margin-top: 8px;' }, [
					_t('Esta opção só deve ser ativada se você possuir '), E('strong', {}, [_t('2 ou mais roteadores')]), _t(' para incentivar os aparelhos a migrarem para o ponto de acesso mais próximo.')
				])
			];
			this.confirmMultiRouterAction(
				_t('Confirmar Potência Balanceada Anti-Sobreposição'),
				warningContent,
				L.bind(function() {
					chk.checked = true;
					this._applyTxBalance(chk, true);
				}, this),
				function() {
					chk.checked = false;
				}
			);
			return;
		}
		this._applyTxBalance(chk, false);
	},

	_applyTxBalance: function(chk, desired) {
		chk.disabled = true;
		const summary = document.getElementById('ex-txbalance-summary');
		if (summary) summary.textContent = _t('Ajustando potências de transmissão…');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-txbalance-toggle', desired ? '1' : '0'])
		.then(L.bind(function(r) {
			chk.disabled = false;
			if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao ajustar potências'));
			const wCur = wifiConfig(this.currentData && this.currentData.wireless || {});
			const balLbl = wCur.has6g ? '2.4G (17 dBm) / 5G (20 dBm) / 6G (23 dBm)' : '2.4G (17 dBm) / 5G (20 dBm)';
			setPill('ex-txbalance-pill', desired ? 'online' : 'standby', desired ? balLbl : _t('PADRÃO'));
			if (summary) summary.textContent = desired
				? (wCur.has6g
					? _t('Ativo • Potência equilibrada entre 2,4 GHz, 5 GHz e 6 GHz para prevenir clientes presos no sinal fraco.')
					: _t('Ativo • Potência equilibrada entre 2,4 GHz e 5 GHz para prevenir clientes presos no sinal fraco.'))
				: _t('Desativado • Rádios operando na potência padrão máxima do país.');
			ui.addNotification(null, E('p', {}, [desired ? _t('Potência balanceada aplicada com sucesso!') : _t('Potência balanceada desativada.')]), 'info');
		}, this))
		.catch(L.bind(function(e) {
			chk.disabled = false;
			chk.checked = !desired;
			ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
		}, this));
	},

	showMeshModal: function() {
		const meshIdInput = E('input', { class: 'cbi-input-text', value: 'ark-mesh', placeholder: 'ark-mesh', maxlength: 32, style: 'width:100%;' });
		const meshKeyInput = E('input', { type: 'password', class: 'cbi-input-text', value: '', placeholder: _t('chave do mesh (mínimo 8 caracteres)'), maxlength: 63, style: 'width:100%;' });
		const showKey = E('input', { type: 'checkbox' });
		showKey.addEventListener('change', function() { meshKeyInput.type = showKey.checked ? 'text' : 'password'; });

		const w = wifiConfig(this.currentData && this.currentData.wireless || {});
		const isMeshActive = !!w.meshActive;

		const body = [
			E('div', { class: 'alert-message warning', style: 'margin-bottom: 14px;' }, [
				E('h4', { style: 'margin-top: 0;' }, [_t('⚠️ Cabo Ethernet vs Mesh Sem Fio')]),
				E('p', { style: 'margin: 4px 0 0; line-height: 1.45;' }, [
					_t('Se você conectou um cabo de rede entre os roteadores (Backhaul Ethernet), você já tem a velocidade máxima Gigabit. '),
					E('strong', { style: 'color: #ef4444;' }, [_t('NÃO ative o Mesh sem fio neste caso')]),
					_t(', pois cabos entregam 100% de velocidade sem perda de canal. Ative o Mesh apenas se os roteadores estiverem se comunicando puramente pelo ar.')
				])
			]),
			E('p', {}, [_t('O enlace Mesh sem fio (802.11s) permite interligar múltiplos roteadores ARK Router pelo ar, sem cabos de rede.')]),
			E('div', { style: 'margin-bottom: 12px; padding: 10px 12px; background: rgba(56, 189, 248, 0.08); border: 1px solid rgba(56, 189, 248, 0.22); border-radius: 8px; font-size: 12px; line-height: 1.45;' }, [
				E('strong', { style: 'color: #38bdf8;' }, [_t('💡 Por que um Nome de Enlace (Mesh ID) separado em vez da sua rede Wi-Fi comum?')]),
				E('p', { class: 'ex-muted', style: 'margin: 4px 0 0;' }, [
					_t('O Mesh ID NÃO é uma rede nova para você conectar celulares. Ele funciona como um “cabo de rede virtual invisível pelo ar” com criptografia WPA3-SAE, dedicado exclusivamente para os roteadores transportarem tráfego entre si (Backhaul). '),
					_t('Seus celulares, TVs e computadores continuarão usando normalmente o seu Wi-Fi principal (mesmo nome e senha) em todos os cômodos, com transição automática transparente.')
				])
			]),
			E('label', { class: 'ex-device-config-block' }, [
				E('strong', {}, [_t('Nome do Enlace Mesh (Mesh ID)')]),
				meshIdInput,
				E('small', { class: 'ex-muted' }, [_t('Deve ser idêntico em todos os nós da sua rede Mesh.')])
			]),
			E('label', { class: 'ex-device-config-block' }, [
				E('strong', {}, [_t('Chave de Segurança do Enlace (WPA3-SAE)')]),
				meshKeyInput,
				E('small', { class: 'ex-muted' }, [_t('Chave secreta compartilhada para proteger o tráfego entre os roteadores.')])
			]),
			E('label', { class: 'ex-show-password' }, [ showKey, E('span', {}, [_t('Mostrar chave digitada')]) ]),
			E('div', { style: 'margin-top: 12px; padding: 10px 12px; border-radius: 8px; background: rgba(56, 189, 248, 0.08); border: 1px solid rgba(56, 189, 248, 0.25);' }, [
				E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap;' }, [
					E('div', {}, [
						E('strong', { style: 'font-size: 12.5px; color: #38bdf8; display: block;' }, [_t('🔑 Pareamento Seguro com Roteador Secundário (Satélite)')]),
						E('small', { class: 'ex-muted' }, [_t('Gera um código temporário (3 min) para autorizar um Roteador Secundário a importar as credenciais Wi‑Fi e Mesh deste Mestre.')])
					]),
					(function() {
						let activePairToken = null;
						let pairExpireTimer = null;
						return E('button', {
							class: 'btn cbi-button cbi-button-action',
							type: 'button',
							style: 'font-size: 12px; font-weight: 700;',
							click: function(ev) {
								const b = ev.currentTarget;
								if (activePairToken) {
									if (navigator.clipboard) navigator.clipboard.writeText(activePairToken).catch(function(){});
									ui.addNotification(null, E('p', {}, [_t('Código de pareamento copiado: %s').replace('%s', activePairToken)]), 'info');
									return;
								}
								b.disabled = true;
								b.textContent = _t('Gerando código…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-pair-open']).then(checkControlResult).then(function(r) {
									b.disabled = false;
									const j = JSON.parse((r && r.stdout) || '{}');
									if (!j.ok || !j.token) throw new Error(_t('Falha ao gerar código de pareamento'));
									activePairToken = j.token;
									if (pairExpireTimer) window.clearTimeout(pairExpireTimer);
									pairExpireTimer = window.setTimeout(function() {
										activePairToken = null;
										b.textContent = _t('🔑 Gerar Código (3 min)');
									}, (j.expires_in || 180) * 1000);
									b.textContent = _t('🔑 Código ativo: %s (copiar)').replace('%s', j.token);
									ui.addNotification(null, E('p', {}, [_t('Janela de pareamento aberta por 3 minutos! Código: %s').replace('%s', j.token)]), 'info');
								}).catch(function(err) {
									b.disabled = false;
									b.textContent = _t('🔑 Gerar Código (3 min)');
									ui.addNotification(null, E('p', {}, [String(err && err.message || err)]), 'danger');
								});
							}
						}, [_t('🔑 Gerar Código (3 min)')]);
					})()
				])
			]),
			E('div', { class: 'right', style: 'margin-top: 16px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')]),
				' ',
				isMeshActive ? E('button', {
					class: 'btn cbi-button cbi-button-reset',
					click: L.bind(function(ev) {
						const btn = ev.currentTarget;
						btn.disabled = true;
						btn.textContent = _t('Desativando Mesh…');
						return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-set', '0'])
							.then(checkControlResult)
							.then(function() {
								ui.hideModal();
								reloadSoon(_t('Enlace Mesh desativado. Reiniciando rádio…'), 1500);
							}).catch(function(e) {
								btn.disabled = false;
								btn.textContent = _t('Desativar Enlace Mesh');
								ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
							});
					}, this)
				}, [_t('Desativar Enlace Mesh')]) : '',
				' ',
				E('button', {
					class: 'btn cbi-button cbi-button-positive',
					click: L.bind(function(ev) {
						const btn = ev.currentTarget;
						const id = meshIdInput.value.trim(), key = meshKeyInput.value.trim();
						if (!id || id.length > 32) { ui.addNotification(null, E('p', {}, [_t('O Mesh ID precisa ter entre 1 e 32 caracteres.')]), 'danger'); return; }
						if (!key || key.length < 8 || key.length > 63) { ui.addNotification(null, E('p', {}, [_t('A chave Mesh precisa ter entre 8 e 63 caracteres.')]), 'danger'); return; }
						
						this.confirmMultiRouterAction(
							_t('Confirmar Ativação do Enlace Mesh (802.11s)'),
							[
								E('p', {}, [_t('Você está prestes a ativar o enlace Mesh sem fio no rádio de 5 GHz.')]),
								E('p', { style: 'margin-top: 8px;' }, [_t('Se você possui apenas 1 roteador ou se seus roteadores já estão interligados por cabo de rede, '), E('strong', {}, [_t('não ative este recurso')]), '.']),
								E('p', { style: 'margin-top: 8px;' }, [_t('Deseja continuar e ativar o Mesh sem fio pelo ar?')])
							],
							L.bind(function() {
								btn.disabled = true;
								btn.textContent = _t('Ativando Mesh…');
								return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-set', '1', id, key])
									.then(checkControlResult)
									.then(function() {
										ui.hideModal();
										reloadSoon(_t('Enlace Mesh ativado com sucesso! Wi-Fi 6, Potência Balanceada e Roaming ativados automaticamente.'), 1500);
									}).catch(function(e) {
									btn.disabled = false;
									btn.textContent = _t('Ativar Enlace Mesh (802.11s)');
									ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
								});
							}, this)
						);
					}, this)
				}, [_t('Ativar Enlace Mesh (802.11s)')])
			])
		];
		ui.showModal(_t('Configurar Enlace Mesh Sem Fio (802.11s)'), body);
	},

	updateWifiEnhancerUI: function() {
		const pill = document.getElementById('ex-enhancer-pill');
		const summary = document.getElementById('ex-enhancer-summary');
		const btn = document.getElementById('ex-enhancer-btn');
		if (!pill || !summary) return;

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-status']).then(function(res) {
			if (res.code !== 0 || !res.stdout) return;
			let data;
			try { data = JSON.parse(res.stdout); } catch(e) { return; }

			window._arkWifiEnhancerData = data;

			if (data.has_wnm) {
				setPill('ex-enhancer-pill', 'online', _t('MOTOR PRO ATIVO (802.11v WNM)'));
				summary.textContent = _t('Ativo • Daemon %s com 802.11v WNM, BSS Transition e anti-queda (disassoc_low_ack=0).').replace('%s', data.current_pkg || 'wpad-mbedtls');
				if (btn) {
					btn.style.display = 'inline-block';
					btn.textContent = _t('🔍 Diagnóstico do Motor');
					btn.className = 'ex-mini-button';
				}
			} else if (data.capable) {
				setPill('ex-enhancer-pill', 'warning', _t('UPGRADE DISPONÍVEL (1 CLIQUE)'));
				summary.textContent = _t('Elegível • Hardware potente (%s MB RAM • %s MB Flash livres). Motor avançado pronto para instalação.')
					.replace('%s', data.ram_total_mb)
					.replace('%s', data.flash_free_mb);
				if (btn) {
					btn.style.display = 'inline-block';
					btn.textContent = _t('🚀 Turbinar Motor Wi-Fi');
					btn.className = 'ex-mini-button cbi-button-positive';
				}
			} else {
				setPill('ex-enhancer-pill', 'standby', _t('MODO COMPACTO (SEGURANÇA RAM)'));
				summary.textContent = _t('Preservado • wpad-basic mantido para resguardar memória e evitar instabilidade em hardware compacto.');
				if (btn) {
					btn.style.display = 'inline-block';
					btn.textContent = _t('ℹ️ Detalhes do Hardware');
					btn.className = 'ex-mini-button';
				}
			}
		}).catch(function(){});
	},

	showWifiEnhancerModal: function() {
		const self = this;
		let pollInterval = null;

		const closeModal = function() {
			if (pollInterval) {
				clearInterval(pollInterval);
				pollInterval = null;
			}
			ui.hideModal();
		};

		ui.showModal(_t('Motor Avançado Wi-Fi — Smart Enhancer'), [
			E('p', { class: 'spinning' }, [_t('Consultando diagnóstico de hardware e status do daemon Wi-Fi…')])
		]);

		fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-status']).then(function(res) {
			let data = {};
			try { data = JSON.parse(res.stdout || '{}'); } catch(e) {}

			const steps = [
				{ id: 1, name: _t('Validação de Hardware (RAM e Armazenamento Flash)') },
				{ id: 2, name: _t('Teste de Conectividade com Repositórios OpenWrt') },
				{ id: 3, name: _t('Catálogo de Pacotes e Remoção de Restrições') },
				{ id: 4, name: _t('Download e Instalação do wpad-mbedtls') },
				{ id: 5, name: _t('Validação da Integridade do hostapd') },
				{ id: 6, name: _t('Sincronização 802.11v BSS Transition & Anti-Queda') },
				{ id: 7, name: _t('Conclusão e Reinicialização Suave do Wi-Fi') }
			];

			const stepItems = steps.map(function(s) {
				return E('li', {
					id: 'enhancer-step-' + s.id,
					style: 'display: flex; align-items: center; gap: 8px; margin-bottom: 6px; font-size: 13px; color: #94a3b8;'
				}, [
					E('span', { class: 'step-icon', style: 'font-family: monospace; font-weight: bold; width: 18px; text-align: center;' }, ['○']),
					E('span', {}, [s.id + '. ' + s.name])
				]);
			});

			const stepperList = E('ul', { style: 'list-style: none; padding-left: 0; margin: 12px 0;' }, stepItems);

			const progressBar = E('div', {
				id: 'enhancer-modal-progress-bar',
				style: 'background: linear-gradient(90deg, #10b981, #06b6d4); height: 100%; width: ' + (data.progress || (data.has_wnm ? 100 : 0)) + '%; transition: width 0.4s ease;'
			});

			const progressContainer = E('div', {
				style: 'background: rgba(255,255,255,0.08); border-radius: 6px; overflow: hidden; height: 10px; margin: 14px 0 8px;'
			}, [progressBar]);

			const stageBadge = E('span', {
				id: 'enhancer-modal-stage-badge',
				class: 'ex-pill ' + (data.has_wnm ? 'online' : (data.capable ? 'warning' : 'standby')),
				style: 'font-size: 11px;'
			}, [data.stage_num > 0 ? _t('Etapa %s/7: %s').replace('%s', data.stage_num).replace('%s', _t(data.stage || '')) : (data.has_wnm ? _t('MOTOR PRO ATIVO') : _t('PRONTO'))]);

			const msgText = E('p', {
				id: 'enhancer-modal-msg',
				class: 'ex-muted',
				style: 'margin: 6px 0 14px; font-size: 12px; min-height: 18px;'
			}, [data.message ? _t(data.message) : _t('Pronto para iniciar a promoção para o motor Wi-Fi completo.')]);

			const btnStart = E('button', {
				class: 'btn cbi-button cbi-button-positive',
				style: 'font-weight: 700;'
			}, [_t('🚀 Iniciar Upgrade Automático')]);

			const btnCancel = E('button', {
				class: 'btn cbi-button cbi-button-neutral',
				click: closeModal
			}, [_t('Fechar')]);

			const updateStepperUI = function(d) {
				if (progressBar) progressBar.style.width = (d.progress || (d.has_wnm ? 100 : 0)) + '%';
				if (stageBadge) {
					stageBadge.textContent = d.stage_num > 0 ? _t('Etapa %s/7: %s').replace('%s', d.stage_num).replace('%s', _t(d.stage || '')) : (d.has_wnm || d.state === 'completed' ? _t('MOTOR PRO ATIVO') : _t('PRONTO'));
					stageBadge.className = 'ex-pill ' + (d.state === 'failed' ? 'danger' : (d.has_wnm || d.state === 'completed' ? 'online' : 'warning'));
				}
				if (msgText) msgText.textContent = d.message ? _t(d.message) : '';

				steps.forEach(function(s) {
					const el = document.getElementById('enhancer-step-' + s.id);
					if (!el) return;
					const icon = el.querySelector('.step-icon');
					if (s.id < d.stage_num || ((d.has_wnm || d.state === 'completed') && (d.stage_num === 0 || s.id <= 7))) {
						el.style.color = '#10b981';
						el.style.fontWeight = 'normal';
						if (icon) icon.textContent = '✓';
					} else if (s.id === d.stage_num) {
						if (d.state === 'failed') {
							el.style.color = '#ef4444';
							el.style.fontWeight = 'bold';
							if (icon) icon.textContent = '✗';
						} else {
							el.style.color = '#38bdf8';
							el.style.fontWeight = 'bold';
							if (icon) icon.textContent = '▶';
						}
					} else {
						el.style.color = '#64748b';
						el.style.fontWeight = 'normal';
						if (icon) icon.textContent = '○';
					}
				});
			};

			const startUpgrade = function() {
				btnStart.disabled = true;
				btnStart.textContent = _t('Executando Upgrade…');
				btnCancel.disabled = true;

				fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-upgrade']).then(function(r) {
					if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao iniciar upgrade do motor Wi-Fi'));
					pollInterval = setInterval(function() {
						if (!document.body.contains(msgText)) {
							clearInterval(pollInterval);
							pollInterval = null;
							return;
						}
						fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-status']).then(function(pRes) {
							if (!document.body.contains(msgText)) {
								clearInterval(pollInterval);
								pollInterval = null;
								return;
							}
							let pData = {};
							try { pData = JSON.parse(pRes.stdout || '{}'); } catch(e) {}
							updateStepperUI(pData);

							if (pData.state === 'completed') {
								clearInterval(pollInterval);
								pollInterval = null;
								btnStart.style.display = 'none';
								btnCancel.disabled = false;
								btnCancel.textContent = _t('Concluído (Fechar)');
								self.updateWifiEnhancerUI();
							} else if (pData.state === 'failed') {
								clearInterval(pollInterval);
								pollInterval = null;
								btnStart.disabled = false;
								btnStart.textContent = _t('Tentar Novamente');
								btnCancel.disabled = false;
							}
						}).catch(function(){});
					}, 1000);
				}).catch(function(err) {
					btnStart.disabled = false;
					btnStart.textContent = _t('Tentar Novamente');
					btnCancel.disabled = false;
					if (msgText) msgText.textContent = _t('Falha ao iniciar comando: %s').replace('%s', _t(err.message));
				});
			};

			btnStart.addEventListener('click', startUpgrade);

			const hardwareCard = E('div', {
				style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(130px, 1fr)); gap: 10px; margin-bottom: 14px; background: rgba(15, 23, 42, 0.4); padding: 12px; border-radius: 8px; border: 1px solid rgba(255,255,255,0.08); font-size: 12px;'
			}, [
				E('div', {}, [ E('span', { class: 'ex-muted' }, [_t('Memória RAM:')]), E('br'), E('strong', {}, [data.ram_total_mb + ' MB']) ]),
				E('div', {}, [ E('span', { class: 'ex-muted' }, [_t('Flash Livre:')]), E('br'), E('strong', {}, [data.flash_free_mb + ' MB']) ]),
				E('div', {}, [ E('span', { class: 'ex-muted' }, [_t('Pacote Atual:')]), E('br'), E('strong', {}, [data.current_pkg || 'wpad-basic']) ]),
				E('div', {}, [ E('span', { class: 'ex-muted' }, ['802.11v WNM:']), E('br'), E('strong', { style: 'color:' + (data.has_wnm ? '#10b981' : '#f59e0b') }, [data.has_wnm ? _t('Ativo (Pro)') : _t('Inativo (Basic)')]) ])
			]);

			const modalContent = [
				hardwareCard,
				E('div', { style: 'display:flex; justify-content:space-between; align-items:center;' }, [
					E('strong', { style: 'font-size: 13px;' }, [_t('Progresso de Execução da Migração:')]),
					stageBadge
				]),
				progressContainer,
				msgText,
				stepperList,
				E('div', { class: 'right', style: 'margin-top: 16px;' }, [
					btnCancel, ' ',
					(data.has_wnm ? '' : (data.capable ? btnStart : ''))
				])
			];

			ui.showModal(_t('Motor Avançado Wi-Fi — Smart Enhancer'), modalContent);
			updateStepperUI(data);
		}).catch(function(err) {
			ui.showModal(_t('Motor Avançado Wi-Fi — Smart Enhancer'), [
				E('p', { class: 'alert-message danger' }, [_t('Erro ao consultar status: %s').replace('%s', _t(err.message))]),
				E('div', { class: 'right' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])
				])
			]);
		});
	},

	showSatelliteWizardModal: function() {
		const closeModal = function() { ui.hideModal(); };
		const loadingBody = [
			E('p', { class: 'spinning' }, [_t('Consultando topologia de rede e procurando roteador principal…')])
		];
		ui.showModal(_t('📡 Assistente de Roteador Secundário (Ponto Adicional de Wi-Fi)'), loadingBody);

		fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-satellite-discover']).then(L.bind(function(r) {
			let d = {};
			try { d = JSON.parse(r.stdout || '{}'); } catch(e) {}

			const gw = d.gateway || '192.168.1.1';
			const reachable = !!d.reachable;
			const currentRole = d.current_role || 'master';
			const suggestedSatIp = d.suggested_sat_ip || '192.168.1.2';
			const isAlreadySatellite = (currentRole === 'satellite' || currentRole === 'secondary');
			const activeBackhaul = (d.backhaul === 'air') ? 'air' : 'cable';
			const activeIpMode = (d.ip_mode === 'dhcp') ? 'dhcp' : 'static';

			const masterIpInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				value: gw,
				placeholder: '192.168.1.1',
				style: 'width: 100%; font-family: monospace; font-weight: 600;'
			});

			const backhaulSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; font-weight: 600;' }, [
				E('option', { value: 'cable' }, [_t('🔌 Cabo de Rede (Backhaul Ethernet Gigabit - Recomendado)')]),
				E('option', { value: 'air' }, [_t('📶 Sem Fio (Enlace Mesh 802.11s pelo Ar)')])
			]);
			backhaulSelect.value = activeBackhaul;

			const ipModeSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; font-weight: 600;' }, [
				E('option', { value: 'static' }, [_t('📌 IP Estático Recomendado (Ex: %s)').replace('%s', suggestedSatIp)]),
				E('option', { value: 'dhcp' }, [_t('🔄 IP Automático (DHCP Cliente do Mestre)')])
			]);
			ipModeSelect.value = activeIpMode;

			const satIpInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				value: (isAlreadySatellite && d.current_lan_ip) ? d.current_lan_ip : suggestedSatIp,
				placeholder: '192.168.1.2',
				style: 'width: 100%; font-family: monospace; font-weight: 600;'
			});

			const satNetmaskInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				value: d.netmask || '255.255.255.0',
				placeholder: '255.255.255.0',
				style: 'width: 100%; font-family: monospace; font-weight: 600;'
			});

			const satGatewayInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				value: d.gateway || gw,
				placeholder: '192.168.1.1',
				style: 'width: 100%; font-family: monospace; font-weight: 600;'
			});

			const satDnsInput = E('input', {
				class: 'cbi-input-text',
				type: 'text',
				value: d.dns || (gw + ', 1.1.1.1'),
				placeholder: '192.168.1.1, 1.1.1.1',
				style: 'width: 100%; font-family: monospace; font-weight: 600;'
			});

			masterIpInput.addEventListener('input', function() {
				const val = masterIpInput.value.trim();
				satGatewayInput.value = val;
				satDnsInput.value = val + ', 1.1.1.1';
			});

			const satIpRow = E('div', { id: 'ex-sat-ip-row', style: 'margin-top: 10px; display: ' + (activeIpMode === 'static' ? 'grid' : 'none') + '; gap: 10px; background: rgba(0,0,0,0.18); padding: 12px; border-radius: 8px;' }, [
				E('div', {}, [
					E('strong', { style: 'display: block; font-size: 13px; margin-bottom: 4px; color: #38bdf8;' }, [_t('IP deste Roteador Secundário (IP do Aparelho)')]),
					satIpInput,
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px;' }, [_t('Endereço fixo e exclusivo para você acessar o painel deste aparelho na sua rede.')])
				]),
				E('div', { style: 'display: grid; grid-template-columns: 1fr 1fr; gap: 10px;' }, [
					E('div', {}, [
						E('strong', { style: 'display: block; font-size: 12px; margin-bottom: 4px;' }, [_t('Máscara de Rede')]),
						satNetmaskInput,
						E('small', { class: 'ex-muted' }, [_t('Padrão: 255.255.255.0 (/24).')])
					]),
					E('div', {}, [
						E('strong', { style: 'display: block; font-size: 12px; margin-bottom: 4px;' }, [_t('Gateway Padrão (Roteador Principal)')]),
						satGatewayInput,
						E('small', { class: 'ex-muted' }, [_t('IP onde a internet chega.')])
					])
				]),
				E('div', {}, [
					E('strong', { style: 'display: block; font-size: 12px; margin-bottom: 4px;' }, [_t('Servidores DNS')]),
					satDnsInput,
					E('small', { class: 'ex-muted' }, [_t('Permite a este roteador consultar relógio NTP e verificar atualizações.')])
				])
			]);

			ipModeSelect.addEventListener('change', function() {
				satIpRow.style.display = (ipModeSelect.value === 'static') ? 'grid' : 'none';
			});

			// Wi-Fi credentials
			const ssid2gInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.ssid_2g || '', placeholder: _t('Nome da rede 2.4G'), style: 'width: 100%;' });
			const key2gInput = E('input', { class: 'cbi-input-text', type: 'password', value: d.key_2g || '', placeholder: _t('Senha do Wi-Fi 2.4G'), style: 'width: 100%;' });

			const ssid5gInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.ssid_5g || '', placeholder: _t('Nome da rede 5G'), style: 'width: 100%;' });
			const key5gInput = E('input', { class: 'cbi-input-text', type: 'password', value: d.key_5g || '', placeholder: _t('Senha do Wi-Fi 5G'), style: 'width: 100%;' });

			const mobDomainInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.mobility_domain || 'a1b2', maxlength: 4, placeholder: 'a1b2', style: 'width: 100%; max-width: 120px; font-family: monospace; font-weight: 700; text-transform: lowercase;' });
			const targetChannel5gInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.channel_5g || '', placeholder: _t('Ex: 149 (cabo) ou canal do Mestre (sem fio)'), style: 'width: 100%; font-family: monospace; font-weight: 600;' });
			const targetChannel2gInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.channel_2g || '', placeholder: _t('Ex: 11 ou 6 (canal oposto ao Mestre)'), style: 'width: 100%; font-family: monospace; font-weight: 600;' });
			let importedMasterData = null;
			let importedEnc2g = '';
			let importedEnc5g = '';
			let importedPmf2g = '';
			let importedPmf5g = '';
			const syncAllLanCheckbox = E('input', { type: 'checkbox', id: 'ex-sat-sync-all-lan', checked: false });

			// Wi-Fi transmit power profile
			const txPowerSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; font-weight: 600;' }, [
				E('option', { value: 'low' }, [_t('🟢 Baixa / Fundo da Casa (12 dBm no 2.4G / 14 dBm no 5G) — Ideal para cômodo próximo sem vazar para a sala')]),
				E('option', { value: 'balanced' }, [_t('🟡 Balanceada Anti-Sobreposição (17 dBm no 2.4G / 24 dBm no 5G — Recomendado)')]),
				E('option', { value: 'max' }, [_t('🔴 Máxima (Padrão do Hardware — Alcance total sem restrições)')])
			]);
			txPowerSelect.value = (d.txpower_mode === 'low' || d.txpower_mode === 'max') ? d.txpower_mode : 'balanced';

			// Wireless Mesh backhaul options (only shown when backhaulSelect is 'air')
			const meshIdInput = E('input', { class: 'cbi-input-text', type: 'text', value: d.mesh_id || 'ark-mesh', placeholder: 'ark-mesh', maxlength: 32, style: 'width: 100%;' });
			const meshKeyInput = E('input', { class: 'cbi-input-text', type: 'password', value: d.mesh_key || '', placeholder: _t('Senha Mesh WPA3 (mínimo 8 caracteres)'), maxlength: 63, style: 'width: 100%;' });
			const pairTokenInput = E('input', { class: 'cbi-input-text', type: 'text', value: '', placeholder: _t('Código de pareamento gerado no Mestre (3 min)'), maxlength: 32, style: 'width: 100%; max-width: 260px; font-family: monospace; font-weight: 700;' });

			const channelStatusNote = E('div', { id: 'ex-sat-channel-status-note', style: 'display: none; margin-top: 8px; padding: 8px 12px; background: rgba(34, 197, 94, 0.12); border: 1px solid rgba(34, 197, 94, 0.35); border-radius: 6px; font-size: 12px;' });
			const scanResultContainer = E('div', { id: 'ex-sat-scan-results', style: 'margin-top: 8px; display: grid; gap: 6px;' });
			const scanBtn = E('button', {
				class: 'btn cbi-button cbi-button-action',
				type: 'button',
				style: 'font-size: 12px; font-weight: 700;'
			}, [_t('🔍 Escanear Redes do Mestre no Ar')]);

			const importMasterBtn = E('button', {
				id: 'ex-sat-pull-master-btn',
				class: 'btn cbi-button cbi-button-action',
				type: 'button',
				style: 'font-size: 11.5px; font-weight: 700; background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important; padding: 3px 12px; border-radius: 6px;'
			}, [_t('📥 Importar Dados do Mestre')]);

			const importStatusBox = E('div', { style: 'margin-top: 8px;' });
			const importSyncCard = E('div', {
				id: 'ex-sat-import-sync-card',
				style: 'display: block; margin-bottom: 12px; padding: 10px 12px; border-radius: 8px; background: rgba(56, 189, 248, 0.06); border: 1px solid rgba(56, 189, 248, 0.22);'
			}, [
				E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;' }, [
					E('span', { style: 'font-size: 11.5px; font-weight: 600;' }, [_t('🔑 Código do Mestre:')]),
					pairTokenInput
				]),
				importStatusBox
			]);

			const triggerImportMaster = function() {
				const targetIp = masterIpInput.value.trim() || '192.168.1.1';
				const pairTok = pairTokenInput.value.trim();
				importMasterBtn.disabled = true;
				importMasterBtn.textContent = _t('⏳ Buscando no Mestre…');
				importSyncCard.style.display = 'block';
				importSyncCard.style.background = 'rgba(56, 189, 248, 0.08)';
				importSyncCard.style.border = '1px solid rgba(56, 189, 248, 0.3)';
				importStatusBox.replaceChildren(
					E('p', { class: 'spinning', style: 'margin: 0; font-size: 12px; color: #38bdf8;' }, [
						_t('Consultando configurações Wi-Fi e Mesh no Roteador Mestre (%s)…').replace('%s', targetIp)
					])
				);

				const pullArgs = ['wifi-mesh-satellite-pull-master', targetIp];
				if (pairTok) pullArgs.push(pairTok);
				return fs.exec('/usr/sbin/equipe-dashboard-control', pullArgs).then(function(res) {
					importMasterBtn.disabled = false;
					importMasterBtn.textContent = _t('📥 Importar Dados do Mestre');
					let data = null;
					try {
						if (res && res.stdout) {
							data = JSON.parse(res.stdout.trim());
						}
					} catch (e) {
						data = null;
					}

					if (!data || !data.ok) {
						const errMsg = (data && data.error) ? _t(data.error) : ((res && res.stderr) ? _t(res.stderr) : _t('Não foi possível contatar o Mestre no IP %s. Verifique se o cabo está conectado ou se o enlace Wi-Fi foi estabelecido.').replace('%s', targetIp));
						importSyncCard.style.background = 'rgba(239, 68, 68, 0.1)';
						importSyncCard.style.border = '1px solid rgba(239, 68, 68, 0.35)';
						importStatusBox.replaceChildren(E('div', {}, [
							E('strong', { style: 'color: #ef4444; font-size: 12.5px; display: block; margin-bottom: 4px;' }, [_t('⚠️ Falha ao Importar do Mestre')]),
							E('p', { class: 'ex-muted', style: 'margin: 0 0 8px; font-size: 11.5px; line-height: 1.4;' }, [errMsg]),
							E('button', {
								class: 'btn cbi-button cbi-button-neutral',
								type: 'button',
								style: 'font-size: 11px;',
								click: function() { triggerImportMaster(); }
							}, [_t('🔄 Tentar Novamente')])
						]));
						return;
					}

					importedMasterData = data;
					const masterLanSsids = Array.isArray(data.lan_ssids) ? data.lan_ssids : [];
					const uniqueMasterNames = [];
					masterLanSsids.forEach(function(item) {
						if (item && item.ssid && uniqueMasterNames.indexOf(item.ssid) === -1) {
							uniqueMasterNames.push(item.ssid);
						}
					});
					syncAllLanCheckbox.checked = (masterLanSsids.length > 0);
					const applyOptimalChannels = function() {
						const isCableMode = (backhaulSelect.value !== 'air');
						if (isCableMode) {
							if (data.suggested_cable_chan_5g) targetChannel5gInput.value = String(data.suggested_cable_chan_5g);
						} else if (data.chan_5g) {
							targetChannel5gInput.value = String(data.chan_5g);
						}
						if (data.suggested_cable_chan_2g) targetChannel2gInput.value = String(data.suggested_cable_chan_2g);
					};

					importSyncCard.style.background = 'rgba(56, 189, 248, 0.1)';
					importSyncCard.style.border = '1px solid rgba(56, 189, 248, 0.45)';
					importSyncCard.innerHTML = '';

					const choiceBox = E('div', { style: 'display: grid; gap: 8px;' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [
							E('strong', { style: 'color: #38bdf8; font-size: 13px;' }, [_t('📥 Dados do Roteador Mestre Obtidos com Sucesso!')]),
							E('span', { class: 'ex-pill online', style: 'font-size: 10px; padding: 1px 6px;' }, [_t('SINCRONIZADO')])
						]),
						E('div', { style: 'padding: 8px 10px; background: rgba(0,0,0,0.25); border-radius: 6px; font-size: 11.5px; display: grid; gap: 4px;' }, [
							E('div', {}, [
								E('span', { class: 'ex-muted' }, [_t('Wi-Fi 5 GHz no Mestre: ')]),
								E('strong', { style: 'color: #f8fafc;' }, [data.ssid_5g || _t('(não configurado)')]),
								data.chan_5g ? E('span', { class: 'ex-muted', style: 'margin-left: 6px;' }, [data.enc_5g ? _t('(Canal %s • %s)').replace('%s', data.chan_5g).replace('%s', data.enc_5g) : _t('(Canal %s)').replace('%s', data.chan_5g)]) : ''
							]),
							E('div', {}, [
								E('span', { class: 'ex-muted' }, [_t('Wi-Fi 2.4 GHz no Mestre: ')]),
								E('strong', { style: 'color: #f8fafc;' }, [data.ssid_2g || _t('(não configurado)')]),
								data.chan_2g ? E('span', { class: 'ex-muted', style: 'margin-left: 6px;' }, [data.enc_2g ? _t('(Canal %s • %s)').replace('%s', data.chan_2g).replace('%s', data.enc_2g) : _t('(Canal %s)').replace('%s', data.chan_2g)]) : ''
							]),
							uniqueMasterNames.length > 1 ? E('div', {}, [
								E('span', { class: 'ex-muted' }, [_t('Redes LAN encontradas no Mestre: ')]),
								E('strong', { style: 'color: #34d399;' }, [uniqueMasterNames.join(', ')])
							]) : '',
							(data.suggested_cable_chan_5g || data.suggested_cable_chan_2g) ? E('div', {}, [
								E('span', { class: 'ex-muted' }, [_t('Canais anti-interferência sugeridos (Cabo): ')]),
								E('code', { style: 'color: #22c55e; font-weight: 700;' }, [_t('5G Canal %s • 2.4G Canal %s').replace('%s', data.suggested_cable_chan_5g || '149').replace('%s', data.suggested_cable_chan_2g || '11')])
							]) : '',
							E('div', {}, [
								E('span', { class: 'ex-muted' }, [_t('Roaming 802.11r (Mobility Domain): ')]),
								E('code', { style: 'color: #38bdf8; font-weight: 700;' }, [data.mobility_domain || 'a1b2']),
								E('span', { class: 'ex-muted', style: 'margin-left: 8px;' }, [_t('• Enlace Mesh: ')]),
								E('code', { style: 'color: #38bdf8;' }, [data.mesh_id || 'ark-mesh'])
							])
						]),
						uniqueMasterNames.length > 1 ? E('label', { style: 'display: flex; align-items: center; gap: 8px; font-size: 12px; cursor: pointer; padding: 6px 8px; border-radius: 6px; background: rgba(16, 185, 129, 0.1); border: 1px solid rgba(16, 185, 129, 0.3);' }, [
							syncAllLanCheckbox,
							E('span', {}, [_t('Clonar todas as redes Wi-Fi LAN do Mestre (criptografia e isolamento): '), E('strong', {}, [uniqueMasterNames.join(' + ')])])
						]) : '',
						E('p', { style: 'margin: 4px 0 2px; font-size: 12.5px; font-weight: 600; color: #f8fafc; line-height: 1.4;' }, [
							_t('Deseja manter o mesmo nome de Wi-Fi e a mesma senha do Mestre neste ponto adicional?')
						]),
						E('p', { class: 'ex-muted', style: 'margin: 0 0 6px; font-size: 11.5px; line-height: 1.45;' }, [
							'• ', E('strong', {}, [_t('Sim (Mesh Unificado Recomendado)')]), _t(': Seus celulares, smart TVs e computadores usarão a mesma rede em toda a residência e alternarão de roteador sem travar vídeos ou chamadas (Roaming Rápido 802.11k/v/r).'),
							E('br'),
							'• ', E('strong', {}, [_t('Não (Nome/Senha Diferente)')]), _t(': Este aparelho transmitirá um nome ou senha exclusivo de sua escolha, mas continuará conectado e recebendo internet do Mestre.')
						]),
						E('div', { style: 'display: flex; gap: 8px; flex-wrap: wrap; margin-top: 4px;' }, [
							E('button', {
								class: 'btn cbi-button cbi-button-action',
								type: 'button',
								style: 'font-size: 11.5px; font-weight: 750; background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important; padding: 6px 14px;',
								click: function() {
									if (data.ssid_5g) ssid5gInput.value = data.ssid_5g;
									if (data.key_5g) key5gInput.value = data.key_5g;
									if (data.ssid_2g) ssid2gInput.value = data.ssid_2g;
									if (data.key_2g) key2gInput.value = data.key_2g;
									importedEnc2g = data.enc_2g || '';
									importedEnc5g = data.enc_5g || '';
									importedPmf2g = data.ieee80211w_2g || '';
									importedPmf5g = data.ieee80211w_5g || '';
									applyOptimalChannels();
									if (data.mobility_domain) mobDomainInput.value = data.mobility_domain;
									if (data.mesh_id) meshIdInput.value = data.mesh_id;
									if (data.mesh_key) meshKeyInput.value = data.mesh_key;

									importSyncCard.style.background = 'rgba(34, 197, 94, 0.12)';
									importSyncCard.style.border = '1px solid rgba(34, 197, 94, 0.4)';
									importSyncCard.innerHTML = '';
									importSyncCard.appendChild(E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [
										E('span', { style: 'color: #22c55e; font-size: 12px; font-weight: 700;' }, [
											_t('✔ Wi-Fi Unificado configurado! Nomes, senhas, criptografia, canais otimizados e roaming 802.11r sincronizados com o Mestre.')
										]),
										E('button', {
											class: 'btn cbi-button cbi-button-neutral',
											type: 'button',
											style: 'font-size: 10px; padding: 2px 6px;',
											click: function() { importSyncCard.style.display = 'none'; }
										}, [_t('✕ Fechar')])
									]));
								}
							}, [_t('🚀 Sim, Usar Mesmo Wi-Fi e Mesma Senha (Recomendado)')]),
							E('button', {
								class: 'btn cbi-button cbi-button-neutral',
								type: 'button',
								style: 'font-size: 11.5px; font-weight: 600; padding: 6px 14px;',
								click: function() {
									syncAllLanCheckbox.checked = false;
									importedEnc2g = data.enc_2g || '';
									importedEnc5g = data.enc_5g || '';
									importedPmf2g = data.ieee80211w_2g || '';
									importedPmf5g = data.ieee80211w_5g || '';
									applyOptimalChannels();
									if (data.mobility_domain) mobDomainInput.value = data.mobility_domain;
									if (data.mesh_id) meshIdInput.value = data.mesh_id;
									if (data.mesh_key) meshKeyInput.value = data.mesh_key;
									if (!ssid5gInput.value) {
										ssid5gInput.value = (data.ssid_5g ? (data.ssid_5g + '_Ponto2') : 'ARK_Router_5G');
									}
									if (!ssid2gInput.value) {
										ssid2gInput.value = (data.ssid_2g ? (data.ssid_2g + '_Ponto2') : 'ARK_Router_2.4G');
									}

									importSyncCard.style.background = 'rgba(56, 189, 248, 0.1)';
									importSyncCard.style.border = '1px solid rgba(56, 189, 248, 0.35)';
									importSyncCard.innerHTML = '';
									importSyncCard.appendChild(E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [
										E('span', { style: 'color: #38bdf8; font-size: 12px; font-weight: 700;' }, [
											_t('✏️ Canais e enlace técnico sincronizados. Digite abaixo o nome e a senha desejados para este roteador.')
										]),
										E('button', {
											class: 'btn cbi-button cbi-button-neutral',
											type: 'button',
											style: 'font-size: 10px; padding: 2px 6px;',
											click: function() { importSyncCard.style.display = 'none'; }
										}, [_t('✕ Fechar')])
									]));
									ssid5gInput.focus();
								}
							}, [_t('✏️ Não, Usar Nome ou Senha Diferentes neste Aparelho')])
						])
					]);

					importSyncCard.appendChild(choiceBox);
				}).catch(function(err) {
					importMasterBtn.disabled = false;
					importMasterBtn.textContent = _t('📥 Importar Dados do Mestre');
					importSyncCard.style.background = 'rgba(239, 68, 68, 0.1)';
					importSyncCard.style.border = '1px solid rgba(239, 68, 68, 0.35)';
					importSyncCard.innerHTML = '';
					importSyncCard.appendChild(E('p', { class: 'ex-muted', style: 'margin: 0; font-size: 11.5px; color: #ef4444;' }, [
						_t('Erro ao buscar dados do Mestre: %s').replace('%s', _t(err && err.message || err))
					]));
				});
			};

			importMasterBtn.addEventListener('click', triggerImportMaster);

			const viewInstance = this;
			const isMeshNet = function(net) {
				if (!net) return false;
				const mode = (net.mode || '').toLowerCase();
				const ssid = (net.ssid || '').toLowerCase();
				return mode.indexOf('mesh') >= 0 || ssid.indexOf('mesh') >= 0;
			};

			const selectMasterMeshLink = function(meshNet, regularList, list2) {
				meshIdInput.value = meshNet.ssid || 'ark-mesh';
				const chan = String(meshNet.channel || '');
				targetChannel5gInput.value = chan;

				let matchedAP = null;
				if (meshNet.bssid) {
					const baseMac = meshNet.bssid.substring(0, 14).toLowerCase();
					const candidates = (regularList || []).filter(function(n) {
						if (!n || !n.bssid) return false;
						const isSame = (n.bssid.toLowerCase().substring(0, 14) === baseMac && String(n.channel) === chan);
						if (!isSame) return false;
						const s = (n.ssid || '').toLowerCase();
						return s.indexOf('visitante') === -1 && s.indexOf('guest') === -1 && s.indexOf('tv') === -1;
					});
					if (candidates.length) {
						matchedAP = candidates.find(function(c) { return /_?5G$/i.test(c.ssid); }) || candidates[0];
					}
				}
				if (!matchedAP && regularList && regularList.length) {
					const nonGuests = regularList.filter(function(n) {
						const s = (n.ssid || '').toLowerCase();
						return s.indexOf('visitante') === -1 && s.indexOf('guest') === -1 && s.indexOf('tv') === -1 && String(n.channel) === chan;
					});
					if (nonGuests.length) matchedAP = nonGuests[0];
				}

				if (matchedAP) {
					if (!ssid5gInput.value || ssid5gInput.value === 'ARK_Router_5G' || ssid5gInput.value === 'ARK Router 5G') {
						ssid5gInput.value = matchedAP.ssid;
					}
					if (!ssid2gInput.value || ssid2gInput.value === 'ARK_Router_2.4G' || ssid2gInput.value === 'ARK Router') {
						const baseName = (matchedAP.ssid || '').replace(/_?5G$/i, '').replace(/-5G$/i, '');
						let matched2g = null;
						if (Array.isArray(list2)) {
							matched2g = list2.find(function(n) { return n && n.ssid && n.ssid.indexOf(baseName) === 0; });
						}
						ssid2gInput.value = matched2g ? matched2g.ssid : (baseName || ssid5gInput.value);
					}
				}

				const sig = Number(meshNet.signal) || -80;
				let sigLabel = _t('Excelente');
				if (sig < -75) sigLabel = _t('Fraco (aproxime os nós)');
				else if (sig < -65) sigLabel = _t('Bom');

				channelStatusNote.style.display = 'block';
				channelStatusNote.innerHTML = '';
				channelStatusNote.appendChild(E('span', { style: 'color: #22c55e; font-weight: 700;' }, [_t('✔ Enlace Mesh Selecionado: %s').replace('%s', function() { return meshNet.ssid; })]));
				const detailText = matchedAP
					? _t(' • Canal 5G %s (%s dBm - %s) • Wi-Fi: %s').replace('%s', chan).replace('%s', sig).replace('%s', sigLabel).replace('%s', function() { return matchedAP.ssid; })
					: _t(' • Canal 5G %s (%s dBm - %s)').replace('%s', chan).replace('%s', sig).replace('%s', sigLabel);
				channelStatusNote.appendChild(E('span', { class: 'ex-muted', style: 'margin-left: 6px;' }, [detailText]));

				const quickPullBtn = E('button', {
					class: 'btn cbi-button cbi-button-action',
					type: 'button',
					style: 'font-size: 11px; margin-top: 6px; display: inline-flex; align-items: center; gap: 4px; font-weight: 700; background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important;',
					click: function() {
						triggerImportMaster();
						const s4 = document.getElementById('ex-sat-section-4');
						if (s4) s4.scrollIntoView({ behavior: 'smooth' });
					}
				}, [_t('📥 Importar Wi-Fi e Senhas do Mestre Agora')]);
				channelStatusNote.appendChild(E('div', { style: 'margin-top: 6px;' }, [quickPullBtn]));
			};

			const selectMasterNetwork = function(net, list2) {
				ssid5gInput.value = net.ssid || '';
				targetChannel5gInput.value = String(net.channel || '');

				if (!ssid2gInput.value || ssid2gInput.value === 'ARK_Router_2.4G') {
					const baseName = (net.ssid || '').replace(/_?5G$/i, '').replace(/-5G$/i, '');
					let matched2g = null;
					if (Array.isArray(list2)) {
						for (let i = 0; i < list2.length; i++) {
							if (list2[i] && list2[i].ssid && list2[i].ssid.indexOf(baseName) === 0) {
								matched2g = list2[i];
								break;
							}
						}
					}
					ssid2gInput.value = matched2g ? matched2g.ssid : baseName;
				}

				const sig = Number(net.signal) || -80;
				const chan = net.channel || '?';
				let sigLabel = _t('Excelente');
				if (sig < -75) sigLabel = _t('Fraco (aproxime os nós)');
				else if (sig < -65) sigLabel = _t('Bom');

				channelStatusNote.style.display = 'block';
				channelStatusNote.innerHTML = '';
				channelStatusNote.appendChild(E('span', { style: 'color: #22c55e; font-weight: 700;' }, [_t('✔ Mestre Selecionado: %s').replace('%s', function() { return net.ssid; })]));
				channelStatusNote.appendChild(E('span', { class: 'ex-muted', style: 'margin-left: 8px;' }, [_t('Canal 5G %s (%s dBm - %s) sintonizado automaticamente no rádio').replace('%s', chan).replace('%s', sig).replace('%s', sigLabel)]));
			};

			scanBtn.addEventListener('click', function() {
				scanBtn.disabled = true;
				scanBtn.textContent = _t('Escaneando frequências no ar…');
				scanResultContainer.innerHTML = '';
				scanResultContainer.appendChild(E('p', { class: 'spinning', style: 'margin: 6px 0; font-size: 12px;' }, [_t('Buscando redes de 5 GHz ao redor…')]));

				const topology = (viewInstance && viewInstance.currentData && viewInstance.currentData.wifiTopology) || (typeof wifiTopology === 'function' ? wifiTopology({}) : {});
				let scanDev5 = (topology && topology.scan5) || '';
				let scanDev2 = (topology && topology.scan2) || '';
				if (!scanDev5 && viewInstance && viewInstance.currentData && viewInstance.currentData.wirelessStatus) {
					const ws = viewInstance.currentData.wirelessStatus;
					Object.keys(ws).forEach(function(r) {
						const ifaces = (ws[r] && ws[r].interfaces) || [];
						ifaces.forEach(function(ifc) {
							if (ifc && ifc.ifname) {
								if (!scanDev5) scanDev5 = ifc.ifname;
								else if (!scanDev2) scanDev2 = ifc.ifname;
							}
						});
					});
				}
				if (!scanDev5) scanDev5 = 'phy1-ap0';
				if (!scanDev2) scanDev2 = 'phy0-ap0';

				Promise.all([
					safe(callScan(scanDev5), { results: [] }),
					safe(callScan(scanDev2), { results: [] })
				]).then(function(res) {
					scanBtn.disabled = false;
					scanBtn.textContent = _t('🔍 Escanear Redes do Mestre no Ar');
					scanResultContainer.innerHTML = '';

					const list5 = (res[0] && res[0].results) || [];
					const list2 = (res[1] && res[1].results) || [];

					const valid5 = list5.filter(function(n) { return n && n.ssid && n.ssid.trim(); });
					valid5.sort(function(a, b) { return (Number(b.signal) || -100) - (Number(a.signal) || -100); });

					const meshNetworks = valid5.filter(isMeshNet);
					const regularNetworks = valid5.filter(function(n) { return !isMeshNet(n); });

					const mockBtn = E('button', {
						class: 'btn cbi-button cbi-button-neutral',
						type: 'button',
						style: 'font-size: 11px;',
						click: function() {
							selectMasterMeshLink(
								{ ssid: 'ark-mesh', channel: 36, signal: -45, mode: 'Mesh Point', bssid: '76:5A:6F:50:61:77' },
								[{ ssid: 'CASA_ARK_5G', channel: 36, signal: -45, bssid: '70:5A:6F:50:61:77' }],
								list2
							);
						}
					}, [_t('🧪 Simular Enlace Mesh ark-mesh (Canal 36 / -45 dBm)')]);

					if (!valid5.length) {
						scanResultContainer.appendChild(E('div', {
							class: 'alert-message warning',
							style: 'font-size: 11.5px; margin: 4px 0;'
						}, [
							E('strong', {}, [_t('Nenhuma rede 5 GHz detectada no rádio no momento.')]),
							E('p', { style: 'margin: 3px 0 0;' }, [
								_t('Em ambiente de teste virtual (VM sem placa Wi-Fi física) ou se o Mestre estiver distante, você pode preencher o canal manualmente ou usar a simulação abaixo:')
							]),
							E('div', { style: 'margin-top: 6px;' }, [mockBtn])
						]));
						return;
					}

					const renderFilteredList = function(filterMode) {
						scanResultContainer.innerHTML = '';

						const filterHeader = E('div', { style: 'display: flex; gap: 8px; margin-bottom: 8px; flex-wrap: wrap; align-items: center;' }, [
							E('button', {
								class: 'btn cbi-button ' + (filterMode === 'mesh' ? 'cbi-button-action' : 'cbi-button-neutral'),
								type: 'button',
								style: 'font-size: 11px; padding: 3px 10px; font-weight: 700; border-radius: 6px;' + (filterMode === 'mesh' ? ' background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important;' : ''),
								click: function() { renderFilteredList('mesh'); }
							}, [_t('🔗 Apenas Enlaces Mesh (%s)').replace('%s', meshNetworks.length)]),
							E('button', {
								class: 'btn cbi-button ' + (filterMode === 'all' ? 'cbi-button-action' : 'cbi-button-neutral'),
								type: 'button',
								style: 'font-size: 11px; padding: 3px 10px; font-weight: 600; border-radius: 6px;' + (filterMode === 'all' ? ' background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important;' : ''),
								click: function() { renderFilteredList('all'); }
							}, [_t('🌐 Todas as Redes Wi-Fi (%s)').replace('%s', valid5.length)])
						]);

						scanResultContainer.appendChild(filterHeader);

						if (filterMode === 'mesh' && !meshNetworks.length) {
							scanResultContainer.appendChild(E('div', {
								class: 'alert-message warning',
								style: 'font-size: 11.5px; margin: 4px 0;'
							}, [
								E('strong', {}, [_t('Nenhum enlace Mesh 802.11s detectado no ar no momento.')]),
								E('p', { style: 'margin: 3px 0 0;' }, [
									_t('Certifique-se de que o Enlace Mesh Sem Fio (802.11s) está ativado no Roteador Principal. Você também pode visualizar todas as redes Wi-Fi normais ou simular:')
								]),
								E('div', { style: 'display: flex; gap: 6px; margin-top: 6px; flex-wrap: wrap;' }, [
									E('button', {
										class: 'btn cbi-button cbi-button-action',
										type: 'button',
										style: 'font-size: 11px;',
										click: function() { renderFilteredList('all'); }
									}, [_t('🌐 Ver Todas as Redes Wi-Fi (%s)').replace('%s', valid5.length)]),
									mockBtn
								])
							]));
							return;
						}

						const itemsToRender = (filterMode === 'mesh') ? meshNetworks : valid5;
						const seenSsid = {};

						itemsToRender.forEach(function(net) {
							if (seenSsid[net.ssid]) return;
							seenSsid[net.ssid] = true;

							const isMesh = isMeshNet(net);
							const sig = Number(net.signal) || -80;
							const chan = net.channel || '?';
							let sigColor = '#22c55e';
							let sigLabel = _t('Excelente');
							if (sig < -75) {
								sigColor = '#ef4444';
								sigLabel = _t('Fraco (aproxime os nós)');
							} else if (sig < -65) {
								sigColor = '#eab308';
								sigLabel = _t('Bom');
							}

							const borderStyle = isMesh
								? 'border: 1px solid rgba(56, 189, 248, 0.45); background: rgba(56, 189, 248, 0.08);'
								: 'border: 1px solid rgba(255,255,255,0.08); background: rgba(0,0,0,0.25);';

							const itemRow = E('div', {
								style: 'display: flex; justify-content: space-between; align-items: center; padding: 7px 12px; border-radius: 8px; cursor: pointer; margin-bottom: 4px; ' + borderStyle,
								click: function() {
									if (isMesh) {
										selectMasterMeshLink(net, regularNetworks, list2);
									} else {
										selectMasterNetwork(net, list2);
									}
								}
							}, [
								E('div', {}, [
									E('div', { style: 'display: flex; align-items: center; gap: 6px;' }, [
										E('strong', { style: 'font-size: 12.5px; color: ' + (isMesh ? '#38bdf8' : '#f8fafc') + ';' }, [(isMesh ? '🔗 ' : '') + net.ssid]),
										isMesh ? E('span', {
											class: 'ex-pill online',
											style: 'font-size: 10px; padding: 1px 6px; background: rgba(56, 189, 248, 0.2); color: #38bdf8; border: 1px solid rgba(56, 189, 248, 0.4); font-weight: 700;'
										}, [_t('Enlace 802.11s')]) : E('span', {
											class: 'ex-muted',
											style: 'font-size: 10px; padding: 1px 6px; background: rgba(255,255,255,0.05); border-radius: 4px;'
										}, [_t('Ponto de Acesso')])
									]),
									E('div', { style: 'display: flex; align-items: center; gap: 8px; margin-top: 2px;' }, [
										E('span', { class: 'ex-muted', style: 'font-size: 11px;' }, [_t('Canal %s').replace('%s', chan)]),
										net.bssid ? E('span', { class: 'ex-muted', style: 'font-size: 10px; font-family: monospace;' }, [net.bssid]) : ''
									])
								]),
								E('div', { style: 'display: flex; align-items: center; gap: 8px;' }, [
									E('span', { style: 'font-size: 11px; font-weight: 700; color: ' + sigColor + ';' }, [_t('%s dBm (%s)').replace('%s', sig).replace('%s', sigLabel)]),
									E('button', {
										class: 'btn cbi-button ' + (isMesh ? 'cbi-button-positive' : 'cbi-button-action'),
										type: 'button',
										style: 'font-size: 10.5px; padding: 3px 10px; font-weight: 700;' + (isMesh ? ' background: #0284c7 !important; border-color: #38bdf8 !important;' : '')
									}, [isMesh ? _t('Conectar a este Enlace') : _t('Usar Mestre')])
								])
							]);

							scanResultContainer.appendChild(itemRow);
						});
					};

					renderFilteredList(meshNetworks.length > 0 ? 'mesh' : 'all');
				}).catch(function(err) {
					scanBtn.disabled = false;
					scanBtn.textContent = _t('🔍 Escanear Redes do Mestre no Ar');
					scanResultContainer.innerHTML = '';
					scanResultContainer.appendChild(E('p', { class: 'ex-muted', style: 'font-size: 12px; color: #ef4444;' }, [_t('Falha ao varrer redes: %s').replace('%s', _t(err && err.message || err))]));
				});
			});

			const wirelessMeshRow = E('div', { id: 'ex-sat-wireless-mesh-fields', style: 'display: ' + (activeBackhaul === 'air' ? 'grid' : 'none') + '; margin-top: 10px; padding: 10px 12px; background: rgba(0,0,0,0.18); border-radius: 8px; gap: 8px;' }, [
				E('strong', { style: 'display: block; font-size: 13px; color: #38bdf8;' }, [_t('Parâmetros do Enlace Mesh Sem Fio (802.11s)')]),
				E('p', { class: 'ex-muted', style: 'font-size: 12px; margin: 2px 0 6px; line-height: 1.45;' }, [
					_t('Cria um canal privado direto pelo ar entre os roteadores (Backhaul em 5 GHz para máxima velocidade de até 1.2 Gbps). Ambos os roteadores continuam transmitindo suas redes Wi-Fi normais em 2.4 GHz e 5 GHz com Roaming Rápido (802.11k/v/r) para todos os seus celulares e computadores.')
				]),
				E('div', { style: 'margin-top: 4px;' }, [
					E('small', { class: 'ex-muted' }, [_t('Mesh ID (Nome do enlace privado entre roteadores):')]),
					meshIdInput
				]),
				E('div', { style: 'margin-top: 4px;' }, [
					E('small', { class: 'ex-muted' }, [_t('Chave secreta do enlace (WPA3-SAE):')]),
					meshKeyInput
				]),
				E('div', { style: 'margin-top: 10px; padding-top: 8px; border-top: 1px solid rgba(255,255,255,0.08); display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 6px;' }, [
					E('div', {}, [
						E('strong', { style: 'font-size: 12px; color: #38bdf8;' }, [_t('Sintonização Automática de Canal no Ar')]),
						E('p', { class: 'ex-muted', style: 'font-size: 11px; margin: 2px 0 0;' }, [_t('Escaneia e sintoniza no mesmo canal 5 GHz do Mestre para o Mesh fechar pelo ar.')])
					]),
					scanBtn
				]),
				scanResultContainer,
				channelStatusNote
			]);

			if (isAlreadySatellite && activeBackhaul === 'air') {
				channelStatusNote.style.display = 'block';
				channelStatusNote.innerHTML = '';
				channelStatusNote.appendChild(E('span', { style: 'color: #22c55e; font-weight: 700;' }, [_t('✔ Enlace Mesh 802.11s Ativo: %s').replace('%s', function() { return d.mesh_id || 'ark-mesh'; })]));
				const detailText = _t(' • Canal 5G %s • Conectado ao Mestre %s').replace('%s', d.channel_5g || '36').replace('%s', gw);
				channelStatusNote.appendChild(E('span', { class: 'ex-muted', style: 'margin-left: 6px;' }, [detailText]));
			}

			backhaulSelect.addEventListener('change', function() {
				const isAirSel = (backhaulSelect.value === 'air');
				wirelessMeshRow.style.display = isAirSel ? 'grid' : 'none';
				if (importedMasterData) {
					if (isAirSel && importedMasterData.chan_5g) {
						targetChannel5gInput.value = String(importedMasterData.chan_5g);
					} else if (!isAirSel && importedMasterData.suggested_cable_chan_5g) {
						targetChannel5gInput.value = String(importedMasterData.suggested_cable_chan_5g);
					}
				}
			});

			const body = [
				E('div', {
					class: reachable ? 'alert-message success' : 'alert-message warning',
					style: 'margin-bottom: 14px;'
				}, [
					E('h4', { style: 'margin-top: 0;' }, [reachable ? _t('✅ Roteador Principal Detectado') : _t('⚠️ Verificação de Conexão com o Mestre')]),
					E('p', { style: 'margin: 4px 0 0; line-height: 1.45;' }, [
						reachable
							? _t('Roteador Mestre respondendo no endereço %s. Conexão pronta para sincronização.').replace('%s', gw)
							: _t('O roteador principal não respondeu ao teste rápido no gateway. Conecte o cabo de rede vindo do Mestre ou confirme o IP manualmente abaixo.')
					])
				]),

				isAlreadySatellite ? E('div', { class: 'alert-message info', style: 'margin-bottom: 12px;' }, [
					E('strong', {}, [_t('Este roteador já está configurado como Roteador Secundário (Ponto Adicional).')]),
					E('p', { style: 'margin: 4px 0 0;' }, [_t('Para voltar a utilizá-lo como roteador principal (reativando DHCP e WAN), clique no botão de reversão abaixo.')])
				]) : '',

				E('div', { style: 'display: grid; gap: 12px;' }, [
					E('label', { class: 'ex-device-config-block' }, [
						E('strong', {}, [_t('1. IP do Roteador Principal (Mestre na Rede)')]),
						masterIpInput,
						E('small', { class: 'ex-muted' }, [_t('Endereço onde o roteador principal está operando (ex: 192.168.1.1).')])
					]),

					E('label', { class: 'ex-device-config-block' }, [
						E('strong', {}, [_t('2. Tipo de Conexão deste Roteador Secundário')]),
						backhaulSelect,
						E('small', { class: 'ex-muted' }, [_t('Cabos garantem 100% da velocidade. Use sem fio apenas se não houver cabos passando pelas paredes.')])
					]),

					wirelessMeshRow,

					E('label', { class: 'ex-device-config-block' }, [
						E('strong', {}, [_t('3. Modo de Endereço IP do Roteador Secundário')]),
						ipModeSelect
					]),

					satIpRow,

					E('div', { style: 'padding: 10px 12px; background: rgba(56, 189, 248, 0.08); border: 1px solid rgba(56, 189, 248, 0.25); border-radius: 8px; font-size: 12px; line-height: 1.45;' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px;' }, [
							E('strong', { style: 'color: #38bdf8;' }, [_t('🔒 Amarração e Reserva de MAC no Roteador Principal:')]),
							E('span', { class: 'ex-pill online', style: 'font-size: 10px; padding: 1px 6px;' }, [_t('PROTEGIDO')])
						]),
						E('span', {}, [_t('MAC físico deste aparelho: ')]),
						E('code', { style: 'font-weight: 700; color: #f8fafc;' }, [d.local_mac || _t('Detectando…')]),
						E('p', { class: 'ex-muted', style: 'margin: 4px 0 0;' }, [
							_t('Este Roteador Secundário assumirá o IP fixo configurado acima (ex: '), E('strong', { style: 'color: #38bdf8;' }, [suggestedSatIp || '192.168.73.2']), '). ',
							_t('Para total segurança e evitar que qualquer outro celular ou computador pegue este mesmo endereço, fixe este IP no Roteador Principal salvando o MAC físico acima em “Rede > DHCP > Concessões Estáticas”. Assim, o Mestre sempre manterá este IP reservado exclusivamente para este aparelho.')
						])
					]),

					E('div', { id: 'ex-sat-section-4', style: 'margin-top: 8px; padding: 12px; background: rgba(127,127,127,0.06); border-radius: 10px; border: 1px solid rgba(127,127,127,0.14);' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center; margin-bottom: 8px; flex-wrap: wrap; gap: 8px;' }, [
							E('strong', { style: 'font-size: 13.5px; color: #38bdf8;' }, [_t('4. Sincronização Wi-Fi & Roaming (802.11k/v/r)')]),
							importMasterBtn
						]),
						E('p', { class: 'ex-muted', style: 'font-size: 12px; margin-bottom: 10px; line-height: 1.45;' }, [
							_t('Ambas as frequências (2.4 GHz e 5 GHz) funcionam e são transmitidas por este aparelho. Insira o nome e a senha idênticos aos do Mestre para que celulares e notebooks transitem automaticamente entre os cômodos sem quedas.')
						]),
						importSyncCard,
						E('div', { style: 'display: grid; grid-template-columns: 1fr 1fr; gap: 10px;' }, [
							E('div', {}, [
								E('strong', { style: 'display: block; font-size: 12px;' }, [_t('Wi-Fi 2,4 GHz (SSID)')]),
								ssid2gInput,
								E('strong', { style: 'display: block; font-size: 12px; margin-top: 6px;' }, [_t('Senha 2,4 GHz')]),
								key2gInput,
								E('strong', { style: 'display: block; font-size: 12px; margin-top: 6px;' }, [_t('Canal 2,4 GHz deste Ponto')]),
								targetChannel2gInput,
								E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Definido em canal oposto ao Mestre (1, 6 ou 11) para evitar interferência.')])
							]),
							E('div', {}, [
								E('strong', { style: 'display: block; font-size: 12px;' }, [_t('Wi-Fi 5 GHz (SSID)')]),
								ssid5gInput,
								E('strong', { style: 'display: block; font-size: 12px; margin-top: 6px;' }, [_t('Senha 5 GHz')]),
								key5gInput,
								E('strong', { style: 'display: block; font-size: 12px; margin-top: 6px;' }, [_t('Canal 5 GHz deste Ponto')]),
								targetChannel5gInput,
								E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Via cabo usa canal sem sobreposição (ex: 149); via Mesh sem fio acompanha o Mestre.')])
							])
						]),
						E('div', { style: 'margin-top: 10px;' }, [
							E('strong', { style: 'display: block; font-size: 12px;' }, [_t('Mobility Domain (Fast Transition 802.11r)')]),
							mobDomainInput,
							E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.45;' }, [
								_t('Identificador do grupo de roaming rápido (802.11r). Deve ter '),
								E('strong', {}, [_t('exatamente 4 caracteres hexadecimais')]),
								_t(' (dígitos de 0 a 9 e letras de a a f, ex: '),
								E('code', {}, ['a1b2']),
								', ',
								E('code', {}, ['cafe']),
								', ',
								E('code', {}, ['0001']),
								'). ',
								E('strong', { style: 'color: #38bdf8;' }, [_t('Deve ser idêntico em todos os roteadores da casa')]),
								_t(' para que celulares troquem de aparelho sem travar chamadas de voz ou jogos.')
							])
						])
					]),

					E('label', { class: 'ex-device-config-block', id: 'ex-sat-section-5' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px;' }, [
							E('strong', { style: 'font-size: 13.5px; color: #38bdf8;' }, [_t('5. Potência e Alcance das Antenas (Anti-Sobreposição)')]),
							E('span', { class: 'ex-pill info', style: 'font-size: 10px; padding: 1px 6px;' }, [_t('ANTI-STICKY')])
						]),
						txPowerSelect,
						E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.45;' }, [
							_t('Define a intensidade do sinal deste ponto adicional. A opção '),
							E('strong', {}, [_t('Baixa')]),
							_t(' é perfeita se este roteador for ficar no fundo da casa ou em um cômodo próximo: atende os aparelhos locais com sinal limpo, sem "brigar" com o sinal do Roteador Principal na sala e evitando que celulares fiquem presos ao sinal distante.')
						])
					]),

					E('div', { style: 'padding: 10px 12px; background: rgba(56, 189, 248, 0.07); border-radius: 8px; font-size: 12px; line-height: 1.45;' }, [
						E('strong', { style: 'color: #38bdf8;' }, [_t('💡 Como funciona o isolamento inteligente: ')]),
						_t('O servidor DHCP local será desligado (eliminando NAT duplo). Os canais e potências de rádio de cada aparelho operam de maneira independente, evitando auto-interferência mesmo misturando roteadores de modelos diferentes (Wi-Fi 7, Wi-Fi 6 ou Wi-Fi 5).')
					])
				]),

				E('div', { class: 'right', style: 'margin-top: 18px; display: flex; justify-content: flex-end; align-items: center; gap: 8px; flex-wrap: wrap;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]),
					isAlreadySatellite ? E('button', {
						class: 'btn cbi-button cbi-button-reset',
						click: L.bind(function(ev) {
							const rBtn = ev.currentTarget;
							rBtn.disabled = true;
							rBtn.textContent = _t('Revertendo…');
							return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-satellite-revert']).then(checkControlResult).then(function(r) {
								let prevIp = '192.168.1.1';
								try {
									const parsed = JSON.parse((r && r.stdout) || '{}');
									if (parsed && parsed.prev_lan_ip) prevIp = parsed.prev_lan_ip;
								} catch (e) {}
								ui.hideModal();
								ui.addNotification(null, E('p', {}, [_t('Roteador revertido para Mestre (DHCP reativado). Reconectando em %s…').replace('%s', prevIp)]), 'info');
								window.setTimeout(function() {
									window.location.href = 'http://' + prevIp + '/';
								}, 3000);
							}).catch(function(e) {
								rBtn.disabled = false;
								rBtn.textContent = _t('🔄 Reverter para Mestre');
								ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
							});
						}, this)
					}, [_t('🔄 Reverter para Mestre')]) : '',
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						style: 'background: #0284c7 !important; border-color: #38bdf8 !important; color: #fff !important; font-weight: 750 !important;',
						click: L.bind(function(ev) {
							const btn = ev.currentTarget;
							const masterIp = masterIpInput.value.trim();
							const satIpMode = ipModeSelect.value;
							const satIp = satIpInput.value.trim();
							const satNetmask = (typeof satNetmaskInput !== 'undefined' && satNetmaskInput.value) ? satNetmaskInput.value.trim() : '255.255.255.0';
							const satGateway = (typeof satGatewayInput !== 'undefined' && satGatewayInput.value) ? satGatewayInput.value.trim() : masterIp;
							const satDns = (typeof satDnsInput !== 'undefined' && satDnsInput.value) ? satDnsInput.value.trim() : (masterIp + ', 1.1.1.1');
							const effectiveMasterIp = satGateway || masterIp;
							const isAir = (backhaulSelect.value === 'air');
							const meshId = meshIdInput.value.trim();
							const meshKey = meshKeyInput.value.trim();
							const s2 = ssid2gInput.value.trim();
							const k2 = key2gInput.value.trim();
							const s5 = ssid5gInput.value.trim();
							const k5 = key5gInput.value.trim();
							const mob = mobDomainInput.value.trim() || 'a1b2';
							const targetChan5 = (typeof targetChannel5gInput !== 'undefined' && targetChannel5gInput.value) ? targetChannel5gInput.value.trim() : '';
							const targetChan2 = (typeof targetChannel2gInput !== 'undefined' && targetChannel2gInput.value) ? targetChannel2gInput.value.trim() : '';

							if (!masterIp) { ui.addNotification(null, E('p', {}, [_t('Informe o endereço IP do roteador principal.')]), 'danger'); return; }
							if (satIpMode === 'static' && !satIp) { ui.addNotification(null, E('p', {}, [_t('Informe o IP estático desejado para este Roteador Secundário.')]), 'danger'); return; }
							if (isAir) {
								if (!meshId) { ui.addNotification(null, E('p', {}, [_t('Informe o Mesh ID para o enlace sem fio.')]), 'danger'); return; }
								if (!meshKey || meshKey.length < 8) { ui.addNotification(null, E('p', {}, [_t('A chave Mesh precisa de pelo menos 8 caracteres.')]), 'danger'); return; }
							}

							this.confirmMultiRouterAction(
								_t('Confirmar Modo Roteador Secundário (Ponto Adicional)'),
								[
									E('p', {}, [_t('Este roteador deixará de distribuir IPs (servidor DHCP desativado) e atuará como extensão do roteador principal '), E('strong', {}, [masterIp]), '.']),
									E('p', { style: 'margin-top: 6px;' }, [
										_t('Após aplicar, acesse este painel pelo novo IP: '),
										E('strong', { style: 'color: #38bdf8;' }, [satIpMode === 'static' ? ('http://' + satIp + '/') : _t('IP atribuído pelo roteador principal')]),
										'.'
									]),
									E('p', { style: 'margin-top: 6px;' }, [_t('Deseja aplicar o Modo Roteador Secundário agora?')])
								],
								L.bind(function() {
									btn.disabled = true;
									btn.textContent = _t('Configurando Roteador Secundário…');
									const txPowerMode = txPowerSelect.value || 'balanced';
									const args = [
										'wifi-mesh-satellite-apply',
										effectiveMasterIp,
										satIpMode,
										satIp,
										isAir ? '1' : '0',
										meshId,
										meshKey,
										s2,
										k2,
										s5,
										k5,
										mob,
										satNetmask,
										satDns,
										targetChan5 || '',
										targetChan2 || '',
										txPowerMode,
										importedEnc2g || '',
										importedEnc5g || '',
										importedPmf2g || '',
										importedPmf5g || '',
										(syncAllLanCheckbox && syncAllLanCheckbox.checked) ? '1' : '0'
									];
									return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(checkControlResult).then(function(r) {
										ui.hideModal();
										const targetIp = (satIpMode === 'static') ? satIp : masterIp;
										ui.addNotification(null, E('p', {}, [_t('Roteador Secundário configurado com sucesso! Redirecionando para %s…').replace('%s', targetIp)]), 'info');
										window.setTimeout(function() {
											window.location.href = 'http://' + targetIp + '/';
										}, 3500);
									}).catch(function(e) {
										btn.disabled = false;
										btn.textContent = _t('🚀 Salvar e Ativar Roteador Secundário');
										ui.addNotification(null, E('p', {}, [String(e && e.message || e)]), 'danger');
									});
								}, this)
							);
						}, this)
					}, [_t('🚀 Salvar e Ativar Roteador Secundário')])
				])
			];

			ui.showModal(_t('📡 Assistente de Roteador Secundário (Ponto Adicional de Wi-Fi)'), body);
		}, this)).catch(function(e) {
			ui.addNotification(null, E('p', {}, [_t('Erro ao consultar mestre: %s').replace('%s', _t(e.message))]), 'danger');
			closeModal();
		});
	}
};
