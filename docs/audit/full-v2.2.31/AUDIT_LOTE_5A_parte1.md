# Auditoria Técnica — ARK Router v2.2.31 — LOTE 5A (Parte 1: AdBlock/DNS e VPN/WireGuard/AmneziaWG)

- **Escopo desta parte:**
  1. `root/usr/lib/ark/modules/adblock.sh` (1.633 linhas) — **Funções encontradas: 15 | Funções auditadas: 15/15**
  2. `root/usr/lib/ark/modules/vpn.sh` (1.650 linhas) — **Funções encontradas: 41 | Funções auditadas: 41/41** (38 de topo + 3 aninhadas em `wireguard_client_import`)
  3. `root/usr/sbin/ark-wireguard-wan-sync` (70 linhas) — **Funções encontradas: 0 | Blocos auditados: 3/3 (script completo + 3 blocos lógicos)**
  4. `root/etc/hotplug.d/iface/30-wireguard-wan` (12 linhas) — **Funções encontradas: 0 | Blocos auditados: 1/1 (script completo)**
  5. `root/lib/netifd/proto/amneziawg.sh` (241 linhas) — **Funções encontradas: 6 | Funções auditadas: 6/6**
- **Total da Parte 1:** **62 funções + 2 scripts sem funções (4 blocos lógicos) = 100% auditado.**
- **Versão verificada:** `VERSION` = `2.2.31`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"` (sem divergência).
- **Comando de contagem utilizado:**
  ```sh
  for f in root/usr/lib/ark/modules/adblock.sh root/usr/lib/ark/modules/vpn.sh root/usr/sbin/ark-wireguard-wan-sync root/etc/hotplug.d/iface/30-wireguard-wan root/lib/netifd/proto/amneziawg.sh; do
    echo "== $f ($(wc -l < "$f") linhas)"
    rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f"
  done
  ```
- **Nota sobre o índice consolidado:** As partes 2 (`ezsetup.sh`) e 3 (`devices.sh`) residem em `AUDIT_LOTE_5A_parte2.md` e `AUDIT_LOTE_5A_parte3.md`, consolidados no índice `AUDIT_LOTE_5A.md`.

---

## 1. `root/usr/lib/ark/modules/adblock.sh`

- **Funções encontradas: 15 | Funções auditadas: 15/15**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/adblock.sh`
- **Cabeçalho e carga (`L1-L12`, `L1631-L1633`):** Guarda de inclusão `_ARK_ADBLOCK_SH_LOADED`, carrega `common.sh`, `logging.sh`, `validation.sh` via `ARK_LIB_DIR`; auto-execução via `basename "$0" = "adblock.sh"`.

### `adblock_status_json()` (`root/usr/lib/ark/modules/adblock.sh:L13-L223`) — Nota: D
- **O que faz e papel arquitetural:** Coleta estado completo do bloqueador DNS (AdGuard Home local, pacote `adblock`, modo Cloud DNS, `https-dns-proxy` DoH, estatísticas HTTP `/control/stats`, listas customizadas, interceptação DNS e acesso ZeroTier) e emite um objeto JSON em uma linha para a UI e o agregador de features.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` (parcialmente, apenas em `L156`), UCI (`equipe_dashboard`, `equipe_perf`, `adblock`, `dhcp`, `network`, `firewall`), `/proc/meminfo`, `df -k /overlay`, `/etc/adguardhome/adguardhome.yaml` e HTTP `127.0.0.1:${web_port}/control/stats`. Requer `common.sh` (`installed`, `json_escape`, `ark_is_satellite_or_ap`, `ark_has_doh_proxy`). Ação somente leitura (`ark_is_readonly_action` casa `*-status` em `common.sh:L3465`, sem `ark_mutation.lock`). Saída: 1 linha JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1584`) via `equipe-dashboard-control:L320`; `feature_json()` (`ezsetup.sh:L1224`). Sem divergência de argumentos.
- **Auditoria de engenharia:**
  - **Segurança (P0 `L5A-P0-01`):** Em `L108-L121`, lê `equipe_perf.settings.adguard_pass` (salva em texto plano por `adblock_sso_login()` e legível por qualquer sessão LuCI pois `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42` libera `read.uci: equipe_perf`) e passa `"--password=$stored_pass"` na linha de comando de `uclient-fetch` (`L111`) e `wget` (`L117`). Em Linux, `/proc/<pid>/cmdline` fica exposto na árvore de processos (no `uclient-fetch`, `uclient-fetch.c:L732-L733` sobrescreve `optarg` com `memset(optarg, '*', strlen(optarg))` após `getopt_long()`, mantendo ainda uma janela de corrida pré-parse em `/proc/<pid>/cmdline`, enquanto no fallback `wget` em `L117` a exposição é integral durante toda a execução — somada à leitura irrestrita via ACL `rpcd` de `equipe_perf`).
  - **Contagem de regras inflada em 2× e dados fabricados (P1 `L5A-P1-01`):** `L74` executa `find /tmp/lib/adguardhome /var/lib/adguardhome -name "*.txt" | xargs wc -l | awk '/total$/ {print $1}'`. No OpenWrt, `/var` é symlink para `/tmp`, logo ambos os caminhos apontam para o mesmo diretório, duplicando o resultado; se existir exatamente 1 arquivo `.txt`, `wc -l` não imprime linha `total`, caindo no fallback fabricado `107575` (`L75`); em modo cloud, fabrica `rules_count=450000` (`L93`). Além disso, `find ... | xargs` sem `-print0`/`-0` falha em nomes com espaço (SC2038).
  - **Precedência quebrada de `||` e `&&` (P1 `L5A-P1-02`):** `L59-L61` escreve `if [ "...user_disabled" = "1" ] || [ "$local_installed" = "false" ] && [ "$cloud_active" = "false" ]; then`. Em POSIX sh, `||` e `&&` têm igual precedência e associam à esquerda: `(user_disabled=1 || local_installed=false) && cloud_active=false`. Quando `user_disabled=1` e `cloud_active=true`, o bloco nunca executa e `active` permanece `true`.
  - **JSON não escapado e inconsistência de caminho YAML (P1 `L5A-P1-03`):** `L72` lê `/etc/adguardhome/adguardhome.yaml` fixo (ignora `ARK_ROOT` usado em `L156` e ignora `/etc/adguardhome.yaml` padrão do OpenWrt 24.10); `L221-L222` interpola `"$cloud_provider"`, `"$web_url"`, `"$zt_web_url"`, `"$stat_avg_ms"` sem `json_escape` (e `adblock_cloud_provider` é gravado sem validação em `adblock_configure:L945`).
  - **POSIX / performance no fast-path:** Variáveis `agh_rules`, `agh_bl`, `agh_wl`, `dns_intercept`, `adblock_installable`, `adblock_reason` não são declaradas `local` (vazam para escopo global); `agh_auth_arg` (`L16`) é morta (SC2034); `L39` usa `pgrep -f 'AdGuardHome' || pgrep -f 'adguardhome'` (falso positivo se qualquer processo mencionar `adguardhome` na linha de comando); `L83` `awk -F: '/address: [0-9.]*:/'` falha para `[::]:3000`, `:3000` ou valores entre aspas; `L157-L187` inicia um interpretador `python3` inteiro a cada polling de status.
- **Confronto com upstream:**
  - `uclient-fetch` suporta `--user` e `--password` em `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`L660-L661`, `L726-L734`, `L919-L920`) e ofusca `optarg` via `memset(optarg, '*', strlen(optarg))` em `L732-L733` após `getopt_long()`, porém permanece a janela de corrida pré-parse em `/proc/<pid>/cmdline`, a exposição integral em `wget` (`L117`) e o vazamento permanente pela ACL `rpcd` de `equipe_perf`; passar credencial via stdin com `curl -K -` lendo arquivo `0600` fora do UCI elimina ambos os vetores.
  - Pacote oficial OpenWrt 24.10 `adguardhome` usa `CONFIG_FILE="/etc/adguardhome.yaml"` por padrão em `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init` (`L24`), migrado para `/etc/adguardhome/adguardhome.yaml` em OpenWrt 25.12 (`https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init`, `L36`).
  - Campos JSON `/control/stats` (`num_dns_queries`, `num_blocked_filtering`, `avg_processing_time`) conferem com `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/stats/http.go` (`L40-L46`).
- **Sugestão:**
  - Problema: exposição de senha na `cmdline`, contagem duplicada de regras, precedência quebrada de `user_disabled`, caminho YAML fixo e JSON sem escape.
  - Antes (`adblock.sh:L59-L76`, `L108-L121`, `L221-L222`):
    ```sh
    if [ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ] || [ "$local_installed" = "false" ] && [ "$cloud_active" = "false" ]; then
        [ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ] && active=false
    fi
    ...
    rules_count="$(find /tmp/lib/adguardhome /var/lib/adguardhome -name "*.txt" 2>/dev/null | xargs wc -l 2>/dev/null | awk '/total$/ {print $1}')"
    [ -n "$rules_count" ] && [ "$rules_count" -gt 0 ] 2>/dev/null || rules_count=107575
    ...
    stats_raw="$(uclient-fetch -q -O - --timeout=2 --user=admin "--password=$stored_pass" "http://127.0.0.1:${web_port}/control/stats" 2>/dev/null || true)"
    ```
  - Depois:
    ```sh
    if [ "$(uci -q get equipe_dashboard.adblock.user_disabled 2>/dev/null)" = "1" ]; then
        active=false
    fi
    ...
    # Resolve caminho real de trabalho (evita duplicação /var -> /tmp) e soma linhas sem depender de linha 'total'
    rules_count="$(find /var/lib/adguardhome/data/filters -type f -name "*.txt" -exec awk 'END{t+=NR} END{print t+0}' {} + 2>/dev/null || echo 0)"
    ...
    # Autenticar via arquivo de credencial 0600 fora do UCI/cmdline (ex.: curl -K - via stdin com /etc/ark-router/adguard.auth 0600)
    if [ -r /etc/ark-router/adguard.auth ] && command -v curl >/dev/null 2>&1; then
        stats_raw="$(printf 'user = "admin:%s"\n' "$(cat /etc/ark-router/adguard.auth)" | curl -sS --max-time 2 -K - "http://127.0.0.1:${web_port}/control/stats" 2>/dev/null || true)"
    fi
    ```
  - Impacto: elimina vazamento de credencial em `/proc/*/cmdline` e `rpcd`, corrige relatório de status `user_disabled`, remove inflação 2× e dados fabricados em `rules_count`, e evita corrupção de JSON.

### `adblock_apply_rules()` (`root/usr/lib/ark/modules/adblock.sh:L225-L407`) — Nota: D
- **O que faz e papel arquitetural:** Sanitiza listas customizadas de domínios bloqueados (`$1`) e liberados (`$2`), persiste em `equipe_perf`, atualiza `dhcp.@dnsmasq[0].address` / `.server`, sincroniza `user_rules:` em `adguardhome.yaml` com validação `--check-config` e reinicia AdGuard Home e `dnsmasq`.
- **Contrato / forma correta de chamar:** `adblock_apply_rules <raw_blacklist|__KEEP_EXISTING__> [raw_whitelist|__KEEP_EXISTING__]`. Lê `ARK_ROOT`, UCI `equipe_perf` e `dhcp`. Requer `common.sh`. Deve ser chamada sob `ark_mutation.lock` (adquirido por `equipe-dashboard-control`). Saída: nenhuma em stdout; exit `0`.
- **Chamadores reais e ordem:** `adblock_apply_blacklist()` (`adblock.sh:L410`), `adblock_sync_blacklist()` (`L530`, `L574`), `adblock_sync_whitelist()` (`L722`, `L766`), `adblock_configure()` (`L937`, `L1003`), `handle_adblock()` (`L1594`, `L1608`). Ordem de argumentos correta nos chamadores diretos (exceto quando vazio vira `__KEEP_EXISTING__` em `adblock_configure`).
- **Auditoria de engenharia:**
  - **Bypass completo da Blacklist em IPv6 (`AAAA` / `HTTPS`) no dnsmasq >= 2.86 (P0 `L5A-P0-02`):** `L295` grava `add_list dhcp.@dnsmasq[0].address='/$d/0.0.0.0'`. No OpenWrt 22.03–25.12 (`dnsmasq` >= 2.86), `dnsmasq.init` mantém `address_as_local=0` por padrão; logo `--address=/$d/0.0.0.0` só responde `A` e **encaminha consultas `AAAA` (IPv6) e `HTTPS`/`SVCB` ao upstream**, permitindo que clientes dual-stack resolvam e acessem domínios bloqueados normalmente. Adicionalmente, quando o AdGuard Home local está ativo (`127.0.0.1#5335`), `L295` ainda injeta `address` no `dnsmasq`, respondendo antes do AdGuard Home e cegando estatísticas, query log e exceções por cliente.
  - **Exclusão destrutiva de regras `server=/...` do usuário e whitelist inoperante em Cloud+DoH (P1 `L5A-P1-04`):** `L298-L302` remove **toda** entrada `dhcp.@dnsmasq[0].server` que comece por `/` (`/*)`), destruindo regras legítimas de split-DNS do usuário (ex.: `/corp.local/10.0.0.53`, `/lan/`). E em modo Cloud com `https-dns-proxy` ativo (`127.0.0.1#5053`), `L279-L280` seta `_skip_plain_wl=1` e `L303` não grava nenhuma regra de whitelist no `dnsmasq` — como o AdGuard Home está desligado no modo Cloud, a whitelist customizada e a lista curada não desbloqueiam nenhum domínio filtrado pelo provedor Cloud.
  - **Glob expansion, escrita não-atômica em flash e corrupção de YAML (P1 `L5A-P1-05`):** `L243`, `L263`, `L286`, `L298` iteram sobre expansão sem `set -f` (`for item in $(...)`, `for a in $old_addrs`), causando globbing do filesystem se houver `*` na entrada ou em `address`/`server`. `L385` abre `adguardhome.yaml` com `open(yaml_path, 'w')` (truncamento in-place direto na flash, sem arquivo temporário + `os.replace`, podendo zerar o arquivo em falta de energia). `L357-L380` não ignora comentários `#` em `user_rules:` e quebra a sintaxe YAML se `existing_other` contiver aspa simples `'`.
  - **POSIX / limpeza:** `has_bl_arg` e `has_wl_arg` (`L237-L239`, `L257-L259`) não são lidas (SC2034); regex `\.[a-z]{2,}$` (`L245`, `L265`, `L328`) rejeita TLDs IDN/punycode (`xn--*`); `L313` ignora `/etc/adguardhome.yaml` (OpenWrt 24.10).
- **Confronto com upstream:**
  - Manual oficial do `dnsmasq` (`https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html`, seção `-A, --address`): *"Note that the behaviour for queries which don't match the specified address literal changed in version 2.86... From 2.86, the query is sent upstream. ... `--address=/example.com/` is equivalent to `--server=/example.com/` and returns NXDOMAIN for example.com and all its subdomains."*
  - OpenWrt `dnsmasq.init` 24.10 e 25.12 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`, `L172-L176`, `L1042-L1044`; `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init`, `L1043`): `config_get address_as_local "$cfg" address_as_local 0` confirma que `--local` não é adicionado automaticamente.
  - Pacote oficial `adblock` do OpenWrt (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.sh`, `L263-L264`) usa `local=/<dom>/` (NXDOMAIN para todos os tipos RR) e `local=/<dom>/#` para allowlist.
- **Sugestão:**
  - Problema: bypass IPv6 via `/0.0.0.0`, apagamento de split-DNS alheio, globbing e escrita não-atômica do YAML.
  - Antes (`adblock.sh:L243`, `L286-L307`, `L385-L386`):
    ```sh
    for item in $(printf '%s' "$raw_blacklist" | tr ',;\n\r\t' ' '); do
    ...
    for d in $(printf '%s' "$clean_bl" | tr ',' ' '); do
        case ",$clean_wl," in
            *,"$d",*) ;;
            *) echo "add_list dhcp.@dnsmasq[0].address='/$d/0.0.0.0'" ;;
        esac
    done
    for s in $old_servers; do
        case "$s" in
            /*) echo "del_list dhcp.@dnsmasq[0].server='$s'" ;;
        esac
    done
    ```
    ```python
    with open(yaml_path, 'w', encoding='utf-8') as f:
        f.write(new_content)
    ```
  - Depois:
    ```sh
    set -f
    for item in $(printf '%s' "$raw_blacklist" | tr ',;\n\r\t' ' '); do
    ...
    # Em modo AdGuard local, deixar bloqueio/whitelist exclusivamente no AdGuard Home;
    # em modo Cloud/dnsmasq, usar '/$d/' (NXDOMAIN para A, AAAA e HTTPS/SVCB)
    if [ "$_is_local_agh" = "0" ]; then
        for d in $(printf '%s' "$clean_bl" | tr ',' ' '); do
            case ",$clean_wl," in
                *,"$d",*) ;;
                *) echo "add_list dhcp.@dnsmasq[0].address='/$d/'" ;;
            esac
        done
    fi
    # Remover apenas entradas de whitelist gerenciadas pelo ARK (comparando com lista anterior)
    for s in $old_servers; do
        case "$s" in
            /*/1.1.1.1) echo "del_list dhcp.@dnsmasq[0].server='$s'" ;;
        esac
    done
    set +f
    ```
    ```python
    import os
    tmp_path = yaml_path + '.ark.tmp'
    with open(tmp_path, 'w', encoding='utf-8') as f:
        f.write(new_content)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp_path, yaml_path)
    ```
  - Impacto: fecha bypass IPv6/HTTPS na blacklist, preserva split-DNS corporativo/LAN do usuário, elimina risco de corrupção em flash e previne glob expansion.

### `adblock_apply_blacklist()` (`root/usr/lib/ark/modules/adblock.sh:L409-L411`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper de compatibilidade que delega para `adblock_apply_rules "$1" "${2:-__KEEP_EXISTING__}"`.
- **Contrato / forma correta de chamar:** `adblock_apply_blacklist <raw_blacklist> [raw_whitelist]`.
- **Chamadores reais e ordem:** Nenhum chamador ativo encontrado via `rg -n "adblock_apply_blacklist" root src tests` (código legado mantido como API de módulo).
- **Auditoria de engenharia:** POSIX válido; herda a semântica `${2:-__KEEP_EXISTING__}` (string vazia no 2º argumento é tratada como manter existente em vez de limpar).
- **Confronto com upstream:** Não invoca diretamente comandos de sistema/upstream.
- **Sugestão:**
  - Problema: `${2:-__KEEP_EXISTING__}` impede limpar a whitelist passando `""` explicitamente; função sem chamadores ativos.
  - Antes (`adblock.sh:L410`): `adblock_apply_rules "$1" "${2:-__KEEP_EXISTING__}"`
  - Depois: `adblock_apply_rules "$1" "${2-__KEEP_EXISTING__}"`
  - Impacto: permite limpeza explícita da whitelist se invocada por scripts externos, sem custo adicional.

### `adblock_sync_blacklist()` (`root/usr/lib/ark/modules/adblock.sh:L413-L579`) — Nota: C
- **O que faz e papel arquitetural:** Mescla uma lista curada fixa (62 domínios de apostas, phishing BR, cryptojacking e malware) em `user_rules:` do `adguardhome.yaml` (via `python3`) ou em `equipe_perf`/`dnsmasq` (fallback POSIX ash) e emite resumo JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `adblock_apply_rules()` e `ark_mutation.lock` (via `equipe-dashboard-control`). Saída: 1 linha JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1601`) <- `src/modules/adblock.js:L623` (`['adblock-blacklist-sync']`). Sem divergência de argumentos.
- **Auditoria de engenharia:**
  - **Dupla escrita na flash sem validação e duplo restart de daemons (P1 `L5A-P1-06`):** `L414-L501` edita `/etc/adguardhome/adguardhome.yaml` in-place **sem backup**, **sem escrita atômica** e **sem `AdGuardHome --check-config`** (e ignora `ARK_ROOT` e `/etc/adguardhome.yaml` do OpenWrt 24.10). Em seguida, `L530` chama `adblock_apply_rules "$bl_list" "__KEEP_EXISTING__"`, que **reescreve o mesmo YAML na flash uma 2ª vez** e reinicia `adguardhome` e `dnsmasq`; imediatamente depois, `L535-L537` recarregam/reiniciam `adguardhome` e `dnsmasq` novamente (e no fallback ash `L574-L575` reinicia `dnsmasq` 2 vezes seguidas).
  - **Vazamento de globais, globbing e JSON sem escape:** Nenhuma variável da função (`bl_list`, `OFFICIAL_BLACKLIST`, `cur_bl`, `all_bl`, `added_count`, `total_count`, `d`) é declarada `local`. `L549` sofre glob expansion sobre `$cur_bl`. `L578` imprime `"blacklist":"%s"` com `$all_bl` sem `json_escape` (se `cur_bl` em UCI contiver aspas ou barras invertidas, produz JSON inválido).
  - **Download de listas:** Não faz download externo (lista embutida no script; sem risco de TLS/MITM, mas exige atualização de firmware para atualizar domínios).
- **Confronto com upstream:**
  - Mesma divergência de caminho `/etc/adguardhome.yaml` (OpenWrt 24.10: `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`, `L24`) vs `/etc/adguardhome/adguardhome.yaml` (OpenWrt 25.12).
  - `AdGuardHome --check-config` (`https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/options.go`, `L240-L241`) é omitido na escrita direta de `L500`, diferentemente de `adblock_apply_rules:L391`.
- **Sugestão:**
  - Problema: dupla escrita não-atômica em flash, duplo restart de serviços, variáveis globais vazadas e JSON sem `json_escape`.
  - Antes (`adblock.sh:L499-L538`, `L542-L578`):
    ```sh
    if [ -n "$bl_list" ]; then
        adblock_apply_rules "$bl_list" "__KEEP_EXISTING__"
    fi
    chown -R adguardhome:adguardhome /etc/adguardhome 2>/dev/null || true
    if pgrep -f 'AdGuardHome' >/dev/null 2>&1 ...; then
        /etc/init.d/adguardhome reload ... || /etc/init.d/adguardhome restart ...
    fi
    /etc/init.d/dnsmasq reload ... || /etc/init.d/dnsmasq restart ...
    ```
    ```sh
    printf '{"status":"ok","added":%d,"total":%d,"source":"ARK Curated Bets, Cassinos & Phishing BR","blacklist":"%s"}\n' \
        "$added_count" "$total_count" "$all_bl"
    ```
  - Depois: delegar **toda** escrita de YAML, validação `--check-config` e restart único exclusivamente a `adblock_apply_rules` (calculando apenas o conjunto mesclado em memória), declarar todas as variáveis como `local`, aplicar `set -f`/`set +f` no loop e escapar `$all_bl` com `$(json_escape "$all_bl")`.
  - Impacto: reduz em 50% desgaste de flash SPI/NOR e tempo de indisponibilidade DNS em cada sincronização, elimina corrupção de JSON e impede poluição do escopo global.

### `adblock_sync_whitelist()` (`root/usr/lib/ark/modules/adblock.sh:L581-L771`) — Nota: C
- **O que faz e papel arquitetural:** Mescla uma lista curada fixa ("Anudeep Global + Brasil Oficial", 96 entradas) de exceções (`@@||dom^$important`) em `adguardhome.yaml` e/ou `equipe_perf`/`dnsmasq` e retorna resumo JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `adblock_apply_rules()` e `ark_mutation.lock`. Saída: 1 linha JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1604`) <- `src/modules/adblock.js:L680` (`['adblock-whitelist-sync']`). Sem divergência de argumentos.
- **Auditoria de engenharia:**
  - **Mesmos defeitos estruturais de `adblock_sync_blacklist()` (`L5A-P1-06`):** Escrita direta in-place sem backup/`--check-config` em `L692`, caminho fixo `/etc/adguardhome/adguardhome.yaml` (ignora `ARK_ROOT` e OpenWrt 24.10), segunda escrita e duplo restart de `adguardhome` e `dnsmasq` via `L722` + `L727-L729` (e duplo restart de `dnsmasq` no fallback `L766-L767`), zero declarações `local`, globbing em `L741` e JSON sem `json_escape` em `L769-L770`.
  - **Ineficácia no modo Cloud + DoH (`L5A-P1-04`):** Ao delegar para `adblock_apply_rules "__KEEP_EXISTING__" "$all_wl"`, se `https-dns-proxy` estiver ativo (`127.0.0.1#5053`), `_skip_plain_wl=1` descarta todas as regras de whitelist do `dnsmasq`, reportando `"status":"ok","added":95` sem efetivamente liberar nenhum domínio no provedor Cloud!
  - **Duplicidade na lista estática (`P2`):** `clarotvmais.com.br` aparece duplicado em `L610` e `L613` (na lista Python; deduplicado em runtime pelo `set`, mas redundante no código).
- **Confronto com upstream:** Sintaxe de exceção `@@||domain^$important` confere com a documentação de sintaxe de filtragem do AdGuard Home (`https://github.com/AdguardTeam/AdGuardHome/wiki/Hosts-Blocklists#adblock-style`). O caminho `/etc/adguardhome/adguardhome.yaml` diverge do OpenWrt 24.10 (`adguardhome.init:L24`).
- **Sugestão:**
  - Problema: dupla escrita não-atômica em flash, duplo restart, globais vazadas, JSON sem escape e falso sucesso no modo Cloud+DoH.
  - Antes (`adblock.sh:L721-L729`, `L766-L770`): escreve YAML direto + chama `adblock_apply_rules` + reinicia serviços novamente + imprime `"$all_wl"` cru.
  - Depois: unificar o cálculo da lista curada e delegar escrita/restart unicamente a `adblock_apply_rules`, declarar todas as variáveis como `local`, usar `$(json_escape "$all_wl")`, remover duplicata `clarotvmais.com.br` em `L613`, e no modo Cloud+DoH retornar campo indicando que a whitelist local não contorna filtragem upstream DoH (ou oferecer bypass configurável).
  - Impacto: reduz desgaste de flash em 50%, elimina restart duplo do DNS e impede falsa sensação de desbloqueio em modo Cloud+DoH.

### `sync_dns_intercept()` (`root/usr/lib/ark/modules/adblock.sh:L773-L819`) — Nota: C
- **O que faz e papel arquitetural:** Cria ou remove as regras de firewall UCI para interceptação transparente de DNS na porta 53 (`dns_intercept_udp`, `dns_intercept_tcp`) e bloqueio de DNS-over-TLS porta 853 (`ark_dot_reject`), recarregando o firewall.
- **Contrato / forma correta de chamar:** `sync_dns_intercept [1|true|0|false]` (default `1`). Lê `network.lan.ipaddr`; modifica `firewall` e executa `/etc/init.d/firewall reload`. Requer `ark_mutation.lock`. Saída: nenhuma, exit `0`.
- **Chamadores reais e ordem:** `adblock_configure()` (`adblock.sh:L858`), `adblock_restore_dns()` (`adblock.sh:L1365`). Sem divergência de argumentos.
- **Auditoria de engenharia:**
  - **Bypass completo de interceptação em IPv6 e quebra ao alterar IP da LAN (P1 `L5A-P1-07`):** `L786` e `L796` gravam `dest_ip="$lan_ip"` (endereço IPv4 literal) sem `family='any'`. No `firewall4` (`fw4`), especificar um `dest_ip` IPv4 restringe o redirect exclusivamente a IPv4, deixando consultas DNS IPv6 porta 53 (ex.: `2001:4860:4860::8888`, `2606:4700:4700::1111`) passarem intactas pela `lan -> wan` e contornarem o AdBlock. Além disso, quando o usuário muda o IP da LAN em `network.sh:L1280`, `dns_intercept_{udp,tcp}.dest_ip` não é atualizado, causando blackhole total do DNS interceptado.
  - **Preservação de estado:** Ao desativar (`L813-L815`), remove incondicionalmente as três seções sem checar se o usuário possuía interceptação ativa independente do AdBlock.
  - **POSIX:** `L778` usa `local lan_ip="$(...)"` (SC2155).
- **Confronto com upstream:**
  - Documentação oficial de DNS Hijacking do OpenWrt (`https://openwrt.org/docs/guide-user/firewall/fw3_configurations/intercept_dns`): recomenda uma única regra `redirect` com `family='any'`, `proto='tcp udp'`, `src='lan'`, `src_dport='53'`, `target='DNAT'` **sem `dest_ip`**.
  - Código-fonte do `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`, `L3023-L3028`; e `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/redirect.uc`, `L75-L76`): quando `target='DNAT'` e `raddr` (`dest_ip`) está ausente, o `fw4` converte automaticamente em `redirect to :53` para IPv4 e IPv6, sem depender do IP da LAN.
