# Auditoria Técnica — LOTE 1 (Parte 1: Dispatcher CLI, Locks, Utilitários, HAL de LEDs, Resync de Firewall, Hotplugs e Defaults UCI)

- **Projeto:** ARK Router (`GitHub/luci-app-ark-router`)
- **Versão auditada:** `2.2.31` — confirmada e consistente em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Modo:** Somente leitura do código-fonte (nenhum arquivo versionado alterado).
- **Escopo desta Parte 1:** Todos os arquivos do LOTE 1 exceto `root/usr/lib/ark/common.sh` (auditado função-a-função em `AUDIT_LOTE_1_parte2.md` para L1–L1830 e `AUDIT_LOTE_1_parte3.md` para L1831–L3798).
- **Comando oficial de contagem de funções (shell):**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' <arquivo>
  ```

## Resumo de Cobertura (Parte 1)

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Observação |
|---|---:|---:|---:|---|
| `root/usr/sbin/equipe-dashboard-control` | 347 | 0 (+1 awk `fmt_proc`) | 0/0 (+1/1 awk, 5 blocos + 13 ramos) | Dispatcher unificado RPC/CLI |
| `root/usr/sbin/ark-doctor` | 6 | 0 | 0/0 (script completo) | Wrapper CLI `ark-doctor` |
| `root/usr/libexec/ark-theme-ro` | 16 | 0 | 0/0 (script completo) | Wrapper read-only `luci-access` |
| `root/usr/lib/ark/logging.sh` | 41 | 5 | 5/5 | Logging e mascaramento (0 chamadores) |
| `root/usr/lib/ark/validation.sh` | 171 | 19 | 19/19 | Validação de entrada rede/IP/MAC/SSID |
| `root/usr/lib/ark/serialized-job.sh` | 40 | 1 | 1/1 | Serialização de jobs por diretório-lock |
| `root/usr/lib/ark/dhcp_fingerprint.sh` | 48 | 0 | 0/0 (script + 2 ramos `case`) | Hook `dhcpscript` do `dnsmasq` |
| `root/usr/lib/ark/led.sh` | 777 | 12 | 12/12 | HAL de LEDs (AW21018 / multi_intensity / GPIO) |
| `root/usr/lib/ark/fw4-upnp-resync.sh` | 58 | 2 | 2/2 (+ top-level) | Include `script` do `fw4` |
| `root/usr/lib/ark/fw3-resync.sh` | 20 | 1 | 1/1 (+ guardas) | Include `script` do `fw3` |
| `root/etc/hotplug.d/iface/95-ark-cache-invalidate` | 14 | 0 | 0/0 (script + 2 blocos) | Hotplug iface de cache e DoH |
| `root/etc/hotplug.d/net/95-ark-cache-invalidate` | 4 | 0 | 0/0 (script completo) | Hotplug net de cache |
| `root/etc/hotplug.d/iface/99-ark-led-wan` | 8 | 0 | 0/0 (script completo) | Hotplug iface de LED WAN |
| `root/etc/hotplug.d/net/99-ark-led-wan` | 7 | 0 | 0/0 (script completo) | Hotplug net de LED WAN |
| `root/etc/config/equipe_dashboard` | 41 | 0 | 0/0 (3 seções, 27 opções) | Defaults UCI principais |
| `root/etc/config/equipe_devices` | 1 | 0 | 0/0 (schema dinâmico) | Defaults UCI de dispositivos |
| `root/etc/config/qos_equipe` | 5 | 0 | 0/0 (1 seção, 3 opções) | Defaults UCI de limite visitante |
| `root/etc/config/starlink_telemetry` | 27 | 0 | 0/0 (2 seções, 22 opções) | Defaults UCI telemetria Starlink |
| **Total Parte 1** | **1631** | **40 (+1 awk)** | **40/40 (+1/1 awk)** | **18/18 arquivos auditados** |

---

## 1. `root/usr/sbin/equipe-dashboard-control`

`Funções encontradas: 0 (+1 função awk interna fmt_proc) | Funções auditadas: 0/0 (+1/1 awk; 5 blocos lógicos + 13 ramos do dispatcher)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/equipe-dashboard-control
# Saída: 0 linhas (há `function fmt_proc(ix, nm, pct)` em awk L60-L67).
```

### Fluxo de argumentos vindos do `rpcd` / LuCI (contexto transversal do dispatcher)

No OpenWrt, chamadas `fs.exec('/usr/sbin/equipe-dashboard-control', [action, arg1, ...])` do frontend LuCI passam pelo objeto ubus `file.exec` do daemon `rpcd` (`openwrt/rpcd` `file.c:L1050-L1224`):
1. **ACL (`root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L46` e `ark-theme.json:L11`):** `/usr/sbin/equipe-dashboard-control` está restrito ao bloco `write.file` (usuário com permissão de escrita LuCI). Para `read`, `ark-theme.json:L6` expõe apenas `/usr/libexec/ark-theme-ro`.
2. **Bloqueio de `env` pelo `rpcd` (`file.c:L1052-L1053`):** `if (sid && env) return UBUS_STATUS_PERMISSION_DENIED;` — sessões autenticadas LuCI (que sempre carregam `ubus_rpc_session` / `sid`) **não podem** injetar variáveis de ambiente (`ARK_ROOT`, `ARK_LIB_DIR`, `PATH`, `ARK_MUTATION_LOCK_HELD`) via `file.exec`. Apenas chamadas locais sem `sid` (já executadas por `root` no socket ubus) aceitam `env`.
3. **Passagem de `params` (`file.c:L1125-L1157`, `L1172`):** até 253 argumentos string (`arglen == 255`) são passados diretamente em `argv[]` via `execv(executable, args)` **sem shell intermediário**. Entretanto, argumentos **podem conter quebras de linha (`\n`), metacaracteres shell (`;`, `$()`, `` ` ``), hífens iniciais (`-...`) ou `..`/`/`**, cabendo a `equipe-dashboard-control`, `validation.sh` e cada módulo `handle_*` sanitizá-los antes de gravar UCI, arquivos de configuração ou invocar comandos externos.
4. **Timeout e `SIGKILL` (`file.c:L965-L973`, `include/rpcd/exec.h:L27`, `main.c:L37`):** o timeout default do `rpcd` é `RPC_EXEC_DEFAULT_TIMEOUT = 120000 ms` (120 s), após o qual `rpcd` envia `SIGKILL` (`kill(c->process.pid, SIGKILL)`). Além disso, `rpc_file_exec_process_cb` (`file.c:L977-L988`) aguarda EOF em `opipe`/`epipe`; qualquer processo filho em background que não feche/redirecione `stdout`/`stderr` trava a resposta RPC até o `SIGKILL` de 120 s (impedindo `trap EXIT` de liberar `ark_mutation.lock`).

### Bloco 1.1: Bootstrap de `ARK_ROOT` e `ARK_LIB_DIR` (`root/usr/sbin/equipe-dashboard-control:L1-L17`) — Nota: A
- **O que faz e papel arquitetural:** Define `ARK_ROOT` (vazio em produção) e resolve `ARK_LIB_DIR` por ordem de precedência (`${ARK_ROOT}/usr/lib/ark` -> `/usr/lib/ark` -> `$(dirname "$0")/../lib/ark` -> `/usr/lib/ark`).
- **Contrato / forma correta de chamar:** Executado diretamente via `execv` ou `/bin/sh`. Lê `ARK_ROOT`, `ARK_LIB_DIR` e `$0`. Não exige `source` prévio nem locks.
- **Chamadores reais e ordem:** Todos os chamadores CLI/RPC/hotplug/init/CGI de `/usr/sbin/equipe-dashboard-control`: `src/modules/*.js`, `root/www/luci-static/ark/ark-theme.js:L3224,L3415`, `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L495,L512,L1112,L1126`, `root/www/cgi-bin/ark-starlink-telemetry:L157,L165`, `root/usr/sbin/ark-doctor:L3,L5`, `root/usr/libexec/ark-theme-ro:L7,L9`, `root/etc/hotplug.d/{iface,net}/99-ark-led-wan`, `root/etc/init.d/ark-hardware-tune:L463-L467`, `root/etc/init.d/ark-speedify:L10`, `root/usr/sbin/ark-autowan-daemon:L36,L260..L391`, `root/etc/uci-defaults/99-ark-router-{leds,theme,mwan3}`.
- **Auditoria de engenharia:** POSIX puro; sem forks no caminho normal de produção (`/usr/lib/ark` existe em L10, evitando o `$(dirname "$0")` de L12). Quoting correto.
- **Confronto com upstream:** Compatível com BusyBox `ash` (OpenWrt 19.07–25.12) e `rpcd` `file.c:L1052-L1053` (`https://raw.githubusercontent.com/openwrt/rpcd/master/file.c`).
- **Sugestão:** Em L12–L13, se `$(dirname "$0")` for usado (ambiente de teste fora de `/usr/lib/ark`), é invocado duas vezes; pode-se usar expansão de parâmetro POSIX (`_d="${0%/*}"`) sem fork. Sem defeito funcional.

### Bloco 1.2: Coalescência non-blocking para `ark-doctor --auto` (`root/usr/sbin/equipe-dashboard-control:L19-L42`) — Nota: B
- **O que faz e papel arquitetural:** Evita carregar `common.sh` (~3800 linhas) e módulos quando um hotplug ou cron invoca `ark-doctor --auto` / `audit-system --auto` enquanto já existe `ark-doctor.lockdir` ou `ark_mutation.lock` com PID vivo, saindo com código `0` em ~0 ms.
- **Contrato / forma correta de chamar:** `$1` = `ark-doctor` ou `audit-system`, com `--auto` ou `auto` em `$@`. Lê `ARK_LOCK_DIR` e `ARK_ROOT`. Sai `0` se ocupado; caso contrário prossegue ao carregamento normal.
- **Chamadores reais e ordem:** `root/usr/sbin/ark-doctor` (chamado por `root/etc/hotplug.d/{firewall,iface,net}/99-ark-doctor` e cron instalado por `root/etc/uci-defaults/99-ark-router-doctor:L9`).
- **Auditoria de engenharia:**
  - Zero forks no fast-path (`read -r`, `case`, builtin `kill -0`) — excelente para evitar tempestade de hotplug.
  - **Achado `L1-P2-102`:** L23–L24 usa `case " $* " in *" --auto "*|*" auto "*)` — qualquer argumento que contenha espaços internos com a substring ` auto ` casa falso positivo; ademais, se `ark_mutation.lock` ou `ark-doctor.lockdir` estiver sendo criado concorrentemente (antes do `pid` ser gravado), pula o check e segue para o lock completo (correto), porém não valida `/proc/$pid/cmdline` contra reciclagem de PID.
  - Alinhamento de caminho de lock confirmado: `doctor.sh:L3106` cria `${_lock_dir}/ark-doctor.lockdir` (exatamente o nome checado em L29).
