# Verificação C — Auditoria Técnica ARK Router v2.2.31 (`lote5b`, `lote6a`, `lote6b`, `lote7`)

Verificador: `verifier-c` | Modo: somente leitura do código (`git status --short -- root/ src/ scripts/ tests/ Makefile` limpo).

---

## 1. Lote 6A — Rodada 1 (`REPROVADO PARA AJUSTES PONTUAIS`)

- **Arquivos verificados:** `AUDIT_LOTE_6A.md`, `AUDIT_LOTE_6A_parte1.md`, `AUDIT_LOTE_6A_parte2.md`, `AUDIT_LOTE_6A_parte3.md`.
- **Cobertura (APROVADA — 100%):**
  - 29/29 arquivos do escopo (`#8`) presentes; `git status` no código = limpo.
  - Recontagem independente (Python + `rg -P` incluindo declarações, métodos, propriedades e arrow functions atribuídas + checagem de ausência em cabeçalhos `###`): **273/273** funções JS (`formatters.js` 34/34, `header.js` 1/1+3 blocos, `helpers.js` 74/74, `notifications.js` 3/3, `rpc.js` 16/16 `rpc.declare`, `i18n/loader.js` 5/5, `ark-theme.js` 73/73, `ark-guides.js` 1/1, `telemetry.js` 57/57, `protocol/*.js` 4/4, `mwan/status_diagnostics.htm` 5/5), **83/83** permissões em `luci-app-equipe-dashboard.json` (`missing_acl = 0`), **2/2** em `ark-theme.json`, **2/2** rotas `menu.d`, `constants.js`, orçamento `cascade.css`/`mobile.css`, `i18n.{en,es,pt-br}.js`, 6 templates `.ut`/`.htm` e `99-ark-router-theme`.
  - Zero ocorrências de agrupamento/omissão proibidos (`etc.`, `demais seguem o padrão`, `entre outras`).
- **Exatidão (APROVADA — 21/21 fichas verificadas no código real e upstream):**
  - **Todos os 14 P0 confirmados linha a linha:** `L6A-P0-01` (`src/core/formatters.js:L597-618`), `L6A-P0-02` (`ark-theme.json:L1-15` + confirmado que `luci-base.json` 24.10/25.12 não concede `ubus.file.exec`), `L6A-P0-03` (`luci-app-equipe-dashboard.json` + `starlink.js:L769` + confirmado `cgi-io/main.c:L761-762` e ausência em `luci-base.json`), `L6A-P0-40` (`ark-theme.js:L1788` vs `luci.js:L2388`), `L6A-P0-41` (`ark-theme.js:L1212-1267,1318-1329,3535`), `L6A-P0-42` (`ark-theme.js:L14-20` vs `cbi.js:L510-515`), `L6A-P0-43` (`cascade.css:L471-525` vs `ui.js:L3998`), `L6A-P0-44` (`ark-theme.js:L53-73` vs `luci.js:L2183`), `L6A-P0-45` (`ark-theme.js:L3202,3224,3415`), `L6A-P0-70` (`protocol/vxlan{,6}.js` vs `luci-proto-vxlan` 24.10/25.12), `L6A-P0-71` (`header.ut:L37`, `header.htm:L43` vs `luci-base/header.ut:L10`), `L6A-P0-72` (`cbi/header.htm` vs `luci-compat`), `L6A-P0-73` (`mwan/status_diagnostics.htm:L11-14,135-144,183,242-244,301` vs `luci-app-mwan3`), `L6A-P0-74` (`header.htm:L13,L27`).
  - **7 P1 amostrados e confirmados:** `L6A-P1-04` (`formatters.js:L470-488`), `L6A-P1-05` (`helpers.js:L593,606-608` — `is6gMhz = (mhz === 320)` realmente corrompe 6 GHz 80/160 MHz para `'5g'`), `L6A-P1-07` (`helpers.js:L315`), `L6A-P1-08` (`helpers.js:L1216-1225` vs `rpcd/iwinfo.c:L605` e `linux v6.12 net/wireless/util.c:L136`), `L6A-P1-45` (`ark-theme.js:L585-630`), `L6A-P1-70` (`telemetry.js:L1303-1360`), `L6A-P1-78` (`99-ark-router-theme:L11-70` vs `openwrt-24.10/functions.sh:L374-380`).
- **Referências (APROVADA — 121/121 HTTP 200):**
  - Verificadas todas as 121 URLs únicas de `AUDIT_LOTE_6A.md` (0 erros) e inspecionadas em conteúdo 20 fontes primárias upstream (linhas batem com precisão).
