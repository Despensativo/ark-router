# Auditoria Técnica ARK Router v2.2.31 — LOTE 6B (Parte 1: `adblock.js`, `ezsetup.js`, `lifecycle.js`, `speedify.js`, `speedtest.js`, `starlink.js`, `vpn.js`)

- **Escopo desta parte:** 7 módulos SPA em `GitHub/luci-app-ark-router/src/modules/` (164 funções no total).
- **Versão auditada:** `2.2.31` (confirmada sem divergência em `VERSION`, `root/usr/share/ark-router/VERSION`, `Makefile` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` e `src/core/header.js:L28`).
- **Modo:** Somente leitura do código; `overview.js` e `po/*` não foram lidos.
- **Comando de contagem usado:**
  ```sh
  rg -cP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt <arquivo>
  ```
  Onde `js_func_pattern.txt` contém o padrão PCRE unificado cobrindo declarações `function`, atribuições `const/let/var`/`prop =` com `function`/`L.bind`/arrow, propriedades de objeto `chave: function`/`L.bind`/arrow e métodos abreviados ES6:
  ```regex
  ^\s*(?:async\s+)?function\s*\*?\s*[A-Za-z_$][\w$]*\s*\(|^\s*(?:const|let|var)\s+[A-Za-z_$][\w$]*\s*=\s*(?:L\.bind\s*\(\s*)?(?:async\s+)?(?:function\b|\([^()]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)|^\s*(?:['"][^'"]+['"]|[A-Za-z_$][\w$]*)\s*:\s*(?:L\.bind\s*\(\s*)?(?:async\s+)?(?:function\b|\([^()]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)|^\s*(?!(?:if|for|while|switch|catch|return|function|else|do|with|try)\b)(?:async\s+)?[A-Za-z_$][\w$]*\s*\([^()]*\)\s*\{|^\s*[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)*\s*=\s*(?:L\.bind\s*\(\s*)?(?:async\s+)?(?:function\b|\([^()]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)
  ```

| Arquivo | Linhas | Funções encontradas | Funções auditadas |
|---|---:|---:|---:|
| `src/modules/adblock.js` | 848 | 22 | 22/22 |
| `src/modules/ezsetup.js` | 870 | 25 | 25/25 |
| `src/modules/lifecycle.js` | 1148 | 27 | 27/27 |
| `src/modules/speedify.js` | 566 | 18 | 18/18 |
| `src/modules/speedtest.js` | 447 | 17 | 17/17 |
| `src/modules/starlink.js` | 787 | 19 | 19/19 |
| `src/modules/vpn.js` | 1140 | 36 | 36/36 |
| **Total Parte 1** | **5806** | **164** | **164/164** |

---

## 1. `src/modules/adblock.js`

**Funções encontradas: 22 | Funções auditadas: 22/22**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/adblock.js` (22 ocorrências: L3, L28, L127, L132, L144, L149, L174, L199, L210, L270, L279, L312, L362, L392, L574, L607, L619, L676, L735, L772, L803, L809).

### `adblockCard()` (`src/modules/adblock.js:L3-L173`) — Nota: A
- **O que faz e papel arquitetural:** Constrói o card expansível (accordion) do módulo Bloqueador de Anúncios (AdGuard Home local ou DNS filtrado em nuvem), exibindo estado, métricas de consultas/bloqueios, switch liga/desliga e botões de ação.
- **Contrato / forma correta de chamar:** Sem parâmetros; requer `this.feature('adblock')`, `setupCardAccordion` (`src/core/helpers.js:L1400`), `E()` (`LuCI.dom.create`). Retorna `HTMLElement` (`<section class="ex-card ex-adblock-card">`).
- **Chamadores reais e ordem:** `src/modules/render.js:L2193` (`this.adblockCard()`); `src/modules/system.js:L3564` (`refreshChangedFeatureCard('adblock')`).
- **Auditoria de engenharia:** Sem `innerHTML`, `alert`/`confirm`/`prompt` ou timers vazados; todos os filhos de `E()` usam arrays `[...]` (`createTextNode`). Ponto de atenção de segurança em `L137`: `href: f.zt_web_url` vem de `adblock_status_json` (`adblock.sh`) sem validar esquema `^https?://` no cliente (risco baixo por origem root/backend, porém defesa em profundidade recomendada). i18n parcial: strings do card dependem de `MutationObserver`/`translateTree`, com strings dinâmicas concatenadas (`L54-L55`, `L88`, `L153`) fora do dicionário fixo EN/ES.
- **Confronto com upstream:** Uso de `E('tag', attrs, [children])` conforme `LuCI.dom.append` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/luci.js:L1315-L1321`, https://openwrt.github.io/luci/jsapi/luci/dom) garante inserção via `document.createTextNode()`.
- **Sugestão:** Validar `^https?://` em `f.zt_web_url` antes de atribuir `href` (`L134-L140`):
  - **Antes:** `(active && mode === 'local' && f.zt_web_url) ? E('a', { ..., href: f.zt_web_url, ... }) : ''`
  - **Depois:** `(active && mode === 'local' && /^https?:\/\//i.test(String(f.zt_web_url || ''))) ? E('a', { ..., href: f.zt_web_url, ... }) : ''`
  - **Impacto:** Defesa em profundidade contra URL inválida ou esquema `javascript:` caso dados externos cheguem a `zt_web_url`.

### `adblockCard > toggleInput.change()` (`src/modules/adblock.js:L28-L41`) — Nota: S
- **O que faz e papel arquitetural:** Handler do checkbox liga/desliga do bloqueador; desabilita o controle e invoca `self.runFeatureMutation('adblock', ['feature-toggle', 'adblock', '1'|'0'], ...)`, revertendo o estado visual se a confirmação falhar e o nó continuar conectado.
- **Contrato / forma correta de chamar:** Evento DOM `change` (`ev.currentTarget` = `<input type="checkbox">`). RPC: `['feature-toggle', 'adblock', '1'|'0']` -> despachado em `root/usr/sbin/equipe-dashboard-control:L324` (`feature-*`) -> `ezsetup.sh` `feature-toggle` (`$2=key`, `$3=0|1`).
- **Chamadores reais e ordem:** Registrado em `src/modules/adblock.js:L28` via `E('input', { change: ... })`; delega para `system.js:L3575` (`runFeatureMutation`).
- **Auditoria de engenharia:** Evita duplo clique (`input.disabled = true`), verifica `input.isConnected` antes de reverter após mutação, e `runFeatureMutation` sempre resolve booleano sem rejeitar (sem promessa não tratada).
- **Confronto com upstream:** Registro via `dom.attr` (`luci.js:L1408-L1410`, https://openwrt.github.io/luci/jsapi/luci/dom) e verificação `Node.isConnected` (MDN). Sem desvios.

### `adblockCard > btnAtivar.click()` (`src/modules/adblock.js:L127`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de configuração/ativação do bloqueador quando inativo.
- **Contrato / forma correta de chamar:** Handler `click` sem argumentos; chama `self.openAdblockSetupModal(f)`.
- **Chamadores reais e ordem:** Botão `▶ Ativar Bloqueador` (`src/modules/adblock.js:L124-L128`).
- **Auditoria de engenharia:** Delegação direta e segura, sem efeito colateral indesejado.
- **Confronto com upstream:** Conforme `LuCI.dom.attr` (`luci.js:L1408`).

### `adblockCard > btnAbrirAdguard.click()` (`src/modules/adblock.js:L132`) — Nota: S
- **O que faz e papel arquitetural:** Inicia o fluxo de SSO 1-clique para abrir o painel web do AdGuard Home local.
- **Contrato / forma correta de chamar:** Handler `click`; chama `self.openAdguardWithSSO(f)`.
- **Chamadores reais e ordem:** Botão `Abrir Painel AdGuard ↗` (`src/modules/adblock.js:L129-L133`), renderizado apenas quando `active && mode === 'local'`.
- **Auditoria de engenharia:** Limpo, sem mutações ou risco XSS.
- **Confronto com upstream:** Conforme `LuCI.dom.attr` (`luci.js:L1408`).

### `adblockCard > btnConfigurar.click()` (`src/modules/adblock.js:L144`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de configuração do bloqueador quando já ativo.
- **Contrato / forma correta de chamar:** Handler `click`; chama `self.openAdblockSetupModal(f)`.
- **Chamadores reais e ordem:** Botão `⚙️ Configurar Bloqueio` (`src/modules/adblock.js:L141-L145`).
- **Auditoria de engenharia:** Limpo e idempotente.
- **Confronto com upstream:** Conforme `LuCI.dom.attr` (`luci.js:L1408`).

### `adblockCard > btnDesinstalar.click()` (`src/modules/adblock.js:L149`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal destrutivo com contagem regressiva de 5s para desinstalar o AdGuard Home.
- **Contrato / forma correta de chamar:** Handler `click`; chama `self.openAdguardUninstallModal(f)`.
- **Chamadores reais e ordem:** Botão `🗑️ Desinstalar AdGuard Home` (`src/modules/adblock.js:L146-L150`), exibido quando `hasAdguard` é verdadeiro.
- **Auditoria de engenharia:** Exige confirmação explícita antes da ação destrutiva.
- **Confronto com upstream:** Conforme `LuCI.dom.attr` (`luci.js:L1408`).

### `openAdguardWithSSO()` (`src/modules/adblock.js:L174-L198`) — Nota: B
- **O que faz e papel arquitetural:** Calcula a URL local do AdGuard Home, solicita token SSO via `adblock-sso-login`, grava cookie `agh_session` e abre nova aba (ou solicita senha via `openAdguardSSOModal`).
- **Contrato / forma correta de chamar:** `openAdguardWithSSO(f)` onde `f` é o objeto de feature `adblock`. RPC: `fs.exec('/usr/sbin/equipe-dashboard-control', ['adblock-sso-login'])` -> `equipe-dashboard-control:L316` (`adblock*`) -> `adblock.sh:L1580` (`adblock_sso_login ""`).
- **Chamadores reais e ordem:** `src/modules/adblock.js:L132`.
- **Auditoria de engenharia:** (1) `L189` grava `document.cookie = 'agh_session=' + res.token + '; path=/; max-age=31536000; SameSite=Lax'`: persiste token de sessão administrativa por **1 ano** sem `Secure` quando o painel está em HTTPS e sem sanitizar `res.token` contra `;`/CR/LF (além de ser necessariamente acessível a JS/não-`HttpOnly` pelo desenho de cookie client-side) — achado `L6B-P1-01`. (2) `L179` força `http://` mesmo se o roteador estiver em IPv6 literal (`cleanHost` sem colchetes `[...]`) ou `f.web_url` contiver esquema inesperado. (3) `L191, L196` passam `'noopener,noreferrer'` corretamente em `window.open`.
- **Confronto com upstream:** MDN `Document.cookie` (https://developer.mozilla.org/en-US/docs/Web/API/Document/cookie) recomenda `Secure` em origens HTTPS e validação de caracteres válidos de valor de cookie; MDN `Window.open` (https://developer.mozilla.org/en-US/docs/Web/API/Window/open).
- **Sugestão:** Validar `res.token` (`^[A-Za-z0-9._-]+$`), reduzir `max-age` (ex. `86400`), adicionar `; Secure` quando `window.location.protocol === 'https:'` e validar `^https?://` em `targetUrl`:
  - **Antes (`L188-L191`):**
    ```js
    if (res.token) {
        document.cookie = 'agh_session=' + res.token + '; path=/; max-age=31536000; SameSite=Lax';
    }
    window.open(targetUrl, '_blank', 'noopener,noreferrer');
    ```
  - **Depois:**
    ```js
    if (res.token && /^[A-Za-z0-9._-]+$/.test(String(res.token))) {
        const sec = window.location.protocol === 'https:' ? '; Secure' : '';
        document.cookie = 'agh_session=' + res.token + '; path=/; max-age=86400; SameSite=Lax' + sec;
    }
    if (/^https?:\/\//i.test(targetUrl)) window.open(targetUrl, '_blank', 'noopener,noreferrer');
    ```
  - **Impacto:** Reduz exposição prolongada do token de sessão do AdGuard Home e elimina injeção de atributos no cookie.

### `openAdguardSSOModal()` (`src/modules/adblock.js:L199-L269`) — Nota: A
- **O que faz e papel arquitetural:** Exibe modal solicitando a senha `admin` do AdGuard Home quando o SSO automático sem senha falha, oferecendo também link direto para a tela de login tradicional.
- **Contrato / forma correta de chamar:** `openAdguardSSOModal(f, targetUrl)`. Chama `ui.showModal` com título estático e nós `E()`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L194`.
- **Auditoria de engenharia:** Boa UX mobile (`L268` evita `focus()` automático em telas estreitas/coarse pointer para não abrir teclado virtual). Sem XSS (`targetUrl` usado em `href` na `L259` — mesma recomendação de validar `^https?://`). Botão Cancelar usa `ui.hideModal` diretamente (adequado conforme `ui.js:L3982`, mas não restaura scroll do tema como `closeModal()` faz em `formatters.js:L587-L589`).
- **Confronto com upstream:** `LuCI.ui.showModal` / `hideModal` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/ui.js:L3956-L3985`, https://openwrt.github.io/luci/jsapi/luci/ui).
- **Sugestão:** Usar `closeModal` no botão Cancelar (`L253`) para consistência com restauração de scroll do tema ARK e validar `^https?://` em `targetUrl`.
  - **Antes:** `click: ui.hideModal`
  - **Depois:** `click: closeModal`
  - **Impacto:** Evita bloqueio residual de scroll em dispositivos mobile.

### `openAdguardSSOModal > submitBtn.click()` (`src/modules/adblock.js:L210-L238`) — Nota: B
- **O que faz e papel arquitetural:** Envia a senha digitada ao backend (`adblock-sso-login <pass>`), grava o cookie `agh_session` se autenticado e abre o painel do AdGuard.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['adblock-sso-login', pass]` -> `equipe-dashboard-control:L316` -> `adblock.sh:L1580-L1581` (`adblock_sso_login "$2"`). Ordem/tipo dos argumentos conferem.
- **Chamadores reais e ordem:** Botão `Conectar e Abrir Painel` (`src/modules/adblock.js:L208-L239`).
- **Auditoria de engenharia:** Mesmo problema de `L189` no cookie `agh_session` (`L222`: `max-age=31536000`, sem `Secure` em HTTPS, sem validação de formato de `res.token` — `L6B-P1-01`). Também passa a senha como argumento CLI (`pass`) em `fs.exec`, visível brevemente em `/proc/<pid>/cmdline` no roteador (limitação inerente ao contrato atual de `adblock-sso-login`). Limpa corretamente `submitBtn.disabled` no ramo de erro e usa `textContent` para `statusMsg` (sem XSS).
- **Confronto com upstream:** `LuCI.fs.exec` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-L276`, https://openwrt.github.io/luci/jsapi/luci/fs) e MDN `Document.cookie`.
- **Sugestão:** Aplicar a mesma validação de token + `max-age=86400` + flag `Secure` em HTTPS descrita em `openAdguardWithSSO()` (`L6B-P1-01`).
  - **Antes:** `document.cookie = 'agh_session=' + res.token + '; path=/; max-age=31536000; SameSite=Lax';`
  - **Depois:** Validar `/^[A-Za-z0-9._-]+$/` + `max-age=86400` + `; Secure` sob HTTPS.
  - **Impacto:** Segurança de sessão do AdGuard Home.

### `openAdguardUninstallModal()` (`src/modules/adblock.js:L270-L361`) — Nota: B
- **O que faz e papel arquitetural:** Exibe modal destrutivo com aviso detalhado e contagem regressiva de 5 segundos antes de habilitar o botão de desinstalação completa do AdGuard Home.
- **Contrato / forma correta de chamar:** `openAdguardUninstallModal(f)`. Usa `setInterval` de 1s e `ui.showModal`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L149`, `src/modules/adblock.js:L803`.
- **Auditoria de engenharia:** (1) Boa prática de confirmação destrutiva com trava temporal. (2) Armadilha LuCI em `L318-L335`: a guarda `if (!document.contains(confirmBtn))` supõe que `ui.hideModal()` remove o conteúdo do DOM, **mas em `openwrt/luci` `ui.js:L3982-L3985` `hideModal()` apenas remove a classe `modal-overlay-active` de `document.body`** — os filhos do modal permanecem conectados ao documento até outro `showModal()`. Se o usuário fechar via Escape/backdrop, o `setInterval` continua rodando até completar os 5s (vazamento limitado a 5s porque `countdown--` encerra o timer). (3) Padrão duplicado quase idêntico em `speedify.js:L188-L261` (`uninstallSpeedify`, `L6B-P2-01`).
- **Confronto com upstream:** `LuCI.ui.hideModal` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/ui.js:L3982-L3985`, https://openwrt.github.io/luci/jsapi/luci/ui) não limpa filhos do `#modal_overlay`; MDN `Window.setInterval` (https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval).
- **Sugestão:** Verificar também `!document.body.classList.contains('modal-overlay-active')` no tick do `setInterval` e extrair helper compartilhado de modal destrutivo com countdown:
  - **Antes (`L319`):** `if (!document.contains(confirmBtn)) {`
  - **Depois:** `if (!document.contains(confirmBtn) || !document.body.classList.contains('modal-overlay-active')) {`
  - **Impacto:** Cancela o timer imediatamente ao fechar o modal por Escape/backdrop e elimina duplicação com `speedify.js`.

### `openAdguardUninstallModal > confirmBtn.click()` (`src/modules/adblock.js:L279-L307`) — Nota: A
- **O que faz e papel arquitetural:** Executa `adblock-uninstall` após o countdown zerar, exibe modal de progresso e recarrega a página em caso de sucesso ou queda esperada de XHR durante reinício de serviços.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['adblock-uninstall']` -> `equipe-dashboard-control:L316` -> `adblock.sh:L1617` (`adblock_uninstall`). Confere.
- **Chamadores reais e ordem:** Botão `Confirmar Desinstalação` (`src/modules/adblock.js:L275-L308`).
- **Auditoria de engenharia:** Limpa `timer` antes de trocar o modal, desabilita `confirmBtn` e checa `r && r.code`. Pequena duplicação em `L297`: reimplementa detecção manual de erro de rede (`XHR|NetworkError|Failed to fetch`) em vez de reutilizar `isExpectedApplyDisconnect(err)` de `src/core/formatters.js:L569` (deixando de fora `timeout`/`timed out`).
- **Confronto com upstream:** `LuCI.fs.exec` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-L276`).
- **Sugestão:** Substituir a verificação inline na `L297` por `isExpectedApplyDisconnect(err)`:
  - **Antes:** `if (msg.indexOf('XHR') !== -1 || msg.indexOf('NetworkError') !== -1 || msg.indexOf('Failed to fetch') !== -1)`
  - **Depois:** `if (isExpectedApplyDisconnect(err))`
  - **Impacto:** Cobre também timeouts de rede e remove duplicação com `formatters.js`.

### `openAdguardUninstallModal > cancelBtn.click()` (`src/modules/adblock.js:L312-L315`) — Nota: S
- **O que faz e papel arquitetural:** Cancela a desinstalação, limpa o `setInterval` de contagem regressiva e fecha o modal.
- **Contrato / forma correta de chamar:** Handler `click` sem argumentos.
- **Chamadores reais e ordem:** Botão `Cancelar` (`src/modules/adblock.js:L310-L316`).
- **Auditoria de engenharia:** Limpeza explícita e imediata de `timer` antes de `ui.hideModal()`.
- **Confronto com upstream:** Conforme `LuCI.ui.hideModal` (`ui.js:L3982`).

### `openAdblockSetupModal()` (`src/modules/adblock.js:L362-L847`) — Nota: B
- **O que faz e papel arquitetural:** Monta e abre o modal completo de ativação/configuração do bloqueador (escolha Local vs Nuvem, cache RAM, porta web, acesso ZeroTier, proteções Malware/Parental/SafeSearch/DNS Intercept, NextDNS ID, listas negra/branca e sincronização oficial).
- **Contrato / forma correta de chamar:** `openAdblockSetupModal(f)` onde `f` é `this.feature('adblock')`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L127`, `src/modules/adblock.js:L144`.
- **Auditoria de engenharia:** Construção DOM segura via `E()` com arrays `[...]` (sem XSS mesmo com listas ou `nextdns_id` arbitrários). Todos os `addEventListener` (`L477`, `L557`, `L577`, `L612-L613`) são anexados a elementos locais do modal, coletados pelo GC quando o próximo `showModal` substitui o conteúdo. Pontos negativos: (1) função monolítica de 485 linhas; (2) mistura `_t()` apenas em `L413-L474` e deixa todo o restante sem `_t()`; (3) não valida no cliente portas reservadas (`22, 53, 80, 443, 5335, 5353`) que `adblock.sh:L843` reverte silenciosamente para `3000`; (4) contém defeito grave no submit em `L828` (auditado na ficha do handler `L809`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), `LuCI.dom.create` (`luci.js:L1315`), MDN `EventTarget.addEventListener` (https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener).
- **Sugestão:** Validar porta web contra lista reservada (`[22, 53, 80, 443, 5335, 5353]`) antes do envio e padronizar chamadas `_t()`.
  - **Antes (`L820`):** `const webPort = parseInt(portInput.value, 10) || 3000;`
  - **Depois:** Validar intervalo `80..65535` excluindo portas reservadas e notificar o usuário em vez de deixar o backend substituir silenciosamente por `3000`.
  - **Impacto:** Evita surpresa operacional ao configurar porta web do AdGuard Home.

### `openAdblockSetupModal > makeToggleRow()` (`src/modules/adblock.js:L392-L409`) — Nota: S
- **O que faz e papel arquitetural:** Helper local que constrói uma linha padronizada com título, descrição e switch checkbox para opções de proteção no modal.
- **Contrato / forma correta de chamar:** `makeToggleRow(title, desc, checked)` -> retorna `{ row: HTMLElement, input: HTMLInputElement }`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L411`, `L430`, `L449`, `L455`, `L508`.
- **Auditoria de engenharia:** Envolve `title` e `desc` em arrays (`Array.isArray(...) ? ... : [...]`), garantindo que `E()` jamais caia no caminho `innerHTML` mesmo recebendo string simples.
- **Confronto com upstream:** Conforme `LuCI.dom.append` (`luci.js:L1315-L1321`).

### `openAdblockSetupModal > updateNextDnsVisibility()` (`src/modules/adblock.js:L574-L576`) — Nota: S
- **O que faz e papel arquitetural:** Alterna a visibilidade do bloco de configuração do ID do NextDNS conforme o provedor em nuvem selecionado.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `providerSelect.value` e atualiza `nextdnsWrap.style.display`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L577` (listener `change`) e `L578` (inicialização).
- **Auditoria de engenharia:** Puro manipulação de `style.display`, sem vazamento nem risco.
- **Confronto com upstream:** API DOM padrão.

### `openAdblockSetupModal > updateVisibility()` (`src/modules/adblock.js:L607-L610`) — Nota: S
- **O que faz e papel arquitetural:** Mostra/oculta `localConfigWrap` e `cloudWrap` conforme o rádio escolhido (`localRadio` vs `cloudRadio`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `localRadio.checked` e `cloudRadio.checked`.
- **Chamadores reais e ordem:** `src/modules/adblock.js:L612-L614`, `L747`, `L776`.
- **Auditoria de engenharia:** Simples, seguro e defensivo (`if (localConfigWrap)`).
- **Confronto com upstream:** API DOM padrão.

### `openAdblockSetupModal > blacklistSyncBtn.click()` (`src/modules/adblock.js:L619-L644`) — Nota: A
- **O que faz e papel arquitetural:** Dispara sincronização remota da lista negra oficial de apostas/ameaças no backend e atualiza o textarea com a lista mesclada.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['adblock-blacklist-sync']` -> `equipe-dashboard-control:L316` -> `adblock.sh:L1600` (`adblock_sync_blacklist`). Confere.
- **Chamadores reais e ordem:** Botão `🔄 Sincronizar Bets & Ameaças` (`src/modules/adblock.js:L616-L645`).
- **Auditoria de engenharia:** Desabilita o botão durante a chamada, checa `r.code`, trata erro de JSON e reabilita no `.catch()`. Nota menor: o padrão de `blacklistSyncBtn` (`L619-L644`) e `whitelistSyncBtn` (`L676-L701`) é praticamente idêntico (pode ser fatorado), e `btn` continua sendo atualizado mesmo se o usuário fechar o modal no meio (inofensivo no DOM).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Fatorar `blacklistSyncBtn` e `whitelistSyncBtn` num helper local `makeSyncListBtn(cmd, label, textarea, field)`.
  - **Antes:** Dois handlers quase idênticos de ~25 linhas (`L619-L644` e `L676-L701`).
  - **Depois:** Um único helper parametrizado reduzindo duplicação interna.
  - **Impacto:** Manutenibilidade.

### `openAdblockSetupModal > whitelistSyncBtn.click()` (`src/modules/adblock.js:L676-L701`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza a lista branca oficial de serviços essenciais no backend e atualiza `whitelistTextarea`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['adblock-whitelist-sync']` -> `equipe-dashboard-control:L316` -> `adblock.sh:L1603` (`adblock_sync_whitelist`). Confere.
- **Chamadores reais e ordem:** Botão `🔄 Sincronizar Regras de Exceção` (`src/modules/adblock.js:L673-L702`).
- **Auditoria de engenharia:** Desabilita botão durante RPC, checa `r.code`, trata erro e atualiza `textarea.value` com segurança (sem XSS). Mesma duplicação estrutural com `blacklistSyncBtn`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Consolidar com `blacklistSyncBtn` no mesmo helper local.
  - **Antes:** Bloco duplicado em `L676-L701`.
  - **Depois:** Reutilizar helper parametrizado.
  - **Impacto:** Manutenibilidade.

### `openAdblockSetupModal > localCard.click()` (`src/modules/adblock.js:L735-L748`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o modo Local (AdGuard Home) ao clicar no bloco correspondente, ou notifica o motivo de bloqueio de hardware (RAM < 300 MB ou Flash livre < 15 MB) se `!isFull`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`; ignora cliques originados em `SELECT`, `INPUT` ou `label.ex-switch`.
- **Chamadores reais e ordem:** Container do cartão Motor Local (`src/modules/adblock.js:L732-L768`).
- **Auditoria de engenharia:** Boa prevenção de propagação indesejada em controles internos; feedback claro quando `!isFull`.
- **Confronto com upstream:** API DOM `Element.closest` (MDN).

### `openAdblockSetupModal > cloudCard.click()` (`src/modules/adblock.js:L772-L777`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o modo Nuvem (Anycast Brasil) ao clicar no bloco correspondente e atualiza a visibilidade das sub-opções.
- **Contrato / forma correta de chamar:** Handler `click(ev)`; ignora cliques em `SELECT`, `INPUT` e `label.ex-switch`.
- **Chamadores reais e ordem:** Container do cartão Proteção em Nuvem (`src/modules/adblock.js:L769-L792`).
- **Auditoria de engenharia:** Limpo e sem efeitos colaterais.
- **Confronto com upstream:** API DOM padrão.

### `openAdblockSetupModal > uninstallShortcutBtn.click()` (`src/modules/adblock.js:L803`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal de configuração e abre o modal de confirmação de desinstalação do AdGuard Home.
- **Contrato / forma correta de chamar:** Handler `click`; chama `closeModal()` seguido de `self.openAdguardUninstallModal(f)`.
- **Chamadores reais e ordem:** Botão `🗑️ Desinstalar AdGuard Home` no rodapé do modal (`src/modules/adblock.js:L800-L804`).
- **Auditoria de engenharia:** Encaminha para o modal com trava de 5s sem executar ação destrutiva direta.
- **Confronto com upstream:** Conforme `LuCI.ui.showModal`/`hideModal` (`ui.js:L3956-L3985`).

### `openAdblockSetupModal > saveBtn.click()` (`src/modules/adblock.js:L809-L840`) — Nota: D
- **O que faz e papel arquitetural:** Coleta todos os 13 parâmetros do formulário de bloqueador e dispara `adblock-enable` (primeira ativação) ou `adblock-configure` (já ativo), sincronizando o painel após confirmação.
- **Contrato / forma correta de chamar:** Handler `click(ev)`. RPC: `['adblock-enable'|'adblock-configure', mode, (mode==='local'?cacheMb:prov), prot, par, ss, prov, cCache, String(webPort), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept]` -> `equipe-dashboard-control:L316` -> `adblock.sh:L1586-L1591` -> `adblock_enable` (`adblock.sh:L1020-L1052`) ou `adblock_configure` (`adblock.sh:L821-L836`).
- **Chamadores reais e ordem:** Botão `Confirmar e Ativar` / `Salvar Alterações` (`src/modules/adblock.js:L807-L841`).
- **Auditoria de engenharia:** **DOIS DEFEITOS REAIS DE CONTRATO RPC (P0 + P1):**
  1. **Deslocamento de argumentos em `adblock-enable` modo `cloud` (`L6B-P0-01`):** Na `L828`, para `mode === 'cloud'` (e `active === false`), o JS envia `[ 'adblock-enable', 'cloud', prov, prot, par, ss, prov, cCache, ... ]`. Em `root/usr/lib/ark/modules/adblock.sh:L1024-L1036`, `adblock_enable` lê `$1=chosen_mode`, `$2=provider`, `$3=cache_mb`, `$4=protection`, `$5=parental`, `$6=safesearch` — e o adaptador de compatibilidade de `adblock.sh:L1039` (`if [ "$chosen_mode" = "local" ] && ...`) **só roda para `mode="local"`**! Assim, ao ativar pela 1ª vez no modo Nuvem: `cache_mb` recebe `prot` (`0`/`1`), `protection` recebe `par` (Parental!), **`parental` recebe `ss` (SafeSearch!)**, e `safesearch` recebe `prov` (`'adguard_dns'`). Em seguida `adblock.sh:L1257` repassa esses valores trocados para `adblock_configure cloud ...`, fazendo `parental_bool` (`adblock.sh:L953, L983`) decidir entre AdGuard DNS Família (`94.140.14.15`) e Padrão (`94.140.14.14`) com base em `SafeSearch` em vez de `Controle Parental`!
  2. **Impossibilidade de limpar blacklist/whitelist (`L6B-P1-02`):** Quando o usuário apaga todo o conteúdo de `blacklistTextarea` ou `whitelistTextarea`, `rawBlacklist`/`rawWhitelist` é `''`. Tanto `adblock_enable` (`adblock.sh:L1033, L1035`) quanto `adblock_configure` (`adblock.sh:L833, L835`) usam `${10:-__KEEP_EXISTING__}` e `${12:-__KEEP_EXISTING__}` (com dois-pontos `:-`), que substituem string vazia por `__KEEP_EXISTING__` — impedindo silenciosamente que o usuário remova todas as regras personalizadas pela UI.
  3. **Porta reservada sem validação client-side (`L820`):** `adblock.sh:L843` descarta silenciosamente portas `22/53/80/443/5335/5353` voltando para `3000`.
- **Confronto com upstream:** `LuCI.fs.exec` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-L276`, https://openwrt.github.io/luci/jsapi/luci/fs) transmite `params` posicionalmente como `argv[1..N]` para `ubus file.exec`.
- **Sugestão (`L6B-P0-01` e `L6B-P1-02`):** Alinhar a assinatura posicional de `adblock.js:L828` com `adblock_configure`/`adblock_enable` (enviando sempre `cacheMb` em `$3` no formato unificado ou ajustando `adblock.sh:L1039` para aceitar ambos os modos) e usar sentinela explícito (ex. `'__CLEAR__'`) ou `${10-__KEEP_EXISTING__}` sem dois-pontos no backend:
  - **Antes (`src/modules/adblock.js:L828`):**
    ```js
    const args = [cmd, mode, (mode === 'local' ? cacheMb : prov), prot, par, ss, prov, cCache, String(webPort), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept];
    ```
  - **Depois (em conjunto com `adblock_enable` aceitando o mesmo layout de `adblock_configure` para `local` e `cloud`, e `adblock.sh` usando `${10-__KEEP_EXISTING__}` / `${12-__KEEP_EXISTING__}`):**
    ```js
    const args = (cmd === 'adblock-enable' && mode === 'cloud')
        ? [cmd, mode, prov, cacheMb, prot, par, ss, cCache, String(webPort), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept]
        : [cmd, mode, cacheMb, prot, par, ss, prov, cCache, String(webPort), ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept];
    ```
  - **Impacto:** Corrige bug funcional P0 no Controle Parental em modo Nuvem e permite esvaziar listas negra/branca pela UI.

---

## 2. `src/modules/ezsetup.js`

**Funções encontradas: 25 | Funções auditadas: 25/25**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/ezsetup.js` (25 ocorrências: L3, L6, L9, L11, L12, L13, L15, L49, L50, L133, L142, L174, L227, L292, L331, L404, L450, L543, L606, L617, L669, L679, L712, L821, L838).

### `loadEzSetup()` (`src/modules/ezsetup.js:L3-L5`) — Nota: S
- **O que faz e papel arquitetural:** Busca o rascunho atual do assistente Ark - Setup via RPC `ez-setup-status` e faz parse seguro do JSON com fallback `{}`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna `Promise<Object>`. RPC: `['ez-setup-status']` -> `equipe-dashboard-control:L324` (`ez-setup-*`) -> `ezsetup.sh:L1411` (`ez_json`). Confere.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L10` (`showEzSetup`).
- **Auditoria de engenharia:** `try/catch` em `JSON.parse` e `.catch()` evitando rejeição não tratada. Sem riscos.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `ezField()` (`src/modules/ezsetup.js:L6-L8`) — Nota: S
- **O que faz e papel arquitetural:** Constrói um campo de formulário `<label class="ex-ez-field">` com rótulo, controle e texto/nó de dica opcional.
- **Contrato / forma correta de chamar:** `ezField(label, control, hint)` -> retorna `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L162-L171`, `L215-L224`, `L244-L246`, `L273-L288`, `L314-L318`, `L350-L351`, `L377-L381`, `L400-L402`, `L733-L786`.
- **Auditoria de engenharia:** Usa `E(..., [label])` e `[hint]` em arrays, seguro contra XSS (e aceita tanto string quanto DOM Node como `adminMatchAlert` em `L351`).
- **Confronto com upstream:** `LuCI.dom.append` (`luci.js:L1315-L1321`).

### `showEzSetup()` (`src/modules/ezsetup.js:L9-L820`) — Nota: C
- **O que faz e papel arquitetural:** Carrega o estado salvo do assistente Ark - Setup e abre modal completo de 8 seções (idioma/país, WAN1/WAN2, Wi-Fi unificado/separado, visitantes, senha root, DNS/IPv6/WPS, SQM CAKE e módulos opcionais).
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `Promise<void>`. Depende de `this.capabilities`, `this.countries`, `this.currentData`, `portLabel`, `kbpsToMbpsInput`, `mbpsToKbps`, `closeModal`.
- **Chamadores reais e ordem:** `src/modules/render.js:L564` (botão `Ark - Setup` no hero).
- **Auditoria de engenharia:**
  1. **Exposição de senha Wi-Fi em texto claro (`L6B-P1-03`):** Em `L265` (`placeholder: 'manter senha atual (' + saved.main_key + ')'`) e `L274` (`hint: 'Deixe em branco para manter a senha atual (' + saved.main_key + ') ou digite uma nova.'`), a senha do Wi-Fi `saved.main_key` é exibida **em texto plano visível na tela** logo abaixo do campo `type="password"`, anulando completamente o mascaramento do controle `passwordWithToggle`!
  2. **Código morto (`L6B-P2-02`):** `pollSetupModules` (`L669-L677`) nunca é chamada; `installModules` (`L695-L701`) duplica sua implementação inline.
  3. **Falta de guarda de erro no carregamento inicial (`L10`):** `loadEzSetup()` já captura erros retornando `{}`.
  4. **Segurança DOM/listeners:** Todos os `addEventListener` (`L23, L30, L186, L239, L255, L301, L321, L345-L346, L354, L384, L407`) são em elementos internos do modal; sem `innerHTML`, sem `alert/confirm/prompt`.
  5. **Defeitos nos sub-handlers:** Ver fichas de `collect`, `saveDraft`, `applySetup`, `reset` abaixo (`L6B-P0-02`, `L6B-P1-04`, `L6B-P2-03`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), MDN `<input type="password">` / segurança de credenciais na UI.
- **Sugestão (`L6B-P1-03`):** Remover `saved.main_key` do `placeholder` e do texto de dica em `L265` e `L274`:
  - **Antes (`L265, L274`):**
    ```js
    const mainKeyWrap = passwordWithToggle(saved.main_key || '', saved.main_key ? 'manter senha atual (' + saved.main_key + ')' : 'mínimo 8 caracteres');
    ...
    this.ezField('Senha do Wi-Fi', mainKeyWrap, saved.main_key ? 'Deixe em branco para manter a senha atual (' + saved.main_key + ') ou digite uma nova.' : 'Mínimo 8 caracteres.')
    ```
  - **Depois:**
    ```js
    const mainKeyWrap = passwordWithToggle(saved.main_key || '', saved.main_key ? 'manter senha atual' : 'mínimo 8 caracteres');
    ...
    this.ezField('Senha do Wi-Fi', mainKeyWrap, saved.main_key ? 'Deixe em branco para manter a senha atual ou clique em 👁️ para visualizar.' : 'Mínimo 8 caracteres.')
    ```
  - **Impacto:** Restaura confidencialidade visual da senha Wi-Fi contra shoulder-surfing e capturas de tela.

### `showEzSetup > input()` (`src/modules/ezsetup.js:L11`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica local de `<input>` com `type`, `value` e classe padrão `cbi-input-text`.
- **Contrato / forma correta de chamar:** `input(type, value, attrs)` -> `HTMLInputElement`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L56, L152-L159, L205-L212, L264-L269, L306-L310, L366-L369, L395-L397`.
- **Auditoria de engenharia:** Seguro; atribui atributos via `E('input', attrs)`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `showEzSetup > select()` (`src/modules/ezsetup.js:L12`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica local de `<select>` com lista `[value, label]` e seleção inicial.
- **Contrato / forma correta de chamar:** `select(value, items)` -> `HTMLSelectElement`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L55, L57, L147, L193-L200, L260, L361, L389, L410`.
- **Auditoria de engenharia:** Seguro; opções criadas com `[item[1]]` em array.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `showEzSetup > checkbox()` (`src/modules/ezsetup.js:L13`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica local de `<input type="checkbox">` com estado booleano inicial.
- **Contrato / forma correta de chamar:** `checkbox(value)` -> `HTMLInputElement`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L190, L305, L308, L326, L360, L416, L438`.
- **Auditoria de engenharia:** Define `.checked = !!value` corretamente sem bug de atributo HTML booleano.
- **Confronto com upstream:** Conforme patch de atributos booleanos em `src/core/header.js:L9-L26`.

### `showEzSetup > passwordWithToggle()` (`src/modules/ezsetup.js:L15-L53`) — Nota: S
- **O que faz e papel arquitetural:** Constrói wrapper `<div>` contendo campo de senha (`type="password"`) e botão `👁️` (`min-height: 40px`) que alterna visualização da senha.
- **Contrato / forma correta de chamar:** `passwordWithToggle(value, placeholder, onInput)` -> retorna `HTMLDivElement` enriquecido com `.getValue()`, `.setValue(v)` e `.input`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L153, L206, L265, L268, L270, L307, L327-L328`.
- **Auditoria de engenharia:** Touch target >= 40px (`44x40px`), `type="button"` evita submit acidental, listeners presos aos nós locais.
- **Confronto com upstream:** MDN `EventTarget.addEventListener` (https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener).

### `showEzSetup > wrap.getValue()` (`src/modules/ezsetup.js:L49`) — Nota: S
- **O que faz e papel arquitetural:** Getter que retorna o valor atual de `passInput.value`.
- **Contrato / forma correta de chamar:** `wrap.getValue()` -> `string`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L336-L337, L452-L453, L512, L517, L527, L534, L558, L570, L583, L597-L602`.
- **Auditoria de engenharia:** Simples e determinístico.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > wrap.setValue()` (`src/modules/ezsetup.js:L50`) — Nota: A
- **O que faz e papel arquitetural:** Setter que atualiza `passInput.value`.
- **Contrato / forma correta de chamar:** `wrap.setValue(v)`.
- **Chamadores reais e ordem:** Sem chamadores atuais dentro de `ezsetup.js` (método auxiliar utilitário do componente).
- **Auditoria de engenharia:** Inofensivo (1 linha).
- **Confronto com upstream:** API DOM padrão.
- **Sugestão:** Remover apenas se o componente não for reutilizado externamente (melhoria trivial).

### `showEzSetup > isValidIpv4()` (`src/modules/ezsetup.js:L133-L141`) — Nota: S
- **O que faz e papel arquitetural:** Valida estritamente endereço IPv4 decimal pontuado sem zeros à esquerda (`String(n) === parts[i]`).
- **Contrato / forma correta de chamar:** `isValidIpv4(ip)` -> `boolean`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L469, L485`.
- **Auditoria de engenharia:** Rejeita octetos inválidos, espaços extras e formatos octais (`010`). Nota: não é usado em `wan1Ip`/`wan2Ip` no modo estático (`L495-L506`), onde apenas se checa preenchimento não vazio (validação adicional feita no backend `ezsetup.sh:L1458`).
- **Confronto com upstream:** Alinhado a `valid_ipv4` do backend.

### `showEzSetup > isValidMac()` (`src/modules/ezsetup.js:L142-L144`) — Nota: S
- **O que faz e papel arquitetural:** Valida endereço MAC de 6 octetos hexadecimais separados por `:` ou `-`.
- **Contrato / forma correta de chamar:** `isValidMac(mac)` -> `boolean`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L474, L490`.
- **Auditoria de engenharia:** Regex exata; compatível com `valid_mac_anycase` em `ezsetup.sh:L1469`.
- **Confronto com upstream:** Formato IEEE 802 MAC-48 padrão.

### `showEzSetup > syncWan1Proto()` (`src/modules/ezsetup.js:L174-L185`) — Nota: S
- **O que faz e papel arquitetural:** Exibe os campos PPPoE ou IP Fixo conforme o protocolo selecionado para WAN1.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `wan1Proto.value`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L186-L187`.
- **Auditoria de engenharia:** Simples e consistente.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > syncWan2Proto()` (`src/modules/ezsetup.js:L227-L238`) — Nota: S
- **O que faz e papel arquitetural:** Exibe os campos PPPoE ou IP Fixo conforme o protocolo selecionado para WAN2.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `wan2Proto.value`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L239-L240`.
- **Auditoria de engenharia:** Simples e consistente.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > syncWifiMode()` (`src/modules/ezsetup.js:L292-L300`) — Nota: S
- **O que faz e papel arquitetural:** Alterna entre a caixa de Wi-Fi Unificado e a caixa de Wi-Fi Separado (2,4 GHz / 5 GHz).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `wifiMode.value`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L301-L302`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > checkAdminMatch()` (`src/modules/ezsetup.js:L331-L344`) — Nota: S
- **O que faz e papel arquitetural:** Verifica em tempo real se os campos de nova senha de administrador coincidem e exibe/oculta alerta.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna `boolean`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L345-L346, L356`.
- **Auditoria de engenharia:** Seguro e responsivo.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > syncDnsMode()` (`src/modules/ezsetup.js:L404-L406`) — Nota: S
- **O que faz e papel arquitetural:** Exibe os campos de DNS personalizado somente quando `dnsMode.value === 'custom'`.
- **Contrato / forma correta de chamar:** Sem argumentos.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L407-L408`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** API DOM padrão.

### `showEzSetup > validateForm()` (`src/modules/ezsetup.js:L450-L541`) — Nota: B
- **O que faz e papel arquitetural:** Valida senha admin, credenciais/IP/MAC de WAN1/WAN2, SSIDs e senhas Wi-Fi (mínimo 8 caracteres) antes de salvar ou aplicar o rascunho.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna `boolean`, emitindo `ui.addNotification` de aviso quando falha.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L607, L618`.
- **Auditoria de engenharia:** Falta validar formato IPv4 para `wan1Ip`/`wan1Mask`/`wan1Gw`/`wan2Ip`/`wan2Mask`/`wan2Gw` (apenas testa não vazio em `L496, L502`) e validar taxas negativas ou `0` em SQM (`sqmWanUp`/`sqmWanDown` exigem `100..100000000` kbps em `ezsetup.sh:L1495`, portanto `0` ou negativo quebra `ez-setup-save` no backend — ver `collect()`).
- **Confronto com upstream:** `LuCI.ui.addNotification` (`ui.js:L4091`).
- **Sugestão:** Validar `isValidIpv4` nos campos estáticos e rejeitar valores negativos ou `< 0.1` Mbps em SQM quando preenchidos.
  - **Antes (`L495-L500`):** Apenas `!wan1Ip.value.trim() || !wan1Mask.value.trim()`.
  - **Depois:** Adicionar `!isValidIpv4(wan1Ip.value) || !isValidIpv4(wan1Mask.value)` e checar `sqmWanDown`/`sqmWanUp` >= 0.1 quando informados.
  - **Impacto:** Feedback imediato sem round-trip falho ao roteador.

### `showEzSetup > collect()` (`src/modules/ezsetup.js:L543-L604`) — Nota: C
- **O que faz e papel arquitetural:** Serializa todos os campos do formulário como pares `chave=valor` para o comando RPC `ez-setup-save`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna `Array<string>` iniciando com `'ez-setup-save'`. Backend: `equipe-dashboard-control:L324` -> `ezsetup.sh:L1419-L1513`. Todas as 44+ chaves existem no `case "$key"` de `ezsetup.sh:L1426-L1508`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L608`.
- **Auditoria de engenharia:** **Defeito de serialização `null` (`L6B-P1-04`):** Em `L580-L581` e `L586-L589`, concatena `'guest_download_kbps=' + mbpsToKbps(guestDownload.value)` e `'sqm_wan_upload=' + mbpsToKbps(sqmWanUp.value)`. Segundo `src/core/formatters.js:L201-L206`, `mbpsToKbps` retorna `null` se o valor for negativo ou `NaN` — a coerção de string gera literal `'guest_download_kbps=null'` / `'sqm_wan_upload=null'`, rejeitado por `ezsetup.sh:L1451, L1495` (`exit 2`). Além disso, quando `sqmWanUp.value === '0'`, `mbpsToKbps('0')` retorna `'0'`, que também falha em `ezsetup.sh:L1495` (`valid_uint_range "$value" 100 100000000`, exigindo vazio ou `>= 100`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`) e contrato `ezsetup.sh:L1450-L1495`.
- **Sugestão (`L6B-P1-04`):** Tratar `null` e `'0'` antes de montar os pares:
  - **Antes (`L586-L589`):** `'sqm_wan_upload=' + mbpsToKbps(sqmWanUp.value)`
  - **Depois:**
    ```js
    const safeRate = function(val, allowZero) {
        const k = mbpsToKbps(val);
        if (k === null || k === '') return '';
        return (!allowZero && Number(k) === 0) ? '' : k;
    };
    // ...
    'guest_download_kbps=' + (safeRate(guestDownload.value, true) || '0'),
    'sqm_wan_upload=' + safeRate(sqmWanUp.value, false),
    ```
  - **Impacto:** Elimina falhas silenciosas de validação no `ez-setup-save`.

### `showEzSetup > saveDraft()` (`src/modules/ezsetup.js:L606-L615`) — Nota: D
- **O que faz e papel arquitetural:** Valida o formulário e persiste o rascunho no roteador via `ez-setup-save`.
- **Contrato / forma correta de chamar:** Sem argumentos; retorna `Promise`. RPC `ez-setup-save` + pares de `collect()`.
- **Chamadores reais e ordem:** `src/modules/ezsetup.js:L619` (`applySetup`), `L680` (`installModules`), `L814` (botão `Salvar rascunho`).
- **Auditoria de engenharia:** **BUG P0 (`L6B-P0-02`) — Engole exceção no `.catch()` fazendo `applySetup()` e `installModules()` prosseguirem aplicando configuração ANTIGA/OBSOLETA após erro ao salvar!** Em `L611-L614`, o bloco `.catch(function(e){ ... ui.addNotification(...); })` não relança o erro nem retorna `false` verificado pelos chamadores. Assim, quando `ez-setup-save` retorna `r.code !== 0` (ex.: DNS inválido, IP inválido ou erro de lock), `saveDraft()` resolve com `undefined` e `applySetup()` (`L619`) abre imediatamente o modal `"Aplicar Ark - Setup"`, permitindo que o usuário aplique no roteador o rascunho antigo anterior às edições feitas na tela! O mesmo ocorre em `installModules()` (`L680`).
- **Confronto com upstream:** Especificação Promise/MDN (`Promise.prototype.catch` retorna uma Promise resolvida caso o handler não lance exceção); `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P0-02`):** Retornar booleano (`true`/`false`) ou relançar o erro no `.catch()` e verificar o retorno em `applySetup` / `installModules`:
  - **Antes (`L606-L615`):**
    ```js
    const saveDraft = L.bind(function(){
        if(!validateForm()) return Promise.reject(new Error('Validação pendente'));
        return fs.exec('/usr/sbin/equipe-dashboard-control', collect()).then(function(r){
            if(r.code) throw new Error(r.stderr || 'Falha ao salvar o Ark - Setup');
            ui.addNotification(null, E('p', {}, ['Rascunho do Ark - Setup salvo com sucesso.']));
        }).catch(function(e){
            if(reloadAfterExpectedDisconnect(e, '...', 4200)) return;
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        });
    }, this);
    ```
  - **Depois:**
    ```js
    const saveDraft = L.bind(function(){
        if(!validateForm()) return Promise.resolve(false);
        return fs.exec('/usr/sbin/equipe-dashboard-control', collect()).then(function(r){
            if(r.code) throw new Error(r.stderr || 'Falha ao salvar o Ark - Setup');
            ui.addNotification(null, E('p', {}, ['Rascunho do Ark - Setup salvo com sucesso.']));
            return true;
        }).catch(function(e){
            if(reloadAfterExpectedDisconnect(e, '...', 4200)) return false;
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
            return false;
        });
    }, this);
    ```
    E em `applySetup` (`L619`) e `installModules` (`L680`): `return saveDraft().then(L.bind(function(savedOk){ if (!savedOk) return; ... }, this));`.
  - **Impacto:** Impede aplicação de configurações obsoletas/inconsistentes no roteador após erro de validação do backend.

### `showEzSetup > applySetup()` (`src/modules/ezsetup.js:L617-L667`) — Nota: B
- **O que faz e papel arquitetural:** Salva o rascunho e abre modal de confirmação (com trava de 2s) para executar `ez-setup-apply` no roteador.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['ez-setup-apply']` -> `equipe-dashboard-control:L324` -> `ezsetup.sh:L1514`. Confere.
- **Chamadores reais e ordem:** Botão `Salvar e aplicar` (`src/modules/ezsetup.js:L816`).
- **Auditoria de engenharia:** (1) Afetado por `L6B-P0-02` (não verifica sucesso de `saveDraft()`). (2) Em `L630-L639`, `window.setInterval` de 2s não é cancelado se o usuário clicar em `Cancelar` (`closeModal` em `L660`), continuando pelos 2s restantes (vazamento limitado a 2s, P2). (3) `L640-L658` protege contra duplo clique, checa `r.code` e trata desconexão esperada via `reloadAfterExpectedDisconnect`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), MDN `Window.setInterval` (https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval).
- **Sugestão:** Checar `savedOk` de `saveDraft()` e limpar `interval` no clique de `Cancelar`:
  - **Antes (`L660`):** `E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': closeModal }, ['Cancelar'])`
  - **Depois:** `E('button', { class: 'btn cbi-button cbi-button-neutral', 'click': function(ev){ window.clearInterval(interval); closeModal(ev); } }, ['Cancelar'])`
  - **Impacto:** Elimina timer residual de 2s ao cancelar e impede aplicação de rascunho falho.

### `showEzSetup > pollSetupModules()` (`src/modules/ezsetup.js:L669-L677`) — Nota: B
- **O que faz e papel arquitetural:** Wrapper previsto para abrir o modal de acompanhamento de instalação de módulos (`showPackageInstallProgressModal`).
- **Contrato / forma correta de chamar:** Sem argumentos; chama `this.showPackageInstallProgressModal` (`system.js`) com `ez-setup-install-{stage,log,status}` (todos verificados em `ezsetup.sh:L1845-L1853`).
- **Chamadores reais e ordem:** **Nenhum chamador** — código morto (`L6B-P2-02`); `installModules` (`L695-L701`) repete a chamada inline.
- **Auditoria de engenharia:** Duplicação desnecessária dentro da mesma função.
- **Confronto com upstream:** N/A (organização interna).
- **Sugestão (`L6B-P2-02`):** Chamar `pollSetupModules()` na `L695` em vez de repetir o literal de 7 linhas.
  - **Antes (`L695-L701`):** Chamada duplicada a `this.showPackageInstallProgressModal({ ... })`.
  - **Depois:** `pollSetupModules();`
  - **Impacto:** Remove código morto e centraliza os comandos de polling.

### `showEzSetup > installModules()` (`src/modules/ezsetup.js:L679-L710`) — Nota: B
- **O que faz e papel arquitetural:** Salva o rascunho, pede confirmação em modal e dispara `ez-setup-install-modules` em segundo plano abrindo o monitor de progresso.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['ez-setup-install-modules']` -> `equipe-dashboard-control:L324` -> `ezsetup.sh:L1795`. Confere.
- **Chamadores reais e ordem:** Botão `Instalar módulos selecionados` (`src/modules/ezsetup.js:L806`).
- **Auditoria de engenharia:** (1) Afetado por `L6B-P0-02` (`saveDraft()` falho ainda abre o modal de instalação). (2) Em `L686`, o botão `Confirmar instalação` não se desabilita durante o `fs.exec`, permitindo duplo clique antes de `showPackageInstallProgressModal` substituir o modal (parcialmente mitigado pelo mutex `fs.exec` em `formatters.js:L446` após 120ms).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Checar `savedOk` de `saveDraft()`, desabilitar o botão ao clicar e reutilizar `pollSetupModules()`.
  - **Antes (`L680`):** `return saveDraft().then(L.bind(function(){`
  - **Depois:** `return saveDraft().then(L.bind(function(savedOk){ if (!savedOk) return;`
  - **Impacto:** Impede instalar lista desatualizada de módulos.

### `showEzSetup > reset()` (`src/modules/ezsetup.js:L712-L720`) — Nota: B
- **O que faz e papel arquitetural:** Apaga a seção UCI `equipe_dashboard.setup` via `ez-setup-reset` e fecha o modal.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['ez-setup-reset']` -> `equipe-dashboard-control:L324` -> `ezsetup.sh:L1414`. Confere.
- **Chamadores reais e ordem:** Botão `Apagar rascunho` (`src/modules/ezsetup.js:L812`).
- **Auditoria de engenharia:** **Ação destrutiva sem confirmação (`L6B-P2-03`) e sem checagem de `r.code`:** Um único clique acidental ao lado de `Fechar` apaga todo o rascunho preenchido pelo usuário sem modal de confirmação, e a callback `.then(function(){ ... })` (`L713`) ignora `r.code` (sem verificar falha do backend).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`) resolve com `{ code }` diferente de zero em erros sem rejeitar.
- **Sugestão (`L6B-P2-03`):** Exigir confirmação via `ui.showModal` e validar `if (r && r.code) throw new Error(...)`:
  - **Antes (`L712-L716`):** `return fs.exec('/usr/sbin/equipe-dashboard-control', ['ez-setup-reset']).then(function(){`
  - **Depois:** Confirmar em modal e checar `if (r && r.code) throw new Error(r.stderr || 'Falha ao apagar rascunho');`.
  - **Impacto:** Previne perda acidental do rascunho e falso positivo em caso de falha do comando.

### `showArkCleanup()` (`src/modules/ezsetup.js:L821-L869`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `cleanup-status` (espaço em `/overlay` e lista de itens removíveis/protegidos) e abre modal de otimização "Modo ARK".
- **Contrato / forma correta de chamar:** Sem parâmetros; RPC `['cleanup-status']` -> `equipe-dashboard-control:L324` (`cleanup-*`) -> `ezsetup.sh:L2720` (`cleanup_status_json`). Confere.
- **Chamadores reais e ordem:** **Nenhum chamador ativo em `src/` nem em `root/www/`** (código órfão/legado, `L6B-P2-04`).
- **Auditoria de engenharia:** Construção DOM segura (`E()` com arrays), trata `r.code` e desconexões esperadas. Contudo está desconectada da UI atual e contém o bug de regex no handler `apply` (`L848`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `LuCI.ui.showModal` (`ui.js:L3956`).
- **Sugestão (`L6B-P2-04`):** Se o recurso foi descontinuado, remover o método órfão ou reconectá-lo ao menu de Sistema; manter sincronizado com a correção em `apply()` (`L6B-P1-05`).
  - **Antes (`src/modules/ezsetup.js:L821-L869`):**
    ```js
    showArkCleanup: function() { /* nunca invocado por nenhum botão/rota em src/ ou root/www/ */ }
    ```
  - **Depois:**
    ```js
    // Remover método órfão (assim como switchProfile em lifecycle.js:L150 e speedtest.js:L390-L446)
    // ou expor botão dedicado no painel Sistema -> Armazenamento.
    ```
  - **Impacto:** Reduz peso morto no bundle `overview.js` ou restaura funcionalidade acessível.

### `showArkCleanup > apply()` (`src/modules/ezsetup.js:L838-L854`) — Nota: C
- **O que faz e papel arquitetural:** Pede confirmação em modal com lista dos itens marcados e executa `cleanup-apply <chaves...>`, exibindo o caminho do backup criado em `/tmp` e recarregando a página.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['cleanup-apply', ...selected]` -> `equipe-dashboard-control:L324` -> `ezsetup.sh:L2723-L2726` (`shift; cleanup_apply_keys "$@"`). Confere.
- **Chamadores reais e ordem:** Botão `Aplicar selecionados` (`src/modules/ezsetup.js:L855, L865`).
- **Auditoria de engenharia:** **BUG DE REGEX DUPLAMENTE ESCAPADA (`L6B-P1-05`):** Na `L848`:
  ```js
  const m=String(res.stdout||'').match(/Backup:\\s*(\\S+)/);
  ```
  Em literal RegExp JavaScript `/.../`, `\\s` significa **barra invertida literal `\` seguida da letra `s`**, e `\\S` significa `\` seguida de `S`! Como `ezsetup.sh:L196` emite `echo "Backup: $backup"`, essa regex **nunca casa** (`m` é sempre `null`), descartando sempre o caminho real do arquivo de backup gerado! Além disso, o botão `Criar backup e remover` (`L844`) não se desabilita ao clicar.
- **Confronto com upstream:** MDN `RegExp` (https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp) — sequências `\s` e `\S` em literais `/.../` usam barra única; `\\` escapa a própria barra.
- **Sugestão (`L6B-P1-05`):**
  - **Antes (`L848`):** `const m=String(res.stdout||'').match(/Backup:\\s*(\\S+)/);`
  - **Depois:** `const m=String(res.stdout||'').match(/Backup:\s*(\S+)/);`
  - **Impacto:** Exibe corretamente ao usuário o caminho exato do backup `.tar.gz` criado antes da limpeza.

---

## 3. `src/modules/lifecycle.js`

**Funções encontradas: 27 | Funções auditadas: 27/27**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/lifecycle.js` (27 ocorrências: L4, L94, L100, L105, L120, L150, L193, L198, L209, L214, L219, L223, L231, L453, L464, L508, L589, L593, L607, L620, L637, L674, L977, L1006, L1039, L1047, L1137).

