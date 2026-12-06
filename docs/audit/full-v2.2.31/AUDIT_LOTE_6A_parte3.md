# Auditoria ARK Router v2.2.31 — Lote 6A (Parte 3: Telemetria, Protocolos, i18n Bundles, Templates LuCI e `uci-defaults` de Tema)

- **Escopo:** Fatia `l6a-telem` do Lote 6A (somente leitura do código-fonte).
- **Repositório canônico:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router`
- **Verificação de versão:** `VERSION` = `2.2.31` | `Makefile:L4` (`PKG_VERSION:=2.2.31`) | `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`) — **sem divergências**.
- **Faixa de IDs atribuída:** `L6A-P0-70..99`, `L6A-P1-70..99`, `L6A-P2-70..99`.
- **Comandos oficiais de contagem executados:**
  ```sh
  sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/www/luci-static/resources/view/equipe-dashboard/telemetry.js
  for f in root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js; do sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh "$f"; done
  sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm
  rg -n 'function\s+[A-Za-z_$]|=>\s*\{|[A-Za-z_$][\w$]*\s*:\s*function|[A-Za-z_$][\w$.]*\s*=\s*function' root/www/luci-static/resources/view/equipe-dashboard/telemetry.js | wc -l
  shellcheck -s sh root/etc/uci-defaults/99-ark-router-theme
  ```

## Resumo de Cobertura por Arquivo

| # | Arquivo (relativo a `GitHub/luci-app-ark-router`) | Linhas | Tipo | Funções / Blocos encontrados | Auditadas |
|---|---------------------------------------------------|-------:|------|------------------------------|-----------|
| 1 | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js` | 1916 | LuCI JS View | 57 funções nomeadas (`count_js.sh`: 57; verificação complementar `rg`: 57; 0 perdidas) | **57/57** |
| 2 | `root/www/luci-static/resources/protocol/rmnet.js` | 5 | LuCI Protocol | 1 função nomeada (`getI18n`) | **1/1** |
| 3 | `root/www/luci-static/resources/protocol/tayga.js` | 5 | LuCI Protocol | 1 função nomeada (`getI18n`) | **1/1** |
| 4 | `root/www/luci-static/resources/protocol/vxlan.js` | 5 | LuCI Protocol | 1 função nomeada (`getI18n`) | **1/1** |
| 5 | `root/www/luci-static/resources/protocol/vxlan6.js` | 5 | LuCI Protocol | 1 função nomeada (`getI18n`) | **1/1** |
| 6 | `root/www/luci-static/resources/view/equipe-dashboard/i18n.en.js` | 8 (401.009 B) | Bundle i18n (estrutura/carga) | 1 IIFE estrutural (3.931 chaves) | **1/1** (estrutura) |
| 7 | `root/www/luci-static/resources/view/equipe-dashboard/i18n.es.js` | 8 (398.049 B) | Bundle i18n (estrutura/carga) | 1 IIFE estrutural (3.562 chaves) | **1/1** (estrutura) |
| 8 | `root/www/luci-static/resources/view/equipe-dashboard/i18n.pt-br.js` | 5 (155 B) | Stub i18n (estrutura/carga) | 1 IIFE estrutural (0 chaves) | **1/1** (estrutura) |
| 9 | `root/usr/share/ucode/luci/template/themes/ark/header.ut` | 139 | Template ucode | 0 funções / 1 script + 5 blocos lógicos | **1/1 (5/5 blocos)** |
| 10 | `root/usr/share/ucode/luci/template/themes/ark/footer.ut` | 19 | Template ucode | 0 funções / 1 script + 2 blocos lógicos | **1/1 (2/2 blocos)** |
| 11 | `root/usr/lib/lua/luci/view/themes/ark/header.htm` | 135 | Template Lua | 0 funções / 1 script + 5 blocos lógicos | **1/1 (5/5 blocos)** |
| 12 | `root/usr/lib/lua/luci/view/themes/ark/footer.htm` | 21 | Template Lua | 0 funções / 1 script + 2 blocos lógicos | **1/1 (2/2 blocos)** |
| 13 | `root/usr/lib/lua/luci/view/cbi/header.htm` | 18 | Template Lua CBI | 0 funções / 1 script + 2 blocos lógicos | **1/1 (2/2 blocos)** |
| 14 | `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm` | 379 | Template Lua + JS inline | 5 funções JS nomeadas + 1 script / 5 blocos lógicos | **5/5 funcs + 5/5 blocos** |
| 15 | `root/etc/uci-defaults/99-ark-router-theme` | 89 | Shell POSIX `uci-defaults` | 0 funções / 1 script + 7 blocos lógicos | **1/1 (7/7 blocos)** |

---

## 1. `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js`

- **Funções encontradas: 57 | Funções auditadas: 57/57**
- **Comando de contagem:** `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/www/luci-static/resources/view/equipe-dashboard/telemetry.js` → **57** ocorrências (linhas 17, 21, 32, 45, 59, 60, 65, 73, 82, 89, 96, 111, 121, 136, 177, 202, 231, 266, 289, 329, 370, 415, 456, 468, 475, 491, 545, 622, 627, 638, 657, 701, 735, 833, 922, 976, 1003, 1104, 1120, 1148, 1167, 1198, 1303, 1362, 1374, 1386, 1459, 1479, 1495, 1514, 1526, 1537, 1608, 1630, 1646, 1656, 1882). Verificação complementar com `rg -n 'function\s+[A-Za-z_$]|=>\s*\{|[A-Za-z_$][\w$]*\s*:\s*function|[A-Za-z_$][\w$.]*\s*=\s*function'` confirmou **57** (nenhuma função nomeada perdida pelo regex; callbacks anônimos inline de `.forEach`/`.map`/`.then`/`addEventListener` são auditados dentro de suas funções contêineres).

### Visão Transversal de Ciclo de Vida, Segurança, Polling e Matriz RPC × ACL

- **Registro no menu LuCI:** `root/usr/share/luci/menu.d/luci-app-equipe-dashboard.json` registra `admin/status/ark-telemetry` (`"type": "view"`, `"path": "equipe-dashboard/telemetry"`, `"depends": { "acl": [ "luci-app-equipe-dashboard" ] }`).
- **Ciclo de vida `LuCI.view`:** `view.extend({ handleSaveApply: null, handleSave: null, handleReset: null, load, render, ... })` (L106-L109, L491, L1386) segue corretamente o contrato de `LuCI.view` (`modules/luci-base/htdocs/luci-static/resources/luci.js:L1886-L2145`), suprimindo botões Save/Reset no rodapé. **Porém**, importa `'require dom'` (L3), `'require poll'` (L5) e `'require ui'` (L7) sem utilizá-los em lugar algum (`L6A-P2-70`).
- **XSS / DOM / diálogos proibidos:** **0** usos de `innerHTML`, `outerHTML`, `insertAdjacentHTML`, `document.write`, `eval`, `Function`, `alert()`, `confirm()` ou `prompt()`. Todo texto dinâmico (hostnames DHCP, SSIDs, MACs, nomes de processos, nomes de interfaces) é inserido via `.textContent` ou `E(tag, attrs, [children])`, onde `DOM.append()` (`luci.js:L1315-L1320`) converte itens não-Node de arrays com `document.createTextNode()`. **Aprovado contra XSS.**
- **Polling:** Não usa `poll.add()` nem `setInterval()`. Usa cadeia `window.setTimeout` (`_scheduleNext` → `_pollOnce`) com `AbortController` (L1879-L1908) e verificação `document.body.contains(this._rootEl)` (L1307). Possui corrida pós-`_stopPolling()` + retenção de `_pollInFlight` por forks lentos (`L6A-P1-70`), fork a cada 3s por `<details open>` padrão (`L6A-P1-71`) e ausência de retomada sem `AbortController` (`L6A-P2-70`).

#### Matriz RPC / `fs.read` / `fs.exec` vs `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`

| Chamada em `telemetry.js` | Linhas | Escopo em `luci-app-equipe-dashboard.json` | Permissão existe? | É mínima? |
|---------------------------|--------|--------------------------------------------|-------------------|-----------|
| `rpc` `system.board` (`callTmBoard`) | L9, L494 | `read.ubus.system: ["board","info"]` (L39) | Sim | Sim |
| `rpc` `network.interface.dump` (`callTmInterfaceDump`) | L10, L496, L1125 | `read.ubus["network.interface"]: ["dump"]` (L37) | Sim | Sim |
| `rpc` `network.wireless.status` (`callTmWirelessStatus`) | L11, L497 | `read.ubus["network.wireless"]: ["status"]` (L38) | Sim | Sim |
| `rpc` `luci-rpc.getHostHints` (`callTmHostHints`) | L12, L502, L1127 | `read.ubus["luci-rpc"]: ["getDHCPLeases","getHostHints"]` (L34) | Sim | Sim |
| `rpc` `luci-rpc.getDHCPLeases` (`callTmDHCPLeases`) | L13, L503, L1128 | `read.ubus["luci-rpc"]: ["getDHCPLeases","getHostHints"]` (L34) | Sim | Sim |
| `rpc` `iwinfo.assoclist` (`callTmAssocList`) | L14, L855 | `read.ubus.iwinfo: ["assoclist",...]` (L33) | Sim | Compartilhada com `overview.js` (inclui `scan`/`survey`) |
| `rpc` `uci.get` (`network`, `wireless`, `equipe_dashboard`, `sqm`) | L15, L498-L501 | `read.ubus.uci: ["changes","get"]` (L40) + `read.uci` (L42) | Sim | Compartilhada (15 configs) |
| `fs.read('/proc/sys/net/netfilter/nf_conntrack_max')` | L504 | `read.file` L21 | Sim | Sim |
| `fs.read('/proc/sys/net/netfilter/nf_conntrack_count')` | L510, L1329 | `read.file` L20 | Sim | Sim |
| `fs.read('/proc/uptime')` | L505, L1324 | `read.file` L19 | Sim | Sim |
| `fs.read('/proc/stat')` | L506, L1325 | `read.file` L14 | Sim | Sim |
| `fs.read('/proc/meminfo')` | L507, L1326 | `read.file` L15 | Sim | Sim |
| `fs.read('/proc/loadavg')` | L508, L1327 | `read.file` L18 | Sim | Sim |
| `fs.read('/proc/net/dev')` | L509, L1328 | `read.file` L16 (`/proc/net/dev`) + L17 (`/proc/*/net/dev`, `realpath()` AL-ARK-023) | Sim | Sim |
| `fs.read('/sys/devices/system/cpu/cpu{c}/cpufreq/scaling_cur_freq')` | L511, L847 | `read.file` L25 (`cpu*`) + L28 (`policy*`, `realpath()` AL-ARK-023) | Sim | Sim |
| `fs.read(s.path)` (`/sys/class/thermal/thermal_zone*/temp` e `/sys/class/hwmon/hwmon*/temp*_input`) | L840 | `read.file` L22-L24 + L26-L27 (`/sys/devices/*/thermal_zone*/temp`, `/sys/devices/*/hwmon*/temp*_input`) | Sim (verificado `rpcd/session.c:L146` usa `fnmatch(..., FNM_NOESCAPE)` sem `FNM_PATHNAME`, casando `/` em `*`, e `rpcd/file.c:L269` revalida `realpath()`) | Sim |
| `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-info'])` | L495, L1126 | **`write.file` L46** (e `ark-theme.json:L11` em `luci-access.write`) | **Só em `write`!** Falha em usuário read-only | **NÃO (`L6A-P1-72`)**: CLI root irrestrito no `write` para operação 100% read-only |
| `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-processes-telemetry'])` | L512, L1112 | **`write.file` L46** | **Só em `write`!** Falha em usuário read-only | **NÃO (`L6A-P1-72`)**: idem acima |

---

### Fichas das 57 Funções de `telemetry.js`

### 1. `tmSafe()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L17-L19`) — Nota: A
- **O que faz e papel arquitetural:** Envolve qualquer Promise/valor em `Promise.resolve(promise).catch(() => fallback)` para isolar falhas individuais em `Promise.all`.
- **Contrato / forma correta de chamar:** `(promise, fallback)` → retorna `Promise` que nunca rejeita.
- **Chamadores reais e ordem:** `load()` (L494-L512), `_pollMediumMetrics()` (L840, L847, L855), `_pollProcessesIfOpen()` (L1112), `_pollSlowState()` (L1125-L1128), `_pollOnce()` (L1324-L1329). Todos passam 2 argumentos na ordem correta.
- **Auditoria de engenharia:** Sem XSS ou vazamentos. Entretanto, engole silenciosamente erros de permissão (`Access denied` em `fs.exec`) e erros de sessão expirada (403) sem sinalizar ao usuário ou parar polling.
- **Confronto com upstream:** LuCI já fornece `L.resolveDefault(promise, defvalue)` em `luci.js` (equivalente nativo; `tmSafe` mantém a view testável isoladamente em Node sem global `L`).
- **Sugestão (Nota < S):** Aceitável para compatibilidade unitária em Node, mas distinguir erro de sessão/permissão (`PermissionError`/`Access denied`) em `_pollOnce()` evita degradação silenciosa quando a sessão expira.

### 2. `_t()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L21-L30`) — Nota: A
- **O que faz e papel arquitetural:** Resolve tradução de string PT-BR contra `window.ARK_I18N_EN` ou `window.ARK_I18N_ES` conforme `window.dashboardLanguage`.
- **Contrato / forma correta de chamar:** `_t(text)` → `string`. Lê globais `window.dashboardLanguage`, `window.ARK_I18N_EN`, `window.ARK_I18N_ES`.
- **Chamadores reais e ordem:** `_redrawNetChart` (L653), `_renderThermalSensors` (L664, L697), `_renderWifiRadiosAndStations` (L742, L759, L790-L791, L800, L817), `_renderProcessesTable` (L1009-L1052, L1081, L1087), `_updateOffloadBadge` (L1157-L1163), `_updateStatusUi` (L1176-L1190), `_applyTickSnapshot` (L1237, L1240, L1257), `render` (L1444-L1803).
- **Auditoria de engenharia:** Seguro contra `window` indefinido (testes Node). Usa lookup direto `window.ARK_I18N_EN[text]` (sem `hasOwnProperty` — se `text` fosse `"toString"` retornaria função, embora todas as chaves passadas sejam literais PT-BR).
- **Confronto com upstream:** LuCI nativo usa `_()` alimentado por `.lmo` (`/cgi-bin/luci/admin/translations/<lang>`); ARK opta por dicionário JS próprio (`i18n.*.js`, ver seção 3 e `L6A-P1-74`).
- **Sugestão (Nota < S):** Usar `Object.prototype.hasOwnProperty.call(dict, text)` para imunidade a propriedades do protótipo.

### 3. `tmLoadCss()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L32-L43`) — Nota: A
- **O que faz e papel arquitetural:** Injeta `<link rel="stylesheet">` para `telemetry.css?v=<ARK_ASSET_REV>` no `<head>` com guarda anti-duplicação.
- **Contrato / forma correta de chamar:** `tmLoadCss()` sem argumentos; lê `window.ARK_ASSET_REV` e `L.resource`.
- **Chamadores reais e ordem:** `load()` (L492).
- **Auditoria de engenharia:** Deduplica via `document.querySelector('link[href*="equipe-dashboard/telemetry.css"]')` (L35). Seguro sem `document`. Sem XSS (`ver` vai no `href` de `<link>`, originado de `header.ut`). Fallback hardcoded `'2.2.31'` em L36 coincide com `VERSION`.
- **Confronto com upstream:** Views LuCI que precisam de CSS extra normalmente declaram `node.css` ou injetam `<link>` no `load()`/`render()` (embora em LuCI ucode `header.ut:L31` `node?.css` esteja quebrado por usar `node` em vez de `dispatched`, tornando a injeção via JS necessária).
- **Sugestão (Nota < S):** Aplicar `encodeURIComponent(ver)` na query `?v=`.

### 4. `tmLoadLanguage()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L45-L63`) — Nota: B
- **O que faz e papel arquitetural:** Normaliza o idioma (`en`/`es`/`pt-br`), atualiza `window.dashboardLanguage` e injeta dinamicamente `<script src=".../i18n.<lang>.js?v=...">` aguardando `onload`/`onerror`.
- **Contrato / forma correta de chamar:** `tmLoadLanguage(lang)` → `Promise<void>`. Lê `window.ARK_I18N_EN`, `window.ARK_I18N_ES`, `window.ARK_ASSET_REV`, `window.ARK_BUILD_VERSION`, `L.resource`.
- **Chamadores reais e ordem:** `load()` (L517).
- **Auditoria de engenharia:** Whitelist estrita `(lang === 'en' || lang === 'es') ? lang : 'pt-br'` impede path traversal em `s.src`. Porém: (a) duplica a lógica de `src/core/i18n/loader.js:L10-L44`; (b) sem deduplicação de carregamento em voo (se chamada 2x antes de `onload`, injeta dois `<script>` de 400 KB); (c) `load()` bloqueia o primeiro paint esperando download/parse síncrono de ~400 KB sem gzip (`L6A-P1-74`).
- **Confronto com upstream:** `uhttpd/file.c` não comprime JS estático; carregamento via `<script>` de 400 KB degrada TTFB/TBT comparado a `L.tr` / `.lmo` nativo do LuCI.
- **Sugestão (Nota < S):** Deduplicar Promise por idioma (`_tmLangPromises[normalized]`), remover `<script>` em `onerror`, e migrar para JSON/fetch ou `.lmo` nativo (ver `L6A-P1-74`).

### 5. `s.onload` em `tmLoadLanguage()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L59`) — Nota: A
- **O que faz e papel arquitetural:** Handler de conclusão do carregamento de `i18n.<lang>.js`, resolvendo a Promise de `tmLoadLanguage`.
- **Contrato / forma correta de chamar:** Callback DOM invocado pelo browser ao concluir execução do `<script>` dinâmico.
- **Chamadores reais e ordem:** Atribuído em `tmLoadLanguage()` (L59).
- **Auditoria de engenharia:** Simples e sem vazamento; poderia limpar `s.onload = s.onerror = null` após disparar.
- **Confronto com upstream:** Padrão DOM HTMLScriptElement.
- **Sugestão (Nota < S):** Limpar referências `s.onload = s.onerror = null` para GC imediato.

### 6. `s.onerror` em `tmLoadLanguage()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L60`) — Nota: B
- **O que faz e papel arquitetural:** Handler de falha no download de `i18n.<lang>.js`, resolvendo a Promise para manter fallback PT-BR sem travar `load()`.
- **Contrato / forma correta de chamar:** Callback DOM invocado em erro de rede/HTTP 404 do `<script>`.
- **Chamadores reais e ordem:** Atribuído em `tmLoadLanguage()` (L60).
- **Auditoria de engenharia:** Deixa o nó `<script>` quebrado no `<head>` e não registra aviso (ao contrário de `loader.js:L39`).
- **Confronto com upstream:** Padrão DOM HTMLScriptElement.
- **Sugestão (Nota < S):** `s.onerror = function() { s.remove(); resolve(); };`.

### 7. `tmFormatBps()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L65-L71`) — Nota: S
- **O que faz e papel arquitetural:** Formata taxa em bits por segundo para `bps`/`Kbps`/`Mbps`/`Gbps` (base decimal 1000, padrão telecom/rede).
- **Contrato / forma correta de chamar:** `tmFormatBps(bps)` → `string`; trata `NaN`/negativos via `Math.max(0, Number(bps) || 0)`.
- **Chamadores reais e ordem:** `_redrawNetChart` (L651, L653), `_renderIfaceRows` (L723-L724), `_renderWifiRadiosAndStations` (L788-L789, L823, L825), `_applyTickSnapshot` (L1233-L1234).
- **Auditoria de engenharia:** Pura, determinística, protegida contra `NaN`/`Infinity` negativo.
- **Confronto com upstream:** Unidades decimais (`1e3`/`1e6`/`1e9`) compatíveis com IEEE/IEC para taxas de bits (`bps`).

