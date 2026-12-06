# Auditoria ARK Router v2.2.31 — LOTE 6 Parte B (SPA Frontend — Parte 3: `network.js` e `netwatch.js` + Índice Consolidado)

- **Escopo (L6B Helper B):** `src/modules/network.js`, `src/modules/netwatch.js`, `src/modules/devices.js`, `src/modules/doctor_perf.js`, `src/modules/storage_wol.js`
  - **Este arquivo (`AUDIT_LOTE_6B_parte3.md`):** cabeçalho consolidado, matriz de contratos RPC/ACL, fichas completas de `src/modules/network.js` (71/71) e `src/modules/netwatch.js` (68/68), seção consolidada `## Achados do Lote` (`L6B-P0-301..311`, `L6B-P1-301..312`, `L6B-P2-301..309`) e `## Referências consultadas`.
  - **Continuação (`AUDIT_LOTE_6B_parte5.md`):** fichas completas de `src/modules/devices.js` (44/44), `src/modules/doctor_perf.js` (62/62) e `src/modules/storage_wol.js` (42/42).
- **Repositório canônico:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router` (somente leitura; `overview.js` e `po/*` não lidos).
- **Versão confirmada:** `2.2.31` — **sem divergências** entre `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`), `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`) e `src/core/header.js:L30` (`ARK_BUILD_VERSION = '2.2.31'`).
- **Colisão de métodos entre módulos (`Object.assign` em `scripts/build_frontend_bundle.py:L89-L92`):** verificada via `docs/audit/full-v2.2.31/scratch/lote6b/dup_method_keys.txt` (0 bytes — **nenhuma chave de método duplicada** entre os 16 módulos).
- **Verificação global de diálogos nativos proibidos e XSS:** `0` ocorrências de `alert()`, `confirm()`, `prompt()`, `eval()`, `new Function()`, `document.write()`, `dom.content()` ou `E('tag', {...}, 'stringCrua')` nos 5 arquivos. Todos os dados não confiáveis (hostnames DHCP, `vendor_class`, SSIDs, nomes de dispositivos, alvos/traces NetWatch, usuários SMB) passam por `E('tag', {}, [valor])` (`document.createTextNode`, `luci.js:L1325`) ou `.textContent`. Pontos específicos de hardening (`ui.showModal(titleStr, ...)` -> `h4.innerHTML` e `btn.innerHTML`) estão documentados em `L6B-P1-308` e `L6B-P2-309`.

## Comando de contagem e cobertura (100% auditado)

```sh
for f in network netwatch devices doctor_perf storage_wol; do
  printf "%-30s %d\n" "src/modules/$f.js" "$(rg -cP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt "src/modules/$f.js")"
done
```

| Arquivo | Linhas | Funções encontradas (`rg -cP -f`) | Funções auditadas | Relatório |
|---|---:|---:|---:|---|
| `src/modules/network.js` | 2942 | 71 | 71/71 | `AUDIT_LOTE_6B_parte3.md` |
| `src/modules/netwatch.js` | 2757 | 68 | 68/68 | `AUDIT_LOTE_6B_parte3.md` |
| `src/modules/devices.js` | 2020 | 44 | 44/44 | `AUDIT_LOTE_6B_parte5.md` |
| `src/modules/doctor_perf.js` | 1720 | 62 | 62/62 | `AUDIT_LOTE_6B_parte5.md` |
| `src/modules/storage_wol.js` | 1209 | 42 | 42/42 | `AUDIT_LOTE_6B_parte5.md` |
| **Total** | **10648** | **287** | **287/287** | **Parte 3 + Parte 5** |

*Nota sobre handlers inline de 1 linha:* checagem adicional (`rg` para `const/let/var = function|L.bind|=>` e `function nome`) confirmou **0 funções nomeadas omitidas** pelo `js_func_pattern.txt`. Handlers anônimos inline na mesma linha de `E(...)` (ex.: `network.js:L1633,L1649,L1881,L2315,L2448`, `netwatch.js:L2482,L2509,L2716`, `devices.js:L1987`, `storage_wol.js:L250`) são auditados explicitamente dentro das fichas dos seus métodos pais.

## Verificação consolidada de ACL (`rpcd`) e despacho RPC

- **ACL `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`:** autoriza `write.file["/usr/sbin/equipe-dashboard-control"] = ["exec"]` (L46), `read.file["/bin/ping"] = ["exec"]` (L6) e `read.ubus` para todas as declarações em `src/core/rpc.js:L1-L16`. Nenhuma chamada dos 5 módulos usa `fs.exec_direct`.
- **Despacho em `root/usr/sbin/equipe-dashboard-control:L280-L343`:** todas as ações literais e dinâmicas dos 5 arquivos foram conferidas contra a ordem dos braços do `case` e contra os rótulos + argumentos posicionais/chave=valor em `network.sh`, `sqm.sh`, `ezsetup.sh`, `netwatch.sh`, `devices.sh`, `system.sh`, `doctor.sh` e `storage_wol.sh`. Não há ação órfã (inexistente no backend), porém foram comprovadas **incompatibilidades de contrato/argumento** em `network.js:L270-L276` (`L6B-P0-301`), `network.js:L2503` (`L6B-P1-304`), `devices.js:L1956,L1995` (`L6B-P0-308`) e `storage_wol.js:L198-L214` (`L6B-P0-306`).

---

# 1. `src/modules/network.js`

**Funções encontradas: 71 | Funções auditadas: 71/71**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/network.js`

### `updateWan()` (`src/modules/network.js:L3-L101`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza os campos DOM de um card WAN (`ex-wan1`, `ex-wan2`, …) com status online/standby/offline, link físico (velocidade/duplex/degradação), IPv4/IPv6 (incluindo fallback nas interfaces companheiras `wan6`/`wanN_6`), plano contratado, latência, tráfego diário, sessão e uptime.
- **Contrato / forma correta de chamar:** `(prefix, i, d, physical, m, ping, cfg, daily)`. Exige `this.currentData`, helpers `getPortMeta`, `values`, `setPill`, `text`, `iface`, `getPingTargetInfo`, `getPingTargetShortLabel`, `kbpsToMbpsInput`, `wanProtoLabel`, `wanGateway`, `cidrMask`, `wanDns`, `formatPortSpeedMbps`, `formatBytes`, `formatUptime`, `_t`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L688` (`this.updateWan('ex-' + w.domId, i, d, phy, m, ping, cfg, wanDaily[w.iface]||null)`) — argumentos em ordem e tipo exatos.
- **Auditoria de engenharia:** DOM seguro — usa exclusivamente `setPill` e `text` (`textContent`, `formatters.js:L225-L226`), zero XSS mesmo com strings de interface/DNS. Sem vazamento de timers/listeners. Único ponto menor: strings literais em L33-L40, L51, L57 e L100 (`'EM REDE LOCAL (LAN)'`, `'Medindo…'`, `'Tempo esgotado'`, `'Coletando…'`) omitem `_t()` (dependem do `MutationObserver` de `translateTree` em `formatters.js:L143-L157`, que funciona para nós de texto simples mas não para strings compostas como `link` em L57).
- **Confronto com upstream:** `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom`); estrutura `ipv4-address`, `ipv6-address`, `ipv6-prefix` compatível com `network.interface dump` do `netifd` OpenWrt 19.07–25.12.
- **Sugestão:** Envolver os fragmentos compostos de `link` e estados em `_t()` para consistência em `en`/`es`. Impacto: i18n completo sem custo de CPU.

### `updateLan()` (`src/modules/network.js:L102-L113`) — Nota: A
- **O que faz e papel arquitetural:** Atualiza os campos de uma porta LAN física (status de cabo, velocidade negociada + badge de degradação `⚠️`, duplex, RX/TX).
- **Contrato / forma correta de chamar:** `(prefix, device)`. Usa `setPill`, `text`, `formatPortSpeedMbps`, `formatBytes`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L707` (`this.updateLan('ex-lan-'+portDomId(port), dev)`) — argumentos corretos.
- **Auditoria de engenharia:** Seguro contra XSS (`textContent`), sem alocações pesadas ou listeners. Strings `'CONECTADA'`, `'SEM CABO'`, `'Full duplex'`, `'Automático'` sem `_t()` (parcialmente cobertas por `translateTree`).
- **Confronto com upstream:** Compatível com formato de `network.device status` / `lan-status` do OpenWrt 19.07–25.12.
- **Sugestão:** Aplicar `_t()` em `speedLabel` composto (`Máx`) e `duplex`. Impacto: i18n.

### `updateMwanMode()` (`src/modules/network.js:L115-L236`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza o estado visual do card Multi-WAN (botões `.ex-mode-button`, toggle `#ex-mwan-toggle`, pílula `#ex-mwan-status` e descrição `#ex-mwan-toggle-desc`) cobrindo modo AP/Satélite, Auto-WAN, Single-WAN e Multi-WAN manual (incluindo pausa automática pelo Speedify).
- **Contrato / forma correta de chamar:** `(data)` com `data.mwanConfig`, `data.networkConfig`, `data.interfaces`, `data.mwan` e `this.capabilities`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1001` (`this.updateMwanMode(data)`) — correto.
- **Auditoria de engenharia:** Sem XSS (`textContent`, `classList.toggle`, `setPill`). Trata corretamente `dev_pool1`/`dev_pool2` (`balanced_devices`), blindagem AP (`isSatelliteOrAp`), e desabilitação do toggle em Auto-WAN ou `< 2` WANs. Pequena lacuna de i18n em strings compostas sem `_t()` em L138-L234 (`'ATIVO (' + n + ' LINKS)'`, `'Operando com 1 cabo...'`, `'EM PAUSA (SPEEDIFY ATIVO)'`).
- **Confronto com upstream:** Compatível com esquema UCI `mwan3` (`default_rule_v4.use_policy`, `mwan3 status` ubus) em OpenWrt 19.07–25.12.
- **Sugestão:** Envolver as strings compostas em `_t()` com placeholders `%s`. Impacto: i18n em `en`/`es`.

### `updateHistory()` (`src/modules/network.js:L237-L263`) — Nota: B
- **O que faz e papel arquitetural:** Faz parse do CSV `/tmp/equipe-traffic-history.csv` (últimas 24h, descartando picos > 5 Gbps) e invoca `draw()` para plotar gráficos de área download/upload nos `<canvas>` `#ex-history-down` e `#ex-history-up`.
- **Contrato / forma correta de chamar:** `(raw)` (string CSV `epoch,down_bps,up_bps`). Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1001` (`this.updateHistory(data.history)`) — correto.
- **Auditoria de engenharia:** Seguro contra XSS (somente números + `textContent`). Porém `draw()` pinta texto diretamente em `<canvas>` (`'24h atrás'`, `'agora'`, `'Coletando dados…'`) sem `_t()` — como o `MutationObserver` de `translateTree` (`formatters.js:L143-L157`) só observa nós DOM, esses rótulos permanecem em português mesmo com o painel em inglês/espanhol (`L6B-P2-308`).
- **Confronto com upstream:** `CanvasRenderingContext2D` (`https://developer.mozilla.org/en-US/docs/Web/API/CanvasRenderingContext2D`).
- **Sugestão:** Usar `_t('24h atrás')`, `_t('agora')` e `_t('Coletando dados…')` dentro de `draw()`. Impacto: i18n efetivo em canvas.

### `updateHistory > draw()` (`src/modules/network.js:L240-L260`) — Nota: B
- **O que faz e papel arquitetural:** Helper interno de `updateHistory()` que renderiza um gráfico de área HiDPI (`dpr <= 2`) com grade de 3 marcas, eixo Y autoescalado (`1/2/5/10`) e marcador no último ponto.
- **Contrato / forma correta de chamar:** `(kind, color, fillColor)` onde `kind` é `'down'` ou `'up'`.
- **Chamadores reais e ordem:** `src/modules/network.js:L261` (chamado 2× para `'down'` e `'up'`).
- **Auditoria de engenharia:** Boa gestão de `devicePixelRatio` (`Math.min(window.devicePixelRatio||1, 2)`) e `setTransform(dpr,0,0,dpr,0,0)` sem acúmulo de escala. Não usa `_t()` nos textos pintados no canvas (`L6B-P2-308`). `Math.max.apply(null, values)` é seguro para ~1440 amostras/24h, mas um loop simples evita risco de `RangeError` caso um CSV malformado exceda ~65k linhas.
- **Confronto com upstream:** `CanvasRenderingContext2D` (`https://developer.mozilla.org/en-US/docs/Web/API/CanvasRenderingContext2D`).
- **Sugestão:**
  ```js
  // Antes (network.js:L251-L253)
  ctx.fillText(rows.length?new Date(rows[0].time*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}):'24h atrás',left,height);
  ctx.textAlign='right';ctx.fillText('agora',width-right,height);ctx.textAlign='left';
  if(!values.length){...ctx.fillText('Coletando dados…',...);return;}
  // Depois
  ctx.fillText(rows.length?new Date(rows[0].time*1000).toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}):_t('24h atrás'),left,height);
  ctx.textAlign='right';ctx.fillText(_t('agora'),width-right,height);ctx.textAlign='left';
  if(!values.length){...ctx.fillText(_t('Coletando dados…'),...);return;}
  ```
  Impacto: i18n funcional em gráficos 24h.

### `setMwanMode()` (`src/modules/network.js:L265-L287`) — Nota: D
- **O que faz e papel arquitetural:** Abre modal de confirmação para trocar a política Multi-WAN (`mwan <mode>`) e tenta sincronizar a política do Auto-WAN (`autowan-policy-set`), recarregando os dados em seguida.
- **Contrato / forma correta de chamar:** `(mode, label)`. Dispara RPCs `['mwan', mode]` (`equipe-dashboard-control:L294` → `network.sh:L1321`) e `['autowan-policy-set', 'balanced'|'failover']` (`network.sh:L1714`).
- **Chamadores reais e ordem:** `src/modules/render.js:L231` (`L.bind(this.setMwanMode, this, mode, label)`).
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-301`):**
  1. Em L272-L276, após `mwan <mode>` concluir, dispara `fs.exec(..., ['autowan-policy-set', 'balanced'|'failover'])` **sem `return`/encadeamento** (fire-and-forget) enquanto já chama `this.fetchData().then(this.update)` (L279).
  2. Pior: em `root/usr/lib/ark/modules/network.sh:L1724-L1735`, quando `network.autowan.enabled='1'` e há >=2 WANs, `autowan-policy-set` invoca `/usr/sbin/equipe-dashboard-control mwan "$pol"` (`balanced` ou `failover`), **sobrescrevendo e destruindo** a escolha do usuário quando `mode === 'balanced_devices'` (deleta `mwan3.dev_pool1`/`dev_pool2` em `network.sh:L1370-L1371`!) ou `mode === 'failover_wan2'` (reverte para `wan_then_wan2`)!
  3. Além disso, como `autowan-policy-set` é classificado como mutação em `formatters.js:L301`, o disparo assíncrono não encadeado adquire o mutex JS depois do fechamento do modal e gera corrida com `fetchData()`.
  4. XSS seguro: `ui.showModal('Alterar o Multi‑WAN', ...)` usa título estático e `label` dentro de `[...]`.
- **Confronto com upstream:** `LuCI.fs.exec` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js#L268-L276`), `LuCI.ui.showModal` (`ui.js:L3956-L3968`).
- **Sugestão:** Não chamar `autowan-policy-set` (que reexecuta `mwan`!) dentro de `setMwanMode` quando `mode` é `balanced_devices`/`failover_wan2`, ou encadear `return` e fazer o próprio ramo `mwan)` em `network.sh` atualizar `network.autowan.policy` sem recursão:
  ```js
  // Antes (network.js:L270-L279)
  return fs.exec('/usr/sbin/equipe-dashboard-control',['mwan',mode]).then(L.bind(function(r){
      if(r.code)throw new Error(r.stderr||'Falha ao aplicar');
      if (mode === 'balanced' || mode === 'balanced_devices') {
          fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-policy-set', 'balanced']).catch(function(){});
      } else if (mode.indexOf('failover') >= 0) {
          fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-policy-set', 'failover']).catch(function(){});
      }
      ui.hideModal();
      ui.addNotification(null,E('p',{},['Modo Multi‑WAN alterado para '+label+'.']));
      return this.fetchData().then(L.bind(this.update,this));
  },this))
  // Depois
  return fs.exec('/usr/sbin/equipe-dashboard-control',['mwan',mode]).then(L.bind(function(r){
      if(r.code)throw new Error(r.stderr||'Falha ao aplicar');
      const netCfg = values((this.currentData||{}).networkConfig);
      const isAutoWan = !!(netCfg.autowan && String(netCfg.autowan.enabled) === '1');
      const syncAuto = (!isAutoWan && (mode === 'balanced' || mode === 'failover'))
          ? fs.exec('/usr/sbin/equipe-dashboard-control', ['autowan-policy-set', mode]).catch(function(){})
          : Promise.resolve();
      return syncAuto.then(L.bind(function(){
          closeModal();
          ui.addNotification(null,E('p',{},['Modo Multi‑WAN alterado para '+label+'.']));
          return this.fetchData().then(L.bind(this.update,this));
      }, this));
  },this))
  ```
  Impacto: elimina sobrescrita silenciosa de `balanced_devices`/`failover_wan2` e corrida no mutex de mutação.

### `toggleMwan3()` (`src/modules/network.js:L288-L356`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o serviço `mwan3` (`mwan3-toggle <0|1>`), bloqueando em modo AP/Satélite ou com `< 2` WANs ativas, e oferecendo modal de instalação do pacote `mwan3` se ausente.
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM). RPCs: `['mwan3-toggle', '1'|'0']` (`network.sh:L1584`) e opcionalmente `['feature-install', 'mwan3']` (`ezsetup.sh:L2441`).
- **Chamadores reais e ordem:** `src/modules/render.js:L257` (`this.toggleMwan3(ev.currentTarget)`).
- **Auditoria de engenharia:** Exemplar: valida AP/Single-WAN antes de chamar RPC, desabilita `input` durante execução e restaura em `.finally()`, verifica `if (r.code)`, reverte `input.checked = !desired` em `.catch()`, distingue estado `'paused'` pelo Speedify e usa `closeModal` nos botões do modal. Zero XSS.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `LuCI.ui.showModal` (`ui.js:L3956`).

### `toggleMwan3 > click [Instalar Multi-WAN]` (`src/modules/network.js:L336-L348`) — Nota: A
- **O que faz e papel arquitetural:** Handler do botão positivo no modal de pacote ausente que dispara `feature-install mwan3` e inicia o polling de instalação (`this.pollFeatureInstall('mwan3', 0)`).
- **Contrato / forma correta de chamar:** Evento `click` ligado a `this` via `L.bind`. RPC: `['feature-install', 'mwan3']` (`equipe-dashboard-control:L326` → `ezsetup.sh:L2441`).
- **Chamadores reais e ordem:** `src/modules/network.js:L336` (botão no modal criado em `toggleMwan3`).
- **Auditoria de engenharia:** Desabilita o botão, trata `.catch()` reabilitando o botão e notificando erro. Ponto menor: não checa `if (r.code)` antes de fechar o modal e iniciar `pollFeatureInstall` (caso `feature-install` retorne exit 2/3 em stdout/stderr sem rejeitar a Promise do `fs.exec`, abre o modal de progresso de uma instalação que nem começou).
- **Confronto com upstream:** `fs.exec` resolve (não rejeita) quando o processo termina com exit code != 0 (`fs.js:L268-L276`, `handleRpcReply` retorna `{ code, stdout, stderr }`).
- **Sugestão:** Adicionar `if (r && r.code) throw new Error(r.stderr || 'Falha ao iniciar instalação');` antes de `closeModal()`. Impacto: evita polling órfão em erro imediato.

### `toggleIgmp()` (`src/modules/network.js:L357-L405`) — Nota: C
- **O que faz e papel arquitetural:** Alterna IGMP Snooping na bridge LAN (`lan-igmp-toggle <0|1>`) e atualiza pílulas, descrição e notificação no card LAN.
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM). RPC: `['lan-igmp-toggle', '1'|'0']` (`equipe-dashboard-control:L294` → `network.sh:L1192-L1223`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1486` (`self.toggleIgmp(ev.currentTarget)`).
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-311`):** em L372, `const isNowActive = (res.igmp_snooping === 1 || res.igmp_snooping === true || desired);` faz curto-circuito para `true` sempre que `desired === true`, ignorando `res.igmp_snooping === 0` se o backend recusar ou falhar silenciosamente em ativar. Também L369 (`if (r.code && !res.success)`) funciona, mas se `r.code !== 0` com `res.success` ausente já lança erro corretamente. XSS seguro (`textContent`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276) e `network.sh:L1222` (`{"success":true,"igmp_snooping":0|1}`).
- **Sugestão:**
  ```js
  // Antes (network.js:L372)
  const isNowActive = (res.igmp_snooping === 1 || res.igmp_snooping === true || desired);
  // Depois
  const isNowActive = (res.igmp_snooping !== undefined)
      ? (res.igmp_snooping === 1 || res.igmp_snooping === true)
      : desired;
  ```
  Impacto: garante fidelidade entre estado real do kernel/UCI e a UI.

### `isGamerSqmEnabled()` (`src/modules/network.js:L406-L415`) — Nota: D
- **O que faz e papel arquitetural:** Determina se o Modo Gamer SQM está efetivamente ativo, verificando modo AP, flags `user_disabled`/`user_removed` em `equipe_dashboard.sqm` e filas habilitadas em `sqm`.
- **Contrato / forma correta de chamar:** `(data)` opcional (fallback `this.currentData`). Sem RPC.
- **Chamadores reais e ordem:** `src/modules/network.js:L421,L500,L524`, `src/modules/lifecycle.js:L908`, `src/modules/render.js:L117,L127`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-302`):** L409-L410 lê `const ed = d.equipeDashboardConfig || {}; if (ed.sqm && (ed.sqm.user_disabled === '1' || ed.sqm.user_removed === '1')) return false;`. Porém `d.equipeDashboardConfig` é o retorno bruto de `callUciGet('equipe_dashboard')` (`lifecycle.js:L289`), que tem o formato `{ values: { main: {...}, sqm: {...} } }` (compare `devices.js:L40` e `helpers.js:L277` que usam `values(d.equipeDashboardConfig)`). Assim `ed.sqm` é **sempre `undefined`**, tornando morta a proteção contra drift `user_disabled`/`user_removed` (AL-ARK-021)!
- **Confronto com upstream:** `LuCI.rpc` (`https://openwrt.github.io/luci/jsapi/luci/rpc`): `ubus call uci get '{"config":"equipe_dashboard"}'` retorna `{ "values": { "<section>": { ... } } }` (`src/core/rpc.js:L16`, `src/core/helpers.js:L8`).
- **Sugestão:**
  ```js
  // Antes (network.js:L409)
  const ed = d.equipeDashboardConfig || {};
  // Depois
  const ed = values(d.equipeDashboardConfig);
  ```
  Impacto: restaura o respeito real a `user_disabled`/`user_removed` no SQM.

### `syncGamerSqmUi()` (`src/modules/network.js:L416-L476`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza botão hero `#ex-hero-gamer-sqm-btn`, chip superior `#ex-gamer-sqm-top`, badge `#ex-qos-gamer-badge` e espelhos `capabilities.features.sqm` com o estado de `isGamerSqmEnabled()`.
- **Contrato / forma correta de chamar:** `(data)` opcional. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L915`, `src/modules/network.js:L501,L521`.
- **Auditoria de engenharia:** DOM seguro (`textContent`, `classList.toggle`, `setAttribute`). Depende de `isGamerSqmEnabled(d)`, portanto propaga o bug `L6B-P0-302` para `this.capabilities.features.sqm.user_disabled` e `window._arkCapabilities.features.sqm.user_disabled` (L424, L428). Ocupação de DOM eficiente (sem rebuild de nós).
- **Confronto com upstream:** `LuCI.dom` / Web DOM `CSSStyleDeclaration.setProperty`.
- **Sugestão:** Corrigir `isGamerSqmEnabled()` (`L6B-P0-302`); adicionalmente envolver `'MESTRE GERENCIA'` (L474) em `_t()`. Impacto: elimina sobrescrita incorreta de `user_disabled` em memória.

### `_executeGamerSqmToggle()` (`src/modules/network.js:L477-L531`) — Nota: S
- **O que faz e papel arquitetural:** Executa a mutação real `sqm-toggle <0|1>`, bloqueia reentrância via `this._sqmToggleBusy`, chama `triggerImmediateRefresh()` para confirmar estado real pós-mutação no roteador e notifica divergência se `actual !== desired`.
- **Contrato / forma correta de chamar:** `(desired)` boolean. RPC: `['sqm-toggle', '1'|'0']` (`equipe-dashboard-control:L290` → `sqm.sh:L2042-L2130`).
- **Chamadores reais e ordem:** `src/modules/network.js:L555,L589`.
- **Auditoria de engenharia:** Exemplar: previne duplo clique (`_sqmToggleBusy`), checa `if (res.code)`, confirma estado efetivo via refresh (zero falso positivo!), trata desconexão esperada (`reloadAfterExpectedDisconnect`) e restaura controles em `.catch()`.
- **Confronto com upstream:** Contrato 1:1 com `sqm.sh:L2042` (`sqm-toggle 0|1`) e `LuCI.fs.exec` (`fs.js:L268`).

### `setGamerSqmState()` (`src/modules/network.js:L532-L615`) — Nota: B
- **O que faz e papel arquitetural:** Ponto único de controle do SQM: bloqueia em AP/Satélite, delega direto em hardware normal ou desligamento, e exibe modal de aviso com trava de 3 segundos em hardware econômico/MIPS single-core ao ligar.
- **Contrato / forma correta de chamar:** `(desired)` boolean; retorna `Promise<boolean>`.
- **Chamadores reais e ordem:** `src/modules/network.js:L619`, `src/modules/render.js:L128`, `src/modules/system.js:L3594`.
- **Auditoria de engenharia:** Usa `closeModal()` e `clearSqmTimer()` nos botões Cancelar/Confirmar. Ponto menor (`L6B-P2-309`): o `setInterval` de 100ms (L574) não checa `document.body.contains(confirmBtn)` — se o modal for fechado via clique no backdrop ou substituído por outro `showModal()`, continua rodando por até 3s antes de se auto-encerrar (vazamento limitado a 3s). XSS seguro (`cpuModel` em array `[...]`).
- **Confronto com upstream:** `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`), `LuCI.ui.showModal` (`ui.js:L3956`).
- **Sugestão:** Adicionar `if (!document.body.contains(confirmBtn)) { clearSqmTimer(); return; }` no início do callback de L574. Impacto: limpeza imediata do timer ao fechar modal fora dos botões.

### `setGamerSqmState > clearSqmTimer()` (`src/modules/network.js:L561-L566`) — Nota: S
- **O que faz e papel arquitetural:** Limpa de forma idempotente o `timer` da contagem regressiva de 3s do modal de hardware econômico.
- **Contrato / forma correta de chamar:** `clearSqmTimer()` sem parâmetros, fecha sobre `let timer`.
- **Chamadores reais e ordem:** `src/modules/network.js:L580,L587,L608`.
- **Auditoria de engenharia:** Idempotente (`if (timer) { window.clearInterval(timer); timer = null; }`).
- **Confronto com upstream:** `Window.clearInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).

### `setGamerSqmState > click [Cancelar]` (`src/modules/network.js:L608`) — Nota: S
- **O que faz e papel arquitetural:** Cancela o modal de aviso de CPU econômica, limpando o timer e fechando o modal.
- **Contrato / forma correta de chamar:** Handler `click` em botão Cancelar.
- **Chamadores reais e ordem:** `src/modules/network.js:L608`.
- **Auditoria de engenharia:** Chama `clearSqmTimer(); closeModal();` corretamente, restaurando `modal-open` e scroll.
- **Confronto com upstream:** `LuCI.ui.cancelModal` (`ui.js:L3989`) aciona este botão quando `Escape` é pressionado (`.right > button`).

### `toggleSqm()` (`src/modules/network.js:L616-L620`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper do checkbox `#ex-qos-toggle` que reverte temporariamente o estado visual até confirmação real por `setGamerSqmState(desired)`.
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM).
- **Chamadores reais e ordem:** `src/modules/render.js:L1021` (`self.toggleSqm(ev.currentTarget)`).
- **Auditoria de engenharia:** Evita estado visual falso caso o usuário cancele o modal de hardware econômico ou o RPC falhe.
- **Confronto com upstream:** N/A (wrapper interno de UI).

### `selectSqmEngine()` (`src/modules/network.js:L621-L688`) — Nota: B
- **O que faz e papel arquitetural:** Troca o motor de QoS (`cake` vs `hfsc_fq_codel`) via RPC `sqm-engine-select`, atualiza estilos dos dois cards-botões, pílula ativa e dispara `triggerImmediateRefresh`.
- **Contrato / forma correta de chamar:** `(engine)` (`'cake'|'hfsc_fq_codel'`). RPC: `['sqm-engine-select', targetEngine]` (`equipe-dashboard-control:L290` → `sqm.sh:L2131-L2135`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1115,L1141`.
- **Auditoria de engenharia:** Valida modo AP, usa trava `data-busy="1"` contra cliques concorrentes, verifica `if (res.code)`, sanitiza `targetEngine` por whitelist. Bug menor (`L6B-P2-306`): em L632 altera `pillEl.textContent = '⏳ Aplicando motor de QoS…'`, mas em `.catch()` (L683-L687) **nunca restaura** o texto anterior de `pillEl`, deixando o rótulo travado em "Aplicando…" após erro!
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`) e `Promise.prototype.catch` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/catch`); contrato exato com `sqm.sh:L2131` (`cake|hfsc_fq_codel`).
- **Sugestão:**
  ```js
  // Antes (src/modules/network.js:L632,L683-L687)
  if (pillEl) pillEl.textContent = '⏳ Aplicando motor de QoS…';
  ...
  }).catch(function(err) {
      ui.addNotification(null, E('p', {}, [err.message]), 'danger');
  });

  // Depois
  const prevPillText = pillEl ? pillEl.textContent : '';
  if (pillEl) pillEl.textContent = _t('⏳ Aplicando motor de QoS…');
  ...
  }).catch(function(err) {
      if (pillEl) pillEl.textContent = prevPillText;
      ui.addNotification(null, E('p', {}, [err.message]), 'danger');
  });
  ```
  Impacto: evita texto travado em "Aplicando…" após erro.

### `toggleWaveformAplus()` (`src/modules/network.js:L689-L722`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o Modo A+ Waveform (`sqm-waveform-aplus <0|1>`), atualiza rótulo `#ex-qos-waveform-aplus-state` e aciona `triggerImmediateRefresh`.
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM). RPC: `['sqm-waveform-aplus', '1'|'0']` (`sqm.sh:L2158-L2229`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1032`.
- **Auditoria de engenharia:** Bloqueia em AP, desabilita controle durante execução, checa `if (res.code)`, reverte checkbox e texto em `.catch()`. Zero XSS.
- **Confronto com upstream:** Contrato exato com `sqm.sh:L2158` (`0|1`).

### `toggleGamingPorts()` (`src/modules/network.js:L723-L758`) — Nota: S
- **O que faz e papel arquitetural:** Alterna priorização de portas de jogos / NAT aberto (`sqm-gaming-ports <0|1>`) e atualiza rótulo considerando se o SQM está ligado ou em standby.
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM). RPC: `['sqm-gaming-ports', '1'|'0']` (`sqm.sh:L2230-L2253`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1034`.
- **Auditoria de engenharia:** Bloqueia em AP, desabilita `input`, checa `if (res.code)`, faz rollback completo em `.catch()`. Zero XSS.
- **Confronto com upstream:** Contrato exato com `sqm.sh:L2230` (`0|1`).

### `togglePacketSteering()` (`src/modules/network.js:L759-L792`) — Nota: S
- **O que faz e papel arquitetural:** Alterna Packet Steering Multi-Core (`sqm-packet-steering <0|1>`, `network.globals.packet_steering`).
- **Contrato / forma correta de chamar:** `(input)` (checkbox DOM). RPC: `['sqm-packet-steering', '1'|'0']` (`sqm.sh:L2254-L2276`).
- **Chamadores reais e ordem:** `src/modules/render.js:L1036`.
- **Auditoria de engenharia:** Bloqueia em AP, desabilita controle, valida `res.code`, reverte estado em `.catch()`. Zero XSS.
- **Confronto com upstream:** Contrato exato com `sqm.sh:L2254` (`0|1`).

### `_buildMarginControlBar()` (`src/modules/network.js:L793-L915`) — Nota: S
- **O que faz e papel arquitetural:** Constrói o componente reutilizável de folga anti-bufferbloat (chips `0%/-5%/-10%/-15%`, botão `Ajuste Manual`, stepper `−/+` 0–50% e dica dinâmica).
- **Contrato / forma correta de chamar:** `(initialParsed, onChange)` → `{ el, getMode, isManual, getPct, setManual, setPct, setDisabled }`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/network.js:L1021` (em `editSqmLimits`) e `src/modules/network.js:L1891` (em `editWan`).
- **Auditoria de engenharia:** Limpo, bem encapsulado, usa `_t()`, `aria-label` nos steppers, limites `Math.max(0, Math.min(50, ...))` e `textContent`. Listeners ficam restritos aos botões internos do modal (coletados por GC ao desmontar).
- **Confronto com upstream:** Valores `'custom'` e `'pct_0'..'pct_50'` batem exatamente com `network.sh:L632` e `sqm.sh:L2345`.

### `_buildMarginControlBar > styleChip()` (`src/modules/network.js:L834-L844`) — Nota: S
- **O que faz e papel arquitetural:** Aplica cores de destaque ativo/inativo a um botão de chip de margem.
- **Contrato / forma correta de chamar:** `(btn, active, isMan)`.
- **Chamadores reais e ordem:** `src/modules/network.js:L848,L851`.
- **Auditoria de engenharia:** Apenas manipula `btn.style.*` sem side effects.
- **Confronto com upstream:** Web DOM `HTMLElement.style`.

### `_buildMarginControlBar > renderState()` (`src/modules/network.js:L846-L865`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza aparência, estado `disabled`, badge de porcentagem e texto de dica do controle de margem, opcionalmente disparando `onChange()`.
- **Contrato / forma correta de chamar:** `(notify)` boolean.
- **Chamadores reais e ordem:** `src/modules/network.js:L875,L882,L887,L892,L905,L911,L912,L913`.
- **Auditoria de engenharia:** Usa `_t()` e `.textContent`, desabilita `minusBtn`/`plusBtn` nos limites `0` e `50`.
- **Confronto com upstream:** N/A (helper de UI).

### `_buildMarginControlBar > click [preset chip]` (`src/modules/network.js:L872-L876`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona um preset de desconto (`0`, `5`, `10`, `15`), sai do modo manual e invoca `renderState(true)`.
- **Contrato / forma correta de chamar:** Handler `click` de cada preset.
- **Chamadores reais e ordem:** `src/modules/network.js:L872`.
- **Auditoria de engenharia:** Simples e seguro.
- **Confronto com upstream:** `LuCI.dom.attr` registra função `click` via `addEventListener` (`luci.js:L1433`).

### `_buildMarginControlBar > getMode()` (`src/modules/network.js:L908`) — Nota: S
- **O que faz e papel arquitetural:** Retorna string de contrato UCI (`'custom'` ou `'pct_<N>'`).
- **Contrato / forma correta de chamar:** `marginCtrl.getMode()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1002,L1686,L2388`.
- **Auditoria de engenharia:** Saída sempre válida (`custom` ou `pct_0..pct_50`).
- **Confronto com upstream:** Compatível com `network.sh:L632` e `sqm.sh:L2345`.

### `_buildMarginControlBar > isManual()` (`src/modules/network.js:L909`) — Nota: S
- **O que faz e papel arquitetural:** Informa se o controle está em modo manual.
- **Contrato / forma correta de chamar:** `marginCtrl.isManual()` → boolean.
- **Chamadores reais e ordem:** `src/modules/network.js:L999`.
- **Auditoria de engenharia:** Leitura pura de estado.
- **Confronto com upstream:** N/A.

### `_buildMarginControlBar > getPct()` (`src/modules/network.js:L910`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o percentual inteiro atual de folga (`0..50`).
- **Contrato / forma correta de chamar:** `marginCtrl.getPct()` → number.
- **Chamadores reais e ordem:** API pública do widget `_buildMarginControlBar` (sem chamador externo atual).
- **Auditoria de engenharia:** Leitura pura.
- **Confronto com upstream:** N/A.

### `_buildMarginControlBar > setManual()` (`src/modules/network.js:L911`) — Nota: S
- **O que faz e papel arquitetural:** Alterna programaticamente para modo manual e notifica `onChange`.
- **Contrato / forma correta de chamar:** `marginCtrl.setManual()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1257` (botão "Limitar somente Upload" em MIPS).
- **Auditoria de engenharia:** Atualiza estado e re-renderiza com `notify=true`.
- **Confronto com upstream:** N/A.

### `_buildMarginControlBar > setPct()` (`src/modules/network.js:L912`) — Nota: S
- **O que faz e papel arquitetural:** Define um percentual específico (limitado entre 0 e 50), sai do modo manual e dispara `onChange`.
- **Contrato / forma correta de chamar:** `marginCtrl.setPct(n)`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1291` (aplicar resultado Fast.com com `-10%`).
- **Auditoria de engenharia:** Faz clamp seguro `[0, 50]` contra `NaN`/negativos.
- **Confronto com upstream:** N/A.

### `_buildMarginControlBar > setDisabled()` (`src/modules/network.js:L913`) — Nota: S
- **O que faz e papel arquitetural:** Habilita ou desabilita todos os controles da barra de margem sem disparar `onChange`.
- **Contrato / forma correta de chamar:** `marginCtrl.setDisabled(dis)`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2238` (quando porta WAN muda para LAN/all_lan).
- **Auditoria de engenharia:** Coerção booleana `!!dis` e `renderState(false)` (sem efeito colateral).
- **Confronto com upstream:** N/A.

### `editSqmLimits()` (`src/modules/network.js:L916-L1729`) — Nota: C
- **O que faz e papel arquitetural:** Abre o modal completo de configuração SQM/CAKE/HFSC: consulta `system-hardware-sqm-audit`, monta editores por WAN (plano, margem, overhead, flags CAKE, modo A+ Waveform, Gaming Ports, Packet Steering, CAKE Ingress, rede de visitantes) e envia `sqm-save-v2` (handler inline em L1649-L1727).
- **Contrato / forma correta de chamar:** `(presetDown, presetUp, targetWan)`. RPCs: `['system-hardware-sqm-audit']` (`sqm.sh:L2706`) e `['sqm-save-v2', 'waveform_aplus=...', 'sqm_engine=...', 'cake_ingress_mode=...', 'gaming_ports=...', 'packet_steering=...', 'plan=...', 'wan=...', 'guest_download=...', 'guest_upload=...']` (`sqm.sh:L2277-L2345` — todos os pares chave=valor conferidos 1:1).
- **Chamadores reais e ordem:** `src/modules/render.js:L1404` (`L.bind(self.editSqmLimits, self)`), `src/modules/speedtest.js:L135` (`this.editSqmLimits(lastDown, lastUp, targetWan)`).
- **Auditoria de engenharia:**
  1. **Achado P0 (`L6B-P0-303`):** em L1070, `curEqdisc.indexOf('ack-filter') !== -1` casa a substring `'ack-filter'` dentro de `'no-ack-filter'` (padrão de L1042 e L1670)! Com Waveform A+ desligado, `chkAck` abre marcado mesmo quando `no-ack-filter` está ativo no UCI e, ao salvar (L1670), envia `ack-filter`, degradando upload em fibra simétrica.
  2. **Achado P1 (`L6B-P1-312`):** L937 `fs.exec(..., ['system-hardware-sqm-audit']).then(...)` não tem `.catch()` — falha de rede/timeout resulta em `UnhandledPromiseRejection` silenciosa.
  3. **Achado P2 (`L6B-P2-309`):** no handler inline de salvar (L1708, L1714), usa `btn.innerHTML = '<span class="ex-spinner-inline"></span> ' + _t('Salvando SQM…')` e `btn.innerHTML = '✓ ' + _t('SQM Salvo!')`; preferir `btn.replaceChildren(E(...))` e `btn.textContent`.
  4. **Achado P2 (`L6B-P2-307`):** `modalBtnCake` (L1303) e `modalBtnHfsc` (L1326) usam `div[role="button"][tabindex="0"]` sem listener `keydown` para `Enter`/`Space`.
  5. Positivo: handler inline de L1633 (`openFastCom`) e L1649 (`sqm-save-v2`) checam `if (r.code)`, validam `mbpsToKbps`, usam `rel="noopener noreferrer"` nos links externos (L1199, L1634, L1635) e `reloadAfterExpectedDisconnect` em `.catch()`.
- **Confronto com upstream:** `tc-cake(8)` (`ack-filter` vs `no-ack-filter` — RFC 8290 / OpenWrt `sqm-scripts`), `LuCI.ui.showModal` (`ui.js:L3956`), WAI-ARIA Button (`https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`).
- **Sugestão:**
  ```js
  // Antes (network.js:L1070)
  const chkAck = E('input', { type: 'checkbox', checked: curEqdisc.indexOf('ack-filter') !== -1 ? '' : null });
  // Depois
  const hasAckFilter = /(?:^|\s)ack-filter(?:\s|$)/.test(curEqdisc);
  const chkAck = E('input', { type: 'checkbox', checked: hasAckFilter ? '' : null });
  ```
  Adicionar `.catch(function(e){ ui.addNotification(null, E('p', {}, [e.message || String(e)]), 'danger'); })` no final de L1728 e trocar `btn.innerHTML` em L1708/L1714 por `replaceChildren`/`textContent`. Impacto: evita ativação acidental de `ack-filter` em fibra e elimina rejeição não tratada.

### `editSqmLimits > field()` (`src/modules/network.js:L942`) — Nota: S
- **O que faz e papel arquitetural:** Helper factory que cria um input numérico de taxa em Mbps e seu `<label>` estilizado.
- **Contrato / forma correta de chamar:** `(label, value, hint)` → `{ node, row }`.
- **Chamadores reais e ordem:** `src/modules/network.js:L971,L1229`.
- **Auditoria de engenharia:** Usa `E()` com filhos em array (`createTextNode`), `min=0`, `max=100000`, `step='0.1'`.
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).

### `editSqmLimits > updateCakeIngressHint() [placeholder]` (`src/modules/network.js:L966`) — Nota: S
- **O que faz e papel arquitetural:** Stub no-op inicial para evitar `ReferenceError` antes da atribuição real em L1427 quando `syncEffectiveRates()` roda durante a construção de `editors`.
- **Contrato / forma correta de chamar:** `updateCakeIngressHint()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1018,L1024,L1025`.
- **Auditoria de engenharia:** Padrão seguro de inicialização antes do fechamento de closure.
- **Confronto com upstream:** N/A.

### `editSqmLimits > syncEffectiveRates()` (`src/modules/network.js:L998-L1019`) — Nota: S
- **O que faz e papel arquitetural:** Alterna visibilidade da grade manual e recalcula automaticamente os inputs de Download/Upload efetivos a partir do plano contratado e do desconto de `marginCtrl`.
- **Contrato / forma correta de chamar:** `syncEffectiveRates()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1021,L1022,L1023,L1025,L1653`.
- **Auditoria de engenharia:** Trata campos vazios como `'0'` (ilimitado) e dispara `updateCakeIngressHint()`. Sem side effects fora do modal.
- **Confronto com upstream:** Compatível com semântica `0 = unshaped` de `sqm-scripts`.

### `editSqmLimits > applyAplusLock()` (`src/modules/network.js:L1113-L1129`) — Nota: S
- **O que faz e papel arquitetural:** Quando o Modo A+ Waveform está ativo, sobrescreve e trava `overheadSelect` e os 5 checkboxes CAKE com o perfil calibrado da WAN (`optimalOverheadVal`, `nat`, `dual-srchost/dsthost`, `no-ack-filter`, `wash`, `diffserv4`).
- **Contrato / forma correta de chamar:** `(locked)` boolean.
- **Chamadores reais e ordem:** `src/modules/network.js:L1130,L1180`.
- **Auditoria de engenharia:** Nota importante: quando `locked === true`, `chkAck.checked = false` mascara o bug `L6B-P0-303`, mas quando `locked === false` (Modo A+ desativado), o bug de L1070 se manifesta integralmente.
- **Confronto com upstream:** N/A.

### `editSqmLimits > change [modalWaveformInput]` (`src/modules/network.js:L1176-L1181`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o texto de status do Modo A+ no modal e aplica/libera o bloqueio em todos os `editors`.
- **Contrato / forma correta de chamar:** Handler `change` de `modalWaveformInput`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1176`.
- **Auditoria de engenharia:** Seguro e síncrono.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1433`).

### `editSqmLimits > click [Otimizar: Limitar somente Upload (MIPS)]` (`src/modules/network.js:L1255-L1261`) — Nota: S
- **O que faz e papel arquitetural:** Atalho para roteadores MIPS single-core que alterna todas as WANs do modal para modo manual e define download=0 (moldar somente upload).
- **Contrato / forma correta de chamar:** Handler `click` em `mipsNotice`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1255`.
- **Auditoria de engenharia:** Chama `ed.marginCtrl.setManual()` antes de zerar `ed.download.node.value` e exibe notificação informativa com `_t()`.
- **Confronto com upstream:** Alinhado à recomendação OpenWrt SQM para CPUs fracas (shaping egress-only).

### `editSqmLimits > click [Aplicar nos Limites (Fast.com)]` (`src/modules/network.js:L1286-L1295`) — Nota: S
- **O que faz e papel arquitetural:** Preenche `planDlInput`/`planUlInput` com o resultado do speedtest (`presetDown`/`presetUp`), define margem `-10%` e atualiza o aviso de corte de CPU.
- **Contrato / forma correta de chamar:** Handler `click` no `speedtestBanner`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1286`.
- **Auditoria de engenharia:** Filtra corretamente por `targetWan` se informado e arredonda para 1 casa decimal (`Math.round(x * 10) / 10`).
- **Confronto com upstream:** N/A.

### `editSqmLimits > click [modalBtnCake]` (`src/modules/network.js:L1307-L1310`) — Nota: B
- **O que faz e papel arquitetural:** Seleciona o motor `'cake'` no modal e atualiza o estilo visual dos dois seletores.
- **Contrato / forma correta de chamar:** Handler `click` em `div[role="button"][tabindex="0"]`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1307`.
- **Auditoria de engenharia:** Funciona via mouse/toque, mas o elemento pai `E('div', { role: 'button', tabindex: '0' })` não possui handler `keydown` para `Enter`/`Space` (`L6B-P2-307`).
- **Confronto com upstream:** WAI-ARIA Button Role (`https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`).
- **Sugestão:** Trocar `E('div', { role: 'button', tabindex: '0', ... })` por `E('button', { type: 'button', ... })` ou adicionar handler `keydown` para `Enter`/`' '`. Impacto: acessibilidade por teclado.

### `editSqmLimits > click [modalBtnHfsc]` (`src/modules/network.js:L1330-L1333`) — Nota: B
- **O que faz e papel arquitetural:** Seleciona o motor `'hfsc_fq_codel'` no modal e atualiza o estilo visual e oculta o banner de Ingress do CAKE.
- **Contrato / forma correta de chamar:** Handler `click` em `div[role="button"][tabindex="0"]`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1330`.
- **Auditoria de engenharia:** Mesma lacuna de teclado de `modalBtnCake` (`L6B-P2-307`).
- **Confronto com upstream:** WAI-ARIA Button Role (`https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`).
- **Sugestão:** Usar `<button type="button">` ou adicionar `keydown` para `Enter`/`' '`. Impacto: acessibilidade por teclado.

### `editSqmLimits > updateModalEngineButtons()` (`src/modules/network.js:L1350-L1376`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza os estilos e textos dos cartões CAKE/HFSC, do badge de motor selecionado e a visibilidade de `cakeIngressModeBanner`.
- **Contrato / forma correta de chamar:** `updateModalEngineButtons()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1309,L1332,L1377`.
- **Auditoria de engenharia:** Seguro (`textContent` + `style`), checa `if (cakeIngressModeBanner)` antes da inicialização.
- **Confronto com upstream:** N/A.

### `editSqmLimits > change [modalCakeIngressSelect]` (`src/modules/network.js:L1417`) — Nota: S
- **O que faz e papel arquitetural:** Recalcula a dica de modo de download CAKE (`auto`/`turbo`/`full`) quando o usuário altera o `<select>`.
- **Contrato / forma correta de chamar:** Handler `change`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1417`.
- **Auditoria de engenharia:** Delega diretamente a `updateCakeIngressHint()`.
- **Confronto com upstream:** `LuCI.dom.attr` (`luci.js:L1433`).

### `editSqmLimits > updateCakeIngressHint()` (`src/modules/network.js:L1427-L1462`) — Nota: A
- **O que faz e papel arquitetural:** Avalia o maior limite de download entre as WANs editadas contra `cakeCutoffMbps` e renderiza explicação dinâmica no banner de Ingress CAKE.
- **Contrato / forma correta de chamar:** `updateCakeIngressHint()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1018,L1024,L1293,L1417,L1463`.
- **Auditoria de engenharia:** Usa `cakeIngressHintText.innerHTML = ''` apenas para limpar antes de `appendChild(E(...))` (sem XSS; `replaceChildren()` é mais idiomático). Usa `_t()` em todas as frases.
- **Confronto com upstream:** `Element.innerHTML` (`https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`).
- **Sugestão:** Substituir `cakeIngressHintText.innerHTML = ''` por `cakeIngressHintText.replaceChildren(...)`. Impacto: higiene DOM.

### `editSqmLimits > change [modalGamingPortsInput]` (`src/modules/network.js:L1484-L1488`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o rótulo e cor do switch "Portas de Jogos & NAT Aberto" dentro do modal SQM.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1484`.
- **Auditoria de engenharia:** Síncrono e seguro (`textContent`).
- **Confronto com upstream:** N/A.

### `editSqmLimits > change [modalPacketSteeringInput]` (`src/modules/network.js:L1521-L1525`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o rótulo e cor do switch "Packet Steering Multi-Core" dentro do modal SQM.
- **Contrato / forma correta de chamar:** Handler `change(ev)`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1521`.
- **Auditoria de engenharia:** Síncrono e seguro (`textContent`).
- **Confronto com upstream:** N/A.

### `editWan()` (`src/modules/network.js:L1730-L2462`) — Nota: C
- **O que faz e papel arquitetural:** Carrega perfis PPPoE salvos (`pppoe-profiles-list`) e abre o modal completo de edição/conversão de WAN (papel `wan`/`lan`/`all_lan`, porta física / swap atômico WAN1↔LAN, protocolo DHCP/PPPoE/Static, VLAN 802.1Q, métrica, IPv6/DHCPv6-PD, DNS, MAC clone, IP da ONU, plano contratado e margem SQM), salvando via `wan-save`.
- **Contrato / forma correta de chamar:** `(which, preferredDevice)`. RPCs: `['pppoe-profiles-list']` (`network.sh:L2529`), `['pppoe-profile-delete', id]` (`network.sh:L2615`), `['pppoe-profile-save', ...]` (`network.sh:L2544`), `['wan-save', 'iface=...', ...]` (`network.sh:L524-L638` — todos os 19 campos conferidos 1:1).
- **Chamadores reais e ordem:** `src/modules/render.js:L321,L403,L409,L413` e `src/modules/network.js:L2449`.
- **Auditoria de engenharia:**
  1. **Achado P1 (`L6B-P1-312`):** L1731 `fs.exec(..., ['pppoe-profiles-list']).then(...)` não tem `.catch()`, causando rejeição não tratada se o RPC falhar ao abrir o modal.
  2. **Achado P1 (`L6B-P1-303`):** no handler inline de confirmar (L2315 `click: L.bind(function(){`), o parâmetro `ev` não é recebido e em L2458 chama `return doApply();` sem passar `ev` — no salvamento normal (sem conversão de porta), o botão "Confirmar alteração" **nunca fica `disabled`** nem exibe `'Salvando internet…'`.
  3. **Achado P1 (`L6B-P1-308`):** `ui.showModal(modalTitle, ...)` (L2312) e `ui.showModal(_t('⚠️ Confirmar Alteração da Porta ') + selectedPortLabel, ...)` (L2409) passam string concatenada crua para `title` (`h4.innerHTML` em `ui.js:L3962`). Passar `[modalTitle]` garante `createTextNode`.
  4. **Achado P0 (`L6B-P0-309`) & P1 (`L6B-P1-307`):** ver ficha de `deleteProfileBtn` (L1960).
  5. Positivo: confirma explicitamente conversão de porta LAN→WAN / swap de WAN1 com modal de alerta anti-lockout (L2405-L2456), valida conflito de métrica e MAC duplicado entre WANs, valida VLAN 1–4094 e usa `checkControlResult` em `wan-save`.
  6. Handlers inline de 1 linha verificados: L1881 (`macClear`: limpa `macaddr.value = ''`, seguro), L2315 (ver item 2), L2448 (`Voltar e revisar`: reabre `this.editWan(which, preferredDevice)`, seguro).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956-L3968`), `LuCI.dom.append` (`luci.js:L1315-L1333`), `network.sh:L524-L638`.
- **Sugestão:** Receber `ev` em L2315 e passar `return doApply(ev);` em L2458; envolver títulos de `ui.showModal` em array `[...]`; adicionar `.catch()` em L2461. Impacto: bloqueia clique duplo em `wan-save`, endurece títulos de modal e trata erro de carregamento.

### `editWan > makeSelect()` (`src/modules/network.js:L1740`) — Nota: S
- **O que faz e papel arquitetural:** Cria um `<select>` com lista de tuplas `[valor, rotulo, desabilitado]` e seleciona o valor inicial.
- **Contrato / forma correta de chamar:** `(value, items)` → `HTMLSelectElement`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1840,L1841,L1843`.
- **Auditoria de engenharia:** Seguro (`E('option', ..., [i[1]])` -> `createTextNode`).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).

### `editWan > addPhysCandidate()` (`src/modules/network.js:L1798-L1803`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza e deduplica nomes de portas físicas candidatas para assumir WAN1 (removendo sufixo `@...` e `.VLAN`, ignorando `br-lan` e `eth0.2`).
- **Contrato / forma correta de chamar:** `(p)` string de dispositivo.
- **Chamadores reais e ordem:** `src/modules/network.js:L1804-L1808`.
- **Auditoria de engenharia:** Puro, sem regex catastrófica e sem duplicatas.
- **Confronto com upstream:** Convenção de interfaces DSA/swconfig do OpenWrt (`eth0.2`, `lan1@eth0`).

### `editWan > click [passToggleBtn]` (`src/modules/network.js:L1849-L1853`) — Nota: S
- **O que faz e papel arquitetural:** Alterna o campo de senha PPPoE entre `type="password"` e `type="text"`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1849`.
- **Auditoria de engenharia:** Seguro, escopo local ao modal.
- **Confronto com upstream:** HTML `<input type="password">`.

### `editWan > updateDelegateState()` (`src/modules/network.js:L1930-L1947`) — Nota: S
- **O que faz e papel arquitetural:** Controla a exclusividade de DHCPv6-PD (`delegate`) entre WANs e desabilita a delegação quando IPv6 da WAN está desligado ou já delegado por outra WAN.
- **Contrato / forma correta de chamar:** `updateDelegateState()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1948,L1949,L2240`.
- **Auditoria de engenharia:** Correto, usa `_t()` e `.textContent`.
- **Confronto com upstream:** OpenWrt `netifd` / `odhcpd` opção `network.<wan>.delegate`.

### `editWan > click [deleteProfileBtn]` (`src/modules/network.js:L1960-L1977`) — Nota: D
- **O que faz e papel arquitetural:** Exclui o perfil PPPoE salvo selecionado no `<select>` via RPC `pppoe-profile-delete`.
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['pppoe-profile-delete', found.id]` (`equipe-dashboard-control:L294` → `network.sh:L2615-L2634`).
- **Chamadores reais e ordem:** `src/modules/network.js:L1960`.
- **Auditoria de engenharia:**
  1. **Achado P0 (`L6B-P0-309`):** não verifica `if (r.code)` em L1966-L1971! Se o backend retornar exit 2/3 (ex.: perfil inválido ou lock ocupado) com stdout vazio, `JSON.parse('{}')` produz `savedProfiles = []`, **apagando visualmente toda a lista local de perfis** e exibindo notificação verde `'Perfil PPPoE excluído.'`! Além disso, em `.catch()` o botão continua `disabled` sem reabilitar caso o perfil ainda esteja selecionado.
  2. **Achado P1 (`L6B-P1-307`):** exclui credenciais PPPoE salvas em 1 clique sem confirmação (um toque acidental ao lado de "Salvar perfil" apaga o perfil).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276) resolve com `{ code: 2|3 }` em erro de exit code; `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`); `network.sh:L2617-L2618` sai com `exit 2`/`exit 3`.
- **Sugestão:**
  ```js
  // Antes (network.js:L1966-L1971)
  fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-profile-delete', found.id]).then(function(r){
      let data = {}; try { data = JSON.parse(r.stdout || '{}'); } catch(e) {}
      savedProfiles = data.profiles || [];
  // Depois (após confirmação inline de 2 cliques ou modal)
  fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-profile-delete', found.id]).then(function(r){
      if (r.code) throw new Error(r.stderr || 'Falha ao excluir perfil PPPoE');
      let data = {}; try { data = JSON.parse(r.stdout || '{}'); } catch(e) {}
      savedProfiles = Array.isArray(data.profiles) ? data.profiles : savedProfiles;
  ```
  E restaurar `deleteProfileBtn.disabled = !pppoeProfileSelect.value;` no `.finally()`. Impacto: elimina falso positivo e perda de lista em erro + previne exclusão acidental.

### `editWan > renderProfileOptions()` (`src/modules/network.js:L1980-L1995`) — Nota: S
- **O que faz e papel arquitetural:** Reconstrói as `<option>` do `<select>` de perfis PPPoE salvos usando `replaceChildren` e sincroniza o estado do botão excluir.
- **Contrato / forma correta de chamar:** `(selectIdToPick)` string opcional.
- **Chamadores reais e ordem:** `src/modules/network.js:L1969,L1996,L2094`.
- **Auditoria de engenharia:** Seguro (`replaceChildren` + `E('option', ..., [optLabel])` -> `createTextNode`).
- **Confronto com upstream:** `Element.replaceChildren` / `LuCI.dom.create`.

### `editWan > click [saveConfirmBtn]` (`src/modules/network.js:L2027`) — Nota: S
- **O que faz e papel arquitetural:** Aciona `doSaveProfile()` ao clicar em "Confirmar" no prompt inline de salvar perfil PPPoE.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2027`.
- **Auditoria de engenharia:** Delega corretamente.
- **Confronto com upstream:** N/A.

### `editWan > click [saveCancelBtn]` (`src/modules/network.js:L2034-L2037`) — Nota: S
- **O que faz e papel arquitetural:** Oculta a caixa inline de salvar perfil PPPoE e reabilita o botão `saveProfileBtn`.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2034`.
- **Auditoria de engenharia:** Simples e seguro.
- **Confronto com upstream:** N/A.

### `editWan > doSaveProfile()` (`src/modules/network.js:L2068-L2106`) — Nota: S
- **O que faz e papel arquitetural:** Valida o nome do perfil e envia `pppoe-profile-save` com `name`, `username`, `password`, `macaddr` e `modem_ip`, atualizando o `<select>` com o perfil recém-salvo.
- **Contrato / forma correta de chamar:** `doSaveProfile()`. RPC: `['pppoe-profile-save', 'name=...', 'username=...', 'password=...', 'macaddr=...', 'modem_ip=...']` (`network.sh:L2544-L2614` — argumentos 1:1).
- **Chamadores reais e ordem:** `src/modules/network.js:L2027,L2060`.
- **Auditoria de engenharia:** Exemplar: valida campo obrigatório, desabilita botão durante execução, checa `if (r.code)`, trata `.catch()` e restaura estado em `.finally()`. Zero XSS.
- **Confronto com upstream:** Contrato exato com `network.sh:L2544-L2568`.

### `editWan > click [saveProfileBtn]` (`src/modules/network.js:L2111-L2121`) — Nota: S
- **O que faz e papel arquitetural:** Valida preenchimento do usuário PPPoE e abre a caixa inline sugerindo o prefixo antes do `@` como nome do perfil.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2111`.
- **Auditoria de engenharia:** UX limpa (sem `prompt()` proibido!).
- **Confronto com upstream:** N/A.

### `editWan > click [viewPppoeLogsBtn]` (`src/modules/network.js:L2129-L2131`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de logs PPPoE para a WAN atualmente editada.
- **Contrato / forma correta de chamar:** Handler `click` com `L.bind`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2129`.
- **Auditoria de engenharia:** Passa `(which, whichLabel)` corretamente para `this.showPppoeLogsModal`.
- **Confronto com upstream:** N/A.

### `editWan > syncVlanControls()` (`src/modules/network.js:L2183-L2187`) — Nota: S
- **O que faz e papel arquitetural:** Alterna visibilidade do campo numérico de VLAN ID (1–4094) e do aviso de remoção de VLAN existente.
- **Contrato / forma correta de chamar:** `syncVlanControls()`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2190,L2202`.
- **Auditoria de engenharia:** Seguro e claro.
- **Confronto com upstream:** IEEE 802.1Q VID 1–4094 (`network.sh:L537`).

### `editWan > field()` (`src/modules/network.js:L2204`) — Nota: S
- **O que faz e papel arquitetural:** Factory local para campos de formulário do modal `editWan`, aceitando `hint` como string ou `Node` (ex.: `delegateHint`).
- **Contrato / forma correta de chamar:** `(label, node, hint, extraClass)` → `HTMLLabelElement`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2205-L2212,L2288-L2303`.
- **Auditoria de engenharia:** Seguro (`E()` com arrays).
- **Confronto com upstream:** `LuCI.dom.create` (`luci.js:L1504`).

### `editWan > click [optButton]` (`src/modules/network.js:L2220-L2223`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal `editWan` e abre `this.showWanOptimizationsModal(which)` (definido em `network_modals.js`).
- **Contrato / forma correta de chamar:** Handler `click` com `L.bind`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2220`.
- **Auditoria de engenharia:** Usa `closeModal()` antes de abrir o novo modal.
- **Confronto com upstream:** N/A.

### `editWan > sync()` (`src/modules/network.js:L2227-L2284`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza habilitação/visibilidade de todos os controles do formulário `editWan` conforme `role`, `device` e `proto`, renderizando avisos dinâmicos de modo `all_lan` ou swap atômico WAN1↔LAN.
- **Contrato / forma correta de chamar:** `sync()` (ligada a `this` via `L.bind`).
- **Chamadores reais e ordem:** `src/modules/network.js:L2285` (eventos `change` de `role`, `device`, `proto` e chamada inicial).
- **Auditoria de engenharia:** Usa `swapInfoBox.replaceChildren(E(...))` (sem `innerHTML`), atualiza `wanMarginCtrl.setDisabled(lanMode)` e `updateDelegateState()`.
- **Confronto com upstream:** N/A.

### `editWan > click [abrir Modo HUB / Switch L2]` (`src/modules/network.js:L2259-L2262`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal `editWan` e abre `this.showNetworkModeModal()` (em `system.js`) quando o usuário quer modo HUB/Bridge sem DHCP.
- **Contrato / forma correta de chamar:** Handler `click` com `L.bind`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2259`.
- **Auditoria de engenharia:** Usa `closeModal()` corretamente.
- **Confronto com upstream:** N/A.

### `editWan > doApply()` (`src/modules/network.js:L2320-L2403`) — Nota: B
- **O que faz e papel arquitetural:** Valida métrica (1–255 e unicidade), conflito de MAC entre WANs, VLAN (1–4094), velocidades do plano e envia `wan-save` (ou `wan-save iface=wan mode=all_lan`), recarregando o painel com `reloadSoon(..., true)`.
- **Contrato / forma correta de chamar:** `(ev)` opcional. RPC: `['wan-save', 'iface=...', 'mode=...', ...]` (`network.sh:L524-L638`).
- **Chamadores reais e ordem:** `src/modules/network.js:L2452` (passa `ev` do clique) e `src/modules/network.js:L2458` (**NÃO passa `ev`!**).
- **Auditoria de engenharia:** Validações client-side excelentes e uso de `checkControlResult` + `reloadAfterExpectedDisconnect`. Porém sofre com o erro de chamada de L2458 (`L6B-P1-303`): quando chamado sem `ev`, `btn` é `undefined`, deixando o botão habilitado e sem feedback `'Salvando internet…'` durante a chamada. Além disso, L2330 e L2392 chamam `ui.hideModal()` em vez de `closeModal()`.
- **Confronto com upstream:** `Event.currentTarget` (`https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`), `LuCI.ui` (`https://openwrt.github.io/luci/jsapi/luci/ui`) e contrato 1:1 com `network.sh:L524-L638`.
- **Sugestão:**
  ```js
  // Antes (src/modules/network.js:L2315,L2458)
  click: L.bind(function() {
      ...
      return doApply();
  }, this)

  // Depois
  click: L.bind(function(ev) {
      ...
      return doApply(ev);
  }, this)
  // E trocar ui.hideModal() por closeModal() em L2330 e L2392
  ```
  Impacto: feedback imediato e proteção contra duplo clique no botão de salvar WAN.

### `showPppoeLogsModal()` (`src/modules/network.js:L2463-L2626`) — Nota: C
- **O que faz e papel arquitetural:** Exibe modal de diagnóstico de logs PPPoE com seletor de linhas (50–500), badge de status de sessão, coloração semântica por linha e botão de copiar.
- **Contrato / forma correta de chamar:** `(iface, label)`. RPC: `['pppoe-log', ...]` (`equipe-dashboard-control:L294` → `network.sh:L2639-L2680`).
- **Chamadores reais e ordem:** `src/modules/render.js:L327` (`this.showPppoeLogsModal(w.iface, w.label)`) e `src/modules/network.js:L2130` (`this.showPppoeLogsModal(which, whichLabel)`).
- **Auditoria de engenharia:**
  1. **Achado P1 (`L6B-P1-304`):** recebe `iface` mas `fetchLogs()` em L2503 envia `['pppoe-log', lines]` sem passar `iface`, embora `network.sh:L2642-L2648` suporte explicitamente `['pppoe-log', iface, lines]` para filtrar logs da WAN selecionada!
  2. **Achado P1 (`L6B-P1-308`):** `ui.showModal('📜 Logs e Diagnóstico PPPoE — ' + wanLabel, modalContent)` (L2624) passa string crua para `title` (`h4.innerHTML`).
  3. **Achado P2 (`L6B-P2-303`):** `copyBtn` (L2579-L2593) chama `navigator.clipboard.writeText(rawLogText).then(...)` **sem `.catch()`**, falhando silenciosamente em HTTP (contexto não-seguro) ou permissão negada sem acionar o fallback `textarea` + `execCommand('copy')`.
  4. Positivo: linhas de log renderizadas com `lineDiv.textContent = line` (L2559) — 100% seguro contra XSS mesmo com logs maliciosos vindos de servidor PPPoE remoto.
- **Confronto com upstream:** `Clipboard.writeText()` requer Secure Context (`https:`/`localhost`) e retorna Promise rejeitada se negado (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`); `Document.execCommand` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand`); `network.sh:L2640-L2648`.
- **Sugestão:** Passar `iface ? ['pppoe-log', iface, lines] : ['pppoe-log', lines]` em L2503; envolver título em array em L2624; adicionar `.catch(fallbackCopy)` em L2582; substituir `logContainer.innerHTML = ''` por `replaceChildren()`. Impacto: filtro correto por WAN em Multi-WAN e cópia confiável em HTTP.

### `showPppoeLogsModal > fetchLogs()` (`src/modules/network.js:L2496-L2574`) — Nota: C
- **O que faz e papel arquitetural:** Busca as últimas N linhas de log PPPoE via RPC, classifica status da sessão (autenticado/desconectado/estável) e renderiza as linhas coloridas com auto-scroll para o fim.
- **Contrato / forma correta de chamar:** `fetchLogs()` (ligado a `this`). RPC: `['pppoe-log', lines]` (`network.sh:L2639`).
- **Chamadores reais e ordem:** `src/modules/network.js:L2576,L2577,L2625`.
- **Auditoria de engenharia:** Contém o bug `L6B-P1-304` (não envia `iface` no array de argumentos de `pppoe-log`). Também não verifica `if (res.code)` antes de ler `res.stdout` (se falhar com stdout vazio, mostra `'Sem eventos recentes'` em vez de erro). Usa `lineDiv.textContent = line` (XSS-safe).
- **Confronto com upstream:** `network.sh:L2642-L2648`.
- **Sugestão:**
  ```js
  // Antes (network.js:L2503)
  return fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-log', lines]).then(function(res) {
  // Depois
  const args = (iface && /^wan([2-9]|[1-9][0-9])?$/.test(iface)) ? ['pppoe-log', iface, lines] : ['pppoe-log', lines];
  return fs.exec('/usr/sbin/equipe-dashboard-control', args).then(function(res) {
      if (res && res.code) throw new Error(res.stderr || 'Falha ao consultar logs PPPoE');
  ```
  Impacto: isola logs por WAN em Multi-WAN e reporta falhas reais.

### `showPppoeLogsModal > click [Fechar]` (`src/modules/network.js:L2619`) — Nota: B
- **O que faz e papel arquitetural:** Fecha o modal de logs PPPoE.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2619`.
- **Auditoria de engenharia:** Chama `ui.hideModal()` direto em vez de `closeModal()` (`L6B-P1-309`), pulando limpeza de `modal-open` e `ArkTheme.restoreScroll()`.
- **Confronto com upstream:** `LuCI.ui.hideModal` (`ui.js:L3982`) vs wrapper `closeModal` (`formatters.js:L576`).
- **Sugestão:** Substituir `click: function() { ui.hideModal(); }` por `click: closeModal`. Impacto: restauração consistente de scroll em mobile.

### `showLatencyTargetModal()` (`src/modules/network.js:L2627-L2941`) — Nota: D
- **O que faz e papel arquitetural:** Modal de escolha e teste comparativo de servidor-alvo de latência WAN (presets IPv4/IPv6/ISP/Custom), executando `/bin/ping` por rota e persistindo em UCI + `localStorage` via `ping-target-set`.
- **Contrato / forma correta de chamar:** `this.showLatencyTargetModal()`. RPCs: `fs.exec('/bin/ping', ['-c','1','-W','2','-I', bindTarget, targetHost])` (ACL `luci-app-equipe-dashboard.json:L6`) e `['ping-target-set', selectedTarget, customVal]` (`network.sh:L2756-L2788`).
- **Chamadores reais e ordem:** `src/modules/render.js:L301`.
- **Auditoria de engenharia:** Reúne os achados `L6B-P0-304` (em `saveBtn`), `L6B-P1-305` (em `testBtn`) e `L6B-P2-307` (cards `.ex-ping-target-card` sem `role="button"`/`tabindex="0"`/`keydown`). XSS seguro (`textContent` + `E()` com arrays + título estático).
- **Confronto com upstream:** BusyBox `ping.c:L948-L995` (`AF_UNSPEC` com `ENABLE_PING6=y` em OpenWrt `Config-defaults.in:L2550`), `network.sh:L2756-L2788`.
- **Sugestão:** Ver sugestões detalhadas nas fichas de `testBtn` (L2726) e `saveBtn` (L2871) abaixo. Impacto: elimina falso positivo de salvamento, controla rajada de forks `/bin/ping` e melhora acessibilidade.

### `showLatencyTargetModal > updateCardsSelection()` (`src/modules/network.js:L2670-L2685`) — Nota: S
- **O que faz e papel arquitetural:** Marca o cartão selecionado, mostra/oculta o input personalizado (com foco automático) e esconde a caixa de resultado ao vivo.
- **Contrato / forma correta de chamar:** `(targetKey)` string (`'cloudflare'`, `'google'`, `'quad9'`, `'opendns'`, `'adguard'`, `'controld'`, `'nextdns'`, `'custom'`).
- **Chamadores reais e ordem:** `src/modules/network.js:L2698`.
- **Auditoria de engenharia:** Limpo e seguro.
- **Confronto com upstream:** N/A.

### `showLatencyTargetModal > click [preset card]` (`src/modules/network.js:L2698`) — Nota: B
- **O que faz e papel arquitetural:** Seleciona o cartão de destino de ping clicado.
- **Contrato / forma correta de chamar:** Handler `click` no `div.ex-ping-target-card`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2698`.
- **Auditoria de engenharia:** O `div` pai não possui `role="button"`, `tabindex="0"` nem suporte a `keydown` (`L6B-P2-307`).
- **Confronto com upstream:** WAI-ARIA Button Role (`https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`).
- **Sugestão:** Usar `<button type="button">` ou adicionar `role="button"`, `tabindex="0"` e handler `keydown`. Impacto: navegação por teclado.

### `showLatencyTargetModal > click [testBtn]` (`src/modules/network.js:L2726-L2865`) — Nota: C
- **O que faz e papel arquitetural:** Executa ping simultâneo em todas as WANs ativas contra todos os 8 presets em `PING_TARGET_PRESETS` e destaca a rota mais rápida.
- **Contrato / forma correta de chamar:** Handler `click` com `L.bind`. RPC: `fs.exec('/bin/ping', ['-c', '1', '-W', '2', '-I', bindTarget, targetHost])`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2726`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-305`):**
  1. Dispara `Promise.all` para todos os presets × todas as WANs simultaneamente (até `8 × 2 = 16` forks concorrentes de `/bin/ping` + `rpcd` ubus file exec de uma só vez, sobrecarregando roteadores MIPS/single-core).
  2. Não valida `customVal` antes de passá-lo para `/bin/ping` (a validação regex só existe em `saveBtn:L2879`; se usuário digitar `-...`, `getopt32` do BusyBox interpreta como flag em `ping.c:L948`).
  3. Se todos os pings falharem (`bestResult === null`), o bloco `if (bestResult && ...)` (L2842) não executa e `liveResultBox` fica preso mostrando `'Disparando ping simultâneo para todos os alvos…'` / `'Aguarde'`!
  4. Positivo (verificado contra upstream): no BusyBox do OpenWrt (`Config-defaults.in:L2550` `BUSYBOX_DEFAULT_PING6=y`, `ping.c:L984-L992`), `/bin/ping` usa `AF_UNSPEC` e aceita alvos IPv6 nativamente com `-I <logicalDev>`.
- **Confronto com upstream:** BusyBox `networking/ping.c:L948-L995` (`https://raw.githubusercontent.com/mirror/busybox/master/networking/ping.c`) e OpenWrt `Config-defaults.in:L2547-L2552` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`).
- **Sugestão:**
  ```js
  // Antes (src/modules/network.js:L2755-L2858)
  const targetHost = (p.id === 'custom') ? (customInput.value.trim() || '1.1.1.1') : p.host;
  const tasks = presets.map(function(p) { /* Promise.all sem cap de concorrência */ });
  if (bestResult && bestResult.ms < 99999) { /* atualiza liveResultBox */ }

  // Depois: validar customVal sem hífen inicial, executar em lotes de 2 e tratar bestResult === null
  const rawCustom = customInput.value.trim();
  if (selectedTarget === 'custom' && !/^[a-zA-Z0-9][a-zA-Z0-9.:_-]{0,63}$/.test(rawCustom)) {
      ui.addNotification(null, E('p', {}, [_t('Informe um IP ou domínio válido sem hífen inicial.')]), 'warning');
      return;
  }
  // Executar presets em lotes sequenciais de até 2 (máx. 2*N_WANs forks por vez)
  if (bestResult && bestResult.ms < 99999) { /* atualiza liveResultBox */ }
  else {
      liveResultBox.replaceChildren(E('strong', { style: 'color:#f87171;' }, [_t('Nenhum alvo respondeu ao ping')]));
  }
  ```
  Impacto: evita pico de forks na CPU do roteador, impede injeção de opção `-` no `getopt32` do BusyBox e corrige feedback preso.

### `showLatencyTargetModal > click [saveBtn]` (`src/modules/network.js:L2871-L2922`) — Nota: D
- **O que faz e papel arquitetural:** Valida o destino selecionado, atualiza `this.currentData`, `localStorage`, badges de alvo na tela e persiste via `ping-target-set`.
- **Contrato / forma correta de chamar:** Handler `click` com `L.bind`. RPC: `['ping-target-set', selectedTarget, customVal]` (`equipe-dashboard-control:L294` → `network.sh:L2756-L2788`).
- **Chamadores reais e ordem:** `src/modules/network.js:L2871`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-304`):**
  1. Muta `this.currentData.equipeDashboardConfig.values.main` e `localStorage` **antes** da chamada RPC (L2889-L2902).
  2. Em `.then(function(res))` (L2910-L2917), **nunca checa `if (res.code)`** — se o backend retornar erro, fecha o modal e exibe notificação verde de sucesso afirmando que foi salvo na memória permanente!
  3. Em `.catch(function(err))` (L2918-L2921), **engole o erro silenciosamente** (fecha o modal sem notificação de erro, deixando `localStorage` e memória divergentes do UCI).
  4. Também a regex de L2879 `/^[a-zA-Z0-9.:_-]+$/` permite hífen inicial (`-foo`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `Window.localStorage` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage`), `network.sh:L2756-L2788`.
- **Sugestão:**
  ```js
  // Antes (network.js:L2910-L2921)
  fs.exec('/usr/sbin/equipe-dashboard-control', ['ping-target-set', selectedTarget, customVal]).then(L.bind(function(res) {
      ui.hideModal();
      ui.addNotification(null, E('p', {}, ['Servidor...']), 'info');
      this.scheduleAdaptiveRefresh(50);
  }, this)).catch(L.bind(function(err) {
      ui.hideModal();
      this.scheduleAdaptiveRefresh(100);
  }, this));
  // Depois (mover mutação de currentData/localStorage/DOM para dentro do .then após checkControlResult)
  fs.exec('/usr/sbin/equipe-dashboard-control', ['ping-target-set', selectedTarget, customVal])
      .then(checkControlResult)
      .then(L.bind(function() {
          /* atualizar currentData, localStorage e badges aqui */
          closeModal();
          ui.addNotification(null, E('p', {}, ['Servidor de teste de latência e monitoramento configurado para: ', E('strong', {}, [shortLbl])]), 'info');
          this.scheduleAdaptiveRefresh(50);
      }, this)).catch(function(err) {
          saveBtn.disabled = false;
          saveBtn.textContent = 'Salvar Servidor';
          ui.addNotification(null, E('p', {}, [err.message || String(err)]), 'danger');
      });
  ```
  Impacto: elimina falso positivo e dessincronização entre UI, `localStorage` e UCI.

---

# 2. `src/modules/netwatch.js`

**Funções encontradas: 68 | Funções auditadas: 68/68**
Comando: `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt src/modules/netwatch.js`

### `_netwatchParseTargets()` (`src/modules/netwatch.js:L3-L17`) — Nota: S
- **O que faz e papel arquitetural:** Faz parse da string UCI serializada `host|label|proto|port;...` para array de objetos de alvo NetWatch, retornando Cloudflare + Google DNS como padrão se vazia.
- **Contrato / forma correta de chamar:** `(raw)` string opcional → `Array<{host,label,proto,port}>`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1524,L2038,L2330`.
- **Auditoria de engenharia:** Puro, filtra entradas sem `host`, coerção numérica segura de `port` com fallback `53`.
- **Confronto com upstream:** Formato compatível com `_NETWATCH_DEFAULT_TARGETS` e `_netwatch_validate_targets` em `root/usr/lib/ark/modules/netwatch.sh`.

### `_netwatchSerializeTargets()` (`src/modules/netwatch.js:L18-L27`) — Nota: A
- **O que faz e papel arquitetural:** Serializa a lista de alvos de volta para o formato `host|label|proto|port;...` aceito por `netwatch-config-set targets=...`.
- **Contrato / forma correta de chamar:** `(list)` array de alvos → string. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2429`.
- **Auditoria de engenharia:** Sanitiza `|`, `;`, `\r`, `\n`, `"` em `label`. Ponto menor: não remove `|` ou `;` de `t.host` (embora o backend `_netwatch_validate_targets` valide cada host).
- **Confronto com upstream:** `netwatch.sh:L1855-L1858`.
- **Sugestão:** Sanitizar `String(t.host || '').replace(/[|;\s]/g, '')` também no cliente. Impacto: evita erro de validação se o usuário colar caractere delimitador.

### `_netwatchFmtSec()` (`src/modules/netwatch.js:L28-L37`) — Nota: S
- **O que faz e papel arquitetural:** Formata duração em segundos como `Ns`, `Nm Rs` ou `Nh Mm`.
- **Contrato / forma correta de chamar:** `(sec)` número ou string numérica → string.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1479,L1490,L1569,L1644,L1745`.
- **Auditoria de engenharia:** Trata `NaN`/negativos com `Math.max(0, Math.round(Number(sec) || 0))`. Puro e seguro.
- **Confronto com upstream:** N/A.

### `_netwatchVerdictMeta()` (`src/modules/netwatch.js:L38-L57`) — Nota: A
- **O que faz e papel arquitetural:** Mapeia todos os códigos de veredito (`LOCAL_LINK_FLAP`, `PPPOE_SESSION_RESET`, `ONT_GATEWAY_DOWN`, `ISP_OUTAGE`, `UDP_THROTTLE_CGNAT`, `LOCAL_BUFFERBLOAT`, `ROUTE_SHIFT`, `TARGET_ONLY`, `DEGRADED`, `HEALTHY`, `IDLE`, `NO_DATA`) para metadados visuais (`cls`, `icon`, `badge`).
- **Contrato / forma correta de chamar:** `(code, totalIncidents, running)` → `{ cls, icon, badge }`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1444`.
- **Auditoria de engenharia:** Lookup seguro com fallback `map.IDLE`. Badges hardcoded em PT-BR sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** Códigos sincronizados com `netwatch.sh` / `ark-netwatchd.uc`.
- **Sugestão:** Envolver os textos de `badge` em `_t()`. Impacto: i18n.

### `_netwatchComputeAppProfiles()` (`src/modules/netwatch.js:L58-L158`) — Nota: A
- **O que faz e papel arquitetural:** Calcula saúde por perfil de uso (`🎮 Jogos`, `🎙️ Chamadas`, `📺 Streaming`) com base em perda, drops, streak, latência ICMP/UDP e jitter dos alvos externos.
- **Contrato / forma correta de chamar:** `(targets)` array de telemetria de alvos → array de 3 perfis `{ id, label, cls, state }`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1496`.
- **Auditoria de engenharia:** Boa separação entre `anchors` (1.1.1.1/8.8.8.8) e `customs` para não penalizar chamadas/streaming se um servidor de jogo específico oscilar. Sem XSS. Rótulos PT-BR sem `_t()` (`L6B-P2-308`).
- **Confronto com upstream:** N/A (heurística de QoE do domínio ARK Router).
- **Sugestão:** Envolver `label` e `state` em `_t()`. Impacto: i18n.

### `_netwatchComputeAppProfiles > aggPool()` (`src/modules/netwatch.js:L92-L118`) — Nota: S
- **O que faz e papel arquitetural:** Agrega métricas de um pool de alvos (`samples`, média de perda, drops, `activeStreak` mínimo simultâneo, `maxStreak`, latências médias e jitter máximo).
- **Contrato / forma correta de chamar:** `(pool)` array de objetos métricos.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L129,L134`.
- **Auditoria de engenharia:** Trata pool vazio e `minStreak === Infinity` corretamente, sem divisão por zero (`cntRt > 0`).
- **Confronto com upstream:** N/A.

### `_netwatchComputeAppProfiles > canGoRed()` (`src/modules/netwatch.js:L120-L125`) — Nota: S
- **O que faz e papel arquitetural:** Avalia critérios de severidade vermelha (streak contínuo, drops + perda com >=10 amostras, ou jitter/latência extremos com >=5 amostras).
- **Contrato / forma correta de chamar:** `(m, minDrops, minLoss, minStreak, maxJit, maxLat, latVal)` → boolean.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L148,L150,L152`.
- **Auditoria de engenharia:** Puro, sem efeitos colaterais.
- **Confronto com upstream:** N/A.

### `_netwatchAnalyzeDrops()` (`src/modules/netwatch.js:L159-L239`) — Nota: A
- **O que faz e papel arquitetural:** Agrupa pontos consecutivos com perda/queda em clusters, calcula total de segundos perdidos, amostras ativas e cadência mediana entre quedas.
- **Contrato / forma correta de chamar:** `(points, incidents)` → `{ totalClusters, clusters, totalDrops, activeSamples, activeSlots, lastLabel, medianGapSec }`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L690,L859,L1564`.
- **Auditoria de engenharia:** Seguro e bem estruturado. Pequena redundância: L213-L219 já atribui `clusters[i].gapFromPrevSec = dt` no `else`, e L221-L224 repete o mesmo laço incondicionalmente.
- **Confronto com upstream:** N/A.
- **Sugestão:** Remover atribuição duplicada em L216 (mantendo apenas o laço unificado de L221-L224). Impacto: limpeza.

### `_netwatchIsAggregated()` (`src/modules/netwatch.js:L240-L243`) — Nota: S
- **O que faz e papel arquitetural:** Detecta se a série temporal está agregada (janelas >=15s por slot ou >=15 amostras/ponto, como `1h`/`6h`/`24h`) versus granularidade fina 1s (`5m`).
- **Contrato / forma correta de chamar:** `(pts, slotSec)` → boolean.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L368,L748,L1563`.
- **Auditoria de engenharia:** Puro e defensivo com `Array.isArray(pts)`.
- **Confronto com upstream:** Alinhado aos slots de `netwatch_history_json` em `netwatch.sh:L1651`.

### `_netwatchLossColor()` (`src/modules/netwatch.js:L244-L249`) — Nota: S
- **O que faz e papel arquitetural:** Retorna cor hexadecimal semântica para percentual de perda (`>=15%` vermelho, `>=3%` laranja, `<3%` âmbar).
- **Contrato / forma correta de chamar:** `(loss)` → string hex.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L544,L620,L749,L1217`.
- **Auditoria de engenharia:** Puro, não depende de `this` (seguro quando atribuído como função solta `const lossColor = this._netwatchLossColor`).
- **Confronto com upstream:** N/A.

### `_netwatchFmtClock()` (`src/modules/netwatch.js:L250-L257`) — Nota: S
- **O que faz e papel arquitetural:** Formata epoch Unix em `HH:MM` ou `HH:MM:SS` no fuso local do navegador.
- **Contrato / forma correta de chamar:** `(epoch, withSec)` → string.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L392,L499,L526,L527`.
- **Auditoria de engenharia:** Valida `Number.isFinite(ep)` e `Number.isNaN(d.getTime())`.
- **Confronto com upstream:** ECMAScript `Date`.

### `_netwatchFmtClock > pad()` (`src/modules/netwatch.js:L255`) — Nota: S
- **O que faz e papel arquitetural:** Aplica zero à esquerda para inteiros `< 10`.
- **Contrato / forma correta de chamar:** `(n)` → string de 2 dígitos.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L256`.
- **Auditoria de engenharia:** Puro (nota menor: duplicado localmente em L255, L1802 e L2311 — pode ser helper compartilhado no módulo).
- **Confronto com upstream:** N/A.

### `_netwatchAnalyzeCadence()` (`src/modules/netwatch.js:L258-L328`) — Nota: S
- **O que faz e papel arquitetural:** Detecta periodicidade (ciclo fundamental e 2ª harmônica) entre eventos de queda/oscilação, retornando mediana `Δt`, duração típica e `%` de bloqueio periódico.
- **Contrato / forma correta de chamar:** `(rawEvents, fallbackIncidents)` → objeto de cadência.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L371,L752,L1566`.
- **Auditoria de engenharia:** Algoritmo estatístico sólido, sem mutação dos arrays de entrada, seguro para listas vazias ou com 1 evento.
- **Confronto com upstream:** N/A.

### `_netwatchAnalyzeCadence > pushEv()` (`src/modules/netwatch.js:L260-L264`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza e adiciona evento válido (`ts > 0`, `dur >= 1`, `type` `'I'|'W'`) a `evList`.
- **Contrato / forma correta de chamar:** `(ts, dur, tp)`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L267,L270,L276`.
- **Auditoria de engenharia:** Valida `Number.isFinite(t) && t > 0`.
- **Confronto com upstream:** N/A.

### `_netwatchGetLoupeRange()` (`src/modules/netwatch.js:L329-L360`) — Nota: S
- **O que faz e papel arquitetural:** Calcula o recorte temporal da Lupa 1s (5 min para janelas `<=1h`, 10 min para janelas maiores), centrado em `_netwatchZoomCenterTs` clicado ou ancorado no evento mais recente.
- **Contrato / forma correta de chamar:** `(pts, cadence, histObj)` → `{ dataStartTs, dataEndTs, winSpan, zoomStart, zoomEnd, loupeSpan, isCustom }`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L380,L754`.
- **Auditoria de engenharia:** Clamping robusto (`Math.max(1, ...)` evita divisão por zero em spans vazios).
- **Confronto com upstream:** N/A.

### `_netwatchRenderTimelineSvg()` (`src/modules/netwatch.js:L361-L739`) — Nota: A
- **O que faz e papel arquitetural:** Constrói o `<svg>` da linha do tempo de interrupções em dois modos: Lupa 1s (quando agregado com eventos) ou barras de uptime/quedas por slot, com callouts `Δt` e tooltips interativos.
- **Contrato / forma correta de chamar:** `(points, inspectEl, slotSec, histObj)` → `SVGSVGElement | HTMLDivElement`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1623,L2496`.
- **Auditoria de engenharia:** Excelente segurança DOM: usa exclusivamente `document.createElementNS('http://www.w3.org/2000/svg', ...)` + `setAttribute` + `.textContent` (zero `innerHTML`, zero XSS). Listeners são anexados apenas nos `<rect>` do próprio SVG substituído via `replaceChildren` (coletados por GC). Ponto menor: strings de rótulo/tooltip em PT-BR sem `_t()` (`L6B-P2-308`) e, no modo fino com muitos pontos, cria `2` listeners por slot (aceitável até ~300 pontos, mas delegação no `<svg>` economizaria objetos closure a cada refresh de 3s).
- **Confronto com upstream:** `Document.createElementNS` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/createElementNS`).
- **Sugestão:** Envolver rótulos em `_t()` e opcionalmente migrar `mouseenter`/`click` por retângulo para 1 listener delegado no `<svg>`. Impacto: menor alocação de closures/GC durante live-refresh.

### `_netwatchRenderTimelineSvg > showInspect() [modo Lupa]` (`src/modules/netwatch.js:L504-L506`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `inspectEl.textContent` com horário, tipo e duração do evento sob o cursor/toque na Lupa 1s.
- **Contrato / forma correta de chamar:** Handler `mouseenter`/`click` em cada `<rect>` de evento.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L507,L508`.
- **Auditoria de engenharia:** Usa `.textContent` e checa `if (inspectEl)` (XSS-safe).
- **Confronto com upstream:** Web DOM `EventTarget.addEventListener`.

### `_netwatchRenderTimelineSvg > showInspect() [modo barras]` (`src/modules/netwatch.js:L680-L682`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `inspectEl.textContent` com os detalhes do slot (horário, código, latências ICMP/UDP, jitter e perda).
- **Contrato / forma correta de chamar:** Handler `mouseenter`/`click` em cada `hitSlot`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L683,L684`.
- **Auditoria de engenharia:** Usa `.textContent` (XSS-safe).
- **Confronto com upstream:** Web DOM `EventTarget.addEventListener`.

### `_netwatchRenderChartSvg()` (`src/modules/netwatch.js:L740-L1408`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza o `<svg>` multi-faixa principal (Faixa 1: latência ICMP/UDP ou jitter com escala P98 e lente da Lupa; Faixa 2 opcional: scatter de cadência `Δt`; Faixa 3: histograma P95 de perda) com crosshair interativo e click-to-zoom.
- **Contrato / forma correta de chamar:** `(points, mode, probeMode, inspectEl, slotSec, histObj, onSelectTs)` → `SVGSVGElement | HTMLDivElement`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1626,L2501,L2505`.
- **Auditoria de engenharia:** Construção 100% via `createElementNS` + `textContent` (zero XSS), `{ passive: true }` no `touchstart` (L1394 — boa prática mobile!). Listeners apenas em `hit` dentro do SVG descartado por `replaceChildren`. Ponto menor: strings de legenda/eixos/tooltip hardcoded em PT-BR (`L6B-P2-308`).
- **Confronto com upstream:** `Document.createElementNS` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/createElementNS`).
- **Sugestão:** Envolver textos de eixos e inspeção em `_t()`. Impacto: i18n.

### `_netwatchRenderChartSvg > xFor()` (`src/modules/netwatch.js:L812`) — Nota: S
- **O que faz e papel arquitetural:** Converte índice de amostra `i` para coordenada X no SVG.
- **Contrato / forma correta de chamar:** `(i)` → number.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L828,L866,L867,L934,L1209,L1276,L1338`.
- **Auditoria de engenharia:** Protegido contra divisão por zero via `Math.max(1, n - 1)`.
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > yFor()` (`src/modules/netwatch.js:L813-L816`) — Nota: S
- **O que faz e papel arquitetural:** Converte valor de latência/jitter `v` em coordenada Y da Faixa 1, com clamp `[0, maxVal]`.
- **Contrato / forma correta de chamar:** `(v)` → number.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L934,L1352,L1361,L1371`.
- **Auditoria de engenharia:** Clamping seguro contra `NaN`/outliers.
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > xForTs()` (`src/modules/netwatch.js:L817-L821`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia um timestamp epoch `ts` para coordenada X proporcional à janela `loupeRng`.
- **Contrato / forma correta de chamar:** `(ts)` → number.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L962,L963,L1096`.
- **Auditoria de engenharia:** Guarda `if (!loupeRng)` e clamping `[0, 1]`.
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > addPath()` (`src/modules/netwatch.js:L920-L947`) — Nota: S
- **O que faz e papel arquitetural:** Gera elemento `<path>` SVG para uma série (`icmp_ms`, `icmp2_ms`, `udp_ms`, `jitter_ms`), interrompendo o traço em lacunas `NO_DATA` ou quedas severas.
- **Contrato / forma correta de chamar:** `(key, stroke, width, dashed, breakOnOutage)`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L952,L954,L955,L956`.
- **Auditoria de engenharia:** Coordenadas sanitizadas via `.toFixed(1)`, seguro.
- **Confronto com upstream:** SVG `<path>` specification.

### `_netwatchRenderChartSvg > yForDt()` (`src/modules/netwatch.js:L1000-L1003`) — Nota: S
- **O que faz e papel arquitetural:** Converte intervalo `Δt` (segundos) para coordenada Y na Faixa 2 (Ritmo).
- **Contrato / forma correta de chamar:** `(v)` → number.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1030,L1043,L1097`.
- **Auditoria de engenharia:** Clamping seguro `[0, dtAxisMax]`.
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > makeDot()` (`src/modules/netwatch.js:L1296-L1306`) — Nota: S
- **O que faz e papel arquitetural:** Cria marcador `<circle>` oculto para o hover crosshair de cada curva.
- **Contrato / forma correta de chamar:** `(fill)` → `SVGCircleElement`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1307-L1309`.
- **Auditoria de engenharia:** Seguro (`createElementNS`).
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > setVis()` (`src/modules/netwatch.js:L1318-L1322`) — Nota: S
- **O que faz e papel arquitetural:** Alterna visibilidade de elemento SVG usando atributo `display` e `style.display`.
- **Contrato / forma correta de chamar:** `(el, show)`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1324-L1327,L1341-L1375`.
- **Auditoria de engenharia:** Null-safe (`if (!el) return;`).
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > hideHover()` (`src/modules/netwatch.js:L1323-L1328`) — Nota: S
- **O que faz e papel arquitetural:** Oculta a linha-guia e todos os pontos de crosshair ao sair do gráfico.
- **Contrato / forma correta de chamar:** Handler `mouseleave`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1395`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `_netwatchRenderChartSvg > onMove()` (`src/modules/netwatch.js:L1329-L1392`) — Nota: S
- **O que faz e papel arquitetural:** Calcula o ponto mais próximo do cursor/toque, reposiciona crosshair + pontos das séries e atualiza `inspectEl.textContent`.
- **Contrato / forma correta de chamar:** Handler `mousemove`/`touchstart`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1393,L1394`.
- **Auditoria de engenharia:** Protegido contra `rectBox.width === 0`, trata `touches[0]` e `clientX`, usa `.textContent` (zero XSS).
- **Confronto com upstream:** Web DOM `Element.getBoundingClientRect`.

### `_netwatchSyncLiveTimer()` (`src/modules/netwatch.js:L1409-L1428`) — Nota: D
- **O que faz e papel arquitetural:** Gerencia um `window.setInterval` de 3s (`this._netwatchLiveTimer`) que força atualização completa do NetWatch enquanto o monitoramento estiver ativo e o card expandido.
- **Contrato / forma correta de chamar:** `(running)` boolean.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1446`.
- **Auditoria de engenharia:** **Achado P1 (`L6B-P1-301`):**
  1. **Polling agressivo de 2 forks `/bin/sh` a cada 3s:** a cada 3000ms chama `refreshNetwatchSummary(self.currentData, true)` com `forceHistory=true`, disparando **2 processos `/usr/sbin/equipe-dashboard-control`** (`netwatch-status` + `netwatch-history <win>`), **nenhum deles coberto pelo fast-path cache** de `root/usr/sbin/equipe-dashboard-control:L194-L214` (40 cargas completas de `common.sh` + `netwatch.sh` por minuto!).
  2. **Não pausa em aba oculta (`document.hidden`) nem durante mutações (`isPollingSuppressed()`):** aba aberta em segundo plano continua martelando a CPU do roteador indefinidamente.
  3. **Ignora `LuCI.poll.stop()` em expiração de sessão (`luci.js:L2615`):** como usa `window.setInterval` avulso em vez de `poll.add()`, quando a sessão LuCI expira (`Poll.stop()`), `_netwatchLiveTimer` continua rodando eternamente disparando RPCs 403 engolidos por `safe()`, pois `self._netwatchLastStatus.running` nunca deixa de ser `true`.
- **Confronto com upstream:** `LuCI.poll.add`/`remove`/`stop` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js#L1004-L1168`, `L2615`), `Document.visibilityState` (`https://developer.mozilla.org/en-US/docs/Web/API/Document/visibilityState`).
- **Sugestão:**
  ```js
  // Antes (netwatch.js:L1411-L1427)
  if (running && !this._netwatchLiveTimer) {
      this._netwatchLiveTimer = window.setInterval(function() {
          ...
          if (isExpanded) self.refreshNetwatchSummary(self.currentData, true);
      }, 3000);
  }
  // Depois: usar LuCI poll.add (respeita Poll.stop em expiração de sessão e Pause Auto-Refresh) + document.hidden + isPollingSuppressed() + intervalo >= 5s
  _netwatchSyncLiveTimer: function(running) {
      const self = this;
      if (running && !this._netwatchPollFn) {
          this._netwatchPollFn = function() {
              const card = document.getElementById('ex-netwatch-section');
              if (!card || !document.body.contains(card) || !self._netwatchLastStatus || !self._netwatchLastStatus.running) {
                  poll.remove(self._netwatchPollFn);
                  self._netwatchPollFn = null;
                  return;
              }
              if (document.hidden || isPollingSuppressed()) return;
              const isExpanded = !card.classList.contains('is-collapsed') && !card.classList.contains('ark-v2-panel-hidden');
              if (isExpanded) return self.refreshNetwatchSummary(self.currentData, true);
          };
          poll.add(this._netwatchPollFn, 5);
      } else if (!running && this._netwatchPollFn) {
          poll.remove(this._netwatchPollFn);
          this._netwatchPollFn = null;
      }
  }
  ```
  Impacto: reduz forks shell em >=40% com aba visível e 100% em aba oculta/sessão expirada/durante mutações.

