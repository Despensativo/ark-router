# Auditoria Técnica Completa — ARK Router v2.2.31 — Lote 2 (Parte 3: QoS Ingress/Resources, HFSC+FQ-CoDel, Firewall Guard e nftables DSCP/NAT)

## Cabeçalho e Inventário

- **Escopo (Parte 3 do Lote 2):** Auditoria somente leitura, sob perspectiva de revisão `netdev`/`netfilter-devel`/`cake`, dos arquivos de fronteira de confiança WAN (`tc ingress`), orçamento de memória/elegibilidade `cake_mq`, script SQM `HFSC + FQ-CoDel Turbo`, guarda de firewall no boot e regras `nftables` DSCP/NAT integradas ao `fw4`.
- **Repositório canônico:** `/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router`
- **Versão verificada:** `2.2.31` — consistente em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`). Sem divergências.
- **Protocolo seguido:** `docs/audit/full-v2.2.31/00_PROTOCOLO_COMUM.md` (ficha completa por função, zero omissão/agrupamento, ficha regra por regra em `15-ark-dscp-priority.nft`, confronto direto com fontes primárias Kernel v6.6/v6.12, OpenWrt 22.03–25.12, `firewall4`, `sqm-scripts`, `iproute2` v6.12.0, `qosify`, RFCs e `wiki.nftables.org`).

### Comando real de contagem de funções (shell) e regras (`nft`)

```sh
rg -n '^[[:space:]]*(function[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' \
  root/usr/lib/ark/qos-ingress.sh \
  root/usr/lib/ark/qos-resources.sh \
  root/usr/lib/sqm/ark_hfsc_fqcodel.qos \
  root/etc/init.d/ark-firewall-guard

awk '
/^set / { sets++ }
/^chain / { chains++ }
/comment "/ { rules++ }
END { print "sets=" sets " chains=" chains " rules=" rules }
' root/etc/nftables.d/15-ark-dscp-priority.nft
```

| Ordem | Arquivo | Linhas | Funções / Objetos encontrados | Auditadas |
| :--- | :--- | :---: | :---: | :---: |
| 1 | `root/usr/lib/ark/qos-ingress.sh` | 52 | 1 função | 1/1 |
| 2 | `root/usr/lib/ark/qos-resources.sh` | 184 | 10 funções | 10/10 |
| 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos` | 349 | 9 funções | 9/9 |
| 3b | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos.help` | 1 | 0 funções (arquivo de ajuda) | 1/1 arquivo |
| 4 | `root/etc/init.d/ark-firewall-guard` | 63 | 2 funções | 2/2 |
| 5 | `root/etc/nftables.d/15-ark-dscp-priority.nft` | 152 | 0 funções (2 sets, 3 chains, 69 regras) | 2/2 sets, 3/3 chains, 69/69 regras |
| **Total** | **6 arquivos** | **801** | **22 funções + 2 sets + 3 chains + 69 regras + 1 `.help`** | **100% (22/22 funções; 74/74 objetos nft)** |

### Diagnóstico estático (`shellcheck -s sh`)

Executado `shellcheck -s sh` nos 4 scripts shell:
- `SC3043` (`local` em POSIX sh): presente por design — exigência explícita da governança BusyBox `ash` (`10-spec-driven-governance.md` §1).
- `SC2221`/`SC2222` em `root/usr/lib/ark/qos-resources.sh:L53`: padrão `gre*` sombreia `gretap*`.
- `SC2034` em `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L131`: variável `total_ram_kb` atribuída com fork `$(ark_qos_memory_kb)` e nunca lida.
- `SC2086` em `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L8,L313,L324`: `${SQM_LIB_DIR}`, `${EECN}`, `${IECN}` sem aspas.
- `SC2034` em `qos-ingress.sh:L16` (`SILENT=0`), `ark_hfsc_fqcodel.qos:L7` (`SUPPORT_MQ=0`), `ark-firewall-guard:L3-4` (`START=99`, `USE_PROCD=1`): variáveis consumidas externamente por `sqm-scripts` (`cmd_wrapper`/`start-sqm`) e `/etc/rc.common` (não são bugs).

---

## 1. `root/usr/lib/ark/qos-ingress.sh`

**Funções encontradas: 1 | Funções auditadas: 1/1**

```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/qos-ingress.sh
# 7:ark_qos_ingress_policy() {
```

**Bloco de cabeçalho (`root/usr/lib/ark/qos-ingress.sh:L1-L5`):**
- Define guarda `_ARK_QOS_INGRESS_LOADED=1` na `L4` **antes** de `. "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" || return 1` na `L5`. Se o `source` de `qos-resources.sh` falhar numa primeira tentativa, a guarda já fica marcada e um novo `. qos-ingress.sh` na mesma shell retornará `0` sem ter definido `ark_qos_ingress_policy()` (`L2-P2-301`).

### `ark_qos_ingress_policy()` (`root/usr/lib/ark/qos-ingress.sh:L7-L52`) — Nota: B

- **O que faz e papel arquitetural:** Implanta a fronteira de confiança no `tc ingress` (`parent ffff:`) da interface WAN antes do redirecionamento `mirred` (`pref 10`) para `ifb4<wan>`. Limpa `pref 1..9`, instala guarda provisória Best Effort em `pref 1` (`skbedit priority "$fallback"`), zera os 6 bits DSCP preservando ECN (`retain 0xfc`) em IPv4 (`pref 2`, com reparo de checksum `csum ip4h`) e IPv6 (`pref 3`), restaura DSCP verificado do conntrack via `act_ctinfo` (`pref 4/5`, todos os tamanhos `small=0`) e só remove a guarda `pref 1` quando ambos os filtros de limpeza estão instalados.
- **Contrato / forma correta de chamar:**
  - Argumentos: `$1=dev` (interface WAN válida `[a-zA-Z0-9_.:@-]+`), `$2=fallback` (handle/classid Best Effort no formato `<maj>:<min>` hexadecimal, ex.: `8002:2` para CAKE ou `1:20` para HFSC), `$3=tc_cmd` (opcional, default `tc`; pode ser a função `tc_wrapper` do `sqm-scripts`).
  - Globais/env lidas: `ARK_LIB_DIR` (no cabeçalho), `ARK_ROOT`, `SILENT` (mutada para `0` na `L16` para compatibilidade com BusyBox `ash` + `cmd_wrapper`).
  - `source` prévio exigido: faz `source` interno de `qos-resources.sh` (`L5`); requer qdisc `ffff: ingress` já criada em `$dev`.
  - Locks: nenhum interno (responsabilidade do chamador, ex.: `sqm-scripts` ou `ark_promote_cake_mq`).
  - Saída e exit code: silenciosa em stdout; `logger -t ARK-QoS` no fallback sem `pedit`/`csum`; retorna `0` em sucesso (inclusive fallback seguro em BE sem `pedit`/`csum` ou sem `ctinfo`) e `1` em argumento inválido, falha ao instalar `pref 1` ou falha no rollback/remoção de `pref 1..3`.
- **Chamadores reais e ordem:**
  1. `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L328` (`ingress()`): `ark_qos_ingress_policy "$IFACE" 1:20 "$TC" || return 1` — argumentos e ordem corretos (`1:20` é a folha Turbo/BE de HFSC; verificado em `sch_hfsc.c:L1139-1142` que `skb->priority == 1:20` vence `tcf_classify`).
  2. `root/usr/lib/ark/modules/sqm.sh:L58` (`ark_apply_ingress_voice_tin_filters()`): `ark_qos_ingress_policy "$iface" "${cake_handle}2" tc || return 1` — **atenção de contrato (`L2-P1-313`):** `${cake_handle}2` pressupõe `diffserv3`/`diffserv4` (`bulk_order[] = {1, 0, 2, 3}`), mas em `diffserv8`/`precedence` (`normal_order`) `:2` seleciona tin 1 (Bulk), e em `cake_mq` (quando opt-in via `ark_ifb_mq_min_kbps > 0`) os filhos CAKE têm handles próprios distintos do handle raiz `cake_mq`, tornando `TC_H_MAJ(skb->priority) == sch->handle` falso.
  3. `tests/test_qos_ingress.py:L29,L31`.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* 100% compatível (`local`, `case`, `for pref in 1..9`, reset explícito `SILENT=0` após `SILENT=1 "$tc_cmd"` na `L14-16` respeitando a peculiaridade do BusyBox `ash` documentada em `sqm-scripts/functions.sh:L149-152`). Validação de `$fallback` (`L10`) rejeita `:*` e `*:`, mas aceita string sem `:` (ex. `1234`, rejeitada depois pelo `tc`).
  - *Segurança:* Validação de `$dev` e `$fallback` impede injeção de opções no `tc`. Porém, `L23` executa `modprobe -q "$module"` mesmo com `ARK_ROOT` preenchido (em testes/sandbox sobre host Linux, tenta carregar módulos no kernel do host; `L2-P2-301`).
  - *Concorrência / idempotência / rollback:* Excelente padrão transacional — instala `pref 1` antes de mexer em `pref 2..5`, executa rollback parcial se IPv4 subir e IPv6 falhar (`L39-44`), preserva `pref 10` (`mirred`). Sem lock próprio (se `ark_promote_cake_mq` e `hotplug` rodarem concorrentemente em `$dev`, a limpeza `pref 1..9` pode se intercalar).
  - *Hot-path overhead:* `pref 2` (`L31`) e `pref 3` (`L35`) mantêm `action skbedit priority 0 pipe` mesmo depois que `pref 1` é removida na `L51`. Há um custo de 1 ação TC extra por pacote, porém tem o benefício legítimo de neutralizar eventual `skb->priority` vindo de mapeamento 802.1p VLAN (`ingress-qos-map`).
- **Confronto com upstream:**
  - *Bitmath `pedit` IPv4 (`L32`):* `action pedit ex munge ip dsfield set 0 retain 0xfc` — verificado em `iproute2` v6.12.0 `tc/p_ip.c:L51-55` (`tkey->off = 1`, `len = 1`) + `tc/m_pedit.c:L198-219` (`pack_key8`): gera `off=0`, `val=0`, `mask=htonl(0xFF03FFFF)`. Em `net/sched/act_pedit.c` (Linux v6.12, `L370-465`), zera exatamente os 6 bits DSCP e preserva os 2 bits ECN (`0x03`). **Correto.**
  - *Bitmath `pedit` IPv6 (`L36`):* `action pedit ex munge ip6 traffic_class set 0 retain 0xfc` — verificado em `iproute2` v6.12.0 `tc/p_ip6.c:L72-84`: `pack_key8` produz `0xFF03FFFF` e `L82` aplica `(ntohl(key->mask) << 4) | 0xf` = `0xF03FFFFF`. Preserva Version (4b `F`), zera DSCP (6b `0` + 2 MSB de `3`), preserva ECN (2 LSB de `3`) e Flow Label (20b `FFFFF`). **Correto.**
  - *`action csum ip4h` (`L33`):* verificado em `iproute2` `tc/m_csum.c:L23` e `net/sched/act_csum.c:L384-420` (v6.12) — recalcula o checksum do cabeçalho IPv4 após `pedit`. **Correto.**
  - *Empacotamento OpenWrt:* verificado em `openwrt-24.10` e `main` `package/kernel/linux/modules/netsupport.mk` (`L1029` em 24.10; `L761,L1138,L1144` em `main`) que `+kmod-sched` (presente em `Makefile:L11`) traz `act_pedit.ko` e `act_csum.ko`, e `+kmod-sched-core` traz `act_skbedit.ko`, `act_mirred.ko` e `cls_u32.ko`.
  - *Interação CAKE fallback (`L19-20` + `sqm.sh:L54-58`):* verificado em `net/sched/sch_cake.c:L361-362,L1618-1628,L2447,L2484` (v6.12) que `bulk_order[] = {1, 0, 2, 3}` (minor `:2` -> tin 0 Best Effort em `diffserv3`/`diffserv4`), `normal_order[] = {0..7}` (minor `:2` -> tin 1 em `diffserv8`/`precedence`), e `CAKE_DIFFSERV_BESTEFFORT` ignora `skb->priority`. Em `sch_hfsc.c:L1139-1142` (`hfsc_classify`), `skb->priority == 1:20` é checado **antes** de `tcf_classify()`, garantindo que o fallback Best Effort realmente suplanta os filtros DSCP no IFB.
  - *Falso negativo de `ark_qos_module_present` (`L22`):* herda `L2-P1-302` se `act_pedit`/`act_csum` forem built-in (`=y`).
- **Sugestão (Nota B < S):**
  - *Problema:* (1) `_ARK_QOS_INGRESS_LOADED=1` antes do `source` (`L4-5`); (2) `modprobe` chamado com `ARK_ROOT` ativo (`L23`); (3) `$fallback` aceita valor sem `:`; (4) fallback CAKE `:2` incompatível com `diffserv8`/`cake_mq` (no chamador `sqm.sh:L54-58`, além de depender de `ark_qos_module_present` para built-ins).
  - *Antes (`root/usr/lib/ark/qos-ingress.sh:L3-L10,L21-L26`):*
    ```sh
    [ -z "${_ARK_QOS_INGRESS_LOADED:-}" ] || return 0
    _ARK_QOS_INGRESS_LOADED=1
    . "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" || return 1
    ...
        case "$fallback" in ''|*[!0-9a-fA-F:]*|:*|*:) return 1 ;; esac
    ...
        for module in act_pedit act_csum; do
            ark_qos_module_present "$module" || { ready=0; break; }
            modprobe -q "$module" 2>/dev/null || {
                [ -d "${ARK_ROOT:-}/sys/module/$module" ] || { ready=0; break; }
            }
        done
    ```
  - *Depois:*
    ```sh
    [ -z "${_ARK_QOS_INGRESS_LOADED:-}" ] || return 0
    . "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" || return 1
    _ARK_QOS_INGRESS_LOADED=1
    ...
        case "$fallback" in
            ''|*[!0-9a-fA-F:]*|:*|*:*:*) return 1 ;;
            *:*) ;;
            *) return 1 ;;
        esac
    ...
        for module in act_pedit act_csum; do
            ark_qos_module_present "$module" || { ready=0; break; }
            if [ -z "${ARK_ROOT:-}" ]; then
                modprobe -q "$module" 2>/dev/null || \
                    [ -d "/sys/module/$module" ] || { ready=0; break; }
            fi
        done
    ```
  - *Impacto:* Evita envenenamento da guarda de carregamento, elimina efeito colateral no kernel do host em sandbox/testes e fecha validação estrita de `classid`.

---

## 2. `root/usr/lib/ark/qos-resources.sh`

**Funções encontradas: 10 | Funções auditadas: 10/10**

```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/qos-resources.sh
# 6:ark_qos_memory_kb() {
# 14:ark_qos_total_budget_kb() {
# 25:ark_qos_module_present() {
# 35:ark_qos_mq_candidate() {
# 50:ark_qos_egress_mq_eligible() {
# 88:ark_qos_shaper_units() {
# 137:ark_qos_direction_budget_bytes() {
# 146:ark_qos_cake_memlimit() {
# 156:ark_qos_ctinfo_fallback() {
# 161:ark_qos_install_ctinfo() {
```

### `ark_qos_memory_kb()` (`root/usr/lib/ark/qos-resources.sh:L6-L12`) — Nota: S

- **O que faz e papel arquitetural:** Lê `MemTotal` (em KiB) de `${ARK_ROOT:-}/proc/meminfo` com fallback seguro para `131072` KiB (128 MiB) se o arquivo estiver ausente, corrompido ou com valor fora de faixa (`>= 10` dígitos ou `<= 0`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; sem locks; imprime inteiro positivo em stdout seguido de `\n`; exit code `0`.
- **Chamadores reais e ordem:** `qos-resources.sh:L16` (`ark_qos_total_budget_kb`), `ark_hfsc_fqcodel.qos:L131` (variável morta `total_ram_kb`), `modules/sqm.sh:L1909` (relatório JSON de recursos).
- **Auditoria de engenharia:** POSIX/BusyBox `ash` limpo (`local mem_kb`, `awk` com `exit` na primeira ocorrência, `case` protegendo contra overflow de 32 bits em aritmética `sh` limitando a 9 dígitos `<= 999.999.999 KiB`). Respeita `ARK_ROOT` sem vazar RAM do host.
- **Confronto com upstream:** Formato `MemTotal: <N> kB` é estável na ABI `/proc/meminfo` (`fs/proc/meminfo.c`, Linux v6.6 e v6.12).
- **Sugestão:** Nenhuma (Nota S).

### `ark_qos_total_budget_kb()` (`root/usr/lib/ark/qos-resources.sh:L14-L23`) — Nota: S

- **O que faz e papel arquitetural:** Converte a RAM total em teto global (KiB) de memória para todas as filas CAKE/HFSC pertencentes ao ARK (6 degraus: `8M`, `32M`, `64M`, `128M`, `256M`, `512M`), evitando OOM sob carga simultânea multi-WAN / multi-fila.
- **Contrato / forma correta de chamar:** Sem argumentos; chama `ark_qos_memory_kb`; imprime inteiro (KiB) em stdout; exit code `0`.
- **Chamadores reais e ordem:** `qos-resources.sh:L139` (`ark_qos_direction_budget_bytes`), `modules/sqm.sh:L1909`.
- **Auditoria de engenharia:** POSIX/BusyBox `ash` exemplar; usa degraus conservadores (~6–14% da RAM total; em 128 MiB -> 8 MiB = 4 MiB/direção, preservando headroom para kernel/Wi-Fi/conntrack).
- **Confronto com upstream:** Compatível com `TCA_CAKE_MEMORY` (`net/sched/sch_cake.c` v6.12, `u32`, default dinâmico limitado a 32 MiB quando não configurado) e `TCA_FQ_CODEL_MEMORY_LIMIT` (`net/sched/sch_fq_codel.c:L438`, cap `1U << 31` = 2 GiB).
- **Sugestão:** Nenhuma (Nota S).

### `ark_qos_module_present()` (`root/usr/lib/ark/qos-resources.sh:L25-L33`) — Nota: C

- **O que faz e papel arquitetural:** Verifica se um módulo de kernel (`act_pedit`, `act_csum`, `act_ctinfo`, `sch_cake_mq`) está carregado em `/sys/module/<mod>` ou presente em `/lib/modules/$(uname -r)/<mod>.ko*`.
- **Contrato / forma correta de chamar:** `$1=module` (nome `[a-zA-Z0-9_]+`); lê `ARK_ROOT`; saída vazia; exit code `0` (presente) ou `1` (ausente/inválido).
- **Chamadores reais e ordem:** `qos-resources.sh:L38` (`sch_cake_mq`), `qos-resources.sh:L163` (`act_ctinfo`), `qos-ingress.sh:L22` (`act_pedit`, `act_csum`), `modules/sqm.sh:L33,L1906` (`act_ctinfo`).
- **Auditoria de engenharia:**
  - *POSIX/Segurança:* Validação estrita `[a-zA-Z0-9_]` em `L27` bloqueia path traversal (`../`).
  - *Defeito funcional (`L2-P1-302`):* (1) Não consulta `/lib/modules/$(uname -r)/modules.builtin` (nem `/proc/modules`); (2) o glob plano `${ARK_ROOT:-}/lib/modules/$(uname -r)/$module.ko*` funciona no layout achatado do OpenWrt padrão, mas falha em árvores hierárquicas (`/lib/modules/$(uname -r)/kernel/net/sched/...`) e usa `uname -r` do host mesmo com `ARK_ROOT`.
- **Confronto com upstream:** Verificado diretamente no código do Linux v6.12 (`net/sched/act_pedit.c`, `act_csum.c`, `act_ctinfo.c`, `sch_cake.c`, `sch_hfsc.c`, `sch_fq_codel.c`): **nenhum desses módulos declara `module_param()` nem `MODULE_VERSION()`**. Consequentemente, quando compilados built-in (`=y`, comum em kernels x86_64/custom/distribuições), o kernel **não cria** `/sys/module/<mod>` e não existe arquivo `.ko*` em `/lib/modules/$(uname -r)/`. Resultado: `ark_qos_module_present()` devolve falso negativo (`1`), derrubando `qos-ingress.sh` em modo Best Effort sem limpeza DSCP e desativando `act_ctinfo` apesar de ambos estarem presentes no kernel.
- **Sugestão (Nota C < S):**
  - *Problema:* Falso negativo em módulos built-in (`=y`) e árvores de módulos com subdiretórios (`L2-P1-302`).
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L25-L33`):*
    ```sh
    ark_qos_module_present() {
        local module="$1" path
        case "$module" in ''|*[!a-zA-Z0-9_]*) return 1 ;; esac
        [ ! -d "${ARK_ROOT:-}/sys/module/$module" ] || return 0
        for path in "${ARK_ROOT:-}/lib/modules/$(uname -r)/$module".ko*; do
            [ ! -f "$path" ] || return 0
        done
        return 1
    }
    ```
  - *Depois:*
    ```sh
    ark_qos_module_present() {
        local module="$1" kver path
        case "$module" in ''|*[!a-zA-Z0-9_]*) return 1 ;; esac
        [ ! -d "${ARK_ROOT:-}/sys/module/$module" ] || return 0
        grep -qw "$module" "${ARK_ROOT:-}/proc/modules" 2>/dev/null && return 0
        kver="$(uname -r)"
        if [ -r "${ARK_ROOT:-}/lib/modules/$kver/modules.builtin" ] && \
           grep -Eq "(^|/)${module}\.ko(\.|$)" "${ARK_ROOT:-}/lib/modules/$kver/modules.builtin" 2>/dev/null; then
            return 0
        fi
        for path in \
            "${ARK_ROOT:-}/lib/modules/$kver/$module".ko* \
            "${ARK_ROOT:-}/lib/modules/$kver/kernel/net/sched/$module".ko*; do
            [ ! -f "$path" ] || return 0
        done
        return 1
    }
    ```
  - *Impacto:* Zero regressão no OpenWrt plano (`=m`), elimina falso negativo em builds `=y` e kernels x86/hierárquicos, mantendo `O(1)` sem `find` recursivo.

### `ark_qos_mq_candidate()` (`root/usr/lib/ark/qos-resources.sh:L35-L48`) — Nota: C

