# Auditoria Completa ARK Router v2.2.31 — LOTE 6B (Parte 2: SPA `wifi.js`, `system.js`, `network_modals.js`)

## Metadados e Contagem de Funções

- **Escopo:** `src/modules/wifi.js` (3.435 linhas), `src/modules/system.js` (3.814 linhas), `src/modules/network_modals.js` (1.612 linhas).
- **Versão auditada:** `2.2.31` — confirmada em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`), `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`) e `src/core/header.js:L30` (`ARK_BUILD_VERSION = '2.2.31'`). Sem divergência de versão.
- **Arquitetura do bundle:** cada módulo define um objeto `<mod>Methods` concatenado por `scripts/build_frontend_bundle.py` (`network_modals.js:L33`, `wifi.js:L34`, `system.js:L40`) e mesclado em `view.extend(Object.assign({}, lifecycleMethods, ..., renderMethods))`. Verificado em `docs/audit/full-v2.2.31/scratch/lote6b/dup_method_keys.txt` (0 bytes): **zero chaves de método duplicadas** entre módulos.
- **Verificações globais no escopo:**
  - `alert()` / `confirm()` / `prompt()`: **0 ocorrências** nos 3 arquivos (`rg -n "alert\(|confirm\(|prompt\("` -> exit 1).
  - `poll.add` / `poll.remove` / `fs.exec_direct`: **0 ocorrências** nos 3 arquivos (`rg -n "poll\.add|poll\.remove|exec_direct"` -> exit 1).
  - ACL `rpcd` (`root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`): permite `file.exec` em `/usr/sbin/equipe-dashboard-control` (em `write.file`) e métodos ubus em `read.ubus` nos namespaces `file` (`exec`, `read`, `list`), `iwinfo` (`assoclist`, `survey`, `scan`, `freqlist`, `countrylist`, `info`, `txpowerlist`, `phyname`), `luci-rpc` (`getDHCPLeases`, `getHostHints`), `mwan3` (`status`), `network.device` (`status`), `network.interface` (`dump`), `network.wireless` (`status`), `system` (`board`, `info`) e `uci` (`changes`, `get`) — todas as chamadas `fs.exec` e `rpc.declare` usadas nos 3 módulos estão cobertas pela ACL.
- **Comando de contagem oficial utilizado:**
  ```sh
  rg -cP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt \
    src/modules/wifi.js src/modules/system.js src/modules/network_modals.js
  ```
  (Com `-nP -f` para listar todas as linhas exatas. Nota: o padrão oficial de `js_func_pattern.txt` foi corrigido no board `#37` para usar `-f` sem expansão de `\b` e cobrir `L.bind(...)` e chaves de propriedades entre aspas; os handlers anônimos de uma única linha embutidos dentro de `E('button', {..., click: ...})` ou callbacks `addEventListener`/`.then()` são também analisados dentro da ficha do método pai onde vivem, enquanto TODA função capturada pelo regex recebe ficha individual explícita abaixo.)

| Arquivo | Funções encontradas (`rg -cP -f`) | Funções auditadas |
|---|---:|---:|
| `src/modules/wifi.js` | 89 | 89/89 |
| `src/modules/system.js` | 111 | 111/111 |
| `src/modules/network_modals.js` | 40 | 40/40 |
| **Total Parte 2** | **240** | **240/240** |

---

## 1. `src/modules/wifi.js`

`Funções encontradas: 89 | Funções auditadas: 89/89`
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/wifi.js`

### `updateWifi()` (`src/modules/wifi.js:L3-L134`) — Nota: C
- **O que faz e papel arquitetural:** Atualiza o DOM do cartão de Wi-Fi (SSIDs, senhas mascaradas, pílulas de status, canais/larguras/ruído, toggles WED, Wi-Fi 6, WPS, Roaming, TX Balance, usteer e Smart Enhancer) a cada ciclo de atualização do painel.
- **Contrato / forma correta de chamar:** `this.updateWifi(data)` onde `data` é o snapshot retornado por `fetchData()` contendo `wireless`, `wirelessStatus`, `survey2`, `survey5`, `iwInfo2/5/6`, `hardwareInfo`; depende de `this.countries`, `this.capabilities`, `wifiConfig()`, `surveyInfo()`, `getWifiRuntimeState()`, `describeBandWidthRuntime()`, `text()`, `setPill()`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1001` (chamado a cada tick de `update(data)`, a cada 3s por padrão via `scheduleAdaptiveRefresh`), e `src/modules/wifi.js:L1392` (fallback no `.catch` de `changeChannels`).
- **Auditoria de engenharia:** Sem XSS (usa exclusivamente `text()`/`textContent` e `setPill()`). **Defeito de desempenho crítico (`L6B-P1-201`):** na linha `L133` chama incondicionalmente `this.updateWifiEnhancerUI()`, que faz `fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-status'])` — ação **sem cache no dispatcher** (`root/usr/sbin/equipe-dashboard-control:L195-L214`) que faz fork completo de `/bin/sh`, carrega `common.sh`+`logging.sh`+`validation.sh`+`wifi.sh`, roda `df`, `awk`, `apk list -I`/`opkg list-installed` e `hostapd -v` **a cada 3 segundos** mesmo quando a aba Wi-Fi nem está visível. Além disso, `L123-L132` (`L6B-P2-203`) não sincroniza `ex-wifi-mlo-toggle`/`ex-wifi-mlo-summary` (único toggle da seção Wi-Fi omitido do refresh) e ignora `usteerFeat.installing`. Strings de status são hardcoded em PT-BR sem `_t()` (`L6B-P2-206`), dependendo apenas do `MutationObserver` do `translateTree` (falha em textos compostos dinamicamente).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276`) dispara um RPC `ubus file.exec` com fork de processo por invocação (`https://openwrt.github.io/luci/jsapi/luci/fs`); internacionalização OpenWrt LuCI (`https://openwrt.org/docs/guide-developer/luci/i18n`) e MDN `MutationObserver` (`https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`).
- **Sugestão (Nota C):**
  - Problema: fork de shell + `apk`/`opkg` a cada ciclo de `update()` (3s) via `this.updateWifiEnhancerUI()`, além de strings interpoladas sem `_t()` (`L6B-P2-206`).
  - Antes (`src/modules/wifi.js:L125-L133`):
    ```js
    if (usteerToggle && usteerFeat) { usteerToggle.checked = !!usteerFeat.active; }
    if (usteerSum && usteerFeat) { usteerSum.textContent = usteerFeat.active ? 'DAEMON ATIVO (< 1 MB RAM)' : 'INATIVO'; }
    this.updateWifiEnhancerUI();
    ```
  - Depois:
    ```js
    if (usteerToggle && usteerFeat) { usteerToggle.checked = !!(usteerFeat.active && !usteerFeat.installing); }
    if (usteerSum && usteerFeat) {
        usteerSum.textContent = usteerFeat.installing
            ? _t('INSTALANDO EM 2º PLANO...')
            : (usteerFeat.active ? _t('DAEMON ATIVO (< 1 MB RAM)') : _t('INATIVO'));
    }
    if (!this._lastEnhancerSyncAt || (Date.now() - this._lastEnhancerSyncAt) >= 60000) {
        this._lastEnhancerSyncAt = Date.now();
        this.updateWifiEnhancerUI();
    }
    ```
  - Impacto: elimina ~20 forks/min de shell + `apk list -I`/`opkg list-installed` em roteadores embarcados (redução direta de CPU/latência no `rpcd` e `ubus`), evita falso `'DAEMON ATIVO'` durante instalação e garante tradução determinística sem depender do `MutationObserver`.

### `currentWifiChannels()` (`src/modules/wifi.js:L135-L150`) — Nota: A
- **O que faz e papel arquitetural:** Calcula os canais efetivos e flags `auto2`/`auto5`/`auto6` das três bandas combinando UCI `wireless` e `survey2`/`survey5` (com heurística de troca se `survey2` retornar canal >=36).
- **Contrato / forma correta de chamar:** `this.currentWifiChannels()` sem argumentos; lê `this.currentData`, retorna `{ two, five, six, auto2, auto5, auto6 }`.
- **Chamadores reais e ordem:** `showManualChannelsModal` (`src/modules/wifi.js:L1045`) e `analyzeChannels` (`src/modules/wifi.js:L1348`).
- **Auditoria de engenharia:** Função pura sem efeitos colaterais ou XSS. Pequena limitação: `six` passa `null` como survey (`L145`), não lendo canal ativo de 6 GHz quando em modo `auto`.
- **Confronto com upstream:** Usa estrutura padrão retornada por `iwinfo survey` (`src/core/rpc.js:L10`).
- **Sugestão (Nota A):** Passar `surveyInfo(data.survey6)` caso `data.survey6` esteja disponível para refletir o canal real de 6 GHz quando `auto`.

### `changeWifiPassword()` (`src/modules/wifi.js:L152-L182`) — Nota: D
- **O que faz e papel arquitetural:** Abre modal para alterar a senha de uma rede Wi-Fi (`main`/`guest`) e dispara `equipe-dashboard-control wifi <kind> <password>`.
- **Contrato / forma correta de chamar:** `this.changeWifiPassword(kind, ssid)` — `kind` em `'main'|'guest'`, `ssid` string do nome da rede; RPC `['wifi', kind, password]` → `root/usr/sbin/equipe-dashboard-control:L302` → `root/usr/lib/ark/modules/wifi.sh:L590` (`$2`=kind, `$3`=password — argumentos conferem).
- **Chamadores reais e ordem:** **Nenhum chamador ativo encontrado em `src/`** (método legado substituído por `editWifiNetwork`, porém ainda exposto no objeto do view).
- **Auditoria de engenharia:** **XSS real (`L6B-P0-201`):** `L157` executa `ui.showModal('Alterar senha — ' + ssid, ...)`. Em LuCI, `ui.showModal(title, ...)` executa `dom.create('h4', {}, title)` → `dom.append(h4, title)`. Como `title` é uma **string** (e não `[title]`), `LuCI.dom.append` atribui diretamente `node.innerHTML = title`! Um SSID contendo `<img src=x onerror=...>` (válido no padrão IEEE 802.11 — SSID é arbitrário de até 32 bytes) executa JavaScript no contexto autenticado do LuCI. Além disso, o texto em `L158` não usa `_t()` e omite 6 GHz; código morto sem chamadores.
- **Confronto com upstream:** `openwrt/luci` branch `openwrt-24.10`: `ui.js:L3962` (`dom.content(dlg, dom.create('h4', {}, title))`) e `luci.js:L1330-L1333` (`node.innerHTML = \`${children}\`` quando `children` não é Array/Node). URLs: `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`.
- **Sugestão (Nota D):**
  - Problema: XSS via `ssid` cru no título de `ui.showModal`.
  - Antes (`src/modules/wifi.js:L157`):
    ```js
    ui.showModal('Alterar senha — '+ssid,[
    ```
  - Depois:
    ```js
    ui.showModal('Alterar senha — ' + arkEscapeHtml(ssid || ''),[
    ```
  - Impacto: elimina injeção de HTML/JS via SSID malicioso; avaliar remoção do método se confirmado sem uso externo.

### `showAddWifiModal()` (`src/modules/wifi.js:L183-L295`) — Nota: A
- **O que faz e papel arquitetural:** Modal de criação de nova rede Wi-Fi adicional (`extra_*`), permitindo escolher SSID, criptografia, isolamento (`lan`/`guest`), banda (`both`/`2g`/`5g`/`6g`), senha e SSID oculto.
- **Contrato / forma correta de chamar:** `this.showAddWifiModal()`; RPC em `L281`: `['wifi-add', name, (enc === 'none' ? '' : pass), netSelect.value, bandSelect.value, enc, (hiddenAddInput.checked ? '1' : '0')]` → `wifi.sh:L913-L914` (`$2`=new_ssid, `$3`=new_password, `$4`=target_network, `$5`=band_mode, `$6`=new_encryption, `$7`=new_hidden). **Todos os 6 argumentos conferem em ordem e tipo.**
- **Chamadores reais e ordem:** `src/modules/render.js:L553` (`+ Adicionar Rede Wi-Fi`).
- **Auditoria de engenharia:** Validação de tamanho de SSID (1..32) e senha (8..63) antes do RPC; trava botão durante requisição; trata `enc === 'none'`. Falha menor: no `.catch` (`L285-L289`), não chama `reloadAfterExpectedDisconnect()` (ao contrário de `editWifiNetwork:L1038`), embora o `wifi reload` seja atrasado em 2s no backend; vários rótulos hardcoded em PT-BR sem `_t()`. Sem `innerHTML` com dados do usuário (usa apenas strings de `_t()` em `updateEncVisibility`).
- **Confronto com upstream:** `ui.showModal` e `fs.exec` conforme `openwrt/luci` `openwrt-24.10` (`ui.js:L3956`, `fs.js:L268`).
- **Sugestão (Nota A):** Adicionar `if (reloadAfterExpectedDisconnect(e, ...)) return;` no `.catch` de `L285` e envolver os textos fixos em `_t()`.

### `updateEncVisibility()` [em `showAddWifiModal`] (`src/modules/wifi.js:L221-L253`) — Nota: B
- **O que faz e papel arquitetural:** Alterna visibilidade dos campos de senha conforme `encSelect.value` e exibe alertas de compatibilidade PMF/IoT e restrições de 6 GHz.
- **Contrato / forma correta de chamar:** Listener de `change` de `encSelect` e `bandSelect`, e chamada inicial em `L256`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L254-L256`.
- **Auditoria de engenharia:** Usa `encAlert.innerHTML = '<strong>' + _t(...) + '</strong> ' + _t(...) + note6g` (`L241, L245, L249`). Embora todas as strings venham do dicionário interno `_t()` (sem input de usuário direto), construir DOM via `innerHTML` com traduções é prática frágil (um `<` em tradução futura quebra a marcação ou vira XSS via catálogo). Melhor usar `replaceChildren(E('strong', ...), ...)`.
- **Confronto com upstream:** MDN `Element.innerHTML` (`https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`) e `LuCI.dom.create` (`https://openwrt.github.io/luci/jsapi/luci/dom`).
- **Sugestão (Nota B):** Substituir `encAlert.innerHTML = ...` por `encAlert.replaceChildren(E('strong', {}, [_t('...')]), ' ', _t('...'))` para eliminar qualquer sink `innerHTML` desnecessário.

### `toggleWifiNetwork()` (`src/modules/wifi.js:L296-L331`) — Nota: A
- **O que faz e papel arquitetural:** Handler de toggle liga/desliga de uma rede Wi-Fi; exibe modal fail-safe de confirmação quando o usuário tenta desligar a rede `main` para evitar lockout sem fio.
- **Contrato / forma correta de chamar:** `this.toggleWifiNetwork(chk, kind, cfg)` — `chk` checkbox DOM, `kind` (`'main'|'guest'|'<extraId>'`), `cfg` objeto de `wifiConfig`.
- **Chamadores reais e ordem:** `src/modules/render.js:L216`.
- **Auditoria de engenharia:** Excelente proteção anti-lockout com `ui.showModal` para `kind === 'main' && !desired` (`L301-L328`), restaurando `chk.checked = true` até confirmação. Variável `ssidName` em `L298` não é utilizada no corpo do método (dead local). Uso de `ui.showModal` com título estático seguro.
- **Confronto com upstream:** `ui.showModal` (`openwrt-24.10` `ui.js:L3956`).
- **Sugestão (Nota A):** Remover variável não utilizada `ssidName` em `L298` e envolver strings em `_t()`.

### `'click'` [Cancelar em `toggleWifiNetwork`] (`src/modules/wifi.js:L313-L313`) — Nota: A
- **O que faz e papel arquitetural:** Fecha o modal de confirmação de desligamento do Wi-Fi principal sem aplicar mudanças.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Cancelar` em `toggleWifiNetwork`.
- **Chamadores reais e ordem:** DOM click em `src/modules/wifi.js:L313`.
- **Auditoria de engenharia:** Usa `if (window.L && L.ui) L.ui.hideModal();` enquanto o resto do módulo usa `closeModal` (de `formatters.js:L576`, que também atualiza `window._arkTxState.modalOpen`/`modalSeq` e restaura scroll do tema).
- **Confronto com upstream:** `ui.hideModal()` (`openwrt-24.10` `ui.js:L3982`).
- **Sugestão (Nota A):** Trocar por `'click': closeModal` para consistência com o coordenador de modais.

### `'click'` [Confirmar em `toggleWifiNetwork`] (`src/modules/wifi.js:L318-L322`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal de confirmação, desmarca o checkbox e invoca `this._executeWifiToggle(chk, kind, cfg, false)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` do botão `Sim, Desligar Wi-Fi`.
- **Chamadores reais e ordem:** DOM click em `src/modules/wifi.js:L318`.
- **Auditoria de engenharia:** Correto, sem vazamentos nem risco de XSS; delega corretamente a `_executeWifiToggle`.
- **Confronto com upstream:** `L.bind` / `ui.hideModal` conforme `openwrt/luci` `openwrt-24.10`.

### `_executeWifiToggle()` (`src/modules/wifi.js:L332-L363`) — Nota: A
- **O que faz e papel arquitetural:** Envia o RPC `wifi-toggle` ao backend, atualiza a pílula otimisticamente e reverte o estado visual em caso de erro (respeitando desconexão esperada do rádio).
- **Contrato / forma correta de chamar:** `this._executeWifiToggle(chk, kind, cfg, desired)`; RPC `['wifi-toggle', kind, desired ? '1' : '0']` → `wifi.sh:L606-L608` (`$2`=wifi_kind, `$3`=desired_state — argumentos conferem).
- **Chamadores reais e ordem:** `toggleWifiNetwork` (`src/modules/wifi.js:L321, L330`).
- **Auditoria de engenharia:** Seguro contra XSS (usa `textContent` e `E('p', {}, [str])`); desabilita `chk` durante o RPC evitando cliques duplos; trata `reloadAfterExpectedDisconnect`. Nota menor: em `L348` não chama `translateTree`/não usa `_t()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`) e `LuCI.dom.append` com Array (`luci.js:L1318-L1323`, seguro via `createTextNode`).
- **Sugestão (Nota A):** Usar `_t()` na notificação de `L349`.

### `editWifiNetwork()` (`src/modules/wifi.js:L364-L1043`) — Nota: B
- **O que faz e papel arquitetural:** Modal completo de edição de rede Wi-Fi (`main`, `guest` ou `extra_*`): nomes unificados/separados por banda (2.4/5/6 GHz), criptografia unificada/separada, bandas ativas, limite de banda visitante, SSID oculto e exclusão de redes extras.
- **Contrato / forma correta de chamar:** `this.editWifiNetwork(kind, current)`. Dispara dois RPCs:
  1. `['wifi-delete', targetId]` (`L966`) → `wifi.sh:L1003` (`$2`=sec_prefix — confere).
  2. `['wifi-settings', kind, 'split=...', 'ssid=...', 'ssid2=...', 'ssid5=...', 'encryption=...', 'split_enc=...', 'encryption2=...', 'encryption5=...', 'enabled=...', 'hidden=...', 'enable_2g=...', 'enable_5g=...', (opcional 6g/password/guest_download/guest_upload)]` (`L1027-L1038`) → `wifi.sh:L661-L715` (todas as chaves `key=value` existem no `case` de `wifi.sh:L694-L713` — conferem integralmente).
- **Chamadores reais e ordem:** `src/modules/render.js:L228`.
- **Auditoria de engenharia:** Exclusão de rede extra tem confirmação em dois cliques inline (`btnDeleteInitial` → `deleteConfirmBox`, `L946-L988`). **Defeitos encontrados (`L6B-P2-201`):**
  1. Em `L1040`, o título do modal é `(isGuest ? 'Editar rede visitante' : 'Editar rede principal')`, exibindo erroneamente `"Editar rede principal"` quando o usuário edita uma rede adicional (`extra_*`).
  2. Em `L920` vs `L938-L939`: quando `hiddenInput.checked` inicia como `false`, o elemento `.ex-wifi-hidden-tag` **não é criado** (`''`), logo marcar o checkbox nunca exibe a tag `Oculta` (`hiddenRow.querySelector('.ex-wifi-hidden-tag')` retorna `null`).
  3. Complexidade/tamanho excessivo (~680 linhas) com múltiplos `innerHTML` em `renderEncMessage` e `updateEncVisibility`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js`), `LuCI.dom.create` (`https://openwrt.github.io/luci/jsapi/luci/dom`), `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`) conforme `openwrt/luci` `openwrt-24.10`.
- **Sugestão (Nota B):**
  - Antes (`src/modules/wifi.js:L1040`):
    ```js
    ui.showModal((isGuest?'Editar rede visitante':'Editar rede principal'),rows);
    ```
  - Depois:
    ```js
    const modalTitle = isGuest ? _t('Editar rede visitante') : ((kind === 'main') ? _t('Editar rede principal') : _t('Editar rede Wi‑Fi adicional'));
    ui.showModal(modalTitle, rows);
    ```
  - E sempre renderizar `.ex-wifi-hidden-tag` com `style: 'display:' + (hiddenInput.checked ? 'inline' : 'none') + ';...'`.

### `makeEncSelect()` [em `editWifiNetwork`] (`src/modules/wifi.js:L428-L454`) — Nota: S
- **O que faz e papel arquitetural:** Constrói `<select>` de criptografia adaptado por banda (`6g`, `2g`, `5g`, `unified`), restringindo 6 GHz a `sae`/`none`.
- **Contrato / forma correta de chamar:** `makeEncSelect(val, bandType)` — interno de `editWifiNetwork`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L456-L459`.
- **Auditoria de engenharia:** Uso limpo de `E('option', ..., [_t(...)])`, i18n aplicado em todas as opções, sem XSS.
- **Confronto com upstream:** Conformidade IEEE 802.11ax/be 6 GHz (WPA3-SAE/PMF obrigatório no 6 GHz conforme OpenWrt `mac80211.sh` / `hostapd.uc`).

### `updateWifiHints()` [em `editWifiNetwork`] (`src/modules/wifi.js:L484-L518`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o texto de dica do SSID unificado e habilita/desabilita os inputs de SSID por banda conforme checkboxes `band2Input`/`band5Input`/`band6Input`.
- **Contrato / forma correta de chamar:** `updateWifiHints()` — interno de `editWifiNetwork`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L524, L569`.
- **Auditoria de engenharia:** Usa exclusivamente `textContent` e `_t()`; trata ausência de `band6Input`/`ssid6` com guards.
- **Confronto com upstream:** MDN `Node.textContent` (`https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent`).

### `updateBandStates()` [em `editWifiNetwork`] (`src/modules/wifi.js:L520-L525`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza os textos `Ativa`/`Desativada` das chaves de banda e chama `updateWifiHints()`.
- **Contrato / forma correta de chamar:** `updateBandStates()` — interno de `editWifiNetwork`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L534, L542`.
- **Auditoria de engenharia:** Concisa, segura via `textContent` e `_t()`.
- **Confronto com upstream:** MDN `Node.textContent`.

### `validateBandUncheck()` [em `editWifiNetwork`] (`src/modules/wifi.js:L528-L544`) — Nota: A
- **O que faz e papel arquitetural:** Impede que o usuário desmarque todas as frequências de uma rede Wi-Fi, restaurando o último checkbox e exibindo notificação com debounce de 3s.
- **Contrato / forma correta de chamar:** `validateBandUncheck(changedInput)` — interno de `editWifiNetwork`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L546-L548`.
- **Auditoria de engenharia:** Correto; o `setTimeout` de 3s (`L538`) apenas limpa a flag booleana local `bandNotificationActive`, sem reter referências pesadas nem rodar em loop.
- **Confronto com upstream:** `ui.addNotification` (`openwrt-24.10` `ui.js:L4091`).
- **Sugestão (Nota A):** Usar `ui.addTimeLimitedNotification` (`ui.js:L4163`) ou manter como está.

### `updateSplit()` [em `editWifiNetwork`] (`src/modules/wifi.js:L550-L550`) — Nota: S
- **O que faz e papel arquitetural:** Alterna `display` entre `unifiedRow` e `splitRows` conforme `split.checked`.
- **Contrato / forma correta de chamar:** `updateSplit()` — interno de `editWifiNetwork`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L559, L568`.
- **Auditoria de engenharia:** Simples, sem riscos.
- **Confronto com upstream:** API DOM padrão.

### `renderEncMessage()` [em `editWifiNetwork`] (`src/modules/wifi.js:L581-L665`) — Nota: B
- **O que faz e papel arquitetural:** Renderiza explicação contextual de segurança/IoT para cada modo de criptografia e banda dentro de `alertEl`.
- **Contrato / forma correta de chamar:** `renderEncMessage(alertEl, encVal, bandType)`.
- **Chamadores reais e ordem:** `updateEncVisibility` (`src/modules/wifi.js:L735, L745, L746, L748`).
- **Auditoria de engenharia:** **Defeito de higiene DOM (`L6B-P2-202`):** usa `alertEl.innerHTML = '<strong>' + _t(...) + '</strong> ' + _t(...)` em 15 ramos (`L587..L661`). Embora alimentado por strings do catálogo `_t()` (sem input de rede/usuário), viola a boa prática de zero `innerHTML` e força re-parse HTML.
- **Confronto com upstream:** MDN `Element.innerHTML` (`https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`) e `LuCI.dom.content` (`https://openwrt.github.io/luci/jsapi/luci/dom`, `luci.js:L1381`).
- **Sugestão (Nota B):**
  - Antes (`src/modules/wifi.js:L587-L661`):
    ```js
    alertEl.innerHTML = '<strong>' + _t('...') + '</strong> ' + _t('...');
    ```
  - Depois:
    ```js
    alertEl.replaceChildren(E('strong', {}, [_t(title)]), ' ', _t(desc));
    ```
  - Impacto: elimina 15 usos de `innerHTML` e reduz repetição de código (`L6B-P2-202`).

### `updateEncVisibility()` [em `editWifiNetwork`] (`src/modules/wifi.js:L718-L792`) — Nota: B
- **O que faz e papel arquitetural:** Controla visibilidade de criptografia unificada vs. separada por banda, notas 6 GHz, alerta de roaming anti-downgrade (Android/iOS) e visibilidade dos campos de senha.
- **Contrato / forma correta de chamar:** `updateEncVisibility()` — listener de `change` de `encSelect*`, `split`, `splitEnc`, `band6Input`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L762, L794-L797, L806, L808-L810`.
- **Auditoria de engenharia:** `L737` faz `encAlert.innerHTML += note6g` e `L782` usa `splitEncAlertTip.innerHTML = ...` (strings de `_t()`, sem input externo, porém dispensável). Bem-feito o bloco `L754-L778` que usa `E()` corretamente com botões de correção rápida.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).
- **Sugestão (Nota B):** Substituir `L737` e `L782` por `appendChild(E('div', ...))` e `replaceChildren(E('strong', ...), ' ', _t(...))`.

### `click` [fixUnifiedBtn em `editWifiNetwork`] (`src/modules/wifi.js:L759-L763`) — Nota: S
- **O que faz e papel arquitetural:** Ação rápida que uniformiza 2.4 GHz e 5 GHz para `sae-mixed` e re-renderiza os alertas.
- **Contrato / forma correta de chamar:** Callback de clique em `fixUnifiedBtn`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L759`.
- **Auditoria de engenharia:** Direto, sem efeitos colaterais indevidos.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1416`).

### `click` [fixSplitSsidBtn em `editWifiNetwork`] (`src/modules/wifi.js:L769-L772`) — Nota: S
- **O que faz e papel arquitetural:** Ação rápida que ativa `split.checked = true` e dispara `change` para separar SSIDs 2.4/5 GHz.
- **Contrato / forma correta de chamar:** Callback de clique em `fixSplitSsidBtn`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L769`.
- **Auditoria de engenharia:** Correto; dispara `new Event('change')` para propagar aos listeners de `split`.
- **Confronto com upstream:** API DOM `EventTarget.dispatchEvent`.

### `showManualChannelsModal()` (`src/modules/wifi.js:L1044-L1325`) — Nota: A
- **O que faz e papel arquitetural:** Modal de escolha manual de canais 2.4 GHz, 5 GHz (UNII-1/UNII-3/DFS/TDWR) e 6 GHz (PSC UNII-5..8), enviando `channels set <ch2> <ch5> [ch6]`.
- **Contrato / forma correta de chamar:** `this.showManualChannelsModal()`; RPC `['channels', 'set', has2gHw ? ch2Select.value : '', has5gHw ? ch5Select.value : '', (ch6Select.value se 6g)]` (`L1309-L1313`) → `wifi.sh:L1017-L1025` (`$2`=set, `$3`=channel2, `$4`=channel5, `$5`=channel6 — **todos conferem**).
- **Chamadores reais e ordem:** `src/modules/render.js:L1787`.
- **Auditoria de engenharia:** Sem XSS (`textContent` e `E()` com arrays). Desabilita botão durante aplicação. Falha menor: no `.catch` (`L1317-L1321`), não chama `reloadAfterExpectedDisconnect()` (ao mudar canal, o rádio reinicia em 2s e pode derrubar a conexão Wi-Fi do admin); textos longos sem `_t()`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `ui.showModal` (`ui.js:L3956`).
- **Sugestão (Nota A):** Tratar `reloadAfterExpectedDisconnect` no `.catch` de `L1317` e internacionalizar rótulos com `_t()`.