### `fetchCapabilities()` (`src/modules/lifecycle.js:L4-L93`) — Nota: C
- **O que faz e papel arquitetural:** Carrega o manifesto de recursos/versão/hardware (`features`) com cache em `window._arkCapabilities` e `sessionStorage['ark_caps']`, revalidação em segundo plano (SWR) e sincronização do dicionário i18n.
- **Contrato / forma correta de chamar:** `fetchCapabilities(forceRefresh)` -> `Promise<Object>`. RPC: `['features']` (`L34, L57`) -> `equipe-dashboard-control:L324` (`features`) -> `ezsetup.sh:L1854`.
- **Chamadores reais e ordem:** `lifecycle.js:L130, L205`, `render.js:L2252`, `speedify.js:L154`, `vpn.js:L692, L935`, `system.js` (`confirmFeatureChange`).
- **Auditoria de engenharia:**
  1. **Exposição de segredos em `sessionStorage` (`L6B-P1-06`):** `ezsetup.sh:L2100, L2108, L2111` inclui `resend_api_key` e `smtp_pass` da telemetria Starlink em texto claro dentro do JSON `features`. `lifecycle.js:L39, L64` serializa o objeto inteiro em `sessionStorage.setItem('ark_caps', JSON.stringify(c))` e `window._arkCapabilities` — expondo chaves de API e senhas SMTP no armazenamento acessível a scripts da origem.
  2. **`forceRefresh` não bypassa o cache de 20s do backend (`L6B-P1-07`):** Em `ezsetup.sh:L1856`, o backend só pula `/tmp/ark-features.cache` (TTL 20s) quando `"$2" != "force"` é falso (ou seja, precisa receber `['features', 'force']`). Na `L57`, `fetchCapabilities(true)` envia apenas `['features']` sem `'force'` — assim, após mutações que não apaguem `/tmp/ark-features.cache`, o hot-refresh lê estado obsoleto do cache de disco por até 20s!
  3. **Invalidação de versão e epoch:** Boa guarda de `_capabilityGeneration` e `window._arkTxState.epoch` (`L37-L38, L59`) evitando que respostas antigas sobrescrevam mutações recentes.