### `_netwatchRenderDashboardState()` (`src/modules/netwatch.js:L1429-L1658`) — Nota: A
- **O que faz e papel arquitetural:** Reconcilia todo o estado visual do card NetWatch (pílula topo V2, pílula card, badge RAM, banner de veredito, perfis de app, controles, tabela de alvos, faixa de cadência, SVGs timeline/gráfico e tabela de incidentes) e sincroniza `_netwatchSyncLiveTimer(running)`.
- **Contrato / forma correta de chamar:** `(statusObj, historyObj)`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1588,L1620,L1685,L1699,L1716,L1729,L2440,L2578,L2637,L2649`.
- **Auditoria de engenharia:** Muito bem protegido contra XSS (`replaceChildren`, `textContent`, `E()` com arrays mesmo para `t.label`, `t.host`, `ev.affected`, `ev.summary`, `ev.trace_hint`). Evita sobrescrever inputs com foco (`document.activeElement !== modeSel`). Ponto menor: reconstrói SVGs e tabelas completas a cada 3s mesmo se `statusObj.timestamp` e `historyObj` não mudaram, e usa strings PT-BR sem `_t()`.
- **Confronto com upstream:** `Element.replaceChildren` / `LuCI.dom.create`.
- **Sugestão:** Guardar último `timestamp`+`window`+`chartMode`+`zoomCenterTs` para pular reconstrução de SVG idêntico. Impacto: economia de CPU no navegador mobile.

### `_netwatchRenderDashboardState > click [Voltar ao vivo]` (`src/modules/netwatch.js:L1586-L1589`) — Nota: S
- **O que faz e papel arquitetural:** Limpa `_netwatchZoomCenterTs = 0` e re-renderiza a Lupa 1s ancorada no recorte ao vivo.
- **Contrato / forma correta de chamar:** Handler `click`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1586`.
- **Auditoria de engenharia:** Síncrono, sem RPC.
- **Confronto com upstream:** N/A.

