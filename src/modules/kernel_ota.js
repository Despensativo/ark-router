const kernelOtaMethods = {
	kernelOtaPanel: function() {
		const hw = (this.currentData && this.currentData.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
		const ak = hw.ark_kernel || {};
		const isCustom = !!ak.custom;
		return E('div', {
			class: 'ex-kernel-ota-panel',
			style: 'margin-top: 14px; padding: 14px; background: rgba(127,127,127,0.06); border: 1px solid rgba(127,127,127,0.16); border-radius: 10px;'
		}, [
			E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap;' }, [
				E('div', { style: 'flex: 1; min-width: 220px;' }, [
					E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;' }, [
						E('strong', {}, [_t('Central do Kernel ARK & OpenWrt Stock')]),
						E('span', { id: 'ex-kernel-ota-top-pill', class: 'ex-pill ' + (isCustom ? 'online' : 'standby'), style: 'font-size: 0.7rem;' }, [
							isCustom ? _t('ARK KERNEL ATIVO') : _t('OPENWRT STOCK')
						])
					]),
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px;' }, [
						_t('Instale ou atualize o Kernel ARK validado, audite kmods e pacotes antes do flash, ou restaure o OpenWrt Stock oficial com SHA-256 e sysupgrade -T.')
					])
				]),
				E('button', {
					type: 'button',
					id: 'ex-kernel-ota-check-btn',
					class: 'ex-mini-button',
					style: 'min-height: 40px; padding: 8px 14px;',
					click: L.bind(function(ev) { this.checkKernelOta(ev.currentTarget, true); }, this)
				}, [_t('Verificar Kernel e Pacotes')])
			]),
			E('div', { id: 'ex-kernel-ota-result', style: 'margin-top: 10px;' }, [
				E('small', { class: 'ex-muted' }, [
					_t('Clique em "Verificar Kernel e Pacotes" para consultar o catálogo oficial, auditar seus kmods e liberar as opções seguras de atualização ou restauração.')
				])
			])
		]);
	},

	openKernelOtaModal: function() {
		const panel = this.kernelOtaPanel();
		ui.showModal(_t('Central do Kernel ARK & OpenWrt Stock'), [
			panel,
			E('div', { style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 14px;' }, [
				E('button', { type: 'button', class: 'btn cbi-button cbi-button-neutral', style: 'min-height: 40px;', click: ui.hideModal }, [_t('Fechar')])
			])
		]);
		const btn = document.getElementById('ex-kernel-ota-check-btn');
		this.checkKernelOta(btn, true);
	},

	checkKernelOta: function(btn, force) {
		const self = this;
		const resNode = document.getElementById('ex-kernel-ota-result');
		if (btn) btn.disabled = true;
		if (resNode) {
			resNode.replaceChildren(E('small', { class: 'ex-muted' }, [_t('Consultando catálogo HTTPS do ARK Kernel e auditando kmods e pacotes instalados…')]));
		}
		const args = force ? ['kernel-ota-check', '--force'] : ['kernel-ota-check'];
		return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
			if (btn) btn.disabled = false;
			let data = null;
			try { data = JSON.parse(String(r.stdout || '').trim()); } catch (e) { data = null; }
			if (!data || typeof data !== 'object') {
				throw new Error(r.stderr ? String(r.stderr).trim() : _t('Resposta inválida ao consultar o catálogo do Kernel ARK.'));
			}
			self.renderKernelOtaResult(data);
		}).catch(function(err) {
			if (btn) btn.disabled = false;
			if (resNode) {
				resNode.replaceChildren(E('div', { style: 'padding: 10px 12px; border-radius: 8px; border: 1px solid rgba(239,68,68,0.4); background: rgba(239,68,68,0.08);' }, [
					E('strong', { style: 'display: block; color: #f87171;' }, [_t('Falha na verificação do Kernel ARK')]),
					E('small', { class: 'ex-muted' }, [err && err.message ? _t(err.message) : _t('Verifique a conectividade HTTPS e o relógio NTP do roteador.')])
				]));
			}
		});
	},

	renderKernelOtaResult: function(data) {
		const resNode = document.getElementById('ex-kernel-ota-result');
		if (!resNode) return;
		const topPill = document.getElementById('ex-kernel-ota-top-pill');
		if (topPill && typeof data.is_ark_kernel === 'boolean') {
			topPill.className = 'ex-pill ' + (data.is_ark_kernel ? 'online' : 'standby');
			topPill.textContent = data.is_ark_kernel ? _t('ARK KERNEL ATIVO') : _t('OPENWRT STOCK');
		}
		const state = String(data.state || 'unsupported');
		const cat = data.catalog || {};
		const audit = data.audit || {};

		if (data.anti_brick_blocked || state === 'layout_mismatch' || state === 'version_mismatch' || state === 'unvalidated_build' || state === 'unsupported_firmware' || state === 'invalid_catalog') {
			resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(239,68,68,0.55); background: rgba(239,68,68,0.1);' }, [
				E('strong', { style: 'display: block; color: #f87171;' }, [_t('Bloqueio Anti-Brick Ativado')]),
				E('small', { style: 'display: block; margin-top: 4px;' }, [data.error || _t('Hardware, versão OpenWrt ou layout de partição incompatível. Flash bloqueado por segurança.')])
			]));
			return;
		}

		if (state === 'offline' || (!data.ok && data.error)) {
			resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(245,158,11,0.45); background: rgba(245,158,11,0.08);' }, [
				E('strong', { style: 'display: block;' }, [_t('Catálogo do Kernel ARK inacessível')]),
				E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px;' }, [data.error || _t('Verifique internet, NTP e ca-bundle.')])
			]));
			return;
		}

		if (state === 'unsupported' || !data.matched) {
			const isFilogic = String(data.target || '') === 'mediatek/filogic';
			resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(127,127,127,0.25); background: rgba(127,127,127,0.06);' }, [
				E('strong', { style: 'display: block;' }, [_t('Nenhum binário pré-compilado validado para esta placa')]),
				E('small', { class: 'ex-muted', style: 'display: block; margin-top: 4px;' }, [
					_t('Placa detectada: %s (%s).').replace('%s', data.board || '—').replace('%s', data.target || '—') + ' ' +
					(isFilogic
						? _t('Este roteador pertence à família mediatek/filogic e pode ser compilado com os 26 patches via ImageBuilder.')
						: _t('Este target suporta os 16 patches universais (generic-only) via recompilação offline (veja docs/08-portar-outros-dispositivos.md).'))
				])
			]));
			return;
		}

		const updateReason = String(data.update_reason || '');
		const localArkVer = String(data.local_ark_version || '');
		const catArkVer = String(cat.ark_ver || '');
		let statusLabel = _t('ARK Kernel Validado Disponível');
		let statusCls = 'online';
		if (state === 'up_to_date') {
			statusLabel = _t('ARK Kernel Atualizado');
			statusCls = 'online';
		} else if (state === 'ahead_of_catalog') {
			statusLabel = _t('Kernel Local Mais Recente (Protegido)');
			statusCls = 'online';
		} else if (state === 'update_available') {
			if (updateReason === 'ark_router_update' && catArkVer) {
				statusLabel = _t('Nova Imagem com ARK Router v%s').replace('%s', catArkVer);
			} else if (updateReason === 'image_rebuilt') {
				statusLabel = _t('Nova Compilação da Imagem Disponível');
			} else {
				statusLabel = _t('Nova Versão do ARK Kernel Disponível');
			}
			statusCls = 'standby';
		}

		const missKmods = Array.isArray(audit.kmods_missing) ? audit.kmods_missing : [];
		const extraPkgs = Array.isArray(audit.extra_pkgs) ? audit.extra_pkgs : [];
		const kmodsAuditOk = (audit.kmods_audit_ok !== false);
		const kmodsOk = kmodsAuditOk && Number(audit.kmods_missing_count || 0) === 0;

		const auditItems = [
			E('div', { style: 'margin-top: 6px; font-size: 0.82rem;' }, [
				E('strong', {}, [_t('Auditoria de kmods:') + ' ']),
				E('span', { style: 'color: ' + (kmodsOk ? '#34d399' : (kmodsAuditOk ? '#fbbf24' : '#f87171')) + ';' }, [
					!kmodsAuditOk
						? _t('Auditoria incompleta (não foi possível baixar kmods-list.txt). Instalação bloqueada por segurança.')
						: (kmodsOk
							? _t('100% compatíveis (%s instalados verificados contra %s no feed assinado)').replace('%s', String(audit.kmods_installed || 0)).replace('%s', String(cat.kmod_feed_count || 0))
							: _t('%s kmod(s) instalados ausentes neste feed: %s').replace('%s', String(audit.kmods_missing_count || 0)).replace('%s', missKmods.join(', ')))
				])
			])
		];

		if (state === 'ahead_of_catalog') {
			const localLabel = data.current_rel_tag ? ('v' + data.current_rel_tag) : ('ARK rev ' + (data.ark_rev || '?'));
			auditItems.unshift(E('div', { style: 'margin-top: 6px; padding: 8px 10px; border-radius: 6px; border: 1px solid rgba(16,185,129,0.35); background: rgba(16,185,129,0.08); font-size: 0.82rem;' }, [
				_t('Este roteador já executa uma compilação mais recente (%s) que o catálogo público atual (v%s). O downgrade automático foi bloqueado para preservar suas otimizações.').replace('%s', localLabel).replace('%s', String(cat.rel_tag || '—'))
			]));
		} else if (state === 'update_available' && updateReason === 'ark_router_update' && catArkVer) {
			auditItems.unshift(E('div', { style: 'margin-top: 6px; padding: 8px 10px; border-radius: 6px; border: 1px solid rgba(245,158,11,0.4); background: rgba(245,158,11,0.08); font-size: 0.82rem;' }, [
				_t('O kernel é o mesmo (v%s), mas a imagem oficial traz o ARK Router v%s (instalado: v%s). Atualize para aplicar sem consumir /overlay.').replace('%s', String(cat.rel_tag || '—')).replace('%s', catArkVer).replace('%s', localArkVer || '—')
			]));
		} else if (state === 'update_available' && updateReason === 'image_rebuilt') {
			auditItems.unshift(E('div', { style: 'margin-top: 6px; padding: 8px 10px; border-radius: 6px; border: 1px solid rgba(245,158,11,0.4); background: rgba(245,158,11,0.08); font-size: 0.82rem;' }, [
				_t('O kernel e a versão são os mesmos, mas o hash SHA-256 da imagem oficial mudou. Atualize para aplicar a compilação mais recente.')
			]));
		} else if (state === 'up_to_date' && updateReason === 'local_ark_newer' && catArkVer) {
			auditItems.unshift(E('div', { style: 'margin-top: 6px; padding: 8px 10px; border-radius: 6px; border: 1px solid rgba(16,185,129,0.35); background: rgba(16,185,129,0.08); font-size: 0.82rem;' }, [
				_t('Kernel atualizado. Seu ARK Router local (v%s) já é mais recente que o embutido na imagem oficial (v%s); reinstalar voltaria o painel para v%s.').replace('%s', localArkVer || '—').replace('%s', catArkVer).replace('%s', catArkVer)
			]));
		}

		if (Number(cat.manifest_pkg_count || 0) > 0) {
			auditItems.push(E('div', { style: 'margin-top: 4px; font-size: 0.82rem;' }, [
				E('strong', {}, [_t('Pacotes da imagem:') + ' ']),
				E('span', { class: 'ex-muted' }, [
					extraPkgs.length === 0
						? _t('Todos os seus pacotes principais já estão embutidos na ROM (%s pacotes).').replace('%s', String(cat.manifest_pkg_count))
						: _t('%s pacote(s) extra(s) fora da ROM (reinstale via apk add após o reboot se precisar): %s').replace('%s', String(audit.extra_pkgs_count || extraPkgs.length)).replace('%s', extraPkgs.join(', '))
				])
			]));
		}

		if (!data.space_ok) {
			auditItems.push(E('div', { style: 'margin-top: 6px; font-size: 0.82rem; color: #f87171;' }, [
				_t('Espaço insuficiente em /tmp (%s MB livres; mínimo recomendado: %s MB).').replace('%s', String(data.tmp_avail_mb || 0)).replace('%s', String(data.need_tmp_mb || 45))
			]));
		}

		if (data.legacy_feed_detected) {
			auditItems.push(E('div', { style: 'margin-top: 6px; font-size: 0.82rem; color: #fbbf24;' }, [
				_t('Feed legado pkgs.ark-router.org detectado em distfeeds.list. Execute o ARK Doctor (--fix) para migrar para o feed nativo GitHub Pages.')
			]));
		}

		const actionButtons = [];
		if (data.can_install_ark) {
			let arkBtnLabel = _t('Instalar ARK Kernel');
			if (state === 'update_available') {
				if (updateReason === 'ark_router_update' && catArkVer) {
					arkBtnLabel = _t('Atualizar Imagem (ARK v%s)').replace('%s', catArkVer);
				} else if (updateReason === 'image_rebuilt') {
					arkBtnLabel = _t('Atualizar para Nova Compilação');
				} else {
					arkBtnLabel = _t('Atualizar para ARK Kernel');
				}
			} else if (state === 'up_to_date') {
				arkBtnLabel = _t('Reinstalar ARK Kernel');
			}
			actionButtons.push(E('button', {
				type: 'button',
				class: 'ex-mini-button',
				style: 'min-height: 40px; padding: 8px 14px;' + (state === 'up_to_date' ? ' background: rgba(127,127,127,0.16);' : ''),
				click: L.bind(function() { this.openKernelOtaConfirmModal(data, 'ark'); }, this)
			}, [arkBtnLabel]));
		}
		if (data.can_restore_stock) {
			actionButtons.push(E('button', {
				type: 'button',
				class: 'ex-mini-button',
				style: 'min-height: 40px; padding: 8px 14px; background: rgba(245,158,11,0.15); border: 1px solid rgba(245,158,11,0.38);',
				click: L.bind(function() { this.openKernelOtaConfirmModal(data, 'stock'); }, this)
			}, [_t('Restaurar OpenWrt Stock')]));
		}

		resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(127,127,127,0.22); background: rgba(0,0,0,0.12);' }, [
			E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;' }, [
				E('div', {}, [
					E('strong', {}, [data.model || data.board || 'OpenWrt']),
					E('small', { class: 'ex-muted', style: 'display: block;' }, [
						'v' + (cat.rel_tag || '—') + ' • Linux ' + (cat.kver || '—') + ' • ' + _t('/tmp livre: %s MB').replace('%s', String(data.tmp_avail_mb || 0))
					])
				]),
				E('span', { class: 'ex-pill ' + statusCls }, [statusLabel])
			]),
			E('div', {}, auditItems),
			actionButtons.length
				? E('div', { style: 'display: flex; flex-wrap: wrap; gap: 8px; margin-top: 12px;' }, actionButtons)
				: null
		].filter(Boolean)));
	},

	openKernelOtaConfirmModal: function(data, track) {
		const self = this;
		const cat = data.catalog || {};
		const audit = data.audit || {};
		const isStock = (track === 'stock');
		const missCnt = Number(audit.kmods_missing_count || 0);
		const needAck = (!isStock && missCnt > 0);
		let safetyChecked = false;
		let ackChecked = false;
		let remainingSec = 3;
		let countdownTimer = null;

		const clearCountdown = function() {
			if (countdownTimer) {
				window.clearInterval(countdownTimer);
				countdownTimer = null;
			}
		};

		const title = isStock
			? _t('Confirmar Restauração para OpenWrt Stock Oficial')
			: _t('Confirmar Instalação / Atualização do ARK Kernel');
		const baseBtnLabel = isStock ? _t('Confirmar e Restaurar Stock') : _t('Confirmar e Instalar Kernel ARK');

		const confirmBtn = E('button', {
			type: 'button',
			class: 'ex-mini-button',
			style: 'min-height: 40px; padding: 8px 16px; opacity: 0.48; cursor: not-allowed;',
			disabled: '',
			click: function() {
				if (remainingSec > 0 || !safetyChecked || (needAck && !ackChecked)) return;
				clearCountdown();
				confirmBtn.disabled = true;
				const cmdArgs = needAck ? ['kernel-ota-start', 'ark', 'force_missing_kmods'] : ['kernel-ota-start', track];
				fs.exec('/usr/sbin/equipe-dashboard-control', cmdArgs).then(function(r) {
					if (r.code) throw new Error(r.stderr ? String(r.stderr).trim() : _t('Não foi possível iniciar a operação de firmware.'));
					ui.showModal(_t('Progresso da Operação de Kernel'), [
						E('div', { id: 'ex-kernel-ota-progress' }, [
							E('small', { class: 'ex-muted' }, [_t('Iniciando download seguro e validação anti-brick…')])
						]),
						E('div', { id: 'ex-kernel-ota-progress-actions', style: 'display: none; justify-content: flex-end; margin-top: 14px;' }, [
							E('button', { type: 'button', class: 'btn cbi-button cbi-button-neutral', style: 'min-height: 40px;', click: ui.hideModal }, [_t('Fechar')])
						])
					]);
					self.pollKernelOta(0, track);
				}).catch(function(err) {
					confirmBtn.disabled = false;
					ui.addNotification(null, E('p', {}, [err && err.message ? _t(err.message) : _t('Falha ao iniciar atualização do kernel.')]), 'danger');
				});
			}
		}, [baseBtnLabel + ' (' + remainingSec + 's)']);

		const syncConfirmBtn = function() {
			const unlocked = (remainingSec <= 0) && safetyChecked && (!needAck || ackChecked);
			confirmBtn.disabled = !unlocked;
			confirmBtn.style.opacity = unlocked ? '1' : '0.48';
			confirmBtn.style.cursor = unlocked ? 'pointer' : 'not-allowed';
			confirmBtn.textContent = remainingSec > 0
				? (baseBtnLabel + ' (' + remainingSec + 's)')
				: baseBtnLabel;
		};

		const safetyInput = E('input', {
			type: 'checkbox',
			style: 'flex-shrink: 0; width: 20px; height: 20px; min-width: 20px; min-height: 20px; margin-top: 2px;',
			change: function(ev) {
				safetyChecked = !!ev.currentTarget.checked;
				syncConfirmBtn();
			}
		});

		const body = [
			E('p', { style: 'margin: 0 0 10px;' }, [
				isStock
					? _t('O roteador baixará a imagem oficial do OpenWrt Stock em downloads.openwrt.org, validará o SHA-256 oficial e executará sysupgrade -T antes de gravar.')
					: _t('O roteador baixará a imagem validada do ARK Kernel, conferirá o SHA-256 oficial do catálogo e executará sysupgrade -T antes de gravar.')
			]),
			E('div', { style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,0.08); font-size: 0.84rem; overflow-wrap: anywhere; word-break: break-word;' }, [
				E('div', {}, [E('strong', {}, [_t('Placa:') + ' ']), data.board || '—']),
				E('div', { style: 'overflow-wrap: anywhere; word-break: break-word;' }, [E('strong', {}, [_t('Destino:') + ' ']), isStock ? (cat.stock_url || 'downloads.openwrt.org') : ('v' + (cat.rel_tag || '') + (cat.ark_ver ? (' • ARK v' + cat.ark_ver) : '') + ' (' + (cat.bin_name || '') + ')')]),
				!isStock ? E('div', { style: 'word-break: break-all;' }, [E('strong', {}, ['SHA-256: ']), cat.bin_sha256 || '—']) : null,
				E('div', { style: 'margin-top: 4px;' }, [_t('Preservação de configurações: Keep Settings ativo (backup automático em /tmp e sysupgrade -v sem -F).')])
			].filter(Boolean))
		];

		if (isStock) {
			body.push(E('div', { style: 'margin-top: 10px; padding: 10px 12px; border-radius: 8px; border: 1px solid rgba(245,158,11,0.4); background: rgba(245,158,11,0.08); font-size: 0.83rem;' }, [
				_t('Atenção: restaurar o OpenWrt Stock oficial mantém suas configurações (/etc/config/*), mas a interface volta ao LuCI padrão até você reinstalar o pacote luci-app-ark-router.')
			]));
		}

		body.push(E('div', { style: 'margin-top: 12px; padding: 10px 12px; border-radius: 8px; border: 1px solid rgba(59,130,246,0.38); background: rgba(59,130,246,0.08);' }, [
			E('strong', { style: 'display: block; margin-bottom: 6px; font-size: 0.85rem;' }, [_t('Dupla confirmação anti-brick obrigatória (espera de segurança de 3s)')]),
			E('label', { style: 'display: flex; align-items: flex-start; gap: 8px; cursor: pointer; font-size: 0.84rem; min-height: 36px;' }, [
				safetyInput,
				E('span', {}, [
					isStock
						? _t('Confirmo a placa acima, não desligarei a energia durante a gravação e desejo restaurar o OpenWrt Stock oficial.')
						: _t('Confirmo a placa acima, não desligarei a energia durante a gravação e desejo instalar ou atualizar o ARK Kernel.')
				])
			])
		]));

		if (needAck) {
			const ackInput = E('input', {
				type: 'checkbox',
				style: 'flex-shrink: 0; width: 20px; height: 20px; min-width: 20px; min-height: 20px; margin-top: 2px;',
				change: function(ev) {
					ackChecked = !!ev.currentTarget.checked;
					syncConfirmBtn();
				}
			});
			body.push(E('div', { style: 'margin-top: 12px; padding: 10px 12px; border-radius: 8px; border: 1px solid rgba(245,158,11,0.45); background: rgba(245,158,11,0.08);' }, [
				E('strong', { style: 'display: block; color: #fbbf24;' }, [_t('Aviso de kmods ausentes no feed')]),
				E('small', { style: 'display: block; margin: 4px 0 8px;' }, [
					(audit.kmods_missing || []).join(', ')
				]),
				E('label', { style: 'display: flex; align-items: flex-start; gap: 8px; cursor: pointer; font-size: 0.84rem; min-height: 36px;' }, [
					ackInput,
					E('span', {}, [_t('Estou ciente de que esses kmods não constam neste feed e desejo continuar.')])
				])
			]));
		}

		body.push(E('div', { style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 14px; flex-wrap: wrap;' }, [
			E('button', {
				type: 'button',
				class: 'ex-mini-button',
				style: 'min-height: 40px; background: rgba(127,127,127,0.16);',
				click: function() {
					clearCountdown();
					ui.hideModal();
				}
			}, [_t('Cancelar')]),
			confirmBtn
		]));

		ui.showModal(title, body);
		countdownTimer = window.setInterval(function() {
			if (!document.body || !document.body.contains(confirmBtn)) {
				clearCountdown();
				return;
			}
			remainingSec -= 1;
			if (remainingSec <= 0) {
				remainingSec = 0;
				clearCountdown();
			}
			syncConfirmBtn();
		}, 1000);
	},

	pollKernelOta: function(attempt, track) {
		const self = this;
		const resNode = document.getElementById('ex-kernel-ota-progress') || document.getElementById('ex-kernel-ota-result');
		const actionsNode = document.getElementById('ex-kernel-ota-progress-actions');
		return Promise.all([
			fs.exec('/usr/sbin/equipe-dashboard-control', ['kernel-ota-status']),
			fs.exec('/usr/sbin/equipe-dashboard-control', ['kernel-ota-log'])
		]).then(function(arr) {
			const st = String((arr[0] && arr[0].stdout) || '').trim();
			const logTxt = String((arr[1] && arr[1].stdout) || '').trim();
			const lines = logTxt ? logTxt.split(/\r?\n/).slice(-8) : [];
			if (resNode) {
				resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(59,130,246,0.38); background: rgba(59,130,246,0.08);' }, [
					E('strong', { style: 'display: block;' }, [
						st === 'flashing'
							? _t('Gravando firmware na Flash e reiniciando o roteador (aguarde 90–150 s sem desligar a energia)…')
							: (st === 'error' ? _t('Operação de Kernel interrompida com segurança') : _t('Baixando e validando firmware (SHA-256 + sysupgrade -T)…'))
					]),
					lines.length ? E('pre', { style: 'margin: 8px 0 0; font-size: 0.78rem; white-space: pre-wrap; opacity: 0.9;' }, [lines.join('\n')]) : null
				].filter(Boolean)));
			}
			if (st === 'error') {
				if (actionsNode) actionsNode.style.display = 'flex';
				ui.addNotification(null, E('p', {}, [_t('Operação de Kernel abortada com segurança. Nenhuma alteração foi gravada na Flash.')]), 'danger');
				return;
			}
			if (st === 'flashing' || st === 'done_dry') {
				if (st === 'done_dry' && actionsNode) actionsNode.style.display = 'flex';
				if (st === 'flashing') {
					ui.addNotification(null, E('p', {}, [_t('Gravação segura iniciada. O painel reconectará após o reboot.')]));
					window.setTimeout(function() { window.location.reload(); }, 95000);
				}
				return;
			}
			if ((attempt || 0) < 180) {
				window.setTimeout(function() { self.pollKernelOta((attempt || 0) + 1, track); }, 2000);
			}
		}).catch(function() {
			if (resNode) {
				resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(16,185,129,0.4); background: rgba(16,185,129,0.08);' }, [
					E('strong', { style: 'display: block;' }, [_t('Roteador reiniciando após sysupgrade seguro…')]),
					E('small', { class: 'ex-muted' }, [_t('Aguarde ~90–150 segundos e a página recarregará automaticamente.')])
				]));
			}
			window.setTimeout(function() { window.location.reload(); }, 60000);
		});
	}
};
