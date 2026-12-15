// ARK Router: EZ-Setup Wizard & Cleanup Module
const ezsetupMethods = {
	loadEzSetup: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['ez-setup-status']).then(function(r){try{return JSON.parse(r.stdout||'{}');}catch(e){return {};}}).catch(function(){return {};});
	},
	ezField: function(label, control, hint){
		return E('label',{class:'ex-ez-field'},[E('span',{},[label]),control,hint?E('small',{class:'ex-muted'},[hint]):'']);
	},
	showEzSetup: function(){
		return this.loadEzSetup().then(L.bind(function(saved){
			const input = function(type, value, attrs){ attrs = attrs || {}; attrs.type = type; attrs.value = value || ''; attrs.class = attrs.class || 'cbi-input-text'; return E('input', attrs); };
			const select = function(value, items){ const node = E('select', {class:'cbi-input-select'}, items.map(function(item){ return E('option', {value:item[0]}, [item[1]]); })); node.value = value; return node; };
			const checkbox = function(value){ const node = E('input', {type:'checkbox'}); node.checked = !!value; return node; };

			const passwordWithToggle = function(value, placeholder, onInput){
				const passInput = E('input', {
					type: 'password',
					class: 'cbi-input-text',
					value: value || '',
					placeholder: placeholder || _t('mínimo 8 caracteres'),
					style: 'flex: 1; min-width: 0;'
				});
				if(onInput) passInput.addEventListener('input', onInput);
				const toggleBtn = E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-neutral',
					style: 'flex: 0 0 44px; min-height: 40px; padding: 0 10px; font-size: 1.1rem; display: inline-flex; align-items: center; justify-content: center; user-select: none; -webkit-tap-highlight-color: transparent;',
					title: _t('Mostrar / Ocultar Senha')
				}, ['👁️']);
				toggleBtn.addEventListener('click', function(e){
					e.preventDefault();
					e.stopPropagation();
					if(passInput.type === 'password'){
						passInput.type = 'text';
						toggleBtn.style.opacity = '1';
						toggleBtn.style.background = 'rgba(59,130,246,0.2)';
						toggleBtn.style.borderColor = '#3b82f6';
					} else {
						passInput.type = 'password';
						toggleBtn.style.opacity = '0.75';
						toggleBtn.style.background = '';
						toggleBtn.style.borderColor = '';
					}
				});
				const wrap = E('div', { style: 'display: flex; gap: 6px; align-items: center; width: 100%; min-width: 0;' }, [
					passInput,
					toggleBtn
				]);
				wrap.getValue = function(){ return passInput.value; };
				wrap.setValue = function(v){ passInput.value = v; };
				wrap.input = passInput;
				return wrap;
			};

			const language = select(this.capabilities.language||dashboardLanguage||'pt-br', [['pt-br','Português (Brasil)'],['en','English'],['es','Español']]);
			const routerName = input('text', saved.router_name || 'ARK Router', {maxlength:40});
			const detectedCountry = String(saved.country || ((this.capabilities && this.capabilities.hardware && this.capabilities.hardware.wifi_country) || '') || '').trim().toUpperCase();
			const initialCountry = detectedCountry || '00';
			const country = select(initialCountry, []);
			const preferredCountries = [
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
			];
			const seenCountries = {};
			preferredCountries.forEach(function(item){ seenCountries[item[0]]=1; country.appendChild(E('option',{value:item[0]},[item[1]+' ('+item[0]+')'])); });
			(this.countries||[]).slice().sort(function(a,b){ return String(a.country||a.code).localeCompare(String(b.country||b.code)); }).forEach(function(item){
				const code = String(item.code||item.iso3166||'').toUpperCase();
				if(!code || seenCountries[code]) return;
				seenCountries[code]=1;
				country.appendChild(E('option',{value:code},[_t(item.country||code)+' ('+code+')']));
			});
			country.value = initialCountry;

			const isValidIpv4 = function(ip){
				const parts = String(ip || '').trim().split('.');
				if (parts.length !== 4) return false;
				for (let i = 0; i < 4; i++) {
					const n = parseInt(parts[i], 10);
					if (isNaN(n) || n < 0 || n > 255 || String(n) !== parts[i]) return false;
				}
				return true;
			};
			const isValidMac = function(mac){
				return /^([0-9A-Fa-f]{2}[:-]){5}([0-9A-Fa-f]{2})$/.test(String(mac || '').trim());
			};

			// WAN 1 Configuration
			const wan1ProtoRaw = String(saved.wan1_proto || 'dhcp').toLowerCase();
			const wan1ProtoItems = [
				['dhcp', _t('DHCP Automático (Modem / Cabo / Starlink)')],
				['pppoe', _t('PPPoE (Fibra com Usuário e Senha)')],
				['static', _t('IP Fixo / Manual (Estático)')],
				['dslite', _t('DS-Lite (IPv4 sobre IPv6)')]
			];
			if (wan1ProtoRaw && !wan1ProtoItems.some(function(i){ return i[0] === wan1ProtoRaw; }) && ARK_SUPPORTED_WAN_PROTO_RE.test(wan1ProtoRaw)) {
				wan1ProtoItems.push([wan1ProtoRaw, arkWanProtoLabel(wan1ProtoRaw)]);
			}
			const wan1Proto = select(wan1ProtoItems.some(function(i){ return i[0] === wan1ProtoRaw; }) ? wan1ProtoRaw : 'dhcp', wan1ProtoItems);
			const wan1Media = select(arkNormalizeWanMedia(saved.wan1_media), arkWanMediaSelectItems());
			const wan1MediaSummary = E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.35;' }, ['']);
			const wan1Peeraddr = input('text', saved.wan1_peeraddr || '', { placeholder: _t('Ex: aftr.operadora.com ou 2001:db8::1') });
			const wan1Tunlink = input('text', saved.wan1_tunlink || 'wan6', { placeholder: 'wan6' });
			const wan1Username = input('text', saved.wan1_username || '', { placeholder: _t('ex: usuario@provedor') });
			const wan1PasswordWrap = passwordWithToggle(saved.wan1_password || '', _t('senha PPPoE do provedor'));
			const wan1ModemIp = input('text', saved.wan1_modem_ip || '', { placeholder: _t('ex: 192.168.100.1 ou 192.168.1.1') });
			const wan1Macaddr = input('text', saved.wan1_macaddr || '', { placeholder: _t('ex: AA:BB:CC:DD:EE:FF (vazio = MAC de fábrica)') });
			const wan1Ip = input('text', saved.wan1_ipaddr || '', { placeholder: _t('ex: 192.168.1.50') });
			const wan1Mask = input('text', saved.wan1_netmask || '255.255.255.0', { placeholder: '255.255.255.0' });
			const wan1Gw = input('text', saved.wan1_gateway || '', { placeholder: _t('ex: 192.168.1.1') });
			const wan1Dns = input('text', saved.wan1_dns || '', { placeholder: _t('ex: 1.1.1.1 8.8.8.8') });

			const pppoeBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Usuário PPPoE'), wan1Username, _t('Fornecido pelo seu provedor de internet.')),
				this.ezField(_t('Senha PPPoE'), wan1PasswordWrap, _t('Senha do seu provedor de internet.'))
			]);
			const staticBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Endereço IPv4 Fixo'), wan1Ip),
				this.ezField(_t('Máscara de Rede'), wan1Mask),
				this.ezField(_t('Gateway Padrão'), wan1Gw),
				this.ezField(_t('Servidores DNS'), wan1Dns)
			]);
			const dsliteBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Servidor AFTR (peeraddr)'), wan1Peeraddr, _t('Opcional se obtido automaticamente via DHCPv6.')),
				this.ezField(_t('Interface IPv6 (tunlink)'), wan1Tunlink, _t('Interface IPv6 portadora do túnel (padrão: wan6).'))
			]);
			const wan1ExtraBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px;' }, [
				this.ezField(_t('IP de Acesso ao Modem / ONU'), wan1ModemIp, _t('Opcional: acesso ao modem/ONU em Bridge (ex: 192.168.100.1 em cabo/Starlink).')),
				this.ezField(_t('Clonar MAC da WAN'), wan1Macaddr, _t('Opcional: copie o MAC do roteador anterior se o provedor exigir.'))
			]);

			const syncWan1Proto = function(){
				pppoeBox.style.display = (wan1Proto.value === 'pppoe') ? '' : 'none';
				staticBox.style.display = (wan1Proto.value === 'static') ? '' : 'none';
				dsliteBox.style.display = (wan1Proto.value === 'dslite') ? '' : 'none';
				const tunnel = ARK_TUNNEL_WAN_PROTO_RE.test(wan1Proto.value) ? wan1Proto.value : 'none';
				wan1MediaSummary.textContent = arkWanAutoSummaryText(wan1Media.value, wan1Proto.value, false, tunnel);
				wan1MediaSummary.style.color = (tunnel !== 'none') ? '#fbbf24' : '';
				const isDocsisOrStarlink = (wan1Media.value === 'docsis' || wan1Media.value === 'starlink_leo');
				wan1ModemIp.placeholder = isDocsisOrStarlink ? _t('ex: 192.168.100.1 (opcional)') : _t('ex: 192.168.100.1 ou 192.168.1.1');
			};
			wan1Proto.addEventListener('change', syncWan1Proto);
			wan1Media.addEventListener('change', syncWan1Proto);
			syncWan1Proto();

			// WAN 2 Configuration (Optional)
			const wan2Enabled = checkbox(saved.wan2_enabled === true);
			const availableLanPorts = ((this.currentData && this.currentData.lanPorts && this.currentData.lanPorts.length) ? this.currentData.lanPorts : ['lan1', 'lan2', 'lan3']).slice();
			if (saved.wan2_port && availableLanPorts.indexOf(saved.wan2_port) === -1) {
				availableLanPorts.unshift(saved.wan2_port);
			}
			const portOptions = availableLanPorts.map(function(p) { return [p, _t('%s (porta física %s)').replace('%s', portLabel(p)).replace('%s', p)]; });
			const wan2Port = select(saved.wan2_port || availableLanPorts[0] || 'lan1', portOptions);
			const wanMode = select(saved.wan_mode || 'failover', [
				['failover', _t('Failover (WAN1 principal, WAN2 reserva se cair)')],
				['balanced', _t('Balanceamento (dividir conexões entre as duas)')],
				['single', _t('Somente WAN1')],
				['wan2', _t('Forçar somente WAN2')]
			]);
			const wan2ProtoRaw = String(saved.wan2_proto || 'dhcp').toLowerCase();
			const wan2ProtoItems = [
				['dhcp', _t('DHCP Automático (Modem / Cabo / Starlink)')],
				['pppoe', _t('PPPoE (Fibra com Usuário e Senha)')],
				['static', _t('IP Fixo / Manual (Estático)')],
				['dslite', _t('DS-Lite (IPv4 sobre IPv6)')]
			];
			if (wan2ProtoRaw && !wan2ProtoItems.some(function(i){ return i[0] === wan2ProtoRaw; }) && ARK_SUPPORTED_WAN_PROTO_RE.test(wan2ProtoRaw)) {
				wan2ProtoItems.push([wan2ProtoRaw, arkWanProtoLabel(wan2ProtoRaw)]);
			}
			const wan2Proto = select(wan2ProtoItems.some(function(i){ return i[0] === wan2ProtoRaw; }) ? wan2ProtoRaw : 'dhcp', wan2ProtoItems);
			const wan2Media = select(arkNormalizeWanMedia(saved.wan2_media), arkWanMediaSelectItems());
			const wan2MediaSummary = E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px; line-height: 1.35;' }, ['']);
			const wan2Peeraddr = input('text', saved.wan2_peeraddr || '', { placeholder: _t('Ex: aftr.operadora.com ou 2001:db8::1') });
			const wan2Tunlink = input('text', saved.wan2_tunlink || 'wan2_6', { placeholder: 'wan2_6' });
			const wan2Username = input('text', saved.wan2_username || '', { placeholder: _t('ex: usuario@provedor2') });
			const wan2PasswordWrap = passwordWithToggle(saved.wan2_password || '', _t('senha PPPoE da WAN2'));
			const wan2ModemIp = input('text', saved.wan2_modem_ip || '', { placeholder: _t('ex: 192.168.100.1 ou 192.168.2.1') });
			const wan2Macaddr = input('text', saved.wan2_macaddr || '', { placeholder: _t('ex: AA:BB:CC:DD:EE:FF (vazio = MAC de fábrica)') });
			const wan2Ip = input('text', saved.wan2_ipaddr || '', { placeholder: _t('ex: 192.168.2.50') });
			const wan2Mask = input('text', saved.wan2_netmask || '255.255.255.0', { placeholder: '255.255.255.0' });
			const wan2Gw = input('text', saved.wan2_gateway || '', { placeholder: _t('ex: 192.168.2.1') });
			const wan2Dns = input('text', saved.wan2_dns || '', { placeholder: _t('ex: 1.1.1.1 8.8.8.8') });

			const wan2PppoeBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Usuário PPPoE (WAN2)'), wan2Username, _t('Fornecido pelo segundo provedor de internet.')),
				this.ezField(_t('Senha PPPoE (WAN2)'), wan2PasswordWrap, _t('Senha do segundo provedor.'))
			]);
			const wan2StaticBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Endereço IPv4 Fixo (WAN2)'), wan2Ip),
				this.ezField(_t('Máscara de Rede (WAN2)'), wan2Mask),
				this.ezField(_t('Gateway Padrão (WAN2)'), wan2Gw),
				this.ezField(_t('Servidores DNS (WAN2)'), wan2Dns)
			]);
			const wan2DsliteBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('Servidor AFTR (WAN2)'), wan2Peeraddr, _t('Opcional se obtido automaticamente via DHCPv6.')),
				this.ezField(_t('Interface IPv6 (WAN2)'), wan2Tunlink, _t('Interface IPv6 portadora do túnel (padrão: wan2_6).'))
			]);
			const wan2ExtraBox = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px;' }, [
				this.ezField(_t('IP de Acesso ao Modem / ONU (WAN2)'), wan2ModemIp, _t('Opcional: permite abrir o painel do modem/ONU 2 em Bridge (ex: 192.168.100.1).')),
				this.ezField(_t('Clonar MAC da WAN 2'), wan2Macaddr, _t('Opcional: se o provedor 2 exigir o MAC do roteador anterior.'))
			]);

			const syncWan2Proto = function(){
				wan2PppoeBox.style.display = (wan2Proto.value === 'pppoe') ? '' : 'none';
				wan2StaticBox.style.display = (wan2Proto.value === 'static') ? '' : 'none';
				wan2DsliteBox.style.display = (wan2Proto.value === 'dslite') ? '' : 'none';
				const tunnel2 = ARK_TUNNEL_WAN_PROTO_RE.test(wan2Proto.value) ? wan2Proto.value : 'none';
				wan2MediaSummary.textContent = arkWanAutoSummaryText(wan2Media.value, wan2Proto.value, false, tunnel2);
				wan2MediaSummary.style.color = (tunnel2 !== 'none') ? '#fbbf24' : '';
			};
			wan2Proto.addEventListener('change', syncWan2Proto);
			wan2Media.addEventListener('change', syncWan2Proto);
			syncWan2Proto();

			const wan2Box = E('div', { style: 'margin-top: 12px; display: ' + (wan2Enabled.checked ? '' : 'none') + ';' }, [
				E('div', { class: 'ex-ez-grid' }, [
					this.ezField(_t('Modo de Operação'), wanMode, _t('Failover troca se a WAN1 cair; Balanceamento divide tráfego.')),
					this.ezField(_t('Porta Física para WAN2'), wan2Port, _t('Porta do aparelho que receberá a segunda internet.')),
					this.ezField(_t('Protocolo (WAN2)'), wan2Proto, _t('Protocolo de internet da segunda porta.')),
					this.ezField(_t('Tipo de Internet (WAN2)'), wan2Media, wan2MediaSummary)
				]),
				wan2PppoeBox,
				wan2StaticBox,
				wan2DsliteBox,
				wan2ExtraBox,
				E('div', { class: 'alert-message info', style: 'margin-top: 10px; font-size: 0.8rem; line-height: 1.4;' }, [
					E('strong', {}, [_t('📌 Dica: ')]),
					_t('Confira a numeração das portas na carcaça do aparelho (ex: LAN1, LAN2) para conectar o cabo do segundo modem.')
				])
			]);
			wan2Enabled.addEventListener('change', function(){
				wan2Box.style.display = wan2Enabled.checked ? '' : 'none';
			});

			// Wi-Fi Principal (Suporte a Unificado ou Redes Separadas 2.4G e 5G)
			const wConfEz = (typeof wifiConfig === 'function') ? wifiConfig((this.currentData && this.currentData.wireless) || {}) : {};
			const hasWifiRadios = !!(wConfEz.has2g || wConfEz.has5g || wConfEz.has6g || (wConfEz.radios && wConfEz.radios.length > 0));
			const wifiMode = select(saved.wifi_mode || 'unified', [
				['unified', _t('Unificar 2,4 GHz e 5 GHz (Recomendado - Band Steering)')],
				['split', _t('Separar redes em 2,4 GHz e 5 GHz independentes')]
			]);
			const mainSsid = input('text', saved.main_ssid || 'ARK Router', { maxlength: 32 });
			const mainKeyWrap = passwordWithToggle('', saved.main_key ? _t('manter senha atual') : _t('mínimo 8 caracteres'));

			const mainSsid2g = input('text', saved.main_ssid_2g || saved.main_ssid || 'ARK Router-2.4G', { maxlength: 32 });
			const mainKey2gWrap = passwordWithToggle('', saved.main_key ? _t('manter senha atual') : _t('mínimo 8 caracteres'));
			const mainSsid5g = input('text', saved.main_ssid_5g || (saved.main_ssid ? saved.main_ssid + '_5G' : 'ARK Router-5G'), { maxlength: 32 });
			const mainKey5gWrap = passwordWithToggle('', (saved.main_key_5g || saved.main_key) ? _t('manter senha atual') : _t('mínimo 8 caracteres'));

			const unifiedWifiBox = E('div', { class: 'ex-ez-grid' }, [
				this.ezField(_t('Nome da Rede (SSID Único)'), mainSsid, _t('Mesmo nome para 2,4 GHz e 5 GHz.')),
				this.ezField(_t('Senha do Wi-Fi'), mainKeyWrap, saved.main_key ? _t('Deixe em branco para manter a senha atual ou digite nova.') : _t('Mínimo 8 caracteres.'))
			]);

			const splitWifiBox = E('div', {}, [
				E('div', { class: 'alert-message info', style: 'font-size: 0.82rem; line-height: 1.4; margin-bottom: 10px;' }, [
					E('strong', {}, [_t('📡 Redes Separadas: ')]),
					_t('As frequências 2,4 GHz (maior alcance) e 5 GHz (maior velocidade) possuem nomes e senhas independentes.')
				]),
				E('div', { class: 'ex-ez-grid', style: 'margin-bottom: 12px;' }, [
					this.ezField(_t('Nome da Rede 2,4 GHz (SSID)'), mainSsid2g, _t('Dispositivos IoT e conexões de longo alcance.')),
					this.ezField(_t('Senha 2,4 GHz'), mainKey2gWrap, saved.main_key ? _t('Deixe em branco para manter a senha atual ou digite nova.') : _t('Mínimo 8 caracteres.'))
				]),
				E('div', { class: 'ex-ez-grid' }, [
					this.ezField(_t('Nome da Rede 5 GHz (SSID)'), mainSsid5g, _t('Smartphones, PCs e TVs com máxima velocidade.')),
					this.ezField(_t('Senha 5 GHz'), mainKey5gWrap, (saved.main_key_5g || saved.main_key) ? _t('Deixe em branco para manter ou digite nova.') : _t('Mínimo 8 caracteres.'))
				])
			]);

			const syncWifiMode = function(){
				if(wifiMode.value === 'split'){
					unifiedWifiBox.style.display = 'none';
					splitWifiBox.style.display = '';
				} else {
					unifiedWifiBox.style.display = '';
					splitWifiBox.style.display = 'none';
				}
			};
			wifiMode.addEventListener('change', syncWifiMode);
			syncWifiMode();

			// Wi-Fi Visitante
			const guestEnabled = checkbox(saved.guest_enabled === true);
			const guestSsid = input('text', saved.guest_ssid || _t('ARK Router Visitantes'), { maxlength: 32 });
			const guestKeyWrap = passwordWithToggle(saved.guest_key || '', _t('mínimo 8 caracteres'));
			const guestLimitEnabled = checkbox(saved.guest_limit_enabled !== false);
			const guestDownload = input('number', kbpsToMbpsInput(saved.guest_download_kbps || '0'), { min: 0, max: 100000, step: '0.1' });
			const guestUpload = input('number', kbpsToMbpsInput(saved.guest_upload_kbps || '1500'), { min: 0, max: 100000, step: '0.1' });

			const guestBox = E('div', { style: 'margin-top: 12px; display: ' + (guestEnabled.checked ? '' : 'none') + ';' }, [
				E('div', { class: 'ex-ez-grid' }, [
					this.ezField(_t('Nome da Rede Visitante'), guestSsid),
					this.ezField(_t('Senha da Rede Visitante'), guestKeyWrap, _t('Mínimo 8 caracteres.')),
					this.ezField(_t('Limitar Velocidade dos Visitantes'), guestLimitEnabled, _t('Evita que visitantes sobrecarreguem sua internet.')),
					this.ezField(_t('Download Máximo Visitante (Mbps)'), guestDownload, _t('0 = sem limite.')),
					this.ezField(_t('Upload Máximo Visitante (Mbps)'), guestUpload, _t('0 = sem limite.'))
				])
			]);
			guestEnabled.addEventListener('change', function(){
				guestBox.style.display = guestEnabled.checked ? '' : 'none';
			});

			// Senha do Administrador (root)
			const adminToggle = checkbox(false);
			const adminPassWrap = passwordWithToggle('', _t('nova senha do administrador (root)'));
			const adminConfirmWrap = passwordWithToggle('', _t('digite a senha novamente'));
			const adminMatchAlert = E('small', { style: 'color: #ef4444; display: none; font-weight: 600;' }, [_t('As senhas não coincidem.')]);

			const checkAdminMatch = function(){
				if(!adminToggle.checked){
					adminMatchAlert.style.display = 'none';
					return true;
				}
				const p1 = adminPassWrap.getValue();
				const p2 = adminConfirmWrap.getValue();
				if(p1 && p2 && p1 !== p2){
					adminMatchAlert.style.display = 'block';
					return false;
				}
				adminMatchAlert.style.display = 'none';
				return true;
			};
			adminPassWrap.input.addEventListener('input', checkAdminMatch);
			adminConfirmWrap.input.addEventListener('input', checkAdminMatch);

			const adminBox = E('div', { style: 'margin-top: 12px; display: none;' }, [
				E('div', { class: 'ex-ez-grid' }, [
					this.ezField(_t('Nova Senha do Administrador'), adminPassWrap, _t('Mínimo 6 caracteres para acesso ao painel.')),
					this.ezField(_t('Confirmar Nova Senha'), adminConfirmWrap, adminMatchAlert)
				])
			]);
			adminToggle.addEventListener('change', function(){
				adminBox.style.display = adminToggle.checked ? '' : 'none';
				checkAdminMatch();
			});

			// SQM CAKE
			const sqmEnabled = checkbox(!!saved.sqm_enabled);
			const sqmStrategy = select(saved.sqm_strategy || 'manual', [
				['manual', _t('Definir limites agora (ativar SQM)')],
				['calibrate_later', _t('Medir depois pelo painel (adiado)')],
				['off', _t('Não configurar SQM agora')]
			]);
			const sqmWanUp = input('number', kbpsToMbpsInput(saved.sqm_wan_upload), { placeholder: _t('ex.: 15'), min: 0, max: 100000, step: '0.1' });
			const sqmWanDown = input('number', kbpsToMbpsInput(saved.sqm_wan_download), { placeholder: _t('ex.: 1200'), min: 0, max: 100000, step: '0.1' });
			const sqmWan2Up = input('number', kbpsToMbpsInput(saved.sqm_wan2_upload), { placeholder: _t('opcional'), min: 0, max: 100000, step: '0.1' });
			const sqmWan2Down = input('number', kbpsToMbpsInput(saved.sqm_wan2_download), { placeholder: _t('opcional'), min: 0, max: 100000, step: '0.1' });
			const sqmRatesGrid = E('div', { class: 'ex-ez-grid', style: 'margin-top: 10px;' }, [
				this.ezField(_t('Download da WAN1 (Mbps)'), sqmWanDown, _t('Insira 90% a 95% do seu plano contratado.')),
				this.ezField(_t('Upload da WAN1 (Mbps)'), sqmWanUp, _t('Insira 90% a 95% do upload contratado.')),
				this.ezField(_t('Download da WAN2 (Mbps)'), sqmWan2Down, _t('Opcional (se tiver WAN2 ativa).')),
				this.ezField(_t('Upload da WAN2 (Mbps)'), sqmWan2Up, _t('Opcional (se tiver WAN2 ativa).'))
			]);
			const sqmStateCallout = E('div', { class: 'alert-message info', style: 'font-size: 0.82rem; line-height: 1.45; margin: 10px 0 0 0;' }, []);
			const sqmStatusPill = E('span', { class: 'ex-pill standby', style: 'font-size: 0.72rem;' }, []);

			const syncSqmStep = function() {
				const en = !!sqmEnabled.checked;
				const strat = sqmStrategy.value || 'manual';
				sqmBox.style.display = en ? '' : 'none';
				const isActiveOnApply = en && strat === 'manual';
				sqmRatesGrid.style.display = isActiveOnApply ? '' : 'none';
				sqmStatusPill.className = 'ex-pill ' + (isActiveOnApply ? 'online' : 'standby');
				sqmStatusPill.textContent = isActiveOnApply ? _t('ATIVO AO APLICAR') : (en && strat === 'calibrate_later' ? _t('ADIADO') : _t('DESATIVADO'));
				sqmStateCallout.className = 'alert-message ' + (isActiveOnApply ? 'success' : 'info');
				if (isActiveOnApply) {
					sqmStateCallout.textContent = _t('SQM ativo ao aplicar: os limites de Download e Upload abaixo serão aplicados na WAN.');
				} else if (en && strat === 'calibrate_later') {
					sqmStateCallout.textContent = _t('SQM adiado: as velocidades abaixo ficam ocultas e o SQM permanecerá desligado até você configurá-lo na aba SQM & Desempenho.');
				} else {
					sqmStateCallout.textContent = _t('SQM desativado: o Fastpath por hardware permanece ativo.');
				}
			};

			const sqmBox = E('div', { style: 'margin-top: 12px; display: ' + (sqmEnabled.checked ? '' : 'none') + ';' }, [
				E('div', { class: 'alert-message info', style: 'font-size: 0.82rem; line-height: 1.45; margin-bottom: 12px;' }, [
					E('strong', {}, [_t('⚡ Recomendação: ')]),
					_t('O SQM CAKE elimina o lag em jogos e reuniões durante downloads pesados. Para planos acima de 500 Mbps, recomenda-se deixar desativado para utilizar o Fastpath por hardware.')
				]),
				E('div', { class: 'ex-ez-grid' }, [
					this.ezField(_t('Estratégia'), sqmStrategy)
				]),
				sqmStateCallout,
				sqmRatesGrid
			]);
			sqmEnabled.addEventListener('change', function(){
				if (sqmEnabled.checked && sqmStrategy.value === 'off') {
					sqmStrategy.value = 'manual';
				}
				syncSqmStep();
			});
			sqmStrategy.addEventListener('change', function(){
				if (sqmStrategy.value === 'off') {
					sqmEnabled.checked = false;
				}
				syncSqmStep();
			});
			syncSqmStep();

			// DNS e Segurança
			const dnsMode = select(saved.dns_mode || 'recommended', [
				['recommended', _t('DNS Recomendado (Cloudflare + Google rápido)')],
				['operator', _t('DNS da Operadora (Automático via ISP)')],
				['custom', _t('DNS Personalizado')]
			]);
			const savedDns = String(saved.dns_servers || '1.1.1.1 1.0.0.1 8.8.8.8').split(/\s+/);
			const dns1 = input('text', savedDns[0] || '1.1.1.1', { placeholder: 'DNS 1' });
			const dns2 = input('text', savedDns[1] || '1.0.0.1', { placeholder: 'DNS 2' });
			const dns3 = input('text', savedDns[2] || '8.8.8.8', { placeholder: _t('DNS 3 opcional') });

			const customDnsBox = E('div', { class: 'ex-ez-grid ex-ez-grid-3', style: 'margin-top: 10px; display: none;' }, [
				this.ezField(_t('DNS Primário'), dns1, _t('Ex: 1.1.1.1 ou 2606:4700:4700::1111')),
				this.ezField(_t('DNS Secundário'), dns2, _t('Ex: 1.0.0.1 ou 2001:4860:4860::8888')),
				this.ezField(_t('DNS Terciário (Opcional)'), dns3, _t('Opcional'))
			]);
			const syncDnsMode = function(){
				customDnsBox.style.display = (dnsMode.value === 'custom') ? '' : 'none';
			};
			dnsMode.addEventListener('change', syncDnsMode);
			syncDnsMode();

			const ipv6Select = select(saved.disable_ipv6 ? 'disable' : 'enable', [
				['enable', _t('🟢 Pilha Dupla Global (IPv6 Ativo - Recomendado)')],
				['disable', _t('🟡 Desativar IPv6 (Operar Apenas em IPv4)')]
			]);

			const isLegacy = !!(this.capabilities && this.capabilities.hardware && this.capabilities.hardware.is_legacy_owrt);
			const disableWps = checkbox(saved.disable_wps !== false);

			// Módulos Opcionais
			const defaultModules = 'sqm mwan3 nlbwmon upnp';
			const modules = (saved.install_modules || defaultModules).split(/\s+/), moduleBoxes = {};
			const moduleNames = {
				sqm: 'SQM / CAKE',
				mwan3: 'Multi‑WAN',
				nlbwmon: _t('Consumo por dispositivo'),
				upnp: 'UPnP / NAT‑PMP',
				irqbalance: 'Multicore IRQ Balance'
			};
			const candidateKeys = ['sqm', 'mwan3', 'nlbwmon', 'upnp'];
			const cpuCores = ((this.capabilities && this.capabilities.hardware && this.capabilities.hardware.cpu_cores) || 1);
			const irqFeat = this.feature('irqbalance') || {};
			if (cpuCores > 1 && irqFeat.installable) candidateKeys.push('irqbalance');
			const modKeys = candidateKeys.filter(L.bind(function(key){
				const f = this.feature(key) || {};
				return f.installed || f.installable;
			}, this));
			modKeys.forEach(L.bind(function(key){
				const f = this.feature(key) || {}, inst = !!f.installed;
				moduleBoxes[key] = checkbox(inst || modules.indexOf(key) >= 0);
				moduleBoxes[key].disabled = inst;
			}, this));

			const progress = E('div', { class: 'ex-ez-progress' }, [
				E('strong', {}, [saved.state === 'applied' ? _t('Configuração concluída (etapa %s/7)').replace('%s', String(saved.applied_step || 7)) : _t('Progresso salvo: etapa %s/7').replace('%s', String(saved.applied_step || 0))]),
				E('small', { class: 'ex-muted' }, [
					saved.state === 'applied' ? _t('Configuração já aplicada anteriormente.') : (saved.last_step ? _t('Última etapa: %s').replace('%s', saved.last_step) : _t('Rascunho pronto para editar.'))
				]),
				saved.backup ? E('code', {}, [saved.backup]) : ''
			]);

			const validateForm = function(){
				if(adminToggle.checked){
					const p1 = adminPassWrap.getValue();
					const p2 = adminConfirmWrap.getValue();
					if(!p1 || p1.length < 6){
						ui.addNotification(null, E('p', {}, [_t('A nova senha de administrador deve ter no mínimo 6 caracteres.')]), 'warning');
						return false;
					}
					if(p1 !== p2){
						ui.addNotification(null, E('p', {}, [_t('As senhas de administrador digitadas não coincidem.')]), 'warning');
						return false;
					}
				}
				if(wan1Proto.value === 'pppoe' && !wan1Username.value.trim()){
					ui.addNotification(null, E('p', {}, [_t('Informe o usuário da sua conexão de fibra PPPoE (WAN 1).')]), 'warning');
					return false;
				}
				const mIp = wan1ModemIp.value.trim();
				if(mIp && !isValidIpv4(mIp)){
					ui.addNotification(null, E('p', {}, [_t('O IP do Modem / ONU da WAN 1 é inválido (ex: 192.168.100.1).')]), 'warning');
					return false;
				}
				const mMac = wan1Macaddr.value.trim();
				if(mMac && !isValidMac(mMac)){
					ui.addNotification(null, E('p', {}, [_t('O MAC clonado da WAN 1 é inválido (formato: AA:BB:CC:DD:EE:FF).')]), 'warning');
					return false;
				}
				if(wan2Enabled.checked){
					if(wan2Proto.value === 'pppoe' && !wan2Username.value.trim()){
						ui.addNotification(null, E('p', {}, [_t('Informe o usuário da conexão PPPoE da WAN 2.')]), 'warning');
						return false;
					}
					const mIp2 = wan2ModemIp.value.trim();
					if(mIp2 && !isValidIpv4(mIp2)){
						ui.addNotification(null, E('p', {}, [_t('O IP do Modem / ONU da WAN 2 é inválido (ex: 192.168.100.1).')]), 'warning');
						return false;
					}
					const mMac2 = wan2Macaddr.value.trim();
					if(mMac2 && !isValidMac(mMac2)){
						ui.addNotification(null, E('p', {}, [_t('O MAC clonado da WAN 2 é inválido (formato: AA:BB:CC:DD:EE:FF).')]), 'warning');
						return false;
					}
				}
				if(wan1Proto.value === 'static'){
					if(!wan1Ip.value.trim() || !wan1Mask.value.trim()){
						ui.addNotification(null, E('p', {}, [_t('Informe o endereço IPv4 e a máscara de rede da WAN 1.')]), 'warning');
						return false;
					}
				}
				if(wan2Enabled.checked && wan2Proto.value === 'static'){
					if(!wan2Ip.value.trim() || !wan2Mask.value.trim()){
						ui.addNotification(null, E('p', {}, [_t('Informe o endereço IPv4 e a máscara de rede da WAN 2.')]), 'warning');
						return false;
					}
				}
				if(hasWifiRadios){
					if(wifiMode.value === 'split'){
						if(!mainSsid2g.value.trim() || !mainSsid5g.value.trim()){
							ui.addNotification(null, E('p', {}, [_t('Os nomes das redes Wi-Fi 2,4 GHz e 5 GHz não podem ficar em branco.')]), 'warning');
							return false;
						}
						const mk2 = mainKey2gWrap.getValue();
						if(mk2 && mk2.length < 8){
							ui.addNotification(null, E('p', {}, [_t('A senha do Wi-Fi 2,4 GHz deve ter no mínimo 8 caracteres.')]), 'warning');
							return false;
						}
						const mk5 = mainKey5gWrap.getValue();
						if(mk5 && mk5.length < 8){
							ui.addNotification(null, E('p', {}, [_t('A senha do Wi-Fi 5 GHz deve ter no mínimo 8 caracteres.')]), 'warning');
							return false;
						}
					} else {
						if(!mainSsid.value.trim()){
							ui.addNotification(null, E('p', {}, [_t('O nome do Wi-Fi principal não pode ficar em branco.')]), 'warning');
							return false;
						}
						const mk = mainKeyWrap.getValue();
						if(mk && mk.length < 8){
							ui.addNotification(null, E('p', {}, [_t('A senha do Wi-Fi principal deve ter no mínimo 8 caracteres.')]), 'warning');
							return false;
						}
					}
					if(guestEnabled.checked){
						const gk = guestKeyWrap.getValue().trim();
						const effectiveGk = gk || String(saved.guest_key || '').trim();
						if(!effectiveGk || effectiveGk.length < 8){
							ui.addNotification(null, E('p', {}, [_t('A senha da rede visitante deve ter no mínimo 8 caracteres.')]), 'warning');
							return false;
						}
					}
				}
				if(sqmEnabled.checked && sqmStrategy.value === 'manual'){
					const hasWan1Rate = (parseFloat(sqmWanDown.value) > 0) || (parseFloat(sqmWanUp.value) > 0);
					if(!hasWan1Rate){
						ui.addNotification(null, E('p', {}, [_t('Informe a velocidade de Download ou Upload da WAN1 para ativar o SQM, ou selecione "Medir depois pelo painel (adiado)".')]), 'warning');
						return false;
					}
				}
				return true;
			};

			const collect = L.bind(function(){
				const selectedModules = Object.keys(moduleBoxes).filter(function(k){ return moduleBoxes[k].checked && !moduleBoxes[k].disabled; }).join(' ');
				const dnsServers = [dns1.value.trim(), dns2.value.trim(), dns3.value.trim()].filter(Boolean).join(' ');
				const effectiveMainSsid = (wifiMode.value === 'split') ? mainSsid2g.value.trim() : mainSsid.value.trim();
				const args = [
					'ez-setup-save',
					'language=' + language.value,
					'router_name=' + routerName.value,
					'country=' + country.value,
					'wifi_mode=' + wifiMode.value,
					'main_ssid=' + effectiveMainSsid,
					'main_ssid_2g=' + mainSsid2g.value.trim(),
					'main_ssid_5g=' + mainSsid5g.value.trim(),
					'wan1_proto=' + wan1Proto.value,
					'wan1_media=' + wan1Media.value,
					'wan1_peeraddr=' + (wan1Proto.value === 'dslite' ? wan1Peeraddr.value.trim() : ''),
					'wan1_tunlink=' + (wan1Proto.value === 'dslite' ? (wan1Tunlink.value.trim() || 'wan6') : ''),
					'wan1_username=' + wan1Username.value.trim(),
					'wan1_password=' + wan1PasswordWrap.getValue().trim(),
					'wan1_ipaddr=' + wan1Ip.value.trim(),
					'wan1_netmask=' + wan1Mask.value.trim(),
					'wan1_gateway=' + wan1Gw.value.trim(),
					'wan1_dns=' + wan1Dns.value.trim(),
					'wan1_macaddr=' + wan1Macaddr.value.trim(),
					'wan1_modem_ip=' + wan1ModemIp.value.trim(),
					'wan2_enabled=' + (wan2Enabled.checked ? '1' : '0'),
					'wan2_port=' + wan2Port.value,
					'wan_mode=' + wanMode.value,
					'wan2_proto=' + wan2Proto.value,
					'wan2_media=' + wan2Media.value,
					'wan2_peeraddr=' + ((wan2Enabled.checked && wan2Proto.value === 'dslite') ? wan2Peeraddr.value.trim() : ''),
					'wan2_tunlink=' + ((wan2Enabled.checked && wan2Proto.value === 'dslite') ? (wan2Tunlink.value.trim() || 'wan2_6') : ''),
					'wan2_username=' + wan2Username.value.trim(),
					'wan2_password=' + wan2PasswordWrap.getValue().trim(),
					'wan2_ipaddr=' + wan2Ip.value.trim(),
					'wan2_netmask=' + wan2Mask.value.trim(),
					'wan2_gateway=' + wan2Gw.value.trim(),
					'wan2_dns=' + wan2Dns.value.trim(),
					'wan2_macaddr=' + (wan2Enabled.checked ? wan2Macaddr.value.trim() : ''),
					'wan2_modem_ip=' + (wan2Enabled.checked ? wan2ModemIp.value.trim() : ''),
					'guest_enabled=' + (guestEnabled.checked ? '1' : '0'),
					'guest_ssid=' + guestSsid.value,
					'guest_limit_enabled=' + (guestLimitEnabled.checked ? '1' : '0'),
					'guest_download_kbps=' + mbpsToKbps(guestDownload.value),
					'guest_upload_kbps=' + mbpsToKbps(guestUpload.value),
					'change_admin_password=' + (adminToggle.checked ? '1' : '0'),
					'admin_password=' + (adminToggle.checked ? adminPassWrap.getValue().trim() : ''),
					'sqm_enabled=' + (sqmEnabled.checked ? '1' : '0'),
					'sqm_strategy=' + sqmStrategy.value,
					'sqm_wan_upload=' + (sqmEnabled.checked ? mbpsToKbps(sqmWanUp.value) : ''),
					'sqm_wan_download=' + (sqmEnabled.checked ? mbpsToKbps(sqmWanDown.value) : ''),
					'sqm_wan2_upload=' + (sqmEnabled.checked ? mbpsToKbps(sqmWan2Up.value) : ''),
					'sqm_wan2_download=' + (sqmEnabled.checked ? mbpsToKbps(sqmWan2Down.value) : ''),
					'dns_mode=' + dnsMode.value,
					'dns_servers=' + dnsServers,
					'disable_ipv6=' + (ipv6Select.value === 'disable' ? '1' : '0'),
					'disable_wps=' + (disableWps.checked ? '1' : '0'),
					'install_modules=' + selectedModules
				];
				if(wifiMode.value === 'split'){
					if(mainKey2gWrap.getValue()) args.push('main_key_2g=' + mainKey2gWrap.getValue().trim(), 'main_key=' + mainKey2gWrap.getValue().trim());
					if(mainKey5gWrap.getValue()) args.push('main_key_5g=' + mainKey5gWrap.getValue().trim());
				} else {
					if(mainKeyWrap.getValue()) args.push('main_key=' + mainKeyWrap.getValue().trim());
				}
				if(guestKeyWrap.getValue()) args.push('guest_key=' + guestKeyWrap.getValue().trim());
				return args;
			}, this);

			const saveDraft = L.bind(function(){
				if(!validateForm()) return Promise.reject(new Error(_t('Validação pendente')));
				return fs.exec('/usr/sbin/equipe-dashboard-control', collect()).then(L.bind(function(r){
					if(r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar o Ark - Setup'));
					try {
						if (typeof sessionStorage !== 'undefined') sessionStorage.removeItem('ark_caps');
					} catch(e) {}
					if (typeof window !== 'undefined') window._arkCapabilities = null;
					if (this.capabilities) this.capabilities.language = language.value;
					if (typeof document !== 'undefined' && document.documentElement && language.value) {
						document.documentElement.lang = (language.value === 'pt-br') ? 'pt-BR' : language.value;
					}
					try {
						if (typeof localStorage !== 'undefined' && language.value) localStorage.setItem('ark_lang', language.value);
					} catch(e) {}
					const langSync = (typeof loadDashboardLanguage === 'function' && language.value && language.value !== dashboardLanguage)
						? Promise.resolve(loadDashboardLanguage(language.value))
						: Promise.resolve();
					return langSync.then(L.bind(function() {
						if (typeof translateTree === 'function' && typeof document !== 'undefined' && document.body && typeof dashboardLanguage !== 'undefined' && dashboardLanguage !== 'pt-br') {
							translateTree(document.body);
						}
						if (typeof this.update === 'function' && this.currentData) {
							try { this.update(this.currentData); } catch(e) {}
						}
						ui.addNotification(null, E('p', {}, [_t('Rascunho do Ark - Setup salvo com sucesso.')]));
					}, this));
				}, this)).catch(function(e){
					if(!reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) {
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					}
					throw e;
				});
			}, this);

			const applySetup = L.bind(function(){
				if(!validateForm()) return;
				return saveDraft().then(L.bind(function(){
					ui.showModal(_t('Aplicar Ark - Setup'), [
						E('p', { class: 'alert-message warning' }, [_t('O roteador criará um backup em /tmp e aplicará as etapas salvas. A internet, Wi‑Fi e DNS serão sincronizados.')]),
						E('p', {}, [_t('Se a conexão cair momentaneamente, reconecte no novo Wi-Fi e recarregue o painel; o progresso fica salvo.')]),
						(function(){
							const applyBtn = E('button', {
								class: 'btn cbi-button cbi-button-positive',
								style: 'min-height:40px; min-width:180px; user-select:none; -webkit-tap-highlight-color:transparent;',
								disabled: true
							}, [_t('Confirmar e aplicar (%ss)').replace('%s', 2)]);
							let remaining = 2;
							const interval = window.setInterval(function(){
								remaining--;
								if(remaining > 0){
									applyBtn.textContent = _t('Confirmar e aplicar (%ss)').replace('%s', remaining);
								} else {
									window.clearInterval(interval);
									applyBtn.textContent = _t('Confirmar e aplicar');
									applyBtn.disabled = false;
								}
							}, 1000);
							applyBtn.addEventListener('click', function(ev){
								ev.preventDefault();
								ev.stopPropagation();
								applyBtn.disabled = true;
								applyBtn.textContent = _t('Aplicando…');
								return fs.exec('/usr/sbin/equipe-dashboard-control', ['ez-setup-apply']).then(function(r){
									if(r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao aplicar o Ark - Setup'));
									try {
										if (typeof sessionStorage !== 'undefined') sessionStorage.removeItem('ark_caps');
									} catch(e) {}
									if (typeof window !== 'undefined') window._arkCapabilities = null;
									let out = {};
									try { out = JSON.parse(r.stdout || '{}'); } catch(e){}
									ui.hideModal();
									ui.addNotification(null, E('p', {}, [_t('Ark - Setup aplicado com sucesso! Backup: %s').replace('%s', out.backup || '/tmp/ark-router-ezsetup-backup-*.tar.gz')]));
									window.setTimeout(function(){ window.location.reload(); }, 2000);
								}).catch(function(e){
									if(reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
									ui.addNotification(null, E('p', {}, [e.message]), 'danger');
									applyBtn.disabled = false;
									applyBtn.textContent = _t('Confirmar e aplicar');
								});
							}, true);
							return E('div', { class: 'right' }, [
								E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
								' ',
								applyBtn
							]);
						})()
					]);
				}, this)).catch(function(){});
			}, this);

			const pollSetupModules = L.bind(function(){
				this.showPackageInstallProgressModal({
					title: _t('Instalando Módulos do Ark - Setup'),
					stageCmd: 'ez-setup-install-stage',
					logCmd: 'ez-setup-install-log',
					statusCmd: 'ez-setup-install-status',
					successMsg: _t('Módulos do Ark - Setup instalados com sucesso! Recarregando painel…')
				});
			}, this);

			const installModules = L.bind(function(){
				return saveDraft().then(L.bind(function(){
					ui.showModal(_t('Instalar módulos do Ark - Setup'), [
						E('p', { class: 'alert-message warning' }, [_t('A lista de pacotes será atualizada e os módulos selecionados serão instalados em segundo plano.')]),
						E('div', { class: 'right' }, [
							E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Cancelar')]),
							' ',
							E('button', { class: 'btn cbi-button cbi-button-positive', 'click': L.bind(function(){
								return fs.exec('/usr/sbin/equipe-dashboard-control', ['ez-setup-install-modules']).then(L.bind(function(r){
									if(r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao iniciar instalação'));
									const state = String(r.stdout || '').trim();
									if(state === 'installed'){
										ui.hideModal();
										ui.addNotification(null, E('p', {}, [_t('Nenhum módulo pendente para instalar.')]));
										return;
									}
									this.showPackageInstallProgressModal({
										title: _t('Instalando Módulos do Ark - Setup'),
										stageCmd: 'ez-setup-install-stage',
										logCmd: 'ez-setup-install-log',
										statusCmd: 'ez-setup-install-status',
										successMsg: _t('Módulos do Ark - Setup instalados com sucesso! Recarregando painel…')
									});
								}, this)).catch(function(e){
									if(reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
									ui.addNotification(null, E('p', {}, [e.message]), 'danger');
								});
							}, this) }, [_t('Confirmar instalação')])
						])
					]);
				}, this)).catch(function(){});
			}, this);

			const reset = L.bind(function(){
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['ez-setup-reset']).then(function(r){
					if(r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao apagar o rascunho do Ark - Setup'));
					ui.hideModal();
					ui.addNotification(null, E('p', {}, [_t('Rascunho do Ark - Setup apagado.')]));
				}).catch(function(e){
					if(reloadAfterExpectedDisconnect(e, _t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'), 4200)) return;
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				});
			}, this);

			const moduleList = E('div', { class: 'ex-ez-module-grid' }, Object.keys(moduleBoxes).map(L.bind(function(k){
				const f = this.feature(k);
				if(f.installed) return E('div', { class: 'ex-ez-module-installed' }, [E('b', {}, ['✓']), E('span', {}, [moduleNames[k] || k, E('small', {}, [_t('Já instalado')])])]);
				return E('label', {}, [moduleBoxes[k], E('span', {}, [moduleNames[k] || k, E('small', {}, [_t('Opcional')])])]);
			}, this)));

			ui.showModal(_t('Ark - Setup'), [E('div', { class: 'ex-ez-setup' }, [
				progress,
				E('section', { class: 'ex-ez-section' }, [
					E('h3', {}, [_t('1. Idioma, nome e país')]),
					E('div', { class: 'ex-ez-grid ex-ez-grid-3' }, [
						this.ezField(_t('Idioma do Painel'), language),
						this.ezField(_t('Nome do Roteador'), routerName),
						this.ezField(_t('País Regulatório'), country, _t('Define os canais e limites de potência do Wi-Fi.'))
					])
				]),
				E('section', { class: 'ex-ez-section ex-ez-primary' }, [
					E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:8px; margin-bottom:12px;' }, [
						E('h3', { style: 'margin:0 !important;' }, [_t('2. Como a internet entra no roteador?')]),
						E('span', { class: 'ex-device-badge', style: 'background:rgba(16,185,129,0.15); color:#10b981; border:1px solid rgba(16,185,129,0.3); font-size:0.75rem; padding:3px 8px; border-radius:6px;' }, [
							saved.wan1_online ? _t('🟢 Internet Principal Detectada') : _t('⚪ Aguardando Conexão')
						])
					]),
					E('div', { class: 'ex-ez-grid' }, [
						this.ezField(_t('Protocolo (WAN1)'), wan1Proto, _t('Escolha como o cabo do modem ou fibra chega ao roteador.')),
						this.ezField(_t('Tipo de Internet'), wan1Media, wan1MediaSummary)
					]),
					pppoeBox,
					staticBox,
					dsliteBox,
					wan1ExtraBox,
					E('hr', { style: 'margin: 16px 0; border: none; border-top: 1px solid rgba(127,127,127,0.15);' }),
					E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
						wan2Enabled,
						E('span', { style: 'font-weight:700; font-size:0.9rem;' }, [_t('Possui uma segunda internet de reserva (WAN 2)?')])
					]),
					wan2Box
				]),
				hasWifiRadios ? E('section', { class: 'ex-ez-section' }, [
					E('h3', {}, [_t('3. Wi‑Fi principal')]),
					E('div', { class: 'ex-ez-grid', style: 'margin-bottom: 12px;' }, [
						this.ezField(_t('Modo de Frequência Wi-Fi'), wifiMode, _t('Unificado usa Band Steering automático; Separado permite nomes e senhas distintos para 2,4 GHz e 5 GHz.'))
					]),
					unifiedWifiBox,
					splitWifiBox
				]) : '',
				hasWifiRadios ? E('section', { class: 'ex-ez-section' }, [
					E('div', { style: 'display:flex; align-items:center; gap:8px; margin-bottom: 6px;' }, [
						guestEnabled,
						E('h3', { style: 'margin:0 !important;' }, [_t('4. Habilitar rede de visitantes')])
					]),
					E('p', { class: 'ex-muted', style: 'margin:0 0 6px 0; font-size:0.82rem;' }, [_t('Cria uma rede isolada para visitas, sem acesso aos computadores e arquivos da sua rede interna.')]),
					guestBox
				]) : '',
				E('section', { class: 'ex-ez-section' }, [
					E('div', { style: 'display:flex; align-items:center; gap:8px; margin-bottom: 6px;' }, [
						adminToggle,
						E('h3', { style: 'margin:0 !important;' }, [_t('5. Alterar senha de administrador do roteador')])
					]),
					E('p', { class: 'ex-muted', style: 'margin:0 0 6px 0; font-size:0.82rem;' }, [_t('Ative para definir uma nova senha de acesso ao painel web e SSH (usuário root).')]),
					adminBox
				]),
				E('section', { class: 'ex-ez-section' }, [
					E('h3', {}, [_t('6. DNS e segurança')]),
					E('div', { class: 'ex-ez-grid' }, [
						this.ezField(_t('Servidores DNS'), dnsMode),
						this.ezField(_t('Conectividade IPv6'), ipv6Select, _t('Mantenha Pilha Dupla para jogos e sites modernos.')),
						this.ezField(_t('Desativar WPS'), disableWps, _t('Recomendado manter desativado por segurança.'))
					]),
					customDnsBox
				]),
				E('section', { class: 'ex-ez-section' }, [
					E('div', { style: 'display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:8px; margin-bottom: 6px;' }, [
						E('div', { style: 'display:flex; align-items:center; gap:8px;' }, [
							sqmEnabled,
							E('h3', { style: 'margin:0 !important;' }, [_t('7. Anti-Lag para Jogos (SQM CAKE)')])
						]),
						sqmStatusPill
					]),
					E('p', { class: 'ex-muted', style: 'margin:0 0 6px 0; font-size:0.82rem;' }, [_t('Gerenciamento inteligente de fila de pacotes para manter ping estável mesmo com downloads pesados na casa.')]),
					sqmBox
				]),
				E('section', { class: 'ex-ez-section' }, (function(){
					const allInstalled = modKeys.every(L.bind(function(k){ return !!(this.feature(k)||{}).installed; }, this));
					return [
						E('h3', {}, [_t('8. Recursos opcionais')]),
						E('p', { class: 'ex-muted' }, [_t('Módulos adicionais do sistema. Os marcados como "Já instalado" já estão presentes na memória ROM.')]),
						moduleList,
						allInstalled
							? E('div', { class: 'alert-message success', style: 'margin-top: 10px; font-size: 0.85rem; font-weight: 650;' }, [_t('✓ Todos os módulos recomendados já estão integrados e prontos para uso.')])
							: E('button', { class: 'ex-mini-button ex-ez-install-modules', 'click': installModules }, [_t('Instalar módulos selecionados')])
					];
				}).call(this)),
				E('div', { class: 'right' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, [_t('Fechar')]),
					' ',
					E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': reset }, [_t('Apagar rascunho')]),
					' ',
					E('button', { class: 'btn cbi-button cbi-button-action', 'click': function(){ return saveDraft().catch(function(){}); } }, [_t('Salvar rascunho')]),
					' ',
					E('button', { class: 'btn cbi-button cbi-button-positive', 'click': applySetup }, [_t('Salvar e aplicar')])
				])
			])]);
		}, this));
	},
	showArkCleanup: function(){
		return fs.exec('/usr/sbin/equipe-dashboard-control',['cleanup-status']).then(L.bind(function(r){
			if(r.code)throw new Error(r.stderr?_t(r.stderr):_t('Falha ao analisar otimização'));
			let data={items:[]};try{data=JSON.parse(r.stdout||'{}');}catch(e){}
			const total=data.overlay_total_kb||0, avail=data.overlay_avail_kb||0, used=total?Math.max(0,Math.round((total-avail)*100/total)):0;
			const boxes={};
			const rows=(data.items||[]).map(function(item){
				const removable=item.removable!==false;
				const cb=E('input',{type:'checkbox','data-key':item.key});cb.checked=!!item.recommended&&removable;cb.disabled=!removable;boxes[item.key]=cb;
				return E('label',{class:'ex-cleanup-row'+(removable?'':' is-protected')},[
					cb,
					E('span',{class:'ex-cleanup-copy'},[
						E('strong',{},[_t(item.label||item.key),item.recommended?E('em',{class:'ex-recommended-badge'},[_t('RECOMENDADO')]):'',removable?'':E('em',{class:'ex-pill standby'},[_t('PROTEGIDO')])]),
						E('small',{class:'ex-muted'},[_t(item.description||''),item.installed_count?(' • '+_t('%s pacote(s)/resíduo(s) encontrado(s)').replace('%s', item.installed_count)):''])
					])
				]);
			});
			const apply=L.bind(function(){
				const selected=Object.keys(boxes).filter(function(k){return boxes[k].checked;});
				if(!selected.length){ui.addNotification(null,E('p',{},[_t('Selecione ao menos um item.')]),'warning');return;}
				ui.showModal(_t('Confirmar otimização ARK'),[
					E('p',{class:'alert-message warning'},[_t('Antes de remover qualquer item, o roteador criará um backup local em /tmp. A limpeza pode reiniciar LuCI/uHTTPd e alguns módulos removidos deixam de aparecer no OpenWrt avançado.')]),
					E('p',{},[_t('Selecionados: %s').replace('%s', selected.join(', '))]),
					E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Cancelar')]),' ',E('button',{class:'btn cbi-button cbi-button-negative','click':L.bind(function(){
						return fs.exec('/usr/sbin/equipe-dashboard-control',['cleanup-apply'].concat(selected)).then(function(res){
							if(res.code)throw new Error(res.stderr?_t(res.stderr):_t('Falha ao aplicar otimização'));
							ui.hideModal();
							const m=String(res.stdout||'').match(/Backup:\s*(\S+)/);
							ui.addNotification(null,E('p',{},[_t('Otimização aplicada. Backup: %s').replace('%s', m?m[1]:_t('gerado em /tmp'))]));
							window.setTimeout(function(){window.location.reload();},1800);
						}).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[e.message]),'danger');});
					},this)},[_t('Criar backup e remover')])])
				]);
			},this);
			const applyAttrs={class:'btn cbi-button cbi-button-negative','click':apply};
			if(!rows.length)applyAttrs.disabled=true;
			ui.showModal(_t('Otimização modo ARK'),[
				E('section',{class:'ex-cleanup-panel'},[
					E('div',{class:'ex-cleanup-storage'},[
						E('div',{},[E('span',{class:'ex-kicker'},[_t('ARMAZENAMENTO')]),E('strong',{},[_t('%s% usado').replace('%s', used)]),E('small',{class:'ex-muted'},[_t('%s MB livres de %s MB').replace('%s', Math.round(avail/1024)).replace('%s', Math.round(total/1024))])]),
						data.last_backup?E('code',{},[_t('Último backup: %s').replace('%s', data.last_backup)]):''
					]),
					E('p',{class:'ex-muted'},[_t('Modo ARK remove painéis e serviços dispensáveis para deixar o OpenWrt como base enxuta. SQM, Multi‑WAN, NLBWMon e uHTTPd são mantidos.')]),
					rows.length?E('div',{class:'ex-cleanup-list'},rows):E('p',{class:'ex-muted'},[_t('Nenhum item seguro de otimização encontrado agora.')]),
					E('div',{class:'right'},[E('button',{class:'btn cbi-button cbi-button-neutral','click':closeModal},[_t('Fechar')]),' ',E('button',applyAttrs,[_t('Aplicar selecionados')])])
				])
			]);
		},this)).catch(function(e){if(reloadAfterExpectedDisconnect(e,_t('Comando enviado. O painel perdeu a resposta enquanto o roteador reinicia serviços. Recarregando…'),4200))return;ui.addNotification(null,E('p',{},[e.message]),'danger');});
	}
};
