let dashboardLanguage='pt-br', translationObserver=null;

if (typeof window !== 'undefined') {
	window.dashboardLanguage = dashboardLanguage;
}

const EN = Object.assign(Object.create(null), (typeof window !== 'undefined' && window.ARK_I18N_EN) || {});
const ES = Object.assign(Object.create(null), (typeof window !== 'undefined' && window.ARK_I18N_ES) || {});

function arkI18nLookup(dict, key) {
	if (!dict || key == null) return undefined;
	if (!Object.prototype.hasOwnProperty.call(dict, key)) return undefined;
	const val = dict[key];
	return typeof val === 'string' && val ? val : undefined;
}

function loadDashboardLanguage(lang) {
	if (!lang) lang = 'pt-br';
	dashboardLanguage = lang;
	if (typeof window !== 'undefined') window.dashboardLanguage = lang;
	if (lang === 'pt-br') return Promise.resolve();
	if (lang === 'en' && typeof window !== 'undefined' && window.ARK_I18N_EN && Object.keys(window.ARK_I18N_EN).length > 0) {
		Object.assign(EN, window.ARK_I18N_EN);
		if (typeof translateTree === 'function' && typeof document !== 'undefined' && document.body) translateTree(document.body);
		return Promise.resolve();
	}
	if (lang === 'es' && typeof window !== 'undefined' && window.ARK_I18N_ES && Object.keys(window.ARK_I18N_ES).length > 0) {
		Object.assign(ES, window.ARK_I18N_ES);
		if (typeof translateTree === 'function' && typeof document !== 'undefined' && document.body) translateTree(document.body);
		return Promise.resolve();
	}
	const targetLang = (lang === 'es' ? 'es' : 'en');
	return new Promise(function(resolve) {
		if (typeof document === 'undefined') return resolve();
		const s = document.createElement('script');
		s.type = 'text/javascript';
		const ver = (typeof window !== 'undefined' && window.ARK_ASSET_REV) ? window.ARK_ASSET_REV : (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : (typeof window !== 'undefined' ? (window.ARK_BUILD_VERSION || '2.2.35') : '2.2.31'));
		s.src = L.resource('view/equipe-dashboard/i18n.' + targetLang + '.js') + '?v=' + ver;
		s.onload = function() {
			if (targetLang === 'en' && window.ARK_I18N_EN) Object.assign(EN, window.ARK_I18N_EN);
			if (targetLang === 'es' && window.ARK_I18N_ES) Object.assign(ES, window.ARK_I18N_ES);
			if (typeof translateTree === 'function' && document.body) translateTree(document.body);
			resolve();
		};
		s.onerror = function() {
			console.warn('[ARK Router] Falha ao carregar i18n.' + targetLang + '.js, continuando com fallback.');
			resolve();
		};
		document.head.appendChild(s);
	});
}

function _t(text){
	return translateText(text);
}

if (typeof window !== 'undefined') {
	window.loadDashboardLanguage = loadDashboardLanguage;
	window._t = _t;
	window.setClientLanguage = function(lang) {
		dashboardLanguage = lang || 'pt-br';
		window.dashboardLanguage = dashboardLanguage;
		return loadDashboardLanguage(dashboardLanguage);
	};
}