### 8. `tmFormatBytes()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L73-L80`) — Nota: S
- **O que faz e papel arquitetural:** Formata volume acumulado de bytes em `B`/`KB`/`MB`/`GB`/`TB` (base binária 1024).
- **Contrato / forma correta de chamar:** `tmFormatBytes(bytes)` → `string`.
- **Chamadores reais e ordem:** `_renderIfaceRows` (L726).
- **Auditoria de engenharia:** Pura e segura contra entradas não numéricas ou negativas.
- **Confronto com upstream:** Consistente com formatação de memória/volumes do LuCI (`%1024.2mB`).

### 9. `tmFormatKb()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L82-L87`) — Nota: S
- **O que faz e papel arquitetural:** Formata valores em KiB (oriundos de `/proc/meminfo` e RSS) para `KB`/`MB`/`GB`.
- **Contrato / forma correta de chamar:** `tmFormatKb(kb)` → `string`.
- **Chamadores reais e ordem:** `_renderProcessesTable` (L1072), `_applyTickSnapshot` (L1232, L1278, L1281, L1283, L1288).
- **Auditoria de engenharia:** Pura, segura para `0`/`NaN`/negativos.
- **Confronto com upstream:** `/proc/meminfo` e `VmRSS` reportam em KiB (`1024` bytes), portanto divisores `1024` e `1048576` estão exatos.

### 10. `tmFormatPps()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L89-L94`) — Nota: S
- **O que faz e papel arquitetural:** Formata taxa de pacotes por segundo em `pps`/`kpps`/`Mpps`.
- **Contrato / forma correta de chamar:** `tmFormatPps(pps)` → `string`.
- **Chamadores reais e ordem:** `_renderIfaceRows` (L725), `_renderWifiRadiosAndStations` (L790), `_applyTickSnapshot` (L1234).
- **Auditoria de engenharia:** Pura, sem efeitos colaterais.
- **Confronto com upstream:** Base decimal padrão de rede.

### 11. `tmFormatUptime()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L96-L104`) — Nota: S
- **O que faz e papel arquitetural:** Converte segundos inteiros em string legível `Xd Yh Zm`, `Yh Zm` ou `Zm Ws`.
- **Contrato / forma correta de chamar:** `tmFormatUptime(sec)` → `string`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1242).
- **Auditoria de engenharia:** Usa `Math.max(0, Math.floor(Number(sec) || 0))`, imune a negativos/floats/`NaN`.
- **Confronto com upstream:** Equivalente simplificado de `'%t'.format(sec)` do LuCI (`cbi.js:L622-L645`).

### 12. `_parseProcUptime()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L111-L119`) — Nota: S
- **O que faz e papel arquitetural:** Extrai `uptimeSec` e `idleSec` de `/proc/uptime` para cálculo de delta de tempo monotônico (`dtSec`) no lado do roteador.
- **Contrato / forma correta de chamar:** `this._parseProcUptime(raw)` → `{ uptimeSec, idleSec }`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1199) e testes unitários (`tests/test_realtime_telemetry.py`).
- **Auditoria de engenharia:** Usar `/proc/uptime` (relógio monotônico do kernel) para `dtSec` em vez de `Date.now()` do navegador elimina jitter de rede e saltos NTP — decisão arquitetural excelente.
- **Confronto com upstream:** Formato `/proc/uptime` (`uptime_secs idle_secs`, `fs/proc/uptime.c` Linux 6.6/6.12).

### 13. `_parseProcLoadavg()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L121-L134`) — Nota: S
- **O que faz e papel arquitetural:** Extrai médias de carga `1m/5m/15m` e contadores `running/totalTasks` de `/proc/loadavg`.
- **Contrato / forma correta de chamar:** `this._parseProcLoadavg(raw)` → `{ l1, l5, l15, running, totalTasks }`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1202).
- **Auditoria de engenharia:** Protegido contra string vazia e campos malformados (`isFinite` + `parseInt(..., 10) || 0`).
- **Confronto com upstream:** Formato canônico de `/proc/loadavg` (`fs/proc/loadavg.c` Linux).

### 14. `_parseProcStat()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L136-L175`) — Nota: S
- **O que faz e papel arquitetural:** Faz parse das linhas `cpu` e `cpuN` de `/proc/stat` em jiffies acumulados (`user+nice`, `system`, `idle+iowait`, `irq+softirq`, `steal`, `total`).
- **Contrato / forma correta de chamar:** `this._parseProcStat(raw)` → `{ total, cores }`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1200), `render` (L1413).
- **Auditoria de engenharia:** Corretamente soma os 8 primeiros campos (`user..steal`), **não** somando `guest` (campo 9) e `guest_nice` (campo 10) que o kernel Linux já contabiliza dentro de `user` e `nice`. Ordena por `entry.coreIdx` e remove buracos com `.filter(Boolean)` (seguro para CPU hotplug esparso).
- **Confronto com upstream:** Conforme `man 5 proc_stat` / `fs/proc/stat.c` (Linux 5.4–6.12).

### 15. `_calcCpuDelta()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L177-L200`) — Nota: S
- **O que faz e papel arquitetural:** Calcula percentuais de uso total (`usedPct`), `sirqPct` (IRQ+SoftIRQ), `sysPct`, `userPct` e `appPct` entre dois snapshots de CPU.
- **Contrato / forma correta de chamar:** `this._calcCpuDelta(prevEntry, currEntry)` → `{ usedPct, sirqPct, sysPct, userPct, appPct }`.
- **Chamadores reais e ordem:** `_calcCpuStats` (L204, L210).
- **Auditoria de engenharia:** Protegido contra `dt <= 0` e contra estouro acima de 100% (`Math.min(100, Math.max(0, ...))`); `appPct + sirqPct === usedPct` garante barra empilhada consistente.
- **Confronto com upstream:** Matemática padrão de delta `/proc/stat`.

### 16. `_calcCpuStats()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L202-L229`) — Nota: S
- **O que faz e papel arquitetural:** Agrega deltas total e por núcleo e detecta gargalo SoftIRQ de núcleo único (`max >= 75%` com média dos outros `<= 35%`).
- **Contrato / forma correta de chamar:** `this._calcCpuStats(prevStat, currStat)` → `{ total, cores, bottleneckCore }`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1206).
- **Auditoria de engenharia:** Mapeia `prevByIdx` por `coreIdx` (imune a reordenação/hotplug); só sinaliza `bottleneckCore` quando `cores.length >= 2`.
- **Confronto com upstream:** Heurística relevante para diagnosticar falta de RPS/XPS/Packet Steering em roteadores multi-core OpenWrt.

### 17. `_parseProcMeminfo()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L231-L264`) — Nota: S
- **O que faz e papel arquitetural:** Extrai métricas de RAM (`MemTotal`, `MemFree`, `MemAvailable`, `Buffers`, `Cached`, `SReclaimable`, `Shmem`, `SwapTotal`, `SwapFree`) de `/proc/meminfo` e calcula uso real (`MemTotal - MemAvailable`) e cache reivindicável (`Buffers + Cached + SReclaimable - Shmem`).
- **Contrato / forma correta de chamar:** `this._parseProcMeminfo(raw)` → objeto com métricas em KiB e `usedPct`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1201), `render` (L1414).
- **Auditoria de engenharia:** Desconta corretamente `Shmem` (tmpfs/overlay `/tmp`) do cache reivindicável e faz fallback para `free + buffers + cached` caso `MemAvailable` falte (kernels antigos). Evita divisão por zero quando `totalKb === 0`.
- **Confronto com upstream:** Alinhado com `procps-ng`/`htop` e `fs/proc/meminfo.c` (Linux 3.14+).

### 18. `_parseProcNetDev()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L266-L287`) — Nota: A
- **O que faz e papel arquitetural:** Faz parse de `/proc/net/dev` (ignorando `lo`) para mapa `dev -> { rxBytes, rxPackets, rxErrs, rxDrop, txBytes, txPackets, txErrs, txDrop }`.
- **Contrato / forma correta de chamar:** `this._parseProcNetDev(raw)` → mapa por nome de interface.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1203).
- **Auditoria de engenharia:** Valida `idx > 0` e `cols.length >= 16` (descartando as 2 linhas de cabeçalho). Sem vulnerabilidades.
- **Confronto com upstream:** Colunas 0..3 (RX bytes/packets/errs/drop) e 8..11 (TX bytes/packets/errs/drop) correspondem exatamente a `net/core/net-procfs.c` (`dev_seq_printf_stats`).
- **Sugestão (Nota < S):** `Number(x)` mantém precisão inteira até `2^53` (~9 PB); em targets 32-bit, contadores envolvem em `2^32` (tratado defensivamente em `_computeNetRates`).

### 19. `_computeNetRates()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L289-L327`) — Nota: A
- **O que faz e papel arquitetural:** Calcula taxas instantâneas (`rxBps`, `txBps`, `rxPps`, `txPps`) e deltas de drop entre dois snapshots de `/proc/net/dev` usando `dtSec` de `/proc/uptime`.
- **Contrato / forma correta de chamar:** `this._computeNetRates(prevNet, currNet, dtSec)` → mapa por `dev`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1208).
- **Auditoria de engenharia:** Valida janela `dtSec > 0.05 && dtSec <= 60` e descarta spikes espúrios `> 100 Gbps` (`1e11`). Em wrap de contador 32-bit (`c.rxBytes < p.rxBytes`), zera o tick em vez de gerar negativo (evita corrupção do gráfico, ao custo de 1 tick zerado a cada 4 GiB em MIPS/ARM32).
- **Confronto com upstream:** Adequado para `/proc/net/dev` em kernels 32-bit e 64-bit.
- **Sugestão (Nota < S):** Em kernels 32-bit onde `p.rxBytes < 4294967296 && c.rxBytes < p.rxBytes`, opcionalmente compensar wrap `(4294967296 - p.rxBytes + c.rxBytes)` quando a interface não foi recriada.

### 20. `_resolveWanTopology()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L329-L368`) — Nota: B
- **O que faz e papel arquitetural:** Identifica interfaces WAN ativas, mapeia `logicalDev` vs `physicalDev` (sinalizando `exclusivePhys` para contornar bypass de hardware offload PPE em PPPoE) e determina `lanDev`.
- **Contrato / forma correta de chamar:** `this._resolveWanTopology(interfacesDump, networkUci, apUplink)` → `{ wans, lanDev, apUplink }`.
- **Chamadores reais e ordem:** `_pollSlowState` (L1131), `render` (L1398).
- **Auditoria de engenharia:** **Defeito (`L6A-P2-71`)**: L341 filtra estritamente por `/^wan([0-9]+)?$/` (excluindo `wan6` e `*_6`), ignorando interfaces WAN padrão OpenWrt/mwan3 como `wwan`, `wanb`, `starlink`, `lte`, `modem` ou `wan_4`. Quando todas as WANs usam nomes fora desse regex, `wans` fica vazio e `_resolveWanRates` cai para `br-lan`.
- **Confronto com upstream:** OpenWrt `netifd` e `luci-app-mwan3` permitem nomes arbitrários de interface WAN; o método canônico de detecção é verificar rotas default (`route` com `target: "0.0.0.0"` ou `"::"`) em `network.interface.dump` ou zona `wan` do firewall.
- **Sugestão (Nota < S):**
  - **Antes (L341):** `if (!/^wan([0-9]+)?$/.test(key) || key === 'wan6' || /_6$/.test(key)) return;`
  - **Depois:** Incluir também interfaces de `liveByName` que possuam rota padrão (`target === '0.0.0.0'` ou `mask === 0`) ou nome `^(w?wan[0-9a-z_]*|starlink[0-9]*|lte[0-9]*)$` (excluindo `wan6`/`*_6`), preservando detecção de `exclusivePhys`.

### 21. `_resolveWanRates()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L370-L413`) — Nota: A
- **O que faz e papel arquitetural:** Agrega throughput WAN total e por WAN usando `Math.max(logicalDev, physicalDev)` quando `exclusivePhys` é verdadeiro (compensando tráfego PPPoE que passa pelo PPE sem incrementar contadores de `pppoe-wan`).
- **Contrato / forma correta de chamar:** `this._resolveWanRates(ratesByDev, wanTopo)` → `{ totalDownBps, totalUpBps, totalRxPps, totalTxPps, perWan }`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1209).
- **Auditoria de engenharia:** Heurística excelente para MediaTek Filogic PPE + PPPoE. Campo `offloadBypassed` (L395) é calculado mas nunca lido na UI (`L6A-P2-71`).
- **Confronto com upstream:** Comportamento conhecido do Linux flow offload (`nf_flow_table_offload`) onde contadores de túneis L3 (`pppoe-*`) ficam zerados enquanto a interface física (`wan`/`eth1`) continua contabilizando.
- **Sugestão (Nota < S):** Exibir indicador discreto na linha da WAN quando `offloadBypassed` for `true`, ou remover o campo morto.

### 22. `_resolveWifiRadios()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L415-L454`) — Nota: B
- **O que faz e papel arquitetural:** Extrai lista de rádios Wi-Fi (`band`, `bandLabel`, `channel`, `htmode`, AP `ifnames`, `ssid`, `isGuest`) combinando `network.wireless.status` e UCI `wireless`.
- **Contrato / forma correta de chamar:** `this._resolveWifiRadios(wirelessStatus, wirelessUci)` → array de objetos de rádio.
- **Chamadores reais e ordem:** `render` (L1399). **Nunca** é rechamado em `_pollSlowState`.
- **Auditoria de engenharia:** **Defeito (`L6A-P2-71`)**: (a) Em OpenWrt 19.07/21.02 sem `cfg.band` (usa `cfg.hwmode = '11a'/'11g'`) com `channel = 'auto'` (`ch === 0`), `band` cai no fallback `'2g'`/`'2.4 GHz'` (L430, L446) mesmo para rádios 5 GHz; (b) `if (ch > 0) band = '6g'` para `ch > 177` ignora que canais 6 GHz também usam números `1..177` (mitigado no OpenWrt 22.03+ porque `cfg.band === '6g'` vem preenchido).
- **Confronto com upstream:** `network.wireless.status` do `netifd` expõe `config.band` (21.02+) e `config.hwmode` (legado 19.07/21.02).
- **Sugestão (Nota < S):** Incluir fallback `else if (String(cfg.hwmode || '').indexOf('a') >= 0) band = '5g';` antes de cair em `'2g'`.

### 23. `_isEconomicHardware()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L456-L466`) — Nota: S
- **O que faz e papel arquitetural:** Detecta roteadores limitados (1 núcleo, MIPS, `freq_mhz < 1000`, RAM `<= 140 MB`) para selecionar cadência inicial de 2s em vez de 1s.
- **Contrato / forma correta de chamar:** `this._isEconomicHardware(hwInfo, memInfo)` → `boolean`.
- **Chamadores reais e ordem:** `render` (L1415).
- **Auditoria de engenharia:** Defensivo contra campos ausentes; limiares coerentes com perfil Lite (`< 256 MB` / MIPS).
- **Confronto com upstream:** Boa prática embarcada para evitar sobrecarga de CPU em SoCs MT7621/QCA9531.

### 24. `_shouldPauseForIdle()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L468-L473`) — Nota: S
- **O que faz e papel arquitetural:** Máquina de estados de inatividade: retorna `'active'` (se `nocMode` ou `< 5 min`), `'idle_slow'` (`>= 5 min`, 5s) ou `'idle_paused'` (`>= 20 min`).
- **Contrato / forma correta de chamar:** `this._shouldPauseForIdle(idleMs, nocMode)` → `'active' | 'idle_slow' | 'idle_paused'`.
- **Chamadores reais e ordem:** `_pollOnce` (L1313).
- **Auditoria de engenharia:** Pura, determinística, bem pensada para evitar polling infinito em abas abandonadas.
- **Confronto com upstream:** Complementa `LuCI.poll` que não possui auto-pausa por inatividade.

### 25. `_buildMacHostMap()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L475-L489`) — Nota: S
- **O que faz e papel arquitetural:** Constrói dicionário `MAC_UPPER -> hostname` priorizando `luci-rpc.getHostHints` e preenchendo lacunas com `luci-rpc.getDHCPLeases`.
- **Contrato / forma correta de chamar:** `this._buildMacHostMap(hostHints, dhcpLeases)` → objeto `{ [MAC]: hostname }`.
- **Chamadores reais e ordem:** `_pollSlowState` (L1143), `render` (L1397).
- **Auditoria de engenharia:** Normaliza chaves com `.toUpperCase()` compatível com `iwinfo.assoclist`. Seguro contra `null`/arrays ausentes. Hostnames não são interpolados em HTML (apenas via `E(..., [st.host])` em L814).
- **Confronto com upstream:** Esquemas exatos de `luci-rpc` (`getHostHints` mapa por MAC; `getDHCPLeases` com chave `dhcp_leases[]`).

### 26. `load()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L491-L543`) — Nota: B
- **O que faz e papel arquitetural:** Lifecycle `LuCI.view#load`: injeta CSS, executa em paralelo 19 chamadas iniciais (ubus + `fs.read` + 2 `fs.exec`), carrega idioma dinâmico (`tmLoadLanguage`) e entrega o snapshot inicial para `render()`.
- **Contrato / forma correta de chamar:** Invocado automaticamente por `LuCI.view.__init__()` (`luci.js:L1901`) → `Promise<Object>`.
- **Chamadores reais e ordem:** Runtime LuCI `View.__init__` (`luci.js:L1901`).
- **Auditoria de engenharia:**
  1. **ACL (`L6A-P1-72`):** Chama `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-info'])` (L495) e `['system-processes-telemetry']` (L512) que requerem ACL `"write"`, falhando silenciosamente via `tmSafe` para usuários somente-leitura.
  2. **Idioma `'auto'` (`L6A-P2-71`):** Em L515-L516, se `eqCfg.main.language === 'auto'`, `cfgLang` vale `'auto'` e nunca consulta `document.documentElement.lang`, caindo em `'pt-br'`.
  3. **Latência inicial (`L6A-P1-74`):** `return tmLoadLanguage(normLang).then(...)` serializa o download de 400 KB de `i18n.{en,es}.js` **após** todas as 19 RPCs terminarem (em vez de iniciar em paralelo ou usar `.lmo`), atrasando o `render()`.
  4. **L508/L535:** Todas as 19 chamadas estão corretamente cobertas por `tmSafe` e validadas contra ACL (ressalvado o `write` de `fs.exec`).
- **Confronto com upstream:** Segue `LuCI.view#load` (`https://openwrt.github.io/luci/jsapi/luci/view`); `rpc.js` agrupa automaticamente chamadas ubus em batch HTTP quando disparadas no mesmo tick de `Promise.all` (boa otimização).
- **Sugestão (Nota < S):**
  - **Antes (L515-L516):**
    ```js
    const cfgLang = (eqCfg.main && eqCfg.main.language) || (typeof document !== 'undefined' && (document.documentElement.lang || '').slice(0, 2)) || 'pt-br';
    ```
  - **Depois:**
    ```js
    const rawLang = (eqCfg.main && eqCfg.main.language && eqCfg.main.language !== 'auto') ? eqCfg.main.language : ((typeof document !== 'undefined' && document.documentElement.lang) || 'pt-br');
    const cfgLang = String(rawLang).toLowerCase();
    ```
  - E migrar `system-hardware-info` / `system-processes-telemetry` para helper read-only em `read.file` (`L6A-P1-72`).