### `updateCh2Note()` [em `showManualChannelsModal`] (`src/modules/wifi.js:L1066-L1081`) — Nota: S
- **O que faz e papel arquitetural:** Exibe recomendação espectral (canais limpos 1/6/11 vs sobrepostos) no seletor 2.4 GHz.
- **Contrato / forma correta de chamar:** Listener de `change` de `ch2Select`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1082-L1083`.
- **Auditoria de engenharia:** Usa `textContent` puro, sem XSS.
- **Confronto com upstream:** MDN `Node.textContent`.

### `updateCh5Note()` [em `showManualChannelsModal`] (`src/modules/wifi.js:L1143-L1172`) — Nota: S
- **O que faz e papel arquitetural:** Exibe avisos de UNII-1, UNII-3, DFS (60s CAC), TDWR (10 min CAC) e limitação 160 MHz nos canais >=132.
- **Contrato / forma correta de chamar:** Listener de `change` de `ch5Select`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1173-L1174`.
- **Auditoria de engenharia:** Seguro via `textContent`; lógica coerente com o backend `wifi.sh:L1061`.
- **Confronto com upstream:** MDN `Node.textContent`.

### `syncMacbookAwdlTip()` [em `showManualChannelsModal`] (`src/modules/wifi.js:L1206-L1210`) — Nota: S
- **O que faz e papel arquitetural:** Mostra ou oculta a dica de `awdl0` (macOS Canal 149 vs 160 MHz) conforme canal 5 GHz selecionado.
- **Contrato / forma correta de chamar:** Listener de `change` de `ch5Select`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1211-L1212`.
- **Auditoria de engenharia:** Apenas manipula `style.display`.
- **Confronto com upstream:** API DOM padrão.

### `updateCh6Note()` [em `showManualChannelsModal`] (`src/modules/wifi.js:L1250-L1265`) — Nota: S
- **O que faz e papel arquitetural:** Exibe nota técnica de canais PSC 6 GHz (UNII-5 Anatel vs UNII-6..8 FCC).
- **Contrato / forma correta de chamar:** Listener de `change` de `ch6Select`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1266-L1267`.
- **Auditoria de engenharia:** Seguro via `textContent`.
- **Confronto com upstream:** MDN `Node.textContent`.

### `analyzeChannels()` (`src/modules/wifi.js:L1326-L1363`) — Nota: A
- **O que faz e papel arquitetural:** Executa `iwinfo.scan` e `iwinfo.freqlist` via ubus nas bandas 2.4/5 GHz, pontua interferência por canal e armazena a sugestão em `this.recommendedChannels`.
- **Contrato / forma correta de chamar:** `this.analyzeChannels(button)` — usa `callScan` e `callFreqList` (`src/core/rpc.js:L11-L12`, cobertos na ACL `iwinfo: ["scan", "freqlist"]`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1761`.
- **Auditoria de engenharia:** Bom uso de `safe(..., {results:[]})` e `Promise.all` (evita rejeição total se uma banda falhar), usa `text()`/`textContent`, restaura o botão no `.finally()`. Ponto menor: no `L1343`, quando `is160Mode` é verdadeiro, permite `[36,40,44,48]` o que está correto (evita 149-161 que não suportam 160 MHz). Strings de resultado sem `_t()`.
- **Confronto com upstream:** `ubus iwinfo scan/freqlist` conforme `openwrt/luci` `rpc.js` (`https://openwrt.github.io/luci/jsapi/luci/rpc`).
- **Sugestão (Nota A):** Usar `_t()` nas mensagens de resultado em `L1353-L1362`.

### `toggleAutoChannels()` (`src/modules/wifi.js:L1364-L1371`) — Nota: A
- **O que faz e papel arquitetural:** Handler do switch "Modo Auto Inteligente" de canais, delegando para `changeChannels('fixed')` ou `changeChannels('auto')`.
- **Contrato / forma correta de chamar:** `this.toggleAutoChannels(toggle)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1776`.
- **Auditoria de engenharia:** Proteção coerente exigindo análise prévia antes de desligar o modo automático. Pequena fragilidade: `this.currentData.wireless` em `L1365` assume `this.currentData` não-nulo (melhor `(this.currentData || {}).wireless`).
- **Confronto com upstream:** N/A (lógica interna SPA).
- **Sugestão (Nota A):** Trocar `this.currentData.wireless` por `(this.currentData && this.currentData.wireless) || {}`.

### `changeChannels()` (`src/modules/wifi.js:L1372-L1394`) — Nota: A
- **O que faz e papel arquitetural:** Modal de confirmação para aplicar canais fixos sugeridos (`channels fixed <ch2> <ch5>`) ou modo automático (`channels auto`).
- **Contrato / forma correta de chamar:** `this.changeChannels(mode)` (`'fixed'|'auto'`); RPC `['channels', 'fixed', ch2, ch5]` ou `['channels', 'auto']` (`L1392`) → `wifi.sh:L1017-L1089` (**argumentos conferem**).
- **Chamadores reais e ordem:** `toggleAutoChannels` (`wifi.js:L1369-L1370`), `render.js:L1788`.
- **Auditoria de engenharia:** Modal com confirmação explícita antes de reiniciar Wi-Fi; trata `reloadAfterExpectedDisconnect`. Falta desabilitar o botão de confirmação durante o `fs.exec` em `L1392` (permite duplo clique até o banner de mutação aparecer).
- **Confronto com upstream:** `ui.showModal`, `fs.exec` (`openwrt-24.10`).
- **Sugestão (Nota A):** Desabilitar `ev.currentTarget` ao clicar em Confirmar e reabilitar no `.catch`.

### `optimizeIot()` (`src/modules/wifi.js:L1395-L1424`) — Nota: A
- **O que faz e papel arquitetural:** Modal para aplicar `wifi-iot-optimize` (desativa taxas legadas 802.11b e aplica proteção IoT em 2.4 GHz).
- **Contrato / forma correta de chamar:** `this.optimizeIot()`; RPC `['wifi-iot-optimize']` (`L1412`) → `wifi.sh:L1391` (`$2` default `'1'` — confere).
- **Chamadores reais e ordem:** **Nenhum chamador ativo em `src/`** (método legado/exposto sem botão no layout atual).
- **Auditoria de engenharia:** Seguro contra XSS; desabilita botão durante o RPC; usa `ui.hideModal` no Cancelar (em vez de `closeModal`) e omite `reloadAfterExpectedDisconnect` no `.catch`.
- **Confronto com upstream:** `ui.showModal`, `fs.exec` (`openwrt-24.10`).
- **Sugestão (Nota A):** Avaliar remoção se morto ou conectar `reloadAfterExpectedDisconnect` e `closeModal`.

### `optimizeDfs()` (`src/modules/wifi.js:L1425-L1454`) — Nota: A
- **O que faz e papel arquitetural:** Modal para ativar 802.11h CSA (`wifi-dfs-optimize`) em 5 GHz.
- **Contrato / forma correta de chamar:** `this.optimizeDfs()`; RPC `['wifi-dfs-optimize']` (`L1442`) → `wifi.sh:L1455` (`$2` default `'1'` — confere).
- **Chamadores reais e ordem:** **Nenhum chamador ativo em `src/`** (método legado).
- **Auditoria de engenharia:** Sem XSS; bug cosmético menor em `L1448`: no `.catch`, restaura `btn.textContent = 'Aplicar otimização'` embora o rótulo original do botão (`L1451`) seja `'Ativar Protocolo'`.
- **Confronto com upstream:** `ui.showModal`, `fs.exec` (`openwrt-24.10`).
- **Sugestão (Nota A):** Corrigir rótulo no `.catch` para `'Ativar Protocolo'` (ou remover se código morto).

### `changeWifiWidth()` (`src/modules/wifi.js:L1455-L1668`) — Nota: A
- **O que faz e papel arquitetural:** Modal de largura de canal (20/40 MHz em 2.4G, 80/160 MHz em 5G, 80/160/320 MHz em 6G) com badge ao vivo obtido via `iwinfo.info` e RPC `wifi-width`.
- **Contrato / forma correta de chamar:** `this.changeWifiWidth()`; RPC `['wifi-width', has2gHw ? w2.value : '', has5gHw ? w5.value : '', (w6.value se 6g)]` (`L1626-L1628`) → `wifi.sh:L1175-L1179` (`$2`=width2, `$3`=width5, `$4`=width6 — **argumentos conferem**).
- **Chamadores reais e ordem:** `src/modules/render.js:L1789`.
- **Auditoria de engenharia:** Excelente cuidado com `badgeEl.isConnected` e `w2TouchedByUser` ao atualizar badges assincronamente via `callWirelessStatus`/`callIwInfo` (`L1640-L1667`), evitando sobrescrever escolha do usuário ou tocar DOM desconectado. Sem XSS (`textContent` + `E()` com array). Ponto menor: `this.capabilities.hardware` em `L1513` sem guard para `this.capabilities` nulo (usar `(this.capabilities && this.capabilities.hardware) || {}`).
- **Confronto com upstream:** `ubus network.wireless.status`, `iwinfo.info`, `fs.exec` (`openwrt-24.10`).
- **Sugestão (Nota A):** Adicionar guard `(this.capabilities && this.capabilities.hardware) || {}` em `L1513`.

### `widthFrom()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1464-L1464`) — Nota: S
- **O que faz e papel arquitetural:** Extrai a largura numérica (`20|40|80|160|320`) de uma string `htmode` (ex.: `HE160` -> `'160'`).
- **Contrato / forma correta de chamar:** `widthFrom(ht)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1516, L1525`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** Nomenclatura `htmode` OpenWrt (`HT20/40`, `VHT80/160`, `HE80/160`, `EHT320`).

### `makeAirBadge()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1471-L1476`) — Nota: S
- **O que faz e papel arquitetural:** Cria o elemento de badge de largura ativa no ar a partir do descriptor `rt`.
- **Contrato / forma correta de chamar:** `makeAirBadge(rt)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1477, L1478, L1560`.
- **Auditoria de engenharia:** Usa `E('div', ..., [rt.modalBadgeText])` (seguro via array).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).

### `select()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1479-L1486`) — Nota: S
- **O que faz e papel arquitetural:** Helper local para montar `<select>` validando que o valor inicial existe nas opções.
- **Contrato / forma correta de chamar:** `select(value, items)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1490, L1527, L1559`.
- **Auditoria de engenharia:** Seguro; usa `selected: ... ? '' : null` compatível com o patch booleano em `header.js:L14`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `updateW2Note()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1495-L1505`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza nota explicativa de 20 MHz vs 40 MHz (`noscan=1`) no 2.4 GHz.
- **Contrato / forma correta de chamar:** Listener de `w2`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1509, L1511, L1660`.
- **Auditoria de engenharia:** Usa `textContent` puro.
- **Confronto com upstream:** MDN `Node.textContent`.

### `updateW5Note()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1529-L1544`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza nota explicativa de 80 MHz vs 160 MHz (incluindo aviso de troca de canal >=132 para canal 36).
- **Contrato / forma correta de chamar:** Listener de `w5`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1545-L1546`.
- **Auditoria de engenharia:** Usa `textContent` puro; coerente com `wifi.sh`.
- **Confronto com upstream:** MDN `Node.textContent`.

### `updateW6Note()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1562-L1574`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza nota explicativa de 80/160/320 MHz em 6 GHz.
- **Contrato / forma correta de chamar:** Listener de `w6`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1575-L1576`.
- **Auditoria de engenharia:** Usa `textContent` puro.
- **Confronto com upstream:** MDN `Node.textContent`.

### `field()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1579-L1579`) — Nota: S
- **O que faz e papel arquitetural:** Embrulha um controle de banda com `<label>`, título e hint.
- **Contrato / forma correta de chamar:** `field(label, node, hint)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1582, L1585, L1588`.
- **Auditoria de engenharia:** Seguro; duplicação menor de padrão `field()` também presente em `showTxPowerModal:L1772` e `network_modals.js:L610`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `syncMacbookWidthTip()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1609-L1611`) — Nota: S
- **O que faz e papel arquitetural:** Exibe dica de `awdl0` quando `w5.value === '160'`.
- **Contrato / forma correta de chamar:** Listener de `w5`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1612-L1613`.
- **Auditoria de engenharia:** Limpa e sem efeitos colaterais.
- **Confronto com upstream:** API DOM padrão.

### `applyAirBadge()` [em `changeWifiWidth`] (`src/modules/wifi.js:L1641-L1645`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza classe e `textContent` de um badge de largura somente se ainda conectado ao DOM (`isConnected`).
- **Contrato / forma correta de chamar:** `applyAirBadge(badgeEl, rt)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1657, L1663, L1664`.
- **Auditoria de engenharia:** Exemplar uso de `badgeEl.isConnected` evitando mutação em modal já fechado.
- **Confronto com upstream:** MDN `Node.isConnected`.

### `showTxPowerModal()` (`src/modules/wifi.js:L1669-L1839`) — Nota: A
- **O que faz e papel arquitetural:** Consulta `iwinfo.txpowerlist` por rádio via ubus, monta presets (Máxima / Balanceada / Baixa) e aplica `wifi-txpower <tx2> <tx5> [tx6]`.
- **Contrato / forma correta de chamar:** `this.showTxPowerModal()`; RPC `['wifi-txpower', val2, val5, (sel6.value)]` (`L1814-L1816`) → `wifi.sh:L1310-L1317` (`$2`=tx2, `$3`=tx5, `$4`=tx6 — **argumentos conferem**).
- **Chamadores reais e ordem:** `src/modules/render.js:L1790`.
- **Auditoria de engenharia:** Sem XSS; fallback decente caso `callTxPowerList` retorne vazio; trata erro na abertura. Ponto menor: o botão de salvar (`L1816-L1825`) não trata `reloadAfterExpectedDisconnect` caso o `wifi reconf` derrube a sessão Wi-Fi, e se o usuário fechar o modal enquanto `Promise.all` está em voo, `L1830` reabre o modal sobre a tela (embora `formatters.js` rastreie `staleModalCallbackDepth` apenas para `fs.exec`, não para `callTxPowerList` ubus).
- **Confronto com upstream:** `iwinfo txpowerlist` (`src/core/rpc.js:L14`, ACL `iwinfo: ["txpowerlist"]`), `ui.showModal` (`ui.js:L3956`).
- **Sugestão (Nota A):** Verificar se o modal de loading ainda está aberto antes de substituir em `L1830`, e adicionar `reloadAfterExpectedDisconnect` no `.catch` de `L1822`.

### `buildOptions()` [em `showTxPowerModal`] (`src/modules/wifi.js:L1701-L1739`) — Nota: S
- **O que faz e papel arquitetural:** Popula `<select>` de dBm/mW a partir da lista real do driver (ou tabela fallback) preservando o valor ativo atual.
- **Contrato / forma correta de chamar:** `buildOptions(list, curVal, is2g)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1741, L1742, L1745`.
- **Auditoria de engenharia:** Seguro via `E('option', ..., [label])`; preserva valor ativo customizado fora da lista.
- **Confronto com upstream:** `iwinfo txpowerlist` retorna `{ results: [{ dbm, mw }] }`.

### `setPreset()` [em `showTxPowerModal`] (`src/modules/wifi.js:L1748-L1752`) — Nota: B
- **O que faz e papel arquitetural:** Aplica valores pré-definidos de potência (dBm) nos seletores de 2.4/5/6 GHz.
- **Contrato / forma correta de chamar:** `setPreset(v2, v5, v6)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1758, L1763, L1768`.
- **Auditoria de engenharia:** Pequena fragilidade: se o driver retornar uma lista real `txpowerlist` que **não contenha exatamente** `15`, `20`, `23`, `12` ou `14` (ex.: placas que só oferecem degraus de 3 dB como `11, 14, 17, 20`), atribuir `sel2.value = '15'` deixa `sel2.value === ''` (nenhuma opção selecionada), enviando `val2 = ''` e não aplicando o ajuste na banda.
- **Confronto com upstream:** Comportamento HTML `<select>.value` quando o valor não existe entre as `<option>`s (seleção fica vazia).
- **Sugestão (Nota B):** Selecionar a opção mais próxima disponível em `sel.options` quando o valor exato do preset não estiver presente na `txpowerlist` do hardware.

### `click` [Preset Máxima em `showTxPowerModal`] (`src/modules/wifi.js:L1758-L1758`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona preset `'auto'` em todas as bandas.
- **Contrato / forma correta de chamar:** Callback de clique do botão `⚡ Máxima do Hardware`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1758`.
- **Auditoria de engenharia:** Chama `ev.preventDefault()` e `setPreset('auto', 'auto', 'auto')` (`'auto'` sempre existe).
- **Confronto com upstream:** API DOM padrão.

### `click` [Preset Balanceada em `showTxPowerModal`] (`src/modules/wifi.js:L1763-L1763`) — Nota: A
- **O que faz e papel arquitetural:** Seleciona preset `15 / 20 / 23 dBm`.
- **Contrato / forma correta de chamar:** Callback de clique do botão `🟡 Balanceada Anti-Sticky`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1763`.
- **Auditoria de engenharia:** Herda a observação de `setPreset()` caso o driver não possua o degrau exato.
- **Confronto com upstream:** API DOM padrão.
- **Sugestão (Nota A):** Resolvido ao ajustar `setPreset()` para buscar o degrau mais próximo.

### `click` [Preset Baixa em `showTxPowerModal`] (`src/modules/wifi.js:L1768-L1768`) — Nota: A
- **O que faz e papel arquitetural:** Seleciona preset `12 / 14 / 15 dBm`.
- **Contrato / forma correta de chamar:** Callback de clique do botão `🟢 Baixa / Apartamento`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1768`.
- **Auditoria de engenharia:** Herda a observação de `setPreset()`.
- **Confronto com upstream:** API DOM padrão.
- **Sugestão (Nota A):** Resolvido ao ajustar `setPreset()`.

### `field()` [em `showTxPowerModal`] (`src/modules/wifi.js:L1772-L1778`) — Nota: S
- **O que faz e papel arquitetural:** Helper local de campo `<label>` para cada banda de potência TX.
- **Contrato / forma correta de chamar:** `field(label, node, hint)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1782, L1785, L1788`.
- **Auditoria de engenharia:** Limpo, seguro via arrays em `E()`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [Salvar em `showTxPowerModal`] (`src/modules/wifi.js:L1809-L1826`) — Nota: A
- **O que faz e papel arquitetural:** Monta `['wifi-txpower', val2, val5, (sel6)]` e executa via `fs.exec`, desabilitando o botão e recarregando após sucesso.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., self)` do botão `Salvar e aplicar`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1809`.
- **Auditoria de engenharia:** Valida `r.code`; captura `btn = ev && ev.currentTarget` sincronamente antes da Promise (correto). Falta apenas `reloadAfterExpectedDisconnect` no `.catch`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), MDN `Event.currentTarget`.
- **Sugestão (Nota A):** Chamar `reloadAfterExpectedDisconnect` no `.catch`.

### `changeCountry()` (`src/modules/wifi.js:L1840-L1950`) — Nota: A
- **O que faz e papel arquitetural:** Modal de domínio regulatório (código ISO-3166), carregando lista de países via `iwinfo.countrylist` com fallback embutido e aplicando `country <code>`.
- **Contrato / forma correta de chamar:** `this.changeCountry()`; RPC `['country', code]` (`L1939`) → `wifi.sh:L2577-L2579` (`$2`=country — **argumento confere**).
- **Chamadores reais e ordem:** `src/modules/render.js:L1768`.
- **Auditoria de engenharia:** Sem XSS (`E('option', ..., [text])`); desabilita botão e trata `reloadAfterExpectedDisconnect`. Nota menor: em `L1925-L1930`, se o usuário já trocou o valor do `<select>` antes de `callCountryList` responder, `populate(res.results)` redefine `select.value = current` (sobrescreve escolha não salva). Além disso, `L1841` lê `this.currentData.wireless` sem guard nulo.
- **Confronto com upstream:** `iwinfo countrylist` (`src/core/rpc.js:L13`, ACL `iwinfo: ["countrylist"]`), `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Preservar `select.value || current` em `populate` e guardar `this.currentData && this.currentData.wireless`.

### `populate()` [em `changeCountry`] (`src/modules/wifi.js:L1843-L1853`) — Nota: A
- **O que faz e papel arquitetural:** Ordena, deduplica e popula as `<option>` do seletor de países.
- **Contrato / forma correta de chamar:** `populate(list)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1919, L1928`.
- **Auditoria de engenharia:** Usa `select.innerHTML = ''` apenas para limpar filhos (seguro, preferível `select.replaceChildren()`), e cria opções via `E()`.
- **Confronto com upstream:** MDN `Element.replaceChildren`.
- **Sugestão (Nota A):** Usar `select.replaceChildren()` e preservar a seleção atual do usuário.

