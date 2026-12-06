# Auditoria Lote 3 — Parte 1: Daemons ucode & Utilitários/Daemons `usr/sbin` (`ARK Router v2.2.31`)

- **Escopo:** 10 arquivos (`root/usr/lib/ark/*.uc` e `root/usr/sbin/*` designados no brief `#25`).
- **Repositório:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router` (`branch: main`, commit `9ed78c34`, tag `v2.2.31`).
- **Verificação de versão:** `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`), `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`) — **consistentes, sem divergência**.
- **Guardrails conferidos:** `AL-ARK-001`, `AL-ARK-018`, `AL-ARK-025`, `AL-ARK-026`, `AL-ARK-027` (`.agents/rules/00-aprendizados-ativos.md`).
- **Modo:** Somente leitura do código; zero alterações em arquivos versionados.
- **Faixa de IDs desta parte:** `L3-P0-101..109`, `L3-P1-101..111`, `L3-P2-101..105`.

## Inventário de Arquivos e Contagem Real de Funções

Comandos executados na raiz `GitHub/luci-app-ark-router`:

```sh
# 1. Funções ucode (padrão do protocolo + verificação de reatribuições/arrows)
for f in root/usr/lib/ark/ark-netwatchd.uc root/usr/lib/ark/ark-pppoe-padt.uc root/usr/lib/ark/ark-rainbowd.uc; do
  echo "== $f"
  rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)' "$f" | wc -l
  rg -n '^\s*\w+\s*=\s*(function\s*\(|\(?[\w, ]*\)?\s*=>)' "$f" | wc -l
done

# 2. Funções POSIX shell
for f in root/usr/sbin/ark-netwatchd root/usr/sbin/ark-pppoe-padt root/usr/sbin/ark-autowan-daemon \
         root/usr/sbin/ark-probe-disconnect root/usr/sbin/ark-port-ledd root/usr/sbin/ark-rainbowd \
         root/usr/sbin/equipe-traffic-history; do
  echo "== $f"
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f" | wc -l
done

# 3. Funções Python 3 no heredoc de root/usr/sbin/ark-pppoe-padt
rg -n '^def\s+\w+\(' root/usr/sbin/ark-pppoe-padt | wc -l
```

| # | Arquivo | Linhas | Tipo | Funções encontradas | Funções auditadas | Observação |
|---|---|---:|---|---|---:|---|
| 1 | `root/usr/lib/ark/ark-netwatchd.uc` | 1603 | ucode | 35 (`regex`) + 1 (`collect_tick = function()`) = 36 | 36/36 | + bloco Entrypoint (`L1552-L1603`) |
| 2 | `root/usr/lib/ark/ark-pppoe-padt.uc` | 450 | ucode | 25 | 25/25 | + bloco CLI dispatch (`L436-L450`) |
| 3 | `root/usr/lib/ark/ark-rainbowd.uc` | 164 | ucode | 2 | 2/2 | + 3 blocos top-level/callbacks |
| 4 | `root/usr/sbin/ark-netwatchd` | 88 | `/bin/sh` | 1 | 1/1 | + bloco principal CLI/loop |
| 5 | `root/usr/sbin/ark-pppoe-padt` | 487 | `/bin/sh` + Python 3 | 0 shell (3 blocos lógicos; 19 `def` Python) | 3/3 blocos + 19/19 `def` | Script wrapper + fallback POSIX + fallback Python |
| 6 | `root/usr/sbin/ark-autowan-daemon` | 409 | `/bin/sh` | 10 | 10/10 | + bloco boot/loop principal |
| 7 | `root/usr/sbin/ark-probe-disconnect` | 213 | `/bin/sh` + Python 3 | 3 | 3/3 | + bloco dispatch CLI |
| 8 | `root/usr/sbin/ark-port-ledd` | 176 | `/bin/sh` | 3 | 3/3 | + bloco PID/trap/loop principal |
| 9 | `root/usr/sbin/ark-rainbowd` | 241 | `/bin/sh` | 2 | 2/2 | + bloco ucode dispatch/detecção/loop |
| 10 | `root/usr/sbin/equipe-traffic-history` | 218 | `/bin/sh` | 8 | 8/8 | + bloco PID/trap/restore/loop |
| **Total** | **10 arquivos** | **4049** | — | **63 ucode + 27 shell + 19 Python = 109** | **109/109** | **Zero omissões / zero agrupamentos** |

---

## 1. `root/usr/lib/ark/ark-netwatchd.uc`

**Funções encontradas: 36 (35 via `rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)'` + 1 função reatribuída `collect_tick = function()` em `L1114`) | Funções auditadas: 36/36 (+ bloco Entrypoint `L1552-L1603`)**

### `to_num()` (`root/usr/lib/ark/ark-netwatchd.uc:L90-L99`) — Nota: S
- **O que faz e papel arquitetural:** Converte valores heterogêneos (`int`, `double` ou `string` decimal) em `double` (`0.0` se inválido) para cálculos de RTT, jitter e agregação por minuto.
- **Contrato / forma correta de chamar:** `to_num(v)` — recebe qualquer valor ucode; retorna `double`. Sem globais, sem side-effects.
- **Chamadores reais e ordem:** `get_target_state()` (`L737,L738,L741,L750`), `append_minute_ram()` (`L776`), `bootstrap_from_tmpfs()` (`L993,L996,L997,L1038`). Todos os argumentos estão corretos.
- **Auditoria de engenharia:** Valida string por regex estrita `/^-?[0-9]+(\.[0-9]+)?$/` antes de aplicar `+s`, impedindo `NaN` ou coerções silenciosas. Zero alocações desnecessárias ou riscos de segurança.
- **Confronto com upstream:** `type()`, `trim()`, `match()` e coerção unária `+` seguem `ucode` core (`https://github.com/jow-/ucode/blob/master/lib.c`).
- **Sugestão (se Nota < S):** N/A — implementação exemplar.

### `to_int()` (`root/usr/lib/ark/ark-netwatchd.uc:L101-L112`) — Nota: A
- **O que faz e papel arquitetural:** Converte inteiro, double ou string inteira para `int`, retornando `def_v` (ou `0`) em caso de falha.
- **Contrato / forma correta de chamar:** `to_int(v, def_v)` — `def_v` opcional (default `0`). Sem globais nem locks.
- **Chamadores reais e ordem:** `fmt_hms()` (`L123`), `read_sys_int()` (`L147`), `rebuild_closed_events_json()` (`L211-L213`), `load_config()` (`L235,L242,L243`), `detect_storage_tier()` (`L263`), `refresh_wan_and_sqm()` (`L373,L416,L417`), `get_target_state()` (`L730-L740`), `bootstrap_from_tmpfs()` (`L992-L1049`), `collect_tick()` (`L1212`), entrypoint (`L1562`).
- **Auditoria de engenharia:** Em `L111`, `return def_v || 0;` retorna `0` corretamente quando `def_v` é `0` ou `null`, mas `def_v ?? 0` seria mais explícito. Strings com casas decimais (ex.: `"10.5"` em `open_incident.state` campo `loss`) não casam `/^-?[0-9]+$/` e caem em `def_v` em vez de truncar, o que pode zerar `loss` se um arquivo antigo contiver float (`"100.0"`).
- **Confronto com upstream:** `int()`, `type()`, `match()` conformes com `https://github.com/jow-/ucode/blob/master/lib.c`.
- **Sugestão (se Nota < S):** Aceitar decimal truncado opcional ou usar `def_v ?? 0` caso campos antigos em CSV/state contenham `.0`:
  - **Antes (`L106-L111`):**
    ```js
    	if (type(v) == "string") {
    		let s = trim(v);
    		if (match(s, /^-?[0-9]+$/))
    			return int(s);
    	}
    	return def_v || 0;
    ```
  - **Depois:**
    ```js
    	if (type(v) == "string") {
    		let s = trim(v);
    		if (match(s, /^-?[0-9]+(\.[0-9]+)?$/))
    			return int(+s);
    	}
    	return def_v ?? 0;
    ```
  - **Impacto:** Compatibilidade com arquivos `.state` legados gerados por `awk` com `.0`, sem custo de CPU/RAM.

### `jstr()` (`root/usr/lib/ark/ark-netwatchd.uc:L114-L116`) — Nota: S
- **O que faz e papel arquitetural:** Serializa qualquer valor como string JSON devidamente escapada.
- **Contrato / forma correta de chamar:** `jstr(s)` -> string JSON com aspas. Sem globais.
- **Chamadores reais e ordem:** `format_incident_json()` (`L190-L193`), `write_status_json()` (`L867-L896`), `collect_tick()` (`L1377-L1379`).
- **Auditoria de engenharia:** Usa `sprintf("%J", ...)` nativo do `ucode`, garantindo escape RFC 8259 de `\`, `"`, controle `\x00-\x1f` e UTF-8. Elimina JSON injection em labels customizados ou saídas de traceroute.
- **Confronto com upstream:** Especificador `%J` documentado em `ucode` `lib.c` (`uc_sprintf` -> `ucv_to_stringbuf_formatted`).
- **Sugestão (se Nota < S):** N/A.

### `jbool()` (`root/usr/lib/ark/ark-netwatchd.uc:L118-L120`) — Nota: S
- **O que faz e papel arquitetural:** Converte valores booleanos/UCI (`1`, `"1"`, `"true"`, `"yes"`, `"on"`) para literal JSON `"true"`/`"false"`.
- **Contrato / forma correta de chamar:** `jbool(v)` -> `"true"` ou `"false"`.
- **Chamadores reais e ordem:** `write_status_json()` (`L863,L872,L873,L883`).
- **Auditoria de engenharia:** Comparação estrita `===` evita falsos positivos de truthiness em strings como `"0"`.
- **Confronto com upstream:** Operador `===` padrão `ucode`.
- **Sugestão (se Nota < S):** N/A.

### `fmt_hms()` (`root/usr/lib/ark/ark-netwatchd.uc:L122-L127`) — Nota: S
- **O que faz e papel arquitetural:** Formata epoch Unix em `HH:MM:SS` no fuso local do roteador para exibição de incidentes na UI.
- **Contrato / forma correta de chamar:** `fmt_hms(epoch)` -> string `"HH:MM:SS"` (fallback `"00:00:00"`).
- **Chamadores reais e ordem:** `format_incident_json()` (`L190`).
- **Auditoria de engenharia:** Trata retorno `null` de `localtime()`, zero forks (elimina `date -d`).
- **Confronto com upstream:** `localtime()` verificado em `https://github.com/jow-/ucode/blob/master/lib.c` (`L5453`, `uc_localtime` retorna `{ hour, min, sec, ... }`).
- **Sugestão (se Nota < S):** N/A.

### `ensure_dir()` (`root/usr/lib/ark/ark-netwatchd.uc:L129-L135`) — Nota: A
- **O que faz e papel arquitetural:** Cria diretórios de runtime (`/tmp/ark-netwatch` e `/tmp/ark-netwatch/state`) com permissão `0700`, removendo symlink pré-existente contra symlink-attack em `/tmp`.
- **Contrato / forma correta de chamar:** `ensure_dir(p)` — caminho de diretório; sem retorno.
- **Chamadores reais e ordem:** `flush_ram_to_tmpfs()` (`L925-L926`), `bootstrap_from_tmpfs()` (`L970-L971`), entrypoint (`L1557-L1558`).
- **Auditoria de engenharia:** Verifica `lst.type == "link"` (exatamente o valor emitido por `ucode` para `S_ISLNK`), porém se `p` for um arquivo regular corrompido/malicioso em `/tmp`, `fs.stat(p)` é truthy e `fs.mkdir` não é chamado, fazendo todas as gravações subsequentes falharem silenciosamente. Também há pequena janela TOCTOU entre `unlink` e `mkdir`.
- **Confronto com upstream:** `fs.lstat()` retorna `type: "link"` para `S_ISLNK` e `"directory"` para `S_ISDIR` conforme `https://github.com/jow-/ucode/blob/master/lib/fs.c` (`L1907-L1925`, `uc_fs_stat_common`).
- **Sugestão (se Nota < S):** Remover qualquer nó em `/tmp/ark-netwatch*` que não seja `"directory"` antes de `fs.mkdir`:
  - **Antes (`L130-L134`):**
    ```js
    	let lst = fs.lstat(p);
    	if (lst && lst.type == "link")
    		fs.unlink(p);
    	if (!fs.stat(p))
    		fs.mkdir(p, 0o700);
    ```
  - **Depois:**
    ```js
    	let lst = fs.lstat(p);
    	if (lst && lst.type != "directory")
    		fs.unlink(p);
    	if (!fs.stat(p))
    		fs.mkdir(p, 0o700);
    ```
  - **Impacto:** Segurança/resiliência contra arquivo regular obstrutivo em `/tmp`.

### `atomic_write()` (`root/usr/lib/ark/ark-netwatchd.uc:L137-L141`) — Nota: A
- **O que faz e papel arquitetural:** Escreve arquivo temporário por PID e promove via `rename(2)` para evitar leituras parciais pela UI/RPC.
- **Contrato / forma correta de chamar:** `atomic_write(path, content)` — usa global `my_pid`. Sem retorno.
- **Chamadores reais e ordem:** `write_status_json()` (`L908`), `flush_ram_to_tmpfs()` (`L929,L931,L934`), `collect_tick()` (`L1495`).
- **Auditoria de engenharia:** Boa prática de escrita atômica em tmpfs. Porém, se `fs.writefile(tmp, content)` falhar parcialmente por `ENOSPC` no tmpfs (`null` retornado), o arquivo `.tmp.<pid>` parcial não é limpo com `fs.unlink(tmp)`, podendo consumir espaço residual em `/tmp`.
- **Confronto com upstream:** `fs.writefile()` retorna número de bytes escritos ou `null` em erro (`https://github.com/jow-/ucode/blob/master/lib/fs.c`, `L3140-L3195`).
- **Sugestão (se Nota < S):** Limpar `tmp` se `fs.writefile` retornar `null` ou se `fs.rename` falhar:
  - **Antes (`L137-L141`):**
    ```js
    function atomic_write(path, content) {
    	let tmp = path + ".tmp." + my_pid;
    	if (fs.writefile(tmp, content) !== null)
    		fs.rename(tmp, path);
    }
    ```
  - **Depois:**
    ```js
    function atomic_write(path, content) {
    	let tmp = path + ".tmp." + my_pid;
    	if (fs.writefile(tmp, content) === null || !fs.rename(tmp, path))
    		fs.unlink(tmp);
    }
    ```
  - **Impacto:** Evita órfãos `.tmp.<pid>` no tmpfs sob pressão de RAM.

### `read_sys_int()` (`root/usr/lib/ark/ark-netwatchd.uc:L143-L148`) — Nota: S
- **O que faz e papel arquitetural:** Lê inteiro de nós `sysfs`/`procfs` sem forks, devolvendo `def_v` se o nó não existir ou retornar erro (como `-EINVAL` em `carrier` quando interface está down).
- **Contrato / forma correta de chamar:** `read_sys_int(path, def_v)` -> `int`.
- **Chamadores reais e ordem:** `ensure_icmp_socket()` (`L448`), `collect_tick()` (`L1147,L1153,L1154,L1161-L1164,L1502`).
- **Auditoria de engenharia:** Zero forks; lida bem com retorno `null` de `fs.readfile()` em erro de kernel (`ENOENT`/`EINVAL`).
- **Confronto com upstream:** `fs.readfile()` em `https://github.com/jow-/ucode/blob/master/lib/fs.c` retorna `null` em erro de `open`/`read`; `carrier_show()` em `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/core/net-sysfs.c?h=v6.12` (`L205-L220`) retorna `-EINVAL` quando `!netif_running(netdev)`.
- **Sugestão (se Nota < S):** N/A.

### `valid_host()` (`root/usr/lib/ark/ark-netwatchd.uc:L150-L160`) — Nota: A
- **O que faz e papel arquitetural:** Sanitiza hostname/IP alvo antes de montar sondas ou invocar `spawn_ondrop_trace()`.
- **Contrato / forma correta de chamar:** `valid_host(h)` -> `bool`.
- **Chamadores reais e ordem:** `spawn_ondrop_trace()` (`L1054`), `collect_tick()` (`L1209,L1218`).
- **Auditoria de engenharia:** Bloqueia metacaracteres shell, flags (`-`), traversal (`..`), e endereços coringa (`0.0.0.0`, `::`). Contudo aceita `:` (IPv6) embora o daemon abra apenas sockets `AF_INET` (`ensure_icmp_socket:L457` e `run_multi_probes:L575`), fazendo alvos IPv6 falharem silenciosamente em `resolve_ipv4()`.
- **Confronto com upstream:** `AF_INET` aceita apenas endereços IPv4 (`socket(2)`).
- **Sugestão (se Nota < S):** Documentar ou rejeitar literais IPv6 contendo `:` se o motor continuar exclusivo IPv4 (ou adicionar suporte IPv6 explícito):
  - **Antes (`L153`):**
    ```js
    	if (!match(h, /^[A-Za-z0-9.:_-]+$/))
    		return false;
    ```
  - **Depois:**
    ```js
    	if (!match(h, /^[A-Za-z0-9._-]+$/))
    		return false;
    ```
  - **Impacto:** Evita falhas crônicas `DNS_ERR` quando gateway/alvo IPv6 é informado.

### `target_key()` (`root/usr/lib/ark/ark-netwatchd.uc:L162-L164`) — Nota: S
- **O que faz e papel arquitetural:** Deriva chave de arquivo segura (`<= 48` chars, `[A-Za-z0-9_]`) a partir de `host` e `port` para `STATE_DIR/t_<tkey>.state`.
- **Contrato / forma correta de chamar:** `target_key(host, port)` -> `string`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1238`).
- **Auditoria de engenharia:** Impede path traversal (`/`, `..`) e mantém paridade com `_netwatch_target_key()` em `netwatch.sh:L652`.
- **Confronto com upstream:** `replace()` e `substr()` nativos do `ucode`.
- **Sugestão (se Nota < S):** N/A.

### `sev_rank()` (`root/usr/lib/ark/ark-netwatchd.uc:L166-L172`) — Nota: S
- **O que faz e papel arquitetural:** Classifica severidade de código de veredito (`3` crítico, `2` degradado, `1` saudável/ocioso) para manter o pior veredito no bucket de 1 minuto.
- **Contrato / forma correta de chamar:** `sev_rank(code)` -> `1|2|3`.
- **Chamadores reais e ordem:** `append_minute_ram()` (`L783`).
- **Auditoria de engenharia:** Paridade exata com `sev()` de `netwatch.sh:L714`.
- **Confronto com upstream:** Lógica de domínio interno ARK.
- **Sugestão (se Nota < S):** N/A.

### `icmp_checksum()` (`root/usr/lib/ark/ark-netwatchd.uc:L174-L184`) — Nota: S
- **O que faz e papel arquitetural:** Calcula checksum complemento-de-1 de 16 bits para cabeçalho+payload ICMP Echo Request.
- **Contrato / forma correta de chamar:** `icmp_checksum(pkt)` -> inteiro `0..65535` (espera campo checksum zerado em `pkt`).
- **Chamadores reais e ordem:** `run_multi_probes()` (`L553`).
- **Auditoria de engenharia:** Trata corretamente comprimentos pares e ímpares e faz carry folding completo via `while (sum >> 16)`.
- **Confronto com upstream:** RFC 1071 §4.1 (`https://www.rfc-editor.org/rfc/rfc1071.txt`) e RFC 792 (ICMP Echo Request).
- **Sugestão (se Nota < S):** N/A.

### `format_incident_json()` (`root/usr/lib/ark/ark-netwatchd.uc:L186-L196`) — Nota: B
- **O que faz e papel arquitetural:** Serializa um objeto de incidente (fechado ou em andamento) em JSON para `status.json`.
- **Contrato / forma correta de chamar:** `format_incident_json(ev, ongoing)` — `ev` com campos `start_ts, end_ts, dur, code, aff, proto, loss, peak, jit, wan, sum, tr`.
- **Chamadores reais e ordem:** `rebuild_closed_events_json()` (`L210`), `write_status_json()` (`L838`).
- **Auditoria de engenharia:** **Achado `L3-P2-101`:** Em `L192`, `"" + ev.loss, "" + ev.peak, "" + ev.jit` são interpolados sem aspas em `%s` como números JSON. Quando chamados a partir de `rebuild_closed_events_json()` (`L217-L219`), esses valores vêm crus de `events.tsv` sem validação numérica: qualquer campo corrompido ou string não-numérica (ex.: `"-"`, `""` pós-trim ou deslocamento de coluna por `\t` em `aff`/`tr`) gera **JSON sintaticamente inválido**, quebrando o parse de `status.json` no LuCI.
- **Confronto com upstream:** RFC 8259 §6 exige números JSON válidos (`-?(0|[1-9][0-9]*)(\.[0-9]+)?`).
- **Sugestão (se Nota < S):** Coagir `loss`/`peak`/`jit` numericamente ao formatar:
  - **Antes (`L188-L195`):**
    ```js
    		'{"start_ts":%d,...,"loss_pct":%s,"peak_ms":%s,"max_jitter_ms":%s,...}',
    		...
    		"" + ev.loss, "" + ev.peak, "" + ev.jit,
    ```
  - **Depois:**
    ```js
    		'{"start_ts":%d,...,"loss_pct":%d,"peak_ms":%.1f,"max_jitter_ms":%.1f,...}',
    		...
    		to_int(ev.loss, 0), to_num(ev.peak), to_num(ev.jit),
    ```
  - **Impacto:** Garante JSON sempre válido em `status.json`, mesmo diante de `events.tsv` legado/corrompido.

### `rebuild_closed_events_json()` (`root/usr/lib/ark/ark-netwatchd.uc:L198-L226`) — Nota: B
- **O que faz e papel arquitetural:** Reconstrói o cache em RAM `closed_events_json` com os últimos 30 incidentes fechados (ordem reversa) a partir de `events_rows`.
- **Contrato / forma correta de chamar:** `rebuild_closed_events_json()` — lê global `events_rows`, escreve global `closed_events_json`.
- **Chamadores reais e ordem:** `bootstrap_from_tmpfs()` (`L1008`), `collect_tick()` (`L1493,L1532`).
- **Auditoria de engenharia:** Boa estratégia de cache (evita re-serializar 30 eventos a 1 Hz). Porém passa `f[6]`, `f[7]`, `f[8]` como strings brutas para `format_incident_json()` (parte de `L3-P2-101`), e se `events.tsv` tiver linha com `\t` injetado dentro de um label customizado (`L1486`), desloca todas as colunas subsequentes.
- **Confronto com upstream:** N/A (formato interno TSV do NetWatch).
- **Sugestão (se Nota < S):** Converter `f[6]`, `f[7]`, `f[8]` via `to_int`/`to_num` aqui e sanitizar `\t`/`\n` antes de gravar `events_rows` (`L1486,L1527`):
  - **Antes (`L217-L219`):**
    ```js
    			loss: f[6] || "0",
    			peak: f[7] || "0",
    			jit: f[8] || "0",
    ```
  - **Depois:**
    ```js
    			loss: to_int(f[6], 0),
    			peak: to_num(f[7]),
    			jit: to_num(f[8]),
    ```
  - **Impacto:** Elimina risco de quebra JSON por TSV malformado.

### `load_config()` (`root/usr/lib/ark/ark-netwatchd.uc:L228-L245`) — Nota: A
- **O que faz e papel arquitetural:** Carrega seção UCI `equipe_dashboard.netwatch` para o objeto global `cfg`.
- **Contrato / forma correta de chamar:** `load_config()` — sem argumentos; muta global `cfg`. Requer `require("uci")`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1121`, a cada 5 ticks), entrypoint (`L1553`), handler `SIGHUP` (`L1579`).
- **Auditoria de engenharia:** Cria cursor local `uci.cursor()` que é liberado no GC via `close_uci` (`uci_free_context`). Chama a cada 5s relendo `/etc/config/equipe_dashboard` (barato em tmpfs/overlay, 0 forks). Fixa `cfg.interval_sec = 1` propositalmente (paridade com `netwatch.sh:L1903`), ignorando eventual `s.interval_sec`.
- **Confronto com upstream:** `uci.cursor()` e `cur.get_all()` verificados em `https://github.com/jow-/ucode/blob/master/lib/uci.c` (`L176,L730`, destrutor `close_uci` em `L2067`).
- **Sugestão (se Nota < S):** Nenhuma correção obrigatória; opcionalmente checar `mtime` de `/etc/config/equipe_dashboard` antes de instanciar `uci.cursor()` a cada 5s para reduzir alocações GC:
  - **Antes (`L228-L232`):**
    ```js
    function load_config() {
    	let cur = uci.cursor();
    	if (!cur)
    		return;
    ```
  - **Depois:**
    ```js
    let last_cfg_mtime = -1;
    function load_config(force) {
    	let st = fs.stat("/etc/config/equipe_dashboard");
    	if (!force && st && st.mtime == last_cfg_mtime)
    		return;
    	last_cfg_mtime = st ? st.mtime : -1;
    	let cur = uci.cursor();
    	if (!cur)
    		return;
    ```
  - **Impacto:** Elimina 17.280 parses UCI/dia em idle.

### `is_safe_usb_partition()` (`root/usr/lib/ark/ark-netwatchd.uc:L247-L255`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se um dispositivo de bloco montado em `/mnt/*` é mídia externa segura (USB/NVMe/SD) e não partição interna (`mtd`, `ubi`, `rom`, `boot`, `kernel`, `rootfs`, `zram`, `loop`).
- **Contrato / forma correta de chamar:** `is_safe_usb_partition(dev)` -> `bool`.
- **Chamadores reais e ordem:** `detect_storage_tier()` (`L277`).
- **Auditoria de engenharia:** Valida padrão `/dev/(sd...|nvme...|mmcblk...)` e resolve `fs.realpath("/sys/class/block/" + bname)` para bloquear `mmcblk0boot*`, `zram*`, `loop*` e dispositivos MTD/UBI. Seguro contra flash-wear acidental.
- **Confronto com upstream:** `fs.realpath()` verificado em `https://github.com/jow-/ucode/blob/master/lib/fs.c`; layout `/sys/class/block/` padrão Linux.
- **Sugestão (se Nota < S):** N/A.

### `detect_storage_tier()` (`root/usr/lib/ark/ark-netwatchd.uc:L257-L320`) — Nota: A
- **O que faz e papel arquitetural:** Classifica automaticamente o roteador em tier `usb`, `high`, `mid` ou `compact` conforme RAM, espaço livre em `/overlay` e presença de USB gravável em `/mnt/*`, ajustando limites dos ring buffers.
- **Contrato / forma correta de chamar:** `detect_storage_tier()` — lê global `cfg.storage_policy`, escreve global `tier`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1128`, a cada 10s), entrypoint (`L1568`), `SIGHUP` (`L1580`).
- **Auditoria de engenharia:** `MemTotal` é estático durante todo o boot, porém é relido de `/proc/meminfo` a cada 10s (junto com `/proc/mounts` e `statvfs`). Em `/proc/mounts`, espaços em mountpoints vêm escapados como `\040` (split por `" "` não quebra colunas). Nenhum bug funcional; apenas polling um pouco frequente (10s vs 60s).
- **Confronto com upstream:** `fs.statvfs()` retorna `{ bavail, frsize, ... }` (`https://github.com/jow-/ucode/blob/master/lib/fs.c`, `L2022-L2045`); `fs.access(mp, "w")` (`L2949`).
- **Sugestão (se Nota < S):** Cachear `mem_kb` uma única vez na inicialização e chamar `detect_storage_tier()` a cada 60s (em vez de 10s):
  - **Antes (`L258-L264`):**
    ```js
    	let mem_kb = 131072;
    	let mi = fs.readfile("/proc/meminfo");
    ```
  - **Depois:**
    ```js
    	let mem_kb = tier_mem_kb_cached; // lido 1x no boot
    ```
  - **Impacto:** Reduz syscalls em `/proc` e `statvfs` em 6x no loop de longo prazo.