- **Sugestão:**
  - Problema: `dest_ip="$lan_ip"` desabilita interceptação IPv6 e quebra ao trocar o IP da LAN.
  - Antes (`adblock.sh:L778-L800`):
    ```sh
    local lan_ip="$(uci -q get network.lan.ipaddr || echo 192.168.73.1)"
    lan_ip="${lan_ip%%/*}"
    uci -q set firewall.dns_intercept_udp=redirect
    ...
    uci -q set firewall.dns_intercept_udp.dest_ip="$lan_ip"
    ```
  - Depois:
    ```sh
    uci -q set firewall.dns_intercept_udp=redirect
    uci -q set firewall.dns_intercept_udp.name='DNS-Intercept-UDP'
    uci -q set firewall.dns_intercept_udp.family='any'
    uci -q set firewall.dns_intercept_udp.src='lan'
    uci -q set firewall.dns_intercept_udp.proto='udp'
    uci -q set firewall.dns_intercept_udp.src_dport='53'
    uci -q delete firewall.dns_intercept_udp.dest_ip 2>/dev/null || true
    uci -q set firewall.dns_intercept_udp.dest_port='53'
    uci -q set firewall.dns_intercept_udp.target='DNAT'
    uci -q set firewall.dns_intercept_udp.enabled='1'
    # (Idem para dns_intercept_tcp, ou consolidar em proto='tcp udp' preservando a seção usada pelo status em L194)
    ```
  - Impacto: fecha bypass de DNS IPv6 porta 53 e elimina blackhole de DNS após alteração de IP da LAN.

### `adblock_configure()` (`root/usr/lib/ark/modules/adblock.sh:L821-L1010`) — Nota: D
- **O que faz e papel arquitetural:** Aplica configurações do AdBlock em modo `local` (cache, proteções, porta web, acesso ZeroTier no firewall, redirecionamento dnsmasq para `127.0.0.1#5335`) ou `cloud` (provedor DNS/DoH via `ark_sync_doh_proxy` ou fallback UDP, cachesize dnsmasq), e chama `adblock_apply_rules`.
- **Contrato / forma correta de chamar:** `adblock_configure <mode> [cache_mb] [protection] [parental] [safesearch] [provider] [cloud_cache] [web_port] [zt_access] [custom_blacklist] [nextdns_id] [custom_whitelist] [dns_intercept]` (13 parâmetros). Requer `common.sh` (`sync_adguard_ipv6`, `ark_clear_feature_user_disabled`, `ark_sync_doh_proxy`), `sync_dns_intercept`, `adblock_apply_rules` e `ark_mutation.lock`. Saída: `ok` (exit `0`) ou `exit 2` em modo inválido.
- **Chamadores reais e ordem:** `adblock_enable()` (`L1226`, `L1257`), `handle_adblock()` (`L1590`) <- `src/modules/adblock.js:L827-L828`.
  - **Bug de transição de modo com `src/modules/adblock.js:L827` (P0 `L5A-P0-03`):** Quando AdBlock já está ativo (`active === true`), a UI envia `adblock-configure` mesmo se o usuário trocar de `cloud` para `local` ou de `local` para `cloud`.
- **Auditoria de engenharia:**
  - **Troca de modo quebrada e incapacidade de limpar listas (P0 `L5A-P0-03`):**
    1. Trocar de `cloud` para `local` via `adblock_configure local` não instala `adguardhome`, não cria `adguardhome.yaml`, não inicia o daemon se parado (`L927` só aponta `dnsmasq` se já houver processo/porta `5335`) e não zera `adblock_cloud='0'`.
    2. Trocar de `local` para `cloud` via `adblock_configure cloud` **não para nem desabilita `adguardhome`**, nem grava `adblock_cloud='1'`, `adblock_enabled='0'`, `adguard_enabled='0'`; o daemon continua rodando, `adblock_status_json` continua exibindo `mode="local"` e `adblock_apply_rules` (`L277`) continua pulando a whitelist!
    3. `L833` e `L835` usam `${10:-__KEEP_EXISTING__}` e `${12:-__KEEP_EXISTING__}` (com dois-pontos `:-`), convertendo string vazia `""` (quando o usuário limpa o campo na UI e salva) em `__KEEP_EXISTING__` — tornando impossível zerar a blacklist ou whitelist pela interface.
  - **Regressão de permissão `0600 -> 0644`, `sed` destrutivo, ausência de validação de `$provider`/`$nextdns_id` e exposição ZeroTier sem auth (P1 `L5A-P1-08`):**
    1. `L883` define `chmod 600 "$yaml"`, mas `L893` chama `sync_adguard_ipv6` (`common.sh:L2884`), que imediatamente faz `chmod 644 "$yaml"`, expondo hashes bcrypt de `users:` e eventuais chaves TLS para leitura local.
    2. `L865-L875` executam 11 chamadas consecutivas de `sed -i` direto na flash (não-atômico, alto desgaste), e `s/^  address: .*/  address: 0.0.0.0:$web_port/` não está escopado à seção `http:`. Ademais, no YAML mínimo gerado por `adblock_enable:L1134-L1162`, chaves como `safebrowsing_enabled`, `parental_enabled`, `safe_search` ainda não existem antes do primeiro rewrite do AdGuardHome, logo os `sed` não surtem efeito.
    3. `L897`: `sed -E 's/\b(3000|[0-9]{4,5})\b//g'` apaga **qualquer** porta de 4 ou 5 dígitos de `firewall.zt_http.dest_port` (ex.: porta customizada `8080`/`8443` do LuCI via ZeroTier).
    4. `L911-L918` abre `web_port` para toda a zona `zerotier` mesmo quando `adguardhome.yaml` tem `users: []` (painel admin sem senha).
    5. `L945-L948` grava `$provider` e `$nextdns_id` em UCI sem validar whitelist/regex (quebra JSON em `adblock_status_json:L221`).
    6. `L933-L934` + `L937` e `L1002` + `L1003` reiniciam `adguardhome` e `dnsmasq` duas vezes consecutivas.
  - **POSIX:** `protection_bool`, `parental_bool`, `safesearch_bool`, `zt_access_val`, `dns_intercept_val` (`L847-L851`) não são `local`; `in_ss` (`L823`) é morta (SC2034); `L1009` usa `exit 2` em vez de `return 2`.
- **Confronto com upstream:**
  - `AdGuardHome` YAML (`https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go`, `L41-L66`, `L177-L187`; `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/filtering/filtering.go`, `L107-L166`): `safebrowsing_enabled`, `parental_enabled`, `safe_search` ficam sob `filtering:`, `address` sob `http:`, e `file`/`max_size`/`max_backups` sob `log:`. Editar por `sed` global sem contexto de seção é frágil.
  - OpenWrt 24.10 `adguardhome` usa `/etc/adguardhome.yaml` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`, `L24`), mas `L862` hardcoda `/etc/adguardhome/adguardhome.yaml`.
  - `https-dns-proxy` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`, `L260-L266`) confirma que `ark_sync_doh_proxy` desativa corretamente `force_dns` e `dnsmasq_config_update`.
- **Sugestão:**
  - Problema: troca de modo inconsistente, impossibilidade de limpar listas, rebaixamento de permissão do YAML, `provider` não validado e restarts duplos.
  - Antes (`adblock.sh:L833-L835`, `L893`, `L940-L950`):
    ```sh
    custom_blacklist="${10:-__KEEP_EXISTING__}"
    nextdns_id="${11:-}"
    custom_whitelist="${12:-__KEEP_EXISTING__}"
    ...
    sync_adguard_ipv6
    ...
    elif [ "$mode" = "cloud" ]; then
        ...
        uci -q set "equipe_perf.settings.adblock_cloud_provider=$provider"
    ```
  - Depois:
    ```sh
    custom_blacklist="${10-__KEEP_EXISTING__}"
    nextdns_id="$(printf '%s' "${11:-}" | tr -cd 'a-zA-Z0-9_-')"
    custom_whitelist="${12-__KEEP_EXISTING__}"
    # Validar provider contra whitelist estrita
    case "$provider" in
        adguard_dns|cloudflare_family|cloudflare_security|quad9|opendns_family|cleanbrowsing_adult|cleanbrowsing_family|controld_full|nextdns) ;;
        *) provider="adguard_dns" ;;
    esac
    # Se modo mudou (cloud<->local), delegar a adblock_enable para transição completa de daemon e flags
    ...
    sync_adguard_ipv6
    chmod 600 "$yaml" 2>/dev/null || true
    ```
  - Impacto: corrige troca de modo Cloud/Local, permite zerar listas na UI, mantém `adguardhome.yaml` em `0600` e impede corrupção de JSON/UCI.

### `adblock_mark_enabled()` (`root/usr/lib/ark/modules/adblock.sh:L1012-L1018`) — Nota: A
- **O que faz e papel arquitetural:** Marca a feature `equipe_dashboard.adblock` como `enabled=1`, `user_disabled=0`, `user_removed=0` e executa `uci commit equipe_dashboard`.
- **Contrato / forma correta de chamar:** Sem argumentos. Propaga erro (`|| return 1`). Deve rodar sob `ark_mutation.lock`.
- **Chamadores reais e ordem:** `adblock_enable()` (`adblock.sh:L1229`, `L1258`).
- **Auditoria de engenharia:** POSIX limpo e tratamento de erro adequado. Porém ignora `ARK_ROOT` (ao contrário de `ark_clear_feature_user_disabled()` em `common.sh:L461-L478`), e no modo `local` duplica o `uci commit equipe_dashboard` já feito por `ark_clear_feature_user_disabled adblock` em `L1179` (escrita redundante em flash).
- **Confronto com upstream:** Uso padrão de `uci set`/`uci commit` do OpenWrt.
- **Sugestão:**
  - Problema: duplicação de gravação em flash e falta de suporte a `ARK_ROOT`.
  - Antes (`adblock.sh:L1012-L1018`): grava diretamente sem `ARK_ROOT`.
  - Depois: delegar diretamente para `ark_clear_feature_user_disabled adblock` (que já grava `enabled=1`, `user_disabled=0`, remove `user_removed` e suporta `ARK_ROOT`) e evitar chamada duplicada em `L1229`.
  - Impacto: reduz escritas em flash e unifica semântica de testes com `ARK_ROOT`.

### `adblock_enable()` (`root/usr/lib/ark/modules/adblock.sh:L1020-L1260`) — Nota: D
- **O que faz e papel arquitetural:** Ativa o bloqueador de anúncios em modo `auto`, `local` (instala/configura/valida AdGuard Home na porta 5335 com Circuit Breaker e redireciona `dnsmasq`) ou `cloud` (desliga AdGuard Home e configura Cloud DNS/DoH), fazendo backup prévio das configurações DNS.
- **Contrato / forma correta de chamar:** `adblock_enable [auto|local|cloud] [provider|cache_mb] ...` (13 parâmetros; possui sobrecarga posicional em `L1039-L1052` apenas para `local` com `$2` numérico). Requer `common.sh`, `validation.sh` (`valid_ip`), `adblock_configure`, `adblock_disable`, `adblock_mark_enabled` e `ark_mutation.lock`. Saída: `ok` e exit `0`, ou mensagem em stderr e `return 1`.
- **Chamadores reais e ordem:** `adblock_toggle()` (`adblock.sh:L1497`), `handle_adblock()` (`adblock.sh:L1587`) <- `src/modules/adblock.js:L827-L828`.
  - **Bug de desalinhamento posicional com a UI no modo Cloud (P0 `L5A-P0-06`):** `src/modules/adblock.js:L828` sempre passa `[cmd, mode, (mode==='local'?cacheMb:prov), prot, par, ss, prov, cCache, webPort, ztAcc, rawBlacklist, nextdnsId, rawWhitelist, dnsIntercept]`. Quando `mode="cloud"`, `$2=prov`, `$3=prot`, `$4=par`, `$5=ss`, `$6=prov`. Mas `adblock_enable` (`L1025-L1029`) mapeia `provider=$2; cache_mb=$3; protection=$4; parental=$5; safesearch=$6`! Logo **`parental` recebe o valor de `safesearch` (`$5`)** em vez de `parental` (`$4`), invertendo/corrompendo a seleção de AdGuard Family (`94.140.14.15`) vs Standard (`94.140.14.14`) no modo Cloud! Além disso, no ramo `local` (`L1047`), o default de `zt_access` é `1` (contradizendo `L1032` e `adblock_configure:L832` que usam `0`).
- **Auditoria de engenharia:**
  - **DEADLOCK TOTAL ao reativar AdGuard Home local após `adblock_disable()` (P0 `L5A-P0-04`):** `adblock_disable()` (`L1373-L1375`, `L1390-L1411`) grava `equipe_perf.settings.adblock_enabled='0'` e `adguard_enabled='0'` e injeta um Circuit Breaker em `/etc/init.d/adguardhome:start_service()` que aborta com `return 0` se qualquer uma dessas flags for `'0'`. Ao reativar em `adblock_enable local`, `L1179` chama apenas `ark_clear_feature_user_disabled adblock` (que só altera `equipe_dashboard`, não `equipe_perf`), e `L1181` executa `/etc/init.d/adguardhome restart` **antes** de `L1202-L1205` (`adblock_enabled='1'`, `adguard_enabled='1'`). O init script recusa subir o processo, o loop `L1185-L1193` expira em 5s com `agh_ready=0`, e `L1195-L1200` abortam com erro. Uma vez desativado, o AdGuard Home local jamais volta a ativar pelo painel! Viola o guardrail `AL-ARK-021`.
  - **Caminho YAML incompatível com OpenWrt 24.10 e schema YAML incorreto (P0 `L5A-P0-05`):** Em OpenWrt 24.10, o pacote oficial `adguardhome` lê `/etc/adguardhome.yaml` (UCI `adguardhome.config.config`), mas `L1134` cria `/etc/adguardhome/adguardhome.yaml` sem ajustar UCI `adguardhome.config.config` — fazendo o AdGuard Home subir sem configuração (wizard na porta 3000, sem DNS na 5335) e falhar o Circuit Breaker (`L1195-L1200`) em 100% das instalações frescas no OpenWrt 24.10. Adicionalmente, o YAML gerado em `L1134-L1162` coloca `filtering_enabled: true` dentro de `dns:` (`L1158`) em vez de `filtering:`, define `users: []` com `http.address: 0.0.0.0:3000` (painel admin aberto sem autenticação em todas as interfaces), e `L1171-L1172` tenta inserir `--logfile` após `procd_append_param command --config` (inexistente no 24.10 que usa `-c`, e já presente como `--logfile syslog` no 25.12).
  - **Sobrescrita destrutiva de `saved_*` e preservação de estado incompleta (P1 `L5A-P1-09`):** `L1085` (`saved_dns_servers`), `L1091` (`saved_dns_allservers`), `L1093` (`saved_noresolv`) e `L1110` (`saved_dhcp_fallback`) são gravadas **sem** verificar se já existe snapshot prévio (`[ -z "$(uci -q get ...)" ]`), sobrescrevendo o DNS original do usuário ao reativar ou alternar modos. Não salva `saved_dns_intercept`, `saved_filter_aaaa`, nem registra `__unset__` quando `dhcp.@dnsmasq[0].server` estava vazio (DNS do ISP).
  - **Instalação de pacote e múltiplos restarts:** `L1116` roda `apk add adguardhome` sem `apk update` prévio (diferente de `opkg update` em `L1118`); `L1226` engole erros de `adblock_configure` (`>/dev/null 2>&1 || true`), e `L1228` reinicia `dnsmasq` pela 3ª vez na mesma execução. `L1033`/`L1035`/`L1048`/`L1050` usam `:-` impedindo limpar listas com `""`.
