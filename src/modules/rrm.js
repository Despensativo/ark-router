// /src/modules/rrm.js - ARK Router Smart RRM, Auto-TPC & Multi-AP RF Panel
const _rrm = {
	ids: ['channel-mode', 'tpc-mode', 'roaming-profile', 'quiet-hour', 'allow-dfs-160', 'policy-6g-2ap'],
	css: (function() {
		const m = 'min-width:0;', t = 'min-height:40px;user-select:none;touch-action:manipulation;', fl = 'display:flex;align-items:center;flex-wrap:wrap;gap:8px;' + m;
		return {
			b: t + 'padding:8px 14px;display:inline-flex;align-items:center;gap:6px;font-weight:700',
			s: 'min-height:40px;width:100%;' + m + 'box-sizing:border-box;padding:6px 10px;border-radius:8px;touch-action:manipulation',
			x: 'border:1px solid #8884;border-radius:10px;background:#8881;' + m,
			g: 'display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:12px;' + m,
			r: fl, sp: fl + 'justify-content:space-between;', c: 'display:flex;flex-direction:column;gap:5px;' + m,
			n: 'font-variant-numeric:tabular-nums;', sm: 'font-size:12px;opacity:.9;', t40: t + 'cursor:pointer;',
			th: 'text-align:left;padding:8px 10px;font-size:12px;font-weight:800;white-space:nowrap;border-bottom:1px solid #8884',
			td: 'padding:8px 10px;font-size:12.5px;white-space:nowrap;border-bottom:1px solid #8882;',
			el: 'overflow:hidden;text-overflow:ellipsis;white-space:nowrap;' + m
		};
	})(),
	id: i => 'ex-rrm-' + _rrm.ids[i],
	el: i => document.getElementById(typeof i === 'number' ? _rrm.id(i) : i),
	arr: x => Array.isArray(x) ? x : [],
	ok: v => v != null && v !== '',
	bool: v => v === true || v === 1 || /^(1|true)$/i.test(String(v || '')),
	json: s => { try { const o = typeof s === 'string' && s.trim() ? JSON.parse(s) : null; return o && typeof o === 'object' ? o : null; } catch (e) { return null; } },
	band: b => /^2/.test(b || '') ? '2,4 GHz' : (/^5/.test(b || '') ? '5 GHz' : (/^6/.test(b || '') ? '6 GHz' : String(b || '—'))),
	pill: (k, t, tip) => E('span', tip ? { class: 'ex-pill ' + k, title: tip } : { class: 'ex-pill ' + k }, [t]),
	div: (st, ch) => E('div', { style: st }, ch),
	ui: (m, ...a) => typeof ui !== 'undefined' && ui[m] ? ui[m](...a) : null,
	note: (msg, lv) => _rrm.ui('addNotification', null, E('p', {}, [msg]), lv || 'info'),
	close: ev => typeof closeModal === 'function' ? closeModal(ev) : _rrm.ui('hideModal'),
	read: p => typeof fs !== 'undefined' && fs.read ? Promise.resolve(fs.read(p)).catch(() => '') : Promise.resolve(''),
	peers: r => Array.isArray(r) ? r : (r && typeof r === 'object' ? (r.peers || r.nodes ? _rrm.arr(r.peers || r.nodes) : Object.keys(r).reduce((a, k) => (r[k] && typeof r[k] === 'object' && a.push(Object.assign({ node_id: k }, r[k])), a), [])) : []),
	icon: k => {
		const d = { rf: 'M5 13a10 10 0 0 1 14 0M2 9a15 15 0 0 1 20 0M9 16a5 5 0 0 1 6 0M12 20h.1', sl: 'M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6', mp: 'M1 6v16l7-4 8 4 7-4V2l-7 4-8-4-7 4zm7-4v16m8-12v16', sv: 'M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2zM17 21v-8H7v8M7 3v5h8', lk: 'M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-2 2M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l2-2' };
		const s = E('span', { 'aria-hidden': 'true', style: 'display:inline-flex;flex-shrink:0' });
		s.innerHTML = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="' + (d[k] || d.rf) + '"/></svg>';
		return s;
	},
	btn: (id, kind, lbl, ic, fn, dis) => E('button', Object.assign({ id, type: 'button', class: kind === 'mini' ? 'ex-mini-button' : 'btn cbi-button cbi-button-' + kind, style: _rrm.css.b, click: fn }, dis ? { disabled: '' } : {}), ic ? [_rrm.icon(ic), lbl] : [lbl]),
	defCfg: data => {
		const R = _rrm, w = (data && data.wireless && data.wireless.values) || {}, byB = {};
		Object.values(w).forEach(s => {
			if (!s || s['.type'] !== 'wifi-device') return;
			const b = (s.band || '') + '|' + (s.hwmode || ''), n = /^2|g/i.test(b) ? '2g' : (/^6/i.test(b) ? '6g' : (/^5|a/i.test(b) ? '5g' : ''));
			if (!n || byB[n]) return;
			const tx = +s.txpower, has = isFinite(tx) && R.ok(s.txpower);
			byB[n] = { band: n, channel: s.channel || 'auto', txpower: has ? tx : null, eirp: has ? tx + 3 : null };
		});
		const d = (data && data.equipeDashboard && data.equipeDashboard.values) || {}, r = d.rrm || {}, rm = d.roaming || {}, m = d.mesh || {}, g = d.general || {}, rl = String(m.role || g.role || 'solo').toLowerCase();
		return { ok: false, channel_mode: r.channel_mode || 'local_auto', tpc_mode: r.tpc_mode || 'balanced', roaming_profile: rm.profile || r.roaming_profile || 'residential', quiet_hour: r.quiet_hour || '03:00', allow_dfs_160: R.bool(r.allow_dfs_160), policy_6g_2ap: r.policy_6g_2ap || 'asymmetric', role: rl === 'master' ? 'master' : (/^(secondary|satellite|ap|hub)$/.test(rl) ? 'secondary' : 'solo'), has_cluster_token: !!m.cluster_token, master_ip: m.master_ip || g.master_ip || '', peers: [], local_radios: ['2g', '5g', '6g'].map(b => byB[b]).filter(Boolean), state: {} };
	},
	pills: (box, radios, peers) => {
		const R = _rrm, c = R.css, host = box || R.el('ex-rrm-band-pills'), list = R.arr(radios);
		if (!host) return;
		host.textContent = '';
		const closeAny = R.arr(peers).some(p => p && p.online !== false && (p.proximity_warn || (typeof p.pathloss_db === 'number' && p.pathloss_db > 0 && p.pathloss_db < 48)));
		const p5 = R.arr(peers).filter(p => p && p.online !== false && (!p.band || p.band === '5g') && typeof p.rssi_dbm === 'number');
		const close5 = p5.some(p => p.rssi_dbm > -48);
		const overlap5 = !closeAny && !close5 && p5.some(p => p.rssi_dbm > -62);
		if (!list.length) return host.appendChild(R.pill('standby', _t('Aguardando telemetria dos rádios')));
		list.forEach(r => {
			if (!r) return;
			const tx = R.ok(r.txpower) ? r.txpower + ' dBm' : _t('Auto'), eirp = R.ok(r.eirp) ? ' / ' + r.eirp + ' dBm EIRP' : '';
			const chip = R.div(c.x + c.r + 'display:inline-flex;padding:6px 10px;font-size:12px;', [E('strong', {}, [R.band(r.band)]), E('span', { style: c.n }, [tx + eirp + (r.channel ? ' • ch ' + r.channel : '')])]);
			if (R.bool(r.chd_veto)) chip.appendChild(R.pill('standby', _t('Proteção CHD'), r.chd_reason ? _t(String(r.chd_reason)) : _t('Cliente isolado protegido')));
			if (R.bool(r.proximity_warn) || closeAny || (close5 && /^5/.test(r.band || ''))) chip.appendChild(R.pill('standby', _t('Proximidade alta'), _t('Roteadores próximos detectados')));
			else if (overlap5 && /^5/.test(r.band || '')) chip.appendChild(R.pill('standby', _t('Sobreposição 5 GHz'), _t('AP vizinho ouvido acima de -62 dBm: considere reduzir a potência TX 5 GHz do nó mais forte para melhorar o roaming Apple/Android.')));
			host.appendChild(chip);
		});
	}
};