### `default_route_from_proc()` (`root/usr/lib/ark/ark-netwatchd.uc:L322-L344`) — Nota: D
- **O que faz e papel arquitetural:** Fallback zero-fork para descobrir gateway padrão IPv4 a partir de `/proc/net/route` quando `ubus` não informa `route[].nexthop`.
- **Contrato / forma correta de chamar:** `default_route_from_proc(dev_filter)` — `dev_filter` opcional (`string` ou `null`); retorna `{ dev, gw }` ou `null`.
- **Chamadores reais e ordem:** `refresh_wan_and_sqm()` (`L400`).
- **Auditoria de engenharia:** **Achado `L3-P0-104` (Bug P0 em arquiteturas Big-Endian — MIPS BE / PowerPC):** Em `L335-L339`, os 4 bytes de `gw_hex` são invertidos incondicionalmente (`substr(6,2), substr(4,2), substr(2,2), substr(0,2)`), assumindo CPU Little-Endian. No kernel Linux, `/proc/net/route` imprime `__be32 gw` com `%08X` diretamente na ordem de bytes da CPU! Em roteadores MIPS Big-Endian suportados pelo ARK Router (ex.: ath79/ar71xx, D-Link DGL-5500), o gateway `192.168.1.1` aparece como `C0A80101` em `/proc/net/route`, e esta função retorna **`1.1.168.192`** — sondando um IP inexistente como `Gateway / ONT` e disparando falsos `ONT_GATEWAY_DOWN`! Além disso, não verifica `Mask` (`f[7] == "00000000"`) nem `Flags & RTF_UP (0x1)` (`f[3]`), nem ordena por menor `Metric` (`f[6]`) quando há Multi-WAN com múltiplas rotas default.
- **Confronto com upstream:** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/ipv4/fib_trie.c?h=v6.12` (`L2968-L3015`, `fib_route_seq_show`: `__be32 gw = nhc->nhc_gw.ipv4; seq_printf(seq, "...\t%08X\t%08X\t%04X...", prefix, gw, flags, ...)`).
- **Sugestão (se Nota < S):** Detectar endianness do host (ex.: byte `EI_DATA` do cabeçalho ELF de `/proc/self/exe`: `ord(hdr, 5) == 2` -> big-endian, 0 forks) e filtrar `Flags & 1`, `Mask == "00000000"` e menor `Metric`:
  - **Antes (`L325-L343`):**
    ```js
    	for (let i = 1; i < length(lines); i++) {
    		let f = split(trim(lines[i]), /\s+/);
    		if (length(f) < 3)
    			continue;
    		if (f[1] != "00000000")
    			continue;
    		if (dev_filter && f[0] != dev_filter)
    			continue;
    		let gw_hex = f[2];
    		if (length(gw_hex) == 8 && gw_hex != "00000000") {
    			let b1 = hex(substr(gw_hex, 6, 2));
    			let b2 = hex(substr(gw_hex, 4, 2));
    			let b3 = hex(substr(gw_hex, 2, 2));
    			let b4 = hex(substr(gw_hex, 0, 2));
    			return { dev: f[0], gw: sprintf("%d.%d.%d.%d", b1, b2, b3, b4) };
    		}
    		return { dev: f[0], gw: "" };
    	}
    ```
  - **Depois:**
    ```js
    	let elf = fs.readfile("/proc/self/exe", 6);
    	let is_be = (elf && length(elf) >= 6 && ord(elf, 5) == 2);
    	let best = null, best_metric = 0x7fffffff;
    	for (let i = 1; i < length(lines); i++) {
    		let f = split(trim(lines[i]), /\s+/);
    		if (length(f) < 8 || f[1] != "00000000" || f[7] != "00000000")
    			continue;
    		if ((hex(f[3]) & 1) == 0)
    			continue;
    		if (dev_filter && f[0] != dev_filter)
    			continue;
    		let metric = to_int(f[6], 0);
    		if (metric >= best_metric)
    			continue;
    		let gw_hex = f[2], gw = "";
    		if (length(gw_hex) == 8 && gw_hex != "00000000") {
    			gw = is_be
    				? sprintf("%d.%d.%d.%d", hex(substr(gw_hex, 0, 2)), hex(substr(gw_hex, 2, 2)), hex(substr(gw_hex, 4, 2)), hex(substr(gw_hex, 6, 2)))
    				: sprintf("%d.%d.%d.%d", hex(substr(gw_hex, 6, 2)), hex(substr(gw_hex, 4, 2)), hex(substr(gw_hex, 2, 2)), hex(substr(gw_hex, 0, 2)));
    		}
    		best = { dev: f[0], gw: gw };
    		best_metric = metric;
    	}
    	return best;
    ```
  - **Impacto:** Corrige bug P0 de IP invertido em MIPS Big-Endian e seleciona corretamente a rota default ativa de menor métrica em Multi-WAN.

### `refresh_wan_and_sqm()` (`root/usr/lib/ark/ark-netwatchd.uc:L346-L432`) — Nota: C
- **O que faz e papel arquitetural:** Atualiza o estado global `wan` (interface lógica, `l3_dev`, `phys_dev`, IP, uptime, gateway, proto e limites SQM) consultando `ubus`, `uci` e `/proc/net/route`.
- **Contrato / forma correta de chamar:** `refresh_wan_and_sqm()` — lê `cfg.wan_iface`, usa/inicializa `ub_conn`, atualiza global `wan`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1129`, a cada 10s ou WAN down; `L1448`, a cada 1s quando `verdict_code != "HEALTHY"`), entrypoint (`L1570`), `SIGHUP` (`L1581`).
- **Auditoria de engenharia:** **Achado `L3-P1-103`:**
  1. **Conexão `ubus` nunca reconecta:** `L347-L348` faz `if (!ub_conn) ub_conn = ubus.connect();`. Se `ubusd` reiniciar ou a conexão cair (`UBUS_STATUS_CONNECTION_FAILED`), `ub_conn` permanece não-nulo e todas as chamadas `ub_conn.call(...)` passam a retornar `null` indefinidamente, degradando detecção de `wan_ip`, `wan_uptime` e `PPPOE_SESSION_RESET`.
  2. **SQM em Multi-WAN:** `L412-L419` captura `download`/`upload` da **primeira** seção `sqm.@queue` com `enabled='1'`, sem verificar se `q.interface` corresponde a `l3` ou `phys`! Se SQM estiver apenas em `wan2` (50 Mbps) e o NetWatch monitorar `wan` (500 Mbps), `wan_sat` aciona falsos `LOCAL_BUFFERBLOAT` a 40 Mbps.
  3. **Descoberta `auto` limitada:** `L354` verifica apenas `["wan", "wan2", "wan3"]`, ignorando `wan4..wan9` (que `ark-autowan-daemon` cria).
  4. **Sobrecarga em anomalia contínua:** Quando chamado em `L1448` a 1 Hz durante degradação persistente, re-parseia `/etc/config/network` e `/etc/config/sqm` e dispara até 3 RPCs `ubus` por segundo.
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/ubus.c` (`L980-L1005, L1458-L1500`: `ubus_lookup_id` falha com `UBUS_STATUS_CONNECTION_FAILED` sem auto-reconexão automática em `ubus.connect()`).
- **Sugestão (se Nota < S):** Reconectar `ub_conn` em `STATUS_CONNECTION_FAILED` e casar `q.interface` com `l3`/`phys`:
  - **Antes (`L347-L348`, `L412-L419`):**
    ```js
    	if (!ub_conn)
    		ub_conn = ubus.connect();
    ...
    		cur.foreach("sqm", "queue", (q) => {
    			if (sdl > 0 || sul > 0)
    				return;
    			if (("" + (q.enabled || "0")) == "1" && q.interface) {
    				sdl = to_int(q.download, 0);
    				sul = to_int(q.upload, 0);
    			}
    		});
    ```
  - **Depois:**
    ```js
    	if (!ub_conn)
    		ub_conn = ubus.connect();
    	// após ub_conn.call(...) retornar null:
    	if (ub_conn && ubus.error(true) == ubus.STATUS_CONNECTION_FAILED) {
    		try { ub_conn.disconnect(); } catch(e) {}
    		ub_conn = ubus.connect();
    	}
    ...
    		cur.foreach("sqm", "queue", (q) => {
    			if (("" + (q.enabled || "0")) != "1" || !q.interface)
    				return;
    			if (q.interface == l3 || q.interface == phys || q.interface == cfg_dev) {
    				sdl = to_int(q.download, 0);
    				sul = to_int(q.upload, 0);
    			}
    		});
    ```
  - **Impacto:** Elimina perda permanente de telemetria WAN após restart do `ubusd` e falsos `LOCAL_BUFFERBLOAT` em Multi-WAN.

### `estimate_ram_bytes()` (`root/usr/lib/ark/ark-netwatchd.uc:L434-L445`) — Nota: S
- **O que faz e papel arquitetural:** Soma o tamanho real em bytes de todos os arquivos regulares em `/tmp/ark-netwatch` e `/tmp/ark-netwatch/state` para reporte de uso de RAM em `status.json`.
- **Contrato / forma correta de chamar:** `estimate_ram_bytes()` — atualiza global `ram_bytes_est`.
- **Chamadores reais e ordem:** `flush_ram_to_tmpfs()` (`L964`), `bootstrap_from_tmpfs()` (`L1050`), `collect_tick()` (`L1130`), `SIGHUP` (`L1594`).
- **Auditoria de engenharia:** Zero forks, ignora diretórios/symlinks via `st.type == "file"`.
- **Confronto com upstream:** `fs.lsdir()` e `fs.stat()` conforme `https://github.com/jow-/ucode/blob/master/lib/fs.c`.
- **Sugestão (se Nota < S):** N/A.

### `ensure_icmp_socket()` (`root/usr/lib/ark/ark-netwatchd.uc:L447-L477`) — Nota: A
- **O que faz e papel arquitetural:** Mantém um socket raw ICMP persistente vinculado à interface WAN (`SO_BINDTODEVICE`), reabrindo-o automaticamente quando `dev` ou o `ifindex` mudar (ex.: reconexão `pppoe-wan`).
- **Contrato / forma correta de chamar:** `ensure_icmp_socket(dev)` -> socket `ucode` ou `null`. Muta `icmp_sock`, `icmp_bound_dev`, `icmp_bound_ifindex`.
- **Chamadores reais e ordem:** `run_multi_probes()` (`L524,L560`).
- **Auditoria de engenharia:** **Conformidade verificada com `AL-ARK-026` e `AL-ARK-027`:**
  - Passa protocolo numérico `1` (`IPPROTO_ICMP`) em `socket.create(socket.AF_INET, socket.SOCK_RAW | socket.SOCK_NONBLOCK, 1)` (`L457`).
  - Compara `cur_idx = read_sys_int("/sys/class/net/" + dev + "/ifindex", 0)` contra `icmp_bound_ifindex` (`L448-L449`), resolvendo o `ENODEV` após reconexão PPPoE.
  - Se `SO_BINDTODEVICE` falhar, fecha o socket e retorna `null` sem vazar FD nem enviar ICMP pela rota errada.
  - Melhoria menor: quando `dev != ""` e `cur_idx <= 0` (ex.: `pppoe-wan` ainda ausente durante reconexão), `L457` ainda chama `socket()` + `setsockopt(SO_RCVBUF)` + `close()` a cada tick antes de checar `cur_idx > 0` em `L465`.
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/socket.c` (`L1757,L2236-L2239,L3436`: `SO_BINDTODEVICE` usa `SV_STRING` e `setopt` retorna `true` em sucesso).
- **Sugestão (se Nota < S):** Retornar `null` imediatamente quando `dev` é não-vazio e `cur_idx <= 0`:
  - **Antes (`L457-L465`):**
    ```js
    	let s = socket.create(socket.AF_INET, socket.SOCK_RAW | socket.SOCK_NONBLOCK, 1);
    	if (!s)
    		return null;
    ```
  - **Depois:**
    ```js
    	if (dev && cur_idx <= 0)
    		return null;
    	let s = socket.create(socket.AF_INET, socket.SOCK_RAW | socket.SOCK_NONBLOCK, 1);
    	if (!s)
    		return null;
    ```
  - **Impacto:** Economiza 3 syscalls/s durante interface WAN ausente.

### `resolve_ipv4()` (`root/usr/lib/ark/ark-netwatchd.uc:L479-L495`) — Nota: D
- **O que faz e papel arquitetural:** Resolve hostnames em IPv4 com cache de 300 segundos em memória (`dns_cache`), passando literais IPv4 direto.
- **Contrato / forma correta de chamar:** `resolve_ipv4(host, now)` -> string IPv4 ou `null`. Lê/escreve `dns_cache`.
- **Chamadores reais e ordem:** `run_multi_probes()` (`L542`).
- **Auditoria de engenharia:** **Achado `L3-P0-101` (Bug P0 comprovado):**
  1. Em `L485-L488`, o código acessa **`addrs[0].address`**, mas `ucode` `socket.addrinfo()` retorna objetos `AddressInfo` onde o IP fica aninhado em **`addrs[0].addr.address`**! Como `addrs[0].address` é SEMPRE `null`:
     - **100% dos alvos configurados por hostname (ex.: `cloudflare.com`, `dns.google`, servidores de jogos) falham permanentemente com `DOWN` / `DNS_ERR`!**
     - Como `dns_cache[host]` nunca é preenchido, `socket.addrinfo()` (wrapper síncrono de `getaddrinfo(3)`) executa **a cada 1 segundo**, travando toda a thread do `uloop` (inclusive `SIGUSR1` da UI e todas as outras sondas) por 5–15 segundos sempre que o DNS atrasar ou a WAN cair!
  2. Mesmo após corrigir `.addr.address`, falta **cache negativo** (ex.: 30s de backoff em falha de resolução) para impedir que um hostname inválido/sem DNS bloqueie o daemon em `getaddrinfo()` a cada segundo durante quedas de WAN.
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/socket.c` (`L1469-L1516`, `st_addrinfo` + `ai_addr_to_uv` -> propriedade `addr` contendo `{ family, address, port }`; `L2755-L2812`, `uc_socket_addrinfo`). Também em `https://ucode-lang.org/module-socket.html` (`AddressInfo.addr.address`).
- **Sugestão (se Nota < S):** Corrigir para `addrs[0].addr.address` e adicionar cache negativo curto (30s):
  - **Antes (`L482-L494`):**
    ```js
    	let c = dns_cache[host];
    	if (c && (now - c.ts) < 300 && c.ip)
    		return c.ip;
    	let addrs = socket.addrinfo(host, null, { family: socket.AF_INET });
    	if (addrs && length(addrs) > 0 && addrs[0].address) {
    		dns_cache[host] = { ip: addrs[0].address, ts: now };
    		return addrs[0].address;
    	}
    	if (c && c.ip) {
    		dns_cache[host] = { ip: c.ip, ts: now - 285 };
    		return c.ip;
    	}
    	return null;
    ```
  - **Depois:**
    ```js
    	let c = dns_cache[host];
    	if (c && c.ip && (now - c.ts) < 300)
    		return c.ip;
    	if (c && !c.ip && (now - c.ts) < 30)
    		return null;
    	let addrs = socket.addrinfo(host, null, { family: socket.AF_INET });
    	let resolved = (addrs && length(addrs) > 0 && addrs[0].addr && addrs[0].addr.address)
    		? addrs[0].addr.address : null;
    	if (resolved) {
    		dns_cache[host] = { ip: resolved, ts: now };
    		return resolved;
    	}
    	if (c && c.ip) {
    		dns_cache[host] = { ip: c.ip, ts: now - 285 };
    		return c.ip;
    	}
    	dns_cache[host] = { ip: null, ts: now };
    	return null;
    ```
  - **Impacto:** Restaura 100% do monitoramento de alvos por domínio e evita bloqueio de 5–15s/tick do daemon quando DNS está fora.

### `build_udp_payload()` (`root/usr/lib/ark/ark-netwatchd.uc:L497-L512`) — Nota: S
- **O que faz e papel arquitetural:** Gera payload UDP específico por protocolo para portas 53 (DNS query A `cloudflare.com`), 123 (NTPv3 client 48B), 3478/19302 (STUN Binding Request 20B) ou sonda genérica.
- **Contrato / forma correta de chamar:** `build_udp_payload(port, t0)` — `port` inteiro, `t0` array `[sec, nsec]` de `clock(true)`. Retorna byte string.
- **Chamadores reais e ordem:** `run_multi_probes()` (`L589`).
- **Auditoria de engenharia:** Pacotes válidos conforme especificações: DNS header 12B + QNAME `\x0acloudflare\x03com\x00` + QTYPE A + QCLASS IN; NTPv3 `0x1b` + 47 zero bytes (48B); STUN `0x0001` + len `0x0000` + magic cookie `0x2112a442` + 12B txn ID (20B).
- **Confronto com upstream:** RFC 1035 §4.1, RFC 5905 §7.3 (NTP 48B), RFC 5389 §6 (STUN 20B).
- **Sugestão (se Nota < S):** N/A.

### `run_multi_probes()` (`root/usr/lib/ark/ark-netwatchd.uc:L514-L716`) — Nota: D
- **O que faz e papel arquitetural:** Motor paralelo non-blocking que dispara sondas ICMP Echo e UDP para todos os alvos num único tick, fazendo multiplexação via `socket.poll()` com orçamento de 900 ms.
- **Contrato / forma correta de chamar:** `run_multi_probes(targets, bind_dev, now)` -> array de objetos `{ icmp_st, icmp_ms, ttl, udp_st, udp_ms, udp_detail }`. Usa globais `tick_count`, `icmp_id`, `icmp_sock`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1222`).
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-102` (Bug P0 — `EINTR` em `socket.poll()` gera perda falsa de 100%):** Em `L631-L635`, `let evs = socket.poll(rem, ...specs); if (!evs || length(evs) == 0) break;`. Em `ucode/lib/socket.c:L2900-L2907`, `poll()` **não retenta em `EINTR`** e retorna `null`. Como `libubox/uloop.c:L551,L621` instala handlers para `SIGCHLD`, `SIGUSR1`, `SIGHUP` com `sa_flags = 0` (e `poll(2)` nunca é reiniciado por `SA_RESTART`), qualquer sinal entregue durante a janela de espera — **inclusive toda vez que o usuário abre Histórico/Exportar (`SIGUSR1`), a cada 5 min no `spawn_persist_flush_async` (`SIGUSR1` + `SIGCHLD`), ou a cada 15s no `ark_pppoe_passive_mtu_heal` (`SIGCHLD`)** — faz `socket.poll()` retornar `null` e `break`, marcando todos os alvos em voo como `DOWN` e disparando falsos `ISP_OUTAGE`!
  2. **Achado `L3-P1-101` (Risco de busy-spin 100% CPU por 900 ms em `POLLERR` de `s_icmp` + imprecisão de RTT):**
     - `poll(2)` sempre entrega `POLLERR`/`POLLHUP`/`POLLNVAL` em `revents` mesmo sem requisitá-los em `events`. Se `s_icmp` retornar `rev = POLLERR` enquanto `icmp_wait > 0`, `L642` marca `any_ready = true`, `s_icmp.recvmsg(512)` retorna `null` (sem ler `MSG_ERRQUEUE`), `icmp_wait` não decrementa, e o `while` externo faz busy-spin por 900 ms a 100% CPU.
     - `t0` (`L538`) é tomado uma única vez antes do loop de `resolve_ipv4` + envio; qualquer atraso no alvo `0` soma-se ao RTT dos alvos `1..N`.
     - `L659` não valida `msg.address.address == expected_ip` (baixa probabilidade com `icmp_id`+`seq`, mas defensável) e `base_seq` reserva 5 bits (32 alvos/tick).
  3. **Conformidade positiva (`AL-ARK-026`, `AL-ARK-027`):** `socket.poll(rem, ...specs)` passa timeout primeiro e trata `revents == 0` corretamente (`L640`); retry de `s_icmp.send()` (`L556-L563`) reabre o socket em `ENODEV` após reconexão PPPoE; todos os sockets UDP são fechados em `L709-L714` sem vazamento de FDs.
- **Confronto com upstream:**
  - `https://github.com/jow-/ucode/blob/master/lib/socket.c` (`L2873-L2916`, `uc_socket_poll`: `poll()` retorna `-1/EINTR` -> `null`; `L2478-L2501`, `uc_socket_error`).
  - `https://raw.githubusercontent.com/openwrt/libubox/master/uloop.c` (`L551,L621`: `sa_flags = 0`).
  - `https://man7.org/linux/man-pages/man7/signal.7.html` (`L624-L625`: `poll(2)` nunca é reiniciada automaticamente após handler de sinal).
- **Sugestão (se Nota < S):** Retentar `EINTR` em `socket.poll()`, tratar `POLLERR|POLLHUP|POLLNVAL` em `s_icmp` e registrar `t_sent[i]` por alvo:
  - **Antes (`L631-L648`):**
    ```js
    		let evs = socket.poll(rem, ...specs);
    		let tr = clock(true);
    		let rtt = ((tr[0] - t0[0]) * 1000.0) + ((tr[1] - t0[1]) / 1000000.0);
    		if (!evs || length(evs) == 0)
    			break;
    		...
    			if (meta.kind == "icmp") {
    				while (icmp_wait > 0) {
    					let msg = s_icmp.recvmsg(512);
    ```
  - **Depois:**
    ```js
    		let evs = socket.poll(rem, ...specs);
    		let tr = clock(true);
    		let rtt = ((tr[0] - t0[0]) * 1000.0) + ((tr[1] - t0[1]) / 1000000.0);
    		if (!evs) {
    			if (socket.error(true) == 4) // EINTR
    				continue;
    			break;
    		}
    		if (length(evs) == 0)
    			break;
    		...
    			if (meta.kind == "icmp") {
    				if (rev & (socket.POLLERR | socket.POLLHUP | socket.POLLNVAL)) {
    					try { icmp_sock.close(); } catch(e) {}
    					icmp_sock = null; icmp_bound_ifindex = 0; s_icmp = null;
    					icmp_wait = 0;
    					continue;
    				}
    				while (icmp_wait > 0) {
    					let msg = s_icmp.recvmsg(512);
    ```
  - **Impacto:** Elimina 100% das perdas falsas por `EINTR` e elimina qualquer possibilidade de busy-spin em `POLLERR`.

### `get_target_state()` (`root/usr/lib/ark/ark-netwatchd.uc:L718-L757`) — Nota: A
- **O que faz e papel arquitetural:** Carrega sob demanda (e mantém em cache RAM `target_states[tkey]`) os contadores acumulados e a janela de 30 amostras RTT de um alvo a partir de `STATE_DIR/t_<tkey>.{state,win}`.
- **Contrato / forma correta de chamar:** `get_target_state(tkey)` -> objeto mutável de estado do alvo.
- **Chamadores reais e ordem:** `collect_tick()` (`L1239`).
- **Auditoria de engenharia:** Valida `rwin` contra `/^[0123]*$/` e limita `st.win` a 30 amostras. Contudo, alvos removidos pelo usuário da lista `cfg.targets` permanecem no dicionário `target_states` indefinidamente até `SIGHUP` (clear) ou restart, continuando a ser reescritos em `flush_ram_to_tmpfs()` (`L947-L961`).
- **Confronto com upstream:** `fs.readfile()`, `slice()` conformes com `ucode`.
- **Sugestão (se Nota < S):** Podar chaves ausentes de `targets` em `target_states` quando `cfg.targets` mudar:
  - **Antes:** Sem poda de chaves antigas em `target_states`.
  - **Depois:** Ao detectar alteração de `cfg.targets` em `load_config()`, limpar chaves órfãs de `target_states`.
  - **Impacto:** Evita crescimento lento de memória e arquivos `.state` órfãos em tmpfs.

### `calc_p95()` (`root/usr/lib/ark/ark-netwatchd.uc:L759-L772`) — Nota: A
- **O que faz e papel arquitetural:** Insere nova amostra na janela móvel de 30 elementos, ordena cópia e retorna o percentil 95 formatado com 1 casa decimal.
- **Contrato / forma correta de chamar:** `calc_p95(win_arr, new_val)` — muta `win_arr` in-place; retorna string `"%.1f"`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1340,L1342`).
- **Auditoria de engenharia:** A função em si é correta e limpa (`shift()` em janela de 30 elementos é O(30)). O defeito está no chamador `collect_tick:L1342` que passa `new_val = 0.0` em ticks com falha (`L3-P2-101`), o que polui `st.win` com zeros e derruba artificialmente o P95 durante quedas (em vez de calcular o P95 apenas sobre as amostras válidas já existentes em `st.win` ou não inserir `0.0`). Nota: o comportamento veio de paridade com `netwatch.sh:L1320`.
- **Confronto com upstream:** `sort()`, `slice()`, `shift()` conformes com `ucode` `lib.c`.
- **Sugestão (se Nota < S):** Permitir consulta sem mutação (`new_val == null`) para ticks falhos não injetarem `0.0`:
  - **Antes (`L759-L763`):**
    ```js
    function calc_p95(win_arr, new_val) {
    	push(win_arr, new_val);
    	if (length(win_arr) > 30)
    		shift(win_arr);
    ```
  - **Depois:**
    ```js
    function calc_p95(win_arr, new_val) {
    	if (new_val != null && new_val > 0.0) {
    		push(win_arr, new_val);
    		if (length(win_arr) > 30)
    			shift(win_arr);
    	}
    ```
  - **Impacto:** P95 reflete a latência real das respostas recebidas sem cair para `0.0 ms` durante perda de pacotes.

### `append_minute_ram()` (`root/usr/lib/ark/ark-netwatchd.uc:L774-L825`) — Nota: A
- **O que faz e papel arquitetural:** Agrega amostras de 1 segundo em buckets de 1 minuto no ring buffer `minute_rows` mantendo média de RTT, pico de jitter, média de perda e pior código de severidade.
- **Contrato / forma correta de chamar:** `append_minute_ram(now, code, i1, ud, jt, ls, i2)` — muta globais `cur_min` e `minute_rows`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1443`).
- **Auditoria de engenharia:** Mantém paridade fiel com `_netwatch_append_minute()` de `netwatch.sh:L695`. Em `L822-L823`, ao atingir `tier.min_max` (até 43.200 no tier USB), `slice(minute_rows, -tier.min_max)` aloca um novo array de 43.200 ponteiros uma vez por minuto; usar `while (length(minute_rows) > tier.min_max) shift(minute_rows);` ou ring buffer evita picos de alocação.
- **Confronto com upstream:** `ucode` arrays em `lib.c`.
- **Sugestão (se Nota < S):** Usar `shift(minute_rows)` quando exceder `tier.min_max` em 1 elemento:
  - **Antes (`L822-L823`):**
    ```js
    		if (length(minute_rows) > tier.min_max)
    			minute_rows = slice(minute_rows, -tier.min_max);
    ```
  - **Depois:**
    ```js
    		while (length(minute_rows) > tier.min_max)
    			shift(minute_rows);
    ```
  - **Impacto:** Reduz pico de alocação de RAM no tier USB (43.200 entradas).

### `write_status_json()` (`root/usr/lib/ark/ark-netwatchd.uc:L827-L909`) — Nota: A
- **O que faz e papel arquitetural:** Monta e grava atomicamente `/tmp/ark-netwatch/status.json` consumido pela UI LuCI (`netwatch_status_json`).
- **Contrato / forma correta de chamar:** `write_status_json(now, running, completed, verdict_code, verdict_text, wan_rx_s, wan_tx_s, targets_json, trace_hint)` — lê `cfg`, `tier`, `wan`, `events_rows`, `open_inc`, `closed_events_json`, `fine_rows`, `global_stats`, `ram_bytes_est`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1135,L1536`), `SIGHUP` (`L1595`).
- **Auditoria de engenharia:** Uso correto de `atomic_write()`, `jstr()` e `jbool()`. Pequena fragilidade: `global_stats.avg_jit` (`L902`) é interpolado sem `to_num()` após vir cru de `STATE_DIR/global.stats` no boot (`L1016`) — caso o arquivo de estado esteja corrompido, o primeiro `status.json` antes do primeiro tick pode ter JSON inválido.
- **Confronto com upstream:** RFC 8259.
- **Sugestão (se Nota < S):** Garantir formato numérico em `L902`:
  - **Antes (`L902`):**
    ```js
    		"    \"avg_jitter_ms\": " + global_stats.avg_jit + "\n" +
    ```
  - **Depois:**
    ```js
    		"    \"avg_jitter_ms\": " + sprintf("%.1f", to_num(global_stats.avg_jit)) + "\n" +
    ```
  - **Impacto:** Elimina risco residual de JSON inválido no bootstrap.

### `write_open_incident_file()` (`root/usr/lib/ark/ark-netwatchd.uc:L911-L922`) — Nota: B
- **O que faz e papel arquitetural:** Persiste em tmpfs (`STATE_DIR/open_incident.state`) o incidente atualmente aberto (ou remove o arquivo quando fechado) para leitura por `netwatch_history_json`.
- **Contrato / forma correta de chamar:** `write_open_incident_file()` — lê global `open_inc`.
- **Chamadores reais e ordem:** `flush_ram_to_tmpfs()` (`L938`), `collect_tick()` (`L1480,L1494`).
- **Auditoria de engenharia:** **Achado `L3-P2-101`:** Usa `fs.writefile(p, line)` diretamente (não atômico — trunca `O_TRUNC` antes de escrever) enquanto `netwatch_history_json` lê o arquivo concorrentemente, podendo ler arquivo vazio/parcial. Além disso, `open_inc.aff` (labels do usuário), `open_inc.sum` e `open_inc.tr` não removem `|` nem `\n`, quebrando o delimitador `|` no parser `L1033` e no `awk` de `netwatch.sh`.
- **Confronto com upstream:** `fs.writefile()` chama `fopen(path, "w")` (`https://github.com/jow-/ucode/blob/master/lib/fs.c`, `L3160`).
- **Sugestão (se Nota < S):** Sanitizar `|`/`\r`/`\n` e usar `atomic_write()`:
  - **Antes (`L917-L921`):**
    ```js
    	let line = sprintf("%d|%d|%s|%s|%s|%s|%s|%s|%s|%s|%s\n",
    		open_inc.start_ts, open_inc.last_ts, open_inc.code, open_inc.aff, ...);
    	fs.writefile(p, line);
    ```
  - **Depois:**
    ```js
    	let clean = (s) => replace("" + (s || ""), /[|\r\n\t]+/g, " ");
    	let line = sprintf("%d|%d|%s|%s|%s|%d|%.1f|%.1f|%s|%s|%s\n",
    		open_inc.start_ts, open_inc.last_ts, clean(open_inc.code), clean(open_inc.aff),
    		clean(open_inc.proto), to_int(open_inc.loss, 0), to_num(open_inc.peak), to_num(open_inc.jit),
    		clean(open_inc.wan), clean(open_inc.sum), clean(open_inc.tr));
    	atomic_write(p, line);
    ```
  - **Impacto:** Elimina leituras truncadas pela UI e quebra de delimitador em `open_incident.state`.

### `flush_ram_to_tmpfs()` (`root/usr/lib/ark/ark-netwatchd.uc:L924-L967`) — Nota: B
- **O que faz e papel arquitetural:** Descarrega os ring buffers de memória (`fine_rows`, `minute_rows`, `events_rows`, `global_stats`, `prev_wan`, `target_states`) para `/tmp/ark-netwatch/` a cada 30s, em `SIGUSR1` ou no shutdown.
- **Contrato / forma correta de chamar:** `flush_ram_to_tmpfs(write_stamp)` — `write_stamp` booleano (grava `flush.stamp` para sincronizar `_netwatch_sync_daemon_ram`).
- **Chamadores reais e ordem:** `spawn_persist_flush_async()` (`L1070`), `graceful_shutdown()` (`L1084`), `collect_tick()` (`L1545`), `SIGUSR1` (`L1575`).
- **Auditoria de engenharia:** **Achado `L3-P1-104`:** Em tier USB (`tier.min_max = 43200`, 30 dias), `join("\n", minute_rows)` (`L931`) concatena ~2,5 MB em uma string única na heap do `ucode` e reescreve um arquivo temporário + `rename` de ~2,5 MB em tmpfs **a cada 30 segundos** (`L1544`), gerando pico momentâneo de ~5 MB de RAM e churn de CPU mesmo quando apenas a última linha mudou! Além disso, `L939-L960` gravam `global.stats`, `wan.prev`, `t_*.state` e `t_*.win` via `fs.writefile` não-atômico, e `L966` grava `flush.stamp` com `fs.writefile` (aceitável por ser marcador).
- **Confronto com upstream:** `fs.writefile()` / `fs.rename()` em `https://github.com/jow-/ucode/blob/master/lib/fs.c`.
- **Sugestão (se Nota < S):** Rastrear `dirty_minute` separado de `dirty_fine` (ou reescrever `minute.csv` apenas quando solicitado via `SIGUSR1`/persistência ou a cada 5 min no tier USB) e usar `atomic_write` para os arquivos de estado:
  - **Antes (`L930-L931`):**
    ```js
    	if (length(minute_rows) > 0)
    		atomic_write(RAM_DIR + "/minute.csv", join("\n", minute_rows) + "\n");
    ```
  - **Depois:**
    ```js
    	if (length(minute_rows) > 0 && (write_stamp || shutting_down || (tick_count % 300) == 0 || !fs.stat(RAM_DIR + "/minute.csv")))
    		atomic_write(RAM_DIR + "/minute.csv", join("\n", minute_rows) + "\n");
    ```
  - **Impacto:** Reduz em ~10x a alocação de heap e escritas tmpfs de `minute.csv` no tier USB (mantendo atualização instantânea sob demanda em `SIGUSR1` quando a UI abre Histórico).

### `bootstrap_from_tmpfs()` (`root/usr/lib/ark/ark-netwatchd.uc:L969-L1051`) — Nota: A
- **O que faz e papel arquitetural:** Restaura snapshot persistente (se `minute.csv` não existir em tmpfs) e recarrega todos os buffers e estados de `/tmp/ark-netwatch/` para a RAM no início do daemon.
- **Contrato / forma correta de chamar:** `bootstrap_from_tmpfs()` — chamado 1x no boot antes de `uloop.init()`. Requer `detect_storage_tier()` prévio.
- **Chamadores reais e ordem:** Entrypoint (`L1569`).
- **Auditoria de engenharia:** Boa recuperação de estado entre reinícios. Pequeno detalhe em `L1016` (`global_stats.avg_jit = gf[1] || "0.0"` sem sanitização numérica via `to_num()`). Uso síncrono de `system()` em `L974` é aceitável porque ocorre apenas 1x no boot antes do loop de eventos.
- **Confronto com upstream:** `system()` em `https://github.com/jow-/ucode/blob/master/lib.c` (`L4294`).
- **Sugestão (se Nota < S):** Validar `gf[1]` numericamente em `L1016`:
  - **Antes (`L1016`):**
    ```js
    			global_stats.avg_jit = gf[1] || "0.0";
    ```
  - **Depois:**
    ```js
    			global_stats.avg_jit = sprintf("%.1f", to_num(gf[1]));
    ```
  - **Impacto:** Impede propagação de string corrompida em `global.stats` para `status.json`.

### `spawn_ondrop_trace()` (`root/usr/lib/ark/ark-netwatchd.uc:L1053-L1067`) — Nota: A
- **O que faz e papel arquitetural:** Dispara traceroute assíncrono não-bloqueante (`uloop.process`) no primeiro incidente prolongado (`>= 2s`, throttle 600s) e atualiza `trace_hint_cache` ao término.
- **Contrato / forma correta de chamar:** `spawn_ondrop_trace(host, bind_dev)` — requer `uloop.init()`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1469`).
- **Auditoria de engenharia:** Valida `valid_host(host)` e remove `'` antes de interpolar dentro de aspas simples em `/bin/sh -c` (seguro contra command injection). `uloop.process` fixa o handle até o término do filho e libera automaticamente em `uc_uloop_process_cb` (sem vazamento de memória). Nota: `bind_dev` poderia também ser validado contra `/^[A-Za-z0-9_.-]+$/` em vez de apenas remover `'`. Além disso, ao terminar, o `SIGCHLD` deste filho aciona `L3-P0-102` caso ocorra durante `socket.poll()`.
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/uloop.c` (`L1173-L1185`, `uc_uloop_process_cb`; `L1338-L1372`, `uc_uloop_process`).
- **Sugestão (se Nota < S):** Restringir `bind_dev` a caracteres válidos de interface Linux:
  - **Antes (`L1059`):**
    ```js
    		"'" + replace(bind_dev || "", /'/g, "") + "'",
    ```
  - **Depois:**
    ```js
    		"'" + replace(bind_dev || "", /[^A-Za-z0-9_.:-]/g, "") + "'",
    ```
  - **Impacto:** Hardening de defesa em profundidade contra nomes de interface anômalos.

### `spawn_persist_flush_async()` (`root/usr/lib/ark/ark-netwatchd.uc:L1069-L1074`) — Nota: C
- **O que faz e papel arquitetural:** Persiste periodicamente (a cada 5 min) o snapshot comprimido (`snapshot.tar.gz`) em USB ou flash via `netwatch_flush_persist` assíncrono.
- **Contrato / forma correta de chamar:** `spawn_persist_flush_async()` — requer `uloop.init()`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1547`, `tick_count % 300 == 0`).
- **Auditoria de engenharia:** **Achado `L3-P1-102`:** `L1070` já chama `flush_ram_to_tmpfs(false)` de forma síncrona, e imediatamente `L1071` dispara `netwatch_flush_persist` sem indicar que a RAM já foi sincronizada. Dentro de `root/usr/lib/ark/modules/netwatch.sh:L1555`, `netwatch_flush_persist` chama `_netwatch_sync_daemon_ram()` (`L1605-L1623`), que lê `/var/run/ark-netwatchd.pid`, envia **`SIGUSR1` de volta ao próprio daemon**, força um **segundo flush completo** (`flush_ram_to_tmpfs(true)`) e ainda dispara `SIGUSR1` + `SIGCHLD` que interrompem `socket.poll()` (`L3-P0-102`)!
- **Confronto com upstream:** `uloop.process(exe, args, env, cb)` aceita tabela `env` no 3º argumento (`https://github.com/jow-/ucode/blob/master/lib/uloop.c`, `L1342,L1349`).
- **Sugestão (se Nota < S):** Passar variável de ambiente (ex.: `ARK_NETWATCH_SKIP_SYNC: "1"`, checada no topo de `_netwatch_sync_daemon_ram`) no 3º argumento de `uloop.process`:
  - **Antes (`L1071-L1073`):**
    ```js
    	uloop.process("/bin/sh", ["-c",
    		'. /usr/lib/ark/common.sh; ...; netwatch_flush_persist >/dev/null 2>&1 || true'
    	], null, () => {});
    ```
  - **Depois:**
    ```js
    	uloop.process("/bin/sh", ["-c",
    		'. /usr/lib/ark/common.sh; ...; netwatch_flush_persist >/dev/null 2>&1 || true'
    	], { ARK_NETWATCH_SKIP_SYNC: "1" }, () => {});
    ```
  - **Impacto:** Elimina flush duplicado em tmpfs, um fork extra de `ucode` e auto-sinalização `SIGUSR1` a cada 5 minutos.

### `graceful_shutdown()` (`root/usr/lib/ark/ark-netwatchd.uc:L1076-L1096`) — Nota: C
- **O que faz e papel arquitetural:** Encerra o daemon de forma ordenada em `SIGTERM`/`SIGINT`, desativação UCI ou fim de teste cronometrado, descarregando RAM -> tmpfs -> snapshot persistente e liberando sockets/ubus/PID.
- **Contrato / forma correta de chamar:** `graceful_shutdown()` — idempotente via guarda `shutting_down`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1123,L1540`), handlers `SIGTERM` (`L1599`) e `SIGINT` (`L1600`).
- **Auditoria de engenharia:** **Achado `L3-P1-102` e `L3-P1-104`:**
  1. `L1094` (`fs.unlink(PID_FILE)`) ocorre **depois** de `L1085` (`system('... netwatch_flush_persist ...')`). Enquanto `ark-netwatchd.uc` está bloqueado sincronamente em `system()`, o processo filho chama `_netwatch_sync_daemon_ram()`, vê `/var/run/ark-netwatchd.pid` ainda vivo, envia `SIGUSR1` ao pai bloqueado e instancia um segundo processo `ucode` que faz polling por 155 ms esperando `flush.stamp` que nunca será escrito!
  2. Quando acionada por término normal (`cfg.enabled != "1"` em `L1123` ou `completed == true` em `L1540`), `graceful_shutdown()` encerra o processo com código `0`, porém `/etc/init.d/ark-netwatch:L24` usa `procd_set_param respawn 3600 5 5` (sem `respawn_on_failure`). Segundo `procd/service/instance.c:L1410,L2119`, o `procd` respawna o processo 5 vezes seguidas a cada 5s e registra erro espúrio `"is in a crash loop"`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L913-L926, L1405-L1415, L2119`).