### `toggleWps()` (`src/modules/wifi.js:L1952-L1976`) — Nota: A
- **O que faz e papel arquitetural:** Habilita ou desabilita WPS Push-Button (`wifi-wps-toggle`) atualizando pílula, resumo e estado do botão PBC.
- **Contrato / forma correta de chamar:** `this.toggleWps(chk)`; RPC `['wifi-wps-toggle', desired ? '1' : '0']` (`L1958`) → `wifi.sh:L1575-L1576` (`$2`=state — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L522`.
- **Auditoria de engenharia:** Seguro contra XSS; restaura `chk.checked = !desired` em erro. Ponto menor: ao desativar WPS (`!desired`), se houver um countdown `window._arkWpsInterval` ativo de `triggerWpsPbc`, não limpa o intervalo (o timer continuará reescrevendo o texto do botão PBC até zerar e ao final reabilitará `btn.disabled = false` mesmo com WPS desligado!).
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `Window.clearInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão (Nota A):** Ao desativar (`!desired`), limpar `window._arkWpsInterval` e restaurar o rótulo original do botão PBC.

### `triggerWpsPbc()` (`src/modules/wifi.js:L1978-L2007`) — Nota: B
- **O que faz e papel arquitetural:** Aciona janela de pareamento WPS PBC de 120s (`wifi-wps-pbc`) e exibe contagem regressiva de 1s no botão.
- **Contrato / forma correta de chamar:** `this.triggerWpsPbc(btn)`; RPC `['wifi-wps-pbc']` (`L1982`) → `wifi.sh:L1607` (sem args — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L504`.
- **Auditoria de engenharia:** **Defeitos reais (`L6B-P1-202`, `L6B-P1-205`):**
  1. Em `L1983-L1986`, **não valida `r.code`**! Se `equipe-dashboard-control wifi-wps-pbc` retornar código de erro != 0, o código entra no `.then()`, faz fallback para `remaining = 120` e exibe notificação verde de sucesso falso (`Pareamento WPS ativado!`).
  2. `window._arkWpsInterval` (`L1990`) nunca é limpo por `_stopLifecycleTimers()` ao sair da view ou desmontar `btn`; o timer segue rodando por até 120s mutando um nó detached.
- **Confronto com upstream:** `LuCI.fs.exec` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276` e `https://openwrt.github.io/luci/jsapi/luci/fs`) **resolve** (não rejeita) a Promise quando o comando termina com `code !== 0`; cabe ao chamador checar `r.code`. MDN `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão (Nota B):**
  - Antes (`src/modules/wifi.js:L1983-L1993`):
    ```js
    .then(L.bind(function(r) {
        let res = {};
        try { res = JSON.parse(r.stdout || '{}'); } catch(e){}
    ```
  - Depois:
    ```js
    .then(L.bind(function(r) {
        if (r.code) throw new Error(r.stderr || 'Falha ao iniciar WPS PBC');
        let res = {};
        try { res = JSON.parse(r.stdout || '{}'); } catch(e){}
        if (res.ok === false) throw new Error(res.error || 'Falha ao iniciar WPS PBC');
    ```
  - E no `setInterval`, abortar e limpar o intervalo se `!btn.isConnected`.

### `toggleRoaming()` (`src/modules/wifi.js:L2009-L2029`) — Nota: A
- **O que faz e papel arquitetural:** Alterna Fast Roaming 802.11k/v/r via `wifi-roaming-toggle`.
- **Contrato / forma correta de chamar:** `this.toggleRoaming(chk)`; RPC `['wifi-roaming-toggle', desired ? '1' : '0']` (`L2014`) → `wifi.sh:L1651-L1652` (`$2`=state — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L1951`.
- **Auditoria de engenharia:** Valida `r.code`, reverte `chk.checked` em erro, sem XSS. Ponto menor: no `.catch`, não restaura `summary.textContent` que ficou como `'Aplicando protocolo 802.11k/v/r nos rádios…'` até o próximo refresh.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Restaurar `summary.textContent` no `.catch` (ou chamar `reloadAfterExpectedDisconnect` se desconectar durante o `wifi reload`).

### `toggleUsteer()` (`src/modules/wifi.js:L2031-L2074`) — Nota: B
- **O que faz e papel arquitetural:** Ativa/instala ou desativa o daemon `usteer` via `wifi-usteer-toggle` e atualiza o estado em `this.capabilities.features.usteer`.
- **Contrato / forma correta de chamar:** `this.toggleUsteer(chk)`; RPC `['wifi-usteer-toggle', desired ? '1' : '0']` (`L2039`) → `wifi.sh:L1740-L1741` (`$2`=state — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L1975` (faz `change: L.bind(function(ev){ self.toggleUsteer(ev.currentTarget); })` sem 2º argumento `self`, redundante pois já usa a closure `self`).
- **Auditoria de engenharia:** **Bug lógico moderado (`L6B-P2-203`):** quando `!wasInstalled && desired`, `L2044` define `this.capabilities.features.usteer.active = true` e `installing = true`, e `L2050` mostra `'INSTALANDO EM 2º PLANO...'`; porém no próximo ciclo de `updateWifi()` (3s depois, `L125-L126`), `updateWifi` ignora `usteerFeat.installing` e sobrescreve imediatamente a pílula para `'DAEMON ATIVO (< 1 MB RAM)'` mesmo enquanto `apk`/`opkg` ainda está baixando o pacote (ou se falhar).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`), `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`), `wifi.sh:L1752-L1787` (instalação assíncrona em subshell background).
- **Sugestão (Nota B):**
  - Antes (`src/modules/wifi.js:L2043-L2046`):
    ```js
    if (!wasInstalled && desired) {
        this.capabilities.features.usteer.active = true;
        this.capabilities.features.usteer.installing = true;
    }
    ```
  - Depois:
    ```js
    if (!wasInstalled && desired) {
        this.capabilities.features.usteer.active = false;
        this.capabilities.features.usteer.installing = true;
    }
    ```
  - Impacto: impede o ciclo de 3s de `updateWifi()` de anunciar falso `'DAEMON ATIVO'` durante instalação em background do `usteer`.

### `toggleWifi6Accel()` (`src/modules/wifi.js:L2076-L2098`) — Nota: A
- **O que faz e papel arquitetural:** Liga/desliga aceleração Wi-Fi 6/7 (`wifi-wifi6-toggle`: BSS Coloring, beamforming, AQL, PMF).
- **Contrato / forma correta de chamar:** `this.toggleWifi6Accel(chk)`; RPC `['wifi-wifi6-toggle', desired ? '1' : '0']` (`L2081`) → `wifi.sh:L2466-L2476` (`$2`=state — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L1841`.
- **Auditoria de engenharia:** Valida `r.code`, sem XSS, reverte checkbox em erro. Divergência cosmética: `L2088` menciona `TWT, OFDMA, Beamforming e Puncturing`, enquanto `wifi.sh:L2505-L2506` desabilita explicitamente `he_twt_required=0`/`he_twt_responder=0` (e `updateWifi:L85` descreve corretamente sem TWT). No `.catch`, falta restaurar `summary.textContent`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Alinhar o texto do `summary` em `L2088` com `updateWifi:L85` e restaurar no `.catch`.

### `toggleWifiMlo()` (`src/modules/wifi.js:L2100-L2121`) — Nota: A
- **O que faz e papel arquitetural:** Liga/desliga Multi-Link Operation (Wi-Fi 7 MLO) via `wifi-mlo-toggle`.
- **Contrato / forma correta de chamar:** `this.toggleWifiMlo(chk)`; RPC `['wifi-mlo-toggle', desired ? '1' : '0']` (`L2105`) → `wifi.sh:L2598-L2599` → `wifi_mlo_toggle "$2"` (**confere**).
- **Chamadores reais e ordem:** `src/modules/render.js:L1858`.
- **Auditoria de engenharia:** Valida `r.code` (o que exibe corretamente o bloqueio QSDK `mlo_mbssid=0` retornado com exit 2 por `wifi.sh:L538`); sem XSS. Ponto menor: falta restaurar `summary.textContent` no `.catch`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Restaurar `summary.textContent` no `.catch` em caso de falha ou bloqueio QSDK.

### `confirmMultiRouterAction()` (`src/modules/wifi.js:L2123-L2173`) — Nota: C
- **O que faz e papel arquitetural:** Modal de confirmação com contagem regressiva de 3s para ações exclusivas de ambientes com múltiplos roteadores (TX Balance, Mesh 802.11s, Modo Satélite).
- **Contrato / forma correta de chamar:** `this.confirmMultiRouterAction(title, messageHtml, onConfirm, onCancel)` — `title` string, `messageHtml` deve ser Array de nós DOM (`E(...)`) ou Node (NÃO string HTML crua!).
- **Chamadores reais e ordem:** `toggleTxBalance` (`wifi.js:L2187`, passa Array de `E('p', ...)`), `showMeshModal` (`wifi.js:L2323`, passa Array de `E('p', ...)`), `showSatelliteWizardModal` (`wifi.js:L3376`, passa Array de `E('p', ...)`).
- **Auditoria de engenharia:** **Defeito de vazamento de timer + armadilha XSS de contrato (`L6B-P1-205`):**
  1. `timer = window.setInterval(..., 1000)` (`L2131`) só é limpo em `cancelAction`, no clique de `confirmBtn` ou ao chegar a 0. Se o modal for fechado via clique no backdrop, botão X do tema ou substituído por outro `ui.showModal()`, `timer` continua disparando até 0 (e `onCancel` nunca é chamado se fechado pelo backdrop — embora `chk.checked` já tenha sido resetado antes). Pior: se o botão já estiver desconectado, o timer só para após os 3s.
  2. O parâmetro chama-se `messageHtml` e é passado direto como 3º arg de `E('div', {...}, messageHtml)` (`L2160`): todos os 3 chamadores atuais passam Array de `E()` (seguro hoje), mas o nome `messageHtml` induz futuros chamadores a passar string HTML crua, ativando o sink `innerHTML` do `LuCI.dom.append` (`luci.js:L1331`).
- **Confronto com upstream:** `ui.showModal` (`openwrt-24.10` `ui.js:L3956`), `dom.append` (`luci.js:L1315-L1333`), MDN `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2131-L2138`): `timer = window.setInterval(function() { secondsLeft--; ... }, 1000);` sem guarda de desmontagem e parâmetro nomeado `messageHtml`.
  - Depois: iniciar o tick com `if (!confirmBtn.isConnected) { window.clearInterval(timer); return; }`, renomear `messageHtml` -> `messageNodes` e converter strings recebidas para `[String(messageNodes)]` antes de `E('div', ..., messageNodes)`. Impacto: elimina vazamento de timer ao fechar pelo backdrop e remove risco futuro de XSS no contrato.

### `cancelAction()` [em `confirmMultiRouterAction`] (`src/modules/wifi.js:L2143-L2147`) — Nota: S
- **O que faz e papel arquitetural:** Limpa o intervalo de countdown, fecha o modal e executa `onCancel()`.
- **Contrato / forma correta de chamar:** Callback de clique do botão Cancelar em `confirmMultiRouterAction`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2166`.
- **Auditoria de engenharia:** Limpa `timer` corretamente antes de `ui.hideModal()`.
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).

### `toggleTxBalance()` (`src/modules/wifi.js:L2175-L2201`) — Nota: S
- **O que faz e papel arquitetural:** Ao ligar Potência Balanceada, exige confirmação via `confirmMultiRouterAction` (reduz alcance 2.4G em ~40%); ao desligar, aplica imediatamente.
- **Contrato / forma correta de chamar:** `this.toggleTxBalance(chk)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2047`.
- **Auditoria de engenharia:** Excelente salvaguarda de UX; sem XSS (passa Array de `E('p', ...)`).
- **Confronto com upstream:** `LuCI.dom.create`.

### `_applyTxBalance()` (`src/modules/wifi.js:L2203-L2222`) — Nota: A
- **O que faz e papel arquitetural:** Executa `wifi-txbalance-toggle` e sincroniza pílula e resumo.
- **Contrato / forma correta de chamar:** `this._applyTxBalance(chk, desired)`; RPC `['wifi-txbalance-toggle', desired ? '1' : '0']` (`L2207`) → `wifi.sh:L1841-L1842` (`$2`=state — confere).
- **Chamadores reais e ordem:** `toggleTxBalance` (`src/modules/wifi.js:L2192, L2200`).
- **Auditoria de engenharia:** Valida `r.code`, reverte `chk.checked` em erro, sem XSS. Falta restaurar `summary.textContent` no `.catch`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Restaurar `summary.textContent` no `.catch`.

### `showMeshModal()` (`src/modules/wifi.js:L2224-L2350`) — Nota: C
- **O que faz e papel arquitetural:** Modal de configuração do enlace Mesh 802.11s (Mesh ID, chave WPA3-SAE, geração de código de pareamento 3 min, ativação com confirmação e desativação).
- **Contrato / forma correta de chamar:** `this.showMeshModal()`; RPCs:
  1. `['wifi-mesh-pair-open']` (`L2275`) → `wifi.sh:L1901` (sem args — confere).
  2. `['wifi-mesh-set', '0']` (`L2302`) → `wifi.sh:L1909` (`$2`=state — confere).
  3. `['wifi-mesh-set', '1', id, key]` (`L2333`) → `wifi.sh:L1909-L1910` (`$2`=state, `$3`=mesh_id, `$4`=mesh_key — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L2077`.
- **Auditoria de engenharia:** **Múltiplos defeitos reais (`L6B-P0-202`, `L6B-P1-203`, `L6B-P2-204`):**
  1. **Bug async `ev.currentTarget === null` (`L6B-P0-202`):** no handler de desativação (`L2299-L2311`), o `.catch` em `L2308` faz `ev.currentTarget.disabled = false; ev.currentTarget.textContent = ...` **sem salvar `const btn = ev.currentTarget` sincronamente**. Segundo a especificação DOM (MDN `Event.currentTarget`), `ev.currentTarget` torna-se `null` assim que o dispatch síncrono do evento termina! Quando a Promise rejeita, `L2308` lança `TypeError: Cannot set properties of null (setting 'disabled')`, deixando o botão travado para sempre e suprimindo a notificação de erro da linha `L2310`.
  2. **Duplo listener no botão de pareamento (`L6B-P1-203`):** em `L2271` o `E('button', { click: fn })` registra um `addEventListener('click', fn)` via `LuCI.dom.attr`. Ao receber o token, `L2280` atribui `b.onclick = function() { copy... }`. Na próxima vez que o usuário clicar para copiar o token, **ambos** os handlers disparam: `b.onclick` copia o token antigo e o `addEventListener('click')` dispara um novo `wifi-mesh-pair-open` gerando OUTRO token e invalidando o token que acabou de ser copiado!
  3. **Chave padrão fraca pré-preenchida (`L6B-P2-204`):** `L2226` preenche o campo com uma chave padrão fixa hardcoded (13 chars) em vez de ler a chave atual ou deixar vazio (o backend `wifi.sh:L1918` já trata essa string padrão gerando uma chave aleatória, mas o usuário vê uma senha fixa no input e ao salvar presume que a chave do Mesh é a exibida quando o backend gravou outra aleatória — dessincronia silenciosa!).
  4. Em `L2330-L2343`, quando o usuário confirma em `confirmMultiRouterAction`, o modal original (`showMeshModal`) já foi substituído pelo modal de confirmação, então `btn` (`L2318`) está desconectado do DOM (`btn.disabled`/`btn.textContent` não têm efeito visual).
- **Confronto com upstream:** MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`), MDN `EventTarget.addEventListener` (`https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener`), `LuCI.dom.attr` (`luci.js:L1416-L1432`), `ui.showModal` (`ui.js:L3956`: "Invoking showModal() while a modal dialog is already open will replace the open dialog").
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2226, L2271-L2283, L2299-L2310`): input pré-preenchido com chave fixa hardcoded, `b.onclick` somado ao `addEventListener('click')` e `ev.currentTarget` acessado no `.catch()` assíncrono.
  - Depois: `value: w.meshKey || ''` + `placeholder` descritivo; `let activeToken = null;` em listener único (ver `b.onclick` abaixo); `const btn = ev.currentTarget;` antes do `fs.exec` em `L2300` usando `btn` no `.catch()`. Impacto: elimina `TypeError` no erro de desativação, impede invalidação do token ao copiar e elimina credencial padrão fixa na UI.

### `click` [Gerar Código Pareamento em `showMeshModal`] (`src/modules/wifi.js:L2271-L2290`) — Nota: C
- **O que faz e papel arquitetural:** Solicita token temporário de 3 minutos via `wifi-mesh-pair-open` e tenta converter o botão em botão de cópia.
- **Contrato / forma correta de chamar:** Handler `click` do botão `🔑 Gerar Código (3 min)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2271`.
- **Auditoria de engenharia:** **Bug funcional (`L6B-P1-203`):** `E(..., { click: fn })` usa `addEventListener('click', ...)`, portanto atribuir `b.onclick = ...` em `L2280` não substitui o listener original — clicar para copiar regenera e sobrescreve o token no roteador! Além disso, `navigator.clipboard.writeText` (`L2281`) rejeita silenciosamente em HTTP (contexto não seguro, padrão em `http://192.168.x.1`), sem `.catch()` e sem verificar `r.code` antes de `JSON.parse`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1429`: `node.addEventListener(key, attr[key])`); MDN `Clipboard.writeText()` (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`: exige Secure Context HTTPS/localhost).
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2271-L2284`):
    ```js
    click: function(ev) {
        const b = ev.currentTarget;
        ...
        b.onclick = function() {
            if (navigator.clipboard) navigator.clipboard.writeText(j.token);
            ...
        };
    }
    ```
  - Depois:
    ```js
    click: function(ev) {
        const b = ev.currentTarget;
        if (b.dataset.pairToken) {
            const tok = b.dataset.pairToken;
            if (navigator.clipboard && window.isSecureContext) {
                navigator.clipboard.writeText(tok).catch(function(){});
            }
            ui.addNotification(null, E('p', {}, ['Código de pareamento: ' + tok]), 'info');
            return;
        }
        ...
        b.dataset.pairToken = j.token;
    ```
  - Impacto: impede invalidação acidental do token de pareamento ao clicar em copiar e evita unhandled Promise rejection em HTTP.

### `b.onclick` [Copiar Código em `showMeshModal`] (`src/modules/wifi.js:L2280-L2283`) — Nota: C
- **O que faz e papel arquitetural:** Tenta copiar o token de pareamento para o clipboard ao clicar novamente no botão.
- **Contrato / forma correta de chamar:** Atribuído dinamicamente em `b.onclick` após resposta de `wifi-mesh-pair-open`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2280`.
- **Auditoria de engenharia:** Parte direta do bug `L6B-P1-203` (dispara em conjunto com `addEventListener('click')` que invalida o token) + `navigator.clipboard.writeText()` sem `.catch()` em HTTP.
- **Confronto com upstream:** MDN `Clipboard.writeText()` (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`).
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2280-L2283`): `b.onclick = function() { if (navigator.clipboard) navigator.clipboard.writeText(res.token); ... };` coexistindo com o `addEventListener('click')` do `E('button', { click: ... })`.
  - Depois: guardar `b.dataset.pairToken = res.token;` e tratar a cópia no único listener `click` (`if (b.dataset.pairToken) { if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(b.dataset.pairToken).catch(function(){}); return; }`). Impacto: evita regenerar/invalidar o token recém-copiado e previne Unhandled Rejection em HTTP.

### `click` [Desativar Enlace Mesh em `showMeshModal`] (`src/modules/wifi.js:L2299-L2312`) — Nota: D
- **O que faz e papel arquitetural:** Desativa o enlace Mesh 802.11s via `wifi-mesh-set 0`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` do botão `Desativar Enlace Mesh`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2299`.
- **Auditoria de engenharia:** **Bug real (`L6B-P0-202`):** usa `ev.currentTarget.disabled = false` dentro do `.catch()` assíncrono (`L2308`), onde `ev.currentTarget` já é `null` → `TypeError` não tratado, botão permanece travado e erro não é exibido. Também não pede confirmação antes de derrubar backhaul sem fio (ação destrutiva para satélites dependentes).
- **Confronto com upstream:** MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`: "The value of `event.currentTarget` is only available while the event is being handled. If you console.log() the event object, storing it in a variable, and then look up the `currentTarget` key in the console, its value will be `null`.").
- **Sugestão (Nota D):**
  - Antes (`src/modules/wifi.js:L2299-L2310`):
    ```js
    click: L.bind(function(ev) {
        ev.currentTarget.disabled = true;
        ev.currentTarget.textContent = 'Desativando Mesh…';
        return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-set', '0'])
            ...
            }).catch(function(e) {
                ev.currentTarget.disabled = false;
                ev.currentTarget.textContent = 'Desativar Enlace Mesh';
    ```
  - Depois:
    ```js
    click: L.bind(function(ev) {
        const btn = ev.currentTarget;
        btn.disabled = true;
        btn.textContent = 'Desativando Mesh…';
        return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-set', '0'])
            ...
            }).catch(function(e) {
                btn.disabled = false;
                btn.textContent = 'Desativar Enlace Mesh';
    ```

### `click` [Ativar Enlace Mesh em `showMeshModal`] (`src/modules/wifi.js:L2317-L2345`) — Nota: B
- **O que faz e papel arquitetural:** Valida `meshId`/`meshKey`, abre `confirmMultiRouterAction` e no callback envia `wifi-mesh-set 1 <id> <key>`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` do botão `Ativar Enlace Mesh (802.11s)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2317`.
- **Auditoria de engenharia:** Boa validação de comprimento (1..32 e 8..63) e uso de `checkControlResult`. Defeito menor: `confirmMultiRouterAction` substitui o modal aberto, desconectando `btn`; logo `btn.disabled = true` / `btn.textContent = 'Ativando Mesh…'` em `L2331-L2332` não aparece na UI e `ui.hideModal()` em `L2336` já foi chamado pelo `confirmBtn`.
- **Confronto com upstream:** `ui.showModal` (`ui.js:L3956`).
- **Sugestão (Nota B):** Exibir feedback de progresso em modal/notificação após confirmação em vez de mutar `btn` desconectado.

### `updateWifiEnhancerUI()` (`src/modules/wifi.js:L2352-L2391`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `wifi-enhancer-status` e atualiza a pílula, o texto de resumo e o botão de ação do cartão "Smart Enhancer (wpad-mbedtls / 802.11v WNM)".
- **Contrato / forma correta de chamar:** `this.updateWifiEnhancerUI()`; RPC `['wifi-enhancer-status']` (`L2358`) → `wifi.sh:L2588` → `wifi_enhancer_status` (sem args — confere).
- **Chamadores reais e ordem:** `updateWifi` (`wifi.js:L133`, **a cada 3 segundos!**) e `showWifiEnhancerModal` (`wifi.js:L2518`).
- **Auditoria de engenharia:** Sem XSS (`textContent` + `setPill`). **Causa direta do achado `L6B-P1-201`:** executa `fs.exec(..., ['wifi-enhancer-status'])` sem nenhum throttling, cache local em memória ou cache no backend, disparando um fork shell + `df` + `apk list -I`/`opkg list-installed` + `hostapd -v` a cada 3 segundos enquanto a página estiver aberta (mesmo fora da aba Wi-Fi). Também não protege contra execuções concorrentes (`in-flight` guard).
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `wifi.sh:L207-L290`.
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2352-L2358`): `updateWifiEnhancerUI: function() { ... fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-enhancer-status']) ... }` sem cache nem guarda `in-flight`.
  - Depois: `updateWifiEnhancerUI: function(force) { const now = Date.now(); if (!force && (this._enhancerInFlight || (now - (this._enhancerTs || 0) < 60000))) return; this._enhancerInFlight = true; ... .finally(() => { this._enhancerInFlight = false; this._enhancerTs = Date.now(); }); }`. Impacto: reduz ~20 forks/min de `sh`+`apk`/`opkg`+`hostapd -v` para <=1/min em CPU/Flash embarcados.

### `showWifiEnhancerModal()` (`src/modules/wifi.js:L2393-L2571`) — Nota: C
- **O que faz e papel arquitetural:** Modal de diagnóstico e upgrade em 7 etapas do daemon `wpad-basic` → `wpad-mbedtls` (802.11v WNM), com barra de progresso, stepper visual e polling do status durante o upgrade.
- **Contrato / forma correta de chamar:** `this.showWifiEnhancerModal()`; RPCs `['wifi-enhancer-status']` (`L2409, L2507`) e `['wifi-enhancer-upgrade']` (`L2505`) → `wifi.sh:L2588, L2591` (sem args — conferem).
- **Chamadores reais e ordem:** `src/modules/render.js:L2104`.
- **Auditoria de engenharia:** **Vazamento de `setInterval` (`L6B-P1-205`):** o `pollInterval = setInterval(..., 1000)` iniciado em `startUpgrade` (`L2506`) só é limpo em `closeModal()`, `completed` ou `failed`. Se o usuário fechar o modal pelo backdrop, tecla `Escape` ou navegar para outro modal sem clicar em `btnCancel`, `pollInterval` **vaza indefinidamente** fazendo fork de `wifi-enhancer-status` (incluindo `apk`/`opkg`!) a cada 1 segundo para sempre! Adicionalmente, em `L2505`, `wifi-enhancer-upgrade` não verifica `r.code` nem limita tentativas máximas do polling (se o processo morrer sem gravar `failed`, faz poll infinito a 1 Hz).
- **Confronto com upstream:** `ui.showModal`/`ui.hideModal` (`ui.js:L3956-L3985`), MDN `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2505-L2507`): `pollInterval = setInterval(function() { fs.exec(..., ['wifi-enhancer-status'])... }, 1000);` sem `isConnected`, sem limite de tentativas e sem validar `r.code` do `upgrade`.
  - Depois: usar `setTimeout` recursivo de `2000ms` iniciando com `if (!progressBar.isConnected || attempt++ > 90) { pollTimer = null; return; }` e validar `if (r.code) throw new Error(r.stderr || 'Erro ao iniciar upgrade');` em `L2505`. Impacto: impede vazamento permanente de forks a 1 Hz após fechamento pelo backdrop.

### `closeModal()` [em `showWifiEnhancerModal`] (`src/modules/wifi.js:L2397-L2403`) — Nota: A
- **O que faz e papel arquitetural:** Limpa `pollInterval` (se ativo) e fecha o modal via `ui.hideModal()`.
- **Contrato / forma correta de chamar:** `closeModal()` — interno de `showWifiEnhancerModal`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2463, L2567`.
- **Auditoria de engenharia:** Correto quando acionado pelo botão Fechar, mas não intercepta fechamento via backdrop/`Escape`.
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).
- **Sugestão (Nota A):** Complementar com verificação `isConnected` no próprio timer e chamar a função global `closeModal` (salvando referência antes de sombrear) para manter o estado do coordenador de modais sincronizado.

### `updateStepperUI()` [em `showWifiEnhancerModal`] (`src/modules/wifi.js:L2466-L2498`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza barra de progresso, badge de etapa, mensagem e ícones (`✓`/`✗`/`▶`/`○`) das 7 etapas do upgrade.
- **Contrato / forma correta de chamar:** `updateStepperUI(d)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2510, L2562`.
- **Auditoria de engenharia:** Seguro contra XSS (usa exclusivamente `textContent` e `style`).
- **Confronto com upstream:** MDN `Node.textContent`.

### `startUpgrade()` [em `showWifiEnhancerModal`] (`src/modules/wifi.js:L2500-L2533`) — Nota: C
- **O que faz e papel arquitetural:** Dispara `wifi-enhancer-upgrade` e inicia polling de 1s em `wifi-enhancer-status` até `completed` ou `failed`.
- **Contrato / forma correta de chamar:** Listener de clique em `btnStart`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2535`.
- **Auditoria de engenharia:** **Defeitos (`L6B-P1-205`):**
  1. `setInterval(..., 1000)` sem controle de sobreposição (`in-flight`), sem teto de tentativas e sem checar `isConnected` — pode acumular múltiplos `wifi-enhancer-status` concorrentes e vazar após fechamento pelo backdrop.
  2. Não verifica `r.code` do `wifi-enhancer-upgrade` (`L2505`).
  3. Não guarda `if (pollInterval) clearInterval(pollInterval)` antes de criar novo intervalo ao clicar "Tentar Novamente".
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), MDN `Window.setInterval`.
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2505-L2532`): `fs.exec(..., ['wifi-enhancer-upgrade']).then(function() { pollInterval = setInterval(..., 1000); })` sem limpar timer anterior nem checar `r.code`.
  - Depois: `if (pollTimer) { clearTimeout(pollTimer); pollTimer = null; }`, checar `if (r && r.code !== 0) throw new Error(r.stderr || r.stdout);` e encadear `pollStep(0)` com `setTimeout(..., 2000)` + `if (!progressBar.isConnected || attempt > 90) return;`. Impacto: elimina sobreposição de forks e vazamento de polling.

### `showSatelliteWizardModal()` (`src/modules/wifi.js:L2573-L3434`) — Nota: C
- **O que faz e papel arquitetural:** Assistente completo para configurar o roteador como Roteador Secundário / Satélite (cabo ou Mesh 802.11s), descobrindo gateway, importando credenciais do Mestre via token, escaneando redes 5G/2.4G e aplicando ou revertendo o modo satélite.
- **Contrato / forma correta de chamar:** `this.showSatelliteWizardModal()`. RPCs:
  1. `['wifi-mesh-satellite-discover']` (`L2580`) → `wifi.sh:L1946` (sem args — confere).
  2. `['wifi-mesh-satellite-pull-master', targetIp, (pairTok)]` (`L2745-L2747`) → `wifi.sh:L2033-L2035` (`$2`=master_ip, `$3`=pair_token — confere).
  3. `['wifi-mesh-satellite-revert']` (`L3341`) → `wifi.sh:L2309` (sem args — confere).
  4. `['wifi-mesh-satellite-apply', effectiveMasterIp, satIpMode, satIp, isAir?'1':'0', meshId, meshKey, s2, k2, s5, k5, mob, satNetmask, satDns, targetChan5, '', txPowerMode]` (`L3391-L3410`) → `wifi.sh:L2074-L2090` (`$2..$17` — **todos os 16 argumentos conferem exatamente em ordem e posição!**).
- **Chamadores reais e ordem:** `src/modules/system.js:L2590` (botão no `showNetworkModeModal`).
- **Auditoria de engenharia:** Uso exemplar de `E()` com arrays (nenhum SSID escaneado entra em `innerHTML` — seguro contra XSS via SSID vizinho malicioso!). **Defeitos encontrados:**
  1. **Ação destrutiva sem confirmação e sem tratamento de erro (`L6B-P1-204`):** botão `🔄 Reverter para Mestre` (`L3338-L3345`) dispara `wifi-mesh-satellite-revert` **diretamente sem modal de confirmação** (reconfigura LAN, reativa DHCP na rede inteira causando conflito se ainda conectado ao Mestre!), não checa `r.code` e **não tem `.catch()`** — qualquer falha deixa o botão travado em `'Revertendo…'` com Unhandled Promise Rejection.
  2. **Não verifica `r.code` no `apply` (`L3410`)**: `wifi-mesh-satellite-apply` pode sair com erro != 0 e o modal ainda assim fecha e redireciona o navegador para `http://<targetIp>/` (`L3415`).
  3. **Classificação errada no tx coordinator (`L6B-P1-206`):** `wifi-mesh-satellite-pull-master` (`L2747`) é somente-leitura, mas `classifyArkMutation` (`formatters.js:L288`) e `ark_is_readonly_action` (`common.sh:L3462`) não incluem `-pull-master`, adquirindo lock de mutação e exibindo banner bloqueante para uma simples leitura.
  4. **Segredo/strings residuais legados (`L6B-P2-204`):** `L2929, L2932, L2940-L2941` comparam SSIDs pessoais hardcoded (`'Equipe-X'`, `'Tv casa'`) e uma senha legada hardcoded em `L2940-L2941`, além de `mockBtn` de teste (`L3039-L3050`, com BSSID fixo) exposto em produção.
  5. `L3415` força `http://` hardcoded no redirecionamento em vez de preservar `window.location.protocol`.
  6. Sombreia global `closeModal` (`L2574`) com versão simplificada `ui.hideModal()` sem limpar estado do coordenador.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `iwinfo.scan` (`src/core/rpc.js:L11`), `ui.showModal` (`ui.js:L3956`).
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L2929-L2941, L3039-L3050, L3338-L3345, L3410`): revert sem confirmação/`.catch()`/`r.code`, `apply` sem checar `r.code`, strings/senha legadas de laboratório e `mockBtn` em produção.
  - Depois: exigir confirmação em `ui.showModal` antes de `wifi-mesh-satellite-revert`, validar `if (r.code !== 0) throw ...` em `revert` e `apply` com `.catch()`, remover comparações com SSIDs/senha legada de laboratório (`L2929-L2941`) e restringir `mockBtn` ao Modo DEV. Impacto: evita quebra acidental de DHCP/LAN e elimina vazamento de dados legados em produção.

### `closeModal()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L2574-L2574`) — Nota: A
- **O que faz e papel arquitetural:** Fecha o modal do assistente de satélite via `ui.hideModal()`.
- **Contrato / forma correta de chamar:** `closeModal()` — local de `showSatelliteWizardModal`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3335, L3432`.
- **Auditoria de engenharia:** Sombreia o helper global `closeModal()` (`src/core/formatters.js:L576`), perdendo a limpeza de `_arkTxState.modalOpen` e `ArkTheme.restoreScroll()`.
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).
- **Sugestão (Nota A):** Remover declaração local `const closeModal = ...` e usar diretamente o global `closeModal`.

### `triggerImportMaster()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L2727-L2889`) — Nota: B
- **O que faz e papel arquitetural:** Busca configurações Wi-Fi/Mesh do Roteador Mestre via `wifi-mesh-satellite-pull-master <ip> [token]` e oferece aplicação unificada ou separada.
- **Contrato / forma correta de chamar:** `triggerImportMaster()` — handler de `importMasterBtn` e `quickPullBtn`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2771, L2891, L2960`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `E()` com arrays para todos os campos retornados pelo Mestre e apenas `innerHTML = ''` para limpar). **Defeito de UX/fluxo:** quando a importação falha (`L2763` ou `L2884`), `importSyncCard.innerHTML = ''` **apaga o campo `pairTokenInput`** do DOM! O usuário clica em "Tentar Novamente" (`L2771`) sem conseguir digitar ou corrigir o código de pareamento de 3 minutos porque o input sumiu da tela.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `wifi.sh:L2033-L2073`.
- **Sugestão (Nota B):** Manter `pairTokenInput` em um bloco fixo acima de `importSyncCard` (ou reinseri-lo no erro), para que o usuário possa corrigir o código e tentar novamente.

### `click` [Tentar Novamente em `triggerImportMaster`] (`src/modules/wifi.js:L2771-L2771`) — Nota: A
- **O que faz e papel arquitetural:** Reexecuta `triggerImportMaster()` após falha de comunicação com o Mestre.
- **Contrato / forma correta de chamar:** Callback de clique do botão `🔄 Tentar Novamente`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2771`.
- **Auditoria de engenharia:** Simples; afetado pela remoção de `pairTokenInput` descrita em `triggerImportMaster()`.
- **Confronto com upstream:** `LuCI.dom.attr`.
- **Sugestão (Nota A):** Manter `pairTokenInput` visível ao lado/acima do erro.

### `click` [Sim, Usar Mesmo Wi-Fi em `triggerImportMaster`] (`src/modules/wifi.js:L2816-L2840`) — Nota: S
- **O que faz e papel arquitetural:** Preenche todos os campos Wi-Fi 2.4/5G, canal, mobility domain e Mesh com os dados importados do Mestre.
- **Contrato / forma correta de chamar:** Callback de clique do botão unificado.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2816`.
- **Auditoria de engenharia:** Seguro (preenche `.value` de inputs e usa `E()` com array).
- **Confronto com upstream:** API DOM padrão.

### `click` [Fechar card sync unificado em `triggerImportMaster`] (`src/modules/wifi.js:L2837-L2837`) — Nota: S
- **O que faz e papel arquitetural:** Oculta `importSyncCard`.
- **Contrato / forma correta de chamar:** Callback de clique `✕ Fechar`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2837`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** API DOM padrão.

### `click` [Não, Nome/Senha Diferente em `triggerImportMaster`] (`src/modules/wifi.js:L2846-L2873`) — Nota: S
- **O que faz e papel arquitetural:** Importa apenas canal, mobility domain e credenciais Mesh, mantendo/sugerindo SSIDs distintos para o satélite e focando `ssid5gInput`.
- **Contrato / forma correta de chamar:** Callback de clique do botão de SSID separado.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2846`.
- **Auditoria de engenharia:** Seguro, usa `.value` e `E()` com array.
- **Confronto com upstream:** API DOM padrão.

### `click` [Fechar card sync separado em `triggerImportMaster`] (`src/modules/wifi.js:L2869-L2869`) — Nota: S
- **O que faz e papel arquitetural:** Oculta `importSyncCard`.
- **Contrato / forma correta de chamar:** Callback de clique `✕ Fechar`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2869`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** API DOM padrão.

### `isMeshNet()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L2894-L2899`) — Nota: S
- **O que faz e papel arquitetural:** Identifica se uma entrada de scan `iwinfo` é um enlace Mesh 802.11s pelo `mode` ou `ssid`.
- **Contrato / forma correta de chamar:** `isMeshNet(net)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3036, L3037, L3115`.
- **Auditoria de engenharia:** Segura e defensiva contra `net` nulo.
- **Confronto com upstream:** `iwinfo scan` retorna `mode: "Mesh Point"` para interfaces 802.11s.

### `selectMasterMeshLink()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L2901-L2966`) — Nota: B
- **O que faz e papel arquitetural:** Preenche Mesh ID, canal 5 GHz e tenta casar o AP regular no mesmo rádio/canal (por prefixo de BSSID) para sugerir SSIDs 5G/2.4G.
- **Contrato / forma correta de chamar:** `selectMasterMeshLink(meshNet, regularList, list2)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3044, L3136`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `E('span', ..., [...])` com array para `meshNet.ssid` e `matchedAP.ssid`). **Defeito de higiene (`L6B-P2-204`):** `L2929, L2932, L2940-L2941` contêm SSIDs pessoais (`'Equipe-X'`, `'Tv casa'`) e uma senha legada hardcoded.
- **Confronto com upstream:** `LuCI.dom.create` (`https://openwrt.github.io/luci/jsapi/luci/dom` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`).
- **Sugestão (Nota B):**
  - Antes (`src/modules/wifi.js:L2929-L2941`):
    ```js
    if (meshSsid === 'Equipe-X') { /* fallback hardcoded de laboratório */ }
    ```
  - Depois:
    ```js
    // Sem fallback hardcoded de SSID/senha pessoal: usar dados retornados por wifi-mesh-satellite-pull-master ou deixar input vazio com placeholder
    if (!ssid5gInput.value && matchedAP && matchedAP.ssid) ssid5gInput.value = matchedAP.ssid;
    ```
  - Impacto: remove comparações com SSIDs pessoais e senha legada hardcoded em código de produção (`L6B-P2-204`).

### `click` [quickPullBtn em `selectMasterMeshLink`] (`src/modules/wifi.js:L2959-L2963`) — Nota: S
- **O que faz e papel arquitetural:** Aciona `triggerImportMaster()` e faz scroll suave até a seção 4.
- **Contrato / forma correta de chamar:** Callback de clique do botão `📥 Importar Wi-Fi e Senhas do Mestre Agora`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L2959`.
- **Auditoria de engenharia:** Seguro; verifica existência de `s4` antes de `scrollIntoView`.
- **Confronto com upstream:** MDN `Element.scrollIntoView`.

### `selectMasterNetwork()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L2968-L2996`) — Nota: S
- **O que faz e papel arquitetural:** Preenche SSID 5G/2.4G e canal a partir de um AP regular selecionado na lista de varredura.
- **Contrato / forma correta de chamar:** `selectMasterNetwork(net, list2)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3138`.
- **Auditoria de engenharia:** Seguro contra XSS (`E('span', ..., [str])` com array).
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [mockBtn em `showSatelliteWizardModal`] (`src/modules/wifi.js:L3043-L3049`) — Nota: B
- **O que faz e papel arquitetural:** Simula a detecção de um enlace Mesh `ark-mesh` no canal 36 para testes em VM sem rádio Wi-Fi.
- **Contrato / forma correta de chamar:** Callback de clique de `mockBtn`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3043`.
- **Auditoria de engenharia:** Botão de simulação de teste (`🧪 Simular Enlace Mesh`) exposto para usuários finais em produção sempre que nenhum AP 5 GHz ou Mesh é encontrado (`L3061, L3102`), podendo levar um usuário real a aplicar dados fictícios (canal 36 / `CASA_ARK_5G`) no seu satélite!
- **Confronto com upstream:** N/A (UX / governança).
- **Sugestão (Nota B):** Exibir `mockBtn` apenas quando `viewInstance.isDevMode && viewInstance.isDevMode()` for verdadeiro.

### `renderFilteredList()` [em `showSatelliteWizardModal`] (`src/modules/wifi.js:L3066-L3170`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza os resultados de varredura 5 GHz filtrados por `'mesh'` ou `'all'`, deduplicando SSIDs e exibindo qualidade de sinal.
- **Contrato / forma correta de chamar:** `renderFilteredList(filterMode)`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3074, L3080, L3100, L3172`.
- **Auditoria de engenharia:** Seguro contra XSS (SSIDs vizinhos e BSSIDs passados em arrays para `E()`).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1318`).

### `click` [Filtro Mesh em `renderFilteredList`] (`src/modules/wifi.js:L3074-L3074`) — Nota: S
- **O que faz e papel arquitetural:** Alterna filtro de scan para apenas enlaces 802.11s.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3074`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Filtro Todas em `renderFilteredList`] (`src/modules/wifi.js:L3080-L3080`) — Nota: S
- **O que faz e papel arquitetural:** Alterna filtro de scan para todas as redes Wi-Fi 5 GHz.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3080`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Ver Todas no aviso vazio em `renderFilteredList`] (`src/modules/wifi.js:L3100-L3100`) — Nota: S
- **O que faz e papel arquitetural:** Alterna para todas as redes quando nenhum enlace Mesh foi encontrado.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3100`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Selecionar rede em `renderFilteredList`] (`src/modules/wifi.js:L3134-L3140`) — Nota: S
- **O que faz e papel arquitetural:** Ao clicar numa linha de rede escaneada, delega para `selectMasterMeshLink` ou `selectMasterNetwork`.
- **Contrato / forma correta de chamar:** Callback de clique de `itemRow`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3134`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Reverter para Mestre em `showSatelliteWizardModal`] (`src/modules/wifi.js:L3338-L3345`) — Nota: C
- **O que faz e papel arquitetural:** Reverte o roteador do modo satélite para modo Mestre via `wifi-mesh-satellite-revert`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` do botão `🔄 Reverter para Mestre`; RPC `['wifi-mesh-satellite-revert']` → `wifi.sh:L2309`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3338`.
- **Auditoria de engenharia:** **Defeitos reais (`L6B-P1-204`):**
  1. Sem confirmação (`ui.showModal`) antes de reativar servidor DHCP na LAN e reiniciar rede/Wi-Fi.
  2. Não verifica `r.code` (se o backend retornar erro, fecha o modal e recarrega anunciando sucesso).
  3. Sem `.catch()`: rejeição (ex.: lock de mutação ocupado) deixa o botão desabilitado permanentemente em `'Revertendo…'`.
  4. Mensagem hardcoded `'Reconectando em 192.168.1.1…'` contradiz `wifi.sh:L2337-L2354` (que restaura `saved_lan_ipaddr` ou `192.168.73.1`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276`), `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `wifi.sh:L2309-L2397`.
- **Sugestão (Nota C):**
  - Antes (`src/modules/wifi.js:L3338-L3345`):
    ```js
    click: L.bind(function(ev) {
        ev.currentTarget.disabled = true;
        ev.currentTarget.textContent = 'Revertendo…';
        fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-satellite-revert']).then(function() {
            closeModal();
            notify('Modo Mestre restaurado', 'Reconectando em 192.168.1.1…', 'info');
            setTimeout(function() { window.location.reload(); }, 4000);
        });
    }, this)
    ```
  - Depois:
    ```js
    click: L.bind(function(ev) {
        const btn = ev.currentTarget;
        ui.showModal(_t('Reverter para Roteador Mestre?'), [
            E('p', {}, [_t('O servidor DHCP na LAN será reativado e a rede/Wi-Fi serão reiniciados.')]),
            E('div', { class: 'right' }, [
                E('button', { class: 'btn', click: closeModal }, [_t('Cancelar')]),
                E('button', { class: 'btn cbi-button-negative', click: L.bind(function() {
                    btn.disabled = true;
                    return fs.exec('/usr/sbin/equipe-dashboard-control', ['wifi-mesh-satellite-revert']).then(function(r) {
                        if (r.code !== 0) throw new Error(r.stderr || r.stdout || 'Falha ao reverter');
                        closeModal();
                        reloadAfterExpectedDisconnect('Modo Mestre restaurado');
                    }).catch(function(e) {
                        btn.disabled = false;
                        notify('Erro ao reverter', e.message || String(e), 'danger');
                    });
                }, this) }, [_t('Confirmar Reversão')])
            ])
        ]);
    }, this)
    ```
  - Impacto: exige confirmação explícita antes de reativar DHCP na LAN, valida `r.code` e evita botão travado em caso de erro (`L6B-P1-204`, `L6B-P1-202`).

### `click` [Salvar e Ativar Satélite em `showSatelliteWizardModal`] (`src/modules/wifi.js:L3350-L3424`) — Nota: B
- **O que faz e papel arquitetural:** Valida campos do assistente satélite, solicita confirmação via `confirmMultiRouterAction` e executa `wifi-mesh-satellite-apply`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` do botão `🚀 Salvar e Ativar Roteador Secundário`; RPC de 16 argumentos conferido contra `wifi.sh:L2074-L2090`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L3350`.
- **Auditoria de engenharia:** **Defeitos moderados:**
  1. Em `L3410`, não checa `if (r.code) throw new Error(r.stderr || ...)` — se a validação do backend falhar, ainda assim exibe sucesso e redireciona o navegador para `http://<targetIp>/`.
  2. Não valida sintaxe IPv4 de `masterIp`/`satIp` nem formato hexadecimal de 4 dígitos de `mob` antes do envio.
  3. Redireciona hardcoded para `'http://' + targetIp + '/'` (`L3415`), quebrando acesso quando `https-redirect` está ativo ou protocolo atual é HTTPS.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (Nota B):** Checar `if (r.code) throw ...` em `L3410`, preservar `window.location.protocol` em `L3415` e validar IPv4/`/^[0-9a-f]{4}$/i` em `mob`.

---

## 2. `src/modules/system.js`

`Funções encontradas: 111 | Funções auditadas: 111/111`
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/system.js`

### `setDashboardLanguage()` (`src/modules/system.js:L3-L20`) — Nota: A
- **O que faz e papel arquitetural:** Limpa cache local de capabilities, atualiza `dashboardLanguage` e persiste o idioma via RPC `language`.
- **Contrato / forma correta de chamar:** `this.setDashboardLanguage(language)` (`'pt-br'|'en'|'es'`); RPC `['language', language]` (`L13`) → `equipe-dashboard-control:L326` → `ezsetup.sh:L2324-L2330` (`$2`=language — confere).
- **Chamadores reais e ordem:** `showLanguageModal` (`system.js:L40`) e `showFeatureCenter` (`system.js:L3391`).
- **Auditoria de engenharia:** Valida `r.code`, trata `reloadAfterExpectedDisconnect`, sem XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Passar `'danger'` como 3º argumento em `ui.addNotification` na linha `L18`.

### `showLanguageModal()` (`src/modules/system.js:L21-L67`) — Nota: S
- **O que faz e papel arquitetural:** Exibe modal com cartões clicáveis para seleção do idioma (`pt-br`, `en`, `es`).
- **Contrato / forma correta de chamar:** `this.showLanguageModal()`.
- **Chamadores reais e ordem:** `src/modules/render.js:L140`.
- **Auditoria de engenharia:** Internacionalizado via `_t()`, sem `innerHTML`, fecha via `closeModal`.
- **Confronto com upstream:** `ui.showModal` (`ui.js:L3956`).

### `click` [card de idioma em `showLanguageModal`] (`src/modules/system.js:L34-L41`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal e aplica o novo idioma se diferente do atual.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` de cada cartão de idioma.
- **Chamadores reais e ordem:** `src/modules/system.js:L34`.
- **Auditoria de engenharia:** Limpo e sem efeitos colaterais indevidos.
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).

### `setDashboardTitle()` (`src/modules/system.js:L68-L70`) — Nota: A
- **O que faz e papel arquitetural:** Salva o título personalizado do painel via RPC `title` e recarrega a página.
- **Contrato / forma correta de chamar:** `this.setDashboardTitle(title)`; RPC `['title', title]` (`L69`) → `ezsetup.sh:L2341-L2342` (`$2`=title — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3390`).
- **Auditoria de engenharia:** Valida `r.code`, trata `reloadAfterExpectedDisconnect`, sem XSS. Validação de título vazio poderia ser feita antes do RPC para evitar erro round-trip.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Validar `if (!title || title.length > 40)` antes de chamar `fs.exec`.

### `setAppearance()` (`src/modules/system.js:L71-L73`) — Nota: S
- **O que faz e papel arquitetural:** Salva modo de aparência (`auto`/`equipe`/`custom`) e cores hexadecimais primária/secundária via RPC `appearance`.
- **Contrato / forma correta de chamar:** `this.setAppearance(mode, primary, secondary)`; RPC `['appearance', mode, primary, secondary]` (`L72`) → `ezsetup.sh:L2376-L2380` (`$2`=mode, `$3`=primary, `$4`=secondary — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3410`).
- **Auditoria de engenharia:** Valida `r.code`, trata desconexão esperada, sem XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `changeHttpsRedirect()` (`src/modules/system.js:L74-L77`) — Nota: A
- **O que faz e papel arquitetural:** Modal de confirmação para ligar/desligar redirecionamento HTTP→HTTPS via `https-redirect`.
- **Contrato / forma correta de chamar:** `this.changeHttpsRedirect(input)`; RPC `['https-redirect', desired?'1':'0']` (`L76`) → `equipe-dashboard-control:L322` → `system.sh:L2151-L2152` (`$2`=0|1 — confere).
- **Chamadores reais e ordem:** **Nenhum chamador ativo encontrado em `src/`** (método legado mantido no bundle).
- **Auditoria de engenharia:** Seguro contra XSS; redireciona para `https://` com `window.location.hostname + window.location.pathname` (perde `search`/`hash` se existirem). Falta desabilitar botão de confirmação durante o RPC.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `ui.showModal` (`ui.js:L3956`).
- **Sugestão (Nota A):** Avaliar remoção se sem uso, ou desabilitar o botão durante a execução.

### `showCertificateHelp()` (`src/modules/system.js:L78-L81`) — Nota: S
- **O que faz e papel arquitetural:** Exibe instruções de instalação do certificado CA local e sua impressão digital SHA-256.
- **Contrato / forma correta de chamar:** `this.showCertificateHelp()`.
- **Chamadores reais e ordem:** **Nenhum chamador ativo encontrado em `src/`** (método legado).
- **Auditoria de engenharia:** Seguro via arrays em `E()`.
- **Confronto com upstream:** `ui.showModal` (`ui.js:L3956`).

### `setFeatureHidden()` (`src/modules/system.js:L82-L84`) — Nota: S
- **O que faz e papel arquitetural:** Persiste ocultação/exibição de sugestão de feature via `runFeatureMutation('feature-hide', ...)`.
- **Contrato / forma correta de chamar:** `this.setFeatureHidden(key, hidden)`; RPC `['feature-hide', key, hidden ? '1' : '0']` → `ezsetup.sh:L2389-L2391` (`$2`=key, `$3`=0|1 — confere).
- **Chamadores reais e ordem:** `system.js:L3134, L3143`, `speedify.js:L289`, `storage_wol.js:L80, L875`.
- **Auditoria de engenharia:** Delegação limpa com proteção de reentrância de `runFeatureMutation`.
- **Confronto com upstream:** N/A.

### `loadFeatureInstallLog()` (`src/modules/system.js:L85-L87`) — Nota: S
- **O que faz e papel arquitetural:** Lê o log de instalação de uma feature via `feature-install-log <key>`.
- **Contrato / forma correta de chamar:** `this.loadFeatureInstallLog(key)`; RPC `['feature-install-log', key]` (`L86`) → `ezsetup.sh:L2613` (`$2`=key — confere).
- **Chamadores reais e ordem:** `pollFeatureInstall` (`system.js:L750`).
- **Auditoria de engenharia:** Trivial, com `.catch` retornando `''`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `renderSelfUpdateResult()` (`src/modules/system.js:L88-L139`) — Nota: B
- **O que faz e papel arquitetural:** Renderiza no elemento `#ex-self-update-result` o estado da última verificação de atualização, com botões de atualização online e download/instalação offline.
- **Contrato / forma correta de chamar:** `this.renderSelfUpdateResult(info)`.
- **Chamadores reais e ordem:** `checkSelfUpdate` (`system.js:L175`).
- **Auditoria de engenharia:** Seguro contra XSS de markup (usa `E()` com arrays). **Defeitos de segurança/higiene (`L6B-P2-205`):**
  1. Links externos `target: '_blank'` em `L124-L125` não possuem `rel: 'noopener noreferrer'`.
  2. `dlUrl` (`L117`) aceita `info.url` sem validar que começa com `https://` (se um JSON manipulado retornasse `javascript:...`, `href: dlUrl` viraria XSS clicável).
- **Confronto com upstream:** MDN `<a>` (`https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/a` — `rel="noopener noreferrer"` recomendado para links externos `target="_blank"`).
- **Sugestão (Nota B):**
  - Antes (`src/modules/system.js:L117, L124-L125`):
    ```js
    const dlUrl = (info && info.url) ? info.url : fallbackUrl;
    E('a', { class: 'btn', href: dlUrl, target: '_blank' }, [...]);
    ```
  - Depois:
    ```js
    const dlUrl = (info && typeof info.url === 'string' && /^https:\/\//i.test(info.url)) ? info.url : fallbackUrl;
    E('a', { class: 'btn', href: dlUrl, target: '_blank', rel: 'noopener noreferrer' }, [...]);
    ```
  - Impacto: bloqueia esquema `javascript:` em `info.url` e elimina tabnabbing/leak de `Referer` em links externos (`L6B-P2-205`).

### `checkSelfUpdate()` (`src/modules/system.js:L140-L180`) — Nota: C
- **O que faz e papel arquitetural:** Executa `self-update-check [force]` para consultar GitHub Releases, salva em `localStorage`, atualiza o painel e abre o modal de confirmação se houver versão nova.
- **Contrato / forma correta de chamar:** `this.checkSelfUpdate(button, force)`; RPC `['self-update-check', ('force')]` (`L143-L145`) → `ezsetup.sh:L2142-L2145` (`$2`=force — confere).
- **Chamadores reais e ordem:** `selfUpdatePanel` (`system.js:L720`) e `showUpdateConfirmModal` (`system.js:L355`).
- **Auditoria de engenharia:** **Bug real de contrato de API upstream (`L6B-P1-207`):** em `L145` chama `fs.exec('/usr/sbin/equipe-dashboard-control', args, 20000)` passando o número `20000` como 3º argumento achando que é timeout em ms! No `LuCI.fs.exec(command, params, env)`, o 3º parâmetro é um objeto `env` (variáveis de ambiente), **NÃO timeout** — e o LuCI descarta silenciosamente (`if (!L.isObject(env)) env = null;`). O timeout efetivo fica restrito ao timeout padrão de RPC do LuCI (ou seja, a intenção de dar 20s para o GitHub Releases nunca funciona). Fallback regex em `L151-L169` é defensivo e seguro.
- **Confronto com upstream:** `openwrt/luci` branch `openwrt-24.10` `modules/luci-base/htdocs/luci-static/resources/fs.js:L268-L276`: `exec: function(command, params, env) { if (!Array.isArray(params)) params = null; if (!L.isObject(env)) env = null; ... }`. URL: `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js`.
- **Sugestão (Nota C):**
  - Antes (`src/modules/system.js:L145`):
    ```js
    return fs.exec('/usr/sbin/equipe-dashboard-control',args,20000).then(L.bind(function(r){
    ```
  - Depois:
    ```js
    return safe(fs.exec('/usr/sbin/equipe-dashboard-control', args), null, 20000).then(L.bind(function(r){
        if (!r) throw new Error('Tempo limite excedido ao consultar atualizações');
    ```
  - Impacto: corrige argumento morto e aplica de fato o timeout de 20s desejado (ou remove o `20000` enganoso se preferir o timeout de `rpc.js`).

### `pollSelfUpdate()` (`src/modules/system.js:L181-L270`) — Nota: B
- **O que faz e papel arquitetural:** Faz polling a cada 1,5s em `self-update-status` atualizando a barra de progresso ao vivo; ao concluir (`done`), inicia contagem de 3s e recarrega; em erro/timeout (>180), lê `self-update-log`.
- **Contrato / forma correta de chamar:** `this.pollSelfUpdate(attempt, liveContainer, updateInfo)`; RPCs `['self-update-status']` (`L182`) e `['self-update-log']` (`L224`) → `ezsetup.sh:L2167, L2170` (sem args — conferem).
- **Chamadores reais e ordem:** `showUpdateConfirmModal` (`system.js:L402`), `startManualPackageUpload` (`system.js:L616`), recursivo em `L268`.
- **Auditoria de engenharia:** Bom uso de `setTimeout` encadeado com teto (`attempt > 180`), `replaceChildren` sem `innerHTML`. **Defeito moderado (`L6B-P1-205`):**
  1. **Sem `.catch()` no `fs.exec` de `L182`!** Se durante a atualização o `uhttpd`/`rpcd` reiniciar ou houver 1 único erro transitório de XHR/rede, a Promise rejeita sem tratamento e **interrompe o polling permanentemente**, congelando a tela de "Atualizando ARK Router…" para sempre.
  2. Se o usuário fechar o modal enquanto `pollSelfUpdate` roda (passando `liveContainer`), o loop continua por 180 × 1,5s = 4,5 min fazendo forks de `self-update-status`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `ezsetup.sh:L2272` (`/etc/init.d/rpcd reload` acontece justamente no passo 4/4 do self-update, podendo causar falha transitória de XHR no meio do poll!).
- **Sugestão (Nota B):** Adicionar `.catch()` em `L269` que reagenda `pollSelfUpdate(attempt + 1, ...)` com 2000ms (até o limite 180) para tolerar o `rpcd reload` do passo 4/4.

### `showUpdateConfirmModal()` (`src/modules/system.js:L271-L460`) — Nota: B
- **O que faz e papel arquitetural:** Modal de confirmação do self-update exibindo versões, changelog formatado, diagnóstico de espaço em Flash/RAM, botão de limpeza de flash e disparo de `self-update-start force`.
- **Contrato / forma correta de chamar:** `this.showUpdateConfirmModal(info)`; RPCs:
  1. `['system-storage-purge']` (`L353`) → `system.sh:L2115` (sem args — confere).
  2. `['self-update-start', 'force']` (`L398-L400`) → `ezsetup.sh:L2173-L2178` (`$2`=`force` — confere).
- **Chamadores reais e ordem:** `renderSelfUpdateResult` (`system.js:L98`), `checkSelfUpdate` (`system.js:L177`), `pollSelfUpdate` (`system.js:L235`), `startSelfUpdate` (`system.js:L462`), `renderUpdateBanner` (`system.js:L544`).
- **Auditoria de engenharia:** **Defeitos moderados:**
  1. `L373` usa `btn.innerHTML = '<span class="ex-spinner-inline"></span> ' + _t('Iniciando…')` (embora substituído logo em `L389`, dispensável usar `innerHTML`).
  2. `L459` executa `translateTree(document.querySelector('.cbi-modal') || document.body)` — o seletor real do modal LuCI (`ui.js:L3959`) é `.modal`, não `.cbi-modal`, fazendo fallback para `translateTree(document.body)` (varredura completa da árvore DOM inteira!).
  3. **Divergência no `classifyArkMutation` (`formatters.js:L294`):** o regex de operação pesada verifica `self-update-apply|manual-update-apply`, mas as ações reais enviadas são `self-update-start` (`L398`) e `manual-update-start` (`L614`), caindo no perfil genérico de 2s (`estSec: 2`) em vez de `estSec: 12`!
  4. `L388-L389`: `modalDialog.querySelector('.cbi-modal-body') || modalDialog` substitui todos os filhos de `.modal` incluindo o `<h4>` de título do modal (não é fatal, mas remove o cabeçalho).
- **Confronto com upstream:** `ui.showModal` (`openwrt-24.10` `ui.js:L3956-L3962` usa classe `.modal` e filho `<h4>`).
- **Sugestão (Nota B):** Usar `document.querySelector('.modal')` em `L459`, usar `btn.replaceChildren(...)` em `L373` e alinhar `classifyArkMutation` para `self-update-start|manual-update-start`.

### `click` [Otimizar Espaço Flash em `showUpdateConfirmModal`] (`src/modules/system.js:L351-L357`) — Nota: B
- **O que faz e papel arquitetural:** Executa `system-storage-purge` para liberar espaço na Flash e reexecuta `checkSelfUpdate`.
- **Contrato / forma correta de chamar:** Callback de clique do botão `🧹 Otimizar Espaço Flash Agora`.
- **Chamadores reais e ordem:** `src/modules/system.js:L351`.
- **Auditoria de engenharia:** Não verifica `r.code` nem possui `.catch()` (falha na purga gera Unhandled Rejection e não notifica o usuário).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`).
- **Sugestão (Nota B):** Checar `if (r.code) throw new Error(r.stderr || ...)` e adicionar `.catch()`.

### `click` [Confirmar e Atualizar em `showUpdateConfirmModal`] (`src/modules/system.js:L370-L415`) — Nota: B
- **O que faz e papel arquitetural:** Limpa caches de versão no browser, troca o conteúdo do modal por um spinner ao vivo e dispara `self-update-start force`, iniciando `pollSelfUpdate`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)` de `confirmBtn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L370`.
- **Auditoria de engenharia:** Valida `r.code`, trata `reloadAfterExpectedDisconnect`. Usa `btn.innerHTML` em `L373` e oculta botão close inexistente `.btn-close` em `L386`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `ui.js:L3956`.
- **Sugestão (Nota B):** Trocar `btn.innerHTML` por `btn.replaceChildren(E('span', {class:'ex-spinner-inline'}), ' ', _t('Iniciando…'))`.

### `startSelfUpdate()` (`src/modules/system.js:L461-L463`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper de compatibilidade que delega diretamente para `this.showUpdateConfirmModal(info)`.
- **Contrato / forma correta de chamar:** `this.startSelfUpdate(info)`.
- **Chamadores reais e ordem:** Nenhum chamador ativo em `src/` (alias legado).
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** N/A.

### `checkBackgroundUpdate()` (`src/modules/system.js:L464-L512`) — Nota: A
- **O que faz e papel arquitetural:** Verifica silenciosamente a cada 12h (com atraso inicial de 4,5s e cache em `localStorage`) se há atualização via `self-update-check` e renderiza o banner.
- **Contrato / forma correta de chamar:** `this.checkBackgroundUpdate()`; RPC `['self-update-check']` (`L487`) → `ezsetup.sh:L2142` (sem args, respeita cache de 12h no backend — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L2276`.
- **Auditoria de engenharia:** Bom throttling de 12h (`43200000` ms) evitando forks repetitivos; invalida cache quando versão instalada muda. Ponto menor: `localStorage.getItem`/`setItem` em `L468-L469, L505-L506` fora de `try/catch` (pode lançar `SecurityError`/`QuotaExceededError` em modos privados estritos, diferentemente de `L171-L174` que usa `try/catch`).
- **Confronto com upstream:** MDN `Window.localStorage`.
- **Sugestão (Nota A):** Envolver acessos a `localStorage` em `try/catch`.

### `renderUpdateBanner()` (`src/modules/system.js:L513-L565`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza o banner superior de nova versão disponível em `#ex-update-banner-container`, respeitando `ark_dismissed_update`.
- **Contrato / forma correta de chamar:** `this.renderUpdateBanner(info)`.
- **Chamadores reais e ordem:** `checkBackgroundUpdate` (`system.js:L478, L508`).
- **Auditoria de engenharia:** Seguro contra XSS (`E()` com arrays), sem `innerHTML`, i18n via `_t()` + `translateTree(container)`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).

### `click` [Ver Novidades em `renderUpdateBanner`] (`src/modules/system.js:L543-L545`) — Nota: S
- **O que faz e papel arquitetural:** Abre `showUpdateConfirmModal(info)` a partir do banner.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L543`.
- **Auditoria de engenharia:** Limpo e direto.
- **Confronto com upstream:** N/A.

### `click` [Ocultar em `renderUpdateBanner`] (`src/modules/system.js:L552-L558`) — Nota: A
- **O que faz e papel arquitetural:** Persiste dispensa da versão em `localStorage` e remove o banner com animação de 300ms.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Ocultar ✕`.
- **Chamadores reais e ordem:** `src/modules/system.js:L552`.
- **Auditoria de engenharia:** `localStorage.setItem` sem `try/catch`; timer único curto (300ms) sem vazamento.
- **Confronto com upstream:** MDN `Element.remove`.
- **Sugestão (Nota A):** Envolver `localStorage.setItem` em `try/catch`.

### `openManualUpdateModal()` (`src/modules/system.js:L566-L600`) — Nota: B
- **O que faz e papel arquitetural:** Exibe instruções e links de download offline do pacote `.apk`/`.ipk` e inicia o upload manual via `startManualPackageUpload`.
- **Contrato / forma correta de chamar:** `this.openManualUpdateModal(info)`.
- **Chamadores reais e ordem:** `renderSelfUpdateResult` (`system.js:L100, L126`), `selfUpdatePanel` (`system.js:L721, L732`).
- **Auditoria de engenharia:** Mesma pendência de `renderSelfUpdateResult` (`L6B-P2-205`): links `target: '_blank'` em `L587-L588` sem `rel: 'noopener noreferrer'` e `dlUrl` (`L574`) sem validação de protocolo `https://` quando oriundo de `info.url`.
- **Confronto com upstream:** MDN `<a>` (`https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/a`).
- **Sugestão (Nota B):** Adicionar `rel: 'noopener noreferrer'` e validar `/^https:\/\//i` em `info.url`.

### `startManualPackageUpload()` (`src/modules/system.js:L601-L628`) — Nota: A
- **O que faz e papel arquitetural:** Invoca `ui.uploadFile('/tmp/upload.{apk,ipk}')`, pede confirmação em modal e dispara `manual-update-start <targetPath>` seguido de `pollSelfUpdate(0)`.
- **Contrato / forma correta de chamar:** `this.startManualPackageUpload(expectedAsset, manager)`; RPC `['manual-update-start', targetPath]` (`L614`) → `ezsetup.sh:L2277-L2293` (`$2`=pkg_file, restrito à whitelist `/tmp/upload.{apk,ipk}` — confere).
- **Chamadores reais e ordem:** `openManualUpdateModal` (`system.js:L596`).
- **Auditoria de engenharia:** Seguro contra XSS (`filename` passado em array `[filename]` para `E('strong')`); ótima confirmação antes de instalar. Ponto menor: `pollSelfUpdate(0)` em `L616` não passa `liveContainer`, então só mostra progresso se `#ex-self-update-result` ainda existir na página (como o modal foi fechado em `L612`, se o usuário abriu fora do Feature Center não vê barra ao vivo).
- **Confronto com upstream:** `LuCI.ui.uploadFile(path)` (`openwrt-24.10` `ui.js:L4629-L4730`: resolve com `{ name, size, checksum, sha256sum }`, rejeita com Error `'Upload has been cancelled'`).
- **Sugestão (Nota A):** Passar um modal/container de progresso para `pollSelfUpdate(0, liveContainer)` no fluxo manual também.

### `selfUpdatePanel()` (`src/modules/system.js:L629-L739`) — Nota: A
- **O que faz e papel arquitetural:** Constrói a seção de atualização do ARK Router e o switch de controle do `attendedsysupgrade` (`asu-check-toggle`) dentro da Central de Recursos.
- **Contrato / forma correta de chamar:** `this.selfUpdatePanel()`.
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3392`).
- **Auditoria de engenharia:** Seguro contra XSS. Detalhe menor: fallback de versão em `L714` ainda exibe string histórica `'1.5.6'` em vez de `ARK_BUILD_VERSION` (`'2.2.31'`).
- **Confronto com upstream:** `LuCI.dom.create`.
- **Sugestão (Nota A):** Trocar fallback `'1.5.6'` em `L714` por `ARK_BUILD_VERSION`.

### `change` [asuToggleInput em `selfUpdatePanel`] (`src/modules/system.js:L646-L669`) — Nota: S
- **O que faz e papel arquitetural:** Alterna `attendedsysupgrade.client.login_check_for_upgrades` via `asu-check-toggle <0|1>`, revertendo UI em erro.
- **Contrato / forma correta de chamar:** Listener `L.bind(..., this)` de `asuToggleInput`; RPC `['asu-check-toggle', desired ? '1' : '0']` (`L652`) → `system.sh:L2168-L2175` (`$2`=0|1 — confere).
- **Chamadores reais e ordem:** `src/modules/system.js:L646`.
- **Auditoria de engenharia:** Valida `r.code`, desabilita input durante RPC, reverte estado/pílula em caso de erro, usa `_t()`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `click` [asuSwitchControl em `selfUpdatePanel`] (`src/modules/system.js:L675-L681`) — Nota: S
- **O que faz e papel arquitetural:** Permite clicar em toda a área do controle ASU (incluindo o texto de status) para alternar o checkbox e disparar `change`.
- **Contrato / forma correta de chamar:** Listener de clique em `asuSwitchControl`.
- **Chamadores reais e ordem:** `src/modules/system.js:L675`.
- **Auditoria de engenharia:** Respeita `asuToggleInput.disabled` e previne propagação dupla (`pointer-events: none` no `<label>`).
- **Confronto com upstream:** API DOM padrão.

### `pollFeatureInstall()` (`src/modules/system.js:L740-L758`) — Nota: B
- **O que faz e papel arquitetural:** Monitora a instalação em segundo plano de um recurso individual (`feature-install-status <key>`) a cada 2s até `done`, `error` ou 150 tentativas.
- **Contrato / forma correta de chamar:** `this.pollFeatureInstall(key, attempt)`; RPC `['feature-install-status', key]` (`L741`) → `ezsetup.sh:L2596` (`$2`=key — confere).
- **Chamadores reais e ordem:** `installFeature` (`system.js:L986`), `speedify.js:L24, L116`, `network.js:L342`, recursivo em `L756`.
- **Auditoria de engenharia:** **Defeito moderado (`L6B-P1-205`):**
  1. **Sem `.catch()` no `fs.exec` de `L741`:** qualquer erro transitório de rede/XHR interrompe o polling silenciosamente sem notificar o usuário.
  2. Se o usuário navegar para outra página/view, o timer continua até o navegador descarregar a página (aceitável em navegação tradicional LuCI, mas em SPA sem unload continua por até 5 min).
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota B):** Adicionar `.catch()` reagendando até `attempt <= 150` (ou notificando falha após N erros consecutivos).

### `showPackageInstallProgressModal()` (`src/modules/system.js:L759-L905`) — Nota: C
- **O que faz e papel arquitetural:** Modal unificado de progresso em tempo real (barra, etapa, terminal de log e reload automático) para instalação em lote de recursos (`feature-install-missing-*`) ou módulos do EzSetup (`ez-setup-install-*`).
- **Contrato / forma correta de chamar:** `this.showPackageInstallProgressModal({ title, stageCmd, logCmd, statusCmd, successMsg })`. RPCs:
  - Default: `feature-install-missing-{status,stage,log}` → `ezsetup.sh:L2698, L2717, L2714` (conferem).
  - Chamador `ezsetup.js:L670, L695`: `ez-setup-install-{status,stage,log}` → `ezsetup.sh:L1845, L1851, L1848` (conferem).
- **Chamadores reais e ordem:** `pollMissingInstall` (`system.js:L910`), `installMissingFeatures` (`system.js:L938`), `ezsetup.js:L670, L695`.
- **Auditoria de engenharia:** **Bug real de classificação no mutex de mutação + vazamento de polling (`L6B-P0-203`, `L6B-P1-205`):**
  1. **Contenção de lock e banner bloqueante a cada 1,5s (`L6B-P0-203`):** `poll()` (`L853`) chama `fs.exec('/usr/sbin/equipe-dashboard-control', [stageCmd])` (`feature-install-missing-stage` ou `ez-setup-install-stage`). Porém **nem `classifyArkMutation()` (`formatters.js:L288`) nem `ark_is_readonly_action()` (`common.sh:L3462`) reconhecem o sufixo `-stage` como somente-leitura!** Consequências duplas:
     - No browser (`formatters.js:L453`), a cada 1,5s `fs.exec` dispara `ensureArkTxBanner` (overlay bloqueante central "Executando operação de sistema…" no meio da tela por cima do modal de progresso!) e ativa `cooldownUntil` + suprime polling.
     - No roteador (`equipe-dashboard-control:L271`), `stageCmd` tenta adquirir `ark_mutation.lock` (bloqueando ou falhando se outra mutação estiver ativa, e gastando I/O desnecessário em lockdir).
  2. **3 forks simultâneos a cada 1,5s (`L852, L853, L873`):** `statusCmd` + `stageCmd` + `logCmd` (2 forks/s em roteador MIPS/ARM durante `apk`/`opkg` que já está saturando CPU/Flash!).
  3. **Vazamento de `pollTimer` (`L6B-P1-205`):** não há botão Cancelar/Fechar durante o progresso, mas se o modal for fechado pelo backdrop/`Escape` ou substituído, `poll()` não checa `modalContent.isConnected` e continua disparando 3 forks a cada 1,5s por até 240 ciclos (6 minutos).
  4. **XSS potencial via `opts.title`:** `ui.showModal(title, ...)` recebe string crua (todos os chamadores atuais passam literais seguros, mas convém garantir escape).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276`), OpenWrt `rpcd` (`https://openwrt.org/docs/techref/rpcd`), `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `formatters.js:L288` (`/(-status|-status-.*|-get|-list|-check|-audit|-info|-discover|-fingerprints|-stations|-processes|-logs|-log|-telemetry|-qr)$/`), `common.sh:L3462` (`*-status|...|*-log`).
- **Sugestão (Nota C):**
  - Antes (`src/core/formatters.js:L288`, `root/usr/lib/ark/common.sh:L3462`, `src/modules/system.js:L844-L853`):
    ```js
    // src/core/formatters.js:L288
    if (/(-status|-status-.*|-get|-list|-check|-audit|-info|-discover|-fingerprints|-stations|-processes|-logs|-log|-telemetry|-qr)$/.test(action)) return null;
    // src/modules/system.js:L844
    const poll = function(attempt) { if (isFinished) return; ... };
    ```
    ```sh
    # root/usr/lib/ark/common.sh:L3462
    *-status|*-status-*|*-get|*-list|*-check|*-audit|*-info|*-discover|*-fingerprints|*-stations|*-processes|*-logs|*-log|*-telemetry|*-qr) return 0 ;;
    ```
  - Depois:
    ```js
    // src/core/formatters.js:L288
    if (/(-status|-status-.*|-stage|-get|-list|-check|-audit|-info|-discover|-fingerprints|-stations|-processes|-logs|-log|-telemetry|-qr)$/.test(action)) return null;
    // src/modules/system.js:L844
    const poll = function(attempt) { if (isFinished || !modalContent.isConnected) { isFinished = true; return; } ... };
    ```
    ```sh
    # root/usr/lib/ark/common.sh:L3462
    *-status|*-status-*|*-stage|*-get|*-list|*-check|*-audit|*-info|*-discover|*-fingerprints|*-stations|*-processes|*-logs|*-log|*-telemetry|*-qr) return 0 ;;
    ```
  - Impacto: elimina contenção de `ark_mutation.lock` e banner bloqueante a cada 1,5s, além de interromper forks se o modal for fechado pelo backdrop (`L6B-P0-203`, `L6B-P1-205`).

### `updateTerminalLog()` [em `showPackageInstallProgressModal`] (`src/modules/system.js:L784-L792`) — Nota: S
- **O que faz e papel arquitetural:** Busca o log de instalação via `logCmd` e atualiza `terminalBox.textContent` com autoscroll.
- **Contrato / forma correta de chamar:** `updateTerminalLog()`.
- **Chamadores reais e ordem:** `src/modules/system.js:L805, L834, L873`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `textContent` em `<pre>`).
- **Confronto com upstream:** MDN `Node.textContent`.

### `finishSuccess()` [em `showPackageInstallProgressModal`] (`src/modules/system.js:L794-L824`) — Nota: A
- **O que faz e papel arquitetural:** Finaliza barra em 100%, atualiza log e inicia countdown de 3s para recarregar o painel.
- **Contrato / forma correta de chamar:** `finishSuccess(msg)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L876`.
- **Auditoria de engenharia:** Idempotente via `if (isFinished) return;`; limpa `pollTimer`; `cdInterval` de 3 ticks encerra com `location.reload()`. Falta limpar `sessionStorage.removeItem('ark_caps')` antes do reload (ao contrário de `pollFeatureInstall:L745`) para garantir que o menu reflita imediatamente os recursos instalados.
- **Confronto com upstream:** MDN `Window.setInterval`.
- **Sugestão (Nota A):** Limpar `sessionStorage.removeItem('ark_caps')` antes de `window.location.reload()`.

### `actionBtn.onclick` [em `finishSuccess`] (`src/modules/system.js:L811-L813`) — Nota: S
- **O que faz e papel arquitetural:** Recarrega imediatamente a página ao clicar no botão de conclusão.
- **Contrato / forma correta de chamar:** Handler de `actionBtn.onclick`.
- **Chamadores reais e ordem:** `src/modules/system.js:L811`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** API DOM padrão.

### `finishError()` [em `showPackageInstallProgressModal`] (`src/modules/system.js:L826-L842`) — Nota: S
- **O que faz e papel arquitetural:** Marca o modal em estado de erro, carrega o log final e habilita o botão Fechar.
- **Contrato / forma correta de chamar:** `finishError(errMsg)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L847, L880`.
- **Auditoria de engenharia:** Idempotente, limpa `pollTimer`, usa `replaceChildren` sem `innerHTML`.
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).

### `actionBtn.onclick` [em `finishError`] (`src/modules/system.js:L839-L841`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal após erro de instalação.
- **Contrato / forma correta de chamar:** Handler de `actionBtn.onclick`.
- **Chamadores reais e ordem:** `src/modules/system.js:L839`.
- **Auditoria de engenharia:** Seguro (preferível `closeModal()`).
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).

### `poll()` [em `showPackageInstallProgressModal`] (`src/modules/system.js:L844-L889`) — Nota: C
- **O que faz e papel arquitetural:** Loop de polling (1,5s) consultando `statusCmd`, `stageCmd` e `logCmd` até conclusão, erro ou 240 tentativas.
- **Contrato / forma correta de chamar:** `poll(attempt)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L884, L887, L904`.
- **Auditoria de engenharia:** Concentra os defeitos `L6B-P0-203` (`stageCmd` dispara banner de mutação e lock a cada 1,5s) e `L6B-P1-205` (não interrompe se `!modalContent.isConnected`, e `L852-L853` engolem erros via `.catch()`, tornando o `.catch()` de `L885` inalcançável para falhas de rede individuais — o que é bom para resiliência, mas esconde desconexões reais até 240 tentativas).
- **Confronto com upstream:** `formatters.js:L288`, `common.sh:L3462`.
- **Sugestão (Nota C):**
  - Antes (`src/modules/system.js:L844-L853`): `if (isFinished) return;` sem checar `modalContent.isConnected`, disparando `stageCmd` como mutação com lock a cada 1,5s.
  - Depois: `if (isFinished || !modalContent.isConnected) { isFinished = true; return; }` aliado à inclusão de `-stage` na whitelist read-only (`formatters.js:L288` e `common.sh:L3462`). Impacto: cessa imediatamente o polling se o modal for descartado e elimina lock contention.

### `loadMissingInstallLog()` (`src/modules/system.js:L906-L908`) — Nota: S
- **O que faz e papel arquitetural:** Lê o log da instalação em lote via `feature-install-missing-log`.
- **Contrato / forma correta de chamar:** `this.loadMissingInstallLog()`; RPC `['feature-install-missing-log']` (`L907`) → `ezsetup.sh:L2714` (confere).
- **Chamadores reais e ordem:** Nenhum chamador ativo em `src/` (substituído por `showPackageInstallProgressModal`).
- **Auditoria de engenharia:** Trivial, seguro.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `pollMissingInstall()` (`src/modules/system.js:L909-L917`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper de compatibilidade que abre `showPackageInstallProgressModal` para `feature-install-missing-*`.
- **Contrato / forma correta de chamar:** `this.pollMissingInstall(attempt)`.
- **Chamadores reais e ordem:** Nenhum chamador ativo em `src/`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** N/A.

### `installMissingFeatures()` (`src/modules/system.js:L918-L952`) — Nota: A
- **O que faz e papel arquitetural:** Modal de confirmação para instalação em lote de recursos leves faltantes (`feature-install-missing`), abrindo o modal de progresso após iniciar.
- **Contrato / forma correta de chamar:** `this.installMissingFeatures(keys)`; RPC `['feature-install-missing']` (`L929`) → `ezsetup.sh:L2617` (sem args — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3307`).
- **Auditoria de engenharia:** Confirmação clara, valida `r.code`, desabilita botão durante o RPC, trata `reloadAfterExpectedDisconnect`, sem XSS.
- **Confronto com upstream:** `ui.showModal`, `fs.exec`.
- **Sugestão (Nota A):** Limpar `sessionStorage.removeItem('ark_caps')` também no ramo `state === 'installed'` (`L932-L936`).

