let dashboardLanguage='pt-br', translationObserver=null;

if (typeof window !== 'undefined') {
	window.dashboardLanguage = dashboardLanguage;
}

const EN = Object.assign(Object.create(null), (typeof window !== 'undefined' && window.ARK_I18N_EN) || {});
const ES = Object.assign(Object.create(null), (typeof window !== 'undefined' && window.ARK_I18N_ES) || {});
const _arkI18nInflight = Object.create(null);

function normalizeArkLanguage(lang) {
	const raw = String(lang || '').trim().toLowerCase().replace(/_/g, '-');
	if (raw.indexOf('en') === 0) return 'en';
	if (raw.indexOf('es') === 0) return 'es';
	return 'pt-br';
}

function arkI18nLookup(dict, key) {
	if (!dict || key == null) return undefined;
	if (!Object.prototype.hasOwnProperty.call(dict, key)) return undefined;
	const val = dict[key];
	return typeof val === 'string' && val ? val : undefined;
}

function _applyLoadedLanguageDom(targetLang) {
	if (dashboardLanguage !== targetLang) return;
	if (typeof document === 'undefined' || !document.body) return;
	if (typeof enableTranslation === 'function') {
		enableTranslation();
	} else if (typeof translateTree === 'function') {
		translateTree(document.body);
	}
}

function loadDashboardLanguage(lang) {
	lang = normalizeArkLanguage(lang);
	dashboardLanguage = lang;
	if (typeof window !== 'undefined') window.dashboardLanguage = lang;
	if (lang === 'pt-br') {
		if (typeof translationObserver !== 'undefined' && translationObserver && typeof translationObserver.disconnect === 'function') {
			translationObserver.disconnect();
			translationObserver = null;
		}
		if (typeof restoreOriginalTree === 'function' && typeof document !== 'undefined' && document.body) {
			restoreOriginalTree(document.body);
		}
		return Promise.resolve();
	}
	if (lang === 'en' && typeof window !== 'undefined' && window.ARK_I18N_EN && Object.keys(window.ARK_I18N_EN).length > 0) {
		Object.assign(EN, window.ARK_I18N_EN);
		_applyLoadedLanguageDom('en');
		return Promise.resolve();
	}
	if (lang === 'es' && typeof window !== 'undefined' && window.ARK_I18N_ES && Object.keys(window.ARK_I18N_ES).length > 0) {
		Object.assign(ES, window.ARK_I18N_ES);
		_applyLoadedLanguageDom('es');
		return Promise.resolve();
	}
	const targetLang = (lang === 'es' ? 'es' : 'en');
	if (_arkI18nInflight[targetLang]) return _arkI18nInflight[targetLang];
	const promise = new Promise(function(resolve) {
		if (typeof document === 'undefined') {
			delete _arkI18nInflight[targetLang];
			return resolve();
		}
		const s = document.createElement('script');
		s.type = 'text/javascript';
		const ver = (typeof window !== 'undefined' && window.ARK_ASSET_REV) ? window.ARK_ASSET_REV : (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : (typeof window !== 'undefined' ? (window.ARK_BUILD_VERSION || '2.2.41') : '2.2.31'));
		s.src = L.resource('view/equipe-dashboard/i18n.' + targetLang + '.js') + '?v=' + ver;
		s.onload = function() {
			delete _arkI18nInflight[targetLang];
			if (targetLang === 'en' && window.ARK_I18N_EN) Object.assign(EN, window.ARK_I18N_EN);
			if (targetLang === 'es' && window.ARK_I18N_ES) Object.assign(ES, window.ARK_I18N_ES);
			_applyLoadedLanguageDom(targetLang);
			resolve();
		};
		s.onerror = function() {
			delete _arkI18nInflight[targetLang];
			console.warn('[ARK Router] Failed to load i18n.' + targetLang + '.js, continuing with fallback.');
			resolve();
		};
		document.head.appendChild(s);
	});
	_arkI18nInflight[targetLang] = promise;
	return promise;
}

var _t = function(text) {
	return translateText(text);
};

if (typeof window !== 'undefined') {
	window.loadDashboardLanguage = loadDashboardLanguage;
	window._t = _t;
	window.setClientLanguage = function(lang) {
		dashboardLanguage = normalizeArkLanguage(lang || 'pt-br');
		window.dashboardLanguage = dashboardLanguage;
		return loadDashboardLanguage(dashboardLanguage);
	};
}