- **Sugestão (se Nota < S):** Remover `PID_FILE` **antes** de `system(... netwatch_flush_persist ...)` e acionar `/etc/init.d/ark-netwatch stop` (ou usar `procd` reload/stop) ao concluir teste cronometrado:
  - **Antes (`L1084-L1095`):**
    ```js
    	flush_ram_to_tmpfs(false);
    	system('/bin/sh -c "... netwatch_flush_persist >/dev/null 2>&1 || true"');
    	...
    	fs.unlink(PID_FILE);
    	uloop.end();
    ```
  - **Depois:**
    ```js
    	flush_ram_to_tmpfs(false);
    	fs.unlink(PID_FILE);
    	system('/bin/sh -c "ARK_NETWATCH_SKIP_SYNC=1; export ARK_NETWATCH_SKIP_SYNC; ... netwatch_flush_persist >/dev/null 2>&1 || true"');
    	...
    	uloop.end();
    ```
  - **Impacto:** Elimina stall de 155 ms + fork `ucode` desperdiçado no shutdown e impede auto-sinal `SIGUSR1` pendente.

### `schedule_next_tick()` (`root/usr/lib/ark/ark-netwatchd.uc:L1100-L1112`) — Nota: S
- **O que faz e papel arquitetural:** Agenda a próxima execução de `collect_tick` mantendo cadência estável de 1 Hz compensada pelo tempo gasto na iteração (mínimo 50 ms).
- **Contrato / forma correta de chamar:** `schedule_next_tick(t_start)` — `t_start` obtido de `clock(true)`. Muta `tick_timer`.
- **Chamadores reais e ordem:** `collect_tick()` (`L1140,L1549`).
- **Auditoria de engenharia:** Usa `clock(true)` (`CLOCK_MONOTONIC`), imune a saltos de NTP, e reaproveita o mesmo objeto `uloop.timer` via `tick_timer.set(wait_ms)` sem alocar novos timers.
- **Confronto com upstream:** `clock(true)` usa `CLOCK_MONOTONIC` (`https://github.com/jow-/ucode/blob/master/lib.c`, `L5622`); `timer.set()` verificado em `https://github.com/jow-/ucode/blob/master/lib/uloop.c` (`L500-L525`).
- **Sugestão (se Nota < S):** N/A.

### `collect_tick()` (`root/usr/lib/ark/ark-netwatchd.uc:L1114-L1550`) — Nota: D
- **O que faz e papel arquitetural:** Loop principal por tick (1 Hz): recarrega config/WAN, mede banda WAN (com compensação de Hybrid Flow Offload), dispara `run_multi_probes()`, atualiza estatísticas/jitter/P95/veredito, gerencia máquina de estados de incidentes, executa MTU heal passivo PPPoE, verifica expiração cronometrada e persiste `status.json`/tmpfs/flash.
- **Contrato / forma correta de chamar:** Callback de `uloop.timer` sem argumentos (`collect_tick = function()`). Opera sobre todo estado global do daemon.
- **Chamadores reais e ordem:** `schedule_next_tick()` (`L1109`), entrypoint (`L1602`).
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-103` (Bug P0 — Cegueira total durante quedas de WAN/PPPoE):** Em `L1133-L1142`, `if (!wan.l3_dev || (!wan.wan_ip && !wan.gw_ip))` retorna imediatamente sem rodar sondas e **só** escreve `status.json` se o arquivo não existir. Ao contrário de `netwatch.sh:L1036`, que restringe esse retorno antecipado a `sys_up < 90` (espera pós-boot), aqui **qualquer queda real da sessão PPPoE ou DHCP após o boot** zera `wan.wan_ip` e `wan.gw_ip`, fazendo o daemon **parar de registrar amostras, congelar `status.json` no último `"HEALTHY"` e ocultar 100% da duração do incidente `PPPOE_SESSION_RESET`/`ISP_OUTAGE`**!
  2. **Achado `L3-P1-103` (Polling excessivo em degradação):** `L1448` chama `refresh_wan_and_sqm()` em **todo tick** (`1 Hz`) enquanto `verdict_code != "HEALTHY"`, causando 1–3 RPCs `ubus` + 2 parses UCI por segundo.
  3. **Achado `L3-P1-104` (Cópia O(N) por segundo em `fine_rows` + crash-loop procd ao expirar):** `L1441` faz `fine_rows = slice(fine_rows, -tier.fine_max)` (copia 3.600 ponteiros toda vez a 1 Hz) em vez de `shift(fine_rows)`. E `L1514-L1542` encerra com `exit 0` mantendo `procd` em 5 respawns espúrios.
  4. **Achado `L3-P2-101` (P95 com `0.0`, delimitadores TSV e relógio wall-clock em cooldowns):** `L1342` injeta `0.0` em `st.win` durante falha; `L1486` e `L1527` gravam `open_inc.aff`/`sum`/`tr` em `events.tsv` sem limpar `\t`/`\r`/`\n`; `last_trace_ts` (`L1464`) e `last_pmtud_ts` (`L1500`) usam wall-clock `time()` em vez de `clock(true)[0]` (salto regressivo de NTP trava cooldowns).
  5. **Pontos corretos:** Compensação de `rx_bytes` sob `/tmp/ark-hybrid-offload.nft` (`L1151-L1160`) com guarda `prev_wan.rx_src == rx_src` (`L1173`) evita picos falsos; checagem de `mtu > 1492` (`L1502-L1503`) evita fork quando MTU é padrão 1492.
- **Confronto com upstream:** `clock(true)` (`CLOCK_MONOTONIC`) em `https://github.com/jow-/ucode/blob/master/lib.c` (`L5622`); paridade de guarda pós-boot em `root/usr/lib/ark/modules/netwatch.sh:L1036`.
- **Sugestão (se Nota < S):** Restringir o retorno antecipado `IDLE` apenas ao período inicial pós-boot (`uptime < 90 && length(fine_rows) == 0 && !prev_wan`), usar `shift(fine_rows)` e `clock(true)[0]` para cooldowns:
  - **Antes (`L1133-L1142`, `L1440-L1441`):**
    ```js
    	if (!wan.l3_dev || (!wan.wan_ip && !wan.gw_ip)) {
    		if (!fs.stat(RAM_DIR + "/status.json")) {
    			write_status_json(now, true, false, "IDLE",
    				"Aguardando conexão inicial da WAN (PPPoE/DHCP) pós-boot...",
    				"0.00", "0.00", "", trace_hint_cache);
    		}
    		tick_count++;
    		schedule_next_tick(t_start);
    		return;
    	}
    ...
    	if (length(fine_rows) > tier.fine_max)
    		fine_rows = slice(fine_rows, -tier.fine_max);
    ```
  - **Depois:**
    ```js
    	let sys_up = t_start[0];
    	if ((!wan.l3_dev || (!wan.wan_ip && !wan.gw_ip)) && sys_up < 90 && length(fine_rows) == 0 && !prev_wan) {
    		if (!fs.stat(RAM_DIR + "/status.json")) {
    			write_status_json(now, true, false, "IDLE",
    				"Aguardando conexão inicial da WAN (PPPoE/DHCP) pós-boot...",
    				"0.00", "0.00", "", trace_hint_cache);
    		}
    		tick_count++;
    		schedule_next_tick(t_start);
    		return;
    	}
    ...
    	while (length(fine_rows) > tier.fine_max)
    		shift(fine_rows);
    ```
  - **Impacto:** Corrige bug P0 que tornava quedas de WAN/PPPoE invisíveis no NetWatch e reduz churn de GC a 1 Hz.

### Bloco Top-Level / Entrypoint (`root/usr/lib/ark/ark-netwatchd.uc:L1552-L1603`) — Nota: A
- **O que faz e papel arquitetural:** Inicializa config, valida singleton via `PID_FILE`, restaura estado de tmpfs/persistência, registra sinais `SIGUSR1`/`SIGHUP`/`SIGTERM`/`SIGINT` no `uloop` e inicia o timer inicial (10 ms).
- **Contrato / forma correta de chamar:** Invocado via `exec /usr/bin/ucode /usr/lib/ark/ark-netwatchd.uc run` a partir de `/usr/sbin/ark-netwatchd:L48`.
- **Chamadores reais e ordem:** `root/usr/sbin/ark-netwatchd:L48`, disparado por `root/etc/init.d/ark-netwatch:L23`.
- **Auditoria de engenharia:** **Achado `L3-P2-101`:** Em `L1563`, verifica apenas `fs.stat("/proc/" + old_pid + "/stat")` sem confirmar que `/proc/<old_pid>/comm` pertence a `ucode` ou `ark-netwatchd` (em caso de crash com `SIGKILL` + reutilização do PID por outro processo, o daemon recusa iniciar). `SIGHUP` (`L1578-L1597`) trata limpeza de memória (`netwatch_clear`) com elegância.
- **Confronto com upstream:** `uloop.signal("SIGUSR1", ...)` aceita nomes de sinais com prefixo `"SIG"` conforme `https://github.com/jow-/ucode/blob/master/lib/uloop.c` (`L2570-L2587`, `parse_signo`).
- **Sugestão (se Nota < S):** Validar `/proc/<old_pid>/comm` antes de abortar por PID existente:
  - **Antes (`L1563-L1564`):**
    ```js
    	if (old_pid > 0 && old_pid != my_pid && fs.stat("/proc/" + old_pid + "/stat"))
    		exit(0);
    ```
  - **Depois:**
    ```js
    	if (old_pid > 0 && old_pid != my_pid) {
    		let comm = trim(fs.readfile("/proc/" + old_pid + "/comm") || "");
    		if (comm == "ucode" || substr(comm, 0, 13) == "ark-netwatchd")
    			exit(0);
    	}
    ```
  - **Impacto:** Impede falso bloqueio de inicialização por reutilização de PID após crash abrupto.

---

## 2. `root/usr/lib/ark/ark-pppoe-padt.uc`

**Funções encontradas: 25 (`rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)' root/usr/lib/ark/ark-pppoe-padt.uc | wc -l` -> `25`, 0 arrow/reatribuídas) | Funções auditadas: 25/25 (+ bloco CLI dispatch `L436-L450`)**

### `root_path()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L14-L21`) — Nota: S
- **O que faz e papel arquitetural:** Prefixa caminhos absolutos com `ARK_ROOT` (sem barra final duplicada) para suportar testes em sandbox.
- **Contrato / forma correta de chamar:** `root_path(p)` — lê env `ARK_ROOT`; retorna string.
- **Chamadores reais e ordem:** `parse_network_uci_pppoe()` (`L131`), `read_mac_for_device()` (`L170`), `wait_for_carrier()` (`L269`), `cmd_record()` (`L281,L284`), `is_session_active()` (`L327`), `cmd_flush()` (`L342,L347,L363`), `cmd_status()` (`L404,L405`).
- **Auditoria de engenharia:** Normaliza trailing `/` de `ARK_ROOT` corretamente; zero side-effects.
- **Confronto com upstream:** `getenv()`, `substr()` nativos do `ucode` (`https://github.com/jow-/ucode/blob/master/lib.c`).
- **Sugestão (se Nota < S):** N/A.

### `mkdir_p()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L23-L38`) — Nota: S
- **O que faz e papel arquitetural:** Cria diretórios pais recursivamente (`0755`) antes de persistir `/etc/ark-pppoe-ledger.json`.
- **Contrato / forma correta de chamar:** `mkdir_p(dir_path)` -> `true`.
- **Chamadores reais e ordem:** `update_ledger_if_changed()` (`L205`).
- **Auditoria de engenharia:** Trata corretamente caminhos absolutos (`cur = ""`) e relativos (`cur = "."`) sem forks.
- **Confronto com upstream:** `fs.stat()`, `fs.mkdir()` em `https://github.com/jow-/ucode/blob/master/lib/fs.c`.
- **Sugestão (se Nota < S):** N/A.

### `detect_byteorder()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L40-L51`) — Nota: A
- **O que faz e papel arquitetural:** Determina endianness da CPU (`"little"` ou `"big"`) para decodificar corretamente a coluna `Id` (`__be16` impresso em ordem de host) de `/proc/net/pppoe`.
- **Contrato / forma correta de chamar:** `detect_byteorder()` — respeita env `ARK_PROC_BYTEORDER` (`little`|`big`); retorna `"little"` ou `"big"`.
- **Chamadores reais e ordem:** `cmd_record()` (`L280`), `cmd_flush()` (`L347`), `cmd_status()` (`L405`).
- **Auditoria de engenharia:** Funciona para todas as arquiteturas principais OpenWrt (`mips`, `mipsel`, `arm`, `aarch64`, `x86_64`, `powerpc`), porém faz fork de `uname -m` via `fs.popen()` e não cobre `armeb`/`aarch64_be`. Ler byte 5 (`EI_DATA`) do cabeçalho ELF `/proc/self/exe` é zero-fork e exato em qualquer arquitetura Linux.
- **Confronto com upstream:** `fs.popen()` em `https://github.com/jow-/ucode/blob/master/lib/fs.c`; ELF `EI_DATA` (`ELFDATA2LSB=1`, `ELFDATA2MSB=2`, `elf(5)`).
- **Sugestão (se Nota < S):** Ler `EI_DATA` de `/proc/self/exe` (com fallback `uname -m`):
  - **Antes (`L44-L50`):**
    ```js
    	let p = fs.popen("uname -m 2>/dev/null");
    	let arch = p ? trim(p.read("all") || "") : "";
    	if (p)
    		p.close();
    	if (match(arch, /^(mips(64)?|ppc|powerpc|m68k|s390)/) && !match(arch, /(el|le)$/))
    		return "big";
    	return "little";
    ```
  - **Depois:**
    ```js
    	let hdr = fs.readfile("/proc/self/exe", 6);
    	if (hdr && length(hdr) >= 6)
    		return (ord(hdr, 5) == 2) ? "big" : "little";
    	return "little";
    ```
  - **Impacto:** Elimina 1 fork de shell por invocação e cobre 100% das arquiteturas big-endian (`armeb`, `aarch64_be`, `mips*`).

### `u16_be()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L53-L55`) — Nota: S
- **O que faz e papel arquitetural:** Empacota inteiro de 16 bits em 2 bytes Big-Endian (network byte order).
- **Contrato / forma correta de chamar:** `u16_be(val)` -> byte string de 2 bytes.
- **Chamadores reais e ordem:** `proc_sid_to_u16()` (`L63`), `build_pppoe_tlv()` (`L218`), `build_padt_frame()` (`L236,L239,L241`).
- **Auditoria de engenharia:** Uso correto de `chr(hi, lo)` com máscaras `& 0xff`.
- **Confronto com upstream:** `uc_chr()` aceita múltiplos argumentos em `https://github.com/jow-/ucode/blob/master/lib.c` (`L830-L855`).
- **Sugestão (se Nota < S):** N/A.

### `u16_le()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L57-L59`) — Nota: S
- **O que faz e papel arquitetural:** Empacota inteiro de 16 bits em 2 bytes Little-Endian.
- **Contrato / forma correta de chamar:** `u16_le(val)` -> byte string de 2 bytes.
- **Chamadores reais e ordem:** `proc_sid_to_u16()` (`L63`).
- **Auditoria de engenharia:** Correto e simétrico com `u16_be()`.
- **Confronto com upstream:** `uc_chr()` em `https://github.com/jow-/ucode/blob/master/lib.c` (`L830-L855`).
- **Sugestão (se Nota < S):** N/A.

### `proc_sid_to_u16()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L61-L65`) — Nota: S
- **O que faz e papel arquitetural:** Converte a coluna hexadecimal `Id` de `/proc/net/pppoe` no `SESSION_ID` real de 16 bits em ordem numérica (desfazendo o swap de endianness feito pelo kernel em CPUs Little-Endian).
- **Contrato / forma correta de chamar:** `proc_sid_to_u16(id_hex, byteorder)` -> `int` (`0..65535`).
- **Chamadores reais e ordem:** `parse_proc_net_pppoe()` (`L116`).
- **Auditoria de engenharia:** Matematicamente exato: para SID de rede `0x0042` (`00 42`), em LE o kernel armazena `__be16` `0x4200` e imprime `00004200`; `u16_le(0x4200)` restaura bytes `00 42` -> retorna `0x0042`. Em BE o kernel imprime `00000042`; `u16_be(0x0042)` -> `00 42` -> retorna `0x0042`.
- **Confronto com upstream:** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12` (`L1042-L1043`, `pppoe_seq_show`: `seq_printf(seq, "%08X %pM %8s\n", po->pppoe_pa.sid, ...)`).
- **Sugestão (se Nota < S):** N/A.

### `parse_mac()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L67-L78`) — Nota: S
- **O que faz e papel arquitetural:** Valida e converte endereço MAC textual (`aa:bb:cc:dd:ee:ff`) em byte string binária de 6 bytes.
- **Contrato / forma correta de chamar:** `parse_mac(mac_str)` -> byte string de 6 bytes ou `null`.
- **Chamadores reais e ordem:** `read_mac_for_device()` (`L171`), `build_padt_frame()` (`L224,L225`).
- **Auditoria de engenharia:** Validação rigorosa de 6 octetos `[0-9a-f]{2}`, case-insensitive, segura contra entradas malformadas.
- **Confronto com upstream:** IEEE 802.3 endereço MAC de 48 bits.
- **Sugestão (se Nota < S):** N/A.

### `hex_to_bytes()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L80-L88`) — Nota: S
- **O que faz e papel arquitetural:** Decodifica string hexadecimal (ex.: `host_uniq_hex`) em byte string crua para construção do TLV RFC 2516.
- **Contrato / forma correta de chamar:** `hex_to_bytes(hex_str)` -> byte string (ou `""` se vazio/comprimento ímpar).
- **Chamadores reais e ordem:** `build_padt_frame()` (`L230`).
- **Auditoria de engenharia:** Limpa separadores não-hex e rejeita comprimento ímpar sem lançar exceção.
- **Confronto com upstream:** `hex()`, `chr()` em `https://github.com/jow-/ucode/blob/master/lib.c`.
- **Sugestão (se Nota < S):** N/A.

### `bytes_to_hex()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L90-L95`) — Nota: S
- **O que faz e papel arquitetural:** Codifica buffer binário em string hexadecimal minúscula para depuração, saída JSON de `flush` e self-test.
- **Contrato / forma correta de chamar:** `bytes_to_hex(buf)` -> string hex.
- **Chamadores reais e ordem:** `cmd_flush()` (`L392`), `run_self_test()` (`L425,L429`).
- **Auditoria de engenharia:** Simples e exato (nota: `ucode` também dispõe do builtin `hexenc(buf)` em `lib.c:L5641`, mas para frames de 20–64 bytes o loop é trivial).
- **Confronto com upstream:** `ord()`, `sprintf()` em `https://github.com/jow-/ucode/blob/master/lib.c`.
- **Sugestão (se Nota < S):** N/A.

### `split_vlan_device()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L97-L105`) — Nota: A
- **O que faz e papel arquitetural:** Separa dispositivos 802.1Q no formato `<pai>.<vid>` (ex.: `eth1.10`) em `[parent_dev, vlan_id]` para injeção L2 tagged quando a subinterface VLAN ainda não existe no boot.
- **Contrato / forma correta de chamar:** `split_vlan_device(dev)` -> `[parent, vid|null]`.
- **Chamadores reais e ordem:** `cmd_record()` (`L302`).
- **Auditoria de engenharia:** Valida corretamente faixa IEEE 802.1Q `1..4094`. Limitação menor: não resolve dispositivos 802.1Q nomeados arbitrariamente via seção UCI `config device` (`name 'wan_v10'`, `type '8021q'`, `ifname 'eth1'`, `vid '10'`).
- **Confronto com upstream:** IEEE 802.1Q VID `1..4094`; convenção OpenWrt `netifd` `<dev>.<vid>`.
- **Sugestão (se Nota < S):** Opcionalmente consultar `/proc/net/vlan/<dev>` quando o nome não contiver `.<vid>`:
  - **Antes (`L97-L105`):** Depende exclusivamente do sufixo `.<vid>`.
  - **Depois:** Se `!m`, checar `fs.readfile(root_path("/proc/net/vlan/" + dev))` extraindo `VID:` e `Device:`.
  - **Impacto:** Suporta subinterfaces 802.1Q com nomes customizados no OpenWrt 21.02+.

### `parse_proc_net_pppoe()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L107-L128`) — Nota: S
- **O que faz e papel arquitetural:** Faz o parse de `/proc/net/pppoe` em lista de sessões ativas com `session_id`, `ac_mac` e `device`.
- **Contrato / forma correta de chamar:** `parse_proc_net_pppoe(content, byteorder)` -> array de objetos de sessão.
- **Chamadores reais e ordem:** `cmd_record()` (`L282`), `cmd_flush()` (`L347`), `cmd_status()` (`L405`), `run_self_test()` (`L417,L420`).
- **Auditoria de engenharia:** Pula cabeçalho `"Id "`, linhas vazias/curtas e `sid == 0` (soquetes em discovery sem sessão estabelecida).
- **Confronto com upstream:** Formato exato de `pppoe_seq_show` em `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12` (`L1035-L1043`).
- **Sugestão (se Nota < S):** N/A.