- **Confronto com upstream:** `kill -0` é POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P2-102`):** Iterar sobre `"$@"` sem concatenação em `$*`:
  - **Antes (`equipe-dashboard-control:L23-L25`):**
    ```sh
    case " $* " in
    	*" --auto "*|*" auto "*)
    ```
  - **Depois:**
    ```sh
    _ark_is_auto=0
    for _ark_a in "$@"; do
    	case "$_ark_a" in --auto|auto) _ark_is_auto=1; break ;; esac
    done
    if [ "$_ark_is_auto" = 1 ]; then
    ```
  - **Impacto:** Elimina falso positivo de parsing com zero forks adicionais.

### Bloco 1.3 + `fmt_proc()` (awk): Fast-path `system-processes-telemetry` (`root/usr/sbin/equipe-dashboard-control:L44-L189`, `fmt_proc` em `L60-L67`) — Nota: A
- **O que faz e papel arquitetural:** Coleta telemetria de todos os processos lendo `/proc/[0-9]*/stat`, `/proc/meminfo` e `/proc/stat` em uma única passagem `awk` sem carregar nenhuma biblioteca shell, retornando JSON com `top_rss` (top 10) e `processes` (até 200, ordenados por estado `R`, RSS e ticks). A função interna `fmt_proc(ix)` (`L60-L67`) sanitiza o nome do processo (`comm`), calcula percentual de RAM e serializa o objeto JSON de um processo.
- **Contrato / forma correta de chamar:** `$1 = system-processes-telemetry`. Lê `ARK_ROOT` (respeitando `${ARK_ROOT}/proc` e `${ARK_ROOT}/usr/{bin,sbin}/htop`). Sem lock. Saída: JSON único em `stdout`, exit `0`.
- **Chamadores reais e ordem:** `root/usr/libexec/ark-theme-ro:L6` (via `ark-theme.js:L1861`), `root/www/luci-static/resources/view/equipe-dashboard/telemetry.js:L512,L1112`.
- **Auditoria de engenharia:**
  - Apenas 1 pipeline (`for` builtin + 1 processo `awk`) — excelente em CPU/RAM para polling frequente.
  - Parsing de `/proc/[pid]/stat` (`L97-L115`): localiza o primeiro `(` e o **último** `)` (correto para nomes de processos contendo `)` como `(foo)bar)`), extrai `fld[1]=state`, `fld[2]=ppid`, `fld[12]=utime`, `fld[13]=stime`, `fld[18]=num_threads`, `fld[21]=vsize`, `fld[22]=rss`.
  - Sanitização JSON em `fmt_proc()` (`L62-L63`): `gsub(/["\\]/, "", nm); gsub(/[[:cntrl:]]/, "", nm)` e L114 protege `st` — sem risco de quebra de JSON por `comm` malicioso.
  - Filtra `pid == self_pid || ppid == self_pid` (`L116`) para excluir o próprio shell e o processo `awk`.
  - **Achado `L1-P2-101` (L123):** `rss_kb = (fld[22] + 0) * 4` fixa `PAGE_SIZE = 4096` bytes. Em kernels ARM64 compilados com páginas de 16 KiB ou 64 KiB (ex.: alvos BCM2712/RPi5), o RSS fica subestimado por 4× ou 16×.
  - Ordenação $O(n^2)$ (`L145-L167`): aceitável para $n \le 200$ em roteador embarcado (~20k comparações no pior caso).
- **Confronto com upstream:** Todos os índices de `/proc/[pid]/stat` batem exatamente com `do_task_stat()` do Linux v6.12 (`https://raw.githubusercontent.com/torvalds/linux/v6.12/fs/proc/array.c`, linhas L613–L614: `vsize` = campo 23 = `fld[21]`, `get_mm_rss(mm)` = campo 24 = `fld[22]` em páginas) e `proc_pid_stat(5)` (`https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html`).
- **Sugestão (`L1-P2-101`):** Ler o tamanho de página dinamicamente (ou `VmRSS:` de `/proc/<pid>/status` quando `PAGE_SIZE != 4096`, passando `-v pg_kb="$(($(getconf PAGESIZE 2>/dev/null || echo 4096) / 1024))"`).
  - **Antes (`equipe-dashboard-control:L59,L123`):**
    ```awk
    } | LC_ALL=C awk -v self_pid="$$" -v htop_inst="$_htop_inst" -v pdir="$_pdir" '
    ...
    rss_kb = (fld[22] + 0) * 4
    ```
  - **Depois:**
    ```sh
    _pg_kb=4
    if command -v getconf >/dev/null 2>&1; then
    	_pg_b="$(getconf PAGESIZE 2>/dev/null || echo 4096)"
    	case "$_pg_b" in ''|*[!0-9]*) _pg_b=4096 ;; esac
    	[ "$_pg_b" -ge 4096 ] && _pg_kb=$((_pg_b / 1024))
    fi
    } | LC_ALL=C awk -v self_pid="$$" -v htop_inst="$_htop_inst" -v pdir="$_pdir" -v pg_kb="$_pg_kb" '
    ...
    rss_kb = (fld[22] + 0) * pg_kb
    ```
  - **Impacto:** Métrica de RSS exata em ARM64 16K/64K; custo desprezível (0 forks quando `getconf` não existe no BusyBox, mantendo fallback `4`).

### Bloco 1.4: Fast-path de caches quentes (`root/usr/sbin/equipe-dashboard-control:L191-L260`) — Nota: C
- **O que faz e papel arquitetural:** Serve respostas em cache de `/tmp/ark-*-cache.json` dentro do TTL (`device-fingerprints` 120s, `device-stations|wifi-stations` 10s, `mwan-status-fast|mwan-status` 3s, `lan-status` 30s, `system-perf-status` 30s, `system-hardware-info` 30s, `doctor-status` direto) sem carregar `common.sh` nem módulos. Para `system-perf-status` e `system-hardware-info`, injeta contadores ao vivo (`conntrack_count`, `mem_avail_kb`, `usage_pct`) via `sed`.
- **Contrato / forma correta de chamar:** Invocado automaticamente para as ações listadas em L194–L214, salvo se `${ARK_ROOT}/tmp/ark_mock_stations.json` existir (L215). Respeita `ARK_ROOT` no caminho do cache (desativa cache de `lan-status` se `ARK_ROOT` estiver definido, L199–L203).
- **Chamadores reais e ordem:** Polling de alta frequência do SPA LuCI (`src/modules/lifecycle.js`, `telemetry.js`, `ark-theme.js` via `ark-theme-ro`).
- **Auditoria de engenharia:**
  - **Achado `L1-P0-105` (L233–L234 — JSON corrompido em `system-perf-status`):**
    `_ark_ma="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"`
    O comando `awk` sai com código `0` mesmo quando nenhuma linha casa `/MemAvailable:/`! Portanto o fallback `|| awk '/MemFree:/ ...'` **nunca executa**, `_ark_ma` fica vazio (`""`), e não há validação numérica (diferente de `_ark_cc` em L232). Em seguida L234 faz `sed -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$_ark_ma/"`, produzindo `"mem_avail_kb":,` — **JSON inválido** que quebra `JSON.parse()` no painel!
  - **Achado `L1-P1-102` (L236–L252 — corrida de escrita e crash aritmético em `system-hardware-info`):**
    1. L250 escreve `printf '%s\n' "$_ark_cstat" > "$_ark_stat_f"` **diretamente** (truncando `/tmp/ark-cpu-usage.prev` sem `mv` atômico). Com duas abas LuCI (ou `ark-theme.js` + `telemetry.js`) consultando simultaneamente, um leitor lê arquivo truncado/parcial;
    2. L241–L243 expande `_ark_dtot=$((_ark_ctot - _ark_ptot))` e `_ark_didle=$((_ark_cidle - _ark_pidle))` **sem validar** que `_ark_ctot`, `_ark_cidle`, `_ark_ptot` e `_ark_pidle` são inteiros não-vazios. Se `_ark_pstat` vier truncado/vazio (ex.: `""`), `_ark_ptot=""` e BusyBox `ash` aborta com erro de sintaxe aritmética!
    3. L231, L233 e L238 leem `/proc/sys/net/netfilter/nf_conntrack_count`, `/proc/meminfo` e `/proc/stat` sem prefixar `${ARK_ROOT}` (inconsistente com L47).
  - **Portabilidade `[ -nt ]` (L222):** `-nt` não é padronizado no POSIX `test`, mas **é suportado no BusyBox `test`** (`coreutils/test.c:L183`, `FILNT`) em todo OpenWrt 19.07–25.12 — funcionalmente seguro no alvo.
  - **Forks:** em cache quente, `system-perf-status` faz 3 forks (`date`, `awk`, `sed`) e `system-hardware-info` faz 3 forks (`date`, `awk`, `sed`), aceitável; `device-stations`/`mwan-status`/`lan-status` fazem apenas `date` + `cat` (2 forks).
  - **Symlink `/tmp`:** se um ator local plantar symlink em `/tmp/ark-cpu-usage.prev`, L250 sobrescreveria o alvo como root; usar escrita atômica via temp no mesmo diretório (`mktemp` ou `$$.tmp` + `mv`) ou subdiretório `0700` mitiga truncamento e symlink follow.
- **Confronto com upstream:** BusyBox `test.c` confirma `FILNT` (`https://raw.githubusercontent.com/mirror/busybox/master/coreutils/test.c`, L183, L217, L263); semântica de `awk` exit 0 sem match é padrão POSIX (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P0-105`, `L1-P1-102`):**
  - **Antes (`equipe-dashboard-control:L230-L252`):**
    ```sh
    _ark_ma="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
    sed -e "s/\"conntrack_count\":[0-9]*/\"conntrack_count\":$_ark_cc/" -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$_ark_ma/" "$_ark_cache.json" && exit 0
    ...
    read -r _ark_pstat < "$_ark_stat_f" 2>/dev/null || _ark_pstat='0 0'
    _ark_ptot="${_ark_pstat%% *}"; _ark_pidle="${_ark_pstat#* }"
    _ark_dtot=$((_ark_ctot - _ark_ptot)); _ark_didle=$((_ark_cidle - _ark_pidle))
    ...
    printf '%s\n' "$_ark_cstat" > "$_ark_stat_f" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    _ark_proc="${ARK_ROOT}/proc"; [ -d "$_ark_proc" ] || _ark_proc="/proc"
    _ark_ma="$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} END{print (a>0?a:(f>0?f:0))}' "$_ark_proc/meminfo" 2>/dev/null)"
    case "$_ark_ma" in ''|*[!0-9]*) _ark_ma=0 ;; esac
    sed -e "s/\"conntrack_count\":[0-9]*/\"conntrack_count\":$_ark_cc/" -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$_ark_ma/" "$_ark_cache.json" && exit 0
    ...
    read -r _ark_ptot _ark_pidle < "$_ark_stat_f" 2>/dev/null || { _ark_ptot=0; _ark_pidle=0; }
    case "${_ark_ctot:-}|${_ark_cidle:-}|${_ark_ptot:-}|${_ark_pidle:-}" in
    	*[!0-9\|]*|*||*) _ark_cpct=0 ;;
    	*)
    		_ark_dtot=$((_ark_ctot - _ark_ptot)); _ark_didle=$((_ark_cidle - _ark_pidle))
    		if [ "$_ark_dtot" -gt 0 ]; then
    			_ark_dused=$((_ark_dtot - _ark_didle))
    			[ "$_ark_dused" -lt 0 ] && _ark_dused=0
    			_ark_cpct=$(( (_ark_dused * 100) / _ark_dtot ))
    		fi
    		;;
    esac
    printf '%s\n' "$_ark_cstat" > "${_ark_stat_f}.$$.tmp" 2>/dev/null && mv -f "${_ark_stat_f}.$$.tmp" "$_ark_stat_f" 2>/dev/null || rm -f "${_ark_stat_f}.$$.tmp" 2>/dev/null
    ```
  - **Impacto:** Elimina corrupção de JSON, elimina corrida de truncamento/crash aritmético em polling paralelo, reduz 1 fork potencial no fallback de `meminfo` e unifica `ARK_ROOT`.

### Bloco 1.5: Carregamento de bibliotecas, `ark_mutation.lock` e Dispatcher de 13 ramos (`root/usr/sbin/equipe-dashboard-control:L262-L347`) — Nota: B
- **O que faz e papel arquitetural:** Carrega `common.sh`, `logging.sh` e `validation.sh`, adquire `ark_mutation.lock` para ações não-readonly (com `trap` em `EXIT INT TERM HUP`), despacha `$action` (`$1`) para um dos 13 módulos sob `${ARK_LIB_DIR}/modules/*.sh` e libera o lock (invalidando caches) no encerramento.
- **Mapeamento completo dos 13 ramos do dispatcher (`L280-L343`):**
  Verificação exaustiva executada contra todos os 13 `handle_*()` em `root/usr/lib/ark/modules/*.sh`: **0 ações órfãs ou sombreadas por precedência de padrão (`Misrouted/unreachable: 0`)**.

  | # | Linhas | Padrão `case "$action"` | Módulo carregado | Ações atendidas no módulo (`handle_*`) | Precedência crítica |
  |---:|---|---|---|---|---|
  | 1 | L281–289 | `audit-system\|ark-doctor\|doctor-*` | `modules/doctor.sh` (`handle_doctor`) | `doctor-status\|status`, `doctor-log\|log`, `doctor-run\|run`, `doctor-fix\|fix-run`, flags `--auto/--fix/--json` (`shift` aplicado só para `audit-system\|ark-doctor`) | Primeira posição |
  | 2 | L290–293 | `sqm-*\|irqbalance-*\|system-hardware-sqm-audit` | `modules/sqm.sh` (`handle_sqm`) | `sqm-toggle`, `sqm-engine-select`, `sqm-cake-ingress-mode`, `irqbalance-toggle`, `sqm-waveform-aplus`, `sqm-gaming-ports`, `sqm-packet-steering`, `sqm-save-v2`, `sqm-save`, `system-hardware-sqm-audit`, `sqm-apply-upload-only`, `sqm-autorate-toggle`, `sqm-autorate-step`, `sqm-resource-plan`, `sqm-autorate-status` | Antes de `system-hardware-*` (L322) |
  | 3 | L294–297 | `wan-*\|lan-*\|mwan*\|autowan-*\|system-network-mode-*\|pppoe-*\|ping-target-*\|ipv6-*\|sync-ipv6-firewall\|ensure_mwan3_ark_config` | `modules/network.sh` (`handle_network`) | `mwan-status-fast\|mwan-status`, `wan-save`, `lan-status`, `lan-igmp-toggle`, `lan-save`, `mwan`, `mwan-rule-add`, `mwan-rule-delete`, `mwan-rule-toggle`, `mwan-torrent-toggle`, `mwan3-toggle`, `mwan3-ensure\|ensure_mwan3_ark_config`, `autowan-toggle`, `autowan-policy-get`, `autowan-policy-set`, `autowan-can-convert`, `autowan-can-convert-wan`, `autowan-wan-to-lan`, `system-network-mode-get`, `system-network-mode-set`, `wan-probe-mtu`, `wan-optimize-status`, `wan-optimize-set`, `pppoe-profiles-list`, `pppoe-profile-save`, `pppoe-profile-delete`, `pppoe-xray`, `pppoe-log`, `ping-target-get`, `ping-target-set`, `sync-ipv6-firewall`, `ipv6-status`, `ipv6-mode-set`, `ipv6-relay-toggle`, `ipv6-device-toggle`, `ipv6-disable-full` | Específico |
  | 4 | L298–301 | `device-*\|satellite-*\|wifi-stations\|wifi-mesh-satellite-sync-leases\|setup-fingerprint-hook\|setup-dhcp-fingerprint\|rename\|flush-stale-leases\|speedtest-*\|reboot-*` | `modules/devices.sh` (`handle_devices`) | `device-fingerprints`, `device-sync-master-leases\|satellite-sync-leases\|wifi-mesh-satellite-sync-leases`, `device-fingerprint-setup\|device-fingerprints-setup\|setup-fingerprint-hook\|setup-dhcp-fingerprint`, `speedtest-start`, `speedtest-status`, `speedtest-result`, `speedtest-apply`, `rename`, `device-reserve-secondary`, `device-reserve-quick\|device-reserve-iot`, `device-status`, `device-limits-list`, `device-limits-apply`, `device-save`, `reboot-prepare`, `reboot-confirm`, `flush-stale-leases`, `device-stations\|wifi-stations` | Antes de `wifi*` (L302) |
  | 5 | L302–305 | `wifi*\|channels\|country` | `modules/wifi.sh` (`handle_wifi`) | `wifi`, `wifi-toggle`, `wifi-settings`, `wifi-add`, `wifi-delete`, `channels`, `wifi-width`, `wifi-txpower\|wifi-txpower-set`, `wifi-iot-optimize`, `wifi-dfs-optimize`, `wifi-maxpower-toggle`, `wifi-wed-toggle`, `wifi-wps-status`, `wifi-wps-toggle`, `wifi-wps-pbc`, `wifi-roaming-status`, `wifi-roaming-toggle`, `wifi-usteer-toggle`, `wifi-txbalance-toggle`, `wifi-mesh-pair-open`, `wifi-mesh-set`, `wifi-mesh-cleanup\|wifi-cleanup-mesh`, `wifi-mesh-satellite-discover`, `wifi-mesh-satellite-pull-master`, `wifi-mesh-satellite-apply`, `wifi-mesh-satellite-revert`, `wifi-wifi6-status`, `wifi-wifi6-toggle`, `country`, `wifi-enhancer-status`, `wifi-enhancer-upgrade`, `wifi-mlo-status`, `wifi-mlo-toggle` | Após `wifi-stations` e `wifi-mesh-satellite-sync-leases` |
  | 6 | L306–309 | `starlink-*` | `modules/starlink.sh` (`handle_starlink`) | `starlink-telemetry`, `starlink-public-list`, `starlink-setup-ports`, `starlink-active-wan-get`, `starlink-active-wan-set`, `starlink-public-toggle`, `starlink-telemetry-status`, `starlink-telemetry-toggle`, `starlink-always-show-toggle`, `starlink-telemetry-config-get`, `starlink-telemetry-config-set`, `starlink-telemetry-send-test`, `starlink-telemetry-test-status`, `starlink-telemetry-flush` | Específico |
  | 7 | L310–313 | `speedify*\|rpc-disconnect-test` | `modules/speedify.sh` (`handle_speedify`) | `speedify-bypass-service`, `speedify-bypass-master`, `speedify-adapter-priority`, `speedify-adapter-rate`, `speedify-status`, `rpc-disconnect-test`, `speedify-install`, `speedify-install-mode`, `speedify-save-config`, `speedify-prepare`, `speedify-autostart`, `speedify-power`, `speedify-uninstall`, `speedify-autostart-run`, `speedify-pairing`, `speedify-user`, `speedify`, `speedify-connect\|speedify-disconnect` | Específico |
  | 8 | L314–317 | `zerotier*\|wireguard*` | `modules/vpn.sh` (`handle_vpn`) | `zerotier-status`, `zerotier-enable`, `zerotier-disable`, `zerotier-prepare-firewall`, `zerotier-configure-access`, `zerotier-join`, `zerotier-leave`, `zerotier-autostart-toggle`, `wireguard-status`, `wireguard-server-setup`, `wireguard-enable`, `wireguard-disable`, `wireguard-autostart-toggle`, `wireguard-peer-add`, `wireguard-peer-delete`, `wireguard-peer-qr`, `wireguard-client-import`, `wireguard-client-access-set`, `wireguard-client-conf-get`, `wireguard-client-status`, `wireguard-client-toggle`, `wireguard-client-delete` | Específico |
  | 9 | L318–321 | `adblock*\|sso-login\|uninstall` | `modules/adblock.sh` (`handle_adblock`) | `adblock-sso-login\|sso-login`, `adblock-status`, `adblock-enable`, `adblock-configure`, `adblock-blacklist`, `adblock-blacklist-sync`, `adblock-whitelist-sync`, `adblock-whitelist`, `adblock-disable`, `adblock-uninstall\|uninstall`, `adblock-toggle` | Específico |
  | 10 | L322–325 | `system-perf*\|system-processes*\|ram-purge-now\|dmz*\|upnp-*\|nat-*\|zram-*\|dns-turbo*\|network-capacity*\|system-memory-purge\|system-storage-purge\|fast-targets\|https-redirect\|asu-check-*\|cleanup-orphan-leds\|get-led-*\|set-led-*\|led-*\|update-led-alert\|update-wan-led\|system-hardware-*\|hardware-tune\|transmission-*\|safe-storage-reboot\|ntp-*\|time-*\|clock-*` | `modules/system.sh` (`handle_system`) | `system-perf-status`, `system-perf-save`, `ram-purge-now`, `dmz-status`, `dmz-set`, `upnp-status`, `upnp-toggle`, `upnp-save`, `upnp-delete-lease`, `upnp-clear-leases`, `upnp-restart`, `nat-status`, `nat-fullcone-set`, `nat-stun-probe`, `zram-status`, `zram-toggle`, `dns-turbo-status`, `dns-turbo-save`, `dns-turbo-doh`, `dns-turbo-benchmark`, `network-capacity-status`, `network-capacity-save`, `system-processes-telemetry`, `system-memory-purge`, `system-storage-purge`, `hardware-tune`, `fast-targets`, `https-redirect`, `asu-check-status`, `asu-check-toggle`, `cleanup-orphan-leds`, `get-led-hardware-info`, `set-led-preset`, `set-led-rgb-color\|set-led-color`, `get-led-status`, `led-detect-topology`, `led-calibrate-curves`, `set-led-effect`, `set-led-speed`, `system-hardware-info`, `system-hardware-auto-tune`, `update-led-alert`, `update-wan-led`, `transmission-harden`, `transmission-audit`, `safe-storage-reboot`, `ntp-status`, `ntp-sync-browser`, `ntp-configure-smart`, `ntp-intercept-toggle`, `time-save-clock\|clock-save` | Antes de `cleanup-*` (L326) |
  | 11 | L326–329 | `ez-setup-*\|features\|feature-*\|self-update-*\|manual-update-*\|cleanup-*\|theme\|language\|title\|profile\|appearance\|card-state-*\|post-upgrade-hygiene` | `modules/ezsetup.sh` (`handle_ezsetup`) | `ez-setup-status`, `ez-setup-reset`, `ez-setup-save`, `ez-setup-apply`, `ez-setup-install-modules`, `ez-setup-install-status`, `ez-setup-install-log`, `ez-setup-install-stage`, `features`, `self-update-check`, `self-update-status`, `self-update-log`, `self-update-start`, `manual-update-start`, `language`, `title`, `profile`, `appearance`, `feature-hide`, `feature-toggle`, `feature-remove`, `feature-dev-mode`, `feature-menu-policy`, `feature-enforce-policies`, `post-upgrade-hygiene`, `feature-install`, `feature-install-status`, `feature-install-log`, `feature-install-missing`, `feature-install-missing-status`, `feature-install-missing-log`, `feature-install-missing-stage`, `cleanup-status`, `cleanup-apply`, `theme`, `card-state-save`, `card-state-get` | Após `cleanup-orphan-leds` |
  | 12 | L330–333 | `ksmbd-*\|wol-*` | `modules/storage_wol.sh` (`handle_storage_wol`) | `ksmbd-toggle`, `ksmbd-status`, `ksmbd-control`, `ksmbd-config-save`, `ksmbd-interface-access`, `ksmbd-user-action`, `ksmbd-disk-action`, `wol-status`, `wol-wake`, `wol-target-save`, `wol-target-delete` | Específico |
  | 13 | L334–337 | `netwatch-*` | `modules/netwatch.sh` (`handle_netwatch`) | `netwatch-status`, `netwatch-history`, `netwatch-config-set`, `netwatch-start`, `netwatch-stop`, `netwatch-probe-once`, `netwatch-clear`, `netwatch-export`, `netwatch-flush` | Específico |
  | `*` | L338–342 | `*` | erro | Imprime `"Comando desconhecido: $action"` em stderr e sai `1` | Fallback |

- **Contrato / forma correta de chamar:** `equipe-dashboard-control <action> [args...]`. Requer `common.sh`, `logging.sh`, `validation.sh` e o módulo correspondente em `${ARK_LIB_DIR}/modules/`. Para ações mutantes, adquire `ark_mutation.lock` (reentrante se `ARK_MUTATION_LOCK_HELD=1` com `ARK_MUTATION_LOCK_PID` vivo) e libera ao sair. Exit code = exit code do handler (ou `1` em lock timeout / comando desconhecido; `130` em `INT/TERM/HUP`).
- **Chamadores reais e ordem:** Mesmo conjunto do Bloco 1.1; reentrada usada por `common.sh:L709,L711` (`feature-toggle`) e `ezsetup.sh:L698`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-101` (classificação read-only vs mutação e invalidação de cache em comando inválido):**
    1. Ações puramente read-only de polling (`ez-setup-install-stage` em `ezsetup.sh:L1851`, `feature-install-missing-stage` em `ezsetup.sh:L2717`, `wan-probe-mtu` em `network.sh:L1932`, e `adblock-blacklist`/`adblock-whitelist` sem `$2` em `adblock.sh:L1597,L1611`) **não** casam em `ark_is_readonly_action()` (`common.sh:L3442-L3477`). Consequência: cada poll de progresso durante instalação tenta adquirir `ark_mutation.lock` (falhando após 12 s se houver mutação ativa) e dispara `ark_invalidate_caches()` ao sair;
    2. Comandos desconhecidos (`*` L338–L341) adquirem `ark_mutation.lock` em L272 **antes** de validar se `$action` é reconhecido e, ao liberar em L339, executam `ark_invalidate_caches()`, permitindo cache thrashing gratuito;
    3. Inversamente, ações que **mutam Flash/UCI/serviços** estão marcadas como read-only em `ark_is_readonly_action()`: `led-calibrate-curves` (`led.sh:L155-L180` desabilita `/etc/init.d/ledd` e habilita `/etc/init.d/ark-port-ledd` em `/etc/rc.d`), e `update-wan-led` (`led.sh:L674-L675` em modo `rainbow` no AW21018 chama `ark_led_start_rainbow` -> `uci commit system` 2x sem lock!).
  - **Achado `L1-P1-108` (L264):** carrega `logging.sh` em toda invocação não-fast-path, embora nenhuma das 5 funções de `logging.sh` seja chamada em todo o repositório.
  - **Concorrência / `SIGKILL`:** L276–L277 instala `trap` corretamente para `EXIT INT TERM HUP`, mas sob `rpcd` timeout (`SIGKILL` em `rpcd/file.c:L971`), o trap não executa e o lock depende da recuperação por PID morto em `ark_try_lock_dir()` (`common.sh:L3480-L3503`).
  - **Quoting / injeção:** `"$@"` é sempre citado ao repassar para `handle_*`; nenhum `eval` no dispatcher.
- **Confronto com upstream:** `rpcd` `file.c:L965-L973,L1052-L1053,L1172` (`https://raw.githubusercontent.com/openwrt/rpcd/master/file.c`); BusyBox `ash.c` `exitshell()` (`https://raw.githubusercontent.com/mirror/busybox/master/shell/ash.c`, L14470–L14500) confirma execução de `trap[0]` (`EXIT`) em saídas normais e `exit` dentro de traps de sinal.
- **Sugestão (`L1-P1-101`):**
  - **Antes (`equipe-dashboard-control:L270-L278,L338-L342` e `common.sh:L3462-L3475`):**
    ```sh
    if ! ark_mutation_lock_is_held && ! ark_is_readonly_action "$@"; then
    	ark_acquire_mutation_lock "$action" || exit 1
    ...
    	*)
    		[ "$_ark_has_mut_lock" = "1" ] && ark_release_mutation_lock
    		echo "Comando desconhecido: $action" >&2
    		exit 1
    		;;
    ```
  - **Depois:** Validar `$action` (ou separar `ark_release_mutation_lock --no-invalidate` no ramo `*)`), adicionar `*-stage|wan-probe-mtu` (e `adblock-blacklist|adblock-whitelist` quando `$# -lt 2`) em `ark_is_readonly_action()`, e remover `led-calibrate-curves` de `ark_is_readonly_action()` (além de corrigir `ark_led_update_wan_status()` para não commitar UCI).
  - **Impacto:** Elimina bloqueios de 12 s no polling de instalação, elimina invalidação espúria de cache e protege mutações de `/etc/rc.d` sob `ark_mutation.lock`.

---

## 2. `root/usr/sbin/ark-doctor`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script completo)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-doctor
# Saída: 0 linhas.
```

### Script `root/usr/sbin/ark-doctor` (`root/usr/sbin/ark-doctor:L1-L6`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper executável mínimo que delega `ark-doctor [args...]` para `/usr/sbin/equipe-dashboard-control ark-doctor [args...]` via `exec` (substituindo o processo sem fork extra).
- **Contrato / forma correta de chamar:** `/usr/sbin/ark-doctor [--auto|--fix|--json|status|log|run|fix-run]`. Sem `source` prévio. Exit code herdado de `equipe-dashboard-control`.
- **Chamadores reais e ordem:** `root/etc/hotplug.d/firewall/99-ark-doctor:L6` (`--auto`), `root/etc/hotplug.d/iface/99-ark-doctor:L9` (`--auto`), `root/etc/hotplug.d/net/99-ark-doctor:L8` (`--auto`), cron em `root/etc/uci-defaults/99-ark-router-doctor:L9` (`--auto`), uso interativo SSH.
- **Auditoria de engenharia:** POSIX puro; quoting de `"$@"` correto; `exec` evita um processo `sh` ocioso na árvore. **Achado menor (`L1-P2-102`):** ignora `${ARK_ROOT}`, fixando `/usr/sbin/equipe-dashboard-control` (diferente de `ark-theme-ro`), dificultando testes isolados que invoquem `${ARK_ROOT}/usr/sbin/ark-doctor`; ademais, o `if [ $# -gt 0 ]` em L2–L6 é redundante em POSIX `sh` pois `"$@"` expande para zero argumentos quando `$# -eq 0`.
- **Confronto com upstream:** POSIX.1-2017 §2.5.2 define `"$@"` com 0 parâmetros posicionais como zero campos (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P2-102`):**
  - **Antes (`root/usr/sbin/ark-doctor:L2-L6`):**
    ```sh
    if [ $# -gt 0 ]; then
    	exec /usr/sbin/equipe-dashboard-control ark-doctor "$@"
    else
    	exec /usr/sbin/equipe-dashboard-control ark-doctor
    fi
    ```
  - **Depois:**
    ```sh
    exec "${ARK_ROOT:-}/usr/sbin/equipe-dashboard-control" ark-doctor "$@"
    ```
  - **Impacto:** Simplifica o wrapper e respeita `${ARK_ROOT}` em testes sem custo de runtime.

---

## 3. `root/usr/libexec/ark-theme-ro`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script completo)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/libexec/ark-theme-ro
# Saída: 0 linhas.
```

### Script `root/usr/libexec/ark-theme-ro` (`root/usr/libexec/ark-theme-ro:L1-L16`) — Nota: A
- **O que faz e papel arquitetural:** Fronteira de segurança (P0-SEC-02) exposta no bloco `read` da ACL `luci-access` (`root/usr/share/rpcd/acl.d/ark-theme.json:L6`), restringindo chamadas LuCI somente-leitura do tema a uma allowlist explícita de 3 ações de telemetria (`system-processes-telemetry`, `system-hardware-info`, `get-led-hardware-info`) e descartando quaisquer argumentos adicionais (`$2..$N`).
- **Contrato / forma correta de chamar:** `/usr/libexec/ark-theme-ro <system-processes-telemetry|system-hardware-info|get-led-hardware-info>`. Rejeita qualquer outra ação com mensagem em `stderr` e exit `1`.
- **Chamadores reais e ordem:** `root/www/luci-static/ark/ark-theme.js:L1861` (`system-processes-telemetry`), `L2266` (`system-hardware-info`), `L3432` e `L3457` (`get-led-hardware-info`), todos passando exatamente 1 argumento — 100% aderente ao contrato.
- **Auditoria de engenharia:**
  - **Segurança (`rpcd`):** `exec /usr/sbin/equipe-dashboard-control "$1"` descarta `$2..$N` (impedindo contrabando de parâmetros) e `rpcd/file.c:L1052-L1053` rejeita qualquer tabela `env` quando `sid` está presente (`UBUS_STATUS_PERMISSION_DENIED`), portanto um usuário remoto `luci-access` **não** consegue injetar `ARK_ROOT` via `file.exec`.
  - **Achado `L1-P2-103` (L6–L8 — defesa em profundidade):** Apesar da barreira do `rpcd`, um wrapper de privilégio em `/usr/libexec/ark-theme-ro` não deveria confiar em `${ARK_ROOT}` para selecionar qual executável rodar via `exec` em produção (se algum serviço local futuro ou proxy sem `sid` repassar ambiente, `ARK_ROOT` redireciona o `exec` para binário arbitrário), nem aceitar silenciosamente argumentos extras (`$# -ne 1`). Também deve fixar `PATH="/usr/sbin:/usr/bin:/sbin:/bin"`.
- **Confronto com upstream:** Verificado em `openwrt/rpcd` `file.c:L1052-L1088` (`https://raw.githubusercontent.com/openwrt/rpcd/master/file.c`): `if (sid && env) return UBUS_STATUS_PERMISSION_DENIED;`, e a checagem ACL por `cmdstr` em L1066–L1088 concatena argumentos com espaço, tornando um wrapper `libexec` com `case "$1"` mais seguro que ACL por string de argumentos.
- **Sugestão (`L1-P2-103`):**
  - **Antes (`root/usr/libexec/ark-theme-ro:L5-L10`):**
    ```sh
    case "${1:-}" in
    	system-processes-telemetry|system-hardware-info|get-led-hardware-info)
    		if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" ]; then
    			exec "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" "$1"
    		fi
    		exec /usr/sbin/equipe-dashboard-control "$1"
    		;;
    ```
  - **Depois:**
    ```sh
    [ "$#" -eq 1 ] || { echo "Forbidden: expected exactly 1 action" >&2; exit 1; }
    case "$1" in
    	system-processes-telemetry|system-hardware-info|get-led-hardware-info)
    		if [ "$(id -u 2>/dev/null || echo 0)" != "0" ] && [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" ]; then
    			exec "${ARK_ROOT}/usr/sbin/equipe-dashboard-control" "$1"
    		fi
    		PATH="/usr/sbin:/usr/bin:/sbin:/bin" exec /usr/sbin/equipe-dashboard-control "$1"
    		;;
    ```
  - **Impacto:** Mantém testabilidade não-root com `ARK_ROOT` e endurece a fronteira de execução como `root`.

---

## 4. `root/usr/lib/ark/logging.sh`

`Funções encontradas: 5 | Funções auditadas: 5/5`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/logging.sh
# 8:ark_mask_sensitive() {
# 15:ark_log() {
# 21:ark_warn() {
# 28:ark_err() {
# 35:ark_audit() {
```

**Observação estrutural (`L1-P1-108`):** O arquivo possui include-guard (`_ARK_LOGGING_SH_LOADED`, L5–L6) e é carregado em **toda** execução não-fast-path de `equipe-dashboard-control:L264`, porém a busca `rg -n '\b(ark_mask_sensitive|ark_log|ark_warn|ark_err|ark_audit)\b' root/ src/ --glob '!overview.js'` retorna **0 chamadores externos** — toda a biblioteca é atualmente código morto.

### `ark_mask_sensitive()` (`root/usr/lib/ark/logging.sh:L8-L13`) — Nota: C
- **O que faz e papel arquitetural:** Filtro `stdin -> stdout` para mascarar credenciais (`password`, `key`, `token`, `auth`, `secret`, `preshared_key`, `pass`, `wifi_key`, `loid_pass`, `gpon_sn`) e os últimos 3 octetos de endereços MAC antes de enviar mensagens ao syslog/stderr.
- **Contrato / forma correta de chamar:** Pipeline `printf '%s' "$msg" | ark_mask_sensitive`. Sem argumentos nem locks. Saída sanitizada em `stdout`.
- **Chamadores reais e ordem:** Apenas internos no próprio `logging.sh` (`L17`, `L23`, `L30`, `L39`).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-108` (bypass de mascaramento):** A regex `s/(password|...|wifi_key)[=:][[:space:]]*[^ ,;"]+/\1=[REDACTED]/gI` (L10 e L12) **não mascara**:
    1. Pares JSON (`{"password": "segredo"}`, `{"token":"abc"}`), porque há `"` entre a chave e `:`;
    2. Valores entre aspas simples ou duplas (`password="meu segredo"`, `token='xyz'`), porque o primeiro caractere após `=` é `"` (excluído por `[^ ,;"]+`, fazendo o match falhar completamente em `password="abc"`) ou `'` (não tratado se houver espaço dentro das aspas);
    3. Chaves com prefixo como `resend_api_key`, `smtp_pass`, `warp_privkey`, `cluster_token` até casam parcialmente no sufixo (`key`, `pass`, `token`), mas falham quando o valor está entre aspas (`smtp_pass='1234'` -> expõe se houver espaços ou falha em JSON `"smtp_pass":"1234"`).
  - Custo: 1 fork de `sed` por linha de log.
- **Confronto com upstream:** Flag `I` (`REG_ICASE`) e `-E` são suportados no BusyBox `sed` (`https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c`, L497–L500: `case 'i': case 'I': cflags |= REG_ICASE;`) e `CONFIG_BUSYBOX_DEFAULT_SED=y` em OpenWrt 19.07–25.12 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`, L1067).
- **Sugestão (`L1-P1-108`):**
  - **Antes (`root/usr/lib/ark/logging.sh:L9-L12`):**
    ```sh
    sed -E \
    	-e 's/(password|key|token|auth|secret|preshared_key|pass|wifi_key)[=:][[:space:]]*[^ ,;"]+/\1=[REDACTED]/gI' \
    	-e 's/([0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}):[0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}/\1:**:**:**/g' \
    	-e 's/(loid_pass|gpon_sn)[=:][[:space:]]*[^ ,;"]+/\1=[REDACTED]/gI'
    ```
  - **Depois:**
    ```sh
    sed -E \
    	-e 's/("?(password|preshared_key|wifi_key|api_key|privkey|key|token|auth|secret|pass|loid_pass|gpon_sn)"?[[:space:]]*[=:][[:space:]]*)("[^"]*"|'\''[^'\'']*'\''|[^[:space:],;}"'\'']+)/\1[REDACTED]/gI' \
    	-e 's/([0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}):[0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}/\1:**:**:**/g'
    ```
  - **Impacto:** Passa a mascarar valores JSON e valores entre aspas duplas/simples em 1 única expressão `sed`.

### `ark_log()` (`root/usr/lib/ark/logging.sh:L15-L19`) — Nota: B
- **O que faz e papel arquitetural:** Envia mensagem sanitizada ao syslog (`logger -t "ark-router[$$]" -p user.info`).
- **Contrato / forma correta de chamar:** `ark_log <mensagem...>`. Não exige lock. Exit `0`.
- **Chamadores reais e ordem:** Nenhum chamador no repositório (`L1-P1-108`).
- **Auditoria de engenharia:** POSIX/ash compatível (`local _msg`); usa `logger ... "$_msg"` — **detalhe de segurança**: sem `--` antes de `"$_msg"`, uma mensagem iniciada por `-` (ex.: `ark_log "-s foo"`) é interpretada como opção pelo `logger`! Além disso, 2 forks (`sed` + `logger`) por log.
- **Confronto com upstream:** BusyBox `logger` e POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`) tratam `--` como fim de opções.
- **Sugestão (`L1-P1-108`):**
  - **Antes (`root/usr/lib/ark/logging.sh:L18`):** `logger -t "ark-router[$$]" -p user.info "$_msg" 2>/dev/null || true`
  - **Depois:** `logger -t "ark-router[$$]" -p user.info -- "$_msg" 2>/dev/null || true` (e carregar `logging.sh` sob demanda se continuar sem chamadores).
  - **Impacto:** Impede interpretação de mensagem iniciada por `-` como flag do `logger`.

### `ark_warn()` (`root/usr/lib/ark/logging.sh:L21-L26`) — Nota: B
- **O que faz e papel arquitetural:** Registra aviso sanitizado em syslog (`user.warning`) e imprime `[AVISO] ...` em `stderr`.
- **Contrato / forma correta de chamar:** `ark_warn <mensagem...>`. Exit `0`.
- **Chamadores reais e ordem:** Nenhum chamador no repositório (`L1-P1-108`).
- **Auditoria de engenharia:** Mesma ausência de `--` em `logger` (`L24`) e herda a falha de mascaramento de `ark_mask_sensitive()`. `printf '[AVISO] %s\n' "$_msg" >&2` é seguro contra format-string e caracteres `-`.
- **Confronto com upstream:** POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P1-108`):**
  - **Antes (`root/usr/lib/ark/logging.sh:L24`):** `logger -t "ark-router[$$]" -p user.warning "$_msg" 2>/dev/null || true`
  - **Depois:** `logger -t "ark-router[$$]" -p user.warning -- "$_msg" 2>/dev/null || true`
  - **Impacto:** Protege `logger` contra option injection.

### `ark_err()` (`root/usr/lib/ark/logging.sh:L28-L33`) — Nota: B
- **O que faz e papel arquitetural:** Registra erro sanitizado em syslog (`user.err`) e imprime `[ERRO] ...` em `stderr`.
- **Contrato / forma correta de chamar:** `ark_err <mensagem...>`. Exit `0`.
- **Chamadores reais e ordem:** Nenhum chamador no repositório (`L1-P1-108`).
- **Auditoria de engenharia:** Mesma ausência de `--` em `logger` (`L31`) e herda falha de mascaramento de `ark_mask_sensitive()`. `printf` seguro.
- **Confronto com upstream:** POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P1-108`):**
  - **Antes (`root/usr/lib/ark/logging.sh:L31`):** `logger -t "ark-router[$$]" -p user.err "$_msg" 2>/dev/null || true`
  - **Depois:** `logger -t "ark-router[$$]" -p user.err -- "$_msg" 2>/dev/null || true`
  - **Impacto:** Protege `logger` contra option injection.