- **Pendências objetivas de protocolo (requisito `(c) URL primária` e `(d) código Antes/Depois` em toda crítica):**
  1. `L6A-P0-01` (`AUDIT_LOTE_6A_parte1.md:L1069,L1869` e `AUDIT_LOTE_6A.md:L74`): falta URL primária oficial para `try/catch` (ex.: MDN `https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Statements/try...catch` ou TC39) na ficha, tabela e `## Referências consultadas`.
  2. `L6A-P0-03` (`AUDIT_LOTE_6A_parte1.md:L338`) e `L6A-P1-01` (`AUDIT_LOTE_6A_parte1.md` fichas 1.26–1.40): faltam blocos de código JSON **Antes/Depois** mostrando o acréscimo de `"cgi-io": [ "exec" ]` (`L6A-P0-03`) e a poda de `write.ubus.uci`/`write.uci`/`nlbwmon-action`/órfãos (`L6A-P1-01`).
  3. `L6A-P0-43` e `L6A-P1-42` (`AUDIT_LOTE_6A_parte2.md:L70-L76`): P0 e P1 de CSS estão apenas em prosa — incluir blocos CSS **Antes/Depois** (exceção `body > .cbi-tooltip` para `L6A-P0-43`, remoção de `!important` em `.cbi-dropdown`/`#modal_overlay`/`div[id*="pw"]` para `L6A-P1-42`).
  4. `L6A-P1-45` (`AUDIT_LOTE_6A_parte2.md:L444`, `enhanceTabs`) e `L6A-P1-47` (`AUDIT_LOTE_6A_parte2.md:L893`, `transformNetworkInterfaces`): sugestões em prosa sem blocos JS **Antes/Depois**.
  5. `L6A-P1-73` (`AUDIT_LOTE_6A_parte3.md`, `protocol/rmnet.js` e `protocol/tayga.js`, fichas 2.1 e 2.2): sugestões em prosa sem bloco JS **Antes/Depois**.
  6. `L6A-P2-08` (`AUDIT_LOTE_6A_parte1.md`) e `L6A-P2-73` (`AUDIT_LOTE_6A_parte3.md:L841-L845`): incluir bloco curto **Antes/Depois** para fechar 100% dos achados da tabela com código Antes/Depois.

---

## 2. Lote 7 — Rodada 1 (`APROVADO`)

- **Arquivos verificados:** `AUDIT_LOTE_7.md`, `AUDIT_LOTE_7_parte1.md`, `AUDIT_LOTE_7_parte2.md`, `AUDIT_LOTE_7_parte3.md`.
- **Integridade do repositório:** `git status --short -- root/ src/ scripts/ tests/ Makefile` vazio (somente leitura preservada).
- **Cobertura (APROVADA — 100%):**
  - Recontagem independente confirmada exata:
    - Funções Python/Shell (**30/30**): `scripts/build-apk-mac.py` (3/3), `scripts/build-ipk-mac.py` (2/2), `scripts/qos_package_deps.py` (2/2), `scripts/build_frontend_bundle.py` (5/5), `scripts/offline-review.sh` (9/9), `tests/run_local_tests.sh` (1/1 + 5 estágios), `scripts/generate_feature_contracts.py` (1/1 + 15 blocos `FEATURES`), `tests/verify_feature_contracts.py` (7/7). Zero funções ausentes nos cabeçalhos `###`/`####`.
    - `Makefile`: 19/19 blocos/alvos/regras + 126/126 arquivos em `root/` (`find root -type f | wc -l` = 126).
    - `tests/feature_contracts.yaml`: 76/76 contratos (`grep -c '^- id:'` = 76; 0 contratos faltantes na Parte 2).
    - Suíte `tests/` + `tests/lab/`: 60 arquivos não-`__pycache__` = 3 auditados nas Partes 1/2 (`run_local_tests.sh`, `feature_contracts.yaml`, `verify_feature_contracts.py`) + **57/57** auditados individualmente na Parte 3 (`missing_p3 = 0`) + 105/105 arquivos na Matriz de Cobertura.
  - Zero ocorrências de agrupamentos/omissões proibidos (`etc.`, `demais seguem o padrão`, `entre outras`) nos 4 arquivos.