### `_netwatchRenderDashboardState > onSelectZoomTs()` (`src/modules/netwatch.js:L1618-L1621`) — Nota: S
- **O que faz e papel arquitetural:** Callback disparado ao clicar no gráfico agregado para centrar a Lupa 1s no timestamp escolhido.
- **Contrato / forma correta de chamar:** `(ts)` epoch em segundos.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1626` → `L1402`.
- **Auditoria de engenharia:** Limpo e determinístico.
- **Confronto com upstream:** N/A.

### `refreshNetwatchSummary()` (`src/modules/netwatch.js:L1659-L1690`) — Nota: C
- **O que faz e papel arquitetural:** Consulta `netwatch-status` (e `netwatch-history <win>` se expandido ou `forceHistory=true`) com guarda in-flight (`_netwatchFetchInFlight`) e rate-limit (`minGap`), atualizando o dashboard via `_netwatchRenderDashboardState`.
- **Contrato / forma correta de chamar:** `(data, forceHistory)`. RPCs: `['netwatch-status']` (`netwatch.sh:L2100`) e `['netwatch-history', win]` (`netwatch.sh:L2103`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1004`, `src/modules/netwatch.js:L1421,L1717,L1730,L2514,L2628,L2748,L2753`.
- **Auditoria de engenharia:** Possui boa trava `_netwatchFetchInFlight` (evita empilhamento concorrente) e respeita `minGap` de 12s quando colapsado. Porém faz parte de `L6B-P1-301`: quando chamado pelo timer de 3s com `forceHistory=true`, ignora `minGap` e faz 2 forks shell completos sem fast-path cache e sem checar `document.hidden`/`isPollingSuppressed()`. Além disso, quando o card está recolhido, o loop principal (`lifecycle.js:L1004`) ainda dispara 1 fork shell `netwatch-status` a cada 12s mesmo sem usuário interagindo.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `equipe-dashboard-control:L194-L214` (ausência de cache fast-path para `netwatch-status`).
- **Sugestão:** Respeitar `if (!forceHistory && (document.hidden || isPollingSuppressed())) return Promise.resolve();`, não forçar `forceHistory=true` no boot se colapsado (`L2753`), e adicionar fast-path de leitura direta de `/tmp/ark-netwatch/status.json` em `equipe-dashboard-control` (0ms sem carregar `common.sh`/`netwatch.sh`). Impacto: queda drástica de forks no roteador.