- **Confronto com upstream:** MDN `Window.sessionStorage` (https://developer.mozilla.org/en-US/docs/Web/API/Window/sessionStorage) adverte que dados em Web Storage são legíveis por qualquer script na mesma origem; `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-06`, `L6B-P1-07`):** Enviar `forceRefresh ? ['features', 'force'] : ['features']` na `L57` e remover campos secretos (`resend_api_key`, `smtp_pass`) antes de gravar `sessionStorage['ark_caps']` (e idealmente mascará-los no backend):
  - **Antes (`L57, L64`):**
    ```js
    return safe(fs.exec('/usr/sbin/equipe-dashboard-control',['features']),null, 15000).then(function(r){
        ...
        try { sessionStorage.setItem('ark_caps', JSON.stringify(c)); } catch(e){}
    ```
  - **Depois:**
    ```js
    const featArgs = forceRefresh ? ['features', 'force'] : ['features'];
    return safe(fs.exec('/usr/sbin/equipe-dashboard-control', featArgs), null, 15000).then(function(r){
        ...
        const safeCache = Object.assign({}, c, { features: Object.assign({}, c.features) });
        if (safeCache.features.starlink_telemetry) {
            safeCache.features.starlink_telemetry = Object.assign({}, safeCache.features.starlink_telemetry, { resend_api_key: '', smtp_pass: '' });
        }
        try { sessionStorage.setItem('ark_caps', JSON.stringify(safeCache)); } catch(e){}
    ```
  - **Impacto:** Garante leitura fresca após mutações e evita persistência de credenciais em `sessionStorage`.

### `feature()` (`src/modules/lifecycle.js:L94-L99`) — Nota: S
- **O que faz e papel arquitetural:** Consulta segura do metadado de uma feature em `this.capabilities.features` (com fallback para `window._arkCapabilities.features` e stub `{installed:false,active:false,hidden:false,installable:false}`).
- **Contrato / forma correta de chamar:** `feature(key)` -> `Object`.
- **Chamadores reais e ordem:** Chamada em praticamente todos os módulos (`adblock.js:L4`, `ezsetup.js:L430`, `lifecycle.js:L749`, `speedify.js:L96, L265`, `vpn.js:L37, L60, L75, L989`, `render.js:L115, L2201-L2204, L3054, L3153, L3229, L3420-L3456`).
- **Auditoria de engenharia:** Sem efeitos colaterais, sempre retorna objeto válido evitando `TypeError`.
- **Confronto com upstream:** N/A (helper puro JS).

### `themeColor()` (`src/modules/lifecycle.js:L100-L104`) — Nota: S
- **O que faz e papel arquitetural:** Resolve a primeira variável CSS válida (`CSS.supports('color', value)`) dentre uma lista de nomes em `:root` ou `body`, retornando `fallback` se nenhuma existir.
- **Contrato / forma correta de chamar:** `themeColor(names, fallback)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L112-L113`.
- **Auditoria de engenharia:** Valida com `CSS.supports('color', value)`.
- **Confronto com upstream:** API padrão CSSOM (`CSS.supports`, `getComputedStyle`).

### `applyAppearance()` (`src/modules/lifecycle.js:L105-L119`) — Nota: A
- **O que faz e papel arquitetural:** Aplica as variáveis CSS `--ex-primary` e `--ex-secondary` e atributos `data-ex-appearance`/`data-ex-profile` em `document.documentElement` conforme `this.capabilities.appearance`.
- **Contrato / forma correta de chamar:** Sem parâmetros; lê `this.capabilities.appearance`.
- **Chamadores reais e ordem:** `lifecycle.js:L43, L139`, `render.js:L6`.
- **Auditoria de engenharia:** No ramo `mode === 'custom'` (`L108-L110`), não valida `appearance.primary`/`secondary` via `CSS.supports('color', ...)` antes de `setProperty` (embora `style.setProperty` descarte sintaxe CSS inválida sem risco XSS).
- **Confronto com upstream:** API CSSOM `CSSStyleDeclaration.setProperty`.
- **Sugestão:** Validar `CSS.supports('color', appearance.primary)` no modo `custom` para cair no fallback padrão caso UCI contenha valor corrompido.
  - **Antes (`L109`):** `primary=appearance.primary||primary;`
  - **Depois:** `primary=(appearance.primary && CSS.supports('color', appearance.primary))?appearance.primary:primary;`
  - **Impacto:** Resiliência visual contra cores UCI inválidas.

### `triggerImmediateRefresh()` (`src/modules/lifecycle.js:L120-L149`) — Nota: A
- **O que faz e papel arquitetural:** Executa "Hot State Refresh" completo (`fetchCapabilities(true)` + `fetchData(false, false)`) invalidando timestamps de cache slow/fp/stations/survey e atualizando o DOM sem recarregar a página, abortando a aplicação se `window._arkTxState.epoch` mudar durante a busca.
- **Contrato / forma correta de chamar:** `triggerImmediateRefresh(message, type, hideModal, silentFailure)` -> `Promise<boolean>`.
- **Chamadores reais e ordem:** `formatters.js:L546`, `lifecycle.js:L185`, `render.js:L618, L670, L710`, `starlink.js:L63`, `vpn.js:L9, L27, L51, L67, L164, L183, L405, L726`, `speedtest.js:L445`, e módulos de rede/sistema/dispositivos.
- **Auditoria de engenharia:** Excelente uso de `reqEpoch` (`L129, L135`) contra corrida de estado obsoleto. Contudo depende de `fetchCapabilities(true)`, que sofre de `L6B-P1-07` (não envia `'force'` ao backend). Também chama `fetchData(false, false)` diretamente em vez de passar por `_inflightFetch`, podendo sobrepor-se brevemente a um poll em andamento (mitigado por `isPollingSuppressed()` e `reqEpoch`).
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982`), `LuCI.ui.addNotification` (`ui.js:L4091`).
- **Sugestão:** Beneficia-se automaticamente da correção `L6B-P1-07` em `fetchCapabilities(true)`.

### `switchProfile()` (`src/modules/lifecycle.js:L150-L192`) — Nota: B
- **O que faz e papel arquitetural:** Exibe modal de confirmação para alternar perfil operacional (`gamer` vs padrão) chamando `profile <targetMode>` e opcionalmente `sqm-toggle 1`.
- **Contrato / forma correta de chamar:** `switchProfile(targetMode)`. RPCs: `['profile', targetMode]` -> `equipe-dashboard-control:L324` (`profile`) -> `ezsetup.sh:L2351`; `['sqm-toggle', '1']` -> `equipe-dashboard-control:L300` (`sqm-*`) -> `sqm.sh:L2042`. Argumentos conferem.
- **Chamadores reais e ordem:** **Nenhum chamador ativo em `src/` nem `root/www/`** (código legado/órfão substituído por `setGamerSqmState`, `L6B-P2-04`).
- **Auditoria de engenharia:** O botão de confirmação (`L171`) não se desabilita durante o encadeamento `profile` -> `sqm-toggle` e não trata desconexão esperada (`reloadAfterExpectedDisconnect`) caso a troca de perfil reinicie `rpcd` (como ocorre em `ezsetup.sh:L2364`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `LuCI.ui.showModal` (`ui.js:L3956`).
- **Sugestão:** Remover se descontinuado (evitando 43 linhas mortas no bundle) ou desabilitar o botão de confirmação e tratar `reloadAfterExpectedDisconnect`.
  - **Antes (`L171-L189`):** Handler sem `btn.disabled = true` nem `reloadAfterExpectedDisconnect`.
  - **Depois:** Remover método órfão ou adicionar proteção de clique + `reloadAfterExpectedDisconnect`.
  - **Impacto:** Reduz tamanho do bundle `overview.js` e evita manutenção de caminho morto.

### `applyBrand()` (`src/modules/lifecycle.js:L193-L196`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `document.title` e o nó de texto do link de menu do LuCI apontando para `/admin/equipe-dashboard` preservando espaços/ícone PUA.
- **Contrato / forma correta de chamar:** `applyBrand(title)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L6`.
- **Auditoria de engenharia:** Manipula `node.nodeValue` (seguro contra XSS) e envolve com `setTimeout(..., 0)` para aguardar renderização do menu lateral.
- **Confronto com upstream:** API DOM `Node.nodeValue`.

### `load()` (`src/modules/lifecycle.js:L198-L208`) — Nota: A
- **O que faz e papel arquitetural:** Ponto de entrada do ciclo de vida `LuCI.view.load()`: instala o coordenador transacional (`installArkTransactionCoordinator`) e carrega em paralelo `system.board`, placeholder de países, `fetchCapabilities()` e `fetchData(true)`.
- **Contrato / forma correta de chamar:** Invocado automaticamente pelo runtime `LuCI.view.__init__()` (`luci.js:L1889`). Retorna `Promise<Array>` entregue como `loaded` a `render(loaded)`.
- **Chamadores reais e ordem:** Framework LuCI `View.__init__` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/luci.js:L1886-L1931`).
- **Auditoria de engenharia:** Limpo e rápido; nota menor: `loaded[1]` é `Promise.resolve({ results: [] })` (stub vazio para `this.countries`, que nunca é populado no boot — `ezsetup.js:L125` itera `this.countries || []` sempre vazio, dependendo da lista estática `preferredCountries`).
- **Confronto com upstream:** `LuCI.view.load` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/luci.js:L1931`, https://openwrt.github.io/luci/jsapi/luci/view).
- **Sugestão:** Documentar o slot `loaded[1]` ou remover o slot stub em refatoração futura.

### `_isDevicesPanelVisible()` (`src/modules/lifecycle.js:L209-L213`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se `#ex-devices-section` existe e não está oculto pela classe `ark-v2-panel-hidden`.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `boolean`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L237`.
- **Auditoria de engenharia:** Defensivo contra ambiente sem `document`. (Obs.: sua eficácia é anulada na prática por `devicesExpanded()` — ver `L6B-P1-08`).
- **Confronto com upstream:** API DOM padrão.

### `_isWifiPanelVisible()` (`src/modules/lifecycle.js:L214-L218`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se a seção de canais/clientes Wi-Fi está visível no layout V2.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `boolean`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L238`.
- **Auditoria de engenharia:** Defensivo e direto.
- **Confronto com upstream:** API DOM padrão.

### `_getIdleMs()` (`src/modules/lifecycle.js:L219-L222`) — Nota: S
- **O que faz e papel arquitetural:** Retorna milissegundos decorridos desde `_lastUserActivityAt` para degradar frequência de polling em inatividade.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `number >= 0`.
- **Chamadores reais e ordem:** `lifecycle.js:L242, L608, L623`, `render.js:L2220`.
- **Auditoria de engenharia:** Seguro contra relógio regressivo (`Math.max(0, ...)`).
- **Confronto com upstream:** JS padrão (`Date.now()`).

### `_stopLifecycleTimers()` (`src/modules/lifecycle.js:L223-L230`) — Nota: A
- **O que faz e papel arquitetural:** Interrompe `refreshTimer`, `clockTimer` e aborta `_lifecycleAbort` (`AbortController`) liberando listeners globais de atividade do usuário.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `lifecycle.js:L640, L646, L1009`, `render.js:L574, L2976`.
- **Auditoria de engenharia:** Boa higiene de recursos; porém não invoca `this.stopStarlinkAlignment()` caso o modo "Ajuste ao vivo (1s)" da Starlink esteja rodando ao sair da view (deixando o timer de 1s ativo até o timeout de 5 min ou erro).
- **Confronto com upstream:** MDN `AbortController` (https://developer.mozilla.org/en-US/docs/Web/API/AbortController).
- **Sugestão:** Chamar `if (typeof this.stopStarlinkAlignment === 'function') this.stopStarlinkAlignment();` dentro de `_stopLifecycleTimers()`.
  - **Antes (`L223-L230`):** Limpa apenas `refreshTimer`, `clockTimer` e `_lifecycleAbort`.
  - **Depois:** Incluir `if (typeof this.stopStarlinkAlignment === 'function') this.stopStarlinkAlignment();`.
  - **Impacto:** Evita forks de 1s do alinhamento Starlink após desmontagem da view.

### `fetchData()` (`src/modules/lifecycle.js:L231-L452`) — Nota: C
- **O que faz e papel arquitetural:** Coleta toda a telemetria do painel combinando chamadas ubus (`rpc.declare`), leituras `fs.read` e execuções `fs.exec`, com estratificação entre ciclo rápido (`fastPollOnly`) e ciclo lento (`needSlow` 15s, `needFp` 30s, `needSurvey` 30s).
- **Contrato / forma correta de chamar:** `fetchData(isInitial, fastPollOnly)` -> `Promise<Object>`. RPCs `equipe-dashboard-control` verificadas:
  - `['mwan-status-fast']` (`L249`) -> `network.sh:L521` (OK, TTL 3s no dispatcher `L200`)
  - `['lan-status']` (`L277`) -> `network.sh:L1189` (OK, TTL 30s)
  - `['system-perf-status']` (`L279`) -> `system.sh:L2000` (OK, TTL 30s)
  - `['system-hardware-info']` (`L288`) -> `system.sh:L2206` (OK, TTL 30s + patch CPU `/proc/stat`)
  - `['device-fingerprints']` (`L290`) -> `devices.sh:L1724` (OK, TTL 120s)
  - `['device-stations']` (`L291`) -> `devices.sh:L2315` (OK, TTL 10s)
  - `['doctor-status']` (`L414`) -> `doctor.sh:L3068` (OK)
  - Externos (com ACL em `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`): `/usr/libexec/nlbwmon-action` (`L259`), `/bin/ping` (`L340, L433`, usa `-c 1 -W 2` inteiros conforme AL-ARK-001).
- **Chamadores reais e ordem:** `lifecycle.js:L132, L206, L459`.
- **Auditoria de engenharia:**
  1. **Polling agressivo com forks de shell a cada 2–3s no roteador (`L6B-P1-08`):** Em hardware não-econômico, `render.js:L2145` inicializa `#ex-device-details` com `open: true`, fazendo `this.devicesExpanded()` retornar **`true` permanentemente mesmo na aba Cockpit/WAN/Wi-Fi**! Com isso: (a) `adaptiveRefreshSeconds()` cai para **2 segundos** em todas as abas; (b) `devicesOpen` (`L237`) fica sempre `true`, disparando em **TODO tick de 2s**: `fs.exec('equipe-dashboard-control', ['system-hardware-info'])` (`L288`, fork `/bin/sh + date + awk + sed`), `fs.exec('/usr/libexec/nlbwmon-action', ...)` (`L259`), `fs.exec('equipe-dashboard-control', ['device-stations'])` (`L291`), `fs.exec('/bin/ping', ...)` para cada WAN (`L340`, 1–2 forks), e `fs.exec('equipe-dashboard-control', ['mwan-status-fast'])` quando >1 WAN (`L249`). São **4 a 6 forks de processo por ciclo de 2s (120–180 forks/min)** mesmo quando o usuário não está olhando a aba Dispositivos! Além disso, a telemetria de CPU/RAM (`system-hardware-info`) podia ser lida diretamente via `fs.read('/proc/stat')` (já na ACL `rpcd`!) sem fork de shell a cada 2s.
  2. **`mwanPromise` no boot inicial (`L246-L248`):** No primeiro `fetchData(true)`, `this.currentData` é `null`, então `activeWansCount` assume fallback `2`, forçando `mwan-status-fast` mesmo em roteadores Single-WAN.
  3. **Segurança ACL:** Todas as leituras `fs.read` (`/sys/class/thermal/thermal_zone0/temp`, `/tmp/equipe-traffic-history.csv`, `/tmp/equipe-wan-daily.csv`, `/proc/net/arp`, `/tmp/ark-doctor-last.json`) e binários `fs.exec` constam em `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`, ubus `file.exec` faz `fork`+`execve` no `rpcd` a cada chamada), `LuCI.fs.read` (`fs.js`, sem fork de shell).
