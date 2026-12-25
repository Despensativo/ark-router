// /src/modules/lifecycle.js - ARK Router LuCI View Module
var _t = (typeof _t === 'function') ? _t : function(s) { return typeof translateText === 'function' ? translateText(s) : s; };
const callArkTurboHwInfo = (typeof rpc !== 'undefined' && typeof rpc.declare === 'function')
	? rpc.declare({ object: 'ark.turbo', method: 'hw_info', expect: {} })
	: null;
const lifecycleMethods = {
	board: {}, countries: [], capabilities: {features:{}}, previous: {}, trafficPrevious: {}, trafficAt: 0, currentData: null, recommendedChannels: null, speedResults: {}, refreshTimer: null, clockTimer: null, dashboardRoot: null, deviceSortKey: 'total', deviceSortDir: 'desc', starlinkTelemetryTimer: null, starlinkTelemetryStopTimer: null, starlinkTelemetryActive: false, starlinkTelemetryWan: null, starlinkWanOrder: [], starlinkResults: {},
	isArkShaperCapable: function(data, audit) {
		const aud = audit || this.arkSqmAuditCache || {};
		if (aud.ark_shaper_capable === true) return true;
		if (aud.ark_shaper_capable === false) return false;
		const d = data || this.currentData || {};
		const eqVals = values(d.equipeDashboardConfig);
		if (eqVals && eqVals.settings && eqVals.settings.sqm_engine === 'ark_shaper') return true;
		const sqmVals = values(d.sqm);
		return Object.keys(sqmVals).some(function(k) {
			return !!(sqmVals[k] && sqmVals[k].ark_engine === 'ark_shaper');
		});
	},
	resolveSqmEngine: function(data, audit) {
		const d = data || this.currentData || {};
		const aud = audit || this.arkSqmAuditCache || {};
		const capable = this.isArkShaperCapable(d, aud);
		const asVals = values(d.arkShaperConfig);
		const asMain = (asVals && asVals.main) || {};
		const eqVals = values(d.equipeDashboardConfig);
		const eqEng = (eqVals && eqVals.settings && eqVals.settings.sqm_engine) || '';
		const sqmVals = values(d.sqm);
		const profiles = sqmWanProfiles(d);
		if (capable) {
			if (asMain.enabled === '1' && (!asMain.engine || asMain.engine === 'ark_shaper')) return 'ark_shaper';
			if (aud.sqm_engine === 'ark_shaper' && asMain.enabled !== '0') return 'ark_shaper';
			if (eqEng === 'ark_shaper' && (asMain.enabled === '1' || asMain.saved_enabled === '1' || asMain.enabled == null)) return 'ark_shaper';
			if (profiles.some(function(p) { return !!(sqmVals[p.section] && sqmVals[p.section].ark_engine === 'ark_shaper'); }) && asMain.enabled !== '0') return 'ark_shaper';
		}
		if (aud.sqm_engine === 'hfsc_fq_codel' || eqEng === 'hfsc_fq_codel' || profiles.some(function(p) {
			const q = sqmVals[p.section];
			return !!(q && (q.ark_engine === 'hfsc_fq_codel' || q.script === 'ark_hfsc_fqcodel.qos'));
		})) {
			return 'hfsc_fq_codel';
		}
		return 'cake';
	},
	_mapLangToken: function(raw) {
		const token = String(raw || '').trim().toLowerCase().replace(/_/g, '-');
		if (!token || token === 'auto') return '';
		if (token.indexOf('en') === 0) return 'en';
		if (token.indexOf('es') === 0) return 'es';
		if (token.indexOf('pt') === 0) return 'pt-br';
		return '';
	},
	_resolveBrowserLang: function() {
		if (typeof navigator === 'undefined') return '';
		const list = (Array.isArray(navigator.languages) && navigator.languages.length)
			? navigator.languages
			: (navigator.language ? [navigator.language] : []);
		for (let i = 0; i < list.length; i++) {
			const mapped = this._mapLangToken(list[i]);
			if (mapped) return mapped;
			const raw = String(list[i] || '').trim().toLowerCase();
			if (raw && raw !== 'auto') return 'en';
		}
		return '';
	},
	_resolveEffectiveLang: function(capLang, capObj) {
		const rawDoc = (typeof document !== 'undefined' && document.documentElement && document.documentElement.lang)
			? document.documentElement.lang : '';
		const docLang = this._mapLangToken(rawDoc);
		let storedLang = '';
		try {
			if (typeof localStorage !== 'undefined') storedLang = this._mapLangToken(localStorage.getItem('ark_lang'));
		} catch (e) {}
		const mappedCap = this._mapLangToken(capLang);
		const hasExplicitMeta = !!(capObj && (typeof capObj.language_explicit === 'boolean' || typeof capObj.language_mode === 'string'));
		const isBackendAuto = hasExplicitMeta
			? (capObj.language_explicit === false || String(capObj.language_mode || '').toLowerCase() === 'auto')
			: !mappedCap;
		if (docLang) return docLang;
		if (storedLang) return storedLang;
		if (!isBackendAuto && mappedCap) return mappedCap;
		const browserLang = this._resolveBrowserLang();
		if (browserLang) return browserLang;
		return mappedCap || 'pt-br';
	},
	fetchCapabilities: function(forceRefresh){
		const self = this;
		if (forceRefresh) this._capabilityGeneration = (this._capabilityGeneration || 0) + 1;
		const requestGeneration = this._capabilityGeneration || 0;
		const expectedVer = (typeof window !== 'undefined' && window.ARK_VERSION) ? window.ARK_VERSION : (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '');
		if (forceRefresh) {
			if (typeof window !== 'undefined') delete window._arkCapabilities;
			if (typeof sessionStorage !== 'undefined') {
				try { sessionStorage.removeItem('ark_caps'); } catch(e) {}
			}
		}
		if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features) {
			const memVer = (window._arkCapabilities.update && window._arkCapabilities.update.current) || '';
			if (!expectedVer || !memVer || memVer === expectedVer) {
				const memLang = self._resolveEffectiveLang(window._arkCapabilities.language, window._arkCapabilities);
				if (typeof document !== 'undefined' && document.documentElement && (!document.documentElement.lang || String(document.documentElement.lang).trim().toLowerCase() === 'auto')) {
					document.documentElement.lang = memLang;
				}
				if (memLang !== window._arkCapabilities.language) window._arkCapabilities.language = memLang;
				dashboardLanguage = memLang;
				window.dashboardLanguage = memLang;
				if (typeof loadDashboardLanguage === 'function') {
					return loadDashboardLanguage(memLang).then(function() { return window._arkCapabilities; });
				}
				return Promise.resolve(window._arkCapabilities);
			}
			delete window._arkCapabilities;
		}
		if (typeof sessionStorage !== 'undefined') {
			try {
				const cached = JSON.parse(sessionStorage.getItem('ark_caps') || '{}');
				const cachedVer = (cached && cached.update && cached.update.current) || '';
				if (expectedVer && cachedVer && cachedVer !== expectedVer) {
					sessionStorage.removeItem('ark_caps');
				} else if (cached && cached.features && Object.keys(cached.features).length > 0) {
					const lang = self._resolveEffectiveLang(cached.language, cached);
					if (typeof document !== 'undefined' && document.documentElement && (!document.documentElement.lang || String(document.documentElement.lang).trim().toLowerCase() === 'auto')) {
						document.documentElement.lang = lang;
					}
					if (lang !== cached.language) cached.language = lang;
					if (typeof window !== 'undefined') window._arkCapabilities = cached;
					dashboardLanguage = lang;
					if (typeof window !== 'undefined') window.dashboardLanguage = lang;
					const cacheEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
					window.setTimeout(function() {
						fs.exec('/usr/sbin/equipe-dashboard-control', ['features']).then(function(r) {
							try {
								const c = JSON.parse((r && r.stdout) || '{}');
								const currentEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
								if (r && !r.code && c && c.features && Object.keys(c.features).length > 0 && currentEpoch === cacheEpoch && (self._capabilityGeneration || 0) === requestGeneration && !Object.keys(self._featureMutationPending || {}).length) {
									const prevLang = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage) || lang;
									const nextLang = self._resolveEffectiveLang(c.language, c);
									if (c.language_mode === 'auto' || c.language_explicit === false) {
										if (nextLang !== c.language) c.language = nextLang;
									}
									sessionStorage.setItem('ark_caps', JSON.stringify(c));
									if (typeof window !== 'undefined') window._arkCapabilities = c;
									self.capabilities = c;
									const applyRefreshed = function() {
										if (self.dashboardRoot && self.currentData) {
											self.applyAppearance();
											self.update(self.currentData);
											if (typeof self.refreshFeatureCenterRows === 'function') self.refreshFeatureCenterRows();
											if (typeof dashboardLanguage !== 'undefined' && dashboardLanguage !== 'pt-br' && typeof document !== 'undefined' && document.body) {
												if (typeof enableTranslation === 'function') enableTranslation();
												else if (typeof translateTree === 'function') translateTree(document.body);
											}
										}
									};
									if (nextLang !== prevLang) {
										dashboardLanguage = nextLang;
										if (typeof window !== 'undefined') window.dashboardLanguage = nextLang;
										if (typeof document !== 'undefined' && document.documentElement && (!document.documentElement.lang || String(document.documentElement.lang).trim().toLowerCase() === 'auto')) {
											document.documentElement.lang = nextLang;
										}
										if (typeof loadDashboardLanguage === 'function') {
											loadDashboardLanguage(nextLang).then(applyRefreshed);
											return;
										}
									}
									applyRefreshed();
								}
							} catch(e) {}
						}).catch(function(){});
					}, 120);
					if (typeof loadDashboardLanguage === 'function') {
						return loadDashboardLanguage(lang).then(function() { return cached; });
					}
					return Promise.resolve(cached);
				}
			} catch(e) {}
		}
		return safe(fs.exec('/usr/sbin/equipe-dashboard-control', forceRefresh ? ['features', 'force'] : ['features']), null, 20000).then(function(r){
			try{
				if (forceRefresh && (self._capabilityGeneration || 0) !== requestGeneration) throw new Error(_t('Leitura de recursos substituída por uma mais recente'));
				const c=JSON.parse((r&&!r.code&&r.stdout)||'{}');
				if(c && c.features && Object.keys(c.features).length > 0){
					if(typeof window!=='undefined'){
						window._arkCapabilities=c;
						try { sessionStorage.setItem('ark_caps', JSON.stringify(c)); } catch(e){}
					}
					self._capsRetryCount = 0;
					const lang = self._resolveEffectiveLang(c.language, c);
					if ((c.language_mode === 'auto' || c.language_explicit === false) && lang !== c.language) {
						c.language = lang;
					}
					if (typeof document !== 'undefined' && document.documentElement && (!document.documentElement.lang || String(document.documentElement.lang).trim().toLowerCase() === 'auto')) {
						document.documentElement.lang = lang;
					}
					dashboardLanguage = lang;
					if (typeof window !== 'undefined') window.dashboardLanguage = lang;
					if (typeof loadDashboardLanguage === 'function') {
						return loadDashboardLanguage(lang).then(function() { return c; });
					}
					return c;
				}
				if(typeof window!=='undefined' && window._arkCapabilities && window._arkCapabilities.features){
					const lang = self._resolveEffectiveLang(window._arkCapabilities.language, window._arkCapabilities);
					dashboardLanguage = lang;
					if (typeof window !== 'undefined') window.dashboardLanguage = lang;
					if (typeof loadDashboardLanguage === 'function') {
						return loadDashboardLanguage(lang).then(function() { return window._arkCapabilities; });
					}
					return window._arkCapabilities;
				}
				if (forceRefresh) throw new Error(_t('Não foi possível confirmar o estado dos recursos'));
				const emptyCaps = {language:self._resolveEffectiveLang('', null),package_manager:'none',features:{},_failed:true};
				self._scheduleCapabilitiesRetry();
				return emptyCaps;
			}catch(e){
				if (forceRefresh) throw e;
				if(typeof window!=='undefined' && window._arkCapabilities && window._arkCapabilities.features){
					const fbLang = self._resolveEffectiveLang(window._arkCapabilities.language, window._arkCapabilities);
					dashboardLanguage = fbLang;
					window.dashboardLanguage = fbLang;
					if (typeof loadDashboardLanguage === 'function') {
						return loadDashboardLanguage(fbLang).then(function() { return window._arkCapabilities; });
					}
					return window._arkCapabilities;
				}
				const defaultLang = self._resolveEffectiveLang('', null);
				dashboardLanguage = defaultLang;
				if (typeof window !== 'undefined') window.dashboardLanguage = defaultLang;
				const fallbackCaps = {language:defaultLang,package_manager:'none',features:{},_failed:true};
				self._scheduleCapabilitiesRetry();
				if (typeof loadDashboardLanguage === 'function') {
					return loadDashboardLanguage(defaultLang).then(function() { return fallbackCaps; });
				}
				return fallbackCaps;
			}
		});
	},
	_scheduleCapabilitiesRetry: function() {
		const self = this;
		if (this._capsRetryTimer) return;
		const attempts = this._capsRetryCount || 0;
		if (attempts >= 2) return;
		this._capsRetryCount = attempts + 1;
		this._capsRetryTimer = window.setTimeout(function() {
			self._capsRetryTimer = null;
			if (self.dashboardRoot && typeof document !== 'undefined' && document.body && !document.body.contains(self.dashboardRoot)) return;
			const reqGen = self._capabilityGeneration || 0;
			safe(fs.exec('/usr/sbin/equipe-dashboard-control', ['features']), null, 20000).then(function(r) {
				try {
					const c = JSON.parse((r && !r.code && r.stdout) || '{}');
					if (r && !r.code && c && c.features && Object.keys(c.features).length > 0 && (self._capabilityGeneration || 0) === reqGen) {
						self._capsRetryCount = 0;
						if (typeof window !== 'undefined') {
							window._arkCapabilities = c;
							try { sessionStorage.setItem('ark_caps', JSON.stringify(c)); } catch(e) {}
						}
						self.capabilities = c;
						if (self.dashboardRoot && self.currentData) {
							self.applyAppearance();
							self.update(self.currentData);
							if (typeof self.refreshFeatureCenterRows === 'function') self.refreshFeatureCenterRows();
						}
					} else {
						self._scheduleCapabilitiesRetry();
					}
				} catch(e) {
					self._scheduleCapabilitiesRetry();
				}
			});
		}, attempts === 0 ? 1200 : 3000);
	},
	feature: function(key){
		const f = (this.capabilities && this.capabilities.features && this.capabilities.features[key]) ||
		          (typeof window!=='undefined' && window._arkCapabilities && window._arkCapabilities.features && window._arkCapabilities.features[key]) ||
		          null;
		return f || {installed:false,active:false,hidden:false,installable:false};
	},
	themeColor: function(names,fallback){
		const styles=[getComputedStyle(document.documentElement),getComputedStyle(document.body)];
		for(let i=0;i<styles.length;i++)for(let j=0;j<names.length;j++){const value=styles[i].getPropertyValue(names[j]).trim();if(value&&CSS.supports('color',value))return value;}
		return fallback;
	},
	applyAppearance: function(){
		const appearance=this.capabilities.appearance||{}, mode=/^(auto|equipe|custom)$/.test(appearance.mode)?appearance.mode:'auto';
		let primary='#3b82f6',secondary='#8b5cf6';
		if(mode==='custom'){
			primary=appearance.primary||primary;
			secondary=appearance.secondary||secondary;
		} else if(mode==='auto'){
			primary=this.themeColor(['--primary','--primary-color','--main-color','--brand-primary','--accent-color'],'#5e72e4');
			secondary=this.themeColor(['--secondary','--secondary-color','--accent-color','--brand-secondary'],primary);
		}
		document.documentElement.style.setProperty('--ex-primary',primary);
		document.documentElement.style.setProperty('--ex-secondary',secondary);
		document.documentElement.setAttribute('data-ex-appearance',mode);
		const opProfile=(this.capabilities&&this.capabilities.operation_profile)||'standard';
		document.documentElement.setAttribute('data-ex-profile',/^(standard|gamer)$/.test(opProfile)?opProfile:'standard');
	},
	triggerImmediateRefresh: function(message, type, hideModal, silentFailure) {
		if (hideModal !== false) {
			try { ui.hideModal(); } catch(e){}
		}
		this._lastSlowSyncAt = 0;
		this._lastFpSyncAt = 0;
		this._lastStationsSyncAt = 0;
		this._lastSurveySyncAt = 0;
		this._lastUserActivityAt = Date.now();
		const reqEpoch = (typeof window !== 'undefined' && window._arkTxState) ? window._arkTxState.epoch : 0;
		return this.fetchCapabilities(true).then(L.bind(function(caps) {
			this.capabilities = caps;
			return this.fetchData(false, false).then(function(data) { return { caps: caps, data: data }; });
		}, this)).then(L.bind(function(res) {
			const curEpoch = (typeof window !== 'undefined' && window._arkTxState) ? window._arkTxState.epoch : 0;
			if (curEpoch !== reqEpoch) return false;
			const caps = res.caps, data = res.data;
			this.capabilities = caps;
			if (typeof window !== 'undefined') window._arkCapabilities = caps;
			this.applyAppearance();
			this.update(data);
			if (typeof this.refreshFeatureCenterRows === 'function') this.refreshFeatureCenterRows();
			if (message) ui.addNotification(null, E('p', {}, [_t(message)]), type || 'info');
			return true;
		}, this)).catch(function(err) {
			console.warn('[ARK] Erro no hot-refresh dinâmico:', err);
			if (!silentFailure) ui.addNotification(null, E('p', {}, [_t('O estado visual ainda não foi confirmado. Verifique a conexão antes de repetir a ação.')]), 'warning');
			return false;
		});
	},
	switchProfile: function(targetMode){
		const isGamer = targetMode === 'gamer';
		const sqm = values((this.currentData||{}).sqm);
		const qosActive = sqmWanProfiles(this.currentData||{}).some(function(profile){ return !!(sqm[profile.section] && sqm[profile.section].enabled === '1'); });
		const autoEnableSqm = E('input', {type: 'checkbox', checked: ''});
		autoEnableSqm.checked = true;
		const modalElements = [
			E('p', {}, [isGamer ? _t('Ativar o Modo Gamer (Baixa Latência)?') : _t('Voltar ao Modo Padrão / Controlado?')]),
			E('p', {class: 'alert-message warning'}, [isGamer ? _t('O ARK Router ativará o tema Vermelho Gamer, aplicará otimizações de baixa latência e anti-bufferbloat (CAKE ack-filter) e priorizará pacotes de jogos em tempo real (DSCP EF).') : _t('O ARK Router retornará ao tema visual padrão e aplicará o equilíbrio padrão de tráfego.')])
		];
		if (isGamer && !qosActive) {
			modalElements.push(E('div', {style: 'margin-top: 12px; padding: 10px 14px; background: rgba(59, 130, 246, 0.1); border: 1px solid rgba(59, 130, 246, 0.3); border-radius: 8px;'}, [
				E('p', {style: 'margin: 0 0 8px 0; font-weight: 600; color: var(--ex-text);'}, [_t('💡 O SQM / CAKE está desligado no momento.')]),
				E('label', {style: 'display: flex; align-items: center; gap: 8px; font-weight: 600; cursor: pointer; color: var(--ex-text);'}, [
					autoEnableSqm,
					E('span', {}, [_t('Ligar e ativar o SQM / CAKE automaticamente')])
				])
			]));
		}
		modalElements.push(E('div', {class: 'right', style: 'margin-top: 16px;'}, [
			E('button', {class: 'btn cbi-button cbi-button-neutral', 'click': closeModal}, [_t('Cancelar')]), ' ',
			E('button', {class: 'btn cbi-button ' + (isGamer ? 'cbi-button-negative' : 'cbi-button-positive'), 'click': L.bind(function(ev){
				const confirmBtn = ev && ev.currentTarget;
				if (confirmBtn && confirmBtn.disabled) return;
				const origLabel = confirmBtn ? confirmBtn.textContent : '';
				if (confirmBtn) { confirmBtn.disabled = true; confirmBtn.textContent = _t('Aplicando…'); }
				const shouldTurnOnSqm = isGamer && !qosActive && autoEnableSqm.checked;
				return fs.exec('/usr/sbin/equipe-dashboard-control', ['profile', targetMode]).then(L.bind(function(res){
					res = res || {};
					if(res.code) throw new Error(res.stderr?_t(res.stderr):_t('Falha ao alterar perfil operacional'));
					if (!shouldTurnOnSqm) return res;
					return fs.exec('/usr/sbin/equipe-dashboard-control', ['sqm-toggle', '1']).then(function(res2){
						res2 = res2 || {};
						if(res2.code) throw new Error(res2.stderr?_t(res2.stderr):_t('Falha ao ativar SQM / CAKE'));
						return res2;
					});
				}, this)).then(L.bind(function(){
					ui.hideModal();
					const msg = isGamer ? (shouldTurnOnSqm ? _t('Modo Gamer e SQM / CAKE ativados com sucesso!') : _t('Modo Gamer ativado com sucesso!')) : _t('Modo Padrão restaurado.');
					this.triggerImmediateRefresh(msg, 'info');
				}, this)).catch(function(e){
					if (confirmBtn) { confirmBtn.disabled = false; confirmBtn.textContent = origLabel; }
					ui.addNotification(null, E('p', {}, [_t(e.message)]), 'danger');
				});
			}, this)}, [isGamer ? _t('Confirmar e Ativar Gamer') : _t('Confirmar')])
		]));
		ui.showModal(isGamer ? _t('Ativar Modo Gamer') : _t('Voltar ao Modo Padrão'), modalElements);
	},
	applyBrand: function(title){
		title=String(title||'ARK Router');document.title=title+' · OpenWrt';
		window.setTimeout(function(){const link=document.querySelector('a[href$="/admin/equipe-dashboard"],a[href$="/admin/equipe-dashboard/"]');if(!link)return;for(let i=0;i<link.childNodes.length;i++){const node=link.childNodes[i];if(node.nodeType!==Node.TEXT_NODE||!node.nodeValue.trim())continue;const leading=(node.nodeValue.match(/^\s*/)||[''])[0],icon=(node.nodeValue.match(/[\uE000-\uF8FF]/)||[])[0]||'';node.nodeValue=leading+(icon?icon+' ':'')+title;break;}},0);
	},

	_hasValidCachedCaps: function() {
		const expectedVer = (typeof window !== 'undefined' && window.ARK_VERSION) ? window.ARK_VERSION : (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '');
		if (typeof window !== 'undefined' && window._arkCapabilities && window._arkCapabilities.features && Object.keys(window._arkCapabilities.features).length > 0) {
			const memVer = (window._arkCapabilities.update && window._arkCapabilities.update.current) || '';
			if (!expectedVer || !memVer || memVer === expectedVer) return true;
		}
		if (typeof sessionStorage !== 'undefined') {
			try {
				const cached = JSON.parse(sessionStorage.getItem('ark_caps') || '{}');
				const cachedVer = (cached && cached.update && cached.update.current) || '';
				if (cached && cached.features && Object.keys(cached.features).length > 0 && (!expectedVer || !cachedVer || cachedVer === expectedVer)) return true;
			} catch(e) {}
		}
		return false;
	},
	_safeTracked: function(promise, fallback, timeoutMs) {
		if (!promise || typeof promise.then !== 'function') return Promise.resolve({ ok: false, value: fallback });
		const timeout = timeoutMs || 12000;
		let timer = null;
		const timeoutPromise = new Promise(function(_, reject) {
			timer = window.setTimeout(function() { reject(new Error('Operation timed out')); }, timeout);
		});
		return Promise.race([promise, timeoutPromise]).then(function(val) {
			if (timer) window.clearTimeout(timer);
			return { ok: true, value: val };
		}).catch(function() {
			if (timer) window.clearTimeout(timer);
			return { ok: false, value: fallback };
		});
	},
	_mergeDeviceStationsIntoAssoc: function(mainAssoc, guestAssoc, deviceStations) {
		const stationList = (deviceStations && Array.isArray(deviceStations.stations)) ? deviceStations.stations : [];
		if (stationList.length === 0) return;
		stationList.forEach(function(st) {
			if (!st || !st.mac) return;
			const isG = !!st.is_guest;
			const targetGroup = isG ? guestAssoc : mainAssoc;
			if (!Array.isArray(targetGroup)) return;
			const ifn = st.ifname || (isG ? 'wlan0-1' : 'wlan0');
			let grp = targetGroup.find(function(g){ return g && g.ifname === ifn; });
			if (!grp) {
				grp = { ifname: ifn, meta: { ifname: ifn, ssid: st.ssid, band: st.band, bandLabel: st.band_label, isGuest: isG }, results: [] };
				targetGroup.push(grp);
			}
			const existing = grp.results.find(function(res){ return String(res.mac).toUpperCase() === String(st.mac).toUpperCase(); });
			if (!existing) {
				grp.results.push({
					mac: st.mac,
					signal: st.signal,
					rx: { bytes: st.rx_bytes, mhz: (st.band === '6g' ? 320 : (st.band === '5g' ? 80 : 20)) },
					tx: { bytes: st.tx_bytes, mhz: (st.band === '6g' ? 320 : (st.band === '5g' ? 80 : 20)) }
				});
			}
		});
	},
	_scheduleDeferredHydration: function() {
		const self = this;
		if (this._deferredHydrateTimer) return;
		const reqEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
		this._deferredHydrateTimer = window.setTimeout(function() {
			self._deferredHydrateTimer = null;
			if (self.dashboardRoot && typeof document !== 'undefined' && document.body && !document.body.contains(self.dashboardRoot)) return;
			Promise.all([
				self._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'device-stations' ]), null, 15000),
				self._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'device-fingerprints' ]), null, 15000),
				self._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'lan-status' ]), null, 10000),
				self._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-perf-status' ]), null, 10000)
			]).then(function(res) {
				const curEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
				if (!self.currentData || curEpoch !== reqEpoch) return;
				let changed = false;
				self._cachedSlowRaw = self._cachedSlowRaw || {};
				if (res[0] && res[0].ok && res[0].value && !res[0].value.code && res[0].value.stdout) {
					try {
						const parsedSt = JSON.parse(res[0].value.stdout);
						if (parsedSt && typeof parsedSt === 'object' && (Array.isArray(parsedSt.stations) || Array.isArray(parsedSt.wired))) {
							self._cachedSlowRaw.deviceStations = res[0].value;
							self._lastStationsSyncAt = Date.now();
							self.currentData.deviceStations = parsedSt;
							self._mergeDeviceStationsIntoAssoc(self.currentData.mainAssoc, self.currentData.guestAssoc, parsedSt);
							changed = true;
						}
					} catch(e) {}
				}
				if (res[1] && res[1].ok && res[1].value && !res[1].value.code && res[1].value.stdout) {
					try {
						const rawFp = JSON.parse(res[1].value.stdout);
						if (rawFp && typeof rawFp === 'object') {
							const outFp = {};
							Object.keys(rawFp).forEach(function(k) { outFp[String(k).toUpperCase()] = rawFp[k]; });
							self._cachedSlowRaw.fingerprints = res[1].value;
							self._lastFpSyncAt = Date.now();
							self.currentData.deviceFingerprints = outFp;
							changed = true;
						}
					} catch(e) {}
				}
				if (res[2] && res[2].ok && res[2].value && !res[2].value.code && res[2].value.stdout) {
					try {
						const parsedLan = JSON.parse(res[2].value.stdout);
						if (parsedLan && typeof parsedLan === 'object') {
							self._cachedSlowRaw.lanStatus = res[2].value;
							self.currentData.lanStatus = res[2].value;
							if (parsedLan.uplink_dev) self.currentData.apUplink = parsedLan.uplink_dev;
							changed = true;
						}
					} catch(e) {}
				}
				if (res[3] && res[3].ok && res[3].value && !res[3].value.code && res[3].value.stdout) {
					try {
						const parsedPerf = JSON.parse(res[3].value.stdout);
						if (parsedPerf && typeof parsedPerf === 'object') {
							self._cachedSlowRaw.perfStatus = res[3].value;
							self.currentData.perfStatus = parsedPerf;
							changed = true;
						}
					} catch(e) {}
				}
				if (changed && (typeof isPollingSuppressed !== 'function' || !isPollingSuppressed())) {
					self.update(self.currentData);
				}
			}).catch(function() {});
		}, 80);
	},
	load: function() {
		const self = this;
		if (typeof installArkTransactionCoordinator === 'function') {
			installArkTransactionCoordinator();
		}
		// Isola o lote critico rapido (ubus/uci) de chamadas file.exec pesadas (features, device-stations, device-fingerprints)
		// para impedir que o batching automatico do LuCI rpc.js envenene todo o painel com timeout.
		const hasCachedCaps = this._hasValidCachedCaps();
		const fastCorePromise = Promise.all([
			safe(callSystemBoard(), {}),
			Promise.resolve({ results: [] }),
			this.fetchData(true, false, { deferSlowExec: true })
		]);
		if (hasCachedCaps) {
			return Promise.all([fastCorePromise, this.fetchCapabilities()]).then(function(res) {
				self._scheduleDeferredHydration();
				return [res[0][0], res[0][1], res[1], res[0][2]];
			});
		}
		return fastCorePromise.then(function(core) {
			return new Promise(function(resolve) {
				window.setTimeout(resolve, 0);
			}).then(function() {
				return self.fetchCapabilities();
			}).then(function(caps) {
				self._scheduleDeferredHydration();
				return [core[0], core[1], caps, core[2]];
			});
		});
	},
	_isDevicesPanelVisible: function() {
		if (typeof document === 'undefined') return false;
		const sec = document.getElementById('ex-devices-section');
		return !!(sec && !sec.classList.contains('ark-v2-panel-hidden'));
	},
	_isWifiPanelVisible: function() {
		if (typeof document === 'undefined') return false;
		const sec = document.getElementById('ex-wifi-channels-section') || document.getElementById('ex-wifi-clients-summary');
		return !!(sec && !sec.classList.contains('ark-v2-panel-hidden'));
	},
	_getIdleMs: function() {
		if (!this._lastUserActivityAt) return 0;
		return Math.max(0, Date.now() - this._lastUserActivityAt);
	},
	_stopLifecycleTimers: function() {
		if (this.refreshTimer) { window.clearTimeout(this.refreshTimer); this.refreshTimer = null; }
		if (this.clockTimer) { window.clearInterval(this.clockTimer); this.clockTimer = null; }
		if (this._netwatchLiveTimer) { window.clearInterval(this._netwatchLiveTimer); this._netwatchLiveTimer = null; }
		if (this.starlinkTelemetryTimer) { window.clearInterval(this.starlinkTelemetryTimer); this.starlinkTelemetryTimer = null; }
		if (this.starlinkTelemetryStopTimer) { window.clearTimeout(this.starlinkTelemetryStopTimer); this.starlinkTelemetryStopTimer = null; }
		if (this._capsRetryTimer) { window.clearTimeout(this._capsRetryTimer); this._capsRetryTimer = null; }
		if (this._deferredHydrateTimer) { window.clearTimeout(this._deferredHydrateTimer); this._deferredHydrateTimer = null; }
		if (this._lifecycleAbort) {
			try { this._lifecycleAbort.abort(); } catch(e) {}
			this._lifecycleAbort = null;
		}
	},
	fetchData: function(isInitial, fastPollOnly, opts) {
		const self = this;
		const options = opts || {};
		const deferSlowExec = !!options.deferSlowExec;
		const retryCount = options._retryCount || 0;
		const nowMs = Date.now();
		const curEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
		const forceFull = !fastPollOnly || !!isInitial || !this.currentData || !this._cachedSlowRaw || (this._lastSlowEpoch !== curEpoch);
		const needSlow = forceFull || !this._lastSlowSyncAt || ((nowMs - this._lastSlowSyncAt) >= 15000);
		const devicesOpen = !!(this.devicesExpanded() || this._isDevicesPanelVisible());
		const wifiVisible = this._isWifiPanelVisible();
		const needFp = !deferSlowExec && (forceFull || !this._lastFpSyncAt || ((nowMs - this._lastFpSyncAt) >= 30000) || (devicesOpen && !this._wasDevicesOpenForFp));
		const needStations = !deferSlowExec && (forceFull || devicesOpen || !this._lastStationsSyncAt || ((nowMs - this._lastStationsSyncAt) >= 15000));
		const needSurvey = !isInitial && !this.isEconomicHardware(this.currentData) && (forceFull || wifiVisible || !this._lastSurveySyncAt || ((nowMs - this._lastSurveySyncAt) >= 30000));
		const skipIdlePing = !!fastPollOnly && (this._getIdleMs() >= 900000);
		const curNetVals = values((this.currentData || {}).networkConfig);
		const isApMode = (this.capabilities && (this.capabilities.network_mode === 'ap' || this.capabilities.network_mode === 'hub')) ||
			(typeof window !== 'undefined' && window._arkCapabilities && (window._arkCapabilities.network_mode === 'ap' || window._arkCapabilities.network_mode === 'hub')) ||
			isSatelliteOrAp(this.currentData) ||
			(curNetVals && curNetVals.lan && curNetVals.lan.proto === 'dhcp');
		const activeWansList = (this.currentData && (this.currentData.activeWans || getActiveWanList(this.currentData))) || null;
		const activeWansCount = activeWansList ? activeWansList.length : 2;
		const mwanPromise = (!isApMode && activeWansCount > 1 && !deferSlowExec)
			? this._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'mwan-status-fast' ]).then(function(res){
				try {
					const parsed = JSON.parse(res.stdout || '{}');
					if (parsed && parsed.interfaces && Object.keys(parsed.interfaces).length > 0) return parsed;
				} catch(e) {}
				return safe(callMwanStatus(), {});
			}), (this.currentData && this.currentData.mwan) || {}, 10000)
			: Promise.resolve({ ok: true, skipped: true, value: (this.currentData && this.currentData.mwan) || {} });
		const hasNlbwmon = !(this.capabilities && this.capabilities.features && this.capabilities.features.nlbwmon && this.capabilities.features.nlbwmon.active === false);
		const nlbwmonPromise = (!isInitial && !deferSlowExec && hasNlbwmon && (devicesOpen || needSlow))
			? this._safeTracked(fs.exec('/usr/libexec/nlbwmon-action', [ 'download', '-g', 'family,mac,ip', '-o', '-rx_bytes,-tx_bytes' ]).then(function(res) {
				try { return JSON.parse(res.stdout || '{}'); } catch(e) { return { columns: [], data: [] }; }
			}), (this.currentData && this.currentData.traffic) || { columns: [], data: [] }, 10000)
			: Promise.resolve({ ok: true, skipped: true, value: (this.currentData && this.currentData.traffic) || { columns: [], data: [] } });
		const mwanUciPromise = (isApMode || activeWansCount <= 1)
			? Promise.resolve({ ok: true, skipped: true, value: (this.currentData && this.currentData.mwanConfig) || { values: {} } })
			: (needSlow ? this._safeTracked(callUciGet('mwan3'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: (this.currentData && this.currentData.mwanConfig) || { values: {} } }));
		const slowRaw = this._cachedSlowRaw || {};
		const cur = this.currentData || {};
		const hasObjKeys = function(o) { return !!(o && typeof o === 'object' && Object.keys(o).length > 0); };
		const hasUciVals = function(o) { return !!(o && typeof o === 'object' && o.values && Object.keys(o.values).length > 0); };
		const pickObj = function(tracked, prevVal, fallback) {
			if (tracked && tracked.ok && hasObjKeys(tracked.value)) return tracked.value;
			if (tracked && tracked.skipped) return prevVal || fallback;
			return hasObjKeys(prevVal) ? prevVal : fallback;
		};
		const pickUci = function(tracked, prevVal) {
			if (tracked && tracked.ok && hasUciVals(tracked.value)) return tracked.value;
			if (tracked && tracked.skipped) return prevVal || { values: {} };
			return hasUciVals(prevVal) ? prevVal : { values: {} };
		};
		const pickRaw = function(tracked, prevVal) {
			if (tracked && tracked.ok && tracked.value && !tracked.value.code && tracked.value.stdout) return tracked.value;
			if (tracked && tracked.skipped) return prevVal || {};
			return (prevVal && prevVal.stdout) ? prevVal : {};
		};
		const hwInfoPromise = (function() {
			const fallbackHw = function() {
				if (deferSlowExec) return Promise.resolve({ ok: false, value: {} });
				return self._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-hardware-info' ]), {}, 10000);
			};
			if (callArkTurboHwInfo) {
				return self._safeTracked(Promise.resolve().then(function() {
					return callArkTurboHwInfo();
				}).then(function(res) {
					if (res && typeof res === 'object' && Object.keys(res).length > 0 && (res.cpu || res.model || res.ports || res.memory)) {
						return res;
					}
					return fallbackHw().then(function(f) { return f.ok ? f.value : {}; });
				}), {}, 8000);
			}
			return fallbackHw();
		})();
		return Promise.all([
			this._safeTracked(callSystemInfo(), {}), this._safeTracked(callInterfaceDump(), { interface: [] }),
			mwanPromise, this._safeTracked(callDHCPLeases(), { dhcp_leases: [] }),
			needSlow ? this._safeTracked(callUciGet('sqm'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.sqm || { values: {} } }),
			needSlow ? this._safeTracked(callUciGet('qos_equipe'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.qos || { values: {} } }),
			needSlow ? this._safeTracked(callUciGet('wireless'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.wireless || { values: {} } }),
			mwanUciPromise,
			needSlow ? this._safeTracked(callUciGet('equipe_devices'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.names || { values: {} } }),
			needSlow ? this._safeTracked(callUciGet('network'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.networkConfig || { values: {} } }),
			(needSlow && !deferSlowExec) ? this._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'lan-status' ]), {}) : Promise.resolve({ ok: true, skipped: true, value: slowRaw.lanStatus || {} }),
			this._safeTracked(fs.read('/sys/class/thermal/thermal_zone0/temp'), '0'),
			(needSlow && !deferSlowExec) ? this._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-perf-status' ]), {}) : Promise.resolve({ ok: true, skipped: true, value: slowRaw.perfStatus || {} }),
			nlbwmonPromise,
			needSlow ? this._safeTracked(fs.read('/tmp/equipe-traffic-history.csv'), '') : Promise.resolve({ ok: true, skipped: true, value: cur.history || '' }),
			(needSlow || wifiVisible) ? this._safeTracked(callWirelessStatus(), {}) : Promise.resolve({ ok: true, skipped: true, value: cur.wirelessStatus || {} }),
			needSlow ? this._safeTracked(callUciGet('dhcp'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.dhcpConfig || { values: {} } }),
			needSlow ? this._safeTracked(callUciGet('firewall'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.firewallConfig || { values: {} } }),
			needSlow ? this._safeTracked(fs.read('/tmp/equipe-wan-daily.csv'), '') : Promise.resolve({ ok: true, skipped: true, value: cur.wanDaily || '' }),
			needSlow ? this._safeTracked(callHostHints(), {}) : Promise.resolve({ ok: true, skipped: true, value: cur.hostHints || {} }),
			needSlow ? this._safeTracked(fs.read('/proc/net/arp'), '') : Promise.resolve({ ok: true, skipped: true, value: cur.arpTable || '' }),
			hwInfoPromise,
			needSlow ? this._safeTracked(callUciGet('equipe_dashboard'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.equipeDashboardConfig || { values: {} } }),
			needFp ? this._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'device-fingerprints' ]), {}) : Promise.resolve({ ok: true, skipped: true, value: slowRaw.fingerprints || {} }),
			needStations ? this._safeTracked(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'device-stations' ]), {}) : Promise.resolve({ ok: true, skipped: true, value: slowRaw.deviceStations || {} }),
			needSlow ? this._safeTracked(fs.read('/tmp/ark-doctor-last.json'), '') : Promise.resolve({ ok: true, skipped: true, value: slowRaw.doctorLast || '' }),
			needSlow ? this._safeTracked(callUciGet('ark_shaper'), { values: {} }) : Promise.resolve({ ok: true, skipped: true, value: cur.arkShaperConfig || { values: {} } })
		]).then(function(tr) {
			const criticalFailed = (!tr[0].ok || !hasObjKeys(tr[0].value)) ||
				(!tr[1].ok || !Array.isArray((tr[1].value || {}).interface)) ||
				(!tr[9].ok && !hasUciVals(cur.networkConfig));
			if (isInitial && criticalFailed && retryCount < 2) {
				const delayMs = retryCount === 0 ? 300 : 700;
				return new Promise(function(resolve) { window.setTimeout(resolve, delayMs); }).then(function() {
					return self.fetchData(true, false, { deferSlowExec: deferSlowExec, _retryCount: retryCount + 1 });
				});
			}
			const sysObj = pickObj(tr[0], cur.system, {});
			const interfaces = (tr[1].ok && Array.isArray((tr[1].value || {}).interface)) ? tr[1].value : (cur.interfaces || { interface: [] });
			const mwanObj = pickObj(tr[2], cur.mwan, {});
			const leasesObj = (tr[3].ok && tr[3].value && Array.isArray(tr[3].value.dhcp_leases)) ? tr[3].value : (cur.leases || { dhcp_leases: [] });
			const sqmCfg = pickUci(tr[4], cur.sqm);
			const qosCfg = pickUci(tr[5], cur.qos);
			const wirelessCfg = pickUci(tr[6], cur.wireless);
			const mwanCfg = pickUci(tr[7], cur.mwanConfig);
			const namesCfg = pickUci(tr[8], cur.names);
			const networkConfig = pickUci(tr[9], cur.networkConfig);
			const lanStatusRaw = pickRaw(tr[10], slowRaw.lanStatus);
			const tempRaw = tr[11].ok ? tr[11].value : (cur.temperature || '0');
			const perfRaw = pickRaw(tr[12], slowRaw.perfStatus);
			const trafficObj = (tr[13].ok && tr[13].value && Array.isArray(tr[13].value.data)) ? tr[13].value : (cur.traffic || { columns: [], data: [] });
			const historyRaw = tr[14].ok ? tr[14].value : (cur.history || '');
			const wirelessStatusObj = pickObj(tr[15], cur.wirelessStatus, {});
			const dhcpCfg = pickUci(tr[16], cur.dhcpConfig);
			const firewallCfg = pickUci(tr[17], cur.firewallConfig);
			const wanDailyRaw = tr[18].ok ? tr[18].value : (cur.wanDaily || '');
			const hostHintsObj = pickObj(tr[19], cur.hostHints, {});
			const arpRaw = tr[20].ok ? tr[20].value : (cur.arpTable || '');
			const hwRawVal = tr[21].ok ? tr[21].value : {};
			const equipeDashboardConfig = pickUci(tr[22], cur.equipeDashboardConfig);
			const fpRaw = pickRaw(tr[23], slowRaw.fingerprints);
			const stRaw = pickRaw(tr[24], slowRaw.deviceStations);
			const docRaw = tr[25].ok ? tr[25].value : (slowRaw.doctorLast || '');
			const arkShaperCfg = pickUci(tr[26], cur.arkShaperConfig);
			if (needSlow && !deferSlowExec && tr[9].ok) {
				self._lastSlowSyncAt = Date.now();
				self._lastSlowEpoch = curEpoch;
			}
			if (needFp && tr[23].ok && !tr[23].skipped) {
				self._lastFpSyncAt = Date.now();
				self._wasDevicesOpenForFp = devicesOpen;
			}
			if (needStations && tr[24].ok && !tr[24].skipped) self._lastStationsSyncAt = Date.now();
			self._cachedSlowRaw = {
				lanStatus: lanStatusRaw,
				perfStatus: perfRaw,
				fingerprints: fpRaw,
				deviceStations: stRaw,
				doctorLast: docRaw
			};
			const hardwareInfo = (function(){
				if (hwRawVal && typeof hwRawVal === 'object' && typeof hwRawVal.stdout === 'undefined' && (hwRawVal.cpu || hwRawVal.model || hwRawVal.ports || hwRawVal.memory)) {
					return hwRawVal;
				}
				try {
					const parsedHw = JSON.parse((hwRawVal && hwRawVal.stdout) || '{}');
					if (hasObjKeys(parsedHw)) return parsedHw;
				} catch(e){}
				return hasObjKeys(cur.hardwareInfo) ? cur.hardwareInfo : {};
			})();
			const networkValues=values(networkConfig), topology=wifiTopology(wirelessStatusObj, wirelessCfg), lanPorts=lanPortsFromNetwork(networkConfig, hardwareInfo);
			const pingCfg = getPingTargetInfo({ equipeDashboardConfig: equipeDashboardConfig });
			const activeWans=getActiveWanList({networkConfig:networkConfig, interfaces:interfaces});
			const wanDevicesMap={}, wanPhysicalDevicesMap={}, wanPingsMap={};
			const wanPromises=[];
			let lanStatusObj = {};
			try { lanStatusObj = JSON.parse((lanStatusRaw && lanStatusRaw.stdout) || '{}'); } catch(e) {}
			const apUplink = lanStatusObj.uplink_dev || '';
			if (activeWans.length === 0) {
				const lanLive = iface(interfaces, 'lan');
				const lanDevName = lanLive.l3_device || lanLive.device || 'br-lan';
				wanPromises.push(safe(callDeviceStatus(lanDevName),{}).then(function(s){wanDevicesMap['lan']=s;}));
				wanPromises.push(safe(callDeviceStatus('eth0'),{}).then(function(s){wanDevicesMap['eth0']=s;}));
				if (apUplink && apUplink !== lanDevName && apUplink !== 'eth0') {
					wanPromises.push(safe(callDeviceStatus(apUplink),{}).then(function(s){wanDevicesMap[apUplink]=s;}));
				}
			}
			activeWans.forEach(function(w){
				const live=iface(interfaces,w.iface), cfg=networkValues[w.iface]||{};
				const logicalDev=live.l3_device||live.device||cfg.device||w.iface;
				const physicalDev=cfg.device||live.device||logicalDev;
				wanPromises.push(safe(callDeviceStatus(logicalDev),{}).then(function(s){wanDevicesMap[w.iface]=s;}));
				wanPromises.push(safe(callDeviceStatus(physicalDev),{}).then(function(s){wanPhysicalDevicesMap[w.iface]=s;}));
				if(!isInitial && !skipIdlePing && live.up && logicalDev){
					const pingTarget = resolvePingTarget(pingCfg.target, pingCfg.customIp, live, cfg);
					if (pingTarget && !/^-/.test(String(pingTarget))) {
						const isV6 = pingTarget.indexOf(':') !== -1;
						const ip = (live['ipv4-address'] && live['ipv4-address'][0] && live['ipv4-address'][0].address) || '';
						const bindTarget = isV6 ? logicalDev : (ip || logicalDev);
						wanPromises.push(safe(fs.exec('/bin/ping',['-c','1','-W','2','-I',bindTarget,pingTarget]),{}).then(function(p){wanPingsMap[w.iface]=p;}));
					}
				} else if (skipIdlePing && self.currentData && self.currentData.wanPingsMap && self.currentData.wanPingsMap[w.iface]) {
					wanPingsMap[w.iface] = self.currentData.wanPingsMap[w.iface];
				}
			});
			if (needSurvey) self._lastSurveySyncAt = Date.now();
			const canQueryIwInfo = !!(needSlow || wifiVisible) && typeof callIwInfo === 'function' && typeof resolveBandLiveApIfname === 'function';
			const live2Info = canQueryIwInfo ? resolveBandLiveApIfname('2g', wirelessCfg, wirelessStatusObj) : null;
			const live5Info = canQueryIwInfo ? resolveBandLiveApIfname('5g', wirelessCfg, wirelessStatusObj) : null;
			const live6Info = canQueryIwInfo ? resolveBandLiveApIfname('6g', wirelessCfg, wirelessStatusObj) : null;
			if (!topology.survey6 && live6Info && live6Info.ifname) topology.survey6 = live6Info.ifname;
			if (!topology.scan6 && topology.survey6) topology.scan6 = topology.survey6;
			const survey6Dev = topology.survey6 || topology.scan6 || '';
			return Promise.all([
				Promise.all(wanPromises),
				Promise.all(topology.mainIfnames.map(function(n){
					return safe(callAssocList(n), { results: [] }).then(function(res){
						return { ifname: n, meta: (topology.ifaceMeta && topology.ifaceMeta[n]) || {}, results: (res && res.results) || [] };
					});
				})),
				Promise.all(topology.guestIfnames.map(function(n){
					return safe(callAssocList(n), { results: [] }).then(function(res){
						return { ifname: n, meta: (topology.ifaceMeta && topology.ifaceMeta[n]) || {}, results: (res && res.results) || [] };
					});
				})),
				needSurvey ? safe(callSurvey(topology.survey2), { results: [] }) : Promise.resolve((self.currentData && self.currentData.survey2) || { results: [] }),
				needSurvey ? safe(callSurvey(topology.survey5), { results: [] }) : Promise.resolve((self.currentData && self.currentData.survey5) || { results: [] }),
				Promise.all(lanPorts.map(function(port){ return safe(callDeviceStatus(port), {}); })),
				(live2Info && live2Info.ifname) ? safe(callIwInfo(live2Info.ifname), {}) : Promise.resolve((!canQueryIwInfo && self.currentData && self.currentData.iwInfo2) || {}),
				(live5Info && live5Info.ifname) ? safe(callIwInfo(live5Info.ifname), {}) : Promise.resolve((!canQueryIwInfo && self.currentData && self.currentData.iwInfo5) || {}),
				(live6Info && live6Info.ifname) ? safe(callIwInfo(live6Info.ifname), {}) : Promise.resolve((!canQueryIwInfo && self.currentData && self.currentData.iwInfo6) || {}),
				(survey6Dev && needSurvey) ? safe(callSurvey(survey6Dev), { results: [] }) : Promise.resolve((survey6Dev && self.currentData && self.currentData.survey6) || { results: [] })
			]).then(function(x) {
				const deviceStations = (function(){ try { return JSON.parse((stRaw && stRaw.stdout) || '{}'); } catch(e){ return {}; } })();
				self._mergeDeviceStationsIntoAssoc(x[1], x[2], deviceStations);
				const retObj = {
				system:sysObj, interfaces:interfaces, wanDevice:wanDevicesMap.wan||{}, wan2Device:wanDevicesMap.wan2||{}, wanPhysicalDevice:wanPhysicalDevicesMap.wan||{}, wan2PhysicalDevice:wanPhysicalDevicesMap.wan2||{},
				wanDevicesMap:wanDevicesMap, wanPhysicalDevicesMap:wanPhysicalDevicesMap, wanPingsMap:wanPingsMap,
				activeWans: activeWans,
				mwan:mwanObj, leases:leasesObj, mainAssoc:x[1], guestAssoc:x[2],
				survey2:x[3], survey5:x[4], survey6:x[9]||{results:[]}, sqm:sqmCfg, qos:qosCfg, wireless:wirelessCfg, mwanConfig:mwanCfg, names:namesCfg, networkConfig:networkConfig, lanStatus:lanStatusRaw, temperature:tempRaw, pingWan:wanPingsMap.wan||null, pingWan2:wanPingsMap.wan2||null,
				perfStatus: (function(){ try { return JSON.parse((perfRaw && perfRaw.stdout) || '{}'); } catch(e){ return {}; } })(),
				traffic:trafficObj, history:historyRaw, wirelessStatus:wirelessStatusObj, wifiTopology:topology, lanPorts:lanPorts, lanDevices:x[5]||[],
				iwInfo2: x[6] || {}, iwInfo5: x[7] || {}, iwInfo6: x[8] || {},
				dhcpConfig: dhcpCfg, firewallConfig: firewallCfg, wanDaily: wanDailyRaw,
				hostHints: hostHintsObj, arpTable: arpRaw,
				hardwareInfo: hardwareInfo,
				equipeDashboardConfig: equipeDashboardConfig,
				arkShaperConfig: arkShaperCfg,
				deviceFingerprints: (function(){
					try {
						const raw = JSON.parse((fpRaw && fpRaw.stdout) || '{}');
						const out = {};
						if (raw && typeof raw === 'object') {
							Object.keys(raw).forEach(function(k) { out[String(k).toUpperCase()] = raw[k]; });
						}
						return out;
					} catch(e){ return {}; }
				})(),
				deviceStations: deviceStations,
				apUplink: apUplink,
				doctorStatus: (function(){ try { return (docRaw && docRaw.trim()) ? JSON.parse(docRaw) : null; } catch(e){ return null; } })(),
				_initialLoad: !!isInitial,
				timestamp:Date.now()
			};
			if (isInitial) {
				if (!retObj.doctorStatus || (!retObj.doctorStatus.status && !Array.isArray(retObj.doctorStatus.checks))) {
					safe(fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-status']), {}).then(function(res) {
						try {
							const parsed = JSON.parse(res.stdout || '{}');
							if (self.currentData && parsed && (parsed.status || Array.isArray(parsed.checks))) {
								self.currentData.doctorStatus = parsed;
								self.updateDoctorStatus(parsed);
							}
						} catch(e) {}
					});
				}
				const bgPingPromises = [];
				activeWans.forEach(function(w){
					const live=iface(interfaces,w.iface), cfg=networkValues[w.iface]||{};
					const logicalDev=live.l3_device||live.device||cfg.device||w.iface;
					if(live.up && logicalDev){
						const pingTarget = resolvePingTarget(pingCfg.target, pingCfg.customIp, live, cfg);
						if (pingTarget && !/^-/.test(String(pingTarget))) {
							const isV6 = pingTarget.indexOf(':') !== -1;
							const ip = (live['ipv4-address'] && live['ipv4-address'][0] && live['ipv4-address'][0].address) || '';
							const bindTarget = isV6 ? logicalDev : (ip || logicalDev);
							bgPingPromises.push(safe(fs.exec('/bin/ping',['-c','1','-W','2','-I',bindTarget,pingTarget]),{}).then(function(p){
								wanPingsMap[w.iface]=p;
								if(self.currentData && self.currentData.wanPingsMap) self.currentData.wanPingsMap[w.iface]=p;
							}));
						}
					}
				});
				if (bgPingPromises.length > 0) {
					const bgEpoch = (typeof window !== 'undefined' && window._arkTxState) ? window._arkTxState.epoch : 0;
					Promise.all(bgPingPromises).then(function(){
						const nowEpoch = (typeof window !== 'undefined' && window._arkTxState) ? window._arkTxState.epoch : 0;
						if (self.currentData && nowEpoch === bgEpoch && (typeof isPollingSuppressed !== 'function' || !isPollingSuppressed())) {
							self.currentData._initialLoad = false;
							self.update(self.currentData);
						}
					});
				}
			}
			return retObj; });
		});
	},
	fetchDataTimed: function(timeoutMs, fastPollOnly) {
		if (this._inflightFetch) return this._inflightFetch;
		const self = this;
		const p = new Promise(L.bind(function(resolve,reject){
			let done=false;
			const timer=window.setTimeout(function(){if(done)return;done=true;self._inflightFetch=null;reject(new Error(_t('Tempo esgotado ao atualizar o painel')));},timeoutMs||9000);
			this.fetchData(false, !!fastPollOnly).then(function(data){if(done)return;done=true;self._inflightFetch=null;window.clearTimeout(timer);resolve(data);}).catch(function(err){if(done)return;done=true;self._inflightFetch=null;window.clearTimeout(timer);reject(err);});
		},this));
		this._inflightFetch = p;
		return p;
	},
	calculateRates: function(data) {
		const activeWans = getActiveWanList(data);
		let rx = 0, tx = 0, down = 0, up = 0;
		if (activeWans.length > 0) {
			activeWans.forEach(function(w){
				const dev = (data.wanDevicesMap && data.wanDevicesMap[w.iface]) || (w.iface==='wan'?data.wanDevice:(w.iface==='wan2'?data.wan2Device:{})) || {};
				const stats = dev.statistics || {};
				rx += Number(stats.rx_bytes) || 0;
				tx += Number(stats.tx_bytes) || 0;
			});
		} else {
			// Modo Ponto de Acesso (AP Mode): mede o tráfego do uplink ou bridge
			let lanStatus = {};
			try { lanStatus = JSON.parse((data.lanStatus && data.lanStatus.stdout) || '{}'); } catch(e) {}
			const uplink = lanStatus.uplink_dev || data.apUplink || 'eth0';
			let dev = null;
			if (uplink && data.wanDevicesMap && data.wanDevicesMap[uplink]) {
				dev = data.wanDevicesMap[uplink];
			} else if (uplink && data.lanPorts && data.lanDevices) {
				const idx = data.lanPorts.indexOf(uplink);
				if (idx >= 0) dev = data.lanDevices[idx];
			}
			if (!dev) {
				dev = (data.wanDevicesMap && data.wanDevicesMap['lan']) || {};
			}
			const stats = (dev && dev.statistics) || {};
			rx = Number(stats.rx_bytes) || 0;
			tx = Number(stats.tx_bytes) || 0;
		}
		const ifaceKey = activeWans.length > 0 ? activeWans.map(function(w){return w.iface;}).join('+') : ('ap:' + (data.apUplink || 'lan'));
		if (this.previous.ifaceKey && this.previous.ifaceKey !== ifaceKey) {
			this.previous = { timestamp: data.timestamp, rx: rx, tx: tx, ifaceKey: ifaceKey };
			return { down: 0, up: 0, rx: rx, tx: tx };
		}
		if (this.previous.timestamp && data.timestamp > this.previous.timestamp) {
			const e = (data.timestamp - this.previous.timestamp) / 1000;
			if (e > 0 && e <= 30 && rx >= this.previous.rx && tx >= this.previous.tx) {
				down = (rx - this.previous.rx) * 8 / e;
				up = (tx - this.previous.tx) * 8 / e;
			}
		}
		this.previous = { timestamp: data.timestamp, rx: rx, tx: tx, ifaceKey: ifaceKey };
		return { down: down, up: up, rx: rx, tx: tx };
	},
	deviceRates: function(data) {
		const now = trafficMap(data.traffic), out = {}, elapsed = this.trafficAt ? (data.timestamp - this.trafficAt) / 1000 : 0;
		const mainAssoc = assocMap(data.mainAssoc || []), guestAssoc = assocMap(data.guestAssoc || []);
		const wifiAssoc = Object.assign({}, mainAssoc, guestAssoc);

		if (!this.deviceRatesSmoothed) this.deviceRatesSmoothed = {};
		if (!this.wifiPrevious) this.wifiPrevious = {};

		const allMacs = Object.keys(now);
		Object.keys(wifiAssoc).forEach(function(m) {
			if (allMacs.indexOf(m) < 0) allMacs.push(m);
		});

		allMacs.forEach(L.bind(function(mac) {
			const p = this.trafficPrevious[mac];
			const w = wifiAssoc[mac];
			const pw = this.wifiPrevious[mac];

			let instantRx = 0, instantTx = 0;

			// Wi-Fi: AP TX = download do cliente, AP RX = upload do cliente
			if (w && w.rx && w.tx && elapsed > 0) {
				const curWifiRx = Number(w.tx.bytes) || 0;
				const curWifiTx = Number(w.rx.bytes) || 0;
				if (pw) {
					const dRx = Math.max(0, curWifiRx - pw.rx);
					const dTx = Math.max(0, curWifiTx - pw.tx);
					instantRx = (dRx * 8) / elapsed;
					instantTx = (dTx * 8) / elapsed;
				}
				this.wifiPrevious[mac] = { rx: curWifiRx, tx: curWifiTx };
			} else if (now[mac] && p && elapsed > 0) {
				instantRx = Math.max(0, (now[mac].rx - p.rx) * 8 / elapsed);
				instantTx = Math.max(0, (now[mac].tx - p.tx) * 8 / elapsed);
			}

			// Suavização anti-piscamento (mantém a leitura estável na tela)
			const prevSmooth = this.deviceRatesSmoothed[mac] || { rx: 0, tx: 0 };
			let smoothRx = 0, smoothTx = 0;

			if (instantRx > 0) {
				smoothRx = prevSmooth.rx > 0 ? (prevSmooth.rx * 0.35 + instantRx * 0.65) : instantRx;
			} else {
				smoothRx = prevSmooth.rx > 10000 ? prevSmooth.rx * 0.45 : 0;
			}

			if (instantTx > 0) {
				smoothTx = prevSmooth.tx > 0 ? (prevSmooth.tx * 0.35 + instantTx * 0.65) : instantTx;
			} else {
				smoothTx = prevSmooth.tx > 10000 ? prevSmooth.tx * 0.45 : 0;
			}

			this.deviceRatesSmoothed[mac] = { rx: smoothRx, tx: smoothTx };

			const totRx = (now[mac] ? now[mac].rx : 0) || (w && w.tx ? w.tx.bytes : 0);
			const totTx = (now[mac] ? now[mac].tx : 0) || (w && w.rx ? w.rx.bytes : 0);

			out[mac] = {
				rx: smoothRx,
				tx: smoothTx,
				totalRx: totRx,
				totalTx: totTx
			};
		}, this));

		this.trafficPrevious = now;
		this.trafficAt = data.timestamp;

		// Poda defensiva de MACs inativos para evitar vazamento de memória (ARK-19)
		if (this.deviceRatesSmoothed) {
			Object.keys(this.deviceRatesSmoothed).forEach(function(m) {
				if (allMacs.indexOf(m) < 0) delete this.deviceRatesSmoothed[m];
			}, this);
		}
		if (this.wifiPrevious) {
			Object.keys(this.wifiPrevious).forEach(function(m) {
				if (!wifiAssoc[m]) delete this.wifiPrevious[m];
			}, this);
		}
		return out;
	},
	devicesExpanded: function() {
		const details=document.getElementById('ex-device-details');
		return !!(details&&details.open);
	},
	isEconomicHardware: function(data) {
		const hw = (data && data.hardwareInfo) || (this.currentData && this.currentData.hardwareInfo) || {};
		const cpu = hw.cpu || {};
		const silicon = hw.silicon || {};
		const mem = (data && data.system && data.system.memory) || (this.currentData && this.currentData.system && this.currentData.system.memory) || {};
		const totalMemMb = (Number(mem.total) || 0) / (1024 * 1024);

		if (cpu.cores === 1) return true;
		if (cpu.arch && cpu.arch.indexOf('mips') >= 0) return true;
		if (silicon.class === 'mips_legacy') return true;
		if (cpu.freq_mhz && cpu.freq_mhz < 1000) return true;
		if (totalMemMb > 0 && totalMemMb <= 140) return true;
		return false;
	},
	adaptiveRefreshSeconds: function(data) {
		const idleMs = this._getIdleMs();
		if (idleMs >= 900000) return 30;
		if (idleMs >= 180000) return 10;
		if (this.isEconomicHardware(data)) {
			return 5;
		}
		if (!this.devicesExpanded()) return 3;
		const mem = (data && data.system && data.system.memory) || {}, total = Number(mem.total) || 0, free = Number(mem.available || mem.free) || 0, mib = 1024 * 1024;
		if (total >= 224 * mib && free >= 96 * mib) return 2;
		if (total >= 96 * mib && free >= 40 * mib) return 2;
		return 3;
	},
	updateRefreshSummary: function(data) {
		const isEco = this.isEconomicHardware(data);
		const sec = this.adaptiveRefreshSeconds(data);
		const idleMs = this._getIdleMs();
		const suffix = this.devicesExpanded() ? (' • ' + _t('lista aberta')) : '';
		let modeTag = '';
		if (idleMs >= 900000) {
			modeTag = ' • ' + _t('modo vigília');
		} else if (idleMs >= 180000) {
			modeTag = ' • ' + _t('modo repouso');
		} else if (isEco) {
			modeTag = ' • ' + _t('modo econômico');
		} else if (data && data.hardwareInfo && data.hardwareInfo.cpu && data.hardwareInfo.cpu.cores >= 4 && sec <= 3) {
			modeTag = ' • ' + _t('modo turbo');
		}
		const baseSummary = (sec === 1
			? _t('sessão de 12 horas • atualização a cada %s segundo')
			: _t('sessão de 12 horas • atualização a cada %s segundos')
		).replace('%s', String(sec));
		text('ex-refresh-summary', baseSummary + modeTag + suffix);
	},
	scheduleAdaptiveRefresh: function(delay) {
		if(this.refreshTimer){window.clearTimeout(this.refreshTimer);this.refreshTimer=null;}
		if (this.dashboardRoot && typeof document !== 'undefined' && document.body && !document.body.contains(this.dashboardRoot)) {
			this._stopLifecycleTimers();
			return;
		}
		const isHiddenInit = (typeof document !== 'undefined' && document.hidden);
		let wait = delay != null ? delay : (this.currentData ? this.adaptiveRefreshSeconds(this.currentData) * 1000 : 3000);
		if (isHiddenInit && wait < 25000) wait = 25000;
		this.refreshTimer=window.setTimeout(L.bind(function(){
			if (this.dashboardRoot && typeof document !== 'undefined' && document.body && !document.body.contains(this.dashboardRoot)) {
				this._stopLifecycleTimers();
				return;
			}
			if (typeof location !== 'undefined' && location.pathname.indexOf('/equipe-dashboard') === -1 && location.pathname.indexOf('/admin/status/overview') === -1) {
				return;
			}
			if (typeof document !== 'undefined' && document.hidden) {
				this.refreshPaused = true;
				const hiddenNow = Date.now();
				if (this._lastHiddenPollAt && (hiddenNow - this._lastHiddenPollAt) < 25000) {
					this.scheduleAdaptiveRefresh(Math.max(25000 - (hiddenNow - this._lastHiddenPollAt), 25000));
					return;
				}
				this._lastHiddenPollAt = hiddenNow;
			} else {
				this.refreshPaused = false;
				this._lastHiddenPollAt = 0;
			}
			if (typeof isPollingSuppressed === 'function' && isPollingSuppressed()) {
				this.scheduleAdaptiveRefresh(1200);
				return;
			}
			const pollEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
			this.fetchDataTimed(9000, true).then(L.bind(function(data){
				const curEpoch = (typeof window !== 'undefined' && window._arkTxState && window._arkTxState.epoch) || 0;
				if ((typeof isPollingSuppressed === 'function' && isPollingSuppressed()) || curEpoch !== pollEpoch) {
					this.scheduleAdaptiveRefresh(1500);
					return;
				}
				this.update(data);
				this.scheduleAdaptiveRefresh(typeof document !== 'undefined' && document.hidden ? 25000 : undefined);
			},this)).catch(L.bind(function(){
				this.scheduleAdaptiveRefresh(typeof document !== 'undefined' && document.hidden ? 25000 : 3000);
			},this));
		},this),Math.max(250,wait));
	},

	update: function(data) {
		this.currentData=data; this.updateRefreshSummary(data); const r=this.calculateRates(data), dr=this.deviceRates(data); this.lastDeviceRates=dr; const wan=iface(data.interfaces,'wan'), mi=data.mwan.interfaces||{}, sqm=values(data.sqm), qosValues=values(data.qos), qos=qosValues.main||{}, qosGuest=qosValues.guest||{};
		let lanStatus={};try{lanStatus=JSON.parse((data.lanStatus&&data.lanStatus.stdout)||'{}');}catch(e){}
		text('ex-download',formatRate(r.down)); text('ex-upload',formatRate(r.up)); text('ex-down-total',_t('Total recebido: %s').replace('%s',formatBytes(r.rx))); text('ex-up-total',_t('Total enviado: %s').replace('%s',formatBytes(r.tx)));
		const activeWans=getActiveWanList(data);
		const wanDaily={};
		String(data.wanDaily||'').trim().split(/\n/).forEach(function(line){const p=line.split(',');if(p.length<4)return;const rx=Number(p[2]),tx=Number(p[3]);if(!p[1]||!isFinite(rx)||!isFinite(tx))return;wanDaily[p[1]]={rx:rx,tx:tx,date:p[0]};});
		activeWans.forEach(L.bind(function(w){
			const i = iface(data.interfaces, w.iface);
			const d = (data.wanDevicesMap && data.wanDevicesMap[w.iface]) || (w.iface==='wan'?data.wanDevice:(w.iface==='wan2'?data.wan2Device:{})) || {};
			const phy = (data.wanPhysicalDevicesMap && data.wanPhysicalDevicesMap[w.iface]) || (w.iface==='wan'?data.wanPhysicalDevice:(w.iface==='wan2'?data.wan2PhysicalDevice:d)) || d;
			const m = (data.mwan && data.mwan.interfaces && data.mwan.interfaces[w.iface]) || {};
			const ping = (i.up && data.wanPingsMap && data.wanPingsMap[w.iface]) ? parsePing(data.wanPingsMap[w.iface]) : null;
			const cfg = (values(data.networkConfig)[w.iface]) || {};
			this.updateWan('ex-' + w.domId, i, d, phy, m, ping, cfg, wanDaily[w.iface]||null);
		}, this));
		(data.lanPorts||[]).forEach(L.bind(function(port,idx){
			let dev = (data.lanDevices||[])[idx] || {};
			if (data.hardwareInfo && data.hardwareInfo.ports) {
				const hw = getPortMeta(data, port);
				if (hw) {
					dev = Object.assign({}, dev, {
						carrier: (hw.carrier !== undefined ? !!hw.carrier : !!dev.carrier),
						speed: hw.speed || dev.speed,
						speed_mbps: hw.speed_mbps || dev.speed_mbps,
						duplex: hw.duplex || dev.duplex,
						max_speed: hw.max_speed,
						max_speed_mbps: hw.max_speed_mbps,
						link_degraded: hw.link_degraded,
						bus: hw.bus
					});
				}
			}
			this.updateLan('ex-lan-'+portDomId(port), dev);
		},this));
		if (isSatelliteOrAp(data)) {
			let lanStatus = {};
			try { lanStatus = JSON.parse((data.lanStatus && data.lanStatus.stdout) || '{}'); } catch(e) {}
			const uplink = lanStatus.uplink_dev || data.apUplink || 'eth0';
			const dev = (data.wanDevicesMap && (data.wanDevicesMap[uplink] || data.wanDevicesMap['eth0'] || data.wanDevicesMap['lan'])) || {};
			const hwPorts = (data.hardwareInfo && data.hardwareInfo.ports) || {};
			const hw = hwPorts[uplink] || hwPorts.eth0 || {};
			const isLinkUp = !!(dev.carrier || hw.carrier || (dev.speed && dev.speed !== '0'));
			const speedStr = (hw.speed || dev.speed || '1000') + ' Mbps';
			const duplexStr = hw.duplex || dev.duplex || 'Full duplex';
			setPill('ex-ap-uplink-status', isLinkUp ? 'online' : 'offline', isLinkUp ? _t('CONECTADO') : _t('SEM CABO'));
			text('ex-ap-uplink-mode', _t('Ponto de Acesso (Ponte L2 transparente)'));
			const gwIp = lanStatus.gateway || (data.networkConfig && data.networkConfig.values && data.networkConfig.values.lan && data.networkConfig.values.lan.gateway) || '192.168.73.1';
			const localIp = (data.networkConfig && data.networkConfig.values && data.networkConfig.values.lan && data.networkConfig.values.lan.ipaddr) || '192.168.73.2';
			text('ex-ap-uplink-gw', gwIp + ' (' + _t('Roteador Mestre') + ')');
			text('ex-ap-uplink-ip', localIp);
			text('ex-ap-uplink-port', (uplink === 'eth0' ? _t('Porta 2.5 Gbps (eth0)') : uplink) + ' • ' + (hw.max_speed || '2.5G'));
			text('ex-ap-uplink-link', isLinkUp ? (speedStr + ' • ' + duplexStr) : _t('sem link físico'));
			const stats = dev.statistics || {};
			text('ex-ap-uplink-rx-day', formatBytes(Number(stats.rx_bytes) || 0));
			text('ex-ap-uplink-tx-day', formatBytes(Number(stats.tx_bytes) || 0));
			const uptimeSec = (data.system && data.system.uptime) || 0;
			text('ex-ap-uplink-uptime', formatUptime(uptimeSec));
		}
		const mwanRunning=Object.keys(mi).some(function(k){return !!mi[k].running;});
		const activeWanLabels=[];
		activeWans.forEach(function(w){
			const i = iface(data.interfaces, w.iface);
			const m = mi[w.iface];
			const isOnline = mwanRunning ? (m && m.status === 'online') : !!i.up;
			if (isOnline) activeWanLabels.push(w.label);
		});
		if (isSatelliteOrAp(data)) {
			const lanLive = iface(data.interfaces, 'lan');
			const isOnline = !!(lanLive && lanLive.up);
			setPill('ex-global-status', isOnline ? 'online' : 'offline', isOnline ? _t('MODO AP • ATIVO') : _t('SEM CONEXÃO'));
		} else {
			const hasOnlineWan = activeWanLabels.length > 0;
			setPill('ex-global-status', hasOnlineWan ? 'online' : 'offline', hasOnlineWan ? _t('%s ATIVA').replace('%s', activeWanLabels.join(' + ')) : _t('SEM INTERNET'));
		}
		const sf=this.feature('speedify')||{}, sfTop=document.getElementById('ex-speedify-top');
		if(sfTop){
			const sfDesired = String(sf.desired_state || '') === 'connected';
			const sfConnected = sf.state === 'CONNECTED' || sf.state === 'CONNECTING';
			const sfShouldShow = sfDesired || sfConnected;
			sfTop.style.display = sfShouldShow ? 'flex' : 'none';
			if (sfShouldShow) {
				sfTop.className = 'ex-hero-speedify ' + (sfConnected ? 'online' : 'standby');
				sfTop.replaceChildren(
					E('span',{},['Speedify']),
					E('strong',{},[sfConnected ? _t('CONECTADO') : _t(sf.state || 'INICIANDO')]),
					E('small',{},[speedifyModeLabel(sf.runtime_mode || sf.bonding_mode) + ' • IP ' + (sf.tunnel_ip || '—')])
				);
			}
		}
		const isApLan = isSatelliteOrAp(data) || lanStatus.network_mode === 'ap' || lanStatus.network_mode === 'hub';
		let dhcpDisplay = '—';
		if (isApLan) {
			dhcpDisplay = (isHubMode(data) || lanStatus.network_mode === 'hub')
				? _t('Desativado (Modo HUB / Switch)')
				: _t('Desativado (Modo Ponto de Acesso)');
		} else if (lanStatus.dhcp_enabled === false || lanStatus.dhcp_disabled === true) {
			dhcpDisplay = _t('Desativado (IP Fixo)');
		} else if (lanStatus.dhcp_start && lanStatus.dhcp_end) {
			dhcpDisplay = lanStatus.dhcp_start + ' → ' + lanStatus.dhcp_end;
		}
		text('ex-lan-ip', lanStatus.ipaddr || '—');
		text('ex-lan-dhcp', dhcpDisplay);
		text('ex-lan-mask', lanStatus.netmask || '—');
		text('ex-lan-dns', Array.isArray(lanStatus.dns) && lanStatus.dns.length ? lanStatus.dns.join('  •  ') : _t('Sem DNS fixo'));
		const v6Mode = lanStatus.ipv6_mode || (data.equipeDashboardConfig && data.equipeDashboardConfig.values && data.equipeDashboardConfig.values.ipv6 && data.equipeDashboardConfig.values.ipv6.mode) || 'dual_stack';
		const isRelay = lanStatus.ipv6_relay === '1' || (data.dhcpConfig && data.dhcpConfig.values && data.dhcpConfig.values.lan && data.dhcpConfig.values.lan.ndp === 'relay');
		const isIpv6Disabled = v6Mode === 'ipv4_only' || (lanStatus.ipv6_label && String(lanStatus.ipv6_label).indexOf('Desativado') !== -1);
		let ipv6Label = lanStatus.ipv6_label ? _t(lanStatus.ipv6_label) : '';
		if (isRelay) {
			ipv6Label = _t('Cascata (NDP Relay)');
		} else if (v6Mode === 'nptv6') {
			ipv6Label = _t('NPTv6 Inteligente (Multi-WAN)');
		} else if (v6Mode === 'ipv6_clat') {
			ipv6Label = _t('WAN 100% IPv6 + LAN IPv4 (Anycast)');
		} else if (v6Mode === 'selective') {
			ipv6Label = _t('IPv6 Seletivo por MAC');
		} else if (v6Mode === 'ipv4_only') {
			ipv6Label = _t('Desativado (IPv4 Puro)');
		} else if (v6Mode === 'ipv6_only') {
			ipv6Label = _t('IPv6-Only (Futurista)');
		} else if (!lanStatus.ipv6_label || lanStatus.ipv6_label === 'Pilha Dupla Global') {
			ipv6Label = _t('Pilha Dupla Global');
		}
		text('ex-lan-ipv6', ipv6Label);

		let ipv6Prefix = '—';
		const lanIface = iface(data.interfaces, 'lan');
		const wan6Iface = iface(data.interfaces, 'wan6');
		let pubPrefix = '';
		let ulaPrefix = lanStatus.ula_prefix || (data.networkConfig && data.networkConfig.values && data.networkConfig.values.globals && data.networkConfig.values.globals.ula_prefix) || '';
		if (lanIface && Array.isArray(lanIface['ipv6-prefix-assignment'])) {
			lanIface['ipv6-prefix-assignment'].forEach(function(pa) {
				const addr = String(pa.address || '');
				if (addr.indexOf('fd') === 0 || addr.indexOf('fc') === 0) {
					if (!ulaPrefix) ulaPrefix = addr + '/' + (pa.mask || 64);
				} else if (!pubPrefix && addr) {
					pubPrefix = addr + '/' + (pa.mask || 64);
				}
			});
		}
		if (!pubPrefix && wan6Iface && Array.isArray(wan6Iface['ipv6-prefix']) && wan6Iface['ipv6-prefix'].length > 0) {
			const wp = wan6Iface['ipv6-prefix'][0];
			pubPrefix = (wp.address || '') + '/' + (wp.mask || 64);
		}
		if (!pubPrefix && lanStatus.prefix_delegated) {
			pubPrefix = lanStatus.prefix_delegated;
		}

		if (isRelay) {
			ipv6Prefix = pubPrefix ? _t('Repasse NDP • %s').replace('%s', pubPrefix) : _t('Repasse NDP WAN ⇄ LAN');
		} else if (isIpv6Disabled) {
			ipv6Prefix = _t('Desativado');
		} else if (v6Mode === 'nptv6') {
			ipv6Prefix = (ulaPrefix || 'fd73:0192:0168::/48') + ' (NPTv6 1:1)';
		} else if (v6Mode === 'ipv6_clat') {
			ipv6Prefix = (pubPrefix || ulaPrefix || 'WAN IPv6') + ' (Anycast / 464XLAT)';
		} else if (v6Mode === 'selective') {
			ipv6Prefix = pubPrefix ? (pubPrefix + ' (' + _t('Seletivo') + ')') : (ulaPrefix ? (ulaPrefix + ' (ULA)') : _t('Sem prefixo da operadora'));
		} else {
			ipv6Prefix = pubPrefix || (ulaPrefix ? (ulaPrefix + ' (' + _t('ULA Local') + ')') : _t('Sem prefixo da operadora'));
		}
		text('ex-lan-ipv6-prefix', ipv6Prefix);
		const igmpActive = !!lanStatus.igmp_snooping;
		const igmpToggle = document.getElementById('ex-lan-igmp-toggle');
		if (igmpToggle && !igmpToggle.disabled) {
			igmpToggle.checked = igmpActive;
		}
		text('ex-lan-igmp-state', igmpActive ? _t('ATIVO') : _t('DESLIGADO'));
		setPill('ex-lan-igmp-pill', igmpActive ? 'online' : 'standby', igmpActive ? _t('ATIVO (PROTEGIDO)') : _t('DESATIVADO'));
		const igmpDescEl = document.getElementById('ex-lan-igmp-desc');
		if (igmpDescEl) {
			igmpDescEl.textContent = igmpActive
				? _t('Ativado • Tráfego multicast (IPTV/AirPlay) filtrado e direcionado apenas aos dispositivos solicitantes, protegendo o Wi-Fi contra saturação.')
				: _t('Desativado • Tráfego multicast transmitido em broadcast para todas as portas e antenas Wi-Fi (pode causar lentidão em streaming/IPTV).');
		}
		const lanPrefix=prefix24(lanStatus.ipaddr), guestPrefix=prefix24(((values(data.networkConfig).guest)||{}).ipaddr);
		const leases=data.leases.dhcp_leases||[], main=assocMap(data.mainAssoc), guest=assocMap(data.guestAssoc);
		const isApOrSecondary = isSatelliteOrAp(data);
		const devStats = data.deviceStations || {};
		const mainWifiCount = (devStats.main_wifi_count != null && devStats.main_wifi_count > Object.keys(main).length) ? devStats.main_wifi_count : Object.keys(main).length;
		const guestWifiCount = (devStats.guest_wifi_count != null && devStats.guest_wifi_count > Object.keys(guest).length) ? devStats.guest_wifi_count : Object.keys(guest).length;
		const wiredDevCount = (devStats.total_wired_count != null) ? devStats.total_wired_count : 0;
		const wiredList = Array.isArray(devStats.wired) ? devStats.wired : null;
		const mainWiredOnline = wiredList ? wiredList.filter(function(d){ return d && !d.is_guest; }).length : wiredDevCount;
		const guestWiredOnline = wiredList ? wiredList.filter(function(d){ return d && !!d.is_guest; }).length : 0;
		const wiredCount = mainWiredOnline;
		this._lastWifiClientsCount = mainWifiCount + guestWifiCount;

		const wiredTag = function(n) { return n > 0 ? (' • ' + _t('%s no cabo').replace('%s', String(n))) : ''; };
		if (isApOrSecondary) {
			const totalLocal = mainWifiCount + wiredCount;
			text('ex-main-clients', totalLocal);
			text('ex-main-wifi', (mainWifiCount === 1 ? _t('%s conectado no Wi-Fi') : _t('%s conectados no Wi-Fi')).replace('%s', String(mainWifiCount)) + wiredTag(wiredCount));
			text('ex-guest-clients', guestWifiCount + guestWiredOnline);
			text('ex-guest-wifi', (guestWifiCount === 1 ? _t('%s conectado no Wi-Fi') : _t('%s conectados no Wi-Fi')).replace('%s', String(guestWifiCount)) + wiredTag(guestWiredOnline));
		} else {
			const totalMain = mainWifiCount + wiredCount;
			const totalGuest = guestWifiCount + guestWiredOnline;
			text('ex-main-clients', totalMain);
			text('ex-main-wifi', _t('%s no Wi-Fi').replace('%s', String(mainWifiCount)) + wiredTag(wiredCount));
			text('ex-guest-clients', totalGuest);
			text('ex-guest-wifi', _t('%s no Wi-Fi').replace('%s', String(guestWifiCount)) + wiredTag(guestWiredOnline));
		}
		const hwInfo=data.hardwareInfo||{}, cpuInfo=hwInfo.cpu||{}, thermalSensors=hwInfo.thermal_sensors||[], storageInfo=hwInfo.storage||{};
		const mem=data.system.memory||{}, perf=data.perfStatus||{}, root=(data.system.root&&Number(data.system.root.total)>0)?data.system.root:{total:perf.root_total_kb||0,used:perf.root_used_kb||0,free:perf.root_avail_kb||0}, memFree=mem.available||mem.free||0, memUsed=Math.max(0,(mem.total||0)-memFree), rootTotalBytes=(Number(root.total)||0)*1024, rootUsedBytes=(Number(root.used)||0)*1024, mu=mem.total?100*memUsed/mem.total:0, du=root.total?100*root.used/root.total:0, load=data.system.load&&data.system.load[0]!=null?data.system.load[0]/65535:0;
		let temp=parseInt(data.temperature,10)/1000;
		if((!isFinite(temp)||temp<=0)&&thermalSensors.length>0){temp=thermalSensors[0].temp_c;}
		const cpuFreqStr=cpuInfo.freq_str||((this.capabilities&&this.capabilities.hardware&&this.capabilities.hardware.cpu_freq_str)||'');
		const cpuCores=cpuInfo.cores||((this.capabilities&&this.capabilities.hardware&&this.capabilities.hardware.cpu_cores)||1);
		const cpuUsage=(cpuInfo.usage_pct!=null)?cpuInfo.usage_pct:0;
		text('ex-cpu',cpuFreqStr?(_t(cpuFreqStr)+' ('+cpuCores+'c)'):_t('%s Núcleos').replace('%s',String(cpuCores)));
		text('ex-cpu-detail',_t('%s% em uso • %s').replace('%s',String(cpuUsage)).replace('%s',cpuInfo.arch_desc?_t(cpuInfo.arch_desc):'CPU'));
		const cb=document.getElementById('ex-cpu-bar');if(cb)cb.style.width=Math.min(100,Math.max(2,cpuUsage))+'%';
		const coresWrap=document.getElementById('ex-cpu-cores');
		if(coresWrap){
			const perCore=Array.isArray(cpuInfo.per_core)?cpuInfo.per_core:[];
			if(perCore.length>1){
				coresWrap.style.display='flex';
				coresWrap.replaceChildren.apply(coresWrap,perCore.map(function(val,idx){
					const n=Math.max(0,Math.min(100,Number(val)||0));
					const clr=n>=85?'#ef4444':(n>=65?'#f59e0b':'#10b981');
					return E('span',{class:'ex-cpu-core-chip',style:'--core-color:'+clr+';'},[E('i',{}),'C'+idx+' '+n+'%']);
				}));
			}else{
				coresWrap.style.display='none';
			}
		}
		const akTop=document.getElementById('ex-ark-kernel-top');
		if(akTop){
			const ak=hwInfo.ark_kernel||{};
			if(ak.custom){
				const isPaused=String(ak.accel||'')==='off';
				akTop.style.display='inline-flex';
				akTop.className='ex-hero-speedify '+(isPaused?'standby':'online')+' ex-hero-kernel-chip';
				const kVerRaw=String(hwInfo.kernel||(this.board&&this.board.kernel)||'').split('-')[0].trim();
				text('ex-ark-kernel-top-state',isPaused?_t('STOCK A/B'):(kVerRaw?('CUSTOM '+kVerRaw):'CUSTOM'));
				if(isPaused){
					text('ex-ark-kernel-top-caps',_t('Acelerações pausadas'));
				}else{
					const caps=[];
					if(ak.cake_mq_safe)caps.push('cake_mq');
					if(ak.sfo_post_ifb)caps.push(_t('SFO pós-IFB'));
					if(ak.direct_xmit)caps.push('Direct-Xmit');
					if(ak.mtk_wan_tx_mq)caps.push((Number(ak.mtk_wan_tx_queues)>0?String(ak.mtk_wan_tx_queues)+'× ':'')+'WAN TX');
					if(ak.btf)caps.push('BTF/eBPF');
					if(ak.pppoe_rcu&&caps.length<3)caps.push('PPPoE RCU');
					text('ex-ark-kernel-top-caps',caps.length?caps.join(' • '):_t('Kernel otimizado'));
				}
			}else{
				akTop.style.display='none';
			}
		}
		text('ex-uptime',formatUptime(data.system.uptime));
		const tempCrit = (thermalSensors.length && Number(thermalSensors[0].crit_c)) ? Number(thermalSensors[0].crit_c) : 90;
		const tempWarn = (thermalSensors.length && Number(thermalSensors[0].warn_c)) ? Number(thermalSensors[0].warn_c) : 75;
		const isTempCrit = isFinite(temp) && temp >= tempCrit;
		const isTempWarn = isFinite(temp) && temp >= tempWarn;
		text('ex-temperature',isFinite(temp)?temp.toFixed(0)+' °C':(thermalSensors.length?thermalSensors[0].temp_c+' °C':'—'));
		const tempEl=document.getElementById('ex-temperature');if(tempEl&&isFinite(temp)){tempEl.style.color=isTempCrit?'#ef4444':(isTempWarn?'#f59e0b':'');}
		if(isTempCrit){text('ex-temperature-detail',_t('Temperatura crítica'));}
		else if(isTempWarn){text('ex-temperature-detail',_t('Temperatura elevada'));}
		else if(thermalSensors.length>1){text('ex-temperature-detail',_t('%s sensores • estável').replace('%s',String(thermalSensors.length)));}
		else if(isFinite(temp)){text('ex-temperature-detail',_t('Sensor de CPU • estável'));}
		else{text('ex-temperature-detail',_t('Sem sensor térmico'));}
		text('ex-memory',mu.toFixed(0)+'%');
		text('ex-memory-detail',_t('livre %s / total %s').replace('%s',formatBytes(memFree)).replace('%s',formatBytes(mem.total||0)));
		text('ex-load',load.toFixed(2));
		const loadDetail=(data.system.load&&data.system.load.length>=3)?('1m: '+(data.system.load[0]/65535).toFixed(2)+'  5m: '+(data.system.load[1]/65535).toFixed(2)+'  15m: '+(data.system.load[2]/65535).toFixed(2)):_t('estabilidade do sistema');
		text('ex-load-detail',loadDetail);
		const flashLabel=storageInfo.flash_type?_t(storageInfo.flash_type):_t('Flash Interna');
		text('ex-storage',du.toFixed(0)+'%');
		text('ex-storage-detail',_t('%s • livre %s').replace('%s',flashLabel).replace('%s',formatBytes(Math.max(0,rootTotalBytes-rootUsedBytes))));
		const mb=document.getElementById('ex-memory-bar'),db=document.getElementById('ex-storage-bar');
		if(mb)mb.style.width=Math.min(100,mu)+'%';
		if(db)db.style.width=Math.min(100,du)+'%';
		const healthWarning=isTempCrit||mu>=85||du>=85||load>=1.5;
		setPill('ex-health-status',healthWarning?'standby':'online',healthWarning?_t('ATENÇÃO'):_t('NORMAL'));
		const qosWanProfiles=sqmWanProfiles(data), qe=(typeof this.isGamerSqmEnabled==='function')?this.isGamerSqmEnabled(data):qosWanProfiles.some(function(profile){return !!(sqm[profile.section]&&sqm[profile.section].enabled==='1');}), qosToggle=document.getElementById('ex-qos-toggle'), qosToggleState=document.getElementById('ex-qos-toggle-state');
		const wfToggle=document.getElementById('ex-qos-waveform-aplus-toggle'), wfToggleState=document.getElementById('ex-qos-waveform-aplus-state');
		const isWfAplus=!qosWanProfiles.some(function(profile){return !!(sqm[profile.section]&&sqm[profile.section].waveform_aplus==='0');});
		const eqVals = values(data.equipeDashboardConfig);
		const gpToggle=document.getElementById('ex-qos-gaming-ports-toggle'), gpToggleState=document.getElementById('ex-qos-gaming-ports-state');
		const isGamingPorts=!qosWanProfiles.some(function(profile){return !!(sqm[profile.section]&&sqm[profile.section].gaming_ports==='0');})&&!((eqVals.settings&&eqVals.settings.sqm_gaming_ports==='0'));
		const psToggle=document.getElementById('ex-qos-packet-steering-toggle'), psToggleState=document.getElementById('ex-qos-packet-steering-state');
		const isPacketSteering=!qosWanProfiles.some(function(profile){return !!(sqm[profile.section]&&sqm[profile.section].packet_steering==='0');})&&!((eqVals.settings&&eqVals.settings.sqm_packet_steering==='0'));
		if (typeof this.syncGamerSqmUi === 'function') this.syncGamerSqmUi(data);
		const clatWarnEl=document.getElementById('ex-qos-clat-warning');
		const curIpv6Mode=(eqVals.ipv6&&eqVals.ipv6.mode)||'';
		if(clatWarnEl)clatWarnEl.style.display=(!isSatelliteOrAp(data)&&curIpv6Mode==='ipv6_clat')?'flex':'none';
		const activeSqmEng=(typeof this.resolveSqmEngine==='function')?this.resolveSqmEngine(data):(qosWanProfiles.some(function(profile){const q=sqm[profile.section];return !!(q&&(q.ark_engine==='hfsc_fq_codel'||q.script==='ark_hfsc_fqcodel.qos'));})?'hfsc_fq_codel':'cake');
		const isArkShaperEngine=(activeSqmEng==='ark_shaper');
		const isHfscEngine=(activeSqmEng==='hfsc_fq_codel');
		const isCakeEngine=(activeSqmEng==='cake');
		const arkShaperCapable=(typeof this.isArkShaperCapable==='function')?this.isArkShaperCapable(data):false;
		const engBtnCake=document.getElementById('ex-qos-engine-btn-cake'), engBtnHfsc=document.getElementById('ex-qos-engine-btn-hfsc'), engBtnArk=document.getElementById('ex-qos-engine-btn-arkshaper'), engPill=document.getElementById('ex-qos-engine-active-pill'), engSelTitle=document.getElementById('ex-qos-engine-selector-title');
		const isSat = isSatelliteOrAp(data);
		if (isSat) {
			setPill('ex-qos-status', 'standby', _t('MESTRE GERENCIA'));
			if (qosToggle) { qosToggle.checked = false; qosToggle.disabled = true; qosToggle.title = _t('SQM / CAKE é exclusivo do Roteador Mestre em Modo Ponto de Acesso (AP).'); }
			if (qosToggleState) qosToggleState.textContent = _t('MESTRE GERENCIA');
			if (wfToggle) { wfToggle.checked = false; wfToggle.disabled = true; }
			if (gpToggle) { gpToggle.checked = false; gpToggle.disabled = true; }
			if (psToggle) { psToggle.checked = false; psToggle.disabled = true; }
		} else {
			setPill('ex-qos-status',qe?'online':'standby',qe?(isArkShaperEngine?_t('ATIVO • ARK Shaper v2'):(isHfscEngine?_t('ATIVO • HFSC + FQ-CoDel'):_t('ATIVO • CAKE'))):_t('DESLIGADO'));
			const qosCardHeading=document.getElementById('ex-qos-card-heading');
			if(qosCardHeading)qosCardHeading.textContent=isArkShaperEngine?_t('SQM / QoS (ARK Shaper v2 eBPF)'):(isHfscEngine?_t('SQM / QoS (HFSC + FQ-CoDel Turbo)'):_t('SQM / QoS (CAKE Layer Cake)'));
			if(engSelTitle)engSelTitle.textContent=arkShaperCapable?_t('⚙️ Motor de QoS (Escolha entre as 3 Opções):'):_t('⚙️ Motor de QoS (Escolha entre as 2 Opções):');
			if(qosToggle&&!this._sqmToggleBusy){qosToggle.checked=qe;qosToggle.disabled=false;}
			if(qosToggleState&&!this._sqmToggleBusy)qosToggleState.textContent=qe?_t('Ligado'):_t('Desativado');
			if(wfToggle&&!wfToggle.disabled){wfToggle.checked=isWfAplus;}
			if(wfToggleState){wfToggleState.textContent=isWfAplus?_t('Sobrepõe Ajustes'):_t('Manual');wfToggleState.style.color=isWfAplus?'#34d399':'#94a3b8';}
			if(gpToggle&&!gpToggle.disabled){gpToggle.checked=isGamingPorts;}
			if(gpToggleState){
				gpToggleState.textContent=isGamingPorts?(qe?_t('ATIVO (Fila < 1 ms)'):_t('Lembrado (Standby)')):_t('Desativado');
				gpToggleState.style.color=isGamingPorts?(qe?'#38bdf8':'#fbbf24'):'#94a3b8';
			}
			if(psToggle&&!psToggle.disabled){psToggle.checked=isPacketSteering;}
			if(psToggleState){
				psToggleState.textContent=isPacketSteering?_t('ATIVO (RPS Multi-Core)'):_t('Desativado');
				psToggleState.style.color=isPacketSteering?'#2dd4bf':'#94a3b8';
			}
			if(engBtnCake&&engBtnCake.getAttribute('data-busy')!=='1'){
				engBtnCake.style.background=isCakeEngine?'linear-gradient(135deg, rgba(16, 185, 129, 0.16), rgba(6, 78, 59, 0.12))':'var(--ex-surface, rgba(127, 127, 127, 0.06))';
				engBtnCake.style.border=isCakeEngine?'2px solid #10b981':'1px solid rgba(127, 127, 127, 0.24)';
				engBtnCake.style.boxShadow=isCakeEngine?'0 0 18px rgba(16, 185, 129, 0.18)':'none';
			}
			if(engBtnHfsc&&engBtnHfsc.getAttribute('data-busy')!=='1'){
				engBtnHfsc.style.background=isHfscEngine?'linear-gradient(135deg, rgba(56, 189, 248, 0.16), rgba(12, 74, 110, 0.14))':'var(--ex-surface, rgba(127, 127, 127, 0.06))';
				engBtnHfsc.style.border=isHfscEngine?'2px solid #38bdf8':'1px solid rgba(127, 127, 127, 0.24)';
				engBtnHfsc.style.boxShadow=isHfscEngine?'0 0 18px rgba(56, 189, 248, 0.18)':'none';
			}
			if(engBtnArk){
				engBtnArk.style.display=arkShaperCapable?'flex':'none';
				if(engBtnArk.getAttribute('data-busy')!=='1'){
					engBtnArk.style.background=isArkShaperEngine?'linear-gradient(135deg, rgba(139, 92, 246, 0.20), rgba(49, 46, 129, 0.22))':'var(--ex-surface, rgba(127, 127, 127, 0.06))';
					engBtnArk.style.border=isArkShaperEngine?'2px solid #8b5cf6':'1px solid rgba(127, 127, 127, 0.24)';
					engBtnArk.style.boxShadow=isArkShaperEngine?'0 0 18px rgba(139, 92, 246, 0.22)':'none';
				}
			}
			const engStateCake=document.getElementById('ex-qos-engine-state-cake'), engStateHfsc=document.getElementById('ex-qos-engine-state-hfsc'), engStateArk=document.getElementById('ex-qos-engine-state-arkshaper');
			if(engStateCake){
				engStateCake.textContent=isCakeEngine?_t('● ATIVO AGORA'):_t('○ Ativar');
				engStateCake.style.background=isCakeEngine?'#10b981':'rgba(127, 127, 127, 0.14)';
				engStateCake.style.color=isCakeEngine?'#052e16':'var(--ex-muted, inherit)';
				engStateCake.style.fontWeight=isCakeEngine?'800':'600';
			}
			if(engStateHfsc){
				engStateHfsc.textContent=isHfscEngine?_t('● ATIVO AGORA'):_t('○ Ativar');
				engStateHfsc.style.background=isHfscEngine?'#38bdf8':'rgba(127, 127, 127, 0.14)';
				engStateHfsc.style.color=isHfscEngine?'#082f49':'var(--ex-muted, inherit)';
				engStateHfsc.style.fontWeight=isHfscEngine?'800':'600';
			}
			if(engStateArk){
				engStateArk.textContent=isArkShaperEngine?_t('● ATIVO AGORA'):_t('○ Ativar');
				engStateArk.style.background=isArkShaperEngine?'#a78bfa':'rgba(127, 127, 127, 0.14)';
				engStateArk.style.color=isArkShaperEngine?'#1e1b4b':'var(--ex-muted, inherit)';
				engStateArk.style.fontWeight=isArkShaperEngine?'800':'600';
			}
			if(engPill){
				engPill.textContent=isArkShaperEngine?_t('✅ MODELO ATIVO: ARK Shaper v2 (eBPF + Multi-Core)'):(isHfscEngine?_t('✅ MODELO ATIVO: HFSC + FQ-CoDel Turbo'):_t('✅ MODELO ATIVO: CAKE (Layer Cake)'));
				engPill.style.color=isArkShaperEngine?'#a78bfa':(isHfscEngine?'#0284c7':'#059669');
				engPill.style.background=isArkShaperEngine?'rgba(139, 92, 246, 0.18)':(isHfscEngine?'rgba(56, 189, 248, 0.18)':'rgba(16, 185, 129, 0.18)');
				engPill.style.borderColor=isArkShaperEngine?'rgba(167, 139, 250, 0.48)':(isHfscEngine?'rgba(56, 189, 248, 0.45)':'rgba(16, 185, 129, 0.45)');
			}
		}
		const fmtLimit=function(v){v=Number(v)||0;return v>0?(v/1000).toFixed(1)+' Mbps':_t('Ilimitado');};
		const netCfgMap=values(data.networkConfig);
		const guestDownloadLimit=qosGuest.download_kbps||qos.guest_download_kbps||0, guestUploadLimit=qosGuest.upload_kbps||qos.guest_upload_kbps||0;
		qosWanProfiles.forEach(function(profile){const queue=sqm[profile.section]||{};text('ex-qos-wan-'+portDomId(profile.network),arkFormatSqmPlanDisplay(netCfgMap[profile.network],queue,false)+(queue.enabled==='1'?'':'  •  '+_t('fila desligada')));});
		text('ex-qos-guest','↓ '+fmtLimit(guestDownloadLimit)+'  •  ↑ '+fmtLimit(guestUploadLimit));
		text('ex-wifi-guest-limit-val', (guestDownloadLimit > 0 || guestUploadLimit > 0) ? ('↓ ' + fmtLimit(guestDownloadLimit) + '  •  ↑ ' + fmtLimit(guestUploadLimit)) : _t('Ilimitado'));
		text('ex-dns',(wan['dns-server']||['1.1.1.1','8.8.8.8']).join('  •  '));
		const starlinkPanelEl=document.getElementById('ex-starlink-global-panel');
		if(starlinkPanelEl){
			const allNetIfaces=((data.interfaces&&data.interfaces.interface)||[]);
			const hasStarlink=allNetIfaces.some(function(i){
				const routes=Array.isArray(i.route)?i.route:[],hasDef=routes.some(function(r){return r&&(r.target==='0.0.0.0'||Number(r.mask)===0);});
				if(!i.up||!hasDef||!Array.isArray(i['ipv4-address'])||!i['ipv4-address'].length)return false;
				const addr=String(i['ipv4-address'][0].address||''),gw=wanGateway(i),dns=(i['dns-server']||i.dns_server||[]),p=addr.split('.').map(Number);
				const cgnat=p.length===4&&p[0]===100&&p[1]>=64&&p[1]<=127;
				const slGw=String(gw)==='100.64.0.1',slDns=Array.isArray(dns)&&dns.some(function(s){return /^198\.54\.100\./.test(String(s));});
				const slRouterMode=(String(gw)==='192.168.1.1'&&String(i.interface||i.device)!=='lan');
				return slDns||(cgnat&&slGw)||slRouterMode;
			});
			const slPub=(this.capabilities.features&&this.capabilities.features.starlink_public)||{};
			const capSlAlways=(this.capabilities&&this.capabilities.features)?this.capabilities.features.starlink_always_show:undefined;
			let slAlwaysShow=false;
			if(typeof capSlAlways==='boolean'){
				slAlwaysShow=capSlAlways;
			}else{
				try{slAlwaysShow=(typeof localStorage!=='undefined'&&localStorage.getItem('ark_starlink_always_show')==='1');}catch(e){}
			}
			starlinkPanelEl.style.display=(!isSatelliteOrAp(data)&&(hasStarlink||slPub.enabled||slAlwaysShow))?'':'none';
		}
		this.updateDoctorStatus(data.doctorStatus);
		this.updateWifi(data); this.updateMwanMode(data); this.updateHistory(data.history); this.renderDevices(data,dr);
		this.updateClockAndDate();
		if (typeof this.updateV2CockpitStatus === 'function') this.updateV2CockpitStatus(data);
		if (typeof this.refreshNetwatchSummary === 'function') this.refreshNetwatchSummary(data);
	},
	updateClockAndDate: function() {
		if (typeof document !== 'undefined' && document.hidden) return;
		if (this.dashboardRoot && typeof document !== 'undefined' && document.body && !document.body.contains(this.dashboardRoot)) {
			this._stopLifecycleTimers();
			return;
		}
		const clockEl = document.getElementById('ex-clock');
		const dateEl = document.getElementById('ex-date');
		if (!clockEl && !dateEl) {
			if (this.clockTimer) {
				window.clearInterval(this.clockTimer);
				this.clockTimer = null;
			}
			return;
		}
		const now = new Date();
		if (clockEl) {
			clockEl.textContent = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
		}
		if (dateEl) {
			const lang = (typeof dashboardLanguage !== 'undefined' && dashboardLanguage) || 'pt-br';
			const locale = (lang === 'en') ? 'en-US' : (lang === 'es') ? 'es-ES' : 'pt-BR';
			let dateStr = '';
			try {
				dateStr = now.toLocaleDateString(locale, { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' });
				dateStr = dateStr.replace(/^([a-zçáéíóú]+)\./i, '$1');
				dateStr = dateStr.charAt(0).toUpperCase() + dateStr.slice(1);
			} catch(e) {
				dateStr = now.toLocaleDateString();
			}
			dateEl.textContent = dateStr;
		}
	},
	startClockTicker: function() {
		if (this.clockTimer) {
			window.clearInterval(this.clockTimer);
			this.clockTimer = null;
		}
		this.updateClockAndDate();
		this.clockTimer = window.setInterval(L.bind(this.updateClockAndDate, this), 1000);
	},
	updateDoctorStatus: function(doc) {
		const pill = document.getElementById('ex-doctor-pill');
		const pillText = document.getElementById('ex-doctor-pill-text');
		const banner = document.getElementById('ex-doctor-banner');
		const v2DocTitle = document.getElementById('ex-v2-doc-title');

		const hasChecks = !!(doc && Array.isArray(doc.checks));
		if (!doc || (!doc.status && !hasChecks && doc.score === undefined)) {
			if (pillText) pillText.textContent = _t('Ark Doctor: Auditando…');
			if (pill) {
				pill.className = 'ex-pill standby ex-doctor-pill-btn';
				pill.title = _t('Auditoria contínua do sistema em andamento…');
			}
			return;
		}

		const derivedErrors = doc.errors != null ? Number(doc.errors) : (hasChecks ? doc.checks.filter(function(c){ return c && (c.status === 'FAIL' || c.status === 'ERROR'); }).length : 0);
		const derivedWarnings = doc.warnings != null ? Number(doc.warnings) : (hasChecks ? doc.checks.filter(function(c){ return c && c.status === 'WARN'; }).length : 0);
		const isOk = doc.status === 'OK' || (derivedErrors === 0 && derivedWarnings === 0);
		const hasErrors = derivedErrors > 0;
		const hasWarnings = !hasErrors && derivedWarnings > 0;

		if (pill && pillText) {
			if (isOk) {
				pill.className = 'ex-pill online ex-doctor-pill-btn';
				pillText.textContent = _t('Ark Doctor: Saudável ↗');
				pill.title = _t('Sistema 100% saudável e otimizado. Clique para ver diagnósticos e logs.');
			} else if (hasErrors) {
				pill.className = 'ex-pill offline ex-doctor-pill-btn';
				const errCount = derivedErrors || 1;
				pillText.textContent = 'Ark Doctor: ' + errCount + ' ' + (errCount === 1 ? _t('Falha') : _t('Falhas')) + ' ↗';
				const firstFail = (doc.checks || []).find(function(c){ return c.status === 'FAIL'; });
				pill.title = _t('Falha detectada:') + ' ' + (firstFail ? (_t(firstFail.name) + ' - ' + _t(firstFail.message)) : _t('Clique para reparar'));
			} else if (hasWarnings) {
				pill.className = 'ex-pill standby ex-doctor-pill-btn';
				const warnCount = derivedWarnings || 1;
				pillText.textContent = 'Ark Doctor: ' + warnCount + ' ' + (warnCount === 1 ? _t('Aviso') : _t('Avisos')) + ' ↗';
				const firstWarn = (doc.checks || []).find(function(c){ return c.status === 'WARN'; });
				pill.title = _t('Aviso:') + ' ' + (firstWarn ? (_t(firstWarn.name) + ' - ' + _t(firstWarn.message)) : _t('Clique para verificar'));
			}
			if (v2DocTitle && pillText.textContent) {
				const raw = pillText.textContent.trim();
				v2DocTitle.textContent = raw.indexOf('Ark Doctor') === 0 ? (raw + ' • ' + _t('Subsistemas Auditados')) : ('Ark Doctor: ' + raw);
			}
		}
		const v2DocSub = document.getElementById('ex-v2-doc-sub');
		const totalChecks = hasChecks ? doc.checks.length : 0;
		const navDocBadge = document.getElementById('ex-v2-nav-doctor-badge');
		if (navDocBadge) {
			if (hasErrors) {
				navDocBadge.textContent = derivedErrors + ' ' + (derivedErrors === 1 ? _t('FALHA') : _t('FALHAS'));
			} else if (hasWarnings) {
				navDocBadge.textContent = derivedWarnings + ' ' + (derivedWarnings === 1 ? _t('AVISO') : _t('AVISOS'));
			} else if (totalChecks > 0) {
				navDocBadge.textContent = totalChecks + ' CHECKS';
			} else {
				navDocBadge.textContent = 'OK';
			}
		}
		if (v2DocSub) {
			const hwDoc = (this.currentData && this.currentData.hardwareInfo) || (this.capabilities && this.capabilities.hardware) || {};
			const silDoc = hwDoc.silicon || {};
			const offDoc = hwDoc.offload || {};
			const akDoc = hwDoc.ark_kernel || {};
			const fwDoc = Object.values((typeof values === 'function' ? values(this.currentData && this.currentData.firewallConfig) : {}) || {}).find(function(s) { return s && s['.type'] === 'defaults'; }) || {};
			const isSwDoc = String(fwDoc.flow_offloading || '') === '1';
			const isHwDoc = isSwDoc && String(fwDoc.flow_offloading_hw || '') === '1';
			const isPpeDoc = !!(offDoc.ppe_bound_flows > 0 || (offDoc.ppe_present && isHwDoc) || (isHwDoc && silDoc.hw_offload_capable));
			const isSfoPostDoc = !!(offDoc.sfo_post_ifb_active || offDoc.ark_hybrid_ft_active);
			const isBridgerDoc = !!(typeof isSatelliteOrAp === 'function' && isSatelliteOrAp(this.currentData) && (offDoc.bridger_active || ((this.feature && this.feature('bridger')) || {}).active));
			const silBadgeDoc = isPpeDoc ? 'PPE Offload' : (isSfoPostDoc ? _t('SFO pós-IFB') : (isBridgerDoc ? 'Bridger L2' : (isSwDoc ? 'Flowtable' : null)));
			if (hasErrors || hasWarnings) {
				const nonOk = (doc.checks || []).filter(function(c){ return c && (c.status === 'FAIL' || c.status === 'ERROR' || c.status === 'WARN'); });
				v2DocSub.textContent = nonOk.length
					? nonOk.slice(0, 2).map(function(c){ return _t(c.name) + ': ' + _t(c.message); }).join(' • ')
					: _t('Inconsistências encontradas que exigem atenção.');
			} else {
				const parts = [akDoc.custom ? 'ARK Kernel' : 'Kernel'];
				if (akDoc.btf) parts.push('BTF/eBPF');
				if (silBadgeDoc) parts.push(silBadgeDoc);
				const sqmOn = (typeof this.isGamerSqmEnabled === 'function') ? this.isGamerSqmEnabled(this.currentData) : false;
				if (sqmOn) parts.push('SQM');
				const wCfg = this.currentData ? wifiConfig(this.currentData.wireless, this.currentData.equipeDashboardConfig) : null;
				if (wCfg && wCfg.roamingEnabled) parts.push('Roaming 802.11k/v');
				parts.push(totalChecks > 0 ? (_t('%s verificações aprovadas').replace('%s', String(totalChecks))) : _t('Subsistemas saudáveis'));
				v2DocSub.textContent = parts.join(' • ');
			}
		}

		// Atualização do Banner Fixo na Home
		if (banner) {
			if (isOk) {
				banner.style.display = 'none';
				banner.replaceChildren();
			} else {
				let dismissedTs = null;
				try { dismissedTs = typeof localStorage !== 'undefined' ? localStorage.getItem('ark_doctor_banner_dismissed_ts') : null; } catch(e) {}
				if (dismissedTs && Number(dismissedTs) >= Number(doc.timestamp || 0)) {
					banner.style.display = 'none';
				} else {
					banner.style.display = 'flex';
					const bannerSeverity = hasErrors ? 'danger' : 'warning';
					const bannerIcon = hasErrors ? '🚨' : '⚠️';
					const bannerTitle = hasErrors ? _t('Ark Doctor: Falha de Integridade Detectada') : _t('Ark Doctor: Alerta de Otimização');
					
					const nonOkChecks = (doc.checks || []).filter(function(c){ return c.status === 'FAIL' || c.status === 'WARN'; });
					let summaryMsg = '';
					if (nonOkChecks.length > 0) {
						summaryMsg = nonOkChecks.slice(0, 2).map(function(c){ return _t(c.name) + ': ' + _t(c.message); }).join(' • ');
					} else {
						summaryMsg = _t('Inconsistências encontradas que exigem atenção.');
					}

					banner.className = 'ex-doctor-banner ' + bannerSeverity;
					banner.replaceChildren(
						E('div', { class: 'ex-doctor-banner-content' }, [
							E('span', { class: 'ex-doctor-banner-icon' }, [bannerIcon]),
							E('div', {}, [
								E('strong', { class: 'ex-doctor-banner-title' }, [bannerTitle]),
								E('p', { class: 'ex-doctor-banner-desc' }, [summaryMsg])
							])
						]),
						E('div', { class: 'ex-doctor-banner-actions' }, [
							E('button', {
								class: 'cbi-button cbi-button-action ex-doctor-banner-btn',
								click: L.bind(this.showDoctorModal, this, 'diagnosis')
							}, [_t('Ver Diagnóstico')]),
							E('button', {
								class: 'cbi-button cbi-button-positive ex-doctor-banner-btn',
								click: L.bind(this.runDoctorFix, this)
							}, [_t('Reparar Agora')]),
							E('button', {
								class: 'cbi-button cbi-button-neutral ex-doctor-banner-btn ex-doctor-banner-close',
								title: _t('Ocultar aviso até a próxima auditoria'),
								click: function() {
									try { if (typeof localStorage !== 'undefined') localStorage.setItem('ark_doctor_banner_dismissed_ts', String(doc.timestamp || Date.now())); } catch(e) {}
									banner.style.display = 'none';
								}
							}, ['✕ ' + _t('Ocultar')])
						])
					);
				}
			}
		}
	}
};