### `_netwatchToggleMonitoring()` (`src/modules/netwatch.js:L1691-L1722`) — Nota: C
- **O que faz e papel arquitetural:** Alterna início/parada do daemon NetWatch via `netwatch-stop` ou `netwatch-start <mode> <dur> 1 <wanIf> <pMode>`.
- **Contrato / forma correta de chamar:** `(btn)`. RPCs: `['netwatch-stop']` (`netwatch.sh:L2112`) e `['netwatch-start', mode, dur, '1', wanIf, pMode]` (`netwatch.sh:L2109` → `netwatch_start` L1897-L1938 — 5 argumentos conferidos 1:1).
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2595`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** nem `netwatch-stop` (L1696) nem `netwatch-start` (L1713) verificam `if (r.code)`! Se o comando falhar com código != 0 (ex.: daemon/lock/UCI inválido), parseia `{}` como `st`, passa objeto vazio para `_netwatchRenderDashboardState({}, null)` (corrompendo `_netwatchLastStatus`!) e exibe notificação verde de sucesso (`'Monitoramento contínuo 1s iniciado com sucesso!'`).
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js` L268–L276), `netwatch.sh:L1897-L1961`.
- **Sugestão:** Adicionar `if (r.code) throw new Error(r.stderr || 'Falha ao alterar monitoramento');` em L1697 e L1714 antes de `JSON.parse`. Impacto: elimina falso positivo e corrupção de `_netwatchLastStatus`.