### `parse_network_uci_pppoe()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L130-L164`) — Nota: B
- **O que faz e papel arquitetural:** Lê `/etc/config/network` manualmente (sem exigir `ucode-mod-uci` e respeitando `ARK_ROOT`) para mapear interfaces `proto='pppoe'` para `device` e `host_uniq`.
- **Contrato / forma correta de chamar:** `parse_network_uci_pppoe()` -> mapa `{ iface: { device, host_uniq } }`.
- **Chamadores reais e ordem:** `cmd_record()` (`L283`).
- **Auditoria de engenharia:** **Achado `L3-P2-102`:** Em `L148`, o regex `/^option\s+([a-zA-Z0-9_]+)\s+['"]?([^'"]*)['"]?/` falha em opções **sem aspas seguidas de comentário inline** (ex.: `option device eth1.10 # fibra` captura `"eth1.10 # fibra"` em vez de `"eth1.10"`). Em `L135`, linhas comentadas (`# ...`) são ignoradas corretamente, mas comentários inline após valor sem aspas corrompem `device` ou `proto`.
- **Confronto com upstream:** Sintaxe UCI OpenWrt permite comentários `#` ao final da linha após valores não-quotados (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão (se Nota < S):** Separar casamento de valores com aspas (`'...'` / `"..."`) vs valores sem aspas (parando antes de espaço/`#`):
  - **Antes (`L148-L150`):**
    ```js
    		let m_opt = match(line, /^option\s+([a-zA-Z0-9_]+)\s+['"]?([^'"]*)['"]?/);
    		if (m_opt)
    			ifaces[cur][m_opt[1]] = trim(m_opt[2]);
    ```
  - **Depois:**
    ```js
    		let m_opt = match(line, /^option\s+([a-zA-Z0-9_]+)\s+(?:'([^']*)'|"([^"]*)"|([^\s#]+))/);
    		if (m_opt)
    			ifaces[cur][m_opt[1]] = trim(m_opt[2] ?? m_opt[3] ?? m_opt[4] ?? "");
    ```
  - **Impacto:** Evita falha de mapeamento de interface PPPoE quando `/etc/config/network` contém comentários inline.

### `read_mac_for_device()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L166-L175`) — Nota: S
- **O que faz e papel arquitetural:** Obtém o endereço MAC de origem (CPE) via `/sys/class/net/<dev>/address`, com fallback para `parent_dev`.
- **Contrato / forma correta de chamar:** `read_mac_for_device(dev, parent_dev)` -> MAC minúsculo validado ou `""`.
- **Chamadores reais e ordem:** `cmd_record()` (`L305`).
- **Auditoria de engenharia:** Valida conteúdo lido via `parse_mac()` antes de aceitar. Zero forks.
- **Confronto com upstream:** Linux sysfs `/sys/class/net/<dev>/address`.
- **Sugestão (se Nota < S):** N/A.

### `load_ledger()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L177-L187`) — Nota: S
- **O que faz e papel arquitetural:** Carrega o ledger JSON `/etc/ark-pppoe-ledger.json` de forma resiliente, retornando `{}` se ausente ou corrompido.
- **Contrato / forma correta de chamar:** `load_ledger(path)` -> objeto JSON.
- **Chamadores reais e ordem:** `update_ledger_if_changed()` (`L200`), `cmd_flush()` (`L343`), `cmd_status()` (`L404`).
- **Auditoria de engenharia:** Protegido com `try/catch` e validação `type(obj) == "object"`.
- **Confronto com upstream:** Builtin `json()` em `https://github.com/jow-/ucode/blob/master/lib.c`.
- **Sugestão (se Nota < S):** N/A.

### `same_identity()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L189-L197`) — Nota: S
- **O que faz e papel arquitetural:** Compara os 7 campos de identidade da sessão PPPoE para suprimir gravações redundantes na flash (`/etc/ark-pppoe-ledger.json`).
- **Contrato / forma correta de chamar:** `same_identity(a, b)` -> `bool`.
- **Chamadores reais e ordem:** `update_ledger_if_changed()` (`L201`).
- **Auditoria de engenharia:** Excelente proteção contra desgaste de flash (JFFS2/SPI NOR) em eventos repetidos de `ifup`.
- **Confronto com upstream:** Semântica `ucode` (`!=` compara tipos/valores corretamente para ints, strings e `null`).
- **Sugestão (se Nota < S):** N/A.

### `update_ledger_if_changed()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L199-L215`) — Nota: C
- **O que faz e papel arquitetural:** Atualiza atomicamente a entrada de uma interface no ledger `/etc/ark-pppoe-ledger.json` (modo `0600`) somente quando a identidade da sessão mudou.
- **Contrato / forma correta de chamar:** `update_ledger_if_changed(ledger_path, iface, entry)` -> `bool` (`true` se persistido).
- **Chamadores reais e ordem:** `cmd_record()` (`L319`), acionado em background (`&`) pelo hotplug `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L45,L107`.
- **Auditoria de engenharia:** **Achado `L3-P1-105` (Corrida em Multi-WAN PPPoE + arquivo temporário fixo):**
  1. Em Multi-WAN PPPoE, `05-ark-pppoe-babyjumbo` dispara `/usr/sbin/ark-pppoe-padt record wan &` e `/usr/sbin/ark-pppoe-padt record wan2 &` simultaneamente.
  2. Não existe `flock` envolvendo o ciclo read-modify-write (`load_ledger` -> `ledger[iface] = entry` -> `rename`), permitindo **lost update** (uma WAN sobrescreve a gravação da outra).
  3. Em `L206`, `let tmp_path = ledger_path + ".tmp";` usa nome **fixo sem PID** (ao contrário do fallback Python `L260` que usa `.tmp.<pid>`). Dois processos concorrentes truncam e escrevem simultaneamente no mesmo `.tmp`, gerando **JSON corrompido** ou falha `ENOENT` no segundo `fs.rename()`.
- **Confronto com upstream:** `fs.file#lock("x")` (`flock(LOCK_EX)`) é nativo em `https://github.com/jow-/ucode/blob/master/lib/fs.c` (`L3315`, `uc_fs_lock`); `fs.open(path, "w", 0o600)` verificado em `L1346-L1410`.
- **Sugestão (se Nota < S):** Adquirir `flock` exclusivo via `fs.open(lock_path, "w", 0o600)` + `lk.lock("x")` e incluir PID no nome do `.tmp`:
  - **Antes (`L199-L215`):**
    ```js
    function update_ledger_if_changed(ledger_path, iface, entry) {
    	let ledger = load_ledger(ledger_path);
    	if (same_identity(ledger[iface], entry))
    		return false;
    	ledger[iface] = entry;
    	let dir = replace(ledger_path, /\/[^\/]+$/, "");
    	mkdir_p(dir);
    	let tmp_path = ledger_path + ".tmp";
    	let f = fs.open(tmp_path, "w", 0o600);
    	if (!f)
    		return false;
    	f.write(sprintf("%J", ledger));
    	f.flush();
    	f.close();
    	fs.rename(tmp_path, ledger_path);
    	return true;
    }
    ```
  - **Depois:**
    ```js
    function update_ledger_if_changed(ledger_path, iface, entry) {
    	let dir = replace(ledger_path, /\/[^\/]+$/, "");
    	mkdir_p(dir);
    	let pid = int(split(fs.readfile("/proc/self/stat") || "0", " ")[0]) || 1;
    	let lk = fs.open(root_path("/tmp/ark-pppoe-ledger.lock"), "w", 0o600);
    	if (lk) lk.lock("x");
    	let ledger = load_ledger(ledger_path);
    	if (same_identity(ledger[iface], entry)) {
    		if (lk) lk.close();
    		return false;
    	}
    	ledger[iface] = entry;
    	let tmp_path = ledger_path + ".tmp." + pid;
    	let f = fs.open(tmp_path, "w", 0o600);
    	if (!f) {
    		if (lk) lk.close();
    		return false;
    	}
    	f.write(sprintf("%J", ledger));
    	f.flush();
    	f.close();
    	fs.rename(tmp_path, ledger_path);
    	if (lk) lk.close();
    	return true;
    }
    ```
  - **Impacto:** Elimina corrupção de JSON e perda de registros em reconexões Multi-WAN simultâneas (mantendo lock em `/tmp` sem desgaste na flash).

### `build_pppoe_tlv()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L217-L219`) — Nota: S
- **O que faz e papel arquitetural:** Constrói um campo TLV PPPoE (`TAG_TYPE:16 | TAG_LENGTH:16 | TAG_VALUE`) em network byte order.
- **Contrato / forma correta de chamar:** `build_pppoe_tlv(tag_type, val_bytes)` -> byte string.
- **Chamadores reais e ordem:** `build_padt_frame()` (`L232,L234`).
- **Auditoria de engenharia:** Formato exatamente conforme RFC 2516 §4.
- **Confronto com upstream:** `https://www.rfc-editor.org/rfc/rfc2516.txt` (§4, `L242-L246`).
- **Sugestão (se Nota < S):** N/A.

### `build_padt_frame()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L221-L244`) — Nota: S
- **O que faz e papel arquitetural:** Monta quadro Ethernet L2 bruto completo (opcionalmente com cabeçalho IEEE 802.1Q) contendo pacote PPPoE Active Discovery Terminate (`PADT`, código `0xA7`) + tags opcionais `Host-Uniq` (`0x0103`) e `Generic-Error` (`0x0203`).
- **Contrato / forma correta de chamar:** `build_padt_frame(ac_mac, cpe_mac, sid, vlan_id, host_uniq_hex, generic_error)` -> byte string L2 ou `null`.
- **Chamadores reais e ordem:** `cmd_flush()` (`L366`), `run_self_test()` (`L424,L428`).
- **Auditoria de engenharia:** Valida `sid` em `1..0xffff` e MACs de destino/origem; emite `VER=1, TYPE=1` (`0x11`), `CODE=0xA7`, `EtherType=0x8863` (e `0x8100 + VID` se VLAN tagged). Quadro de 20/24 bytes é automaticamente preenchido até 60 bytes + FCS pelo driver Ethernet Linux (`eth_skb_pad()`).
- **Confronto com upstream:** `https://www.rfc-editor.org/rfc/rfc2516.txt` (§5.5 `L326-L347`, Appendix A `L511+`).
- **Sugestão (se Nota < S):** N/A.

### `send_padt_raw()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L246-L266`) — Nota: S
- **O que faz e papel arquitetural:** Abre socket `AF_PACKET`/`SOCK_RAW`, vincula à interface física/VLAN de saída e transmite o quadro PADT L2.
- **Contrato / forma correta de chamar:** `send_padt_raw(tx_dev, frame, cpe_mac, vlan_id)` -> `bool`. Requer `CAP_NET_RAW` (`root`) e `ucode-mod-socket`.
- **Chamadores reais e ordem:** `cmd_flush()` (`L376`).
- **Auditoria de engenharia:** **Conformidade total com `AL-ARK-025`:** Carrega `socket` em `try/catch`, verifica `AF_PACKET`/`SOCK_RAW`, chama `sock.bind({ family: sockmod.AF_PACKET, interface: tx_dev, address: cpe_mac, protocol: eth_proto })`, envia e fecha `sock` em ambos os caminhos (sucesso/erro) sem vazar FD.
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/socket.c` (`L856-L890`: `AF_PACKET` aplica `htons()` em `protocol`, exige `address` via `uv_to_hwaddr`, resolve `interface` via `if_nametoindex`); `https://man7.org/linux/man-pages/man7/packet.7.html` (`L121-L123`).
- **Sugestão (se Nota < S):** N/A — implementação exemplar.

### `wait_for_carrier()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L268-L277`) — Nota: B
- **O que faz e papel arquitetural:** Aguarda a interface física/VLAN reportar link físico (`carrier == "1"`) com polling de 100 ms por até `max_iters` iterações.
- **Contrato / forma correta de chamar:** `wait_for_carrier(tx_dev, max_iters)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_flush()` (`L370`, com `100` iterações = 10s em modo real, `1` em dry-run).
- **Auditoria de engenharia:** **Conformidade com `AL-ARK-025`:** usa `sleep(100)` em milissegundos (100 ms) e `fs.readfile()` absorve `-EINVAL` do kernel quando `!netif_running(netdev)`. Porém, **Achado `L3-P1-106`**: quando invocado sincronamente no boot por `root/etc/init.d/ark-hardware-tune:L17`, se o cabo WAN estiver desconectado ou a interface estiver down, bloqueia o boot (e atrasa SQM/RPS/IRQ/TCP tuning) por **10 segundos por interface no ledger**!
- **Confronto com upstream:** `uc_sleep()` em `https://github.com/jow-/ucode/blob/master/lib.c` (`L4556-L4573`, duração em milissegundos); `carrier_show()` em `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/core/net-sysfs.c?h=v6.12` (`L201-L220`).
- **Sugestão (se Nota < S):** Permitir configurar timeout via env (ex.: `ARK_PPPOE_PADT_WAIT_ITERS`) ou rodar `ark-hardware-tune:L17` em background / com limite menor (ex.: `20` iterações = 2s, já que `S98` roda no fim do boot):
  - **Antes (`L370` em `cmd_flush`):**
    ```js
    		let carrier_ok = wait_for_carrier(tx_dev, dry_run ? 1 : 100);
    ```
  - **Depois:**
    ```js
    		let max_wait = int(getenv("ARK_PPPOE_PADT_WAIT_ITERS") || "100");
    		if (max_wait < 1 || max_wait > 200) max_wait = 100;
    		let carrier_ok = wait_for_carrier(tx_dev, dry_run ? 1 : max_wait);
    ```
  - **Impacto:** Evita atraso de 10s–30s no boot em `S98ark-hardware-tune` quando uma WAN do ledger está sem cabo.

### `cmd_record()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L279-L324`) — Nota: B
- **O que faz e papel arquitetural:** Lê sessões PPPoE ativas em `/proc/net/pppoe`, correlaciona com UCI `/etc/config/network`, coleta MAC/VLAN/`host_uniq` e grava no ledger se houver alteração.
- **Contrato / forma correta de chamar:** `cmd_record(target_iface)` — `target_iface` opcional (vazio grava todas); imprime JSON no stdout e retorna `0`.
- **Chamadores reais e ordem:** CLI `ark-pppoe-padt record [iface]` (`L442`), disparado por `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L45,L107`.
- **Auditoria de engenharia:** Herda a corrida sem lock de `update_ledger_if_changed()` (`L3-P1-105`) e a fragilidade de comentário inline em `parse_network_uci_pppoe()` (`L3-P2-102`). Também se duas interfaces PPPoE compartilharem o mesmo `device` físico (caso raro), a primeira correspondência vence. No mais, lógica clara e segura (0 writes na flash quando identidade não muda).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1040` (`/proc/net/pppoe` exibe `dev_name` L2 como `eth1.10`).
- **Sugestão (se Nota < S):** Garantir lock exclusivo no `update_ledger_if_changed()` (`L3-P1-105`) e corrigir o regex em `parse_network_uci_pppoe()` (`L3-P2-102`), além de validar `s.device` não vazio antes da busca:
  - **Antes (`L319-L320`):** Chama `update_ledger_if_changed(ledger_path, matched_iface, entry)` sem lock entre instâncias concorrentes do hotplug Multi-WAN.
  - **Depois:** Usar `update_ledger_if_changed()` protegido por `flock` (`lk.lock("x")` + `.tmp.<pid>`), preservando atomicidade quando `record wan &` e `record wan2 &` rodam em paralelo.
  - **Impacto:** Consistência de ledger em Multi-WAN concorrente.

### `is_session_active()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L326-L339`) — Nota: A
- **O que faz e papel arquitetural:** Guarda anti-zumbi (`AL-ARK-025`) que impede `flush` de disparar PADT contra uma sessão PPPoE atualmente ativa.
- **Contrato / forma correta de chamar:** `is_session_active(ifname, entry, active_sessions)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_flush()` (`L355`).
- **Auditoria de engenharia:** **Conformidade com `AL-ARK-025`:** protege sessões vivas verificando `/sys/class/net/pppoe-<ifname>` (`L327`) e `(session_id, ac_mac)` em `/proc/net/pppoe` (`L335`). **Achado `L3-P2-102`:** `L331,L333` comparam `s.device == "pppoe-" + ifname`, porém `/proc/net/pppoe` nunca contém nomes `pppoe-*` (contém o dispositivo Ethernet/VLAN subjacente, ex.: `eth1.10`, conforme `pppoe.c:L1040` e o próprio `run_self_test:L417`), tornando `L333` código morto inofensivo.
- **Confronto com upstream:** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12` (`L1040`: `dev_name = po->pppoe_pa.dev`).
- **Sugestão (se Nota < S):** Remover comparação morta `s.device == want_ppp` (ou conferir `entry.device` se o objetivo for bloquear por interface L2 — mantendo foco em `pppoe-<ifname>` e `(sid, ac_mac)`):
  - **Antes (`L331-L337`):**
    ```js
    	let want_ppp = "pppoe-" + ifname;
    	for (let s in active_sessions) {
    		if (s.device == want_ppp)
    			return true;
    		if (want_sid > 0 && s.session_id == want_sid && (want_ac == "" || lc(s.ac_mac) == want_ac))
    			return true;
    	}
    ```
  - **Depois:**
    ```js
    	for (let s in active_sessions) {
    		if (want_sid > 0 && s.session_id == want_sid && (want_ac == "" || lc(s.ac_mac) == want_ac))
    			return true;
    	}
    ```
  - **Impacto:** Clareza e remoção de branch inalcançável.

### `cmd_flush()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L341-L401`) — Nota: B
- **O que faz e papel arquitetural:** Envia 2 pulsos PADT L2 (espaçados por 150 ms) para encerrar sessões PPPoE zumbis registradas no ledger antes do `PADI` do `pppd`, pulando sessões ativas.
- **Contrato / forma correta de chamar:** `cmd_flush(target_iface)` — respeita envs `ARK_PPPOE_PADT_DRY_RUN`, `ARK_PPPOE_PADT_FORCE`, `ARK_PPPOE_PADT_TEST_GUARD`, `ARK_PPPOE_PADT_OUT`, `ARK_ROOT`. Imprime JSON e retorna `0`.
- **Chamadores reais e ordem:** CLI `ark-pppoe-padt flush [iface]` (`L444`), disparado por `root/etc/init.d/ark-pppoe-early:L9` (`boot()`, em background `&`) e `root/etc/init.d/ark-hardware-tune:L17` (`boot()`, síncrono).
- **Auditoria de engenharia:** **Achado `L3-P1-106` (Corrida com `netifd`/`pppd` durante `wait_for_carrier`):** `active_sessions` é lido uma única vez em `L347` **antes** de `wait_for_carrier(tx_dev, 100)` (`L370`, até 10s). Durante a corrida de boot `S20network` (`netifd`) vs `S21ark-pppoe-early`, o `pppd` pode subir `pppoe-wan` enquanto `wait_for_carrier` espera. Revalidar `is_session_active()` (relendo `/proc/net/pppoe` e `/sys/class/net/pppoe-<ifname>`) **após** `wait_for_carrier` e antes de `send_padt_raw()` elimina a janela de corrida! Além disso, se `dev_exists` (`L363`) for falso no instante 0 mas a subinterface VLAN surgir durante `wait_for_carrier`, enviar quadro 802.1Q no `parent_dev` continua válido no fio (boa decisão de design).
- **Confronto com upstream:** RFC 2516 §5.5 (`https://www.rfc-editor.org/rfc/rfc2516.txt`, `L326-L347`); `sleep(150)` = 150 ms (`ucode/lib.c:L4556`).
- **Sugestão (se Nota < S):** Revalidar `is_session_active()` após `wait_for_carrier()` antes do envio raw:
  - **Antes (`L370-L373`):**
    ```js
    		let carrier_ok = wait_for_carrier(tx_dev, dry_run ? 1 : 100);
    		let pulses = 0;
    		if (dry_run || carrier_ok) {
    ```
  - **Depois:**
    ```js
    		let carrier_ok = wait_for_carrier(tx_dev, dry_run ? 1 : 100);
    		if (!dry_run && !force) {
    			let now_active = parse_proc_net_pppoe(fs.readfile(root_path("/proc/net/pppoe")) || "", detect_byteorder());
    			if (is_session_active(ifname, entry, now_active)) {
    				push(skipped_active, { iface: ifname, session_id_hex: entry.session_id_hex, reason: "session_active_after_wait" });
    				continue;
    			}
    		}
    		let pulses = 0;
    		if (dry_run || carrier_ok) {
    ```
  - **Impacto:** Elimina corrida `S20network` (`netifd`/`pppd`) vs `S21ark-pppoe-early` durante os até 10s de espera de carrier.

### `cmd_status()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L403-L414`) — Nota: S
- **O que faz e papel arquitetural:** Exibe em JSON o conteúdo atual do ledger persistido e das sessões ativas em `/proc/net/pppoe` (com filtro opcional por interface).
- **Contrato / forma correta de chamar:** `cmd_status(target_iface)` -> `0`.
- **Chamadores reais e ordem:** CLI `ark-pppoe-padt status [iface]` (`L446`).
- **Auditoria de engenharia:** Somente leitura, JSON escapado por `%J`, seguro.
- **Confronto com upstream:** N/A.
- **Sugestão (se Nota < S):** N/A.

### `run_self_test()` (`root/usr/lib/ark/ark-pppoe-padt.uc:L416-L434`) — Nota: S
- **O que faz e papel arquitetural:** Executa testes determinísticos embutidos de parse LE/BE de `/proc/net/pppoe` e serialização byte-a-byte de quadros PADT untagged e 802.1Q + `Host-Uniq`.
- **Contrato / forma correta de chamar:** `run_self_test()` -> imprime `OK` e retorna `0` (ou `1` em falha).
- **Chamadores reais e ordem:** CLI `ark-pppoe-padt --self-test` (`L440`), usado pela suíte de testes local.
- **Auditoria de engenharia:** Vetores de teste verificados bit-a-bit contra RFC 2516 §5.5 e IEEE 802.1Q (`886311a712340000` e `8100000a886311a70042000801030004deadbeef`).
- **Confronto com upstream:** `https://www.rfc-editor.org/rfc/rfc2516.txt` (§4, §5.5, Appendix A).
- **Sugestão (se Nota < S):** N/A.

### Bloco CLI Dispatch (`root/usr/lib/ark/ark-pppoe-padt.uc:L436-L450`) — Nota: S
- **O que faz e papel arquitetural:** Despacha `ARGV[0]` (`--self-test`, `record`, `flush`, `status`) para o handler correspondente e retorna exit code `2` para subcomando inválido.
- **Contrato / forma correta de chamar:** `ucode /usr/lib/ark/ark-pppoe-padt.uc <action> [iface]`.
- **Chamadores reais e ordem:** `root/usr/sbin/ark-pppoe-padt:L13`.
- **Auditoria de engenharia:** Limpo, default `status`, sem globais vazadas. Nota de empacotamento (`L3-P2-103`): no Git o arquivo está `100644`; `Makefile:L78` (`ArkEnsureExecPerms`) corrige para `0755`, mas `postinst` (`Makefile:L130,L156`) não inclui `/usr/lib/ark/*.uc` (conforme `AL-ARK-025`).
- **Confronto com upstream:** `ARGV` nativo do `ucode`.
- **Sugestão (se Nota < S):** N/A (empacotamento coberto em `L3-P2-103`).

---

## 3. `root/usr/lib/ark/ark-rainbowd.uc`

**Funções encontradas: 2 (`rg -n '^\s*(function\s+\w+|let\s+\w+\s*=\s*function|\w+\s*:\s*function)' root/usr/lib/ark/ark-rainbowd.uc | wc -l` -> `2`, 0 arrow/reatribuídas) | Funções auditadas: 2/2 (+ blocos top-level/callbacks `L9-L70`, `L99-L119`, `L141-L164`)**

### Bloco Top-Level: Detecção e Inicialização de Hardware (`root/usr/lib/ark/ark-rainbowd.uc:L9-L70`) — Nota: D
- **O que faz e papel arquitetural:** Define LUT de 120 passos RGB, detecta controladores `aw21018_led` e LEDs multicolor Linux (`/sys/class/leds/*/multi_intensity`) e inicializa `trigger=default-on` e `brightness=255`.
- **Contrato / forma correta de chamar:** Executado automaticamente no carregamento do script via `exec ucode /usr/lib/ark/ark-rainbowd.uc` (respeita `ARK_ROOT`).
- **Chamadores reais e ordem:** `root/usr/sbin/ark-rainbowd:L9,L11` <- `root/etc/init.d/ark-rainbowd:L15` (`procd_set_param respawn 3600 5 0`) e `root/usr/lib/ark/led.sh:L229`.
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-105` (Bug P0 — Sobrescreve Modo Noturno/LEDs ANTES de checar UCI + Loop infinito de respawn do `procd`):** Em `L65-L68`, o script escreve `"default-on\n"` em `trigger` e `"255\n"` em `brightness` **incondicionalmente ANTES de chamar `check_uci_config()` (`L142`)**! Quando `system.led_status.enabled='0'` (Modo Noturno) ou `effect != 'rainbow'`, o script liga o LED RGB em brilho máximo `255` e só então sai com `exit(0)` em `L143`. Como `/etc/init.d/ark-rainbowd:L16` usa `procd_set_param respawn 3600 5 0` (respawn infinito a cada 5s inclusive em `exit(0)`), o LED é **religado em brilho 100% a cada 5 segundos indefinidamente** se a config UCI mudar sem parar o serviço!
  2. **Achado `L3-P1-107` (`max_brightness` e `multi_index`):** Ignora `/sys/class/leds/<led>/max_brightness` (escrever `255` onde `max_brightness < 255` retorna `-EINVAL` no kernel); e `L53-L59` só detecta 3 (`rgb`, `grb`, `bgr`) das 6 permutações possíveis de `multi_index` (falha em `brg`, `gbr`, `rbg` ou LEDs RGBW de 4 canais).
- **Confronto com upstream:**
  - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/ABI/testing/sysfs-class-led-multicolor?h=v6.12` (`L16-L22`: `"The maximum intensity should not exceed /sys/class/leds/<led>/max_brightness"`).
  - `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L913,L1410,L2119`: `respawn_retry = 0` = infinito; `respawn_on_failure = false` respawna mesmo em `exit(0)`).
- **Sugestão (se Nota < S):** Mover inicialização de `trigger`/`brightness` para **depois** de `check_uci_config()` (exceto sob `ARK_TEST_SINGLE_PASS`), ler `max_brightness` e parsear `multi_index` dinamicamente:
  - **Antes (`L52-L68`):**
    ```js
    		let idx_content = fs.readfile(dir + "/multi_index") || "";
    		if (index(idx_content, "green") >= 0 && index(idx_content, "red") > index(idx_content, "green")) {
    			target_order = "grb";
    		} else if (index(idx_content, "blue") >= 0 && index(idx_content, "green") > index(idx_content, "blue")) {
    			target_order = "bgr";
    		} else {
    			target_order = "rgb";
    		}
    ...
    if (target_multi_dir) {
    	fs.writefile(target_multi_dir + "/trigger", "default-on\n");
    	fs.writefile(target_multi_dir + "/brightness", "255\n");
    }
    ```
  - **Depois:**
    ```js
    		target_channels = filter(split(trim(fs.readfile(dir + "/multi_index") || "red green blue"), /\s+/), (c) => length(c) > 0);
    		target_max_br = int(trim(fs.readfile(dir + "/max_brightness") || "255")) || 255;
    ...
    // Executar somente APÓS check_uci_config() retornar true (ou dentro de ARK_TEST_SINGLE_PASS):
    if (target_multi_dir) {
    	fs.writefile(target_multi_dir + "/trigger", "default-on\n");
    	fs.writefile(target_multi_dir + "/brightness", target_max_br + "\n");
    }
    ```
  - **Impacto:** Corrige bug P0 que violava Modo Noturno e garante conformidade com a ABI kernel multicolor.

### `write_step()` (`root/usr/lib/ark/ark-rainbowd.uc:L72-L97`) — Nota: B
- **O que faz e papel arquitetural:** Grava o passo `step_idx` da LUT RGB no controlador AW21018 (canais `1` e `0`) e/ou no nó sysfs `multi_intensity`.
- **Contrato / forma correta de chamar:** `write_step(step_idx)` — `step_idx` em `0..119`; lê globais `rainbow_lut`, `target_aw`, `target_multi`, `target_order`.
- **Chamadores reais e ordem:** Passagem de teste (`L102`), timer `uloop` (`L147`).
- **Auditoria de engenharia:** **Achado `L3-P1-107`:** Em `L78-L82`, `fs.open(target_aw, "a")` retorna um `FILE *` stdio (`fdopen` em `ucode/lib/fs.c:L1408`) com buffering completo em arquivos não-TTY (sysfs). As duas chamadas consecutivas `f.write("1 " + hex + " 1\n"); f.write("0 " + hex + " 1\n");` são coalescidas no buffer stdio e despejadas em uma **única syscall `write(2)`** ao chamar `f.close()`! Drivers sysfs Linux (`sscanf(buf, "%d %x %d", ...)`) processam apenas o primeiro comando por chamada `store()`, deixando o canal `0` sem atualização em modo `ucode` (ao contrário do shell `ark-rainbowd:L220-L221`, que executa dois `echo >>` separados). Além disso, `L86-L96` não escala `(r,g,b)` por `max_brightness`.
- **Confronto com upstream:** `uc_fs_open()` usa `fdopen(fd, m)` (`https://github.com/jow-/ucode/blob/master/lib/fs.c`, `L1408`); `f.flush()` disponível em `L3310`.
- **Sugestão (se Nota < S):** Chamar `f.flush()` entre as duas escritas no nó `aw21018_led/led` (ou usar duas chamadas `fs.writefile`/open):
  - **Antes (`L78-L83`):**
    ```js
    		let f = fs.open(target_aw, "a");
    		if (f) {
    			f.write("1 " + hex + " 1\n");
    			f.write("0 " + hex + " 1\n");
    			f.close();
    		}
    ```
  - **Depois:**
    ```js
    		let f = fs.open(target_aw, "a");
    		if (f) {
    			f.write("1 " + hex + " 1\n");
    			f.flush();
    			f.write("0 " + hex + " 1\n");
    			f.flush();
    			f.close();
    		}
    ```
  - **Impacto:** Garante duas syscalls `write(2)` distintas no sysfs AW21018 (ambos os LEDs `1` e `0` atualizados).

### `check_uci_config()` (`root/usr/lib/ark/ark-rainbowd.uc:L121-L139`) — Nota: B
- **O que faz e papel arquitetural:** Consulta UCI `system.led_status.{enabled,effect,speed}` para validar se o efeito rainbow continua ativo e ajustar `current_interval` (`20`/`40`/`70` ms).
- **Contrato / forma correta de chamar:** `check_uci_config()` -> `bool`; atualiza global `current_interval`.
- **Chamadores reais e ordem:** Inicialização (`L142`) e a cada 120 passos no timer (`L154`).
- **Auditoria de engenharia:**
  1. `L122` não verifica `if (!cursor) return false;` — se `uci.cursor()` retornar `null`, `L123` dispara exceção não tratada.
  2. **Divergência de default com o fallback POSIX (`ark-rainbowd:L203`):** Se `system.led_status.effect` não estiver definido no UCI, `ark-rainbowd.uc:L124` obtém `null` -> `effect != "rainbow"` -> retorna `false` e encerra; já `ark-rainbowd:L203` usa `|| echo rainbow` (roda como rainbow!).
- **Confronto com upstream:** `uci.cursor()` pode retornar `null` em erro (`https://github.com/jow-/ucode/blob/master/lib/uci.c`, `L193-L194`).
- **Sugestão (se Nota < S):** Validar `cursor` e alinhar o valor padrão de `effect` com o init script (`/etc/init.d/ark-rainbowd:L11`):
  - **Antes (`L121-L129`):**
    ```js
    function check_uci_config() {
    	let cursor = uci.cursor();
    	let enabled = cursor.get("system", "led_status", "enabled");
    	let effect = cursor.get("system", "led_status", "effect");
    	let speed = cursor.get("system", "led_status", "speed") || "normal";

    	if (enabled == "0" || effect != "rainbow") {
    		return false;
    	}
    ```
  - **Depois:**
    ```js
    function check_uci_config() {
    	let cursor = uci.cursor();
    	if (!cursor)
    		return false;
    	let enabled = cursor.get("system", "led_status", "enabled") ?? "1";
    	let effect = cursor.get("system", "led_status", "effect") || "rainbow";
    	let speed = cursor.get("system", "led_status", "speed") || "normal";

    	if (enabled == "0" || effect != "rainbow")
    		return false;
    ```
  - **Impacto:** Elimina crash por `cursor == null` e alinha paridade com `/etc/init.d/ark-rainbowd` e fallback `.sh`.

### Bloco Top-Level: Loop `uloop`, Sinais e Guarda de Hardware (`root/usr/lib/ark/ark-rainbowd.uc:L99-L119, L141-L164`) — Nota: C
- **O que faz e papel arquitetural:** Executa single-pass em testes, registra `SIGTERM`/`SIGINT`, valida UCI inicial e inicia o timer `uloop` periódico de 20/40/70 ms.
- **Contrato / forma correta de chamar:** Continuação do entrypoint do script.
- **Chamadores reais e ordem:** Executado após detecção de hardware.
- **Auditoria de engenharia:** **Achado `L3-P1-107`:** Não verifica `if (!target_aw && !target_multi)`! Em roteadores sem AW21018 nem LED `multi_intensity` (ex.: roteadores com LEDs simples GPIO), se `system.led_status.effect='rainbow'`, o daemon entra em `uloop.run()` e **dispara o timer 25–50 vezes por segundo indefinidamente** executando `write_step()` no-op e relendo UCI a cada 2,4–8,4s! Além disso, quando `check_uci_config()` retorna `false` (`L142,L154`), sair com `exit(0)` sob `procd respawn 3600 5 0` dispara respawn infinito a cada 5s (`L3-P0-105`). Os sinais `15` (`SIGTERM`) e `2` (`SIGINT`) são válidos em todas as arquiteturas Linux (inclusive MIPS) via `parse_signo` (`lib/uloop.c:L2589`).
- **Confronto com upstream:** `https://github.com/jow-/ucode/blob/master/lib/uloop.c` (`L2589`, `parse_signo` aceita inteiros ou strings como `"SIGTERM"`).
- **Sugestão (se Nota < S):** Verificar existência de hardware compatível antes de inicializar o `uloop` (e usar `procd` reload/stop ao sair por config ou limitar retries no init script):
  - **Antes (`L141-L145`):**
    ```js
    if (!check_uci_config()) {
    	exit(0);
    }
    ```
  - **Depois:**
    ```js
    if ((!target_aw && !target_multi) || !check_uci_config()) {
    	exit(0);
    }
    ```
  - **Impacto:** Elimina timer ocioso de 25–50 Hz em roteadores sem LED RGB compatível.

---

## 4. `root/usr/sbin/ark-netwatchd`

**Funções encontradas: 1 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-netwatchd | wc -l` -> `1`) | Funções auditadas: 1/1 (+ bloco principal CLI/loop `L1-L26, L33-L88`)**

### `_nw_daemon_exit()` (`root/usr/sbin/ark-netwatchd:L27-L31`) — Nota: B
- **O que faz e papel arquitetural:** Handler de saída do daemon fallback POSIX: persiste snapshot em flash/USB via `netwatch_flush_persist`, remove `PID_FILE` e encerra com código `0`.
- **Contrato / forma correta de chamar:** Invocado via `trap '_nw_daemon_exit' INT TERM HUP EXIT` (`L60`). Requer `modules/netwatch.sh` previamente carregado (`L21`) e global `PID_FILE`.
- **Chamadores reais e ordem:** `root/usr/sbin/ark-netwatchd:L60` (somente quando o fallback POSIX está ativo, isto é, sem `ucode` ou com `ARK_NETWATCH_FORCE_SH=1`).
- **Auditoria de engenharia:** **Achado `L3-P2-103`:** Como `L60` registra o mesmo trap para `INT TERM HUP` **e** `EXIT`, ao receber `SIGTERM` o BusyBox `ash` chama `_nw_daemon_exit`, que executa `netwatch_flush_persist` e em seguida chama `exit 0` (`L30`) — disparando novamente o trap `EXIT` e executando **`netwatch_flush_persist` DUAS VEZES** (escrita dupla de `snapshot.tar.gz` na flash a cada stop/reboot)! Compare com `equipe-traffic-history:L185-L193`, que utiliza guarda `_ark_hist_flushed=1` para impedir reentrância.
- **Confronto com upstream:** POSIX `trap` + BusyBox `ash` (`shell/ash.c`: `exit` dentro de handler de sinal executa o trap `EXIT` se ainda instalado).
- **Sugestão (se Nota < S):** Resetar `trap - EXIT` (ou usar flag `_nw_exited=1`) no início de `_nw_daemon_exit()`:
  - **Antes (`L27-L31`):**
    ```sh
    _nw_daemon_exit() {
    	netwatch_flush_persist >/dev/null 2>&1 || true
    	rm -f "$PID_FILE" 2>/dev/null || true
    	exit 0
    }
    ```
  - **Depois:**
    ```sh
    _nw_exited=0
    _nw_daemon_exit() {
    	[ "$_nw_exited" = "1" ] && return 0
    	_nw_exited=1
    	trap - EXIT INT TERM HUP
    	netwatch_flush_persist >/dev/null 2>&1 || true
    	rm -f "$PID_FILE" 2>/dev/null || true
    	exit 0
    }
    ```
  - **Impacto:** Elimina gravação dupla na flash/USB no encerramento do daemon POSIX.

### Bloco Principal: Wrapper, Despacho ucode e Loop POSIX (`root/usr/sbin/ark-netwatchd:L1-L26, L33-L88`) — Nota: B
- **O que faz e papel arquitetural:** Carrega bibliotecas ARK, despacha subcomandos `once`/`flush`/`run`, faz `exec` para o motor nativo `ark-netwatchd.uc` quando todos os 5 módulos `ucode` existem, ou executa o loop POSIX de fallback.
- **Contrato / forma correta de chamar:** `/usr/sbin/ark-netwatchd {run|once|flush}`. Respeita `ARK_ROOT`, `ARK_LIB_DIR`, `ARK_NETWATCH_FORCE_SH`. Exit code `0` sucesso, `1` uso inválido.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-netwatch:L23` (`run`), `L32` (`flush`); `root/usr/lib/ark/common.sh:L1604` (`flush`).
- **Auditoria de engenharia:**
  1. **Despacho `ucode` (`L46-L50`):** Excelente! Testa explicitamente `socket`, `uloop`, `fs`, `uci`, `ubus` e `s.create && u.init` antes de `exec /usr/bin/ucode`, preservando o PID gerenciado pelo `procd`.
  2. **Achado `L3-P2-103`:**
     - `L77-L81`: ramos `if [ "$rem_ms" -ge 500 ]` e `elif [ "$rem_ms" -gt 100 ]` executam ambos exatamente `sleep 1` (ramificação redundante + drift real de 1,2–1,8s por tick no fallback POSIX).
     - `L55`: `kill -0 "$old_pid"` não valida `/proc/$old_pid/cmdline` (risco de bloqueio por reuso de PID após crash).
     - No Git, `root/usr/sbin/ark-netwatchd` tem permissão `100644` (depende de `Makefile:L78,L130,L156` para ganhar `0755`).
     - Em `L67` (`[ "$en" = "1" ] || break`), sair com `0` sob `/etc/init.d/ark-netwatch:L24` (`respawn 3600 5 5`) gera 5 respawns espúrios (`L3-P1-104`).
