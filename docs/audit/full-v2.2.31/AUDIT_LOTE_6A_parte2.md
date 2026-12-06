# Auditoria Completa ARK Router v2.2.31 — LOTE 6 Parte A (Parte 2: Tema JS, Guides & Orçamento CSS)

- **Escopo:**
  1. `root/www/luci-static/ark/ark-theme.js` (3.566 linhas)
  2. `root/www/luci-static/ark/ark-guides.js` (199 linhas)
  3. Orçamento e regras críticas de tema: `ark-theme.js` + `cascade.css` (3.841 linhas) + `mobile.css` (620 linhas) e verificação de duplicação de lógica global em templates (`header.ut`, `footer.ut`, `header.htm`, `footer.htm`, `cbi/header.htm`).
- **Versão verificada no repositório:** `2.2.31` confirmada em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`), `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`), `header.ut:L10` e `header.htm:L16`. **Divergência detectada:** `ark-theme.js:L50` e `L506` mantêm fallback hardcoded obsoleto `'1.5.14'` (`L6A-P2-40`).
- **Faixa de IDs de achados:** `L6A-P0-40..69`, `L6A-P1-40..69`, `L6A-P2-40..69`.
- **Autor:** `l6a-theme` (helper de `lote6a`) — auditoria estritamente somente leitura.

## Resumo de Contagem de Funções

Comando oficial executado a partir da raiz `GitHub/luci-app-ark-router`:

```sh
sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/www/luci-static/ark/ark-theme.js
sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/www/luci-static/ark/ark-guides.js
```

| Arquivo | Linhas | Hits `count_js.sh` | Funções nomeadas extras (fora do regex) | Total Auditado | Observação de contagem |
|---|---:|---:|---:|---:|---|
| `root/www/luci-static/ark/ark-theme.js` | 3.566 | 72 | +1 (`isApplyingModal` / `this._isApplyingModal`, L294-309) | **73/73** (+ bloco bootstrap IIFE L11-74, L3557-3566) | Dos 72 hits do regex oficial, 68 são funções/métodos nomeados reais e 4 são callbacks `setTimeout(function() {` (L418, L455, L1169, L1200) capturados pela cláusula de método shorthand do regex. Todos os 72 hits + a função perdida (`L294`, atribuição encadeada `var a = this.b = function`) + o bloco IIFE bootstrap possuem ficha individual abaixo. |
| `root/www/luci-static/ark/ark-guides.js` | 199 | 1 | 0 | **1/1** | `window.ARK_THEME_GUIDES` (L9-198). |

---

## Auditoria Transversal: Orçamento do Tema, Regras CSS, Duplicação de Templates e Segurança

### 1. Orçamento do Tema (`ark-theme.js` + `cascade.css` + `mobile.css`)

**Regras de governança aplicáveis:**
- `.agents/rules/10-spec-driven-governance.md` Seção 1: *"Manter fontes `.sh`, `.js`, `.css` abaixo de 4.000 linhas e orçamento minificado do tema (`ark-theme.js` + `cascade.css` + `mobile.css`) abaixo de 60 KB."* (Todas as fontes estão abaixo de 4.000 linhas: `ark-theme.js` 3.566L, `cascade.css` 3.841L, `mobile.css` 620L, `ark-guides.js` 199L.)
- `.agents/rules/10-spec-driven-governance.md` Seção 4: *"`< 60 KiB` gzip no núcleo do tema."*
- `.agents/skills/ark-theme-ui/SKILL.md` Seção 5: *"O bundle combinado de CSS + JS do tema nunca deve exceder 60 KB compactado (SquashFS)."*
- `tests/test_audit_wave3.py:L35,173-197` e `scripts/offline-review.sh:L317-328`: exigem `< 60 KiB` (61.440 B) para `dist/minified/` + gzip-6, e `< 64 KiB` (65.536 B) como guarda superior para bruto + gzip-6 quando `dist/minified/` e `esbuild` estão ausentes.

**Comandos reais executados (somente stdout, sem gravar no repositório):**

```sh
for f in root/www/luci-static/ark/ark-theme.js root/www/luci-static/ark/cascade.css root/www/luci-static/ark/mobile.css root/www/luci-static/ark/ark-guides.js; do
  raw=$(wc -c < "$f" | tr -d ' ')
  gz6=$(gzip -c "$f" | wc -c | tr -d ' ')
  gz9=$(gzip -9 -c "$f" | wc -c | tr -d ' ')
  min=$(npx -y esbuild "$f" --minify --legal-comments=none 2>/dev/null | wc -c | tr -d ' ')
  mingz6=$(npx -y esbuild "$f" --minify --legal-comments=none 2>/dev/null | gzip -c | wc -c | tr -d ' ')
  mingz9=$(npx -y esbuild "$f" --minify --legal-comments=none 2>/dev/null | gzip -9 -c | wc -c | tr -d ' ')
  printf "%s raw=%d gz6=%d gz9=%d min=%d min+gz6=%d min+gz9=%d\n" "$f" "$raw" "$gz6" "$gz9" "$min" "$mingz6" "$mingz9"
done
```

| Arquivo | Bruto (B) | Bruto + `gzip -6` (B) | Bruto + `gzip -9` (B) | Minificado `esbuild` (B) | Min + `gzip -6` (B) | Min + `gzip -9` (B) | `dist/minified/` atual (B / gz-6 / gz-9) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `ark-theme.js` | 198.420 | 47.718 | 47.437 | 130.070 | 37.440 | 37.321 | 127.796 / 37.458 / 37.337 |
| `cascade.css` | 106.577 | 18.248 | 17.844 | 85.036 | 14.135 | 13.818 | 85.036 / 14.147 / 13.830 |
| `mobile.css` | 17.257 | 3.385 | 3.361 | 13.738 | 2.751 | 2.737 | 13.738 / 2.762 / 2.748 |
| **TOTAL NÚCLEO (3 arquivos)** | **322.254** (314,70 KiB) | **69.351** (67,73 KiB) | **68.642** (67,03 KiB) | **228.844** (223,48 KiB) | **54.326** (53,05 KiB) | **53.876** (52,61 KiB) | **226.570** / **54.367** / **53.915** |
| `ark-guides.js` (lazy-loaded) | 37.188 | 12.260 | 12.242 | 33.710 | 11.922 | 11.911 | 32.947 / — / 11.919 |
| **TOTAL c/ `ark-guides.js`** | **359.442** | **81.611** | **80.884** | **262.554** | **66.248** | **65.787** | **259.517** / — / **65.834** |

**Veredito do orçamento (`L6A-P1-41`):**
1. **Minificado + gzip (`54.326 B` = 53,05 KiB em `-6`; `53.876 B` = 52,61 KiB em `-9`):** **PASSA** o limite `< 60 KiB` (61.440 B), com folga de ~7,1 KiB (11,6%).
2. **Minificado descomprimido (`228.844 B` = 223,48 KiB):** **EXCEDE em 3,7×** o texto literal "< 60 KB minificado" da Seção 1 de `10-spec-driven-governance.md` (há ambiguidade interna de documentação entre "60 KB minificado" na Seção 1 vs "60 KiB gzip" na Seção 4 e "60 KB compactado (SquashFS)" na skill `ark-theme-ui`).
3. **Bruto + gzip (`69.351 B` = 67,73 KiB em `-6`):** **EXCEDE** tanto `< 60 KiB` (61.440 B) quanto a trava de CI `< 64 KiB` (65.536 B) em `tests/test_audit_wave3.py:L197` e `scripts/offline-review.sh:L326`. Como `.gitignore:L19` ignora `dist/minified/` e `Makefile:L84,L94` copia `dist/minified/` condicionalmente (`[ ! -d ./dist/minified ] || $(CP) ./dist/minified/* $(1)/`), **um clone limpo ou build OpenWrt/ImageBuilder sem `scripts/build_minified_assets.py` pré-executado falha os testes de governança e empacota 322 KB brutos (~69 KiB gzip) na imagem**.

### 2. Regras Críticas do CSS do Tema (`cascade.css` e `mobile.css`)

- **Contagem de `!important`** (`rg -c '!important' root/www/luci-static/ark/cascade.css root/www/luci-static/ark/mobile.css`):
  - `cascade.css`: **1.596** ocorrências em 3.841 linhas (~1 a cada 2,4 linhas).
  - `mobile.css`: **296** ocorrências em 620 linhas (~1 a cada 2,1 linhas).
  - **Total:** **1.892 `!important`** (`L6A-P1-42`), sufocando inline styles dinâmicos calculados pelo `LuCI.ui`.
- **Quebra comprovada de LuCI nativo (`L6A-P0-43`):** `cascade.css:L471-496` impõe `.cbi-tooltip, .cbi-tooltip.ifacebadge { display: none !important; opacity: 0 !important; }` e `L518-525` só reexibe dentro de `.cbi-tooltip-container:hover` / `:focus-within`. No LuCI upstream (`ui.js` `openwrt-24.10:L3906,L3997-4025`, `openwrt-25.12:L4174,L4269-4297`), o elemento global `tooltipDiv` é filho direto de `document.body` (`body > .cbi-tooltip`) e recebe `tooltipDiv.style.opacity = 1` ao exibir erros de validação de formulários (`cbi.js:L764-766`) ou `[data-tooltip]`. Sem seletor `body > .cbi-tooltip`, o `!important` vence o inline style e **torna invisíveis todos os tooltips globais e erros de validação de formulário do LuCI**.
- **Conflitos adicionais com LuCI nativo (`L6A-P1-42`):**
  - `cascade.css:L3274,L3279`: `.cbi-dropdown[open] > ul.dropdown` força `left: 0 !important` e `max-height: 280px !important`, sobrescrevendo os cálculos inline `ul.style.left = -rect.left` e `ul.style.maxHeight = spaceBelow/spaceAbove` de `ui.js` (`openwrt-24.10:L1277-1315`, `openwrt-25.12:L1319-1365`), causando clipping em mobile e dropdowns alinhados à direita (ex.: `Save & Apply` em `.cbi-page-actions`).
  - `cascade.css:L1043-1046`: `div[id*="pw"] > button.cbi-button-neutral { display: none !important; }` usa substring ampla demais (`*pw*`), podendo ocultar botões neutros legítimos em seções cujo ID contenha `pw`.
  - `cascade.css:L1410-1411`: `#modal_overlay` aplica `width: 100vw !important; height: 100vh !important;` em vez de `inset: 0; width: 100%; height: 100dvh;` (descrito em `ark-theme-ui/SKILL.md:L45-47`), causando corte pela barra dinâmica de URL em Safari/Chrome mobile.
  - `cascade.css:L409`: `[data-tab-active="true"]:not(li) { overflow: visible; }` contraria a regra 7.1 de `ark-theme-ui/SKILL.md` (mitigado apenas para `.cbi-tblsection` em L412-417).
- **Sugestão de correção CSS (`L6A-P0-43` e `L6A-P1-42`):**
```css
/* Antes — L6A-P0-43 (cascade.css:L471-496) */
.cbi-tooltip,
.cbi-tooltip.ifacebadge {
  display: none !important;
  opacity: 0 !important;
}

/* Depois — L6A-P0-43: preserva o tooltip global body > .cbi-tooltip de LuCI.ui.showTooltip() */
.cbi-tooltip-container .cbi-tooltip,
.cbi-tooltip-container .cbi-tooltip.ifacebadge {
  display: none;
  opacity: 0;
}
body > .cbi-tooltip {
  display: block;
  position: fixed;
  z-index: 2147483000;
  pointer-events: none;
}

/* Antes — L6A-P1-42 (cascade.css:L1043-1046, L1410-1411, L3274-3279) */
div[id*="pw"] > button.cbi-button-neutral { display: none !important; }
#modal_overlay { width: 100vw !important; height: 100vh !important; }
.cbi-dropdown[open] > ul.dropdown { left: 0 !important; max-height: 280px !important; }

/* Depois — L6A-P1-42: seletores precisos, viewport dinâmico mobile e respeito aos inline styles de ui.js */
#cbi-json-password-pw1 > button.cbi-button-neutral,
#cbi-json-password-pw2 > button.cbi-button-neutral { display: none; }
#modal_overlay { inset: 0; width: 100%; height: 100dvh; }
.cbi-dropdown[open] > ul.dropdown { min-width: 100%; overflow-y: auto; }
```

### 3. Verificação de Duplicação de Lógica Global (Templates vs `ark-theme.js`)

Verificado via `rg -n` em `root/usr/share/ucode/luci/template/themes/ark/{header,footer}.ut`, `root/usr/lib/lua/luci/view/themes/ark/{header,footer}.htm`, `root/usr/lib/lua/luci/view/cbi/header.htm`, `src/` e `root/www/luci-static/ark/`:
- **`footer.ut` (19L) e `footer.htm` (21L):** **CONFORMES.** Contêm apenas `L.require('menu-bootstrap')`; **nenhuma** duplicação de modal, teclado, Escape ou dropdown.
- **`header.ut:L57-65` vs `ark-theme.js:L33-41` (`L6A-P1-48`):** **DUPLICAÇÃO DETECTADA.** O bloco de limpeza de query string (`URLSearchParams`, remoção de `_v` e `_ts`, `window.history.replaceState`) está duplicado literalmente em `header.ut:L57-65` e em `ark-theme.js:L33-41`, enquanto `header.htm` (Lua) não possui esse bloco.
- **`src/modules/speedtest.js:L385`:** Registra `document.addEventListener('keydown', escAbortListener, true)` apenas durante execução de speedtest para abortar medição — não é duplicação de template, porém roda em fase de captura antes do `initGlobalEscHandler`.

### 4. Checklist de Segurança (Proibidos, Storage, CSRF/Sessão, ACL)

- **`alert()` / `confirm()` / `prompt()`:** **0 ocorrências** em `ark-theme.js` e `ark-guides.js` (verificado por `rg -n '\b(alert|confirm|prompt)\s*\('`) — **CONFORME**.
- **`localStorage` / `sessionStorage` / `document.cookie` / `eval` / `new Function` / `insertAdjacentHTML` / `document.write`:** **0 ocorrências** em `ark-theme.js` e `ark-guides.js` — **CONFORME** (limpeza de `sessionStorage`/`localStorage` reside nos inline scripts de `header.ut:L44-56` e `header.htm:L52-64`, fora desta fatia).
- **CSRF / Sessão (`ubus`/`sid`):** `ark-theme.js` não lê nem expõe `L.env.sessionid` nem `L.env.token`; delega todas as chamadas RPC (`iwinfo.survey`, `luci.getProcessList`, `file.exec`) ao `LuCI.rpc` (`rpc.js:L6`), que envia `rpcSessionID` ao `rpcd`.
- **ACLs (`root/usr/share/rpcd/acl.d/ark-theme.json` e `root/usr/libexec/ark-theme-ro`):**
  - Bloco `"read"` sob `"luci-access"` permite apenas `/usr/libexec/ark-theme-ro` (wrapper whitelist restrito a `system-processes-telemetry`, `system-hardware-info`, `get-led-hardware-info`) — boa prática de menor privilégio.
  - Bloco `"write"` sob `"luci-access"` concede `exec` em `/usr/sbin/equipe-dashboard-control` (necessário para `set-led-preset` e `set-led-rgb-color` em `/system/leds`, porém amplo por estar na ACL base `luci-access` em vez de ACL dedicada a LEDs — `L6A-P2-46`).

---

## Arquivo 1: `root/www/luci-static/ark/ark-theme.js`

- **Funções encontradas:** `72` (via `count_js.sh`, sendo 68 nomeadas + 4 `setTimeout`) + `1` nomeada fora do regex (`isApplyingModal` L294) = **73** (+ bloco bootstrap IIFE)
- **Funções auditadas:** **73/73** (+ bloco bootstrap IIFE)

### Bloco Bootstrap IIFE (`root/www/luci-static/ark/ark-theme.js:L11-L74, L3557-L3566`) — Nota: C
- **O que faz e papel arquitetural:** Encapsula o módulo do tema em IIFE `'use strict'`, registra polyfill condicional de `String.prototype.format`, remove parâmetros `_v`/`_ts` da query string via `history.replaceState`, determina `window.ARK_VERSION`, tenta reescrever o atributo `src` de `<script src*="/luci.js">` via `hookLuciScript()` (ou observa `document.documentElement` com `MutationObserver`), agenda `ArkTheme.init()` em `DOMContentLoaded` e exporta `window.ArkTheme`.
- **Contrato / forma correta de chamar:** Auto-executado ao carregar `<script src="{{ media }}/ark-theme.js?v={{ ark_rev }}">` no `<head>` (`header.ut:L68`, `header.htm:L67`). Lê `window.location.search`, `window.ARK_VERSION`, `document.querySelector('script[src*="ark-theme.js"]')`, `document.readyState`. Exporta `window.ARK_VERSION` e `window.ArkTheme`.
- **Chamadores reais e ordem:** Carregado sincronamente após `cbi.js` e inline `<script>` em `root/usr/share/ucode/luci/template/themes/ark/header.ut:L68` e `root/usr/lib/lua/luci/view/themes/ark/header.htm:L67`, e antes do `luci.js` injetado por `modules/luci-base/ucode/template/header.ut:L10`.
- **Auditoria de engenharia:**
  - `L33-41`: Duplica literalmente `header.ut:L57-65` (`L6A-P1-48`). Sanitiza `window.location.search` apenas deletando `_v`/`_ts` sem interpolar no DOM (sem XSS).
  - `L50`: Fallback `arkVersion = '1.5.14'` obsoleto face à versão `2.2.31` (`L6A-P2-40`).
  - `L68-73`: Se `hookLuciScript()` retornar `false` (ex.: página estática/erro sem `/luci.js`), o `MutationObserver` anexado em `document.documentElement` (`{ childList: true, subtree: true }`) **nunca desconecta** — vazamento permanente de observer (`L6A-P0-44`).
  - `L74`: `catch(e) {}` silencia totalmente qualquer falha na inicialização.
- **Confronto com upstream:** `modules/luci-base/ucode/template/header.ut:L10` (`openwrt-24.10` / `openwrt-25.12`) injeta `<script src="{{ resource }}/luci.js?v=...">` logo após o header do tema. Em `MDN MutationObserver` (`https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`), observers em `documentElement` com `subtree: true` disparam em toda mutação da página até `disconnect()`.
- **Sugestão:** Remover a duplicação de `replaceState` de `header.ut:L57-65`, alinhar o fallback de versão com `2.2.31` (ou ler dinamicamente sem literal antigo), e desconectar `obs` em `DOMContentLoaded` / timeout de 5s:
  ```js
  // Antes (ark-theme.js:68-73)
  if (!hookLuciScript()) {
    var obs = new MutationObserver(function() {
      if (hookLuciScript()) obs.disconnect();
    });
    obs.observe(document.documentElement, { childList: true, subtree: true });
  }
  // Depois
  if (!hookLuciScript()) {
    var obs = new MutationObserver(function() {
      if (hookLuciScript()) obs.disconnect();
    });
    obs.observe(document.documentElement, { childList: true, subtree: true });
    document.addEventListener('DOMContentLoaded', function() { obs.disconnect(); }, { once: true });
  }
  ```
  Impacto: elimina vazamento de `MutationObserver` em páginas sem `luci.js` e reduz CPU em mutações DOM.

### 1. `String.prototype.format()` (`root/www/luci-static/ark/ark-theme.js:L15-L19`) — Nota: D
- **O que faz e papel arquitetural:** Polyfill de fallback para `String.prototype.format` caso `cbi.js` não tenha definido o método antes de `ark-theme.js` executar.
- **Contrato / forma correta de chamar:** Invocado como método em qualquer string (`"...%s %d %h...".format(a, b, c)`). Não espera estado global; retorna string formatada.
- **Chamadores reais e ordem:** Em execução normal no LuCI, `cbi.js` (`header.ut:L39`) já definiu `String.prototype.format`, tornando este `if (!String.prototype.format)` inativo; ativa-se se `cbi.js` falhar ao carregar, estiver bloqueado ou em testes/harness isolados que carregam só `ark-theme.js`. Quando ativo, é consumido por `luci.js:L2244,L2400,L2459` e por todas as views LuCI (`nftables.js:L695`, `interfaces.js:L1358`, `processes.js:L19`).
- **Auditoria de engenharia:** **Falha crítica de segurança (`L6A-P0-42`)**: `this.replace(/%[sdh]/g, function() { return args[i++]; })` substitui `%h` **sem escapar HTML**! No contrato do LuCI, `%h` é especificamente o formatador HTML-escaped usado por views oficiais para inserir SSIDs, hostnames e strings de sistema dentro de marcação HTML. Além disso, não trata `%%`, `%f`, `%.Nf`, `%q`, `%x`, `%t`, `%m`, e retorna `"undefined"` literal quando faltam argumentos.
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/cbi.js:L509-L604` (`openwrt-24.10`): `case 'h': subst = esc(param, html_esc);` escapa `&`, `"`, `'`, `<`, `>`. Também suporta precisão (`%.2f`), `%%`, `%q`, `%x`, `%t`, `%m`.
- **Sugestão:** Escapar `%h` usando `escHtml()` e suportar `%%` e modificadores básicos:
  ```js
  // Antes (ark-theme.js:14-20)
  if (!String.prototype.format) {
    String.prototype.format = function() {
      var args = arguments;
      var i = 0;
      return this.replace(/%[sdh]/g, function() { return args[i++]; });
    };
  }
  // Depois
  if (!String.prototype.format) {
    String.prototype.format = function() {
      var args = arguments, i = 0;
      return this.replace(/%(%|(?:\.\d+)?[sdfh])/g, function(_, spec) {
        if (spec === '%') return '%';
        var v = args[i++];
        if (spec === 'h') return escHtml(v);
        if (spec === 'd') return String(Math.floor(+v || 0));
        if (spec.slice(-1) === 'f') {
          var p = spec.length > 1 ? parseInt(spec.slice(1, -1), 10) : -1;
          return p >= 0 ? (+v || 0).toFixed(p) : String(+v || 0);
        }
        return v == null ? '' : String(v);
      });
    };
  }
  ```
  Impacto: restaura garantia anti-XSS do contrato `%h` do LuCI em cenários de fallback sem custo adicional relevante.

### 2. `escHtml()` (`root/www/luci-static/ark/ark-theme.js:L22-L29`) — Nota: S
- **O que faz e papel arquitetural:** Helper interno de sanitização HTML que converte os cinco caracteres críticos (`&`, `<`, `>`, `"`, `'`) em entidades HTML seguras.
- **Contrato / forma correta de chamar:** `escHtml(val)` — aceita qualquer tipo (converte `null`/`undefined` para `''` via `val == null ? '' : val`), retorna `string` escapada segura para conteúdo de texto e atributos delimitados por aspas simples/duplas.
- **Chamadores reais e ordem:** Chamado internamente em `enhanceSafetyModals` (`L1294,L1296`), `showSafetyDialog` (`L1325,L1327`), `transformChannelAnalysis` (`L1617,L1661,L1665`), `transformStatusOverview` (`L2250,L2330`), `transformNetworkInterfaces` (`L2976,L2985,L2989-2990`), `renderHardwareCards` (`L3352`).
- **Auditoria de engenharia:** Implementação limpa, sem regex catastrófica, trata `null`/`undefined` sem lançar exceção, escapa `&` primeiro (evitando double-unescape) e cobre ambos os delimitadores de atributo (`"` e `'`). Não sofre de XSS em contextos HTML normais (não deve ser usado para `href="javascript:..."` ou `<script>`).
- **Confronto com upstream:** Equivalente funcional ao `esc(s, html_esc)` de `cbi.js:L513-524` (`openwrt-24.10`) e coerente com recomendações de prevenção XSS quando `DOM.create`/`E()`/`textContent` não é usado.
- **Sugestão:** Nenhuma (Nota S).

### 3. `hookLuciScript()` (`root/www/luci-static/ark/ark-theme.js:L53-L66`) — Nota: D
- **O que faz e papel arquitetural:** Localiza o primeiro `<script src*="/luci.js">` no DOM e anexa `&ark=<ARK_VERSION>` (ou `?ark=...`) ao seu atributo `src` como hack de cache-busting para `L.require()`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê closure `arkVersion` e DOM (`document.querySelector('script[src*="/luci.js"]')`). Retorna `boolean` (`true` se modificou o atributo `src`, `false` caso contrário).
- **Chamadores reais e ordem:** Chamado sincronamente em `ark-theme.js:L68` e dentro do callback do `MutationObserver` em `L70`.
- **Auditoria de engenharia:**
  - **Bug P0 (`L6A-P0-44`):** Se `cur` não contiver `?v=` (ex.: `/luci-static/resources/luci.js` em builds sem tag de versão), `hookLuciScript()` altera `src` para `/luci-static/resources/luci.js?ark=2.2.31`. Quando `new LuCI(setenv)` executa, a regex `luci.js:L2184` (`/^(.*)\/luci\.js(?:\?v=([^?]+))?$/`) **não casa**, deixando `setenv.base_url == null` e lançando `InternalError: Cannot find url of luci.js`, derrubando toda a interface.
  - Se `cur` já contém `ark=` (segunda chamada), retorna `false`, fazendo o `MutationObserver` em `L70` **nunca desconectar**!
  - Redundância de efeito colateral: `header.ut:L37` e `header.htm:L43` já inserem `<script type="application/json" src="{{ resource }}/luci.js?v={{ ark_rev }}"></script>`, que contém `ark_rev` (com `ark_v` + mtimes) e é lido primeiro por `luci.js`. Além disso, alterar `luciScript.src = newSrc` em um `<script>` já processado não recarrega o script (flag *"already started"* da spec WHATWG HTML).
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/luci.js:L2182-2192` (`openwrt-24.10`) e `L2249-2259` (`openwrt-25.12`); WHATWG HTML Standard — `https://html.spec.whatwg.org/multipage/scripting.html` (seção *prepare the script element*: atributo `src` alterado após *"already started"* não re-executa o script).
- **Sugestão:** Como `header.ut:L37`/`header.htm:L43` já fornecem `?v={{ ark_rev }}`, ou remover `hookLuciScript()` inteiramente ou garantir que só adicione `&ark=` quando já existir `?v=` e retornar `true` se `ark=` já estiver presente:
  ```js
  // Antes (ark-theme.js:56-64)
  var cur = luciScript.getAttribute('src');
  if (cur && cur.indexOf('ark=') === -1) {
    var sep = (cur.indexOf('?') === -1) ? '?' : '&';
    var newSrc = cur + sep + 'ark=' + encodeURIComponent(arkVersion);
    luciScript.setAttribute('src', newSrc);
    luciScript.src = newSrc;
    return true;
  }
  // Depois
  var cur = luciScript.getAttribute('src') || '';
  if (!cur) return false;
  if (cur.indexOf('ark=') !== -1) return true;
  var newSrc = (cur.indexOf('?v=') !== -1)
    ? (cur + '&ark=' + encodeURIComponent(arkVersion))
    : (cur.split('?')[0] + '?v=' + encodeURIComponent(arkVersion));
  luciScript.setAttribute('src', newSrc);
  return true;
  ```
  Impacto: impede crash fatal `Cannot find url of luci.js` em builds sem `?v=` e elimina vazamento do `MutationObserver` quando `ark=` já existe.

### 4. `ArkTheme.init()` (`root/www/luci-static/ark/ark-theme.js:L77-L120`) — Nota: C
- **O que faz e papel arquitetural:** Ponto de entrada principal do tema: ajusta `<meta name="viewport">`, limpa `modal-overlay-active`, dispara os 14 módulos de inicialização/transformação do tema, cria timers de polling para `/status/channel_analysis` e `/status/processes` e inicia `observeDOM()`.
- **Contrato / forma correta de chamar:** `ArkTheme.init()` (sem argumentos). Deve rodar após `DOMContentLoaded` (`L3557-3563`). Modifica `document.body.classList`, `meta[name="viewport"]` e agenda timers/observers.
- **Chamadores reais e ordem:** `ark-theme.js:L3559,L3562`, e scripts de verificação (`scripts/verify_all_fixes_visual.py:L66`, `scripts/audit_standard_luci_pages.py:L62`).
- **Auditoria de engenharia:**
  - **Não é idempotente (`L6A-P1-44`):** Não possui guarda `if (this._initialized) return;`. Qualquer segunda invocação duplica listeners globais (`keydown`, `click`), dois `MutationObserver` (`#topmenu` e `document.body`) e intervalos.
  - **Timer duplicado (`L6A-P1-44`):** Em `/status/processes`, `init()` chama `this.applyPageTransforms()` (L94), que cria `this._procPoll = setInterval(..., 300)` (L1419), e logo em seguida `init()` cria um **segundo** `var procPoll = setInterval(..., 300)` (L107) — dois timers concorrentes a cada 300 ms por até 8 segundos.
  - Chama `this.enhanceNetlinkCharts()` (L93) e `this.hideRedundantOverviewSections()` (L118) diretamente, mas `applyPageTransforms()` (L94) já chama ambos novamente (L1434, L1436).
- **Confronto com upstream:** `document.body.classList.remove('modal-overlay-active')` no `init()` é seguro no boot da página, antes de `ui.showModal()` (`ui.js:L3965`), mas se `init()` for chamado novamente com modal aberto, esconderia o overlay.
- **Sugestão:** Adicionar guarda de idempotência `if (this._initialized) return; this._initialized = true;` no topo de `init()` e remover o `procPoll` duplicado em `L105-115` (mantendo apenas o controlado em `applyPageTransforms` com referência `this._procPoll`). Impacto: evita duplicação de listeners/observers e metade dos ticks de polling em `/status/processes`.

### 5. `ArkTheme.initSidebarNavigation()` (`root/www/luci-static/ark/ark-theme.js:L122-L221`) — Nota: B
- **O que faz e papel arquitetural:** Gerencia a sidebar responsiva ARK: remove sidebar/mobile-bar/backdrop na tela de login (`ark-login-page`), liga toggle/fechar/backdrop, implementa acordeão delegado nos dropdowns de `#topmenu` e observa `#topmenu` para auto-expandir a rota ativa.
- **Contrato / forma correta de chamar:** `this.initSidebarNavigation()` chamado uma única vez por `ArkTheme.init()`. Espera elementos de `header.ut`/`header.htm` (`#ark-menu-toggle`, `#ark-sidebar-close`, `#ark-sidebar-backdrop`, `#topmenu`, `#ark-sidebar`, `.ark-mobile-bar`).
- **Chamadores reais e ordem:** `ark-theme.js:L83` (`init()`).
- **Auditoria de engenharia:**
  - Na tela de login (L124-136), oculta `#modal_overlay` com inline styles (`display:none; opacity:0; pointer-events:none`) — se ocorrer erro de login que acione `ui.showModal()` (ex.: sessão/erro RPC), o modal pode ficar oculto, embora o login nativo LuCI use submissão POST de formulário.
  - `L172-196`: Listener global `document.addEventListener('click', ...)` não é protegido contra dupla ligação se `init()` rodar duas vezes.
  - `L216-220`: `var obs = new MutationObserver(...)` em `#topmenu` **nunca chama `obs.disconnect()`** após `menu-bootstrap.js` popular o menu uma vez (`L6A-P1-44`).
  - `L151-170`: Não alterna `aria-expanded` em `#ark-menu-toggle` (acessibilidade menor).
- **Confronto com upstream:** `themes/luci-theme-bootstrap/htdocs/luci-static/resources/menu-bootstrap.js:L57-75` (`openwrt-24.10` / `openwrt-25.12`) popula `#topmenu` uma única vez no `__init__()` criando `<li class="dropdown"><a class="menu" href="#">` e `<ul class="dropdown-menu">`. Portanto, o `MutationObserver` em `#topmenu` só precisa rodar até o menu ser populado (ou desconectar após encontrar o link ativo).
- **Sugestão:** Desconectar `obs` assim que `autoExpandActiveMenu()` retornar `true` (link ativo encontrado) e guardar contra dupla inicialização (`if (this._sidebarInit) return; this._sidebarInit = true;`). Impacto: elimina `MutationObserver` ocioso permanente em `#topmenu`.

### 6. `setOpen()` (`root/www/luci-static/ark/ark-theme.js:L142-L148`) — Nota: A
- **O que faz e papel arquitetural:** Helper interno de `initSidebarNavigation` que adiciona ou remove a classe `ark-sidebar-open` em `document.body` para abrir/fechar o drawer lateral mobile.
- **Contrato / forma correta de chamar:** `setOpen(open)` onde `open` é booleano (truthy/falsy).
- **Chamadores reais e ordem:** `ark-theme.js:L154` (clique em `#ark-menu-toggle`), `L161` (clique em `#ark-sidebar-close`), `L168` (clique em `#ark-sidebar-backdrop`), `L194` (clique em link de navegação com `window.innerWidth <= 854`).
- **Auditoria de engenharia:** Simples, seguro, sem manipulação de `innerHTML`. Poderia usar `document.body.classList.toggle('ark-sidebar-open', !!open)` e sincronizar `aria-expanded` no botão toggle. Além disso, `initGlobalEscHandler` não fecha o drawer mobile (`ark-sidebar-open`) ao pressionar `Escape`.
- **Confronto com upstream:** N/A (componente exclusivo do tema ARK; não colide com classes de `luci-theme-bootstrap`).
- **Sugestão:** Sincronizar `toggle.setAttribute('aria-expanded', open ? 'true' : 'false')` e fechar `ark-sidebar-open` no `Escape`. Impacto: melhoria de acessibilidade e UX mobile.

### 7. `autoExpandActiveMenu()` (`root/www/luci-static/ark/ark-theme.js:L198-L211`) — Nota: A
- **O que faz e papel arquitetural:** Marca o item de submenu correspondente a `window.location.pathname` com `.active` e adiciona `.open` ao `<li class="dropdown">` pai em `#topmenu`.
- **Contrato / forma correta de chamar:** `autoExpandActiveMenu()` (sem argumentos); lê `window.location.pathname` e `#topmenu .dropdown-menu a`.
- **Chamadores reais e ordem:** `ark-theme.js:L215` (execução inicial) e `L217` (callback do `MutationObserver` em `#topmenu`).
- **Auditoria de engenharia:** Heurística `href.length > 15` (L204) evita falsos prefixos curtos, mas depende do comprimento de `/cgi-bin/luci/...` (se `cgi_prefix` for curto, ex.: `/luci/admin/a`, `href.length` pode ser `<= 15`). Retorna `undefined`, impedindo o chamador de saber se o link ativo já foi encontrado para desconectar o observer.
- **Confronto com upstream:** `menu-bootstrap.js:L68` gera links usando `L.url(url, child.name)`, cujo prefixo varia conforme `L.env.scriptname`.
- **Sugestão:** Comparar fronteira de segmento (`curPath === href || curPath.indexOf(href + '/') === 0`) e retornar `true` quando o item ativo for marcado, permitindo `obs.disconnect()`. Impacto: independe do tamanho do prefixo CGI e elimina observer persistente.

### 8. `ArkTheme.initGlobalEscHandler()` (`root/www/luci-static/ark/ark-theme.js:L223-L269`) — Nota: C
- **O que faz e papel arquitetural:** Handler global centralizado da tecla `Escape` para fechar `#ark-safety-modal`, modais nativos do LuCI, overlays customizados (`.ark-custom-overlay`, `.ex-modal-overlay`) e dropdowns abertos (`.dropdown.open`).
- **Contrato / forma correta de chamar:** `this.initGlobalEscHandler()` — chamado uma vez em `ArkTheme.init()`. Depende de `this._isApplyingModal`, `(window.L && window.L.ui) || window.ui` e `ArkTheme.restoreScroll`.
- **Chamadores reais e ordem:** `ark-theme.js:L92` (`init()`). (Verificado: não duplicado em `footer.ut`/`footer.htm`.)
- **Auditoria de engenharia:**
  - **Conflito com `ui.js:cancelModal` (`L6A-P1-46`):** Em L242-243, chama `luciUi.hideModal()` diretamente em vez de clicar no botão de cancelar/fechar do modal como faz o LuCI upstream. Isso oculta o overlay **sem disparar handlers de cancelamento** (ex.: `ui.uploadFile` ou modais de edição UCI que rejeitam/limpam estado no botão Cancel/Dismiss).
  - **Sempre executa `hideModal()` e `restoreScroll()` em todo `Escape` (L243, L252):** Mesmo quando **nenhum modal está aberto**, apertar `Escape` dispara `restoreScroll()` com 5 `window.scrollTo()`! Combinado com o bug de `recordScroll` (`L352` que nunca zera `savedScrollY`), apertar `Escape` no topo da página sem modal aberto pode puxar a página para baixo!
  - `L228-231`: Remove `#ark-safety-modal` diretamente com `safety.remove()` sem passar por um `closeModal()` centralizado (só não vaza `escHandler` porque este também recebe o mesmo evento `keydown` e se desregistra, mas é um acoplamento implícito frágil).
  - `L255-260`: Remove `.ark-custom-overlay, .ex-modal-overlay` do DOM sem notificar handlers de cleanup dos módulos SPA.
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/ui.js:L3898,L3977-3982` (`openwrt-24.10`) e `L4258-4263` (`openwrt-25.12`): `#modal_overlay` já escuta `keydown` via `cancelModal(ev)`, que no `Escape` localiza `.right > button, .right > .btn, .button-row > .btn` e chama `btn.click()`.
- **Sugestão:** Só acionar fechamento de modal LuCI e `restoreScroll()` quando `document.body.classList.contains('modal-overlay-active')` for verdadeiro; priorizar clique no botão de cancelar/fechar (como `ui.js:cancelModal`) antes de cair em `luciUi.hideModal()`.
  ```js
  // Antes (ark-theme.js:240-252)
  var luciUi = (window.L && window.L.ui) || window.ui;
  if (luciUi && typeof luciUi.hideModal === 'function') {
    try { luciUi.hideModal(); } catch (err) {}
  } ...
  document.body.classList.remove('modal-overlay-active');
  if (typeof ArkTheme.restoreScroll === 'function') ArkTheme.restoreScroll();
  // Depois
  if (document.body.classList.contains('modal-overlay-active')) {
    var cancelBtn = document.querySelector('#modal_overlay .right > button.cbi-button-neutral, #modal_overlay .right > .btn, #modal_overlay .button-row > .btn, #modal_overlay .ark-modal-close-btn');
    if (cancelBtn) {
      cancelBtn.click();
    } else {
      var luciUi = (window.L && window.L.ui) || window.ui;
      if (luciUi && typeof luciUi.hideModal === 'function') {
        try { luciUi.hideModal(); } catch (err) {}
      }
      document.body.classList.remove('modal-overlay-active');
      if (typeof ArkTheme.restoreScroll === 'function') ArkTheme.restoreScroll();
    }
  }
  ```
  Impacto: respeita callbacks de cancelamento do LuCI e elimina saltos espúrios de scroll ao pressionar `Escape` fora de modais.

### 9. `ArkTheme.enhanceModals()` (`root/www/luci-static/ark/ark-theme.js:L271-L342`) — Nota: B
- **O que faz e papel arquitetural:** Anexa fechamento por clique no backdrop `#modal_overlay` (exceto durante aplicação de alterações) e injeta botão fixo `×` (`.ark-modal-close-btn`) no topo direito de modais `.modal` / `.cbi-modal` ativos.
- **Contrato / forma correta de chamar:** `this.enhanceModals()` — chamado em `init()` e repetidamente em `observeDOM()` (incluindo em `/equipe-dashboard`). Marca `overlay._arkBound = true` para evitar duplicar o listener de clique no backdrop.
- **Chamadores reais e ordem:** `ark-theme.js:L89` (`init()`), `L3528` (`observeDOM` em `/equipe-dashboard`) e `L3536` (`observeDOM` nas demais rotas).
- **Auditoria de engenharia:**
  - `L294`: Redefine `this._isApplyingModal = function(m) { ... }` a cada execução do `observeDOM()` (a cada 150 ms de mutação DOM), criando alocações desnecessárias (`L6A-P1-46`).
  - `L283-288` e `L332-337`: Tanto o clique no backdrop quanto o botão `×` chamam `luciUi.hideModal()` diretamente, contornando botões de cancelar do modal (mesmo risco de Promises pendentes que `L6A-P1-46`). Além disso, como `luciUi.hideModal` já é envelopado em `initModalScrollPreservation` (L433-437) chamando `restoreScroll()`, a chamada explícita `ArkTheme.restoreScroll()` em L288 e L337 executa `restoreScroll()` **duas vezes** (10 chamadas `scrollTo`!).
  - `L328`: `closeBtn.innerHTML = '&times;'` é literal constante (sem XSS), mas `textContent = '\u00d7'` evitaria parser HTML.
  - `L326-327`: `aria-label` e `title` hardcoded em PT-BR (`'Fechar modal'` / `'Fechar'`).
- **Confronto com upstream:** `ui.js:L3951-3960` (`openwrt-24.10`) limpa `#modal_overlay > .modal` via `dom.content(dlg, ...)` a cada `showModal()`, removendo `.ark-modal-close-btn`, que é reinjetado 150 ms depois por `observeDOM()`.
- **Sugestão:** Mover `_isApplyingModal` para método do objeto `ArkTheme` (fora de `enhanceModals`), usar `textContent = '\u00d7'` e não chamar `restoreScroll()` em duplicidade quando `luciUi.hideModal()` já foi hookado. Impacto: menos alocações no hot-path de `observeDOM` e sem duplo `restoreScroll()`.

### 10. `isApplyingModal` / `this._isApplyingModal()` (`root/www/luci-static/ark/ark-theme.js:L294-L309`) — Nota: B
*(Função nomeada omitida pelo regex de `count_js.sh` devido à atribuição encadeada `var isApplyingModal = this._isApplyingModal = function(m)` — acrescentada explicitamente.)*
- **O que faz e papel arquitetural:** Detecta se um modal LuCI está em estado crítico/não-cancelável (aplicando mudanças UCI, reiniciando, salvando, rollback, verificando conectividade) para bloquear `Escape`, clique no backdrop e botão `×`.
- **Contrato / forma correta de chamar:** `this._isApplyingModal(modalEl)` — recebe `Element|null`, retorna `boolean`.
- **Chamadores reais e ordem:** `initGlobalEscHandler` (`L236`), `enhanceModals` backdrop click (`L280`), `enhanceModals` close button injection (`L315`).
- **Auditoria de engenharia:**
  - `L296`: Detecta spinners e barras de progresso (`.spinning, .cbi-progressbar, [data-indicator="apply"], .btn-spinner, .ark-spinner`) — bom sinal estrutural independente de idioma.
  - `L297-306`: Matching textual só cobre EN e PT (`apply/aplican`, `reboot/reinici`, `saving/salvan`, `rollback/revers`, `checking/verifican`), omitindo espanhol (`aplicando` casa em `aplican`, mas `guardando`, `comprobando`, `revirtiendo` não casam). Ainda, uma página de confirmação com título `"Confirmar Reinicialização"` ou `"Salvar configurações"` contendo `"reinici"` ou `"salvan"` no `<h4>` será erroneamente bloqueada de fechar via `Escape` e sem botão `×`!
- **Confronto com upstream:** `ui.js:L3951-3961` (`openwrt-24.10`) e `ui.js` `changes.apply` sempre inserem `<p class="spinning">` nos modais de progresso/apply/rollback, assim como `reboot.js:L47` (`<p class="spinning">`).
- **Sugestão:** Tornar `_isApplyingModal` método fixo de `ArkTheme` e basear a detecção nos elementos de estado (`.spinning`, `.cbi-progressbar`, `[data-indicator="apply"]`) somados a termos específicos de progresso contínuo (incluindo ES: `guardando`, `comprobando`), evitando falsos positivos em diálogos de confirmação de reboot/save. Impacto: evita travar modais fecháveis e cobre espanhol.

### 11. `ArkTheme.recordScroll()` (`root/www/luci-static/ark/ark-theme.js:L349-L357`) — Nota: C
- **O que faz e papel arquitetural:** Captura as posições verticais de rolagem (`window.scrollY`, `.main-right.scrollTop`, `.main.scrollTop`) enquanto nenhum modal está aberto, para posterior restauração.
- **Contrato / forma correta de chamar:** `this.recordScroll()` — sem argumentos; lê `this.isModalActive`, `document.body.classList` e atualiza `this.savedScrollY`, `this.savedMrScrollY`, `this.savedMainScrollY`.
- **Chamadores reais e ordem:** `onScroll` (`L400`), `luciUi.showModal` wrapper (`L414`), `bodyObs` MutationObserver (`L452`).
- **Auditoria de engenharia:**
  - **Bug real (`L6A-P1-46`):** As linhas `L352` (`if (winY > 0) this.savedScrollY = winY;`), `L354` (`if (mr && mr.scrollTop > 0)`) e `L356` (`if (m && m.scrollTop > 0)`) **nunca gravam `0`**! Se o usuário rolar até `y = 900`, voltar ao topo (`y = 0`) e abrir/fechar qualquer modal, `savedScrollY` permanece `900` e `restoreScroll()` arremessa a viewport de volta para `900`.
  - Executada em TODO evento `scroll` (window + document em fase capture!), chamando dois `document.querySelector` (`.main-right` e `.main`) em cada pixel rolado — custo desnecessário em mobile.
- **Confronto com upstream:** No tema ARK (`header.ut`), não existe `.main-right` nem `.main` (essas classes são do tema Argon); em `luci-theme-bootstrap` e `ark`, o scroll principal ocorre em `window`/`documentElement`.
- **Sugestão:** Gravar o valor real (inclusive `0`) sempre que `!this.isModalActive && !document.body.classList.contains('modal-overlay-active')`, e só capturar no momento imediatamente anterior à abertura do modal (`showModal` / `pointerdown`) ou throttled via `rAF`:
  ```js
  // Antes (ark-theme.js:351-356)
  var winY = window.scrollY || window.pageYOffset || document.documentElement.scrollTop || document.body.scrollTop || 0;
  if (winY > 0) this.savedScrollY = winY;
  // Depois
  this.savedScrollY = window.scrollY || window.pageYOffset || document.documentElement.scrollTop || document.body.scrollTop || 0;
  ```
  Impacto: corrige salto indesejado de scroll quando o usuário retorna ao topo antes de abrir um modal.

### 12. `ArkTheme.restoreScroll()` (`root/www/luci-static/ark/ark-theme.js:L359-L391`) — Nota: C
- **O que faz e papel arquitetural:** Desmarca `this.isModalActive = false` e reaplica as coordenadas salvas (`savedScrollY`, `savedMrScrollY`, `savedMainScrollY`) múltiplas vezes após o fechamento de um modal para neutralizar resets de scroll do navegador/LuCI.
- **Contrato / forma correta de chamar:** `ArkTheme.restoreScroll()` — sem argumentos. Exposta externamente via `window.ArkTheme.restoreScroll`.
- **Chamadores reais e ordem:** `initGlobalEscHandler` (`L252`), `enhanceModals` (`L288,L337`), `luciUi.hideModal` wrapper (`L435`), `bodyObs` MutationObserver (`L465`), e externamente em `src/core/formatters.js:L588`.
- **Auditoria de engenharia:**
  - **Scroll jump / timers sem cancelamento (`L6A-P1-46`):** Dispara `doRestore()` **6 vezes** (síncrona, 2× `requestAnimationFrame`, `setTimeout` 30ms, 100ms e 250ms) sem armazenar nem limpar os `timerId`s. Se o usuário rolar manualmente 50 ms após fechar o modal, os timers de 100 ms e 250 ms puxam a tela bruscamente de volta. Se `restoreScroll()` for chamado 2× no mesmo fechamento (ex.: `enhanceModals:L337` + `hideModal:L435`), são agendados 12 scrolls.
- **Confronto com upstream:** `ui.js:L3972-3975` (`openwrt-24.10`) apenas remove `modal-overlay-active` e chama `modalDiv.blur()`; o salto de scroll em navegadores ocorre no `focus()`/`blur()` síncrono + primeiro frame de layout (1 `rAF` resolve sem precisar de 250 ms).
- **Sugestão:** Cancelar timers pendentes (`this._restoreTimers`), interromper se o usuário iniciar rolagem (`wheel`/`touchstart`) e limitar a restauração a 1 chamada síncrona + 1 `requestAnimationFrame`. Impacto: elimina "luta de scroll" com o usuário após fechar modais.

### 13. `doRestore()` (`root/www/luci-static/ark/ark-theme.js:L365-L379`) — Nota: B
- **O que faz e papel arquitetural:** Closure auxiliar dentro de `restoreScroll()` que escreve `targetY`, `targetMrY` e `targetMainY` em `window.scrollTo`, `documentElement.scrollTop`, `body.scrollTop`, `.main-right` e `.main`.
- **Contrato / forma correta de chamar:** `doRestore()` — sem parâmetros, fecha sobre `targetY`, `targetMrY`, `targetMainY`.
- **Chamadores reais e ordem:** `ark-theme.js:L381,L384,L385,L388,L389,L390` (dentro de `restoreScroll`).
- **Auditoria de engenharia:** Se `targetY === 0`, não restaura nada (por causa do `if (targetY > 0)`), reforçando o bug de `recordScroll` quando o navegador saltou para longe do topo. Fora disso, sem risco de exceção nem XSS.
- **Confronto com upstream:** `window.scrollTo({ top: targetY, behavior: 'instant' })` (ou `window.scrollTo(0, targetY)`) é suficiente sem precisar escrever em `documentElement.scrollTop` e `body.scrollTop` simultaneamente.
- **Sugestão:** Checar `if (targetY >= 0)` (evitando apenas restaurar se um novo modal abriu: `if (self.isModalActive) return;`). Impacto: evita restaurar scroll sobre um segundo modal aberto rapidamente dentro da janela de 250 ms.

### 14. `ArkTheme.initModalScrollPreservation()` (`root/www/luci-static/ark/ark-theme.js:L393-L472`) — Nota: B
- **O que faz e papel arquitetural:** Inicializa preservação de scroll em modais mediante três mecanismos combinados: listeners passivos de `scroll`, monkey-patch de `luciUi.showModal`/`hideModal` (com retry em 500 ms e 1.500 ms) e `MutationObserver` no atributo `class` de `document.body`.
- **Contrato / forma correta de chamar:** `this.initModalScrollPreservation()` — idempotente via `self._scrollPreserveInit`.
- **Chamadores reais e ordem:** `ark-theme.js:L90` (`init()`).
- **Auditoria de engenharia:**
  - Positivo: possui guarda de idempotência (`L395-396`) e usa `{ passive: true }` nos listeners de scroll (`L402-403`).
  - `L402-403`: Registra `onScroll` tanto em `window` quanto em `document` (`capture: true`), disparando `recordScroll()` **duas vezes** em cada scroll da página principal.
  - `L441-443`: Tenta `hookUi()` apenas em `0ms`, `500ms` e `1500ms`. Em roteadores lentos ou conexões móveis onde `L.require('ui')` leva > 1,5 s, `luciUi` nunca é hookado (embora `bodyObs` sirva de fallback parcial).
  - `L447-471`: `bodyObs` nunca é desconectado (aceitável por ser singleton de vida inteira da página e restrito a `attributeFilter: ['class']`, baixo custo).
- **Confronto com upstream:** `luci.js:L2200` carrega `ui` assincronamente; o evento `luci-loaded` (`ui.js:L3918`) ou `L.require('ui').then(...)` é a forma determinística de aguardar `ui` sem polling por `setTimeout(500/1500)`.
- **Sugestão:** Usar `document.addEventListener('luci-loaded', hookUi, { once: true })` (ou `L.require('ui').then(hookUi)`) em vez dos `setTimeout(500/1500)` arbitrários, e remover o listener duplicado de `window` mantendo só `document` capture com throttle `rAF`. Impacto: gancho determinístico em redes lentas e menos trabalho por frame de scroll.

### 15. `onScroll()` (`root/www/luci-static/ark/ark-theme.js:L399-L401`) — Nota: B
- **O que faz e papel arquitetural:** Callback de rolagem que encaminha para `self.recordScroll()`.
- **Contrato / forma correta de chamar:** Invocado por eventos `scroll` em `window` e `document` (capture).
- **Chamadores reais e ordem:** `ark-theme.js:L402,L403`.
- **Auditoria de engenharia:** Chamado sem throttle/debounce em dose dupla (`window` + `document` capture), executando `document.querySelector` em cada evento de rolagem.
- **Confronto com upstream:** N/A (MDN `scroll` event recomenda throttling via `requestAnimationFrame`).
- **Sugestão:** Envolver com guarda `rAF` e evitar registro duplicado em `window` + `document`. Impacto: reduz jank de rolagem em dispositivos móveis fracos.

### 16. `hookUi()` (`root/www/luci-static/ark/ark-theme.js:L406-L439`) — Nota: B
- **O que faz e papel arquitetural:** Localiza `(window.L && window.L.ui) || window.ui` e envolve `showModal` e `hideModal` para preservar/restaurar scroll e desfocar inputs em mobile ao abrir modal.
- **Contrato / forma correta de chamar:** `hookUi()` — sem argumentos; idempotente por `luciUi._arkScrollHooked = true`.
- **Chamadores reais e ordem:** `ark-theme.js:L441,L442,L443` (em `initModalScrollPreservation`).
- **Auditoria de engenharia:**
  - Atenção de compatibilidade: `ui.js:L3909-3910` (`openwrt-24.10` / `openwrt-25.12`) cria aliases antigos `L.showModal = this.showModal` e `L.hideModal = this.hideModal` no `__init__()` **por referência direta à função original**. Substituir `luciUi.showModal` depois não intercepta chamadas via `L.showModal(...)` ou `window.showModal(...)` (`cbi.js:L755`), dependendo do `bodyObs` como fallback.
  - Positivo: preserva retorno `res` e encaminha `this` e `arguments` com `apply`.
- **Confronto com upstream:** `ui.js:L3909-3910` e `cbi.js:L755-761` (`openwrt-24.10`); `luci.js:L2471-2478` confirma que `L.ui` é exposto no protótipo de `L` após `L.require('ui')`.
- **Sugestão:** Caso `hookUi` substitua `luciUi.showModal`/`hideModal`, sincronizar também `L.showModal`/`L.hideModal` quando presentes, ou concentrar a lógica no `bodyObs` evitando monkey-patch redundante. Impacto: comportamento consistente entre views modernas (`ui.showModal`) e legadas (`L.showModal`).

### 17. `luciUi.showModal()` wrapper (`root/www/luci-static/ark/ark-theme.js:L413-L428`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper em torno de `LuCI.ui.showModal`: registra scroll antes de abrir o modal, marca `self.isModalActive = true`, chama `origShow` e em telas móveis/touch agenda blur de inputs focados e reset de `#modal_overlay.scrollTop`.
- **Contrato / forma correta de chamar:** Mesma assinatura de `LuCI.ui.showModal(title, children, ...classes)`. Retorna o nó DOM `.modal` devolvido por `origShow`.
- **Chamadores reais e ordem:** Invocado por qualquer view LuCI ou módulo ARK que chame `ui.showModal(...)` após `hookUi()`.
- **Auditoria de engenharia:** Preserva valor de retorno e argumentos; não muta dados de usuário nem usa `innerHTML`. Pequena duplicação com o bloco de `bodyObs` em `L454-463` (se `showModal` abrir modal pela primeira vez, `self.isModalActive = true` já impede `bodyObs` de disparar o segundo `setTimeout`, o que é bom).
- **Confronto com upstream:** `ui.js:L3951-3961` (`openwrt-24.10`) já faz `modalDiv.scrollTop = 0; modalDiv.focus();` em `showModal()`, portanto o `blur()` do `activeElement` focado anteriormente no fundo é útil especificamente para recolher teclado virtual iOS/Android.
- **Sugestão:** Extrair o helper de blur mobile (`resetMobileModalFocus()`) para eliminar duplicação entre `L417-426` e `L454-463`. Impacto: menor tamanho do bundle.

### 18. `setTimeout` callback em `luciUi.showModal` (`root/www/luci-static/ark/ark-theme.js:L418-L425`) — Nota: A
*(Callback anônimo capturado pelo regex de `count_js.sh` na linha 418 — fichado individualmente para cobertura integral 72/72.)*
- **O que faz e papel arquitetural:** Executa no próximo macrotask (`delay = 0`) o `blur()` de `INPUT`/`SELECT`/`TEXTAREA` ativo e zera `scrollTop` de `#modal_overlay` em viewports mobile/touch.
- **Contrato / forma correta de chamar:** Callback de `setTimeout(..., 0)` dentro de `luciUi.showModal`.
- **Chamadores reais e ordem:** `ark-theme.js:L418`.
- **Auditoria de engenharia:** Atenção sutil: se o modal recém-aberto focar intencionalmente um `<input>` *dentro* do próprio modal (ex.: campo de senha ou busca no modal), este `setTimeout(..., 0)` desfoca o input do próprio modal! Deveria verificar `!ov.contains(act)`.
- **Confronto com upstream:** `ui.js:L3958-3959` foca `#modal_overlay`, mas views que chamam `input.focus()` logo após `ui.showModal()` perdem foco no mobile.
- **Sugestão:** Condicionar o blur a `if (act && ov && !ov.contains(act) && /^(INPUT|SELECT|TEXTAREA)$/.test(act.tagName))`. Impacto: evita desfocar inputs pertencentes ao próprio modal.

### 19. `luciUi.hideModal()` wrapper (`root/www/luci-static/ark/ark-theme.js:L433-L437`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper em torno de `LuCI.ui.hideModal` que executa `origHide` e dispara `self.restoreScroll()`.
- **Contrato / forma correta de chamar:** `ui.hideModal()` — sem argumentos obrigatórios; repassa retorno de `origHide`.
- **Chamadores reais e ordem:** Chamado por views LuCI, módulos SPA (`src/modules/*.js`) e internamente por `initGlobalEscHandler`/`enhanceModals`.
- **Auditoria de engenharia:** Em `ui.js:L3968-3970`, a documentação upstream ressalta explicitamente que `ui.hideModal` é stand-alone e pode ser passado como callback direto de evento (`click: ui.hideModal`) sem `bind`. Este wrapper fecha sobre `self` (não depende de `this`), preservando essa propriedade — bom! Porém, quando chamado por `enhanceModals:L285,L334`, que em seguida chama `ArkTheme.restoreScroll()` de novo, causa dupla execução de `restoreScroll()`.
- **Confronto com upstream:** `ui.js:L3968-3975` (`openwrt-24.10` / `openwrt-25.12`), `https://openwrt.github.io/luci/jsapi/luci/ui`.
- **Sugestão:** Só executar `self.restoreScroll()` se `self.isModalActive` ainda for `true` (ou remover chamadas redundantes em `enhanceModals`). Impacto: elimina chamadas duplicadas de `restoreScroll()`.

### 20. `setTimeout` callback em `bodyObs` (`root/www/luci-static/ark/ark-theme.js:L455-L462`) — Nota: A
*(Callback anônimo capturado pelo regex de `count_js.sh` na linha 455 — fichado individualmente para cobertura integral 72/72.)*
- **O que faz e papel arquitetural:** Replica no fallback `MutationObserver` de `document.body[class]` o `blur()` de inputs e reset de `#modal_overlay.scrollTop` em telas móveis/touch quando `modal-overlay-active` é adicionado fora do wrapper `luciUi.showModal`.
- **Contrato / forma correta de chamar:** Callback de `setTimeout(..., 0)` dentro de `bodyObs` em `initModalScrollPreservation`.
- **Chamadores reais e ordem:** `ark-theme.js:L455`.
- **Auditoria de engenharia:** Mesmo detalhe de `L418-425`: código duplicado e desfoca `act` mesmo se `act` já estiver dentro de `#modal_overlay`.
- **Confronto com upstream:** `ui.js:L3957-3959` (`openwrt-24.10`).
- **Sugestão:** Compartilhar helper com `L418-425` verificando `!ov.contains(act)`. Impacto: evita código duplicado e protege foco dentro do modal.

### 21. `ArkTheme.injectFeatureGuides()` (`root/www/luci-static/ark/ark-theme.js:L474-L555`) — Nota: B
- **O que faz e papel arquitetural:** Injeta o banner recolhível `<details id="ark-feature-guide">` em 22 rotas nativas do LuCI, carregando `ark-guides.js` sob demanda (lazy-load via `<script async>`) apenas nessas rotas para manter o payload inicial do tema abaixo de 60 KiB gzip.
- **Contrato / forma correta de chamar:** `this.injectFeatureGuides()` — sem argumentos. Lê `location.pathname`, `document.documentElement.lang`, `window.ARK_THEME_GUIDES`, flags `ArkTheme._guidesLoading`/`_guidesFailed`.
- **Chamadores reais e ordem:** `ark-theme.js:L116` (`init()`), `L519` (`s.onload`), `L3539` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Positivo:** Lazy-loading real comprovado (`scripts/verify_wave3_ui.py:L161-204`), só injeta `<script>` quando a rota pertence a `guideRoutes`.
  - `L481-488`: Lista `guideRoutes` inclui `/status/iptables` mas **omite `/status/nftables`** (rota padrão em OpenWrt 24.10/25.12 com `fw4`, `L6A-P1-43`).
  - `L506`: Fallback `window.ARK_VERSION || '1.5.14'` obsoleto (`L6A-P2-40`).
  - `L545`: Usa `box.innerHTML` interpolando `guide.title`, `guide.serve`, `guide.fazer`, `guide.rec` sem `escHtml()` (`L6A-P1-40`). Hoje todas essas strings vêm de literais estáticos em `ark-guides.js`, mas `window.ARK_THEME_GUIDES` é global e `escHtml()` / `textContent` tornaria o sink imune a XSS por defesa em profundidade.
  - `L537-545`: Em `/network/wireless`, `observeDOM()` chama `injectFeatureGuides()` repetidamente; se `ark-guides.js` retornar `{ skip: true }` (mesma banda `data-ark-band`), não reconstrói — bom! Porém quando muda a banda (ex.: tri-band detectado após carregamento), reescreve `box.innerHTML` fechando `<details>` se o usuário o tivesse aberto (não preserva `box.open`, embora mantenha o elemento `box`).
- **Confronto com upstream:** `modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json:L42,63` (`openwrt-24.10` / `openwrt-25.12`) usa `admin/status/nftables` para `fw4`.
- **Sugestão:** Incluir `'/status/nftables'` em `guideRoutes`, escapar `guide.*` com `escHtml()` (ou montar nós com `createElement`/`textContent`) e alinhar fallback de versão. Impacto: guias funcionando em 24.10/25.12 `fw4` e eliminação de sink `innerHTML` sem escape.

### 22. `s.onload()` em `injectFeatureGuides` (`root/www/luci-static/ark/ark-theme.js:L517-L520`) — Nota: A
- **O que faz e papel arquitetural:** Callback disparado quando `ark-guides.js` termina de carregar sob demanda; limpa `_guidesLoading` e re-invoca `ArkTheme.injectFeatureGuides()` para renderizar o banner.
- **Contrato / forma correta de chamar:** Handler nativo `HTMLScriptElement.onload`.
- **Chamadores reais e ordem:** `ark-theme.js:L517`.
- **Auditoria de engenharia:** Risco menor de loop de rede caso `ark-guides.js` carregue com sucesso (HTTP 200) mas não defina `window.ARK_THEME_GUIDES` (ex.: proxy retornando página HTML de login/erro 200): `_guidesLoading` volta a `false` sem marcar `_guidesFailed`, então `ArkTheme.injectFeatureGuides()` em L519 injetaria outro `<script>` infinitamente!
- **Confronto com upstream:** `luci.js:L2654` detecta sessão expirada via HTTP 403 `X-LuCI-Login-Required`, mas arquivos estáticos ou proxies podem retornar 200 inválido.
- **Sugestão:** Verificar `if (typeof window.ARK_THEME_GUIDES === 'function') { ArkTheme.injectFeatureGuides(); } else { ArkTheme._guidesFailed = true; }`. Impacto: impede loop infinito de injeção de `<script>` em respostas corrompidas.

### 23. `s.onerror()` em `injectFeatureGuides` (`root/www/luci-static/ark/ark-theme.js:L521-L524`) — Nota: S
- **O que faz e papel arquitetural:** Callback de erro do carregamento lazy de `ark-guides.js`; limpa `_guidesLoading` e define `_guidesFailed = true` para evitar retentativas contínuas no `observeDOM()`.
- **Contrato / forma correta de chamar:** Handler nativo `HTMLScriptElement.onerror`.
- **Chamadores reais e ordem:** `ark-theme.js:L521`.
- **Auditoria de engenharia:** Evita tempestade de requisições 404 em mutações subsequentes do DOM; limpo e seguro.
- **Confronto com upstream:** N/A (padrão DOM `HTMLScriptElement`).
- **Sugestão:** Nenhuma (Nota S).

### 24. `ArkTheme.enhanceTabs()` (`root/www/luci-static/ark/ark-theme.js:L557-L630`) — Nota: C
- **O que faz e papel arquitetural:** Decora abas específicas (`Initscripts` / `Local Startup`), adiciona feedback visual de clique (`scale(0.96)`) e injeta um switcher delegado de abas `[data-tab]` em `ul.cbi-tabmenu, ul.tabs, #tabmenu`.
- **Contrato / forma correta de chamar:** `this.enhanceTabs()` — chamado no `init()` e no `observeDOM()`. Usa `data-ark-click-bound` e `data-ark-tab-delegated` para evitar duplicar listeners.
- **Chamadores reais e ordem:** `ark-theme.js:L87` (`init()`), `L3534` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Bug funcional / quebra do contrato LuCI (`L6A-P1-45`):**
    1. Em L602-610, altera imediatamente `cbi-tab` / `cbi-tab-disabled` nos `li[data-tab]`. Se o handler nativo `LuCI.ui.tabs.handleTab` rodar depois na mesma cadeia de evento, ele testa `if (!tab.classList.contains('cbi-tab-disabled')) return;` (`ui.js:L4572`) e **aborta sem disparar `CustomEvent('cbi-tab-active')` nem salvar a aba ativa via `setActiveTabId()`**!
    2. Em L615, usa `group.querySelectorAll('[data-tab]')` (descendentes em qualquer profundidade), alterando `data-tab-active` e `style.display = 'none'` em **sub-abas aninhadas** (ex.: abas internas de interfaces/firewall/wireless dentro de um painel de aba pai!).
    3. Em L620/623, força `p.style.display = 'block'` / `'none'` inline, conflitando com views que usam `display: flex` ou `grid` no painel de aba.
  - `L569-575`: Sobrescreve `Initscripts` e `Local Startup` com texto hardcoded em PT-BR mesmo quando o idioma do painel é `en` ou `es` (`L6A-P2-41`).
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/ui.js:L4565-4593` (`openwrt-24.10`) e `L4848-4876` (`openwrt-25.12`) iteram estritamente `group.childNodes`, disparam `pane.dispatchEvent(new CustomEvent('cbi-tab-active', { detail: { tab: name } }))` e persistem índice via `setActiveTabId(pane, index)`.
- **Sugestão (`L6A-P1-45`):** Remover o switcher duplicado de L590-628 (deixando o nativo `LuCI.ui.tabs` gerenciar `cbi-tab-active` e persistência) ou atuar apenas em fallback sobre filhos diretos sem `style.display` inline e disparando `cbi-tab-active`:
```js
// Antes (root/www/luci-static/ark/ark-theme.js:L590-L628)
menu.addEventListener('click', function(ev) {
  ...
  tab.classList.remove('cbi-tab-disabled');
  tab.classList.add('cbi-tab');
  var panes = group.querySelectorAll('[data-tab]');
  panes.forEach(function(p) {
    p.setAttribute('data-tab-active', isMatch ? 'true' : 'false');
    p.style.display = isMatch ? 'block' : 'none';
  });
});

// Depois (delega ao LuCI.ui.tabs nativo; apenas decora feedback visual sem mutar classes antes do handleTab)
if (window.L && window.L.ui && window.L.ui.tabs && typeof window.L.ui.tabs.handleTab === 'function') {
  return; // LuCI.ui.tabs nativo já controla [data-tab], filhos diretos e evento cbi-tab-active
}
menu.addEventListener('click', function(ev) {
  var li = ev.target && ev.target.closest('li[data-tab]');
  if (!li || li.parentNode !== menu) return;
  var name = li.getAttribute('data-tab');
  Array.prototype.forEach.call(group.children, function(pane) {
    if (pane.hasAttribute('data-tab')) {
      var active = (pane.getAttribute('data-tab') === name);
      pane.setAttribute('data-tab-active', active ? 'true' : 'false');
      if (active) pane.dispatchEvent(new CustomEvent('cbi-tab-active', { detail: { tab: name } }));
    }
  });
});
```
Impacto: corrige abas aninhadas e restaura eventos `cbi-tab-active` em views LuCI 24.10/25.12.

### 25. `ArkTheme.translateRemainingUI()` (`root/www/luci-static/ark/ark-theme.js:L632-L891`) — Nota: C
- **O que faz e papel arquitetural:** Aplica tradução client-side de textos residuais em inglês nas páginas nativas do LuCI (usando dicionários inline `dict` PT-BR e `dictEs` ES) e injeta o banner de recuperação `.ark-revert-banner` quando detecta seção CBI vazia.
- **Contrato / forma correta de chamar:** `this.translateRemainingUI()` — sem argumentos. Lê `document.documentElement.lang`; retorna imediatamente se começar com `'en'`.
- **Chamadores reais e ordem:** `ark-theme.js:L117` (`init()`), `L3540` (`observeDOM()`), `scripts/verify_all_fixes_visual.py:L77`.
- **Auditoria de engenharia:**
  - **Destruição de nós filhos DOM (`L6A-P2-41`):** Ao contrário do bloco 1 (L766-776, que trata `a.children.length === 0` e atualiza só `TEXT_NODE`), os blocos 3 (`btns` L814/817), 4 (`headings` L826), 5 (`placeholders` L833), 6 (`dropdownItems` L846, `descrs` L852) e 7 (`#indicators` L859) atribuem `el.textContent = activeDict[t]` diretamente. Se o elemento tiver filhos (`<span class="ark-sort-icon">`, `<abbr>`, badges ou `<span data-indicator>` dentro de `#indicators`), `textContent = ...` **apaga toda a subárvore filha e seus listeners**! (Ex.: em `#indicators`, `ui.js:L2661` cria `<span data-indicator="poll-status">Refreshing</span>` clicável; L859 troca o `textContent` do container `#indicators` inteiro, destruindo o `<span>` e o listener de pausar/retomar polling!)
  - **Custo no hot-path (`L6A-P1-44`):** Recria dois objetos literais grandes (`dict` e `dictEs`, ~120 entradas cada) e executa 9 `document.querySelectorAll` globais a cada ciclo de 150 ms do `observeDOM()`.
  - **Erros de i18n (`L6A-P2-41`):** `L737` contém erro em `dictEs`: `'NAT Rules': 'Regras de NAT'` (português em vez de `'Reglas de NAT'`). O banner `.ark-revert-banner` (L878) está hardcoded apenas em PT-BR (mesmo para `lang=es`).
  - Sem XSS: só escreve strings literais estáticas via `textContent` e HTML fixo em L878.
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/luci.js:L2660-2663` (`openwrt-24.10`) mostra que `#indicators` contém filhos interativos com handlers de clique (`uiClass.showIndicator('poll-status', _('Refreshing'), ...)`), que não podem ter `ind.textContent` sobrescrito no container pai.
- **Sugestão:** Mover `dict`/`dictEs` para constantes de módulo (fora do corpo chamado no `observeDOM`), criar helper `replaceOwnTextNode(el, translated)` que nunca apague elementos filhos, corrigir `dictEs['NAT Rules']` para `'Reglas de NAT'` e traduzir `.ark-revert-banner` para ES. Impacto: preserva indicadores clicáveis/ícones de ordenação do LuCI e reduz GC/CPU no `observeDOM()`.

### 26. `ArkTheme.enhancePasswordFields()` (`root/www/luci-static/ark/ark-theme.js:L893-L1020`) — Nota: B
- **O que faz e papel arquitetural:** Suprime o botão nativo `*` de revelar senha do LuCI, envolve inputs `input[type="password"]` visíveis em `.ark-pwd-wrap` com botão olho (`.ark-pwd-toggle`) e adiciona um medidor de força de senha (`.ark-pwd-meter`) na página `/system/admin`.
- **Contrato / forma correta de chamar:** `this.enhancePasswordFields()` — sem argumentos. Marca inputs processados com `data-ark-eye="true"`.
- **Chamadores reais e ordem:** `ark-theme.js:L85` (`init()`), `L3529` (`observeDOM` em `/equipe-dashboard`) e `L3532` (`observeDOM` nas demais rotas).
- **Auditoria de engenharia:**
  - Positivo: ignora corretamente inputs ocultos de autofill do LuCI (`position === 'absolute'`, `aria-hidden === 'true'`, `tabIndex === -1`, sem `id`/`name`, conforme `ark-theme-ui/SKILL.md` Seção 6).
  - **Acessibilidade e política fraca (`L6A-P2-43`):**
    1. `L942`: `toggle.tabIndex = -1` impede usuários de teclado de alternar a visibilidade da senha; `L939-940` hardcoda `title`/`aria-label` em PT-BR.
    2. `L898,L926`: A condição `txt === ''` oculta com `display: none !important` qualquer botão com `title`/`aria-label` contendo `password`/`senha` cujo texto seja vazio (ex.: botão com ícone SVG puro).
    3. `L1011-1015`: Classifica qualquer senha com `>= 8` caracteres (mesmo `"12345678"` ou `"00000000"`) como `"Força: Forte 🛡️"`, e exige apenas 4 caracteres (`setCustomValidity` só bloqueia `< 4`).
  - `L972`: `meter.innerHTML` interpola apenas constantes literais (`lblPrompt`, `lblRule`) — sem XSS.
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/password.js:L23-35` (`openwrt-24.10`) avalia força real por classes de caracteres (`strongRegex` exige >=8 com maiúscula, minúscula, dígito e símbolo; `mediumRegex` exige >=7 com 2 classes; `enoughRegex` exige >=6).
- **Sugestão:** Remover `toggle.tabIndex = -1`, internacionalizar `aria-label`/`title`, alinhar o medidor com classes de caracteres (`password.js:L25-27`) e remover `txt === ''` do supressor de botões legados. Impacto: melhora acessibilidade de teclado e evita falsa sensação de segurança em senhas triviais.

### 27. `ArkTheme.enhanceTablesAndLogs()` (`root/www/luci-static/ark/ark-theme.js:L1022-L1206`) — Nota: B
- **O que faz e papel arquitetural:** Injeta barra de filtragem em tempo real acima de tabelas longas (`>= 6` linhas e `> 2` colunas) e barra de pesquisa + botões Copiar Log e Baixar `.txt` acima de logs `#syslog`, `#dmesg`, `textarea[name="syslog"]`, `pre.log`.
- **Contrato / forma correta de chamar:** `this.enhanceTablesAndLogs()` — sem argumentos. Marca elementos via `data-ark-filtered="true"` e `data-ark-enhanced="true"`.
- **Chamadores reais e ordem:** `ark-theme.js:L86` (`init()`), `L3533` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Dados congelados (`L6A-P2-42`):** Em `L1029`, `var rows = tbl.querySelectorAll(...)` cria uma `NodeList` estática na criação da barra. Quando views LuCI atualizam a tabela via `cbi_update_table` / `poll` (DHCP leases, processos, estações associadas), o filtro continua iterando nós antigos removidos do DOM e não filtra as novas linhas. De forma análoga, `L1091` (`rawLogLines`) é lido uma única vez na primeira carga (> 200 chars).
  - **i18n (`L6A-P2-41`):** Todos os placeholders, contadores (`itens`, `Nenhum resultado`, `linhas`) e botões (`Copiar Log`, `Baixar (.txt)`) são hardcoded em PT-BR.
  - Positivo: não usa `alert()`/`confirm()`; `URL.revokeObjectURL(url)` é chamado após o download (L1197, atenção: em alguns browsers Safari antigos revogar síncrono antes do click concluir pode abortar download — recomendado `setTimeout(..., 1000)`).
  - Sem XSS: `rows.length` é inteiro (`L1043`); `L1087` é HTML estático; filtro e download usam `textContent`/`value`.
- **Confronto com upstream:** `cbi.js:L744-754` (`openwrt-24.10`) substitui linhas em tabelas dinâmicas via `L.ui.Table.prototype.update()`, invalidando referências de `NodeList` mantidas em closure.
- **Sugestão:** Reconsultar `tbl.querySelectorAll('tbody > tr, div.tr:not(.table-titles)')` dentro do handler `input` (L1050) e adiar `URL.revokeObjectURL(url)` em `setTimeout(..., 1000)`. Impacto: busca permanece funcional após polling do LuCI e evita falha intermitente de download no Safari.

### 28. `setLogText()` (`root/www/luci-static/ark/ark-theme.js:L1099-L1105`) — Nota: S
- **O que faz e papel arquitetural:** Helper interno de `enhanceTablesAndLogs` que grava texto filtrado no elemento de log (`textarea.value` ou `pre.textContent`).
- **Contrato / forma correta de chamar:** `setLogText(text)` — recebe `string`; usa `logEl` da closure.
- **Chamadores reais e ordem:** `ark-theme.js:L1114,L1120` (handler `input` de `.ark-log-filter`).
- **Auditoria de engenharia:** Seguro contra XSS (usa `.value` ou `.textContent`, nunca `innerHTML`).
- **Confronto com upstream:** Compatível tanto com `#syslog` (`<textarea>`) do `luci-mod-status` 24.10/25.12 quanto com `<pre class="log">` legado.
- **Sugestão:** Nenhuma (Nota S).

### 29. `getLogText()` (`root/www/luci-static/ark/ark-theme.js:L1107-L1109`) — Nota: S
- **O que faz e papel arquitetural:** Helper interno de `enhanceTablesAndLogs` que lê o conteúdo textual corrente do elemento de log (`logEl.value` ou `logEl.textContent`).
- **Contrato / forma correta de chamar:** `getLogText()` — sem parâmetros, retorna `string`.
- **Chamadores reais e ordem:** `ark-theme.js:L1127` (copiar log) e `L1179` (baixar log `.txt`).
- **Auditoria de engenharia:** Conciso, trata ambos os tipos de elemento (`<textarea>` e `<pre>`).
- **Confronto com upstream:** Coerente com o DOM de `syslog.js` e `dmesg.js` do LuCI 24.10/25.12.
- **Sugestão:** Nenhuma (Nota S).

### 30. `fallbackCopy()` (`root/www/luci-static/ark/ark-theme.js:L1140-L1163`) — Nota: A
- **O que faz e papel arquitetural:** Fallback de cópia para clipboard via `<textarea>` temporário fora da tela + `document.execCommand('copy')` quando `navigator.clipboard` não está disponível (comum em acesso HTTP local `http://192.168.x.1` sem HTTPS).
- **Contrato / forma correta de chamar:** `fallbackCopy()` — fecha sobre `textToCopy`, `copyBtn`, `showCopiedFeedback`.
- **Chamadores reais e ordem:** `ark-theme.js:L1134` (catch de `navigator.clipboard.writeText`) e `L1137` (contexto não-seguro HTTP).
- **Auditoria de engenharia:** Remove o `<textarea>` imediatamente após `execCommand('copy')`; porém se `document.execCommand` lançar exceção (raro), `document.body.removeChild(ta)` em `L1152` seria pulado deixando o `<textarea>` órfão no `document.body` (deveria estar em `finally`). Labels de erro hardcoded em PT-BR (`L1156,L1160`).
- **Confronto com upstream:** `navigator.clipboard` exige *Secure Context* (HTTPS ou `localhost`, MDN Clipboard API), logo o fallback `execCommand('copy')` é necessário para roteadores OpenWrt acessados via HTTP na LAN.
- **Sugestão:** Envolver `document.body.removeChild(ta)` em bloco `finally` e definir `ta.setAttribute('readonly', '')` para não abrir teclado virtual no iOS. Impacto: evita vazamento de elemento em erro e melhora UX iOS.

### 31. `showCopiedFeedback()` (`root/www/luci-static/ark/ark-theme.js:L1165-L1174`) — Nota: A
- **O que faz e papel arquitetural:** Exibe confirmação visual temporária (`✅ Copiado!`, fundo verde `#10b981`) no botão de copiar log e restaura o texto/estilo original após 2 segundos.
- **Contrato / forma correta de chamar:** `showCopiedFeedback()` — sem argumentos; usa `copyBtn` da closure.
- **Chamadores reais e ordem:** `ark-theme.js:L1132` e `L1154`.
- **Auditoria de engenharia:** Seguro (`textContent`). Se clicado repetidamente dentro de 2s, múltiplos `setTimeout` concorrem (menor). Texto hardcoded em PT-BR (`L1166,L1170`).
- **Confronto com upstream:** N/A (UI própria do tema ARK).
- **Sugestão:** Guardar timer em variável local e fazer `clearTimeout` antes de agendar novo. Impacto: evita flicker em cliques rápidos.

### 32. `setTimeout` callback em `showCopiedFeedback` (`root/www/luci-static/ark/ark-theme.js:L1169-L1173`) — Nota: A
*(Callback anônimo capturado pelo regex de `count_js.sh` na linha 1169 — fichado individualmente para cobertura integral 72/72.)*
- **O que faz e papel arquitetural:** Restaura o rótulo `'📋 Copiar Log'` e limpa inline `background`/`color` de `copyBtn` após 2.000 ms.
- **Contrato / forma correta de chamar:** Callback de `setTimeout(..., 2000)` dentro de `showCopiedFeedback`.
- **Chamadores reais e ordem:** `ark-theme.js:L1169`.
- **Auditoria de engenharia:** Rótulo hardcoded em PT-BR; nenhum vazamento persistente (one-shot de 2s).
- **Confronto com upstream:** N/A.
- **Sugestão:** Internacionalizar rótulo de restauração. Impacto: consistência i18n EN/ES.

### 33. `setTimeout` callback em `dlBtn` click (`root/www/luci-static/ark/ark-theme.js:L1200-L1202`) — Nota: A
*(Callback anônimo capturado pelo regex de `count_js.sh` na linha 1200 — fichado individualmente para cobertura integral 72/72.)*
- **O que faz e papel arquitetural:** Restaura o texto de `dlBtn` de `'✅ Baixando...'` para `'📥 Baixar (.txt)'` após 2.000 ms.
- **Contrato / forma correta de chamar:** Callback de `setTimeout(..., 2000)` no handler `click` de `dlBtn`.
- **Chamadores reais e ordem:** `ark-theme.js:L1200`.
- **Auditoria de engenharia:** Seguro (`textContent`), one-shot 2s; texto hardcoded em PT-BR.
- **Confronto com upstream:** N/A.
- **Sugestão:** Internacionalizar texto do botão. Impacto: consistência i18n EN/ES.

### 34. `ArkTheme.enhanceSafetyModals()` (`root/www/luci-static/ark/ark-theme.js:L1208-L1316`) — Nota: D
- **O que faz e papel arquitetural:** Intercepta em fase de captura (`useCapture = true`) cliques em botões destrutivos (Reboot em `/system/reboot`, Factory Reset em `/system/flash` e remoção de seções CBI em todo o LuCI) para exigir confirmação via `showSafetyDialog()`.
- **Contrato / forma correta de chamar:** `this.enhanceSafetyModals()` — sem argumentos. Marca botões interceptados com `data-ark-safe="true"`.
- **Chamadores reais e ordem:** `ark-theme.js:L88` (`init()`), `L3535` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Bug P0 catastrófico (`L6A-P0-41`):**
    1. Em `/system/reboot` (`L1213`), seleciona `document.querySelectorAll('button.cbi-button, input[type="submit"], button[type="submit"]')` **sem excluir `#ark-safety-modal` nem `#modal_overlay`**.
    2. Em `/system/flash` (`L1242`), seleciona `document.querySelectorAll('button.cbi-button-negative, input[name*="reset"], button[name*="reset"]')` **sem excluir `#ark-safety-modal` nem `#modal_overlay`**.
    3. Quando o usuário clica em Reboot ou Reset, `showSafetyDialog()` injeta `#ark-safety-modal` no `document.body` com botões `<button class="cbi-button cbi-button-neutral ark-modal-cancel">` e `<button class="cbi-button cbi-button-negative ark-modal-confirm">` (`L1327`).
    4. Essa inserção dispara o `MutationObserver` de `observeDOM()` (`L3521`), que **150 ms depois** executa `self.enhanceSafetyModals()` (`L3535`) — **anexando o listener de captura com `stopImmediatePropagation()` aos próprios botões do modal de segurança**!
    5. Resultado: em `/system/reboot`, clicar em **"Sim, Reiniciar Agora"** ou até em **"Cancelar"** reabre o modal em loop infinito; em `/system/flash`, clicar em **"Apagar Tudo e Restaurar"** reabre o modal em loop infinito (e cada reabertura chama `existing.remove()` vazando `escHandler`!). Em `/system/reboot`, qualquer botão `.cbi-button` dentro do modal de "Unsaved changes" também é sequestrado como reboot!
  - `L1294,L1296`: Ponto positivo — escapa `actionName` e `secTitle` com `escHtml()` antes de compor `msg` HTML.
  - `L1225-1308`: Textos hardcoded exclusivamente em PT-BR (`L6A-P2-41`).
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/reboot.js:L31-34` (`openwrt-24.10`) usa `button.cbi-button.cbi-button-action.important`; `flash.js:L406-408` cria botão `reset` dentro de `#cbi-json-actions-reset`.
- **Sugestão:** Restringir os seletores ao `#view` excluindo explicitamente `#ark-safety-modal` e `#modal_overlay`, e estreitar o seletor de reboot/reset:
  ```js
  // Antes (ark-theme.js:1213, 1242)
  var rebootBtns = document.querySelectorAll('button.cbi-button, input[type="submit"], button[type="submit"]');
  var resetBtns = document.querySelectorAll('button.cbi-button-negative, input[name*="reset"], button[name*="reset"]');
  // Depois
  var viewRoot = document.getElementById('view') || document.getElementById('maincontent');
  if (viewRoot && location.pathname.indexOf('/system/reboot') !== -1) {
    var rebootBtns = viewRoot.querySelectorAll('button.cbi-button-action, input[type="submit"], button[type="submit"]');
    rebootBtns.forEach(function(btn) {
      if (btn.closest('#ark-safety-modal, #modal_overlay')) return;
      ...
    });
  }
  if (viewRoot && location.pathname.indexOf('/system/flash') !== -1) {
    var resetBtns = viewRoot.querySelectorAll('#cbi-json-actions-reset button, #ark-reset-slot button, button.cbi-button-negative, input[name*="reset"], button[name*="reset"]');
    resetBtns.forEach(function(btn) {
      if (btn.closest('#ark-safety-modal, #modal_overlay')) return;
      ...
    });
  }
  ```
  Impacto: elimina o loop infinito que trava Reboot e Factory Reset na UI.

### 35. `onConfirm()` [Reboot] em `enhanceSafetyModals` (`root/www/luci-static/ark/ark-theme.js:L1230-L1234`) — Nota: C
- **O que faz e papel arquitetural:** Callback de confirmação do diálogo de reinicialização: marca `data-confirmed="true"`, exibe tela cheia `showCountdownScreen(75s)` e re-dispara `btn.click()`.
- **Contrato / forma correta de chamar:** Invocado por `showSafetyDialog` ao clicar em `.ark-modal-confirm`.
- **Chamadores reais e ordem:** `ark-theme.js:L1342` (via `opts.onConfirm`).
- **Auditoria de engenharia:** Exibe `showCountdownScreen` (`z-index: 99999`, sem escape) **antes** de saber se o RPC `system.reboot` de `reboot.js:L40` teve sucesso (`L6A-P2-46`). Se o RPC falhar (erro de ACL/sessão), o `ui.addNotification` do LuCI fica escondido atrás da tela de 75s. Além disso, nunca remove `data-confirmed="true"` (ao contrário de L1280 no delete).
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/reboot.js:L39-59` (`openwrt-24.10`) já exibe modal nativo `L.ui.showModal(_('Rebooting…'), ...)` e chama `L.ui.awaitReconnect()` somente após `callReboot()` responder `0`.
- **Sugestão:** Não sobrepor `showCountdownScreen` ao `L.ui.awaitReconnect()` nativo do LuCI (ou só exibi-lo se `reboot.js` legado sem `awaitReconnect` estiver ativo). Impacto: permite ver erros reais de reboot e reconecta assim que o roteador voltar (em vez de esperar 75s fixos).

### 36. `onConfirm()` [Factory Reset] em `enhanceSafetyModals` (`root/www/luci-static/ark/ark-theme.js:L1259-L1263`) — Nota: C
- **O que faz e papel arquitetural:** Callback de confirmação do diálogo de restauração de fábrica em `/system/flash`: marca `data-confirmed="true"`, abre tela cheia `showCountdownScreen(120s)` e chama `btn.click()`.
- **Contrato / forma correta de chamar:** Invocado por `showSafetyDialog` via `opts.onConfirm`.
- **Chamadores reais e ordem:** `ark-theme.js:L1342`.
- **Auditoria de engenharia:** **Problema grave de UX (`L6A-P2-46`):** Em `flash.js` do LuCI 24.10/25.12, clicar em `Perform reset` abre primeiro um **modal nativo de confirmação do próprio LuCI (`ui.showModal` / `confirm`)**! Ao cobrir a tela com `showCountdownScreen` (`z-index: 99999`) **antes** de `btn.click()`, o usuário nunca vê o segundo modal nativo do LuCI e o reset real **nem sequer chega a ser executado** se o botão nativo exigir confirmação interna (ou fica preso 120s em countdown falso e recarrega a página intacta!).
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/flash.js:L406-408` (`openwrt-24.10`) dispara `handleReset`, que abre `ui.showModal(_('Reset to defaults'), ...)` aguardando confirmação no botão `Continue` antes de executar `fs.exec('/sbin/firstboot', ['-r', '-y'])`.
- **Sugestão:** Em `/system/flash`, remover `self.showCountdownScreen(...)` deste `onConfirm` e apenas delegar `btn.click()` (ou integrar-se ao botão de confirmação final do modal nativo). Impacto: evita countdown falso de 120s sobrepondo o modal real do `firstboot`.

### 37. `onConfirm()` [Delete CBI] em `enhanceSafetyModals` (`root/www/luci-static/ark/ark-theme.js:L1309-L1312`) — Nota: A
- **O que faz e papel arquitetural:** Callback de confirmação para remoção de seções CBI (uHTTPd, Interfaces, Firewall): marca `data-confirmed="true"` e re-dispara `btn.click()` para que o handler nativo do LuCI execute a remoção.
- **Contrato / forma correta de chamar:** Invocado por `showSafetyDialog` via `opts.onConfirm`.
- **Chamadores reais e ordem:** `ark-theme.js:L1342`.
- **Auditoria de engenharia:** Corretamente limpa `data-confirmed` na reentrada em `L1280` (`btn.removeAttribute('data-confirmed')`) permitindo futuras interceptações se o botão persistir no DOM. Seguro.
- **Confronto com upstream:** Compatível com botões `cbi-button-remove` e `cbi.rts.*` de `form.js` e CBI Lua.
- **Sugestão:** Nenhuma crítica; opcionalmente checar `if (btn.isConnected) btn.click();`. Impacto: defensivo contra remoção concorrente.

### 38. `ArkTheme.showSafetyDialog()` (`root/www/luci-static/ark/ark-theme.js:L1318-L1351`) — Nota: C
- **O que faz e papel arquitetural:** Renderiza modal de confirmação de segurança (`#ark-safety-modal`) com ícone, título, corpo HTML, botões Cancelar/Confirmar e listener `Escape` próprio.
- **Contrato / forma correta de chamar:** `ArkTheme.showSafetyDialog({ title, icon, type, message, confirmText, onConfirm })`. Anexa `#ark-safety-modal` ao `document.body` e registra `keydown` em `document`.
- **Chamadores reais e ordem:** `ark-theme.js:L1224,L1253,L1303` (e acessível publicamente em `window.ArkTheme.showSafetyDialog`).
- **Auditoria de engenharia:**
  - **Vazamento de listener (`L6A-P0-41`):** Em `L1319-1320`, se já houver um `#ark-safety-modal` aberto, `existing.remove()` remove o DOM **sem remover o `escHandler` da instância anterior** do `document`!
  - **Sink `innerHTML` sem sanitização de `opts.message` (`L6A-P1-40`):** `L1326` interpola `opts.message` diretamente em `overlay.innerHTML` (enquanto `opts.type`, `opts.icon`, `opts.title` e `opts.confirmText` usam `escHtml`). Como `ArkTheme` é API pública global, qualquer chamador que passe dados não escapados em `opts.message` cria XSS.
  - **Desvio da skill `ark-theme-ui` Seção 4 (`L6A-P2-46`):** Não implementa a trava de countdown de 2 segundos no botão confirmar (`"Confirmar (2s)..."`) exigida para ações críticas. Também não fecha ao clicar no backdrop nem tem `role="dialog"` / `aria-modal="true"`.
  - Botão `"Cancelar"` hardcoded em PT-BR (`L1327`).
- **Confronto com upstream:** `ui.js:L3900-3904` (`openwrt-24.10`) usa `role="dialog"`, `aria-modal="true"` e `dom.create`/`E()` sem `innerHTML`.
- **Sugestão:** Armazenar referência `this._activeSafetyClose` para chamar `closeModal()` anterior antes de criar um novo modal; aceitar `Node`/`Array` em `opts.message` (ou escapar quando `opts.allowHtml !== true`); adicionar `role="dialog" aria-modal="true"` e trava opcional de 2s para `type === 'danger'`. Impacto: elimina vazamento de listener `keydown`, fecha superfície XSS e alinha acessibilidade/governança.

### 39. `closeModal()` em `showSafetyDialog` (`root/www/luci-static/ark/ark-theme.js:L1331-L1334`) — Nota: A
- **O que faz e papel arquitetural:** Desregistra `escHandler` de `document` e remove o elemento `overlay` (`#ark-safety-modal`) do DOM.
- **Contrato / forma correta de chamar:** `closeModal()` — sem argumentos; fecha sobre `escHandler` e `overlay`.
- **Chamadores reais e ordem:** `ark-theme.js:L1337` (cancelar), `L1341` (confirmar), `L1347` (`escHandler`).
- **Auditoria de engenharia:** Faz cleanup correto de `document.removeEventListener('keydown', escHandler)`, mas não é acessível externamente por `initGlobalEscHandler` (`L230`) nem pela abertura subsequente de `showSafetyDialog` (`L1320`).
- **Confronto com upstream:** N/A (helper interno).
- **Sugestão:** Salvar `overlay._arkClose = closeModal` para que `L230` e `L1320` sempre invoquem `existing._arkClose()` em vez de `existing.remove()`. Impacto: garante cleanup determinístico de `escHandler` em qualquer caminho de fechamento.

### 40. `escHandler()` em `showSafetyDialog` (`root/www/luci-static/ark/ark-theme.js:L1345-L1349`) — Nota: A
- **O que faz e papel arquitetural:** Handler de `keydown` registrado em `document` enquanto `#ark-safety-modal` está aberto, fechando-o ao pressionar `Escape`.
- **Contrato / forma correta de chamar:** Callback de `document.addEventListener('keydown', escHandler)`.
- **Chamadores reais e ordem:** `ark-theme.js:L1350` (registrado) e `L1332` (removido).
- **Auditoria de engenharia:** Duplica parcialmente o passo 1 de `initGlobalEscHandler` (`L228-232`). Quando `Escape` é pressionado, `initGlobalEscHandler` remove o DOM primeiro e este handler roda em seguida limpando a si mesmo. Se `#ark-safety-modal` for removido por `L1320` (`existing.remove()`), este listener permanece anexado a `document` até o usuário apertar `Escape`.
- **Confronto com upstream:** N/A.
- **Sugestão:** Delegar o fechamento ao `initGlobalEscHandler` chamando `safety._arkClose()` e remover este segundo listener global, eliminando a duplicação de handlers `Escape`. Impacto: zero vazamento de listener `keydown`.

### 41. `ArkTheme.showCountdownScreen()` (`root/www/luci-static/ark/ark-theme.js:L1353-L1374`) — Nota: C
- **O que faz e papel arquitetural:** Exibe overlay de tela cheia (`.ark-fullscreen-overlay`) com barra de progresso e contagem regressiva de `seconds` segundos, chamando `location.reload()` ao chegar a zero.
- **Contrato / forma correta de chamar:** `ArkTheme.showCountdownScreen(title, seconds, note)` — `title: string`, `seconds: number > 0`, `note: string`.
- **Chamadores reais e ordem:** `ark-theme.js:L1232` (reboot, 75s) e `L1261` (reset, 120s); exposta em `window.ArkTheme.showCountdownScreen`.
- **Auditoria de engenharia:**
  - **XSS em API pública (`L6A-P1-40`):** `L1356` interpola `title`, `seconds` e `note` **sem `escHtml()`** em `scr.innerHTML`!
  - **Duplicação de IDs / `setInterval` sem cleanup (`L6A-P2-46`):** Usa IDs globais fixos `#ark-timer-val` e `#ark-timer-bar` sem remover overlay anterior; se chamada 2×, cria dois intervalos e dois elementos com mesmo ID. Se `seconds <= 0` ou `NaN`, `(seconds - remaining) / seconds` resulta em `NaN`/`Infinity`. Não oferece escape caso a ação falhe.
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/ui.js` oferece `ui.awaitReconnect()`, que sonda o roteador periodicamente e recarrega assim que volta (em vez de timer cego).
- **Sugestão:** Escapar `title` e `note` com `escHtml()`, coercionar `var total = Math.max(1, parseInt(seconds, 10) || 60)`, usar `scr.querySelector(...)` em vez de IDs globais, e limpar intervalo anterior antes de iniciar novo. Impacto: corrige XSS na API pública e elimina timers/IDs duplicados.

### 42. `ArkTheme.enhanceInterfaceBadges()` (`root/www/luci-static/ark/ark-theme.js:L1376-L1392`) — Nota: S
- **O que faz e papel arquitetural:** Decora badges `.ifacebadge` do LuCI com um ícone contextual (🏠 LAN, ⚡ WAN, 📡 WLAN/Radio, 🌐 genérico) usando `createElement` + `textContent` + `prepend`.
- **Contrato / forma correta de chamar:** `this.enhanceInterfaceBadges()` — idempotente via classe `ark-styled`.
- **Chamadores reais e ordem:** `ark-theme.js:L91` (`init()`), `L3537` (`observeDOM()`).
- **Auditoria de engenharia:** Idempotente, seguro contra XSS (`textContent`, zero `innerHTML`), leve. Apenas usa `Element.prototype.prepend` (suportado em todos os browsers modernos 2018+; compatível com LuCI 24.10/25.12 que já exige ES6+).
- **Confronto com upstream:** Não altera atributos nem filhos originais de `.ifacebadge` usados por `interfaces.js` e `firewall`.
- **Sugestão:** Nenhuma (Nota S).

### 43. `ArkTheme.applyPageTransforms()` (`root/www/luci-static/ark/ark-theme.js:L1394-L1437`) — Nota: B
- **O que faz e papel arquitetural:** Roteador central de transformações visuais específicas por rota do LuCI (`location.pathname`), despachando 13 transformadores dedicados (overview, flash, reboot, diagnostics, wireless, routes, interfaces, admin, iptables, processes, realtime, channel_analysis, leds, nlbw).
- **Contrato / forma correta de chamar:** `this.applyPageTransforms()` — sem argumentos; retorna cedo na tela de login.
- **Chamadores reais e ordem:** `ark-theme.js:L94` (`init()`), `L3542` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Compatibilidade 24.10/25.12 (`L6A-P1-43`):** `L1413` só reconhece `/status/iptables`, ignorando `/status/nftables` (fw4 padrão no OpenWrt 23.05/24.10/25.12).
  - **Polling duplicado (`L6A-P1-44`):** `L1417-1428` cria `this._procPoll` a cada 300 ms em `/status/processes`, duplicando o `procPoll` já criado em `init()` (`L105-115`).
  - `L1430`: Estilo condensado em linha única (`} else if (path.indexOf("/status/channel_analysis") !== -1) { this.transformChannelAnalysis();`), dificultando manutenção.
  - `L1436`: Chama `hideRedundantOverviewSections()` no final de qualquer rota (que felizmente faz guarda de rota logo na L2206).
- **Confronto com upstream:** `modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json:L42,63` (`openwrt-24.10`/`25.12`) confirma que o caminho padrão para `fw4` é `admin/status/nftables`.
- **Sugestão:** Remover a duplicação de `procPoll` em `init()` mantendo apenas `this._procPoll` aqui, e adicionar suporte/detecção para `/status/nftables`. Impacto: reduz timers em `/status/processes` e amplia cobertura `fw4`.

### 44. `ArkTheme.enhanceNetlinkCharts()` (`root/www/luci-static/ark/ark-theme.js:L1439-L1488`) — Nota: C
- **O que faz e papel arquitetural:** Na rota `/nlbw/display`, faz monkey-patch em `window.Chart.prototype.Doughnut` e `Chart.defaults.global` para aplicar paleta escura moderna aos gráficos de rosca do `luci-app-nlbwmon`.
- **Contrato / forma correta de chamar:** `this.enhanceNetlinkCharts()` — sem argumentos; sai imediatamente se rota não contiver `/nlbw/display`.
- **Chamadores reais e ordem:** `ark-theme.js:L93` (`init()`), `L1434` (`applyPageTransforms()`), `L3538` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Multiplicação de `setInterval` (`L6A-P1-44`):** Se `window.Chart` ainda não estiver carregado quando `init()`, `applyPageTransforms()` e `observeDOM()` rodarem (cada mutação DOM a cada 150 ms!), `L1480` cria **um novo `setInterval(..., 100)` a cada chamada** sem guarda (`if (this._chartPoll) return;`), empilhando dezenas de intervalos concorrentes por 5 segundos!
  - **Compatibilidade de versão (`L6A-P2-44`):** `Chart.prototype.Doughnut` e `Chart.defaults.global` são APIs exclusivas do **Chart.js v1.x** (removidas em Chart.js v2+/v3+/v4+). Se `luci-app-nlbwmon` ou outro plugin carregar Chart.js >= 2, `origDoughnut` será `undefined` e `origDoughnut.call(...)` em `L1466` lançará `TypeError` se alguém chamar `Doughnut` (hoje protegido apenas porque `L1452` só falharia se chamado, mas deveria testar `typeof origDoughnut === 'function'`).
- **Confronto com upstream:** `luci-app-nlbwmon` em `openwrt-24.10` ainda usa wrapper compatível com Chart.js v1 (`new Chart(ctx).Doughnut(...)`), mas `Chart.prototype.Doughnut` deve ser checado com `typeof` antes de envolver.
- **Sugestão:** Guardar o timer em `this._chartPoll` (não criar novo se já ativo), checar `typeof window.Chart.prototype.Doughnut === 'function'` antes de patchar e remover a chamada redundante em `init():L93`. Impacto: elimina empilhamento de timers de 100 ms e previne crash em Chart.js v2+.

### 45. `hookChart()` em `enhanceNetlinkCharts` (`root/www/luci-static/ark/ark-theme.js:L1448-L1476`) — Nota: B
- **O que faz e papel arquitetural:** Aplica o patch idempotente (`_arkHooked = true`) em `window.Chart.prototype.Doughnut` e configura cores de tooltip em `Chart.defaults.global`.
- **Contrato / forma correta de chamar:** `hookChart()` — sem argumentos; fecha sobre `cyberpunkPalette`.
- **Chamadores reais e ordem:** `ark-theme.js:L1478,L1482`.
- **Auditoria de engenharia:** Não verifica `typeof window.Chart.prototype.Doughnut === 'function'` antes de sobrescrevê-lo (`L1451-1452`). No mais, usa flag `_arkHooked` para idempotência e não tem risco XSS.
- **Confronto com upstream:** Chart.js v1 vs v2+.
- **Sugestão:** Adicionar `if (typeof origDoughnut === 'function')` antes de reatribuir `window.Chart.prototype.Doughnut`. Impacto: segurança contra versões futuras do Chart.js.

### 46. `window.Chart.prototype.Doughnut()` wrapper (`root/www/luci-static/ark/ark-theme.js:L1452-L1467`) — Nota: A
- **O que faz e papel arquitetural:** Intercepta criação de gráficos Doughnut do `nlbwmon`, ajustando borda/recorte interno e substituindo cores padrão pela paleta escura ARK.
- **Contrato / forma correta de chamar:** `chart.Doughnut(data, opts)` — mesma assinatura do Chart.js v1.
- **Chamadores reais e ordem:** Invocado por `luci-app-nlbwmon` em `/nlbw/display`.
- **Auditoria de engenharia:** Muta `seg.color` diretamente nos objetos de `data` (efeito colateral aceitável para `nlbwmon`), verifica `Array.isArray(data)` e preserva retorno de `origDoughnut.call(this, data, opts)`. Sem XSS nem vazamento.
- **Confronto com upstream:** Compatível com `luci-app-nlbwmon` Chart.js v1 (`#cccccc` é a cor de placeholder vazio no `nlbwmon`).
- **Sugestão:** Proteger `if (!seg) return;` dentro do `data.forEach` caso algum segmento seja nulo. Impacto: defensivo.

### 47. `ArkTheme.transformStatusRealtime()` (`root/www/luci-static/ark/ark-theme.js:L1490-L1511`) — Nota: A
- **O que faz e papel arquitetural:** Estiliza os gráficos `<svg>` em `/status/realtime` (fundo do container pai, cor das linhas de grade `<line>` e rótulos `<text>`).
- **Contrato / forma correta de chamar:** `this.transformStatusRealtime()` — sem argumentos.
- **Chamadores reais e ordem:** `ark-theme.js:L1430` (`applyPageTransforms`).
- **Auditoria de engenharia:** `document.querySelectorAll('svg')` seleciona **todos** os SVGs da página inteira (inclusive possíveis ícones SVG em sidebar/alertas/botões), aplicando `ark-realtime-chart-card` e `box-shadow` ao `parentElement` de qualquer `<svg>`! Deveria limitar a `#view svg` ou `.cbi-section svg`. Reexecuta estilos inline a cada ciclo do `observeDOM()` (sem marcação de estilizado, mas idempotente). Sem XSS.
- **Confronto com upstream:** Os gráficos de `/status/realtime` (bandwidth, load, wireless, connections) renderizam `<svg>` dentro de `#view` (`embed` ou `<svg>` inline nas versões recentes 24.10/25.12).
- **Sugestão:** Restringir seletor para `var view = document.getElementById('view') || document.getElementById('maincontent'); view.querySelectorAll('svg#bwsvg, svg#loadsvg, svg#connsvg, svg#wifisvg, .cbi-section svg')`. Impacto: evita estilizar ícones SVG alheios fora dos gráficos.

### 48. `ArkTheme.transformChannelAnalysis()` (`root/www/luci-static/ark/ark-theme.js:L1513-L1668`) — Nota: B
- **O que faz e papel arquitetural:** Na rota `/status/channel_analysis`, injeta o painel `#ark-smart-survey` e consulta `iwinfo.survey` via `L.rpc.declare` + `L.require('network')` para renderizar barras de ocupação espectral (airtime congestion `busy_time / active_time`) por rádio e canal (2.4 / 5 / 6 GHz).
- **Contrato / forma correta de chamar:** `this.transformChannelAnalysis()` — sem argumentos; idempotente via `#ark-smart-survey`. Depende de `L.require('network')`, `L.rpc.declare` e ACL `iwinfo.survey` (concedida pela própria view `luci-mod-status-channel_analysis`).
- **Chamadores reais e ordem:** `ark-theme.js:L100` (`chanPoll` em `init()`), `L1430` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Sink `innerHTML` parcialmente escapado (`L6A-P1-40`):** `title` (`L1617`) e `err` (`L1661,L1665`) usam `escHtml()`, mas `meta.ch`, `ch.mhz` e `meta.badge` (`L1642-1644`) entram brutos em `out` -> `innerHTML`. Embora `ch.mhz` normalmente seja inteiro vindo de `iwinfo`, falta coerção `Number(ch.mhz)` e `escHtml(meta.badge)`.
  - **Null dereference em navegação / ausência do nó:** Em `L1599,L1659,L1661,L1665`, faz `document.getElementById('ark-survey-bars').innerHTML = ...` dentro de callbacks assíncronos sem checar se o elemento ainda existe no DOM (`var el = document.getElementById('ark-survey-bars'); if (el) ...`).
  - **Cálculo de canal 6 GHz (`L1630`):** Para canais 6 GHz fora de `channelMeta`, a fórmula `((ch.mhz - 5000)/5)` está errada (no 6 GHz IEEE 802.11ax/be, `ch = (mhz - 5950) / 5`, exceto ch 2 = 5935 MHz!).
  - **Tratamento de erro incompleto:** `net.getWifiDevices().then(...)` (`L1574`) não tem `.catch()`, nem `d.getWifiNetworks()` / `fnSurvey(ifname)` tratam rejeição individual (se um rádio falhar `iwinfo.survey`, `Promise.all` falha todos os rádios).
  - Textos hardcoded em PT-BR (`L1525-1665`, `L6A-P2-41`).
- **Confronto com upstream:** `modules/luci-mod-status/htdocs/luci-static/resources/view/status/channel_analysis.js:L12,19,402` (`openwrt-24.10`) usa o objeto `iwinfo` e elemento `#channel_graph` (compatível com a guarda `L1518`). `iwinfo.survey` retorna `{ results: [{ mhz, noise, active_time, busy_time, ... }] }`.
- **Sugestão:** Coercionar `var mhz = Number(ch.mhz) || 0`, aplicar `escHtml()` em `meta.ch`/`meta.badge`, corrigir fórmula 6 GHz `(mhz - 5950) / 5`, checar existência de `#ark-survey-bars` antes de escrever e usar `.catch(() => null)` por rádio antes do `Promise.all`. Impacto: segurança XSS defensiva, suporte real a 6 GHz e resiliência quando um rádio não suporta survey.

### 49. `ArkTheme.transformStatusProcesses()` (`root/www/luci-static/ark/ark-theme.js:L1669-L1774`) — Nota: C
- **O que faz e papel arquitetural:** Transforma a página `/status/processes`: injeta barra superior com atalho para Serviços, detecta placeholder vazio acionando `recoverProcessList()`, adiciona badges `⚡ Kernel`/`🟢 Ativo`, aplica estimativa de RAM para `> 99%`, estiliza botões SIGHUP/SIGTERM/SIGKILL, torna tabela ordenável (`makeProcessesTableSortable`) e injeta RSS real (`injectRealProcessMemory`).
- **Contrato / forma correta de chamar:** `this.transformStatusProcesses()` — sem argumentos.
- **Chamadores reais e ordem:** `ark-theme.js:L111` (`procPoll` em `init()`), `L1416,L1424` (`applyPageTransforms`), `L1835` (`recoverProcessList`).
- **Auditoria de engenharia:**
  - **URL hardcoded (`L6A-P1-43`):** `L1678` usa `href="/cgi-bin/luci/admin/system/startup"` em vez de `L.url('admin/system/startup')`.
  - **Sink `innerHTML` sem `escHtml` (`L6A-P1-40`):** `L1757` e `L1763` escrevem `btn.innerHTML = '<span class="ark-btn-icon">⚠️</span> ' + text;` e `'🛑 ' + text` usando `text` lido de `btn.textContent || btn.value` sem `escHtml(text)`.
  - **Heurística artificial `VSZ/2` (`L6A-P2-44`):** `L1728-1734` substitui `%MEM > 99` por `~ (rawRam/2).toFixed(1)% (RSS est.)` — número fabricado sem fundamento (Go/AdGuard pode ter VSZ 160% e RSS 3%, exibindo falsos `80.0% (RSS est.)` caso `ark-theme-ro` falhe).
  - **Bug sutil com `translateRemainingUI`:** `L1715` checa `rawCmd.indexOf('[') === 0 && rawCmd.lastIndexOf(']') === rawCmd.length - 1` (ok antes do badge); porém `L1750-1758` procura `'suspender'|'hangup'|'hup'|'recarregar'`, `'terminar'|'term'`, `'matar'|'kill'` — em PT-BR de `translateRemainingUI` (`L678-679`), `'Terminate'` foi traduzido para `'Finalizar (TERM)'` (casa em `'term'`) e `'Kill'` para `'Forçar Parada (KILL)'` (casa em `'kill'`), mas em espanhol `'Forzar Parada (KILL)'` ok; e o botão HUP é renomeado hardcoded para `'Recarregar'` mesmo em EN/ES (`L1752`).
- **Confronto com upstream:** `modules/luci-mod-status/htdocs/luci-static/resources/view/status/processes.js:L62-82` (`openwrt-24.10`) gera `<table class="table">` com 6 colunas (`PID`, `Owner`, `Command`, `CPU`, `MEM`, ações) — compatível com `cells.length < 6`.
- **Sugestão:** Usar `L.url('admin/system/startup')` (com fallback `'/cgi-bin/luci/admin/system/startup'`), aplicar `escHtml(text)` em `L1757/1763` e remover a heurística arbitrária `rawRam/2` aguardando o RSS real de `injectRealProcessMemory` (ou mostrar `>99% VSZ`). Impacto: compatibilidade de prefixo CGI, higiene XSS e telemetria honesta.

### 50. `ArkTheme.recoverProcessList()` (`root/www/luci-static/ark/ark-theme.js:L1776-L1844`) — Nota: D
- **O que faz e papel arquitetural:** Tenta recuperar automaticamente a tabela de processos em `/status/processes` quando o LuCI renderiza o placeholder `"No information available"`, consultando `luci.getProcessList` e repovoando a tabela via `window.cbi_update_table`.
- **Contrato / forma correta de chamar:** `this.recoverProcessList(view)` — recebe container DOM `view`. Controlada por `_recoveringProcesses` e throttle `_lastProcessRecovery` (6.000 ms).
- **Chamadores reais e ordem:** `ark-theme.js:L1700` (`transformStatusProcesses`) e `L1809` (`makeSignalHandler`).
- **Auditoria de engenharia:**
  - **Bug P0 comprovado (`L6A-P0-40`):** `L1788` chama **`L.require(['rpc', 'ui', 'fs']).then(...)`** passando um **Array**! No LuCI upstream, `L.require(name)` aceita exclusivamente uma **`string`** e executa `name.replace(/\./g, '/')` imediatamente sem `try`/Promise — lançando **`TypeError: name.replace is not a function`** de forma síncrona **antes** do `.catch()` de `L1841`!
  - **Deadlock permanente:** Como `this._recoveringProcesses = true` é atribuído em `L1781` antes da chamada que lança sincronamente, a flag **nunca volta para `false`** — impedindo qualquer nova tentativa.
  - Em `L1818-1822`: botões recriados têm rótulos hardcoded em PT-BR (`Recarregar`, `Terminar`, `Matar`).
  - **Sink XSS sutil via `LuCI.dom.append` (`L6A-P1-40`):** `L1816` faz `E('span', { 'style': 'word-break: break-word' }, proc.COMMAND)` passando `proc.COMMAND` como **`string` crua** (em vez de array `[proc.COMMAND]`). Conforme `luci.js:L1311-1333` (`openwrt-24.10`), `DOM.append(node, children)` só usa `document.createTextNode()` quando `children` é `Array` — para string crua executa **`node.innerHTML = `${children}``**! Logo qualquer argumento de linha de comando contendo `<...>` em `ps` vira injeção HTML direta (mesma armadilha herdada do `processes.js:L39` upstream).
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/luci.js:L1311-1333,L2388-2400` (`openwrt-24.10`) e `L2458-2470` (`openwrt-25.12`), e `https://openwrt.github.io/luci/jsapi/luci` — assinatura oficial é `require(name, from = [])` onde `name` é `{string}`, e `DOM.append` exige `[str]` para `createTextNode`. `processes.js:L7-60` mostra o uso padrão com `cbi_update_table`.
- **Sugestão:** Substituir `L.require(['rpc', 'ui', 'fs'])` por `Promise.all([L.require('rpc'), L.require('ui'), L.require('fs')])` dentro de `try/catch` garantindo reset de `_recoveringProcesses`, e envolver `proc.COMMAND` em array `[proc.COMMAND]` em `L1816`:
  ```js
  // Antes (ark-theme.js:1788-1789, 1816)
  L.require(['rpc', 'ui', 'fs']).then(function(deps) {
    var rpc = deps[0], ui = deps[1], fs = deps[2];
    ...
    var cmdEl = (typeof E === 'function') ? E('span', { 'style': 'word-break: break-word' }, proc.COMMAND) : proc.COMMAND;
  // Depois
  Promise.all([L.require('rpc'), L.require('ui'), L.require('fs')]).then(function(deps) {
    var rpc = deps[0], ui = deps[1], fs = deps[2];
    ...
    var cmdEl = (typeof E === 'function') ? E('span', { 'style': 'word-break: break-word' }, [String(proc.COMMAND || '')]) : String(proc.COMMAND || '');
  ```
  Impacto: restaura totalmente a funcionalidade de recuperação da tabela de processos (hoje 100% quebrada) e fecha o sink XSS em `proc.COMMAND` via `DOM.append`.

### 51. `makeSignalHandler()` em `recoverProcessList` (`root/www/luci-static/ark/ark-theme.js:L1805-L1815`) — Nota: C
- **O que faz e papel arquitetural:** Factory de handler de clique que envia sinal POSIX (`1` SIGHUP, `15` SIGTERM, `9` SIGKILL) ao `pid` selecionado via `fs.exec('/bin/kill', ['-' + signum, String(pid)])` e recarrega a lista de processos.
- **Contrato / forma correta de chamar:** `makeSignalHandler(signum, pid)` — retorna função `() => Promise`.
- **Chamadores reais e ordem:** `ark-theme.js:L1818,L1820,L1822` (dentro de `recoverProcessList`).
- **Auditoria de engenharia:**
  - **Bug lógico (`L6A-P2-44`):** `L1808-1810` chama `callLuciProcessList().then(function(newProcs) { self.recoverProcessList(view); })` — **descarta `newProcs`** e chama `recoverProcessList(view)`, que (a) faz um segundo RPC redundante `callLuciProcessList()`, e (b) **falha silenciosamente** nos primeiros 6 segundos após a carga por causa do throttle `now - this._lastProcessRecovery < 6000` (`L1779`)!
  - Segurança: passa argumentos separados em array `['-' + signum, String(pid)]` para `fs.exec('/bin/kill', ...)` (sem shell injection); notificação de erro usa `document.createTextNode(e.message)` (sem XSS).
- **Confronto com upstream:** `modules/luci-mod-status/htdocs/luci-static/resources/view/status/processes.js:L18-24` (`openwrt-24.10`) usa `fs.exec('/bin/kill', ...)` e passa `processes` diretamente para `this.updateTable('.table', processes)` sem RPC duplo nem throttle.
- **Sugestão:** Extrair função `renderProcessRows(table, processes)` e chamá-la diretamente com `newProcs` em `L1809`. Impacto: elimina RPC redundante e garante atualização imediata da tabela após matar um processo.

### 52. `ArkTheme.injectRealProcessMemory()` (`root/www/luci-static/ark/ark-theme.js:L1846-L1926`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `/usr/libexec/ark-theme-ro system-processes-telemetry` via `fs.exec`, mapeia PIDs para consumo real de memória física (RSS em MB e % RAM) e atualiza cabeçalho e células da coluna 5 da tabela de processos.
- **Contrato / forma correta de chamar:** `this.injectRealProcessMemory(view)` — recebe elemento container `view`. Protegida por `_injectingMemory` e throttle de 5.000 ms (`_lastProcessTelemetry`). Requer ACL `read` em `/usr/libexec/ark-theme-ro` (`root/usr/share/rpcd/acl.d/ark-theme.json:L6`).
- **Chamadores reais e ordem:** `ark-theme.js:L1773` (`transformStatusProcesses`).
- **Auditoria de engenharia:**
  - **Positivo de segurança:** Usa o wrapper read-only `/usr/libexec/ark-theme-ro` (verificado: whitelist aceita `system-processes-telemetry`), verifica `res.code !== 0` (`L1863`), trata JSON inválido com `try/catch` e libera `_injectingMemory` nos `.catch()` (`L1921,L1924`).
  - **Higiene XSS (`L6A-P1-40`):** `L1904` interpola `item.percent` diretamente em `ramCell.innerHTML` sem `escHtml()` nem `Number(item.percent).toFixed(1)` (enquanto `mb` já passa por `.toFixed(1)`).
  - **Bug lógico em `L1908-1909`:** `cmdCell.textContent.trim()` neste momento **já contém o prefixo `'⚡ Kernel'` ou `'🟢 Ativo'`** injetado por `transformStatusProcesses:L1719-1720`! Portanto `rawCmd.indexOf('[') === 0` **SEMPRE retorna `false`** para threads do kernel que já receberam o badge, fazendo o bloco `if (isKernel)` em `L1910-1914` (`0.0 MB (Kernel)`) **nunca executar**!
  - `L1881-1882`: Cabeçalho `'MEMÓRIA REAL (RSS)'` hardcoded em PT-BR e sobrescreve `ths[4].innerHTML` **depois** de `makeProcessesTableSortable` (`L1770`) ter adicionado `<span class="ark-sort-icon"> ↕</span>` ao `ths[4]` — **apagando o ícone de ordenação `↕` da coluna de Memória**!
- **Confronto com upstream:** `fs.js:L268-276` (`openwrt-24.10`) confirma que `fs.exec` retorna `{ code, stdout, stderr }` (corretamente validado em `L1863`).
- **Sugestão:** Coercionar `var pct = Number(item.percent); var pctStr = isNaN(pct) ? '0.0' : pct.toFixed(1);`, checar `cmdCell.querySelector('.ark-proc-status.kernel')` para `isKernel`, e preservar `.ark-sort-icon` ao atualizar `ths[4]` (re-anexando ou atualizando só um span de título). Impacto: faz o rótulo `0.0 MB (Kernel)` realmente funcionar, preserva ícone de ordenação na coluna RAM e blinda o sink HTML.

### 53. `ArkTheme.makeProcessesTableSortable()` (`root/www/luci-static/ark/ark-theme.js:L1928-L1990`) — Nota: B
- **O que faz e papel arquitetural:** Adiciona ordenação interativa por clique nas colunas PID (`0`), Comando (`2`), CPU (`3`) e Memória (`4`) da tabela `/status/processes`.
- **Contrato / forma correta de chamar:** `this.makeProcessesTableSortable(view)` — recebe container DOM `view`; idempotente via `data-ark-sortable="true"`.
- **Chamadores reais e ordem:** `ark-theme.js:L1770` (`transformStatusProcesses`).
- **Auditoria de engenharia:**
  - **Bug na ordenação de Memória (`L1977-1978`):** Após `injectRealProcessMemory` formatar a célula como `"12.4 MB (2.5%)"`, `valA.replace(/[^0-9.-]/g, '')` concatena os dígitos de MB e `%` em **`"12.42.5"`**, que `parseFloat` lê como `12.42` (por sorte ainda próximo de MB para valores >= 1, mas para `"0.0 MB (Kernel)"` ok; e se a célula tiver `"~ 50.0% (RSS est.)"` vs `"4.2 MB (1.1%)"` mistura unidades `%` e `MB` na mesma ordenação numérica!). Melhor guardar `data-sort-val` em `bytes`/`kb` na célula.
  - Interação com `injectRealProcessMemory:L1881` (destrói o `<span class="ark-sort-icon">` da coluna 4) e `translateRemainingUI:L826` (ao traduzir `<th>` com `h.textContent = ...`, também apaga `<span class="ark-sort-icon">`!).
  - Positivo: seguro contra XSS (`createElement`/`textContent`), sem vazamento de listeners (guarda `data-ark-sortable`).
- **Confronto com upstream:** `processes.js:L67-76` usa `<table class="table">` sem `<thead>`/`<tbody>` explícitos (`cbi_update_table` anexa `<tr>` direto na `<table>`, suportado pelo fallback `table.querySelector('tbody') || table` em `L1965`).
- **Sugestão:** Usar `parseFloat(valA)` direto (lê apenas o primeiro número antes de `MB`/`%`) ou atributo `data-sort-val` em `ramCell`; usar `th.setAttribute('role', 'button')` e `tabIndex = 0` para acessibilidade. Impacto: ordenação numérica exata e acessível.

### 54. `ArkTheme.transformStatusIptables()` (`root/www/luci-static/ark/ark-theme.js:L1992-L2203`) — Nota: C
- **O que faz e papel arquitetural:** Reestiliza a página `/status/iptables` (fw3): cria barra superior `#ark-iptables-bar` com atalho para edição de firewall e filtro em tempo real por regra, oculta correntes vazias por padrão, injeta descrições explicativas por chain, estiliza chips de ação (`ACCEPT`/`DROP`/`REJECT`/`syn_flood`) e renomeia as 10 colunas da tabela com tooltips.
- **Contrato / forma correta de chamar:** `this.transformStatusIptables()` — sem argumentos.
- **Chamadores reais e ordem:** `ark-theme.js:L1414` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Compatibilidade OpenWrt 24.10 / 25.12 (`L6A-P1-43`):** Em OpenWrt 23.05/24.10/25.12 com `fw4`, o menu padrão é `/status/nftables` (renderizado por `nftables.js` sem `[data-chain]` no mesmo formato); esta função não roda em `/status/nftables`.
  - **URL hardcoded (`L6A-P1-43`):** `L2020` usa `link.href = '/cgi-bin/luci/admin/network/firewall'` em vez de `L.url('admin/network/firewall')`.
  - **Regex só PT-BR (`L6A-P1-43`):** `L2150-2152` faz `hHtml.replace(/Política:\s*<em>ACCEPT<\/em>/i, ...)` — falha em inglês (`Policy: <em>ACCEPT</em>`). Além disso, `L2148-2154` relê e reescreve `h.innerHTML` (se algum nó em `h` tivesse listener, seria perdido; sem XSS novo porque o HTML já veio escapado do LuCI).
  - **i18n (`L6A-P2-41`):** Todas as strings (`chainDescs`, `colTooltips`, botões, placeholders) estão hardcoded em PT-BR mesmo com `lang=en`/`es`.
  - **Custo no `observeDOM`:** Embora `#ark-iptables-bar` seja idempotente, os loops de `L2083-2202` reexecutam em toda mutação DOM, reescrevendo `hideBtn.innerHTML`, `b.innerHTML` e 10 `ths` a cada ciclo.
- **Confronto com upstream:** `modules/luci-mod-status/htdocs/luci-static/resources/view/status/iptables.js:L49-60,L99,L294-334` (`openwrt-24.10`) confirma `div[data-chain]`, `data-empty`, `button[data-hide-empty]` e `<em>ACCEPT</em>`; `nftables.js:L695` (`openwrt-25.12`) usa estrutura distinta (`Policy: <strong>%h</strong>`).
- **Sugestão:** Usar `L.url('admin/network/firewall')`, aceitar `(?:Pol[ií]tica|Policy):` em `L2150-2152`, marcar chains já formatadas com `data-ark-chain-done="1"` para evitar retrabalho no `observeDOM`, e planejar suporte equivalente para `/status/nftables`. Impacto: compatibilidade multilíngue, suporte a `cgi_prefix` e menos retrabalho DOM.

### 55. `ArkTheme.hideRedundantOverviewSections()` (`root/www/luci-static/ark/ark-theme.js:L2205-L2217`) — Nota: B
- **O que faz e papel arquitetural:** Oculta seções nativas de `/status/overview` (`Sistema`, `Memória`, `Rede`) já representadas pelo hero banner `#ark-overview-dashboard`.
- **Contrato / forma correta de chamar:** `this.hideRedundantOverviewSections()` — sem argumentos; sai se a rota não contiver `/status/overview`.
- **Chamadores reais e ordem:** `ark-theme.js:L118` (`init()`), `L1436` (`applyPageTransforms`), `L3541` (`observeDOM()`).
- **Auditoria de engenharia:**
  - **Duplicação interna e divergência de idioma (`L6A-P2-44`):** `transformStatusOverview` (`L2341-2349`) já faz exatamente a mesma ocultação — cobrindo PT-BR e EN (`'system'`, `'memory'`, `'network'`). Esta função em `L2210` só testa PT-BR (`'sistema'`, `'mem'`, `'rede'`), deixando `System` e `Network` visíveis se `transformStatusOverview` rodar antes do carregamento das tabelas ou em idioma ES (`'estado'`, `'red'`), além de ser chamada 3× redundantes (`init`, `applyPageTransforms`, `observeDOM`).
  - Seletor `h.parentElement` como fallback em `L2211` pode ocultar um wrapper maior se um `h3` estiver fora de `.cbi-section`.
- **Confronto com upstream:** Views de `/status/overview` em OpenWrt 24.10/25.12 carregam plugins em `view/status/include/*.js` dentro de `.cbi-section`.
- **Sugestão:** Unificar com `transformStatusOverview:L2341-2349`, cobrindo explicitamente EN/PT/ES (`system|sistema`, `memory|memória|memoria`, `network|rede|red`) e removendo chamadas redundantes em `init()`/`applyPageTransforms()`. Impacto: elimina duplicação e corrige ocultação em EN/ES.

### 56. `ArkTheme.transformStatusOverview()` (`root/www/luci-static/ark/ark-theme.js:L2219-L2350`) — Nota: B
- **O que faz e papel arquitetural:** Constrói o painel superior `#ark-overview-dashboard` na página `/status/overview` com modelo, uptime, hora local, CPU, RAM, Flash overlay e sensor térmico, consultando `/usr/libexec/ark-theme-ro system-hardware-info` via `L.rpc.declare` e ocultando as tabelas redundantes.
- **Contrato / forma correta de chamar:** `this.transformStatusOverview()` — idempotente via `#ark-overview-dashboard`. Requer ACL `read` em `/usr/libexec/ark-theme-ro` (`ark-theme.json:L6`).
- **Chamadores reais e ordem:** `ark-theme.js:L1398` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Positivo de segurança:** Escapa corretamente `model`, `uptime`, `timeStr`, `load`, `s0.temp_c` e `s0.name` com `escHtml()` (`L2250,L2330`), usa `textContent` nas atualizações assíncronas (`L2271-2315`) e invoca o wrapper read-only `/usr/libexec/ark-theme-ro`.
  - **URLs hardcoded (`L6A-P1-43`):** `L2250` hardcoda `/cgi-bin/luci/admin/equipe-dashboard` e `/cgi-bin/luci/admin/system/reboot` em vez de `L.url(...)`.
  - **Erros não tratados em RPC / falha silenciosa:** `callExec(...).then(...)` (`L2266`) **não tem `.catch()`** (Promise rejection não tratada se `rpcd`/ACL falhar) e não verifica `res.code !== 0` (`res.stdout || '{}'` esconde erro e deixa os cards em `"Verificando…"` para sempre!).
  - **Cálculo de carga single-core (`L6A-P2-44`):** `L2244-2245` calcula `loadPct = Math.min(100, Math.round(load1 * 100))` sem dividir pelo número de núcleos (até o RPC responder); além disso, `L2241` lê `var fw = ...` e nunca utiliza a variável.
  - **i18n (`L6A-P2-41`):** Todos os rótulos (`Painel ARK`, `Reiniciar`, `Carga da CPU`, `Memória RAM`, `Memória Flash`, `Verificando…`, `Temperatura`) hardcoded em PT-BR.
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/luci.js:L2784` fornece `L.url(...)`; `rpc.js:L296` retorna `{ code, stdout, stderr }` em `file.exec`.
- **Sugestão:** Substituir URLs por `L.url(...)`, adicionar `.catch()` + checagem `if (!res || res.code !== 0)` atualizando `"Verificando…"` para fallback legível, e remover a variável morta `fw`. Impacto: elimina rejections não tratadas, suporta `cgi_prefix` customizado e evita cards presos em `"Verificando…"`.

### 57. `ArkTheme.transformSystemFlash()` (`root/www/luci-static/ark/ark-theme.js:L2352-L2488`) — Nota: B
- **O que faz e papel arquitetural:** Reorganiza `/system/flash` em 4 cards visuais (`#ark-flash-grid`: Backup, Restaurar, Sysupgrade, Reset de Fábrica) movendo os botões/formulários nativos do LuCI para dentro dos slots, e reestiliza o backup de partição MTD em `#ark-mtd-card`.
- **Contrato / forma correta de chamar:** `this.transformSystemFlash()` — idempotente via `#ark-flash-grid` e `#ark-mtd-card`.
- **Chamadores reais e ordem:** `ark-theme.js:L1400` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Positivo:** Preserva os elementos DOM reais dos botões/forms do LuCI (movendo-os com `appendChild`, mantendo todos os event listeners e handlers do `flash.js`) e recria o wrapper `div[data-name="mtdselect"]` (`L2450-2451`) para preservar a consulta `dom.parent(ev.target, '.cbi-section').querySelector('[data-name="mtdselect"] select')` do upstream `flash.js:L173`!
  - **Hardware hardcoded incorreto (`L6A-P2-44`):** `L2444` afirma literalmente `chip de memória Flash (16 MB)`, `u-boot (mtd0)` e `art (mtd9)` — falso em roteadores NAND/eMMC/SPI-NAND modernos (ex.: MediaTek Filogic usa `FIP`/`Factory`/`ubi`, Acer Predator T7/QSDK não é SPI 16 MB com `art` em `mtd9`), podendo induzir o usuário a salvar partição errada.
  - **Destruição da aba `actionSec` (`L2429`):** `actionSec.innerHTML = ''` apaga qualquer aviso ou futuro botão adicionado pelo LuCI 25.12 na aba `actions`.
  - **i18n (`L6A-P2-41`):** Todos os textos dos cards, abas e botão MTD estão hardcoded em PT-BR; `L2478-2479` oculta seções duplicadas testando apenas substrings em português (`cópia de segurança`, `restauração`, `gravar uma nova`, `salve o conteúdo`), deixando as seções originais **duplicadas na tela** quando o idioma é EN ou ES!
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/flash.js:L173,L396-456` (`openwrt-24.10`) confirma IDs `#cbi-json-actions-{dl_backup,restore,sysupgrade,reset,mtddownload}` e `[data-name="mtdselect"] select`.
- **Sugestão:** Tornar a descrição MTD genérica (sem citar `16 MB`/`mtd0`/`mtd9` fixos), estender a lista de ocultação em `L2478-2479` para EN/ES (`backup`, `restore`, `flash new`, `save mtdblock`, `copia de seguridad`) e internacionalizar os textos dos cards. Impacto: evita seções duplicadas em EN/ES e informação incorreta de MTD em roteadores NAND/Filogic/QSDK.

### 58. `ArkTheme.transformSystemReboot()` (`root/www/luci-static/ark/ark-theme.js:L2490-L2523`) — Nota: B
- **O que faz e papel arquitetural:** Envolve o botão de reinicialização de `/system/reboot` em um cartão visual `#ark-reboot-card` com orientações de impacto e oculta cabeçalhos/parágrafos originais fora do card.
- **Contrato / forma correta de chamar:** `this.transformSystemReboot()` — idempotente via `#ark-reboot-card`.
- **Chamadores reais e ordem:** `ark-theme.js:L1402` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Ocultação de alerta importante do LuCI (`L2519-2522`):** `var oldHeaders = view.querySelectorAll('h2, p'); oldHeaders.forEach(... h.style.display = 'none');` **esconde inclusive `<p class="alert-message warning">Warning: There are unsaved changes that will get lost on reboot!</p>`** gerado por `reboot.js:L25-26`! O usuário perde o aviso de alterações UCI não salvas antes de reiniciar!
  - `L2503`: Textos hardcoded apenas em PT-BR (`L6A-P2-41`). Sem XSS (HTML estático).
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/reboot.js:L24-28` (`openwrt-24.10`) renderiza o aviso de alterações não salvas exatamente como `<p class="alert-message warning">`.
- **Sugestão:** Mudar `L2519` para `view.querySelectorAll('h2, p:not(.alert-message)')` preservando o banner de mudanças não salvas. Impacto: evita perda silenciosa de configurações não salvas durante reboot.

### 59. `ArkTheme.transformNetworkDiagnostics()` (`root/www/luci-static/ark/ark-theme.js:L2525-L2572`) — Nota: A
- **O que faz e papel arquitetural:** Transforma a tabela de 3 colunas de `/network/diagnostics` (Ping, Traceroute, Nslookup) em grid de 3 cards (`#ark-diag-grid-container`) e adiciona botões preset de 1 clique (`8.8.8.8`, `1.1.1.1`, `openwrt.org`, `registro.br`) que preenchem o input de Ping.
- **Contrato / forma correta de chamar:** `this.transformNetworkDiagnostics()` — idempotente via `#ark-diag-grid-container`.
- **Chamadores reais e ordem:** `ark-theme.js:L1404` (`applyPageTransforms`).
- **Auditoria de engenharia:** Move os nós reais `cells[0..2]` preservando handlers e validação do LuCI; presets usam atributos `data-host` literais seguros sem `innerHTML` dinâmico. Ponto menor: textos dos cards hardcoded em PT-BR (`L2541-2549`, `L6A-P2-41`), e se o usuário alterar o valor via preset, convém disparar `input`/`change` no `pingInput` caso algum validador escute o evento.
- **Confronto com upstream:** `modules/luci-mod-network/htdocs/luci-static/resources/view/network/diagnostics.js` (`openwrt-24.10`) usa `.table` com 3 células `.td.left` para ping/traceroute/nslookup — compatível.
- **Sugestão:** Internacionalizar títulos/descrições dos 3 cards e despachar `pingInput.dispatchEvent(new Event('input', { bubbles: true }))` ao clicar no preset. Impacto: consistência EN/ES e validação reativa.

### 60. `ArkTheme.transformNetworkRoutes()` (`root/www/luci-static/ark/ark-theme.js:L2574-L2605`) — Nota: S
- **O que faz e papel arquitetural:** Garante contenção horizontal (`max-width: 100%`, `overflow-x: auto`) nas tabelas de `/network/routes` (`#cbi-network`, `.cbi-section.cbi-tblsection`) e injeta o aviso tátil trilíngue `.ark-table-swipe-hint`.
- **Contrato / forma correta de chamar:** `this.transformNetworkRoutes()` — idempotente via checagem `!sec.querySelector('.ark-table-swipe-hint')`.
- **Chamadores reais e ordem:** `ark-theme.js:L1408` (`applyPageTransforms`).
- **Auditoria de engenharia:** Exemplar: 100% trilíngue (EN/ES/PT), usa `createElement` + `textContent` (zero `innerHTML`/XSS), idempotente, alinhado com a Seção 7.2 de `ark-theme-ui/SKILL.md`.
- **Confronto com upstream:** Compatível com `routes.js` (`#cbi-network`, `.cbi-section.cbi-tblsection`) em OpenWrt 24.10 e 25.12.
- **Sugestão:** Nenhuma (Nota S).

### 61. `ArkTheme.transformNetworkWireless()` (`root/www/luci-static/ark/ark-theme.js:L2607-L2888`) — Nota: C
- **O que faz e papel arquitetural:** Reemplaça visualmente a tabela `#cbi-wireless-wifi-device` de `/network/wireless` por cartões dinâmicos por rádio (`2.4 GHz`, `5 GHz`, `6 GHz`, rádios secundários), lista cada SSID transmitido com botões de ação clonados, e envolve a tabela órfã `#wifi_assoclist_table` em `.ark-assoclist-card` com contador dinâmico e swipe hint.
- **Contrato / forma correta de chamar:** `this.transformNetworkWireless()` — sem argumentos; executa em `applyPageTransforms` e em todo ciclo de `observeDOM()`.
- **Chamadores reais e ordem:** `ark-theme.js:L1406` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Positivo de segurança (XSS):** Ao renderizar nomes de redes Wi-Fi (`ssidText`), usa `strong.textContent = ssidText` (`L2803`) e `span.textContent = ...` (`L2806`) — **imune a XSS via SSID malicioso** (ex.: `<img src=x onerror=alert(1)>`)! Também suporta tri-band (6 GHz) e rádios duplicados (`-2`), e é majoritariamente trilíngue (EN/ES/PT).
  - **Bug real de scraping por idioma (`L6A-P1-43`):** `L2727-2728` e `L2777-2782` buscam apenas labels em **inglês** (`Channel:`, `Bitrate:`, `Mode:`, `Encryption:`). Em PT-BR (idioma padrão do projeto!) o LuCI renderiza `Canal:`, `Taxa de bits:`, `Modo:`, `Criptografia:` (`luci-base/po/pt_BR/base.po:L1697,L2011,L3725,L6940`) — fazendo com que `chanMatch`, `bitMatch`, `mMode` e `mEnc` **falhem**, mantendo `"Canal --"`, ocultando bitrate e exibindo o fallback fixo `"WPA2/WPA3 PSK"` mesmo em redes abertas (`None`) ou WPA3-SAE! (Também `[M|G]` em `L2728` é classe de caracteres redundante com `|` literal.)
  - **Flicker e perda de estado no `observeDOM` (`L6A-P1-44`):** `L2689` limpa `ssidListEl.innerHTML = ''` e reconstrói todos os `.ark-ssid-card` + re-clona todos os botões em **toda** execução do `observeDOM()` (a cada 5s no `poll_status` do `wireless.js`!), destruindo foco de teclado e qualquer estado visual de clique. Além disso, `L2762` (`if (targetSlot.children.length === 0)`) só clona botões do rádio na 1ª vez — se `wireless.js` substituir botões (Enable/Disable) no DOM oculto, o clone antigo pode apontar para um botão `b` desconectado!
  - **i18n incompleto (`L2778-2785, L2806`):** `'Ponto de Acesso'`, `'Sinal:'` e `'Modo '` ficam em PT-BR mesmo com `lang=en`/`es`.
  - **Contador de estações (`L2880-2886`):** Em `#wifi_assoclist_table`, quando não há clientes conectados, o LuCI renderiza uma linha `.tr.placeholder` contendo `<em>No information available</em>` — `L2881` detecta `em` e exibe `"Carregando..."` / `"Connecting..."` permanentemente em vez de `"0 dispositivos"`!
- **Confronto com upstream:** `modules/luci-mod-network/htdocs/luci-static/resources/view/network/wireless.js:L105-145,L665-694,L2417` (`openwrt-24.10`) confirma `L.itemlist` usando `_('Channel')`, `_('Bitrate')`, `_('Mode')`, `_('Encryption')` (traduzidos!) e `poll_status` atualizando `[data-name="_stat"]` e `#wifi_assoclist_table` periodicamente.
- **Sugestão:**
  1. Aceitar labels EN/PT/ES nas regex:
     ```js
     // Antes (ark-theme.js:2727-2728, 2777, 2781)
     var chanMatch = rowText.match(/Channel:\s*([0-9]+)(?:\s*\(([^)]+)\))?/i);
     var bitMatch = rowText.match(/Bitrate:\s*([0-9.]+\s*[M|G]bit\/s)/i);
     var mMode = statTxt.match(/Mode:\s*(Master|Client|Mesh|Ad-Hoc|AP|[A-Za-z]+)/i);
     var mEnc = statTxt.match(/Encryption:\s*([^|\n\r]+?)(?:\s*(?:Desativar|Editar|Remover)|$)/i);
     // Depois
     var chanMatch = rowText.match(/(?:Channel|Canal):\s*([0-9]+)(?:\s*\(([^)]+)\))?/i);
     var bitMatch = rowText.match(/(?:Bitrate|Taxa de bits|Tasa de bits):\s*([0-9.]+\s*[MG]bit\/s)/i);
     var mMode = statTxt.match(/(?:Mode|Modo):\s*([^|\n\r]+)/i);
     var mEnc = statTxt.match(/(?:Encryption|Criptografia|Cifrado):\s*([^|\n\r]+?)(?:\s*(?:Disable|Edit|Remove|Desativar|Editar|Remover|Desactivar|Eliminar)|$)/i);
     ```
  2. Diferenciar `.spinning` ("Carregando...") de `.tr.placeholder` sem `.spinning` ("0 dispositivos") em `L2881`.
  3. Evitar recriar `.ark-ssid-card` quando o snapshot textual de `statTxt` não mudou.
  Impacto: exibe Canal, Bitrate, Modo e Criptografia corretos em PT-BR/ES, elimina `"Carregando..."` eterno com 0 clientes e reduz flicker.

### 62. `getOrCreateRadioCard()` em `transformNetworkWireless` (`root/www/luci-static/ark/ark-theme.js:L2631-L2642`) — Nota: B
- **O que faz e papel arquitetural:** Cria (ou reutiliza pelo ID `ark-radio-<rKey>-card`) o container DOM de um cartão de rádio Wi-Fi com cabeçalho, chips de canal/bitrate/status, slot de ações e lista de SSIDs.
- **Contrato / forma correta de chamar:** `getOrCreateRadioCard(rKey, titleText, cardClass)` — retorna o elemento `div.ark-radio-card`.
- **Chamadores reais e ordem:** `ark-theme.js:L2686` (`transformNetworkWireless`).
- **Auditoria de engenharia:** Interpola `rKey`, `titleText` e `cardClass` diretamente em `card.innerHTML` sem `escHtml()` (`L6A-P1-40`). Atualmente `rKey` só assume valores internos (`2g`, `5g`, `6g`, `*-2`) e `titleText` contém `<span>📡</span>` literal, mas o padrão seguro é escapar `rKey`/`cardClass` e injetar `titleText` via nós DOM (`createElement`/`textContent`).
- **Confronto com upstream:** N/A (componente próprio do tema).
- **Sugestão:** Sanitizar `rKey` (`/[^a-z0-9_-]/gi`) e separar o ícone do texto do título usando `escHtml` ou `textContent`. Impacto: defesa em profundidade contra XSS.

### 63. `ArkTheme.transformNetworkInterfaces()` (`root/www/luci-static/ark/ark-theme.js:L2890-L3055`) — Nota: C
- **O que faz e papel arquitetural:** Oculta a tabela nativa `#cbi-network-interface` em `/network/network` e renderiza cartões visuais (`#ark-iface-grid`) por interface com IPv4, dispositivo/MAC, RX/TX, uptime, badges de subdispositivos e botões de ação (Editar/Reiniciar/Parar/Apagar).
- **Contrato / forma correta de chamar:** `this.transformNetworkInterfaces()` — retorna imediatamente se `#ark-iface-grid` já existir (`L2892`).
- **Chamadores reais e ordem:** `ark-theme.js:L1410` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Cards congelados após a 1ª renderização (`L6A-P1-47`):** A guarda `if (!view || document.getElementById('ark-iface-grid')) return;` (`L2892`) faz com que o grid seja criado **uma única vez** e nunca mais atualizado! Como a tabela nativa do LuCI fica com `display: none !important` (`L3046`), **todos os contadores RX, TX, Uptime, IPv4 e estado Conectado/Standby ficam congelados no instante da abertura da página** mesmo com `interfaces.js` atualizando os dados a cada 5 segundos! E se o usuário adicionar ou excluir uma interface sem recarregar a página, o grid não reflete a alteração.
  - **Nomes legados swconfig (`L6A-P1-43`):** `L2955-2966` mapeia apenas `radio0`, `radio1`, `eth0.1`, `eth0.2` (arquitetura swconfig 19.07); em OpenWrt 21.02–25.12 com DSA e mac80211 moderno, as interfaces são `lan1..lan4`, `wan`, `phy0-ap0`, `phy1-ap0`.
  - **Regex frágil sobre `innerHTML` (`L2915-2945`):** Extrai metadados com `/<strong>Protocolo|Protocol:\s*<\/strong>\s*([^<]+)/i` sobre `desc.innerHTML` e `tt.innerHTML`; qualquer mudança de markup ou idioma (`Tiempo de actividad` vs `Duración`) ou IPv6-only (`wan6` mostra `IPv4: DHCP` hardcoded em `L2919` mesmo sendo interface só IPv6!) degrada o card.
  - **Positivo de segurança:** Usa `escHtml()` em todos os valores dinâmicos interpolados (`name`, `uptime`, `proto`, `ip`, `device`, `mac`, `rx`, `tx`, `friendlyName`, `cardClass` em `L2976-2990`) — sem XSS!
  - **i18n (`L6A-P2-41`):** Todos os rótulos e textos dos botões clonados (`Editar`, `Reiniciar`, `Parar`, `Apagar`) estão hardcoded em PT-BR.
- **Confronto com upstream:** `modules/luci-mod-network/htdocs/luci-static/resources/view/network/interfaces.js:L1358` (`openwrt-24.10`) usa `id="%s-ifc-description"` e faz polling periódico atualizando o DOM de cada linha da tabela.
- **Sugestão (`L6A-P1-47`):** Separar criação do grid da reconciliação incremental por `data-sid` em cada atualização do poll do LuCI, suportar IPv6 em `wan6` e reconhecer nomes DSA (`lan1..`, `wan`, `phy*-ap*`):
```js
// Antes (root/www/luci-static/ark/ark-theme.js:L2890-L2895)
transformNetworkInterfaces: function() {
  var view = document.getElementById('cbi-network-interface');
  if (!view || document.getElementById('ark-iface-grid')) return;
  ...
}

// Depois (reconciliação incremental a cada mutação do poll de interfaces.js)
transformNetworkInterfaces: function() {
  var view = document.getElementById('cbi-network-interface');
  if (!view) return;
  var rows = view.querySelectorAll('tr.cbi-section-table-row[data-sid]');
  var sig = Array.prototype.map.call(rows, function(r) {
    return (r.getAttribute('data-sid') || '') + ':' + (r.textContent || '').trim();
  }).join('|');
  var grid = document.getElementById('ark-iface-grid');
  if (grid && grid.dataset.arkSig === sig) return;
  if (!grid) {
    grid = document.createElement('div');
    grid.id = 'ark-iface-grid';
    grid.className = 'ark-iface-grid';
    view.parentNode.insertBefore(grid, view);
  }
  grid.dataset.arkSig = sig;
  // Atualiza/cria cartões por data-sid e remove sids excluídos (incluindo IPv6/DSA)
}
```
Impacto: telemetria de interfaces ao vivo e paridade DSA 24.10/25.12.

### 64. `ArkTheme.transformSystemAdmin()` (`root/www/luci-static/ark/ark-theme.js:L3057-L3098`) — Nota: A
- **O que faz e papel arquitetural:** Envolve os campos de troca de senha `#cbi-json-password-pw1` e `#cbi-json-password-pw2` da página `/system/admin` em um card estilizado `#ark-admin-card` de duas colunas com título/descrição trilíngue e oculta descrições legadas redundantes.
- **Contrato / forma correta de chamar:** `this.transformSystemAdmin()` — idempotente via `#ark-admin-card`.
- **Chamadores reais e ordem:** `ark-theme.js:L1412` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - Positivo: 100% trilíngue (EN/ES/PT), move os elementos reais `pw1`/`pw2` preservando validação/submissão do `password.js`, e `title`/`desc` em `L3078` são constantes literais (sem XSS).
  - Ponto menor: ao ocultar `.cbi-value-description` (`L3091-3094`), oculta o medidor de força original de `password.js:L24` (`document.querySelector('.cbi-value-description')`), dependendo integralmente do `.ark-pwd-meter` de `enhancePasswordFields`.
- **Confronto com upstream:** `modules/luci-mod-system/htdocs/luci-static/resources/view/system/password.js:L8-13` (`openwrt-24.10`) confirma a estrutura `formData.password.{pw1,pw2}` que gera `#cbi-json-password`, `#cbi-json-password-pw1` e `#cbi-json-password-pw2`.
- **Sugestão:** Garantir que `.ark-pwd-meter` tenha qualidade de avaliação equivalente ao `password.js` (ver `L6A-P2-43`). Impacto: consistência funcional.

### 65. `ArkTheme.transformSystemLeds()` (`root/www/luci-static/ark/ark-theme.js:L3100-L3474`) — Nota: D
- **O que faz e papel arquitetural:** Substitui a tabela nativa de LEDs em `/system/leds` pelo painel `#ark-led-control-center` contendo 3 perfis rápidos (`smart`, `night`, `default`), seletor RGB com efeito/velocidade, cartões de hardware consultados via `/usr/libexec/ark-theme-ro get-led-hardware-info`, e handlers que disparam `/usr/sbin/equipe-dashboard-control` (`set-led-rgb-color`, `set-led-preset`).
- **Contrato / forma correta de chamar:** `this.transformSystemLeds()` — idempotente via `#ark-led-control-center`. Requer ACLs em `root/usr/share/rpcd/acl.d/ark-theme.json` (`read`: `/usr/libexec/ark-theme-ro`; `write`: `/usr/sbin/equipe-dashboard-control`).
- **Chamadores reais e ordem:** `ark-theme.js:L1432` (`applyPageTransforms`).
- **Auditoria de engenharia:**
  - **Bug P0 — falso positivo de sucesso (`L6A-P0-45`):** No handler de `#ark-rgb-apply-btn` (`L3224-3275`), `callExec('/usr/sbin/equipe-dashboard-control', ['set-led-rgb-color', chosenColor, chosenEffect, chosenSpeed]).then(function(res) { ... })` **nunca verifica `res.code !== 0`**! No `ubus file.exec`, exit code não-zero **resolve** a Promise (não rejeita). Se o script falhar (ex.: cor inválida digitada em `#ark-rgb-hex-manual`, falha de sysfs ou erro de hardware), o painel exibe `✅ Cor ... aplicada com sucesso!` e pinta os indicadores com a cor falsa.
  - **Validação ausente de `chosenColor` (`L6A-P0-45`):** `L3202` envia `hexManual.value` cru ao backend e aplica diretamente em `style.background` / `style.boxShadow` (`L3249-3273`) sem validar `/^#[0-9A-F]{6}$/i`.
  - **Divergência com `ark-guides.js` (`L6A-P2-45`):** `ark-guides.js:L150` anuncia o perfil rápido `"Alerta de Queda"` (`Outage Alert`) e `applyPreset:L3403` tem o label `alert`, mas o HTML em `L3109` só renderiza 3 botões (`smart`, `night`, `default`) — sem botão `alert`!
  - **Ocultação total da tabela nativa (`L3471-3473`):** Oculta a tabela e o botão Adicionar (`.cbi-section-create`), impedindo o usuário avançado de configurar gatilhos customizados por LED (ex.: `netdev` para porta LAN específica) na tela nativa `/system/leds`!
  - **i18n (`L6A-P2-41`):** Todo o HTML e mensagens de feedback (`L3109-3444`) são hardcoded em PT-BR.
  - Contrato backend verificado: `root/usr/lib/ark/modules/system.sh:L2181-2189` aceita exatamente `get-led-hardware-info`, `set-led-preset "$2"` e `set-led-rgb-color "$2" "$3" "$4"` (assinaturas batem!).
- **Confronto com upstream:** `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-276` e `rpc.js:L296` confirmam que `file.exec` resolve com `{ code, stdout, stderr }` quando o processo sai com erro; `leds.js` (`openwrt-24.10`) usa `.table` e `.cbi-section-create`.
- **Sugestão:** Validar `chosenColor` (`/^[#]?[0-9a-fA-F]{6}$/`) antes do RPC; verificar `if (!res || res.code !== 0) throw new Error((res && (res.stderr || res.stdout)) || 'exit ' + (res && res.code));` em ambos os `callExec` (`L3224` e `L3415`); e oferecer toggle recolhível para a tabela nativa em vez de `display: none` permanente. Impacto: elimina falsos positivos de sucesso e restaura controle avançado de LEDs.

### 66. `updateEffectUI()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3124-L3154`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza o preview visual do LED RGB (`#ark-rgb-preview-dot`, `#ark-rgb-preview-text`) e a visibilidade do seletor de velocidade conforme o efeito escolhido (`solid`, `breathe`, `rainbow`).
- **Contrato / forma correta de chamar:** `updateEffectUI()` — sem argumentos; lê controles do DOM na closure.
- **Chamadores reais e ordem:** `ark-theme.js:L3156,L3157` (listeners `change`), `L3170` (`syncColor`), `L3328` (`renderHardwareCards`).
- **Auditoria de engenharia:** Usa `textContent` para `previewText` (sem XSS); entretanto em `L3133-3134` e `L3149-3150`, `col` vem de `hexManual.value` sem revalidação (se inválido, o browser simplesmente ignora `style.background`). Texto `'🌈 ARCO-ÍRIS'` hardcoded em PT-BR (`L3144`).
- **Confronto com upstream:** N/A (componente próprio do tema).
- **Sugestão:** Validar `col` como hex válido antes de atribuir a `previewDot.style` (usando fallback `'#00FF00'`). Impacto: preview sempre consistente.

### 67. `syncColor()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3159-L3175`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza o color picker nativo (`input[type="color"]`), o campo HEX manual (`#ark-rgb-hex-manual`) e os botões de cor rápida (swatches).
- **Contrato / forma correta de chamar:** `syncColor(val, source)` — `val: string`, `source: 'native'|'manual'|'swatch'|'init'`.
- **Chamadores reais e ordem:** `ark-theme.js:L3178,L3179,L3183,L3184,L3190,L3320`.
- **Auditoria de engenharia:** Em `L3171-3174`, quando `source === 'manual'` e o texto digitado **não** é um hex válido de 6 dígitos (ex.: `"rgb(255,0,0)"` ou `"xyz"`), mantém o valor inválido em `hexManual.value` sem marcar erro de validação nem desabilitar `#ark-rgb-apply-btn` — contribuindo para o envio de entrada inválida em `L3202` (`L6A-P0-45`). Seguro contra XSS (`textContent`).
- **Confronto com upstream:** `HTMLInputElement` `type="color"` (WHATWG HTML) aceita apenas `#rrggbb` em minúsculas (corretamente atendido por `hex.toLowerCase()` em `L3168`).
- **Sugestão:** Indicar estado inválido visualmente (`setCustomValidity`) quando `val` não casa com `#RRGGBB` nem `rgb(r,g,b)` e impedir submissão inválida no botão Aplicar. Impacto: impede envio de cor malformada ao backend.

### 68. `sanitizeTableRows()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3286-L3307`) — Nota: A
- **O que faz e papel arquitetural:** Oculta na tabela nativa (já oculta em `L3471`) linhas cujo nome sysfs de LED não conste na lista real `validLeds` retornada pelo hardware.
- **Contrato / forma correta de chamar:** `sanitizeTableRows(validLeds)` — recebe array de objetos `{ sysfs }`.
- **Chamadores reais e ordem:** `ark-theme.js:L3370` (`renderHardwareCards`).
- **Auditoria de engenharia:** Sem risco de segurança (`style.display = 'none'`). Como `table.style.display = 'none'` já foi aplicado em `L3471`, esta função atua sobre uma tabela invisível (código praticamente morto enquanto a tabela permanecer oculta). A lista heurística em `L3298` (`d-link`, `ath10k`, `ath9k`, `mt76`, `rgb:`, `blue:`, `green:`, `wan`, `internet`) omite prefixos comuns em outros SoCs (`qca`, `ipq`, `white:`, `amber:`, `red:`).
- **Confronto com upstream:** `leds.js` lista entradas UCI em `/etc/config/system` que podem apontar para LEDs sysfs de outro hardware após restauração de backup.
- **Sugestão:** Se a tabela voltar a ser exibível (toggle avançado), verificar diretamente o valor da coluna `sysfs` contra `validSet` sem whitelist parcial de fabricantes. Impacto: limpeza e precisão multi-hardware.

### 69. `renderHardwareCards()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3309-L3371`) — Nota: A
- **O que faz e papel arquitetural:** Popula o grid `#ark-led-tiles` com um cartão por LED físico reportado por `get-led-hardware-info`, exibe a seção RGB quando `info.has_rgb` é verdadeiro e sincroniza estado atual de cor/efeito/velocidade.
- **Contrato / forma correta de chamar:** `renderHardwareCards(info)` — recebe JSON `{ model, has_rgb, current_rgb_hex, current_effect, current_speed, leds: [...] }`.
- **Chamadores reais e ordem:** `ark-theme.js:L3435` (após `applyPreset`) e `L3461` (carga inicial).
- **Auditoria de engenharia:**
  - **Positivo de segurança:** Sanitiza `domId` (`l.sysfs.replace(/[^a-zA-Z0-9_-]/g, '_')`), escapa `indClass`, `l.name`, `l.sub` e `l.trigger` com `escHtml()` (`L3352`), e usa `textContent` para `info.model` (`L3313`).
  - Detalhe menor: em `L3339`, se `l.sysfs` for `undefined`/`null`, `l.sysfs.replace(...)` lançaria `TypeError` (deveria ser `String(l.sysfs || '')`). Em `L3357`, `card.querySelector('#ind-' + domId)` funciona porque `domId` foi sanitizado para `[a-zA-Z0-9_-]`.
  - Textos (`Painel Frontal dos LEDs Físicos`, `Gatilho ativo:`, `arco-íris`, `padrão`) hardcoded em PT-BR (`L6A-P2-41`).
- **Confronto com upstream:** Dados vêm exclusivamente do endpoint ARK `get-led-hardware-info` (`system.sh:L2181`).
- **Sugestão:** Proteger `String(l.sysfs || '')` e internacionalizar rótulos. Impacto: resiliência contra entrada malformada e suporte EN/ES.

### 70. `updateIndicators()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3373-L3396`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza otimisticamente as classes CSS e cor/glow inline dos indicadores `#ind-<domId>` imediatamente após aplicar um perfil rápido (`night`, `alert`, `smart`, `default`).
- **Contrato / forma correta de chamar:** `updateIndicators(preset)` — `preset: 'smart'|'night'|'alert'|'default'`; lê `hardwareInfo` da closure.
- **Chamadores reais e ordem:** `ark-theme.js:L3430` (`applyPreset`).
- **Auditoria de engenharia:** Seguro (manipula apenas `className` e `style`, sem `innerHTML`). Pequena falha defensiva igual a `L3339`: assume `l.sysfs` sempre string não-nula (`L3376`). No caso `smart`/`default`, não reaplica classe `rainbow` se `hardwareInfo.current_effect === 'rainbow'`, sendo corrigido logo depois pelo refresh em `L3432-3435`.
- **Confronto com upstream:** N/A (UI própria do tema ARK).
- **Sugestão:** Coercionar `String(l.sysfs || '')`. Impacto: defensivo.

### 71. `applyPreset()` em `transformSystemLeds` (`root/www/luci-static/ark/ark-theme.js:L3398-L3447`) — Nota: D
- **O que faz e papel arquitetural:** Aplica um perfil rápido de LEDs (`smart`, `night`, `alert`, `default`) invocando `/usr/sbin/equipe-dashboard-control set-led-preset <presetName>`, exibe feedback visual, atualiza indicadores otimisticamente e recarrega `get-led-hardware-info`.
- **Contrato / forma correta de chamar:** `applyPreset(presetName)` — `presetName: string`. Requer ACL `write` em `/usr/sbin/equipe-dashboard-control` e `read` em `/usr/libexec/ark-theme-ro`.
- **Chamadores reais e ordem:** `ark-theme.js:L3452` (clique em `.ark-preset-tile`).
- **Auditoria de engenharia:**
  - **Bug P0 — falso positivo de sucesso (`L6A-P0-45`):** `L3415` faz `callExec('/usr/sbin/equipe-dashboard-control', ['set-led-preset', presetName]).then(function() { ... })` **nem sequer declarando o parâmetro `res` para checar `res.code !== 0`**! Qualquer erro de execução do script (`code != 0`, ex.: hardware sem suporte ou falha de escrita sysfs) exibe `✅ ... aplicado!` em verde e atualiza os indicadores como se tivesse funcionado!
  - `L3432-3437`: A chamada de recarga `get-led-hardware-info` não possui `.catch()` e não verifica `res.code !== 0`.
  - `L3428`: `setTimeout` de 4s para esconder `#ark-led-feedback` não cancela timer anterior em cliques consecutivos.
  - Sem XSS (usa `textContent`). Textos hardcoded em PT-BR (`L6A-P2-41`).
- **Confronto com upstream:** `rpc.js:L296` / `fs.js:L268-276` (`openwrt-24.10`): `file.exec` resolve com `{ code, stdout, stderr }`; erro de processo não rejeita a Promise.
- **Sugestão:**
  ```js
  // Antes (ark-theme.js:3415)
  callExec('/usr/sbin/equipe-dashboard-control', ['set-led-preset', presetName]).then(function() {
  // Depois
  callExec('/usr/sbin/equipe-dashboard-control', ['set-led-preset', presetName]).then(function(res) {
    if (!res || res.code !== 0) {
      throw new Error((res && (res.stderr || res.stdout)) || ('Falha (exit ' + (res ? res.code : '?') + ')'));
    }
  ```
  Impacto: elimina falsos positivos ao usuário quando o backend falha ao configurar os LEDs.

### 72. `ArkTheme.cleanupButtons()` (`root/www/luci-static/ark/ark-theme.js:L3476-L3515`) — Nota: B
- **O que faz e papel arquitetural:** Oculta inputs submit ocultos legados (`.hidden`, armadilhas de tecla Enter do CBI), suprime botões `*` duplicados de revelar senha e adiciona classes `.cbi-button*` a botões sem estilização.
- **Contrato / forma correta de chamar:** `this.cleanupButtons()` — sem argumentos.
- **Chamadores reais e ordem:** `ark-theme.js:L84` (`init()`), `L3531` (`observeDOM()`).
- **Auditoria de engenharia:**
  - `L3491-3497`: Duplica a mesma supressão já executada em `enhancePasswordFields` (`L895-901`), incluindo o mesmo risco de `txt === ''` esconder botões com ícone SVG puro (`L6A-P2-43`).
  - `L3500`: O seletor `button:not(.cbi-button):not(.btn):not(.ark-pwd-toggle):not(.ark-modal-close):not([class*="ex-"])` **não exclui `.ark-modal-close-btn`, `.ark-menu-toggle`, `.ark-sidebar-close`, `.ark-preset-btn`, `.ark-preset-tile`, `.ark-color-swatch-btn`**! Com isso, `cleanupButtons()` acaba adicionando `cbi-button cbi-button-neutral` ao botão hambúrguer do menu mobile (`#ark-menu-toggle`), ao botão fechar sidebar (`#ark-sidebar-close`), ao botão fechar modal (`.ark-modal-close-btn`, já que excluiu `.ark-modal-close` mas o nome da classe criada em `L325` é `.ark-modal-close-btn`!), e aos swatches de cor RGB — poluindo-os com estilos de `.cbi-button-neutral` (dependendo de `!important` no CSS para mascarar o conflito)!
  - Sem XSS.
- **Confronto com upstream:** `root/usr/lib/lua/luci/view/cbi/header.htm:L17` emite `input[type="submit"].hidden` (justificando o bloco 1).
- **Sugestão:** Excluir `:not([class*="ark-"])` em `L3500` e remover o bloco duplicado `L3491-3497` (já coberto por `enhancePasswordFields`). Impacto: evita contaminar botões do próprio tema ARK com classes `cbi-button-neutral`.

### 73. `ArkTheme.observeDOM()` (`root/www/luci-static/ark/ark-theme.js:L3517-L3554`) — Nota: C
- **O que faz e papel arquitetural:** Observa todas as inserções/remoções de nós em `document.body` (`childList: true, subtree: true`) com debounce de 150 ms e guarda anti-reentrância `isMutatingSelf`, reaplicando as transformações do tema quando o LuCI renderiza conteúdo assíncrono.
- **Contrato / forma correta de chamar:** `this.observeDOM()` — chamado uma vez em `ArkTheme.init()`.
- **Chamadores reais e ordem:** `ark-theme.js:L119` (`init()`).
- **Auditoria de engenharia:**
  - **Causa direta de reentrância no bug P0 de modais (`L6A-P0-41`):** Ao observar `document.body` inteiro, captura a inserção de `#ark-safety-modal` (filho de `body`) e chama `self.enhanceSafetyModals()` (`L3535`) 150 ms depois, sequestrando os próprios botões do modal de segurança!
  - **Sobrecarga de CPU / varredura global (`L6A-P1-44`):** Em toda página nativa do LuCI (fora `/equipe-dashboard`), qualquer poll periódico de 3–5s (`status/overview`, `status/realtime`, `network/wireless`, `network/interfaces`, `status/processes`) dispara **12 métodos de varredura completa do DOM** (`cleanupButtons`, `enhancePasswordFields`, `enhanceTablesAndLogs`, `enhanceTabs`, `enhanceSafetyModals`, `enhanceModals`, `enhanceInterfaceBadges`, `enhanceNetlinkCharts`, `injectFeatureGuides`, `translateRemainingUI`, `hideRedundantOverviewSections`, `applyPageTransforms`), mesmo quando a mutação ocorreu apenas dentro de um único elemento de indicador ou tooltip.
  - **Sem guarda de idempotência:** Chamar `init()` novamente cria um segundo `MutationObserver` concorrente sobre `document.body`.
  - **Positivo:** Em `/equipe-dashboard` (`L3527-3529`), inteligentemente limita a apenas `enhanceModals()` e `enhancePasswordFields()`, evitando interferência na SPA principal.
- **Confronto com upstream:** MDN `MutationObserver` (`https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`) recomenda observar o sub-container mais específico possível (ex.: `#view` ou `#maincontent` + `#modal_overlay`) e inspecionar `mutations` antes de executar varreduras globais.
- **Sugestão:** Guardar `this._domObserver` contra dupla criação; ignorar mutações originadas exclusivamente dentro de `#ark-safety-modal` ou `.cbi-tooltip`; e, dentro do callback, restringir transformações à rota atual em vez de rodar todas as 12 funções em toda mutação. Impacto: reduz significativamente CPU no cliente em telas com polling contínuo e impede auto-interferência com overlays ARK.

---

## Arquivo 2: `root/www/luci-static/ark/ark-guides.js`

- **Funções encontradas:** `1` (via `count_js.sh`: `window.ARK_THEME_GUIDES` em L9-198)
- **Funções auditadas:** **1/1**

### 1. `window.ARK_THEME_GUIDES()` (`root/www/luci-static/ark/ark-guides.js:L9-L198`) — Nota: B
- **O que faz e papel arquitetural:** Catálogo lazy-loaded (desacoplado de `ark-theme.js` para manter o núcleo do tema `< 60 KiB` gzip) que retorna o objeto de texto trilíngue (`{ title, serve, fazer, rec, band? }` ou `{ skip: true }` ou `null`) para o banner contextual `#ark-feature-guide` em 22 rotas do LuCI, incluindo detecção dinâmica single/dual/tri-band em `/network/wireless`.
- **Contrato / forma correta de chamar:** `window.ARK_THEME_GUIDES(path, lang, existingGuide)` — `path: string` (`location.pathname`), `lang: string` (ex.: `'pt-br'`, `'en'`, `'es'`), `existingGuide: Element|null` (`#ark-feature-guide`). Retorna objeto `{ title, serve, fazer, rec, band? }`, `{ skip: true }` ou `null`.
- **Chamadores reais e ordem:** Chamado exclusivamente por `ArkTheme.injectFeatureGuides()` em `root/www/luci-static/ark/ark-theme.js:L533` após carregamento sob demanda do script em `L515-525`. Validado por `tests/test_audit_wave3.py:L159-165` e `scripts/verify_wave3_ui.py:L193-204`.
- **Auditoria de engenharia:**
  - **Segurança / XSS / Proibidos:** **100% limpo.** Não usa `innerHTML`, `alert`/`confirm`/`prompt`, `localStorage`, `cookies`, `eval` nem lê query string/dados de clientes para composição de saída — retorna apenas literais estáticos pré-redigidos. Em `L17`, lê `sec.textContent` somente para detecção booleana de banda (`6ghz`/`5ghz`/`2.4ghz`) sem nunca refletir esse conteúdo na saída.
  - **Divergência guia × UI em `/system/leds` (`L6A-P2-45`):** `L150` instrui o usuário a escolher no topo `"Alerta de Queda"` (`Outage Alert`), porém `transformSystemLeds` (`ark-theme.js:L3109`) só renderiza 3 cartões (`smart`, `night`, `default` — não existe botão `alert`).
  - **Cobertura `fw4` OpenWrt 24.10 / 25.12 (`L6A-P2-45`):** `L174` só casa `path.indexOf('/status/iptables') !== -1`, deixando `/status/nftables` (padrão `fw4`) sem guia (mesmo que o título em EN/ES já mencione `iptables / nftables`!).
  - **Fallback de idioma (`L6A-P2-45`):** `L10-12` testa `isEn` e `isEs`, caindo em PT-BR para qualquer outro idioma (como `fr`, `de`, `zh`, `it`) em vez de EN como fallback internacional.
  - **Hardware / rede hardcoded (`L6A-P2-45`):** `L67` recomenda literalmente o IP `192.168.12.1` (específico do perfil padrão ARK; pode confundir se o administrador configurou outra sub-rede), e `L137` cita `eth0` em `/network/switch` (legado `swconfig`; em roteadores DSA não existe `eth0` na tela de switch).
  - **Ordem condicional de `/network/wireless` (`L30,L43`):** Em `L30`, `bandKey = has6g ? 'tri' : (has5g ? 'dual' : 'single')`, mas em `L43` testa `else if (has5g && has2g)`! Se um roteador tiver apenas rádio 5 GHz (ou `has5g=true` e `has2g=false`), `bandKey` vira `'dual'` enquanto `guide` cai no `else` (`band: 'single'`, "2.4 GHz")! Consequência: `existingGuide.getAttribute('data-ark-band')` (`'single'`) **nunca bate** com `bandKey` (`'dual'`), fazendo `injectFeatureGuides()` reconstruir o DOM em **toda** mutação do `observeDOM()`!
- **Confronto com upstream:** `modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json:L42,63` (`openwrt-24.10`/`openwrt-25.12`) usa `admin/status/nftables`.
- **Sugestão:**
  1. Alinhar `bandKey` com a mesma condição de `L43`:
     ```js
     // Antes (ark-guides.js:30)
     var bandKey = has6g ? 'tri' : (has5g ? 'dual' : 'single');
     // Depois
     var bandKey = has6g ? 'tri' : ((has5g && has2g) ? 'dual' : 'single');
     ```
  2. Incluir `path.indexOf('/status/nftables') !== -1` em `L174`.
  3. Alinhar o texto de `/system/leds` (`L150`) aos 3 perfis realmente existentes (`Internet Conectada`, `Modo Noturno`, `Restaurar Padrão`) ou adicionar o botão `alert` em `ark-theme.js`.
  4. Usar `isPt = (l.indexOf('pt') === 0)` com fallback para EN em outros idiomas.
  Impacto: corrige loop de re-render em roteadores 5 GHz-only, habilita guia em `fw4` 24.10/25.12 e elimina divergência de documentação na UI.

---

## Achados do Lote

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L6A-P0-40` | P0 | `root/www/luci-static/ark/ark-theme.js:1788` | `recoverProcessList()` passa Array `['rpc','ui','fs']` para `L.require()`, que exige `string` (`name.replace()`), lançando `TypeError` síncrono antes do `.catch()` e travando `_recoveringProcesses = true` em deadlock permanente. | `openwrt/luci` `openwrt-24.10` `luci.js:L2388-2400` / `openwrt-25.12` `luci.js:L2458-2470`; LuCI JS API `luci` |
| `L6A-P0-41` | P0 | `root/www/luci-static/ark/ark-theme.js:1212-1267,1318-1329,3535` | Loop infinito inescapável em `/system/reboot` e `/system/flash`: `observeDOM()` (150ms) reexecuta `enhanceSafetyModals()`, cujos seletores amplos (`button.cbi-button` / `button.cbi-button-negative`) sequestram em fase de captura os próprios botões `.ark-modal-confirm` e `.ark-modal-cancel` de `#ark-safety-modal`, impedindo confirmar (e cancelar em reboot) e vazando `escHandler` via `existing.remove()`. | `openwrt/luci` `openwrt-24.10` `reboot.js:L31-34`, `flash.js:L406-408`; MDN `MutationObserver` |
| `L6A-P0-42` | P0 | `root/www/luci-static/ark/ark-theme.js:14-20` | Polyfill `String.prototype.format` viola o contrato anti-XSS do LuCI: especificador `%h` devolve argumento bruto sem escape HTML (além de omitir `%%`, `%f`, `%.Nf`, `%q`, `%x`, `%t`, `%m`). | `openwrt/luci` `openwrt-24.10` `cbi.js:L509-604` (`case 'h': esc(param, html_esc)`) |
| `L6A-P0-43` | P0 | `root/www/luci-static/ark/cascade.css:471-496,518-525` | `.cbi-tooltip { display: none !important; opacity: 0 !important; }` sem exceção para `body > .cbi-tooltip` vence os inline styles de `LuCI.ui.showTooltip()`, tornando permanentemente invisíveis todos os tooltips de erro de validação de formulário e `[data-tooltip]` nativos do LuCI. | `openwrt/luci` `openwrt-24.10` `ui.js:L3906,3997-4025` / `openwrt-25.12` `ui.js:L4174,4269-4297`; `cbi.js:L764-766` |
| `L6A-P0-44` | P0 | `root/www/luci-static/ark/ark-theme.js:53-73` | `hookLuciScript()` quebra a regex de boot `LuCI.__init__` (`/^(.*)\/luci\.js(?:\?v=([^?]+))?$/`) se `<script src*="/luci.js">` não tiver `?v=` (anexa `?ark=...` causando `InternalError: Cannot find url of luci.js`), e vaza `MutationObserver` em `documentElement` sem desconexão quando o script não existe ou já tem `ark=`. | `openwrt/luci` `openwrt-24.10` `luci.js:L2182-2192` / `openwrt-25.12` `luci.js:L2249-2259`; WHATWG HTML Scripting |
| `L6A-P0-45` | P0 | `root/www/luci-static/ark/ark-theme.js:3202,3224-3233,3415-3439` | Falso positivo de sucesso em `transformSystemLeds` (`#ark-rgb-apply-btn` e `applyPreset`): chamadas `ubus file.exec` não validam `res.code !== 0` (em `file.exec`, erro de processo resolve a Promise), reportando `✅ aplicada com sucesso!` mesmo em falha; `#ark-rgb-hex-manual` aceita entrada não-hex não validada. | `openwrt/luci` `openwrt-24.10` `fs.js:L268-276`, `rpc.js:L296`; `root/usr/lib/ark/modules/system.sh:L2181-2189` |
| `L6A-P1-40` | P1 | `root/www/luci-static/ark/ark-theme.js:545,1325-1326,1356,1642-1644,1757,1763,1816,1904,2638` | Sinks `innerHTML` sem `escHtml()` ou construção segura em métodos públicos (`showSafetyDialog` `opts.message`, `showCountdownScreen` `title/seconds/note`), `E('span', ..., proc.COMMAND)` em `L1816` (string crua cai em `node.innerHTML` no `DOM.append` de `luci.js:L1329` — deveria ser `[proc.COMMAND]`), dados RPC (`ch.mhz`/`meta.badge`/`item.percent`), texto de botão (`btn.textContent`), `injectFeatureGuides` e `getOrCreateRadioCard`. (SSIDs em L2803 e interfaces em L2976-2990 estão corretamente protegidos.) | MDN `Element.innerHTML`; `openwrt/luci` `openwrt-24.10` `luci.js:L1311-1333,L1378,L1504` (`dom.append` / `dom.content` / `E()`) |
| `L6A-P1-41` | P1 | `root/www/luci-static/ark/{ark-theme.js,cascade.css,mobile.css}`; `Makefile:84,94`; `tests/test_audit_wave3.py:197` | Orçamento do núcleo do tema: bruto = 322.254 B (`69.351 B` gzip -6 = 67,73 KiB > 60 KiB e > 64 KiB trava CI); minificado descomprimido = 228.844 B (3,7× o texto literal "< 60 KB minificado" da Seção 1 de `10-spec-driven-governance.md`). Apenas minificado+gzip (`54.326 B` = 53,05 KiB) cumpre `< 60 KiB`, mas `dist/minified/` está no `.gitignore:19`, fazendo builds limpos empacotarem 322 KB brutos. | `.agents/rules/10-spec-driven-governance.md` Seções 1 e 4; `.agents/skills/ark-theme-ui/SKILL.md` Seção 5 |
| `L6A-P1-42` | P1 | `root/www/luci-static/ark/cascade.css:409,1043-1046,1410-1411,3274,3279`; `mobile.css` | Uso massivo de `!important` (1.596 em `cascade.css` + 296 em `mobile.css` = 1.892) com conflitos reais no LuCI nativo: `.cbi-dropdown[open] > ul.dropdown` (`left: 0 !important`, `max-height: 280px !important`) anula posicionamento dinâmico de `ui.js`; `div[id*="pw"] > button.cbi-button-neutral` oculta botões por substring ampla; `#modal_overlay` usa `100vw`/`100vh` em vez de `100%`/`100dvh`; `[data-tab-active="true"] { overflow: visible }`. | `openwrt/luci` `openwrt-24.10` `ui.js:L1275-1315`; `.agents/skills/ark-theme-ui/SKILL.md` Seções 2 e 7.1 |
| `L6A-P1-43` | P1 | `root/www/luci-static/ark/ark-theme.js:1413,1678,1992-2203,2250,2727-2782,2955-2966` | Quebras de compatibilidade LuCI 24.10/25.12 e i18n funcional: `transformNetworkWireless` usa regex apenas em EN (`Channel:`, `Bitrate:`, `Mode:`, `Encryption:`) falhando em PT-BR (`Canal:`, `Taxa de bits:`, `Modo:`, `Criptografia:`); `transformStatusIptables` não trata `/status/nftables` (fw4) e `Política:` falha em EN; 3 links hardcoded `/cgi-bin/luci/admin/...` em vez de `L.url()`; `transformNetworkInterfaces` mapeia só nomes swconfig (`eth0.1`/`eth0.2`/`radio0`), não DSA. | `openwrt/luci` `openwrt-24.10` `wireless.js:L105-145`, `base.po`, `luci-mod-status.json:L42,63` (`25.12:L63`), `luci.js:L2784` |
| `L6A-P1-44` | P1 | `root/www/luci-static/ark/ark-theme.js:77-120,216-220,1417-1428,1479-1487,2689,3517-3554` | Vazamento/multiplicação de timers e observers + thrashing no `observeDOM`: `init()` não é idempotente; `procPoll` duplicado (`init:L107` + `applyPageTransforms:L1419`); `enhanceNetlinkCharts` cria novo `setInterval(100ms)` em cada mutação DOM; `MutationObserver` de `#topmenu` nunca desconecta; `observeDOM` roda 12 varreduras globais a cada poll do LuCI e `transformNetworkWireless:L2689` apaga/recria `#ark-r*-ssids` causando flicker e perda de foco. | `openwrt/luci` `menu-bootstrap.js:L57-75`; `wireless.js:L665-694`; MDN `MutationObserver` |
| `L6A-P1-45` | P1 | `root/www/luci-static/ark/ark-theme.js:589-628` | `enhanceTabs()` viola `LuCI.ui.tabs.handleTab`: seleciona sub-abas aninhadas via `querySelectorAll('[data-tab]')`, força `style.display` inline, omite `CustomEvent('cbi-tab-active')` e `setActiveTabId()`, e ao remover `cbi-tab-disabled` antes do handler nativo faz o LuCI abortar na guarda `!tab.classList.contains('cbi-tab-disabled')`. | `openwrt/luci` `openwrt-24.10` `ui.js:L4565-4593` / `openwrt-25.12` `ui.js:L4848-4876` |
| `L6A-P1-46` | P1 | `root/www/luci-static/ark/ark-theme.js:223-269,271-342,349-391` | `initGlobalEscHandler` chama `luciUi.hideModal()` direto (contornando `ui.js:cancelModal` e deixando Promises/uploads sem cancelamento) e dispara `restoreScroll()` em todo `Escape` mesmo sem modal aberto; `recordScroll()` (`if (winY > 0)`) nunca grava `0` causando salto ao fechar modal no topo; `restoreScroll()` dispara 6 scrolls (até 250ms) sem cancelamento; `enhanceModals` recria `_isApplyingModal` a cada ciclo e duplica `restoreScroll()`. | `openwrt/luci` `openwrt-24.10` `ui.js:L3898,3972-3982` / `openwrt-25.12` `ui.js:L4250-4263` |
| `L6A-P1-47` | P1 | `root/www/luci-static/ark/ark-theme.js:2890-3055` | `transformNetworkInterfaces()` nunca atualiza `#ark-iface-grid` após a 1ª renderização (`if (document.getElementById('ark-iface-grid')) return;` em L2892), congelando RX/TX/Uptime/IPv4/status na UI enquanto a tabela atualizada pelo poll do LuCI fica oculta (`display: none !important`); parsing por regex em `innerHTML` e `wan6` exibindo `IPv4: DHCP`. | `openwrt/luci` `openwrt-24.10` `interfaces.js:L1358` |
| `L6A-P1-48` | P1 | `root/www/luci-static/ark/ark-theme.js:33-41`; `root/usr/share/ucode/luci/template/themes/ark/header.ut:57-65` | Bloco JS de limpeza de query string (`_v`/`_ts` via `URLSearchParams` + `history.replaceState`) duplicado literalmente em `header.ut:L57-65` e `ark-theme.js:L33-41` (ausente em `header.htm` Lua). (`footer.ut` e `footer.htm` confirmados limpos sem duplicação de modal/Escape/dropdown.) | `.agents/rules/10-spec-driven-governance.md` Seção 2 |
| `L6A-P2-40` | P2 | `root/www/luci-static/ark/ark-theme.js:50,506` | Versão fallback hardcoded obsoleta `'1.5.14'` divergindo da versão canônica `2.2.31` (`VERSION`, `Makefile:L4`, `common.sh:L8`, `header.ut:L10`, `header.htm:L16`). | `VERSION`; `Makefile:L4` |
| `L6A-P2-41` | P2 | `root/www/luci-static/ark/ark-theme.js:569-575,632-891,1043-1308,1525-2549,2957-3443` | `translateRemainingUI` destrói elementos filhos (ícones de ordenação, `<abbr>`, `#indicators` clicável) ao sobrescrever `textContent` sem checar `children.length === 0`; `dictEs['NAT Rules']` contém `'Regras de NAT'` (PT em vez de ES); dezenas de banners/cards/botões hardcoded apenas em PT-BR ignorando `lang=en`/`es`; `cleanupButtons:L3500` adiciona `cbi-button-neutral` a botões do próprio tema (`.ark-modal-close-btn`, `#ark-menu-toggle`). | `openwrt/luci` `openwrt-24.10` `luci.js:L2660-2663` |
| `L6A-P2-42` | P2 | `root/www/luci-static/ark/ark-theme.js:1022-1206` | `enhanceTablesAndLogs()` captura `NodeList` `rows` (L1029) e `rawLogLines` (L1091) uma única vez; após updates dinâmicos de tabela (`cbi_update_table` / poll) o filtro busca em nós desconectados do DOM; `URL.revokeObjectURL` síncrono em L1197 pode abortar download em Safari antigo. | `openwrt/luci` `openwrt-24.10` `cbi.js:L744-754` |
| `L6A-P2-43` | P2 | `root/www/luci-static/ark/ark-theme.js:893-1020,3491-3497` | `enhancePasswordFields()` define `toggle.tabIndex = -1` (inaccessible por teclado), rotula qualquer senha `>= 8` chars como `"Forte 🛡️"` sem checar complexidade (divergindo de `password.js` upstream), e supressor `txt === ''` (duplicado em `cleanupButtons`) pode ocultar botões neutros com ícone SVG. | `openwrt/luci` `openwrt-24.10` `password.js:L23-35` |
| `L6A-P2-44` | P2 | `root/www/luci-static/ark/ark-theme.js:1728-1734,1808-1810,1881,1908-1909,1977,2205-2217,2244-2245,2444,2519-2522` | Bugs/imprecisões secundárias em transformadores: `injectRealProcessMemory:L1908-1909` nunca detecta `[kernel]` porque `cmdCell` já recebeu prefixo `'⚡ Kernel'` e L1881 apaga `.ark-sort-icon`; `makeProcessesTableSortable:L1977` concatena dígitos de MB e %; `makeSignalHandler:L1808-1810` descarta `newProcs` e bate no throttle de 6s; `transformStatusProcesses:L1731` inventa `VSZ/2`; `transformSystemFlash:L2444` hardcoda `"Flash (16 MB)"`/`mtd0`/`art (mtd9)`; `transformSystemReboot:L2519` oculta `<p class="alert-message warning">` de mudanças não salvas; `hideRedundantOverviewSections` duplica `transformStatusOverview:L2341`. | `openwrt/luci` `openwrt-24.10` `processes.js:L18-24`, `reboot.js:L24-28` |
| `L6A-P2-45` | P2 | `root/www/luci-static/ark/ark-guides.js:9-198` | `bandKey` em L30 diverge da condição `has5g && has2g` em L43 (loop de re-render em hardware 5 GHz-only); `/system/leds` (L150) cita perfil `"Alerta de Queda"` inexistente no DOM de `transformSystemLeds:L3109`; `/status/iptables` (L174) não cobre `/status/nftables`; fallback de idioma não-EN/ES cai em PT-BR; IP `192.168.12.1` (L67) e `eth0` (L137) hardcoded. | `openwrt/luci` `openwrt-24.10`/`25.12` `luci-mod-status.json:L42,63` |
| `L6A-P2-46` | P2 | `root/www/luci-static/ark/ark-theme.js:1232,1261,1318-1374`; `root/usr/share/rpcd/acl.d/ark-theme.json:9-13` | `showSafetyDialog` omite countdown de 2s no botão confirmar (`ark-theme-ui/SKILL.md` Seção 4) e `role="dialog" aria-modal="true"`; `showCountdownScreen` cobre o modal nativo de confirmação do `flash.js` (reset) e o `awaitReconnect()` de `reboot.js` sem tratamento de falha RPC nem cleanup do `setInterval`; ACL `ark-theme.json` concede `write` em `/usr/sbin/equipe-dashboard-control` sob o escopo global `luci-access` (enquanto `read` via `/usr/libexec/ark-theme-ro` está corretamente mínimo). | `openwrt/luci` `openwrt-24.10` `reboot.js:L39-59`, `flash.js:L406-408`; `.agents/skills/ark-theme-ui/SKILL.md` Seção 4 |

---

## Referências consultadas

Todas as URLs abaixo foram efetivamente abertas e verificadas (HTTP 200) durante esta auditoria:

1. **LuCI JavaScript API Docs (oficial):**
   - `https://openwrt.github.io/luci/jsapi/` (índice da documentação JS API)
   - `https://openwrt.github.io/luci/jsapi/luci` (classe `LuCI`, `L.require`, `L.url`)
   - `https://openwrt.github.io/luci/jsapi/luci/ui` (classe `LuCI.ui`: `showModal`, `hideModal`, `tabs`, `Dropdown`, `showTooltip`)
   - `https://openwrt.github.io/luci/jsapi/luci/dom` (classe `LuCI.dom`: `content`, `create`, `E()`)
   - `https://openwrt.github.io/luci/jsapi/luci/rpc` (classe `LuCI.rpc`: `declare`, sessão `ubus`)
   - `https://openwrt.github.io/luci/jsapi/global` (globais LuCI)
2. **Código-fonte upstream `openwrt/luci` (branches `openwrt-24.10` e `openwrt-25.12`):**
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/header.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/footer.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/header.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/footer.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/htdocs/luci-static/resources/menu-bootstrap.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/htdocs/luci-static/resources/menu-bootstrap.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/header.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/ucode/template/header.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/view.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/ucode/template/view.ut`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/luci.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/ui.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/cbi.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/rpc.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/po/pt_BR/base.po`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-status/htdocs/luci-static/resources/view/status/processes.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-status/htdocs/luci-static/resources/view/status/channel_analysis.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-status/htdocs/luci-static/resources/view/status/iptables.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-mod-status/htdocs/luci-static/resources/view/status/nftables.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-system/htdocs/luci-static/resources/view/system/flash.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-system/htdocs/luci-static/resources/view/system/reboot.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-system/htdocs/luci-static/resources/view/system/password.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-system/htdocs/luci-static/resources/view/system/leds.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-network/htdocs/luci-static/resources/view/network/wireless.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-network/htdocs/luci-static/resources/view/network/interfaces.js`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-network/htdocs/luci-static/resources/view/network/diagnostics.js`
3. **Especificações Web (MDN / WHATWG):**
   - `https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`
   - `https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`
   - `https://html.spec.whatwg.org/multipage/scripting.html`
4. **Governança e Contratos do Projeto:**
   - `.agents/rules/10-spec-driven-governance.md`
   - `.agents/skills/ark-theme-ui/SKILL.md`
   - `root/usr/share/rpcd/acl.d/ark-theme.json` e `root/usr/libexec/ark-theme-ro`
   - `tests/test_audit_wave3.py` e `scripts/offline-review.sh`