- **Confronto com upstream:**
  - OpenWrt 24.10 `adguardhome.init` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`, `L24`, `L31`) e `adguardhome.config` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.config`, `L2`): caminho default `/etc/adguardhome.yaml` e flag `-c "$CONFIG_FILE"`.
  - OpenWrt 25.12 `adguardhome.init` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init`, `L36`, `L70-L71`): caminho `/etc/adguardhome/adguardhome.yaml`, flag `--config`, `--logfile syslog`.
  - AdGuardHome v0.107.57 (`https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go`, `L131`, `L148`; `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/filtering/filtering.go`, `L160`): `filtering_enabled` pertence ao bloco `filtering:`, não `dns:`.
- **Sugestão:**
  - Problema: deadlock na reativação por flags gravadas após `restart`, caminho YAML quebrado no OpenWrt 24.10, `filtering_enabled` na seção errada e shift de argumentos no modo Cloud.
  - Antes (`adblock.sh:L1024-L1052`, `L1132-L1206`):
    ```sh
    chosen_mode="${1:-auto}"
    provider="${2:-adguard_dns}"
    cache_mb="${3:-64}"
    protection="${4:-1}"
    parental="${5:-0}"
    safesearch="${6:-0}"
    ...
    ark_clear_feature_user_disabled adblock || true
    [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome enable >/dev/null 2>&1 || true
    [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
    ... # polling 5335 -> se falhar aborta ANTES de setar adblock_enabled='1'
    uci -q set equipe_perf.settings.adblock_enabled='1'
    uci -q set equipe_perf.settings.adguard_enabled='1'
    ```
  - Depois:
    ```sh
    # Alinhar assinatura com adblock_configure e src/modules/adblock.js:L828
    chosen_mode="${1:-auto}"
    if [ "$chosen_mode" = "local" ] && echo "${2:-}" | grep -Eq '^[0-9]+$'; then
        cache_mb="$2"
        provider="${6:-adguard_dns}"
    else
        provider="${6:-${2:-adguard_dns}}"
        cache_mb="64"
    fi
    protection="${3:-1}"
    parental="${4:-0}"
    safesearch="${5:-0}"
    ...
    # 1. Alinhar caminho YAML com UCI do pacote adguardhome (24.10 vs 25.12)
    yaml_path="$(uci -q get adguardhome.config.config_file 2>/dev/null || uci -q get adguardhome.config.config 2>/dev/null || printf '/etc/adguardhome/adguardhome.yaml')"
    mkdir -p "$(dirname "$yaml_path")" /var/lib/adguardhome
    # 2. Gerar YAML válido com filtering_enabled sob 'filtering:' e bind HTTP na LAN
    # 3. Liberar flags do Circuit Breaker ANTES de subir o daemon (AL-ARK-021)
    uci -q set equipe_perf.settings.adblock_enabled='1'
    uci -q set equipe_perf.settings.adguard_enabled='1'
    uci -q set equipe_perf.settings.adblock_cloud='0'
    uci commit equipe_perf
    ark_clear_feature_user_disabled adblock || true
    [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome enable >/dev/null 2>&1 || true
    [ -x /etc/init.d/adguardhome ] && /etc/init.d/adguardhome restart >/dev/null 2>&1 || true
    # Se agh_ready=0, adblock_disable() reverte adblock_enabled/adguard_enabled para '0'
    ```
  - Impacto: desbloqueia reativação do AdGuard Home local, restaura compatibilidade completa com OpenWrt 24.10 e 25.12, e corrige controle parental no modo Cloud.

### `adblock_restore_dns()` (`root/usr/lib/ark/modules/adblock.sh:L1262-L1367`) — Nota: C
- **O que faz e papel arquitetural:** Restaura servidores DNS, `allservers`, `noresolv`, `cachesize`, `dhcp_option` de fallback e estado DoH salvos antes do AdBlock; limpa regras `*/0.0.0.0` de `dhcp.@dnsmasq[0].address`, desativa interceptação DNS e reinicia `dnsmasq`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `equipe_perf`, `network.lan.ipaddr`, `sqm`, `UCI_CONFIG_DIR`, `ARK_ROOT`; carrega `modules/network.sh` sob demanda (`apply_lan_dhcp_dns`, `sanitize_dhcp_hostnames`); chama `ark_sync_doh_proxy` e `sync_dns_intercept 0`. Requer `ark_mutation.lock`. Saída: nenhuma, exit `0`.
- **Chamadores reais e ordem:** `adblock_disable()` (`adblock.sh:L1431`), `adblock_uninstall()` (`adblock.sh:L1464`).
- **Auditoria de engenharia:**
  - **Violação de preservação de estado com defaults fixos (P1 `L5A-P1-10`):** Quando o roteador originalmente usava DNS automático do ISP (`dhcp.@dnsmasq[0].server` vazio, `noresolv=0`), `clean_restore_servers` fica vazio e `L1284-L1286` injeta hardcoded `1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4` + `allservers=1` enquanto `L1339` mantém `noresolv=0` (fazendo o `dnsmasq` disparar cada consulta para 4 servidores públicos + DNS do ISP simultaneamente!). Da mesma forma, `L1344` força `cachesize=1000` se `saved_dns_cachesize` estava vazio (em vez de restaurar o estado ausente), e `L1365` apaga incondicionalmente `dns_intercept_*` sem verificar se já existiam antes do AdBlock.
  - **POSIX / globbing:** `L1352` usa `[ p -a q ]` (obsoleto em POSIX, SC2166); `L1316` faz `for a in $old_addrs` sem `set -f` (glob expansion) e só remove `*/0.0.0.0` (caso `adblock_apply_rules` seja corrigido para `*/` ou `*/#`, deve limpar apenas os domínios da blacklist).
- **Confronto com upstream:** Manual oficial `dnsmasq(8)` (`https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html`, `--server`, `--no-resolv`, `--all-servers`): `--server` não suprime `/etc/resolv.conf` quando `--no-resolv` é `0`, portanto adicionar 4 servidores públicos + `--all-servers` com `noresolv=0` multiplica o tráfego DNS upstream e vaza consultas planejadas ao ISP para terceiros (e vice-versa). Regra de governança do projeto (`10-spec-driven-governance.md`): proibido restaurar defaults fixos em `disable`/`revert`.
- **Sugestão:**
  - Problema: imposição de DNS público hardcoded e `allservers=1`/`cachesize=1000` ao desativar AdBlock em sistemas que usavam DNS do ISP.
  - Antes (`adblock.sh:L1284-L1293`, `L1343-L1352`):
    ```sh
    if [ -z "$clean_restore_servers" ]; then
        clean_restore_servers="1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4"
        target_allservers="1"
    ...
    case "$target_cachesize" in
        ''|0|*[!0-9]*) target_cachesize="1000" ;;
    esac
    ...
    if [ -f /etc/config/equipe_perf ] || [ -n "${UCI_CONFIG_DIR:-}" -a -f "${UCI_CONFIG_DIR}/equipe_perf" ] || [ -n "${ARK_ROOT:-}" -a -f "${ARK_ROOT}/etc/config/equipe_perf" ]; then
    ```
  - Depois: salvar marcador `'__unset__'` em `adblock_enable` quando `server`/`cachesize` estavam vazios; em `adblock_restore_dns`, ao ler `'__unset__'`, executar `uci -q delete dhcp.@dnsmasq[0].server` / `cachesize` e restaurar `noresolv=0` + `allservers=$saved_dns_allservers` (sem injetar servidores públicos). Substituir `[ p -a q ]` por `[ p ] && [ q ]`.
  - Impacto: garante reversão fiel ao estado pré-AdBlock sem vazar consultas DNS para provedores não escolhidos pelo usuário.

### `adblock_disable()` (`root/usr/lib/ark/modules/adblock.sh:L1369-L1434`) — Nota: C
- **O que faz e papel arquitetural:** Desativa AdBlock/AdGuard Home, encerra processos, desabilita init script, injeta trava Circuit Breaker em `/etc/init.d/adguardhome` e guarda em `/etc/mwan3.user`, chama `adblock_restore_dns()` e recarrega o firewall.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `adblock_restore_dns()` e `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `adblock_enable()` (`L1126`, `L1197`), `adblock_toggle()` (`L1500`), `handle_adblock()` (`L1615`).
- **Auditoria de engenharia:**
  - **Ordem insegura de encerramento (`SIGKILL` antes de `stop`), `pkill -9 -f` amplo e falta de `user_disabled=1` (P1 `L5A-P1-11`):**
    1. `L1377-L1380` disparam `killall -9` e `pkill -9 -f 'adguardhome'` **antes** de `/etc/init.d/adguardhome stop` (`L1384`) e `ubus call service delete` (`L1381`). Isso impede flush limpo do AdGuard Home, aciona respawn imediato do `procd` (`procd_set_param respawn` no OpenWrt 25.12 `adguardhome.init:L82`) em corrida com `stop`, e `pkill -9 -f 'adguardhome'` mata qualquer processo não relacionado cujo argumento contenha `adguardhome`.
    2. Não atualiza `equipe_dashboard.adblock.user_disabled=1` / `enabled=0` (dessincroniza com `adblock_enable()` caso invocado via `adblock-disable` direto).
    3. `L1390-L1411` altera `/etc/init.d/adguardhome` (arquivo de pacote gerenciado por `apk`/`opkg`) diretamente na flash — interação direta com o deadlock `L5A-P0-04`.
    4. `L1432` recarrega o firewall redundantemente após `adblock_restore_dns` -> `sync_dns_intercept 0` (`L818`) já tê-lo recarregado.
- **Confronto com upstream:** `procd` init do `adguardhome` no OpenWrt 25.12 (`https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init`, `L82`) usa `procd_set_param respawn`; matar o PID com `-9` antes de `/etc/init.d/adguardhome stop` causa reinício automático pelo `procd`.
- **Sugestão:**
  - Problema: `SIGKILL` antes de `stop` dispara respawn, `pkill -f` amplo mata processos inocentes, falta `user_disabled=1` e reload duplo do firewall.
  - Antes (`adblock.sh:L1377-L1386`, `L1431-L1432`):
    ```sh
    killall -9 AdGuardHome 2>/dev/null || true
    killall -9 adguardhome 2>/dev/null || true
    pkill -9 -f 'AdGuardHome' 2>/dev/null || true
    pkill -9 -f 'adguardhome' 2>/dev/null || true
    ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
    if [ -x /etc/init.d/adguardhome ]; then
        /etc/init.d/adguardhome stop >/dev/null 2>&1 || true
        /etc/init.d/adguardhome disable >/dev/null 2>&1 || true
    fi
    ...
    adblock_restore_dns
    /etc/init.d/firewall reload >/dev/null 2>&1 || true
    ```
  - Depois:
    ```sh
    if [ -x /etc/init.d/adguardhome ]; then
        /etc/init.d/adguardhome stop >/dev/null 2>&1 || true
        /etc/init.d/adguardhome disable >/dev/null 2>&1 || true
    fi
    ubus call service delete '{"name":"adguardhome"}' >/dev/null 2>&1 || true
    killall -TERM AdGuardHome adguardhome 2>/dev/null || true
    sleep 1
    killall -9 AdGuardHome adguardhome 2>/dev/null || true
    ...
    uci -q set equipe_dashboard.adblock=feature
    uci -q set equipe_dashboard.adblock.enabled='0'
    uci -q set equipe_dashboard.adblock.user_disabled='1'
    uci commit equipe_dashboard
    adblock_restore_dns
    ```
  - Impacto: encerra AdGuard Home com segurança sem corrida de respawn do `procd`, elimina `pkill -f` perigoso, sincroniza `user_disabled` e poupa 1 reload completo do firewall.

### `adblock_uninstall()` (`root/usr/lib/ark/modules/adblock.sh:L1436-L1490`) — Nota: C
- **O que faz e papel arquitetural:** Encerra e desinstala o pacote `adguardhome` (`apk del`/`opkg remove`), remove binários/configs/dados em flash e RAM, restaura DNS, limpa chaves `equipe_perf` e regra `firewall.zt_adguard`, e agenda restart de `rpcd` e `uhttpd` em background.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `adblock_restore_dns()` e `ark_mutation.lock`. Saída: `uninstalled`, exit `0`.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1618`) <- `src/modules/adblock.js:L289` (`['adblock-uninstall']`).
- **Auditoria de engenharia:**
  - **Flags de estado inconsistentes após desinstalação + remoção forçada perigosa no `opkg` (P1 `L5A-P1-12`):**
    1. Não zera `equipe_perf.settings.adblock_enabled='0'` nem `adguard_enabled='0'`, nem grava `equipe_dashboard.adblock.user_removed='1'` / `enabled='0'`! Se o usuário desinstalar sem ter clicado em Desativar antes, `doctor.sh:L2750` e `adblock_apply_rules:L277` continuam tratando o AdGuard Home como ativo!
    2. `L1454` executa `opkg remove adguardhome --force-removal-of-dependent-packages`, podendo remover pacotes dependentes sem consentimento.
    3. `L1438-L1441` repete o problema de `killall -9` / `pkill -9 -f 'adguardhome'` antes de `/etc/init.d/adguardhome stop`.
    4. `L1480-L1486` reinicia `rpcd` e `uhttpd` em background após 2s — interrompendo a sessão HTTP/ubus do usuário no painel e derrubando eventuais chamadas RPC em andamento.
    5. `L1479` recarrega o firewall pela 2ª vez após `adblock_restore_dns` (`L1464`) já tê-lo recarregado (a exclusão de `firewall.zt_adguard` deveria ocorrer **antes** de `adblock_restore_dns` ou em um único reload).
- **Confronto com upstream:** `opkg remove` sem `--force-removal-of-dependent-packages` protege integridade de dependências (`https://openwrt.org/docs/guide-user/additional-software/opkg`); `adguardhome.init` no OpenWrt 25.12 usa `procd_set_param respawn`.
- **Sugestão:**
  - Problema: flags `adblock_enabled`/`adguard_enabled`/`user_removed` ficam órfãs, `SIGKILL` antes de `stop` e flag destrutiva no `opkg`.
  - Antes (`adblock.sh:L1451-L1476`):
    ```sh
    elif command -v opkg >/dev/null 2>&1; then
        opkg remove adguardhome --force-removal-of-dependent-packages >/dev/null 2>&1 || true
    fi
    ...
    if [ -f /etc/config/equipe_perf ]; then
        uci -q delete equipe_perf.settings.adguard_pass
        uci -q delete equipe_perf.settings.custom_blacklist
        uci -q delete equipe_perf.settings.custom_whitelist
        uci commit equipe_perf
    fi
    ```
  - Depois: parar/desabilitar via `init.d` antes de `killall`; remover `--force-removal-of-dependent-packages`; gravar `equipe_perf.settings.adblock_enabled='0'`, `adguard_enabled='0'`, `equipe_dashboard.adblock.enabled='0'`, `user_removed='1'`; deletar `firewall.zt_adguard` antes do único reload de firewall; evitar reiniciar `uhttpd` se não houve alteração em menus LuCI.
  - Impacto: impede estado fantasma em `doctor.sh`/`adblock_apply_rules`, protege pacotes dependentes e evita desconexão brusca do painel web.

### `adblock_toggle()` (`root/usr/lib/ark/modules/adblock.sh:L1492-L1503`) — Nota: B
- **O que faz e papel arquitetural:** Alterna AdBlock entre ligado (`1|true` -> `adblock_enable "$2" "$3"`) e desligado (`adblock_disable`).
- **Contrato / forma correta de chamar:** `adblock_toggle <1|true|0|false> [mode] [provider]`. Requer `ark_mutation.lock`. Saída: a da função delegada.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1621`), `ark_feature_toggle_internal()` (`ezsetup.sh:L354`: `handle_adblock adblock-toggle "$desired"`).
- **Auditoria de engenharia:** Herda integralmente o deadlock `L5A-P0-04` ao religar `local` via `auto` após um `adblock_disable()`; encaminha apenas `$2` e `$3`, descartando argumentos adicionais se chamado via CLI.
- **Confronto com upstream:** Delegação interna pura.
- **Sugestão:**
  - Problema: não repassa argumentos extras e depende da correção de `adblock_enable`.
  - Antes (`adblock.sh:L1497`): `adblock_enable "$2" "$3"`
  - Depois: `shift; adblock_enable "$@"` (após corrigir `adblock_enable`).
  - Impacto: compatibilidade completa com parâmetros opcionais e restauração do ciclo ligar/desligar.

### `adblock_sso_login()` (`root/usr/lib/ark/modules/adblock.sh:L1505-L1574`) — Nota: D
- **O que faz e papel arquitetural:** Realiza login HTTP `POST /control/login` no AdGuard Home local via `nc`, extrai o cookie `agh_session`, persiste a senha em `equipe_perf.settings.adguard_pass` e devolve o token em JSON para SSO no painel.
- **Contrato / forma correta de chamar:** `adblock_sso_login [user_pass]`. Lê UCI `equipe_perf.settings.adguard_pass` e YAML (`/etc/adguardhome/adguardhome.yaml` ou `/etc/adguardhome.yaml`). Executa sob `ark_mutation.lock` (pois `adblock-sso-login` não está na allowlist readonly de `common.sh:L3465`). Saída: 1 linha JSON, exit `0` ou `1`.
- **Chamadores reais e ordem:** `handle_adblock()` (`adblock.sh:L1581`) <- `src/modules/adblock.js:L184` (`['adblock-sso-login']`) e `L217` (`['adblock-sso-login', pass]`).
- **Auditoria de engenharia:**
  - **Segredo em texto plano exposto na ACL `rpcd` e perda de `chmod 600` (P0 `L5A-P0-01`):** `L1559` grava `equipe_perf.settings.adguard_pass="$user_pass"` em `/etc/config/equipe_perf`. O arquivo `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42` autoriza `read.uci: equipe_perf` (executado pelo `rpcd` como `root`), expondo a senha em texto plano para qualquer leitura UCI da sessão — anulando `chmod 600` (`L1561`). Além disso, qualquer `uci commit equipe_perf` posterior em outro módulo reescreve o arquivo com a `umask` padrão do processo.
  - **`nc` sem timeout bloqueando `ark_mutation.lock`, JSON injection/truncamento UTF-8 e validação frouxa de porta (P1 `L5A-P1-13`):**
    1. `L1550` chama `nc 127.0.0.1 "$web_port"` **sem flag de timeout (`-w 3`)**, enquanto segura `ark_mutation.lock`! Se o AdGuard Home não fechar a conexão TCP ou travar, todas as mutações do roteador ficam travadas até o TTL de 25s.
    2. `L1545` escapa apenas `\` e `"`, omitindo `\r`, `\n`, `\t` e controles (uma senha com quebra de linha gera JSON inválido); `L1547` usa `${#json_body}` para `Content-Length`, que em shells com `UNICODE_SUPPORT` conta caracteres em vez de bytes UTF-8, truncando senhas acentuadas.
    3. `L1519`/`L1522` não validam limite superior `<= 65535` nem rejeitam strings não-numéricas; `L1563` imprime `"$token"` sem `json_escape`; `L1511` usa `pgrep -f` suscetível a falso positivo.
- **Confronto com upstream:**
  - Endpoint `POST /control/login` e cookie `agh_session` conferem com `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/authhttp.go` (`L26`, `L29-L31`, `L130-L135`, `L235`).
  - `curl` já é dependência obrigatória do pacote (`Makefile:L29`, `L48`: `+curl`) e suporta `--max-time`, `--data-binary @-` e `Content-Length` exato em bytes sem risco de travamento de `nc`.
- **Sugestão:**
  - Problema: senha em texto plano em UCI legível via `rpcd`, `nc` sem timeout sob lock global e `Content-Length` frágil com UTF-8.
  - Antes (`adblock.sh:L1545-L1563`):
    ```sh
    esc_pass="$(printf '%s' "$pass" | sed 's/\\/\\\\/g; s/"/\\"/g')"
    json_body="{\"name\":\"admin\",\"password\":\"$esc_pass\"}"
    body_len=${#json_body}
    resp="$(printf "POST /control/login HTTP/1.1\r\n...Content-Length: %d\r\n...\r\n%s" "$web_port" "$body_len" "$json_body" | nc 127.0.0.1 "$web_port" 2>/dev/null)"
    ...
    uci -q set equipe_perf.settings.adguard_pass="$user_pass"
    uci commit equipe_perf
    chmod 600 /etc/config/equipe_perf 2>/dev/null || true
    printf '{"status":"ok","token":"%s"}\n' "$token"
    ```
  - Depois:
    ```sh
    esc_pass="$(json_escape "$pass")"
    json_body="{\"name\":\"admin\",\"password\":\"$esc_pass\"}"
    resp="$(printf '%s' "$json_body" | curl -sS -i --max-time 3 -H 'Content-Type: application/json' --data-binary @- "http://127.0.0.1:${web_port}/control/login" 2>/dev/null || true)"
    ...
    # Persistir credencial em arquivo dedicado 0600 fora do UCI/ACL rpcd:
    ( umask 077 && mkdir -p /etc/ark-router && printf '%s' "$user_pass" > /etc/ark-router/adguard.auth )
    printf '{"status":"ok","token":"%s"}\n' "$(json_escape "$token")"
    ```
  - Impacto: remove credencial do escopo UCI/`rpcd`, corrige `Content-Length` UTF-8, adiciona timeout de 3s impedindo travamento do `ark_mutation.lock` e escapa o token no JSON.

### `handle_adblock()` (`root/usr/lib/ark/modules/adblock.sh:L1576-L1629`) — Nota: B
- **O que faz e papel arquitetural:** Despachante CLI/RPC das 11 ações do módulo AdBlock (`adblock-sso-login`, `adblock-status`, `adblock-enable`, `adblock-configure`, `adblock-blacklist`, `adblock-blacklist-sync`, `adblock-whitelist-sync`, `adblock-whitelist`, `adblock-disable`, `adblock-uninstall`, `adblock-toggle`).
- **Contrato / forma correta de chamar:** `handle_adblock <action> [args...]`. Requer todas as funções de `adblock.sh`. Exit `0` no sucesso ou `1`/`2` em erro.
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L320`, `ezsetup.sh:L354`, auto-execução `adblock.sh:L1632`.
- **Auditoria de engenharia:**
  - `action` (`L1577`) não declarada `local`.
  - `L1594` (`adblock-blacklist`) e `L1608` (`adblock-whitelist`) usam `${3:-__KEEP_EXISTING__}` — se o chamador passar string vazia `""` no 3º argumento para limpar a outra lista, o `:-` converte em `__KEEP_EXISTING__`.
  - Aliases genéricos `sso-login` (`L1580`) e `uninstall` (`L1617`) expostos no topo de `equipe-dashboard-control:L318` podem colidir com comandos futuros de outros módulos.
- **Confronto com upstream:** Dispatcher interno do ARK Router.
- **Sugestão:**
  - Problema: `action` global e `:-` impedindo limpeza via string vazia.
  - Antes (`adblock.sh:L1577`, `L1594`, `L1608`):
    ```sh
    action="$1"
    ...
    adblock_apply_rules "$2" "${3:-__KEEP_EXISTING__}"
    ...
    adblock_apply_rules "${3:-__KEEP_EXISTING__}" "$2"
    ```
  - Depois:
    ```sh
    local action="$1"
    ...
    adblock_apply_rules "$2" "${3-__KEEP_EXISTING__}"
    ...
    adblock_apply_rules "${3-__KEEP_EXISTING__}" "$2"
    ```
  - Impacto: evita vazamento de variável global e permite limpeza explícita de listas via CLI/RPC.

---

## 2. `root/usr/lib/ark/modules/vpn.sh`

- **Funções encontradas: 41 | Funções auditadas: 41/41** (38 funções de topo + 3 funções aninhadas em `wireguard_client_import`: `clean_lines`, `get_val`, `get_all_vals`)
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/vpn.sh`
- **Cabeçalho e carga (`L1-L12`, `L1648-L1650`):** Guarda `_ARK_VPN_SH_LOADED`, carrega `common.sh`, `logging.sh`, `validation.sh` via `ARK_LIB_DIR`; auto-execução via `basename "$0" = "vpn.sh"`.

### `json_text_escape()` (`root/usr/lib/ark/modules/vpn.sh:L13-L15`) — Nota: B
- **O que faz e papel arquitetural:** Escapa texto multilinha vindo de stdin (configs `.conf` e SVG de QR Code) para inserção em string JSON, convertendo `\`, `"`, TAB, CR e quebras de linha `\n`.
- **Contrato / forma correta de chamar:** Filtro de pipe (`cat "$file" | json_text_escape`). Sem argumentos. Saída: string escapada sem newline final em stdout; exit `0`.
- **Chamadores reais e ordem:** `wireguard_peer_add()` (`vpn.sh:L1074`, `L1077`), `wireguard_peer_qr()` (`vpn.sh:L1152`, `L1155`).
- **Auditoria de engenharia:** Não escapa caracteres de controle ASCII `< 0x20` (como `\b`, `\f`, `0x00..0x1f`) exigidos pela RFC 8259 §7; além disso `tr '\r' ' '` converte `\r` em espaço em vez de remover ou escapar `\r`, alterando ligeiramente o conteúdo de `.conf` CRLF; usa 3 forks (`sed | tr | awk`) onde 1 único `awk` bastaria.
- **Confronto com upstream:** RFC 8259 §7 (`https://datatracker.ietf.org/doc/html/rfc8259#section-7`) exige escape de todos os caracteres de controle `U+0000`–`U+001F`.
- **Sugestão:**
  - Problema: 3 processos em pipe, conversão de `\r` em espaço e falta de escape de controles `< 0x20`.
  - Antes (`vpn.sh:L13-L15`):
    ```sh
    json_text_escape() {
        sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g' | tr '\r' ' ' | awk '{ if (NR>1) printf "\\n"; printf "%s", $0 }'
    }
    ```
  - Depois:
    ```sh
    json_text_escape() {
        awk '{ gsub(/\\/, "\\\\"); gsub(/"/, "\\\""); gsub(/\t/, "\\t"); gsub(/\r/, ""); if (NR>1) printf "\\n"; printf "%s", $0 }'
    }
    ```
  - Impacto: reduz forks de 3 para 1, preserva linhas sem espaços espúrios oriundos de `\r`.

### `ark_vpn_lan_cidr()` (`root/usr/lib/ark/modules/vpn.sh:L17-L42`) — Nota: C
- **O que faz e papel arquitetural:** Calcula o CIDR da sub-rede LAN (ex.: `192.168.73.0/24`) usando `ipcalc.sh` ou fallback `awk`, para exibição na UI do ZeroTier (ajuda para rotas gerenciadas).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network.lan.ipaddr` e `network.lan.netmask`. Saída: `<network>/<prefix>` em stdout, exit `0` ou `1`.
- **Chamadores reais e ordem:** `zerotier_status_json()` (`vpn.sh:L311`).
- **Auditoria de engenharia:**
  - **Uso de `eval` sem validação prévia de IP/netmask + vazamento de variáveis globais + cálculo errado para `/25`–`/28` (P0 `L5A-P0-07`):**
    1. `L23` executa `eval "$(ipcalc.sh "$ipaddr" "$netmask" 2>/dev/null)"` sem validar `valid_ipv4 "$ipaddr"` e `valid_ipv4 "$netmask"`. Embora UCI `network` exija escrita autenticada, a ausência de validação antes de `eval` cria vetor de execução arbitrária de shell caso `ipaddr`/`netmask` estejam corrompidos ou adulterados.
    2. `NETWORK`, `PREFIX`, `BROADCAST`, `NETMASK`, `IP` criados pelo `ipcalc.sh` e `prefix` (`L27-L34`) **não** são declarados `local`, vazando para o escopo global do shell.
    3. `L36-L40` (fallback `awk`): para máscaras `255.255.255.128` (`/25`), `.192` (`/26`), `.224` (`/27`) e `.240` (`/28`), o ramo `else` sempre imprime `%s.%s.%s.0` — gerando endereço de rede errado (ex.: `192.168.1.130/25` devolve `192.168.1.0/25` em vez de `192.168.1.128/25`).
- **Confronto com upstream:** `ipcalc.sh` do OpenWrt (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh`) emite pares `CHAVE=VALOR` (`IP=...`, `NETMASK=...`, `BROADCAST=...`, `NETWORK=...`, `PREFIX=...`) que podem ser lidos com `awk -F=` sem `eval`.
- **Sugestão:**
  - Problema: `eval` desnecessário sem validação de IP, vazamento de globais e fallback errado para `/25`–`/28`.
  - Antes (`vpn.sh:L18-L25`):
    ```sh
    local ipaddr netmask network
    ipaddr="$(uci -q get network.lan.ipaddr || true)"
    netmask="$(uci -q get network.lan.netmask || printf 255.255.255.0)"
    [ -n "$ipaddr" ] || return 1
    if command -v ipcalc.sh >/dev/null 2>&1; then
        eval "$(ipcalc.sh "$ipaddr" "$netmask" 2>/dev/null)"
        [ -n "$NETWORK" ] && [ -n "$PREFIX" ] && { printf '%s/%s' "$NETWORK" "$PREFIX"; return 0; }
    fi
    ```
  - Depois:
    ```sh
    local ipaddr netmask network prefix calc
    ipaddr="$(uci -q get network.lan.ipaddr || true)"
    ipaddr="${ipaddr%%/*}"
    netmask="$(uci -q get network.lan.netmask || printf 255.255.255.0)"
    valid_ipv4 "$ipaddr" && valid_ipv4 "$netmask" || return 1
    if command -v ipcalc.sh >/dev/null 2>&1; then
        calc="$(ipcalc.sh "$ipaddr" "$netmask" 2>/dev/null | awk -F= '$1=="NETWORK"{n=$2} $1=="PREFIX"{p=$2} END{if(n&&p) printf "%s/%s",n,p}')"
        [ -n "$calc" ] && { printf '%s' "$calc"; return 0; }
    fi
    ```
  - Impacto: elimina `eval`, impede poluição de globais e corrige validação de CIDR.

### `zerotier_device_name()` (`root/usr/lib/ark/modules/vpn.sh:L44-L58`) — Nota: A
- **O que faz e papel arquitetural:** Descobre o nome da interface virtual TUN do ZeroTier (`zt*`) via `zerotier-cli -j listnetworks`, fallback `ip -o link show` e texto `zerotier-cli listnetworks`.
- **Contrato / forma correta de chamar:** Sem argumentos. Saída: nome da interface (ex.: `ztXXXXXXXX`) ou string vazia; exit `0`.
- **Chamadores reais e ordem:** `zerotier_firewall_prepare()` (`vpn.sh:L62`), `zerotier_disable()` (`vpn.sh:L192`).
- **Auditoria de engenharia:** POSIX limpo com `local ztdev`. Limitação menor: retorna apenas `@[0].portDeviceName` (primeira rede), ignorando eventuais múltiplas redes ZeroTier simultâneas.
- **Confronto com upstream:** `zerotier-cli -j listnetworks` retorna array JSON com campo `portDeviceName` (ZeroTier One CLI oficial).
- **Sugestão:**
  - Problema: suporta apenas 1 interface `zt*`.
  - Antes (`vpn.sh:L48`): `jsonfilter -e '@[0].portDeviceName'`
  - Depois: manter para interface primária ou iterar `@[*].portDeviceName` quando múltiplas redes forem suportadas.
  - Impacto: baixo; evita omissão de zona firewall em cenários multi-rede ZeroTier.

### `zerotier_firewall_prepare()` (`root/usr/lib/ark/modules/vpn.sh:L60-L100`) — Nota: C
- **O que faz e papel arquitetural:** Cria/atualiza a zona de firewall `zerotier`, forwarding `zerotier -> lan`, regras de acesso remoto (SSH 22, HTTP/HTTPS 80/443, ICMP) e recarrega o firewall.
- **Contrato / forma correta de chamar:** Sem argumentos. Modifica UCI `network` (remove `network.zerotier`) e `firewall`; recarrega firewall. Deve rodar sob `ark_mutation.lock` (mas é chamada fora do lock por `zerotier_late_bind_uhttpd`!).
- **Chamadores reais e ordem:** `zerotier_late_bind_uhttpd()` (`vpn.sh:L126`), `zerotier_enable()` (`L156`), `zerotier_join_network()` (`L226`), `handle_vpn()` (`L1582`).
- **Auditoria de engenharia:**
  - **Superfície de ataque ampla e sobrescrita destrutiva sem preservação de estado (P1 `L5A-P1-14`):**
    1. `L63-L64` deleta `network.zerotier` e commita `network` sem verificar se era configuração customizada do usuário.
    2. `L69` define `firewall.zerotier.forward=ACCEPT` (em vez de `REJECT`, deixando forwarding livre entre pares e zonas) e `L74-L76` abre `zerotier -> lan` irrestritamente.
    3. `L89` sobrescreve `firewall.zt_http.dest_port='80 443'`, apagando portas HTTP/HTTPS customizadas do usuário.
    4. Quando `$ztdev` está vazio (`L73`, ex.: antes do daemon criar a interface `zt*`), a zona `zerotier` fica sem `device` nem `network` (regra inativa até `zerotier_late_bind_uhttpd` rodar); e `zerotier_disable()` nunca limpa essa zona/regras.
    5. `L95` usa `proto=icmp` (não cobre ICMPv6 se ZeroTier tiver IPv6).
- **Confronto com upstream:** No `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`), uma zona aceita wildcard `device='zt+'` — usar `zt+` cobre imediatamente qualquer interface ZeroTier sem precisar de 3 reloads atrasados de firewall em `zerotier_late_bind_uhttpd`!
- **Sugestão:**
  - Problema: zona fica vazia antes da interface subir, `forward=ACCEPT` permissivo e sobrescrita de `zt_http`.
  - Antes (`vpn.sh:L69-L73`):
    ```sh
    uci -q set firewall.zerotier.forward=ACCEPT
    ...
    uci -q delete firewall.zerotier.device
    [ -n "$ztdev" ] && uci -q add_list "firewall.zerotier.device=$ztdev"
    ```
  - Depois:
    ```sh
    uci -q set firewall.zerotier.forward=REJECT
    ...
    uci -q delete firewall.zerotier.device
    uci -q add_list "firewall.zerotier.device=${ztdev:-zt+}"
    ```
  - Impacto: elimina a necessidade dos 3 reloads de firewall em background de `zerotier_late_bind_uhttpd` e reduz superfície de encaminhamento lateral.

### `zerotier_current_ip()` (`root/usr/lib/ark/modules/vpn.sh:L102-L104`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o primeiro endereço IPv4 atribuído ao nó ZeroTier a partir de `zerotier-cli listnetworks`.
- **Contrato / forma correta de chamar:** Sem argumentos. Saída: IPv4 sem máscara ou vazio; exit `0`.
- **Chamadores reais e ordem:** `zerotier_join_network()` (`vpn.sh:L222`).
- **Auditoria de engenharia:** POSIX válido; ignora redes ZeroTier IPv6-only e não filtra pelo `$netid` recém-ingressado (se houver rede prévia com IP, sai do loop imediatamente).
- **Confronto com upstream:** Formato tabular `zerotier-cli listnetworks` tem lista de IPs CIDR na última coluna; `-j` (`jsonfilter`) seria mais robusto que regex `awk` sobre colunas.
- **Sugestão:**
  - Problema: não filtra por `$netid` e só detecta IPv4.
  - Antes (`vpn.sh:L103`): `zerotier-cli listnetworks 2>/dev/null | awk 'NR>1 ...'`
  - Depois: aceitar `netid="${1:-}"` opcional e filtrar `$3==netid` (ou `zerotier-cli -j listnetworks`).
  - Impacto: evita encerramento precoce do loop de espera em ambientes com mais de uma rede ZeroTier.

### `zerotier_configure_access()` (`root/usr/lib/ark/modules/vpn.sh:L106-L115`) — Nota: C
- **O que faz e papel arquitetural:** Reconfigura `uhttpd` (via `configure_uhttpd_listeners`) e remove restrição `Interface` de todas as seções `dropbear`, reiniciando ambos os daemons para permitir administração via ZeroTier.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`configure_uhttpd_listeners`). Deve rodar sob `ark_mutation.lock`.
- **Chamadores reais e ordem:** `zerotier_bind_uhttpd()` (`vpn.sh:L118`), `zerotier_join_network()` (`vpn.sh:L227`), `handle_vpn()` (`vpn.sh:L1586`).
- **Auditoria de engenharia:**
  - **Destruição de hardening de `uhttpd` e `dropbear` sem preservação de estado (P1 `L5A-P1-14`):**
    1. Chama `configure_uhttpd_listeners()` (`common.sh:L3080-L3089`), que apaga quaisquer portas/listeners customizados de `uhttpd.main` (forçando `0.0.0.0:80/443` e `[::]:80/443`) e seta **`uhttpd.main.rfc1918_filter=0`**, desabilitando a proteção anti-DNS-rebinding do servidor web sem salvar `saved_*`!
    2. `L109-L111` deleta `dropbear.$sec.Interface` de **todas** as instâncias Dropbear (fazendo o SSH escutar em `0.0.0.0`, não apenas `lan` + `zerotier`) sem capturar `saved_dropbear_interface` e sem reverter em `zerotier_disable()`.
- **Confronto com upstream:** Documentação oficial `uhttpd` (`https://openwrt.org/docs/guide-user/services/webserver/uhttpd`): `rfc1918_filter=1` protege LuCI contra ataques de DNS rebinding originados de IPs públicos; desligá-lo globalmente só é necessário se a rede ZeroTier usar faixa não-RFC1918, e jamais deveria ocorrer sem captura de estado prévio.
- **Sugestão:**
  - Problema: destrói listeners customizados do `uhttpd`, desativa `rfc1918_filter` e expõe `dropbear` em todas as interfaces sem salvar estado para reversão.
  - Antes (`vpn.sh:L108-L114`):
    ```sh
    configure_uhttpd_listeners
    for sec in $(uci -q show dropbear 2>/dev/null | grep '=dropbear$' | cut -d. -f2 | cut -d= -f1); do
        uci -q delete "dropbear.$sec.Interface" 2>/dev/null || true
    done
    ```
  - Depois: salvar `saved_uhttpd_rfc1918` e `saved_dropbear_iface` antes de alterar (só desabilitar `rfc1918_filter` se o IP ZeroTier atribuído não for RFC1918), e restaurar em `zerotier_disable()`.
  - Impacto: preserva hardening contra DNS rebinding e isolamento de interface do SSH.

### `zerotier_bind_uhttpd()` (`root/usr/lib/ark/modules/vpn.sh:L117-L119`) — Nota: S
- **O que faz e papel arquitetural:** Alias fino que delega diretamente para `zerotier_configure_access`.
- **Contrato / forma correta de chamar:** Sem argumentos.
- **Chamadores reais e ordem:** Nenhum chamador ativo encontrado via `rg` (mantido por retrocompatibilidade).
- **Auditoria de engenharia:** POSIX limpo, 1 linha de delegação; sem defeitos próprios (herda comportamento de `zerotier_configure_access`).
- **Confronto com upstream:** Não aplicável (alias interno).

### `zerotier_late_bind_uhttpd()` (`root/usr/lib/ark/modules/vpn.sh:L121-L129`) — Nota: C
- **O que faz e papel arquitetural:** Dispara uma subshell em background que dorme 3s, 8s e 15s (total 26s) chamando `zerotier_firewall_prepare` 3 vezes para tentar capturar o nome da interface `zt*` após o daemon subir.
- **Contrato / forma correta de chamar:** Sem argumentos. Executa assincronamente fora de `ark_mutation.lock`! Saída: nenhuma, exit `0`.
- **Chamadores reais e ordem:** `zerotier_enable()` (`vpn.sh:L175`), `zerotier_join_network()` (`vpn.sh:L228`).
- **Auditoria de engenharia:**
  - **Corrida sem lock (`ark_mutation.lock`) e 3 reloads redundantes de firewall (P1 `L5A-P1-14`):** Como o processo pai retorna imediatamente e libera `ark_mutation.lock`, a subshell executa `uci delete network.zerotier; uci commit network; uci commit firewall; /etc/init.d/firewall reload` **3 vezes fora do lock** em `t+3s`, `t+11s` e `t+26s`! Se o usuário desabilitar o ZeroTier ou editar rede/firewall durante esses 26s, a subshell reescreve o firewall e recria a zona `zerotier` por cima das alterações do usuário! Além disso, nunca interrompe o loop mesmo após `$ztdev` já ter sido detectado, e o nome da função (`late_bind_uhttpd`) não corresponde ao que ela faz (só chama `zerotier_firewall_prepare`).
