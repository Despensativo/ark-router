// /src/modules/doctor_perf.js - ARK Router LuCI View Module (Performance Tuning & Ark Doctor)
const doctorPerfMethods = {
	showHighRamZramConfirmModal: function(f) {
		const finalButton = E('button', { class: 'btn cbi-button cbi-button-negative', disabled: true }, [_t('Aguarde 5 s')]);
		const started = Date.now();
		const timer = window.setInterval(function() {
			const left = Math.ceil((5000 - (Date.now() - started)) / 1000);
			if (left > 0) {
				finalButton.textContent = _t('Aguarde %s s').replace('%s', left);
				return;
			}
			window.clearInterval(timer);
			finalButton.removeAttribute('disabled');
			finalButton.disabled = false;
			finalButton.textContent = _t('Confirmar ativação mesmo assim');
		}, 100);

		finalButton.addEventListener('click', L.bind(function() {
			window.clearInterval(timer);
			finalButton.disabled = true;
			finalButton.textContent = _t('Ativando ZRAM…');
			return fs.exec('/usr/sbin/equipe-dashboard-control', ['zram-toggle', '1']).then(function(r) {
				if (!r || r.code !== 0) throw new Error((r && r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao ativar ZRAM'));
				ui.hideModal();
				ui.addNotification(null, E('p', {}, [_t('Compressão de memória (ZRAM) ativada em modo forçado pelo usuário.')]));
				window.setTimeout(function() { window.location.reload(); }, 900);
			}).catch(function(e) {
				finalButton.removeAttribute('disabled');
				finalButton.disabled = false;
				finalButton.textContent = _t('Confirmar ativação mesmo assim');
				ui.addNotification(null, E('p', {}, [e.message]), 'danger');
			});
		}, this));

		ui.showModal(_t('⚠️ Confirmação: Compressão ZRAM em Alta Capacidade'), [
			E('p', { class: 'alert-message warning' }, [
				_t('Memória RAM física abundante detectada: este roteador possui %s de RAM. A memória é mais do que suficiente para o OpenWrt e todos os serviços sem qualquer risco de esgotamento.').replace('%s', (f.mem_total_mb || '512+') + ' MB')
			]),
			E('p', {}, [
				_t('A compressão ZRAM forçará o processador a gastar ciclos contínuos de CPU comprimindo dados em tempo real desnecessariamente. Isso eleva o consumo elétrico e pode reduzir o rendimento máximo de banda (throughput).')
			]),
			E('p', { class: 'alert-message info', style: 'margin-top: 8px; font-size: 0.9rem;' }, [
				_t('Trava de segurança de 5 segundos: projetada para evitar ativação acidental em equipamentos de ponta. Se você realmente deseja ativar para experimentos ou laboratório, aguarde a contagem.')
			]),
			E('div', { class: 'right' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-neutral',
					click: function() { window.clearInterval(timer); ui.hideModal(); }
				}, [_t('Cancelar')]),
				' ',
				finalButton
			])
		]);
	},
	showLowEndMipsZramConfirmModal: function(f) {
		const confirmBtn = E('button', { class: 'btn cbi-button cbi-button-positive' }, [_t('Ativar em modo protegido (32 MB)')]);
		confirmBtn.addEventListener('click', L.bind(function() {
			confirmBtn.disabled = true;
			confirmBtn.textContent = _t('Ativando ZRAM protegido…');
			return fs.exec('/usr/sbin/equipe-dashboard-control', ['zram-toggle', '1']).then(function(r) {
				if (!r || r.code !== 0) throw new Error((r && r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao ativar ZRAM'));
				ui.hideModal();
				ui.addNotification(null, E('p', {}, [_t('Compressão ZRAM ativada em modo protegido (swappiness=15, máx 32 MB).')]));
				window.setTimeout(function() { window.location.reload(); }, 900);
			}).catch(function(e) {
				confirmBtn.disabled = false;
				confirmBtn.textContent = _t('Ativar em modo protegido (32 MB)');
				ui.addNotification(null, E('p', {}, [e.message]), 'danger');
			});
		}, this));

		ui.showModal(_t('⚠️ Compressão ZRAM em Processador Mononúcleo (MIPS)'), [
			E('p', { class: 'alert-message warning' }, [
				_t('Processador mononúcleo (MIPS single-core) detectado. Comprimir dados em tempo real consome CPU e pode causar lentidão se a rede for exigida ao máximo.')
			]),
			E('p', {}, [
				_t('Para proteger o roteador contra travamentos e garantir latência baixa, o ARK Router aplicará proteção automática:')
			]),
			E('ul', { style: 'margin: 8px 0 12px 20px; font-size: 0.9rem;' }, [
				E('li', {}, [E('strong', {}, [_t('Swappiness conservador (15):'), ' ']), _t('evita que o kernel compacte memória preventivamente sem necessidade real.')]),
				E('li', {}, [E('strong', {}, [_t('Teto rígido de 32 MB:'), ' ']), _t('impede que blocos comprimidos sobrecarreguem o cache de instruções da CPU.')])
			]),
			E('div', { class: 'right' }, [
				E('button', { class: 'btn cbi-button cbi-button-neutral', click: ui.hideModal }, [_t('Cancelar')]),
				' ',
				confirmBtn
			])
		]);
	},
	openDnsTurboModal: function() {
		const self = this;
		ui.showModal(_t('Carregando DNS Turbo…'), [ E('p', {}, [_t('Consultando servidores e configurações atuais…')]) ]);
		fs.exec('/usr/sbin/equipe-dashboard-control', ['dns-turbo-status']).then(function(r) {
			let status = { allservers: true, servers: '1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4' };
			try { Object.assign(status, JSON.parse(r.stdout || '{}')); } catch(e){}
			const rawList = (status.servers || '1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4').split(' ').filter(function(s){
				if (!s) return false;
				if (s.indexOf('/') !== -1) return false; // Descartar rotas de dominio (/domain/ip)
				if (s.indexOf('127.') === 0 || s.indexOf('0.0.0.0') === 0 || s.indexOf('::1') === 0) return false; // Descartar loopback
				return true;
			});
			const defaultServers = ['1.1.1.1', '8.8.8.8', '1.0.0.1', '8.8.4.4'];
			const serverList = rawList.length ? rawList : defaultServers;
			const blockerName = status.dns_blocker_name || 'AdGuard Home';
			const hasDnsBlocker = !!status.dns_blocker_active;

			const allserversActive = !!status.allservers;
			const allserversToggle = E('input', {
				type: 'checkbox',
				checked: allserversActive ? '' : null,
				disabled: hasDnsBlocker ? '' : null,
				style: 'width: 20px; height: 20px; cursor: ' + (hasDnsBlocker ? 'not-allowed' : 'pointer') + ';'
			});
			allserversToggle.checked = allserversActive;

			const memMb = Number(status.mem_total_mb || 0);
			let recCache = 10000;
			let memBadgeText = _t('1 GB RAM (Alta Capacidade)');
			if (memMb > 0 && memMb < 200) {
				recCache = 1000;
				memBadgeText = _t('%s RAM (Econômico)').replace('%s', memMb ? memMb + ' MB' : '128 MB');
			} else if (memMb >= 200 && memMb < 400) {
				recCache = 2500;
				memBadgeText = _t('%s RAM (Médio)').replace('%s', memMb ? memMb + ' MB' : '256 MB');
			} else if (memMb >= 400 && memMb < 700) {
				recCache = 5000;
				memBadgeText = _t('%s RAM (Intermediário)').replace('%s', memMb ? memMb + ' MB' : '512 MB');
			} else if (memMb >= 700) {
				recCache = 10000;
				memBadgeText = _t('%s RAM (Alta Capacidade)').replace('%s', memMb ? memMb + ' MB' : '1 GB+');
			}

			const currentCache = Number(status.cachesize || 150);
			const standardOptions = [10000, 5000, 2500, 1000, 150];
			const isKnownPreset = standardOptions.indexOf(currentCache) !== -1;

			const cacheSelect = E('select', {
				class: 'cbi-input-select',
				style: 'width: 100%; box-sizing: border-box; font-size: 0.88rem; padding: 7px 10px; font-weight: 600;'
			}, [
				E('option', { value: '10000' }, [_t('🚀 10.000 domínios na RAM (~1,5 MB)') + (recCache === 10000 ? ' ' + _t('⭐ (Recomendado para seu Hardware)') : '')]),
				E('option', { value: '5000' }, [_t('⚡ 5.000 domínios na RAM (~800 KB)') + (recCache === 5000 ? ' ' + _t('⭐ (Recomendado para seu Hardware)') : '')]),
				E('option', { value: '2500' }, [_t('🔹 2.500 domínios na RAM (~400 KB)') + (recCache === 2500 ? ' ' + _t('⭐ (Recomendado para seu Hardware)') : '')]),
				E('option', { value: '1000' }, [_t('🔸 1.000 domínios na RAM (~160 KB)') + (recCache === 1000 ? ' ' + _t('⭐ (Recomendado para seu Hardware)') : '')]),
				E('option', { value: '150' }, [_t('🐢 150 domínios (Padrão de Fábrica OpenWrt / Mínimo)') + (recCache === 150 ? ' ' + _t('⭐ (Recomendado)') : '')]),
				E('option', { value: 'custom' }, [_t('✏️ Personalizado (Digitar valor manual)')])
			]);

			if (isKnownPreset) {
				cacheSelect.value = String(currentCache);
			} else {
				cacheSelect.value = 'custom';
			}

			const customCacheInput = E('input', {
				class: 'cbi-input-text',
				type: 'number',
				min: 150,
				max: 50000,
				step: 500,
				value: currentCache,
				style: 'width: 100%; box-sizing: border-box;'
			});

			const customCacheWrapper = E('div', {
				style: 'margin-top: 8px; display: ' + (isKnownPreset ? 'none' : 'block') + ';'
			}, [
				E('small', { class: 'ex-muted', style: 'display: block; margin-bottom: 4px;' }, [_t('Digite a quantidade de domínios em cache (150 a 50.000):')]),
				customCacheInput
			]);

			cacheSelect.addEventListener('change', function() {
				if (cacheSelect.value === 'custom') {
					customCacheWrapper.style.display = 'block';
				} else {
					customCacheWrapper.style.display = 'none';
					customCacheInput.value = cacheSelect.value;
				}
			});

			const numLocale = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage === 'en') ? 'en-US' : ((typeof dashboardLanguage !== 'undefined' && dashboardLanguage === 'es') ? 'es-ES' : 'pt-BR');
			const quickApplyRecBtn = (currentCache < recCache) ? E('div', { style: 'margin-top: 8px;' }, [
				E('button', {
					type: 'button',
					class: 'ex-mini-button',
					style: 'font-weight: 700; background: rgba(16,185,129,0.12); color: #10b981; border: 1px solid rgba(16,185,129,0.3); padding: 5px 10px; border-radius: 6px; cursor: pointer; white-space: normal; line-height: 1.35; max-width: 100%; box-sizing: border-box; text-align: left;',
					click: function() {
						cacheSelect.value = String(recCache);
						customCacheWrapper.style.display = 'none';
						customCacheInput.value = String(recCache);
					}
				}, [_t('⚡ Aplicar Recomendado para seu Hardware (%s domínios)').replace('%s', recCache.toLocaleString(numLocale))])
			]) : '';

			const ipInputs = [
				E('input', { class: 'cbi-input-text', type: 'text', value: serverList[0] || '1.1.1.1', placeholder: _t('ex: 1.1.1.1 ou 2606:4700:4700::1111'), style: 'width: 100%; box-sizing: border-box;' }),
				E('input', { class: 'cbi-input-text', type: 'text', value: serverList[1] || '2001:4860:4860::8888', placeholder: _t('ex: 8.8.8.8 ou 2001:4860:4860::8888'), style: 'width: 100%; box-sizing: border-box;' })
			];

			const latBadges = [
				E('span', { class: 'ex-pill standby', style: 'font-size:0.75rem;' }, ['— ms']),
				E('span', { class: 'ex-pill standby', style: 'font-size:0.75rem;' }, ['— ms'])
			];

			const applyPreset = function(arr) {
				for (let i = 0; i < ipInputs.length; i++) {
					ipInputs[i].value = arr[i] || '';
					latBadges[i].textContent = '— ms';
					latBadges[i].className = 'ex-pill standby';
				}
			};

			const presetBtns = [
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['1.1.1.1', '2001:4860:4860::8888', '', '']); }
				}, [_t('🚀 Dual-Stack (IPv4 + IPv6)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['2606:4700:4700::1111', '2001:4860:4860::8888', '', '']); }
				}, [_t('🌐 IPv6 Cloudflare + Google')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['2620:fe::fe', '2606:4700:4700::1112', '', '']); }
				}, [_t('🛡️ IPv6 Segurança (Quad9 + Cloudflare)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['1.1.1.1', '8.8.8.8', '', '']); }
				}, [_t('⚡ Cloudflare + Google (IPv4)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['1.1.1.2', '9.9.9.9', '', '']); }
				}, [_t('🛡️ Segurança (IPv4 Anti-Malware)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff', '', '']); }
				}, [_t('🚫 AdGuard DNS (IPv6)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['94.140.14.14', '94.140.15.15', '', '']); }
				}, [_t('🚫 AdGuard DNS (IPv4)')]),
				E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(['208.67.222.222', '208.67.220.220', '', '']); }
				}, [_t('🌐 Cisco OpenDNS')])
			];

			const benchmarkResultsBox = E('div', {
				style: 'display: none; margin-top: 8px; padding: 8px 10px; border-radius: 8px; background: rgba(15, 23, 42, 0.06); font-size: 0.8rem; line-height: 1.45;'
			}, []);

			const benchmarkBtn = E('button', {
				class: 'ex-mini-button ex-dns-benchmark-btn',
				type: 'button',
				style: 'padding: 8px 14px; font-weight: 750;',
				click: function(ev) {
					const btn = ev.currentTarget;
					btn.disabled = true;
					btn.textContent = _t('Testando resolução DNS…');
					benchmarkResultsBox.style.display = 'block';
					benchmarkResultsBox.textContent = _t('Medindo tempo real de resolução DNS (Cloudflare, Google, Quad9, ControlD, AdGuard e ISP)…');
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['dns-turbo-benchmark']).then(function(res) {
						if (res.code) throw new Error(res.stderr ? _t(res.stderr) : _t('Falha ao executar benchmark DNS'));
						let data = {};
						try { data = JSON.parse(res.stdout || '{}'); } catch(e) { data = {}; }
						const list = Array.isArray(data.results) ? data.results : [];
						const rec = Array.isArray(data.recommended) ? data.recommended : [];
						if (rec.length > 0) {
							applyPreset([rec[0] || '', rec[1] || '', '', '']);
							list.forEach(function(item) {
								if (!item || !item.ok) return;
								for (let idx = 0; idx < 2; idx++) {
									if (ipInputs[idx].value.trim() === item.ip) {
										latBadges[idx].textContent = item.ms + ' ms';
										latBadges[idx].className = item.ms <= 25 ? 'ex-pill online' : 'ex-pill standby';
									}
								}
							});
						}
						const summary = list.map(function(item) {
							return item.name + ' (' + item.ip + '): ' + (item.ok ? (item.ms + ' ms') : _t('Falha'));
						}).join('  •  ');
						benchmarkResultsBox.textContent = rec.length
							? _t('🏆 Top 2 aplicados (%s) — %s').replace('%s', rec.join(' + ')).replace('%s', summary)
							: _t('Nenhum servidor respondeu ao teste DNS. %s').replace('%s', summary);
					}).catch(function(e) {
						benchmarkResultsBox.textContent = _t('Erro no benchmark DNS: %s').replace('%s', _t(e.message));
					}).finally(function() {
						btn.disabled = false;
						btn.textContent = _t('🚀 Auto-Escolher Melhor DNS');
					});
				}
			}, [_t('🚀 Auto-Escolher Melhor DNS')]);

			const testBtn = E('button', {
				class: 'ex-mini-button ex-dns-test-btn',
				type: 'button',
				style: 'padding: 8px 14px; font-weight: 750;',
				click: function(ev) {
					const btn = ev.currentTarget;
					btn.disabled = true;
					btn.textContent = _t('Testando latências…');
					const validIps = [];
					ipInputs.forEach(function(inp, idx) {
						const ip = inp.value.trim();
						if (!ip) {
							latBadges[idx].textContent = _t('Vazio');
							latBadges[idx].className = 'ex-pill offline';
							return;
						}
						if (ip.indexOf('/') !== -1 || ip.indexOf('127.') === 0 || ip.indexOf('0.0.0.0') === 0 || ip.indexOf('::1') === 0) {
							latBadges[idx].textContent = _t('Inválido');
							latBadges[idx].className = 'ex-pill offline';
							return;
						}
						latBadges[idx].textContent = _t('Medindo…');
						latBadges[idx].className = 'ex-pill standby';
						validIps.push(ip);
					});
					if (!validIps.length) {
						btn.disabled = false;
						btn.textContent = _t('🧪 Testar Latência dos Servidores');
						return Promise.resolve();
					}
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['dns-turbo-benchmark'].concat(validIps)).then(function(res) {
						let data = {};
						try { data = JSON.parse(res.stdout || '{}'); } catch(e) { data = {}; }
						const byIp = {};
						(Array.isArray(data.results) ? data.results : []).forEach(function(item) {
							if (item && item.ip) byIp[item.ip] = item;
						});
						ipInputs.forEach(function(inp, idx) {
							const ip = inp.value.trim();
							if (!ip || !byIp[ip]) return;
							const item = byIp[ip];
							if (item.ok && item.ms !== null && item.ms !== undefined) {
								latBadges[idx].textContent = item.ms + ' ms';
								latBadges[idx].className = item.ms <= 25 ? 'ex-pill online' : 'ex-pill standby';
							} else {
								latBadges[idx].textContent = _t('Falha');
								latBadges[idx].className = 'ex-pill offline';
							}
						});
					}).catch(function() {
						ipInputs.forEach(function(inp, idx) {
							if (inp.value.trim()) {
								latBadges[idx].textContent = _t('Falha');
								latBadges[idx].className = 'ex-pill offline';
							}
						});
					}).finally(function() {
						btn.disabled = false;
						btn.textContent = _t('🧪 Testar Latência dos Servidores');
					});
				}
			}, [_t('🧪 Testar Latência dos Servidores')]);

			const formGrid = E('div', { class: 'ex-grid ex-grid-2', style: 'gap: 12px; margin-top: 10px;' }, [
				E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [ E('span', {}, [_t('DNS 1 (Principal):')]), latBadges[0] ]),
					ipInputs[0]
				]),
				E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [ E('span', {}, [_t('DNS 2 (Secundário):')]), latBadges[1] ]),
					ipInputs[1]
				])
			]);

			const toggleDohAction = function(enableVal, ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = enableVal === '1'
					? (status.doh_installed ? _t('Ativando Dual-DoH…') : _t('Instalando e ativando Dual-DoH…'))
					: _t('Desativando Dual-DoH…');
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['dns-turbo-doh', enableVal]).then(function(r) {
					if (!r || r.code !== 0) throw new Error((r && r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao alternar Dual-DoH'));
					let resData = null;
					try { resData = JSON.parse(r.stdout || '{}'); } catch(e) {}
					if (enableVal === '1' && resData && resData.doh_active === false) {
						throw new Error(_t('O serviço https-dns-proxy não ficou ativo nas portas 5053/5054. DoH mantido desativado para proteger a navegação.'));
					}
					ui.addNotification(null, E('p', {}, [
						enableVal === '1'
							? _t('🔒 Transporte Criptografado Dual-DoH (127.0.0.1:5053 & :5054) instalado e ativado com sucesso!')
							: _t('⚡ Dual-DoH desativado. DNS operando em disparo UDP/TCP paralelo direto.')
					]));
					return self.openDnsTurboModal();
				}).catch(function(e) {
					btn.disabled = false;
					btn.textContent = enableVal === '1' ? (status.doh_installed ? _t('🔒 Ativar Dual-DoH Agora') : _t('🔒 Instalar e Ativar Dual-DoH')) : _t('Desativar DoH');
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				});
			};

			const canToggleDoh = !hasDnsBlocker || /cloud/i.test(blockerName);
			const dohBanner = status.doh_active ? E('div', {
				class: 'alert-message success',
				style: 'margin-bottom: 12px; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 12px; border-radius: 8px; line-height: 1.45;'
			}, [
				E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
					E('strong', { style: 'display: block; margin-bottom: 4px;' }, [_t('🔒 Dual-DoH Criptografado Ativo (https-dns-proxy HTTP/2 RFC 8484)')]),
					E('span', { style: 'font-size: 0.83rem;' }, [
						_t('Suas consultas DNS estão saindo 100% criptografadas em TLS 1.3 com conexões HTTP/2 persistentes (127.0.0.1:5053 & :5054) e blindagem UCI ativa (dnsmasq_config_update="-").')
					])
				]),
				E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-neutral',
					style: 'flex: 0 0 auto; white-space: nowrap;',
					click: function(ev) { return toggleDohAction('0', ev); }
				}, [_t('Desativar DoH')])
			]) : (canToggleDoh ? E('div', {
				class: 'alert-message info',
				style: 'margin-bottom: 12px; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 12px; border-radius: 8px; line-height: 1.45;'
			}, [
				E('div', { style: 'flex: 1 1 auto; min-width: 0; font-size: 0.82rem;' }, [
					E('strong', {}, [status.doh_installed ? _t('⚡ Modo DNS Paralelo UDP/TCP Direto (Dual-DoH Instalado): ') : _t('⚡ Modo DNS Paralelo UDP/TCP Direto: ')]),
					status.doh_installed
						? _t('O pacote https-dns-proxy já está instalado. Clique ao lado para ativar o túnel criptografado Dual-DoH (127.0.0.1:5053 & :5054).')
						: _t('Disparo simultâneo de 0ms via dnsmasq. Clique ao lado para baixar e ativar automaticamente o túnel criptografado Dual-DoH (https-dns-proxy HTTP/2 TLS 1.3).')
				]),
				E('button', {
					type: 'button',
					class: 'btn cbi-button cbi-button-positive',
					style: 'flex: 0 0 auto; white-space: nowrap;',
					click: function(ev) { return toggleDohAction('1', ev); }
				}, [status.doh_installed ? _t('🔒 Ativar Dual-DoH Agora') : _t('🔒 Instalar e Ativar Dual-DoH')])
			]) : '');

			const content = [
				dohBanner,
				hasDnsBlocker ? E('div', { class: 'alert-message warning', style: 'margin-bottom: 12px; display: flex; align-items: flex-start; gap: 10px; padding: 12px; border-radius: 6px;' }, [
					E('span', { style: 'font-size: 1.3rem;' }, ['🛡️']),
					E('div', {}, [
						E('strong', {}, [_t('Bloqueador de DNS Detectado (%s)').replace('%s', blockerName)]),
						E('p', { style: 'margin: 4px 0 0 0; font-size: 0.83rem; line-height: 1.4;' }, [
							_t('O modo All-Servers (Consulta Paralela) foi bloqueado automaticamente para a sua proteção. Se ele ficasse ligado, o roteador enviaria as consultas para servidores externos simultaneamente, vazando e anulando o bloqueio de anúncios e rastreadores.')
						])
					])
				]) : '',
				E('div', { class: 'ex-device-config-block' }, [
					E('div', { style: 'display: flex; align-items: center; justify-content: space-between; gap: 12px;' }, [
						E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
							E('strong', {}, [_t('Consulta Paralela All-Servers (0ms)')]),
							E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Dispara para todos os servidores ao mesmo tempo. O primeiro que responder entrega a página sem esperar filas.')]),
							hasDnsBlocker ? E('small', { style: 'display: block; margin-top: 4px; color: #f59e0b; font-weight: 600;' }, [_t('🔒 Desativado para proteger o %s (All-Servers anularia o bloqueio de anúncios).').replace('%s', blockerName)]) : ''
						]),
						E('label', { class: 'ex-switch', style: 'flex: 0 0 auto;' + (hasDnsBlocker ? ' opacity: 0.5; cursor: not-allowed;' : '') }, [
							allserversToggle,
							E('span', { class: 'ex-switch-slider' })
						])
					])
				]),
				E('div', { class: 'ex-device-config-block' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; margin-bottom: 6px;' }, [
						E('div', { style: 'flex: 1 1 auto; min-width: 0;' }, [
							E('strong', {}, [_t('Tamanho do Cache DNS na Memória RAM (0ms)')]),
							E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Guarda domínios na memória do roteador. Sites acessados respondem instantaneamente sem consultar a internet.')])
						]),
						E('span', { class: 'ex-perf-badge badge-blue', style: 'font-weight: 700;' }, [memBadgeText])
					]),
					cacheSelect,
					customCacheWrapper,
					quickApplyRecBtn,
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 6px;' }, [_t('O OpenWrt vem de fábrica com apenas 150 domínios. Em seu hardware, 10.000 domínios consomem menos de 2 MB de RAM e deixam a navegação em 0ms.')])
				]),
				E('div', { class: 'ex-device-config-block' }, [
					E('strong', {}, [_t('Predefinições Rápidas')]),
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Selecione uma combinação pronta ou digite seus próprios IPs:')]),
					E('div', { class: 'ex-priority-button-grid', style: 'margin-top: 8px; gap: 8px;' }, presetBtns)
				]),
				E('div', { class: 'ex-device-config-block' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; margin-bottom: 6px;' }, [
						E('strong', {}, [_t('Servidores DNS')]),
						E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px;' }, [ benchmarkBtn, testBtn ])
					]),
					benchmarkResultsBox,
					formGrid,
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 8px;' }, [_t('Recomendado: 2 provedores distintos (evita rajadas duplicadas no All-Servers). Campos vazios serão desconsiderados.')])
				]),
				E('div', { class: 'right' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]),
					' ',
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						click: function(ev) {
							const btn = ev.currentTarget;
							btn.disabled = true;
							btn.textContent = _t('Salvando…');
							const cleanIp = function(v) {
								v = (v || '').trim();
								if (!v || v.indexOf('/') !== -1 || v.indexOf('127.') === 0 || v.indexOf('0.0.0.0') === 0 || v.indexOf('::1') === 0) return '';
								return v;
							};
							const s1 = cleanIp(ipInputs[0].value);
							const s2 = cleanIp(ipInputs[1].value);
							const alls = hasDnsBlocker ? (status.allservers ? '1' : '0') : (allserversToggle.checked ? '1' : '0');
							const selectedCache = cacheSelect.value === 'custom' ? (parseInt(customCacheInput.value, 10) || 150) : (parseInt(cacheSelect.value, 10) || 10000);
							const args = ['dns-turbo-save', alls, s1, s2, '', '', '0', String(selectedCache)];
							return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
								if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar DNS'));
								ui.hideModal();
								ui.addNotification(null, E('p', {}, [_t('Configurações de DNS Turbo salvas e aplicadas com sucesso!')]));
								return self.fetchData().then(L.bind(self.update, self));
							}).catch(function(e) {
								btn.disabled = false;
								btn.textContent = _t('Salvar configurações');
								ui.addNotification(null, E('p', {}, [e.message]), 'danger');
							});
						}
					}, [_t('Salvar configurações')])
				])
			];

			ui.showModal(_t('⚡ Configurar DNS Turbo Paralelo'), content);
		}).catch(function(e) {
			ui.showModal(_t('Configurar DNS Turbo'), [ E('p', { class: 'alert-message warning' }, [ e.message ]), E('div', { class: 'right' }, [ E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')]) ]) ]);
		});
	},
	openNetworkCapacityModal: function() {
		const self = this;
		const closeModal = function() { ui.hideModal(); };
		ui.showModal(_t('Carregando Capacidade da Rede…'), [ E('p', {}, [_t('Consultando limites de conexões e buffers…')]) ]);
		fs.exec('/usr/sbin/equipe-dashboard-control', ['network-capacity-status']).then(function(r) {
			let status = { conntrack_max: 131072, conntrack_count: 0, dns_forward_max: 2000, cachesize: 10000, dhcp_leasetime: '2h', mem_total_mb: 1024 };
			try { status = JSON.parse(r.stdout || '{}'); } catch(e){}

			const capMemMb = Number(status.mem_total_mb || 0);
			const isLow128 = capMemMb > 0 && capMemMb <= 192;
			const isMid256 = capMemMb > 192 && capMemMb <= 384;
			const maxCtCap = isLow128 ? 32768 : (isMid256 ? 65536 : 262144);
			const maxCacheCap = isLow128 ? 1500 : (isMid256 ? 5000 : 20000);
			const defaultCt = isLow128 ? 16384 : (isMid256 ? 32768 : 131072);
			const ramClassLabel = capMemMb >= 700 ? _t('CLASSE 1 GB') : (capMemMb >= 380 ? _t('CLASSE 512 MB') : (capMemMb > 192 ? _t('CLASSE 256 MB') : _t('CLASSE 128 MB')));

			const ctInput = E('input', { class: 'cbi-input-text', type: 'number', value: Math.min(Number(status.conntrack_max || defaultCt), maxCtCap), min: 4096, max: maxCtCap, step: 4096, style: 'width: 100%; box-sizing: border-box;' });
			const fwdInput = E('input', { class: 'cbi-input-text', type: 'number', value: status.dns_forward_max || (isLow128 ? 500 : 2000), min: 150, max: 10000, step: 100, style: 'width: 100%; box-sizing: border-box;' });

			let capRecCache = 10000;
			if (isLow128) capRecCache = 1000;
			else if (isMid256) capRecCache = 2500;
			else if (capMemMb >= 385 && capMemMb < 700) capRecCache = 5000;
			else capRecCache = 10000;

			const capCurCache = Math.min(Number(status.cachesize || capRecCache), maxCacheCap);
			const capPresets = [10000, 5000, 2500, 1000, 150].filter(function(v) { return v <= maxCacheCap; });
			const capIsKnown = capPresets.indexOf(capCurCache) !== -1;

			const capCacheOptions = [];
			if (maxCacheCap >= 10000) capCacheOptions.push(E('option', { value: '10000' }, [_t('🚀 10.000 domínios (~1,5 MB RAM)') + (capRecCache === 10000 ? ' ' + _t('⭐ (Recomendado)') : '')]));
			if (maxCacheCap >= 5000) capCacheOptions.push(E('option', { value: '5000' }, [_t('⚡ 5.000 domínios (~800 KB RAM)') + (capRecCache === 5000 ? ' ' + _t('⭐ (Recomendado)') : '')]));
			if (maxCacheCap >= 2500) capCacheOptions.push(E('option', { value: '2500' }, [_t('🔹 2.500 domínios (~400 KB RAM)') + (capRecCache === 2500 ? ' ' + _t('⭐ (Recomendado)') : '')]));
			if (maxCacheCap >= 1000) capCacheOptions.push(E('option', { value: '1000' }, [_t('🔸 1.000 domínios (~160 KB RAM)') + (capRecCache === 1000 ? ' ' + _t('⭐ (Recomendado)') : '')]));
			capCacheOptions.push(E('option', { value: '150' }, [_t('🐢 150 domínios (Padrão OpenWrt)') + (capRecCache === 150 ? ' ' + _t('⭐ (Recomendado)') : '')]));
			capCacheOptions.push(E('option', { value: 'custom' }, [_t('✏️ Personalizado (Digitar valor)')]));

			const capCacheSelect = E('select', {
				class: 'cbi-input-select',
				style: 'width: 100%; box-sizing: border-box; font-size: 0.88rem; padding: 6px 10px; font-weight: 550;'
			}, capCacheOptions);

			if (capIsKnown) {
				capCacheSelect.value = String(capCurCache);
			} else {
				capCacheSelect.value = 'custom';
			}

			const cacheInput = E('input', {
				class: 'cbi-input-text',
				type: 'number',
				value: capCurCache,
				min: 150,
				max: maxCacheCap,
				step: 100,
				style: 'width: 100%; box-sizing: border-box;' + (capIsKnown ? ' display: none;' : ' margin-top: 6px;')
			});

			capCacheSelect.addEventListener('change', function() {
				if (capCacheSelect.value === 'custom') {
					cacheInput.style.display = 'block';
				} else {
					cacheInput.style.display = 'none';
					cacheInput.value = capCacheSelect.value;
				}
			});

			const leaseSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; box-sizing: border-box;' }, [
				E('option', { value: '1h', selected: status.dhcp_leasetime === '1h' }, [_t('1 hora (Alta Rotatividade / Eventos / 250+ clientes)')]),
				E('option', { value: '2h', selected: status.dhcp_leasetime === '2h' || (!['1h','6h','12h','24h'].includes(status.dhcp_leasetime)) }, [_t('2 horas (Recomendado para Escritórios / Comércio)')]),
				E('option', { value: '6h', selected: status.dhcp_leasetime === '6h' }, [_t('6 horas (Misto)')]),
				E('option', { value: '12h', selected: status.dhcp_leasetime === '12h' }, [_t('12 horas (Padrão Residencial - pouca rotatividade)')]),
				E('option', { value: '24h', selected: status.dhcp_leasetime === '24h' }, [_t('24 horas (Apenas redes estáticas com poucos aparelhos)')])
			]);

			const timeoutSelect = E('select', { class: 'cbi-input-select', style: 'width: 100%; box-sizing: border-box;' }, [
				E('option', { value: '1800', selected: Number(status.conntrack_tcp_timeout) === 1800 }, [_t('30 minutos (Modo Eventos / Alta Rotatividade)')]),
				E('option', { value: '3600', selected: Number(status.conntrack_tcp_timeout) === 3600 }, [_t('1 hora (Equilibrado para Escritórios / 100-250 usuários)')]),
				E('option', { value: '7200', selected: Number(status.conntrack_tcp_timeout) === 7200 }, [_t('2 horas (Seguro para Redes Médias)')]),
				E('option', { value: '432000', selected: Number(status.conntrack_tcp_timeout) > 7200 || !status.conntrack_tcp_timeout }, [_t('5 dias (Padrão Linux / Residencial - sem descarte precoce)')])
			]);

			const applyPreset = function(ct, fwd, cache, lease, timeout) {
				ctInput.value = ct;
				fwdInput.value = fwd;
				cacheInput.value = cache;
				if (capPresets.indexOf(Number(cache)) !== -1) {
					capCacheSelect.value = String(cache);
					cacheInput.style.display = 'none';
				} else {
					capCacheSelect.value = 'custom';
					cacheInput.style.display = 'block';
				}
				leaseSelect.value = lease;
				if (timeout) timeoutSelect.value = timeout;
			};

			const presetBtns = [];
			if (isLow128) {
				presetBtns.push(E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(16384, 500, 1000, '12h', '432000'); }
				}, [_t('🏠 Compacto Seguro (128 MB RAM)')]));
				presetBtns.push(E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(32768, 800, 1500, '2h', '3600'); }
				}, [_t('⚡ Teto Seguro 128 MB (32.768 conexões)')]));
			} else {
				if (maxCtCap >= 131072) {
					presetBtns.push(E('button', {
						type: 'button',
						class: 'ex-priority-option-btn',
						style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
						click: function(){ applyPreset(131072, 2000, 10000, '2h', '3600'); }
					}, [_t('🏢 Alta Densidade (250+ disp / 512MB-1GB)')]));
				}
				if (maxCtCap >= 262144) {
					presetBtns.push(E('button', {
						type: 'button',
						class: 'ex-priority-option-btn',
						style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
						click: function(){ applyPreset(262144, 3000, 20000, '1h', '1800'); }
					}, [_t('🚀 Extremo / Eventos (500+ disp / 1GB RAM)')]));
				}
				presetBtns.push(E('button', {
					type: 'button',
					class: 'ex-priority-option-btn',
					style: 'padding: 9px 10px; font-size: 0.82rem; font-weight: 600; text-align: center; white-space: normal; height: auto; min-height: 42px; display: flex; align-items: center; justify-content: center;',
					click: function(){ applyPreset(Math.min(65536, maxCtCap), 1000, Math.min(5000, maxCacheCap), '12h', '432000'); }
				}, [_t('🏠 Residencial (até 50 disp / 256MB-512MB)')]));
			}

			const content = [
				E('div', { class: 'ex-device-config-block', style: 'background: rgba(59,130,246,0.06); border: 1px solid rgba(59,130,246,0.25); border-radius: 8px; padding: 12px; margin-bottom: 12px;' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
						E('div', {}, [
							E('strong', { style: 'color: #3b82f6; font-size: 0.95rem;' }, [_t('Hardware Detectado: %s MB RAM').replace('%s', status.mem_total_mb || 1024)]),
							E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [
								_t('Conexões NAT ativas no momento: '),
								E('span', { style: 'font-weight: 700; color: #10b981;' }, [String(status.conntrack_count || 0)]),
								' / ' + (status.conntrack_max || 131072)
							])
						]),
						E('span', { class: 'ex-perf-badge badge-green' }, [ramClassLabel])
					])
				]),

				E('div', { class: 'ex-device-config-block' }, [
					E('strong', {}, [_t('Predefinições Rápidas por Cenário')]),
					E('small', { class: 'ex-muted', style: 'display: block; margin-top: 2px;' }, [_t('Clique em um perfil para pré-preencher os limites recomendados:')]),
					E('div', { class: 'ex-priority-button-grid', style: 'margin-top: 8px; gap: 8px;' }, presetBtns)
				]),

				E('div', { class: 'ex-device-config-block' }, [
					E('strong', {}, [_t('Parâmetros Personalizados (Ajuste Manual)')]),
					E('div', { class: 'ex-grid ex-grid-2', style: 'gap: 12px; margin-top: 10px;' }, [
						E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
							E('span', {}, [_t('Tabela Conntrack NAT (Máx Conexões):')]),
							ctInput,
							E('small', { class: 'ex-muted' }, [_t('Padrão 512M/1G: 131.072 (evita queda em torrent/p2p)')])
						]),
						E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
							E('span', {}, [_t('Tempo de Expiração TCP (Inatividade):')]),
							timeoutSelect,
							E('small', { class: 'ex-muted' }, [_t('Só conta em silêncio total; downloads/uploads ativos nunca caem')])
						]),
						E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
							E('span', {}, [_t('Rajada de Consultas DNS (dns_forward_max):')]),
							fwdInput,
							E('small', { class: 'ex-muted' }, [_t('Padrão 512M/1G: 2.000 consultas simultâneas no boot')])
						]),
						E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600;' }, [
							E('span', {}, [_t('Tamanho do Cache DNS na Memória:')]),
							capCacheSelect,
							cacheInput,
							E('small', { class: 'ex-muted' }, [_t('Mantém consultas resolvidas em 0ms sem reconsultar a internet')])
						]),
						E('label', { style: 'display: flex; flex-direction: column; gap: 4px; font-weight: 600; grid-column: 1 / -1;' }, [
							E('span', {}, [_t('Tempo de Concessão DHCP (leasetime):')]),
							leaseSelect,
							E('small', { class: 'ex-muted' }, [_t('Tempo de retenção de IP antes de reciclar o pool de IPs locais')])
						])
					])
				]),

				E('div', { class: 'alert-message info', style: 'margin-top: 12px; display: flex; align-items: flex-start; gap: 10px; padding: 12px; border-radius: 6px;' }, [
					E('span', { style: 'font-size: 1.3rem;' }, ['💡']),
					E('div', {}, [
						E('strong', {}, [_t('Quando aumentar esses limites?')]),
						E('ul', { style: 'margin: 6px 0 0 16px; padding: 0; font-size: 0.83rem; line-height: 1.5;' }, [
							E('li', {}, [_t('Redes com mais de 50 a 254 dispositivos ativos (comércio, clínicas, eventos, escolas).')]),
							E('li', {}, [_t('Após quedas de energia, quando dezenas de smart TVs, assistentes e celulares ligam no mesmo segundo.')]),
							E('li', {}, [_t('Uso intenso de P2P / Torrents ou gamers, que abrem centenas de portas de conexão ao mesmo tempo.')]),
							E('li', {}, [_t('Dispositivos móveis com MAC randômico (Android/iOS) que trocam de endereço e esgotam o pool DHCP rapidamente.')])
						])
					])
				]),

				E('div', { class: 'right', style: 'margin-top: 16px;' }, [
					E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Cancelar')]),
					' ',
					E('button', {
						class: 'btn cbi-button cbi-button-positive',
						click: function(ev) {
							const btn = ev.currentTarget;
							const ctNum = parseInt(ctInput.value.trim(), 10) || defaultCt;
							const fwdNum = parseInt(fwdInput.value.trim(), 10) || 2000;
							const rawCache = capCacheSelect.value === 'custom' ? (parseInt(cacheInput.value.trim(), 10) || 150) : parseInt(capCacheSelect.value, 10);
							const leaseVal = (leaseSelect.value || '2h').trim();
							if (!/^([1-9][0-9]*[mhd]|infinite)$/.test(leaseVal)) {
								ui.addNotification(null, E('p', {}, [_t('Tempo de concessão DHCP inválido.')]), 'danger');
								return;
							}
							if (ctNum > maxCtCap || rawCache > maxCacheCap) {
								ui.addNotification(null, E('p', {}, [_t('Os valores excedem o teto seguro de RAM para este hardware (máx. Conntrack: %s, máx. Cache DNS: %s).').replace('%s', maxCtCap).replace('%s', maxCacheCap)]), 'warning');
								ctInput.value = String(Math.min(ctNum, maxCtCap));
								cacheInput.value = String(Math.min(rawCache, maxCacheCap));
								return;
							}
							btn.disabled = true;
							btn.textContent = _t('Aplicando…');
							const ctVal = String(Math.max(4096, Math.min(ctNum, maxCtCap)));
							const fwdVal = String(Math.max(150, Math.min(fwdNum, 10000)));
							const cacheVal = String(Math.max(150, Math.min(rawCache, maxCacheCap)));
							const timeoutVal = timeoutSelect.value || '432000';
							const args = ['network-capacity-save', ctVal, fwdVal, cacheVal, leaseVal, timeoutVal];
							return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
								if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao salvar limites'));
								ui.hideModal();
								ui.addNotification(null, E('p', {}, [_t('Limites de capacidade aplicados e persistidos com sucesso!')]));
								return self.fetchData().then(L.bind(self.update, self));
							}).catch(function(e) {
								btn.disabled = false;
								btn.textContent = _t('Salvar Limites');
								ui.addNotification(null, E('p', {}, [e.message]), 'danger');
							});
						}
					}, [_t('Salvar Limites')])
				])
			];

			ui.showModal(_t('🌐 Dimensionamento de Rede & Conexões (%s)').replace('%s', ramClassLabel), content);
		}).catch(function(e) {
			ui.showModal(_t('Dimensionamento de Rede'), [ E('p', { class: 'alert-message warning' }, [ e.message ]), E('div', { class: 'right' }, [ E('button', { class: 'btn cbi-button cbi-button-neutral', click: closeModal }, [_t('Fechar')]) ]) ]);
		});
	},
	systemPerfCard: function(data) {
		const self = this;
		this.perfState = Object.assign({
			conntrack_recycle: false,
			ram_autopurge: false,
			speedify_encryption: true,
			speedify_installed: false,
			speedify_log_cap: false,
			nlbwmon_lite: false,
			dns_allservers: false,
			ram_trim_interval: '0',
			dns_servers: '1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4'
		}, data.perfStatus || {});

		const irqbalance = this.feature('irqbalance') || {};
		const zramFeat = this.feature('zram') || {};
		const upnpFeat = this.feature('upnp') || {};
		const hwInfo = data.hardwareInfo || {};
		const cpuInfo = hwInfo.cpu || {};
		const cpuCores = cpuInfo.cores || 1;
		const memTotalMb = (hwInfo.memory && hwInfo.memory.total_mb) || 128;
		const isOpkg = !!(hwInfo.target && (hwInfo.target.indexOf('ar71xx') >= 0 || hwInfo.target.indexOf('ath79') >= 0));
		const hasSpeedify = !!this.perfState.speedify_installed;

		const conntrackCount = this.perfState.conntrack_count || 0;
		const conntrackMax = this.perfState.conntrack_max || 16384;
		const conntrackPercent = conntrackMax > 0 ? Math.min(100, Math.round((conntrackCount / conntrackMax) * 100)) : 0;

		const isBridgeAp = isSatelliteOrAp(data || this.currentData || this.capabilities) || (typeof isHubMode === 'function' && isHubMode(data || this.currentData || this.capabilities));

		const countActive = function() {
			let c = 0;
			if (!isBridgeAp && self.perfState.conntrack_recycle) c++;
			if (self.perfState.ram_autopurge) c++;
			if (!isBridgeAp && hasSpeedify && !self.perfState.speedify_encryption) c++;
			if (!isBridgeAp && hasSpeedify && self.perfState.speedify_log_cap) c++;
			if (!isBridgeAp && self.perfState.nlbwmon_lite) c++;
			const isNativeIrq = !!irqbalance.native_hw || (!irqbalance.installable && irqbalance.reason && /nativamente|desnecess[aá]rio|natively|unnecessary|innecesario/i.test(irqbalance.reason));
			if ((cpuCores > 1 && irqbalance.installed && irqbalance.active) || isNativeIrq) c++;
			if (!isBridgeAp && self.perfState.dns_allservers) c++;
			if (self.perfState.igmp_snooping) c++;
			if (zramFeat.installed && zramFeat.active) c++;
			if (!isBridgeAp && upnpFeat.installed && upnpFeat.active) c++;
			return c;
		};

		const updateBadges = function() {
			const c = countActive();
			const badgeEl = document.getElementById('ex-perf-active-badge');
			const subEl = document.getElementById('ex-perf-summary-sub');
			if (badgeEl) {
				badgeEl.textContent = c > 0 ? (c === 1 ? _t('%s ATIVA').replace('%s', c) : _t('%s ATIVAS').replace('%s', c)) : _t('PADRÃO');
				badgeEl.className = 'ex-pill ' + (c > 0 ? 'online' : 'standby');
			}
			if (subEl) {
				subEl.textContent = c > 0 ? (c === 1 ? _t('%s otimização ativa • toque para configurar').replace('%s', c) : _t('%s otimizações ativas • toque para configurar').replace('%s', c)) : _t('Controles de estabilidade e memória para eventos • toque para configurar');
			}
		};

		const purgeRamBtn = E('button', {
			class: 'ex-mini-button ex-perf-purge-btn',
			type: 'button',
			style: 'padding: 9px 16px; font-size: 0.85rem; font-weight: 750;',
			title: _t('Libera caches de memória RAM e arquivos temporários órfãos em /tmp'),
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('Limpando memória…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['system-memory-purge'])
					.then(checkControlResult)
					.then(function(r) {
						ui.addNotification(null, E('p', {}, [_t('Memória RAM reciclada e buffers temporários limpos com sucesso!')]));
					}).catch(function(e) {
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					}).finally(function() {
						btn.disabled = false;
						btn.textContent = _t('🧹 Liberar Memória RAM Agora');
					});
			}
		}, [_t('🧹 Liberar Memória RAM Agora')]);

		const purgeStorageBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 9px 16px; font-size: 0.85rem; font-weight: 750;',
			title: _t('Compacta bibliotecas pesadas em RAM, limpa caches e remove redundâncias na partição Flash'),
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('Otimizando…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['system-storage-purge'])
					.then(checkControlResult)
					.then(function(r) {
						let info = {};
						try { info = JSON.parse(r.stdout || '{}'); } catch(e){}
						const freeMb = info.overlay_free_kb ? (info.overlay_free_kb / 1024).toFixed(1) : null;
						ui.addNotification(null, E('p', {}, [freeMb ? _t('Armazenamento interno otimizado com sucesso! (%s MB livres na Flash)').replace('%s', freeMb) : _t('Armazenamento interno otimizado com sucesso!')]));
					}).catch(function(e) {
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					}).finally(function() {
						btn.disabled = false;
						btn.textContent = _t('💾 Otimizar Espaço Flash');
					});
			}
		}, [_t('💾 Otimizar Espaço Flash')]);

		const autoTunePerfBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 9px 16px; font-size: 0.85rem; font-weight: 750;',
			title: _t('Ajusta automaticamente Offload, IRQ Balance, buffers TCP e Conntrack para o silício deste roteador'),
			click: function(ev) {
				const btn = ev.currentTarget;
				btn.disabled = true;
				btn.textContent = _t('Calibrando…');
				fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-auto-tune'])
					.then(checkControlResult)
					.then(function(r) {
					let info = {};
					try { info = JSON.parse(r.stdout || '{}'); } catch(e){}
					let svcsText = '';
					if (info.services_detected && info.services_detected.length > 0) {
						svcsText = ' • ' + _t('Serviços: %s').replace('%s', info.services_detected.join(', '));
					}
					ui.addNotification(null, E('p', {}, [
						_t('Hardware otimizado com sucesso! Perfil: %s').replace('%s', (info.tuning_profile || info.silicon_name) ? _t(info.tuning_profile || info.silicon_name) : _t('Personalizado')) +
						(info.offload_reason ? ' (' + _t(info.offload_reason) + ')' : '') +
						svcsText
					]));
					self.triggerImmediateRefresh(_t('Hardware calibrado com sucesso!'), 'info', false);
				}).catch(function(e) {
					ui.addNotification(null, E('p', {}, [e.message]), 'danger');
				}).finally(function() {
					btn.disabled = false;
					btn.textContent = _t('⚡ Calibrar por Hardware');
				});
			}
		}, [_t('⚡ Calibrar por Hardware')]);

		const savePerf = function(key, val, inputEl, pillEl, opts) {
			const isNegated = !!(opts && opts.isNegated);
			const prevVal = (opts && Object.prototype.hasOwnProperty.call(opts, 'prevVal')) ? opts.prevVal : self.perfState[key];
			self.perfState[key] = val;
			updateBadges();
			const args = [
				'system-perf-save',
				self.perfState.conntrack_recycle ? '1' : '0',
				self.perfState.ram_autopurge ? '1' : '0',
				self.perfState.speedify_encryption ? '1' : '0',
				self.perfState.speedify_log_cap ? '1' : '0',
				self.perfState.nlbwmon_lite ? '1' : '0',
				self.perfState.dns_allservers ? '1' : '0',
				'0',
				'0',
				self.perfState.igmp_snooping ? '1' : '0'
			];
			console.log('[PERF_SAVE] Iniciando:', key, '=', val, 'args:', args);
			return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(r) {
				console.log('[PERF_SAVE] Resposta r:', r);
				if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao salvar ajustes de desempenho'));
				ui.addNotification(null, E('p', {}, [_t('Ajuste de desempenho aplicado!')]));
			}).catch(function(e) {
				console.error('[PERF_SAVE] Erro no salvamento:', e);
				self.perfState[key] = prevVal;
				if (inputEl) {
					if (inputEl.type === 'checkbox') {
						inputEl.checked = isNegated ? !prevVal : !!prevVal;
					} else {
						inputEl.value = (prevVal !== undefined && prevVal !== null) ? String(prevVal) : '0';
					}
				}
				if (pillEl) {
					const restoredChecked = (inputEl && inputEl.type === 'checkbox') ? !!inputEl.checked : (isNegated ? !prevVal : !!prevVal);
					pillEl.textContent = restoredChecked ? _t('LIGADA') : _t('DESLIGADA');
				}
				updateBadges();
				ui.addNotification(null, E('p', {}, [(e && e.message) ? e.message : String(e)]), 'danger');
			});
		};

		const makePerfRow = function(icon, title, badgeText, badgeClass, desc, hwAdvice, isChecked, isEnabled, onChangeKey, isNegated, extraBtn) {
			const statePill = E('strong', {
				class: 'ex-device-switch-state',
				style: 'margin-right: 12px;'
			}, [isChecked ? _t('LIGADA') : _t('DESLIGADA')]);

			const toggleInput = E('input', {
				type: 'checkbox',
				'aria-label': title,
				change: function(ev) {
					const el = ev.currentTarget;
					const desired = !!el.checked;
					const finalVal = isNegated ? !desired : desired;
					statePill.textContent = desired ? _t('LIGADA') : _t('DESLIGADA');
					savePerf(onChangeKey, finalVal, el, statePill, { isNegated: !!isNegated });
				}
			});
			toggleInput.checked = !!isChecked;
			if (!isEnabled) toggleInput.disabled = true;

			const switchControl = E('div', {
				class: 'ex-device-switch-control',
				style: isEnabled ? 'cursor: pointer; user-select: none;' : 'opacity: 0.6;',
				click: function(ev) {
					console.log('[PERF_CLICK] Clicou no controle:', onChangeKey, 'isEnabled:', isEnabled, 'disabled:', toggleInput.disabled);
					ev.preventDefault();
					ev.stopPropagation();
					if (!isEnabled || toggleInput.disabled) return;
					toggleInput.checked = !toggleInput.checked;
					console.log('[PERF_CLICK] Novo valor de checked:', toggleInput.checked);
					toggleInput.dispatchEvent(new Event('change', { bubbles: true }));
				}
			}, [
				statePill,
				E('label', { class: 'ex-switch', style: 'pointer-events: none;' }, [
					toggleInput,
					E('span', { class: 'ex-switch-slider' })
				])
			]);

			const rightWrap = E('div', { class: 'ex-perf-item-actions', style: 'display: flex; align-items: center; gap: 10px;' }, [
				extraBtn || '',
				switchControl
			]);

			return E('div', { class: 'ex-perf-item' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, [icon]),
						E('strong', {}, [title]),
						badgeText ? E('span', { class: 'ex-perf-badge ' + badgeClass }, [badgeText]) : ''
					]),
					E('p', { class: 'ex-perf-desc' }, [desc]),
					hwAdvice ? E('small', { class: 'ex-perf-hw-advice' }, ['💡 ' + hwAdvice]) : ''
				]),
				rightWrap
			]);
		};

		const isNativeIrq = !!irqbalance.native_hw || (!irqbalance.installable && irqbalance.reason && /nativamente|desnecess[aá]rio|natively|unnecessary|innecesario/i.test(irqbalance.reason));
		let irqControl;
		let irqBadge = _t('DUAL-CORE / QUAD-CORE');
		let irqBadgeClass = 'badge-blue';
		let irqAdvice = (irqbalance.installed ? _t('Recomendado para processadores Dual-Core e Quad-Core (x86, Raspberry Pi, plataformas sem DMA steering).') : _t('Instale o pacote IRQ Balance na Central de Recursos para habilitar.'));
		
		if (cpuCores <= 1) {
			irqBadge = _t('SINGLE-CORE (1 NÚCLEO)');
			irqBadgeClass = 'badge-muted';
			irqAdvice = _t('Indisponível em CPUs de 1 núcleo (%s). O IRQ Balance requer processadores Multicore (Dual-Core ou Quad-Core) para distribuir tarefas.').replace('%s', hwInfo.model || 'Qualcomm QCA9558');
			irqControl = E('span', { class: 'ex-pill standby', style: 'padding: 6px 12px; font-weight: 700; cursor: default;' }, ['SINGLE-CORE']);
		} else if (isNativeIrq) {
			if (irqbalance.active) {
				irqBadge = _t('NATIVO (IRQ BALANCE ATIVO)');
				irqBadgeClass = 'badge-orange';
				irqAdvice = _t('Atenção: IRQ Balance em execução em hardware que já gerencia interrupções no silício. Recomendado desativar para evitar jitter e disputa de núcleos.');
				irqControl = E('button', {
					class: 'ex-mini-button',
					style: 'padding: 6px 12px; font-weight: 700;',
					click: function() {
						fs.exec('/usr/sbin/equipe-dashboard-control', ['irqbalance-toggle', '0']).then(function(r) {
							if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao desativar IRQ Balance'));
							self.triggerImmediateRefresh(_t('IRQ Balance desativado. Modo nativo por hardware restaurado!'), 'info', false);
						}).catch(function(e) {
							ui.addNotification(null, E('p', {}, [e.message]), 'danger');
						});
					}
				}, [_t('Desativar (Restaurar Nativo)')]);
			} else {
				irqBadge = _t('NATIVO POR HARDWARE');
				irqBadgeClass = 'badge-green';
				irqAdvice = irqbalance.reason ? _t(irqbalance.reason) : _t('Processamento multicore de rede e Wi-Fi já distribuído nativamente por anéis de DMA e interrupções dedicados no hardware.');
				irqControl = E('span', { class: 'ex-pill online', style: 'padding: 6px 12px; font-weight: 700; cursor: default; background: rgba(16, 185, 129, 0.15); color: #10b981; border: 1px solid rgba(16, 185, 129, 0.3);' }, [_t('NATIVO')]);
			}
		} else {
			const irqStatePill = E('strong', {
				class: 'ex-device-switch-state',
				style: 'margin-right: 12px;'
			}, [irqbalance.active ? _t('LIGADA') : _t('DESLIGADA')]);

			const irqInput = E('input', {
				type: 'checkbox',
				'aria-label': _t('Distribuição de Interrupções Multicore (IRQ Balance)'),
				change: function(ev) {
					const input = ev.currentTarget;
					const desired = !!input.checked;
					irqStatePill.textContent = desired ? _t('LIGADA') : _t('DESLIGADA');
					fs.exec('/usr/sbin/equipe-dashboard-control', ['irqbalance-toggle', desired ? '1' : '0']).then(function(r) {
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar IRQ Balance'));
						self.triggerImmediateRefresh(desired ? _t('IRQ Balance ativado com sucesso!') : _t('IRQ Balance desativado com sucesso!'), 'info', false);
					}).catch(function(e) {
						input.checked = !desired;
						irqStatePill.textContent = !desired ? _t('LIGADA') : _t('DESLIGADA');
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					});
				}
			});
			irqInput.checked = !!irqbalance.active;
			if (!irqbalance.installed) irqInput.disabled = true;

			irqControl = irqbalance.installed ? E('div', {
				class: 'ex-device-switch-control',
				style: 'cursor: pointer; user-select: none;',
				click: function(ev) {
					ev.preventDefault();
					ev.stopPropagation();
					if (!irqbalance.installed || irqInput.disabled) return;
					irqInput.checked = !irqInput.checked;
					irqInput.dispatchEvent(new Event('change', { bubbles: true }));
				}
			}, [
				irqStatePill,
				E('label', { class: 'ex-switch', style: 'pointer-events: none;' }, [
					irqInput,
					E('span', { class: 'ex-switch-slider' })
				])
			]) : E('button', { class: 'ex-mini-button', click: L.bind(this.installFeature, this, 'irqbalance') }, [_t('Instalar')]);
		}

		const irqRow = E('div', { class: 'ex-perf-item' }, [
			E('div', { class: 'ex-perf-item-content' }, [
				E('div', { class: 'ex-perf-item-head' }, [
					E('span', { class: 'ex-perf-icon' }, ['⚖️']),
					E('strong', {}, [_t('Distribuição de Interrupções Multicore (IRQ Balance)')]),
					E('span', { class: 'ex-perf-badge ' + irqBadgeClass }, [irqBadge])
				]),
				E('p', { class: 'ex-perf-desc' }, [_t('Equilibra o processamento dos pacotes Wi-Fi, Ethernet e placa de rede entre os núcleos da CPU.')]),
				E('small', { class: 'ex-perf-hw-advice' }, ['💡 ' + irqAdvice])
			]),
			irqControl
		]);

		const conntrackStateText = conntrackCount > 0 ? _t('%s conexões ativas no NAT • %s% da tabela').replace('%s', conntrackCount).replace('%s', conntrackPercent) : _t('Tabela de conexões NAT');

		const dnsTurboBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 8px 12px; font-size: 0.8rem; font-weight: 700;',
			title: _t('Escolha até 4 servidores DNS e teste a latência de cada um em tempo real'),
			click: function(ev) {
				ev.preventDefault();
				ev.stopPropagation();
				self.openDnsTurboModal();
			}
		}, [_t('⚙️ Servidores')]);

		const hasDnsBlocker = !!this.perfState.dns_blocker_active;
		const blockerName = this.perfState.dns_blocker_name || 'AdGuard Home';

		const capacityBtn = E('button', {
			class: 'ex-mini-button',
			type: 'button',
			style: 'padding: 8px 12px; font-size: 0.8rem; font-weight: 700;',
			title: _t('Ajuste os limites de conexões simultâneas, cache e rajada de DNS para roteadores fortes (512MB / 1GB)'),
			click: function(ev) {
				ev.preventDefault();
				ev.stopPropagation();
				self.openNetworkCapacityModal();
			}
		}, [_t('⚙️ Limites')]);

		const ramBadge = memTotalMb <= 150 ? _t('CRÍTICO PARA 128 MB RAM') : (memTotalMb <= 300 ? _t('RECOMENDADO PARA 256 MB') : _t('RECOMENDADO PARA 512 MB'));
		const ramAdvice = memTotalMb <= 150
			? _t('Essencial para o D-Link DGL-5500 (128 MB) para manter margem segura de RAM livre (> 60 MB) e evitar esgotamento de memória sob carga contínua.')
			: _t('Essencial para roteadores com 256MB ou 512MB de RAM (ex: Cudy WR3000) para evitar esgotamento em uso contínuo de várias horas.');

		const conntrackBadge = memTotalMb <= 150 ? _t('128 MB (PADRÃO 16K)') : '512MB / 1GB RAM';
		const conntrackAdvice = memTotalMb <= 150
			? _t('O DGL-5500 opera perfeitamente com a tabela padrão de 16.384 conexões (apenas %s% em uso). Conexões ampliadas (65k/131k) são exclusivas para roteadores com 512MB ou 1GB de RAM.').replace('%s', conntrackPercent)
			: _t('Padrão ativo em 1 hora (ideal para 100 a 250 clientes). Toque em “Limites” para dimensionar conexões NAT, rajada e pool DHCP.');

		const flashBadge = memTotalMb <= 150 ? _t('ROTEADORES <= 16MB (DGL-5500)') : _t('ROTEADORES <= 16MB');
		const flashDesc = _t('Compacta pacotes pesados para descompressão em RAM no boot, limpa caches do %s e remove redundâncias na partição Flash.').replace('%s', isOpkg ? 'OPKG' : 'APK');

		let zramRow = null;
		if (zramFeat.installed || zramFeat.installable) {
			let zramBadge = _t('LZ4 EXPANSÃO');
			let zramBadgeClass = 'badge-green';
			let zramAdvice = _t('Recomendado para expandir a memória útil e evitar travamentos sob tráfego pesado.');
			if (zramFeat.is_high_ram) {
				zramBadge = _t('DESNECESSÁRIO (RAM ABUNDANTE)');
				zramBadgeClass = 'badge-blue';
				zramAdvice = _t('Este roteador possui %s MB de RAM física e dispensa compressão. Para ativar, há trava de segurança de 5s.').replace('%s', zramFeat.mem_total_mb || '512+');
			} else if (zramFeat.is_low_end_mips) {
				zramBadge = _t('MODO PROTEGIDO (CPU 1-CORE)');
				zramBadgeClass = 'badge-yellow';
				zramAdvice = _t('Em processadores mononúcleo lentos (MIPS), a ZRAM opera limitada a 32 MB com swappiness reduzido (15) para poupar a CPU.');
			} else if (zramFeat.active) {
				zramBadge = zramFeat.zram_size_mb ? _t('%s MB ALOCADOS').replace('%s', zramFeat.zram_size_mb) : _t('LZ4 ATIVO');
				zramBadgeClass = 'badge-green';
			}

			const zramStatePill = E('strong', {
				class: 'ex-device-switch-state',
				style: 'margin-right: 12px;'
			}, [zramFeat.active ? (zramFeat.zram_size_mb ? (zramFeat.zram_size_mb + ' MB') : _t('LIGADA')) : _t('DESLIGADA')]);

			const zramInput = E('input', {
				type: 'checkbox',
				'aria-label': _t('Compressão de Memória RAM (ZRAM)'),
				change: function(ev) {
					const input = ev.currentTarget;
					const desired = !!input.checked;
					if (desired && zramFeat.is_high_ram) {
						input.checked = false;
						return self.showHighRamZramConfirmModal(zramFeat);
					}
					if (desired && zramFeat.is_low_end_mips) {
						input.checked = false;
						return self.showLowEndMipsZramConfirmModal(zramFeat);
					}
					input.disabled = true;
					zramStatePill.textContent = desired ? (zramFeat.zram_size_mb ? (zramFeat.zram_size_mb + ' MB') : _t('LIGADA')) : _t('DESLIGADA');
					fs.exec('/usr/sbin/equipe-dashboard-control', ['zram-toggle', desired ? '1' : '0']).then(function(r) {
						input.disabled = false;
						if (!r || r.code !== 0) throw new Error((r && r.stderr && r.stderr.trim()) ? _t(r.stderr.trim()) : _t('Falha ao alterar ZRAM'));
						zramFeat.active = desired;
						updateBadges();
						self.triggerImmediateRefresh(desired ? _t('Compressão de memória (ZRAM) ativada com sucesso!') : _t('Compressão de memória (ZRAM) desativada com sucesso.'), 'info', false);
					}).catch(function(e) {
						input.disabled = false;
						input.checked = !desired;
						zramStatePill.textContent = !desired ? (zramFeat.zram_size_mb ? (zramFeat.zram_size_mb + ' MB') : _t('LIGADA')) : _t('DESLIGADA');
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					});
				}
			});
			zramInput.checked = !!zramFeat.active;
			if (!zramFeat.installed) zramInput.disabled = true;

			const zramControl = zramFeat.installed ? E('div', {
				class: 'ex-device-switch-control',
				style: 'cursor: pointer; user-select: none;',
				click: function(ev) {
					ev.preventDefault();
					ev.stopPropagation();
					if (!zramFeat.installed || zramInput.disabled) return;
					zramInput.checked = !zramInput.checked;
					zramInput.dispatchEvent(new Event('change', { bubbles: true }));
				}
			}, [
				zramStatePill,
				E('label', { class: 'ex-switch', style: 'pointer-events: none;' }, [
					zramInput,
					E('span', { class: 'ex-switch-slider' })
				])
			]) : E('button', { class: 'ex-mini-button', click: L.bind(this.installFeature, this, 'zram') }, [_t('Instalar')]);

			zramRow = E('div', { class: 'ex-perf-item' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, ['🗜️']),
						E('strong', {}, [_t('Compressão de Memória RAM (ZRAM / LZ4)')]),
						E('span', { class: 'ex-perf-badge ' + zramBadgeClass }, [zramBadge])
					]),
					E('p', { class: 'ex-perf-desc' }, [
						_t('Cria um disco de memória comprimida em tempo real utilizando algoritmo LZ4 ultrarrápido, duplicando a capacidade efetiva da RAM sem gravar nem desgastar a memória Flash.')
					]),
					E('small', { class: 'ex-perf-hw-advice' }, ['💡 ' + zramAdvice])
				]),
				zramControl
			]);
		}

		let upnpRow = null;
		if (!isBridgeAp && (upnpFeat.installed || upnpFeat.installable)) {
			const upnpStatePill = E('strong', {
				class: 'ex-device-switch-state',
				style: 'margin-right: 12px;'
			}, [upnpFeat.active ? _t('LIGADA') : _t('DESLIGADA')]);

			const upnpInput = E('input', {
				type: 'checkbox',
				'aria-label': _t('Abertura Automática de Portas (UPnP / IGD)'),
				change: function(ev) {
					const input = ev.currentTarget;
					const desired = !!input.checked;
					upnpStatePill.textContent = desired ? _t('LIGADA') : _t('DESLIGADA');
					fs.exec('/usr/sbin/equipe-dashboard-control', ['upnp-toggle', desired ? '1' : '0']).then(function(r) {
						if (r.code) throw new Error(r.stderr ? _t(r.stderr) : _t('Falha ao alterar UPnP'));
						upnpFeat.active = desired;
						updateBadges();
						self.triggerImmediateRefresh(desired ? _t('UPnP ativado. Atenção: portas podem ser abertas na WAN sem autenticação.') : _t('UPnP desativado com sucesso (modo seguro).'), 'info', false);
					}).catch(function(e) {
						input.checked = !desired;
						upnpStatePill.textContent = !desired ? _t('LIGADA') : _t('DESLIGADA');
						ui.addNotification(null, E('p', {}, [e.message]), 'danger');
					});
				}
			});
			upnpInput.checked = !!upnpFeat.active;
			if (!upnpFeat.installed) upnpInput.disabled = true;

			const upnpControl = upnpFeat.installed ? E('div', {
				class: 'ex-device-switch-control',
				style: 'cursor: pointer; user-select: none;',
				click: function(ev) {
					ev.preventDefault();
					ev.stopPropagation();
					if (!upnpFeat.installed || upnpInput.disabled) return;
					upnpInput.checked = !upnpInput.checked;
					upnpInput.dispatchEvent(new Event('change', { bubbles: true }));
				}
			}, [
				upnpStatePill,
				E('label', { class: 'ex-switch', style: 'pointer-events: none;' }, [
					upnpInput,
					E('span', { class: 'ex-switch-slider' })
				])
			]) : E('button', { class: 'ex-mini-button', click: L.bind(this.installFeature, this, 'upnp') }, [_t('Instalar')]);

			upnpRow = E('div', { class: 'ex-perf-item' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, ['🎮']),
						E('strong', {}, [_t('Abertura Automática de Portas (UPnP / IGD)')]),
						E('span', { class: 'ex-perf-badge ' + (upnpFeat.active ? 'badge-yellow' : 'badge-green') }, [upnpFeat.active ? _t('PORTAS DINÂMICAS ATIVAS') : _t('MODO SEGURO')])
					]),
					E('p', { class: 'ex-perf-desc' }, [
						upnpFeat.active
							? _t('Permite que consoles e aplicativos abram portas na WAN automaticamente. ⚠️ Risco: qualquer software na rede pode criar regras de entrada sem senha.')
							: _t('Mantém portas protegidas contra abertura automática não autorizada. Nenhuma regra é criada na WAN sem permissão explícita no firewall.')
					]),
					E('small', { class: 'ex-perf-hw-advice' }, [
						upnpFeat.active
							? _t('💡 Desative se não utilizar jogos multiplayer que exijam NAT Aberto para máxima blindagem de segurança.')
							: _t('💡 Recomendado manter DESATIVADO (Modo Seguro). Ative apenas se consoles de jogos acusarem NAT Estrito / Tipo 3.')
					])
				]),
				upnpControl
			]);
		}

		const rows = [
			isBridgeAp ? null : makePerfRow(
				'⚡',
				hasDnsBlocker ? _t('DNS Protegido por Bloqueador') : _t('DNS Turbo Paralelo (All-Servers)'),
				hasDnsBlocker ? _t('BLOQUEADOR ATIVO') : _t('RESPOSTA EM 0ms'),
				hasDnsBlocker ? 'badge-blue' : 'badge-green',
				hasDnsBlocker
					? _t('Resolução local gerenciada pelo %s. O modo All-Servers está desativado para impedir que servidores públicos recebam requisições simultâneas e burlem suas listas de filtros.').replace('%s', blockerName)
					: _t('Dispara consultas simultaneamente para 2 a 4 servidores em paralelo (Cloudflare, Google, etc.). O primeiro que responder entrega a página sem fila nem atraso de rota.'),
				hasDnsBlocker
					? _t('Toque em “Servidores” para visualizar a rota de resolução e status de fallback.')
					: _t('Elimina engasgos na abertura de sites e downloads. Toque em “Servidores” para testar e escolher até 4 DNS.'),
				hasDnsBlocker ? false : !!this.perfState.dns_allservers,
				!hasDnsBlocker,
				'dns_allservers',
				false,
				dnsTurboBtn
			),
			E('div', { class: 'ex-perf-item', style: 'background: color-mix(in srgb, #10b981 8%, rgba(127,127,127,.055)); border-color: rgba(16,185,129,.25);' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, ['🧹']),
						E('strong', {}, [_t('Reciclagem Rápida de Memória RAM')]),
						E('span', { class: 'ex-perf-badge badge-green' }, [_t('AÇÃO IMEDIATA')])
					]),
					E('p', { class: 'ex-perf-desc' }, [_t('Descarte buffers inativos do kernel e apague arquivos temporários órfãos em /tmp para recuperar memória livre instantaneamente.')])
				]),
				purgeRamBtn
			]),
			E('div', { class: 'ex-perf-item', style: 'background: color-mix(in srgb, #3b82f6 8%, rgba(127,127,127,.055)); border-color: rgba(59,130,246,.25);' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, ['💾']),
						E('strong', {}, [_t('Otimização de Armazenamento Flash')]),
						E('span', { class: 'ex-perf-badge badge-blue' }, [flashBadge])
					]),
					E('p', { class: 'ex-perf-desc' }, [flashDesc])
				]),
				purgeStorageBtn
			]),
			E('div', { class: 'ex-perf-item', style: 'background: color-mix(in srgb, #8b5cf6 8%, rgba(127,127,127,.055)); border-color: rgba(139,92,246,.25);' }, [
				E('div', { class: 'ex-perf-item-content' }, [
					E('div', { class: 'ex-perf-item-head' }, [
						E('span', { class: 'ex-perf-icon' }, ['🚀']),
						E('strong', {}, [_t('Calibração Automática de Hardware')]),
						E('span', { class: 'ex-perf-badge badge-purple' }, [_t('INTELIGENTE')])
					]),
					E('p', { class: 'ex-perf-desc' }, [_t('Ajusta automaticamente Offload (PPE/Flowtable), IRQ Balance, buffers TCP e limites de Conntrack sob medida para o processador e a memória deste roteador.')])
				]),
				autoTunePerfBtn
			]),
			isBridgeAp ? null : makePerfRow(
				'🛡️',
				_t('Capacidade & Conexões NAT (Conntrack)'),
				conntrackBadge,
				'badge-green',
				memTotalMb <= 150
					? _t('Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas (padrão de 1 hora ativo). Tabela dimensionada para 16.384 conexões. (%s)').replace('%s', conntrackStateText)
					: _t('Controla a tabela de conexões ativas do firewall e a reciclagem de conexões mortas (padrão de 1 hora ativo). Expande a tabela para 131.072 conexões simultâneas. (%s)').replace('%s', conntrackStateText),
				conntrackAdvice,
				!!this.perfState.conntrack_recycle,
				true,
				'conntrack_recycle',
				false,
				capacityBtn
			),
			upnpRow,
			makePerfRow(
				'⚡',
				_t('Perfil de Memória do Kernel (Sysctl Tuning)'),
				ramBadge,
				'badge-yellow',
				_t('Ajusta o gerenciador de memória do kernel (vfs_cache_pressure=150, dirty_ratio=10, swappiness=30) para reciclar caches de arquivos lidos e gravar na flash em blocos menores, mantendo a maior quantidade de RAM livre para tráfego intenso.'),
				ramAdvice,
				!!this.perfState.ram_autopurge,
				true,
				'ram_autopurge',
				false
			)
		];

		if (zramRow) rows.push(zramRow);

		if (!isBridgeAp && hasSpeedify) {
			rows.push(makePerfRow(
				'🚀',
				_t('Modo Turbo Speedify (Desligar Criptografia Interna)'),
				_t('PARA CPUS DUAL-CORE / MÁXIMA VELOCIDADE'),
				'badge-yellow',
				_t('Desativa a camada extra de criptografia no Speedify. Como 99% da internet já usa HTTPS/TLS e jogos usam pacotes próprios, desligar isso corta o uso de CPU e RAM pela metade e aumenta a velocidade máxima.'),
				_t('Recomendado para roteadores com CPUs modestas (Dual-Core) que queiram agregar internet com menor aquecimento e menor consumo de RAM.'),
				!this.perfState.speedify_encryption,
				true,
				'speedify_encryption',
				true
			));
			rows.push(makePerfRow(
				'🔒',
				_t('Trava de Logs do Speedify (Capping 2MB)'),
				_t('BLINDAGEM DE MEMÓRIA'),
				'badge-blue',
				_t('Limita os arquivos de log de telemetria do Speedify a 2MB com rotação automática, impedindo que horas de tráfego intenso encham a partição /tmp (RAM).'),
				_t('Recomendado sempre que o Speedify estiver instalado.'),
				!!this.perfState.speedify_log_cap,
				true,
				'speedify_log_cap',
				false
			));
		}

		if (!isBridgeAp) {
			rows.push(makePerfRow(
				'📊',
				_t('Modo Leve do Monitor de Tráfego (nlbwmon Lite)'),
				_t('ECONOMIA EM EVENTOS'),
				'badge-blue',
				_t('Agrupa métricas apenas por dispositivo (MAC/IP local), sem salvar o histórico detalhado de cada IP externo remoto da internet na memória.'),
				_t('Recomendado em eventos e redes públicas para evitar crescimento do banco de dados na RAM.'),
				!!this.perfState.nlbwmon_lite,
				true,
				'nlbwmon_lite',
				false
			));
		}

		rows.push(irqRow);

		rows.push(makePerfRow(
			'📶',
			_t('Proteção Multicast & Wi-Fi (IGMP Snooping)'),
			this.perfState.igmp_snooping ? _t('LIGADO') : _t('DESLIGADO'),
			this.perfState.igmp_snooping ? 'badge-green' : 'badge-yellow',
			_t('Evita que transmissões multicast (IPTV, Chromecast, Apple AirPlay, streaming local e mDNS) sejam propagadas como broadcast para todas as antenas Wi-Fi. Direciona os dados exclusivamente para o dispositivo que solicitou a transmissão, economizando tempo de antena (airtime) e mantendo a taxa máxima do Wi-Fi 7.'),
			_t('Recomendado manter ATIVADO em todos os roteadores e Pontos de Acesso.'),
			!!this.perfState.igmp_snooping,
			true,
			'igmp_snooping',
			false
		));

		const initialActive = countActive();
		const summarySubtitle = initialActive > 0 ? (initialActive === 1 ? _t('%s otimização ativa • toque para configurar').replace('%s', initialActive) : _t('%s otimizações ativas • toque para configurar').replace('%s', initialActive)) : _t('Controles de estabilidade e memória para eventos • toque para configurar');

		const bodyEl = E('div', { class: 'ex-card-collapse-body' }, [
			E('div', { class: 'ex-card-collapse-inner' }, [
				E('div', { class: 'ex-perf-body' }, [
					E('div', { class: 'ex-perf-grid' }, rows.filter(Boolean))
				])
			])
		]);

		const summaryHead = E('div', { class: 'ex-perf-summary' }, [
			E('div', { class: 'ex-perf-summary-left' }, [
				E('span', { class: 'ex-perf-summary-icon' }, ['⚡']),
				E('div', {}, [
					E('div', { class: 'ex-perf-summary-title-row' }, [
						E('strong', {}, [_t('Desempenho & Blindagem de Memória')]),
						E('span', { id: 'ex-perf-active-badge', class: 'ex-pill ' + (initialActive > 0 ? 'online' : 'standby') }, [initialActive > 0 ? (initialActive === 1 ? _t('%s ATIVA').replace('%s', initialActive) : _t('%s ATIVAS').replace('%s', initialActive)) : _t('PADRÃO')])
					]),
					E('small', { id: 'ex-perf-summary-sub', class: 'ex-muted' }, [summarySubtitle])
				])
			])
		]);

		const perfCard = E('section', {
			class: 'ex-card ex-perf-opt-card',
			style: 'margin: 16px 0;'
		}, [
			summaryHead,
			bodyEl
		]);

		const perfAccordion = setupCardAccordion({
			id: 'desempenho',
			cardEl: perfCard,
			titleEl: summaryHead,
			bodyEl: bodyEl,
			isActive: initialActive > 0
		});
		summaryHead.appendChild(perfAccordion.expandBtn);

		return perfCard;
	},

	showDoctorModal: function(initialTab) {
		const self = this;
		let activeTab = initialTab === 'log' ? 'log' : 'diagnosis';
		const doc = (self.currentData && self.currentData.doctorStatus) || {};
		const isOk = doc.status === 'OK' || (Number(doc.errors || 0) === 0 && Number(doc.warnings || 0) === 0);
		const hasErrors = Number(doc.errors || 0) > 0;
		const statusPillClass = isOk ? 'online' : (hasErrors ? 'offline' : 'standby');
		const statusLabel = isOk ? _t('SISTEMA 100% SAUDÁVEL') : (hasErrors ? _t('FALHA DETECTADA (%s)').replace('%s', doc.errors) : _t('AVISO DETECTADO (%s)').replace('%s', doc.warnings));

		// Header Summary Bar
		const summaryBar = E('div', {
			style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px; margin-bottom: 16px; padding: 12px 16px; border-radius: 10px; background: rgba(255, 255, 255, 0.03); border: 1px solid rgba(255, 255, 255, 0.08);'
		}, [
			E('div', {}, [
				E('strong', { style: 'display: block; font-size: 0.95rem; color: #fff;' }, [_t('Status Geral da Auditoria')]),
				E('small', { class: 'ex-muted' }, [
					doc.date ? _t('Última auditoria: %s').replace('%s', doc.date) : _t('Auditoria em tempo de execução'),
					' • ',
					_t('%s checagens').replace('%s', (doc.checks && doc.checks.length) || 0),
					' • ',
					_t('%s reparos aplicados').replace('%s', doc.fixes_applied || 0)
				])
			]),
			E('span', { class: 'ex-pill ' + statusPillClass, style: 'font-size: 0.78rem; font-weight: 750;' }, [statusLabel])
		]);

		// Tabs buttons
		const tabBtnDiagnosis = E('button', {
			class: 'ex-doctor-tab-btn' + (activeTab === 'diagnosis' ? ' is-active' : ''),
			click: function() { switchTab('diagnosis'); }
		}, ['📋 ' + _t('Diagnóstico Detalhado')]);

		const tabBtnLog = E('button', {
			class: 'ex-doctor-tab-btn' + (activeTab === 'log' ? ' is-active' : ''),
			click: function() { switchTab('log'); }
		}, ['📜 ' + _t('Log do Sistema (/var/log/ark-doctor.log)')]);

		const tabsNav = E('div', { class: 'ex-doctor-tabs' }, [tabBtnDiagnosis, tabBtnLog]);

		// Tab 1 Container (Diagnóstico)
		const checksListEl = E('div', { class: 'ex-doctor-check-list' });
		const checks = doc.checks || [];
		if (checks.length === 0) {
			checksListEl.appendChild(E('div', { style: 'padding: 20px; text-align: center; opacity: 0.7;' }, [
				_t('Nenhum dado de diagnóstico disponível. Clique em "Executar Diagnóstico" abaixo.')
			]));
		} else {
			checks.forEach(function(c) {
				let badgeClass = 'ok', badgeText = 'OK';
				if (c.status === 'FAIL') { badgeClass = 'fail'; badgeText = _t('FALHA'); }
				else if (c.status === 'WARN') { badgeClass = 'warn'; badgeText = _t('AVISO'); }
				else if (c.status === 'FIXED') { badgeClass = 'fixed'; badgeText = _t('REPARADO'); }

				checksListEl.appendChild(E('div', { class: 'ex-doctor-check-card' }, [
					E('span', { class: 'ex-doctor-badge ' + badgeClass }, [badgeText]),
					E('div', { style: 'flex: 1; min-width: 0;' }, [
						E('strong', { style: 'display: block; font-size: 0.88rem; color: #fff; margin-bottom: 2px;' }, [_t(c.name)]),
						E('small', { class: 'ex-muted', style: 'line-height: 1.4; display: block;' }, [_t(c.message)])
					])
				]));
			});
		}

		// Tab 2 Container (Log)
		const logPreEl = E('pre', { class: 'ex-doctor-log-box' }, [_t('Carregando histórico de logs…')]);
		const copyLogBtn = E('button', {
			class: 'cbi-button cbi-button-neutral',
			style: 'padding: 5px 12px; font-size: 0.8rem; font-weight: 700;',
			click: function(ev) {
				const btn = ev.currentTarget || copyLogBtn;
				const txt = logPreEl.textContent || '';
				const markCopied = function() {
					btn.textContent = '✅ ' + _t('Copiado!');
					setTimeout(function() { btn.textContent = '📋 ' + _t('Copiar Log'); }, 2000);
				};
				const fallbackCopy = function() {
					let copied = false;
					try {
						const ta = document.createElement('textarea');
						ta.value = txt;
						ta.setAttribute('readonly', '');
						ta.style.cssText = 'position:fixed;left:-9999px;top:0;opacity:0;';
						document.body.appendChild(ta);
						ta.focus();
						ta.select();
						if (ta.setSelectionRange) ta.setSelectionRange(0, txt.length);
						copied = !!document.execCommand('copy');
						document.body.removeChild(ta);
					} catch (_e) {
						copied = false;
					}
					if (copied) {
						markCopied();
						return;
					}
					try {
						if (window.getSelection && document.createRange) {
							const sel = window.getSelection();
							const range = document.createRange();
							range.selectNodeContents(logPreEl);
							sel.removeAllRanges();
							sel.addRange(range);
						}
					} catch (_e2) {}
				};
				if (navigator && navigator.clipboard && navigator.clipboard.writeText) {
					navigator.clipboard.writeText(txt).then(markCopied).catch(fallbackCopy);
				} else {
					fallbackCopy();
				}
			}
		}, ['📋 ' + _t('Copiar Log')]);

		const refreshLogBtn = E('button', {
			class: 'cbi-button cbi-button-action',
			style: 'padding: 5px 12px; font-size: 0.8rem; font-weight: 700;',
			click: function() { loadLogContent(); }
		}, ['🔄 ' + _t('Atualizar Log')]);

		const logActionsBar = E('div', {
			style: 'display: flex; align-items: center; justify-content: flex-end; gap: 8px; margin-bottom: 10px;'
		}, [copyLogBtn, refreshLogBtn]);

		const tabLogContainer = E('div', { style: activeTab === 'log' ? '' : 'display:none;' }, [
			logActionsBar,
			logPreEl
		]);

		const tabDiagnosisContainer = E('div', { style: activeTab === 'diagnosis' ? '' : 'display:none;' }, [
			checksListEl
		]);

		function loadLogContent() {
			logPreEl.textContent = _t('Lendo /var/log/ark-doctor.log…');
			safe(fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-log']), {}).then(function(res) {
				const raw = (res && res.stdout) ? res.stdout.trim() : '';
				const out = raw ? raw.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').replace(/\[[0-9;]+m/g, '') : '';
				logPreEl.textContent = out || _t('Nenhum registro de log do Ark Doctor disponível.');
			}).catch(function() {
				logPreEl.textContent = _t('Não foi possível ler o log do Ark Doctor.');
			});
		}

		function switchTab(t) {
			activeTab = t;
			tabBtnDiagnosis.classList.toggle('is-active', t === 'diagnosis');
			tabBtnLog.classList.toggle('is-active', t === 'log');
			tabDiagnosisContainer.style.display = t === 'diagnosis' ? '' : 'none';
			tabLogContainer.style.display = t === 'log' ? '' : 'none';
			if (t === 'log') {
				loadLogContent();
			}
		}

		if (activeTab === 'log') {
			loadLogContent();
		}

		// Action Buttons in Footer
		const auditBtn = E('button', {
			class: 'cbi-button cbi-button-action',
			style: 'padding: 8px 16px; font-weight: 750;',
			click: function(ev) { self.runDoctorAudit(ev.currentTarget); }
		}, ['🔍 ' + _t('Executar Diagnóstico')]);

		const fixBtn = E('button', {
			class: 'cbi-button cbi-button-positive',
			style: 'padding: 8px 16px; font-weight: 750;',
			click: function(ev) { self.runDoctorFix(ev.currentTarget); }
		}, ['🔧 ' + _t('Reparar Tudo (--fix)')]);

		const closeBtn = E('button', {
			class: 'cbi-button cbi-button-neutral',
			style: 'padding: 8px 16px; font-weight: 750;',
			click: function() { ui.hideModal(); }
		}, [_t('Fechar')]);

		const footerEl = E('div', {
			style: 'display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px; margin-top: 20px; padding-top: 14px; border-top: 1px solid rgba(255, 255, 255, 0.1);'
		}, [
			E('div', { style: 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;' }, [auditBtn, fixBtn]),
			closeBtn
		]);

		const modalBody = E('div', { style: 'max-width: 820px; width: 100%;' }, [
			summaryBar,
			tabsNav,
			tabDiagnosisContainer,
			tabLogContainer,
			footerEl
		]);

		ui.showModal('🩺 ' + _t('Ark Doctor — Diagnóstico & Autocura do Sistema'), modalBody);
	},

	runDoctorAudit: function(btn) {
		const self = this;
		if (btn) {
			btn.disabled = true;
			btn.textContent = '⏳ ' + _t('Auditando…');
		}
		ui.addNotification(null, E('p', {}, [_t('Executando auditoria completa com Ark Doctor…')]), 'info');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-run']).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao executar auditoria do Ark Doctor'));
			const rawOut = String(r.stdout || '').trim();
			if (!rawOut) throw new Error(_t('Resposta vazia do Ark Doctor'));
			let doc = null;
			try { doc = JSON.parse(rawOut); } catch(e) { throw new Error(_t('Resposta inválida do Ark Doctor')); }
			if (!doc || typeof doc !== 'object') throw new Error(_t('Resposta inválida do Ark Doctor'));
			if (self.currentData) {
				self.currentData.doctorStatus = doc;
				self.updateDoctorStatus(doc);
			}
			ui.addNotification(null, E('p', {}, [_t('Auditoria do Ark Doctor concluída!')]), 'info');
			self.showDoctorModal('diagnosis');
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, [_t('Falha ao executar auditoria: %s').replace('%s', _t(err.message || err))]), 'danger');
			if (btn) {
				btn.disabled = false;
				btn.textContent = '🔍 ' + _t('Executar Diagnóstico');
			}
		});
	},

	runDoctorFix: function(btn) {
		const self = this;
		if (btn && btn.currentTarget) btn = btn.currentTarget;
		if (btn && btn.nodeType === 1) {
			btn.disabled = true;
			btn.textContent = '⏳ ' + _t('Reparando…');
		}
		ui.addNotification(null, E('p', {}, [_t('Executando autocura com Ark Doctor (--fix)…')]), 'info');
		localStorage.removeItem('ark_doctor_banner_dismissed_ts');
		return fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-fix']).then(function(r) {
			if (!r || r.code) throw new Error((r && ((r.stderr || '').trim() || (r.stdout || '').trim())) ? _t((r.stderr || '').trim() || (r.stdout || '').trim()) : _t('Falha ao aplicar autocura do Ark Doctor'));
			const rawOut = String(r.stdout || '').trim();
			if (!rawOut) throw new Error(_t('Resposta vazia do Ark Doctor'));
			let doc = null;
			try { doc = JSON.parse(rawOut); } catch(e) { throw new Error(_t('Resposta inválida do Ark Doctor')); }
			if (!doc || typeof doc !== 'object') throw new Error(_t('Resposta inválida do Ark Doctor'));
			if (self.currentData) {
				self.currentData.doctorStatus = doc;
				self.updateDoctorStatus(doc);
			}
			const fixes = (doc && doc.fixes_applied) || 0;
			ui.addNotification(null, E('p', {}, [_t('Ark Doctor aplicou %s reparos com sucesso!').replace('%s', fixes)]), 'info');
			self.showDoctorModal('diagnosis');
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, [_t('Falha ao aplicar autocura: %s').replace('%s', _t(err.message || err))]), 'danger');
			if (btn) {
				btn.disabled = false;
				btn.textContent = '🔧 ' + _t('Reparar Tudo (--fix)');
			}
		});
	}
};