- **O que faz e papel arquitetural:** Detecta se o kernel suporta a qdisc multiqueue `cake_mq` (introduzida no `net-next`/Linux 7.0 e backportada no OpenWrt 25.12 dentro de `sch_cake.ko`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; saída vazia; exit code `0` (suporta `cake_mq`) ou `1` (não suporta).
- **Chamadores reais e ordem:** `qos-resources.sh:L92` (`ark_qos_shaper_units`), `modules/sqm.sh:L17` (`ark_has_cake_mq`), `modules/sqm.sh:L1907`, `tests/test_qos_resources.py:L215`.
- **Auditoria de engenharia:**
  - *Bug 1 (`L39`, `L2-P1-301`):* `grep -qw cake_mq "${ARK_ROOT:-}/proc/kallsyms"` **nunca casa** símbolos reais de `cake_mq` (`cake_mq_qdisc_ops`, `cake_mq_init`, `cake_mq_enqueue`) porque em POSIX/BusyBox `grep -w`, `_` é caractere constituinte de palavra (`[[:alnum:]_]`). Além disso, `/proc/kallsyms` pode estar desabilitado em roteadores de flash reduzida (`CONFIG_KALLSYMS=n`) ou ausente antes do `modprobe sch_cake`.
  - *Bug 2 (`L40-L43`, `L2-P1-301`):* O glob `sch_cake.ko*` prevê módulos comprimidos (`.ko.gz`, `.ko.xz`, `.ko.zst`), mas `grep -qa "cake_mq" "$p"` sobre um `.ko.xz`/`.ko.zst`/`.ko.gz` comprimido nunca encontrará a string literal `"cake_mq"`.
  - *Pontos positivos:* `L37` (`/sys/kernel/debug/cake_mq_capable`) dá bom hook de diagnóstico/teste; `L44-L46` consulta `modinfo sch_cake` (que descomprime/lê `.modinfo` quando `ARK_ROOT` está vazio).
- **Confronto com upstream:** No OpenWrt `main` (`package/kernel/linux/modules/netsupport.mk:L840-847`), `kmod-sched-cake` fornece `sch_cake.ko` (não `sch_cake_mq.ko` separado); `cake_mq` registra `cake_mq_qdisc_ops` e `MODULE_ALIAS_NET_SCH("cake_mq")` -> `alias: sch_cake_mq` em `modinfo sch_cake`. Em `grep -w` POSIX (IEEE Std 1003.1 / BusyBox `grep`), `_` pertence à classe de palavra, logo `cake_mq_qdisc_ops` falha `-w cake_mq`.
- **Sugestão (Nota C < S):**
  - *Problema:* `grep -qw cake_mq` em `/proc/kallsyms` não casa `cake_mq_*` e `grep -qa` falha em `.ko.*` comprimido (`L2-P1-301`).
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L39-L46`):*
    ```sh
        grep -qw cake_mq "${ARK_ROOT:-}/proc/kallsyms" 2>/dev/null && return 0
        for p in "${ARK_ROOT:-}/lib/modules/$(uname -r)/sch_cake.ko"*; do
            [ -f "$p" ] || continue
            grep -qa "cake_mq" "$p" 2>/dev/null && return 0
        done
        if [ -z "${ARK_ROOT:-}" ] && command -v modinfo >/dev/null 2>&1; then
            modinfo sch_cake 2>/dev/null | grep -q "cake_mq" && return 0
        fi
    ```
  - *Depois:*
    ```sh
        grep -Eq '(^|[[:space:]])cake_mq(_|[[:space:]]|$)' "${ARK_ROOT:-}/proc/kallsyms" 2>/dev/null && return 0
        if [ -z "${ARK_ROOT:-}" ] && command -v modinfo >/dev/null 2>&1; then
            modinfo sch_cake 2>/dev/null | grep -q "cake_mq" && return 0
        fi
        for p in "${ARK_ROOT:-}/lib/modules/$(uname -r)/sch_cake.ko"*; do
            [ -f "$p" ] || continue
            case "$p" in
                *.ko) grep -qa "cake_mq" "$p" 2>/dev/null && return 0 ;;
                *.ko.gz) command -v zcat >/dev/null 2>&1 && zcat "$p" 2>/dev/null | grep -qa "cake_mq" && return 0 ;;
                *.ko.xz) command -v xzcat >/dev/null 2>&1 && xzcat "$p" 2>/dev/null | grep -qa "cake_mq" && return 0 ;;
                *.ko.zst) command -v zstdcat >/dev/null 2>&1 && zstdcat "$p" 2>/dev/null | grep -qa "cake_mq" && return 0 ;;
            esac
        done
    ```
  - *Impacto:* Detecção confiável tanto com `sch_cake` carregado (`kallsyms` com `cake_mq_qdisc_ops`) quanto em disco (`.ko` ou comprimido), reduzindo falsos negativos de `cake_mq`.

### `ark_qos_egress_mq_eligible()` (`root/usr/lib/ark/qos-resources.sh:L50-L86`) — Nota: A

- **O que faz e papel arquitetural:** Implementa o guardrail `AL-ARK-024` para Egress `cake_mq`: bloqueia interfaces virtuais/overlay/Wi-Fi/VLAN/PPPoE/IFB, interfaces single-TXQ (`! -d tx-1`), `DEVTYPE` não-físico (`vlan`, `bridge`, `dsa`, `wlan`, `ppp`, `wireguard`, `bond`, `team`, `macvlan`, `ipvlan`, `vxlan`, `geneve`, `tun`, `tap`) e drivers SoC QDMA/switch/USB (`mtk_soc_eth`, `mt7530*`, `ess_edma`, `qca*`, `ag71xx`, `ar933x*`, `*dwmac*`, `stmmac*`, `bcm4908*`, `bcm63xx*`, `bgmac*`, `b53*`, `mvneta`, `mvpp2`, `fec`, `r8152`, `ax88179*`, `cdc_*`, `rndis_*`, `smsc*`), permitindo NICs PCIe multi-fila (`igc`, `igb`, `ixgbe`, `r8169`) ou override explícito `sqm.<sec>.ark_egress_mq=1` (somente se `tx-1` existir e nome não for virtual).
- **Contrato / forma correta de chamar:** `$1=iface` (nome da interface), `$2=sec` (opcional, seção UCI `sqm.<sec>` para checar `ark_egress_mq`). Lê `ARK_ROOT`; respeita `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` no `uci`. Exit code `0` (elegível) ou `1` (bloqueado).
- **Chamadores reais e ordem:** `qos-resources.sh:L123` (`ark_qos_shaper_units`), `modules/sqm.sh:L249` (`ark_promote_cake_mq`), `tests/test_qos_resources.py:L256`.
- **Auditoria de engenharia:**
  - *Guardrail AL-ARK-024:* Totalmente respeitado! A ordem `nome virtual -> tx-1 -> override UCI (0/1) -> DEVTYPE -> driver` garante que nem `ark_egress_mq=1` consiga forçar `cake_mq` em `pppoe-wan` ou interface com 1 única TXQ (o que falharia no kernel).
  - *Higiene (`L2-P2-302`):* (1) `L53`: `gre*` já engloba `gretap*` (`SC2221/SC2222`); (2) `L57`, `L67`, `L76`: `[ -n "${ARK_ROOT:-}" ] || [ -d "$tx1_dir" ] || tx1_dir="/sys/class/net/..."` é código morto redundante (quando `ARK_ROOT` está vazio, `$tx1_dir` já é exatamente `/sys/class/net/...`); (3) drivers Qualcomm modernos `nss-dp` / `edma` (IPQ807x/IPQ60xx) e USB `asix` / `lan78xx` não constam na denylist (`L81`).
  - *AL-ARK-022:* `readlink "$drv_link"` (`L78`) + `${drv_name##*/}` extrai corretamente o nome do driver de `/sys/class/net/<iface>/device/driver` sem depender de `readlink -f`.
- **Confronto com upstream:** Alinhado com a exigência de `sch_cake` `cake_mq` de operar apenas em dispositivos multiqueue físicos (`netif_is_multiqueue(dev)` -> `queues/tx-1`), evitando a contenção de QDMA compartilhado em `mtk_soc_eth` e portas escravas DSA (`DEVTYPE=dsa` em `net/dsa/user.c`).
- **Sugestão (Nota A < S):**
  - *Problema:* Código morto em `L57,L67,L76`, `gretap*` sombreado em `L53` e ausência de `nss-dp`/`edma`/`asix`/`lan78xx` na denylist (`L2-P2-302`).
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L53-L84`):*
    ```sh
        ''|lo|ifb*|pppoe*|ppp*|br-*|wg*|tailscale*|zt*|tun*|tap*|veth*|sit*|gre*|gretap*|ip6tnl*|...
        tx1_dir="${ARK_ROOT:-}/sys/class/net/${iface}/queues/tx-1"
        [ -n "${ARK_ROOT:-}" ] || [ -d "$tx1_dir" ] || tx1_dir="/sys/class/net/${iface}/queues/tx-1"
    ...
            mtk_soc_eth|mt7530*|ess_edma|qca*|ag71xx|ar933x*|*dwmac*|stmmac*|bcm4908*|bcm63xx*|bgmac*|b53*|mvneta|mvpp2|fec|r8152|ax88179*|cdc_*|rndis_*|smsc*)
    ```
  - *Depois:* Remover `gretap*` (coberto por `gre*`), remover as 3 linhas mortas `L57/L67/L76`, e acrescentar `nss-dp|edma|asix|lan78xx` ao `case` da `L81`.
  - *Impacto:* Limpa avisos do `shellcheck`, remove 3 testes de filesystem mortos e amplia a proteção `AL-ARK-024` a alvos IPQ807x e adaptadores USB ASIX/Microchip.

### `ark_qos_shaper_units()` (`root/usr/lib/ark/qos-resources.sh:L88-L135`) — Nota: C

- **O que faz e papel arquitetural:** Calcula quantas "unidades de shaper" ativas dividem o orçamento global de RAM (`ark_qos_total_budget_kb`), contando direções ativas (`download > 0`, `upload > 0`) de todas as seções `sqm.*.enabled='1'` e multiplicando pelo nº de filas `tx-*` quando há `cake_mq` ativo ou potencial (com piso mínimo `2`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`, UCI `sqm`, `/sys/class/net/<dev>/queues/tx-*` e `/tmp/ark_sqm_cake_mq.state`. Imprime inteiro `>= 2` em stdout; exit code `0`.
- **Chamadores reais e ordem:** `qos-resources.sh:L140` (`ark_qos_direction_budget_bytes`), `modules/sqm.sh:L1909`, `tests/test_qos_resources.py` (8 testes).
- **Auditoria de engenharia:**
  - *Bug 1 (`L93`, `L2-P1-303`):* Chama `uci -q show sqm` **sem** `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` (em contraste direto com `ark_qos_egress_mq_eligible` na `L60`). Em chamadas sandbox com `ARK_ROOT` sem wrapper de `uci` no `PATH`, lê `/etc/config/sqm` do host.
  - *Bug 2 (`L109-L118`, `L2-P1-303`):* Inconsistência com `AL-ARK-024` (`ark_sqm_ifb_cake_mq_min_kbps=0` por padrão em `sqm.sh:L886-895`): se `ifb4$iface` possuir `tx-1` (ex.: criado manualmente/externamente ou remanescente) e a seção estiver em `qdisc=cake` (`mq=2`) num kernel `cake_mq` (`mq_candidate=1`), `L110` conta todas as `tx-*` de `ifb4$iface` como filhos `cake_mq` **mesmo com `ark_ifb_mq_min_kbps=0` (promoção IFB desativada)** e sem estar em `ark_sqm_cake_mq.state`, reduzindo artificialmente `memlimit` por N×!
  - *Detalhe menor (`L93-95`):* `awk -F=` trunca valores que contenham `=` (inofensivo para as 5 chaves lidas, mas frágil se novas opções com `=` forem adicionadas).
  - *POSIX/ash:* `local` dentro de `{ ... }` em pipeline (`L105`) funciona no BusyBox `ash` e `dash`, embora crie subshell (seguro porque o resultado é impresso em stdout).
- **Confronto com upstream:** Em `sqm-scripts`, `ifb4<iface>` padrão tem 1 TXQ (`tx-0`), e `cake_mq` só multiplica instâncias CAKE por `dev->num_tx_queues` quando a qdisc é efetivamente `cake_mq` (não `cake` simples).
- **Sugestão (Nota C < S):**
  - *Problema:* Falta `-c "$ARK_ROOT/etc/config"` no `uci` (`L93`) e superestimação de `dl_children` em `ifb4*` quando `ark_ifb_mq_min_kbps=0` (`L109-L112`, `L2-P1-303`).
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L93,L109-L112`):*
    ```sh
        uci -q show sqm 2>/dev/null | awk -F= '
    ...
                    if [ -d "${ARK_ROOT:-}/sys/class/net/ifb4$iface/queues/tx-1" ] && {
                        [ "$mq" = 1 ] || { [ "$mq" = 2 ] && [ "$mq_candidate" = 1 ]; } ||
                        grep -Fqx "ifb4$iface" "${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state" 2>/dev/null
                    }; then
    ```
  - *Depois:*
    ```sh
        uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show sqm 2>/dev/null | awk -F= '
    ...
                    ifb_min="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$sec.ark_ifb_mq_min_kbps" 2>/dev/null || echo 0)"
                    case "$ifb_min" in ''|*[!0-9]*) ifb_min=0 ;; esac
                    if [ -d "${ARK_ROOT:-}/sys/class/net/ifb4$iface/queues/tx-1" ] && {
                        [ "$mq" = 1 ] ||
                        { [ "$mq" = 2 ] && [ "$mq_candidate" = 1 ] && [ "$ifb_min" -gt 0 ]; } ||
                        grep -Fqx "ifb4$iface" "${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state" 2>/dev/null
                    }; then
    ```
  - *Impacto:* Respeita `ARK_ROOT` e alinha o cálculo de `memlimit` exatamente à política `AL-ARK-024`, evitando estrangular a memória de `cake` single-queue em `ifb4*` multi-TXQ.

### `ark_qos_direction_budget_bytes()` (`root/usr/lib/ark/qos-resources.sh:L137-L144`) — Nota: A

- **O que faz e papel arquitetural:** Divide `ark_qos_total_budget_kb` por `ark_qos_shaper_units` e devolve o orçamento de memória por direção/fila em bytes (`share * 1024`).
- **Contrato / forma correta de chamar:** Sem argumentos; chama `ark_qos_total_budget_kb` e `ark_qos_shaper_units`; imprime bytes em stdout; retorna `1` com mensagem em stderr se `share <= 0`.
- **Chamadores reais e ordem:** `qos-resources.sh:L148` (`ark_qos_cake_memlimit`), `ark_hfsc_fqcodel.qos:L130`, `modules/sqm.sh:L1905`, `tests/test_qos_resources.py:L68,L77`.
- **Auditoria de engenharia:** Limpa e determinística. Única fragilidade menor (`L2-P2-302`): não valida se `units` é numérico `> 0` antes de `$((budget / units))` (`L141` — se `awk` falhar ou estiver ausente, causa erro de sintaxe aritmética no shell).
- **Confronto com upstream:** Valor máximo (`524288 / 2 * 1024 = 268.435.456` bytes = 256 MiB) cabe folgadamente em `int32` e no `u32` de `TCA_CAKE_MEMORY` / `TCA_FQ_CODEL_MEMORY_LIMIT` (`sch_fq_codel.c:L438`, cap `2 GiB`).
- **Sugestão (Nota A < S):**
  - *Problema:* Falta de guarda numérica em `$units` antes da divisão aritmética (`L2-P2-302`).
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L140-L141`):*
    ```sh
        units="$(ark_qos_shaper_units)"
        share=$((budget / units))
    ```
  - *Depois:*
    ```sh
        units="$(ark_qos_shaper_units)"
        case "$units" in ''|*[!0-9]*) units=2 ;; esac
        [ "$units" -ge 2 ] || units=2
        share=$((budget / units))
    ```
  - *Impacto:* Previne abort por erro aritmético em ambientes degradados sem `awk`.

### `ark_qos_cake_memlimit()` (`root/usr/lib/ark/qos-resources.sh:L146-L154`) — Nota: S

- **O que faz e papel arquitetural:** Formata o retorno em bytes de `ark_qos_direction_budget_bytes()` para a sintaxe compacta do parâmetro `memlimit` do `tc qdisc ... cake` (`<N>M` se múltiplo exato de 1 MiB, senão `<N>K`).
- **Contrato / forma correta de chamar:** Sem argumentos; propaga falha (`|| return 1`) de `ark_qos_direction_budget_bytes`; imprime string sem `\n` (ex.: `4M`, `2730K`).
- **Chamadores reais e ordem:** `common.sh:L958` (`ark_cake_memlimit`), `modules/sqm.sh:L1910`.
- **Auditoria de engenharia:** POSIX puro, sem forks extras, sem perda de precisão (arredonda para baixo em KiB mantendo a soma abaixo do teto global).
- **Confronto com upstream:** Verificado em `iproute2` v6.12.0 `tc/q_cake.c:L84,L99` + `tc/tc_util.c` (`get_size`): `memlimit` aceita sufixos `K` (`1024`) e `M` (`1048576`). **Correto.**
- **Sugestão:** Nenhuma (Nota S).

### `ark_qos_ctinfo_fallback()` (`root/usr/lib/ark/qos-resources.sh:L156-L159`) — Nota: S

- **O que faz e papel arquitetural:** Registra no syslog (`logger -t ARK-QoS`) que `act_ctinfo` está indisponível e que o SQM continuará operando sem restauração DSCP bidirecional, retornando `1`.
- **Contrato / forma correta de chamar:** Sem argumentos; saída vazia; sempre retorna `1`.
- **Chamadores reais e ordem:** `qos-resources.sh:L163,L167,L180` (chamada interna por `ark_qos_install_ctinfo`).
- **Auditoria de engenharia:** POSIX puro, tolerante à ausência de `logger` (`2>/dev/null || true`).
- **Confronto com upstream:** Compatível com `logd`/`logger` do OpenWrt.
- **Sugestão:** Nenhuma (Nota S).

### `ark_qos_install_ctinfo()` (`root/usr/lib/ark/qos-resources.sh:L161-L184`) — Nota: B

- **O que faz e papel arquitetural:** Carrega `act_ctinfo` e instala filtros `tc ingress` (`parent ffff:`) para IPv4 (`$ip_pref`) e IPv6 (`$ip6_pref`) restaurando o DSCP dos 6 bits inferiores de `ct->mark` (`0x3f`) condicionado ao bit de validade `0x80` (`action ctinfo dscp 0x0000003f 0x00000080 continue`), com rollback atômico se um dos protocolos falhar.
- **Contrato / forma correta de chamar:** `$1=dev`, `$2=ip_pref`, `$3=ip6_pref`, `$4=tc_cmd` (default `tc`), `$5=small` (`0`=todos os tamanhos, `1`=apenas `<= 511B`; default `0`). Lê `ARK_ROOT`. Retorna `0` se ambos instalados, `1` + log de fallback caso contrário.
- **Chamadores reais e ordem:**
  1. `qos-ingress.sh:L50`: `ark_qos_install_ctinfo "$dev" 4 5 "$tc_cmd" 0 || true` — ordem e `small=0` corretos (evita reordenação intra-fluxo por tamanho de pacote!).
  2. `tests/test_qos_resources.py:L170`.
- **Auditoria de engenharia:**
  - *Validação de entrada (`L2-P2-302`):* Não valida `$dev`, `$ip_pref` nem `$ip6_pref` (ao contrário de `ark_qos_ingress_policy`).
  - *Sandbox (`L164`, `L2-P2-301`):* Executa `modprobe -q act_ctinfo` mesmo quando `ARK_ROOT` está definido.
  - *Log espúrio no rollback (`L178-L179`, `L2-P2-302`):* Falta `SILENT=1` nos `filter del` de rollback; quando `$tc_cmd` é `tc_wrapper` (do `ark_hfsc_fqcodel.qos`), deletar o filtro que falhou emite `sqm_error` falso no syslog.
  - *Herdado (`L2-P1-302`):* Chama `ark_qos_module_present act_ctinfo` (`L163`), sujeito a falso negativo se `act_ctinfo` for built-in (`=y`).
  - *Coexistência de `ct mark` com `mwan3`:* Verificado em `openwrt/packages` (`openwrt-24.10/net/mwan3/files/etc/config/mwan3:L5`) que o `mmx_mask` padrão do `mwan3` é `0x3F00` (bits 8..13), **sem colisão** com o byte inferior `0x000000ff` (`0x3f` + `0x80`) usado aqui!
- **Confronto com upstream:**
  - Verificado em `net/sched/act_ctinfo.c:L30-69,L119-137` (Linux v6.12) e `iproute2` v6.12.0 `tc/m_ctinfo.c:L68-80`: `action ctinfo dscp 0x0000003f 0x00000080 continue` configura `dscpmask=0x3f`, `dscpmaskshift=0`, `dscpstatemask=0x80`. No kernel (`L36-37`), calcula `newdscp = (((ct->mark & 0x3f) >> 0) << 2) & ~INET_ECN_MASK`, preservando ECN (`ipv4_change_dsfield`/`ipv6_change_dsfield` com `INET_ECN_MASK`). Em `tc ingress`, como `nf_ct_get()` é `NULL`, `L120-131` faz lookup direto em `nf_conntrack_find_get()`. **Bitmath 100% exato** para `0xa0` (CS4), `0xa2` (AF41), `0x88` (CS1) e `0x80` (CS0)!
  - Empacotamento: `openwrt-24.10/.../netsupport.mk:L870-877` fornece `act_ctinfo.ko` em `kmod-sched-ctinfo` (presente em `Makefile:L12`).
- **Sugestão (Nota B < S):**
  - *Antes (`root/usr/lib/ark/qos-resources.sh:L162-L169,L177-L182`):*
    ```sh
        local dev="$1" ip_pref="$2" ip6_pref="$3" tc_cmd="${4:-tc}" small="${5:-0}" failed=0
        ark_qos_module_present act_ctinfo || { ark_qos_ctinfo_fallback; return 1; }
        if ! modprobe -q act_ctinfo 2>/dev/null; then
    ...
        if [ "$failed" = 1 ]; then
            "$tc_cmd" filter del dev "$dev" parent ffff: pref "$ip_pref" 2>/dev/null || true
            "$tc_cmd" filter del dev "$dev" parent ffff: pref "$ip6_pref" 2>/dev/null || true
    ```
  - *Depois:* Validar `$dev`, `$ip_pref`, `$ip6_pref` via `case`, guardar `modprobe` sob `[ -z "${ARK_ROOT:-}" ]`, e prefixar `SILENT=1` nos `filter del` de rollback (com `SILENT=0` logo depois).
  - *Impacto:* Evita ruído de log em rollback via `tc_wrapper`, protege contra chamadas diretas com argumentos inválidos e evita tocar o kernel do host em sandbox.

---

## 3. `root/usr/lib/sqm/ark_hfsc_fqcodel.qos` e `ark_hfsc_fqcodel.qos.help`

**Funções encontradas em `ark_hfsc_fqcodel.qos`: 9 | Funções auditadas: 9/9**

```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/sqm/ark_hfsc_fqcodel.qos
# 13:ark_hfsc_apply_filters() {
# 50:ark_hfsc_detect_wan_net() {
# 68:ark_hfsc_detect_wan_profile() {
# 91:ark_hfsc_wire_equiv_rate() {
# 113:ark_hfsc_build_tree() {
# 312:egress() {
# 319:ingress() {
# 334:sqm_prepare_script() {
# 341:sqm_stop() {
```

