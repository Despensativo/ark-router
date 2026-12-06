# Auditoria Técnica ARK Router v2.2.31 — LOTE 6B (Parte 4: `render.js`)

- **Escopo desta parte:** `GitHub/luci-app-ark-router/src/modules/render.js` (3754 linhas, 99 funções).
- **Versão auditada:** `2.2.31`.
- **Modo:** Somente leitura do código; `overview.js` e `po/*` não foram lidos.
- **Comando de contagem usado:**
  ```sh
  rg -cP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/render.js
  ```

| Arquivo | Linhas | Funções encontradas | Funções auditadas |
|---|---:|---:|---:|
| `src/modules/render.js` | 3754 | 99 | 99/99 |

---

## `src/modules/render.js`

**Funções encontradas: 99 | Funções auditadas: 99/99**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/render.js` (99 ocorrências).

### `render()` (`src/modules/render.js:L3-L2280`) — Nota: C
- **O que faz e papel arquitetural:** Implementa `LuCI.view.render(loaded)`: inicializa idioma/tema/marca, detecta divergência de versão JS vs roteador (busting de cache), constrói toda a árvore DOM do painel (Hero, Saúde, Desempenho, Tráfego/Histórico, Auto-WAN, Starlink, WANs, Multi-WAN, Netwatch, SQM/CAKE/HFSC, LAN/DHCP/IPv6/IGMP, NAT/UPnP/DMZ, Portas LAN, Wi-Fi/WPS/Canais/Wi-Fi 6/7/Mesh, Dispositivos, AdBlock, KSMBD, WoL, WireGuard, ZeroTier, Speedify, Reboot), aplica o layout V2 Cockpit, instala listeners de atividade (`AbortController`) e `visibilitychange`, e inicia polling adaptativo + relógio.
- **Contrato / forma correta de chamar:** Invocado automaticamente pelo framework `LuCI.view.__init__()` recebendo `loaded = [board, countriesStub, capabilities, initialData]`. Retorna `HTMLElement` (`root`).
- **Chamadores reais e ordem:** Framework LuCI `View.__init__` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/luci.js:L1886-L1964`).
- **Auditoria de engenharia:**
  1. **BUG P0 (`L6B-P0-03`) em `L476`:** Chama `this.starlinkCard(data)` passando o objeto de `fetchData()` diretamente, mas `starlink.js:L4-L5` lê `data.features.speedify` e `data.detectionData.interfaces` (ambos `undefined`!), quebrando completamente a detecção e renderização de antenas Starlink!
  2. **BUG P1 (`L6B-P1-08`) em `L2145`:** Cria `<details id="ex-device-details" open>` aberto por padrão. Como `lifecycle.js:L589-L592` (`devicesExpanded()`) testa apenas `details.open` sem checar visibilidade do painel V2, isso força polling de 2s com `nlbwmon-action` + `device-stations` em TODAS as abas do dashboard!
  3. **BUG P1 (`L6B-P1-401`) em `L1027, L1030, L1031`:** Lê `data.equipeDashboardConfig.settings.*` e `data.equipeDashboardConfig.ipv6.mode` **sem `.values`** (sempre `undefined`), silenciando o aviso de conflito SQM+464XLAT (`#ex-qos-clat-warning`) e overrides `sqm_gaming_ports`/`sqm_packet_steering` no render inicial (mesmo bug de `lifecycle.js:L912-L917`).
  4. **BUG P1 (`L6B-P1-402`) em `L613, L665, L696, L744, L782`:** 5 chamadas `fs.exec` de Auto-WAN (`autowan-wan-to-lan`, `autowan-toggle`, `autowan-policy-set`) não verificam `r.code` (ver fichas individuais abaixo).
  5. **P2 — Duplo `this.update(data)` no boot (`L2264-L2267`, `L6B-P2-401`):** Chama `this.update(data)` sincronamente e agenda novo `this.update(data)` em `setTimeout(..., 0)` sem necessidade (além de disparar 2× `applyFeatureVisibilityAndLifecycle` + 2× reconstrução de portas switch).
  6. **P2 — Código morto `speedWanCard` (`L246`, `L6B-P2-402`)** e função monolítica de 2278 linhas.
  7. **Higiene de listeners (`L2212-L2263`):** Excelente uso de `AbortController` (`_lifecycleAbort`) para listeners globais de atividade e guarda `window._arkVisibilityListenerAttached` para `visibilitychange` (zero vazamento de listeners). Sem `innerHTML`, `alert`, `confirm` ou `prompt` (SVGs estáticos passam por `bigIcon` apenas com literais constantes em `L558, L1504-L1505`).