### 27. `_drawSparkChart()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L545-L620`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza gráficos de série temporal (CPU/SoftIRQ e Download/Upload) em `<canvas>` 2D HiDPI (`dpr <= 2`) com grade horizontal e rótulo de pico.
- **Contrato / forma correta de chamar:** `this._drawSparkChart(canvas, seriesList, fixedMax, formatValFn)` → `void`.
- **Chamadores reais e ordem:** `_redrawNetChart` (L648), `_applyTickSnapshot` (L1246).
- **Auditoria de engenharia:** Protegido contra `canvas` nulo / sem `getContext` (testes Node), `cssW <= 0`, e `maxVal <= 0` (`Math.max(100000, ...)` quando `!fixedMax`). Reusa dimensões quando inalteradas (evita realocação de framebuffer). **Detalhe menor:** se `canvas` estiver oculto inicialmente (`clientWidth === 0`), usa fallback `320x150` e não há listener de `resize` para redesenhar quando o usuário redimensiona a janela (atualiza apenas no próximo tick de 1–5s).
- **Confronto com upstream:** API padrão HTML5 Canvas 2D; cap `dpr = Math.min(2, ...)` economiza memória GPU em telas 3x mobile.
- **Sugestão (Nota < S):** Em `_applyTickSnapshot` ou quando pausado, observar `resize` com debounce (ligado a `this._abortCtrl.signal`) para evitar distorção do canvas ao girar o celular em modo pausado.

### 28. `_pushRing()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L622-L625`) — Nota: S
- **O que faz e papel arquitetural:** Insere elemento em array circular limitado a `maxLen` (padrão 60 amostras).
- **Contrato / forma correta de chamar:** `this._pushRing(arr, val, maxLen)` — muta `arr` in-place.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1218, L1219, L1224).
- **Auditoria de engenharia:** Para `maxLen = 60`, `Array.prototype.shift()` é O(60) trivial e previne crescimento ilimitado de memória.
- **Confronto com upstream:** N/A (utilitário JS padrão).

### 29. `_getSelectedRateSeries()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L627-L636`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona o par `{ down, up }` de um ponto do histórico `_histNet` conforme o filtro `_netScope` (`wan_all`, `lan`, `wan:<iface>` ou `<dev>`).
- **Contrato / forma correta de chamar:** `this._getSelectedRateSeries(historyItem)` → `{ down, up }`.
- **Chamadores reais e ordem:** `_redrawNetChart` (L642).
- **Auditoria de engenharia:** Fallback `{ down: 0, up: 0 }` seguro para chaves ausentes.
- **Confronto com upstream:** N/A.

### 30. `_redrawNetChart()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L638-L655`) — Nota: S
- **O que faz e papel arquitetural:** Reconstrói séries `dHist`/`uHist`, calcula picos de Download/Upload da janela atual e redesenha `netCanvas` + rótulo `netPeakMeta`.
- **Contrato / forma correta de chamar:** `this._redrawNetChart()` sem argumentos.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1298), handler `change` de `netScopeSelect` (L1610).
- **Auditoria de engenharia:** Atualiza `netPeakMeta` via `.textContent` (XSS-safe). Complexidade O(60), eficiente.
- **Confronto com upstream:** N/A.

### 31. `_renderThermalSensors()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L657-L699`) — Nota: A
- **O que faz e papel arquitetural:** Renderiza e atualiza cirurgicamente os cartões de sensores térmicos (cria o DOM uma vez e depois só atualiza `textContent`/`className`), rastreando pico histórico por sensor (`_maxTempByKey`).
- **Contrato / forma correta de chamar:** `this._renderThermalSensors(sensors)` — `sensors`: array `{ name, label, zone, path, temp_c, warn_c, crit_c }`.
- **Chamadores reais e ordem:** `_pollMediumMetrics` (L867), `render` (L1859).
- **Auditoria de engenharia:** Excelente diff cirúrgico (sem reconstruir DOM a cada 3s). Seguro contra XSS: `sName` via `E(..., [ sName ])` e `.textContent`. **Detalhe menor:** se a lista de sensores mantiver o mesmo `.length` porém mudar de identidade/ordem, `sensorCards` não atualiza o título (`ark-tm-sensor-name`) — cenário raro em hardware estático.
- **Confronto com upstream:** `Element.prototype.replaceChildren()` suportado em todos os navegadores modernos (Chrome 86+, Safari 14+, Firefox 78+).
- **Sugestão (Nota < S):** Armazenar `nameEl` em `sensorCards[idx]` se sensores puderem variar dinamicamente (ex.: NVMe/USB).

### 32. `_renderIfaceRows()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L701-L733`) — Nota: A
- **O que faz e papel arquitetural:** Filtra interfaces auxiliares (`ifb*`, `teql*`, `gre*`, `sit*`), ordena por tráfego total decrescente e popula `ifaceTbody` via `DocumentFragment` + `E()`.
- **Contrato / forma correta de chamar:** `this._renderIfaceRows(ratesByDev)`.
- **Chamadores reais e ordem:** `_applyTickSnapshot` (L1299).
- **Auditoria de engenharia:** XSS-safe (`E('strong', {}, [ dev ])` cria text node). Usa `DocumentFragment` + `replaceChildren` em 1 única mutação DOM. **Detalhe:** reconstruir todas as `<tr>` a cada 1s descarta seleção de texto feita pelo usuário na tabela (aceitável para tabela compacta de 4–10 interfaces).
- **Confronto com upstream:** Alinhado com `LuCI.dom` (`E()`).
- **Sugestão (Nota < S):** Excluir também `veth*`/`erspan*` se não relevantes ou manter pool de `<tr>` por `dev` para permitir copiar texto da tabela sem reset a cada 1s.

### 33. `_renderWifiRadiosAndStations()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L735-L831`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza cartões por rádio Wi-Fi (throughput agregado via `/proc/net/dev` com inversão correta AP TX = Download cliente / AP RX = Upload cliente) e tabela de estações conectadas (`wifiTbody`).
- **Contrato / forma correta de chamar:** `this._renderWifiRadiosAndStations(ratesByDev, stationsList)`.
- **Chamadores reais e ordem:** `_pollMediumMetrics` (L918), `_applyTickSnapshot` (L1300).
- **Auditoria de engenharia:**
  1. **XSS:** Seguro — SSIDs (`c.metaEl.textContent` em L791), hostnames DHCP (`E('strong', {}, [ st.host || st.mac ])` em L814) e MACs (`E('div', ..., [ st.mac ])` em L815) nunca tocam `innerHTML`.
  2. **Defeito de contagem (`L6A-P2-71`):** L787 filtra estações por `st.bandLabel === rad.bandLabel`; em roteadores tri-band com dois rádios 5 GHz (ex.: `radio1` 5 GHz Low + `radio2` 5 GHz High), **ambos os cartões exibem a soma dos clientes dos dois rádios**.
  3. **Defeito de cabeçalho vs valor (`L6A-P2-71`):** Tabela em L1802 declara `Link PHY RX / TX`, enquanto L821 renderiza `↓ phyDown (st.txRate) / ↑ phyUp (st.rxRate)` — ordem invertida em relação ao texto `RX / TX` do cabeçalho.
  4. **Badge estático (`L6A-P2-71`):** L747-L770 grava canal/`htmode`/estado `up` apenas na primeira criação de `radioCards`; como `_pollSlowState` não atualiza `_radios`, mudanças DFS/canal não refletem na tela.
- **Confronto com upstream:** `iwinfo.assoclist` (`rpcd/iwinfo.c:L572-L580`) reporta `tx` = AP→STA (download do cliente) e `rx` = STA→AP (upload do cliente); a inversão em L780-L785 está correta.
- **Sugestão (Nota < S):** Incluir `radio: entry.radio.radio` em cada item de `stList` (L898) e filtrar L787 por `st.radio === rad.radio`; alinhar L1802 para `'Link PHY ↓ / ↑'`.

### 34. `_pollMediumMetrics()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L833-L920`) — Nota: A
- **O que faz e papel arquitetural:** Ciclo de 3s que lê em lote sensores térmicos (`fs.read(s.path)`), frequências atuais por núcleo (`cpufreq/scaling_cur_freq`) e lista de estações Wi-Fi (`iwinfo.assoclist` por AP), computando delta de throughput por cliente.
- **Contrato / forma correta de chamar:** `this._pollMediumMetrics(nowMs, dtSecFallback)` → `Promise<void>`.
- **Chamadores reais e ordem:** `_pollOnce` (L1346).
- **Auditoria de engenharia:** Zero fork de shell (somente `fs.read` + ubus `iwinfo.assoclist`). Todas as leituras `fs.read` possuem ACL em `luci-app-equipe-dashboard.json` (incluindo `realpath()` via `fnmatch` sem `FNM_PATHNAME`). Trata `elapsed <= 30` para evitar picos falsos após pausa. **Detalhe menor:** se `self._stopped` ficar verdadeiro durante `Promise.all(reqs)`, ainda chama `_renderThermalSensors` e `_renderWifiRadiosAndStations` em DOM destacado (parte de `L6A-P1-70`). Também se o mesmo cliente fizer roaming entre dois SSIDs no mesmo tick (mesmo MAC em dois `ifname`), `nextWifiPrev[mac]` sobrescreve o primeiro.
- **Confronto com upstream:** `rpcd/iwinfo.c:L505-L582` confirma `results[].{mac, signal, noise, rx.{bytes,rate,mhz}, tx.{bytes,rate,mhz}}`.
- **Sugestão (Nota < S):** Checar `if (self._stopped) return;` no início do `.then()` (L860) e indexar `_wifiPrevBytes` por `entry.meta.ifname + ':' + mac`.

### 35. `_applyProcessSnapshot()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L922-L974`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza o JSON de `system-processes-telemetry` e calcula `% CPU` global (`cpuPct`) e por núcleo (`corePct`) via delta de `ticks` por PID entre amostras consecutivas.
- **Contrato / forma correta de chamar:** `this._applyProcessSnapshot(d)` → array de processos normalizados; atualiza `_prevProcTotalTicks`, `_prevProcTicks`, `_procItems`, `_procSummary`.
- **Chamadores reais e ordem:** `_pollProcessesIfOpen` (L1115), `render` (L1864).
- **Auditoria de engenharia:** Usa `Object.prototype.hasOwnProperty.call(prevMap, pid)` (L943), protege contra reutilização de PID com `ticks >= prevT` (L945), e limita `cpuPct <= 100` e `corePct <= 100 * cores`.
- **Confronto com upstream:** Alinhado ao schema emitido pelo fast-path `awk` em `root/usr/sbin/equipe-dashboard-control:L46-L100` (`pid, name, state, ppid, threads, ticks, rss_kb, vsz_kb, percent, cpu_total_ticks, cores, total_count, running_count, sleeping_count`).

### 36. `_sortAndFilterProcesses()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L976-L1001`) — Nota: S
- **O que faz e papel arquitetural:** Filtra processos por substring de `name` ou `pid` e ordena por `'cpu'`, `'ram'` ou `'name'` com desempates determinísticos.
- **Contrato / forma correta de chamar:** `this._sortAndFilterProcesses(items, sortMode, filterText)` → novo array ordenado (não muta `items`).
- **Chamadores reais e ordem:** `_renderProcessesTable` (L1012).
- **Auditoria de engenharia:** Imutável (`.slice()`), desempate final sempre por `a.pid - b.pid` evitando oscilação visual entre ticks.
- **Confronto com upstream:** N/A.

### 37. `_renderProcessesTable()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1003-L1102`) — Nota: S
- **O que faz e papel arquitetural:** Renderiza a tabela de processos (top 25 ou todos) com barras de CPU/RAM, pill de estado (`R`/`D`/`S`) e indicador de kernel thread (`rss_kb === 0 && (ppid === 2 || pid === 2)`).
- **Contrato / forma correta de chamar:** `this._renderProcessesTable()` sem argumentos.
- **Chamadores reais e ordem:** `_pollProcessesIfOpen` (L1116), `render` (L1865), handlers `click` de ordenação (L1633), `input` de busca (L1648) e `click` de "Mostrar todos" (L1658).
- **Auditoria de engenharia:** 100% XSS-safe (`E()` com arrays + `.textContent`; nomes de processos maliciosos em `/proc/<pid>/stat` são renderizados como nós de texto). Usa `DocumentFragment` + `replaceChildren`.
- **Confronto com upstream:** Detecção de kernel thread `ppid === 2 || pid === 2` (`kthreadd`) correta no Linux.

### 38. `_pollProcessesIfOpen()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1104-L1118`) — Nota: C
- **O que faz e papel arquitetural:** Quando o painel `<details>` de processos está aberto, executa `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-processes-telemetry'])` com throttle de ~2,8s e atualiza a tabela.
- **Contrato / forma correta de chamar:** `this._pollProcessesIfOpen()` → `Promise<void>`.
- **Chamadores reais e ordem:** `_pollOnce` (L1353), listener `toggle` de `procDetails` (L1689).
- **Auditoria de engenharia:**
  1. **Fork contínuo a cada 3s (`L6A-P1-71`):** Como `procDetails` nasce com `open: ''` (L1661), esta função dispara `fs.exec` (`/bin/sh` + `awk` lendo cada `/proc/[0-9]*/stat`) a cada 3s continuamente, mesmo em roteadores MIPS/128 MB, contradizendo o subtítulo `"Leitura Direta Zero-Fork"` (L1704).
  2. **ACL `write` (`L6A-P1-72`):** Invoca `/usr/sbin/equipe-dashboard-control` que só tem permissão em `write.file`.
  3. **Pós-parada (`L6A-P1-70`):** Não verifica `if (self._stopped) return;` ao resolver o `fs.exec`, nem evita reentrância se o usuário alternar `toggle` durante uma execução em curso.
- **Confronto com upstream:** `LuCI.fs.exec` (`fs.js:L268`) realiza fork via `rpcd` `file.exec`; no OpenWrt embarcado, telemetria contínua deve preferir ubus nativo (C/ucode em `rpcd`) ou manter a seção de processos recolhida (`open` omitido) por padrão.
- **Sugestão (Nota < S):**
  - **Antes (L1661):** `const procDetails = E('details', { open: '', class: 'ark-tm-acc-details ark-tm-proc-card' }, [`
  - **Depois:** Remover `open: ''` (ou recolher automaticamente quando `isEco === true`), adicionar guarda `if (self._stopped || self._procInFlight) return;`, e migrar a coleta para script read-only em `/usr/libexec/` ou plugin ubus `rpcd` em `read`.

### 39. `_pollSlowState()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1120-L1146`) — Nota: B
- **O que faz e papel arquitetural:** Ciclo lento (15s) que recarrega topologia WAN (`network.interface.dump`), mapa MAC→hostname (`getHostHints` + `getDHCPLeases`) e, quando há PPE/WED, executa `system-hardware-info` para atualizar contagem de fluxos offloaded.
- **Contrato / forma correta de chamar:** `this._pollSlowState()` → `Promise<void>`.
- **Chamadores reais e ordem:** `_pollOnce` (L1350).
- **Auditoria de engenharia:**
  1. **ACL `write` (`L6A-P1-72`):** L1126 chama `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-hardware-info'])`, restrito a `"write"`.
  2. **Cadência desalinhada com cache (`L6A-P1-71`):** Dispara a cada 15s (L1348), mas `equipe-dashboard-control:L206` mantém cache de 30s (`_ark_cache_ttl=30`), gerando fork inútil a cada segundo ciclo.
  3. **Estado desatualizado (`L6A-P2-71`):** Atualiza `self._wanTopo` (L1131), mas não atualiza `self._devRoleMap`, `netScopeSelect` nem `self._radios` (se PPPoE reconectar com novo dispositivo ou canal Wi-Fi mudar por DFS, os rótulos permanecem obsoletos).
  4. **Pós-parada (`L6A-P1-70`):** Não verifica `if (self._stopped) return;` no `.then()`.
- **Confronto com upstream:** `network.interface.dump` e `luci-rpc` são chamadas ubus leves (sem fork).
- **Sugestão (Nota < S):** Alinhar ciclo de `system-hardware-info` para `>= 30000 ms` (ou ler contador PPE via ubus/helper read-only), atualizar `_devRoleMap` junto com `_wanTopo` e checar `self._stopped`.

### 40. `_updateOffloadBadge()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1148-L1165`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o badge de aceleração do cabeçalho (`Hardware Offload (PPE/WED) · N fluxos`, `SQM CAKE Ativo` ou `Encaminhamento Kernel`).
- **Contrato / forma correta de chamar:** `this._updateOffloadBadge()`.
- **Chamadores reais e ordem:** `_pollSlowState` (L1138), `render` (L1857).
- **Auditoria de engenharia:** Usa `.textContent` e `.className` com literais; seguro contra campos ausentes.
- **Confronto com upstream:** Reflete corretamente a exclusividade mútua entre PPE/WED e SQM (AL-ARK-017).

### 41. `_updateStatusUi()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1167-L1196`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza o badge de estado (`AO VIVO`, `REPOUSO (5s)`, `PAUSA POR INATIVIDADE`, `PAUSADO`) e o banner de inatividade conforme `_manualPaused`, `_pauseState` e `_intervalMs`.
- **Contrato / forma correta de chamar:** `this._updateStatusUi()`.
- **Chamadores reais e ordem:** `_pollOnce` (L1315), `render` (L1858), handlers `click` (L1467, L1483, L1500, L1530), `onActivity` (L1887).
- **Auditoria de engenharia:** Mutação limpa via `.textContent` e `classList`. Sem XSS ou vazamentos.
- **Confronto com upstream:** N/A.

### 42. `_applyTickSnapshot()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1198-L1301`) — Nota: B
- **O que faz e papel arquitetural:** Processa os 6 arquivos `/proc` lidos em cada tick rápido, atualiza ring buffers de 60 amostras, KPIs, gráfico de CPU, barras por núcleo, memória/swap/conntrack, gráfico/tabela de rede e cartões Wi-Fi.
- **Contrato / forma correta de chamar:** `this._applyTickSnapshot(snap, rpcMs)`.
- **Chamadores reais e ordem:** `_pollOnce` (L1334), `render` (L1868).
- **Auditoria de engenharia:**
  1. 100% livre de `innerHTML`; atualiza nós pré-referenciados em `this._dom` com excelente performance.
  2. **Defeito (`L6A-P2-71`):** Em L1263 (`if (dom.coreNodes && dom.coreNodes.length === cpuStats.cores.length)`), se `load()` recebeu `statRaw === ''` (falha transitória inicial), `render()` criou apenas 1 cartão fallback (`cpu0`, L1441). Nos ticks seguintes em um roteador quad-core (`cpuStats.cores.length === 4 !== 1`), **as barras por núcleo jamais serão atualizadas**.
- **Confronto com upstream:** Leituras `/proc/*` conformes ao kernel Linux.
- **Sugestão (Nota < S):** Reconstruir `coresGrid`/`dom.coreNodes` quando `cpuStats.cores.length > 0 && dom.coreNodes.length !== cpuStats.cores.length` (mesmo padrão já usado em `_renderThermalSensors` L670).

### 43. `_pollOnce()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1303-L1360`) — Nota: C
- **O que faz e papel arquitetural:** Executa um ciclo completo de telemetria (6 `fs.read` em `/proc/*`), dispara os ciclos médio (3s), lento (15s) e processos (3s se aberto) quando vencidos, e reagenda o próximo tick via `_scheduleNext()`.
- **Contrato / forma correta de chamar:** `this._pollOnce()` → `Promise`.
- **Chamadores reais e ordem:** `_scheduleNext` (L1371), `render` (L1912), handlers de UI (L1468, L1486, L1531), `onActivity` (L1888), `visibilitychange` (L1902).
- **Auditoria de engenharia:**
  1. **Corrida pós-`_stopPolling()` (`L6A-P1-70`):** Quando `_stopPolling()` é chamado com `Promise.all` em voo, `.then()` (L1330) **não verifica `if (self._stopped) return;`** — ainda executa `_applyTickSnapshot()` e dispara `extra` (`_pollMediumMetrics`, `_pollSlowState`, `_pollProcessesIfOpen`), disparando novas RPCs/forks após o encerramento da view.
  2. **Stall do ticker 1s (`L6A-P1-70`):** L1355 retorna `Promise.all(extra)`, mantendo `self._pollInFlight = true` até que forks lentos (`system-processes-telemetry` / `system-hardware-info`) terminem; em SoCs carregados, isso atrasa a cadência de 1s de CPU/rede e bloqueia cliques manuais de retomada.
  3. **Dependência de `AbortController` (`L6A-P2-70`):** L1306 retorna sem agendar próximo timer quando `document.hidden === true`, confiando em `visibilitychange` (L1894), que só é anexado se `typeof AbortController === 'function'` (L1879).
  4. **L1307-L1310:** Verificação `document.body.contains(this._rootEl)` é boa proteção contra vazamento em desmontagem dinâmica de DOM.