### `installFeature()` (`src/modules/system.js:L954-L994`) — Nota: A
- **O que faz e papel arquitetural:** Modal de confirmação para instalar recurso individual via `feature-install <key>` (com aviso especial de RAM para `speedtest` -> Fast.com e aviso de licença para `speedify`), iniciando `pollFeatureInstall`.
- **Contrato / forma correta de chamar:** `this.installFeature(key)`; RPC `['feature-install', key]` (`L971`) → `ezsetup.sh:L2441-L2442` (`$2`=key — confere).
- **Chamadores reais e ordem:** `system.js:L3139`, `vpn.js:L132, L1099`, `doctor_perf.js:L1044, L1171, L1234`, `storage_wol.js:L59, L324, L866, L1031`, `network_modals.js:L296, L553`, `render.js:L3081`.
- **Auditoria de engenharia:** Valida `r.code`, limpa `ark_caps`, boa confirmação para cada tipo de recurso, sem XSS. Pequeno detalhe: `L955` assume `feature` não-nulo (`feature.storage` em `L956`, `feature.package` em `L966`) — proteger com `const feature = this.feature(key) || {};`.
- **Confronto com upstream:** `ui.showModal`, `fs.exec`.
- **Sugestão (Nota A):** Usar `const feature = this.feature(key) || {};` em `L955`.