- **Confronto com upstream:** `shellcheck -s sh` passou com 0 erros/warnings (apenas `SC1091` informativo); `procd` respawn em `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L913,L1410`).
- **Sugestão (se Nota < S):** Simplificar `L77-L81` e validar `/proc/$old_pid/cmdline` em `L55`:
  - **Antes (`L55`, `L77-L81`):**
    ```sh
    			if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && kill -0 "$old_pid" 2>/dev/null; then
    				exit 0
    			fi
    ...
    			if [ "$rem_ms" -ge 500 ] 2>/dev/null; then
    				sleep 1
    			elif [ "$rem_ms" -gt 100 ] 2>/dev/null; then
    				sleep 1
    			fi
    ```
  - **Depois:**
    ```sh
    			if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && kill -0 "$old_pid" 2>/dev/null; then
    				case "$(tr '\0' ' ' < "/proc/${old_pid}/cmdline" 2>/dev/null || true)" in
    					*ark-netwatchd*) exit 0 ;;
    				esac
    			fi
    ...
    			if [ "$rem_ms" -gt 100 ] 2>/dev/null; then
    				sleep 1
    			fi
    ```
  - **Impacto:** Elimina ramo redundante e falso positivo por reuso de PID no fallback POSIX.

---

## 5. `root/usr/sbin/ark-pppoe-padt`

**Funções encontradas: 0 funções shell (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-pppoe-padt | wc -l` -> `0`) | Blocos lógicos auditados: 3/3 + 19/19 funções Python `def` do heredoc (`rg -n '^def\s+\w+\(' root/usr/sbin/ark-pppoe-padt | wc -l` -> `19`)**

### Ficha Geral do Script (`root/usr/sbin/ark-pppoe-padt:L1-L487`) — Nota: D
- **O que faz e papel arquitetural:** Wrapper multi-runtime (1º `ucode`, 2º Python 3 embutido, 3º POSIX puro) para registro do ledger anti-crash PPPoE (`/etc/ark-pppoe-ledger.json`) e injeção L2 raw de quadros PADT pré-PADI (RFC 2516 §5.5).
- **Contrato / forma correta de chamar:** `/usr/sbin/ark-pppoe-padt <record|flush|status|--self-test> [iface]`. Envs: `ARK_ROOT`, `ARK_LIB_DIR`, `ARK_PPPOE_PADT_BACKEND` (`python`), `ARK_PPPOE_PADT_DRY_RUN`, `ARK_PPPOE_PADT_FORCE`, `ARK_PPPOE_PADT_TEST_GUARD`, `ARK_PPPOE_PADT_OUT`, `ARK_PROC_BYTEORDER`.
- **Chamadores reais e ordem:**
  - `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L45,L107` (`record "$INTERFACE" &`)
  - `root/etc/init.d/ark-pppoe-early:L9` (`boot()`: `flush &`)
  - `root/etc/init.d/ark-hardware-tune:L17` (`boot()`: `flush`, síncrono)
- **Auditoria de engenharia:** O despacho `ucode` (`Bloco 1`) é sólido, mas **ambos os fallbacks** (POSIX `Bloco 2` e Python 3 `Bloco 3`) contêm defeitos P0 comprovados (`L3-P0-106` e `L3-P0-107`). No Git, o arquivo está `100644` (`Makefile:L78,L130,L156` aplica `0755`).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1042`, `net/core/net-sysfs.c:L205-L220`, RFC 2516 §5.5.
- **Sugestão (se Nota < S):** Corrigir preservação Multi-WAN no fallback POSIX (`L3-P0-106`) e tratamento de `OSError`/`carrier_ok` no fallback Python (`L3-P0-107`):
  - **Antes (`L91,L305-L312,L408-L416`):** Fallback POSIX descarta interfaces `!= $_target` ao sobrescrever o ledger; fallback Python lê `carrier` e envia `AF_PACKET` sem `try/except OSError` nem guarda `if dry_run or carrier_ok:`.
  - **Depois:** Preservar todas as entradas ativas no ledger POSIX (e pular escrita se `cmp -s`), e no Python proteger `open(cpath)`/`send_padt_raw` com `try/except OSError` e condicionar envio a `if dry_run or carrier_ok:`.
  - **Impacto:** Elimina perda de ledger Multi-WAN e crashes no boot quando o runtime `ucode`+`socket` não está presente.

### Bloco Lógico 1: Despacho Nativo `ucode` (`root/usr/sbin/ark-pppoe-padt:L5-L16`) — Nota: S
- **O que faz e papel arquitetural:** Verifica disponibilidade de `ucode`, `ark-pppoe-padt.uc`, `require("fs")` e (em `flush` real) `require("socket")`, delegando via `exec ucode "$UCODE_SCRIPT" "$@"`.
- **Contrato / forma correta de chamar:** Respeita `ARK_PPPOE_PADT_BACKEND=python` para forçar fallback Python em testes ou sistemas sem `ucode-mod-socket`.
- **Chamadores reais e ordem:** Entrypoint do script (`L5-L16`).
- **Auditoria de engenharia:** Inteligente: em `flush` sem `ucode-mod-socket` mas com `python3`, cai automaticamente para o backend Python capaz de abrir `AF_PACKET`; sem `python3`, ainda permite `ucode` rodar `record`/`status`/`--self-test`. `shellcheck -s sh` 100% limpo.
- **Confronto com upstream:** `exec` POSIX preserva PID e exit code.
- **Sugestão (se Nota < S):** N/A.

### Bloco Lógico 2: Fallback POSIX Puro (`root/usr/sbin/ark-pppoe-padt:L18-L115`) — Nota: D
- **O que faz e papel arquitetural:** Implementa `status`, `record` e `flush` (no-op informativo) em roteadores legados sem `ucode` nem `python3` (ex.: OpenWrt 19.07 mínimo).
- **Contrato / forma correta de chamar:** Executado quando `! command -v python3` e `ucode` indisponível.
- **Chamadores reais e ordem:** Mesmo CLI do script (`status`, `record [iface]`, `flush`).
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-106` (Destruição de ledger Multi-WAN):** Em `L48-L101`, quando chamado como `ark-pppoe-padt record wan2` (exatamente como faz `05-ark-pppoe-babyjumbo:L107`), `L91` pula todas as sessões diferentes de `wan2`, constrói `_json="{\"wan2\":{...}}"` do zero e em `L100` **sobrescreve `/etc/ark-pppoe-ledger.json` inteiro**, apagando permanentemente o registro de `wan` (e de qualquer outra WAN PPPoE)!
  2. **Achado `L3-P2-102` (Word-splitting, desgaste de flash e falta de `host_uniq`):**
     - `L83-L85`: `_uci_cmd="uci -q ${_root_p:+-c "${_root_p}/etc/config"}"` seguido de `$($_uci_cmd show network ...)` sofre word-splitting quando `ARK_ROOT` tem espaços!
     - Não verifica se o conteúdo do ledger mudou antes de `mv -f "$_tmp" "$_ledger"` (`L100`), gravando flash em todo `ifup`.
     - Emite sempre `"host_uniq_hex":""` sem consultar `network.<sec>.host_uniq` no UCI.
     - Matemática de byte-swap (`L55-L64`) conferida e **correta** para LE (`00004200` -> `0x0042`) e BE (`00000042` -> `0x0042`).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1042` (`v6.12`).
- **Sugestão (se Nota < S):** Ao gravar em fallback POSIX com `$_target`, registrar todas as sessões ativas de `/proc/net/pppoe` (ou preservar chaves antigas de `$_ledger`), evitar gravar quando conteúdo é idêntico (`cmp -s`), ler `host_uniq` e substituir `$_uci_cmd` por helper/argumento condicional seguro:
  - **Antes (`L83-L101`):**
    ```sh
    					_uci_cmd="uci -q ${_root_p:+-c "${_root_p}/etc/config"}"
    					for _sec in $($_uci_cmd show network 2>/dev/null | sed -n "s/^network\.\([^.=]*\)\.proto='pppoe'$/\1/p"); do
    ...
    					[ -n "$_target" ] && [ "$_ifname" != "$_target" ] && continue
    ...
    					printf '%s' "$_json" > "$_tmp" && chmod 0600 "$_tmp" && mv -f "$_tmp" "$_ledger"
    ```
  - **Depois:**
    ```sh
    					if [ -n "$_root_p" ]; then
    						_uci_show="$(uci -q -c "${_root_p}/etc/config" show network 2>/dev/null)"
    					else
    						_uci_show="$(uci -q show network 2>/dev/null)"
    					fi
    					# Não descartar outras interfaces ativas no ledger Multi-WAN (gravar todas as sessões de /proc/net/pppoe)
    					...
    					printf '%s' "$_json" > "$_tmp" && chmod 0600 "$_tmp"
    					if [ -f "$_ledger" ] && cmp -s "$_tmp" "$_ledger" 2>/dev/null; then
    						rm -f "$_tmp"
    					else
    						mv -f "$_tmp" "$_ledger"
    					fi
    ```
  - **Impacto:** Corrige perda P0 de entradas Multi-WAN no ledger em roteadores sem `ucode`/`python3` e evita flash-wear redundante.

### Bloco Lógico 3: Fallback Python 3 Embutido (`root/usr/sbin/ark-pppoe-padt:L117-L487`, 19 funções `def`)

#### `root_path()` [Python] (`root/usr/sbin/ark-pppoe-padt:L135-L137`) — Nota: S
- **O que faz e papel arquitetural:** Prefixa caminhos com `ARK_ROOT` no backend Python.
- **Contrato / forma correta de chamar:** `root_path(p)` -> `str`.
- **Chamadores reais e ordem:** `parse_network_uci_pppoe` (`L193`), `read_mac_for_device` (`L228`), `wait_for_carrier` (`L303`), `cmd_record` (`L318,L325`), `is_session_active` (`L360`), `cmd_flush` (`L374,L379,L398`), `cmd_status` (`L437,L438`).
- **Auditoria de engenharia:** Idêntico ao `ucode`, seguro com `rstrip("/")`.
- **Confronto com upstream:** Biblioteca padrão `os.environ` Python 3.
- **Sugestão (se Nota < S):** N/A.

#### `detect_byteorder()` [Python] (`root/usr/sbin/ark-pppoe-padt:L140-L144`) — Nota: S
- **O que faz e papel arquitetural:** Retorna endianness nativo via `sys.byteorder` (com override `ARK_PROC_BYTEORDER`).
- **Contrato / forma correta de chamar:** `detect_byteorder()` -> `"little"|"big"`.
- **Chamadores reais e ordem:** `cmd_record` (`L317`), `cmd_flush` (`L384`), `cmd_status` (`L443`).
- **Auditoria de engenharia:** Zero forks, 100% exato em todas as arquiteturas (superior ao `uname -m` do `.uc`).
- **Confronto com upstream:** Python `sys.byteorder`.
- **Sugestão (se Nota < S):** N/A.

#### `proc_sid_to_u16()` [Python] (`root/usr/sbin/ark-pppoe-padt:L147-L150`) — Nota: S
- **O que faz e papel arquitetural:** Converte `Id` de `/proc/net/pppoe` para `uint16` de sessão PPPoE.
- **Contrato / forma correta de chamar:** `proc_sid_to_u16(id_hex, byteorder)` -> `int`.
- **Chamadores reais e ordem:** `parse_proc_net_pppoe` (`L179`).
- **Auditoria de engenharia:** Uso limpo de `struct.pack("<H"/">H")` + `struct.unpack("!H")`. Exato contra `pppoe.c:L1042`.
- **Confronto com upstream:** Linux `drivers/net/ppp/pppoe.c:L1042` (`v6.12`).
- **Sugestão (se Nota < S):** N/A.

#### `parse_mac()` [Python] (`root/usr/sbin/ark-pppoe-padt:L153-L157`) — Nota: A
- **O que faz e papel arquitetural:** Converte MAC string em 6 bytes ou lança `ValueError`.
- **Contrato / forma correta de chamar:** `parse_mac(mac_str)` -> `bytes` (6B).
- **Chamadores reais e ordem:** `read_mac_for_device` (`L233`), `build_padt_frame` (`L273,L274`).
- **Auditoria de engenharia:** `bytes(int(p, 16) for p in parts)` aceita octetos fora de `0..255` lançando `ValueError` (OK), mas aceita strings como `"0x01"` ou `"1"` (1 dígito) — validar `len(p) == 2` endurece o parser como no `.uc`.
- **Confronto com upstream:** IEEE 802.3.
- **Sugestão (se Nota < S):** Exigir `all(re.fullmatch(r"[0-9a-f]{2}", p) for p in parts)`.
  - **Antes (`L155-L157`):**
    ```python
        if len(parts) != 6:
            raise ValueError(f"Invalid MAC: {mac_str!r}")
        return bytes(int(p, 16) for p in parts)
    ```
  - **Depois:**
    ```python
        if len(parts) != 6 or any(not re.fullmatch(r"[0-9a-f]{2}", p) for p in parts):
            raise ValueError(f"Invalid MAC: {mac_str!r}")
        return bytes(int(p, 16) for p in parts)
    ```
  - **Impacto:** Paridade estrita com `ark-pppoe-padt.uc:L73`.

#### `split_vlan_device()` [Python] (`root/usr/sbin/ark-pppoe-padt:L160-L167`) — Nota: A
- **O que faz e papel arquitetural:** Separa `<parent>.<vid>` em `(parent, vid)` para `1 <= vid <= 4094`.
- **Contrato / forma correta de chamar:** `split_vlan_device(dev)` -> `(str, int|None)`.
- **Chamadores reais e ordem:** `cmd_record` (`L339`).
- **Auditoria de engenharia:** Correto; mesma limitação menor para nomes 802.1Q arbitrários já observada no `.uc`.
- **Confronto com upstream:** IEEE 802.1Q.
- **Sugestão (se Nota < S):** Mesma melhoria opcional via `/proc/net/vlan/<dev>`.
  - **Antes:** Apenas `dev.rsplit(".", 1)`.
  - **Depois:** Fallback lendo `/proc/net/vlan/<dev>` se não houver sufixo numérico.
  - **Impacto:** Paridade com VLANs UCI customizadas.

#### `parse_proc_net_pppoe()` [Python] (`root/usr/sbin/ark-pppoe-padt:L170-L189`) — Nota: A
- **O que faz e papel arquitetural:** Faz parse de `/proc/net/pppoe` em lista de dicts de sessão.
- **Contrato / forma correta de chamar:** `parse_proc_net_pppoe(content, byteorder)` -> `list[dict]`.
- **Chamadores reais e ordem:** `cmd_record` (`L323`), `cmd_flush` (`L384`), `cmd_status` (`L443`), `run_self_test` (`L451,L453`).
- **Auditoria de engenharia:** Em `L179`, se uma linha anômala tiver `fields[0]` não-hexadecimal, `proc_sid_to_u16` lança `ValueError` não capturado (enquanto `.uc` ignora silenciosamente).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1035-L1043`.
- **Sugestão (se Nota < S):** Envolver `proc_sid_to_u16` em `try/except ValueError: continue`.
  - **Antes (`L179`):** `sid = proc_sid_to_u16(fields[0], byteorder)`
  - **Depois:**
    ```python
            try:
                sid = proc_sid_to_u16(fields[0], byteorder)
            except ValueError:
                continue
    ```
  - **Impacto:** Resiliência a linhas malformadas.

#### `parse_network_uci_pppoe()` [Python] (`root/usr/sbin/ark-pppoe-padt:L192-L221`) — Nota: B
- **O que faz e papel arquitetural:** Lê `/etc/config/network` para mapear seções `proto='pppoe'` para `device` e `host_uniq`.
- **Contrato / forma correta de chamar:** `parse_network_uci_pppoe()` -> `dict`.
- **Chamadores reais e ordem:** `cmd_record` (`L324`).
- **Auditoria de engenharia:** **Achado `L3-P2-102`:** Mesmo defeito de regex da versão `.uc` em `L212` (`^option\s+([a-zA-Z0-9_]+)\s+['"]?([^'"]*)['"]?` captura comentários `#` inline em valores sem aspas).
- **Confronto com upstream:** Sintaxe UCI OpenWrt.
- **Sugestão (se Nota < S):** Usar regex separando aspas simples/duplas vs token sem `#`:
  - **Antes (`L212-L214`):**
    ```python
            m_opt = re.match(r"^option\s+([a-zA-Z0-9_]+)\s+['\"]?([^'\"]*)['\"]?", line)
            if m_opt:
                ifaces[cur][m_opt.group(1)] = m_opt.group(2).strip()
    ```
  - **Depois:**
    ```python
            m_opt = re.match(r"^option\s+([a-zA-Z0-9_]+)\s+(?:'([^']*)'|\"([^\"]*)\"|([^\s#]+))", line)
            if m_opt:
                val = next(g for g in m_opt.groups()[1:] if g is not None)
                ifaces[cur][m_opt.group(1)] = val.strip()
    ```
  - **Impacto:** Evita corrupção de `device` por comentário `#` inline.

#### `read_mac_for_device()` [Python] (`root/usr/sbin/ark-pppoe-padt:L224-L237`) — Nota: A
- **O que faz e papel arquitetural:** Lê `/sys/class/net/<cand>/address` com fallback `parent_dev` e validação via `parse_mac()`.
- **Contrato / forma correta de chamar:** `read_mac_for_device(dev, parent_dev)` -> `str`.
- **Chamadores reais e ordem:** `cmd_record` (`L340`).
- **Auditoria de engenharia:** Captura `ValueError`, mas não `OSError` caso a interface desapareça entre `os.path.exists(p)` e `open(p)` (TOCTOU durante teardown de VLAN).
- **Confronto com upstream:** Linux sysfs `/sys/class/net`.
- **Sugestão (se Nota < S):** Incluir `OSError` no `except`:
  - **Antes (`L229-L236`):** `if os.path.exists(p): with open(p, ...)` fora do `try`.
  - **Depois:** Colocar `open(p)` dentro de `try: ... except (OSError, ValueError): pass`.
  - **Impacto:** Elimina crash TOCTOU em remoção concorrente de interface.

#### `load_ledger()` [Python] (`root/usr/sbin/ark-pppoe-padt:L240-L248`) — Nota: S
- **O que faz e papel arquitetural:** Lê `/etc/ark-pppoe-ledger.json` retornando `{}` em ausência ou erro de JSON.
- **Contrato / forma correta de chamar:** `load_ledger(path)` -> `dict`.
- **Chamadores reais e ordem:** `update_ledger_if_changed` (`L252`), `cmd_flush` (`L375`), `cmd_status` (`L437`).
- **Auditoria de engenharia:** Captura `(OSError, ValueError)` e verifica `isinstance(obj, dict)`.
- **Confronto com upstream:** Python `json.load`.
- **Sugestão (se Nota < S):** N/A.

#### `update_ledger_if_changed()` [Python] (`root/usr/sbin/ark-pppoe-padt:L251-L267`) — Nota: B
- **O que faz e papel arquitetural:** Persiste alteração no ledger com arquivo temporário por PID, `os.fsync()`, `chmod 0600` e `os.replace()`.
- **Contrato / forma correta de chamar:** `update_ledger_if_changed(ledger_path, iface, entry)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_record` (`L353`), `run_self_test` (`L462,L464`).
- **Auditoria de engenharia:** **Achado `L3-P1-105`:** Muito superior à versão `.uc` por usar `.tmp.<pid>` + `os.fsync()` + `os.replace()`, porém ainda **sem `fcntl.flock()`**, mantendo janela de lost-update quando `05-ark-pppoe-babyjumbo` roda `record wan &` e `record wan2 &` concorrentemente; e `chmod(0o600)` ocorre depois de `open(..., "w")` (pequena janela com umask padrão antes do chmod — usar `os.open(..., 0o600)` evita).
- **Confronto com upstream:** POSIX `fcntl.flock`, `os.fsync`, `os.replace`.
- **Sugestão (se Nota < S):** Envolver read-modify-write com `fcntl.flock(lk, fcntl.LOCK_EX)` sobre `/tmp/ark-pppoe-ledger.lock`:
  - **Antes (`L251-L257`):**
    ```python
    def update_ledger_if_changed(ledger_path, iface, entry):
        ledger = load_ledger(ledger_path)
    ```
  - **Depois:**
    ```python
    def update_ledger_if_changed(ledger_path, iface, entry):
        import fcntl
        with open(root_path("/tmp/ark-pppoe-ledger.lock"), "w") as lk:
            fcntl.flock(lk.fileno(), fcntl.LOCK_EX)
            ledger = load_ledger(ledger_path)
            ...
    ```
  - **Impacto:** Elimina lost-update em Multi-WAN PPPoE.

#### `build_padt_frame()` [Python] (`root/usr/sbin/ark-pppoe-padt:L270-L288`) — Nota: S
- **O que faz e papel arquitetural:** Serializa quadro L2 PADT (opcionalmente 802.1Q + `Host-Uniq` + `Generic-Error`) em `bytes`.
- **Contrato / forma correta de chamar:** `build_padt_frame(ac_mac, cpe_mac, sid, vlan_id=None, host_uniq_hex="", generic_error="")` -> `bytes`.
- **Chamadores reais e ordem:** `cmd_flush` (`L401`), `run_self_test` (`L455,L457`).
- **Auditoria de engenharia:** 100% conforme RFC 2516 §5.5 e paridade byte-a-byte com o `.uc`.
- **Confronto com upstream:** `https://www.rfc-editor.org/rfc/rfc2516.txt` (§5.5).
- **Sugestão (se Nota < S):** N/A.

#### `send_padt_raw()` [Python] (`root/usr/sbin/ark-pppoe-padt:L291-L299`) — Nota: D
- **O que faz e papel arquitetural:** Abre `AF_PACKET`/`SOCK_RAW`, faz `bind((tx_dev, 0))` e envia o quadro PADT bruto.
- **Contrato / forma correta de chamar:** `send_padt_raw(tx_dev, frame)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_flush` (`L413`).
- **Auditoria de engenharia:** **Achado `L3-P0-107`:** Não possui `try/except OSError`! Se `tx_dev` estiver `DOWN` (`ENETDOWN`), inexistente (`ENODEV`) ou sem permissão (`EPERM`), `s.bind()` ou `s.send()` lança `OSError` não tratada e **derruba todo o processo `cmd_flush`**, impedindo o flush das demais WANs no ledger e omitindo a saída JSON/arquivo `out_path`. Além disso, `s.bind((tx_dev, 0))` deixa `sll_protocol = 0` em vez de passar `ETH_P_8021Q`/`ETH_P_PPPOE_DISC`.
- **Confronto com upstream:** `https://man7.org/linux/man-pages/man7/packet.7.html` (`L121-L123`); Linux `net/packet/af_packet.c` (`ENETDOWN`/`ENODEV` em `packet_sendmsg`).
- **Sugestão (se Nota < S):** Capturar `OSError` e retornar `False`, passando `eth_proto` no `bind`:
  - **Antes (`L291-L299`):**
    ```python
    def send_padt_raw(tx_dev, frame):
        if not hasattr(socket, "AF_PACKET"):
            return False
        s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, 0)
        try:
            s.bind((tx_dev, 0))
            return s.send(frame) > 0
        finally:
            s.close()
    ```
  - **Depois:**
    ```python
    def send_padt_raw(tx_dev, frame, eth_proto=ETH_P_PPPOE_DISC):
        if not hasattr(socket, "AF_PACKET"):
            return False
        s = None
        try:
            s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, 0)
            s.bind((tx_dev, eth_proto))
            return s.send(frame) > 0
        except OSError:
            return False
        finally:
            if s is not None:
                s.close()
    ```
  - **Impacto:** Evita crash P0 do processo `flush` em erro de rede/dispositivo.

#### `wait_for_carrier()` [Python] (`root/usr/sbin/ark-pppoe-padt:L302-L313`) — Nota: D
- **O que faz e papel arquitetural:** Faz polling de 100 ms em `/sys/class/net/<tx_dev>/carrier` aguardando `"1"`.
- **Contrato / forma correta de chamar:** `wait_for_carrier(tx_dev, max_iters)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_flush` (`L408`).
- **Auditoria de engenharia:** **Achado `L3-P0-107` (Crash P0 garantido quando interface está administrativamente DOWN no boot):** Em `L305-L307` e `L310-L312`, faz `if os.path.exists(cpath): with open(cpath, "r") as f: f.read()` **sem `try/except OSError`**! No kernel Linux, quando `tx_dev` ainda não tem `IFF_UP` (ex.: `S21ark-pppoe-early` no boot), o nó `/sys/class/net/<tx_dev>/carrier` **existe**, `open()` tem sucesso e **`read()` retorna `-EINVAL` (`OSError: [Errno 22] Invalid argument`)**, causando crash imediato com traceback! Além disso, timeout é de 20 iterações (2s), divergindo das 100 iterações (10s) do `.uc` (`L3-P2-102`).
- **Confronto com upstream:** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/core/net-sysfs.c?h=v6.12` (`L201-L220`, `carrier_show`: `int ret = -EINVAL; ... if (netif_running(netdev)) { ... } return ret;`).
- **Sugestão (se Nota < S):** Capturar `OSError` ao ler `carrier`:
  - **Antes (`L305-L313`):**
    ```python
            if os.path.exists(cpath):
                with open(cpath, "r", encoding="utf-8") as f:
                    if f.read().strip() == "1":
                        return True
    ```
  - **Depois:**
    ```python
            try:
                with open(cpath, "r", encoding="utf-8") as f:
                    if f.read().strip() == "1":
                        return True
            except OSError:
                pass
    ```
  - **Impacto:** Corrige crash P0 no boot em sistemas usando o backend Python (OpenWrt 19.07–22.03 ou sem `ucode-mod-socket`).

#### `cmd_record()` [Python] (`root/usr/sbin/ark-pppoe-padt:L316-L356`) — Nota: B
- **O que faz e papel arquitetural:** Grava sessões PPPoE ativas no ledger JSON (backend Python).
- **Contrato / forma correta de chamar:** `cmd_record(target_iface)` -> `0`.
- **Chamadores reais e ordem:** `main` (`L476`).
- **Auditoria de engenharia:** Herda a falta de `flock` de `update_ledger_if_changed()` (`L3-P1-105`) e o regex de comentário inline de `parse_network_uci_pppoe()` (`L3-P2-102`).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1042`.
- **Sugestão (se Nota < S):** Aplicar `fcntl.flock` em `update_ledger_if_changed()` (`L3-P1-105`) e corrigir regex de comentário inline em `parse_network_uci_pppoe()` (`L3-P2-102`):
  - **Antes (`L353`):** Chama `update_ledger_if_changed(ledger_path, matched_iface, entry)` sem exclusão mútua entre chamadas concorrentes de `record`.
  - **Depois:** Serializar o ciclo `load_ledger -> os.replace` sob `fcntl.flock(..., LOCK_EX)` em `/tmp/ark-pppoe-ledger.lock`.
  - **Impacto:** Consistência Multi-WAN sem lost-update.

#### `is_session_active()` [Python] (`root/usr/sbin/ark-pppoe-padt:L359-L370`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se a sessão do ledger está ativa para impedir envio de PADT contra conexão viva (`AL-ARK-025`).
- **Contrato / forma correta de chamar:** `is_session_active(ifname, entry, active_sessions)` -> `bool`.
- **Chamadores reais e ordem:** `cmd_flush` (`L391`).
- **Auditoria de engenharia:** Correto na proteção real (`L360` e `L368`); contém a mesma comparação morta `s.get("device") == want_ppp` em `L366` (`L3-P2-102`).
- **Confronto com upstream:** `drivers/net/ppp/pppoe.c:L1040`.
- **Sugestão (se Nota < S):** Remover a comparação inalcançável `s.get("device") == want_ppp`:
  - **Antes (`L364-L369`):**
    ```python
        want_ppp = f"pppoe-{ifname}"
        for s in active_sessions:
            if s.get("device") == want_ppp:
                return True
            if want_sid > 0 and s.get("session_id") == want_sid ...
    ```
  - **Depois:**
    ```python
        for s in active_sessions:
            if want_sid > 0 and s.get("session_id") == want_sid ...
    ```
  - **Impacto:** Limpeza de código morto.

#### `cmd_flush()` [Python] (`root/usr/sbin/ark-pppoe-padt:L373-L433`) — Nota: D
- **O que faz e papel arquitetural:** Envia 2 pulsos PADT para sessões zumbis no ledger (backend Python).
- **Contrato / forma correta de chamar:** `cmd_flush(target_iface)` -> `0`.
- **Chamadores reais e ordem:** `main` (`L478`).
- **Auditoria de engenharia:** **Achado `L3-P0-107`:**
  1. Ao contrário de `ark-pppoe-padt.uc:L372` (`if (dry_run || carrier_ok)`), `L408-L416` **não checa `carrier_ok`** antes do loop `for i in range(2):` — tenta enviar `send_padt_raw` mesmo com interface sem link, disparando `OSError` não tratada!
  2. Não captura `ValueError`/`KeyError` de `build_padt_frame()` se uma entrada do ledger estiver incompleta (enquanto `.uc:L367` faz `if (!frame) continue;`).
  3. Não revalida `is_session_active()` após `wait_for_carrier()` (`L3-P1-106`).
- **Confronto com upstream:** `net/core/net-sysfs.c:L205-L220`, RFC 2516 §5.5.
- **Sugestão (se Nota < S):** Proteger `build_padt_frame`, revalidar `is_session_active` e condicionar envio a `if dry_run or carrier_ok:`:
  - **Antes (`L408-L416`):**
    ```python
            carrier_ok = wait_for_carrier(tx_dev, 1 if dry_run else 20)
            pulses = 0
            for i in range(2):
                if dry_run:
                    pulses += 1
                elif send_padt_raw(tx_dev, frame):
                    pulses += 1
                if i == 0:
                    time.sleep(0.15)
    ```
  - **Depois:**
    ```python
            carrier_ok = wait_for_carrier(tx_dev, 1 if dry_run else 20)
            pulses = 0
            if dry_run or carrier_ok:
                eth_proto = ETH_P_8021Q if tag_vlan is not None else ETH_P_PPPOE_DISC
                for i in range(2):
                    if dry_run:
                        pulses += 1
                    elif send_padt_raw(tx_dev, frame, eth_proto):
                        pulses += 1
                    if i == 0:
                        time.sleep(0.15)
    ```
  - **Impacto:** Elimina crash P0 e alinha segurança/paridade com o backend `ucode`.

#### `cmd_status()` [Python] (`root/usr/sbin/ark-pppoe-padt:L436-L447`) — Nota: S
- **O que faz e papel arquitetural:** Imprime JSON com o ledger e as sessões ativas de `/proc/net/pppoe`.
- **Contrato / forma correta de chamar:** `cmd_status(target_iface)` -> `0`.
- **Chamadores reais e ordem:** `main` (`L480`).
- **Auditoria de engenharia:** Somente leitura, paridade com `.uc`.
- **Confronto com upstream:** Python `json.dumps`.
- **Sugestão (se Nota < S):** N/A.

#### `run_self_test()` [Python] (`root/usr/sbin/ark-pppoe-padt:L450-L467`) — Nota: S
- **O que faz e papel arquitetural:** Valida parse LE/BE, geração de quadros PADT untagged/VLAN+Host-Uniq e idempotência de inode no `update_ledger_if_changed`.
- **Contrato / forma correta de chamar:** `run_self_test()` -> `0` (imprime `OK`).
- **Chamadores reais e ordem:** `main` (`L474`).
- **Auditoria de engenharia:** Inclusive verifica `os.stat(lp).st_ino == ino` garantindo zero flash-wear em identidade repetida.
- **Confronto com upstream:** RFC 2516 §5.5.
- **Sugestão (se Nota < S):** N/A.

#### `main()` [Python] (`root/usr/sbin/ark-pppoe-padt:L470-L486`) — Nota: S
- **O que faz e papel arquitetural:** Despacha `sys.argv[1]` (`--self-test`, `record`, `flush`, `status`) e devolve código `2` em subcomando inválido.
- **Contrato / forma correta de chamar:** `sys.exit(main())`.
- **Chamadores reais e ordem:** Bloco `__main__` (`L485-L486`), via `exec python3 - "$@" << 'PYEOF'` (`L117`).
- **Auditoria de engenharia:** Limpo e consistente com `.uc`.
- **Confronto com upstream:** Python 3 `sys.argv`.
- **Sugestão (se Nota < S):** N/A.

---

## 6. `root/usr/sbin/ark-autowan-daemon`

**Funções encontradas: 10 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-autowan-daemon | wc -l` -> `10`) | Funções auditadas: 10/10 (+ bloco boot/loop `L1-L18, L403-L408`)**

### `sync_autowan_mwan()` (`root/usr/sbin/ark-autowan-daemon:L19-L40`) — Nota: B
- **O que faz e papel arquitetural:** Conta interfaces WAN ativas no UCI (`wan`, `wan2..9`, exceto `wan6`/`dhcpv6`/`none`) e ativa/reinicia `mwan3` quando há `>= 2` links ou para/desativa `mwan3` em Single-WAN para poupar RAM/CPU.
- **Contrato / forma correta de chamar:** `sync_autowan_mwan <pol>` (`balanced`, `failover`, `failover_wan2`, `balanced_devices`, `wan1..wan9`). Sem locks internos.
- **Chamadores reais e ordem:** `run_autowan_cycle()` síncrono no Link UP (`L270,L292,L350,L371`) e assíncrono em subshells `&` no Link DOWN (`L309,L312,L388,L391`).
- **Auditoria de engenharia:** **Achado `L3-P1-108`:** Como é chamada tanto em foreground (Link UP) quanto em subshells `&` não serializados (Link DOWN), um flap rápido de cabo pode executar dois `sync_autowan_mwan()` em paralelo — o subshell `DOWN` atrasado pode parar/desativar `mwan3` **depois** que o `UP` já promoveu o segundo link! Além disso, `L23,L25,L27` usam `local x="$(...)"` (`SC2155`) e `L32-L38` não verificam `[ -x /etc/init.d/mwan3 ]` (silenciado por `|| true`).
- **Confronto com upstream:** `/etc/init.d/mwan3` OpenWrt (`packages/net/mwan3`); `shellcheck -s sh` aponta `SC2155` em `L23,L25,L27`.
- **Sugestão (se Nota < S):** Serializar todas as mutações (`wan-save` + `sync_autowan_mwan`) com `flock` sobre `$LOCK_FILE` (`/var/run/ark-autowan.lock`, já declarado em `L8` e atualmente morto!):
  - **Antes (`L309,L312`):**
    ```sh
    (/usr/sbin/equipe-dashboard-control wan-save iface="$dyn_wan" mode=lan >/dev/null 2>&1; sync_autowan_mwan "$pol" >/dev/null 2>&1; ...) &
    ```
  - **Depois:**
    ```sh
    (
    	exec 9>"$LOCK_FILE"
    	flock 9 || exit 0
    	/usr/sbin/equipe-dashboard-control wan-save iface="$dyn_wan" mode=lan >/dev/null 2>&1
    	sync_autowan_mwan "$pol" >/dev/null 2>&1
    	/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1
    ) </dev/null >/dev/null 2>&1 &
    ```
  - **Impacto:** Elimina corrida entre Link UP e Link DOWN na ativação/desativação do `mwan3`.

### `find_next_free_wan()` (`root/usr/sbin/ark-autowan-daemon:L42-L59`) — Nota: C
- **O que faz e papel arquitetural:** Busca o primeiro slot UCI livre entre `wan2..wan8` (pulando `wan6` reservado a IPv6) para promover uma porta recém-conectada com DHCP upstream.
- **Contrato / forma correta de chamar:** `next_wan="$(find_next_free_wan)"` -> imprime nome da interface no stdout.
- **Chamadores reais e ordem:** `run_autowan_cycle()` (`L280,L359`).
- **Auditoria de engenharia:** **Achado `L3-P1-108`:** Se `wan2..wan8` estiverem todos em uso, `L58` retorna incondicionalmente `echo "wan9"` **sem verificar se `wan9` já está ocupado** — sobrescrevendo uma WAN9 ativa! Também possui `SC2155` em `L50,L51`.
- **Confronto com upstream:** `shellcheck -s sh` (`SC2155`).
- **Sugestão (se Nota < S):** Estender o loop até `idx=9` e retornar erro (`return 1`) caso nenhum slot esteja livre, verificando o retorno no chamador:
  - **Antes (`L44,L58`):**
    ```sh
    	while [ "$idx" -le 8 ]; do
    		...
    	done
    	echo "wan9"
    ```
  - **Depois:**
    ```sh
    	while [ "$idx" -le 9 ]; do
    		...
    	done
    	return 1
    ```
  - **Impacto:** Impede sobrescrita silenciosa de uma `wan9` em produção.

### `is_dev_already_wan()` (`root/usr/sbin/ark-autowan-daemon:L61-L72`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se um netdev físico (como `lan1`..`lan4` ou `eth1`) já pertence a alguma interface WAN ativa (`auto != 0`, `proto != none|dhcpv6`) no UCI.
- **Contrato / forma correta de chamar:** `is_dev_already_wan <dev>` -> exit code `0` (já é WAN) ou `1` (não é WAN).
- **Chamadores reais e ordem:** `run_autowan_cycle()` (`L275`).
- **Auditoria de engenharia:** Cobre `device` e `ifname` (OpenWrt 19.07–25.12). Contudo não compara a base física de dispositivos VLAN (ex.: se `wan` usa `eth1.10`, `is_dev_already_wan eth1` retorna `1`, podendo tentar sondar `eth1` diretamente se `eth1` entrar em `dsa_ports`!). Também tem `SC2155` em `L64,L66,L68`.
- **Confronto com upstream:** UCI `network.<iface>.device` (21.02+) / `ifname` (19.07).
- **Sugestão (se Nota < S):** Casar também prefixo VLAN (`[ "$d" = "$dev" ] || [ "${d%%.*}" = "$dev" ]`) e separar `local`:
  - **Antes (`L69`):** `[ "$d" = "$dev" ] && return 0`
  - **Depois:** `{ [ "$d" = "$dev" ] || [ "${d%%.*}" = "$dev" ]; } && return 0`
  - **Impacto:** Evita sondar uma porta física já ocupada por WAN PPPoE/DHCP com VLAN tag.

### `probe_dhcp_upstream()` (`root/usr/sbin/ark-autowan-daemon:L74-L98`) — Nota: C
- **O que faz e papel arquitetural:** Isola temporariamente uma porta DSA da bridge `br-lan` (`nomaster`, proteção contra Rogue DHCP), dispara 1 `DHCPDISCOVER` via `udhcpc` (timeout 1s) e devolve a porta a `br-lan` se nenhum servidor DHCP upstream responder.
- **Contrato / forma correta de chamar:** `probe_dhcp_upstream <dev>` -> exit code `0` (DHCP upstream encontrado) ou não-zero (mantida/restaurada em LAN).
- **Chamadores reais e ordem:** `run_autowan_cycle()` (`L258,L279`).
- **Auditoria de engenharia:** **Achado `L3-P1-108`:**
  1. **Sem proteção de `trap` durante `nomaster`:** Se o daemon receber `SIGTERM` (ex.: `/etc/init.d/ark-autowan stop`) ou `SIGKILL` (`network.sh:L1622` usa `pkill -9 -f ark-autowan-daemon`) durante `sleep 1` (`L86`) ou `udhcpc` (`L89`), a porta LAN fica **permanentemente desconectada de `br-lan`** (porta morta até reboot)!
  2. **`grep -q "\<$dev\>"` incompatível com musl POSIX BRE (`L79`):** No OpenWrt (`CONFIG_BUSYBOX_DEFAULT_EXTRA_COMPAT=n`, musl TRE), `\<` e `\>` não são âncoras de palavra POSIX BRE, fazendo o braço `brctl show br-lan | grep -q "\<$dev\>"` falhar sempre (e sem escape para `.` em nomes VLAN). Funciona hoje apenas graças ao fallback `|| ip link show "$dev" | grep -q "master br-lan"` — mas quebra em ambientes legados sem `ip-full`!
  3. **Flags `udhcpc` (`L89`):** `udhcpc -i "$dev" -n -q -f -t 1 -T 1 -s /bin/true` verificadas como 100% válidas no BusyBox upstream (`networking/udhcp/dhcpc.c:L1153-L1178`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L7-L9`: `BUSYBOX_DEFAULT_EXTRA_COMPAT default n`).
  - `https://raw.githubusercontent.com/mirror/busybox/master/findutils/grep.c` (`L81,L83,L110`: `-F -w` suportado nativamente).
  - `https://raw.githubusercontent.com/mirror/busybox/master/networking/udhcp/dhcpc.c` (`L1153-L1178`: flags `-i -n -q -f -t -T -s`).
