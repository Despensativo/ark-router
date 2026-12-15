// /src/modules/rrm_adv.js - ARK Router Phase 4 Opt-In Controls (FT-SAE, Puncturing, 11k E-4, AFC)
const _rrmAdv = {
	sock: '/var/run/afcd.sock',
	afcIds: ['afc-serial', 'afc-cert', 'afc-lat', 'afc-lon', 'afc-height', 'afc-sock'],
	css: (function() {
		const m = 'min-width:0;', t = 'min-height:40px;user-select:none;touch-action:manipulation;', fl = 'display:flex;align-items:center;flex-wrap:wrap;gap:8px;' + m;
		return {
			x: 'border:1px solid #8884;border-radius:10px;background:#8881;' + m,
			r: fl, sp: fl + 'justify-content:space-between;', c: 'display:flex;flex-direction:column;gap:5px;' + m,
			g: 'display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:8px;' + m,
			b: t + 'padding:8px 14px;display:inline-flex;align-items:center;gap:6px;font-weight:700',
			in: 'min-height:40px;width:100%;' + m + 'box-sizing:border-box;padding:6px 10px;border-radius:8px;touch-action:manipulation',
			t40: t + 'cursor:pointer;', sm: 'font-size:12px;opacity:.9;'
		};
	})(),
	id: k => 'ex-rrm-adv-' + k,
	el: k => document.getElementById('ex-rrm-adv-' + k),
	bool: v => v === true || v === 1 || /^(1|true)$/i.test(String(v || '')),
	json: s => { try { const o = typeof s === 'string' && s.trim() ? JSON.parse(s) : null; return o && typeof o === 'object' ? o : null; } catch (e) { return null; } },
	div: (st, ch) => E('div', { style: st }, ch),
	pill: (k, cls, txt) => E('span', { id: _rrmAdv.id(k), class: 'ex-pill ' + cls }, [txt]),
	setPill: (k, cls, txt) => { const e = _rrmAdv.el(k); if (e) { e.className = 'ex-pill ' + cls; e.textContent = txt; } },
	setTxt: (k, txt) => { const e = _rrmAdv.el(k); if (e) e.textContent = txt; },
	setChk: (k, on, dis) => {
		const e = _rrmAdv.el(k);
		if (!e) return;
		e.checked = !!on; e.disabled = !!dis;
		if (e.parentNode && e.parentNode.classList) { if (dis) e.parentNode.classList.add('is-disabled'); else e.parentNode.classList.remove('is-disabled'); }
	},
	notify: (msg, lv) => { if (typeof ui !== 'undefined' && ui.addNotification) ui.addNotification(null, E('p', {}, [msg]), lv || 'info'); },
	reason: (code, fb) => {
		const k = String(code || '').trim();
		if (!k) return fb || '';
		const qsdk = _t('Indisponível em firmware QSDK/Qualcomm proprietário.'), drv = _t('Driver Wi-Fi incompatível com FT-SAE centralizado.');
		const cons = _t('Desativado no perfil Conservador (IoT Seguro); selecione Residencial ou Denso.'), noBe = _t('O wpad/hostapd atual não possui suporte Wi-Fi 7 (802.11be / Puncturing).');
		const ehtAuto = _t('Requer rádio 5 GHz ou 6 GHz em EHT80/160/320 com canal em modo auto.'), notPerm = _t('Operação Standard Power (AFC) não permitida pela regulação deste país.');
		const waitAfcd = _t('Aguardando daemon afcd ativo e certificação Standard Power.'), off = _t('Modo offline ou sem suporte ativo para este recurso.');
		const m = {
			qsdk_forbidden: qsdk, qsdk_unsupported: qsdk, qsdk_blocked: qsdk, driver_blocked: drv, driver_unsupported: drv, profile_conservative: cons, conservative_profile: cons,
			qsdk_vendor_managed: _t('Gerenciado pelo driver proprietário QSDK (fora do controle UCI/afcd).'),
			usteer_active_steering: _t('Requer usteer sem steering ativo de probe ou associação.'),
			wpad_basic_or_missing: _t('Requer pacote wpad completo com suporte a FT-SAE e 802.11v (WNM).'),
			requires_multi_ap_cluster: _t('Requer cluster Multi-AP pareado com ao menos um satélite online.'),
			peer_wpad_not_full: _t('Um ou mais satélites usam wpad-basic sem suporte completo a FT-SAE.'),
			mlo_active_blocked: _t('Incompatível com MLO ativo na mesma interface WPA3.'),
			no_eligible_sae_ssid: _t('Nenhum SSID WPA3 (SAE) ativo elegível encontrado.'),
			wpad_no_ieee80211be: noBe, hostapd_no_punct_support: noBe, requires_eht_5g_6g_auto_channel: ehtAuto, requires_eht_80_160_320: ehtAuto,
			driver_no_punct_feature: _t('Driver ou rádio sem suporte a Preamble Puncturing ([ PUNCT ]).'),
			no_eht_capability: _t('Nenhum rádio Wi-Fi 7 (EHT) detectado neste equipamento.'),
			no_5g_6g_radio: _t('Nenhum rádio 5 GHz ou 6 GHz ativo encontrado.'),
			requires_auto_channel_acs: _t('Requer canal em modo automático (ACS) no rádio Wi-Fi 7.'),
			ucode_missing: _t('Interpretador ucode ausente no sistema.'), ubus_missing: _t('Barramento ubus indisponível no sistema.'),
			hostapd_no_rrm_beacon_req: _t('O hostapd atual não expõe rrm_beacon_req via ubus (requer wpad completo).'),
			no_6g_radio: _t('Nenhum rádio 6 GHz detectado neste equipamento.'), country_not_permitted: notPerm, regulatory_not_permitted: notPerm,
			country_not_eligible: _t('País atual restrito ao modo LPI (Low Power Indoor) em 6 GHz.'),
			regulatory_pending_br: _t('Anatel (BR): AFC Standard Power em implantação regulatória (opera em LPI).'),
			wpad_no_config_afc: _t('O wpad instalado não foi compilado com suporte a AFC (CONFIG_AFC).'),
			afcd_missing_or_stopped: waitAfcd, afcd_socket_missing: waitAfcd, user_disabled: off, unsupported: off,
			afcd_sock_down: _t('Fallback automático para LPI: socket do daemon afcd indisponível.'),
			radio_6g_channel_zero: _t('Fallback automático para LPI: rádio 6 GHz sem canal autorizado pelo AFC.'),
			fallback_lpi: _t('Operando em modo seguro LPI após fallback do watchdog AFC.'),
			active_standard_power: _t('Operando em Standard Power 6 GHz com supervisão de watchdog LPI.'),
			ready_opt_in: _t('Hardware e daemon afcd prontos para ativação Standard Power.')
		};
		return m[k] || (/^[a-z0-9_]+$/.test(k) ? (fb || off) : k);
	},
	icon: () => {
		const s = E('span', { 'aria-hidden': 'true', style: 'display:inline-flex;flex-shrink:0' });
		s.innerHTML = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M12 2L3 6v6c0 5.5 3.8 10.3 9 12 5.2-1.7 9-6.5 9-12V6l-9-4z"/></svg>';
		return s;
	},
	chk: (k, fn) => E('label', { 'for': _rrmAdv.id(k), class: 'ex-rrm-chk-label is-disabled', style: _rrmAdv.css.t40 + 'padding:4px 10px;border:1px solid #8884;border-radius:8px;display:inline-flex;align-items:center;gap:8px;font-weight:600' }, [
		E('input', { id: _rrmAdv.id(k), type: 'checkbox', disabled: '', change: fn, style: 'width:18px;height:18px' }), _t('Ativar')
	]),
	inp: (k, lbl, ph) => _rrmAdv.div(_rrmAdv.css.c, [
		E('label', { 'for': _rrmAdv.id(k), style: _rrmAdv.css.sm + 'font-weight:700' }, [lbl]),
		E('input', { id: _rrmAdv.id(k), type: 'text', class: 'cbi-input-text', placeholder: ph || '', disabled: '', style: _rrmAdv.css.in, change: ev => { if (ev && ev.currentTarget) ev.currentTarget._dirty = true; } })
	]),
	def: () => ({
		ok: false,
		ft_sae: { enabled: false, eligible: false, reason: '', wpad_full: false, peers_online: 0, peers_capable: 0, sae_ssids: 0, has_sae_mixed: false },
		puncturing: { enabled: false, threshold: 75, eligible: false, reason: '', phy_punct: false, is_auto: false, has_eht: false },
		beacon_11k: { enabled: false, eligible: false, reason: '', count: 0, entries: [] },
		afc: { enabled: false, state: 'unavailable', reason: '', country: '', country_policy: 'not_permitted', has_6g: false, wpad_has_afc: false, afcd_ready: false, freq_range: '', fallback_lpi: true, last_fallback_reason: '', serial_number: '', cert_id: '', lat: '', lon: '', height_m: '', afcd_sock: _rrmAdv.sock }
	})
};