### `ark_audit()` (`root/usr/lib/ark/logging.sh:L35-L41`) — Nota: C
- **O que faz e papel arquitetural:** Registra trilha de auditoria sanitizada em syslog (`ark-audit[$$]`, prioridade `user.notice`) com nível customizado (`$1`, default `INFO`).
- **Contrato / forma correta de chamar:** `ark_audit <nivel> <mensagem...>`.
- **Chamadores reais e ordem:** Nenhum chamador no repositório (`L1-P1-108`).
- **Auditoria de engenharia:**
  - **Bug em L38:** `shift` sem guarda `[ "$#" -gt 0 ]`. Se `ark_audit` for chamada sem argumentos (apesar de L37 prover default `${1:-INFO}`!), `shift` falha com retorno `1` (no BusyBox `ash.c:L11541`, `if (n > shellparam.nparam) return 1;` — e em shells POSIX estritos sob `set -e` ou special-builtin error, aborta o script inteiro!).
  - Também omite `--` no `logger` (`L40`, amenizado pelo prefixo `"[$_level] "`, mas boa prática).
- **Confronto com upstream:** BusyBox `shell/ash.c` `shiftcmd()` (`https://raw.githubusercontent.com/mirror/busybox/master/shell/ash.c`, L11531–L11542) retorna erro `1` quando `n > shellparam.nparam`; POSIX.1-2017 §2.8.1 define que erro em *special built-in* (`shift`) em shell não-interativo pode causar saída imediata do shell (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P1-108`):**
  - **Antes (`root/usr/lib/ark/logging.sh:L37-L40`):**
    ```sh
    _level="${1:-INFO}"
    shift
    _msg="$(printf '%s' "$*" | ark_mask_sensitive)"
    logger -t "ark-audit[$$]" -p user.notice "[$_level] $_msg" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    _level="${1:-INFO}"
    [ "$#" -gt 0 ] && shift
    _msg="$(printf '%s' "$*" | ark_mask_sensitive)"
    logger -t "ark-audit[$$]" -p user.notice -- "[$_level] $_msg" 2>/dev/null || true
    ```
  - **Impacto:** Evita erro/abrupt exit ao chamar `ark_audit` sem argumentos e protege `logger`.

---

## 5. `root/usr/lib/ark/validation.sh`

`Funções encontradas: 19 | Funções auditadas: 19/19`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/validation.sh
# 8:valid_mac, 12:valid_mac_anycase, 16:device_suffix, 20:valid_ipv4, 24:valid_ipv6,
# 28:valid_ip, 32:ipv4_prefix24, 36:ipv4_host, 40:valid_lan_dhcp_range, 56:lan_dhcp_dns_values,
# 65:validate_dns_list, 80:valid_plain, 90:valid_cidr4_or_ipv4, 105:valid_cidr6_or_ipv6,
# 120:valid_wifi_password, 126:valid_ssid, 132:valid_uint_range, 137:valid_sqm_rate, 141:valid_net_device
```

> **Achado transversal crítico (`L1-P0-103`) — Bypass de validação por injeção de `\n` (newline):**
> Em `validation.sh`, as funções `valid_mac()`, `valid_mac_anycase()`, `valid_ipv4()`, `valid_ipv6()`, `valid_ip()`, `valid_cidr4_or_ipv4()`, `valid_cidr6_or_ipv6()` e `valid_uint_range()` validam `$1` alimentando `grep -Eq '^...$'` ou `awk '... exit 0'`. Como `grep` avalia **cada linha independentemente** (retornando `0` se **qualquer** linha casar `^...$`) e `valid_ipv4()` executa `exit 0` logo na 1ª linha válida, qualquer argumento RPC/LuCI no formato `"<valor_valido>\n<payload_arbitrario>"` **passa na validação com exit code `0`**! Exemplo reproduzível em BusyBox `ash`:
> `valid_ipv4 "$(printf '192.168.1.1\n;id')"` -> **`0` (VÁLIDO!)**;
> `valid_mac "$(printf 'AA:BB:CC:DD:EE:FF\noption x y')"` -> **`0` (VÁLIDO!)**;
> `valid_ipv6 "$(printf '2001:db8::1\nmalicious')"` -> **`0` (VÁLIDO!)**.
> A solução canônica e sem fork (0 processos externos!) é rejeitar `\n`/`\r` (usando `_ARK_VAL_LF`/`_ARK_VAL_CR` já definidos em L76–L78, movendo-os para o topo do arquivo!) e, sempre que possível, validar com `case` puro em BusyBox `ash`, eliminando dezenas de forks de `grep`/`awk` por chamada RPC!

### `valid_mac()` (`root/usr/lib/ark/validation.sh:L8-L10`) — Nota: D
- **O que faz e papel arquitetural:** Valida endereço MAC em maiúsculas no formato `XX:XX:XX:XX:XX:XX`.
- **Contrato / forma correta de chamar:** `valid_mac "$mac"`. Retorna `0` se válido, `1` caso contrário. Sem locks.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1746`, `system.sh:L201`, `devices.sh:L1865,L1902,L1932,L2020`. Todos passam 1 argumento (`$mac`).
- **Auditoria de engenharia:**
  - **Achado `L1-P0-103`:** `printf '%s' "$1" | grep -Eq '^([0-9A-F]{2}:){5}[0-9A-F]{2}$'` aceita `"AA:BB:CC:DD:EE:FF\ninjected"` porque `grep` casa a linha 1 e retorna `0`.
  - Fork desnecessário de `grep` em cada chamada (pode ser feito em `case` puro com 0 forks).
- **Confronto com upstream:** POSIX `grep -E` opera linha-a-linha (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L8-L10`):**
    ```sh
    valid_mac() {
    	printf '%s' "$1" | grep -Eq '^([0-9A-F]{2}:){5}[0-9A-F]{2}$'
    }
    ```
  - **Depois:**
    ```sh
    valid_mac() {
    	case "$1" in
    		[0-9A-F][0-9A-F]:[0-9A-F][0-9A-F]:[0-9A-F][0-9A-F]:[0-9A-F][0-9A-F]:[0-9A-F][0-9A-F]:[0-9A-F][0-9A-F]) return 0 ;;
    		*) return 1 ;;
    	esac
    }
    ```
  - **Impacto:** Elimina 100% o bypass de `\n` (em `case`, a string inteira deve casar exatamente 17 bytes) e reduz forks de 1 para 0.

### `valid_mac_anycase()` (`root/usr/lib/ark/validation.sh:L12-L14`) — Nota: D
- **O que faz e papel arquitetural:** Valida endereço MAC em maiúsculas ou minúsculas (`XX:XX:XX:XX:XX:XX`).
- **Contrato / forma correta de chamar:** `valid_mac_anycase "$mac"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `ezsetup.sh:L1469`, `network.sh:L577,L2556`, `storage_wol.sh:L802,L833,L861`. Todos passam 1 argumento.
- **Auditoria de engenharia:** **Achado `L1-P0-103`:** exatamente o mesmo bypass por `\n` via `grep -Eq` (e 1 fork evitável).
- **Confronto com upstream:** POSIX `grep -E` opera linha-a-linha (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L12-L14`):**
    ```sh
    valid_mac_anycase() {
    	printf '%s' "$1" | grep -Eq '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$'
    }
    ```
  - **Depois:**
    ```sh
    valid_mac_anycase() {
    	case "$1" in
    		[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]:[0-9A-Fa-f][0-9A-Fa-f]) return 0 ;;
    		*) return 1 ;;
    	esac
    }
    ```
  - **Impacto:** Bloqueia bypass por `\n` e elimina 1 fork de `grep` por chamada.

### `device_suffix()` (`root/usr/lib/ark/validation.sh:L16-L18`) — Nota: A
- **O que faz e papel arquitetural:** Normaliza um endereço MAC em sufixo alfanumérico minúsculo de 12 hex chars (`aabbccddeeff`) para chaves UCI de dispositivos.
- **Contrato / forma correta de chamar:** `device_suffix "$mac"` (espera MAC já validado por `valid_mac*`). Escreve em `stdout`.
- **Chamadores reais e ordem:** `system.sh:L202`, `devices.sh:L1249,L1872,L1905,L1933,L2080`, `storage_wol.sh:L845,L863`. Em todos os pontos críticos, precedido por `valid_mac` / `valid_mac_anycase` (exceto `devices.sh:L1249`, onde vem de UCI/lease).
- **Auditoria de engenharia:** POSIX correto (`tr -d ':' | tr 'A-F' 'a-f'`), mas executa 2 forks (`tr` + `tr`). Em `storage_wol.sh:L845,L863` o sufixo minúsculo é usado como `dev_${suf}` enquanto `devices.sh:L2080` cria `device_$(printf '%s' "$mac" | tr -d ':')` em maiúsculas (dualidade documentada na ficha de `equipe_devices`).
- **Confronto com upstream:** POSIX `tr` compatível com BusyBox.
- **Sugestão:** Se `valid_mac*` já rodou, `printf '%s' "$1" | tr 'A-F' 'a-f' | tr -d ':'` continua válido; para reduzir 1 fork pode usar `awk '{gsub(/:/,""); printf "%s", tolower($0)}'` ou aceitar apenas `[0-9a-f]` com `tr -cd '0-9A-Fa-f' | tr 'A-F' 'a-f'` como defesa em profundidade.

### `valid_ipv4()` (`root/usr/lib/ark/validation.sh:L20-L22`) — Nota: D
- **O que faz e papel arquitetural:** Valida endereço IPv4 decimal pontuado (`a.b.c.d`, cada octeto `0..255`).
- **Contrato / forma correta de chamar:** `valid_ipv4 "$ip"`. Retorna `0` se válido, `1` caso contrário.
- **Chamadores reais e ordem:** 20+ pontos em `network_ipv6_mwan.sh:L939`, `network.sh:L163,L164,L565-L567,L572,L584,L2563`, `ezsetup.sh:L1459,L1473,L1481`, `storage_wol.sh:L837`, `wifi.sh:L2038`, `devices.sh:L1866,L1903,L2059,L2069`, e internamente em `valid_ip()`, `valid_lan_dhcp_range()`, `validate_dns_list()`, `valid_cidr4_or_ipv4()`.
- **Auditoria de engenharia:**
  - **Achado `L1-P0-103` (bypass de `\n` + octetos octais):**
    1. `awk -F. 'NF == 4 { ... exit 0 } { exit 1 }'` termina imediatamente com `exit 0` na **primeira linha** válida! Logo `"192.168.1.1\n; rm -rf /"` retorna `0` (válido)! Nota: em `network.sh:L565-L567` o chamador faz `tr -d ' ,;\t\r\n'` antes, mas em `ezsetup.sh:L1459,L1473,L1481`, `storage_wol.sh:L837`, `wifi.sh:L2038` e `devices.sh:L1866,L1903,L2069` o argumento RPC vai **direto** para `valid_ipv4()`!
    2. Aceita octetos com zeros à esquerda (`010.0.0.1`, `0177.0.0.1`): `awk` compara `010` como decimal `10`, mas `inet_aton(3)`/`ping`/ferramentas C interpretam `010` como **octal** (`8`) e `0177.0.0.1` como `127.0.0.1` — podendo inclusive burlar a proteção anti-loopback `grep -Eq '^127\.'` em `wifi.sh:L2038` (`valid_ipv4 "0177.0.0.1"` passa E não casa `^127\.`!!).
  - Fork de `awk` a cada validação (pode ser 100% shell builtin sem fork!).
- **Confronto com upstream:** `inet_aton(3)` (`https://man7.org/linux/man-pages/man3/inet_aton.3.html`) especifica que componentes iniciados por `0` são interpretados em base octal (SSRF/bypass clássico contra filtros `^127\.`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L20-L22`):**
    ```sh
    valid_ipv4() {
    	printf '%s\n' "$1" | awk -F. 'NF == 4 { for (i=1;i<=4;i++) if ($i !~ /^[0-9]+$/ || $i < 0 || $i > 255) exit 1; exit 0 } { exit 1 }'
    }
    ```
  - **Depois:**
    ```sh
    valid_ipv4() {
    	local _o1 _o2 _o3 _o4 _rest _o
    	case "$1" in ''|*[!0-9.]*|.*|*.|*..*) return 1 ;; esac
    	IFS=. read -r _o1 _o2 _o3 _o4 _rest <<EOF
    $1
    EOF
    	[ -n "$_o4" ] && [ -z "$_rest" ] || return 1
    	for _o in "$_o1" "$_o2" "$_o3" "$_o4"; do
    		case "$_o" in ''|0[0-9]*|*[!0-9]*) return 1 ;; esac
    		[ "$_o" -le 255 ] 2>/dev/null || return 1
    	done
    	return 0
    }
    ```
  - **Impacto:** Bloqueia injeção de `\n` (`*[!0-9.]*` rejeita `\n` imediatamente), bloqueia bypass octal `0177.0.0.1`, e reduz forks de 1 para 0.

### `valid_ipv6()` (`root/usr/lib/ark/validation.sh:L24-L26`) — Nota: D
- **O que faz e papel arquitetural:** Valida endereço IPv6 em representação textual.
- **Contrato / forma correta de chamar:** `valid_ipv6 "$ip6"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L847`, e indiretamente via `valid_ip()` e `valid_cidr6_or_ipv6()`.
- **Auditoria de engenharia:**
  - **Achado `L1-P0-103` (bypass de `\n` + regex excessivamente permissiva/incompleta):**
    1. `printf '%s' "$1" | grep -Eq '^([0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}$'` sofre do mesmo bypass multi-linha com `\n` (`"2001:db8::1\ninjected"` retorna `0`);
    2. Aceita strings completamente inválidas pela RFC 4291 §2.2: `:::` (três dois-pontos), `:::::::` (só dois-pontos), `1::2::3` (múltiplos `::`), `1:2:3` (apenas 3 hextetos sem `::`), `:1:2:3` (dois-pontos simples no início), `1:2:3:` (dois-pontos simples no fim);
    3. Rejeita endereços IPv4-mapped IPv6 válidos pela RFC 4291 §2.5.5.2 (ex.: `::ffff:192.0.2.1`).
- **Confronto com upstream:** RFC 4291 §2.2 (`https://www.rfc-editor.org/rfc/rfc4291.txt`) estabelece que `::` pode aparecer **no máximo uma vez**, um endereço completo sem `::` tem **exatamente 8** campos de 16 bits, e não pode começar/terminar com `:` isolado.
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L24-L26`):**
    ```sh
    valid_ipv6() {
    	printf '%s' "$1" | grep -Eq '^([0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}$'
    }
    ```
  - **Depois:**
    ```sh
    valid_ipv6() {
    	local s="$1" left right n_l=0 n_r=0 part
    	case "$s" in ''|*[!0-9a-fA-F:]*) return 1 ;; esac
    	case "$s" in *:::*) return 1 ;; *::*::*) return 1 ;; esac
    	case "$s" in :[!:]*) return 1 ;; *[!:]':') return 1 ;; esac
    	if [ "$s" = "::" ]; then return 0; fi
    	case "$s" in
    		*::*)
    			left="${s%%::*}"; right="${s#*::}"
    			if [ -n "$left" ]; then
    				IFS=:; for part in $left; do
    					case "$part" in ''|????*) [ "${#part}" -le 4 ] || { unset IFS; return 1; } ;; esac
    					[ -n "$part" ] || { unset IFS; return 1; }
    					n_l=$((n_l + 1))
    				done; unset IFS
    			fi
    			if [ -n "$right" ]; then
    				IFS=:; for part in $right; do
    					[ -n "$part" ] && [ "${#part}" -le 4 ] || { unset IFS; return 1; }
    					n_r=$((n_r + 1))
    				done; unset IFS
    			fi
    			[ $((n_l + n_r)) -le 7 ]
    			;;
    		*)
    			IFS=:; for part in $s; do
    				[ -n "$part" ] && [ "${#part}" -le 4 ] || { unset IFS; return 1; }
    				n_l=$((n_l + 1))
    			done; unset IFS
    			[ "$n_l" -eq 8 ]
    			;;
    	esac
    }
    ```
  - **Impacto:** Bloqueia `\n`, valida estritamente RFC 4291 §2.2 e reduz forks de 1 para 0 (se precisar IPv4-mapped `::ffff:a.b.c.d`, basta validar o último segmento com `valid_ipv4` contando como 2 grupos).

### `valid_ip()` (`root/usr/lib/ark/validation.sh:L28-L30`) — Nota: C
- **O que faz e papel arquitetural:** Valida se `$1` é um endereço IPv4 ou IPv6 válido, delegando a `valid_ipv4()` e `valid_ipv6()`.
- **Contrato / forma correta de chamar:** `valid_ip "$ip"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `adblock.sh:L1075,L1277`, `ezsetup.sh:L1463,L1485,L1501`, `system.sh:L90,L105,L1026,L1041,L1098,L1331,L1353`, `network.sh:L205`, `doctor.sh:L2876`, `netwatch.sh:L262`.
- **Auditoria de engenharia:** Herda integralmente o bypass de `\n` e as falhas de `valid_ipv4()` e `valid_ipv6()` (`L1-P0-103`). Corrige-se automaticamente ao corrigir ambas.
- **Confronto com upstream:** `inet_aton(3)` (`https://man7.org/linux/man-pages/man3/inet_aton.3.html`) e RFC 4291 §2.2 (`https://www.rfc-editor.org/rfc/rfc4291.txt`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L28-L30`):** `valid_ip() { valid_ipv4 "$1" || valid_ipv6 "$1"; }` (chamando implementações vulneráveis a `\n`).
  - **Depois:** Manter a delegação acima **após** aplicar as correções `case`/RFC 4291 em `valid_ipv4()` e `valid_ipv6()` (ou adicionar guarda rápida `case "$1" in *"$LF"*|*"$CR"*) return 1 ;; esac` no topo).
  - **Impacto:** Elimina bypass de `\n` e 2 forks por chamada.

### `ipv4_prefix24()` (`root/usr/lib/ark/validation.sh:L32-L34`) — Nota: B
- **O que faz e papel arquitetural:** Extrai os 3 primeiros octetos (`a.b.c`) de um IPv4.
- **Contrato / forma correta de chamar:** `ipv4_prefix24 "$ip"`. Espera IPv4 válido; imprime `a.b.c` sem `\n` (ou vazio se `NF != 4`).
- **Chamadores reais e ordem:** `network.sh:L231,L456,L1255,L1261`, `vpn.sh:L1018`, `validation.sh:L45`.
- **Auditoria de engenharia:** Fork desnecessário de `awk` para simples remoção de sufixo (`printf '%s' "${1%.*}"` após validação!), além de retornar string vazia com exit `0` se `$1` for inválido (em `network.sh:L1255`, se ambos fossem vazios, `[ "" = "" ]` daria falso match, mitigado pelo `[ -n ... ]` no chamador).
- **Confronto com upstream:** Expansão `${var%.*}` é POSIX.1-2017 §2.6.2 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão:**
  - **Antes (`root/usr/lib/ark/validation.sh:L32-L34`):**
    ```sh
    ipv4_prefix24() {
    	printf '%s\n' "$1" | awk -F. 'NF == 4 { printf "%s.%s.%s", $1, $2, $3 }'
    }
    ```
  - **Depois:**
    ```sh
    ipv4_prefix24() {
    	valid_ipv4 "$1" || return 1
    	printf '%s' "${1%.*}"
    }
    ```
  - **Impacto:** 0 forks em vez de 1 fork `awk` e falha explícita com exit `1` em entrada inválida.

### `ipv4_host()` (`root/usr/lib/ark/validation.sh:L36-L38`) — Nota: B
- **O que faz e papel arquitetural:** Extrai o 4º octeto (`d`) de um IPv4.
- **Contrato / forma correta de chamar:** `ipv4_host "$ip"`. Imprime o 4º octeto em `stdout`.
- **Chamadores reais e ordem:** `network.sh:L1267`, `validation.sh:L47`.
- **Auditoria de engenharia:** Mesmo fork evitável de `awk` e ausência de erro explícito em entrada malformada; pode usar `${1##*.}` em 0 forks.
- **Confronto com upstream:** POSIX.1-2017 §2.6.2 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão:**
  - **Antes (`root/usr/lib/ark/validation.sh:L36-L38`):**
    ```sh
    ipv4_host() {
    	printf '%s\n' "$1" | awk -F. 'NF == 4 { print $4 }'
    }
    ```
  - **Depois:**
    ```sh
    ipv4_host() {
    	valid_ipv4 "$1" || return 1
    	printf '%s\n' "${1##*.}"
    }
    ```
  - **Impacto:** 0 forks e validação integrada.

### `valid_lan_dhcp_range()` (`root/usr/lib/ark/validation.sh:L40-L54`) — Nota: B
- **O que faz e papel arquitetural:** Valida consistência de IP do roteador, máscara LAN e faixa inicial/final de DHCP (mesma sub-rede, `start <= end`, IP do roteador fora do pool DHCP).
- **Contrato / forma correta de chamar:** `valid_lan_dhcp_range "$router_ip" "$netmask" "$start_ip" "$end_ip"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `network.sh:L1253` (`lan-save`). Ordem dos 4 argumentos correta.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-109` (L44, L49):**
    1. L44 fixa `[ "$netmask" = 255.255.255.0 ] || return 1`, bloqueando redes LAN legítimas `/23`, `/22`, `/16` ou `/25` (comuns em escritórios/hotéis com >250 clientes, apesar de o próprio UI mencionar "250+ clientes" no i18n);
    2. L49 exige `[ "$start_host" -ge 2 ]`, rejeitando `.1` como início de pool mesmo quando o roteador usa `.254`;
    3. Faz 10 forks (`4× valid_ipv4 + 3× ipv4_prefix24 + 3× ipv4_host`) em uma única chamada.
    4. Herda o bypass de `\n` de `valid_ipv4()` até que este seja corrigido (amenizado por `[ -ge ]` em `start_host`/`end_host`, mas não em `netmask` caso `netmask` fosse variável).
- **Confronto com upstream:** OpenWrt `dnsmasq` (`uci dhcp.lan.start`/`limit`) suporta qualquer sub-rede CIDR IPv4, não apenas `/24`.
- **Sugestão (`L1-P1-109`):** Após corrigir `valid_ipv4`/`ipv4_prefix24`/`ipv4_host` para 0 forks, calcular inteiros 32-bit em aritmética shell (`(( (a<<24)|(b<<16)|(c<<8)|d ))`) para validar qualquer máscara contígua (`/16`..`/30`) e exigir apenas `start_host >= 1` (`start > net_id`, `end < bcast`, `router` fora de `[start, end]`).
  - **Antes (`root/usr/lib/ark/validation.sh:L44-L53`):**
    ```sh
    [ "$netmask" = 255.255.255.0 ] || return 1
    ...
    [ "$start_host" -ge 2 ] && [ "$start_host" -le 254 ] || return 1
    ```
  - **Depois (mínimo para `/24` sem bloquear `.1` quando roteador não é `.1`, ou generalizado com máscara 32-bit):**
    ```sh
    [ "$netmask" = 255.255.255.0 ] || return 1 # (ou validar máscara contígua via bitmask 32-bit)
    ...
    [ "$start_host" -ge 1 ] && [ "$start_host" -le 254 ] || return 1
    [ "$end_host" -ge 1 ] && [ "$end_host" -le 254 ] || return 1
    [ "$start_host" -le "$end_host" ] || return 1
    [ "$router_host" -lt "$start_host" ] || [ "$router_host" -gt "$end_host" ] || return 1
    ```
  - **Impacto:** Corrige restrição artificial em `.1`, permite futura extensão a `/23`–`/16` e reduz de 10 para 0 forks.

### `lan_dhcp_dns_values()` (`root/usr/lib/ark/validation.sh:L56-L63`) — Nota: B
- **O que faz e papel arquitetural:** Lê `dhcp.lan.dhcp_option` do UCI, filtra entradas da opção DHCP 6 (DNS Servers, formato `6,ip1,ip2`) e imprime cada servidor em uma linha.
- **Contrato / forma correta de chamar:** `lan_dhcp_dns_values` (sem argumentos). Saída em `stdout` (1 IP por linha).
- **Chamadores reais e ordem:** `network.sh:L460` (`lan-status`).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-109` (L58):** `for opt in $(uci -q get dhcp.lan.dhcp_option 2>/dev/null); do` faz *word splitting* e **pathname expansion (globbing)** sem `set -f`. Se qualquer `dhcp_option` contiver `*`, `?` ou `[...]` (ex.: opção 43/252 URL/string), o shell expande arquivos do diretório atual. Além disso, ignora `${ARK_ROOT}` (`uci ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}`).
- **Confronto com upstream:** OpenWrt UCI `get` imprime listas separadas por espaço por padrão, mas aceita `-d <delimiter>` (`uci -d $'\n' get ...` ou `awk`) (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão (`L1-P1-109`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L56-L63`):**
    ```sh
    lan_dhcp_dns_values() {
    	local opt
    	for opt in $(uci -q get dhcp.lan.dhcp_option 2>/dev/null); do
    		case "$opt" in
    			6,*) printf '%s\n' "$opt" | cut -d, -f2- | tr ',' '\n' ;;
    		esac
    	done
    }
    ```
  - **Depois:**
    ```sh
    lan_dhcp_dns_values() {
    	uci ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} -q -d '
    ' get dhcp.lan.dhcp_option 2>/dev/null | awk -F, '$1 == "6" { for (i=2; i<=NF; i++) if ($i != "") print $i }'
    }
    ```
  - **Impacto:** Elimina globbing/word-splitting inseguro, respeita `ARK_ROOT` e troca múltiplos forks (`cut` + `tr` por item) por 1 único `awk`.

### `validate_dns_list()` (`root/usr/lib/ark/validation.sh:L65-L74`) — Nota: C
- **O que faz e papel arquitetural:** Valida lista separada por espaços de 0 a 3 servidores DNS IPv4.
- **Contrato / forma correta de chamar:** `validate_dns_list "$dns_list"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `network.sh:L1254` (`lan-save`).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-109` (L68):** `for server in $1; do` executa **globbing** não protegido (`set -f`). Entrada como `"*"` expande todos os nomes de arquivos no CWD (falhando em `valid_ipv4`, porém consumindo CPU/memória e vazando comportamento dependente do CWD).
  - Herda o bypass de `\n` de `valid_ipv4()`, mas aqui o `for server in $1` quebraria em `\n` (transformando linhas em tokens extras e validando cada token — ainda vulnerável a bypass octal `010.0.0.1`).