- **Sugestão (se Nota < S):** Trocar `grep -q "\<$dev\>"` por `grep -Fqw "$dev"` (ou checar diretamente `[ -e "/sys/class/net/$dev/master" ]` com 0 forks!) e registrar variável global de restauração em `trap` `TERM INT`:
  - **Antes (`L79-L82`):**
    ```sh
    	if brctl show br-lan 2>/dev/null | grep -q "\<$dev\>" || ip link show "$dev" 2>/dev/null | grep -q "master br-lan"; then
    		was_in_br=1
    		ip link set "$dev" nomaster >/dev/null 2>&1 || brctl delif br-lan "$dev" >/dev/null 2>&1 || true
    	fi
    ```
  - **Depois:**
    ```sh
    	if [ "$(basename "$(readlink "/sys/class/net/$dev/master" 2>/dev/null)" 2>/dev/null)" = "br-lan" ] || \
    	   brctl show br-lan 2>/dev/null | grep -Fqw "$dev"; then
    		was_in_br=1
    		_ARK_PROBED_LAN_DEV="$dev"
    		ip link set "$dev" nomaster >/dev/null 2>&1 || brctl delif br-lan "$dev" >/dev/null 2>&1 || true
    	fi
    	# Ao restaurar ou encerrar no trap TERM/INT: reanexar $_ARK_PROBED_LAN_DEV a br-lan e limpar variável
    ```
  - **Impacto:** Elimina porta LAN órfã em `SIGTERM` e corrige `grep` não-POSIX em OpenWrt musl.

### `swconfig_quarantine_port()` (`root/usr/sbin/ark-autowan-daemon:L100-L127`) — Nota: D
- **O que faz e papel arquitetural:** Move temporariamente uma porta física `swconfig` da VLAN 1 para a VLAN de quarentena 99 (PVID 99) antes de sondar DHCP.
- **Contrato / forma correta de chamar:** `swconfig_quarantine_port <port_num>`.
- **Chamadores reais e ordem:** `probe_swconfig_dhcp()` (`L157`).
- **Auditoria de engenharia:** **Achado `L3-P0-108` (Hardcode destrutivo em hardware `swconfig` não-DGL-5500):**
  1. Hardcoda `switch0`, CPU port **`0t`** (`L120,L123`) e índice VLAN **`99`** (`L115-L125`) — ignorando `/etc/board.json` e `ark_board_switch_cpu_tag()` (que já existe no próprio repo em `network.sh:L1642`!).
  2. Em roteadores MT7620/MT7621/ipq40xx/ar8327 onde a porta CPU é `6t` (e porta `0` é física!), `swconfig dev switch0 vlan 99 set ports "... 0t"` desconecta a quarentena da CPU e injeta tráfego tagged na porta física 0!
  3. Em switches com tabela VLAN de 16 entradas (ex.: AR8216/AR8316/MT7530 legados), `vlan 99` falha silenciosamente (`>/dev/null 2>&1`), mas `L112` já removeu a porta `$p` da VLAN 1 e `L125` aplicou `pvid 99` — derrubando a porta LAN!
- **Confronto com upstream:** OpenWrt `swconfig` e `/etc/board.json` (`target/linux/*/base-files/etc/board.d/02_network` usa CPU port `0t` ou `6t` conforme SoC).
- **Sugestão (se Nota < S):** Descobrir `cpu_tag` via `ark_board_switch_cpu_tag` (ou UCI `@switch_vlan[0].ports`), checar erro de `swconfig dev switch0 vlan "$q_vid" set vid "$q_vid"` **antes** de remover `$p` da VLAN 1, e usar um slot livre dentro dos limites do switch:
  - **Antes (`L103-L126`):** Remove da VLAN 1 primeiro e hardcoda `0t` e `vlan 99` sem checar exit codes.
  - **Depois:**
    ```sh
    	local cpu_tag
    	cpu_tag="$(ark_board_switch_cpu_tag 2>/dev/null || echo '0t')"
    	swconfig dev switch0 vlan 99 set vid 99 >/dev/null 2>&1 || return 1
    	# só então remove $p da VLAN 1 e adiciona "$p $cpu_tag" na VLAN 99
    ```
  - **Impacto:** Impede quebra de switching e vazamento de frames na porta 0 em roteadores `swconfig` com CPU `6t` ou tabela de 16 VLANs.

### `swconfig_release_to_lan()` (`root/usr/sbin/ark-autowan-daemon:L129-L152`) — Nota: B
- **O que faz e papel arquitetural:** Remove uma porta física da VLAN 99 de quarentena e restaura-a na VLAN 1 com PVID 1.
- **Contrato / forma correta de chamar:** `swconfig_release_to_lan <port_num>`.
- **Chamadores reais e ordem:** `probe_swconfig_dhcp()` (`L172`).
- **Auditoria de engenharia:** **Achado `L3-P0-108`:** Herda hardcode `switch0` e `vlan 99`; além disso, em `L149`, se `v1_ports` vier vazio por erro transitório de `swconfig`, aplica `ports " $p"` apagando todas as outras portas LAN e a porta CPU da VLAN 1 (lockout total da LAN!). Tem `SC2155` em `L132,L143`.
- **Confronto com upstream:** `swconfig` OpenWrt.
- **Sugestão (se Nota < S):** Abortar `set ports` se `v1_ports` estiver vazio:
  - **Antes (`L143-L150`):**
    ```sh
    	local v1_ports="$(swconfig dev switch0 vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
    	...
    	swconfig dev switch0 vlan 1 set ports "$v1_ports" >/dev/null 2>&1
    ```
  - **Depois:**
    ```sh
    	local v1_ports
    	v1_ports="$(swconfig dev switch0 vlan 1 get ports 2>/dev/null | sed 's/VLAN 1: //')"
    	[ -n "$v1_ports" ] || return 1
    	...
    	swconfig dev switch0 vlan 1 set ports "$v1_ports" >/dev/null 2>&1
    ```
  - **Impacto:** Proteção anti-lockout da VLAN 1 em caso de falha de leitura do `swconfig`.

### `probe_swconfig_dhcp()` (`root/usr/sbin/ark-autowan-daemon:L154-L188`) — Nota: D
- **O que faz e papel arquitetural:** Isola porta física `swconfig` na VLAN 99, cria interface temporária `eth0.99`, roda `udhcpc` (1s), remove `eth0.99` e restaura ou prepara a porta para promoção WAN.
- **Contrato / forma correta de chamar:** `probe_swconfig_dhcp <port_num>` -> `0` (DHCP upstream) ou `1` (liberada para LAN).
- **Chamadores reais e ordem:** `run_autowan_cycle()` (`L338,L358`).
- **Auditoria de engenharia:** **Achado `L3-P0-108`:**
  1. Hardcoda **`eth0`** e **`eth0.99`** (`L161-L168`). Se o roteador usar `eth1` para o switch, `eth0.99` nunca recebe resposta; pior, **se o usuário já tiver uma VLAN 99 real (`eth0.99`, ex.: ISP VLAN 99!), `L168` (`ip link delete eth0.99`) DELETA a interface de produção do usuário!**
  2. Não verifica se `swconfig_quarantine_port "$p"` falhou (`L157`) e não possui `trap` para restaurar a porta se morto durante `sleep 1` / `udhcpc`.
  3. `L177` tem `SC2155`.
- **Confronto com upstream:** `ip-link(8)`, `udhcpc` (`networking/udhcp/dhcpc.c`).
- **Sugestão (se Nota < S):** Descobrir o netdev real do switch (via UCI `network.@device` / `network.lan.ifname`), verificar que `<base>.99` não preexiste antes de criar/deletar, e propagar falha de `swconfig_quarantine_port`:
  - **Antes (`L157-L168`):**
    ```sh
    	swconfig_quarantine_port "$p"
    	sleep 1
    	ip link add link eth0 name eth0.99 type vlan id 99 >/dev/null 2>&1 || true
    	...
    	ip link delete eth0.99 >/dev/null 2>&1 || true
    ```
  - **Depois:**
    ```sh
    	local sw_dev="${ARK_SWCONFIG_DEV:-eth0}" created_vlan=0
    	[ ! -d "/sys/class/net/${sw_dev}.99" ] || return 1
    	swconfig_quarantine_port "$p" || return 1
    	sleep 1
    	if ip link add link "$sw_dev" name "${sw_dev}.99" type vlan id 99 >/dev/null 2>&1; then
    		created_vlan=1
    	fi
    	...
    	[ "$created_vlan" = "1" ] && ip link delete "${sw_dev}.99" >/dev/null 2>&1 || true
    ```
  - **Impacto:** Impede deleção de interface VLAN 99 de produção do usuário e quebra em switches fora de `eth0`.

### `is_swconfig_port_already_wan()` (`root/usr/sbin/ark-autowan-daemon:L190-L207`) — Nota: A
- **O que faz e papel arquitetural:** Verifica no UCI se a porta física `swconfig` já consta em alguma `switch_vlan` diferente de `1` (LAN) e `99` (quarentena).
- **Contrato / forma correta de chamar:** `is_swconfig_port_already_wan <port_num>` -> `0` (já é WAN) ou `1`.
- **Chamadores reais e ordem:** `run_autowan_cycle()` (`L355`).
- **Auditoria de engenharia:** Lógica limpa; único detalhe menor é `SC2155` em `L194,L197` e assumir que VLAN 1 é sempre LAN (padrão OpenWrt).
- **Confronto com upstream:** UCI `network.@switch_vlan[N].{vlan,ports}` (OpenWrt `swconfig`).
- **Sugestão (se Nota < S):** Separar declaração `local v ports` da atribuição (`SC2155`).
  - **Antes (`L194`):** `local v="$(uci -q get ...)"`
  - **Depois:** `local v; v="$(uci -q get ...)"`
  - **Impacto:** Conformidade POSIX/shellcheck.

### `init_swconfig_quarantine()` (`root/usr/sbin/ark-autowan-daemon:L209-L220`) — Nota: D
- **O que faz e papel arquitetural:** Inicializa VLAN 99 no `switch0` com apenas a porta CPU no arranque do daemon.
- **Contrato / forma correta de chamar:** `init_swconfig_quarantine` — chamado uma vez antes do loop principal (`L403`).
- **Chamadores reais e ordem:** Top-level (`L403`).
- **Auditoria de engenharia:** **Achado `L3-P0-108`:** Hardcoda `switch0`, `vlan 99` e porta CPU `"0t"` (`L217-L219`) sem consultar `/etc/board.json` nem verificar se o usuário já usa VLAN 99 no switch!
- **Confronto com upstream:** OpenWrt `swconfig` / `board.json`.
- **Sugestão (se Nota < S):** Resolver `cpu_tag` via `ark_board_switch_cpu_tag` e verificar se VLAN 99 já existe no UCI (`network.@switch_vlan`) antes de sobrescrevê-la:
  - **Antes (`L217-L219`):**
    ```sh
    	swconfig dev switch0 vlan 99 set vid 99 >/dev/null 2>&1
    	swconfig dev switch0 vlan 99 set ports "0t" >/dev/null 2>&1
    	swconfig dev switch0 set apply >/dev/null 2>&1
    ```
  - **Depois:**
    ```sh
    	uci -q show network | grep -q "\.vlan='99'$" && return 0
    	local cpu_tag
    	cpu_tag="$(ark_board_switch_cpu_tag 2>/dev/null || echo '0t')"
    	swconfig dev switch0 vlan 99 set vid 99 >/dev/null 2>&1 || return 0
    	swconfig dev switch0 vlan 99 set ports "$cpu_tag" >/dev/null 2>&1
    	swconfig dev switch0 set apply >/dev/null 2>&1
    ```
  - **Impacto:** Protege VLAN 99 pré-existente e respeita porta CPU real (`0t` vs `6t`).

### `run_autowan_cycle()` (`root/usr/sbin/ark-autowan-daemon:L222-L401`) — Nota: D
- **O que faz e papel arquitetural:** Executa um ciclo completo de detecção de link UP/DOWN em portas DSA ou `swconfig`, sondando DHCP upstream em novos cabos, promovendo para WAN/WAN2+, revertendo em desconexão e sincronizando `mwan3` e LEDs.
- **Contrato / forma correta de chamar:** `run_autowan_cycle` — chamado a cada 1 segundo pelo loop principal (`L406`). Lê/escreve `STATE_FILE` e `DYNAMIC_WANS_FILE`.
- **Chamadores reais e ordem:** Loop `while true` (`L406`).
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-108` (`swconfig` hardcode):** `L326-L327` e `L336-L338` hardcodam portas LAN `1 2 3 4` e WAN `5` (quebra em roteadores onde WAN é porta `0` ou `4`).
  2. **Achado `L3-P1-108` (Tempestade de forks/tmpfiles em idle + corridas + respawn infinito):**
     - `L319-L320` e `L397-L398` executam `sed -i "/^$port_dev=/d" "$STATE_FILE"` + `echo "$port_dev=$oper" >> "$STATE_FILE"` **a cada 1 segundo para TODAS as portas mesmo sem mudança de estado** — criando/renomeando **~432.000 arquivos temporários/dia** em `/var/run` e somando **25–35 forks/segundo** (~2,5 milhões de forks/dia) em idle!
     - `L238` roda `ark_port_discover_all | tr` a cada 1 segundo (embora `port_topology.sh` tenha include guard, `ark_port_discover_all` refaz varredura de sysfs/UCI/board.json todo segundo!).
     - `L309,L312,L388,L391` lançam subshells `&` sem lock (`LOCK_FILE` em `L8` é código morto).
     - `L226` faz `exit 0` quando `network.autowan.enabled != 1`, porém `/etc/init.d/ark-autowan:L16` usa `procd_set_param respawn 3600 5 0` -> **respawn infinito a cada 5s + spam no syslog** caso UCI mude sem reload/stop!
     - `L251,L304,L314,L319` interpolam `$port_dev` sem escape em regex (`grep`/`sed`), onde `.` casa qualquer caractere.
  3. **Contrato com `equipe-dashboard-control` verificado:** `autowan-wan-to-lan promote|revert`, `autowan-can-convert <port>`, `wan-save iface=... device=... mode=wan|lan proto=dhcp`, `update-wan-led` e `mwan <pol>` conferidos contra `root/usr/lib/ark/modules/network.sh` (`L524,L1321,L1743,L1756`) e `system.sh:L2215` — **assinaturas corretas**.
- **Confronto com upstream:** `procd/service/instance.c:L913,L1410,L2119` (`respawn 3600 5 0`); `shellcheck -s sh` (`SC2034` em `L8`, `SC2155` em 15+ linhas).
- **Sugestão (se Nota < S):** Só atualizar `$STATE_FILE` quando `[ "$oper" != "$prev_oper" ]`, usar `read -r oper < "/sys/class/net/$port_dev/operstate"` (0 forks), cachear `dsa_ports` fora do loop, serializar com `flock` em `$LOCK_FILE`, e usar `ark_board_switch_wan_port` no braço `swconfig`:
  - **Antes (`L250-L251`, `L318-L320`):**
    ```sh
    			local oper="$(cat "/sys/class/net/$port_dev/operstate" 2>/dev/null || echo down)"
    			local prev_oper="$(grep "^$port_dev=" "$STATE_FILE" 2>/dev/null | cut -d= -f2)"
    			...
    			sed -i "/^$port_dev=/d" "$STATE_FILE" 2>/dev/null || true
    			echo "$port_dev=$oper" >> "$STATE_FILE"
    ```
  - **Depois:**
    ```sh
    			local oper="down" prev_oper=""
    			read -r oper < "/sys/class/net/$port_dev/operstate" 2>/dev/null || oper="down"
    			prev_oper="$(awk -F= -v k="$port_dev" '$1==k {v=$2} END{print v}' "$STATE_FILE" 2>/dev/null)"
    			...
    			if [ "$oper" != "$prev_oper" ]; then
    				awk -F= -v k="$port_dev" '$1!=k' "$STATE_FILE" > "${STATE_FILE}.tmp.$$" 2>/dev/null
    				printf '%s=%s\n' "$port_dev" "$oper" >> "${STATE_FILE}.tmp.$$"
    				mv -f "${STATE_FILE}.tmp.$$" "$STATE_FILE" 2>/dev/null || true
    			fi
    ```
  - **Impacto:** Reduz em >85% o consumo de CPU/forks em idle, elimina 432k arquivos temporários/dia e evita corrupção por regex `.`.

### Bloco Boot & Loop Principal (`root/usr/sbin/ark-autowan-daemon:L1-L18, L403-L408`) — Nota: B
- **O que faz e papel arquitetural:** Valida habilitação UCI no arranque, cria arquivos de estado em `/var/run`, prepara quarentena `swconfig` e entra no loop `while true` (1s).
- **Contrato / forma correta de chamar:** Iniciado pelo `procd` em `/etc/init.d/ark-autowan:L15` (`PROG=/usr/sbin/ark-autowan-daemon`).
- **Chamadores reais e ordem:** `root/etc/init.d/ark-autowan:L15`.
- **Auditoria de engenharia:** **Achado `L3-P1-108` e `L3-P2-105`:** Declara `LOCK_FILE` (`L8`) sem nunca usá-lo (`SC2034`), não define `trap` de `TERM`/`INT` para limpar/restaurar porta em sondagem, não usa `set -u`, e em `L10-L13` faz `logger` + `exit 0` causando loop infinito de respawn a cada 5s sob `procd_set_param respawn 3600 5 0`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L913,L1410,L2119`).
- **Sugestão (se Nota < S):** Instalar `trap` de restauração de porta e ajustar retry finito no `procd`:
  - **Antes (`L1-L17`, `/etc/init.d/ark-autowan:L16`):** Sem `trap` `TERM INT`, `LOCK_FILE` sem uso e `procd_set_param respawn 3600 5 0`.
  - **Depois:**
    ```sh
    _ark_autowan_cleanup() {
    	[ -n "${_ARK_PROBED_LAN_DEV:-}" ] && { ip link set "$_ARK_PROBED_LAN_DEV" master br-lan 2>/dev/null || brctl addif br-lan "$_ARK_PROBED_LAN_DEV" 2>/dev/null || true; }
    	exit 0
    }
    trap '_ark_autowan_cleanup' TERM INT HUP
    ```
    e `procd_set_param respawn 3600 5 5` em `/etc/init.d/ark-autowan:L16`.
  - **Impacto:** Elimina respawn infinito e protege portas LAN em `stop`.

---

## 7. `root/usr/sbin/ark-probe-disconnect`

**Funções encontradas: 3 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-probe-disconnect | wc -l` -> `3`) | Funções auditadas: 3/3 (+ bloco dispatch `L5-L9, L209-L213`)**

### `get_wan_dev()` (`root/usr/sbin/ark-probe-disconnect:L11-L18`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o dispositivo L3/físico de uma interface WAN (`wan`/`wan2`) via `ubus` com fallback UCI.
- **Contrato / forma correta de chamar:** `dev="$(get_wan_dev <iface>)"` -> imprime nome do dispositivo no stdout.
- **Chamadores reais e ordem:** `run_client()` (`L94,L95`).
- **Auditoria de engenharia:** **Achado `L3-P2-104`:** Chama `ubus call network.interface.${iface} status` **duas vezes** quando `@.l3_device` está vazio (`L14` e `L15`) em vez de guardar o JSON em variável; e em `L16` não tenta `network.${iface}.ifname` (OpenWrt 19.07).
- **Confronto com upstream:** `ubus call network.interface.<name> status` (OpenWrt `netifd`).
- **Sugestão (se Nota < S):** Cachear saída de `ubus` e adicionar fallback `ifname`:
  - **Antes (`L13-L16`):**
    ```sh
    	local dev
    	dev="$(ubus call "network.interface.${iface}" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null)"
    	[ -n "$dev" ] || dev="$(ubus call "network.interface.${iface}" status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null)"
    	[ -n "$dev" ] || dev="$(uci -q get "network.${iface}.device" || true)"
    ```
  - **Depois:**
    ```sh
    	local st dev
    	st="$(ubus call "network.interface.${iface}" status 2>/dev/null || true)"
    	dev="$(printf '%s' "$st" | jsonfilter -e '@.l3_device' -e '@.device' 2>/dev/null | head -n 1)"
    	[ -n "$dev" ] || dev="$(uci -q get "network.${iface}.device" || uci -q get "network.${iface}.ifname" || true)"
    ```
  - **Impacto:** Metade dos RPCs `ubus` e paridade com OpenWrt 19.07.

### `run_server()` (`root/usr/sbin/ark-probe-disconnect:L20-L79`) — Nota: B
- **O que faz e papel arquitetural:** Sobe receptor UDP em Python 3 na VPS (`0.0.0.0:<listen_port>`) para ecoar `ACK|<seq>|<wan>|<now>` e medir gaps inter-pacotes em milissegundos.
- **Contrato / forma correta de chamar:** `ark-probe-disconnect server [PORTA]` (`$2` sobrescreve `$PORT` default `9999`). Exit code `2` para porta inválida.
- **Chamadores reais e ordem:** CLI `server` (`L210`), uso manual em VPS de diagnóstico.
- **Auditoria de engenharia:** **Achado `L3-P2-104`:**
  1. Sem validação de assinatura do pacote (`parts[0] == "ARK_PROBE"`) nem limite de tamanho de `seq`/`wan` antes de responder `sock.sendto(...)` (`L70`): exposto em `0.0.0.0:9999` numa VPS pública, responde a qualquer datagrama UDP aleatório (vetor menor de reflexão UDP).
  2. Usa `time.time()` em vez de `time.monotonic()` (`L42,L50`) e inicializa `last_pkt_time` antes de receber o 1º pacote (o pacote #1 sempre exibe falso `QUEDA RESIDUAL` igual ao tempo ocioso de espera!).
  3. Variável morta `last_seen = {}` (`L41`); se `python3` não estiver instalado (`L77`), sai com exit code **`0`** em vez de `1`; falta `exec` em `L36`.
- **Confronto com upstream:** Python 3 `time.monotonic()`.
- **Sugestão (se Nota < S):** Usar `exec python3`, validar `parts[0] == "ARK_PROBE"`, usar `time.monotonic()` inicializando `last_pkt_time = None`, e retornar `exit 1` se faltar `python3`:
  - **Antes (`L36,L42,L52-L58,L70,L77`):** `python3 -c '...'`, `last_pkt_time = time.time()`, sem checar `parts[0]`, `echo ...` com exit 0.
  - **Depois:**
    ```python
    if len(parts) < 4 or parts[0] != "ARK_PROBE":
        continue
    now = time.monotonic()
    gap_ms = 0.0 if last_pkt_time is None else (now - last_pkt_time) * 1000.0
    last_pkt_time = now
    ```
    e `exit 1` no ramo `else` (`L77`).
  - **Impacto:** Elimina falso alarme no 1º pacote, endurece VPS contra reflexão UDP e corrige exit code.

### `run_client()` (`root/usr/sbin/ark-probe-disconnect:L81-L207`) — Nota: D
- **O que faz e papel arquitetural:** Envia sondas UDP simultâneas de alta frequência (`5..10000 ms`) vinculadas a WAN1 e WAN2 via `SO_BINDTODEVICE` e mede o pior vácuo entre ACKs para testar resiliência Dual-WAN.
- **Contrato / forma correta de chamar:** `ark-probe-disconnect client <IP_OU_HOST_VPS> [PORTA] [INTERVALO_MS]`. Exit `1`/`2` em erro de argumento.
- **Chamadores reais e ordem:** CLI `client` (`L211`) e **RPC `rpc-disconnect-test`** em `root/usr/lib/ark/modules/speedify.sh:L1055-L1058`:
  ```sh
  /usr/sbin/ark-probe-disconnect client "${2:-}" "${3:-9999}" "${4:-10}" &
  _probe_pid=$!
  ( sleep 15; kill "$_probe_pid" 2>/dev/null || true ) >/dev/null 2>&1 &
  wait "$_probe_pid" 2>/dev/null || true
  ```
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-109` (Bug P0 — Processo `python3` órfão em flood UDP infinito 200 pps!):** Em `L113`, `python3 -c '...'` é executado **sem `exec`**! Quando `speedify.sh:L1057` executa `kill "$_probe_pid"` após 15 segundos, o `SIGTERM` mata **apenas o `/bin/sh` pai**; o processo filho `python3` (PID diferente!) sobrevive órfão sob PID 1 (`procd`), permanece em `while True:` **para sempre** enviando **200 pacotes UDP/segundo** (100 pps em WAN1 + 100 pps em WAN2 com `INTERVAL_MS=10`) até `killall python3` ou reboot!
  2. **Achado `L3-P1-109` (Violação de `AL-ARK-018` + falha silenciosa de `SO_BINDTODEVICE` + `time.time()`):**
     - `L87` aceita hostnames DNS (`^[A-Za-z0-9.:-]+$`), mas `L149,L155` passa `target` (`str`) direto para `sendto((target, port))`. No OpenWrt **`python3-light` sem `encodings.idna`** (`AL-ARK-018`), `sendto` com hostname `str` lança `LookupError: unknown encoding: idna` — silenciosamente engolido por `except Exception: pass` (`L151,L157`), causando **0 pacotes enviados** sem erro! Mesmo com IP/IDNA presente, chamar `sendto` com hostname dispara até **200 lookups `getaddrinfo()`/segundo**!
     - `L124,L130`: `setsockopt(socket.SOL_SOCKET, 25, w1_dev.encode())` hardcoda `25` (confirmado igual a `SO_BINDTODEVICE` em `include/uapi/asm-generic/socket.h:L42` e `arch/mips/include/uapi/asm/socket.h:L61`, mas `getattr(socket, "SO_BINDTODEVICE", 25)` é mais portátil); **pior**, `except Exception: pass` oculta falha de bind (`ENODEV`/`EPERM`), fazendo ambos os sockets saírem pela mesma WAN padrão e exibindo um **falso "PERFEITO! Zero congelamento"**!
     - `L139,L145,L161,L165,L189` usam wall-clock `time.time()` em vez de `time.monotonic()`, e `L205` sai `0` quando `python3` não existe.
