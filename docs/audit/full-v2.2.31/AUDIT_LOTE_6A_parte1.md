# Auditoria Técnica ARK Router v2.2.31 — Lote 6A (Parte 1: ACLs `rpcd`, Menu LuCI e Núcleo SPA `src/core/`)

- **Repositório:** `GitHub/luci-app-ark-router`
- **Versão confirmada:** `2.2.31` (`VERSION`: `2.2.31`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"`, `src/core/header.js:L30` `ARK_BUILD_VERSION = '2.2.31'` — sem divergências).
- **Auditor:** `lote6a` (Parte 1 de 3; Parte 2: tema/guides/CSS em `AUDIT_LOTE_6A_parte2.md`; Parte 3: telemetria/protocolos/i18n/templates/`uci-defaults` em `AUDIT_LOTE_6A_parte3.md`; índice consolidado em `AUDIT_LOTE_6A.md`).
- **Modo:** somente leitura do código; `overview.js` e `po/*` não lidos.

## Resumo de Cobertura e Comandos de Contagem (Parte 1)

Comando oficial de contagem JS utilizado (`docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh`):

```sh
P='^\s*(async\s+)?function\s*\*?\s*[A-Za-z_$][\w$]*\s*\(|^\s*(const|let|var)\s+[A-Za-z_$][\w$]*\s*=\s*(async\s+)?(function\b|\([^)]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)|^\s*[A-Za-z_$][\w$]*\s*:\s*(async\s+)?(function\b|\([^)]*\)\s*=>|[A-Za-z_$][\w$]*\s*=>)|^\s*(async\s+)?(?!(if|for|while|switch|catch|function|return|else)\b)[A-Za-z_$][\w$]*\s*\([^)]*\)\s*\{\s*$|^\s*[A-Za-z_$][\w$.]*\s*=\s*(async\s+)?function\b'
rg -n -P "$P" <arquivo>
```

Contagem complementar de declarações `rpc.declare`: `rg -n 'rpc\.declare\(' src/core/rpc.js`.
Contagem complementar de funções inline na mesma linha (`notifications.js:L11`): `rg -n 'function\b|=>' src/core/notifications.js`.

| Arquivo | Tipo | Itens / Funções encontradas | Auditadas | Observação de contagem |
|---|---|---:|---:|---|
| `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json` | ACL JSON | 83 permissões individuais | 83/83 | 24 `read.file` + 2 `write.file` + 21 `read.ubus` + 6 `write.ubus` + 15 `read.uci` + 15 `write.uci` |
| `root/usr/share/rpcd/acl.d/ark-theme.json` | ACL JSON | 2 permissões individuais | 2/2 | 1 `read.file` + 1 `write.file` (+ auditoria do grupo `luci-access` e escopo `ubus`) |
| `root/usr/share/luci/menu.d/luci-app-equipe-dashboard.json` | Menu JSON | 2 rotas de menu | 2/2 | `admin/equipe-dashboard` e `admin/status/ark-telemetry` |
| `src/core/constants.js` | JS dados | 0 funções (1 objeto, 23 chaves) | 1/1 bloco | `FEATURE_META` (`L1-L25`) |
| `src/core/formatters.js` | JS núcleo | 34 funções nomeadas | 34/34 | Contagem exata via `count_js.sh` |
| `src/core/header.js` | JS núcleo | 1 função nomeada (+ 3 blocos) | 1/1 (+3) | `proto.attr` (`L15-L26`) + diretivas/URL/CSS |
| `src/core/helpers.js` | JS núcleo | 74 funções nomeadas (+ 1 tabela) | 74/74 (+1) | Contagem exata via `count_js.sh` + `PING_TARGET_PRESETS` |
| `src/core/notifications.js` | JS núcleo | 3 funções nomeadas | 3/3 | 2 via `count_js.sh` + 1 inline `remove` (`L11`) |
| `src/core/rpc.js` | JS RPC | 16 funções (`rpc.declare`) | 16/16 | 0 literais + 16 geradas por `rpc.declare()` |
| `src/core/i18n/loader.js` | JS i18n | 5 funções nomeadas | 5/5 | Contagem exata via `count_js.sh` |

---

## 1. `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json`

Permissões encontradas: 83 | Permissões auditadas: 83/83
Verificação estrutural: JSON válido (`L1-L56`), grupo único `"luci-app-equipe-dashboard"`, blocos `"read"` (`L4-L43`) e `"write"` (`L44-L54`).

### Contexto upstream de validação (`rpcd` + `cgi-io` + `uhttpd`)
1. `rpcd` `session.c` (`L144-L148`, `L1020-L1115`): casa padrões com `fnmatch(pattern, target, FNM_NOESCAPE)` **sem `FNM_PATHNAME`**, ou seja, `*` atravessa `/`. O nível `"write"` implica automaticamente `"read"` (`session.c:L985-L987`). Scopes em notação de array (`"uci": [...]`, `"cgi-io": [...]`) registram `(scope, objeto, "read"|"write")`.
2. `rpcd` `file.c` (`L256-L390`): em `read`/`write`/`list`/`stat`, chama primeiro `rpc_canonicalize_path()` (normalização textual de `//`, `/./`, `/../`) e depois `rpc_check_symlink_access()`, que executa `realpath()` e **revalida a ACL contra o destino real** (motivo do guardrail `AL-ARK-023`). Em `file.exec` (`file.c:L1034-L1090`), testa primeiro `rpc_file_access(sid, executable, "exec")`; se negado, concatena `"<executable> <arg1> <arg2>..."` em `cmdstr` e retesta contra padrões com argumentos (ex.: `"/usr/libexec/nlbwmon-action download *"`).
3. `uhttpd` `ubus.c` (`L311-L326`): antes de encaminhar qualquer chamada HTTP `/ubus` ao `rpcd`, valida `session.access` no escopo `"ubus"` para `(object, method)`.
4. `cgi-io` `main.c` (`L761-L762`, `L810-L826`): `/cgi-bin/cgi-exec` (usado por `fs.exec_direct()`) exige **duas** permissões: primeiro `session_access(sid, "cgi-io", "exec", "read")` e depois `session_access(sid, "file", cmdline|exe, "exec")`.
5. `rpcd` `uci.c` (`L325-L349`): a ACL `"uci"` aplica-se **somente** a chamadas `ubus` no objeto `uci`; execuções shell de `/sbin/uci` dentro de `/usr/sbin/equipe-dashboard-control` (rodando como `root`) não consultam a ACL `"uci"`.

### Ficha por permissão — Bloco `read.file` (`L5-L30`, 24 permissões)

#### 1.1 `read.file["/bin/ping"] = ["exec"]` (`L6`) — Nota: B
- **O que faz e papel arquitetural:** Autoriza `file.exec` do binário `/bin/ping` para medições de latência das WANs.
- **Contrato / forma correta de chamar:** `fs.exec('/bin/ping', ['-c', '1', '-W', '2', '-I', bindTarget, pingTarget])`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L340`, `src/modules/lifecycle.js:L433`, `src/modules/network.js:L2767`.
- **Auditoria de engenharia:** Em `rpcd/file.c:L1065`, permitir o executável sem restrição de argumentos libera qualquer flag de `/bin/ping` sob privilégio `root` (incluindo flood `-f` ou pacotes grandes `-s 65000` em BusyBox `ping` se compilado com flood, ou travamento até o timeout de 30 s do `rpcd`). Além disso, `lifecycle.js:L340` não passa `--` antes de `pingTarget` (ver `resolvePingTarget()`).
- **Confronto com upstream:** Segue exatamente o mesmo padrão de `luci-mod-network-diagnostics` em `openwrt/luci` (`openwrt-24.10`, `modules/luci-mod-network/root/usr/share/rpcd/acl.d/luci-mod-network.json:L54`), que também declara `"/bin/ping": [ "exec" ]` em `read`.
- **Sugestão (`L6A-P2-09`):** Para endurecimento acima do stock, restringir argumentos via padrão `"/bin/ping -c 1 -W 2 -I *": [ "exec" ]` (ou wrapper dedicado validando alvo sem `-` inicial), reduzindo abuso em sessões somente-leitura.

#### 1.2 `read.file["/tmp/equipe-traffic-history.csv"] = ["read"]` (`L7`) — Nota: S
- **O que faz e papel arquitetural:** Permite leitura do CSV de amostras de tráfego 24h gerado em RAM.
- **Contrato / forma correta de chamar:** `fs.read('/tmp/equipe-traffic-history.csv')` via `ubus file.read`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L281`.
- **Auditoria de engenharia:** Caminho literal sem glob, somente leitura; `/tmp` no OpenWrt é `tmpfs` (diretório real, não symlink), logo `realpath()` mantém o caminho idêntico.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` (`realpath()` idêntico -> acesso permitido).

#### 1.3 `read.file["/tmp/equipe-wan-daily.csv"] = ["read"]` (`L8`) — Nota: S
- **O que faz e papel arquitetural:** Permite leitura do resumo diário de consumo por WAN em RAM.
- **Contrato / forma correta de chamar:** `fs.read('/tmp/equipe-wan-daily.csv')`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L285`.
- **Auditoria de engenharia:** Caminho literal sem glob, somente leitura, destino real em `/tmp`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.4 `read.file["/tmp/ark-doctor-last.json"] = ["read"]` (`L9`) — Nota: S
- **O que faz e papel arquitetural:** Permite leitura do último relatório JSON do ARK Doctor.
- **Contrato / forma correta de chamar:** `fs.read('/tmp/ark-doctor-last.json')`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L292`.
- **Auditoria de engenharia:** Caminho literal sem glob, somente leitura, destino real em `/tmp`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.5 `read.file["/var/log/ark-doctor.log"] = ["read"]` (`L10`) — Nota: A
- **O que faz e papel arquitetural:** Autorizaria leitura direta do log do ARK Doctor via `/var/log` (symlink para `/tmp/log`).
- **Contrato / forma correta de chamar:** `fs.read('/var/log/ark-doctor.log')`.
- **Chamadores reais e ordem:** **Nenhum chamador `fs.read` no frontend** (`src/modules/doctor_perf.js:L1606` lê o log via `fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-log'])`, não via `fs.read`). Referências em `doctor_perf.js:L1508` e `system.js:L3341` são apenas texto de rótulo UI.
- **Auditoria de engenharia:** Permissão órfã (não utilizada pelo frontend). Por estar em par com `/tmp/log/ark-doctor.log` (`L11`), respeitaria `realpath()` caso fosse usada, sem risco de exposição de segredos, mas viola menor privilégio estrito (limpeza).
- **Confronto com upstream:** `rpcd/file.c:L269-L275` exige ambos `/var/log/...` e `/tmp/log/...` apenas se `file.read` for chamado.
- **Sugestão (`L6A-P1-01`):** Remover `L10` e `L11` se o log continuar sendo servido exclusivamente via `doctor-log`, ou migrar `doctor_perf.js:L1606` para `fs.read` (eliminando um fork shell).

#### 1.6 `read.file["/tmp/log/ark-doctor.log"] = ["read"]` (`L11`) — Nota: A
- **O que faz e papel arquitetural:** Destino `realpath()` de `/var/log/ark-doctor.log` (no OpenWrt `/var` -> `/tmp`).
- **Contrato / forma correta de chamar:** Verificação secundária de `rpc_check_symlink_access()` quando `/var/log/ark-doctor.log` é lido.
- **Chamadores reais e ordem:** **Nenhum chamador `fs.read` no frontend** (mesma análise de `L10`).
- **Auditoria de engenharia:** Caminho literal sem glob; órfão porque `doctor_perf.js:L1606` usa `equipe-dashboard-control doctor-log`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` (`AL-ARK-023`).
- **Sugestão (`L6A-P1-01`):** Remover junto com `L10` ou usar `fs.read` no frontend.

#### 1.7 `read.file["/proc/net/arp"] = ["read"]` (`L12`) — Nota: S
- **O que faz e papel arquitetural:** Permite leitura da tabela ARP do kernel para descoberta de dispositivos LAN.
- **Contrato / forma correta de chamar:** `fs.read('/proc/net/arp')`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L287` (`src/modules/devices.js:L434` apenas menciona em texto/comentário).
- **Auditoria de engenharia:** Necessário em par com `/proc/*/net/arp` (`L13`) porque `/proc/net` é symlink para `self/net` (`AL-ARK-023`).
- **Confronto com upstream:** Em `rpcd/file.c:L385` + `L269-L275`, `rpcd` checa primeiro o caminho textual `/proc/net/arp` e depois o `realpath()` `/proc/<pid>/net/arp`.

#### 1.8 `read.file["/proc/*/net/arp"] = ["read"]` (`L13`) — Nota: A
- **O que faz e papel arquitetural:** Cobre a resolução `realpath("/proc/net/arp")` -> `/proc/<rpcd_pid>/net/arp` (`AL-ARK-023`).
- **Contrato / forma correta de chamar:** Verificação pós-`realpath()` disparada por `fs.read('/proc/net/arp')`.
- **Chamadores reais e ordem:** Indireto via `src/modules/lifecycle.js:L287`.
- **Auditoria de engenharia:** Como `fnmatch` no `rpcd` (`session.c:L146`) não usa `FNM_PATHNAME`, `/proc/*/net/arp` casa qualquer namespace de rede `/proc/<pid>/net/arp` (informação ARP já restrita a tabelas de vizinhos). Na prática, no OpenWrt sem containers, todos os processos compartilham o netns raiz.
- **Confronto com upstream:** Exigido pelo fix de segurança `rpc_check_symlink_access()` em `openwrt/rpcd` (`file.c:L256-L275`) em OpenWrt 24.10/25.12.
- **Sugestão:** Manter; alternativa ligeiramente mais estreita seria `/proc/[0-9]*/net/arp` (suportado por POSIX `fnmatch`).

#### 1.9 `read.file["/proc/stat"] = ["read"]` (`L14`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de contadores de CPU por núcleo na view de telemetria em tempo real.
- **Contrato / forma correta de chamar:** `fs.read('/proc/stat')`.
- **Chamadores reais e ordem:** `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L506`, `L1325`.
- **Auditoria de engenharia:** Caminho literal em procfs (não symlink), somente leitura, zero risco.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.10 `read.file["/proc/meminfo"] = ["read"]` (`L15`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de uso de memória/cache/buffers/swap na telemetria em tempo real.
- **Contrato / forma correta de chamar:** `fs.read('/proc/meminfo')`.
- **Chamadores reais e ordem:** `telemetry.js:L507`, `L1326`.
- **Auditoria de engenharia:** Caminho literal, somente leitura, não symlink.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.11 `read.file["/proc/net/dev"] = ["read"]` (`L16`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de contadores RX/TX de interfaces de rede na telemetria em tempo real.
- **Contrato / forma correta de chamar:** `fs.read('/proc/net/dev')`.
- **Chamadores reais e ordem:** `telemetry.js:L509`, `L1328`.
- **Auditoria de engenharia:** Em par correto com `/proc/*/net/dev` (`L17`, `AL-ARK-023`).
- **Confronto com upstream:** Conforme `rpcd/file.c:L256-L275`.

#### 1.12 `read.file["/proc/*/net/dev"] = ["read"]` (`L17`) — Nota: A
- **O que faz e papel arquitetural:** Cobre `realpath("/proc/net/dev")` -> `/proc/<rpcd_pid>/net/dev` (`AL-ARK-023`).
- **Contrato / forma correta de chamar:** Verificação pós-`realpath()` disparada por `fs.read('/proc/net/dev')`.
- **Chamadores reais e ordem:** Indireto via `telemetry.js:L509`, `L1328`.
- **Auditoria de engenharia:** Mesma nota de `L13`: `*` em `fnmatch` sem `FNM_PATHNAME`, porém prefixo `/proc/` e sufixo `/net/dev` restringem a contadores de interface; `[0-9]*` seria ainda mais estrito.
- **Confronto com upstream:** Exigido por `rpcd/file.c:L256-L275`.
- **Sugestão:** Opcionalmente estreitar para `/proc/[0-9]*/net/dev`.

#### 1.13 `read.file["/proc/loadavg"] = ["read"]` (`L18`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de load average 1/5/15 min na telemetria.
- **Contrato / forma correta de chamar:** `fs.read('/proc/loadavg')`.
- **Chamadores reais e ordem:** `telemetry.js:L508`, `L1327`.
- **Auditoria de engenharia:** Caminho literal, somente leitura, não symlink.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.14 `read.file["/proc/uptime"] = ["read"]` (`L19`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de uptime do sistema na telemetria.
- **Contrato / forma correta de chamar:** `fs.read('/proc/uptime')`.
- **Chamadores reais e ordem:** `telemetry.js:L505`, `L1324`.
- **Auditoria de engenharia:** Caminho literal, somente leitura, não symlink.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.15 `read.file["/proc/sys/net/netfilter/nf_conntrack_count"] = ["read"]` (`L20`) — Nota: S
- **O que faz e papel arquitetural:** Leitura da contagem atual de entradas conntrack na telemetria.
- **Contrato / forma correta de chamar:** `fs.read('/proc/sys/net/netfilter/nf_conntrack_count')`.
- **Chamadores reais e ordem:** `telemetry.js:L510`, `L1329`.
- **Auditoria de engenharia:** Caminho literal, somente leitura, não symlink.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.16 `read.file["/proc/sys/net/netfilter/nf_conntrack_max"] = ["read"]` (`L21`) — Nota: S
- **O que faz e papel arquitetural:** Leitura do limite máximo da tabela conntrack na telemetria.
- **Contrato / forma correta de chamar:** `fs.read('/proc/sys/net/netfilter/nf_conntrack_max')`.
- **Chamadores reais e ordem:** `telemetry.js:L504`.
- **Auditoria de engenharia:** Caminho literal, somente leitura, não symlink.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.17 `read.file["/sys/class/thermal/thermal_zone0/temp"] = ["read"]` (`L22`) — Nota: A
- **O que faz e papel arquitetural:** Leitura da temperatura da zona térmica 0 no painel principal.
- **Contrato / forma correta de chamar:** `fs.read('/sys/class/thermal/thermal_zone0/temp')`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L278`.
- **Auditoria de engenharia:** Redundante com `L23` (`/sys/class/thermal/thermal_zone*/temp`), porém explícito e inofensivo; pareado com `L26` para `realpath()`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` (`AL-ARK-023`).
- **Sugestão:** Manter ou remover redundância com `L23`.

#### 1.18 `read.file["/sys/class/thermal/thermal_zone*/temp"] = ["read"]` (`L23`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de sensores térmicos descobertos dinamicamente pela telemetria (`s.path` vindo de `system-hardware-info`).
- **Contrato / forma correta de chamar:** `fs.read(s.path)` onde `s.path` está em `/sys/class/thermal/thermal_zoneN/temp`.
- **Chamadores reais e ordem:** `telemetry.js:L840` e `lifecycle.js:L278`.
- **Auditoria de engenharia:** Glob restrito a `temp` sob `thermal_zone*`, pareado com `L26` para `realpath()` (`AL-ARK-023`).
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` e `session.c:L146`.

#### 1.19 `read.file["/sys/class/hwmon/hwmon*/temp*_input"] = ["read"]` (`L24`) — Nota: S
- **O que faz e papel arquitetural:** Leitura de sensores térmicos `hwmon` (ex.: MediaTek/Atheros/x86) descobertos dinamicamente na telemetria.
- **Contrato / forma correta de chamar:** `fs.read(s.path)` onde `s.path` aponta para `/sys/class/hwmon/hwmonN/tempM_input`.
- **Chamadores reais e ordem:** `telemetry.js:L840` (caminhos populados pelo backend em `system-hardware-info`).
- **Auditoria de engenharia:** Somente leitura de temperatura, pareado com `L27` para `realpath()` (`AL-ARK-023`).
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.20 `read.file["/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq"] = ["read"]` (`L25`) — Nota: S
- **O que faz e papel arquitetural:** Leitura da frequência instantânea por núcleo na telemetria em tempo real.
- **Contrato / forma correta de chamar:** `fs.read('/sys/devices/system/cpu/cpu' + c + '/cpufreq/scaling_cur_freq')`.
- **Chamadores reais e ordem:** `telemetry.js:L511`, `L847`.
- **Auditoria de engenharia:** No kernel Linux, `cpuN/cpufreq` é symlink para `../cpufreq/policyK`; pareado corretamente com `L28` (`AL-ARK-023`).
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.21 `read.file["/sys/devices/*/thermal_zone*/temp"] = ["read"]` (`L26`) — Nota: S
- **O que faz e papel arquitetural:** Destino `realpath()` de `/sys/class/thermal/thermal_zone*/temp` (ex.: `/sys/devices/virtual/thermal/thermal_zone0/temp` ou `/sys/devices/platform/.../thermal_zone0/temp`).
- **Contrato / forma correta de chamar:** Validação interna de `rpc_check_symlink_access()`.
- **Chamadores reais e ordem:** Indireto via `lifecycle.js:L278` e `telemetry.js:L840`.
- **Auditoria de engenharia:** Como `fnmatch` no `rpcd` não usa `FNM_PATHNAME` (`session.c:L146`), `*` cobre subcaminhos multi-nível (`virtual/thermal`, `platform/...`), garantindo funcionamento em qualquer SoC (`AL-ARK-023`) mantendo restrição ao arquivo `temp`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` e `rpcd/session.c:L146`.

#### 1.22 `read.file["/sys/devices/*/hwmon*/temp*_input"] = ["read"]` (`L27`) — Nota: S
- **O que faz e papel arquitetural:** Destino `realpath()` de `/sys/class/hwmon/hwmon*/temp*_input` (`AL-ARK-023`).
- **Contrato / forma correta de chamar:** Validação interna de `rpc_check_symlink_access()`.
- **Chamadores reais e ordem:** Indireto via `telemetry.js:L840`.
- **Auditoria de engenharia:** Seguro e necessário; `*` sem `FNM_PATHNAME` casa `/sys/devices/platform/.../hwmon/hwmon0/temp1_input`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275` e `rpcd/session.c:L146`.

#### 1.23 `read.file["/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq"] = ["read"]` (`L28`) — Nota: S
- **O que faz e papel arquitetural:** Destino `realpath()` de `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` (`AL-ARK-023`).
- **Contrato / forma correta de chamar:** Validação interna de `rpc_check_symlink_access()`.
- **Chamadores reais e ordem:** Indireto via `telemetry.js:L511`, `L847`.
- **Auditoria de engenharia:** Restrito exatamente ao arquivo de frequência sob `policy*`.
- **Confronto com upstream:** Conforme `rpcd/file.c:L269-L275`.

#### 1.24 `read.file["/www/luci-static/resources/preload"] = ["list"]` (`L29`) — Nota: S
- **O que faz e papel arquitetural:** Permite listar módulos `preload/*.js` carregados na inicialização do runtime LuCI.
- **Contrato / forma correta de chamar:** `file.list('/www/luci-static/resources/preload')` disparado por `luci.js:L2551-L2556`.
- **Chamadores reais e ordem:** Runtime LuCI base (`modules/luci-base/htdocs/luci-static/resources/luci.js:L2551-L2556`).
- **Auditoria de engenharia:** Mínimo e seguro (somente `list` em diretório estático público); redundante se o usuário já possui `luci-base` (`"/*": ["list"]`), mas útil para ACL autocontida.
- **Confronto com upstream:** Alinhado a `luci.js:L2551-L2556` (`openwrt-24.10`).

### Ficha por permissão — Bloco `read.ubus` (`L31-L41`, 9 objetos / 21 métodos)

#### 1.25 `read.ubus["file"] = ["exec", "read", "list"]` (`L32`) — Nota: S (3 métodos: `file.exec`, `file.read`, `file.list`)
- **O que faz e papel arquitetural:** Habilita no `uhttpd` os métodos ubus `file.exec`, `file.read` e `file.list` necessários às regras `read.file`.
- **Contrato / forma correta de chamar:** `fs.exec`, `fs.read`, `fs.list` -> `/ubus` `file.{exec,read,list}`.
- **Chamadores reais e ordem:** `file.exec`: `lifecycle.js:L340,L433`, `network.js:L2767`; `file.read`: `lifecycle.js:L278-L292`, `telemetry.js:L504-L511,L840,L847,L1324-L1329`; `file.list`: `luci.js:L2551-L2556`.
- **Auditoria de engenharia:** Corretamente pareado com os escopos `read.file` (`exec`, `read`, `list`); sem `file.write` ou `file.remove` em `read`. (Ver porém `L6A-P0-03`: falta `"cgi-io": ["exec"]` no bloco `read` para `fs.exec_direct` em `starlink.js:L769`.)
- **Confronto com upstream:** `uhttpd/ubus.c:L311-L326` exige este escopo `ubus` além do escopo `file`.

#### 1.26 `read.ubus["iwinfo"] = ["assoclist", "survey", "scan", "freqlist", "countrylist", "info", "txpowerlist", "phyname"]` (`L33`) — Nota: A (8 métodos)
- **O que faz e papel arquitetural:** Autoriza leitura de métricas e tabelas regulatórias Wi-Fi via `rpcd-mod-iwinfo`.
- **Contrato / forma correta de chamar:** `rpc.declare({ object: 'iwinfo', method: '<m>', params: ['device'] })`.
- **Chamadores reais e ordem:**
  - `iwinfo.assoclist`: `src/core/rpc.js:L9` (`lifecycle.js:L353,L358`), `telemetry.js:L14` (`L854`) — **usado**.
  - `iwinfo.survey`: `src/core/rpc.js:L10` (`lifecycle.js:L362,L363`), `ark-theme.js:L1577` — **usado**.
  - `iwinfo.scan`: `src/core/rpc.js:L11` (`wifi.js:L1333,L1334,L3023,L3024`) — **usado**.
  - `iwinfo.freqlist`: `src/core/rpc.js:L12` (`wifi.js:L1335,L1336`) — **usado**.
  - `iwinfo.countrylist`: `src/core/rpc.js:L13` (`wifi.js:L1925`) — **usado**.
  - `iwinfo.info`: `src/core/rpc.js:L15` (`lifecycle.js:L346,L365`, `wifi.js:L1640,L1651-L1653`) — **usado**.
  - `iwinfo.txpowerlist`: `src/core/rpc.js:L14` (`wifi.js:L1689,L1690,L1693`) — **usado**.
  - `iwinfo.phyname`: **0 chamadores** em `src/` ou `root/www/` — **órfão**.
- **Auditoria de engenharia:** 7 dos 8 métodos são estritamente necessários e somente leitura; `phyname` é órfão (baixo risco, pois só mapeia seção UCI para nome de phy).
- **Confronto com upstream:** Métodos existem em `openwrt/rpcd/master/iwinfo.c`.
- **Sugestão (`L6A-P1-01`):** Remover `phyname` se não houver plano de uso no frontend.

#### 1.27 `read.ubus["luci-rpc"] = ["getDHCPLeases", "getHostHints"]` (`L34`) — Nota: S (2 métodos)
- **O que faz e papel arquitetural:** Leitura de leases DHCPv4/v6 e mapa de hints de hosts (`dnsmasq`/ARP/ethers).
- **Contrato / forma correta de chamar:** `callDHCPLeases()`, `callHostHints()` (`src/core/rpc.js:L7-L8`), `callTmDHCPLeases()`, `callTmHostHints()` (`telemetry.js:L12-L13`).
- **Chamadores reais e ordem:** `lifecycle.js:L270,L286`, `telemetry.js:L495-L496`.
- **Auditoria de engenharia:** Mínimo e necessário, somente leitura.
- **Confronto com upstream:** `luci-base` (`openwrt-24.10`, `libs/rpcd-mod-luci/src/luci.c`).

#### 1.28 `read.ubus["mwan3"] = ["status"]` (`L35`) — Nota: S (1 método)
- **O que faz e papel arquitetural:** Consulta de status de interfaces Multi-WAN (fallback quando `mwan-status-fast` retorna vazio).
- **Contrato / forma correta de chamar:** `callMwanStatus()` (`src/core/rpc.js:L6`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L254`.
- **Auditoria de engenharia:** Somente leitura, método único necessário.
- **Confronto com upstream:** Conforme `openwrt/packages` `mwan3` rpcd script.

#### 1.29 `read.ubus["network.device"] = ["status"]` (`L36`) — Nota: S (1 método)
- **O que faz e papel arquitetural:** Consulta de estado L2/estatísticas de dispositivos de rede (`netifd`).
- **Contrato / forma correta de chamar:** `callDeviceStatus(name)` (`src/core/rpc.js:L4`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L323,L324,L326,L333,L334,L364`.
- **Auditoria de engenharia:** Somente leitura, necessário.
- **Confronto com upstream:** `netifd` ubus API (`network.device status`).

#### 1.30 `read.ubus["network.interface"] = ["dump"]` (`L37`) — Nota: S (1 método)
- **O que faz e papel arquitetural:** Consulta completa do estado L3 de todas as interfaces lógicas (`netifd`).
- **Contrato / forma correta de chamar:** `callInterfaceDump()` (`src/core/rpc.js:L3`), `callTmInterfaceDump()` (`telemetry.js:L10`).
- **Chamadores reais e ordem:** `lifecycle.js:L269`, `telemetry.js:L493`.
- **Auditoria de engenharia:** Somente leitura, necessário.
- **Confronto com upstream:** Alinhado a `luci-base-network-status` (`luci-base.json`).

#### 1.31 `read.ubus["network.wireless"] = ["status"]` (`L38`) — Nota: S (1 método)
- **O que faz e papel arquitetural:** Consulta de estado dos rádios e interfaces Wi-Fi ativos no `netifd`.
- **Contrato / forma correta de chamar:** `callWirelessStatus()` (`src/core/rpc.js:L5`), `callTmWirelessStatus()` (`telemetry.js:L11`).
- **Chamadores reais e ordem:** `lifecycle.js:L282`, `wifi.js:L1640,L1646`, `telemetry.js:L494`.
- **Auditoria de engenharia:** Somente leitura, necessário.
- **Confronto com upstream:** `netifd` ubus API (`network.wireless status`).

#### 1.32 `read.ubus["system"] = ["board", "info"]` (`L39`) — Nota: S (2 métodos)
- **O que faz e papel arquitetural:** Leitura de modelo/placa/kernel (`system.board`) e RAM/load/uptime (`system.info`).
- **Contrato / forma correta de chamar:** `callSystemBoard()`, `callSystemInfo()` (`src/core/rpc.js:L1-L2`), `callTmBoard()` (`telemetry.js:L9`).
- **Chamadores reais e ordem:** `lifecycle.js:L203,L269`, `telemetry.js:L492`.
- **Auditoria de engenharia:** Somente leitura, ambos usados.
- **Confronto com upstream:** `procd`/`ubus` objeto `system`.

#### 1.33 `read.ubus["uci"] = ["changes", "get"]` (`L40`) — Nota: A (2 métodos: `uci.changes`, `uci.get`)
- **O que faz e papel arquitetural:** Autoriza leitura de configurações UCI (`uci.get`) e consulta de alterações não aplicadas (`uci.changes`).
- **Contrato / forma correta de chamar:** `callUciGet(config)` (`src/core/rpc.js:L16`), `callTmUciGet(config)` (`telemetry.js:L15`).
- **Chamadores reais e ordem:** `uci.get`: `lifecycle.js:L265,L271-L276,L283,L284,L289`, `telemetry.js:L498-L501`. `uci.changes`: **0 chamadores diretos** em `src/` ou `telemetry.js` (usado pelo indicador de mudanças do `luci-base`, que já concede `uci.changes` em `luci-base.json:L20`).
- **Auditoria de engenharia:** `uci.get` é essencial; `uci.changes` é redundante com `luci-base`, mas inofensivo (somente leitura).
- **Confronto com upstream:** `luci-base.json:L20` (`openwrt-24.10`/`25.12`) já concede `"uci": [ "changes", "get" ]`.
- **Sugestão:** Manter `get`; `changes` é opcional.

### Ficha por permissão — Bloco `read.uci` (`L42`, 15 pacotes UCI)

#### 1.34 Pacotes `read.uci` efetivamente usados (9 pacotes: `dhcp`, `equipe_dashboard`, `equipe_devices`, `firewall`, `mwan3`, `network`, `qos_equipe`, `sqm`, `wireless`) (`L42`) — Nota: S
- **O que faz e papel arquitetural:** Autoriza `ubus call uci get` para os 9 pacotes UCI consultados pelo painel principal e telemetria.
- **Contrato / forma correta de chamar:** `callUciGet('<pkg>')` e `callTmUciGet('<pkg>')`.
- **Chamadores reais e ordem:**
  1. `dhcp`: `lifecycle.js:L283`
  2. `equipe_dashboard`: `lifecycle.js:L289`, `telemetry.js:L500`
  3. `equipe_devices`: `lifecycle.js:L275`
  4. `firewall`: `lifecycle.js:L284`
  5. `mwan3`: `lifecycle.js:L265`
  6. `network`: `lifecycle.js:L276`, `telemetry.js:L498`
  7. `qos_equipe`: `lifecycle.js:L272`
  8. `sqm`: `lifecycle.js:L271`, `telemetry.js:L501`
  9. `wireless`: `lifecycle.js:L273`, `telemetry.js:L499`
- **Auditoria de engenharia:** Todos os 9 têm chamadores reais e verificados; nota de higiene: `wireless` e `network` contêm chaves WPA/senhas PPPoE — necessário para a UI do ARK exibir/editar Wi-Fi e WAN, mas reforça que usuários somente-leitura desta ACL conseguem ler PSKs Wi-Fi e credenciais PPPoE.
- **Confronto com upstream:** Conforme `rpcd/uci.c:L325-L332`.

#### 1.35 Pacotes `read.uci` órfãos / sem chamador no frontend (6 pacotes: `attendedsysupgrade`, `equipe_perf`, `luci`, `starlink_telemetry`, `system`, `transmission`) (`L42`) — Nota: B
- **O que faz e papel arquitetural:** Concede leitura `ubus uci.get` sobre 6 pacotes UCI que nenhum JS do projeto consulta diretamente.
- **Contrato / forma correta de chamar:** `callUciGet('<pkg>')` (inexistente para estes 6 pacotes).
- **Chamadores reais e ordem:**
  1. `attendedsysupgrade`: **0 chamadores** `uci.get` no frontend.
  2. `equipe_perf`: **0 chamadores** `uci.get` no frontend (lido via `equipe-dashboard-control system-perf-status`).
  3. `luci`: **0 chamadores** `uci.get` em `src/`/`telemetry.js` (já concedido por `luci-base.json:L22`).
  4. `starlink_telemetry`: **0 chamadores** `uci.get` no frontend (lido via backend).
  5. `system`: **0 chamadores** `uci.get` em `src/`/`telemetry.js` (já concedido por `luci-base.json:L22`).
  6. `transmission`: **0 chamadores** `uci.get` no frontend (pode conter `rpc_password` em `/etc/config/transmission`!).
- **Auditoria de engenharia:** Causa raiz identificada em `tests/verify_feature_contracts.py:L213-L216`, que confunde pacotes UCI manipulados por scripts backend (`root`) com ACLs `rpcd` do frontend, induzindo inclusão excessiva na ACL. Expor `transmission` em `read.uci` permite a um usuário somente-leitura extrair credenciais RPC do Transmission sem que o painel precise disso.
- **Confronto com upstream:** `rpcd/uci.c:L325-L332` valida `uci` ACL apenas para RPC direto do cliente.
- **Sugestão (`L6A-P1-01`):** Remover os 6 pacotes órfãos de `read.uci` (e ajustar `verify_feature_contracts.py` para distinguir `uci` backend vs `uci` RPC).

### Ficha por permissão — Bloco `write.file` (`L45-L48`, 2 permissões)

#### 1.36 `write.file["/usr/sbin/equipe-dashboard-control"] = ["exec"]` (`L46`) — Nota: B
- **O que faz e papel arquitetural:** Autoriza a execução do dispatcher privilegiado do ARK Router para ações de configuração e consulta.
- **Contrato / forma correta de chamar:** `fs.exec('/usr/sbin/equipe-dashboard-control', [acao, ...args])` e `fs.exec_direct('/usr/sbin/equipe-dashboard-control', ['starlink-telemetry', wanName], ...)`.
- **Chamadores reais e ordem:** Todos os módulos `src/modules/*.js`, `src/core/helpers.js:L1389`, `telemetry.js` (262+ chamadas).
- **Auditoria de engenharia:** (1) Como fica exclusivamente em `write`, uma sessão com apenas `list read 'luci-app-equipe-dashboard'` não consegue executar chamadas somente-leitura vitais do dashboard (`system-hardware-info`, `lan-status`, `system-perf-status`, `device-fingerprints`, `device-stations`, `mwan-status-fast`, `doctor-log`, `starlink-telemetry`), quebrando a renderização em modo somente-leitura. (2) Por outro lado, para `starlink.js:L769` (`fs.exec_direct`), falta `"cgi-io": [ "exec" ]` em `read` (`L6A-P0-03`). (3) Em `write`, o executável único faz o próprio dispatch seguro por `case` (auditado no Lote 1/5), mas seria mais limpo separar ações RO em um wrapper dedicado (como já feito com `ark-theme-ro`).
- **Confronto com upstream:** `rpcd/file.c:L1034-L1090` e `cgi-io/main.c:L761-L826`.
- **Sugestão (`L6A-P0-03`, `L6A-P1-01`):** Adicionar `"cgi-io": [ "exec" ]` em `read` (para `exec_direct` em `starlink.js:L769`) e expor ações somente-leitura via wrapper RO ou padrões de argumentos em `read.file`:
```json
// Antes (root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L4-L43 — sem escopo cgi-io)
"read": {
	"file": { ... },
	"ubus": { ... },
	"uci": [ ... ]
}

// Depois (L6A-P0-03: habilita /cgi-bin/cgi-exec para fs.exec_direct em sessões não-root)
"read": {
	"cgi-io": [ "exec" ],
	"file": {
		"/usr/libexec/ark-dashboard-ro": [ "exec" ],
		...
	},
	"ubus": { ... },
	"uci": [ ... ]
}
```

#### 1.37 `write.file["/usr/libexec/nlbwmon-action"] = ["exec"]` (`L47`) — Nota: C
- **O que faz e papel arquitetural:** Autoriza execução de `/usr/libexec/nlbwmon-action` para obter tabela de consumo por dispositivo.
- **Contrato / forma correta de chamar:** `fs.exec('/usr/libexec/nlbwmon-action', ['download', '-g', 'family,mac,ip', '-o', '-rx_bytes,-tx_bytes'])`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L259` (único chamador no repositório).
- **Auditoria de engenharia:** Duplo defeito de menor privilégio e funcionalidade: (a) está no bloco `write` sem restrição de argumentos, liberando subcomandos destrutivos/de escrita (`commit`, `restore`, `backup`) que o ARK nunca usa; (b) por estar em `write` e não em `read`, sessões somente-leitura não carregam estatísticas de consumo por dispositivo.
- **Confronto com upstream:** `openwrt/luci` (`openwrt-24.10`, `applications/luci-app-nlbwmon/root/usr/share/rpcd/acl.d/luci-app-nlbwmon.json:L6-L10,L22-L24`) declara `"/usr/libexec/nlbwmon-action download *": [ "exec" ]` no bloco **`read`** e apenas `commit`/`restore` em `write`.
- **Sugestão (`L6A-P1-01`):** Mover para `read.file` com escopo estrito `"/usr/libexec/nlbwmon-action download *": [ "exec" ]` e remover de `write.file`.

### Ficha por permissão — Bloco `write.ubus` (`L49-L52`, 2 objetos / 6 métodos)

#### 1.38 `write.ubus["file"] = ["exec"]` (`L50`) — Nota: S (1 método)
- **O que faz e papel arquitetural:** Autoriza `ubus file.exec` para sessões com escrita (complementando `read.ubus.file`).
- **Contrato / forma correta de chamar:** `fs.exec(...)` -> `uhttpd` `/ubus` `file.exec`.
- **Chamadores reais e ordem:** Todos os chamadores de `fs.exec` em `src/`.
- **Auditoria de engenharia:** Correto; em `rpcd/session.c:L985-L987`, `write` já implica `read` (que tem `file.exec`), mas declarar explicitamente em `write` torna o bloco autossuficiente.
- **Confronto com upstream:** Conforme `uhttpd/ubus.c:L311-L326`.

#### 1.39 `write.ubus["uci"] = ["add", "apply", "commit", "delete", "set"]` (`L51`) — Nota: C (5 métodos: `uci.add`, `uci.apply`, `uci.commit`, `uci.delete`, `uci.set`)
- **O que faz e papel arquitetural:** Concede escrita completa via JSON-RPC `uci` diretamente do browser.
- **Contrato / forma correta de chamar:** Seria consumido por `'require uci'` (`uci.set`/`uci.add`/`uci.remove`/`uci.save`/`uci.apply`).
- **Chamadores reais e ordem:** **0 chamadores** em todo `src/` e `root/www/` (`rg -n "object:\s*'uci'|'require uci'"` retorna apenas `uci.get` em `src/core/rpc.js:L16` e `telemetry.js:L15`).
- **Auditoria de engenharia:** Violação grave de menor privilégio: somado a `write.uci` (`L53`), permite que um script/sessão escreva arbitrariamente via `/ubus` nos 15 pacotes UCI sem passar pela sanitização do `equipe-dashboard-control`.
- **Confronto com upstream:** `rpcd/uci.c:L335-L349` exige `write.uci` apenas quando o cliente chama métodos mutantes de `ubus uci`.
- **Sugestão (`L6A-P1-01`):** Remover `write.ubus.uci` (os 5 métodos) e `write.uci` (`L53`).

### Ficha por permissão — Bloco `write.uci` (`L53`, 15 pacotes UCI)

#### 1.40 `write.uci` (15 pacotes: `attendedsysupgrade`, `dhcp`, `equipe_dashboard`, `equipe_devices`, `equipe_perf`, `firewall`, `luci`, `mwan3`, `network`, `qos_equipe`, `sqm`, `starlink_telemetry`, `system`, `transmission`, `wireless`) (`L53`) — Nota: C
- **O que faz e papel arquitetural:** Autorizaria mutação direta via `ubus uci.{set,add,delete,commit,apply}` para todos os 15 arquivos `/etc/config/*`.
- **Contrato / forma correta de chamar:** Nenhum módulo do frontend invoca mutação UCI via `ubus`.
- **Chamadores reais e ordem:** **0 chamadores** para cada um dos 15 pacotes (`attendedsysupgrade`: 0, `dhcp`: 0, `equipe_dashboard`: 0, `equipe_devices`: 0, `equipe_perf`: 0, `firewall`: 0, `luci`: 0, `mwan3`: 0, `network`: 0, `qos_equipe`: 0, `sqm`: 0, `starlink_telemetry`: 0, `system`: 0, `transmission`: 0, `wireless`: 0).
- **Auditoria de engenharia:** **Superfície de ataque desnecessária e perigosa.** Dar escrita UCI direta em `firewall` (suporta `include` com `option path '/tmp/evil.sh'`), `dhcp` (suporta `option dhcpscript`), `system` e `transmission` permite execução arbitrária de código como `root` via `/ubus` burlando completamente as travas de validação de `equipe-dashboard-control`.
- **Confronto com upstream:** `openwrt/rpcd/master/uci.c:L335-L349` — nenhuma permissão `write.uci` é necessária quando mutações passam por backend `file.exec`.
- **Sugestão (`L6A-P1-01`):** Remover integralmente `"uci": [...]` do bloco `write` e `"uci"` de `write.ubus`, mover `nlbwmon-action download *` para `read.file`, e podar os 6 pacotes órfãos de `read.uci`, `iwinfo.phyname` e `ark-doctor.log`:
```json
// Antes (root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L10-L11,L33,L42-L54)
"read": {
	"file": {
		"/var/log/ark-doctor.log": [ "read" ],
		"/tmp/log/ark-doctor.log": [ "read" ],
		...
	},
	"ubus": {
		"iwinfo": [ "assoclist", "survey", "scan", "freqlist", "countrylist", "info", "txpowerlist", "phyname" ],
		...
	},
	"uci": [ "attendedsysupgrade", "dhcp", "equipe_dashboard", "equipe_devices", "equipe_perf", "firewall", "luci", "mwan3", "network", "qos_equipe", "sqm", "starlink_telemetry", "system", "transmission", "wireless" ]
},
"write": {
	"file": {
		"/usr/sbin/equipe-dashboard-control": [ "exec" ],
		"/usr/libexec/nlbwmon-action": [ "exec" ]
	},
	"ubus": {
		"file": [ "exec" ],
		"uci": [ "add", "apply", "commit", "delete", "set" ]
	},
	"uci": [ "attendedsysupgrade", "dhcp", "equipe_dashboard", "equipe_devices", "equipe_perf", "firewall", "luci", "mwan3", "network", "qos_equipe", "sqm", "starlink_telemetry", "system", "transmission", "wireless" ]
}

// Depois (menor privilégio: apenas permissões efetivamente usadas pelo frontend)
"read": {
	"cgi-io": [ "exec" ],
	"file": {
		"/usr/libexec/nlbwmon-action download *": [ "exec" ],
		...
	},
	"ubus": {
		"iwinfo": [ "assoclist", "survey", "scan", "freqlist", "countrylist", "info", "txpowerlist" ],
		...
	},
	"uci": [ "dhcp", "equipe_dashboard", "equipe_devices", "firewall", "mwan3", "network", "qos_equipe", "sqm", "wireless" ]
},
"write": {
	"file": {
		"/usr/sbin/equipe-dashboard-control": [ "exec" ]
	},
	"ubus": {
		"file": [ "exec" ]
	}
}
```

---

## 2. `root/usr/share/rpcd/acl.d/ark-theme.json`

Permissões encontradas: 2 | Permissões auditadas: 2/2 (mais avaliação do grupo `"luci-access"` e ausência de escopo `ubus`).

### 2.1 `read.file["/usr/libexec/ark-theme-ro"] = ["exec"]` (`L4-L8`) — Nota: B
- **O que faz e papel arquitetural:** Permite ao tema global `ark-theme.js` consultar telemetria somente-leitura em qualquer página do LuCI via wrapper `ark-theme-ro` (que restringe `$1` a `system-processes-telemetry|system-hardware-info|get-led-hardware-info`).
- **Contrato / forma correta de chamar:** `fs.exec('/usr/libexec/ark-theme-ro', ['system-processes-telemetry'|'system-hardware-info'|'get-led-hardware-info'])`.
- **Chamadores reais e ordem:** `root/www/luci-static/ark/ark-theme.js:L1861`, `L2266`, `L3432`, `L3457`.
- **Auditoria de engenharia:** O wrapper `root/usr/libexec/ark-theme-ro:L5-L15` isola corretamente as 3 ações RO contra escalação de privilégio. **Porém**, `ark-theme.json` **não declara `"ubus": { "file": [ "exec" ] }`**! Como `uhttpd` (`ubus.c:L311-L326`) valida `ubus/file/exec` antes de chamar `rpcd`, um usuário restrito com apenas `luci-base` + `luci-access` terá a chamada rejeitada com `Access denied` (só funciona como `root` ou se o usuário também possuir outro grupo que libere `ubus.file.exec`). Além disso, o nome de grupo `"luci-access"` não é um grupo padrão do LuCI upstream (não existe em `openwrt/luci` `openwrt-24.10`/`25.12`); funciona para `root` apenas pelo curinga `list read '*'` em `/etc/config/rpcd`.
- **Confronto com upstream:** `openwrt/uhttpd/master/ubus.c:L311-L326`; `openwrt/luci` `openwrt-24.10` `modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json` (que só concede `ubus.file: ["list"]` em `read`).
- **Sugestão (`L6A-P0-02`):** Adicionar `"ubus": { "file": [ "exec" ] }` no bloco `read` (e `write`) de `ark-theme.json` e usar nome descritivo próprio (ex.: `"luci-theme-ark"`) consistente com a convenção OpenWrt.

### 2.2 `write.file["/usr/sbin/equipe-dashboard-control"] = ["exec"]` (`L9-L13`) — Nota: D
- **O que faz e papel arquitetural:** Pretende autorizar o controle de LEDs RGB/presets na barra global do tema (`ark-theme.js`).
- **Contrato / forma correta de chamar:** `ark-theme.js` chama apenas `['set-led-rgb-color', color, effect, speed]` (`L3224`) e `['set-led-preset', presetName]` (`L3415`).
- **Chamadores reais e ordem:** `root/www/luci-static/ark/ark-theme.js:L3224`, `L3415`.
- **Auditoria de engenharia:** **Falha P0 de Privilégio Excessivo (`L6A-P0-02`)**: o bloco `read` foi corrigido (`P0-SEC-02`) com `ark-theme-ro`, mas o bloco `write` continuou expondo `/usr/sbin/equipe-dashboard-control` **sem nenhuma restrição de argumentos**. Qualquer usuário não-root que receba escrita no grupo de tema `"luci-access"` ("ARK Router Theme global controls") via `luci-app-acl` obtém execução irrestrita de **todas** as ações privilegiadas do roteador (reset de fábrica, firewall, senha, formatação de disco, instalação de pacotes, VPN). Além disso, omite `"ubus": { "file": [ "exec" ] }`.
- **Confronto com upstream:** `openwrt/rpcd/master/file.c:L1065-L1086` suporta explicitamente ACL por prefixo de argumentos (`"/usr/sbin/equipe-dashboard-control set-led-preset *": [ "exec" ]`), exatamente como feito em `luci-app-acl.json` (`"/usr/sbin/uhttpd -m *": ["exec"]`) e `luci-app-nlbwmon.json`. Melhor ainda é criar um wrapper dedicado `/usr/libexec/ark-theme-led` validando ação e formato dos parâmetros (cor hex/efeito/velocidade/preset).
- **Sugestão (`L6A-P0-02`):**
```json
// Antes (root/usr/share/rpcd/acl.d/ark-theme.json:L1-L15)
{
	"luci-access": {
		"description": "ARK Router Theme global controls",
		"read": { "file": { "/usr/libexec/ark-theme-ro": [ "exec" ] } },
		"write": { "file": { "/usr/sbin/equipe-dashboard-control": [ "exec" ] } }
	}
}

// Depois (escopo mínimo + ubus.file.exec completo)
{
	"luci-theme-ark": {
		"description": "ARK Router Theme global controls",
		"read": {
			"file": { "/usr/libexec/ark-theme-ro": [ "exec" ] },
			"ubus": { "file": [ "exec" ] }
		},
		"write": {
			"file": {
				"/usr/sbin/equipe-dashboard-control set-led-preset *": [ "exec" ],
				"/usr/sbin/equipe-dashboard-control set-led-rgb-color *": [ "exec" ]
			},
			"ubus": { "file": [ "exec" ] }
		}
	}
}
```
*(Idealmente substituir ainda os dois globs por wrapper dedicado `/usr/libexec/ark-theme-led` com validação estrita dos argumentos.)*

---

## 3. `root/usr/share/luci/menu.d/luci-app-equipe-dashboard.json`

Entradas encontradas: 2 | Entradas auditadas: 2/2.

### 3.1 Rota `"admin/equipe-dashboard"` (`L2-L12`) — Nota: S
- **O que faz e papel arquitetural:** Registra o painel principal ARK Router como primeira entrada do menu `admin` (`order: 0`), apontando para a view JS `equipe-dashboard/overview`.
- **Contrato / forma correta de chamar:** Carregado pelo dispatcher LuCI (`ucode/dispatcher.uc` em 24.10/25.12 e `dispatcher.lua` em 19.07–23.05). `depends.acl: ["luci-app-equipe-dashboard"]` exige pelo menos `read` no grupo ACL correspondente.
- **Chamadores reais e ordem:** Navegação principal do LuCI (`admin/` `firstchild` seleciona o nó com menor `order`, logo `order: 0` precede `admin/status` `order: 10`).
- **Auditoria de engenharia:** Esquema JSON válido e mínimo. Nota de integração: `dispatcher.uc:L311-L330,L431-L435` define `node.readonly = true` quando o usuário tem apenas `read` (sem `write`), mas a view SPA não verifica `L.hasViewPermission()` para desabilitar botões de escrita (e o próprio carregamento falha sem ações RO na ACL — ver `L6A-P1-01`).
- **Confronto com upstream:** Conforme `openwrt/luci` (`openwrt-24.10`, `modules/luci-base/ucode/dispatcher.uc:L311-L330,L431-L445`) e tutorial `https://openwrt.github.io/luci/jsapi/tutorials/modules/`.

### 3.2 Rota `"admin/status/ark-telemetry"` (`L13-L23`) — Nota: S
- **O que faz e papel arquitetural:** Registra a página "Realtime Telemetry" sob o menu `Status` (`order: 2`), carregando `view/equipe-dashboard/telemetry.js`.
- **Contrato / forma correta de chamar:** Requer ACL `luci-app-equipe-dashboard` e arquivo `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js`.
- **Chamadores reais e ordem:** Menu `Status -> Realtime Telemetry` e links internos do tema/painel.
- **Auditoria de engenharia:** Esquema JSON válido. `order: 2` empata com `admin/status/routes` (`luci-mod-status.json:L15`), resolvido deterministicamente por ordem lexicográfica da chave (`ark-telemetry` < `routes`), logo aparece logo após `Overview` (`order: 1`). Sem problemas.
- **Confronto com upstream:** Conforme `modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json:L13-L22` (`openwrt-24.10`).

---

## 4. `src/core/constants.js`

Funções encontradas: 0 | Blocos auditados: 1/1 (`FEATURE_META`, 23 chaves).
Comando: `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh src/core/constants.js` -> 0 funções.

### Bloco `FEATURE_META` (`src/core/constants.js:L1-L25`) — Nota: A
- **O que faz e papel arquitetural:** Catálogo estático de metadados (nome, descrição, `recommended`, `nativeDaemon`, `coreCapability`, `canToggle`, `canRemove`, `cautionNote`) para 23 recursos/módulos do roteador exibidos no gerenciador de módulos (`system.js`).
- **Contrato / forma correta de chamar:** Constante global no escopo do bundle `overview.js` (concatenado por `scripts/build_frontend_bundle.py:L22` após `i18n/loader.js`). Chaves (`L2-L24`, 23 entradas): `sqm`, `mwan3`, `nlbwmon`, `upnp`, `adblock`, `wireguard`, `zerotier`, `speedify`, `ksmbd`, `wol`, `usteer`, `irqbalance`, `zram`, `htop`, `hardware_tune`, `firewall_guard`, `autowan`, `history`, `clock_preserver`, `safe_shutdown`, `wifi`, `temperature`, `custom_qos`.
- **Chamadores reais e ordem:** `src/modules/system.js:L921,L955,L3098,L3240,L3241,L3307` e 5 usos adicionais em `system.js`.
- **Auditoria de engenharia:** Dados puramente estáticos, sem `innerHTML`, sem `alert`/`confirm`/`prompt`, sem efeitos colaterais. As strings em `L3`, `L5`, `L13`, `L22` usam hífen não-quebrável `\u2011` (`Multi‑WAN`, `NAT‑PMP`, `Wi‑Fi`), compensado em `translateText()` (`formatters.js:L23-L24`) pela normalização `.replace(/\u2011/g, '-')`. Observação menor: as chaves `sqm`, `mwan3`, ..., `custom_qos` não incluem `starlink_telemetry`, `netwatch` ou `transmission` caso passem a ser gerenciadas pelo mesmo catálogo (tratadas em fluxos dedicados).
- **Confronto com upstream:** `Object.freeze` opcional em constantes de catálogo conforme boas práticas ES6; compatível com LuCI JS Views (`https://openwrt.github.io/luci/jsapi/luci/view/`).
- **Sugestão:** Nenhuma alteração urgente; opcionalmente aplicar `Object.freeze(FEATURE_META)`.

---

## 5. `src/core/header.js`

Funções encontradas: 1 | Funções auditadas: 1/1 (`proto.attr`, mais 3 blocos lógicos top-level).
Comando: `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh src/core/header.js` -> 1 função (`L15`).

### Bloco 1: Diretivas `'use strict'` e `'require ...'` (`src/core/header.js:L1-L7`) — Nota: S
- **O que faz e papel arquitetural:** Declara modo estrito e as 6 dependências LuCI (`view`, `dom`, `rpc`, `poll`, `fs`, `ui`) no topo absoluto do bundle `overview.js`.
- **Contrato / forma correta de chamar:** Deve ser sempre o 1º arquivo em `CORE_FILES` (`scripts/build_frontend_bundle.py:L19`) para que o parser de diretivas de `luci.js` resolva todos os `'require ...'` antes de qualquer código executável.
- **Chamadores reais e ordem:** Injetado pelo bundler em `overview.js:L1-L7` e interpretado por `LuCI.require()` (`luci.js`).
- **Auditoria de engenharia:** Ordem correta (`'use strict'` seguido de `'require ...'`). Nenhum `'require uci'` (consistente com `rpc.js` usando `rpc.declare`).
- **Confronto com upstream:** Exatamente conforme `https://openwrt.github.io/luci/jsapi/tutorials/modules/` e `modules/luci-base/htdocs/luci-static/resources/luci.js` (`openwrt-24.10`).

### `proto.attr()` (`src/core/header.js:L15-L26`) — Nota: B
- **O que faz e papel arquitetural:** Monkey-patch em `Object.getPrototypeOf(dom).attr` (guardado por `proto._arkAttrPatched`) para impedir que atributos booleanos HTML (`disabled`, `checked`, `readonly`, `required`, `selected`, `multiple`, `autofocus`) com valor `false` sejam serializados como `disabled="false"` por `E()`/`dom.create()`.
- **Contrato / forma correta de chamar:** `dom.attr(node, keyOrMap, val)` — mesma assinatura de `LuCI.dom.attr`.
- **Chamadores reais e ordem:** Invocado indiretamente por toda chamada a `E(tag, attrs, children)` / `dom.create()` / `dom.attr()` no painel.
- **Auditoria de engenharia:** O patch resolve uma peculiaridade real do `luci.js:L1451` (onde `node.setAttribute('disabled', false)` cria `disabled="false"`, que desabilita o elemento em HTML!). **Porém há 2 defeitos moderados (`L6A-P2-03`):**
  1. Em `L18-L20`, muta o objeto `key` recebido do chamador **in-place** (`key[k] = null`). Se um chamador passar objeto reutilizado ou congelado (`Object.freeze`), em `'use strict'` (`L1`) lança `TypeError` ou corrompe o objeto original.
  2. Se chamado em elemento **já existente** (`dom.attr(btn, 'disabled', false)`), converter `false` -> `null` faz `luci.js:L1438` ignorar a chave (`continue`) em vez de chamar `node.removeAttribute('disabled')` (embora `dom.attr` nativo também só adicione atributos na criação).
- **Confronto com upstream:** Verificado em `openwrt/luci` (`openwrt-24.10`), `modules/luci-base/htdocs/luci-static/resources/luci.js:L1426-L1454` (`dom.attr`: pula `attr[key] == null` e chama `node.setAttribute(key, attr[key])` para booleanos).
- **Sugestão (`L6A-P2-03`):** Clonar `key` sob demanda (apenas quando houver algum booleano `false`) em vez de mutar o objeto de entrada:
```js
// Antes (src/core/header.js:L16-L21)
if (typeof key === 'object' && key !== null) {
	for (const k in key) {
		if (boolAttrs[k] && key[k] === false) {
			key[k] = null;
		}
	}
}
// Depois
if (typeof key === 'object' && key !== null) {
	let cloned = null;
	for (const k in key) {
		if (Object.prototype.hasOwnProperty.call(key, k) && boolAttrs[k] && key[k] === false) {
			if (!cloned) cloned = Object.assign({}, key);
			cloned[k] = null;
		}
	}
	if (cloned) key = cloned;
}
```

### Bloco 2: Versão global e limpeza de query params `_v`/`_ts` (`src/core/header.js:L30-L45`) — Nota: S
- **O que faz e papel arquitetural:** Exporta `ARK_BUILD_VERSION` (`'2.2.31'`) em `window` e remove parâmetros de cache-busting (`_v`, `_ts`) da URL via `history.replaceState`.
- **Contrato / forma correta de chamar:** Executa uma vez no carregamento do módulo; protegido por `try/catch` e `typeof window !== 'undefined'`.
- **Chamadores reais e ordem:** Consumido por `src/core/i18n/loader.js:L30` e `src/core/header.js:L65`.
- **Auditoria de engenharia:** Seguro; usa `URLSearchParams` sem reescrever origem nem introduzir open-redirect; preserva demais parâmetros e `location.hash`.
- **Confronto com upstream:** Versão bate 100% com `VERSION` e `Makefile` (`2.2.31`).

### Bloco 3: Injeção de `<meta name="viewport">` e `overview.css` (`src/core/header.js:L47-L82`) — Nota: A
- **O que faz e papel arquitetural:** Garante `<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">` e injeta `<link rel="stylesheet" href=".../overview.css?v=...">` se ausente.
- **Contrato / forma correta de chamar:** Executa no carregamento do módulo, com fallback caso `E()` não exista (ambientes de teste).
- **Chamadores reais e ordem:** Carregamento da view `equipe-dashboard/overview`.
- **Auditoria de engenharia:** Idempotente (`document.querySelector('link[href*="equipe-dashboard/overview.css"]')`), sem XSS (`_assetRev` vem de `window.ARK_ASSET_REV` ou constante `'2.2.31'`; `encodeURIComponent(_assetRev)` seria defensivo extra). Sem `innerHTML`.
- **Confronto com upstream:** Usa `L.resource(...)` conforme `https://openwrt.github.io/luci/jsapi/luci/view/`.
- **Sugestão:** Envolver `_assetRev` em `encodeURIComponent(String(_assetRev))` na linha 66.

---

## 6. `src/core/rpc.js`

Funções encontradas: 16 (geradas por `rpc.declare()`) | Funções auditadas: 16/16.
Comando: `rg -n 'rpc\.declare\(' src/core/rpc.js` -> 16 declarações (`L1-L16`).

Nota transversal sobre `rpc.declare`: conforme `openwrt/luci` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/rpc.js:L165-L299`) e `https://openwrt.github.io/luci/jsapi/luci/rpc/`, `expect: { '': {} }` força o retorno a ser um objeto plain (retornando `{}` em caso de erro numérico ubus em vez de um inteiro). As 3 primeiras declarações (`callSystemBoard`, `callSystemInfo`, `callInterfaceDump`) omitem `expect`, o que significa que em falha ubus podem resolver para um número de código de erro ubus (ex.: `6` = `PERMISSION_DENIED`) em vez de `{}` — mitigado nos chamadores via `safe(..., {})` (`lifecycle.js:L203,L269`), embora `expect: { '': {} }` seja mais seguro contra retornos numéricos (visto que `safe()` não rejeita resoluções numéricas!).

### `callSystemBoard()` (`src/core/rpc.js:L1`) — Nota: A
- **O que faz e papel arquitetural:** Declara chamada ubus `system.board` (modelo, kernel, release).
- **Contrato / forma correta de chamar:** `callSystemBoard()` -> `Promise<object|number>`. ACL: `read.ubus.system: ["board"]` (`luci-app-equipe-dashboard.json:L39` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L203`.
- **Auditoria de engenharia:** Sem `expect: { '': {} }`; se `system.board` retornar erro ubus (ex.: `6`), resolve com número em vez de `{}`.
- **Confronto com upstream:** `rpc.js:L220-L240` (`openwrt-24.10`): sem `expect`, o valor bruto (incluindo código numérico ubus) é retornado.
- **Sugestão:** Adicionar `expect: { '': {} }`.

### `callSystemInfo()` (`src/core/rpc.js:L2`) — Nota: A
- **O que faz e papel arquitetural:** Declara chamada ubus `system.info` (uptime, memória, load).
- **Contrato / forma correta de chamar:** `callSystemInfo()` -> `Promise<object|number>`. ACL: `read.ubus.system: ["info"]` (`L39` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L269`.
- **Auditoria de engenharia:** Mesma ausência de `expect: { '': {} }` de `callSystemBoard`.
- **Confronto com upstream:** `rpc.js:L220-L240` (`openwrt-24.10`).
- **Sugestão:** Adicionar `expect: { '': {} }`.

### `callInterfaceDump()` (`src/core/rpc.js:L3`) — Nota: A
- **O que faz e papel arquitetural:** Declara chamada ubus `network.interface.dump` (todas as interfaces L3 do `netifd`).
- **Contrato / forma correta de chamar:** `callInterfaceDump()` -> `Promise<{interface: Array}|number>`. ACL: `read.ubus["network.interface"]: ["dump"]` (`L37` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L269`.
- **Auditoria de engenharia:** Sem `expect: { '': { interface: [] } }`; `iface()` em `helpers.js:L1-L7` é defensivo contra não-objetos, evitando crash.
- **Confronto com upstream:** `rpc.js:L220-L240` (`openwrt-24.10`).
- **Sugestão:** Adicionar `expect: { '': { interface: [] } }`.

### `callDeviceStatus()` (`src/core/rpc.js:L4`) — Nota: S
- **O que faz e papel arquitetural:** Declara `network.device.status` parametrizado por `name`.
- **Contrato / forma correta de chamar:** `callDeviceStatus(name)` -> `Promise<object>`. ACL: `read.ubus["network.device"]: ["status"]` (`L36` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L323,L324,L326,L333,L334,L364`.
- **Auditoria de engenharia:** Usa `params: ['name']` e `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `rpc.js:L170-L240`.

### `callWirelessStatus()` (`src/core/rpc.js:L5`) — Nota: S
- **O que faz e papel arquitetural:** Declara `network.wireless.status` (estado dos rádios/VIFs `netifd`).
- **Contrato / forma correta de chamar:** `callWirelessStatus()` -> `Promise<object>`. ACL: `read.ubus["network.wireless"]: ["status"]` (`L38` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L282`, `src/modules/wifi.js:L1640,L1646`.
- **Auditoria de engenharia:** Usa `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `rpc.js:L170-L240`.

### `callMwanStatus()` (`src/core/rpc.js:L6`) — Nota: S
- **O que faz e papel arquitetural:** Declara `mwan3.status` (fallback Multi-WAN).
- **Contrato / forma correta de chamar:** `callMwanStatus()` -> `Promise<object>`. ACL: `read.ubus.mwan3: ["status"]` (`L35` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L254`.
- **Auditoria de engenharia:** Usa `expect: { '': {} }`; seguro mesmo se `mwan3` não estiver instalado (retorna `{}`).
- **Confronto com upstream:** Conforme `rpc.js:L170-L240`.

### `callDHCPLeases()` (`src/core/rpc.js:L7`) — Nota: S
- **O que faz e papel arquitetural:** Declara `luci-rpc.getDHCPLeases`.
- **Contrato / forma correta de chamar:** `callDHCPLeases()` -> `Promise<object>`. ACL: `read.ubus["luci-rpc"]: ["getDHCPLeases"]` (`L34` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L270`.
- **Auditoria de engenharia:** Usa `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `libs/rpcd-mod-luci/src/luci.c` (`openwrt-24.10`).

### `callHostHints()` (`src/core/rpc.js:L8`) — Nota: S
- **O que faz e papel arquitetural:** Declara `luci-rpc.getHostHints`.
- **Contrato / forma correta de chamar:** `callHostHints()` -> `Promise<object>`. ACL: `read.ubus["luci-rpc"]: ["getHostHints"]` (`L34` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L286`.
- **Auditoria de engenharia:** Usa `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `libs/rpcd-mod-luci/src/luci.c` (`openwrt-24.10`).

### `callAssocList()` (`src/core/rpc.js:L9`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.assoclist` parametrizado por `device`.
- **Contrato / forma correta de chamar:** `callAssocList(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["assoclist"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L353,L358`.
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c`.

### `callSurvey()` (`src/core/rpc.js:L10`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.survey` parametrizado por `device`.
- **Contrato / forma correta de chamar:** `callSurvey(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["survey"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L362,L363`.
- **Auditoria de engenharia:** Declaração correta (o bug de parsing do campo `in_use` está em `surveyInfo()` de `helpers.js:L1217`, não na declaração RPC).
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c:L605-L646`.

### `callScan()` (`src/core/rpc.js:L11`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.scan` parametrizado por `device` (varredura de redes vizinhas).
- **Contrato / forma correta de chamar:** `callScan(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["scan"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1333,L1334,L3023,L3024`.
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c`.

### `callFreqList()` (`src/core/rpc.js:L12`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.freqlist` parametrizado por `device`.
- **Contrato / forma correta de chamar:** `callFreqList(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["freqlist"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1335,L1336`.
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c:L649`.

### `callCountryList()` (`src/core/rpc.js:L13`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.countrylist` parametrizado por `device`.
- **Contrato / forma correta de chamar:** `callCountryList(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["countrylist"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1925`.
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c`.

### `callTxPowerList()` (`src/core/rpc.js:L14`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.txpowerlist` parametrizado por `device`.
- **Contrato / forma correta de chamar:** `callTxPowerList(device)` -> `Promise<{results?: Array}>`. ACL: `read.ubus.iwinfo: ["txpowerlist"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1689,L1690,L1693`.
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c`.

### `callIwInfo()` (`src/core/rpc.js:L15`) — Nota: S
- **O que faz e papel arquitetural:** Declara `iwinfo.info` parametrizado por `device` (canal real, frequência, `htmode`, `center_chan1/2`, BSSID).
- **Contrato / forma correta de chamar:** `callIwInfo(device)` -> `Promise<object>`. ACL: `read.ubus.iwinfo: ["info"]` (`L33` — presente).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L346,L365`, `src/modules/wifi.js:L1640,L1651-L1653` (+2 ocorrências).
- **Auditoria de engenharia:** `params: ['device']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/iwinfo.c:L330-L360`.

### `callUciGet()` (`src/core/rpc.js:L16`) — Nota: S
- **O que faz e papel arquitetural:** Declara `uci.get` parametrizado por `config` (leitura completa de um pacote UCI).
- **Contrato / forma correta de chamar:** `callUciGet(config)` -> `Promise<{values?: object}>`. ACL: `read.ubus.uci: ["get"]` (`L40`) + pacote listado em `read.uci` (`L42` — todos os 9 pacotes consultados estão listados).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L265,L271,L272,L273,L275,L276,L283,L284,L289`.
- **Auditoria de engenharia:** `params: ['config']`, `expect: { '': {} }`; correto.
- **Confronto com upstream:** Conforme `openwrt/rpcd/master/uci.c` e `rpc.js`.

---

## 7. `src/core/notifications.js`

Funções encontradas: 3 (2 via `count_js.sh` + 1 função nomeada inline `remove` em `L11`) | Funções auditadas: 3/3.

### `installDashboardNotifications()` (`src/core/notifications.js:L1-L18`) — Nota: A
- **O que faz e papel arquitetural:** Substitui `ui.addNotification` pelo sistema de toasts flutuantes do ARK Router, executada automaticamente na linha 19 durante o bootstrap do módulo.
- **Contrato / forma correta de chamar:** `installDashboardNotifications()` (idempotente via `ui._arkNotificationOriginal`). Requer `ui`, `E`, `translateText` e `translateTree` no escopo do bundle.
- **Chamadores reais e ordem:** `src/core/notifications.js:L19` (auto-invocação).
- **Auditoria de engenharia:** Guard de idempotência correto (`if (ui._arkNotificationOriginal) return`). Não restaura `ui.addNotification` no unload (no LuCI a troca de view recarrega a página inteira, portanto não vaza entre páginas).
- **Confronto com upstream:** Sobrescreve método de `LuCI.ui` (`https://openwrt.github.io/luci/jsapi/luci/ui/`).

### `ui.addNotification()` (override) (`src/core/notifications.js:L4-L17`) — Nota: C
- **O que faz e papel arquitetural:** Cria e exibe um toast no container `#ex-toast-stack` com botão de fechar, pausa ao passar o mouse e auto-remoção após 7 s.
- **Contrato / forma correta de chamar:** `ui.addNotification(title, content, severity)` -> `HTMLElement`.
- **Chamadores reais e ordem:** 425 referências em `src/core/formatters.js` e todos os `src/modules/*.js`, além de chamadas internas do próprio LuCI (`luci.js:L2316`, `ui.js:L4164`).
- **Auditoria de engenharia:**
  - **Segurança (XSS):** Seguro — usa `E()` e `document.createTextNode(String(content || ''))`, sem `innerHTML`.
  - **Incompatibilidade de contrato upstream (`L6A-P1-10`):** Em `L9`, `if (content instanceof Node) body.appendChild(content); else body.appendChild(document.createTextNode(String(content || '')));` **não trata `Array` de nós DOM** (nem `DocumentFragment` se não for `Node` — `DocumentFragment` é `Node`, mas `Array` não é!). Qualquer chamador seguindo a API oficial do LuCI (ex.: `ui.addNotification(title, [ E('p', ...), E('button', ...) ], 'danger', 'extra-class')`, como faz `nftables.js:L680` ou `ui.addTimeLimitedNotification`) renderiza `"[object HTMLParagraphElement],[object HTMLButtonElement]"` no texto do toast e perde classes adicionais após o 3º parâmetro!
  - **Severidade/a11y:** Em `L7`, `role` só vira `'alert'` para `'danger'` (não para `'error'`), e concatena `severity` direto em `class` sem split de múltiplos tokens/rest args.
- **Confronto com upstream:** Verificado em `openwrt/luci` (`openwrt-24.10`), `modules/luci-base/htdocs/luci-static/resources/ui.js:L4091-L4125`: assinatura oficial é `addNotification(title, children, ...classes)` e usa `dom.append(msg.firstElementChild, children)` + `msg.classList.add(...classes)`.
- **Sugestão (`L6A-P1-10`):**
```js
// Antes (src/core/notifications.js:L4,L7-L9)
ui.addNotification=function(title,content,severity){
  ...
  const body=E('div',{class:'ex-toast-body'},[]), toast=E('div',{class:'ex-toast '+(severity||'info'),role:severity==='danger'?'alert':'status'}), ...
  if(content instanceof Node)body.appendChild(content);else body.appendChild(document.createTextNode(String(content||'')));

// Depois (suporta Array/Node/DocumentFragment sem introduzir innerHTML XSS via dom.append em strings cruas — ver luci.js:L1331)
ui.addNotification=function(title,content){
  const classes=Array.prototype.slice.call(arguments,2).filter(Boolean);
  const sev=classes[0]||'info';
  ...
  const toast=E('div',{class:'ex-toast '+(classes.length?classes.join(' '):'info'),role:(sev==='danger'||sev==='error')?'alert':'status'});
  if(Array.isArray(content))content.forEach(function(c){if(c instanceof Node)body.appendChild(c);else if(c!=null)body.appendChild(document.createTextNode(String(c)));});
  else if(content instanceof Node)body.appendChild(content);
  else body.appendChild(document.createTextNode(String(content||'')));
```

### `remove()` (closure interna em `ui.addNotification`) (`src/core/notifications.js:L11`) — Nota: S
- **O que faz e papel arquitetural:** Fecha um toast individual com guarda `removed`, limpa `timer`, anima `is-leaving` e remove o nó (e `#ex-toast-stack` quando vazio) após 180 ms.
- **Contrato / forma correta de chamar:** Invocada por `close` click (`L12`), clique no corpo do toast fora de controles interativos (`L13`), timeout de 7 s (`L16`) ou 3,5 s após `mouseleave` (`L15`).
- **Chamadores reais e ordem:** `src/core/notifications.js:L12,L13,L15,L16`.
- **Auditoria de engenharia:** Guarda `if (removed) return;` evita duplo disparo e race entre clique e timer; `clearTimeout(timer)` evita callback pendente; remoção do nó libera seus listeners DOM (sem vazamento).
- **Confronto com upstream:** Substitui adequadamente `fadeOutNotification` de `ui.js:L4166-L4175` (`openwrt-24.10`).

---

## 8. `src/core/i18n/loader.js`

Funções encontradas: 5 | Funções auditadas: 5/5.
Comando: `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh src/core/i18n/loader.js` -> 5 funções (`L10`, `L32`, `L38`, `L46`, `L53`).

### `loadDashboardLanguage()` (`src/core/i18n/loader.js:L10-L44`) — Nota: B
- **O que faz e papel arquitetural:** Define `dashboardLanguage` (`pt-br`/`en`/`es`) e carrega sob demanda o dicionário estático `i18n.<lang>.js` via injeção de `<script>` no `<head>`, aplicando `translateTree(document.body)`.
- **Contrato / forma correta de chamar:** `loadDashboardLanguage(lang)` -> `Promise<void>`. Lê `window.ARK_I18N_EN`/`ARK_I18N_ES`, `window.ARK_ASSET_REV`, `ARK_BUILD_VERSION`, `L.resource()`.
- **Chamadores reais e ordem:** `src/modules/render.js:L6`, `src/modules/lifecycle.js:L50,L51,L69,L70,L78`, `src/core/i18n/loader.js:L51,L56`.
- **Auditoria de engenharia (`L6A-P2-04`, `L6A-P1-03`):**
  1. **Objetos `EN`/`ES` com protótipo (`L7-L8`):** `const EN = ... || {};` herda `Object.prototype` (usado sem `hasOwnProperty` em `formatters.js:L27-L31,L63-L67` -> `L6A-P1-03`).
  2. **Sem deduplicação de carregamento em voo:** duas chamadas concorrentes para `'en'` antes do 1º `onload` injetam duas tags `<script>` baixando e parseando ~400 KB duas vezes.
  3. **Retorno para `pt-br` incompleto (`L14`):** `if (lang === 'pt-br') return Promise.resolve();` não reverte nós já traduzidos para EN/ES no DOM (exigindo reload completo para voltar ao português).
  4. **Guarda inconsistente de `window` (`L13` vs `L15,L20,L30`):** `L13` checa `typeof window !== 'undefined'`, mas `L15`/`L20`/`L30` acessam `window.*` diretamente (quebrando em ambiente Node/SSR sem `window` quando `lang !== 'pt-br'`).
  5. **Segurança:** `targetLang` é restrito a ternário `'es' : 'en'` (`L25`), eliminando path traversal/injection no `s.src`.
- **Confronto com upstream:** Diferente do mecanismo nativo LuCI `po2lmo` + `_()` (`https://openwrt.github.io/luci/jsapi/tutorials/i18n/`), o ARK mantém um tradutor DOM paralelo; a restrição explícita de `targetLang` é segura contra XSS por URL.
- **Sugestão (`L6A-P2-04`):** Cachear promise em voo por `targetLang`, usar `Object.create(null)` em `EN`/`ES` e guardar acessos a `window`/`L`.

### `s.onload()` (em `loadDashboardLanguage`) (`src/core/i18n/loader.js:L32-L37`) — Nota: A
- **O que faz e papel arquitetural:** Mescla `window.ARK_I18N_EN` ou `window.ARK_I18N_ES` no dicionário local (`EN`/`ES`), retraduz `document.body` e resolve a promise.
- **Contrato / forma correta de chamar:** Callback DOM do elemento `<script>` criado em `L28`.
- **Chamadores reais e ordem:** Browser após carga de `i18n.en.js` ou `i18n.es.js`.
- **Auditoria de engenharia:** Se `dashboardLanguage` tiver mudado para `pt-br` enquanto o script carregava, `translateTree` checa `dashboardLanguage === 'pt-br'` e não traduz incorretamente (bom). Porém se mudou de `en` para `es`, `translateTree` roda com `ES` ainda vazio. `Object.assign(EN, window.ARK_I18N_EN)` copia todas as chaves (~400 KB) mantendo a referência `EN` com `Object.prototype`.
- **Confronto com upstream:** Semântica padrão HTML `HTMLScriptElement.onload`.
- **Sugestão:** Remover a tag `<script>` após `onload`/`onerror` apenas se não prejudicar depuração, ou marcar `s.dataset.arkI18n = targetLang` para evitar duplicatas.

### `s.onerror()` (em `loadDashboardLanguage`) (`src/core/i18n/loader.js:L38-L41`) — Nota: S
- **O que faz e papel arquitetural:** Loga aviso no console e resolve a promise sem travar o boot da SPA caso o arquivo `i18n.<lang>.js` falhe.
- **Contrato / forma correta de chamar:** Callback DOM de erro de rede/404 do `<script>`.
- **Chamadores reais e ordem:** Browser em erro de carga do script de idioma.
- **Auditoria de engenharia:** Falha graciosa (não rejeita a cadeia de `load()` do LuCI); apenas emite `console.warn` sem dados sensíveis.
- **Confronto com upstream:** Adequado ao ciclo `load()` de `LuCI.view` (`https://openwrt.github.io/luci/jsapi/luci/view/`).

### `_t()` (`src/core/i18n/loader.js:L46-L48`) — Nota: S
- **O que faz e papel arquitetural:** Atalho enxuto que delega tradução de texto para `translateText(text)` (exposto também em `window._t`).
- **Contrato / forma correta de chamar:** `_t(text)` -> `string`. Depende de `translateText` definida em `src/core/formatters.js:L9` (hoisted no mesmo escopo do bundle).
- **Chamadores reais e ordem:** 736 ocorrências em `src/core/helpers.js` e todos os `src/modules/*.js`.
- **Auditoria de engenharia:** Delegação pura, sem efeitos colaterais.
- **Confronto com upstream:** Complementa `_()` do LuCI (`https://openwrt.github.io/luci/jsapi/tutorials/i18n/`).

### `window.setClientLanguage()` (`src/core/i18n/loader.js:L53-L57`) — Nota: B
- **O que faz e papel arquitetural:** Expõe API global para alterar o idioma no cliente e invocar `loadDashboardLanguage()`.
- **Contrato / forma correta de chamar:** `window.setClientLanguage(lang)` -> `Promise<void>`.
- **Chamadores reais e ordem:** **0 chamadores** em `src/`, `root/` ou `tests/` (função morta / API pública externa não consumida).
- **Auditoria de engenharia (`L6A-P2-04`):** Além de não ter chamadores internos, se invocada com `'en'`/`'es'` sem chamar `enableTranslation()`, não ativa o `MutationObserver`; se invocada com `'pt-br'` depois de `'en'`, não reverte textos já traduzidos no DOM.
- **Confronto com upstream:** API proprietária do ARK Router.
- **Sugestão (`L6A-P2-04`):** Remover se não for contrato externo, ou integrar chamada a `enableTranslation()` (e desconexão do observer ao selecionar `'pt-br'`).

---

## 9. `src/core/formatters.js`

Funções encontradas: 34 | Funções auditadas: 34/34.
Comando: `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh src/core/formatters.js` -> 34 funções.

### `arkEscapeHtml()` (`src/core/formatters.js:L1-L8`) — Nota: S
- **O que faz e papel arquitetural:** Escapa os 5 caracteres críticos de HTML (`&`, `<`, `>`, `"`, `'`) para neutralizar XSS em montagens pontuais de HTML.
- **Contrato / forma correta de chamar:** `arkEscapeHtml(val)` -> `string` (trata `null`/`undefined` como `''`).
- **Chamadores reais e ordem:** `src/modules/starlink.js:L773` (10 chamadas na linha para escapar telemetria antes de `box.innerHTML`).
- **Auditoria de engenharia:** Cobre todas as entidades HTML obrigatórias (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#39;`), aplicando `&` primeiro (sem double-escape). Seguro para conteúdo de texto e atributos com aspas simples ou duplas; não serve para contextos JS/CSS/URL (uso correto nos chamadores).
- **Confronto com upstream:** Equivalente ao `xml.pcdata` do LuCI e superior a interpolação crua; preferir ainda `E()`/`textContent` (`https://openwrt.github.io/luci/jsapi/luci/dom/`).

### `translateText()` (`src/core/formatters.js:L9-L99`) — Nota: C
- **O que faz e papel arquitetural:** Traduz strings PT-BR para EN ou ES consultando `EN`/`ES` (com preservação de espaços e prefixos emoji/ícone e normalização de `\u2011`) e aplicando ~40 substituições por regex para frases dinâmicas.
- **Contrato / forma correta de chamar:** `translateText(value)` -> `string`. Depende dos globais `dashboardLanguage`, `EN`, `ES` (`src/core/i18n/loader.js:L1-L8`). Exportada em `window.translateText` (`L623`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L103,L107,L111,L115,L123,L139,L151`, `src/core/i18n/loader.js:L47` (`_t`), `src/core/notifications.js:L7` (23 referências diretas + 736 via `_t`).
- **Auditoria de engenharia (`L6A-P1-03`):**
  1. **Lookup de protótipo em `EN`/`ES` (`L27-L31`, `L63-L67`):** `if (EN[s]) return EN[s];` (e `EN[trimmed]`, `ES[s]`, `ES[trimmed]`) não usa `Object.prototype.hasOwnProperty.call` nem `Object.create(null)`. Se um texto (por exemplo, hostname DHCP de cliente como `constructor`, `toString`, `valueOf`, `hasOwnProperty`) for traduzido com `dashboardLanguage` em `'en'` ou `'es'`, `EN[trimmed]` retorna a função nativa de `Object.prototype` e a concatenação `lead + EN[trimmed] + trail` substitui o texto no DOM por `"function toString() { [native code] }"`!
  2. **Assimetria EN->ES (`L52` vs `L88`):** `en` normaliza `Encendido hace ` -> `Up for ` (`L52`), mas `es` (`L88`) só trata `Ligado há ` -> `Encendido hace `, deixando `Up for ` sem traduzir ao trocar `en` -> `es` sem reload.
  3. **Custo em runtime:** quando não há acerto exato em `EN`/`ES`, executa ~40 `.replace()` com regex a cada chamada (inclusive para strings puramente numéricas, IPs, MACs e nomes de dispositivos disparados pelo `MutationObserver`).
- **Confronto com upstream:** Diverge do LuCI i18n nativo (`_()` via `L.tr`, `https://openwrt.github.io/luci/jsapi/tutorials/i18n/`), que usa lookup direto em catálogo sem percorrer o DOM inteiro com regexes.
- **Sugestão (`L6A-P1-03`):** Usar `Object.prototype.hasOwnProperty.call(EN, key)` (ou inicializar `EN`/`ES` com `Object.create(null)`) e adicionar fast-path para strings puramente numéricas/MAC/IP antes das regexes:
```js
// Antes (src/core/formatters.js:L27-L31)
if (EN[s]) return EN[s];
if (EN[trimmed]) return lead + EN[trimmed] + trail;
// Depois
const hasOwn = Object.prototype.hasOwnProperty;
if (hasOwn.call(EN, s)) return EN[s];
if (hasOwn.call(EN, trimmed)) return lead + EN[trimmed] + trail;
```

### `translateAttributes()` (`src/core/formatters.js:L100-L118`) — Nota: B
- **O que faz e papel arquitetural:** Traduz atributos acessíveis/visíveis (`title`, `placeholder`, `aria-label`) e `value` de `<input type="button|submit|reset">` de um elemento DOM.
- **Contrato / forma correta de chamar:** `translateAttributes(el)` (espera `Node.ELEMENT_NODE`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L129,L132` (somente chamada por `translateTree`).
- **Auditoria de engenharia:** Sem XSS (`setAttribute` / `.value`). **Defeito de alcance (`L6A-P1-03`):** a ramificação `L114-L117` (`el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type)`) quase nunca é atingida em descendentes porque `translateTree()` (`L131`) consulta apenas `root.querySelectorAll('[title],[placeholder],[aria-label]')` — omitindo `input[type="button"],input[type="submit"],input[type="reset"]`!
- **Confronto com upstream:** Semântica padrão DOM `Element.hasAttribute`/`setAttribute`.
- **Sugestão (`L6A-P1-03`):** Incluir `input[type="button"],input[type="submit"],input[type="reset"]` no seletor de `translateTree:L131`.

### `translateTree()` (`src/core/formatters.js:L119-L142`) — Nota: B
- **O que faz e papel arquitetural:** Percorre uma subárvore DOM via `TreeWalker(NodeFilter.SHOW_TEXT)` e `querySelectorAll`, traduzindo nós de texto e atributos fora de `pt-br`.
- **Contrato / forma correta de chamar:** `translateTree(root)` (`Node`). Exportada em `window.translateTree` (`L624`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L145,L149`, `src/core/notifications.js:L10`, `src/core/i18n/loader.js:L17,L22,L35`, `src/modules/system.js:L138,L459` (+6 ocorrências).
- **Auditoria de engenharia (`L6A-P1-03`):**
  1. `L122` e `L138` excluem apenas `SCRIPT|STYLE|CODE`, **não** excluem `PRE`, `TEXTAREA`, `NOSCRIPT`, `KBD` ou nós marcados com `data-no-translate` — logo logs em `<pre>` (ex.: `/var/log/ark-doctor.log`), configs WireGuard ou hostnames de clientes em tabelas acabam submetidos às regexes de `translateText()`.
  2. `L131` omite `input[type="button"],input[type="submit"],input[type="reset"]` (deixando `L114-L117` inoperante para filhos).
  3. Seguro contra XSS (modifica apenas `nodeValue` de `TEXT_NODE` e atributos de texto).
- **Confronto com upstream:** API padrão DOM `document.createTreeWalker`.
- **Sugestão (`L6A-P1-03`):** Expandir exclusão para `/^(SCRIPT|STYLE|CODE|PRE|TEXTAREA|NOSCRIPT)$/` (e checar `n.parentElement?.closest('[data-no-translate]')`) e corrigir o seletor em `L131`.

### `enableTranslation()` (`src/core/formatters.js:L143-L157`) — Nota: B
- **O que faz e papel arquitetural:** Executa a tradução inicial do `document.body` e instala um `MutationObserver` global (`translationObserver`) para traduzir dinamicamente nós inseridos e mutações `characterData`.
- **Contrato / forma correta de chamar:** `enableTranslation()` (idempotente via `if (translationObserver) return`). Exportada em `window.enableTranslation` (`L625`).
- **Chamadores reais e ordem:** `src/modules/render.js:L6`.
- **Auditoria de engenharia (`L6A-P1-03`):**
  1. **Vazamento de `MutationObserver` ao voltar para `pt-br`:** `translationObserver.disconnect()` nunca é chamado em lugar nenhum do repositório; uma vez ativado, o observer continua disparando em toda mutação do `document.body` (inclusive atualizações de polling a cada poucos segundos).
  2. **Falta de guarda `SCRIPT|STYLE|CODE|PRE` em `characterData` (`L150-L153`):** ao contrário de `translateTree:L122`, a mutação `characterData` chama `translateText(r.target.nodeValue)` diretamente sem checar o `parentNode`, podendo corromper conteúdo de `<style>`, `<script>`, `<code>` ou `<pre>` atualizado dinamicamente.
  3. Reentrância controlada porque só escreve `nodeValue` quando `v !== r.target.nodeValue` (evita loop infinito se `translateText` for idempotente).
- **Confronto com upstream:** Especificação DOM `MutationObserver` (`https://developer.mozilla.org/en-US/docs/Web/API/MutationObserver`).
- **Sugestão (`L6A-P1-03`):** Verificar `r.target.parentNode` contra `SCRIPT|STYLE|CODE|PRE|TEXTAREA` em `L150-L153` e desconectar `translationObserver` se `dashboardLanguage === 'pt-br'`.

### `safe()` (`src/core/formatters.js:L159-L174`) — Nota: A
- **O que faz e papel arquitetural:** Envolve qualquer Promise (especialmente chamadas RPC/exec) com timeout (padrão 12 s) e fallback via `L.resolveDefault()`, impedindo travamento da interface quando uma chamada demora ou falha.
- **Contrato / forma correta de chamar:** `safe(promise, fallback, timeoutMs)` -> `Promise<any>`. Requer `L.resolveDefault` (`luci.js`).
- **Chamadores reais e ordem:** 74 chamadas em `src/modules/lifecycle.js`, `wifi.js`, `adblock.js`, `system.js`, `network.js`, `doctor_perf.js`, `devices.js`.
- **Auditoria de engenharia:** Limpa `timer` corretamente em `.finally()` (`L169-L171`, sem vazamento de timers) e trata valores não-thenable (`L160`). Observação menor: `var timeout = timeoutMs || 12000;` ignora `timeoutMs === 0` (não problemático na prática) e não cancela o XHR subjacente ao expirar o timeout (apenas desbloqueia a UI).
- **Confronto com upstream:** Usa `L.resolveDefault` conforme `modules/luci-base/htdocs/luci-static/resources/luci.js`.
- **Sugestão:** Nenhuma correção crítica; manter.

### `getDeviceIcon()` (`src/core/formatters.js:L176-L186`) — Nota: A
- **O que faz e papel arquitetural:** Mapeia heuristicamente o nome/hostname de um dispositivo para um emoji de categoria (`🎮`, `📺`, `💻`, `📱`, `🔊`, `📹`, `💡`, `🖥️`).
- **Contrato / forma correta de chamar:** `getDeviceIcon(name)` -> `string` (emoji).
- **Chamadores reais e ordem:** `src/modules/system.js:L2020,L2246`.
- **Auditoria de engenharia:** Função pura e segura (sem XSS). Heurística por substring (`indexOf`) gera falsos positivos previsíveis (`smart` casa `SmartPhone` como `📺`; `pc` casa `ipc`/`tp-link-ipc` como `💻`). Também contraria a diretriz de design anti-slop (uso de emoji em vez de ícone SVG), embora restrita a 2 locais.
- **Confronto com upstream:** Utilitário de domínio ARK Router.
- **Sugestão:** Refinar ordem/fronteiras de palavras (`\bpc\b`, testar `phone` antes de `smart`) ou substituir por ícones SVG inline.

### `formatRate()` (`src/core/formatters.js:L188-L194`) — Nota: S
- **O que faz e papel arquitetural:** Formata taxa em bits por segundo (base decimal 1000) para `bps`, `Kbps`, `Mbps` ou `Gbps`.
- **Contrato / forma correta de chamar:** `formatRate(bits)` -> `string`.
- **Chamadores reais e ordem:** 11 chamadas em `src/modules/devices.js:L737,L739,L862,L863`, `src/modules/speedtest.js:L440,L441` (+5).
- **Auditoria de engenharia:** Base 1000 correta para taxas de rede (telecom/IEEE); coerção `Number(bits) || 0` trata `null`/`NaN`. (Valores negativos cairiam em `bps`; taxas de rede são não-negativas.)
- **Confronto com upstream:** Convenção SI padrão de taxas de rede (alinhada ao `luci-mod-status` bandwidth).

### `kbpsToMbpsInput()` (`src/core/formatters.js:L195-L200`) — Nota: S
- **O que faz e papel arquitetural:** Converte valor em Kbps (UCI SQM/QoS) para string numérica em Mbps para inputs de formulário.
- **Contrato / forma correta de chamar:** `kbpsToMbpsInput(kbps)` -> `string` (`''` para vazio, `'0'` para `<= 0` ou não-finito).
- **Chamadores reais e ordem:** 19 chamadas em `src/core/helpers.js:L387,L390,L391,L398,L399`, `src/modules/wifi.js:L897` (+13).
- **Auditoria de engenharia:** Trata `null`, string vazia, `NaN`, `Infinity` e arredonda `Math.round(value) / 1000` evitando artefatos de ponto flutuante comuns.
- **Confronto com upstream:** Compatível com unidades `kbit/s` do `sqm-scripts` (`/etc/config/sqm`).

### `mbpsToKbps()` (`src/core/formatters.js:L201-L206`) — Nota: S
- **O que faz e papel arquitetural:** Converte entrada do usuário em Mbps para string inteira em Kbps (retornando `null` se negativa ou inválida).
- **Contrato / forma correta de chamar:** `mbpsToKbps(value)` -> `string | null`.
- **Chamadores reais e ordem:** 15 chamadas em `src/modules/wifi.js:L1035`, `src/modules/network.js:L1657,L1658,L1679,L1680,L1703` (+9).
- **Auditoria de engenharia:** Validação limpa (`!isFinite(rate) || rate < 0` -> `null`), retorna `''` para campo vazio e arredonda para inteiro `Math.round(rate * 1000)`. Nota menor: aceita ponto decimal mas não vírgula PT-BR (ex.: `'10,5'` -> `NaN` -> `null`), aceitável em `<input type="number">`.
- **Confronto com upstream:** Compatível com `sqm-scripts`.

### `formatBytes()` (`src/core/formatters.js:L207-L212`) — Nota: S
- **O que faz e papel arquitetural:** Formata volume de dados em bytes (base binária 1024) para `B`, `KB`, `MB`, `GB`, `TB`.
- **Contrato / forma correta de chamar:** `formatBytes(bytes)` -> `string`.
- **Chamadores reais e ordem:** 14 chamadas em `src/modules/system.js:L2892-L2895`, `src/modules/devices.js:L743,L864` (+8).
- **Auditoria de engenharia:** Coerção segura `Number(bytes) || 0`, precisão adaptativa (`0` casas para B/KB, `1` casa para MB+).
- **Confronto com upstream:** Equivalente funcional a `'%1024.1mB'.format(bytes)` do LuCI.

### `String.prototype.format()` (polyfill) (`src/core/formatters.js:L214-L218`) — Nota: A
- **O que faz e papel arquitetural:** Polyfill de `String.prototype.format` ativado apenas se o runtime não o definir (ex.: testes Node sem `luci.js`).
- **Contrato / forma correta de chamar:** `'texto %s %d'.format(a, b)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/storage_wol.js:L198,L212` (em produção usa a implementação nativa de `luci.js`, pois `!String.prototype.format` é `false`).
- **Auditoria de engenharia (`L6A-P2-08`):** Guarda `if (!String.prototype.format)` evita sobrescrever o formatador completo do LuCI. Porém o polyfill suporta apenas `/%[sdh]/g` (sem `%f`, `%.2f`, `%q`, `%%` ou especificadores de largura), e define propriedade enumerável em `String.prototype` em vez de `Object.defineProperty(..., { enumerable: false })`.
- **Confronto com upstream:** `openwrt/luci` (`openwrt-24.10`, `modules/luci-base/htdocs/luci-static/resources/cbi.js:L509-L604`) fornece `String.prototype.format` completo com escape HTML em `%h` (carregado apenas em views CBI; ver também `L6A-P0-42`).
- **Sugestão (`L6A-P2-08`):** Usar `Object.defineProperty` não-enumerável e escapar `%h` via `arkEscapeHtml` (ou remover caso unificado ao polyfill corrigido do tema):
```js
// Antes (src/core/formatters.js:L213-L219)
if (!String.prototype.format) {
	String.prototype.format = function() {
		var args = arguments;
		var i = 0;
		return this.replace(/%[sdh]/g, function() { return args[i++]; });
	};
}
// Depois
if (!String.prototype.format) {
	Object.defineProperty(String.prototype, 'format', {
		writable: true,
		configurable: true,
		value: function() {
			var args = arguments, i = 0;
			return this.replace(/%([%sdh])/g, function(_, spec) {
				if (spec === '%') return '%';
				var v = args[i++];
				return spec === 'h' ? arkEscapeHtml(v) : (v == null ? '' : String(v));
			});
		}
	});
}
```

### `formatUptime()` (`src/core/formatters.js:L220-L224`) — Nota: S
- **O que faz e papel arquitetural:** Formata segundos de uptime em `Xd Yh Zm`, `Yh Zm` ou `Zm`.
- **Contrato / forma correta de chamar:** `formatUptime(seconds)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network.js:L100`, `src/modules/lifecycle.js:L731,L883`.
- **Auditoria de engenharia:** Trata valores negativos/inválidos com `Math.max(0, Number(seconds) || 0)`. Pura e segura.
- **Confronto com upstream:** Compatível com formato de `system.info.uptime` (segundos inteiros).

### `text()` (`src/core/formatters.js:L225`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `textContent` de um elemento pelo `id` (usando `'—'` quando `value == null`).
- **Contrato / forma correta de chamar:** `text(id, value)`.
- **Chamadores reais e ordem:** Amplamente usada nos módulos de atualização DOM (`wifi.js`, `lifecycle.js`, `network.js`, `devices.js`, `render.js`).
- **Auditoria de engenharia:** Usa `textContent` (imune a XSS) e ignora silenciosamente `id` inexistente.
- **Confronto com upstream:** Padrão seguro DOM (`Node.textContent`).

### `setPill()` (`src/core/formatters.js:L226`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza classe CSS (`'ex-pill ' + state`) e `textContent` de um badge/pill pelo `id`.
- **Contrato / forma correta de chamar:** `setPill(id, state, label)`.
- **Chamadores reais e ordem:** 38 chamadas (`src/modules/wifi.js:L14,L19,L25,L36,L48,L81` e outros módulos).
- **Auditoria de engenharia:** Usa `textContent` para `label` (sem XSS); `state` recebe sempre tokens estáticos (`online`, `offline`, `standby`, `warning`).
- **Confronto com upstream:** Padrão seguro DOM.

### `isMutationLocked()` (`src/core/formatters.js:L242-L250`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se há mutação RPC em curso no `_arkTxState`, aplicando teto de segurança de 45 s (`watchdog_safety_cap`) para evitar trava eterna.
- **Contrato / forma correta de chamar:** `isMutationLocked()` -> `boolean`. Exportada em `window.isMutationLocked` (`L626`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L255,L446,L460,L483,L500`.
- **Auditoria de engenharia:** Failsafe de 45 s bem desenhado contra locks órfãos; seguro sem `window`.
- **Confronto com upstream:** Mecanismo de coordenação SPA próprio do ARK Router.

### `isPollingSuppressed()` (`src/core/formatters.js:L252-L256`) — Nota: S
- **O que faz e papel arquitetural:** Indica aos ciclos de polling do painel que devem ser pausados enquanto há mutação ativa, janela de cooldown ou reload pendente.
- **Contrato / forma correta de chamar:** `isPollingSuppressed()` -> `boolean`. Exportada em `window.isPollingSuppressed` (`L627`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L443,L656,L664`.
- **Auditoria de engenharia:** Expressão booleana limpa; contudo sua efetividade pós-mutação é reduzida pelo bug de sobrescrita de `cooldownUntil` em `forceReleaseMutationLock()` (`L6A-P1-04`).
- **Confronto com upstream:** Complementa `LuCI.poll` (`https://openwrt.github.io/luci/jsapi/luci/poll/`).

### `forceReleaseMutationLock()` (`src/core/formatters.js:L258-L273`) — Nota: C
- **O que faz e papel arquitetural:** Libera forçadamente o estado de mutação `_arkTxState`, limpa os timers `watchdogTimer`/`escapeTimer`, remove `body.ark-mutation-busy` e oculta `#ark-tx-banner`.
- **Contrato / forma correta de chamar:** `forceReleaseMutationLock(reason)`. Exportada em `window.forceReleaseMutationLock` (`L628`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L246,L349,L467,L484,L537,L549,L556,L565`.
- **Auditoria de engenharia (`L6A-P1-04`):**
  - Em `L265`, executa atribuição incondicional `st.cooldownUntil = Date.now() + 800;`.
  - Quando chamada por `finalize()` (`L484`, 220 ms após o término da RPC), isso **sobrescreve** o `st.cooldownUntil` calculado em `L473` (`Date.now() + profile.cooldownMs`, que vale `1800`, `2200` ou `2800` ms para reinícios de Wi-Fi/rede/sistema!), encurtando todos os cooldowns longos para ~1020 ms. Consequência: o polling volta a disparar enquanto `netifd`/`hostapd`/`fw4` ainda estão recarregando, gerando rajadas de RPC ou leituras transitórias inconsistentes.
  - O parâmetro `reason` não é utilizado (inofensivo).
- **Confronto com upstream:** Coordenação interna SPA; afeta diretamente a janela de estabilidade entre `fs.exec` e `LuCI.poll`.
- **Sugestão (`L6A-P1-04`):**
```js
// Antes (src/core/formatters.js:L265)
st.cooldownUntil = Date.now() + 800;
// Depois
st.cooldownUntil = (reason === 'manual_escape')
	? (Date.now() + 800)
	: Math.max(st.cooldownUntil || 0, Date.now() + 800);
```

### `classifyArkMutation()` (`src/core/formatters.js:L275-L308`) — Nota: B
- **O que faz e papel arquitetural:** Classifica chamadas `fs.exec` em somente-leitura (`{ readOnly: true }`) ou em 4 perfis de mutação (`estSec`, `ttlMs`, `cooldownMs`, `label`) para orientar o lock e o banner de progresso.
- **Contrato / forma correta de chamar:** `classifyArkMutation(cmd, args)` -> `{ readOnly: boolean, estSec?, ttlMs?, cooldownMs?, label? }`.
- **Chamadores reais e ordem:** `src/core/formatters.js:L425`.
- **Auditoria de engenharia (`L6A-P2-07`):**
  1. Em `L291-L293`, ações que **mutam estado/UCI/serviços** no roteador (`card-state-save`, `led-calibrate-curves`, `update-wan-led`, `update-led-alert`, `netwatch-start`, `netwatch-stop`, `netwatch-clear`, `netwatch-config-set`, `netwatch-flush`, `speedtest-start`, `speedtest-stop`) retornam `{ readOnly: true }` — provavelmente para evitar o banner bloqueante full-screen, mas isso também desativa o lock de mutação e a supressão de polling durante escritas UCI (como `netwatch-config-set` e `card-state-save`).
  2. Em `L294`, `/^(status|get|list|check|scan|discover|audit|info)$/.test(sub)` olha apenas `args[1]`, o que classificaria como `readOnly` qualquer ação mutante cujo primeiro parâmetro de valor por acaso fosse `'info'` ou `'status'` (ex.: um nome de perfil ou dispositivo chamado `"status"`!).
  3. Em `L276`, comandos diferentes de `equipe-dashboard-control` (como `/bin/ping`, `/usr/libexec/nlbwmon-action`) retornam corretamente `{ readOnly: true }`.
- **Confronto com upstream:** Classificador específico do protocolo `equipe-dashboard-control`.
- **Sugestão (`L6A-P2-07`):** Separar `readOnly` de `silent: true` (sem banner bloqueante) e restringir a verificação de `sub` (`L294`) apenas a comandos multi-subação conhecidos, evitando falsos `readOnly` por valor de parâmetro do usuário.

### `ensureArkTxBanner()` (`src/core/formatters.js:L310-L383`) — Nota: A
- **O que faz e papel arquitetural:** Injeta o CSS (`#ark-tx-style`) e o elemento DOM `#ark-tx-banner` (overlay de progresso durante mutações), atualizando título, ETA e barra animada.
- **Contrato / forma correta de chamar:** `ensureArkTxBanner(profile)` (`{ label, estSec }`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L456,L532`.
- **Auditoria de engenharia:** Usa `textContent` (`L315`, `L366`, `L367`) e `E()` (`L335-L359`), zero XSS. Idempotente (verifica `#ark-tx-style` e `#ark-tx-banner`). Observação menor: injeta ~1,5 KB de CSS inline no JS em vez de residir em `overview.css` (e usa `styleEl.textContent`, seguro, mas dependente de `style-src 'unsafe-inline'` sob CSP estrita). Também usa `z-index: 2147483640` / `2147483630` (acima de modais LuCI).
- **Confronto com upstream:** Padrão DOM seguro; `role="status"` e `aria-live="polite"` conforme WAI-ARIA.
- **Sugestão:** Mover as regras de `#ark-tx-style` para `overview.css` para compatibilidade com CSP sem `style-src 'unsafe-inline'`.

### `click()` (handler do botão `#ark-tx-unlock-btn` em `ensureArkTxBanner`) (`src/core/formatters.js:L347-L353`) — Nota: S
- **O que faz e papel arquitetural:** Botão de escape manual exibido após `max(6s, estSec*1.5)` caso uma mutação trave, chamando `forceReleaseMutationLock('manual_escape')` e exibindo toast informativo.
- **Contrato / forma correta de chamar:** Event listener registrado via `E('button', { click: ... })`.
- **Chamadores reais e ordem:** Clique do usuário em `#ark-tx-unlock-btn`.
- **Auditoria de engenharia:** Chama `ev.stopPropagation()`, libera lock/timers e usa `E('p', ...)` na notificação (sem XSS, sem vazamento).
- **Confronto com upstream:** Conforme `LuCI.dom.attr` (`luci.js:L1443`) e `LuCI.ui.addNotification`.

### `installArkTransactionCoordinator()` (`src/core/formatters.js:L385-L523`) — Nota: B
- **O que faz e papel arquitetural:** Inicializa o coordenador global de transações no SPA: envolve `ui.showModal`/`ui.hideModal` (proteção contra modais atrasados), envolve `fs.exec` (serialização/lock/banner de mutações) e registra `guardHandler` em fase de captura no `document`.
- **Contrato / forma correta de chamar:** `installArkTransactionCoordinator()` (idempotente por flags `_arkModalSeqWrapped`, `_arkTxWrapped`, `_arkDomGuardInstalled`). Executada em `L620` e exportada em `window.installArkTransactionCoordinator` (`L629`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L620`, `src/modules/lifecycle.js:L199,L200`.
- **Auditoria de engenharia:** Idempotente na instalação (não duplica wrappers nem listeners). Os defeitos reais residem nas funções internas `fs.exec` (`L434-L441`, `L473`/`L484`) e `guardHandler` (`L508-L510`), detalhados nas fichas individuais abaixo. Nota adicional: envolve apenas `fs.exec`, não `fs.exec_direct` (atualmente o único uso de `fs.exec_direct` é `starlink-telemetry`, que é somente leitura — ok).
- **Confronto com upstream:** Monkey-patching sobre `LuCI.ui` (`ui.js`) e `LuCI.fs` (`fs.js`).
- **Sugestão:** Corrigir os defeitos em `finalize`, `staleModalCallbackDepth` e `guardHandler` (ver fichas abaixo).

### `uiObj.showModal()` (override em `installArkTransactionCoordinator`) (`src/core/formatters.js:L398-L408`) — Nota: B
- **O que faz e papel arquitetural:** Rastreia abertura de modais incrementando `st.modalSeq` e suprime abertura caso `st.staleModalCallbackDepth > 0`.
- **Contrato / forma correta de chamar:** Mesma assinatura de `ui.showModal(title, children, ...classes)`.
- **Chamadores reais e ordem:** 151 chamadas de `ui.showModal` em `src/modules/*.js`.
- **Auditoria de engenharia (`L6A-P2-07`):** Quando `staleModalCallbackDepth > 0`, retorna `null` em vez do elemento DOM esperado por alguns chamadores (e pode suprimir um modal legítimo aberto no mesmo tick por outro fluxo enquanto o `setTimeout(..., 0)` de `L437` ainda não decrementou o contador global).
- **Confronto com upstream:** `ui.js:L3932` (`openwrt-24.10`): `ui.showModal` sempre retorna o nó `.modal`.
- **Sugestão (`L6A-P2-07`):** Escopar o descarte por token/callback de requisição em vez de contador global temporizado por `setTimeout(0)`.

### `uiObj.hideModal()` (override em `installArkTransactionCoordinator`) (`src/core/formatters.js:L410-L418`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza `st.modalOpen = false`, incrementa `st.modalSeq`, zera `staleModalCallbackDepth` e delega ao `origHideModal`.
- **Contrato / forma correta de chamar:** `ui.hideModal()`.
- **Chamadores reais e ordem:** 133 chamadas em `src/core/formatters.js:L572,L584` e `src/modules/*.js`.
- **Auditoria de engenharia:** Limpo, sem efeitos colaterais perigosos; preserva valor de retorno e `this`.
- **Confronto com upstream:** Conforme `ui.js` (`openwrt-24.10`).

### `fs.exec()` (override em `installArkTransactionCoordinator`) (`src/core/formatters.js:L424-L494`) — Nota: B
- **O que faz e papel arquitetural:** Intercepta todas as chamadas `fs.exec`: para ações `readOnly`, rastreia se um modal foi fechado durante a RPC (`staleModalCallbackDepth`); para mutações, impede concorrência (>120 ms após início), exibe `#ark-tx-banner`, agenda timers de escape e watchdog, e finaliza ao resolver/rejeitar.
- **Contrato / forma correta de chamar:** `fs.exec(cmd, args)` -> `Promise<{code, stdout, stderr}>`.
- **Chamadores reais e ordem:** 272 chamadas em `src/core/helpers.js:L1389` e `src/modules/*.js`.
- **Auditoria de engenharia (`L6A-P1-04`, `L6A-P2-07`):**
  1. O ramo `readOnly` (`L434-L441`) usa `staleModalCallbackDepth` global decrementado em `setTimeout(..., 0)` — janela de corrida com outros eventos do mesmo tick.
  2. Se duas mutações dispararem dentro da janela de `120 ms` (`L446`), ambas entram (`activeCount = 2`), mas `watchdogTimer` da 1ª é substituído pelo da 2ª (aceitável para batch intencional, pois `activeCount` é decrementado por ambas em `finalize`).
  3. Ver `finalize()` (`L470-L488`) para o bug de sobrescrita de `cooldownUntil` (`L6A-P1-04`).
  4. Rejeição limpa com `Promise.reject(new Error(...))` e toast rate-limited (`> 1500 ms`) sem `alert()`/`confirm()`.
- **Confronto com upstream:** Envolve `LuCI.fs.exec` (`modules/luci-base/htdocs/luci-static/resources/fs.js`, `https://openwrt.github.io/luci/jsapi/luci/fs/`).
- **Sugestão:** Corrigir `forceReleaseMutationLock` (`L6A-P1-04`) e substituir `staleModalCallbackDepth` global por guarda local/token (`L6A-P2-07`).

### `finalize()` (em `fs.exec` override) (`src/core/formatters.js:L470-L488`) — Nota: C
- **O que faz e papel arquitetural:** Decrementa `st.activeCount`, incrementa `st.epoch`, define `st.cooldownUntil` conforme `profile.cooldownMs`, anima barra até 100% e libera o lock 220 ms depois.
- **Contrato / forma correta de chamar:** Invocada nos handlers de resolução e rejeição de `origExec.apply(this, arguments)` (`L491-L492`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L491,L492`.
- **Auditoria de engenharia (`L6A-P1-04`):** Em `L473`, calcula `st.cooldownUntil = Math.max(st.cooldownUntil || 0, Date.now() + (profile.cooldownMs || 1500))` (ex.: `+2800 ms`), mas `L482-L486` agenda `forceReleaseMutationLock('completed')` 220 ms depois, que **esmagará** `cooldownUntil` para `Date.now() + 800` (`L265`). Portanto `profile.cooldownMs` > 1020 ms é sistematicamente descartado!
- **Confronto com upstream:** Coordenação interna SPA.
- **Sugestão (`L6A-P1-04`):** Preservar `Math.max(st.cooldownUntil || 0, Date.now() + 800)` dentro de `forceReleaseMutationLock` (como sugerido na ficha de `forceReleaseMutationLock`).

### `guardHandler()` (em `installArkTransactionCoordinator`) (`src/core/formatters.js:L499-L519`) — Nota: B
- **O que faz e papel arquitetural:** Listener global em fase de captura (`click` e `change` no `document`) que bloqueia interação em botões/switches fora da allowlist enquanto uma mutação está em andamento.
- **Contrato / forma correta de chamar:** Registrado uma única vez (`window._arkDomGuardInstalled`) em `L520-L521`.
- **Chamadores reais e ordem:** Eventos `click`/`change` no `document` durante `isMutationLocked() === true`.
- **Auditoria de engenharia (`L6A-P2-07`):**
  1. Em `L508-L510`: `if (ev.type === 'change' && (t.type === 'checkbox' || t.type === 'radio')) { t.checked = !t.checked; }`. Para `radio`, inverter `t.checked = false` desmarca o rádio clicado **sem remarcar o rádio anteriormente selecionado**, deixando o grupo de rádios sem nenhuma opção marcada.
  2. Permite corretamente interação dentro de modais/abas/banner (`L505`) e usa toast rate-limited (sem `alert()`).
  3. Listener nunca é removido (`removeEventListener`), mas como o LuCI recarrega o documento ao trocar de página e há guarda `_arkDomGuardInstalled`, não há multiplicação de listeners.
- **Confronto com upstream:** Especificação HTML de `<input type="radio">` (grupos de rádio são mutuamente exclusivos; desmarcar um não restaura o anterior).
- **Sugestão (`L6A-P2-07`):** Em `L508`, restringir a reversão `t.checked = !t.checked` apenas a `t.type === 'checkbox'` (para `radio`, bloquear via `click` + `keydown` em captura antes da mudança de estado, ou guardar o rádio ativo anterior).

### `reloadSoon()` (`src/core/formatters.js:L525-L568`) — Nota: A
- **O que faz e papel arquitetural:** Agenda sincronização pós-mutação (Hot State Refresh via `window._arkViewInstance.triggerImmediateRefresh` com até 5 tentativas, ou hard reload se `structural === true` ou sem view ativa).
- **Contrato / forma correta de chamar:** `reloadSoon(message, delay, uncertain, structural)`.
- **Chamadores reais e ordem:** 19 chamadas em `src/core/formatters.js:L573`, `src/modules/system.js:L1008,L2813`, `src/modules/wifi.js:L284,L969,L1038` (+13).
- **Auditoria de engenharia:** Boa estratégia de hot-sync evitando `ERR_CONNECTION_REFUSED` durante reinícios de rede; limpa `sessionStorage.ark_caps` antes de hard reload (`L536,L564`). Observação menor: em `L542-L562`, se `uncertain === true`, a mensagem personalizada passada em `message` é sempre descartada em `L550` (comportamento intencional para casos incertos, mas ver impacto em `reloadAfterExpectedDisconnect` abaixo).
- **Confronto com upstream:** Usa `ui.addNotification` e `sessionStorage` padrão Web API.

### `tryHotSync()` (em `reloadSoon`) (`src/core/formatters.js:L544-L560`) — Nota: S
- **O que faz e papel arquitetural:** Executa até 5 tentativas espaçadas em 800 ms de `triggerImmediateRefresh(null, 'info', true, true)` até confirmar que o roteador respondeu com estado atualizado, liberando o lock em sucesso ou após exaustão.
- **Contrato / forma correta de chamar:** Closure interna acionada pelo `setTimeout` de `reloadSoon` (`L561`).
- **Chamadores reais e ordem:** `src/core/formatters.js:L554,L561`.
- **Auditoria de engenharia:** Limite rígido `attempts < 5` evita loop infinito; sempre chama `forceReleaseMutationLock` nos dois desfechos (sem lock preso).
- **Confronto com upstream:** Padrão Promise/retry seguro.

### `isExpectedApplyDisconnect()` (`src/core/formatters.js:L569`) — Nota: S
- **O que faz e papel arquitetural:** Identifica erros de rede/timeout esperados quando o roteador reinicia Wi-Fi ou interfaces durante aplicação de configurações.
- **Contrato / forma correta de chamar:** `isExpectedApplyDisconnect(e)` -> `boolean`.
- **Chamadores reais e ordem:** `src/core/formatters.js:L571`.
- **Auditoria de engenharia:** Regex segura (`/xhr|timeout|timed out|network|failed to fetch|request/i`), sem backtracking catastrófico, trata `null`/`undefined`.
- **Confronto com upstream:** Casa mensagens de erro geradas por `LuCI.request` (`xhr.js`) e `safe()` (`'Operation timed out'`).

### `reloadAfterExpectedDisconnect()` (`src/core/formatters.js:L570-L575`) — Nota: B
- **O que faz e papel arquitetural:** Se o erro `e` indicar queda esperada de conexão durante aplicação, fecha o modal ativo e dispara `reloadSoon(..., true)` retornando `true`.
- **Contrato / forma correta de chamar:** `reloadAfterExpectedDisconnect(e, message, delay)` -> `boolean`.
- **Chamadores reais e ordem:** 49 chamadas em `src/modules/system.js`, `ezsetup.js`, `network.js`, `vpn.js`, `speedtest.js`, `render.js`, `devices.js`.
- **Auditoria de engenharia (`L6A-P2-01`):** O parâmetro `message` (passado explicitamente pelos 49 chamadores com contexto específico, ex.: `'Servidor WireGuard ativado. Recarregando…'`) é **completamente ignorado** em `L573` (`reloadSoon(null, delay || 1500, true)`). O usuário recebe sempre a mensagem genérica de `reloadSoon` (`'Sincronizando o painel com o roteador…'` / `'Painel sincronizado. Confira o estado antes de repetir a ação.'`).
- **Confronto com upstream:** Helper interno SPA.
- **Sugestão (`L6A-P2-01`):** Passar `message` a `reloadSoon(message, delay || 1500, true)` (e exibi-la no toast inicial de `L526` quando fornecida) ou remover o parâmetro não usado.

### `closeModal()` (`src/core/formatters.js:L576-L590`) — Nota: S
- **O que faz e papel arquitetural:** Fecha o modal ativo do LuCI, sincroniza `_arkTxState` (`modalOpen=false`, `modalSeq++`, `staleModalCallbackDepth=0`), remove classes residuais `modal-open`/`modal-overlay-active` e restaura scroll via `window.ArkTheme.restoreScroll()`.
- **Contrato / forma correta de chamar:** `closeModal(ev)` (pode ser usada diretamente como handler de clique ou chamada sem argumentos).
- **Chamadores reais e ordem:** 124 chamadas em `src/modules/adblock.js`, `system.js`, `network_modals.js`, `wifi.js`, `vpn.js`, `speedtest.js`, `devices.js`.
- **Auditoria de engenharia:** Delega a restauração de scroll para `window.ArkTheme.restoreScroll` (sem duplicar lógica do tema), guarda `try/catch` em `ui.hideModal()`, previne propagação quando invocada por evento.
- **Confronto com upstream:** Compatível com `ui.hideModal()` (`ui.js`, `openwrt-24.10`), que remove `modal-overlay-active` do `document.body`.

### `redirectToRouter()` (`src/core/formatters.js:L591-L595`) — Nota: B
- **O que faz e papel arquitetural:** Exibe notificação e redireciona o navegador para o novo IP LAN do roteador após mudança de endereço IP.
- **Contrato / forma correta de chamar:** `redirectToRouter(ip, message, delay)`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L834`.
- **Auditoria de engenharia (`L6A-P2-02`):**
  1. Em `L594`, constrói `window.location.protocol + '//' + ip + path` **descartando `window.location.port`**! Em instalações com `uHTTPd` em porta customizada (ex.: `:8080`, `:8443` ou port-forwarding de VM), o redirecionamento quebra indo para a porta 80/443.
  2. Não envolve endereços IPv6 literais em colchetes (`[ip]`), produzindo URL inválida caso receba IPv6.
  3. Não valida formato de `ip` (ex.: rejeitar caracteres `/`, `@`, `?`, `#`, espaços) antes de atribuir a `window.location.href`.
- **Confronto com upstream:** RFC 3986 §3.2.2 (IPv6 literals entre `[...]` e preservação de `:port`).
- **Sugestão (`L6A-P2-02`):**
```js
// Antes (src/core/formatters.js:L594)
window.setTimeout(function() { window.location.href = window.location.protocol + '//' + ip + path; }, delay || 1000);
// Depois
const rawHost = String(ip || '').trim();
if (!/^[0-9a-fA-F:.]+$/.test(rawHost)) return;
const host = rawHost.indexOf(':') !== -1 ? '[' + rawHost + ']' : rawHost;
const port = window.location.port ? (':' + window.location.port) : '';
window.setTimeout(function() { window.location.href = window.location.protocol + '//' + host + port + path; }, delay || 1000);
```

### `checkControlResult()` (`src/core/formatters.js:L597-L618`) — Nota: D
- **O que faz e papel arquitetural:** Valida o retorno `{ code, stdout, stderr }` de chamadas a `/usr/sbin/equipe-dashboard-control`, lançando `Error` quando `res` está ausente, `res.code !== 0`, ou o corpo JSON contém `ok: false`, `status: 'error'` ou `error`.
- **Contrato / forma correta de chamar:** `checkControlResult(res, fallbackErrorMsg)` -> `res` (ou lança `Error`). Exportada em `window.checkControlResult` (`L630`).
- **Chamadores reais e ordem:** 20 chamadas (`src/modules/wifi.js:L2303,L2334`, `src/modules/render.js:L359`, `src/modules/storage_wol.js:L350,L364` +14).
- **Auditoria de engenharia (`L6A-P0-01` — BUG CRÍTICO COMPROVADO):**
  - Em `L605-L616`:
    ```js
    if (typeof res.stdout === 'string' && res.stdout.trim().charAt(0) === '{') {
        try {
            const j = JSON.parse(res.stdout.trim());
            if (j && (j.ok === false || j.status === 'error' || j.error)) {
                throw new Error(j.error || j.message || fallbackErrorMsg || 'Erro retornado pelo roteador.');
            }
        } catch(e) {
            if (e.message && (e.message.indexOf('Erro retornado') !== -1 || (fallbackErrorMsg && e.message.indexOf(fallbackErrorMsg) !== -1))) {
                throw e;
            }
        }
    }
    ```
  - **Mecanismo real da falha:** sempre que o backend retorna `exit 0` com JSON de erro contendo mensagem específica (ex.: `{"ok":false,"error":"Canal DFS ocupado"}` ou `{"status":"error","message":"Senha inválida"}`), `L609` lança `new Error("Canal DFS ocupado")`. Esse `throw` está **dentro do mesmo `try` do `JSON.parse()`**, portanto é imediatamente capturado por `catch(e)` na `L611`. Como `e.message` é `"Canal DFS ocupado"` — que **não contém** `'Erro retornado'` nem `fallbackErrorMsg` — o `if` na `L612` avalia `false`, **engole silenciosamente a exceção** e `L617` retorna `res` como se a operação tivesse tido sucesso! Apenas respostas sem `j.error` e sem `j.message` eram relançadas!
  - Isso cria falsos positivos diretos na UI para qualquer ação cujo backend sinalize erro via JSON com `exit 0`.
- **Confronto com upstream:** Semântica padrão ECMAScript `try...catch` (`https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Statements/try...catch` e especificação TC39 ECMA-262 §14.15 `https://tc39.es/ecma262/multipage/ecmascript-language-statements-and-declarations.html#sec-try-statement`) + regra de engenharia Zero Falso Positivo (respostas com status 0 / HTTP 200 e erro no corpo devem falhar explicitamente).
- **Sugestão (`L6A-P0-01`):** Isolar o `try/catch` **estritamente** em torno de `JSON.parse()`, deixando o `throw` de erro de negócio fora do `try`:
```js
// Antes (src/core/formatters.js:L605-L616)
if (typeof res.stdout === 'string' && res.stdout.trim().charAt(0) === '{') {
	try {
		const j = JSON.parse(res.stdout.trim());
		if (j && (j.ok === false || j.status === 'error' || j.error)) {
			throw new Error(j.error || j.message || fallbackErrorMsg || 'Erro retornado pelo roteador.');
		}
	} catch(e) {
		if (e.message && (e.message.indexOf('Erro retornado') !== -1 || (fallbackErrorMsg && e.message.indexOf(fallbackErrorMsg) !== -1))) {
			throw e;
		}
	}
}

// Depois
if (typeof res.stdout === 'string' && res.stdout.trim().charAt(0) === '{') {
	let j = null;
	try {
		j = JSON.parse(res.stdout.trim());
	} catch(e) {
		j = null;
	}
	if (j && (j.ok === false || j.status === 'error' || j.error)) {
		throw new Error(j.error || j.message || fallbackErrorMsg || 'Erro retornado pelo roteador.');
	}
}
```
Impacto: elimina 100% dos erros JSON engolidos silenciosamente em 20 fluxos de controle, com zero custo de CPU/RAM.

---

## 10. `src/core/helpers.js`

Funções encontradas: 74 | Funções auditadas: 74/74 (+ tabela estática `PING_TARGET_PRESETS` em `L405-L470`).
Comando: `sh docs/audit/full-v2.2.31/scratch/lote6a/count_js.sh src/core/helpers.js` -> 74 funções.

### `iface()` (`src/core/helpers.js:L1-L7`) — Nota: S
- **O que faz e papel arquitetural:** Extrai o objeto de interface lógico `name` a partir do retorno de `network.interface.dump` (suportando `{ interface: [...] }`, array direto ou dicionário por nome).
- **Contrato / forma correta de chamar:** `iface(dump, name)` -> `object` (sempre retorna `{}` em ausência).
- **Chamadores reais e ordem:** 115 referências em `src/core/helpers.js:L214,L234,L240,L268,L329` e módulos (`lifecycle.js`, `network.js`, `render.js`, `starlink.js`).
- **Auditoria de engenharia:** Defensiva contra `null`, tipos inesperados (inclusive código numérico de erro ubus de `callInterfaceDump`) e entradas `null` no array. Pura, sem efeitos colaterais.
- **Confronto com upstream:** Compatível com formato `{ interface: [ { interface: "wan", up: true, ... } ] }` de `netifd` `network.interface.dump`.

### `values()` (`src/core/helpers.js:L8`) — Nota: S
- **O que faz e papel arquitetural:** Retorna `config.values` de uma resposta `ubus uci.get` (ou `{}` se ausente).
- **Contrato / forma correta de chamar:** `values(config)` -> `object`.
- **Chamadores reais e ordem:** 101 referências em `src/core/helpers.js` e `src/modules/*.js`.
- **Auditoria de engenharia:** Concisa e segura contra `null`/`undefined`.
- **Confronto com upstream:** Alinhada ao formato `{ values: { <section>: { '.type': ..., ... } } }` de `openwrt/rpcd/master/uci.c`.

### `formatPortSpeedMbps()` (`src/core/helpers.js:L9-L18`) — Nota: S
- **O que faz e papel arquitetural:** Formata velocidade de link Ethernet em Mbps (ex.: `2500` -> `'2.5 Gbps'`, `1000` -> `'1 Gbps'`, `100` -> `'100 Mbps'`, `0` -> `''`).
- **Contrato / forma correta de chamar:** `formatPortSpeedMbps(mbps)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L3619`, `src/modules/network.js:L56,L108,L1824`.
- **Auditoria de engenharia:** Trata `<= 0` e `NaN`, elimina `.0` desnecessário em múltiplos de 1000. Pura e segura.
- **Confronto com upstream:** Compatível com `/sys/class/net/<dev>/speed` (inteiros em Mbps; `-1` tratado por `n <= 0`).

### `maxSpeedLabelFromMbps()` (`src/core/helpers.js:L19-L31`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia capacidade máxima da porta em Mbps para rótulo curto de badge (`'100G'`, `'40G'`, `'25G'`, `'10G'`, `'5G'`, `'2.5G'`, `'1G'`, `'100M'`, `'10M'`).
- **Contrato / forma correta de chamar:** `maxSpeedLabelFromMbps(mbps)` -> `string` (fallback `'1G'`).
- **Chamadores reais e ordem:** `src/core/helpers.js:L99`.
- **Auditoria de engenharia:** Pura, cobertura completa das velocidades Ethernet IEEE 802.3.
- **Confronto com upstream:** Padrão IEEE 802.3 / `ethtool`.

### `portSpeedBadgeClass()` (`src/core/helpers.js:L32-L40`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia rótulo de velocidade máxima para classe CSS (`speed-10000`, `speed-5000`, `speed-2500`, `speed-1000`, `speed-100`, `speed-10`).
- **Contrato / forma correta de chamar:** `portSpeedBadgeClass(maxSpeed)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L273,L438,L3623`.
- **Auditoria de engenharia:** Normaliza com `.toUpperCase()`, fallback seguro `'speed-1000'`.
- **Confronto com upstream:** Helper de apresentação ARK Router.

### `naturalPortCompare()` (`src/core/helpers.js:L41-L56`) — Nota: S
- **O que faz e papel arquitetural:** Comparador determinístico de nomes de portas de rede (`lan2` < `lan10`), priorizando `orderMap` vindo da topologia física de hardware quando disponível.
- **Contrato / forma correta de chamar:** `naturalPortCompare(a, b, orderMap)` -> `number`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L171`, `src/modules/network.js:L1809`.
- **Auditoria de engenharia:** Ordenação natural correta com split numérico `([0-9]+)`; seguro para strings vazias ou `null`.
- **Confronto com upstream:** Algoritmo comparador compatível com `Array.prototype.sort`.

### `isWan1DisabledAllLan()` (`src/core/helpers.js:L57-L60`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se a porta WAN1 foi convertida em LAN pelo modo "tudo LAN" (`network.ark_ports.wan1_disabled === '1'`).
- **Contrato / forma correta de chamar:** `isWan1DisabledAllLan(data)` -> `boolean`.
- **Chamadores reais e ordem:** `src/modules/render.js:L268,L3502`, `src/modules/network.js:L1788`.
- **Auditoria de engenharia:** Defensiva contra `data` ausente; comparação estrita de string UCI `'1'`.
- **Confronto com upstream:** Opção UCI customizada do ARK Router (`network.ark_ports`).

### `getPortTopology()` (`src/core/helpers.js:L61-L64`) — Nota: S
- **O que faz e papel arquitetural:** Extrai `data.hardwareInfo.port_topology` (ou `{}`).
- **Contrato / forma correta de chamar:** `getPortTopology(data)` -> `object`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L66,L86`, `src/modules/render.js:L3498`, `src/modules/network.js:L1790`.
- **Auditoria de engenharia:** Pura e segura contra `null`.
- **Confronto com upstream:** Consome saída JSON de `system-hardware-info`.

### `getNativeWanPort()` (`src/core/helpers.js:L65-L83`) — Nota: A
- **O que faz e papel arquitetural:** Determina o nome da porta WAN física nativa do roteador priorizando `port_topology.native_wan_dev`, `network.ark_ports.saved_native_wan_dev`, `hardwareInfo.ports.*.native_role`, `lanPorts` e fallbacks `eth1`/`wan`.
- **Contrato / forma correta de chamar:** `getNativeWanPort(data)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L267,L3504`, `src/modules/network.js:L1784`.
- **Auditoria de engenharia:** Cascata de fallbacks bem ordenada preservando compatibilidade `DSA` e `swconfig`. Observação menor: em `L82`, o fallback final `'eth1'` assume layout dual-MAC caso nenhuma pista exista (razoável quando `hardwareInfo` ainda não carregou).
- **Confronto com upstream:** Compatível com DSA (`wan`/`lan5`) e `swconfig` (`eth0.2`/`switch_vlan`) no OpenWrt 19.07–25.12.

### `getPortMeta()` (`src/core/helpers.js:L84-L120`) — Nota: A
- **O que faz e papel arquitetural:** Normaliza metadados físicos de uma porta (rótulo, velocidade atual/máxima, carrier, duplex, detecção de link degradado, papel nativo/atual, barramento) a partir de `hardwareInfo.ports`.
- **Contrato / forma correta de chamar:** `getPortMeta(data, device)` -> `object`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L177`, `src/modules/render.js:L271,L3510,L3518,L3545,L3583` (+5).
- **Auditoria de engenharia:** Remove corretamente sufixo `@eth0` (`L88`) e tag VLAN `.N` (`L89`). Observação menor: em `L99`, se `p` não existir e o nome for `eth1`, assume `'2.5G'` por heurística (herança de boards MediaTek Filogic com `eth1` 2.5G, embora em roteadores com `eth1` 1G só dispara se `hardwareInfo.ports` estiver vazio). Em `L100`, `effMaxMbps` não trata `10G`/`5G`/`100M`/`10M` quando `maxMbps === 0` e `p.max_speed` veio preenchido sem `max_speed_mbps` (mas `L98` já mapeia `10G`/`5G`/`2.5G`/`100M`/`10M` -> `maxMbps`, faltando apenas `25G`/`40G`/`100G`).
- **Confronto com upstream:** Compatível com nomenclatura DSA/VLAN do OpenWrt (`eth1@eth0`, `eth0.2`).
- **Sugestão:** Não assumir `'2.5G'` para qualquer `eth1` desconhecido sem telemetria de link/ethtool.

### `lanPortsFromNetwork()` (`src/core/helpers.js:L121-L173`) — Nota: C
- **O que faz e papel arquitetural:** Extrai e ordena a lista de portas LAN físicas a partir de `/etc/config/network` (`br-lan`, `lan.ifname` legado ou `switch_vlan`) e `hardwareInfo`, reincorporando a porta WAN quando em modo tudo-LAN ou Auto-WAN.
- **Contrato / forma correta de chamar:** `lanPortsFromNetwork(networkConfig, hardwareInfo)` -> `string[]`.
- **Chamadores reais e ordem:** `src/modules/render.js:L335,L3576`, `src/modules/lifecycle.js:L311`.
- **Auditoria de engenharia (`L6A-P1-12`):**
  - Na ramificação `swconfig` (`L131-L140`):
    ```js
    } else if(s['.type']==='switch_vlan') {
        const p=Array.isArray(s.ports)?s.ports:String(s.ports||'').split(/\s+/);
        p.forEach(function(port){
            const clean=String(port||'').replace(/t$/,'');
            if(clean && clean !== '0' && !seen['lan'+clean]) {
                seen['lan'+clean]=1;
                ports.push('lan'+clean);
            }
        });
    }
    ```
  - **Dois defeitos reais em dispositivos `swconfig` (OpenWrt 19.07–22.03 e alvos ath79/ramips):** (1) **Não filtra a porta CPU marcada com `'t'`** — apenas exclui `'0'`, mas switches comuns (AR8327, MT7620/7621, RTL8367) usam `6t` ou `5t` como porta CPU, gerando uma porta fantasma `lan6`/`lan5` na UI; (2) **Itera TODAS as seções `switch_vlan`** sem filtrar pela VLAN LAN (`vlan === '1'`), misturando a porta física da VLAN WAN na lista de portas LAN!
  - Nas ramificações DSA (`br-lan`) e `lan.ifname`, o comportamento está correto e bem ordenado via `naturalPortCompare`.
- **Confronto com upstream:** OpenWrt `swconfig` UCI (`/etc/config/network` `switch_vlan`, onde portas CPU levam sufixo `t`, ex.: `0t 1 2 3 4` ou `1 2 3 4 6t`, e VLAN 2 pertence à WAN).
- **Sugestão (`L6A-P1-12`):** Ignorar tokens terminados em `t` (portas CPU tagged) e filtrar apenas a VLAN associada à LAN (ex.: `String(s.vlan || '') === '1'`):
```js
// Antes (src/core/helpers.js:L131-L139)
} else if(s['.type']==='switch_vlan') {
	const p=Array.isArray(s.ports)?s.ports:String(s.ports||'').split(/\s+/);
	p.forEach(function(port){
		const clean=String(port||'').replace(/t$/,'');
		if(clean && clean !== '0' && !seen['lan'+clean]) {
// Depois
} else if(s['.type']==='switch_vlan' && String(s.vlan||'') === '1') {
	const p=Array.isArray(s.ports)?s.ports:String(s.ports||'').split(/\s+/);
	p.forEach(function(port){
		const tok=String(port||'').trim();
		if(!tok || /t$/i.test(tok)) return;
		if(!seen['lan'+tok]) {
			seen['lan'+tok]=1;
			ports.push('lan'+tok);
		}
	});
```

### `portLabel()` (`src/core/helpers.js:L174-L193`) — Nota: S
- **O que faz e papel arquitetural:** Converte um nome de interface física (`lan1`, `eth1`, `sfp1`, `usb0`, `eth1.1`) em rótulo legível para UI, priorizando `getPortMeta(data, port).label`.
- **Contrato / forma correta de chamar:** `portLabel(port, data)` -> `string`.
- **Chamadores reais e ordem:** 16 chamadas em `src/modules/render.js` e `network.js`.
- **Auditoria de engenharia:** Pura, determinística, cobre DSA/VLAN/SFP/USB e fallback `.toUpperCase()`.
- **Confronto com upstream:** Nomenclatura de portas Linux/OpenWrt.

### `portDomId()` (`src/core/helpers.js:L194`) — Nota: S
- **O que faz e papel arquitetural:** Sanitiza um nome de porta/interface para uso seguro em atributos HTML `id` (`[^A-Za-z0-9_-]` -> `_`).
- **Contrato / forma correta de chamar:** `portDomId(port)` -> `string`.
- **Chamadores reais e ordem:** 10 chamadas (`src/modules/render.js:L266,L338,L3600`, `src/modules/starlink.js:L45,L757,L760` +4).
- **Auditoria de engenharia:** Impede caracteres inválidos em seletores CSS / IDs DOM (como `.` em `eth0.2` ou `@` em `lan1@eth0`).
- **Confronto com upstream:** Compatível com `document.getElementById` / CSS identifiers.

### `isCompanionOrVirtualIpv6Wan()` (`src/core/helpers.js:L195-L203`) — Nota: S
- **O que faz e papel arquitetural:** Identifica interfaces WAN virtuais/companheiras IPv6 (`wan6`, `*_6`, `dhcpv6`/`6in4`/`6to4`/`6rd`, ou alias `device: '@wan'`) para evitar duplicação de cards WAN na UI.
- **Contrato / forma correta de chamar:** `isCompanionOrVirtualIpv6Wan(name, cfg, live)` -> `boolean`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L215,L235,L330`.
- **Auditoria de engenharia:** Cobre corretamente alias `@iface` do `netifd` e protocolos de transição IPv6 (6in4/6to4/6rd/dhcpv6). Pura e segura.
- **Confronto com upstream:** Convenção padrão OpenWrt `netifd` (`wan6` com `device '@wan'` e `proto 'dhcpv6'`).

### `getActiveWanList()` (`src/core/helpers.js:L204-L251`) — Nota: A
- **O que faz e papel arquitetural:** Constrói a lista ordenada de interfaces WAN IPv4/primárias ativas (`wan`, `wan2`, `wan3`...), omitindo WANs em modo AP/Satélite e ocultando WAN1 desativada quando há outra WAN ativa.
- **Contrato / forma correta de chamar:** `getActiveWanList(data)` -> `Array<{iface, label, domId, isPrimary, disabledAllLan?, device}>`.
- **Chamadores reais e ordem:** 13 chamadas (`netwatch.js:L2524`, `render.js:L255,L3536`, `devices.js:L1384`, `speedtest.js:L5,L92`, `lifecycle.js:L314` +7).
- **Auditoria de engenharia:** Bem estruturada, evita duplicatas com `seen` e ordena numericamente WANs extras. Observação menor: em `lifecycle.js:L314`, o chamador passa `{networkConfig, interfaces}` sem `equipeDashboardConfig`/`lanStatus`, fazendo `isSatelliteOrAp(data)` depender do fallback `window._arkCapabilities` (`helpers.js:L319`). Além disso, em `L217`, `cfg.device` não verifica `cfg.ifname` legado (OpenWrt 19.07), embora `live.device` cubra se a interface estiver UP.
- **Confronto com upstream:** Compatível com `netifd` (OpenWrt 21.02+ `device` e `l3_device`).
- **Sugestão:** Em `L216` e `L241`, incluir `cfg.ifname` como fallback de `cfg.device` para manter compatibilidade com OpenWrt 19.07.

### `getNextAvailableWan()` (`src/core/helpers.js:L252-L266`) — Nota: A
- **O que faz e papel arquitetural:** Encontra o menor nome livre `wanN` (`n >= 2`, pulando `wan6`) para criação de uma nova WAN adicional.
- **Contrato / forma correta de chamar:** `getNextAvailableWan(data)` -> `{ iface, label, num }`.
- **Chamadores reais e ordem:** `src/modules/render.js:L265`.
- **Auditoria de engenharia:** Pular `n === 6` evita colisão com `wan6` padrão IPv6 do OpenWrt (muito bom!). O `while (true)` sempre termina para objetos UCI finitos, porém um teto defensivo (ex.: `n < 64`) é boa prática.
- **Confronto com upstream:** Respeita convenção `wan6` do OpenWrt.

### `wan2IsLan()` (`src/core/helpers.js:L267-L270`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se `wan2` está inativa e sem configuração WAN (operando como porta LAN).
- **Contrato / forma correta de chamar:** `wan2IsLan(data)` -> `boolean`.
- **Chamadores reais e ordem:** **0 chamadores** em `src/`, `root/` ou `tests/` (**função morta**, `L6A-P2-08`).
- **Auditoria de engenharia:** Lógica correta, porém obsoleta após generalização multi-WAN via `getActiveWanList()`.
- **Confronto com upstream:** Helper de domínio ARK Router.
- **Sugestão (`L6A-P2-08`):** Remover código morto para enxugar o bundle `overview.js`:
```js
// Antes (src/core/helpers.js:L267-L270)
function wan2IsLan(data) {
	const cfg=(values((data||{}).networkConfig).wan2)||{}, i=iface((data||{}).interfaces,'wan2');
	return !i.up&&(cfg.proto==='none'||!cfg.proto||!cfg.device);
}
// Depois
// (função removida — 0 chamadores em todo o repositório; multi-WAN coberto por getActiveWanList)
```

### `isHubMode()` (`src/core/helpers.js:L271-L291`) — Nota: S
- **O que faz e papel arquitetural:** Detecta se o roteador opera em modo "Hub" (AP sem Wi-Fi / switch gerenciado) checando `equipe_dashboard`, `network`, `lanStatus` e `window._arkCapabilities`.
- **Contrato / forma correta de chamar:** `isHubMode(data)` -> `boolean`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L615`, `src/modules/render.js:L102`, `src/modules/lifecycle.js:L767`.
- **Auditoria de engenharia:** Trata `lanStatus` como objeto já parseado ou `{ stdout: '...' }` JSON com `try/catch`; segura sem `window` ou `data`.
- **Confronto com upstream:** Modelo de papéis de rede do ARK Router.

### `isSatelliteOrAp()` (`src/core/helpers.js:L293-L324`) — Nota: C
- **O que faz e papel arquitetural:** Detecta se o dispositivo opera como Access Point / Satélite Mesh / Hub (ocultando controles WAN/NAT/firewall de roteador principal).
- **Contrato / forma correta de chamar:** `isSatelliteOrAp(data)` -> `boolean`.
- **Chamadores reais e ordem:** 32 referências (`src/core/helpers.js:L205`, `src/modules/system.js:L3100,L3305`, `network_modals.js:L265,L359,L550` +26).
- **Auditoria de engenharia (`L6A-P1-07` — BUG COMPROVADO DE CHAVE ERRADA):**
  - Em `L315-L318`:
    ```js
    const dhcpCfg = values((data || {}).dhcpLeasesConfig || (data || {}).dhcp);
    const dhcpLanIgnore = dhcpCfg && dhcpCfg.lan && String(dhcpCfg.lan.ignore) === '1';
    const lanGw = netCfg && netCfg.lan && netCfg.lan.gateway;
    if (dhcpLanIgnore && lanGw) return true;
    ```
  - Em `src/modules/lifecycle.js:L401` (e em todo `src/modules/`), a configuração UCI `dhcp` é armazenada na propriedade **`data.dhcpConfig`** — as chaves `data.dhcpLeasesConfig` e `data.dhcp` **não existem em nenhum lugar do repositório**! Portanto `dhcpCfg` é sempre `{}`, `dhcpLanIgnore` é sempre `false`, e o fallback heurístico para roteadores configurados manualmente como Dumb AP (`dhcp.lan.ignore='1'` + `network.lan.gateway`) é **100% código morto em runtime**!
- **Confronto com upstream:** Convenção padrão OpenWrt Dumb AP (`https://openwrt.org/docs/guide-user/network/wifi/wifiextenders/bridgedap`: `dhcp.lan.ignore='1'` + `network.lan.gateway`).
- **Sugestão (`L6A-P1-07`):**
```js
// Antes (src/core/helpers.js:L315)
const dhcpCfg = values((data || {}).dhcpLeasesConfig || (data || {}).dhcp);
// Depois
const dhcpCfg = values((data || {}).dhcpConfig || (data || {}).dhcpLeasesConfig || (data || {}).dhcp);
```

### `sqmWanProfiles()` (`src/core/helpers.js:L326-L348`) — Nota: A
- **O que faz e papel arquitetural:** Mapeia todas as interfaces WAN elegíveis para perfis SQM/CAKE (`wan` -> seção `wan1`, `wan2` -> `wan2`...), resolvendo o dispositivo L3 real (`pppoe-wan` em PPPoE).
- **Contrato / forma correta de chamar:** `sqmWanProfiles(data)` -> `Array<{network, section, label, device, online, proto}>`.
- **Chamadores reais e ordem:** `src/modules/render.js:L266`, `src/modules/network.js:L412,L431,L943`, `src/modules/lifecycle.js:L153,L908`.
- **Auditoria de engenharia:** Trata corretamente `pppoe-<name>` e exclui companheiras IPv6. Observação menor: em `L330`, `!/^(dhcp|pppoe|static)$/i.test(proto) && !hasIpv4` pode ocultar WANs móveis `qmi`/`mbim`/`ncm` enquanto offline (mesmo que configuradas para SQM).
- **Confronto com upstream:** Alinhado a `sqm-scripts` (qdisc CAKE/FQ-CoDel sobre `l3_device` / `pppoe-wan`).

### `arkParseSqmMargin()` (`src/core/helpers.js:L349-L361`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza o modo de margem de headroom do SQM (`custom`, `pct_N` com clamp `0..50`, e legados `exact`/`auto`/`conservative`).
- **Contrato / forma correta de chamar:** `arkParseSqmMargin(rawMode, hasPlan)` -> `{ mode, isManual, pct }`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L384`, `src/modules/network.js:L977,L1888`.
- **Auditoria de engenharia:** Validação segura com clamp `0..50` e retrocompatibilidade limpa.
- **Confronto com upstream:** Boas práticas de bufferbloat CAKE/SQM (margem típica 5–15% sobre o plano contratado).

### `arkCalcSqmMarginMbps()` (`src/core/helpers.js:L362-L379`) — Nota: S
- **O que faz e papel arquitetural:** Calcula a taxa efetiva de shaper SQM em Mbps (1 casa decimal) dado o plano contratado, direção (`download`/`upload`) e modo de margem.
- **Contrato / forma correta de chamar:** `arkCalcSqmMarginMbps(planMbps, dir, mode)` -> `number | null`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1006,L1012`.
- **Auditoria de engenharia:** Valida `isFinite` e `< 0`, retorna `0` para `0` (ilimitado) e `null` para `'custom'`. Pura e exata.
- **Confronto com upstream:** Conforme dimensionamento de headroom SQM.

### `arkFormatSqmPlanDisplay()` (`src/core/helpers.js:L380-L403`) — Nota: S
- **O que faz e papel arquitetural:** Formata o resumo textual do plano/limites SQM (modo compacto ou detalhado com setas `↓`/`↑` e margem percentual ou `'Manual'`).
- **Contrato / forma correta de chamar:** `arkFormatSqmPlanDisplay(netSec, queue, compact)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network.js:L439`, `src/modules/lifecycle.js:L980`.
- **Auditoria de engenharia:** Reutiliza `arkParseSqmMargin`, `kbpsToMbpsInput` e `_t()`; trata planos ilimitados (`0`).
- **Confronto com upstream:** Helper de apresentação SQM.

### `fmtKbps()` (interna em `arkFormatSqmPlanDisplay`) (`src/core/helpers.js:L385-L388`) — Nota: S
- **O que faz e papel arquitetural:** Formata um valor em Kbps como `'<N> Mbps'` ou `_t('Ilimitado')` quando `<= 0`.
- **Contrato / forma correta de chamar:** `fmtKbps(v)` -> `string`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L393,L402`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** N/A (helper local).

### `parsePing()` (`src/core/helpers.js:L404`) — Nota: S
- **O que faz e papel arquitetural:** Extrai a latência em milissegundos da saída `stdout` do `/bin/ping` quando `code === 0`.
- **Contrato / forma correta de chamar:** `parsePing(r)` (`{ code, stdout }`) -> `number | null`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2768`, `src/modules/lifecycle.js:L686`.
- **Auditoria de engenharia:** Regex `/time[=<]([0-9.]+)/` cobre tanto `time=1.23 ms` quanto `time<1 ms` do BusyBox `ping` (`AL-ARK-007`). Verifica `r.code === 0`.
- **Confronto com upstream:** Compatível com formato de saída do BusyBox `ping` e `iputils-ping`.

### Bloco de dados `PING_TARGET_PRESETS` (`src/core/helpers.js:L405-L470`) — Nota: S
- **O que faz e papel arquitetural:** Lista os 8 presets de destino de ping (`cloudflare`, `google`, `quad9`, `isp`, `cloudflare_v6`, `google_v6`, `quad9_v6`, `custom`) com IPs IPv4/IPv6 oficiais.
- **Chamadores reais e ordem:** `src/core/helpers.js:L510`, `src/modules/network.js:L2687,L2740,L2755`.
- **Auditoria de engenharia:** Endereços oficiais corretos (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`, `2606:4700:4700::1111`, `2001:4860:4860::8888`, `2620:fe::fe`).

### `getPingTargetInfo()` (`src/core/helpers.js:L471-L504`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o alvo de ping configurado priorizando UCI (`equipe_dashboard.main.ping_target`), com migração do legado `registro_br` -> `cloudflare` e sincronização/fallback em `localStorage`.
- **Contrato / forma correta de chamar:** `getPingTargetInfo(data)` -> `{ target: string, customIp: string }`.
- **Chamadores reais e ordem:** `src/modules/render.js:L309`, `src/modules/network.js:L92,L2628`, `src/modules/lifecycle.js:L313`.
- **Auditoria de engenharia:** Boa prioridade UCI > `localStorage` > `'cloudflare'`, com `try/catch` em `localStorage`. Observação: `customIp` recuperado de `localStorage` (`L496`) não passa por sanitização antes de chegar a `resolvePingTarget()` (ver `L6A-P2-05`).
- **Confronto com upstream:** Usa Web Storage API (`localStorage`) com fallback seguro para modo privado.

### `getPingTargetShortLabel()` (`src/core/helpers.js:L505-L512`) — Nota: S
- **O que faz e papel arquitetural:** Retorna rótulo curto para o botão/badge do destino de ping (usando `customIp` quando `target === 'custom'`).
- **Contrato / forma correta de chamar:** `getPingTargetShortLabel(target, customIp)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/render.js:L309`, `src/modules/network.js:L93,L2904`.
- **Auditoria de engenharia:** Pura; chamadores inserem via `textContent`/`E()` (sem XSS).
- **Confronto com upstream:** N/A (helper UI).

### `resolvePingTarget()` (`src/core/helpers.js:L513-L544`) — Nota: B
- **O que faz e papel arquitetural:** Traduz `target` (`cloudflare`, `google`, `quad9`, `*_v6`, `custom`, `isp`) para o endereço IP/host final a ser passado ao `/bin/ping` (em modo `isp`, tenta `ptpaddress` PPPoE -> gateway default -> `cfg.gateway` -> DNS da operadora -> `1.1.1.1`).
- **Contrato / forma correta de chamar:** `resolvePingTarget(target, customIp, live, cfg)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2763`, `src/modules/lifecycle.js:L336,L429`.
- **Auditoria de engenharia (`L6A-P2-05`):**
  - Em `L520`: `if (target === 'custom' && customIp && customIp.trim()) return customIp.trim();`. Não valida formato de IP/hostname nem rejeita strings iniciadas por `-`!
  - Como `lifecycle.js:L340,L433` e `network.js:L2767` invocam `fs.exec('/bin/ping', ['-c', '1', '-W', '2', '-I', bindTarget, pingTarget])` **sem separador `--`** (e `customIp` pode vir de `localStorage` via `getPingTargetInfo:L496`), um valor como `-f` ou `-s65000` é interpretado como flag pelo `/bin/ping` (argument injection, embora sem shell injection por ser `execv`).
  - A cascata `isp` (`L521-L542`) está bem construída (ignora `'0.0.0.0'` corretamente).
- **Confronto com upstream:** BusyBox `ping` analisa opções `getopt` em toda a linha de comando até `--`; RFC 1123/4291 para validação de host/IP.
- **Sugestão (`L6A-P2-05`):** Validar `customIp` em `L520` contra `/^[A-Za-z0-9][A-Za-z0-9.:-]{0,252}$/` (proibindo `-` inicial e espaços) e usar `'--'` antes de `pingTarget` nos chamadores de `/bin/ping`.

### `bigIcon()` (`src/core/helpers.js:L545`) — Nota: A
- **O que faz e papel arquitetural:** Cria um `<span class="ex-big-icon" aria-hidden="true">` preenchido com markup SVG via `innerHTML`.
- **Contrato / forma correta de chamar:** `bigIcon(svgHtml)` -> `HTMLSpanElement` (EXIGE literal SVG estático confiável).
- **Chamadores reais e ordem:** `src/modules/render.js:L558,L1504,L1505` (todos os 3 chamadores passam literais `<svg>` constantes; nenhum dado de usuário/rede).
- **Auditoria de engenharia:** Sem XSS explorável hoje (todos os chamadores são constantes literais verificadas). Uso de `span.innerHTML = svgHtml` constitui sink potencial caso futuros chamadores passem strings dinâmicas; `DOMParser` (`image/svg+xml`) ou construção via `E()` eliminaria o sink `innerHTML`.
- **Confronto com upstream:** LuCI `dom.create` / `E()` suporta nós SVG via `document.createElementNS`.
- **Sugestão:** Documentar explicitamente a exigência de SVG literal estático ou migrar para `DOMParser` / ícones SVG pré-definidos.

### `infoRow()` (`src/core/helpers.js:L546`) — Nota: S
- **O que faz e papel arquitetural:** Constrói uma linha chave/valor (`<div class="ex-row"><span>label</span><strong id="...">—</strong></div>`) com `E()`.
- **Contrato / forma correta de chamar:** `infoRow(label, id)` -> `HTMLDivElement`.
- **Chamadores reais e ordem:** 30 chamadas em `src/modules/render.js:L266,L289-L293` (+24).
- **Auditoria de engenharia:** 100% seguro contra XSS (usa `E()`).
- **Confronto com upstream:** Padrão idiomático `LuCI.dom` (`https://openwrt.github.io/luci/jsapi/luci/dom/`).

### `cidrMask()` (`src/core/helpers.js:L547-L556`) — Nota: S
- **O que faz e papel arquitetural:** Converte comprimento de prefixo IPv4 CIDR (`0..32`) para máscara decimal pontuada (ex.: `24` -> `'255.255.255.0'`).
- **Contrato / forma correta de chamar:** `cidrMask(bits)` -> `string` (`'—'` fora de `0..32` ou `NaN`).
- **Chamadores reais e ordem:** `src/modules/network.js:L100`.
- **Auditoria de engenharia:** Trata `0` (`'0.0.0.0'`), `32` (`'255.255.255.255'`), `NaN` (`!(NaN >= 0)` -> `'—'`) e evita armadilhas de bitshift de 32 bits em JS usando `Math.pow`.
- **Confronto com upstream:** RFC 4632 (CIDR IPv4).

### `wanGateway()` (`src/core/helpers.js:L557-L562`) — Nota: S
- **O que faz e papel arquitetural:** Extrai o `nexthop` da rota padrão IPv4 (ou primeira rota com `nexthop`) de uma interface `netifd`.
- **Contrato / forma correta de chamar:** `wanGateway(i)` -> `string` (fallback `'—'`).
- **Chamadores reais e ordem:** `src/modules/starlink.js:L19`, `src/modules/network.js:L100`, `src/modules/lifecycle.js:L990`.
- **Auditoria de engenharia:** Defensiva contra `i` ausente ou `route` não-array. Observação menor: em PPPoE onde `nexthop` é `'0.0.0.0'`, retorna `'0.0.0.0'` em vez de checar `ptpaddress` (ao contrário de `resolvePingTarget:L525`).
- **Confronto com upstream:** Formato `route` de `netifd` `network.interface.dump`.

### `wanDns()` (`src/core/helpers.js:L563-L568`) — Nota: S
- **O que faz e papel arquitetural:** Formata lista de servidores DNS ativos (ou `inactive['dns-server']`) de uma interface separados por `' • '`.
- **Contrato / forma correta de chamar:** `wanDns(i)` -> `string` (fallback `'—'`).
- **Chamadores reais e ordem:** `src/modules/network.js:L100`.
- **Auditoria de engenharia:** Suporta tanto chave hífen `dns-server` (`netifd`) quanto `dns_server`. Pura e segura.
- **Confronto com upstream:** Formato `netifd` `network.interface.dump`.

### `wanProtoLabel()` (`src/core/helpers.js:L569-L573`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia protocolo UCI/netifd (`dhcp`, `pppoe`, `static`, `qmi`, `mbim`, `ncm`, `wwan`, `none`) para descrição em português.
- **Contrato / forma correta de chamar:** `wanProtoLabel(i, cfg)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network.js:L100`.
- **Auditoria de engenharia:** Fallback seguro `proto.toUpperCase() || '—'`. (Nota menor: se `proto` for `'toString'`/`'constructor'`, lookup em objeto literal — improvável em protocolo netifd, mas `Object.prototype.hasOwnProperty.call` é boa prática.)
- **Confronto com upstream:** Protocolos padrão `netifd` OpenWrt.

### `metricCard()` (`src/core/helpers.js:L574-L579`) — Nota: S
- **O que faz e papel arquitetural:** Constrói card de métrica com ícone, rótulo, valor (`#valueId`) e subtítulo (`#hintId`) usando `E()`.
- **Contrato / forma correta de chamar:** `metricCard(icon, label, valueId, hintId, color)` -> `HTMLDivElement`.
- **Chamadores reais e ordem:** `src/modules/render.js:L592`.
- **Auditoria de engenharia:** Sem `innerHTML`; `color` vem de constante de tema no chamador.
- **Confronto com upstream:** Padrão `LuCI.dom` (`E()`).

### `assocMap()` (`src/core/helpers.js:L580-L620`) — Nota: C
- **O que faz e papel arquitetural:** Indexa estações Wi-Fi associadas (`iwinfo.assoclist`) por MAC em maiúsculas, inferindo banda (`2g`/`5g`/`6g`), `bandLabel`, `ssid` e `ifname`.
- **Contrato / forma correta de chamar:** `assocMap(groups)` (`Array<{ ifname, meta, results }>`) -> `Object<MAC, StationObj>`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2124`, `src/modules/devices.js:L5`, `src/modules/lifecycle.js:L510,L850`.
- **Auditoria de engenharia (`L6A-P1-05` — BUG COMPROVADO EM 6 GHz):**
  - Em `L606-L608`:
    ```js
    if (mhz >= 80 || isVht || (isHeWide && detectedBand !== '6g')) {
        detectedBand = (is6gMhz ? '6g' : '5g');
    }
    ```
  - **Mecanismo real:** Para qualquer cliente Wi-Fi 6E/7 conectado em **6 GHz** a **80 MHz** ou **160 MHz** (larguras padrão da banda 6 GHz), `meta.band` começa corretamente como `'6g'` (`L596`), mas `L606` avalia `mhz >= 80` como **`true`** (curto-circuitando antes de `detectedBand !== '6g'`) e `L607` executa `detectedBand = (is6gMhz ? '6g' : '5g')`. Como `is6gMhz` (`L593`) só é verdadeiro para `mhz === 320`, **todo cliente 6 GHz em 80/160 MHz é forçosamente sobrescrito para `'5g'`!**
  - Além disso, `L611-L615` muta os objetos `r` do array de entrada in-place (efeito colateral evitável com `Object.assign({}, r, ...)`).
- **Confronto com upstream:** IEEE 802.11ax-2021 (6 GHz opera em 20, 40, 80 e 160 MHz; 320 MHz só existe no 802.11be/Wi-Fi 7) e `rpcd-mod-iwinfo` `assoclist` (`rx.mhz` / `tx.mhz`).
- **Sugestão (`L6A-P1-05`):**
```js
// Antes (src/core/helpers.js:L606-L608)
if (mhz >= 80 || isVht || (isHeWide && detectedBand !== '6g')) {
	detectedBand = (is6gMhz ? '6g' : '5g');
}
// Depois
if (detectedBand !== '6g' && (mhz >= 80 || isVht || isHeWide)) {
	detectedBand = (is6gMhz ? '6g' : '5g');
}
```

### `friendlyMap()` (`src/core/helpers.js:L621-L625`) — Nota: S
- **O que faz e papel arquitetural:** Constrói mapa `MAC -> nome amigável` a partir de `/etc/config/equipe_devices`.
- **Contrato / forma correta de chamar:** `friendlyMap(config)` -> `Object<MAC, string>`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2103`, `src/modules/devices.js:L5`.
- **Auditoria de engenharia:** Normaliza MAC para maiúsculas, ignora entradas sem `mac` ou `name`. Pura e segura.
- **Confronto com upstream:** Consome saída UCI `equipe_devices`.

### `deviceLimitsMap()` (`src/core/helpers.js:L626-L641`) — Nota: S
- **O que faz e papel arquitetural:** Indexa limites de banda por dispositivo (`enabled`, `down`, `up`, `lanBypass`) por MAC em maiúsculas a partir de `equipe_devices`.
- **Contrato / forma correta de chamar:** `deviceLimitsMap(config)` -> `Object<MAC, {enabled, down, up, lanBypass}>`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L39`.
- **Auditoria de engenharia:** Padrão `lanBypass = true` quando ausente/vazio (`L636`); coerção numérica segura.
- **Confronto com upstream:** Modelo UCI `equipe_devices`.

### `deviceIpProtocolMap()` (`src/core/helpers.js:L642-L674`) — Nota: S
- **O que faz e papel arquitetural:** Determina o protocolo IP efetivo por MAC (`dual_stack`, `ipv4_only`, `ipv6_only`) combinando `equipe_devices`, modo global IPv6 (`selective` vs padrão) e tags `ark_v6only` em `/etc/config/dhcp` (`host`).
- **Contrato / forma correta de chamar:** `deviceIpProtocolMap(config, globalIpv6Mode, dhcpConfig)` -> `Object<MAC, string>`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L676`, `src/modules/devices.js:L41`.
- **Auditoria de engenharia:** Trata `h.tag` e `h.mac` tanto como arrays quanto strings separadas por espaço (compatibilidade entre `uci list` e `uci option` no `rpcd`). Pura e segura.
- **Confronto com upstream:** Compatível com `/etc/config/dhcp` seções `config host` (`dnsmasq` tags) no OpenWrt.

### `deviceIpv6Map()` (`src/core/helpers.js:L675-L682`) — Nota: S
- **O que faz e papel arquitetural:** Projeta `deviceIpProtocolMap()` para mapa booleano indicando se o dispositivo tem IPv6 habilitado (`dual_stack` ou `ipv6_only`).
- **Contrato / forma correta de chamar:** `deviceIpv6Map(config, globalIpv6Mode, dhcpConfig)` -> `Object<MAC, boolean>`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L42`.
- **Auditoria de engenharia:** Delegação limpa sem duplicar lógica.
- **Confronto com upstream:** N/A (projeção local).

### `deviceParentalMap()` (`src/core/helpers.js:L683-L699`) — Nota: S
- **O que faz e papel arquitetural:** Indexa configurações de controle parental por MAC (`mode`, `block`, `safesearch`, `blocked_services`) a partir de `equipe_devices`.
- **Contrato / forma correta de chamar:** `deviceParentalMap(config)` -> `Object<MAC, object>`.
- **Chamadores reais e ordem:** `src/modules/devices.js:L43`.
- **Auditoria de engenharia:** Normaliza MAC e booleanos UCI `'1'` com segurança.
- **Confronto com upstream:** Modelo UCI `equipe_devices`.

### `wifiConfig()` (`src/core/helpers.js:L700-L881`) — Nota: C
- **O que faz e papel arquitetural:** Consolida `/etc/config/wireless` em uma visão normalizada de rádios (`dev2g`/`dev5g`/`dev6g`, `r2g`/`r5g`/`r6g`, `has2g`/`has5g`/`has6g`), redes unificadas `main`/`guest`/`extras`, e flags `wpsEnabled`, `roamingEnabled`, `meshActive`, `txBalanced`.
- **Contrato / forma correta de chamar:** `wifiConfig(config)` -> `object`.
- **Chamadores reais e ordem:** 16 chamadas (`src/core/helpers.js:L970,L1062`, `src/modules/wifi.js:L4,L136,L369,L1046` +10).
- **Auditoria de engenharia (`L6A-P1-11`):**
  - Em `L736-L744`:
    ```js
    } else if (!dev2g) {
        dev2g = devList.find(function(k){ return k !== dev5g && k !== dev6g; }) || 'radio0';
    } else if (!dev5g) {
        dev5g = devList.find(function(k){ return k !== dev2g && k !== dev6g; }) || 'radio1';
    }
    ```
  - **Bug real de colisão de rádio:** em um roteador **single-band 5 GHz** (apenas `radio0` com `option band '5g'`) ou dual-band **5 GHz + 6 GHz** (`radio0`=`5g`, `radio1`=`6g`), `dev2g` é `null` após o loop; então `L741` não encontra rádio restante e aplica o fallback **`|| 'radio0'`**, fazendo **`dev2g === dev5g === 'radio0'`**! Como `v['radio0']['.type'] === 'wifi-device'` é verdadeiro, `L873` calcula `has2g = true` falsamente e `main2 = pick('lan', 'radio0', '2g')` seleciona o AP de 5 GHz como se fosse 2,4 GHz! O mesmo vale para `dev5g` caindo em `'radio1'` se `radio1` for `2g` ou `6g`.
  - Também há duplicação da detecção de banda entre `bandOfSection` (`L702-L711`) e o loop `L715-L728`.
- **Confronto com upstream:** OpenWrt UCI `/etc/config/wireless` (`wifi-device` `option band '2g'|'5g'|'6g'` em 21.02–25.12).
- **Sugestão (`L6A-P1-11`):** Não cair para `'radio0'`/`'radio1'` quando esse rádio já foi atribuído a outra banda (`dev2g` deve permanecer `null` se não houver rádio 2.4 GHz real):
```js
// Antes (src/core/helpers.js:L740-L744)
} else if (!dev2g) {
	dev2g = devList.find(function(k){ return k !== dev5g && k !== dev6g; }) || 'radio0';
} else if (!dev5g) {
	dev5g = devList.find(function(k){ return k !== dev2g && k !== dev6g; }) || 'radio1';
}
// Depois
} else if (!dev2g) {
	dev2g = devList.find(function(k){ return k !== dev5g && k !== dev6g; }) || null;
} else if (!dev5g) {
	dev5g = devList.find(function(k){ return k !== dev2g && k !== dev6g; }) || null;
}
```

### `bandOfSection()` (interna em `wifiConfig`) (`src/core/helpers.js:L702-L711`) — Nota: A
- **O que faz e papel arquitetural:** Infere a banda (`'2g'`, `'5g'`, `'6g'`, `''`) de uma seção `wifi-iface` olhando o `wifi-device` pai (`band`, `htmode`, `hwmode`, nome).
- **Contrato / forma correta de chamar:** `bandOfSection(section)` -> `'2g'|'5g'|'6g'|''`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L767,L837`.
- **Auditoria de engenharia:** Cobre corretamente opções `band` modernas (`2g`/`5g`/`6g`) e `hwmode` legadas (`11g`/`11a`/`11ac`/`11ng`). Observação menor: em `L706`, `ht.indexOf('160') >= 0` só é alcançado se `band` não começar com `'6'` (ok no OpenWrt, que sempre grava `band '6g'`).
- **Confronto com upstream:** OpenWrt UCI `wireless` (19.07 `hwmode` -> 21.02+ `band`).

### `pick()` (interna em `wifiConfig`) (`src/core/helpers.js:L746-L779`) — Nota: S
- **O que faz e papel arquitetural:** Seleciona a seção `wifi-iface` (`mode === 'ap'` com `ssid`) correspondente a `(network, targetDevice, targetBand)` com fallback por banda e por nome canônico (`default_<dev>` / `guest_<dev>`).
- **Contrato / forma correta de chamar:** `pick(network, targetDevice, targetBand)` -> `object`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L781` (6 chamadas para `main2`/`main5`/`main6`/`guest2`/`guest5`/`guest6`).
- **Auditoria de engenharia:** Trata `s.network` como string separada por espaço (nota: se `rpcd` retornar `s.network` como Array em `uci.get`, `String(['lan','guest'])` vira `'lan,guest'`, não `'lan guest'` — usar `Array.isArray(s.network) ? s.network : String(s.network || '').split(/\s+/)` como já feito em `wifiTopology:L980`!).
- **Confronto com upstream:** `rpcd/uci.c` serializa `list network` como JSON Array e `option network` como string.
- **Sugestão:** Em `L752` e `L765`, suportar `Array.isArray(s.network)` como em `L980`.

### `mergeWifi()` (interna em `wifiConfig`) (`src/core/helpers.js:L782-L822`) — Nota: A
- **O que faz e papel arquitetural:** Combina até 3 seções `wifi-iface` (2.4 GHz `a`, 5 GHz `b`, 6 GHz `c`) em um objeto lógico de rede (`main`, `guest` ou extra), consolidando `disabled`, `encryption`, `split`, `hidden` e `has2g/5g/6g`.
- **Contrato / forma correta de chamar:** `mergeWifi(a, b, id, kindLabel, c)` -> `object`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L844,L855,L856`.
- **Auditoria de engenharia:** Boa consolidação tri-band. Observação menor: em `L815`, `out.split = !!(out.ssid2 && out.ssid5 && out.ssid2 !== out.ssid5)` ignora diferença de SSID em 6 GHz (`out.ssid6`), e em `L813`, `out.splitEnc` também ignora `c.encryption`.
- **Confronto com upstream:** OpenWrt UCI `wireless` (WPA3/SAE obrigatório em 6 GHz -> `L812` default `'sae'` está alinhado ao IEEE 802.11ax 6 GHz!).

### `getWifiRuntimeState()` (`src/core/helpers.js:L882-L953`) — Nota: C
- **O que faz e papel arquitetural:** Calcula o estado operacional exibido no pill/toggle de um card Wi-Fi (`active`, `disabled`, `starting`, `error`) cruzando configuração UCI da rede `cfg` com `network.wireless.status`.
- **Contrato / forma correta de chamar:** `getWifiRuntimeState(cfg, wirelessConfig, wirelessStatus)` -> `{ state, label, pillClass, checked, error? }`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L13,L18,L24`, `src/modules/render.js:L145`.
- **Auditoria de engenharia (`L6A-P1-06` — 3 BUGS REAIS):**
  1. **Ignora 6 GHz no matching (`L912-L913`):** embora `L901` adicione `dev6 = cfg.dev6` a `relevantRadios`, `L912` checa apenas `cfg.sec2`/`cfg.sec5` (falta `cfg.sec6`) e `L913` checa apenas `cfg.ssid`/`cfg.ssid2`/`cfg.ssid5` (falta `cfg.ssid6`).
  2. **Matching cruzado de `default_` e `guest_` (`L912`):** `sec === ('default_' + rName) || sec === ('guest_' + rName)` dispara para **qualquer** `cfg` (inclusive se `cfg` for `guest` e `default_radio0` estiver UP, ou se `cfg` for uma rede `extra` cujas VIFs caíram!).
  3. **`anyRadioUp` mascara falha de VIF (`L938`):** `if (anyIfaceUp || (anyRadioUp && !driverFailed))` retorna `'ATIVA'` sempre que o rádio estiver UP, mesmo se o VIF específico (`guest` ou extra) não tiver sido criado pelo `hostapd`!
  4. Parâmetro `wirelessConfig` (`L882`) não é utilizado.
- **Confronto com upstream:** Estrutura `network.wireless.status` do `netifd` (`{ radio0: { up: true, pending: false, retry_setup_failed: false, interfaces: [ { section: "default_radio0", ifname: "phy0-ap0", config: { ssid: "..." } } ] } }`).
- **Sugestão (`L6A-P1-06`):**
```js
// Antes (src/core/helpers.js:L912-L914, L938)
const matchSec = sec && (sec === cfg.sec2 || sec === cfg.sec5 || sec === cfg.id || sec === ('default_' + rName) || sec === ('guest_' + rName));
const matchSsid = ifc.config && (ifc.config.ssid === cfg.ssid || ifc.config.ssid === cfg.ssid2 || ifc.config.ssid === cfg.ssid5);
if ((matchSec || matchSsid) && ifc.ifname) anyIfaceUp = true;
...
if (anyIfaceUp || (anyRadioUp && !driverFailed)) {

// Depois
const matchSec = sec && (
	sec === cfg.sec2 || sec === cfg.sec5 || sec === cfg.sec6 || sec === cfg.id ||
	(cfg.id === 'main' && sec === ('default_' + rName)) ||
	(cfg.id === 'guest' && sec === ('guest_' + rName))
);
const matchSsid = ifc.config && ifc.config.ssid && (
	ifc.config.ssid === cfg.ssid || ifc.config.ssid === cfg.ssid2 ||
	ifc.config.ssid === cfg.ssid5 || ifc.config.ssid === cfg.ssid6
);
if ((matchSec || matchSsid) && ifc.ifname) anyIfaceUp = true;
...
if (anyIfaceUp) {
```

### `wifiBand()` (`src/core/helpers.js:L954-L960`) — Nota: S
- **O que faz e papel arquitetural:** Determina a banda (`'6g'`, `'2g'`, `'5g'`, `''`) de um objeto de rádio retornado por `network.wireless.status`.
- **Contrato / forma correta de chamar:** `wifiBand(radioName, radio)` -> `string`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L998`.
- **Auditoria de engenharia:** Cobre `radio.config.band`, `hwmode`, `htmode` e nome do rádio; pura e segura.
- **Confronto com upstream:** Formato `network.wireless.status` do `netifd`.

### `wifiTopology()` (`src/core/helpers.js:L961-L1049`) — Nota: B
- **O que faz e papel arquitetural:** Mapeia interfaces de AP ativas em `mainIfnames`, `guestIfnames`, `ifaceMeta` e interfaces alvo para `survey`/`scan` (`survey2`, `survey5`, `scan2`, `scan5`), combinando `network.wireless.status` com fallback UCI e nomes legados (`wlan0`/`phy0-ap0`).
- **Contrato / forma correta de chamar:** `wifiTopology(status, wirelessUci)` -> `object`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L1328,L3004`, `src/modules/lifecycle.js:L311,L399`.
- **Auditoria de engenharia (`L6A-P2-08`):**
  1. `L971-L972`: `if (w.r2g && w.r2g.ssid)` / `w.r5g.ssid` são código morto (`wifi-device` no OpenWrt não tem `ssid`, e `L973-L974` sobrescrevem logo abaixo).
  2. `L1012`: `fallbackSsid = isGuest ? ... : (band === '5g' ? uciMeta['5g_main'] : uciMeta['2g_main'])` — para banda `'6g'` sem `cfg.ssid`, usa o SSID de `2g_main` em vez de `w.main.ssid6`; também não popula `survey6`/`scan6`.
  3. Boa compatibilidade dupla entre nomenclatura moderna `phy0-ap0` (OpenWrt 23.05+/24.10/25.12) e legada `wlan0` (19.07–22.03).
- **Confronto com upstream:** `openwrt/openwrt` `mac80211.sh`/`mac80211.uc` (transição `wlan0` -> `phy0-ap0` em 23.05+).
- **Sugestão (`L6A-P2-08`):** Remover `L971-L972` e incluir `6g_main` + `survey6`/`scan6`:
```js
// Antes (src/core/helpers.js:L962,L971-L975,L1012,L1022-L1023)
const topo={ mainIfnames:[], guestIfnames:[], ifaceMeta:{}, survey2:'phy0-ap0', survey5:'phy1-ap0', scan2:'phy0-ap0', scan5:'phy1-ap0', dynamic:false };
...
if (w.r2g && w.r2g.ssid) uciMeta['2g_main'] = w.r2g.ssid;
if (w.r5g && w.r5g.ssid) uciMeta['5g_main'] = w.r5g.ssid;
if (w.main && w.main.ssid2) uciMeta['2g_main'] = w.main.ssid2;
if (w.main && w.main.ssid5) uciMeta['5g_main'] = w.main.ssid5;
...
const fallbackSsid = isGuest ? (uciMeta['guest'] || '') : (band === '5g' ? (uciMeta['5g_main'] || '') : (uciMeta['2g_main'] || ''));
...
if (firstAp && band === '2g') topo.survey2=topo.scan2=firstAp;
if (firstAp && band === '5g') topo.survey5=topo.scan5=firstAp;

// Depois
const topo={ mainIfnames:[], guestIfnames:[], ifaceMeta:{}, survey2:'phy0-ap0', survey5:'phy1-ap0', survey6:'', scan2:'phy0-ap0', scan5:'phy1-ap0', scan6:'', dynamic:false };
...
if (w.main && w.main.ssid2) uciMeta['2g_main'] = w.main.ssid2;
if (w.main && w.main.ssid5) uciMeta['5g_main'] = w.main.ssid5;
if (w.main && w.main.ssid6) uciMeta['6g_main'] = w.main.ssid6;
...
const fallbackSsid = isGuest ? (uciMeta['guest'] || '') : (band === '6g' ? (uciMeta['6g_main'] || '') : (band === '5g' ? (uciMeta['5g_main'] || '') : (uciMeta['2g_main'] || '')));
...
if (firstAp && band === '2g') topo.survey2=topo.scan2=firstAp;
if (firstAp && band === '5g') topo.survey5=topo.scan5=firstAp;
if (firstAp && band === '6g') topo.survey6=topo.scan6=firstAp;
```

### `isWifiNoscanActive()` (`src/core/helpers.js:L1050-L1060`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se um rádio está configurado em largura 40 MHz com override de coexistência OBSS (`noscan` ou `disablecoext` verdadeiro).
- **Contrato / forma correta de chamar:** `isWifiNoscanActive(radioObj)` -> `boolean`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1139`.
- **Auditoria de engenharia:** Regex `/(?:^|[^0-9])40(?:$|[^0-9])/` casa `HT40`, `HT40+`, `HT40-`, `HE40`, `EHT40` sem falso positivo em `140` ou `400`.
- **Confronto com upstream:** Opção UCI `wireless.<radio>.noscan` (`openwrt` `hostapd.sh`/`mac80211.uc`).

### `isTruthyFlag()` (interna em `isWifiNoscanActive`) (`src/core/helpers.js:L1054-L1058`) — Nota: S
- **O que faz e papel arquitetural:** Normaliza representações UCI/JSON de flag booleana verdadeira (`true`, `1`, `'1'`, `'true'`, `'yes'`, `'on'`).
- **Contrato / forma correta de chamar:** `isTruthyFlag(v)` -> `boolean`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1059`.
- **Auditoria de engenharia:** Cobre todos os valores verdadeiros aceitos por `config_get_bool` no `/lib/functions.sh` do OpenWrt (`1`, `on`, `true`, `yes` — falta apenas `enabled`, irrelevante para `noscan`).
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/lib/functions.sh` (`config_get_bool`).

### `resolveBandLiveApIfname()` (`src/core/helpers.js:L1061-L1103`) — Nota: S
- **O que faz e papel arquitetural:** Descobre o `ifname` AP ativo real de uma banda (`2g`/`5g`/`6g`) para consulta `iwinfo.info`, reportando `{ hasHw, radioUp, pending, ifname }`.
- **Contrato / forma correta de chamar:** `resolveBandLiveApIfname(band, wirelessConfig, wirelessStatus)` -> `{ hasHw, radioUp, pending, ifname }`.
- **Chamadores reais e ordem:** 13 chamadas (`src/modules/wifi.js:L37,L38,L46,L1465-L1467`, `src/modules/lifecycle.js:L344-L345` +5).
- **Auditoria de engenharia:** Trata rádio desabilitado no UCI, `retry_setup_failed`, `pending` (DFS/CAC) e fallback para `sec.ifname` explícito no UCI. (Herda apenas o risco de `dev2g` colidido em roteadores single-band 5 GHz vindo de `wifiConfig()` — `L6A-P1-11`.)
- **Confronto com upstream:** Compatível com `network.wireless.status` do `netifd`.

### `parseLiveAirWidth()` (`src/core/helpers.js:L1104-L1134`) — Nota: S
- **O que faz e papel arquitetural:** Interpreta a largura real de canal negociada no ar a partir da resposta de `iwinfo.info` (`channel`, `frequency`, `bssid`, `htmode`, `center_chan1`, `center_chan2`), detectando recuo OBSS para 20 MHz quando `center_chan1 === channel && center_chan2 === 0`.
- **Contrato / forma correta de chamar:** `parseLiveAirWidth(iwInfoObj, band)` -> `{ active, widthMhz, htmode, channel, center1 }`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1141`.
- **Auditoria de engenharia:** Lógica excelente e fisicamente precisa: em 802.11, somente canais de 20 MHz têm `center_chan1 === primary_channel` (40 MHz tem `|c1 - ch| === 2`, 80 MHz tem `±2`/`±6`, 160 MHz tem `±2/±6/±10/±14`). Trata `NOHT` e `VHT80+80` corretamente.
- **Confronto com upstream:** `openwrt/rpcd/master/iwinfo.c:L339-L344` (`channel`, `center_chan1`, `center_chan2`, `frequency`, `htmode`).

### `describeBandWidthRuntime()` (`src/core/helpers.js:L1135-L1199`) — Nota: S
- **O que faz e papel arquitetural:** Compara largura configurada no UCI (`htmode` + `noscan`) com a largura real negociada no ar (`parseLiveAirWidth`), produzindo texto de card e badge diagnóstico (incluindo recuo OBSS, limitação por driver/regulatório ou CAC/DFS).
- **Contrato / forma correta de chamar:** `describeBandWidthRuntime(band, radioUci, iwInfoObj, liveState)` -> `{ uciHt, uciWidth, noscanActive, selectedWidth2g, air, cardModeText, modalBadgeClass, modalBadgeText }`.
- **Chamadores reais e ordem:** 9 chamadas em `src/modules/wifi.js:L39,L40,L47,L1468-L1470` (+3).
- **Auditoria de engenharia:** Cobre todos os 5 cenários de 2,4 GHz, divergência em 5/6 GHz, rádio `pending` (DFS/CAC) e rádio desligado; sem XSS (retorna texto puro).
- **Confronto com upstream:** Alinhado ao comportamento real de `hostapd` (coexistência 20/40 MHz IEEE 802.11n OBSS scan e `noscan`).

### `speedifyModeLabel()` (`src/core/helpers.js:L1200-L1202`) — Nota: S
- **O que faz e papel arquitetural:** Traduz modo de bonding do Speedify (`speed`, `streaming`, `redundant`) para rótulo em português.
- **Contrato / forma correta de chamar:** `speedifyModeLabel(mode)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/speedify.js:L480`, `src/modules/lifecycle.js:L760`.
- **Auditoria de engenharia:** Pura, fallback seguro `mode || '—'`.
- **Confronto com upstream:** Modos oficiais do `speedify_cli`.

### `trafficMap()` (`src/core/helpers.js:L1203-L1215`) — Nota: S
- **O que faz e papel arquitetural:** Agrega bytes RX/TX por endereço MAC a partir da saída JSON tabular (`{ columns, data }`) de `/usr/libexec/nlbwmon-action download`.
- **Contrato / forma correta de chamar:** `trafficMap(report)` -> `Object<MAC, {rx, tx}>`.
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L509`.
- **Auditoria de engenharia:** Ignora entradas nulas e MAC zerado `00:00:00:00:00:00`; acumula múltiplas linhas (IPv4 + IPv6) para o mesmo MAC.
- **Confronto com upstream:** Formato JSON de `nlbw -c json` (`nlbwmon-action download`).

### `surveyInfo()` (`src/core/helpers.js:L1216-L1225`) — Nota: C
- **O que faz e papel arquitetural:** Extrai ruído (`dBm`), ocupação de canal (`%`) e número do canal a partir do retorno de `iwinfo.survey`.
- **Contrato / forma correta de chamar:** `surveyInfo(s)` -> `{ noise: number, busy: number, channel: number|null }`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L5,L137`.
- **Auditoria de engenharia (`L6A-P1-08` — DOIS BUGS COMPROVADOS CONTRA UPSTREAM):**
  1. **Campo `in_use` inexistente em `rpcd-mod-iwinfo` (`L1217`):** `active = rows.find(function(x) { return x && x.in_use; }) || rows[0] || {};`. No código upstream de `openwrt/iwinfo` (`include/iwinfo.h:L280-L288` e `iwinfo_nl80211.c:L2211-L2241`) e `openwrt/rpcd` (`iwinfo.c:L605-L646`), `struct iwinfo_survey_entry` **não possui campo `in_use`** e `rpc_iwinfo_survey` emite apenas `mhz`, `noise`, `active_time`, `busy_time`, `busy_time_ext`, `rx_time`, `tx_time`. Logo `rows.find(x => x.in_use)` **sempre falha** em OpenWrt stock e seleciona `rows[0]` (normalmente o primeiro canal do dump `NLM_F_DUMP`, ex.: 2412 MHz / canal 1 ou 5180 MHz / canal 36 — que pode nem ser o canal operacional atual e até ter `active_time = 0`!).
  2. **Fórmula incorreta para 6 GHz canal 2 (`L1223`):** `else if (mhz >= 5925 && mhz <= 7125) channel = Math.round((mhz - 5950) / 5);`. Para **5935 MHz** (canal 2 da banda 6 GHz no IEEE 802.11ax e Linux kernel `v6.12` `net/wireless/util.c:L150-L151`), `(5935 - 5950) / 5` retorna **`-3`**! (E para `5925..5945` gera números negativos.)
  3. **Acerto confirmado:** a conversão `noise > 127 ? noise - 256 : noise` (`L1224`) está **correta** porque `e->noise` é `uint8_t` enviado como `u32` em `rpcd/iwinfo.c:L630` (ex.: `161` -> `-95 dBm`), embora quando `active.noise` é `undefined` (`rows` vazio), `Number(undefined)` retorne `NaN`.
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/iwinfo/master/include/iwinfo.h` (`L280-L288`) e `iwinfo_nl80211.c` (`L2211-L2241`).
  - `https://raw.githubusercontent.com/openwrt/rpcd/master/iwinfo.c` (`L605-L646`).
  - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/wireless/util.c` (`L136-L159`, `ieee80211_freq_khz_to_channel`: `if (freq == 5935) return 2;`).
- **Sugestão (`L6A-P1-08`):** Aceitar `activeMhz` opcional (vindo de `iwinfo.info.frequency`) com fallback para a entrada com maior `active_time`, tratar `mhz === 5935` -> canal `2` e `mhz >= 5955`, e retornar `null` para `noise` se `!isFinite(noise)`:
```js
// Antes (src/core/helpers.js:L1216-L1225)
function surveyInfo(s) {
	const rows = (s && s.results) || [], active = rows.find(function(x) { return x && x.in_use; }) || rows[0] || {};
	...
	else if (mhz >= 5925 && mhz <= 7125) channel = Math.round((mhz - 5950) / 5);
	return { noise: noise > 127 ? noise - 256 : noise, busy: time > 0 ? busy * 100 / time : 0, channel: channel };
}
// Depois
function surveyInfo(s, activeMhz) {
	const rows = (s && s.results) || [];
	const active = (activeMhz && rows.find(function(x) { return x && Number(x.mhz) === Number(activeMhz); })) ||
		rows.find(function(x) { return x && x.in_use; }) ||
		rows.reduce(function(best, x) { return (x && Number(x.active_time) > Number((best && best.active_time) || 0)) ? x : best; }, null) ||
		rows[0] || {};
	const rawNoise = active.noise != null ? Number(active.noise) : NaN;
	const busy = Number(active.busy_time) || 0, time = Number(active.active_time) || 0, mhz = Number(active.mhz) || 0;
	let channel = null;
	if (mhz === 2484) channel = 14;
	else if (mhz >= 2412 && mhz <= 2472) channel = Math.round((mhz - 2407) / 5);
	else if (mhz >= 5000 && mhz < 5925) channel = Math.round((mhz - 5000) / 5);
	else if (mhz === 5935) channel = 2;
	else if (mhz >= 5955 && mhz <= 7125) channel = Math.round((mhz - 5950) / 5);
	return { noise: isFinite(rawNoise) ? (rawNoise > 127 ? rawNoise - 256 : rawNoise) : null, busy: time > 0 ? busy * 100 / time : 0, channel: channel };
}
```

### `prefix24()` (`src/core/helpers.js:L1226-L1229`) — Nota: S
- **O que faz e papel arquitetural:** Extrai o prefixo `/24` (`'A.B.C.'`) de um endereço IPv4.
- **Contrato / forma correta de chamar:** `prefix24(ip)` -> `string` (vazio se não casar IPv4).
- **Chamadores reais e ordem:** `src/core/helpers.js:L1230,L1231`, `src/modules/devices.js:L7`, `src/modules/lifecycle.js:L849`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** N/A (helper IPv4).

### `dhcpStartSuggestion()` (`src/core/helpers.js:L1230`) — Nota: S
- **O que faz e papel arquitetural:** Sugere IP inicial do pool DHCP (`<prefix24>10`).
- **Contrato / forma correta de chamar:** `dhcpStartSuggestion(ip)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L691`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** Helper de UX para `/etc/config/dhcp`.

### `dhcpEndSuggestion()` (`src/core/helpers.js:L1231`) — Nota: S
- **O que faz e papel arquitetural:** Sugere IP final do pool DHCP (`<prefix24>254`).
- **Contrato / forma correta de chamar:** `dhcpEndSuggestion(ip)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L691`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** Helper de UX para `/etc/config/dhcp`.

### `currentChannelValue()` (`src/core/helpers.js:L1232-L1236`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o canal configurado em UCI (se não for `'auto'`) ou o canal detectado no `survey`.
- **Contrato / forma correta de chamar:** `currentChannelValue(configured, survey)` -> `string`.
- **Chamadores reais e ordem:** `src/modules/wifi.js:L143,L144,L145`.
- **Auditoria de engenharia:** Pura; nota que a acurácia quando `configured === 'auto'` depende de `surveyInfo()` (`L6A-P1-08`).
- **Confronto com upstream:** N/A.

### `getCookie()` (`src/core/helpers.js:L1238-L1246`) — Nota: S
- **O que faz e papel arquitetural:** Lê e decodifica (`decodeURIComponent`) um cookie pelo nome a partir de `document.cookie`.
- **Contrato / forma correta de chamar:** `getCookie(name)` -> `string | null`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1336,L1372`.
- **Auditoria de engenharia:** Escapa metacaracteres de regex em `name` (`L1241`), trata `decodeURIComponent` inválido em `try/catch` e verifica `typeof document !== 'undefined'`.
- **Confronto com upstream:** RFC 6265 / Web `Document.cookie`.

### `setCookie()` (`src/core/helpers.js:L1248-L1254`) — Nota: B
- **O que faz e papel arquitetural:** Grava cookie em `path=/; SameSite=Lax` com `max-age` padrão de 1 ano.
- **Contrato / forma correta de chamar:** `setCookie(name, val, maxAgeSeconds)`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1379` (somente estado visual `ark_card_states`, sem credenciais).
- **Auditoria de engenharia (`L6A-P2-06`):**
  1. Em `L1252`, não adiciona `; Secure` quando `window.location.protocol === 'https:'`.
  2. Em `L1251`, `const maxAge = maxAgeSeconds || 31536000;` converte `maxAgeSeconds === 0` (usado para expirar cookie) em 1 ano.
- **Confronto com upstream:** RFC 6265bis (`SameSite=Lax`, `Secure` sob HTTPS).
- **Sugestão (`L6A-P2-06`):**
```js
const maxAge = (maxAgeSeconds != null) ? Number(maxAgeSeconds) : 31536000;
const sec = (typeof window !== 'undefined' && window.location && window.location.protocol === 'https:') ? '; Secure' : '';
document.cookie = name + '=' + encodeURIComponent(val) + '; max-age=' + maxAge + '; path=/; SameSite=Lax' + sec;
```

### `parseCardStatesString()` (`src/core/helpers.js:L1260-L1275`) — Nota: S
- **O que faz e papel arquitetural:** Faz parsing da string serializada `cardA:1,cardB:0` (UCI/cookie) para dicionário `{ cardA: 1, cardB: 0 }`.
- **Contrato / forma correta de chamar:** `parseCardStatesString(str)` -> `Object<string, 0|1>`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1294,L1338,L1373`.
- **Auditoria de engenharia:** Valida tipo string, ignora pares malformados. (Opcionalmente ignorar chaves `__proto__`/`constructor`/`prototype` por defesa em profundidade.)
- **Confronto com upstream:** Formato próprio ARK Router (`equipe_dashboard.main.card_states`).

### `serializeCardStates()` (`src/core/helpers.js:L1277-L1286`) — Nota: S
- **O que faz e papel arquitetural:** Serializa dicionário `{ cardId: 0|1 }` para string compacta `cardA:1,cardB:0`.
- **Contrato / forma correta de chamar:** `serializeCardStates(obj)` -> `string`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1378`.
- **Auditoria de engenharia:** Usa corretamente `Object.prototype.hasOwnProperty.call(obj, k)` (`L1281`). Pura e segura.
- **Confronto com upstream:** Formato próprio ARK Router.

### `initCardStatesFromUci()` (`src/core/helpers.js:L1288-L1303`) — Nota: S
- **O que faz e papel arquitetural:** Carrega o estado inicial de expansão dos accordions (`equipe_dashboard.main.card_states`) no cache em memória `_arkCardStatesCache`, sem sobrescrever alterações locais já registradas na sessão.
- **Contrato / forma correta de chamar:** `initCardStatesFromUci(equipeDashboardConfig)`.
- **Chamadores reais e ordem:** `src/modules/render.js:L6`.
- **Auditoria de engenharia:** Protegida por `try/catch`; preserva preferência mais recente já em `_arkCardStatesCache`.
- **Confronto com upstream:** Consome UCI `equipe_dashboard.main.card_states`.

### `getCardAccordionState()` (`src/core/helpers.js:L1305-L1353`) — Nota: S
- **O que faz e papel arquitetural:** Resolve o estado de expansão de um card na cascata: cache em memória (populável do UCI) -> `localStorage` chave individual -> `localStorage` bulk -> cookie `ark_card_states` -> `defaultActive`.
- **Contrato / forma correta de chamar:** `getCardAccordionState(cardId, defaultActive)` -> `{ isExpanded: boolean, hasUserPreference: boolean }`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1408`.
- **Auditoria de engenharia:** Cobre falhas de `localStorage` e JSON corrompido com `try/catch`, retro-hidrata `_arkCardStatesCache` e `localStorage`.
- **Confronto com upstream:** Web Storage + Cookies.

### `saveCardAccordionState()` (`src/core/helpers.js:L1355-L1398`) — Nota: C
- **O que faz e papel arquitetural:** Persiste o estado expandido/recolhido de um card em memória, `localStorage`, cookie `ark_card_states` e via RPC debounced `card-state-save` no UCI do roteador.
- **Contrato / forma correta de chamar:** `saveCardAccordionState(cardId, isExpanded)`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1467`.
- **Auditoria de engenharia (`L6A-P1-09` — PERDA DE SALVAMENTO EM UCI + DESGASTE DE FLASH):**
  1. Em `L1384-L1396`, usa um **único timer global** `_saveCardStateTimer` (`L1258`) que agenda `saveTask` enviando **somente o último `(cardId, val)`** (`['card-state-save', cardId, val ? '1' : '0']`). Se o usuário abrir/fechar Card A e, dentro de 300 ms, abrir/fechar Card B, `window.clearTimeout(_saveCardStateTimer)` **cancela a gravação de Card A no UCI** e grava apenas Card B!
  2. O backend `root/usr/lib/ark/modules/ezsetup.sh:L2785-L2786` **já suporta salvamento em lote** (`['card-state-save', serialized]` onde `serialized` é `k1:v1,k2:v2`), e a própria `saveCardAccordionState` já calculou `serialized` na `L1378`! Basta enviar `serialized` no `saveTask` (com debounce maior, ex. 1500 ms, o que também reduz escritas `uci commit` na Flash SPI NOR de 16 MB em `ezsetup.sh:L2810`!).
- **Confronto com upstream:** Boas práticas OpenWrt para Flash SPI NOR (`16 MB` JFFS2/overlayfs — evitar commits UCI frequentes para estado puramente cosmético de UI).
- **Sugestão (`L6A-P1-09`):**
```js
// Antes (src/core/helpers.js:L1387-L1396)
const saveTask = function() {
	try {
		fs.exec('/usr/sbin/equipe-dashboard-control', ['card-state-save', cardId, val ? '1' : '0']).catch(function() {});
	} catch(e) {}
};
if (typeof window !== 'undefined' && typeof window.setTimeout === 'function') {
	_saveCardStateTimer = window.setTimeout(saveTask, 300);
}

// Depois (envia estado agregado de todos os cards alterados e aumenta debounce contra flash wear)
const saveTask = function() {
	try {
		const payload = serializeCardStates(_arkCardStatesCache);
		if (payload) {
			fs.exec('/usr/sbin/equipe-dashboard-control', ['card-state-save', payload]).catch(function() {});
		}
	} catch(e) {}
};
if (typeof window !== 'undefined' && typeof window.setTimeout === 'function') {
	_saveCardStateTimer = window.setTimeout(saveTask, 1500);
}
```

### `saveTask()` (interna em `saveCardAccordionState`) (`src/core/helpers.js:L1387-L1391`) — Nota: C
- **O que faz e papel arquitetural:** Dispara em segundo plano `fs.exec('/usr/sbin/equipe-dashboard-control', ['card-state-save', cardId, val ? '1' : '0'])`, silenciando rejeições.
- **Contrato / forma correta de chamar:** Invocada por `setTimeout(saveTask, 300)` ou diretamente fora de browser (`L1395`).
- **Chamadores reais e ordem:** `src/core/helpers.js:L1393,L1395`.
- **Auditoria de engenharia (`L6A-P1-09`):** Fecha sobre apenas o último `cardId`/`val` em vez de `serializeCardStates(_arkCardStatesCache)`, causando descarte de alterações anteriores dentro da janela de 300 ms.
- **Confronto com upstream:** `ezsetup.sh:L2785` aceita bulk `cardA:1,cardB:0`.
- **Sugestão (`L6A-P1-09`):** Enviar `serializeCardStates(_arkCardStatesCache)` conforme mostrado em `saveCardAccordionState()`.

### `setupCardAccordion()` (`src/core/helpers.js:L1400-L1500`) — Nota: S
- **O que faz e papel arquitetural:** Inicializa o comportamento acessível de accordion (`aria-expanded`, `aria-hidden`, classes `is-expanded`/`is-collapsed`, clique no cabeçalho e no botão) com persistência de estado por `cardId`.
- **Contrato / forma correta de chamar:** `setupCardAccordion({ id, cardEl, titleEl, bodyEl, isActive, onToggle })` -> `{ expandBtn, applyState, toggle, isExpanded, updateActiveState }`.
- **Chamadores reais e ordem:** 18 chamadas (`adblock.js`, `system.js`, `netwatch.js`, `render.js`, `vpn.js`, `doctor_perf.js`).
- **Auditoria de engenharia:** Acessibilidade correta (`aria-expanded`, `aria-label`, `aria-hidden`), ignora cliques em controles internos do cabeçalho (`L1480`), usa `textContent` (sem XSS). Listeners são anexados aos próprios elementos do card (liberados com o DOM, sem vazamento).
- **Confronto com upstream:** Padrão WAI-ARIA Accordion + `LuCI.dom` (`E()`).

### `applyState()` (interna em `setupCardAccordion`) (`src/core/helpers.js:L1424-L1462`) — Nota: S
- **O que faz e papel arquitetural:** Aplica visual e semanticamente (`aria-expanded`, `aria-hidden`, classes) o estado expandido/recolhido e dispara callback `onToggle(isExpanded, userInitiated)`.
- **Contrato / forma correta de chamar:** `applyState(expanded, userInitiated)`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1468,L1487,L1491,L1496`.
- **Auditoria de engenharia:** Defensiva contra elementos ausentes e erros em `onToggle` (`try/catch`).
- **Confronto com upstream:** WAI-ARIA `aria-expanded` / `aria-hidden`.

### `toggle()` (interna em `setupCardAccordion`) (`src/core/helpers.js:L1464-L1469`) — Nota: S
- **O que faz e papel arquitetural:** Inverte `isExpanded`, marca `hasSavedState = true`, persiste via `saveCardAccordionState` e aplica o novo estado.
- **Contrato / forma correta de chamar:** `toggle()`.
- **Chamadores reais e ordem:** `src/core/helpers.js:L1474,L1483,L1492`.
- **Auditoria de engenharia:** Limpa e determinística.
- **Confronto com upstream:** N/A.

### `isExpanded()` (método retornado por `setupCardAccordion`) (`src/core/helpers.js:L1493`) — Nota: S
- **O que faz e papel arquitetural:** Getter que retorna o booleano atual de expansão do accordion.
- **Contrato / forma correta de chamar:** `accordion.isExpanded()` -> `boolean`.
- **Chamadores reais e ordem:** Consumido via handle retornado por `setupCardAccordion`.
- **Auditoria de engenharia:** Pura e segura.
- **Confronto com upstream:** N/A.

### `updateActiveState()` (método retornado por `setupCardAccordion`) (`src/core/helpers.js:L1494-L1498`) — Nota: S
- **O que faz e papel arquitetural:** Atualiza o estado expandido do card conforme atividade do recurso apenas se o usuário ainda não salvou preferência manual (`!hasSavedState`).
- **Contrato / forma correta de chamar:** `accordion.updateActiveState(newActive)`.
- **Chamadores reais e ordem:** `src/modules/system.js:L1634,L1996`.
- **Auditoria de engenharia:** Respeita preferência explícita do usuário sem sobrescrevê-la durante polling.
- **Confronto com upstream:** N/A.

### `withButtonFeedback()` (`src/core/helpers.js:L1502-L1544`) — Nota: C
- **O que faz e papel arquitetural:** Envolve uma ação assíncrona de botão exibindo spinner inline, estado de sucesso ou erro e restaurando `origHtml` após `1.5 s` / `2.5 s`.
- **Contrato / forma correta de chamar:** `withButtonFeedback(button, actionFn, options)` -> `Promise<any>`.
- **Chamadores reais e ordem:** **0 chamadores** em `src/`, `root/` ou `tests/` (**função morta** no core compartilhado).
- **Auditoria de engenharia (`L6A-P1-02` — SINK XSS LATENTE EM `innerHTML`):**
  - Em `L1506` + `L1511`:
    ```js
    const loadingText = options.loadingText || (button.textContent.trim() + '…');
    ...
    button.innerHTML = '<span class="ex-spinner-inline"></span> ' + loadingText;
    ```
  - **Mecanismo real:** `button.textContent.trim()` lê texto **decodificado** do botão (que pode ter sido inserido com segurança via `E()`/`textContent`, por exemplo contendo um SSID ou hostname DHCP malicioso como `Rede <img src=x onerror=alert(1)>`) e o re-injeta **sem escape em `button.innerHTML`**, convertendo texto seguro em XSS! O mesmo ocorre em `L1518` (`button.innerHTML = successText`) e `L1533` (`button.innerHTML = '❌ ' + (options.errorText || 'Erro')`).
  - Como hoje possui 0 chamadores em produção, a severidade honesta é **P1** (armadilha latente no módulo compartilhado + código morto), não P0 explorável.
  - Nota adicional: o `setTimeout` de restauração (`L1522`, `L1536`) não verifica `button.isConnected` (inofensivo, mas desnecessário se o modal fechou).
- **Confronto com upstream:** LuCI `dom.content(button, ...)` (`modules/luci-base/htdocs/luci-static/resources/luci.js`, `https://openwrt.github.io/luci/jsapi/luci/dom/`) substitui filhos com segurança sem `innerHTML`.
- **Sugestão (`L6A-P1-02`):** Remover se permanecer sem uso, ou substituir `innerHTML` por `dom.content`/`textContent`:
```js
// Antes (src/core/helpers.js:L1511, L1518, L1533)
button.innerHTML = '<span class="ex-spinner-inline"></span> ' + loadingText;
...
button.innerHTML = successText;
...
button.innerHTML = '❌ ' + (options.errorText || 'Erro');

// Depois
dom.content(button, [ E('span', { class: 'ex-spinner-inline' }), ' ', loadingText ]);
...
button.textContent = successText;
...
button.textContent = '❌ ' + (options.errorText || 'Erro');
```
*(E salvar/restaurar os nós originais com `Array.from(button.childNodes)` em vez de `button.innerHTML`.)*

---

## Achados do Lote — Parte 1 (ACLs `rpcd`, Menu LuCI e `src/core/*`)

| ID | Sev | Arquivo:Linhas | Resumo | Referência primária |
|---|---|---|---|---|
| `L6A-P0-01` | P0 | `src/core/formatters.js:L597-L618` | `checkControlResult()` lança `Error(j.error \|\| j.message)` dentro do `try` de `JSON.parse()` e o `catch` engole silenciosamente todo erro JSON com mensagem customizada (retornando sucesso). | `https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Statements/try...catch`; `https://tc39.es/ecma262/multipage/ecmascript-language-statements-and-declarations.html#sec-try-statement` |
| `L6A-P0-02` | P0 | `root/usr/share/rpcd/acl.d/ark-theme.json:L1-L15` | Bloco `write` de `"luci-access"` concede `/usr/sbin/equipe-dashboard-control` irrestrito (apesar de `ark-theme.js` chamar só 2 ações LED) e ambos blocos omitem `"ubus": { "file": [ "exec" ] }`, quebrando sessões restritas no `uhttpd`. | `openwrt/rpcd` `file.c:L1065-L1086`; `openwrt/uhttpd` `ubus.c:L311-L326` |
| `L6A-P0-03` | P0 | `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L4-L43` | Omissão de `"cgi-io": [ "exec" ]` em `read` quebra `fs.exec_direct()` (`starlink.js:L769`) com HTTP 403 para qualquer sessão não-root com apenas a ACL do painel. | `openwrt/cgi-io` `main.c:L761-L762`; `openwrt/luci` `fs.js:L405-L426` |
| `L6A-P1-01` | P1 | `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L10-L11,L33,L42,L46-L53` | Excesso de privilégios: `write.ubus.uci` (5 métodos) + `write.uci` (15 pacotes incluindo `firewall`/`dhcp`/`system`) com 0 chamadores no frontend; `nlbwmon-action` irrestrito em `write` (só usa `download *` RO); 6 pacotes órfãos em `read.uci` (incl. `transmission`), `iwinfo.phyname` e `ark-doctor.log` órfãos; ações RO de `equipe-dashboard-control` ausentes de `read`. | `openwrt/rpcd` `uci.c:L325-L349`; `openwrt/luci` `luci-app-nlbwmon.json:L6-L24` |
| `L6A-P1-02` | P1 | `src/core/helpers.js:L1502-L1544` | `withButtonFeedback()` (código morto no core) copia `button.textContent` e opções diretamente para `button.innerHTML` sem escape (sink XSS latente). | `https://openwrt.github.io/luci/jsapi/luci/dom/` |
| `L6A-P1-03` | P1 | `src/core/formatters.js:L27-L31,L63-L67,L122,L131,L138,L147-L156`; `src/core/i18n/loader.js:L7-L8` | Lookup em `EN`/`ES` sem `hasOwnProperty` corrompe textos como `constructor`/`toString` em `"function toString()..."`; `translateTree` não exclui `PRE`/`TEXTAREA` e omite `<input type="button\|submit\|reset">` no seletor; `MutationObserver` não checa pai em `characterData` e nunca chama `disconnect()`. | `https://openwrt.github.io/luci/jsapi/tutorials/i18n/`; MDN `MutationObserver` |
| `L6A-P1-04` | P1 | `src/core/formatters.js:L265,L473,L482-L486` | `forceReleaseMutationLock('completed')` (disparada 220 ms após `finalize`) sobrescreve `st.cooldownUntil = Date.now() + 800`, descartando cooldowns de 1800–2800 ms e reativando polling cedo demais. | `https://openwrt.github.io/luci/jsapi/luci/poll/` |
| `L6A-P1-05` | P1 | `src/core/helpers.js:L606-L608` | `assocMap()` sobrescreve `detectedBand` de `'6g'` para `'5g'` em todo cliente Wi-Fi 6E/7 operando em 80 ou 160 MHz (`mhz >= 80` curto-circuita antes de `detectedBand !== '6g'`). | IEEE 802.11ax-2021; `openwrt/rpcd` `iwinfo.c` |
| `L6A-P1-06` | P1 | `src/core/helpers.js:L882-L953` | `getWifiRuntimeState()` ignora `sec6`/`ssid6` (6 GHz), confunde `default_*`/`guest_*` entre cards distintos e usa `anyRadioUp` mascarando VIFs caídos como `ATIVA`. | `netifd` `network.wireless.status` |
| `L6A-P1-07` | P1 | `src/core/helpers.js:L315-L318` | `isSatelliteOrAp()` lê `data.dhcpLeasesConfig \|\| data.dhcp` (chaves inexistentes) em vez de `data.dhcpConfig`, tornando morto o fallback de detecção Dumb AP. | `src/modules/lifecycle.js:L401`; OpenWrt Bridged AP |
| `L6A-P1-08` | P1 | `src/core/helpers.js:L1216-L1225` | `surveyInfo()` procura campo `in_use` inexistente em `rpcd-mod-iwinfo` (sempre cai em `rows[0]`) e calcula canal `-3` para 6 GHz `5935 MHz` (canal 2). | `openwrt/iwinfo` `include/iwinfo.h:L280-L288`; `openwrt/rpcd` `iwinfo.c:L605-L646`; Linux `v6.12` `net/wireless/util.c:L136-L159` |
| `L6A-P1-09` | P1 | `src/core/helpers.js:L1383-L1397` | `saveCardAccordionState()` usa timer único global enviando só 1 `cardId`, perdendo salvamentos em UCI ao alternar 2 cards em < 300 ms (apesar de `ezsetup.sh:L2785` já aceitar bulk) e disparando `uci commit` na Flash a cada clique. | `root/usr/lib/ark/modules/ezsetup.sh:L2778-L2811` |
| `L6A-P1-10` | P1 | `src/core/notifications.js:L4-L17` | Override de `ui.addNotification` rejeita `content` como `Array` de nós (renderizando `"[object ...]"`) e descarta classes variádicas além do 3º argumento, quebrando o contrato upstream de `LuCI.ui`. | `openwrt/luci` `openwrt-24.10` `ui.js:L4091-L4125`; `https://openwrt.github.io/luci/jsapi/luci/ui/` |
| `L6A-P1-11` | P1 | `src/core/helpers.js:L736-L744` | `wifiConfig()` faz fallback `dev2g = ... \|\| 'radio0'` mesmo quando `radio0` já é `dev5g`, colidindo `dev2g === dev5g` e reportando `has2g = true` em roteadores single-band 5 GHz ou 5+6 GHz. | OpenWrt UCI `/etc/config/wireless` |
| `L6A-P1-12` | P1 | `src/core/helpers.js:L131-L140` | `lanPortsFromNetwork()` em `swconfig` itera todas as `switch_vlan` (incluindo WAN) e só exclui porta `'0'`, expondo portas CPU marcadas com `t` (ex.: `6t` -> `lan6`) como portas LAN. | OpenWrt `swconfig` UCI `switch_vlan` |
| `L6A-P2-01` | P2 | `src/core/formatters.js:L570-L575` | `reloadAfterExpectedDisconnect()` descarta o argumento `message` fornecido por 49 chamadores, passando `null` para `reloadSoon()`. | `src/core/formatters.js:L573` |
| `L6A-P2-02` | P2 | `src/core/formatters.js:L591-L595` | `redirectToRouter()` descarta `window.location.port`, não coloca colchetes em IPv6 literal e não valida `ip`. | RFC 3986 §3.2.2 |
| `L6A-P2-03` | P2 | `src/core/header.js:L15-L26` | Patch `proto.attr()` muta o objeto `key` do chamador in-place (`key[k] = null`), gerando efeito colateral ou `TypeError` em objetos congelados sob `'use strict'`. | `openwrt/luci` `openwrt-24.10` `luci.js:L1426-L1454` |
| `L6A-P2-04` | P2 | `src/core/i18n/loader.js:L10-L57` | `loadDashboardLanguage()` não deduplica `<script>` concorrentes, não reverte DOM ao voltar para `pt-br` e acessa `window.*` sem guarda em `L15,L20,L30`; `window.setClientLanguage` tem 0 chamadores. | `https://openwrt.github.io/luci/jsapi/tutorials/i18n/` |
| `L6A-P2-05` | P2 | `src/core/helpers.js:L513-L544` | `resolvePingTarget()` retorna `customIp.trim()` sem rejeitar `-` inicial (injeção de flags em `/bin/ping` quando chamado sem `--`, inclusive vindo de `localStorage`). | BusyBox `ping` getopt; RFC 1123/4291 |
| `L6A-P2-06` | P2 | `src/core/helpers.js:L1248-L1254` | `setCookie()` omite flag `Secure` em HTTPS e converte `maxAgeSeconds === 0` em 1 ano. | RFC 6265bis |
| `L6A-P2-07` | P2 | `src/core/formatters.js:L275-L308,L434-L441,L508-L510` | `classifyArkMutation()` marca mutações (`netwatch-*`, `speedtest-start`) como `readOnly:true` e casa `args[1]` genérico; `staleModalCallbackDepth` é contador global; `guardHandler` desmarca `<input type="radio">` sem restaurar o anterior. | HTML `<input type="radio">` spec; `ui.js` |
| `L6A-P2-08` | P2 | `src/core/helpers.js:L267,L971-L972,L1012`; `src/core/formatters.js:L214` | Código morto (`wan2IsLan`, `w.r2g.ssid`/`w.r5g.ssid`); `wifiTopology` sem `survey6`/`scan6` e fallback 6 GHz -> 2g; `String.prototype.format` polyfill enumerável e parcial. | `openwrt/luci` `luci.js` |
| `L6A-P2-09` | P2 | `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L6` | `"/bin/ping": [ "exec" ]` em `read` sem escopo de argumentos (mesmo padrão do upstream `luci-mod-network-diagnostics`, porém permite flags root `-f`/`-s` em sessões somente-leitura). | `openwrt/luci` `openwrt-24.10` `luci-mod-network.json:L54`; `openwrt/rpcd` `file.c:L1065-L1086` |

## Referências consultadas (Parte 1)

Todas as URLs abaixo foram abertas e verificadas durante esta auditoria:
1. `https://raw.githubusercontent.com/openwrt/rpcd/master/file.c` (`L180-L395`, `L1034-L1110` — `rpc_file_access`, `rpc_check_symlink_access` com `realpath()`, `rpc_file_exec_run` com matching de `cmdstr`).
2. `https://raw.githubusercontent.com/openwrt/rpcd/master/session.c` (`L120-L165`, `L936-L1115` — `fnmatch(..., FNM_NOESCAPE)`, `write` implica `read`, parsing de scopes em array e tabela).
3. `https://raw.githubusercontent.com/openwrt/rpcd/master/uci.c` (`L325-L349`, `L1281-L1290` — `rpc_uci_access` read/write).
4. `https://raw.githubusercontent.com/openwrt/rpcd/master/iwinfo.c` (`L328-L355`, `L605-L649` — `rpc_iwinfo_info`, `rpc_iwinfo_survey` sem `in_use` e `noise` `u32`).
5. `https://raw.githubusercontent.com/openwrt/iwinfo/master/include/iwinfo.h` (`L280-L288` — `struct iwinfo_survey_entry`).
6. `https://raw.githubusercontent.com/openwrt/iwinfo/master/iwinfo_nl80211.c` (`L2211-L2245`, `L2486-L2488` — `nl80211_get_survey_cb`).
7. `https://raw.githubusercontent.com/openwrt/cgi-io/master/main.c` (`L750-L890` — `main_exec` exigindo `session_access(sid, "cgi-io", "exec", "read")` e depois `file` `exec`).
8. `https://raw.githubusercontent.com/openwrt/uhttpd/master/ubus.c` (`L287-L326` — `uh_ubus_allowed` checando `ubus` scope antes do `rpcd`).
9. `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/rpcd/files/rpcd.config` (configuração padrão `root` com `list read '*'` e `list write '*'`).
10. `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-25.12/modules/luci-base/root/usr/share/rpcd/acl.d/luci-base.json`.
11. `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-nlbwmon/root/usr/share/rpcd/acl.d/luci-app-nlbwmon.json`.
12. `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-network/root/usr/share/rpcd/acl.d/luci-mod-network.json` (`L45-L75`).
13. `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-status/root/usr/share/luci/menu.d/luci-mod-status.json`.
14. `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-mod-system/root/usr/share/rpcd/acl.d/luci-mod-system.json`.
15. `https://github.com/openwrt/luci` (clone `openwrt-24.10`): `modules/luci-base/htdocs/luci-static/resources/luci.js` (`L1311-L1333`, `L1426-L1454`, `L2308-L2338`, `L2547-L2576`), `ui.js` (`L3932`, `L4091-L4175`), `fs.js` (`L380-L429`), `rpc.js` (`L165-L299`), `ucode/dispatcher.uc` (`L311-L330`, `L431-L453`).
16. `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/wireless/util.c` (`L136-L160` — `ieee80211_freq_khz_to_channel`, 6 GHz `5935 MHz` -> canal 2).
17. `https://openwrt.github.io/luci/jsapi/luci/rpc/`, `https://openwrt.github.io/luci/jsapi/luci/fs/`, `https://openwrt.github.io/luci/jsapi/luci/ui/`, `https://openwrt.github.io/luci/jsapi/luci/dom/`, `https://openwrt.github.io/luci/jsapi/luci/view/`, `https://openwrt.github.io/luci/jsapi/luci/poll/`, `https://openwrt.github.io/luci/jsapi/tutorials/modules/`, `https://openwrt.github.io/luci/jsapi/tutorials/i18n/`.
18. `https://developer.mozilla.org/en-US/docs/Web/JavaScript/Reference/Statements/try...catch` e `https://tc39.es/ecma262/multipage/ecmascript-language-statements-and-declarations.html#sec-try-statement` (semântica ECMAScript `try...catch` — `L6A-P0-01`).