- **Confronto com upstream:** Usando `device='zt+'` na zona `firewall4` (conforme `fw4.uc`), o kernel/nftables casa automaticamente qualquer interface `zt*` assim que aparece, eliminando completamente a necessidade de polling/reloads atrasados.
- **Sugestão:**
  - Problema: mutação UCI/firewall concorrente fora de `ark_mutation.lock` por 26s e 3 reloads desnecessários.
  - Antes (`vpn.sh:L123-L128`):
    ```sh
    (
        for delay in 3 8 15; do
            sleep "$delay"
            zerotier_firewall_prepare >/dev/null 2>&1 || true
        done
    ) >/dev/null 2>&1 &
    ```
  - Depois:
    ```sh
    # Usar device='zt+' sincronicamente em zerotier_firewall_prepare() dispensa reloads atrasados;
    # se ainda precisar de sincronização tardia, validar enabled=1 sob ark_acquire_mutation_lock e sair ao detectar ztdev:
    zerotier_late_bind_uhttpd() {
        return 0
    }
    ```
  - Impacto: elimina corrida de UCI/firewall e 3 reloads de firewall (economizando CPU e evitando micro-quedas de conexões).

### `zerotier_install()` (`root/usr/lib/ark/modules/vpn.sh:L131-L141`) — Nota: B
- **O que faz e papel arquitetural:** Instala o pacote `zerotier` via `apk` ou `opkg` caso `zerotier-cli` não exista e aplica compactação em RAM (`zerotier_ram_compress`) para roteadores de flash <= 16 MB.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`zerotier_ram_compress`) e `ark_mutation.lock`. Exit `0`, `1` ou `3`.
- **Chamadores reais e ordem:** `zerotier_enable()` (`vpn.sh:L145`).
- **Auditoria de engenharia:** Em `L135`/`L137`, não verifica espaço livre em `/overlay` antes de instalar o pacote `zerotier` (que puxa `libstdcpp` e excede facilmente 2 MB em roteadores 16 MB flash; `zerotier_ram_compress` só roda **depois** da instalação, quando o overlay já pode ter lotado e corrompido!). Além disso, em `L135`/`L137`, stdout/stderr de `apk`/`opkg` não são redirecionados — quando chamada por `zerotier_join_network()`, poluem o stdout antes do JSON final (`L235`), quebrando o `JSON.parse()` no frontend!
- **Confronto com upstream:** `apk add` / `opkg install` seguem padrão OpenWrt 25.12/24.10.
- **Sugestão:**
  - Problema: stdout de `apk`/`opkg` corrompe o JSON de `zerotier_join_network`, e falta checagem de espaço em `/overlay`.
  - Antes (`vpn.sh:L134-L138`): `apk update && apk add zerotier` (escrevendo em stdout).
  - Depois: checar espaço livre em `/overlay` (>= 4096 KB) e redirecionar saída do gerenciador de pacotes para `>&2` (`apk update >&2 && apk add zerotier >&2`).
  - Impacto: impede quebra de JSON na UI durante instalação sob demanda e previne esgotamento de `/overlay`.

### `zerotier_enable()` (`root/usr/lib/ark/modules/vpn.sh:L143-L177`) — Nota: D
- **O que faz e papel arquitetural:** Instala/habilita ZeroTier no UCI, prepara firewall, configura autostart, inicia `ark-zerotier-ram` e `/etc/init.d/zerotier`, aguarda até 8s pelo processo `zerotier-one` e dispara `zerotier_late_bind_uhttpd`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`zerotier_ram_compress`, `ark_clear_feature_user_disabled`) e `ark_mutation.lock`. Saída: `ok`, exit `0` ou código de erro de `zerotier_install`.
- **Chamadores reais e ordem:** `zerotier_join_network()` (`vpn.sh:L203`), `handle_vpn()` (`vpn.sh:L1576`), `ark_feature_toggle_internal()` (`ezsetup.sh:L371`). Note: `zerotier_join_network()` chama `zerotier_enable` **sem redirecionar stdout**, fazendo `echo ok` (`L176`) aparecer ANTES do JSON (`L235`), **quebrando o `JSON.parse()` da resposta de `zerotier-join`!!**
- **Auditoria de engenharia:**
  - **Deleção de `zerotier.global` quebrando boot do ZeroTier no OpenWrt 24.10/25.12 (P0 `L5A-P0-08`):** `L147-L151` escolhe a **primeira** seção `=zerotier` e deleta todas as outras! Se `/etc/config/zerotier` tiver `sample_config` (configuração legada de OpenWrt 21.02–23.05) listada antes de `global`, `zerotier_enable` **deleta `zerotier.global`** e habilita apenas `sample_config`. No OpenWrt 24.10/25.12, `/etc/init.d/zerotier` lê exclusivamente `config_get_bool enabled 'global' 'enabled' 0` — portanto o serviço imprime `"disabled in /etc/config/zerotier"` e nunca inicia!
  - **Corrupção do JSON de `zerotier_join_network()` (`L176` + `L203`):** `zerotier_join_network` chama `zerotier_enable || return $?` sem `>/dev/null`, emitindo `ok\n{"network_id":...}` no stdout!
  - **Ordem de parada insegura:** `L167` executa `killall -9 zerotier-one` antes de `/etc/init.d/zerotier restart` (`L168`) — mata o daemon abruptamente antes do `stop_service()` do procd.
- **Confronto com upstream:** OpenWrt 24.10 `zerotier` init (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier`, `L35`, `L42-L45`): `config_get_bool enabled 'global' 'enabled' 0` — nome de seção `'global'` é hardcoded no upstream.
- **Sugestão:**
  - Problema: apaga `zerotier.global` se houver seção legada anterior, e `echo ok` polui stdout de `zerotier_join_network`.
  - Antes (`vpn.sh:L147-L154`):
    ```sh
    sec="$(uci -q show zerotier | grep '=zerotier' | head -n1 | cut -d. -f2 | cut -d= -f1)"
    [ -n "$sec" ] || sec="global"
    for s in $(uci -q show zerotier | grep '=zerotier' | cut -d. -f2 | cut -d= -f1); do
        [ "$s" = "$sec" ] || uci -q delete "zerotier.$s"
    done
    ```
  - Depois:
    ```sh
    # Preferir sempre a seção 'global' exigida pelo OpenWrt 24.10/25.12 (migrando secret se existir em sample_config)
    sec="global"
    if uci -q get zerotier.sample_config >/dev/null 2>&1 && [ -z "$(uci -q get zerotier.global.secret 2>/dev/null)" ]; then
        local old_secret
        old_secret="$(uci -q get zerotier.sample_config.secret 2>/dev/null || true)"
        [ -n "$old_secret" ] && uci -q set "zerotier.global.secret=$old_secret"
    fi
    uci -q set zerotier.global=zerotier
    uci -q set zerotier.global.enabled='1'
    ```
    E em `zerotier_join_network:L203`, chamar `zerotier_enable >/dev/null || return $?`.
  - Impacto: garante compatibilidade de upgrade OpenWrt 23.05 -> 24.10/25.12 sem perder identidade do nó e evita JSON corrompido em `zerotier-join`.

### `zerotier_disable()` (`root/usr/lib/ark/modules/vpn.sh:L179-L195`) — Nota: C
- **O que faz e papel arquitetural:** Desabilita ZeroTier no UCI, para/desabilita init scripts `zerotier` e `ark-zerotier-ram`, remove symlinks `/etc/rc.d/*zerotier*`, envia `killall -9 zerotier-one` e derruba a interface `zt*`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1579`), `ark_feature_toggle_internal()` (`ezsetup.sh:L373`).
- **Auditoria de engenharia:**
  - `L181-L183`: se houver seção legada antes de `global`, desabilita apenas a 1ª seção e deixa `zerotier.global.enabled=1` (e fallback em `L182` é `sample_config` em vez de `global`!).
  - Não grava `equipe_dashboard.zerotier.user_disabled=1` / `enabled=0`.
  - Não desfaz a zona/regras de firewall `zerotier` nem restaura `uhttpd`/`dropbear` modificados por `zerotier_configure_access()`.
  - `L192` chama `zerotier_device_name` **depois** de matar `zerotier-one` (`L189`), quando `zerotier-cli listnetworks` já falha e o daemon já removeu a interface TUN.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier` (`L35`, `L97-L99`): `stop_service()` já remove `/var/lib/zerotier-one` e desliga o processo via `procd`; a opção de controle é `zerotier.global.enabled`.
- **Sugestão:**
  - Problema: pode deixar `zerotier.global.enabled=1`, não grava `user_disabled=1` e consulta `zerotier_device_name` após matar o daemon.
  - Antes (`vpn.sh:L181-L193`): desabilita apenas `head -n1`, fallback `sample_config`.
  - Depois: iterar sobre **todas** as seções `=zerotier` (e garantir `zerotier.global.enabled=0`), capturar `ztdev` antes do `stop`, e setar `equipe_dashboard.zerotier.user_disabled='1'` / `enabled='0'`.
  - Impacto: impede religamento indesejado após reboot e mantém `equipe_dashboard` sincronizado.

### `valid_zerotier_network_id()` (`root/usr/lib/ark/modules/vpn.sh:L197-L197`) — Nota: S
- **O que faz e papel arquitetural:** Valida estritamente se `$1` é um Network ID ZeroTier de 16 caracteres hexadecimais (`^[0-9a-fA-F]{16}$`).
- **Contrato / forma correta de chamar:** `valid_zerotier_network_id <id>`. Exit `0` se válido, `1` caso contrário.
- **Chamadores reais e ordem:** `zerotier_join_network()` (`vpn.sh:L202`), `zerotier_leave_network()` (`vpn.sh:L242`).
- **Auditoria de engenharia:** POSIX puro, seguro contra path traversal e injection em `/var/lib/zerotier-one/networks.d/$netid.conf` e UCI.
- **Confronto com upstream:** Network IDs ZeroTier são inteiros de 64 bits em hexadecimal (16 dígitos hex).

### `zerotier_join_network()` (`root/usr/lib/ark/modules/vpn.sh:L199-L236`) — Nota: C
- **O que faz e papel arquitetural:** Valida o Network ID, habilita ZeroTier, grava a rede em UCI (`join` legado + seção `zerotier.ark=network` 24.10+), reinicia o daemon, aguarda até 15s por IP, aplica firewall/acesso remoto e emite JSON com resultado.
- **Contrato / forma correta de chamar:** `zerotier_join_network <16-hex-netid>`. Requer `zerotier_enable`, `zerotier_current_ip`, `zerotier_firewall_prepare`, `zerotier_configure_access`, `zerotier_late_bind_uhttpd` e `ark_mutation.lock`. Saída: JSON, exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1590`) <- `src/modules/vpn.js:L48` (`['zerotier-join', id]`).
- **Auditoria de engenharia:**
  - **Saída JSON corrompida por `zerotier_enable` (`P1 L5A-P1-19`):** `L203` chama `zerotier_enable || return $?` sem suprimir stdout (`ok\n` impresso por `L176`), produzindo `ok\n{"network_id":"...","message":"..."}` no stdout — qualquer `JSON.parse(r.stdout)` falha (e `src/modules/vpn.js:L48` só tolera porque ignora erro de parse ou trata texto).
  - **Código morto / erro silenciado:** `L229-L234` faz `out="$(zerotier-cli listnetworks 2>&1 || true); rc=0; ... [ "$rc" -eq 0 ] || ...` — `rc` é sempre `0`, descartando falhas reais do `zerotier-cli`.
  - **Duplicação de ação redundante:** `L215-L219` faz `zerotier-cli join` + `touch .../networks.d/$netid.conf` e logo em seguida `/etc/init.d/zerotier restart`, cujo `start_service()` (`zerotier:L48`) executa `rm -rf /var/lib/zerotier-one` e recria tudo a partir do UCI! E `L207` usa seção fixa `zerotier.ark`, sobrescrevendo qualquer rede anterior.
  - **Duplo `zerotier_firewall_prepare` + `zerotier_late_bind_uhttpd`:** Já chamados dentro de `zerotier_enable()` (`L156`, `L175`) e chamados **novamente** em `L226`, `L228` (disparando 6 reloads concorrentes de firewall em background!).
- **Confronto com upstream:** OpenWrt 24.10 `zerotier` init (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier`, `L10-L28`, `L48`, `L65`): `start_service` limpa `/var/lib/zerotier-one` e recria `networks.d/${id}.conf` e `${id}.local.conf` via `config_foreach join_network network`.
- **Sugestão:**
  - Problema: stdout poluído por `ok` antes do JSON, 6 reloads concorrentes de firewall e `rc=0` morto.
  - Antes (`vpn.sh:L203`, `L207-L208`, `L226-L234`):
    ```sh
    zerotier_enable || return $?
    ...
    uci -q set zerotier.ark=network
    uci -q set "zerotier.ark.id=$netid"
    ...
    zerotier_firewall_prepare
    zerotier_configure_access
    zerotier_late_bind_uhttpd
    out="$(zerotier-cli listnetworks 2>&1 || true)"
    rc=0
    ```
  - Depois:
    ```sh
    zerotier_enable >/dev/null || return $?
    ...
    uci -q set "zerotier.net_${netid}=network"
    uci -q set "zerotier.net_${netid}.id=$netid"
    ...
    zerotier_firewall_prepare
    zerotier_configure_access
    if out="$(zerotier-cli listnetworks 2>&1)"; then
        rc=0
    else
        rc=$?
    fi
    ```
  - Impacto: garante JSON válido estrito na RPC `zerotier-join` e elimina tempestade de 6 reloads de firewall.

### `zerotier_leave_network()` (`root/usr/lib/ark/modules/vpn.sh:L238-L254`) — Nota: B
- **O que faz e papel arquitetural:** Remove a rede ZeroTier do UCI (`del_list join`, `delete zerotier.ark`), executa `zerotier-cli leave`, apaga `.conf` e reinicia o serviço.
- **Contrato / forma correta de chamar:** `zerotier_leave_network [16-hex-netid]` (se vazio, lê `equipe_dashboard.zerotier.network_id`). Requer `ark_mutation.lock`. Saída: `ok`, exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1593`) <- `src/modules/vpn.js:L64` (`['zerotier-leave', id]`).
- **Auditoria de engenharia:** `L243-L245` só limpa `join` na 1ª seção `=zerotier` (fallback `sample_config`) e `L246` só apaga `zerotier.ark` — se a rede tiver sido configurada numa seção `config network 'earth'` (padrão de fábrica do pacote `zerotier` no OpenWrt 24.10!) ou outra seção `=network`, a rede permanece ativa após o restart!
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/config/zerotier` (`L21-L30`) define `config network 'earth'` por padrão.
- **Sugestão:**
  - Problema: não remove seções `config network` com `option id "$netid"` cujo nome seja diferente de `ark`.
  - Antes (`vpn.sh:L246`): `uci -q delete zerotier.ark`
  - Depois: iterar sobre todas as seções `=network` em `uci show zerotier` cuja `id` seja igual a `"$netid"` e deletá-las.
  - Impacto: garante saída efetiva de qualquer rede configurada via UCI ou padrão do pacote.

### `zerotier_status_json()` (`root/usr/lib/ark/modules/vpn.sh:L256-L312`) — Nota: B
- **O que faz e papel arquitetural:** Coleta estado do ZeroTier (instalado, processo ativo, status `ONLINE`, `node_id`, `network_id`, status da rede, IP e CIDR da LAN) e imprime 1 linha JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Somente leitura (`*-status` em `common.sh:L3465`). Saída: JSON, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1573`).
- **Auditoria de engenharia:**
  - `L259`: `[ -x /usr/sbin/zerotier-one ] || [ -x /usr/bin/zerotier-one ] || command -v zerotier-cli >/dev/null 2>&1 && installed_zt=true` — em POSIX sh `||` e `&&` associam à esquerda, logo `(A || B || C) && installed_zt=true` funciona conforme pretendido (bom, sem falso positivo).
  - `L284-L294`: lê `identity.secret` e `zerotier.$sec.secret`, mas aplica `cut -d: -f1`, extraindo exclusivamente o Node ID público de 10 hex (não vaza a chave privada secreta que fica após o 2º/3º `:`).
  - `L305`/`L308`: variável `ip` não declarada `local` (vaza para global); `L311` chama `ark_vpn_lan_cidr` (que herda o risco `L5A-P0-07`).
- **Confronto com upstream:** Formato `identity.secret` do ZeroTier (`<10-hex-addr>:<type>:<pubkey>:<privkey>`); `zerotier-cli info` retorna `200 info <node_id> <version> <ONLINE|OFFLINE>`.
- **Sugestão:**
  - Problema: variável `ip` não é `local` e depende de `ark_vpn_lan_cidr` com `eval`.
  - Antes (`vpn.sh:L258`): `local nstatus`
  - Depois: `local nstatus ip` (e corrigir `ark_vpn_lan_cidr`).
  - Impacto: evita vazamento de variável global `ip`.

### `zerotier_autostart_toggle()` (`root/usr/lib/ark/modules/vpn.sh:L314-L337`) — Nota: B
- **O que faz e papel arquitetural:** Habilita ou desabilita inicialização automática no boot de `zerotier` e `ark-zerotier-ram`, gravando `equipe_dashboard.zerotier.autostart`.
- **Contrato / forma correta de chamar:** `zerotier_autostart_toggle <1|true|on|0|false|off>` (default `1`). Requer `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1596`) <- `src/modules/vpn.js:L113` (`['zerotier-autostart-toggle', val]`).
- **Auditoria de engenharia:** Não possui ramo `*)` para valores inválidos (sai silenciosamente com exit `0` sem imprimir `ok` nem erro!). No ramo `0|false|off` não grava `user_disabled`, enquanto no ramo `1|true|on` chama `ark_clear_feature_user_disabled zerotier` (assimetria menor).
- **Confronto com upstream:** Uso padrão de `/etc/init.d/<svc> enable|disable`.
- **Sugestão:**
  - Problema: entrada inválida retorna exit `0` silencioso.
  - Antes (`vpn.sh:L336`): fecha `esac` sem ramo default.
  - Depois: adicionar `*) echo "Valor invalido: $val" >&2; return 2 ;;`.
  - Impacto: feedback claro para chamadores CLI/RPC inválidos.

### `wireguard_status_json()` (`root/usr/lib/ark/modules/vpn.sh:L339-L433`) — Nota: D
- **O que faz e papel arquitetural:** Coleta estado do servidor WireGuard (`wg0`), endpoint IPv4/IPv6, detecção CGNAT e lista de peers com handshake/tráfego de `wg show wg0 dump`, emitindo JSON para a UI.
- **Contrato / forma correta de chamar:** Sem argumentos. Somente leitura (`*-status` em `common.sh:L3465`). Saída: 1 linha JSON, exit `0`.
- **Chamadores reais e ordem:** `wireguard_server_setup()` (`vpn.sh:L887`), `wireguard_enable()` (`L904`), `wireguard_disable()` (`L916`), `wireguard_peer_delete()` (`L1112`), `handle_vpn()` (`L1599`) <- `src/modules/vpn.js:L253`.
- **Auditoria de engenharia:**
  - **Vazamento de `PresharedKey` de todos os peers em `/tmp` world-readable (`0644`) sem `trap` e vulnerável a symlink (P0 `L5A-P0-14`):** `L379-L382` executa `dump_file="/tmp/ark-wg0-dump.$$"` e `wg show wg0 dump 2>/dev/null | tail -n +2 > "$dump_file"`. Conforme `wireguard-tools/src/show.c:L270-L271`, o 2º campo de cada linha de peer do `wg show <if> dump` é a **`PresharedKey` em texto plano**! O arquivo é criado em `/tmp` com `umask` padrão (`0644`, legível por qualquer usuário/serviço), sem `rm -f` / checagem de symlink prévia e sem `trap` (se interrompido antes de `L431`, permanece em `/tmp` com todas as PSKs)!
  - **Validação ausente em `rx_bytes`/`tx_bytes`/`hs` e path check com `$desc`:** `L424` testa `[ -f "/etc/wireguard/clients/$desc.conf" ]` sem checar se `$desc` contém `..` ou `/`; `L427` imprime `%s` para `$rx` e `$tx` e `%d` para `$hs` sem validar que são inteiros (`case ... ''|*[!0-9]*`), podendo gerar JSON inválido.
  - **CGNAT false positive menor (`L367`):** `100.*` marca toda a faixa `100.0.0.0/8` como CGNAT, em vez da RFC 6598 `100.64.0.0/10` (`100.64.*`–`100.127.*`); `wan_ipv6` (`L362`) usa `/inet6 2/` (só `2000::/4`, omitindo `3000::/4` ainda não alocado, ok hoje).
- **Confronto com upstream:** `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/show.c` (`L267-L287`): confirma que `dump_print` imprime `public_key \t preshared_key \t endpoint \t allowed_ips \t latest_handshake \t rx_bytes \t tx_bytes \t persistent_keepalive`. Não há necessidade de gravar arquivo em `/tmp`: manter `wg_dump="$(wg show wg0 dump ...)"` em variável na RAM (como já faz `wireguard_client_status_json` em `L1480`!) evita 100% do vazamento em disco/tmpfs!
- **Sugestão:**
  - Problema: escrita de todas as `PresharedKey` dos peers em `/tmp/ark-wg0-dump.$$` (`0644`, sem `trap`).
  - Antes (`vpn.sh:L379-L407`, `L431`):
    ```sh
    dump_file="/tmp/ark-wg0-dump.$$"
    if $active_wg && command -v wg >/dev/null 2>&1; then
        wg show wg0 dump 2>/dev/null | tail -n +2 > "$dump_file" 2>/dev/null || true
    fi
    ...
    line="$(awk -v k="$pk" '$1==k {print; exit}' "$dump_file" 2>/dev/null || true)"
    ```
  - Depois:
    ```sh
    local wg_dump=""
    if $active_wg && command -v wg >/dev/null 2>&1; then
        # Remover campo 2 (preshared_key) imediatamente e manter apenas em memória (sem arquivo /tmp)
        wg_dump="$(wg show wg0 dump 2>/dev/null | awk 'NR>1 {print $1, $3, $5, $6, $7}')"
    fi
    ...
    if [ -n "$wg_dump" ]; then
        line="$(printf '%s\n' "$wg_dump" | awk -v k="$pk" '$1==k {print; exit}')"
    fi
    ```
    E validar `hs`, `rx`, `tx` como numéricos (`case ... ''|*[!0-9]*`).
  - Impacto: elimina completamente a exposição de `PresharedKey` em `/tmp` e elimina operações de I/O de arquivo a cada polling de status.

### `wireguard_firewall_setup()` (`root/usr/lib/ark/modules/vpn.sh:L435-L598`) — Nota: B
- **O que faz e papel arquitetural:** Cria/atualiza a zona `wireguard` (para `wg0`), forwardings `wireguard <-> lan` e `wireguard -> wan`, regra WAN UDP de entrada na porta do servidor e 4 regras explícitas para a zona `wireguard`.
- **Contrato / forma correta de chamar:** `wireguard_firewall_setup [port=51820] [no_reload=0]`. Requer `ark_mutation.lock`. Saída: nenhuma, exit `0`.
- **Chamadores reais e ordem:** `wireguard_server_setup()` (`vpn.sh:L883`), `wireguard_enable()` (`vpn.sh:L901`).
- **Auditoria de engenharia:**
  - **Configuração de zona excessivamente permissiva e redundante + `masq=1` indesejado (`P1 L5A-P1-20`):**
    1. `L446` seta `firewall.$zg.input=ACCEPT`, tornando redundantes as 4 regras explícitas `L550-L590` (HTTP/HTTPS, SSH, Ping, AdGuard porta `3000` hardcoded mesmo se `web_port` mudar) e induzindo falsa percepção de restrição por porta.
    2. `L449-L450`, `L473-L480` forçam `masq=1` e `masq6=1` na zona `wireguard`. Isso faz SNAT em todo tráfego `lan -> wireguard` (ocultando o IP real do host LAN para os clientes VPN), enquanto o NAT de saída `wireguard -> wan` já é feito pela zona `wan` (`masq=1`).
    3. `L537`/`L543` não validam se `$port` é numérico `1..65535` (depende do chamador).
    4. `L469-L472` deleta `firewall.$zg.device` se existir (pode apagar customização do usuário).
- **Confronto com upstream:** Guia oficial OpenWrt WireGuard Server (`https://openwrt.org/docs/guide-user/services/vpn/wireguard/server`): recomenda associar `wg0` à zona `lan` ou a uma zona dedicada **sem** `masq=1` na zona WireGuard (o mascaramento para internet ocorre na zona `wan`).
- **Sugestão:**
  - Problema: `input=ACCEPT` torna as 4 regras de porta inúteis, `dest_port=3000` hardcoded e `masq=1` na zona `wireguard` mascara tráfego `lan -> wireguard`.
  - Antes (`vpn.sh:L446-L451`, `L473-L480`, `L587`):
    ```sh
    uci -q set "firewall.$zg.input=ACCEPT"
    uci -q set "firewall.$zg.output=ACCEPT"
    uci -q set "firewall.$zg.forward=ACCEPT"
    uci -q set "firewall.$zg.masq=1"
    uci -q set "firewall.$zg.masq6=1"
    uci -q set "firewall.$zg.mtu_fix=1"
    ...
    uci -q set "firewall.$r.dest_port=3000"
    ```
  - Depois:
    ```sh
    # Restringir input para que as regras explícitas de porta tenham efeito real, e remover masq na zona WG
    uci -q set "firewall.$zg.input=REJECT"
    uci -q set "firewall.$zg.output=ACCEPT"
    uci -q set "firewall.$zg.forward=REJECT"
    uci -q set "firewall.$zg.masq=0"
    uci -q set "firewall.$zg.masq6=0"
    uci -q set "firewall.$zg.mtu_fix=1"
    ...
    agh_port="$(awk -F: '/address: [0-9.]*:/ {print $NF; exit}' /etc/adguardhome/adguardhome.yaml 2>/dev/null | tr -cd '0-9')"
    uci -q set "firewall.$r.dest_port=${agh_port:-3000}"
    ```
  - Impacto: firewall coerente com intenção de segurança e preservação do IP de origem em conexões `lan -> wireguard`.

### `wireguard_client_detect_admin_ports()` (`root/usr/lib/ark/modules/vpn.sh:L600-L618`) — Nota: A
- **O que faz e papel arquitetural:** Detecta e deduplica portas TCP de administração (Dropbear + `uhttpd` HTTP/HTTPS + fallback `22 80 443`) para montar a regra de acesso admin no cliente WireGuard.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `dropbear` e `uhttpd`. Saída: lista separada por espaços em stdout, exit `0`.
- **Chamadores reais e ordem:** `wireguard_client_firewall_setup()` (`vpn.sh:L629`), `wireguard_client_access_set()` (`L1251`), `wireguard_client_status_json()` (`L1506`).
- **Auditoria de engenharia:** POSIX limpo com `local`. Detalhe menor (`L610`): sempre adiciona `22 80 443` mesmo se o administrador mudou deliberadamente Dropbear/uHTTPd para portas alternativas (abrindo portas que não são de admin ou não estão escutando).
- **Confronto com upstream:** UCI `dropbear.@dropbear[0].Port` e `uhttpd.main.listen_http`/`listen_https` conferem com OpenWrt 19.07–25.12.
- **Sugestão:**
  - Problema: sempre acrescenta `22 80 443` mesmo quando o admin moveu SSH/LuCI para portas não-padrão.
  - Antes (`vpn.sh:L610`): `for p in $ports 22 80 443; do`
  - Depois: usar `for p in $ports; do` e só cair para `22 80 443` se `$seen` ficar vazio.
  - Impacto: evita exposição de portas não configuradas para administração.

### `wireguard_client_firewall_setup()` (`root/usr/lib/ark/modules/vpn.sh:L620-L749`) — Nota: C
- **O que faz e papel arquitetural:** Configura deterministicamente a zona isolada `wgclient_vpn`, forwarding de saída `lan -> wgclient_vpn` e política de entrada remota conforme `wgclient_access_mode` (`isolated`, `admin`, `ranges`, `full_lan`).
- **Contrato / forma correta de chamar:** `wireguard_client_firewall_setup [no_reload=0]`. Lê UCI `equipe_dashboard.vpn.*`; requer `validation.sh` (`valid_cidr4_or_ipv4`, `valid_cidr6_or_ipv6`) e `ark_mutation.lock`. Saída: nenhuma, exit `0`.
- **Chamadores reais e ordem:** `wireguard_client_access_set()` (`vpn.sh:L1248`), `wireguard_client_import()` (`L1416`), `wireguard_client_toggle()` (`L1522`).
- **Auditoria de engenharia:**
  - **Default inseguro `'admin'` expondo SSH e LuCI para toda a rede do provedor VPN (P1 `L5A-P1-21`):** `L623` (e `wireguard_client_import:L1412`) adota `'admin'` como modo padrão! Ao importar um perfil `.conf` de VPN comercial (Mullvad, ProtonVPN, Surfshark, VPN compartilhada), `L705-L718` abre **SSH (22) e LuCI (80/443)** para qualquer host alcançável pela interface `wgclient`! O princípio de menor privilégio exige default `'isolated'` (`input=REJECT`, `forward=REJECT`).
  - **Glob expansion em `$ranges` (`L722`):** `for item in $(printf '%s' "$ranges" | tr ',;' '  ');` executa sem `set -f` (expande globs `*` se presentes na string antes de chamar `valid_cidr4_or_ipv4`).
  - **ICMPv6 omitido (`L716`):** `wgclient_admin_icmp` usa `proto='icmp'` (apenas IPv4; falta `icmpv6` para túneis IPv6).
  - **POSIX (SC2155):** `L633`, `L658`, `L659` usam `local var="$(...)"`.
- **Confronto com upstream:** `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/rule.uc`): em regras `rule`, `proto='icmp'` só gera `meta l4proto icmp` se `family` for IPv4 ou default; para dual-stack usar `proto='icmp'` com regra adicional `family='ipv6' proto='icmp'` (ou `icmpv6`). No OpenWrt, interfaces de cliente VPN comercial são colocadas na zona `wan` (`input=REJECT`, `forward=REJECT`, `masq=1`), equivalente ao modo `isolated`.
- **Sugestão:**
  - Problema: modo padrão `'admin'` expõe SSH/LuCI ao provedor VPN remoto; globbing em `$ranges`.
  - Antes (`vpn.sh:L623-L627`, `L722`):
    ```sh
    mode="$(uci -q get equipe_dashboard.vpn.wgclient_access_mode 2>/dev/null || printf 'admin')"
    case "$mode" in
        isolated|admin|ranges|full_lan) ;;
        *) mode="admin" ;;
    esac
    ...
    for item in $(printf '%s' "$ranges" | tr ',;' '  '); do
    ```
  - Depois:
    ```sh
    mode="$(uci -q get equipe_dashboard.vpn.wgclient_access_mode 2>/dev/null || printf 'isolated')"
    case "$mode" in
        isolated|admin|ranges|full_lan) ;;
        *) mode="isolated" ;;
    esac
    ...
    set -f
    for item in $(printf '%s' "$ranges" | tr ',;' '  '); do
    ...
    done
    set +f
    ```
  - Impacto: elimina exposição padrão de SSH/LuCI em túneis VPN comerciais e previne glob expansion.

### `wireguard_firewall_cleanup()` (`root/usr/lib/ark/modules/vpn.sh:L751-L850`) — Nota: B
- **O que faz e papel arquitetural:** Remove zonas, forwardings, regras de firewall (`wireguard` e/ou `wgclient_vpn`) e regra `mwan3.wireguard_udp` quando os respectivos túneis (`wg0`/`wgclient`) estão desabilitados ou ausentes.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network`, modifica `firewall` e `mwan3`, recarrega firewall e reinicia `mwan3`. **Deve** rodar sob `ark_mutation.lock` — violado pelos chamadores assíncronos `wireguard_client_toggle` (`L1538`) e `wireguard_client_delete` (`L1562`)!
- **Chamadores reais e ordem:** `wireguard_disable()` (`vpn.sh:L914`), `wireguard_client_toggle()` (`L1538`, em subshell background fora do lock!), `wireguard_client_delete()` (`L1562`, em subshell background fora do lock!).
- **Auditoria de engenharia:**
  - **Corrida quando executada em background sem lock (`L5A-P0-10` / `L5A-P1-22`):** Quando disparada na subshell de `wireguard_client_toggle`/`wireguard_client_delete`, altera e commita `/etc/config/firewall` e `/etc/config/mwan3` fora de `ark_mutation.lock`, podendo apagar a zona recém-criada por um toggle/import subsequente.
  - **POSIX (SC2155):** `L762`, `L770`, `L771`, `L782`, `L806`, `L814`, `L815`, `L826` usam `local var="$(...)"`.
  - **Preservação de estado (`L839-L843`):** Deleta `mwan3.wireguard_udp` sem checar se foi criada pelo ARK ou pelo usuário (e se existir outra interface WireGuard além de `wg0`/`wgclient`, ex.: `ark_clat6`, remove a regra mwan3 dela).
- **Confronto com upstream:** Comportamento UCI/fw4/mwan3 válido, sujeito à corrida de concorrência dos chamadores.
- **Sugestão:**
  - Problema: executada fora de `ark_mutation.lock` em subshells e múltiplas declarações SC2155.
  - Antes (`vpn.sh:L762`, `L770-L771`, `L782`): `local r="$(...)"` e chamada sem lock.
  - Depois: separar `local r; r="$(...)"`, verificar se há outras interfaces `proto='wireguard'`/`'amneziawg'` antes de apagar `mwan3.wireguard_udp`, e executá-la sincronicamente sob `ark_mutation.lock` nos chamadores.
  - Impacto: elimina corrida destrutiva de firewall/mwan3 em operações rápidas de toggle/delete/import.

### `wireguard_server_setup()` (`root/usr/lib/ark/modules/vpn.sh:L852-L888`) — Nota: C
- **O que faz e papel arquitetural:** Gera o par de chaves do servidor em `/etc/wireguard/`, cria a interface `network.wg0` com `proto='wireguard'`, MTU calculado por `ark_optimal_wg_mtu`, configura firewall, sobe `wg0` e retorna `wireguard_status_json`.
- **Contrato / forma correta de chamar:** `wireguard_server_setup [port=51820] [ip=10.14.0.1/24]`. Requer `common.sh` (`ark_optimal_wg_mtu`, `ark_clear_feature_user_disabled`), `wg`, `wireguard_firewall_setup`, `wireguard_status_json` e `ark_mutation.lock`. Saída: JSON de status, exit `0`.
- **Chamadores reais e ordem:** `wireguard_enable()` (`vpn.sh:L893`), `wireguard_peer_add()` (`L950`), `handle_vpn()` (`L1602`).
- **Auditoria de engenharia:**
  - **Ausência de validação de `$ip`, variável `ip` global e falha se `wg` não instalado (`P1 L5A-P1-23`):**
    1. `L855` atribui `ip="${2:-10.14.0.1/24}"` sem declarar `ip` como `local` e **sem validar CIDR (`valid_cidr4_or_ipv4`)** — entrada inválida quebra `network.wg0.addresses`!
    2. `L864-L869`: se `wg` não estiver instalado, `wg genkey` falha e grava arquivo vazio (ou falha `cat`), deixando `network.wg0.private_key=""` sem retornar erro.
    3. `L860-L861`: `mkdir -p /etc/wireguard/clients` seguido de `chmod 700 /etc/wireguard` (mas não aplica `chmod 700 /etc/wireguard/clients` imediatamente).
    4. **Divergência IPv6 com `wireguard_peer_add` (`L5A-P0-09`):** `L876` só configura `addresses="$ip"` (IPv4 `10.14.0.1/24`) e nunca adiciona o endereço ULA IPv6 `fddd:dd40:a110::1/64` que `wireguard_peer_add:L1047` anuncia aos clientes!
    5. `L874` grava `private_key` em `/etc/config/network`, que está listado em `read.uci` de `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42` (padrão OpenWrt para LuCI network, porém exige ciência de que qualquer sessão com leitura da ACL pode ler `network.wg0.private_key` via `ubus call uci get`).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L134-L141`, `L176-L191`): `addresses` é uma `list` (deveria usar `uci delete network.wg0.addresses` + `uci add_list` para suportar IPv4 + IPv6 simultâneos).
- **Sugestão:**
  - Problema: `ip` não validado e global, ausência de checagem de `wg`, e falta de IPv6 em `wg0` coerente com `wireguard_peer_add`.
  - Antes (`vpn.sh:L853-L877`):
    ```sh
    local port privkey wg_mtu
    port="${1:-51820}"
    ip="${2:-10.14.0.1/24}"
    ...
    uci -q set network.wg0.addresses="$ip"
    ```
  - Depois:
    ```sh
    local port ip privkey wg_mtu
    command -v wg >/dev/null 2>&1 || { echo 'wireguard-tools nao instalado' >&2; return 1; }
    port="${1:-51820}"
    ip="${2:-10.14.0.1/24}"
    valid_cidr4_or_ipv4 "$ip" || { echo 'Endereco/CIDR WireGuard invalido' >&2; return 2; }
    ...
    uci -q delete network.wg0.addresses 2>/dev/null || true
    uci -q add_list "network.wg0.addresses=$ip"
    # Adicionar ULA IPv6 somente se peer_add também configurar IPv6 em allowed_ips
    ```
  - Impacto: evita `wg0` quebrado sem binário `wg` ou com CIDR inválido e alinha `list addresses` ao esquema `netifd`.

### `wireguard_enable()` (`root/usr/lib/ark/modules/vpn.sh:L890-L905`) — Nota: B
- **O que faz e papel arquitetural:** Habilita o servidor `wg0` (ou inicializa via `wireguard_server_setup` se ainda não configurado), limpa `user_disabled`, aplica firewall, sobe `wg0` e retorna `wireguard_status_json`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Saída: JSON de status, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1605`) <- `src/modules/vpn.js:L161`.
- **Auditoria de engenharia:** Limpo e respeita `AL-ARK-021` (`ark_clear_feature_user_disabled wireguard` antes de `ifup wg0`). Detalhe menor: sobrescreve `network.wg0.auto='1'` incondicionalmente (mesmo se o usuário desativou autostart via `wireguard-autostart-toggle 0`) e não captura `saved_auto`.
- **Confronto com upstream:** Uso padrão de `uci` + `ifup wg0` (`netifd`).
- **Sugestão:**
  - Problema: força `auto='1'` mesmo quando o usuário desligou explicitamente autostart.
  - Antes (`vpn.sh:L897`): `uci -q set network.wg0.auto='1'`
  - Depois: preservar `network.wg0.auto` se já definido pelo usuário (só setar `'1'` se vazio).
  - Impacto: respeita preferência de autostart no boot.

### `wireguard_disable()` (`root/usr/lib/ark/modules/vpn.sh:L907-L917`) — Nota: B
- **O que faz e papel arquitetural:** Desabilita `network.wg0` (`auto=0`, `disabled=1`), derruba interface (`ifdown`, `ip route flush`, `ip link delete`), limpa firewall via `wireguard_firewall_cleanup` e retorna `wireguard_status_json`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Saída: JSON de status, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1608`) <- `src/modules/vpn.js:L180`.
- **Auditoria de engenharia:** Não grava `equipe_dashboard.wireguard.user_disabled=1` / `enabled=0` (assimetria com `wireguard_enable:L899` que chama `ark_clear_feature_user_disabled wireguard`), e não salva `saved_auto` antes de forçar `auto='0'`.
- **Confronto com upstream:** `ifdown wg0` seguido de `ip link delete` é compatível com `netifd` `proto_wireguard_teardown`.
- **Sugestão:**
  - Problema: não registra `user_disabled=1` em `equipe_dashboard.wireguard`.
  - Antes (`vpn.sh:L908-L910`): altera apenas `network.wg0`.
  - Depois: salvar `saved_auto` e atualizar `equipe_dashboard.wireguard.user_disabled='1'` e `enabled='0'`.
  - Impacto: evita reativação indesejada em rotinas de higiene/drift (`ark_feature_policy_drifted`).

### `wireguard_autostart_toggle()` (`root/usr/lib/ark/modules/vpn.sh:L919-L934`) — Nota: B
- **O que faz e papel arquitetural:** Alterna `network.wg0.auto` entre `1` e `0`.
- **Contrato / forma correta de chamar:** `wireguard_autostart_toggle <1|true|on|0|false|off>` (default `1`). Requer `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1611`) <- `src/modules/vpn.js:L1080`.
- **Auditoria de engenharia:** Não verifica se `network.wg0` existe antes de `uci set network.wg0.auto` (se `wg0` nunca foi criado, cria uma seção órfã/inválida ou falha silenciosamente); não limpa `user_disabled` ao ativar (diferente de `zerotier_autostart_toggle:L319`).
- **Confronto com upstream:** `network.<iface>.auto` é opção booleana padrão do `netifd`.
- **Sugestão:**
  - Problema: grava `network.wg0.auto` sem checar existência de `network.wg0`.
  - Antes (`vpn.sh:L924`): `uci -q set network.wg0.auto='1'`
  - Depois: validar `[ -n "$(uci -q get network.wg0.proto)" ] || { echo 'Servidor WireGuard nao configurado' >&2; return 1; }`.
  - Impacto: evita seção `network.wg0` incompleta no `/etc/config/network`.

### `wireguard_peer_add()` (`root/usr/lib/ark/modules/vpn.sh:L936-L1082`) — Nota: D
- **O que faz e papel arquitetural:** Adiciona um peer cliente ao servidor `wg0`, gera par de chaves + PSK, persiste em UCI e em `/etc/wireguard/clients/<clean_name>.conf`, aplica via `wg set` + `ifup wg0`, gera QR SVG opcional e retorna JSON com `.conf` completo.
- **Contrato / forma correta de chamar:** `wireguard_peer_add <name> [req_ip] [custom_endpoint] [tunnel_mode=full|split]`. Requer `wg`, `validation.sh` (`ipv4_prefix24`), `common.sh` (`ark_optimal_wg_mtu`, `json_escape`), `json_text_escape`, `ark_mutation.lock`. Saída: JSON com `conf` (contendo `PrivateKey` e `PresharedKey`) e `qr_svg`; exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1614`) <- `src/modules/vpn.js:L329` (`['wireguard-peer-add', name, ip, ep, mode]`). Ordem bate.
- **Auditoria de engenharia:**
  - **IPv6 ULA fantasma quebrando tráfego/DNS IPv6 do cliente + falta de validação de `req_ip`/`custom_endpoint` + derrubada de todos os peers ativos via `ifup wg0` + overflow de IP (P0 `L5A-P0-09`):**
    1. **Quebra de IPv6 por cryptokey routing:** `L1047-L1048` escreve no `.conf` do cliente `Address = $client_ip/24, fddd:dd40:a110::$host_num/64` e `DNS = 10.14.0.1, 1.1.1.1, 2606:4700:4700::1111`. Porém `wireguard_server_setup` (`L876`) **não** configura `fddd:dd40:a110::1/64` em `wg0` e `L988`/`L1066` **não** incluem `fddd:dd40:a110::$host_num/128` em `allowed_ips` do servidor! Todo pacote IPv6 enviado pelo cliente (incluindo DNS IPv6) é descartado silenciosamente pelo WireGuard no servidor.
    2. **Ausência de validação de `$req_ip` (`$2`) e `$custom_endpoint` (`$3`):** `L955` aceita qualquer string em `req_ip` sem `valid_ipv4` — se vier `10.14.0.5/24`, `L988` gera `10.14.0.5/24/32` (inválido!) e `L1047` gera `10.14.0.5/24/24`; caracteres arbitrários em `req_ip` ou `custom_endpoint` (embora `L1024-L1025` removam `\r\n `) não são validados quanto a formato IP/hostname/porta.
    3. **Queda de todas as sessões VPN ativas (`L1072`):** após aplicar o peer ao vivo com `wg set wg0 peer ...` (`L1066`/`L1069`), `L1072` executa `ifup wg0`. No OpenWrt 24.10 (`wireguard.sh:L143-L144`), `ifup wg0` executa `ip link del dev wg0 && ip link add dev wg0 type wireguard`, **derrubando todos os clientes já conectados** (anulando o `wg set` ao vivo!).
    4. **Overflow de IP automático (`L956-L970`):** busca `allowed_ips` em TODO `/etc/config/network` (não apenas `wireguard_wg0`), sempre assume sub-rede `10.14.0.*` (ignorando sub-rede configurada em `network.wg0.addresses`), e não verifica `max_host >= 254` (ao passar de 254 gera `10.14.0.255` — broadcast — e `10.14.0.256` inválido!).
    5. **Persistência permanente de chave privada do cliente no servidor (`L1038-L1059`):** armazena `PrivateKey` do cliente em `/etc/wireguard/clients/$clean_name.conf` indefinidamente (com `chmod 600` e `chmod 700 /etc/wireguard/clients` — permissões corretas, porém viola o modelo zero-trust de manter a chave privada apenas no dispositivo do cliente).
    6. **POSIX:** `full_endpoint` (`L1029-L1033`) não declarado `local`; `L945` usa `exit 2` em vez de `return 2`; `L1063` usa `/tmp/ark-wg-psk.$$` sem `trap` (em caso de sinal entre `L1065` e `L1067`, PSK fica em `/tmp`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L143-L144`): confirma que `ifup wg0` destrói e recria o device `wg0`.
  - WireGuard Cryptokey Routing (`https://www.wireguard.com/#cryptokey-routing` / `wg(8)`): qualquer pacote cujo IP de origem não esteja em `AllowedIPs` do peer no servidor é descartado imediatamente.
- **Sugestão:**
  - Problema: IPv6 fantasma sem `allowed_ips`/endereço no servidor, `req_ip` sem validação, overflow >254 e `ifup wg0` derrubando peers conectados.
  - Antes (`vpn.sh:L955-L970`, `L1047-L1048`, `L1066-L1072`):
    ```sh
    client_ip="$req_ip"
    ...
    client_ip="10.14.0.$((max_host + 1))"
    ...
    Address = $client_ip/24, fddd:dd40:a110::$host_num/64
    ...
    wg set wg0 peer "$client_pub" preshared-key "$psk_tmp" allowed-ips "$client_ip/32" 2>/dev/null || true
    ...
    ifup wg0 >/dev/null 2>&1 || true
    ```
  - Depois:
    ```sh
    if [ -n "$req_ip" ]; then
        valid_ipv4 "$req_ip" || { echo 'IP do cliente invalido' >&2; return 2; }
        client_ip="$req_ip"
    else
        # Buscar menor host livre 2..254 na sub-rede de wg0; falhar se esgotado
    fi
    # Só incluir IPv6 no .conf se wg0 tiver prefixo ULA e adicionar fddd:dd40:a110::$host_num/128 ao peer!
    # Se wg0 já estiver UP, atualizar apenas via wg set + ip route replace (sem ifup wg0 que derruba peers!):
    if [ -d /sys/class/net/wg0 ]; then
        wg set wg0 peer "$client_pub" ... allowed-ips "$client_ip/32"
        ip route replace "$client_ip/32" dev wg0 2>/dev/null || true
    else
        ifup wg0 >/dev/null 2>&1 || true
    fi
    ```
  - Impacto: corrige quebra de IPv6 em clientes VPN, impede injeção/corrupção de CIDR, evita queda de conexões ativas ao adicionar peer e elimina overflow >254.

### `wireguard_peer_delete()` (`root/usr/lib/ark/modules/vpn.sh:L1084-L1113`) — Nota: B
- **O que faz e papel arquitetural:** Remove um peer de `network` (por `public_key`, `description` ou nome da seção), apaga `/etc/wireguard/clients/<nm>.conf`, remove o peer ao vivo com `wg set wg0 peer ... remove` + `ifup wg0` e retorna `wireguard_status_json`.
- **Contrato / forma correta de chamar:** `wireguard_peer_delete <public_key|name|section>`. Valida `target` contra `/`, `..` e chars fora de `[A-Za-z0-9_=+.-]` (atenção: **chaves públicas WireGuard em Base64 contêm o caractere `/`!!**). Requer `ark_mutation.lock`. Saída: JSON, exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1617`) <- `src/modules/vpn.js:L401` (`['wireguard-peer-delete', p.public_key]`).
- **Auditoria de engenharia:**
  - **BUG P0 COMPROVADO (`L5A-P0-15`) — Chaves públicas WireGuard contendo `/` são REJEITADAS pela validação de `target` (`L1088-L1090`), tornando ~50% dos peers IMPOSSÍVEIS DE DELETAR pela UI!!**
    - Chaves públicas WireGuard são 32 bytes codificados em Base64 padrão (RFC 4648 §4, alfabeto `A-Z`, `a-z`, `0-9`, `+`, `/`, `=`) de 44 caracteres. A probabilidade de uma chave aleatória de 43 chars Base64 conter ao menos um `/` é `1 - (63/64)^43 ≈ 49,2%`!
    - `src/modules/vpn.js:L401` passa **`p.public_key`** para `wireguard-peer-delete`!
    - `vpn.sh:L1088-L1090` executa:
      ```sh
      case "$target" in
          */*|*..*|*[!A-Za-z0-9_=+.-]*) echo 'Identificador de peer invalido' >&2; exit 2 ;;
      esac
      ```
    - Metade de todos os peers criados no ARK Router têm `/` na `public_key` e retornam **`Identificador de peer invalido` (exit 2)** ao tentar deletar pelo botão da UI! (O mesmo bloqueio ocorre em `wireguard_peer_qr:L1120` caso seja chamado por `public_key`, embora a UI chame `wireguard-peer-qr` com `p.name`).
  - **Derrubada de peers ativos (`L1110`):** chama `ifup wg0` após `wg set wg0 peer "$deleted_pk" remove` (`L1108`), desconectando todos os demais clientes VPN no OpenWrt 24.10.
  - **POSIX:** usa `exit 2` em vez de `return 2`.
- **Confronto com upstream:** RFC 4648 §4 (`https://datatracker.ietf.org/doc/html/rfc4648#section-4`) e `wireguard-tools/src/encoding.c` (`https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/encoding.c`): chaves WireGuard usam Base64 padrão incluindo `+` e `/`.
- **Sugestão:**
  - Problema: filtro `*/*` rejeita ~49,2% das chaves públicas WireGuard válidas passadas pela UI (`src/modules/vpn.js:L401`), impedindo revogação/exclusão de peers!
  - Antes (`vpn.sh:L1088-L1090`, `L1108-L1110`):
    ```sh
    case "$target" in
        */*|*..*|*[!A-Za-z0-9_=+.-]*) echo 'Identificador de peer invalido' >&2; exit 2 ;;
    esac
    ...
    wg set wg0 peer "$deleted_pk" remove 2>/dev/null || true
    ifup wg0 >/dev/null 2>&1 || true
    ```
  - Depois:
    ```sh
    # Aceitar chave pública WireGuard Base64 válida (43 chars [A-Za-z0-9+/] + '=') OU nome/seção seguro sem '/' nem '..'
    if ! printf '%s' "$target" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; then
        case "$target" in
            */*|*..*|*[!A-Za-z0-9_.-]*) echo 'Identificador de peer invalido' >&2; return 2 ;;
        esac
    fi
    ...
    # Remover rota específica do peer e peer no kernel sem ifup wg0 (não derruba demais clientes)
    ```
  - Impacto: corrige bug crítico de revogação de acesso VPN (hoje ~49% dos clientes não podem ser revogados pelo painel!) e evita derrubar peers saudáveis.

