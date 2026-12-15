/* ==========================================================================
   ARK Theme Engine — Client-Side Core (ark-theme.js)
   Provides:
   1. Modo Básico (Leigo) vs Modo Avançado (Técnico) Switcher
   2. Password Reveal (Eye Toggle) & Password Strength Meter
   3. Safety Pre-Action Confirmation Modals (Reboot, Flash, Delete)
   4. Real-time In-Table Search Filter for long tables and logs
   5. Modal & Dropdown Escape Handling and Accessible Enhancements
   ========================================================================== */

(function() {
  'use strict';

  if (!String.prototype.format) {
    String.prototype.format = function() {
      var args = arguments;
      var i = 0;
      return this.replace(/%([%sdh])/g, function(m, t) {
        if (t === '%') return '%';
        var v = args[i++];
        return t === 'h' ? escHtml(v) : (v == null ? '' : v);
      });
    };
  }

  function escHtml(val) {
    return String(val == null ? '' : val)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function arkLang() {
    var l = (document.documentElement && document.documentElement.lang) || '';
    var raw = String(l).trim().toLowerCase();
    if (!raw || raw === 'auto') {
      l = '';
      try {
        if (window.localStorage) l = localStorage.getItem('ark_lang') || '';
        if (!l && document.cookie) {
          var cm = document.cookie.match(/(?:^|;\s*)ark_lang=([^;]+)/);
          if (cm) l = decodeURIComponent(cm[1]);
        }
      } catch (e) {}
      raw = String(l).trim().toLowerCase();
      if ((!raw || raw === 'auto') && typeof navigator !== 'undefined' && navigator) {
        var nav = (navigator.languages && navigator.languages.length ? navigator.languages[0] : '') || navigator.language || navigator.userLanguage || '';
        var nraw = String(nav).trim().toLowerCase();
        if (nraw && nraw !== 'auto') {
          l = nraw.indexOf('pt') === 0 ? 'pt' : (nraw.indexOf('es') === 0 ? 'es' : 'en');
        }
      }
    }
    l = String(l || 'pt').trim().toLowerCase();
    return l.indexOf('en') === 0 ? 'en' : (l.indexOf('es') === 0 ? 'es' : 'pt');
  }

  function T(pt, en, es) {
    var l = arkLang();
    return l === 'en' ? en : (l === 'es' && es ? es : pt);
  }

  // LuCI Core Cache-Buster & URL Self-Cleaning
  try {
    if (window.history && window.history.replaceState && window.location.search) {
      var sp = new URLSearchParams(window.location.search);
      if (sp.has('_v') || sp.has('_ts')) {
        sp.delete('_v');
        sp.delete('_ts');
        var qs = sp.toString();
        window.history.replaceState(null, document.title, window.location.pathname + (qs ? '?' + qs : '') + window.location.hash);
      }
    }
    var arkVersion = window.ARK_VERSION;
    if (!arkVersion) {
      var selfScript = document.querySelector('script[src*="ark-theme.js"]');
      if (selfScript) {
        var vm = (selfScript.getAttribute('src') || '').match(/[?&]v=([^&]+)/);
        if (vm) arkVersion = decodeURIComponent(vm[1]);
      }
    }
    if (!arkVersion) arkVersion = '1.5.14';
    window.ARK_VERSION = arkVersion;

    var hookLuciScript = function() {
      var luciScript = document.querySelector('script[src*="/luci.js"]');
      if (luciScript) {
        var cur = luciScript.getAttribute('src') || '';
        if (cur.indexOf('ark=') !== -1) return true;
        if (/[?&]v=/.test(cur)) {
          var newSrc = cur + '&ark=' + encodeURIComponent(arkVersion);
          luciScript.setAttribute('src', newSrc);
          luciScript.src = newSrc;
        }
        return true;
      }
      return false;
    };

    if (!hookLuciScript()) {
      var obs = new MutationObserver(function() {
        if (hookLuciScript()) obs.disconnect();
      });
      obs.observe(document.documentElement, { childList: true, subtree: true });
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', function() { obs.disconnect(); }, { once: true });
      } else {
        setTimeout(function() { obs.disconnect(); }, 2000);
      }
    }
  } catch(e) {}

  var ArkTheme = {
    init: function() {
      try {
        var vp = document.querySelector('meta[name="viewport"]');
        if (vp) vp.setAttribute('content', 'width=device-width, initial-scale=1.0, viewport-fit=cover');
      } catch (e) {}
      document.body.classList.remove('modal-overlay-active');
      this.initSidebarNavigation();
      this.cleanupButtons();
      this.enhancePasswordFields();
      this.enhanceTablesAndLogs();
      this.enhanceTabs();
      this.enhanceSafetyModals();
      this.enhanceModals();
      this.initModalScrollPreservation();
      this.enhanceInterfaceBadges();
      this.initGlobalEscHandler();
      this.enhanceNetlinkCharts();
      this.applyPageTransforms();
      if (location.pathname.indexOf('/status/channel_analysis') !== -1) {
        var chanPoll = setInterval(function() {
          if (document.getElementById('ark-smart-survey')) {
            clearInterval(chanPoll);
          } else {
            ArkTheme.transformChannelAnalysis();
          }
        }, 200);
        setTimeout(function() { clearInterval(chanPoll); }, 8000);
      }
      if (location.pathname.indexOf('/status/processes') !== -1) {
        var selfInit = this;
        var procPoll = setInterval(function() {
          if (document.querySelector('.ark-proc-btn')) {
            clearInterval(procPoll);
          } else {
            selfInit.transformStatusProcesses();
          }
        }, 300);
        setTimeout(function() { clearInterval(procPoll); }, 8000);
      }
      this.injectFeatureGuides();
      this.translateRemainingUI();
      this.hideRedundantOverviewSections();
      this.observeDOM();
    },

    initSidebarNavigation: function() {
      // On login screen, remove sidebar, mobile bar, and backdrop completely
      if (document.body.classList.contains('ark-login-page') || document.querySelector('input[name="luci_password"]')) {
        document.body.classList.add('ark-login-page');
        document.body.classList.remove('modal-overlay-active');
        var ov = document.getElementById('modal_overlay');
        if (ov) { ov.style.display = 'none'; ov.style.opacity = '0'; ov.style.pointerEvents = 'none'; }
        var sb = document.getElementById('ark-sidebar');
        if (sb && sb.parentNode) sb.parentNode.removeChild(sb);
        var mb = document.querySelector('.ark-mobile-bar');
        if (mb && mb.parentNode) mb.parentNode.removeChild(mb);
        var bd = document.getElementById('ark-sidebar-backdrop');
        if (bd && bd.parentNode) bd.parentNode.removeChild(bd);
        return;
      }

      var toggle = document.getElementById('ark-menu-toggle');
      var closeBtn = document.getElementById('ark-sidebar-close');
      var backdrop = document.getElementById('ark-sidebar-backdrop');

      function setOpen(open) {
        if (open) {
          document.body.classList.add('ark-sidebar-open');
        } else {
          document.body.classList.remove('ark-sidebar-open');
        }
      }

      if (toggle) {
        toggle.addEventListener('click', function(e) {
          e.preventDefault();
          e.stopPropagation();
          setOpen(!document.body.classList.contains('ark-sidebar-open'));
        });
      }

      if (closeBtn) {
        closeBtn.addEventListener('click', function(e) {
          e.preventDefault();
          setOpen(false);
        });
      }

      if (backdrop) {
        backdrop.addEventListener('click', function(e) {
          e.preventDefault();
          setOpen(false);
        });
      }

      document.addEventListener('click', function(e) {
        var tgt = e.target && e.target.closest ? e.target : null;
        if (!tgt) return;

        var menuLink = tgt.closest('#topmenu li.dropdown > a.menu');
        if (menuLink) {
          e.preventDefault();
          e.stopPropagation();
          var parentLi = menuLink.parentElement;
          var wasOpen = parentLi && parentLi.classList.contains('open');
          document.querySelectorAll('#topmenu li.dropdown').forEach(function(li) {
            li.classList.remove('open');
          });
          if (parentLi && !wasOpen) {
            parentLi.classList.add('open');
          }
          return;
        }

        // Close sidebar on mobile when navigating
        var navLink = tgt.closest('.ark-sidebar-nav a:not(.menu)');
        if (navLink && window.innerWidth <= 854) {
          setOpen(false);
        }
      });

      function autoExpandActiveMenu() {
        var curPath = window.location.pathname;
        var links = document.querySelectorAll('#topmenu .dropdown-menu a');
        for (var i = 0; i < links.length; i++) {
          var a = links[i];
          var href = a.getAttribute('href') || '';
          if (href && (href === curPath || (curPath.indexOf(href) === 0 && href.length > 15))) {
            a.classList.add('active');
            var parentDropdown = a.closest('li.dropdown');
            if (parentDropdown) parentDropdown.classList.add('open');
            break;
          }
        }
      }

      var topmenu = document.getElementById('topmenu');
      if (topmenu) {
        autoExpandActiveMenu();
        var obs = new MutationObserver(function() {
          autoExpandActiveMenu();
        });
        obs.observe(topmenu, { childList: true, subtree: true });
      }
    },

    initGlobalEscHandler: function() {
      var self = this;
      document.addEventListener('keydown', function(e) {
        if (e.key === 'Escape' || e.keyCode === 27) {
          // 1. Close ARK Safety Modal
          var safety = document.getElementById('ark-safety-modal');
          if (safety) {
            if (typeof safety._arkClose === 'function') safety._arkClose();
            else safety.remove();
            return;
          }

          // 2. Check if a LuCI modal is actually active before calling hideModal/restoreScroll
          var overlayEl = document.getElementById('modal_overlay');
          var overlayVisible = false;
          if (overlayEl) {
            try {
              var ovStyle = window.getComputedStyle ? window.getComputedStyle(overlayEl) : null;
              overlayVisible = !!(overlayEl.querySelector('.modal, .cbi-modal') && ovStyle && ovStyle.display !== 'none' && ovStyle.visibility !== 'hidden' && ovStyle.opacity !== '0');
            } catch (err) {}
          }
          var hasActiveModal = self.isModalActive || document.body.classList.contains('modal-overlay-active') || overlayVisible;
          var activeModal = hasActiveModal ? document.querySelector('#modal_overlay .modal, #modal_overlay .cbi-modal, .cbi-modal, .modal') : null;

          // Block Escape dismissal while an active apply/install progress modal is running
          if (activeModal && typeof self._isApplyingModal === 'function' && self._isApplyingModal(activeModal)) {
            return;
          }

          if (hasActiveModal) {
            var luciUi = (window.L && window.L.ui) || window.ui;
            try {
              if (luciUi && typeof luciUi.hideModal === 'function') {
                luciUi.hideModal();
              } else if (activeModal) {
                var closeBtn = activeModal.querySelector('.ark-modal-close-btn, button.cbi-button-neutral, button.btn-neutral, .close');
                if (closeBtn) closeBtn.click();
              }
            } catch (err) {
            } finally {
              document.body.classList.remove('modal-overlay-active');
              if (typeof ArkTheme.restoreScroll === 'function') ArkTheme.restoreScroll();
            }
            return;
          }

          // 3. Close open custom overlays in DOM (never remove #modal_overlay or native modal divs)
          var customOverlays = document.querySelectorAll('.ark-custom-overlay, .ex-modal-overlay');
          customOverlays.forEach(function(el) {
            if (el && el.parentNode) {
              el.remove();
            }
          });

          // 4. Close ARK v2 drawers & mobile sidebars when open
          var luciDrawer = document.getElementById('ex-v2-luci-drawer');
          var luciBackdrop = document.getElementById('ex-v2-luci-drawer-backdrop');
          if (luciDrawer && luciDrawer.classList.contains('is-open')) {
            luciDrawer.classList.remove('is-open');
            if (luciBackdrop) luciBackdrop.classList.remove('is-open');
          }
          var v2Sidebar = document.getElementById('ex-v2-sidebar');
          var v2Backdrop = document.getElementById('ex-v2-sidebar-backdrop');
          if (v2Sidebar && v2Sidebar.classList.contains('is-mobile-open')) {
            v2Sidebar.classList.remove('is-mobile-open');
            if (v2Backdrop) v2Backdrop.classList.remove('is-open');
          }
          if (document.body.classList.contains('ark-sidebar-open')) {
            document.body.classList.remove('ark-sidebar-open');
          }

          // 5. Close any open details or dropdown menus
          var openDropdowns = document.querySelectorAll('.dropdown.open, .open > .dropdown-menu');
          openDropdowns.forEach(function(d) {
            d.classList.remove('open');
          });
        }
      });
    },

    enhanceModals: function() {
      var self = this;
      // 1. Backdrop click on #modal_overlay outside the modal closes it (unless applying)
      var overlay = document.getElementById('modal_overlay');
      if (overlay && !overlay._arkBound) {
        overlay._arkBound = true;
        overlay.addEventListener('click', function(ev) {
          if (ev.target === overlay) {
            var innerModal = overlay.querySelector('.modal, .cbi-modal');
            if (innerModal && typeof self._isApplyingModal === 'function' && self._isApplyingModal(innerModal)) {
              return;
            }
            var luciUi = (window.L && window.L.ui) || window.ui;
            try {
              if (luciUi && typeof luciUi.hideModal === 'function') {
                luciUi.hideModal();
              }
            } catch (e) {
            } finally {
              document.body.classList.remove('modal-overlay-active');
              if (typeof ArkTheme.restoreScroll === 'function') ArkTheme.restoreScroll();
            }
          }
        });
      }

      // Helper: detect if modal is actively applying changes (blocking progress state only)
      var isApplyingModal = this._isApplyingModal = function(m) {
        if (!m) return false;
        var blocked = false;
        try {
          var hasProgress = !!m.querySelector('.spinning, .cbi-progressbar, [data-indicator="apply"], .btn-spinner, .ark-spinner');
          if (!hasProgress) return false;

          var btns = m.querySelectorAll('button:not(.ark-modal-close-btn), input[type="button"], input[type="submit"], a.cbi-button, a.btn');
          for (var i = 0; i < btns.length; i++) {
            var b = btns[i];
            if (b.disabled || b.getAttribute('aria-disabled') === 'true') continue;
            var st = window.getComputedStyle ? window.getComputedStyle(b) : null;
            if (st && (st.display === 'none' || st.visibility === 'hidden')) continue;
            var txt = (b.textContent || b.value || '').trim().toLowerCase();
            if (txt.indexOf('cancel') !== -1 || txt.indexOf('fechar') !== -1 ||
                txt.indexOf('close') !== -1 || txt.indexOf('cerrar') !== -1 ||
                txt.indexOf('voltar') !== -1 || txt.indexOf('back') !== -1 ||
                txt.indexOf('dismiss') !== -1 || txt.indexOf('dispensar') !== -1 ||
                b.classList.contains('cbi-button-neutral') || b.classList.contains('btn-neutral')) {
              return false;
            }
          }
          blocked = true;
          return true;
        } catch (err) {
          blocked = false;
          return false;
        } finally {
          if (!blocked && m && m.removeAttribute) {
            m.removeAttribute('data-ark-applying');
          }
        }
      };

      // 2. Add top-right sticky close '×' button to active populated modals (desktop & mobile)
      var modals = document.querySelectorAll('.modal, .cbi-modal');
      modals.forEach(function(m) {
        // If modal is actively applying changes or progress, do NOT show or inject close button; remove if present
        if (isApplyingModal(m)) {
          var existingBtn = m.querySelector('.ark-modal-close-btn');
          if (existingBtn && existingBtn.parentNode) existingBtn.parentNode.removeChild(existingBtn);
          return;
        }
        // Ignore empty hidden modal skeleton in DOM
        if (m.children.length === 0 || (m.children.length === 1 && m.children[0].classList.contains('ark-modal-close-btn'))) return;
        if (!m.querySelector('.ark-modal-close-btn')) {
          var closeBtn = document.createElement('button');
          closeBtn.type = 'button';
          closeBtn.className = 'ark-modal-close-btn';
          closeBtn.setAttribute('aria-label', T('Fechar modal', 'Close modal', 'Cerrar modal'));
          closeBtn.title = T('Fechar', 'Close', 'Cerrar');
          closeBtn.textContent = '\u00d7';
          closeBtn.addEventListener('click', function(ev) {
            ev.preventDefault();
            ev.stopPropagation();
            var luciUi = (window.L && window.L.ui) || window.ui;
            try {
              if (luciUi && typeof luciUi.hideModal === 'function') {
                luciUi.hideModal();
              }
            } catch (e) {
            } finally {
              document.body.classList.remove('modal-overlay-active');
              if (typeof ArkTheme.restoreScroll === 'function') ArkTheme.restoreScroll();
            }
          });
          m.insertBefore(closeBtn, m.firstChild);
        }
      });
    },

    savedScrollY: 0,
    savedMrScrollY: 0,
    savedMainScrollY: 0,
    isModalActive: false,

    recordScroll: function() {
      if (this.isModalActive || document.body.classList.contains('modal-overlay-active')) return;
      var winY = window.scrollY || window.pageYOffset || document.documentElement.scrollTop || document.body.scrollTop || 0;
      this.savedScrollY = winY;
      var mr = document.querySelector('.main-right');
      this.savedMrScrollY = mr ? (mr.scrollTop || 0) : 0;
      var m = document.querySelector('.main');
      this.savedMainScrollY = m ? (m.scrollTop || 0) : 0;
    },

    restoreScroll: function() {
      var self = this;
      this.isModalActive = false;
      var targetY = this.savedScrollY;
      var targetMrY = this.savedMrScrollY;
      var targetMainY = this.savedMainScrollY;
      this.savedScrollY = 0;
      this.savedMrScrollY = 0;
      this.savedMainScrollY = 0;

      if (targetY <= 0 && targetMrY <= 0 && targetMainY <= 0) return;

      var doRestore = function() {
        if (self.isModalActive) return;
        if (targetY > 0) {
          window.scrollTo(0, targetY);
          if (document.documentElement) document.documentElement.scrollTop = targetY;
          if (document.body) document.body.scrollTop = targetY;
        }
        if (targetMrY > 0) {
          var mr = document.querySelector('.main-right');
          if (mr) mr.scrollTop = targetMrY;
        }
        if (targetMainY > 0) {
          var m = document.querySelector('.main');
          if (m) m.scrollTop = targetMainY;
        }
      };

      doRestore();
      if (window.requestAnimationFrame) {
        window.requestAnimationFrame(function() {
          doRestore();
          window.requestAnimationFrame(doRestore);
        });
      }
      setTimeout(doRestore, 30);
      setTimeout(doRestore, 100);
      setTimeout(doRestore, 250);
    },

    initModalScrollPreservation: function() {
      var self = this;
      if (self._scrollPreserveInit) return;
      self._scrollPreserveInit = true;

      // 1. Listen continuously to user scroll while no modal is active
      var onScroll = function() {
        self.recordScroll();
      };
      window.addEventListener('scroll', onScroll, { passive: true });
      document.addEventListener('scroll', onScroll, { passive: true, capture: true });

      // 2. Hook into window.L.ui or window.ui showModal / hideModal if present
      var hookUi = function() {
        var luciUi = (window.L && window.L.ui) || window.ui;
        if (!luciUi || luciUi._arkScrollHooked) return;
        luciUi._arkScrollHooked = true;

        var origShow = luciUi.showModal;
        if (typeof origShow === 'function') {
          luciUi.showModal = function() {
            self.recordScroll();
            self.isModalActive = true;
            var res;
            try {
              res = origShow.apply(this, arguments);
            } catch (err) {
              self.isModalActive = false;
              throw err;
            }
            if (window.innerWidth <= 854 || (window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) {
              setTimeout(function() {
                var act = document.activeElement;
                if (act && /^(INPUT|SELECT|TEXTAREA)$/.test(act.tagName)) {
                  try { act.blur(); } catch (e) {}
                }
                var ov = document.getElementById('modal_overlay');
                if (ov) ov.scrollTop = 0;
              }, 0);
            }
            return res;
          };
        }

        var origHide = luciUi.hideModal;
        if (typeof origHide === 'function') {
          luciUi.hideModal = function() {
            try {
              return origHide.apply(this, arguments);
            } finally {
              self.restoreScroll();
            }
          };
        }
      };

      hookUi();
      setTimeout(hookUi, 500);
      setTimeout(hookUi, 1500);

      // 3. MutationObserver on document.body class to catch modal-overlay-active additions/removals
      if (window.MutationObserver) {
        var bodyObs = new MutationObserver(function(mutations) {
          mutations.forEach(function(mut) {
            if (mut.attributeName === 'class') {
              var isActive = document.body.classList.contains('modal-overlay-active');
              if (isActive && !self.isModalActive) {
                self.recordScroll();
                self.isModalActive = true;
                if (window.innerWidth <= 854 || (window.matchMedia && window.matchMedia('(pointer: coarse)').matches)) {
                  setTimeout(function() {
                    var act = document.activeElement;
                    if (act && /^(INPUT|SELECT|TEXTAREA)$/.test(act.tagName)) {
                      try { act.blur(); } catch (e) {}
                    }
                    var ov = document.getElementById('modal_overlay');
                    if (ov) ov.scrollTop = 0;
                  }, 0);
                }
              } else if (!isActive && self.isModalActive) {
                self.restoreScroll();
              }
            }
          });
        });
        bodyObs.observe(document.body, { attributes: true, attributeFilter: ['class'] });
      }
    },

    injectFeatureGuides: function() {
      if (document.body.classList.contains('ark-login-page') || document.querySelector('input[name="luci_password"]')) return;

      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;

      var path = location.pathname;
      var guideRoutes = [
        '/network/wireless', '/network/network', '/system/flash', '/network/diagnostics',
        '/system/reboot', '/network/firewall', '/network/dhcp', '/network/mwan',
        '/status/overview', '/system/system', '/status/processes', '/network/switch',
        '/network/vlan', '/nlbw/display', '/system/leds', '/services/uhttpd',
        '/status/syslog', '/status/dmesg', '/system/startup', '/status/iptables',
        '/services/upnp', '/status/realtime'
      ];
      var hasRoute = false;
      for (var i = 0; i < guideRoutes.length; i++) {
        if (path.indexOf(guideRoutes[i]) !== -1) {
          hasRoute = true;
          break;
        }
      }
      if (!hasRoute) return;

      var existingGuide = document.getElementById('ark-feature-guide');
      if (existingGuide && path.indexOf('/network/wireless') === -1) return;

      if (typeof window.ARK_THEME_GUIDES !== 'function') {
        if (!ArkTheme._guidesLoading && !ArkTheme._guidesFailed) {
          ArkTheme._guidesLoading = true;
          var themeScript = document.querySelector('script[src*="ark-theme.js"]');
          var srcBase = '/luci-static/ark/';
          var qs = '?v=' + encodeURIComponent(window.ARK_VERSION || '1.5.14');
          if (themeScript) {
            var rawSrc = themeScript.getAttribute('src') || '';
            var qIdx = rawSrc.indexOf('?');
            if (qIdx !== -1) qs = rawSrc.slice(qIdx);
            var cleanPath = qIdx !== -1 ? rawSrc.slice(0, qIdx) : rawSrc;
            srcBase = cleanPath.replace(/[^/]*$/, '');
          }
          var s = document.createElement('script');
          s.src = srcBase + 'ark-guides.js' + qs;
          s.async = true;
          s.onload = function() {
            ArkTheme._guidesLoading = false;
            ArkTheme.injectFeatureGuides();
          };
          s.onerror = function() {
            ArkTheme._guidesLoading = false;
            ArkTheme._guidesFailed = true;
          };
          (document.head || document.documentElement).appendChild(s);
        }
        return;
      }

      var lang = arkLang();
      var guide = window.ARK_THEME_GUIDES(path, lang, existingGuide);

      if (!guide || guide.skip) return;

      var box = (existingGuide && existingGuide.tagName === 'DETAILS') ? existingGuide : document.createElement('details');
      if (existingGuide && existingGuide.tagName !== 'DETAILS' && existingGuide.parentNode) {
        existingGuide.parentNode.replaceChild(box, existingGuide);
      }
      box.id = 'ark-feature-guide';
      box.className = 'ark-guide-box';
      if (guide.band) box.setAttribute('data-ark-band', guide.band);
      var badgeText = T('💡 Ajuda & Dicas\u00a0▾', '💡 Tips & Guide\u00a0▾', '💡 Consejos y Guía\u00a0▾');
      box.innerHTML = '<summary class="ark-guide-title"><span>📘 ' + guide.title + '</span><span class="ark-guide-badge">' + badgeText + '</span></summary><div class="ark-guide-content"><div class="ark-guide-item"><strong>📌 ' + T('Para que serve:', 'What it is:', 'Para qué sirve:') + '</strong> <span>' + guide.serve + '</span></div><div class="ark-guide-item"><strong>🛠️ ' + T('O que fazer:', 'What to do:', 'Qué hacer:') + '</strong> <span>' + guide.fazer + '</span></div><div class="ark-guide-item rec"><strong>💡 ' + T('Recomendação ARK:', 'ARK Recommendation:', 'Recomendación ARK:') + '</strong> <span>' + guide.rec + '</span></div></div>';

      if (!existingGuide) {
        var target = view.querySelector('.ark-hero-banner, .ark-action-grid, .ark-wireless-grid, .ark-iface-grid, .ark-admin-card, .ark-diag-grid, .cbi-map, h2') || view.firstChild;
        if (target && target.parentNode) {
          target.parentNode.insertBefore(box, target);
        } else {
          view.insertBefore(box, view.firstChild);
        }
      }
    },

    enhanceTabs: function() {
      var tabmenus = document.querySelectorAll('ul.cbi-tabmenu, ul.tabs, #tabmenu');
      tabmenus.forEach(function(menu) {
        // Enhance individual tab items
        var items = menu.querySelectorAll('li');
        items.forEach(function(li) {
          var a = li.querySelector('a');
          if (!a) return;

          var txt = a.textContent.trim();

          // Startup tab icons & tooltips
          if (txt === 'Scripts de iniciação' || txt === 'Initscripts' || txt === 'Scripts de inicio') {
            a.innerHTML = '<span style="margin-right:6px;">⚙️</span> ' + T('Scripts de Iniciação', 'Initscripts', 'Scripts de Inicio');
            a.title = T('Ativar, desativar, reiniciar ou parar serviços instalados no sistema', 'Enable, disable, restart, or stop installed system services', 'Activar, desactivar, reiniciar o detener servicios instalados');
          } else if (txt === 'Iniciação local' || txt === 'Local Startup' || txt === 'Inicio local') {
            a.innerHTML = '<span style="margin-right:6px;">📜</span> ' + T('Iniciação Local (/etc/rc.local)', 'Local Startup (/etc/rc.local)', 'Inicio Local (/etc/rc.local)');
            a.title = T('Comandos e scripts personalizados executados na inicialização', 'Custom commands and scripts executed at startup', 'Comandos y scripts personalizados ejecutados al inicio');
          }

          // Active tab tactile feedback if clicked again
          if (!a.getAttribute('data-ark-click-bound')) {
            a.setAttribute('data-ark-click-bound', 'true');
            a.addEventListener('click', function() {
              if (!li.classList.contains('cbi-tab-disabled')) {
                a.style.transform = 'scale(0.96)';
                setTimeout(function() { a.style.transform = ''; }, 150);
              }
            });
          }
        });

        // Fail-safe delegated switcher for UI tabs
        if (!menu.getAttribute('data-ark-tab-delegated')) {
          menu.setAttribute('data-ark-tab-delegated', 'true');
          menu.addEventListener('click', function(ev) {
            var targetA = ev.target.closest('a');
            if (!targetA) return;
            var targetLi = targetA.closest('li[data-tab]');
            if (!targetLi) return;

            var tabName = targetLi.getAttribute('data-tab');
            if (!tabName) return;

            // Update tab button classes immediately
            menu.querySelectorAll('li[data-tab]').forEach(function(item) {
              if (item.getAttribute('data-tab') === tabName) {
                item.classList.add('cbi-tab');
                item.classList.remove('cbi-tab-disabled');
              } else {
                item.classList.remove('cbi-tab');
                item.classList.add('cbi-tab-disabled');
              }
            });

            // Find the sibling group container and enforce display styles
            var group = menu.nextElementSibling;
            if (group) {
              var panes = group.querySelectorAll('[data-tab]');
              panes.forEach(function(p) {
                if (p.tagName === 'LI') return;
                if (p.getAttribute('data-tab') === tabName) {
                  p.setAttribute('data-tab-active', 'true');
                  p.style.display = 'block';
                } else {
                  p.setAttribute('data-tab-active', 'false');
                  p.style.display = 'none';
                }
              });
            }
          });
        }
      });
    },

    translateRemainingUI: function() {
      var lang = arkLang();
      if (lang === 'en') return;

      var isEs = (lang === 'es');
      var idx = isEs ? 1 : 0;

      // Compact [pt, es] map (es omitted when identical to pt)
      var pairs = {
        'Save & Apply': ['Salvar e Aplicar', 'Guardar y Aplicar'], 'Apply unchecked': ['Aplicar sem verificar', 'Aplicar sin comprobar'], 'Save': ['Salvar Ajustes', 'Guardar Ajustes'],
        'Reset': ['Redefinir Padrões', 'Restablecer'], 'Restart': ['Reiniciar'], 'Stop': ['Parar', 'Detener'],
        'Edit': ['Editar'], 'Delete': ['Excluir', 'Eliminar'], 'Remove': ['Remover', 'Eliminar'],
        'Scan': ['Escanear Redes'], 'Add': ['Adicionar', 'Añadir'], 'Add new interface...': ['Adicionar Nova Interface...', 'Añadir Nueva Interfaz...'],
        'New interface name...': ['Nome da nova interface...', 'Nombre de la nueva interfaz...'], 'Protocol of the new interface': ['Protocolo da nova interface', 'Protocolo de la nueva interfaz'], 'Create interface': ['Criar Interface', 'Crear Interfaz'],
        'DHCP client': ['Cliente DHCP (Automático)'], 'Static address': ['Endereço IP Estático', 'Dirección IP Estática'], 'unspecified': ['Não especificado', 'No especificado'],
        'Device': ['Dispositivo de Rede', 'Dispositivo de Red'], 'Devices': ['Dispositivos de Rede', 'Dispositivos de Red'], 'Global network options': ['Opções Globais de Rede', 'Opciones Globales de Red'],
        'Bring up on boot': ['Iniciar na inicialização do sistema', 'Iniciar en el arranque del sistema'], 'Use default gateway': ['Usar gateway padrão', 'Usar puerta de enlace predeterminada'], 'Use DNS servers advertised by peer': ['Usar servidores DNS do provedor', 'Usar servidores DNS del proveedor'],
        'Use custom DNS servers': ['Usar servidores DNS personalizados'], 'Override MAC address': ['Substituir endereço MAC', 'Reemplazar dirección MAC'], 'Advanced Settings': ['Configurações Avançadas', 'Configuración Avanzada'],
        'Physical Settings': ['Configurações Físicas', 'Configuración Física'], 'Firewall Settings': ['Configurações de Firewall', 'Configuración del Cortafuegos'], 'DHCP Server': ['Servidor DHCP'],
        'Generate archive': ['Gerar Cópia de Segurança', 'Generar Copia de Seguridad'], 'Perform reset': ['Restaurar de Fábrica', 'Restablecer de Fábrica'], 'Upload archive...': ['Enviar Cópia...', 'Subir Copia...'],
        'Flash image...': ['Gravar Imagem...', 'Grabar Imagen...'], 'Save mtdblock': ['Salvar Bloco MTD', 'Guardar Bloque MTD'], 'Open list...': ['Abrir Lista...'],
        'Enable': ['Ativar', 'Activar'], 'Disable': ['Desativar', 'Desactivar'], 'Back': ['Voltar', 'Volver'],
        'Dismiss': ['Fechar', 'Cerrar'], 'Cancel': ['Cancelar'], 'Confirm': ['Confirmar'],
        'Back to overview': ['Voltar à Visão Geral', 'Volver al Estado General'], 'Applying changes': ['Aplicando alterações…', 'Aplicando cambios…'], 'Configuration applied': ['Configuração aplicada!', '¡Configuración aplicada!'],
        'Waiting for changes to take effect...': ['Aguardando aplicação das alterações…', 'Esperando a que se apliquen los cambios…'], 'Changes applied.': ['Alterações aplicadas com sucesso.', 'Cambios aplicados con éxito.'],
        'Roll back': ['Reverter', 'Revertir'], 'Rollback': ['Reversão de Segurança', 'Reversión de Seguridad'], 'Checking connectivity': ['Verificando conectividade…', 'Comprobando conectividad…'],
        'Wireless Overview': ['Centro de Comando Wi-Fi', 'Centro de Mando Wi-Fi'], 'Associated Stations': ['Dispositivos Conectados no Wi-Fi', 'Dispositivos Conectados a la Wi-Fi'], 'Active DHCP Leases': ['Dispositivos Conectados na Rede Local (DHCP)', 'Dispositivos Conectados en Red Local (DHCP)'],
        'Active DHCPv6 Leases': ['Dispositivos Conectados via IPv6', 'Dispositivos Conectados mediante IPv6'], 'Network Utilities': ['Utilitários e Diagnósticos de Rede', 'Utilidades y Diagnósticos de Red'], 'Router Password': ['Senha do Administrador', 'Contraseña del Administrador'],
        'SSH Access': ['Acesso Remoto SSH', 'Acceso Remoto SSH'], 'SSH-Keys': ['Chaves Públicas SSH', 'Claves Públicas SSH'], 'General Settings': ['Configurações Gerais', 'Configuración General'],
        'Time Synchronization': ['Sincronização de Data e Hora', 'Sincronización de Fecha y Hora'], 'Language and Style': ['Idioma e Tema', 'Idioma y Tema'], 'Download backup': ['Baixar Cópia de Segurança', 'Descargar Copia de Seguridad'],
        'Reset to defaults': ['Restaurar Padrões de Fábrica', 'Restablecer Valores de Fábrica'], 'Restore backup': ['Restaurar Cópia de Segurança', 'Restaurar Copia de Seguridad'], 'Flash new firmware image': ['Gravar Nova Imagem de Firmware', 'Grabar Nueva Imagen de Firmware'],
        'Actions': ['Ações Principais', 'Acciones Principales'], 'Configuration': ['Ajustes Salvos', 'Ajustes Guardados'], 'Interfaces': ['Interfaces de Rede', 'Interfaces de Red'],
        'Hostname': ['Nome do Roteador', 'Nombre del Router'], 'Model': ['Modelo'], 'Architecture': ['Processador / Arquitetura', 'Procesador / Arquitectura'],
        'Firmware Version': ['Versão do Sistema', 'Versión del Sistema'], 'Kernel Version': ['Versão do Kernel', 'Versión del Kernel'], 'Local Time': ['Hora Local'],
        'Uptime': ['Tempo de Atividade', 'Tiempo de Actividad'], 'Load Average': ['Carga da CPU', 'Carga de la CPU'], 'MAC-Address': ['Endereço MAC', 'Dirección MAC'],
        'Network': ['Rede', 'Red'], 'Signal / Noise': ['Sinal / Ruído', 'Señal / Ruido'], 'RX Rate / TX Rate': ['Download / Upload', 'Descarga / Subida'],
        'No information available': ['Nenhum dispositivo conectado no momento.', 'No hay dispositivos conectados en este momento.'], 'Auto Refresh': ['Atualização Automática', 'Actualización Automática'], 'Collecting data...': ['Coletando informações...', 'Recopilando información...'],
        'System log': ['Registros de Mensagens do Sistema', 'Registros de Mensajes del Sistema'], 'Kernel Log': ['Registros de Eventos do Kernel', 'Registros de Eventos del Kernel'], 'Processes': ['Processos em Execução', 'Procesos en Ejecución'],
        'Routing Table': ['Tabela de Rotas', 'Tabla de Enrutamiento'], 'Routing': ['Tabela de Roteamento', 'Tabla de Enrutamiento'], 'System Log': ['Registros do Sistema', 'Registros del Sistema'],
        'Channel Analysis': ['Análise de Canais Wi-Fi', 'Análisis de Canales Wi-Fi'], 'Realtime Graphs': ['Gráficos em Tempo Real', 'Gráficos en Tiempo Real'], 'Realtime Telemetry': ['Telemetria em Tempo Real', 'Telemetría en Tiempo Real'], 'WireGuard': ['VPN WireGuard'],
        'Status': ['Status', 'Estado'], 'System': ['Sistema'], 'Administration': ['Administração e Senha', 'Administración y Contraseña'],
        'Software': ['Gerenciador de Pacotes', 'Gestor de Paquetes'], 'Startup': ['Inicialização de Serviços', 'Inicio de Servicios'], 'Scheduled Tasks': ['Tarefas Agendadas (Cron)', 'Tareas Programadas (Cron)'],
        'Mount Points': ['Pontos de Montagem', 'Puntos de Montaje'], 'Attended Sysupgrade': ['Atualização Assistida', 'Actualización Asistida'], 'LED Configuration': ['Configuração de LEDs', 'Configuración de LEDs'],
        'Reboot': ['Reinicialização', 'Reinicio del Sistema'], 'Services': ['Serviços Adicionais', 'Servicios Adicionales'], 'Wireless': ['Redes Sem Fio (Wi-Fi)', 'Redes Inalámbricas (Wi-Fi)'],
        'DHCP': ['Servidor DHCP'], 'DNS': ['Servidor DNS'], 'Firewall': ['Firewall e Segurança', 'Cortafuegos y Seguridad'],
        'Log out': ['Sair do Painel', 'Cerrar Sesión'], 'Refreshing': ['Atualizando...', 'Actualizando...'], 'Load': ['Carga da CPU', 'Carga de CPU'],
        'Bandwidth': ['Largura de Banda', 'Ancho de Banda'], 'Connections': ['Sessões Ativas', 'Conexiones Activas'], 'Conexões': ['Sessões Ativas', 'Conexiones Activas'],
        'NAT Rules': ['Regras de NAT', 'Reglas de NAT'], 'IP Sets': ['Conjuntos de IPs (IPset)', 'Conjuntos de IP (IPset)'], 'Sync with browser': ['Sincronizar com Navegador', 'Sincronizar con el Navegador'],
        'Sync with NTP-Server': ['Sincronizar com Servidor NTP', 'Sincronizar con Servidor NTP'], 'Perform reboot': ['Reiniciar Roteador', 'Reiniciar Router'], 'Hang Up': ['Recarregar (HUP)', 'Recargar (HUP)'],
        'Terminate': ['Finalizar (TERM)'], 'Kill': ['Forçar Parada (KILL)', 'Forzar Parada (KILL)'], 'System load': ['Carga do Sistema (CPU)', 'Carga del Sistema (CPU)'],
        'System Properties': ['Propriedades do Sistema', 'Propiedades del Sistema'], 'Enable SYN-flood protection': ['Proteção contra SYN-Flood', 'Protección contra ataques SYN-Flood'], 'Drop invalid packets': ['Descartar pacotes inválidos', 'Descartar paquetes inválidos'],
        'Input': ['Entrada (Input)'], 'Output': ['Saída (Output)', 'Salida (Output)'], 'Forward': ['Encaminhamento (Forward)', 'Reenvío (Forward)'],
        'accept': ['Aceitar (Accept)', 'Aceptar (Accept)'], 'reject': ['Rejeitar (Reject)', 'Rechazar (Reject)'], 'drop': ['Descartar (Drop)'],
        'Firewall - Zone Settings': ['Firewall - Zonas de Segurança', 'Cortafuegos - Zonas de Seguridad'], 'Port Forwards': ['Redirecionamento de Portas', 'Reenvío de Puertos'], 'Traffic Rules': ['Regras de Tráfego', 'Reglas de Tráfico'],
        'Custom Rules': ['Regras Personalizadas', 'Reglas Personalizadas'], 'Diagnostics': ['Diagnósticos de Rede', 'Diagnósticos de Red'], 'Backup / Flash Firmware': ['Backup e Firmware', 'Copia de Seguridad y Firmware'],
        'DHCP and DNS': ['Servidor DHCP e DNS', 'Servidor DHCP y DNS'], 'Static Leases': ['Endereços IP Fixos (Leases Estáticos)', 'Direcciones IP Fijas (Leases Estáticos)'], 'IP Address': ['Endereço IP', 'Dirección IP'],
        'IP address': ['Endereço IP', 'Dirección IP'], 'Netmask': ['Máscara de Rede', 'Máscara de Red'], 'Gateway': ['Gateway Padrão', 'Puerta de Enlace Predeterminada'],
        'DNS server': ['Servidor DNS'], 'DNS servers': ['Servidores DNS'], 'IPv6-Address': ['Endereço IPv6', 'Dirección IPv6'],
        'Transfer': ['Tráfego', 'Tráfico'], 'Transmit': ['Enviados (TX)', 'Transmitidos (TX)'], 'Receive': ['Recebidos (RX)', 'Recibidos (RX)'],
        'No password set!': ['Nenhuma senha definida!', '¡Ninguna contraseña configurada!'], 'There is no password set on this router. Please configure a root password to protect the web interface.': ['Não há nenhuma senha configurada neste roteador. Por favor, configure uma senha para o usuário root a fim de proteger o painel.', 'No hay contraseña configurada en este router. Por favor configure una contraseña para el usuario root para proteger la interfaz web.'],
        'Go to password configuration...': ['Configurar senha de acesso…', 'Configurar contraseña de acceso…'], 'JavaScript required!': ['JavaScript obrigatório!', '¡JavaScript requerido!'], 'You must enable JavaScript in your browser or LuCI will not work properly.': ['Você precisa habilitar o JavaScript no seu navegador para que o painel funcione corretamente.', 'Debe habilitar JavaScript en su navegador para que LuCI funcione correctamente.'],
        'Authorization Required': ['Autenticação Necessária', 'Autenticación Requerida'], 'Please enter your username and password.': ['Por favor, digite seu usuário e senha.', 'Por favor ingrese su usuario y contraseña.'],
        'Username': ['Usuário', 'Usuario'], 'Password': ['Senha', 'Contraseña'], 'Log in': ['Entrar no Painel', 'Entrar al Panel'],
        'An optional, short description for this device': ['Uma descrição breve e opcional para este dispositivo', 'Una descripción breve y opcional para este dispositivo'], 'Here you can configure the basic aspects of your device like its hostname or the timezone.': ['Aqui você pode configurar os aspectos básicos do seu roteador, como nome de rede (hostname) e fuso horário.', 'Aquí puede configurar los aspectos básicos de su dispositivo como su nombre de host o la zona horaria.'],
        'This list gives an overview over currently running system processes and their status.': ['Esta lista exibe os processos atualmente em execução na memória RAM e seus respectivos status.', 'Esta lista muestra los procesos que se están ejecutando actualmente en la memoria RAM y su estado.'],
        'Load Average is a metric that is used by Linux to keep track of system resources.': ['A carga média (Load Average) indica a demanda de processamento da CPU ao longo do tempo.', 'La carga promedio (Load Average) es una métrica utilizada para monitorear el uso de la CPU a lo largo del tiempo.']
      };

      var activeDict = {};
      for (var pk in pairs) {
        activeDict[pk] = pairs[pk][idx] || pairs[pk][0];
      }

      // 1. Sidebar & Menu Navigation Links
      var navLinks = document.querySelectorAll('#topmenu a, .ark-sidebar-nav a, .nav > li > a, .dropdown-menu > li > a');
      navLinks.forEach(function(a) {
        var t = a.textContent.trim();
        if (activeDict[t]) {
          if (a.children.length === 0) {
            a.textContent = activeDict[t];
          } else {
            for (var i = 0; i < a.childNodes.length; i++) {
              var n = a.childNodes[i];
              if (n.nodeType === Node.TEXT_NODE && n.textContent.trim() === t) {
                n.textContent = activeDict[t];
                break;
              }
            }
          }
        }
      });

      // 2. Alert Banners
      var alertBanners = document.querySelectorAll('.alert-message');
      alertBanners.forEach(function(banner) {
        var h = banner.querySelector('h4');
        if (h && activeDict[h.textContent.trim()]) h.textContent = activeDict[h.textContent.trim()];
        var ps = banner.querySelectorAll('p');
        ps.forEach(function(p) {
          var pt = p.textContent.trim();
          if (activeDict[pt]) p.textContent = activeDict[pt];
        });
        var as = banner.querySelectorAll('a');
        as.forEach(function(a) {
          var at = a.textContent.trim();
          if (activeDict[at]) a.textContent = activeDict[at];
        });
      });

      // 3. Buttons & Inputs
      var btns = document.querySelectorAll('button, input[type="submit"], input[type="button"], a.btn, a.cbi-button');
      btns.forEach(function(b) {
        if (b.tagName === 'INPUT') {
          var val = (b.value || '').trim();
          if (val === 'Limpar' || val === 'Reset') {
            b.value = isEs ? '↩️ Deshacer Cambios' : '↩️ Desfazer Alterações';
            b.title = isEs ? 'Descarta los cambios no guardados' : 'Descarta as alterações não salvas nesta tela e recarrega os dados originais';
          } else if (val === 'Apagar' && b.closest('.cbi-section-remove')) {
            b.value = isEs ? '🗑️ Eliminar Instancia' : '🗑️ Apagar Instância';
            b.title = isEs ? 'Elimina esta instancia' : 'Exclui esta instância de serviço';
          } else if (activeDict[val]) {
            b.value = activeDict[val];
          }
        } else {
          var t = b.textContent.trim();
          if (t === 'Limpar' || t === 'Reset') {
            b.textContent = isEs ? '↩️ Deshacer Cambios' : '↩️ Desfazer Alterações';
            b.title = isEs ? 'Descarta los cambios no guardados' : 'Descarta as alterações não salvas nesta tela e recarrega os dados originais';
          } else if (activeDict[t]) {
            b.textContent = activeDict[t];
          }
        }
      });

      // 4. Headings & Tabs
      var headings = document.querySelectorAll('h2, h3, h4, legend, .cbi-value-title, th, .th, .cbi-tab a, ul.tabs > li > a, ul.cbi-tabmenu > li > a, .modal h3, .modal h4, .cbi-modal h3, .cbi-modal h4');
      headings.forEach(function(h) {
        var t = h.textContent.trim();
        if (activeDict[t]) h.textContent = activeDict[t];
      });

      // 5. Placeholders & Descriptions
      var placeholders = document.querySelectorAll('.tr.placeholder td, .tr.placeholder .td, em');
      placeholders.forEach(function(p) {
        var t = p.textContent.trim();
        if (activeDict[t]) p.textContent = activeDict[t];
      });

      var inputs = document.querySelectorAll('input[placeholder], textarea[placeholder]');
      inputs.forEach(function(inp) {
        var ph = (inp.getAttribute('placeholder') || '').trim();
        if (activeDict[ph]) inp.setAttribute('placeholder', activeDict[ph]);
      });

      // 6. Safe Dropdown Option Items ONLY (never wipe root custom element)
      var dropdownItems = document.querySelectorAll('.cbi-dropdown > ul > li');
      dropdownItems.forEach(function(item) {
        var t = (item.textContent || '').trim();
        if (activeDict[t]) item.textContent = activeDict[t];
      });

      var descrs = document.querySelectorAll('.cbi-map-descr, .cbi-value-description, .cbi-section-descr');
      descrs.forEach(function(d) {
        var t = d.textContent.trim();
        if (activeDict[t]) d.textContent = activeDict[t];
      });

      // 7. Refreshing indicator
      var ind = document.getElementById('indicators') || document.querySelector('.ark-indicators');
      if (ind) {
        var it = ind.textContent.trim();
        if (activeDict[it]) ind.textContent = activeDict[it];
      }

      // 4. Empty Section Revert Warning Banner (e.g. if an instance was deleted by mistake)
      var emptyNotices = document.querySelectorAll('.cbi-section-empty, .cbi-section-node-empty, em');
      emptyNotices.forEach(function(em) {
        var txt = (em.textContent || '').trim().toLowerCase();
        if (txt.indexOf('não possui nenhum valor') !== -1 || txt.indexOf('no values yet') !== -1) {
          var secNode = em.closest('.cbi-section');
          if (secNode && !secNode.querySelector('.ark-revert-banner')) {
            var banner = document.createElement('div');
            banner.className = 'alert-message warning ark-revert-banner';
            banner.style.marginTop = '12px';
            banner.style.marginBottom = '16px';
            banner.style.display = 'flex';
            banner.style.alignItems = 'center';
            banner.style.justifyContent = 'space-between';
            banner.style.gap = '12px';
            banner.style.flexWrap = 'wrap';
            banner.innerHTML = '<div><strong>' + T('⚠️ Atenção: Nenhuma instância configurada nesta seção!', '⚠️ Warning: No instance configured in this section!', '⚠️ Atención: ¡No hay ninguna instancia configurada en esta sección!') + '</strong><br><span style="font-size:12.5px;">' + T('Se você apagou por engano, você pode recuperar os dados originais salvos no roteador antes de salvar:', 'If you deleted it by mistake, you can restore the original saved configuration before applying:', 'Si lo eliminó por error, puede restaurar los datos originales guardados antes de aplicar:') + '</span></div><button type="button" class="btn btn-primary" style="padding:6px 14px;font-weight:600;">' + T('↩️ Desfazer e Restaurar', '↩️ Undo & Restore', '↩️ Deshacer y Restaurar') + '</button>';
            banner.querySelector('button').addEventListener('click', function() {
              var resetBtn = document.querySelector('.cbi-button-reset, input[name*="reset"], button[name*="reset"]');
              if (resetBtn) {
                resetBtn.click();
              } else {
                location.reload();
              }
            });
            em.parentNode.insertBefore(banner, em);
          }
        }
      });
    },

    enhancePasswordFields: function() {
      // 1. Suppress legacy LuCI reveal button (*) so only ARK eye toggle is shown
      var legacyToggles = document.querySelectorAll('button[title*="Reveal/hide password"], button[title*="password"], button[title*="senha"], button[title*="Revele"], button[title*="oculte"], button[aria-label*="senha"], button[aria-label*="password"]');
      legacyToggles.forEach(function(btn) {
        var txt = btn.textContent.trim();
        if (txt === '∗' || txt === '*' || txt === '') {
          btn.style.setProperty('display', 'none', 'important');
        }
      });

      // 2. Wrap and add eye toggle only for real, visible inputs that do not already have a reveal button
      var passInputs = document.querySelectorAll('input[type="password"]:not([data-ark-eye="true"])');
      var firstProcessed = false;

      passInputs.forEach(function(input) {
        // Skip hidden dummy autofill inputs
        if (input.style.position === 'absolute' || 
            input.getAttribute('aria-hidden') === 'true' || 
            input.tabIndex === -1 || 
            (!input.id && !input.name)) {
          return;
        }

        input.setAttribute('data-ark-eye', 'true');

        var parent = input.parentElement;
        var existingBtn = parent ? parent.querySelector('.ark-pwd-toggle') : null;

        if (!existingBtn && parent) {
          // Hide any legacy reveal button in parent
          var legacyInParent = parent.querySelectorAll('button.cbi-button-neutral, button[title*="senha"], button[title*="password"], button[title*="Revele"]');
          legacyInParent.forEach(function(lb) {
            var ltxt = lb.textContent.trim();
            if (ltxt === '∗' || ltxt === '*' || ltxt === '') {
              lb.style.setProperty('display', 'none', 'important');
            }
          });

          var wrap = document.createElement('div');
          wrap.className = 'ark-pwd-wrap';
          parent.insertBefore(wrap, input);
          wrap.appendChild(input);

          var pwdLbl = T('Mostrar / Ocultar Senha', 'Show / Hide Password', 'Mostrar / Ocultar Contraseña');
          var toggle = document.createElement('button');
          toggle.type = 'button';
          toggle.className = 'ark-pwd-toggle';
          toggle.title = pwdLbl;
          toggle.setAttribute('aria-label', pwdLbl);
          toggle.innerHTML = '👁️';
          toggle.tabIndex = -1;

          toggle.addEventListener('click', function(e) {
            e.preventDefault();
            if (input.type === 'password') {
              input.type = 'text';
              toggle.classList.add('showing');
            } else {
              input.type = 'password';
              toggle.classList.remove('showing');
            }
          });
          wrap.appendChild(toggle);
        }

        // Add strength meter ONLY for the primary password input (pw1) on system admin
        var isSystemAdmin = (location.pathname.indexOf('/system/admin') !== -1);
        var isPrimary = (!firstProcessed && isSystemAdmin) || (input.name && input.name.indexOf('pw1') !== -1);

        if (isPrimary && !document.querySelector('.ark-pwd-meter')) {
          firstProcessed = true;
          var lblRule = T('Mínimo 4 Caracteres', 'Minimum 4 Characters', 'Mínimo 4 Caracteres');
          var lblPrompt = T('Força da Senha: Mínimo de 4 caracteres', 'Password Strength: min. 4 characters', 'Fuerza de Contraseña: mín. 4 caracteres');

          var meter = document.createElement('div');
          meter.className = 'ark-pwd-meter';
          meter.innerHTML = '<div class="ark-meter-bar"><div class="ark-meter-fill"></div></div><div class="ark-meter-label"><span class="ark-meter-text">' + lblPrompt + '</span></div><div class="ark-meter-rules"><span class="rule-len">' + lblRule + '</span></div>';

          var fieldContainer = input.closest('.cbi-value-field') || input.parentElement;
          if (fieldContainer) {
            fieldContainer.appendChild(meter);
          }

          var fill = meter.querySelector('.ark-meter-fill');
          var text = meter.querySelector('.ark-meter-text');
          var rLen = meter.querySelector('.rule-len');

          input.addEventListener('input', function() {
            var val = input.value;
            if (!val) {
              fill.style.width = '0%';
              fill.className = 'ark-meter-fill';
              text.textContent = lblPrompt;
              rLen.classList.remove('ok');
              input.setCustomValidity('');
              return;
            }

            if (val.length < 4) {
              fill.style.width = '25%';
              fill.className = 'ark-meter-fill weak';
              text.textContent = T('Muito curta (mínimo 4 caracteres)', 'Too short (min. 4 characters)', 'Muy corta (mín. 4 caracteres)');
              rLen.classList.remove('ok');
              input.setCustomValidity(T('A senha deve ter no mínimo 4 caracteres.', 'Password must have at least 4 characters.', 'La contraseña debe tener al menos 4 caracteres.'));
            } else {
              rLen.classList.add('ok');
              input.setCustomValidity('');
              if (val.length < 6) {
                fill.style.width = '50%';
                fill.className = 'ark-meter-fill medium';
                text.textContent = T('Senha válida (mínimo atingido)', 'Password OK (minimum met)', 'Contraseña válida (mínimo cumplido)');
              } else if (val.length < 8) {
                fill.style.width = '75%';
                fill.className = 'ark-meter-fill good';
                text.textContent = T('Força: Boa', 'Strength: Good', 'Fuerza: Buena');
              } else {
                fill.style.width = '100%';
                fill.className = 'ark-meter-fill strong';
                text.textContent = T('Força: Forte 🛡️', 'Strength: Strong 🛡️', 'Fuerza: Fuerte 🛡️');
              }
            }
          });
        }
      });
    },

    enhanceTablesAndLogs: function() {
      // 1. Long Tables (Both <table> and <div class="table">)
      var tables = document.querySelectorAll('table.cbi-section-table, table.table, div.table');
      tables.forEach(function(tbl) {
        if (tbl.getAttribute('data-ark-filtered') === 'true') return;
        if (tbl.closest('.ark-guide-box, #ark-overview-dashboard, .ark-action-card, .ark-admin-card, [data-chain], [data-table], #ark-iptables-bar') || location.pathname.indexOf('/status/iptables') !== -1) return;

        var rows = tbl.querySelectorAll('tbody > tr, div.tr:not(.table-titles)');
        if (rows.length < 6) return;

        // Skip key-value tables with 2 or fewer columns (e.g. Memory, System info)
        var firstRow = rows[0];
        if (firstRow) {
          var cells = firstRow.querySelectorAll('td, th, .td, .th');
          if (cells.length <= 2) return;
        }

        tbl.setAttribute('data-ark-filtered', 'true');

        var itemsLbl = T(' itens', ' items', ' elementos');
        var ofLbl = T(' de ', ' of ', ' de ');
        var filterBar = document.createElement('div');
        filterBar.className = 'ark-table-search-bar';
        filterBar.innerHTML = '<span class="ark-search-icon">🔍</span><input type="text" class="ark-search-input" placeholder="' + T('Filtrar lista...', 'Filter list...', 'Filtrar lista...') + '" /><span class="ark-search-count">' + rows.length + itemsLbl + '</span>';

        tbl.parentNode.insertBefore(filterBar, tbl);

        var searchInput = filterBar.querySelector('.ark-search-input');
        var searchCount = filterBar.querySelector('.ark-search-count');

        searchInput.addEventListener('input', function() {
          var query = searchInput.value.toLowerCase().trim();
          var visible = 0;
          rows.forEach(function(row) {
            var txt = row.textContent.toLowerCase();
            if (!query || txt.indexOf(query) !== -1) {
              row.style.display = '';
              visible++;
            } else {
              row.style.display = 'none';
            }
          });
          if (visible === 0 && query) {
            searchCount.textContent = T('Nenhum resultado', 'No results', 'Sin resultados');
            searchCount.style.color = '#f87171';
          } else {
            searchCount.style.color = '';
            searchCount.textContent = query ? (visible + ofLbl + rows.length + itemsLbl) : (rows.length + itemsLbl);
          }
        });
      });

      // 2. Preformatted Logs (Syslog & Dmesg — excludes SPA modal pre blocks)
      var logEl = document.querySelector('#syslog, #dmesg, textarea[name="syslog"], pre.log');
      if (logEl && !logEl.getAttribute('data-ark-enhanced')) {
        var rawContent = logEl.value !== undefined ? logEl.value : logEl.textContent;
        if (rawContent && rawContent.length > 200) {
          logEl.setAttribute('data-ark-enhanced', 'true');

          var copyLbl = T('📋 Copiar Log', '📋 Copy Log', '📋 Copiar Registro');
          var dlLbl = T('📥 Baixar (.txt)', '📥 Download (.txt)', '📥 Descargar (.txt)');
          var linesLbl = T(' linhas', ' lines', ' líneas');
          var logOfLbl = T(' de ', ' of ', ' de ');
          var copyErrLbl = T('❌ Erro ao copiar', '❌ Copy failed', '❌ Error al copiar');

          var logActions = document.createElement('div');
          logActions.className = 'ark-log-header-bar';
          logActions.style.cssText = 'display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:12px;';

          logActions.innerHTML = '<div class="ark-table-search-bar" style="margin-bottom:0;flex:1;min-width:260px;"><span class="ark-search-icon">🔍</span><input type="text" class="ark-search-input ark-log-filter" placeholder="' + T('Filtrar log em tempo real...', 'Filter log in real time...', 'Filtrar registro en tiempo real...') + '" /><span class="ark-search-count ark-log-counter"></span></div><div class="ark-log-btn-group" style="display:flex;gap:8px;"><button type="button" class="cbi-button cbi-button-neutral ark-copy-log-btn" style="display:inline-flex;align-items:center;gap:6px;">' + copyLbl + '</button><button type="button" class="cbi-button cbi-button-action ark-download-log-btn" style="display:inline-flex;align-items:center;gap:6px;">' + dlLbl + '</button></div>';

          logEl.parentNode.insertBefore(logActions, logEl);

          var rawLogLines = rawContent.split('\n');
          var logInput = logActions.querySelector('.ark-log-filter');
          var logCounter = logActions.querySelector('.ark-log-counter');
          var copyBtn = logActions.querySelector('.ark-copy-log-btn');
          var dlBtn = logActions.querySelector('.ark-download-log-btn');

          if (logCounter) logCounter.textContent = rawLogLines.length + linesLbl;

          function setLogText(text) {
            if (logEl.value !== undefined) {
              logEl.value = text;
            } else {
              logEl.textContent = text;
            }
          }

          function getLogText() {
            return logEl.value !== undefined ? logEl.value : logEl.textContent;
          }

          logInput.addEventListener('input', function() {
            var q = logInput.value.toLowerCase().trim();
            if (!q) {
              setLogText(rawLogLines.join('\n'));
              if (logCounter) logCounter.textContent = rawLogLines.length + linesLbl;
            } else {
              var filtered = rawLogLines.filter(function(line) {
                return line.toLowerCase().indexOf(q) !== -1;
              });
              setLogText(filtered.join('\n'));
              if (logCounter) logCounter.textContent = filtered.length + logOfLbl + rawLogLines.length;
            }
          });

          // Universal Copy with HTTP fallback
          copyBtn.addEventListener('click', function() {
            var textToCopy = getLogText();
            var success = false;

            if (navigator.clipboard && window.isSecureContext) {
              navigator.clipboard.writeText(textToCopy).then(function() {
                showCopiedFeedback();
              }).catch(function() {
                fallbackCopy();
              });
            } else {
              fallbackCopy();
            }

            function fallbackCopy() {
              try {
                var ta = document.createElement('textarea');
                ta.value = textToCopy;
                ta.style.position = 'fixed';
                ta.style.left = '-9999px';
                ta.style.top = '0';
                ta.style.opacity = '0';
                document.body.appendChild(ta);
                ta.focus();
                ta.select();
                success = document.execCommand('copy');
                document.body.removeChild(ta);
                if (success) {
                  showCopiedFeedback();
                } else {
                  copyBtn.textContent = copyErrLbl;
                  setTimeout(function() { copyBtn.textContent = copyLbl; }, 2500);
                }
              } catch (err) {
                copyBtn.textContent = copyErrLbl;
                setTimeout(function() { copyBtn.textContent = copyLbl; }, 2500);
              }
            }

            function showCopiedFeedback() {
              copyBtn.textContent = T('✅ Copiado!', '✅ Copied!', '✅ ¡Copiado!');
              copyBtn.style.background = '#10b981';
              copyBtn.style.color = '#fff';
              setTimeout(function() {
                copyBtn.textContent = copyLbl;
                copyBtn.style.background = '';
                copyBtn.style.color = '';
              }, 2000);
            }
          });

          // Download as .txt file
          dlBtn.addEventListener('click', function() {
            var textToSave = getLogText();
            var logType = location.pathname.indexOf('dmesg') !== -1 ? 'dmesg' : 'syslog';
            var now = new Date();
            var y = now.getFullYear();
            var m = String(now.getMonth() + 1).padStart(2, '0');
            var d = String(now.getDate()).padStart(2, '0');
            var hh = String(now.getHours()).padStart(2, '0');
            var mm = String(now.getMinutes()).padStart(2, '0');
            var filename = 'ark-router-' + logType + '-' + y + '-' + m + '-' + d + '_' + hh + 'h' + mm + '.txt';

            var blob = new Blob([textToSave], { type: 'text/plain;charset=utf-8' });
            var url = URL.createObjectURL(blob);
            var a = document.createElement('a');
            a.href = url;
            a.download = filename;
            document.body.appendChild(a);
            a.click();
            document.body.removeChild(a);
            URL.revokeObjectURL(url);

            dlBtn.textContent = T('✅ Baixando...', '✅ Downloading...', '✅ Descargando...');
            setTimeout(function() {
              dlBtn.textContent = dlLbl;
            }, 2000);
          });
        }
      }
    },

    enhanceSafetyModals: function() {
      var self = this;

      function mkNode(tag, text, styleText) {
        var el = document.createElement(tag);
        if (text != null) el.textContent = String(text);
        if (styleText) el.style.cssText = styleText;
        return el;
      }

      // 1. Reboot Page
      if (location.pathname.indexOf('/system/reboot') !== -1) {
        var rebootBtns = document.querySelectorAll('button.cbi-button, input[type="submit"], button[type="submit"]');
        rebootBtns.forEach(function(btn) {
          if (btn.closest('#ark-safety-modal')) return;
          if (btn.getAttribute('data-ark-safe') === 'true') return;
          btn.setAttribute('data-ark-safe', 'true');

          btn.addEventListener('click', function(e) {
            if (btn.getAttribute('data-confirmed') === 'true') return;
            e.preventDefault();
            e.stopPropagation();
            e.stopImmediatePropagation();

            self.showSafetyDialog({
              title: T('Confirmar Reinicialização', 'Confirm System Reboot', 'Confirmar Reinicio'),
              icon: '🔄',
              type: 'warning',
              message: [
                T('Deseja reiniciar o roteador ARK?', 'Reboot the ARK router now?', '¿Desea reiniciar el router ARK?'),
                document.createElement('br'),
                document.createElement('br'),
                '• ' + T('Conexões Wi-Fi e cabeadas cairão temporariamente.', 'Wi-Fi and wired connections will drop briefly.', 'Las conexiones Wi-Fi y por cable se interrumpirán brevemente.'),
                document.createElement('br'),
                '• ⏱️ ',
                mkNode('em', T('Retorno estimado: 60–75s.', 'Estimated return: 60–75s.', 'Retorno estimado: 60–75s.'))
              ],
              confirmText: T('Reiniciar Agora', 'Reboot Now', 'Reiniciar Ahora'),
              onConfirm: function() {
                btn.setAttribute('data-confirmed', 'true');
                self.showCountdownScreen(
                  T('Reiniciando o Roteador...', 'Rebooting Router...', 'Reiniciando el Router...'),
                  75,
                  T('Aguarde o reinício dos serviços. O painel recarregará automaticamente.', 'Please wait while services restart. The dashboard will reload automatically.', 'Espere mientras se reinician los servicios. El panel se recargará automáticamente.')
                );
                btn.click();
              }
            });
          }, true);
        });
      }

      // 2. Flash / Factory Reset Page
      if (location.pathname.indexOf('/system/flash') !== -1) {
        var resetBtns = document.querySelectorAll('button.cbi-button-negative, input[name*="reset"], button[name*="reset"]');
        resetBtns.forEach(function(btn) {
          if (btn.closest('#ark-safety-modal')) return;
          if (btn.getAttribute('data-ark-safe') === 'true') return;
          btn.setAttribute('data-ark-safe', 'true');

          btn.addEventListener('click', function(e) {
            if (btn.getAttribute('data-confirmed') === 'true') return;
            e.preventDefault();
            e.stopPropagation();
            e.stopImmediatePropagation();

            self.showSafetyDialog({
              title: T('Restaurar Padrões de Fábrica?', 'Perform Factory Reset?', '¿Restablecer de Fábrica?'),
              icon: '⚠️',
              type: 'danger',
              message: [
                mkNode('strong', T('AÇÃO IRREVERSÍVEL!', 'IRREVERSIBLE ACTION!', '¡ACCIÓN IRREVERSIBLE!'), 'color:#ef4444;'),
                document.createElement('br'),
                document.createElement('br'),
                T('Todas as senhas, redes Wi-Fi e regras serão apagadas.', 'All passwords, Wi-Fi networks, and rules will be erased.', 'Se borrarán todas las contraseñas, redes Wi-Fi y reglas.'),
                document.createElement('br'),
                '• ' + T('IP padrão: 192.168.1.1 ou 192.168.12.1.', 'Default IP: 192.168.1.1 or 192.168.12.1.', 'IP predeterminada: 192.168.1.1 o 192.168.12.1.'),
                document.createElement('br'),
                '• ⏱️ ',
                mkNode('em', T('Tempo estimado: ~2 min.', 'Estimated time: ~2 min.', 'Tiempo estimado: ~2 min.'))
              ],
              confirmText: T('Apagar Tudo e Restaurar', 'Erase All & Reset', 'Borrar Todo y Restablecer'),
              onConfirm: function() {
                btn.setAttribute('data-confirmed', 'true');
                self.showCountdownScreen(
                  T('Restaurando Padrões de Fábrica...', 'Restoring Factory Defaults...', 'Restableciendo de Fábrica...'),
                  120,
                  T('Não desligue da tomada durante a gravação!', 'Do not unplug power during reset!', '¡No desconecte la energía durante el proceso!')
                );
                btn.click();
              }
            });
          }, true);
        });
      }

      // 3. Destructive Deletion & Removal Buttons Across All CBI Forms (e.g. uHTTPd, Interfaces, Firewall)
      var deleteBtns = document.querySelectorAll(
        '.cbi-section-remove input, .cbi-section-remove button, ' + 'input.cbi-button-remove, button.cbi-button-remove, ' + 'input[name^="cbi.rts."], button[name^="cbi.rts."], ' + 'input[name*="remove_conf"], input[name*="remove_old"]'
      );
      deleteBtns.forEach(function(btn) {
        if (btn.closest('#ark-safety-modal')) return;
        if (btn.getAttribute('data-ark-safe') === 'true') return;
        if (btn.closest('#ark-flash-grid')) return;
        btn.setAttribute('data-ark-safe', 'true');

        btn.addEventListener('click', function(e) {
          if (btn.getAttribute('data-confirmed') === 'true') {
            btn.removeAttribute('data-confirmed');
            return;
          }
          e.preventDefault();
          e.stopPropagation();
          e.stopImmediatePropagation();

          var actionName = btn.value || btn.textContent || T('este item', 'this item', 'este elemento');
          var sec = btn.closest('.cbi-section') || btn.closest('.cbi-value');
          var secTitle = sec ? (sec.querySelector('h3, legend, .cbi-value-title') ? sec.querySelector('h3, legend, .cbi-value-title').textContent.trim() : '') : '';

          var isUhttpdMain = (btn.name && btn.name.indexOf('uhttpd.main') !== -1) ||
                             (location.pathname.indexOf('uhttpd') !== -1 && (secTitle === 'MAIN' || (btn.name && btn.name.indexOf('main') !== -1)));

          var msgNodes = [
            T('Confirmar remoção?', 'Confirm deletion?', '¿Confirmar eliminación?'),
            document.createElement('br'),
            document.createElement('br'),
            T('Ação: ', 'Action: ', 'Acción: '),
            mkNode('strong', actionName)
          ];
          if (secTitle) {
            msgNodes.push(document.createElement('br'));
            msgNodes.push(T('Seção: ', 'Section: ', 'Sección: '));
            msgNodes.push(mkNode('strong', secTitle));
          }
          if (isUhttpdMain) {
            msgNodes.push(document.createElement('br'));
            msgNodes.push(document.createElement('br'));
            msgNodes.push(mkNode('span', T('⚠️ ALERTA:', '⚠️ CRITICAL:', '⚠️ ALERTA:'), 'color:#ef4444;font-weight:700;'));
            msgNodes.push(' ' + T('A instância ', 'The ', 'La instancia '));
            msgNodes.push(mkNode('strong', 'main'));
            msgNodes.push(T(' do uHTTPd mantém este painel web. Apagá-la e salvar removerá o acesso web!', ' uHTTPd instance powers this web UI. Deleting and saving it will lock out web access!', ' de uHTTPd mantiene este panel web. ¡Eliminarla y guardar bloqueará el acceso web!'));
          }
          msgNodes.push(document.createElement('br'));
          msgNodes.push(document.createElement('br'));
          var tipEm = document.createElement('em');
          tipEm.appendChild(document.createTextNode(T('Dica: use ', 'Tip: click ', 'Consejo: use ')));
          tipEm.appendChild(mkNode('strong', T('Desfazer Alterações', 'Reset', 'Deshacer Cambios')));
          tipEm.appendChild(document.createTextNode(T(' antes de salvar para reverter.', ' before saving to undo.', ' antes de guardar para revertir.')));
          msgNodes.push(tipEm);

          self.showSafetyDialog({
            title: isUhttpdMain
              ? T('⚠️ Excluir Instância Crítica', '⚠️ Delete Critical Instance', '⚠️ Eliminar Instancia Crítica')
              : T('Confirmar Exclusão', 'Confirm Deletion', 'Confirmar Eliminación'),
            icon: '🗑️',
            type: 'danger',
            message: msgNodes,
            confirmText: T('Sim, Apagar', 'Yes, Delete', 'Sí, Eliminar'),
            onConfirm: function() {
              btn.setAttribute('data-confirmed', 'true');
              btn.click();
            }
          });
        }, true);
      });
    },

    showSafetyDialog: function(opts) {
      opts = opts || {};
      var existing = document.getElementById('ark-safety-modal');
      if (existing) {
        if (typeof existing._arkClose === 'function') existing._arkClose();
        else existing.remove();
      }

      var safeType = /^(danger|warning|info|success)$/.test(String(opts.type || '')) ? String(opts.type) : 'warning';
      var overlay = document.createElement('div');
      overlay.id = 'ark-safety-modal';
      overlay.className = 'ark-modal-backdrop';

      var box = document.createElement('div');
      box.className = 'ark-modal-box ' + safeType;

      var header = document.createElement('div');
      header.className = 'ark-modal-header';
      var iconSpan = document.createElement('span');
      iconSpan.className = 'ark-modal-icon';
      iconSpan.textContent = String(opts.icon || '⚠️');
      var h3 = document.createElement('h3');
      h3.textContent = String(opts.title == null ? '' : opts.title);
      header.appendChild(iconSpan);
      header.appendChild(h3);

      var body = document.createElement('div');
      body.className = 'ark-modal-body';
      if (opts.message instanceof Node) {
        body.appendChild(opts.message);
      } else if (Array.isArray(opts.message)) {
        opts.message.forEach(function(part) {
          if (part instanceof Node) body.appendChild(part);
          else if (part != null) body.appendChild(document.createTextNode(String(part)));
        });
      } else {
        body.textContent = String(opts.message == null ? '' : opts.message);
      }

      var actions = document.createElement('div');
      actions.className = 'ark-modal-actions';

      var cancelBtn = document.createElement('button');
      cancelBtn.type = 'button';
      cancelBtn.className = 'cbi-button cbi-button-neutral ark-modal-cancel';
      cancelBtn.textContent = T('Cancelar', 'Cancel', 'Cancelar');

      var confirmBtn = document.createElement('button');
      confirmBtn.type = 'button';
      confirmBtn.className = 'cbi-button cbi-button-negative ark-modal-confirm';
      confirmBtn.textContent = String(opts.confirmText || T('Confirmar', 'Confirm', 'Confirmar'));

      actions.appendChild(cancelBtn);
      actions.appendChild(confirmBtn);
      box.appendChild(header);
      box.appendChild(body);
      box.appendChild(actions);
      overlay.appendChild(box);
      document.body.appendChild(overlay);

      var escHandler = null;
      var closeModal = function() {
        if (escHandler) document.removeEventListener('keydown', escHandler);
        if (overlay && overlay.parentNode) overlay.parentNode.removeChild(overlay);
      };
      overlay._arkClose = closeModal;

      cancelBtn.addEventListener('click', function() {
        closeModal();
      });

      confirmBtn.addEventListener('click', function() {
        closeModal();
        if (typeof opts.onConfirm === 'function') opts.onConfirm();
      });

      escHandler = function(e) {
        if (e.key === 'Escape') {
          closeModal();
        }
      };
      document.addEventListener('keydown', escHandler);
    },

    showCountdownScreen: function(title, seconds, note) {
      var totalSec = Math.max(1, parseInt(seconds, 10) || 60);
      var scr = document.createElement('div');
      scr.className = 'ark-fullscreen-overlay';

      var card = document.createElement('div');
      card.className = 'ark-countdown-card';

      var ring = document.createElement('div');
      ring.className = 'ark-spinner-ring';

      var h2 = document.createElement('h2');
      h2.textContent = String(title == null ? '' : title);

      var timerVal = document.createElement('div');
      timerVal.className = 'ark-countdown-num';
      timerVal.id = 'ark-timer-val';
      timerVal.textContent = totalSec + 's';

      var progress = document.createElement('div');
      progress.className = 'ark-countdown-progress';
      var timerBar = document.createElement('div');
      timerBar.className = 'ark-progress-bar';
      timerBar.id = 'ark-timer-bar';
      progress.appendChild(timerBar);

      var noteEl = document.createElement('p');
      noteEl.className = 'ark-countdown-note';
      noteEl.textContent = String(note == null ? '' : note);

      card.appendChild(ring);
      card.appendChild(h2);
      card.appendChild(timerVal);
      card.appendChild(progress);
      card.appendChild(noteEl);
      scr.appendChild(card);
      document.body.appendChild(scr);

      var remaining = totalSec;
      var interval = setInterval(function() {
        remaining--;
        if (timerVal) timerVal.textContent = remaining + 's';
        if (timerBar) timerBar.style.width = ((totalSec - remaining) / totalSec * 100) + '%';

        if (remaining <= 0) {
          clearInterval(interval);
          location.reload();
        }
      }, 1000);
    },

    enhanceInterfaceBadges: function() {
      var badges = document.querySelectorAll('.ifacebadge');
      badges.forEach(function(badge) {
        if (badge.classList.contains('ark-styled')) return;
        badge.classList.add('ark-styled');
        var text = badge.textContent.trim();
        var icon = '🌐';
        if (text.toLowerCase().indexOf('lan') !== -1) icon = '🏠';
        else if (text.toLowerCase().indexOf('wan') !== -1) icon = '⚡';
        else if (text.toLowerCase().indexOf('wlan') !== -1 || text.toLowerCase().indexOf('radio') !== -1) icon = '📡';

        var span = document.createElement('span');
        span.className = 'ark-iface-icon';
        span.textContent = icon + ' ';
        badge.prepend(span);
      });
    },

    applyPageTransforms: function() {
      if (document.body.classList.contains('ark-login-page') || document.querySelector('input[name="luci_password"]')) return;
      var path = location.pathname;
      if (path.indexOf('/status/overview') !== -1) {
        this.transformStatusOverview();
      } else if (path.indexOf('/system/flash') !== -1) {
        this.transformSystemFlash();
      } else if (path.indexOf('/system/reboot') !== -1) {
        this.transformSystemReboot();
      } else if (path.indexOf('/network/diagnostics') !== -1) {
        this.transformNetworkDiagnostics();
      } else if (path.indexOf('/network/wireless') !== -1) {
        this.transformNetworkWireless();
      } else if (path.indexOf('/network/routes') !== -1) {
        this.transformNetworkRoutes();
      } else if (path.indexOf('/network/network') !== -1) {
        this.transformNetworkInterfaces();
      } else if (path.indexOf('/system/admin') !== -1) {
        this.transformSystemAdmin();
      } else if (path.indexOf('/status/iptables') !== -1) {
        this.transformStatusIptables();
      } else if (path.indexOf('/status/processes') !== -1) {
        this.transformStatusProcesses();
        if (!document.querySelector('.ark-proc-btn') && !this._procPoll) {
          var self = this;
          this._procPoll = setInterval(function() {
            if (document.querySelector('.ark-proc-btn')) {
              clearInterval(self._procPoll);
              self._procPoll = null;
            } else {
              self.transformStatusProcesses();
            }
          }, 300);
          setTimeout(function() { if (self._procPoll) { clearInterval(self._procPoll); self._procPoll = null; } }, 8000);
        }
      } else if (path.indexOf('/status/realtime') !== -1) {
        this.transformStatusRealtime(); } else if (path.indexOf("/status/channel_analysis") !== -1) { this.transformChannelAnalysis();
      } else if (path.indexOf('/system/leds') !== -1) {
        this.transformSystemLeds();
      } else if (path.indexOf('/nlbw/display') !== -1) {
        this.enhanceNetlinkCharts();
      }
      this.hideRedundantOverviewSections();
    },

    enhanceNetlinkCharts: function() {
      if (location.pathname.indexOf('/nlbw/display') === -1) return;

      var cyberpunkPalette = [
        '#38bdf8', '#818cf8', '#34d399', '#fbbf24', 
        '#f472b6', '#a78bfa', '#2dd4bf', '#fb923c',
        '#60a5fa', '#c084fc', '#4ade80', '#e879f9'
      ];

      var hookChart = function() {
        if (window.Chart && window.Chart.prototype && !window.Chart.prototype._arkHooked) {
          window.Chart.prototype._arkHooked = true;
          var origDoughnut = window.Chart.prototype.Doughnut;
          window.Chart.prototype.Doughnut = function(data, opts) {
            opts = opts || {};
            opts.segmentStrokeColor = '#111c35';
            opts.segmentStrokeWidth = 2;
            opts.percentageInnerCutout = 45;
            if (Array.isArray(data)) {
              data.forEach(function(seg, i) {
                if (seg.color === '#cccccc' || (data.length === 1 && seg.value === 1)) {
                  seg.color = '#223455';
                } else {
                  seg.color = cyberpunkPalette[i % cyberpunkPalette.length];
                }
              });
            }
            return origDoughnut.call(this, data, opts);
          };

          if (window.Chart.defaults && window.Chart.defaults.global) {
            window.Chart.defaults.global.tooltipFillColor = 'rgba(15, 23, 42, 0.94)';
            window.Chart.defaults.global.tooltipFontFamily = 'system-ui, -apple-system, sans-serif';
            window.Chart.defaults.global.tooltipFontSize = 11;
            window.Chart.defaults.global.tooltipCornerRadius = 6;
          }
        }
      };

      hookChart();
      if (!window.Chart) {
        var checkInterval = setInterval(function() {
          if (window.Chart) {
            hookChart();
            clearInterval(checkInterval);
          }
        }, 100);
        setTimeout(function() { clearInterval(checkInterval); }, 5000);
      }
    },

    transformStatusRealtime: function() {
      var svgs = document.querySelectorAll('svg');
      svgs.forEach(function(svg) {
        var parent = svg.parentElement;
        if (parent) {
          parent.classList.add('ark-realtime-chart-card');
          parent.style.background = 'var(--ark-surface-1, #111c35)';
          parent.style.borderColor = 'var(--ark-border, #223455)';
          parent.style.borderRadius = 'var(--ark-radius, 10px)';
          parent.style.boxShadow = '0 4px 20px rgba(0, 0, 0, 0.4)';
          parent.style.overflow = 'hidden';
        }
        var lines = svg.querySelectorAll('line');
        lines.forEach(function(l) {
          l.style.stroke = 'rgba(255, 255, 255, 0.08)';
        });
        var texts = svg.querySelectorAll('text');
        texts.forEach(function(t) {
          t.style.fill = '#94a3b8';
        });
      });
    },

    transformChannelAnalysis: function() {
      if (window.location.pathname.indexOf('channel_analysis') === -1) return;
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;
      // Aguardar o LuCI terminar de renderizar o grafico antes de anexar nosso radar
      if (!view.querySelector('.cbi-title-section, .table, #channel_graph')) return;
      if (document.getElementById('ark-smart-survey')) return;

      var container = document.createElement('div');
      container.id = 'ark-smart-survey';
      container.className = 'cbi-section';
      container.style.marginTop = '24px';
      container.innerHTML = '<h3 style="margin-top:0;">' + T('Radar Inteligente (Ocupação do Espectro)', 'Smart Radar (Spectrum Occupancy)', 'Radar Inteligente (Ocupación del Espectro)') + '</h3><div class="cbi-section-descr" style="margin-bottom:15px;color:var(--ark-text-muted,#94a3b8);font-size:12px;line-height:1.5;">' + T(
        'O radar de hardware mede ruído e ocupação real do ar (Airtime) por canal sem desconectar clientes.',
        'Hardware radar measures real-time channel noise and airtime congestion without disconnecting clients.',
        'El radar de hardware mide el ruido y la ocupación real del aire (Airtime) por canal sin desconectar clientes.'
      ) + '</div><div id="ark-survey-bars" style="display:flex;flex-wrap:wrap;gap:16px;">' + T('Carregando espectro...', 'Loading spectrum...', 'Cargando espectro...') + '</div>';
      
      view.appendChild(container);

      function getChannelMeta(mhz, is24) {
        var ch = mhz === 2484 ? 14 : (mhz === 5935 ? 2 : (mhz >= 5955 ? Math.round((mhz - 5950) / 5) : (mhz >= 5000 ? Math.round((mhz - 5000) / 5) : Math.round((mhz - 2407) / 5))));
        if (mhz === 2412 || mhz === 2437 || mhz === 2462) return { ch: ch, badge: T('Recomendado / Sem sobreposição', 'Recommended / Non-overlapping', 'Recomendado / Sin solapamiento'), type: 'gold' };
        if (mhz >= 2417 && mhz <= 2432) return { ch: ch, badge: T('Sobreposição canais 1 e 6', 'Overlaps ch 1 & 6', 'Solapa canales 1 y 6'), type: 'warn' };
        if (mhz >= 2442 && mhz <= 2457) return { ch: ch, badge: T('Sobreposição canais 6 e 11', 'Overlaps ch 6 & 11', 'Solapa canales 6 y 11'), type: 'warn' };
        if (mhz === 2467 || mhz === 2472 || mhz === 2484) return { ch: ch, badge: T('Restrito', 'Restricted', 'Restringido'), type: 'info' };
        if (mhz === 5180) return { ch: 36, badge: T('Recomendado / Âncora 160 MHz / Sem DFS', 'Recommended / 160 MHz Anchor / Non-DFS', 'Recomendado / Ancla 160 MHz / Sin DFS'), type: 'gold' };
        if (mhz >= 5200 && mhz <= 5240) return { ch: ch, badge: T('Seguro / 160 MHz', 'Safe / 160 MHz', 'Seguro / 160 MHz'), type: 'good' };
        if (mhz === 5260) return { ch: 52, badge: T('DFS Bloco 2A / 160 MHz', 'DFS Block 2A / 160 MHz', 'DFS Bloque 2A / 160 MHz'), type: 'dfs' };
        if (mhz >= 5280 && mhz <= 5320) return { ch: ch, badge: T('DFS Bloco 2A', 'DFS Block 2A', 'DFS Bloque 2A'), type: 'dfs' };
        if (mhz >= 5500 && mhz <= 5580) return { ch: ch, badge: T('DFS Limpo', 'DFS Clean', 'DFS Limpio'), type: 'dfs' };
        if (mhz >= 5600 && mhz <= 5640) return { ch: ch, badge: T('⚠️ Radar TDWR / Espera 10m', '⚠️ TDWR Radar / 10m wait', '⚠️ Radar TDWR / Espera 10m'), type: 'danger' };
        if (mhz >= 5660 && mhz <= 5720) return { ch: ch, badge: T('DFS Limpo / Máx 80 MHz', 'DFS Clean / Max 80 MHz', 'DFS Limpio / Máx 80 MHz'), type: 'dfs' };
        if (mhz === 5745) return { ch: 149, badge: T('Recomendado / Alta Potência / Sem DFS', 'Recommended / High Power / Non-DFS', 'Recomendado / Alta Potencia / Sin DFS'), type: 'gold' };
        if (mhz >= 5765 && mhz <= 5805) return { ch: ch, badge: T('Alta Potência / Sem DFS', 'High Power / Non-DFS', 'Alta Potencia / Sin DFS'), type: 'good' };
        if (mhz === 5825) return { ch: 165, badge: T('Alta Potência / 20 MHz', 'High Power / 20 MHz', 'Alta Potencia / 20 MHz'), type: 'good' };
        return { ch: ch, badge: mhz + ' MHz', type: 'info' };
      }

      if (typeof L !== 'undefined' && L.require) {
        L.require('network').then(function(net) {
          net.getWifiDevices().then(function(devs) {
            var fnSurvey = L.rpc.declare({
              object: 'iwinfo',
              method: 'survey',
              params: ['device'],
              expect: { 'results': [] }
            });

            var devPromises = devs.map(function(d) {
              return d.getWifiNetworks().then(function(nets) {
                var ifname = (nets && nets.length > 0) ? nets[0].getIfname() : null;
                if (!ifname) return null;
                return fnSurvey(ifname).then(function(results) {
                  return {
                    radio: d.getName(),
                    ifname: ifname,
                    results: results || []
                  };
                });
              });
            });

            Promise.all(devPromises).then(function(allData) {
              var validData = allData.filter(function(x) { return x && x.results && x.results.length > 0; });
              if (validData.length === 0) {
                document.getElementById('ark-survey-bars').innerHTML = '<div style="color:var(--ark-text-muted);">' + T('Nenhum dado espectral suportado pelo driver.', 'No spectral survey data supported by the driver.', 'El controlador no proporciona datos espectrales.') + '</div>';
                return;
              }

              var badgeStyles = {
                gold: 'background:rgba(245,158,11,0.15); color:#fbbf24; border:1px solid rgba(245,158,11,0.3);',
                good: 'background:rgba(56,189,248,0.15); color:#38bdf8; border:1px solid rgba(56,189,248,0.3);',
                dfs: 'background:rgba(168,85,247,0.15); color:#c084fc; border:1px solid rgba(168,85,247,0.3);',
                danger: 'background:rgba(239,68,68,0.18); color:#f87171; border:1px solid rgba(239,68,68,0.35); font-weight:600;',
                warn: 'background:rgba(249,115,22,0.12); color:#fb923c; border:1px solid rgba(249,115,22,0.25);',
                info: 'background:rgba(148,163,184,0.15); color:#94a3b8; border:1px solid rgba(148,163,184,0.25);'
              };

              var out = '';
              validData.forEach(function(radioData) {
                var firstMhz = (radioData.results && radioData.results[0] && Number(radioData.results[0].mhz)) || 0;
                var is24 = firstMhz > 0 ? (firstMhz < 3000) : (radioData.radio === 'radio0');
                var bandLabel = (firstMhz >= 5925) ? '6 GHz' : (is24 ? '2.4 GHz' : '5 GHz');
                var title = escHtml(radioData.radio.toUpperCase() + ' (' + bandLabel + ' - ' + radioData.ifname + ')');
                out += '<div style="flex:1; min-width:280px; max-width:100%; box-sizing:border-box; background:var(--ark-bg-panel, #1b1e2b); padding:16px; border-radius:8px; border:1px solid var(--ark-border, #2d3142);">';
                out += '<h4 style="margin-top:0; margin-bottom:14px; color:var(--ark-blue, #38bdf8); font-size:14px; font-weight:600;">' + title + '</h4>';
                
                var list = radioData.results.slice().sort(function(a, b) { return a.mhz - b.mhz; });
                
                list.forEach(function(ch) {
                  if (!ch.active_time || ch.active_time === 0) return;
                  var pct = (ch.busy_time / ch.active_time) * 100;
                  if (isNaN(pct)) pct = 0;
                  if (pct > 100) pct = 100;
                  
                  var meta = getChannelMeta(ch.mhz, is24);

                  var color = pct < 20 ? '#10b981' : (pct < 60 ? '#f59e0b' : '#ef4444');
                  var statusLabel = pct < 20 ? T('Excelente', 'Excellent', 'Excelente') : (pct < 60 ? T('Moderado', 'Moderate', 'Moderado') : T('Congestionado', 'Congested', 'Congestionado'));
                  var bStyle = badgeStyles[meta.type] || badgeStyles.info;
                  
                  out += '<div style="margin-bottom:12px;">';
                  out += '<div style="display:flex; justify-content:space-between; align-items:flex-start; font-size:12px; margin-bottom:4px; gap:8px;">';
                  out += '<div style="display:flex; align-items:center; gap:6px; flex-wrap:wrap; flex:1; min-width:0;">';
                  out += '<span style="font-weight:700; color:#fff; white-space:nowrap;">' + T('Canal ', 'Channel ', 'Canal ') + meta.ch + '</span>';
                  out += '<span style="font-size:11px; color:#94a3b8; white-space:nowrap;">(' + ch.mhz + ' MHz)</span>';
                  out += '<span style="font-size:10px; padding:2px 6px; border-radius:4px; ' + bStyle + '; word-break:break-word;">' + meta.badge + '</span>';
                  out += '</div>';
                  out += '<div style="text-align:right; white-space:nowrap; flex-shrink:0;">';
                  out += '<span style="color:' + color + '; font-weight:700;">' + pct.toFixed(1) + '%</span>';
                  out += '<span style="font-size:10.5px; color:#94a3b8; margin-left:4px;">(' + statusLabel + ')</span>';
                  out += '</div>';
                  out += '</div>';
                  out += '<div style="width:100%; background:rgba(255,255,255,0.06); border-radius:4px; height:8px; overflow:hidden;">';
                  out += '<div style="width:' + Math.max(pct, 2) + '%; background:' + color + '; height:100%; border-radius:4px; transition: width 0.4s ease;"></div>';
                  out += '</div></div>';
                });

                out += '</div>';
              });

              document.getElementById('ark-survey-bars').innerHTML = out;
            }).catch(function(err) {
              document.getElementById('ark-survey-bars').innerHTML = '<div style="color:var(--ark-red, #ef4444);">' + T('Erro ao ler dados de canais: ', 'Failed to read channel data: ', 'Error al leer datos de canales: ') + escHtml(err) + '</div>';
            });
          });
        }).catch(function(err) {
          document.getElementById('ark-survey-bars').innerHTML = '<div style="color:var(--ark-red, #ef4444);">' + T('Erro ao carregar módulo network: ', 'Failed to load network module: ', 'Error al cargar el módulo network: ') + escHtml(err) + '</div>';
        });
      }
    },
    transformStatusProcesses: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;

      // 1. Top shortcut banner for System Services
      if (!document.getElementById('ark-proc-top-bar')) {
        var bar = document.createElement('div');
        bar.id = 'ark-proc-top-bar';
        bar.className = 'ark-proc-top-bar';
        bar.innerHTML = '<div class="ark-proc-top-left"><span class="ark-proc-top-icon">⚡</span><div class="ark-proc-top-text"><strong>' + T('Processos Ativos na RAM', 'Active Processes in RAM', 'Procesos Activos en RAM') + '</strong><span>' + T(
          'Programas em execução. Para monitor interativo via SSH, use <code>htop</code>.',
          'Running programs. For interactive SSH monitoring, use <code>htop</code>.',
          'Programas en ejecución. Para monitoreo interactivo vía SSH, use <code>htop</code>.'
        ) + '</span></div></div><div class="ark-proc-top-right"><a href="/cgi-bin/luci/admin/system/startup" class="cbi-button cbi-button-apply ark-proc-srv-btn">' + T('⚙️ Gerenciar Serviços', '⚙️ Manage Services', '⚙️ Gestionar Servicios') + '</a></div>';

        var guide = document.getElementById('ark-feature-guide');
        if (guide && guide.nextSibling) {
          guide.parentNode.insertBefore(bar, guide.nextSibling);
        } else {
          var target = view.querySelector('.table, table, .cbi-map') || view.firstChild;
          if (target && target.parentNode) {
            target.parentNode.insertBefore(bar, target);
          }
        }
      }

      // 2. Format process rows (status badge + horizontal button group)
      var table = view.querySelector('.table, table.cbi-section-table');
      if (!table) return;

      var placeholder = table.querySelector('.tr.placeholder, .placeholder');
      var rows = table.querySelectorAll('.tr:not(.table-titles):not(.placeholder), tr:not(.table-titles):not(.placeholder)');

      // Auto-recovery: only if LuCI explicitly rendered the placeholder ("No information available")
      if (placeholder && !this._recoveringProcesses) {
        this.recoverProcessList(view);
        return;
      }
      if (rows.length === 0) return;

      rows.forEach(function(row) {
        var cells = row.querySelectorAll('.td, td');
        if (cells.length < 6) return;

        var cmdCell = cells[2];
        var actionCell = cells[5];

        // Add Status Badge to Command Cell if not present
        if (!cmdCell.querySelector('.ark-proc-status')) {
          var rawCmd = cmdCell.textContent.trim();
          var isKernel = rawCmd.indexOf('[') === 0 && rawCmd.lastIndexOf(']') === rawCmd.length - 1;
          var badge = document.createElement('span');
          badge.className = 'ark-proc-status ' + (isKernel ? 'kernel' : 'active');
          badge.title = isKernel
            ? T('Thread do Kernel Linux', 'Linux kernel thread', 'Hilo del Kernel Linux')
            : T('Processo ativo na RAM', 'Active process in RAM', 'Proceso activo en RAM');
          badge.textContent = isKernel ? '⚡ Kernel' : T('🟢 Ativo', '🟢 Active', '🟢 Activo');
          cmdCell.insertBefore(badge, cmdCell.firstChild);
        }

        // Normaliza o Efeito VSZ (Go Lang Virtual Memory) na coluna de RAM (cells[4])
        var cpuCell = cells[3];
        var ramCell = cells[4];
        
        if (ramCell && !ramCell.hasAttribute('data-normalized')) {
           var rawRam = parseFloat(ramCell.textContent);
           if (!isNaN(rawRam) && rawRam > 99) {
              var vszTip = T('Memória Virtual (VSZ): ', 'Virtual Memory (VSZ): ', 'Memoria Virtual (VSZ): ') + rawRam + '%. ' + T('Pré-alocação virtual; consumo físico (RSS) é menor.', 'Virtual pre-allocation; physical RSS usage is much lower.', 'Preasignación virtual; el consumo físico (RSS) es menor.');
              ramCell.textContent = '';
              var rssSpan = document.createElement('span');
              rssSpan.title = vszTip;
              rssSpan.style.cssText = 'color:var(--ark-orange);font-weight:600;';
              rssSpan.appendChild(document.createTextNode('~ ' + Math.min(99, (rawRam/2)).toFixed(1) + '% '));
              var rssSmall = document.createElement('small');
              rssSmall.className = 'ex-muted';
              rssSmall.style.fontSize = '0.75rem';
              rssSmall.textContent = '(RSS est.)';
              rssSpan.appendChild(rssSmall);
              ramCell.appendChild(rssSpan);
           }
           ramCell.setAttribute('data-normalized', '1');
        }
        
        // Style the action buttons in a clean horizontal group
        var btnWrap = actionCell.querySelector('div') || actionCell;
        if (!btnWrap.classList.contains('ark-proc-actions-group')) {
          btnWrap.classList.add('ark-proc-actions-group');
        }

        var btns = btnWrap.querySelectorAll('button, input[type="submit"]');
        btns.forEach(function(btn) {
          if (btn.classList.contains('ark-proc-btn')) return;
          var text = (btn.textContent || btn.value || '').trim();
          var lower = text.toLowerCase();
          btn.classList.add('ark-proc-btn');

          var setBtnIconText = function(targetBtn, iconChar, labelStr) {
            if (targetBtn.tagName !== 'BUTTON') return;
            targetBtn.textContent = '';
            var iconEl = document.createElement('span');
            iconEl.className = 'ark-btn-icon';
            iconEl.textContent = iconChar;
            targetBtn.appendChild(iconEl);
            targetBtn.appendChild(document.createTextNode(' ' + labelStr));
          };

          if (lower.indexOf('suspender') !== -1 || lower.indexOf('hangup') !== -1 || lower.indexOf('hup') !== -1 || lower.indexOf('recarregar') !== -1 || lower.indexOf('reload') !== -1 || lower.indexOf('recargar') !== -1) {
            btn.classList.add('ark-btn-hup');
            btn.title = T('Recarregar configuração (SIGHUP)', 'Reload configuration (SIGHUP)', 'Recargar configuración (SIGHUP)');
            setBtnIconText(btn, '🔄', T('Recarregar', 'Reload', 'Recargar'));
          } else if (lower.indexOf('terminar') !== -1 || lower.indexOf('term') !== -1 || lower.indexOf('finalizar') !== -1) {
            btn.classList.add('ark-btn-term');
            btn.title = T('Encerrar com segurança (SIGTERM)', 'Stop gracefully (SIGTERM)', 'Detener con seguridad (SIGTERM)');
            if (!btn.querySelector('.ark-btn-icon')) {
              setBtnIconText(btn, '⚠️', text);
            }
          } else if (lower.indexOf('matar') !== -1 || lower.indexOf('kill') !== -1 || lower.indexOf('forzar') !== -1) {
            btn.classList.add('ark-btn-kill');
            btn.title = T('Forçar encerramento (SIGKILL)', 'Force kill (SIGKILL)', 'Forzar cierre (SIGKILL)');
            if (!btn.querySelector('.ark-btn-icon')) {
              setBtnIconText(btn, '🛑', text);
            }
          }
        });
      });

      // 3. Make Process table dynamically sortable
      this.makeProcessesTableSortable(view);

      // 4. Inject Real RAM (RSS) from backend telemetry
      this.injectRealProcessMemory(view);
    },

    recoverProcessList: function(view) {
      var self = this;
      var now = Date.now();
      if (this._lastProcessRecovery && (now - this._lastProcessRecovery < 6000)) return;
      this._lastProcessRecovery = now;
      this._recoveringProcesses = true;

      if (typeof L === 'undefined' || typeof L.require !== 'function') {
        self._recoveringProcesses = false;
        return;
      }

      var reqPromise;
      try {
        reqPromise = Promise.all([L.require('rpc'), L.require('ui'), L.require('fs')]);
      } catch (syncErr) {
        self._recoveringProcesses = false;
        return;
      }

      return reqPromise.then(function(deps) {
        var rpc = deps[0], ui = deps[1], fs = deps[2];
        var callLuciProcessList = rpc.declare({
          object: 'luci',
          method: 'getProcessList',
          expect: { result: [] }
        });

        return callLuciProcessList().then(function(processes) {
          if (Array.isArray(processes) && processes.length > 0) {
            var table = view.querySelector('.table, table.cbi-section-table');
            if (table && typeof window.cbi_update_table === 'function') {
              processes.sort(function(a, b) { return (a.PID - b.PID); });
              var rows = [];
              for (var i = 0; i < processes.length; i++) {
                var proc = processes[i];
                var makeSignalHandler = function(signum, pid) {
                  return function() {
                    return fs.exec('/bin/kill', ['-' + signum, String(pid)]).then(function() {
                      return callLuciProcessList().then(function(newProcs) {
                        self.recoverProcessList(view);
                      });
                    }).catch(function(e) {
                      if (ui.addNotification) ui.addNotification(null, document.createTextNode(e.message));
                    });
                  };
                };
                var cmdText = String(proc.COMMAND || '');
                var cmdEl = (typeof E === 'function') ? E('span', { 'style': 'word-break: break-word' }, [cmdText]) : cmdText;
                var actionsEl = (typeof E === 'function') ? E('div', {}, [
                  E('button', { 'class': 'btn cbi-button-action', 'click': makeSignalHandler(1, proc.PID) }, T('Recarregar', 'Reload', 'Recargar')),
                  ' ',
                  E('button', { 'class': 'btn cbi-button-negative', 'click': makeSignalHandler(15, proc.PID) }, T('Terminar', 'Terminate', 'Finalizar')),
                  ' ',
                  E('button', { 'class': 'btn cbi-button-negative', 'click': makeSignalHandler(9, proc.PID) }, T('Matar', 'Kill', 'Forzar cierre'))
                ]) : '';

                rows.push([
                  proc.PID,
                  proc.USER,
                  cmdEl,
                  proc['%CPU'],
                  proc['%MEM'],
                  actionsEl
                ]);
              }
              var noProcTxt = T('Nenhum processo em execução', 'No running processes', 'No hay procesos en ejecución');
              window.cbi_update_table(table, rows, (typeof E === 'function') ? E('em', noProcTxt) : noProcTxt);
              self.transformStatusProcesses();
            }
          }
        });
      }).catch(function() {
        self._recoveringProcesses = false;
      }).finally(function() {
        self._recoveringProcesses = false;
      });
    },

    injectRealProcessMemory: function(view) {
      if (this._injectingMemory) return;
      var now = Date.now();
      if (this._lastProcessTelemetry && (now - this._lastProcessTelemetry < 5000)) return;

      var rows = view.querySelectorAll('.table .tr:not(.table-titles):not(.placeholder), table.cbi-section-table tr:not(.table-titles):not(.placeholder)');
      if (!rows || rows.length === 0) return;

      if (typeof L === 'undefined' || !L.require) return;

      this._injectingMemory = true;
      this._lastProcessTelemetry = now;
      var self = this;

      L.require('fs').then(function(fs) {
        fs.exec('/usr/libexec/ark-theme-ro', ['system-processes-telemetry']).then(function(res) {
          self._injectingMemory = false;
          if (!res || res.code !== 0 || !res.stdout) return;
          try {
            var data = JSON.parse(res.stdout);
            var procs = data.processes || data.top_rss || [];
            if (!procs.length) return;

            var pidMap = {};
            procs.forEach(function(item) {
              pidMap[String(item.pid)] = item;
            });

            // Update column header to inform RSS
            var table = view.querySelector('.table, table.cbi-section-table');
            if (table) {
              var headerRow = table.querySelector('.tr.table-titles, thead tr, tr.table-titles');
              if (headerRow) {
                var ths = headerRow.querySelectorAll('.th, th');
                if (ths && ths[4] && !ths[4].hasAttribute('data-rss-labeled')) {
                  ths[4].innerHTML = T('MEMÓRIA REAL', 'REAL MEMORY', 'MEMORIA REAL') + ' <small class="ex-muted" style="font-size:0.75rem;">(RSS)</small>';
                  ths[4].title = T('Memória física real (RSS) em MB e % da RAM', 'Physical memory usage (RSS) in MB and % of RAM', 'Memoria física real (RSS) en MB y % de RAM');
                  ths[4].setAttribute('data-rss-labeled', '1');
                }
              }
            }

            // Update process rows
            var currentRows = view.querySelectorAll('.table .tr:not(.table-titles):not(.placeholder), table.cbi-section-table tr:not(.table-titles):not(.placeholder)');
            currentRows.forEach(function(row) {
              var cells = row.querySelectorAll('.td, td');
              if (cells.length < 5) return;
              var ramCell = cells[4];
              if (ramCell.getAttribute('data-normalized') === '2') return;

              var pid = cells[0].textContent.trim();
              var cmdCell = cells[2];

              if (pidMap[pid]) {
                var item = pidMap[pid];
                var mb = (item.rss_kb / 1024).toFixed(1);
                var isHeavy = parseFloat(item.percent) >= 5.0;
                var color = isHeavy ? 'var(--ark-orange, #f59e0b)' : 'var(--ark-blue, #38bdf8)';
                ramCell.innerHTML = '<span style="font-weight:700; color:' + color + ';">' + mb + ' MB</span> <small class="ex-muted" style="font-size:0.75rem; color:var(--ark-text-muted);">(' + item.percent + '%)</small>';
                ramCell.title = 'Real (RSS): ' + mb + ' MB (' + item.percent + '%)\nVSZ: ' + (item.vsz_kb / 1024).toFixed(1) + ' MB';
                ramCell.setAttribute('data-normalized', '2');
              } else {
                var rawCmd = cmdCell ? cmdCell.textContent.trim() : '';
                var isKernel = rawCmd.indexOf('[') === 0 && rawCmd.lastIndexOf(']') === rawCmd.length - 1;
                if (isKernel) {
                  ramCell.innerHTML = '<span class="ex-muted" style="font-size:0.8rem; color:var(--ark-text-muted);">0.0 MB <small>(Kernel)</small></span>';
                  ramCell.title = T('Thread do kernel (memória compartilhada).', 'Kernel thread (shared system memory).', 'Hilo del kernel (memoria compartida).');
                  ramCell.setAttribute('data-normalized', '2');
                }
              }
            });
          } catch (e) {
            console.warn('[ArkTheme] Erro ao aplicar telemetria RSS:', e);
          }
        }).catch(function(err) {
          self._injectingMemory = false;
        });
      }).catch(function(err) {
        self._injectingMemory = false;
      });
    },

    makeProcessesTableSortable: function(view) {
      var table = view.querySelector('.table, table.cbi-section-table');
      if (!table || table.getAttribute('data-ark-sortable') === 'true') return;
      table.setAttribute('data-ark-sortable', 'true');

      var headerRow = table.querySelector('.tr.table-titles, thead tr, tr.table-titles');
      if (!headerRow) return;

      var ths = headerRow.querySelectorAll('.th, th');
      if (ths.length < 5) return;

      var sortState = { col: -1, asc: true };
      var sortableCols = [0, 2, 3, 4]; // PID, COMANDO, CPU, MEMORIA

      sortableCols.forEach(function(colIdx) {
        var th = ths[colIdx];
        if (!th) return;

        th.classList.add('ark-sortable-th');
        th.title = T('Clique para alternar a ordenação por esta coluna', 'Click to toggle sorting by this column', 'Haga clic para alternar el orden por esta columna');
        var icon = document.createElement('span');
        icon.className = 'ark-sort-icon';
        icon.textContent = ' ↕';
        th.appendChild(icon);

        th.addEventListener('click', function() {
          var isCurrent = (sortState.col === colIdx);
          var asc = isCurrent ? !sortState.asc : (colIdx === 3 || colIdx === 4 ? false : true);
          sortState = { col: colIdx, asc: asc };

          headerRow.querySelectorAll('.ark-sort-icon').forEach(function(ic) {
            ic.textContent = ' ↕';
            ic.classList.remove('active');
          });
          icon.textContent = asc ? ' ▲' : ' ▼';
          icon.classList.add('active');

          var tbody = table.querySelector('tbody') || table;
          var rows = Array.from(table.querySelectorAll('.tr:not(.table-titles):not(.placeholder), tbody > tr:not(.table-titles)'));

          rows.sort(function(rowA, rowB) {
            var cellsA = rowA.querySelectorAll('.td, td');
            var cellsB = rowB.querySelectorAll('.td, td');
            if (!cellsA[colIdx] || !cellsB[colIdx]) return 0;

            var valA = cellsA[colIdx].textContent.trim();
            var valB = cellsB[colIdx].textContent.trim();

            if (colIdx === 0 || colIdx === 3 || colIdx === 4) {
              var numA = parseFloat(valA.replace(/[^0-9.-]/g, '')) || 0;
              var numB = parseFloat(valB.replace(/[^0-9.-]/g, '')) || 0;
              return asc ? (numA - numB) : (numB - numA);
            } else {
              return asc ? valA.localeCompare(valB) : valB.localeCompare(valA);
            }
          });

          rows.forEach(function(r) {
            tbody.appendChild(r);
          });
        });
      });
    },

    transformStatusIptables: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;

      var bar = document.getElementById('ark-iptables-bar');
      if (!bar) {
        var right = view.querySelector('div.right');
        var tabmenu = view.querySelector('.cbi-tabmenu');
        if (!right || !tabmenu) return;

        right.style.marginBottom = '0';
        right.style.float = 'none';

        bar = document.createElement('div');
        bar.id = 'ark-iptables-bar';
        bar.className = 'ark-iptables-top-bar';
        bar.style.display = 'flex';
        bar.style.flexWrap = 'wrap';
        bar.style.alignItems = 'center';
        bar.style.justifyContent = 'space-between';
        bar.style.gap = '12px';
        bar.style.margin = '14px 0';
        bar.style.padding = '12px 16px';
        bar.style.background = 'var(--ark-surface-2)';
        bar.style.borderRadius = 'var(--ark-radius)';
        bar.style.border = '1px solid var(--ark-border)';

        var link = document.createElement('a');
        link.href = '/cgi-bin/luci/admin/network/firewall';
        link.className = 'cbi-button cbi-button-apply';
        link.textContent = T('⚙️ Editar Regras de Firewall (Rede -> Firewall)', '⚙️ Edit Firewall Rules (Network -> Firewall)', '⚙️ Editar Reglas de Cortafuegos (Red -> Cortafuegos)');
        link.style.textDecoration = 'none';
        link.style.display = 'inline-flex';
        link.style.alignItems = 'center';
        link.style.gap = '6px';
        bar.appendChild(link);

        // Search Filter in Top Bar
        var searchWrap = document.createElement('div');
        searchWrap.className = 'ark-iptables-filter-wrap';
        searchWrap.style.display = 'flex';
        searchWrap.style.alignItems = 'center';
        searchWrap.style.flex = '1';
        searchWrap.style.minWidth = '240px';
        searchWrap.style.maxWidth = '380px';
        searchWrap.innerHTML = '<div class="ark-table-search-bar" style="margin: 0; width: 100%;"><span class="ark-search-icon">🔍</span><input type="text" class="ark-search-input ark-iptables-search" placeholder="' + T('Filtrar regras (IP, porta, protocolo ou ação)...', 'Filter rules (IP, port, protocol, or target)...', 'Filtrar reglas (IP, puerto, protocolo o acción)...') + '" /></div>';
        bar.appendChild(searchWrap);

        bar.appendChild(right);
        right.style.display = 'inline-flex';
        right.style.alignItems = 'center';
        right.style.gap = '8px';

        tabmenu.parentNode.insertBefore(bar, tabmenu);

        var searchInput = searchWrap.querySelector('.ark-iptables-search');
        searchInput.addEventListener('input', function() {
          var q = searchInput.value.toLowerCase().trim();
          var hideBtn = bar.querySelector('button[data-hide-empty]');
          var isHiddenMode = hideBtn && (hideBtn.getAttribute('data-hide-empty') === 'true');

          document.querySelectorAll('[data-chain]').forEach(function(cdiv) {
            var isInitiallyEmpty = (cdiv.getAttribute('data-empty') === 'true');
            if (isInitiallyEmpty && isHiddenMode) {
              cdiv.style.display = 'none';
              return;
            }
            var rows = cdiv.querySelectorAll('.tr:not(.table-titles)');
            if (rows.length === 0) return;
            var matches = 0;
            rows.forEach(function(r) {
              var t = r.textContent.toLowerCase();
              if (!q || t.indexOf(q) !== -1) {
                r.style.display = '';
                matches++;
              } else {
                r.style.display = 'none';
              }
            });
            if (q && matches === 0) {
              cdiv.style.display = 'none';
            } else if (!q && isInitiallyEmpty && isHiddenMode) {
              cdiv.style.display = 'none';
            } else {
              cdiv.style.display = '';
            }
          });
        });
      }

      // Hide empty chains by default and update toggle button
      var hideBtn = bar.querySelector('button[data-hide-empty]');
      if (hideBtn) {
        if (hideBtn.getAttribute('data-hide-empty') === 'false' && !hideBtn.getAttribute('data-ark-init')) {
          hideBtn.setAttribute('data-ark-init', 'true');
          hideBtn.click();
        }
        hideBtn.className = 'cbi-button cbi-button-neutral';
        hideBtn.style.display = 'inline-flex';
        hideBtn.style.alignItems = 'center';
        hideBtn.style.gap = '6px';
        var isHidden = (hideBtn.getAttribute('data-hide-empty') === 'true');
        hideBtn.innerHTML = isHidden
          ? T('👁️ Mostrar Correntes Vazias', '👁️ Show Empty Chains', '👁️ Mostrar Cadenas Vacías')
          : T('👁️ Ocultar Correntes Vazias', '👁️ Hide Empty Chains', '👁️ Ocultar Cadenas Vacías');
      }

      // Style action buttons
      var btns = bar.querySelectorAll('button');
      btns.forEach(function(b) {
        var txt = b.textContent.trim().toLowerCase();
        if (txt.indexOf('reset') !== -1 || txt.indexOf('zerar') !== -1 || txt.indexOf('contadores') !== -1) {
          b.className = 'cbi-button cbi-button-neutral';
          b.innerHTML = T('🧹 Zerar Contadores', '🧹 Reset Counters', '🧹 Reiniciar Contadores');
        } else if (txt.indexOf('restart') !== -1 || txt.indexOf('reiniciar firewall') !== -1 || txt.indexOf('cortafuegos') !== -1) {
          b.className = 'cbi-button cbi-button-action';
          b.innerHTML = T('🔄 Reiniciar Firewall', '🔄 Restart Firewall', '🔄 Reiniciar Cortafuegos');
        }
      });

      // Chain Descriptions Dictionary
      var customSuf = T(' — Regras manuais em <em>Rede ➔ Firewall</em>.', ' — Manual rules in <em>Network ➔ Firewall</em>.', ' — Reglas manuales en <em>Red ➔ Cortafuegos</em>.');
      var chainDescs = {
        'INPUT': '📥 <strong>' + T('Entrada do Roteador', 'Router Input', 'Entrada del Router') + '</strong> — ' + T('Acessos locais (LuCI, SSH, DNS). WAN bloqueada.', 'Local service access (LuCI, SSH, DNS). WAN blocked.', 'Accesos locales (LuCI, SSH, DNS). WAN bloqueada.'),
        'FORWARD': '🔀 <strong>' + T('Tráfego de Passagem', 'Forwarded Traffic', 'Tráfico Reenviado') + '</strong> — ' + T('Filtra tráfego entre WAN e LAN (padrão <code>DROP</code>).', 'Filters WAN↔LAN traffic (default <code>DROP</code>).', 'Filtra tráfico entre WAN y LAN (política <code>DROP</code>).'),
        'OUTPUT': '📤 <strong>' + T('Saída do Roteador', 'Router Outbound', 'Salida del Router') + '</strong> — ' + T('Pacotes originados pelo roteador (NTP, DNS, updates).', 'Packets sent by the router (NTP, DNS, updates).', 'Paquetes generados por el router (NTP, DNS, updates).'),
        'zone_lan_input': '🏠 <strong>' + T('Entrada LAN', 'LAN Input', 'Entrada LAN') + '</strong> — ' + T('Conexões da rede local ao roteador.', 'Local network connections to the router.', 'Conexiones de red local al router.'),
        'zone_wan_input': '⚡ <strong>' + T('Entrada WAN', 'WAN Input', 'Entrada WAN') + '</strong> — ' + T('Acessos externos ao roteador (bloqueados).', 'External internet requests to router (blocked).', 'Accesos externos al router (bloqueados).'),
        'zone_lan_forward': '🏠 ➔ 🌐 <strong>' + T('LAN ➔ Internet', 'LAN ➔ WAN', 'LAN ➔ Internet') + '</strong> — ' + T('Tráfego de saída dos clientes locais (permitido).', 'Outbound client internet traffic (allowed).', 'Tráfico saliente de clientes locales (permitido).'),
        'zone_wan_forward': '🌐 ➔ 🏠 <strong>WAN ➔ LAN</strong> — ' + T('Bloqueado; liberado apenas via Port Forward.', 'Blocked; allowed only via Port Forwarding.', 'Bloqueado; permitido solo con Reenvío de Puertos.'),
        'syn_flood': '🛡️ <strong>' + T('Proteção SYN Flood', 'SYN Flood Protection', 'Protección SYN Flood') + '</strong> — ' + T('Limita rajadas TCP anômalas.', 'Rate-limits abnormal TCP SYN bursts.', 'Limita ráfagas TCP anómalas.'),
        'input_rule': '⚙️ <strong>' + T('Regras de Entrada', 'Custom Input', 'Reglas de Entrada') + '</strong>' + customSuf,
        'forwarding_rule': '⚙️ <strong>' + T('Regras de Encaminhamento', 'Custom Forwarding', 'Reglas de Reenvío') + '</strong>' + customSuf,
        'output_rule': '⚙️ <strong>' + T('Regras de Saída', 'Custom Output', 'Reglas de Salida') + '</strong>' + customSuf
      };

      var colTooltips = [
        { title: T('PACOTES', 'PACKETS', 'PAQUETES'), tip: T('Pacotes processados', 'Matched packets', 'Paquetes procesados') },
        { title: T('TRÁFEGO', 'TRAFFIC', 'TRÁFICO'), tip: T('Volume de dados', 'Data volume', 'Volumen de datos') },
        { title: T('AÇÃO', 'TARGET', 'ACCIÓN'), tip: 'ACCEPT / DROP / REJECT' },
        { title: T('PROTOCOLO', 'PROTOCOL', 'PROTOCOLO'), tip: 'TCP / UDP / ICMP / ALL' },
        { title: T('ENTRADA', 'IN', 'ENTRADA'), tip: T('Interface de entrada', 'Ingress interface', 'Interfaz de entrada') },
        { title: T('SAÍDA', 'OUT', 'SALIDA'), tip: T('Interface de saída', 'Egress interface', 'Interfaz de salida') },
        { title: T('ORIGEM', 'SOURCE', 'ORIGEN'), tip: T('IP de origem', 'Source IP', 'IP de origen') },
        { title: T('DESTINO', 'DEST', 'DESTINO'), tip: T('IP de destino', 'Destination IP', 'IP de destino') },
        { title: T('ESTADO', 'STATE', 'ESTADO'), tip: 'RELATED,ESTABLISHED' },
        { title: T('DESCRIÇÃO', 'COMMENT', 'DESCRIPCIÓN'), tip: T('Comentário da regra', 'Rule comment', 'Comentario de regla') }
      ];

      // Format each chain
      document.querySelectorAll('[data-chain]').forEach(function(cdiv) {
        // Remove any misplaced search bar inside individual chain
        cdiv.querySelectorAll('.ark-table-search-bar').forEach(function(sb) { sb.remove(); });

        var chain = cdiv.getAttribute('data-chain');
        var h = cdiv.querySelector('h4, h3');
        if (!h) return;

        // Policy badge formatting
        var hHtml = h.innerHTML;
        if (hHtml.indexOf('ark-chip') === -1) {
          var polLbl = T('Política: ', 'Policy: ', 'Política: ');
          hHtml = hHtml.replace(/(?:Política|Policy):\s*<em>ACCEPT<\/em>/i, polLbl + '<span class="ark-chip online" style="font-size:10px;padding:2px 8px;">' + T('ACCEPT (Permitir)', 'ACCEPT (Allow)', 'ACCEPT (Permitir)') + '</span>');
          hHtml = hHtml.replace(/(?:Política|Policy):\s*<em>DROP<\/em>/i, polLbl + '<span class="ark-chip danger" style="font-size:10px;padding:2px 8px;">' + T('DROP (Bloquear)', 'DROP (Block)', 'DROP (Bloquear)') + '</span>');
          hHtml = hHtml.replace(/(?:Política|Policy):\s*<em>REJECT<\/em>/i, polLbl + '<span class="ark-chip warning" style="font-size:10px;padding:2px 8px;">' + T('REJECT (Rejeitar)', 'REJECT', 'REJECT (Rechazar)') + '</span>');
          h.innerHTML = hHtml;
        }

        // Clean up references small badge
        var refSmall = cdiv.querySelector('.references small');
        if (refSmall) {
          refSmall.classList.remove('ifacebadge');
        }

        // Descriptive subtitle banner
        if (chainDescs[chain] && !cdiv.querySelector('.ark-chain-desc')) {
          var desc = document.createElement('div');
          desc.className = 'ark-chain-desc';
          desc.innerHTML = chainDescs[chain];
          h.parentNode.insertBefore(desc, h.nextSibling);
        }

        // Action chips in rows
        cdiv.querySelectorAll('.target').forEach(function(tgt) {
          var txt = tgt.textContent.trim();
          if (txt === 'ACCEPT') {
            tgt.className = 'ark-chip online';
            tgt.style.fontSize = '11px';
            tgt.textContent = '✅ ACCEPT';
          } else if (txt === 'DROP') {
            tgt.className = 'ark-chip danger';
            tgt.style.fontSize = '11px';
            tgt.textContent = '🛑 DROP';
          } else if (txt === 'REJECT') {
            tgt.className = 'ark-chip warning';
            tgt.style.fontSize = '11px';
            tgt.textContent = '⚠️ REJECT';
          } else if (txt === 'syn_flood') {
            tgt.className = 'ark-chip primary';
            tgt.style.fontSize = '11px';
            tgt.textContent = '🛡️ syn_flood';
          }
        });

        // Format and clarify table header columns (eliminating duplicate "Destino")
        var ths = cdiv.querySelectorAll('.tr.table-titles .th, thead th');
        if (ths.length === 10) {
          for (var i = 0; i < 10; i++) {
            ths[i].textContent = colTooltips[i].title;
            ths[i].title = colTooltips[i].tip;
            ths[i].style.cursor = 'help';
            ths[i].style.letterSpacing = '0.03em';
          }
        }
      });
    },

    hideRedundantOverviewSections: function() {
      if (location.pathname.indexOf('/status/overview') === -1) return;
      var h3s = document.querySelectorAll('h3, legend');
      h3s.forEach(function(h) {
        var txt = h.textContent.trim().toLowerCase();
        if (txt === 'sistema' || txt.indexOf('mem') === 0 || (txt.indexOf('rede') === 0 && txt.indexOf('sem fio') === -1 && txt.indexOf('wireless') === -1)) {
          var sec = h.closest('.cbi-section') || h.parentElement;
          if (sec) {
            sec.style.display = 'none';
          }
        }
      });
    },

    transformStatusOverview: function() {
      var main = document.getElementById('maincontent') || document.getElementById('view');
      if (!main || document.getElementById('ark-overview-dashboard')) return;

      var tables = main.querySelectorAll('table, .table');
      if (tables.length === 0) return;

      var dataMap = {};
      var rows = main.querySelectorAll('tr, .tr');
      rows.forEach(function(r) {
        var th = r.querySelector('th, .th, td:first-child, .td:first-child');
        var td = r.querySelector('td:last-child, .td:last-child');
        if (th && td && th !== td) {
          var k = th.textContent.trim().toLowerCase();
          var v = td.textContent.trim();
          dataMap[k] = v;
        }
      });

      var getVal = function(re) {
        for (var dk in dataMap) { if (re.test(dk)) return dataMap[dk]; }
        return '';
      };
      var model = getVal(/^(?:model|modelo)$/) || 'ARK Router';
      var uptime = getVal(/^(?:uptime|tempo de atividade|tiempo de actividad)$/) || T('Ativo', 'Active', 'Activo');
      var load = getVal(/^(?:load average|carga m[eé]dia|carga promedio|carga da cpu)$/) || '0.25, 0.20, 0.15';
      var timeStr = getVal(/^(?:local time|hora local)$/) || new Date().toLocaleTimeString();

      var load1 = parseFloat(load.split(',')[0]) || 0.3;
      var loadPct = Math.min(100, Math.round(load1 * 100));
      var loadColor = loadPct > 80 ? 'red' : (loadPct > 50 ? 'amber' : 'green');
      var chkLbl = T('Verificando…', 'Checking…', 'Comprobando…');
      var freeLbl = T(' MB Livres', ' MB Free', ' MB Libres');

      var dash = document.createElement('div');
      dash.id = 'ark-overview-dashboard';
      dash.innerHTML = '<div class="ark-hero-banner"><div class="ark-hero-left"><div class="ark-hero-badge-icon">⚡</div><div class="ark-hero-details"><h2 id="ark-dash-model">' + escHtml(model) + '</h2><div class="ark-hero-chips"><span class="ark-chip online">🟢 Online</span><span class="ark-chip primary">🛡️ ARK Router OS</span><span class="ark-chip">⏱️ Uptime: ' + escHtml(uptime) + '</span><span class="ark-chip">🕒 ' + escHtml(timeStr) + '</span></div></div></div><div class="ark-hero-right" style="display:flex;align-items:center;gap:8px;"><a href="/cgi-bin/luci/admin/equipe-dashboard" class="cbi-button cbi-button-neutral" style="font-size:12px;padding:8px 14px;display:inline-flex;align-items:center;gap:6px;text-decoration:none;background:rgba(59,130,246,0.15);color:#60a5fa;border:1px solid rgba(59,130,246,0.3);">' + T('📊 Painel ARK', '📊 ARK Dashboard', '📊 Panel ARK') + '</a><a href="/cgi-bin/luci/admin/system/reboot" class="cbi-button cbi-button-action" style="font-size:12px;padding:8px 14px;display:inline-flex;align-items:center;gap:6px;text-decoration:none;">' + T('🔄 Reiniciar', '🔄 Reboot', '🔄 Reiniciar') + '</a></div></div><div class="ark-metrics-grid" id="ark-metrics-grid"><div class="ark-metric-tile"><div class="ark-metric-head"><span class="ark-metric-title">' + T('📈 Carga da CPU', '📈 CPU Load', '📈 Carga de CPU') + '</span><span class="ark-metric-value" id="ark-dash-cpu-val">' + loadPct + '%</span></div><div class="ark-meter-bar-lg"><div class="ark-meter-bar-fill ' + loadColor + '" id="ark-dash-cpu-bar" style="width:' + loadPct + '%;"></div></div><div class="ark-metric-subtext"><span>' + T('Médias: ', 'Load avg: ', 'Promedios: ') + escHtml(load) + '</span><span id="ark-dash-cpu-desc">' + T('Processador', 'Processor', 'Procesador') + '</span></div></div><div class="ark-metric-tile"><div class="ark-metric-head"><span class="ark-metric-title">' + T('🧠 Memória RAM', '🧠 RAM', '🧠 Memoria RAM') + '</span><span class="ark-metric-value" id="ark-dash-mem-val">' + chkLbl + '</span></div><div class="ark-meter-bar-lg"><div class="ark-meter-bar-fill green" id="ark-dash-mem-bar" style="width:30%;"></div></div><div class="ark-metric-subtext"><span id="ark-dash-mem-used">' + T('Memória RAM', 'RAM', 'Memoria RAM') + '</span><span id="ark-dash-mem-status" style="color:#34d399;font-weight:600;">' + T('Estável', 'Healthy', 'Estable') + '</span></div></div><div class="ark-metric-tile"><div class="ark-metric-head"><span class="ark-metric-title">' + T('💾 Memória Flash (Overlay)', '💾 Flash Storage (Overlay)', '💾 Memoria Flash (Overlay)') + '</span><span class="ark-metric-value" id="ark-dash-flash-val">' + chkLbl + '</span></div><div class="ark-meter-bar-lg"><div class="ark-meter-bar-fill blue" id="ark-dash-flash-bar" style="width:20%;"></div></div><div class="ark-metric-subtext"><span id="ark-dash-flash-type">' + T('Memória Flash', 'Flash Storage', 'Memoria Flash') + '</span><span id="ark-dash-flash-pct" style="color:#60a5fa;font-weight:600;">' + T('Disponível', 'Available', 'Disponible') + '</span></div></div></div>';

      var firstTarget = main.querySelector('.cbi-map, .cbi-section, h2') || main.firstChild;
      if (firstTarget && firstTarget.parentNode) {
        firstTarget.parentNode.insertBefore(dash, firstTarget);
      } else {
        main.insertBefore(dash, main.firstChild);
      }

      var callExec = (window.L && window.L.rpc) ? window.L.rpc.declare({
        object: 'file',
        method: 'exec',
        params: ['command', 'params']
      }) : null;

      if (callExec) {
        callExec('/usr/libexec/ark-theme-ro', ['system-hardware-info']).then(function(res) {
          try {
            var hw = JSON.parse(res.stdout || '{}');
            if (hw.model) {
              var elModel = document.getElementById('ark-dash-model');
              if (elModel) elModel.textContent = hw.model;
            }
            if (hw.cpu) {
              var cpu = hw.cpu;
              var usage = (cpu.usage_pct != null) ? cpu.usage_pct : loadPct;
              var cVal = document.getElementById('ark-dash-cpu-val');
              var cBar = document.getElementById('ark-dash-cpu-bar');
              var cDesc = document.getElementById('ark-dash-cpu-desc');
              if (cVal) cVal.textContent = usage + '%';
              if (cBar) cBar.style.width = Math.min(100, Math.max(2, usage)) + '%';
              if (cDesc) {
                var descStr = (cpu.freq_str ? cpu.freq_str + ' • ' : '') + (cpu.cores || 1) + 'c' + (cpu.arch_desc ? ' ' + cpu.arch_desc : '');
                cDesc.textContent = descStr;
              }
            }
            if (hw.memory) {
              var mem = hw.memory;
              var mVal = document.getElementById('ark-dash-mem-val');
              var mBar = document.getElementById('ark-dash-mem-bar');
              var mUsed = document.getElementById('ark-dash-mem-used');
              var mStatus = document.getElementById('ark-dash-mem-status');
              var usedMb = Math.max(0, (mem.total_mb || 0) - (mem.avail_mb || mem.free_mb || 0));
              var usedPct = mem.total_mb ? Math.round(usedMb * 100 / mem.total_mb) : 30;
              if (mVal) mVal.textContent = (mem.avail_mb || 0) + freeLbl;
              if (mBar) mBar.style.width = Math.min(100, usedPct) + '%';
              if (mUsed) mUsed.textContent = T('Usada: ~', 'Used: ~', 'Usada: ~') + usedMb + ' MB / ' + (mem.total_mb || 0) + ' MB';
              if (mStatus) {
                var safeThreshold = (mem.total_mb > 256) ? 120 : 40;
                var isSafe = (mem.avail_mb || 0) >= safeThreshold;
                mStatus.textContent = isSafe
                  ? T('Segura (> ' + safeThreshold + ' MB livre)', 'Healthy (> ' + safeThreshold + ' MB free)', 'Segura (> ' + safeThreshold + ' MB libres)')
                  : T('Atenção: RAM baixa', 'Warning: Low RAM', 'Atención: RAM baja');
                mStatus.style.color = isSafe ? '#34d399' : '#f87171';
              }
            }
            if (hw.storage) {
              var st = hw.storage;
              var fVal = document.getElementById('ark-dash-flash-val');
              var fBar = document.getElementById('ark-dash-flash-bar');
              var fType = document.getElementById('ark-dash-flash-type');
              var fPct = document.getElementById('ark-dash-flash-pct');
              var fUsedPct = st.overlay_total_kb ? Math.round((st.overlay_total_kb - st.overlay_avail_kb) * 100 / st.overlay_total_kb) : 20;
              var fFreePct = st.overlay_total_kb ? Math.round(st.overlay_avail_kb * 100 / st.overlay_total_kb) : 80;
              if (fVal) fVal.textContent = (st.overlay_avail_mb || 0) + freeLbl;
              if (fBar) fBar.style.width = Math.min(100, fUsedPct) + '%';
              if (fType) fType.textContent = st.flash_type || T('Flash Interna', 'Internal Flash', 'Flash Interna');
              if (fPct) fPct.textContent = fFreePct + T('% Disponível', '% Available', '% Disponible');
            }
            if (hw.thermal_sensors && hw.thermal_sensors.length > 0) {
              var grid = document.getElementById('ark-metrics-grid');
              if (grid && !document.getElementById('ark-dash-thermal-tile')) {
                var s0 = hw.thermal_sensors[0];
                var tTile = document.createElement('div');
                tTile.className = 'ark-metric-tile';
                tTile.id = 'ark-dash-thermal-tile';
                var warn0 = Number(s0.warn_c) || 75;
                var crit0 = Number(s0.crit_c) || 90;
                var max0 = Number(s0.max_c) || 105;
                var tColor = s0.temp_c >= crit0 ? 'red' : (s0.temp_c >= warn0 ? 'amber' : 'green');
                var valColor = s0.temp_c >= crit0 ? '#ef4444' : (s0.temp_c >= warn0 ? '#f59e0b' : '#34d399');
                var pct = Math.min(100, Math.round((s0.temp_c / max0) * 100));
                tTile.innerHTML = '<div class="ark-metric-head"><span class="ark-metric-title">' + T('🌡️ Temperatura', '🌡️ Temperature', '🌡️ Temperatura') + '</span><span class="ark-metric-value" style="color:' + valColor + ';">' + escHtml(s0.temp_c) + ' °C</span></div><div class="ark-meter-bar-lg"><div class="ark-meter-bar-fill ' + tColor + '" style="width:' + pct + '%;"></div></div><div class="ark-metric-subtext"><span>' + escHtml(s0.name) + '</span><span style="color:#60a5fa;font-weight:600;">' + (hw.thermal_sensors.length > 1 ? (hw.thermal_sensors.length + T(' sensores', ' sensors', ' sensores')) : 'CPU') + '</span></div>';
                grid.appendChild(tTile);
              }
            }
          } catch(e) {
            console.error('Error rendering dynamic hardware info in ark overview:', e);
          }
        });
      }

      // Hide redundant read-only tables already fully covered by the ARK Hero Banner
      var sections = main.querySelectorAll('.cbi-section');
      sections.forEach(function(sec) {
        var h = sec.querySelector('h3, legend');
        if (!h) return;
        var txt = h.textContent.trim().toLowerCase();
        if (txt === 'sistema' || txt.indexOf('memór') !== -1 || txt.indexOf('memor') !== -1 || txt === 'rede' || txt === 'memory' || txt === 'system' || txt === 'network') {
          sec.style.display = 'none';
        }
      });
    },

    transformSystemFlash: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-flash-grid')) return;

      var backupTarget = document.getElementById('cbi-json-actions-dl_backup') || view.querySelector('form[action*="backup"]');
      var restoreTarget = document.getElementById('cbi-json-actions-restore') || view.querySelector('form[action*="restore"]');
      var flashTarget = document.getElementById('cbi-json-actions-sysupgrade') || view.querySelector('form[action*="upgrade"]');
      var resetTarget = document.getElementById('cbi-json-actions-reset') || view.querySelector('form[action*="reset"]');

      var backupBtn = view.querySelector('#cbi-json-actions-dl_backup button, button[name*="backup"]') || (backupTarget ? backupTarget.querySelector('button, input[type="submit"]') : null);
      var restoreBtn = view.querySelector('#cbi-json-actions-restore button, button[name*="restore"]') || (restoreTarget ? restoreTarget.querySelector('button, input[type="submit"]') : null);
      var flashBtn = view.querySelector('#cbi-json-actions-sysupgrade button, button[name*="image"]') || (flashTarget ? flashTarget.querySelector('button, input[type="submit"]') : null);
      var resetBtn = view.querySelector('#cbi-json-actions-reset button, button[name*="reset"]') || (resetTarget ? resetTarget.querySelector('button, input[type="submit"]') : null);

      if (!backupBtn && !restoreBtn && !flashBtn && !resetBtn) return;

      var grid = document.createElement('div');
      grid.id = 'ark-flash-grid';
      grid.className = 'ark-action-grid';

      var flashCards = [
        ['primary', '💾', T('Backup', 'Backup', 'Copia de Seguridad'), '#60a5fa', '.tar.gz', T('Salve ajustes de Wi-Fi, rede, senhas e serviços.', 'Download Wi-Fi, network, password, and service settings.', 'Guarde ajustes de Wi-Fi, red, contraseñas y servicios.'), 'ark-backup-slot'],
        ['success', '📥', T('Restaurar Backup', 'Restore Backup', 'Restaurar Copia'), '#34d399', T('Enviar .tar.gz', 'Upload .tar.gz', 'Subir .tar.gz'), T('Envie um backup salvo para restabelecer o roteador.', 'Upload a saved backup to restore router settings.', 'Suba una copia guardada para restablecer el router.'), 'ark-restore-slot'],
        ['purple', '🚀', T('Atualizar Firmware', 'Firmware Upgrade', 'Actualizar Firmware'), '#c084fc', 'OpenWrt Sysupgrade', T('Grave nova imagem (.bin) mantendo ou não suas configurações.', 'Flash a new firmware image (.bin) with option to keep settings.', 'Grabe una nueva imagen (.bin) conservando o no sus ajustes.'), 'ark-flash-slot'],
        ['danger', '⚠️', T('Padrões de Fábrica', 'Factory Reset', 'Valores de Fábrica'), '#f87171', T('Apagar tudo', 'Erase all', 'Borrar todo'), '<strong style="color:#ef4444;">' + T('Irreversível!', 'Irreversible!', '¡Irreversible!') + '</strong> ' + T('Apaga redes, senhas e regras.', 'Erases all networks, passwords, and rules.', 'Borra redes, contraseñas y reglas.'), 'ark-reset-slot']
      ];
      var cardEls = flashCards.map(function(c) {
        var el = document.createElement('div');
        el.className = 'ark-action-card ' + c[0];
        el.innerHTML = '<div class="ark-action-header"><span class="ark-action-icon">' + c[1] + '</span><div><h3>' + c[2] + '</h3><span style="font-size:11px;color:' + c[3] + ';font-weight:600;">' + c[4] + '</span></div></div><p class="ark-action-desc">' + c[5] + '</p><div class="ark-action-btn-wrap" id="' + c[6] + '"></div>';
        grid.appendChild(el);
        return el;
      });
      var cardBackup = cardEls[0], cardRestore = cardEls[1], cardFlash = cardEls[2], cardReset = cardEls[3];

      var insertTarget = view.querySelector('.cbi-section[data-tab="Actions"], .cbi-map, h2') || view.firstChild;
      if (insertTarget && insertTarget.parentNode) {
        insertTarget.parentNode.insertBefore(grid, insertTarget);
      } else {
        view.insertBefore(grid, view.firstChild);
      }

      if (backupBtn) {
        var elB = backupTarget && backupTarget.tagName === 'FORM' ? backupTarget : backupBtn.parentElement;
        cardBackup.querySelector('#ark-backup-slot').appendChild(elB);
      }
      if (restoreBtn) {
        var elR = restoreTarget && restoreTarget.tagName === 'FORM' ? restoreTarget : restoreBtn.parentElement;
        cardRestore.querySelector('#ark-restore-slot').appendChild(elR);
      }
      if (flashBtn) {
        var elF = flashTarget && flashTarget.tagName === 'FORM' ? flashTarget : flashBtn.parentElement;
        cardFlash.querySelector('#ark-flash-slot').appendChild(elF);
      }
      if (resetBtn) {
        var elS = resetTarget && resetTarget.tagName === 'FORM' ? resetTarget : resetBtn.parentElement;
        cardReset.querySelector('#ark-reset-slot').appendChild(elS);
      }

      // Tab titles enhancement
      var tabActions = view.querySelector('.cbi-tabmenu li:nth-child(1) a');
      var tabConfig = view.querySelector('.cbi-tabmenu li:nth-child(2) a');
      if (tabActions) tabActions.innerHTML = T('💾 Partições MTD (U-Boot, ART)', '💾 MTD Partitions (U-Boot, ART)', '💾 Particiones MTD (U-Boot, ART)');
      if (tabConfig) tabConfig.innerHTML = T('⚙️ Arquivos Preservados (sysupgrade.conf)', '⚙️ Preserved Files (sysupgrade.conf)', '⚙️ Archivos Conservados (sysupgrade.conf)');

      // Extract and style MTD partition backup into an advanced dedicated card
      var actionSec = view.querySelector('.cbi-section[data-tab="Ações"], .cbi-section[data-tab="actions"], .cbi-section[data-tab="Actions"]');
      var mtdSelect = view.querySelector('[data-name="mtdselect"] select, select[name="mtdselect"]');
      var mtdBtn = view.querySelector('#cbi-json-actions-mtddownload button, button[name*="mtddownload"]');

      if (actionSec && mtdSelect && mtdBtn && !document.getElementById('ark-mtd-card')) {
        actionSec.innerHTML = '';
        actionSec.style.background = 'transparent';
        actionSec.style.border = 'none';
        actionSec.style.padding = '0';
        actionSec.style.margin = '0';

        var card = document.createElement('div');
        card.id = 'ark-mtd-card';
        card.className = 'ark-action-card';
        card.style.background = 'var(--ark-surface-1, #111c35)';
        card.style.border = '1px solid var(--ark-border, #223455)';
        card.style.borderRadius = '10px';
        card.style.padding = '20px 24px';
        card.style.marginTop = '12px';

        card.innerHTML = '<div style="display:flex;justify-content:space-between;align-items:flex-start;flex-wrap:wrap;gap:16px;"><div style="max-width:680px;"><div style="display:flex;align-items:center;gap:8px;margin-bottom:8px;"><span style="font-size:22px;">💾</span><h3 style="margin:0;font-size:16px;font-weight:700;color:#fff;">' + T('Backup de Partições MTD', 'MTD Partition Backup', 'Copia de Particiones MTD') + '</h3><span style="background:rgba(234,179,8,0.15);color:#facc15;font-size:11px;font-weight:600;padding:2px 8px;border-radius:4px;border:1px solid rgba(234,179,8,0.3);">' + T('Avançado', 'Advanced', 'Avanzado') + '</span></div><p style="margin:0 0 10px 0;font-size:13px;color:var(--ark-text-muted,#94a3b8);line-height:1.5;">' + T('Extrai a imagem binária (.bin) bruta da memória Flash.', 'Extract a raw binary (.bin) dump from Flash.', 'Extrae la imagen binaria (.bin) de la memoria Flash.') + '</p><div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:10px;font-size:12px;background:rgba(0,0,0,0.25);padding:10px 14px;border-radius:8px;border-left:3px solid #3b82f6;"><div><strong style="color:#60a5fa;">u-boot (mtd0):</strong> Bootloader (unbrick).</div><div><strong style="color:#34d399;">art / factory:</strong> ' + T('Calibração Wi-Fi de fábrica.', 'Factory Wi-Fi calibration.', 'Calibración Wi-Fi de fábrica.') + '</div></div></div><div id="ark-mtd-slot" style="display:flex;flex-direction:column;gap:8px;min-width:220px;"><label style="font-size:12px;font-weight:600;color:#cbd5e1;">' + T('Partição MTD:', 'MTD partition:', 'Partición MTD:') + '</label></div></div>';

        actionSec.appendChild(card);
        var slot = card.querySelector('#ark-mtd-slot');

        // Wrap select in container with data-name="mtdselect" so handleBlock querySelector succeeds
        var mtdWrap = document.createElement('div');
        mtdWrap.setAttribute('data-name', 'mtdselect');
        mtdSelect.style.width = '100%';
        mtdSelect.style.padding = '8px 12px';
        mtdSelect.style.borderRadius = '6px';
        mtdSelect.style.background = 'var(--ark-surface-2, #1e293b)';
        mtdSelect.style.color = '#fff';
        mtdSelect.style.border = '1px solid var(--ark-border, #334155)';
        mtdWrap.appendChild(mtdSelect);
        slot.appendChild(mtdWrap);

        mtdBtn.className = 'cbi-button cbi-button-action';
        mtdBtn.style.width = '100%';
        mtdBtn.style.padding = '8px 16px';
        mtdBtn.style.fontWeight = '600';
        mtdBtn.innerHTML = T('⬇️ Baixar Partição (.bin)', '⬇️ Download Partition (.bin)', '⬇️ Descargar Partición (.bin)');
        slot.appendChild(mtdBtn);
      } else if (actionSec && !mtdSelect) {
        actionSec.style.display = 'none';
      }

      // Hide redundant raw sections outside the cards and tabs
      var duplicateSections = view.querySelectorAll('.cbi-section, fieldset');
      duplicateSections.forEach(function(sec) {
        if (sec.closest('#ark-flash-grid') || sec.id === 'ark-flash-grid' || sec === actionSec) return;
        var h = sec.querySelector('h2, h3, legend');
        if (!h) return;
        var txt = h.textContent.trim().toLowerCase();
        if (txt.indexOf('cópia de segurança') !== -1 || txt.indexOf('copia de seguridad') !== -1 ||
            txt.indexOf('restauração') !== -1 || txt.indexOf('restauración') !== -1 ||
            txt.indexOf('gravar uma nova') !== -1 || txt.indexOf('grabar una nueva') !== -1 ||
            txt.indexOf('salve o conteúdo') !== -1 || txt.indexOf('backup') !== -1 ||
            txt.indexOf('flash new') !== -1 || txt.indexOf('save mtdblock') !== -1) {
          sec.style.display = 'none';
        }
      });

      var oldHeader = view.querySelector('h2');
      if (oldHeader && oldHeader.textContent.toLowerCase().indexOf('flash') !== -1) {
        oldHeader.style.display = 'none';
      }
    },

    transformSystemReboot: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-reboot-card')) return;

      var rebootBtn = view.querySelector('button.cbi-button-action, button.cbi-button, input[type="submit"]');
      if (!rebootBtn) return;

      var card = document.createElement('div');
      card.id = 'ark-reboot-card';
      card.className = 'ark-action-card';
      card.style.maxWidth = '640px';
      card.style.margin = '20px auto';
      card.style.borderTop = '3px solid #3b82f6';
      card.innerHTML = '<div class="ark-action-header"><span class="ark-action-icon" style="background:rgba(59,130,246,0.15);color:#60a5fa;font-size:28px;width:52px;height:52px;">🔄</span><div><h3 style="font-size:18px;">' + T('Reinicialização Segura', 'Safe Reboot', 'Reinicio Seguro') + '</h3><span style="font-size:12px;color:#94a3b8;">' + T('Reiniciar o sistema com segurança', 'Restart the router safely', 'Reiniciar el sistema con seguridad') + '</span></div></div><div style="background:rgba(255,255,255,0.04);border:1px solid rgba(255,255,255,0.08);border-radius:10px;padding:14px;margin:14px 0;"><div style="font-weight:700;margin-bottom:8px;font-size:13px;color:#f8fafc;">' + T('Durante a reinicialização:', 'During reboot:', 'Durante el reinicio:') + '</div><ul style="margin:0;padding-left:18px;font-size:12px;color:#94a3b8;line-height:1.7;"><li>⏱️ <strong>' + T('Tempo', 'Time', 'Tiempo') + '</strong>: ' + T('~60–75 segundos.', '~60–75 seconds.', '~60–75 segundos.') + '</li><li>📶 <strong>' + T('Conexões', 'Connections', 'Conexiones') + '</strong>: ' + T('Wi-Fi e cabos cairão brevemente.', 'Wi-Fi and wired links will drop briefly.', 'Wi-Fi y cable se interrumpirán brevemente.') + '</li><li>🛡️ <strong>' + T('Integridade', 'Safety', 'Integridad') + '</strong>: ' + T('Nenhuma configuração será perdida.', 'No saved settings will be lost.', 'No se perderá ninguna configuración.') + '</li></ul></div><div class="ark-action-btn-wrap" id="ark-reboot-btn-slot"></div>';

      var form = rebootBtn.closest('form');
      var target = view.querySelector('.cbi-map, h2') || view.firstChild;
      if (target && target.parentNode) {
        target.parentNode.insertBefore(card, target);
      } else {
        view.insertBefore(card, view.firstChild);
      }

      if (form && form !== card && !card.contains(form)) {
        card.querySelector('#ark-reboot-btn-slot').appendChild(form);
      } else if (!card.contains(rebootBtn)) {
        card.querySelector('#ark-reboot-btn-slot').appendChild(rebootBtn);
      }

      var oldHeaders = view.querySelectorAll('h2, p');
      oldHeaders.forEach(function(h) {
        if (!h.closest('#ark-reboot-card')) h.style.display = 'none';
      });
    },

    transformNetworkDiagnostics: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-diag-grid-container')) return;

      var table = view.querySelector('.table');
      if (!table) return;

      var cells = table.querySelectorAll('.td.left');
      if (cells.length < 3) return;

      var grid = document.createElement('div');
      grid.id = 'ark-diag-grid-container';
      grid.className = 'ark-diag-grid';

      var pingCard = document.createElement('div');
      pingCard.className = 'ark-diag-card';
      pingCard.innerHTML = '<div class="ark-diag-card-title"><span>📡</span> ' + T('Ping (Latência)', 'Ping (Latency)', 'Ping (Latencia)') + '</div><div class="ark-diag-card-desc">' + T('Mede conectividade e latência (ms).', 'Measures reachability and latency (ms).', 'Mide conectividad y latencia (ms).') + '</div><div class="ark-preset-pills"><button type="button" class="ark-preset-btn" data-host="8.8.8.8">🌐 Google DNS</button><button type="button" class="ark-preset-btn" data-host="1.1.1.1">⚡ Cloudflare</button><button type="button" class="ark-preset-btn" data-host="openwrt.org">🐧 OpenWrt</button><button type="button" class="ark-preset-btn" data-host="registro.br">🇧🇷 Registro.br</button></div><div id="ark-ping-slot"></div>';

      var traceCard = document.createElement('div');
      traceCard.className = 'ark-diag-card';
      traceCard.innerHTML = '<div class="ark-diag-card-title"><span>🗺️</span> ' + T('Traceroute (Rotas)', 'Traceroute (Hops)', 'Traceroute (Rutas)') + '</div><div class="ark-diag-card-desc">' + T('Mapeia os saltos até o destino.', 'Maps network hops to destination.', 'Mapea los saltos hasta el destino.') + '</div><div id="ark-trace-slot" style="margin-top:auto;"></div>';

      var nsCard = document.createElement('div');
      nsCard.className = 'ark-diag-card';
      nsCard.innerHTML = '<div class="ark-diag-card-title"><span>🔍</span> ' + T('Consulta DNS (Nslookup)', 'DNS Lookup (Nslookup)', 'Consulta DNS (Nslookup)') + '</div><div class="ark-diag-card-desc">' + T('Resolve domínios em IPs.', 'Resolves domains to IP addresses.', 'Resuelve dominios en IPs.') + '</div><div id="ark-ns-slot" style="margin-top:auto;"></div>';

      grid.appendChild(pingCard);
      grid.appendChild(traceCard);
      grid.appendChild(nsCard);

      table.parentNode.insertBefore(grid, table);

      pingCard.querySelector('#ark-ping-slot').appendChild(cells[0]);
      traceCard.querySelector('#ark-trace-slot').appendChild(cells[1]);
      nsCard.querySelector('#ark-ns-slot').appendChild(cells[2]);
      table.style.display = 'none';

      var pingInput = pingCard.querySelector('input[type="text"]');
      pingCard.querySelectorAll('.ark-preset-btn').forEach(function(btn) {
        btn.addEventListener('click', function(e) {
          e.preventDefault();
          if (pingInput) {
            pingInput.value = this.getAttribute('data-host');
            pingInput.focus();
          }
        });
      });
    },

    transformNetworkRoutes: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;

      var map = document.getElementById('cbi-network');
      if (map) {
        map.style.setProperty('max-width', '100%', 'important');
        map.style.setProperty('box-sizing', 'border-box', 'important');
      }

      var secList = view.querySelectorAll('.cbi-section.cbi-tblsection');
      secList.forEach(function(sec) {
        sec.style.setProperty('overflow-x', 'auto', 'important');
        sec.style.setProperty('max-width', '100%', 'important');
        sec.style.setProperty('box-sizing', 'border-box', 'important');

        if (!sec.querySelector('.ark-table-swipe-hint')) {
          var hint = document.createElement('div');
          hint.className = 'ark-table-swipe-hint';
          hint.style.cssText = 'margin-bottom: 8px;';
          hint.textContent = '↔ ' + T('Deslize para ver métrica, tabela e ações', 'Swipe table to view metric, table & actions', 'Deslice para ver métrica, tabla y acciones');
          var tbl = sec.querySelector('table, .table');
          if (tbl) {
            sec.insertBefore(hint, tbl);
          }
        }
      });
    },

    transformNetworkWireless: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view) return;

      var wifiSec = document.getElementById('cbi-wireless-wifi-device');
      if (!wifiSec) return;

      var table = wifiSec.querySelector('.table.cbi-section-table, table.cbi-section-table');
      if (!table) return;

      var dash = document.getElementById('ark-wireless-dashboard');
      if (!dash) {
        dash = document.createElement('div');
        dash.id = 'ark-wireless-dashboard';
        dash.innerHTML = '<div class="ark-wireless-grid" id="ark-wireless-grid"></div>';
        table.parentNode.insertBefore(dash, table);
      }

      var grid = document.getElementById('ark-wireless-grid') || dash;

      function getOrCreateRadioCard(rKey, titleText, cardClass) {
        var cardId = 'ark-radio-' + rKey + '-card';
        var card = document.getElementById(cardId);
        if (!card) {
          card = document.createElement('div');
          card.id = cardId;
          card.className = 'ark-radio-card ' + cardClass;
          card.innerHTML = '<div class="ark-radio-header"><div class="ark-radio-title-wrap"><h3>' + titleText + '</h3><div class="ark-radio-meta" id="ark-r' + rKey + '-meta">' + T('Identificando hardware...', 'Identifying hardware...', 'Identificando hardware...') + '</div><div class="ark-radio-badges" id="ark-r' + rKey + '-badges"><span class="ark-chip primary" id="ark-r' + rKey + '-chan-chip">' + T('Canal --', 'Channel --', 'Canal --') + '</span><span class="ark-chip info" id="ark-r' + rKey + '-bitrate-chip" style="display:none;"></span><span class="ark-chip online" id="ark-r' + rKey + '-status-chip">🟢 ' + T('Rádio Ativo', 'Radio Active', 'Radio Activa') + '</span></div></div><div class="ark-radio-actions" id="ark-r' + rKey + '-actions"></div></div><div style="font-size:12px;font-weight:700;color:#94a3b8;margin-top:8px;">' + T('Redes Wi-Fi Transmitidas:', 'Broadcasted Wi-Fi Networks:', 'Redes Wi-Fi Transmitidas:') + '</div><div class="ark-ssid-list" id="ark-r' + rKey + '-ssids"></div>';
          grid.appendChild(card);
        }
        return card;
      }

      var rows = table.querySelectorAll('.tr.cbi-section-table-row, tr.cbi-section-table-row');
      var currentRadio = null;
      var currentRadioSid = null;
      var usedKeys = {};
      var activeCardIds = {};

      rows.forEach(function(r) {
        var sid = r.getAttribute('data-sid') || '';
        var isRadio = (/^radio\d+$/i.test(sid) || /^wifi\d+$/i.test(sid) || (sid.indexOf('radio') === 0 && sid.indexOf('_') === -1) || (sid.indexOf('wifi') === 0 && !sid.startsWith('wifinet')));

        if (isRadio) {
          var rowText = (r.textContent || '');
          var rowLower = rowText.toLowerCase();

          var rKey = '2g';
          var titleText = '<span>📡</span> ' + T('Rádio 2.4 GHz (Longo Alcance)', '2.4 GHz Radio (Long Range)', 'Radio 2.4 GHz (Largo Alcance)');
          var cardClass = 'radio-2g';

          var has2gFreq = /\b2\.4[0-9]*\s*ghz\b/i.test(rowLower) || rowLower.indexOf('2.4ghz') !== -1 || rowLower.indexOf('2.4 ghz') !== -1 || /802\.11[a-z/]*b\/g/i.test(rowLower);
          var has6gFreq = /\b(?:5\.9[2-9][0-9]|6\.[0-9]+)\s*ghz\b/i.test(rowLower) || rowLower.indexOf('6ghz') !== -1 || rowLower.indexOf('6 ghz') !== -1;
          var has5gFreq = /\b5\.[1-8][0-9]*\s*ghz\b/i.test(rowLower) || rowLower.indexOf('5ghz') !== -1 || rowLower.indexOf('5 ghz') !== -1 || /channel:\s*(3[6-9]|[4-9][0-9]|1[0-9]{2})\b/i.test(rowLower) || rowLower.indexOf('ac/ax/n') !== -1 || rowLower.indexOf('ax/ac/n') !== -1 || rowLower.indexOf('ac/an') !== -1;

          if (has6gFreq || (!has2gFreq && !has5gFreq && (sid === 'wifi2' || sid === 'radio2'))) {
            rKey = '6g';
            titleText = '<span>⚡</span> ' + T('Rádio 6 GHz (Ultra Velocidade)', '6 GHz Radio (Ultra Speed)', 'Radio 6 GHz (Ultra Velocidad)');
            cardClass = 'radio-6g';
          } else if (!has2gFreq && (has5gFreq || sid === 'wifi1' || sid === 'radio1')) {
            rKey = '5g';
            titleText = '<span>⚡</span> ' + T('Rádio 5 GHz (Alta Velocidade)', '5 GHz Radio (High Speed)', 'Radio 5 GHz (Alta Velocidad)');
            cardClass = 'radio-5g';
          }

          if (usedKeys[rKey] && usedKeys[rKey] !== sid) {
            rKey = rKey + '-2';
            titleText = '<span>⚡</span> ' + T('Rádio ', 'Radio ', 'Radio ') + rKey.toUpperCase() + T(' (Secundário/Gaming)', ' (Secondary/Gaming)', ' (Secundario/Gaming)');
          }

          usedKeys[rKey] = sid;
          currentRadio = rKey;
          currentRadioSid = sid;
          activeCardIds['ark-radio-' + rKey + '-card'] = true;

          getOrCreateRadioCard(rKey, titleText, cardClass);

          var ssidListEl = document.getElementById('ark-r' + currentRadio + '-ssids');
          if (ssidListEl) ssidListEl.innerHTML = '';

          // Mapeamento dinâmico de hardware e velocidade teórica
          var metaEl = document.getElementById('ark-r' + currentRadio + '-meta');
          if (metaEl) {
            var upToStr = T('Até ', 'Up to ', 'Hasta ');
            var isQcaQsdk = (sid === 'wifi0' || sid === 'wifi1' || sid === 'wifi2' || rowLower.indexOf('ipq5332') !== -1 || (rowLower.indexOf('generic 802.11') !== -1 && sid.indexOf('wifi') === 0));

            if (isQcaQsdk) {
              if (currentRadio.indexOf('6g') !== -1) {
                metaEl.textContent = 'Qualcomm Wi-Fi 7 (802.11be/ax) • 6 GHz (320 MHz) • ' + upToStr + '5764 Mbps';
              } else if (currentRadio.indexOf('5g') !== -1) {
                metaEl.textContent = 'Qualcomm Wi-Fi 7 (802.11be/ax/ac/n) • 5 GHz (160 MHz) • ' + upToStr + '4324 Mbps';
              } else {
                metaEl.textContent = 'Qualcomm Wi-Fi 7 (802.11be/ax/b/g/n) • 2.4 GHz • ' + upToStr + '688 Mbps';
              }
            } else if (rowText.indexOf('MT7986') !== -1 || rowText.indexOf('mt7986') !== -1) {
              if (currentRadio.indexOf('5g') !== -1) {
                metaEl.textContent = 'MediaTek MT7986 (Filogic 830) • Wi-Fi 6 (802.11ax/ac/n) • ' + upToStr + '2402 Mbps';
              } else {
                metaEl.textContent = 'MediaTek MT7986 (Filogic 830) • Wi-Fi 6 (802.11ax/b/g/n) • ' + upToStr + '574 Mbps';
              }
            } else if (rowText.indexOf('QCA9880') !== -1) {
              metaEl.textContent = 'Qualcomm Atheros QCA9880 • 802.11ac/an • ' + upToStr + '1300 Mbps';
            } else if (rowText.indexOf('QCA9558') !== -1) {
              metaEl.textContent = 'Qualcomm Atheros QCA9558 • 802.11bgn • ' + upToStr + '450 Mbps';
            } else {
              var mDev = rowText.match(/(MediaTek\s+[A-Za-z0-9]+|Qualcomm\s+[A-Za-z0-9]+|[A-Za-z0-9_-]+\s+802\.11[a-z/]+)/i);
              var devName = mDev ? mDev[1] : sid;
              devName = devName.replace(/^(?:wifi|radio)\d+/i, '').replace(/Device$/i, '').trim();
              if (!devName || devName.indexOf('Generic') === 0) {
                devName = (currentRadio.indexOf('6g') !== -1 ? 'Wi-Fi 7 / 6E (802.11be/ax)' : (currentRadio.indexOf('5g') !== -1 ? 'Wi-Fi 6 / 5 (802.11ax/ac/n)' : 'Wi-Fi 6 / 4 (802.11ax/b/g/n)'));
              }
              metaEl.textContent = devName + ' • Wi-Fi ' + (currentRadio.indexOf('6g') !== -1 ? '6 GHz' : (currentRadio.indexOf('5g') !== -1 ? '5 GHz' : '2.4 GHz'));
            }
          }

          // Badges dinâmicos de Canal, Frequência, Bitrate e Status
          var chanMatch = rowText.match(/Channel:\s*([0-9]+)(?:\s*\(([^)]+)\))?/i);
          var bitMatch = rowText.match(/Bitrate:\s*([0-9.]+\s*[M|G]bit\/s)/i);

          var chanBadge = document.getElementById('ark-r' + currentRadio + '-chan-chip');
          if (chanBadge && chanMatch) {
            var ch = chanMatch[1];
            var f = chanMatch[2] ? ' (' + chanMatch[2] + ')' : '';
            chanBadge.textContent = T('Canal ', 'Channel ', 'Canal ') + ch + f;
          }

          var bitBadge = document.getElementById('ark-r' + currentRadio + '-bitrate-chip');
          if (bitBadge) {
            if (bitMatch) {
              bitBadge.style.display = 'inline-flex';
              bitBadge.textContent = '⚡ ' + bitMatch[1];
            } else {
              bitBadge.style.display = 'none';
            }
          }

          var statusBadge = document.getElementById('ark-r' + currentRadio + '-status-chip');
          if (statusBadge) {
            var isOff = (rowLower.indexOf('disabled') !== -1 || rowLower.indexOf('desativado') !== -1 || (chanMatch && chanMatch[1] === '0'));
            if (isOff) {
              statusBadge.className = 'ark-chip offline';
              statusBadge.textContent = '🔴 ' + T('Rádio Desativado', 'Radio Disabled', 'Radio Desactivada');
            } else {
              statusBadge.className = 'ark-chip online';
              statusBadge.textContent = '🟢 ' + T('Rádio Ativo', 'Radio Active', 'Radio Activa');
            }
          }

          // Botões de ação do rádio
          var actions = r.querySelector('.cbi-section-actions');
          var targetSlot = document.getElementById('ark-r' + currentRadio + '-actions');
          if (actions && targetSlot && targetSlot.children.length === 0) {
            var btns = actions.querySelectorAll('button, input[type="button"], a.cbi-button');
            btns.forEach(function(b) {
              var clone = b.cloneNode(true);
              clone.addEventListener('click', function(e) { e.preventDefault(); b.click(); });
              targetSlot.appendChild(clone);
            });
          }
        } else if (currentRadio) {
          var statDiv = r.querySelector('[data-name="_stat"]') || r;
          var ssidText = 'Wi-Fi';
          var statTxt = statDiv.textContent || '';
          var mSsid = statTxt.match(/SSID:\s*([^|\n\r]+?)(?:\s*(?:\||BSSID|Mode:|$))/i);
          if (mSsid) ssidText = mSsid[1].trim().replace(/^["']|["']$/g, '');

          var mMode = statTxt.match(/Mode:\s*(Master|Client|Mesh|Ad-Hoc|AP|[A-Za-z]+)/i);
          var modeText = mMode ? mMode[1].replace(/BSSID.*/i, '').trim() : T('Ponto de Acesso', 'Access Point', 'Punto de Acceso');
          if (modeText.toLowerCase() === 'master') modeText = T('Ponto de Acesso (Master)', 'Access Point (Master)', 'Punto de Acceso (Master)');

          var mEnc = statTxt.match(/Encryption:\s*([^|\n\r]+?)(?:\s*(?:Desativar|Editar|Remover|Disable|Edit|Remove|Desactivar|Eliminar)|$)/i);
          var encText = mEnc ? mEnc[1].replace(/BSSID:[^|]+\|?/i, '').trim() : 'WPA2/WPA3 PSK';

          var mSig = statTxt.match(/(-?[0-9]+(?:\/-?[0-9]+)?\s*dBm)/i);
          var sigText = mSig ? (T(' • Sinal: ', ' • Signal: ', ' • Señal: ') + mSig[1]) : '';

          var actionsCell = r.querySelector('.cbi-section-actions');

          var ssidCard = document.createElement('div');
          ssidCard.className = 'ark-ssid-card';

          var info = document.createElement('div');
          info.className = 'ark-ssid-info';

          var icon = document.createElement('div');
          icon.className = 'ark-ssid-icon';
          icon.textContent = '📶';

          var details = document.createElement('div');
          details.className = 'ark-ssid-details';

          var strong = document.createElement('strong');
          strong.textContent = ssidText;

          var span = document.createElement('span');
          span.textContent = T('Modo ', 'Mode: ', 'Modo ') + modeText + ' • ' + encText + sigText;

          details.appendChild(strong);
          details.appendChild(span);
          info.appendChild(icon);
          info.appendChild(details);

          var actWrap = document.createElement('div');
          actWrap.className = 'ark-ssid-actions';

          ssidCard.appendChild(info);
          ssidCard.appendChild(actWrap);
          if (actionsCell) {
            var sbtns = actionsCell.querySelectorAll('button, input[type="button"], a.cbi-button');
            sbtns.forEach(function(sb) {
              var sclone = sb.cloneNode(true);
              sclone.addEventListener('click', function(e) { e.preventDefault(); sb.click(); });
              actWrap.appendChild(sclone);
            });
          }

          var ssidList = document.getElementById('ark-r' + currentRadio + '-ssids');
          if (ssidList) ssidList.appendChild(ssidCard);
        }
      });

      grid.querySelectorAll('.ark-radio-card').forEach(function(cardEl) {
        if (cardEl.id && !activeCardIds[cardEl.id]) {
          cardEl.remove();
        }
      });

      table.style.setProperty('display', 'none', 'important');
      var oldSearch = wifiSec.querySelector('.ark-table-search-bar');
      if (oldSearch) oldSearch.style.display = 'none';

      // Associated Stations Table Mobile Container
      var assocTable = document.getElementById('wifi_assoclist_table');
      if (assocTable && !document.getElementById('ark-assoclist-container')) {
        var assocCard = document.createElement('div');
        assocCard.id = 'ark-assoclist-container';
        assocCard.className = 'cbi-section ark-assoclist-card';

        var prevH3 = null;
        var prevNode = assocTable.previousElementSibling;
        while (prevNode) {
          if (prevNode.tagName === 'H3') {
            prevH3 = prevNode;
            break;
          }
          prevNode = prevNode.previousElementSibling;
        }

        var titleStr = T('Dispositivos Conectados no Wi-Fi', 'Associated Stations (Connected Devices)', 'Dispositivos Conectados (Wi-Fi)');
        if (prevH3) {
          prevH3.style.display = 'none';
        }

        var aHeader = document.createElement('div');
        aHeader.className = 'ark-assoclist-header';
        aHeader.innerHTML = '<div class="ark-assoclist-title-wrap"><h3>📶 ' + titleStr + '</h3><span class="ark-chip primary" id="ark-assoclist-count">' + T('Buscando...', 'Scanning...', 'Escaneando...') + '</span></div><div class="ark-table-swipe-hint">↔ ' + T('Deslize para ver sinal e taxas', 'Swipe table to view signal & rates', 'Deslice para ver señal y tasas') + '</div>';

        var respWrap = document.createElement('div');
        respWrap.className = 'ark-table-responsive';

        assocCard.appendChild(aHeader);
        assocCard.appendChild(respWrap);

        assocTable.parentNode.insertBefore(assocCard, assocTable);
        respWrap.appendChild(assocTable);
      }

      var assocCountBadge = document.getElementById('ark-assoclist-count');
      if (assocCountBadge && assocTable) {
        var numRows = assocTable.querySelectorAll('.tr:not(.table-titles), tr:not(.table-titles)').length;
        var emptyNotice = assocTable.querySelector('.spinning, em');
        if (emptyNotice || numRows === 0) {
          assocCountBadge.textContent = T('Carregando...', 'Loading...', 'Cargando...');
        } else {
          assocCountBadge.textContent = numRows + ' ' + (numRows === 1 ? T('dispositivo', 'device', 'dispositivo') : T('dispositivos', 'devices', 'dispositivos'));
        }
      }
    },

    transformNetworkInterfaces: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-iface-grid')) return;

      var ifaceSec = document.getElementById('cbi-network-interface');
      if (!ifaceSec) return;

      var table = ifaceSec.querySelector('.table.cbi-section-table');
      if (!table) return;

      var grid = document.createElement('div');
      grid.id = 'ark-iface-grid';
      grid.className = 'ark-iface-grid';

      var rows = table.querySelectorAll('.tr.cbi-section-table-row, tr.cbi-section-table-row');
      rows.forEach(function(r) {
        var sid = r.getAttribute('data-sid') || '';
        var name = sid.toUpperCase();
        var icon = (sid.indexOf('wan') !== -1) ? '⚡' : '🏠';
        var cardClass = (sid.indexOf('wan6') !== -1) ? 'wan6' : ((sid.indexOf('wan') !== -1) ? 'wan' : 'lan');

        var desc = r.querySelector('[id$="-ifc-description"]');
        var descHTML = desc ? desc.innerHTML : '';

        // Extract metadata cleanly via HTML tags (multilingual PT-BR / EN / ES)
        var protoMatch = descHTML.match(/<strong>(?:Protocolo|Protocol):\s*<\/strong>\s*([^<]+)/i);
        var proto = protoMatch ? protoMatch[1].trim() : (sid.indexOf('wan') !== -1 ? 'DHCP' : 'Static');

        var ipMatch = descHTML.match(/<strong>IPv4:\s*<\/strong>\s*([^<]+)/i);
        var ip = ipMatch ? ipMatch[1].trim() : 'DHCP';

        var macMatch = descHTML.match(/<strong>MAC:\s*<\/strong>\s*([0-9a-f:]{17})/i);
        var mac = macMatch ? macMatch[1].toUpperCase() : '';

        var devBox = r.querySelector('.ifacebox-body small');
        var device = devBox ? devBox.textContent.trim() : (sid === 'lan' ? 'br-lan' : 'wan');

        var rxMatch = descHTML.match(/<strong>RX:\s*<\/strong>\s*([^<]+)/i);
        var txMatch = descHTML.match(/<strong>TX:\s*<\/strong>\s*([^<]+)/i);
        var rx = rxMatch ? rxMatch[1].trim().replace(/\([^\)]+\)/, '').trim() : '0 B';
        var tx = txMatch ? txMatch[1].trim().replace(/\([^\)]+\)/, '').trim() : '0 B';

        var upMatch = descHTML.match(/<strong>(?:Tempo de atividade|Uptime|Tiempo de actividad):\s*<\/strong>\s*([^<]+)/i);
        var uptime = upMatch ? upMatch[1].trim() : T('Ativo', 'Active', 'Activo');

        // Extract member devices cleanly from tooltip containers (multilingual PT/EN/ES)
        var ifaceBody = r.querySelector('.ifacebox-body');
        var memberBadgesHTML = '';
        var connTxt = T('● Conectado', '● Connected', '● Conectado');
        if (ifaceBody) {
          var ttList = ifaceBody.querySelectorAll('.cbi-tooltip-container');
          ttList.forEach(function(tt) {
            var th = tt.innerHTML;
            var tm = th.match(/<strong>(?:Tipo|Type):\s*<\/strong>\s*([^<]+)/i);
            var dm = th.match(/<strong>(?:Dispositivo|Device):\s*<\/strong>\s*([^<]+)/i);
            var cm = th.match(/<strong>(?:Conectado|Connected):\s*<\/strong>\s*([^<]+)/i);
            var mm = th.match(/<strong>MAC:\s*<\/strong>\s*([0-9a-f:]{17})/i);

            var devName = dm ? dm[1].trim() : '';
            var devType = tm ? tm[1].trim() : '';
            var isConnected = cm ? /^(sim|yes|s[íi])$/i.test(cm[1].trim()) : false;
            var subMac = mm ? mm[1].trim() : '';

            if (devName) {
              var devIcon = '🔌';
              var friendlyName = devName;
              if (devName.indexOf('radio0') !== -1) {
                devIcon = '📶';
                friendlyName = 'Wi-Fi 2.4 GHz';
              } else if (devName.indexOf('radio1') !== -1) {
                devIcon = '📶';
                friendlyName = 'Wi-Fi 5 GHz';
              } else if (devName.indexOf('eth0.1') !== -1) {
                devIcon = '🔌';
                friendlyName = T('Portas LAN (Cabo)', 'LAN Ports (Wired)', 'Puertos LAN (Cable)');
              } else if (devName.indexOf('eth0.2') !== -1) {
                devIcon = '🌐';
                friendlyName = T('Porta WAN (Internet)', 'WAN Port (Internet)', 'Puerto WAN (Internet)');
              } else if (/ponte|bridge|puente/i.test(devType)) {
                devIcon = '🌉';
                friendlyName = T('Ponte de Rede (', 'Network Bridge (', 'Puente de Red (') + devName + ')';
              }

              var dotClass = isConnected ? 'online' : 'offline';
              var dotText = isConnected ? connTxt : T('○ Standby', '○ Standby', '○ En espera');
              var badgeActive = isConnected ? 'active' : '';

              memberBadgesHTML += '<span class="ark-member-badge ' + badgeActive + '" title="' + escHtml(devName + ' (' + devType + ')' + (subMac ? ' - MAC: ' + subMac : '')) + '"><span class="icon">' + devIcon + '</span><span class="name"><strong>' + escHtml(friendlyName) + '</strong></span><span class="dot ' + dotClass + '">' + dotText + '</span></span>';
            }
          });
        }

        // If no subdevices extracted, provide default chip using actual device name
        if (!memberBadgesHTML) {
          var defIcon = (sid.indexOf('wan') !== -1) ? '🌐' : '🔌';
          var defLabel = (sid.indexOf('wan') !== -1)
            ? (T('Porta WAN (', 'WAN Port (', 'Puerto WAN (') + device + ')')
            : (T('Porta LAN (', 'LAN Port (', 'Puerto LAN (') + device + ')');
          memberBadgesHTML = '<span class="ark-member-badge active"><span class="icon">' + defIcon + '</span><span class="name"><strong>' + escHtml(defLabel) + '</strong></span><span class="dot online">' + connTxt + '</span></span>';
        }

        var card = document.createElement('div');
        card.className = 'ark-iface-card ' + escHtml(cardClass);
        card.innerHTML = '<div class="ark-iface-head"><div class="ark-iface-name"><span>' + icon + '</span> ' + escHtml(name) + '</div><div class="ark-iface-chips"><span class="ark-chip online" style="font-size:11px;">🟢 ' + escHtml(uptime) + '</span><span class="ark-chip proto">🏷️ ' + escHtml(proto) + '</span></div></div><div class="ark-iface-stats"><div class="ark-iface-stat-tile"><span class="label">' + T('Endereço IPv4:', 'IPv4 Address:', 'Dirección IPv4:') + '</span><span class="val" style="color:#60a5fa;font-size:14px;">' + escHtml(ip) + '</span></div><div class="ark-iface-stat-tile"><span class="label">' + T('Dispositivo Principal / MAC:', 'Main Device / MAC:', 'Dispositivo Principal / MAC:') + '</span><span class="val">' + escHtml(device) + (mac ? ' <span style="font-size:10px;color:var(--ark-text-dim);">(' + escHtml(mac) + ')</span>' : '') + '</span></div><div class="ark-iface-stat-tile"><span class="label">' + T('Download Total (RX):', 'Total Download (RX):', 'Descarga Total (RX):') + '</span><span class="val" style="color:#34d399;">⬇️ ' + escHtml(rx) + '</span></div><div class="ark-iface-stat-tile"><span class="label">' + T('Upload Total (TX):', 'Total Upload (TX):', 'Subida Total (TX):') + '</span><span class="val" style="color:#a78bfa;">⬆️ ' + escHtml(tx) + '</span></div></div><div class="ark-iface-members"><div class="ark-iface-members-title">' + T('Portas e Dispositivos Físicos Vinculados:', 'Linked Physical Ports & Devices:', 'Puertos y Dispositivos Físicos Vinculados:') + '</div><div class="ark-iface-member-list">' + memberBadgesHTML + '</div></div><div class="ark-iface-actions"></div>';

        var actWrap = card.querySelector('.ark-iface-actions');
        var actions = r.querySelector('.cbi-section-actions');
        if (actions) {
          var btns = actions.querySelectorAll('button');
          var editBtn = null;
          var otherBtns = [];

          btns.forEach(function(b) {
            var bText = (b.textContent || '').trim().toLowerCase();
            if (bText.indexOf('edit') !== -1 || bText.indexOf('editar') !== -1 || b.classList.contains('cbi-button-edit')) {
              editBtn = b;
            } else {
              otherBtns.push(b);
            }
          });

          // 1. Edit button first (styled with cbi-button-apply, triggers native LuCI modal editor)
          if (editBtn) {
            var cloneEdit = document.createElement('button');
            cloneEdit.type = 'button';
            cloneEdit.className = 'cbi-button cbi-button-apply';
            cloneEdit.innerHTML = T('✏️ Editar', '✏️ Edit', '✏️ Editar');
            cloneEdit.title = T('Configurar interface ', 'Configure interface ', 'Configurar interfaz ') + name;
            cloneEdit.addEventListener('click', function(e) {
              e.preventDefault();
              e.stopPropagation();
              editBtn.click();
            });
            actWrap.appendChild(cloneEdit);
          }

          // 2. Other action buttons (Reinicie, Parar, Apagar)
          otherBtns.forEach(function(b) {
            var clone = b.cloneNode(true);
            var bText = (b.textContent || '').trim().toLowerCase();
            if (bText.indexOf('reinic') !== -1 || bText.indexOf('restart') !== -1) {
              clone.innerHTML = T('🔄 Reiniciar', '🔄 Restart', '🔄 Reiniciar');
            } else if (bText.indexOf('parar') !== -1 || bText.indexOf('stop') !== -1 || bText.indexOf('detener') !== -1) {
              clone.innerHTML = T('⏹️ Parar', '⏹️ Stop', '⏹️ Detener');
            } else if (bText.indexOf('apagar') !== -1 || bText.indexOf('delete') !== -1 || bText.indexOf('eliminar') !== -1) {
              clone.innerHTML = T('🗑️ Apagar', '🗑️ Delete', '🗑️ Eliminar');
            }
            clone.addEventListener('click', function(e) {
              e.preventDefault();
              b.click();
            });
            actWrap.appendChild(clone);
          });
        }

        grid.appendChild(card);
      });

      table.parentNode.insertBefore(grid, table);
      table.style.setProperty('display', 'none', 'important');
      table.classList.add('ark-hidden-table');

      if (table.parentElement) {
        var oldHeader = table.parentElement.querySelector('h3, legend');
        if (oldHeader && oldHeader.textContent.toLowerCase().indexOf('interface') !== -1) {
          oldHeader.style.display = 'none';
        }
      }
    },

    transformSystemAdmin: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-admin-card')) return;

      var pwSection = document.getElementById('cbi-json-password');
      if (!pwSection) return;

      var pw1 = document.getElementById('cbi-json-password-pw1');
      var pw2 = document.getElementById('cbi-json-password-pw2');
      if (!pw1 || !pw2) return;

      var title = T('Credenciais de Acesso do Administrador (Root)', 'Administrator Access Credentials (Root)', 'Credenciales de Acceso del Administrador (Root)');
      var desc = T('Altere a senha de acesso da conta "root". Esta mesma senha é exigida para o painel Web e para conexão SSH segura.', 'Change the access password for the "root" account. The same password is required for the Web panel and secure SSH connections.', 'Cambie la contraseña de la cuenta "root". Se requiere para el panel Web y terminal SSH seguro.');

      var card = document.createElement('div');
      card.id = 'ark-admin-card';
      card.className = 'ark-admin-card';
      card.innerHTML = '<div class="ark-admin-card-head"><div class="icon">🔐</div><div><h3>' + title + '</h3><p>' + desc + '</p></div></div><div class="ark-grid-2" id="ark-pw-grid-slot"></div>';

      pwSection.parentNode.insertBefore(card, pwSection);

      var slot = card.querySelector('#ark-pw-grid-slot');
      slot.appendChild(pw1);
      slot.appendChild(pw2);

      var lbl2 = pw2.querySelector('label');
      if (lbl2 && (lbl2.textContent.trim() === 'Confirmation' || lbl2.textContent.trim() === 'Confirmation:')) {
        lbl2.textContent = T('Confirmar Senha', 'Confirmation', 'Confirmar Contraseña');
      }

      var legacyDescrs = card.querySelectorAll('.cbi-value-description');
      legacyDescrs.forEach(function(d) {
        d.style.setProperty('display', 'none', 'important');
      });

      var oldMapDescr = view.querySelector('.cbi-map-descr');
      if (oldMapDescr) oldMapDescr.style.display = 'none';
    },

    transformSystemLeds: function() {
      var view = document.getElementById('view') || document.getElementById('maincontent');
      if (!view || document.getElementById('ark-led-control-center')) return;

      var table = view.querySelector('.table, table.cbi-section-table');
      if (!table) return;

      var swatches = [
        ['#00FF00', '#000', T('Verde', 'Green', 'Verde')],
        ['#00E5FF', '#000', T('Ciano', 'Cyan', 'Cian')],
        ['#3B82F6', '#fff', T('Azul', 'Blue', 'Azul')],
        ['#8B5CF6', '#fff', T('Roxo', 'Purple', 'Morado')],
        ['#EC4899', '#fff', T('Rosa', 'Pink', 'Rosa')],
        ['#F59E0B', '#000', T('Âmbar', 'Amber', 'Ámbar')],
        ['#EF4444', '#fff', T('Vermelho', 'Red', 'Rojo')],
        ['#FFFFFF', '#000', T('Branco', 'White', 'Blanco')]
      ];
      var swatchHtml = swatches.map(function(s) {
        return '<button type="button" class="ark-color-swatch-btn" data-color="' + s[0] + '" style="background:' + s[0] + ';color:' + s[1] + ';" title="' + s[2] + ' (' + s[0] + ')">' + s[2] + '</button>';
      }).join('');

      var presetList = [
        ['smart', T('🟢 Internet Conectada (Verde Fixo)', '🟢 Internet Connected (Solid Green)', '🟢 Internet Conectada (Verde Fijo)'), T('LED verde fixo quando online, sem piscar.', 'Solid green LED when online, no flashing.', 'LED verde fijo al estar en línea, sin parpadeo.')],
        ['night', T('🌙 Modo Noturno (Desligado)', '🌙 Night Mode (All Off)', '🌙 Modo Nocturno (Apagado)'), T('Apaga todos os LEDs frontais.', 'Turns off all front LEDs.', 'Apaga todos los LEDs frontales.')],
        ['default', T('↺ Padrão de Fábrica', '↺ Factory Defaults', '↺ Valores de Fábrica'), T('Restaura gatilhos originais dos LEDs.', 'Restores original factory LED triggers.', 'Restaura los disparadores originales.')]
      ];
      var presetHtml = presetList.map(function(p) {
        return '<button type="button" class="ark-preset-tile" data-led-preset="' + p[0] + '"><div class="ark-preset-tile-title">' + p[1] + '</div><div class="ark-preset-tile-desc">' + p[2] + '</div></button>';
      }).join('');

      var effLabels = {
        solid: T('Estático', 'Static', 'Estático'),
        breathe: T('Respiração', 'Breathing', 'Respiración'),
        rainbow: T('Arco-Íris', 'Rainbow', 'Arcoíris')
      };
      var spdLabels = {
        slow: T('Lenta', 'Slow', 'Lenta'),
        normal: 'Normal',
        fast: T('Rápida', 'Fast', 'Rápida')
      };
      var hexErrShort = T('Cor HEX inválida (use #RRGGBB)', 'Invalid HEX color (use #RRGGBB)', 'Color HEX no válido (use #RRGGBB)');
      var errApplyPrefix = T('⚠️ Erro ao aplicar: ', '⚠️ Failed to apply: ', '⚠️ Error al aplicar: ');
      var hwPanelTitle = T('LEDs Físicos Frontais', 'Front Panel Physical LEDs', 'LEDs Físicos Frontales');
      var selStyle = 'height:36px;padding:0 10px;border:1px solid rgba(255,255,255,0.25);border-radius:8px;background:rgba(0,0,0,0.4);color:#fff;font-size:12px;cursor:pointer;';

      var container = document.createElement('div');
      container.id = 'ark-led-control-center';
      container.innerHTML = '<div class="ark-presets-box"><div style="display:flex;align-items:center;gap:10px;"><span style="font-size:24px;">💡</span><div><h3 style="margin:0;font-size:16px;color:#fff;">' + T('Perfis Rápidos de LEDs', 'Quick LED Profiles', 'Perfiles Rápidos de LEDs') + '</h3><p style="margin:2px 0 0;font-size:12px;color:var(--ark-text-muted);">' + T('Ajuste os LEDs frontais em 1 clique.', 'Configure front-panel LEDs in 1 click.', 'Ajuste los LEDs frontales en 1 clic.') + '</p></div></div><div class="ark-preset-cards">' + presetHtml + '</div><div id="ark-rgb-picker-section" class="ark-rgb-box" style="display:none;"><div style="display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:10px;"><div style="display:flex;align-items:center;gap:8px;"><span style="font-size:22px;">🎨</span><div><h4 style="margin:0;font-size:14px;color:#fff;">' + T('Cor do LED RGB Frontal', 'Front RGB LED Color', 'Color del LED RGB Frontal') + '</h4><p style="margin:2px 0 0;font-size:12px;color:var(--ark-text-muted);">' + T('Escolha na paleta, cor rápida ou código HEX:', 'Pick from palette, quick swatch, or HEX code:', 'Elija en la paleta, tono rápido o código HEX:') + '</p></div></div><div id="ark-rgb-preview-badge" style="display:flex;align-items:center;gap:8px;padding:5px 12px;background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.12);border-radius:20px;"><span id="ark-rgb-preview-dot" style="width:14px;height:14px;border-radius:50%;background:#00FF00;box-shadow:0 0 10px #00FF00;display:inline-block;transition:all 0.2s ease;"></span><span id="ark-rgb-preview-text" style="font-size:12px;font-weight:700;font-family:monospace;color:#fff;">#00FF00</span></div></div><div style="display:flex;align-items:center;gap:12px;margin-top:12px;flex-wrap:wrap;"><div style="display:flex;align-items:center;gap:8px;"><input type="color" id="ark-rgb-color-native" value="#00ff00" style="width:40px;height:36px;padding:2px;border:1px solid rgba(255,255,255,0.25);border-radius:8px;background:transparent;cursor:pointer;" title="' + T('Abrir paleta de cores', 'Open color picker', 'Abrir paleta de colores') + '"><input type="text" id="ark-rgb-hex-manual" value="#00FF00" maxlength="20" style="width:120px;height:36px;padding:0 10px;border:1px solid rgba(255,255,255,0.25);border-radius:8px;background:rgba(0,0,0,0.3);color:#fff;font-family:monospace;font-weight:700;font-size:13px;text-transform:uppercase;" placeholder="#00FF00"></div><div style="display:flex;align-items:center;gap:6px;"><label for="ark-rgb-effect-select" style="font-size:12px;color:var(--ark-text-muted);font-weight:600;">' + T('Efeito:', 'Effect:', 'Efecto:') + '</label><select id="ark-rgb-effect-select" style="' + selStyle + '"><option value="breathe" selected>🌊 ' + effLabels.breathe + '</option><option value="solid">💡 ' + effLabels.solid + '</option><option value="rainbow">🌈 ' + effLabels.rainbow + '</option></select></div><div id="ark-rgb-speed-group" style="display:flex;align-items:center;gap:6px;"><label for="ark-rgb-speed-select" style="font-size:12px;color:var(--ark-text-muted);font-weight:600;">' + T('Velocidade:', 'Speed:', 'Velocidad:') + '</label><select id="ark-rgb-speed-select" style="' + selStyle + '"><option value="slow">🐢 ' + spdLabels.slow + '</option><option value="normal" selected>⚖️ ' + spdLabels.normal + '</option><option value="fast">⚡ ' + spdLabels.fast + '</option></select></div><button type="button" id="ark-rgb-apply-btn" class="cbi-button cbi-button-apply" style="height:36px;display:flex;align-items:center;gap:6px;font-weight:600;font-size:12px;padding:0 16px;"><span>✨</span> ' + T('Aplicar no LED', 'Apply to LED', 'Aplicar al LED') + '</button></div><div style="display:flex;align-items:center;gap:6px;margin-top:12px;flex-wrap:wrap;"><span style="font-size:11px;color:var(--ark-text-muted);margin-right:4px;">' + T('Cores rápidas:', 'Quick colors:', 'Colores rápidos:') + '</span>' + swatchHtml + '</div></div><div id="ark-led-feedback" style="display:none;margin-top:12px;font-size:12px;font-weight:600;padding:8px 12px;border-radius:6px;"></div></div><div id="ark-led-hardware-header" style="margin:20px 0 10px;font-size:14px;font-weight:700;color:#fff;display:flex;align-items:center;gap:6px;"><span>🎛️</span> <span id="ark-led-hardware-title">' + hwPanelTitle + ':</span></div><div class="ark-led-grid" id="ark-led-tiles"></div>';

      table.parentNode.insertBefore(container, table);

      var hardwareInfo = null;

      var colorNative = container.querySelector('#ark-rgb-color-native');
      var hexManual = container.querySelector('#ark-rgb-hex-manual');
      var previewDot = container.querySelector('#ark-rgb-preview-dot');
      var previewText = container.querySelector('#ark-rgb-preview-text');
      var effectSelect = container.querySelector('#ark-rgb-effect-select');
      var speedSelect = container.querySelector('#ark-rgb-speed-select');
      var speedGroup = container.querySelector('#ark-rgb-speed-group');
      var applyColorBtn = container.querySelector('#ark-rgb-apply-btn');

      function updateEffectUI() {
        var eff = (effectSelect && effectSelect.value) || 'breathe';
        var spd = (speedSelect && speedSelect.value) || 'normal';
        var col = (hexManual && hexManual.value) || (colorNative && colorNative.value) || '#00FF00';

        if (eff === 'solid') {
          if (speedGroup) speedGroup.style.display = 'none';
          if (previewDot) {
            previewDot.className = '';
            previewDot.style.background = col;
            previewDot.style.boxShadow = '0 0 10px ' + col;
          }
          if (previewText) previewText.textContent = col;
        } else if (eff === 'rainbow') {
          if (speedGroup) speedGroup.style.display = 'flex';
          if (previewDot) {
            previewDot.className = 'rainbow speed-' + spd;
            previewDot.style.background = '';
            previewDot.style.boxShadow = '';
          }
          if (previewText) previewText.textContent = T('🌈 ARCO-ÍRIS', '🌈 RAINBOW', '🌈 ARCOÍRIS');
        } else {
          if (speedGroup) speedGroup.style.display = 'flex';
          if (previewDot) {
            previewDot.className = 'breathing speed-' + spd;
            previewDot.style.background = col;
            previewDot.style.boxShadow = '0 0 10px ' + col;
          }
          if (previewText) previewText.textContent = col;
        }
      }

      if (effectSelect) effectSelect.addEventListener('change', updateEffectUI);
      if (speedSelect) speedSelect.addEventListener('change', updateEffectUI);

      function syncColor(val, source) {
        if (!val) return;
        val = String(val).trim();
        var hex = val;
        if (hex.indexOf('#') !== 0 && /^[0-9a-fA-F]{6}$/.test(hex)) {
          hex = '#' + hex;
        }
        if (/^#[0-9a-fA-F]{6}$/.test(hex)) {
          hex = hex.toUpperCase();
          if (hexManual && typeof hexManual.setCustomValidity === 'function') hexManual.setCustomValidity('');
          if (source !== 'native' && colorNative) colorNative.value = hex.toLowerCase();
          if (source !== 'manual' && hexManual) hexManual.value = hex;
          updateEffectUI();
        } else if (source === 'manual' && hexManual) {
          hexManual.value = val;
          if (typeof hexManual.setCustomValidity === 'function') hexManual.setCustomValidity(hexErrShort);
          if (previewText) previewText.textContent = val;
        }
      }

      if (colorNative) {
        colorNative.addEventListener('input', function() { syncColor(this.value, 'native'); });
        colorNative.addEventListener('change', function() { syncColor(this.value, 'native'); });
      }

      if (hexManual) {
        hexManual.addEventListener('input', function() { syncColor(this.value, 'manual'); });
        hexManual.addEventListener('change', function() { syncColor(this.value, 'manual'); });
      }

      container.querySelectorAll('.ark-color-swatch-btn').forEach(function(swatch) {
        swatch.addEventListener('click', function() {
          var c = this.getAttribute('data-color');
          syncColor(c, 'swatch');
        });
      });

      var callExec = (window.L && window.L.rpc) ? window.L.rpc.declare({
        object: 'file',
        method: 'exec',
        params: ['command', 'params']
      }) : null;

      if (applyColorBtn) {
        applyColorBtn.addEventListener('click', function() {
          var rawColor = String((hexManual && hexManual.value) || (colorNative && colorNative.value) || '#00FF00').trim();
          var fb = document.getElementById('ark-led-feedback');
          if (!/^#?[0-9a-fA-F]{6}$/.test(rawColor)) {
            if (hexManual && typeof hexManual.setCustomValidity === 'function') hexManual.setCustomValidity(hexErrShort);
            if (fb) {
              fb.style.display = 'block';
              fb.style.background = 'rgba(239, 68, 68, 0.2)';
              fb.style.color = '#f87171';
              fb.textContent = T('⚠️ Cor HEX inválida. Informe 6 dígitos hexadecimais (ex: #00FF00).', '⚠️ Invalid HEX color. Enter 6 hex digits (e.g., #00FF00).', '⚠️ Color HEX no válido. Ingrese 6 dígitos hexadecimales (ej: #00FF00).');
            }
            return;
          }
          if (hexManual && typeof hexManual.setCustomValidity === 'function') hexManual.setCustomValidity('');
          var chosenColor = (rawColor.charAt(0) === '#' ? rawColor : ('#' + rawColor)).toUpperCase();
          if (hexManual) hexManual.value = chosenColor;
          var chosenEffect = (effectSelect && effectSelect.value) || 'breathe';
          var chosenSpeed = (speedSelect && speedSelect.value) || 'normal';
          var effectLabel = effLabels[chosenEffect] || chosenEffect;
          var speedLabel = spdLabels[chosenSpeed] || chosenSpeed;
          function parseLedActionRes(res) {
            if (!res || res.code !== 0) {
              var detail = (res && ((res.stderr || '').trim() || (res.stdout || '').trim())) || (T('código ', 'code ', 'código ') + (res ? res.code : T('desconhecido', 'unknown', 'desconocido')));
              throw new Error(detail);
            }
            var rawOut = String(res.stdout || '').trim();
            if (rawOut) {
              var lines = rawOut.split(/\r?\n/);
              for (var li = lines.length - 1; li >= 0; li--) {
                var ln = lines[li].trim();
                if (ln.charAt(0) === '{') {
                  try {
                    var parsed = JSON.parse(ln);
                    if (parsed && (parsed.success === false || parsed.ok === false || parsed.error)) {
                      throw new Error(parsed.error || parsed.message || rawOut);
                    }
                    break;
                  } catch (jsonErr) {
                    if (jsonErr && jsonErr.name !== 'SyntaxError') throw jsonErr;
                  }
                }
              }
            }
          }

          if (fb) {
            fb.style.display = 'block';
            fb.style.background = 'rgba(59, 130, 246, 0.15)';
            fb.style.color = '#60a5fa';
            fb.textContent = T('⏳ Aplicando ', '⏳ Applying ', '⏳ Aplicando ') + (chosenEffect === 'rainbow' ? (effLabels.rainbow + ' (' + speedLabel + ')') : (chosenColor + ' (' + effectLabel + ')')) + '...';
          }
          if (callExec) {
            callExec('/usr/libexec/ark-theme-led', ['set-led-rgb-color', chosenColor, chosenEffect, chosenSpeed]).then(function(res) {
              parseLedActionRes(res);
              if (fb) {
                fb.style.background = 'rgba(16, 185, 129, 0.2)';
                fb.style.color = '#34d399';
                fb.textContent = '✅ ' + (chosenEffect === 'rainbow' ? effLabels.rainbow : (chosenColor + ' (' + effectLabel + ')')) + T(' aplicado!', ' applied!', ' aplicado!');
                setTimeout(function() { fb.style.display = 'none'; }, 4000);
              }

              var indCls = 'ark-led-indicator';
              if (chosenEffect === 'rainbow') {
                indCls += ' rainbow speed-' + chosenSpeed;
              } else if (chosenEffect === 'breathe') {
                indCls += ' breathing speed-' + chosenSpeed;
              }

              ['ind-rgb_status', 'ind-aw21018_front', 'ind-aw21018_top'].forEach(function(id) {
                var indEl = document.getElementById(id);
                if (!indEl) return;
                indEl.className = (id === 'ind-aw21018_front')
                  ? ((chosenEffect === 'rainbow') ? ('ark-led-indicator rainbow speed-' + chosenSpeed) : 'ark-led-indicator')
                  : indCls;
                indEl.style.background = (chosenEffect === 'rainbow') ? '' : chosenColor;
                indEl.style.boxShadow = (chosenEffect === 'rainbow') ? '' : ('0 0 12px ' + chosenColor);
              });
              callExec('/usr/libexec/ark-theme-ro', ['get-led-hardware-info']).then(function(infoRes) {
                if (!infoRes || infoRes.code !== 0) return;
                try {
                  var data = JSON.parse(infoRes.stdout || '{}');
                  if (data && Array.isArray(data.leds)) renderHardwareCards(data);
                } catch(e){}
              }).catch(function(){});
            }).catch(function(err) {
              if (fb) {
                fb.style.display = 'block';
                fb.style.background = 'rgba(239, 68, 68, 0.2)';
                fb.style.color = '#f87171';
                fb.textContent = errApplyPrefix + ((err && err.message) ? err.message : String(err));
              }
            });
          }
        });
      }

      function sanitizeTableRows(validLeds) {
        if (!validLeds || !validLeds.length) return;
        var validSet = {};
        validLeds.forEach(function(l) { validSet[l.sysfs] = true; });

        var rows = table.querySelectorAll('tr.tr, tr');
        rows.forEach(function(row) {
          var cells = row.querySelectorAll('td, .td');
          if (!cells || cells.length < 2) return;
          var sysfsText = '';
          for (var i = 0; i < cells.length; i++) {
            var txt = (cells[i].innerText || cells[i].textContent || '').trim();
            if (txt && (validSet[txt] || txt.indexOf('d-link') >= 0 || txt.indexOf('ath10k') >= 0 || txt.indexOf('ath9k') >= 0 || txt.indexOf('mt76') >= 0 || txt.indexOf('rgb:') >= 0 || txt.indexOf('blue:') >= 0 || txt.indexOf('green:') >= 0 || txt.indexOf('wan') >= 0 || txt.indexOf('internet') >= 0)) {
              sysfsText = txt;
              break;
            }
          }
          if (sysfsText && !validSet[sysfsText]) {
            row.style.display = 'none';
          }
        });
      }

      function renderHardwareCards(info) {
        if (!info || !Array.isArray(info.leds)) return;
        hardwareInfo = info;
        var titleEl = document.getElementById('ark-led-hardware-title');
        if (titleEl && info.model) {
          titleEl.textContent = hwPanelTitle + ' (' + info.model + '):';
        }

        var leds = info.leds;
        var hasLeds = leds.length > 0;
        var rgbSection = document.getElementById('ark-rgb-picker-section');

        container.querySelectorAll('.ark-preset-tile').forEach(function(tile) {
          tile.disabled = !hasLeds;
          tile.style.opacity = hasLeds ? '' : '0.45';
          tile.style.cursor = hasLeds ? '' : 'not-allowed';
          tile.setAttribute('aria-disabled', hasLeds ? 'false' : 'true');
        });

        if (info.has_rgb && hasLeds) {
          if (rgbSection) rgbSection.style.display = 'block';
          if (info.current_rgb_hex) {
            syncColor(info.current_rgb_hex, 'init');
          }
          if (effectSelect && info.current_effect) {
            effectSelect.value = info.current_effect;
          }
          if (speedSelect && info.current_speed) {
            speedSelect.value = info.current_speed;
          }
          updateEffectUI();
        } else if (!hasLeds && rgbSection) {
          rgbSection.style.display = 'none';
        }

        var grid = document.getElementById('ark-led-tiles');
        if (!grid) return;
        grid.textContent = '';

        if (!hasLeds) {
          var emptyCard = document.createElement('div');
          emptyCard.className = 'ark-led-card';
          emptyCard.style.cssText = 'grid-column:1 / -1;display:flex;align-items:center;gap:10px;padding:16px;color:var(--ark-text-muted);';
          emptyCard.textContent = T(
            '⚠️ Nenhum LED físico controlável detectado neste hardware (ex.: x86, VM ou placa sem /sys/class/leds).',
            '⚠️ No controllable physical LEDs detected on this hardware (e.g., x86, VM, or board without /sys/class/leds).',
            '⚠️ No se detectaron LEDs físicos controlables en este hardware (ej.: x86, VM o placa sin /sys/class/leds).'
          );
          grid.appendChild(emptyCard);
          return;
        }

        var activeEffect = (info && info.current_effect) || 'breathe';
        var activeSpeed = (info && info.current_speed) || 'normal';

        leds.forEach(function(l) {
          var domId = l.sysfs.replace(/[^a-zA-Z0-9_-]/g, '_');
          var card = document.createElement('div');
          card.className = 'ark-led-card';
          card.id = 'tile-' + domId;

          var isRgbLed = (l.type === 'status_rgb' || l.sysfs === 'rgb:status' || l.color === 'rgb' || domId === 'aw21018_front' || domId === 'aw21018_top');
          var indClass = 'ark-led-indicator ' + (l.color || 'green');
          if (l.trigger === 'none' && l.brightness === 0) indClass = 'ark-led-indicator off';
          if (activeEffect === 'rainbow' && isRgbLed) {
            indClass = 'ark-led-indicator rainbow speed-' + activeSpeed;
          } else if (l.trigger === 'breathing') {
            indClass += ' breathing speed-' + activeSpeed;
          }

          var trigVal = (activeEffect === 'rainbow' && isRgbLed) ? T('arco-íris', 'rainbow', 'arcoíris') : (l.trigger || T('padrão', 'default', 'predeterminado'));
          card.innerHTML = '<div class="ark-led-header"><span class="' + escHtml(indClass) + '" id="ind-' + domId + '"></span><div><div class="ark-led-title">' + escHtml(l.name) + '</div><div class="ark-led-sub">' + escHtml(l.sub) + '</div></div></div><div style="font-size:12px;color:var(--ark-text-muted);">' + T('Gatilho ativo: ', 'Active trigger: ', 'Disparador activo: ') + '<code style="color:var(--ark-text);">' + escHtml(trigVal) + '</code></div>';

          grid.appendChild(card);

          if (isRgbLed && l.hex_color) {
            var el = card.querySelector('#ind-' + domId);
            if (el && indClass.indexOf('off') === -1) {
              if (activeEffect === 'rainbow') {
                el.style.background = '';
                el.style.boxShadow = '';
              } else {
                el.style.background = l.hex_color;
                el.style.boxShadow = '0 0 10px ' + l.hex_color;
              }
            }
          }
        });

        sanitizeTableRows(leds);
      }

      function updateIndicators(preset) {
        if (!hardwareInfo || !hardwareInfo.leds) return;
        hardwareInfo.leds.forEach(function(l) {
          var domId = l.sysfs.replace(/[^a-zA-Z0-9_-]/g, '_');
          var el = document.getElementById('ind-' + domId);
          if (!el) return;

          if (preset === 'night' || preset === 'alert') {
            el.className = 'ark-led-indicator off';
            el.style.background = '';
            el.style.boxShadow = '';
            el.classList.remove('breathing', 'rainbow');
          } else { // smart ou default
            var curSpd = (speedSelect && speedSelect.value) || (hardwareInfo && hardwareInfo.current_speed) || 'normal';
            var extraCls = (l.trigger === 'breathing') ? (' breathing speed-' + curSpd) : '';
            el.className = 'ark-led-indicator ' + (l.color || 'green') + extraCls;
            if (l.type === 'status_rgb' || l.sysfs === 'rgb:status' || l.color === 'rgb') {
              var col = (hardwareInfo && hardwareInfo.current_rgb_hex) || '#00FF00';
              el.style.background = col;
              el.style.boxShadow = '0 0 10px ' + col;
            }
          }
        });
      }

      var applyPreset = function(presetName) {
        var fb = document.getElementById('ark-led-feedback');
        if (hardwareInfo && Array.isArray(hardwareInfo.leds) && hardwareInfo.leds.length === 0) {
          if (fb) {
            fb.style.display = 'block';
            fb.style.background = 'rgba(245, 158, 11, 0.18)';
            fb.style.color = '#fbbf24';
            fb.textContent = T('⚠️ Nenhum LED físico controlável disponível neste hardware.', '⚠️ No controllable physical LEDs available on this hardware.', '⚠️ No hay LEDs físicos controlables disponibles en este hardware.');
          }
          return;
        }
        var labels = {
          smart: presetList[0][1],
          night: presetList[1][1],
          alert: T('🛡️ Alerta Silencioso', '🛡️ Silent Alert', '🛡️ Alerta Silenciosa'),
          'default': presetList[2][1]
        };
        var label = labels[presetName] || presetName;
        if (fb) {
          fb.style.display = 'block';
          fb.style.background = 'rgba(59, 130, 246, 0.15)';
          fb.style.color = '#60a5fa';
          fb.textContent = T('⏳ Aplicando ', '⏳ Applying ', '⏳ Aplicando ') + label + '...';
        }

        if (callExec) {
          callExec('/usr/libexec/ark-theme-led', ['set-led-preset', presetName]).then(function(res) {
            if (!res || res.code !== 0) {
              var detail = (res && ((res.stderr || '').trim() || (res.stdout || '').trim())) || (T('código ', 'code ', 'código ') + (res ? res.code : T('desconhecido', 'unknown', 'desconocido')));
              throw new Error(detail);
            }
            var rawOut = String(res.stdout || '').trim();
            if (rawOut) {
              var lines = rawOut.split(/\r?\n/);
              for (var li = lines.length - 1; li >= 0; li--) {
                var ln = lines[li].trim();
                if (ln.charAt(0) === '{') {
                  try {
                    var parsed = JSON.parse(ln);
                    if (parsed && (parsed.success === false || parsed.ok === false || parsed.error)) {
                      throw new Error(parsed.error || parsed.message || rawOut);
                    }
                    break;
                  } catch (jsonErr) {
                    if (jsonErr && jsonErr.name !== 'SyntaxError') throw jsonErr;
                  }
                }
              }
            }
            if (fb) {
              fb.style.background = 'rgba(16, 185, 129, 0.2)';
              fb.style.color = '#34d399';
              var okMap = {
                'default': T('✅ Padrão de fábrica restaurado!', '✅ Factory defaults restored!', '✅ ¡Valores de fábrica restaurados!'),
                night: T('✅ Modo Noturno ativado!', '✅ Night Mode enabled!', '✅ ¡Modo Nocturno activado!'),
                alert: T('✅ Alerta Silencioso ativado!', '✅ Silent Alert enabled!', '✅ ¡Alerta Silenciosa activada!'),
                smart: T('✅ Perfil aplicado!', '✅ Profile applied!', '✅ ¡Perfil aplicado!')
              };
              fb.textContent = okMap[presetName] || okMap.smart;
              setTimeout(function() { fb.style.display = 'none'; }, 4000);
            }
            updateIndicators(presetName);
            if (callExec) {
              callExec('/usr/libexec/ark-theme-ro', ['get-led-hardware-info']).then(function(infoRes) {
                if (!infoRes || infoRes.code !== 0) return;
                try {
                  var data = JSON.parse(infoRes.stdout || '{}');
                  if (data && Array.isArray(data.leds)) renderHardwareCards(data);
                } catch(e){}
              }).catch(function(){});
            }
          }).catch(function(err) {
            if (fb) {
              fb.style.display = 'block';
              fb.style.background = 'rgba(239, 68, 68, 0.2)';
              fb.style.color = '#f87171';
              fb.textContent = errApplyPrefix + ((err && err.message) ? err.message : String(err));
            }
          });
        }
      };

      container.querySelectorAll('.ark-preset-tile').forEach(function(tile) {
        tile.addEventListener('click', function() {
          if (this.disabled) return;
          var p = this.getAttribute('data-led-preset');
          applyPreset(p);
        });
      });

      if (callExec) {
        callExec('/usr/libexec/ark-theme-ro', ['get-led-hardware-info']).then(function(res) {
          try {
            var data = (res && res.code === 0) ? JSON.parse(res.stdout || '{}') : null;
            if (data && Array.isArray(data.leds)) {
              renderHardwareCards(data);
            }
          } catch(e) {
            console.error('Error parsing led hardware info:', e);
          }
        }).catch(function(err) {
          console.error('Error fetching led hardware info:', err);
        });
      }

      table.style.display = 'none';
      var addBtn = view.querySelector('.cbi-section-create');
      if (addBtn) addBtn.style.display = 'none';
    },

    cleanupButtons: function() {
      // 1. Permanently suppress orphan/hidden submit buttons injected by LuCI headers (Enter-key traps)
      var hiddenSubmits = document.querySelectorAll('form input[type="submit"].hidden, form > div > input[type="submit"].hidden, input[type="submit"].hidden');
      hiddenSubmits.forEach(function(b) {
        b.style.setProperty('display', 'none', 'important');
        b.style.setProperty('visibility', 'hidden', 'important');
        b.style.setProperty('position', 'absolute', 'important');
        b.style.setProperty('left', '-99999px', 'important');
        b.style.setProperty('width', '0', 'important');
        b.style.setProperty('height', '0', 'important');
        b.setAttribute('aria-hidden', 'true');
        b.tabIndex = -1;
      });

      // 2. Suppress duplicate legacy LuCI password toggle buttons (*) when ARK eye toggle exists
      var legacyPassToggles = document.querySelectorAll('button[title*="Revele"], button[title*="oculte"], button[title*="senha"], button[title*="Reveal"], button[aria-label*="senha"]');
      legacyPassToggles.forEach(function(b) {
        var txt = (b.textContent || '').trim();
        if (txt === '∗' || txt === '*' || txt === '') {
          b.style.setProperty('display', 'none', 'important');
        }
      });

      // 3. Modernize any raw unstyled submit buttons across any page
      var rawSubmits = document.querySelectorAll('input[type="submit"]:not(.cbi-button):not(.btn):not(.hidden):not([class*="ark-"]):not([class*="ex-"]), input[type="button"]:not(.cbi-button):not(.btn):not(.hidden):not([class*="ark-"]):not([class*="ex-"]), button:not(.cbi-button):not(.btn):not(.ark-pwd-toggle):not(.ark-modal-close-btn):not([class*="ark-"]):not([class*="ex-"])');
      rawSubmits.forEach(function(b) {
        var val = (b.value || b.textContent || '').trim().toLowerCase();
        if (val.indexOf('salvar') !== -1 || val.indexOf('save') !== -1) {
          b.classList.add('cbi-button', 'cbi-button-save');
        } else if (val.indexOf('adicionar') !== -1 || val.indexOf('add') !== -1 || val.indexOf('criar') !== -1) {
          b.classList.add('cbi-button', 'cbi-button-add');
        } else if (val.indexOf('apagar') !== -1 || val.indexOf('delete') !== -1 || val.indexOf('remover') !== -1) {
          b.classList.add('cbi-button', 'cbi-button-remove');
        } else if (val.indexOf('editar') !== -1 || val.indexOf('edit') !== -1) {
          b.classList.add('cbi-button', 'cbi-button-action');
        } else {
          b.classList.add('cbi-button', 'cbi-button-neutral');
        }
      });
    },

    observeDOM: function() {
      var self = this;
      var timeout = null;
      var isMutatingSelf = false;
      var observer = new MutationObserver(function(mutations) {
        if (isMutatingSelf) return;
        clearTimeout(timeout);
        timeout = setTimeout(function() {
          isMutatingSelf = true;
          try {
            if (window.location && window.location.pathname.indexOf('/equipe-dashboard') !== -1) {
              self.enhanceModals();
              self.enhancePasswordFields();
            } else {
              self.cleanupButtons();
              self.enhancePasswordFields();
              self.enhanceTablesAndLogs();
              self.enhanceTabs();
              self.enhanceSafetyModals();
              self.enhanceModals();
              self.enhanceInterfaceBadges();
              self.enhanceNetlinkCharts();
              self.injectFeatureGuides();
              self.translateRemainingUI();
              self.hideRedundantOverviewSections();
              self.applyPageTransforms();
            }
          } finally {
            setTimeout(function() { isMutatingSelf = false; }, 50);
          }
        }, 150);
      });

      observer.observe(document.body, {
        childList: true,
        subtree: true
      });
    }
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function() {
      ArkTheme.init();
    });
  } else {
    ArkTheme.init();
  }

  window.ArkTheme = ArkTheme;
})();