### `_netwatchProbeOnce()` (`src/modules/netwatch.js:L1723-L1736`) — Nota: C
- **O que faz e papel arquitetural:** Executa uma sonda sob demanda (`netwatch-probe-once`) e atualiza estado + histórico do card.
- **Contrato / forma correta de chamar:** `(btn)`. RPC: `['netwatch-probe-once']` (`netwatch.sh:L2115-L2118`).
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2601`.
- **Auditoria de engenharia:** **Achado P0 (`L6B-P0-310`):** não verifica `if (r.code)` em L1726-L1729 antes de sobrescrever `_netwatchLastStatus` com `JSON.parse(r.stdout || '{}')`. Botão restaurado corretamente em `.finally()`.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268-L276`), `netwatch.sh:L2115`.
- **Sugestão:** Checar `if (r.code) throw new Error(r.stderr || 'Falha na sonda imediata');` em L1727. Impacto: evita sobrescrever status válido por `{}` em erro.

### `_netwatchCopyIspReport()` (`src/modules/netwatch.js:L1737-L1767`) — Nota: B
- **O que faz e papel arquitetural:** Formata relatório técnico em texto puro com os últimos 20 incidentes e copia para a área de transferência via `navigator.clipboard.writeText`.
- **Contrato / forma correta de chamar:** `this._netwatchCopyIspReport()`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2508,L2716`.
- **Auditoria de engenharia:** Trata corretamente a rejeição de `writeText()` (segundo argumento de `.then`, L1761), porém em OpenWrt acessado via HTTP (`http://192.168.1.1`) `navigator.clipboard` é `undefined`, exibindo apenas aviso sem oferecer o fallback `textarea` + `execCommand('copy')` (ao contrário de `doctor_perf.js:L1548-L1577`).
- **Confronto com upstream:** `Clipboard.writeText()` (`https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`).
- **Sugestão:** Adicionar o mesmo fallback `textarea` + `document.execCommand('copy')` usado em `doctor_perf.js:L1548`. Impacto: funciona em acesso HTTP local ao roteador.