### `wireguard_peer_qr()` (`root/usr/lib/ark/modules/vpn.sh:L1115-L1160`) — Nota: C
- **O que faz e papel arquitetural:** Lê `/etc/wireguard/clients/<peer>.conf`, gera QR Code SVG opcional via `qrencode` e devolve JSON contendo `conf` (com `PrivateKey` e `PresharedKey`) e `qr_svg`.
- **Contrato / forma correta de chamar:** `wireguard_peer_qr <name|public_key>`. Somente leitura (`*-qr` em `common.sh:L3465`). Saída: JSON, exit `0`, `1` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1620`) <- `src/modules/vpn.js:L381` (`['wireguard-peer-qr', p.name]`).
- **Auditoria de engenharia:**
  - Mesma falha de validação `L1119-L1124` (`L5A-P0-15`): embora aceite `public_key` em `L1134`, o filtro `*/*` rejeita ~49% das chaves públicas Base64 (mas não quebra a UI atual porque `vpn.js:L381` passa `p.name`).
  - Protege contra symlink (`[ ! -L ]` em `L1128`, `L1139`) — bom!
  - Expõe `PrivateKey` + `PresharedKey` do cliente repetidamente via RPC readonly (`wireguard-peer-qr` não requer confirmação extra), consequência da persistência permanente de `.conf` no servidor.
  - `L1118`/`L1122` usam `exit 2` em vez de `return 2`.
- **Confronto com upstream:** `qrencode -t SVG --svg-path --inline -o -` é sintaxe válida de `libqrencode`; RFC 4648 §4 para Base64 com `/`.
- **Sugestão:**
  - Problema: rejeita chaves públicas com `/` na lookup por chave e usa `exit 2`.
  - Antes (`vpn.sh:L1119-L1124`): bloqueia `*/*` incondicionalmente antes de distinguir `public_key` Base64 de nome de arquivo.
  - Depois: validar Base64 de 44 chars para busca por `public_key` (pulando o lookup direto de arquivo em `L1128` quando for chave Base64!) e trocar `exit 2` por `return 2`.
  - Impacto: permite busca consistente por `public_key` sem reintroduzir path traversal.

### `b64_decode_str()` (`root/usr/lib/ark/modules/vpn.sh:L1162-L1192`) — Nota: C
- **O que faz e papel arquitetural:** Decodifica string Base64 (ou devolve diretamente se já for `.conf` contendo `[Interface]`/`[Peer]`) usando cadeia de fallbacks: `ucode` -> `lua` (com verificação `nixio`) -> `python3` -> `python` -> `base64` -> `openssl`.
- **Contrato / forma correta de chamar:** `b64_decode_str [raw_input]` (se vazio, lê stdin). Saída: texto decodificado em stdout; exit `0` ou `1`.
- **Chamadores reais e ordem:** `wireguard_client_import()` (`vpn.sh:L1279`).
- **Auditoria de engenharia:**
  - **Guardrail `AL-ARK-026` VERIFICADO — RESPEITADO:** `L1181` testa `local ok,nx=pcall(require,"nixio"); if not (ok and nx and nx.bin and nx.bin.b64decode) then os.exit(1) end` antes de usar `lua`, caindo corretamente para `python3`/`base64` em hosts sem `nixio`.
  - **Exposição da `PrivateKey` VPN em `/proc/<pid>/cmdline` + falha silenciosa do `ucode` em Base64 inválido (P1 `L5A-P1-24`):**
    1. `L1179` (`ucode -e ... -- "$clean_b64"`), `L1184` (`python3 -c ... "$clean_b64"`) e `L1186` (`python -c ... "$clean_b64"`) passam o conteúdo inteiro do `.conf` em Base64 (com `PrivateKey` e `PresharedKey`!) como **argumento de linha de comando (`argv`)**, visível em `/proc/<pid>/cmdline`! Passar via **stdin** (`printf '%s' "$clean_b64" | ...`) elimina a exposição em `argv` (além de o chamador `vpn.js:L931` também dever enviar via stdin/arquivo temporário se suportado pelo RPC).
    2. Conforme `ucode/lib.c:L5177-L5180`, `b64dec()` retorna `null` em Base64 inválido. Em `L1179`, `ucode -e 'print(b64dec(ARGV[0]))'` imprime saída vazia/null e retorna **exit `0`**, impedindo fallback e mascarando erro de decodificação!
- **Confronto com upstream:** `https://raw.githubusercontent.com/jow-/ucode/master/lib.c` (`L5050-L5180`): `uc_b64dec` retorna `NULL` em caso de entrada inválida ou padding errado; `ucode` exige verificação explícita `let d = b64dec(...); if (d == null) exit(1);`.
- **Sugestão:**
  - Problema: expõe `.conf` com `PrivateKey` em `/proc/<pid>/cmdline` nos ramos `ucode`/`python`, e `ucode` não valida retorno `null` de `b64dec()`.
  - Antes (`vpn.sh:L1179`, `L1184`):
    ```sh
    if command -v ucode >/dev/null 2>&1 && ucode -e 'print(b64dec(ARGV[0]))' -- "$clean_b64" 2>/dev/null; then
        return 0
    ...
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c "import sys, base64; sys.stdout.write(base64.b64decode(sys.argv[1]).decode('utf-8', errors='replace'))" "$clean_b64"
    ```
  - Depois:
    ```sh
    if command -v ucode >/dev/null 2>&1 && printf '%s' "$clean_b64" | ucode -e 'let fs=require("fs"); let d=b64dec(fs.stdin.read("all")); if (d == null) exit(1); print(d);' 2>/dev/null; then
        return 0
    ...
    elif command -v python3 >/dev/null 2>&1; then
        printf '%s' "$clean_b64" | python3 -c "import sys, base64; sys.stdout.write(base64.b64decode(sys.stdin.read()).decode('utf-8', errors='replace'))"
    ```
  - Impacto: remove exposição de chaves privadas em `/proc/*/cmdline` e trata erros de Base64 corretamente no `ucode`.

