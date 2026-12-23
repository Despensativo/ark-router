'use strict';
'require view';

return view.extend({
	render: function() {
		var targetUrl = (typeof L !== 'undefined' && L.url)
			? (L.url('admin/equipe-dashboard') + '?modal=kernel-ota')
			: '/cgi-bin/luci/admin/equipe-dashboard?modal=kernel-ota';
		var lang = (typeof document !== 'undefined' && document.documentElement && document.documentElement.lang)
			? String(document.documentElement.lang).toLowerCase()
			: 'pt-br';

		var copy = {
			title: 'Central do Kernel ARK & OpenWrt Stock',
			desc: 'O Attended Sysupgrade genérico foi removido para proteger o Kernel ARK, o ARK Shaper e o ARK Cone. Redirecionando para o atualizador oficial…',
			btn: 'Abrir Central do Kernel ARK'
		};
		if (lang.indexOf('en') === 0) {
			copy = {
				title: 'ARK Kernel & OpenWrt Stock Center',
				desc: 'Generic Attended Sysupgrade was removed to protect ARK Kernel, ARK Shaper, and ARK Cone. Redirecting to the official updater…',
				btn: 'Open ARK Kernel Center'
			};
		} else if (lang.indexOf('es') === 0) {
			copy = {
				title: 'Central del Kernel ARK y OpenWrt Stock',
				desc: 'Attended Sysupgrade genérico fue eliminado para proteger ARK Kernel, ARK Shaper y ARK Cone. Redirigiendo al actualizador oficial…',
				btn: 'Abrir Central del Kernel ARK'
			};
		}

		if (typeof window !== 'undefined' && window.location && typeof window.location.replace === 'function') {
			window.setTimeout(function() {
				window.location.replace(targetUrl);
			}, 40);
		}

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, [copy.title]),
			E('div', { class: 'cbi-section' }, [
				E('p', { style: 'margin: 0 0 12px;' }, [copy.desc]),
				E('a', {
					class: 'btn cbi-button cbi-button-apply',
					href: targetUrl
				}, [copy.btn])
			])
		]);
	},
	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