### `useTheme()` (`src/modules/system.js:L995-L1016`) — Nota: A
- **O que faz e papel arquitetural:** Modal de confirmação para troca de tema LuCI (`theme <key>`) com recarga da página.
- **Contrato / forma correta de chamar:** `this.useTheme(key)`; RPC `['theme', key]` (`L1005`) → `ezsetup.sh:L2727-L2728` (`$2`=target — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3089`).
- **Auditoria de engenharia:** Seguro contra XSS (usa arrays em `E()`); falta apenas desabilitar o botão "Usar tema" durante o `fs.exec` em `L1004` para evitar cliques repetidos.
- **Confronto com upstream:** `fs.exec`, `ui.showModal`.
- **Sugestão (Nota A):** Desabilitar `ev.currentTarget` durante a requisição em `L1004`.

### `requestReboot()` (`src/modules/system.js:L1018-L1022`) — Nota: A
- **O que faz e papel arquitetural:** Primeira etapa de confirmação de reinício: solicita token efêmero via `reboot-prepare` e abre `showRebootConfirmation(token)`.
- **Contrato / forma correta de chamar:** `this.requestReboot()`; RPC `['reboot-prepare']` (`L1020`) → `equipe-dashboard-control:L298` → `devices.sh:L2290` (sem args — confere; retorna token hex 8..64 chars).
- **Chamadores reais e ordem:** `render.js:L2199, L3026`.
- **Auditoria de engenharia:** Excelente design em 2 etapas com validação estrita do formato do token (`/^[0-9a-f]{8,64}$/`). Ponto menor: desabilitar botão "Continuar" durante o `fs.exec`.
- **Confronto com upstream:** `fs.exec`, `ui.showModal`.
- **Sugestão (Nota A):** Desabilitar o botão "Continuar" ao clicar em `L1019`.

### `showRebootConfirmation()` (`src/modules/system.js:L1023-L1032`) — Nota: B
- **O que faz e papel arquitetural:** Segunda etapa de confirmação de reinício com trava temporal de 2s (espelhando a exigência `ready=$((created + 2))` em `devices.sh:L2304`) antes de habilitar `reboot-confirm <token>`.
- **Contrato / forma correta de chamar:** `this.showRebootConfirmation(token)`; RPC `['reboot-confirm', token]` (`L1026`) → `devices.sh:L2299` (`$2`=token — confere).
- **Chamadores reais e ordem:** `requestReboot` (`system.js:L1020`).
- **Auditoria de engenharia:** Excelente dupla confirmação + proteção de armazenamento externo. **Defeito menor (`L6B-P1-205`):** `timer = window.setInterval(..., 100)` (`L1025`) roda a 10 Hz por 2 segundos e não limpa se o modal for fechado pelo backdrop/Escape (apenas no clique de Cancelar em `L1030`), embora expire sozinho em 2s.
- **Confronto com upstream:** MDN `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão (Nota B):** Adicionar `if (!finalButton.isConnected) { window.clearInterval(timer); return; }` no callback de `setInterval` e usar intervalo de `250ms` ou `500ms` em vez de `100ms`.

### `natCard()` (`src/modules/system.js:L1033-L1108`) — Nota: A
- **O que faz e papel arquitetural:** Constrói o card colapsável "Motor NAT & Full Cone", agendando `updateNatStatus()` após 180ms.
- **Contrato / forma correta de chamar:** `this.natCard()`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1498`.
- **Auditoria de engenharia:** Seguro contra XSS (`E()` com arrays); usa `setupCardAccordion`. Ponto menor: o `setTimeout(..., 180)` em `L1075` dispara 1 fork de `nat-status` na montagem mesmo quando o card/aba está colapsado ou oculto.
- **Confronto com upstream:** `LuCI.dom.create`.
- **Sugestão (Nota A):** Carregar `updateNatStatus()` sob demanda ao expandir/exibir o painel de Rede/Jogos, ou manter o disparo único de boot (baixo impacto: 1x por carregamento).

### `click` [stunBtn em `natCard`] (`src/modules/system.js:L1061-L1061`) — Nota: S
- **O que faz e papel arquitetural:** Dispara o teste STUN ao vivo via `self.runNatStunProbe()`.
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-nat-stun-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1061`.
- **Auditoria de engenharia:** Limpo e direto.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `updateNatStatus()` (`src/modules/system.js:L1109-L1203`) — Nota: S
- **O que faz e papel arquitetural:** Consulta `nat-status` e atualiza grau de NAT, escopo WAN, motor ativo, alertas de conflito (CGNAT/Double NAT/DMZ+UPnP/Offload) e botões de Full Cone.
- **Contrato / forma correta de chamar:** `this.updateNatStatus()`; RPC `['nat-status']` (`L1111`) → `system.sh:L2066` (sem args — confere).
- **Chamadores reais e ordem:** `natCard` (`system.js:L1075`), `setNatFullconeMode` (`system.js:L1209`), `saveUpnpSettings` (`system.js:L1836`).
- **Auditoria de engenharia:** Seguro contra XSS (`textContent`, `E()` com arrays, `innerHTML = ''` apenas para limpar containers). Trata ausência de Full Cone no kernel oficial com explicação clara.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`), `LuCI.dom.create`.

### `addAlert()` [em `updateNatStatus`] (`src/modules/system.js:L1160-L1164`) — Nota: S
- **O que faz e papel arquitetural:** Anexa um bloco de alerta estilizado ao container `#ex-nat-alerts`.
- **Contrato / forma correta de chamar:** `addAlert(bg, bd, color, text)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1165-L1168`.
- **Auditoria de engenharia:** Seguro via `[text]` em `E()`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `mkBtn()` [em `updateNatStatus`] (`src/modules/system.js:L1176-L1184`) — Nota: S
- **O que faz e papel arquitetural:** Cria botão de seleção de modo Full Cone (0/1/2) com destaque de estado ativo.
- **Contrato / forma correta de chamar:** `mkBtn(modeVal, label)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1185, L1187, L1188, L1190`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [botão Full Cone em `mkBtn`] (`src/modules/system.js:L1182-L1182`) — Nota: S
- **O que faz e papel arquitetural:** Invoca `self.setNatFullconeMode(modeVal)`.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/system.js:L1182`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `setNatFullconeMode()` (`src/modules/system.js:L1204-L1213`) — Nota: S
- **O que faz e papel arquitetural:** Envia `nat-fullcone-set <0|1|2>` e atualiza o card NAT.
- **Contrato / forma correta de chamar:** `this.setNatFullconeMode(modeVal)`; RPC `['nat-fullcone-set', String(modeVal)]` (`L1206`) → `system.sh:L2069-L2071` → `nat_fullcone_set "$@"` (`$1`=0|1|2 — confere).
- **Chamadores reais e ordem:** `updateNatStatus` (`system.js:L1182`).
- **Auditoria de engenharia:** Valida `r.code`, notifica resultado, sem XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `runNatStunProbe()` (`src/modules/system.js:L1214-L1242`) — Nota: S
- **O que faz e papel arquitetural:** Executa sondagem STUN em tempo real (`nat-stun-probe`) e exibe IP externo, porta e comportamento EIM/Simétrico.
- **Contrato / forma correta de chamar:** `this.runNatStunProbe()`; RPC `['nat-stun-probe']` (`L1219`) → `system.sh:L2073` (sem args — confere; já listado como `readOnly` em `formatters.js:L289` e `common.sh:L3462`).
- **Chamadores reais e ordem:** `natCard` (`system.js:L1061`).
- **Auditoria de engenharia:** Desabilita botão durante a sondagem, trata erro e JSON inválido, usa `textContent` puro (zero XSS).
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `upnpCard()` (`src/modules/system.js:L1243-L1615`) — Nota: A
- **O que faz e papel arquitetural:** Constrói o card de configuração completa de `miniupnpd` (7 toggles, velocidades anunciadas, TTL, porta SOAP, servidor STUN e tabela de mapeamentos ativos), agendando `updateUpnpStatus()` em 260ms.
- **Contrato / forma correta de chamar:** `this.upnpCard()`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1499`.
- **Auditoria de engenharia:** Seguro contra XSS; touch targets de 40px respeitados. Ponto menor: o atributo `switch: ''` em `E('input', { type: 'checkbox', switch: '' })` (`L1265, L1273, ...`) aciona o switch nativo experimental do Safari 17.4+, podendo conflitar visualmente com o CSS customizado `.ex-switch-slider` em navegadores WebKit se não resetado por `appearance: none`. Além disso, `L1318-L1322` salva silenciosamente todos os parâmetros no evento `change` de qualquer toggle sem debouncing ou travamento dos checkboxes enquanto `saveUpnpSettings` executa (clique rápido em dois toggles aciona bloqueio de mutação do tx coordinator e reverte o 2º toggle).
- **Confronto com upstream:** `LuCI.dom.create`; `miniupnpd` UCI em OpenWrt (`https://openwrt.org/docs/guide-user/firewall/upnp/upnp_setup`).
- **Sugestão (Nota A):** Desabilitar temporariamente o grupo de checkboxes durante `saveUpnpSettings(true)` e remover o atributo `switch: ''` desnecessário (já existe `.ex-switch`).

### `updateSpeedKbsHint()` [em `upnpCard`] (`src/modules/system.js:L1353-L1361`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza a pílula de conversão `Mbps -> KB/s` (`* 128`, coerente com `system.sh:L472`).
- **Contrato / forma correta de chamar:** Listener de `input`/`change` em `downMbpsInput`/`upMbpsInput`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1371-L1372, L1383-L1384, L1484`.
- **Auditoria de engenharia:** Seguro via `textContent`; fórmula consistente com o backend.
- **Confronto com upstream:** OpenWrt `upnpd` UCI usa `download`/`upload` em KBytes/s (1 Mbps = 125 KB/s decimal ou 128 KiB/s binário; consistente com `system.sh:L472`).

### `makeToggleItem()` [em `upnpCard`] (`src/modules/system.js:L1387-L1401`) — Nota: S
- **O que faz e papel arquitetural:** Helper visual que monta uma linha título + descrição + switch de configuração UPnP.
- **Contrato / forma correta de chamar:** `makeToggleItem(title, descId, descText, inputEl)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1407, L1417, L1423, L1429, L1435, L1441, L1447`.
- **Auditoria de engenharia:** Limpo e seguro via arrays em `E()`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [Sincronizar SQM/WAN em `upnpCard`] (`src/modules/system.js:L1478-L1485`) — Nota: S
- **O que faz e papel arquitetural:** Preenche os campos de velocidade anunciada UPnP com a taxa auto-detectada (`self._upnpAutoSpeed`).
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-upnp-autospeed-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1478`.
- **Auditoria de engenharia:** Seguro e defensivo com fallback `1000`.
- **Confronto com upstream:** API DOM padrão.

### `click` [Reiniciar miniupnpd em `upnpCard`] (`src/modules/system.js:L1528-L1528`) — Nota: S
- **O que faz e papel arquitetural:** Dispara `self.restartUpnpDaemon()`.
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-upnp-restart-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1528`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Salvar UPnP em `upnpCard`] (`src/modules/system.js:L1535-L1535`) — Nota: S
- **O que faz e papel arquitetural:** Dispara `self.saveUpnpSettings(false)`.
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-upnp-save-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1535`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [Limpar Mapeamentos em `upnpCard`] (`src/modules/system.js:L1552-L1552`) — Nota: S
- **O que faz e papel arquitetural:** Dispara `self.clearUpnpLeases()`.
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-upnp-clear-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1552`.
- **Auditoria de engenharia:** Direto (ver observação de confirmação em `clearUpnpLeases`).
- **Confronto com upstream:** `LuCI.dom.attr`.

### `updateUpnpStatus()` (`src/modules/system.js:L1616-L1773`) — Nota: S
- **O que faz e papel arquitetural:** Consulta `upnp-status`, sincroniza todos os toggles/campos do card e renderiza a tabela de redirecionamentos ativos no firewall.
- **Contrato / forma correta de chamar:** `this.updateUpnpStatus()`; RPC `['upnp-status']` (`L1618`) → `system.sh:L2023` (sem args — confere).
- **Chamadores reais e ordem:** `upnpCard` (`L1578`), `saveUpnpSettings` (`L1837, L1844`), `deleteUpnpLease` (`L1852`), `clearUpnpLeases` (`L1865`), `restartUpnpDaemon` (`L1885`).
- **Auditoria de engenharia:** **Exemplar em segurança XSS:** `item.hostname` (vindo de DHCP) e `item.desc` (vindo de pacotes SOAP/UPnP arbitrários enviados por qualquer dispositivo na LAN!) são ambos inseridos via arrays `[hostLbl]` e `[descLbl]` em `E('td', ...)` (`L1733, L1742`), garantindo `createTextNode` sem qualquer execução de HTML. `leasesBody.innerHTML = ''` (`L1714`) é apenas limpeza.
- **Confronto com upstream:** `LuCI.dom.append` (`luci.js:L1318-L1323`).

### `click` [Revogar lease em `updateUpnpStatus`] (`src/modules/system.js:L1749-L1749`) — Nota: S
- **O que faz e papel arquitetural:** Chama `self.deleteUpnpLease(proto, extPort)` para revogar o mapeamento da linha.
- **Contrato / forma correta de chamar:** Callback de clique do botão `🗑️ Revogar`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1749`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `saveUpnpSettings()` (`src/modules/system.js:L1774-L1846`) — Nota: A
- **O que faz e papel arquitetural:** Coleta os 12 parâmetros do card UPnP e envia `upnp-save`, atualizando visibilidade de features e os cards NAT/UPnP.
- **Contrato / forma correta de chamar:** `this.saveUpnpSettings(silentToggle)`; RPC `['upnp-save', enabled, enableUpnp, enableNatpmp, secureMode, useStun, stunHost, cleanInterval, listenPort, downMbps, upMbps, igdv1, ipv6Pinholes]` (`L1808-L1822`) → `system.sh:L2051-L2053` → `upnp_save "$@"` (`system.sh:L414-L427`, `$1..$12` — **todos os 12 argumentos conferem exatamente em ordem e tipo!**).
- **Chamadores reais e ordem:** `upnpCard` (`system.js:L1320, L1535`).
- **Auditoria de engenharia:** Valida `r.code`, trata erro revertendo via `self.updateUpnpStatus()`, sem XSS. Ponto menor: quando `silentToggle === true` (toggles), não desabilita os checkboxes durante o RPC.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Desabilitar temporariamente os toggles durante a chamada em `silentToggle === true`.

### `deleteUpnpLease()` (`src/modules/system.js:L1847-L1856`) — Nota: S
- **O que faz e papel arquitetural:** Revoga uma porta específica via `upnp-delete-lease <proto> <extPort>` e recarrega a tabela.
- **Contrato / forma correta de chamar:** `this.deleteUpnpLease(proto, extPort)`; RPC `['upnp-delete-lease', String(proto), String(extPort)]` (`L1849`) → `system.sh:L2055-L2057` → `upnp_delete_lease "$@"` (`$1`=proto, `$2`=port — confere).
- **Chamadores reais e ordem:** `updateUpnpStatus` (`system.js:L1749`).
- **Auditoria de engenharia:** Valida `r.code`, seguro contra XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `clearUpnpLeases()` (`src/modules/system.js:L1857-L1870`) — Nota: A
- **O que faz e papel arquitetural:** Limpa todos os mapeamentos dinâmicos ativos via `upnp-clear-leases`.
- **Contrato / forma correta de chamar:** `this.clearUpnpLeases()`; RPC `['upnp-clear-leases']` (`L1861`) → `system.sh:L2059` (sem args — confere).
- **Chamadores reais e ordem:** `upnpCard` (`system.js:L1552`).
- **Auditoria de engenharia:** Valida `r.code`, desabilita botão durante o RPC. Ação potencialmente disruptiva (derruba sessões de jogos/chamadas ativas de toda a casa) sem confirmação em modal (`ui.showModal`).
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).
- **Sugestão (Nota A):** Pedir confirmação rápida via `ui.showModal` quando houver leases ativos antes de executar `upnp-clear-leases`.