### `b64_encode_file()` (`root/usr/lib/ark/modules/vpn.sh:L1194-L1209`) — Nota: A
- **O que faz e papel arquitetural:** Codifica o conteúdo de um arquivo em Base64 usando cadeia `ucode` -> `lua` (com guarda `pcall(require,"nixio")`) -> `python3` -> `python` -> `base64`.
- **Contrato / forma correta de chamar:** `b64_encode_file <file_path>`. Saída: Base64 sem quebras de linha em stdout, exit `0`.
- **Chamadores reais e ordem:** `wireguard_client_conf_get_json()` (`vpn.sh:L1441`).
- **Auditoria de engenharia:**
  - **Guardrail `AL-ARK-026` VERIFICADO — RESPEITADO:** `L1200` checa `pcall(require,"nixio")` antes de `nx.bin.b64encode`.
  - Não passa segredos na `cmdline` (passa apenas o path do arquivo). Detalhe menor: em `L1198`, `if (!c) exit(1)` falha silenciosamente se o arquivo for vazio (já filtrado por `[ -s "$file" ]` em `L1197`); em `L1203`/`L1205`, usa `open(...).read()` sem `with` e sem capturar erro de permissão; se nenhum decodificador existir, retorna `0` silencioso.
- **Confronto com upstream:** `ucode` `fs.readfile` + `b64enc` confere com `github.com/jow-/ucode`.
- **Sugestão:**
  - Problema: sem ramo `else` de erro caso nenhum codificador exista.
  - Antes (`vpn.sh:L1206-L1208`): termina no `elif command -v base64`.
  - Depois: adicionar `elif command -v openssl ...` e `else return 1; fi`.
  - Impacto: erro explícito em ambientes mínimos sem utilitário base64.

### `wireguard_client_validate_ranges()` (`root/usr/lib/ark/modules/vpn.sh:L1211-L1224`) — Nota: B
- **O que faz e papel arquitetural:** Valida e normaliza uma lista de IPs ou faixas CIDR IPv4/IPv6 separadas por vírgula/ponto-e-vírgula/espaço.
- **Contrato / forma correta de chamar:** `wireguard_client_validate_ranges <raw_ranges>`. Requer `validation.sh` (`valid_cidr4_or_ipv4`, `valid_cidr6_or_ipv6`). Saída: lista normalizada separada por `", "` ou mensagem em stderr e `return 1`.
- **Chamadores reais e ordem:** `wireguard_client_access_set()` (`vpn.sh:L1233`, `L1236`), `wireguard_client_import()` (`L1270`, `L1273`).
- **Auditoria de engenharia:** `L1213` faz `for item in $(printf '%s' "$raw" | tr ',;' '  ');` sem `set -f` — se o usuário enviar `*` ou `/*`, o shell faz glob expansion no filesystem antes de `valid_cidr4_or_ipv4` rejeitar os caminhos expandidos (vazando inclusive nomes de arquivos do diretório atual na mensagem de erro `echo "IP ou faixa CIDR invalida: $item" >&2` em `L1218`!).
- **Confronto com upstream:** POSIX `set -f` (noglob) é padrão obrigatório em iterações de strings não confiáveis.
- **Sugestão:**
  - Problema: glob expansion em `$raw` antes da validação vaza nomes de arquivos do diretório atual em stderr.
  - Antes (`vpn.sh:L1213`): `for item in $(printf '%s' "$raw" | tr ',;' '  '); do`
  - Depois: envolver o loop com `set -f` ... `set +f` (garantindo `set +f` antes do `return 1`).
  - Impacto: bloqueia informação/DoS via glob expansion em entrada vinda da UI.

### `wireguard_client_access_set()` (`root/usr/lib/ark/modules/vpn.sh:L1226-L1252`) — Nota: B
- **O que faz e papel arquitetural:** Valida e persiste a política de acesso remoto do túnel cliente (`wgclient_access_mode` e `wgclient_allowed_ranges`), reaplica o firewall de `wgclient` se configurado e devolve JSON.
- **Contrato / forma correta de chamar:** `wireguard_client_access_set [mode=admin] [raw_ranges]`. Requer `wireguard_client_validate_ranges`, `wireguard_client_firewall_setup`, `wireguard_client_detect_admin_ports`, `ark_mutation.lock`. Saída: JSON, exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1626`) <- `src/modules/vpn.js:L552` (`['wireguard-client-access-set', selMode, selRanges]`).
- **Auditoria de engenharia:** Boa validação de modo e faixas e respeito a `UCI_CONFIG_DIR`/`ARK_ROOT` (`L1239`). Pontos de melhoria: default em `L1227` é `admin` em vez de `isolated` (`L5A-P1-21`); `L1230`, `L1233`, `L1234`, `L1236` usam `exit 2` em vez de `return 2`.
- **Confronto com upstream:** Padrão UCI/firewall4.
- **Sugestão:**
  - Problema: default `admin` permissivo e `exit 2` encerrando o processo inteiro.
  - Antes (`vpn.sh:L1227-L1237`):
    ```sh
    local mode="${1:-admin}" raw_ranges="${2:-}" clean_ranges=""
    case "$mode" in
        isolated|admin|ranges|full_lan) ;;
        *) echo "Modo de acesso VPN invalido: $mode" >&2; exit 2 ;;
    esac
    if [ "$mode" = "ranges" ]; then
        clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || exit 2
        [ -n "$clean_ranges" ] || { echo "Informe pelo menos um IP ou faixa CIDR valida ..." >&2; exit 2; }
    elif [ -n "$raw_ranges" ]; then
        clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || exit 2
    fi
    ```
  - Depois:
    ```sh
    local mode="${1:-isolated}" raw_ranges="${2:-}" clean_ranges=""
    case "$mode" in
        isolated|admin|ranges|full_lan) ;;
        *) echo "Modo de acesso VPN invalido: $mode" >&2; return 2 ;;
    esac
    if [ "$mode" = "ranges" ]; then
        clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || return 2
        [ -n "$clean_ranges" ] || { echo "Informe pelo menos um IP ou faixa CIDR valida" >&2; return 2; }
    elif [ -n "$raw_ranges" ]; then
        clean_ranges="$(wireguard_client_validate_ranges "$raw_ranges")" || return 2
    fi
    ```
  - Impacto: menor privilégio por padrão e melhor composabilidade shell.

### `wireguard_client_import()` (`root/usr/lib/ark/modules/vpn.sh:L1254-L1436`) — Nota: D
- **O que faz e papel arquitetural:** Decodifica um `.conf` WireGuard/AmneziaWG em Base64, extrai parâmetros `[Interface]`/`[Peer]` e anti-DPI (`Jc..H4`), grava `network.wgclient` + peer + `/etc/wireguard/wgclient.conf`, configura política de firewall e agenda reload de firewall + `ifup wgclient` + `ark-wireguard-wan-sync` em background.
- **Contrato / forma correta de chamar:** `wireguard_client_import <b64_or_conf> [access_mode] [allowed_ranges]`. Requer `b64_decode_str`, `wireguard_client_validate_ranges`, `wireguard_client_firewall_setup`, `ark_optimal_wg_mtu` e `ark_mutation.lock`. Saída: `ok`, exit `0` ou `2`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1623`) <- `src/modules/vpn.js:L931` (`['wireguard-client-import', b64, chosenMode, chosenRanges]`).
- **Auditoria de engenharia:**
  - **Falha crítica de detecção AmneziaWG + ausência de validação dos campos do `.conf` + corrida fora de `ark_mutation.lock` (P0 `L5A-P0-10`):**
    1. **Detecção quebrada de AmneziaWG (`L1319-L1328`):** `[ -f /lib/netifd/proto/amneziawg.sh ] || [ -x /usr/bin/awg ]` é **SEMPRE verdadeiro** porque o próprio `luci-app-ark-router` instala `/lib/netifd/proto/amneziawg.sh`! Sem `kmod-amneziawg`, `awg` nem `amneziawg-go`, `proto_client` vira `"amneziawg"`, e `amneziawg.sh` falha ao passar `Jc`/`S1`/`H1` ao `/usr/bin/wg setconf` (`L5A-P0-13`). Além disso `L1319` ignora `S2`, `H2..H4`, `Jmin`, `Jmax`, `S3`, `S4`, `I1..I5`.
    2. **Sem validação dos valores extraídos do `.conf` + glob expansion (`L1292-L1402`):** `privkey`, `pubkey`, `preshared_key`, `ep_host`, `ep_port`, `keepalive`, `awg_*`, `Address`, `DNS`, `AllowedIPs` não são validados (nem contra formato Base64 44 chars, nem `valid_cidr4_or_ipv4`/`valid_cidr6_or_ipv6`, nem porta `1..65535`). Em `L1375`, `L1379`, `L1396`, `for a in $(get_all_vals ...)` executa sem `set -f` (glob expansion sobre conteúdo do `.conf`!). Se um `.conf` tiver `Endpoint = 2001:db8::1` sem colchetes, `L1339-L1341` (`*:*`) corta no último `:` transformando em `ep_host=2001:db8:` e `ep_port=1`!
    3. **Corrida assíncrona fora de `ark_mutation.lock` (`L1431-L1435`):** imprime `ok` e retorna liberando `ark_mutation.lock`, enquanto a subshell em background ainda roda `/etc/init.d/firewall reload`, `/sbin/ifup wgclient` e `ark-wireguard-wan-sync`. Se outro comando (`wireguard-client-toggle`/`delete`) chegar em seguida, executam em corrida destrutiva.
    4. **Poluição de namespace global por funções aninhadas (`L1282-L1290`):** `clean_lines`, `get_val`, `get_all_vals` ficam definidas globalmente mesmo após o retorno de `wireguard_client_import`.
    5. **Default de acesso `'admin'` (`L1412`, `L5A-P1-21`):** se `in_mode` não for passado e não existir valor prévio, expõe SSH/LuCI para a rede VPN.
    6. **Arquivo temporário sem `trap` (`L1277-L1280`):** se o processo receber sinal entre `L1279` e `L1423`, `/tmp/ark_wg_client.$$.conf` (com `PrivateKey`) permanece em `/tmp` (embora criado com `umask 077`).
    7. **`listen_port='51821'` fixo (`L1358`):** porta local fixa desnecessária para cliente WireGuard (pode colidir com outro túnel ou facilitar fingerprinting).
- **Confronto com upstream:**
  - `netifd/interface.c` (`https://raw.githubusercontent.com/openwrt/netifd/master/interface.c`, `L63`, `L96`): confirma que `network.wgclient.dns` é suportado nativamente pelo `netifd` (sem falso positivo).
  - `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L7-L11`): protocolo `amneziawg` exige `/usr/bin/awg` executável + (`kmod-amneziawg` ou `amneziawg-go`).
- **Sugestão:**
  - Problema: ativa `proto=amneziawg` sem `awg`/módulo instalados, não valida chaves/CIDRs/endpoints, sofre globbing e executa `ifup`/firewall fora de `ark_mutation.lock`.
  - Antes (`vpn.sh:L1324-L1328`, `L1375-L1399`, `L1431-L1435`):
    ```sh
    if [ "$is_awg" -eq 1 ]; then
        if [ -f /lib/netifd/proto/amneziawg.sh ] || [ -x /usr/bin/awg ]; then
            proto_client="amneziawg"
        fi
    fi
    ...
    for a in $(get_all_vals 'Address'); do
        uci -q add_list network.wgclient.addresses="$a"
    done
    ```
  - Depois:
    ```sh
    if [ "$is_awg" -eq 1 ]; then
        if [ -x /usr/bin/awg ] && { [ -e /sys/module/amneziawg ] || modprobe -n amneziawg >/dev/null 2>&1 || command -v amneziawg-go >/dev/null 2>&1; }; then
            proto_client="amneziawg"
        else
            rm -f "$tmp_conf" 2>/dev/null
            echo 'Config AmneziaWG requer amneziawg-tools (/usr/bin/awg) e kmod-amneziawg ou amneziawg-go.' >&2
            return 2
        fi
    fi
    # Validar privkey/pubkey (Base64 44 chars), ep_port (1..65535), Address/DNS/AllowedIPs com set -f
    # Definir default wgclient_access_mode='isolated' e usar trap para limpar $tmp_conf
    ```
  - Impacto: evita interface `wgclient` permanentemente quebrada para configs AmneziaWG sem suporte, bloqueia injeção/globbing a partir de `.conf` malformado e elimina corridas de firewall/netifd.

### `clean_lines()` (`root/usr/lib/ark/modules/vpn.sh:L1282-L1284`) — Nota: B
- **O que faz e papel arquitetural:** Helper aninhado dentro de `wireguard_client_import()` que remove espaços nas extremidades, linhas de comentário (`#`/`;`) e `\r` de `$tmp_conf`.
- **Contrato / forma correta de chamar:** Sem argumentos; depende da variável `tmp_conf` do escopo dinâmico de `wireguard_client_import()`.
- **Chamadores reais e ordem:** `get_val()` (`vpn.sh:L1286`), `get_all_vals()` (`L1289`).
- **Auditoria de engenharia:** Em POSIX sh, funções definidas dentro de funções são **globais** — `clean_lines` vaza para o escopo global após o retorno de `wireguard_client_import()` e falha se chamada fora dele (pois `$tmp_conf` não existirá). Também não remove comentários inline após valores (ex.: `MTU = 1420 # comment`).
- **Confronto com upstream:** `wireguard-tools` (`https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/config.c`) trata `#` como comentário.
- **Sugestão:**
  - Problema: vazamento de função global e acoplamento implícito a `$tmp_conf`.
  - Antes (`vpn.sh:L1282-L1284`): função aninhada `clean_lines()` lendo `$tmp_conf` implícito.
  - Depois: mover para função de topo com prefixo `_ark_wg_conf_clean_lines()` recebendo `"$1"` como caminho do arquivo.
  - Impacto: respeita governança `ark_*`, elimina poluição global e facilita teste unitário isolado.

### `get_val()` (`root/usr/lib/ark/modules/vpn.sh:L1285-L1287`) — Nota: C
- **O que faz e papel arquitetural:** Helper aninhado em `wireguard_client_import()` que extrai o primeiro valor correspondente à chave `$1` em `$tmp_conf` (case-insensitive).
- **Contrato / forma correta de chamar:** `get_val <key_name>`. Depende de `clean_lines` e `$tmp_conf`.
- **Chamadores reais e ordem:** `wireguard_client_import()` (`vpn.sh:L1292-L1316`).
- **Auditoria de engenharia:**
  - Função global vazada (aninhada) com nome genérico `get_val`.
  - Usa `sed -E "s/^${1}[[:space:]]*=[[:space:]]*//I"` — o modificador `I` funciona no BusyBox `sed` (`editors/sed.c:L497-L500`, verificado), mas falha em BSD `sed` (macOS em testes locais) e não isola seções `[Interface]` vs `[Peer]` (se um `.conf` tiver múltiplos `[Peer]`, lê apenas o 1º valor globalmente).
- **Confronto com upstream:** BusyBox `sed.c` (`https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c`, `L497-L500`) confirma suporte a `I` no OpenWrt; porém POSIX estrito não define flag `I` em `sed`.
- **Sugestão:**
  - Problema: função global com nome genérico, não POSIX (`sed .../I`) e sem escopo de seção INI.
  - Antes (`vpn.sh:L1285-L1287`): `clean_lines | grep -iE "^${1}[[:space:]]*=" | head -n 1 | sed -E "s/^${1}[[:space:]]*=[[:space:]]*//I"`
  - Depois: promover para `_ark_wg_conf_get_val()` usando `awk -F=` com `tolower($1)` e rastreamento de seção `[Interface]`/`[Peer]`.
  - Impacto: 100% POSIX/portável (OpenWrt e macOS), 1 fork em vez de 4, e sem ambiguidade entre seções.

### `get_all_vals()` (`root/usr/lib/ark/modules/vpn.sh:L1288-L1290`) — Nota: C
- **O que faz e papel arquitetural:** Helper aninhado em `wireguard_client_import()` que extrai todos os valores separados por vírgula de todas as ocorrências da chave `$1` em `$tmp_conf` (usado para `Address`, `DNS`, `AllowedIPs`).
- **Contrato / forma correta de chamar:** `get_all_vals <key_name>`. Depende de `clean_lines` e `$tmp_conf`.
- **Chamadores reais e ordem:** `wireguard_client_import()` (`vpn.sh:L1375`, `L1379`, `L1396`).
- **Auditoria de engenharia:** Mesmos problemas de `get_val()` (função global vazada, `sed .../I` não-POSIX, 6 processos em pipe). Além disso, em arquivos `.conf` com múltiplos blocos `[Peer]`, concatena todos os `AllowedIPs` de todos os peers no único peer importado (misturando rotas de peers diferentes).
- **Confronto com upstream:** `https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c` (`L497-L500`).
- **Sugestão:**
  - Problema: vazamento global, 6 forks, `sed .../I` não-POSIX e mescla indevida de múltiplos `[Peer]`.
  - Antes (`vpn.sh:L1288-L1290`): pipeline de 6 processos com `sed .../I`.
  - Depois: promover para `_ark_wg_conf_get_all_vals()` em `awk` restringindo `Address`/`DNS` a `[Interface]` e `AllowedIPs` ao primeiro `[Peer]`.
  - Impacto: correção semântica para `.conf` multi-peer e portabilidade POSIX.

### `wireguard_client_conf_get_json()` (`root/usr/lib/ark/modules/vpn.sh:L1438-L1444`) — Nota: B
- **O que faz e papel arquitetural:** Lê `/etc/wireguard/wgclient.conf` (se arquivo regular e não symlink), codifica em Base64 via `b64_encode_file` e devolve JSON `{"ok":true,"conf_b64":"..."}`.
- **Contrato / forma correta de chamar:** Sem argumentos. Respeita `ARK_ROOT`. Somente leitura (`common.sh:L3465`). Saída: JSON, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1629`) <- `src/modules/vpn.js:L455` (chamado apenas quando `isEditing` é `true`).
- **Auditoria de engenharia:**
  - Valida `[ ! -L "$wg_conf" ]` (proteção contra symlink) e respeita `ARK_ROOT` — bom!
  - Ponto de atenção de segurança: expõe a `PrivateKey` e `PresharedKey` completas do cliente VPN (em Base64) via RPC `readonly` (sem reautenticação e sem máscara); se `b64_encode_file` falhar ou retornar caracteres inesperados, `$conf_b64` é impresso sem `json_escape` (Base64 válido não tem aspas/barras invertidas, mas `json_escape` é defensivo).
- **Confronto com upstream:** Prática recomendada em UIs de VPN (inclusive `luci-proto-wireguard`) é não devolver chaves privadas em texto/Base64 na abertura da tela de edição sem ação explícita do usuário ou mascarar a `PrivateKey` mantendo-a se não alterada.
- **Sugestão:**
  - Problema: devolve `PrivateKey` integral em toda abertura do modal de edição.
  - Antes (`vpn.sh:L1441-L1443`): devolve `wgclient.conf` integral com `PrivateKey`.
  - Depois: redigir `PrivateKey = <PRESERVED>` no retorno de edição (ou exigir confirmação explícita para exportação), restaurando a chave armazenada no backend se o campo não for substituído.
  - Impacto: reduz exposição de chave privada no navegador/memória JS e em logs de rede/proxy.

### `wireguard_client_status_json()` (`root/usr/lib/ark/modules/vpn.sh:L1446-L1512`) — Nota: C
- **O que faz e papel arquitetural:** Coleta estado completo do cliente WireGuard/AmneziaWG (`wgclient`), parâmetros anti-DPI, estatísticas de handshake/tráfego, modo de acesso e portas admin, emitindo 1 linha JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Respeita `ARK_ROOT` apenas em `L1502`. Somente leitura (`*-status` em `common.sh:L3465`). Saída: JSON, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1632`) <- `src/modules/vpn.js:L453`.
- **Auditoria de engenharia:**
  - **Falha de leitura de status quando `awg` está instalado mas `wgclient` usa `proto='wireguard'` (P1 `L5A-P1-25`):** `L1477-L1479` faz `wg_tool="wg"; [ -x /usr/bin/awg ] && wg_tool="awg"`. Se o pacote `amneziawg-tools` (`/usr/bin/awg`) estiver instalado no roteador, mas a interface `wgclient` usar `proto='wireguard'` (módulo de kernel `wireguard`, família Generic Netlink `"wireguard"`), **`awg show wgclient dump`** consulta a família Generic Netlink `"amneziawg"` e **falha**, fazendo a UI reportar `online:false`, `rx_bytes:0`, `tx_bytes:0` mesmo com o túnel conectado!
  - **Falta de escape JSON e validação numérica:** `L1511` imprime `"proto":"%s"` com `$cur_proto` sem `json_escape`; `L1490-L1492` não validam se `hs`, `rx`, `tx` são inteiros antes de `printf %d`/`%s` (`L1508`).
  - **Boa prática observada:** diferentemente de `wireguard_status_json()`, `L1480` mantém `dump` em variável na RAM (não grava `PresharedKey` em `/tmp`!).
- **Confronto com upstream:** `amneziawg-tools` (`https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/uapi/linux/linux/wireguard.h`, `L156`: `#define WG_GENL_NAME "amneziawg"`; usado em `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/ipc-linux.h`, `L41`, `L153`, `L784`): consulta a família Generic Netlink `"amneziawg"`, distinta da família `"wireguard"` do kernel padrão.
- **Sugestão:**
  - Problema: usa `awg` indiscriminadamente mesmo quando `cur_proto="wireguard"`, quebrando telemetria e detecção de `online`.
  - Antes (`vpn.sh:L1477-L1480`, `L1511`):
    ```sh
    wg_tool="wg"
    [ -x /usr/bin/awg ] && wg_tool="awg"
    if $active && command -v "$wg_tool" >/dev/null 2>&1; then
        dump="$("$wg_tool" show wgclient dump 2>/dev/null | tail -n +2 | head -n 1 || true)"
    fi
    ...
    "$cur_proto"
    ```
  - Depois:
    ```sh
    wg_tool="wg"
    if [ "$cur_proto" = "amneziawg" ] && [ -x /usr/bin/awg ]; then
        wg_tool="awg"
    fi
    if $active && command -v "$wg_tool" >/dev/null 2>&1; then
        dump="$("$wg_tool" show wgclient dump 2>/dev/null | tail -n +2 | head -n 1 || true)"
        [ -z "$dump" ] && [ "$wg_tool" = "awg" ] && command -v wg >/dev/null 2>&1 && \
            dump="$(wg show wgclient dump 2>/dev/null | tail -n +2 | head -n 1 || true)"
    fi
    # Validar hs/rx/tx numéricos e usar $(json_escape "$cur_proto")
    ```
  - Impacto: restaura leitura real de handshake e tráfego quando ambos `wg` e `awg` coexistem no roteador.

### `wireguard_client_toggle()` (`root/usr/lib/ark/modules/vpn.sh:L1514-L1541`) — Nota: C
- **O que faz e papel arquitetural:** Liga (`1|on|start`) ou desliga (`else`) o cliente `wgclient` em UCI, configura firewall no ramo ON e agenda `ifup`/`ifdown` + `wireguard_firewall_cleanup` em subshell background.
- **Contrato / forma correta de chamar:** `wireguard_client_toggle <1|on|start|0|off|stop>`. Requer `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1635`) <- `src/modules/vpn.js:L688`.
- **Auditoria de engenharia:**
  - **Corrida assíncrona fora de `ark_mutation.lock` (P1 `L5A-P1-22`):** `L1524-L1528` e `L1534-L1539` rodam `/etc/init.d/firewall reload`, `/sbin/ifup wgclient`, `/sbin/ifdown wgclient`, `ip link delete dev wgclient` e `wireguard_firewall_cleanup` (que commita `firewall` e `mwan3`!) **depois** de imprimir `ok` e liberar `ark_mutation.lock`. Dois cliques rápidos (OFF -> ON) fazem o `ifdown`+`cleanup` atrasado destruir a interface e a zona firewall recém-ativadas!
  - **Preservação de estado:** não verifica se `network.wgclient.proto` existe antes de `uci set network.wgclient.disabled='0'` (`L1519`), nem captura `saved_auto`.
- **Confronto com upstream:** `netifd` `ifup`/`ifdown` e `fw4 reload` são operações não reentrantes em UCI compartilhado.
- **Sugestão:**
  - Problema: mutação de `firewall`/`mwan3` e `ifup`/`ifdown` executam sem lock após retorno da RPC.
  - Antes (`vpn.sh:L1518-L1540`):
    ```sh
    if [ "$des" = "1" ] || [ "$des" = "on" ] || [ "$des" = "start" ]; then
        uci -q set network.wgclient.disabled='0'
        uci -q set network.wgclient.auto='1'
        uci commit network
        wireguard_client_firewall_setup "1"
        echo 'ok'
        (
            /etc/init.d/firewall reload >/dev/null 2>&1 || true
            /sbin/ifup wgclient >/dev/null 2>&1 || true
            /usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 || true
        ) </dev/null >/dev/null 2>&1 &
    else
        uci -q set network.wgclient.disabled='1'
        uci -q set network.wgclient.auto='0'
        uci commit network
        echo 'ok'
        (
            /sbin/ifdown wgclient >/dev/null 2>&1 || true
            ip route flush dev wgclient 2>/dev/null || true
            ip link delete dev wgclient 2>/dev/null || true
            wireguard_firewall_cleanup
        ) </dev/null >/dev/null 2>&1 &
    fi
    ```
  - Depois:
    ```sh
    [ -n "$(uci -q get network.wgclient.proto 2>/dev/null)" ] || { echo 'Cliente WireGuard nao configurado' >&2; return 1; }
    if [ "$des" = "1" ] || [ "$des" = "on" ] || [ "$des" = "start" ]; then
        uci -q set network.wgclient.disabled='0'
        uci -q set network.wgclient.auto='1'
        uci commit network
        wireguard_client_firewall_setup "0"
        /sbin/ifup wgclient >/dev/null 2>&1 || true
        /usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 &
    else
        uci -q set network.wgclient.disabled='1'
        uci -q set network.wgclient.auto='0'
        uci commit network
        /sbin/ifdown wgclient >/dev/null 2>&1 || true
        ip route flush dev wgclient 2>/dev/null || true
        ip link delete dev wgclient 2>/dev/null || true
        wireguard_firewall_cleanup
    fi
    echo 'ok'
    ```
  - Impacto: elimina estado inconsistente após alternâncias rápidas de VPN cliente.

### `wireguard_client_delete()` (`root/usr/lib/ark/modules/vpn.sh:L1543-L1564`) — Nota: C
- **O que faz e papel arquitetural:** Remove a interface `network.wgclient`, suas seções de peer, referência na zona `wan`, o arquivo `/etc/wireguard/wgclient.conf`, e derruba a interface + limpa firewall em background.
- **Contrato / forma correta de chamar:** Sem argumentos. Respeita `ARK_ROOT` apenas em `L1555`. Requer `ark_mutation.lock`. Saída: `ok`, exit `0`.
- **Chamadores reais e ordem:** `handle_vpn()` (`vpn.sh:L1638`) <- `src/modules/vpn.js:L724`.
- **Auditoria de engenharia:**
  - **Corrida assíncrona fora de `ark_mutation.lock` (`L5A-P1-22`):** mesma corrida de `wireguard_client_toggle`: `wireguard_firewall_cleanup` roda na subshell `&` (`L1562`) depois da liberação do lock.
  - **`uci commit firewall` omitido antes do retorno (`L1550-L1556`):** modifica `firewall.$z.network` (removendo `wgclient` da zona `wan`) mas só executa `uci commit network` (`L1556`), deixando alterações pendentes no staging UCI de `firewall` até a subshell assíncrona (ou perdendo-as se `changed=0` em `wireguard_firewall_cleanup`).