const rrmMethods = {
	rrmCard: function(data) {
		const R = _rrm, ex = R.el('ex-wifi-rrm-section');
		if (ex) return ex;
		const c = R.css, cfg = R.defCfg(data || this.currentData || {}), dirty = ev => { if (ev && ev.currentTarget) ev.currentTarget._dirty = true; };
		this._rrmState = cfg;
		const sel = (i, lbl, opts, val) => {
			const elId = R.id(i), s = E('select', { id: elId, class: 'cbi-input-select', 'aria-label': lbl, style: c.s, change: dirty }, opts.map(o => E('option', { value: o[0], selected: o[0] === val ? '' : null }, [o[1]])));
			s.value = val;
			return R.div(c.c, [E('label', { 'for': elId, style: 'font-weight:700' }, [lbl]), s]);
		};
		const tAct = E('div', { class: 'ex-card-title-actions' }, [E('span', { id: 'ex-rrm-status-pill', class: 'ex-pill standby' }, [_t('AUTO LOCAL')])]);
		const title = E('div', { class: 'ex-card-title' }, [R.div('min-width:0', [E('span', { class: 'ex-kicker' }, [_t('OTIMIZAÇÃO DE RÁDIO & FROTA')]), E('h3', {}, [E('span', { class: 'ex-rrm-h3-title', style: 'display:inline-flex;align-items:center;gap:8px' }, [R.icon('rf'), _t('Smart RRM & Multi-AP')])])]), tAct]);
		const hrs = '00,01,02,03,04,05,06,22,23'.split(',').map(h => [h + ':00', h + ':00']);
		const recInputs = E('div', { id: 'ex-rrm-reconnect-inputs', style: 'display:none;' + c.r + 'flex:2 1 250px' }, [
			E('input', { id: 'ex-rrm-pair-token', type: 'text', class: 'cbi-input-text', 'aria-label': _t('Código de Pareamento (180s)'), placeholder: _t('Código de Pareamento (180s)'), style: c.s + ';width:auto;flex:1 1 140px', change: dirty }),
			E('input', { id: 'ex-rrm-master-ip', type: 'text', class: 'cbi-input-text', 'aria-label': _t('IP do Mestre (opcional)'), placeholder: _t('IP do Mestre (opcional)'), value: cfg.master_ip || '', style: c.s + ';width:auto;flex:1 1 130px', change: dirty })
		]);
		const adv = E('details', { id: 'ex-rrm-advanced-details', style: 'margin-top:12px;' + c.x }, [
			E('summary', { id: 'ex-rrm-advanced-summary', style: c.t40 + 'padding:8px 12px;font-weight:700;' + c.sp }, [E('span', { style: c.r }, [R.icon('sl'), _t('Opções Avançadas')]), E('span', { style: c.sm }, [_t('Expandir / Recolher')])]),
			R.div('padding:4px 12px 14px;' + c.c + 'gap:12px', [
				R.div(c.g, [R.div(c.c, [sel(3, _t('Janela Silenciosa'), hrs, cfg.quiet_hour), E('small', { style: c.sm }, [_t('Atua somente com tráfego < 2 Mbps.')])]), sel(5, _t('Política 6 GHz (2 APs)'), [['asymmetric', _t('Assimétrica 320+160 MHz')], ['symmetric', _t('Simétrica 160+160 MHz')]], cfg.policy_6g_2ap)]),
				E('label', { 'for': R.id(4), style: c.t40 + 'padding:6px 10px;' + c.x + c.r }, [E('input', { id: R.id(4), type: 'checkbox', checked: cfg.allow_dfs_160 ? '' : null, change: dirty, style: 'width:18px;height:18px' }), _t('Permitir 5 GHz 160 MHz com DFS (canais 36 / 100)')]),
				E('div', { id: 'ex-rrm-reconnect-row', style: 'display:none;padding:10px 12px;border-radius:10px;border:1px solid #f59e0b66;background:#f59e0b14;' + c.sp }, [
					R.div(c.c + 'flex:1 1 190px', [
						R.div(c.r, [E('strong', {}, [_t('Token do Cluster')]), E('span', { id: 'ex-rrm-pair-code', class: 'ex-pill online', style: 'display:none;font-family:monospace;user-select:all;' + c.n }, [])]),
						E('small', { id: 'ex-rrm-reconnect-hint', style: c.sm }, [_t('Reconecta satélites sem refazer o pareamento.')])
					]),
					recInputs,
					R.btn('ex-rrm-reconnect-btn', 'action', _t('Reconectar Cluster (180s)'), 'lk', ev => this.reconnectRrmCluster(ev && ev.currentTarget))
				])
			])
		]);
		const sels = [
			[0, _t('Modo de Canais'), [['manual', _t('Manual')], ['local_auto', _t('Auto Inteligente (Local)')], ['multi_ap', _t('Auto Coordenado Multi-AP (RRM)')]], cfg.channel_mode],
			[1, _t('Potência TX'), [['manual', _t('Manual')], ['balanced', _t('Equilibrado (Estático)')], ['auto_tpc', _t('Auto-TPC Inteligente')]], cfg.tpc_mode],
			[2, _t('Perfil de Roaming & Balanceamento'), [['conservative', _t('Conservador (IoT Seguro)')], ['residential', _t('Residencial Equilibrado')], ['dense', _t('Denso / Escritório (Airtime)')]], cfg.roaming_profile]
		];
		const body = E('div', { class: 'ex-card-collapse-body' }, [E('div', { class: 'ex-card-collapse-inner' }, [
			E('p', { id: 'ex-rrm-summary', style: 'margin:4px 0 10px' }, [_t('Coordena canais, potência TX (CHD) e perfil de roaming.')]),
			E('div', { id: 'ex-rrm-band-pills', style: c.r + 'margin-bottom:12px' }),
			R.div(c.g, sels.map(s => sel(s[0], s[1], s[2], s[3]))), adv,
			R.div(c.r + 'margin-top:14px', [
				R.btn('ex-rrm-save-btn', 'positive', _t('Salvar Preferências RRM'), 'sv', ev => this.saveRrmConfig(ev && ev.currentTarget)),
				R.btn('ex-rrm-simulate-btn', 'mini', _t('Simular Otimização / Mapa de RF'), 'mp', () => this.openRrmSimulateModal())
			]),
			this.rrmAdvSection ? this.rrmAdvSection(data) : ''
		])]);
		const card = E('section', { id: 'ex-wifi-rrm-section', class: 'ex-card ex-rrm-card', 'data-ark-panels': 'wifi all', style: 'margin:0 0 20px' }, [title, body]);
		if (typeof setupCardAccordion === 'function') {
			const acc = setupCardAccordion({ id: 'rrm', cardEl: card, titleEl: title, bodyEl: body, isActive: cfg.channel_mode === 'multi_ap' || cfg.tpc_mode === 'auto_tpc' });
			if (acc && acc.expandBtn) tAct.appendChild(acc.expandBtn);
		}
		R.pills(card.querySelector ? card.querySelector('#ex-rrm-band-pills') : null, cfg.local_radios, cfg.peers);
		return card;
	},

	_rrmDom: function(st) {
		if (!st) return;
		const R = _rrm;
		this._rrmState = st;
		[st.channel_mode || 'local_auto', st.tpc_mode || 'balanced', st.roaming_profile || 'residential', st.quiet_hour || '03:00', null, st.policy_6g_2ap || 'asymmetric'].forEach((v, i) => {
			const e = R.el(i); if (e && !e._dirty) { if (i === 4) e.checked = R.bool(st.allow_dfs_160); else e.value = String(v); }
		});
		const peers = R.peers(st.peers), on = peers.filter(p => p && p.online !== false && p.status !== 'offline').length;
		const role = String(st.role || 'solo').toLowerCase(), tok = R.bool(st.has_cluster_token), secNoTok = role === 'secondary' && !tok;
		const pSt = st.channel_mode === 'multi_ap' || st.tpc_mode === 'auto_tpc' ? 'online' : 'standby', pLb = st.channel_mode === 'multi_ap' ? _t('MULTI-AP ATIVO') : (st.channel_mode === 'manual' ? _t('MANUAL') : _t('AUTO LOCAL'));
		if (typeof setPill === 'function') setPill('ex-rrm-status-pill', pSt, pLb);
		else { const p = R.el('ex-rrm-status-pill'); if (p) { p.className = 'ex-pill ' + pSt; p.textContent = pLb; } }
		const sum = R.el('ex-rrm-summary'), row = R.el('ex-rrm-reconnect-row'), hint = R.el('ex-rrm-reconnect-hint'), inps = R.el('ex-rrm-reconnect-inputs'), mip = R.el('ex-rrm-master-ip'), ce = R.el('ex-rrm-pair-code');
		if (sum) sum.textContent = _t('Papel: %s • Peers online: %s • Janela: %s').replace('%s', role === 'master' ? _t('Mestre') : (role === 'secondary' ? _t('Sub-roteador') : _t('Solo'))).replace('%s', on).replace('%s', st.quiet_hour || '03:00');
		if (row) { row.style.display = secNoTok || role === 'master' ? 'flex' : 'none'; if (hint) hint.textContent = secNoTok ? _t('Token ausente. Reconecte sem refazer o Wi-Fi.') : _t('Abre janela de 180s no Mestre para satélites legados.'); }
		if (inps) inps.style.display = secNoTok ? 'flex' : 'none';
		if (mip && !mip._dirty && !mip.value && st.master_ip) mip.value = String(st.master_ip);
		if (ce && (!this._rrmPairCode || Date.now() > this._rrmPairCode.exp || role === 'secondary')) ce.style.display = 'none';
		R.pills(null, st.local_radios, peers);
	},

	updateRrmUI: function(data, force) {
		const R = _rrm, cur = data || this.currentData || {};
		if (!R.el('ex-wifi-rrm-section')) { const m = R.el('ex-wifi-mesh-section'); if (m && m.parentNode) m.parentNode.insertBefore(this.rrmCard(cur), m.nextSibling); else return Promise.resolve(); }
		const now = Date.now();
		if ((!force && this._rrmTs && now - this._rrmTs < 8000) || this._rrmBusy) return Promise.resolve();
		this._rrmBusy = true; this._rrmTs = now;
		const base = R.defCfg(cur), rpcP = typeof fs !== 'undefined' && fs.exec ? Promise.resolve(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-status'])).catch(() => null) : Promise.resolve(null);
		return Promise.all([rpcP, R.read('/tmp/ark-cluster-peers.json'), R.read('/tmp/ark-rrm-state.json')]).then(r => {
			this._rrmBusy = false;
			const rpc = r[0] && r[0].code === 0 ? R.json(r[0].stdout) : null, fP = R.peers(R.json(r[1])), fS = R.json(r[2]), out = Object.assign({}, base, rpc && Object.keys(rpc).length ? rpc : {});
			if (!R.peers(out.peers).length && fP.length) out.peers = fP;
			if (fS && (!out.state || !Object.keys(out.state).length)) out.state = fS;
			if (!R.arr(out.local_radios).length) out.local_radios = base.local_radios;
			this._rrmDom(out);
			if (this.updateRrmAdvUI) this.updateRrmAdvUI(cur);
			return out;
		}).catch(() => { this._rrmBusy = false; this._rrmDom(base); return base; });
	},

	_rrmRpc: function(prom, err, btn, ok, onOk, disc) {
		if (btn) btn.disabled = true;
		return Promise.resolve(prom).then(res => {
			if (typeof checkControlResult === 'function') checkControlResult(res, err);
			else if (!res || res.code) throw new Error((res && res.stderr) ? _t(res.stderr) : _t(err));
			if (btn) btn.disabled = false;
			if (onOk) onOk(res);
			if (ok) _rrm.note(ok, 'info');
			return this.updateRrmUI(this.currentData, true);
		}).catch(e => {
			if (btn) btn.disabled = false;
			if (disc && typeof reloadAfterExpectedDisconnect === 'function' && reloadAfterExpectedDisconnect(e, _t('Otimização RRM enviada. Reconectando…'), 2000)) return;
			_rrm.note(_t(String((e && e.message) || e || err)), 'danger');
		});
	},

	saveRrmConfig: function(btn) {
		const R = _rrm, g = (i, d) => (R.el(i) || {}).value || d;
		const args = ['rrm-config-set', g(0, 'local_auto'), g(1, 'balanced'), g(2, 'residential'), g(3, '03:00'), (R.el(4) || {}).checked ? '1' : '0', g(5, 'asymmetric')];
		return this._rrmRpc(fs.exec('/usr/sbin/equipe-dashboard-control', args), _t('Falha ao salvar RRM'), btn, _t('Preferências RRM salvas com sucesso.'), () => R.ids.forEach((_, i) => { const e = R.el(i); if (e) e._dirty = false; }));
	},

	reconnectRrmCluster: function(btn) {
		const R = _rrm, st = this._rrmState || {}, isSec = String(st.role || '').toLowerCase() === 'secondary' && !R.bool(st.has_cluster_token);
		if (isSec) {
			const tok = String((R.el('ex-rrm-pair-token') || {}).value || '').trim(), mip = String((R.el('ex-rrm-master-ip') || {}).value || '').trim();
			if (!tok) { R.note(_t('Informe o código de pareamento (180s) gerado no Roteador Mestre.'), 'warning'); return Promise.resolve(false); }
			return this._rrmRpc(fs.exec('/usr/sbin/equipe-dashboard-control', ['cluster-reconnect', tok, mip]), _t('Falha ao reconectar cluster'), btn, _t('Sub-roteador reconectado ao cluster com sucesso.'));
		}
		return this._rrmRpc(fs.exec('/usr/sbin/equipe-dashboard-control', ['cluster-reconnect']), _t('Falha ao reconectar cluster'), btn, null, res => {
			const j = R.json(res && res.stdout) || {}, tk = String(j.token || '').trim(), ex = +j.expires_in || 180, ce = R.el('ex-rrm-pair-code');
			if (tk) {
				this._rrmPairCode = { token: tk, exp: Date.now() + ex * 1000 };
				if (ce) { ce.style.display = 'inline-flex'; ce.textContent = _t('Código (%ss): %s').replace('%s', String(ex)).replace('%s', tk); }
				R.note(_t('Janela de reconexão (%ss) aberta. Código: %s').replace('%s', String(ex)).replace('%s', tk), 'info');
			} else R.note(_t('Janela de reconexão (180s) ativada.'), 'info');
		});
	},

	applyRrmPlan: function(mode, btn) {
		const act = mode === 'schedule' ? 'schedule' : 'now';
		return this._rrmRpc(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-apply', act]), _t('Falha ao aplicar plano RRM'), btn, act === 'schedule' ? _t('Otimização agendada.') : _t('Otimização aplicada na frota.'), () => _rrm.close(), act === 'now');
	},

	_rrmSim: function(box, sim) {
		box.textContent = '';
		const R = _rrm, c = R.css, nm = x => String(x.hostname || x.node_id || 'AP'), h4 = t => E('h4', { style: 'margin:6px 0' }, [t]), ps = (t, tip) => R.pill('standby', t, tip);
		const nodes = R.arr(sim && sim.nodes), links = R.arr(sim && sim.links), chs = R.arr(sim && sim.changes);
		if (!sim || (!sim.ok && !nodes.length && !chs.length)) return box.appendChild(R.div(c.x + 'padding:14px', [_t('Simulação indisponível no modo offline ou sem telemetria ativa.')]));
		const topo = E('div', { id: 'ex-rrm-sim-topology', style: c.g + 'margin:8px 0 16px' });
		if (!nodes.length) topo.appendChild(R.div(c.sm, [_t('Apenas o roteador local detectado.')]));
		else nodes.forEach(n => {
			if (!n) return;
			const on = n.online !== false && n.status !== 'offline', mst = /^master$/i.test(n.role || '');
			const lk = mst ? {} : (links.find(l => l && [l.to, l.from].some(x => x === n.node_id || x === n.hostname)) || {});
			const mesh = /mesh|80211|wireless/i.test(n.backhaul_type || lk.backhaul_type || ''), rssi = n.rssi_dbm != null ? n.rssi_dbm : lk.rssi_dbm, pl = n.pathloss_db != null ? n.pathloss_db : lk.pathloss_db;
			const met = rssi != null || pl != null ? 'RSSI ' + (rssi != null ? rssi + ' dBm' : '—') + ' • Pathloss ' + (pl != null ? pl + ' dB' : '—') : _t('Enlace local de referência');
			topo.appendChild(R.div(c.x + 'padding:10px 12px;' + c.c, [R.div(c.sp, [E('strong', { style: c.el }, [nm(n)]), R.pill(on ? 'online' : 'offline', on ? _t('Online') : _t('Offline'))]), R.div(c.r, [ps(mst ? _t('Mestre') : _t('Sub-roteador')), R.pill(mesh ? 'standby' : 'online', mesh ? _t('Mesh 802.11s') : _t('Cabeado'))]), E('small', { style: c.sm + c.n }, [met])]));
		});
		const tb = E('tbody', {});
		if (!chs.length) tb.appendChild(E('tr', {}, [E('td', { colspan: '5', style: 'padding:12px 10px' }, [_t('Nenhuma alteração necessária; frota já otimizada.')])]));
		else chs.forEach(ch => {
			if (!ch) return;
			const fC = (v, w) => (v != null ? v : '—') + (w ? ' (' + w + ' MHz)' : ''), fT = v => v != null ? v + ' dBm' : '—', gDb = +ch.gain_db, gPct = +ch.gain_pct, gp = [], bdg = [], m = String(ch.method || 'none').toLowerCase();
			if (isFinite(gDb) && gDb) gp.push('-' + Math.abs(gDb).toFixed(1).replace(/\.0$/, '') + ' dB');
			if (isFinite(gPct) && gPct > 0) gp.push('+' + Math.round(gPct) + '%');
			if (R.bool(ch.chd_veto)) bdg.push(ps(_t('Proteção CHD'), ch.chd_reason ? _t(String(ch.chd_reason)) : _t('Cliente isolado protegido')));
			if (m === 'csa' || m === 'live_tx') bdg.push(R.pill('online', _t('Sem queda (CSA)')));
			else if (m === 'reload' || m === 'reconf') bdg.push(ps(_t('Reinício breve (~15s)')));
			else if (!bdg.length) bdg.push(ps(_t('Sem alteração')));
			const cells = [['', [E('strong', {}, [nm(ch)]), ' • ', R.band(ch.band)]], [c.n, [fC(ch.cur_channel, ch.cur_width) + ' → ' + fC(ch.new_channel, ch.new_width)]], [c.n, [fT(ch.cur_txpower) + ' → ' + fT(ch.new_txpower)]], [c.n + 'font-weight:700', [gp.length ? gp.join(' / ') : _t('Estável')]], ['', [R.div(c.r, bdg)]]];
			tb.appendChild(E('tr', {}, cells.map(x => E('td', { style: c.td + x[0] }, x[1]))));
		});
		const wrap = E('div', { class: 'ex-table-wrap ark-table-responsive', style: 'overflow-x:auto;max-width:100%;' + c.x }, [E('table', { id: 'ex-rrm-sim-table', style: 'width:100%;min-width:540px;border-collapse:collapse' }, [E('thead', {}, [E('tr', {}, [_t('Nó / Banda'), _t('Canal / Largura'), _t('Potência TX'), _t('Ganho estimado'), _t('Impacto / Proteção')].map(h => E('th', { style: c.th }, [h])))]), tb])]);
		[h4(_t('Topologia da Frota')), topo, h4(_t('Plano Antes → Depois por Nó e Banda')), wrap].forEach(n => box.appendChild(n));
	},

	openRrmSimulateModal: function() {
		const R = _rrm, qh = (R.el(3) || {}).value || (this._rrmState && this._rrmState.quiet_hour) || '03:00';
		const box = E('div', { id: 'ex-rrm-sim-content', style: 'min-width:0;max-width:100%' }, [E('p', { style: R.css.sm }, [_t('Analisando espectro, vizinhos e proteção CHD…')])]);
		const btn = (id, k, l, f) => R.btn(id, k, l, null, f, k !== 'neutral');
		const app = btn('ex-rrm-apply-now-btn', 'positive', _t('Aplicar Agora'), ev => this.applyRrmPlan('now', ev && ev.currentTarget));
		const sch = btn('ex-rrm-apply-schedule-btn', 'action', _t('Agendar para %s').replace('%s', qh), ev => this.applyRrmPlan('schedule', ev && ev.currentTarget));
		const cls = btn('ex-rrm-modal-close-btn', 'neutral', _t('Fechar'), ev => R.close(ev));
		R.ui('showModal', _t('Simular Otimização / Mapa de RF'), [box, E('div', { class: 'ex-rrm-modal-actions', style: R.css.r + 'justify-content:flex-end;margin-top:16px' }, [app, sch, cls])]);
		if (typeof fs === 'undefined' || !fs.exec) { this._rrmSim(box, null); return Promise.resolve(null); }
		return Promise.resolve(fs.exec('/usr/sbin/equipe-dashboard-control', ['rrm-simulate'])).then(res => {
			const sim = res && res.code === 0 ? R.json(res.stdout) : null;
			this._rrmSim(box, sim); app.disabled = !(sim && sim.ok); sch.disabled = !(sim && sim.ok); return sim;
		}).catch(() => { this._rrmSim(box, null); return null; });
	}
};