### `_netwatchParseCsvLine()` (`src/modules/netwatch.js:L1768-L1796`) — Nota: S
- **O que faz e papel arquitetural:** Parser CSV RFC 4180 completo (suporta campos entre aspas com vírgulas internas e escape `""`).
- **Contrato / forma correta de chamar:** `(line)` string → `string[]`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1949`.
- **Auditoria de engenharia:** Linear `O(n)`, sem regex backtracking, lida corretamente com aspas escapadas e campo final vazio.
- **Confronto com upstream:** RFC 4180 CSV.


### `_netwatchFmtDateTime()` (`src/modules/netwatch.js:L1797-L1805`) — Nota: S
- **O que faz e papel arquitetural:** Converte timestamp Unix em segundos para string `DD/MM/YYYY HH:MM:SS` no fuso local do navegador, com fallback para `fallbackHms` ou `'—'`.
- **Contrato / forma correta de chamar:** `(epoch, fallbackHms)` → `string`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2048,L2077,L2078,L2134`.
- **Auditoria de engenharia:** Valida `Number.isFinite(ep) && ep > 0` e `Number.isNaN(d.getTime())`. Pura, sem efeitos colaterais ou risco XSS.
- **Confronto com upstream:** `Date` ECMAScript padrão; formato brasileiro coerente com planilha PT-BR.

### `_netwatchFmtDateTime > pad()` (`src/modules/netwatch.js:L1802`) — Nota: S
- **O que faz e papel arquitetural:** Preenche inteiros `< 10` com zero à esquerda para composição de data/hora.
- **Contrato / forma correta de chamar:** `(n)` número → `string` de 2 dígitos. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1803-L1804`.
- **Auditoria de engenharia:** Pura e determinística (`O(1)`).
- **Confronto com upstream:** Equivalente ES5-safe de `String.prototype.padStart(2, '0')`.

### `_netwatchXmlEsc()` (`src/modules/netwatch.js:L1806-L1814`) — Nota: S
- **O que faz e papel arquitetural:** Sanitiza strings para XML 1.0 removendo caracteres de controle ilegais (`\u0000-\u0008`, `\u000B`, `\u000C`, `\u000E-\u001F`, `\uFFFE`, `\uFFFF`) e escapando `&`, `<`, `>`, `"` e `'`.
- **Contrato / forma correta de chamar:** `(val)` → `string` segura para nós/atributos XML. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1968`.
- **Auditoria de engenharia:** Excelente defesa contra corrupção de XML OOXML em Excel/LibreOffice caso o banco de logs contenha bytes de controle provenientes de `traceroute`/kernel ou nomes de alvos especiais.
- **Confronto com upstream:** XML 1.0 (5th Ed.) Char range + OOXML SpreadsheetML (`t="inlineStr"`).

### `_netwatchUtf8Bytes()` (`src/modules/netwatch.js:L1815-L1833`) — Nota: S
- **O que faz e papel arquitetural:** Codifica string UTF-16 JS em `Uint8Array` UTF-8 usando `TextEncoder` quando disponível e fallback manual com suporte completo a pares substitutos (`0xD800..0xDBFF`).
- **Contrato / forma correta de chamar:** `(str)` → `Uint8Array`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1859-L1860`.
- **Auditoria de engenharia:** Trata corretamente sequências de 1, 2, 3 e 4 bytes (emojis usados nos títulos do relatório Excel) mesmo sem `TextEncoder`.
- **Confronto com upstream:** Encoding Standard (`TextEncoder`) + UTF-8 (RFC 3629).

### `_netwatchZipStore()` (`src/modules/netwatch.js:L1834-L1918`) — Nota: S
- **O que faz e papel arquitetural:** Empacota array `{ name, data }` em container ZIP método Store (0, sem compressão) válido com flag UTF-8 (`0x0800`), CRC-32, Local File Headers, Central Directory e EOCD em `Uint8Array` único.
- **Contrato / forma correta de chamar:** `(entries)` array de `{ name: string, data: string }` → `Uint8Array`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2286`.
- **Auditoria de engenharia:** Zero dependências externas (excelente para orçamento de flash OpenWrt). Faz cache da tabela CRC-32 em `this._netwatchCrcTable`, pré-calcula tamanho exato do buffer (`offset + cdSize + 22`) evitando realocações, e usa `DataView` little-endian conforme especificação PKZIP.
- **Confronto com upstream:** PKWARE APPNOTE ZIP (Local Header `0x04034B50`, Central Dir `0x02014B50`, EOCD `0x06054B50`, General Purpose Bit 11 UTF-8 `0x0800`).

### `_netwatchZipStore > crc32()` (`src/modules/netwatch.js:L1846-L1850`) — Nota: S
- **O que faz e papel arquitetural:** Calcula o checksum IEEE 802.3 CRC-32 (polinômio refletido `0xEDB88320`) de um `Uint8Array` usando a lookup table de 256 entradas.
- **Contrato / forma correta de chamar:** `(u8)` `Uint8Array` → inteiro unsigned 32-bit. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1861`.
- **Auditoria de engenharia:** Implementação canônica, rápida (`O(n)`), sem overflow de sinal graças a `>>> 0`.
- **Confronto com upstream:** ISO 3309 / IEEE 802.3 CRC-32 exigido pelo formato ZIP.

### `_netwatchBuildXlsx()` (`src/modules/netwatch.js:L1919-L2296`) — Nota: A
- **O que faz e papel arquitetural:** Converte o CSV forense retornado por `netwatch-export` + `statusObj` em uma pasta de trabalho Excel `.xlsx` (OOXML) de 3 abas estilizadas (`Resumo`, `Incidentes de Queda`, `Série Temporal 1s`), montada em memória via `_netwatchZipStore`.
- **Contrato / forma correta de chamar:** `(csvText, statusObj)` → `Uint8Array` `.xlsx`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2307`.
- **Auditoria de engenharia:** Arquitetura sólida sem dependências de terceiros; usa exclusivamente `t="inlineStr"` (células literais, não fórmulas `<f>` — **sem vulnerabilidade de CSV/Excel Formula Injection**). Único ponto de atenção (`L6B-P2-308`): todos os títulos de abas, cabeçalhos, descrições e o regex de detecção de seção do CSV (`INCIDENTES DE QUEDA`, `SERIE TEMPORAL`) estão hardcoded em PT-BR sem `_t()`.
- **Confronto com upstream:** ECMA-376 SpreadsheetML (OOXML) + `Blob` / `URL.createObjectURL` (`https://developer.mozilla.org/en-US/docs/Web/API/URL/createObjectURL_static`).
- **Sugestão:** Passar rótulos visuais das abas por `_t()` (mantendo invariantes os marcadores de comentário `#` emitidos pelo backend `netwatch.sh`). Impacto: consistência i18n em `en`/`es`.

### `_netwatchBuildXlsx > colRef()` (`src/modules/netwatch.js:L1956-L1965`) — Nota: S
- **O que faz e papel arquitetural:** Converte índice de coluna zero-based (`0 → A`, `25 → Z`, `26 → AA`) para referência de coluna Excel.
- **Contrato / forma correta de chamar:** `(idx0)` inteiro `>= 0` → `string`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1967,L1975`.
- **Auditoria de engenharia:** Algoritmo bijetivo base-26 exato, sem bugs de borda em múltiplos de 26.
- **Confronto com upstream:** Notação A1 ECMA-376.

### `_netwatchBuildXlsx > cellStr()` (`src/modules/netwatch.js:L1966-L1969`) — Nota: S
- **O que faz e papel arquitetural:** Emite elemento XML `<c ... t="inlineStr">` com valor escapado por `_netwatchXmlEsc` e `xml:space="preserve"`.
- **Contrato / forma correta de chamar:** `(r, c, val, styleIdx)` → fragmento XML. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L1973,L2044-L2164`.
- **Auditoria de engenharia:** Seguro contra injeção XML e injeção de fórmulas em planilhas (tipo `inlineStr` nunca é avaliado como fórmula pelo Excel/Calc).
- **Confronto com upstream:** ECMA-376 Part 1 §18.3.1.4 (`c` element, `ST_CellType="inlineStr"`).

### `_netwatchBuildXlsx > cellNum()` (`src/modules/netwatch.js:L1970-L1976`) — Nota: S
- **O que faz e papel arquitetural:** Emite célula numérica `<c><v>n</v></c>` quando `val` é finito, ou faz fallback seguro para `cellStr` (`'—'` ou `fallbackStr`).
- **Contrato / forma correta de chamar:** `(r, c, val, styleIdx, fallbackStr)` → fragmento XML. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2062-L2162`.
- **Auditoria de engenharia:** Trata corretamente `''`, `null`, `undefined`, `NaN` e `Infinity` (evitando XML inválido no Excel).
- **Confronto com upstream:** ECMA-376 Part 1 §18.3.1.4 (`v` numeric value).

### `_netwatchBuildXlsx > codeStyle()` (`src/modules/netwatch.js:L1977-L1982`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia códigos de diagnóstico NetWatch (`HEALTHY`, `ISP_OUTAGE`, `ONT_GATEWAY_DOWN`, `LOCAL_LINK_FLAP`, `PPPOE_SESSION_RESET`, `IDLE`, `NO_DATA` e demais códigos de alerta) para índice de estilo `cellXfs` (verde `11`, vermelho `9`, neutro `20`, âmbar `10`).
- **Contrato / forma correta de chamar:** `(code)` → inteiro de estilo válido (`0..21`). Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2055,L2061,L2080,L2136`.
- **Auditoria de engenharia:** Todos os índices retornados (`9, 10, 11, 20`) existem dentro dos 22 `<xf>` definidos em `stylesXml` (`L2257-L2280`).
- **Confronto com upstream:** ECMA-376 Stylesheet `cellXfs`.

### `_netwatchBuildXlsx > codeDesc()` (`src/modules/netwatch.js:L1983-L1998`) — Nota: A
- **O que faz e papel arquitetural:** Traduz os 11 códigos técnicos de incidente (`ISP_OUTAGE`, `ONT_GATEWAY_DOWN`, `LOCAL_LINK_FLAP`, `PPPOE_SESSION_RESET`, `UDP_THROTTLE_CGNAT`, `LOCAL_BUFFERBLOAT`, `ROUTE_SHIFT`, `TARGET_ONLY`, `DEGRADED`, `HEALTHY`, `IDLE`) para descrição legível em português na planilha.
- **Contrato / forma correta de chamar:** `(code)` → `string`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2056,L2062,L2081,L2137`.
- **Auditoria de engenharia:** Cobre todos os códigos emitidos por `ark-netwatchd.uc` com fallback seguro. Único detalhe (`L6B-P2-308`): mapa de textos sem `_t()`.
- **Confronto com upstream:** N/A (taxonomia interna NetWatch).
- **Sugestão:** Envolver os valores do mapa em `_t()`. Impacto: relatórios traduzidos em `en`/`es`.

### `_netwatchBuildXlsx > buildSheet()` (`src/modules/netwatch.js:L1999-L2018`) — Nota: S
- **O que faz e papel arquitetural:** Monta o documento XML completo de uma `<worksheet>` OOXML (larguras `<cols>`, painel congelado `ySplit="1"`, `<sheetData>`, `<autoFilter>` e `<mergeCells>`).
- **Contrato / forma correta de chamar:** `(opts)` objeto `{ widths, freezeTop, selected, autoFilter, merges, rowsXml }` → string XML. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2070,L2127,L2172`.
- **Auditoria de engenharia:** Ordem exata dos elementos filhos exigida pelo XSD do SpreadsheetML (`sheetViews`, `sheetFormatPr`, `cols`, `sheetData`, `autoFilter`, `mergeCells`), evitando o alerta "Excel encontrou conteúdo ilegível".
- **Confronto com upstream:** ECMA-376 Part 1 §18.3.1.99 (`worksheet` element sequence).

### `_netwatchExportCsv()` (`src/modules/netwatch.js:L2297-L2326`) — Nota: B
- **O que faz e papel arquitetural:** Chama `netwatch-export`, gera o `.xlsx` via `_netwatchBuildXlsx`, dispara download via `Blob` + `URL.createObjectURL` e agenda `revokeObjectURL` após 1s.
- **Contrato / forma correta de chamar:** `(btn)`. RPC: `['netwatch-export']` (`netwatch.sh:L2118`).
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2658`.
- **Auditoria de engenharia:** Bom gerenciamento de ciclo de vida do Blob URL (`revokeObjectURL` após 1s, evita memory leak) e reabilitação do botão em `.finally()`. Porém omite checagem explícita `if (r.code)` em L2301 antes de ler `r.stdout`: se `netwatch-export` retornar erro != 0 mas escrever mensagem no stdout, gerará um `.xlsx` vazio com notificação verde de sucesso; também falta `_t()` nas notificações (`L6B-P2-308`).
- **Confronto com upstream:** `URL.createObjectURL()` (`https://developer.mozilla.org/en-US/docs/Web/API/URL/createObjectURL_static`), `LuCI.fs.exec` (`fs.js:L268`).
- **Sugestão:**
```js
// Antes (src/modules/netwatch.js:L2300-L2302)
return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-export']).then(function(r) {
	const csv = r.stdout || '';
	if (!csv) throw new Error('Sem dados coletados para exportar.');

// Depois
return fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-export']).then(function(r) {
	if (r.code) throw new Error((r.stderr || r.stdout || '').trim() || _t('Falha ao exportar dados do NetWatch.'));
	const csv = r.stdout || '';
	if (!csv) throw new Error(_t('Sem dados coletados para exportar.'));
```
Impacto: impede geração de planilha vazia/falso positivo em erro de backend.

### `_netwatchExportCsv > pad()` (`src/modules/netwatch.js:L2311`) — Nota: S
- **O que faz e papel arquitetural:** Zero-padding de 2 dígitos para montar o timestamp `YYYY-MM-DD_HH-MM` do nome de arquivo `.xlsx`.
- **Contrato / forma correta de chamar:** `(n)` → `string`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2312`.
- **Auditoria de engenharia:** Pura e segura; gera nome de arquivo sem caracteres inválidos em Windows/macOS/Linux.
- **Confronto com upstream:** N/A.

### `openNetwatchConfigModal()` (`src/modules/netwatch.js:L2327-L2486`) — Nota: B
- **O que faz e papel arquitetural:** Abre modal para editar lista de até 8 alvos (IP/domínio, apelido, protocolo ICMP/UDP, porta UDP), toggle de Gateway/ONT automático, traceroute em quedas e política de retenção (`auto`/`ram`/`persist`).
- **Contrato / forma correta de chamar:** `this.openNetwatchConfigModal()`. Sem argumentos; lê `this._netwatchLastStatus`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2607`.
- **Auditoria de engenharia:** `ui.showModal` recebe título literal estático (seguro). Os campos usam `min-height:40px` (bom touch target). Porém: (1) o botão inline `Cancelar` (`L2482`: `click: function() { ui.hideModal(); }`) e o pós-save (`L2441`) chamam `ui.hideModal()` diretamente em vez de `closeModal()` (`formatters.js:L576`), pulando limpeza de `modal-open` e `ArkTheme.restoreScroll()` (**`L6B-P1-309`**); (2) ausência de `_t()` em todos os rótulos (`L6B-P2-308`).
- **Confronto com upstream:** `LuCI.ui.showModal` (`ui.js:L3956`) e `formatters.js:L576` (`closeModal`).
- **Sugestão:** Substituir `ui.hideModal()` em `L2441` e `L2482` por `closeModal()`. Impacto: evita travamento de scroll no mobile após fechar o modal.

### `openNetwatchConfigModal > renderRows()` (`src/modules/netwatch.js:L2336-L2371`) — Nota: A
- **O que faz e papel arquitetural:** Reconstrói o grid de linhas editáveis de alvos dentro de `listWrap` usando `replaceChildren`.
- **Contrato / forma correta de chamar:** `renderRows()` (closure sobre `targets` e `listWrap`). Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2365,L2372,L2384,L2397`.
- **Auditoria de engenharia:** Seguro contra XSS (usa atributos `value` em `<input>` e `[texto]` em `<option>`). Desabilita `portInp` quando `proto === 'icmp'` e desabilita `Remover` quando `targets.length <= 1`. Ponto menor: `replaceChildren` recria os inputs ao adicionar/remover, o que é leve para `<= 8` itens.
- **Confronto com upstream:** `Element.replaceChildren` + `LuCI.dom`.
- **Sugestão:** Adicionar `aria-label` nos inputs `hostInp`, `lblInp`, `protoSel` e `portInp` (e envolver placeholders em `_t()`). Impacto: acessibilidade para leitores de tela.

### `openNetwatchConfigModal > click [Remover]` (`src/modules/netwatch.js:L2362-L2366`) — Nota: S
- **O que faz e papel arquitetural:** Remove o alvo no índice `idx` mantendo sempre pelo menos 1 alvo na lista e re-renderiza as linhas.
- **Contrato / forma correta de chamar:** Handler `click` em `delBtn`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2362`.
- **Auditoria de engenharia:** Guarda redundante `if (targets.length <= 1) return;` além do atributo `disabled`. Seguro e sem efeitos colaterais fora do modal.
- **Confronto com upstream:** N/A.