**Bloco de cabeçalho (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L1-L11`):**
- `SUPPORT_MQ=0` (`L7`) cumpre o contrato de `sqm-scripts/src/start-sqm:L56` (`[ "${SUPPORT_MQ:-0}" -eq "1" ] || USE_MQ=0`).
- `L8`: `. ${SQM_LIB_DIR}/defaults.sh` (falta aspas em `"${SQM_LIB_DIR}"`, `SC2086`).
- `L10-L11`: `. "${ARK_LIB_DIR:-/usr/lib/ark}/qos-resources.sh" || return 1` e `qos-ingress.sh || return 1`. **Atenção ao contrato `sqm-scripts/src/start-sqm:L53`:** `start-sqm` executa `. "${SQM_LIB_DIR}/$SCRIPT"` sem verificar `$?` e sem `set -e`. Se `qos-resources.sh` ou `qos-ingress.sh` faltar, `return 1` interrompe o script antes de definir `egress()`/`ingress()`, e `sqm_start_default` (`functions.sh:L455-483`) apenas emite aviso e retorna `0`, gravando `STATE_FILE` sem shaper (`L2-P2-303`)!

### `ark_hfsc_apply_filters()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L13-L48`) — Nota: B

- **O que faz e papel arquitetural:** Instala a árvore de filtros `cls_u32` na raiz HFSC (`parent 1:`) classificando tráfego nas 3 folhas: `1:30` (CS1 Bulk), `1:10` (Real-Time: CS4 todos os tamanhos; em egress CS5/EF/CS6/CS7 `<= 511B`; ICMP/ICMPv6 `<= 511B`, TCP SYN `<= 127B`, UDP DNS 53 e NTP 123 `<= 511B`), deixando o restante cair no `default 20` (`1:20` Turbo) — além de 4 filtros explícitos UDP 443 -> `1:20`.
- **Contrato / forma correta de chamar:** `$1=tdev` (`$IFACE` ou `$DEV`), `$2=dir_mode` (`egress`|`ingress`, default `egress`). Requer `$TC` (`tc_wrapper`), qdisc raiz `1:` HFSC e classes `1:10`, `1:20`, `1:30` já criadas. Exit code `0` ou `1` (aborta no primeiro filtro que falhar).
- **Chamadores reais e ordem:** `ark_hfsc_fqcodel.qos:L308` (`ark_hfsc_build_tree`), `tests/test_sqm_reliability.py:L345`.
- **Auditoria de engenharia:**
  - *Bitmath verificado:*
    - `L17` (`ip tos 0x20 0xfc` = CS1) e `L18` (`u16 0x0200 0x0fc0 at 0` = IPv6 CS1 `0x08 << 6`): **Exato.**
    - `L21` (`ip tos 0x80 0xfc` = CS4) e `L22` (`u16 0x0800 0x0fc0 at 0` = IPv6 CS4 `0x20 << 6`): **Exato.**
    - `L24-27` (`0xa0/0xe0` = DSCP 40..47 CS5/EF; `0xc0/0xc0` = DSCP 48..63 CS6/CS7; `0x0a00/0x0e00` e `0x0c00/0x0c00` IPv6; `u16 0x0000 0xfe00 at 2/4` = `<= 511B`): **Exato.** Observação: AF41 (DSCP 34 / ToS `0x88`) intencionalmente cai em `1:20` Turbo para não saturar a curva RT `1:10`, porém fluxos TCP com CS6 (como `https-dns-proxy` marcado por `15-ark-dscp-priority.nft:L136,138`) podem sofrer reordenação intra-fluxo se um handshake TLS ClientHello (`> 511B`, ex. com X25519MLKEM768) for para `1:20` enquanto segmentos `<= 511B` vão para `1:10`.
    - `L32-33` (ICMP/ICMPv6 `<= 511B`), `L35` (IPv6 TCP SYN `at 53 = 40+13`, payload `<= 127B`), `L40-43` (IPv6 UDP 53 `0x0035` e 123 `0x007b` em `at 40/42`): **Exato.**
  - *Defeito 1 — 4 filtros mortos no fast-path (`L44-L47`, `L2-P2-303`):* A qdisc HFSC raiz já tem `default 20` (`L284`) e não há nenhum filtro após `L47`. Os 4 filtros UDP 443 -> `1:20` são 100% redundantes (código morto) e adicionam 2 avaliações `u32` extras em todo pacote não casado.
  - *Defeito 2 — Performance de cadeia linear `u32` (`L17-L47`, `L2-P1-312`):* Todos os 13 filtros IPv4 (e 13 IPv6) formam uma lista ligada linear em `cls_u32` sem tabela hash. Cada pacote de download/upload TCP normal (95%+ do tráfego em Gigabit) percorre todos os 11–13 filtros antes de cair em `default 20`.
  - *Defeito 3 — IPv4 `IHL == 5` assumido sem verificação (`L34,L36-39`, `L2-P2-303`):* `L34` lê TCP flags em `at 33` (`20+13`), e `match ip sport`/`dport` em `iproute2` `tc/f_u32.c:L521-526` compila para offset fixo `20`/`22` (sem validar `match ip ihl 0x05 0x0f`). Em pacotes IPv4 com opções (`IHL > 5`), lê bytes errados.
- **Confronto com upstream:** Verificado em `iproute2` v6.12.0 `tc/f_u32.c:L498-527` e `net/sched/sch_hfsc.c:L1131-1176` (`hfsc_classify()`).
- **Sugestão (Nota B < S):**
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L34,L44-L47`):*
    ```sh
        $TC filter add dev "$tdev" parent 1: protocol ip prio 5 u32 match ip protocol 6 0xff match u16 0x0000 0xff80 at 2 match u8 0x02 0x02 at 33 flowid 1:10 2>/dev/null || return 1
    ...
        $TC filter add dev "$tdev" parent 1: protocol ip prio 5 u32 match ip protocol 17 0xff match ip sport 443 0xffff flowid 1:20 2>/dev/null || return 1
        $TC filter add dev "$tdev" parent 1: protocol ip prio 5 u32 match ip protocol 17 0xff match ip dport 443 0xffff flowid 1:20 2>/dev/null || return 1
        $TC filter add dev "$tdev" parent 1: protocol ipv6 prio 6 u32 match ip6 protocol 17 0xff match u16 0x01bb 0xffff at 40 flowid 1:20 2>/dev/null || return 1
        $TC filter add dev "$tdev" parent 1: protocol ipv6 prio 6 u32 match ip6 protocol 17 0xff match u16 0x01bb 0xffff at 42 flowid 1:20 2>/dev/null || return 1
    ```
  - *Depois:* Remover `L44-L47`; adicionar `match ip ihl 0x05 0x0f` em `L34,L36-39`; e inserir fast-path `match ip protocol 6 0xff match ip tos 0x00 0xfc match u16 0x0200 0xfe00 at 2 flowid 1:20` (TCP CS0 `>= 512B`, ou `> 127B`) logo após `prio 4` para evitar 8+ lookups `u32` por pacote TCP bulk.
  - *Impacto:* Reduz significativamente o custo de CPU por pacote em `hfsc_classify` em links Gigabit e elimina risco de leitura fora de offset em pacotes com IP options.

### `ark_hfsc_detect_wan_net()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L50-L66`) — Nota: B

- **O que faz e papel arquitetural:** Mapeia um dispositivo de rede (`$dev`, ex. `ifb4pppoe-wan`, `eth0.10`, `wan`) para o nome da seção UCI de rede (`wan`, `wan1..wan4`), usado para buscar o perfil de mídia da WAN.
- **Contrato / forma correta de chamar:** `$1=dev`; usa `uci`; imprime nome da interface UCI sem `\n` (default `'wan'`); exit code `0`.
- **Chamadores reais e ordem:** `ark_hfsc_fqcodel.qos:L123` (`ark_hfsc_build_tree`, passando `"$IFACE"`).
- **Auditoria de engenharia:**
  - *Higiene (`L2-P2-303`):* (1) `local ... proto` na `L51` não é usado; (2) `uci -q get` (`L59`) não passa `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}`; (3) lista hardcoded `wan wan1 wan2 wan3 wan4` (`L58`) ignora nomes UCI customizados (`wan_fiber`, `wwan`, `starlink`, `wanb`).
  - *Segurança:* Sem riscos de injeção (`$dev` só comparado com `=`).
- **Confronto com upstream:** No OpenWrt 21.02+, `network.<sec>.device` substituiu `ifname`; o fallback `device || ifname` na `L59` cobre corretamente OpenWrt 19.07–25.12.
- **Sugestão (Nota B < S):**
  - *Problema:* Lista hardcoded `wan..wan4`, `local proto` não usado e `uci` sem `-c "$ARK_ROOT/etc/config"` (`L2-P2-303`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L51,L58-L65`):*
    ```sh
        local dev="$1" sec d proto
    ...
        for sec in wan wan1 wan2 wan3 wan4; do
            d="$(uci -q get "network.$sec.device" 2>/dev/null || uci -q get "network.$sec.ifname" 2>/dev/null || true)"
            if [ "$d" = "$dev" ] || [ "$sec" = "$dev" ]; then
                printf '%s' "$sec"
                return 0
            fi
        done
    ```
  - *Depois:*
    ```sh
        local dev="$1" sec d
        for sec in $(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=interface$/\1/p'); do
            [ "$sec" = "loopback" ] && continue
            d="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "network.$sec.device" 2>/dev/null || uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "network.$sec.ifname" 2>/dev/null || true)"
            if [ "$d" = "$dev" ] || [ "$sec" = "$dev" ]; then
                printf '%s' "$sec"
                return 0
            fi
        done
    ```
  - *Impacto:* Suporte completo a Multi-WAN com nomes customizados e isolamento de `ARK_ROOT`.

### `ark_hfsc_detect_wan_profile()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L68-L89`) — Nota: C

- **O que faz e papel arquitetural:** Determina o perfil de link da WAN (`mobile_starlink`, `xpon_bridge`, `xpon_vlan`, `dhcp_cable`) consultando flags Starlink, presets salvos em `equipe_dashboard` e heurística por `network.<wan_net>.proto`/`device`.
- **Contrato / forma correta de chamar:** `$1=wan_net`; lê global `$IFACE` e UCI `equipe_dashboard`, `starlink_telemetry`, `network`; imprime perfil sem `\n`; exit code `0`.
- **Chamadores reais e ordem:** `ark_hfsc_fqcodel.qos:L124` (`ark_hfsc_build_tree`).
- **Auditoria de engenharia:**
  - *Bug Multi-WAN (`L72-L77`, `L2-P1-305`):* As flags globais `equipe_dashboard.main.starlink_mode`, `equipe_dashboard.settings.starlink_mode` e `starlink_telemetry.global.enabled` são avaliadas **antes** do preset por WAN (`saved_preset` na `L78`). Num roteador Multi-WAN com `wan` = Fibra GPON (`saved_preset=xpon_bridge`) e `wan2` = Starlink failover (`starlink_telemetry.global.enabled=1`), a WAN de Fibra recebe forçadamente o perfil `mobile_starlink`! Isso altera `rt_d` (`1ms` -> `4ms`), `rt_target` (`2.5ms` -> `5ms`), `turbo_target` (`3ms` -> `7.5ms`), `rt_pct` (`10%` -> `25%`), `wire_equiv_rate` (`940` -> `955` se não `pppoe*`) e `stab` fallback!
  - *Sandbox (`L71-83`):* Faltam flags `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` nas 6 invocações de `uci`.
- **Confronto com upstream:** Arquitetura Multi-WAN do OpenWrt (`mwan3` + múltiplas seções `sqm`) exige configuração estritamente por interface/seção, nunca override global sobre todas as interfaces.
- **Sugestão (Nota C < S):**
  - *Problema:* Flag global Starlink atropela perfil explícito de outras WANs em Multi-WAN (`L2-P1-305`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L71-L81`):*
    ```sh
        saved_preset="$(uci -q get "equipe_dashboard.wan_profiles.$wan_net" 2>/dev/null || uci -q get "equipe_dashboard.${wan_net}.preset" 2>/dev/null || true)"
        if [ "$(uci -q get "equipe_dashboard.main.starlink_mode" 2>/dev/null)" = "1" ] || \
           [ "$(uci -q get "equipe_dashboard.settings.starlink_mode" 2>/dev/null)" = "1" ] || \
           [ "$(uci -q get "starlink_telemetry.global.enabled" 2>/dev/null)" = "1" ]; then
            printf 'mobile_starlink'
            return 0
        fi
        if [ -n "$saved_preset" ] && [ "$saved_preset" != "auto" ] && [ "$saved_preset" != "custom" ]; then
            printf '%s' "$saved_preset"
            return 0
        fi
    ```
  - *Depois:* Checar `saved_preset` **primeiro** (se definido e diferente de `auto`/`custom`, respeitar a escolha por WAN), e só aplicar o fallback global `starlink_mode`/`starlink_telemetry` se `wan_net` corresponder à interface configurada em `starlink_telemetry.global.wan_iface` (ou se houver apenas 1 WAN ativa e `saved_preset` for `auto`/vazio).
  - *Impacto:* Restaura calibração correta de Fibra GPON/Cabo em cenários Multi-WAN com backup Starlink.

### `ark_hfsc_wire_equiv_rate()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L91-L111`) — Nota: A

- **O que faz e papel arquitetural:** Reduz a taxa nominal (`raw_rate` em kbit/s) em 6,0% (`* 940 / 1000`) para `xpon_bridge`/`xpon_vlan`/`pppoe*` ou 4,5% (`* 955 / 1000`) para Ethernet/outros quando `LINKLAYER != none` e `raw_rate >= 20000`, compensando a subcontagem de cabeçalhos L1/L2/L3/L4 em super-pacotes GSO/GRO de 8 KB sob `tc stab`.
- **Contrato / forma correta de chamar:** `$1=raw_rate` (inteiro kbit/s), `$2=prof` (perfil WAN). Lê globais `LINKLAYER` e `IFACE`. Imprime taxa ajustada em stdout; exit code `0`.
- **Chamadores reais e ordem:** `ark_hfsc_fqcodel.qos:L126` (`ark_hfsc_build_tree`).
- **Auditoria de engenharia:**
  - *POSIX/Aritmética:* Verificado em `openwrt-24.10/package/utils/busybox/Config-defaults.in:L3174` que `BUSYBOX_DEFAULT_FEATURE_SH_MATH_64` é habilitado no OpenWrt, evitando overflow 32-bit em `raw_rate * 940` mesmo em 10 Gbps (`10000000 * 940 = 9.4e9`).
  - *Trade-off de engenharia:* Para fluxos não-GSO (UDP/QUIC sem GSO ou pacotes de 1 MTU), o `stab` já contabiliza o `overhead` por pacote, portanto a redução fixa de 4,5–6,0% sub-utiliza ligeiramente o link em tráfego puramente UDP/sem GSO — mas evita estouro de fila no ONT/BRAS durante downloads/uploads TCP GSO de 8 KB.
- **Confronto com upstream (mecanismo confirmado no Kernel v6.12!):**
  - Em `net/core/dev.c:L3740-3783` (`qdisc_pkt_len_init`), o kernel inicialmente soma `(gso_segs - 1) * hdr_len` a `qdisc_skb_cb(skb)->pkt_len`.
  - **Porém**, quando `tc stab` está anexado (`sch->stab != NULL`), `qdisc_calculate_pkt_len()` (`include/net/sch_generic.h:L837-846`) chama `__qdisc_calculate_pkt_len()` (`net/sched/sch_api.c:L569-595`), cuja linha `L574` faz `pkt_len = skb->len + stab->szopts.overhead;`, **sobrescrevendo** `pkt_len` a partir de `skb->len` cru e perdendo tanto `(gso_segs - 1) * hdr_len` quanto `(gso_segs - 1) * overhead`!
  - Para um super-pacote GSO de 8192 B (~5–6 segmentos), a perda real é de `~4,6 × (40..60B + 44B) / 8192B ≈ 4,7%–5,8%` sobre PPPoE/GPON. **O mecanismo descrito no comentário `L103` é 100% real e verificado no Linux v6.12.**
- **Sugestão (Nota A < S):**
  - *Problema:* Redução fixa de 4,5–6,0% sub-utiliza ligeiramente links sem GSO ou já descontados manualmente pelo usuário.
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L97-L100`):*
    ```sh
        if [ "$ll" = "none" ] || [ "$raw_rate" -lt 20000 ]; then
            printf '%s' "$raw_rate"
            return 0
        fi
    ```
  - *Depois:*
    ```sh
        if [ "$ll" = "none" ] || [ "$raw_rate" -lt 20000 ] || [ "${ARK_HFSC_SKIP_WIRE_COMP:-0}" = "1" ]; then
            printf '%s' "$raw_rate"
            return 0
        fi
    ```
  - *Impacto:* Mantém a compensação validada contra `__qdisc_calculate_pkt_len` por padrão e oferece opt-out determinístico para cenários sem GSO.

### `ark_hfsc_build_tree()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L113-L310`) — Nota: C

- **O que faz e papel arquitetural:** Constrói a hierarquia completa HFSC (`1:` -> `1:1` -> `1:10` RT, `1:20` Turbo, `1:30` Bulk) com 3 folhas `fq_codel` (`110:`, `120:`, `130:`), calibra curvas/alvos/quantums por perfil e velocidade, ajusta `txqueuelen`/GSO/GRO, calcula `stab`, reparte o orçamento de memória global (`1/4`, `1/2`, `1/4`) e aplica os filtros `u32`.
- **Contrato / forma correta de chamar:** `$1=tdev` (`$IFACE` ou `$DEV`), `$2=rate` (kbit/s), `$3=ecn_opt` (`ecn`|`noecn`|`""`), `$4=dir_mode` (`egress`|`ingress`). Lê globais `IFACE`, `LINKLAYER`, `UPLINK`, `DOWNLINK`, `TC`, `IP`, `SILENT`. Requer `qos-resources.sh` e `sqm-scripts/functions.sh` (`get_stab_string`). Retorna `0` ou `1`.
- **Chamadores reais e ordem:** `ark_hfsc_fqcodel.qos:L313` (`egress()`), `ark_hfsc_fqcodel.qos:L324` (`ingress()`), `tests/test_sqm_reliability.py:L345`.
- **Auditoria de engenharia:**
  - *Bug 1 — Ingress apaga calibração Starlink/LTE/5G e Cabo (`L187-L210`, `L2-P1-304`):* O bloco `if [ "$dir_mode" = "ingress" ]` sobrescreve incondicionalmente `rt_target`, `rt_interval`, `turbo_target`, `turbo_interval` e `rt_pct` calculados em `L141-L182`. Em Starlink >= 200 Mbps, `rt_target=5ms/100ms` e `turbo_target=7.5ms/150ms` são destruídos e trocados por `2.5ms/50ms` e `5ms/100ms`, causando drops espúrios em handovers orbitais de 15 s.
  - *Bug 2 — Sobrescrita destrutiva de `stab_args` (`L261-L273`, `L2-P1-306`):* Em qualquer link `pppoe*` (inclusive **ADSL/VDSL PPPoE com `linklayer atm` + `mpu 64`**!), `case "$stab_args"` casa `*"mpu 64"*` (ou `*"overhead 34"*`) e substitui **toda** a string `stab_args` por `stab mtu 2047 tsize 512 mpu 84 overhead 44 linklayer ethernet`, destruindo `linklayer atm`, `STAB_MTU` e `OVERHEAD` definidos pelo usuário!
  - *Bug 3 — Contradição L4S `noecn` na folha `1:10` (`L291`, `L2-P1-309`):* `15-ark-dscp-priority.nft:L62-63` promove pacotes L4S `ECT(1)` para `CS4`, que entra em `1:10` (`L21-22`), onde `L291` fixa `noecn`, impossibilitando marcação CE (violando RFC 9332).
  - *Defeito 4 — Logs `sqm_error` espúrios via wrappers `ip_wrapper`/`tc_wrapper` (`L244-255,L291,L301`, `L2-P2-303`):* Chama `${IP:-ip}` (`gso_ipv4_max_size`, `gro_ipv4_max_size` — só existem em Linux >= 6.3) e `$TC` (fallback `noecn` e `drop_batch`) **sem** `SILENT=1`, gerando erros `sqm_error` no syslog via `cmd_wrapper` (`functions.sh:L145-158`) em todo OpenWrt <= 23.05 (kernel 5.10/5.15).
  - *Defeito 5 — Código morto e ignorância de `IECN=NOECN` (`L131,L137,L193,L200,L207,L294,L297-298`, `L2-P2-303`):* `total_ram_kb` (`L131`) nunca é lido (fork desperdiçado); `ce_thresh` é sempre `""` (código morto); `L294` força `ecn_opt="ecn"` no ingress >= 20 Mbps ignorando `IECN=NOECN` explícito do usuário.
  - *Nota positiva:* As curvas HFSC (`L227-236,L285-288`) satisfazem admissibilidade RT (`rt_m1 <= rate`, `rt_rate <= 45% * rate`), e a soma de `memory_limit` (`mem_rt + mem_turbo + mem_rt = 100%` de `direction_budget`) respeita rigorosamente o orçamento global.
- **Confronto com upstream:**
  - `sch_hfsc.c` (v6.6 e v6.12, `L920-1080`): `sc`, `rt m1 d m2`, `ls m2`, `ul rate` válidos.
  - `sch_fq_codel.c` (v6.6 e v6.12, `L353-450`): `limit`, `flows`, `quantum`, `target`, `interval`, `noecn`/`ecn`, `memory_limit`, `drop_batch`, `ce_threshold`, `ce_threshold_selector` todos válidos (`drop_batch 64` já é o default do kernel).
  - `iproute2` v6.12.0 `lib/utils.c:L1613-1638` (`get_time` usa `strtod`): valores fracionários `2.5ms`, `3.5ms`, `7.5ms` são **100% válidos**.
  - `gso_ipv4_max_size`/`gro_ipv4_max_size`: introduzidos no Linux 6.3 (inexistentes em 4.14/5.4/5.10/5.15 -> requer `SILENT=1`).
- **Sugestão (Nota C < S):**
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L131,L187-L188,L244-L255,L261-L273`):*
    ```sh
        total_ram_kb="$(ark_qos_memory_kb)"
    ...
        if [ "$dir_mode" = "ingress" ]; then
            if [ "${rate:-0}" -ge 200000 ]; then
    ...
                    ${IP:-ip} link set dev "$tdev" gso_ipv4_max_size 8192 2>/dev/null || true
    ...
                    case "$stab_args" in
                        *"overhead 34"*|*"mpu 64"*)
                            stab_args="stab mtu 2047 tsize 512 mpu 84 overhead 44 linklayer ethernet"
                            ;;
                    esac
    ```
  - *Depois:* (1) Remover `total_ram_kb` e `ce_thresh` morto; (2) aplicar o ajuste de `dir_mode="ingress"` **somente** quando `wan_prof` não for `mobile_starlink|starlink|lte|5g` (preservando os targets de satélite/celular, ou somando margem ao target do perfil); (3) na `L268`, só normalizar `stab_args` se `LINKLAYER=ethernet` (nunca sobrescrever `atm`) e se `OVERHEAD` não tiver sido explicitamente customizado pelo usuário; (4) prefixar `SILENT=1` antes de `${IP:-ip}` opcional e antes dos primeiros `$TC qdisc add` com fallback (`L291,L301`), resetando `SILENT=0` após o bloco.
  - *Impacto:* Preserva latência/estabilidade em Starlink/LTE/ADSL-ATM, elimina spam de `sqm_error` em OpenWrt <= 23.05 e corta um fork redundante por direção.

### `egress()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L312-L317`) — Nota: B

- **O que faz e papel arquitetural:** Hook padrão exigido por `sqm-scripts/src/functions.sh:L455-464` (`sqm_start_default`) para montar o shaper de upload (`$IFACE`, `$UPLINK`) e disparar a sincronização NAPI/BQL/gaming ports (`ark_sync_gaming_ports_and_bql`).
- **Contrato / forma correta de chamar:** Sem argumentos; chamado por `sqm_start_default` quando `UPLINK != 0`; lê `IFACE`, `UPLINK`, `EECN`; retorna `0` ou `1`.
- **Chamadores reais e ordem:** `sqm-scripts/src/functions.sh:L458` (`sqm_start_default`, antes de `ingress()`).
- **Auditoria de engenharia:**
  - *Higiene (`L2-P2-303`):* (1) `L313`: `${EECN}` sem aspas (`SC2086`); (2) `L314-315`: caminho `/usr/lib/ark/modules/sqm.sh` hardcoded em vez de `"${ARK_LIB_DIR:-/usr/lib/ark}/modules/sqm.sh"` (inconsistente com `L10-11`); (3) **ordem de execução:** como `egress()` roda *antes* de `ingress()` em `sqm_start_default`, `ifb4$IFACE` ainda não existe quando `ark_sync_gaming_ports_and_bql` itera `/sys/class/net/ifb*` (`sqm.sh:L422`), e em configuração download-only (`UPLINK=0`, `DOWNLINK > 0`) `egress()` nunca é chamada (deixando `ark_sync_gaming_ports_and_bql` sem executar).