- **Confronto com upstream:** POSIX.1-2017 §2.6.6 Pathname Expansion (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P1-109`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L68-L73`):**
    ```sh
    for server in $1; do
    	valid_ipv4 "$server" || return 1
    	count=$((count + 1))
    	[ "$count" -le 3 ] || return 1
    done
    ```
  - **Depois:**
    ```sh
    local _noglob=0
    case "$-" in *f*) _noglob=1 ;; esac
    set -f
    for server in $1; do
    	if ! valid_ipv4 "$server"; then [ "$_noglob" = 1 ] || set +f; return 1; fi
    	count=$((count + 1))
    	if [ "$count" -gt 3 ]; then [ "$_noglob" = 1 ] || set +f; return 1; fi
    done
    [ "$_noglob" = 1 ] || set +f
    ```
  - **Impacto:** Elimina globbing inseguro mantendo restauração exata de `set -f`.

### `valid_plain()` (`root/usr/lib/ark/validation.sh:L80-L88`) — Nota: A
- **O que faz e papel arquitetural:** Valida string de texto simples de tamanho `<= $max`, sem `\n`, `\r` nem caracteres de controle (`[[:cntrl:]]`).
- **Contrato / forma correta de chamar:** `valid_plain "$value" "$max"`. Retorna `0`/`1`. Depende de `_ARK_VAL_LF` e `_ARK_VAL_CR` (L76–L78).
- **Chamadores reais e ordem:** 20+ pontos em `ezsetup.sh:L1435-L1505`, `storage_wol.sh:L502,L503,L578,L835`, `network.sh:L563,L564,L570,L602,L611`, além de `valid_wifi_password()` e `valid_ssid()`. Ordem de argumentos sempre correta.
- **Auditoria de engenharia:**
  - Muito bem pensada: a checagem explícita de `$_ARK_VAL_LF` e `$_ARK_VAL_CR` em `case` (L84–L86) fecha o furo clássico de `grep` com `\n`!
  - Pontos menores: (1) não valida se `$max` é numérico positivo (se chamado sem `$2`, `[ "${#value}" -le "" ]` gera erro sintático em `ash`); (2) L87 faz 1 fork de `grep -q '[[:cntrl:]]'`, que poderia ser feito com `case "$value" in *[[:cntrl:]]*) return 1 ;; esac` em BusyBox ash (0 forks!).
- **Confronto com upstream:** POSIX.1-2017 §2.6.2 (`${#value}`) e classe `[[:cntrl:]]`.
- **Sugestão:** Validar `$max` (`case "$max" in ''|*[!0-9]*) return 1 ;; esac`) e mover `_ARK_VAL_LF`/`_ARK_VAL_CR` para o topo de `validation.sh` para reutilização nas demais funções.

### `valid_cidr4_or_ipv4()` (`root/usr/lib/ark/validation.sh:L90-L103`) — Nota: C
- **O que faz e papel arquitetural:** Valida IPv4 puro ou CIDR IPv4 com prefixo `1..32`.
- **Contrato / forma correta de chamar:** `valid_cidr4_or_ipv4 "$val"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `vpn.sh:L725,L1215` (validação de faixas de acesso LAN para clientes WireGuard no modo `ranges`).
- **Auditoria de engenharia:**
  - **Achado `L1-P0-103`:** Herda bypass de `\n` via `valid_ipv4()` quando não há `/` (e em `$ip` antes da `/`, ex. `"192.168.1.0\nbad/24"` -> `ip="192.168.1.0\nbad"` passa em `valid_ipv4` e `mask="24"` passa em `valid_uint_range`!!).
  - Nota positiva (evitando falso positivo): rejeitar `/0` (`valid_uint_range "$mask" 1 32`) é **adequado** para os chamadores reais (`vpn.sh:L725,L1215` validam faixas LAN restritas; acesso total usa `mode=full_lan`), embora mereça comentário explícito no código para ninguém reutilizá-la achando que aceita `0.0.0.0/0`.
  - Também rejeita corretamente `"1.2.3.4/24/8"` (pois `ip="1.2.3.4/24"` falha em `valid_ipv4`).
- **Confronto com upstream:** `inet_aton(3)` (`https://man7.org/linux/man-pages/man3/inet_aton.3.html`) e POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L90-L98`):**
    ```sh
    valid_cidr4_or_ipv4() {
    	local val ip mask; val="$1"
    	case "$val" in */*) ip="${val%/*}"; mask="${val#*/}"; valid_ipv4 "$ip" && valid_uint_range "$mask" 1 32 ;;
    ```
  - **Depois:** Adicionar guarda explícita `case "$val" in ''|*"$_ARK_VAL_LF"*|*"$_ARK_VAL_CR"*) return 1 ;; esac` antes do `case "$val" in */*)` (além da correção de `valid_ipv4()` e `valid_uint_range()`), e documentar que `/0` é rejeitado por design.
  - **Impacto:** Bloqueia `"192.168.1.0\nbad/24"` e elimina forks.

### `valid_cidr6_or_ipv6()` (`root/usr/lib/ark/validation.sh:L105-L118`) — Nota: C
- **O que faz e papel arquitetural:** Valida IPv6 puro ou CIDR IPv6 com prefixo `1..128`.
- **Contrato / forma correta de chamar:** `valid_cidr6_or_ipv6 "$val"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `vpn.sh:L727,L1215`.
- **Auditoria de engenharia:** **Achado `L1-P0-103`:** herda integralmente o bypass de `\n` e a validação quebrada contra RFC 4291 de `valid_ipv6()` (`"fd00::\nbad/64"` retorna `0`!). Rejeição de `/0` é intencional para `vpn.sh` `mode=ranges`.
- **Confronto com upstream:** RFC 4291 §2.2 e §2.3 (`https://www.rfc-editor.org/rfc/rfc4291.txt`).
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L105-L113`):**
    ```sh
    valid_cidr6_or_ipv6() {
    	local val ip mask; val="$1"
    	case "$val" in */*) ip="${val%/*}"; mask="${val#*/}"; valid_ipv6 "$ip" && valid_uint_range "$mask" 1 128 ;;
    ```
  - **Depois:** Adicionar guarda `case "$val" in ''|*"$_ARK_VAL_LF"*|*"$_ARK_VAL_CR"*) return 1 ;; esac` antes do `case` (além de corrigir `valid_ipv6()` para RFC 4291 §2.2 e `valid_uint_range()`).
  - **Impacto:** Bloqueia `"fd00::\nbad/64"` e endereços IPv6 inválidos.

### `valid_wifi_password()` (`root/usr/lib/ark/validation.sh:L120-L124`) — Nota: B
- **O que faz e papel arquitetural:** Valida senha Wi-Fi WPA/WPA2/WPA3 entre 8 e 63 caracteres sem caracteres de controle.
- **Contrato / forma correta de chamar:** `valid_wifi_password "$password"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `wifi.sh:L742,L916,L1922`, `ezsetup.sh:L1444,L1587,L1592`.
- **Auditoria de engenharia:**
  - **Achado `L1-P2-106`:** Delega para `valid_plain "$1" 63`, permitindo caracteres UTF-8 multi-byte fora da faixa ASCII imprimível (`0x20..0x7E`), que o `hostapd` rejeita ou interpreta inconsistentemente em WPA2-PSK (`wpa_passphrase`), enquanto rejeita chaves raw hexadecimais de 64 caracteres (`wpa_psk`) válidas no `hostapd` / OpenWrt `wireless.key`. (Nota: em WPA3-SAE/IEEE 802.11-2020 UTF-8 é permitido, mas em WPA2-PSK/misto ASCII 8–63 continua sendo o requisito de interoperabilidade).
- **Confronto com upstream:** `hostapd.conf` upstream (`https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`, L1957–L1960) distingue `wpa_passphrase` (8..63 ASCII) e `wpa_psk` (64 hex).
- **Sugestão (`L1-P2-106`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L120-L124`):**
    ```sh
    valid_wifi_password() {
    	local length
    	length="${#1}"
    	[ "$length" -ge 8 ] && [ "$length" -le 63 ] && valid_plain "$1" 63
    }
    ```
  - **Depois:**
    ```sh
    valid_wifi_password() {
    	local length="${#1}"
    	if [ "$length" -eq 64 ]; then
    		case "$1" in *[!0-9a-fA-F]*) return 1 ;; *) return 0 ;; esac
    	fi
    	[ "$length" -ge 8 ] && [ "$length" -le 63 ] && valid_plain "$1" 63 && ! printf '%s' "$1" | LC_ALL=C grep -q '[^ -~]'
    }
    ```
  - **Impacto:** Garante interoperabilidade WPA2-PSK (ASCII imprimível `0x20..0x7E`) e aceita PSK raw de 64 hex do `hostapd`.

### `valid_ssid()` (`root/usr/lib/ark/validation.sh:L126-L130`) — Nota: A
- **O que faz e papel arquitetural:** Valida SSID Wi-Fi de 1 a 32 bytes sem caracteres de controle.
- **Contrato / forma correta de chamar:** `valid_ssid "$ssid"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `wifi.sh:L734-L736,L738,L915,L1913` (também usado para `mesh_id`).
- **Auditoria de engenharia:** Correto para IEEE 802.11 (SSID = 1..32 octetos; no BusyBox `ash` sem `CONFIG_UNICODE_SUPPORT`, `${#1}` mede bytes). Seguro contra `\n`/`\r`/`cntrl` via `valid_plain`. Atenção: em hosts com `CONFIG_UNICODE_SUPPORT` ativo ou `bash`/`dash` UTF-8, `${#1}` pode contar codepoints em vez de bytes (permitindo >32 octetos UTF-8, que `hostapd` rejeita); `LC_ALL=C` garante contagem em octetos.
- **Confronto com upstream:** `hostapd.conf` (`https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`, L86–L90) limita SSID a 32 octetos.
- **Sugestão:** Medir comprimento em octetos sob `LC_ALL=C` (ou `printf '%s' "$1" | wc -c` se UTF-8 habilitado).

### `valid_uint_range()` (`root/usr/lib/ark/validation.sh:L132-L135`) — Nota: C
- **O que faz e papel arquitetural:** Valida se `$1` é um inteiro decimal não-negativo no intervalo fechado `[$2, $3]`.
- **Contrato / forma correta de chamar:** `valid_uint_range "$val" "$min" "$max"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `netwatch.sh:L299,L1827,L1913,L1917`, `starlink.sh:L325,L355,L366`, `ezsetup.sh:L1147,L1148,L1495`, além de `valid_cidr4_or_ipv4()`, `valid_cidr6_or_ipv6()` e `valid_sqm_rate()`.
- **Auditoria de engenharia:**
  - **Achado `L1-P0-103` (parcial) + ruído em `stderr`:** `printf '%s' "$1" | grep -Eq '^[0-9]+$'` passa se `$1` for `"5\nfoo"`; em seguida `[ "$1" -ge "$2" ]` falha no BusyBox `ash` (imprimindo `sh: 5\nfoo: bad number` em `stderr` e retornando `2`), portanto não chega a retornar `0`, mas vaza erro sintático para `stderr` (que polui respostas RPC) e faz 1 fork `grep` desnecessário!
  - **Overflow de inteiro:** um input de 30 dígitos (`999999999999999999999999999999`) passa no `grep`, estoura 64-bit signed em `[ "$1" -ge "$2" ]` ou vira negativo em builds 32-bit (`int32`/`int64` wraparound)!
- **Confronto com upstream:** BusyBox `test.c` usa `strtoll` (`long long`), saturando em `LLONG_MAX` com `ERANGE`.
- **Sugestão (`L1-P0-103`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L132-L135`):**
    ```sh
    valid_uint_range() {
    	printf '%s' "$1" | grep -Eq '^[0-9]+$' || return 1
    	[ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
    }
    ```
  - **Depois:**
    ```sh
    valid_uint_range() {
    	case "$1" in ''|*[!0-9]*) return 1 ;; esac
    	[ "${#1}" -le 10 ] || return 1
    	[ "$1" -ge "$2" ] 2>/dev/null && [ "$1" -le "$3" ] 2>/dev/null
    }
    ```
  - **Impacto:** 0 forks, bloqueia `\n` e overflow numérico silenciosamente.

### `valid_sqm_rate()` (`root/usr/lib/ark/validation.sh:L137-L139`) — Nota: A
- **O que faz e papel arquitetural:** Valida taxa SQM em kbps no intervalo `0..100000000` (até 100 Gbps).
- **Contrato / forma correta de chamar:** `valid_sqm_rate "$kbps"`. Retorna `0`/`1`.
- **Chamadores reais e ordem:** `ezsetup.sh:L1451`, `sqm.sh:L1354,L1355,L2307,L2316,L2344,L2636,L2641`, `network.sh:L620,L626`.
- **Auditoria de engenharia:** Wrapper limpo sobre `valid_uint_range "$1" 0 100000000`. Herda o fork e erro `stderr` de `valid_uint_range()` (corrigidos automaticamente ao corrigir `valid_uint_range`).
- **Confronto com upstream:** `tc-cake` / `sqm-scripts` aceita taxas em kbit (`0` = desabilitado no `sqm-scripts`).
- **Sugestão:** Nenhuma além da correção de `valid_uint_range()`.

### `valid_net_device()` (`root/usr/lib/ark/validation.sh:L141-L171`) — Nota: B
- **O que faz e papel arquitetural:** Valida nomes de dispositivos de rede (`wan`, dispositivos presentes em `/sys/class/net/`, `pppoe-*`, subinterfaces VLAN `<base>.<1..4094>`, e portas `swconfig` legadas).
- **Contrato / forma correta de chamar:** `valid_net_device "$dev"`. Lê `ARK_ROOT` e opcionalmente chama `is_swconfig()` (de `common.sh`). Retorna `0`/`1`.
- **Chamadores reais e ordem:** `network.sh:L561,L2281,L2384`, `sqm.sh:L1862,L1933,L1982,L2060,L2168,L2239,L2263,L2302`, `common.sh:L2721`.
- **Auditoria de engenharia:**
  - Zero forks, bom uso de `case` e suporte a `ARK_ROOT` + VLAN 802.1Q (`1..4094`).
  - **Achado `L1-P1-109` (L143, L149, L167):**
    1. L143 (`case "$1" in ''|*/*|*..*|*[!A-Za-z0-9_.:-]*)`) **permite hífen inicial** (`-r`, `--help`) caso exista ou case ramos subsequentes, e **não verifica `IFNAMSIZ`** (máximo 15 bytes no kernel Linux, pois `IFNAMSIZ = 16` inclui `NUL`!);
    2. L149 (`pppoe-*) return 0`) aceita `pppoe-` vazio (sem sufixo), `pppoe-a:b:c` com comprimento arbitrário (ex.: 200 chars), ou `pppoe--foo`;
    3. L167 (`lan[0-9]*|port[0-9]*|[0-9]*|eth0.[0-9]*`) em `swconfig`: `[0-9]*` aceita `"0foo-bar:baz"` (qualquer string iniciada por dígito, não apenas dígitos!).
- **Confronto com upstream:** Linux kernel v6.12 `include/uapi/linux/if.h:L33` define `#define IFNAMSIZ 16` (15 caracteres úteis + `\0`) (`https://raw.githubusercontent.com/torvalds/linux/v6.12/include/uapi/linux/if.h`).
- **Sugestão (`L1-P1-109`):**
  - **Antes (`root/usr/lib/ark/validation.sh:L142-L169`):**
    ```sh
    case "$1" in
    	''|*/*|*..*|*[!A-Za-z0-9_.:-]*) return 1 ;;
    esac
    ...
    case "$1" in
    	pppoe-*) return 0 ;;
    ...
    	case "$1" in
    		lan[0-9]*|port[0-9]*|[0-9]*|eth0.[0-9]*) return 0 ;;
    	esac
    ```
  - **Depois:**
    ```sh
    case "$1" in
    	''|-*|*/*|*..*|*[!A-Za-z0-9_.:-]*) return 1 ;;
    esac
    [ "${#1}" -le 15 ] || return 1
    ...
    case "$1" in
    	pppoe-[A-Za-z0-9_][A-Za-z0-9_-]*) return 0 ;;
    ...
    	case "$1" in
    		lan[0-9]|lan[0-9][0-9]|port[0-9]|port[0-9][0-9]|[0-9]|[0-9][0-9]|eth0.[0-9]|eth0.[0-9][0-9]|eth0.[0-9][0-9][0-9]|eth0.[0-9][0-9][0-9][0-9]) return 0 ;;
    	esac
    ```
  - **Impacto:** Alinha estritamente com `IFNAMSIZ=16` do kernel, bloqueia argument injection por hífen inicial e fecha o wildcard `[0-9]*` em `swconfig`.


---

## 6. `root/usr/lib/ark/serialized-job.sh`

`Funções encontradas: 1 | Funções auditadas: 1/1`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/serialized-job.sh
# 3:ark_serialized_job() {
```

### `ark_serialized_job()` (`root/usr/lib/ark/serialized-job.sh:L3-L40`) — Nota: C
- **O que faz e papel arquitetural:** Garante execução mutuamente exclusiva e coalescida por recurso (`$job`): eventos concorrentes marcam `$job.pending` e retornam `75` (`EX_TEMPFAIL`), enquanto o detentor da trava `$job.lock` re-executa `$worker "$@"` uma última vez caso `$job.pending` tenha sido criado durante a execução.
- **Contrato / forma correta de chamar:** `. /usr/lib/ark/serialized-job.sh; ark_serialized_job <prefixo_lock> <funcao_ou_cmd_worker> [args...]`. Requer permissão de escrita no diretório pai de `$job`. Integra-se opcionalmente com `_ark_has_mut_lock`, `ark_release_mutation_lock` e `ark_restore_mutation_trap` (`common.sh`). Exit code: `0` sucesso, `75` ocupado (coalescido), `1` trava órfã, ou código de retorno do `$worker`.
- **Chamadores reais e ordem:**
  - `root/etc/init.d/ark-hardware-tune:L476-L478` (`ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply`);
  - `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86,L88` (`ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix"`).
  - Nota de contrato: ambos compartilham `/tmp/ark-hardware-tune`, logo um hotplug PPPoE que chegue enquanto `ark_hardware_tune_apply` roda apenas marca `.pending`, fazendo o init re-executar `ark_hardware_tune_apply` (e NÃO `_ark_ht_pppoe_ifup`!), comportamento aceitável apenas porque `ark_hardware_tune_apply` cobre toda a topologia — mas sutil se um terceiro worker parcial usar o mesmo `$job`.
- **Auditoria de engenharia:**
  - **Achado `L1-P0-106` (Deadlock permanente pós-`SIGKILL`, falha silenciosa com `/tmp` cheio e risco de aninhamento):**
    1. **Fail-closed permanente em `SIGKILL` (`L11-L15`):** Quando o detentor morre por `SIGKILL` (causa real e comum: OOM killer ou `rpcd` timeout de 120s que envia `kill(pid, SIGKILL)` em `rpcd/file.c:L971`), `$job.lock/pid` aponta para um PID morto; L11–L15 **recusa recuperar o lock** e retorna `1` permanentemente até reboot ou limpeza manual! Consequência: `ark-hardware-tune` e o hotplug PPPoE `98-ark-hardware-tune` ficam permanentemente desabilitados após qualquer `SIGKILL`.
    2. **Por que `flock` é superior a `mkdir` aqui:** Diferente de `mkdir`, `flock(2)` (presente no BusyBox padrão de **todo** OpenWrt 19.07, 21.02, 24.10 e 25.12 — `CONFIG_BUSYBOX_DEFAULT_FLOCK=y`!) é gerenciado pelo kernel na tabela de *open file descriptions*: se o processo detentor receber `SIGKILL`, o kernel fecha os FDs e libera o lock **automaticamente e sem PID stale**! (Se filhos herdarem o FD, o lock inclusive permanece retido até os filhos terminarem — exatamente a preocupação comentada em L12!).
    3. **Falha em L17 (`printf '%s\n' "$$" > "$job.lock/pid"`):** Sem verificação de erro (`if ! printf ...; then rmdir "$job.lock"; return 1; fi`). Se `/tmp` estiver cheio (`ENOSPC`), `$job.lock` fica sem `pid` e todos os chamadores futuros retornam `75` eternamente em L10!
    4. **Variável global `ARK_SERIAL_JOB_OWNER_PATH` e sobrescrita de `trap` (`L18-L20,L28-L33`):** Chamada aninhada com um segundo `$job` dentro de `$worker` sobrescreve `ARK_SERIAL_JOB_OWNER_PATH` e o `trap EXIT`, perdendo a liberação do lock externo; além disso, L20 faz `trap 'exit 1' HUP INT TERM` (exit `1` em vez de `128+sig`; no BusyBox `ash.c:L14483`, `exit 1` dentro do trap de sinal dispara `exitshell()` que executa `trap[0]`, liberando o lock corretamente, confirmado em upstream).
    5. **Symlink `/tmp`:** `/tmp/ark-hardware-tune.lock` vive diretamente em `/tmp` (`1777`); um diretório privado `/var/run/ark/` (`0700`) é preferível.
    6. **Sem include-guard:** Não faz dano por ter apenas 1 definição de função, mas destoa das demais bibliotecas em `/usr/lib/ark/`.