- **Confronto com upstream:** Alterações UCI em `firewall` só são aplicadas após `uci commit firewall` + `/etc/init.d/firewall reload`.
- **Sugestão:**
  - Problema: `uci commit firewall` faltando no fluxo síncrono e `wireguard_firewall_cleanup` fora do lock.
  - Antes (`vpn.sh:L1556-L1563`):
    ```sh
    uci commit network
    echo 'ok'
    (
        /sbin/ifdown wgclient >/dev/null 2>&1 || true
        ip route flush dev wgclient 2>/dev/null || true
        ip link delete dev wgclient 2>/dev/null || true
        wireguard_firewall_cleanup
    ) </dev/null >/dev/null 2>&1 &
    ```
  - Depois:
    ```sh
    uci commit network
    uci commit firewall
    /sbin/ifdown wgclient >/dev/null 2>&1 || true
    ip route flush dev wgclient 2>/dev/null || true
    ip link delete dev wgclient 2>/dev/null || true
    wireguard_firewall_cleanup
    echo 'ok'
    ```
  - Impacto: evita staging UCI sujo e corrida com reimportação imediata.

### `handle_vpn()` (`root/usr/lib/ark/modules/vpn.sh:L1568-L1646`) — Nota: A
- **O que faz e papel arquitetural:** Despachante CLI/RPC das 22 ações ZeroTier, WireGuard Server e WireGuard/AmneziaWG Client.
- **Contrato / forma correta de chamar:** `handle_vpn <action> [args...]`. Requer todas as funções de `vpn.sh`. Exit `0` ou código de erro da função chamada (`1` se ação desconhecida).
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L315`, `ezsetup.sh:L371,L373`, auto-execução `vpn.sh:L1649`. Todos os 18 comandos chamados por `src/modules/vpn.js` existem no `case` com argumentos alinhados (exceto o bug interno de rejeição de `/` na `public_key` em `wireguard_peer_delete`).
- **Auditoria de engenharia:** `local action="$1"` declarado corretamente; `L1570` e `L1643` usam `exit 1` (aceitável em dispatcher top-level, mas `return 1` seria mais seguro para callers via `source`, como `ezsetup.sh:L371`).
- **Confronto com upstream:** Dispatcher interno do ARK Router.
- **Sugestão:**
  - Problema: `exit 1` abortaria um caller que invoque `handle_vpn` via `source`.
  - Antes (`vpn.sh:L1570`, `L1643`): `exit 1`.
  - Depois: `return 1` (deixando o `exit $?` para `equipe-dashboard-control` e o bloco `if [ "$(basename "$0")" = "vpn.sh" ]`).
  - Impacto: impede término abrupto de módulos chamadores em erro de ação.

---

## 3. `root/usr/sbin/ark-wireguard-wan-sync`

- **Funções encontradas: 0 | Blocos auditados: 3/3 (script completo + 3 blocos lógicos)**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/sbin/ark-wireguard-wan-sync` (0 correspondências; script procedural de 70 linhas).

### Script completo `ark-wireguard-wan-sync` (`root/usr/sbin/ark-wireguard-wan-sync:L1-L70`) — Nota: C
- **O que faz e papel arquitetural:** Script auxiliar executado em hotplug de WAN e após importação/ativação de `wgclient` para re-resolver endpoints de peers WireGuard/AmneziaWG e forçar o rebind do socket UDP do kernel na rota default ativa.
- **Contrato / forma correta de chamar:** Invocado diretamente (`/usr/sbin/ark-wireguard-wan-sync`), sem argumentos e sem `source`. Usa lock próprio `/tmp/ark_wg_wan_sync.lock`. Exit `0`.
- **Chamadores reais e ordem:** `root/etc/hotplug.d/iface/30-wireguard-wan:L8`, `vpn.sh:L1434` (`wireguard_client_import`), `vpn.sh:L1527` (`wireguard_client_toggle`).

#### Bloco 1: Lock em `/tmp/ark_wg_wan_sync.lock` e pausa (`root/usr/sbin/ark-wireguard-wan-sync:L5-L16`) — Nota: C
- **O que faz e papel arquitetural:** Evita execuções simultâneas via arquivo PID `/tmp/ark_wg_wan_sync.lock`, registra `trap` de remoção e dorme `1` segundo para estabilização da tabela de rotas.
- **Contrato / forma correta de chamar:** Execução inline no topo do script.
- **Chamadores reais e ordem:** Executado em toda invocação de `ark-wireguard-wan-sync`.
- **Auditoria de engenharia:**
  - **Condição de corrida TOCTOU e symlink em `/tmp` (P1 `L5A-P1-15`):** `L6-L12` faz `[ -e "$LOCK" ]` -> lê PID -> `echo "$$" > "$LOCK"`. Em failover multi-WAN ou `ifdown`+`ifup` simultâneos (`wan` + `wan6`), duas instâncias passam juntas pela verificação `[ -e "$LOCK" ]` ou uma sobrescreve o lock da outra; ademais `echo "$$" > "$LOCK"` segue symlink se preexistente em `/tmp` (deveria usar `mkdir` atômico, como `ark_try_lock_dir` em `common.sh:L3480`, ou `flock`).
  - `L16` `sleep 1` fixo: quando disparado por `ifdown`, prende o lock durante `1s+` e pode descartar o disparo subsequente de `ifup` ocorrido 500 ms depois!
- **Confronto com upstream:** `common.sh:L3480-L3500` do próprio projeto já implementa lock atômico via `mkdir` justamente para eliminar TOCTOU de arquivos PID em `/tmp`.
- **Sugestão:**
  - Problema: lock TOCTOU não-atômico vulnerável a corrida e symlink em `/tmp`.
  - Antes (`ark-wireguard-wan-sync:L5-L13`):
    ```sh
    LOCK="/tmp/ark_wg_wan_sync.lock"
    if [ -e "$LOCK" ]; then
        pid="$(cat "$LOCK" 2>/dev/null)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            exit 0
        fi
    fi
    echo "$$" > "$LOCK"
    trap 'rm -f "$LOCK"' EXIT INT TERM
    ```
  - Depois: usar `mkdir /tmp/ark_wg_wan_sync.lock.d` atômico (com gravação de `pid` dentro do diretório e reap de PID morto, reutilizando `ark_try_lock_dir` de `common.sh`) e enfileirar uma re-execução caso novo evento chegue durante o sync.
  - Impacto: elimina corridas em failover rápido e remove vetor de symlink em `/tmp`.

#### Bloco 2: Descoberta de peers UCI e seleção de `wg`/`awg` (`root/usr/sbin/ark-wireguard-wan-sync:L21-L44`) — Nota: B
- **O que faz e papel arquitetural:** Itera sobre todas as seções `=wireguard_<iface>` e `=amneziawg_<iface>` em `/etc/config/network`, extrai `endpoint_host`, `public_key`, `endpoint_port`, deduz o nome da interface e escolhe `awg` ou `wg`.
- **Contrato / forma correta de chamar:** Execução inline no loop principal.
- **Chamadores reais e ordem:** Loop `for s in ...` de `ark-wireguard-wan-sync`.
- **Auditoria de engenharia:**
  - Não verifica `uci -q get "network.$s.disabled"`: tenta atualizar peers explicitamente marcados com `option disabled '1'`!
  - `L21` usa regex `=(wireguard|amneziawg)_[a-zA-Z0-9_]+$` — se uma interface WireGuard tiver hífen no nome (não padrão UCI, mas válido se seção existir), não casa; ok para nomes UCI.
  - `L33`: para seção `amneziawg_*`, se `awg` não existir, cai para `wg`, que falha ao falar com interface `amneziawg`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard_watchdog` (`L28-L36`): verifica explicitamente `config_get_bool disabled "${cfg}" "disabled" 0` e pula peers desabilitados.
- **Sugestão:**
  - Problema: processa peers com `disabled='1'`.
  - Antes (`ark-wireguard-wan-sync:L22-L26`): lê `endpoint_host` e `public_key` sem checar `disabled`.
  - Depois: adicionar `[ "$(uci -q get "network.$s.disabled" 2>/dev/null)" = "1" ] && continue`.
  - Impacto: evita reativar/logar peers desabilitados.

#### Bloco 3: Resolução DNS e `wg set ... endpoint` (`root/usr/sbin/ark-wireguard-wan-sync:L45-L68`) — Nota: C
- **O que faz e papel arquitetural:** Resolve `ep_host` (se hostname) via `nslookup` (sistema e fallback `1.1.1.1`), envolve IPv6 literal em colchetes, aplica `"$wg_cmd" set "$iface" peer "$pubkey" endpoint "${target_ip}:${ep_port}"` e registra em `logger`.
- **Contrato / forma correta de chamar:** Execução inline no loop principal.
- **Chamadores reais e ordem:** Loop principal de `ark-wireguard-wan-sync`.
- **Auditoria de engenharia:**
  - **Quebra total para endpoints IPv6 por DDNS/hostname + falso log de sucesso + falta de validação de `ep_host`/`ep_port` (P1 `L5A-P1-16`):**
    1. `L53` e `L55` filtram a saída do `nslookup` exclusivamente com `grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'` (somente registros `A` IPv4!). Se o servidor WireGuard tiver endpoint DDNS **IPv6-only** (ex.: roteador doméstico atrás de CGNAT, exatamente o cenário promovido por `vpn.sh:L374` e `L1007`!), `resolved` fica vazio e `L57` faz `continue` — **o túnel nunca é ressincronizado!**
    2. `L65-L66`: executa `"$wg_cmd" set ... 2>/dev/null || true` e **sempre** chama `logger -t ark-wireguard "WAN failover re-sync ($wg_cmd): updated ..."` mesmo quando `$wg_cmd set` falhou!
    3. `L53`/`L55` passam `"$ep_host"` diretamente ao `nslookup` sem validar que não começa com `-` nem conter caracteres inválidos.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard_watchdog` (`L58`) executa diretamente `wg set ${iface} peer ${public_key} endpoint "${endpoint_host}:${endpoint_port}"`, delegando a resolução dual-stack (A + AAAA via `getaddrinfo()`) ao próprio `wg`!
- **Sugestão:**
  - Problema: descarta registros `AAAA` em endpoints DDNS IPv6-only e loga sucesso falso quando `wg set` falha.
  - Antes (`ark-wireguard-wan-sync:L52-L67`):
    ```sh
    *[a-zA-Z]*)
        resolved="$(nslookup "$ep_host" 2>/dev/null | awk 'NR>2 && /^Address[ 0-9]*:/{print $NF}' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | grep -v '^127\.' | head -n1)"
        ...
    if command -v "$wg_cmd" >/dev/null 2>&1; then
        "$wg_cmd" set "$iface" peer "$pubkey" endpoint "${target_ip}:${ep_port}" 2>/dev/null || true
        logger -t ark-wireguard "WAN failover re-sync ($wg_cmd): updated $iface peer $pubkey -> ${target_ip}:${ep_port}"
    fi
    ```
  - Depois: passar `"${target_ip}:${ep_port}"` diretamente a `"$wg_cmd" set` (resolvendo A e AAAA via `getaddrinfo()` nativo, com fallback `nslookup` aceitando também IPv6 quando DNS local falhar) e só registrar `"updated"` no `if "$wg_cmd" set ...; then` (logando falha no `else`).
  - Impacto: restaura reconexão automática para servidores WireGuard IPv6/CGNAT e elimina falsos positivos nos logs.

---

## 4. `root/etc/hotplug.d/iface/30-wireguard-wan`

- **Funções encontradas: 0 | Blocos auditados: 1/1 (script completo)**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/iface/30-wireguard-wan` (0 correspondências; script hotplug de 12 linhas).

### Script hotplug `30-wireguard-wan` (`root/etc/hotplug.d/iface/30-wireguard-wan:L1-L12`) — Nota: C
- **O que faz e papel arquitetural:** Handler de hotplug `iface` do `netifd` que dispara `/usr/sbin/ark-wireguard-wan-sync` em background quando ocorre `ifup` ou `ifdown` em interfaces `wan*` ou `pppoe-wan*`.
- **Contrato / forma correta de chamar:** Invocado via `source` pelo `/sbin/hotplug-call iface` com variáveis de ambiente `ACTION`, `INTERFACE`, `DEVICE`. Não deve chamar `exit` (correto: não chama `exit`). Permissão verificada em Git: `100755` (e `Makefile:L79` aplica `0755`).
- **Chamadores reais e ordem:** `netifd` -> `/sbin/hotplug-call iface` em ordem alfabética (executa após `15-mwan3` e `20-firewall`).
- **Auditoria de engenharia:**
  - **Omissão de `ifupdate` + padrão morto `pppoe-wan*` + omissão de WANs secundárias (P1 `L5A-P1-17`):**
    1. `L5` só trata `ifup|ifdown`, **omitindo `ifupdate`**. No `netifd`, renovação de lease DHCP com mudança de IP/gateway ou troca de prefixo IPv6 dispara `ACTION="ifupdate"`, nunca `ifup` — deixando o túnel WireGuard apontando para o IP/rota antigo!
    2. `L7` testa `case "$INTERFACE" in wan*|pppoe-wan*)`. No hotplug `iface`, `$INTERFACE` é o nome lógico UCI (`wan`, `wan6`, `wan1`, `wwan`, `lte`, `starlink`, `tethering`), enquanto `pppoe-wan` é `$DEVICE`! Logo `pppoe-wan*` nunca casa em `$INTERFACE`, e WANs alternativas (`wwan*`, `lte*`, `modem*`, `starlink*`) ficam totalmente sem ressincronização no failover!
    3. Em single-WAN, disparar no `ifdown` trava `/tmp/ark_wg_wan_sync.lock` durante o `sleep 1` enquanto a rota está fora, fazendo o evento `ifup` imediato ser **descartado** pelo lock!
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c` (`L34-L38`, `L64`): define os eventos `ifdown`, `ifup`, `ifup-failed`, `ifupdate`.
  - Documentação oficial de hotplug OpenWrt (`https://openwrt.org/docs/guide-user/base-system/hotplug`): `$INTERFACE` é o nome lógico da interface UCI e `$DEVICE` é o dispositivo L3 (ex.: `pppoe-wan`).
- **Sugestão:**
  - Problema: perde eventos `ifupdate`, ignora WANs não nomeadas `wan*` e `pppoe-wan*` é morto em `$INTERFACE`.
  - Antes (`30-wireguard-wan:L4-L12`):
    ```sh
    case "$ACTION" in
        ifup|ifdown)
            case "$INTERFACE" in
                wan*|pppoe-wan*)
                    /usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 &
                    ;;
            esac
            ;;
    esac
    ```
  - Depois:
    ```sh
    case "$ACTION" in
        ifup|ifupdate|ifdown)
            case "$INTERFACE" in
                wan*|wwan*|lte*|modem*|starlink*|tethering*)
                    /usr/sbin/ark-wireguard-wan-sync >/dev/null 2>&1 &
                    ;;
            esac
            ;;
    esac
    ```
    (Combinado com lock que re-agenda se chegar `ifup` logo após `ifdown`, ou checando zona firewall `wan` via `uci`.)
  - Impacto: garante ressincronização de WireGuard em mudanças de IP DHCP/IPv6 (`ifupdate`) e em failovers para 4G/5G/Starlink/WWAN.

---

## 5. `root/lib/netifd/proto/amneziawg.sh`

- **Funções encontradas: 6 | Funções auditadas: 6/6**
- **Comando de contagem:** `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/lib/netifd/proto/amneziawg.sh`
- **Defeito de empacotamento crítico de nível de arquivo (P0 `L5A-P0-11`):**
  - Verificado via `git ls-files -s root/lib/netifd/proto/amneziawg.sh`: modo **`100644`** (sem bit executável `+x`)!
  - Verificado em `Makefile:L77-L80` (`ArkEnsureExecPerms`): **não** inclui `$(1)/lib/netifd/proto/*` no `chmod 0755`!
  - Conforme `netifd/handler.c` (`https://raw.githubusercontent.com/openwrt/netifd/master/handler.c`, `L150-L155`, `L240-L246`), o `netifd` descobre protocolos executando `popen("./amneziawg.sh '' dump", "r")` diretamente (não `sh ./amneziawg.sh`). Sem bit `0755`, falha com `Permission denied` e **o protocolo `amneziawg` nunca é registrado no `netifd`** em builds OpenWrt/SDK via `Makefile`! (Nos scripts `scripts/build-ipk-mac.py:L226` e `scripts/build-apk-mac.py:L209`, o defeito fica mascarado apenas pela heurística genérica `endswith(".sh")`.)
  - Confronto: OpenWrt `wireguard-tools/Makefile` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/Makefile`) usa explicitamente `$(INSTALL_BIN) ./files/wireguard.sh $(1)/lib/netifd/proto/` (`0755`).
- **Topo do arquivo (`L8-L15`, `L239-L241`):** Define `WG=/usr/bin/awg; [ -x "$WG" ] || WG=/usr/bin/wg` (origem do fallback quebrado `L5A-P0-13`), carrega `/lib/functions.sh` e `../netifd-proto.sh`, registra `add_protocol amneziawg`.

### `proto_amneziawg_init_config()` (`root/lib/netifd/proto/amneziawg.sh:L17-L33`) — Nota: D
- **O que faz e papel arquitetural:** Declara ao `netifd` o esquema de opções UCI aceitas para interfaces com `option proto 'amneziawg'`, incluindo os parâmetros anti-DPI `awg_jc..awg_h4`, e seta `available=1` e `no_proto_task=1`.
- **Contrato / forma correta de chamar:** Callback padrão do `netifd-proto.sh` invocado durante `./amneziawg.sh '' dump`. Sem argumentos; define `available` e `no_proto_task` (usados por `netifd-proto.sh`, por isso SC2034 é falso positivo do shellcheck).
- **Chamadores reais e ordem:** `netifd` (`init_proto` -> `add_protocol amneziawg`).
- **Auditoria de engenharia:**
  - **Overflow/rejeição de `awg_h1`..`awg_h4` por tipo `int` (int32 signed) em vez de `string` (P0 `L5A-P0-12`):** `L27-L30` declaram `proto_config_add_int "awg_h1"` .. `"awg_h4"`. Os cabeçalhos mágicos AmneziaWG `H1`–`H4` são inteiros **unsigned de 32 bits (`uint32`: `5..4294967295`)** — metade do espaço aleatório gerado por servidores AmneziaWG excede `INT32_MAX = 2147483647` — e no AmneziaWG 1.5/2.0 aceitam faixas `min-max` (ex.: `100000-200000`)! No `netifd` (`BLOBMSG_TYPE_INT32`), `proto_config_add_int` rejeita/trunca valores `> 2147483647` e faixas `min-max`!
  - Ausência dos parâmetros AmneziaWG 1.5 (`awg_s3`, `awg_s4`, `awg_i1`..`awg_i5`).
- **Confronto com upstream:**
  - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/config.c` (`L517-L522`): `H1`–`H4` são parseados por `u32_range_from_string()` (unsigned 32-bit ou range `min-max`).
  - `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L31-L34`): declara explicitamente `proto_config_add_string "awg_h1"` .. `"awg_h4"` (e `awg_s3`, `awg_s4`, `awg_i1`..`awg_i5`).
- **Sugestão:**
  - Problema: `proto_config_add_int` trunca/falha para `H1..H4 > 2147483647` e faixas `min-max`.
  - Antes (`amneziawg.sh:L27-L30`):
    ```sh
    proto_config_add_int "awg_h1"
    proto_config_add_int "awg_h2"
    proto_config_add_int "awg_h3"
    proto_config_add_int "awg_h4"
    ```
  - Depois:
    ```sh
    proto_config_add_string "awg_h1"
    proto_config_add_string "awg_h2"
    proto_config_add_string "awg_h3"
    proto_config_add_string "awg_h4"
    ```
  - Impacto: corrige compatibilidade com ~50% das configurações AmneziaWG (valores `uint32 > 2^31-1`) e com faixas AmneziaWG 1.5+.

### `proto_amneziawg_is_kernel_mode()` (`root/lib/netifd/proto/amneziawg.sh:L35-L55`) — Nota: D
- **O que faz e papel arquitetural:** Detecta se o túnel deve usar módulo de kernel (`return 0`) ou implementação userspace `amneziawg-go` (`return 1`), tentando `modprobe amneziawg` e caindo em fallback para o módulo `wireguard`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê env opcional `WG_QUICK_USERSPACE_IMPLEMENTATION`. Exit `0` (kernel) ou `1` (userspace).
- **Chamadores reais e ordem:** `proto_amneziawg_setup()` (`amneziawg.sh:L155`), `proto_amneziawg_teardown()` (`L232`).
- **Auditoria de engenharia:**
  - **Fallback quebrado para o módulo `wireguard` padrão (P0 `L5A-P0-13`):** `L43-L49` retorna `0` (kernel mode) quando `/sys/module/wireguard` existe mas `amneziawg` e `amneziawg-go` NÃO existem. O módulo `wireguard` do kernel Linux não implementa os atributos Netlink nem o formato de pacote ofuscado do AmneziaWG (`Jc`/`Jmin`/`Jmax`/`S1`/`S2`/`H1..H4`), fazendo `proto_amneziawg_setup()` falhar logo em seguida no `setconf` (e mesmo sem os parâmetros, o handshake com um servidor AmneziaWG jamais completaria!).
  - Além disso, se nem `amneziawg`, nem `amneziawg-go`, nem `wireguard` existirem, retorna `1` (userspace), levando `proto_amneziawg_setup:L167` a tentar `wireguard-go ... || true` silenciosamente!
- **Confronto com upstream:** `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L55-L73`): exige `kmod-amneziawg` (`/sys/module/amneziawg`) ou `amneziawg-go`; nunca faz fallback silencioso para o módulo `wireguard` incompatível.
- **Sugestão:**
  - Problema: retorna sucesso (kernel mode) com o módulo `wireguard` incompatível, mascarando ausência de `kmod-amneziawg`/`amneziawg-go`.
  - Antes (`amneziawg.sh:L41-L50`): fallback para `/sys/module/wireguard`.
  - Depois: retornar `0` somente se `/sys/module/amneziawg` estiver carregado; retornar `1` somente se `amneziawg-go` existir; caso contrário, logar erro claro, chamar `proto_setup_failed` e retornar erro `2`.
  - Impacto: erro diagnóstico explícito em vez de loop de falhas opacas no `wg setconf`.

### `proto_amneziawg_setup_peer()` (`root/lib/netifd/proto/amneziawg.sh:L57-L106`) — Nota: B
- **O que faz e papel arquitetural:** Callback `config_foreach` que serializa cada peer (`amneziawg_<iface>` ou `wireguard_<iface>`) no arquivo temporário `${wg_cfg}` e registra rotas IPv4/IPv6 no `netifd` quando `route_allowed_ips=1`.
- **Contrato / forma correta de chamar:** `proto_amneziawg_setup_peer <uci_peer_section>`. Depende de `wg_cfg` do escopo de `proto_amneziawg_setup()` e de `config_load network` prévio. Exit `0`.
- **Chamadores reais e ordem:** `proto_amneziawg_setup()` (`amneziawg.sh:L191-L192`).
- **Auditoria de engenharia:**
  - `L82-L85`: se `endpoint_host` em UCI já contiver colchetes (`[2001:db8::1]`), `case "${endpoint_host}" in *:*) endpoint="[${endpoint_host}]"` gera colchetes duplos inválidos `[[2001:db8::1]]:51820` (embora `vpn.sh:L1336` remova colchetes, edição manual/LuCI quebra).
  - `L77`, `L97`: `for allowed_ip in $allowed_ips` sem `set -f` (globbing se UCI contiver `*`).
  - `L98-L103`: espelha exatamente OpenWrt 24.10 `wireguard.sh:L86-L101` (bom).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L26-L103`) e `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L75-L152`): estrutura equivalente.
- **Sugestão:**
  - Problema: colchetes duplos se `endpoint_host` IPv6 já estiver entre `[...]`, e falta `set -f` no loop `allowed_ips`.
  - Antes (`amneziawg.sh:L82-L85`): `*:*) endpoint="[${endpoint_host}]" ;;`
  - Depois: adicionar `\[*\]) endpoint="${endpoint_host}" ;;` antes de `*:*` e proteger `allowed_ips` com `set -f`/`set +f`.
  - Impacto: evita quebra de configuração em endpoints IPv6 editados manualmente.

### `ensure_key_is_generated()` (`root/lib/netifd/proto/amneziawg.sh:L108-L123`) — Nota: A
- **O que faz e papel arquitetural:** Se `network.<iface>.private_key` for a sentinela `"generate"`, gera uma chave privada via `${WG} genkey` sob `umask 077` e grava atomicamente em UCI usando diretório temporário `-t "$ucitmp"`.
- **Contrato / forma correta de chamar:** `ensure_key_is_generated <iface_name>`. Requer `WG` executável. Exit `0`.
- **Chamadores reais e ordem:** `proto_amneziawg_setup()` (`amneziawg.sh:L133`).
- **Auditoria de engenharia:** Melhora em relação ao upstream `wireguard.sh:L109` ao corrigir o bashism `==` para POSIX `=` (`L111`) e declarar `oldmask` como `local` (`L109`)! Ponto menor: se `WG` não existir ou falhar, `[ -n "$private_key" ]` evita gravar vazio, mas não emite log de erro.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L105-L120`).
- **Sugestão:**
  - Problema: falha silenciosa caso `${WG} genkey` falhe.
  - Antes (`amneziawg.sh:L115-L119`): ignora stderr de `genkey` sem logar.
  - Depois: logar via `logger -t amneziawg "error: failed to generate private key"` se `[ -z "$private_key" ]`.
  - Impacto: facilita diagnóstico em falhas de instalação de `amneziawg-tools`.

### `proto_amneziawg_setup()` (`root/lib/netifd/proto/amneziawg.sh:L125-L228`) — Nota: D
- **O que faz e papel arquitetural:** Cria a interface AmneziaWG (kernel ou userspace `amneziawg-go`), monta `${wg_cfg}` com `PrivateKey`, parâmetros anti-DPI e peers, aplica via `${WG} setconf`, registra endereços/prefixos/dependências de rota no `netifd` e envia `proto_send_update`.
- **Contrato / forma correta de chamar:** Callback `netifd` `proto_amneziawg_setup <config>`. Requer `amneziawg-tools` (`/usr/bin/awg`) + (`kmod-amneziawg` ou `amneziawg-go`). Exit `0` ou `1`.
- **Chamadores reais e ordem:** `netifd` (`ifup <iface>`).
- **Auditoria de engenharia:**
  - **Quebra garantida no fallback `/usr/bin/wg` + vazamento de link órfão (P0 `L5A-P0-13`):**
    1. Em `L8-L9`, `WG` cai para `/usr/bin/wg` quando `/usr/bin/awg` não existe. Em `L181-L189`, escreve **incondicionalmente** `Jc = ...`..`H4 = ...` em `${wg_cfg}`, e `L195` executa `/usr/bin/wg setconf "${config}" "${wg_cfg}"`. O `wg` padrão rejeita imediatamente essas chaves (`Line unrecognized`) retornando `WG_RETURN=1`!
    2. No ramo de erro `L199-L203`, chama `proto_setup_failed "${config}"` e `return 1` **sem remover a interface criada em `L160`** (deixando a interface `wgclient` órfã em `/sys/class/net/wgclient`, fazendo `wireguard_client_status_json:L1453` reportar `active: true` para um túnel que falhou ao subir!).
    3. `L160` silencia erro de `ip link add ... || true`, prosseguindo mesmo se nenhuma interface foi criada.
  - **Gravação de `PrivateKey` em `/tmp/wireguard/${config}` e falta de `proto_amneziawg_renew()` (P1 `L5A-P1-18`):**
    1. `L175-L197` grava a chave privada em `/tmp/wireguard/${config}` (embora sob `umask 077`, sem `trap` se interrompido antes de `L197`). No OpenWrt 25.12, `wireguard.sh` migrou para `printf "%b" "$wg_config" | ${WG} syncconf "${config}" /dev/stdin` — evitando arquivo com chave privada em `/tmp` e permitindo `proto_*_renew` sem destruir a interface!
    2. Falta implementar `proto_amneziawg_renew()` (presente no OpenWrt 25.12 `wireguard.sh`).
    3. `L191-L192` carrega tanto `amneziawg_${config}` quanto `wireguard_${config}` (bom para migração).