- **Confronto com upstream:**
  - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/asm-generic/socket.h?h=v6.12` (`L42`: `#define SO_BINDTODEVICE 25`).
  - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/arch/mips/include/uapi/asm/socket.h?h=v6.12` (`L61`: `#define SO_BINDTODEVICE 25`).
  - Guardrail `AL-ARK-018` (`python3-light` sem `encodings.idna` exige `host.encode("ascii")` em `socket.getaddrinfo()`).
- **Sugestão (se Nota < S):** Usar `exec python3`, instalar handler `SIGTERM` para emitir relatório e sair limpo, pré-resolver `target.encode("ascii")` via `getaddrinfo()` (`AL-ARK-018`), falhar/avisar se `SO_BINDTODEVICE` falhar, e usar `time.monotonic()`:
  - **Antes (`L113-L133,L149-L158`):**
    ```sh
    		python3 -c '
    import socket, time, sys, select
    ...
    s1.setsockopt(socket.SOL_SOCKET, 25, w1_dev.encode())
    ...
    s1.sendto((msg + w1_dev).encode("utf-8"), (target, port))
    ```
  - **Depois:**
    ```sh
    		exec python3 -c '
    import signal, socket, time, sys, select
    signal.signal(signal.SIGTERM, lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))
    ...
    so_bind = getattr(socket, "SO_BINDTODEVICE", 25)
    target_ip = socket.getaddrinfo(target.encode("ascii"), port, socket.AF_INET, socket.SOCK_DGRAM)[0][4][0]
    s1 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s1.setsockopt(socket.SOL_SOCKET, so_bind, w1_dev.encode("ascii"))
    s2 = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s2.setsockopt(socket.SOL_SOCKET, so_bind, w2_dev.encode("ascii"))
    ...
    s1.sendto((msg + w1_dev).encode("utf-8"), (target_ip, port))
    ```
    e `exit 1` no ramo `else` (`L205`).
  - **Impacto:** Elimina vazamento P0 de flood UDP infinito 200 pps, corrige `AL-ARK-018` para hostnames no `python3-light` e impede falso resultado Dual-WAN sem bind real.

### Bloco Dispatch CLI (`root/usr/sbin/ark-probe-disconnect:L5-L9, L209-L213`) — Nota: S
- **O que faz e papel arquitetural:** Ativa `set -u`, define defaults posicionais (`TARGET`, `PORT`, `INTERVAL_MS`) e despacha `server`/`client`.
- **Contrato / forma correta de chamar:** `$0 {client|server} [args...]`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/speedify.sh:L1055` e CLI direta.
- **Auditoria de engenharia:** Em `server 8888`, `run_server "$@"` recebe `$2=8888` corretamente em `local listen_port="${2:-$PORT}"` (`L21`). `shellcheck -s sh` sem erros.
- **Confronto com upstream:** POSIX `case`.
- **Sugestão (se Nota < S):** N/A.

---

## 8. `root/usr/sbin/ark-port-ledd`

**Funções encontradas: 3 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-port-ledd | wc -l` -> `3`) | Funções auditadas: 3/3 (+ bloco PID/trap/loop principal `L26-L49, L111-L176`)**

### `_get_led_sys()` (`root/usr/sbin/ark-port-ledd:L10-L16`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o diretório base de LEDs sysfs respeitando `ARK_ROOT`.
- **Contrato / forma correta de chamar:** `LED_BASE="$(_get_led_sys)"`.
- **Chamadores reais e ordem:** Top-level (`L26`).
- **Auditoria de engenharia:** Usa `${ARK_ROOT}` sem `:-` (funciona porque `set -u` não está ativo, mas `${ARK_ROOT:-}` é mais seguro).
- **Confronto com upstream:** POSIX parameter expansion.
- **Sugestão (se Nota < S):** Usar `${ARK_ROOT:-}` em `L11`.
  - **Antes (`L11`):** `if [ -n "${ARK_ROOT}" ] && [ -d "${ARK_ROOT}/sys/class/leds" ]; then`
  - **Depois:** `if [ -n "${ARK_ROOT:-}" ] && [ -d "${ARK_ROOT}/sys/class/leds" ]; then`
  - **Impacto:** Segurança caso `set -u` seja adotado.

### `_get_net_sys()` (`root/usr/sbin/ark-port-ledd:L18-L24`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o diretório base de interfaces sysfs (`/sys/class/net`) respeitando `ARK_ROOT`.
- **Contrato / forma correta de chamar:** `net_base="$(_get_net_sys)"`.
- **Chamadores reais e ordem:** `get_link_state()` (`L53`, chamado **3 vezes por segundo**!).
- **Auditoria de engenharia:** Mesmo ponto de `${ARK_ROOT:-}`; além disso, o valor nunca muda em runtime, mas é recomputado em subshell 3x/s dentro de `get_link_state()`.
- **Confronto com upstream:** POSIX shell.
- **Sugestão (se Nota < S):** Usar `${ARK_ROOT:-}` e cachear `NET_BASE` uma única vez fora do loop:
  - **Antes (`L19,L53`):** `if [ -n "${ARK_ROOT}" ] ...` e `local net_base="$(_get_net_sys)"` dentro de `get_link_state()`.
  - **Depois:** `if [ -n "${ARK_ROOT:-}" ] ...` e `NET_BASE="$(_get_net_sys)"` uma vez junto a `LED_BASE` (`L26`).
  - **Impacto:** Economiza 259.200 subshells/dia e protege contra `set -u`.

### `get_link_state()` (`root/usr/sbin/ark-port-ledd:L51-L109`) — Nota: C
- **O que faz e papel arquitetural:** Consulta estado de link físico (`up`/`down`) das portas `wan`, `lan1` e `lan2` para controlar LEDs RJ45 no controlador AW21018 (dual-stack `swconfig` QSDK e DSA/sysfs moderno).
- **Contrato / forma correta de chamar:** `get_link_state {wan|lan1|lan2}` -> imprime `up` ou `down` no stdout, exit `0`.
- **Chamadores reais e ordem:** Loop principal (`L134,L147,L160`, a cada 1s).
- **Auditoria de engenharia:** **Achado `L3-P1-110` (Falso `up` permanente no LED WAN em DSA + excesso de forks):**
  1. Em `L78-L85` (DSA moderno): `for d in wan eth1 pppoe-wan eth0; do if [ -e "$net_base/$d/carrier" ]; then if [ "$(cat ...)" = "1" ]; then printf 'up'; return 0; fi; fi; done`. Quando a porta física `wan` existe e está **desconectada** (`carrier=0` ou `IFF_UP=0` -> `cat` falha com `-EINVAL` de `carrier_show`), o loop **não para** em `wan`: continua até **`eth0`** (o conduit CPU do switch DSA, que está **sempre `carrier=1`**!) e reporta **`up` permanentemente mesmo com o cabo WAN arrancado**! O mesmo risco ocorre em `lan1` (`lan1` -> `eth0.1`) e `lan2` (`lan2` -> `eth0.2`).
  2. Em `L56-L74`: se `swconfig` existir mas retornar `down` (ou em imagem híbrida com pacote `swconfig` instalado em placa DSA), cai para o braço DSA (comportamento intencional para dual-stack, mas executa 3 forks `swconfig` inúteis por segundo em placas DSA se `swconfig` estiver instalado).
  3. Usa `$(cat "$net_base/$d/carrier")` (fork externo) em vez de `read -r val < ...` (builtin 0 forks) e `SC2155` em `L53`.
- **Confronto com upstream:** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/core/net-sysfs.c?h=v6.12` (`L201-L220`, `carrier_show`).
- **Sugestão (se Nota < S):** Ao encontrar a primeira interface física existente na lista de prioridade (`[ -d "$net_base/$d" ]`), usar exclusivamente o estado dela (sem cair para o conduit CPU `eth0`) e ler `carrier` com `read -r` (0 forks):
  - **Antes (`L78-L86`):**
    ```sh
    		wan)
    			for d in wan eth1 pppoe-wan eth0; do
    				if [ -e "$net_base/$d/carrier" ]; then
    					if [ "$(cat "$net_base/$d/carrier" 2>/dev/null)" = "1" ]; then
    						printf 'up'; return 0
    					fi
    				fi
    			done
    			;;
    ```
  - **Depois:**
    ```sh
    		wan)
    			for d in wan eth1 pppoe-wan; do
    				if [ -d "$net_base/$d" ]; then
    					local _c="0"
    					read -r _c < "$net_base/$d/carrier" 2>/dev/null || _c="0"
    					[ "$_c" = "1" ] && printf 'up' || printf 'down'
    					return 0
    				fi
    			done
    			;;
    ```
  - **Impacto:** Corrige bug de LED WAN sempre aceso em placas DSA com `eth0` CPU conduit e elimina forks de `cat` a 1 Hz.

### Bloco PID, Trap e Loop Principal (`root/usr/sbin/ark-port-ledd:L26-L49, L111-L176`) — Nota: B
- **O que faz e papel arquitetural:** Verifica presença de `aw21018_led` (senão sai `0`), substitui instância prévia via `PIDFILE`, respeita Modo Noturno (`system.led_status.enabled=0`) e só escreve no barramento I2C AW21018 quando há transição de estado (zero I2C flood).
- **Contrato / forma correta de chamar:** Iniciado pelo `procd` em `/etc/init.d/ark-port-ledd:L12` (guardado por `[ -d /sys/class/leds/aw21018_led ]`). Suporta `ARK_TEST_SINGLE_PASS=1`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-port-ledd:L12`, `root/usr/lib/ark/led.sh:L179`, `root/usr/lib/ark/modules/system_hardware_leds.sh:L528`.
- **Auditoria de engenharia:** **Achado `L3-P1-110`:** A proteção contra I2C flood (`prev_w_link`, `prev_l1_link`, `prev_l2_link`, `prev_enabled`) é muito bem feita, e `L35-L38` valida corretamente `/proc/$oldpid/cmdline` antes do `kill`. Contudo, o loop de 1s executa `uci -q get system.led_status.enabled` + 3 subshells `$(get_link_state ...)` = **10–15 forks por segundo (~1 milhão de forks/dia)** em idle! Como `/etc/init.d/ark-port-ledd:L29` já tem `procd_add_reload_trigger "system"`, basta ler UCI a cada 5–10 iterações (ou via sinal `HUP`) e chamar `get_link_state` escrevendo em variável global sem subshell `$()`.
- **Confronto com upstream:** `procd_add_reload_trigger` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`, `L454`).
- **Sugestão (se Nota < S):** Evitar subshell `$(get_link_state ...)` (atribuindo resultado em variável `LINK_RES`) e consultar UCI a cada 5s (ou por mtime de `/etc/config/system`):
  - **Antes (`L113,L134`):**
    ```sh
    	enabled="$(uci -q get system.led_status.enabled || echo 1)"
    	...
    	w_link="$(get_link_state wan)"
    ```
  - **Depois:**
    ```sh
    	# dentro do loop, checar UCI a cada 5 ciclos (ou se /etc/config/system mudou)
    	# e atribuir LINK_RES diretamente dentro de get_link_state sem subshell $()
    ```
  - **Impacto:** Reduz ~80% dos forks/s em idle (de ~12 forks/s para 0–1 fork/s em DSA).

---

## 9. `root/usr/sbin/ark-rainbowd`

**Funções encontradas: 2 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-rainbowd | wc -l` -> `2`) | Funções auditadas: 2/2 (+ bloco ucode dispatch, detecção e loop `L6-L174, L195-L241`)**

### `_get_led_sys()` (`root/usr/sbin/ark-rainbowd:L17-L23`) — Nota: A
- **O que faz e papel arquitetural:** Resolve diretório base de LEDs sysfs respeitando `ARK_ROOT`.
- **Contrato / forma correta de chamar:** `LED_BASE="$(_get_led_sys)"`.
- **Chamadores reais e ordem:** Top-level (`L25`).
- **Auditoria de engenharia:** Igual a `ark-port-ledd:L10-L16`; usar `${ARK_ROOT:-}` por consistência defensiva.
- **Confronto com upstream:** POSIX shell.
- **Sugestão (se Nota < S):** Trocar `${ARK_ROOT}` por `${ARK_ROOT:-}` em `L18`:
  - **Antes (`L18`):** `if [ -n "${ARK_ROOT}" ] && [ -d "${ARK_ROOT}/sys/class/leds" ]; then`
  - **Depois:** `if [ -n "${ARK_ROOT:-}" ] && [ -d "${ARK_ROOT}/sys/class/leds" ]; then`
  - **Impacto:** Robustez caso `set -u` seja ativado.

### `_sleep_step()` (`root/usr/sbin/ark-rainbowd:L176-L193`) — Nota: C
- **O que faz e papel arquitetural:** Aguarda 20/40/70 ms entre passos da LUT rainbow no backend fallback POSIX tentando `usleep`, `lua`+`nixio.nanosleep` ou `sleep 1`.
- **Contrato / forma correta de chamar:** `_sleep_step {fast|normal|slow}` — no-op se `ARK_TEST_SINGLE_PASS` estiver definida.
- **Chamadores reais e ordem:** Loop interno de 120 passos (`L235`, chamado 14–50 vezes por segundo!).
- **Auditoria de engenharia:** **Achado `L3-P1-107` (Custo severo de CPU e `CONFIG_BUSYBOX_DEFAULT_USLEEP=n` + `AL-ARK-026`):**
  1. No OpenWrt padrão (`openwrt-24.10/package/utils/busybox/Config-defaults.in:L902-L904`), **`CONFIG_BUSYBOX_DEFAULT_USLEEP` é `n` (desabilitado)!**
  2. Portanto, em roteadores legados sem `ucode` (OpenWrt 19.07–22.03), `command -v usleep` falha a cada passo e cai em `lua -e "local n=require('nixio'); n.nanosleep(0, ${ms}000000)"` — **dando fork em um interpretador `lua` completo + carga dinâmica de `nixio.so` de 14 a 50 VEZES POR SEGUNDO** (alto consumo de CPU em MIPS/ARM single-core, contradizendo o comentário `"zero CPU overhead"` em `L4`!).
  3. Pior: se `lua` existir sem `nixio` (exatamente o cenário de `AL-ARK-026`!), cada iteração ainda faz fork de `lua` (falha!) e cai em `sleep 1`, travando a animação em 1 FPS (ciclo de 2 minutos) enquanto queima CPU com 1 fork `lua` falho por segundo.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L902-L904`: `BUSYBOX_DEFAULT_USLEEP default n`); guardrail `AL-ARK-026`.
- **Sugestão (se Nota < S):** Detectar o método de sleep **uma única vez fora do loop** (testando `usleep`, `sleep 0.04` se GNU/BusyBox `FEATURE_FLOAT_SLEEP`, ou `lua` com `pcall(require,"nixio")`) e, se apenas `lua`+`nixio` estiver disponível, rodar o loop inteiro dentro de um único processo `lua` persistente (0 forks!) em vez de forkar `lua` 50x/s:
  - **Antes (`L186-L192`):**
    ```sh
    	if command -v usleep >/dev/null 2>&1; then
    		usleep $((ms * 1000)) 2>/dev/null || sleep 1
    	elif command -v lua >/dev/null 2>&1; then
    		lua -e "local n=require('nixio'); n.nanosleep(0, ${ms}000000)" 2>/dev/null || sleep 1
    	else
    		sleep 1
    	fi
    ```
  - **Depois:**
    ```sh
    # Fora do loop (1x no startup):
    _SLEEP_BACKEND="sleep1"
    if command -v usleep >/dev/null 2>&1; then
    	_SLEEP_BACKEND="usleep"
    elif command -v lua >/dev/null 2>&1 && lua -e 'assert(pcall(require,"nixio"))' >/dev/null 2>&1; then
    	_SLEEP_BACKEND="lua"
    fi
    ```
    (E no caso `_SLEEP_BACKEND="lua"`, delegar o loop completo para 1 único processo `lua` persistente.)
  - **Impacto:** Elimina até 50 forks/s de `lua` em roteadores OpenWrt 19.07–22.03 e evita falhas repetidas quando `nixio` está ausente.

### Bloco Despacho `ucode`, Detecção de Hardware e Loop Principal (`root/usr/sbin/ark-rainbowd:L6-L174, L195-L241`) — Nota: D
- **O que faz e papel arquitetural:** Tenta delegar para `ark-rainbowd.uc`; no fallback POSIX, detecta AW21018 / `multi_intensity`, configura `trigger=default-on` e `brightness=255`, lê UCI e percorre a LUT de 120 passos.
- **Contrato / forma correta de chamar:** `/bin/sh /usr/sbin/ark-rainbowd` (via `/etc/init.d/ark-rainbowd:L15`). Respeita `ARK_ROOT`, `ARK_TEST_FORCE_SH`, `ARK_TEST_SINGLE_PASS`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-rainbowd:L15`, `root/usr/lib/ark/led.sh:L226,L229,L730`, `root/usr/lib/ark/modules/system_hardware_leds.sh:L97`.
- **Auditoria de engenharia:**
  1. **Achado `L3-P0-105` (Bug P0 — Clobber de Modo Noturno/LED antes de checar UCI):** Em `L196-L199`, escreve `default-on` em `trigger` e `255` em `brightness` **ANTES** do `while true` checar `local_enabled = "0"` ou `local_effect != "rainbow"` (`L202-L206`)! Combinado com `/etc/init.d/ark-rainbowd:L16` (`procd_set_param respawn 3600 5 0`), religa o LED em brilho máximo a cada 5s infinitamente!
  2. **Achado `L3-P1-107` (Despacho `ucode` sem teste de módulos + ordem de precedência `ARK_ROOT` + loop sem hardware + `max_brightness`/`multi_index`):**
     - `L7-L12` executa `exec ucode /usr/lib/ark/ark-rainbowd.uc` **sem testar `require("fs"), require("uloop"), require("uci")`** (diferente de `ark-netwatchd:L47`!). Se `ucode` existir sem `ucode-mod-uloop` ou `ucode-mod-uci`, falha no `exec` e entra em crash-loop infinito de 5s no `procd` sem nunca usar o fallback POSIX!
     - `L8` checa `/usr/lib/ark/ark-rainbowd.uc` **antes** de `${ARK_ROOT}/usr/lib/ark/ark-rainbowd.uc` (`L10`), quebrando isolamento de sandbox quando o host já possui `/usr/lib/ark/ark-rainbowd.uc`.
     - Sem hardware (`[ -z "$TARGET_AW" ] && [ -z "$TARGET_RGB_MULTI" ]`), roda `while true` + 3x `uci` + 120x `_sleep_step` indefinidamente!
     - `L44-L48` só suporta 3 de 6 ordens `multi_index` e `L198` ignora `max_brightness`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L913,L1410,L2119`); `Documentation/ABI/testing/sysfs-class-led-multicolor` (`v6.12`).
- **Sugestão (se Nota < S):** Validar módulos `ucode` antes do `exec`, priorizar `ARK_ROOT`, abortar sem hardware e mover `L196-L199` para **depois** da checagem UCI:
  - **Antes (`L7-L13`, `L196-L206`):**
    ```sh
    if [ -z "${ARK_TEST_FORCE_SH:-}" ] && command -v ucode >/dev/null 2>&1; then
    	if [ -f "/usr/lib/ark/ark-rainbowd.uc" ]; then
    		exec ucode /usr/lib/ark/ark-rainbowd.uc "$@"
    ...
    if [ -n "$TARGET_RGB_MULTI" ]; then
    	echo default-on > "$LED_BASE/$TARGET_RGB_MULTI/trigger" 2>/dev/null || true
    	echo 255 > "$LED_BASE/$TARGET_RGB_MULTI/brightness" 2>/dev/null || true
    fi
    while true; do
    	local_enabled="$(uci -q get system.led_status.enabled || echo 1)"
    	local_effect="$(uci -q get system.led_status.effect || echo rainbow)"
    	if [ "$local_enabled" = "0" ] || [ "$local_effect" != "rainbow" ]; then
    		break
    	fi
    ```
  - **Depois:**
    ```sh
    if [ -z "${ARK_TEST_FORCE_SH:-}" ] && command -v ucode >/dev/null 2>&1; then
    	_uc_script=""
    	if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/usr/lib/ark/ark-rainbowd.uc" ]; then
    		_uc_script="${ARK_ROOT}/usr/lib/ark/ark-rainbowd.uc"
    	elif [ -f "/usr/lib/ark/ark-rainbowd.uc" ]; then
    		_uc_script="/usr/lib/ark/ark-rainbowd.uc"
    	fi
    	if [ -n "$_uc_script" ] && ucode -e 'require("fs"); require("uloop"); require("uci");' >/dev/null 2>&1; then
    		exec ucode "$_uc_script" "$@"
    	fi
    fi
    ...
    [ -n "$TARGET_AW" ] || [ -n "$TARGET_RGB_MULTI" ] || exit 0
    _hw_init_done=0
    while true; do
    	local_enabled="$(uci -q get system.led_status.enabled || echo 1)"
    	local_effect="$(uci -q get system.led_status.effect || echo rainbow)"
    	if [ "$local_enabled" = "0" ] || [ "$local_effect" != "rainbow" ]; then
    		break
    	fi
    	if [ "$_hw_init_done" = "0" ] && [ -n "$TARGET_RGB_MULTI" ]; then
    		_max_br="$(cat "$LED_BASE/$TARGET_RGB_MULTI/max_brightness" 2>/dev/null || echo 255)"
    		echo default-on > "$LED_BASE/$TARGET_RGB_MULTI/trigger" 2>/dev/null || true
    		echo "${_max_br:-255}" > "$LED_BASE/$TARGET_RGB_MULTI/brightness" 2>/dev/null || true
    		_hw_init_done=1
    	fi
    ```
  - **Impacto:** Corrige bug P0 de Modo Noturno, elimina crash-loop infinito quando falta módulo `ucode`, e evita busy-loop sem LED RGB.

---

## 10. `root/usr/sbin/equipe-traffic-history`

**Funções encontradas: 8 (`rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/equipe-traffic-history | wc -l` -> `8`) | Funções auditadas: 8/8 (+ bloco PID/trap/restore/loop `L3-L8, L173-L195, L212-L218`)**

### `read_counter()` (`root/usr/sbin/equipe-traffic-history:L10-L15`) — Nota: A
- **O que faz e papel arquitetural:** Lê `rx_bytes` ou `tx_bytes` de `/sys/class/net/<dev>/statistics/` usando `read -r` (0 forks).
- **Contrato / forma correta de chamar:** `read_counter <device> <rx|tx>` -> imprime inteiro ou `0`.
- **Chamadores reais e ordem:** `sample()` (`L126,L127`).
- **Auditoria de engenharia:** Excelente uso de `read -r` sem fork `cat`. **Achado `L3-P2-105`:** Não aplica prefixo `${ARK_ROOT:-}` em `/sys/class/net/$device/...` (inconsistente com `wan_interfaces()` em `L53` que suporta `ARK_ROOT`).
- **Confronto com upstream:** Linux sysfs `/sys/class/net/<dev>/statistics/{rx,tx}_bytes`.
- **Sugestão (se Nota < S):** Respeitar `${ARK_ROOT:-}` em `L13`:
  - **Antes (`L13`):** `[ -r "/sys/class/net/$device/statistics/${direction}_bytes" ] && read -r value < "/sys/class/net/$device/statistics/${direction}_bytes" 2>/dev/null || value=""`
  - **Depois:** `local p="${ARK_ROOT:-}/sys/class/net/$device/statistics/${direction}_bytes"; [ -r "$p" ] && read -r value < "$p" 2>/dev/null || value=""`
  - **Impacto:** Consistência em testes sandbox com `ARK_ROOT`.

### `_wan_interfaces_raw()` (`root/usr/sbin/equipe-traffic-history:L17-L39`) — Nota: B
- **O que faz e papel arquitetural:** Descobre todas as interfaces WAN ativas (`wan`, `wan2..`) e seus netdevs L3/físicos (ou porta de uplink em modo AP/Satélite via `ark_ap_uplink_dev`).
- **Contrato / forma correta de chamar:** `_wan_interfaces_raw` -> imprime linhas `<iface>,<dev>`. Requer `common.sh` (`L8`) para `ark_ap_uplink_dev` em modo AP.
- **Chamadores reais e ordem:** `wan_interfaces()` (`L64`).
- **Auditoria de engenharia:** **Achado `L3-P1-111` e `L3-P2-105`:**
  1. `L26` usa apenas `uci -q get "network.$w.device"`, **omitindo `network.$w.ifname`** (quebra fallback em OpenWrt 19.07 quando `ifstatus` ainda não populou `device`).
  2. Não verifica `network.$w.auto == '0'`: interfaces WAN desabilitadas (`auto='0'`) continuam sendo somadas se o `device` L2 existir em `/sys/class/net`.
  3. Hardcoda `/sys/class/net/$dev` sem `ARK_ROOT`.
- **Confronto com upstream:** OpenWrt 19.07 (`ifname`) vs 21.02+ (`device`); `ifstatus` -> `ubus call network.interface.<w> status`.
- **Sugestão (se Nota < S):** Checar `auto != 0`, adicionar fallback `ifname` e prefixo `${ARK_ROOT:-}`:
  - **Antes (`L21-L27`):**
    ```sh
    		proto="$(uci -q get "network.$w.proto")"
    		[ -n "$proto" ] && [ "$proto" != "none" ] && [ "$proto" != "dhcpv6" ] || continue
    		...
    		[ -n "$dev" ] && [ -d "/sys/class/net/$dev" ] || dev="$(uci -q get "network.$w.device")"
    ```
  - **Depois:**
    ```sh
    		[ "$(uci -q get "network.$w.auto" || echo 1)" != "0" ] || continue
    		proto="$(uci -q get "network.$w.proto")"
    		[ -n "$proto" ] && [ "$proto" != "none" ] && [ "$proto" != "dhcpv6" ] || continue
    		...
    		[ -n "$dev" ] && [ -d "${ARK_ROOT:-}/sys/class/net/$dev" ] || dev="$(uci -q get "network.$w.device" || uci -q get "network.$w.ifname")"
    ```
  - **Impacto:** Compatibilidade OpenWrt 19.07 e evita contabilizar WAN desabilitada.

### `wan_interfaces()` (`root/usr/sbin/equipe-traffic-history:L41-L68`) — Nota: A
- **O que faz e papel arquitetural:** Cacheia por 30 segundos em `/tmp/equipe-traffic-wan.cache` a saída de `_wan_interfaces_raw()`, invalidando automaticamente se `/etc/config/network` ficar mais novo ou algum netdev desaparecer.
- **Contrato / forma correta de chamar:** `wan_interfaces` -> imprime linhas `<iface>,<dev>`.
- **Chamadores reais e ordem:** `sample()` (`L123`).
- **Auditoria de engenharia:** Boa estratégia de cache atômico (`mv -f "$cache.$$.tmp" "$cache"`) reduzindo chamadas `uci`/`ifstatus` em 6x! Pequena observação: durante reconexão PPPoE onde `pppoe-wan` cai e o cache cai no fallback `eth1` (ou vice-versa), o cache leva até 30s para detectar o surgimento de `pppoe-wan` (aceitável por 30s).
- **Confronto com upstream:** `[ ! file1 -nt file2 ]` suportado pelo BusyBox `ash` `test` (`coreutils/test.c`).
- **Sugestão (se Nota < S):** Se o cache contiver um `dev` que não é `pppoe-*` mas `/sys/class/net/pppoe-<iface>` aparecer, invalidar o cache imediatamente (evita 30s de leitura do device errado pós-reconexão PPPoE):
  - **Antes (`L50-L57`):** Valida apenas se `dev` ainda existe.
  - **Depois:** Validar também `[ ! -d "/sys/class/net/pppoe-${line%%,*}" ] || [ "$dev" = "pppoe-${line%%,*}" ]`.
  - **Impacto:** Troca instantânea para `pppoe-wan` assim que PPPoE reconectar.

### `flush_to_persist()` (`root/usr/sbin/equipe-traffic-history:L70-L78`) — Nota: C
- **O que faz e papel arquitetural:** Persiste `/tmp/equipe-traffic-history.csv` e `/tmp/equipe-wan-daily.csv` na flash `/etc/` a cada 12h ou no shutdown, protegendo flash quase cheia (`<= 2048 KB`).
- **Contrato / forma correta de chamar:** `flush_to_persist` — usa globais `history`, `persist`, `wan_daily`, `wan_daily_persist`.
- **Chamadores reais e ordem:** `record_history_peak()` (`L104`), `_ark_hist_exit()` (`L189`).
- **Auditoria de engenharia:** **Achado `L3-P1-111` (Escrita não-atômica na flash + `df -k` sem `-P`):**
  1. `L76-L77` executam `cp "$history" "$persist"` e `cp "$wan_daily" "$wan_daily_persist"` diretamente sobre o destino em `/etc/` (`O_TRUNC` in-place). Queda de energia durante a cópia corrompe/trunca o histórico diário e de 24h na flash JFFS2/UBIFS!
  2. `L72` executa `df -k /overlay | awk 'NR==2 {print $4}'` sem `-P` (POSIX): em dispositivos com nome de filesystem longo (ex.: `/dev/ubi0_1` ou overlay longo), `df -k` pode quebrar a linha, fazendo `NR==2` ler coluna vazia e pular a guarda de 2048 KB!
- **Confronto com upstream:** POSIX `df -P -k` garante 1 linha por filesystem; escrita atômica via temp + `mv -f`.
- **Sugestão (se Nota < S):** Usar `df -Pk` e cópia atômica via `.tmp.$$` + `mv -f`:
  - **Antes (`L72-L77`):**
    ```sh
    	free_overlay_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
    	...
    	[ -s "$history" ] && cp "$history" "$persist" 2>/dev/null || true
    	[ -s "$wan_daily" ] && cp "$wan_daily" "$wan_daily_persist" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    	free_overlay_kb="$(df -Pk /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
    	...
    	[ -s "$history" ] && cp "$history" "${persist}.tmp.$$" 2>/dev/null && mv -f "${persist}.tmp.$$" "$persist" 2>/dev/null || rm -f "${persist}.tmp.$$" 2>/dev/null || true
    	[ -s "$wan_daily" ] && cp "$wan_daily" "${wan_daily_persist}.tmp.$$" 2>/dev/null && mv -f "${wan_daily_persist}.tmp.$$" "$wan_daily_persist" 2>/dev/null || rm -f "${wan_daily_persist}.tmp.$$" 2>/dev/null || true
    ```
  - **Impacto:** Garante integridade atômica dos CSVs na flash em quedas súbitas de energia.

### `record_history_peak()` (`root/usr/sbin/equipe-traffic-history:L80-L107`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza o pico de download/upload (bps) do minuto atual em `/tmp/equipe-traffic-history.csv`, rotaciona em 1440 linhas (24h) e persiste em flash a cada 12h.
- **Contrato / forma correta de chamar:** `record_history_peak <now_epoch> <down_bps> <up_bps>`.
- **Chamadores reais e ordem:** `sample()` (`L169`).
- **Auditoria de engenharia:** **Achado `L3-P1-111` e `L3-P2-105`:**
  1. Em `L96-L99`, quando atualiza o mesmo minuto, executa `sed '$d' "$history" > "$history.new" && mv "$history.new" "$history"` e **somente depois** faz `printf ... >> "$history"`. Entre o `mv` (`L97`) e o `>>` (`L99`), o LuCI (`src/modules/lifecycle.js:L281`, que lê `/tmp/equipe-traffic-history.csv` diretamente!) observa o arquivo **sem o minuto atual** (e um `SIGKILL` nesse instante perde a linha).
  2. Em `L102`, `lines="$(wc -l < "$history")"` é um **fork morto** — `lines` nunca é lido (`shellcheck SC2034`)!
  3. Usa arquivo fixo `"$history.new"` sem `$$`, e 6–9 forks por chamada (`tail`, 3x `cut`, `sed`, `mv`, `wc`).
- **Confronto com upstream:** `shellcheck -s sh` (`SC2034` em `L102`); leitor UI `src/modules/lifecycle.js:L281`.
- **Sugestão (se Nota < S):** Montar o arquivo completo no `.tmp.$$` antes de um único `mv -f` atômico e remover `lines="$(wc -l ...)"`:
  - **Antes (`L92-L106`):**
    ```sh
    	if [ "$last_minute" -eq "$minute" ] 2>/dev/null; then
    		...
    		sed '$d' "$history" > "$history.new" 2>/dev/null || : > "$history.new"
    		mv "$history.new" "$history"
    	fi
    	printf '%s,%s,%s\n' "$((minute * 60))" "$down" "$up" >> "$history"
    	if [ "$new_minute" = 1 ]; then
    		tail -n 1440 "$history" > "$history.new" && mv "$history.new" "$history"
    		lines="$(wc -l < "$history")"
    ```
  - **Depois:**
    ```sh
    	if [ "$last_minute" -eq "$minute" ] 2>/dev/null; then
    		new_minute=0
    		[ "$last_down" -gt "$down" ] 2>/dev/null && down="$last_down"
    		[ "$last_up" -gt "$up" ] 2>/dev/null && up="$last_up"
    		{
    			sed '$d' "$history" 2>/dev/null || true
    			printf '%s,%s,%s\n' "$((minute * 60))" "$down" "$up"
    		} > "${history}.tmp.$$" && mv -f "${history}.tmp.$$" "$history"
    	else
    		{
    			tail -n 1439 "$history" 2>/dev/null || true
    			printf '%s,%s,%s\n' "$((minute * 60))" "$down" "$up"
    		} > "${history}.tmp.$$" && mv -f "${history}.tmp.$$" "$history"
    	fi
    	if [ "$new_minute" = 1 ]; then
    		if [ $((minute % 720)) -eq 0 ] || [ ! -s "$persist" ]; then
    			flush_to_persist
    		fi
    	fi
    ```
  - **Impacto:** Atualização 100% atômica para leitores LuCI e remoção do fork morto `wc -l`.

### `sample()` (`root/usr/sbin/equipe-traffic-history:L109-L171`) — Nota: B
- **O que faz e papel arquitetural:** Coleta deltas RX/TX de todas as WANs a cada 5s, acumula consumo diário em `/tmp/equipe-wan-daily.csv` (retenção 60 linhas), salva estado anterior e chama `record_history_peak()`.
- **Contrato / forma correta de chamar:** `sample` — chamado no loop de 5s (`L215`).
- **Chamadores reais e ordem:** Loop principal (`L215`).
- **Auditoria de engenharia:**
  1. **Verificação aritmética 64-bit (`L146,L149-L150,L167-L168`):** Confirmado em `openwrt-24.10/package/utils/busybox/Config-defaults.in` que `BUSYBOX_DEFAULT_FEATURE_SH_MATH_64=y` (`L3174`) e `BUSYBOX_DEFAULT_FEATURE_TEST_64=y` (`L853`) são habilitados por padrão no OpenWrt (inclusive 32-bit MIPS/ARMv7), portanto `5000000000` e `312500000 * elapsed` **não** sofrem overflow 32-bit em OpenWrt padrão!
  2. **Achado `L3-P1-111` (Ponto cego de Hybrid Flow Offload + teto 2,5 Gbps/WAN + 20–25 forks/5s):**
     - Diferente de `ark-netwatchd.uc:L1151-L1160`, `sample()` lê apenas `l3_device` (`pppoe-wan`) sem compensar `/tmp/ark-hybrid-offload.nft` via interface física subjacente — em roteadores com PPPoE + Hybrid Flowtable ativo, o gráfico de tráfego e os totais diários (GB) ficam drasticamente subestimados!
     - O filtro anti-spike `max_bytes=$((312500000 * elapsed))` (`L146` = 2,5 Gbps/interface) e `5000000000` (`L167-L168` = 5 Gbps total) zera silenciosamente medições legítimas em roteadores 2.5GbE/10GbE ou Dual-WAN 2.5G acima desses limites.
  3. **Achado `L3-P2-105`:** `L160` escreve `$state` não-atomicamente (`> "$state"`); `L130,L139,L162` usam `grep "^$iface,$dev,"` sem `-F` (`.` em `eth1.10` é wildcard regex); e `L143` exige `cur_rx >= prev_rx && cur_tx >= prev_tx` juntos (wrap/reset em uma direção descarta ambas).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L853-L855, L3174-L3176`).