### `restartUpnpDaemon()` (`src/modules/system.js:L1871-L1893`) — Nota: S
- **O que faz e papel arquitetural:** Reinicia o serviço `miniupnpd` via `upnp-restart` e atualiza o status.
- **Contrato / forma correta de chamar:** `this.restartUpnpDaemon()`; RPC `['upnp-restart']` (`L1878`) → `system.sh:L2062` (sem args — confere).
- **Chamadores reais e ordem:** `upnpCard` (`system.js:L1528`).
- **Auditoria de engenharia:** Trava o botão, valida `r.code`, restaura botão em sucesso/erro.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `dmzCard()` (`src/modules/system.js:L1894-L1980`) — Nota: S
- **O que faz e papel arquitetural:** Constrói o card colapsável de Zona Desmilitarizada (DMZ), abrindo `showDmzModal` ao ligar o switch e executando `dmz-set 0` ao desligar.
- **Contrato / forma correta de chamar:** `this.dmzCard()`; RPC `['dmz-set', '0']` (`L1914`) → `system.sh:L2019-L2021` → `dmz_set "$@"` (`$1`=0 — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L1500`.
- **Auditoria de engenharia:** Seguro contra XSS; exigir escolha no modal ao ativar evita ativar DMZ para IP obsoleto; valida `r.code` e reverte `chk.checked = true` em erro.
- **Confronto com upstream:** `fs.exec`, `LuCI.dom.create`.

### `click` [Escolher Dispositivo DMZ em `dmzCard`] (`src/modules/system.js:L1942-L1942`) — Nota: S
- **O que faz e papel arquitetural:** Abre `self.showDmzModal()`.
- **Contrato / forma correta de chamar:** Callback de clique de `#ex-dmz-action-btn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1942`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `updateDmzStatus()` (`src/modules/system.js:L1981-L2066`) — Nota: S
- **O que faz e papel arquitetural:** Consulta `dmz-status` e atualiza pílula, switch, preview do dispositivo em DMZ e rótulo do botão.
- **Contrato / forma correta de chamar:** `this.updateDmzStatus()`; RPC `['dmz-status']` (`L1983`) → `system.sh:L2016` (sem args — confere).
- **Chamadores reais e ordem:** `dmzCard` (`L1918, L1945`), `updateDmzStatus` (`L2041`), `showDmzModal` (`L2284, L2314`).
- **Auditoria de engenharia:** Seguro contra XSS (`devName`, `destIp`, `mac` inseridos via `textContent` e arrays em `E()`).
- **Confronto com upstream:** `fs.exec`, `LuCI.dom.append`.

### `click` [Desativar DMZ rápido em `updateDmzStatus`] (`src/modules/system.js:L2037-L2045`) — Nota: A
- **O que faz e papel arquitetural:** Desativa DMZ via `dmz-set 0` diretamente a partir do box de preview.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Desativar`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2037`.
- **Auditoria de engenharia:** Valida `r.code` e trata erro; poderia desabilitar o botão durante a execução.
- **Confronto com upstream:** `fs.exec`.
- **Sugestão (Nota A):** Receber `ev`, capturar `const btn = ev.currentTarget` e desabilitar durante o RPC.

### `showDmzModal()` (`src/modules/system.js:L2067-L2340`) — Nota: A
- **O que faz e papel arquitetural:** Modal de seleção de dispositivo LAN (unificando `self.devices`, leases DHCP, associações Wi-Fi, hosts estáticos e ARP) ou IP manual para configurar `dmz-set 1 <ip> <mac> <name>` (ou desativar).
- **Contrato / forma correta de chamar:** `this.showDmzModal()`; RPCs:
  1. `['dmz-status']` (`L2073`) → `system.sh:L2016` (confere).
  2. `['dmz-set', '0']` (`L2280`) → `system.sh:L2019` (confere).
  3. `['dmz-set', '1', finalIp, finalMac, finalName]` (`L2310`) → `system.sh:L2019` → `dmz_set` (`system.sh:L187-L193`: `$1`=enable, `$2`=ip, `$3`=mac, `$4`=name — **todos os 4 argumentos conferem**).
- **Chamadores reais e ordem:** `dmzCard` (`system.js:L1911, L1942`).
- **Auditoria de engenharia:** **Seguro contra XSS:** todos os hostnames DHCP/friendly names (`d.name`, `finalName`) são passados em arrays para `E()` (`L2253, L2313`). Ponto menor: em `L2236-L2242`, quando o usuário edita o IP manualmente no `ipInput` para um IP desconhecido, `selectedMac` e `selectedName` **não são limpos** — se o usuário antes clicou em um card e depois digitou outro IP manual, `L2307-L2308` enviará o MAC/nome do card anterior junto com o novo IP (fazendo o backend amarrar o MAC errado ao IP novo em `dhcp`!).
- **Confronto com upstream:** `dmz_set` (`system.sh:L200-L218` grava reserva DHCP estática se `mac` não for vazio).
- **Sugestão (Nota A):** No listener `input` de `ipInput` (`L2236`), resetar `selectedMac = ''; selectedName = '';` quando o IP digitado não corresponder ao card selecionado.

### `updateSelection()` [em `showDmzModal`] (`src/modules/system.js:L2221-L2234`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza estado selecionado (`selectedIp/Mac/Name`), campo `ipInput` e classe `.is-active` dos cards.
- **Contrato / forma correta de chamar:** `updateSelection(targetIp, targetMac, targetName)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2249`.
- **Auditoria de engenharia:** Limpa e bem estruturada.
- **Confronto com upstream:** API DOM padrão.

### `click` [card dispositivo em `showDmzModal`] (`src/modules/system.js:L2249-L2249`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o dispositivo clicado no grid DMZ.
- **Contrato / forma correta de chamar:** Callback de clique de cada `.ex-dmz-device-card`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2249`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [btnDisable em `showDmzModal`] (`src/modules/system.js:L2276-L2290`) — Nota: S
- **O que faz e papel arquitetural:** Desativa a DMZ via `dmz-set 0` com feedback no botão.
- **Contrato / forma correta de chamar:** Callback de clique de `btnDisable`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2276`.
- **Auditoria de engenharia:** Captura `btn = ev.currentTarget` sincronamente, valida `r.code`, fecha via `closeModal()`, reabilita em erro.
- **Confronto com upstream:** `fs.exec`, MDN `Event.currentTarget`.

### `click` [btnSave em `showDmzModal`] (`src/modules/system.js:L2296-L2320`) — Nota: A
- **O que faz e papel arquitetural:** Valida preenchimento do IP e salva DMZ via `dmz-set 1 <ip> <mac> <name>`.
- **Contrato / forma correta de chamar:** Callback de clique de `btnSave`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2296`.
- **Auditoria de engenharia:** Captura `btn` sincronamente, valida `r.code`, sem XSS. Ver observação em `showDmzModal` sobre `selectedMac`/`selectedName` residuais ao digitar IP manual.
- **Confronto com upstream:** `fs.exec`.
- **Sugestão (Nota A):** Limpar `selectedMac`/`selectedName` quando `matched` for falso e o usuário tiver editado `ipInput`.

### `showThermalModal()` (`src/modules/system.js:L2342-L2384`) — Nota: S
- **O que faz e papel arquitetural:** Exibe modal com leituras em tempo real de todos os sensores térmicos reportados em `hardwareInfo.thermal_sensors`.
- **Contrato / forma correta de chamar:** `this.showThermalModal()`.
- **Chamadores reais e ordem:** `src/modules/render.js:L585`.
- **Auditoria de engenharia:** Seguro contra XSS (todos os campos de sensor em arrays para `E()`), trata lista vazia, usa `_t()`.
- **Confronto com upstream:** `ui.showModal` (`ui.js:L3956`).

### `showNetworkModeModal()` (`src/modules/system.js:L2385-L2722`) — Nota: A
- **O que faz e papel arquitetural:** Consulta `system-network-mode-get` e abre modal para escolher entre Modo Roteador Principal, Ponto de Acesso (Dumb AP) e Modo HUB (Switch Gigabit L2), com configuração DHCP/estático e política de Wi-Fi no HUB.
- **Contrato / forma correta de chamar:** `this.showNetworkModeModal()`; RPC `['system-network-mode-get']` (`L2386`) → `network.sh:L1924` (sem args — confere).
- **Chamadores reais e ordem:** `render.js:L114`, `network.js:L2261`.
- **Auditoria de engenharia:** Seguro contra XSS (`E()` com arrays); excelente salvaguarda anti-lockout com IP de resgate e encaminhamento para confirmação temporal de 3s. Ponto menor: se o usuário selecionar `ap` ou `hub` em modo estático e digitar IP inválido (ex.: texto), não há regex IPv4 no cliente antes de abrir o modal de confirmação (`L2693` só checa `!ip`).
- **Confronto com upstream:** `fs.exec`, `ui.showModal`.
- **Sugestão (Nota A):** Validar formato IPv4 em `ip`, `mask` e `gw` em `L2693` antes de avançar para confirmação.

### `click` [Assistente Satélite em `showNetworkModeModal`] (`src/modules/system.js:L2586-L2591`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal atual e abre `this.showSatelliteWizardModal()`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2586`.
- **Auditoria de engenharia:** Usa `preventDefault()` e `stopPropagation()` corretamente (está dentro de `<label>` do radio button!).
- **Confronto com upstream:** API DOM padrão.

### `syncModeCards()` [em `showNetworkModeModal`] (`src/modules/system.js:L2638-L2654`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza destaque visual dos 3 cards de modo e visibilidade de `apOptionsBox`/`hubWifiBox`.
- **Contrato / forma correta de chamar:** Listener de `change` nos 3 radios de modo.
- **Chamadores reais e ordem:** `src/modules/system.js:L2656-L2658`.
- **Auditoria de engenharia:** Limpo, seguro via `textContent` e `style`.
- **Confronto com upstream:** API DOM padrão.

### `'click'` [Cancelar em `showNetworkModeModal`] (`src/modules/system.js:L2673-L2673`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal de modo de rede.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Cancelar`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2673`.
- **Auditoria de engenharia:** Seguro (preferível `closeModal`).
- **Confronto com upstream:** `ui.hideModal` (`ui.js:L3982`).

### `'click'` [Continuar para Confirmação em `showNetworkModeModal`] (`src/modules/system.js:L2678-L2713`) — Nota: A
- **O que faz e papel arquitetural:** Monta `cmdArgs` para `system-network-mode-set` e abre `showNetworkModeConfirmation`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2678`.
- **Auditoria de engenharia:** **Conferência exata de argumentos RPC** contra `network_ipv6_mwan.sh:L207-L220` (`system_network_mode_set`):
  - `['system-network-mode-set', 'ap'|'hub', 'static', ip, mask, gw, dns, (wifiPolicy se hub)]` → `$1`=target_mode, `$2`=static, `$3`=ip, `$4`=mask, `$5`=gw, `$6`=dns, `$7`=hub_wifi_policy (**conferem**).
  - `['system-network-mode-set', 'ap'|'hub', 'dhcp', (wifiPolicy se hub)]` → `$1`=target_mode, `$2`=dhcp, `$3`=hub_wifi_policy (**conferem**).
  - Nota: se `selectedMode === currentMode` em modo `ap` ou `hub`, permite reconfigurar IP/política Wi-Fi (correto), enquanto em `router` retorna cedo (`L2681`).
- **Confronto com upstream:** `network_ipv6_mwan.sh:L207-L220`.
- **Sugestão (Nota A):** Validar sintaxe IPv4 de `ip`/`mask`/`gw` no modo estático antes de prosseguir.

### `showNetworkModeConfirmation()` (`src/modules/system.js:L2723-L2837`) — Nota: B
- **O que faz e papel arquitetural:** Confirmação final com contagem regressiva de 3s para troca de modo de operação (`router`/`ap`/`hub`), executando `system-network-mode-set`.
- **Contrato / forma correta de chamar:** `this.showNetworkModeConfirmation(selectedMode, cmdArgs, diag, loadingMsg)`; RPC `finalCmdArgs` (`L2810-L2811`) → `network.sh:L1927` → `system_network_mode_set "$@"` (para `router`: `$1`=`router`, `$2`=`dhcpRestoreChoice` `'1'|'0'` — confere com `network_ipv6_mwan.sh:L215`).
- **Chamadores reais e ordem:** `showNetworkModeModal` (`system.js:L2712`).
- **Auditoria de engenharia:** **Defeitos reais:**
  1. Em `L2812-L2814`, **não verifica `r.code`**! Se `system-network-mode-set` rejeitar um IP/máscara inválido (exit 2), o painel fecha o modal e exibe sucesso (`reloadSoon(loadingMsg)`), mascarando o erro!
  2. Em `L2753`, `setInterval(..., 100)` (10 Hz por 3s) não verifica `finalButton.isConnected` caso o modal seja fechado via backdrop/Escape (`L6B-P1-205`).
  3. Em `L2818`, `addEventListener('click', ..., true)` passa `useCapture = true` no próprio botão (sem efeito prejudicial, apenas atípico).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), MDN `Window.setInterval`.
- **Sugestão (Nota B):**
  - Antes (`src/modules/system.js:L2811-L2814`):
    ```js
    fs.exec('/usr/sbin/equipe-dashboard-control', finalCmdArgs)
    .then(function(r) {
        reloadSoon(loadingMsg, 1500, false, true);
    })
    ```
  - Depois:
    ```js
    fs.exec('/usr/sbin/equipe-dashboard-control', finalCmdArgs)
    .then(function(r) {
        if (r && r.code) throw new Error(r.stderr || 'Falha ao alterar modo de rede');
        reloadSoon(loadingMsg, 1500, false, true);
    })
    ```
  - E no `setInterval`, encerrar se `!finalButton.isConnected`.

### `cancelModal()` [em `showNetworkModeConfirmation`] (`src/modules/system.js:L2799-L2802`) — Nota: S
- **O que faz e papel arquitetural:** Limpa `timer` e fecha o modal de confirmação.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Cancelar`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2832`.
- **Auditoria de engenharia:** Limpa `timer` adequadamente.
- **Confronto com upstream:** `ui.hideModal`.

### `showHardwareModal()` (`src/modules/system.js:L2838-L3045`) — Nota: D
- **O que faz e papel arquitetural:** Modal de especificações detalhadas do hardware (SoC/silício, CPU, térmicos, RAM, top 6 processos RSS ao vivo via `system-processes-telemetry`, Flash, portas, Wi-Fi) com botão de auto-calibração (`system-hardware-auto-tune`).
- **Contrato / forma correta de chamar:** `this.showHardwareModal()`. RPCs:
  1. `['system-hardware-auto-tune']` (`L2968`) → `system.sh:L2209` (sem args — confere).
  2. `['system-processes-telemetry']` (`L3002`) → `equipe-dashboard-control:L48` (fast-path awk sem carregar libs — confere).
- **Chamadores reais e ordem:** `render.js:L575, L584, L586, L587, L2507, L3005`.
- **Auditoria de engenharia:** **Bug real comprovado (`L6B-P0-204`):** em `L2983` (dentro do handler `click` de `autoTuneModalBtn`), o código executa:
  ```js
  self.triggerImmediateRefresh('Hardware calibrado com sucesso!', 'info', false);
  ```
  Porém **`const self = this;` NUNCA foi declarado em `showHardwareModal` (`L2838-L3045`)!** Em browsers, `self` resolve silenciosamente para o global `window.self` (o próprio objeto `Window`), onde `window.self.triggerImmediateRefresh` é `undefined`, lançando **sempre** `TypeError: self.triggerImmediateRefresh is not a function` logo após o auto-tune ter tido sucesso! O `.catch` em `L2987` captura esse `TypeError` e exibe uma notificação vermelha `'danger'` (`self.triggerImmediateRefresh is not a function`) **depois** de já ter exibido a notificação de sucesso e fechado o modal, deixando o dashboard sem refresh! Adicionalmente, em `L3002`, falta `.catch()` em `system-processes-telemetry` e `L3008` usa `topProcContainer.innerHTML = '<span ...>'` (string estática, mas evitável).
- **Confronto com upstream:** MDN `Window.self` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/self` — propriedade global somente-leitura que retorna a própria `Window`).
- **Sugestão (Nota D):**
  - Antes (`src/modules/system.js:L2838-L2840`):
    ```js
    showHardwareModal: function() {
        const hwInfo = (this.currentData && this.currentData.hardwareInfo) || {};
    ```
  - Depois:
    ```js
    showHardwareModal: function() {
        const self = this;
        const hwInfo = (this.currentData && this.currentData.hardwareInfo) || {};
    ```
  - E adicionar `.catch(function(){})` na chamada `system-processes-telemetry` (`L3002-L3019`). Impacto: elimina `TypeError` 100% reproduzível após clicar em "Otimizar Automaticamente por Hardware".

### `sectionBlock()` [em `showHardwareModal`] (`src/modules/system.js:L2847-L2858`) — Nota: S
- **O que faz e papel arquitetural:** Monta um bloco de seção estilizado no modal de hardware.
- **Contrato / forma correta de chamar:** `sectionBlock(title, icon, rows)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3024-L3038`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `LuCI.dom.create`.

### `infoItem()` [em `showHardwareModal`] (`src/modules/system.js:L2860-L2868`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza um par chave/valor com badge opcional para os cartões de hardware e processos.
- **Contrato / forma correta de chamar:** `infoItem(label, value, badge)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2874-L2958, L3016`.
- **Auditoria de engenharia:** Seguro contra XSS (incluindo nomes de processos `p.name` em `L3016`, passados como `[label]` em `E('span')`).
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [autoTuneModalBtn em `showHardwareModal`] (`src/modules/system.js:L2964-L2993`) — Nota: D
- **O que faz e papel arquitetural:** Executa `system-hardware-auto-tune`, exibe resumo da calibração, fecha o modal e tenta atualizar o dashboard.
- **Contrato / forma correta de chamar:** Callback de clique de `autoTuneModalBtn`; RPC `['system-hardware-auto-tune']` → `system.sh:L2209`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2964`.
- **Auditoria de engenharia:** **Bug real (`L6B-P0-204`):** falha em 100% dos casos de sucesso com `TypeError: self.triggerImmediateRefresh is not a function` por ausência de `const self = this;` em `showHardwareModal`. Também não checa `r.code` explicitamente antes de `res.ok` (mitigado por `if (res.ok)`).
- **Confronto com upstream:** MDN `Window.self` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/self`).
- **Sugestão (Nota D):**
  - Antes (`src/modules/system.js:L2851, L2964, L2983`): `showHardwareModal` sem `const self = this;` e `self.triggerImmediateRefresh(...)` resolvendo para `window.self`.
  - Depois: declarar `const self = this;` no topo de `showHardwareModal` (ou usar `L.bind(function() { ... this.triggerImmediateRefresh(...); }, this)` no listener de `autoTuneModalBtn`). Impacto: corrige `TypeError` 100% reproduzível após auto-tune bem-sucedido.

### `showFeatureCenter()` (`src/modules/system.js:L3046-L3429`) — Nota: A
- **O que faz e papel arquitetural:** Central de Recursos & Compatibilidade: gerencia Modo DEV, política de menus, otimização WAN, Doctor, nome/idioma/aparência/tema do painel, self-update, instalação em lote, IPv6, NTP, Starlink e a lista completa de serviços nativos e plugins opcionais.
- **Contrato / forma correta de chamar:** `this.showFeatureCenter()`.
- **Chamadores reais e ordem:** `system.js:L3544`, `render.js:L564, L2906, L3004`.
- **Auditoria de engenharia:** Seguro contra XSS (usa exclusivamente `E()` com arrays); preserva assinatura `_arkFeatureSignature` para diffing cirúrgico em `refreshFeatureCenterRows`. Observações menores:
  1. `L3051` declara `isLegacy` mas nunca a utiliza (dead local).
  2. `L3355` acessa `localStorage.getItem` fora de `try/catch`.
  3. Atribui `this._featureCenterRowBuilder = buildFeatureRow` (`L3354`), retendo closure com o estado do modal até a próxima abertura (impacto pequeno em RAM).
- **Confronto com upstream:** `ui.showModal`, `LuCI.dom.create`.
- **Sugestão (Nota A):** Remover variável morta `isLegacy` (`L3051`) e proteger `localStorage.getItem` (`L3355`) em `try/catch`.