### `openNetwatchConfigModal > click [Adicionar]` (`src/modules/netwatch.js:L2378-L2385`) — Nota: A
- **O que faz e papel arquitetural:** Insere novo alvo vazio (`{ host: '', label: '', proto: 'both', port: 53 }`) respeitando o limite máximo de 8 alvos e re-renderiza.
- **Contrato / forma correta de chamar:** Handler `click` em `addBtn`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2378`.
- **Auditoria de engenharia:** Limite `8` alinhado ao limite do backend `netwatch.sh` (proteção de CPU em sondas 1s). Único ponto menor: notificação sem `_t()`.
- **Confronto com upstream:** N/A.
- **Sugestão:** Envolver mensagem de aviso em `_t()`. Impacto: i18n.

### `openNetwatchConfigModal > click [Restaurar]` (`src/modules/netwatch.js:L2392-L2398`) — Nota: S
- **O que faz e papel arquitetural:** Restaura no formulário a lista padrão (`1.1.1.1` Cloudflare + `8.8.8.8` Google DNS, ambos `both:53`) sem salvar imediatamente no roteador.
- **Contrato / forma correta de chamar:** Handler `click` em `resetBtn`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2392`.
- **Auditoria de engenharia:** Reversível até o clique em Salvar; limpa e repõe in-place com `targets.splice(0, targets.length, ...)`.
- **Confronto com upstream:** N/A.

### `openNetwatchConfigModal > click [Salvar]` (`src/modules/netwatch.js:L2421-L2449`) — Nota: B
- **O que faz e papel arquitetural:** Filtra alvos preenchidos, serializa via `_netwatchSerializeTargets` e envia `netwatch-config-set` com `targets`, `auto_gateway`, `on_drop_traceroute` e `storage_policy`.
- **Contrato / forma correta de chamar:** Handler `click` em `saveBtn`. RPC: `['netwatch-config-set', 'targets=...', 'auto_gateway=0|1', 'on_drop_traceroute=0|1', 'storage_policy=auto|ram|persist']` — conferido 1:1 com `netwatch.sh:L1813-L1895`.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2421`.
- **Auditoria de engenharia:** Excelente: verifica `if (r.code)` (L2437), trata `.catch()`, e restaura `saveBtn` em `.finally()`. Porém chama `ui.hideModal()` (L2441) em vez de `closeModal()` (`L6B-P1-309`) e não valida formato de host no client (depende apenas do erro do backend).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `netwatch.sh:L1813-L1895`.
- **Sugestão:** Trocar `ui.hideModal()` em L2441 por `closeModal()` e envolver mensagens em `_t()`. Impacto: restauração consistente de scroll no mobile.

### `openNetwatchFullModal()` (`src/modules/netwatch.js:L2487-L2516`) — Nota: C
- **O que faz e papel arquitetural:** Abre modal ampliado exibindo simultaneamente linha do tempo 1s, curva de latência ICMP/UDP e curva de jitter a partir de `this._netwatchLastHistory`.
- **Contrato / forma correta de chamar:** `this.openNetwatchFullModal()`. Sem argumentos.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2613`.
- **Auditoria de engenharia:**
  1. **Achado P1 (`L6B-P1-310`):** quando o usuário abre o modal antes de existir histórico em memória (`!hist.points || !hist.points.length`, L2513-L2515), chama `this.refreshNetwatchSummary(this.currentData, true)`, que atualiza apenas os containers do card de fundo (`#ex-netwatch-timeline-wrap`, `#ex-netwatch-chart-wrap`), deixando os 3 gráficos dentro do modal aberto permanentemente presos no estado vazio!
  2. **Achado P1 (`L6B-P1-309`):** botão inline `Fechar` (`L2509`: `click: function() { ui.hideModal(); }`) pula `closeModal()`.
- **Confronto com upstream:** `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js` L3956), `formatters.js:L576`.
- **Sugestão:**
```js
// Antes (src/modules/netwatch.js:L2496-L2515)
this._netwatchRenderTimelineSvg(hist.points || [], inspectEl, hist.slot_sec, hist),
...
if (!hist.points || !hist.points.length) {
	this.refreshNetwatchSummary(this.currentData, true);
}

// Depois: manter containers nomeados e re-renderizar o modal após o fetch
const modalTlWrap = E('div', {}, [this._netwatchRenderTimelineSvg(hist.points || [], inspectEl, hist.slot_sec, hist)]);
const modalLatWrap = E('div', {}, [this._netwatchRenderChartSvg(hist.points || [], 'latency', probeMode, inspectEl, hist.slot_sec, hist)]);
const modalJitWrap = E('div', {}, [this._netwatchRenderChartSvg(hist.points || [], 'jitter', probeMode, inspectEl, hist.slot_sec, hist)]);
...
// No botão Fechar (L2509): click: function() { closeModal(); }
if (!hist.points || !hist.points.length) {
	const self = this;
	this.refreshNetwatchSummary(this.currentData, true).then(function() {
		const h2 = self._netwatchLastHistory || { points: [] };
		const pm2 = (self._netwatchLastStatus && self._netwatchLastStatus.probe_mode) || probeMode;
		if (!document.body.contains(modalTlWrap)) return;
		modalTlWrap.replaceChildren(self._netwatchRenderTimelineSvg(h2.points || [], inspectEl, h2.slot_sec, h2));
		modalLatWrap.replaceChildren(self._netwatchRenderChartSvg(h2.points || [], 'latency', pm2, inspectEl, h2.slot_sec, h2));
		modalJitWrap.replaceChildren(self._netwatchRenderChartSvg(h2.points || [], 'jitter', pm2, inspectEl, h2.slot_sec, h2));
	});
}
```
Impacto: gráficos do modal passam a preencher assim que o histórico chega e o modal fecha restaurando scroll corretamente.

### `netwatchCard()` (`src/modules/netwatch.js:L2517-L2756`) — Nota: D
- **O que faz e papel arquitetural:** Constrói o card colapsável "Monitor de Estabilidade da Internet & Servidores", controles de duração/sonda/WAN, tabela de alvos, gráficos SVG, tabela forense de incidentes e agenda o primeiro fetch.
- **Contrato / forma correta de chamar:** `(data)` com `equipeDashboardConfig` e interfaces WAN → `HTMLElement` `<section>`. RPCs inline: `netwatch-config-set` (`L2575`), `netwatch-clear` (`L2646`), além do boot `refreshNetwatchSummary(data, true)` (`L2753`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L1318`.
- **Auditoria de engenharia:** Reúne 3 problemas importantes:
  1. **Achado P0 (`L6B-P0-310`) no listener `probeModeSel.addEventListener('change', ...)` (`L2572-L2583`):** não verifica `if (r.code)` e não possui `.catch()`! Em caso de erro do `netwatch-config-set`, exibe notificação verde `'Modo alterado...'`, corrompe `_netwatchLastStatus` com `{}` e gera `UnhandledPromiseRejection` se a promessa rejeitar (sem reverter `probeModeSel.value`).
  2. **Achado P1 (`L6B-P1-301`) no boot eager (`L2752-L2754`):** `window.setTimeout(..., 120)` chama `refreshNetwatchSummary(data, true)` com `forceHistory=true` incondicionalmente 120ms após renderizar a página — disparando 2 forks `/bin/sh` (`netwatch-status` + `netwatch-history`) mesmo quando o acordeão do card está recolhido!
  3. **Achado P2 (`L6B-P2-308`):** todo o card (títulos, headers de tabela, selects, legendas, banner) não usa `_t()`.
  - *Handler inline L2716* (`click: function() { self._netwatchCopyIspReport(); }`): apenas delega ao método de cópia (sujeito a `L6B-P2-303`).
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`), `setupCardAccordion` (`src/core/formatters.js`).
- **Sugestão:**
```js
// Antes (src/modules/netwatch.js:L2572-L2583)
probeModeSel.addEventListener('change', function() {
	const val = probeModeSel.value;
	probeModeSel.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-config-set', 'probe_mode=' + val]).then(function(r) {
		let nextSt = {};
		try { nextSt = JSON.parse(r.stdout || '{}'); } catch(e) {}
		self._netwatchRenderDashboardState(nextSt, null);
		ui.addNotification(null, E('p', {}, [val === 'icmp' ? 'Modo alterado para Ping Simples (ICMP 1s).' : 'Modo alterado para ICMP + UDP simultâneo (1s).']), 'info');
	}).finally(function() {
		probeModeSel.disabled = false;
	});
});

// Depois
probeModeSel.addEventListener('change', function() {
	const prev = (self._netwatchLastStatus && self._netwatchLastStatus.probe_mode) || initialProbeMode;
	const val = probeModeSel.value;
	probeModeSel.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-config-set', 'probe_mode=' + val]).then(function(r) {
		if (r.code) throw new Error((r.stderr || '').trim() || _t('Falha ao alterar tipo de sonda'));
		const nextSt = JSON.parse(r.stdout || '{}');
		self._netwatchRenderDashboardState(nextSt, null);
		ui.addNotification(null, E('p', {}, [val === 'icmp' ? _t('Modo alterado para Ping Simples (ICMP 1s).') : _t('Modo alterado para ICMP + UDP simultâneo (1s).')]), 'info');
	}).catch(function(e) {
		probeModeSel.value = prev;
		ui.addNotification(null, E('p', {}, [_t('Erro ao alterar tipo de sonda: ') + (e.message || e)]), 'danger');
	}).finally(function() {
		probeModeSel.disabled = false;
	});
});
// E em L2752-L2754: passar forceHistory = !card.classList.contains('is-collapsed')
```
Impacto: elimina falso positivo/rejeição não tratada no `probeModeSel` e corta 1 fork desnecessário no boot quando o card está recolhido.

### `netwatchCard > click [toggleBtn]` (`src/modules/netwatch.js:L2595`) — Nota: S
- **O que faz e papel arquitetural:** Delega o clique de Iniciar/Parar monitoramento para `self._netwatchToggleMonitoring(toggleBtn)`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2595`.
- **Auditoria de engenharia:** Delegação limpa (defeito `L6B-P0-310` reside no método destino `_netwatchToggleMonitoring`).
- **Confronto com upstream:** `LuCI.dom` event binding.

### `netwatchCard > click [probeBtn]` (`src/modules/netwatch.js:L2601`) — Nota: S
- **O que faz e papel arquitetural:** Delega o clique de sonda única para `self._netwatchProbeOnce(probeBtn)`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2601`.
- **Auditoria de engenharia:** Delegação limpa (defeito `L6B-P0-310` reside no método destino `_netwatchProbeOnce`).
- **Confronto com upstream:** `LuCI.dom` event binding.

### `netwatchCard > click [cfgBtn]` (`src/modules/netwatch.js:L2607`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal de configuração de endereços e sondas (`self.openNetwatchConfigModal()`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2607`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom` event binding.

### `netwatchCard > click [fullBtn]` (`src/modules/netwatch.js:L2613`) — Nota: S
- **O que faz e papel arquitetural:** Abre o modal ampliado de gráficos (`self.openNetwatchFullModal()`).
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2613`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom` event binding.

### `netwatchCard > click [chartModeBtn]` (`src/modules/netwatch.js:L2634-L2638`) — Nota: A
- **O que faz e papel arquitetural:** Alterna o gráfico principal entre `'latency'` e `'jitter'`, atualiza o texto do botão e re-renderiza o estado em cache.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2634`.
- **Auditoria de engenharia:** Rápido e sem chamadas de rede; falta `_t()` nos textos do botão (`L6B-P2-308`).
- **Confronto com upstream:** N/A.
- **Sugestão:** Aplicar `_t()` em ambos os rótulos de alternância. Impacto: i18n.

### `netwatchCard > click [clearBtn]` (`src/modules/netwatch.js:L2644-L2652`) — Nota: D
- **O que faz e papel arquitetural:** Apaga permanentemente todo o histórico e registros forenses de incidentes (`netwatch-clear`, que limpa RAM + `snapshot.tar.gz` persistente em `netwatch.sh:L1963-L1975`).
- **Contrato / forma correta de chamar:** Handler `click`. RPC: `['netwatch-clear']` (`netwatch.sh:L2113`).
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2644`.
- **Auditoria de engenharia:** Dois achados simultâneos:
  1. **Achado P0 (`L6B-P0-310`):** omite `if (r.code)` e não possui `.catch()`! Se `netwatch-clear` falhar, limpa a tela localmente (`{ points: [], outages: [] }`) e exibe notificação verde de sucesso, além de poder causar `UnhandledPromiseRejection`.
  2. **Achado P1 (`L6B-P1-307`):** ação destrutiva irreversível (remove provas forenses para reclamação na operadora/Anatel) executada em 1 clique sem modal de confirmação!
- **Confronto com upstream:** `LuCI.fs.exec` (`https://openwrt.github.io/luci/jsapi/luci/fs`), `LuCI.ui.showModal` (`https://openwrt.github.io/luci/jsapi/luci/ui`), `netwatch.sh:L1963-L1975`.
- **Sugestão:**
```js
// Antes (src/modules/netwatch.js:L2644-L2652)
click: function() {
	clearBtn.disabled = true;
	fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-clear']).then(function(r) {
		let st = {};
		try { st = JSON.parse(r.stdout || '{}'); } catch(e) {}
		self._netwatchRenderDashboardState(st, { points: [], outages: [] });
		ui.addNotification(null, E('p', {}, ['Histórico e incidentes do monitor limpos com sucesso.']), 'info');
	}).finally(function() { clearBtn.disabled = false; });
}

// Depois: modal de confirmação + verificação de r.code + .catch()
click: function() {
	ui.showModal([_t('Limpar histórico do NetWatch?')], [
		E('p', {}, [_t('Esta ação apagará permanentemente as séries temporais e o registro forense de quedas (inclusive backup persistente).')]),
		E('div', { class: 'right', style: 'display:flex;gap:8px;justify-content:flex-end;margin-top:12px;' }, [
			E('button', { type: 'button', class: 'btn cbi-button cbi-button-neutral', click: function() { closeModal(); } }, [_t('Cancelar')]),
			E('button', { type: 'button', class: 'btn cbi-button cbi-button-negative', click: function() {
				closeModal();
				clearBtn.disabled = true;
				fs.exec('/usr/sbin/equipe-dashboard-control', ['netwatch-clear']).then(function(r) {
					if (r.code) throw new Error((r.stderr || '').trim() || _t('Falha ao limpar dados'));
					const st = JSON.parse(r.stdout || '{}');
					self._netwatchRenderDashboardState(st, { points: [], outages: [] });
					ui.addNotification(null, E('p', {}, [_t('Histórico e incidentes do monitor limpos com sucesso.')]), 'info');
				}).catch(function(e) {
					ui.addNotification(null, E('p', {}, [_t('Erro ao limpar histórico: ') + (e.message || e)]), 'danger');
				}).finally(function() { clearBtn.disabled = false; });
			} }, [_t('Confirmar Limpeza')])
		])
	]);
}
```
Impacto: impede perda acidental de histórico forense e elimina falso positivo em falha RPC.

### `netwatchCard > click [csvBtn]` (`src/modules/netwatch.js:L2658`) — Nota: S
- **O que faz e papel arquitetural:** Delega o clique de exportação `.xlsx` para `self._netwatchExportCsv(csvBtn)`.
- **Contrato / forma correta de chamar:** Handler `click`. Sem RPC direta.
- **Chamadores reais e ordem:** `src/modules/netwatch.js:L2658`.
- **Auditoria de engenharia:** Delegação limpa.
- **Confronto com upstream:** `LuCI.dom` event binding.

### `netwatchCard > onToggle()` (`src/modules/netwatch.js:L2747-L2749`) — Nota: A
- **O que faz e papel arquitetural:** Callback disparado pelo `setupCardAccordion` quando o usuário expande o card NetWatch, forçando atualização de status e histórico.
- **Contrato / forma correta de chamar:** `(expanded)` booleano. Sem RPC direta.
- **Chamadores reais e ordem:** `src/core/formatters.js` (`setupCardAccordion` via `src/modules/netwatch.js:L2747`).
- **Auditoria de engenharia:** Bom uso de lazy-refresh na expansão; ponto de melhoria ligado a `L6B-P1-301`: quando `expanded === false`, deveria chamar `self._netwatchStopFastPoll()` explicitamente para interromper o `setInterval` de 3s sem esperar o próximo tick.
- **Confronto com upstream:** `Window.setInterval` (`https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`).
- **Sugestão:** Adicionar `else self._netwatchStopFastPoll();` em L2748. Impacto: cessa imediatamente os forks de 3s assim que o usuário recolhe o card.

---

## Achados do Lote (Consolidado Parte 3 + Parte 5: 5 arquivos, 287 funções)

*As fichas detalhadas dos arquivos `devices.js` (44/44), `doctor_perf.js` (62/62) e `storage_wol.js` (42/42) residem em `docs/audit/full-v2.2.31/AUDIT_LOTE_6B_parte5.md`, referenciando exatamente os mesmos IDs abaixo.*