- **Confronto com upstream:** Assinatura `egress()` compatível com `tohojo/sqm-scripts` `src/functions.sh:L455-464` e `src/simple.qos`.
- **Sugestão (Nota B < S):**
  - *Problema:* `${EECN}` sem aspas (`SC2086`), `/usr/lib/ark/modules/sqm.sh` hardcoded e sincronização NAPI/BQL ignorada em SQM download-only (`L2-P2-303`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L312-L317`):*
    ```sh
    egress() {
        ark_hfsc_build_tree "$IFACE" "$UPLINK" "$(get_ecn ${EECN})" "egress" || return 1
        if [ -f /usr/lib/ark/modules/sqm.sh ]; then
            ( . /usr/lib/ark/modules/sqm.sh && ark_sync_gaming_ports_and_bql ) >/dev/null 2>&1 || true
        fi
    }
    ```
  - *Depois:*
    ```sh
    egress() {
        local sqm_mod="${ARK_LIB_DIR:-/usr/lib/ark}/modules/sqm.sh"
        ark_hfsc_build_tree "$IFACE" "$UPLINK" "$(get_ecn "${EECN}")" "egress" || return 1
        if [ -f "$sqm_mod" ] && [ "${DOWNLINK:-0}" -eq 0 ] 2>/dev/null; then
            ( . "$sqm_mod" && ark_sync_gaming_ports_and_bql ) >/dev/null 2>&1 || true
        fi
    }
    ```
  - *Impacto:* Corrige `SC2086`, respeita `ARK_LIB_DIR` e, combinado à chamada final em `ingress()`, evita rodar o sync antes de `ifb4$IFACE` existir ou pulá-lo em download-only.

### `ingress()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L319-L332`) — Nota: A

- **O que faz e papel arquitetural:** Hook padrão exigido por `sqm_start_default` para montar o shaper de download no IFB (`$DEV`, `$DOWNLINK`): recria qdisc `ffff: ingress` em `$IFACE`, constrói árvore HFSC em `$DEV`, sobe `$DEV`, instala a política de confiança WAN (`ark_qos_ingress_policy "$IFACE" 1:20 "$TC"`) e instala o redirecionamento `mirred` em `prio 10`.
- **Contrato / forma correta de chamar:** Sem argumentos; chamado por `sqm_start_default` quando `DOWNLINK != 0` (após `DEV=$(get_ifb_for_if $IFACE)` e `verify_qdisc ingress`); lê `IFACE`, `DEV`, `DOWNLINK`, `IECN`, `TC`, `IP`; retorna `0` ou `1`.
- **Chamadores reais e ordem:** `sqm-scripts/src/functions.sh:L471` (`sqm_start_default`).
- **Auditoria de engenharia:**
  - *Excelente sequência:* `ark_hfsc_build_tree "$DEV"` -> `ip link set "$DEV" up` -> `ark_qos_ingress_policy "$IFACE" 1:20 "$TC"` -> `mirred prio 10`. Nenhum pacote é redirecionado ao IFB antes de a árvore HFSC e a fronteira DSCP estarem prontas.
  - *Higiene menor (`L2-P2-303`):* `L324` deixa `${IECN}` sem aspas (`SC2086`).
- **Confronto com upstream:** Alinhado com `tohojo/sqm-scripts` `src/simple.qos` (`ingress()` cria `ffff: ingress` + qdisc no `$DEV` + `mirred egress redirect dev $DEV`). `flowid 1:1` na ação `mirred` (`L331`) é padrão `sqm-scripts`.
- **Sugestão (Nota A < S):**
  - *Problema:* `${IECN}` sem aspas (`SC2086`, `L2-P2-303`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L324`):*
    ```sh
        ark_hfsc_build_tree "$DEV" "$DOWNLINK" "$(get_ecn ${IECN})" "ingress" || return 1
    ```
  - *Depois:*
    ```sh
        ark_hfsc_build_tree "$DEV" "$DOWNLINK" "$(get_ecn "${IECN}")" "ingress" || return 1
    ```
  - *Impacto:* Elimina word-splitting potencial e fecha aviso `SC2086`.

### `sqm_prepare_script()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L334-L339`) — Nota: A

- **O que faz e papel arquitetural:** Hook opcional invocado por `sqm_start_default` (`functions.sh:L443`) para carregar `sch_hfsc` e validar disponibilidade das qdiscs `hfsc` e `fq_codel` antes da criação das filas.
- **Contrato / forma correta de chamar:** Sem argumentos; usa `do_modules`, `verify_qdisc`, `$QDISC`; retorna `0` ou `1`.
- **Chamadores reais e ordem:** `sqm-scripts/src/functions.sh:L443` (`sqm_start_default`).
- **Auditoria de engenharia:** Funcional e compatível com `modprobe` + fallback `insmod` (OpenWrt legado). Pequena redundância (`L2-P2-303`): `sqm_start_default` (`functions.sh:L449-450`) executa novamente `do_modules` e `verify_qdisc $QDISC` logo após `sqm_prepare_script()`, duplicando verificações no boot (~50–100 ms extras).
- **Confronto com upstream:** Verificado em `tohojo/sqm-scripts/src/functions.sh:L441-450`: `sqm_prepare_script()` só precisa carregar/verificar módulos específicos do script (`sch_hfsc` + `verify_qdisc "hfsc"`).
- **Sugestão (Nota A < S):**
  - *Problema:* `do_modules` e `verify_qdisc "$QDISC"` duplicam exatamente o que `sqm_start_default` (`functions.sh:L449-450`) executa imediatamente depois (`L2-P2-303`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L334-L339`):*
    ```sh
    sqm_prepare_script() {
        modprobe -q sch_hfsc 2>/dev/null || insmod sch_hfsc 2>/dev/null || true
        do_modules
        verify_qdisc "hfsc" || return 1
        verify_qdisc "$QDISC" || return 1
    }
    ```
  - *Depois:*
    ```sh
    sqm_prepare_script() {
        command -v ark_qos_direction_budget_bytes >/dev/null 2>&1 || return 1
        command -v ark_qos_ingress_policy >/dev/null 2>&1 || return 1
        modprobe -q sch_hfsc 2>/dev/null || insmod sch_hfsc 2>/dev/null || true
        verify_qdisc "hfsc" || return 1
    }
    ```
  - *Impacto:* Evita sondagem duplicada de módulos no boot e impede false-start silencioso caso o `source` de `qos-resources.sh`/`qos-ingress.sh` falhe sob `start-sqm:L53`.

### `sqm_stop()` (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L341-L349`) — Nota: C

- **O que faz e papel arquitetural:** Sobrescreve o `sqm_stop()` padrão de `sqm-scripts/src/functions.sh:L500-505` para remover as qdiscs `ingress` e `root` de `$IFACE`, restaurar `txqueuelen`, chamar `sqm_cleanup` (remove IFB) e ressincronizar NAPI/BQL.
- **Contrato / forma correta de chamar:** Sem argumentos; chamado por `sqm-scripts/src/stop-sqm:L55`; lê `IFACE`, `DOWNLINK`, `TC`, `IP`; exit code `0`.
- **Chamadores reais e ordem:** `tohojo/sqm-scripts/src/stop-sqm:L55` (quando `CLEANUP=0`), `tests/test_sqm_reliability.py`.
- **Auditoria de engenharia:**
  - *Bug de preservação de estado + bufferbloat em PPPoE (`L344`, `L2-P1-307`):* `$IP link set dev "$IFACE" txqueuelen 1000 2>/dev/null || true` viola a regra de preservação de estado (`saved_*`) e **corrompe `pppoe-wan`**: o kernel Linux inicializa interfaces PPP com `tx_queue_len = 3` (`drivers/net/ppp/ppp_generic.c:L1639`), e o próprio `ark_hfsc_build_tree()` (`L240`) usa `128` para `pppoe*`. Ao parar o SQM, `L344` impõe `txqueuelen 1000` (333× maior que o padrão do kernel!) na interface PPPoE sem shaper, gerando bufferbloat severo na fila FIFO do driver PPP, além de sobrescrever qualquer `txqueuelen` prévio configurado pelo usuário/driver em Ethernet!
  - *Defeitos adicionais (`L2-P2-303`):* (1) `L342-344` chamam `$TC` e `$IP` sem `SILENT=1` (ruído `sqm_error` se qdisc já ausente); (2) `L346-347` usam caminho `/usr/lib/ark/modules/sqm.sh` hardcoded (ignora `ARK_LIB_DIR`); (3) se `stop-sqm` for chamado via hotplug `ifdown` com `sqm.*.enabled='1'` ainda em UCI, `ark_sync_gaming_ports_and_bql` vê `sqm_on=1` e não restaura `gro_max_size`/`gso_max_size` para 64 KB.
- **Confronto com upstream:**
  - `drivers/net/ppp/ppp_generic.c:L1639` (Linux v6.12): `dev->tx_queue_len = 3;`.
  - `tohojo/sqm-scripts/src/functions.sh:L500-505`: o `sqm_stop()` upstream **não** altera `txqueuelen`.
- **Sugestão (Nota C < S):**
  - *Problema:* `txqueuelen 1000` hardcoded corrompe `pppoe*` (default 3) e destrói estado prévio (`L2-P1-307`).
  - *Antes (`root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L341-L349`):*
    ```sh
    sqm_stop() {
        [ "${DOWNLINK:-0}" -ne 0 ] 2>/dev/null && $TC qdisc del dev "$IFACE" ingress 2>/dev/null || true
        $TC qdisc del dev "$IFACE" root 2>/dev/null || true
        $IP link set dev "$IFACE" txqueuelen 1000 2>/dev/null || true
        sqm_cleanup
        if [ -f /usr/lib/ark/modules/sqm.sh ]; then
            ( . /usr/lib/ark/modules/sqm.sh && ark_sync_gaming_ports_and_bql ) >/dev/null 2>&1 || true
        fi
    }
    ```
  - *Depois:* Salvar `/sys/class/net/$IFACE/tx_queue_len` em `${SQM_STATE_DIR:-/var/run/sqm}/${IFACE}.ark_saved_txq` antes de alterar em `ark_hfsc_build_tree()` (e restaurar exatamente o valor salvo em `sqm_stop()`, removendo o arquivo de estado — ou ao menos usar `3` para `pppoe*` se ausente), adicionar `SILENT=1` nos `del`, e usar `${ARK_LIB_DIR:-/usr/lib/ark}/modules/sqm.sh`.
  - *Impacto:* Elimina regressão de 333× no buffer FIFO de PPPoE ao desligar SQM e cumpre preservação de estado (`saved_*`).

### Arquivo auxiliar: `root/usr/lib/sqm/ark_hfsc_fqcodel.qos.help` (`L1-L1`) — Nota: S

- **O que faz e papel arquitetural:** Arquivo de ajuda de 1 linha lido pelo `luci-app-sqm` para exibir a descrição do script `ark_hfsc_fqcodel.qos` na interface LuCI.
- **Contrato / forma correta de chamar:** Texto plano em `/usr/lib/sqm/<script>.qos.help` (permissão `100644` verificada via `git ls-files -s`).
- **Chamadores reais e ordem:** `luci-app-sqm` (LuCI view de seleção de script SQM).
- **Auditoria de engenharia:** Conciso, claro, sem caracteres especiais problemáticos. Observação menor: menciona `L4S <1ms` na classe `1:10`, o que hoje conflita com `noecn` em `ark_hfsc_fqcodel.qos:L291` (`L2-P1-309`).
- **Confronto com upstream:** Segue exatamente a convenção de `.qos.help` de `tohojo/sqm-scripts` (`simple.qos.help`, `layer_cake.qos.help`).
- **Sugestão:** Nenhuma alteração estrutural necessária no `.help` (alinhar texto apenas se a estratégia L4S em `1:10` mudar).

---

## 4. `root/etc/init.d/ark-firewall-guard`

**Funções encontradas: 2 | Funções auditadas: 2/2**

```sh
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-firewall-guard
# 6:boot() {
# 61:start_service() {
```

### `boot()` (`root/etc/init.d/ark-firewall-guard:L6-L59`) — Nota: C