- **Re-execução real de comandos citados (5 comandos reproduzidos):**
  1. `python3 tests/verify_feature_contracts.py` -> `rc=0` (76 contratos, 7/7 testes negativos OK).
  2. `python3 scripts/generate_feature_contracts.py` (sem `--force`) -> `rc=1` (`NameError: name 'sys' is not defined` na `L1772`, confirmando `L7-P0-21`).
  3. Comparação direta `yaml.safe_load` vs `parse_contracts_yaml_fallback` -> `diffs: 5` exatos (`ARK-WAN-008`, `ARK-LAN-001`, `ARK-WIFI-006`, `ARK-SYS-001`, `ARK-SYS-004`, confirmando `L7-P0-22`).
  4. `python3 tests/test_port_topology_remap.py` -> `Ran 11 tests in 5.718s — OK` (`rc=0`), confirmando suíte comportamental órfã (`L7-P0-35`).
  5. `printf '#!/bin/sh\n[[ -n "$a" ]]\necho $RANDOM\narr=(1 2)\n' | shellcheck -s sh -S error -` -> `rc=0` sem saída, confirmando brecha em `offline-review.sh` (`L7-P1-08`). (Também re-executado `sh scripts/offline-review.sh --full`: 8/9 PASS; único FAIL atual é `audit_docs.py --strict` pelos arquivos novos de auditoria ainda não catalogados.)
- **Exatidão (APROVADA — 20/20 fichas verificadas no código real e upstream):**
  - **Todos os 15 P0 confirmados linha a linha:** `L7-P0-01` (`Makefile:L182` vs `openwrt-25.12` `package-pack.mk:L500-511` e `functions.sh:L219-233`), `L7-P0-02` (`git ls-files -s root/lib/netifd/proto/amneziawg.sh` = `100644` omitido de `Makefile:L78,130,156` vs `netifd/handler.c:L155`), `L7-P0-03` (`Makefile:L47,98` `PKGARCH:=all` + ELF `aarch64` `starlink-dish`), `L7-P0-04` (`cbi/header.htm` colide com `luci-compat` sem `replaces:` em `apk-package.5.scd:L217-221`), `L7-P0-05` (`scripts/build-ipk-mac.py:L14-82` sem `IPKG_INSTROOT`), `L7-P0-06` (`build-apk-mac.py:L135-151` / `build-ipk-mac.py:L63-77` background `apk add`/`opkg install` vs `apk-tools database.c:L3182`), `L7-P0-21`, `L7-P0-22`, `L7-P0-23` (5 contratos órfãos confirmados; distinguiu corretamente `ntp-status` existente de `ntp-sync`/`ntp-save` inexistentes), `L7-P0-30` (`test_interference_matrix.py:L70-91`), `L7-P0-31` (`test_senior_audit_fixes.py:L66`), `L7-P0-32` (`test_harness.py:L698-759` vs `cpython v3.12.0 Lib/unittest/suite.py:L102`), `L7-P0-33` (`test_hardware_tune.py:L141-165`), `L7-P0-34` (`deploy_to_vm.ps1:L15` `$distDir` indefinida), `L7-P0-35` (`test_port_topology_remap.py` órfão).
  - **5 P1 amostrados e confirmados:** `L7-P1-01`, `L7-P1-02` (`sysupgrade:L139`), `L7-P1-07` (`po/en/ark.po:L2937` com `\\"`), `L7-P1-08` (`shellcheck -S error`), `L7-P1-32` (`shellcheck.1.md:L46-52`).
- **Referências (APROVADA — 62/62 HTTP 200):**
  - Todas as 62 URLs únicas de `AUDIT_LOTE_7.md` retornaram HTTP 200 (54 via `urllib` + 8 Alpine GitLab `v3.0.8` e GNU gettext via `curl -sL`). 14 fontes primárias upstream inspecionadas em conteúdo com correspondência exata de linhas e semântica.
- **Resultado:** **APROVADO** — 15 P0, 20 P1, 11 P2 (46 achados).

---

## 3. Lote 6A — Rodada 2 (`APROVADO`)