- **Sugestão (`L6B-P1-08`):** (a) Corrigir `devicesExpanded()` para exigir `_isDevicesPanelVisible()` (ver ficha `devicesExpanded`); (b) elevar intervalo de `system-hardware-info` para `needSlow` (15s) ou calcular `usage_pct` direto via `fs.read('/proc/stat')` no cliente (zero forks); (c) limitar `device-stations` e `nlbwmon-action` ao TTL mínimo de 10s mesmo com painel aberto, e `ping` a cada 5–10s:
  - **Antes (`L237, L240, L288`):**
    ```js
    const devicesOpen = !!(this.devicesExpanded() || this._isDevicesPanelVisible());
    const needStations = forceFull || devicesOpen || !this._lastStationsSyncAt || ((nowMs - this._lastStationsSyncAt) >= 15000);
    ...
    safe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-hardware-info' ]), {}),
    ```
  - **Depois:**
    ```js
    const devicesOpen = !!(this._isDevicesPanelVisible() && this.devicesExpanded());
    const needStations = forceFull || !this._lastStationsSyncAt || ((nowMs - this._lastStationsSyncAt) >= (devicesOpen ? 10000 : 30000));
    ...
    needSlow ? safe(fs.exec('/usr/sbin/equipe-dashboard-control', [ 'system-hardware-info' ]), {}) : Promise.resolve(slowRaw.hwInfo || {}),
    ```
  - **Impacto:** Reduz em ~65–80% os forks de shell no roteador durante operação normal do painel (menor carga de CPU e latência de GUI em CPUs embarcadas).

### `fetchDataTimed()` (`src/modules/lifecycle.js:L453-L463`) — Nota: A
- **O que faz e papel arquitetural:** Deduplica chamadas concorrentes (`this._inflightFetch`) e impõe timeout (padrão 9s) sobre `fetchData(false, !!fastPollOnly)`.
- **Contrato / forma correta de chamar:** `fetchDataTimed(timeoutMs, fastPollOnly)` -> `Promise<Object>`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L662`.
- **Auditoria de engenharia:** Previne empilhamento de requisições de polling (`single-flight`). Nota menor: se o timeout de 9s expirar enquanto uma `fetchData` ainda está pendente e a próxima chamada criar outra `_inflightFetch`, a primeira não é cancelada (mas `done=true` evita dupla resolução da mesma promessa).
- **Confronto com upstream:** Padrão Promise + `window.setTimeout`.

### `calculateRates()` (`src/modules/lifecycle.js:L464-L507`) — Nota: S
- **O que faz e papel arquitetural:** Calcula taxa instantânea agregada de download/upload (bps) somando `rx_bytes`/`tx_bytes` das WANs ativas (ou do uplink em modo AP) entre duas amostras consecutivas (`<= 30s`).
- **Contrato / forma correta de chamar:** `calculateRates(data)` -> `{ down, up, rx, tx }`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L675`.
- **Auditoria de engenharia:** Protegida contra troca de topologia (`ifaceKey`), wrap/reset de contadores (`rx >= this.previous.rx`), salto temporal >30s e divisão por zero (`e > 0`).
- **Confronto com upstream:** Consome `statistics.rx_bytes`/`tx_bytes` de `ubus network.device status`.

### `deviceRates()` (`src/modules/lifecycle.js:L508-L588`) — Nota: S
- **O que faz e papel arquitetural:** Calcula taxas instantâneas suavizadas (EWMA) e totais acumulados por MAC combinando associações Wi-Fi (`iwinfo`) e `nlbwmon`, com poda defensiva de MACs inativos para prevenir vazamento de memória.
- **Contrato / forma correta de chamar:** `deviceRates(data)` -> `Object<mac, { rx, tx, totalRx, totalTx }>`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L675`.
- **Auditoria de engenharia:** Sem vazamento de memória (poda `deviceRatesSmoothed` e `wifiPrevious` em `L577-L586`, atendendo ARK-19), inversão correta AP TX -> client RX (`L530-L531`).
- **Confronto com upstream:** Semântica `iwinfo assoclist` (`tx.bytes` do AP = recebido pelo cliente).

### `devicesExpanded()` (`src/modules/lifecycle.js:L589-L592`) — Nota: C
- **O que faz e papel arquitetural:** Indica se a lista de dispositivos está aberta para acelerar polling e buscar estatísticas detalhadas.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `boolean`.
- **Chamadores reais e ordem:** `lifecycle.js:L237, L614, L624`.
- **Auditoria de engenharia:** **Defeito acoplado a `render.js:L2145` (`L6B-P1-08`):** Verifica apenas `details && details.open` sem considerar se a seção `#ex-devices-section` está oculta (`ark-v2-panel-hidden`) no layout V2. Como `render.js:L2145` cria `#ex-device-details` com `open: true`, `devicesExpanded()` retorna `true` na aba Cockpit, WAN, Wi-Fi e todas as outras, mantendo o polling em 2s e disparando `nlbwmon-action` + `device-stations` continuamente!
- **Confronto com upstream:** HTML `<details open>` mantém `details.open === true` mesmo quando ancestral possui `display: none`.
- **Sugestão (`L6B-P1-08`):**
  - **Antes (`L589-L592`):**
    ```js
    devicesExpanded: function() {
        const details=document.getElementById('ex-device-details');
        return !!(details&&details.open);
    },
    ```
  - **Depois:**
    ```js
    devicesExpanded: function() {
        const details = document.getElementById('ex-device-details');
        return !!(details && details.open && this._isDevicesPanelVisible());
    },
    ```
  - **Impacto:** Restaura o polling econômico de 3s fora da aba Dispositivos e elimina forks inúteis de `nlbwmon-action`/`device-stations`.

### `isEconomicHardware()` (`src/modules/lifecycle.js:L593-L606`) — Nota: S
- **O que faz e papel arquitetural:** Classifica roteadores modestos (single-core, MIPS, < 1 GHz ou RAM <= 140 MB) para reduzir agressividade de polling e pular `iwinfo survey`.
- **Contrato / forma correta de chamar:** `isEconomicHardware(data)` -> `boolean`.
- **Chamadores reais e ordem:** `lifecycle.js:L241, L611, L621`, `render.js:L1385`.
- **Auditoria de engenharia:** Critérios claros e defensivos contra campos ausentes.
- **Confronto com upstream:** Consome `system.info` (`memory.total` em bytes).

### `adaptiveRefreshSeconds()` (`src/modules/lifecycle.js:L607-L619`) — Nota: A
- **O que faz e papel arquitetural:** Determina o intervalo de polling (2s, 3s, 5s, 10s ou 30s) conforme tempo de inatividade, classe do hardware, expansão da tabela de dispositivos e RAM livre.
- **Contrato / forma correta de chamar:** `adaptiveRefreshSeconds(data)` -> `number` (segundos).
- **Chamadores reais e ordem:** `lifecycle.js:L622, L643`.
- **Auditoria de engenharia:** Boa escala progressiva de inatividade (180s -> 10s, 900s -> 30s). Redundância menor nas `L616-L617`: ambas as faixas (`total >= 224 MiB` e `total >= 96 MiB`) retornam `2` (a primeira linha é subconjunto da segunda).
- **Confronto com upstream:** N/A (política interna do SPA).
- **Sugestão:** Consolidar ou diferenciar as duas faixas (`2` vs `3`s em 96–224 MiB para poupar CPU em roteadores de 128 MB RAM).
  - **Antes (`L616-L617`):** Ambas retornam `2`.
  - **Depois:** Retornar `2` apenas para `>= 224 MiB` e `3` para `96–224 MiB`.
  - **Impacto:** Reduz carga de polling em roteadores de 128 MB RAM.

### `updateRefreshSummary()` (`src/modules/lifecycle.js:L620-L636`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza o texto `#ex-refresh-summary` no topo do painel informando o intervalo de atualização e modo atual (vigília/repouso/econômico/turbo).
- **Contrato / forma correta de chamar:** `updateRefreshSummary(data)`.
- **Chamadores reais e ordem:** `lifecycle.js:L675`, `render.js:L2186, L2223, L2234`.
- **Auditoria de engenharia:** Usa `text()` (`textContent`, sem XSS). Pequena lacuna i18n: `' • modo vigília'` e `' • modo repouso'` (`L627, L629`) não têm regex correspondente em `formatters.js:L50, L86` (que só traduz `'• modo econômico'` e `'• modo turbo'`).
- **Confronto com upstream:** N/A (i18n interno `formatters.js`).
- **Sugestão:** Adicionar `'• modo vigília'` e `'• modo repouso'` nos dicionários/fallbacks de tradução.
  - **Antes / Depois:** Envolver ou registrar as duas strings em `formatters.js`/`po/*.po`.
  - **Impacto:** Consistência de tradução EN/ES.