- **Confronto com upstream:**
  - `CONFIG_BUSYBOX_DEFAULT_FLOCK=y` verificado em `openwrt-19.07` (`L1538`), `openwrt-21.02` (`L1550`), `openwrt-24.10` (`L1592`) e `openwrt-25.12` (`L1598`) (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/utils/busybox/Config-defaults.in`);
  - BusyBox `util-linux/flock.c` (`https://raw.githubusercontent.com/mirror/busybox/master/util-linux/flock.c`, L17–L24) suporta `flock -xn FD`;
  - `rpcd` `file.c:L971` confirma `kill(c->process.pid, SIGKILL)` (`https://raw.githubusercontent.com/openwrt/rpcd/master/file.c`);
  - BusyBox `ash.c:L14470-L14492` (`https://raw.githubusercontent.com/mirror/busybox/master/shell/ash.c`) confirma disparo de `trap[0]` no `exit 1` dentro de handler de sinal.
- **Sugestão (`L1-P0-106`):** Usar `flock -xn 9` sobre um arquivo de trava (mantendo o semáforo `.pending` para coalescência) — com fallback para `mkdir` apenas se `command -v flock` falhar (ex.: macOS em testes locais) verificando escrita do `pid`:
  - **Antes (`root/usr/lib/ark/serialized-job.sh:L6-L39`):**
    ```sh
    mkdir "$job.pending" 2>/dev/null || true
    if ! mkdir "$job.lock" 2>/dev/null; then
    	owner=''
    	read -r owner 2>/dev/null < "$job.lock/pid" || true
    	case "$owner" in ''|*[!0-9]*) return 75 ;; esac
    	if kill -0 "$owner" 2>/dev/null; then return 75; fi
    	printf '%s\n' "ARK: trava órfã em $job.lock; verificar processos antes de limpar" >&2
    	return 1
    fi
    printf '%s\n' "$$" > "$job.lock/pid"
    ```
  - **Depois (caminho primário `flock` kernel-managed + fallback `mkdir` seguro):**
    ```sh
    mkdir "$job.pending" 2>/dev/null || true
    if command -v flock >/dev/null 2>&1; then
    	(
    		flock -xn 9 || exit 75
    		rc=0
    		while :; do
    			rmdir "$job.pending" 2>/dev/null || true
    			"$worker" "$@" || { rc=$?; break; }
    			[ -d "$job.pending" ] || break
    		done
    		exit "$rc"
    	) 9>"$job.flock"
    	rc=$?
    	if [ "$rc" = 0 ] && [ -d "$job.pending" ]; then
    		ark_serialized_job "$job" "$worker" "$@"
    		return $?
    	fi
    	return "$rc"
    fi
    # Fallback mkdir (hosts sem flock): validar escrita do PID e usar reap atômico via subdiretório
    ```
  - **Impacto:** Elimina 100% deadlocks pós-`SIGKILL` (kernel libera `flock` automaticamente quando o processo e eventuais filhos morrem, resolvendo inclusive a preocupação de filhos zumbis citada em L12!), não sobrescreve traps globais do chamador e permite aninhamento seguro.

---

## 7. `root/usr/lib/ark/dhcp_fingerprint.sh`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script completo + blocos del L19-23 e add|old L24-45)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/dhcp_fingerprint.sh
# Saída: 0 linhas.
```

### Script `root/usr/lib/ark/dhcp_fingerprint.sh` (`L1-L48`; bloco `del` `L19-L23`; bloco `add|old` `L24-L45`) — Nota: D
- **O que faz e papel arquitetural:** Hook de fingerprinting DHCP passivo configurado em `dhcp.@dnsmasq[0].dhcpscript` por `setup_dhcp_fingerprint_hook()` (`devices.sh:L1704-L1720`). Em eventos `add`/`old` grava `mac`, `ip`, `hostname`, `DNSMASQ_VENDOR_CLASS`, `DNSMASQ_REQUESTED_OPTIONS`, `DNSMASQ_CLIENT_ID` e timestamp em `/tmp/ark_fp/<mac>` (com `mv -f` atômico) e invalida `/tmp/ark-fp-cache.ts` e `/tmp/ark-stations-cache.ts`; em `del` remove o arquivo e invalida caches.
- **Contrato / forma correta de chamar:** Invocado pelo OpenWrt `/usr/lib/dnsmasq/dhcp-script.sh` via `. "$USER_DHCPSCRIPT" "$@"` com `$1=action`, `$2=mac|duid`, `$3=ip`, `$4=hostname` e variáveis `DNSMASQ_*` no ambiente.
- **Chamadores reais e ordem:** Instalado como `dhcp.@dnsmasq[0].dhcpscript=/usr/lib/ark/dhcp_fingerprint.sh` por `root/usr/lib/ark/modules/devices.sh:L1705,L1712`; arquivos em `/tmp/ark_fp/*` lidos por `get_device_fingerprints_raw()` (`devices.sh:L1640-L1676`).
- **Auditoria de engenharia:**
  - **Achado `L1-P0-101` (QUEBRA TODOS OS HOTPLUGS DHCP/NEIGH/TFTP DO OPENWRT + FALHA SILENCIOSA NO UJAIL DO DNSMASQ):**
    1. **Sourcing + `exit 0` (`L13, L22, L25, L26, L48`):** No OpenWrt 24.10 e 25.12, `/usr/lib/dnsmasq/dhcp-script.sh` linha 3 executa:
       `[ -f "$USER_DHCPSCRIPT" ] && . "$USER_DHCPSCRIPT" "$@"`
       **sem subshell!** Como `dhcp_fingerprint.sh` executa `exit 0` em L13, L22, L25, L26 e **L48** (para **toda** invocação, inclusive `arp-add`, `arp-del`, `tftp`, `init`), o script **encerra `/usr/lib/dnsmasq/dhcp-script.sh` imediatamente na linha 3**, impedindo que o restante de `dhcp-script.sh` monte o payload JSON e chame `ubus call hotplug.dhcp call`, `ubus call hotplug.neigh call` e `ubus call hotplug.tftp call`! Resultado: **todos os scripts em `/etc/hotplug.d/dhcp/*`, `/etc/hotplug.d/neigh/*` e `/etc/hotplug.d/tftp/*` deixam de funcionar no roteador inteiro!**
    2. **Falha sob `procd-ujail` (`dnsmasq.init:L1277-L1282`):** No OpenWrt moderno com `procd-ujail`, `dnsmasq` roda jaulado (`procd_add_jail dnsmasq ubus log`) com somente `/var/run/dnsmasq/` e `$leasefile` montados RW (`procd_add_jail_mount_rw`), enquanto `$user_dhcpscript` é montado apenas leitura (`procd_add_jail_mount`) e `/tmp` da jail é isolado (`procd/jail/jail.c:L6639-L6644`). Portanto `/tmp/ark_fp` e `/tmp/ark-fp-cache.ts` escritos pelo script dentro da jail **não aparecem no `/tmp` do host** (ou falham em `[ -w "$fp_dir" ] || exit 0`), tornando o fingerprinting passivo e a invalidação de cache silenciosamente inoperantes em OpenWrt 23.05/24.10/25.12 com `procd-ujail`!
  - **Achado `L1-P0-102` (Path Traversal / deleção e sobrescrita arbitrária em `$clean_mac`):**
    1. L9 e L15: `mac="$2"; clean_mac="$mac"` — **zero sanitização** apesar do nome `clean_mac`!
    2. Em `del` (L20): `rm -f "${fp_dir}/${clean_mac}"`; em `add|old` (L27–L28, L43): `target_file="${fp_dir}/${clean_mac}"` + `mv -f "$tmp_file" "$target_file"`. Se `$2` contiver `/` ou `..` (ou em eventos DHCPv6 onde `$2` é DUID ou chamada direta), há path traversal.
    3. Em `devices.sh:L1668-L1669`, a chave `fmac` lida de `/tmp/ark_fp/*` é interpolada em JSON **sem `json_escape`** (`printf '"%s":...' "$fmac"`), e qualquer valor com `\n` em `hostname`/`vendor_class` corromperia o formato `chave=valor`.
  - **Ponto positivo:** O padrão `tmp_file="${target_file}.tmp.$$"` + `mv -f` em L28/L43 é atômico quando `fp_dir` é acessível (porém deixa `.tmp.$$` órfão se a escrita falhar antes do `mv`).
- **Confronto com upstream:**
  - OpenWrt 24.10 `package/network/services/dnsmasq/files/dhcp-script.sh:L3,L61` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dhcp-script.sh`) e OpenWrt 25.12 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dhcp-script.sh`): linha 3 faz `. "$USER_DHCPSCRIPT" "$@"` antes de `ubus call hotplug.${hotplugobj} call`.
  - OpenWrt 24.10/25.12 `dnsmasq.init:L1097-L1101,L1269,L1277-L1282` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init`): roda `dnsmasq` sob `procd_add_jail` montando RW apenas `/var/run/dnsmasq/` e `$leasefile`.
  - `procd` `jail/jail.c:L6626-L6644` (`https://raw.githubusercontent.com/openwrt/procd/master/jail/jail.c`): isola rootfs/tmp do processo jaulado.
  - `dnsmasq` `src/helper.c:L589-L641` (`https://raw.githubusercontent.com/imp/dnsmasq/master/src/helper.c`): exporta `DNSMASQ_VENDOR_CLASS` (IPv4), `DNSMASQ_VENDOR_CLASS_ID` / `DNSMASQ_VENDOR_CLASS0` (IPv6), `DNSMASQ_REQUESTED_OPTIONS`, `DNSMASQ_CLIENT_ID` e `DNSMASQ_MAC` (IPv6).
- **Sugestão (`L1-P0-101`, `L1-P0-102`):**
  1. **Migrar o hook para `/etc/hotplug.d/dhcp/99-ark-fingerprint`** (executado fora do `ujail` pelo `procd` via `ubus call hotplug.dhcp`, recebendo `ACTION=add|update|remove`, `MACADDR`, `IPADDR`, `HOSTNAME` e todas as variáveis `DNSMASQ_*` encaminhadas pelo `dhcp-script.sh` oficial), **sem tocar em `dhcp.@dnsmasq[0].dhcpscript`**;
  2. Se mantido `dhcp_fingerprint.sh` por compatibilidade legada (OpenWrt 19.07–22.03), encapsular tudo em função usando `return 0` (NUNCA `exit 0` no top-level!), sanitizar `clean_mac` estritamente contra `^[0-9a-fA-F:.-]+$` sem `/` ou `..`, e remover `$tmp_file` em caso de falha:
  - **Antes (`root/usr/lib/ark/dhcp_fingerprint.sh:L8-L48`):**
    ```sh
    action="$1"; mac="$2"; ip="$3"; hostname="$4"
    [ -n "$mac" ] || exit 0
    clean_mac="$mac"
    ...
    exit 0
    ```
  - **Depois (seguro ao ser `source`ado + sanitização estrita):**
    ```sh
    _ark_dhcp_fp_run() {
    	local action="${1:-}" mac="${2:-}" ip="${3:-}" hostname="${4:-}"
    	local clean_mac fp_dir="/tmp/ark_fp" target_file tmp_file ts
    	[ -n "$mac" ] || return 0
    	case "$mac" in
    		*/*|*..*|*[!0-9A-Fa-f:_-]*) return 0 ;;
    	esac
    	clean_mac="$mac"
    	case "$action" in
    		del)
    			[ -d "$fp_dir" ] && rm -f "${fp_dir}/${clean_mac}" 2>/dev/null
    			rm -f /tmp/ark-fp-cache.ts /tmp/ark-stations-cache.ts 2>/dev/null || true
    			;;
    		add|old)
    			[ -d "$fp_dir" ] || mkdir -p "$fp_dir" 2>/dev/null || return 0
    			[ -w "$fp_dir" ] || return 0
    			target_file="${fp_dir}/${clean_mac}"
    			tmp_file="${target_file}.tmp.$$"
    			ts="$(date +%s 2>/dev/null || echo 0)"
    			if {
    				printf 'mac=%s\nip=%s\nhostname=%s\nvendor_class=%s\nopt55=%s\nclient_id=%s\nts=%s\n' \
    					"$clean_mac" "$ip" "$hostname" "${DNSMASQ_VENDOR_CLASS:-}" "${DNSMASQ_REQUESTED_OPTIONS:-}" "${DNSMASQ_CLIENT_ID:-}" "$ts"
    			} > "$tmp_file" 2>/dev/null; then
    				mv -f "$tmp_file" "$target_file" 2>/dev/null || rm -f "$tmp_file" 2>/dev/null
    			else
    				rm -f "$tmp_file" 2>/dev/null
    			fi
    			rm -f /tmp/ark-fp-cache.ts /tmp/ark-stations-cache.ts 2>/dev/null || true
    			;;
    	esac
    	return 0
    }
    _ark_dhcp_fp_run "$@"
    ```
  - **Impacto:** Restaura todos os hotplugs `/etc/hotplug.d/{dhcp,neigh,tftp}/*` do OpenWrt, funciona sob `procd-ujail` (ao mover para `/etc/hotplug.d/dhcp/`), e elimina path traversal em `$2`.

---

## 8. `root/usr/lib/ark/led.sh`

`Funções encontradas: 12 | Funções auditadas: 12/12`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/led.sh
# 25:_get_led_sys, 33:_get_net_sys, 42:ark_led_normalize_hex, 92:ark_led_detect_topology,
# 145:ark_led_calibrate_curves, 186:ark_led_set_speed, 210:ark_led_start_rainbow,
# 233:ark_led_stop_rainbow, 243:ark_led_set_effect, 438:ark_led_apply_preset,
# 588:ark_led_sync_runtime, 635:ark_led_update_wan_status
```

**Observação top-level (`L12-L23`):** Include-guard `_ARK_LED_SH_LOADED` correto; carrega `${ARK_LIB_DIR}/common.sh` se `json_escape` ainda não estiver definida (mas depois **não usa `json_escape`** nos `printf` JSON em L205, L254, L432, L583!). Nota: >20 ocorrências de `local var="$(...)"` (`SC2155`) em todo o arquivo (`L1-P2-104`).

### `_get_led_sys()` (`root/usr/lib/ark/led.sh:L25-L31`) — Nota: S
- **O que faz e papel arquitetural:** Resolve o diretório sysfs de LEDs (`${ARK_ROOT}/sys/class/leds` se existir em sandbox, senão `/sys/class/leds`).
- **Contrato / forma correta de chamar:** `led_base="$(_get_led_sys)"`. Lê `ARK_ROOT`. Imprime caminho sem `\n` em `stdout`.
- **Chamadores reais e ordem:** Interno em `led.sh:L94,L146,L263,L446,L595,L660` (duplicado com o mesmo nome em `ark-rainbowd:L17` e `ark-port-ledd:L10` — ver Lote 3).
- **Auditoria de engenharia:** POSIX puro, 0 forks, seguro. (Prefixo `ark_` recomendado pela governança apenas como convenção; como helper privado não causa colisão se usado apenas em `led.sh`, mas colide em nome com `ark-rainbowd`/`ark-port-ledd` se ambos fossem carregados no mesmo shell).
- **Confronto com upstream:** Linux sysfs LEDs ABI `/sys/class/leds` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class.rst`).
- **Sugestão:** Nenhuma alteração funcional necessária (Nota S).

### `_get_net_sys()` (`root/usr/lib/ark/led.sh:L33-L39`) — Nota: S
- **O que faz e papel arquitetural:** Resolve o diretório sysfs de interfaces de rede (`${ARK_ROOT}/sys/class/net` se existir, senão `/sys/class/net`).
- **Contrato / forma correta de chamar:** `net_base="$(_get_net_sys)"`. Lê `ARK_ROOT`. Imprime caminho sem `\n`.
- **Chamadores reais e ordem:** Interno em `led.sh:L637`.
- **Auditoria de engenharia:** POSIX puro, 0 forks, seguro.
- **Confronto com upstream:** Linux `/sys/class/net` ABI (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-net`).
- **Sugestão:** Nenhuma (Nota S).

### `ark_led_normalize_hex()` (`root/usr/lib/ark/led.sh:L42-L89`) — Nota: B
- **O que faz e papel arquitetural:** Converte nomes de cores (PT/EN) ou strings `#RRGGBB` / `RRGGBB` em 5 variáveis globais de saída (`r_val`, `g_val`, `b_val`, `hex_display`, `clean_hex`), com fallback verde `#00FF00`.
- **Contrato / forma correta de chamar:** `ark_led_normalize_hex [cor]`. **Efeito colateral obrigatório:** popula variáveis globais não-prefixadas `r_val`, `g_val`, `b_val`, `hex_display`, `clean_hex` (portanto NÃO pode ser executada em subshell `$(...)` — detalhe: `led.sh:L624` faz `ark_led_normalize_hex "$cur_col" >/dev/null 2>&1 || true`, que funciona pois não usa subshell).
- **Chamadores reais e ordem:** `led.sh:L261,L532,L624,L735`, `system_hardware_leds.sh:L551`.
- **Auditoria de engenharia:**
  - **Achado `L1-P2-104`:** Vaza 5 globais genéricas (`r_val`, `g_val`, `b_val`, `hex_display`, `clean_hex`) sem prefixo `ARK_LED_`, e faz até 5 forks (`tr`, `tr`, `tr`, 3× `cut`) para parsear um hex de 6 caracteres (quando `r_val=$((0x...))` em BusyBox `ash` não precisa de `printf '%d'` nem `cut` — aliás `local r_hex="$(...)"` dispara `SC2155`).
  - L86–L88 clamp `[ "$r_val" -gt 255 ]`: seguro contra entradas válidas; se `printf '%d' "0x$r_hex"` retornasse algo não-numérico, o padrão `[0-9a-f]{6}` em L69 já garante validade hex.
- **Confronto com upstream:** `printf '%d' 0xff` é suportado no BusyBox `printf` e POSIX.1-2017 (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`).
- **Sugestão (`L1-P2-104`):**
  - **Antes (`root/usr/lib/ark/led.sh:L44,L72-L77`):**
    ```sh
    local clean="$(printf '%s' "$raw" | tr 'A-Z' 'a-z' | tr -d '#, ')"
    ...
    local r_hex="$(printf '%s' "$clean" | cut -c1-2)"
    local g_hex="$(printf '%s' "$clean" | cut -c3-4)"
    local b_hex="$(printf '%s' "$clean" | cut -c5-6)"
    r_val="$(printf '%d' "0x$r_hex" 2>/dev/null || echo 0)"
    ```
  - **Depois:**
    ```sh
    local clean r_hex g_hex b_hex
    clean="$(printf '%s' "$raw" | tr 'A-Z' 'a-z' | tr -d '#, ')"
    ...
    r_hex="${clean%????}"; g_hex="${clean#??}"; g_hex="${g_hex%??}"; b_hex="${clean#????}"
    r_val=$((0x$r_hex)); g_val=$((0x$g_hex)); b_val=$((0x$b_hex))
    ```
  - **Impacto:** Elimina 6 forks por conversão e corrige `SC2155`.

### `ark_led_detect_topology()` (`root/usr/lib/ark/led.sh:L92-L142`) — Nota: B
- **O que faz e papel arquitetural:** Classifica o hardware de LEDs em `TOPOLOGY_I2C_MATRIX` (AW21018, PCA96xx, PCA95xx, LP55xx), `TOPOLOGY_GPIO` (LEDs individuais `*lan*`/`*port*`/`*ethernet*`) ou `TOPOLOGY_DIRECT_PHY` (fallback, ex.: Acer W6x). Imprime a constante em `stdout` e define globais `ARK_LED_TOPOLOGY`, `ARK_LED_I2C_CHIP`, `ARK_LED_I2C_NODE`.
- **Contrato / forma correta de chamar:** `topol="$(ark_led_detect_topology)"` ou chamada direta. (Nota: quando chamada via `$(...)`, as globais `ARK_LED_TOPOLOGY`/`ARK_LED_I2C_NODE` se perdem no subshell!).
- **Chamadores reais e ordem:** `system.sh:L2194` (`led-detect-topology`), `system_hardware_leds.sh:L235`, `led.sh:L253,L262,L445,L659`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-107` (L105–L113):** Classifica controladores I2C `pca96*`, `pca95*` e `lp55*` como `TOPOLOGY_I2C_MATRIX`, mas **nenhuma** outra função em `led.sh` (`ark_led_calibrate_curves`, `ark_led_set_effect`, `ark_led_update_wan_status`) implementa esses drivers — todas fixam `$led_base/aw21018_led` e saem sem fazer nada (`[ -d "$node" ] || return 0` em L268)!
  - **Achado `L1-P2-104` (L97):** `[ -d "/sys/bus/i2c/drivers/aw21018" ]` ignora `${ARK_ROOT}` (vaza hardware do host para testes em sandbox).
  - L119 usa `$(basename "$l")` dentro de loop (`SC2155` + 1 fork por LED) quando `${l##*/}` faz o mesmo em 0 forks (como já é feito em L460).
- **Confronto com upstream:** Linux drivers `leds-lp55xx` e `leds-pca963x` expõem sysfs padrão (`brightness`, `trigger`, `multi_intensity`), **não** o protocolo proprietário `echo "1 $hex $mode" >> aw21018_led/led` do driver OEM Acer T7 (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class.rst`).
- **Sugestão (`L1-P1-107`):**
  - **Antes (`root/usr/lib/ark/led.sh:L97,L105-L113`):**
    ```sh
    if [ -d "$led_base/aw21018_led" ] || [ -d "/sys/bus/i2c/drivers/aw21018" ]; then
    ...
    for p in "$led_base"/pca96* "$led_base"/pca95* "$led_base"/lp55*; do
    	if [ -d "$p" ]; then
    		ARK_LED_TOPOLOGY="$TOPOLOGY_I2C_MATRIX"
    ```
  - **Depois:** Restringir `TOPOLOGY_I2C_MATRIX` ao nó `aw21018_led` (com `[ -z "${ARK_ROOT:-}" ] && [ -d /sys/bus/i2c/drivers/aw21018 ]` ou `${ARK_ROOT}/sys/...`) até que suporte nativo a `pca96*`/`lp55*` exista, deixando `pca96*`/`lp55*` caírem no caminho padrão `multi_intensity`/sysfs de `TOPOLOGY_DIRECT_PHY`/`TOPOLOGY_GPIO`.
  - **Impacto:** Evita que roteadores com `pca96*`/`lp55*` fiquem com LEDs completamente mudos.

### `ark_led_calibrate_curves()` (`root/usr/lib/ark/led.sh:L145-L183`) — Nota: B
- **O que faz e papel arquitetural:** Para o controlador matricial `aw21018_led`, remove o trigger global (`echo none > trigger`), desabilita o daemon OEM `/etc/init.d/ledd`, grava curvas `breath_time`/`blink_time` conforme `system.led_status.speed`, e habilita/inicia `/etc/init.d/ark-port-ledd`.
- **Contrato / forma correta de chamar:** `ark_led_calibrate_curves`. Requer privilégio `root`. **Efetua mutação em `/etc/rc.d` (Flash) e serviços**, portanto DEVE rodar sob `ark_mutation.lock` (mas `common.sh:L3462` lista `led-calibrate-curves` como read-only — `L1-P1-101`!).
- **Chamadores reais e ordem:** `system.sh:L2197` (`led-calibrate-curves`), `system_hardware_leds.sh:L509`, `led.sh:L198,L271,L568,L597`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-101`:** Chamada por `led-calibrate-curves` (marcado read-only em `common.sh:L3462`) E por `ark_led_sync_runtime()` (`led.sh:L597`, que promete não escrever na Flash!), porém L154–L157 e L177–L180 chamam `/etc/init.d/ledd disable` e `/etc/init.d/ark-port-ledd enable` (modificando symlinks em `/etc/rc.d/` na Flash, sem `ARK_ROOT` guard e sem verificar se `enabled` já está no estado desejado!).
  - L160 ignora `${ARK_ROOT}` em `uci -q get system.led_status.speed`.
- **Confronto com upstream:** OpenWrt `rc.common` expõe `enabled` (`[ -x /etc/init.d/svc ] && /etc/init.d/svc enabled`) para checar estado antes de regravar symlink `/etc/rc.d/` na Flash.
- **Sugestão (`L1-P1-101`):**
  - **Antes (`root/usr/lib/ark/led.sh:L154-L157,L177-L180`):**
    ```sh
    if [ -x /etc/init.d/ledd ]; then
    	/etc/init.d/ledd stop >/dev/null 2>&1 || true
    	/etc/init.d/ledd disable >/dev/null 2>&1 || true
    fi
    ...
    if [ -x /etc/init.d/ark-port-ledd ]; then
    	/etc/init.d/ark-port-ledd enable >/dev/null 2>&1 || true
    	/etc/init.d/ark-port-ledd start >/dev/null 2>&1 || true
    fi
    ```
  - **Depois:** Guardar por `[ -z "${ARK_ROOT:-}" ]`, checar `/etc/init.d/ledd enabled && /etc/init.d/ledd disable` e `/etc/init.d/ark-port-ledd enabled || /etc/init.d/ark-port-ledd enable` (evitando escrita em Flash quando já configurado), e remover `led-calibrate-curves` de `ark_is_readonly_action()`.
  - **Impacto:** Elimina escritas redundantes em Flash/overlay a cada boot, hotplug e troca de cor.

### `ark_led_set_speed()` (`root/usr/lib/ark/led.sh:L186-L207`) — Nota: A
- **O que faz e papel arquitetural:** Normaliza velocidade (`slow`, `normal`, `fast`), persiste `system.led_status.speed` no UCI, recalibra curvas de hardware e reinicia `ark-rainbowd` se o efeito atual for `rainbow`. Imprime `{"success":true,"speed":"..."}`.
- **Contrato / forma correta de chamar:** `ark_led_set_speed <slow|normal|fast|lenta|rapida>`. Espera `ark_mutation.lock` (adquirido por `equipe-dashboard-control` para `set-led-speed`). Exit `0`.
- **Chamadores reais e ordem:** `system.sh:L2204` (`set-led-speed`), `system_hardware_leds.sh:L552` (redirecionando stdout), `led.sh:L533` (redirecionando stdout).
- **Auditoria de engenharia:** Allowlist em L188–L192 garante `$speed` seguro em JSON e UCI. Em `led.sh:L533` (`ark_led_apply_preset custom`), gera 1 `uci commit system` extra antes do segundo `uci commit system` em L552 (2 commits de Flash por alteração).
- **Confronto com upstream:** Padrão UCI `system.@led` do OpenWrt.
- **Sugestão:** Evitar `uci commit` duplicado quando chamado por `ark_led_apply_preset` (ou aceitar flag `--no-commit`).

### `ark_led_start_rainbow()` (`root/usr/lib/ark/led.sh:L210-L231`) — Nota: C
- **O que faz e papel arquitetural:** Grava `effect=rainbow`, `preset=custom`, `enabled=1`, `speed` em `system.led_status` (`uci commit system`), habilita e reinicia `/etc/init.d/ark-rainbowd`, e se não detectar processo via `pgrep`, dispara `/bin/sh /usr/sbin/ark-rainbowd &` como fallback.
- **Contrato / forma correta de chamar:** `ark_led_start_rainbow [speed]`. Mutante (escreve UCI na Flash + gerencia serviço procd). Respeita `ARK_TEST_SINGLE_PASS` e `ARK_ROOT` para pular início de daemon (mas ainda grava UCI em L213–L218!).
- **Chamadores reais e ordem:** `led.sh:L202` (`ark_led_set_speed`), `led.sh:L252` (`ark_led_set_effect`), `led.sh:L535` (`ark_led_apply_preset`), `led.sh:L613` (`ark_led_sync_runtime` — **VIOLAÇÃO DE CONTRATO `L1-P1-105`!**).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-105` (Escrita em Flash durante sync runtime / hotplug WAN):** Quando chamada por `ark_led_sync_runtime()` (L613) ou indiretamente por `ark_led_update_wan_status()` (L674–L675 -> `ark_led_set_effect` -> `ark_led_start_rainbow`), executa `uci set` + `uci commit system` na Flash em cada boot e **duas vezes** em cada hotplug WAN, sem `ark_mutation.lock`!
  - **Achado `L1-P1-103` (Interação quebrada com `ark_led_stop_rainbow` e `ucode`):**
    1. Se `/etc/init.d/ark-rainbowd start` inicia `ucode /usr/lib/ark/ark-rainbowd.uc` (`ark-rainbowd:L8`), `pgrep -f "ark-rainbowd"` (habilitado no OpenWrt `CONFIG_BUSYBOX_DEFAULT_PGREP=y`) casa `ark-rainbowd.uc` se já subiu, mas devido a condição de corrida logo após `start`, L228 pode disparar um segundo processo não gerenciado pelo `procd` (`/bin/sh /usr/sbin/ark-rainbowd >/dev/null 2>&1 &`, faltando `</dev/null`), que depois **não consegue ser parado** por `ark_led_stop_rainbow()` (ver ficha abaixo)!
