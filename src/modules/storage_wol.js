// /src/modules/storage_wol.js - ARK Router KSMBD (SMB 3.1.1 USB File Server) & Wake-on-LAN Module
// Ported from Acer Predator Connect T7 & enhanced for ARK Router with optional install + ready-to-use UI pages.

const storageWolMethods = {
	// =========================================================================
	// 1. KSMBD (SERVIDOR DE ARQUIVOS USB / KERNEL SMB 3.1.1)
	// =========================================================================
	ksmbdCard: function() {
		const self = this;
		const f = this.feature('ksmbd') || {};
		const installed = !!f.installed;
		const active = !!f.active;
		const canInstall = (f.installable !== false);
		self._ksmbdRunning = active;

		let statusText = _t('OPCIONAL');
		let pillClass = 'standby';
		if (active) {
			statusText = _t('ATIVO (SMB 3.1.1)');
			pillClass = 'online';
		} else if (installed) {
			statusText = _t('PAUSADO');
			pillClass = 'standby';
		}

		const pillEl = E('span', { id: 'ex-ksmbd-pill', class: 'ex-pill ' + pillClass }, [statusText]);
		const titleActions = E('div', { class: 'ex-card-title-actions' }, [pillEl]);
		const cardTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('SERVIDOR DE ARQUIVOS USB (KERNEL SMB 3.1.1)')]),
				E('h3', {}, [_t('Central de Armazenamento & KSMBD')])
			]),
			titleActions
		]);

		const lanIp = (this.currentData && this.currentData.lan && this.currentData.lan.ipaddr) || '192.168.1.1';
		const summaryGrid = E('div', { id: 'ex-ksmbd-summary-grid', class: 'ex-grid ex-grid-2 ex-qos-grid', style: 'margin-bottom: 12px;' }, [
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Motor SMB')]),
				E('strong', { id: 'ex-ksmbd-engine-state' }, [active ? _t('🟢 Em Execução (Kernel)') : (installed ? _t('⏸️ Em Espera') : _t('📦 Opcional (Pronto p/ Instalar)'))])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Unidades USB')]),
				E('strong', { id: 'ex-ksmbd-disks-count' }, [_t('Consultando…')])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Caminho Windows / Mac')]),
				E('strong', { id: 'ex-ksmbd-share-path', style: 'font-family:monospace; color:#38bdf8;' }, ['\\\\' + lanIp])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Redes Autorizadas')]),
				E('strong', { id: 'ex-ksmbd-net-zones' }, [_t('🏠 LAN Principal')])
			])
		]);

		const actionsRow = E('div', { class: 'ex-speedify-actions', style: 'display:flex; flex-wrap:wrap; gap:8px; align-items:center;' }, [
			(!installed) ? E('button', {
				id: 'ex-ksmbd-install-btn',
				class: 'ex-mini-button',
				disabled: !canInstall ? true : null,
				title: (!canInstall && f.reason) ? _t(f.reason) : null,
				style: 'background:rgba(16,185,129,0.18); color:#34d399; border:1px solid rgba(16,185,129,0.4); font-weight:750;',
				click: function() { if (canInstall) self.installFeature('ksmbd'); }
			}, [_t('📦 Instalar KSMBD (Servidor USB)')]) : '',
			E('button', {
				class: 'ex-mini-button',
				style: 'font-weight:700;',
				click: function() { self.openKsmbdModal(); }
			}, [_t('⚙️ Abrir Painel KSMBD & Discos USB')]),
			installed ? E('button', {
				id: 'ex-ksmbd-quick-toggle-btn',
				class: 'ex-mini-button',
				style: 'background:rgba(255,255,255,0.06);',
				click: function(ev) {
					const btn = ev && ev.currentTarget;
					const cmd = self._ksmbdRunning ? 'pause' : 'start';
					if (btn) btn.disabled = true;
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', cmd]).then(function(r) {
						if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao controlar servidor KSMBD'));
						ui.addNotification(null, E('p', {}, [cmd === 'start' ? _t('Servidor KSMBD iniciado.') : _t('Servidor KSMBD pausado.')]));
						self.refreshKsmbdCardSummary();
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
					}).finally(function() {
						if (btn) btn.disabled = false;
					});
				}
			}, [active ? _t('⏸️ Pausar Servidor') : _t('▶️ Iniciar Servidor')]) : '',
			(!installed) ? E('button', {
				class: 'ex-feature-link',
				click: function() { self.setFeatureHidden('ksmbd', true); }
			}, [_t('Ocultar sugestão')]) : ''
		]);

		const cardBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				E('p', { class: 'ex-muted', style: 'margin-bottom: 12px;' }, [
					_t('Transforma qualquer pendrive ou HD externo conectado na porta USB em um servidor NAS de altíssima velocidade no kernel Linux (SMB 3.1.1). Inclui montagem automática, benchmark de leitura/gravação, reparo FSCK, formatação segura, controle de contas e isolamento de firewall por rede.')
				]),
				summaryGrid,
				actionsRow
			])
		]);

		const cardEl = E('section', { class: 'ex-card ex-ksmbd-card' }, [
			cardTitle,
			cardBody
		]);

		const acc = setupCardAccordion({
			id: 'ksmbd',
			cardEl: cardEl,
			titleEl: cardTitle,
			bodyEl: cardBody,
			isActive: active
		});
		titleActions.appendChild(acc.expandBtn);
		self._ksmbdAccordion = acc;

		window.setTimeout(function() { self.refreshKsmbdCardSummary(); }, 250);
		return cardEl;
	},

	_applyKsmbdCardSummary: function(st) {
		const self = this;
		st = st || {};
		self._ksmbdLastStatus = st;
		self._ksmbdRunning = !!st.running;

		const pill = document.getElementById('ex-ksmbd-pill');
		if (pill) {
			if (st.running) {
				pill.className = 'ex-pill online';
				pill.textContent = _t('ATIVO (SMB 3.1.1)');
			} else if (st.installed) {
				pill.className = 'ex-pill standby';
				pill.textContent = _t('PAUSADO');
			} else {
				pill.className = 'ex-pill standby';
				pill.textContent = _t('OPCIONAL');
			}
		}

		const engEl = document.getElementById('ex-ksmbd-engine-state');
		if (engEl) {
			engEl.textContent = st.running ? _t('🟢 Em Execução (Kernel)') : (st.installed ? _t('⏸️ Em Espera') : _t('📦 Opcional (Pronto p/ Instalar)'));
		}

		const instBtn = document.getElementById('ex-ksmbd-install-btn');
		if (instBtn) {
			instBtn.style.display = st.installed ? 'none' : '';
		}

		const disks = Array.isArray(st.disks) ? st.disks : [];
		const mountedCount = disks.filter(function(d) { return !!d.mounted; }).length;
		const dEl = document.getElementById('ex-ksmbd-disks-count');
		if (dEl) {
			dEl.textContent = disks.length > 0
				? _t('%s de %s unidade(s) montada(s)').replace('%s', mountedCount).replace('%s', disks.length)
				: _t('Nenhum disco USB conectado');
		}

		const pathEl = document.getElementById('ex-ksmbd-share-path');
		if (pathEl && st.lan_ip) {
			pathEl.textContent = '\\\\' + st.lan_ip;
		}

		const zEl = document.getElementById('ex-ksmbd-net-zones');
		if (zEl && st.interfaces) {
			const zones = [];
			if (st.interfaces.lan !== false) zones.push('🏠 LAN');
			if (st.interfaces.guest) zones.push(_t('👥 Guest'));
			if (st.interfaces.iot) zones.push('💡 IoT');
			if (st.interfaces.wan) zones.push('🌐 WAN (445)');
			zEl.textContent = zones.length ? zones.join(' • ') : _t('🏠 LAN Principal');
		}

		const qBtn = document.getElementById('ex-ksmbd-quick-toggle-btn');
		if (qBtn) {
			qBtn.textContent = st.running ? _t('⏸️ Pausar Servidor') : _t('▶️ Iniciar Servidor');
		}
	},

	refreshKsmbdCardSummary: function(preloadedStatus) {
		const self = this;
		if (preloadedStatus && typeof preloadedStatus === 'object') {
			self._applyKsmbdCardSummary(preloadedStatus);
			return Promise.resolve(preloadedStatus);
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			self._applyKsmbdCardSummary(st);
		}).catch(function() {});
	},

	openKsmbdFormatConfirmModal: function(disk) {
		const self = this;
		const rawCaps = (self._ksmbdLastStatus && self._ksmbdLastStatus.mkfs_caps) || {};
		const caps = {
			exfat: rawCaps.exfat !== false,
			ext4: rawCaps.ext4 !== false,
			vfat: rawCaps.vfat !== false
		};
		const defaultFs = caps.exfat ? 'exfat' : (caps.ext4 ? 'ext4' : (caps.vfat ? 'vfat' : 'ext4'));
		const fsSelect = E('select', { class: 'cbi-input-select', style: 'width:100%;' }, [
			E('option', { value: 'exfat', disabled: !caps.exfat ? true : null }, [_t('exFAT (Recomendado — Windows, macOS, Linux, arquivos > 4 GB)')]),
			E('option', { value: 'ext4', disabled: !caps.ext4 ? true : null }, [_t('EXT4 (Máxima Performance Nativa Linux / OpenWrt)')]),
			E('option', { value: 'vfat', disabled: !caps.vfat ? true : null }, [_t('FAT32 (Compatibilidade Universal / Smart TVs Antigas — limite 4 GB/arq)')])
		]);
		fsSelect.value = defaultFs;
		const initLabel = (disk.label && disk.label !== disk.name) ? disk.label : 'ARK_USB';
		const labelInput = E('input', {
			type: 'text',
			class: 'cbi-input-text',
			value: defaultFs === 'vfat' ? String(initLabel).toUpperCase().slice(0, 11) : initLabel,
			maxlength: defaultFs === 'vfat' ? 11 : 16,
			placeholder: _t('ex: ARK_USB')
		});
		const syncLabelLimit = function() {
			const isVfat = (fsSelect.value === 'vfat');
			labelInput.maxLength = isVfat ? 11 : 16;
			if (isVfat && labelInput.value) {
				labelInput.value = String(labelInput.value).toUpperCase().slice(0, 11);
			}
		};
		const confirmInput = E('input', {
			type: 'text',
			class: 'cbi-input-text',
			placeholder: _t('Digite SIM em maiúsculas para confirmar'),
			style: 'border-color: rgba(239,68,68,0.5); font-weight:700;'
		});

		let formatToken = '';
		let tokenLoading = true;
		let tokenError = false;
		let formatting = false;
		let tokenReqSeq = 0;

		const tokenStatusEl = E('div', {
			class: 'ex-muted',
			style: 'font-size:0.82rem; margin-top:4px; min-height:1.1em;'
		}, []);

		const isConfirmTyped = function() {
			const v = confirmInput.value.trim();
			return v === 'SIM' || v === 'YES' || v === 'SI' || v === 'SÍ';
		};

		const isFsSupported = function() {
			const v = fsSelect.value || defaultFs;
			return caps[v] !== false;
		};

		const formatBtn = E('button', {
			class: 'btn cbi-button cbi-button-negative',
			disabled: true,
			click: function() {
				if (!isConfirmTyped() || !formatToken || formatting || !isFsSupported()) return;
				const usedToken = formatToken;
				formatToken = '';
				formatting = true;
				formatBtn.disabled = true;
				formatBtn.textContent = _t('Formatando unidade…');
				const chosenFs = fsSelect.value || defaultFs;
				let chosenLabel = labelInput.value.trim() || 'ARK_USB';
				if (chosenFs === 'vfat') chosenLabel = chosenLabel.toUpperCase().slice(0, 11) || 'ARK_USB';
				const args = ['ksmbd-disk-action', 'format', disk.device, chosenFs, chosenLabel, usedToken];
				fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
					if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao formatar unidade'));
					ui.addNotification(null, E('p', {}, [_t('Unidade %s formatada com sucesso em %s!').replace('%s', disk.device).replace('%s', chosenFs.toUpperCase())]));
					self.openKsmbdModal();
				}).catch(function(e) {
					formatting = false;
					ui.addNotification(null, E('p', {}, [e && e.message ? e.message : String(e)]), 'danger');
					requestFormatToken();
				});
			}
		}, [_t('⚠️ Apagar Tudo e Formatar')]);

		const syncFormatBtn = function() {
			if (formatting) {
				formatBtn.disabled = true;
				return;
			}
			const ready = (isConfirmTyped() && !!formatToken && isFsSupported());
			formatBtn.disabled = !ready;
			if (tokenLoading) {
				formatBtn.textContent = _t('Preparando token…');
				tokenStatusEl.style.color = '#94a3b8';
				tokenStatusEl.textContent = _t('Preparando token de segurança…');
			} else if (tokenError || !formatToken) {
				formatBtn.textContent = _t('⚠️ Apagar Tudo e Formatar');
				tokenStatusEl.style.color = '#f87171';
				tokenStatusEl.textContent = _t('Falha ao preparar token de formatação. Reabra o assistente para tentar novamente.');
			} else {
				formatBtn.textContent = _t('⚠️ Apagar Tudo e Formatar');
				tokenStatusEl.style.color = '#10b981';
				tokenStatusEl.textContent = '';
			}
		};

		const requestFormatToken = function() {
			const seq = ++tokenReqSeq;
			formatToken = '';
			tokenLoading = true;
			tokenError = false;
			syncFormatBtn();
			return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'format-prepare', disk.device]).then(function(r) {
				if (seq !== tokenReqSeq) return;
				if (r && r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao preparar token de formatação'));
				let parsed = {};
				try {
					parsed = JSON.parse((r && r.stdout) || '{}');
				} catch (parseErr) {
					parsed = {};
				}
				if (!parsed || !parsed.token) {
					throw new Error(_t('Token de formatação indisponível'));
				}
				formatToken = parsed.token;
				tokenLoading = false;
				tokenError = false;
				syncFormatBtn();
			}).catch(function(e) {
				if (seq !== tokenReqSeq) return;
				formatToken = '';
				tokenLoading = false;
				tokenError = true;
				syncFormatBtn();
				ui.addNotification(null, E('p', {}, [e && e.message ? e.message : String(e)]), 'danger');
			});
		};

		fsSelect.addEventListener('change', function() {
			syncLabelLimit();
			syncFormatBtn();
		});
		confirmInput.addEventListener('input', syncFormatBtn);
		requestFormatToken();

		ui.showModal(_t('⚠️ Formatar Unidade USB (%s)').replace('%s', arkEscapeHtml(disk.device)), [
			E('div', { class: 'alert-message danger', style: 'margin-bottom:14px;' }, [
				E('strong', { style: 'display:block; margin-bottom:4px;' }, [_t('ATENÇÃO: PERDA TOTAL DE DADOS NA UNIDADE USB')]),
				E('span', {}, [_t('Todos os arquivos existentes em'), ' ', E('code', {}, [disk.device + ' (' + (disk.size || 'USB') + ')']), ' ', _t('serão permanentemente apagados. A flash interna do roteador (MTD/UBI/Rootfs) é blindada por hardware/software e nunca pode ser selecionada.')])
			]),
			E('div', { class: 'ex-ez-grid', style: 'gap:12px; margin-bottom:14px;' }, [
				E('label', { class: 'ex-ez-field' }, [
					E('span', {}, [_t('Sistema de Arquivos')]),
					fsSelect
				]),
				E('label', { class: 'ex-ez-field' }, [
					E('span', {}, [_t('Rótulo do Volume (Nome da Pasta na Rede)')]),
					labelInput
				]),
				E('label', { class: 'ex-ez-field' }, [
					E('span', { style: 'color:#f87171; font-weight:700;' }, [_t('Confirmação de Segurança Obrigatória (digite SIM):')]),
					confirmInput,
					tokenStatusEl
				])
			]),
			E('div', { class: 'right', style: 'display:flex; justify-content:flex-end; gap:8px;' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', click: function() { self.openKsmbdModal(); } }, [_t('Cancelar')]),
				formatBtn
			])
		]);
	},

	openKsmbdWanWarningModal: function(onConfirm, onCancel) {
		ui.showModal(_t('🚨 Alerta Crítico de Segurança: Exposição SMB na WAN (Porta 445)'), [
			E('div', { class: 'alert-message danger', style: 'margin-bottom:12px;' }, [
				E('strong', { style: 'display:block; font-size:0.95rem; margin-bottom:6px;' }, [_t('⚠️ RISCO EXTREMO: Protocolo SMB Exposto Diretamente para a Internet')]),
				E('p', { style: 'margin:0; font-size:0.84rem; line-height:1.45;' }, [
					_t('Abrir a porta TCP 445 na interface WAN permite que bots e scanners na internet pública tentem ataques de força bruta diretamente contra os seus arquivos USB.')
				])
			]),
			E('div', { class: 'ex-device-config-block', style: 'margin-bottom:14px; background:rgba(16,185,129,0.08); border:1px solid rgba(16,185,129,0.3); padding:12px; border-radius:10px;' }, [
				E('strong', { style: 'color:#10b981; display:block; margin-bottom:4px;' }, [_t('💡 Recomendação Arquitetural ARK Router:')]),
				E('span', { style: 'font-size:0.83rem; color:#cbd5e1;' }, [
					_t('Para acessar seus arquivos fora de casa com 100% de segurança e criptografia moderna, mantenha a WAN desativada aqui e utilize o'),
					' ',
					E('strong', {}, ['WireGuard VPN']),
					' ',
					_t('ou'),
					' ',
					E('strong', {}, ['ZeroTier']),
					' ',
					_t('integrados no painel.')
				])
			]),
			E('div', { class: 'right', style: 'display:flex; justify-content:flex-end; gap:8px;' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-positive',
					click: function() { if (onCancel) onCancel(); }
				}, [_t('🛡️ Manter Bloqueado na WAN (Recomendado)')]),
				E('button', {
					class: 'btn cbi-button cbi-button-negative',
					click: function() { if (onConfirm) onConfirm(); }
				}, [_t('Assumir Risco e Liberar Porta 445')])
			])
		]);
	},

	openKsmbdModal: function() {
		const self = this;
		ui.showModal(_t('🗄️ Servidor de Arquivos USB (Kernel SMB 3.1.1 — KSMBD)'), [
			E('p', { class: 'ex-muted' }, [_t('Carregando unidades USB, compartilhamentos e contas de acesso…')])
		]);

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			self._applyKsmbdCardSummary(st);

			const isInst = !!st.installed;
			const isRun = !!st.running;
			const featKsmbd = (typeof self.feature === 'function' ? self.feature('ksmbd') : null) || {};
			const canInstall = (featKsmbd.installable !== false);
			const lanIp = st.lan_ip || '192.168.1.1';
			const disks = Array.isArray(st.disks) ? st.disks : [];
			const users = Array.isArray(st.users) ? st.users : [];
			const ifaces = st.interfaces || { lan: true, guest: false, iot: false, wan: false };

			// 1. Optional Install Banner (if ksmbd-server not yet installed)
			const installBanner = !isInst ? E('div', {
				style: 'margin-bottom:14px; padding:14px 16px; border-radius:12px; background:linear-gradient(90deg, rgba(59,130,246,0.14) 0%, rgba(16,185,129,0.14) 100%); border:1px solid rgba(59,130,246,0.4); display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:12px;'
			}, [
				E('div', { style: 'flex:1; min-width:240px;' }, [
					E('div', { style: 'display:flex; align-items:center; gap:8px; margin-bottom:4px;' }, [
						E('span', { class: 'ex-pill standby' }, [_t('MÓDULO OPCIONAL')]),
						E('strong', { style: 'font-size:0.95rem; color:#f8fafc;' }, [_t('Pacote ksmbd-server ainda não instalado na Flash')])
					]),
					E('small', { class: 'ex-muted', style: 'display:block; line-height:1.4;' }, [
						(!canInstall && featKsmbd.reason) ? _t(featKsmbd.reason) : _t('Toda a interface web, usuários SMB, permissões e regras de rede já estão prontos abaixo! Você pode pré-configurar tudo agora e instalar o motor KSMBD com 1 clique quando desejar.')
					])
				]),
				E('button', {
					class: 'btn cbi-button cbi-button-positive',
					disabled: !canInstall ? true : null,
					title: (!canInstall && featKsmbd.reason) ? _t(featKsmbd.reason) : null,
					style: 'font-weight:750;',
					click: function() {
						if (!canInstall) return;
						closeModal();
						self.installFeature('ksmbd');
					}
				}, [_t('📦 Instalar KSMBD Agora')])
			]) : '';

			// 2. Server Control & Keepalive Header
			const serverCtrlBox = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09); background:rgba(15,23,42,0.55);'
			}, [
				E('div', { style: 'display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:10px; margin-bottom:12px;' }, [
					E('div', {}, [
						E('strong', { style: 'font-size:0.95rem; display:flex; align-items:center; gap:8px;' }, [
							_t('⚡ Controle do Motor KSMBD (In-Kernel SMB3)'),
							E('span', { class: 'ex-pill ' + (isRun ? 'online' : 'standby') }, [isRun ? _t('EM EXECUÇÃO') : (isInst ? _t('PAUSADO') : _t('AGUARDANDO INSTALAÇÃO'))])
						]),
						E('small', { class: 'ex-muted', style: 'display:block; margin-top:2px;' }, [
							_t('Diferente do Samba tradicional em espaço de usuário, o KSMBD processa arquivos direto no kernel Linux com mínimo uso de RAM e máxima taxa de transferência.')
						])
					]),
					E('div', { style: 'display:flex; flex-wrap:wrap; gap:6px;' }, [
						E('button', {
							class: 'ex-mini-button',
							disabled: !isInst ? true : null,
							style: 'background:rgba(16,185,129,0.18); color:#34d399; border:1px solid rgba(16,185,129,0.35); font-weight:700;',
							click: function() {
								if (!isInst) return;
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', 'start'])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Servidor KSMBD iniciado e compartilhamentos sincronizados.')]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [_t('▶️ Iniciar / Ativar')]),
						E('button', {
							class: 'ex-mini-button',
							disabled: !isInst ? true : null,
							click: function() {
								if (!isInst) return;
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', 'restart'])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Servidor KSMBD reiniciado.')]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [_t('🔄 Reiniciar')]),
						E('button', {
							class: 'ex-mini-button',
							disabled: !isInst ? true : null,
							click: function() {
								if (!isInst) return;
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', 'pause'])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Servidor KSMBD pausado temporariamente.')]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [_t('⏸️ Pausar')]),
						E('button', {
							class: 'ex-mini-button',
							disabled: !isInst ? true : null,
							style: 'background:rgba(239,68,68,0.15); color:#f87171; border:1px solid rgba(239,68,68,0.3);',
							click: function() {
								if (!isInst) return;
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', 'disable'])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Servidor KSMBD parado e desativado no boot.')]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [_t('🛑 Desativar')])
					])
				]),
				E('div', {
					style: 'display:flex; justify-content:space-between; align-items:center; gap:12px; padding-top:10px; border-top:1px solid rgba(255,255,255,0.07);'
				}, [
					E('div', {}, [
						E('strong', { style: 'font-size:0.86rem; color:#38bdf8;' }, [_t('🔄 Modo HD Sempre Ligado (Anti-Hibernação / Keepalive)')]),
						E('small', { class: 'ex-muted', style: 'display:block;' }, [
							_t('Atualiza um marcador invisível a cada 60s para impedir que HDs mecânicos externos entrem em suspensão profunda e travem ao abrir pastas.')
						])
					]),
					(function() {
						const kaInput = E('input', {
							type: 'checkbox',
							checked: st.keepalive ? '' : null,
							change: function(ev) {
								const el = ev.currentTarget;
								const desiredBool = !!el.checked;
								const desired = desiredBool ? 'keepalive_on' : 'keepalive_off';
								el.disabled = true;
								return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-control', desired]).then(function(r) {
									if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao alterar keepalive do disco'));
									ui.addNotification(null, E('p', {}, [desired === 'keepalive_on' ? _t('Keepalive de HD externo ativado.') : _t('Keepalive de HD externo desativado.')]));
								}).catch(function(err) {
									el.checked = !desiredBool;
									ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
								}).finally(function() {
									el.disabled = false;
								});
							}
						});
						kaInput.checked = !!st.keepalive;
						return E('label', { class: 'ex-switch' }, [kaInput, E('span', { class: 'ex-switch-slider' })]);
					})()
				])
			]);

			// 3. Connected USB Drives Section
			const diskCards = disks.length ? disks.map(function(d) {
				const benchResultEl = E('div', { style: 'margin-top:8px; font-size:0.8rem; color:#34d399; display:none;' });
				return E('div', {
					style: 'padding:12px 14px; border-radius:10px; border:1px solid rgba(255,255,255,0.1); background:rgba(255,255,255,0.03); margin-bottom:10px;'
				}, [
					E('div', { style: 'display:flex; justify-content:space-between; align-items:center; flex-wrap:wrap; gap:8px; margin-bottom:8px;' }, [
						E('div', { style: 'display:flex; align-items:center; gap:8px; flex-wrap:wrap;' }, [
							E('span', { style: 'font-size:1.25rem;' }, ['💽']),
							E('strong', { style: 'font-size:0.95rem;' }, [d.label || d.name]),
							E('code', { style: 'font-size:0.78rem;' }, [d.device]),
							E('span', { class: 'ex-pill ' + (d.mounted ? 'online' : 'standby'), style: 'font-size:0.72rem;' }, [
								d.mounted ? _t('MONTADO • %s').replace('%s', d.mount_point) : _t('DESMONTADO (EJETADO)')
							])
						]),
						E('div', { style: 'font-size:0.82rem; color:#cbd5e1;' }, [
							E('strong', {}, [d.size || '—']),
							' ', _t('total'), ' • ',
							E('span', { style: 'color:#10b981;' }, [_t('%s livres').replace('%s', d.avail || '—')]),
							' (' + (d.fstype || 'usb') + ')'
						])
					]),
					E('div', { style: 'display:flex; flex-wrap:wrap; gap:6px; margin-top:8px;' }, [
						d.mounted ? E('button', {
							class: 'ex-mini-button',
							click: function(ev) {
								ev.currentTarget.disabled = true;
								ev.currentTarget.textContent = _t('Ejetando…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'umount', d.device]).then(function(res) {
									if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao ejetar'));
									ui.addNotification(null, E('p', {}, [_t('Unidade %s ejetada com segurança.').replace('%s', d.device)]));
									self.openKsmbdModal();
								}).catch(function(err) {
									ui.addNotification(null, E('p', {}, [err.message]), 'danger');
									self.openKsmbdModal();
								});
							}
						}, [_t('⏏️ Ejetar com Segurança')]) : E('button', {
							class: 'ex-mini-button',
							style: 'background:rgba(16,185,129,0.18); color:#34d399;',
							click: function(ev) {
								ev.currentTarget.disabled = true;
								ev.currentTarget.textContent = _t('Montando…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'mount', d.device]).then(function(res) {
									if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao montar'));
									ui.addNotification(null, E('p', {}, [_t('Unidade %s montada e compartilhada!').replace('%s', d.device)]));
									self.openKsmbdModal();
								}).catch(function(err) {
									ui.addNotification(null, E('p', {}, [err.message]), 'danger');
									self.openKsmbdModal();
								});
							}
						}, [_t('🔌 Montar Unidade')]),
						E('button', {
							class: 'ex-mini-button',
							click: function(ev) {
								const btn = ev.currentTarget;
								btn.disabled = true;
								btn.textContent = _t('⏳ Medindo Velocidade…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'benchmark', d.device]).then(function(res) {
									btn.disabled = false;
									btn.textContent = _t('🚀 Benchmark de Velocidade');
									if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha no benchmark'));
									let bm = {};
									try { bm = JSON.parse(res.stdout || '{}'); } catch(e) {}
									benchResultEl.style.display = 'block';
									benchResultEl.textContent = _t('⚡ Resultado do Benchmark USB: Leitura Sequencial: %s | Gravação Sequencial: %s').replace('%s', bm.read_mbps || '—').replace('%s', bm.write_mbps || '—');
								}).catch(function(err) {
									btn.disabled = false;
									btn.textContent = _t('🚀 Benchmark de Velocidade');
									ui.addNotification(null, E('p', {}, [err.message]), 'danger');
								});
							}
						}, [_t('🚀 Benchmark de Velocidade')]),
						E('button', {
							class: 'ex-mini-button',
							click: function(ev) {
								const btn = ev.currentTarget;
								btn.disabled = true;
								btn.textContent = _t('🩺 Verificando…');
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'checkfs', d.device]).then(function(res) {
									btn.disabled = false;
									btn.textContent = _t('🩺 Verificar / Reparar (FSCK)');
									if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha no FSCK'));
									let ck = {};
									try { ck = JSON.parse(res.stdout || '{}'); } catch(e) {}
									benchResultEl.style.display = 'block';
									benchResultEl.textContent = _t('🩺 Diagnóstico FSCK: %s').replace('%s', ck.output ? _t(ck.output) : _t('Verificação concluída sem erros.'));
								}).catch(function(err) {
									btn.disabled = false;
									btn.textContent = _t('🩺 Verificar / Reparar (FSCK)');
									ui.addNotification(null, E('p', {}, [err.message]), 'danger');
								});
							}
						}, [_t('🩺 Verificar / Reparar (FSCK)')]),
						E('button', {
							class: 'ex-mini-button',
							style: 'background:rgba(239,68,68,0.14); color:#f87171; border:1px solid rgba(239,68,68,0.3);',
							click: function() {
								self.openKsmbdFormatConfirmModal(d);
							}
						}, [_t('⚠️ Formatar…')])
					]),
					benchResultEl
				]);
			}) : [
				E('div', {
					style: 'padding:14px; border-radius:10px; border:1px dashed rgba(148,163,184,0.3); background:rgba(15,23,42,0.35); color:#94a3b8; font-size:0.84rem; display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:10px;'
				}, [
					E('span', {}, [_t('🔌 Nenhuma partição USB externa detectada em /dev/sd* ou /mnt/*. Conecte um Pendrive ou HD Externo na porta USB do roteador.')]),
					E('button', {
						class: 'ex-mini-button',
						click: function(ev) {
							const btn = ev && ev.currentTarget;
							if (btn) btn.disabled = true;
							return fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-disk-action', 'sync_shares']).then(function(r) {
								if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao sincronizar compartilhamentos /mnt'));
								self.openKsmbdModal();
							}).catch(function(err) {
								ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
							}).finally(function() {
								if (btn) btn.disabled = false;
							});
						}
					}, [_t('🔄 Atualizar / Sincronizar /mnt')])
				])
			];

			const disksSection = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09);'
			}, [
				E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-bottom:10px;' }, [
					E('strong', { style: 'font-size:0.93rem;' }, [_t('💽 Unidades USB Conectadas & Blindagem Anti-MTD/UBI')]),
					E('span', { class: 'ex-pill online', style: 'font-size:0.7rem;' }, [_t('FLASH INTERNA PROTEGIDA')])
				]),
				E('div', {}, diskCards)
			]);

			// 4. Authorized Networks & Firewall Zone Sync
			const zoneDefs = [
				{ key: 'lan', icon: '🏠', title: _t('Rede Principal (LAN)'), desc: _t('Acesso local padrão em alta velocidade para seus computadores, celulares e TVs.') },
				{ key: 'guest', icon: '👥', title: _t('Rede de Visitantes (Guest)'), desc: _t('Permite que convidados acessem os arquivos USB (abre regra TCP 445 na zona Guest).') },
				{ key: 'iot', icon: '💡', title: _t('Rede IoT / Smart TVs Isoladas'), desc: _t('Ideal para TVs ou Media Centers na rede IoT reproduzirem filmes do USB.') },
				{ key: 'wan', icon: '🌐', title: _t('Acesso Direto pela Internet (WAN - Porta 445)'), desc: _t('PERIGOSO: Expõe a porta 445 na WAN pública. Prefira usar WireGuard ou ZeroTier!'), danger: true }
			];

			const zoneRows = zoneDefs.map(function(z) {
				const isAllowed = !!(ifaces[z.key]);
				const zChk = E('input', {
					type: 'checkbox',
					checked: isAllowed ? '' : null,
					change: function(ev) {
						const input = ev.currentTarget;
						const desired = input.checked;
						if (z.key === 'wan' && desired) {
							input.checked = false;
							self.openKsmbdWanWarningModal(function() {
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-interface-access', 'wan', '1'])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Porta 445 liberada na WAN.')]), 'warning');
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}, function() {
								self.openKsmbdModal();
							});
							return;
						}
						input.disabled = true;
						fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-interface-access', z.key, desired ? '1' : '0'])
							.then(checkControlResult)
							.then(function() {
								ui.addNotification(null, E('p', {}, [desired ? _t('Acesso KSMBD na rede %s ativado.').replace('%s', z.title) : _t('Acesso KSMBD na rede %s bloqueado.').replace('%s', z.title)]));
								self.openKsmbdModal();
							}).catch(function(err) {
								input.checked = !desired;
								ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
								self.openKsmbdModal();
							});
					}
				});
				zChk.checked = isAllowed;

				return E('div', {
					style: 'display:flex; justify-content:space-between; align-items:center; gap:10px; padding:8px 10px; border-radius:8px; margin-bottom:6px; background:' + (z.danger && isAllowed ? 'rgba(239,68,68,0.12)' : 'rgba(255,255,255,0.03)') + '; border:1px solid ' + (z.danger && isAllowed ? 'rgba(239,68,68,0.4)' : 'rgba(255,255,255,0.06)') + ';'
				}, [
					E('div', {}, [
						E('strong', { style: 'font-size:0.86rem; color:' + (z.danger ? '#f87171' : '#f8fafc') + ';' }, [z.icon + ' ' + z.title]),
						E('small', { class: 'ex-muted', style: 'display:block; font-size:0.78rem;' }, [z.desc])
					]),
					E('label', { class: 'ex-switch' }, [zChk, E('span', { class: 'ex-switch-slider' })])
				]);
			});

			const netSection = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09);'
			}, [
				E('strong', { style: 'font-size:0.93rem; display:block; margin-bottom:8px;' }, [_t('🛡️ Redes Autorizadas & Sincronização de Firewall (fw4/fw3)')]),
				E('div', {}, zoneRows)
			]);

			// 5. SMB Users, Permissions & Global Settings
			const wgInput = E('input', { type: 'text', class: 'cbi-input-text', value: st.workgroup || 'WORKGROUP', maxlength: 32 });
			const descInput = E('input', { type: 'text', class: 'cbi-input-text', value: st.description || 'ARK Router SMB Server', maxlength: 64 });
			const guestChk = E('input', { type: 'checkbox', checked: st.guest_ok ? '' : null });
			guestChk.checked = !!st.guest_ok;

			const newUserInput = E('input', { type: 'text', class: 'cbi-input-text', placeholder: _t('ex: admin_usb ou familia'), maxlength: 32 });
			const newPassInput = E('input', { type: 'password', class: 'cbi-input-text', placeholder: _t('Senha exclusiva do SMB'), maxlength: 64 });
			const newPermSelect = E('select', { class: 'cbi-input-select' }, [
				E('option', { value: 'rw' }, [_t('🔓 Leitura e Gravação (RW)')]),
				E('option', { value: 'ro' }, [_t('🔒 Somente Leitura (RO)')])
			]);

			const userRows = users.length ? users.map(function(u) {
				const isRo = (u.permission === 'ro');
				return E('tr', {}, [
					E('td', {}, [
						E('strong', {}, ['👤 ' + u.username]),
						u.username === 'root' ? E('span', { class: 'ex-pill standby', style: 'margin-left:6px; font-size:0.68rem;' }, [_t('ISOLADO DO SSH')]) : ''
					]),
					E('td', {}, [
						E('span', { class: 'ex-pill ' + (isRo ? 'standby' : 'online'), style: 'font-size:0.72rem;' }, [
							isRo ? _t('🔒 Somente Leitura') : _t('🔓 Leitura & Gravação')
						])
					]),
					E('td', { style: 'text-align:right;' }, [
						E('button', {
							class: 'ex-mini-button',
							style: 'margin-right:6px;',
							click: function() {
								const nextPerm = isRo ? 'rw' : 'ro';
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-user-action', 'permission', u.username, nextPerm])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Permissão de %s alterada para %s.').replace('%s', u.username).replace('%s', nextPerm.toUpperCase())]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [isRo ? _t('Mudar p/ Leitura+Gravação') : _t('Mudar p/ Só Leitura')]),
						E('button', {
							class: 'ex-mini-button',
							style: 'background:rgba(239,68,68,0.15); color:#f87171;',
							click: function() {
								fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-user-action', 'delete', u.username])
									.then(checkControlResult)
									.then(function() {
										ui.addNotification(null, E('p', {}, [_t('Conta SMB %s removida.').replace('%s', u.username)]));
										self.openKsmbdModal();
									}).catch(function(err) {
										ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
										self.openKsmbdModal();
									});
							}
						}, [_t('🗑️ Remover')])
					])
				]);
			}) : [
				E('tr', {}, [
					E('td', { colspan: 3, class: 'ex-muted', style: 'text-align:center; padding:10px;' }, [
						st.guest_ok
							? _t('Nenhuma conta com senha cadastrada (Acesso Convidado / Guest ativo na LAN).')
							: _t('Nenhuma conta cadastrada e acesso convidado desativado — cadastre um usuário ou habilite Guest.')
					])
				])
			];

			const usersSection = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09);'
			}, [
				E('strong', { style: 'font-size:0.93rem; display:block; margin-bottom:6px;' }, [_t('🔐 Contas de Acesso SMB, Permissões & Workgroup')]),
				E('div', {
					style: 'margin-bottom:10px; padding:8px 12px; border-radius:8px; background:rgba(59,130,246,0.08); border:1px solid rgba(59,130,246,0.25); font-size:0.79rem; color:#cbd5e1;'
				}, [
					'🛡️ ', E('strong', { style: 'color:#60a5fa;' }, [_t('Isolamento de Credenciais:')]),
					' ',
					_t('As senhas cadastradas aqui ficam exclusivamente no banco criptografado do KSMBD (/etc/ksmbd/ksmbdpwd.db). Mesmo que você crie um usuário chamado "root", a senha dele no SMB é 100% independente da senha administrativa SSH/Web do roteador.')
				]),
				E('div', { class: 'ark-table-scroll-wrap', style: 'overflow-x:auto; margin-bottom:10px;' }, [
					E('table', { class: 'table cbi-section-table', style: 'width:100%; font-size:0.84rem;' }, [
						E('thead', {}, [
							E('tr', {}, [
								E('th', {}, [_t('Usuário SMB')]),
								E('th', {}, [_t('Permissão nas Pastas')]),
								E('th', { style: 'text-align:right;' }, [_t('Ações')])
							])
						]),
						E('tbody', {}, userRows)
					])
				]),
				E('div', { class: 'ex-ez-grid ex-ez-grid-3', style: 'gap:8px; align-items:end; margin-bottom:12px;' }, [
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Novo Usuário SMB')]), newUserInput]),
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Senha SMB')]), newPassInput]),
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Nível de Acesso')]), newPermSelect])
				]),
				E('div', { style: 'display:flex; justify-content:flex-end; margin-bottom:12px;' }, [
					E('button', {
						class: 'ex-mini-button',
						style: 'background:rgba(59,130,246,0.2); color:#60a5fa; border:1px solid rgba(59,130,246,0.4); font-weight:700;',
						click: function() {
							const u = newUserInput.value.trim();
							const p = newPassInput.value;
							if (!u || !p) {
								ui.addNotification(null, E('p', {}, [_t('Informe o nome de usuário e a senha SMB.')]), 'warning');
								return;
							}
							fs.exec('/usr/sbin/equipe-dashboard-control', ['ksmbd-user-action', 'add', u, '-', newPermSelect.value], { ARK_KSMBD_PASS: p }).then(function(res) {
								if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao salvar usuário SMB'));
								ui.addNotification(null, E('p', {}, [_t('Usuário SMB %s salvo com sucesso!').replace('%s', u)]));
								self.openKsmbdModal();
							}).catch(function(err) {
								ui.addNotification(null, E('p', {}, [err.message]), 'danger');
							});
						}
					}, [_t('➕ Adicionar / Atualizar Conta SMB')])
				]),
				E('hr', { style: 'border:none; border-top:1px solid rgba(255,255,255,0.08); margin:10px 0;' }),
				E('div', { class: 'ex-ez-grid ex-ez-grid-2', style: 'gap:10px; margin-bottom:10px;' }, [
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Grupo de Trabalho (Workgroup)')]), wgInput]),
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Descrição do Servidor na Rede')]), descInput])
				]),
				E('div', { style: 'display:flex; flex-wrap:wrap; gap:16px; align-items:center; justify-content:space-between;' }, [
					E('label', { style: 'display:flex; align-items:center; gap:8px; font-size:0.84rem; cursor:pointer;' }, [
						guestChk,
						E('span', {}, [_t('Permitir Acesso Convidado (Guest sem senha na LAN)')])
					]),
					E('button', {
						class: 'ex-mini-button',
						style: 'font-weight:700;',
						click: function() {
							fs.exec('/usr/sbin/equipe-dashboard-control', [
								'ksmbd-config-save',
								wgInput.value.trim() || 'WORKGROUP',
								descInput.value.trim() || 'ARK Router SMB Server',
								guestChk.checked ? '1' : '0',
								'0'
							]).then(function(res) {
								if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao salvar configuração KSMBD'));
								ui.addNotification(null, E('p', {}, [_t('Configurações globais do KSMBD salvas com sucesso!')]));
								self.openKsmbdModal();
							}).catch(function(err) {
								ui.addNotification(null, E('p', {}, [err.message]), 'danger');
							});
						}
					}, [_t('💾 Salvar Parâmetros SMB')])
				])
			]);

			// 6. Connection Guide (Windows / macOS / iOS / Android)
			const guideSection = E('div', {
				class: 'ex-device-config-block',
				style: 'padding:12px 14px; border-radius:12px; background:rgba(16,185,129,0.06); border:1px solid rgba(16,185,129,0.22);'
			}, [
				E('strong', { style: 'font-size:0.88rem; color:#34d399; display:block; margin-bottom:6px;' }, [_t('📖 Como Acessar seus Arquivos nos Dispositivos:')]),
				E('div', { class: 'ex-grid ex-grid-2', style: 'gap:8px; font-size:0.81rem;' }, [
					E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('🪟 Windows (Explorador de Arquivos):') + ' ']),
						E('code', { style: 'color:#38bdf8; font-weight:700;' }, ['\\\\' + lanIp])
					]),
					E('div', {}, [
						E('span', { class: 'ex-muted' }, [_t('🍎 macOS Finder / iPhone (App Arquivos):') + ' ']),
						E('code', { style: 'color:#38bdf8; font-weight:700;' }, ['smb://' + lanIp])
					])
				])
			]);

			ui.showModal(_t('🗄️ Servidor de Arquivos USB (Kernel SMB 3.1.1 — KSMBD)'), [
				installBanner,
				serverCtrlBox,
				disksSection,
				netSection,
				usersSection,
				guideSection,
				E('div', { class: 'right', style: 'margin-top:14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])
				])
			]);
		}).catch(function(err) {
			ui.showModal(_t('🗄️ Servidor de Arquivos USB (KSMBD)'), [
				E('p', { class: 'alert-message warning' }, [err.message]),
				E('div', { class: 'right' }, [E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])])
			]);
		});
	},

	// =========================================================================
	// 2. WAKE-ON-LAN (ETHERWAKE / MAGIC PACKET IEEE 802.3)
	// =========================================================================
	wolCard: function() {
		const self = this;
		const f = this.feature('wol') || {};
		const installed = !!f.installed;
		const canInstall = (f.installable !== false);

		const pillEl = E('span', { id: 'ex-wol-pill', class: 'ex-pill ' + (installed && f.active ? 'online' : 'standby') }, [
			installed ? (f.active ? _t('PRONTO (ETHERWAKE)') : _t('PAUSADO')) : _t('OPCIONAL')
		]);
		const titleActions = E('div', { class: 'ex-card-title-actions' }, [pillEl]);
		const cardTitle = E('div', { class: 'ex-card-title' }, [
			E('div', {}, [
				E('span', { class: 'ex-kicker' }, [_t('LIGAR PC & SERVIDORES REMOTAMENTE (MAGIC PACKET)')]),
				E('h3', {}, ['Wake-on-LAN (WoL)'])
			]),
			titleActions
		]);

		const summaryGrid = E('div', { class: 'ex-grid ex-grid-2 ex-qos-grid', style: 'margin-bottom: 12px;' }, [
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Motor de Disparo')]),
				E('strong', { id: 'ex-wol-engine-state' }, [installed ? '⚡ etherwake (L2 0x0842)' : _t('📦 Opcional (~30 KB)')])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Interface Padrão')]),
				E('strong', { id: 'ex-wol-lan-iface' }, ['br-lan'])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Hosts Detectados')]),
				E('strong', { id: 'ex-wol-hosts-count' }, [_t('Consultando…')])
			]),
			E('div', { class: 'ex-row' }, [
				E('span', {}, [_t('Favoritos Salvos')]),
				E('strong', { id: 'ex-wol-favs-count' }, [_t('0 favoritados')])
			])
		]);

		const quickWakeStrip = E('div', { id: 'ex-wol-quick-strip', style: 'margin-bottom: 12px; display:none;' });

		const actionsRow = E('div', { class: 'ex-speedify-actions', style: 'display:flex; flex-wrap:wrap; gap:8px; align-items:center;' }, [
			(!installed) ? E('button', {
				id: 'ex-wol-install-btn',
				class: 'ex-mini-button',
				disabled: !canInstall ? true : null,
				title: (!canInstall && f.reason) ? _t(f.reason) : null,
				style: 'background:rgba(16,185,129,0.18); color:#34d399; border:1px solid rgba(16,185,129,0.4); font-weight:750;',
				click: function() { if (canInstall) self.installFeature('wol'); }
			}, [_t('📦 Instalar Wake-on-LAN (etherwake)')]) : '',
			E('button', {
				class: 'ex-mini-button',
				style: 'font-weight:700;',
				click: function() { self.openWolModal(); }
			}, [_t('⚡ Abrir Central Wake-on-LAN (Acordar Dispositivos)')]),
			(!installed) ? E('button', {
				class: 'ex-feature-link',
				click: function() { self.setFeatureHidden('wol', true); }
			}, [_t('Ocultar sugestão')]) : ''
		]);

		const cardBody = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				E('p', { class: 'ex-muted', style: 'margin-bottom: 12px;' }, [
					_t('Envia quadros Ethernet mágicos (Magic Packet IEEE 802.3 + Broadcast) diretamente pela bridge local para ligar computadores, PCs Gamers e servidores NAS remotamente, mesmo quando estiverem desligados e fora da tabela DHCP ativa.')
				]),
				summaryGrid,
				quickWakeStrip,
				actionsRow
			])
		]);

		const cardEl = E('section', { class: 'ex-card ex-wol-card' }, [
			cardTitle,
			cardBody
		]);

		const acc = setupCardAccordion({
			id: 'wol',
			cardEl: cardEl,
			titleEl: cardTitle,
			bodyEl: cardBody,
			isActive: installed
		});
		titleActions.appendChild(acc.expandBtn);
		self._wolAccordion = acc;

		window.setTimeout(function() { self.refreshWolCardSummary(); }, 350);
		return cardEl;
	},

	_applyWolCardSummary: function(st) {
		const self = this;
		st = st || {};
		self._wolLastStatus = st;
		const devs = Array.isArray(st.devices) ? st.devices : [];
		const favs = devs.filter(function(d) { return !!d.favorite; });

		const pill = document.getElementById('ex-wol-pill');
		if (pill) {
			const active = !!(typeof self.feature === 'function' && (self.feature('wol') || {}).active);
			pill.className = 'ex-pill ' + (st.installed && active ? 'online' : 'standby');
			pill.textContent = st.installed ? (active ? _t('PRONTO (ETHERWAKE)') : _t('PAUSADO')) : _t('OPCIONAL');
		}
		const eng = document.getElementById('ex-wol-engine-state');
		if (eng) {
			eng.textContent = st.installed ? '⚡ etherwake (L2 0x0842)' : _t('📦 Opcional (~30 KB)');
		}
		const instBtn = document.getElementById('ex-wol-install-btn');
		if (instBtn) {
			instBtn.style.display = st.installed ? 'none' : '';
		}
		const ifEl = document.getElementById('ex-wol-lan-iface');
		if (ifEl && st.lan_iface) {
			ifEl.textContent = st.lan_iface;
		}
		const hEl = document.getElementById('ex-wol-hosts-count');
		if (hEl) {
			hEl.textContent = _t('%s aparelho(s) na LAN').replace('%s', devs.length);
		}
		const fEl = document.getElementById('ex-wol-favs-count');
		if (fEl) {
			fEl.textContent = _t('%s favorito(s)').replace('%s', favs.length);
		}

		const strip = document.getElementById('ex-wol-quick-strip');
		if (strip) {
			if (favs.length > 0) {
				strip.style.display = 'flex';
				strip.style.flexWrap = 'wrap';
				strip.style.gap = '8px';
				strip.replaceChildren.apply(strip, favs.map(function(fv) {
					return E('button', {
						class: 'ex-mini-button',
						style: 'background:rgba(56,189,248,0.12); color:#38bdf8; border:1px solid rgba(56,189,248,0.3); font-weight:700;',
						title: _t('Disparar Magic Packet para %s').replace('%s', fv.mac),
						click: function() {
							self.triggerWolWake(fv.mac, fv.name, fv.iface || st.lan_iface || 'br-lan');
						}
					}, [_t('⚡ Acordar %s (%s)').replace('%s', fv.name).replace('%s', fv.mac)]);
				}));
			} else {
				strip.style.display = 'none';
			}
		}
	},

	refreshWolCardSummary: function(preloadedStatus) {
		const self = this;
		if (preloadedStatus && typeof preloadedStatus === 'object') {
			self._applyWolCardSummary(preloadedStatus);
			return Promise.resolve(preloadedStatus);
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			self._applyWolCardSummary(st);
		}).catch(function() {});
	},

	triggerWolWake: function(mac, name, iface, btnEl) {
		const self = this;
		const origLabel = btnEl ? ((btnEl.dataset && btnEl.dataset.origLabel) ? btnEl.dataset.origLabel : (btnEl.textContent || _t('⚡ Acordar (Wake)'))) : _t('⚡ Acordar (Wake)');
		if (btnEl) {
			if (btnEl.dataset) btnEl.dataset.origLabel = origLabel;
			btnEl.disabled = true;
			btnEl.textContent = _t('⚡ Enviando…');
		}
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-wake', mac, iface || 'br-lan']).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao enviar Magic Packet'));
			if (btnEl) {
				btnEl.disabled = false;
				btnEl.textContent = _t('✅ Pacote Enviado!');
				window.setTimeout(function() { btnEl.textContent = origLabel; }, 2500);
			}
			ui.addNotification(null, E('p', {}, [_t('⚡ Magic Packet (Wake-on-LAN) enviado para %s [%s] na interface %s!').replace('%s', name || mac).replace('%s', mac).replace('%s', iface || 'br-lan')]));
		}).catch(function(err) {
			if (btnEl) {
				btnEl.disabled = false;
				btnEl.textContent = origLabel;
			}
			ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
		});
	},

	openWolModal: function() {
		const self = this;
		ui.showModal(_t('⚡ Central Wake-on-LAN (Acordar Computadores e Servidores)'), [
			E('p', { class: 'ex-muted' }, [_t('Consultando tabela ARP, concessões DHCP e favoritos salvos…')])
		]);

		return fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-status']).then(function(r) {
			let st = {};
			try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
			self._applyWolCardSummary(st);

			const isInst = !!st.installed;
			const featWol = (typeof self.feature === 'function' ? self.feature('wol') : null) || {};
			const canInstall = (featWol.installable !== false);
			const lanIface = st.lan_iface || 'br-lan';
			const devs = Array.isArray(st.devices) ? st.devices : [];

			// Sort favorites first, then online, then alphabetical
			devs.sort(function(a, b) {
				if (!!a.favorite !== !!b.favorite) return a.favorite ? -1 : 1;
				if (!!a.online !== !!b.online) return a.online ? -1 : 1;
				return String(a.name || '').localeCompare(String(b.name || ''));
			});

			const installBanner = !isInst ? E('div', {
				style: 'margin-bottom:14px; padding:14px 16px; border-radius:12px; background:linear-gradient(90deg, rgba(245,158,11,0.14) 0%, rgba(59,130,246,0.14) 100%); border:1px solid rgba(245,158,11,0.4); display:flex; align-items:center; justify-content:space-between; flex-wrap:wrap; gap:12px;'
			}, [
				E('div', { style: 'flex:1; min-width:240px;' }, [
					E('div', { style: 'display:flex; align-items:center; gap:8px; margin-bottom:4px;' }, [
						E('span', { class: 'ex-pill standby' }, [_t('MÓDULO OPCIONAL (~30 KB)')]),
						E('strong', { style: 'font-size:0.95rem; color:#f8fafc;' }, [_t('Utilitário etherwake ainda não instalado')])
					]),
					E('small', { class: 'ex-muted', style: 'display:block; line-height:1.4;' }, [
						(!canInstall && featWol.reason) ? _t(featWol.reason) : _t('A lista de dispositivos da sua rede e o cadastro de PCs favoritos já estão prontos abaixo! Instale o pacote ultraleve etherwake com 1 clique para disparar pacotes mágicos físicos na camada 2.')
					])
				]),
				E('button', {
					class: 'btn cbi-button cbi-button-positive',
					disabled: !canInstall ? true : null,
					title: (!canInstall && featWol.reason) ? _t(featWol.reason) : null,
					style: 'font-weight:750;',
					click: function() {
						if (!canInstall) return;
						closeModal();
						self.installFeature('wol');
					}
				}, [_t('📦 Instalar etherwake Agora')])
			]) : '';

			// Manual Wake & Save Favorite Form
			const macInput = E('input', {
				type: 'text',
				class: 'cbi-input-text',
				placeholder: 'AA:BB:CC:DD:EE:FF',
				maxlength: 17,
				style: 'font-family:monospace; text-transform:uppercase;'
			});
			const nameInput = E('input', {
				type: 'text',
				class: 'cbi-input-text',
				placeholder: _t('ex: PC Gamer Quarto / Servidor NAS'),
				maxlength: 48
			});
			const ifaceInput = E('input', {
				type: 'text',
				class: 'cbi-input-text',
				value: lanIface,
				maxlength: 16
			});

			const manualBox = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09); background:rgba(15,23,42,0.55);'
			}, [
				E('strong', { style: 'font-size:0.93rem; display:block; margin-bottom:8px;' }, [_t('🎯 Disparo Manual & Cadastro de Dispositivo Favorito (Persistente)')]),
				E('div', { class: 'ex-ez-grid ex-ez-grid-3', style: 'gap:8px; margin-bottom:10px;' }, [
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Endereço MAC do Alvo')]), macInput]),
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Nome / Identificação')]), nameInput]),
					E('label', { class: 'ex-ez-field' }, [E('span', {}, [_t('Interface de Rede')]), ifaceInput])
				]),
				E('div', { style: 'display:flex; justify-content:flex-end; flex-wrap:wrap; gap:8px;' }, [
					E('button', {
						class: 'ex-mini-button',
						style: 'background:rgba(245,158,11,0.16); color:#fbbf24; border:1px solid rgba(245,158,11,0.35); font-weight:700;',
						click: function() {
							const m = macInput.value.trim().toUpperCase();
							const n = nameInput.value.trim() || _t('PC Favorito');
							const ifc = ifaceInput.value.trim() || lanIface;
							if (!/^([0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(m)) {
								ui.addNotification(null, E('p', {}, [_t('Informe um endereço MAC válido no formato AA:BB:CC:DD:EE:FF.')]), 'warning');
								return;
							}
							fs.exec('/usr/sbin/equipe-dashboard-control', ['wol-target-save', m, n, '', ifc]).then(function(res) {
								if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao salvar favorito'));
								ui.addNotification(null, E('p', {}, [_t('⭐ %s (%s) salvo nos favoritos do Wake-on-LAN!').replace('%s', n).replace('%s', m)]));
								self.openWolModal();
							}).catch(function(err) {
								ui.addNotification(null, E('p', {}, [err.message]), 'danger');
							});
						}
					}, [_t('⭐ Fixar nos Favoritos')]),
					E('button', {
						class: 'ex-mini-button',
						style: 'background:rgba(16,185,129,0.2); color:#34d399; border:1px solid rgba(16,185,129,0.4); font-weight:750;',
						click: function(ev) {
							const m = macInput.value.trim().toUpperCase();
							const n = nameInput.value.trim() || m;
							const ifc = ifaceInput.value.trim() || lanIface;
							if (!/^([0-9A-F]{2}:){5}[0-9A-F]{2}$/.test(m)) {
								ui.addNotification(null, E('p', {}, [_t('Informe um endereço MAC válido no formato AA:BB:CC:DD:EE:FF.')]), 'warning');
								return;
							}
							self.triggerWolWake(m, n, ifc, ev.currentTarget);
						}
					}, [_t('⚡ Disparar Magic Packet Agora')])
				])
			]);

			// Detected LAN Hosts Table
			const hostRows = devs.length ? devs.map(function(d) {
				return E('tr', {}, [
					E('td', {}, [
						E('div', { style: 'display:flex; align-items:center; gap:6px;' }, [
							E('span', {}, [d.favorite ? '⭐' : '🖥️']),
							E('strong', {}, [d.name || _t('Dispositivo LAN')]),
							d.favorite ? E('span', { class: 'ex-pill online', style: 'font-size:0.65rem; padding:1px 6px;' }, [_t('FAVORITO')]) : ''
						])
					]),
					E('td', {}, [
						E('span', {}, [d.ip || '—']),
						E('small', { class: 'ex-muted', style: 'display:block; font-size:0.72rem;' }, [d.iface || lanIface])
					]),
					E('td', {}, [
						E('code', { style: 'font-size:0.8rem;' }, [d.mac])
					]),
					E('td', {}, [
						E('span', { class: 'ex-pill ' + (d.online ? 'online' : 'standby'), style: 'font-size:0.72rem;' }, [
							d.online ? _t('🟢 ONLINE (ARP)') : _t('🌙 EM ESPERA / DESLIGADO')
						])
					]),
					E('td', { style: 'text-align:right; white-space:nowrap;' }, [
						E('button', {
							class: 'ex-mini-button',
							style: 'background:rgba(56,189,248,0.16); color:#38bdf8; border:1px solid rgba(56,189,248,0.35); font-weight:750; margin-right:6px;',
							click: function(ev) {
								self.triggerWolWake(d.mac, d.name, d.iface || lanIface, ev.currentTarget);
							}
						}, [_t('⚡ Acordar (Wake)')]),
						E('button', {
							class: 'ex-mini-button',
							title: d.favorite ? _t('Remover dos Favoritos') : _t('Fixar nos Favoritos (persiste mesmo desligado)'),
							click: function(ev) {
								const btn = ev && ev.currentTarget;
								if (btn) btn.disabled = true;
								const cmd = d.favorite
									? ['wol-target-delete', d.mac]
									: ['wol-target-save', d.mac, d.name || _t('PC LAN'), d.ip || '', d.iface || lanIface];
								return fs.exec('/usr/sbin/equipe-dashboard-control', cmd).then(function(r) {
									if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao atualizar favorito WoL'));
									self.openWolModal();
								}).catch(function(err) {
									ui.addNotification(null, E('p', {}, [(err && err.message) ? err.message : String(err)]), 'danger');
								}).finally(function() {
									if (btn) btn.disabled = false;
								});
							}
						}, [d.favorite ? _t('★ Fixado') : _t('☆ Favoritar')])
					])
				]);
			}) : [
				E('tr', {}, [
					E('td', { colspan: 5, class: 'ex-muted', style: 'text-align:center; padding:14px;' }, [
						_t('Nenhum dispositivo detectado no momento. Use o formulário acima para cadastrar o MAC do seu PC.')
					])
				])
			];

			const tableSection = E('div', {
				class: 'ex-device-config-block',
				style: 'margin-bottom:14px; padding:14px; border-radius:12px; border:1px solid rgba(255,255,255,0.09);'
			}, [
				E('div', { style: 'display:flex; justify-content:space-between; align-items:center; margin-bottom:8px; flex-wrap:wrap; gap:8px;' }, [
					E('strong', { style: 'font-size:0.93rem;' }, [_t('🖧 Aparelhos na Rede Local (ARP + Concessões DHCP + Favoritos)')]),
					E('small', { class: 'ex-muted' }, [_t('Dica: Favoritar um PC mantém ele na lista mesmo quando desligado por vários dias')])
				]),
				E('div', { class: 'ark-table-scroll-wrap', style: 'overflow-x:auto;' }, [
					E('table', { class: 'table cbi-section-table', style: 'width:100%; font-size:0.84rem;' }, [
						E('thead', {}, [
							E('tr', {}, [
								E('th', {}, [_t('Dispositivo')]),
								E('th', {}, [_t('IP / Interface')]),
								E('th', {}, [_t('Endereço MAC')]),
								E('th', {}, [_t('Status Atual')]),
								E('th', { style: 'text-align:right;' }, [_t('Ações')])
							])
						]),
						E('tbody', {}, hostRows)
					])
				])
			]);

			const biosTipBox = E('div', {
				class: 'ex-device-config-block',
				style: 'padding:12px 14px; border-radius:12px; background:rgba(59,130,246,0.06); border:1px solid rgba(59,130,246,0.22); font-size:0.8rem; color:#cbd5e1; line-height:1.45;'
			}, [
				E('strong', { style: 'color:#60a5fa; display:block; margin-bottom:4px;' }, [_t('💡 Requisitos Rápidos no Computador Alvo (BIOS & Windows):')]),
				E('span', {}, [
					_t('1. O computador deve estar conectado via'), ' ', E('strong', {}, [_t('Cabo de Rede Ethernet')]), '. ',
					_t('2. Na BIOS da placa-mãe, ative'), ' ', E('code', {}, ['Power On By PCI-E / LAN']), ' ', _t('e deixe'), ' ', E('code', {}, ['ErP Ready = Disabled']), '. ',
					_t('3. No Windows (Gerenciador de Dispositivos → Placa de Rede → Avançado), ative'), ' ', E('code', {}, ['Wake on Magic Packet']), '.'
				])
			]);

			ui.showModal(_t('⚡ Central Wake-on-LAN (Acordar Computadores e Servidores)'), [
				installBanner,
				manualBox,
				tableSection,
				biosTipBox,
				E('div', { class: 'right', style: 'margin-top:14px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])
				])
			]);
		}).catch(function(err) {
			ui.showModal(_t('⚡ Central Wake-on-LAN'), [
				E('p', { class: 'alert-message warning' }, [err.message]),
				E('div', { class: 'right' }, [E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')])])
			]);
		});
	}
};