- **Confronto com upstream:**
  - OpenWrt 25.12 `wireguard.sh` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/wireguard-tools/files/wireguard.sh`, tail): usa `syncconf "${config}" /dev/stdin` (zero arquivo temporário com `PrivateKey`) e implementa `proto_wireguard_renew()`.
  - `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L7-L11`, `L250-L258`): aborta se `/usr/bin/awg` não existe, nunca passa `Jc`/`S1`/`H1` para `/usr/bin/wg`.
- **Sugestão:**
  - Problema: fallback incompatível para `/usr/bin/wg` falha sempre no `setconf`, deixa interface órfã em erro e grava chave em `/tmp` sem `trap`.
  - Antes (`amneziawg.sh:L8-L9`, `L155-L169`, `L195-L203`):
    ```sh
    WG=/usr/bin/awg
    [ -x "$WG" ] || WG=/usr/bin/wg
    ...
    ${WG} setconf "${config}" "${wg_cfg}"
    WG_RETURN=$?
    rm -f "${wg_cfg}"
    if [ ${WG_RETURN} -ne 0 ]; then
        sleep 2
        proto_setup_failed "${config}"
        return 1
    fi
    ```
  - Depois:
    ```sh
    WG=/usr/bin/awg
    if [ ! -x "$WG" ]; then
        logger -t "amneziawg" "error: missing amneziawg-tools (${WG})"
        proto_setup_failed "${config}"
        return 1
    fi
    # Usar trap 'rm -f "${wg_cfg}"' EXIT INT TERM (ou syncconf /dev/stdin se suportado por awg)
    # Em caso de WG_RETURN != 0: limpar ip link del dev "${config}" antes de proto_setup_failed
    ```
  - Impacto: evita interface zumbi reportada como `active:true`, protege chave privada contra vazamento por interrupção e elimina falha opaca de `wg setconf`.

### `proto_amneziawg_teardown()` (`root/lib/netifd/proto/amneziawg.sh:L230-L237`) — Nota: A
- **O que faz e papel arquitetural:** Derruba a interface AmneziaWG no teardown do `netifd`: remove o link via `ip link del dev "${config}"` em modo kernel, ou remove os sockets `/var/run/amneziawg/${config}.sock` e `/var/run/wireguard/${config}.sock` em modo userspace.
- **Contrato / forma correta de chamar:** Callback `netifd` `proto_amneziawg_teardown <config>`. Exit `0`.
- **Chamadores reais e ordem:** `netifd` (`ifdown <iface>`).
- **Auditoria de engenharia:**
  - Conforme verificado no código-fonte de `amneziawg-go` (`ipc/uapi_linux.go:L71-L80`), remover `/var/run/amneziawg/${config}.sock` aciona o watcher `inotify` do daemon userspace, encerrando-o de forma limpa (não é vazamento de daemon).
  - Detalhe menor: se o módulo kernel `amneziawg` foi descarregado após o `setup` ou houve alternância entre kernel e userspace, executar `ip link del dev "${config}"` **e** `rm -f "/var/run/amneziawg/${config}.sock" "/var/run/wireguard/${config}.sock"` incondicionalmente garante limpeza completa em ambos os cenários sem depender de `proto_amneziawg_is_kernel_mode` (que no `teardown` até tentaria `modprobe amneziawg` desnecessariamente!).
- **Confronto com upstream:** `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-go/master/ipc/uapi_linux.go` (`L53-L80`): confirma que `UAPIListen` monitora remoção do socket via `inotify`.
- **Sugestão:**
  - Problema: chama `proto_amneziawg_is_kernel_mode` (disparando `modprobe`) durante o `teardown` e limpa apenas um dos dois modos.
  - Antes (`amneziawg.sh:L232-L236`): ramifica por `proto_amneziawg_is_kernel_mode`.
  - Depois: executar ambos `ip link del dev "${config}" >/dev/null 2>&1 || true` e `rm -f "/var/run/amneziawg/${config}.sock" "/var/run/wireguard/${config}.sock" 2>/dev/null || true`.
  - Impacto: evita `modprobe` desnecessário no shutdown/ifdown e garante limpeza determinística.

---

## Achados da Parte 1

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L5A-P0-01` | P0 | `root/usr/lib/ark/modules/adblock.sh:L108-L121,L1559-L1561`; `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L42` | Senha do AdGuard Home salva em texto plano em `equipe_perf.settings.adguard_pass` (exposta via ACL `rpcd` `read.uci: equipe_perf`) e passada em `--password=` na `cmdline` de `uclient-fetch` (janela pré-`memset` em `uclient-fetch.c:L732-L733`) e `wget` (`L117`, exposição integral em `/proc/*/cmdline`). | `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`L660-L661,L726-L734`) |
| `L5A-P0-02` | P0 | `root/usr/lib/ark/modules/adblock.sh:L295` | Blacklist grava `dhcp.@dnsmasq[0].address='/$d/0.0.0.0'` sem `--local` (`address_as_local=0` no OpenWrt 24.10/25.12): `dnsmasq >= 2.86` encaminha todas as consultas `AAAA` (IPv6) e `HTTPS`/`SVCB` ao upstream, causando bypass total do bloqueio em redes dual-stack. | `https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html` (`-A, --address`); `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` (`L172-L176,L1043`) |
| `L5A-P0-03` | P0 | `root/usr/lib/ark/modules/adblock.sh:L833-L835,L860-L1006`; `src/modules/adblock.js:L827` | Troca de modo Cloud↔Local pela UI chama `adblock-configure` sem iniciar/parar AdGuard Home nem alternar flags `adblock_cloud`/`adguard_enabled`; uso de `${10:-__KEEP_EXISTING__}` e `${12:-__KEEP_EXISTING__}` impede limpar blacklist/whitelist enviando `""`. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init` |
| `L5A-P0-04` | P0 | `root/usr/lib/ark/modules/adblock.sh:L1179-L1205,L1373-L1411` | **Deadlock total na reativação do AdGuard Home local:** `adblock_disable()` seta `adblock_enabled=0`/`adguard_enabled=0` e injeta Circuit Breaker em `/etc/init.d/adguardhome:start_service()`; `adblock_enable()` chama `/etc/init.d/adguardhome restart` (`L1181`) **antes** de setar `adblock_enabled=1`/`adguard_enabled=1` (`L1202-L1205`), falhando sempre após 5s. Viola `AL-ARK-021`. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init` (`L20-L35`) |
| `L5A-P0-05` | P0 | `root/usr/lib/ark/modules/adblock.sh:L1132-L1178` | No OpenWrt 24.10 o pacote `adguardhome` lê `/etc/adguardhome.yaml`, mas `adblock_enable()` cria `/etc/adguardhome/adguardhome.yaml` sem atualizar UCI `adguardhome.config.config` (daemon sobe em wizard sem porta 5335 -> aborta sempre). Além disso grava `filtering_enabled: true` sob `dns:` em vez de `filtering:` e expõe `users: []` em `0.0.0.0:3000`. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init` (`L24,L31`); `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go` (`L131,L148`); `internal/filtering/filtering.go` (`L160`) |
| `L5A-P0-06` | P0 | `root/usr/lib/ark/modules/adblock.sh:L1024-L1052`; `src/modules/adblock.js:L828` | Desalinhamento posicional de argumentos entre UI e `adblock_enable()` no modo Cloud: `parental` recebe `$5` (`safesearch`) em vez de `$4` (`parental`), invertendo seleção de AdGuard Family vs Standard; default local de `zt_access` é `1` (`L1047`) contradizendo `0` (`L1032`,`L832`). | `src/modules/adblock.js:L828` vs `adblock.sh:L1024-L1052` |
| `L5A-P0-07` | P0 | `root/usr/lib/ark/modules/vpn.sh:L17-L42` | `ark_vpn_lan_cidr()` executa `eval "$(ipcalc.sh "$ipaddr" "$netmask")"` sem validar IPv4 previamente, vaza `NETWORK`/`PREFIX`/`prefix` como variáveis globais e calcula endereço de rede incorreto no fallback `awk` para `/25`–`/28`. | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh` |
| `L5A-P0-08` | P0 | `root/usr/lib/ark/modules/vpn.sh:L147-L154,L181-L183` | `zerotier_enable()` apaga todas as seções `=zerotier` exceto a 1ª: se existir `sample_config` (upgrade de OpenWrt <=23.05) antes de `global`, **deleta `zerotier.global`**, impedindo o ZeroTier de subir no OpenWrt 24.10/25.12 (que hardcoda `'global'`). | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier` (`L35,L42-L45`) |
| `L5A-P0-09` | P0 | `root/usr/lib/ark/modules/vpn.sh:L876,L955-L970,L988,L1047-L1048,L1072` | `wireguard_peer_add()` anuncia IPv6 ULA `fddd:dd40:a110::$host_num/64` + DNS IPv6 ao cliente sem configurar IPv6 em `wg0` nem em `allowed_ips` do servidor (drop total de IPv6); não valida `req_ip`/`custom_endpoint`; tem overflow `>254`; chama `ifup wg0` derrubando todos os peers conectados. | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L143-L144`); `https://www.wireguard.com/` |
| `L5A-P0-10` | P0 | `root/usr/lib/ark/modules/vpn.sh:L1254-L1436` | `wireguard_client_import()` marca `proto=amneziawg` sempre que `/lib/netifd/proto/amneziawg.sh` existe (instalado pelo próprio ARK, mesmo sem `awg`/módulo), não valida chaves/CIDRs/endpoints do `.conf`, sofre glob expansion em `Address`/`DNS`/`AllowedIPs`, quebra IPv6 sem colchetes e roda `ifup`/firewall fora de `ark_mutation.lock`. | `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L7-L11`) |
| `L5A-P0-11` | P0 | `root/lib/netifd/proto/amneziawg.sh` (modo Git `100644`); `Makefile:L77-L80` | `amneziawg.sh` não possui permissão executável no Git (`100644`) e está ausente de `ArkEnsureExecPerms` no `Makefile`: `netifd` executa `popen("./amneziawg.sh '' dump")` e falha com `Permission denied`, nunca registrando o protocolo em builds OpenWrt/SDK. | `https://raw.githubusercontent.com/openwrt/netifd/master/handler.c` (`L150-L155,L240-L246`); `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/Makefile` |
| `L5A-P0-12` | P0 | `root/lib/netifd/proto/amneziawg.sh:L27-L30` | `proto_config_add_int` para `awg_h1`–`awg_h4` usa `INT32` com sinal no `netifd`, truncando/rejeitando ~50% dos valores `uint32` (`> 2147483647`) e faixas `min-max` (AmneziaWG 1.5+). Deve ser `proto_config_add_string`. | `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/config.c` (`L517-L522`); `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L31-L34`) |
| `L5A-P0-13` | P0 | `root/lib/netifd/proto/amneziawg.sh:L8-L9,L43-L49,L155-L203` | Fallback para `/usr/bin/wg` e módulo `wireguard` escreve `Jc`/`Jmin`/`S1`/`H1` em `${wg_cfg}` e executa `wg setconf`, que sempre falha com `Line unrecognized`, deixando interface órfã criada em `L160` sem removê-la antes de `proto_setup_failed`. | `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh` (`L7-L11,L55-L73`) |
| `L5A-P0-14` | P0 | `root/usr/lib/ark/modules/vpn.sh:L379-L382,L431` | `wireguard_status_json()` grava `wg show wg0 dump` (campo 2 = `PresharedKey` em texto plano de todos os peers!) em `/tmp/ark-wg0-dump.$$` com `umask` padrão (`0644`, world-readable), sem proteção contra symlink nem `trap` de remoção. | `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/show.c` (`L267-L287`) |
| `L5A-P0-15` | P0 | `root/usr/lib/ark/modules/vpn.sh:L1088-L1090,L1120`; `src/modules/vpn.js:L401` | `wireguard_peer_delete()` rejeita `*/*` no argumento `target`, mas a UI envia `p.public_key` em Base64 (RFC 4648 §4), onde ~49,2% das chaves válidas contêm `/` — tornando quase metade dos peers **impossíveis de excluir/revogar** pelo painel! | `https://datatracker.ietf.org/doc/html/rfc4648#section-4`; `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/encoding.c` (`L11-L33`) |
| `L5A-P1-01` | P1 | `root/usr/lib/ark/modules/adblock.sh:L74-L75,L93` | `rules_count` duplica (2×) por buscar simultaneamente em `/tmp/lib/adguardhome` e `/var/lib/adguardhome` (`/var -> /tmp` no OpenWrt), falha com 1 único `.txt` e recorre a números fabricados (`107575` / `450000`). | OpenWrt `/var -> /tmp` tmpfs layout |
| `L5A-P1-02` | P1 | `root/usr/lib/ark/modules/adblock.sh:L59-L61` | Precedência `\|\|` / `&&` em POSIX sh faz `(user_disabled=1 \|\| !local_installed) && !cloud_active` falhar quando `user_disabled=1` e `cloud_active=true`, reportando `active: true` indevidamente. | POSIX Shell Grammar (`&&` e `\|\|` mesma precedência, associativos à esquerda) |
| `L5A-P1-03` | P1 | `root/usr/lib/ark/modules/adblock.sh:L72,L221-L222` | `adblock_status_json()` ignora `ARK_ROOT` e `/etc/adguardhome.yaml` em `L72` e emite `cloud_provider`, `web_url`, `zt_web_url` e `stat_avg_ms` sem `json_escape`. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init` (`L24`); `https://datatracker.ietf.org/doc/html/rfc8259#section-7` |
| `L5A-P1-04` | P1 | `root/usr/lib/ark/modules/adblock.sh:L276-L281,L298-L307` | `adblock_apply_rules()` apaga todas as regras `dhcp.@dnsmasq[0].server` iniciadas por `/` (destruindo split-DNS do usuário); em modo Cloud + `https-dns-proxy`, `_skip_plain_wl=1` torna toda a whitelist silenciosamente inoperante. | `https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html` (`-S, --server`); `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy` |
| `L5A-P1-05` | P1 | `root/usr/lib/ark/modules/adblock.sh:L243,L263,L286,L298,L357-L386` | Glob expansion sem `set -f` em `raw_blacklist`/`raw_whitelist`/`old_addrs`/`old_servers`, escrita não-atômica em flash de `adguardhome.yaml` (`open('w')`) e corrupção de YAML com comentários `#` ou aspa simples `'` em `user_rules:`. | `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go` (`L145`) |
| `L5A-P1-06` | P1 | `root/usr/lib/ark/modules/adblock.sh:L413-L579,L581-L771` | `adblock_sync_blacklist()` e `adblock_sync_whitelist()` reescrevem `adguardhome.yaml` na flash 2× (a 1ª sem backup nem `--check-config`), reiniciam `adguardhome` e `dnsmasq` 2×, vazam todas as variáveis sem `local` e imprimem `blacklist`/`whitelist` sem `json_escape` no fallback. | `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/options.go` (`L240-L241`) |
| `L5A-P1-07` | P1 | `root/usr/lib/ark/modules/adblock.sh:L773-L819` | `sync_dns_intercept()` fixa `dest_ip="$lan_ip"` (IPv4) sem `family='any'`: consultas DNS IPv6 porta 53 contornam o AdBlock completamente, e trocar o IP da LAN (`network.sh:L1280`) gera blackhole de DNS. | `https://openwrt.org/docs/guide-user/firewall/fw3_configurations/intercept_dns`; `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` (`L3023-L3028`) |
| `L5A-P1-08` | P1 | `root/usr/lib/ark/modules/adblock.sh:L865-L948`; `common.sh:L2884` | `sync_adguard_ipv6` rebaixa `adguardhome.yaml` de `0600` para `0644`; 11 `sed -i` diretos na flash; `sed` em `zt_http` apaga qualquer porta de 4–5 dígitos; `zt_adguard` abre painel mesmo com `users: []`; `$provider`/`$nextdns_id` salvos sem validação. | `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go` (`L113-L187`) |
| `L5A-P1-09` | P1 | `root/usr/lib/ark/modules/adblock.sh:L1081-L1111,L1116,L1226-L1228` | `adblock_enable()` sobrescreve `saved_dns_servers`, `saved_dns_allservers`, `saved_noresolv` e `saved_dhcp_fallback` incondicionalmente (destruindo snapshot original em reativação), não registra `__unset__` nem `saved_dns_intercept`, omite `apk update` e reinicia `dnsmasq` até 3×. | Governança ARK `saved_*` (`10-spec-driven-governance.md`) |
| `L5A-P1-10` | P1 | `root/usr/lib/ark/modules/adblock.sh:L1284-L1286,L1339,L1344,L1365` | `adblock_restore_dns()` injeta defaults fixos (`1.1.1.1 8.8.8.8 1.0.0.1 8.8.4.4`, `allservers=1`, `cachesize=1000`) quando o usuário usava DNS do ISP (violando preservação de estado e mantendo `noresolv=0`), e apaga `dns_intercept` incondicionalmente. | `https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html` (`--server`, `--no-resolv`, `--all-servers`) |
| `L5A-P1-11` | P1 | `root/usr/lib/ark/modules/adblock.sh:L1377-L1386,L1432` | `adblock_disable()` dispara `killall -9`/`pkill -9 -f 'adguardhome'` antes de `/etc/init.d/adguardhome stop` (corrida com `procd` respawn e risco de matar processos inocentes), não grava `user_disabled=1` e faz reload duplo do firewall. | `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init` (`L82`) |
| `L5A-P1-12` | P1 | `root/usr/lib/ark/modules/adblock.sh:L1436-L1487` | `adblock_uninstall()` não zera `adblock_enabled`/`adguard_enabled` nem seta `user_removed=1`, usa `opkg remove --force-removal-of-dependent-packages`, usa `SIGKILL` antes de `stop` e reinicia `rpcd`/`uhttpd` derrubando a sessão web. | `https://openwrt.org/docs/guide-user/additional-software/opkg` |
| `L5A-P1-13` | P1 | `root/usr/lib/ark/modules/adblock.sh:L1545-L1563` | `adblock_sso_login()` chama `nc` sem timeout (`-w`) enquanto segura `ark_mutation.lock`, não escapa `\r`/`\n`/`\t` no JSON, calcula `Content-Length` com `${#json_body}` (quebra com UTF-8) e imprime `$token` sem `json_escape`. | `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/authhttp.go` (`L130-L135`) |
| `L5A-P1-14` | P1 | `root/usr/lib/ark/modules/vpn.sh:L60-L129` | `zerotier_configure_access()` destrói listeners customizados do `uhttpd`, desliga `rfc1918_filter=0` e remove `dropbear.*.Interface` sem `saved_*`; `zerotier_firewall_prepare()` usa `forward=ACCEPT` e apaga `network.zerotier`; `zerotier_late_bind_uhttpd()` executa 3 reloads concorrentes de firewall fora de `ark_mutation.lock`. | `https://openwrt.org/docs/guide-user/services/webserver/uhttpd` |
| `L5A-P1-15` | P1 | `root/usr/sbin/ark-wireguard-wan-sync:L5-L16` | Lock não-atômico (`[ -e "$LOCK" ]` -> `echo "$$" > "$LOCK"`) em `/tmp/ark_wg_wan_sync.lock` sujeito a TOCTOU em failover rápido e symlink attack; `sleep 1` em `ifdown` faz evento `ifup` seguinte ser descartado. | `common.sh:L3480-L3500` (`ark_try_lock_dir` atômico via `mkdir`) |
| `L5A-P1-16` | P1 | `root/usr/sbin/ark-wireguard-wan-sync:L21-L67` | Filtra `nslookup` somente por IPv4 (quebra reconexão de endpoints DDNS IPv6-only/CGNAT), não pula peers `disabled='1'` e loga `"updated"` mesmo quando `wg set` falha. | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard_watchdog` (`L28-L58`) |
| `L5A-P1-17` | P1 | `root/etc/hotplug.d/iface/30-wireguard-wan:L4-L12` | Omite `ACTION=ifupdate` (mudança de IP/prefixo sem derrubar interface), testa padrão morto `pppoe-wan*` em `$INTERFACE` (onde deveria ser `$DEVICE`) e ignora WANs secundárias (`wwan*`/`lte*`/`starlink*`). | `https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c` (`L34-L38`); `https://openwrt.org/docs/guide-user/base-system/hotplug` |
| `L5A-P1-18` | P1 | `root/lib/netifd/proto/amneziawg.sh:L174-L197` | Escreve `PrivateKey` em `/tmp/wireguard/${config}` sem `trap` de limpeza em sinal e omite `proto_amneziawg_renew()` / `syncconf /dev/stdin` adotados no OpenWrt 25.12. | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/wireguard-tools/files/wireguard.sh` |
| `L5A-P1-19` | P1 | `root/usr/lib/ark/modules/vpn.sh:L135-L138,L176,L203,L226-L235` | `zerotier_join_network()` chama `zerotier_enable` sem redirecionar stdout (emitindo `ok\n` e saída de `apk`/`opkg` antes do JSON!), engole erros com `rc=0` morto e dispara `zerotier_late_bind_uhttpd` duas vezes (6 reloads concorrentes). | `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier` (`L48,L65`) |
| `L5A-P1-20` | P1 | `root/usr/lib/ark/modules/vpn.sh:L446-L485,L550-L590` | `wireguard_firewall_setup()` usa `input=ACCEPT` (tornando as 4 regras explícitas redundantes, com porta AdGuard `3000` hardcoded) e força `masq=1`/`masq6=1` na zona `wireguard` (mascarando IPs da LAN para peers VPN). | `https://openwrt.org/docs/guide-user/services/vpn/wireguard/server` |
| `L5A-P1-21` | P1 | `root/usr/lib/ark/modules/vpn.sh:L623,L1227,L1412` | Modo padrão de firewall do cliente VPN `wgclient` é `'admin'`, expondo SSH (22) e LuCI (80/443) para toda a rede do provedor VPN comercial importado; default seguro deve ser `'isolated'`. | Princípio de menor privilégio / OpenWrt VPN client zone (`input=REJECT`) |
| `L5A-P1-22` | P1 | `root/usr/lib/ark/modules/vpn.sh:L751-L850,L1431-L1435,L1524-L1539,L1550-L1563` | `wireguard_client_import`/`toggle`/`delete` liberam `ark_mutation.lock` e rodam `ifup`/`ifdown`/`firewall reload`/`wireguard_firewall_cleanup` (com `uci commit firewall`/`mwan3`) em subshell background concorrente; `delete` omite `uci commit firewall` no fluxo síncrono. | Serialização UCI/fw4 (`common.sh:L3480-L3500`) |
| `L5A-P1-23` | P1 | `root/usr/lib/ark/modules/vpn.sh:L853-L877` | `wireguard_server_setup()` não valida `$ip`, vaza `ip` global, não verifica existência de `wg` antes de gerar chaves e usa `uci set addresses=` em vez de `add_list` (`netifd` espera `list`). | `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` (`L136,L176-L191`) |
| `L5A-P1-24` | P1 | `root/usr/lib/ark/modules/vpn.sh:L1179,L1184,L1186` | `b64_decode_str()` passa o `.conf` inteiro em Base64 (com `PrivateKey`) como argumento CLI de `ucode`/`python3`/`python` (exposto em `/proc/*/cmdline`), e no ramo `ucode` não valida retorno `null` de `b64dec()`. (`AL-ARK-026` no ramo `lua`/`nixio` está **correto**.) | `https://raw.githubusercontent.com/jow-/ucode/master/lib.c` (`L5050-L5180`) |
| `L5A-P1-25` | P1 | `root/usr/lib/ark/modules/vpn.sh:L1477-L1486,L1511` | `wireguard_client_status_json()` escolhe `/usr/bin/awg` sempre que instalado, mesmo se `wgclient` usar `proto='wireguard'` — `awg` consulta família Netlink `"amneziawg"` e falha, zerando status/tráfego; `cur_proto` sem `json_escape`. | `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/uapi/linux/linux/wireguard.h` (`L156`); `src/ipc-linux.h` (`L41,L153,L784`) |
| `L5A-P2-01` | P2 | `root/usr/lib/ark/modules/adblock.sh:L16,L239,L259,L610,L613,L778,L823,L1352`; `vpn.sh:L13-L15,L258,L633,L658-L659,L762-L826,L1213,L1282-L1290` | Diversos avisos POSIX/shellcheck (`SC2034` variáveis mortas, `SC2155` `local x="$(...)"`, `SC2166` `[ p -a q ]`, `SC2038` `find\|xargs`), globbing em `wireguard_client_validate_ranges`, funções aninhadas globais `clean_lines`/`get_val`/`get_all_vals`, `clarotvmais.com.br` duplicado em `L610`/`L613`, `exit` em vez de `return` em funções de biblioteca e `python3` no fast-path de `adblock_status_json`. | `shellcheck -s sh`; `https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c` (`L497-L500`) |

---

## Referências consultadas (Parte 1)

1. **dnsmasq official man page:** `https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html` (`-A, --address`, `-S, --local, --server`, `-R, --no-resolv`, `--all-servers`, `-c, --cache-size`, `--filter-AAAA`, `-H, --addn-hosts`, `-C, --conf-file`)
2. **OpenWrt `dnsmasq.init` (22.03 / 24.10 / 25.12):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/package/network/services/dnsmasq/files/dnsmasq.init`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init`
3. **OpenWrt `adguardhome` package (24.10 / 25.12 / master):**
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.config`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init`
   - `https://raw.githubusercontent.com/openwrt/packages/master/net/adguardhome/files/adguardhome.init`
4. **AdGuardHome upstream (`v0.107.57` + wiki):**
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/config.go`
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/authhttp.go`
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/home/options.go`
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/filtering/filtering.go`
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/v0.107.57/internal/stats/http.go`
   - `https://github.com/AdguardTeam/AdGuardHome/wiki/Hosts-Blocklists`
5. **OpenWrt `https-dns-proxy` (24.10):**
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
6. **OpenWrt `adblock` (24.10) e `adblock-lean` upstream:**
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adblock/files/adblock.sh`
   - `https://raw.githubusercontent.com/lynxthecat/adblock-lean/master/adblock-lean`
7. **OpenWrt `uclient` (`uclient-fetch.c`):**
   - `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c`
8. **OpenWrt `firewall4` e guia oficial DNS Hijacking:**
   - `https://openwrt.org/docs/guide-user/firewall/fw3_configurations/intercept_dns`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/redirect.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/rule.uc`
9. **OpenWrt `wireguard-tools` (24.10 / 25.12) e `WireGuard/wireguard-tools` upstream:**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard_watchdog`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/wireguard-tools/files/wireguard.sh`
   - `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/show.c`
   - `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/encoding.c`
   - `https://raw.githubusercontent.com/WireGuard/wireguard-tools/master/src/config.c`
   - `https://openwrt.org/docs/guide-user/services/vpn/wireguard/server`
   - `https://www.wireguard.com/`
10. **AmneziaWG upstream (`amneziawg-tools`, `amneziawg-go`, `awg-openwrt`):**
    - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/config.c`
    - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/ipc-linux.h`
    - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-tools/master/src/uapi/linux/linux/wireguard.h`
    - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-go/master/ipc/uapi_linux.go`
    - `https://raw.githubusercontent.com/amnezia-vpn/amneziawg-go/master/ipc/uapi_unix.go`
    - `https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/master/amneziawg-tools/files/amneziawg.sh`
11. **OpenWrt `zerotier` (24.10):**
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/config/zerotier`
12. **OpenWrt `netifd`, `base-files`, `uhttpd`, `opkg`, `hotplug`, `ucode`, `BusyBox`, RFCs:**
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh`
    - `https://raw.githubusercontent.com/openwrt/netifd/master/handler.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/master/interface.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/master/interface-event.c`
    - `https://openwrt.org/docs/guide-user/base-system/hotplug`
    - `https://openwrt.org/docs/guide-user/services/webserver/uhttpd`
    - `https://openwrt.org/docs/guide-user/additional-software/opkg`
    - `https://raw.githubusercontent.com/jow-/ucode/master/lib.c`
    - `https://raw.githubusercontent.com/mirror/busybox/master/editors/sed.c`
    - `https://datatracker.ietf.org/doc/html/rfc8259`
    - `https://datatracker.ietf.org/doc/html/rfc4648`
