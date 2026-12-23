// /src/core/lazy_loader.js - ARK UI v3 Turbo On-Demand Chunk Loader & Card Hydrator
(function() {
	'use strict';

	const ARK_CHUNK_MANIFEST = /*__ARK_CHUNK_MANIFEST__*/{};
	const ARK_CHUNK_BASE_VER = /*__ARK_CHUNK_VER__*/(typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : (typeof window !== 'undefined' && window.ARK_BUILD_VERSION ? window.ARK_BUILD_VERSION : '3.0.0'));

	const _methodToChunk = Object.create(null);
	Object.keys(ARK_CHUNK_MANIFEST).forEach(function(chunkName) {
		const list = ARK_CHUNK_MANIFEST[chunkName];
		if (Array.isArray(list)) {
			list.forEach(function(m) {
				_methodToChunk[m] = chunkName;
			});
		}
	});

	const _loadedChunks = Object.create(null);
	const _chunkPromises = Object.create(null);
	const _chunkResolvers = Object.create(null);
	const _chunkMethodsCache = Object.create(null);

	const ARK_LAZY_CARD_SPECS = {
		natCard: {
			id: 'ex-nat-section',
			cls: 'ex-card ex-nat-card',
			panels: 'upnp_dmz wan security_usb all',
			feature: '',
			title: 'NAT & Full Cone',
			style: 'margin-bottom: 20px;',
			updater: function(inst) { if (typeof inst.updateNatStatus === 'function') inst.updateNatStatus(); }
		},
		upnpCard: {
			id: 'ex-upnp-section',
			cls: 'ex-card ex-upnp-card',
			panels: 'upnp_dmz wan security_usb all',
			feature: 'upnp',
			title: 'UPnP / IGD',
			style: 'margin-bottom: 20px;',
			updater: function(inst) { if (typeof inst.updateUpnpStatus === 'function') inst.updateUpnpStatus(); }
		},
		dmzCard: {
			id: 'ex-dmz-section',
			cls: 'ex-card ex-dmz-card',
			panels: 'upnp_dmz wan security_usb all',
			feature: '',
			title: 'DMZ',
			style: 'margin-bottom: 20px;',
			updater: function(inst) { if (typeof inst.updateDmzStatus === 'function') inst.updateDmzStatus(); }
		},
		systemPerfCard: {
			id: 'ex-perf-section',
			cls: 'ex-card ex-perf-opt-card',
			panels: 'sqm_perf all',
			feature: '',
			title: 'Desempenho & Blindagem de Memória',
			style: 'margin: 16px 0;',
			passData: true
		},
		netwatchCard: {
			id: 'ex-netwatch-section',
			cls: 'ex-card ex-netwatch-card',
			panels: 'wan all',
			feature: '',
			title: 'Estabilidade & Ping',
			passData: true,
			updater: function(inst) { if (typeof inst.refreshNetwatchSummary === 'function') inst.refreshNetwatchSummary(inst.currentData); }
		},
		starlinkCard: {
			id: 'ex-starlink-global-panel',
			cls: 'ex-starlink-panel idle',
			panels: 'wan all',
			feature: '',
			title: 'Starlink',
			style: 'display:none;',
			buildArg: function(inst, fallbackArg) {
				if (inst && (inst.capabilities || inst.currentData)) {
					return { features: (inst.capabilities && inst.capabilities.features) || {}, detectionData: inst.currentData };
				}
				return fallbackArg || { features: {}, detectionData: {} };
			},
			updater: function(inst) { if (typeof inst.updateStarlinkTelemetryStatusBadge === 'function') inst.updateStarlinkTelemetryStatusBadge(); }
		},
		rrmCard: {
			id: 'ex-wifi-rrm-section',
			cls: 'ex-card ex-rrm-card',
			panels: 'wifi all',
			feature: '',
			title: 'Smart RRM & Auto-TPC',
			style: 'margin:0 0 20px',
			passData: true,
			updater: function(inst) { if (typeof inst.updateRrmUI === 'function') inst.updateRrmUI(inst.currentData); }
		},
		adblockCard: {
			id: 'ex-adblock-section',
			cls: 'ex-card ex-adblock-card',
			panels: 'adblock security_usb all',
			feature: 'adblock',
			title: 'Bloqueador de Anúncios',
			updater: function(inst) { if (typeof inst.updateAdblockUI === 'function') inst.updateAdblockUI(inst.currentData); }
		},
		ksmbdCard: {
			id: 'ex-ksmbd-section',
			cls: 'ex-card ex-ksmbd-card',
			panels: 'ksmbd security_usb all',
			feature: 'ksmbd',
			title: 'USB KSMBD (NAS)',
			updater: function(inst) { if (typeof inst.refreshKsmbdCardSummary === 'function') inst.refreshKsmbdCardSummary(); }
		},
		wolCard: {
			id: 'ex-wol-section',
			cls: 'ex-card ex-wol-card',
			panels: 'wol devices security_usb all',
			feature: 'wol',
			title: 'Wake-on-LAN (WoL)',
			updater: function(inst) { if (typeof inst.refreshWolCardSummary === 'function') inst.refreshWolCardSummary(); }
		},
		wireguardCard: {
			id: 'ex-wireguard-section',
			cls: 'ex-card ex-remote-card',
			panels: 'wireguard security_usb all',
			feature: 'wireguard',
			title: 'WireGuard VPN'
		},
		zerotierCard: {
			id: 'ex-zerotier-section',
			cls: 'ex-card ex-remote-card',
			panels: 'zerotier security_usb all',
			feature: 'zerotier',
			title: 'ZeroTier'
		},
		speedifyCard: {
			id: 'ex-speedify-section',
			cls: 'ex-card ex-speedify-card',
			panels: 'speedify wan security_usb all',
			feature: 'speedify',
			title: 'Speedify Bonding',
			passData: true
		}
	};

	const ARK_LAZY_NOOP_HOOKS = {
		updateNatStatus: true,
		updateUpnpStatus: true,
		updateDmzStatus: true,
		updateAdblockUI: true,
		updateRrmUI: true,
		updateRrmAdvUI: true,
		updateNetwatchUI: true,
		refreshNetwatchSummary: true,
		updateStarlinkTelemetryStatusBadge: true,
		refreshFeatureCenterRows: true,
		refreshKsmbdCardSummary: true,
		refreshWolCardSummary: true,
		_applyKsmbdCardSummary: true,
		_applyWolCardSummary: true,
		_netwatchSyncLiveTimer: true,
		_netwatchRenderDashboardState: true
	};

	const ARK_LAZY_SYNC_GETTERS = {
		isDevMode: function() {
			if (this && this.capabilities && (this.capabilities.dev_mode === true || this.capabilities.dev_mode === 1 || this.capabilities.dev_mode === '1')) return true;
			try { return typeof localStorage !== 'undefined' && localStorage.getItem('ark_dev_mode') === '1'; } catch (e) { return false; }
		},
		isShowUninstalledMenus: function() {
			if (this && this.capabilities && (this.capabilities.show_uninstalled_menus === true || this.capabilities.show_uninstalled_menus === 1 || this.capabilities.show_uninstalled_menus === '1')) return true;
			try { return typeof localStorage !== 'undefined' && localStorage.getItem('ark_show_uninstalled_menus') === '1'; } catch (e) { return false; }
		}
	};

	function _getActiveViewInstance() {
		if (typeof window === 'undefined') return null;
		return window._arkViewInstance || window._arkActiveDashboard || window.arkDashboard || null;
	}

	function _chunkScriptUrl(chunkName) {
		const ver = (typeof window !== 'undefined' && window.ARK_ASSET_REV) ? window.ARK_ASSET_REV : ARK_CHUNK_BASE_VER;
		const base = (typeof L !== 'undefined' && L && typeof L.resource === 'function')
			? L.resource('view/equipe-dashboard/chunks/' + chunkName + '.js')
			: '/luci-static/resources/view/equipe-dashboard/chunks/' + chunkName + '.js';
		return base + '?v=' + encodeURIComponent(String(ver));
	}

	function _mergeMethodsIntoTarget(target, methods, forceOverwrite) {
		if (!target || !methods) return;
		Object.keys(methods).forEach(function(k) {
			if (forceOverwrite || !target[k] || target[k]._arkIsLazyStub) {
				if (Object.prototype.hasOwnProperty.call(target, k) && target[k] && target[k]._arkIsLazyStub) {
					try { delete target[k]; } catch (e) {}
				}
				target[k] = methods[k];
			}
		});
	}

	function registerArkChunk(chunkName, methods) {
		if (!chunkName || !methods || typeof methods !== 'object') return;
		_loadedChunks[chunkName] = true;
		_chunkMethodsCache[chunkName] = methods;

		if (typeof window !== 'undefined') {
			if (window.__ARK_VIEW_PROTO__) {
				_mergeMethodsIntoTarget(window.__ARK_VIEW_PROTO__, methods, true);
			}
			const seen = [];
			[window._arkViewInstance, window._arkActiveDashboard, window.arkDashboard].forEach(function(inst) {
				if (inst && seen.indexOf(inst) === -1) {
					seen.push(inst);
					_mergeMethodsIntoTarget(inst, methods, true);
				}
			});
		}
		if (typeof view !== 'undefined' && view && view.prototype) {
			if (typeof window === 'undefined' || view.prototype !== window.__ARK_VIEW_PROTO__) {
				_mergeMethodsIntoTarget(view.prototype, methods, true);
			}
		}

		const resolver = _chunkResolvers[chunkName];
		if (resolver) {
			delete _chunkResolvers[chunkName];
			resolver.resolve(methods);
		}

		if (typeof document !== 'undefined') {
			const inst = _getActiveViewInstance();
			const root = (inst && inst.dashboardRoot) || (document.querySelector && document.querySelector('.ex-dashboard')) || document.body;
			if (root) {
				Promise.resolve().then(function() {
					hydrateLazyCardsIn(root, inst, chunkName);
				});
			}
		}
	}

	function ensureArkChunk(chunkName) {
		if (!chunkName) return Promise.reject(new Error('Missing chunk name'));
		if (_loadedChunks[chunkName]) {
			return Promise.resolve(_chunkMethodsCache[chunkName] || true);
		}
		if (_chunkPromises[chunkName]) {
			return _chunkPromises[chunkName];
		}

		const promise = new Promise(function(resolve, reject) {
			if (typeof document === 'undefined' || typeof document.createElement !== 'function') {
				delete _chunkPromises[chunkName];
				delete _chunkResolvers[chunkName];
				return reject(new Error('DOM unavailable to load chunk: ' + chunkName));
			}

			_chunkResolvers[chunkName] = { resolve: resolve, reject: reject };

			const script = document.createElement('script');
			script.type = 'text/javascript';
			script.async = true;
			script.setAttribute('data-ark-chunk', chunkName);
			script.src = _chunkScriptUrl(chunkName);

			script.onload = function() {
				if (_loadedChunks[chunkName]) {
					if (_chunkResolvers[chunkName]) {
						const r = _chunkResolvers[chunkName];
						delete _chunkResolvers[chunkName];
						r.resolve(_chunkMethodsCache[chunkName] || true);
					}
					return;
				}
				if (script.parentNode) script.parentNode.removeChild(script);
				delete _chunkPromises[chunkName];
				delete _chunkResolvers[chunkName];
				reject(new Error('[ARK UI] Chunk loaded without registering: ' + chunkName));
			};

			script.onerror = function() {
				if (script.parentNode) script.parentNode.removeChild(script);
				delete _chunkPromises[chunkName];
				delete _chunkResolvers[chunkName];
				reject(new Error('[ARK UI] Failed to load chunk: ' + chunkName));
			};

			const head = (document.querySelector && document.querySelector('head')) || document.head || document.documentElement;
			head.appendChild(script);
		});

		_chunkPromises[chunkName] = promise;
		return promise;
	}

	function _buildCardPlaceholder(methodName, chunkName) {
		const spec = ARK_LAZY_CARD_SPECS[methodName];
		const attrs = {
			'class': (spec ? spec.cls : 'ex-card') + ' ex-ark-lazy-placeholder',
			'id': spec && spec.id ? spec.id : '',
			'data-ark-lazy-chunk': chunkName,
			'data-ark-lazy-method': methodName
		};
		if (!attrs.id) delete attrs.id;
		if (spec && spec.panels) attrs['data-ark-panels'] = spec.panels;
		if (spec && spec.feature) attrs['data-ark-feature'] = spec.feature;
		if (spec && spec.style) attrs.style = spec.style;
		const titleText = spec && spec.title ? spec.title : methodName;
		const loadingLabel = (typeof _t === 'function') ? _t('Carregando…') : 'Carregando…';
		if (typeof E === 'function') {
			return E('section', attrs, [
				E('div', { 'class': 'ex-card-title' }, [
					E('div', {}, [
						E('h3', {}, [titleText]),
						E('small', { 'class': 'ex-muted' }, [loadingLabel])
					])
				])
			]);
		}
		if (typeof document !== 'undefined' && typeof document.createElement === 'function') {
			const el = document.createElement('section');
			Object.keys(attrs).forEach(function(k) { el.setAttribute(k, attrs[k]); });
			return el;
		}
		return null;
	}

	function _isElementVisibleInPanel(el) {
		if (!el || !el.classList) return false;
		if (el.classList.contains('ark-v2-panel-hidden')) return false;
		if (el.classList.contains('ark-feature-uninstalled-hidden')) return false;
		if (el.style && el.style.display === 'none') return false;
		return true;
	}

	function _replaceSingleLazyPlaceholder(placeholder, inst) {
		if (!placeholder || !placeholder.parentNode) return false;
		const methodName = placeholder.getAttribute('data-ark-lazy-method');
		const chunkName = placeholder.getAttribute('data-ark-lazy-chunk');
		if (!methodName || !chunkName || !_loadedChunks[chunkName]) return false;
		const realFn = inst && inst[methodName];
		if (typeof realFn !== 'function' || realFn._arkIsLazyStub) return false;

		const spec = ARK_LAZY_CARD_SPECS[methodName] || {};
		let arg;
		if (typeof spec.buildArg === 'function') {
			arg = spec.buildArg(inst);
		} else if (spec.passData) {
			arg = inst.currentData || {};
		}

		let realNode = null;
		try {
			realNode = (arg !== undefined) ? realFn.call(inst, arg) : realFn.call(inst);
		} catch (e) {
			console.warn('[ARK UI] Failed to hydrate lazy card ' + methodName + ':', e);
			placeholder.removeAttribute('data-ark-lazy-hydrating');
			return false;
		}

		if (!realNode || typeof realNode === 'string') {
			placeholder.parentNode.removeChild(placeholder);
			return true;
		}

		const preserveAttrs = ['data-ark-panels', 'data-ark-feature', 'id'];
		preserveAttrs.forEach(function(attr) {
			const val = placeholder.getAttribute(attr);
			if (val && realNode.setAttribute && (!realNode.getAttribute || !realNode.getAttribute(attr))) {
				realNode.setAttribute(attr, val);
			}
		});
		if (realNode.classList && placeholder.classList) {
			['ark-v2-panel-hidden', 'ark-feature-uninstalled-hidden', 'is-dev-uninstalled'].forEach(function(cls) {
				if (placeholder.classList.contains(cls)) realNode.classList.add(cls);
			});
		}

		placeholder.parentNode.replaceChild(realNode, placeholder);

		if (typeof translateTree === 'function' && typeof dashboardLanguage !== 'undefined' && dashboardLanguage !== 'pt-br') {
			try { translateTree(realNode); } catch (e) {}
		}
		if (typeof spec.updater === 'function') {
			try { spec.updater(inst); } catch (e) {}
		}
		return true;
	}

	function hydrateLazyCardsIn(container, viewInst, onlyChunk, onlyVisible) {
		const inst = viewInst || _getActiveViewInstance();
		const root = container || (inst && inst.dashboardRoot) || (typeof document !== 'undefined' && document.querySelector && document.querySelector('.ex-dashboard'));
		if (!root || !root.querySelectorAll || !inst) return Promise.resolve(0);

		const chunkFilter = (typeof onlyChunk === 'string' && onlyChunk) ? onlyChunk : null;
		const selector = chunkFilter
			? '[data-ark-lazy-chunk="' + chunkFilter + '"][data-ark-lazy-method]'
			: '[data-ark-lazy-chunk][data-ark-lazy-method]';
		const rawNodes = Array.prototype.slice.call(root.querySelectorAll(selector));
		const targets = rawNodes.filter(function(el) {
			if (!el || !el.parentNode) return false;
			if (el.getAttribute('data-ark-lazy-hydrating') === '1') return false;
			if (onlyVisible && !_isElementVisibleInPanel(el)) return false;
			if (chunkFilter && !_loadedChunks[chunkFilter]) return false;
			return true;
		});
		if (!targets.length) return Promise.resolve(0);

		const neededChunks = Object.create(null);
		targets.forEach(function(el) {
			const cn = el.getAttribute('data-ark-lazy-chunk');
			if (cn) neededChunks[cn] = true;
			el.setAttribute('data-ark-lazy-hydrating', '1');
		});

		const chunkNames = Object.keys(neededChunks);
		return Promise.all(chunkNames.map(function(cn) {
			return ensureArkChunk(cn).catch(function(err) {
				console.warn(err && err.message ? err.message : err);
				return null;
			});
		})).then(function() {
			let count = 0;
			targets.forEach(function(el) {
				if (!el.parentNode) return;
				const cn = el.getAttribute('data-ark-lazy-chunk');
				if (!_loadedChunks[cn]) {
					el.removeAttribute('data-ark-lazy-hydrating');
					return;
				}
				if (_replaceSingleLazyPlaceholder(el, inst)) count++;
			});
			if (count > 0 && typeof inst.applyFeatureVisibilityAndLifecycle === 'function') {
				try { inst.applyFeatureVisibilityAndLifecycle(inst.dashboardRoot || root); } catch (e) {}
			}
			return count;
		});
	}

	function scheduleIdleLazyHydration(root, viewInst) {
		if (typeof window === 'undefined') return;
		const run = function() {
			const inst = viewInst || _getActiveViewInstance();
			const targetRoot = root || (inst && inst.dashboardRoot) || (typeof document !== 'undefined' && document.querySelector && document.querySelector('.ex-dashboard'));
			if (targetRoot && inst) {
				hydrateLazyCardsIn(targetRoot, inst, null, true);
			}
		};
		if (typeof window.requestIdleCallback === 'function') {
			window.requestIdleCallback(run, { timeout: 2000 });
		} else if (typeof window.setTimeout === 'function') {
			window.setTimeout(run, 1200);
		}
	}

	function _makeLazyStub(methodName, chunkName) {
		if (Object.prototype.hasOwnProperty.call(ARK_LAZY_SYNC_GETTERS, methodName)) {
			const getter = function() {
				return ARK_LAZY_SYNC_GETTERS[methodName].call(this);
			};
			getter._arkIsLazyStub = true;
			getter._arkLazyChunk = chunkName;
			return getter;
		}
		if (Object.prototype.hasOwnProperty.call(ARK_LAZY_CARD_SPECS, methodName)) {
			const cardStub = function() {
				if (_loadedChunks[chunkName] && _chunkMethodsCache[chunkName] && typeof _chunkMethodsCache[chunkName][methodName] === 'function') {
					return _chunkMethodsCache[chunkName][methodName].apply(this, arguments);
				}
				return _buildCardPlaceholder(methodName, chunkName);
			};
			cardStub._arkIsLazyStub = true;
			cardStub._arkLazyChunk = chunkName;
			return cardStub;
		}
		if (ARK_LAZY_NOOP_HOOKS[methodName]) {
			const noopStub = function() {
				if (_loadedChunks[chunkName] && _chunkMethodsCache[chunkName] && typeof _chunkMethodsCache[chunkName][methodName] === 'function') {
					return _chunkMethodsCache[chunkName][methodName].apply(this, arguments);
				}
				return Promise.resolve();
			};
			noopStub._arkIsLazyStub = true;
			noopStub._arkLazyChunk = chunkName;
			return noopStub;
		}
		const actionStub = function() {
			const self = this;
			const args = Array.prototype.slice.call(arguments);
			return ensureArkChunk(chunkName).then(function() {
				const realFn = (self && self[methodName]) || (_chunkMethodsCache[chunkName] && _chunkMethodsCache[chunkName][methodName]);
				if (typeof realFn === 'function' && !realFn._arkIsLazyStub) {
					return realFn.apply(self, args);
				}
				return undefined;
			});
		};
		actionStub._arkIsLazyStub = true;
		actionStub._arkLazyChunk = chunkName;
		return actionStub;
	}

	function createArkLazyStubMethods() {
		const stubs = {};
		Object.keys(_methodToChunk).forEach(function(methodName) {
			stubs[methodName] = _makeLazyStub(methodName, _methodToChunk[methodName]);
		});
		stubs.hydrateLazyCardsIn = function(container, arg2, arg3, arg4) {
			let inst = this;
			let onlyChunk = null;
			let onlyVisible = false;
			if (arg2 && typeof arg2 === 'object') {
				inst = arg2;
				onlyChunk = (typeof arg3 === 'string' && arg3) ? arg3 : null;
				onlyVisible = !!arg4;
			} else if (typeof arg2 === 'string' && arg2) {
				onlyChunk = arg2;
				onlyVisible = !!arg3;
			} else {
				onlyVisible = !!arg3;
			}
			return hydrateLazyCardsIn(container || (inst && inst.dashboardRoot), inst, onlyChunk, onlyVisible);
		};
		stubs.ensureArkChunk = ensureArkChunk;
		return stubs;
	}

	function installArkLazyViewHooks(viewClass) {
		if (!viewClass || !viewClass.prototype) return;
		const proto = viewClass.prototype;
		if (typeof window !== 'undefined') {
			window.__ARK_VIEW_PROTO__ = proto;
		}
		if (typeof proto.switchV2Panel === 'function' && !proto.switchV2Panel._arkLazyWrapped) {
			const origSwitch = proto.switchV2Panel;
			const wrappedSwitch = function(panelId, scrollTargetId) {
				const res = origSwitch.apply(this, arguments);
				const inst = this;
				if (typeof window !== 'undefined' && typeof window.setTimeout === 'function') {
					window.setTimeout(function() {
						const root = inst.dashboardRoot || (typeof document !== 'undefined' && document.querySelector && document.querySelector('.ex-dashboard'));
						if (root) {
							hydrateLazyCardsIn(root, inst, null, true);
						}
					}, 0);
				}
				return res;
			};
			wrappedSwitch._arkLazyWrapped = true;
			proto.switchV2Panel = wrappedSwitch;
		}
		if (typeof proto.render === 'function' && !proto.render._arkLazyWrapped) {
			const origRender = proto.render;
			const wrappedRender = function() {
				const inst = this;
				if (typeof window !== 'undefined') {
					window._arkViewInstance = inst;
				}
				const out = origRender.apply(this, arguments);
				Promise.resolve(out).then(function(root) {
					scheduleIdleLazyHydration(root, inst);
				}).catch(function() {});
				return out;
			};
			wrappedRender._arkLazyWrapped = true;
			proto.render = wrappedRender;
		}
	}

	if (typeof window !== 'undefined') {
		window.__ARK_CHUNK_MANIFEST__ = ARK_CHUNK_MANIFEST;
		window.__ARK_LAZY_CHUNKS__ = _loadedChunks;
		window.__ARK_REGISTER_CHUNK__ = registerArkChunk;
		window.ensureArkChunk = ensureArkChunk;
		window.hydrateLazyCardsIn = hydrateLazyCardsIn;
		window.createArkLazyStubMethods = createArkLazyStubMethods;
		window.installArkLazyViewHooks = installArkLazyViewHooks;
		window.scheduleIdleLazyHydration = scheduleIdleLazyHydration;
	}
})();