- **Reverificação pós-ajustes (`#67`):**
  - Todos os 6 itens apontados na Rodada 1 (`#63`) confirmados aplicados e íntegros:
    1. `L6A-P0-01`: URLs primárias MDN (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Statements/try...catch` — HTTP 200) e TC39 (`https://tc39.es/ecma262/multipage/ecmascript-language-statements-and-declarations.html#sec-try-statement` — HTTP 200) adicionadas e verificadas.
    2. `L6A-P0-03` e `L6A-P1-01`: blocos JSON **Antes/Depois** verificados em `AUDIT_LOTE_6A_parte1.md`.
    3. `L6A-P0-43` e `L6A-P1-42`: blocos CSS **Antes/Depois** verificados em `AUDIT_LOTE_6A_parte2.md`.
    4. `L6A-P1-45` e `L6A-P1-47`: blocos JS **Antes/Depois** verificados em `AUDIT_LOTE_6A_parte2.md`.
    5. `L6A-P1-73`: blocos JS **Antes/Depois** verificados em `AUDIT_LOTE_6A_parte3.md`.
    6. `L6A-P2-08` e `L6A-P2-73`: blocos **Antes/Depois** verificados nas Partes 1 e 3.
  - 0 ocorrências de `etc.`/agrupamentos nos 4 arquivos; 123/123 URLs HTTP 200; `git status` no código limpo.
- **Resultado:** **APROVADO** — 14 P0, 30 P1, 21 P2 (65 achados).

---

## 4. Lote 5B — Rodada 1 (`REPROVADO PARA AJUSTES PONTUAIS`)

- **Arquivos verificados:** `AUDIT_LOTE_5B.md`, `AUDIT_LOTE_5B_parte1.md`, `AUDIT_LOTE_5B_parte2.md`, `AUDIT_LOTE_5B_parte3.md`.
- **Integridade do repositório:** `git status --short -- root/ src/ scripts/ tests/ Makefile` vazio.
- **Cobertura (APROVADA — 100%):**
  - **24/24** arquivos do escopo (`#7`) presentes e auditados.
  - Recontagem independente confirmada exata: **170/170** funções shell nos 15 scripts com funções (`missing_in_hdrs = 0` em todos os 15 arquivos), **21/21** funções/handlers JS inline em `root/www/starlink/index.html`, **6/6** scripts sem funções (28 blocos), **1/1** binário ELF (`root/usr/bin/starlink-dish`), **1/1** bloco Nginx (`ark-starlink.locations`).
  - Zero ocorrências de agrupamentos/omissões proibidos (`etc.`, `demais seguem o padrão`, `entre outras`); **121/121** achados com blocos de código cercados **Antes/Depois**.
- **Exatidão (APROVADA — 22/22 fichas verificadas no código real e upstream):**
  - Confirmados no código real e upstream: `L5B-P0-101` (`system.sh:L1131-1165`), `L5B-P0-102` (`ark-clock-preserver` `USE_PROCD=0` vs `rc.common:L121`), `L5B-P0-103` (`ark-safe-shutdown` `USE_PROCD=0` vs `rc.common:L121`), `L5B-P0-104` (`99-ark-router-dhcp-sanitize:L206-214` vs `adguardhome.init:L56-85`), `L5B-P0-105` (`99-ark-router-dhcp-sanitize:L309-319` vs `uclient-fetch.c:L656`), `L5B-P0-201` (`system_hardware_leds.sh:L15-44`), `L5B-P0-203` (`system_hardware_leds.sh:L214` typo `s/_r$/_b/`), `L5B-P0-205` (`system_hardware_leds.sh:L1260`), `L5B-P0-206` (`storage_wol.sh:L581,587,602`), `L5B-P0-207` (`storage_wol.sh:L704-734` vs `fsck.exfat.8`), `L5B-P0-208` (`storage_wol.sh:L666-692`), `L5B-P0-210` (`speedify.sh:L48-65,165-171` + magic real `ADBd` confirmado em `downloads.speedify.com`), `L5B-P0-212` (`speedify.sh:L407-434` vs `firewall4`), `L5B-P0-213` (`speedify.sh:L369-386`), `L5B-P0-214` (`speedify.sh:L151-163,1042`), `L5B-P0-301` (`starlink-telemetry-daemon:L68-76` vs `strings` de `starlink-dish`), `L5B-P0-302` (`init.d/starlink-telemetry` vs `rc.common:L156-163`), `L5B-P0-303` (`ark-starlink-telemetry:L56-75`), `L5B-P0-304` (`ark-mesh-export:L129-144` vs `uhttpd/proc.c:L25-76,170-177`), `L5B-P0-305` (`ark-mesh-export:L16,174-178`), `L5B-P0-306`/`L5B-P0-310` (`starlink-telemetry-mailer:L175-206,241-246`), `L5B-P0-307`/`L5B-P0-308`/`L5B-P0-309` (`ark-starlink.locations`, `starlink.sh:L98-144,275-305` vs `mwan3:L5`, `uci/file.c:L822`, `nginx-util`), `L5B-P1-123` (`odhcpd/src/router.c:L707-712`), `L5B-P1-206` (`ksmbd.init:L57`).
- **Referências (APROVADA com 1 correção de linha):**
  - **126/126** URLs primárias retornaram **HTTP 200** via `curl -sL`; 15 fontes primárias inspecionadas em conteúdo.
- **Pendências objetivas a corrigir antes da aprovação:**
  1. **Tabelas Markdown quebradas por pipes não escapados:** 7 linhas em `AUDIT_LOTE_5B.md` (`L86 L5B-P0-206`, `L87 L5B-P0-207`, `L88 L5B-P0-208`, `L90 L5B-P0-210`, `L94 L5B-P0-214`, `L101 L5B-P0-305`, `L145 L5B-P1-210` — com 7–8 colunas em vez de 6 devido a `| |true`, `unlimited | [0-9]*`, `fe80:*\ | fd*`) e 6 linhas correspondentes em `AUDIT_LOTE_5B_parte2.md` (`L2187`, `L2188`, `L2189`, `L2191`, `L2195`, `L2207`). Escapar pipes internos como `\|` (ou `\|\|`).
  2. **Linha upstream em `L5B-P0-307` (`AUDIT_LOTE_5B.md:L103` e `AUDIT_LOTE_5B_parte3.md`):** em `openwrt/packages` (`openwrt-24.10`) `net/nginx-util/files/uci.conf.template`, `root /www;` está em **L31** (L27 é `gzip on;`). Corrigir `:L27` -> `:L31`.
  3. **URL primária externa para `L5B-P0-303` (`AUDIT_LOTE_5B.md:L99` e `AUDIT_LOTE_5B_parte3.md`):** adicionar URL primária POSIX/man7 de `rmdir(2)` (`https://man7.org/linux/man-pages/man2/rmdir.2.html` ou OpenGroup) na tabela e em `## Referências consultadas`.

---

## 5. Lote 5B — Rodada 2 (`APROVADO`)

- **Reverificação pós-ajustes (`#82`):**
  - Todos os 3 itens apontados na Rodada 1 (`#78`) confirmados aplicados e íntegros:
    1. Tabelas Markdown validadas com `bad_cols = 0` nos 4 arquivos (`AUDIT_LOTE_5B.md`: 121 linhas × 6 colunas; `parte1`: 58 × 5; `parte2`: 37 × 5; `parte3`: 26 × 5).
    2. `L5B-P0-307`: `uci.conf.template:L27` -> `:L31` corrigido (`L27=0`, `L31` presente em índice e Parte 3).
    3. `L5B-P0-303`: URL primária `https://man7.org/linux/man-pages/man2/rmdir.2.html` (HTTP 200 verificado via `curl`) incluída na Parte 3 e no índice (127/127 URLs HTTP 200).
  - `git status` no código limpo.
- **Resultado:** **APROVADO** — 31 P0, 55 P1, 35 P2 (121 achados).

---

## 6. Lote 6B — Rodada 1 (`APROVADO`)

- **Arquivos verificados:** `AUDIT_LOTE_6B.md`, `AUDIT_LOTE_6B_parte1.md`, `AUDIT_LOTE_6B_parte2.md`, `AUDIT_LOTE_6B_parte3.md`, `AUDIT_LOTE_6B_parte4.md`, `AUDIT_LOTE_6B_parte5.md`.
- **Integridade do repositório:** `git status --short -- root/ src/ scripts/ tests/ Makefile` vazio (`overview.js` e `po/*` não lidos).
- **Cobertura (APROVADA — 100%):**
  - Todos os **16/16** módulos em `src/modules/*.js` (`29.069` linhas) cobertos.
  - Recontagem independente via `rg -nP -f docs/audit/full-v2.2.31/scratch/lote6b/js_func_pattern.txt` + validação independente de todos os métodos de topo `*Methods`: **790/790** funções com `hdrs == rg` e `miss_top = 0` em todos os 16 módulos (`adblock.js` 22/22, `devices.js` 44/44, `doctor_perf.js` 62/62, `ezsetup.js` 25/25, `lifecycle.js` 27/27, `netwatch.js` 68/68, `network.js` 71/71, `network_modals.js` 40/40, `render.js` 99/99, `speedify.js` 18/18, `speedtest.js` 17/17, `starlink.js` 19/19, `storage_wol.js` 42/42, `system.js` 111/111, `vpn.js` 36/36, `wifi.js` 89/89).
  - Auditoria de concatenação/escopo de `scripts/build_frontend_bundle.py` presente (0 chaves duplicadas em `Object.assign`, 0 `alert`/`confirm`/`prompt`).
  - Zero ocorrências de agrupamentos/omissões proibidos (`etc.`, `demais seguem o padrão`, `entre outras`), 0 `REF NÃO VERIFICADA`, 0 linhas de tabela quebradas nos 6 arquivos (`bad_cols = 0`), 155 blocos cercados **Antes/Depois** cobrindo todos os 106 achados.
- **Checagem especial RPC Frontend ↔ Backend (`root/usr/sbin/equipe-dashboard-control` + `root/usr/lib/ark/modules/*.sh`):**
  - Varredura independente de **182 ações literais únicas** disparadas via `fs.exec('/usr/sbin/equipe-dashboard-control', ...)` em `src/modules/*.js`: **0 ações órfãs** no roteamento de `$1`, confirmando o relatório.
  - Quebras reais de contrato de argumentos/valor confirmadas diretamente no código: `L6B-P0-01` (`adblock.js:L828` vs `adblock.sh:L1024-1052`), `L6B-P0-04` (`starlink.js:L488,618` vs `starlink.sh:L381`), `L6B-P0-203` (`system.js:L853`), `L6B-P0-308` (`devices.js:L1956,1995`).
- **Exatidão (APROVADA — 23/23 P0s verificados no código real):**
  - Todos os **23 P0s** conferidos linha a linha (`L6B-P0-01..05`, `L6B-P0-201..207`, `L6B-P0-301..311`) — **23/23 verdadeiros**, 0 falsos positivos (incluindo XSS `ui.showModal` em `vpn.js:L235,395` e `wifi.js:L157`, `ReferenceError: irqbalanceFeat` em `network_modals.js:L23`, `window.self` em `system.js:L2983`, `ev.currentTarget === null` em 3 `.catch()`, `'no-ack-filter'.indexOf('ack-filter')` em `network.js:L1042`, `equipeDashboardConfig.sqm` sem `values(...)` em `network.js:L409`, `savePerf` em `doctor_perf.js:L878-907`, `triggerWolWake` em `storage_wol.js:L974`, `format-prepare` race em `storage_wol.js:L197`, e `r.code` ignorado em `network.js`/`netwatch.js`/`storage_wol.js`/`doctor_perf.js`).
- **Referências (APROVADA — 60/60 HTTP 200):**
  - Todas as **60 URLs primárias únicas** de `AUDIT_LOTE_6B.md` verificadas **HTTP 200** via `curl -sL`. 10 fontes primárias upstream inspecionadas em conteúdo (`openwrt/luci` `openwrt-24.10` `fs.js:L268,L405`, `ui.js:L3956,L3982`, `luci.js:L1315,L1415`, `luci-app-package-manager.json`, `busybox/networking/ping.c`, LuCI JSAPI) com correspondência exata.
- **Resultado:** **APROVADO** — 23 P0, 47 P1, 36 P2 (106 achados).

---

## Resumo Consolidado — Verificador C (4/4 Lotes Aprovados)

| Lote | Status | Rodadas | Escopo Verificado | Achados (P0 / P1 / P2) | Fichas Amostradas | URLs Verificadas |
|---|---|---:|---|---|---:|---:|
| `lote5b` | **APROVADO** | 2 | 24/24 arquivos (170 shell + 7 embutidas + 21 JS + 6 scripts + ELF + Nginx) | **121** (31 / 55 / 35) | 22+ | 127/127 (200) |
| `lote6a` | **APROVADO** | 2 | 29/29 arquivos (273 JS + 85 ACL + 2 menu + 7 templates/scripts + CSS/i18n) | **65** (14 / 30 / 21) | 21 | 123/123 (200) |
| `lote6b` | **APROVADO** | 1 | 16/16 módulos `src/modules/*.js` (790/790 funções JS + 182 ações RPC) | **106** (23 / 47 / 36) | 23 | 60/60 (200) |
| `lote7` | **APROVADO** | 1 | 30 funções Py/Sh + 19 blocos `Makefile` + 126 `root/` + 76 contratos + 57 `tests/` | **46** (15 / 20 / 11) | 20 (+5 cmds) | 62/62 (200) |
| **Total C** | **4/4 APROVADOS** | — | **100% N/N, `git status` limpo** | **338** (**83 P0 / 152 P1 / 103 P2**) | **86+** | **372/372 (200)** |