const rrmAdvMethods = {
	rrmAdvSection: function() {
		const A = _rrmAdv, ex = A.el('phase4');
		if (ex) return ex;
		const c = A.css, rowCss = c.x + 'padding:10px 12px;' + c.c + 'gap:8px';
		const pSel = E('select', {
			id: A.id('punct-thresh'), class: 'cbi-input-select', 'aria-label': _t('Limiar ACS'), disabled: '', style: c.in + ';width:auto;min-width:155px',
			change: ev => { const k = A.el('punct-toggle'); if (k && k.checked) return this.saveRrmPuncturing(ev && ev.currentTarget); }
		}, [['75', _t('75 (Recomendado)')], ['60', '60'], ['85', '85']].map(o => E('option', { value: o[0], selected: o[0] === '75' ? '' : null }, [o[1]])));
		pSel.value = '75';

		const ftRow = A.div(rowCss, [
			A.div(c.sp, [E('strong', {}, [_t('FT-SAE Centralizado (WPA3 + 802.11r)')]), A.pill('ftsae-pill', 'standby', _t('Indisponível'))]),
			E('small', { id: A.id('ftsae-msg'), style: c.sm }, [_t('Modo offline ou sem suporte ativo para este recurso.')]),
			E('small', { id: A.id('ftsae-mixed'), style: 'display:none;' + c.sm }, [_t('Aviso: SSID em modo sae-mixed detectado; prefira WPA3 puro (sae) para melhor estabilidade.')]),
			A.div(c.r, [
				A.chk('ftsae-toggle', ev => this.toggleRrmFtSae(ev && ev.currentTarget)),
				E('button', { id: A.id('ftsae-sync'), type: 'button', class: 'btn cbi-button cbi-button-action', disabled: '', style: c.b, click: ev => this.syncRrmFtSae(ev && ev.currentTarget) }, [_t('Sincronizar Chaves')])
			])
		]);

		const punctRow = A.div(rowCss, [
			A.div(c.sp, [E('strong', {}, [_t('Preamble Puncturing (Wi-Fi 7 ACS)')]), A.pill('punct-pill', 'standby', _t('Indisponível neste hardware/driver'))]),
			E('small', { id: A.id('punct-msg'), style: c.sm }, [_t('Requer rádio Wi-Fi 7 (EHT), suporte [ PUNCT ] e canal em modo auto.')]),
			A.div(c.r, [A.chk('punct-toggle', ev => this.saveRrmPuncturing(ev && ev.currentTarget)), pSel])
		]);

		const k11Row = A.div(rowCss, [
			A.div(c.sp, [E('strong', {}, [_t('Coleta 802.11k Tabela E-4')]), A.div(c.r, [A.pill('11k-count', 'standby', _t('Relatórios coletados: %s').replace('%s', '0')), A.pill('11k-pill', 'standby', _t('Indisponível'))])]),
			E('small', { id: A.id('11k-msg'), style: c.sm }, [_t('Modo offline ou sem suporte ativo para este recurso.')]),
			A.div(c.r, [A.chk('11k-toggle', ev => this.toggleRrm11k(ev && ev.currentTarget))])
		]);

		const afcFields = [
			[A.afcIds[0], _t('Número de série'), 'SN-0001'], [A.afcIds[1], _t('Cert ID'), 'US_47_CFR_PART_15_SUBPART_E:ID'],
			[A.afcIds[2], _t('Latitude'), '37.7749'], [A.afcIds[3], _t('Longitude'), '-122.4194'],
			[A.afcIds[4], _t('Altura (m)'), '3'], [A.afcIds[5], _t('Socket afcd'), A.sock]
		];
		const afcRow = A.div(rowCss, [
			A.div(c.sp, [E('strong', {}, [_t('AFC 6 GHz (Standard Power)')]), A.pill('afc-pill', 'standby', _t('Indisponível no hardware/wpad'))]),
			E('small', { id: A.id('afc-msg'), style: c.sm }, [_t('Modo offline ou sem suporte ativo para este recurso.')]),
			E('div', { id: A.id('afc-fields'), style: c.g }, afcFields.map(f => A.inp(f[0], f[1], f[2]))),
			A.div(c.r, [
				A.chk('afc-enable', () => {}),
				E('button', { id: A.id('afc-save'), type: 'button', class: 'btn cbi-button cbi-button-positive', disabled: '', style: c.b, click: ev => this.saveRrmAfc(ev && ev.currentTarget) }, [_t('Salvar AFC')])
			])
		]);

		return E('details', {
			id: A.id('phase4'), style: 'margin-top:12px;' + c.x,
			toggle: ev => (ev && ev.currentTarget && ev.currentTarget.open) ? this.updateRrmAdvUI(true) : undefined
		}, [
			E('summary', { id: A.id('phase4-summary'), style: c.t40 + 'padding:8px 12px;font-weight:700;' + c.sp }, [
				E('span', { style: c.r }, [A.icon(), _t('Recursos Avançados (Opt-In)')]),
				E('span', { style: c.sm }, [_t('Expandir / Recolher')])
			]),
			A.div('padding:4px 12px 14px;' + c.c + 'gap:10px', [
				E('small', { style: c.sm }, [_t('Recursos experimentais desligados por padrão e protegidos por validação de hardware.')]),
				ftRow, punctRow, k11Row, afcRow
			])
		]);
	},

	_rrmAdvApplyDom: function(st) {
		const A = _rrmAdv, def = A.def(), s = st || def, off = _t('Modo offline ou sem suporte ativo para este recurso.');
		const ft = Object.assign({}, def.ft_sae, s.ft_sae), pu = Object.assign({}, def.puncturing, s.puncturing);
		const k11 = Object.assign({}, def.beacon_11k, s.beacon_11k), afc = Object.assign({}, def.afc, s.afc);
		this._rrmAdvState = { ok: !!s.ok, ft_sae: ft, puncturing: pu, beacon_11k: k11, afc };

		const ftOn = A.bool(ft.enabled), ftElig = A.bool(ft.eligible);
		A.setPill('ftsae-pill', ftOn || ftElig ? 'online' : 'standby', ftOn ? _t('Ativo') : (ftElig ? _t('Elegível') : _t('Indisponível')));
		const ftDef = (ftOn || ftElig) ? _t('Peers capazes: %s/%s').replace('%s', String(ft.peers_capable || 0)).replace('%s', String(ft.peers_online || 0)) : off;
		A.setTxt('ftsae-msg', (!ft.reason || ft.reason === 'ready') ? ftDef : A.reason(ft.reason, ftDef));
		const ftMix = A.el('ftsae-mixed'), ftSync = A.el('ftsae-sync');
		if (ftMix) ftMix.style.display = A.bool(ft.has_sae_mixed) ? 'block' : 'none';
		A.setChk('ftsae-toggle', ftOn, !ftElig && !ftOn);
		if (ftSync) ftSync.disabled = !ftElig || !ftOn;

		const puOn = A.bool(pu.enabled), puElig = A.bool(pu.eligible), puSel = A.el('punct-thresh');
		const puDef = (puOn || puElig) ? _t('Pronto para canais largos Wi-Fi 7 (EHT) em modo automático.') : _t('Requer rádio Wi-Fi 7 (EHT), suporte [ PUNCT ] e canal em modo auto.');
		A.setPill('punct-pill', puOn || puElig ? 'online' : 'standby', puOn ? _t('Ativo') : (puElig ? _t('Suportado') : _t('Indisponível neste hardware/driver')));
		A.setTxt('punct-msg', (!pu.reason || pu.reason === 'ready') ? puDef : A.reason(pu.reason, puDef));
		A.setChk('punct-toggle', puOn, !puElig && !puOn);
		if (puSel) { const th = +pu.threshold; puSel.value = th >= 50 && th <= 90 ? String(th) : '75'; puSel.disabled = !puElig; }

		const kOn = A.bool(k11.enabled), kElig = A.bool(k11.eligible), kCnt = +k11.count || 0;
		const kDef = (kOn || kElig) ? _t('Coleta passiva e Beacon Table via ubus pronta sem impacto em clientes IoT.') : off;
		A.setPill('11k-pill', kOn || kElig ? 'online' : 'standby', kOn ? _t('Ativo') : (kElig ? _t('Suportado') : _t('Indisponível')));
		A.setPill('11k-count', kCnt > 0 ? 'online' : 'standby', _t('Relatórios coletados: %s').replace('%s', String(kCnt)));
		A.setTxt('11k-msg', (!k11.reason || k11.reason === 'ready') ? kDef : A.reason(k11.reason, kDef));
		A.setChk('11k-toggle', kOn, !kElig && !kOn);

		const afcOn = A.bool(afc.enabled), afcSt = String(afc.state || 'unavailable'), pol = String(afc.country_policy || '');
		const canAfc = A.bool(afc.has_6g) && A.bool(afc.wpad_has_afc) && A.bool(afc.afcd_ready) && pol === 'eligible_commercial';
		let aCls = 'standby', aLbl = _t('Indisponível no hardware/wpad');
		if (afcSt === 'active_sp') { aCls = 'online'; aLbl = _t('Ativo (Standard Power)'); }
		else if (afcSt === 'fallback_lpi') aLbl = _t('Fallback LPI');
		else if (afcSt === 'regulatory_pending' || (afcSt !== 'unavailable' && pol === 'regulatory_pending')) aLbl = _t('BR: Regulatório em implantação (Lower 6 GHz)');
		else if (afcSt === 'ready_pending') aLbl = _t('Pronto — aguardando afcd/certificação');
		A.setPill('afc-pill', aCls, aLbl);
		const afcRaw = afc.last_fallback_reason || afc.reason || '';
		const afcBase = (!afcRaw || afcRaw === 'ready') ? (canAfc ? _t('Hardware e daemon afcd prontos para ativação Standard Power.') : off) : A.reason(afcRaw, off);
		A.setTxt('afc-msg', [afcBase, afc.freq_range ? _t('Faixa permitida: %s MHz').replace('%s', String(afc.freq_range)) : ''].filter(Boolean).join(' • '));
		[afc.serial_number, afc.cert_id, afc.lat, afc.lon, afc.height_m, afc.afcd_sock || A.sock].forEach((val, i) => {
			const el = A.el(A.afcIds[i]); if (el) { if (!el._dirty) el.value = val != null ? String(val) : ''; el.disabled = !canAfc; }
		});
		const aSave = A.el('afc-save');
		A.setChk('afc-enable', afcOn, !canAfc && !afcOn);
		if (aSave) aSave.disabled = !canAfc && !afcOn;
	},

	updateRrmAdvUI: function(dataOrForce, force, disc) {
		const A = _rrmAdv, det = A.el('phase4'), isForce = dataOrForce === true || force === true;
		if (!det || (!isForce && !det.open)) return Promise.resolve();
		const now = Date.now();
		if ((!isForce && this._rrmAdvTs && now - this._rrmAdvTs < 8000) || this._rrmAdvBusy) return Promise.resolve();
		this._rrmAdvBusy = true; this._rrmAdvTs = now;
		if (typeof fs === 'undefined' || !fs.exec) { this._rrmAdvBusy = false; this._rrmAdvApplyDom(A.def()); return Promise.resolve(A.def()); }
		return Promise.resolve(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-adv-status'])).then(res => {
			this._rrmAdvBusy = false;
			const st = (res && res.code === 0 ? A.json(res.stdout) : null) || A.def();
			this._rrmAdvApplyDom(st); return st;
		}).catch(err => {
			this._rrmAdvBusy = false;
			if (disc && typeof reloadAfterExpectedDisconnect === 'function') reloadAfterExpectedDisconnect(err, _t('Configuração Wi-Fi aplicada. Reconectando ao roteador…'), 2500);
			const fb = A.def(); this._rrmAdvApplyDom(fb); return fb;
		});
	},
	_rrmAdvRun: function(prom, ctrl, okMsg, onErr, disc) {
		const A = _rrmAdv, errFb = _t('Falha ao atualizar recurso avançado RRM');
		if (ctrl) ctrl.disabled = true;
		return Promise.resolve(prom).then(res => {
			if (typeof checkControlResult === 'function') checkControlResult(res, errFb);
			else if (!res || res.code) throw new Error((res && res.stderr) ? _t(res.stderr) : _t(errFb));
			const j = A.json(res && res.stdout);
			if (j && j.ok === false) throw new Error((res && res.stderr) || A.reason(j.reason || j.error, errFb));
			if (ctrl) ctrl.disabled = false;
			if (okMsg) A.notify(okMsg, 'info');
			return this.updateRrmAdvUI(true, true, disc).then(() => true);
		}).catch(e => {
			if (ctrl) ctrl.disabled = false;
			if (disc && typeof reloadAfterExpectedDisconnect === 'function' && reloadAfterExpectedDisconnect(e, _t('Configuração Wi-Fi aplicada. Reconectando ao roteador…'), 2500)) return false;
			if (onErr) onErr();
			A.notify(_t(String((e && e.message) || e || errFb)), 'danger');
			return false;
		});
	},
	toggleRrmFtSae: function(chk) {
		const on = !!(chk && chk.checked);
		return this._rrmAdvRun(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-ftsae-toggle', on ? '1' : '0']), chk, _t('Alteração aplicada com sucesso.'), () => { if (chk) _rrmAdv.setChk('ftsae-toggle', !on, false); }, true);
	},
	syncRrmFtSae: function(btn) {
		return this._rrmAdvRun(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-ftsae-sync']), btn, _t('Chaves FT-SAE sincronizadas com a frota.'));
	},
	saveRrmPuncturing: function(ctrl) {
		const A = _rrmAdv, chk = A.el('punct-toggle'), sel = A.el('punct-thresh');
		const on = !!(chk && chk.checked), th = +(sel && sel.value) || 75, val = on ? String(th >= 50 && th <= 90 ? th : 75) : '0';
		return this._rrmAdvRun(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-punct-set', val]), ctrl, _t('Alteração aplicada com sucesso.'), () => { if (ctrl === chk && chk) A.setChk('punct-toggle', !on, false); }, true);
	},
	toggleRrm11k: function(chk) {
		const on = !!(chk && chk.checked);
		return this._rrmAdvRun(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-11k-toggle', on ? '1' : '0']), chk, _t('Alteração aplicada com sucesso.'), () => { if (chk) _rrmAdv.setChk('11k-toggle', !on, false); });
	},
	saveRrmAfc: function(btn) {
		const A = _rrmAdv, gv = i => String((A.el(A.afcIds[i]) || {}).value || '').trim(), on = !!((A.el('afc-enable') || {}).checked);
		const args = ['rrm-afc-set', on ? '1' : '0', gv(0), gv(1), gv(2), gv(3), gv(4), gv(5) || A.sock];
		return this._rrmAdvRun(fs.exec('/usr/sbin/equipe-dashboard-control', args), btn, _t('Alteração aplicada com sucesso.'), null, true).then(ok => {
			if (ok === true) A.afcIds.forEach(k => { const el = A.el(k); if (el) el._dirty = false; });
			return ok;
		});
	}
};
