const kernelOtaMethods = {
	kernelOtaPanel: function() {
		const hw = (this.currentData && this.currentData.hardware) || {};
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
						E('span', { class: 'ex-pill ' + (isCustom ? 'online' : 'standby'), style: 'font-size: 0.7rem;' }, [
							isCustom ? _t('ARK KERNEL ATIVO') : _t('OPENWRT STOCK')
						])
					]),
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 3px;' }, [
						_t('Instale ou atualize o Kernel ARK validado, audite kmods e pacotes antes do flash, ou restaure o OpenWrt Stock oficial com SHA-256 e sysupgrade -T.')
					])
				]),
				E('button', {
					type: 'button',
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
		const state = String(data.state || 'unsupported');
		const cat = data.catalog || {};
		const audit = data.audit || {};

		if (data.anti_brick_blocked || state === 'layout_mismatch') {
			resNode.replaceChildren(E('div', { style: 'padding: 12px; border-radius: 8px; border: 1px solid rgba(239,68,68,0.55); background: rgba(239,68,68,0.1);' }, [
				E('strong', { style: 'display: block; color: #f87171;' }, [_t('Bloqueio Anti-Brick Ativado')]),
				E('small', { style: 'display: block; margin-top: 4px;' }, [data.error || _t('Layout de partição incompatível (-stock vs -ubootmod). Flash bloqueado por segurança.')])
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

		let statusLabel = _t('ARK Kernel Validado Disponível');
		let statusCls = 'online';
		if (state === 'up_to_date') {
			statusLabel = _t('ARK Kernel Atualizado');
			statusCls = 'online';
		} else if (state === 'update_available') {
			statusLabel = _t('Nova Versão do ARK Kernel Disponível');
			statusCls = 'standby';
		}

		const missKmods = Array.isArray(audit.kmods_missing) ? audit.kmods_missing : [];
		const extraPkgs = Array.isArray(audit.extra_pkgs) ? audit.extra_pkgs : [];
		const kmodsOk = Number(audit.kmods_missing_count || 0) === 0;

		const auditItems = [
			E('div', { style: 'margin-top: 6px; font-size: 0.82rem;' }, [
				E('strong', {}, [_t('Auditoria de kmods:') + ' ']),
				E('span', { style: 'color: ' + (kmodsOk ? '#34d399' : '#fbbf24') + ';' }, [
					kmodsOk
						? _t('100% compatíveis (%s instalados verificados contra %s no feed assinado)').replace('%s', String(audit.kmods_installed || 0)).replace('%s', String(cat.kmod_feed_count || 0))
						: _t('%s kmod(s) instalados ausentes neste feed: %s').replace('%s', String(audit.kmods_missing_count || 0)).replace('%s', missKmods.join(', '))
				])
			])
		];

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
			const arkBtnLabel = (state === 'update_available')
				? _t('Atualizar para ARK Kernel')
				: (state === 'up_to_date' ? _t('Reinstalar ARK Kernel') : _t('Instalar ARK Kernel'));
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
		let ackChecked = false;

		const title = isStock
			? _t('Confirmar Restauração para OpenWrt Stock Oficial')
			: _t('Confirmar Instalação / Atualização do ARK Kernel');

		const confirmBtn = E('button', {
			type: 'button',
			class: 'ex-mini-button',
			style: 'min-height: 40px; padding: 8px 16px;',
			disabled: needAck ? '' : null,
			click: function() {
				confirmBtn.disabled = true;
				const cmdArgs = needAck ? ['kernel-ota-start', 'ark', 'force_missing_kmods'] : ['kernel-ota-start', track];
				fs.exec('/usr/sbin/equipe-dashboard-control', cmdArgs).then(function(r) {
					if (r.code) throw new Error(r.stderr ? String(r.stderr).trim() : _t('Não foi possível iniciar a operação de firmware.'));
					ui.hideModal();
					self.pollKernelOta(0, track);
				}).catch(function(err) {
					confirmBtn.disabled = false;
					ui.addNotification(null, E('p', {}, [err && err.message ? _t(err.message) : _t('Falha ao iniciar atualização do kernel.')]), 'danger');
				});
			}
		}, [isStock ? _t('Confirmar e Restaurar Stock') : _t('Confirmar e Instalar Kernel ARK')]);

		const body = [
			E('p', { style: 'margin: 0 0 10px;' }, [
				isStock
					? _t('O roteador baixará a imagem oficial do OpenWrt Stock em downloads.openwrt.org, validará o SHA-256 oficial e executará sysupgrade -T antes de gravar.')
					: _t('O roteador baixará a imagem validada do ARK Kernel, conferirá o SHA-256 oficial do catálogo e executará sysupgrade -T antes de gravar.')
			]),
			E('div', { style: 'padding: 10px 12px; border-radius: 8px; background: rgba(127,127,127,0.08); font-size: 0.84rem;' }, [
				E('div', {}, [E('strong', {}, [_t('Placa:') + ' ']), data.board || '—']),
				E('div', {}, [E('strong', {}, [_t('Destino:') + ' ']), isStock ? (cat.stock_url || 'downloads.openwrt.org') : ('v' + (cat.rel_tag || '') + ' (' + (cat.bin_name || '') + ')')]),
				!isStock ? E('div', { style: 'word-break: break-all;' }, [E('strong', {}, ['SHA-256: ']), cat.bin_sha256 || '—']) : null,
				E('div', { style: 'margin-top: 4px;' }, [_t('Preservação de configurações: Keep Settings ativo (backup automático em /tmp e sysupgrade -v sem -F).')])
			].filter(Boolean))
		];

		if (needAck) {
			const ackInput = E('input', {
				type: 'checkbox',
				change: function(ev) {
					ackChecked = !!ev.currentTarget.checked;
					confirmBtn.disabled = !ackChecked;
				}
			});
			body.push(E('div', { style: 'margin-top: 12px; padding: 10px 12px; border-radius: 8px; border: 1px solid rgba(245,158,11,0.45); background: rgba(245,158,11,0.08);' }, [
				E('strong', { style: 'display: block; color: #fbbf24;' }, [_t('Aviso de kmods ausentes no feed')]),
				E('small', { style: 'display: block; margin: 4px 0 8px;' }, [
					(audit.kmods_missing || []).join(', ')
				]),
				E('label', { style: 'display: flex; align-items: center; gap: 8px; cursor: pointer; font-size: 0.84rem;' }, [
					ackInput,
					E('span', {}, [_t('Estou ciente de que esses kmods não constam neste feed e desejo continuar.')])
				])
			]));
		}

		body.push(E('div', { style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 14px;' }, [
			E('button', { type: 'button', class: 'ex-mini-button', style: 'min-height: 40px; background: rgba(127,127,127,0.16);', click: ui.hideModal }, [_t('Cancelar')]),
			confirmBtn
		]));

		ui.showModal(title, body);
	},

	pollKernelOta: function(attempt, track) {
		const self = this;
		const resNode = document.getElementById('ex-kernel-ota-result');
		return Promise.all([
			fs.exec('/usr/sbin/equipe-dashboard-control', ['kernel-ota-status']),
			fs.exec('/usr/sbin/equipe-dashboard-control', ['kernel-ota-log'])
		]).then(function(arr) {
			const st = String((arr[0] && arr[0].stdout) || '').trim();
			const logTxt = String((arr[1] && arr[1].stdout) || '').trim();
			const lines = logTxt ? logTxt.split(/\r?\n/).slice(-6) : [];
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
				ui.addNotification(null, E('p', {}, [_t('Operação de Kernel abortada com segurança. Nenhuma alteração foi gravada na Flash.')]), 'danger');
				return;
			}
			if (st === 'flashing' || st === 'done_dry') {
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