- **Sugestão (se Nota < S):** Usar escrita atômica em `$state`, elevar teto anti-spike para 10 Gbps (`1250000000 * elapsed` / `20000000000` bps), aplicar compensação `ark-hybrid-offload.nft` para `pppoe-*` e substituir `grep`/`cut` por `IFS=, read`:
  - **Antes (`L146-L168`):**
    ```sh
    					max_bytes=$((312500000 * elapsed))
    ...
    	printf '%s\n' "$new_state" > "$state"
    ...
    		[ "$total_down" -le 5000000000 ] || total_down=0
    		[ "$total_up" -le 5000000000 ] || total_up=0
    ```
  - **Depois:**
    ```sh
    					max_bytes=$((1250000000 * elapsed))
    ...
    	printf '%s\n' "$new_state" > "${state}.tmp.$$" && mv -f "${state}.tmp.$$" "$state"
    ...
    		[ "$total_down" -le 20000000000 ] || total_down=0
    		[ "$total_up" -le 20000000000 ] || total_up=0
    ```
  - **Impacto:** Suporta WANs 2.5G/10G, elimina truncamento de `$state` e evita subestimação sob flowtable offload.

### `_ark_hist_exit()` (`root/usr/sbin/equipe-traffic-history:L186-L191`) — Nota: S
- **O que faz e papel arquitetural:** Handler de saída idempotente (guarda `_ark_hist_flushed=1`) que executa `flush_to_persist` uma única vez e remove o `pidfile`.
- **Contrato / forma correta de chamar:** Invocado via traps `EXIT` (`L192`) e `INT TERM HUP` (`L193`).
- **Chamadores reais e ordem:** Traps `L192-L193`.
- **Auditoria de engenharia:** Exemplar — impede flush duplo em `SIGTERM` + `EXIT` (ao contrário de `ark-netwatchd:L27-L31`).
- **Confronto com upstream:** POSIX `trap`.
- **Sugestão (se Nota < S):** N/A.

### `check_rpcd_health()` (`root/usr/sbin/equipe-traffic-history:L196-L210`) — Nota: B
- **O que faz e papel arquitetural:** Watchdog passivo que monitora o acúmulo de `>= 4` processos `rpcd` por 60s consecutivos (12 ciclos de 5s) e dispara `/etc/init.d/rpcd reload` (que envia `SIGHUP` -> `rpc_session_freeze()` + `exec_self()`).
- **Contrato / forma correta de chamar:** `check_rpcd_health` — muta global `rpcd_stuck_cycles`.
- **Chamadores reais e ordem:** Loop principal (`L216`, a cada 5s).
- **Auditoria de engenharia:** **Achado `L3-P1-111`:**
  1. `L198` usa `pgrep rpcd` **sem `-x`** (exact match): casa por substring qualquer processo cujo nome contenha `rpcd` (ex.: `nvrpcd`, scripts ou futuros daemons `*rpcd*`), podendo acionar reloads falsos!
  2. Executa **3 forks a cada 5 segundos** (`pgrep | wc | tr` = 51.840 forks/dia) mesmo quando não há problema.
  3. Confirmado no upstream `openwrt/rpcd/main.c:L40-L45` e `rpcd.init:L19-L21` que `/etc/init.d/rpcd reload` envia `SIGHUP` preservando sessões LuCI (`rpc_session_freeze()`), o que é seguro para o processo pai `rpcd` — mas se 4+ processos forem filhos `rpcd` executando RPCs legítimos longos (ex.: `speedtest` + `doctor-run` + `apk update`), o `SIGHUP` recarrega o pai sem matar os filhos e interrompe chamadas em andamento.
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/rpcd/files/rpcd.init` (`L19-L21`: `reload_service() { procd_send_signal rpcd; }`).
  - `https://raw.githubusercontent.com/openwrt/rpcd/master/main.c` (`L40-L45`: `SIGHUP` -> `rpc_session_freeze()` + `respawn = true` -> `exec_self()`).
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L2814-L2816`: `BUSYBOX_DEFAULT_PGREP default y`).
- **Sugestão (se Nota < S):** Usar `pgrep -x rpcd` (exact match) e contar sem `wc | tr` (ou via `pidof rpcd` + loop shell `set -- $(pidof rpcd); rpcd_count=$#`, apenas 1 fork em vez de 3!):
  - **Antes (`L198-L199`):**
    ```sh
    	rpcd_count="$(pgrep rpcd 2>/dev/null | wc -l | tr -d ' ')"
    	case "$rpcd_count" in ''|*[!0-9]*) rpcd_count=1 ;; esac
    ```
  - **Depois:**
    ```sh
    	set -- $(pgrep -x rpcd 2>/dev/null)
    	rpcd_count=$#
    ```
  - **Impacto:** Elimina falsos positivos por substring e corta 2 forks a cada 5s (~34.560 forks/dia economizados).

### Bloco PID, Traps, Restore e Loop Principal (`root/usr/sbin/equipe-traffic-history:L3-L8, L173-L195, L212-L218`) — Nota: S
- **O que faz e papel arquitetural:** Valida singleton checando `/proc/$old_pid/cmdline` (imune a reuso de PID), instala traps idempotentes, restaura CSVs de `/etc/` para `/tmp/` se vazios e roda o loop de amostragem a cada 5s.
- **Contrato / forma correta de chamar:** Iniciado pelo `procd` em `root/etc/init.d/equipe-traffic-history:L9` (`respawn 3600 5 5`).
- **Chamadores reais e ordem:** `root/etc/init.d/equipe-traffic-history:L9`, `root/usr/lib/ark/modules/ezsetup.sh:L293`, `root/usr/lib/ark/modules/network_ipv6_mwan.sh:L485`.
- **Auditoria de engenharia:** Boa disciplina de PID (`L177-L182`) e traps (`L185-L193`).
- **Confronto com upstream:** `procd` (`respawn 3600 5 5` em `root/etc/init.d/equipe-traffic-history:L10`).
- **Sugestão (se Nota < S):** N/A.

---

## Achados do Lote (Parte 1)

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L3-P0-101` | **P0** | `root/usr/lib/ark/ark-netwatchd.uc:485-489` | `resolve_ipv4()` lê `addrs[0].address` em vez de `addrs[0].addr.address`: 100% dos alvos por hostname falham (`DNS_ERR`) e disparam `getaddrinfo()` bloqueante a cada 1s sem popular `dns_cache`. | `github.com/jow-/ucode` `master` `lib/socket.c:1469-1516,2755-2812` |
| `L3-P0-102` | **P0** | `root/usr/lib/ark/ark-netwatchd.uc:631-635` | `run_multi_probes()` dá `break` quando `socket.poll()` retorna `null` em `EINTR` (`SIGUSR1` da aba Histórico, `SIGHUP`, `SIGCHLD` de flush/trace/MTU heal), abortando sondas em voo e gerando perda falsa 100% / falsos `ISP_OUTAGE`. | `github.com/jow-/ucode` `master` `lib/socket.c:2873-2916`; `openwrt/libubox` `master` `uloop.c:551,621`; `signal(7)` |
| `L3-P0-103` | **P0** | `root/usr/lib/ark/ark-netwatchd.uc:1133-1142` | `collect_tick()` omitiu a guarda `sys_up < 90` (`netwatch.sh:1036`): em qualquer queda real de WAN/PPPoE após boot (`!wan_ip && !gw_ip`), retorna cedo congelando `status.json` em `"HEALTHY"` sem gravar amostras nem abrir incidente. | `root/usr/lib/ark/modules/netwatch.sh:1036` |
| `L3-P0-104` | **P0** | `root/usr/lib/ark/ark-netwatchd.uc:334-339` | `default_route_from_proc()` inverte bytes do gateway de `/proc/net/route` assumindo Little-Endian fixo; em roteadores MIPS Big-Endian inverte o IP (ex.: `192.168.1.1` -> `1.1.168.192`), quebrando `auto_gateway` e `ONT_GATEWAY_DOWN`; também ignora `Flags`/`Mask`/`Metric`. | Linux `v6.12` `net/ipv4/fib_trie.c:2968-3015` |
| `L3-P0-105` | **P0** | `root/usr/lib/ark/ark-rainbowd.uc:65-68`; `root/usr/sbin/ark-rainbowd:196-199`; `root/etc/init.d/ark-rainbowd:16` | Gravam `trigger=default-on` e `brightness=255` **antes** de verificar UCI `enabled`/`effect`; com `procd respawn 3600 5 0` (infinito mesmo em `exit 0`), religam o LED RGB em brilho máximo a cada 5s mesmo em Modo Noturno. | `openwrt/procd` `master` `service/instance.c:913,1410,2119` |
| `L3-P0-106` | **P0** | `root/usr/sbin/ark-pppoe-padt:48-101` | Fallback POSIX de `record <iface>` reconstrói `/etc/ark-pppoe-ledger.json` do zero apenas com `$_target`, apagando todas as outras WANs PPPoE do ledger em Multi-WAN. | `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:45,107` |
| `L3-P0-107` | **P0** | `root/usr/sbin/ark-pppoe-padt:291-313,408-416` | Fallback Python 3: `wait_for_carrier()` lê `carrier` sem `try/except OSError` -> crash imediato com `-EINVAL` quando interface está `DOWN` no boot; `cmd_flush()` chama `send_padt_raw()` mesmo com `carrier_ok=False` e sem `try/except OSError`, abortando flush Multi-WAN em `ENETDOWN`/`ENODEV`. | Linux `v6.12` `net/core/net-sysfs.c:201-220` (`carrier_show`) |
| `L3-P0-108` | **P0** | `root/usr/sbin/ark-autowan-daemon:100-188,209-220,326-338` | Braço `swconfig` hardcoda CPU `0t`, WAN `5`, `switch0`, `eth0`/`eth0.99` e `vlan 99` sem checar `/etc/board.json` nem erros: derruba LAN em switches com CPU `6t` ou tabela de 16 VLANs e deleta `eth0.99` de produção (`ip link delete eth0.99`). | `root/usr/lib/ark/modules/network.sh:1641-1648` (`ark_board_switch_*`) |
| `L3-P0-109` | **P0** | `root/usr/sbin/ark-probe-disconnect:113`; `root/usr/lib/ark/modules/speedify.sh:1055-1058` | `run_client()` invoca `python3 -c` sem `exec`: quando `rpc-disconnect-test` envia `kill "$_probe_pid"` após 15s, mata apenas o `/bin/sh` e deixa `python3` órfão sob PID 1 gerando flood UDP permanente de 200 pps. | POSIX `exec`; `root/usr/lib/ark/modules/speedify.sh:1055-1058` |
| `L3-P1-101` | **P1** | `root/usr/lib/ark/ark-netwatchd.uc:538,618-667` | `run_multi_probes()` não trata `POLLERR`/`POLLHUP`/`POLLNVAL` em `s_icmp` (risco de busy-spin 100% CPU por 900 ms/tick); `t0` único por tick distorce RTT de alvos subsequentes; não verifica IP de origem em `msg.address`. | `github.com/jow-/ucode` `master` `lib/socket.c:2873-2916`; `poll(2)` |
| `L3-P1-102` | **P1** | `root/usr/lib/ark/ark-netwatchd.uc:1069-1096` | `spawn_persist_flush_async()` e `graceful_shutdown()` invocam `netwatch_flush_persist` com `PID_FILE` ativo após já terem chamado `flush_ram_to_tmpfs()`, causando auto-`SIGUSR1` (flush duplo a cada 5 min + `EINTR`) e stall síncrono de 155 ms no shutdown. | `root/usr/lib/ark/modules/netwatch.sh:1553-1623` |
| `L3-P1-103` | **P1** | `root/usr/lib/ark/ark-netwatchd.uc:347-420,1448` | `ub_conn` nunca reconecta após restart do `ubusd`; descoberta `auto` limitada a `wan..wan3`; SQM pega a 1ª fila ativa sem casar `q.interface` (falso `LOCAL_BUFFERBLOAT` em Multi-WAN); `refresh_wan_and_sqm()` roda a 1 Hz durante anomalias. | `github.com/jow-/ucode` `master` `lib/ubus.c:980-1005,1458-1500` |
| `L3-P1-104` | **P1** | `root/usr/lib/ark/ark-netwatchd.uc:928-961,1441,1514-1542`; `root/etc/init.d/ark-netwatch:24` | Tier USB serializa/reescreve ~2,5 MB (`minute.csv`) em tmpfs a cada 30s; `slice(fine_rows, -tier.fine_max)` copia 3.600 elementos/s; saída normal `completed=true` sob `procd respawn 3600 5 5` dispara 5 respawns + falso `crash loop`. | `openwrt/procd` `master` `service/instance.c:913,1410` |
| `L3-P1-105` | **P1** | `root/usr/lib/ark/ark-pppoe-padt.uc:199-215`; `root/usr/sbin/ark-pppoe-padt:251-267` | `update_ledger_if_changed()` não usa `flock` (`f.lock("x")` no `.uc`, `fcntl.flock` no Python) e no `.uc` usa temp fixo `ledger_path + ".tmp"` sem PID -> corrida/corrupção de JSON em Multi-WAN PPPoE (`05-ark-pppoe-babyjumbo` com `&`). | `github.com/jow-/ucode` `master` `lib/fs.c:3315` (`uc_fs_lock`) |
| `L3-P1-106` | **P1** | `root/usr/lib/ark/ark-pppoe-padt.uc:268-277,347-382`; `root/etc/init.d/ark-hardware-tune:17` | `cmd_flush()` não revalida `is_session_active()` após `wait_for_carrier` (até 10s em corrida com `netifd`/`pppd`); `S98ark-hardware-tune:17` roda `flush` sincronamente, bloqueando o boot por 10s por WAN desconectada. | `root/etc/init.d/ark-pppoe-early:9`; `root/etc/init.d/ark-hardware-tune:17` |
| `L3-P1-107` | **P1** | `root/usr/lib/ark/ark-rainbowd.uc:48-97,121-161`; `root/usr/sbin/ark-rainbowd:7-13,42-49,176-193` | `ark-rainbowd` faz `exec ucode` sem validar `fs`/`uloop`/`uci` (crash-loop 5s); loop 25–50 Hz sem hardware RGB; 2 `f.write()` stdio sem `f.flush()` no AW21018 (coalescência em 1 `write(2)`); `max_brightness` ignorado e `multi_index` parcial; `_sleep_step` sofre com `BUSYBOX_DEFAULT_USLEEP=n` (até 50 forks `lua`/s ou `AL-ARK-026`). | Linux `v6.12` `Documentation/ABI/testing/sysfs-class-led-multicolor`; OpenWrt `openwrt-24.10` `busybox/Config-defaults.in:902-904`; `github.com/jow-/ucode` `lib/fs.c:1408,3310` |
| `L3-P1-108` | **P1** | `root/usr/sbin/ark-autowan-daemon:8,42-59,74-98,222-408`; `root/etc/init.d/ark-autowan:16` | Sem `trap` para restaurar porta `nomaster` em `br-lan`; `grep "\<$dev\>"` quebra em musl POSIX BRE (`EXTRA_COMPAT=n`); `LOCK_FILE` morto e subshells `&` sem lock correndo com `sync_autowan_mwan`; `sed -i` reescreve `STATE_FILE` toda porta/1s (25–35 forks/s, 432k tmpfiles/dia); `find_next_free_wan` sobrescreve `wan9`; respawn infinito 5s em `enabled=0`. | OpenWrt `openwrt-24.10` `busybox/Config-defaults.in:7-9`; `mirror/busybox` `findutils/grep.c:81-83,110`; `openwrt/procd` `service/instance.c:913,1410,2119` |
| `L3-P1-109` | **P1** | `root/usr/sbin/ark-probe-disconnect:113-203` | Viola `AL-ARK-018` (`python3-light` sem `encodings.idna`): hostname `str` em `sendto` falha silenciosamente em `except Exception: pass` (+ 200 lookups DNS/s); ignora erro em `setsockopt(..., 25, ...)` gerando falso sucesso Dual-WAN; usa `time.time()`. | Guardrail `AL-ARK-018`; Linux `v6.12` `include/uapi/asm-generic/socket.h:42` & `arch/mips/include/uapi/asm/socket.h:61` |
| `L3-P1-110` | **P1** | `root/usr/sbin/ark-port-ledd:51-176` | Em DSA, `get_link_state("wan")` não para ao achar `wan` down (`carrier=0` ou `-EINVAL`) e cai em `eth0` (CPU conduit sempre `carrier=1`), acendendo LED WAN com cabo desconectado; loop 1 Hz dispara ~10–15 forks/s em idle. | Linux `v6.12` `net/core/net-sysfs.c:201-220` |
| `L3-P1-111` | **P1** | `root/usr/sbin/equipe-traffic-history:17-39,70-107,109-171,196-210` | `flush_to_persist()` usa `cp` não-atômico na flash e `df -k` sem `-P`; `record_history_peak()` tem janela não-atômica entre `mv` e `>>` (lido pelo LuCI); sem compensação `/tmp/ark-hybrid-offload.nft` para PPPoE e sem fallback `ifname` (19.07); teto 2,5G/5G zera links multi-gigabit; `check_rpcd_health()` usa `pgrep rpcd` sem `-x` e 3 forks/5s. | OpenWrt `openwrt-24.10` `rpcd/files/rpcd.init:19-21`; `openwrt/rpcd` `master` `main.c:40-45`; `src/modules/lifecycle.js:281` |
| `L3-P2-101` | **P2** | `root/usr/lib/ark/ark-netwatchd.uc:186-226,911-922,1016,1342,1486,1563` | Interpolação JSON de `loss`/`peak`/`jit`/`avg_jit` sem coerção numérica; `open_incident.state` não-atômico e `events.tsv` sem escape de `\t`/`\|`/`\n`; `calc_p95(st.win, 0.0)` em ticks falhos rebaixa P95; checagem PID sem validar `/proc/<pid>/comm`; cooldowns em wall-clock `time()`. | RFC 8259 §6; `github.com/jow-/ucode` `lib/fs.c:3160` |
| `L3-P2-102` | **P2** | `root/usr/lib/ark/ark-pppoe-padt.uc:130-164,333`; `root/usr/sbin/ark-pppoe-padt:83-94,192-221,366` | Parser UCI manual captura comentários `#` inline em opções sem aspas; comparação morta `s.device == "pppoe-" + ifname` em `is_session_active`; fallback POSIX com `$_uci_cmd` sensível a espaços em `ARK_ROOT`, sem `same_identity` e sem `host_uniq`; divergência de timeout `wait_for_carrier` (10s `.uc` vs 2s Python). | Linux `v6.12` `drivers/net/ppp/pppoe.c:1040` |
| `L3-P2-103` | **P2** | `root/usr/sbin/ark-netwatchd:27-31,55,60,77-81`; `Makefile:130,156` | Trap `INT TERM HUP EXIT` causa flush duplo em `SIGTERM`; ramos `if`/`elif` em `L77-L81` executam ambos `sleep 1`; validação `old_pid` sem checar `cmdline`; arquivos `ark-netwatchd`, `ark-pppoe-padt` e `*.uc` estão `100644` no Git e `Makefile` `postinst` (`L130,L156`) omite `/usr/lib/ark/*.uc` e `/etc/ppp/ip-up.d/*` (presentes só em `ArkEnsureExecPerms:L78`). | Guardrail `AL-ARK-025`; `Makefile:78,130,156` |
| `L3-P2-104` | **P2** | `root/usr/sbin/ark-probe-disconnect:11-79,205` | `run_server()` responde UDP sem validar prefixo `ARK_PROBE\|` (risco de reflexão em VPS), usa `time.time()` com falso gap no 1º pacote, tem variável morta `last_seen`, e sai `0` (server/client) quando `python3` está ausente; `get_wan_dev()` chama `ubus` duas vezes e omite `ifname`. | Python 3 `time.monotonic()` |
| `L3-P2-105` | **P2** | `root/usr/sbin/equipe-traffic-history:13,41-68,102,130-165`; `root/usr/sbin/ark-autowan-daemon:23-383` | `equipe-traffic-history:102` tem fork morto `lines="$(wc -l < "$history")"` (`SC2034`), `ARK_ROOT` inconsistente em `read_counter`/`_wan_interfaces_raw`, `grep` sem `-F` e escrita não-atômica em `$state`; `ark-autowan-daemon` tem 25+ `SC2155`, `grep`/`sed` sem escape de `.` e sem `set -u`. | `shellcheck -s sh` (`SC2034`, `SC2155`) |

**Totais da Parte 1:** **9 P0 | 11 P1 | 5 P2** (25 achados verificados, zero falsos positivos).

---

## Referências consultadas

1. **ucode (`github.com/jow-/ucode`, branch `master`)**:
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib/socket.c` (`L342-L377` `uv_to_hwaddr`, `L431-L478` `sockaddr_to_uv`, `L856-L890` `AF_PACKET`, `L1469-L1516` `st_addrinfo`/`ai_addr_to_uv`, `L1757,L2189-L2285` `SO_BINDTODEVICE`/`setopt`, `L2478-L2501` `uc_socket_error`, `L2755-L2812` `uc_socket_addrinfo`, `L2873-L2916` `uc_socket_poll`, `L3436` `uc_socket_create`, `L3613-L3660` `connect`, `L3696-L3740` `send`, `L3764-L3815` `recv`, `L4401-L4550` `recvmsg`, `L4594` `bind`)
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib/uloop.c` (`L499-L525` `timer.set`, `L1173-L1185` `uc_uloop_process_cb`, `L1338-L1372` `uc_uloop_process`, `L2570-L2643` `parse_signo`/`uc_uloop_signal`)
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib/fs.c` (`L1346-L1410` `uc_fs_open`, `L1845-L1930` `uc_fs_stat_common`, `L2022-L2045` `uc_fs_statvfs`, `L2542` `uc_fs_glob`, `L2949` `uc_fs_access`, `L3140-L3180` `uc_fs_writefile`, `L3304-L3319` `file_fns` incluindo `flush` e `lock`)
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib/uci.c` (`L176-L201` `uc_uci_cursor`, `L730` `uc_uci_get_all`, `L2067` `close_uci`)
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib/ubus.c` (`L940-L1005` `uc_ubus_connect`, `L1458-L1500` `uc_ubus_call`, `L3604` `uc_ubus_disconnect`)
   - `https://raw.githubusercontent.com/jow-/ucode/master/lib.c` (`L830-L855` `uc_chr`, `L4294` `uc_system`, `L4556-L4573` `uc_sleep`, `L5453` `uc_localtime`, `L5620-L5635` `uc_clock`)
   - `https://ucode.mein.io/module-socket.html` (redireciona 301 para `https://ucode-lang.org/module-socket.html`, verificado HTTP 200)
2. **Linux Kernel (`git.kernel.org`, tag `v6.12`)**:
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12` (`L1029-L1046` `pppoe_seq_show`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/ipv4/fib_trie.c?h=v6.12` (`L2968-L3025` `fib_route_seq_show`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/core/net-sysfs.c?h=v6.12` (`L201-L220` `carrier_show`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/asm-generic/socket.h?h=v6.12` (`L42` `SO_BINDTODEVICE=25`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/arch/mips/include/uapi/asm/socket.h?h=v6.12` (`L61` `SO_BINDTODEVICE=25`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/ABI/testing/sysfs-class-led-multicolor?h=v6.12` (`L1-L24` `multi_index`, `multi_intensity`, `max_brightness`)
3. **OpenWrt (`openwrt/openwrt`, branch `openwrt-24.10`; `openwrt/procd`, `openwrt/libubox`, `openwrt/rpcd`, branch `master`)**:
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh` (`L12-L40`, `L244-L263`, `L454-L464`, `L540-L554`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common` (`L23-L37`, `L129-L185`)
   - `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c` (`L880-L927`, `L1405-L1446`, `L1509-L1561`, `L2079-L2126`)
   - `https://raw.githubusercontent.com/openwrt/libubox/master/uloop.c` (`L539-L561`, `L598-L627`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L7-L9`, `L853-L855`, `L902-L904`, `L2814-L2816`, `L3171-L3176`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/rpcd/files/rpcd.init` (`L1-L21`)
   - `https://raw.githubusercontent.com/openwrt/rpcd/master/main.c` (`L39-L45`)
4. **BusyBox (`github.com/mirror/busybox`, branch `master`)**:
   - `https://raw.githubusercontent.com/mirror/busybox/master/networking/udhcp/dhcpc.c` (`L1153-L1178`)
   - `https://raw.githubusercontent.com/mirror/busybox/master/coreutils/test.c` (`L416-L486`)
   - `https://raw.githubusercontent.com/mirror/busybox/master/findutils/grep.c` (`L60-L114`)
5. **RFC & Man Pages**:
   - `https://www.rfc-editor.org/rfc/rfc2516.txt` (§4 `L242-L246`, §5.5 `L326-L347`, Appendix A `L511+`)
   - `https://man7.org/linux/man-pages/man7/signal.7.html` (`L624-L625` `poll(2)` nunca reiniciada por `SA_RESTART`)
   - `https://man7.org/linux/man-pages/man7/packet.7.html` (`L92-L136` `AF_PACKET` / `sockaddr_ll`)