| ID | Sev | Arquivo:Linha | Função | Problema | Correção resumida |
|---|---|---|---|---|---|
| `L6B-P0-301` | **P0** | `src/modules/network.js:L270-L276` | `setMwanMode` | Dispara `autowan-policy-set` em fire-and-forget após `mwan <mode>`; com `autowan.enabled=1` e `>=2` WANs, `network.sh:L1724-L1735` chama `mwan balanced\|failover`, sobrescrevendo silenciosamente `balanced_devices` (apagando `dev_pool1`/`dev_pool2`) e `failover_wan2`, além de disputar lock com `fetchData()`. | Encadear `autowan-policy-set` **somente** quando `mode === 'balanced' \|\| mode === 'failover'` e dentro da cadeia `.then()` (ou unificar atualização no handler `mwan`). |
| `L6B-P0-302` | **P0** | `src/modules/network.js:L409-L410` | `isGamerSqmEnabled` | Lê `d.equipeDashboardConfig.sqm` em vez de `values(d.equipeDashboardConfig).sqm` (`callUciGet` retorna `{ values: { ... } }`), tornando a guarda `user_disabled`/`user_removed` (`AL-ARK-021`) código morto e fazendo `syncGamerSqmUi` sobrescrever `capabilities.features.sqm.user_disabled = false`. | Trocar para `const eqCfg = values(d && d.equipeDashboardConfig); const eqSqm = eqCfg.sqm \|\| {};`. |
| `L6B-P0-303` | **P0** | `src/modules/network.js:L1042,L1070` | `editSqmLimits` | `'no-ack-filter'.indexOf('ack-filter') !== -1` retorna `true` (índice 3); com Waveform A+ desligado, `chkAck` abre marcado mesmo com `no-ack-filter` no UCI e reativa `ack-filter` silenciosamente ao salvar (L1670), degradando upload simétrico. | Substituir por `/(?:^\|\s)ack-filter(?:\s\|$)/.test(curEqdisc)`. |
| `L6B-P0-304` | **P0** | `src/modules/network.js:L2889-L2921` | `showLatencyTargetModal > click [saveBtn]` | Mutação prematura de `this.currentData` e `localStorage` antes do RPC, ausência de `if (res.code)` no `.then()` (exibe sucesso verde em erro) e `.catch()` engolindo exceção sem notificação de erro. | Checar `if (res.code) throw ...`, atualizar cache/localStorage apenas após sucesso e notificar erro no `.catch()`. |
| `L6B-P0-305` | **P0** | `src/modules/doctor_perf.js:L878-L907,L920-L923,L1340-L1345` | `systemPerfCard > savePerf` | Rollback corrompido quando `system-perf-save` falha: (a) em `isNegated=true` (`speedify_encryption`, L1382-L1385), `inputEl.checked = !val` mantém checkbox preso no estado que falhou; (b) em `ram_trim_interval` (string `'1h'..'24h'/'0'`), `self.perfState[key] = !val` corrompe o estado para `false` e não reverte `trimSelect.value`. | Passar `prevVal` e `isNegated` ao `savePerf`, restaurando `self.perfState[key] = prevVal` e `inputEl.checked` / `trimSelect.value` corretamente no `.catch()`. |
| `L6B-P0-306` | **P0** | `src/modules/storage_wol.js:L197-L228` | `openKsmbdFormatConfirmModal` | Corrida no token single-use `format-prepare` (`storage_wol.sh:L747-L763`): `formatBtn` destrava apenas digitando `'SIM'` sem aguardar `formatToken` (e `format-prepare` aciona trava global de mutação em `formatters.js:L288`); além disso, o backend apaga o token na 1ª tentativa, quebrando qualquer retry sem reemitir `format-prepare`. | Aguardar `formatToken` válido antes de habilitar `formatBtn`, adicionar `format-prepare` na lista read-only de `classifyArkMutation` e reemitir token em caso de erro recuperável. |
| `L6B-P0-307` | **P0** | `src/modules/storage_wol.js:L974-L982` | `triggerWolWake` | Escreve `btnEl.textContent = '✅ Pacote Enviado!'` e agenda `setTimeout(2500)` **antes** de `if (r.code) throw new Error(...)` (L980)! Em falha (ex.: `etherwake` ausente, exit 3), o timer continua ativo e sobrescreve o botão depois, além de corromper `'⚡ Disparar Magic Packet Agora'` (L1101) para `'⚡ Acordar (Wake)'`. | Mover feedback positivo + timer para **depois** de `if (r.code) throw ...` e restaurar `origLabel` salvo antes do clique. |
| `L6B-P0-308` | **P0** | `src/modules/devices.js:L1956,L1995` | `configureDevice` | Quebra de contrato IPv4 em dispositivos IPv6-only/sem IPv4: (a) L1956 envia `'IPv6 Puro'` ou endereço IPv6 como `$4` para `wol-target-save`, falhando `storage_wol.sh:L836-L837` (`"Endereco IPv4 invalido"`); (b) L1995 envia `'—'`/IPv6 como `$5` em `device-save` (`automatic`), impedindo o fallback `[ -z "$ip" ]` de `devices.sh:L2125` quando `wan_route !== 'default'`. | Validar IPv4 com `/^(?:\d{1,3}\.){3}\d{1,3}$/` antes de passar a `wol-target-save` e `device-save` (enviando `''` quando não houver IPv4 válido). |
| `L6B-P0-309` | **P0** | `src/modules/network.js:L1966-L1976` | `editWan > click [deleteProfileBtn]` | Ausência de `if (r.code)` em `pppoe-profile-delete`: erro de backend (exit 2/3, stdout vazio) parseia `{}`, zera `savedProfiles = []`, exibe toast verde `'Perfil PPPoE excluído.'` e deixa `deleteProfileBtn` travado desabilitado. | Checar `if (r.code) throw ...`, tratar `.catch()` e restaurar estado do botão em `.finally()`. |
| `L6B-P0-310` | **P0** | `src/modules/netwatch.js:L1696,L1713,L1726,L2575,L2646`; `src/modules/storage_wol.js:L72,L420,L544,L1142` | `_netwatchToggleMonitoring`, `_netwatchProbeOnce`, `netwatchCard`, `ksmbdCard`, `openKsmbdModal`, `openWolModal` | Ausência sistemática de `if (r.code)` (e ausência de `.catch()` em `netwatch.js:L2575,L2646` e `storage_wol.js:L72,L420,L544,L1142`), exibindo sucesso verde em falha de backend, corrompendo `_netwatchLastStatus` com `{}` e deixando `kaInput.checked` dessincronizado em erro. | Validar `if (r.code) throw new Error(r.stderr \|\| ...)` e encadear `.catch()` (com reversão de checkbox quando aplicável) em todos os 9 pontos. |
| `L6B-P0-311` | **P0** | `src/modules/doctor_perf.js:L1675-L1684,L1702-L1711` | `runDoctorAudit`, `runDoctorFix` | Ausência de `if (r.code)` em `doctor-run` e `doctor-fix`: erro de backend com stdout vazio parseia `{}`, sobrescreve `self.currentData.doctorStatus = {}` (apagando diagnóstico anterior) e exibe sucesso verde (`0 reparos com sucesso`). | Checar `if (r.code) throw new Error((r.stderr \|\| r.stdout \|\| '').trim() \|\| ...)` antes de `JSON.parse` e só atualizar `doctorStatus` se houver payload válido. |
| `L6B-P1-301` | **P1** | `src/modules/netwatch.js:L1409-L1428,L1659-L1690,L2752-L2754` | `_netwatchEnsureFastPoll`, `refreshNetwatchSummary`, `netwatchCard` | `window.setInterval(..., 3000)` dispara 2 forks `/bin/sh` sem fast-path cache a cada 3s (`40 forks/min`) com `forceHistory=true`, ignorando `document.hidden`, `isPollingSuppressed()` e `LuCI.poll.stop()` (entra em loop infinito de 403 após expiração de sessão); boot ainda faz 2 forks em 120ms mesmo colapsado. | Checar `document.hidden \|\| isPollingSuppressed()`, parar timer em 403/recolhimento, usar `poll.add` ou intervalo `>= 5s` e evitar `forceHistory=true` no boot quando colapsado. |
| `L6B-P1-302` | **P1** | `src/modules/storage_wol.js:L109,L293-L297,L905,L997-L1001` | `ksmbdCard`, `openKsmbdModal`, `wolCard`, `openWolModal` | Duplicação de forks `/bin/sh` (`ksmbd-status` ×2 ao abrir modal e ×3 após cada ação; `wol-status` ×2 ao abrir modal e ×3 após cada ação) mais forks incondicionais em 250ms/350ms no boot mesmo com cards recolhidos ou pacotes não instalados. | Reaproveitar payload já recebido para atualizar o resumo do card sem disparar `refresh*CardSummary()` em paralelo e condicionar boot fetch à presença da feature/expansão. |
| `L6B-P1-303` | **P1** | `src/modules/network.js:L2315-L2325,L2458` | `editWan > doApply` | Handler de salvar chama `doApply()` sem passar `ev` (handler externo omite parâmetro), deixando `btn === undefined` — o botão Salvar nunca desabilita nem mostra `'Salvando internet…'`. | Passar `ev` explicitamente (`click: function(ev) { ... doApply(ev); }`) ou referenciar `saveBtn` diretamente. |
| `L6B-P1-304` | **P1** | `src/modules/network.js:L2463,L2503` | `showPppoeLogsModal > fetchLogs` | Ignora o parâmetro `iface` ao invocar `['pppoe-log', lines]`, embora `network.sh:L2642-L2648` aceite `['pppoe-log', iface, lines]`, misturando logs de todas as WANs em Multi-WAN. | Passar `iface ? ['pppoe-log', iface, lines] : ['pppoe-log', lines]`. |
| `L6B-P1-305` | **P1** | `src/modules/network.js:L2755-L2858` | `showLatencyTargetModal > click [testBtn]` | Dispara até `8 × N_WANs` (16+ em Dual-WAN) processos `/bin/ping` em `Promise.all` simultâneo sem cap de concorrência, não valida `customVal` (regex existe apenas em `saveBtn`) e trava `liveResultBox` em `'Disparando ping…'` quando todos os pings falham (`bestResult === null`). | Limitar concorrência (máx. 2-3 pings simultâneos), validar `customVal` com a mesma regex de `saveBtn` e renderizar mensagem de falha quando `bestResult === null`. |
| `L6B-P1-306` | **P1** | `src/modules/devices.js:L732-L896` | `renderDevices` | (a) Badge `🎯 DMZ Ativa` existe no ramo in-place (L771-L773) mas falta completamente no ramo full-render (L842-L848); (b) ramo in-place retorna em L811 sem atualizar `this.devices = devices` (L896), e os botões `Configurar` (L888) preservam closure `d` obsoleta do 1º render (IP/hostname/banda desatualizados ao abrir modal). | Unificar badge DMZ nos dois ramos, atualizar `this.devices = devices` no ramo in-place e buscar o registro atual por MAC (`self.devices.find(...)`) no clique de `Configurar`. |
| `L6B-P1-307` | **P1** | `src/modules/netwatch.js:L2644`; `src/modules/storage_wol.js:L391,L676`; `src/modules/network.js:L1960`; `src/modules/doctor_perf.js:L825,L850` | `netwatchCard`, `openKsmbdModal`, `editWan`, `systemPerfCard` | Ações destrutivas ou estruturais disparadas em 1 clique sem modal de confirmação (`netwatch-clear`, `ksmbd-user-action delete`, `ksmbd-control disable`, `pppoe-profile-delete`, `system-storage-purge`, `system-hardware-auto-tune`). | Exigir modal de confirmação explícito (padrão `ui.showModal` + `closeModal()`) antes de executar cada ação. |
| `L6B-P1-308` | **P1** | `src/modules/storage_wol.js:L230`; `src/modules/network.js:L2312,L2409,L2624` | `openKsmbdFormatConfirmModal`, `editWan`, `showLatencyTargetModal` | Strings compostas com dados dinâmicos (`disk.device`, `wanLabel`, `w.label`) passadas diretamente como string para `ui.showModal(title, ...)` — sink `h4.innerHTML` no LuCI (`ui.js:L3962`). | Passar título sempre como array `[title]` (`createTextNode` em `luci.js:L1325`). |
| `L6B-P1-309` | **P1** | `src/modules/devices.js:L2010,L2018`; `src/modules/doctor_perf.js:L24,L48,L62,L84,L511,L531,L722,L1647`; `src/modules/network.js:L2619`; `src/modules/netwatch.js:L2441,L2482,L2509` | `configureDevice`, `showHighRamZramConfirmModal`, `showLowEndMipsZramConfirmModal`, `openDnsTurboModal`, `openNetworkCapacityModal`, `showDoctorModal`, `showPppoeLogsModal`, `openNetwatchConfigModal`, `openNetwatchFullModal` | Shadowing local `const closeModal = function() { ui.hideModal(); };` (`doctor_perf.js:L531`) e chamadas diretas a `ui.hideModal()` pulam o `closeModal()` global (`formatters.js:L576`), não removendo classe `modal-open` nem chamando `ArkTheme.restoreScroll()`. | Remover o shadowing em `doctor_perf.js:L531` e substituir todas as chamadas diretas a `ui.hideModal()` por `closeModal()`. |
| `L6B-P1-310` | **P1** | `src/modules/netwatch.js:L2487-L2516` | `openNetwatchFullModal` | Quando aberto com `hist.points` vazio, chama `refreshNetwatchSummary(this.currentData, true)` que só atualiza o card de fundo, deixando os 3 gráficos dentro do modal permanentemente vazios. | Encapsular os 3 SVGs em wrappers locais e re-renderizá-los no `.then()` após checar `document.body.contains(...)`. |
| `L6B-P1-311` | **P1** | `src/modules/network.js:L372` | `toggleIgmp` | Expressão `res.igmp_snooping === 1 \|\| res.igmp_snooping === true \|\| desired` avalia sempre `true` quando `desired === true`, mascarando resposta real `igmp_snooping: 0` do backend. | Usar `(res.igmp_snooping !== undefined) ? (res.igmp_snooping === 1 \|\| res.igmp_snooping === true) : desired`. |
| `L6B-P1-312` | **P1** | `src/modules/network.js:L937,L1731` | `editSqmLimits`, `editWan` | Cadeias `fs.exec(...).then(...)` que abrem modais carecem de `.catch()`, causando `UnhandledPromiseRejection` silencioso sem feedback em falha RPC/rede. | Encadear `.catch(function(err) { ui.addNotification(..., 'danger'); })` em ambas. |
| `L6B-P2-301` | **P2** | `src/modules/doctor_perf.js:L893,L895,L933,L938` | `systemPerfCard` | Logs de depuração `console.log('[PERF_SAVE]...')` e `console.log('[PERF_CLICK]...')` deixados em produção. | Remover os 4 `console.log` (ou condicionar a flag de debug). |
| `L6B-P2-302` | **P2** | `src/modules/devices.js:L9,L688,L870,L1035,L1046,L1118` | `renderDevices`, `updateSecondaryBanner`, `configureDevice` | IP hardcoded de laboratório `192.168.73.1` (rotula qualquer cliente com esse IP como Gateway em modo AP) e placeholder `192.168.73.120`, além de sufixo hardcoded `(.2)` em `updateSecondaryBanner` mesmo quando `srIp` termina em outro octeto. | Derivar `gatewayIp` apenas de UCI/rede real (sem fallback `192.168.73.1`), gerar placeholder a partir da sub-rede LAN atual e extrair o último octeto real de `srIp`. |
| `L6B-P2-303` | **P2** | `src/modules/network.js:L2581-L2585`; `src/modules/netwatch.js:L1758-L1766` | `showPppoeLogsModal`, `_netwatchCopyIspReport` | Lacunas no fallback de clipboard em HTTP: `showPppoeLogsModal` não tem `.catch()` em `writeText()`; `_netwatchCopyIspReport` não possui fallback `textarea` + `execCommand('copy')`. | Extrair helper único de cópia (Clipboard API com `.catch()` → fallback `textarea` + `execCommand('copy')`). |
| `L6B-P2-304` | **P2** | `src/modules/devices.js:L868-L887,L1047-L1052` | `renderDevices`, `updateSecondaryBanner` | Links `target="_blank"` sem `rel="noopener noreferrer"` e montagem de URL inválida `http://—/` ou IPv6 sem colchetes (`http://fe80::1/`) quando `d.ip` não é IPv4. | Adicionar `rel: 'noopener noreferrer'` e só renderizar link HTTP para IPv4 válido (ou formatar IPv6 entre colchetes `[ip]`). |
| `L6B-P2-305` | **P2** | `src/modules/doctor_perf.js:L1670-L1689,L1696-L1717` (`localStorage` em `L1701`) | `runDoctorAudit`, `runDoctorFix` | `localStorage.removeItem` fora de `try/catch` em `L1701` (lança `SecurityError` em navegação privada estrita, abortando `runDoctorFix` antes do RPC) e botão externo chamador (`lifecycle.js:L1132`) nunca reabilitado após sucesso. | Envolver `localStorage.removeItem` em `try/catch` e garantir restauração do botão em `.finally()`. |
| `L6B-P2-306` | **P2** | `src/modules/network.js:L632,L683-L687`; `src/modules/doctor_perf.js:L727,L761,L1422` | `selectSqmEngine`, `openNetworkCapacityModal`, `systemPerfCard` | Pequenos bugs visuais/lógicos: `selectSqmEngine` não restaura `pillEl.textContent` em erro; `network-capacity-save` troca rótulo do botão de `'Salvar Limites'` para `'Salvar configurações'` em erro; `doctor_perf.js:L761` assume `opkg` somente em `ar71xx`/`ath79` (falso no OpenWrt 24.10 ARM/x86); L1422 renderiza `'💡 💡'` duplicado. | Restaurar rótulos originais salvos em variável, detectar gerenciador de pacotes pelo campo real vindo do backend (`capabilities.pkg_mgr`) e remover o emoji duplicado. |
| `L6B-P2-307` | **P2** | `src/modules/network.js:L1303-L1349,L2695-L2715` | `editSqmLimits`, `showLatencyTargetModal` | Gaps de acessibilidade de teclado: `modalBtnCake`/`modalBtnHfsc` (`div[role="button"]`) não tratam `keydown` (`Enter`/`Space`); `.ex-ping-target-card` omite `role="button"`, `tabindex="0"` e `keydown`. | Usar `<button type="button">` nativos ou adicionar `role="button"`, `tabindex="0"` e handler `keydown` para `Enter`/`Space`. |
| `L6B-P2-308` | **P2** | `src/modules/network.js:L251-L253`; `src/modules/netwatch.js`; `src/modules/devices.js`; `src/modules/doctor_perf.js`; `src/modules/storage_wol.js` | Múltiplas funções de UI/Canvas/Export | Lacunas de i18n: textos desenhados em `<canvas>` (`fillText`) nunca passam por `translateTree`; `netwatch.js`, `storage_wol.js` e strings compostas de `devices.js`/`doctor_perf.js` omitem `_t()`. | Aplicar `_t()` nas strings de canvas, notificações, títulos de modais, relatórios ISP e cabeçalhos exportados. |
| `L6B-P2-309` | **P2** | `src/modules/devices.js:L734,L1110`; `src/modules/network.js:L574,L1708,L1714`; `src/modules/doctor_perf.js:L6` | `renderDevices`, `togglePassword`, `setGamerSqmState`, `editSqmLimits`, `showHighRamZramConfirmModal` | Higiene defensiva de DOM/timers: `d.mac` sem `CSS.escape` em `querySelector('tr[data-mac="..."]')`; `togglePassword` sem null-check em `n`/`button`; `network.js:L1708,L1714` usando `btn.innerHTML` em vez de `textContent`; `setInterval` de contagem regressiva em `setGamerSqmState` e `showHighRamZramConfirmModal` sem checar `document.body.contains(btn)` caso modal seja fechado pelo backdrop/`Escape`. | Usar `CSS.escape`/comparação via `dataset.mac`, adicionar null-check em `togglePassword`, trocar `btn.innerHTML` por `textContent`, e limpar o `setInterval` se `!document.body.contains(btn)`. |

**Totais consolidados (L6B Helper B — 5 arquivos, 287/287 funções):** **11 P0**, **12 P1**, **9 P2** (**32 achados**).

---

## Referências consultadas

### OpenWrt / LuCI Upstream (fontes primárias verificadas HTTP 200)
- LuCI JavaScript API Index: `https://openwrt.github.io/luci/jsapi/`
- LuCI `dom` API (`E`, `DOM.append`, comportamento `createTextNode` vs `innerHTML`): `https://openwrt.github.io/luci/jsapi/luci/dom`
- LuCI `fs` API (`fs.exec`, objeto `{ code, stdout, stderr }`): `https://openwrt.github.io/luci/jsapi/luci/fs`
- LuCI `poll` API (`poll.add`, `poll.stop`, integração com expiração de sessão): `https://openwrt.github.io/luci/jsapi/luci/poll`
- LuCI `ui` API (`ui.showModal`, `ui.hideModal`, `ui.addNotification`): `https://openwrt.github.io/luci/jsapi/luci/ui`
- LuCI `view` API: `https://openwrt.github.io/luci/jsapi/luci/view`
- LuCI `rpc` API: `https://openwrt.github.io/luci/jsapi/luci/rpc`
- Código-fonte LuCI `openwrt-24.10` (`luci.js`, `ui.js`, `fs.js`):
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js`
- Código-fonte LuCI `openwrt-25.12` (`luci.js`, `ui.js`, `fs.js`):
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/luci.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/ui.js`
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/fs.js`
- OpenWrt `openwrt-24.10` BusyBox Config (`CONFIG_BUSYBOX_DEFAULT_PING=y`, `PING6=y`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
- BusyBox `networking/ping.c` (`AF_UNSPEC`, `getopt32`): `https://raw.githubusercontent.com/mirror/busybox/master/networking/ping.c`

### Web Standards, Segurança & RFCs (fontes primárias verificadas HTTP 200)
- MDN `Window.localStorage`: `https://developer.mozilla.org/en-US/docs/Web/API/Window/localStorage`
- MDN `console.log()`: `https://developer.mozilla.org/en-US/docs/Web/API/console/log_static`
- MDN `Event.currentTarget`: `https://developer.mozilla.org/en-US/docs/Web/API/Event/currentTarget`
- MDN `Promise.prototype.catch()`: `https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Global_Objects/Promise/catch`
- MDN `Element.innerHTML`: `https://developer.mozilla.org/en-US/docs/Web/API/Element/innerHTML`
- MDN `Clipboard.writeText()`: `https://developer.mozilla.org/en-US/docs/Web/API/Clipboard/writeText`
- MDN `Document.execCommand()`: `https://developer.mozilla.org/en-US/docs/Web/API/Document/execCommand`
- MDN `Window.setInterval()`: `https://developer.mozilla.org/en-US/docs/Web/API/Window/setInterval`
- MDN `Document.visibilityState`: `https://developer.mozilla.org/en-US/docs/Web/API/Document/visibilityState`
- MDN `URL.createObjectURL()`: `https://developer.mozilla.org/en-US/docs/Web/API/URL/createObjectURL_static`
- MDN `Document.createElementNS()`: `https://developer.mozilla.org/en-US/docs/Web/API/Document/createElementNS`
- MDN `CanvasRenderingContext2D`: `https://developer.mozilla.org/en-US/docs/Web/API/CanvasRenderingContext2D`
- MDN `rel="noopener"`: `https://developer.mozilla.org/en-US/docs/Web/HTML/Attributes/rel/noopener`
- MDN `CSS.escape()`: `https://developer.mozilla.org/en-US/docs/Web/API/CSS/escape_static`
- MDN ARIA `button` role: `https://developer.mozilla.org/en-US/docs/Web/Accessibility/ARIA/Reference/Roles/button_role`
- IETF RFC 8925 (IPv6-Only Preferred Option for DHCPv4): `https://datatracker.ietf.org/doc/html/rfc8925`
- IETF RFC 8290 (Flow Queue CoDel / SQM): `https://datatracker.ietf.org/doc/html/rfc8290`
- IETF RFC 8484 (DNS Queries over HTTPS — DoH): `https://datatracker.ietf.org/doc/html/rfc8484`