- **O que faz e papel arquitetural:** Executa no boot (`START=99`) uma checagem observacional não-destrutiva do `fw4` (`inet fw4`), reconcilia otimização NAT (`ark_optimize_nat_endpoint_independent`), verifica coerência observacional de `AdGuardHome` e `dnsmasq` via `pgrep -f`, e garante persistência do tema LuCI (personalizado ou padrão `ark`) via `uci set`/`uci commit`.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` em `/etc/rc.d/S99ark-firewall-guard boot` ou via `start_service()`. Lê `ARK_LIB_DIR`, `ARK_ROOT`, UCI (`equipe_perf`, `equipe_dashboard`, `luci`), `/www/luci-static/*`. Sem locks. Exit code da última instrução executada.
- **Chamadores reais e ordem:**
  1. Boot OpenWrt (`START=99`, após `firewall` `START=19`, `dnsmasq`, `adguardhome`, `ark-hardware-tune`).
  2. `ark-firewall-guard:L62` (`start_service()`), `Makefile:L134,L160`, `scripts/build-apk-mac.py:L106`, `tests/test_doctor_safety.py:L195`.
- **Auditoria de engenharia:**
  - *Segurança — Path Traversal / UCI não sanitizado (`L40-L47`, `L2-P0-306`):* `user_theme` vindo de UCI é interpolado sem validação em `[ -d "/www/luci-static/$user_theme" ]` e gravado em `luci.main.mediaurlbase="/luci-static/$user_theme"`. Um valor contendo `../../etc` passa no teste `-d` e corrompe `luci.main.mediaurlbase`. Além disso, `L43` e `L48` ignoram `${ARK_ROOT:-}`, e `L23,24,39,40,41,45,46,50-57` chamam `uci` sem `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` (inconsistente com `L32` `${ARK_ROOT}/etc/init.d/dnsmasq`).
  - *POSIX / Governança (`L2-P2-304`):* (1) Nenhuma das 5 variáveis internas (`adblock_en`, `adguard_en`, `customized`, `user_theme`, `current_theme`) usa `local`, violando `10-spec-driven-governance.md` §1; (2) `L9` faz `. common.sh` sem `|| return 1`; (3) `L32` usa `${ARK_ROOT}` sem `:-`; (4) `L26,29,33` usam `pgrep -f 'AdGuardHome'` / `pgrep -f 'dnsmasq'`, gerando falsos positivos com qualquer processo cuja linha de comando contenha o texto (`vi`, `grep`, scripts).
  - *Concorrência / Flash / Separação de responsabilidades (`L38-L58`, `L2-P1-314`):* Mistura persistência de tema LuCI dentro do guarda de firewall; faz `uci set`/`uci commit` sem `ark_mutation.lock`; grava chaves não-padrão (`luci.main.theme_customized`, `luci.main.user_theme`) no `/etc/config/luci` upstream; e assume que a seção `equipe_dashboard.main` já existe antes de `uci set equipe_dashboard.main.theme_customized='0'` (`L52`).
  - *Pontos positivos:* Detecta firewall estritamente via `is_fw4`/`is_fw3` (`common.sh`) e respeita política observacional sem apagar regras de terceiros nem reiniciar rede (`test_doctor_safety.py:L188`). Coerência de `adblock_en`/`adguard_en` (`L25`) bate com `modules/adblock.sh:L277,401,905-906`.
- **Confronto com upstream:**
  - `openwrt-24.10/package/base-files/files/etc/rc.common:L30-32,L121-142,L190`: no `boot`, `rc.common` executa `boot()` diretamente (fora de `rc_procd`), enquanto no `start`/`reload` executa `rc_procd start_service` (ver `start_service()`).
  - Nota sobre `L19-L21`: o comentário afirma `fw4 (nftables persistent)` como Full-Cone/EIM, herdando o equívoco técnico de `15-ark-dscp-priority.nft:L146-151` (`L2-P0-302`).
- **Sugestão (Nota C < S):**
  - *Problema:* Path traversal em `user_theme` (`L2-P0-306`), falta de `local`, `ARK_ROOT`, `ark_mutation.lock` e `pgrep -f` amplo (`L2-P1-314`, `L2-P2-304`).
  - *Antes (`root/etc/init.d/ark-firewall-guard:L6-L10,L26,L32-L47`):*
    ```sh
    boot() {
        . "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh"
    ...
            if pgrep -f 'AdGuardHome' >/dev/null 2>&1; then
    ...
        if [ -x "${ARK_ROOT}/etc/init.d/dnsmasq" ] && "${ARK_ROOT}/etc/init.d/dnsmasq" enabled >/dev/null 2>&1; then
            if ! pgrep -f 'dnsmasq' >/dev/null 2>&1; then
    ...
        if [ "$customized" = "1" ] && [ -n "$user_theme" ]; then
            if [ -d "/www/luci-static/$user_theme" ] && [ "$current_theme" != "$user_theme" ]; then
                uci -q set luci.main.mediaurlbase="/luci-static/$user_theme"
                uci commit luci
            fi
    ```
  - *Depois:*
    ```sh
    boot() {
        local root="${ARK_ROOT:-}" adblock_en adguard_en customized user_theme current_theme
        . "${ARK_LIB_DIR:-/usr/lib/ark}/common.sh" || return 1
    ...
            if pidof AdGuardHome >/dev/null 2>&1; then
    ...
        if [ -x "${root}/etc/init.d/dnsmasq" ] && "${root}/etc/init.d/dnsmasq" enabled >/dev/null 2>&1; then
            if ! pidof dnsmasq >/dev/null 2>&1; then
    ...
        case "$user_theme" in ''|*[!a-zA-Z0-9_-]*) user_theme="" ;; esac
        if [ "$customized" = "1" ] && [ -n "$user_theme" ]; then
            if [ -d "${root}/www/luci-static/$user_theme" ] && [ "$current_theme" != "$user_theme" ]; then
                logger -t ark-theme "Restaurando tema personalizado pelo usuario: $user_theme"
                uci -q ${root:+-c "$root/etc/config"} set "luci.main.mediaurlbase=/luci-static/$user_theme"
                uci ${root:+-c "$root/etc/config"} commit luci
            fi
    ```
  - *Impacto:* Fecha vulnerabilidade de traversal em `user_theme`, evita falsos positivos de detecção de processos, elimina poluição global e garante isolamento consistente em testes com `ARK_ROOT`.

### `start_service()` (`root/etc/init.d/ark-firewall-guard:L61-L63`) — Nota: B

- **O que faz e papel arquitetural:** Delega `/etc/init.d/ark-firewall-guard start` (e `reload`, via fallback de `rc.common:L170`) para `boot()`.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` dentro de `rc_procd start_service "$@"` porque `USE_PROCD=1` está declarado na `L4`. Sem argumentos obrigatórios.
- **Chamadores reais e ordem:** `Makefile:L134,160` (enable), `scripts/build-apk-mac.py:L106` (`start`), `scripts/build-apk-manual-wsl.sh:L91` (`start`), `/etc/rc.common:L138,L170`.
- **Auditoria de engenharia:**
  - *Inconsistência `USE_PROCD=1` (`L4,L61-63`, `L2-P1-314`):* Como `boot()` não chama `procd_open_instance` / `procd_set_param command`, chamar `start` faz `rc_procd` (`rc.common:L129-135`) registrar no `procd` um serviço fantasma com **0 instâncias**. Consequentemente, `/etc/init.d/ark-firewall-guard running` e `status` sempre retornam inativo (`1`), embora o script seja um oneshot síncrono de boot.
- **Confronto com upstream:** Em `openwrt-24.10/package/base-files/files/etc/rc.common:L121-142`, scripts oneshot sem daemon persistente devem omitir `USE_PROCD=1` (usando `start()`/`boot()` clássicos) ou declarar `procd_open_instance` se houver daemon supervisionado.
- **Sugestão (Nota B < S):**
  - *Antes (`root/etc/init.d/ark-firewall-guard:L3-L4,L61-L63`):*
    ```sh
    START=99
    USE_PROCD=1
    ...
    start_service() {
        boot
    }
    ```
  - *Depois:* Remover `USE_PROCD=1` e substituir `start_service()` por `start() { boot; }` (ou manter `USE_PROCD=1` apenas se houver `service_triggers()` reais para recarregar em eventos de `firewall`).
  - *Impacto:* Evita registro de serviço `procd` vazio e torna o ciclo de vida init.d fiel à arquitetura oneshot do OpenWrt.

---

## 5. `root/etc/nftables.d/15-ark-dscp-priority.nft`

**Funções shell encontradas: 0 | Objetos nftables encontrados: 2 sets, 3 chains, 69 regras | Auditados: 2/2 sets, 3/3 chains, 69/69 regras (100%, regra por regra)**

```sh
awk '
/^set / { sets++ }
/^chain / { chains++ }
/comment "/ { rules++ }
END { print "sets=" sets " chains=" chains " rules=" rules }
' root/etc/nftables.d/15-ark-dscp-priority.nft
# sets=2 chains=3 rules=69
```

### 5.0 Arquitetura de inclusão no `fw4`, mapa de prioridades Netfilter, interação com `flowtable` (SW/HW offload) e comparação com `qosify`

#### Como o `firewall4` (`fw4`) inclui `/etc/nftables.d/*.nft`
Verificado diretamente em `github.com/openwrt/firewall4` (`root/usr/share/firewall4/templates/ruleset.uc:L8-27,L104-108` e `root/usr/share/ucode/fw4.uc:L903-913`):
- `fw4` gera `table inet fw4 { ... }` e executa **`include "/etc/nftables.d/*.nft"` na linha `107` de `ruleset.uc` — diretamente DENTRO do escopo de `table inet fw4`** (posição `table-prepend`, antes das chains `input`, `forward`, `output`, `prerouting`, `dstnat`, `srcnat`, `mangle_prerouting`, `mangle_postrouting`).
- Complementarmente, `fw4.uc:L906-912` descobre includes automáticos em `/usr/share/nftables.d/{ruleset-pre,ruleset-post,table-pre,table-post,chain-pre/<chain>,chain-post/<chain>}/*.nft`.
- **Consequência crítica 1 (atomicidade):** Qualquer erro de sintaxe ou incompatibilidade de versão do `nft` em `/etc/nftables.d/15-ark-dscp-priority.nft` (como wildcards em sets anônimos no `nftables 1.0.2` do OpenWrt 22.03 — `L2-P0-304`) aborta a carga atômica de **toda** a `table inet fw4`, deixando o roteador sem regras de firewall e sem NAT!
- **Consequência crítica 2 (escopo de execução):** Como o arquivo define **base chains** (`ark_dscp_prerouting`, `ark_dscp_output`, `ark_cone_nat`), a ordem real de execução no kernel é dada exclusivamente por **`(hook, priority)`**, independente da posição textual dentro de `table inet fw4`.

#### Pipeline completo Netfilter / TC e mapa de prioridades numéricas (Linux v6.6 / v6.12 + `fw4` + ARK)

Valores de prioridade verificados em `include/uapi/linux/netfilter_ipv4.h:L31-46` (v6.12), `wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`, `net/core/dev.c:L5525-5541` e `firewall4/templates/ruleset.uc`:

| Estágio / Hook | Prioridade numérica | Dono / Objeto | Papel e interação com `15-ark-dscp-priority.nft` |
| :--- | :---: | :--- | :--- |
| `tc ingress` (`sch_handle_ingress`) | N/A (antes de `nf_ingress`) | `qos-ingress.sh` (`ffff:`) + `ifb4<wan>` | Roda `pedit+csum` (wash) -> `act_ctinfo` (restaura DSCP de `ct->mark`) -> `mirred` para CAKE/HFSC **antes** de qualquer hook Netfilter (`net/core/dev.c:L5530`). |
| `NF_NETDEV_INGRESS` (`nf_ingress`) | **`0`** | `fw4` `flowtable ft` (`ruleset.uc:L21`) e `ark_hybrid_ft` (`hw-tune.sh:L1432`) | **CURTO-CIRCUITO DE OFFLOAD:** Hit no flowtable executa `nf_flow_offload_ip_hook()` -> `neigh_xmit()`/`dev_queue_xmit()` e retorna **`NF_STOLEN`** (`nf_flow_table_ip.c:L414-473`), **pulando 100% dos hooks abaixo**! |
| `NF_INET_PRE_ROUTING` | `-400` | `NF_IP_PRI_CONNTRACK_DEFRAG` | Remontagem de fragmentos IP. |
| `NF_INET_PRE_ROUTING` | `-200` | `NF_IP_PRI_CONNTRACK` | `nf_conntrack_in`: anexa `skb->_nfct` (habilita `ct mark`, `ct bytes`, `ct avgpkt`). |
| `NF_INET_PRE_ROUTING` | `-156` (`mangle - 6`) | `table inet ark_prio_devices` (`hw-tune.sh:L1899`) | Marcação por MAC de dispositivos prioritários (`ct mark` = `0xa0`/`0xa2`/`0x88`). |
| `NF_INET_PRE_ROUTING` | **`-155` (`mangle - 5`)** | **`ark_dscp_prerouting` (`15-ark-dscp-priority.nft:L19`)** | **Este arquivo:** wash WAN, Dynamic Bulk, fast-path, eviction, restore, L4S, ICMP/DNS/NTP/TCP-SYN/WebRTC/VoIP/Gaming/P2P, save `ct mark`. |
| `NF_INET_PRE_ROUTING` | `-154` (`mangle - 4`) | `fw4` `ark_gaming_ports` (`sqm.sh:L556`) | Classificação gaming adicional (dinâmica quando SQM + gaming_ports ativos). |
| `NF_INET_PRE_ROUTING` | `-150` (`mangle`) | `fw4` `mangle_prerouting` (`ruleset.uc:L418`) | Regras mangle UCI do usuário. |
| `NF_INET_PRE_ROUTING` | `-100` (`dstnat`) | `fw4` `dstnat` (`ruleset.uc:L297`) | DNAT / port forwards. |
| `NF_INET_PRE_ROUTING` | `0` (`filter`) | `fw4` `prerouting` (`ruleset.uc:L185`) | Conntrack helpers. |
| `NF_INET_LOCAL_OUT` | **`-155` (`mangle - 5`)** | **`ark_dscp_output` (`15-ark-dscp-priority.nft:L118`)** | **Este arquivo:** ICMP, DNS, Dual-DoH (`skuid 65534`), TCP control local. |
| `NF_INET_LOCAL_OUT` | `0` (`filter`) | `fw4` `output` (`ruleset.uc:L157`) | Filtro de saída local. |
| `NF_INET_FORWARD` | `-5` (`filter - 5`) | `fw4` `ark_gaming_forward` (`sqm.sh:L569`) | Fast-return para `ct mark == 0xa0`. |
| `NF_INET_FORWARD` | `0` (`filter`) | `fw4` `forward` (`ruleset.uc:L137`) | **`meta l4proto { tcp, udp } flow offload @ft;` na 1ª regra** (`L141`). |
| `NF_INET_FORWARD` | `+5` (`filter + 5`) | `table inet ark_hybrid_ft` (`hw-tune.sh:L1439`) | Offload seletivo para fluxos `cs0` com `ct reply bytes > 262144` e `avgpkt > 700`. |
| `NF_INET_POST_ROUTING` | `-150` (`mangle`) | `fw4` `mangle_postrouting` (`ruleset.uc:L427`) | Clamping de TCP MSS. |
| `NF_INET_POST_ROUTING` | **`+95` (`srcnat - 5`)** | **`ark_cone_nat` (`15-ark-dscp-priority.nft:L146`)** | **Este arquivo (`L2-P0-302`):** executa `masquerade persistent` para UDP IPv4 **antes** de `fw4` `srcnat`, curto-circuitando `nf_nat_inet_fn()`! |
| `NF_INET_POST_ROUTING` | `+100` (`srcnat`) | `fw4` `srcnat` (`ruleset.uc:L313`) | Masquerade por zona e SNAT customizado UCI — **pulado para UDP IPv4 quando `ark_cone_nat` casa!** |
| `NF_INET_POST_ROUTING` | `INT_MAX` | `NF_IP_PRI_CONNTRACK_CONFIRM` | Confirmação do conntrack (`IPS_CONFIRMED`). |

#### Interação comprovada com `flowtable` SW e HW offload (`L2-P0-305`)
Verificado em `net/netfilter/nft_flow_offload.c:L314-368` (v6.6 e v6.12), `net/netfilter/nf_flow_table_ip.c:L364-473,L686-752` (v6.6 e v6.12), `net/netfilter/nf_flow_table_core.c:L292-306` e `Documentation/networking/nf_flowtable.rst:L15-25`:
1. **Fluxo SW offload (`flow_offloading=1`):**
   - No 1º pacote (UDP ou TCP SYN), `nf_ct_is_confirmed(ct)` é falso (`nft_flow_offload.c:L344`), logo o pacote atravessa `prerouting` -> `forward` -> `postrouting` -> `confirm`.
   - Assim que o fluxo fica confirmado (2º pacote em UDP; 3º/4º pacote após `TCP_CONNTRACK_ESTABLISHED` em TCP, `nft_flow_offload.c:L318,321`), `flow offload @ft` (`ruleset.uc:L141`) chama `flow_offload_add()` e o fluxo passa a ser tratado em `NF_NETDEV_INGRESS` (`nf_flow_offload_ip_hook` / `nf_flow_offload_ipv6_hook`), que retorna **`NF_STOLEN`**.
   - **Efeito real:** Pacotes subsequentes **NÃO passam por `ark_dscp_prerouting` (nem por `forward`, nem por `postrouting`)!** Portanto:
     - **Wash WAN (`L27-28`) é totalmente contornado** para fluxos offloaded -> DSCP arbitrário do ISP (AF21/CS3/CS4/EF) entra direto no Wi-Fi `hostapd` WMM AC_VI/AC_VO!
     - **Dynamic Bulk Demotion (`L33-36`, > 128 MB) NUNCA dispara** (fluxo já foi offloaded em < 1 KB!).
     - **Guarda anti-sequestro (`L45-48`, > 2 MB) NUNCA dispara** (um download Steam/uTP marcado CS4 no 1º pacote fica preso em `ct mark = 0xa0` para sempre!).
     - **Restauração `ct mark` (`L52-57`) NUNCA roda** no sentido LAN->WAN após o offload -> pacotes egress saem sem a marcação DSCP (porque `nf_flow_offload_ip_hook` só faz NAT + TTL, não reescreve DSCP!).
2. **Interação com `ark_hybrid_ft` (`hw-tune.sh:L1439-1446`):** Mesmo quando `fw4` `flow_offloading=0` e o ARK ativa o offload híbrido seletivo, `ark_selective_offload` move fluxos `cs0` para `@ark_ft` aos **256 KB** (`ct reply bytes > 262144`). Assim, `L33-36` (Dynamic Bulk aos **128 MB**) torna-se inalcançável e o wash WAN (`L27-28`) deixa de proteger o restante do fluxo!
3. **Fluxo HW offload (`flow_offloading_hw=1`, PPE/WED):** `nf_flowtable_hw_offload()` (`nf_flow_table_core.c:L299-302`) programa a tupla no silício (MediaTek PPE / QCA); os pacotes não passam nem pela CPU — contornam `tc ingress`, `nf_ingress`, `ark_dscp_prerouting`, `ark_cone_nat` e `tc egress`.

#### Comparação com `qosify` (`openwrt/openwrt` `package/network/config/qosify` + `openwrt/qosify/qosify-bpf.c`)
Verificado em `qosify-bpf.c:L77-164,L558-666`:
- `qosify` anexa um programa eBPF `SEC("tc")` diretamente em `sch_handle_ingress` / `sch_handle_egress`.
- Como `sch_handle_ingress()` (`net/core/dev.c:L5530`) roda **antes** de `nf_ingress()` (`L5538`), `qosify` **continua classificando, lavando DSCP e detectando fluxos bulk/sparse em `O(1)` (via mapas BPF `tcp_ports`, `udp_ports`, `flow_map`, `ipv4_map`, `ipv4_frags`) mesmo com software flowtable `flow_offloading=1` ativo** (embora hardware PPE continue contornando CPU/TC).
- Dispensa a cadeia `act_pedit` + `act_csum` + `act_ctinfo` + `nf_conntrack_acct=1` + 69 regras lineares no `nftables`, com menor custo de CPU por pacote e rastreamento nativo de fragmentos IPv4 (`ipv4_frags`).

---

### 5.1 Sets e Chains de `15-ark-dscp-priority.nft`

#### Set `ark_bulk_v4` (`15-ark-dscp-priority.nft:L5-L10`) — Nota: B
- **O que faz e papel arquitetural:** Meter dinâmico (máx. 2048 entradas, timeout 10 s) usado por `L33` e `L34` para detectar downloads IPv4 HTTP/HTTPS/QUIC acima de 5 MB/s (40 Mbps) após burst de 10 MB.
- **Contrato / forma correta de chamar:** Escopo `table inet fw4`; atualizado via `update @ark_bulk_v4 { ip saddr . ip daddr . <l4> sport . <l4> dport limit rate over 5 mbytes/second burst 10 mbytes }`.
- **Chamadores reais e ordem:** Regras `L33` (TCP) e `L34` (UDP).
- **Auditoria de engenharia:** Falta `inet_proto` na concatenação (`type ipv4_addr . ipv4_addr . inet_service . inet_service`): TCP (`L33`) e UDP (`L34`) gravam no **mesmo set** sem diferenciar protocolo (`L2-P1-308`). `size 2048` limita bem o consumo de RAM (~350 KB no máximo) contra exaustão de memória.
- **Confronto com upstream:** `flags dynamic,timeout` + `limit rate over` validado em `net/netfilter/nft_limit.c:L17-62` (v6.12) e `nft_dynset.c`.
- **Sugestão (Nota B < S):** Alterar para `type ipv4_addr . ipv4_addr . inet_proto . inet_service . inet_service` (incluindo `meta l4proto` na chave em `L33` e `L34`).

#### Set `ark_bulk_v6` (`15-ark-dscp-priority.nft:L12-L17`) — Nota: B
- **O que faz e papel arquitetural:** Equivalente IPv6 do meter dinâmico (`size 2048`, `timeout 10s`) para `L35` (TCP) e `L36` (UDP).
- **Contrato / forma correta de chamar:** Escopo `table inet fw4`; atualizado por `L35` e `L36`.
- **Chamadores reais e ordem:** Regras `L35` (TCP IPv6) e `L36` (UDP IPv6).
- **Auditoria de engenharia:** Mesma ausência de `inet_proto` na chave compartilhada por TCP e UDP (`L2-P1-308`).
- **Confronto com upstream:** Válido em `nftables` / Linux v6.6 e v6.12.
- **Sugestão (Nota B < S):** Incluir `inet_proto` na concatenação (`ipv6_addr . ipv6_addr . inet_proto . inet_service . inet_service`).

#### Chain `ark_dscp_prerouting` (`15-ark-dscp-priority.nft:L19-L116`) — Nota: D
- **O que faz e papel arquitetural:** Base chain `type filter hook prerouting priority mangle - 5; policy accept;` (prioridade numérica **`-155`**) dentro de `table inet fw4`, responsável por lavar DSCP da WAN, detectar bulk dinâmico, evictar elefantes, restaurar `ct mark`, classificar tráfego em tempo real e persistir `ct mark`.
- **Contrato / forma correta de chamar:** Carregada automaticamente por `fw4` (`ruleset.uc:L107`). Depende de `net.netfilter.nf_conntrack_acct=1` (habilitado em `root/etc/sysctl.d/99-ark-conntrack.conf:L4` e `ark-hardware-tune:L89`) para que `ct bytes` e `ct avgpkt` sejam não-zero (`net/netfilter/nft_ct.c:L124-150`).
- **Chamadores reais e ordem:** Executada pelo kernel em `NF_INET_PRE_ROUTING` (`-155`), após `ark_prio_devices` (`-156`) e antes de `ark_gaming_ports` (`-154`) e `fw4` `mangle_prerouting` (`-150`).
- **Auditoria de engenharia:** Concentra quatro achados `P0` críticos: (1) oscilação/ping-pong de `ct mark` na `L58` (`L2-P0-301`), (2) porta gaming UDP capturando 48.533 portas efêmeras em `L98-99` (`L2-P0-303`), (3) wildcards em sets anônimos quebrando OpenWrt 22.03/`nftables 1.0.2` (`L2-P0-304`), e (4) bypass completo sob flowtable SW/HW offload (`L2-P0-305`).
- **Confronto com upstream:** Prioridade `-155` está corretamente após `NF_IP_PRI_CONNTRACK (-200)` (garantindo conntrack anexado) e antes de `NF_IP_PRI_MANGLE (-150)`. Porém, `NF_NETDEV_INGRESS (0)` do `flowtable ft` roda antes de `-155` (`net/core/dev.c:L5538`).
- **Sugestão (Nota D < S):** Aplicar as correções detalhadas nas fichas individuais de regras abaixo (`L2-P0-301`, `L2-P0-303`, `L2-P0-304`, `L2-P0-305`, `L2-P1-308..312`) ou migrar a classificação/wash de data-plane para eBPF `tc` (`qosify`).

#### Chain `ark_dscp_output` (`15-ark-dscp-priority.nft:L118-L144`) — Nota: C
- **O que faz e papel arquitetural:** Base chain `type filter hook output priority mangle - 5; policy accept;` (prioridade **`-155`**) para marcar pacotes originados localmente no roteador (ICMP, DNS, Dual-DoH `skuid 65534`, controle TCP).
- **Contrato / forma correta de chamar:** Carregada em `table inet fw4` (`ruleset.uc:L107`); executa em `NF_INET_LOCAL_OUT` antes de `fw4` `output` (`0`).
- **Chamadores reais e ordem:** Kernel `NF_INET_LOCAL_OUT` (`-155`).
- **Auditoria de engenharia:** Dois defeitos `P1` (`L2-P1-310`): `L136-139` usa `meta skuid 65534` (`nobody`) sem limite de tamanho para `CS6`, e `L142-143` inclui `FIN` sem limite de tamanho para `CS5` (reordenação intra-fluxo e downgrade de DNS/DoH TCP).
- **Confronto com upstream:** `NF_IP_PRI_MANGLE - 5 = -155` em `output` é válido; `https-dns-proxy` usa `nobody` por default (`openwrt/packages/.../https-dns-proxy.init:L276`), mas o UID é compartilhado.
- **Sugestão (Nota C < S):** Aplicar correções de `L122-123`, `L136-139` e `L142-143` detalhadas abaixo.

#### Chain `ark_cone_nat` (`15-ark-dscp-priority.nft:L146-L151`) — Nota: D
- **O que faz e papel arquitetural:** Base chain `type nat hook postrouting priority srcnat - 5; policy accept;` (prioridade **`+95`**) tentando implementar Endpoint-Independent Mapping (Cone NAT) para UDP IPv4 via `masquerade persistent`.
- **Contrato / forma correta de chamar:** Carregada em `table inet fw4` (`ruleset.uc:L107`); executa em `NF_INET_POST_ROUTING` **5 pontos antes** da chain `srcnat` (`+100`) do `fw4`.
- **Chamadores reais e ordem:** Kernel `NF_INET_POST_ROUTING` (`+95`) -> `nf_nat_inet_fn()` (`net/netfilter/nf_nat_core.c:L916-961`); também inspecionada por `common.sh:L1299-1300`.
- **Auditoria de engenharia:** Defeito `P0` estrutural (`L2-P0-302`) + incompatibilidade OpenWrt 22.03 (`L2-P0-304`): (1) `masquerade persistent` é no-op para single-IP e portas UDP; (2) priority `95` preempta `fw4` `srcnat` (`100`) e força masquerade em interfaces roteadas/DMZ/VPN não listadas; (3) usa 12 wildcards dentro de set anônimo `oifname != { ... }`.
- **Confronto com upstream:** Provado em `net/netfilter/nf_nat_masquerade.c:L67-74` e `net/netfilter/nf_nat_core.c:L548-573,L726-768,L944-960` (v6.12).
- **Sugestão (Nota D < S):** Remover a chain `ark_cone_nat` inteira (deixando o `masquerade` por zona do `fw4` `srcnat` + `option fullcone` quando `kmod-nft-fullcone` ou `einat-ebpf` estiver presente).

---

### 5.2 Auditoria REGRA POR REGRA de `15-ark-dscp-priority.nft` (Regras 1 a 35)

#### Regra 1 (`15-ark-dscp-priority.nft:L27` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ip dscp != cs0 ip dscp set cs0 comment "ARK: Wash untrusted WAN IPv4 DSCP"`
- **Análise:** Zera DSCP IPv4 não-CS0 vindo de interfaces fora de `lo` e `br-*` (protege Wi-Fi WMM quando SQM está desligado e cobre porta DSA `lan4` promovida a `wan2`). Porém: (a) **P0 (`L2-P0-304`)**: wildcard `"br-*"` em set anônimo quebra em OpenWrt 22.03 (`nftables 1.0.2`, suporte só no `1.0.3`); (b) **P0 (`L2-P0-305`)**: totalmente contornada sob `flowtable` SW/HW offload (`nf_flow_offload_ip_hook` retorna `NF_STOLEN` no `ingress` antes de `prerouting`); (c) **P2 (`L2-P2-305`)**: comentário `L23-25` afirma falsamente que `sch_cake.c` faz short-circuit de `wash` em `besteffort` (em `sch_cake.c:L1614-1619` v5.15/v6.6/v6.12, `wash` executa *antes* do check `CAKE_DIFFSERV_BESTEFFORT`); também lava LANs roteadas não-`br-*`.
- **Antes -> Depois:** `iifname != "lo" iifname != "br-*" ip dscp != cs0 ip dscp set cs0 comment "ARK: Wash untrusted WAN IPv4 DSCP"` (e atualizar comentário `L23-25` + considerar `qosify` para sobreviver a SW flowtable).

#### Regra 2 (`15-ark-dscp-priority.nft:L28` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ip6 dscp != cs0 ip6 dscp set cs0 comment "ARK: Wash untrusted WAN IPv6 DSCP"`
- **Análise:** Par IPv6 da Regra 1. Mesmos achados verificados: quebra em `nftables 1.0.2` (OpenWrt 22.03) por wildcard `"br-*"` em set anônimo (`L2-P0-304`); contornada por `nf_flow_offload_ipv6_hook` (`nf_flow_table_ip.c:L692-767`) sob `flowtable` SW/HW offload (`L2-P0-305`); lava LANs roteadas não-`br-*`.
- **Antes -> Depois:** `iifname != "lo" iifname != "br-*" ip6 dscp != cs0 ip6 dscp set cs0 comment "ARK: Wash untrusted WAN IPv6 DSCP"`.

#### Regra 3 (`15-ark-dscp-priority.nft:L33` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ct mark & 0x00000080 == 0 meta length > 1100 ct bytes > 134217728 tcp sport { 80, 443 } update @ark_bulk_v4 { ip saddr . ip daddr . tcp sport . tcp dport limit rate over 5 mbytes/second burst 10 mbytes } ip dscp set cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Dynamic Bulk TCP IPv4 Demotion"`
- **Análise:** Rebaixa downloads TCP IPv4 (`sport 80/443`, `> 1100B`, `> 128 MB`, taxa `> 5 MB/s` após burst 10 MB) para `CS1` (`0x88`). Problemas: (a) **P0 (`L2-P0-304`)** wildcard `"br-*"` em set anônimo; (b) **P0 (`L2-P0-305`)** inalcançável com `flow_offloading=1` ou `ark_hybrid_ft` (que faz offload aos 256 KB!); (c) **P1 (`L2-P1-308`)** condição `ct mark & 0x00000080 == 0` exclui permanentemente fluxos já expulsos para CS0 (`0x80` em `L45-48`) de dispositivos prioritários, e `@ark_bulk_v4` colide chaves TCP/UDP por omitir `inet_proto`. Requer `nf_conntrack_acct=1` (presente em `99-ark-conntrack.conf:L4`, validado em `nft_ct.c:L124-134`).
- **Antes -> Depois:** Trocar `iifname != { "lo", "br-*" }` por `iifname != "lo" iifname != "br-*"`, substituir `ct mark & 0x00000080 == 0` por `ct mark & 0x0000007f == 0` (cobre tanto `0x00` quanto `0x80` evictado, preservando CS4 `0xa0`/AF41 `0xa2`/CS1 `0x88`!) e incluir `meta l4proto` na chave de `@ark_bulk_v4`.

#### Regra 4 (`15-ark-dscp-priority.nft:L34` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ct mark & 0x00000080 == 0 meta length > 1100 ct bytes > 134217728 udp sport { 80, 443 } update @ark_bulk_v4 { ip saddr . ip daddr . udp sport . udp dport limit rate over 5 mbytes/second burst 10 mbytes } ip dscp set cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Dynamic Bulk UDP IPv4 Demotion"`
- **Análise:** Par QUIC/HTTP3 UDP IPv4 da Regra 3. Sofre exatamente dos mesmos 3 problemas: wildcard em set anônimo (`L2-P0-304`), bypass por flowtable SW/HW e `ark_hybrid_ft` (`L2-P0-305`), exclusão de fluxos evictados `0x80` e colisão TCP/UDP no set `@ark_bulk_v4` (`L2-P1-308`).
- **Antes -> Depois:** `iifname != "lo" iifname != "br-*" ct mark & 0x0000007f == 0 meta length > 1100 ct bytes > 134217728 udp sport { 80, 443 } update @ark_bulk_v4 { ip saddr . ip daddr . meta l4proto . udp sport . udp dport limit rate over 5 mbytes/second burst 10 mbytes } ip dscp set cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088`.

#### Regra 5 (`15-ark-dscp-priority.nft:L35` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ct mark & 0x00000080 == 0 meta length > 1100 ct bytes > 134217728 tcp sport { 80, 443 } update @ark_bulk_v6 { ip6 saddr . ip6 daddr . tcp sport . tcp dport limit rate over 5 mbytes/second burst 10 mbytes } ip6 dscp set cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Dynamic Bulk TCP IPv6 Demotion"`
- **Análise:** Par TCP IPv6 da Regra 3. Mesmos defeitos: wildcard em set anônimo (`L2-P0-304`), bypass por flowtable (`L2-P0-305`), exclusão de `0x80` e colisão TCP/UDP em `@ark_bulk_v6` (`L2-P1-308`).
- **Antes -> Depois:** `iifname != "lo" iifname != "br-*" ct mark & 0x0000007f == 0 ... update @ark_bulk_v6 { ip6 saddr . ip6 daddr . meta l4proto . tcp sport . tcp dport ... }`.

#### Regra 6 (`15-ark-dscp-priority.nft:L36` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ct mark & 0x00000080 == 0 meta length > 1100 ct bytes > 134217728 udp sport { 80, 443 } update @ark_bulk_v6 { ip6 saddr . ip6 daddr . udp sport . udp dport limit rate over 5 mbytes/second burst 10 mbytes } ip6 dscp set cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Dynamic Bulk UDP IPv6 Demotion"`
- **Análise:** Par QUIC/HTTP3 UDP IPv6 da Regra 3. Mesmos defeitos: wildcard em set anônimo (`L2-P0-304`), bypass por flowtable (`L2-P0-305`), exclusão de `0x80` e colisão TCP/UDP em `@ark_bulk_v6` (`L2-P1-308`).
- **Antes -> Depois:** `iifname != "lo" iifname != "br-*" ct mark & 0x0000007f == 0 ... update @ark_bulk_v6 { ip6 saddr . ip6 daddr . meta l4proto . udp sport . udp dport ... }`.

#### Regra 7 (`15-ark-dscp-priority.nft:L40` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname != { "lo", "br-*" } ct mark & 0x00000080 == 0 meta l4proto tcp tcp flags & (syn | rst | fin) == 0 meta length > 256 return comment "ARK: Fast-path WAN TCP download"`
- **Análise:** Excelente ideia de fast-path para evitar 30+ regras em downloads TCP Gigabit, mas com 2 falhas: (a) **P0 (`L2-P0-304`)** usa wildcard `"br-*"` em set anônimo; (b) **P1 (`L2-P1-312`)** cobre apenas TCP — downloads QUIC/HTTP3/WireGuard UDP (`> 512B`, `< 128 MB`) continuam percorrendo todas as ~30 regras seguintes a 65k+ pps! Efeito colateral menor: pula `L104/L106` (P2P TCP `dport 6881/51413` entrante da WAN > 256B), aceitável pois P2P já devia ter sido classificado no handshake/LAN.
- **Antes -> Depois:** Substituir por `iifname != "lo" iifname != "br-*" ct mark & 0x00000080 == 0 meta l4proto tcp tcp flags & (syn | rst | fin) == 0 meta length > 256 return` e adicionar fast-path complementar para UDP grande `iifname != "lo" iifname != "br-*" ct mark & 0x00000080 == 0 meta l4proto udp meta length > 512 udp sport != { 3478-3497, 5349, 8801-8810 } return`.

#### Regra 8 (`15-ark-dscp-priority.nft:L45` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 meta length > 1100 ct bytes > 2097152 ct avgpkt > 600 ip dscp set cs0 ct mark set (ct mark & 0xffffff00) | 0x00000080 comment "ARK: Evict Elephant from Voice Tin IPv4"`
- **Análise:** Evicta fluxos elefantes IPv4 (`> 2 MB`, `avgpkt > 600B`, pacote `> 1100B`) do Voice Tin (`0xa0`) para Best Effort (`0x80`). **Falhas críticas:** (a) **P0 (`L2-P0-301`)**: neutralizada em 1 ms por `L58` (`meta length > 256` não dá `return` em ACKs `<= 256B` da LAN -> `L98/L100` + `L110` re-escrevem `ct mark = 0xa0` no ACK seguinte!); (b) **P0 (`L2-P0-305`)**: nunca dispara se o fluxo for offloaded em `flowtable ft`; (c) depende de `nf_conntrack_acct=1` (`nft_ct.c:L135-150`, ok via `99-ark-conntrack.conf`).
- **Antes -> Depois:** Corrigir `L58` removendo `meta length > 256` para que `ct mark = 0x80` seja permanente e não oscile de volta para `0xa0`.

#### Regra 9 (`15-ark-dscp-priority.nft:L46` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 meta length > 1100 ct bytes > 2097152 ct avgpkt > 600 ip6 dscp set cs0 ct mark set (ct mark & 0xffffff00) | 0x00000080 comment "ARK: Evict Elephant from Voice Tin IPv6"`
- **Análise:** Par IPv6 da Regra 8. Exatamente os mesmos 2 achados P0: oscilação de `ct mark` causada por `L58` (`L2-P0-301`) e bypass por flowtable (`L2-P0-305`).
- **Antes -> Depois:** Corrigir `L58` para dar `return` incondicional quando `ct mark & 0x00000080 != 0`.

#### Regra 10 (`15-ark-dscp-priority.nft:L47` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a2 meta length > 1100 ct bytes > 2097152 ct avgpkt > 600 ip dscp set cs0 ct mark set (ct mark & 0xffffff00) | 0x00000080 comment "ARK: Evict Elephant from Video Tin IPv4"`
- **Análise:** Evicta fluxos elefantes IPv4 do Video Tin (`0xa2` = AF41) para CS0 (`0x80`). **Atenção:** (a) **P0 (`L2-P0-301`)**: fluxo evictado (`0x80`) é re-promovido a `0xa2` (por `L86`+`L112`) ou a `0xa0` (por `L98-100`+`L110`) no próximo pacote `<= 256B` da LAN; (b) **P0 (`L2-P0-305`)**: bypass por flowtable; (c) **efeito colateral em videochamadas reais:** uma chamada Zoom/WebRTC HD legítima (2 Mbps, pacotes RTP de ~1150–1200B, `avgpkt ~800B`) excede 2 MB em **8 segundos** e é evictada do Video Tin AF41 para CS0!
- **Antes -> Depois:** Corrigir `L58` (`L2-P0-301`) e considerar limite mais alto para Video Tin (ex.: 16–32 MB ou taxa sustentada) se o objetivo for manter chamadas HD em AF41.

#### Regra 11 (`15-ark-dscp-priority.nft:L48` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a2 meta length > 1100 ct bytes > 2097152 ct avgpkt > 600 ip6 dscp set cs0 ct mark set (ct mark & 0xffffff00) | 0x00000080 comment "ARK: Evict Elephant from Video Tin IPv6"`
- **Análise:** Par IPv6 da Regra 10. Mesmos achados: oscilação via `L58` (`L2-P0-301`), bypass sob flowtable (`L2-P0-305`) e expulsão precoce (8 s) de videochamadas WebRTC/Zoom HD IPv6.
- **Antes -> Depois:** Corrigir `L58` e recalibrar o threshold de vídeo.

#### Regra 12 (`15-ark-dscp-priority.nft:L52` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 ip dscp set cs4 comment "ARK: Restore Conntrack CS4 Voice/Gaming IPv4"`
- **Análise:** Restaura DSCP `cs4` para todos os tamanhos de pacote de um fluxo IPv4 marcado com `0xa0` (corretamente evita reordenação intra-fluxo por tamanho em snapshots de jogos 520–960B). Bitmath `0xa0` (`0x80 | 0x20`) 100% consistente com `act_ctinfo` (`0x3f/0x80`) e `ark_hfsc_fqcodel.qos:L21`. Limitação estrutural: contornada em fluxos offloaded por `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Correta no escopo não-offloaded; sob `flow_offloading=1`, requer classificação em `tc` (`qosify`) ou exclusão de fluxos `0xa0` do flowtable (como `ark_hybrid_ft` faz).

#### Regra 13 (`15-ark-dscp-priority.nft:L53` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 ip6 dscp set cs4 comment "ARK: Restore Conntrack CS4 Voice/Gaming IPv6"`
- **Análise:** Par IPv6 da Regra 12. Bitmath `0xa0` exato e sem divisão por tamanho de pacote. Mesma limitação sob `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Mesma orientação da Regra 12.

#### Regra 14 (`15-ark-dscp-priority.nft:L54` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a2 ip dscp set af41 comment "ARK: Restore Conntrack AF41 Video IPv4"`
- **Análise:** Restaura `af41` (DSCP `34 = 0x22`, `0x80 | 0x22 = 0xa2`) para TCP e UDP IPv4 (compatível com `ark_prio_devices` em `hw-tune.sh:L1885`). Mesma limitação sob `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Mesma orientação da Regra 12.

#### Regra 15 (`15-ark-dscp-priority.nft:L55` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a2 ip6 dscp set af41 comment "ARK: Restore Conntrack AF41 Video IPv6"`
- **Análise:** Par IPv6 da Regra 14. Bitmath `0xa2` exato. Mesma limitação sob `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Mesma orientação da Regra 12.

#### Regra 16 (`15-ark-dscp-priority.nft:L56` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `ct mark & 0x000000ff == 0x00000088 ip dscp set cs1 comment "ARK: Restore Conntrack CS1 Bulk IPv4"`
- **Análise:** Restaura `cs1` (DSCP `8 = 0x08`, `0x80 | 0x08 = 0x88`) para fluxos Bulk IPv4 (TCP/UDP/outros). Bitmath consistente com `act_ctinfo` e `ark_hfsc_fqcodel.qos:L17`. Mesma limitação sob `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Mesma orientação da Regra 12.

#### Regra 17 (`15-ark-dscp-priority.nft:L57` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `ct mark & 0x000000ff == 0x00000088 ip6 dscp set cs1 comment "ARK: Restore Conntrack CS1 Bulk IPv6"`
- **Análise:** Par IPv6 da Regra 16. Bitmath `0x88` exato. Mesma limitação sob `flowtable ft` (`L2-P0-305`).
- **Antes -> Depois:** Mesma orientação da Regra 12.

#### Regra 18 (`15-ark-dscp-priority.nft:L58` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: D
- **Regra:** `ct mark & 0x00000080 != 0 meta l4proto { tcp, udp } meta length > 256 return comment "ARK: Fast-path already-classified Conntrack flow"`
- **Análise — BUG P0 CRÍTICO (`L2-P0-301`):** A condição `meta length > 256` impede o `return` para **todos os pacotes `<= 256B`** de fluxos já classificados (`ct mark & 0x80 != 0`)! Consequências comprovadas em cadeia:
  1. **Oscilação / ping-pong de `ct mark` após expulsão de elefantes (`L45-48`):** Um elefante expulso para `ct mark = 0x80` (CS0) envia um TCP ACK de 52–66B ou uTP/QUIC ACK `<= 256B` da LAN -> não retorna em `L58` -> cai em `L62-63` (`ect1`), `L86-89`, `L92-95` ou `L98-101` (nenhuma delas checa `ct mark & 0x80 == 0`!) -> tem DSCP reescrito para `cs4`/`af41` -> `L110-113` sobrescreve `ct mark` de `0x80` de volta para `0xa0`/`0xa2`! No pacote grande seguinte (`> 1100B`), `L45-48` expulsa de novo para `0x80`. Resultado: **ping-pong contínuo entre Voice/Video Tin e Best Effort + reordenação intra-fluxo!**
  2. **Re-promoção de fluxos CS1 (`0x88`)** que tenham pacotes pequenos na LAN coincidindo com portas de `L86-101` ou `ect1`.
  3. **Desperdício de CPU:** 100% dos pacotes de VoIP (60–200B) e 90% dos ticks de jogos (45–200B), já restaurados em `L52-55`, falham `meta length > 256` e reavaliam 34 regras + reescrevem `ct mark` a cada pacote!
- **Antes -> Depois:**
  ```nft
  # Antes (L58):
  ct mark & 0x00000080 != 0 meta l4proto { tcp, udp } meta length > 256 return comment "ARK: Fast-path already-classified Conntrack flow"
  # Depois:
  ct mark & 0x00000080 != 0 return comment "ARK: Fast-path already-classified Conntrack flow"
  ```
  *(Nota: `SYN|RST` iniciais ocorrem antes da classificação ou em conexões novas com `ct mark == 0`; se desejar preservar `RST` em CS5 para fluxos já marcados, bastaria uma regra `tcp flags & rst != 0 meta length <= 128` antes ou `tcp flags & (syn | rst) == 0` — nunca `meta length > 256`!)*

#### Regra 19 (`15-ark-dscp-priority.nft:L62` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname "br-*" meta l4proto udp ip ecn == ect1 meta length <= 512 ip dscp set cs4 comment "ARK: L4S ECT(1) Interactive IPv4 priority"`
- **Análise (`L2-P1-309`):** (a) Contradição com RFC 9332 (§2): L4S exige fila acoplada com marcação CE rasa (~1 ms), não promoção a Voice Tin `CS4` — pior, no motor `ark_hfsc_fqcodel.qos:L291`, `CS4` cai na fila `1:10` com **`noecn`**, matando completamente a sinalização CE do L4S! (b) Sistemas Apple (iOS 17+/macOS 14+) marcam fluxos QUIC/HTTP3 gerais com `ECT(1)`; qualquer pacote `<= 512B` promove o fluxo inteiro a `ct mark = 0xa0` (`L110`) no Voice Tin; (c) `iifname "br-*"` ignora LANs roteadas não-bridge.
- **Antes -> Depois:** Remover a promoção de `ECT(1)` para `CS4` (ou direcionar L4S para fila dedicada com `ce_threshold 1ms ce_threshold_selector 0x01/0x03` conforme RFC 9332, sem gravar `0xa0` no Voice Tin).

#### Regra 20 (`15-ark-dscp-priority.nft:L63` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `iifname "br-*" meta l4proto udp ip6 ecn == ect1 meta length <= 512 ip6 dscp set cs4 comment "ARK: L4S ECT(1) Interactive IPv6 priority"`
- **Análise:** Par IPv6 da Regra 19. Exatamente a mesma contradição RFC 9332 / `noecn` em `ark_hfsc_fqcodel.qos:L291` e promoção indevida de QUIC Apple IPv6 ao Voice Tin (`L2-P1-309`).
- **Antes -> Depois:** Mesma correção da Regra 19.

#### Regra 21 (`15-ark-dscp-priority.nft:L66` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `ip protocol icmp ip dscp set cs6 comment "ARK: ICMP Echo priority"`
- **Análise (`L2-P1-311`):** Sem filtro de `iifname`, sem `icmp type` (o comentário fala "Echo" mas casa todos os tipos ICMP!) e sem limite `meta length <= 512` (diferente de `ark_hfsc_fqcodel.qos:L32`). Um atacante na WAN (ou túnel ICMP na LAN) enviando ICMP de 1500B passa pelo wash `L27` e é imediatamente re-promovido a **CS6** (Network Control — WMM AC_VO / Voice Tin), permitindo saturação da fila de mais alta prioridade! (RFC 4594 §3.1 reserva CS6 a protocolos de roteamento.)
- **Antes -> Depois:** `ip protocol icmp icmp type { echo-request, echo-reply } meta length <= 128 ip dscp set cs4 comment "ARK: ICMP Echo bounded priority"` (ou limitar estritamente a `meta length <= 128` e considerar rate-limit).

#### Regra 22 (`15-ark-dscp-priority.nft:L67` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `ip6 nexthdr ipv6-icmp ip6 dscp set cs6 comment "ARK: ICMPv6 Echo priority"`
- **Análise (`L2-P1-311`):** Par IPv6 da Regra 21. Sem filtro de `iifname` nem `meta length <= 512`: promove floods ICMPv6 de 1500B vindos da WAN para `CS6` (WMM AC_VO / Voice Tin). Nota: `ip6 nexthdr ipv6-icmp` é sintaxe válida e também cobre NDP (`nd-neighbor-solicit`/`advert`, que legitimamente são pequenos `<= 128B`).
- **Antes -> Depois:** `ip6 nexthdr ipv6-icmp meta length <= 128 ip6 dscp set cs6 comment "ARK: ICMPv6 Control/Echo bounded priority"`.

#### Regra 23 (`15-ark-dscp-priority.nft:L70` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: DNS IPv4 priority"`
- **Análise (`L2-P1-311`):** Sem `meta length <= 512` e sem `iifname "br-*"` — túnel DNS (iodine/dnscat2) ou amplificação UDP 53 vinda da WAN com pacotes grandes recebe `CS6` (WMM AC_VO / Voice Tin).
- **Antes -> Depois:** `iifname "br-*" udp dport { 53, 853, 5353 } meta length <= 512 ip dscp set cs6 comment "ARK: DNS IPv4 priority"`.

#### Regra 24 (`15-ark-dscp-priority.nft:L71` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: DNS TCP IPv4 priority"`
- **Análise (`L2-P1-311`):** Sem `iifname "br-*"` nem `meta length` — transferência AXFR ou tráfego abusivo na porta TCP 53/853 (ou proxy rodando em 853) recebe `CS6` sem limite nem guarda anti-elefante (`L110-115` não salva CS6 em `ct mark`). Além disso, no HFSC (`ark_hfsc_fqcodel.qos:L25`), segmentos `<= 511B` vão para `1:10` e `> 511B` vão para `1:20` (reordenação intra-fluxo em DoT TCP).
- **Antes -> Depois:** `iifname "br-*" tcp dport { 53, 853, 5353 } meta length <= 512 ip dscp set cs6 comment "ARK: DNS TCP IPv4 priority"` (ou `cs4` com proteção `ct mark`/eviction).

#### Regra 25 (`15-ark-dscp-priority.nft:L72` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: DNS IPv6 priority"`
- **Análise (`L2-P1-311`):** Par IPv6 da Regra 23; sem `iifname "br-*"` nem `meta length <= 512`.
- **Antes -> Depois:** `iifname "br-*" udp dport { 53, 853, 5353 } meta length <= 512 ip6 dscp set cs6 comment "ARK: DNS IPv6 priority"`.

#### Regra 26 (`15-ark-dscp-priority.nft:L73` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: DNS TCP IPv6 priority"`
- **Análise (`L2-P1-311`):** Par IPv6 da Regra 24; sem `iifname "br-*"` nem `meta length <= 512`.
- **Antes -> Depois:** `iifname "br-*" tcp dport { 53, 853, 5353 } meta length <= 512 ip6 dscp set cs6 comment "ARK: DNS TCP IPv6 priority"`.

#### Regra 27 (`15-ark-dscp-priority.nft:L76` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 67, 68, 123, 546, 547 } ip dscp set cs6 comment "ARK: NTP/DHCP IPv4 priority"`
- **Análise (`L2-P1-311`, `L2-P2-305`):** Inclui portas DHCPv6 (`546, 547`) numa regra exclusivamente IPv4 (`ip dscp`), e não limita `meta length <= 512` (permite amplificação/flood UDP 123 vindo da WAN entrar em `CS6`).
- **Antes -> Depois:** `udp dport { 67, 68, 123 } meta length <= 512 ip dscp set cs6 comment "ARK: NTP/DHCP IPv4 priority"`.

#### Regra 28 (`15-ark-dscp-priority.nft:L77` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 123, 546, 547 } ip6 dscp set cs6 comment "ARK: NTP/DHCPv6 IPv6 priority"`
- **Análise (`L2-P1-311`):** Portas corretas para IPv6, mas sem `meta length <= 512` para impedir pacotes grandes na porta 123/546/547 vindos da WAN de irem para `CS6`.
- **Antes -> Depois:** `udp dport { 123, 546, 547 } meta length <= 512 ip6 dscp set cs6 comment "ARK: NTP/DHCPv6 IPv6 priority"`.

#### Regra 29 (`15-ark-dscp-priority.nft:L82` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `tcp flags & (syn | rst) != 0 meta length <= 128 ip dscp set cs5 comment "ARK: TCP Control IPv4 priority"`
- **Análise:** Excelente disciplina de engenharia em `prerouting`: exclui `PSH` e `FIN` para evitar reordenação intra-fluxo e limita a `<= 128B`. Única ressalva menor: sem `iifname` (um SYN flood externo da WAN entra no Voice Tin/AC_VO, ainda que limitado a <= 128B; restringir ou aceitar apenas `ct state new`/SYN-ACK estabelecido mitiga SYN flood WAN).
- **Antes -> Depois:** Opcionalmente `iifname "br-*" tcp flags & (syn | rst) != 0 meta length <= 128 ip dscp set cs5` para não promover SYN floods externos da WAN em WMM AC_VO.

#### Regra 30 (`15-ark-dscp-priority.nft:L83` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: A
- **Regra:** `tcp flags & (syn | rst) != 0 meta length <= 128 ip6 dscp set cs5 comment "ARK: TCP Control IPv6 priority"`
- **Análise:** Par IPv6 da Regra 29. Correta e segura contra reordenação; mesma observação menor sobre SYN flood vindo da WAN (e nota: header IPv6 tem 40B + 20–40B TCP = 60–80B, cabe em `<= 128B`).
- **Antes -> Depois:** Mesma sugestão opcional da Regra 29.

#### Regra 31 (`15-ark-dscp-priority.nft:L86` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 3478-3497, 5349, 8801-8810 } ip dscp set af41 comment "ARK: WebRTC/Zoom Outgoing IPv4 Video priority"`
- **Análise:** Marca saída STUN/TURN/WebRTC/Zoom/Teams IPv4 como `af41` (salva em `ct mark = 0xa2` pela `L112`). Porém: (a) **sem `iifname "br-*"`**, embora comentada como "Outgoing" (`L2-P1-311`); (b) interage com `L2-P0-301` (`L58` deixa fluxos já evictados `0x80` caírem aqui e serem re-promovidos a `0xa2`).
- **Antes -> Depois:** `iifname "br-*" ct mark & 0x00000080 == 0 udp dport { 3478-3497, 5349, 8801-8810 } ip dscp set af41 comment "ARK: WebRTC/Zoom Outgoing IPv4 Video priority"`.

#### Regra 32 (`15-ark-dscp-priority.nft:L87` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `udp sport { 3478-3497, 5349, 8801-8810 } ip dscp set af41 comment "ARK: WebRTC/Zoom Incoming IPv4 Video priority"`
- **Análise (`L2-P1-311`):** Permite que qualquer host externo na WAN envie pacotes UDP forjados com `sport 3478` (STUN) ou `8801` (Zoom) e receba `AF41` (WMM AC_VI) diretamente após o wash `L27`, sem exigir `ct state established` nem que o fluxo tenha sido iniciado pela LAN! Além disso, para conexões iniciadas pela LAN, `L54` (`ct mark == 0xa2`) + `act_ctinfo` **já** restauram `AF41` no sentido entrante, tornando `L87` desnecessária (exceto para o 1º reply se `ct mark` não tivesse sido salvo, o que não ocorre porque `L86`+`L112` já salvaram `0xa2` no pacote 1!).
- **Antes -> Depois:** Exigir `ct state established` (ou remover `L87` confiando em `L86` + `L112` + `L54` + `act_ctinfo`).

#### Regra 33 (`15-ark-dscp-priority.nft:L88` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 3478-3497, 5349, 8801-8810 } ip6 dscp set af41 comment "ARK: WebRTC/Zoom Outgoing IPv6 Video priority"`
- **Análise:** Par IPv6 da Regra 31; falta `iifname "br-*"` e guarda `ct mark & 0x00000080 == 0` (`L2-P1-311`, `L2-P0-301`).
- **Antes -> Depois:** `iifname "br-*" ct mark & 0x00000080 == 0 udp dport { 3478-3497, 5349, 8801-8810 } ip6 dscp set af41`.

#### Regra 34 (`15-ark-dscp-priority.nft:L89` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `udp sport { 3478-3497, 5349, 8801-8810 } ip6 dscp set af41 comment "ARK: WebRTC/Zoom Incoming IPv6 Video priority"`
- **Análise (`L2-P1-311`):** Par IPv6 da Regra 32; permite spoofing WAN de `AF41` sem `ct state established` e é redundante com `L88`+`L113`+`L55`+`act_ctinfo`.
- **Antes -> Depois:** Remover (ou restringir a `ct state established`).

#### Regra 35 (`15-ark-dscp-priority.nft:L92` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 5060, 5061, 50000-50100 } meta length <= 256 ip dscp set cs4 comment "ARK: Discord/VoIP Outgoing IPv4 Voice priority"`
- **Análise:** Marca saída SIP (`5060-5061`) e faixa Discord RTC (`50000-50100`) `<= 256B` como `cs4`. Porém: (a) sem `iifname "br-*"` (aceita pacotes vindos da WAN para `dport 5060`); (b) totalmente subsumida para `br-*` pela Regra 39 (`L98`), que já inclui `5000-5500` e `41642-51412` até `<= 512B`! (c) Nota: Discord RTC usa `50000-65535`, não apenas `50000-50100`.
- **Antes -> Depois:** `iifname "br-*" ct mark & 0x00000080 == 0 udp dport { 5060, 5061, 50000-50100 } meta length <= 256 ip dscp set cs4` (após sanear a faixa excessiva de `L98`).

### 5.3 Auditoria REGRA POR REGRA de `15-ark-dscp-priority.nft` (Regras 36 a 69)

#### Regra 36 (`15-ark-dscp-priority.nft:L93` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `udp sport { 5060, 5061, 50000-50100 } meta length <= 256 ip dscp set cs4 comment "ARK: Discord/VoIP Incoming IPv4 Voice priority"`
- **Análise (`L2-P1-311`):** Sem filtro `ct state established` nem verificação de origem: qualquer host externo na WAN pode enviar pacotes UDP `<= 256B` com `sport 5060` ou `50000-50100` e ser promovido a `CS4` (WMM AC_VI) após o wash `L27`. Para fluxos legítimos iniciados pela LAN, `L92`+`L110`+`L52`+`act_ctinfo` já restauram `CS4` no retorno!
- **Antes -> Depois:** Remover ou exigir `ct state established` (deixando a restauração bidirecional a cargo de `ct mark 0xa0`).

#### Regra 37 (`15-ark-dscp-priority.nft:L94` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 5060, 5061, 50000-50100 } meta length <= 256 ip6 dscp set cs4 comment "ARK: Discord/VoIP Outgoing IPv6 Voice priority"`
- **Análise:** Par IPv6 da Regra 35; falta `iifname "br-*"` e guarda `ct mark & 0x00000080 == 0`; subsumida por `L99` (`5000-5500` e `41642-51412`).
- **Antes -> Depois:** `iifname "br-*" ct mark & 0x00000080 == 0 udp dport { 5060, 5061, 50000-50100 } meta length <= 256 ip6 dscp set cs4`.

#### Regra 38 (`15-ark-dscp-priority.nft:L95` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: C
- **Regra:** `udp sport { 5060, 5061, 50000-50100 } meta length <= 256 ip6 dscp set cs4 comment "ARK: Discord/VoIP Incoming IPv6 Voice priority"`
- **Análise (`L2-P1-311`):** Par IPv6 da Regra 36; permite spoofing WAN de `CS4` sem `ct state established` e é redundante com `L94`+`L111`+`L53`+`act_ctinfo`.
- **Antes -> Depois:** Remover ou exigir `ct state established`.

#### Regra 39 (`15-ark-dscp-priority.nft:L98` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: D
- **Regra:** `iifname "br-*" udp dport { 88, 500, 1119, 3074-3079, 3544, 3658-3659, 4379-4380, 4500, 5000-5500, 6000-6190, 6672, 7000-8100, 9000-9100, 9295-9308, 9987, 10000-10612, 11000-11500, 12000-14100, 17000-41640, 41642-51412, 51414-51819, 51821-65535 } meta length <= 512 ip dscp set cs4 comment "ARK: Competitive Gaming Ports IPv4 priority"`
- **Análise — BUG P0 CRÍTICO (`L2-P0-303`):**
  1. Os intervalos `17000-41640, 41642-51412, 51414-51819, 51821-65535` abrangem **48.533 portas UDP (~74% de todas as 65.535 portas, incluindo toda a faixa efêmera IANA 49152–65535 e Linux 32768–60999)**, excluindo apenas 3 portas (41641, 51413, 51820)!
  2. Qualquer peer BitTorrent/uTP em porta aleatória, QUIC não-443, VPN customizada, IPTV ou transferência UDP cujo 1º pacote seja `<= 512B` recebe `cs4` e é imediatamente gravado em `ct mark = 0xa0` por `L110`, inundando o Voice Tin (CAKE) e a fila RT `1:10` (HFSC) com até 2 MB por peer (e **sem expulsão definitiva** devido a `L2-P0-301`!).
  3. Inclui ainda `500` e `4500` (IPsec IKE/NAT-T): qualquer túnel VPN IPsec inteiro cujo handshake/keepalive seja `<= 512B` é promovido a `CS4` Voice/Gaming Tin!
  4. `88` (Kerberos/Xbox) e `3544` (Teredo) também promovem túneis Teredo inteiros.
- **Antes -> Depois:** Restringir estritamente a portas reais conhecidas de jogos competitivos (removendo o bloco catch-all `17000-65535` e túneis `500, 4500, 3544`, ou usando classificação baseada em esparsidade/taxa de pacotes por fluxo como `qosify`/CAKE sparse boost) e exigir `ct mark & 0x00000080 == 0`:
  ```nft
  iifname "br-*" ct mark & 0x00000080 == 0 udp dport { 3074-3079, 3658-3659, 4379-4380, 6112-6120, 7777-7784, 9295-9308, 19132, 27015-27050 } meta length <= 512 ip dscp set cs4 comment "ARK: Competitive Gaming Ports IPv4 priority"
  ```

#### Regra 40 (`15-ark-dscp-priority.nft:L99` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: D
- **Regra:** `iifname "br-*" udp dport { 88, 500, 1119, 3074-3079, 3544, 3658-3659, 4379-4380, 4500, 5000-5500, 6000-6190, 6672, 7000-8100, 9000-9100, 9295-9308, 9987, 10000-10612, 11000-11500, 12000-14100, 17000-41640, 41642-51412, 51414-51819, 51821-65535 } meta length <= 512 ip6 dscp set cs4 comment "ARK: Competitive Gaming Ports IPv6 priority"`
- **Análise — BUG P0 CRÍTICO (`L2-P0-303`):** Par IPv6 da Regra 39. Captura as mesmas 48.533 portas UDP efêmeras + IPsec `500/4500`, inundando o Voice Tin/RT com uTP/BitTorrent/VPN IPv6 e oscilando via `L58` (`L2-P0-301`).
- **Antes -> Depois:** Mesma redução estrita de portas + `ct mark & 0x00000080 == 0` da Regra 39.

#### Regra 41 (`15-ark-dscp-priority.nft:L100` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" tcp dport { 3074, 3659, 5222-5223, 6112-6120, 7889, 8013, 8088, 8393-8400, 10000-10500, 11920, 13004, 14000, 15692, 17000, 17500, 18081, 19132, 20000-20400, 25565, 27014-27050 } meta length <= 512 ip dscp set cs4 comment "ARK: Competitive Gaming TCP Control IPv4 priority"`
- **Análise:** Lista muito mais sensata que `L98`, porém: (a) **interage com `L2-P0-301`:** downloads Steam/Blizzard em `27014-27050` ou `6112-6120` evictados em `L45` (`ct mark = 0x80`) têm cada TCP ACK `<= 256B` re-promovido aqui porque falta `ct mark & 0x00000080 == 0` e `L58` não retorna em `<= 256B`; (b) inclui `5222-5223` (XMPP/Apple Push/chat) e `17500` (Dropbox LAN Sync!).
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0` e remover `17500` (Dropbox) se não for jogo.

#### Regra 42 (`15-ark-dscp-priority.nft:L101` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" tcp dport { 3074, 3659, 5222-5223, 6112-6120, 7889, 8013, 8088, 8393-8400, 10000-10500, 11920, 13004, 14000, 15692, 17000, 17500, 18081, 19132, 20000-20400, 25565, 27014-27050 } meta length <= 512 ip6 dscp set cs4 comment "ARK: Competitive Gaming TCP Control IPv6 priority"`
- **Análise:** Par IPv6 da Regra 41; mesma vulnerabilidade à oscilação com `L58` (`L2-P0-301`) e inclusão de `17500`.
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0` e auditar porta `17500`.

#### Regra 43 (`15-ark-dscp-priority.nft:L104` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 2710, 6881-6889, 6969, 8999, 16881, 51413 } ip dscp set cs1 comment "ARK: P2P Bulk TCP IPv4 demotion"`
- **Análise (`L2-P2-305`):** Rebaixa portas padrão BitTorrent TCP IPv4 para `cs1`. Porém: (a) não casa `tcp sport` para peers remotos conectando ou respondendo em portas P2P; (b) quando um peer remoto conecta pela WAN a um cliente LAN port-forwarded em `dport 51413`, `L104` marca `cs1`, mas `L114` exige `iifname "br-*"`, então `ct mark = 0x88` **nunca** é salvo para esse fluxo entrante; além disso `L40` pula `L104` para pacotes WAN `> 256B`!
- **Antes -> Depois:** Cobrir `tcp dport` e `tcp sport` (ou salvar `cs1` em `ct mark` independentemente de `iifname` para portas P2P quando `ct mark & 0x80 == 0`).

#### Regra 44 (`15-ark-dscp-priority.nft:L105` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 2710, 6881-6889, 6969, 8999, 16881, 51413 } ip dscp set cs1 comment "ARK: P2P Bulk UDP IPv4 demotion"`
- **Análise (`L2-P2-305`):** Par UDP IPv4 da Regra 43. Nota de precedência interessante: como `L105` roda *depois* de `L98`, as portas `6881-6889, 6969, 8999, 16881, 51413` (que não estão ou sobrepõem `L98`) terminam em `cs1` antes de `L114` — **mas** `2710` não está em `L98` e qualquer outra porta aleatória de BitTorrent em `17000-65535` já foi sequestrada por `L98` como `cs4` (`L2-P0-303`)! Falta `udp sport` e persistência para conexões P2P entrantes pela WAN.
- **Antes -> Depois:** Combinar com saneamento de `L98` (`L2-P0-303`) e persistir `0x88` para fluxos P2P entrantes também.

#### Regra 45 (`15-ark-dscp-priority.nft:L106` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 2710, 6881-6889, 6969, 8999, 16881, 51413 } ip6 dscp set cs1 comment "ARK: P2P Bulk TCP IPv6 demotion"`
- **Análise (`L2-P2-305`):** Par TCP IPv6 da Regra 43; mesmas limitações de `sport`, `L40` e falta de gravação de `ct mark` para conexões entrantes da WAN em `L115`.
- **Antes -> Depois:** Mesma correção da Regra 43.

#### Regra 46 (`15-ark-dscp-priority.nft:L107` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `udp dport { 2710, 6881-6889, 6969, 8999, 16881, 51413 } ip6 dscp set cs1 comment "ARK: P2P Bulk UDP IPv6 demotion"`
- **Análise (`L2-P2-305`):** Par UDP IPv6 da Regra 44; mesmas limitações.
- **Antes -> Depois:** Mesma correção da Regra 44.

#### Regra 47 (`15-ark-dscp-priority.nft:L110` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" meta l4proto { tcp, udp } ip dscp == cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 comment "ARK: Save CS4 Voice/Gaming to ct mark IPv4"`
- **Análise:** Persiste `CS4` (`0x80 | 0x20 = 0xa0`) preservando os 24 bits superiores de `ct mark` (`0xffffff00`, seguro com `mwan3` `0x3F00`). Porém: (a) **sem guarda `ct mark & 0x00000080 == 0`**, torna-se o gatilho que concretiza o bug P0 de oscilação `L2-P0-301` (sobrescrevendo `0x80` de volta para `0xa0`!); (b) aceita `ip dscp == cs4` vindo **direto de qualquer cliente LAN** (um app LAN mal-comportado ou Windows QoS marcando `cs4` em download/upload conquista `ct mark = 0xa0` até 2 MB, mesmo sem casar nenhuma regra ARK); (c) `iifname "br-*"` ignora clientes em LAN roteada não-bridge ou `wg*`.
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0` (em conjunto com correção de `L58`).

#### Regra 48 (`15-ark-dscp-priority.nft:L111` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" meta l4proto { tcp, udp } ip6 dscp == cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 comment "ARK: Save AF41/CS4 Voice/Gaming to ct mark IPv6"`
- **Análise:** Par IPv6 da Regra 47. Mesma ausência de guarda `ct mark & 0x00000080 == 0` (`L2-P0-301`) + comentário impreciso (`AF41/CS4` quando a regra só casa `cs4`; `L2-P2-305`).
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0` e corrigir comentário para `"ARK: Save CS4 Voice/Gaming to ct mark IPv6"`.

#### Regra 49 (`15-ark-dscp-priority.nft:L112` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" meta l4proto udp ip dscp == af41 ct mark set (ct mark & 0xffffff00) | 0x000000a2 comment "ARK: Save AF41 Video to ct mark IPv4"`
- **Análise:** Persiste `AF41` (`0x80 | 0x22 = 0xa2`) para UDP IPv4 preservando bits 8..31. Mesma ausência de guarda `ct mark & 0x00000080 == 0` (`L2-P0-301`) e dependência de `iifname "br-*"`.
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0`.

#### Regra 50 (`15-ark-dscp-priority.nft:L113` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" meta l4proto udp ip6 dscp == af41 ct mark set (ct mark & 0xffffff00) | 0x000000a2 comment "ARK: Save AF41 Video to ct mark IPv6"`
- **Análise:** Par IPv6 da Regra 49; mesma ausência de guarda `ct mark & 0x00000080 == 0` (`L2-P0-301`).
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0`.

#### Regra 51 (`15-ark-dscp-priority.nft:L114` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" ip dscp == cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Save CS1 Bulk to ct mark IPv4"`
- **Análise:** Persiste `CS1` (`0x80 | 0x08 = 0x88`) preservando bits 8..31 (e permite a clientes LAN que marquem voluntariamente backups com CS1 terem o fluxo persistido como Bulk — ótimo!). Ressalva: exigir `iifname "br-*"` impede persistir `cs1` para conexões P2P entrantes pela WAN marcadas por `L104-105` (`L2-P2-305`), e falta `ct mark & 0x00000080 == 0`.
- **Antes -> Depois:** Adicionar `ct mark & 0x00000080 == 0` (e avaliar remover `iifname "br-*"` aqui já que `L27` já lavou qualquer `cs1` externo da WAN!).

#### Regra 52 (`15-ark-dscp-priority.nft:L115` | `ark_dscp_prerouting`, hook `prerouting`, prio `-155`) — Nota: B
- **Regra:** `iifname "br-*" ip6 dscp == cs1 ct mark set (ct mark & 0xffffff00) | 0x00000088 comment "ARK: Save CS1 Bulk to ct mark IPv6"`
- **Análise:** Par IPv6 da Regra 51; mesmas observações (`L2-P2-305`).
- **Antes -> Depois:** Mesma correção da Regra 51.

#### Regra 53 (`15-ark-dscp-priority.nft:L122` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: A
- **Regra:** `ip protocol icmp ip dscp set cs6 comment "ARK: Local ICMP Reply priority"`
- **Análise:** Marca sondagens/respostas ICMP originadas no roteador como `cs6` (não é afetado por flowtable, pois `output` é tráfego local, não encaminhado). Ressalva menor: sem `meta length <= 128` (um `ping -s 1400` local no roteador usa CS6).
- **Antes -> Depois:** `ip protocol icmp meta length <= 128 ip dscp set cs6 comment "ARK: Local ICMP Reply priority"`.

#### Regra 54 (`15-ark-dscp-priority.nft:L123` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: A
- **Regra:** `ip6 nexthdr ipv6-icmp ip6 dscp set cs6 comment "ARK: Local ICMPv6 Reply priority"`
- **Análise:** Par IPv6 da Regra 53 (cobre também Router Advertisements/Neighbor Discovery originados pelo roteador — legítimo em CS6). Mesma ressalva menor de `meta length <= 256` (RA com RDNSS pode ultrapassar 128B, `<= 256B` é seguro).
- **Antes -> Depois:** `ip6 nexthdr ipv6-icmp meta length <= 256 ip6 dscp set cs6 comment "ARK: Local ICMPv6 Reply priority"`.

#### Regra 55 (`15-ark-dscp-priority.nft:L126` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: S
- **Regra:** `udp sport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: Local DNS Reply priority"`
- **Análise:** Respostas DNS UDP locais (`dnsmasq`/`AdGuardHome` -> LAN/Wi-Fi). Sintaxe e escopo (`output`) corretos; acelera entrega de respostas DNS em Wi-Fi WMM sob carga.
- **Antes -> Depois:** Sem alteração obrigatória (Nota S).

#### Regra 56 (`15-ark-dscp-priority.nft:L127` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: B
- **Regra:** `tcp sport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: Local DNS TCP Reply priority"`
- **Análise (`L2-P1-310`):** Marca respostas DNS/DoT TCP locais como `cs6`, porém a Regra 67 (`L142`) executa depois na mesma chain e **rebaixa** pacotes `SYN|RST|FIN` dessas conexões DNS TCP de `cs6` para `cs5`!
- **Antes -> Depois:** Proteger `L142` com `ip dscp == cs0` (e remover `fin` de `L142`).

#### Regra 57 (`15-ark-dscp-priority.nft:L128` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: S
- **Regra:** `udp sport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: Local DNS IPv6 Reply priority"`
- **Análise:** Par IPv6 da Regra 55; correta em `output`.
- **Antes -> Depois:** Sem alteração obrigatória (Nota S).

#### Regra 58 (`15-ark-dscp-priority.nft:L129` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: B
- **Regra:** `tcp sport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: Local DNS TCP IPv6 Reply priority"`
- **Análise (`L2-P1-310`):** Par IPv6 da Regra 56; sofre downgrade de `cs6` -> `cs5` nos flags `SYN|RST|FIN` pela Regra 68 (`L143`).
- **Antes -> Depois:** Proteger `L143` com `ip6 dscp == cs0`.

#### Regra 59 (`15-ark-dscp-priority.nft:L130` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: S
- **Regra:** `udp dport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: Local Outbound DNS IPv4 priority"`
- **Análise:** Consultas DNS UDP originadas pelo roteador (`dnsmasq`/`AdGuardHome` -> WAN). Correta em `output` (não sofre offload).
- **Antes -> Depois:** Sem alteração obrigatória (Nota S).

#### Regra 60 (`15-ark-dscp-priority.nft:L131` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 53, 853, 5353 } ip dscp set cs6 comment "ARK: Local Outbound DNS TCP IPv4 priority"`
- **Análise (`L2-P1-310`):** Sofre downgrade de `cs6` -> `cs5` em `SYN|RST|FIN` pela Regra 67 (`L142`).
- **Antes -> Depois:** Proteger `L142` com `ip dscp == cs0`.

#### Regra 61 (`15-ark-dscp-priority.nft:L132` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: S
- **Regra:** `udp dport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: Local Outbound DNS IPv6 priority"`
- **Análise:** Par IPv6 da Regra 59; correta em `output`.
- **Antes -> Depois:** Sem alteração obrigatória (Nota S).

#### Regra 62 (`15-ark-dscp-priority.nft:L133` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: B
- **Regra:** `tcp dport { 53, 853, 5353 } ip6 dscp set cs6 comment "ARK: Local Outbound DNS TCP IPv6 priority"`
- **Análise (`L2-P1-310`):** Par IPv6 da Regra 60; sofre downgrade de `cs6` -> `cs5` pela Regra 68 (`L143`).
- **Antes -> Depois:** Proteger `L143` com `ip6 dscp == cs0`.

#### Regra 63 (`15-ark-dscp-priority.nft:L136` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `meta skuid 65534 tcp dport 443 ip dscp set cs6 comment "ARK: Dual-DoH HTTPS IPv4 priority"`
- **Análise (`L2-P1-310`):** Verificado em `openwrt/packages/master/net/https-dns-proxy/files/etc/init.d/https-dns-proxy:L276` que `https-dns-proxy` realmente roda como `nobody` (UID 65534) por padrão. **Porém:** (a) UID `65534` (`nobody`) é compartilhado com outros daemons OpenWrt (`dnsmasq`, `unbound`, `adblock`, `stubby`) e a regra não tem limite de tamanho nem destino — qualquer download HTTPS de outro serviço rodando como `nobody` entra em `CS6` (Network Control, RFC 4594 §3.1) sem eviction; (b) `L142` sobrescreve `SYN|RST|FIN` deste fluxo para `cs5`; (c) sob `ark_hfsc_fqcodel.qos:L25`, pacotes `<= 511B` vão para `1:10` e `> 511B` (ex. TLS ClientHello > 511B) vão para `1:20`.
- **Antes -> Depois:** Usar usuário dedicado para `https-dns-proxy` (ou limitar ao menos `meta length <= 512` e usar `cs4` em vez de `cs6`, além de proteger `L142` com `ip dscp == cs0`).

#### Regra 64 (`15-ark-dscp-priority.nft:L137` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `meta skuid 65534 udp dport 443 ip dscp set cs6 comment "ARK: Dual-DoH QUIC IPv4 priority"`
- **Análise (`L2-P1-310`):** Par QUIC/HTTP3 IPv4 da Regra 63. Mesmo compartilhamento amplo do UID `65534` (`nobody`) sem limite de tamanho para `CS6`.
- **Antes -> Depois:** Limitar `meta length <= 512` (ou usuário dedicado) e preferir `cs4`.

#### Regra 65 (`15-ark-dscp-priority.nft:L138` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `meta skuid 65534 tcp dport 443 ip6 dscp set cs6 comment "ARK: Dual-DoH HTTPS IPv6 priority"`
- **Análise (`L2-P1-310`):** Par HTTPS IPv6 da Regra 63; mesmo risco de compartilhamento de `nobody` + downgrade por `L143`.
- **Antes -> Depois:** Mesma correção da Regra 63.

#### Regra 66 (`15-ark-dscp-priority.nft:L139` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `meta skuid 65534 udp dport 443 ip6 dscp set cs6 comment "ARK: Dual-DoH QUIC IPv6 priority"`
- **Análise (`L2-P1-310`):** Par QUIC IPv6 da Regra 64; mesmo risco de compartilhamento de `nobody`.
- **Antes -> Depois:** Mesma correção da Regra 64.

#### Regra 67 (`15-ark-dscp-priority.nft:L142` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `tcp flags & (syn | rst | fin) != 0 ip dscp set cs5 comment "ARK: Local TCP Control IPv4 priority"`
- **Análise (`L2-P1-310`):** Contraria frontalmente a lição já aplicada pelo próprio autor em `L80-83`! Incluir **`fin`** sem `meta length <= 128` faz pacotes `FIN` (inclusive `FIN+PSH` com payload final) de serviços locais (`uhttpd`/LuCI, `dropbear`/SSH, `ksmbd`, `curl`) saltarem do tin Best Effort (CS0) para o Voice Tin (CS5), **ultrapassando os segmentos de dados CS0 em trânsito** e gerando reordenação intra-fluxo! Além disso, executa sem checar `ip dscp == cs0`, **rebaixando** `SYN`/`RST`/`FIN` de DNS/DoH TCP (`L127,131,136`) de `cs6` para `cs5`.
- **Antes -> Depois:**
  ```nft
  ip dscp == cs0 tcp flags & (syn | rst) != 0 meta length <= 128 ip dscp set cs5 comment "ARK: Local TCP Control IPv4 priority"
  ```

#### Regra 68 (`15-ark-dscp-priority.nft:L143` | `ark_dscp_output`, hook `output`, prio `-155`) — Nota: C
- **Regra:** `tcp flags & (syn | rst | fin) != 0 ip6 dscp set cs5 comment "ARK: Local TCP Control IPv6 priority"`
- **Análise (`L2-P1-310`):** Par IPv6 da Regra 67; mesma reordenação intra-fluxo em `FIN` sem limite de tamanho e downgrade de DNS/DoH TCP IPv6 (`L129,133,138`) de `cs6` para `cs5`.
- **Antes -> Depois:**
  ```nft
  ip6 dscp == cs0 tcp flags & (syn | rst) != 0 meta length <= 128 ip6 dscp set cs5 comment "ARK: Local TCP Control IPv6 priority"
  ```

#### Regra 69 (`15-ark-dscp-priority.nft:L150` | `ark_cone_nat`, hook `postrouting`, prio `+95`) — Nota: D
- **Regra:** `oifname != { "lo", "br-*", "wlan*", "phy*", "ap*", "wg*", "zt*", "tailscale*", "tun*", "tap*", "connectify*", "docker*" } meta nfproto ipv4 meta l4proto udp masquerade persistent comment "ARK: Endpoint-Independent Mapping (Cone NAT) for UDP Gaming"`
- **Análise — DUPLO BUG P0 CRÍTICO (`L2-P0-302` + `L2-P0-304`):**
  1. **`masquerade persistent` é 100% NO-OP para single-IP NAT e NÃO implementa EIM / Cone NAT (RFC 4787):** Provado diretamente no kernel Linux v6.12:
     - `net/netfilter/nf_nat_masquerade.c:L67-74`: `masquerade` fixa `min_addr.ip = max_addr.ip = newsrc` (endereço único da interface de saída).
     - `net/netfilter/nf_nat_core.c:L548-573`: `NF_NAT_RANGE_PERSISTENT` é consultado **exclusivamente** em `find_best_ips_proto()` para omitir `dst` do hash `jhash2` ao escolher um IP dentro de uma faixa multi-IP (`dist = maxip - minip + 1`). Quando `min_addr == max_addr` (`dist = 1`), `reciprocal_scale(j, 1)` é **identicamente `0`** com ou sem `persistent`!
     - `net/netfilter/nf_nat_core.c:L581-768`: `get_unique_tuple()` / `nf_nat_l4proto_unique_tuple()` **nunca** consultam `NF_NAT_RANGE_PERSISTENT` na seleção de portas UDP! O Linux já tenta preservar a porta de origem (`nf_nat_used_tuple_new`) no `masquerade` normal, e em caso de colisão escolhe porta aleatória independentemente da flag `persistent`.
  2. **Sequestro do `chain srcnat` (`priority 100`) do `fw4`:** Provado em `net/netfilter/nf_nat_core.c:L944-960` (`nf_nat_inet_fn`): assim que a chain em prioridade `95` (`srcnat - 5`) executa `masquerade`, `nf_nat_initialized(ct, NF_NAT_MANIP_SRC)` torna-se verdadeiro e o loop de hooks NAT faz **`goto do_nat;`**, **pulando completamente a chain `srcnat` (`priority 100`) do `fw4`**! Isso causa:
     - **Masquerade UDP indevido** em qualquer interface roteada fora da lista de negação hardcoded: VLANs/DMZs roteadas (`eth0.10`, `lan2` não-bridged), túneis `ovpn*`, `xfrm*`, `vti*`, `gre*`, `sit*`, `464xlat`/`clat*` (quebrando roteamento simétrico — TCP vai sem NAT, UDP sai mascarado!);
     - **Bypass silencioso** de zonas UCI com `option masq 0`, restrições `option masq_src` / `option masq_dest` e regras customizadas `config nat` SNAT para UDP!
  3. **Quebra em OpenWrt 22.03 (`nftables 1.0.2`, `L2-P0-304`):** A expressão `oifname != { "lo", "br-*", "wlan*", ... }` coloca **11 wildcards dentro de um set anônimo**, recurso introduzido apenas no `nftables 1.0.3` (`changes-nftables-1.0.3.txt:L14,L18,L24`). Em OpenWrt 22.03, rejeita toda a `table inet fw4` ou trata `"br-*"` literalmente (mascarando UDP na própria LAN `br-lan`!).
- **Antes -> Depois:**
  ```nft
  # Antes (L146-151):
  chain ark_cone_nat {
      type nat hook postrouting priority srcnat - 5; policy accept;
      oifname != { "lo", "br-*", "wlan*", "phy*", "ap*", "wg*", "zt*", "tailscale*", "tun*", "tap*", "connectify*", "docker*" } meta nfproto ipv4 meta l4proto udp masquerade persistent comment "ARK: Endpoint-Independent Mapping (Cone NAT) for UDP Gaming"
  }
  # Depois:
  # REMOVER integralmente chain ark_cone_nat de 15-ark-dscp-priority.nft.
  # Deixar o masquerade nativo por zona do fw4 (chain srcnat, respeitando option masq / masq_src / custom SNAT),
  # e ativar Full-Cone/EIM real apenas quando kmod-nft-fullcone (firewall.@defaults[0].fullcone) ou einat-ebpf estiver instalado.
  ```

---

## Achados da Parte 3

**Resumo quantitativo:** **6 P0 | 14 P1 | 5 P2** (Total: **25 achados verificados**, zero falsos positivos).

| ID | Sev | arquivo:linhas | resumo | referência |
| :--- | :---: | :--- | :--- | :--- |
| `L2-P0-301` | **P0** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L58,L45-48,L62-63,L98-101,L110-115` | Guarda `meta length > 256` em `L58` impede `return` em pacotes `<= 256B` (TCP/uTP/QUIC ACKs) de fluxos já classificados/evictados (`0x80`/`0x88`), fazendo `L62-101`+`L110-113` re-promoverem `ct mark` para `0xa0`/`0xa2` a cada ACK (oscilação/ping-pong entre tins e reordenação intra-fluxo) e obrigando 100% dos pacotes VoIP/gaming a reavaliar 34 regras. | `net/netfilter/nft_ct.c` (v6.12); `wiki.nftables.org` |
| `L2-P0-302` | **P0** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L146-151` | `chain ark_cone_nat` (`priority srcnat - 5` = 95) com `masquerade persistent` é 100% no-op para single-IP NAT e portas UDP (não implementa EIM/RFC 4787) e curto-circuita `nf_nat_inet_fn()`, sequestrando `fw4` `srcnat` (`100`) e mascarando indevidamente UDP em interfaces roteadas/DMZ/VPN/`option masq 0` fora da negação hardcoded. | `net/netfilter/nf_nat_masquerade.c:L67-74`, `net/netfilter/nf_nat_core.c:L548-573,L944-960` (v6.12); RFC 4787 |
| `L2-P0-303` | **P0** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L98-99,L110-111` | Lista UDP de "Competitive Gaming" captura 48.533 portas (`17000-65535`, ~74% do espaço UDP incluindo toda a faixa efêmera IANA 49152–65535 e Linux 32768–60999) + IPsec (`500, 4500`), promovendo BitTorrent/uTP aleatório, VPNs e QUIC não-443 ao Voice Tin (`CS4`/`0xa0`) e à fila RT `1:10` do HFSC. | `net/sched/sch_cake.c` (v6.12); `net/sched/sch_hfsc.c` (v6.12) |
| `L2-P0-304` | **P0** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L27-28,L33-36,L40,L150` | Wildcards de interface (`"br-*"`, `"wlan*"`, `"phy*"`, `"ap*"`, `"wg*"`, `"zt*"`, `"tailscale*"`, `"tun*"`, `"tap*"`, `"connectify*"`, `"docker*"`) dentro de sets anônimos quebram no `nftables 1.0.2` (OpenWrt 22.03 / Linux 5.10), abortando a carga atômica de toda a `table inet fw4` (incluída em `ruleset.uc:L107`) ou casando `"br-*"` literalmente (mascarando UDP da LAN `br-lan`). | `changes-nftables-1.0.3.txt:L14,18,24`; `openwrt-22.03/.../nftables/Makefile:L10`; `firewall4/ruleset.uc:L107` |
| `L2-P0-305` | **P0** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L19-116` | Sob `flowtable` SW (`flow_offloading=1`) ou `ark_hybrid_ft` (256 KB), `NF_NETDEV_INGRESS` retorna `NF_STOLEN` antes de `NF_INET_PRE_ROUTING (-155)`: wash WAN (`L27-28`), Dynamic Bulk 128 MB (`L33-36`), anti-sequestro 2 MB (`L45-48`) e restore `ct mark` (`L52-57`) são completamente contornados; em `flow_offloading_hw=1` (PPE/WED), até `tc` é pulado. | `net/core/dev.c:L5526-5541`, `net/netfilter/nft_flow_offload.c:L314-368`, `net/netfilter/nf_flow_table_ip.c:L414-473` (v6.6/v6.12); `Documentation/networking/nf_flowtable.rst:L15-25` |
| `L2-P0-306` | **P0** | `root/etc/init.d/ark-firewall-guard:L40-47` | `user_theme` lido do UCI sem sanitização é interpolado em `[ -d "/www/luci-static/$user_theme" ]` e gravado em `luci.main.mediaurlbase` (path traversal `../../...` + ausência de prefixo `${ARK_ROOT:-}` em `/www/luci-static` e `uci`). | `openwrt/luci` `openwrt-24.10/.../etc/config/luci`; `openwrt.org/docs/guide-user/base-system/uci` |
| `L2-P1-301` | **P1** | `root/usr/lib/ark/qos-resources.sh:L39-46` | `ark_qos_mq_candidate()` usa `grep -qw cake_mq /proc/kallsyms` (nunca casa `cake_mq_qdisc_ops`/`cake_mq_init` porque `_` é caractere de palavra em `-w`) e `grep -qa` em `sch_cake.ko*` (falha em módulos comprimidos `.ko.xz`/`.ko.zst`/`.ko.gz`). | POSIX `grep -w`; `openwrt/main/.../netsupport.mk:L840-847` |
| `L2-P1-302` | **P1** | `root/usr/lib/ark/qos-resources.sh:L25-33` | `ark_qos_module_present()` não consulta `modules.builtin` nem `/proc/modules` nem subdiretórios `/lib/modules/<kver>/kernel/net/sched/`: módulos `act_pedit`, `act_csum`, `act_ctinfo`, `sch_cake` não têm `module_param` no kernel v6.12 e geram falso negativo quando compilados built-in (`=y`). | `net/sched/act_pedit.c`, `act_csum.c`, `act_ctinfo.c`, `sch_cake.c` (v6.12) |
| `L2-P1-303` | **P1** | `root/usr/lib/ark/qos-resources.sh:L93,L109-118` | `ark_qos_shaper_units()` omite `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` no `uci show sqm` e superestima `dl_children` em `ifb4*` multi-TXQ mesmo com `ark_ifb_mq_min_kbps=0` (contrariando AL-ARK-024 e reduzindo `memlimit` por N×). | `openwrt.org/docs/guide-user/base-system/uci`; AL-ARK-024 (`modules/sqm.sh:L886-895`) |
| `L2-P1-304` | **P1** | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L187-210` | Bloco `if [ "$dir_mode" = "ingress" ]` sobrescreve incondicionalmente os parâmetros AQM calibrados em `L141-182` para `mobile_starlink`/`lte`/`5g` e `dhcp_cable`, aplicando targets de fibra (`2.5ms/50ms`) em links Starlink de alto jitter. | `net/sched/sch_fq_codel.c` (v6.6/v6.12) |
| `L2-P1-305` | **P1** | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L72-77` | `ark_hfsc_detect_wan_profile()` avalia flags globais (`starlink_mode`/`starlink_telemetry.global.enabled`) antes do `saved_preset` por WAN (`L78`), corrompendo o perfil de WANs de Fibra/Cabo em cenários Multi-WAN com backup Starlink. | `tohojo/sqm-scripts/src/run-openwrt.sh` (seções por interface `sqm`); `openwrt.org/docs/guide-user/base-system/uci` |
| `L2-P1-306` | **P1** | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L261-273` | Sobrescrita hardcoded de `stab_args` quando casa `*:pppoe*` + `*"mpu 64"*` (ou `*"overhead 34"*`) destrói `linklayer atm`, `STAB_MTU` e `OVERHEAD` explícitos do usuário em ADSL/VDSL PPPoE. | `tohojo/sqm-scripts/src/functions.sh:L385-397` |
| `L2-P1-307` | **P1** | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L344` (+ `L239-256`) | `sqm_stop()` fixa `txqueuelen 1000` sem `saved_*`, violando preservação de estado e multiplicando por 333× o default do kernel (`3`) em interfaces `pppoe-wan` (bufferbloat severo ao parar SQM). | `drivers/net/ppp/ppp_generic.c:L1639` (v6.12); `tohojo/sqm-scripts/src/functions.sh:L500-505` |
| `L2-P1-308` | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L5-17,L33-36` | Dynamic Bulk (`L33-36`) testa `ct mark & 0x80 == 0`, tornando fluxos evictados de Voice/Video (`0x80` em `L45-48`) permanentemente imunes à demote para CS1; sets `@ark_bulk_v4`/`@ark_bulk_v6` omitem `inet_proto`, permitindo colisão TCP/UDP na mesma chave. | `net/netfilter/nft_limit.c:L17-62` (v6.12) |
| `L2-P1-309` | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L62-63` + `ark_hfsc_fqcodel.qos:L291` | Contradição L4S (RFC 9332): `ECT(1)` promovido para `CS4` entra na folha `1:10` do HFSC que possui `noecn` (impedindo marcação CE), e promove fluxos QUIC Apple iOS/macOS (`ECT(1)`) ao Voice Tin (`0xa0`). | RFC 9332 §2; `net/sched/sch_fq_codel.c:L360-365,L403-415` (v6.12) |
| `L2-P1-310` | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L136-139,L142-143` | `ark_dscp_output` marca `FIN` sem limite de tamanho para `CS5` (reordenação intra-fluxo em serviços locais e downgrade de DNS/DoH TCP `cs6` -> `cs5`) e promove todo tráfego 443 do UID compartilhado `65534` (`nobody`) para `CS6` sem limite de tamanho. | RFC 4594 §3.1; `openwrt/packages/.../https-dns-proxy.init:L276` |
| `L2-P1-311` | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L66-77,L87,L89,L93,L95` | Regras sem `iifname`/`ct state established`/`meta length` permitem a atacantes externos na WAN injetar ICMP/DNS/NTP 1500B em `CS6`, `udp sport 3478-3497/5349/8801-8810` em `AF41` e `udp sport 5060-5061/50000-50100` em `CS4`, furando o wash WAN de `L27-28`. | RFC 4594; `root/etc/nftables.d/15-ark-dscp-priority.nft:L27-28` |
| `L2-P1-312` | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L40` + `ark_hfsc_fqcodel.qos:L13-48` | Fast-path WAN (`L40`) cobre apenas TCP — 100% dos downloads QUIC/HTTP3 UDP (< 128 MB) atravessam ~30 regras nftables a 65k+ pps; no HFSC, 13 filtros `u32` lineares são percorridos em todo pacote TCP normal antes de cair em `default 20`. | `net/sched/sch_hfsc.c:L1131-1176`; `openwrt/qosify/qosify-bpf.c` |
| `L2-P1-313` | **P1** | `root/usr/lib/ark/qos-ingress.sh:L19-20` + chamador `modules/sqm.sh:L54-58` | Fallback `skbedit priority "${cake_handle}2"` mapeia tin 1 (Bulk) em `diffserv8`/`precedence` (`normal_order`) e não casa handles dos qdiscs filhos sob `cake_mq` em `ifb4*`. | `net/sched/sch_cake.c:L361-362,L1624-1628,L2404,L2447` (v6.12) |
| `L2-P1-314` | **P1** | `root/etc/init.d/ark-firewall-guard:L4,L6,L38-63` | `USE_PROCD=1` sem `procd_open_instance` registra serviço vazio (`0` instâncias) em `start`/`reload` (`running`/`status` sempre inativo); mutação UCI de tema (`luci`, `equipe_dashboard`) ocorre no guarda de firewall sem `ark_mutation.lock` e grava chaves não-padrão em `/etc/config/luci`. | `openwrt-24.10/package/base-files/files/etc/rc.common:L121-142` |
| `L2-P2-301` | **P2** | `root/usr/lib/ark/qos-ingress.sh:L3-5,L10,L23` + `qos-resources.sh:L164` | `_ARK_QOS_INGRESS_LOADED=1` definido antes do `. qos-resources.sh \|\| return 1`; `modprobe -q` executado mesmo com `ARK_ROOT` preenchido; validação de `$fallback` aceita string sem `:`. | POSIX Shell Command Language (`V3_chap02.html` dot/return); `iproute2/tc/q_cake.c` |
| `L2-P2-302` | **P2** | `root/usr/lib/ark/qos-resources.sh:L53,L57,L67,L76,L140-141,L162,L178-179` | Padrão `gretap*` sombreado por `gre*` (`SC2221/SC2222`); 3 linhas mortas `L57/L67/L76`; falta `nss-dp`/`edma`/`asix`/`lan78xx` na denylist; `ark_qos_install_ctinfo` sem validação de args e sem `SILENT=1` no rollback; `ark_qos_direction_budget_bytes` sem validação de `$units > 0`. | `shellcheck -s sh`; `tohojo/sqm-scripts/src/functions.sh:L145-158` |
| `L2-P2-303` | **P2** | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L8,L10-11,L34,L44-47,L51,L58-64,L131,L137,L244-255,L291,L294,L297-302,L313-315,L324,L336-338,L342-347` | 4 filtros `u32` mortos UDP 443 -> `1:20` (`L44-47`); `u32` assume IPv4 `IHL==5` (`L34,L36-39`); variáveis mortas `total_ram_kb`/`ce_thresh`/`proto`; chamadas `$IP`/`$TC` sem `SILENT=1` geram `sqm_error` em kernels < 6.3 (`gso_ipv4_max_size`); `L294` ignora `IECN=NOECN`; caminho `/usr/lib/ark/modules/sqm.sh` hardcoded; `return 1` no top-level não aborta `start-sqm:L53`; expansões `SC2086`; `wan..wan4` hardcoded e `uci` sem `-c "$ARK_ROOT/etc/config"`; `do_modules`/`verify_qdisc` duplicados em `sqm_prepare_script`. | `tohojo/sqm-scripts/src/start-sqm:L53`, `src/functions.sh:L145-158,L441-450`; `iproute2/tc/f_u32.c:L521-526` |
| `L2-P2-304` | **P2** | `root/etc/init.d/ark-firewall-guard:L6-59` | Variáveis globais sem `local` (`adblock_en`, `adguard_en`, `customized`, `user_theme`, `current_theme`); `. common.sh` sem `\|\| return 1`; `pgrep -f` amplo (sujeito a falsos positivos); `${ARK_ROOT}` sem `:-` em `L32`. | POSIX Shell Command Language (`V3_chap02.html`); `openwrt-24.10/.../etc/rc.common` |
| `L2-P2-305` | **P2** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L23-25,L76,L104-107,L111,L114-115` | Comentário `L23-25` incorreto sobre `sch_cake.c` (verificado em v5.15/v6.6/v6.12 que `wash` executa *antes* de `besteffort`); portas DHCPv6 `546,547` na regra IPv4 `L76`; P2P `L104-107` sem `sport` e sem persistir `ct mark` em conexões entrantes (`L114-115`); typo no comentário `L111` (`AF41/CS4`); `iifname "br-*"` exclui LANs roteadas e Roadwarrior VPN (`wg*`). | `net/sched/sch_cake.c:L1614-1619` (v6.12) / `L1628-1633` (v5.15, v6.6) |

---

## Referências consultadas

Todas as URLs primárias abaixo foram efetivamente abertas e verificadas durante esta auditoria:

1. **Linux Kernel — Netfilter Flowtable & Offload (v6.6 e v6.12):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.12` (e `?h=v6.6`) — `nft_flow_offload_eval()` (`L314-368`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.12` (e `?h=v6.6`) — `nf_flow_offload_forward()` / `nf_flow_offload_ip_hook()` (`L364-473`) e IPv6 (`L686-752`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.12` (e `?h=v6.6`) — `flow_offload_add()` (`L292-306`), `flow_offload_teardown()` (`L343-349`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_flowtable.rst?h=v6.12` (`L15-25`)
2. **Linux Kernel — Netfilter Hooks, Conntrack Accounting & NAT (v6.6 e v6.12):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/uapi/linux/netfilter_ipv4.h?h=v6.12` (`enum nf_ip_hook_priorities`, `L31-46`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/uapi/linux/netfilter/nf_nat.h?h=v6.12` (`NF_NAT_RANGE_PERSISTENT`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_nat_masquerade.c?h=v6.12` (`nf_nat_masquerade_ipv4`, `L64-75`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_nat_core.c?h=v6.12` (`find_best_ips_proto` `L548-573`, `nf_nat_l4proto_unique_tuple` `L581-718`, `get_unique_tuple` `L720-768`, `nf_nat_inet_fn` `L916-961`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_ct.c?h=v6.12` (e `?h=v6.6`) — `NFT_CT_BYTES`, `NFT_CT_AVGPKT` (`L124-150`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_limit.c?h=v6.12` (`L17-62`)
3. **Linux Kernel — Traffic Control, Qdiscs, Actions, Ingress Hook Order & PPP (v5.15, v6.6, v6.12):**
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12` (`qdisc_pkt_len_init` `L3740-3783`, `__netif_receive_skb_core` `sch_handle_ingress` vs `nf_ingress` `L5525-5541`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_api.c?h=v6.12` (`__qdisc_calculate_pkt_len` `L569-595`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/sch_generic.h?h=v6.12` (`qdisc_calculate_pkt_len` `L837-846`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_hfsc.c?h=v6.12` (e `?h=v6.6`) — `hfsc_change_class` (`L920-1080`), `hfsc_classify` (`L1131-1176`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.12` (e `?h=v6.6`) — `fq_codel_policy` e `fq_codel_change` (`L353-450`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.12` (e `?h=v6.6`, `?h=v5.15`) — `normal_order`/`bulk_order` (`L361-362`), `cake_select_tin` (`L1601-1639`), `cake_config_diffserv*` (`L2285-2492`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_ctinfo.c?h=v6.12` (`tcf_ctinfo_dscp_set` `L30-69`, `tcf_ctinfo_act` `L79-145`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_pedit.c?h=v6.12` (`tcf_pedit_act` `L370-465`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_csum.c?h=v6.12` (`tcf_csum_ipv4` `L384-420`)
   - `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/ppp_generic.c?h=v6.12` (`ppp_setup` `dev->tx_queue_len = 3`, `L1639`)
4. **iproute2 (`tc`, v6.12.0):**
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/p_ip.c?h=v6.12.0` (`L51-55`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/p_ip6.c?h=v6.12.0` (`L72-84`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_pedit.c?h=v6.12.0` (`L198-219`, `L376-430`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_csum.c?h=v6.12.0` (`L23`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_ctinfo.c?h=v6.12.0` (`L68-80`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_hfsc.c?h=v6.12.0` (`L138-155`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_fq_codel.c?h=v6.12.0` (`L20-71`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_cake.c?h=v6.12.0` (`L76-105`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/f_u32.c?h=v6.12.0` (`L498-527`)
   - `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils.c?h=v6.12.0` (`get_time` `L1613-1638`)
5. **OpenWrt, `firewall4`, `sqm-scripts`, `qosify`, `mwan3`, `https-dns-proxy`:**
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` (`L8-27,L104-108,L137-143,L297-326,L418-440`)
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` (`L896-913,L1863-1872`)
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/rule.uc`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/start-sqm` (`L53-76`)
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/stop-sqm` (`L48-59`)
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh` (`L124-160,L385-510,L818-838`)
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/simple.qos`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh`
   - `https://openwrt.org/docs/guide-user/base-system/uci`
   - `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/etc/config/luci`
   - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`
   - `https://raw.githubusercontent.com/openwrt/openwrt/main/package/network/config/qosify/Makefile`
   - `https://raw.githubusercontent.com/openwrt/qosify/master/qosify-bpf.c` (`L77-164,L558-666`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/modules/netsupport.mk` (e branch `main`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common` (`L30-32,L121-190`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L3174`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/package/network/utils/nftables/Makefile` (e branches `openwrt-23.05`, `openwrt-24.10`, `main`)
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/sqm-scripts/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3` (`L5`)
   - `https://raw.githubusercontent.com/openwrt/packages/master/net/https-dns-proxy/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/master/net/https-dns-proxy/files/etc/init.d/https-dns-proxy` (`L276`)
6. **nftables & RFCs:**
   - `https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`
   - `https://wiki.nftables.org/wiki-nftables/index.php/Flowtables`
   - `https://www.netfilter.org/projects/nftables/files/changes-nftables-1.0.3.txt` (`L11-25,L59`)
   - `https://www.rfc-editor.org/rfc/rfc4594.txt` (Configuration Guidelines for DiffServ Service Classes — §3.1/3.2 CS6)
   - `https://www.rfc-editor.org/rfc/rfc4787.txt` (NAT Behavioral Requirements for Unicast UDP — REQ-1 Endpoint-Independent Mapping)
   - `https://www.rfc-editor.org/rfc/rfc9332.txt` (Dual-Queue Coupled AQM for L4S)