### `updateColorFields()` [em `showFeatureCenter`] (`src/modules/system.js:L3070-L3075`) — Nota: S
- **O que faz e papel arquitetural:** Habilita os seletores de cor primária/secundária somente quando `appearanceMode.value === 'custom'`.
- **Contrato / forma correta de chamar:** Listener de `change` de `appearanceMode`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3076-L3077`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** API DOM padrão.

### `'click'` [Aplicar tema em `showFeatureCenter`] (`src/modules/system.js:L3088-L3090`) — Nota: S
- **O que faz e papel arquitetural:** Invoca `this.useTheme(themeSelect.value)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3088`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `buildFeatureRow()` [em `showFeatureCenter`] (`src/modules/system.js:L3097-L3238`) — Nota: S
- **O que faz e papel arquitetural:** Constrói a linha DOM de uma feature (nativa ou plugin) com estado, pílula, ações contextuais (ativar/desativar/instalar/remover/ocultar) e assinatura `_arkFeatureSignature` para diffing cirúrgico.
- **Contrato / forma correta de chamar:** `buildFeatureRow(key)`.
- **Chamadores reais e ordem:** `showFeatureCenter` (`L3242, L3243`), `refreshFeatureCenterRows` (`L3441`).
- **Auditoria de engenharia:** Bem desenhada, respeita isolamento de Modo AP/Satélite, hardware nativo de IRQ, guardrails de ZRAM (`showHighRamZramConfirmModal`/`showLowEndMipsZramConfirmModal`) e memória persistente (`user_disabled`/`user_removed`). Sem XSS.
- **Confronto com upstream:** `LuCI.dom.create`.

### `'click'` [Toggle nativo em `buildFeatureRow`] (`src/modules/system.js:L3130-L3130`) — Nota: S
- **O que faz e papel arquitetural:** Alterna serviço nativo ARK via `self.toggleFeatureState(key, !f.active)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., self)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3130`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `'click'` [Toggle plugin/ZRAM em `buildFeatureRow`] (`src/modules/system.js:L3152-L3158`) — Nota: S
- **O que faz e papel arquitetural:** Intercepta ativação de ZRAM em hardware High-RAM ou MIPS single-core com modais de confirmação dedicados, e nos demais casos chama `self.toggleFeatureState(key, !f.active)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., self)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3152`.
- **Auditoria de engenharia:** Excelente guarda contra efeitos indesejados de ZRAM; ambos os métodos (`showHighRamZramConfirmModal`, `showLowEndMipsZramConfirmModal`) existem em `doctor_perf.js`.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `'click'` [Remover plugin em `buildFeatureRow`] (`src/modules/system.js:L3165-L3165`) — Nota: S
- **O que faz e papel arquitetural:** Abre confirmação de desinstalação via `self.removeFeature(key)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., self)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3165`.
- **Auditoria de engenharia:** Sempre passa por modal de confirmação em `removeFeature`.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `'click'` [Desativar irqbalance nativo em `buildFeatureRow`] (`src/modules/system.js:L3172-L3172`) — Nota: S
- **O que faz e papel arquitetural:** Desativa `irqbalance` em hardware com DMA rings nativos via `self.toggleFeatureState('irqbalance', false)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., self)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3172`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `change` [devModeInput em `showFeatureCenter`] (`src/modules/system.js:L3251-L3253`) — Nota: S
- **O que faz e papel arquitetural:** Delega alteração do switch Modo DEV para `this.toggleDevMode(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3251`.
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `change` [showUninstInput em `showFeatureCenter`] (`src/modules/system.js:L3261-L3263`) — Nota: S
- **O que faz e papel arquitetural:** Delega política de exibição de plugins não instalados para `this.toggleShowUninstalledMenus(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3261`.
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `change` [starlinkAlwaysShowModalInput em `showFeatureCenter`] (`src/modules/system.js:L3360-L3362`) — Nota: S
- **O que faz e papel arquitetural:** Delega preferência de exibição fixa do painel Starlink para `this.toggleStarlinkAlwaysShow(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3360`.
- **Auditoria de engenharia:** Método alvo verificado em `src/modules/starlink.js:L135`.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `'click'` [Salvar aparência em `showFeatureCenter`] (`src/modules/system.js:L3409-L3411`) — Nota: S
- **O que faz e papel arquitetural:** Chama `this.setAppearance(appearanceMode.value, primary.value, secondary.value)`.
- **Contrato / forma correta de chamar:** Callback `L.bind(..., this)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3409`.
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `refreshFeatureCenterRows()` (`src/modules/system.js:L3430-L3454`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza cirurgicamente apenas as linhas do Feature Center cuja assinatura `_arkFeatureSignature` mudou, preservando scroll e foco de teclado.
- **Contrato / forma correta de chamar:** `this.refreshFeatureCenterRows()`.
- **Chamadores reais e ordem:** `lifecycle.js:L45, L141`, `render.js:L2258`.
- **Auditoria de engenharia:** Excelente engenharia de DOM (zero flicker, preserva `scrollTop` e `activeElement`).
- **Confronto com upstream:** MDN `Element.replaceWith`, `HTMLElement.focus({ preventScroll: true })`.

### `isDevMode()` (`src/modules/system.js:L3455-L3460`) — Nota: S
- **O que faz e papel arquitetural:** Lê flag de Modo Desenvolvedor de `this.capabilities` com fallback em `localStorage`.
- **Contrato / forma correta de chamar:** `this.isDevMode()`.
- **Chamadores reais e ordem:** `system.js:L3245`, `render.js:L3057, L3137`.
- **Auditoria de engenharia:** `localStorage` protegido em `try/catch`.
- **Confronto com upstream:** N/A.

### `isShowUninstalledMenus()` (`src/modules/system.js:L3461-L3466`) — Nota: S
- **O que faz e papel arquitetural:** Lê política de exibição de menus de recursos não instalados com fallback em `localStorage`.
- **Contrato / forma correta de chamar:** `this.isShowUninstalledMenus()`.
- **Chamadores reais e ordem:** `system.js:L3246`, `render.js:L3138`.
- **Auditoria de engenharia:** `localStorage` protegido em `try/catch`.
- **Confronto com upstream:** N/A.

### `toggleDevMode()` (`src/modules/system.js:L3467-L3502`) — Nota: S
- **O que faz e papel arquitetural:** Alterna Modo DEV via `feature-dev-mode <0|1>`, atualizando `capabilities`, `localStorage`, UI do modal e visibilidade global dos menus.
- **Contrato / forma correta de chamar:** `this.toggleDevMode(inputEl)`; RPC `['feature-dev-mode', desired ? '1' : '0']` (`L3470`) → `ezsetup.sh:L2404-L2417` (`$2`=0|1 — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3252`).
- **Auditoria de engenharia:** Valida `r.code`, desabilita/reverte input em erro, sem XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `toggleShowUninstalledMenus()` (`src/modules/system.js:L3503-L3534`) — Nota: S
- **O que faz e papel arquitetural:** Alterna exibição de plugins não instalados nos menus via `feature-menu-policy <0|1>`.
- **Contrato / forma correta de chamar:** `this.toggleShowUninstalledMenus(inputEl)`; RPC `['feature-menu-policy', desired ? '1' : '0']` (`L3506`) → `ezsetup.sh:L2419-L2431` (`$2`=0|1 — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3262`).
- **Auditoria de engenharia:** Valida `r.code`, desabilita/reverte input em erro, sem XSS.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `confirmFeatureChange()` (`src/modules/system.js:L3535-L3559`) — Nota: S
- **O que faz e papel arquitetural:** Verifica em até 3 tentativas (espaçadas em 800ms) se `triggerImmediateRefresh` confirmou o novo estado UCI/runtime de uma feature, reabrindo o Feature Center se solicitado.
- **Contrato / forma correta de chamar:** `this.confirmFeatureChange(key, expected, message, reopenCenter)`.
- **Chamadores reais e ordem:** `runFeatureMutation` (`system.js:L3582`), `adblock.js:L833`.
- **Auditoria de engenharia:** Implementa verificação real de pós-condição ("Zero Falso Positivo"), limite estrito de 3 tentativas sem risco de loop infinito.
- **Confronto com upstream:** N/A (orquestração SPA).

### `verify()` [em `confirmFeatureChange`] (`src/modules/system.js:L3537-L3557`) — Nota: S
- **O que faz e papel arquitetural:** Recursão controlada (tentativas 1..3) comparando `self.feature(key)` com `expected`.
- **Contrato / forma correta de chamar:** `verify(attempt)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3553, L3558`.
- **Auditoria de engenharia:** Limpa e limitada a 3 iterações; escapa `key` no seletor (todos os `key` são chaves controladas de `FEATURE_META`).
- **Confronto com upstream:** MDN `Element.scrollIntoView`.

### `refreshChangedFeatureCard()` (`src/modules/system.js:L3560-L3574`) — Nota: S
- **O que faz e papel arquitetural:** Reconstrói e substitui no DOM os cards `adblock` ou `speedify` preservando ID, atributos `data-ark-*`, visibilidade e estado expandido do acordeão.
- **Contrato / forma correta de chamar:** `this.refreshChangedFeatureCard(key)`.
- **Chamadores reais e ordem:** `confirmFeatureChange` (`system.js:L3542`).
- **Auditoria de engenharia:** Seguro e bem projetado.
- **Confronto com upstream:** MDN `Element.replaceWith`.

### `runFeatureMutation()` (`src/modules/system.js:L3575-L3591`) — Nota: S
- **O que faz e papel arquitetural:** Executa mutações de feature com trava de reentrância por chave (`_featureMutationPending[key]`), fecha modal se necessário e encadeia `confirmFeatureChange`.
- **Contrato / forma correta de chamar:** `this.runFeatureMutation(key, args, expected, message, reopenCenter)`.
- **Chamadores reais e ordem:** `setFeatureHidden` (`system.js:L83`), `toggleFeatureState` (`system.js:L3599, L3618`), `removeFeature` (`system.js:L3647`), `adblock.js:L32`.
- **Auditoria de engenharia:** Sempre libera `delete pending[key]` no `.then` terminal (mesmo após erro), valida `r.code` e trata `reloadAfterExpectedDisconnect`.
- **Confronto com upstream:** `fs.exec` (`fs.js:L268`).

### `toggleFeatureState()` (`src/modules/system.js:L3592-L3625`) — Nota: S
- **O que faz e papel arquitetural:** Ativa recurso imediatamente via `feature-toggle <key> 1` (delegando `sqm` para `setGamerSqmState`) ou abre modal de confirmação segura para desativação (`feature-toggle <key> 0`).
- **Contrato / forma correta de chamar:** `this.toggleFeatureState(key, desired)`; RPC `['feature-toggle', key, '1'|'0']` (`L3599, L3618`) → `ezsetup.sh:L2398-L2399` (`$2`=key, `$3`=1|0 — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3130, L3157, L3172`), `render.js:L3101`.
- **Auditoria de engenharia:** Confirmação detalhada antes de desativar; `meta.name` vem de `FEATURE_META` (ou `key` controlado); seguro.
- **Confronto com upstream:** `ui.showModal`, `fs.exec`.

### `'click'` [Confirmar Desativação em `toggleFeatureState`] (`src/modules/system.js:L3615-L3621`) — Nota: S
- **O que faz e papel arquitetural:** Desabilita o botão, executa `runFeatureMutation` de desativação e restaura o botão se não confirmado e ainda conectado.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/system.js:L3615`.
- **Auditoria de engenharia:** Exemplar: captura `btn` sincronamente e checa `btn.isConnected` ao restaurar!
- **Confronto com upstream:** MDN `Event.currentTarget`, `Node.isConnected`.

### `removeFeature()` (`src/modules/system.js:L3626-L3654`) — Nota: S
- **O que faz e papel arquitetural:** Exibe modal de confirmação detalhado explicando limpeza e ocultação de menu, executando `feature-remove <key>`.
- **Contrato / forma correta de chamar:** `this.removeFeature(key)`; RPC `['feature-remove', key]` (`L3647`) → `ezsetup.sh:L2401-L2402` (`$2`=key — confere).
- **Chamadores reais e ordem:** `showFeatureCenter` (`system.js:L3165`), `render.js:L1093, L3112`.
- **Auditoria de engenharia:** Confirmação obrigatória antes de ação destrutiva, sem XSS.
- **Confronto com upstream:** `ui.showModal`, `fs.exec`.

### `'click'` [Confirmar Remoção em `removeFeature`] (`src/modules/system.js:L3644-L3650`) — Nota: S
- **O que faz e papel arquitetural:** Desabilita o botão, dispara `feature-remove` via `runFeatureMutation` e restaura o botão se falhar enquanto conectado.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/system.js:L3644`.
- **Auditoria de engenharia:** Exemplar uso de `btn = ev && ev.currentTarget` e `btn.isConnected`.
- **Confronto com upstream:** MDN `Event.currentTarget`, `Node.isConnected`.

### `showNtpModal()` (`src/modules/system.js:L3655-L3813`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `ntp-status` e exibe modal com relógio/fuso do roteador vs navegador, toggle de interceptação UDP 123 (`ntp-intercept-toggle`), pool de servidores e botões para sincronizar com o navegador (`ntp-sync-browser`) ou aplicar pool padrão (`ntp-configure-smart`).
- **Contrato / forma correta de chamar:** `this.showNtpModal()`. RPCs:
  1. `['ntp-status']` (`L3661`) → `system.sh:L2240` (sem args — confere).
  2. `['ntp-intercept-toggle', desired]` (`L3712`) → `system.sh:L2249-L2250` (`$2`=0|1 — confere).
  3. `['ntp-sync-browser', String(nowEpoch), browserTz, String(browserOffsetMin)]` (`L3766`) → `system.sh:L2243-L2244` → `ntp_sync_browser "$2" "$3" "$4"` (`system.sh:L1861-L1864` — **todos os 3 argumentos conferem**).
  4. `['ntp-configure-smart']` (`L3785`) → `system.sh:L2246` (sem args — confere).
- **Chamadores reais e ordem:** `system.js:L3325, L3715, L3769, L3788`, `render.js:L564`.
- **Auditoria de engenharia:** Seguro contra XSS (`E()` com arrays). Contém bug real no handler `change` de `interceptCheckbox` (`L3709-L3720`, detalhado na ficha seguinte). Também, `L3667` usa `toLocaleString('pt-BR')` hardcoded em vez de seguir `dashboardLanguage`.
- **Confronto com upstream:** `fs.exec`, `ui.showModal`, MDN `Event.currentTarget`.
- **Sugestão (Nota B):** Corrigir `ev.currentTarget` assíncrono em `L3717` e usar locale derivado de `dashboardLanguage` em `L3667`.

### `change` [interceptCheckbox em `showNtpModal`] (`src/modules/system.js:L3709-L3720`) — Nota: D
- **O que faz e papel arquitetural:** Alterna interceptação NTP UDP 123 na LAN via `ntp-intercept-toggle <0|1>`.
- **Contrato / forma correta de chamar:** Handler `change` de `interceptCheckbox`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3709`.
- **Auditoria de engenharia:** **Bug real (`L6B-P0-205`):** no `.catch()` (`L3717`), executa `ev.currentTarget.disabled = false;` sem salvar `const chk = ev.currentTarget;` antes do `fs.exec`. Em tempo assíncrono, `ev.currentTarget` é **`null`** (MDN `Event.currentTarget`), lançando `TypeError: Cannot set properties of null (setting 'disabled')` em qualquer erro do RPC — o checkbox fica travado para sempre, não reverte `.checked` e a notificação de erro em `L3718` nunca é exibida!
- **Confronto com upstream:** MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`).
- **Sugestão (Nota D):**
  - Antes (`src/modules/system.js:L3709-L3719`):
    ```js
    change: function(ev) {
        const desired = ev.currentTarget.checked ? '1' : '0';
        ev.currentTarget.disabled = true;
        fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-intercept-toggle', desired]).then(...).catch(function(e) {
            ev.currentTarget.disabled = false;
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        });
    }
    ```
  - Depois:
    ```js
    change: function(ev) {
        const chk = ev.currentTarget;
        const desired = chk.checked ? '1' : '0';
        chk.disabled = true;
        fs.exec('/usr/sbin/equipe-dashboard-control', ['ntp-intercept-toggle', desired]).then(...).catch(function(e) {
            chk.disabled = false;
            chk.checked = (desired !== '1');
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        });
    }
    ```

### `click` [syncBrowserBtn em `showNtpModal`] (`src/modules/system.js:L3761-L3775`) — Nota: S
- **O que faz e papel arquitetural:** Envia epoch, fuso IANA e offset do navegador para `ntp-sync-browser` e recarrega o modal.
- **Contrato / forma correta de chamar:** Callback de clique de `syncBrowserBtn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3761`.
- **Auditoria de engenharia:** Captura `b = ev.currentTarget` sincronamente, valida `r.code`, restaura botão em erro, sem XSS.
- **Confronto com upstream:** `fs.exec`, MDN `Intl.DateTimeFormat`.

### `click` [resetPoolBtn em `showNtpModal`] (`src/modules/system.js:L3781-L3794`) — Nota: S
- **O que faz e papel arquitetural:** Reaplica o pool resiliente NTP padrão via `ntp-configure-smart` e recarrega o modal.
- **Contrato / forma correta de chamar:** Callback de clique de `resetPoolBtn`.
- **Chamadores reais e ordem:** `src/modules/system.js:L3781`.
- **Auditoria de engenharia:** Captura `b = ev.currentTarget` sincronamente, valida `r.code`, restaura botão em erro.
- **Confronto com upstream:** `fs.exec`.

---

## 3. `src/modules/network_modals.js`

`Funções encontradas: 40 | Funções auditadas: 40/40`
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/network_modals.js`

### `showWanOptimizationsModal()` (`src/modules/network_modals.js:L3-L594`) — Nota: D
- **O que faz e papel arquitetural:** Consulta `wan-optimize-status` e abre o modal de otimização de conexão WAN (presets de operadora, overhead SQM/CAKE, controle de MTU auto/manual com PMTUD, TCP Turbo, Flow Offloading, IRQ Balance e IGMP Snooping), aplicando via `wan-optimize-set`.
- **Contrato / forma correta de chamar:** `this.showWanOptimizationsModal(iface)`. RPCs:
  1. `['wan-optimize-status', 'iface=' + iface]` (`L5`) → `network.sh:L1945-L1951` (confere).
  2. `['wan-probe-mtu', 'iface=' + opt.iface]` (`L180`) → `network.sh:L1932-L1938` (confere).
  3. `['wan-optimize-set', 'iface=...', 'preset=...', 'tcp_turbo=...', 'flow_offload=...', 'linklayer_profile=...', 'baby_jumbo=...', 'mtu_mode=...', 'manual_mtu=...', 'enable_sqm=...', 'irqbalance=...', 'igmp_snooping=...']` (`L562-L576`) → `network.sh:L2050-L2070` (todas as 11 chaves existem no `case` — **conferem**).
- **Chamadores reais e ordem:** `network.js:L2222` (`which`), `system.js:L3335` (sem argumento -> cai no default `'wan'`).
- **Auditoria de engenharia:** **BUG CRÍTICO (`L6B-P0-206`) — `ReferenceError` QUE QUEBRA A ABERTURA DO MODAL EM HARDWARE MULTICORE SEM `irqbalance_native`!**
  - Na linha `L23`:
    ```js
    const isNativeHwIrq = !isSingleCore && (!!opt.irqbalance_native || !!irqbalanceFeat.native_hw || (irqbalanceFeat.reason && (irqbalanceFeat.reason.indexOf('nativamente') !== -1 || irqbalanceFeat.reason.indexOf('Desnecessário') !== -1)));
    ```
  - **`irqbalanceFeat` NÃO ESTÁ DECLARADO em lugar nenhum do arquivo nem do bundle inteiro** (`rg -n irqbalanceFeat src/` retorna unicamente esta linha `L23`)!
  - Em qualquer roteador multicore (`!isSingleCore === true`) cujo hardware **não** possua `opt.irqbalance_native === 1` (ex.: roteadores ARM/x86/MIPS dual/quad-core comuns sem `ark_has_native_hw_queues`, ou VMs de teste), o curto-circuito `||` avalia `!!irqbalanceFeat.native_hw` e lança **`ReferenceError: irqbalanceFeat is not defined`**, caindo no `.catch` da linha `L591` (`"Falha ao carregar estado: irqbalanceFeat is not defined"`) e **impedindo completamente a abertura do modal "Otimização de Conexão"!**
  - **Bug secundário de UX/lock (`L6B-P1-206`):** `wan-probe-mtu` (`L180`) é somente-leitura, mas não consta como read-only em `classifyArkMutation` (`formatters.js:L288`) nem em `ark_is_readonly_action` (`common.sh:L3462`), exibindo o banner bloqueante de mutação ao testar MTU; além disso `L180` não checa `res.code`.
  - **Bug de título / XSS defensivo:** `L590` concatena `opt.label` e `opt.proto` no título de `ui.showModal(...)` (ambos vêm do UCI/script com valores controlados `WAN1`/`pppoe`/`dhcp`, mas boa prática é escapar com `arkEscapeHtml`).
  - **Conflito lógico menor (`L565` vs `L568`):** quando o usuário ativa `flowOffload` mantendo `selectedPreset = 'auto'` (em PPPoE), o frontend envia `preset=auto`, `flow_offload=1`, `linklayer_profile=none`, mas `network.sh:L2076-L2096` recalcula `effective_preset='xpon_bridge'` e **sobrescreve `linklayer_profile='vdsl_44'`**, falhando com exit 3 em `network.sh:L2105` se SQM não estiver instalado!
- **Confronto com upstream:** MDN `Strict mode` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Strict_mode`) e MDN `ReferenceError` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/ReferenceError`); `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276`), OpenWrt `rpcd` (`https://openwrt.org/docs/techref/rpcd`), `network.sh:L2075-L2106`.
- **Sugestão (Nota D):**
  - Antes (`src/modules/network_modals.js:L20-L24`):
    ```js
    const hw = (self.capabilities && self.capabilities.hardware) || {};
    const isSingleCore = hw.cpu_cores <= 1;
    const isLowRam = (hw.mem_total_mb || 128) < 256;
    const isNativeHwIrq = !isSingleCore && (!!opt.irqbalance_native || !!irqbalanceFeat.native_hw || (irqbalanceFeat.reason && (irqbalanceFeat.reason.indexOf('nativamente') !== -1 || irqbalanceFeat.reason.indexOf('Desnecessário') !== -1)));
    ```
  - Depois:
    ```js
    const hw = (self.capabilities && self.capabilities.hardware) || {};
    const irqbalanceFeat = (self.feature && self.feature('irqbalance')) || {};
    const isSingleCore = hw.cpu_cores <= 1;
    const isLowRam = (hw.mem_total_mb || 128) < 256;
    const isNativeHwIrq = !isSingleCore && (!!opt.irqbalance_native || !!irqbalanceFeat.native_hw || (irqbalanceFeat.reason && (irqbalanceFeat.reason.indexOf('nativamente') !== -1 || irqbalanceFeat.reason.indexOf('Desnecessário') !== -1)));
    ```
  - Adicionalmente, adicionar `wan-probe-mtu` como read-only em `formatters.js` e `common.sh`, checar `res.code` em `L180` e enviar `preset=custom` quando `effectiveFlowOffload` sobrescrever o `linklayer_profile`.

### `profileById()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L71-L71`) — Nota: S
- **O que faz e papel arquitetural:** Busca metadados de preset por `id` com fallback para `presets[0]` (`auto`).
- **Contrato / forma correta de chamar:** `profileById(id)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L72, L384, L462`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** N/A.

