# Auditoria Completa ARK Router v2.2.31 — Lote 5A (Parte 3: `devices.sh`)

- **Escopo exclusivo:** `root/usr/lib/ark/modules/devices.sh` (2319 linhas, módulo de dispositivos conectados, leases DHCP, limites de banda `fw4`/`fw3`, controle parental, speedtest, sincronismo de satélite, fingerprinting passivo e reinício seguro).
- **Versão verificada:** `2.2.31` confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Modo:** Somente leitura do código-fonte (nenhum arquivo de código alterado).
- **Funções encontradas: 23 | Funções auditadas: 23/23**

## Inventário e comando de contagem

Comando executado na raiz canônica `GitHub/luci-app-ark-router`:

```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/devices.sh
```

Resultado exato (23 funções, incluindo as duas funções aninhadas `_ark_fw3_lim_clean` na linha 843 dentro do heredoc de `_ark_apply_device_limits_fw3` e `restore_sqm` na linha 1753 dentro do subshell de `speedtest-start` em `handle_devices`):

| # | Função | Linhas | Escopo | Nota |
|---:|---|---:|---|:---:|
| 1 | `flush_stale_leases()` | `L18-L91` | Top-level | **D** |
| 2 | `device_get_stations()` | `L93-L123` | Top-level | **B** |
| 3 | `device_get_stations_raw()` | `L125-L587` | Top-level (5 sub-fichas) | **C** |
| 4 | `speedtest_history_file()` | `L589-L593` | Top-level | **B** |
| 5 | `speedtest_history_append()` | `L595-L609` | Top-level | **B** |
| 6 | `speedtest_history_json()` | `L611-L642` | Top-level | **B** |
| 7 | `speedtest_schedule_weak_cleanup()` | `L644-L657` | Top-level | **B** |
| 8 | `speedtest_download_fallback_mbps()` | `L659-L750` | Top-level | **D** |
| 9 | `speedtest_upload_fallback_mbps()` | `L752-L796` | Top-level | **B** |
| 10 | `device_limits_json()` | `L798-L818` | Top-level | **B** |
| 11 | `_ark_apply_device_limits_fw3()` | `L820-L1052` | Top-level | **C** |
| 12 | `_ark_fw3_lim_clean()` | `L843-L853` | Aninhada (heredoc `apply_limits.sh`) | **B** |
| 13 | `apply_device_bandwidth_limits()` | `L1054-L1238` | Top-level | **C** |
| 14 | `device_apply_parental()` | `L1240-L1507` | Top-level | **D** |
| 15 | `can_install_speedtest_flash()` | `L1509-L1524` | Top-level | **A** |
| 16 | `speedtest_storage_json()` | `L1526-L1541` | Top-level | **A** |
| 17 | `prepare_speedtest()` | `L1543-L1594` | Top-level | **D** |
| 18 | `satellite_sync_master_leases_if_needed()` | `L1596-L1634` | Top-level | **D** |
| 19 | `get_device_fingerprints_raw()` | `L1636-L1677` | Top-level | **C** |
| 20 | `get_device_fingerprints()` | `L1679-L1702` | Top-level | **A** |
| 21 | `setup_dhcp_fingerprint_hook()` | `L1704-L1720` | Top-level | **D** |
| 22 | `handle_devices()` | `L1722-L2319` | Top-level (18 braços `case`) | **D** |
| 23 | `restore_sqm()` | `L1753-L1761` | Aninhada (`speedtest-start`) | **C** |

---

## Fichas por função (`root/usr/lib/ark/modules/devices.sh`)

### `flush_stale_leases()` (`root/usr/lib/ark/modules/devices.sh:L18-L91`) — Nota: D

- **O que faz e papel arquitetural:** Tenta remover concessões DHCP inativas de `/tmp/dhcp.leases` cruzando associações Wi-Fi (`iwinfo`/`iw`), tabela ARP (`/proc/net/arp`) e sonda ICMP (`ping`), retornando `{"ok":true,"purged":N}`.
- **Contrato / forma correta de chamar:** Sem argumentos posicionais; depende de `iwinfo`/`iw`/`ping` no `PATH` e do `source` do módulo `devices.sh`. Não lê `ARK_ROOT` nem `dhcp.@dnsmasq[0].leasefile`. Sob `equipe-dashboard-control flush-stale-leases`, roda segurando `ark_mutation.lock` (pois `flush-stale-leases` não está em `ark_is_readonly_action`, `common.sh:3465`). Saída: JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:2313` (`handle_devices()` braço `flush-stale-leases`), despachado por `root/usr/sbin/equipe-dashboard-control:298-300`.
  - `src/modules/devices.js:1083` (`flushStaleLeases` via `fs.exec('/usr/sbin/equipe-dashboard-control', ['flush-stale-leases'])`). Argumentos compatíveis.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Bug comprovado em `L25-L26`, `L31-L32` e `L59-L60`: `wlist` contém quebras de linha (`\n`) entre MACs quando há 2 ou mais estações na mesma interface Wi-Fi, tornando `wifi_macs` igual a `" MAC1\nMAC2"`. No teste `case " $wifi_macs "` com padrão `*" $umac "*`, **nenhum** dos MACs casa (o primeiro termina em `\n`, os intermediários têm `\n` em ambos os lados e o último começa em `\n`). Também usa `local var="$(...)"` dentro de loops (SC2155).
  - *Segurança:* `L68` chama `ping -c 1 -W 1 "$ip"` sem validar `valid_ipv4 "$ip"` e sem `--`; uma entrada malformada ou envenenada (ex.: começando por `-`) vira opção de `ping`. `tmp_leases="/tmp/dhcp.leases.tmp.$$"` (`L51`) em `/tmp` sem proteção contra symlink. `L81` reescreve linhas com `printf '%s %s %s %s %s\n'`: se existir linha DHCPv6 `duid <hex>` (2 colunas), `ip` fica vazio, `ping` falha e o DUID do servidor é apagado.
  - *Concorrência / idempotência / preservação de estado:* (1) `L86` faz `cat "$tmp_leases" > /tmp/dhcp.leases` sobre o arquivo aberto pelo `dnsmasq` em execução (race com `lease_update_file()`); se todos os leases forem purgados (`$tmp_leases` nunca criado após `rm -f` em `L53`), `cat` falha com erro em stderr enquanto `>` trunca o arquivo. (2) `L68` executa `ping -c 1 -W 1 "$ip"` em série para cada lease ausente do ARP `0x2`/`0x0`: com 30–50 leases offline, bloqueia 30–50 s segurando `ark_mutation.lock` (cujo timeout `max_wait_ticks=12` em `common.sh:3517` derruba mutações concorrentes) e estoura timeout do RPC LuCI. (3) Não consulta `dhcp.@dnsmasq[0].leasefile` nem leases do `odhcpd` (`/tmp/hosts/odhcpd`).
- **Confronto com upstream:**
  - **dnsmasq (`SIGHUP` vs `dhcp-leasefile`):** Conforme o manual oficial (`https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html`, seção `NOTES`) e o código-fonte upstream `imp/dnsmasq` (`https://raw.githubusercontent.com/imp/dnsmasq/master/src/dnsmasq.c:320,1581-1610` e `src/lease.c:166-200,278-338`, branch `master`), `dnsmasq` lê `dhcp-leasefile` **somente** em `lease_init()` na inicialização, mantendo o descritor `daemon->lease_stream` aberto e o estado em RAM. Ao receber `SIGHUP` (`EVENT_RELOAD`), `dnsmasq` limpa o cache DNS, relê `/etc/hosts`, `/etc/ethers`, `dhcp-hostsfile` e chama `rerun_scripts()` sobre os leases **em memória**, **sem** reler `/tmp/dhcp.leases`. Na próxima escrita (`lease_update_file`), executa `rewind()` + `ftruncate(fd, 0)` e sobrescreve `/tmp/dhcp.leases` com todos os leases da RAM — **ressuscitando todos os leases purgados**.
  - **OpenWrt `odhcpd`:** Em OpenWrt 24.10 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults`), leases DHCPv6/SLAAC residem em `/tmp/hosts/odhcpd`, completamente ignorados por esta função.
- **Sugestão:**
  - *Problema:* `wifi_macs` com `\n` quebra o filtro Wi-Fi para >= 2 clientes; `SIGHUP` não remove leases da RAM do `dnsmasq` (ressurreição + race + remoção de `duid`); `ping` serial bloqueia o lock global.
  - *Antes (`L25-L34`, `L54-L90`):*
    ```sh
    local wlist="$(iwinfo "$wif" assoclist 2>/dev/null | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | tr 'a-f' 'A-F')"
    [ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
    ...
    if ! ping -c 1 -W 1 "$ip" >/dev/null 2>&1; then is_dead=1; fi
    ...
    if [ "$purged_count" -gt 0 ]; then
        cat "$tmp_leases" > /tmp/dhcp.leases
        killall -HUP dnsmasq 2>/dev/null || true
    fi
    ```
  - *Depois:*
    ```sh
    local leasefile wlist m
    leasefile="$(uci -q get dhcp.@dnsmasq[0].leasefile 2>/dev/null || printf '/tmp/dhcp.leases')"
    [ -n "${ARK_ROOT:-}" ] && leasefile="${ARK_ROOT}${leasefile}"
    [ -f "$leasefile" ] || { printf '{"ok":true,"purged":0}\n'; return 0; }
    # Normaliza quebras de linha para espaços ao acumular wifi_macs
    wlist="$(iwinfo "$wif" assoclist 2>/dev/null | grep -oE '([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}' | tr 'a-f\n' 'A-F ')"
    [ -n "$wlist" ] && wifi_macs="$wifi_macs $wlist"
    ...
    : > "$tmp_leases"
    while read -r ts mac ip name clid; do
        [ -n "$ts" ] || continue
        if [ "$ts" = "duid" ] || ! valid_mac_anycase "$mac" || ! valid_ipv4 "$ip"; then
            printf '%s %s %s %s %s\n' "$ts" "$mac" "$ip" "$name" "$clid" | sed 's/[[:space:]]*$//' >> "$tmp_leases"
            continue
        fi
        # Evitar ping serial bloqueante ou limitar probes em paralelo com teto curto
        ...
    done < "$leasefile"
    if [ "$purged_count" -gt 0 ]; then
        if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/dnsmasq ]; then
            /etc/init.d/dnsmasq stop >/dev/null 2>&1 || true
            mv -f "$tmp_leases" "$leasefile"
            chmod 644 "$leasefile"
            /etc/init.d/dnsmasq start >/dev/null 2>&1 || true
        else
            mv -f "$tmp_leases" "$leasefile"
        fi
    else
        rm -f "$tmp_leases"
    fi
    ```
  - *Impacto:* Corrige perda de clientes Wi-Fi ativos em PSM, torna a purga efetiva no estado interno do `dnsmasq`, preserva linhas `duid` DHCPv6 e elimina bloqueio de 30–60 s do lock global.

---

### `device_get_stations()` (`root/usr/lib/ark/modules/devices.sh:L93-L123`) — Nota: B

- **O que faz e papel arquitetural:** Wrapper com cache em RAM de 10 segundos para `device_get_stations_raw()`, com suporte a arquivo mock para testes.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` (opcional) e depende de `device_get_stations_raw()`. Ação somente leitura (sem `ark_mutation.lock` via `common.sh:3465`, e com fast-path de 10 s em `equipe-dashboard-control:196,215-259`). Saída: JSON de estações Wi-Fi e cabeados em stdout; exit code `0` ou `1`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:2316` (`handle_devices()` braços `device-stations|wifi-stations`), via `root/usr/sbin/equipe-dashboard-control:298-300`.
  - `src/modules/lifecycle.js:291` (`fs.exec('/usr/sbin/equipe-dashboard-control', ['device-stations'])`).
  - `root/etc/init.d/ark-hardware-tune:466` (pré-aquecimento de cache no boot com `nice -n 19`).
  - `tests/test_multicore_optimization.py:166`. Todos compatíveis.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Sintaxe limpa; valida `$cache_time` numérico (`L108`) e verifica `$now -ge $cache_time` contra salto negativo de relógio antes do NTP (`L109`). Usa escrita atômica com `.$$.tmp` + `mv` (`L115-L121`).
  - *Segurança:* `L94-L99` lê `/tmp/ark_mock_stations.json` **mesmo em produção quando `ARK_ROOT` está vazio**. Como `/tmp` tem permissão `1777`, qualquer processo não-root ou artefato residual em `/tmp/ark_mock_stations.json` sequestra completamente a lista de dispositivos do painel. O mock deve ser restrito exclusivamente a `[ -n "${ARK_ROOT:-}" ]`.
  - *Concorrência / idempotência / preservação de estado:* `L115` e `L120` não garantem `mkdir -p "${ARK_ROOT:-}/tmp"` (falha em sandbox cujo `tmp/` ainda não existe); se `mv "$st_ts.$$.tmp" "$st_ts"` (`L121`) falhar, deixa `.tmp` órfão. O fast-path em `equipe-dashboard-control:215` usa `[ ! -f "${ARK_ROOT}/tmp/ark_mock_stations.json" ]`, coerente com o TTL de 10 s.
- **Confronto com upstream:** Uso de `mv` atômico sobre `tmpfs` (`/tmp`) está alinhado à semântica POSIX `rename(2)` no Linux; nenhuma flag de comando fora de padrão BusyBox (`date +%s`, `head -n 1`).
- **Sugestão:**
  - *Problema:* Mock aceito em `/tmp` de produção sem `ARK_ROOT`; falta `mkdir -p` e limpeza de `$st_ts.$$.tmp` em erro.
  - *Antes (`L94-L103`, `L119-L122`):*
    ```sh
    local mock_file="/tmp/ark_mock_stations.json"
    [ -n "${ARK_ROOT}" ] && [ -f "${ARK_ROOT}/tmp/ark_mock_stations.json" ] && mock_file="${ARK_ROOT}/tmp/ark_mock_stations.json"
    if [ -f "$mock_file" ]; then
        cat "$mock_file"
        return 0
    fi
    ...
    mv "$st_cache.$$.tmp" "$st_cache" || return 1
    printf '%s\n' "$now" > "$st_ts.$$.tmp"
    mv "$st_ts.$$.tmp" "$st_ts"
    ```
  - *Depois:*
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_mock_stations.json" ]; then
        cat "${ARK_ROOT}/tmp/ark_mock_stations.json"
        return 0
    fi
    mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
    ...
    mv -f "$st_cache.$$.tmp" "$st_cache" || { rm -f "$st_cache.$$.tmp"; return 1; }
    if printf '%s\n' "$now" > "$st_ts.$$.tmp"; then
        mv -f "$st_ts.$$.tmp" "$st_ts" || rm -f "$st_ts.$$.tmp"
    fi
    ```
  - *Impacto:* Fecha vetor de spoofing de estações via `/tmp` em produção e previne arquivos órfãos/falhas em sandboxes sem `/tmp` pré-criado.

---

### `device_get_stations_raw()` (`root/usr/lib/ark/modules/devices.sh:L125-L587`) — Nota: C

- **O que faz e papel arquitetural:** Agrega o inventário completo de dispositivos conectados (Wi-Fi principal, Wi-Fi visitantes, cabeados IPv4 via ARP e cabeados IPv6 puro via NDP) cruzando UCI `wireless`, `iw`, `iwinfo`, `/tmp/dhcp.leases`, `/proc/net/arp`, `ip -6 neigh` e `equipe_devices`/`dhcp`, emitindo JSON consolidado.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` (de forma inconsistente entre blocos) e requer `common.sh` (`bool`, `json_escape`) carregado. Deve ser chamada via `device_get_stations()` (cache 10 s), nunca diretamente em loop quente. Saída: objeto JSON `{main_wifi_count,guest_wifi_count,total_wifi_count,total_wired_count,stations,wired}`; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:115` (`device_get_stations()`).
  - `tests/test_multicore_optimization.py:166`. Compatíveis.
- **Auditoria de engenharia (visão geral):** Função monolítica de 463 linhas contendo bloco duplicado verbatim de 88 linhas (`L238-L325` e `L360-L447`), 3 pontos de interpolação JSON sem `json_escape` (`L317`, `L439`, `L469`), inversão da tabela IEEE 802.11be EHT-MCS (`L265-L267`, `L387-L389`), falha de detecção MLO contra `iw` upstream (`L353`), corrupção de `cur_sig` por `avg ack signal` (`L335`), alteração global de `IFS` sem restauração + globbing não desabilitado (`L233-L235`, `L358`), e tempestade de ~6 forks por estação conectada. Detalhamento completo nas 5 sub-fichas abaixo.
- **Confronto com upstream:** Confrontado com Linux kernel `net/wireless/util.c:1729-1748` (`_cfg80211_calculate_bitrate_eht_uhr`), `iw` upstream `station.c:228-287,379-442,674-700`, `dnsmasq` `src/util.c:204-231` (`legal_hostname`), e OpenWrt `odhcpd` (`/tmp/hosts/odhcpd`). Ver sub-fichas.
- **Sugestão:** Consolidada nas 5 sub-fichas abaixo (extrair helper interno `_emit_wifi_station` com `json_escape`, corrigir tabela EHT-MCS 12/13 vs 14/15 e parser `iw` em único passe `awk`, e incluir `/tmp/hosts/odhcpd`).

#### Sub-ficha 3.A — Bloco de descoberta de SSIDs UCI e interfaces Wi-Fi (`L125-L169`) — Nota: B

- **O que faz:** Lê seções `wifi-iface` em `uci show wireless` para extrair `main_ssid`, `guest_ssid`, `r2g_ssid`, `r5g_ssid` (os dois últimos declarados e populados mas nunca lidos!) e enumera interfaces wireless via `iw dev`, fallback `iwinfo` e fallback `ls /sys/class/net`.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `L162` usa `ls "$sys_net" 2>/dev/null | grep -E '^(wlan|ath|ra|phy)'` (viola regra POSIX / SC2010: usar glob `"$sys_net"/*`). Variáveis `r2g_ssid` (`L129, L142`) e `r5g_ssid` (`L130, L141`) são populadas com 2 chamadas `uci` por seção e nunca utilizadas (forks mortos).
  - *Confronto com upstream:* Em OpenWrt 23.05+/24.10/25.12 (`mac80211`), interfaces AP chamam-se `phy0-ap0`, `phy1-ap0` (casam com `^phy`), mas `L132` não filtra seções `wifi-iface` com `disabled='1'`, podendo capturar SSID de uma interface desativada como `main_ssid`. Também usa `leases_file` fixo `/tmp/dhcp.leases` sem consultar `dhcp.@dnsmasq[0].leasefile`.
- **Sugestão:**
  - *Antes (`L129-L145`, `L160-L163`):*
    ```sh
    local r2g_ssid="" r5g_ssid=""
    ...
    ifaces="$(ls "$sys_net" 2>/dev/null | grep -E '^(wlan|ath|ra|phy)')"
    ```
  - *Depois:*
    ```sh
    # Remover r2g_ssid/r5g_ssid não usados e pular wifi-iface disabled='1'
    # No fallback sysfs, usar glob POSIX sem ls|grep:
    for _p in "$sys_net"/wlan* "$sys_net"/ath* "$sys_net"/ra* "$sys_net"/phy*; do
        [ -e "$_p" ] && ifaces="$ifaces ${_p##*/}"
    done
    ```
  - *Impacto:* Remove 2 forks `uci` por interface e elimina `ls | grep` não-POSIX.

#### Sub-ficha 3.B — Bloco `iw dev <wif> station dump`, MCS/QAM/MLO e serialização JSON (`L171-L448`) — Nota: D

- **O que faz:** Para cada interface wireless, classifica banda (`2g`/`5g`/`6g`) e rede (`is_guest`), executa `iw dev "$wif" station dump`, faz parse linha a linha das estações e concatena objetos JSON em `stations_json` (com bloco duplicado em `L360-L447` para a última estação).
- **Auditoria de engenharia:**
  - *Segurança (P0 — Injeção/quebra de JSON):* `L317` e `L439` interpolam `"$dev_name"`, `"$if_ssid"` e `"$cur_tx_bitrate"` **sem `json_escape`**. Em IEEE 802.11, SSIDs podem conter `"` e `\` (ex.: `Rede "VIP"\5G`), quebrando imediatamente o JSON de `device-stations` (`JSON.parse` falha na UI e toda a aba de dispositivos some). Além disso, em satélites sincronizados via HTTP plano (`L1623`), `dev_name` vindo de `/tmp/dhcp.leases` pode conter `"` para injetar campos JSON arbitrários (mesmo que `dnsmasq` local restrinja via `legal_hostname()` em `src/util.c:204-231`, o arquivo local não é imutável contra o sync de satélite nem contra entradas manuais).
  - *POSIX/BusyBox ash:* (1) `L233-L235` altera `IFS` global para `\n`, expande `for line in $dump_output` **sem `set -f`** (pathname expansion se qualquer linha tiver `*`/`?`), e faz `unset IFS` na `L358` destruindo qualquer `IFS` do chamador. (2) `L348` (`cur_rx_bitrate`) e `L351` (`cur_exp_thr`) executam `sed` por estação mas **nunca são usados** (SC2034, forks desperdiçados). (3) `L246-L249` e `L368-L371` disparam 3 processos `awk` + 3 processos `tr` por estação (lendo `$leases_file` duas vezes separadas para IP e nome) e ignoram `ARK_ROOT` em `/proc/net/arp` (`L249`, `L371`). (4) Duplicação exata de 88 linhas (`L238-L325` = `L360-L447`).
  - *Bug lógico de parser `iw`:* `L335` usa `*signal:*`, que casa não apenas `\tsignal:` mas também `\tsignal avg:`, `\tlast ack signal:` e `\tavg ack signal:` emitidos posteriormente pelo `iw` (`station.c:380-426`), sobrescrevendo o RSSI instantâneo com `avg ack signal`. Em MLO, sub-blocos `\tLink 0:`/`\tLink 1:` (`station.c:679-697`) também emitem `rx bytes:`/`tx bytes:`/`signal:`, sobrescrevendo os totais da estação pelo último link.