- **Confronto com upstream:** `LuCI.view.render` (`openwrt-24.10`, `luci.js:L1964`, https://openwrt.github.io/luci/jsapi/luci/view); MDN `AbortController` (https://developer.mozilla.org/en-US/docs/Web/API/AbortController).
- **Sugestão (`L6B-P0-03`, `L6B-P1-401`):** Passar `{ features: this.capabilities.features || {}, detectionData: data }` para `this.starlinkCard(...)` na `L476` e usar `values(data.equipeDashboardConfig)` nas `L1027-L1031`:
  - **Antes (`L476, L1027-L1031`):**
    ```js
    const starlinkSection = (typeof this.starlinkCard === 'function') ? this.starlinkCard(data) : (this._starlinkPanel || '');
    ...
    const ipv6ModeInit = (data.equipeDashboardConfig && data.equipeDashboardConfig.ipv6 && data.equipeDashboardConfig.ipv6.mode) || '';
    ```
  - **Depois:**
    ```js
    const starlinkSection = (typeof this.starlinkCard === 'function') ? this.starlinkCard({ features: (this.capabilities && this.capabilities.features) || {}, detectionData: data }) : (this._starlinkPanel || '');
    ...
    const eqCfgInit = values(data.equipeDashboardConfig);
    const ipv6ModeInit = (eqCfgInit.ipv6 && eqCfgInit.ipv6.mode) || '';
    ```
  - **Impacto:** Restaura integralmente o painel Starlink e o aviso de conflito SQM+464XLAT.

### `render > cacheReloadBtn.click()` (`src/modules/render.js:L33-L49`) — Nota: S
- **O que faz e papel arquitetural:** Limpa `sessionStorage`, chaves de cache em `localStorage`, Cache Storage (`caches.delete`), força revalidação de `overview.js` e navega com query `?_v=...&_ts=...` quando detecta versão em cache divergente do roteador.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `🔄 Atualizar Agora` na notificação de cache persistente (`src/modules/render.js:L30-L50`).
- **Auditoria de engenharia:** Protegido contra loop infinito (`reloadCount >= 1` em `L22`), usa `encodeURIComponent(serverVersion)` e `try/catch`.
- **Confronto com upstream:** MDN Cache API (`caches.keys`/`delete`).

### `render > gamerSqmButton.click()` (`src/modules/render.js:L126-L129`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o estado do Modo Gamer SQM a partir do botão de atalho no Hero chamando `this.setGamerSqmState(!cur)`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-hero-gamer-sqm-btn` (`src/modules/render.js:L119-L134`).
- **Auditoria de engenharia:** Lê estado mais recente de `this.currentData`, sem risco.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wifiCard()` (`src/modules/render.js:L142-L230`) — Nota: S
- **O que faz e papel arquitetural:** Constrói o card de cada rede Wi-Fi (principal, visitantes e extras) com SSID, badge de rede oculta, chips por banda 2.4/5/6 GHz, switch liga/desliga, senha borrada (`filter:blur(5px)`) com botão "Ver senha" e botão de configuração.
- **Contrato / forma correta de chamar:** `wifiCard(kind, title, cfg, isExtra)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L478-L480`.
- **Auditoria de engenharia:** Todos os SSIDs e chaves Wi-Fi são passados em arrays `[ssid]`, `[key]` para `E()` (`createTextNode` — 100% seguro contra XSS mesmo com SSID contendo `<script>` ou `"`!). Atributos `title` e `aria-label` usam `setAttribute` (sem injeção HTML).
- **Confronto com upstream:** `LuCI.dom.append` (`luci.js:L1315-L1321`, https://openwrt.github.io/luci/jsapi/luci/dom).

### `render > wifiCard > wifiToggle.change()` (`src/modules/render.js:L216`) — Nota: S
- **O que faz e papel arquitetural:** Delega o toggle do switch da rede Wi-Fi para `this.toggleWifiNetwork(ev.currentTarget, kind, cfg)`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-<kind>-wifi-toggle` (`src/modules/render.js:L211-L217`).
- **Auditoria de engenharia:** Delegação direta e segura.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > modeButton()` (`src/modules/render.js:L231`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica de botões de seleção de modo Multi-WAN (`balanced_devices`, `failover`, `failover_wan2`, `balanced`, `wan1`, `wan2`) ligados a `this.setMwanMode`.
- **Contrato / forma correta de chamar:** `modeButton(mode, label)` -> `HTMLButtonElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L467-L473`.
- **Auditoria de engenharia:** Delega para `setMwanMode` (que pede confirmação modal).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `render > historyCard()` (`src/modules/render.js:L232`) — Nota: S
- **O que faz e papel arquitetural:** Constrói o card de gráfico `<canvas>` de histórico 24h (download ou upload).
- **Contrato / forma correta de chamar:** `historyCard(kind, title, color)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L593` (2 chamadas).
- **Auditoria de engenharia:** Limpo, sem XSS.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `render > healthItem()` (`src/modules/render.js:L233-L245`) — Nota: A
- **O que faz e papel arquitetural:** Constrói cada métrica da faixa de Saúde do Roteador (CPU, Temperatura, Memória, Armazenamento, Carga) com barra opcional e clique para abrir modal detalhado.
- **Contrato / forma correta de chamar:** `healthItem(icon, label, valueId, barId, color, detailId, onClick)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L584-L588`.
- **Auditoria de engenharia:** Acessibilidade menor (`L6B-P2-403`): define `role="button"` e `tabindex="0"` em `<div>` quando `onClick` existe (`L235`), mas não registra listener `keydown` para teclas `Enter`/`Space` (defeito análogo ao presente nos botões de motor SQM em `L1110-L1142`).
- **Confronto com upstream:** MDN ARIA `button` role (elementos `role="button"` não-nativos devem responder a `Enter`/`Space`).
- **Sugestão (`L6B-P2-403`):** Adicionar `keydown` para `Enter`/`Space` quando `onClick` estiver presente (ou usar `<button type="button">`):
  - **Antes (`L235`):**
    ```js
    if (onClick) { attrs.click = onClick; attrs.role = 'button'; attrs.tabindex = '0'; }
    ```
  - **Depois:**
    ```js
    if (onClick) {
        attrs.click = onClick;
        attrs.role = 'button';
        attrs.tabindex = '0';
        attrs.keydown = function(ev) {
            if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); onClick(ev); }
        };
    }
    ```
  - **Impacto:** Conformidade de navegação por teclado (WCAG).

### `render > speedWanCard()` (`src/modules/render.js:L246`) — Nota: B
- **O que faz e papel arquitetural:** Fábrica de card de speedtest server-side por WAN ligada a `this.startSpeedtest`.
- **Contrato / forma correta de chamar:** `speedWanCard(wan, label, available)` -> `HTMLElement`.
- **Chamadores reais e ordem:** **Nenhum chamador** — código morto (`L6B-P2-402`).
- **Auditoria de engenharia:** Mantém referência morta à família legada de `speedtest.js:L390-L446`.
- **Confronto com upstream:** N/A.
- **Sugestão (`L6B-P2-402`):** Remover o closure morto `speedWanCard` (`L246`) se o card de speedtest server-side legado não for mais renderizado:
  - **Antes (`L246`):**
    ```js
    const speedWanCard = L.bind(function(wan, label, available) { ... }, this);
    ```
  - **Depois:**
    ```js
    // Removido: speedWanCard nunca era invocado em render().
    ```
  - **Impacto:** Elimina código morto no método `render()` e reduz tamanho do bundle.

### `render > getPortBadge()` (`src/modules/render.js:L269-L275`) — Nota: S
- **O que faz e papel arquitetural:** Gera pill de capacidade máxima de velocidade da porta (`100M`, `1G`, `2.5G`, `10G`) consultando `getPortMeta`.
- **Contrato / forma correta de chamar:** `getPortBadge(device, isLan)` -> `HTMLSpanElement|null`.
- **Chamadores reais e ordem:** `src/modules/render.js:L285, L420`.
- **Auditoria de engenharia:** Seguro e conciso.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `render > wanCard > latencyRow.click()` (`src/modules/render.js:L301`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de seleção do servidor alvo de ping/latência (`showLatencyTargetModal`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Linha de Latência em cada card WAN (`src/modules/render.js:L297-L312`).
- **Auditoria de engenharia:** Touch target `min-height: 40px`, delegação limpa.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wanCard > editWanBtn.click()` (`src/modules/render.js:L321`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de edição de protocolo/porta da WAN selecionada (`this.editWan(w.iface)`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `Editar internet / porta` (`src/modules/render.js:L318-L322`).
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wanCard > pppoeLogsBtn.click()` (`src/modules/render.js:L327`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de diagnóstico e logs PPPoE para a WAN selecionada (`this.showPppoeLogsModal(w.iface, w.label)`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `📜 Logs PPPoE` (`src/modules/render.js:L323-L328`).
- **Auditoria de engenharia:** Exibido apenas quando o protocolo é PPPoE ou WAN primária sem proto definido.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > restoreWan1Btn.click()` (`src/modules/render.js:L346-L399`) — Nota: B
- **O que faz e papel arquitetural:** Ao clicar em "Restaurar como WAN1" numa porta WAN física atualmente operando em LAN, exibe modal explicando a migração (quando em `wan1OnOtherPort` ou `isAllLanMode`) ou executa `doRestoreWan1()` diretamente.
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** Botão `Restaurar como WAN1` (`src/modules/render.js:L344-L400`).
- **Auditoria de engenharia:** **Ação disruptiva de rede sem confirmação no ramo `L368-L370` (`L6B-P2-404`):** Quando `!wan1OnOtherPort && !isAllLanMode`, chama `doRestoreWan1()` (`wan-save`, que altera bridge LAN e reinicia rede!) diretamente sem modal de confirmação!
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`).
- **Sugestão (`L6B-P2-404`):** Sempre exibir o modal de confirmação antes de disparar `wan-save` (removendo o atalho sem confirmação em `L368-L371`):
  - **Antes (`L368-L371`):**
    ```js
    if (!wan1OnOtherPort && !isAllLanMode) {
        doRestoreWan1();
        return;
    }
    ```
  - **Depois:**
    ```js
    // Remover o early-return sem confirmação e exibir sempre o modal de confirmação antes de doRestoreWan1().
    ```
  - **Impacto:** Evita reinício acidental de WAN/LAN por toque inadvertido.

### `render > lanCard > doRestoreWan1()` (`src/modules/render.js:L348-L367`) — Nota: S
- **O que faz e papel arquitetural:** Monta os pares `wan-save` preservando protocolo/PPPoE/IP fixo da WAN1 e executa `equipe-dashboard-control wan-save ...` passando por `checkControlResult` e `reloadSoon(..., true)`.
- **Contrato / forma correta de chamar:** Sem parâmetros. RPC: `['wan-save', 'iface=wan', 'mode=wan', 'device=' + port, 'proto=' + wanProto, ...]` -> `equipe-dashboard-control:L302` (`wan-*`) -> `network.sh:L524`. Todas as chaves (`iface`, `mode`, `device`, `proto`, `username`, `password`, `ipaddr`, `netmask`, `gateway`) conferem com `network.sh:L525`.
- **Chamadores reais e ordem:** `src/modules/render.js:L369, L396`.
- **Auditoria de engenharia:** Usa `checkControlResult`, desabilita botão, trata `reloadAfterExpectedDisconnect` e restaura botão em erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `render > lanCard > useAsNextWanFromPhysWanBtn.click()` (`src/modules/render.js:L403`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal `editWan(nextWan.iface, port)` para configurar a porta WAN física (livre em LAN) como próxima WAN adicional.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L401-L404`.
- **Auditoria de engenharia:** Delega para modal com confirmação.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > useAsWan1Btn.click()` (`src/modules/render.js:L409`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal `editWan('wan', port)` para promover uma porta LAN como WAN1 principal.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L406-L410`.
- **Auditoria de engenharia:** Delega para modal com confirmação.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > useAsNextWanBtn.click()` (`src/modules/render.js:L413`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal `editWan(nextWan.iface, port)` para promover uma porta LAN como WAN2/WAN3.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L411-L414`.
- **Auditoria de engenharia:** Delega para modal com confirmação.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > apUplinkCard > editApLanBtn.click()` (`src/modules/render.js:L460`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal `editLan()` para ajustar IP e Gateway do Ponto de Acesso (AP).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `Editar IP & Gateway deste AP` (`src/modules/render.js:L457-L461`).
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wpsPbcBtn.click()` (`src/modules/render.js:L504`) — Nota: S
- **O que faz e papel arquitetural:** Dispara pareamento WPS Push-Button (`triggerWpsPbc`) por 2 minutos.
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** `#ex-wps-pbc-btn` (`src/modules/render.js:L499-L505`).
- **Auditoria de engenharia:** Botão fica desabilitado quando `!w.wpsEnabled`; touch target >= 40px.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wpsToggle.change()` (`src/modules/render.js:L522`) — Nota: S
- **O que faz e papel arquitetural:** Alterna habilitação de WPS PBC nos rádios via `this.toggleWps(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-wps-toggle` (`src/modules/render.js:L517-L523`).
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > toggleWanToLan()` (`src/modules/render.js:L609-L686`) — Nota: C
- **O que faz e papel arquitetural:** Reverte a porta WAN física para modo WAN (`autowan-wan-to-lan 0`) ou consulta `autowan-can-convert-wan` para abrir modal de confirmação antes de convertê-la em LAN.
- **Contrato / forma correta de chamar:** `toggleWanToLan(chk)`. RPCs: `['autowan-wan-to-lan', '0']` (`L613`) -> `network.sh:L1756`; `['autowan-can-convert-wan']` (`L630`) -> `network.sh:L1753`. Conferem.
- **Chamadores reais e ordem:** `src/modules/render.js:L689`.
- **Auditoria de engenharia:** **BUG P1 — Ignora `r.code` em `autowan-wan-to-lan 0` (`L613-L619`) e em `autowan-can-convert-wan` (`L630-L635`) (`L6B-P1-402`)!** Se o backend retornar erro (exit != 0) em `autowan-wan-to-lan 0`, `LuCI.fs.exec` resolve normalmente e o frontend exibe notificação falsa de sucesso e desmarca o toggle! Além disso, não trata `reloadAfterExpectedDisconnect` caso a reconfiguração da bridge LAN/WAN derrube momentaneamente a resposta HTTP.
- **Confronto com upstream:** `LuCI.fs.exec` (`openwrt-24.10`, `fs.js:L268-L276`, https://openwrt.github.io/luci/jsapi/luci/fs) resolve mesmo com `code !== 0`.
- **Sugestão (`L6B-P1-402`):** Encadear `.then(checkControlResult)` em `L613` e checar `res && res.code` em `L630`:
  - **Antes (`L613-L615`):**
    ```js
    fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-wan-to-lan', '0'])
    .then(function(r) {
    ```
  - **Depois:**
    ```js
    fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-wan-to-lan', '0'])
    .then(checkControlResult)
    .then(function(r) {
    ```
  - **Impacto:** Elimina falsos positivos ao falhar a reversão da porta WAN física.

### `render > toggleWanToLan > cancelBtn.click()` (`src/modules/render.js:L656`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal de confirmação de conversão WAN->LAN sem aplicar alterações.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L654-L657`.
- **Auditoria de engenharia:** `chk.checked` já foi resetado para `false` em `L627`.
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982`).

### `render > toggleWanToLan > confirmConvertBtn.click()` (`src/modules/render.js:L661-L676`) — Nota: C
- **O que faz e papel arquitetural:** Confirma a conversão da porta WAN física em LAN chamando `autowan-wan-to-lan 1`.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['autowan-wan-to-lan', '1']` -> `equipe-dashboard-control:L302` -> `network.sh:L1756`. Confere.
- **Chamadores reais e ordem:** Botão `Confirmar e Converter` (`src/modules/render.js:L658-L677`).
- **Auditoria de engenharia:** **BUG P1 (`L6B-P1-402`) — Ignora `r.code` em `L665-L671`!** Se o backend recusar a conversão (ex.: proteção anti-lockout ou topologia incompatível retornando `exit 2`/`3`), a UI marca o switch como ativo e mostra `"convertida com sucesso!"` falsamente!
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-402`):** Adicionar `.then(checkControlResult)` após `fs.exec(...)` na `L665` e tratar `reloadAfterExpectedDisconnect` no `.catch()`.
  - **Antes (`L665-L666`):** `fs.exec(..., ['autowan-wan-to-lan', '1']).then(function(r) {`
  - **Depois:** `fs.exec(..., ['autowan-wan-to-lan', '1']).then(checkControlResult).then(function(r) {`
  - **Impacto:** Impede falso sucesso quando o backend bloqueia a conversão WAN->LAN.

### `render > toggleAutoWan()` (`src/modules/render.js:L692-L774`) — Nota: C
- **O que faz e papel arquitetural:** Desativa o Piloto Automático Auto-WAN (`autowan-toggle 0`) ou exibe modal informativo de confirmação antes de ativá-lo.
- **Contrato / forma correta de chamar:** `toggleAutoWan(chk, summaryEl, pillEl)`. RPC: `['autowan-toggle', '0']` (`L696`) -> `equipe-dashboard-control:L302` -> `network.sh:L1591`. Confere.
- **Chamadores reais e ordem:** `src/modules/render.js:L857`.
- **Auditoria de engenharia:** **BUG P1 (`L6B-P1-402`) — Ignora `r.code` em `L696-L711`!** Qualquer falha do backend ao desligar Auto-WAN resulta em falso positivo visual e reabilitação incorreta de `#ex-mwan-toggle`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-402`):** Inserir `.then(checkControlResult)` após `L696`.
  - **Antes (`L696-L697`):** `fs.exec(..., ['autowan-toggle', '0']).then(function(r) {`
  - **Depois:** `fs.exec(..., ['autowan-toggle', '0']).then(checkControlResult).then(function(r) {`
  - **Impacto:** Garante reversão do toggle caso `autowan-toggle 0` falhe.

### `render > toggleAutoWan > cancelBtn.click()` (`src/modules/render.js:L735`) — Nota: S
- **O que faz e papel arquitetural:** Cancela a ativação do Auto-WAN e fecha o modal.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L733-L736`.
- **Auditoria de engenharia:** Limpo (`chk.checked` já mantido `false` em `L719`).
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982`).

### `render > toggleAutoWan > confirmAutoWanBtn.click()` (`src/modules/render.js:L740-L768`) — Nota: C
- **O que faz e papel arquitetural:** Ativa o Auto-WAN (`autowan-toggle 1`) e atualiza UI de Auto-WAN e Multi-WAN.
- **Contrato / forma correta de chamar:** Handler `click`; RPC `['autowan-toggle', '1']` -> `equipe-dashboard-control:L302` -> `network.sh:L1591`. Confere.
- **Chamadores reais e ordem:** Botão `Entendi, Ativar Auto-WAN` (`src/modules/render.js:L737-L769`).
- **Auditoria de engenharia:** **BUG P1 (`L6B-P1-402`) — Ignora `r.code` em `L744-L762`!** Se `autowan-toggle 1` falhar no roteador, marca o switch como ligado, bloqueia `#ex-mwan-toggle` e notifica sucesso falso!
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-402`):** Encadear `.then(checkControlResult)` após `L744`.
  - **Antes (`L744-L745`):** `fs.exec(..., ['autowan-toggle', '1']).then(function(r) {`
  - **Depois:** `fs.exec(..., ['autowan-toggle', '1']).then(checkControlResult).then(function(r) {`
  - **Impacto:** Evita estado dessincronizado entre Auto-WAN e Multi-WAN em caso de erro.

### `render > setAutoWanPolicy()` (`src/modules/render.js:L777-L803`) — Nota: C
- **O que faz e papel arquitetural:** Altera a política Multi-WAN do Auto-WAN (`balanced` ou `failover`) via `autowan-policy-set <pol>`.
- **Contrato / forma correta de chamar:** `setAutoWanPolicy(pol)`. RPC: `['autowan-policy-set', pol]` -> `equipe-dashboard-control:L302` -> `network.sh:L1714`. Confere.
- **Chamadores reais e ordem:** `src/modules/render.js:L828, L835`.
- **Auditoria de engenharia:** **BUG P1 (`L6B-P1-402`) — Ignora `r.code` em `L782-L798`!** Atualiza classes dos botões e texto `#ex-mwan-mode` mesmo se `autowan-policy-set` falhar.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).
- **Sugestão (`L6B-P1-402`):** Encadear `.then(checkControlResult)` após `L782`.
  - **Antes (`L782-L783`):** `fs.exec(..., ['autowan-policy-set', pol]).then(function(r) {`
  - **Depois:** `fs.exec(..., ['autowan-policy-set', pol]).then(checkControlResult).then(function(r) {`
  - **Impacto:** Garante fidelidade do estado de política exibido.

### `render > autoWanBalancedBtn.click()` (`src/modules/render.js:L828`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona política Auto-WAN `'balanced'`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-autowan-pol-balanced` (`src/modules/render.js:L823-L829`).
- **Auditoria de engenharia:** Delegação direta.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > autoWanFailoverBtn.click()` (`src/modules/render.js:L835`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona política Auto-WAN `'failover'`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-autowan-pol-failover` (`src/modules/render.js:L830-L836`).
- **Auditoria de engenharia:** Delegação direta.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > sqmCard > clatSwitchToDualStackBtn.click()` (`src/modules/render.js:L1067-L1071`) — Nota: S
- **O que faz e papel arquitetural:** Atalho no banner de conflito SQM+464XLAT para migrar IPv6 de `ipv6_clat` para `dual_stack`.
- **Contrato / forma correta de chamar:** Handler `click`; chama `self.applyIpv6Mode('dual_stack')`.
- **Chamadores reais e ordem:** `#ex-qos-clat-warning button` (`src/modules/render.js:L1063-L1072`). (Obs.: banner estava inalcançável por causa de `L6B-P1-10`/`L6B-P1-401`).
- **Auditoria de engenharia:** Verifica existência de `self.applyIpv6Mode` antes de chamar.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > sqmCard > removeSqmBtn.click()` (`src/modules/render.js:L1091-L1094`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe propagação e abre o fluxo de remoção segura do plugin `sqm` (`self.removeFeature('sqm')`).
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** Botão `🗑️ Remover` no card SQM (`src/modules/render.js:L1087-L1095`).
- **Auditoria de engenharia:** Delega para `removeFeature` (que exige confirmação modal).
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > sqmCard > engineCakeBtn.click()` (`src/modules/render.js:L1115`) — Nota: A
- **O que faz e papel arquitetural:** Seleciona o motor de QoS `'cake'` (`self.selectSqmEngine('cake')`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-qos-engine-btn-cake` (`src/modules/render.js:L1110-L1135`).
- **Auditoria de engenharia:** `div[role="button"][tabindex="0"]` sem handler `keydown` `Enter`/`Space` (`L6B-P2-403`).
- **Confronto com upstream:** ARIA `button` role (MDN).
- **Sugestão (`L6B-P2-403`):** Adicionar `keydown` para `Enter`/`Space` ou usar `<button type="button">`.

### `render > sqmCard > engineHfscBtn.click()` (`src/modules/render.js:L1141`) — Nota: A
- **O que faz e papel arquitetural:** Seleciona o motor de QoS `'hfsc_fq_codel'` (`self.selectSqmEngine('hfsc_fq_codel')`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-qos-engine-btn-hfsc` (`src/modules/render.js:L1136-L1162`).
- **Auditoria de engenharia:** Mesmo detalhe de teclado (`L6B-P2-403`).
- **Confronto com upstream:** ARIA `button` role (MDN).
- **Sugestão (`L6B-P2-403`):** Adicionar `keydown` para `Enter`/`Space` ou usar `<button type="button">`.

### `render > lanCard > ipv6AdjustBtn.click()` (`src/modules/render.js:L1438`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de modos e prefixo IPv6 (`this.showIpv6Modal()`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `🌐 Ajustes IPv6` (`src/modules/render.js:L1435-L1439`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > ipv6ModeRow.click()` (`src/modules/render.js:L1452`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal IPv6 ao clicar na linha de Modo IPv6.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1448-L1456`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > ipv6PrefixRow.click()` (`src/modules/render.js:L1461`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal IPv6 ao clicar na linha de Prefixo IPv6 (PD).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L1457-L1465`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > lanCard > igmpToggle.change()` (`src/modules/render.js:L1485-L1487`) — Nota: S
- **O que faz e papel arquitetural:** Delega alternância de IGMP Snooping na bridge LAN para `self.toggleIgmp(ev.currentTarget)`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-lan-igmp-toggle` (`src/modules/render.js:L1481-L1488`).
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wifiEnvCard > wedToggle.change()` (`src/modules/render.js:L1541-L1569`) — Nota: S
- **O que faz e papel arquitetural:** Alterna aceleração de hardware MediaTek WED via `wifi-wed-toggle 0|1`, atualizando cache local e revertendo em erro.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['wifi-wed-toggle', '1'|'0']` -> `equipe-dashboard-control:L306` (`wifi*`) -> `wifi.sh:L1493`. Confere.
- **Chamadores reais e ordem:** `#ex-wed-toggle` (`src/modules/render.js:L1536-L1570`).
- **Auditoria de engenharia:** Desabilita input, valida `r.code`, sincroniza `capabilities` e `currentData` e reverte estado/texto em `.catch()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `render > wifiEnvCard > iotToggle.change()` (`src/modules/render.js:L1636-L1659`) — Nota: S
- **O que faz e papel arquitetural:** Alterna otimizações IoT/Alexas no rádio 2,4 GHz via `wifi-iot-optimize 0|1`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['wifi-iot-optimize', '1'|'0']` -> `equipe-dashboard-control:L306` -> `wifi.sh:L1391`. Confere.
- **Chamadores reais e ordem:** `#ex-iot-toggle` (`src/modules/render.js:L1631-L1660`).
- **Auditoria de engenharia:** Desabilita controle, checa `r.code`, reverte switch e resumo em erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `render > wifiEnvCard > dfsToggle.change()` (`src/modules/render.js:L1686-L1709`) — Nota: S
- **O que faz e papel arquitetural:** Alterna prevenção 802.11h CSA para canais DFS em 5 GHz via `wifi-dfs-optimize 0|1`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`. RPC: `['wifi-dfs-optimize', '1'|'0']` -> `equipe-dashboard-control:L306` -> `wifi.sh:L1455`. Confere.
- **Chamadores reais e ordem:** `#ex-dfs-toggle` (`src/modules/render.js:L1681-L1710`).
- **Auditoria de engenharia:** Desabilita controle, valida `r.code`, reverte em erro.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`).

### `render > wifi6Card > wifi6Toggle.change()` (`src/modules/render.js:L1841`) — Nota: S
- **O que faz e papel arquitetural:** Delega alternância de aceleração Wi-Fi 6/7 (BSS Coloring, AQL, Beamforming, PMF) para `self.toggleWifi6Accel`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-wifi6-toggle` (`src/modules/render.js:L1837-L1842`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > wifi6Card > wifiMloToggle.change()` (`src/modules/render.js:L1858`) — Nota: S
- **O que faz e papel arquitetural:** Delega alternância de Multi-Link Operation (Wi-Fi 7 MLO) para `self.toggleWifiMlo`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-wifi-mlo-toggle` (`src/modules/render.js:L1854-L1859`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > meshCard > roamingToggle.change()` (`src/modules/render.js:L1951`) — Nota: S
- **O que faz e papel arquitetural:** Delega alternância de roaming rápido 802.11k/v/r para `self.toggleRoaming`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-roaming-toggle` (`src/modules/render.js:L1946-L1952`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > meshCard > usteerToggle.change()` (`src/modules/render.js:L1975`) — Nota: A
- **O que faz e papel arquitetural:** Delega alternância/auto-download do assistente `usteer` para `self.toggleUsteer`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-usteer-toggle` (`src/modules/render.js:L1969-L1976`).
- **Auditoria de engenharia:** Chama `L.bind(function(ev){ self.toggleUsteer(ev.currentTarget); })` sem o 2º argumento `self` (inofensivo porque usa `self` por closure, porém `L.bind` sem contexto é redundante).
- **Confronto com upstream:** `LuCI.bind` (`luci.js`).
- **Sugestão:** Passar `, self` ou usar função direta `function(ev){ self.toggleUsteer(ev.currentTarget); }`.

### `render > meshCard > txBalanceToggle.change()` (`src/modules/render.js:L2047`) — Nota: S
- **O que faz e papel arquitetural:** Delega alternância de Potência Balanceada anti-sticky client para `self.toggleTxBalance`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-txbalance-toggle` (`src/modules/render.js:L2042-L2048`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > meshCard > meshConfigBtn.click()` (`src/modules/render.js:L2077`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal de configuração de enlace Mesh sem fio 802.11s (`self.showMeshModal()`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2074-L2078`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > meshCard > enhancerBtn.click()` (`src/modules/render.js:L2104`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal do Smart Wi-Fi Enhancer (`self.showWifiEnhancerModal()`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-enhancer-btn` (`src/modules/render.js:L2100-L2105`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > devicesCard > flushBtn.click()` (`src/modules/render.js:L2134`) — Nota: S
- **O que faz e papel arquitetural:** Chama `self.flushStaleLeases()` para limpar leases DHCP inativos.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-device-flush-btn` (`src/modules/render.js:L2129-L2135`).
- **Auditoria de engenharia:** Touch target `>= 40px`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `render > devicesAccordion.onToggle()` (`src/modules/render.js:L2184-L2188`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza `devicesDetailsEl.open` com o estado do accordion de Dispositivos, atualiza o resumo de refresh e re-agenda polling adaptativo imediatamente.
- **Contrato / forma correta de chamar:** Callback `onToggle(expanded)` de `setupCardAccordion`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2178-L2189`.
- **Auditoria de engenharia:** Boa integração com o ciclo adaptativo (ressalvando o estado inicial `open: true` em `L2145` coberto por `L6B-P1-08`).
- **Confronto com upstream:** N/A.

### `render > markUserActive()` (`src/modules/render.js:L2216-L2226`) — Nota: S
- **O que faz e papel arquitetural:** Registra atividade do usuário (com throttle de 2s para `pointermove`) e retoma polling normal imediato caso o painel estivesse em modo repouso/vigília (`>= 180s`).
- **Contrato / forma correta de chamar:** `markUserActive(isMove)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2228, L2230` (registrado com `{ passive: true, signal: actSig }`).
- **Auditoria de engenharia:** Excelente: `passive: true` não bloqueia scroll e `AbortSignal` garante remoção limpa no unmount.
- **Confronto com upstream:** MDN `EventTarget.addEventListener` (`passive`, `signal`, https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener).

### `renderMwanRulesSection()` (`src/modules/render.js:L2281-L2448`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza o bloco `<details>` de Regras Avançadas de Roteamento (PBR `mwan3`): preset BitTorrent/P2P e listagem dinâmica de regras `ark_rule_*`/`pbr_*` com toggles de ativação e botões de exclusão.
- **Contrato / forma correta de chamar:** `renderMwanRulesSection(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L985`.
- **Auditoria de engenharia:** Agrupa corretamente pares `_t`/`_u` (`L2309-L2316`), usa `E()` com arrays `[name]`, `[ipText]` (sem XSS mesmo com descrições arbitrárias em UCI `mwan3`).
- **Confronto com upstream:** `LuCI.dom.append` (`luci.js:L1315-L1321`).

### `renderMwanRulesSection > ruleToggle.change()` (`src/modules/render.js:L2361-L2365`) — Nota: S
- **O que faz e papel arquitetural:** Alterna habilitação de uma regra PBR `mwan3` delegando para `self.toggleMwanRule(r._id, ev.currentTarget.checked)`.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2357-L2366`.
- **Auditoria de engenharia:** Verifica existência de `self.toggleMwanRule`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderMwanRulesSection > deleteRuleBtn.click()` (`src/modules/render.js:L2373-L2377`) — Nota: S
- **O que faz e papel arquitetural:** Aciona `self.deleteMwanRule(r._id, name)` para remover regra PBR.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2369-L2378`.
- **Auditoria de engenharia:** Verifica existência do método; delega confirmação para `deleteMwanRule`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderMwanRulesSection > addRuleBtn.click()` (`src/modules/render.js:L2404-L2408`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de criação de nova regra PBR (`self.showAddMwanRuleModal()`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `+ Nova Regra` (`src/modules/render.js:L2401-L2409`).
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderMwanRulesSection > torrentPortsBtn.click()` (`src/modules/render.js:L2423-L2427`) — Nota: S
- **O que faz e papel arquitetural:** Abre modal de personalização de portas e IP do preset BitTorrent (`self.showMwanTorrentModal(rawTorrentPorts, rawTorrentIp)`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** Botão `⚙️ Portas` (`src/modules/render.js:L2419-L2428`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderMwanRulesSection > torrentToggle.change()` (`src/modules/render.js:L2435-L2439`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o preset de aceleração BitTorrent/P2P em Multi-WAN (`self.toggleMwanTorrentPreset`).
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `#ex-mwan-torrent-toggle` (`src/modules/render.js:L2430-L2440`).
- **Auditoria de engenharia:** Seguro.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2DoctorStrip()` (`src/modules/render.js:L2449-L2479`) — Nota: B
- **O que faz e papel arquitetural:** Constrói uma faixa compacta de status do Ark Doctor para o Cockpit V2 com dois botões de diagnóstico.
- **Contrato / forma correta de chamar:** `renderV2DoctorStrip(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** **Nenhum chamador ativo em `src/` nem `root/www/`** — código morto (`L6B-P2-405`).
- **Auditoria de engenharia:** Note-se que cria `#ex-v2-doc-title` (também referenciado por `lifecycle.js:L1051` e `render.js:L3489` sempre como `null` porque este strip nunca é inserido no DOM!).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).
- **Sugestão (`L6B-P2-405`):** Remover `renderV2DoctorStrip` (e referências órfãs a `#ex-v2-doc-title`) ou inseri-lo no layout se desejado:
  - **Antes (`L2449-L2479`):**
    ```js
    renderV2DoctorStrip: function(data) { /* nunca chamado; cria #ex-v2-doc-title ausente no DOM */ }
    ```
  - **Depois:**
    ```js
    // Remover renderV2DoctorStrip() e referências órfãs a #ex-v2-doc-title em lifecycle.js:L1051 e render.js:L3489.
    ```
  - **Impacto:** Elimina método morto e consultas DOM sempre nulas a `#ex-v2-doc-title`.

### `renderV2DoctorStrip > diagBtn.click()` (`src/modules/render.js:L2470`) — Nota: A
- **O que faz e papel arquitetural:** Abre `self.showDoctorModal('diagnosis')` ao clicar em `🔄 Diagnosticar`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2467-L2471` (dentro de método morto `L6B-P2-405`).
- **Auditoria de engenharia:** Faz exatamente a mesma ação do botão irmão `L2475` (`showDoctorModal('diagnosis')` em vez de `runDoctorAudit()`).
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2DoctorStrip > openDoctorBtn.click()` (`src/modules/render.js:L2475`) — Nota: S
- **O que faz e papel arquitetural:** Abre `self.showDoctorModal('diagnosis')` ao clicar em `Ver Painel Ark Doctor ↗`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2472-L2476` (dentro de método morto `L6B-P2-405`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2QuickStatusStrip()` (`src/modules/render.js:L2480-L2509`) — Nota: S
- **O que faz e papel arquitetural:** Monta a barra fixa de pílulas rápidas de status (AdBlock, QoS SQM, Estabilidade, Cache DNS, WireGuard, USB KSMBD, Wake-on-LAN, Aceleração) com navegação direta para cada seção/modal.
- **Contrato / forma correta de chamar:** `renderV2QuickStatusStrip(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2873`.
- **Auditoria de engenharia:** Uso limpo de `data-ark-menu-feature` para ocultação dinâmica de plugins não instalados.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2QuickStatusStrip > makePill()` (`src/modules/render.js:L2482-L2494`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica de botão `<button type="button" class="ex-v2-quick-pill">` com ícone, rótulo e valor dinâmico identificável por `valueId`.
- **Contrato / forma correta de chamar:** `makePill(icon, label, valueId, defaultVal, onClick, featureKey)` -> `HTMLButtonElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2500-L2507`.
- **Auditoria de engenharia:** Usa `<button type="button">` nativo (acessível por teclado) e `E()` com arrays.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2SwitchPortsCard()` (`src/modules/render.js:L2510-L2528`) — Nota: S
- **O que faz e papel arquitetural:** Cria o container do card visual de portas Ethernet físicas (`#ex-v2-switch-ports-card`), cujo grid `#ex-v2-switch-ports-grid` é preenchido por `updateV2CockpitStatus`.
- **Contrato / forma correta de chamar:** `renderV2SwitchPortsCard(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2876`.
- **Auditoria de engenharia:** Limpo, sem lógica de rede ou XSS.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2CategoryTabs()` (`src/modules/render.js:L2529-L2565`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza a barra de abas de categoria (Todos, Internet & WAN, Wi-Fi & Redes, Dispositivos, SQM & Desempenho, Segurança & USB) sincronizada com `sessionStorage['ark_v2_active_panel']`.
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `<nav id="ex-v2-category-tabs">`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2874`.
- **Auditoria de engenharia:** Usa `try/catch` em `sessionStorage`, `translateText(t.label)` e elemento semântico `<nav aria-label>`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2CategoryTabs > tabBtn.click()` (`src/modules/render.js:L2550-L2552`) — Nota: S
- **O que faz e papel arquitetural:** Chama `self.switchV2Panel(...)` ao selecionar uma aba de categoria.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2546-L2556`.
- **Auditoria de engenharia:** Direto e limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `toggleV2MobileSidebar()` (`src/modules/render.js:L2566-L2574`) — Nota: S
- **O que faz e papel arquitetural:** Abre/fecha a barra lateral responsiva mobile (`#ex-v2-sidebar` e `#ex-v2-sidebar-backdrop`).
- **Contrato / forma correta de chamar:** `toggleV2MobileSidebar(forceState)` (`boolean` opcional).
- **Chamadores reais e ordem:** `src/modules/render.js:L2581, L2862, L2934, L2947, L2963, L2975, L3026`.
- **Auditoria de engenharia:** Guardas nulas presentes (`if (!sb || !bd) return;`), toggle idempotente via `classList.toggle(..., next)`.
- **Confronto com upstream:** MDN `DOMTokenList.toggle`.

### `switchV2Panel()` (`src/modules/render.js:L2575-L2667`) — Nota: A
- **O que faz e papel arquitetural:** Alterna o painel ativo do layout V2 Cockpit, persiste em `sessionStorage['ark_v2_active_panel']`, atualiza classes `is-active` na sidebar/tabs, aplica `ark-v2-panel-hidden` nos blocos `[data-ark-panels]`, auto-expande módulos únicos e faz scroll suave com destaque opcional até `scrollTargetId`.
- **Contrato / forma correta de chamar:** `switchV2Panel(panelId, scrollTargetId)`.
- **Chamadores reais e ordem:** `render.js:L2500-L2506, L2551, L2697, L2716, L2735, L2916, L3040, L3048, L3627`.
- **Auditoria de engenharia:** Seguro e bem estruturado. Ponto de melhoria ligado a `L6B-P1-08`: ao alternar para/de `devices` ou `wifi`, não chama `this.scheduleAdaptiveRefresh(0)` nem `this.updateRefreshSummary(this.currentData)` (após corrigir `devicesExpanded()`, chamar `updateRefreshSummary` + re-agendar polling na troca de aba torna a transição 3s <-> 2s instantânea). Também `mobCurEl.textContent = panelLabels[targetPanel]` (`L2601`) não passa por `_t()` (depende do `MutationObserver`).
- **Confronto com upstream:** MDN `Element.scrollIntoView`, `Window.sessionStorage`.
- **Sugestão:** Ao trocar de painel (`L2645`), atualizar `updateRefreshSummary` se `this.currentData` existir e usar `_t(panelLabels[targetPanel])`.
  - **Antes (`L2601`):** `mobCurEl.textContent = panelLabels[targetPanel];`
  - **Depois:** `mobCurEl.textContent = _t(panelLabels[targetPanel]);` (e ao fim: `if (this.currentData) this.updateRefreshSummary(this.currentData);`).
  - **Impacto:** Tradução imediata na barra mobile e atualização instantânea do cadenciamento ao trocar de aba.

### `renderV2CockpitStatusOverview()` (`src/modules/render.js:L2668-L2739`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza os 3 cartões de resumo somente-leitura do Cockpit (Internet & Multi-WAN, Status do Wi-Fi, Dispositivos & LAN) com atalhos para as respectivas abas.
- **Contrato / forma correta de chamar:** `renderV2CockpitStatusOverview(data)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2875`.
- **Auditoria de engenharia:** Construção segura via `E()` com arrays.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2CockpitStatusOverview > makeRow()` (`src/modules/render.js:L2670-L2675`) — Nota: S
- **O que faz e papel arquitetural:** Helper local que constrói uma linha chave/valor `.ex-v2-stat-row` com ID de atualização dinâmica.
- **Contrato / forma correta de chamar:** `makeRow(label, valId, defaultVal)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2690-L2692, L2709-L2711, L2728-L2730`.
- **Auditoria de engenharia:** Seguro e conciso.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderV2CockpitStatusOverview > jumpWanBtn.click()` (`src/modules/render.js:L2697`) — Nota: S
- **O que faz e papel arquitetural:** Navega para a aba `'wan'` a partir do cartão de resumo WAN.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2694-L2698`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2CockpitStatusOverview > jumpWifiBtn.click()` (`src/modules/render.js:L2716`) — Nota: S
- **O que faz e papel arquitetural:** Navega para a aba `'wifi'` a partir do cartão de resumo Wi-Fi.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2713-L2717`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2CockpitStatusOverview > jumpDevicesBtn.click()` (`src/modules/render.js:L2735`) — Nota: S
- **O que faz e papel arquitetural:** Navega para a aba `'devices'` a partir do cartão de resumo Dispositivos/LAN.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2732-L2736`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout()` (`src/modules/render.js:L2740-L3050`) — Nota: B
- **O que faz e papel arquitetural:** Reorganiza os filhos do `root` no layout V2 Cockpit (atribuindo `data-ark-panels`, IDs de seção e `data-ark-feature`), constrói a barra mobile, a sidebar lateral e a gaveta LuCI, injeta visibilidade/lifecycle de plugins e ativa o painel salvo.
- **Contrato / forma correta de chamar:** `setupV2CockpitLayout(root, data)`. Idempotente via classe `ex-v2-cockpit-layout`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2205`.
- **Auditoria de engenharia:**
  1. **Classificação frágil por texto PT-BR (`L2826, L2830, L2841`, `L6B-P2-406`):** Identifica WireGuard (`txt.indexOf('WireGuard') !== -1`), ZeroTier (`txt.indexOf('ZeroTier') !== -1`) e AdBlock (`txt.indexOf('Bloqueador de Anúncios') !== -1`) lendo `el.textContent` em vez de classes CSS dedicadas (ambos `wireguardCard` e `zerotierCard` usam apenas `ex-remote-card`, sem `ex-wireguard-card` / `ex-zerotier-card`). Se o idioma for traduzido antes ou o rótulo mudar, a seção cai no ramo errado!
  2. **Fallback de versão obsoleto (`L2851`, `L6B-P2-407`):** `((this.capabilities && this.capabilities.update) || {}).current || '2.0.1'` exibe `'v2.0.1 Pro (V2)'` se `capabilities.update.current` faltar, em vez de usar `ARK_BUILD_VERSION` (`'2.2.31'`).
  3. **Gaveta LuCI (`renderV2LuciDrawer`) construída e anexada ao DOM sem gatilho na UI (`L3031, L3036-L3037`, `L6B-P2-408`):** Cria 30+ links e um campo de busca oculto permanentemente no DOM, pois nenhum botão chama `toggleV2LuciDrawer(true)` (a sidebar usa `<a>` direto para `admin/status/overview`).
  4. Expõe `window.arkSwitchV2Panel` e `window.toggleLuciDrawer` (`L3040-L3041`).
- **Confronto com upstream:** `LuCI.url` (`luci.js`).
- **Sugestão (`L6B-P2-406`, `L6B-P2-407`):** Adicionar classes distintas `ex-wireguard-card` e `ex-zerotier-card` em `vpn.js:L144, L1126` (testando por classe em `L2826-L2834`) e trocar `'2.0.1'` por `(typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '2.2.31')` na `L2851`:
  - **Antes (`L2826-L2851`):**
    ```js
    if (el.classList.contains('ex-remote-card') && txt.indexOf('WireGuard') !== -1) { ... }
    const arkVersion = ((this.capabilities && this.capabilities.update) || {}).current || '2.0.1';
    ```
  - **Depois:**
    ```js
    if (el.classList.contains('ex-wireguard-card')) { ... }
    const arkVersion = ((this.capabilities && this.capabilities.update) || {}).current
        || (typeof ARK_BUILD_VERSION !== 'undefined' ? ARK_BUILD_VERSION : '—');
    ```
  - **Impacto:** Elimina classificação dependente de texto traduzível e versão hardcoded obsoleta.

### `setupV2CockpitLayout > mobileMenuBtn.click()` (`src/modules/render.js:L2862`) — Nota: S
- **O que faz e papel arquitetural:** Abre/fecha o menu lateral mobile ao tocar em `☰ Menu`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2859-L2863`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > heroDevBtn.click()` (`src/modules/render.js:L2906`) — Nota: S
- **O que faz e papel arquitetural:** Abre a Central de Recursos ao clicar no selo `🛠️ DEV ON` no Hero.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-hero-dev-mode-btn` (`src/modules/render.js:L2900-L2907`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > navBtn()` (`src/modules/render.js:L2910-L2929`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica de botão de navegação da sidebar V2 associado a `panelId`, badge e opcional `featureKey`.
- **Contrato / forma correta de chamar:** `navBtn(panelId, icon, label, badgeId, badgeText, featureKey)` -> `HTMLButtonElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2968, L2985-L2999`.
- **Auditoria de engenharia:** Usa `<button type="button">` e atributos `data-ark-menu-feature` / `data-default-badge`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `setupV2CockpitLayout > navBtn > btn.click()` (`src/modules/render.js:L2916`) — Nota: S
- **O que faz e papel arquitetural:** Alterna para o painel correspondente ao item da sidebar (`self.switchV2Panel(panelId)`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2911-L2922`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > actionNavBtn()` (`src/modules/render.js:L2930-L2942`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica de botão de ação da sidebar (Ark Doctor, Central de Plugins, Hardware & Silício) que fecha a sidebar mobile antes de executar `onClick()`.
- **Contrato / forma correta de chamar:** `actionNavBtn(icon, label, badgeText, onClick)` -> `HTMLButtonElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3003-L3005`.
- **Auditoria de engenharia:** Limpo e acessível.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `setupV2CockpitLayout > actionNavBtn > btn.click()` (`src/modules/render.js:L2934`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a sidebar mobile e invoca o callback `onClick()`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2931-L2935`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > sidebarBackdrop.click()` (`src/modules/render.js:L2947`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a sidebar mobile ao clicar fora dela (no backdrop).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-v2-sidebar-backdrop` (`src/modules/render.js:L2944-L2948`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > sidebarCloseBtn.click()` (`src/modules/render.js:L2963`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a sidebar mobile pelo botão `✕`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L2960-L2964`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > telemetryNavLink.click()` (`src/modules/render.js:L2974-L2977`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a sidebar mobile e interrompe timers do ciclo de vida antes de navegar para `/admin/status/ark-telemetry`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-v2-nav-telemetry` (`src/modules/render.js:L2969-L2984`).
- **Auditoria de engenharia:** Boa prática chamando `_stopLifecycleTimers()` antes da navegação.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `setupV2CockpitLayout > rebootSidebarBtn.click()` (`src/modules/render.js:L3026`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a sidebar mobile e abre o modal de confirmação de reinicialização (`self.requestReboot()`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3023-L3027`.
- **Auditoria de engenharia:** Delega para `requestReboot` (com confirmação modal).
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderPluginLifecycleBar()` (`src/modules/render.js:L3051-L3132`) — Nota: S
- **O que faz e papel arquitetural:** Constrói a barra de ciclo de vida inline de cada módulo/plugin (`Instalar` quando ausente, ou `Ativar`/`Desativar` + `Remover` quando instalado) com badges de estado e memória pós-atualização.
- **Contrato / forma correta de chamar:** `renderPluginLifecycleBar(key, compact)` -> `HTMLElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3185, L3211`.
- **Auditoria de engenharia:** Seguro (`E()` com arrays), respeita `meta.canToggle`, `meta.canRemove` e `meta.nativeDaemon`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1315`).

### `renderPluginLifecycleBar > installBtn.click()` (`src/modules/render.js:L3079-L3082`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe propagação e chama `self.installFeature(key)` para instalar o plugin ausente.
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3076-L3083`.
- **Auditoria de engenharia:** `ev.stopPropagation()` evita disparar acordeão pai.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderPluginLifecycleBar > toggleBtn.click()` (`src/modules/render.js:L3099-L3102`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe propagação e chama `self.toggleFeatureState(key, !active)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3095-L3103`.
- **Auditoria de engenharia:** Delega confirmação de desativação para `toggleFeatureState` (`system.js:L3593`).
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderPluginLifecycleBar > removeBtn.click()` (`src/modules/render.js:L3110-L3113`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe propagação e chama `self.removeFeature(key)`.
- **Contrato / forma correta de chamar:** Handler `click(ev)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3106-L3114`.
- **Auditoria de engenharia:** Delega confirmação destrutiva para `removeFeature`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `applyFeatureVisibilityAndLifecycle()` (`src/modules/render.js:L3133-L3256`) — Nota: C
- **O que faz e papel arquitetural:** Controla visibilidade de seções `[data-ark-feature]` e itens de menu `[data-ark-menu-feature]` conforme Modo DEV/instalação/remoção e injeta ou substitui as barras `.ex-plugin-lifecycle-bar` em cada seção e em `usteer`.
- **Contrato / forma correta de chamar:** `applyFeatureVisibilityAndLifecycle(rootEl)`.
- **Chamadores reais e ordem:** `render.js:L3043, L3409`, `system.js:L1834, L3488, L3520`.
- **Auditoria de engenharia:** **Gargalo de performance / churn DOM a cada poll de 2–3s (`L6B-P1-403`):** É invocada incondicionalmente por `updateV2CockpitStatus(data)` (`L3409`) em **TODO ciclo de polling de 2–3 segundos**, mesmo quando `this.capabilities` e o estado de DEV não mudaram! A cada 2–3s, `L3185-L3188` e `L3211-L3214` criam ~12 novas árvores DOM via `renderPluginLifecycleBar()` e executam `replaceChild(newBar, oldBar)`:
  1. Em idiomas `en`/`es`, cada `replaceChild` dispara o `MutationObserver` (`formatters.js:L147`) executando `translateTree()` completo sobre 12 subárvores a cada 2–3s!
  2. Se o usuário estiver focando/clicando em um botão de `ex-plugin-lifecycle-bar` no instante do poll, o botão é destruído e substituído sob o cursor/teclado, perdendo foco ou cancelando o clique!
- **Confronto com upstream:** MDN `MutationObserver` (https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver) observa cada mutação `childList` gerada por `replaceChild`.
- **Sugestão (`L6B-P1-403`):** Memorizar a assinatura do estado de cada barra (`[installed, active, user_disabled, user_removed, devMode].join(':')` em `oldBar.dataset.lifecycleSig`) e só chamar `replaceChild` quando a assinatura mudar:
  - **Antes (`L3185-L3188`):**
    ```js
    const newBar = self.renderPluginLifecycleBar(key, false);
    if (oldBar && oldBar.parentNode) {
        oldBar.parentNode.replaceChild(newBar, oldBar);
    }
    ```
  - **Depois:**
    ```js
    const barSig = [installed, active, !!f.user_disabled, !!f.user_removed, devMode].join(':');
    if (oldBar && oldBar.getAttribute('data-lifecycle-sig') === barSig) return;
    const newBar = self.renderPluginLifecycleBar(key, false);
    newBar.setAttribute('data-lifecycle-sig', barSig);
    if (oldBar && oldBar.parentNode) {
        oldBar.parentNode.replaceChild(newBar, oldBar);
    }
    ```
  - **Impacto:** Elimina ~12 substituições DOM + 12 walks do `MutationObserver` a cada 2–3s e preserva foco/cliques do usuário.

### `renderV2LuciDrawer()` (`src/modules/render.js:L3257-L3375`) — Nota: B
- **O que faz e papel arquitetural:** Constrói a gaveta lateral pesquisável de atalhos para páginas nativas do OpenWrt LuCI (Status, Sistema, Rede/Firewall, Serviços/VPN).
- **Contrato / forma correta de chamar:** Sem parâmetros; retorna `{ backdrop, drawer }`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3031`.
- **Auditoria de engenharia:**
  1. **BUG P1 — Rota quebrada (404) em OpenWrt 24.10/25.12 (`L3285`, `L6B-P1-404`):** Em `L3285`: `{ label: 'Gerenciador de Pacotes (apk / opkg)', route: 'system/opkg', meta: '/system/opkg' }`. No OpenWrt 24.10 e 25.12 (que introduziu `apk`), o pacote `luci-app-opkg` foi renomeado para `luci-app-package-manager` com rota **`admin/system/package-manager`** (`openwrt/luci` branch `openwrt-24.10`, `applications/luci-app-package-manager/root/usr/share/luci/menu.d/luci-app-package-manager.json`)! Clicar nesse item no OpenWrt 24.10+/25.12 retorna 404!
  2. **Componente sem gatilho na UI (`L6B-P2-408`):** A gaveta inteira é montada e inserida no DOM em todo boot, mas nenhum botão chama `toggleV2LuciDrawer(true)`.
  3. Construção DOM segura (`E()` com arrays).
- **Confronto com upstream:** `openwrt/luci` (`openwrt-24.10`), `applications/luci-app-package-manager/root/usr/share/luci/menu.d/luci-app-package-manager.json` (https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/root/usr/share/luci/menu.d/luci-app-package-manager.json — declara `"admin/system/package-manager"`).
- **Sugestão (`L6B-P1-404`):** Selecionar a rota conforme `this.capabilities.package_manager`:
  - **Antes (`L3285`):** `{ label: 'Gerenciador de Pacotes (apk / opkg)', route: 'system/opkg', meta: '/system/opkg' },`
  - **Depois:**
    ```js
    const pkgRoute = (this.capabilities && this.capabilities.package_manager === 'apk') ? 'system/package-manager' : 'system/opkg';
    // ...
    { label: 'Gerenciador de Pacotes (apk / opkg)', route: pkgRoute, meta: '/' + pkgRoute },
    ```
  - **Impacto:** Corrige link 404 no OpenWrt 24.10/25.12 mantendo compatibilidade retroativa com 19.07–23.05 (`opkg`).

### `renderV2LuciDrawer > buildUrl()` (`src/modules/render.js:L3259-L3264`) — Nota: S
- **O que faz e papel arquitetural:** Monta URL completa de rota LuCI usando `L.url('admin/' + route)` com fallback `/cgi-bin/luci/admin/`.
- **Contrato / forma correta de chamar:** `buildUrl(route)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3325, L3360`.
- **Auditoria de engenharia:** Seguro e compatível com prefixo customizado do uHTTPd.
- **Confronto com upstream:** `LuCI.url` (`luci.js`).

### `renderV2LuciDrawer > backdrop.click()` (`src/modules/render.js:L3339`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a gaveta LuCI ao clicar no backdrop.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `#ex-v2-luci-drawer-backdrop` (`src/modules/render.js:L3336-L3340`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2LuciDrawer > closeBtn.click()` (`src/modules/render.js:L3354`) — Nota: S
- **O que faz e papel arquitetural:** Fecha a gaveta LuCI pelo botão `✕`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3351-L3355`.
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `renderV2LuciDrawer > searchInput.input()` (`src/modules/render.js:L3369`) — Nota: S
- **O que faz e papel arquitetural:** Filtra os links da gaveta LuCI em tempo real conforme o texto digitado.
- **Contrato / forma correta de chamar:** Handler `input(ev)`.
- **Chamadores reais e ordem:** `#ex-v2-drawer-search` (`src/modules/render.js:L3364-L3370`).
- **Auditoria de engenharia:** Limpo.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `toggleV2LuciDrawer()` (`src/modules/render.js:L3376-L3392`) — Nota: S
- **O que faz e papel arquitetural:** Abre/fecha a gaveta LuCI, limpa o campo de busca e foca o input ao abrir.
- **Contrato / forma correta de chamar:** `toggleV2LuciDrawer(forceState)`.
- **Chamadores reais e ordem:** `render.js:L3041` (`window.toggleLuciDrawer`), `L3339`, `L3354` (sem gatilho de abertura na UI — `L6B-P2-408`).
- **Auditoria de engenharia:** Guardas nulas e `try/catch` em `inp.focus()`.
- **Confronto com upstream:** MDN `DOMTokenList.toggle`.

### `filterV2LuciDrawer()` (`src/modules/render.js:L3393-L3404`) — Nota: S
- **O que faz e papel arquitetural:** Filtra os links `.ex-v2-drawer-link` por substring em `data-search` (ocultando cabeçalhos de categoria durante busca ativa).
- **Contrato / forma correta de chamar:** `filterV2LuciDrawer(query)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3369, L3388`.
- **Auditoria de engenharia:** Puro manipulação de `style.display`, sem regex ou XSS.
- **Confronto com upstream:** API DOM padrão.

### `updateV2CockpitStatus()` (`src/modules/render.js:L3405-L3752`) — Nota: C
- **O que faz e papel arquitetural:** Atualiza todos os elementos do Cockpit V2 a cada tick de polling: badge de dispositivos na sidebar, pílulas rápidas (AdBlock, SQM, WireGuard, KSMBD, WoL, Aceleração), grid visual de portas físicas de switch Ethernet e os 3 cartões de resumo (WAN, Wi-Fi, LAN/Dispositivos).
- **Contrato / forma correta de chamar:** `updateV2CockpitStatus(data)`.
- **Chamadores reais e ordem:** `lifecycle.js:L1003`, `render.js:L3049`.
- **Auditoria de engenharia:** **QUATRO DEFEITOS REAIS IDENTIFICADOS:**
  1. **BUG P1 — ID inexistente `ex-main-status` faz card de Wi-Fi no Cockpit exibir sempre `ATIVO` mesmo desligado (`L3709-L3731`, `L6B-P1-405`):** Em `render.js:L209` (e `wifi.js:L14`), o pill do Wi-Fi principal tem ID **`ex-main-wifi-status`**. Na `L3709`, `updateV2CockpitStatus` consulta `document.getElementById('ex-main-status')`, que é **sempre `null`**! Assim, os ramos `offline` (`L3721`) e `standby` (`L3724`) nunca executam e `#ex-v2-stat-wifi-pill` cai sempre no `else` (`L3728`: **`online` / `ATIVO`**) mesmo com o Wi-Fi desligado!
  2. **BUG P1 — Churn DOM completo em todo tick de 2–3s (`L3409` + `L3649`, `L6B-P1-403`):** Chama `applyFeatureVisibilityAndLifecycle` (recriando ~12 barras de plugin) **E** chama `portsGrid.replaceChildren.apply(portsGrid, boxes)` (`L3649`) reconstruindo todas as caixas de portas Ethernet a cada 2–3s mesmo quando link/velocidade não mudaram (disparando `MutationObserver` em EN/ES e cancelando cliques nas portas durante o poll).
  3. **BUG P2 — Hardcode `'(DHCP Ativo)'` em modo AP/HUB ou DHCP desligado (`L3744`, `L6B-P2-409`):** `setTxt('ex-v2-stat-lan-ip', lanIp + ' (DHCP Ativo)')` afirma sempre `"DHCP Ativo"`, contradizendo `#ex-lan-dhcp` (`lifecycle.js:L766-L772`) quando o roteador está em Modo AP, Modo HUB ou com DHCP desativado!
  4. **BUG P2 — `wgEl` na pílula rápida (`L3445`) ignora modo Cliente WireGuard:** Exibe `'Standby'` quando `wgFeat.active` (servidor local) é `false`, mesmo que `wgFeat.client_online` seja `true` (enquanto `vpn.js:L1002` exibe `'CLIENTE CONECTADO'`).
- **Confronto com upstream:** MDN `Document.getElementById`, `Element.replaceChildren`, `MutationObserver`.
- **Sugestão (`L6B-P1-405`, `L6B-P2-409`):**
  - **Antes (`L3709, L3744`):**
    ```js
    const mainWifiPill = document.getElementById('ex-main-status');
    ...
    setTxt('ex-v2-stat-lan-ip', lanIp + ' (DHCP Ativo)');
    ```
  - **Depois:**
    ```js
    const mainWifiPill = document.getElementById('ex-main-wifi-status');
    ...
    const dhcpEl = document.getElementById('ex-lan-dhcp');
    const dhcpTxt = (dhcpEl && dhcpEl.textContent && dhcpEl.textContent.indexOf('Desativado') !== -1) ? ' (DHCP Desativado)' : ' (DHCP Ativo)';
    setTxt('ex-v2-stat-lan-ip', lanIp + dhcpTxt);
    ```
    E memorizar assinatura de `portDefs` antes de chamar `portsGrid.replaceChildren(...)` na `L3649` (`L6B-P1-403`).
  - **Impacto:** Corrige falso estado verde do Wi-Fi no Cockpit, corrige texto de DHCP em modo AP/estático e elimina reconstrução DOM redundante das portas a cada 2–3s.

### `updateV2CockpitStatus > getPortMaxSpeed()` (`src/modules/render.js:L3508-L3511`) — Nota: S
- **O que faz e papel arquitetural:** Resolve a velocidade máxima nominal (`max_speed`, fallback `'1G'`) de uma porta física.
- **Contrato / forma correta de chamar:** `getPortMaxSpeed(dev, hw)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3520, L3556, L3593`.
- **Auditoria de engenharia:** Direto e seguro.
- **Confronto com upstream:** Consome `getPortMeta` (`src/core/helpers.js:L84`).

### `updateV2CockpitStatus > portBox.click()` (`src/modules/render.js:L3627`) — Nota: S
- **O que faz e papel arquitetural:** Ao clicar numa porta do switch visual no Cockpit, muda para a aba `'wan'` e faz scroll com flash até o card da porta clicada (`targetSection`).
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3625-L3629`.
- **Auditoria de engenharia:** Boa navegabilidade; nota menor de a11y: `<div class="ex-v2-port-box">` clicável sem `role="button"`/`tabindex="0"`/`keydown` (`L6B-P2-403`).
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1408`).

### `updateV2CockpitStatus > setTxt()` (`src/modules/render.js:L3657-L3660`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `el.textContent` de um elemento por ID somente quando `val` é truthy.
- **Contrato / forma correta de chamar:** `setTxt(id, val)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3667, L3675, L3679, L3716-L3718, L3732-L3736, L3744-L3750`.
- **Auditoria de engenharia:** Seguro contra XSS (`textContent`).
- **Confronto com upstream:** MDN `Node.textContent` (https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent).

---

## Achados da Parte 4 (`render.js`)

| ID | Sev | arquivo:linhas | Resumo | Referência |
|---|---|---|---|---|
| `L6B-P0-03` | **P0** | `src/modules/render.js:L476` + `starlink.js:L3-L10` | `this.starlinkCard(data)` passa snapshot de `fetchData()` sem `.features` nem `.detectionData`, zerando a detecção de antenas Starlink (achado compartilhado com Parte 1). | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) (`luci.js:L1886-L1964`) |
| `L6B-P1-08` | **P1** | `src/modules/render.js:L2145` + `lifecycle.js:L237, L589-L592` | `<details id="ex-device-details" open>` nasce aberto e força `devicesExpanded() === true` em todas as abas V2, disparando polling de 2s com 4–6 forks de shell por ciclo (compartilhado com Parte 1). | [LuCI.fs](https://openwrt.github.io/luci/jsapi/luci/fs), [LuCI.poll](https://openwrt.github.io/luci/jsapi/luci/poll) |
| `L6B-P1-401` | **P1** | `src/modules/render.js:L1027, L1030, L1031` | Lê `data.equipeDashboardConfig.settings` e `.ipv6.mode` sem `.values` (sempre `undefined`), ocultando permanentemente `#ex-qos-clat-warning` e overrides no render inicial. | [LuCI.rpc](https://openwrt.github.io/luci/jsapi/luci/rpc) |
| `L6B-P1-402` | **P1** | `src/modules/render.js:L613, L630, L665, L696, L744, L782` | 5 mutações Auto-WAN (`autowan-wan-to-lan`, `autowan-toggle`, `autowan-policy-set`) e 1 consulta (`autowan-can-convert-wan`) não verificam `r.code`, exibindo falso sucesso quando o backend retorna erro. | [LuCI.fs.exec](https://openwrt.github.io/luci/jsapi/luci/fs) (`openwrt-24.10` `fs.js:L268-L276`) |
| `L6B-P1-403` | **P1** | `src/modules/render.js:L3185-L3188, L3211-L3214, L3409, L3649` | `updateV2CockpitStatus()` (todo poll de 2–3s) substitui ~12 barras `.ex-plugin-lifecycle-bar` via `replaceChild` e reconstrói todas as caixas de portas via `portsGrid.replaceChildren`, disparando `MutationObserver` (`translateTree`) e perdendo foco/cliques. | [MDN MutationObserver](https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver) |
| `L6B-P1-404` | **P1** | `src/modules/render.js:L3285` | Rota fixa `system/opkg` na gaveta LuCI retorna 404 no OpenWrt 24.10+/25.12 (`apk`), onde a rota oficial é `admin/system/package-manager`. | [luci-app-package-manager.json](https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/root/usr/share/luci/menu.d/luci-app-package-manager.json) |
| `L6B-P1-405` | **P1** | `src/modules/render.js:L3709-L3731` | Consulta ID inexistente `ex-main-status` (correto: `ex-main-wifi-status`, `render.js:L209`), fazendo o cartão Wi-Fi do Cockpit exibir sempre `ATIVO` (verde) mesmo com Wi-Fi desligado. | [LuCI.dom](https://openwrt.github.io/luci/jsapi/luci/dom) |
| `L6B-P2-401` | **P2** | `src/modules/render.js:L2264-L2267` | Executa `this.update(data)` duas vezes seguidas na montagem (`L2264` síncrono e `L2266` via `setTimeout(..., 0)`), duplicando trabalho DOM inicial. | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) |
| `L6B-P2-402` | **P2** | `src/modules/render.js:L246` | Closure `speedWanCard` morto (nunca utilizado). | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) |
| `L6B-P2-403` | **P2** | `src/modules/render.js:L235, L1110-L1142, L3625` | Elementos `<div>` interativos (`healthItem`, botões motor SQM, caixas de porta) sem suporte a teclado `Enter`/`Space`. | [MDN addEventListener](https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener) |
| `L6B-P2-404` | **P2** | `src/modules/render.js:L368-L371` | Botão `Restaurar como WAN1` dispara `wan-save` sem modal de confirmação quando `!wan1OnOtherPort && !isAllLanMode`. | [LuCI.ui.showModal](https://openwrt.github.io/luci/jsapi/luci/ui) |
| `L6B-P2-405` | **P2** | `src/modules/render.js:L2449-L2479` | Método `renderV2DoctorStrip` morto (nunca chamado), deixando `#ex-v2-doc-title` inexistente no DOM. | [LuCI.dom](https://openwrt.github.io/luci/jsapi/luci/dom) |
| `L6B-P2-406` | **P2** | `src/modules/render.js:L2826-L2841` | Classificação de painéis WireGuard/ZeroTier/AdBlock depende de `textContent` em PT-BR em vez de classes CSS dedicadas. | [MDN Node.textContent](https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent) |
| `L6B-P2-407` | **P2** | `src/modules/render.js:L2851` | Fallback de versão hardcoded obsoleto `'2.0.1'` na sidebar em vez de `ARK_BUILD_VERSION` (`2.2.31`). | [LuCI.view](https://openwrt.github.io/luci/jsapi/luci/view) |
| `L6B-P2-408` | **P2** | `src/modules/render.js:L3031, L3257-L3392` | Gaveta `renderV2LuciDrawer` (30+ links + busca) é montada no DOM em todo boot sem nenhum botão na UI que invoque `toggleV2LuciDrawer(true)`. | [LuCI.dom](https://openwrt.github.io/luci/jsapi/luci/dom) |
| `L6B-P2-409` | **P2** | `src/modules/render.js:L3445, L3744` | Card LAN do Cockpit concatena `'(DHCP Ativo)'` mesmo com DHCP desligado/modo AP; pílula WireGuard ignora `wgFeat.client_online`. | [MDN Node.textContent](https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent) |

---

## Referências consultadas (Parte 4)

- LuCI JS API — `LuCI.view`: https://openwrt.github.io/luci/jsapi/luci/view
- LuCI JS API — `LuCI.dom`: https://openwrt.github.io/luci/jsapi/luci/dom
- LuCI JS API — `LuCI.ui`: https://openwrt.github.io/luci/jsapi/luci/ui
- LuCI JS API — `LuCI.poll`: https://openwrt.github.io/luci/jsapi/luci/poll
- LuCI JS API — `LuCI.fs`: https://openwrt.github.io/luci/jsapi/luci/fs
- LuCI JS API — `LuCI.rpc`: https://openwrt.github.io/luci/jsapi/luci/rpc
- OpenWrt LuCI (`openwrt-24.10`) `luci.js`: https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js
- OpenWrt LuCI (`openwrt-24.10`) `ui.js`: https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js
- OpenWrt LuCI (`openwrt-24.10`) `fs.js`: https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js
- OpenWrt LuCI (`openwrt-24.10`) `luci-app-package-manager` menu JSON: https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-package-manager/root/usr/share/luci/menu.d/luci-app-package-manager.json
- MDN `MutationObserver`: https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver
- MDN `AbortController`: https://developer.mozilla.org/en-US/docs/Web/API/AbortController
- MDN `EventTarget.addEventListener`: https://developer.mozilla.org/en-US/docs/Web/API/EventTarget/addEventListener
- MDN `Node.textContent`: https://developer.mozilla.org/en-US/docs/Web/API/Node/textContent
- MDN `Window.sessionStorage`: https://developer.mozilla.org/en-US/docs/Web/API/Window/sessionStorage