### `effectiveProfile()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L72-L72`) — Nota: S
- **O que faz e papel arquitetural:** Resolve o perfil efetivo considerando `opt.detected_profile` quando `selectedPreset === 'auto'`.
- **Contrato / forma correta de chamar:** `effectiveProfile()`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L330`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** N/A.

### `click` [mtuModeAutoBtn em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L102-L102`) — Nota: S
- **O que faz e papel arquitetural:** Alterna modo de MTU para `'auto'` (Fast PMTUD + Baby Jumbo) e atualiza UI.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L102`.
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [mtuModeManualBtn em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L109-L109`) — Nota: S
- **O que faz e papel arquitetural:** Alterna modo de MTU para `'manual'` e atualiza UI.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L109`.
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `updateMtuCascadeHint()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L125-L138`) — Nota: S
- **O que faz e papel arquitetural:** Recalcula e exibe a propagação em cascata de MSS IPv4 (`MTU-40`), MSS IPv6 (`MTU-60`), `ra_mtu` e MTU WireGuard (`MTU-80`).
- **Contrato / forma correta de chamar:** `updateMtuCascadeHint()`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L147, L160, L316`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `removeChild` loop + `E()` com arrays); cálculos conforme RFC 879 / RFC 8200 / WireGuard overhead (80B IPv6+UDP+WG).
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [chip MTU em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L156-L161`) — Nota: S
- **O que faz e papel arquitetural:** Aplica um preset numérico de MTU (1492/1500/1460/1420/1380/2000) ao input manual e atualiza cascata.
- **Contrato / forma correta de chamar:** Callback de clique de cada chip MTU.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L156`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `updateSqmDependency()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L264-L299`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o painel de dependência entre perfil de linklayer e SQM/CAKE (respeitando bloqueio em Modo AP/Satélite e oferecendo instalação quando ausente).
- **Contrato / forma correta de chamar:** `updateSqmDependency()`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L378, L445, L455, L588`.
- **Auditoria de engenharia:** Seguro via `removeChild` + `E()` com arrays.
- **Confronto com upstream:** `LuCI.dom.create`.

### `updateUI()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L301-L379`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza botões ativos, switches, badges, alertas de RAM/Flow Offloading/IGMP e chama `updateSqmDependency()`.
- **Contrato / forma correta de chamar:** `updateUI()`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L102, L109, L248, L396, L432, L439, L446, L448, L449, L456`.
- **Auditoria de engenharia:** Seguro contra XSS (usa `textContent` e `E()` com arrays).
- **Confronto com upstream:** `LuCI.dom.create`.

### `applyPreset()` [em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L381-L397`) — Nota: S
- **O que faz e papel arquitetural:** Aplica o perfil de operadora escolhido ajustando `linklayerProfile`, `babyJumbo` e `enableSqmInput`.
- **Contrato / forma correta de chamar:** `applyPreset(presetId, isInit)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L406, L458`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `click` [presetBtn em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L406-L406`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o preset clicado via `applyPreset(p.id, false)`.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L406`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `click` [chip linklayer em `showWanOptimizationsModal`] (`src/modules/network_modals.js:L424-L433`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona manualmente um perfil de overhead SQM (desligando Flow Offload quando overhead != `'none'`).
- **Contrato / forma correta de chamar:** Callback de clique de cada chip de linklayer.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L424`.
- **Auditoria de engenharia:** Seguro e coerente com exclusão mútua CAKE vs Flow Offload.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `editLan()` (`src/modules/network_modals.js:L595-L849`) — Nota: B
- **O que faz e papel arquitetural:** Modal de edição da rede LAN/DHCP/DNS/IGMP Snooping com auto-sugestão de faixa DHCP e DNS, seguido de modal de confirmação que aplica `lan-save` e redireciona ao novo IP caso mude.
- **Contrato / forma correta de chamar:** `this.editLan()`; RPC `['lan-save', 'mode=...', 'router_ip=...', 'netmask=...', 'start_ip=...', 'end_ip=...', 'dns=...', 'dhcp_enabled=...', 'igmp_snooping=...']` (`L829-L830`) → `network.sh:L1224-L1240` (**todas as 8 chaves conferem exatamente**).
- **Chamadores reais e ordem:** `render.js:L460, L1440`.
- **Auditoria de engenharia:** Seguro contra XSS (todos os campos no resumo de confirmação passados em arrays para `E()`); excelente confirmação em 2 passos. **Defeitos moderados:**
  1. **Bug booleano em `initialIgmpEnabled` (`L650` — `L6B-P1-208`):**
     ```js
     const initialIgmpEnabled = (state.igmp_snooping === true || state.igmp_snooping === '1' || state.igmp_snooping === 1 || String(state.igmp_snooping) !== 'false');
     ```
     Quando o backend retorna `igmp_snooping: 0` ou `'0'` (desativado!), `String(0) !== 'false'` é **`true`**! Logo o switch IGMP Snooping abre **sempre ligado** mesmo quando desativado no roteador, e salvar qualquer alteração de LAN reativa silenciosamente o IGMP Snooping!
  2. Em `L825`, o botão `'Voltar'` do modal de confirmação chama `closeModal` (fecha tudo perdendo os campos digitados) em vez de voltar para o formulário.
- **Confronto com upstream:** MDN `Boolean` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Boolean`) e MDN `String` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/String` — coerção `String(0) === '0' !== 'false'`, avaliando para `true`).
- **Sugestão (Nota B):**
  - Antes (`src/modules/network_modals.js:L650`):
    ```js
    const initialIgmpEnabled = (state.igmp_snooping === true || state.igmp_snooping === '1' || state.igmp_snooping === 1 || String(state.igmp_snooping) !== 'false');
    ```
  - Depois:
    ```js
    const initialIgmpEnabled = (state.igmp_snooping === undefined) ? true : (state.igmp_snooping === true || state.igmp_snooping === '1' || state.igmp_snooping === 1);
    ```

### `makeSelect()` [em `editLan`] (`src/modules/network_modals.js:L597-L597`) — Nota: S
- **O que faz e papel arquitetural:** Monta `<select>` de modelo de rede (`preset192`/`preset10`/`manual`).
- **Contrato / forma correta de chamar:** `makeSelect(value, items)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L598`.
- **Auditoria de engenharia:** Seguro via `E('option', ..., [i[1]])`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `field()` [em `editLan`] (`src/modules/network_modals.js:L610-L610`) — Nota: S
- **O que faz e papel arquitetural:** Helper local de `<label>` para campos do formulário LAN.
- **Contrato / forma correta de chamar:** `field(label, node, hint)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L770-L777`.
- **Auditoria de engenharia:** Seguro; mesma duplicação menor de helper já notada em `wifi.js`.
- **Confronto com upstream:** `LuCI.dom.create`.

### `isSameSubnet24()` [em `editLan`] (`src/modules/network_modals.js:L670-L674`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se dois IPs IPv4 compartilham os 3 primeiros octetos (`/24`).
- **Contrato / forma correta de chamar:** `isSameSubnet24(ipA, ipB)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L681`.
- **Auditoria de engenharia:** Pura e defensiva.
- **Confronto com upstream:** N/A.

### `suggestDns()` [em `editLan`] (`src/modules/network_modals.js:L676-L688`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `dns1`/`dns2`/`dns3` automaticamente quando acompanham o IP do roteador e não foram customizados.
- **Contrato / forma correta de chamar:** `suggestDns(newIp)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L700, L726, L732, L747`.
- **Auditoria de engenharia:** Boa heurística com flag `dns1Touched`.
- **Confronto com upstream:** N/A.

### `suggestDhcp()` [em `editLan`] (`src/modules/network_modals.js:L690-L695`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza faixa inicial/final DHCP (`.10` a `.254`) conforme o IP do roteador.
- **Contrato / forma correta de chamar:** `suggestDhcp(force)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L699, L746, L749`.
- **Auditoria de engenharia:** Respeita `dhcpTouched`.
- **Confronto com upstream:** N/A.

### `onRouterIpChange()` [em `editLan`] (`src/modules/network_modals.js:L697-L702`) — Nota: S
- **O que faz e papel arquitetural:** Dispara `suggestDhcp` e `suggestDns` quando o IP do roteador muda em modo manual.
- **Contrato / forma correta de chamar:** `onRouterIpChange(force)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L759-L760`.
- **Auditoria de engenharia:** Limpa e sem efeitos colaterais indesejados.
- **Confronto com upstream:** N/A.

### `updateDhcpFields()` [em `editLan`] (`src/modules/network_modals.js:L704-L719`) — Nota: S
- **O que faz e papel arquitetural:** Alterna texto de status, aviso e estado `disabled`/opacidade dos campos de faixa DHCP.
- **Contrato / forma correta de chamar:** Listener de `change` de `dhcpInput`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L752`.
- **Auditoria de engenharia:** Seguro via `textContent`.
- **Confronto com upstream:** API DOM padrão.

### `applyPreset()` [em `editLan`] (`src/modules/network_modals.js:L721-L751`) — Nota: S
- **O que faz e papel arquitetural:** Aplica presets `192.168.1.1` ou `10.0.0.1` e controla habilitação dos inputs conforme modo manual/preset.
- **Contrato / forma correta de chamar:** `applyPreset(changed)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L761`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `disableIpv6Full()` (`src/modules/network_modals.js:L851-L871`) — Nota: S
- **O que faz e papel arquitetural:** Modal de confirmação para desativar completamente IPv6 com backup prévio via `ipv6-disable-full`.
- **Contrato / forma correta de chamar:** `this.disableIpv6Full()`; RPC `['ipv6-disable-full']` (`L858`) → `network.sh:L2807` (sem args — confere).
- **Chamadores reais e ordem:** Nenhum chamador ativo em `src/` (fluxo absorvido por `showIpv6Modal` Modo 1).
- **Auditoria de engenharia:** Captura `btn` sincronamente, valida `r.code`, trata `reloadAfterExpectedDisconnect`, sem XSS.
- **Confronto com upstream:** `fs.exec`, `ui.showModal`.

### `showIpv6Modal()` (`src/modules/network_modals.js:L873-L1157`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `ipv6-status` e exibe a Central de Conectividade IPv6 com 6 modos operacionais (`dual_stack`, `nptv6`, `ipv6_clat`, `selective`, `ipv4_only`, `ipv6_only` + `restore_clat`) e toggle de NDP Relay (`ipv6-relay-toggle`).
- **Contrato / forma correta de chamar:** `this.showIpv6Modal()`. RPCs:
  1. `['ipv6-status']` (`L878`) → `network.sh:L2793` (sem args — confere).
  2. `['ipv6-mode-set', newMode]` (`L960`) → `network.sh:L2796-L2797` → `set_ipv6_mode "$2"` (todos os 7 valores incluindo `restore_clat` existem em `network_ipv6_mwan.sh:L1560-L1694` — **conferem**).
  3. `['ipv6-relay-toggle', desired]` (`L1085`) → `network.sh:L2800-L2801` (`$2`=0|1 — confere).
- **Chamadores reais e ordem:** `network_modals.js:L785, L952, L1088`, `render.js:L1438, L1452, L1461`, `system.js:L3315`.
- **Auditoria de engenharia:** Seguro contra XSS (todos os campos `st.*` passados em arrays para `E()`). Contém bug real de `ev.currentTarget` assíncrono em `relayToggle` (`L1081-L1093`, ver ficha abaixo).
- **Confronto com upstream:** `fs.exec`, `ui.showModal`, MDN `Event.currentTarget`.
- **Sugestão (Nota B):** Corrigir `ev.currentTarget` em `L1090` (detalhado na ficha do handler `change` abaixo).

### `applyMode()` [em `showIpv6Modal`] (`src/modules/network_modals.js:L948-L975`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal de confirmação para aplicar o modo IPv6 escolhido (`ipv6-mode-set <newMode>`).
- **Contrato / forma correta de chamar:** `applyMode(newMode, label, promptMsg)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1003, L1037`.
- **Auditoria de engenharia:** Seguro (`label` vem apenas de `modeBadgeMeta` / literais de `renderModeCard`); confirmação explícita antes de recarregar rede/firewall.
- **Confronto com upstream:** `ui.showModal`.

### `click` [Confirmar modo IPv6 em `applyMode`] (`src/modules/network_modals.js:L956-L971`) — Nota: S
- **O que faz e papel arquitetural:** Executa `ipv6-mode-set <newMode>`, fecha modal e agenda reload de 2,2s.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Confirmar e aplicar`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L956`.
- **Auditoria de engenharia:** Captura `b = ev.currentTarget` sincronamente, valida `r.code`, trata `reloadAfterExpectedDisconnect`, restaura botão em erro.
- **Confronto com upstream:** `fs.exec`, MDN `Event.currentTarget`.

### `renderModeCard()` [em `showIpv6Modal`] (`src/modules/network_modals.js:L977-L1007`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza cada card de modo IPv6 com lista de benefícios e botão contextual (`Ativar Modo`, `Modo Ativo` ou `Desligar e Restaurar`).
- **Contrato / forma correta de chamar:** `renderModeCard(modeId, title, badgeText, description, benefitsList, isCurrent, onDeactivate)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1010, L1019, L1028, L1044, L1053, L1062`.
- **Auditoria de engenharia:** Limpa, acessível (`min-height: 40px`), sem XSS.
- **Confronto com upstream:** `LuCI.dom.create`.

### `click` [Ativar Modo em `renderModeCard`] (`src/modules/network_modals.js:L1003-L1003`) — Nota: S
- **O que faz e papel arquitetural:** Dispara `applyMode(modeId, title)`.
- **Contrato / forma correta de chamar:** Callback de clique.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1003`.
- **Auditoria de engenharia:** Trivial e seguro.
- **Confronto com upstream:** `LuCI.dom.attr`.

### `change` [relayToggle em `showIpv6Modal`] (`src/modules/network_modals.js:L1081-L1093`) — Nota: D
- **O que faz e papel arquitetural:** Alterna modo NDP Relay IPv6 via `ipv6-relay-toggle <0|1>` e recarrega o modal.
- **Contrato / forma correta de chamar:** Handler `change` de `relayToggle`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1081`.
- **Auditoria de engenharia:** **Bug real (`L6B-P0-207`):** em `L1090` (dentro do `.catch()` assíncrono), executa `ev.currentTarget.disabled = false;` sem salvar `const chk = ev.currentTarget` sincronamente! Após o retorno da Promise, `ev.currentTarget` é **`null`**, disparando `TypeError: Cannot set properties of null (setting 'disabled')`, travando o switch, sem reverter `checked` e engolindo a notificação de erro de `L1091`!
- **Confronto com upstream:** MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`).
- **Sugestão (Nota D):**
  - Antes (`src/modules/network_modals.js:L1081-L1093`):
    ```js
    change: function(ev) {
        if (isRelayLocked) return;
        const desired = ev.currentTarget.checked ? '1' : '0';
        ev.currentTarget.disabled = true;
        fs.exec('/usr/sbin/equipe-dashboard-control', ['ipv6-relay-toggle', desired]).then(...).catch(function(e) {
            ev.currentTarget.disabled = false;
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        });
    }
    ```
  - Depois:
    ```js
    change: function(ev) {
        if (isRelayLocked) return;
        const chk = ev.currentTarget;
        const desired = chk.checked ? '1' : '0';
        chk.disabled = true;
        fs.exec('/usr/sbin/equipe-dashboard-control', ['ipv6-relay-toggle', desired]).then(...).catch(function(e) {
            chk.disabled = false;
            chk.checked = (desired !== '1');
            ui.addNotification(null, E('p', {}, [e.message]), 'danger');
        });
    }
    ```

### `showAddMwanRuleModal()` (`src/modules/network_modals.js:L1159-L1341`) — Nota: A
- **O que faz e papel arquitetural:** Modal de criação de regra personalizada de Policy-Based Routing (Multi-WAN mwan3) com seletor de dispositivo/IP, protocolo, faixa de portas e política de saída.
- **Contrato / forma correta de chamar:** `this.showAddMwanRuleModal()`; RPC `['mwan-rule-add', 'name=...', 'src_ip=...', 'proto=...', 'port_start=...', 'port_end=...', 'policy=...']` (`L1317-L1325`) → `network.sh:L1398-L1411` (**todas as 6 chaves conferem**).
- **Chamadores reais e ordem:** `src/modules/render.js:L2406`.
- **Auditoria de engenharia:** Seguro contra XSS (hostnames DHCP em `L1177-L1178` passados em array `[label]` para `E('option')`); usa `_t()` de forma consistente. Pequenos detalhes:
  1. Em `L1230-L1231`, nomes de operadoras hardcoded nos rótulos (`Somente WAN1 (Claro)` / `Somente WAN2 (Link Telecom)` — `L6B-P2-204`).
  2. Em `L1178`, se `c.ip` for vazio/undefined para um cliente só com MAC, `E('option', { value: c.ip })` gera `value=""` (idêntico a "Todos os aparelhos").
  3. Sombreia global `closeModal` (`L1161`).
- **Confronto com upstream:** `fs.exec`, `ui.showModal`.
- **Sugestão (Nota A):** Filtrar `if (!c.ip) return;` em `L1176` (como feito em `showMwanTorrentModal:L1471`), remover nomes de operadoras pessoais (`Claro`/`Link Telecom`) e usar `closeModal` global.

### `closeModal()` [em `showAddMwanRuleModal`] (`src/modules/network_modals.js:L1161-L1161`) — Nota: A
- **O que faz e papel arquitetural:** Fecha o modal via `ui.hideModal()`.
- **Contrato / forma correta de chamar:** `closeModal()` — local.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1276`.
- **Auditoria de engenharia:** Sombreia `closeModal()` global (`formatters.js:L576`).
- **Confronto com upstream:** `ui.hideModal`.
- **Sugestão (Nota A):** Remover definição local e usar `closeModal` global.

### `click` [Salvar Regra em `showAddMwanRuleModal`] (`src/modules/network_modals.js:L1280-L1335`) — Nota: A
- **O que faz e papel arquitetural:** Valida nome, IP/CIDR e portas (1..65535) e envia `mwan-rule-add`, recarregando dados em seguida.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Salvar Regra`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1280`.
- **Auditoria de engenharia:** Captura `btn` sincronamente, valida `r.code`, boa validação de range de portas. Detalhe menor: se o usuário preencher apenas `portEndInput` deixando `portStartInput` vazio, `L1299-L1313` passa e `network.sh:L1418-L1422` ignora `r_pend` silenciosamente (cria regra para todas as portas); regex IP em `L1291` aceita octetos `> 255` (ex.: `999.999.999.999`).
- **Confronto com upstream:** `fs.exec`, `network.sh:L1418`.
- **Sugestão (Nota A):** Exigir `pStart` quando `pEnd` for informado e validar octetos `0..255` e prefixo `/0..32`.

### `deleteMwanRule()` (`src/modules/network_modals.js:L1343-L1371`) — Nota: S
- **O que faz e papel arquitetural:** Exibe modal de confirmação para excluir uma regra Multi-WAN via `mwan-rule-delete <ruleId>`.
- **Contrato / forma correta de chamar:** `this.deleteMwanRule(ruleId, ruleName)`; RPC `['mwan-rule-delete', ruleId]` (`L1357`) → `network.sh:L1464-L1465` (`$2`=sec_id — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L2375`.
- **Auditoria de engenharia:** Confirmação explícita em modal; seguro contra XSS (`ruleName` passado em array `[...]` para `E('p')`); usa `_t()`. (Apenas sombreia `closeModal` em `L1345`.)
- **Confronto com upstream:** `ui.showModal`, `LuCI.dom.append`.

### `closeModal()` [em `deleteMwanRule`] (`src/modules/network_modals.js:L1345-L1345`) — Nota: A
- **O que faz e papel arquitetural:** Fecha o modal de exclusão via `ui.hideModal()`.
- **Contrato / forma correta de chamar:** `closeModal()` — local.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1349`.
- **Auditoria de engenharia:** Sombreia `closeModal()` global.
- **Confronto com upstream:** `ui.hideModal`.
- **Sugestão (Nota A):** Usar `closeModal` global.

### `click` [Excluir em `deleteMwanRule`] (`src/modules/network_modals.js:L1353-L1367`) — Nota: S
- **O que faz e papel arquitetural:** Executa `mwan-rule-delete <ruleId>`, fecha modal e atualiza dados do painel.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Excluir`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1353`.
- **Auditoria de engenharia:** Captura `btn` sincronamente, valida `r.code`, restaura botão em erro.
- **Confronto com upstream:** `fs.exec`, MDN `Event.currentTarget`.

### `toggleMwanRule()` (`src/modules/network_modals.js:L1373-L1390`) — Nota: A
- **O que faz e papel arquitetural:** Liga/desliga uma regra Multi-WAN via `mwan-rule-toggle <ruleId> <0|1>` e agenda atualização do painel após 800ms.
- **Contrato / forma correta de chamar:** `this.toggleMwanRule(ruleId, isChecked)`; RPC `['mwan-rule-toggle', ruleId, isChecked ? '1' : '0']` (`L1375`) → `network.sh:L1477-L1479` (`$2`=sec_id, `$3`=state — confere).
- **Chamadores reais e ordem:** `src/modules/render.js:L2363`.
- **Auditoria de engenharia:** Valida `r.code`, trata XHR durante restart de mwan3. Ponto menor: não recebe o elemento checkbox para desabilitar durante o RPC ou reverter `.checked` caso falhe (ao contrário de `toggleMwanTorrentPreset`).
- **Confronto com upstream:** `fs.exec`.
- **Sugestão (Nota A):** Passar o elemento `input` como parâmetro para travar durante o RPC e reverter em erro.

### `toggleMwanTorrentPreset()` (`src/modules/network_modals.js:L1392-L1416`) — Nota: S
- **O que faz e papel arquitetural:** Ativa/desativa o balanceamento BitTorrent/P2P via `mwan-torrent-toggle <0|1> <ports> <targetIp>`.
- **Contrato / forma correta de chamar:** `this.toggleMwanTorrentPreset(input, currentPorts, currentIp)`; RPC `['mwan-torrent-toggle', isChecked ? '1' : '0', ports, targetIp]` (`L1398`) → `network.sh:L1490-L1493` (`$2`=state, `$3`=ports, `$4`=target_ip — **todos conferem**).
- **Chamadores reais e ordem:** `src/modules/render.js:L2437`.
- **Auditoria de engenharia:** Trava e reverte `input.checked` em erro, valida `r.code`, trata queda transitória de XHR, usa `_t()`, sem XSS.
- **Confronto com upstream:** `fs.exec`.

### `showMwanTorrentModal()` (`src/modules/network_modals.js:L1418-L1611`) — Nota: A
- **O que faz e papel arquitetural:** Modal de configuração de portas e aparelho-alvo para aceleração BitTorrent/P2P no Multi-WAN (Modos Amplo Seguro, Clássico ou Personalizado), aplicando via `mwan-torrent-toggle 1 <ports> <ip>`.
- **Contrato / forma correta de chamar:** `this.showMwanTorrentModal(currentPorts, currentIp)`; RPC `['mwan-torrent-toggle', '1', selectedPorts, selectedIp]` (`L1585`) → `network.sh:L1490-L1493` (**confere**).
- **Chamadores reais e ordem:** `src/modules/render.js:L2425`.
- **Auditoria de engenharia:** Seguro contra XSS (hostnames DHCP em arrays para `E('option')`), i18n consistente via `_t()`. Detalhes menores: sombreia `closeModal` (`L1420`) e no modo IP manual (`L1575`) não valida formato IPv4 antes de enviar (embora o backend sanitize com `tr -cd '0-9./'`).
- **Confronto com upstream:** `ui.showModal`, `fs.exec`.
- **Sugestão (Nota A):** Validar IPv4/CIDR no modo manual (`L1575`) e usar `closeModal` global.

### `closeModal()` [em `showMwanTorrentModal`] (`src/modules/network_modals.js:L1420-L1420`) — Nota: A
- **O que faz e papel arquitetural:** Fecha o modal BitTorrent via `ui.hideModal()`.
- **Contrato / forma correta de chamar:** `closeModal()` — local.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1554`.
- **Auditoria de engenharia:** Sombreia `closeModal()` global.
- **Confronto com upstream:** `ui.hideModal`.
- **Sugestão (Nota A):** Usar `closeModal` global.

### `updateInputVisibility()` [em `showMwanTorrentModal`] (`src/modules/network_modals.js:L1453-L1457`) — Nota: S
- **O que faz e papel arquitetural:** Habilita/preenche `customInput` conforme o radio selecionado (`wide`/`classic`/`custom`).
- **Contrato / forma correta de chamar:** Listener de `change` dos 3 radios de modo torrent.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1458, L1461`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** API DOM padrão.

### `click` [Salvar e Aplicar em `showMwanTorrentModal`] (`src/modules/network_modals.js:L1558-L1605`) — Nota: S
- **O que faz e papel arquitetural:** Valida portas e IP selecionado, dispara `mwan-torrent-toggle 1 <ports> <ip>`, trata desconexão XHR e atualiza o painel.
- **Contrato / forma correta de chamar:** Callback de clique do botão `Salvar e Aplicar`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1558`.
- **Auditoria de engenharia:** Captura `btn` sincronamente, valida `r.code`, reabilita botão em erro, sem XSS.
- **Confronto com upstream:** `fs.exec`, MDN `Event.currentTarget`.

---

## Achados

| ID | Sev | Arquivo:Linhas | Resumo | Referência |
|---|---|---|---|---|
| `L6B-P0-201` | **P0** | `src/modules/wifi.js:L157` | **XSS via SSID em `ui.showModal('Alterar senha — ' + ssid, ...)`:** `LuCI.ui.showModal` passa `title` cru para `dom.create('h4', {}, title)` → `dom.append` atribui `node.innerHTML = title` quando não é Array/Node. SSID contendo `<img src=x onerror=...>` executa JS autenticado. | `openwrt/luci` (`openwrt-24.10`): `ui.js:L3956-L3962` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js`), `luci.js:L1315-L1333` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`) |
| `L6B-P0-202` | **P0** | `src/modules/wifi.js:L2308-L2310` | **Crash `TypeError` em erro de `wifi-mesh-set 0` (`ev.currentTarget === null` assíncrono):** o `.catch()` acessa `ev.currentTarget.disabled = false` após o dispatch síncrono do clique, quando `ev.currentTarget` já é `null`, travando o botão e suprimindo a notificação de erro. | MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`) |
| `L6B-P0-203` | **P0** | `src/modules/system.js:L853` (c/ `src/core/formatters.js:L288` e `root/usr/lib/ark/common.sh:L3462`) | **Contenção de lock e overlay bloqueante a cada 1,5s em `showPackageInstallProgressModal`:** `feature-install-missing-stage` e `ez-setup-install-stage` não têm o sufixo `-stage` na whitelist read-only (`classifyArkMutation` e `ark_is_readonly_action`), disparando o banner central de mutação sobre o modal de progresso e adquirindo `ark_mutation.lock` a cada tick de 1,5s. | `LuCI.fs` (`https://openwrt.github.io/luci/jsapi/luci/fs`), OpenWrt `rpcd` (`https://openwrt.org/docs/techref/rpcd`); `src/core/formatters.js:L288,L453`; `root/usr/lib/ark/common.sh:L3462` |
| `L6B-P0-204` | **P0** | `src/modules/system.js:L2983` | **`TypeError` 100% reproduzível em `showHardwareModal` (`self` não declarado):** o botão "Otimizar Automaticamente por Hardware" chama `self.triggerImmediateRefresh(...)` após sucesso, mas `showHardwareModal` não declara `const self = this;`. `self` resolve para `window.self`, lançando `TypeError: self.triggerImmediateRefresh is not a function` e exibindo alerta vermelho após o sucesso. | MDN `Window.self` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/self`) |
| `L6B-P0-205` | **P0** | `src/modules/system.js:L3717-L3718` | **Crash `TypeError` em erro de `ntp-intercept-toggle` (`ev.currentTarget === null` assíncrono):** no `.catch()` do checkbox `interceptCheckbox`, `ev.currentTarget.disabled = false` falha com `TypeError`, trava o switch, não reverte `.checked` e suprime o erro. | MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`) |
| `L6B-P0-206` | **P0** | `src/modules/network_modals.js:L23` | **`ReferenceError: irqbalanceFeat is not defined` impede abrir `showWanOptimizationsModal`:** em qualquer roteador multicore (`!isSingleCore`) sem `opt.irqbalance_native`, a expressão em `L23` referencia a variável inexistente `irqbalanceFeat` (inexistente em todo `src/`), derrubando o modal inteiro no `.catch` de `L591`. | MDN `ReferenceError` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/ReferenceError`), MDN `Strict mode` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Strict_mode`) |
| `L6B-P0-207` | **P0** | `src/modules/network_modals.js:L1090-L1091` | **Crash `TypeError` em erro de `ipv6-relay-toggle` (`ev.currentTarget === null` assíncrono):** no `.catch()` de `relayToggle`, `ev.currentTarget.disabled = false` falha com `TypeError`, trava o switch, não reverte `.checked` e engole a notificação de erro. | MDN `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`) |
| `L6B-P1-201` | **P1** | `src/modules/wifi.js:L133, L2358` | **Polling agressivo com fork de shell + `apk`/`opkg` a cada 3s:** `updateWifi()` (executado em todo tick de 3s do dashboard) chama `this.updateWifiEnhancerUI()` incondicionalmente, disparando `wifi-enhancer-status` (sem cache no dispatcher), que carrega todas as libs shell e roda `df`, `awk`, `apk list -I`/`opkg list-installed` e `hostapd -v` ~20 vezes por minuto mesmo fora da aba Wi-Fi. | `openwrt/luci` `fs.js:L268-L276` (`https://openwrt.github.io/luci/jsapi/luci/fs`); `root/usr/lib/ark/modules/wifi.sh:L207-L250` |
| `L6B-P1-202` | **P1** | `src/modules/wifi.js:L1983, L3341, L3410`; `src/modules/system.js:L353, L2812`; `src/modules/network_modals.js:L180` | **Chamadas `fs.exec` sem validação de `r.code` (falso positivo de sucesso):** `LuCI.fs.exec` resolve a Promise mesmo quando exit code != 0. Em `triggerWpsPbc`, `wifi-mesh-satellite-revert`, `wifi-mesh-satellite-apply`, `system-storage-purge`, `showNetworkModeConfirmation` (`system-network-mode-set`) e `wan-probe-mtu`, falhas do backend são silenciosamente tratadas como sucesso. | `openwrt/luci` (`openwrt-24.10`): `fs.js:L268-L276` (`https://openwrt.github.io/luci/jsapi/luci/fs`) |
| `L6B-P1-203` | **P1** | `src/modules/wifi.js:L2271-L2283` | **Duplo listener no botão de pareamento Mesh invalida o próprio token:** `E('button', { click: fn })` registra `addEventListener('click', fn)`; atribuir `b.onclick = ...` em `L2280` não remove o listener original. Clicar para copiar o token executa novamente `wifi-mesh-pair-open`, sobrescrevendo e invalidando o código recém-copiado (além de `navigator.clipboard.writeText` sem `.catch()` em HTTP). | `openwrt/luci` `luci.js:L1416-L1432`; MDN `EventTarget.addEventListener` (`https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener`), `Clipboard.writeText` (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`) |
| `L6B-P1-204` | **P1** | `src/modules/wifi.js:L3338-L3345` | **Ação destrutiva `wifi-mesh-satellite-revert` sem confirmação e sem `.catch()`:** clicar em "Reverter para Mestre" dispara imediatamente reativação do servidor DHCP na LAN e restart de rede/Wi-Fi sem modal de confirmação (`ui.showModal`), e qualquer erro trava o botão sem notificar o usuário. | `openwrt/luci` `ui.js:L3956` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `LuCI.fs` (`https://openwrt.github.io/luci/jsapi/luci/fs`) |
| `L6B-P1-205` | **P1** | `src/modules/wifi.js:L1990, L2131, L2506`; `src/modules/system.js:L182, L741, L844, L1025, L2753` | **Vazamento de timers/polling ao fechar modal pelo backdrop e falta de `.catch()` em loops de poll:** `showWifiEnhancerModal` (`setInterval` 1s sem `isConnected` e sem teto de tentativas pode vazar indefinidamente gerando forks a 1 Hz), `showPackageInstallProgressModal` (3 forks/1,5s sem checar `isConnected`), `confirmMultiRouterAction`/`showRebootConfirmation`/`showNetworkModeConfirmation`/`triggerWpsPbc` (timers sem guarda `isConnected`), e `pollSelfUpdate`/`pollFeatureInstall` sem `.catch()` (1 falha de XHR durante `rpcd reload` congela o progresso). | MDN `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`), `Window.setTimeout` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setTimeout`); `openwrt/luci` `ui.js:L3956-L3985` |
| `L6B-P1-206` | **P1** | `src/modules/wifi.js:L2747`; `src/modules/network_modals.js:L180` | **Ações read-only classificadas como mutação (`wifi-mesh-satellite-pull-master` e `wan-probe-mtu`):** não constam como somente-leitura em `classifyArkMutation` (`formatters.js:L288`) nem em `ark_is_readonly_action` (`common.sh:L3462`), acionando lock de mutação e overlay bloqueante para leituras/sondagens. | `LuCI.fs` (`https://openwrt.github.io/luci/jsapi/luci/fs`), OpenWrt `rpcd` (`https://openwrt.org/docs/techref/rpcd`); `src/core/formatters.js:L275-L300`; `root/usr/lib/ark/common.sh:L3442-L3475` |
| `L6B-P1-207` | **P1** | `src/modules/system.js:L145` | **3º argumento inválido em `fs.exec(..., args, 20000)`:** `LuCI.fs.exec(command, params, env)` espera objeto `env` no 3º parâmetro, não timeout numérico (`!L.isObject(env) -> env = null`). O timeout de 20s pretendido em `checkSelfUpdate` é descartado silenciosamente. | `openwrt/luci` (`openwrt-24.10`): `fs.js:L268-L276` (`https://openwrt.github.io/luci/jsapi/luci/fs`) |
| `L6B-P1-208` | **P1** | `src/modules/network_modals.js:L650` | **Bug booleano em `editLan` reativa IGMP Snooping silenciosamente:** `String(state.igmp_snooping) !== 'false'` avalia para `true` quando `state.igmp_snooping` é `0` ou `'0'`, abrindo o switch sempre ligado e reativando IGMP Snooping ao salvar qualquer ajuste da LAN. | MDN `Boolean` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Boolean`), MDN `String` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/String`) |
| `L6B-P2-201` | **P2** | `src/modules/wifi.js:L920, L938-L939, L1040` | **Inconsistências de UI em `editWifiNetwork`:** (a) título do modal mostra `'Editar rede principal'` ao editar redes adicionais `extra_*`; (b) tag `.ex-wifi-hidden-tag` não é criada quando `hidden` começa `false`, impedindo que apareça ao marcar o checkbox. | `LuCI.ui` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`) |
| `L6B-P2-202` | **P2** | `src/modules/wifi.js:L241, L245, L249, L587-L661, L737, L782`; `src/modules/system.js:L373, L3008` | **Uso evitável de `innerHTML` com strings traduzidas/estáticas e sombreamento de `closeModal`:** 19 atribuições `innerHTML` para alertas formatados (sem input direto do usuário hoje, mas evitáveis via `E()`/`replaceChildren`) e sombreamento local de `const closeModal = () => ui.hideModal()` em `wifi.js:L2397, L2574` e `network_modals.js:L1161, L1345, L1420` (contornando `_arkTxState`/scroll restore do `closeModal` global em `formatters.js:L576`). | MDN `Element.innerHTML` (`https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`); `LuCI.ui` (`https://openwrt.github.io/luci/jsapi/luci/ui`) |
| `L6B-P2-203` | **P2** | `src/modules/wifi.js:L123-L132, L2044-L2052` | **Dessincronia de pílula `usteer` durante instalação e omissão de `mlo` em `updateWifi`:** `toggleUsteer` marca `active = true` junto com `installing = true`, e `updateWifi` sobrescreve o status `'INSTALANDO...'` para `'DAEMON ATIVO'` 3s depois; além disso, `ex-wifi-mlo-toggle` nunca é sincronizado em `updateWifi`. | `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`), `LuCI.fs` (`https://openwrt.github.io/luci/jsapi/luci/fs`) |
| `L6B-P2-204` | **P2** | `src/modules/wifi.js:L2226, L2929, L2932, L2940-L2941, L3039-L3050`; `src/modules/network_modals.js:L1230-L1231`; `src/modules/system.js:L714` | **Strings pessoais/de laboratório e mocks em produção:** chave Mesh padrão fixa hardcoded (`L2226`), SSIDs pessoais (`'Tv casa'`, `'Equipe-X'`) e senha legada hardcoded (`L2940-L2941`), botão de simulação `mockBtn` visível fora do Modo DEV, nomes de ISPs hardcoded (`Claro`, `Link Telecom`), versão fallback obsoleta (`'1.5.6'`) e métodos mortos sem chamadores (`changeWifiPassword`, `optimizeIot`, `optimizeDfs`, `changeHttpsRedirect`, `showCertificateHelp`, `startSelfUpdate`, `loadMissingInstallLog`, `pollMissingInstall`, `disableIpv6Full`). | `LuCI.ui` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`) |
| `L6B-P2-205` | **P2** | `src/modules/system.js:L117, L124-L125, L574, L587-L588` | **Links externos `target="_blank"` sem `rel="noopener noreferrer"` e `dlUrl` sem validação `https://`:** adicionar `rel: 'noopener noreferrer'` e validar esquema `https://` em `info.url` antes de atribuir a `href`. | MDN `<a>` (`https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/a`) |
| `L6B-P2-206` | **P2** | `src/modules/wifi.js`, `src/modules/system.js`, `src/modules/network_modals.js` | **Cobertura parcial de i18n (`_t()`):** `network_modals.js` (seção mwan3) e `wifi.js` (`editWifiNetwork`) usam `_t()`, mas maioria das strings de modais/notificações em `wifi.js`, `system.js` (`natCard`/`upnpCard`/`dmzCard`/`showNtpModal`/`showHardwareModal`) e `network_modals.js` (`showWanOptimizationsModal`/`editLan`/`showIpv6Modal`) permanece hardcoded em PT-BR dependendo apenas do `MutationObserver` pós-render (`translateTree`), o que falha em strings interpoladas dinamicamente (ex.: `'Alterar senha — ' + ssid`, `'Canal ' + ...`). | OpenWrt LuCI i18n (`https://openwrt.org/docs/guide-developer/luci/i18n`), MDN `MutationObserver` (`https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`) |

### Resumo Quantitativo da Parte 2
- **Funções auditadas:** `89` (`wifi.js`) + `111` (`system.js`) + `40` (`network_modals.js`) = **240/240 (100%)**.
- **Chamadas RPC verificadas:** `30` (`wifi.js`) + `52` (`system.js`, incl. `runFeatureMutation`) + `13` (`network_modals.js`) = **95 chamadas `equipe-dashboard-control`** — **todas as 95 possuem ação correspondente no dispatcher e módulo shell com argumentos conferidos (0 ações órfãs/quebradas no mapeamento RPC)**.
- **Achados:** **7 P0** (`L6B-P0-201..207`), **8 P1** (`L6B-P1-201..208`), **6 P2** (`L6B-P2-201..206`).

---

## Referências consultadas

1. **OpenWrt LuCI JS API — `LuCI.fs`:** https://openwrt.github.io/luci/jsapi/luci/fs (confirmado via `curl`; assinatura `exec(command, params, env)`).
2. **OpenWrt LuCI JS API — `LuCI.ui`:** https://openwrt.github.io/luci/jsapi/luci/ui (confirmado via `curl`; `showModal`, `hideModal`, `addNotification`, `uploadFile`).
3. **OpenWrt LuCI JS API — `LuCI.dom`:** https://openwrt.github.io/luci/jsapi/luci/dom (confirmado via `curl`; `create`, `append`, `content`, `attr`).
4. **OpenWrt LuCI JS API — `LuCI.poll`:** https://openwrt.github.io/luci/jsapi/luci/poll (confirmado via `curl`).
5. **OpenWrt LuCI JS API — `LuCI.view`:** https://openwrt.github.io/luci/jsapi/luci/view (confirmado via `curl`).
6. **OpenWrt LuCI JS API — `LuCI.rpc`:** https://openwrt.github.io/luci/jsapi/luci/rpc (confirmado via `curl`).
7. **OpenWrt LuCI upstream (`openwrt-24.10`) — `fs.js`:** https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js (`L268-L276`: `exec: function(command, params, env)`, `L370+`: `exec_direct`).
8. **OpenWrt LuCI upstream (`openwrt-24.10`) — `ui.js`:** https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js (`L3956-L3995`: `showModal`/`hideModal`/`cancelModal`; `L4091-L4165`: `addNotification`/`addTimeLimitedNotification`; `L4629-L4655`: `uploadFile`).
9. **OpenWrt LuCI upstream (`openwrt-24.10`) — `luci.js`:** https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js (`L1004-L1115`: `Poll`; `L1206-L1535`: `DOM.parse`/`append`/`content`/`attr`/`create`; `L1886`: `View`).
10. **OpenWrt LuCI upstream (`openwrt-24.10`) — `rpc.js`:** https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/rpc.js (status HTTP 200 confirmado).
11. **MDN Web Docs — `Event.currentTarget`:** https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget (valor é `null` após o dispatch síncrono do evento).
12. **MDN Web Docs — `Window.self`:** https://developer.mozilla.org/en-US/docs/Web/API/Window/self (referência global à própria `Window` quando `self` não é declarado localmente).
13. **MDN Web Docs — `Element.innerHTML`:** https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML
14. **MDN Web Docs — `Node.textContent`:** https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent
15. **MDN Web Docs — `Window.setInterval`:** https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval
16. **MDN Web Docs — `Window.setTimeout`:** https://developer.mozilla.org/en-US/docs/Web/API/Window/setTimeout
17. **MDN Web Docs — `EventTarget.addEventListener`:** https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener
18. **MDN Web Docs — `Clipboard.writeText()`:** https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText
19. **MDN Web Docs — `<a>` (`rel="noopener noreferrer"`):** https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Elements/a
20. **OpenWrt Docs — `miniupnpd` / UPnP setup:** https://openwrt.org/docs/guide-user/firewall/upnp/upnp_setup (confirmado HTTP 200 via `curl`).
21. **OpenWrt Docs — `rpcd` (uBUS RPC daemon & ACLs):** https://openwrt.org/docs/techref/rpcd (confirmado HTTP 200 via `curl`).
22. **OpenWrt Docs — LuCI i18n (internacionalização):** https://openwrt.org/docs/guide-developer/luci/i18n (confirmado HTTP 200 via `curl`).
23. **MDN Web Docs — `ReferenceError`:** https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/ReferenceError (confirmado HTTP 200 via `curl`).
24. **MDN Web Docs — `Strict mode` (`'use strict'`):** https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Strict_mode (confirmado HTTP 200 via `curl`).
25. **MDN Web Docs — `Boolean`:** https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Boolean (confirmado HTTP 200 via `curl`).
26. **MDN Web Docs — `String`:** https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/String (confirmado HTTP 200 via `curl`).
27. **MDN Web Docs — `MutationObserver`:** https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver (confirmado HTTP 200 via `curl`).