- **Confronto com upstream:**
  - **Linux kernel `net/wireless/util.c:1729-1748`** (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/wireless/util.c`, `master`): em `_cfg80211_calculate_bitrate_eht_uhr()`, a tabela `mcs_divisors[]` define:
    - `MCS 12` = divisor `5690` (**4096-QAM 3/4**); `MCS 13` = divisor `5120` (**4096-QAM 5/6**);
    - `MCS 14` = divisor `409600` (**BPSK-DCM DUP**); `MCS 15` = divisor `204800` (**BPSK-DCM**).
    O código em `L265-L267` e `L387-L389` está **invertido**: rotula `EHT-MCS 14/15` como `"4096-QAM (4K)"` e `EHT-MCS 12/13` como `"1024-QAM (1K)"`!
  - **`iw` upstream `station.c:674-700`** (`https://git.kernel.org/pub/scm/linux/kernel/git/jberg/iw.git/plain/station.c`, `master`): para estações Wi-Fi 7 MLO (`NL80211_ATTR_MLO_LINKS`), `iw` imprime `\n\tLink %u:\n\t\taddress: %s`, **nunca** `MLD MAC:` ou `MLD with links:` (`L353`). Assim `mlo` permanece sempre `false` em drivers upstream `mac80211`/`mt76`.
- **Sugestão:**
  - *Problema:* Injeção/quebra de JSON sem `json_escape`, tabela EHT-MCS 12–15 invertida, detecção MLO incompatível com `iw` upstream, `signal:` sobrescrito por `avg ack signal`, duplicação de 88 linhas e O(N×6) forks.
  - *Antes (`L264-L268`, `L317`, `L335-L355`):*
    ```sh
    *EHT-MCS\ 1[45]*) cur_qam="4096-QAM (4K)" ;;
    *EHT-MCS\ 1[23]*) cur_qam="1024-QAM (1K)" ;;
    ...
    stations_json="${stations_json}{\"mac\":\"$cur_mac\",\"ip\":\"$dev_ip\",\"name\":\"$dev_name\",\"ifname\":\"$wif\",\"ssid\":\"$if_ssid\",...,\"raw_rate\":\"$cur_tx_bitrate\"}"
    ...
    *signal:*) cur_sig="$(printf '%s' "$line" | grep -oE '[-][0-9]+' | head -n1 || echo "-55")" ;;
    *MLD\ MAC:*|*MLD\ with\ links:*) cur_mld_mac="$(printf '%s' "$line" | awk '{print $NF}')" ;;
    ```
  - *Depois:*
    ```sh
    # 1. Tabela 802.11be correta:
    *EHT-MCS\ 1[23]*) cur_qam="4096-QAM (4K)" ;;
    *EHT-MCS\ 1[45]*) cur_qam="BPSK-DCM (Alcance)" ;;
    *EHT-MCS\ 1[01]*) cur_qam="1024-QAM (1K)" ;;
    # 2. Match estrito de signal e MLO (iw upstream + drivers QCA):
    $'\t'signal:*) cur_sig="$(printf '%s' "$line" | awk '{print $2}')" ;;
    *Link\ [0-9]*:*|*MLD\ MAC:*|*MLD\ with\ links:*) cur_mlo=1 ;;
    # 3. Extrair função helper _ark_append_station_json (eliminando duplicação L360-L447)
    #    escapando TODOS os campos string com json_escape:
    stations_json="${stations_json}{\"mac\":\"$(json_escape "$cur_mac")\",\"ip\":\"$(json_escape "$dev_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"ifname\":\"$(json_escape "$wif")\",\"ssid\":\"$(json_escape "$if_ssid")\",...,\"raw_rate\":\"$(json_escape "$cur_tx_bitrate")\"}"
    # 4. Ler dump_output via here-document `while IFS= read -r line` (sem alterar IFS global nem globbing)
    #    e pré-carregar leases/ARP em um único passe awk.
    ```
  - *Impacto:* Corrige quebra total do JSON com SSIDs contendo `"`/`\`, corrige classificação Wi-Fi 7 4096-QAM e MLO, e reduz ~80% dos forks por polling de 10 s.

#### Sub-ficha 3.C — Bloco fallback `iwinfo <wif> assoclist` (`L450-L480`) — Nota: C

- **O que faz:** Complementa estações não reportadas pelo `iw` (ex.: drivers proprietários ou legado) usando `iwinfo "$wif" assoclist`, emitindo JSON com `signal:-55` e `rx_bytes:0`/`tx_bytes:0`.
- **Auditoria de engenharia:**
  - *Segurança (P0 — Injeção/quebra de JSON):* `L469` intercala `"$dev_name"` e `"$if_ssid"` crus sem `json_escape` (mesma vulnerabilidade do Bloco 3.B).
  - *POSIX/BusyBox ash:* `L461-L464` faz 3 forks `awk` + 3 `tr` por MAC e lê `/proc/net/arp` hardcoded ignorando `ARK_ROOT`. Descarta o RSSI real que `iwinfo <wif> assoclist` já imprime na mesma linha (ex.: `AA:BB:...  -48 dBm / -95 dBm`), emitindo sempre `-55` fixo.
- **Confronto com upstream:** `openwrt/iwinfo` (`iwinfo_cli.c`, função `print_assoclist`) imprime `<MAC>  <signal> dBm / <noise> dBm` por linha; o código descarta o sinal real.
- **Sugestão:**
  - *Antes (`L469`):*
    ```sh
    stations_json="${stations_json}{\"mac\":\"$m\",\"ip\":\"$dev_ip\",\"name\":\"$dev_name\",\"ifname\":\"$wif\",\"ssid\":\"$if_ssid\",...}"
    ```
  - *Depois:*
    ```sh
    stations_json="${stations_json}{\"mac\":\"$m\",\"ip\":\"$(json_escape "$dev_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"ifname\":\"$(json_escape "$wif")\",\"ssid\":\"$(json_escape "$if_ssid")\",...}"
    ```
    (Reutilizando `arp_file` com `ARK_ROOT` e extraindo o sinal real da saída do `iwinfo`).
  - *Impacto:* Fecha o 3º ponto de quebra/injeção de JSON e melhora precisão do RSSI em drivers sem `iw`.

#### Sub-ficha 3.D — Bloco de descoberta de cabeados IPv4 via `/proc/net/arp` (`L482-L527`) — Nota: A

- **O que faz:** Coleta MACs locais do próprio roteador (`/sys/class/net/*/address`) e interfaces WAN UCI, lê `/proc/net/arp` (respeitando `ARK_ROOT`) filtrando entradas completas (`0x2`), excluindo WAN/túneis/MACs locais/já vistos em Wi-Fi, e constrói `wired_json`.
- **Auditoria de engenharia:**
  - *Pontos positivos:* Usa `json_escape "$dev_name"` corretamente (`L522`), respeita `ARK_ROOT` em `sys_net_dir` (`L486`) e `arp_file` (`L501`), filtra `00:00:00:00:00:00` e MACs locais.
  - *Melhorias menores:* `L503` declara `a_hw` e `a_mask` não utilizados (SC2034 — normal em `read`, mas pode usar `_`). `L522` não aplica `json_escape` em `$a_dev` nem em `$a_ip`. `L517` executa `awk` em `$leases_file` por dispositivo cabeado (evitável pré-indexando leases). `L494` verifica lista fixa `wan wan2 wan6 wan2_6 wwan modem` em vez de iterar interfaces WAN via `uci show network` (não pega `wan3`/`wan4` suportados por `device-save:2024`).
- **Confronto com upstream:** Formato de `/proc/net/arp` (`IP address | HW type | Flags | HW address | Mask | Device`, flag `ATF_COM = 0x2`) está conforme Linux kernel `net/ipv4/arp.c` (`arp_format_seq`).
- **Sugestão:**
  - *Antes (`L494`, `L522`):*
    ```sh
    for _ws in wan wan2 wan6 wan2_6 wwan modem; do
    ...
    wired_json="${wired_json}{\"mac\":\"$u_mac\",\"ip\":\"$a_ip\",\"name\":\"$(json_escape "$dev_name")\",\"device\":\"$a_dev\",\"is_guest\":false}"
    ```
  - *Depois:*
    ```sh
    for _ws in wan wan1 wan2 wan3 wan4 wan6 wan2_6 wwan modem; do
    ...
    wired_json="${wired_json}{\"mac\":\"$u_mac\",\"ip\":\"$(json_escape "$a_ip")\",\"name\":\"$(json_escape "$dev_name")\",\"device\":\"$(json_escape "$a_dev")\",\"is_guest\":false}"
    ```
  - *Impacto:* Evita listar gateway de `wan3`/`wan4` como cliente cabeado e blinda escape JSON de `$a_dev`.

#### Sub-ficha 3.E — Bloco IPv6 puro (SLAAC/NDP via `ip -6 neigh`) e emissão final (`L529-L587`) — Nota: B

- **O que faz:** Descobre clientes cabeados IPv6-only em `$lan_br` via `ip -6 neigh show dev "$lan_br"`, priorizando GUA > ULA (`fc`/`fd`) > link-local (`fe80:`), resolve nomes em `equipe_devices` e `dhcp` (`=host`) e imprime o JSON final.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `L539` declara `v6_line` sem uso (SC2034). `L530` lê apenas `network.lan.device`: em OpenWrt 19.07/21.02 (sem sintaxe DSA `device`, usando `ifname`/`type=bridge`), cai no default `br-lan`, o que falha se a bridge LAN tiver nome customizado. `L577` escapa `v6_ip` e `v6_name`, mas não escapa `$lan_br`.
  - *Segurança / concorrência:* `L533-L534` restringe `ark_mock_ip6neigh.txt` a `[ -n "${ARK_ROOT:-}" ]` — **correto** (contraste positivo com `device_get_stations:94`). `L566-L574` faz loop `uci get` para cada seção `dhcp.*=host` por vizinho IPv6 (O(N×H) forks).
  - *Omissão de `odhcpd`:* Não consulta `/tmp/hosts/odhcpd`, perdendo nomes dinâmicos DHCPv6 atribuídos pelo `odhcpd` a dispositivos IPv6-only que não têm entrada estática em `dhcp.@host`.
- **Confronto com upstream:** Saída de `ip -6 neigh show dev <dev>` (`<addr> lladdr <mac> [router] <STATE>`, `iproute2/ip/ipneigh.c`) e estados `REACHABLE|STALE|DELAY|PROBE` corretos; exclusão de `!/ router /` correta para não listar roteadores upstream. Em OpenWrt (`odhcpd`), leases DHCPv6 residem em `/tmp/hosts/odhcpd` (`openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults`).
- **Sugestão:**
  - *Antes (`L530`, `L574`, `L577`):*
    ```sh
    local lan_br="$(uci -q get network.lan.device 2>/dev/null || echo br-lan)"
    ...
    wired_json="${wired_json}{\"mac\":\"$v6_mac\",\"ip\":\"$(json_escape "$v6_ip")\",\"name\":\"$(json_escape "$v6_name")\",\"device\":\"$lan_br\",\"is_guest\":false}"
    ```
  - *Depois:*
    ```sh
    local lan_br="$(uci -q get network.lan.device 2>/dev/null || uci -q get network.lan.ifname 2>/dev/null || echo br-lan)"
    # Antes do fallback "Dispositivo IPv6", consultar /tmp/hosts/odhcpd por $v6_ip
    if [ -z "$v6_name" ] && [ -f "${ARK_ROOT:-}/tmp/hosts/odhcpd" ]; then
        v6_name="$(awk -v ip="$v6_ip" '$1==ip && $2!="" {print $2; exit}' "${ARK_ROOT:-}/tmp/hosts/odhcpd" 2>/dev/null || true)"
    fi
    wired_json="${wired_json}{\"mac\":\"$v6_mac\",\"ip\":\"$(json_escape "$v6_ip")\",\"name\":\"$(json_escape "$v6_name")\",\"device\":\"$(json_escape "$lan_br")\",\"is_guest\":false}"
    ```
  - *Impacto:* Resolve nomes reais de clientes DHCPv6 (`odhcpd`), mantém compatibilidade com OpenWrt 19.07/21.02 e escapa `$lan_br`.

---

### `speedtest_history_file()` (`root/usr/lib/ark/modules/devices.sh:L589-L593`) — Nota: B

- **O que faz e papel arquitetural:** Valida o identificador de WAN (`wan|wan2`), cria o diretório de histórico de speedtest e retorna o caminho do arquivo JSONL.
- **Contrato / forma correta de chamar:** `$1` = `wan` ou `wan2`. Sem lock próprio. Saída: `/etc/ark-router/speedtest-history/<wan>.jsonl` em stdout; exit code `0` (válido) ou `1` (inválido).
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:598` (`speedtest_history_append()`).
  - `root/usr/lib/ark/modules/devices.sh:613` (`speedtest_history_json()`, que é chamada por `speedtest-result` — **ação read-only**!). Argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Validação estrita por `case "$1" in wan|wan2)` elimina path traversal.
  - *Flash wear / preservação / sandbox:* (1) Executa `mkdir -p /etc/ark-router/speedtest-history` **na flash (`/overlay`) mesmo quando chamada apenas para leitura** (`speedtest_history_json` -> `speedtest-result`), gerando escrita em JFFS2/UBIFS em uma operação declarada somente-leitura (`common.sh:3465`). (2) Ignora `ARK_ROOT`: testes em sandbox que chamam esta função tentam criar `/etc/ark-router/speedtest-history` no sistema hospedeiro!
- **Confronto com upstream:** Em OpenWrt (`overlayfs` sobre SPI NOR 16 MB com JFFS2, `https://openwrt.org/docs/techref/flash.layout`), `/etc` reside em `/overlay` (blocos de erase finitos); diretórios de telemetria só devem ser criados no momento da escrita e respeitando `ARK_ROOT`.
- **Sugestão:**
  - *Problema:* `mkdir -p` em `/overlay` durante chamadas read-only e ausência de `ARK_ROOT`.
  - *Antes (`L589-L593`):*
    ```sh
    speedtest_history_file() {
        case "$1" in wan|wan2) ;; *) return 1 ;; esac
        mkdir -p /etc/ark-router/speedtest-history
        printf '/etc/ark-router/speedtest-history/%s.jsonl' "$1"
    }
    ```
  - *Depois:*
    ```sh
    speedtest_history_file() {
        local dir
        case "$1" in wan|wan2) ;; *) return 1 ;; esac
        dir="${ARK_ROOT:-}/etc/ark-router/speedtest-history"
        [ "${2:-0}" = "1" ] && mkdir -p "$dir"
        printf '%s/%s.jsonl' "$dir" "$1"
    }
    ```
  - *Impacto:* Elimina escritas indevidas em `/overlay` em leituras `speedtest-result` e isola corretamente sandboxes com `ARK_ROOT`.

---

### `speedtest_history_append()` (`root/usr/lib/ark/modules/devices.sh:L595-L609`) — Nota: B

- **O que faz e papel arquitetural:** Extrai métricas do JSON de resultado de um speedtest (`jsonfilter`), anexa um registro JSONL ao histórico persistente e mantém apenas as 12 entradas mais recentes.
- **Contrato / forma correta de chamar:** `$1` = `wan|wan2`, `$2` = caminho do arquivo JSON base (`$result_file`). Requer `common.sh` (`json_escape`), `jsonfilter`, e `speedtest_history_file()`. Chamada de dentro do subshell background de `speedtest-start` (fora do `ark_mutation.lock`). Saída: nenhuma; exit code `0` ou status do `mv`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1812` (`handle_devices()` `speedtest-start`: `speedtest_history_append "$selected_wan" "$base"`). Ordem e tipos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Todas as variáveis são `local`.
  - *Segurança / integridade JSON:* `L600-L604` extraem `download`, `latency`, `upload`, `conservative`, `aggressive` com `jsonfilter ... || printf 0`, mas **não validam se o valor extraído é numérico** antes de interpolar sem aspas (`%s`) em `L606-L607`. Se algum campo vier vazio ou `null` (ex.: `jsonfilter` imprimindo string vazia com exit 0), grava JSONL corrompido que quebra todas as leituras futuras em `speedtest_history_json()`.
  - *Concorrência e flash wear:* (1) `L607-L608` realiza **duas escritas na flash (`/overlay`)** por teste: primeiro `>> "$file"`, depois `tail -n 12 "$file" > "$file.tmp"` e `mv`. (2) Nome temporário fixo `$file.tmp` sem `$$` (corrida se houver escrita paralela e lixo remanescente se `tail` falhar).
- **Confronto com upstream:** Em OpenWrt JFFS2/UBIFS sobre flash SPI NOR, cada ciclo `append` + `rewrite` + `rename` dobra a amplificação de escrita; manter no máximo 1 escrita atômica via buffer em `/tmp` (ou gravar o histórico em `/tmp` com flush opcional) reduz desgaste em 50%.
- **Sugestão:**
  - *Problema:* Duas escritas em flash por teste, arquivo `.tmp` sem `$$` e falta de validação numérica antes de gravar JSONL.
  - *Antes (`L600-L608`):*
    ```sh
    download="$(jsonfilter -i "$result_file" -e '@.download_mbps' 2>/dev/null || printf 0)"
    ...
    printf '{"time":"%s",...,"download_mbps":%s,...}\n' ... >>"$file"
    tail -n 12 "$file" >"$file.tmp" && mv "$file.tmp" "$file"
    ```
  - *Depois:*
    ```sh
    file="$(speedtest_history_file "$wan" 1)" || return 0
    for _v in download latency upload conservative aggressive; do
        eval "case \"\$$_v\" in ''|*[!0-9.]*) $_v=0 ;; esac"
    done
    local tmp_hist="${file}.$$.tmp"
    {
        [ -f "$file" ] && tail -n 11 "$file"
        printf '{"time":"%s","wan":"%s","source_ip":"%s","download_mbps":%s,"latency_ms":%s,"suggested_kbps":{"conservative":%s,"balanced":%s,"aggressive":%s}}\n' \
            "$(json_escape "$stamp")" "$wan" "$(json_escape "$source_ip")" "$download" "$latency" "$conservative" "$upload" "$aggressive"
    } >"$tmp_hist" && mv -f "$tmp_hist" "$file" || rm -f "$tmp_hist"
    ```
  - *Impacto:* Reduz escrita na flash `/overlay` pela metade, torna a atualização atômica com PID único e garante JSONL sempre sintaticamente válido.

---

### `speedtest_history_json()` (`root/usr/lib/ark/modules/devices.sh:L611-L642`) — Nota: B

- **O que faz e papel arquitetural:** Lê os 3 registros mais recentes do histórico JSONL da WAN informada e retorna `{"items":[...],"average":{...}}` com médias de download, latência e bandas sugeridas.
- **Contrato / forma correta de chamar:** `$1` = `wan|wan2`. Requer `speedtest_history_file()` e `awk`. Ação read-only (sem lock). Saída: objeto JSON (sem `\n` final); exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1813` (`handle_devices()` `speedtest-start`).
  - `root/usr/lib/ark/modules/devices.sh:1829` (`handle_devices()` `speedtest-result`). Argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `L612` declara variáveis locais mortas `dn d l c b a` (SC2034, usadas apenas dentro do programa `awk`, não no shell). `L618` usa pipe `printf ... | while`, aceitável aqui pois `first` só é consumido dentro do subshell.
  - *Segurança / integridade:* `L622` imprime cada linha do arquivo JSONL crua dentro de `"items":[...]`; se uma linha estiver truncada por queda de energia durante escrita na flash, corrompe a resposta JSON inteira de `speedtest-result` sem recuperação. `L613` dispara `mkdir -p` na flash via `speedtest_history_file`.
  - *Concorrência:* Lê o arquivo após `tail -n 3` em memória (`last`), evitando leituras inconsistentes entre o array `items` e o cálculo de `average` (bom padrão).
- **Confronto com upstream:** `awk` `match($0, /.../)` com `RSTART`/`RLENGTH` é suportado por BusyBox `awk` (`CONFIG_BUSYBOX_DEFAULT_AWK=y`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in:1040`).
- **Sugestão:**
  - *Problema:* Side-effect em flash durante leitura (`mkdir -p`), variáveis mortas e propagação de linha JSONL truncada sem filtro.
  - *Antes (`L612-L623`):*
    ```sh
    local wan file last first dn d l c b a
    wan="$1"; file="$(speedtest_history_file "$wan")" || { printf '{"items":[],"average":{}}'; return 0; }
    ...
    printf '%s\n' "$last" | while IFS= read -r line; do
        [ -n "$line" ] || continue
        [ "$first" = 1 ] || printf ','
        first=0
        printf '%s' "$line"
    done
    ```
  - *Depois:*
    ```sh
    local wan file last first line
    wan="$1"; file="$(speedtest_history_file "$wan" 0)" || { printf '{"items":[],"average":{}}'; return 0; }
    [ -s "$file" ] || { printf '{"items":[],"average":{}}'; return 0; }
    last="$(tail -n 3 "$file" | awk '/^\{.*\}$/')"
    [ -n "$last" ] || { printf '{"items":[],"average":{}}'; return 0; }
    printf '{"items":['
    first=1
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        [ "$first" = 1 ] || printf ','
        first=0
        printf '%s' "$line"
    done <<EOF
    $last
    EOF
    ```
  - *Impacto:* Elimina side-effect em flash em consultas read-only, descarta linhas truncadas no JSONL e remove variáveis mortas.

---

### `speedtest_schedule_weak_cleanup()` (`root/usr/lib/ark/modules/devices.sh:L644-L657`) — Nota: B

- **O que faz e papel arquitetural:** Em roteadores com `/tmp` pequeno (`<= 160000` KiB, padrão) onde `speedtest-go` foi extraído temporariamente em RAM, agenda uma limpeza em background após 300 s para liberar RAM.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_SPEEDTEST_WEAK_TMP_KB` (default `160000`) e `ARK_SPEEDTEST_CLEANUP_DELAY` (default `300`). Chamada ao final de `speedtest-start` (já em background, sem lock). Saída: nenhuma; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1815` (`handle_devices()` `speedtest-start`).
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `L648` usa `df -k /tmp | awk 'NR==2{print $2}'` sem validar numérico (e sem `END{print $(NF-4)}` / `df -Pk`). `L656` não redireciona stdin (`</dev/null`).
  - *Segurança:* `L655` grava em caminho fixo `/tmp/ark-speedtest-cleanup.status` sem checar symlink (`[ ! -L ... ]`).
  - *Concorrência / race TOCTOU:* Não desduplica timers (nem grava PID/timestamp do último agendamento). Se o usuário rodar múltiplos testes, vários subshells `sleep 300` ficam ativos; quando um subshell antigo acorda enquanto `prepare_speedtest()` está baixando/extraindo um novo binário (antes de `speedtest-start` escrever `running` em `.status`), `rm -rf /tmp/ark-speedtest /tmp/ark-speedtest-download` (`L654`) apaga os arquivos em uso!
- **Confronto com upstream:** Em sistemas Linux/OpenWrt com `tmpfs` em `/tmp`, `rm -rf` concorrente sem lock ou marca de geração (`stamp`) cria corrida clássica TOCTOU entre preparo e limpeza.
- **Sugestão:**
  - *Problema:* Race TOCTOU entre timers acumulados de limpeza e `prepare_speedtest()`, falta de `</dev/null` e risco de symlink em `/tmp/ark-speedtest-cleanup.status`.
  - *Antes (`L650-L656`):*
    ```sh
    (
        sleep "${ARK_SPEEDTEST_CLEANUP_DELAY:-300}"
        grep -q 'running' /tmp/ark-speedtest-wan.status 2>/dev/null && exit 0
        grep -q 'running' /tmp/ark-speedtest-wan2.status 2>/dev/null && exit 0
        rm -rf /tmp/ark-speedtest /tmp/ark-speedtest-download
        echo cleaned >/tmp/ark-speedtest-cleanup.status
    ) >/dev/null 2>&1 &
    ```
  - *Depois:*
    ```sh
    local stamp_file="/tmp/ark-speedtest-cleanup.token" my_tok
    my_tok="$$.$(date +%s 2>/dev/null || echo 0)"
    rm -f "$stamp_file" 2>/dev/null || true
    printf '%s\n' "$my_tok" >"$stamp_file"
    (
        sleep "${ARK_SPEEDTEST_CLEANUP_DELAY:-300}"
        [ "$(cat "$stamp_file" 2>/dev/null)" = "$my_tok" ] || exit 0
        [ -d /tmp/ark-speedtest-download ] && exit 0
        grep -q 'running' /tmp/ark-speedtest-wan.status 2>/dev/null && exit 0
        grep -q 'running' /tmp/ark-speedtest-wan2.status 2>/dev/null && exit 0
        rm -rf /tmp/ark-speedtest /tmp/ark-speedtest-download
        rm -f /tmp/ark-speedtest-cleanup.status && printf 'cleaned\n' >/tmp/ark-speedtest-cleanup.status
    ) </dev/null >/dev/null 2>&1 &
    ```
  - *Impacto:* Apenas o último agendamento executa a limpeza e nunca remove diretórios durante um download ativo de `prepare_speedtest()`.

---

### `speedtest_download_fallback_mbps()` (`root/usr/lib/ark/modules/devices.sh:L659-L750`) — Nota: D

- **O que faz e papel arquitetural:** Mede velocidade de download em Mbps usando múltiplos streams HTTPS paralelos contra Fast.com (Netflix CDN, 8 streams × 25 MiB) com fallback para Cloudflare (`speed.cloudflare.com/__down?bytes=25000000`, 4 streams) quando `speedtest-go` não está disponível ou falha.
- **Contrato / forma correta de chamar:** `$1` = endereço IPv4 de origem da WAN (`wan_src`, opcional). Requer `common.sh` (`ark_curl_tls`, `ark_wget_tls`), `curl` ou `wget`, `awk`, `/proc/uptime`. Saída: taxa em Mbps (`%.2f` ou `0`) em stdout; exit code `0` (sucesso) ou `1` (0 bytes transferidos).
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1784` (`handle_devices()` `speedtest-start`: `speedtest_download_fallback_mbps "$source_ip"`).
  - `tests/test_super_manual_p1_fixes.py:71`. Argumentos corretos.
- **Auditoria de engenharia:**
  - *Bug comprovado (P0 — Inflação de 10× na taxa de download em timeout do `curl`):* Em `L691` e `L724`:
    ```sh
    (ark_curl_tls -fsS -m 15 $curl_bind -o /dev/null -w '%{size_download}' "..." 2>/dev/null || printf '0') > "$tmp_dir/s$count" &
    ```
    Quando o download excede `-m 15` segundos (o que ocorre em **toda** conexão `< 107 Mbps` no Fast.com de 8×25 MB = 200 MB, ou `< 53 Mbps` no Cloudflare de 4×25 MB = 100 MB), `curl` **imprime os bytes transferidos** via `-w '%{size_download}'` (ex.: `12500000`) **e** retorna exit code `28` (`CURLE_OPERATION_TIMEDOUT`). O operador `|| printf '0'` então anexa `'0'` logo após o número -> `125000000` -> `tr -dc '0-9'` (`L702`, `L735`) soma **10 vezes mais bytes do que os efetivamente baixados**, reportando ~500 Mbps num link de 50 Mbps! Verificado empiricamente com `curl -fsS -m 1 -o /dev/null -w '%{size_download}'` retornando `<bytes>` + exit 28.
  - *Segurança:* (1) `L677, L679, L691, L693, L724, L726` usam `ark_curl_tls`/`ark_wget_tls` (`common.sh:3742-3756`), que degradam silenciosamente para `-k`/`--no-check-certificate` se o relógio estiver dessincronizado ou sem `ca-bundle`. (2) `L681` extrai `urls` com `grep -o 'https://[^"]*'` da resposta remota sem restringir o host (ex.: `*.nflxvideo.net`) e sem filtrar metacaracteres glob (`*`, `?`, `[`), expandindo `for u in $urls $urls` (`L687`) **sem `set -f`**! (3) `$wan_src` (`L661`) não é validado com `valid_ipv4` antes de entrar sem aspas em `$curl_bind`/`$bind_opt` (SC2086).
  - *POSIX/BusyBox ash e lógica:* (1) `L693, L726`: no pipeline `ark_wget_tls ... | wc -c || printf '0'`, `wc -c` sempre retorna `0`, tornando `|| printf '0'` código morto; além disso, se `uclient-fetch` não suportar `--bind-address` (confirmado em `uclient-fetch.c:662-676`), o teste em `wan2` trafega silenciosamente pela rota padrão (`wan1`). (2) `L671`: `tmp_dir="/tmp/ark-st-dl-$$"` sem `trap` de limpeza em `INT`/`TERM` (vaza diretório se interrompido). (3) `L660`: variável local `dt` declarada e nunca usada em shell (SC2034). (4) `L691, L693`: `"${u}&range=0-26214400"` assume que `$u` sempre contém `?`.
- **Confronto com upstream:**
  - **`curl` (`--write-out` / `-m`):** O comportamento de `curl -w` emitir `size_download` mesmo quando a transferência termina com código `28` (timeout) está documentado em `curl(1)` e confirmado em execução real (`exit=28` após emitir `size_download`).
  - **OpenWrt `uclient-fetch`:** Conforme `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c:662-676` (`master`), `uclient-fetch` suporta `--header` e `--post-file`, mas **não** suporta `--bind-address`; logo `L666` corretamente evita passar `--bind-address`, porém perde o binding de origem em `wan2` quando `curl` não está instalado.
- **Sugestão:**
  - *Problema:* Inflação 10× no timeout do `curl -w ... || printf '0'`, globbing/URLs remotas não validadas, ausência de validação de `$wan_src` e falta de `trap` de limpeza.
  - *Antes (`L681-L696`, `L724`):*
    ```sh
    urls="$(printf '%s' "$fast_meta" | grep -o 'https://[^"]*')"
    ...
    for u in $urls $urls; do
        ...
        (ark_curl_tls -fsS -m 15 $curl_bind -o /dev/null -w '%{size_download}' "${u}&range=0-26214400" 2>/dev/null || printf '0') > "$tmp_dir/s$count" &
    ```
  - *Depois:*
    ```sh
    [ -z "$wan_src" ] || valid_ipv4 "$wan_src" || wan_src=""
    urls="$(printf '%s' "$fast_meta" | grep -oE 'https://[a-zA-Z0-9._-]+\.nflxvideo\.net/[a-zA-Z0-9._/?&=%+-]+')"
    ...
    # Capturar size_download sem concatenar '0' em caso de exit 28:
    (
        sz="$(ark_curl_tls -sS -m 15 ${wan_src:+--interface "$wan_src"} -o /dev/null -w '%{size_download}' "${u}&range=0-26214400" 2>/dev/null)"
        case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
        printf '%s\n' "$sz"
    ) > "$tmp_dir/s$count" &
    ```
    (Aplicar a mesma captura limpa na `L724` para Cloudflare e proteger `for u` com `set -f` / `set +f` e `trap 'rm -rf "$tmp_dir"' INT TERM`).
  - *Impacto:* Elimina inflação de 10× na velocidade de download em conexões `< 107 Mbps`, bloqueia URLs/globs maliciosos e evita vazamento de diretórios temporários.

---

### `speedtest_upload_fallback_mbps()` (`root/usr/lib/ark/modules/devices.sh:L752-L796`) — Nota: B

- **O que faz e papel arquitetural:** Mede taxa de upload em Mbps enviando um payload de 4 MiB (`/dev/zero`) via HTTP POST para `https://speed.cloudflare.com/__up` com `curl` ou `wget`.
- **Contrato / forma correta de chamar:** `$1` = endereço IPv4 de origem (`wan_src`, opcional). Requer `common.sh` (`ark_curl_tls`, `ark_wget_tls`), `dd`, `awk`, `/proc/uptime`, `curl` ou `wget`. Saída: taxa em Mbps (`%.2f` ou `0`); exit code `0` (sucesso) ou `1` (falha).
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1793` (`handle_devices()` `speedtest-start`: `speedtest_upload_fallback_mbps "$source_ip"`).
  - `tests/test_super_manual_p1_fixes.py:79`. Argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash e lógica:* `L766-L767`: `dd if=/dev/zero of="$up_file" bs=1048576 count=4 || true` seguido de `[ ! -s "$up_file" ]`. Se `/tmp` (tmpfs) estiver quase cheio e `dd` gravar apenas 1 MiB antes de `ENOSPC`, `[ -s "$up_file" ]` ainda é **verdadeiro**, mas `L792` calcula `mbps=(4.194304 * 8) / dt` assumindo 4 MiB completos — **superestimando o upload em até 4×** e induzindo limites SQM errados! Além disso, se `dd` e o POST forem interrompidos por `SIGTERM`/`SIGINT`, o arquivo de 4 MiB em `/tmp` (`/tmp/ark-speedtest-up-$$.dat`) vaza permanentemente em RAM (sem `trap` de limpeza).
  - *Segurança:* `$wan_src` não validado antes de `$curl_bind`/`$bind_opt` (SC2086); usa `ark_curl_tls`/`ark_wget_tls` com possível downgrade TLS `-k`. Em `uclient-fetch` sem `curl`, `wan2` não faz bind de origem.
- **Confronto com upstream:** `curl` `--data-binary @file` e `uclient-fetch` `--post-file=` (`https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c:664`) são suportados no OpenWrt 24.10.
- **Sugestão:**
  - *Problema:* Escrita parcial de `dd` em `/tmp` cheio infla upload até 4×; sem `trap` vaza 4 MiB de RAM; `$wan_src` não validado.
  - *Antes (`L765-L772`, `L789-L795`):*
    ```sh
    up_file="/tmp/ark-speedtest-up-$$.dat"
    dd if=/dev/zero of="$up_file" bs=1048576 count=4 >/dev/null 2>&1 || true
    if [ ! -s "$up_file" ]; then rm -f "$up_file"; printf '0'; return 1; fi
    ...
    awk -v s="$start" -v e="$end" 'BEGIN{ dt=e-s; if (dt < 0.2) dt=0.2; mbps=(4.194304 * 8) / dt; ... }'
    ```
  - *Depois:*
    ```sh
    [ -z "$wan_src" ] || valid_ipv4 "$wan_src" || wan_src=""
    up_file="/tmp/ark-speedtest-up-$$.dat"
    trap 'rm -f "$up_file"' INT TERM
    if ! dd if=/dev/zero of="$up_file" bs=1048576 count=4 >/dev/null 2>&1; then
        rm -f "$up_file"; trap - INT TERM; printf '0'; return 1
    fi
    local actual_bytes
    actual_bytes="$(wc -c < "$up_file" 2>/dev/null | tr -dc '0-9')"
    [ "${actual_bytes:-0}" -ge 1048576 ] || { rm -f "$up_file"; trap - INT TERM; printf '0'; return 1; }
    ...
    awk -v s="$start" -v e="$end" -v bytes="$actual_bytes" 'BEGIN{
        dt=e-s; if (dt < 0.2) dt=0.2
        mbps=(bytes * 8.0) / (dt * 1000000.0)
        if (mbps > 0) printf "%.2f", mbps; else printf "0"
    }'
    ```
  - *Impacto:* Evita medição falsa em `/tmp` com baixa RAM e impede vazamento de 4 MiB em cancelamento.

---

### `device_limits_json()` (`root/usr/lib/ark/modules/devices.sh:L798-L818`) — Nota: B

- **O que faz e papel arquitetural:** Serializa as regras de limite de banda configuradas em `/etc/config/equipe_devices` num objeto JSON indexado por MAC em maiúsculas.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `/etc/config/equipe_devices` via `uci`. Ação read-only (`device-limits-list` casa com `*-list` em `common.sh:3465`). Saída: JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:2012` (`handle_devices()` braço `device-limits-list`), via `root/usr/sbin/equipe-dashboard-control:298-300`. Sem chamador direto em `src/modules/*.js` (usada via CLI/diagnóstico).
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `L800` testa `[ -f /etc/config/equipe_devices ]` hardcoded ignorando `ARK_ROOT` (divergente de `L827` e `L1062`). `L808` usa encadeamento `[ ... ] || [ ... ] && lan_bypass=false || lan_bypass=true` (funciona pois atribuição retorna 0, mas frágil).
  - *Segurança / integridade JSON:* `L805-L806` e `L815` passam `$down` e `$up` sem saneamento numérico para `printf '%d'` (valor não-numérico ou vazio no UCI provoca erro `invalid number` no stderr) e passam `$dev_mac` sem validação `valid_mac` nem `json_escape` para `"%s":`.
- **Confronto com upstream:** `printf '%d'` em POSIX/BusyBox falha com diagnóstico em stderr quando o argumento não é inteiro válido.
- **Sugestão:**
  - *Problema:* Falta de `ARK_ROOT`, ausência de validação numérica para `down`/`up` e de validação/escape de `dev_mac`.
  - *Antes (`L800`, `L805-L816`):*
    ```sh
    [ -f /etc/config/equipe_devices ] || { printf '{}\n'; return 0; }
    ...
    down="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
    up="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
    ...
    printf '"%s":{"enabled":%s,"down":%d,"up":%d,"lan_bypass":%s}' "$dev_mac" ... "$down" "$up" "$lan_bypass"
    ```
  - *Depois:*
    ```sh
    [ -f "${ARK_ROOT:-}/etc/config/equipe_devices" ] || [ -f /etc/config/equipe_devices ] || { printf '{}\n'; return 0; }
    ...
    down="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
    up="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
    case "$down" in ''|*[!0-9]*) down=0 ;; esac
    case "$up" in ''|*[!0-9]*) up=0 ;; esac
    valid_mac "$dev_mac" || continue
    printf '"%s":{"enabled":%s,"down":%d,"up":%d,"lan_bypass":%s}' "$dev_mac" "$( [ "$enabled" = 1 ] && printf true || printf false )" "$down" "$up" "$lan_bypass"
    ```
  - *Impacto:* Elimina quebra de JSON e erros `printf %d` diante de UCI malformado e restaura paridade com `ARK_ROOT`.

---

### `_ark_apply_device_limits_fw3()` (`root/usr/lib/ark/modules/devices.sh:L820-L1052`) — Nota: C

- **O que faz e papel arquitetural:** Gera e aplica regras de limitação de banda por dispositivo para OpenWrt legado com `firewall3` (`iptables`/`ip6tables`), usando `xt_hashlimit` (modo bytes) ou fallback `xt_limit` (modo pacotes), persistindo `/etc/ark/apply_limits.sh` como `firewall.ark_limits` (`type=script`) e gerenciando o snapshot `saved_*` de `flow_offloading`.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`is_fw3`, `ark_is_satellite_or_ap`, `ark_is_hub_mode`), `validation.sh` e UCI `equipe_devices`/`dhcp`/`firewall`/`sqm`/`mwan3`. Lê `ARK_ROOT` e `ARK_TEST_FW3_HASHLIMIT`. Deve rodar sob `ark_mutation.lock`. Saída: silenciosa; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1056` (`apply_device_bandwidth_limits()` quando `is_fw3` retorna 0).
  - Indiretamente: `devices.sh:2015` (`device-limits-apply`), `devices.sh:2255` (`device-save`), `tests/test_fw3_1907_parity.py:73,88,96`.
- **Auditoria de engenharia:**
  - *Segurança (P0 — Injeção de comandos shell no script `root` `/etc/ark/apply_limits.sh`):* Embora `dev_mac` seja validado (`L873`), **`dev_ip` (`L880-L891`) e `dev_ip6_list` (`L894`) NÃO passam por `valid_ipv4`/`valid_ipv6`** antes de serem escritos **sem aspas** dentro do script executável `/etc/ark/apply_limits.sh` (`L931`, `L949`, `L969`):
    ```sh
    printf 'iptables -A ARK_DEV_LIMITS -d %s -j ARK_DL_%d\n' "$dev_ip" "$idx" >> "$tmp_sh"
    ```
    Se `/tmp/dhcp.leases` for envenenado (ex.: satélite sincronizado via HTTP plano) ou `dhcp.$hsec.ip` contiver metacaracteres shell (`;...` ou `$(...)`), o código é executado como **`root`** em `L1015` (`/bin/sh "$apply_sh"`) e em todo boot/reload do firewall. Mesmo sem ataque: `dhcp.$hsec.ip='ignore'` (valor UCI válido do OpenWrt para ignorar um host) produz `iptables -A ARK_DEV_LIMITS -d ignore -j ARK_DL_1`, que falha silenciosamente (`>/dev/null 2>&1`), deixando o dispositivo sem limite.
  - *Bugs técnicos e de estado:*
    1. *Detecção falsa de `xt_hashlimit` (`L834`):* `iptables -m hashlimit -h >/dev/null 2>&1` valida apenas a biblioteca userspace `libxt_hashlimit.so`, **não** se o módulo de kernel `xt_hashlimit.ko` está carregado/presente. Em imagens 19.07/21.02 com userspace presente mas sem `kmod-ipt-hashlimit-extra`, todas as regras `-m hashlimit` falham silenciosamente na `L1015` e o fallback `xt_limit` nunca é usado.
    2. *Preservação de estado `saved_*` e conflito com `sqm.sh` (`L999-L1047`):* (a) Se `flow_offloading_hw` originalmente não existia (`__unset__`), `L1000` grava `0` e `L1043` restaura `0` em vez de deletar a chave; (b) `sqm.sh:1452` verifica `grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]"` (chaves inexistentes; `devices.sh` usa `limit_enabled`/`limit_down`/`limit_up`), portanto ao desativar SQM enquanto um limite por dispositivo está ativo, `sqm.sh` **reativa `flow_offloading=1`**, fazendo pacotes bypassarem `FORWARD` (`ARK_DEV_LIMITS`)!
    3. *Execução duplicada e corrida (`L1011, L1015`):* `/etc/init.d/firewall reload` (que já chama `/etc/ark/apply_limits.sh` pois `reload='1'`) é seguido imediatamente por `/bin/sh "$apply_sh"`, executando duas vezes.
    4. *Limitações de rede:* `L894` usa regex `tolower($0) ~ m` sem filtrar entradas `FAILED`/`INCOMPLETE` nem endereços multicast/scoped (`%dev`); download IPv6 depende de snapshot estático de `ip -6 neigh` (clientes com RFC 4941 privacy extensions trocam de IPv6 e escapam do limite); `down_mbps`/`up_mbps` sem teto superior podem estourar aritmética de 32 bits em BusyBox `ash` se valor for exagerado.
  - *POSIX/BusyBox ash:* Múltiplos `>> "$tmp_sh"` individuais (SC2129); limpeza inline em `L1021-1027` usa um único `-D FORWARD` em vez de `while`.
- **Confronto com upstream:**
  - **`iptables-extensions(8)` (`hashlimit`):** Conforme `https://man7.org/linux/man-pages/man8/iptables-extensions.8.html` (seção `hashlimit`) e Linux kernel `net/netfilter/xt_hashlimit.c:559-590` (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/xt_hashlimit.c`, `master`), `--hashlimit-above Xkb/s --hashlimit-burst Ykb --hashlimit-mode dstip|srcip` é válido em modo bytes (125 kb/s ≈ 1 Mbps), e `down_burst = down_kbps + 4` satisfaz o piso de burst >= 1 s.
  - **Linux kernel `net/netfilter/xt_limit.c:48,98-103`** (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/xt_limit.c`, `master`): o teto `10000/s` em `L909, L914` corresponde corretamente a `XT_LIMIT_SCALE = 10000` (máximo de 10.000 pacotes/s no `xt_limit`).
  - **OpenWrt `firewall3`:** `firewall.ark_limits` com `type=script` e `reload='1'` é suportado nativamente pelo `fw3`.
- **Sugestão:**
  - *Problema:* Injeção shell em `/etc/ark/apply_limits.sh` via `dev_ip`/`dev_ip6_list` não validados; teste userspace-only de `xt_hashlimit`; `saved_flow_offloading_hw` sem `__unset__`; execução dupla no reload.
  - *Antes (`L834`, `L880-L895`, `L931`, `L1000-L1005`):*
    ```sh
    elif [ -z "${ARK_ROOT:-}" ] && command -v iptables >/dev/null 2>&1 && iptables -m hashlimit -h >/dev/null 2>&1; then
        has_hashlimit=1
    fi
    ...
    dev_ip="$(uci -q get "dhcp.$hsec.ip")"
    ...
    dev_ip6_list="$(ip -6 neigh show 2>/dev/null | awk -v m="$dev_mac" 'tolower($0) ~ m && $1 ~ /:/ && $1 !~ /^fe80:/ {print $1}')"
    ```
  - *Depois:*
    ```sh
    elif [ -z "${ARK_ROOT:-}" ] && command -v iptables >/dev/null 2>&1 && \
         { [ -d /proc/net/ipt_hashlimit ] || grep -qw xt_hashlimit /proc/modules 2>/dev/null || [ -e /sys/module/xt_hashlimit ]; }; then
        has_hashlimit=1
    fi
    ...
    [ -n "$dev_ip" ] && valid_ipv4 "$dev_ip" || dev_ip=""
    if [ -z "${ARK_ROOT:-}" ]; then
        dev_ip6_list="$(ip -6 neigh show 2>/dev/null | awk -v m="$dev_mac" '
            /(REACHABLE|STALE|DELAY|PROBE)[[:space:]]*$/ {
                for (i=2; i<NF; i++) if ($i=="lladdr" && tolower($(i+1))==m) {
                    if ($1 ~ /^[0-9a-fA-F:]+$/ && tolower($1) !~ /^(fe80:|ff)/) print $1;
                    break;
                }
            }')"
    fi
    # E validar cada ip6_addr com valid_ipv6 antes de escrever em "$tmp_sh",
    # além de limitar down_mbps/up_mbps a <= 10000 e capturar cur_fo_hw com '__unset__'.
    ```
  - *Impacto:* Fecha vetor de RCE como `root` via script de firewall, garante fallback real para `xt_limit` quando `xt_hashlimit.ko` não existe e preserva exatamente o estado UCI `__unset__`.

---

### `_ark_fw3_lim_clean()` (`root/usr/lib/ark/modules/devices.sh:L843-L853`) — Nota: B

- **O que faz e papel arquitetural:** Função auxiliar aninhada dentro do heredoc que gera `/etc/ark/apply_limits.sh`, responsável por desconectar e apagar a chain `ARK_DEV_LIMITS` e todas as sub-chains `ARK_DL_<N>` / `ARK_UL_<N>` em `iptables` e `ip6tables` antes de recriar as regras.
- **Contrato / forma correta de chamar:** `$1` = binário (`iptables` ou `ip6tables`). Executada exclusivamente no contexto do script `/etc/ark/apply_limits.sh` gerado por `_ark_apply_device_limits_fw3()`. Saída: silenciosa; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:854` (`_ark_fw3_lim_clean iptables`, no heredoc gerado).
  - `root/usr/lib/ark/modules/devices.sh:855` (`_ark_fw3_lim_clean ip6tables`, no heredoc gerado). Argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Usa `local tool="$1" ch` (válido em BusyBox `ash`). Filtra nomes de sub-chains estritamente via `sed -n 's/^-N \(ARK_[DU]L_[0-9][0-9]*\)$/\1/p'` (sem risco de injeção no loop `for ch`).
  - *Concorrência / idempotência:* `L846` executa `"$tool" -D FORWARD -j ARK_DEV_LIMITS` **apenas uma vez**. Se `apply_limits.sh` rodar concorrentemente ou após falha parcial (ex.: dupla chamada `L1011`+`L1015`), podem existir 2+ saltos `-j ARK_DEV_LIMITS` na chain `FORWARD`; um único `-D` remove só o primeiro, fazendo `-X ARK_DEV_LIMITS` (`L848`) falhar com `Too many links` (silenciado por `2>/dev/null || true`) e deixando referências duplicadas acumuladas em `FORWARD`! (O mesmo defeito se repete no bloco de limpeza inline em `L1021-1027`.)
- **Confronto com upstream:** Em `iptables(8)`, `-D chain rule-specification` remove apenas a primeira ocorrência correspondente; `-X chain` exige contagem de referências igual a zero.
- **Sugestão:**
  - *Problema:* Remoção única `-D FORWARD` não limpa saltos duplicados, bloqueando `-X` e duplicando regras em reloads concorrentes.
  - *Antes (`L846-L848`):*
    ```sh
    "$tool" -D FORWARD -j ARK_DEV_LIMITS 2>/dev/null || true
    "$tool" -F ARK_DEV_LIMITS 2>/dev/null || true
    "$tool" -X ARK_DEV_LIMITS 2>/dev/null || true
    ```
  - *Depois:*
    ```sh
    while "$tool" -D FORWARD -j ARK_DEV_LIMITS 2>/dev/null; do :; done
    "$tool" -F ARK_DEV_LIMITS 2>/dev/null || true
    "$tool" -X ARK_DEV_LIMITS 2>/dev/null || true
    ```
  - *Impacto:* Torna a limpeza 100% idempotente mesmo após interrupções ou reloads concorrentes de `fw3`.

---

### `apply_device_bandwidth_limits()` (`root/usr/lib/ark/modules/devices.sh:L1054-L1238`) — Nota: C

- **O que faz e papel arquitetural:** Gera e carrega a tabela `inet ark_device_limits` em `nftables` (`fw4`) para limitar banda (download/upload IPv4 e IPv6, com opção `lan_bypass`), desativa `flow_offloading` salvando `saved_*` para evitar bypass do hook `forward`, ou despacha para `_ark_apply_device_limits_fw3()` em `fw3`.
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`is_fw3`, `ark_is_satellite_or_ap`, `ark_is_hub_mode`), `validation.sh`, `nft` e UCI `equipe_devices`/`dhcp`/`firewall`/`sqm`/`mwan3`. Lê `ARK_ROOT`. Deve rodar sob `ark_mutation.lock`. Saída: erros em stderr se falhar `nft -c -f`; exit code `0` ou `1`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:2015` (`handle_devices()` `device-limits-apply` — **atenção:** ignora o exit code de retorno!).
  - `root/usr/lib/ark/modules/devices.sh:2255` (`handle_devices()` `device-save` — também ignora o exit code!).
  - `tests/test_fw3_1907_parity.py:73,88,96` e `tests/test_super_manual_p0_fixes.py:179,192,201,204`.
- **Auditoria de engenharia:**
  - *Segurança (P0 — Injeção de diretivas `nft` e DoS total do ruleset via entradas não validadas):* Ao contrário da versão `fw3` (`L869-L873`), aqui **NENHUM** de `down_mbps`, `up_mbps` (`L1078-L1080`), `dev_mac` (`L1081`), `dev_ip` (`L1086-L1100`) e `dev_ip6_list` (`L1102`) é validado!
    - Se `down_mbps` ou `up_mbps` for vazio/não-numérico, `[ "$down_mbps" -gt 0 ]` falha com erro sintático no BusyBox `ash`.
    - Se `dev_mac` (ou `dev_ip` vindo de `dhcp.$hsec.ip` / `/tmp/dhcp.leases`, inclusive `ip='ignore'` ou lease envenenado em satélite) ou `ip6_addr` contiver diretivas `nft` ou tokens inválidos, injeta regras arbitrárias em `/etc/ark/ark_device_limits.nft` ou faz `nft -c -f "$tmp_nft"` (`L1176`) falhar e **abortar a aplicação de limites para TODOS os dispositivos**.
  - *Isolamento `ARK_ROOT` e código morto:* (1) `L1099` e `L1102` executam `ip neigh show` e `ip -6 neigh show` mesmo quando `ARK_ROOT` está definido, vazando vizinhos reais do host para o sandbox; `L1102` usa regex `~` sem filtrar `FAILED`/`INCOMPLETE`/`ff00::/8`. (2) `L1171-L1175` (`if [ -z "${ARK_ROOT:-}" ] && is_fw3`) é **código morto** porque `L1055-L1058` já retornou se `is_fw3`. (3) `L1184` no script `apply_limits.sh` hardcoda `/usr/sbin/nft` em vez de usar `command -v nft` como `L1067`. (4) `L1182-L1186` escreve `$apply_sh` in-place (não atômico).
  - *Concorrência / atomicidade / preservação de estado:* (1) `L1073` já inclui `table inet ark_device_limits\ndelete table inet ark_device_limits\n...` para substituição atômica via `nft -f`; porém `L1187` faz `"$nft_bin" delete table inet ark_device_limits` **antes** de `L1188` (`"$nft_bin" -f "$nft_file"`), quebrando a atomicidade e abrindo uma janela sem regras entre `L1187` e `L1188`. (2) Mesmo drift de `saved_flow_offloading_hw` (`0` vs `__unset__`) e conflito com `sqm.sh:1452` (`dl_kbps|ul_kbps` vs `limit_enabled`). (3) Limitações de rede: quando `dev_ip` está vazio (`L1140-L1165`), o limite de **download IPv4** é completamente omitido; download IPv6 depende de snapshot estático `ip -6 neigh` (burlado por RFC 4941 privacy); `lan_bypass` IPv6 (`fe80::/10, fc00::/7`) não faz bypass de tráfego LAN-LAN em endereços GUA do prefixo delegado; usa policing por drop (`nft limit`), não shaping `tc`/HTB (o cabeçalho `L4` menciona `tc/HTB` erroneamente).
- **Confronto com upstream:**
  - **OpenWrt `firewall4` (`fw4.uc:3509,978`):** Conforme `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc:3500-3528` (`master`), na seção `include` o campo `reload` está declarado `reload: [ "bool", null, UNSUPPORTED ]` — logo `L1193` (`uci -q set firewall.ark_limits.reload='1'`) gera aviso `option 'reload' is not supported by fw4` a cada reload do firewall.
  - **Linux kernel `nf_flow_table_ip.c:819,904` e `firewall4/ruleset.uc:21-26,140-142`:** O flowtable `inet fw4 ft` atua no hook `ingress` (`priority 0`) retornando `NF_STOLEN` (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/nf_flow_table_ip.c:819,904`, `master`), fazendo pacotes de fluxos já offloaded pularem o hook `forward` completamente — portanto desativar `flow_offloading` e remover `flowtable inet fw4 ft` (`L1209`) é tecnicamente **necessário e correto** para impedir bypass.
  - **Netfilter `nft(8)` e `nft_limit.c:58-101`:** Conforme `https://www.netfilter.org/projects/nftables/manpage.html` (seção `LIMIT STATEMENT`) e `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/nft_limit.c:58-101`, `limit rate over X kbytes/second burst Y kbytes drop` é sintaxe válida (`kbytes` = 1024 bytes, dando erro de +2,4% sobre `mbps * 125` decimal). `ether saddr` na família `inet` hook `forward` funciona para quadros vindos de interfaces Ethernet/bridge (`ARPHRD_ETHER`).
- **Sugestão:**
  - *Problema:* Falta de validação de `down_mbps`, `up_mbps`, `dev_mac`, `dev_ip`, `dev_ip6_list`; janela não-atômica em `L1187`; `reload='1'` unsupported em `fw4`; código morto `L1171-L1175`; vazamento de `ip neigh` com `ARK_ROOT`.
  - *Antes (`L1078-L1103`, `L1187-L1194`):*
    ```sh
    down_mbps="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
    up_mbps="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
    [ "$down_mbps" -gt 0 ] || [ "$up_mbps" -gt 0 ] || continue
    dev_mac="$(uci -q get "equipe_devices.$sec.mac" | tr 'A-F' 'a-f')"
    [ -n "$dev_mac" ] || continue
    ...
    "$nft_bin" delete table inet ark_device_limits 2>/dev/null || true
    "$nft_bin" -f "$nft_file" 2>/dev/null || true
    ...
    uci -q set firewall.ark_limits.reload='1'
    ```
  - *Depois:*
    ```sh
    down_mbps="$(uci -q get "equipe_devices.$sec.limit_down" || printf 0)"
    up_mbps="$(uci -q get "equipe_devices.$sec.limit_up" || printf 0)"
    case "$down_mbps" in ''|*[!0-9]*) down_mbps=0 ;; esac
    case "$up_mbps" in ''|*[!0-9]*) up_mbps=0 ;; esac
    [ "$down_mbps" -gt 10000 ] && down_mbps=10000
    [ "$up_mbps" -gt 10000 ] && up_mbps=10000
    [ "$down_mbps" -gt 0 ] || [ "$up_mbps" -gt 0 ] || continue
    dev_mac="$(uci -q get "equipe_devices.$sec.mac" | tr 'A-F' 'a-f')"
    printf '%s' "$dev_mac" | grep -Eq '^[0-9a-f]{2}(:[0-9a-f]{2}){5}$' || continue
    # Validar dev_ip com valid_ipv4 e cada ip6_addr com valid_ipv6; proteger ip neigh com [ -z "${ARK_ROOT:-}" ]
    ...
    # Aplicar atomicamente (o arquivo já começa com table + delete table + table { ... }):
    [ -z "${ARK_ROOT:-}" ] && "$nft_bin" -f "$nft_file" 2>/dev/null || true
    uci -q delete firewall.ark_limits.reload 2>/dev/null || true
    ```
  - *Impacto:* Fecha injeção `nft` e evita falha em cascata do ruleset inteiro, elimina janela sem limites durante reload e remove warning `UNSUPPORTED` do `fw4`.

---

### `device_apply_parental()` (`root/usr/lib/ark/modules/devices.sh:L1240-L1507`) — Nota: D

- **O que faz e papel arquitetural:** Aplica controle parental por dispositivo (`default`, `custom` com bloqueio adulto/SafeSearch/serviços ou `bypass`), editando `clients.persistent` em `/etc/adguardhome/adguardhome.yaml` (via `python3` ou fallback `ucode`) e, caso AdGuardHome não esteja ativo ou falhe, criando regra DNAT IPv4 de firewall redirecionando porta 53 para `94.140.14.15` (AdGuard Family DNS).
- **Contrato / forma correta de chamar:** `$1=mac`, `$2=ip`, `$3=name`, `$4=mode` (`default|custom|bypass`), `$5=parental_block` (`0|1`), `$6=safesearch` (`0|1`), `$7=services` (CSV). Requer `validation.sh` (`device_suffix`) e UCI `equipe_perf`/`equipe_devices`/`firewall`. Lê `ARK_ROOT`. Deve rodar sob `ark_mutation.lock`. Saída: silenciosa; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:2257` (`handle_devices()` `device-save`: `device_apply_parental "$mac" "$ip" "$name" "$parental_mode" "$parental_block" "$safesearch" "$blocked_services"`). **Atenção:** quando `mode=automatic` em `device-save`, `$ip` (`$5`) não foi validado com `valid_ipv4` e `$name` (`$3`) não foi filtrado contra `\n`!
  - `tests/test_super_manual_p1_fixes.py:135`. Ordem dos 7 parâmetros compatível.
- **Auditoria de engenharia:**
  - *Segurança (P0 — Injeção YAML + rebaixamento de permissões para `chmod 644`):*
    1. `L1314` (Python) e `L1434` (ucode) escapam apenas `\` e `"`, **não escapam `\n`, `\r` nem caracteres de controle** em `p_name`. Uma quebra de linha em `p_name` injeta chaves YAML arbitrárias em `adguardhome.yaml`.
    2. `L1310-L1312` e `L1433` interpolam `ip` e `mac` diretamente em `'        - "' + ip + '"\n'` **sem validar `valid_ipv4`/`valid_mac_anycase` nem escapar**. Como `device-save` não valida `$ip` no modo `automatic`, `$ip` pode quebrar/injetar YAML.
    3. `L1393` e `L1462` executam **`chmod 644 "$agh_yaml"`** (legível por todos os usuários locais!), **desfazendo o `chmod 600 /etc/adguardhome/adguardhome.yaml`** explicitamente aplicado em `root/usr/lib/ark/modules/adblock.sh:1164,1168,1177` para proteger a seção `users:` (credenciais/hashes bcrypt de admin do AdGuardHome).
  - *Bugs funcionais graves (P0):*
    1. *Destruição de outros clientes por substring match (`L1305` Python e `L1429` ucode):* `(ip and ip in block)` casa substring sem delimitador de aspas! Ao salvar controle parental para `192.168.1.10`, a função **apaga silenciosamente** os clientes persistentes `192.168.1.100`, `192.168.1.101`, `192.168.1.102`, ..., `192.168.1.109`! Da mesma forma, `'name: ' + name_clean in b_clean` com `name="TV"` apaga `"TV Sala"` e `"TV Quarto"`.
    2. *Falso positivo silencioso no Python (`L1276`, `L1379-L1381`):* `except Exception: pass` termina com **exit code 0**, e se `  persistent:` não existir no arquivo (como ocorre no `adguardhome.yaml` inicial criado por `adblock.sh:1134-1162`!), o script também termina com exit 0 -> `&& agh_updated=1` marca **`agh_updated=1` falsamente**, desabilitando o fallback de firewall (`L1469`) e deixando o dispositivo **sem nenhum controle parental**! (No caminho `ucode` `L1407`, `if (idx_p < 0) exit(1)` falha corretamente — comportamento divergente entre Python e ucode.)
    3. *Parser textual dependente da ordem `  persistent:` -> `\nlog:` (`L1279-L1283`, `L1410-L1411`):* Se `\nlog:` não existir após `clients:`, `idx_log = len(content)` engole e destrói quaisquer seções posteriores (`os:`, `schema_version:`, `users:`).
    4. *Escrita não-atômica (`L1377`, `L1449`):* Grava `adguardhome.yaml` in-place em vez de `.tmp` + `mv`.
  - *POSIX/BusyBox ash e isolamento:* (1) `L1259-L1381` envolve o script Python em **aspas duplas** no shell (frágil contra `$`/backtick e obriga escape quádruplo `\\\\\\\\`). (2) `L1471`: `has_custom_dns` **não foi declarada `local`**, vazando variável global. (3) `L1476, L1499, L1504` executam `/etc/init.d/firewall reload` **sem checar `[ -z "${ARK_ROOT:-}" ]`** e duplicam o reload feito em `device-save:2280`. (4) Fallback DNAT cobre apenas DNS IPv4 porta 53 (`94.140.14.15`), deixando passar DNS IPv6, DoT (853), DoH (443) e ignorando `blocked_services`.
- **Confronto com upstream:**
  - **AdGuardHome (`internal/home/config.go:124-135` e `internal/configmgr/clients.go:47-96`):** Conforme `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/internal/home/config.go` e `internal/configmgr/clients.go` (`master`), `Clients` precede `Log` na serialização padrão, porém o campo `safesearch_enabled` emitido em `L1323, L1356, L1446` foi substituído pelo bloco estruturado `safe_search:` (`SafeSearchConf`).
  - **OpenWrt `firewall4` (`fw4.uc:2848-2851,3002`) e `firewall3` (`redirects.c:37,573`):** Verificado em `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` e `https://raw.githubusercontent.com/openwrt/firewall3/master/redirects.c`: ambos suportam `src_mac` em `redirect` com `target=DNAT` e `proto='tcp udp'`.
- **Sugestão:**
  - *Problema:* Injeção YAML, `chmod 644` expondo `users:`, substring match apagando clientes vizinhos, `except Exception: pass` mascarando falhas, `has_custom_dns` global e reload sem guarda `ARK_ROOT`.
  - *Antes (`L1305`, `L1314`, `L1379-L1393`, `L1471`, `L1499`):*
    ```python
    if (mac_clean and mac_clean in b_clean) or (ip and ip in block) or (name_clean and ('name: "' + name_clean + '"' in b_clean or 'name: ' + name_clean in b_clean)):
        continue
    ...
    name_escaped = name.replace('\\', '\\\\').replace('"', '\\"')
    ...
    except Exception:
        pass
    ```
    ```sh
    chmod 644 "$agh_yaml" 2>/dev/null || true
    ...
    has_custom_dns="$(uci -q get ...)"
    /etc/init.d/firewall reload >/dev/null 2>&1 || true
    ```
  - *Depois:*
    ```sh
    local has_custom_dns
    valid_mac_anycase "$p_mac" || return 1
    [ -z "$p_ip" ] || valid_ipv4 "$p_ip" || p_ip=""
    p_name="$(printf '%s' "$p_name" | tr -d '\r\n\000-\037')"
    # No parser Python (em heredoc 'PYEOF' de aspas simples!) e ucode:
    # 1) Exigir match exato de ID/linha: `f'- "{ip}"\n' in block` ou regex `r'^\s*-\s*["\']?' + re.escape(ip) + r'["\']?\s*$'`
    # 2) Se `idx_p == -1` ou exceção: `sys.exit(1)` (nunca `pass` com exit 0)
    # 3) Localizar próximo bloco raiz com regex `^[^\s#]+:` em vez de assumir `\nlog:`
    # 4) Escrever em `${agh_yaml}.ark.tmp.$$` com `chmod 600` e `os.replace()` atômico
    chmod 600 "$agh_yaml" 2>/dev/null || true
    ...
    [ -z "${ARK_ROOT:-}" ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
    ```
  - *Impacto:* Fecha injeção YAML e exposição de credenciais do AdGuardHome, impede exclusão acidental de outros dispositivos (`.10` vs `.100`) e ativa corretamente o fallback de firewall em falhas reais.

---

### `can_install_speedtest_flash()` (`root/usr/lib/ark/modules/devices.sh:L1509-L1524`) — Nota: A

- **O que faz e papel arquitetural:** Verifica se `/overlay` (com fallback `/`) possui espaço suficiente após instalar `speedtest-go` (~5 MiB) mantendo > 10 MiB livres e >= 20% livres, evitando esgotar flash SPI de 16 MB.
- **Contrato / forma correta de chamar:** Sem argumentos; depende de `df` e `awk`. Saída: nenhuma; exit code `0` (pode instalar na flash) ou `1` (usar RAM `/tmp`).
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1550` (`prepare_speedtest()`).
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Política defensiva correta para routers 16 MB SPI flash. Ponto menor: `df -k /overlay | awk 'NR==2{print $4}'` (`L1511-L1514`) falha se o nome do dispositivo de bloco (`/dev/ubi0_2` ou `/dev/mmcblk0p2` longo) causar quebra de linha no BusyBox `df` sem `-P`, e `avail_kb`/`total_kb` não têm verificação de dígitos antes de `-gt 0` e aritmética `$((...))`.
  - *Segurança / estado:* Somente leitura; nenhum risco de segurança.
- **Confronto com upstream:** Em POSIX `df -Pk` garante saída em uma única linha; alternativa ainda mais portável no BusyBox mínimo é `df -k /overlay | awk 'END{print $(NF-2)}'` (funciona com ou sem quebra de linha).
- **Sugestão:**
  - *Problema:* Quebra de linha em `df -k` com nomes de device longos desloca `$2`/`$4`.
  - *Antes (`L1511-L1516`):*
    ```sh
    avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $4}')"
    total_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2{print $2}')"
    ```
  - *Depois:*
    ```sh
    avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print v}')"
    total_kb="$(df -k /overlay 2>/dev/null | awk 'NR>1{v=$(NF-4)} END{print v}')"
    [ -n "$avail_kb" ] || avail_kb="$(df -k / 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print v}')"
    [ -n "$total_kb" ] || total_kb="$(df -k / 2>/dev/null | awk 'NR>1{v=$(NF-4)} END{print v}')"
    case "$avail_kb" in ''|*[!0-9]*) return 1 ;; esac
    case "$total_kb" in ''|*[!0-9]*) return 1 ;; esac
    ```
  - *Impacto:* Imune a quebra de linha em volumes MMC/UBI e a erros sintáticos de aritmética.

---

### `speedtest_storage_json()` (`root/usr/lib/ark/modules/devices.sh:L1526-L1541`) — Nota: A

- **O que faz e papel arquitetural:** Emite o sub-objeto JSON `"storage":{...}` reportando espaço livre em `/tmp` e `/overlay`, limiar mínimo de RAM e recomendação (`auto` vs `fast_manual`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_SPEEDTEST_RAM_MIN_KB` (default `25600`). Saída: fragmento JSON sem `{}` externo e sem `\n`; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/ezsetup.sh:1230,1235,1243` (ao montar o JSON de `features` para `speedtest`). Compatíveis.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Mesmo detalhe de `df -k` sem `END{...}` (`L1528-L1530`); falta validação numérica de `$tmp_avail`, `$tmp_total`, `$overlay_avail`, `$min_kb` antes de `[ "$tmp_avail" -lt "$min_kb" ]` e interpolação sem aspas em `%s` no JSON (`L1539-L1540`). `L1538` executa `$weak && recommended=fast_manual` (executa o comando `true`/`false` armazenado na variável — funcional em POSIX, porém menos claro que `[ "$weak" = "true" ]`).
  - *Segurança / estado:* Somente leitura; sem riscos críticos.
- **Confronto com upstream:** Mesma consideração de `df` em BusyBox/OpenWrt.
- **Sugestão:**
  - *Problema:* `df -k` com quebra de linha ou `ARK_SPEEDTEST_RAM_MIN_KB` inválido quebra JSON ou `[ -lt ]`.
  - *Antes (`L1528-L1539`):*
    ```sh
    tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR==2{print $4}')"
    ...
    $weak && recommended=fast_manual
    ```
  - *Depois:*
    ```sh
    tmp_avail="$(df -k /tmp 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print v}')"
    tmp_total="$(df -k /tmp 2>/dev/null | awk 'NR>1{v=$(NF-4)} END{print v}')"
    overlay_avail="$(df -k /overlay 2>/dev/null | awk 'NR>1{v=$(NF-2)} END{print v}')"
    for _k in tmp_avail tmp_total overlay_avail min_kb; do
        eval "case \"\$$_k\" in ''|*[!0-9]*) $_k=0 ;; esac"
    done
    [ "$weak" = "true" ] && recommended=fast_manual
    ```
  - *Impacto:* Garante JSON sempre numérico válido e elimina invocação dinâmica via `$weak`.

---

### `prepare_speedtest()` (`root/usr/lib/ark/modules/devices.sh:L1543-L1594`) — Nota: D

- **O que faz e papel arquitetural:** Garante disponibilidade de um motor de speedtest: instala `speedtest-go` em flash (se `can_install_speedtest_flash` aprovar), ou baixa e extrai `speedtest-go` em `/tmp/ark-speedtest/speedtest-go` (RAM) via `apk`, ou aprova o uso do fallback nativo Fast.com/Cloudflare.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_SPEEDTEST_RAM_MIN_KB` (default `25600`) e `ARK_LIB_DIR`; faz `source` condicional de `ezsetup.sh` (`L1551`, para `ark_package_manager`). Chamada durante preparo de feature sob `ark_mutation.lock`. Saída: erro em stderr (exit `3` se RAM insuficiente; `0` se pronto/fallback disponível; `1` se sem rede/clientes).
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/ezsetup.sh:1823,2505,2660`. Compatíveis.
- **Auditoria de engenharia:**
  - *Segurança (P0 — MITM -> Execução Remota de Código como `root`):* Em `L1567-L1584`:
    1. `L1569` aceita repositórios `http://` (cleartext!) na saída de `apk policy speedtest-go` (`awk '/^[[:space:]]+https?:\/\//...'`).
    2. `L1571` baixa `"$repo/speedtest-go-$version.apk"` via **`ark_wget_tls`** (`common.sh:3742-3748`), que faz downgrade silencioso para **`wget --no-check-certificate`** sempre que o relógio estiver < 2024 ou CA ausente — **ignorando `ark_http_download_strict`** que já existe em `common.sh:3767` justamente para proibir downgrade TLS no download de executáveis!
    3. `L1580` executa **`apk --allow-untrusted extract --destination "$stage/root" "$package_file"`**, **desabilitando explicitamente a verificação criptográfica de assinatura** do `apk-tools`!
    4. `L1582` copia o executável extraído sem nenhuma verificação de assinatura nem SHA-256 para `/tmp/ark-speedtest/speedtest-go` (`chmod 755`), que é executado como **`root`** em `handle_devices() speedtest-start` (`L1772-L1773`)!
    - Notavelmente, o próprio fallback em `L1573/L1576` já usa `apk fetch --output "$stage" speedtest-go`, que baixa do repositório oficial verificando a integridade contra o índice assinado `packages.adb` — não existe razão legítima para baixar com `wget` sem TLS estrito e extrair com `--allow-untrusted`!
  - *POSIX/BusyBox ash, concorrência e bugs:*
    1. `L1564`: `ark_run_limited 90 apk update || true` **não redireciona stdout/stderr** (diferente de `L1554`), poluindo o stdout de chamadores em `ezsetup.sh` que podem estar montando resposta JSON!
    2. `L1565-L1566`: usa diretório fixo `/tmp/ark-speedtest-download`, sujeito a race TOCTOU com `speedtest_schedule_weak_cleanup()` (`L654`).
    3. `L1557`: `opkg update && opkg install speedtest-go` não usa `ark_run_limited` (pode travar sem timeout).
    4. `L1578`: `set -- "$stage"/*.apk` sobrescreve os parâmetros posicionais da função (OK pois não usa `$1..` depois, mas má prática se o contrato crescer).
    5. Em OpenWrt <= 24.10 com `opkg` e flash restrita (`can_install_speedtest_flash` falha), não há suporte RAM-only via `opkg download` + `tar`, caindo sempre no fallback HTTP.
- **Confronto com upstream:**
  - **`apk-tools` v3 (`apk-extract(8)`, `apk-fetch(8)`, `apk-policy(8)`):** Verificado em `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-extract.8.scd`, `apk-fetch.8.scd` e `apk-policy.8.scd` (`master`): `apk fetch --output <DIR> <pkg>` e `apk extract --destination <PATH> <file>` existem no `apk-tools` v3, e sem `--allow-untrusted` o `apk` exige assinatura válida pelas chaves de `/etc/apk/keys` (conformidade com AL-ARK-015).
- **Sugestão:**
  - *Problema:* Downgrade TLS + HTTP cleartext + `apk --allow-untrusted extract` permitem RCE como `root`; `apk update` em `L1564` vaza stdout; diretório `stage` fixo em `/tmp`.
  - *Antes (`L1561-L1586`):*
    ```sh
    if command -v apk >/dev/null 2>&1; then
        ark_run_limited 90 apk update || true
        stage=/tmp/ark-speedtest-download
        rm -rf "$stage" && mkdir -p "$stage/root" /tmp/ark-speedtest
        if command -v wget >/dev/null 2>&1; then
            ...
            ark_wget_tls -T 45 -O "$stage/speedtest-go-$version.apk" "$repo/speedtest-go-$version.apk" >/dev/null 2>&1 || rm -rf "$stage"
            ...
        fi
        set -- "$stage"/*.apk; package_file="$1"
        if [ -f "$package_file" ]; then
            apk --allow-untrusted extract --destination "$stage/root" "$package_file" >/dev/null 2>&1 || true
    ```
  - *Depois:*
    ```sh
    if command -v apk >/dev/null 2>&1; then
        ark_run_limited 90 apk update >/dev/null 2>&1 || true
        stage="/tmp/ark-speedtest-download.$$"
        rm -rf "$stage" && mkdir -p "$stage/root" /tmp/ark-speedtest
        # Usar apk fetch (verifica índice assinado) e apk extract SEM --allow-untrusted:
        if ark_run_limited 120 apk fetch --output "$stage" speedtest-go >/dev/null 2>&1; then
            package_file=""
            for _p in "$stage"/speedtest-go*.apk; do
                [ -f "$_p" ] && { package_file="$_p"; break; }
            done
            if [ -n "$package_file" ] && apk extract --destination "$stage/root" "$package_file" >/dev/null 2>&1; then
                if [ -x "$stage/root/usr/bin/speedtest-go" ]; then
                    cp "$stage/root/usr/bin/speedtest-go" "/tmp/ark-speedtest/speedtest-go.$$.tmp" && \
                    chmod 755 "/tmp/ark-speedtest/speedtest-go.$$.tmp" && \
                    mv -f "/tmp/ark-speedtest/speedtest-go.$$.tmp" /tmp/ark-speedtest/speedtest-go
                fi
            fi
        fi
        rm -rf "$stage"
    fi
    ```
  - *Impacto:* Elimina totalmente o vetor MITM -> RCE como `root`, evita poluição de stdout e corrige corrida no diretório de staging.

---

### `satellite_sync_master_leases_if_needed()` (`root/usr/lib/ark/modules/devices.sh:L1596-L1634`) — Nota: D

- **O que faz e papel arquitetural:** Em roteadores operando em modo satélite, AP, HUB ou com DHCP LAN desativado (`dhcp.lan.ignore=1`), baixa `/tmp/dhcp.leases` do roteador mestre via HTTP a cada >= 15 segundos para exibir nomes/IPs no dashboard do satélite.
- **Contrato / forma correta de chamar:** Sem argumentos; lê UCI `equipe_dashboard.general.role`, `equipe_dashboard.main.network_mode`, `dhcp.lan.ignore`, `network.lan.gateway`, rota default IPv4 e grava em `/tmp/dhcp.leases`. Não respeita `ARK_ROOT`. Saída: silenciosa; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1638` (`get_device_fingerprints_raw()`).
  - `root/usr/lib/ark/modules/devices.sh:1728` (`handle_devices()` braços `device-sync-master-leases|satellite-sync-leases|wifi-mesh-satellite-sync-leases`).
- **Auditoria de engenharia:**
  - *Segurança (P0 — Envenenamento HTTP não autenticado e não validado de `/tmp/dhcp.leases` com impacto em cascata até RCE):*
    1. `L1622-L1626` baixa `http://${gw}/cgi-bin/ark-mesh-export?action=leases` em **HTTP puro sem autenticação** (conforme verificado em `root/www/cgi-bin/ark-mesh-export:174-178`, `?action=leases` é servido **antes** de `has_valid_pair_token` em `L180`!).
    2. `$gw` (`L1606-L1608`) não é validado com `valid_ipv4` antes de entrar na URL.
    3. `L1628-L1630` verifica **apenas `[ -s "$tmp_file" ]`** e faz `mv -f "$tmp_file" /tmp/dhcp.leases` sem validar absolutamente nada do conteúdo! Consequências reais:
       - Se o gateway não for um ARK Router mestre (ex.: AP ligado a ONT ISP ou router de terceiros quando `dhcp.lan.ignore=1`), uma resposta HTML de erro ou redirecionamento cativo pode substituir `/tmp/dhcp.leases` por HTML!
       - Um atacante na LAN/Wi-Fi (ARP spoof / MITM do gateway HTTP) injeta linhas arbitrárias em `/tmp/dhcp.leases`, encadeando diretamente com: (i) **path traversal como `root`** em `get_device_fingerprints_raw()` (`L1645-L1647`), (ii) **RCE como `root`** em `_ark_apply_device_limits_fw3()` (`L887, L931`) e injeção `nft` em `apply_device_bandwidth_limits()` (`L1096`), e (iii) **injeção JSON** em `device_get_stations_raw()` (`L317, L439, L469`)!
  - *Concorrência / relógio / falsos disparos:*
    1. `L1616-L1617`: `diff=$((now - mtime)); if [ "$diff" -lt 15 ]` **não verifica `[ "$now" -ge "$mtime" ]`** (ao contrário de `L109` e `L1688`). Se o relógio recuar antes do NTP e `/tmp/dhcp.leases` tiver `mtime` no futuro, `diff` fica negativo (`< 15`) e o sincronismo trava indefinidamente!
    2. `L1602`: disparar sync só porque `dhcp.lan.ignore=1` (mesmo com `role=main` usando servidor DHCP externo como Pi-hole) tenta consultar `ark-mesh-export` no gateway indevidamente.
    3. Ignora `ARK_ROOT` (sobrescreve `/tmp/dhcp.leases` real do host em testes).
- **Confronto com upstream:** `root/www/cgi-bin/ark-mesh-export:174-178` confirma ausência de validação de `X-Ark-Mesh-Token` para `action=leases` (enquanto `wifi.sh:2048-2060` já envia `X-Ark-Mesh-Token` para o mesmo endpoint!). Formato canônico de linha do `dnsmasq` `dhcp-leasefile` (`imp/dnsmasq` `src/lease.c:304-328`): `<epoch> <mac> <ipv4> <hostname|*> <client-id|*>`.
- **Sugestão:**
  - *Problema:* HTTP sem token nem validação de formato permite corrupção e envenenamento em cascata de `/tmp/dhcp.leases`; bug de relógio negativo; ignora `ARK_ROOT`.
  - *Antes (`L1606-L1633`):*
    ```sh
    local gw="$(uci -q get network.lan.gateway || true)"
    ...
    local diff=$((now - mtime))
    if [ "$diff" -lt 15 ] && [ -s /tmp/dhcp.leases ]; then return 0; fi
    ...
    uclient-fetch -q -T 2 -O "$tmp_file" "http://${gw}/cgi-bin/ark-mesh-export?action=leases" 2>/dev/null || rm -f "$tmp_file"
    if [ -s "$tmp_file" ]; then
        mv -f "$tmp_file" /tmp/dhcp.leases
    ```
  - *Depois:*
    ```sh
    [ -z "${ARK_ROOT:-}" ] || return 0
    local gw valid_tmp cluster_tok
    gw="$(uci -q get network.lan.gateway || true)"
    [ -n "$gw" ] || gw="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via") print $(i+1)}' | head -n 1)"
    valid_ipv4 "$gw" || return 0
    if [ "$now" -ge "$mtime" ] && [ $((now - mtime)) -lt 15 ] && [ -s /tmp/dhcp.leases ]; then
        return 0
    fi
    cluster_tok="$(uci -q get equipe_dashboard.mesh.cluster_token 2>/dev/null || true)"
    # Enviar X-Ark-Mesh-Token (e exigir validação no ark-mesh-export) e filtrar APENAS linhas válidas de dhcp.leases:
    valid_tmp="/tmp/dhcp.leases.valid.$$"
    awk '
        NF >= 4 && $1 ~ /^[0-9]+$/ && $2 ~ /^([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}$/ &&
        $3 ~ /^([0-9]{1,3}\.){3}[0-9]{1,3}$/ && $4 ~ /^(\*|[A-Za-z0-9_.-]{1,63})$/ {
            clid = (NF >= 5 && $5 ~ /^(\*|[0-9a-fA-F:]+)$/) ? $5 : "*";
            print $1, tolower($2), $3, $4, clid
        }
    ' "$tmp_file" > "$valid_tmp" 2>/dev/null
    rm -f "$tmp_file"
    if [ -s "$valid_tmp" ]; then
        chmod 644 "$valid_tmp"
        mv -f "$valid_tmp" /tmp/dhcp.leases
    else
        rm -f "$valid_tmp"
    fi
    ```
  - *Impacto:* Bloqueia completamente injeção/HTML em `/tmp/dhcp.leases`, elimina o elo inicial da cadeia de RCE/path traversal em satélites e corrige travamento em salto de relógio.

---

### `get_device_fingerprints_raw()` (`root/usr/lib/ark/modules/devices.sh:L1636-L1677`) — Nota: C

- **O que faz e papel arquitetural:** Sincroniza leases (se satélite), completa `/tmp/ark_fp/<mac>` a partir de `/tmp/dhcp.leases` para clientes ainda sem fingerprint do hook DHCP, e serializa `/tmp/ark_fp/*` em JSON indexado por MAC.
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`json_escape`) e `satellite_sync_master_leases_if_needed()`. Ignora `ARK_ROOT` (ao contrário do seu wrapper `get_device_fingerprints()`). Saída: JSON `{ "<mac>": {ip,hostname,vendor_class,opt55,ts} }`; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1694` (`get_device_fingerprints()`).
  - `tests/test_multicore_optimization.py:167`. Compatíveis.
- **Auditoria de engenharia:**
  - *Segurança (P0 — Path Traversal como `root` + injeção/corrupção de JSON):*
    1. `L1643-L1648`: lê `l_mac` de `/tmp/dhcp.leases` **sem validar `valid_mac_anycase "$l_mac"`** e escreve diretamente em `> "$fp_dir/$l_mac"`! Com `/tmp/dhcp.leases` envenenado (ex.: via `satellite_sync_master_leases_if_needed`), um `l_mac` contendo `../../...` cria arquivos arbitrários no filesystem como **`root`**.
    2. `L1668-L1674`: `$fmac` não passa por `json_escape` (nem validação de MAC) e `${fts:-0}` é interpolado sem aspas em `"ts":%s` sem validar dígitos — qualquer `ts=` não-numérico ou linha `duid` corrompe o JSON inteiro.
  - *Concorrência / RAM / higiene:*
    1. `L1653`: `for f in "$fp_dir"/*` lê **também arquivos transitórios `*.tmp.<pid>`** criados por `dhcp_fingerprint.sh:28` (`${fp_dir}/${clean_mac}.tmp.$$`) se houver execução simultânea ou crash anterior, emitindo chaves JSON falsas com sufixo `.tmp.<pid>`.
    2. `L1647`: escreve `$fp_file` in-place (não atômico).
    3. `L1640, L1642`: hardcoded `/tmp/ark_fp` e `/tmp/dhcp.leases` sem `ARK_ROOT`. `L1643` declara `l_clid` não usado (SC2034).
    4. Sem expiração/poda de arquivos em `/tmp/ark_fp` quando o hook DHCP não está ativo: redes com MAC randomizado (iOS/Android) acumulam arquivos indefinidamente em `tmpfs` até o reboot.
- **Confronto com upstream:** `dhcp_fingerprint.sh:28` cria `${fp_dir}/${clean_mac}.tmp.$$` dentro do próprio `/tmp/ark_fp`, colidindo diretamente com o glob `"$fp_dir"/*` de `L1653`.
- **Sugestão:**
  - *Problema:* Path traversal via `$l_mac`, JSON sem escape/validação em `$fmac`/`$fts`, glob lendo `.tmp.*` e falta de `ARK_ROOT`.
  - *Antes (`L1640-L1675`):*
    ```sh
    local fp_dir="/tmp/ark_fp"
    ...
    while read -r l_ts l_mac l_ip l_name l_clid; do
        [ -n "$l_mac" ] || continue
        local fp_file="$fp_dir/$l_mac"
        if [ ! -f "$fp_file" ] && [ -n "$l_name" ] && [ "$l_name" != "*" ]; then
            printf 'mac=%s\nip=%s\nhostname=%s\nts=%s\n' "$l_mac" "$l_ip" "$l_name" "${l_ts:-0}" > "$fp_file" 2>/dev/null || true
        fi
    done < /tmp/dhcp.leases
    ...
    for f in "$fp_dir"/*; do
        [ -f "$f" ] || continue
        ...
        printf '"%s":{"ip":"%s","hostname":"%s","vendor_class":"%s","opt55":"%s","ts":%s}' "$fmac" ... "${fts:-0}"
    ```
  - *Depois:*
    ```sh
    local fp_dir="${ARK_ROOT:-}/tmp/ark_fp" leases_f="${ARK_ROOT:-}/tmp/dhcp.leases"
    mkdir -p "$fp_dir" 2>/dev/null
    if [ -f "$leases_f" ]; then
        while read -r l_ts l_mac l_ip l_name _; do
            valid_mac_anycase "$l_mac" || continue
            valid_ipv4 "$l_ip" || continue
            case "$l_ts" in ''|*[!0-9]*) l_ts=0 ;; esac
            local fp_file="$fp_dir/$l_mac" tmp_fp="$fp_dir/.tmp.${l_mac}.$$"
            if [ ! -f "$fp_file" ] && [ -n "$l_name" ] && [ "$l_name" != "*" ]; then
                printf 'mac=%s\nip=%s\nhostname=%s\nts=%s\n' "$l_mac" "$l_ip" "$l_name" "$l_ts" > "$tmp_fp" 2>/dev/null && mv -f "$tmp_fp" "$fp_file" 2>/dev/null || rm -f "$tmp_fp"
            fi
        done < "$leases_f"
    fi
    for f in "$fp_dir"/*; do
        [ -f "$f" ] || continue
        case "$f" in *.tmp.*) continue ;; esac
        ...
        case "$fts" in ''|*[!0-9]*) fts=0 ;; esac
        printf '"%s":{"ip":"%s","hostname":"%s","vendor_class":"%s","opt55":"%s","ts":%s}' \
            "$(json_escape "$fmac")" "$(json_escape "$fip")" "$(json_escape "$fhost")" "$(json_escape "$fvc")" "$(json_escape "$fopt55")" "$fts"
    ```
  - *Impacto:* Bloqueia path traversal como `root`, garante JSON sempre válido, ignora arquivos `.tmp.*` e isola sandboxes `ARK_ROOT`.

---

### `get_device_fingerprints()` (`root/usr/lib/ark/modules/devices.sh:L1679-L1702`) — Nota: A

- **O que faz e papel arquitetural:** Wrapper com cache de 120 segundos para `get_device_fingerprints_raw()`, alinhado ao fast-path de 120 s em `equipe-dashboard-control:195`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` e chama `get_device_fingerprints_raw()`. Ação read-only (sem lock via `*-fingerprints` em `common.sh:3465`). Saída: JSON de fingerprints em stdout; exit code `0` ou `1`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1725` (`handle_devices()` `device-fingerprints`).
  - `src/modules/lifecycle.js:290` (`fs.exec('/usr/sbin/equipe-dashboard-control', ['device-fingerprints'])`).
  - `root/etc/init.d/ark-hardware-tune:465` (pré-aquecimento no boot).
  - `tests/test_multicore_optimization.py:167`. Compatíveis.
- **Auditoria de engenharia:**
  - *Pontos positivos:* Escrita atômica via `.$$.tmp` + `mv`, validação numérica de `$cache_time` e proteção contra recuo de relógio (`$now -ge $cache_time`).
  - *Pontos a melhorar:* (1) `ark_invalidate_caches()` em `common.sh:3551-3562` **não remove `ark-fp-cache.json`/`ark-fp-cache.ts`**, mantendo fingerprints defasados por até 120 s após `flush-stale-leases`, `device-sync-master-leases` ou `device-save`. (2) Não faz `mkdir -p "${ARK_ROOT:-}/tmp"` antes de gravar `$fp_cache.$$.tmp`, e `L1700` não remove `$fp_ts.$$.tmp` se `mv` falhar.
- **Confronto com upstream:** `rename(2)` atômico em `tmpfs` está correto.
- **Sugestão:**
  - *Problema:* Falta `mkdir -p`, limpeza de `$fp_ts.$$.tmp` em erro e invalidação de `ark-fp-cache` em `ark_invalidate_caches()`.
  - *Antes (`L1694-L1701`):*
    ```sh
    if ! get_device_fingerprints_raw > "$fp_cache.$$.tmp"; then
        rm -f "$fp_cache.$$.tmp"
        return 1
    fi
    mv "$fp_cache.$$.tmp" "$fp_cache" || return 1
    printf '%s\n' "$now" > "$fp_ts.$$.tmp"
    mv "$fp_ts.$$.tmp" "$fp_ts"
    ```
  - *Depois:*
    ```sh
    mkdir -p "${ARK_ROOT:-}/tmp" 2>/dev/null || true
    if ! get_device_fingerprints_raw > "$fp_cache.$$.tmp"; then
        rm -f "$fp_cache.$$.tmp"
        return 1
    fi
    mv -f "$fp_cache.$$.tmp" "$fp_cache" || { rm -f "$fp_cache.$$.tmp"; return 1; }
    if printf '%s\n' "$now" > "$fp_ts.$$.tmp"; then
        mv -f "$fp_ts.$$.tmp" "$fp_ts" || rm -f "$fp_ts.$$.tmp"
    fi
    ```
    (E incluir `${pfx}/tmp/ark-fp-cache.ts` / `.json` em `ark_invalidate_caches()`.)
  - *Impacto:* Impede falhas em sandboxes sem `/tmp`, evita arquivos temporários órfãos e mantém o cache coerente após mutações.

---

### `setup_dhcp_fingerprint_hook()` (`root/usr/lib/ark/modules/devices.sh:L1704-L1720`) — Nota: D

- **O que faz e papel arquitetural:** Instala o script `/usr/lib/ark/dhcp_fingerprint.sh` em `dhcp.@dnsmasq[0].dhcpscript` e reinicia o `dnsmasq` para capturar passivamente opções DHCP (Option 60 Vendor Class, Option 55 Requested Options, Client ID).
- **Contrato / forma correta de chamar:** Sem argumentos; depende de `/usr/lib/ark/dhcp_fingerprint.sh`, UCI `dhcp` e `/etc/init.d/dnsmasq`. Ignora `ARK_ROOT`. Deve rodar sob `ark_mutation.lock`. Saída: `{"ok":true,"updated":true|false}`; exit code `0` ou `1`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1732` (`handle_devices()` braços `device-fingerprint-setup|device-fingerprints-setup|setup-fingerprint-hook|setup-dhcp-fingerprint`), via `equipe-dashboard-control:298-300`.
  - Nota: não há nenhum chamador em `src/` ou `uci-defaults/` (ação acessível apenas por CLI).
- **Auditoria de engenharia:**
  - *Defeito crítico 1 (P0 — Aborta o pipeline `hotplug.dhcp`/`hotplug.neigh`/`hotplug.tftp` do OpenWrt):* Conforme o script upstream do OpenWrt `/usr/lib/dnsmasq/dhcp-script.sh:3`, o `USER_DHCPSCRIPT` configurado via `dhcp.@dnsmasq[0].dhcpscript` é **carregado com `.` (*source*)**, não executado em subshell! Como `root/usr/lib/ark/dhcp_fingerprint.sh` executa `exit 0` nas linhas `13, 22, 25, 26, 48`, ele **termina `/usr/lib/dnsmasq/dhcp-script.sh` imediatamente na linha 3**, impedindo que as linhas `5-62` (`ubus call hotplug.dhcp`, `hotplug.neigh` e `hotplug.tftp`) sejam executadas para **qualquer** evento DHCP, ARP ou TFTP no roteador!
  - *Defeito crítico 2 (P0 — Quebra silenciosa sob `procd_add_jail` / `ujail` do `dnsmasq.init`):* No OpenWrt 23.05/24.10/25.x com `ujail`, `dnsmasq.init:1277-1282` confina `dnsmasq` numa jail montando `$user_dhcpscript` somente leitura e montando RW **apenas** `/var/run/dnsmasq/` e `$leasefile`. `/tmp/ark_fp`, `/tmp/ark-fp-cache.ts` e `/tmp/ark-stations-cache.ts` **não estão montados RW dentro da jail** — e `setup_dhcp_fingerprint_hook()` não configura `addnmount` nem usa `/etc/hotplug.d/dhcp/` (que roda fora da jail via `procd`/`ubus` já recebendo `DNSMASQ_VENDOR_CLASS`, `DNSMASQ_REQUESTED_OPTIONS`, `DNSMASQ_CLIENT_ID`, `MACADDR`, `IPADDR`, `HOSTNAME`, `ACTION`)!
  - *Preservação de estado (P1):* `L1710-L1712` sobrescreve qualquer `dhcp.@dnsmasq[0].dhcpscript` previamente configurado pelo usuário/pacote sem salvar `saved_dhcpscript` e sem caminho de reversão. Ignora `ARK_ROOT`.
- **Confronto com upstream:**
  - **OpenWrt 24.10 `dhcp-script.sh:1-62`** (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dhcp-script.sh`, branch `openwrt-24.10`):
    - Linha 3: `[ -f "$USER_DHCPSCRIPT" ] && . "$USER_DHCPSCRIPT" "$@"` (executa por `source`!).
    - Linhas 13-62: exporta todas as `DNSMASQ_*` + `MACADDR`/`IPADDR`/`HOSTNAME`/`ACTION` para `ubus call hotplug.dhcp call ...`.
  - **OpenWrt 24.10 `dnsmasq.init:1097-1101,1178-1179,1269,1277-1282`** (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`, branch `openwrt-24.10`):
    - `procd_add_jail dnsmasq ubus log` + `procd_add_jail_mount ... $user_dhcpscript` (RO) + `procd_add_jail_mount_rw /var/run/dnsmasq/ $leasefile`.
  - **`dnsmasq(8)` oficial** (`https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html`, `--dhcp-script`): `DNSMASQ_VENDOR_CLASS` e `DNSMASQ_REQUESTED_OPTIONS` são preenchidas para eventos `add` e `old` (quando o cliente renova/retoma lease).
- **Sugestão:**
  - *Problema:* `dhcpscript` com `exit 0` mata o `dhcp-script.sh` do OpenWrt (quebrando todo `hotplug.d/dhcp`), falha sob `ujail` por falta de mount RW em `/tmp/ark_fp`, e sobrescreve `dhcpscript` sem `saved_*`.
  - *Antes (`L1704-L1720`):*
    ```sh
    setup_dhcp_fingerprint_hook() {
        local hook_script="/usr/lib/ark/dhcp_fingerprint.sh"
        [ -f "$hook_script" ] || return 1
        ...
        uci -q set "dhcp.@dnsmasq[0].dhcpscript=$hook_script"
        uci commit dhcp
        /etc/init.d/dnsmasq restart >/dev/null 2>&1 || /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
    ```
  - *Depois:*
    ```sh
    # Migrar para o mecanismo nativo do OpenWrt (/etc/hotplug.d/dhcp/99-ark-fingerprint),
    # que roda fora da ujail com todas as DNSMASQ_* via ubus hotplug.dhcp, sem tocar em
    # dhcp.@dnsmasq[0].dhcpscript nem quebrar outros handlers:
    setup_dhcp_fingerprint_hook() {
        local hotplug_dst="${ARK_ROOT:-}/etc/hotplug.d/dhcp/99-ark-fingerprint"
        local hook_script="${ARK_ROOT:-}/usr/lib/ark/dhcp_fingerprint.sh"
        [ -f "$hook_script" ] || return 1
        mkdir -p "${ARK_ROOT:-}/etc/hotplug.d/dhcp" "${ARK_ROOT:-}/tmp/ark_fp" 2>/dev/null || true
        cat <<'EOF' > "$hotplug_dst"
    #!/bin/sh
    case "$ACTION" in
        add)    _a="add" ;;
        update) _a="old" ;;
        remove) _a="del" ;;
        *)      exit 0 ;;
    esac
    /usr/lib/ark/dhcp_fingerprint.sh "$_a" "$MACADDR" "$IPADDR" "$HOSTNAME"
    EOF
        chmod 755 "$hotplug_dst" "$hook_script"
        # Em OpenWrt 19.07 sem hotplug.dhcp, salvar saved_dhcpscript e trocar exit por return no dhcp_fingerprint.sh
        printf '{"ok":true,"updated":true}\n'
    }
    ```
  - *Impacto:* Restaura integridade do `hotplug.d/dhcp` do OpenWrt, funciona nativamente sob `ujail` em 23.05/24.10/25.x, dispensa restart destrutivo do `dnsmasq` e preserva qualquer `dhcpscript` do usuário.

---

### `handle_devices()` (`root/usr/lib/ark/modules/devices.sh:L1722-L2319`) — Nota: D

- **O que faz e papel arquitetural:** Dispatcher central (`case "$1"`) de 598 linhas que atende todas as 18 famílias de comandos CLI/RPC do domínio de dispositivos (fingerprints, sync de leases de satélite, speedtest, renomeação, reservas DHCP, consulta/gravação completa de dispositivo, limites de banda, reinício seguro em dois passos, purga de leases e listagem de estações).
- **Contrato / forma correta de chamar:** `$1` = ação; `$2..$19` = argumentos específicos de cada braço (ver lista completa dos 18 braços abaixo). Requer `common.sh`, `logging.sh`, `validation.sh`, `modules/{network,speedify,sqm,system}.sh` (e carrega sob demanda `modules/ezsetup.sh` e `hw-tune.sh`). Ações de leitura (`device-fingerprints`, `speedtest-status`, `speedtest-result`, `device-status`, `device-limits-list`, `device-stations`, `wifi-stations`) rodam sem lock (`common.sh:3465`); ações de mutação rodam sob `ark_mutation.lock` adquirido por `equipe-dashboard-control:271-278`. Saída: JSON ou texto plano em stdout; exit code `0`, `2` (entrada inválida) ou `3` (pré-condição não atendida).
- **Chamadores reais e ordem (conferidos via `rg` em `root/` e `src/`):**
  - `root/usr/sbin/equipe-dashboard-control:298-300` -> `handle_devices "$@"` para o padrão `device-*|satellite-*|wifi-stations|wifi-mesh-satellite-sync-leases|setup-fingerprint-hook|setup-dhcp-fingerprint|rename|flush-stale-leases|speedtest-*|reboot-*`.
  - Chamadores UI (`src/modules/*.js`) e conferência de argumentos:
    1. `src/modules/lifecycle.js:290`: `['device-fingerprints']` — compatível.
    2. `src/modules/lifecycle.js:291`: `['device-stations']` — compatível.
    3. `src/modules/speedtest.js:391`: `['speedtest-start', wan]` — compatível.
    4. `src/modules/speedtest.js:425`: `['speedtest-status', wan]` — compatível.
    5. `src/modules/speedtest.js:434`: `['speedtest-result', wan]` — compatível.
    6. `src/modules/speedtest.js:445`: `['speedtest-apply', wan, String(kbps)]` — compatível.
    7. `src/modules/devices.js:966`: `['device-reserve-secondary', d.mac, targetIp, targetName]` — **DIVERGÊNCIA DE CONTRATO:** `src/modules/devices.js:964` envia fallback fixo `'192.168.1.2'` quando `d.ip` é `'—'`; esse valor passa em `valid_ipv4` (`L1866`), impedindo o fallback dinâmico `${subnet}.2` (`L1867-L1869`) e falhando em `same_managed_subnet` (`L1871`) sempre que a LAN não for `192.168.1.0/24` (como o padrão `192.168.73.1` do ARK Router!).
    8. `src/modules/devices.js:991`: `['device-reserve-quick', d.mac, targetIp, rawName]` — compatível.
    9. `src/modules/devices.js:1083`: `['flush-stale-leases']` — compatível.
    10. `src/modules/devices.js:1113`: `['device-status', device.mac]` — compatível.
    11. `src/modules/devices.js:2007`: `['device-save', device.mac, name, finalMode, finalIp, prioEnabled, dscpVal, finalWanRoute, limEnabled, limDown, limUp, parentalMode, parBlockVal, safeSearchVal, servList, limLanBypass, ipProtocolVal, customDnsVal, dmzVal]` (19 argumentos) — ordem e tipos conferidos 1:1 com `L2019`.
    12. `src/modules/system.js:1020`: `['reboot-prepare']` — compatível.
    13. `src/modules/system.js:1026`: `['reboot-confirm', token]` — compatível.
    14. Ações sem chamador em `src/` (apenas CLI/diagnóstico): `device-sync-master-leases|satellite-sync-leases|wifi-mesh-satellite-sync-leases`, `device-fingerprint-setup|...`, `rename`, `device-limits-list`, `device-limits-apply`, `device-reserve-iot`, `wifi-stations`.
- **Auditoria de engenharia (cobertura exaustiva dos 18 braços `case "$1"`):**
  - *Cross-cutting POSIX/arquitetura:* `handle_devices()` não declara nenhuma variável `local` (vaza ~30 variáveis globais como `mac`, `name`, `ip`, `host`, `suffix`, `status`, `result`, `log`, `token`, `provided`) e chama `exit 2`/`exit 3` diretamente em vez de `return` (encerrando o shell pai se invocada em biblioteca/teste sem subshell).
  - **Braço 1 — `device-fingerprints)` (`L1724-L1726`):** Delega para `get_device_fingerprints`. Sem defeitos adicionais além dos listados na ficha de `get_device_fingerprints()`.
  - **Braço 2 — `device-sync-master-leases|satellite-sync-leases|wifi-mesh-satellite-sync-leases)` (`L1727-L1730`):** Chama `satellite_sync_master_leases_if_needed` e imprime `{"ok":true,"count":%s}` com `wc -l < /tmp/dhcp.leases`. Não invalida `ark-fp-cache` e ignora `ARK_ROOT`; herda vulnerabilidade P0 de `satellite_sync_master_leases_if_needed()`.
  - **Braço 3 — `device-fingerprint-setup|device-fingerprints-setup|setup-fingerprint-hook|setup-dhcp-fingerprint)` (`L1731-L1733`):** Delega para `setup_dhcp_fingerprint_hook`. Herda vulnerabilidades P0 da ficha de `setup_dhcp_fingerprint_hook()`.
  - **Braço 4 — `speedtest-start)` (`L1734-L1821`):**
    - *P0 (Falso positivo com Internet 100% offline — `L1782-L1804`):* Se `speedtest-go` falhar E `speedtest_download_fallback_mbps` retornar `0` E `speedtest_upload_fallback_mbps` retornar `0`, `L1795` calcula `u = 0 * 0.35 = 0; if (u<5) u=5` **fabricando `5.00 Mbps`**, `L1801` **fabrica `latency = 15.00 ms`** e `L1802` **força `ok=2`**, tornando `L1804` (`if [ "$ok" -lt 2 ]`) código morto! Com o roteador sem acesso à Internet, o speedtest conclui com `done`, sugere configurar SQM em 4250/4500/4750 kbps e grava lixo na flash (`/etc/ark-router/speedtest-history/wan.jsonl`).
    - *P0 (Status travado em `running` + corrida `restore_sqm` — `L1740, L1753-L1767`):* Sem PID nem verificação de processo vivo em `$status`; se o subshell morrer por `SIGTERM`/`SIGKILL`/OOM, `$status` fica eternamente em `running|...`, bloqueando futuros `speedtest-start` até o reboot.
    - *P1/P2:* Subshell `(...) >"$log" 2>&1 &` sem `</dev/null` herda `ARK_MUTATION_LOCK_HELD=1`; `L1814` grava `$result` sem atomicidade (`.tmp.$$` + `mv`); `L1771` nunca remove `/tmp/ark-speedtest-$2-run{1,2,3}.json`; `L1818` usa `echo done` sem aspas (SC1010); `L1774` checa `$?` indiretamente (SC2181); `L1806, L1808` usam `set -- $uploads` e `set -- $metrics` sem `set -f` (SC2086).
  - **Braço 5 — `speedtest-status)` (`L1822-L1825`):** Valida `wan|wan2` e lê `/tmp/ark-speedtest-$2.status` (fallback `idle`). Limpo, mas não detecta processo morto travado em `running`.
  - **Braço 6 — `speedtest-result)` (`L1826-L1833`):** Valida `wan|wan2`, emite `/tmp/ark-speedtest-$2.json` ou fallback `{"wan":"%s","history":...}`. Limpo (exceto side-effect de `mkdir -p` herdado de `speedtest_history_json`).
  - **Braço 7 — `speedtest-apply)` (`L1834-L1844`):** Valida `wan|wan2` e taxa `100..1000000` kbps, seta `sqm.$sqm_section.upload` e `enabled=1`, reinicia SQM, chama `sync_sqm_flow_offload` e `ark_promote_cake_mq`.
    - *P1 (Viola AL-ARK-021 + seção UCI não garantida):* Não grava `equipe_dashboard.sqm.user_disabled=0` **antes** de subir o SQM (divergindo de `sqm.sh:2033` e do guardrail AL-ARK-021); não verifica se `sqm.$sqm_section` existe como seção `queue` (em `/etc/config/sqm` padrão do OpenWrt a seção pode ser `eth1`, fazendo `uci -q set` falhar silenciosamente e retornar `ok`); não respeita `ARK_ROOT`.
  - **Braço 8 — `rename)` (`L1845-L1860`):**
    - *P0 (Perda destrutiva de dados — `L1851-L1852`):* `if [ -z "$name" ]; then uci -q delete "equipe_devices.$section"; fi` apaga **toda a seção** do dispositivo no `equipe_devices`, destruindo limites de banda, controle parental, rota WAN, DNS customizado, protocolo IP e `saved_v4_ip` (em vez de apagar apenas `.name` como faz `device-save:2084`)! Além disso, `$name` não remove `\r`/`\n`/caracteres de controle.
  - **Braço 9 — `device-reserve-secondary)` (`L1861-L1897`):**
    - *P0 (Injeção/corrupção JSON — `L1896`):* `printf '{"ok":true,"mac":"%s","ip":"%s","name":"%s"}\n' "$mac" "$ip" "$name"` sem `json_escape "$name"` e sem limite de tamanho/filtro de controle.
    - *P0 (Regex BRE quebrada — `L1874`):* `sed 's/[^a-zA-Z0-9_-]/-/g; s/\-{2,\}/-/g; s/^-//; s/-$//'` (barra invertida antes de `-` em vez de antes de `{`!) não colapsa hífens consecutivos (comprovado empiricamente: `"My  --  Device!!Name"` -> `"My------Device--Name"`), e não tem fallback `[ -n "$dns_host_name" ] || dns_host_name="ark-sec-$suffix"` caso `$name` contenha apenas caracteres removidos!
    - *P1:* `L1875-L1881` apaga qualquer seção `dhcp.$h` com mesmo MAC/IP sem verificar `=host` (perde tags/opções existentes); `L1895` agenda reload do `dnsmasq` em background fora do lock e sem guarda `ARK_ROOT`; divergência de fallback `'192.168.1.2'` com `src/modules/devices.js:964`.
  - **Braço 10 — `device-reserve-quick|device-reserve-iot)` (`L1898-L1929`):**
    - *P0 (Injeção/corrupção JSON — `L1928`):* Mesmo `printf` sem `json_escape "$name"` e sem validação de tamanho/controle.
    - *P0 (Regex BRE quebrada — `L1907`):* Mesmo `s/\-{2,\}/-/g` invertido (aqui há fallback `ark-$suffix` na `L1908`, mas hífens múltiplos permanecem).
    - *P1:* Mesma limpeza bruta de `dhcp.$h` (`L1909-L1915`) e reload background de `dnsmasq` sem `ARK_ROOT` (`L1927`).
  - **Braço 11 — `device-status)` (`L1930-L2010`):**
    - *P2:* `limit_down` e `limit_up` (`L1960-L1961`) vão para `printf '%d'` (`L2007-L2008`) sem validação numérica; `$(ark_operation_profile)` na `L2008` não usa `json_escape`; `L1994` checa `[ -x /usr/bin/AdGuardHome ]` sem `ARK_ROOT` (inconsistente com `L1253`). Pontos positivos: escapa `ip`, `dscp`, `wan_route`, `parental_mode`, `blocked_services`, `ip_protocol`, `cur_ipv6_mode` e `saved_custom_dns` com `json_escape`.
  - **Braço 12 — `device-limits-list)` (`L2011-L2013`):** Delega para `device_limits_json`.
  - **Braço 13 — `device-limits-apply)` (`L2014-L2017`):**
    - *P1 (Falso positivo `ok`):* Executa `apply_device_bandwidth_limits` e na linha seguinte imprime `echo ok` **ignorando o exit code**! Se `nft -c -f` falhar (exit `1`), retorna `ok` com exit `0`.
  - **Braço 14 — `device-save)` (`L2018-L2289`):**
    - *P0 (Queda persistente de DNS/DHCP em `ipv6_only` — `L2119-L2123, L2275-L2279`):* `L2121` executa `/etc/init.d/dnsmasq stop` para remover o lease IPv4 com `sed -i "/$mac_lc/d" /tmp/dhcp.leases`, mas só reinicia `dnsmasq` **155 linhas depois** (`L2276`). Se ocorrer qualquer `exit` intermediário (ex.: `dmz_set` chama `exit 2` em `system.sh:197,198,201`) ou sinal `TERM`/`INT`, **`dnsmasq` permanece parado**, derrubando DNS e DHCP de toda a rede! Adicionalmente, `L2122` ignora `dhcp.@dnsmasq[0].leasefile`.
    - *P0 (RFC 8925 Option 108 inválida em `dnsmasq <= 2.86` — `L2109`):* Grava `dhcp.ark_v6only.dhcp_option='108,1800'` sem sufixo `i` (ver confronto upstream abaixo: produz Length=2 bytes em OpenWrt 19.07/21.02/22.03, rejeitado pelos clientes).
    - *P0 (Regex `grep` falha em seções anônimas `@host[0]` — `L2070-L2072`):* `grep -q "^dhcp\.$host\.ip="` trata `[0]` de `@host[0]` como classe de caracteres regex (comprovado empiricamente: exit `1`!). Toda edição de reserva estática criada pelo LuCI nativo falha falsamente com `"Esse IP ja esta reservado para outro dispositivo"`.
    - *P0 (Validação incompleta de `$ip`, `$wan_route`, `$name`, `$blocked_services` — `L2019-L2024, L2068, L2235, L2257`):* `$ip` não é validado quando `mode=automatic` e segue direto para `device_apply_parental` (YAML) e `dmz_set`; `case "$wan_route" in ...|wan[0-9]*)` aceita caracteres arbitrários após o dígito (ex.: `wan1;...`) gravando em `mwan3.$mwan3_rule.use_policy`; `$name` e `$blocked_services` aceitam `\n`/`\r`.
    - *P0 (Regex BRE quebrada `s/\-{2,\}/-/g` em 4 pontos — `L2111, L2139, L2153, L2167`):* Mesma inversão de barra invertida (embora `sanitize_dhcp_hostnames` em `L2256` corrija depois com `s/-\{2,\}/-/g`, causando commit extra de `dhcp` à toa!).
    - *P1 (Tempestade de reloads + `ARK_ROOT` ignorado):* Numa única execução de `device-save`, podem ocorrer até **4 reloads de firewall** (`L2255` -> `L1208`/`1236`, `L2257` -> `L1476`/`1499`, `L2265` -> `dmz_set`, `L2280`) e **2 reloads de dnsmasq** (`dmz_set` + `L2278`), além de `L2278`, `L2280` e `L2286` não verificarem `[ -z "${ARK_ROOT:-}" ]` e `L2286` reiniciar `mwan3` em background fora do `ark_mutation.lock`. Também `L2026-L2027` não impõem teto a `limit_down`/`limit_up`, e `L2265` (`dmz_set`) sobrescreve `dhcp.$host` sem preservar `dhcp.$host.tag`.
  - **Braço 15 — `reboot-prepare)` (`L2290-L2298`):**
    - *P1:* `umask 077` (`L2295`) altera permanentemente a umask do processo sem restaurar; `> /tmp/ark-router-reboot-token` (`L2296`) em `/tmp` sem `rm -f` prévio / check anti-symlink (`[ ! -L ... ]`) nem escrita atômica; ignora `ARK_ROOT`. Geração de entropia via `/dev/urandom` -> `uuid` -> fallback `cksum` é adequada (evita `$RANDOM` não-POSIX).
  - **Braço 16 — `reboot-confirm)` (`L2299-L2311`):**
    - *P1:* `read created expected` (`L2303`) sem `-r` (SC2162), sem validar `$created` numérico antes de `$((created + 2))` (`L2304`), sem checar ownership/symlink de `/tmp/ark-router-reboot-token`, e ignora `ARK_ROOT`. Positivos: token single-use removido antes do reboot, janela temporal `[+2s, +60s]` e proteção `ark_safe_storage_reboot`.
  - **Braço 17 — `flush-stale-leases)` (`L2312-L2314`):** Delega diretamente para `flush_stale_leases` (coberto integralmente na ficha 1, herdando `L5A-P0-301` e `L5A-P1-303`).
  - **Braço 18 — `device-stations|wifi-stations)` (`L2315-L2317`):** Delega diretamente para `device_get_stations` (coberto integralmente na ficha 2, herdando `L5A-P1-310`).
- **Confronto com upstream:**
  - **RFC 8925 §3.1 (`https://www.rfc-editor.org/rfc/rfc8925.txt:244-271`):** Option 108 (`IPv6-Only Preferred`) exige `Length = 4` (inteiro 32-bit unsigned big-endian `V6ONLY_WAIT`); *"The client MUST ignore the IPv6-Only Preferred option if the length field value is not 4."*
  - **`dnsmasq` (`v2.86` vs `v2.87`/`v2.90`):** Em `https://raw.githubusercontent.com/imp/dnsmasq/v2.87/src/dhcp-common.c:688`, `{ "ipv6-only", 108, 4 | OT_DEC }` foi adicionado apenas na **v2.87**. OpenWrt 19.07 (`dnsmasq 2.80`), 21.02 (`2.85`) e 22.03 (`2.86`, verificado nos `Makefile` de `openwrt/openwrt`) **não** possuem a opção 108 em `opt_tab`: conforme `https://raw.githubusercontent.com/imp/dnsmasq/v2.86/src/option.c:1375-1389`, `108,1800` resulta em `new->len = 2` (2 bytes: `0x07 0x08`), **violando RFC 8925 §3.1**. Com o sufixo `'i'` (`'108,1800i'`), tanto `v2.86/src/option.c:1384-1385` quanto `v2.90/src/option.c:1591-1595` forçam `new->len = 4` em todas as versões!
  - **`showwin/speedtest-go` (`https://raw.githubusercontent.com/showwin/speedtest-go/master/speedtest.go:28,35-41` e `speedtest/server.go:49-55`):** Confirma que `--json --multi --thread 8 --source <ip> --no-download` são flags válidas e que `servers[0].dl_speed`/`ul_speed` são `ByteRate` (bytes/s) e `latency` é `time.Duration` (nanossegundos), portanto as conversões `d*8/1000000` (Mbps) e `l/1000000` (ms) em `L1807` estão **matematicamente corretas**!
  - **OpenWrt `firewall4` / `firewall3` (`target=DSCP`):** A ramificação `if is_fw4; then dest=wan; else delete dest` em `L2184-L2188` está correta para paridade `fw4`/`fw3`.
- **Sugestão:**
  - *Problema:* Múltiplos P0 críticos (`speedtest-start` fabricando 5 Mbps offline, `dnsmasq` deixado parado em erro no `ipv6_only`, Option 108 de 2 bytes em `dnsmasq <= 2.86`, `rename ""` destruindo seção inteira, `grep` falhando em `@host[0]`, `sed` invertido, JSON sem `json_escape`, `$ip`/`$wan_route` sem validação estrita) e P1 de reloads/lock/AL-ARK-021.
  - *Antes (excertos críticos `L1794-L1804`, `L1851-L1852`, `L1896`, `L2070-L2072`, `L2109-L2123`):*
    ```sh
    # speedtest-start L1794-1804:
    if ! awk -v v="$up_mbps" 'BEGIN{exit !((v + 0) > 0)}'; then
        up_mbps="$(awk -v d="$fallback_mbps" 'BEGIN{u=d*0.35; if(u<5)u=5; if(u>100)u=100; printf "%.2f", u}')"
    fi
    ...
    ok=2
    # rename L1851-1852:
    if [ -z "$name" ]; then uci -q delete "equipe_devices.$section"; ...
    # device-reserve-secondary L1896:
    printf '{"ok":true,"mac":"%s","ip":"%s","name":"%s"}\n' "$mac" "$ip" "$name"
    # device-save L2070-2072:
    [ -z "$duplicate" ] || printf '%s\n' "$duplicate" | grep -q "^dhcp\.$host\.ip=" || { ...; exit 2; }
    # device-save L2109-2123:
    uci -q add_list dhcp.ark_v6only.dhcp_option='108,1800'
    ...
    /etc/init.d/dnsmasq stop >/dev/null 2>&1 || true
    sed -i "/$mac_lc/d" /tmp/dhcp.leases 2>/dev/null || true
    ```
  - *Depois:*
    ```sh
    # 1. speedtest-start: falhar honestamente se download E upload falharem (Zero Falso Positivo):
    dl_ok=0; ul_ok=0
    awk -v v="$fallback_mbps" 'BEGIN{exit !((v + 0) > 0)}' && dl_ok=1
    awk -v v="$up_mbps" 'BEGIN{exit !((v + 0) > 0)}' && ul_ok=1
    if [ "$dl_ok" = "0" ] && [ "$ul_ok" = "0" ]; then
        ok=0
    else
        [ "$ul_ok" = "1" ] || up_mbps="$(awk -v d="$fallback_mbps" 'BEGIN{u=d*0.35; if(u<5)u=5; if(u>100)u=100; printf "%.2f", u}')"
        ...
        ok=2
    fi
    # 2. rename: apagar SOMENTE a opção .name:
    if [ -z "$name" ]; then uci -q delete "equipe_devices.$section.name" 2>/dev/null || true; ...
    # 3. device-reserve-secondary / quick: escapar $name e corrigir sed BRE:
    dns_host_name="$(printf '%s' "$name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
    printf '{"ok":true,"mac":"%s","ip":"%s","name":"%s"}\n' "$mac" "$ip" "$(json_escape "$name")"
    # 4. device-save: checagem literal de $host (funciona com @host[0]!), validação estrita de $ip/$wan_route/$name,
    #    Option 108 universal ('108,1800i') e parada/início atômico do dnsmasq APENAS no final (L2275):
    case "$duplicate" in
        ""|"dhcp.${host}.ip="*) ;;
        *) echo 'Esse IP ja esta reservado para outro dispositivo' >&2; return 2 ;;
    esac
    [ -z "$ip" ] || valid_ipv4 "$ip" || ip=""
    printf '%s' "$wan_route" | grep -Eq '^(default|wan([1-9][0-9]?)?)$' || wan_route='default'
    name="$(printf '%s' "$name" | tr -d '\r\n\000-\037')"
    uci -q add_list dhcp.ark_v6only.dhcp_option='108,1800i'
    # Executar stop -> purge leasefile -> start juntos imediatamente no fim de device-save (com trap de recuperação)
    # 5. speedtest-apply: gravar equipe_dashboard.sqm.user_disabled=0 antes de /etc/init.d/sqm restart (AL-ARK-021)
    # 6. device-limits-apply: `apply_device_bandwidth_limits && echo ok`
    ```
  - *Impacto:* Elimina falsos positivos de speedtest, impede queda permanente de DNS/DHCP, habilita RFC 8925 em OpenWrt 19.07–22.03, corrige edição de reservas `@host[0]`, evita perda de configuração no `rename` e reduz drasticamente reloads duplicados de firewall/dnsmasq.

---

### `restore_sqm()` (`root/usr/lib/ark/modules/devices.sh:L1753-L1761`) — Nota: C

- **O que faz e papel arquitetural:** Função aninhada declarada dentro do subshell em background de `handle_devices()` (`speedtest-start`), registrada em `trap restore_sqm EXIT INT TERM` (`L1762`) para reativar o SQM após pausá-lo durante a medição de velocidade.
- **Contrato / forma correta de chamar:** Sem argumentos; fecha sobre variáveis do subshell pai (`saved_sqm_en`, `sqm_section`, `status`). Executa **fora** do `ark_mutation.lock` (pois o processo pai `equipe-dashboard-control` já liberou o lock ao colocar o subshell em background). Saída: redirecionada para `$log`; exit code `0`.
- **Chamadores reais e ordem:**
  - `root/usr/lib/ark/modules/devices.sh:1762` (`trap restore_sqm EXIT INT TERM`).
  - `root/usr/lib/ark/modules/devices.sh:1804` (caminho de erro `ok < 2`).
  - `root/usr/lib/ark/modules/devices.sh:1817` (caminho de sucesso antes de `echo done >"$status"`).
- **Auditoria de engenharia:**
  - *Concorrência e estado (P0):*
    1. `L1756`: executa `uci -q revert "sqm.$sqm_section.enabled"`, mas `speedtest-start` **nunca** modificou essa chave no UCI (apenas chamou `/etc/init.d/sqm stop` em `L1765`). Esse `revert` é espúrio e potencialmente destrutivo caso haja alteração pendente em staging.
    2. `L1755-L1760`: religa `/etc/init.d/sqm start`, `sync_sqm_flow_offload` e `ark_promote_cake_mq` **sem adquirir `ark_mutation.lock`** (corrida direta com mutações concorrentes de SQM/firewall/devices) e **sem reler o valor atual** de `uci -q get "sqm.$sqm_section.enabled"` (se o usuário desativou o SQM pela UI durante o teste, `restore_sqm()` religa o SQM à força!).
    3. `L1754`: quando disparada via `trap` por `INT`/`TERM` (ou saída prematura), `restore_sqm()` restaura o SQM mas **não atualiza `$status`**, deixando `/tmp/ark-speedtest-$wan.status` permanentemente em `running|...` e travando qualquer novo `speedtest-start` (`L1740`) até o próximo reboot!
  - *POSIX/BusyBox ash:* Desarma o próprio trap (`trap - EXIT INT TERM`) para evitar recursão — ponto positivo.
- **Confronto com upstream:** `trap` em POSIX `sh`/BusyBox `ash` não recebe o sinal disparador diretamente no corpo; o padrão seguro é distinguir trap de erro/sinal (`on_abort` que marca `error` em `$status` e chama `restore_sqm`) do encerramento normal.
- **Sugestão:**
  - *Problema:* `uci revert` espúrio, ausência de `ark_mutation.lock` e de releitura do UCI atual, e `$status` travado em `running` se interrompido por `INT`/`TERM`.
  - *Antes (`L1753-L1762`):*
    ```sh
    restore_sqm() {
        trap - EXIT INT TERM
        if [ "$saved_sqm_en" = "1" ]; then
            uci -q revert "sqm.$sqm_section.enabled" 2>/dev/null || true
            /etc/init.d/sqm start >/dev/null 2>&1 || /etc/init.d/sqm restart >/dev/null 2>&1 || true
            command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
            command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
        fi
    }
    trap restore_sqm EXIT INT TERM
    ```
  - *Depois:*
    ```sh
    _st_finished=0
    restore_sqm() {
        trap - EXIT INT TERM
        if [ "$_st_finished" != "1" ]; then
            printf 'error\n' >"$status"
        fi
        if [ "$saved_sqm_en" = "1" ] && [ "$(uci -q get "sqm.$sqm_section.enabled" 2>/dev/null || echo 0)" = "1" ]; then
            if ark_acquire_mutation_lock "speedtest-restore-sqm" >/dev/null 2>&1; then
                _ark_has_mut_lock=1
                /etc/init.d/sqm start >/dev/null 2>&1 || /etc/init.d/sqm restart >/dev/null 2>&1 || true
                command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload
                command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq
                ark_release_mutation_lock
            fi
        fi
    }
    trap restore_sqm EXIT INT TERM
    ```
    (Marcando `_st_finished=1` imediatamente antes de gravar `done` em `$status`.)
  - *Impacto:* Impede travamento perpétuo do status `running`, respeita desativação concorrente de SQM pelo usuário e serializa a restauração sob `ark_mutation.lock`.

---

## Achados

| ID | Sev | `arquivo:linhas` | Resumo | Referência |
|---|:---:|---|---|---|
| `L5A-P0-301` | **P0** | `root/usr/lib/ark/modules/devices.sh:L25-L34,L54-L90` | `flush_stale_leases()`: `wifi_macs` com `\n` falha no `case *" $umac "*` para >= 2 clientes Wi-Fi (purgando clientes ativos em PSM); `killall -HUP dnsmasq` não relê `/tmp/dhcp.leases` (ressuscita leases na próxima `lease_update_file` e chama `rerun_scripts` nos antigos); trunca/falha com 0 sobreviventes e apaga linha `duid` DHCPv6 | `dnsmasq(8)` `NOTES`; `imp/dnsmasq` `src/dnsmasq.c:320,1581-1610`, `src/lease.c:166-200,278-338` |
| `L5A-P0-302` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1568-L1584` | `prepare_speedtest()`: MITM -> RCE como `root` ao baixar `speedtest-go-*.apk` aceitando `http://` e usando `ark_wget_tls` (downgrade `--no-check-certificate` em vez de `ark_http_download_strict`) + `apk --allow-untrusted extract` sem validar assinatura/SHA-256 | `common.sh:3742-3780`; `apk-tools` `doc/apk-extract.8.scd`, `doc/apk-fetch.8.scd` |
| `L5A-P0-303` | **P0** | `root/usr/lib/ark/modules/devices.sh:L880-L895,L931,L949,L969,L1078-L1165` | `_ark_apply_device_limits_fw3()` e `apply_device_bandwidth_limits()`: injeção shell no script `root` `/etc/ark/apply_limits.sh` (`fw3`) e injeção/quebra total do ruleset `nft` (`fw4`) por ausência de `valid_ipv4`/`valid_ipv6` em `dev_ip`/`dev_ip6_list` (e falta de validação de `dev_mac`/`down_mbps`/`up_mbps` no `fw4`, inclusive quebrando com `dhcp.*.ip=ignore`) | `nft(8)` man page; `openwrt/firewall4` `fw4.uc` |
| `L5A-P0-304` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1259-L1466` | `device_apply_parental()`: injeção YAML via `\n` em `p_name` e `p_ip` não validado; `chmod 644` (`L1393,L1462`) rebaixa permissão `600` de `adguardhome.yaml` expondo seção `users:`; substring match `ip in block` apaga outros clientes (`.10` apaga `.100..109`); `except Exception: pass` e falta de `  persistent:` marcam `agh_updated=1` falsamente anulando fallback de firewall | `adblock.sh:1134-1169`; `AdGuardHome` `internal/home/config.go:124-135`, `internal/configmgr/clients.go:47-96` |
| `L5A-P0-305` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1596-L1634,L1643-L1675` | `satellite_sync_master_leases_if_needed()` + `get_device_fingerprints_raw()`: download HTTP sem autenticação nem validação de formato sobrescreve `/tmp/dhcp.leases`, encadeando path traversal como `root` em `> "$fp_dir/$l_mac"` (sem `valid_mac_anycase`) e injeção/quebra JSON via `$fmac` sem `json_escape` e `$fts` não validado | `root/www/cgi-bin/ark-mesh-export:174-180`; `imp/dnsmasq` `src/lease.c:304-328` |
| `L5A-P0-306` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1704-L1720` | `setup_dhcp_fingerprint_hook()`: configura `dhcpscript=/usr/lib/ark/dhcp_fingerprint.sh` que executa `exit 0` sendo carregado por `.` (*source*) em `/usr/lib/dnsmasq/dhcp-script.sh:3`, abortando todo `ubus call hotplug.dhcp`/`neigh`/`tftp` do OpenWrt; além disso falha sob `procd_add_jail` (`ujail`) por falta de mount RW em `/tmp/ark_fp` e sobrescreve `dhcpscript` sem `saved_*` | `openwrt-24.10` `dnsmasq/files/dhcp-script.sh:3-62`, `dnsmasq.init:1097-1101,1269,1277-1282` |
| `L5A-P0-307` | **P0** | `root/usr/lib/ark/modules/devices.sh:L317,L439,L469,L1896,L1928` | `device_get_stations_raw()` e `handle_devices()` (`device-reserve-secondary`, `device-reserve-quick\|iot`): interpolação de `$if_ssid`, `$dev_name`, `$cur_tx_bitrate` e `$name` em JSON sem `json_escape`, quebrando `JSON.parse` (SSID com `"`/`\` ou nome da UI) e permitindo injeção de campos | `common.sh:51-60` (`json_escape`); IEEE 802.11 SSID 0–32 octetos |
| `L5A-P0-308` | **P0** | `root/usr/lib/ark/modules/devices.sh:L265-L267,L353,L387-L389` | `device_get_stations_raw()`: tabela IEEE 802.11be EHT-MCS invertida (`MCS 14/15` rotulados como `4096-QAM` e `MCS 12/13` como `1024-QAM`, quando no padrão/kernel MCS 12–13 são 4096-QAM e MCS 14–15 são BPSK-DCM); detecção MLO busca `MLD MAC:` mas `iw` upstream imprime `\tLink %u:` | Linux `net/wireless/util.c:1729-1748`; `iw` `station.c:674-700` |
| `L5A-P0-309` | **P0** | `root/usr/lib/ark/modules/devices.sh:L691,L724` | `speedtest_download_fallback_mbps()`: `(ark_curl_tls -fsS -m 15 ... -w '%{size_download}' ... \|\| printf '0')` concatena `'0'` ao número impresso pelo `curl` em timeout (exit 28), inflando a velocidade de download em **10×** em links `< 107 Mbps` (Fast.com) ou `< 53 Mbps` (Cloudflare) | `curl(1)` `-w`/`-m` (verificado empiricamente: exit 28 após stdout) |
| `L5A-P0-310` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1782-L1804` | `handle_devices()` (`speedtest-start`): com Internet completamente offline (download e upload fallback = `0`), aplica piso `if (u<5) u=5`, força `latency=15000000` e `ok=2`, tornando `L1804` código morto, reportando `done` com 5 Mbps / 15 ms fabricados e gravando lixo na flash | Violação direta da regra Zero Falso Positivo |
| `L5A-P0-311` | **P0** | `root/usr/lib/ark/modules/devices.sh:L2119-L2123,L2275-L2279` | `handle_devices()` (`device-save` modo `ipv6_only`): para `dnsmasq` em `L2121` e só religa 155 linhas depois em `L2276`; qualquer `exit` intermediário (ex.: `dmz_set` saindo com 2) ou sinal deixa DNS e DHCP da rede fora do ar permanentemente | `system.sh:197-201`; `openwrt-24.10` `dnsmasq.init` |
| `L5A-P0-312` | **P0** | `root/usr/lib/ark/modules/devices.sh:L2109` | `handle_devices()` (`device-save` modo `ipv6_only`): `dhcp_option='108,1800'` sem sufixo `i` gera Option 108 de 2 bytes em `dnsmasq <= 2.86` (OpenWrt 19.07, 21.02, 22.03), violando o MUST Length=4 da RFC 8925 §3.1 e fazendo clientes descartarem a opção | RFC 8925 §3.1; `imp/dnsmasq` `v2.86/src/option.c:1375-1389`, `v2.87/src/dhcp-common.c:688` |
| `L5A-P0-313` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1851-L1852` | `handle_devices()` (`rename`): apagar o nome (`$3=""`) executa `uci delete equipe_devices.$section`, destruindo TODAS as configurações do aparelho (limites, parental, rota WAN, DNS, protocolo IP) em vez de deletar apenas `.name` | Comparado com `devices.sh:2084` |
| `L5A-P0-314` | **P0** | `root/usr/lib/ark/modules/devices.sh:L2070-L2072` | `handle_devices()` (`device-save`): `grep -q "^dhcp\.$host\.ip="` interpreta `[0]` de seções anônimas `@host[0]` (padrão do LuCI) como classe regex, bloqueando falsamente a edição de toda reserva anônima com erro de IP duplicado | Verificado empiricamente (`rc=1`) |
| `L5A-P0-315` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1874,L1907,L2111,L2139,L2153,L2167` | `handle_devices()`: regex BRE invertida `s/\-{2,\}/-/g` em 6 ocorrências (barra antes de `-` em vez de `{`) falha ao colapsar hífens duplicados em hostnames DHCP; além disso `L1874` não tem fallback para nome vazio | Comparado com `common.sh:2809` (`s/-\{2,\}/-/g`), verificado empiricamente |
| `L5A-P0-316` | **P0** | `root/usr/lib/ark/modules/devices.sh:L2019-L2024,L2068,L2235,L2257` | `handle_devices()` (`device-save`): `$ip` não validado em `mode=automatic` flui para `device_apply_parental`/`dmz_set`; `case "$wan_route" in ...\|wan[0-9]*)` aceita sufixo arbitrário gravado em `mwan3.*.use_policy`; `$name` e `$blocked_services` aceitam `\r`/`\n` | `devices.sh:2019-2024,2209,2257` |
| `L5A-P0-317` | **P0** | `root/usr/lib/ark/modules/devices.sh:L1740,L1753-L1767` | `restore_sqm()` e `speedtest-start`: trap `INT`/`TERM` não marca `error` em `$status`, travando futuros speedtests em `running` até o reboot; `uci revert` espúrio; religa SQM em background fora do `ark_mutation.lock` e sem checar se o usuário desativou SQM durante o teste | `equipe-dashboard-control:271-278,345`; `common.sh:3513-3549` |
| `L5A-P1-301` | **P1** | `root/usr/lib/ark/modules/devices.sh:L834,L999-L1047,L1187-L1234` | Preservação de estado e `fw3`/`fw4`: `saved_flow_offloading_hw` salva `0` em vez de `__unset__`; `sqm.sh:1452` procura `dl_kbps\|ul_kbps` (em vez de `limit_enabled='1'`) e reativa offload quebrando limites; `L1193` usa `reload='1'` (`UNSUPPORTED` no `fw4`); `L1187` quebra atomicidade do `nft -f`; `L834` testa `xt_hashlimit` apenas em userspace (`-h`) sem verificar módulo kernel | `openwrt/firewall4` `fw4.uc:3509,978`; `sqm.sh:1452`; Linux `nf_flow_table_ip.c:819,904` |
| `L5A-P1-302` | **P1** | `root/usr/lib/ark/modules/devices.sh:L125-L587` | `device_get_stations_raw()`: duplicação verbatim de 88 linhas (`L238-L325` = `L360-L447`), tempestade de ~6 forks por estação no polling de 10 s, `for line in $dump_output` sem `set -f` + `unset IFS` global, `*signal:*` sobrescrito por `avg ack signal`, `/proc/net/arp` sem `ARK_ROOT` nos Blocos B/C, e ausência de consulta a `/tmp/hosts/odhcpd` | `iw` `station.c:380-426`; `openwrt-24.10` `odhcpd.defaults` |
| `L5A-P1-303` | **P1** | `root/usr/lib/ark/modules/devices.sh:L18-L91` | `flush_stale_leases()`: `ping -c 1 -W 1` serial bloqueia `ark_mutation.lock` (teto 12 s) e timeout de RPC por 30–60 s em redes com dezenas de leases offline; falta `valid_ipv4` e `--` antes de `$ip`; ignora `dhcp.@dnsmasq[0].leasefile`, `ARK_ROOT` e `/tmp/hosts/odhcpd` | `common.sh:3465,3517`; `openwrt-24.10` `dnsmasq.init:1067`, `odhcpd.defaults` |
| `L5A-P1-304` | **P1** | `root/usr/lib/ark/modules/devices.sh:L589-L642` | `speedtest_history_file()`/`append()`/`json()`: desgaste desnecessário em flash `/overlay` (2 escritas por teste + `mkdir -p` na flash em ação read-only `speedtest-result`), `.tmp` sem `$$`, falta de `ARK_ROOT`, campos numéricos não validados e JSONL corrompido propagado sem filtro | `openwrt.org/docs/techref/flash.layout`; `common.sh:3465` |
| `L5A-P1-305` | **P1** | `root/usr/lib/ark/modules/devices.sh:L644-L657,L1557-L1586` | `speedtest_schedule_weak_cleanup()` e `prepare_speedtest()`: race TOCTOU em `/tmp/ark-speedtest` por timers não desduplicados em background, `apk update` em `L1564` poluindo stdout, `opkg` sem `ark_run_limited` nem modo RAM-only | `devices.sh:650-656,1564-1566` |
| `L5A-P1-306` | **P1** | `root/usr/lib/ark/modules/devices.sh:L752-L796` | `speedtest_upload_fallback_mbps()`: cria 4 MiB em `/tmp` sem verificar espaço livre; escrita parcial de `dd` satisfaz `[ -s "$up_file" ]` e superestima upload até 4× (usando `4.194304` fixo); vaza 4 MiB sem `trap`; sem bind multi-WAN em `uclient-fetch` | `openwrt/uclient` `uclient-fetch.c:662-676` |
| `L5A-P1-307` | **P1** | `root/usr/lib/ark/modules/devices.sh:L843-L853,L1021-L1027` | `_ark_fw3_lim_clean()` e limpeza inline em `_ark_apply_device_limits_fw3()`: `-D FORWARD -j ARK_DEV_LIMITS` único (em vez de `while`) falha ao limpar saltos duplicados e impede `-X ARK_DEV_LIMITS` em corridas/reloads duplos (`L1011`+`L1015`) | `iptables(8)` `-D`/`-X` |
| `L5A-P1-308` | **P1** | `root/usr/lib/ark/modules/devices.sh:L894,L935-L953,L1102-L1165` | Controle de banda `fw3`/`fw4`: download IPv6 via snapshot estático `ip -6 neigh` (burlado por RFC 4941 privacy e inclui `FAILED`/`INCOMPLETE`); quando `dev_ip` vazio, download IPv4 é omitido; `lan_bypass` IPv6 não cobre GUA LAN-LAN; policing por drop em vez de shaping `tc`/HTB (cabeçalho `L4` impreciso); `ARK_ROOT` vaza `ip neigh` do host na `L1099,L1102` | `nft(8)` `LIMIT STATEMENT`; `nft_limit.c:58-101` |
| `L5A-P1-309` | **P1** | `root/usr/lib/ark/modules/devices.sh:L1834-L1844,L2014-L2017,L2255-L2288` | `handle_devices()`: tempestade de até 4 reloads de firewall + 2 de dnsmasq em `device-save` (e reloads/background sem `ARK_ROOT` e fora do lock); `speedtest-apply` viola AL-ARK-021 (não grava `equipe_dashboard.sqm.user_disabled=0`) e não valida existência da seção `sqm.$sqm_section`; `device-limits-apply` ignora exit code (falso positivo `ok`); `exit` direto e vazamento de ~30 globais em função de biblioteca | Guardrail `AL-ARK-021`; `sqm.sh:2033`; `system.sh:209-243` |
| `L5A-P1-310` | **P1** | `root/usr/lib/ark/modules/devices.sh:L94-L99,L2290-L2311` | `device_get_stations()` e `reboot-prepare`/`reboot-confirm`: `/tmp/ark_mock_stations.json` lido em produção sem `ARK_ROOT`; `/tmp/ark-router-reboot-token` sem proteção contra symlink/ownership nem escrita atômica, `umask 077` vaza no processo e `$created` não validado como numérico | `devices.sh:94-99,2295-2308` |
| `L5A-P1-311` | **P1** | `root/usr/lib/ark/modules/devices.sh:L1866-L1871` (com `src/modules/devices.js:964`) | `device-reserve-secondary`: UI envia `'192.168.1.2'` quando `d.ip` é `'—'`, impedindo o fallback `${subnet}.2` do backend e causando erro `IP fora da sub-rede LAN gerenciada` em LANs fora de `192.168.1.0/24` (como `192.168.73.1`) | `src/modules/devices.js:964-966` |
| `L5A-P2-301` | **P2** | `root/usr/lib/ark/modules/devices.sh:L798-L818,L1960-L2008` | `device_limits_json()` e `device-status`: `down`/`up` passados a `printf '%d'` sem validação de dígitos, `dev_mac` sem `valid_mac`/`json_escape` (`L815`), `ARK_ROOT` inconsistente (`L800`, `L1994`) e `ark_operation_profile` sem `json_escape` (`L2008`) | `devices.sh:800-815,1960-2008` |
| `L5A-P2-302` | **P2** | `root/usr/lib/ark/modules/devices.sh:L1509-L1541` | `can_install_speedtest_flash()` e `speedtest_storage_json()`: `df -k` com `NR==2` vulnerável a quebra de linha em volumes com path longo (usar `NR>1{...} END{...}`), ausência de validação numérica antes de comparações/JSON e execução indireta `$weak` na `L1538` | `devices.sh:1511-1516,1528-1539` |
| `L5A-P2-303` | **P2** | `root/usr/lib/ark/modules/devices.sh:L1653,L1679-L1702` | `get_device_fingerprints_raw()`/`get_device_fingerprints()`: glob `/tmp/ark_fp/*` inclui arquivos transitórios `*.tmp.*` de `dhcp_fingerprint.sh:28`; ausência de poda/TTL em `/tmp/ark_fp` (crescimento em RAM com MAC randomizado); `ark-fp-cache` ausente de `ark_invalidate_caches()` (`common.sh:3551-3562`) | `dhcp_fingerprint.sh:28`; `common.sh:3551-3562` |
| `L5A-P2-304` | **P2** | `root/usr/lib/ark/modules/devices.sh:L4,L162,L348,L351,L503,L539,L612,L660,L1171-L1175,L1471,L1771,L1814,L1818,L2303` | Higiene POSIX/ShellCheck: `SC2010` (`ls \| grep`), código morto `is_fw3` (`L1171-L1175`), variáveis mortas (`cur_rx_bitrate`, `cur_exp_thr`, `v6_line`, `dn/c/a`, `dt`), variável global vazada `has_custom_dns` (`L1471`), `SC1010` (`echo done`), `SC2162` (`read` sem `-r`), `$result` sem escrita atômica (`L1814`), `run*.json` nunca removidos (`L1771`), comentário `L4` (`tc/HTB`) desatualizado | `shellcheck -s sh root/usr/lib/ark/modules/devices.sh` |

**Totais de achados:** **17 P0** | **11 P1** | **4 P2** (32 achados no total).

---

## Referências consultadas

1. **dnsmasq (manual oficial):** `https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html` — seções `NOTES` (`SIGHUP` não relê `dhcp-leasefile` e reexecuta `--dhcp-script`), `--dhcp-leasefile`, `--dhcp-script`, `--dhcp-option` e variáveis `DNSMASQ_VENDOR_CLASS` / `DNSMASQ_REQUESTED_OPTIONS`.
2. **dnsmasq (código-fonte upstream — `SIGHUP` e `dhcp-leasefile`):**
   - `https://raw.githubusercontent.com/imp/dnsmasq/master/src/dnsmasq.c` (branch `master`, linhas `309-321`, `1571-1615`: `lease_init` apenas no startup; `EVENT_RELOAD` chama `clear_cache_and_reload` e `rerun_scripts`).
   - `https://raw.githubusercontent.com/imp/dnsmasq/master/src/lease.c` (branch `master`, linhas `166-205`, `278-345`: `fopen(..., "a+")`, `rewind` + `ftruncate` + reescrita a partir da lista `leases` em RAM e linha `duid`).
   - `https://raw.githubusercontent.com/imp/dnsmasq/v2.90/src/util.c` (tag `v2.90`, linhas `204-231`: `legal_hostname()`).
3. **dnsmasq (código-fonte upstream — RFC 8925 Option 108):**
   - `https://raw.githubusercontent.com/imp/dnsmasq/v2.86/src/dhcp-common.c` e `https://raw.githubusercontent.com/imp/dnsmasq/v2.86/src/option.c` (tag `v2.86`, linhas `1375-1389`: ausência de Option 108 em `opt_tab`, gerando `new->len = 2` para `108,1800`, enquanto sufixo `'i'` força `new->len = 4`).
   - `https://raw.githubusercontent.com/imp/dnsmasq/v2.87/src/dhcp-common.c` (tag `v2.87`, linha `688`: introdução de `{ "ipv6-only", 108, 4 | OT_DEC }`).
   - `https://raw.githubusercontent.com/imp/dnsmasq/v2.90/src/option.c` (tag `v2.90`, linhas `1591-1596`: suporte contínuo ao sufixo `'i'` em `lenchar`).
4. **RFC 8925 (IPv6-Only Preferred Option for DHCPv4):** `https://www.rfc-editor.org/rfc/rfc8925.txt` — seção `3.1 Option Format` (linhas `244-271`: Code 108, Length MUST = 4, 32-bit unsigned integer `V6ONLY_WAIT`).
5. **OpenWrt `dnsmasq` (`init`, `dhcp-script.sh` e versões por release):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` (branch `openwrt-24.10`, linhas `1-65`, `347-486`, `1067-1118`, `1178-1290`, `1377-1380`: `dhcp_host_add`, `dhcp_tag_add`, `dhcpscript`, `--user=dnsmasq`, `procd_add_jail` e mounts RW).
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dhcp-script.sh` (branch `openwrt-24.10`, linhas `1-62`: `. "$USER_DHCPSCRIPT" "$@"` e despacho `ubus call hotplug.{dhcp,neigh,tftp}`).
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/services/dnsmasq/Makefile` (`2.80`), `openwrt-21.02` (`2.85`), `openwrt-22.03` (`2.86`), `openwrt-23.05` (`2.90`), `openwrt-24.10` (`2.93`).
6. **OpenWrt `odhcpd`:**
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md` (branch `master`).
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults` (branch `openwrt-24.10`: `dhcp.odhcpd.leasefile=/tmp/hosts/odhcpd`).
7. **OpenWrt `firewall4` e `firewall3`:**
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` (branch `master`, linhas `21-26`, `138-145`: flowtable `inet fw4 ft` no hook `ingress` priority 0).
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` (branch `master`, linhas `974-981`, `2514-2635`, `2834-3005`, `3499-3558`: `parse_include` com `reload` marcado `UNSUPPORTED`, `parse_redirect` com `src_mac` para DNAT, `parse_rule` com `set_dscp`).
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/init.d/firewall` (branch `master`, linhas `1-33`).
   - `https://raw.githubusercontent.com/openwrt/firewall3/master/redirects.c` (branch `master`, linhas `34-38`, `333-334`, `549-601`: suporte de `src_mac` em DNAT `fw3`).
8. **Linux Kernel (netfilter e cfg80211/802.11be):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/wireless/util.c` (branch `master`, linhas `1729-1776`, `1871-1882`: `_cfg80211_calculate_bitrate_eht_uhr` confirmando MCS 12/13 = 4096-QAM e MCS 14/15 = BPSK-DCM).
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/nf_flow_table_ip.c` (branch `master`, linhas `810-908`: retorno `NF_STOLEN` no hook `ingress`, bypassando `forward`).
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/nft_limit.c` (branch `master`, linhas `25-102`).
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/xt_limit.c` (branch `master`, linhas `48-127`: `XT_LIMIT_SCALE`).
   - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/netfilter/xt_hashlimit.c` (branch `master`, linhas `39-44`, `507-590`: modo `XT_HASHLIMIT_BYTES` e burst).
9. **Linux `iw` (nl80211 userspace):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/jberg/iw.git/plain/station.c` (branch `master`, linhas `228-287`, `378-442`, `673-701`: formato `EHT-MCS`, `signal:`/`avg ack signal:`, e saída MLO `\tLink %u:`).
   - `https://git.kernel.org/pub/scm/linux/kernel/git/jberg/iw.git/plain/bitrate.c` (branch `master`).
10. **Netfilter `nft(8)` e `iptables-extensions(8)`:**
    - `https://www.netfilter.org/projects/nftables/manpage.html` (`LIMIT STATEMENT`, `ETHERNET HEADER EXPRESSION`, `IPV4/IPV6/INET ADDRESS FAMILIES`).
    - `https://man7.org/linux/man-pages/man8/iptables-extensions.8.html` (seção `hashlimit`, `--hashlimit-above Xkb/s`, `--hashlimit-burst Ykb`).
11. **AdGuardHome (YAML schema):**
    - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/internal/home/config.go` (branch `master`, linhas `98-136`: ordem `clients` -> `log`).
    - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/internal/configmgr/clients.go` (branch `master`, linhas `1-96`: `ClientsConfig` e `Client` com `safe_search`).
12. **`apk-tools` v3 (Alpine / OpenWrt 25.x):**
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-extract.8.scd` (branch `master`: `apk extract --destination`).
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-fetch.8.scd` (branch `master`: `apk fetch --output`).
    - `https://gitlab.alpinelinux.org/alpine/apk-tools/-/raw/master/doc/apk-policy.8.scd` (branch `master`).
13. **`showwin/speedtest-go`:**
    - `https://raw.githubusercontent.com/showwin/speedtest-go/master/speedtest.go` (branch `master`, linhas `25-84`, `191-216`: `--json`, `--multi`, `--thread`, `--source`, `--no-download`).
    - `https://raw.githubusercontent.com/showwin/speedtest-go/master/speedtest/server.go` (branch `master`, linhas `47-56`: `dl_speed`/`ul_speed` `ByteRate`, `latency` `time.Duration`).
    - `https://raw.githubusercontent.com/showwin/speedtest-go/master/speedtest/request.go` (branch `master`, linhas `60-198`: `ByteRate`, retorno `-1` em erro).
14. **OpenWrt `uclient-fetch` e `busybox`:**
    - `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (branch `master`, linhas `662-676`, `738-810`: suporte a `--header` e `--post-file`, ausência de `--bind-address`).
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (branch `openwrt-24.10`, linhas `1040-2675`: defaults `AWK`, `PING`, `WGET`).