- **Confronto com upstream:** `LuCI.poll` (`luci.js:L1004-L1158`) isola cada tarefa por `e.r` independente para que uma tarefa lenta (ex.: 15s) não bloqueie outra de 1s.
- **Sugestão (Nota < S):**
  - **Antes (L1330-L1359):**
    ```js
    ]).then(function(res) {
        ...
        return extra.length ? Promise.all(extra) : null;
    }).catch(function() {}).finally(function() {
        self._pollInFlight = false;
        self._scheduleNext();
    });
    ```
  - **Depois:**
    ```js
    ]).then(function(res) {
        if (self._stopped || (self._rootEl && document.body && !document.body.contains(self._rootEl))) {
            self._stopPolling();
            return;
        }
        ...
        if (!self._mediumInFlight && (!self._lastMediumAt || (nowMs - self._lastMediumAt) >= 2800)) {
            self._lastMediumAt = nowMs; self._mediumInFlight = true;
            self._pollMediumMetrics(nowMs, 3).finally(function() { self._mediumInFlight = false; });
        }
        // mesmo desacoplamento com in-flight guard para slow e processes
    }).catch(function() {}).finally(function() {
        self._pollInFlight = false;
        self._scheduleNext();
    });
    ```
  - Impacto: elimina RPCs pós-unmount e impede que forks de 3s/15s travem o gráfico 1s.

### 44. `_scheduleNext()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1362-L1372`) — Nota: A
- **O que faz e papel arquitetural:** Cancela qualquer `setTimeout` pendente e agenda o próximo `_pollOnce` respeitando `_stopped`, `_manualPaused`, `idle_paused`, `document.hidden` e `idle_slow` (mín. 5s).
- **Contrato / forma correta de chamar:** `this._scheduleNext()`.
- **Chamadores reais e ordem:** `_pollOnce` (L1358), `nocBtn` click (L1501).
- **Auditoria de engenharia:** Cancela `this._timer` antes de reagendar (sem duplicação de timers). Respeita `document.hidden`. Usa `L.bind(this._pollOnce, this)` (presume global `L` no navegador; no Node só é chamado se `render()` agendar).
- **Confronto com upstream:** `L.bind` é estável em LuCI 19.07–25.12 (`luci.js`).
- **Sugestão (Nota < S):** Usar `this._pollOnce.bind(this)` para reduzir acoplamento a `L.bind` caso reutilizado em ambiente sem `L`.

### 45. `_stopPolling()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1374-L1384`) — Nota: S
- **O que faz e papel arquitetural:** Marca `_stopped = true`, limpa `_timer` com `clearTimeout` e chama `this._abortCtrl.abort()` removendo todos os listeners globais de `document`/`window`.
- **Contrato / forma correta de chamar:** `this._stopPolling()`.
- **Chamadores reais e ordem:** `_pollOnce` (L1308), `render` (L1387), `pagehide` listener (L1906).
- **Auditoria de engenharia:** Idempotente e seguro contra exceções no `abort()`. Libera completamente timers e listeners globais anexados via `signal`.
- **Confronto com upstream:** Padrão moderno DOM `AbortController` para teardown determinístico.

### 46. `render()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1386-L1915`) — Nota: B
- **O que faz e papel arquitetural:** Lifecycle `LuCI.view#render`: inicializa estado interno, constrói toda a árvore DOM com `E()`, aplica o snapshot inicial (processos + `/proc`), registra listeners globais (`pointerdown`, `keydown`, `touchstart`, `wheel`, `visibilitychange`, `pagehide`) sob `AbortController`, e agenda o 1º ciclo de delta em 250ms.
- **Contrato / forma correta de chamar:** `render(loaded)` → `HTMLElement` (`#ark-tm-root`), invocado por `LuCI.view.__init__()` (`luci.js:L1902`).
- **Chamadores reais e ordem:** Runtime LuCI `View.__init__` (`luci.js:L1902`).
- **Auditoria de engenharia:**
  1. **Zero `innerHTML` / XSS-safe:** Todo nó criado via `E()` com arrays de filhos.
  2. **Cleanup seguro em re-render:** Chama `this._stopPolling()` no topo (L1387) antes de recriar `AbortController`.
  3. **Defeitos encontrados:**
     - `procDetails` com `open: ''` (L1661) ativa fork a cada 3s por padrão (`L6A-P1-71`).
     - Fallback sem `AbortController` (L1879) deixa `visibilitychange`/`pagehide` sem registro (`L6A-P2-70`).
     - Arrays aninhados redundantes `[ _t('CPU Total') ]`, `[ _t('SoftIRQ (Rede)') ]`, `[ _t('Download (RX)') ]`, `[ _t('Upload (TX)') ]` (L1724-L1725, L1767-L1768) (`L6A-P2-71`).
     - Cabeçalho `Link PHY RX / TX` invertido face a `↓ / ↑` (L1802) (`L6A-P2-71`).
     - Listener `toggle` em `procDetails` (L1686) não passa `{ signal: sig }` (inofensivo para GC mas inconsistente).
- **Confronto com upstream:** Retorna `Node` conforme `LuCI.view#render` (`luci.js:L1935-L1963`).
- **Sugestão (Nota < S):** Corrigir `open` de `procDetails`, anexar fallback de `visibilitychange`/`pagehide` fora do `if (AbortController)` guardando referências para `removeEventListener` em `_stopPolling()`, e remover colchetes extras em L1724-L1725/L1767-L1768.

### 47. `cadSeg` botão `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1459-L1469`) — Nota: S
- **O que faz e papel arquitetural:** Altera a cadência de polling (`1s`/`2s`/`5s`), sai de pausa/repouso, atualiza estado visual dos botões e dispara `_pollOnce()`.
- **Contrato / forma correta de chamar:** Event handler `click` registrado via `E('button', { click })`.
- **Chamadores reais e ordem:** Clique do usuário nos botões `1s`/`2s`/`5s` construídos em `render()` (L1455-L1473).
- **Auditoria de engenharia:** Sincroniza `pauseBtn`, `cadButtons` e `_updateStatusUi()` consistentemente via `.textContent` e `classList`.
- **Confronto com upstream:** Uso canônico de binding de evento em `E()` (`luci.js` `DOM.attr`).

### 48. `pauseBtn` `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1479-L1488`) — Nota: A
- **O que faz e papel arquitetural:** Alterna `_manualPaused`, atualiza rótulo (`Pausar`/`Retomar`) e retoma `_pollOnce()` quando despausado.
- **Contrato / forma correta de chamar:** Event handler `click` de `pauseBtn`.
- **Chamadores reais e ordem:** Clique do usuário em `pauseBtn` (`render()` L1476-L1489).
- **Auditoria de engenharia:** Ao pausar, deixa `_timer` expirar até o próximo tick (onde `_pollOnce` retorna sem reagendar) em vez de chamar `clearTimeout(self._timer)` imediatamente — detalhe menor, sem vazamento.
- **Confronto com upstream:** Padrão `E()`.
- **Sugestão (Nota < S):** Chamar `if (self._manualPaused && self._timer) { window.clearTimeout(self._timer); self._timer = null; }` para cancelamento imediato.

### 49. `nocBtn` `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1495-L1502`) — Nota: S
- **O que faz e papel arquitetural:** Alterna `_nocMode` (desativa auto-pausa por inatividade enquanto aba visível), reseta `_pauseState` e garante agendamento se não pausado manualmente.
- **Contrato / forma correta de chamar:** Event handler `click` de `nocBtn`.
- **Chamadores reais e ordem:** Clique do usuário em `nocBtn` (`render()` L1491-L1503).
- **Auditoria de engenharia:** Limpo, sem efeitos colaterais indevidos.
- **Confronto com upstream:** Padrão `E()`.

### 50. `backCockpitBtn` `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1514-L1517`) — Nota: B
- **O que faz e papel arquitetural:** Interrompe o timer antes da navegação de retorno ao painel principal (`admin/equipe-dashboard`) para evitar requisições RPC abortadas durante a troca de página.
- **Contrato / forma correta de chamar:** Event handler `click(ev)` no elemento `<a id="ark-tm-back-cockpit">`.
- **Chamadores reais e ordem:** Clique do usuário em `backCockpitBtn` (`render()` L1508-L1518).
- **Auditoria de engenharia:** **Defeito (`L6A-P2-70`):** Ignora modificadores (`ev.ctrlKey || ev.metaKey || ev.shiftKey || ev.button !== 0`). Se o usuário abrir o painel principal em **nova aba** com Ctrl/Cmd+clique, a aba atual de telemetria tem `_manualPaused = true` e `_timer` cancelado silenciosamente **sem atualizar** `pauseBtn` nem o badge `AO VIVO` (UI fica travada dizendo `AO VIVO` enquanto está pausada). Além disso, em navegação normal, deveria chamar `self._stopPolling()`.
- **Confronto com upstream:** Padrão DOM MouseEvent.
- **Sugestão (Nota < S):**
  - **Antes (L1514-L1517):** `click: function() { self._manualPaused = true; if (self._timer) { clearTimeout(self._timer); self._timer = null; } }`
  - **Depois:** `click: function(ev) { if (ev.ctrlKey || ev.metaKey || ev.shiftKey || ev.altKey || ev.button !== 0) return; self._stopPolling(); }`

### 51. `idleBanner` "Retomar agora" `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1526-L1532`) — Nota: S
- **O que faz e papel arquitetural:** Reativa polling imediatamente a partir do banner de repouso/inatividade.
- **Contrato / forma correta de chamar:** Event handler `click` do botão dentro de `idleBanner`.
- **Chamadores reais e ordem:** Clique do usuário no banner (`render()` L1523-L1533).
- **Auditoria de engenharia:** Atualiza `_lastActivityAt`, `_pauseState`, `_manualPaused`, UI e dispara `_pollOnce()`.
- **Confronto com upstream:** Padrão `E()`.

### 52. `makeKpi()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1537-L1546`) — Nota: S
- **O que faz e papel arquitetural:** Fábrica local de cartões KPI retornando `{ card, valEl, subEl }` para atualizações cirúrgicas posteriores.
- **Contrato / forma correta de chamar:** `makeKpi(labelText)` → `{ card, valEl, subEl }`.
- **Chamadores reais e ordem:** `render()` (L1547-L1551: CPU, RAM, WAN, Temperatura, Conntrack).
- **Auditoria de engenharia:** Limpa, XSS-safe (`E()` com arrays).
- **Confronto com upstream:** Padrão `E()`.

### 53. `netScopeSelect` `change` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1608-L1611`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `_netScope` conforme o `<select>` e redesenha imediatamente o gráfico de rede (`_redrawNetChart()`).
- **Contrato / forma correta de chamar:** Event handler `change(ev)`.
- **Chamadores reais e ordem:** Alteração do seletor de interface (`render()` L1605-L1612).
- **Auditoria de engenharia:** Síncrono, sem chamadas RPC extras (reutiliza histórico `_histNet`).
- **Confronto com upstream:** Padrão `E()`.

### 54. `procSortSeg` botão `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1630-L1634`) — Nota: S
- **O que faz e papel arquitetural:** Alterna modo de ordenação dos processos (`cpu`/`ram`/`name`), atualiza estado visual `is-active` e re-renderiza a tabela localmente.
- **Contrato / forma correta de chamar:** Event handler `click`.
- **Chamadores reais e ordem:** Clique nos 3 botões de ordenação (`render()` L1625-L1638).
- **Auditoria de engenharia:** Re-renderização puramente local sem disparar `fs.exec`.
- **Confronto com upstream:** Padrão `E()`.

### 55. `procSearch` `input` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1646-L1649`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `_procFilter` a cada digitação e filtra a tabela de processos localmente.
- **Contrato / forma correta de chamar:** Event handler `input(ev)`.
- **Chamadores reais e ordem:** Entrada de texto em `#ark-tm-proc-search` (`render()` L1640-L1650).
- **Auditoria de engenharia:** Rápido para lista típica de 60–150 processos de roteador; XSS-safe.
- **Confronto com upstream:** Padrão `E()`.

### 56. `procMoreBtn` `click` handler (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1656-L1659`) — Nota: S
- **O que faz e papel arquitetural:** Alterna exibição entre top 25 processos e lista completa (`_procShowAll`).
- **Contrato / forma correta de chamar:** Event handler `click`.
- **Chamadores reais e ordem:** Clique em `#ark-tm-proc-more` (`render()` L1651-L1660).
- **Auditoria de engenharia:** Simples e determinístico.
- **Confronto com upstream:** Padrão `E()`.

### 57. `onActivity()` (`root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1882-L1890`) — Nota: S
- **O que faz e papel arquitetural:** Listener passivo de interação do usuário (`pointerdown`, `keydown`, `touchstart`, `wheel`) gerenciado por `AbortController` que renova `_lastActivityAt` e sai imediatamente do estado `idle_slow`/`idle_paused`.
- **Contrato / forma correta de chamar:** EventListener passivo anexado em `render()` (L1891-L1893) com `{ passive: true, signal: sig }`.
- **Chamadores reais e ordem:** Eventos DOM em `document` (L1891-L1893); removido automaticamente em `_stopPolling()` via `this._abortCtrl.abort()`.
- **Auditoria de engenharia:** Usa `{ passive: true }` (zero jank de scroll/touch) e `signal` (zero vazamento de listener).
- **Confronto com upstream:** Padrão WHATWG DOM EventTarget + AbortSignal.

---

## 2. Protocolos LuCI (`root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js`)

- **Funções encontradas: 4 (1 por arquivo) | Funções auditadas: 4/4**
- **Comando de contagem:** `for f in root/www/luci-static/resources/protocol/{rmnet,tayga,vxlan,vxlan6}.js; do sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh "$f"; done` → `1` função (`getI18n`) em cada arquivo.
- **Como o LuCI upstream carrega estes arquivos:** Em `modules/luci-base/htdocs/luci-static/resources/network.js:L104-L127`, `getProtocolHandlers()` chama `ubus call luci-rpc get_proto_handlers` e faz `L.require('protocol.' + p)` para cada protocolo registrado no `netifd`. A assinatura oficial de `network.registerProtocol(protoname, methods)` (`network.js:L821-L852`, `https://openwrt.github.io/luci/jsapi/luci/network`) aplica defaults `isFloating: () => false`, `isVirtual: () => spec?.no_device == true` e `renderFormOptions: () => {}`.
- **Verificação de colisão upstream (`openwrt/luci` branches `openwrt-24.10` e `openwrt-25.12`):**
  - `protocols/luci-proto-vxlan` **EXISTE** em `openwrt-24.10` e `openwrt-25.12` e instala `/www/luci-static/resources/protocol/vxlan.js` (9.391 B) e `/www/luci-static/resources/protocol/vxlan6.js` (9.396 B) → **COLISÃO DIRETA DE ARQUIVO DE PACOTE (`L6A-P0-70`)**.
  - `luci-proto-tayga` e `luci-proto-rmnet` **NÃO existem** em `openwrt/luci` (`openwrt-24.10`/`25.12`); `tayga` existe apenas como pacote netifd em `openwrt/packages` (`ipv6/tayga`), e `rmnet` é protocolo Qualcomm QSDK/modem fora do `luci-proto-qmi` → **sem colisão de pacote**, porém stubs incompletos (`L6A-P1-73`).

### 2.1 `getI18n()` (`root/www/luci-static/resources/protocol/rmnet.js:L1-L5`) — Nota: B
- **O que faz e papel arquitetural:** Registra o protocolo `'rmnet'` no registro global de `LuCI.network` fornecendo apenas o rótulo traduzível `'Qualcomm RMNET'`.
- **Contrato / forma correta de chamar:** Carregado sob demanda via `L.require('protocol.rmnet')` por `network.js:L117` quando `netifd` anuncia handler `rmnet`.
- **Chamadores reais e ordem:** `modules/luci-base/htdocs/luci-static/resources/network.js:L117` (nenhum chamador direto no ARK Router).
- **Auditoria de engenharia:** Sintaxe e `'use strict'` corretas; sem colisão com pacotes upstream em `openwrt-24.10`/`25.12`. **Defeito (`L6A-P1-73`):** não implementa `isFloating`, `isVirtual`, `getIfname` nem `renderFormOptions` — se um firmware QSDK expuser `rmnet`, o editor de interface LuCI abre sem nenhum campo de configuração de APN/device/VLAN/mux.
- **Confronto com upstream:** `https://openwrt.github.io/luci/jsapi/luci/network` e `modules/luci-base/htdocs/luci-static/resources/network.js:L821-L852`.
- **Sugestão (Nota < S, `L6A-P1-73`):** Se o objetivo for suportar `rmnet` em dispositivos QCA/QSDK, implementar ao menos `isFloating()`, `getPackageName()` e `renderFormOptions(s)` (ou remover o arquivo se nenhum perfil suportar `rmnet`):
```js
// Antes (root/www/luci-static/resources/protocol/rmnet.js:L1-L5)
'use strict';
'require network';
return network.registerProtocol('rmnet', {
	getI18n: function() { return _('Qualcomm RMNET'); }
});

// Depois (ou remover o arquivo se fora de escopo)
'use strict';
'require form';
'require network';
return network.registerProtocol('rmnet', {
	getI18n: function() { return _('Qualcomm RMNET'); },
	getPackageName: function() { return 'rmnet'; },
	isFloating: function() { return true; },
	isVirtual: function() { return true; },
	renderFormOptions: function(s) {
		var o = s.taboption('general', form.Value, 'device', _('Modem device'));
		o.rmempty = false;
	}
});
```

### 2.2 `getI18n()` (`root/www/luci-static/resources/protocol/tayga.js:L1-L5`) — Nota: B
- **O que faz e papel arquitetural:** Registra o protocolo `'tayga'` no `LuCI.network` retornando apenas `'TAYGA (NAT64)'`.
- **Contrato / forma correta de chamar:** Carregado via `L.require('protocol.tayga')` por `network.js:L117` quando o pacote `tayga` (`openwrt/packages` `ipv6/tayga/files/tayga.sh`) registra o handler no `netifd`.
- **Chamadores reais e ordem:** `network.js:L117` (nenhum chamador direto no ARK Router; ARK usa Jool para NAT64).
- **Auditoria de engenharia:** Sem colisão com `openwrt/luci` (não há `luci-proto-tayga` em 24.10/25.12). **Defeito (`L6A-P1-73`):** `tayga.sh` cria interface virtual TUN `tayga-<iface>`, mas este stub omite `network.registerPatternVirtual(/^tayga-.+$/)`, `isVirtual: () => true`, `isFloating: () => true`, `getIfname()`, `getPackageName: () => 'tayga'` e `renderFormOptions(s)` (`prefix`, `ipv4_addr`, `dynamic_pool`, `ipv6_addr`), impossibilitando configurar TAYGA pelo LuCI.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/ipv6/tayga/files/tayga.sh` (`scan_tayga` cria `tayga-$1`) e `network.js:L821-L864`.
- **Sugestão (Nota < S, `L6A-P1-73`):** Completar os métodos obrigatórios de protocolo virtual (`registerPatternVirtual`, `isVirtual`, `isFloating`, `getIfname`, `renderFormOptions`) ou remover o arquivo (já que o ARK Router usa Jool para NAT64):
```js
// Antes (root/www/luci-static/resources/protocol/tayga.js:L1-L5)
'use strict';
'require network';
return network.registerProtocol('tayga', {
	getI18n: function() { return _('TAYGA (NAT64)'); }
});