- **Confronto com upstream:** `CONFIG_BUSYBOX_DEFAULT_PGREP=y` e `CONFIG_BUSYBOX_DEFAULT_PKILL=n` confirmados em OpenWrt 19.07–25.12 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`, L2814–L2819). `procd` expõe `/etc/init.d/ark-rainbowd running` (já usado em `led.sh:L730`).
- **Sugestão (`L1-P1-105`, `L1-P1-103`):** Separar persistência UCI de inicialização runtime (ou pular `uci set/commit` se os valores já estiverem iguais / modo `--runtime-only`), e usar `/etc/init.d/ark-rainbowd running` + `</dev/null` no fallback.
  - **Antes (`root/usr/lib/ark/led.sh:L213-L230`):**
    ```sh
    [ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
    uci -q set "system.led_status.effect=rainbow"
    ...
    uci commit system 2>/dev/null || true
    ...
    if ! pgrep -f "ark-rainbowd" >/dev/null 2>&1 && [ -x /usr/sbin/ark-rainbowd ]; then
    	/bin/sh /usr/sbin/ark-rainbowd >/dev/null 2>&1 &
    fi
    ```
  - **Depois:**
    ```sh
    if [ "${2:-}" != "--runtime-only" ]; then
    	[ -n "$(uci -q get system.led_status)" ] || uci -q set system.led_status=led
    	uci -q set "system.led_status.effect=rainbow"
    	uci -q set "system.led_status.preset=custom"
    	uci -q set "system.led_status.enabled=1"
    	[ -n "$speed" ] && uci -q set "system.led_status.speed=$speed"
    	uci commit system 2>/dev/null || true
    fi
    [ -z "${ARK_TEST_SINGLE_PASS:-}" ] || return 0
    [ -z "${ARK_ROOT:-}" ] || return 0
    if [ -x /etc/init.d/ark-rainbowd ]; then
    	/etc/init.d/ark-rainbowd enabled || /etc/init.d/ark-rainbowd enable >/dev/null 2>&1 || true
    	/etc/init.d/ark-rainbowd restart >/dev/null 2>&1 || /etc/init.d/ark-rainbowd start >/dev/null 2>&1 || true
    elif [ -x /usr/sbin/ark-rainbowd ] && ! pgrep -f "ark-rainbowd" >/dev/null 2>&1; then
    	/bin/sh /usr/sbin/ark-rainbowd </dev/null >/dev/null 2>&1 &
    fi
    ```
  - **Impacto:** Elimina desgaste de Flash em boot/hotplug e elimina corrida de processo duplicado fora do `procd`.

### `ark_led_stop_rainbow()` (`root/usr/lib/ark/led.sh:L233-L240`) — Nota: C
- **O que faz e papel arquitetural:** Para o daemon `ark-rainbowd` via init script procd, `killall` e `pkill`.
- **Contrato / forma correta de chamar:** `ark_led_stop_rainbow`. No-op se `ARK_ROOT` estiver definido.
- **Chamadores reais e ordem:** `led.sh:L258,L450,L487,L537,L540,L558,L600,L618,L623`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-103` (`pkill` inexistente no OpenWrt + `killall` ineficaz):**
    1. `pkill -f "ark-rainbowd"` (L239) **não existe no BusyBox padrão do OpenWrt** (`CONFIG_BUSYBOX_DEFAULT_PKILL=n` nas branches `19.07`, `21.02`, `24.10` e `25.12`) — falha silenciosamente com exit `127`;
    2. `killall ark-rainbowd` (L238) casa apenas `/proc/<pid>/comm == "ark-rainbowd"`. Contudo, o processo fallback disparado em L229 (`/bin/sh /usr/sbin/ark-rainbowd`) tem `comm = "sh"` (ou `comm = "ucode"` após `exec ucode /usr/lib/ark/ark-rainbowd.uc` em `ark-rainbowd:L8`), de modo que `killall ark-rainbowd` **não mata** o processo! Se um fallback órfão rodar fora do `procd`, o LED continua ciclando arco-íris indefinidamente mesmo após o usuário escolher `night` ou `solid`!
    3. Também não desabilita `/etc/init.d/ark-rainbowd` (inofensivo no boot porque `ark-rainbowd.init` checa `effect=rainbow`, mas se UCI não tiver sido atualizado ainda, `service_triggers` em `system` pode reativá-lo).
- **Confronto com upstream:** `CONFIG_BUSYBOX_DEFAULT_PKILL=n` e `CONFIG_BUSYBOX_DEFAULT_PGREP=y` em `openwrt-19.07`, `openwrt-21.02`, `openwrt-24.10` e `openwrt-25.12` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`, L2814–L2819; `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in`, L2829–L2834).
- **Sugestão (`L1-P1-103`):**
  - **Antes (`root/usr/lib/ark/led.sh:L238-L239`):**
    ```sh
    killall ark-rainbowd 2>/dev/null || true
    pkill -f "ark-rainbowd" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    local _rpid
    for _rpid in $(pgrep -f "ark-rainbowd" 2>/dev/null); do
    	[ "$_rpid" != "$$" ] && kill "$_rpid" 2>/dev/null || true
    done
    ```
  - **Impacto:** Funciona em todo OpenWrt 19.07–25.12 usando `pgrep` (habilitado por padrão no BusyBox) e encerra tanto `/bin/sh /usr/sbin/ark-rainbowd` quanto `ucode /usr/lib/ark/ark-rainbowd.uc`.

### `ark_led_set_effect()` (`root/usr/lib/ark/led.sh:L243-L435`) — Nota: C
- **O que faz e papel arquitetural:** Motor universal de efeitos (`solid`, `breathe`, `blink`, `rainbow`, `off`) por zona (`top`, `front`, `ports`, `all`) e topologia (`TOPOLOGY_I2C_MATRIX`, `TOPOLOGY_DIRECT_PHY`, `TOPOLOGY_GPIO`), escrevendo diretamente nos nós sysfs do controlador AW21018, `multi_intensity` (WS2812B/SPI) ou LEDs monocromáticos/GPIO. Imprime JSON de status em `stdout`.
- **Contrato / forma correta de chamar:** `ark_led_set_effect [zone] [color] [effect] [speed]`. Exit `0`.
- **Chamadores reais e ordem:** `system.sh:L2201` (`set-led-effect "$2" "$3" "$4" "$5"`), `system_hardware_leds.sh:L510-L511`, `led.sh:L455,L493-L494,L538,L541,L569,L601,L626,L628,L666-L667,L674-L675,L678-L679`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-104` (JSON sem escaping):** L254–L255 e L432–L433 interpolam `$zone`, `$speed` e `$effect` vindos de argumentos RPC (`system.sh:L2201`) **sem `json_escape()`** nem allowlist! Enviar `set-led-effect 'all","x":1' ...` injeta campos ou quebra o JSON.
  - **Achado `L1-P1-107` (L267 e L394):**
    1. Em `TOPOLOGY_I2C_MATRIX` (L267–L268), fixa `node="$led_base/aw21018_led"` e faz `return 0` silencioso se não existir — quebrando `pca96*`/`pca95*`/`lp55*` detectados em `ark_led_detect_topology()` (e ainda retornando sem imprimir o JSON de L432!).
    2. Em L394 (`for p in "$led_base"/*power* "$led_base"/*status* "$led_base"/*system*; do ... case "$p" in *multi_intensity*|*aw21018*) continue ;; esac`), a condição `*multi_intensity*` **nunca casa**, pois `$p` é o diretório (ex.: `/sys/class/leds/rgb:status`) e `multi_intensity` é um arquivo dentro dele (`$p/multi_intensity`)! Consequentemente, o loop monocromático reconfigura `rgb:status` imediatamente após L361–L388 já tê-lo configurado.
  - **Observação de `>>` em L288–L337:** `echo "..." >> "$node/led"` funciona em sysfs real (`kernfs` ignora `O_APPEND`), mas é atípico e só acumula linhas em mocks de teste (comportamento compatível com `tests/`).
  - **Mapeamento `multi_index` (`L362-L372`):** Cobre `rgb`, `grb` e `bgr`; se um driver reportar 4 canais (ex.: `red green blue white`) ou permutação `rbg`, a checagem por glob pode não casar (limitação moderada).
- **Confronto com upstream:** Linux `Documentation/ABI/testing/sysfs-class-led-multicolor` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-multicolor`) define `multi_index` e `multi_intensity` como arquivos filhos dentro de `/sys/class/leds/<led>/`, confirmando que `*multi_intensity*` no nome do diretório `$p` nunca casa.
- **Sugestão (`L1-P1-104`, `L1-P1-107`):**
  - **Antes (`root/usr/lib/ark/led.sh:L392-L395,L432-L433`):**
    ```sh
    for p in "$led_base"/*power* "$led_base"/*status* "$led_base"/*system*; do
    	[ -e "$p" ] || continue
    	case "$p" in *multi_intensity*|*aw21018*) continue ;; esac
    ...
    printf '{"success":true,"zone":"%s","color":"%s","effect":"%s","topology":"%s"}\n' \
    	"$zone" "$hex_display" "$effect" "$topology"
    ```
  - **Depois:**
    ```sh
    for p in "$led_base"/*power* "$led_base"/*status* "$led_base"/*system*; do
    	[ -e "$p" ] || continue
    	[ -e "$p/multi_intensity" ] && continue
    	case "$p" in *aw21018*) continue ;; esac
    ...
    printf '{"success":true,"zone":"%s","color":"%s","effect":"%s","topology":"%s"}\n' \
    	"$(json_escape "$zone")" "$(json_escape "$hex_display")" "$(json_escape "$effect")" "$(json_escape "$topology")"
    ```
  - **Impacto:** Corrige dupla escrita no LED multicolor `rgb:status` e impede quebra/injeção de JSON.

### `ark_led_apply_preset()` (`root/usr/lib/ark/led.sh:L438-L585`) — Nota: D
- **O que faz e papel arquitetural:** Aplica um dos presets completos (`night`, `alert`, `custom|gamer`, `smart|default`), atualizando sysfs, arquivo sentinela `/etc/config/ark_led_alert_mode`, seções `system.@led` no UCI e invocando `ark_led_update_wan_status`. Emite JSON final `{"success":true,"preset":"..."}`.
- **Contrato / forma correta de chamar:** `ark_led_apply_preset <preset> [custom_hex] [custom_effect] [custom_speed]`. Requer `ark_mutation.lock` (adquirido via `set-led-preset` / `set-led-rgb-color`).
- **Chamadores reais e ordem:** `system_hardware_leds.sh:L553` (com `>/dev/null 2>&1`), `system_hardware_leds.sh:L706` (**SEM redirecionar stdout!**).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-104` (Saída JSON corrompida — múltiplos objetos concatenados + sem escaping):**
    `ark_led_apply_preset()` chama `ark_led_set_effect()` sem `>/dev/null` em L455, L493, L494, L538, L541 e L569, e chama `ark_led_update_wan_status()` (que também chama `ark_led_set_effect()` sem `>/dev/null` em L666–L679!), e ao final imprime L583 `printf '{"success":true,"preset":"%s"}\n' "$preset"` (sem `json_escape`). Quando `set-led-preset smart` chama `set_led_preset` (`system_hardware_leds.sh:L706`), a resposta RPC contém **2 a 4 linhas JSON concatenadas** — JSON inválido para `JSON.parse()`!
  - **Achado `L1-P1-106` (Violação grave de preservação de estado `saved_*`):**
    1. No preset `night` (`L477-L481`): sobrescreve `trigger=none` e `default=0` em **todas** as seções `system.@led` sem salvar os valores originais (`saved_trigger`, `saved_default`);
    2. No preset `default` (`L561-L566`): **deleta permanentemente** todas as seções `system.@led` (`uci -q delete "system.$sec"`) criadas pelo `board.d`/`uci-defaults` de fábrica do roteador! Não há mecanismo para restaurar o estado pré-ARK.
  - **Achado `L1-P2-104` (`L452, L489-L490, L519, L559`):** Cria/remove arquivo não-UCI `/etc/config/ark_led_alert_mode` diretamente em `/etc/config/` ignorando `${ARK_ROOT}` (poluindo `/etc/config` com arquivo de sintaxe não-UCI — deveria ser uma option UCI como `system.led_status.alert_mode=1`!).
- **Confronto com upstream:** Regra de preservação de estado do ARK (`10-spec-driven-governance.md §1`) e OpenWrt UCI `system.@led` (`https://openwrt.org/docs/guide-user/base-system/uci`), onde `/etc/config/` deve conter apenas arquivos de configuração UCI válidos.
- **Sugestão (`L1-P1-104`, `L1-P1-106`, `L1-P2-104`):**
  - **Antes (`root/usr/lib/ark/led.sh:L477-L481,L561-L569,L583`):**
    ```sh
    for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
    	[ "$sec" != "led_status" ] || continue
    	uci -q set "system.$sec.trigger=none"
    	uci -q set "system.$sec.default=0"
    done
    ...
    if [ "$preset" = "default" ]; then
    	for sec in $(uci -q show system 2>/dev/null | grep '=led$' | cut -d. -f2 | cut -d= -f1); do
    		[ "$sec" != "led_status" ] || continue
    		uci -q delete "system.$sec"
    	done
    fi
    ark_led_calibrate_curves
    ark_led_set_effect all "00ff00" breathe
    ...
    printf '{"success":true,"preset":"%s"}\n' "$preset"
    ```
  - **Depois:** Redirecionar todas as chamadas internas (`ark_led_set_effect ... >/dev/null`, `ark_led_update_wan_status >/dev/null`), usar `json_escape "$preset"` em L583, salvar `saved_trigger`/`saved_default` antes de alterar `system.$sec` no `night`, e restaurar `saved_trigger`/`saved_default` no `default`/`smart` em vez de executar `uci delete "system.$sec"`.
  - **Impacto:** Garante JSON único válido para o LuCI e preserva integralmente os LEDs nativos de fábrica do OpenWrt.

### `ark_led_sync_runtime()` (`root/usr/lib/ark/led.sh:L588-L632`) — Nota: C
- **O que faz e papel arquitetural:** Sincroniza o estado dos LEDs em sysfs/daemons a partir do UCI durante o boot/init (`ark-hardware-tune`), prometendo no comentário L587 não gravar UCI na Flash nem precisar de `ark_mutation.lock`.
- **Contrato / forma correta de chamar:** `ark_led_sync_runtime`. Chamada sem argumentos e sem `ark_mutation.lock`.
- **Chamadores reais e ordem:** `root/etc/init.d/ark-hardware-tune:L432-L434`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-105` (Violação direta do contrato "sem gravar UCI na Flash"):**
    1. L613 chama `ark_led_start_rainbow "$cur_spd"` -> que executa 5 `uci set` + **`uci commit system`** na Flash em todo boot/hotplug!
    2. L597 chama `ark_led_calibrate_curves` -> que no AW21018 chama `/etc/init.d/ledd disable` e `/etc/init.d/ark-port-ledd enable` na Flash sem checar se já estão nesse estado!
    3. L630 chama `ark_led_update_wan_status` -> que também pode acionar `ark_led_start_rainbow`!
  - Redirecionamento `>/dev/null 2>&1 || true` em todas as chamadas internas está correto (sem ruído no boot).
- **Confronto com upstream:** OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`) e SPI-NOR Flash JFFS2/overlayfs têm ciclos limitados de escrita; init/hotplug runtime não deve commitar UCI repetidamente.
- **Sugestão (`L1-P1-105`):**
  - **Antes (`root/usr/lib/ark/led.sh:L612-L615`):**
    ```sh
    if [ "$cur_preset" = "rainbow" ] || [ "$cur_eff" = "rainbow" ]; then
    	ark_led_start_rainbow "$cur_spd" >/dev/null 2>&1 || true
    	return 0
    fi
    ```
  - **Depois:**
    ```sh
    if [ "$cur_preset" = "rainbow" ] || [ "$cur_eff" = "rainbow" ]; then
    	ark_led_start_rainbow "$cur_spd" --runtime-only >/dev/null 2>&1 || true
    	return 0
    fi
    ```
  - **Impacto:** Cumpre o contrato de zero escrita em Flash no boot/sync runtime.

### `ark_led_update_wan_status()` (`root/usr/lib/ark/led.sh:L635-L777`) — Nota: C
- **O que faz e papel arquitetural:** Avalia o estado de carrier/link da WAN ativa (`get_active_online_wan_dev` ou rota default / fallback `wan eth1 pppoe-wan`) e atualiza o LED de internet/alerta em topologias AW21018, multicolor `multi_intensity` (WS2812B) e monocromática tradicional.
- **Contrato / forma correta de chamar:** `ark_led_update_wan_status`. Chamada via `equipe-dashboard-control update-wan-led` (classificado como read-only em `common.sh:L3462`, logo **SEM `ark_mutation.lock`**) e por `ark_led_apply_preset()` / `ark_led_sync_runtime()`.
- **Chamadores reais e ordem:** `system_hardware_leds.sh:L49` (invocado por `update-wan-led`, `update-led-alert`, hotplugs `99-ark-led-wan`, `99-ark-router-leds`, `ark-autowan-daemon`), `led.sh:L515,L554,L579,L619,L630`.
- **Auditoria de engenharia:**
  - **Achado `L1-P1-105` (Duplo `uci commit system` + duplo restart sem lock no AW21018, L673–L676):** Quando `cur_preset=rainbow`, chama `ark_led_set_effect top "$cur_color" rainbow` E `ark_led_set_effect front "$cur_color" rainbow` -> ambos chamam `ark_led_start_rainbow()` -> **dois `uci commit system`** (sem `ark_mutation.lock`!) + dois ciclos stop/start de `ark-rainbowd` a cada evento de hotplug WAN!
  - **Achado `L1-P1-106` (3 bugs reais de lógica em hardware não-AW21018 e custom):**
    1. **Modo noturno ignorado (`L708-L776`):** Para WS2812B (`rgb:status` / `multi_intensity`) e monocromático (Cudy WR3000, D-Link DGL-5500), a função **nunca verifica** `system.led_status.preset = night|off` nem `system.led_status.enabled = 0`! Assim, em qualquer hotplug WAN (`99-ark-led-wan`), o roteador **reacende** os LEDs que o usuário apagou no modo noturno! (Mesmo no ramo AW21018 em L671–L672, checa `preset=night|off` mas não `enabled=0`).
    2. **Bug de ordem de canal `bgr` (`L718-L719`):** Em modo alerta no LED `multi_intensity`, L714 detecta `mc_order="bgr"`, mas L718–L719 faz apenas `alert_val="255 0 0"; [ "$mc_order" != "grb" ] || alert_val="0 255 0"` — **esqueceu `bgr`** (`alert_val="0 0 255"`), acendendo **azul** em vez de vermelho! (Diferente de L746, que tratou `bgr` corretamente).
    3. **Efeito `solid` sobrescrito por `breathe` no AW21018 (`L677-L680`):** Se o usuário escolheu `preset=custom` com `effect=solid`, o próximo hotplug WAN chama `ark_led_set_effect top "$cur_color" breathe`, sobrescrevendo a preferência do usuário!
  - **Achado `L1-P1-104`:** Chamadas `ark_led_set_effect` em L666–L680 não redirecionam `stdout`, vazando JSON duplicado quando chamada por `ark_led_apply_preset()`.
  - **Nota sobre `carrier` (`L647-L651`):** Em interfaces virtuais `pppoe-wan` (PPP), `/sys/class/net/pppoe-wan/carrier` geralmente retorna `1` enquanto a interface existe (`UP`), e `0` ou `EINVAL` em Ethernet sem cabo/down — comportamento coerente com Linux `Documentation/ABI/testing/sysfs-class-net:L79-L90`.
- **Confronto com upstream:** Linux `sysfs-class-net` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-net`, L79–L90) e `sysfs-class-led-multicolor` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-multicolor`).
- **Sugestão (`L1-P1-105`, `L1-P1-106`, `L1-P1-104`):**
  - **Antes (`root/usr/lib/ark/led.sh:L671-L682,L718-L720`):**
    ```sh
    case "$cur_preset" in
    	night|off) ;;
    	rainbow)
    		ark_led_set_effect top "$cur_color" rainbow
    		ark_led_set_effect front "$cur_color" rainbow
    		;;
    	*)
    		ark_led_set_effect top "$cur_color" breathe
    		ark_led_set_effect front "$cur_color" solid
    		;;
    esac
    ...
    local alert_val="255 0 0"
    [ "$mc_order" != "grb" ] || alert_val="0 255 0"
    ```
  - **Depois:** Checar `led_enabled`/`cur_preset` (`night|off` ou `enabled=0`) **no início** da função (antes de bifurcar por hardware) retornando `0`; no AW21018 ler `cur_eff` (e no caso `rainbow` apenas garantir `/etc/init.d/ark-rainbowd running || start` sem gravar UCI); redirecionar `ark_led_set_effect ... >/dev/null`; e adicionar `[ "$mc_order" != "bgr" ] || alert_val="0 0 255"` em L719.
  - **Impacto:** Respeita modo noturno em todos os roteadores, corrige cor de alerta BGR, preserva efeito `solid` e elimina 2 commits de Flash por hotplug WAN.


---

## 9. `root/usr/lib/ark/fw4-upnp-resync.sh`

`Funções encontradas: 2 | Funções auditadas: 2/2 (+ execução top-level L57-L58)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/fw4-upnp-resync.sh
# 6:ark_fw4_upnp_resync_hook() {
# 42:ark_fw4_gaming_ports_resync_hook() {
```

**Observação sobre o contrato com `firewall4` (`L1-L4, L57-L58`):** Verificado em `openwrt/firewall4` `root/usr/share/firewall4/main.uc:L117-L130`: `run_includes()` executa cada `include` do tipo `script` via `system(['sh', '-c', 'exec 1000>&-; config() { echo "You cannot use UCI in firewall includes!" >&2; exit 1; }; . \'<path>\''], 30000)`. O arquivo respeita corretamente as restrições do `fw4` (não chama `exit` no top-level, não carrega `/lib/functions.sh`, não chama `config()`, e também é `source`ado diretamente em `root/etc/uci-defaults/99-ark-router-upnp:L56`).

### `ark_fw4_upnp_resync_hook()` (`root/usr/lib/ark/fw4-upnp-resync.sh:L6-L40`) — Nota: B
- **O que faz e papel arquitetural:** Após reload/restart do `fw4`, verifica se `miniupnpd` está rodando com leases ativos em `/var/run/miniupnpd.leases` (ou `/tmp/upnp.leases`) e se a chain `inet fw4 upnp_prerouting` perdeu suas regras `dnat`; em caso positivo, agenda em background (`sleep 4`) o restart de `/etc/init.d/miniupnpd` usando `/tmp/ark_fw4_upnp_resync.lock` para coalescência.
- **Contrato / forma correta de chamar:** Invocada no top-level (`L58`) quando `fw4-upnp-resync.sh` é `source`ado por `fw4` ou `99-ark-router-upnp`. Sempre retorna `0`.
- **Chamadores reais e ordem:** Registrado como `firewall.ark_upnp_resync` (`type=script`, `fw4_compatible=1`, `reload=1`) por `root/etc/uci-defaults/99-ark-router-upnp:L49-L56`, `root/usr/lib/ark/modules/system.sh:L493-L497` e `root/usr/lib/ark/modules/sqm.sh:L575-L581`.
- **Auditoria de engenharia:**
  - **Confirmado contra upstream (sem falso positivo):** No OpenWrt 24.10 e 25.12 (`miniupnpd.init:L170-L176`), o `miniupnpd-nftables` configura exatamente `upnp_table_name=fw4`, `upnp_nat_table_name=fw4`, `upnp_forward_chain=upnp_forward`, `upnp_nat_chain=upnp_prerouting`, `upnp_nat_postrouting_chain=upnp_postrouting`. Portanto `nft list chain inet fw4 upnp_prerouting | grep -q 'dnat'` (`L19,L34`) está **correto** para OpenWrt 24.10/25.12!
  - **Redirecionamento `</dev/null >/dev/null 2>&1 &` (`L31-L37`):** Correto! Evita segurar pipes/FDs do `system(..., 30000)` no `fw4`.
  - **Achado `L1-P1-110` (corrida TOCTOU na expiração do lock e liberação prematura antes do restart):**
    1. L21–L27: se dois reloads do `fw4` ocorrem quando `now_ts - old_ts > 20`, processo A e processo B entram ambos em `if [ $((now_ts - old_ts)) -gt 20 ]`; B faz `rm -rf "$lock_d"` e cria um novo lock em L29, então A (preemptado antes de L25) executa `rm -rf "$lock_d"`, **apagando o lock novo de B**!
    2. L32–L35: o subshell em background faz `sleep 4`, **remove `$lock_d` em L33 ANTES de executar `/etc/init.d/miniupnpd restart` em L35**, permitindo que outro reload durante o restart do `miniupnpd` dispare um segundo `miniupnpd restart` concorrente!
    3. L12–L13 assume `/var/run/miniupnpd.leases` ou `/tmp/upnp.leases` (correto para defaults comuns, embora `upnpd.config.upnp_lease_file` possa ser customizado — não dá para ler UCI dentro de include do `fw4`, limitação esperada).
    4. Lock em `/tmp/ark_fw4_upnp_resync.lock` (`/tmp` world-writable `1777`); um diretório privado `/var/run/ark/` evita interferência externa.
- **Confronto com upstream:**
  - `openwrt/firewall4` `root/usr/share/firewall4/main.uc:L117-L130` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/main.uc`) e `root/sbin/fw4:L19-L41` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4`);
  - `openwrt/packages` `net/miniupnpd/files/miniupnpd.init:L170-L176` em `openwrt-24.10` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`) e `openwrt-25.12` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.init`).
- **Sugestão (`L1-P1-110`):** Usar `flock -xn 9` (ou remoção segura do lock **após** `/etc/init.d/miniupnpd restart` com reap atômico `mkdir "$lock_d/reap"`):
  - **Antes (`root/usr/lib/ark/fw4-upnp-resync.sh:L21-L38`):**
    ```sh
    if [ -d "$lock_d" ] && [ -r "$lock_d/ts" ]; then
    	...
    	if [ "$now_ts" -gt 0 ] && [ $((now_ts - old_ts)) -gt 20 ]; then
    		rm -rf "$lock_d" 2>/dev/null || true
    	fi
    fi
    if mkdir "$lock_d" 2>/dev/null; then
    	printf '%s\n' "$now_ts" > "$lock_d/ts" 2>/dev/null || true
    	(
    		sleep 4
    		rm -rf "$lock_d" 2>/dev/null || true
    		if pidof miniupnpd >/dev/null 2>&1 && ! nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat'; then
    			/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
    		fi
    	) </dev/null >/dev/null 2>&1 &
    fi
    ```
  - **Depois:**
    ```sh
    (
    	flock -xn 9 || exit 0
    	sleep 4
    	if pidof miniupnpd >/dev/null 2>&1 && ! nft list chain inet fw4 upnp_prerouting 2>/dev/null | grep -q 'dnat'; then
    		/etc/init.d/miniupnpd restart >/dev/null 2>&1 || true
    	fi
    ) 9>/var/lock/ark_fw4_upnp_resync.flock </dev/null >/dev/null 2>&1 &
    ```
  - **Impacto:** Elimina TOCTOU, mantém a exclusão mútua durante todo o `miniupnpd restart` e libera automaticamente no kernel em caso de morte súbita.

### `ark_fw4_gaming_ports_resync_hook()` (`root/usr/lib/ark/fw4-upnp-resync.sh:L42-L55`) — Nota: C
- **O que faz e papel arquitetural:** Reaplica as chains nftables `ark_gaming_ports` e `ark_gaming_forward` (DSCP CS4 + CONNMARK `0x000000a0`) a partir de `${ARK_ROOT:-}/tmp/ark_gaming_ports.nft` quando um reload do `fw4` recria `table inet fw4` apagando as chains dinâmicas.
- **Contrato / forma correta de chamar:** Invocada no top-level (`L57`). Requer `/tmp/ark_gaming_ports.nft` e `/tmp/ark_sqm_gaming_ports.state` (criados por `sqm.sh:L553`). Retorna `0`.
- **Chamadores reais e ordem:** Top-level de `fw4-upnp-resync.sh:L57` (chamado pelo `fw4` e `99-ark-router-upnp:L56`).
- **Auditoria de engenharia:**
  - **Confirmado contra upstream (sem falso positivo):** No `nftables`, `mark_type` usa `.basefmt = "0x%.8Zx"` (`src/datatype.c`), portanto `nft list chain inet fw4 ark_gaming_ports` imprime efetivamente `0x000000a0`, tornando L48 (`grep -q '0x000000a0'`) **correto**.
  - **Achado `L1-P0-104` (confiança em arquivo em `/tmp` world-writable `1777`):** L53 executa `nft -f /tmp/ark_gaming_ports.nft` como `root` sem verificar propriedade (`uid=0`), symlink (`[ ! -L "$nft_f" ]`) nem residir em diretório `0700`. Um processo local não-root comprometido pode criar `/tmp/ark_gaming_ports.nft` (ou symlink) e injetar regras arbitrárias no firewall `nftables` (ex.: `accept` total em `input`/`forward`) no próximo reload do `fw4`!
  - **Achado `L1-P1-110` (janela não-atômica em L49–L53):** Executa 4 chamadas separadas `nft flush chain` / `nft delete chain` antes de `nft -f "$nft_f"`, criando janela sem classificação de pacotes (além de 5 forks de `nft` em vez de 1 única transação atômica `nft -f` contendo `add chain ...; flush chain ...;` ou `delete` + `add` no mesmo batch).
- **Confronto com upstream:** `nftables` executa cada arquivo `nft -f` em uma única transação atômica Netlink (`NFNL_MSG_BATCH_BEGIN`/`COMMIT`) (`https://wiki.nftables.org/wiki-nftables/index.php/Setting_packet_metainformation`).
- **Sugestão (`L1-P0-104`, `L1-P1-110`):** Armazenar `ark_gaming_ports.nft` em diretório `0700 root:root` (ex.: `/var/run/ark/gaming_ports.nft`, ou `/etc/nftables.d/` / `/usr/share/nftables.d/table-post/` gerenciado nativamente pelo `fw4`!), verificar `[ ! -L "$nft_f" ]`, e consolidar `flush` + recriação em 1 único `nft -f` atômico:
  - **Antes (`root/usr/lib/ark/fw4-upnp-resync.sh:L43-L54`):**
    ```sh
    local nft_f="${ARK_ROOT:-}/tmp/ark_gaming_ports.nft" state_f="${ARK_ROOT:-}/tmp/ark_sqm_gaming_ports.state"
    ...
    nft flush chain inet fw4 ark_gaming_ports 2>/dev/null || true
    nft delete chain inet fw4 ark_gaming_ports 2>/dev/null || true
    nft flush chain inet fw4 ark_gaming_forward 2>/dev/null || true
    nft delete chain inet fw4 ark_gaming_forward 2>/dev/null || true
    nft -f "$nft_f" 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    local nft_f="${ARK_ROOT:-}/var/run/ark/gaming_ports.nft" state_f="${ARK_ROOT:-}/var/run/ark/sqm_gaming_ports.state"
    [ -f "$nft_f" ] && [ ! -L "$nft_f" ] && [ -s "$nft_f" ] || return 0
    [ -f "$state_f" ] && [ ! -L "$state_f" ] || return 0
    ...
    {
    	printf 'add chain inet fw4 ark_gaming_ports\nflush chain inet fw4 ark_gaming_ports\n'
    	printf 'add chain inet fw4 ark_gaming_forward\nflush chain inet fw4 ark_gaming_forward\n'
    	cat "$nft_f"
    } | nft -f - 2>/dev/null || true
    ```
  - **Impacto:** Elimina injeção de regras via `/tmp`, garante atomicidade transacional do kernel Netfilter e reduz de 5 para 1 processo `nft`.

---

## 10. `root/usr/lib/ark/fw3-resync.sh`

`Funções encontradas: 1 | Funções auditadas: 1/1 (+ guardas top-level L6-L8, L20)`

Comando de contagem:
```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/fw3-resync.sh
# 10:_ark_fw3_resync_run() {
```

### Guardas top-level (`root/usr/lib/ark/fw3-resync.sh:L1-L8,L20`) — Nota: A
- **O que faz e papel arquitetural:** Aborta imediatamente se `fw4` estiver instalado (`/sbin/fw4` ou `fw4` no `PATH`) ou se `iptables` estiver ausente, e invoca `_ark_fw3_resync_run || true` em L20.
- **Contrato / forma correta de chamar:** Registrado como `firewall.ark_fw3_resync` (`type=script`, `reload=1`). Executado pelo `fw3` via `system("config() { ... exit 1; }; . /usr/lib/ark/fw3-resync.sh")` (`includes.c:L180-L203`).
- **Chamadores reais e ordem:** Registrado por `root/usr/lib/ark/hw-tune.sh:L1512-L1516` e `root/usr/lib/ark/modules/sqm.sh:L614-L619`.
- **Auditoria de engenharia:** Como o `fw3` executa cada include em um `system()` próprio, `exit 0` em L6–L8 não interrompe outros includes do `fw3`; entretanto, caso algum script venha a fazer `source` direto de `fw3-resync.sh` (como `99-ark-router-upnp` faz com `fw4-upnp-resync.sh`), `exit 0` no top-level encerraria o chamador — mover as guardas para dentro de `_ark_fw3_resync_run()` com `return 0` elimina o risco.
- **Confronto com upstream:** `openwrt/firewall3` `includes.c:L180-L222` (`https://raw.githubusercontent.com/openwrt/firewall3/master/includes.c`).
- **Sugestão:** Mover as 3 checagens de L6–L8 para o início de `_ark_fw3_resync_run()` usando `return 0` (ver ficha abaixo).

### `_ark_fw3_resync_run()` (`root/usr/lib/ark/fw3-resync.sh:L10-L18`) — Nota: D
- **O que faz e papel arquitetural:** Hook de reload para Firewall3 (`iptables`/`ip6tables`, OpenWrt 19.07–21.02 / QSDK) que reaplica até 3 scripts runtime de regras (`ark_gaming_ports_fw3.sh`, `ark-prio-devices-fw3.sh`, `ark-hybrid-offload-fw3.sh`) caso o sistema não esteja usando `fw4`.
- **Contrato / forma correta de chamar:** Registrado como `firewall.ark_fw3_resync` (`type=script`, `reload=1`). Executado pelo `fw3` via `system("config() { ... exit 1; }; . /usr/lib/ark/fw3-resync.sh")`. Exit `0`.
- **Chamadores reais e ordem:** Registrado por `root/usr/lib/ark/hw-tune.sh:L1512-L1516` e `root/usr/lib/ark/modules/sqm.sh:L614-L619`. Os scripts em `/tmp/` são gravados por `sqm.sh:L584` e `hw-tune.sh:L1527,L1611`.
- **Auditoria de engenharia:**
  - **Achado `L1-P0-104` (Execução arbitrária de código como `root` a partir de `/tmp` world-writable `1777`):**
    L12–L16 executa diretamente `/bin/sh "$f"` como `root` para 3 caminhos fixos em `/tmp`:
    `/tmp/ark_gaming_ports_fw3.sh`, `/tmp/ark-prio-devices-fw3.sh`, `/tmp/ark-hybrid-offload-fw3.sh` — **sem verificar** `[ ! -L "$f" ]`, propriedade `root` (`uid=0`), permissões não-graváveis por grupo/outros, nem diretório privado `0700`!
    Em qualquer roteador OpenWrt 19.07–21.02/QSDK onde exista serviço não-root (`nobody`, `dnsmasq`, `transmission`, `ksmbd`, CGI) ou usuário local, basta criar um desses arquivos em `/tmp` (antes mesmo de a feature ser ativada!) para obter **escalação local para `root` (execução arbitrária de shell)** no próximo `fw3 reload`!
  - **Detecção de firewall (`L6-L8`):** Usa `[ -x /sbin/fw4 ]` e `command -v fw4` diretamente em vez de `ark_firewall_engine()` (justificável porque includes do `fw3` não carregam `common.sh`, mas deve evitar `exit 0` no top-level caso algum script venha a fazer `source` diretamente — no `fw3` `includes.c:L180-L203`, cada include roda em `system()` isolado, então `exit 0` não quebra outros includes do `fw3`).
- **Confronto com upstream:** `openwrt/firewall3` `includes.c:L180-L222` (`https://raw.githubusercontent.com/openwrt/firewall3/master/includes.c`): `TEMPLATE` executa `. %s` dentro de `system(buf)` como `root`.
- **Sugestão (`L1-P0-104`):** Mover a gravação e leitura desses 3 scripts para diretório privado criado com `mkdir -m 0700 -p /var/run/ark/fw3` (e validar proprietário `0` + `! -L` + não-gravável por `g`/`o` antes de executar):
  - **Antes (`root/usr/lib/ark/fw3-resync.sh:L6-L20`):**
    ```sh
    [ -x /sbin/fw4 ] && exit 0
    command -v fw4 >/dev/null 2>&1 && exit 0
    command -v iptables >/dev/null 2>&1 || exit 0

    _ark_fw3_resync_run() {
    	local f
    	for f in /tmp/ark_gaming_ports_fw3.sh /tmp/ark-prio-devices-fw3.sh /tmp/ark-hybrid-offload-fw3.sh; do
    		if [ -s "$f" ]; then
    			/bin/sh "$f" >/dev/null 2>&1 || true
    		fi
    	done
    	return 0
    }
    _ark_fw3_resync_run || true
    ```
  - **Depois:**
    ```sh
    _ark_fw3_resync_run() {
    	local d="/var/run/ark/fw3" f
    	[ -x /sbin/fw4 ] && return 0
    	command -v fw4 >/dev/null 2>&1 && return 0
    	command -v iptables >/dev/null 2>&1 || return 0
    	[ -d "$d" ] && [ ! -L "$d" ] || return 0
    	for f in "$d/ark_gaming_ports_fw3.sh" "$d/ark-prio-devices-fw3.sh" "$d/ark-hybrid-offload-fw3.sh"; do
    		if [ -f "$f" ] && [ ! -L "$f" ] && [ -s "$f" ] && [ -O "$f" ]; then
    			/bin/sh "$f" >/dev/null 2>&1 || true
    		fi
    	done
    	return 0
    }
    _ark_fw3_resync_run || true
    ```
  - **Impacto:** Fecha vetor direto de escalação de privilégio para `root` via `/tmp` (atualizando em conjunto `sqm.sh:L584` e `hw-tune.sh:L1527,L1611` para gravar em `/var/run/ark/fw3/` com `umask 077`).

---

## 11. Scripts de Hotplug (`/etc/hotplug.d/iface/*` e `/etc/hotplug.d/net/*`)

`Funções encontradas: 0 (nos 4 scripts) | Funções auditadas: 0/0 (4 scripts completos + blocos lógicos)`

**Verificação upstream comum (evitando falso positivo):** Em OpenWrt 24.10 e 25.12 (`package/base-files/files/sbin/hotplug-call:L14-L18`), `/sbin/hotplug-call` executa cada arquivo em subshell isolado: `for script in $(ls /etc/hotplug.d/$1/* 2>&-); do ( [ -f $script ] && . $script ); done`. Portanto, `exit 0` dentro de um hotplug **não** aborta scripts subsequentes no mesmo diretório.

### `root/etc/hotplug.d/iface/95-ark-cache-invalidate` (`L1-L14`; bloco cache `L4` + bloco `https-dns-proxy` `L6-L12`) — Nota: C
- **O que faz e papel arquitetural:** Invalida arquivos de cache de telemetria em `/tmp/` em eventos de interface lógica (`netifd`) e, quando `INTERFACE` casa `wan*` com `ACTION=ifup`, dispara em background `reload || restart` do serviço `/etc/init.d/https-dns-proxy` se estiver rodando.
- **Contrato / forma correta de chamar:** Invocado por `netifd` via `/sbin/hotplug-call iface` com `$ACTION`, `$INTERFACE`, `$DEVICE`.
- **Chamadores reais e ordem:** `netifd` `interface-event.c` (`ifup`, `ifdown`, `ifupdate`, `iflink`, `free`, `reload`, `create`).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-111` (invalidação incompleta + execução em todo evento + duplo reload de `https-dns-proxy`):**
    1. L4 roda em **qualquer** `$ACTION` e **qualquer** `$INTERFACE` (inclusive `loopback`, `free`, `create`), e omite caches existentes em `ark_invalidate_caches()` (`common.sh:L3553-L3560`): não remove `/tmp/ark-features.cache`, `/tmp/ark-router-features.json`, `/tmp/ark-fp-cache.ts`, `/tmp/ark-hw-cache.json`, `/tmp/ark-perf-cache.json`, `/tmp/ark-stations-cache.json`, `/tmp/ark_dashboard_cache.json` (remover só `.ts` basta para o fast-path de `equipe-dashboard-control`, mas deixa arquivos `.json` stale se algum consumidor ler direto, além de `ark-features.cache` não ter `.ts` e ficar obsoleto após mudança de WAN!).
    2. L6–L12: `https-dns-proxy` no OpenWrt 24.10/25.12 **já registra** `procd_add_interface_trigger "interface.*" "$wan" "/etc/init.d/https-dns-proxy" reload` em seu próprio init script! Disparar `(/etc/init.d/https-dns-proxy reload || /etc/init.d/https-dns-proxy restart) &` aqui cria uma **corrida de duplo reload/restart** justamente no `ifup` da WAN (derrubando resolução DoH no momento de reconexão!).
    3. Em L8, `pgrep -f 'https-dns-proxy'` funciona no OpenWrt (`CONFIG_BUSYBOX_DEFAULT_PGREP=y`), mas `pidof https-dns-proxy` ou `/etc/init.d/https-dns-proxy running` evita falso positivo por comando que contenha a substring `https-dns-proxy` na cmdline.
- **Confronto com upstream:**
  - `openwrt/packages` `openwrt-24.10` `net/https-dns-proxy/files/etc/init.d/https-dns-proxy:L453-L474` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`): comprova `procd_add_interface_trigger "interface.*" "$i" "/etc/init.d/${packageName}" reload`;
  - `openwrt/netifd` `interface-event.c:L34-L43` (`https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c`): lista todos os 8 eventos `iface`.
- **Sugestão (`L1-P1-111`):**
  - **Antes (`root/etc/hotplug.d/iface/95-ark-cache-invalidate:L4-L12`):**
    ```sh
    rm -f /tmp/ark-hw-cache.ts /tmp/ark-stations-cache.ts /tmp/ark-perf-cache.ts /tmp/ark-mwan-cache.ts /tmp/ark-mwan-cache.json /tmp/ark-lan-cache.ts /tmp/ark-lan-cache.json /tmp/equipe-traffic-wan.cache /tmp/equipe-traffic-wan.ts 2>/dev/null || true

    case "${INTERFACE:-}" in
    	wan*)
    		if [ "${ACTION:-}" = "ifup" ] && [ -x /etc/init.d/https-dns-proxy ] && pgrep -f 'https-dns-proxy' >/dev/null 2>&1; then
    			(/etc/init.d/https-dns-proxy reload >/dev/null 2>&1 || /etc/init.d/https-dns-proxy restart >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &
    		fi
    		;;
    esac
    ```
  - **Depois:**
    ```sh
    [ "${INTERFACE:-}" = "loopback" ] && exit 0
    case "${ACTION:-}" in
    	ifup|ifdown|ifupdate|iflink)
    		rm -f /tmp/ark-hw-cache.ts /tmp/ark-hw-cache.json /tmp/ark-stations-cache.ts /tmp/ark-perf-cache.ts /tmp/ark-mwan-cache.ts /tmp/ark-mwan-cache.json /tmp/ark-lan-cache.ts /tmp/ark-lan-cache.json /tmp/ark-features.cache /tmp/ark-router-features.json /tmp/equipe-traffic-wan.cache /tmp/equipe-traffic-wan.ts 2>/dev/null || true
    		;;
    esac
    ```
    (Remover o restart duplicado de `https-dns-proxy` ou restringi-lo a `wan2*` se `https-dns-proxy` não monitorar WAN secundária, usando `/etc/init.d/https-dns-proxy running`).
  - **Impacto:** Alinha invalidação de caches (incluindo `ark-features.cache`), elimina I/O inútil em `loopback`/`free` e elimina corrida de duplo reload do DoH proxy.

### `root/etc/hotplug.d/net/95-ark-cache-invalidate` (`L1-L4`) — Nota: B
- **O que faz e papel arquitetural:** Invalida caches em `/tmp/` a cada evento `net` do kernel/procd.
- **Contrato / forma correta de chamar:** Invocado por `procd` (`hotplug.json`) via `/sbin/hotplug-call net` em eventos `SUBSYSTEM=net`.
- **Chamadores reais e ordem:** `procd` `hotplug.json:L94-L97` -> `/sbin/hotplug-call net`.
- **Auditoria de engenharia:** **Achado `L1-P1-111`:** Executa `rm -f` em qualquer `$ACTION` e qualquer interface (inclusive `lo`, `ifb*`, `veth*`), e omite `/tmp/ark-mwan-cache.*` e `/tmp/ark-features.cache` (inconsistente com a variante `iface/` e com `ark_invalidate_caches()`).
- **Confronto com upstream:** `openwrt/openwrt` `openwrt-24.10` `package/system/procd/files/hotplug.json:L94-L97` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json`).
- **Sugestão (`L1-P1-111`):**
  - **Antes (`root/etc/hotplug.d/net/95-ark-cache-invalidate:L4`):**
    ```sh
    rm -f /tmp/ark-hw-cache.ts /tmp/ark-stations-cache.ts /tmp/ark-perf-cache.ts /tmp/ark-lan-cache.ts /tmp/ark-lan-cache.json /tmp/equipe-traffic-wan.cache /tmp/equipe-traffic-wan.ts 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    case "${INTERFACE:-}" in lo|ifb*|veth*) exit 0 ;; esac
    rm -f /tmp/ark-hw-cache.ts /tmp/ark-hw-cache.json /tmp/ark-stations-cache.ts /tmp/ark-perf-cache.ts /tmp/ark-mwan-cache.ts /tmp/ark-mwan-cache.json /tmp/ark-lan-cache.ts /tmp/ark-lan-cache.json /tmp/ark-features.cache /tmp/equipe-traffic-wan.cache /tmp/equipe-traffic-wan.ts 2>/dev/null || true
    ```
  - **Impacto:** Alinha invalidação com `iface/95-ark-cache-invalidate` e `ark_invalidate_caches()` evitando trabalho em `lo`/`ifb*`.

### `root/etc/hotplug.d/iface/99-ark-led-wan` (`L1-L8`) — Nota: B
- **O que faz e papel arquitetural:** Dispara `/usr/sbin/equipe-dashboard-control update-wan-led &` em background quando `wan*`, `lan` ou `rescue` sofrem `ifup` ou `ifdown`.
- **Contrato / forma correta de chamar:** Invocado por `/sbin/hotplug-call iface` (`$ACTION`, `$INTERFACE`).
- **Chamadores reais e ordem:** `netifd` `interface-event.c`. (Nota: `root/etc/uci-defaults/99-ark-router-leds:L13` também cria/sobrescreve ou referencia um script equivalente).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-112`:**
    1. **Falta `</dev/null` (`L6`):** `/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &` mantém `stdin` herdado do `hotplug-call`;
    2. **Sem debounce/coalescência nem fast-path:** Em flap de WAN/PPPoE ou boot multi-WAN, múltiplos processos `equipe-dashboard-control update-wan-led` são disparados em paralelo, cada um carregando `common.sh` (3798 linhas) + `logging.sh` + `validation.sh` + `system.sh` + `system_hardware_leds.sh` + `led.sh` (~8500 linhas de shell!), gerando picos de CPU/RAM e corridas na escrita sysfs/UCI (em especial o bug `L1-P1-105` no modo `rainbow`);
    3. **Ignora `ACTION=iflink` (`L3`):** Quando um cabo Ethernet da WAN é desconectado/conectado em link estático (sem perder IP ainda) ou reconecta L1, `netifd` emite `iflink` (`interface-event.c:L41`) antes de `ifup`/`ifdown`.
- **Confronto com upstream:** `openwrt/netifd` `interface-event.c:L34-L43` (`https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c`) e `openwrt/openwrt` `sbin/hotplug-call` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`).
- **Sugestão (`L1-P1-112`):**
  - **Antes (`root/etc/hotplug.d/iface/99-ark-led-wan:L3-L8`):**
    ```sh
    [ "$ACTION" = "ifup" ] || [ "$ACTION" = "ifdown" ] || exit 0
    case "$INTERFACE" in
    	wan*|lan|rescue)
    		/usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &
    		;;
    esac
    ```
  - **Depois:**
    ```sh
    case "${ACTION:-}" in
    	ifup|ifdown|iflink) ;;
    	*) exit 0 ;;
    esac
    case "${INTERFACE:-}" in
    	wan*|lan|rescue)
    		(flock -xn 9 || exit 0; /usr/sbin/equipe-dashboard-control update-wan-led) 9>/var/lock/ark-led-wan.flock </dev/null >/dev/null 2>&1 &
    		;;
    esac
    ```
  - **Impacto:** Elimina tempestade paralela de processos pesados em flapping de WAN e reage também a `iflink`.

### `root/etc/hotplug.d/net/99-ark-led-wan` (`L1-L7`) — Nota: C
- **O que faz e papel arquitetural:** Tenta reagir a eventos de plug/unplug de cabo (`add`, `remove`, `change`) em interfaces não-filtradas disparando `/usr/sbin/equipe-dashboard-control update-wan-led &`.
- **Contrato / forma correta de chamar:** Invocado por `/sbin/hotplug-call net` (`$ACTION`, `$INTERFACE`).
- **Chamadores reais e ordem:** `procd` `hotplug.json` (`SUBSYSTEM=net`).
- **Auditoria de engenharia:**
  - **Achado `L1-P1-112` (premissa incorreta sobre eventos do kernel + tempestade de forks no boot):**
    1. O comentário L2 diz `# Netdev Carrier / Cable LED Dynamic Update` e L3 filtra `add|remove|change`. **No kernel Linux (`net/core/link_watch.c:L172-L178` e `net/core/net-sysfs.c:L2000-L2059`), mudanças de carrier de cabo Ethernet disparam `RTNETLINK` (`RTM_NEWLINK` via `netdev_state_change()`), NÃO `kobject_uevent(KOBJ_CHANGE)`!** Logo plugar/desplugar um cabo RJ45 raramente dispara `hotplug.d/net` `change` — quem dispara `hotplug.d/net` em massa são eventos `add`/`remove` durante o boot/Wi-Fi/VLAN/PPPoE/DSA (ex.: `eth0`, `eth1`, `lan1`..`lan4`, `wan`, `pppoe-wan`, `eth0.10`);
    2. Durante o boot, a criação de `eth0`, `eth1`, `wan`, `lan1..lan4` dispara **6+ instâncias simultâneas** de `equipe-dashboard-control update-wan-led` sem `</dev/null`, sem `flock` e sem debounce, todas competindo por CPU no boot!
- **Confronto com upstream:** Linux v6.12 `net/core/link_watch.c:L172-L178` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/link_watch.c`) e `net/core/net-sysfs.c:L2000-L2059` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c`).
- **Sugestão (`L1-P1-112`):**
  - **Antes (`root/etc/hotplug.d/net/99-ark-led-wan:L3-L7`):**
    ```sh
    [ "$ACTION" = "add" ] || [ "$ACTION" = "remove" ] || [ "$ACTION" = "change" ] || exit 0
    case "${INTERFACE:-}" in
    	lo|ifb*|wlan*|phy*|ath*|ra*|mld*|wg*|zt*|tun*|tap*|br-*) exit 0 ;;
    esac
    /usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &
    ```
  - **Depois:**
    ```sh
    case "${ACTION:-}" in add|remove|change) ;; *) exit 0 ;; esac
    case "${INTERFACE:-}" in
    	lo|ifb*|wlan*|phy*|ath*|ra*|mld*|wg*|zt*|tun*|tap*|br-*|lan[0-9]*) exit 0 ;;
    esac
    (flock -xn 9 || exit 0; /usr/sbin/equipe-dashboard-control update-wan-led) 9>/var/lock/ark-led-wan.flock </dev/null >/dev/null 2>&1 &
    ```
  - **Impacto:** Elimina rajada de 6+ processos paralelos no boot e compartilha serialização `flock` com `iface/99-ark-led-wan`.

---

## 12. Defaults UCI (`root/etc/config/*`) — Validação Opção-a-Opção vs Consumidores

Todos os 4 arquivos estão listados em `conffiles` do `Makefile:L67-L73` (preservados em `sysupgrade`) e possuem modo `100644` no Git (`git ls-files -s root/etc/config/`).

### 12.1 `root/etc/config/equipe_dashboard` (`L1-L41`) — Nota: B
- **O que faz e papel arquitetural:** Configuração central do painel ARK Router (preferências visuais/idioma/perfil/ping, visibilidade de 5 features e configuração completa do daemon `ark-netwatchd`).
- **Auditoria opção-a-opção vs consumidores reais:**
  - **Seção `settings 'main'` (`L1-L11`):** Todas as 10 opções são efetivamente consumidas:
    `language` (`header.ut:L112`, `header.htm:L109`, `ezsetup.sh:L1432,L2332`), `title` (`ezsetup.sh:L2065`, `system.js:L69`), `appearance` (`ezsetup.sh:L1867,L2382`), `primary` (`ezsetup.sh:L1868`), `secondary` (`ezsetup.sh:L2065`), `operation_profile` (`ezsetup.sh:L2065`), `theme_customized` (`ezsetup.sh:L2065`), `user_theme` (`ezsetup.sh:L2735,L2749`), `ping_target` (`network.sh:L2733,L2765`, `network_ipv6_mwan.sh:L1962`), `ping_custom_ip` (`network.sh:L2734,L2768`, `network_ipv6_mwan.sh:L1964`). **0 órfãs.**
  - **Seções `feature '{sqm,mwan3,nlbwmon,upnp,wireguard}'` (`L13-L26`):** Todas com `option hidden '0'`, consumidas genericamente por `hidden()` (`common.sh:L424`: `uci -q get equipe_dashboard.$1.hidden`) e `ezsetup.sh:L2393`. **0 órfãs.**
  - **Seção `netwatch 'netwatch'` (`L28-L40`):** Todas as 12 opções (`enabled`, `mode`, `duration_value`, `interval_sec`, `probe_mode`, `wan_iface`, `auto_gateway`, `on_drop_traceroute`, `storage_policy`, `started_at`, `stop_at`, `targets`) têm de 10 a 46 ocorrências em `ark-netwatchd.uc`, `modules/netwatch.sh`, `init.d/ark-netwatch` e `src/modules/netwatch.js`. **0 órfãs.**
  - **Achado de segurança relacionado a `L1-P1-113`:** Em runtime, outros módulos gravam segredos em `equipe_dashboard` (`equipe_dashboard.mesh.cluster_token` e `equipe_dashboard.ipv6.warp_privkey`), porém `equipe_dashboard` tem permissão `0644` (legível por qualquer processo não-root) e está listado no bloco `read.uci` de `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42`, expondo `cluster_token` e `warp_privkey` a qualquer sessão com leitura UCI.
- **Confronto com upstream:** `https://openwrt.org/docs/guide-user/base-system/uci` e ACL `rpcd` UCI (`luci-app-equipe-dashboard.json:L42`).
- **Sugestão (`L1-P1-113`):**
  - **Antes (`root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42`):** `"uci": [ ..., "equipe_dashboard", ..., "starlink_telemetry", ... ]` com segredos `mesh.cluster_token` e `ipv6.warp_privkey` gravados dentro de `/etc/config/equipe_dashboard` (`0644`).
  - **Depois:** Mover `mesh.cluster_token` e `ipv6.warp_privkey` para `/etc/config/ark_secrets` (`chmod 0600`) ausente de `read.uci`.
  - **Impacto:** Impede vazamento de token Mesh e chave privada WireGuard/WARP para processos não-root ou sessões LuCI somente-leitura.

### 12.2 `root/etc/config/equipe_devices` (`L1`) — Nota: A
- **O que faz e papel arquitetural:** Armazena metadados persistentes por dispositivo (nome amigável, limites de banda, DNS customizado, rota WAN, controle parental, protocolo IPv6/NAT64 e favoritos WoL).
- **Auditoria do schema dinâmico vs consumidores reais:**
  - Arquivo default contém apenas comentário (`# Nomes amigaveis salvos pelo ARK Router`).
  - Consumidores: `devices.sh:L1971-L2249` (`device_<MAC_UPPER>` com `mac`, `name`, `custom_dns`, `saved_v4_ip`, `wan_route`, `limit_enabled`, `limit_down`, `limit_up`, `limit_lan_bypass`, `parental_mode`, `parental_block`, `safesearch`, `blocked_services`, `ipv6_allowed`, `ip_protocol`, `saved_ip_protocol`), `network_ipv6_mwan.sh:L678-L1811`, `common.sh:L1940-L1943`, `system.sh:L175,L216`, `doctor.sh:L1423,L1433`, `ark-mesh-export:L272-L273`, `storage_wol.sh:L849-L866`.
  - **Achado `L1-P2-105`:** Dualidade de chave entre `device_<MAC_UPPER>` (padrão atual em `devices.sh:L2080` e `storage_wol.sh:L850`) e legado `dev_<mac_lower>` (`storage_wol.sh:L849,L865` tenta limpar ambos) — sem documentação de schema no arquivo ou cabeçalho.
- **Confronto com upstream:** OpenWrt UCI exige nomes de seção `[A-Za-z0-9_]+` (`https://openwrt.org/docs/guide-user/base-system/uci`), atendido por `device_<HEX>`.
- **Sugestão (`L1-P2-105`):** Documentar o schema canônico (`device_<MAC_HEX_UPPER>`) no cabeçalho e migrar eventuais seções legadas `dev_*` em `uci-defaults`.

### 12.3 `root/etc/config/qos_equipe` (`L1-L5`) — Nota: B
- **O que faz e papel arquitetural:** Define o limite de largura de banda (`tc tbf`/`police`) da rede Wi-Fi visitante (`config guest_limit 'guest'`).
- **Auditoria opção-a-opção vs consumidores reais:**
  - Todas as 3 opções (`enabled '1'`, `upload_kbps '1500'`, `download_kbps '0'`) são consumidas em `sqm.sh:L1351-L1353` (`apply_guest_tc_limit`), `ezsetup.sh:L243` e `src/modules/lifecycle.js:L272`. **0 órfãs.**
  - **Achado `L1-P2-105` (`L2-L3`):** Vem com `option enabled '1'` e `option upload_kbps '1500'` habilitados por padrão mesmo em instalações novas sem rede visitante! Como `ezsetup.sh:L243` checa `[ "$(uci -q get qos_equipe.guest.enabled)" = 1 ]`, a feature `custom_qos` aparece como ativa antes de o usuário configurá-la, e ao criar a primeira rede visitante já aplica cap silencioso de 1,5 Mbps de upload sem aviso.
- **Confronto com upstream:** OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão (`L1-P2-105`):**
  - **Antes (`root/etc/config/qos_equipe:L1-L4`):**
    ```uci
    config guest_limit 'guest'
    	option enabled '1'
    	option upload_kbps '1500'
    	option download_kbps '0'
    ```
  - **Depois:**
    ```uci
    config guest_limit 'guest'
    	option enabled '0'
    	option upload_kbps '1500'
    	option download_kbps '0'
    ```
  - **Impacto:** Evita reportar `custom_qos` ativo e aplicar cap de 1,5 Mbps antes de o usuário habilitar limite visitante explicitamente.

### 12.4 `root/etc/config/starlink_telemetry` (`L1-L27`) — Nota: C
- **O que faz e papel arquitetural:** Configuração do daemon `starlink-telemetry-daemon`, do enviador `starlink-telemetry-mailer` (Resend / SMTP) e da interface de telemetria Starlink.
- **Auditoria opção-a-opção vs consumidores reais (22 opções no arquivo):**
  - **Seção `starlink_telemetry 'global'` (`L1-L12`):**
    - Consumidas (8/10): `enabled` (6 arquivos), `always_show` (2), `poll_interval` (`starlink-telemetry-daemon`), `sample_mode` (3), `flush_interval` (`starlink-telemetry-daemon`), `max_history_hours` (3), `purge_boot_email` (3), `wan1_name` (`starlink-telemetry-daemon`), `wan2_name` (`starlink-telemetry-daemon`).
    - **Órfãs — 0 consumidores (2/10):** `ram_dir '/tmp/starlink_telemetry'` (`L9`) e `flash_dir '/etc/starlink_history'` (`L10`) — nenhuma linha de `root/` ou `src/` lê essas opções!
  - **Seção `email 'email'` (`L14-L27`):**
    - Consumidas (10/12): `enabled`, `provider`, `resend_api_key`, `email_from`, `email_to`, `attach_csv`, `smtp_server`, `smtp_port`, `smtp_tls`, `smtp_user`, `smtp_pass` (todos em `starlink.sh`, `starlink-telemetry-mailer`, `src/modules/starlink.js`).
    - **Órfãs — 0 consumidores (2/12):** `send_daily '1'` (`L20`) e `send_hour '23'` (`L21`) — substituídas por `email_interval`, mas nunca removidas do default!
    - **Ausente no default (1):** `email_interval` (consumida em 4 arquivos: `starlink-telemetry-daemon`, `starlink-telemetry-mailer`, `starlink.sh:L287,L366`, `src/modules/starlink.js:L315,L618`, default runtime `24`) não está declarada em `root/etc/config/starlink_telemetry`!
  - **Achado `L1-P1-113` (Segurança — exposição de `resend_api_key` e `smtp_pass`):**
    1. O arquivo armazena `resend_api_key` (`L17`) e `smtp_pass` (`L27`) em texto claro com permissão `0644` no Git/pacote (legível por qualquer processo não-root no roteador);
    2. `starlink_telemetry` está listado em `read.uci` de `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42`, expondo ambas as credenciais via `ubus call uci get '{"config":"starlink_telemetry"}'` para qualquer sessão LuCI somente-leitura!
- **Confronto com upstream:** Boas práticas de segurança OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`) e princípio de menor privilégio em ACLs `rpcd`.
- **Sugestão (`L1-P1-113`):**
  - **Antes (`root/etc/config/starlink_telemetry:L9-L10,L20-L21`):**
    ```uci
    	option ram_dir '/tmp/starlink_telemetry'
    	option flash_dir '/etc/starlink_history'
    ...
    	option send_daily '1'
    	option send_hour '23'
    ```
  - **Depois:** Remover as 4 opções órfãs (`ram_dir`, `flash_dir`, `send_daily`, `send_hour`), adicionar `option email_interval '24'`, instalar `/etc/config/starlink_telemetry` com modo `0600` (via `Makefile` / `postinst`), e remover `starlink_telemetry` de `read.uci` na ACL (já que a UI já lê a configuração via RPC `starlink-telemetry-config-get`, que pode inclusive mascarar `resend_api_key`/`smtp_pass` no retorno!).
  - **Impacto:** Elimina vazamento de credenciais SMTP/Resend e sincroniza schema UCI com os daemons reais.

---

## Achados (parte1)

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L1-P0-101` | P0 | `root/usr/lib/ark/dhcp_fingerprint.sh:L13,L22,L25-L26,L48` (e `devices.sh:L1712`) | `exit 0` em script `source`ado pelo `/usr/lib/dnsmasq/dhcp-script.sh:L3` aborta `ubus call hotplug.{dhcp,neigh,tftp}`, quebrando todos os hotplugs DHCP/neigh/TFTP do OpenWrt; ademais falha sob `procd-ujail` do `dnsmasq` (`dnsmasq.init:L1277-L1282`). | OpenWrt `dnsmasq/files/dhcp-script.sh:L3`, `dnsmasq.init:L1277-L1282` (24.10/25.12), `procd/jail/jail.c:L6626-L6644` |
| `L1-P0-102` | P0 | `root/usr/lib/ark/dhcp_fingerprint.sh:L9,L15,L20,L27-L28,L43` | `clean_mac="$mac"` não sanitiza `$2`, permitindo path traversal em `rm -f`/`mv -f` sob `/tmp/ark_fp/` e inserção de chave não escapada em `devices.sh:L1669`. | `dnsmasq` `src/helper.c:L589-L641` |
| `L1-P0-103` | P0 | `root/usr/lib/ark/validation.sh:L8-L14,L20-L26,L90-L118,L132-L135` | Bypass de validação por injeção de `\n` (newline) em `valid_mac*`, `valid_ipv4`, `valid_ipv6`, `valid_ip`, `valid_cidr*` (`grep` linha-a-linha / `awk exit 0` na 1ª linha); `valid_ipv4` aceita octal (`0177.0.0.1` burla `^127\.`); `valid_ipv6` aceita `:::`, `1::2::3`, `1:2:3` contra RFC 4291. | POSIX.1-2017 §2, `inet_aton(3)`, RFC 4291 §2.2 |
| `L1-P0-104` | P0 | `root/usr/lib/ark/fw3-resync.sh:L12-L16`, `root/usr/lib/ark/fw4-upnp-resync.sh:L43,L53` | Execução como `root` de `/bin/sh /tmp/ark_*_fw3.sh` e `nft -f /tmp/ark_gaming_ports.nft` diretamente de `/tmp` (`1777`) sem checagem de dono/symlink nem diretório `0700` — escalação local para `root` (fw3) e injeção de regras Netfilter (fw4). | OpenWrt `firewall3/includes.c:L180-L207`, `firewall4/main.uc:L117-L130` |
| `L1-P0-105` | P0 | `root/usr/sbin/equipe-dashboard-control:L233-L234` | Fast-path `system-perf-status` produz JSON corrompido (`"mem_avail_kb":,`) se `MemAvailable:` ausente em `/proc/meminfo`, pois `awk` sai `0` sem match impedindo fallback `MemFree:` e falta guarda numérica antes do `sed`. | POSIX.1-2017 (`awk` exit status) |
| `L1-P0-106` | P0 | `root/usr/lib/ark/serialized-job.sh:L7-L20,L28-L39` | Deadlock permanente pós-`SIGKILL` (`rpcd` timeout 120s ou OOM): recusa recuperar trava órfã (`return 1`), sem erro verificado em `printf > pid` (`ENOSPC` trava eternamente em `75`), e `ARK_SERIAL_JOB_OWNER_PATH`/`trap` quebram aninhamento; `flock` está ativo no BusyBox de todo OpenWrt 19.07–25.12. | `rpcd/file.c:L965-L973`, `rpcd/include/rpcd/exec.h:L27`, OpenWrt BusyBox `Config-defaults.in` (`FLOCK=y`), BusyBox `flock.c` |
| `L1-P1-101` | P1 | `root/usr/sbin/equipe-dashboard-control:L270-L278,L338-L346` (e `common.sh:L3462-L3475`, `led.sh:L154-L180`) | Ações read-only de polling (`ez-setup-install-stage`, `feature-install-missing-stage`, `wan-probe-mtu`, `adblock-{black,white}list` sem `$2`) adquirem `ark_mutation.lock` e invalidam caches; comando desconhecido (`*`) também invalida caches; inversamente `led-calibrate-curves` e `update-wan-led` (modo `rainbow`) mutam Flash/UCI sem lock. | `rpcd/file.c:L1050-L1224` |
| `L1-P1-102` | P1 | `root/usr/sbin/equipe-dashboard-control:L231-L252` | Escrita não-atômica em `/tmp/ark-cpu-usage.prev` (`>` direto) + aritmética `$((...))` sem validação numérica (risco de crash em polling concorrente) + leitura de `/proc/*` ignorando `${ARK_ROOT}`. | BusyBox `shell/ash.c`, POSIX.1-2017 §2.6.4 |
| `L1-P1-103` | P1 | `root/usr/lib/ark/led.sh:L228-L240` | `ark_led_stop_rainbow()` usa `pkill` (desabilitado no BusyBox OpenWrt 19.07–25.12: `DEFAULT_PKILL=n`) e `killall ark-rainbowd`, incapaz de encerrar o fallback `/bin/sh /usr/sbin/ark-rainbowd` (`comm=sh` ou `ucode`) disparado sem `</dev/null` em L229. | OpenWrt BusyBox `Config-defaults.in` (19.07–25.12): `PGREP=y`, `PKILL=n` |
| `L1-P1-104` | P1 | `root/usr/lib/ark/led.sh:L254-L255,L432-L433,L455,L493-L494,L538,L541,L569,L583,L666-L679` | `ark_led_apply_preset()` emite 2–4 objetos JSON concatenados (não redireciona `stdout` de `ark_led_set_effect` / `ark_led_update_wan_status`) e interpola `$zone`, `$speed`, `$effect`, `$preset` sem `json_escape()`. | RFC 8259 / `system_hardware_leds.sh:L706` |
| `L1-P1-105` | P1 | `root/usr/lib/ark/led.sh:L210-L231,L588-L632,L668-L683` | `ark_led_sync_runtime()` (que promete não gravar Flash) chama `ark_led_start_rainbow()` -> `uci commit system` no boot; `ark_led_update_wan_status()` no AW21018 em modo `rainbow` faz **2×** `uci commit system` + 2× restart por hotplug WAN sem `ark_mutation.lock`. | OpenWrt UCI / JFFS2 Flash wear |
| `L1-P1-106` | P1 | `root/usr/lib/ark/led.sh:L477-L482,L561-L566,L677-L680,L708-L776` | Violação de `saved_*`: preset `night` sobrescreve todos `system.@led` sem backup e preset `default` deleta permanentemente todos `system.@led` de fábrica; `ark_led_update_wan_status()` ignora `night`/`enabled=0` em WS2812B/GPIO, erra cor `bgr` em alerta (exibe azul em vez de vermelho) e força `breathe` sobre `solid` no AW21018. | Linux `sysfs-class-led-multicolor`, Governança ARK (`saved_*`) |
| `L1-P1-107` | P1 | `root/usr/lib/ark/led.sh:L105-L113,L266-L268,L392-L407` | `pca96*`/`pca95*`/`lp55*` são classificados como `TOPOLOGY_I2C_MATRIX` mas `ark_led_set_effect()` só opera em `aw21018_led` (no-op silencioso); filtro `*multi_intensity*` em L394 nunca casa nome de diretório, sobrescrevendo `rgb:status`. | Linux `Documentation/ABI/testing/sysfs-class-led-multicolor`, `leds-class.rst` |
| `L1-P1-108` | P1 | `root/usr/lib/ark/logging.sh:L8-L41` (e `equipe-dashboard-control:L264`) | Biblioteca inteira é código morto (0 chamadores) apesar de carregada em toda chamada não-fast-path; `ark_mask_sensitive()` não mascara JSON (`"password": "..."`) nem aspas (`password="..."`); `ark_audit()` executa `shift` sem checar `$# > 0`; `logger` sem `--`. | BusyBox `editors/sed.c:L498`, `shell/ash.c:L11531-L11542`, POSIX.1-2017 §2.8.1 |
| `L1-P1-109` | P1 | `root/usr/lib/ark/validation.sh:L44,L49,L58,L68,L141-L171` | Globbing desprotegido em `lan_dhcp_dns_values()` e `validate_dns_list()`; `valid_net_device()` permite hífen inicial (`-...`), não valida `IFNAMSIZ` (15 bytes) e tem wildcard frouxo em `pppoe-*` e `swconfig` `[0-9]*`; `valid_lan_dhcp_range()` fixa `/24` e impede `.1`. | Linux `include/uapi/linux/if.h:L33` (`IFNAMSIZ`), POSIX.1-2017 §2.6.6 |
| `L1-P1-110` | P1 | `root/usr/lib/ark/fw4-upnp-resync.sh:L21-L38,L49-L53` | Corrida TOCTOU no reap de lock >20s e remoção de `$lock_d` antes do `miniupnpd restart` concluir; flush/delete separados antes de `nft -f` geram janela não-atômica em `ark_gaming_ports`. | OpenWrt `firewall4/main.uc`, `miniupnpd.init:L170-L176`, nftables wiki |
| `L1-P1-111` | P1 | `root/etc/hotplug.d/iface/95-ark-cache-invalidate:L4,L6-L12`, `root/etc/hotplug.d/net/95-ark-cache-invalidate:L4` | Invalidação de cache inconsistente com `ark_invalidate_caches()` (omite `ark-features.cache`, `ark-router-features.json`; `net/` omite `ark-mwan-cache.*`) e dispara em `loopback`/`free`; reload/restart de `https-dns-proxy` duplica `procd_add_interface_trigger` nativo do pacote, criando corrida no `ifup`. | OpenWrt `packages` `https-dns-proxy:L453-L474`, `netifd/interface-event.c:L34-L43`, `procd/files/hotplug.json` |
| `L1-P1-112` | P1 | `root/etc/hotplug.d/iface/99-ark-led-wan:L3-L8`, `root/etc/hotplug.d/net/99-ark-led-wan:L3-L7` | Sem `</dev/null` nem debounce/`flock` (tempestade de forks carregando ~8.5k linhas no boot/flap); `net/99-ark-led-wan` espera `ACTION=change` para carrier Ethernet, porém Linux emite `RTNETLINK`, não `KOBJ_CHANGE`, enquanto `iface/99-ark-led-wan` descarta `iflink`. | Linux `net/core/link_watch.c:L172-L178`, `net/core/net-sysfs.c:L2000-L2059`, `netifd/interface-event.c:L41` |
| `L1-P1-113` | P1 | `root/etc/config/starlink_telemetry:L1-L27` (e `equipe_dashboard`, `luci-app-equipe-dashboard.json:L42`) | Credenciais em texto claro (`resend_api_key`, `smtp_pass`; e em runtime `mesh.cluster_token`, `ipv6.warp_privkey`) em arquivos UCI `0644` expostos via `read.uci`; 4 opções órfãs sem consumidor (`ram_dir`, `flash_dir`, `send_daily`, `send_hour`) e `email_interval` ausente no default. | OpenWrt UCI docs, ACL `rpcd` |
| `L1-P2-101` | P2 | `root/usr/sbin/equipe-dashboard-control:L123` | `rss_kb = fld[22] * 4` assume `PAGE_SIZE=4096` (subestima 4×/16× em kernels ARM64 16K/64K). | Linux `fs/proc/array.c:L614`, `proc_pid_stat(5)` |
| `L1-P2-102` | P2 | `root/usr/sbin/equipe-dashboard-control:L21-L42`, `root/usr/sbin/ark-doctor:L2-L6` | `case " $* "` frágil para detectar `--auto` e wrapper `ark-doctor` ignora `${ARK_ROOT}`. | POSIX.1-2017 §2.5.2 |
| `L1-P2-103` | P2 | `root/usr/libexec/ark-theme-ro:L6-L8` | Honra `${ARK_ROOT}` incondicionalmente mesmo rodando como `root` e não exige `$# -eq 1` (embora `rpcd/file.c:L1052-L1053` bloqueie `env` com `sid`, fere defesa em profundidade). | `openwrt/rpcd` `file.c:L1052-L1053` |
| `L1-P2-104` | P2 | `root/usr/lib/ark/led.sh:L44-L89,L97,L452,L489-L490` | Sentinela não-UCI `/etc/config/ark_led_alert_mode` polui `/etc/config/` ignorando `ARK_ROOT`; L97 ignora `ARK_ROOT`; 5 globais sem prefixo `ARK_LED_`; >20 `SC2155` (`local x="$(...)"`). | OpenWrt UCI docs, ShellCheck `SC2155` |
| `L1-P2-105` | P2 | `root/etc/config/qos_equipe:L1-L5`, `root/etc/config/equipe_devices:L1` | `qos_equipe.guest.enabled='1'` ativo por padrão antes de existir rede visitante; dualidade `device_<MAC>` vs legado `dev_<mac>` sem documentação em `equipe_devices`. | OpenWrt UCI docs |
| `L1-P2-106` | P2 | `root/usr/lib/ark/validation.sh:L120-L130` | `valid_wifi_password()` aceita UTF-8 multi-byte em WPA2-PSK e rejeita PSK raw 64-hex (`wpa_psk`); `valid_ssid()` não força `LC_ALL=C` para contagem em octetos. | `hostapd.conf:L86-L90,L1957-L1960` |

---

## Referências consultadas (Parte 1 — todas verificadas HTTP 200)

1. OpenWrt `rpcd` (`master`) `file.c` — `rpc_file_exec_run`, bloqueio `if (sid && env)`, timeout `SIGKILL`: https://raw.githubusercontent.com/openwrt/rpcd/master/file.c
2. OpenWrt `rpcd` (`master`) `include/rpcd/exec.h` — `RPC_EXEC_DEFAULT_TIMEOUT` (120s): https://raw.githubusercontent.com/openwrt/rpcd/master/include/rpcd/exec.h
3. OpenWrt `rpcd` (`master`) `main.c` — configuração de timeout: https://raw.githubusercontent.com/openwrt/rpcd/master/main.c
4. OpenWrt (`openwrt-24.10`) `package/base-files/files/sbin/hotplug-call` — execução em subshell `(. $script)`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call
5. OpenWrt (`openwrt-25.12`) `package/base-files/files/sbin/hotplug-call`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call
6. OpenWrt (`openwrt-24.10`) `package/system/procd/files/hotplug.json` — despacho de `SUBSYSTEM`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json
7. OpenWrt (`openwrt-19.07`, `openwrt-24.10`, `openwrt-25.12`) `package/utils/busybox/Config-defaults.in` — `FLOCK=y`, `PGREP=y`, `PKILL=n`, `SED=y`:
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/utils/busybox/Config-defaults.in
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in
8. OpenWrt (`openwrt-24.10` e `openwrt-25.12`) `package/network/services/dnsmasq/files/dhcp-script.sh` — `. "$USER_DHCPSCRIPT" "$@"` antes de `ubus call hotplug`:
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dhcp-script.sh
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dhcp-script.sh
9. OpenWrt (`openwrt-24.10` e `openwrt-25.12`) `package/network/services/dnsmasq/files/dnsmasq.init` — `procd_add_jail` e `USER_DHCPSCRIPT`:
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init
10. OpenWrt `procd` (`master`) `jail/jail.c` — isolamento de `/tmp` em `build_jail_fs()`: https://raw.githubusercontent.com/openwrt/procd/master/jail/jail.c
11. OpenWrt `firewall4` (`master`) `root/sbin/fw4` e `root/usr/share/firewall4/main.uc` — `flock -x 1000` e `run_includes()`:
    - https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4
    - https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/main.uc
12. OpenWrt `firewall3` (`master`) `includes.c` — `fw3_run_includes()` e `TEMPLATE`: https://raw.githubusercontent.com/openwrt/firewall3/master/includes.c
13. OpenWrt `packages` (`openwrt-24.10` e `openwrt-25.12`) `net/miniupnpd/files/miniupnpd.init` — chains `inet fw4 upnp_prerouting`:
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.init
14. OpenWrt `packages` (`openwrt-24.10`) `net/https-dns-proxy/files/etc/init.d/https-dns-proxy` — `service_triggers()`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy
15. OpenWrt `netifd` (`master`) `interface-event.c` — eventos `ifup`, `ifdown`, `ifupdate`, `iflink`: https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c
16. BusyBox (`master`) `editors/sed.c`, `shell/ash.c`, `coreutils/test.c`, `util-linux/flock.c`:
    - https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c
    - https://raw.githubusercontent.com/mirror/busybox/master/shell/ash.c
    - https://raw.githubusercontent.com/mirror/busybox/master/coreutils/test.c
    - https://raw.githubusercontent.com/mirror/busybox/master/util-linux/flock.c
17. Linux Kernel (`v6.12`) `fs/proc/array.c`, `include/uapi/linux/if.h`, `Documentation/ABI/testing/sysfs-class-led-multicolor`, `Documentation/ABI/testing/sysfs-class-net`, `Documentation/leds/leds-class.rst`, `net/core/link_watch.c`, `net/core/net-sysfs.c`:
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/fs/proc/array.c
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/include/uapi/linux/if.h
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-multicolor
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-net
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class.rst
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/link_watch.c
    - https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c
18. `dnsmasq` (`master` mirror) `src/helper.c` — variáveis `DNSMASQ_*`: https://raw.githubusercontent.com/imp/dnsmasq/master/src/helper.c
19. RFC 4291 — IP Version 6 Addressing Architecture (§2.2, §2.5.5.2): https://www.rfc-editor.org/rfc/rfc4291.txt
20. `hostap` `hostapd.conf` — `ssid` e `wpa_passphrase` / `wpa_psk`: https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf
21. Linux man-pages `proc_pid_stat(5)` e `inet_aton(3)`:
    - https://man7.org/linux/man-pages/man5/proc_pid_stat.5.html
    - https://man7.org/linux/man-pages/man3/inet_aton.3.html
22. POSIX.1-2017 Shell Command Language: https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html
23. OpenWrt Docs — Hotplug e UCI:
    - https://openwrt.org/docs/guide-user/base-system/hotplug
    - https://openwrt.org/docs/guide-user/base-system/uci
24. nftables Wiki — Setting packet metainformation (`ct mark` / batching): https://wiki.nftables.org/wiki-nftables/index.php/Setting_packet_metainformation