### `scheduleAdaptiveRefresh()` (`src/modules/lifecycle.js:L637-L672`) — Nota: A
- **O que faz e papel arquitetural:** Agenda a próxima execução de polling com `window.setTimeout` (encadeamento serializado em vez de `setInterval` fixo), pausando quando a aba está oculta (`document.hidden`), durante mutações (`isPollingSuppressed()`) ou fora da rota, e parando timers se `dashboardRoot` for desconectado.
- **Contrato / forma correta de chamar:** `scheduleAdaptiveRefresh(delay)`.
- **Chamadores reais e ordem:** `lifecycle.js:L657, L665, L669, L670`, `render.js:L2187, L2224, L2234, L2245, L2264`.
- **Auditoria de engenharia:** Arquitetura de polling superior a `setInterval` (não empilha chamadas e respeita `document.hidden` e `pollEpoch`). Detalhe menor em `L649-L651`: se `location.pathname` mudar fora do dashboard, retorna sem chamar `this._stopLifecycleTimers()`, deixando `clockTimer` rodar até a próxima verificação de `updateClockAndDate` (que verifica `document.body.contains`). Também não usa `LuCI.poll.add/remove` (opção válida para polling adaptativo variável, pois `LuCI.poll` só suporta intervalos inteiros fixos — `luci.js:L1030-L1050`).
- **Confronto com upstream:** `LuCI.poll` (`openwrt-24.10`, `luci.js:L1004-L1170`, https://openwrt.github.io/luci/jsapi/luci/poll) não altera intervalo dinamicamente sem `remove`+`add`.
- **Sugestão:** Chamar `this._stopLifecycleTimers()` na `L650` antes do `return`.
  - **Antes (`L649-L651`):** `if (...) { return; }`
  - **Depois:** `if (...) { this._stopLifecycleTimers(); return; }`
  - **Impacto:** Garante liberação imediata de `clockTimer` e listeners ao navegar.

### `update()` (`src/modules/lifecycle.js:L674-L1005`) — Nota: C
- **O que faz e papel arquitetural:** Orquestra a atualização completa do DOM do painel a partir do snapshot `data` (taxas, WANs, LANs, AP uplink, Speedify, LAN/DHCP/IPv6/IGMP, contagem de clientes, saúde CPU/temp/RAM/flash, controles SQM, visibilidade Starlink, Ark Doctor, Wi-Fi, Multi-WAN, histórico, dispositivos, relógio, V2 Cockpit e Netwatch).
- **Contrato / forma correta de chamar:** `update(data)`.
- **Chamadores reais e ordem:** `lifecycle.js:L44, L140, L445, L668`, `render.js:L2257, L2264, L2266`, `vpn.js:L694, L937`.
- **Auditoria de engenharia:** **TRÊS BUGS REAIS ENCONTRADOS NO CÓDIGO:**
  1. **Bug P1 — Propriedade inexistente `data.systemInfo` em modo AP (`L6B-P1-09`):** Em `L730`: `const uptimeSec = (data.systemInfo && data.systemInfo.uptime) || 0;`. `fetchData()` (`L393`) armazena `callSystemInfo()` na chave **`data.system`** (usada corretamente em `L874` e `L883`), nunca em `data.systemInfo`! Em modo Ponto de Acesso/Satélite, `#ex-ap-uplink-uptime` exibe permanentemente **`0m`**.
  2. **Bug P1 — Ausência de `.values` ao ler `data.equipeDashboardConfig` (`L6B-P1-10`):** Em `L912`, `L914` e `L917`, lê `data.equipeDashboardConfig.settings.*` e `data.equipeDashboardConfig.ipv6.mode` **sem `.values`**, diferente de `L779` (`data.equipeDashboardConfig.values.ipv6.mode`). Como `callUciGet('equipe_dashboard')` retorna `{ values: { settings: {...}, ipv6: {...} } }`, as três expressões são **sempre `undefined`**, fazendo `#ex-qos-clat-warning` (`L918`) nunca aparecer no modo IPv6 464XLAT e ignorando overrides `sqm_gaming_ports=0` / `sqm_packet_steering=0` em `equipe_dashboard`! (Bug idêntico também em `render.js:L1027, L1030, L1031`.)
  3. **Bug P2 — Texto contraditório `"SEM INTERNET ATIVA"` quando offline (`L6B-P2-05`):** Em `L746-L747`, quando `activeWanLabels` está vazio, `active = 'SEM INTERNET'` e `setPill('ex-global-status', 'offline', active + ' ATIVA')` renderiza **`"SEM INTERNET ATIVA"`**!
  4. **Segurança:** Todas as atualizações de DOM usam `text()`, `setPill()` (`textContent`) e `replaceChildren(E(...))` com arrays — zero XSS.
- **Confronto com upstream:** `uci.get` via `LuCI.rpc` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/rpc.js`, https://openwrt.github.io/luci/jsapi/luci/rpc) encapsula seções UCI sob `.values`; `system.info` retorna `{ uptime, memory, load }`.
- **Sugestão (`L6B-P1-09`, `L6B-P1-10`, `L6B-P2-05`):**
  - **Antes (`L730`, `L747`, `L912-L917`):**
    ```js
    const uptimeSec = (data.systemInfo && data.systemInfo.uptime) || 0;
    ...
    setPill('ex-global-status',active==='SEM INTERNET'?'offline':'online',active+' ATIVA');
    ...
    const isGamingPorts = ... && !((data.equipeDashboardConfig && data.equipeDashboardConfig.settings && data.equipeDashboardConfig.settings.sqm_gaming_ports==='0'));
    const curIpv6Mode = (data.equipeDashboardConfig && data.equipeDashboardConfig.ipv6 && data.equipeDashboardConfig.ipv6.mode) || '';
    ```
  - **Depois:**
    ```js
    const uptimeSec = (data.system && data.system.uptime) || 0;
    ...
    setPill('ex-global-status', activeWanLabels.length ? 'online' : 'offline', activeWanLabels.length ? (active + ' ATIVA') : 'SEM INTERNET');
    ...
    const eqCfg = values(data.equipeDashboardConfig);
    const isGamingPorts = ... && !(eqCfg.settings && eqCfg.settings.sqm_gaming_ports === '0');
    const isPacketSteering = ... && !(eqCfg.settings && eqCfg.settings.sqm_packet_steering === '0');
    const curIpv6Mode = (eqCfg.ipv6 && eqCfg.ipv6.mode) || '';
    ```
  - **Impacto:** Corrige uptime zerado em modo AP, restaura alerta de conflito SQM+464XLAT e switches persistidos em `equipe_dashboard`, e corrige badge offline.

### `update > fmtLimit()` (`src/modules/lifecycle.js:L977`) — Nota: S
- **O que faz e papel arquitetural:** Formata taxa em kbps para `'X.X Mbps'` ou `'Ilimitado'` quando `<= 0`.
- **Contrato / forma correta de chamar:** `fmtLimit(v)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L981-L982`.
- **Auditoria de engenharia:** Trata valores não numéricos (`Number(v) || 0`).
- **Confronto com upstream:** JS puro.

### `updateClockAndDate()` (`src/modules/lifecycle.js:L1006-L1038`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza `#ex-clock` e `#ex-date` a cada segundo com hora e data formatadas pelo locale ativo, encerrando o timer se os elementos ou `dashboardRoot` não existirem mais.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `lifecycle.js:L1002, L1044, L1045`, `render.js:L2242`.
- **Auditoria de engenharia:** Boa limpeza automática (`_stopLifecycleTimers()` em `L1009` e `clearInterval` em `L1016`) e pausa em `document.hidden`. Observação funcional: exibe `new Date()` (relógio do navegador do cliente), não `data.system.localtime` (relógio NTP do roteador), embora o tooltip do relógio (`render.js:L564`) diga `"Ajustar relógio e fuso horário do roteador"`.
- **Confronto com upstream:** MDN `Date.prototype.toLocaleDateString` / `toLocaleTimeString`.
- **Sugestão:** Se o objetivo for exibir o relógio do roteador, calcular offset `(data.system.localtime * 1000 - data.timestamp)` em vez de usar apenas `new Date()`.
  - **Antes (`L1021`):** `const now = new Date();`
  - **Depois:** Aplicar offset opcional do relógio do roteador quando disponível.
  - **Impacto:** Evita divergência visual quando o roteador perde NTP ou está em fuso horário diferente do cliente.

### `startClockTicker()` (`src/modules/lifecycle.js:L1039-L1046`) — Nota: S
- **O que faz e papel arquitetural:** Reinicia de forma idempotente o `setInterval` de 1s (`this.clockTimer`) que chama `updateClockAndDate()`.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `src/modules/render.js:L2269`.
- **Auditoria de engenharia:** Sempre limpa timer anterior antes de criar novo, evitando duplicação.
- **Confronto com upstream:** MDN `Window.setInterval` (https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval).

### `updateDoctorStatus()` (`src/modules/lifecycle.js:L1047-L1147`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza a pílula `#ex-doctor-pill`, o título `#ex-v2-doc-title` e o banner fixo `#ex-doctor-banner` com o último resultado do Ark Doctor, respeitando descarte salvo em `localStorage`.
- **Contrato / forma correta de chamar:** `updateDoctorStatus(doc)` onde `doc` é o JSON de `/tmp/ark-doctor-last.json` / `doctor-status`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L419, L1000`.
- **Auditoria de engenharia:** Uso seguro de `textContent` e `banner.replaceChildren(E(...))` com arrays (zero XSS). Ponto menor: `L1117-L1143` chama `banner.replaceChildren(...)` a **cada ciclo de polling de 2–3s** enquanto houver avisos/erros não dispensados, mesmo quando `doc.timestamp` não mudou, recriando os botões do banner e podendo interromper cliques/foco durante o poll.
- **Confronto com upstream:** API DOM `Element.replaceChildren`.
- **Sugestão:** Guardar `this._lastDoctorBannerSig = [doc.timestamp, derivedErrors, derivedWarnings].join(':')` e pular `banner.replaceChildren` se não mudou.
  - **Antes (`L1103`):** Reconstrói `banner` a todo tick de `update()`.
  - **Depois:** Retornar cedo se a assinatura do banner estiver inalterada e `banner.childElementCount > 0`.
  - **Impacto:** Elimina churn DOM e perda de foco nos botões do banner Ark Doctor.

### `updateDoctorStatus > btnOcultar.click()` (`src/modules/lifecycle.js:L1137-L1140`) — Nota: A
- **O que faz e papel arquitetural:** Oculta o banner do Ark Doctor até que uma nova auditoria produza timestamp superior ao salvo em `localStorage['ark_doctor_banner_dismissed_ts']`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `✕ Ocultar` em `#ex-doctor-banner` (`src/modules/lifecycle.js:L1134-L1141`).
- **Auditoria de engenharia:** `localStorage.setItem` sem `try/catch` (pode lançar `QuotaExceededError` ou `SecurityError` em navegação privada restrita, ao contrário do padrão defensivo usado no resto do código).
- **Confronto com upstream:** MDN `Window.localStorage`.
- **Sugestão:** Envolver `localStorage.setItem(...)` em `try { ... } catch(e) {}`.
  - **Antes (`L1138`):** `localStorage.setItem('ark_doctor_banner_dismissed_ts', String(doc.timestamp || Date.now()));`
  - **Depois:** `try { localStorage.setItem('ark_doctor_banner_dismissed_ts', String(doc.timestamp || Date.now())); } catch(e) {}`
  - **Impacto:** Evita exceção em navegadores com armazenamento restrito.

---

## 4. `src/modules/speedify.js`

**Funções encontradas: 18 | Funções auditadas: 18/18**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/speedify.js` (18 ocorrências: L3, L13, L28, L31, L48, L64, L76, L140, L149, L163, L182, L185, L188, L194, L223, L263, L289, L423).

### `prepareSpeedifyWans()` (`src/modules/speedify.js:L3-L12`) — Nota: A
- **O que faz e papel arquitetural:** Exibe modal explicando ajustes de métricas WAN1/WAN2 e eventual conversão de LAN1 em WAN2, disparando `speedify-prepare` após confirmação.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['speedify-prepare']` -> `equipe-dashboard-control:L308` (`speedify*`) -> `speedify.sh:L1093` (`speedify_prepare_wans`). Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L412`.
- **Auditoria de engenharia:** Pede confirmação antes de alterar WAN/LAN, valida `r.code` e trata desconexão esperada via `reloadAfterExpectedDisconnect`. O botão `Preparar WANs` (`L8`) não se desabilita visualmente durante o `fs.exec` (mitigado pelo banner transacional global em `formatters.js:L456`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), `LuCI.fs.exec` (`fs.js:L268-L276`).

### `installSpeedifyMode()` (`src/modules/speedify.js:L13-L27`) — Nota: A
- **O que faz e papel arquitetural:** Abre modal de confirmação para o modo de armazenamento (`internal`, `external`, `ram`) e dispara `speedify-install-mode <mode>`, iniciando `pollFeatureInstall('speedify', 0)`.
- **Contrato / forma correta de chamar:** `installSpeedifyMode(mode)` com `mode ∈ {'internal','external','ram'}`. RPC: `['speedify-install-mode', mode]` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1072`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L403`.
- **Auditoria de engenharia:** Confirmação clara, checa `r.code`, trata desconexão esperada.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `saveSpeedifyConfig()` (`src/modules/speedify.js:L28-L30`) — Nota: S
- **O que faz e papel arquitetural:** Persiste a configuração atual do Speedify no roteador via `speedify-save-config`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['speedify-save-config']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1090`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L418`.
- **Auditoria de engenharia:** Valida `r.code`, trata `reloadAfterExpectedDisconnect` e exibe notificação segura.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `pairSpeedify()` (`src/modules/speedify.js:L31-L47`) — Nota: B
- **O que faz e papel arquitetural:** Solicita link/código de pareamento (`speedify-pairing`) e exibe modal com link clicável e botão para abrir o portal Speedify sem pedir senha no roteador.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['speedify-pairing']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1105`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L415`.
- **Auditoria de engenharia:** **Validação ausente de `url` (`L6B-P2-06`):** Na `L38`, `url = data.activationUrl || ''`. Quando `url` está vazio ou não começa com `https://`, a `L42` cria `<a href="">` (apontando para a própria página LuCI) e a `L44` chama `window.open(url, '_blank', 'noopener')` (abrindo aba duplicada/em branco sem `noreferrer` e sem checar esquema `^https://`).
- **Confronto com upstream:** MDN `Window.open` (https://developer.mozilla.org/en-US/docs/Web/API/Window/open).
- **Sugestão (`L6B-P2-06`):** Validar `const safeUrl = /^https?:\/\//i.test(url) ? url : '';`, omitir/desabilitar o botão `Abrir link` se `!safeUrl` e usar `'noopener,noreferrer'`:
  - **Antes (`L42-L44`):**
    ```js
    E('a', { href: url, target: '_blank', rel: 'noopener' }, [url]),
    E('button', { class: 'btn cbi-button cbi-button-positive', 'click': function(){ window.open(url, '_blank', 'noopener'); } }, ['Abrir link'])
    ```
  - **Depois:**
    ```js
    const safeUrl = /^https?:\/\//i.test(url) ? url : '';
    // renderizar link e botão somente se safeUrl for válido:
    safeUrl ? E('a', { href: safeUrl, target: '_blank', rel: 'noopener noreferrer' }, [safeUrl]) : E('span', {}, ['Link indisponível']),
    safeUrl ? E('button', { class: 'btn cbi-button cbi-button-positive', 'click': function(){ window.open(safeUrl, '_blank', 'noopener,noreferrer'); } }, ['Abrir link']) : ''
    ```
  - **Impacto:** Evita abertura de abas inválidas e reforça validação de URL externa.

### `checkSpeedifyUser()` (`src/modules/speedify.js:L48-L63`) — Nota: S
- **O que faz e papel arquitetural:** Consulta status de login/licença da conta Speedify (`speedify-user`) e exibe resumo mascarado em modal.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['speedify-user']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1108`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L416`.
- **Auditoria de engenharia:** Valida `r.code`, usa `email_masked`, monta DOM com `E()` em arrays (sem XSS).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `LuCI.ui.showModal` (`ui.js:L3956`).

### `toggleSpeedifyAutostart()` (`src/modules/speedify.js:L64-L75`) — Nota: S
- **O que faz e papel arquitetural:** Alterna recuperação automática do Speedify no boot via `speedify-autostart 0|1`, revertendo o checkbox em falha.
- **Contrato / forma correta de chamar:** `toggleSpeedifyAutostart(input)`. RPC: `['speedify-autostart', '0'|'1']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1096`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L386`.
- **Auditoria de engenharia:** Desabilita `input`, valida `r.code`, reverte em `.catch()` e libera em `.finally()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `toggleSpeedifyPower()` (`src/modules/speedify.js:L76-L139`) — Nota: B
- **O que faz e papel arquitetural:** Liga/desliga o Speedify Bonding (bloqueando nós AP/Satélite, oferecendo instalação guiada se não instalado, ou disparando `speedify-power 0|1`).
- **Contrato / forma correta de chamar:** `toggleSpeedifyPower(input)`. RPCs: `['speedify-prepare']` (`L109`), `['speedify-install-mode', rec]` (`L111`), `['speedify-power', '0'|'1']` (`L127`) -> `speedify.sh:L1093, L1072, L1099`. Todos conferem.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L383`.
- **Auditoria de engenharia:**
  1. **Desligamento disruptivo sem confirmação e sem `reloadAfterExpectedDisconnect` (`L6B-P1-11`):** Ao desligar (`desired === '0'`), `speedify-power 0` encerra o túnel Speedify e reescreve rotas/firewall (derrubando conexões ativas), porém executa imediatamente sem modal de confirmação (ao contrário do botão `Encerrar daemon` em `L424` que pede confirmação!). Além disso, em `L134-L138`, se a troca de rotas interromper a resposta HTTP do LuCI, o `.catch()` não chama `reloadAfterExpectedDisconnect` — exibindo erro falso e revertendo visualmente o switch!
  2. Boa blindagem para modo AP (`L77-L94`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-11`):** Tratar `reloadAfterExpectedDisconnect` no `.catch()` (`L134`) e opcionalmente confirmar desligamento quando `state === 'CONNECTED'`:
  - **Antes (`L134-L138`):**
    ```js
    }).catch(function(e){
        input.checked=!input.checked;
        ui.addNotification(null,E('p',{},[e.message]),'danger');
        input.disabled=false;
    });
    ```
  - **Depois:**
    ```js
    }).catch(function(e){
        if (reloadAfterExpectedDisconnect(e, 'Alteração aplicada ao Speedify. Recarregando…', 3500)) return;
        input.checked = !input.checked;
        ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        input.disabled = false;
    });
    ```
  - **Impacto:** Evita falso erro e estado visual invertido quando a troca de rota do túnel interrompe o XHR.

### `speedifyCommand()` (`src/modules/speedify.js:L140-L148`) — Nota: S
- **O que faz e papel arquitetural:** Solicita confirmação em modal e envia ação CLI (`mode-speed`, `mode-streaming`, `mode-redundant`) via `['speedify', action]`.
- **Contrato / forma correta de chamar:** `speedifyCommand(action, label)`. RPC: `['speedify', action]` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1110` -> `speedify_cli_action "$2"` (`speedify.sh:L563-L565`). Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L536`.
- **Auditoria de engenharia:** Confirmação modal, checagem `r.code` e `reloadAfterExpectedDisconnect`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `toggleSpeedifyBypass()` (`src/modules/speedify.js:L149-L162`) — Nota: S
- **O que faz e papel arquitetural:** Liga/desliga o bypass de um serviço específico no Speedify (`speedify-bypass-service <title> on|off`) e revalida o estado real via `fetchCapabilities(true)`.
- **Contrato / forma correta de chamar:** `toggleSpeedifyBypass(title, input, row)`. RPC: `['speedify-bypass-service', title, 'on'|'off']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1017-L1024`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L327`.
- **Auditoria de engenharia:** Desabilita controle, valida `r.code`, reconcilia estado real e reverte em falha.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `toggleSpeedifyBypassMaster()` (`src/modules/speedify.js:L163-L181`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o interruptor mestre de Streaming Bypass via `speedify-bypass-master on|off`.
- **Contrato / forma correta de chamar:** `toggleSpeedifyBypassMaster(input)`. RPC: `['speedify-bypass-master', 'on'|'off']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1026-L1032`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L315`.
- **Auditoria de engenharia:** Otimista com reversão completa de texto/cor/checkbox em erro e `.finally()` reabilitando o controle.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `saveSpeedifyAdapterPriority()` (`src/modules/speedify.js:L182-L184`) — Nota: S
- **O que faz e papel arquitetural:** Salva a prioridade (`automatic|always|secondary|backup|never`) de um adaptador Speedify.
- **Contrato / forma correta de chamar:** `saveSpeedifyAdapterPriority(id, value)`. RPC: `['speedify-adapter-priority', id, value]` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1034-L1038`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L369`.
- **Auditoria de engenharia:** Valida `r.code` e notifica resultado sem XSS (`E('p', {}, [...])`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `saveSpeedifyAdapterRate()` (`src/modules/speedify.js:L185-L187`) — Nota: S
- **O que faz e papel arquitetural:** Salva limites de download/upload (Bps ou `'unlimited'`) de um adaptador Speedify.
- **Contrato / forma correta de chamar:** `saveSpeedifyAdapterRate(id, down, up)`. RPC: `['speedify-adapter-rate', id, down||'unlimited', up||'unlimited']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1040-L1044`. Confere.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L370`.
- **Auditoria de engenharia:** Valida `r.code` e aplica fallback `'unlimited'`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `uninstallSpeedify()` (`src/modules/speedify.js:L188-L261`) — Nota: B
- **O que faz e papel arquitetural:** Exibe modal destrutivo com contagem regressiva de 5 segundos para desinstalar completamente o Speedify.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L445`.
- **Auditoria de engenharia:** Mesma duplicação de `adblock.js:L270-L360` (`L6B-P2-01`) e mesma armadilha de `LuCI.ui.hideModal()` (`document.contains(confirmBtn)` continua `true` após fechar por Escape/backdrop; timer limitado a 5s).
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982-L3985`, https://openwrt.github.io/luci/jsapi/luci/ui), MDN `Window.setInterval`.
- **Sugestão (`L6B-P2-01`):** Checar `!document.body.classList.contains('modal-overlay-active')` na `L230` (e em `adblock.js:L318`) e unificar o modal de desinstalação com countdown em um helper compartilhado em `src/core/helpers.js`:
  - **Antes (`speedify.js:L230` e `adblock.js:L318`):**
    ```js
    if (!document.contains(confirmBtn)) {
        window.clearInterval(timer);
        return;
    }
    ```
  - **Depois:**
    ```js
    if (!document.contains(confirmBtn) || !document.body.classList.contains('modal-overlay-active')) {
        window.clearInterval(timer);
        return;
    }
    ```
  - **Impacto:** Elimina código duplicado entre `adblock.js` e `speedify.js` e cancela timer imediatamente ao fechar o modal.

### `uninstallSpeedify > confirmBtn.click()` (`src/modules/speedify.js:L194-L218`) — Nota: A
- **O que faz e papel arquitetural:** Limpa o timer, exibe spinner e executa `speedify-uninstall`, recarregando o painel em sucesso ou desconexão esperada.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['speedify-uninstall']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1102`. Confere.
- **Chamadores reais e ordem:** Botão `Confirmar Desinstalação` (`src/modules/speedify.js:L191-L219`).
- **Auditoria de engenharia:** Checa `r && r.code`; duplica verificação de erro de rede (`L208`) em vez de chamar `isExpectedApplyDisconnect(e)` (`formatters.js:L569`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Usar `isExpectedApplyDisconnect(e)` na `L208`.
  - **Antes:** `if (msg.indexOf('XHR') !== -1 || ...)`
  - **Depois:** `if (isExpectedApplyDisconnect(e))`
  - **Impacto:** Cobertura consistente de timeouts.

### `uninstallSpeedify > cancelBtn.click()` (`src/modules/speedify.js:L223-L226`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe o `setInterval` de 5s e fecha o modal de desinstalação do Speedify.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `Cancelar` (`src/modules/speedify.js:L221-L227`).
- **Auditoria de engenharia:** Limpa `timer` explicitamente antes de `ui.hideModal()`.
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982`).

### `speedifyCard()` (`src/modules/speedify.js:L263-L565`) — Nota: B
- **O que faz e papel arquitetural:** Constrói o card de Bonding Real (Speedify) com detecção de arquitetura 64-bit/RAM >= 160 MB, estado de conta/túnel, switches de energia/autostart, armazenamento, seleção de modo, bypass por serviço e limites avançados por adaptador.
- **Contrato / forma correta de chamar:** `speedifyCard(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L475`, `src/modules/system.js:L3564`.
- **Auditoria de engenharia:** Seguro contra XSS (todos os valores renderizados via `E()` em arrays). Inconsistência menor em `L449`: chama `isSatelliteOrAp(data)` em vez de `isSatelliteOrAp(detectionData)` (calculado em `L264` para suportar `data` indefinido). Contém handler com bug em `L423-L439` (ver ficha abaixo).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).
- **Sugestão:** Trocar `isSatelliteOrAp(data)` por `isSatelliteOrAp(detectionData)` na `L449`.
  - **Antes (`L449`):** `const isSatNode = isSatelliteOrAp(data);`
  - **Depois:** `const isSatNode = isSatelliteOrAp(detectionData);`
  - **Impacto:** Evita erro caso `speedifyCard()` seja chamado sem argumento.

### `speedifyCard > hideUnsupportedBtn.click()` (`src/modules/speedify.js:L289`) — Nota: S
- **O que faz e papel arquitetural:** Oculta a sugestão do Speedify em hardware incompatível (MIPS 32-bit ou RAM < 160 MB).
- **Contrato / forma correta de chamar:** Handler `click`; invoca `this.setFeatureHidden('speedify', true)` (`system.js:L83` -> `feature-hide`).
- **Chamadores reais e ordem:** Botão `Ocultar` (`src/modules/speedify.js:L286-L290`).
- **Auditoria de engenharia:** Delega corretamente para mutação padrão.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `speedifyCard > stopDaemonBtn.click()` (`src/modules/speedify.js:L423-L439`) — Nota: C
- **O que faz e papel arquitetural:** Exibe modal de confirmação e executa `speedify-power 0` para encerrar o processo Speedify e liberar RAM.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['speedify-power', '0']` -> `equipe-dashboard-control:L308` -> `speedify.sh:L1099`.
- **Chamadores reais e ordem:** Botão `Encerrar daemon` (`src/modules/speedify.js:L420-L440`).
- **Auditoria de engenharia:** **BUG P1 — Falso positivo: ignora `r.code` (`L6B-P1-12`):** Em `L430-L432`:
  ```js
  return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-power','0']).then(L.bind(function(){
      ui.addNotification(null,E('p',{},['Processo do Speedify encerrado e memória liberada. Recarregando…']));
      window.setTimeout(function(){ window.location.reload(); }, 1200);
  },this))
  ```
  Como `LuCI.fs.exec` resolve (não rejeita!) quando o processo retorna exit code != 0, qualquer falha em `speedify-power 0` exibe notificação falsa de sucesso e recarrega a página!
- **Confronto com upstream:** `LuCI.fs.exec` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-L276`, https://openwrt.github.io/luci/jsapi/luci/fs) sempre resolve `FileExecResult { code, stdout, stderr }`.
- **Sugestão (`L6B-P1-12`):**
  - **Antes (`L430`):** `return fs.exec('/usr/sbin/equipe-dashboard-control',['speedify-power','0']).then(L.bind(function(){`
  - **Depois:**
    ```js
    return fs.exec('/usr/sbin/equipe-dashboard-control', ['speedify-power', '0']).then(L.bind(function(r){
        if (r && r.code) throw new Error(r.stderr || 'Falha ao encerrar o processo do Speedify');
        ui.addNotification(null, E('p', {}, ['Processo do Speedify encerrado e memória liberada. Recarregando…']));
        window.setTimeout(function(){ window.location.reload(); }, 1200);
    }, this))
    ```
  - **Impacto:** Elimina falso positivo ao tentar encerrar o daemon Speedify.

---

## 5. `src/modules/speedtest.js`

**Funções encontradas: 17 | Funções auditadas: 17/17**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/speedtest.js` (17 ocorrências: L3, L19, L58, L88, L112, L144, L228, L369, L376, L390, L398, L407, L411, L424, L433, L436, L444).

### `openFastCom()` (`src/modules/speedtest.js:L3-L18`) — Nota: S
- **O que faz e papel arquitetural:** Ponto de entrada do botão de teste de velocidade; se houver <= 1 WAN conectada abre `showEmbedSpeedtest` diretamente, senão abre o seletor `promptSelectWanForSpeedtest`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `this.currentData`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1408`.
- **Auditoria de engenharia:** Direto e seguro contra dados ausentes.
- **Confronto com upstream:** N/A (fluxo interno).

### `promptSelectWanForSpeedtest()` (`src/modules/speedtest.js:L19-L87`) — Nota: A
- **O que faz e papel arquitetural:** Exibe modal listando cada WAN conectada (protocolo, IP, porta física) para o usuário escolher qual conexão testar.
- **Contrato / forma correta de chamar:** `promptSelectWanForSpeedtest(connectedWans)`.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L17, L114`.
- **Auditoria de engenharia:** Uso correto de `E()` com arrays e `_t()`. Detalhe menor: `mouseenter`/`mouseleave` inline em `L66-L73` podiam ser feitos em CSS `:hover` (mais leve e responsivo em touch).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`).

### `promptSelectWanForSpeedtest > card.click()` (`src/modules/speedtest.js:L58-L60`) — Nota: S
- **O que faz e papel arquitetural:** Inicia `showEmbedSpeedtest(w.iface)` ao selecionar o card de uma WAN.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L55-L64`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `showEmbedSpeedtest()` (`src/modules/speedtest.js:L88-L388`) — Nota: C
- **O que faz e papel arquitetural:** Abre modal interativo de teste de velocidade (latência, download multi-stream e upload POST contra servidores Netflix OCA descobertos via `fast-targets`) com botão de aplicar limites no SQM.
- **Contrato / forma correta de chamar:** `showEmbedSpeedtest(targetWan)`. RPC: `['fast-targets', '8', targetWan]` (`L161`) -> `equipe-dashboard-control:L320` (`fast-targets`) -> `system.sh:L2124-L2149`. Argumentos conferem.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L13, L59`.
- **Auditoria de engenharia:**
  1. **Vazamento de `MutationObserver` + listener global `keydown` (`L6B-P1-13`):** Em `L383-L385`, registra `modalObs.observe(document.body, ...)` e `document.addEventListener('keydown', escAbortListener, true)`. Porém, quando o usuário clica em `Trocar WAN` (`L112-L115`) ou `Aplicar limites no SQM` (`L133-L136`), outro `ui.showModal(...)` mantém/restaura a classe `modal-overlay-active` no mesmo tick síncrono antes do microtask do `MutationObserver`! Logo `onAnyModalClose` (`L369-L375`) nunca executa o ramo `!contains('modal-overlay-active')` e **tanto `modalObs` quanto `escAbortListener` vazam permanentemente em `document`**, acumulando a cada troca de WAN!
  2. **Título do modal em string (`L317`):** `ui.showModal('🚀 ' + _t('Teste de Velocidade Turbo') + ' — ' + targetWanLabel, ...)` passa `targetWanLabel` como string crua para `h4.innerHTML` em `ui.js:L3961` (risco baixo pois `targetWanLabel` é `'WAN1'`/`'WAN2'`, mas recomenda-se `arkEscapeHtml(targetWanLabel)` por defesa em profundidade).
  3. **Incompatibilidade de medição por WAN + interferência Download->Upload:** Detalhados na ficha de `runEngine()` abaixo (`L6B-P1-14`, `L6B-P1-15`).
  4. **Abertura de links externos (`L326-L327`):** `window.open(..., '_blank', 'noopener')` — recomenda-se adicionar `,noreferrer`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956-L3968`), MDN `MutationObserver` (https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver), MDN `EventTarget.addEventListener` (https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener).
- **Sugestão (`L6B-P1-13`):** Criar `cleanup()` único que aborta `activeAbort`, desconecta `modalObs` e remove `escAbortListener`, invocando-o em `switchWanBtn`, `applySqmBtn`, botão `Fechar`, `onAnyModalClose` e `escAbortListener`:
  - **Antes (`L112-L115`):**
    ```js
    'click': L.bind(function(){
        if (activeAbort) activeAbort.abort();
        this.promptSelectWanForSpeedtest(connectedWans);
    }, this)
    ```
  - **Depois:**
    ```js
    const cleanup = function() {
        if (activeAbort) activeAbort.abort();
        if (modalObs) modalObs.disconnect();
        document.removeEventListener('keydown', escAbortListener, true);
    };
    // Em switchWanBtn, applySqmBtn e Fechar: chamar cleanup() antes de trocar/fechar modal!
    ```
  - **Impacto:** Elimina vazamento cumulativo de `MutationObserver` e listeners `keydown` globais.

### `showEmbedSpeedtest > switchWanBtn.click()` (`src/modules/speedtest.js:L112-L115`) — Nota: C
- **O que faz e papel arquitetural:** Aborta o teste em andamento e volta ao seletor de WANs.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `🔄 Trocar WAN` (`src/modules/speedtest.js:L108-L116`).
- **Auditoria de engenharia:** Aborta `activeAbort`, mas **não limpa `modalObs` nem `escAbortListener`** (`L6B-P1-13`), vazando ambos ao abrir `promptSelectWanForSpeedtest`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`) substitui conteúdo do modal mantendo `modal-overlay-active`.
- **Sugestão:** Chamar `cleanup()` antes de `this.promptSelectWanForSpeedtest(connectedWans)` (conforme `L6B-P1-13`).

### `showEmbedSpeedtest > runEngine()` (`src/modules/speedtest.js:L144-L315`) — Nota: C
- **O que faz e papel arquitetural:** Motor assíncrono client-side de teste de velocidade (1: busca URLs Netflix OCA via `fast-targets`; 2: 4x HEAD para ping; 3: 10 streams GET por 7s para download; 4: 8 streams POST de 2 MB por 7s para upload).
- **Contrato / forma correta de chamar:** Arrow function `async () => {}`; RPC `['fast-targets', '8', targetWan]` (`L161` -> `system.sh:L2124`).
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L139` (`restartBtn`) e `L387` (`setTimeout(runEngine, 200)`).
- **Auditoria de engenharia:**
  1. **Medição de Multi-WAN enganosa (`L6B-P1-14`):** `L161` passa `targetWan` ao roteador apenas para consultar a API `api.fast.com`, mas **os `fetch()` de Ping, Download e Upload (`L182, L205, L263`) rodam no navegador do cliente**, não no roteador! Em Multi-WAN Failover (ou Policy Routing), o tráfego do navegador sai pela WAN ativa padrão (ex.: WAN1) mesmo quando o usuário selecionou `WAN2` no modal e vê o selo `🎯 WAN2 (IP)` — aplicando depois esse resultado errado no SQM da `WAN2` (`L135`: `this.editSqmLimits(lastDown, lastUp, targetWan)`)!
  2. **10 streams de Download continuam competindo durante a fase de Upload (`L6B-P1-15`):** Em `L200-L238`, após 7s o código define `downRunning = false` mas **não aborta os 10 `fetch()` de 50 MB (`range=0-52428800`) em andamento**! As leituras em curso só param depois de receber o próximo chunk (ou se o socket fechar), consumindo banda de download/ACKs durante os primeiros segundos da fase de Upload (`L248-L288`) e degradando a medição de upload!
  3. **Divisão por zero se `pings.length === 0` (`L185`):** Se o loop for abortado, retorna na `L180` (protegido). `downInterval` e `upInterval` são limpos após `waitAbortable`, mas se uma exceção inesperada ocorresse entre `L218` e `L238` (ou `L276-L288`), os `setInterval` vazariam porque não há `clearInterval` no `finally`!
- **Confronto com upstream:** MDN `AbortController` (https://developer.mozilla.org/en-US/docs/Web/API/AbortController), MDN `Window.setInterval` (https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval).
- **Sugestão (`L6B-P1-14`, `L6B-P1-15`):** Usar `AbortController` dedicado por fase (`downAbort.abort()` na `L238` e `upAbort.abort()` na `L288`), limpar `downInterval`/`upInterval` no `finally`, e avisar claramente quando o teste no navegador não está vinculado à WAN secundária (ou acionar o medidor server-side `speedtest-start <wan>` que faz bind real via `--interface` em `devices.sh:L665`!):
  - **Antes (`L200-L238`):** `fetch(url, { signal: abortCtrl.signal })` ... `downRunning = false; clearInterval(downInterval);`
  - **Depois:**
    ```js
    const downCtrl = new AbortController();
    abortCtrl.signal.addEventListener('abort', function(){ downCtrl.abort(); }, { once: true });
    // passar downCtrl.signal nos fetch de download e ao fim dos 7s:
    downRunning = false;
    downCtrl.abort();
    clearInterval(downInterval);
    ```
    (e idêntico `upCtrl.abort()` ao fim do upload, mais `clearInterval` defensivo no `finally`).
  - **Impacto:** Isola corretamente as fases de Download e Upload e evita contaminação do limite SQM da WAN2.

### `showEmbedSpeedtest > waitAbortable()` (`src/modules/speedtest.js:L228-L234`) — Nota: S
- **O que faz e papel arquitetural:** Promise de espera (`ms`) que resolve imediatamente se o `AbortSignal` disparar, limpando o `setTimeout`.
- **Contrato / forma correta de chamar:** `waitAbortable(ms, sig)` -> `Promise<void>`.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L236, L286`.
- **Auditoria de engenharia:** Uso limpo de `{ once: true }` e `clearTimeout(t)`.
- **Confronto com upstream:** MDN `AbortController` / `EventTarget.addEventListener`.

### `showEmbedSpeedtest > onAnyModalClose()` (`src/modules/speedtest.js:L369-L375`) — Nota: B
- **O que faz e papel arquitetural:** Callback do `MutationObserver` que aborta o speedtest e limpa listeners quando `modal-overlay-active` é removido de `document.body`.
- **Contrato / forma correta de chamar:** Callback de `MutationObserver`.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L383`.
- **Auditoria de engenharia:** Falha em detectar substituição síncrona de modal (`showModal` -> `showModal`), causando `L6B-P1-13`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), MDN `MutationObserver`.
- **Sugestão:** Complementar com limpeza explícita `cleanup()` nas transições de modal e também checar `!document.contains(speedNumber)` no observer.
  - **Antes (`L370`):** `if (!document.body.classList.contains('modal-overlay-active')) {`
  - **Depois:** `if (!document.body.classList.contains('modal-overlay-active') || !document.contains(speedNumber)) {`
  - **Impacto:** Fecha o vazamento mesmo quando outro modal substitui o speedtest.

### `showEmbedSpeedtest > escAbortListener()` (`src/modules/speedtest.js:L376-L382`) — Nota: B
- **O que faz e papel arquitetural:** Listener `keydown` em fase de captura que aborta o speedtest e se auto-remove ao pressionar `Escape`.
- **Contrato / forma correta de chamar:** Listener de `keydown(ev)`.
- **Chamadores reais e ordem:** `src/modules/speedtest.js:L385`.
- **Auditoria de engenharia:** Fica preso em `document` se o usuário sair do modal sem pressionar `Escape` e via transição direta de modal (`L6B-P1-13`).
- **Confronto com upstream:** MDN `EventTarget.addEventListener`.
- **Sugestão:** Integrar ao `cleanup()` unificado (`L6B-P1-13`).

### `runSpeedtest()` (`src/modules/speedtest.js:L390-L397`) — Nota: B
- **O que faz e papel arquitetural:** Inicia medição server-side no roteador (`speedtest-start <wan>`) e dispara `pollSpeedtest(wan, 0)`.
- **Contrato / forma correta de chamar:** `runSpeedtest(wan)`. RPC: `['speedtest-start', wan]` -> `equipe-dashboard-control:L305` (`speedtest-*`) -> `devices.sh:L1734`. Confere (suporta apenas `'wan'` e `'wan2'`).
- **Chamadores reais e ordem:** `speedtest.js:L409, L420` (toda a família `L390-L446` só é referenciada pelo closure morto `speedWanCard` em `render.js:L246`, `L6B-P2-04`).
- **Auditoria de engenharia:** Checa `r.code` corretamente; código legado atualmente inalcançável pela UI.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `renderSpeedtestProgress()` (`src/modules/speedtest.js:L398-L406`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza barra de progresso segura (`replaceChildren` + `E()`) dentro de `#ex-speedtest-<wan>-result`.
- **Contrato / forma correta de chamar:** `renderSpeedtestProgress(wan, percent, message)`.
- **Chamadores reais e ordem:** `speedtest.js:L394, L429` (família legada).
- **Auditoria de engenharia:** Clampea `percent` entre `0` e `99`, sem XSS.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `startSpeedtest()` (`src/modules/speedtest.js:L407-L410`) — Nota: A
- **O que faz e papel arquitetural:** Exibe modal de confirmação avisando sobre pausa temporária do SQM e eventual interferência do Speedify antes de chamar `runSpeedtest(wan)`.
- **Contrato / forma correta de chamar:** `startSpeedtest(wan, label)`.
- **Chamadores reais e ordem:** `render.js:L246` (`speedWanCard`, código morto).
- **Auditoria de engenharia:** Boa confirmação antes de pausar SQM; botão `Iniciar teste` não se desabilita durante o clique e erro notificado sem nível `'danger'`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`).

### `startConnectedSpeedtests()` (`src/modules/speedtest.js:L411-L423`) — Nota: B
- **O que faz e papel arquitetural:** Abre modal de confirmação e dispara `runSpeedtest` para todas as WANs conectadas.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** Nenhum chamador ativo (`L6B-P2-04`).
- **Auditoria de engenharia:** Hardcode de apenas `wan` e `wan2` (`L412`) em vez de `getActiveWanList(data)` (espelhando a limitação de `devices.sh:L1735` que só aceita `wan|wan2`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`).

### `pollSpeedtest()` (`src/modules/speedtest.js:L424-L432`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `speedtest-status <wan>` a cada 2s até receber `done`, `error` ou ultrapassar 300 tentativas.
- **Contrato / forma correta de chamar:** `pollSpeedtest(wan, attempt)`. RPC: `['speedtest-status', wan]` -> `equipe-dashboard-control:L305` -> `devices.sh:L1822`. Confere.
- **Chamadores reais e ordem:** `speedtest.js:L395, L430` (família legada).
- **Auditoria de engenharia:** **Defeito de polling sem parada em `idle`, sem `.catch()` e sem checagem de desmontagem (`L6B-P1-16`):** (1) Se o arquivo `/tmp/ark-speedtest-<wan>.status` sumir, `devices.sh:L1824` retorna `idle`, mas `pollSpeedtest` continua executando `fs.exec` (fork de shell!) a cada 2 segundos por **10 minutos inteiros** (`300 * 2s = 600s`)! (2) Não possui `.catch()`, gerando `UnhandledPromiseRejection` em erro de rede. (3) Não verifica se `this.dashboardRoot` continua no DOM.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), MDN `Window.setTimeout`.
- **Sugestão (`L6B-P1-16`):** Encerrar se `state === 'idle' && attempt > 3` ou `!document.body.contains(this.dashboardRoot)`, e adicionar `.catch()` com backoff:
  - **Antes (`L428-L431`):**
    ```js
    if(state==='error'||attempt>300){ui.addNotification(null,E('p',{},['O teste não foi concluído. O SQM já foi restaurado.']));return;}
    if(state==='running')this.renderSpeedtestProgress(wan,parts[1]||15,parts[2]||'Teste em andamento…');
    window.setTimeout(L.bind(this.pollSpeedtest,this,wan,attempt+1),2000);
    ```
  - **Depois:**
    ```js
    if (this.dashboardRoot && !document.body.contains(this.dashboardRoot)) return;
    if (state === 'error' || (state === 'idle' && attempt > 3) || attempt > 90) {
        ui.addNotification(null, E('p', {}, ['O teste não foi concluído. O SQM já foi restaurado.']), 'warning');
        return;
    }
    if (state === 'running') this.renderSpeedtestProgress(wan, parts[1] || 15, parts[2] || 'Teste em andamento…');
    window.setTimeout(L.bind(this.pollSpeedtest, this, wan, attempt + 1), 3000);
    ```
    (e `.catch(function(){ /* retry limitado ou aviso */ })`).
  - **Impacto:** Evita até 300 forks inúteis de shell no roteador quando o status retorna `idle`.

### `loadSpeedtestResult()` (`src/modules/speedtest.js:L433-L435`) — Nota: A
- **O que faz e papel arquitetural:** Busca o resultado JSON do speedtest (`speedtest-result <wan>`) e repassa para `renderSpeedtestResult`.
- **Contrato / forma correta de chamar:** `loadSpeedtestResult(wan)`. RPC: `['speedtest-result', wan]` -> `equipe-dashboard-control:L305` -> `devices.sh:L1826`. Confere.
- **Chamadores reais e ordem:** `speedtest.js:L427`.
- **Auditoria de engenharia:** Parse protegido com `try/catch`; falta `.catch()` na Promise.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `renderSpeedtestResult()` (`src/modules/speedtest.js:L436-L443`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza métricas medidas, botões de sugestão SQM (85%/90%/95%) e histórico dos últimos testes em `#ex-speedtest-<wan>-result`.
- **Contrato / forma correta de chamar:** `renderSpeedtestResult(wan, data)`.
- **Chamadores reais e ordem:** `speedtest.js:L434`.
- **Auditoria de engenharia:** Usa `E()` com arrays, `replaceChildren` e chama `translateTree(node)` — sem XSS.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `applySpeedtestSuggestion()` (`src/modules/speedtest.js:L444-L446`) — Nota: A
- **O que faz e papel arquitetural:** Confirma em modal e aplica sugestão de upload SQM (`speedtest-apply <wan> <kbps>`).
- **Contrato / forma correta de chamar:** `applySpeedtestSuggestion(wan, kbps)`. RPC: `['speedtest-apply', wan, String(kbps)]` -> `equipe-dashboard-control:L305` -> `devices.sh:L1834-L1844`. Confere (mas backend valida `100..1000000` kbps e só aceita `wan|wan2`).
- **Chamadores reais e ordem:** `speedtest.js:L440`.
- **Auditoria de engenharia:** Confirmação modal, checagem `r.code` e `reloadAfterExpectedDisconnect`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

---

## 6. `src/modules/starlink.js`

**Funções encontradas: 19 | Funções auditadas: 19/19**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/starlink.js` (19 ocorrências: L3, L60, L119, L122, L135, L172, L211, L233, L262, L273, L297, L330, L600, L756, L759, L762, L765, L776, L777).

### `starlinkCard()` (`src/modules/starlink.js:L3-L118`) — Nota: D
- **O que faz e papel arquitetural:** Detecta WANs Starlink (por DNS `198.54.100.*`, CGNAT `100.64.0.1` ou adaptadores Speedify), monta o painel retrátil `#ex-starlink-global-panel` com cards individuais de alinhamento 3D por antena, toggle de visualização pública `/starlink/` e a seção de telemetria/e-mail.
- **Contrato / forma correta de chamar:** `starlinkCard(data)` espera `{ features: { speedify: {...} }, detectionData: { interfaces: { interface: [...] } } }`.
- **Chamadores reais e ordem:** Único chamador no repositório: `src/modules/render.js:L476`: `this.starlinkCard(data)` — **CHAMADOR PASSA OBJETO INCOMPATÍVEL!**
- **Auditoria de engenharia:** **BUG P0 CRÍTICO (`L6B-P0-03`) — Painel de antenas Starlink permanentemente vazio/quebrado por quebra de contrato com `render.js:L476`!** Em `render.js:L476`, `data` é o retorno de `fetchData()` (`lifecycle.js:L392-L411`), que contém `data.interfaces`, **mas NÃO possui `data.features` nem `data.detectionData`**! Em `starlink.js:L4-L10`:
  ```js
  const f = (data.features && data.features.speedify) || {};
  const detectionData = data.detectionData || {};
  ...
  const allNetworkInterfaces = ((detectionData.interfaces && detectionData.interfaces.interface) || []);
  ```
  Como ambos são `undefined`, `allNetworkInterfaces` é **sempre `[]`**, `starlinkAdapters` é **sempre `[]`**, `starlinkWans` é **sempre `[]`**, `starlinkDetected` é **sempre `false`** e `this.starlinkWanOrder` é **sempre `[]`**! Mesmo que `lifecycle.js:L985-L999` posteriormente torne `#ex-starlink-global-panel` visível (`display: ''`) ao detectar Starlink em `data.interfaces`, o card exibe `"Nenhuma entrada Starlink detectada"` e **nenhum card de antena / botão de alinhamento 3D é renderizado**!
  Além disso, `L87` lê `localStorage.getItem('ark_starlink_always_show')` sem `try/catch` (diferente de `L140`).
- **Confronto com upstream:** Contrato interno de `LuCI.view` / `network.interface dump` (`data.interfaces.interface`).
- **Sugestão (`L6B-P0-03`):** Tornar `starlinkCard(data)` compatível tanto com `fetchData()` direto quanto com objeto composto, e atualizar `render.js:L476`:
  - **Antes (`src/modules/starlink.js:L4-L5`):**
    ```js
    const f = (data.features && data.features.speedify) || {};
    const detectionData = data.detectionData || {};
    ```
  - **Depois:**
    ```js
    const src = data || {};
    const f = (src.features && src.features.speedify) || (this.capabilities && this.capabilities.features && this.capabilities.features.speedify) || {};
    const detectionData = src.detectionData || src;
    ```
  - **Impacto:** Restaura 100% da detecção, cards por antena, rota ativa `192.168.100.1` e alinhamento 3D Starlink.

### `starlinkCard > setActiveWanBtn.click()` (`src/modules/starlink.js:L60-L67`) — Nota: S
- **O que faz e papel arquitetural:** Define a WAN Starlink selecionada como rota ativa para `192.168.100.1` e App oficial Starlink via `starlink-active-wan-set <wan>`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['starlink-active-wan-set', w.name]` -> `equipe-dashboard-control:L307` (`starlink-*`) -> `starlink.sh:L221` (`starlink_active_wan_set "$2"`). Confere.
- **Chamadores reais e ordem:** Botão `🎯 Definir como Antena Ativa` (`src/modules/starlink.js:L57-L68`).
- **Auditoria de engenharia:** Valida `r.code` e sincroniza painel com `triggerImmediateRefresh`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `activateStarlinkPanel()` (`src/modules/starlink.js:L119-L121`) — Nota: S
- **O que faz e papel arquitetural:** Mantém apenas um `<details class="ex-starlink-wan">` aberto por vez (acordeão exclusivo) e interrompe o ajuste ao vivo de outra antena ao alternar.
- **Contrato / forma correta de chamar:** `activateStarlinkPanel(wanName, panel)`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L70` (evento `toggle`).
- **Auditoria de engenharia:** Garante que apenas uma antena use a rota exclusiva `192.168.100.1` por vez.
- **Confronto com upstream:** Evento HTML `<details>` `toggle`.

### `toggleStarlinkPublic()` (`src/modules/starlink.js:L122-L134`) — Nota: S
- **O que faz e papel arquitetural:** Liga/desliga a página somente leitura `/starlink/` na LAN (`starlink-public-toggle 0|1`), atualizando o link e revertendo o switch em caso de erro.
- **Contrato / forma correta de chamar:** `toggleStarlinkPublic(input)`. RPC: `['starlink-public-toggle', '0'|'1']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L224`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L41`.
- **Auditoria de engenharia:** Desabilita input durante mutação, valida `r.code`, reverte em `.catch()` e libera em `.finally()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `toggleStarlinkAlwaysShow()` (`src/modules/starlink.js:L135-L171`) — Nota: S
- **O que faz e papel arquitetural:** Persiste a preferência de exibir o painel Starlink sempre (`starlink-always-show-toggle 0|1`) e sincroniza estado entre card, modal de recursos e `localStorage`.
- **Contrato / forma correta de chamar:** `toggleStarlinkAlwaysShow(input)`. RPC: `['starlink-always-show-toggle', '0'|'1']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L262`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L331`, `src/modules/system.js:L3361`.
- **Auditoria de engenharia:** Seguro, `try/catch` em `localStorage`, sincroniza todos os toggles espelhados e reverte em erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `saveStarlinkTelemetrySettings()` (`src/modules/starlink.js:L172-L210`) — Nota: C
- **O que faz e papel arquitetural:** Serializa `params` como pares `chave=valor` para `starlink-telemetry-config-set`, atualiza `capabilities.features.starlink_telemetry` em memória e atualiza o badge de status.
- **Contrato / forma correta de chamar:** `saveStarlinkTelemetrySettings(params, btn)`. RPC: `['starlink-telemetry-config-set', 'k=v', ...]` -> `equipe-dashboard-control:L307` -> `starlink.sh:L320-L396`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L628, L647, L657, L733`.
- **Auditoria de engenharia:**
  1. **BUG P0/P1 DE CONTRATO RPC (`L6B-P0-04`) — `email_interval='0'` ("Desativado") é silenciosamente rejeitado pelo backend!** Em `starlink.js:L488`, a UI oferece `<option value="0">Desativado (Apenas manual ou pós-boot)</option>`. Porém em `root/usr/lib/ark/modules/starlink.sh:L381`:
     ```sh
     email_interval)
         valid_uint_range "$value" 1 10080 && uci -q set "starlink_telemetry.email.email_interval=$value" ;;
     ```
     Quando o usuário escolhe `'0'`, `valid_uint_range "0" 1 10080` falha (`0 < 1`), não executa `uci set`, **não sai com erro**, imprime `ok`, e o frontend notifica `"salvas com sucesso!"` enquanto o agendamento anterior (24h/12h/6h) continua ativo no roteador!
  2. **Segredos em memória global (`L6B-P1-06`):** `L193-L200` grava `params.resend_api_key` e `params.smtp_pass` em `window._arkCapabilities.features.starlink_telemetry` em texto plano.
  3. **Reset de label de `saveBtnTop` (`L208`):** Ao clicar em `saveBtnTop` (`L657`), o `finally` restaura texto `'💾 Salvar Configurações'` (OK, mesmo label).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`) e contrato `starlink.sh:L380-L381`.
- **Sugestão (`L6B-P0-04`):** Aceitar `0` em `starlink.sh:L381` (`valid_uint_range "$value" 0 10080`) e retornar erro explícito (`exit 2`) fora da faixa, além de não armazenar `resend_api_key`/`smtp_pass` em `window._arkCapabilities`:
  - **Antes (`root/usr/lib/ark/modules/starlink.sh:L381`):** `valid_uint_range "$value" 1 10080 && uci -q set "starlink_telemetry.email.email_interval=$value" ;;`
  - **Depois:** `valid_uint_range "$value" 0 10080 || { echo "Intervalo de email invalido" >&2; exit 2; }; uci -q set "starlink_telemetry.email.email_interval=$value" ;;`
  - **Impacto:** Permite realmente desativar envio periódico de e-mails e elimina falso sucesso silencioso.

### `triggerStarlinkTestEmail()` (`src/modules/starlink.js:L211-L232`) — Nota: A
- **O que faz e papel arquitetural:** Dispara envio de relatório executivo de teste via `starlink-telemetry-send-test` e inicia polling (`pollStarlinkTestEmail`) quando o backend executa em segundo plano.
- **Contrato / forma correta de chamar:** `triggerStarlinkTestEmail(btn)`. RPC: `['starlink-telemetry-send-test']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L398`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L667`.
- **Auditoria de engenharia:** Observação menor: se `starlink-telemetry-send-test` sair com `r.code === 1` e imprimir erro em `stderr` (`starlink.sh:L422`), `r.stdout` fica vazio -> `res.success === undefined` -> cai em `pollStarlinkTestEmail(btn, 0)` fazendo 30 polls inúteis por 45s em vez de exibir o erro imediatamente!
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Checar `if (r && r.code && res.success === undefined) throw new Error(r.stderr || 'Falha ao iniciar envio de teste');` antes da `L227`.
  - **Antes (`L214-L227`):** Não verifica `r.code`.
  - **Depois:** Verificar `r.code` quando `res.success === undefined`.
  - **Impacto:** Feedback imediato de falha sem 30 forks de polling inúteis.

### `pollStarlinkTestEmail()` (`src/modules/starlink.js:L233-L261`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `starlink-telemetry-test-status` a cada 1,5s (até 30 tentativas / 45s) até `st.status === 'done'`.
- **Contrato / forma correta de chamar:** `pollStarlinkTestEmail(btn, attempt)`. RPC: `['starlink-telemetry-test-status']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L425`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L227, L256, L258`.
- **Auditoria de engenharia:** **Polling desnecessário em `status === 'idle'` e após desmontagem (`L6B-P2-07`):** Se `/tmp/starlink-telemetry-test.status` não existir (`starlink.sh:L429` retorna `{"status":"idle"}`), o loop continua por 30 × 1,5s = 45s (30 forks de shell), e também continua se `btn` for desconectado do DOM (`!btn.isConnected`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P2-07`):** Abortar se `st.status === 'idle'` (com `attempt > 2`) ou `btn && !btn.isConnected`:
  - **Antes (`L247`):**
    ```js
    if (st.status === 'done') { ... return; }
    window.setTimeout(function(){ self.pollStarlinkTestEmail(btn, attempt + 1); }, 1500);
    ```
  - **Depois:**
    ```js
    if (btn && !btn.isConnected) return;
    if (st.status === 'done') { ... return; }
    if (st.status === 'idle' && attempt > 2) { resetBtn(); return; }
    window.setTimeout(function(){ self.pollStarlinkTestEmail(btn, attempt + 1); }, 1500);
    ```
  - **Impacto:** Evita forks inúteis no roteador.

### `flushStarlinkTelemetryRam()` (`src/modules/starlink.js:L262-L272`) — Nota: S
- **O que faz e papel arquitetural:** Força compactação e descarga das amostras de RAM para a Flash via `starlink-telemetry-flush`.
- **Contrato / forma correta de chamar:** `flushStarlinkTelemetryRam(btn)`. RPC: `['starlink-telemetry-flush']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L432`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L677`.
- **Auditoria de engenharia:** Desabilita botão, valida `r.code`, trata erro e restaura botão no `finally`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `updateStarlinkTelemetryStatusBadge()` (`src/modules/starlink.js:L273-L296`) — Nota: S
- **O que faz e papel arquitetural:** Consulta `starlink-telemetry-status` e atualiza o pill de coleta e uso em Flash (`#ex-starlink-telemetry-status-badge` e `#ex-starlink-telemetry-flash-info`).
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['starlink-telemetry-status']` -> `equipe-dashboard-control:L307` -> `starlink.sh:L231`. Confere.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L204, L736`.
- **Auditoria de engenharia:** Usa `textContent`, trata JSON inválido e erros silenciosamente.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `renderStarlinkTelemetrySection()` (`src/modules/starlink.js:L297-L755`) — Nota: B
- **O que faz e papel arquitetural:** Constrói o subpainel de configuração de telemetria Starlink (toggle Always Show, coleta 1s em RAM, retenção Flash, envio de relatórios por API Resend ou SMTP, botões de flush/teste/salvar).
- **Contrato / forma correta de chamar:** Sem parâmetros; lê `this.capabilities.features.starlink_telemetry`. Retorna `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L113`.
- **Auditoria de engenharia:** (1) Contém opção `value="0"` em `intervalSelect` (`L488`) que falha silenciosamente no backend (`L6B-P0-04`). (2) `L736` agenda `window.setTimeout(..., 100)` disparando `starlink-telemetry-status` (fork de shell!) mesmo quando o painel Starlink está oculto (`display: none`) e a telemetria desabilitada (`telEnabled === false`), adicionando 1 fork desnecessário em todo load inicial de roteadores sem Starlink (`L6B-P2-08`)! (3) Construção DOM segura via `E()` com arrays (zero XSS); listeners em elementos locais.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`), MDN `EventTarget.addEventListener`.
- **Sugestão (`L6B-P2-08`):** Só chamar `updateStarlinkTelemetryStatusBadge` em `L736` quando `telEnabled || telAlwaysShow` (ou quando o `<details id="ex-starlink-global-panel">` for aberto):
  - **Antes (`L736`):**
    ```js
    window.setTimeout(L.bind(this.updateStarlinkTelemetryStatusBadge, this), 100);
    ```
  - **Depois:**
    ```js
    if (telEnabled || telAlwaysShow) {
        window.setTimeout(L.bind(this.updateStarlinkTelemetryStatusBadge, this), 100);
    }
    ```
  - **Impacto:** Elimina 1 fork de shell no boot do painel em roteadores que não usam Starlink.

### `renderStarlinkTelemetrySection > alwaysShowInput.change()` (`src/modules/starlink.js:L330-L332`) — Nota: S
- **O que faz e papel arquitetural:** Delega o toggle "Sempre exibir painel Starlink" para `this.toggleStarlinkAlwaysShow`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L326-L333`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderStarlinkTelemetrySection > collectParams()` (`src/modules/starlink.js:L600-L620`) — Nota: A
- **O que faz e papel arquitetural:** Coleta todos os 17 campos do formulário de telemetria/e-mail Starlink num objeto plano para `saveStarlinkTelemetrySettings`.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `Object`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L628, L647, L657, L732`.
- **Auditoria de engenharia:** Todos os 17 nomes de chaves conferem 1:1 com o `case "$key"` em `starlink.sh:L330-L382` (ressalvando `email_interval='0'` em `L6B-P0-04`).
- **Confronto com upstream:** N/A (coleta DOM padrão).

### `stopStarlinkAlignment()` (`src/modules/starlink.js:L756-L758`) — Nota: S
- **O que faz e papel arquitetural:** Desativa o modo de alinhamento ao vivo, limpa `starlinkTelemetryTimer` e `starlinkTelemetryStopTimer` e restaura o rótulo do botão.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L53, L120, L760, L763`.
- **Auditoria de engenharia:** Limpeza determinística de ambos os timers.
- **Confronto com upstream:** MDN `Window.clearTimeout`.

### `startStarlinkAlignment()` (`src/modules/starlink.js:L759-L761`) — Nota: B
- **O que faz e papel arquitetural:** Inicia polling de alinhamento ao vivo a cada 1s para uma antena Starlink, com desligamento automático após 5 min (`300000 ms`) ou quando a aba fica oculta/fechada.
- **Contrato / forma correta de chamar:** `startStarlinkAlignment(wanName)`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L53, L763`.
- **Auditoria de engenharia:** (1) Boa trava de 5 min e parada em `visibilitychange`/`pagehide`, com flag `_starlinkVisibilityBound` impedindo duplicação na mesma instância. (2) Contudo, os listeners globais (`document.addEventListener('visibilitychange', ...)` e `window.addEventListener('pagehide', ...)`) **não são removidos** em `_stopLifecycleTimers()` (`L6B-P2-09`) — se a view for reinicializada em SPA, a instância anterior permanece retida pelo closure global. (3) O polling de 1s executa 1 fork de `/cgi-bin/cgi-exec -> equipe-dashboard-control -> ark-starlink-telemetry` por segundo (intencional para alinhamento físico assistido, porém ver bug no `.catch()` de `readStarlinkTelemetry` abaixo).
- **Confronto com upstream:** MDN `EventTarget.addEventListener` com `AbortSignal` (https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener).
- **Sugestão (`L6B-P2-09`):** Passar `{ signal: this._lifecycleAbort.signal }` ao registrar `visibilitychange` e `pagehide` em `L760`, e chamar `this.stopStarlinkAlignment()` em `_stopLifecycleTimers()`:
  - **Antes (`L760`):**
    ```js
    document.addEventListener('visibilitychange', onHide);
    window.addEventListener('pagehide', onHide);
    ```
  - **Depois:**
    ```js
    const sig = this._lifecycleAbort ? { signal: this._lifecycleAbort.signal } : undefined;
    document.addEventListener('visibilitychange', onHide, sig);
    window.addEventListener('pagehide', onHide, sig);
    ```
  - **Impacto:** Evita retenção de instância da view em listeners globais.

### `finishStarlinkAndNext()` (`src/modules/starlink.js:L762-L764`) — Nota: S
- **O que faz e papel arquitetural:** Encerra o ajuste da antena atual, fecha seu `<details>`, encontra a próxima antena ainda não alinhada em `this.starlinkWanOrder` e inicia o ajuste nela (ou notifica conclusão).
- **Contrato / forma correta de chamar:** `finishStarlinkAndNext(wanName)`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L54`.
- **Auditoria de engenharia:** Fluxo circular limpo e sem loop infinito (`offset <= order.length`). (Afetado indiretamente por `L6B-P0-03` que deixava `starlinkWanOrder = []`).
- **Confronto com upstream:** N/A (lógica UI).

### `readStarlinkTelemetry()` (`src/modules/starlink.js:L765-L786`) — Nota: B
- **O que faz e papel arquitetural:** Consulta telemetria da antena Starlink via `fs.exec_direct(..., ['starlink-telemetry', wanName], 'json', false, true)` e renderiza métricas numéricas, mostradores SVG de azimute/elevação e diagnósticos, reagendando a cada 1s se o ajuste ao vivo estiver ativo.
- **Contrato / forma correta de chamar:** `readStarlinkTelemetry(wanName)`. RPC: `['starlink-telemetry', wanName]` -> `equipe-dashboard-control:L307` -> `starlink.sh:L208-L210` (`exec /usr/libexec/ark-starlink-telemetry query "${2:-wan}"`).
- **Auditoria de engenharia:**
  1. **Aridade/contrato impreciso em `fs.exec_direct` (`L6B-P1-17`):** Em `openwrt/luci` `openwrt-24.10` `fs.js:L405-L426`, `fs.exec_direct(command, params, type, latin1)` aceita **4** parâmetros (o 5º `true` em `L769` é ignorado) e, com `type='json'`, `handleCgiIoReply` (`fs.js:L139-L140`) retorna diretamente `res.json()` (o objeto JSON parseado, **não** `{ code, stdout, stderr }`!). Assim: `L770` (`if (r.code)`) não detecta exit code de processo (e gera falso erro se o JSON contiver uma chave `code`); e se `ark-starlink-telemetry` falhar imprimindo texto em stderr, `res.json()` lança `SyntaxError` bruto ao usuário.
  2. **Estado preso em erro durante ajuste ao vivo (`L6B-P1-18`):** No `.catch()` (`L785`), quando `this.starlinkTelemetryActive === true`, o erro não chama `this.stopStarlinkAlignment()` nem reagenda o timer — deixando `starlinkTelemetryActive === true`, o botão preso em `"Finalizar ajuste"` e `starlinkTelemetryStopTimer` pendente por 5 min sem nenhum poll ativo!
  3. **Auditoria XSS de `innerHTML` (`L773, L780`) e `insertAdjacentHTML` (`L782`) — VERIFICADO SEGURO (ZERO FALSO POSITIVO):** Na `L773`, todos os 12 valores interpolados passam por `arkEscapeHtml(...)`. Na `L780`, todas as variáveis são constantes literais (`alignmentHint`, `direction`, `vertical`, `finish`) ou valores numéricos (`Number(...).toFixed(...)`, `Math.cos/sin`). Na `L782`, `alerts` é filtrado sobre uma whitelist fixa de 6 strings (`al_heating`..`al_unexpected_location`) e demais campos são numéricos. Ainda assim, reescrever `orientation.innerHTML` a cada 1s aciona `MutationObserver` (`translateTree`) em EN/ES a cada segundo — recomendável migrar para `E()` / atualização cirúrgica de atributos SVG.
- **Confronto com upstream:** `LuCI.fs.exec_direct` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/fs.js:L135-L145, L405-L426`, https://openwrt.github.io/luci/jsapi/luci/fs); MDN `Element.innerHTML` (https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML) e `Element.insertAdjacentHTML` (https://developer.mozilla.org/en-US/docs/Web/API/Element/insertAdjacentHTML).
- **Sugestão (`L6B-P1-17`, `L6B-P1-18`):** Remover o 5º argumento espúrio de `fs.exec_direct`, usar `type='text'` com `JSON.parse` seguro para tratar erro legível (ou tratar `SyntaxError`), e chamar `this.stopStarlinkAlignment()` no `.catch()` (`L785`):
  - **Antes (`L769, L785`):**
    ```js
    return fs.exec_direct('/usr/sbin/equipe-dashboard-control',['starlink-telemetry',wanName],'json',false,true).then(...)
    .catch(function(e){if(box)box.textContent='Telemetria indisponível: '+e.message;ui.addNotification(null,E('p',{},[e.message]),'danger');});
    ```
  - **Depois:**
    ```js
    return fs.exec_direct('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry', wanName], 'text', false).then(L.bind(function(raw){
        let d = {};
        try { d = JSON.parse(String(raw || '').trim()); } catch(e) { throw new Error(String(raw || '').trim() || 'A antena não respondeu'); }
        if (d && d.telemetry) d = d.telemetry;
        ...
    }, this)).catch(L.bind(function(e){
        if (this.starlinkTelemetryActive && this.starlinkTelemetryWan === wanName) this.stopStarlinkAlignment();
        if (box) box.textContent = 'Telemetria indisponível: ' + e.message;
        ui.addNotification(null, E('p', {}, [e.message]), 'danger');
    }, this));
    ```
  - **Impacto:** Alinha ao contrato real de `LuCI.fs.exec_direct` e evita estado travado no botão de ajuste ao vivo.

### `readStarlinkTelemetry > norm()` (`src/modules/starlink.js:L776`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza ângulo em graus para o intervalo `[0, 360)`.
- **Contrato / forma correta de chamar:** `norm(v)` -> `number`.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L776`.
- **Auditoria de engenharia:** Fórmula correta para valores negativos (`((v % 360) + 360) % 360`).
- **Confronto com upstream:** Matemática padrão.

### `readStarlinkTelemetry > sector()` (`src/modules/starlink.js:L777`) — Nota: S
- **O que faz e papel arquitetural:** Gera atributo `d` de um `<path>` SVG em formato de setor circular para a faixa de tolerância dos mostradores de alinhamento.
- **Contrato / forma correta de chamar:** `sector(cx, cy, r, centerDeg, spanDeg)` -> `string` SVG path.
- **Chamadores reais e ordem:** `src/modules/starlink.js:L780` (2 chamadas).
- **Auditoria de engenharia:** Apenas aritmética numérica com `.toFixed(2)`; sem risco de injeção.
- **Confronto com upstream:** Especificação SVG `<path>`.

---

## 7. `src/modules/vpn.js`

**Funções encontradas: 36 | Funções auditadas: 36/36**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/vpn.js` (36 ocorrências: L3, L14, L36, L59, L74, L109, L158, L170, L193, L210, L224, L249, L281, L288, L319, L379, L394, L430, L449, L484, L515, L543, L673, L685, L707, L715, L722, L770, L774, L789, L821, L895, L903, L956, L988, L1076).

### `enableZerotier()` (`src/modules/vpn.js:L3-L13`) — Nota: S
- **O que faz e papel arquitetural:** Exibe modal de carregamento e executa `zerotier-enable`, atualizando o painel ao concluir.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['zerotier-enable']` -> `equipe-dashboard-control:L312` (`zerotier*`) -> `vpn.sh:L1575`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L133`.
- **Auditoria de engenharia:** Valida `r.code`, fecha modal em sucesso e substitui por modal de erro com botão Fechar em falha.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `LuCI.ui.showModal` (`ui.js:L3956`).

### `disableZerotier()` (`src/modules/vpn.js:L14-L35`) — Nota: S
- **O que faz e papel arquitetural:** Solicita confirmação em modal e desliga o serviço ZeroTier via `zerotier-disable`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['zerotier-disable']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1578`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L136`.
- **Auditoria de engenharia:** Exige confirmação, desabilita botão durante execução, valida `r.code` e restaura botão em erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `joinZerotier()` (`src/modules/vpn.js:L36-L58`) — Nota: A
- **O que faz e papel arquitetural:** Abre modal para informar o Network ID (16 caracteres hex) e chama `zerotier-join <id>`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['zerotier-join', id]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1589`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L134`.
- **Auditoria de engenharia:** Valida campo não vazio, desabilita botão e checa `r.code`. Poderia validar `/^[0-9a-fA-F]{16}$/` no cliente para feedback instantâneo antes de chamar o backend.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Validar `/^[0-9a-fA-F]{16}$/.test(id)` antes do `fs.exec` na `L46`.
  - **Antes (`L46`):** `if (!id) return;`
  - **Depois:** `if (!/^[0-9a-fA-F]{16}$/.test(id)) { ui.addNotification(null, E('p', {}, ['Network ID deve ter 16 caracteres hexadecimais.']), 'warning'); return; }`
  - **Impacto:** Melhor feedback de validação.

### `leaveZerotier()` (`src/modules/vpn.js:L59-L73`) — Nota: S
- **O que faz e papel arquitetural:** Pede confirmação em modal e desconecta o roteador da rede ZeroTier atual via `zerotier-leave <id>`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['zerotier-leave', id]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1592`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L137`.
- **Auditoria de engenharia:** Confirmação destrutiva, desabilita botão, checa `r.code`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `zerotierCard()` (`src/modules/vpn.js:L74-L157`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza o card expansível de ZeroTier com Node ID, Network ID, status, IP, toggle de autostart no boot e botões de operação.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2197`.
- **Auditoria de engenharia:** Seguro contra XSS (`E()` em arrays). Detalhe menor em `L135`: `href: 'http://' + String(f.ip).replace(/\/.*$/, '')` — se o IP ZeroTier for IPv6 (com `:`) não envolve em colchetes `[...]`, e força `http://` mesmo quando o painel é acessado via HTTPS.
- **Confronto com upstream:** RFC 3986 §3.2.2 (IPv6 literals em URI exigem `[...]`).
- **Sugestão:** Formatar host IPv6 com colchetes e usar `window.location.protocol` quando aplicável na `L135`.
  - **Antes (`L135`):** `href:'http://'+String(f.ip).replace(/\/.*$/,'')`
  - **Depois:** Tratar IPv6 com `[ip]` e validar formato de IP antes de montar `href`.
  - **Impacto:** Compatibilidade com IPv6 ZeroTier.

### `zerotierCard > ztInput.change()` (`src/modules/vpn.js:L109-L121`) — Nota: A
- **O que faz e papel arquitetural:** Alterna inicialização automática do ZeroTier no boot via `zerotier-autostart-toggle 0|1`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['zerotier-autostart-toggle', '0'|'1']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1595`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L106-L122`.
- **Auditoria de engenharia:** Não desabilita `input.disabled = true` durante o `fs.exec`, permitindo corrida de duplo clique rápido dentro da janela de 120ms do mutex global (`formatters.js:L446`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Setar `input.disabled = true` antes do `fs.exec` e restaurar em `.finally()`.
  - **Antes (`L110-L113`):** Sem `input.disabled = true`.
  - **Depois:** Adicionar `input.disabled = true;` e `.finally(function(){ input.disabled = false; })`.
  - **Impacto:** Impede alternância concorrente.

### `enableWireguard()` (`src/modules/vpn.js:L158-L169`) — Nota: S
- **O que faz e papel arquitetural:** Ativa o servidor WireGuard no kernel (`wireguard-enable`), tratando queda transitória de rede via `reloadAfterExpectedDisconnect`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['wireguard-enable']` -> `equipe-dashboard-control:L312` (`wireguard*`) -> `vpn.sh:L1605`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L1114`.
- **Auditoria de engenharia:** Valida `r.code`, trata desconexão esperada e erro em modal legível.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `disableWireguard()` (`src/modules/vpn.js:L170-L192`) — Nota: S
- **O que faz e papel arquitetural:** Confirma em modal e desliga o servidor WireGuard (`wireguard-disable`).
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['wireguard-disable']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1608`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L1115`.
- **Auditoria de engenharia:** Confirmação explícita, desabilita botão, valida `r.code`, trata `reloadAfterExpectedDisconnect`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `showWireGuardQrModal()` (`src/modules/vpn.js:L193-L248`) — Nota: D
- **O que faz e papel arquitetural:** Exibe modal com QR Code SVG, textarea do `.conf`, download e cópia de configuração de um par cliente WireGuard.
- **Contrato / forma correta de chamar:** `showWireGuardQrModal(peerName, confText, qrSvg)`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L334, L385`.
- **Auditoria de engenharia:** **TRÊS PROBLEMAS SÉRIOS (P0 + P1):**
  1. **BUG P0 — Stored XSS via título de `ui.showModal` (`L6B-P0-05`):** Em `L235`: `ui.showModal('Conectar Cliente: ' + peerName, [...])`. Em `openwrt/luci` `openwrt-24.10` (`ui.js:L3961` + `luci.js:L1330`), o 1º argumento string de `ui.showModal` é atribuído a **`h4.innerHTML`**! Como `vpn.sh:L395` lê `p.name` diretamente da opção UCI `network.<sec>.description` (sem escape HTML), e `vpn.js:L334` também faz fallback `rData.name || name` com input cru do usuário, um nome de peer contendo `<img src=x onerror=...>` **executa JavaScript arbitrário no contexto administrativo do LuCI** ao clicar em "Ver QR Code" ou criar par!
  2. **P1 — Injeção direta de SVG em `innerHTML` (`L6B-P1-19`):** Em `L196`, `qrContainer.innerHTML = qrSvg;` injeta markup SVG cru sem sanitização ou isolamento em `<img src="data:image/svg+xml;charset=utf-8,...">` (onde scripts embutidos em SVG são bloqueados pelo navegador).
  3. **P1 — Crash em HTTP no botão Copiar (`L225`):** Ver ficha do handler `copyBtn.click` abaixo (`L6B-P1-20`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/ui.js:L3956-L3961`, https://openwrt.github.io/luci/jsapi/luci/ui) e `LuCI.dom.append` (`luci.js:L1315-L1333`, https://openwrt.github.io/luci/jsapi/luci/dom); MDN `Element.innerHTML` (https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML).
- **Sugestão (`L6B-P0-05`, `L6B-P1-19`):** Escapar `peerName` no título (ou passar `E('span', {}, ['Conectar Cliente: ' + peerName])`) e renderizar `qrSvg` dentro de `<img src="data:image/svg+xml;charset=utf-8,...">` (que neutraliza `<script>`/`onload` em SVG):
  - **Antes (`L195-L196, L235`):**
    ```js
    if(qrSvg){
        qrContainer.innerHTML = qrSvg;
    }
    ...
    ui.showModal('Conectar Cliente: ' + peerName, [ ... ]);
    ```
  - **Depois:**
    ```js
    if (qrSvg && /^\s*<svg[\s>]/i.test(qrSvg)) {
        qrContainer.appendChild(E('img', {
            alt: 'WireGuard QR Code',
            src: 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(qrSvg),
            style: 'max-width:240px; width:100%; height:auto;'
        }));
    }
    ...
    ui.showModal(E('span', {}, ['Conectar Cliente: ' + String(peerName || '')]), [ ... ]);
    ```
  - **Impacto:** Elimina vetor real de Stored XSS administrativo e isola execução de scripts em SVGs.

### `showWireGuardQrModal > downloadBtn.click()` (`src/modules/vpn.js:L210-L219`) — Nota: S
- **O que faz e papel arquitetural:** Gera `Blob` UTF-8 com `confText`, dispara download como `<peerName>.conf` e revoga a Object URL após 200ms.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `📥 Baixar .conf` (`src/modules/vpn.js:L208-L220`).
- **Auditoria de engenharia:** Boa limpeza com `URL.revokeObjectURL(url)` e remoção do `<a>` temporário.
- **Confronto com upstream:** MDN `URL.createObjectURL` / `revokeObjectURL`.

### `showWireGuardQrModal > copyBtn.click()` (`src/modules/vpn.js:L224-L232`) — Nota: C
- **O que faz e papel arquitetural:** Copia `confText` para a área de transferência usando `navigator.clipboard.writeText` com fallback para `document.execCommand('copy')`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `📋 Copiar Texto` (`src/modules/vpn.js:L222-L233`).
- **Auditoria de engenharia:** **BUG P1 — Crash síncrono em HTTP padrão do roteador (`L6B-P1-20`):** Em `http://192.168.1.1/` (contexto não-seguro padrão de OpenWrt LAN), **`navigator.clipboard` é `undefined`**! Portanto `navigator.clipboard.writeText(confText)` (`L225`) lança **`TypeError: Cannot read properties of undefined (reading 'writeText')` sincronamente**, impedindo que o `.catch()` (`L227-L231`, onde está o fallback `confBox.select(); document.execCommand('copy');`) seja sequer alcançado!
- **Confronto com upstream:** MDN `Clipboard.writeText()` (https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText) especifica que a API só existe em *Secure Contexts* (`https://` ou `localhost`); MDN `Document.execCommand()` (https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand).
- **Sugestão (`L6B-P1-20`):** Verificar `if (navigator.clipboard && navigator.clipboard.writeText)` antes de invocar, caindo no fallback `execCommand('copy')` em HTTP:
  - **Antes (`L224-L232`):**
    ```js
    click: function(){
        navigator.clipboard.writeText(confText).then(function(){ ... }).catch(function(){ confBox.select(); document.execCommand('copy'); ... });
    }
    ```
  - **Depois:**
    ```js
    click: function(){
        const fallbackCopy = function() {
            confBox.focus(); confBox.select();
            document.execCommand('copy');
            ui.addNotification(null, E('p', {}, ['Texto selecionado/copiado!']), 'info');
        };
        if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
            navigator.clipboard.writeText(confText).then(function(){
                ui.addNotification(null, E('p', {}, ['Configuração copiada para a área de transferência!']), 'info');
            }).catch(fallbackCopy);
        } else {
            fallbackCopy();
        }
    }
    ```
  - **Impacto:** Faz o botão Copiar funcionar no acesso HTTP padrão (`http://192.168.x.x`).

### `showWireGuardModal()` (`src/modules/vpn.js:L249-L448`) — Nota: C
- **O que faz e papel arquitetural:** Busca `wireguard-status` e exibe o modal completo de gestão do servidor WireGuard local (chave pública, detecção CGNAT, formulário de novo cliente e lista de pares com tráfego, QR Code e exclusão).
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['wireguard-status']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1598`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L404, L1110`.
- **Auditoria de engenharia:**
  1. **Colisão de IP sugerido após exclusão de par (`L6B-P2-10`):** Em `L260`, `const nextIp = '10.14.0.' + (peers.length + 2);` calcula o próximo IP apenas pelo tamanho do array `peers.length`. Se o usuário criar `.2` e `.3` e excluir `.2`, o próximo sugerido volta a ser `.3` (colidindo com o par existente!).
  2. Contém defeitos nos handlers internos `L379`, `L394` e `L430` (ver fichas individuais abaixo: `L6B-P0-05`, `L6B-P1-20`, `L6B-P1-21`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`), `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P2-10`):** Calcular o menor octeto livre em `2..254` a partir de `peers.map(p => p.allowed_ips)`:
  - **Antes (`L260`):**
    ```js
    const nextIp = '10.14.0.' + (peers.length + 2);
    ```
  - **Depois:**
    ```js
    const usedHosts = {};
    peers.forEach(function(p) {
        const m = String(p.allowed_ips || '').match(/\b10\.14\.0\.(\d+)\b/);
        if (m) usedHosts[Number(m[1])] = true;
    });
    let hostOctet = 2;
    while (hostOctet < 255 && usedHosts[hostOctet]) hostOctet++;
    const nextIp = '10.14.0.' + hostOctet;
    ```
  - **Impacto:** Elimina colisão de IP VPN ao recriar clientes após exclusões.

### `showWireGuardModal > ipv6SuggestionBtn.click()` (`src/modules/vpn.js:L281`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `endpointInput.value` com o endereço IPv6 global detectado (`epIpv6`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L276-L282`.
- **Auditoria de engenharia:** Atribuição direta segura em `.value`.
- **Confronto com upstream:** API DOM padrão.

### `showWireGuardModal > ipv4SuggestionBtn.click()` (`src/modules/vpn.js:L288`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `endpointInput.value` com o endereço IPv4 detectado (`epIpv4`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L283-L289`.
- **Auditoria de engenharia:** Atribuição direta segura em `.value`.
- **Confronto com upstream:** API DOM padrão.

### `showWireGuardModal > addPeerBtn.click()` (`src/modules/vpn.js:L319-L338`) — Nota: B
- **O que faz e papel arquitetural:** Cria novo par WireGuard via `wireguard-peer-add <name> <ip> <ep> <mode>` e abre o modal de QR Code com o retorno.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-peer-add', name, ip, ep, mode]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1613-L1614` (`wireguard_peer_add "$2" "$3" "$4" "$5"`). Ordem e tipos conferem.
- **Chamadores reais e ordem:** Botão `⚡ Gerar Par & Exibir QR Code` (`src/modules/vpn.js:L316-L339`).
- **Auditoria de engenharia:** Valida `name` não vazio, checa `res.code`, trata JSON inválido e erros. Alimenta `self.showWireGuardQrModal(rData.name || name, ...)` — se `rData.name` vier vazio, passa `name` cru para `ui.showModal` (`L6B-P0-05`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Corrigido ao sanear `peerName` em `showWireGuardQrModal` (`L6B-P0-05`).

### `showWireGuardModal > qrBtn.click()` (`src/modules/vpn.js:L379-L389`) — Nota: C
- **O que faz e papel arquitetural:** Carrega o `.conf` e QR SVG de um par existente (`wireguard-peer-qr <name>`) e abre `showWireGuardQrModal`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-peer-qr', p.name]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1619-L1620` (`wireguard_peer_qr "$2"`). Confere.
- **Chamadores reais e ordem:** Botão `📱 Ver QR Code` (`src/modules/vpn.js:L376-L390`).
- **Auditoria de engenharia:** **BUG P1 — Modal travado em erro (`L6B-P1-21`):** Na `L380`, abre `ui.showModal('Carregando QR Code', [E('p', {}, ['Lendo dados do cliente…'])])` **sem botão Fechar**. Se `wireguard-peer-qr` falhar (`qrRes.code !== 0`, erro de rede ou `JSON.parse`), o `.catch()` (`L386-L388`) exibe apenas `ui.addNotification` **sem chamar `ui.hideModal()`**, deixando o usuário preso no modal `"Carregando QR Code"`! Além disso passa `p.name` para `showWireGuardQrModal` (`L6B-P0-05`).
- **Confronto com upstream:** `LuCI.ui.showModal` / `hideModal` (`ui.js:L3956-L3985`).
- **Sugestão (`L6B-P1-21`):** Chamar `ui.hideModal()` (ou reabrir `self.showWireGuardModal()`) no `.catch()` (`L386-L388`):
  - **Antes (`L386-L388`):**
    ```js
    }).catch(function(e){
        ui.addNotification(null, E('p', {}, [e.message]), 'danger');
    });
    ```
  - **Depois:**
    ```js
    }).catch(function(e){
        ui.hideModal();
        ui.addNotification(null, E('p', {}, [e.message]), 'danger');
    });
    ```
  - **Impacto:** Impede travamento da interface quando falha a leitura do QR Code.

### `showWireGuardModal > deletePeerBtn.click()` (`src/modules/vpn.js:L394-L412`) — Nota: D
- **O que faz e papel arquitetural:** Abre modal de confirmação para excluir o par WireGuard e, ao confirmar, chama `wireguard-peer-delete <public_key>`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-peer-delete', p.public_key]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1616-L1617` (`wireguard_peer_delete "$2"`). Confere.
- **Chamadores reais e ordem:** Botão `Excluir` do card do peer (`src/modules/vpn.js:L391-L413`).
- **Auditoria de engenharia:** **BUG P0 — Stored XSS via título de `ui.showModal` (`L6B-P0-05`):** Na `L395`: `ui.showModal('Excluir ' + p.name, [...])` passa `p.name` (lido de `uci get network.<sec>.description` em `vpn.sh:L395`) como string crua para `ui.showModal` -> `dom.create('h4', {}, title)` -> `h4.innerHTML = title` (`openwrt/luci` `ui.js:L3961` + `luci.js:L1330`)! Qualquer HTML/event handler em `description` executa código arbitrário no painel admin ao clicar em "Excluir".
- **Confronto com upstream:** `LuCI.ui.showModal` (`openwrt-24.10`, `ui.js:L3956-L3961`) e `LuCI.dom.append` (`luci.js:L1315-L1333`).
- **Sugestão (`L6B-P0-05`):**
  - **Antes (`L395`):** `ui.showModal('Excluir ' + p.name, [`
  - **Depois:** `ui.showModal(E('span', {}, ['Excluir ' + String(p.name || '')]), [`
  - **Impacto:** Elimina Stored XSS administrativo na confirmação de exclusão de peer WireGuard.

### `showWireGuardModal > copyServerPubKeyBtn.click()` (`src/modules/vpn.js:L430-L434`) — Nota: C
- **O que faz e papel arquitetural:** Copia `status.public_key` do servidor WireGuard para a área de transferência.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `Copiar` (`src/modules/vpn.js:L427-L435`).
- **Auditoria de engenharia:** **BUG P1 — Crash garantido em HTTP + sem `.catch()` (`L6B-P1-20`):** Chama `navigator.clipboard.writeText(status.public_key || '').then(...)` sem verificar `navigator.clipboard` e sem fallback nem `.catch()`. Em acesso HTTP LAN (`http://192.168.1.1`), dispara `TypeError` não tratado e não copia nada!
- **Confronto com upstream:** MDN `Clipboard.writeText()` (https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText).
- **Sugestão (`L6B-P1-20`):** Extrair helper `copyTextSafe(str)` com check `navigator.clipboard && navigator.clipboard.writeText` + fallback `<textarea>` temporário + `execCommand('copy')` + notificação de falha caso ambos falhem.
  - **Antes (`L430-L434`):** `navigator.clipboard.writeText(status.public_key || '').then(...);`
  - **Depois:** Reutilizar `copyTextSafe(status.public_key || '', 'Chave pública copiada!')`.
  - **Impacto:** Restaura cópia da chave pública em HTTP LAN.

### `showWireGuardClientModal()` (`src/modules/vpn.js:L449-L987`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `wireguard-client-status` (e `wireguard-client-conf-get` em modo edição) e exibe ou o painel de controle do túnel cliente (`wgclient`) ou o formulário de importação/edição de arquivo `.conf` (suportando WireGuard e AmneziaWG) + política de firewall de entrada.
- **Contrato / forma correta de chamar:** `showWireGuardClientModal(isEditing)`. RPCs: `['wireguard-client-status']` (`vpn.sh:L1631`), `['wireguard-client-conf-get']` (`vpn.sh:L1628`). Ambos conferem.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L696, L708, L939, L956, L1103`.
- **Auditoria de engenharia:**
  1. **BUG P1 — Mesmo nó DOM `uploadBtn` inserido em dois lugares, desaparecendo da barra superior (`L6B-P1-22`):** Em `L948`, `const modalButtons = [ uploadBtn, saveBtn ];`. Na `L972`, `uploadBtn` é inserido no container superior (`[ fileInput, uploadBtn, fileNotice ]`), e na `L978`, o **mesmo nó** `uploadBtn` dentro de `modalButtons` é passado ao rodapé (`E('div', {class:'right'}, modalButtons)`). Conforme a especificação DOM (`Node.appendChild`), inserir um nó já conectado **MOVE** o nó em vez de cloná-lo — removendo o botão "Carregar Arquivo .conf" da barra superior de arquivo e duplicando-o no rodapé ao lado de "Salvar e Conectar"!
  2. **Uso de `escape()`/`unescape()` legados/depreciados (`L474, L917` — `L6B-P2-11`):** Usa `decodeURIComponent(escape(window.atob(...)))` e `window.btoa(unescape(encodeURIComponent(...)))` em vez de `TextDecoder`/`TextEncoder`.
  3. Demais defeitos nos sub-handlers (`L673` clipboard crash `L6B-P1-20`, `L770` sem limite de tamanho em `FileReader`).
- **Confronto com upstream:** MDN `Node.appendChild` (https://developer.mozilla.org/en-US/docs/Web/API/Node/appendChild — *"If the given child is a reference to an existing node in the document, appendChild() moves it from its current position to the new position"*); MDN `escape()` / `unescape()` (https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/escape, https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/unescape — marcados como Deprecated).
- **Sugestão (`L6B-P1-22`, `L6B-P2-11`):** Remover `uploadBtn` de `modalButtons` na `L948` (mantendo-o apenas na barra superior de upload em `L972`) e migrar base64 UTF-8 para `TextEncoder`/`TextDecoder`:
  - **Antes (`L947-L950`):**
    ```js
    const modalButtons = [
        uploadBtn,
        saveBtn
    ];
    ```
  - **Depois:**
    ```js
    const modalButtons = [
        saveBtn
    ];
    ```
  - **Impacto:** Mantém o botão "Carregar Arquivo .conf" na posição projetada ao lado do indicador `fileNotice` sem mover o elemento para o rodapé.

### `showWireGuardClientModal > buildWgClientAccessControls()` (`src/modules/vpn.js:L484-L572`) — Nota: S
- **O que faz e papel arquitetural:** Constrói o seletor de política de entrada pelo túnel VPN (`admin`, `isolated`, `ranges`, `full_lan`), campo de faixas CIDR e botão opcional de salvamento imediato.
- **Contrato / forma correta de chamar:** `buildWgClientAccessControls(initialMode, initialRanges, showInstantSaveBtn)` -> `{ box, getMode, getRanges }`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L738, L756`.
- **Auditoria de engenharia:** Boa reutilização entre modo status e modo importação; DOM seguro (`E()` em arrays).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `showWireGuardClientModal > syncHint()` (`src/modules/vpn.js:L515-L526`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o texto explicativo e visibilidade do input de faixas CIDR conforme o modo de acesso selecionado.
- **Contrato / forma correta de chamar:** Sem parâmetros.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L527-L528`.
- **Auditoria de engenharia:** Usa `textContent` e `style.display`, limpo.
- **Confronto com upstream:** API DOM padrão.

### `showWireGuardClientModal > applyAccessBtn.click()` (`src/modules/vpn.js:L543-L562`) — Nota: S
- **O que faz e papel arquitetural:** Valida preenchimento de faixas quando `mode === 'ranges'` e aplica a política de firewall via `wireguard-client-access-set <mode> <ranges>`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-client-access-set', selMode, selRanges]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1625-L1626` (`wireguard_client_access_set "$2" "$3"`). Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L540-L563`.
- **Auditoria de engenharia:** Desabilita botão, valida `res.code` e restaura label em sucesso/erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `showWireGuardClientModal > copyClientPubKeyBtn.click()` (`src/modules/vpn.js:L673-L677`) — Nota: C
- **O que faz e papel arquitetural:** Copia `status.public_key` do servidor remoto do cliente WireGuard.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L670-L678`.
- **Auditoria de engenharia:** **BUG P1 — Mesmo crash em HTTP de `L431` (`L6B-P1-20`):** Chama `navigator.clipboard.writeText(status.public_key)` sem check de existência nem fallback nem `.catch()`.
- **Confronto com upstream:** MDN `Clipboard.writeText()` (https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText).
- **Sugestão (`L6B-P1-20`):** Usar helper `copyTextSafe(status.public_key, 'Chave pública copiada!')`.

### `showWireGuardClientModal > toggleBtn.click()` (`src/modules/vpn.js:L685-L701`) — Nota: A
- **O que faz e papel arquitetural:** Pausa ou conecta o túnel `wgclient` via `wireguard-client-toggle 0|1`, atualiza capabilities e reabre o modal de status após 800ms.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-client-toggle', '0'|'1']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1634`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L682-L702`.
- **Auditoria de engenharia:** Valida `res.code`, trata `reloadAfterExpectedDisconnect`. Detalhe menor: `setTimeout(..., 800)` em `L696` reabre o modal mesmo se o usuário tiver aberto outro modal ou saído da tela nesse intervalo (mitigável checando se nenhum outro modal foi aberto).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `showWireGuardClientModal > editBtn.click()` (`src/modules/vpn.js:L707-L709`) — Nota: S
- **O que faz e papel arquitetural:** Reabre o modal do cliente WireGuard em modo edição (`isEditing = true`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L704-L710`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `showWireGuardClientModal > deleteBtn.click()` (`src/modules/vpn.js:L715-L735`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal de confirmação destrutiva antes de excluir a interface `wgclient` e suas regras de firewall.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L712-L736`.
- **Auditoria de engenharia:** Confirmação explícita com texto claro antes de excluir.
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`).

### `showWireGuardClientModal > confirmDeleteClientBtn.click()` (`src/modules/vpn.js:L722-L731`) — Nota: S
- **O que faz e papel arquitetural:** Executa `wireguard-client-delete` e sincroniza o painel via `triggerImmediateRefresh`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-client-delete']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1637`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L720-L732`.
- **Auditoria de engenharia:** Valida `delRes.code`, trata `reloadAfterExpectedDisconnect` e exibe erro em modal.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `showWireGuardClientModal > fileInput.change()` (`src/modules/vpn.js:L770-L780`) — Nota: B
- **O que faz e papel arquitetural:** Lê arquivo `.conf`/`.txt` selecionado localmente via `FileReader.readAsText(f)` e preenche `confTextarea`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L766-L781`.
- **Auditoria de engenharia:** Não limita `f.size` antes de `reader.readAsText(f)` (`L6B-P2-12`): selecionar acidentalmente um arquivo grande (vários MB) congela a aba em `parseConf()` e falha em `fs.exec` por limite `ARG_MAX` do kernel ao passar base64 na linha de comando!
- **Confronto com upstream:** MDN `FileReader.readAsText` (https://developer.mozilla.org/en-US/docs/Web/API/FileReader/readAsText).
- **Sugestão (`L6B-P2-12`):** Recusar arquivos > 64 KB (`if (f.size > 65536) { ui.addNotification(...); return; }`):
  - **Antes (`L772`):**
    ```js
    if(!f) return;
    ```
  - **Depois:**
    ```js
    if (!f) return;
    if (f.size > 65536) {
        ui.addNotification(null, E('p', {}, ['Arquivo .conf muito grande (máx. 64 KB).']), 'warning');
        return;
    }
    ```
  - **Impacto:** Protege contra travamento de UI e estouro de `ARG_MAX` no roteador.

### `showWireGuardClientModal > reader.onload()` (`src/modules/vpn.js:L774-L778`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `confTextarea.value` com o texto lido, atualiza `fileNotice.textContent` e chama `updatePreview()`.
- **Contrato / forma correta de chamar:** Callback `FileReader.onload(evt)`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L774`.
- **Auditoria de engenharia:** Usa `textContent` para `f.name` (sem XSS mesmo com nome de arquivo contendo HTML).
- **Confronto com upstream:** MDN `Node.textContent` (https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent).

### `showWireGuardClientModal > parseConf()` (`src/modules/vpn.js:L789-L819`) — Nota: S
- **O que faz e papel arquitetural:** Faz parsing linha a linha de configuração WireGuard/AmneziaWG INI extraindo presença de `PrivateKey`/`PublicKey`, `Address`, `Endpoint`, `AllowedIPs`, `DNS` e parâmetros anti-DPI (`Jc..H4`).
- **Contrato / forma correta de chamar:** `parseConf(text)` -> `Object`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L822, L909`.
- **Auditoria de engenharia:** Ignora comentários `#`/`;`, trata CRLF via `.trim()`, sem regex vulnerável a ReDoS.
- **Confronto com upstream:** Formato `wg-quick` / AmneziaWG INI.

### `showWireGuardClientModal > updatePreview()` (`src/modules/vpn.js:L821-L887`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza pré-visualização estruturada e checklist de validação do `.conf` dentro de `previewContainer`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `confTextarea.value`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L777, L889, L890`.
- **Auditoria de engenharia:** Usa `previewContainer.innerHTML = ''` (string vazia constante — seguro) seguido apenas de `E(..., [valor])` com arrays (zero XSS mesmo com `.conf` malicioso contendo `<script>`).
- **Confronto com upstream:** `LuCI.dom.append` (`luci.js:L1315-L1321`).

### `showWireGuardClientModal > uploadBtn.click()` (`src/modules/vpn.js:L895-L897`) — Nota: S
- **O que faz e papel arquitetural:** Dispara o seletor nativo de arquivos no `<input type="file">` oculto.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L892-L898`.
- **Auditoria de engenharia:** Delegação simples (lembrando bug de posicionamento do próprio `uploadBtn` em `L948/L972`, `L6B-P1-22`).
- **Confronto com upstream:** API DOM padrão.

### `showWireGuardClientModal > saveBtn.click()` (`src/modules/vpn.js:L903-L944`) — Nota: A
- **O que faz e papel arquitetural:** Valida o `.conf`, codifica em Base64 UTF-8 e envia `wireguard-client-import <b64> <mode> <ranges>`, atualizando capabilities e reabrindo o status após 1,2s.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['wireguard-client-import', b64, chosenMode, chosenRanges]` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1622-L1623` (`wireguard_client_import "$2" "$3" "$4"`). Ordem e tipos conferem.
- **Chamadores reais e ordem:** Botão `⚡ Salvar e Conectar` (`src/modules/vpn.js:L900-L945`).
- **Auditoria de engenharia:** Valida campos obrigatórios e `ranges`, checa `saveRes.code`, trata `reloadAfterExpectedDisconnect`. Usa `unescape()` depreciado na `L917` (`L6B-P2-11`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), MDN `unescape()`.
- **Sugestão:** Substituir `window.btoa(unescape(encodeURIComponent(raw)))` por codificação com `TextEncoder`.

### `showWireGuardClientModal > backToStatusBtn.click()` (`src/modules/vpn.js:L956`) — Nota: S
- **O que faz e papel arquitetural:** Retorna da tela de edição de `.conf` para o modal de status do cliente WireGuard.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `Voltar ao Status` (`src/modules/vpn.js:L953-L957`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `wireguardCard()` (`src/modules/vpn.js:L988-L1139`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza o card expansível de WireGuard VPN (status Cliente VPN + Servidor Local, endpoint, contagem de pares, autostart no boot e botões de gestão).
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2196`.
- **Auditoria de engenharia:** Construção 100% segura via `E()` com arrays, `rel="noopener noreferrer"` no link externo LuCI, touch targets `>= 40px` nos botões.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `wireguardCard > wgInput.change()` (`src/modules/vpn.js:L1076-L1088`) — Nota: A
- **O que faz e papel arquitetural:** Alterna autostart no boot do WireGuard via `wireguard-autostart-toggle 0|1`, revertendo em falha.
- **Contrato / forma correta de chamar:** Handler `change(ev)`; RPC `['wireguard-autostart-toggle', '0'|'1']` -> `equipe-dashboard-control:L312` -> `vpn.sh:L1611`. Confere.
- **Chamadores reais e ordem:** `src/modules/vpn.js:L1073-L1089`.
- **Auditoria de engenharia:** Mesmo ponto menor de `zerotierCard > ztInput.change`: não desabilita `input` durante o `fs.exec`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão:** Setar `input.disabled = true` durante a chamada e restaurar em `.finally()`.

---

## Achados da Parte 1

| ID | Sev | arquivo:linhas | Resumo | Referência |
|---|---|---|---|---|
| `L6B-P0-01` | **P0** | `src/modules/adblock.js:L828` (vs `adblock.sh:L1024-L1051, L1257`) | Deslocamento de argumentos em `adblock-enable` modo `cloud`: `prot` vai para `cache_mb`, `par` para `protection`, **`ss` (SafeSearch) vai para `parental`** e `prov` para `safesearch`, quebrando Controle Parental na 1ª ativação em nuvem. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) (`openwrt-24.10` `fs.js:L268-L276`) |
| `L6B-P0-02` | **P0** | `src/modules/ezsetup.js:L606-L615, L619, L680` | `saveDraft()` engole erros no `.catch()` resolvendo `undefined`; `applySetup()` e `installModules()` prosseguem abrindo modal e aplicando o rascunho **antigo** mesmo quando `ez-setup-save` falhou. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) (`fs.js:L268-L276`) |
| `L6B-P0-03` | **P0** | `src/modules/starlink.js:L3-L10` + `src/modules/render.js:L476` | Quebra de contrato: `render.js:L476` chama `this.starlinkCard(data)` (`fetchData()`), mas `starlinkCard` lê `data.features.speedify` e `data.detectionData.interfaces` (ambos `undefined`), mantendo `starlinkWans = []` e `starlinkDetected = false` sempre — painel de antenas e alinhamento 3D 100% mortos. | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) (`luci.js:L1886-L1931`) |
| `L6B-P0-04` | **P0** | `src/modules/starlink.js:L488, L618` (vs `starlink.sh:L381`) | Opção `email_interval='0'` ("Desativado") é silenciosamente ignorada pelo backend (`valid_uint_range "$value" 1 10080 && uci set ...`), retornando `ok` e mantendo envio periódico ativo. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) (`fs.js:L268-L276`) |
| `L6B-P0-05` | **P0** | `src/modules/vpn.js:L235, L395` (vs `vpn.sh:L395`) | Stored XSS administrativo: `ui.showModal('Conectar Cliente: ' + peerName)` e `ui.showModal('Excluir ' + p.name)` injetam `description` UCI cru em `h4.innerHTML` (`LuCI.ui.showModal` -> `dom.create('h4', {}, title)` -> `DOM.append` string). | [LuCI.ui](https://openwrt.github.io/luci/jsapi/luci/ui) (`ui.js:L3956-L3961`), [LuCI.dom](https://openwrt.github.io/luci/jsapi/luci/dom) (`luci.js:L1315-L1333`), [MDN innerHTML](https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML) |
| `L6B-P1-01` | **P1** | `src/modules/adblock.js:L189, L222` | Cookie de sessão administrativa `agh_session` gravado via JS por 1 ano (`max-age=31536000`), sem flag `Secure` sob HTTPS e sem validar caracteres do token. | [MDN Document.cookie](https://developer.mozilla.org/en-US/docs/Web/API/Document/cookie) |
| `L6B-P1-02` | **P1** | `src/modules/adblock.js:L822-L828` (vs `adblock.sh:L833, L835, L1033, L1035`) | Esvaziar blacklist/whitelist na UI envia `''`, mas backend usa `${10:-__KEEP_EXISTING__}` e `${12:-__KEEP_EXISTING__}`, tornando impossível limpar todas as regras pela UI. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P1-03` | **P1** | `src/modules/ezsetup.js:L265, L274` | Senha Wi-Fi (`saved.main_key`) exposta em texto plano no `placeholder` e no `<small>` visível abaixo do campo `type="password"`, anulando o mascaramento. | [LuCI.dom](https://openwrt.github.io/luci/jsapi/luci/dom) |
| `L6B-P1-04` | **P1** | `src/modules/ezsetup.js:L580-L581, L586-L589` | `mbpsToKbps()` retorna `null` para valores negativos/inválidos (gerando literal `'null'`) e `'0'` para `0`, ambos rejeitados por `ezsetup.sh:L1451, L1495` (`exit 2`). | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P1-05` | **P1** | `src/modules/ezsetup.js:L848` | RegExp literal `/Backup:\\s*(\\S+)/` duplamente escapada busca `\s` e `\S` literais, nunca casando com `Backup: <path>` de `ezsetup.sh:L196`. | [MDN RegExp](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp) |
| `L6B-P1-06` | **P1** | `src/modules/lifecycle.js:L39, L64` + `src/modules/starlink.js:L193-L200` | Credenciais Starlink (`resend_api_key` e `smtp_pass`) retornadas em `features` são gravadas em texto claro em `sessionStorage['ark_caps']` e `window._arkCapabilities`. | [MDN sessionStorage](https://developer.mozilla.org/en-US/docs/Web/API/Window/sessionStorage) |
| `L6B-P1-07` | **P1** | `src/modules/lifecycle.js:L57` (vs `ezsetup.sh:L1856`) | `fetchCapabilities(true)` envia `['features']` sem `'force'`, podendo receber snapshot obsoleto de até 20s do cache `/tmp/ark-features.cache`. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P1-08` | **P1** | `src/modules/lifecycle.js:L237, L288, L589-L592` + `render.js:L2145` | `#ex-device-details` nasce `open: true`, fazendo `devicesExpanded()` retornar `true` em TODAS as abas: força polling de 2s com 4–6 forks de shell por ciclo (`system-hardware-info`, `nlbwmon-action`, `device-stations`, `ping`, `mwan-status-fast`). | [LuCI.fs](https://openwrt.github.io/luci/jsapi/luci/fs), [LuCI.poll](https://openwrt.github.io/luci/jsapi/luci/poll) |
| `L6B-P1-09` | **P1** | `src/modules/lifecycle.js:L730` | Lê `data.systemInfo.uptime` (chave inexistente; correto é `data.system.uptime`), mantendo uptime do card Uplink em modo AP sempre em `0m`. | [LuCI.rpc](https://openwrt.github.io/luci/jsapi/luci/rpc) |
| `L6B-P1-10` | **P1** | `src/modules/lifecycle.js:L912, L914, L917` | Lê `data.equipeDashboardConfig.settings`/`ipv6` sem `.values` (sempre `undefined`), silenciando `#ex-qos-clat-warning` e overrides de `gaming_ports`/`packet_steering`. | [LuCI.rpc](https://openwrt.github.io/luci/jsapi/luci/rpc) |
| `L6B-P1-11` | **P1** | `src/modules/speedify.js:L127-L138` | `toggleSpeedifyPower` desliga túnel ativo sem confirmação e não trata `reloadAfterExpectedDisconnect` no `.catch()`, gerando erro falso na troca de rotas. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P1-12` | **P1** | `src/modules/speedify.js:L430-L432` | Botão `Encerrar daemon` ignora `r.code` de `speedify-power 0`, declarando sucesso e recarregando a página mesmo quando o comando falha. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) (`fs.js:L268-L276`) |
| `L6B-P1-13` | **P1** | `src/modules/speedtest.js:L112-L115, L133-L136, L369-L385` | Vazamento permanente de `MutationObserver` e `document.addEventListener('keydown', escAbortListener, true)` ao clicar em `Trocar WAN` ou `Aplicar limites no SQM` (transição síncrona de modal mantém `modal-overlay-active`). | [LuCI.ui](https://openwrt.github.io/luci/jsapi/luci/ui) (`ui.js:L3956`), [MDN MutationObserver](https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver) |
| `L6B-P1-14` | **P1** | `src/modules/speedtest.js:L161-L290` | `showEmbedSpeedtest(targetWan)` exibe selo da WAN selecionada (`WAN2`), mas executa `fetch()` no navegador (sujeito ao roteamento padrão WAN1) e aplica o valor resultante no SQM da `targetWan`. | [MDN AbortController](https://developer.mozilla.org/en-US/docs/Web/API/AbortController) |
| `L6B-P1-15` | **P1** | `src/modules/speedtest.js:L200-L239, L258-L288` | Fase de Download não aborta os 10 streams `fetch` de 50 MB ao encerrar os 7s, competindo com a fase de Upload; `downInterval`/`upInterval` não têm `clearInterval` no `finally`. | [MDN AbortController](https://developer.mozilla.org/en-US/docs/Web/API/AbortController), [MDN setInterval](https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval) |
| `L6B-P1-16` | **P1** | `src/modules/speedtest.js:L424-L432` | `pollSpeedtest` faz fork de shell a cada 2s por até 10 min (`attempt <= 300`) mesmo quando backend retorna `idle`, sem `.catch()` nem checagem de desmontagem. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P1-17` | **P1** | `src/modules/starlink.js:L769-L771` | `fs.exec_direct(..., 'json', false, true)` passa 5º argumento inexistente e testa `r.code` sobre retorno `res.json()` (que não possui `{code, stdout, stderr}`), exibindo `SyntaxError` bruto em falha. | [LuCI.fs.exec_direct](https://openwrt.github.io/luci/jsapi/luci/fs) (`openwrt-24.10` `fs.js:L135-L145, L405-L426`) |
| `L6B-P1-18` | **P1** | `src/modules/starlink.js:L784-L785` | Erro em `readStarlinkTelemetry` durante ajuste ao vivo não chama `stopStarlinkAlignment()`, deixando botão preso em `"Finalizar ajuste"` e estado `starlinkTelemetryActive=true` sem timer ativo. | [MDN setInterval](https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval) |
| `L6B-P1-19` | **P1** | `src/modules/vpn.js:L196` | `qrContainer.innerHTML = qrSvg` injeta SVG cru diretamente no DOM sem sanitização ou isolamento em `<img src="data:image/svg+xml;...">`. | [MDN innerHTML](https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML) |
| `L6B-P1-20` | **P1** | `src/modules/vpn.js:L225, L431, L674` | `navigator.clipboard.writeText(...)` chamado sem checagem de existência: lança `TypeError` síncrono sobre HTTP LAN (`http://192.168.x.x`), impedindo o fallback em `L225` e quebrando totalmente os botões Copiar de `L431` e `L674`. | [MDN Clipboard.writeText](https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText) |
| `L6B-P1-21` | **P1** | `src/modules/vpn.js:L380-L388` | Falha em `wireguard-peer-qr` não fecha o modal `"Carregando QR Code"` (que não tem botão Fechar), prendendo a interface. | [LuCI.ui.hideModal](https://openwrt.github.io/luci/jsapi/luci/ui) (`ui.js:L3982`) |
| `L6B-P1-22` | **P1** | `src/modules/vpn.js:L948, L972, L978` | Mesmo nó DOM `uploadBtn` inserido na barra de arquivo (`L972`) e no rodapé (`L978`): `appendChild` move o botão, deixando a barra superior sem botão de upload. | [MDN Node.appendChild](https://developer.mozilla.org/en-US/docs/Web/API/Node/appendChild) |
| `L6B-P2-01` | **P2** | `src/modules/adblock.js:L270-L360` + `speedify.js:L188-L261` | Duplicação completa do modal destrutivo com countdown de 5s + armadilha `document.contains(confirmBtn)` pós-`ui.hideModal()` (limitado a 5s). | [LuCI.ui.hideModal](https://openwrt.github.io/luci/jsapi/luci/ui) (`ui.js:L3982-L3985`) |
| `L6B-P2-02` | **P2** | `src/modules/ezsetup.js:L669-L677, L695-L701` | Função `pollSetupModules` morta; chamada duplicada inline em `installModules`. | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) |
| `L6B-P2-03` | **P2** | `src/modules/ezsetup.js:L712-L720` | `reset` ("Apagar rascunho") executa `ez-setup-reset` sem confirmação e sem checar `r.code`. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P2-04` | **P2** | `src/modules/ezsetup.js:L821`, `lifecycle.js:L150`, `speedtest.js:L390-L446` | Métodos órfãos sem chamadores ativos na UI (`showArkCleanup`, `switchProfile`, família server-side `speedtest.js:L390-L446`) inflando `overview.js`. | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) |
| `L6B-P2-05` | **P2** | `src/modules/lifecycle.js:L747` | Quando offline, pill global exibe `"SEM INTERNET ATIVA"` pela concatenação incondicional `active + ' ATIVA'`. | [MDN Node.textContent](https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent) |
| `L6B-P2-06` | **P2** | `src/modules/speedify.js:L38-L45` | `pairSpeedify` cria `<a href="">` e `window.open(url, '_blank', 'noopener')` sem validar `^https?://` nem `noreferrer`. | [MDN Window.open](https://developer.mozilla.org/en-US/docs/Web/API/Window/open) |
| `L6B-P2-07` | **P2** | `src/modules/starlink.js:L233-L261` | `pollStarlinkTestEmail` continua 30 polls (45s) em `status === 'idle'` e sem checar `btn.isConnected`. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P2-08` | **P2** | `src/modules/starlink.js:L736` | Dispara `starlink-telemetry-status` (fork de shell) no boot mesmo quando Starlink está oculto e desativado. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) |
| `L6B-P2-09` | **P2** | `src/modules/starlink.js:L760` + `lifecycle.js:L223` | Listeners `visibilitychange`/`pagehide` do alinhamento Starlink não usam `AbortSignal` nem `_stopLifecycleTimers()` chama `stopStarlinkAlignment()`. | [MDN addEventListener](https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener) |
| `L6B-P2-10` | **P2** | `src/modules/vpn.js:L260` | `nextIp = '10.14.0.' + (peers.length + 2)` colide com IP existente após excluir um par intermediário. | [MDN RegExp](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp) |
| `L6B-P2-11` | **P2** | `src/modules/vpn.js:L474, L917` | Uso das funções depreciadas `escape()` e `unescape()` para Base64 UTF-8. | [MDN escape](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/escape), [MDN unescape](https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/unescape) |
| `L6B-P2-12` | **P2** | `src/modules/vpn.js:L770-L780` | `FileReader.readAsText(f)` sem verificação de tamanho máximo do arquivo `.conf` antes de serializar para argumento CLI. | [MDN FileReader.readAsText](https://developer.mozilla.org/en-US/docs/Web/API/FileReader/readAsText) |

---

## Referências consultadas (Parte 1)

- LuCI JS API — `LuCI.view`: https://openwrt.github.io/luci/jsapi/luci/view
- LuCI JS API — `LuCI.dom`: https://openwrt.github.io/luci/jsapi/luci/dom
- LuCI JS API — `LuCI.ui`: https://openwrt.github.io/luci/jsapi/luci/ui
- LuCI JS API — `LuCI.poll`: https://openwrt.github.io/luci/jsapi/luci/poll
- LuCI JS API — `LuCI.fs`: https://openwrt.github.io/luci/jsapi/luci/fs
- LuCI JS API — `LuCI.rpc`: https://openwrt.github.io/luci/jsapi/luci/rpc
- OpenWrt LuCI (`openwrt-24.10`) `luci.js` (`Poll`, `DOM`, `View`): https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js
- OpenWrt LuCI (`openwrt-24.10`) `ui.js` (`showModal`, `hideModal`, `addNotification`): https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js
- OpenWrt LuCI (`openwrt-24.10`) `fs.js` (`exec`, `exec_direct`, `handleCgiIoReply`): https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js
- OpenWrt LuCI (`openwrt-24.10`) `rpc.js`: https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/rpc.js
- MDN `Element.innerHTML`: https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML
- MDN `Element.insertAdjacentHTML`: https://developer.mozilla.org/en-US/docs/Web/API/Element/insertAdjacentHTML
- MDN `Node.textContent`: https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent
- MDN `Node.appendChild`: https://developer.mozilla.org/en-US/docs/Web/API/Node/appendChild
- MDN `Window.setInterval`: https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval
- MDN `EventTarget.addEventListener`: https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener
- MDN `MutationObserver`: https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver
- MDN `AbortController`: https://developer.mozilla.org/en-US/docs/Web/API/AbortController
- MDN `Clipboard.writeText`: https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText
- MDN `Document.execCommand`: https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand
- MDN `Document.cookie`: https://developer.mozilla.org/en-US/docs/Web/API/Document/cookie
- MDN `Window.sessionStorage`: https://developer.mozilla.org/en-US/docs/Web/API/Window/sessionStorage
- MDN `Window.open`: https://developer.mozilla.org/en-US/docs/Web/API/Window/open
- MDN `RegExp`: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/RegExp
- MDN `FileReader.readAsText`: https://developer.mozilla.org/en-US/docs/Web/API/FileReader/readAsText
- MDN `escape()` / `unescape()`: https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/escape , https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/unescape