// Depois (se optar por manter suporte a TAYGA; caso contrário, remover o arquivo)
'use strict';
'require form';
'require network';
network.registerPatternVirtual(/^tayga-.+$/);
return network.registerProtocol('tayga', {
	getI18n: function() { return _('TAYGA (NAT64)'); },
	getIfname: function() { return this._ubus('l3_device') || 'tayga-%s'.format(this.sid); },
	getPackageName: function() { return 'tayga'; },
	isFloating: function() { return true; },
	isVirtual: function() { return true; },
	renderFormOptions: function(s) {
		s.taboption('general', form.Value, 'prefix', _('NAT64 Prefix'));
		s.taboption('general', form.Value, 'ipv4_addr', _('Router IPv4 Address'));
		s.taboption('general', form.Value, 'dynamic_pool', _('Dynamic IPv4 Pool'));
		s.taboption('general', form.Value, 'ipv6_addr', _('Router IPv6 Address'));
	}
});
```

### 2.3 `getI18n()` (`root/www/luci-static/resources/protocol/vxlan.js:L1-L5`) — Nota: D
- **O que faz e papel arquitetural:** Stub de 5 linhas registrando o protocolo `'vxlan'` apenas com `getI18n: () => _('VXLAN (Virtual eXtensible LAN)')`.
- **Contrato / forma correta de chamar:** Carregado via `L.require('protocol.vxlan')` por `network.js:L117`.
- **Chamadores reais e ordem:** `network.js:L117` e `Makefile:L83,L93` (`$(CP) ./root/* $(1)/`).
- **Auditoria de engenharia:** **Defeito P0 (`L6A-P0-70`):**
  1. **Colisão de pacote (`opkg`/`apk`):** `luci-proto-vxlan` upstream (branches `openwrt-24.10` e `openwrt-25.12`) é dono oficial de `/www/luci-static/resources/protocol/vxlan.js` (9.391 B). Instalar `luci-proto-vxlan` junto com `luci-app-ark-router` falha com erro de conflito de arquivos (`check_data_file_clashes` no `opkg`; `trying to overwrite ... owned by luci-app-ark-router` no `apk`).
  2. **Regressão funcional grave:** O arquivo upstream implementa `network.registerPatternVirtual(/^vxlan-.+$/)`, `getIfname`, `getPackageName`, `isFloating: true`, `isVirtual: true`, `getDevices`, `containsDevice` e as opções de formulário em `renderFormOptions` (`peeraddr`, `ipaddr`, `vid`, `port`, `tunlink`, `mtu`, `ttl`, `tos`, `rxcsum`, `txcsum`, `macaddr`). O stub do ARK apaga toda essa funcionalidade e deixa `isFloating() === false` (default de `network.js:L828`).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan.js` (idêntico em `openwrt-25.12`).
- **Sugestão (Nota < S):**
  - **Antes:** Empacotar stub `root/www/luci-static/resources/protocol/vxlan.js` dentro de `luci-app-ark-router`.
  - **Depois:** **Remover** `root/www/luci-static/resources/protocol/vxlan.js` do repositório/pacote e, caso suporte a VXLAN seja desejado, depender de (ou sugerir) `+luci-proto-vxlan` upstream.
  - **Impacto:** Elimina falha de instalação `opkg`/`apk` e restaura a configuração completa RFC 7348 de VXLAN.

### 2.4 `getI18n()` (`root/www/luci-static/resources/protocol/vxlan6.js:L1-L5`) — Nota: D
- **O que faz e papel arquitetural:** Stub de 5 linhas registrando `'vxlan6'` apenas com `getI18n: () => _('VXLAN6 (IPv6)')`.
- **Contrato / forma correta de chamar:** Carregado via `L.require('protocol.vxlan6')` por `network.js:L117`.
- **Chamadores reais e ordem:** `network.js:L117` e `Makefile:L83,L93`.
- **Auditoria de engenharia:** **Defeito P0 (`L6A-P0-70`):** Colisão idêntica com `luci-proto-vxlan` upstream (`openwrt-24.10` e `openwrt-25.12`), cujo `/www/luci-static/resources/protocol/vxlan6.js` tem 9.396 B com `registerPatternVirtual(/^vxlan-.+$/)`, `isVirtual: true`, `isFloating: true`, `getIfname`, `getDevices`, `containsDevice` e `renderFormOptions` completo para VXLANv6.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan6.js` (idêntico em `openwrt-25.12`).
- **Sugestão (Nota < S):** **Remover** `root/www/luci-static/resources/protocol/vxlan6.js` do pacote `luci-app-ark-router` e utilizar o pacote oficial `luci-proto-vxlan`.

---

## 3. Bundles i18n (`root/www/luci-static/resources/view/equipe-dashboard/i18n.{en,es,pt-br}.js`) — Estrutura e Carregamento

- **Escopo:** Auditoria estrita de estrutura, pipeline de build, carregamento (`src/core/i18n/loader.js` e `telemetry.js:L45-L63`), tamanho/parse/rede, cacheabilidade e riscos de `<script>` dinâmico (conteúdo das traduções não auditado; inspeção via `head -c 600`, `tail -c 600` e medição de bytes/chaves).

### Métricas Reais Medidos

| Arquivo | Tamanho bruto | `dist/minified` (`esbuild`) | Gzip bruto | Gzip minificado | Chaves | Carregado em runtime? |
|---------|--------------:|----------------------------:|-----------:|----------------:|-------:|-----------------------|
| `i18n.en.js` | 401.009 B (~391,6 KiB) | 400.513 B (-0,12%) | 130.319 B | 130.552 B (**+233 B**) | 3.931 | Sim, se idioma = `en` (ou fallback indevido em `loader.js:L25`) |
| `i18n.es.js` | 398.049 B (~388,7 KiB) | 397.665 B (-0,10%) | 118.697 B | 118.815 B (**+118 B**) | 3.562 | Sim, se idioma = `es` |
| `i18n.pt-br.js` | 155 B | 59 B | 161 B | 79 B | 0 | **Nunca** (`loader.js:L14` e `telemetry.js:L49` dão retorno antecipado para `'pt-br'`) |

### 3.1 `i18n.en.js` (`root/www/luci-static/resources/view/equipe-dashboard/i18n.en.js:L1-L8`) — Nota: B
- **O que faz e papel arquitetural:** IIFE clássica que valida `ARK_I18N_VERSION === '2.2.31'` contra `window.ARK_BUILD_VERSION` e atribui objeto literal de 3.931 chaves PT-BR→EN diretamente a `window.ARK_I18N_EN`.
- **Contrato / forma correta de chamar:** Carregado sob demanda via `<script src=".../i18n.en.js?v=<ARK_ASSET_REV>">` por `src/core/i18n/loader.js:L28-L42` (`loadDashboardLanguage`) e `telemetry.js:L45-L63` (`tmLoadLanguage`).
- **Chamadores reais e ordem:** `src/core/i18n/loader.js:L31`, `telemetry.js:L56`, `scripts/build_minified_assets.py:L48-L50`.
- **Auditoria de engenharia (`L6A-P1-74`):**
  1. **Flash e custo no perfil Lite:** `i18n.en.js` + `i18n.es.js` somam **799 KB brutos** (~249 KB gzip/SquashFS) dentro de todo pacote `luci-app-ark-router` (mesmo para usuários PT-BR em roteadores 16 MB SPI Flash). `esbuild --minify` economiza apenas 496 B e piora o gzip em +233 B.
  2. **Rede sem compressão no `uhttpd`:** Em `openwrt/uhttpd/master/file.c`, o `uhttpd` **não** comprime respostas estáticas sob demanda nem serve `.js.gz` pré-comprimidos. Cada cliente EN baixa **401 KB descomprimidos** em texto puro antes da tradução da tela (e em `telemetry.js:L517` bloqueando `load()` antes de `render()`).
  3. **Cacheabilidade imperfeita:** `uhttpd/file.c:L356-L357,L370,L427` envia `ETag` e `Last-Modified` (suportando `304 Not Modified`), porém **sem** `Cache-Control: public, max-age=..., immutable` — forçando revalidação condicional (1 RTT) a cada navegação apesar da querystring `?v=<ARK_ASSET_REV>`. Além disso, `ARK_ASSET_REV` (`header.ut:L11-L13`) deriva apenas de `overview.js` e `ark-theme.js`, ignorando o `mtime` de `i18n.en.js` (pode servir dicionário obsoleto se só `i18n.en.js` mudar, ou invalidar cache de 400 KB quando só `ark-theme.js` muda).
  4. **Injeção dinâmica via `<script>` e bugs dos loaders:**
     - `src/core/i18n/loader.js:L25` faz `const targetLang = (lang === 'es' ? 'es' : 'en');` após checar apenas `lang === 'pt-br'` (L14). Se `lang` chegar como `'pt_br'` (formato LuCI UCI `luci.main.lang`!) ou `'auto'`, o loader **baixa 401 KB de `i18n.en.js`** e traduz o painel de um usuário brasileiro para inglês!
     - Nem `loader.js` nem `telemetry.js` deduplicam chamadas concorrentes antes de `onload` (duas chamadas simultâneas anexam duas tags `<script>` e transferem 800 KB).
     - Segurança: `targetLang` é restrito a `'en'|'es'` (sem path traversal/SSRF/XSS via nome), porém `<script>` clássico executa código JS arbitrário na origem administrativa (incompatível com CSP `script-src` restrito a hashes/nonces) e exige parse completo de literal de objeto JS (mais lento na main thread que `fetch()` + `JSON.parse()` sobre `.json`).
- **Confronto com upstream:** LuCI nativo compila `.po` para binários compactos `.lmo` servidos por `/cgi-bin/luci/admin/translations/<lang>` (carregados em pacotes separados `luci-i18n-*`, não embutidos no pacote base Lite). `uhttpd/file.c:L356-L453` confirma apenas `ETag`/`Last-Modified`/`304`, sem `gzip`.
- **Sugestão (Nota < S):**
  - **Curto prazo (Antes → Depois em `src/core/i18n/loader.js:L11-L26`):** Normalizar `lang` (`pt_br`/`pt`/`auto` → `'pt-br'`), deduplicar Promise em voo por idioma, remover `<script>` em `onerror`, e trocar `<script>` JS por `fetch(L.resource('view/equipe-dashboard/i18n.' + targetLang + '.json?v=...')).then(r => r.json())`.
  - **Estrutural:** Separar pacotes `luci-i18n-ark-router-en` / `luci-i18n-ark-router-es` (ou migrar 100% para `.lmo` nativo do LuCI), economizando ~799 KB no pacote Lite.

### 3.2 `i18n.es.js` (`root/www/luci-static/resources/view/equipe-dashboard/i18n.es.js:L1-L8`) — Nota: B
- **O que faz e papel arquitetural:** IIFE idêntica à `i18n.en.js`, populando `window.ARK_I18N_ES` com 3.562 chaves PT-BR→ES (398.049 B brutos, 118.697 B gzip).
- **Contrato / forma correta de chamar:** Carregado sob demanda via `<script src=".../i18n.es.js?v=<ARK_ASSET_REV>">` por `src/core/i18n/loader.js:L31` e `telemetry.js:L56`.
- **Chamadores reais e ordem:** `src/core/i18n/loader.js:L31`, `telemetry.js:L56`, `scripts/build_minified_assets.py:L53-L55`.
- **Auditoria de engenharia (`L6A-P1-74`):** Mesmos problemas estruturais de `i18n.en.js`: ~398 KB transferidos sem gzip pelo `uhttpd`, sem `Cache-Control: immutable`, sem `mtime` em `ARK_ASSET_REV`, sem deduplicação de `<script>` em voo, e `esbuild --minify` infla gzip em +118 B.
- **Confronto com upstream:** `uhttpd/file.c:L356-L453` e pacotes `luci-i18n-*` upstream.
- **Sugestão (Nota < S):** Mesma recomendação de `i18n.en.js`: migrar para `.json` via `fetch()` (ou `.lmo` nativo em pacote separado) + deduplicação de carregamento.

### 3.3 `i18n.pt-br.js` (`root/www/luci-static/resources/view/equipe-dashboard/i18n.pt-br.js:L1-L5`) — Nota: B
- **O que faz e papel arquitetural:** Stub IIFE vazio que define `window.ARK_I18N_PT_BR = {}` (155 B bruto, 59 B minificado).
- **Contrato / forma correta de chamar:** Não é chamado em runtime por nenhum arquivo.
- **Chamadores reais e ordem:** Apenas referenciado pelo pipeline de build/deploy (`scripts/build_minified_assets.py:L58-L60`, `scripts/deploy_direct.py`, `scripts/bump_version.py:L93`). Tanto `src/core/i18n/loader.js:L14` quanto `telemetry.js:L49` retornam `Promise.resolve()` antes de tocar qualquer script quando `lang === 'pt-br'`.
- **Auditoria de engenharia (`L6A-P1-74`):** Artefato morto mantido no build/pacote/bump de versão sem consumidor em runtime (gera uma invocação desnecessária de `esbuild` a cada build).
- **Confronto com upstream:** N/A.
- **Sugestão (Nota < S):** Remover `i18n.pt-br.js` e sua entrada em `scripts/build_minified_assets.py` (ou documentar contrato explícito se algum teste externo depender dele).

---

## 4. Templates LuCI (ucode & Lua) e `uci-defaults` de Tema

### Verificação Global Anti-Duplicação com `root/www/luci-static/ark/ark-theme.js`
- **Comando de verificação:** `rg -n 'Escape|keydown|showModal|hideModal|ark-menu-toggle|ark-sidebar|ARK_VERSION|ARK_ASSET_REV|menu-bootstrap|modal' root/www/luci-static/ark/ark-theme.js`
- **Resultado:** Toda a lógica global de modal (`showModal`/`hideModal` L405-L423, `.ark-modal-close-btn` L312-L336, `#ark-safety-modal` L1319-L1350), fechamento via tecla `Escape` (`keydown` L225-L255, L1346-L1350), backdrop `#modal_overlay` (L274-L287) e abertura/fechamento da sidebar (`#ark-menu-toggle`, `#ark-sidebar-close`, `#ark-sidebar-backdrop`, L138-L192) reside **exclusivamente em `ark-theme.js`**.
- **Conformidade com `10-spec-driven-governance.md` §2.3:** **Aprovado** — nenhum dos templates (`header.ut`, `footer.ut`, `header.htm`, `footer.htm`, `cbi/header.htm`, `status_diagnostics.htm`) duplica lógica global de modal, `Escape` ou navegação lateral. (O único `keydown` em `status_diagnostics.htm:L264` trata apenas `Enter` no input `#custom_target`.)

### Referência de Escaping, CSP e Segurança Upstream (ucode 24.10/25.12 vs Lua 19.07–23.05)
- **ucode (`{{ expr }}`):** Interpolação **crua sem auto-escape** (`https://ucode-lang.org/manual/`). Para HTML seguro, o `luci-base` injeta `entityencode(str, quote)` e `striptags(str)` de `ucode-mod-html` (`contrib/package/ucode-mod-html/src/html.c:L2680-L2771`). **Diferença crítica:** `uc_html_striptags()` (L2680-L2708) remove tags HTML mas **NÃO** faz entity-encoding de `" ' < > &`; somente `entityencode(s, true)` escapa `" ' < > &` (L2745-L2761). Para contexto JS literal, o `luci-base` usa `sprintf('%J', val)` (`footer.ut:L14,L29`) ou `replace(..., '/', '\\/')` (`header.ut:L12`).
- **Lua (`<%= expr %>`):** Interpolação **crua** (`modules/luci-base/src/template_parser.c:L27` → `write(tostring(... or ""))`). `pcdata()` (`template_utils.c:L315-L369`) escapa `& ' " < >` e remove bytes de controle; `striptags()` em Lua (`template_utils.c:L371-L414`) remove tags **e também escapa** `" ' < > &`.
- **CSP e Cabeçalhos HTTP:** `modules/luci-base/ucode/http.uc:L493-L505` (24.10 e 25.12) e `modules/luci-base/luasrc/http.lua:L218-L228` (19.07) enviam `Cache-Control: no-cache`, `Expires: 0`, `X-Frame-Options: SAMEORIGIN`, `X-XSS-Protection: 1; mode=block`, `X-Content-Type-Options: nosniff` — **sem `Content-Security-Policy`** upstream (já que o próprio `luci-base/ucode/template/header.ut` e `view.ut` usam `<script>` inline sem nonce).

---

### 4.1 `root/usr/share/ucode/luci/template/themes/ark/header.ut` (139 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (5/5 blocos lógicos)** — **Nota Global: C**
- **O que faz e papel arquitetural:** Cabeçalho HTML5 do tema ARK para OpenWrt 24.10/25.12 (runtime ucode), incluído por `modules/luci-base/ucode/template/header.ut:L7` (`include(\`themes/${theme}/header\`)`).
- **Contrato / chamadores reais:** Compilado/incluído por `modules/luci-base/ucode/runtime.uc:L158-L183` quando `luci.main.mediaurlbase == '/luci-static/ark'`. Recebe no escopo do `dispatcher.uc` (`24.10:L870-L906`, `25.12:L890-L925`): `http`, `ubus`, `uci`, `ctx`, `version`, `config`, `dispatcher`, `striptags`, `entityencode`, `_`, `N_`, `media`, `resource`, `theme`, `dispatched`, `requested`, e opcionalmente `blank_page`, `css`.
- **Auditoria por bloco lógico:**
  1. **Bloco 1 — Preâmbulo ucode (`header.ut:L6-L15`) — Nota: A:**
     - Obtém `boardinfo = ubus.call('system', 'board')`, lê `/usr/share/ark-router/VERSION` (fallback `'2.2.31'` consistente com `VERSION`), lê `mtime` de `overview.js` e `ark-theme.js` compondo `ark_rev`, e chama `http.prepare_content('text/html; charset=UTF-8')`.
     - Seguro em ucode caso `boardinfo` seja `null` (`boardinfo.hostname` não lança exceção em ucode). Faz 3 chamadas `fs` síncronas por requisição HTML (barato em tmpfs/overlayfs).
  2. **Bloco 2 — `<head>` e carregamento de assets (`header.ut:L17-L39`) — Nota: D (`L6A-P0-71`, `L6A-P2-72`):**
     - **P0 (`L6A-P0-71`) em L37:** `<script type="application/json" src="{{ resource }}/luci.js?v={{ ark_rev }}"></script>` — **inválido em HTML5**. `<script>` com `type="application/json"` é um bloco de dados (não-executável; o atributo `src` não tem efeito/é inválido pela especificação WHATWG HTML), e o próprio `modules/luci-base/ucode/template/header.ut:L10` já carrega `<script src="{{ resource }}/luci.js?v=..."></script>` imediatamente após `themes/ark/header.ut`.
     - **P2 (`L6A-P2-72`) em L31-L32 e L71:** Referencia `node?.css` e `node?.title`, mas `dispatcher.uc` (`24.10:L905`, `25.12:L924`) expõe `dispatched` (não `node`) — `node?.css` é morto (bug herdado do `bootstrap/header.ut`).
     - **P2 (`L6A-P2-72`) em L25-L27:** `<meta http-equiv="Cache-Control/Pragma/Expires">` redundante com cabeçalhos HTTP de `http.uc:L493-L495`. Falta `<meta name="darkreader-lock">` adotado em `bootstrap/header.ut` (`openwrt-25.12:L33`).
     - L21 (`<title>`): `{{ striptags(\`${boardinfo.hostname ?? 'ARK Router'}${dispatched?.title ? \` | ${_(dispatched.title)}\` : ''}\`) }}` — compatível com 24.10 e 25.12 (`dispatched` existe em ambas; espelha `bootstrap/header.ut` 25.12:L21). Idealmente combinar `entityencode(striptags(...))` pois `uc_html_striptags` não codifica entidades.
     - L38 (`admin/translations`): sem `?v={{ ark_rev }}` (paridade com `bootstrap/header.ut:L42`, mas diverge de `header.htm:L45`).
  3. **Bloco 3 — Script inline de cache/URL e `ark-theme.js` (`header.ut:L40-L68`) — Nota: B (`L6A-P1-75`):**
     - L41-L42 interpolam `window.ARK_VERSION = "{{ ark_v }}";` e `window.ARK_ASSET_REV = "{{ ark_rev }}";` sem `sprintf('%J', ...)` (ao contrário do padrão `luci-base/footer.ut:L14,L29`). Embora `/usr/share/ark-router/VERSION` seja root-owned, escapar com `sprintf('%J', ark_v)` elimina risco de quebra sintática/XSS em contexto JS.
     - L43-L66 limpam `sessionStorage['ark_caps']` quando `ARK_ASSET_REV` muda, invalidam cache de update check obsoleto no `localStorage`, e removem `_v`/`_ts` da URL via `history.replaceState` — lógica útil e envolta em `try/catch`.
     - L68 carrega `ark-theme.js?v={{ ark_rev }}` (antes de `luci-base/header.ut` injetar `luci.js`, o que exige que `ark-theme.js` aguarde DOM/runtime para tocar `L`).
  4. **Bloco 4 — `<body>`, `is_login`, barra mobile e sidebar (`header.ut:L70-L104`) — Nota: A (`L6A-P1-75`):**
     - L70: `let is_login = !(ctx?.authsession || dispatcher?.context?.authsession);` — oculta barra mobile/sidebar na tela de login (`sysauth.ut`). Compatível com sessão ucode (`ctx.authsession`, `dispatcher.uc:L659`).
     - L71: `class="lang_{{ dispatcher.lang }} {{ entityencode(striptags(node?.title ?? ''), true) }} ..."` e `data-page="{{ entityencode(join('-', ctx.request_path), true) }}"` — corretamente escapado com `entityencode(..., true)` (`html.c:L2745`).
     - L75/L95: `aria-label="Fechar"` hardcoded em PT-BR (em vez de `{{ _('Close') }}`). Sem duplicação de JS de sidebar/modal.
  5. **Bloco 5 — `#maincontent`, aviso de senha root vazia, `<noscript>`, `#tabmenu` (`header.ut:L106-L139`) — Nota: B (`L6A-P1-75`, `L6A-P2-72`):**
     - L72..L139 abrem `<div id="maincontent">` dentro de `{% if (!blank_page): %}`, mas **`footer.ut` não fecha sob o mesmo guarda `if (!blank_page)`** (`L6A-P1-75`), gerando `</div>` órfão em páginas `blank_page`.
     - **Regressão vs `bootstrap/header.ut:L65-L72` (`L6A-P1-75`):** removeu o alerta crítico `{% if (boardinfo.rootfs_type == "initramfs"): %}` de modo recuperação initramfs.
     - **Quebra de Espanhol (`L6A-P1-75`):** L120 faz `let is_en = (ark_lang == 'en');` e L123-L126 renderizam português hardcoded quando `ark_lang == 'es'`. Além disso, L131-L136 (`<noscript>`) é 100% PT-BR hardcoded sem `_()`.
     - **Cursor UCI redundante (`L6A-P2-72`):** L111 faz `require('uci').cursor()` quando `uci` já é fornecido no escopo do template (`dispatcher.uc:L872`).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/header.ut`, `.../openwrt-25.12/.../header.ut`, `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/header.ut`.
- **Sugestão (Nota < S):**
  - **Antes (`header.ut:L37,L41-L42`):**
    ```html
    <script type="application/json" src="{{ resource }}/luci.js?v={{ ark_rev }}"></script>
    ...
    window.ARK_VERSION = "{{ ark_v }}";
    window.ARK_ASSET_REV = "{{ ark_rev }}";
    ```
  - **Depois:** Remover a linha L37 completamente; usar `window.ARK_VERSION = {{ sprintf('%J', ark_v) }};` e `window.ARK_ASSET_REV = {{ sprintf('%J', ark_rev) }};`; restaurar bloco `boardinfo.rootfs_type == "initramfs"`; adicionar `<meta name="darkreader-lock">`; usar `uci.get(...)` do escopo e suportar `es` no aviso de senha root + `_()` no `<noscript>`.

---

### 4.2 `root/usr/share/ucode/luci/template/themes/ark/footer.ut` (19 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (2/2 blocos lógicos)** — **Nota Global: B**
- **O que faz e papel arquitetural:** Rodapé HTML5 do tema ARK em OpenWrt 24.10/25.12 (ucode), incluído por `modules/luci-base/ucode/template/footer.ut:L37`.
- **Contrato / chamadores reais:** `modules/luci-base/ucode/template/footer.ut:L37` (`include(\`themes/${theme}/footer\`)`).
- **Auditoria por bloco lógico:**
  1. **Bloco 1 — `<footer class="ark-footer">` e fechamento `</div>` (`footer.ut:L6-L12`) — Nota: B (`L6A-P1-75`):**
     - **Defeito (`L6A-P1-75`):** Não possui guarda `{% if (!blank_page): %}` em volta de L6-L17 (ao contrário de `bootstrap/footer.ut:L1,L18` e do par `header.ut:L72`). Quando `blank_page` for verdadeiro, renderiza `<footer>` indevidamente e emite um `</div>` extra sem correspondente `<div id="maincontent">`.
     - L8: `{{ version?.distversion ?? '' }}` (sem `entityencode`, compatível com `bootstrap/footer.ut:L11`, string confiável de firmware; `entityencode` é boa higiene). Preserva `<ul id="modemenu" style="display:none">` requerido por `menu-bootstrap.js:L86`.
  2. **Bloco 2 — Carregamento condicional de `menu-bootstrap` (`footer.ut:L13-L17`) — Nota: S:**
     - `{% if (ctx?.authsession || dispatcher?.context?.authsession): %} <script type="text/javascript">L.require('menu-bootstrap');</script> {% endif %}` — evita disparar `ui.menu.load()` na tela de login (`is_login`), onde `#topmenu` não existe. **Zero duplicação** com `ark-theme.js`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/footer.ut` (idêntico em `openwrt-25.12`) e `menu-bootstrap.js:L28,L58,L86` (`#tabmenu`, `#topmenu`, `#modemenu` todos presentes).
- **Sugestão (Nota < S):**
  - **Antes (`footer.ut:L6-L18`):** sem `{% if (!blank_page): %}`.
  - **Depois:** Envolver L6-L17 com `{% if (!blank_page): %} ... {% endif %}` e usar `{{ entityencode(version?.distversion ?? '') }}`.

---

### 4.3 `root/usr/lib/lua/luci/view/themes/ark/header.htm` (135 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (5/5 blocos lógicos)** — **Nota Global: D**
- **O que faz e papel arquitetural:** Cabeçalho HTML5 do tema ARK para OpenWrt legado em Lua (19.07–22.03/23.05 em modo `luci-compat`), incluído por `modules/luci-base/luasrc/view/header.htm:L9`.
- **Contrato / chamadores reais:** `modules/luci-base/luasrc/view/header.htm:L9` (`include("themes/" .. theme .. "/header")`).
- **Auditoria por bloco lógico:**
  1. **Bloco 1 — Preâmbulo Lua (`header.htm:L6-L22`) — Nota: D (`L6A-P0-74`, `L6A-P1-76`):**
     - **P0 (`L6A-P0-74`) em L13 e L27:** `local boardinfo = util.ubus("system", "board")` sem fallback `or {}`. Se `ubus` falhar/expirar e retornar `nil`, L27 (`boardinfo.hostname`) dispara **erro fatal Lua HTTP 500** (`attempt to index local 'boardinfo' (a nil value)`), derrubando toda a interface web.
     - L16: fallback `"2.2.31"` alinhado a `VERSION`.
     - L21: `http.prepare_content("text/html")` (sem `; charset=UTF-8`, diferindo de `header.ut:L14`; corresponde a `bootstrap/header.htm` 22.03:L250).
  2. **Bloco 2 — `<head>` e assets (`header.htm:L23-L47`) — Nota: D (`L6A-P0-71`, `L6A-P1-76`):**
     - **P0 (`L6A-P0-71`) em L43:** Mesmo bug de `<script type="application/json" src="<%=resource%>/luci.js?v=<%=ark_rev%>"></script>` inválido/duplicado (pois `luci-base/luasrc/view/header.htm:L17` já carrega `luci.js`).
     - **Paridade (`L6A-P1-76`) em L44-L46:** `admin/translations` só é carregado quando `not is_login` (e com `?v=<%=ark_rev%>`), divergindo de `header.ut:L38` e `bootstrap/header.htm:L277`. Em `header.htm`, se um JS na tela de login depender de traduções LuCI, ficará sem dicionário.
     - L27: `striptags(...)` em Lua escapa `" ' < > &` (`template_utils.c:L408-L414`), seguro em `<title>`.
  3. **Bloco 3 — Script inline de cache e `ark-theme.js` (`header.htm:L48-L67`) — Nota: B (`L6A-P1-75`, `L6A-P1-76`):**
     - L49-L50 interpolam `"<%=ark_v%>"` e `"<%=ark_rev%>"` sem `luci.util.serialize_json(...)`.
     - **Paridade (`L6A-P1-76`):** Omite a limpeza de query `_v`/`_ts` via `window.history.replaceState` presente em `header.ut:L57-L65`.
  4. **Bloco 4 — `<body>`, barra mobile, sidebar e `<header>` oculto (`header.htm:L70-L103`) — Nota: B (`L6A-P1-75`, `L6A-P1-76`):**
     - L70: `striptags(node.title)` (escapa aspas em Lua via `template_utils.c:L408-L414`, logo seguro em atributo) e `pcdata(table.concat(disp.context.requestpath, "-"))` (escapado, seguro).
     - **Defeito (`L6A-P1-75`):** Não verifica `if not blank_page then` (ao contrário de `bootstrap/header.htm:L282` e `header.ut:L72`).
     - **Paridade (`L6A-P1-76`):** L103 emite `<header style="display:none;height:0;margin:0;padding:0;border:0;"></header>` que não existe em `header.ut`.
  5. **Bloco 5 — `#maincontent`, aviso de senha root vazia, `<noscript>`, `#tabmenu` (`header.htm:L104-L135`) — Nota: B (`L6A-P1-75`):**
     - Mesmos 3 defeitos de `header.ut`: (a) omitiu o alerta `boardinfo.rootfs_type == "initramfs"` de `bootstrap/header.htm:L300-L308`; (b) `is_en = (ark_lang == "en")` em L117-L123 quebra Espanhol (mostra Português); (c) `<noscript>` L128-L133 hardcoded PT-BR sem `<%: ... %>`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/header.htm`, `.../modules/luci-base/luasrc/view/header.htm`, `.../modules/luci-base/src/template_utils.c:L315-L414`.
- **Sugestão (Nota < S):**
  - **Antes (`header.htm:L13,L43`):**
    ```lua
    local boardinfo = util.ubus("system", "board")
    ...
    <script type="application/json" src="<%=resource%>/luci.js?v=<%=ark_rev%>"></script>
    ```
  - **Depois:** `local boardinfo = util.ubus("system", "board") or {}`; remover L43; envolver L71-L135 em `<% if not blank_page then %> ... <% end %>`; usar `luci.util.serialize_json(ark_v)` em L49-L50; sincronizar `replaceState`, aviso `initramfs` e suporte a `es` com `header.ut`.

---

### 4.4 `root/usr/lib/lua/luci/view/themes/ark/footer.htm` (21 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (2/2 blocos lógicos)** — **Nota Global: B**
- **O que faz e papel arquitetural:** Rodapé HTML5 do tema ARK para runtime Lua legado (19.07–23.05).
- **Contrato / chamadores reais:** Incluído por `modules/luci-base/luasrc/view/footer.htm`.
- **Auditoria por bloco lógico:**
  1. **Bloco 1 — `<footer class="ark-footer">` e `</div>` (`footer.htm:L6-L14`) — Nota: B (`L6A-P1-75`):**
     - **Defeito (`L6A-P1-75`):** Omite `<% if not blank_page then %> ... <% end %>` (presente em `bootstrap/footer.htm:L8-L19`), quebrando templates `blank_page`. L10 exibe `ver.distversion or ""` (preferir `pcdata(ver.distversion or "")`).
  2. **Bloco 2 — Carregamento condicional `menu-bootstrap` (`footer.htm:L15-L19`) — Nota: S:**
     - `<% if luci.dispatcher.context.authsession then %>` — paridade correta com `footer.ut:L13`, **zero duplicação** com `ark-theme.js`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/footer.htm`.
- **Sugestão (Nota < S):** Envolver L6-L19 em `<% if not blank_page then %> ... <% end %>` e usar `pcdata(ver.distversion or "")`.

---

### 4.5 `root/usr/lib/lua/luci/view/cbi/header.htm` (18 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (2/2 blocos lógicos)** — **Nota Global: D**
- **O que faz e papel arquitetural:** Sobrescreve o cabeçalho padrão de formulários CBI Lua do pacote upstream `luci-compat` apenas para adicionar estilos inline `display:none!important;position:absolute;left:-99999px;...` no `<input type="submit" class="hidden">` (L17).
- **Contrato / chamadores reais:** Renderizado automaticamente por `luci.cbi.Map` (`luci-compat`) em qualquer página CBI Lua legada. Empacotado por `Makefile:L83,L93`.
- **Auditoria por bloco lógico:**
  1. **Bloco 1 — `<%+header%>` e abertura `<form name="cbi">` (`cbi/header.htm:L1-L13`) — Nota: D (`L6A-P0-72`):**
     - **P0 (`L6A-P0-72`) — Colisão de arquivo de pacote com `luci-compat`:** Upstream `modules/luci-compat/luasrc/view/cbi/header.htm` (idêntico em `openwrt-22.03`, `24.10` e `25.12`) instala exatamente `/usr/lib/lua/luci/view/cbi/header.htm`. Como `luci-app-ark-router` instala esse mesmo caminho via `$(CP) ./root/* $(1)/`, qualquer roteador com `luci-compat` instalado sofre **erro de conflito de arquivos em `opkg`/`apk`** durante instalação ou atualização.
     - **Segurança/Escaping (verificado sem falso positivo):** `REQUEST_URI` em L2 vem de `dispatcher.lua:L715-L716` (`build_url(unpack(ctx.requestpath))`), que aplica URL-encoding por segmento (sem breakout de atributo); `attr("data-strings", luci.util.serialize_json(...))` em L3-L13 aplica `pcdata` no atributo HTML; `cbi_validate_form`/`cbi_validate_reset` existem em `cbi.js:L350-L384` (22.03 e 24.10).
  2. **Bloco 2 — Campos ocultos CSRF `token`, `cbi.submit` e submit oculto (`cbi/header.htm:L14-L18`) — Nota: B (`L6A-P0-72`):**
     - L15 preserva `<input type="hidden" name="token" value="<%=token%>" />` (proteção CSRF intacta).
     - L17 adiciona `style="display:none!important;position:absolute;left:-99999px;width:0;height:0;opacity:0;pointer-events:none;"` — única diferença funcional frente ao upstream, que deveria ser **1 regra CSS** no tema (`cascade.css`), nunca um hijack de arquivo pertencente a `luci-compat`! (Note-se também que `style="display:none!important"` em `<input type="submit">` pode impedir submissão via tecla Enter em alguns navegadores WebKit/Safari quando o submit oculto é `display:none` — motivo pelo qual `luci-theme-bootstrap` usa `class="hidden"` via CSS, não `display:none!important` inline).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-compat/luasrc/view/cbi/header.htm` (idêntico em `22.03` e `25.12`) e `modules/luci-compat/Makefile`.
- **Sugestão (Nota < S):**
  - **Antes:** Manter `root/usr/lib/lua/luci/view/cbi/header.htm` sobrescrevendo `luci-compat`.
  - **Depois:** **Remover** `root/usr/lib/lua/luci/view/cbi/header.htm` do repositório e mover a ocultação visual para `root/www/luci-static/ark/cascade.css`:
    ```css
    form[name="cbi"] input[type="submit"].hidden { position: absolute; left: -99999px; width: 0; height: 0; opacity: 0; pointer-events: none; }
    ```
  - **Impacto:** Elimina colisão dura `opkg`/`apk` com `luci-compat` e preserva submissão por Enter em formulários CBI.

---

### 4.6 `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm` (379 linhas)

- **Funções JS encontradas: 5 | Funções JS auditadas: 5/5 (+ 5/5 blocos lógicos do template)** — **Nota Global: D**
- **Comando de contagem:** `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm` → **5** funções JS nomeadas (`set_target` L146, `on_target_input` L162, `on_task_change` L174, `copy_output` L187, `update_status` L216). Verificado também o listener `DOMContentLoaded` (L257-L276) e callback anônimo `uci.cursor():foreach` (L23).
- **O que faz e papel arquitetural:** Página Lua legada de diagnóstico MWAN3 (baseada no `luci-app-mwan3` do OpenWrt 21.02) personalizada com presets rápidos de IP/site, descrição dinâmica de tarefas e terminal de saída copiável.
- **Contrato / chamadores reais:** Registrado em `root/usr/lib/lua/luci/controller/mwan3.lua:L25-L26` (`entry({"admin","status","mwan","diagnostics"}, template("mwan/status_diagnostics"))`), enviando POST para `admin/status/mwan/diagnostics_display/<iface>/<task>/<target>` (`mwan3.lua:L33-L34,L84-L239`).
- **Contexto crítico de compatibilidade (`L6A-P0-73`):** Desde o OpenWrt **22.03** (verificado em `openwrt-22.03`, `23.05`, `24.10` e `25.12`), o `luci-app-mwan3` upstream (que o próprio `Makefile:L29,L48` declara em `DEPENDS:=+luci-app-mwan3`) foi totalmente reescrito em **JavaScript** (`menu.d/luci-app-mwan3.json` → rotas `admin/status/mwan3/*`, views `htdocs/luci-static/resources/view/mwan3/status/*`) e **não instala** `luci-lua-runtime` nem os templates Lua `mwan/status_interface`, `mwan/status_detail`, `mwan/status_troubleshooting`. Consequência:
  1. Em OpenWrt 24.10/25.12 padrão (sem `luci-lua-runtime`), `status_diagnostics.htm` e `controller/mwan3.lua` ficam **completamente inativos/inalcançáveis** ocupando ~25 KB no Flash;
  2. Quando `luci-lua-runtime`/`luci-compat` está presente (ex.: 22.03–25.12 com apps Lua ou 21.02), `controller/mwan3.lua` cria entradas de menu **duplicadas** (`admin/status/mwan/*`), cujas abas irmãs (`overview`, `detail`, `troubleshooting` em L11-L14) disparam **HTTP 500** porque esses templates `.htm` não existem em 22.03–25.12!
  3. Além disso, `mwan3.lua:L33-L34` (`call("diagnosticsData").leaf = true`) **não exige verificação de token CSRF POST**, então `hotplug_ifdown` / `hotplug_ifup` aceitam GET mesmo que L244 envie `token` no corpo POST.

#### Auditoria dos Blocos Lógicos do Template (`status_diagnostics.htm`)

1. **Bloco 1 — Cabeçalho, abas MWAN e leitura UCI Lua (`status_diagnostics.htm:L1-L27`) — Nota: D (`L6A-P0-73`):**
   - L8 inclui `<%+header%>`. L10-L15 desenham abas apontando para `admin/status/mwan/{overview,detail,diagnostics,troubleshooting}` — quebradas em OpenWrt 22.03–25.12 onde `luci-app-mwan3` usa `admin/status/mwan3/*` JS. L17-L27 leem seções `interface` do UCI `mwan3` (seguro se `/etc/config/mwan3` existir; `foreach` tolera config ausente retornando `nil`).
2. **Bloco 2 — CSS inline `<style>` (`status_diagnostics.htm:L29-L130`) — Nota: A:**
   - 102 linhas de CSS escopado `.ark-diag-*`/`.ark-preset-*`/`.ark-output-*` usando custom properties `--ark-*` com fallbacks dark-mode. Não conflita com classes nativas do LuCI; porém `<style>` inline seria bloqueado sob uma política CSP `style-src` estrita.
3. **Bloco 3 — Script inline: `XHR`, mapa `taskDescriptions`, 5 funções JS e `DOMContentLoaded` (`status_diagnostics.htm:L132-L277`) — Nota: D (`L6A-P0-73`, `L6A-P1-77`):**
   - **P0 (`L6A-P0-73`) em L135-L144:** `taskDescriptions` interpola `<%:...%>` diretamente dentro de literais JS com aspas simples (`'<%:...%>'`). Como `<%:...%>` em Lua escreve texto traduzido cru (`template_parser.c`), **qualquer tradução `.lmo` contendo apóstrofo `'` (ou quebra de linha)** produz `SyntaxError` quebrando todo o `<script>` (ou injeção JS via catálogo de tradução). O padrão seguro em Lua LuCI é `var taskDescriptions = <%=luci.util.serialize_json({ ... })%>;`.
   - **P1 (`L6A-P1-77`) em L133:** `var stxhr = new XHR();` utiliza API `XHR` oficialmente depreciada em LuCI 24.10/25.12 (`luci.js:L3307` / `L3376`: `"Direct use XHR() is deprecated, please use L.Request instead"`).
   - **L257-L276 (`DOMContentLoaded`):** Anexa `keydown` apenas para `Enter` em `#custom_target` (não duplica `Escape`/modal de `ark-theme.js`) e `input` → `on_target_input`.
4. **Bloco 4 — Formulário HTML, `<select name="iface">` e presets (`status_diagnostics.htm:L279-L365`) — Nota: C (`L6A-P0-73`, `L6A-P2-73`):**
   - **P0 (`L6A-P0-73`) em L301:** `<option value="<%=z%>"><%=z%></option>` **não usa `pcdata(z)`** (interpolação Lua crua de nomes de seção UCI em atributo e corpo HTML).
   - **P2 (`L6A-P2-73`) em L279:** `<form method="post" action="<%=url("admin/network/diagnostics")%>" onsubmit="return false;">` — `action` legado incorreto (aponta para outra rota).
   - **P2 (`L6A-P2-73`) em L283, L317-L324, L345-L349:** 13 emojis usados como ícones na UI, violando `10-spec-driven-governance.md` §4 (Anti-Slop).
   - L287: `require("luci.sys").init.enabled("mwan3")` funciona em runtime Lua (alerta se mwan3 desabilitado).
   - **Sugestão (`L6A-P2-73`):** Caso o template legado seja mantido apenas para 19.07–21.02 (o ideal é removê-lo em 22.03–25.12 conforme `L6A-P0-73`), corrigir `action` e substituir emojis crus por SVG/texto limpo:
```html
<!-- Antes (status_diagnostics.htm:L279, L317, L345, L371) -->
<form method="post" action="<%=url("admin/network/diagnostics")%>" onsubmit="return false;">
<option value="ping_gateway">🌐 <%:Ping default gateway%></option>
<button type="button" class="ark-preset-pill" onclick="set_target('1.1.1.1')">⚡ Cloudflare (1.1.1.1)</button>
<button type="button" id="btn-copy-diag" onclick="copy_output()">📋 <%:Copy%></button>

<!-- Depois -->
<form method="post" action="<%=url("admin/status/mwan/diagnostics")%>" onsubmit="return false;">
<option value="ping_gateway"><%:Ping default gateway%></option>
<button type="button" class="ark-preset-pill" data-target="1.1.1.1">Cloudflare (1.1.1.1)</button>
<button type="button" id="btn-copy-diag"><%:Copy%></button>
```
5. **Bloco 5 — Terminal de saída e `<%+footer%>` (`status_diagnostics.htm:L367-L379`) — Nota: A (`L6A-P2-73`):**
   - Container oculto `#diag-output-container` com `#diag-status-indicator`, botão `#btn-copy-diag` (`📋` emoji, L371) e `<pre id="diag-rc-output-pre">`, encerrando com `<%+footer%>`.

#### Fichas das 5 Funções JS de `status_diagnostics.htm`

### 4.6.1 `set_target()` (`root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L146-L160`) — Nota: A
- **O que faz e papel arquitetural:** Preenche `#custom_target` com o preset clicado, foca o input e destaca a pill `.ark-preset-pill.active` correspondente.
- **Contrato / forma correta de chamar:** `set_target(val)` — `val`: string IP/hostname.
- **Chamadores reais e ordem:** Atributos inline `onclick="set_target('...')"` em L345-L349 (`1.1.1.1`, `google.com`, `8.8.8.8`, `registro.br`, `1.0.0.1`).
- **Auditoria de engenharia:** Manipulação DOM limpa via `.value` e `classList` (sem `innerHTML`). Usa `onclick` inline (incompatível com CSP estrito futuro).
- **Confronto com upstream:** Customização ARK sobre o template `mwan/status_diagnostics.htm` de 21.02.
- **Sugestão (Nota < S):** Substituir `onclick` inline por delegação de eventos em `DOMContentLoaded`.

### 4.6.2 `on_target_input()` (`root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L162-L172`) — Nota: S
- **O que faz e papel arquitetural:** Sincroniza o estado `.active` das pills de preset quando o usuário digita manualmente no campo `#custom_target`.
- **Contrato / forma correta de chamar:** `on_target_input(e)` — `InputEvent`.
- **Chamadores reais e ordem:** `targetInput.addEventListener('input', on_target_input)` em L274.
- **Auditoria de engenharia:** Simples, segura, sem XSS nem vazamento.
- **Confronto com upstream:** Customização ARK.

### 4.6.3 `on_task_change()` (`root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L174-L185`) — Nota: C
- **O que faz e papel arquitetural:** Exibe/oculta a seção `#custom_target_section` para tarefas `ping_custom`/`traceroute_custom` e atualiza o texto explicativo em `#task_desc_box`.
- **Contrato / forma correta de chamar:** `on_task_change(taskVal)` — string da opção selecionada.
- **Chamadores reais e ordem:** `onchange="on_task_change(this.value)"` em L316 e `DOMContentLoaded` em L260.
- **Auditoria de engenharia:** **Defeito (`L6A-P0-73`):** L183 usa `descBox.innerHTML = taskDescriptions[taskVal];` com strings vindas de `<%:...%>` não serializadas em JSON (L136-L143). Como as descrições são texto puro sem marcação HTML, usar `innerHTML` é totalmente desnecessário e amplia a superfície de XSS/HTML injection caso um catálogo `.lmo` contenha tags.
- **Confronto com upstream:** Customização ARK.
- **Sugestão (Nota < S):**
  - **Antes (L135-L144, L183):** literais `'<%:...%>'` + `descBox.innerHTML = taskDescriptions[taskVal];`
  - **Depois:** `var taskDescriptions = <%=luci.util.serialize_json({ ping_custom = translate(...), ... })%>;` + `descBox.textContent = taskDescriptions[taskVal];`.

### 4.6.4 `copy_output()` (`root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L187-L214`) — Nota: C
- **O que faz e papel arquitetural:** Copia o conteúdo de `#diag-rc-output-pre` para a área de transferência via `navigator.clipboard.writeText` (ou fallback `document.execCommand('copy')`) e altera temporariamente o botão para `"✓ Copiado!"`.
- **Contrato / forma correta de chamar:** `copy_output()` sem argumentos.
- **Chamadores reais e ordem:** `onclick="copy_output()"` em L371.
- **Auditoria de engenharia:** **Dois bugs reais (`L6A-P1-77`):**
  1. **Ausência de `.catch()` no `navigator.clipboard.writeText(text)` (L192-L199):** Em acesso HTTP puro (padrão em `http://192.168.1.1`) ou sem permissão, `writeText()` pode rejeitar com `NotAllowedError`, causando Promise rejection não tratada e **nunca acionando o fallback `textarea` + `execCommand('copy')`**!
  2. **Corrupção do rótulo em duplo clique (L195-L197 e L209-L211):** Clicar duas vezes em `< 2s` lê `var orig = btn.innerHTML` quando o botão já exibe `'✓ Copiado!'`, travando o rótulo permanentemente em `'✓ Copiado!'` (além de usar `btn.innerHTML` em vez de `btn.textContent` e interpolar `<%:Copiado!%>` sem escaping JS).
- **Confronto com upstream:** WHATWG Clipboard API exige contexto seguro (HTTPS/localhost); `execCommand('copy')` é fallback legado que precisa estar no `.catch()`.
- **Sugestão (Nota < S):** Guardar rótulo original em `btn.dataset.origLabel`, cancelar `btn._copyTimer` anterior com `clearTimeout`, usar `textContent`, e encadear `.catch(fallbackExecCopy)`.

### 4.6.5 `update_status()` (`root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L216-L255`) — Nota: C
- **O que faz e papel arquitetural:** Envia POST via `stxhr` para `admin/status/mwan/diagnostics_display/<iface>/<task>/<target>` com `{ token, custom_target }`, exibe indicador de carregamento e renderiza a resposta em `#diag-rc-output-pre`.
- **Contrato / forma correta de chamar:** `update_status(iface, task)`.
- **Chamadores reais e ordem:** `onclick="update_status(this.form.iface.value, this.form.task.value)"` (L362) e `Enter` no `#custom_target` (L270).
- **Auditoria de engenharia:**
  1. **Verificação XSS (sem falso positivo):** L235 (`String.format('<strong>%h</strong>...', iface)`) e L251 (`String.format('%h', x.responseText || ...)`) utilizam o especificador `%h` de `cbi.js:L614-L615`, que escapa `< > & " '` em entidades HTML — portanto a saída de comando e `iface` **estão** escapadas. Ainda assim, L251 deveria usar `outputPre.textContent = ...` (evita acoplamento a `cbi.js` e parse HTML).
  2. **Falso positivo de sucesso em erros HTTP (`L6A-P1-77`):** O callback L245-L253 **nunca testa `x.status === 200`** — em HTTP 403 (sessão expirada), 404, 500 ou falha de rede (`x.status === 0`), exibe **`✓ Concluído com sucesso`** em verde (`#22c55e`)!
  3. **Concorrência / race de respostas (`L6A-P1-77`):** Não desabilita o botão nem numera requisições (`reqId`); cliques rápidos disparam múltiplos `ping`/`traceroute`/`mwan3 ifdown` paralelos no roteador e a resposta mais lenta sobrescreve a mais recente.
  4. **Duplicação de parâmetro e CSRF (`L6A-P0-73`):** Envia `target` tanto no path da URL (L242, via `encodeURIComponent`) quanto no body POST (L244), e embora envie `token: '<%=token%>'`, o endpoint `mwan3.lua:L33-L34` não valida `token` no servidor. Usa `new XHR()` depreciado (`luci.js:L3307`).
- **Confronto com upstream:** Em OpenWrt 22.03–25.12, `luci-app-mwan3` substituiu este template por `htdocs/luci-static/resources/view/mwan3/status/diagnostics.js` usando `LuCI.view` + `fs.exec` / ubus com ACL `luci-app-mwan3`.
- **Sugestão (Nota < S):**
  - **Antes (L245-L253):**
    ```js
    function(x) {
        if (statusBanner) statusBanner.innerHTML = '<span style="color:#22c55e;">✓ <%:Concluído com sucesso%></span>';
        if (outputPre) outputPre.innerHTML = String.format('%h', x.responseText || '<%:Nenhuma resposta recebida.%>');
    }
    ```
  - **Depois:** Checar `x.status >= 200 && x.status < 300`, usar `outputPre.textContent`, adicionar guarda `reqSeq` contra respostas fora de ordem — e **arquiteturalmente**, remover `controller/mwan3.lua` + `status_diagnostics.htm` em builds OpenWrt 22.03+ (onde `luci-app-mwan3` já provê a view JS moderna).

---

### 4.7 `root/etc/uci-defaults/99-ark-router-theme` (89 linhas)

- **Funções encontradas: 0 | Auditado: 1/1 script inteiro (7/7 blocos lógicos)** — **Nota Global: C**
- **Validação POSIX / BusyBox `ash`:** `shellcheck -s sh root/etc/uci-defaults/99-ark-router-theme` → **0 erros / 0 warnings** (apenas `SC1091` informativo na L55 `. /usr/lib/ark/common.sh`). Sem bashisms (`[[`, arrays, `${var//}`, `$RANDOM`). Termina com `exit 0` (L89), garantindo remoção automática após sucesso por `/etc/init.d/boot:L14` (`( . "./$(basename $file)" ) && rm -f "$file"`) e `default_postinst()` (`package/base-files/files/lib/functions.sh:L377`).
- **O que faz e papel arquitetural:** Script `uci-defaults` que registra o tema `ARK` no LuCI, aplica tema padrão/personalizado, silencia `attendedsysupgrade`, habilita `ark-safe-shutdown` e `ark-hardware-tune`, executa sanitização de WAN6/DHCPv6/Wi-Fi virgem, reaplica políticas de recursos (`feature-enforce-policies`), configura idioma padrão PT-BR e limpa caches do LuCI.
- **Chamadores reais e ordem:**
  1. Firstboot: `/etc/init.d/boot:L56` (`uci_apply_defaults` executa `ls` alfabético em `/etc/uci-defaults/` em subshell e remove em `exit 0`).
  2. Instalação/upgrade via `opkg`/`apk`: `default_postinst()` em `/lib/functions.sh:L376-L380` (executa e **remove** cada arquivo de `/etc/uci-defaults/` presente na `.list` **antes** de `postinst-pkg` L386).
  3. Chamadas diretas residuais: `Makefile:L140,L166` e `root/usr/lib/ark/modules/ezsetup.sh:L2267,L2314` (`[ -f/-x /etc/uci-defaults/99-ark-router-theme ] && ...`) — tornam-se **código morto** após `default_postinst()` deletar o arquivo (`L6A-P2-74`).

#### Auditoria dos 7 Blocos Lógicos de `99-ark-router-theme`

1. **Bloco 1 — Inicialização `equipe_dashboard.main` e registro `luci.themes.ARK` (`99-ark-router-theme:L1-L9`) — Nota: A:**
   - L4-L5 criam `/etc/config/equipe_dashboard` e seção `main=settings` de forma idempotente.
   - L8 registra `uci -q set luci.themes.ARK='/luci-static/ark'` (padrão igual ao upstream `30_luci-theme-bootstrap`, assumindo que `luci-base` já instalou `/etc/config/luci` com `config internal 'themes'`).
2. **Bloco 2 — Escolha / preservação do tema `luci.main.mediaurlbase` (`99-ark-router-theme:L10-L37`) — Nota: C (`L6A-P1-78`):**
   - **Violação de preservação de estado em upgrades (`L6A-P1-78`):** Comparado ao upstream `themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap:L15` (`if [ "$PKG_UPGRADE" != 1 ] && [ $changed = 1 ]; then set_opt main.mediaurlbase ...`), este bloco **ignora `$PKG_UPGRADE`** e **ignora `luci.main.mediaurlbase` existente**. Se o usuário trocou o tema pelo LuCI nativo (`System -> System -> Language and Style`, que grava apenas `luci.main.mediaurlbase` sem tocar em `theme_customized`), `customized` continua `'0'` e **todo upgrade do ARK Router sobrescreve o tema do usuário de volta para `/luci-static/ark`**.
   - **Poluição de `/etc/config/luci` (`L6A-P1-78`):** L34-L35 gravam opções não-padrão `luci.main.theme_customized` e `luci.main.user_theme` dentro da configuração core do LuCI (além de duplicar `equipe_dashboard.main.*`).
   - **Validação insuficiente em `$user_theme` (`L6A-P1-78`):** L24 executa `[ -d "/www/luci-static/$user_theme" ] && uci -q set luci.main.mediaurlbase="/luci-static/$user_theme"` sem restringir `$user_theme` a `[A-Za-z0-9_-]+` (um valor com `..` ou `/` — inclusive aceito por `ezsetup.sh:L2759` — passa em `[ -d ]` e grava caminho inválido em `mediaurlbase`).
3. **Bloco 3 — Silenciamento de `attendedsysupgrade` (`99-ark-router-theme:L39-L46`) — Nota: B (`L6A-P1-78`):**
   - Se `/etc/config/attendedsysupgrade` existir porém sem a seção `config client 'client'`, `uci -q set attendedsysupgrade.client.login_check_for_upgrades='0'` (L43) falha silenciosamente (ao contrário de `root/usr/lib/ark/modules/system.sh:L2172`, que corretamente cria `uci -q set "attendedsysupgrade.client=client"` antes). Idempotente quando a seção existe.
4. **Bloco 4 — Habilitação condicional de `ark-safe-shutdown` (`99-ark-router-theme:L48-L51`) — Nota: S:**
   - Respeita `user_disabled != 1` e `user_removed != 1` antes de chamar `/etc/init.d/ark-safe-shutdown enable`. Idempotente e seguro.
5. **Bloco 5 — Dupla Blindagem WAN6/DHCPv6/Wi-Fi virgem via `common.sh` (`99-ark-router-theme:L53-L62`) — Nota: B (`L6A-P1-78`):**
   - **Violação de SRP (`L6A-P1-78`):** Executa sanitização de rede (`ark_sanitize_wan6_config`), kill de processos `odhcp6c` (`ark_cleanup_dhcpv6_orphans`, que usa `kill -15`, `sleep 0.2`, `kill -9`) e ativação de Wi-Fi (`ark_auto_enable_factory_wifi`) dentro de um script chamado `99-ark-router-theme`.
   - **Fragilidade de coordenação com `99-ark-router-wifi` (`L6A-P1-78`):** L59 verifica `[ ! -f /etc/uci-defaults/99-ark-router-wifi ]`. Em coldboot (`ls` alfabético em `/etc/init.d/boot:L11`), `t < w`, então `99-ark-router-wifi` ainda existe e L60 é pulada. Porém em `default_postinst()` (`functions.sh:L376`), `grep -s "^/etc/uci-defaults/" "$filelist"` percorre na ordem da `.list` do pacote (não necessariamente alfabética em `tar`/`apk`). Se `99-ark-router-wifi` rodar e for deletado primeiro, L60 roda `ark_auto_enable_factory_wifi` indevidamente — inclusive em roteadores Qualcomm QSDK (`qcawificfg80211`) que `99-ark-router-wifi:L10-L13` protege explicitamente!
6. **Bloco 6 — Habilitação/start condicional de `ark-hardware-tune` e `feature-enforce-policies` (`99-ark-router-theme:L64-L73`) — Nota: C (`L6A-P1-78`, `L6A-P2-74`):**
   - L65-L67 respeitam `user_disabled`/`user_removed` para `enable`.
   - **Risco em QCA T7 / `default_postinst` (`L6A-P1-78`):** L68 (`[ ! -f /etc/uci-defaults/99-ark-router-wifi ] && /etc/init.d/ark-hardware-tune start`) sofre o mesmo risco de ordem não-alfabética da `.list` em `default_postinst()`: pode disparar `ark-hardware-tune start` síncrono em QCA T7 (justamente o que `99-ark-router-wifi:L9-L13` bloqueia para evitar DNR-03) e não verifica `ark_has_qca_wifi` nem `qcawificfg80211`.
   - **Execução duplicada (`L6A-P2-74`):** L73 executa `/usr/sbin/equipe-dashboard-control feature-enforce-policies`, que também é executado novamente em `Makefile:L145,L171`.
7. **Bloco 7 — Idioma padrão PT-BR, `uci commit`, limpeza de cache e `exit 0` (`99-ark-router-theme:L75-L89`) — Nota: A:**
   - L76-L83 definem `pt-br`/`pt_br` apenas se vazio ou `'auto'` (idempotente para quem escolheu `en`/`es`; porém sobrescreve escolha explícita de `'auto'` no LuCI!).
   - L84-L88 fazem `uci commit` e limpam `/tmp/luci-indexcache`, `/tmp/ark-features.cache`, `/tmp/luci-modulecache/*`.
   - L89 termina com `exit 0`, cumprindo o contrato oficial de `uci-defaults` para auto-remoção.
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot` (L7-L17, L56; idêntico em `openwrt-25.12`)
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh` (`default_postinst` L374-L380)
  - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap` (idêntico em `25.12`)
  - `https://openwrt.org/docs/guide-developer/uci-defaults` (via resumo de busca; acesso direto bloqueado por desafio PoW Anubis — regras verificadas diretamente no código-fonte de `boot` e `functions.sh`).
- **Sugestão (Nota < S):**
  - **Antes (`99-ark-router-theme:L14-L37,L43,L68`):**
    ```sh
    if [ "$customized" = "1" ] && [ -n "$user_theme" ]; then
        case "$user_theme" in
            ...
            *) [ -d "/www/luci-static/$user_theme" ] && uci -q set luci.main.mediaurlbase="/luci-static/$user_theme" ;;
        esac
    else
        ... uci -q set luci.main.mediaurlbase='/luci-static/ark' ...
    fi
    ```
  - **Depois:**
    ```sh
    cur_media="$(uci -q get luci.main.mediaurlbase 2>/dev/null || true)"
    if [ "$customized" = "1" ] && [ -n "$user_theme" ]; then
        case "$user_theme" in
            *[!A-Za-z0-9_-]*) ;;
            *) [ -d "/www/luci-static/$user_theme" ] && uci -q set luci.main.mediaurlbase="/luci-static/$user_theme" ;;
        esac
    elif [ "${PKG_UPGRADE:-0}" != "1" ] && { [ -z "$cur_media" ] || [ "$cur_media" = "/luci-static/bootstrap" ]; }; then
        if [ -d /www/luci-static/ark ]; then
            uci -q set luci.main.mediaurlbase='/luci-static/ark'
            uci -q set equipe_dashboard.main.theme_customized='0'
            uci -q set equipe_dashboard.main.user_theme='ark'
        fi
    fi
    ```
  - Além disso: criar seção `uci -q set attendedsysupgrade.client=client` antes de L43; guardar L60/L68 contra `qcawificfg80211`/`ark_has_qca_wifi` (ou mover lógica de rede/hardware para `uci-defaults` próprio separado do tema); remover chamadas mortas em `Makefile:L140,L166` e `ezsetup.sh:L2267,L2314` ou documentar que o script é removido após 1ª execução.

---

## Achados do Lote

| ID | Sev | arquivo:linhas | Resumo | Referência |
|----|-----|----------------|--------|------------|
| **L6A-P0-70** | **P0** | `root/www/luci-static/resources/protocol/vxlan.js:L1-L5`, `vxlan6.js:L1-L5`, `Makefile:L83,L93` | Colisão direta de arquivos de pacote (`opkg`/`apk`) com o pacote oficial `luci-proto-vxlan` em `openwrt-24.10` e `openwrt-25.12`, substituindo implementações completas (~9,4 KB cada) por stubs de 5 linhas sem `renderFormOptions`/`isVirtual`/`isFloating`/`registerPatternVirtual`. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/{vxlan,vxlan6}.js` |
| **L6A-P0-71** | **P0** | `root/usr/share/ucode/luci/template/themes/ark/header.ut:L37`, `root/usr/lib/lua/luci/view/themes/ark/header.htm:L43` | Tag HTML5 inválida `<script type="application/json" src=".../luci.js?v=...">`: blocos de dados `application/json` nunca executam JS nem aceitam `src`, além de duplicar o carregamento real feito logo após por `luci-base/ucode/template/header.ut:L10` e `luci-base/luasrc/view/header.htm:L17`. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `modules/luci-base/ucode/template/header.ut:L10`; `openwrt-22.03` `modules/luci-base/luasrc/view/header.htm:L17` |
| **L6A-P0-72** | **P0** | `root/usr/lib/lua/luci/view/cbi/header.htm:L1-L18`, `Makefile:L83,L93` | Colisão direta de arquivo de pacote (`opkg`/`apk`) com `luci-compat` (`/usr/lib/lua/luci/view/cbi/header.htm` em `openwrt-22.03`, `24.10` e `25.12`), criado apenas para injetar `style="display:none!important;..."` no `<input type="submit" class="hidden">` (que pertence ao CSS do tema). | `openwrt/luci` (`openwrt-22.03`, `24.10`, `25.12`) `modules/luci-compat/luasrc/view/cbi/header.htm` e `Makefile` |
| **L6A-P0-73** | **P0** | `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L11-L14,L135-L144,L183,L242-L244,L301` | Template Lua legado incompatível/quebrado em OpenWrt 22.03–25.12 (onde `luci-app-mwan3` é 100% JS sob `admin/status/mwan3/*`; abas irmãs geram 500 e `controller/mwan3.lua` não valida CSRF POST em `diagnostics_display`), interpolação crua `<%:...%>` em strings JS com aspas simples + `descBox.innerHTML` (quebra JS / risco XSS via tradução) e `<option value="<%=z%>"><%=z%></option>` sem `pcdata(z)`. | `openwrt/luci` (`openwrt-22.03`..`25.12`) `applications/luci-app-mwan3/root/usr/share/luci/menu.d/luci-app-mwan3.json`; `modules/luci-base/src/template_parser.c:L27` |
| **L6A-P0-74** | **P0** | `root/usr/lib/lua/luci/view/themes/ark/header.htm:L13,L27` | `util.ubus("system", "board")` sem fallback `or {}` em Lua provoca erro fatal HTTP 500 (`attempt to index local 'boardinfo' (a nil value)`) em L27 se `ubus` retornar `nil`, derrubando toda a UI LuCI. | `openwrt/luci` (`openwrt-22.03`) `themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/header.htm` |
| **L6A-P1-70** | **P1** | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L860,L1112,L1129,L1303-L1360` | Corrida pós-`_stopPolling()` em `_pollOnce()` (`.then()` não verifica `self._stopped`, mutando DOM destacado e lançando `_pollMediumMetrics`/`_pollSlowState`/`_pollProcessesIfOpen` após encerramento) e bloqueio do ticker 1s por `return Promise.all(extra)` mantendo `_pollInFlight = true` durante forks lentos. | `openwrt/luci` (`openwrt-24.10`) `modules/luci-base/htdocs/luci-static/resources/luci.js:L1004-L1158` (`LuCI.poll`) |
| **L6A-P1-71** | **P1** | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L1104-L1118,L1126,L1348,L1661,L1704` | `procDetails` aberto por padrão (`open: ''`) força `fs.exec('/usr/sbin/equipe-dashboard-control', ['system-processes-telemetry'])` (fork `/bin/sh` + `awk` sobre `/proc/[0-9]*/stat`) a cada ~3s inclusive em hardware econômico/MIPS, contradizendo `"Leitura Direta Zero-Fork"`; e `_pollSlowState` forka `system-hardware-info` a cada 15s contra cache de 30s (`equipe-dashboard-control:L206`). | `openwrt/luci` (`openwrt-24.10`) `modules/luci-base/htdocs/luci-static/resources/fs.js:L268`; `equipe-dashboard-control:L46-L100,L206` |
| **L6A-P1-72** | **P1** | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L495,L512,L1112,L1126`, `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L44-L54` | View de telemetria estritamente read-only (`handleSave*: null`) exige `fs.exec('/usr/sbin/equipe-dashboard-control', ...)`, permissão restrita a `"write"` (junto a `uci.set/commit` em 15 configs e CLI root completo), violando menor privilégio e quebrando silenciosamente usuários somente-leitura via `tmSafe`. | `openwrt/rpcd` (`master`) `file.c:L1065-L1086`, `session.c:L146`; `root/usr/share/rpcd/acl.d/ark-theme.json` (`/usr/libexec/ark-theme-ro`) |
| **L6A-P1-73** | **P1** | `root/www/luci-static/resources/protocol/tayga.js:L1-L5`, `rmnet.js:L1-L5` | Stubs de protocolo LuCI apenas com `getI18n()` (sem colisão upstream em 24.10/25.12), omitindo `isVirtual`, `isFloating`, `getIfname`, `registerPatternVirtual` (`/^tayga-.+$/`) e `renderFormOptions`, resultando em formulário vazio e não configurável caso `tayga`/`rmnet` estejam presentes no `netifd`. | `openwrt/luci` (`openwrt-24.10`) `modules/luci-base/htdocs/luci-static/resources/network.js:L821-L864`; `openwrt/packages` (`openwrt-24.10`) `ipv6/tayga/files/tayga.sh` |
| **L6A-P1-74** | **P1** | `root/www/luci-static/resources/view/equipe-dashboard/i18n.{en,es,pt-br}.js`, `src/core/i18n/loader.js:L10-L44`, `telemetry.js:L45-L63` | Bundles `i18n.en.js` (401 KB) + `i18n.es.js` (398 KB) somam 799 KB no Flash (mesmo no perfil Lite), são entregues **sem gzip** pelo `uhttpd` (~400 KB/carga bloqueante) sem `Cache-Control: immutable` nem `mtime` em `ARK_ASSET_REV`; `loader.js:L25` baixa 401 KB de `i18n.en.js` para `lang='pt_br'`/`'auto'`; falta deduplicação de `<script>` em voo; `i18n.pt-br.js` é stub morto. | `openwrt/uhttpd` (`master`) `file.c:L356-L453`; `scripts/build_minified_assets.py:L48-L61` |
| **L6A-P1-75** | **P1** | `root/usr/share/ucode/luci/template/themes/ark/{header,footer}.ut`, `root/usr/lib/lua/luci/view/themes/ark/{header,footer}.htm` | `footer.ut` não possui `{% if (!blank_page): %}` (gerando `</div>` órfão e rodapé em páginas `blank_page`) e `header.htm`/`footer.htm` ignoram `blank_page`; ambos removeram o aviso `boardinfo.rootfs_type == "initramfs"` de `luci-theme-bootstrap`; alerta de senha root vazia quebra Espanhol (`is_en` mostra PT-BR para `es`) e `<noscript>` é PT-BR hardcoded; `ARK_VERSION`/`ARK_ASSET_REV` interpolados sem `sprintf('%J', ...)`/`serialize_json`. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/{header,footer}.ut`; `modules/luci-base/ucode/template/footer.ut:L14` |
| **L6A-P1-76** | **P1** | `root/usr/lib/lua/luci/view/themes/ark/header.htm:L21,L44-L66,L103` | Divergência de paridade Lua (`header.htm`) vs ucode (`header.ut`): omite limpeza de `_v`/`_ts` via `history.replaceState` (`header.ut:L57-L65`), omite `admin/translations` na tela de login, emite `<header style="display:none...">` ausente em `header.ut` e omite `; charset=UTF-8` em `prepare_content`. | `openwrt/luci` (`openwrt-22.03`) `themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/header.htm` vs `header.ut` |
| **L6A-P1-77** | **P1** | `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L133,L187-L255` | `update_status()` nunca verifica `x.status === 200` (exibe `✓ Concluído com sucesso` em verde até em HTTP 403/500/timeout), permite execuções concorrentes sem trava e usa `new XHR()` depreciado; `copy_output()` não captura rejeição de `navigator.clipboard.writeText` (comum em HTTP puro) e corrompe `orig` em duplo clique `< 2s`. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `modules/luci-base/htdocs/luci-static/resources/luci.js:L3307,L3376` |
| **L6A-P1-78** | **P1** | `root/etc/uci-defaults/99-ark-router-theme:L11-L37,L40-L46,L53-L70` | Sobrescreve tema configurado pelo LuCI nativo (`luci.main.mediaurlbase`) em upgrades ignorando `$PKG_UPGRADE` (violação de preservação de estado) e polui `/etc/config/luci`; `$user_theme` sem validação de caracteres em L24; L43 não cria seção `attendedsysupgrade.client=client`; L59/L68 dependem da ordem de execução da `.list` em `default_postinst()` frente a `99-ark-router-wifi` (risco de disparar `ark-hardware-tune start` síncrono em QCA T7); viola SRP misturando rede/Wi-Fi/hardware no script de tema. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap`; `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/lib/functions.sh:L374-L380` |
| **L6A-P2-70** | **P2** | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L3,L5,L7,L1514-L1517,L1879-L1908` | Três imports mortos (`dom`, `poll`, `ui`); sem `AbortController` (L1879), `visibilitychange` não é registrado mas L1306 para o polling ao ocultar aba (sem retomada); `backCockpitBtn` pausa silenciosamente a aba atual em Ctrl/Cmd+clique sem atualizar `pauseBtn`/badge nem chamar `_stopPolling()`. | `openwrt/luci` (`openwrt-24.10`) `modules/luci-base/htdocs/luci-static/resources/luci.js` (`LuCI.view`) |
| **L6A-P2-71** | **P2** | `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L341,L395,L425-L430,L515-L516,L787,L1131,L1263,L1724-L1725,L1767-L1768,L1802` | Regex WAN `/^wan([0-9]+)?$/` exclui `wwan`/`wanb`/`starlink`/`lte`; `_renderWifiRadiosAndStations` conta estações por `bandLabel` (duplicando em tri-band dual-5GHz) e `_pollSlowState` não atualiza `_radios`/`_devRoleMap`/`netScopeSelect`; `language='auto'` cai em PT-BR; barras por núcleo congelam se `load()` falhar `/proc/stat`; campo morto `offloadBypassed`; arrays aninhados redundantes `[ _t(...) ]` em L1724/1725/1767/1768; cabeçalho `Link PHY RX / TX` invertido face a `↓ / ↑`. | `openwrt/luci` (`openwrt-24.10`) `modules/luci-base/htdocs/luci-static/resources/luci.js:L1315-L1320`; `openwrt/rpcd` (`master`) `iwinfo.c:L549-L580` |
| **L6A-P2-72** | **P2** | `root/usr/share/ucode/luci/template/themes/ark/header.ut:L25-L27,L31,L71,L111` | `node?.css`/`node?.title` referenciam variável `node` inexistente em LuCI ucode 24.10/25.12 (`dispatcher.uc` expõe `dispatched`); falta `<meta name="darkreader-lock">` (25.12); `<meta http-equiv="Cache-Control/Pragma/Expires">` redundante com `http.uc:L493-L495`; L111 cria novo `require('uci').cursor()` quando `uci` já está no escopo. | `openwrt/luci` (`openwrt-24.10` & `25.12`) `modules/luci-base/ucode/dispatcher.uc:L872,L905,L924`, `http.uc:L493-L495`; `openwrt-25.12` `bootstrap/header.ut:L33` |
| **L6A-P2-73** | **P2** | `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm:L279,L283,L317-L324,L345-L349,L371` | `<form action>` aponta para rota legada `admin/network/diagnostics` (embora interceptado por `onsubmit="return false;"`) e usa 14 emojis crus como ícones, violando `.agents/rules/10-spec-driven-governance.md` §4 (Anti-Slop). | `.agents/rules/10-spec-driven-governance.md` §4 |
| **L6A-P2-74** | **P2** | `root/etc/uci-defaults/99-ark-router-theme:L73`, `Makefile:L140,L166`, `root/usr/lib/ark/modules/ezsetup.sh:L2267,L2314` | Chamadas em `Makefile` (`postinst`) e `ezsetup.sh` a `/etc/uci-defaults/99-ark-router-theme` tornam-se no-op após `default_postinst()` (`functions.sh:L377`) executar e remover o script (e quando executado manualmente, `feature-enforce-policies` roda duas vezes). | `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/lib/functions.sh:L374-L388` |

**Totais de Achados:** **5 P0** (`L6A-P0-70..74`), **9 P1** (`L6A-P1-70..78`), **5 P2** (`L6A-P2-70..74`) — **Total: 19 achados**.

---

## Referências consultadas

### LuCI JS API (Documentação Oficial)
- https://openwrt.github.io/luci/jsapi/
- https://openwrt.github.io/luci/jsapi/luci/view
- https://openwrt.github.io/luci/jsapi/luci/poll
- https://openwrt.github.io/luci/jsapi/luci/rpc
- https://openwrt.github.io/luci/jsapi/luci/fs
- https://openwrt.github.io/luci/jsapi/luci/network
- https://openwrt.github.io/luci/jsapi/luci/network/protocol
- https://openwrt.github.io/luci/jsapi/luci/dom

### OpenWrt LuCI — Código-Fonte Upstream (`github.com/openwrt/luci`)
- `openwrt-24.10` `themes/luci-theme-bootstrap`:
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/header.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/footer.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/htdocs/luci-static/resources/menu-bootstrap.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap
- `openwrt-25.12` `themes/luci-theme-bootstrap`:
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/header.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/ucode/template/themes/bootstrap/footer.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/htdocs/luci-static/resources/menu-bootstrap.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/themes/luci-theme-bootstrap/root/etc/uci-defaults/30_luci-theme-bootstrap
- `openwrt-22.03` / `openwrt-19.07` / `openwrt-21.02` (Lua Runtime & Templates):
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/header.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/themes/luci-theme-bootstrap/luasrc/view/themes/bootstrap/footer.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/luasrc/view/header.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/luasrc/view/sysauth.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/luasrc/template.lua
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/luasrc/xml.lua
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/luasrc/dispatcher.lua
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/src/template_parser.c
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/src/template_utils.c
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-19.07/modules/luci-base/luasrc/http.lua
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-21.02/applications/luci-app-mwan3/luasrc/view/mwan/status_diagnostics.htm
- `openwrt-24.10` & `openwrt-25.12` `modules/luci-base`, `modules/luci-compat`, `protocols`, `applications`:
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/header.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/ucode/template/header.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/footer.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/view.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/sysauth.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/error404.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/template/csrftoken.ut
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/dispatcher.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/ucode/dispatcher.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/http.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/ucode/http.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/runtime.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/ucode/uhttpd.uc
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/Makefile
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/contrib/package/ucode-mod-html/src/html.c
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/luci.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/htdocs/luci-static/resources/luci.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/rpc.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/fs.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/network.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/cbi.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-base/htdocs/luci-static/resources/cbi.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/xhr.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/htdocs/luci-static/resources/ui.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-compat/luasrc/view/cbi/header.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-compat/luasrc/view/cbi/header.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-22.03/modules/luci-compat/luasrc/view/cbi/header.htm
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-compat/Makefile
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-lua-runtime/luasrc/template.lua
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan6.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/protocols/luci-proto-vxlan/htdocs/luci-static/resources/protocol/vxlan6.js
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/root/usr/share/luci/menu.d/luci-app-mwan3.json
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/Makefile
  - https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/applications/luci-app-mwan3/Makefile

### ucode, rpcd, uhttpd e OpenWrt Base/Packages
- https://ucode.mein.io/
- https://ucode-lang.org/manual/
- https://raw.githubusercontent.com/jow-/ucode/master/README.md
- https://raw.githubusercontent.com/openwrt/rpcd/master/file.c
- https://raw.githubusercontent.com/openwrt/rpcd/master/session.c
- https://raw.githubusercontent.com/openwrt/rpcd/master/iwinfo.c
- https://raw.githubusercontent.com/openwrt/uhttpd/master/file.c
- https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config
- https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot
- https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/boot
- https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions.sh
- https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/uqmi/Makefile
- https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/ipv6/tayga/Makefile
- https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/ipv6/tayga/files/tayga.sh
- https://openwrt.org/docs/guide-developer/uci-defaults *(via pesquisa web; acesso HTTP direto protegido por desafio Anubis PoW — comportamento verificado no código-fonte de `boot` e `functions.sh` acima)*
