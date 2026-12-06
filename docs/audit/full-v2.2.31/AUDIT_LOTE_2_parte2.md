# Auditoria Técnica ARK Router v2.2.31 — Lote 2 (Parte 2: `sqm.sh`)

- **Escopo:** `root/usr/lib/ark/modules/sqm.sh` (2.728 linhas, módulo POSIX/BusyBox `ash` de SQM / CAKE / `cake_mq` / HFSC+FQ-CoDel / BQL / Gaming Ports / Autorate / Flow Offload / Guest TC).
- **Papel de revisão:** Revisor `netdev` / `cake@lists.bufferbloat.net` (foco em `sch_cake.c`, `sch_fq_codel.c`, `sch_hfsc.c`, `sch_tbf.c`, `act_police.c`, `act_mirred.c`, `ifb.c`, BQL/DQL, `cake_mq` backport OpenWrt 25.12/Linux v7.0, `tohojo/sqm-scripts`, `fw4`/`fw3`, preservação de estado `saved_*` e guardrails `AL-ARK-017`/`AL-ARK-021`/`AL-ARK-024`).
- **Versão confirmada no repositório:** `2.2.31` sem divergências (`VERSION` = `2.2.31`, `Makefile:L4` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"`).
- **Cobertura:** `Funções encontradas: 50 | Funções auditadas: 50/50`
- **Comandos de contagem executados:**
  ```sh
  wc -l root/usr/lib/ark/modules/sqm.sh
  # 2728 root/usr/lib/ark/modules/sqm.sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/sqm.sh | wc -l
  # 50
  ```
- **Nota metodológica sobre `cake_mq`:** Verificado diretamente em `git.kernel.org` que `net/sched/sch_cake.c` nas tags `v6.6` e `v6.12` **não contém** `cake_mq` (0 ocorrências em ambas). O `cake_mq` foi aceito upstream no **Linux v7.0** (série `20260109-mq-cake-sub-qdisc-v8`, Toke Høiland-Jørgensen & Jonas Köppeler) e backportado oficialmente no **OpenWrt `openwrt-25.12`** em `target/linux/generic/backport-6.12/700-01..701-02-v7.0-*.patch` junto ao patch `package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch` (ausente em `openwrt-24.10` / `backport-6.6`). O suporte userspace em `sqm-scripts` (`USE_MQ`, `select_cake()`, `create_ifb()`) chegou no `tohojo/sqm-scripts` v1.8.0 (`openwrt/packages` `net/sqm-scripts`).
- **Resumo dos guardrails verificados em `sqm.sh`:**
  - **AL-ARK-017 (`sqm.ark_offload_snapshot` com `enabled='0'` e `saved_ecm_*='__unset__'`):** **RESPEITADO** em `ark_sqm_save_offload_state()` (`L1378, L1386, L1410, L1418, L1421`) e `ark_sqm_sync_memory_limits()` (`L1871-1874`). Confirmado contra `tohojo/sqm-scripts/src/run-openwrt.sh:L47,L137`, onde `config_foreach start_sqm_section` percorre *todas* as seções sem filtrar tipo `queue`.
  - **AL-ARK-024 (`cake_mq` desativado em `ifb*` e egress filtrado por `ark_qos_egress_mq_eligible()`):** **RESPEITADO** em `ark_sqm_ifb_cake_mq_min_kbps()` (padrão `0`), `ensure_sqm_section()` (`use_mq=0`, `L1056`) e `ark_promote_cake_mq()` (`L249, L260-265, L272-273, L335-344`).
  - **AL-ARK-021 (`user_disabled=0` antes de subir daemon):** **RESPEITADO** em `sqm_apply_upload_only()`, `sqm-toggle`, `sqm-save-v2` e `sqm-save` via `ark_sqm_sync_feature_state`; **violado** na direção inversa em `irqbalance-toggle 0` (`L2154`, que não grava `user_disabled=1`).
  - **Preservação de estado (`saved_*`):** **RESPEITADO** em `ark_sqm_save_offload_state()`; **VIOLADO** em `ark_sync_sqm_gaming_dns()`, `ark_sync_gaming_ports_and_bql()`, `sync_sqm_flow_offload()` (perda de snapshot com `equipe_devices`), `ark_sync_lan_selective_offload()`, `ark_sqm_purge_dev_runtime()` e `handle_sqm sqm-waveform-aplus 0`.

---

## Auditoria Função por Função — `root/usr/lib/ark/modules/sqm.sh`

### `ark_has_cake_mq()` (`root/usr/lib/ark/modules/sqm.sh:L15-L18`) — Nota: A
- **O que faz e papel arquitetural:** Probe booleano que indica se o kernel possui suporte candidato a `cake_mq`, delegando a `ark_qos_mq_candidate()` em `qos-resources.sh`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_LIB_DIR` (inicializado em `L8`) e `ARK_ROOT` (via `qos-resources.sh`). Requer `qos-resources.sh` acessível. Sem lock. Saída vazia; exit code `0` se candidato presente, `1` caso contrário.
- **Chamadores reais e ordem:** `sqm.sh:L229` (`ark_promote_cake_mq`), `sqm.sh:L737` (`get_system_hardware_sqm_audit`), `sqm.sh:L936` (`ark_sqm_ingress_diffserv_cutoff_kbps`). Todos sem argumentos.
- **Auditoria de engenharia:** POSIX `ash` limpo. O `. "${ARK_LIB_DIR}/qos-resources.sh"` em `L16` é redundante porque `L13` já faz o source (mitigado pelo include guard `_ARK_QOS_RESOURCES_LOADED`). Sem risco de injeção ou mutação de estado.
- **Confronto com upstream:** `cake_mq` exige tanto o backport do kernel (`openwrt-25.12` `target/linux/generic/backport-6.12/700-03-v7.0-net-sched-sch_cake-Add-cake_mq-qdisc-for-using-cake-.patch`) quanto o suporte userspace no `tc` (`package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch`). `ark_qos_mq_candidate()` (`qos-resources.sh:L35-48`) verifica apenas símbolos/módulo no kernel (`sch_cake_mq`, `/proc/kallsyms`, `sch_cake.ko*`, `modinfo sch_cake`), sem confirmar se `tc` reconhece `cake_mq` (ex.: `tc-tiny` ou `iproute2` sem patch). Em sistemas com `sch_cake.ko.zst`/`.xz`, `grep -qa "cake_mq"` também falha silenciosamente (mitigado por `/proc/kallsyms` e `modinfo`).
- **Sugestão (Nota < S):** Validar também o suporte de `tc` em runtime (fora de `ARK_ROOT`) para evitar falso positivo em `cake_mq_capable` na UI.
  - **Antes (`sqm.sh:L15-L18`):**
    ```sh
    ark_has_cake_mq() {
    	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
    	ark_qos_mq_candidate
    }
    ```
  - **Depois:**
    ```sh
    ark_has_cake_mq() {
    	ark_qos_mq_candidate || return 1
    	if [ -z "${ARK_ROOT:-}" ] && command -v tc >/dev/null 2>&1; then
    		tc qdisc add dev lo root cake_mq help 2>&1 | grep -qiE 'bandwidth|cake' || return 1
    	fi
    	return 0
    }
    ```
  - **Impacto:** Elimina falso positivo de `cake_mq_capable=true` quando o kernel tem backport mas `iproute2`/`tc` não suporta `cake_mq`; custo desprezível (cold path).

### `ark_has_auto_dscp()` (`root/usr/lib/ark/modules/sqm.sh:L20-L28`) — Nota: B
- **O que faz e papel arquitetural:** Informa à auditoria da UI se a classificação automática DSCP (`15-ark-dscp-priority.nft` ou fallback `fw3`) está presente.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_LIB_DIR`; usa `is_fw3()` (`common.sh:L227`). Sem lock. Saída vazia; exit code `0`/`1`.
- **Chamadores reais e ordem:** `sqm.sh:L743` (`get_system_hardware_sqm_audit`, que mapeia o retorno diretamente para o campo JSON `"auto_dscp_active"`).
- **Auditoria de engenharia:** POSIX limpo, mas com **dois defeitos lógicos**: (1) vazamento de sandbox (`L21-23`) — quando `ARK_ROOT` está definido e o arquivo não existe no sandbox, cai para `/etc/nftables.d/15-ark-dscp-priority.nft` do host e para `${ARK_LIB_DIR}/../../../etc/nftables.d/...` (a própria árvore do repositório); (2) confunde *presença de arquivo em disco* (ou mero fato de ser `fw3`, `L26`) com *estado ativo em runtime* (`auto_dscp_active`), reportando ativo mesmo se o `nft` não carregou o include ou se `fw3` não tiver regras `mangle`.
- **Confronto com upstream:** No OpenWrt `fw4` (`22.03`–`25.12`), arquivos em `/etc/nftables.d/*.nft` são incluídos dentro de `table inet fw4` no reload do `fw4`; em `fw3` (`19.07`–`21.02`), `/etc/nftables.d/` não é carregado. Validar runtime exige `nft list chain inet fw4 ark_dscp_prerouting` (`fw4`) ou `iptables -t mangle -S` (`fw3`).
- **Sugestão (Nota < S):** Respeitar `ARK_ROOT` sem fallback ao host e verificar estado real da chain em runtime (`fw4`/`fw3`) quando fora do sandbox (`L2-P1-212`).
  - **Antes (`sqm.sh:L20-L28`):**
    ```sh
    ark_has_auto_dscp() {
    	if [ -f "${ARK_ROOT:-}/etc/nftables.d/15-ark-dscp-priority.nft" ] || \
    	   [ -f "/etc/nftables.d/15-ark-dscp-priority.nft" ] || \
    	   [ -f "${ARK_LIB_DIR:-/usr/lib/ark}/../../../etc/nftables.d/15-ark-dscp-priority.nft" ]; then
    		return 0
    	fi
    	command -v is_fw3 >/dev/null 2>&1 && is_fw3 && return 0
    	return 1
    }
    ```
  - **Depois:**
    ```sh
    ark_has_auto_dscp() {
    	if [ -n "${ARK_ROOT:-}" ]; then
    		[ -f "${ARK_ROOT}/etc/nftables.d/15-ark-dscp-priority.nft" ] && return 0
    		command -v is_fw3 >/dev/null 2>&1 && is_fw3 && return 0
    		return 1
    	fi
    	if command -v is_fw4 >/dev/null 2>&1 && is_fw4; then
    		nft list chain inet fw4 ark_dscp_prerouting >/dev/null 2>&1 && return 0
    		return 1
    	fi
    	command -v is_fw3 >/dev/null 2>&1 && is_fw3 && \
    		iptables -t mangle -S ARK_GAMING_PORTS >/dev/null 2>&1 && return 0
    	return 1
    }
    ```
  - **Impacto:** Elimina falso positivo na UI/telemetria (`auto_dscp_active`) e fecha vazamento de sandbox nos testes.

### `ark_has_ctinfo()` (`root/usr/lib/ark/modules/sqm.sh:L30-L34`) — Nota: A
- **O que faz e papel arquitetural:** Detecta se o kernel disponibiliza a ação `tc` `act_ctinfo` (usada para restaurar DSCP de conntrack antes do redirecionamento IFB).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_LIB_DIR`, `ARK_ROOT`. Requer `qos-resources.sh`. Saída vazia; exit code `0`/`1`.
- **Chamadores reais e ordem:** `sqm.sh:L745` (`get_system_hardware_sqm_audit`).
- **Auditoria de engenharia:** POSIX limpo; include redundante de `qos-resources.sh` (`L31`, já feito em `L13`).
- **Confronto com upstream:** Em Linux `v6.12` (`net/sched/act_ctinfo.c:L366-401`), `act_ctinfo` não declara nenhum `module_param`. Se compilado built-in (`CONFIG_NET_ACT_CTINFO=y`), `/sys/module/act_ctinfo` pode não existir e `/lib/modules/$(uname -r)/act_ctinfo.ko*` tampouco existirá, gerando falso negativo em kernels monolíticos (no OpenWrt padrão é `m`, pacote `kmod-sched-ctinfo`, então funciona na maioria dos targets). Também não verifica se `tc` foi compilado com `m_ctinfo.c`.
- **Sugestão (Nota < S):** Tratar built-in via `/proc/kallsyms` (`tcf_ctinfo_act`) ou `tc action add ctinfo help` fora do sandbox.
  - **Antes (`sqm.sh:L30-L34`):**
    ```sh
    ark_has_ctinfo() {
    	. "${ARK_LIB_DIR}/qos-resources.sh" || return 1
    	[ ! -f "${ARK_ROOT:-}/sys/kernel/debug/ctinfo_capable" ] || return 0
    	ark_qos_module_present act_ctinfo
    }
    ```
  - **Depois:**
    ```sh
    ark_has_ctinfo() {
    	[ ! -f "${ARK_ROOT:-}/sys/kernel/debug/ctinfo_capable" ] || return 0
    	ark_qos_module_present act_ctinfo && return 0
    	grep -qw 'tcf_ctinfo_act' "${ARK_ROOT:-}/proc/kallsyms" 2>/dev/null
    }
    ```
  - **Impacto:** Cobre kernels customizados com `act_ctinfo` built-in sem alterar comportamento em OpenWrt modular.

### `ark_has_l4s_dscp()` (`root/usr/lib/ark/modules/sqm.sh:L36-L44`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se o arquivo `15-ark-dscp-priority.nft` contém regra de classificação `ecn == ect1`, expondo `"l4s_active"` na auditoria SQM.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_LIB_DIR`. Sem lock. Exit code `0`/`1`.
- **Chamadores reais e ordem:** `sqm.sh:L747` (`get_system_hardware_sqm_audit`).
- **Auditoria de engenharia:** Dois bugs claros: (1) **não verifica `is_fw4`** — em roteadores `fw3` (OpenWrt 19.07–21.02 / QSDK) onde o `.ipk` instala `/etc/nftables.d/15-ark-dscp-priority.nft`, `ark_has_l4s_dscp()` retorna `0` (`l4s_active: true`) mesmo sem `nftables`/`fw4` ativo (`L2-P1-212`); (2) **vazamento de sandbox** (`L38-39` caem para `/etc/nftables.d/...` e `${ARK_LIB_DIR}/../../../etc/...` quando `ARK_ROOT` está definido); (3) `grep -q` simples em texto de arquivo não distingue regra comentada de ativa.
- **Confronto com upstream:** Na RFC 9332 (L4S / DualQ Coupled AQM) e `net/sched/sch_cake.c` (`v6.6`/`v6.12`), `sch_cake` implementa **COBALT** (CoDel clássico `target 5ms`/`interval 100ms` + BLUE), **não** DualPI2/L4S com rampa sub-ms para `ECT(1)`. A regra em `15-ark-dscp-priority.nft:L62-63` apenas promove pacotes UDP `ECT(1)` `<= 512B` para `CS4` (Voice Tin do `diffserv4`), o que melhora prioridade de fila no CAKE mas não fornece sinalização L4S verdadeira (em `sch_fq_codel`, `ce_threshold` + `ce_threshold_selector 0x01/0x03` aproxima melhor, conforme `ark_hfsc_fqcodel.qos:L298`, hoje desativado com `ce_thresh=""`).
- **Sugestão (Nota < S):** Exigir `is_fw4` (e presença em runtime na chain `ark_dscp_prerouting`), além de isolar `ARK_ROOT`.
  - **Antes (`sqm.sh:L36-L44`):**
    ```sh
    ark_has_l4s_dscp() {
    	local nft_path="${ARK_ROOT:-}/etc/nftables.d/15-ark-dscp-priority.nft"
    	[ -f "$nft_path" ] || nft_path="/etc/nftables.d/15-ark-dscp-priority.nft"
    	[ -f "$nft_path" ] || nft_path="${ARK_LIB_DIR:-/usr/lib/ark}/../../../etc/nftables.d/15-ark-dscp-priority.nft"
    	if [ -f "$nft_path" ] && grep -q "ecn == ect1" "$nft_path" 2>/dev/null; then
    		return 0
    	fi
    	return 1
    }
    ```
  - **Depois:**
    ```sh
    ark_has_l4s_dscp() {
    	command -v is_fw4 >/dev/null 2>&1 && is_fw4 || return 1
    	if [ -n "${ARK_ROOT:-}" ]; then
    		local nft_path="${ARK_ROOT}/etc/nftables.d/15-ark-dscp-priority.nft"
    		[ -f "$nft_path" ] && grep -Eq '^[[:space:]]*[^#].*ecn == ect1' "$nft_path" 2>/dev/null
    		return $?
    	fi
    	nft list chain inet fw4 ark_dscp_prerouting 2>/dev/null | grep -q 'ecn == ect1'
    }
    ```
  - **Impacto:** Impede falso positivo de L4S em roteadores `fw3` e garante verificação real do ruleset carregado.

### `ark_apply_ingress_voice_tin_filters()` (`root/usr/lib/ark/modules/sqm.sh:L46-L66`) — Nota: C
- **O que faz e papel arquitetural:** Aplica a fronteira de confiança DSCP de entrada (`ark_qos_ingress_policy` em `qos-ingress.sh`: `pedit`+`csum` para limpar DSCP do ISP e `act_ctinfo` para restaurar DSCP via conntrack, ou fallback `skbedit priority` para Best Effort) na interface WAN antes do `mirred` para `ifb4$iface`, e tenta autocurar o filtro `mirred` prio 10.
- **Contrato / forma correta de chamar:** `$1` = nome da interface WAN (`iface`, ex.: `eth1`, `pppoe-wan`). Lê `ARK_ROOT`, `ARK_LIB_DIR`. Requer `qos-ingress.sh` e `tc`. No-op em sandbox (`[ -n "${ARK_ROOT:-}" ] && return 0`). Exit code `0` ou `1`.
- **Chamadores reais e ordem:**
  - `sqm.sh:L228` (`ark_promote_cake_mq` — chama com `|| return 1`, abortando toda a função!), `L324`, `L343` (`|| true`).
  - `root/etc/init.d/ark-hardware-tune:L413`.
  - `root/etc/hotplug.d/iface/98-ark-hardware-tune:L66`.
- **Auditoria de engenharia:**
  1. Variável local não utilizada `p` em `L53` (`SC2034`).
  2. **Autocura `mirred` inalcançável quando `ingress ffff:` foi perdido (`L58-65`):** Se um flap de interface ou script externo remover a qdisc `ingress` (`handle ffff:`) da WAN, `L58` chama `ark_qos_ingress_policy "$iface" "${cake_handle}2" tc || return 1`, que falha ao executar `tc filter add dev "$iface" parent ffff: pref 1 ...` (`qos-ingress.sh:L19-20`) e retorna `1` **antes** de chegar ao bloco de autocura `L60-65` (que tampouco recria `qdisc ingress handle ffff:`).
  3. **Regex insegura em `L60`:** `grep -q "mirred.*$ifb_dev"` usa `$ifb_dev` como regex não escapada (`.` em VLANs `eth0.10` vira wildcard) e sem âncora de fim (`ifb4eth0` casa `ifb4eth0.10`).
- **Confronto com upstream (`L2-P0-209`):**
  - Em `cake` mono-fila: `tc qdisc show dev ifb4wan` imprime `qdisc cake 8001: root ...`; `${cake_handle}2` (`8001:2`) cai em `net/sched/sch_cake.c?h=v6.12:L1624-1627` (`TC_H_MAJ(skb->priority) == sch->handle && TC_H_MIN(skb->priority) == 2`), mapeando para `bulk_order[1] = 0` (**Best Effort** em `diffserv4`, `sch_cake.c:L362,L2447`). Correto para `cake` simples!
  - **Bug comprovado com `cake_mq`:** No backport OpenWrt 25.12 / Linux v7.0 (`700-01-v7.0-net-sched-Export-mq-functions-for-reuse.patch` + `net/sched/sch_generic.c?h=v6.12:L1002-1027`), `mq_init_common()` cria cada sub-qdisc `cake` via `qdisc_create_dflt(dev_queue, &cake_qdisc_ops, TC_H_MAKE(MAJ(sch->handle), ntx+1), extack)`. `qdisc_create_dflt()` define apenas `sch->parent`, deixando **`sch->handle == 0`**! Em `L54`, `awk '/qdisc cake/'` captura a raiz `qdisc cake_mq 8001:` -> `cake_handle="8001:"`, instalando `skbedit priority 8001:2` (`0x80010002`). Na sub-instância `cake`, `TC_H_MAJ(0x80010002) == 0x80010000 != 0`, logo o fallback de segurança `skbedit` **nunca casa** quando `act_pedit`/`act_csum` não estão presentes em `cake_mq`!
  - `m_mirred.c:L297-303` imprime `(Egress Redirect to device %s) stolen`, confirmando o formato esperado em `L60`.
- **Sugestão (Nota < S):** Garantir `qdisc ingress` antes de `ark_qos_ingress_policy`, corrigir regex fixa de `$ifb_dev`, remover `p` e usar `0:2` (ou forçar `besteffort` no `cake_mq`) quando a raiz for `cake_mq` (`L2-P0-209`).
  - **Antes (`sqm.sh:L53-L65`):**
    ```sh
    	local cake_handle p
    	cake_handle="$(tc qdisc show dev "$ifb_dev" 2>/dev/null | awk '/qdisc cake/ {print $3; exit}')"
    	[ -n "$cake_handle" ] || return 0

    	. "${ARK_LIB_DIR}/qos-ingress.sh" || return 1
    	ark_qos_ingress_policy "$iface" "${cake_handle}2" tc || return 1
    	if ! tc filter show dev "$iface" parent ffff: 2>/dev/null | grep -q "mirred.*$ifb_dev"; then
    		tc filter del dev "$iface" parent ffff: pref 10 2>/dev/null || true
    		tc filter del dev "$iface" parent ffff: pref 11 2>/dev/null || true
    		tc filter add dev "$iface" parent ffff: protocol all prio 10 u32 \
    			match u32 0 0 flowid 1:1 action mirred egress redirect dev "$ifb_dev" 2>/dev/null || true
    	fi
    ```
  - **Depois:**
    ```sh
    	local cake_line cake_kind cake_handle
    	cake_line="$(tc qdisc show dev "$ifb_dev" 2>/dev/null | awk '/^qdisc cake(_mq)? / {print $2, $3; exit}')"
    	[ -n "$cake_line" ] || return 0
    	cake_kind="${cake_line%% *}"
    	cake_handle="${cake_line#* }"
    	[ "$cake_kind" = "cake_mq" ] && cake_handle="0:"

    	tc qdisc show dev "$iface" 2>/dev/null | grep -q '^qdisc ingress ' || \
    		tc qdisc add dev "$iface" handle ffff: ingress 2>/dev/null || return 1
    	. "${ARK_LIB_DIR}/qos-ingress.sh" || return 1
    	ark_qos_ingress_policy "$iface" "${cake_handle}2" tc || return 1
    	if ! tc filter show dev "$iface" parent ffff: 2>/dev/null | grep -Fq "to device ${ifb_dev})"; then
    		tc filter del dev "$iface" parent ffff: pref 10 2>/dev/null || true
    		tc filter del dev "$iface" parent ffff: pref 11 2>/dev/null || true
    		tc filter add dev "$iface" parent ffff: protocol all prio 10 u32 \
    			match u32 0 0 flowid 1:1 action mirred egress redirect dev "$ifb_dev" 2>/dev/null || return 1
    	fi
    ```
  - **Impacto:** Restaura efetivamente a fronteira de confiança DSCP em `cake_mq` e torna a autocura de `ingress`/`mirred` funcional após flaps de interface.

### `ark_sync_sqm_gaming_dns()` (`root/usr/lib/ark/modules/sqm.sh:L68-L118`) — Nota: D
- **O que faz e papel arquitetural:** Desativa `https-dns-proxy` (Dual-DoH) e reconfigura `dnsmasq` para servidores Anycast diretos (`1.1.1.1` + `8.8.8.8`/`2001:4860:4860::8888`) quando SQM está ativo e não há AdBlock Cloud ou AdGuard Home.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`; consulta/muta UCI `equipe_perf`, `equipe_dashboard` e `dhcp`; pode reiniciar `https-dns-proxy` e `dnsmasq`. Exit code implícito do último comando (`0`).
- **Chamadores reais e ordem:** Chamada **incondicionalmente** em `sqm.sh:L197` (`ark_promote_cake_mq`) sempre que existir qualquer seção `sqm.*.enabled='1'`, mesmo com `gaming_ports=0`!
- **Auditoria de engenharia (`L2-P0-207`):**
  1. **Violação grave de Preservação de Estado (`10-spec-driven-governance.md §1`):** Em `L88-109`, desabilita `https-dns-proxy`, zera `equipe_perf.settings.dns_doh_enabled='0'`, **apaga todos os `dhcp.@dnsmasq[0].server`** (sem salvar nenhum `saved_*`!), sobrescreve com `1.1.1.1` e `8.8.8.8`/`2001:4860:4860::8888`, impõe `noresolv='1'` e `allservers='1'`, e **nunca restaura** quando SQM é desativado. Pior: dispara mesmo quando o usuário desligou `gaming_ports=0` ou configurou DoH propositalmente com SQM.
  2. **Contradição técnica direta em `L99` vs `L108`:** O comentário em `L99` afirma `"sem rajada duplicada"`, mas `L108` ativa `dhcp.@dnsmasq[0].allservers='1'`, que no OpenWrt `dnsmasq.init:L1015` passa `--all-servers` ao `dnsmasq` — enviando **todas** as consultas DNS em duplicidade simultânea para ambos os provedores!
  3. **`pgrep -f` não portável e sujeito a falso positivo (`L74-75`):** BusyBox no OpenWrt nem sempre compila `pgrep` (o padrão é `pidof`, usado em `fw4-upnp-resync.sh:L9`), e `-f` casa qualquer linha de comando contendo o texto.
  4. **Quoting de `ARK_ROOT` (`L70-73, L86-109`):** `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` sem proteção quebra quando `ARK_ROOT` contém espaços (ex.: testes dentro de `"/Users/user/Desktop/FEITOS COM IA/..."`).
- **Confronto com upstream:** `openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init:L1015` (`append_bool "$cfg" allservers "--all-servers"`). A manpage do `dnsmasq(8)` documenta que `--all-servers` força envio de toda consulta a *todos* os servidores disponíveis simultaneamente.
- **Sugestão (Nota < S):** Só atuar quando opt-in explícito de `gaming_ports` + preferência de DNS gaming estiver ativa; capturar snapshot `saved_dns_*` antes de alterar e restaurar ao desativar SQM; remover `allservers='1'` (ou corrigir semântica) e trocar `pgrep -f` por `pidof` (`L2-P0-207`).
  - **Antes (`sqm.sh:L74-L75, L99-L109`):**
    ```sh
    	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/adguardhome ] && pgrep -f AdGuardHome >/dev/null 2>&1 && agh_running=1
    	[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/https-dns-proxy ] && pgrep -f https-dns-proxy >/dev/null 2>&1 && doh_running=1
    ...
    		# Restaura Anycast de ultra-baixa latencia direto no dnsmasq (2 provedores distintos sem rajada duplicada)
    		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete dhcp.@dnsmasq[0].server 2>/dev/null || true
    		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} add_list dhcp.@dnsmasq[0].server='1.1.1.1'
    		...
    		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set dhcp.@dnsmasq[0].noresolv='1'
    		uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set dhcp.@dnsmasq[0].allservers='1'
    ```
  - **Depois:**
    ```sh
    	ark_is_gaming_ports_enabled || return 0
    	[ -z "${ARK_ROOT:-}" ] && pidof AdGuardHome >/dev/null 2>&1 && agh_running=1
    	[ -z "${ARK_ROOT:-}" ] && pidof https-dns-proxy >/dev/null 2>&1 && doh_running=1
    	# Antes de alterar DoH/dnsmasq, salvar estado em equipe_perf.sqm_dns_snapshot (saved_doh, saved_servers, saved_noresolv, saved_allservers)
    	# e remover allservers='1' (manter allservers='0' para evitar rajada duplicada).
    ```
  - **Impacto:** Preserva integralmente a configuração DNS/DoH do usuário, elimina tráfego DNS duplicado (`--all-servers`) e respeita o toggle `gaming_ports`.

### `ark_sqm_apply_link_caps()` (`root/usr/lib/ark/modules/sqm.sh:L120-L145`) — Nota: A
- **O que faz e papel arquitetural:** Aplica tetos de `txqueuelen`, `gso_max_size`, `gso_ipv4_max_size`, `gro_max_size` e `gro_ipv4_max_size` em uma interface, delegando para `ark_hw_apply_gso_gro_caps()` (`hw-tune.sh:L350`) com fallback local `ip link set`.
- **Contrato / forma correta de chamar:** `$1=dev`, `$2=gro_sz` (opcional, zerado automaticamente para `pppoe*`), `$3=gso_sz` (default `8192`), `$4=txq` (default `1000`). Lê `ARK_LIB_DIR`. Sempre retorna `0`.
- **Chamadores reais e ordem:** `sqm.sh:L212, L215, L218, L305` (`ark_promote_cake_mq`), `L1518` (`ark_sqm_purge_dev_runtime`), `L1534, L1545` (`ark_sync_lan_selective_offload`). Todos passam argumentos na ordem correta (`dev`, `gro`, `gso`, `txq`).
- **Auditoria de engenharia:** POSIX limpo; separar `ip link set` em chamadas independentes evita que kernels < 6.2 (sem `*_ipv4_max_size`) abortem `gso_max_size`/`txqueuelen` (correto!). Único defeito menor: o fallback `L133-143` não verifica `[ -z "${ARK_ROOT:-}" ]` (diferente de `ark_hw_apply_gso_gro_caps`), podendo chamar `ip link set` real no host se `hw-tune.sh` não estiver presente em teste sandbox.
- **Confronto com upstream:** Todos os 4 atributos netlink existem em Linux `v6.6` e `v6.12` (`net/core/rtnetlink.c?h=v6.6:L1081-1084` e `?h=v6.12:L1116-1119, L3447-3456`: `IFLA_GSO_MAX_SIZE`, `IFLA_GRO_MAX_SIZE`, `IFLA_GSO_IPV4_MAX_SIZE`, `IFLA_GRO_IPV4_MAX_SIZE`). Limpar `gro_sz` em `pppoe*` (`L124`) é correto pois PPP virtual não faz GRO de hardware.
- **Sugestão (Nota < S):** Guardar fallback com `[ -z "${ARK_ROOT:-}" ] || return 0`.
  - **Antes (`sqm.sh:L133-L135`):**
    ```sh
    	if [ -n "$txq" ]; then
    		ip link set dev "$dev" txqueuelen "$txq" 2>/dev/null || true
    	fi
    ```
  - **Depois:**
    ```sh
    	[ -z "${ARK_ROOT:-}" ] || return 0
    	if [ -n "$txq" ]; then
    		ip link set dev "$dev" txqueuelen "$txq" 2>/dev/null || true
    	fi
    ```
  - **Impacto:** Garante isolamento de sandbox quando `hw-tune.sh` não está disponível.

### `ark_promote_cake_mq()` (`root/usr/lib/ark/modules/sqm.sh:L147-L348`) — Nota: C
- **O que faz e papel arquitetural:** Orquestrador pós-SQM que sincroniza RPS, `rx-gro-list`, `packet_steering`, DNS gaming, caps GRO/GSO/txq, `no-split-gso` em QSDK ECM, filtros ingress Voice Tin, promoção/autocura de `cake_mq` (egress em NICs elegíveis e ingress IFB apenas via opt-in `ark_ifb_mq_min_kbps > 0`) e BQL/Gaming Ports.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_LIB_DIR`, UCI `sqm`. Grava `${ARK_ROOT:-}/tmp/ark_sqm_cake_mq.state`. Requer `hw-tune.sh`, `qos-resources.sh`, `qos-ingress.sh`. Retorna `0` (ou `1` se `L228` falhar).
- **Chamadores reais e ordem:** `sqm.sh:L816, L1566, L1965, L2014, L2128, L2227, L2621, L2702`; `network.sh:L1179, L2378`; `ezsetup.sh:L952, L1776, L2363`; `devices.sh:L1759, L1842`; `doctor.sh:L275, L414`; `98-ark-hardware-tune:L67`. Todos sem argumentos.
- **Auditoria de engenharia (`L2-P1-211`, `L2-P2-209`):**
  1. **Respeita AL-ARK-024:** Egress filtra por `ark_qos_egress_mq_eligible "$iface" "$sec"` (`L249`) e autocura `cake_mq` residual (`L260-265`); ingress respeita `ark_sqm_ifb_cake_mq_min_kbps` (padrão `0`, `L272-273`) e autocura IFB multi-fila (`L335-344`). Excelente!
  2. **Aborto prematuro multi-WAN (`L228`):** `ark_apply_ingress_voice_tin_filters "$iface" || return 1` interrompe o loop inteiro (pula `wan2` e pula `ark_sync_gaming_ports_and_bql` em `L346`) ao primeiro erro em `wan1`, contrastando com `|| true` em `L324`/`L343`.
  3. **`/etc/init.d/sqm restart` dentro do loop `for sec` (`L264, L329, L332, L342`):** Em multi-WAN, reiniciar o serviço `sqm` ao falhar em `wan2` derruba o `cake_mq` já promovido em `wan1`, mantendo `wan1` listado falsamente em `$state_file` (`L256`)!
  4. **Escrita não-atômica em `$state_file` (`L151, L251, L256, L276, L326`):** `rm -f` seguido de `>>` cria janela de corrida onde `get_system_hardware_sqm_audit()` (`L739`) lê arquivo ausente/incompleto.
  5. **Inconsistência `lla_opts`/`mpu`/`EGRESS_CAKE_OPTS` (`L240-246, L255, L263, L323`):** (a) Para `linklayer=atm`, `sqm-save-v2` (`L2487-2488`) deleta `tcMPU`/`mpu`, mas `L244` aplica fallback `mpu 64` (no upstream `sqm-scripts` `defaults.sh:L12`, default é `STAB_MPU=0`); (b) `$lla_opts $eq_opts` / `$iq_opts` sofrem word-splitting e globbing sem aspas (combinado com `L2-P0-206`); (c) não prepende `INGRESS_CAKE_OPTS`/`EGRESS_CAKE_OPTS` (`diffserv3 nat`), divergindo de `layer_cake.qos:L26,L44` caso `eqdisc_opts`/`iqdisc_opts` estejam vazios.
  6. **Efeitos colaterais mesmo com SQM desligado (`L178-184`):** `ethtool -K "$ndev" rx-gro-list off` roda em *todas* as interfaces (incluindo LAN/Wi-Fi) antes do early-return de SQM desligado (`L192`) e sem salvar/restaurar estado.
  7. **Higiene:** Locais não usados (`pppoe_phys`, `rps_mask` em `L149`; `promoted` em `L199`), `for _c in $(awk ...)` (`L284`, `SC2013`), e `uci -q` sem `-c "$ARK_ROOT/etc/config"` apesar de suportar `ARK_ROOT` em `L148/250/274`.
- **Confronto com upstream:**
  - `iproute2/tc/q_cake.c:L274-319`: `ethernet` soma `overhead += 38; mpu = 84`, que são sobrescritos por `overhead $overhead mpu $mpu` em `L245` (funciona por ordem de parse, mas difere de `sqm-scripts/src/functions.sh:L403-423` `get_cake_lla_string()`, que só emite `atm` para ATM e nunca emite `ethernet`).
  - `net/ethtool/common.c?h=v6.12:L68`: `rx-gro-list` (`NETIF_F_GRO_FRAGLIST_BIT`) existe e é válido; desabilitá-lo na WAN/IFB evita `skb_segment_list` em encaminhamento/CAKE.
  - `openwrt-25.12` `backport-6.12/700-03..701-02`: `cake_mq` suporta `tc qdisc replace dev ... root cake_mq bandwidth ...` em dispositivos com `num_tx_queues > 1` e `ip link add ... numtxqueues N numrxqueues N type ifb` (`drivers/net/ifb.c?h=v6.12:L302,L341`).
  - `L225-226`: `tc qdisc change dev ... root cake no-split-gso` preserva os demais parâmetros (`net/sched/sch_cake.c?h=v6.12:L2666-2671`).
- **Sugestão (Nota < S):** Escrever `$state_file` atomicamente via `mktemp`+`mv`, usar `continue` (não `return 1`) em erro de uma WAN, respeitar `mpu=0` quando `linklayer=atm` sem `tcMPU`, mover `rx-gro-list off` para interfaces WAN/IFB quando SQM ativo e evitar `sqm restart` global no meio do loop (`L2-P1-211`).
  - **Antes (`sqm.sh:L228, L243-L246`):**
    ```sh
    		ark_apply_ingress_voice_tin_filters "$iface" || return 1
    		...
    			overhead="$(uci -q get "sqm.$sec.overhead" || echo 18)"
    			mpu="$(uci -q get "sqm.$sec.tcMPU" || uci -q get "sqm.$sec.mpu" || echo 64)"
    			lla_opts="$linklayer overhead $overhead mpu $mpu"
    ```
  - **Depois:**
    ```sh
    		ark_apply_ingress_voice_tin_filters "$iface" || logger -t ark-sqm "Falha nos filtros ingress em $iface"
    		...
    			overhead="$(uci -q get "sqm.$sec.overhead" || echo 18)"
    			mpu="$(uci -q get "sqm.$sec.tcMPU" || uci -q get "sqm.$sec.mpu" || printf '0')"
    			case "$linklayer" in
    				atm) lla_opts="atm overhead $overhead mpu $mpu" ;;
    				ptm) lla_opts="ptm overhead $overhead mpu $mpu" ;;
    				*)   lla_opts="overhead $overhead mpu $mpu" ;;
    			esac
    ```
  - **Impacto:** Alinha `lla_opts` ao `get_cake_lla_string()` do `sqm-scripts`, evita aborto de multi-WAN e elimina corrida de leitura em `ark_sqm_cake_mq.state`.

### `ark_is_gaming_ports_enabled()` (`root/usr/lib/ark/modules/sqm.sh:L350-L362`) — Nota: A
- **O que faz e papel arquitetural:** Determina se o recurso Gaming Ports / BQL está habilitado, priorizando `equipe_dashboard.settings.sqm_gaming_ports` e fazendo fallback para `sqm.*.gaming_ports='0'` (default: habilitado).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `equipe_dashboard` e `sqm`. Exit code `0` (habilitado) ou `1` (desabilitado).
- **Chamadores reais e ordem:** `sqm.sh:L396` (`ark_sync_gaming_ports_and_bql`), `sqm.sh:L752` (`get_system_hardware_sqm_audit`).
- **Auditoria de engenharia:** POSIX limpo e determinístico. Detalhes menores: `uci -q` sem `-c "$ARK_ROOT/etc/config"` e, se o global não estiver definido em multi-WAN, uma seção desativada antiga com `gaming_ports='0'` desabilita o recurso globalmente.
- **Confronto com upstream:** Puramente lógica UCI interna do ARK Router; compatível com OpenWrt 19.07–25.12.
- **Sugestão (Nota < S):** Filtrar fallback apenas em seções `sqm.*=queue` com `enabled='1'`.
  - **Antes (`sqm.sh:L358-L360`):**
    ```sh
    	if uci -q show sqm 2>/dev/null | grep -q "\.gaming_ports='0'"; then
    		return 1
    	fi
    ```
  - **Depois:**
    ```sh
    	local _s
    	for _s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
    		[ "$(uci -q get "sqm.$_s.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
    		[ "$(uci -q get "sqm.$_s.gaming_ports" 2>/dev/null || echo 1)" = "0" ] && return 1
    	done
    ```
  - **Impacto:** Evita que uma fila WAN obsoleta/desligada desative Gaming Ports nas filas ativas.

### `_ark_sqm_is_high_band()` (`root/usr/lib/ark/modules/sqm.sh:L364-L377`) — Nota: C
- **O que faz e papel arquitetural:** Helper legado que tenta identificar se um `phyN` Wi-Fi opera em 5/6 GHz via `wireless.radioN.band` ou `iw phy info`.
- **Contrato / forma correta de chamar:** `$1=phy_name` (ex.: `phy0`). Exit code `0` (5/6 GHz) ou `1` (2.4 GHz).
- **Chamadores reais e ordem:** **Nenhum chamador no repositório inteiro** (verificado com `rg -n '\b_ark_sqm_is_high_band\b' root/ src/ tests/` — 0 ocorrências fora da própria definição). Código morto (`L2-P2-201`).
- **Auditoria de engenharia:** Além de morto, assume mapeamento 1:1 `phyN -> wireless.radioN` (`L366-367`), que falha em arquiteturas multi-band single-wiphy (`mt7996`/`ath12k` Wi-Fi 7 com `phy0` atendendo `radio0`/`radio1`/`radio2`) e em seções `wireless` com nomes customizados; além disso, `Band [24]:` em `L373` assume numeração fixa de bandas do `iw` (um rádio 5 GHz puro reporta `Band 1:`).
- **Confronto com upstream:** `mac80211` no Linux 6.6/6.12 (`WIPHY_FLAG_SUPPORTS_MLO` / multi-radio wiphy) rompe a correspondência `phyN == radioN`.
- **Sugestão (Nota < S):** Remover a função morta (a lógica AQL já foi consolidada em `hw-tune.sh:ark_hw_apply_wifi_aql`) (`L2-P2-201`).
  - **Antes (`sqm.sh:L364-L377`):** Definição inteira de `_ark_sqm_is_high_band()`.
  - **Depois:** Remover as linhas `364-377`.
  - **Impacto:** Reduz tamanho de flash/parsing e elimina armadilha latente para hardware Wi-Fi 7 single-wiphy.

### `_ark_sqm_apply_wifi_aql()` (`root/usr/lib/ark/modules/sqm.sh:L379-L385`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper fino que carrega `hw-tune.sh` sob demanda e invoca `ark_hw_apply_wifi_aql "$mode"` (`sqm` ou `restore`).
- **Contrato / forma correta de chamar:** `$1=mode` (default `sqm`). Lê `ARK_LIB_DIR`. Sem lock.
- **Chamadores reais e ordem:** `sqm.sh:L514` (`sqm`), `sqm.sh:L539` (`restore`), ambos em `ark_sync_gaming_ports_and_bql()`.
- **Auditoria de engenharia:** POSIX limpo e desacoplado (evita duplicação com `hw-tune.sh`). Minor: retorna `1` se `ark_hw_apply_wifi_aql` não existir (pela forma `command -v ... && ...`), embora ambos chamadores ignorem o status.
- **Confronto com upstream:** Delega para `hw-tune.sh`, que atua em `/sys/kernel/debug/ieee80211/phy*/aql_txq_limit` (`mac80211` AQL, Linux 5.6+).
- **Sugestão (Nota < S):** Garantir retorno `0` explícito quando `ark_hw_apply_wifi_aql` não existir.
  - **Antes (`sqm.sh:L384`):**
    ```sh
    	command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && ark_hw_apply_wifi_aql "$mode"
    ```
  - **Depois:**
    ```sh
    	command -v ark_hw_apply_wifi_aql >/dev/null 2>&1 && ark_hw_apply_wifi_aql "$mode" || true
    ```
  - **Impacto:** Evita retorno falso de erro em kernels/hosts sem `hw-tune.sh`.

### `ark_sync_gaming_ports_and_bql()` (`root/usr/lib/ark/modules/sqm.sh:L387-L654`) — Nota: C
- **O que faz e papel arquitetural:** Sincroniza perfil de latência NAPI/GRO/GSO/budget, pause frames Ethernet, limites BQL, `fq_codel` sob `mq`, RPS, Wi-Fi AQL, chains `ark_gaming_ports`/`ark_gaming_forward` (`fw4`) ou `ARK_GAMING_PORTS` (`fw3`), timeouts UDP do conntrack e `nlbwmon.refresh_interval`.
- **Contrato / forma correta de chamar:** **Não aceita argumentos** (ignora `$1`). Lê `ARK_ROOT`, `ARK_LIB_DIR`, `ARK_SQM_TEST_BQL`, `ARK_IN_HARDWARE_TUNE`, UCI `sqm`/`equipe_dashboard`/`nlbwmon`. Escreve `/tmp/ark_sqm_{gaming_ports,bql}.state`, `/tmp/ark_gaming_ports.nft` ou `/tmp/ark_gaming_ports_fw3.sh`.
- **Chamadores reais e ordem:**
  - `sqm.sh:L193, L346` (`ark_promote_cake_mq`, 0 args), `L2274` (`sqm-packet-steering`, 0 args).
  - **`sqm.sh:L2248, L2250` (`sqm-gaming-ports`):** Passa `"1"` ou `"0"` — **argumento morto/ignorado** (`L2-P2-208`)!
  - `root/etc/hotplug.d/iface/98-ark-hardware-tune:L68`; `root/etc/init.d/ark-hardware-tune:L416`; `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L315, L347`.
- **Auditoria de engenharia & Confronto com upstream:**
  1. **Quebra de fronteira de confiança em WAN2/DSA (`L2-P0-203`, `L557, L561-566`):** `iifname { "br-*", "lan*", "phy*" }` inclui portas DSA `lan*` desacopladas da bridge e promovidas a `wan2`, contradizendo diretamente `15-ark-dscp-priority.nft:L26` (`"unbridged DSA ports (e.g. lan4 promoted to wan2) enter as lan4 and MUST be washed as WAN"`). Permite que tráfego WAN2 de entrada (`<= 512B`) se autopromova para `CS4` Voice Tin e grave `ct mark 0xa0`.
  2. **`chain ark_gaming_forward` é um NO-OP comprovado no kernel (`L2-P1-201`, `L568-571`):** Em `linux/net/netfilter/core.c?h=v6.12:L625-629` (`nf_hook_slow()`), `NF_ACCEPT` retornado por uma base chain em `priority filter - 5` **não pula** a chain seguinte (`fw4` `chain forward` em `priority 0`); o loop apenas continua para `s+1`. Avalia `meta l4proto`, `ct mark` e `ct state` em todo pacote encaminhado com zero ganho funcional.
  3. **Regras UDP duplicadas + super-promoção de tráfego UDP para Voice Tin (`L2-P1-202`, `L561-564`):** `L563-564` (`udp dport != {19 portas}`) é superconjunto estrito de `L561-562` (que não tem `return`), fazendo todo pacote de jogo executar duas buscas de set e duas escritas de `dscp`+`ct mark`; além disso, `L563-564` promove praticamente *qualquer* UDP `<= 512B` (QUIC não-443, OpenVPN 1194, DHT/uTP em portas aleatórias, SNMP, TFTP) para `CS4` + `ct mark 0xa0` (restaurado depois inclusive em pacotes grandes por `15-ark-dscp-priority.nft:L52-53` até 2 MB).
  4. **BQL `limit_min=16384` causa bufferbloat permanente no anel TX em uplinks lentos (`L2-P1-204`, `L460`):** Em `linux/lib/dynamic_queue_limits.c?h=v6.12` e `net/core/net-sysfs.c?h=v6.12:L1510-1511`, `limit_max=1879048192` corresponde corretamente a `DQL_MAX_LIMIT` (`include/linux/dynamic_queue_limits.h?h=v6.12:L85`), mas fixar `limit_min=16384` impede o DQL de encolher abaixo de 16 KiB — gerando 26,2 ms de fila fixa no anel TX em upload de 5 Mbps e 6,5 ms em 20 Mbps abaixo do CAKE!
  5. **Violações de preservação de estado (`L2-P1-205`):** (a) `net.netfilter.nf_conntrack_udp_timeout{,_stream}` (`L622-623` -> `60/240`, `L649-650` -> defaults fixos `30/120`, que coincidem com `net/netfilter/nf_conntrack_proto_udp.c?h=v6.12:L28-29`, mas sobrescrevem qualquer ajuste do usuário sem `saved_*`); (b) `net.core.dev_weight=256 net.core.netdev_budget=1200` (`L450`, existentes em `net/core/sysctl_net_core.c?h=v6.12:L394,L552`) nunca são salvos nem restaurados no ramo `else`; (c) `nlbwmon.@nlbwmon[0].refresh_interval` (`30s -> 5m`, `L624-628`) nunca é restaurado; (d) `ethtool -A ... autoneg off rx off tx off` (`L437, L483`) nunca é restaurado.
  6. **Escape de sandbox `ARK_SQM_TEST_BQL=1` (`L2-P1-212`, `L482-495`):** Bloco `eth0` omite `[ -z "${ARK_ROOT:-}" ]` e o prefixo `${ARK_ROOT:-}` em `/sys/class/net/eth0`, `ethtool` e `tc`!
  7. **Pontos validados como corretos:** `netdev_budget_usecs` escalonado via `ark_hw_apply_budget_usecs` (`L412`, respeita `AL-ARK-013`); particionamento `xt_multiport` no ramo `fw3` (`L598-600`: 15/12/12 slots; `L605-606`: 15/11 slots — todos dentro do limite `XT_MULTI_PORTS=15`); `fq_codel` sob `mq` preserva a raiz `mq` (`L462-465, L490-494, L529-533`).
  8. **Higiene (`L2-P2-209`):** `nft flush`/`delete`/`nft -f` em 3 chamadas separadas com arquivo fixo `/tmp/ark_gaming_ports.nft` (em vez de transação atômica única); locais não usados `phy_d`, `lan_q` (`L388`) e vars mortas `ARK_GRO_CAP`/`ARK_GRO_TO`/`ARK_NAPI_DEF` (`L404-405`).
- **Sugestão (Nota < S):** Restringir `iifname` a `"br-*"` (ou lista real de interfaces LAN), remover a chain no-op `ark_gaming_forward`, eliminar regra duplicada `L563-564` (ou adicionar `return` em `L561-562`), escalar `limit_min` pela taxa de upload (0 abaixo de 100 Mbps), guardar `L482-495` com `ARK_ROOT` e salvar `saved_*` para sysctls/`nlbwmon` (`L2-P0-203`, `L2-P1-201..205`).
  - **Antes (`sqm.sh:L460, L482-L483, L557-L571`):**
    ```sh
    [ -w "$bql_f" ] && echo 16384 > "$bql_f" 2>/dev/null || true
    ...
    if [ -d "/sys/class/net/eth0" ]; then
        command -v ethtool >/dev/null 2>&1 && ethtool -A eth0 autoneg off rx off tx off 2>/dev/null || true
    ...
    iifname != { "br-*", "lan*", "phy*" } return comment "ARK: Skip WAN download in LAN gaming chain"
    ...
    iifname { "br-*", "lan*", "phy*" } udp dport { 88, ... } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 ...
    iifname { "br-*", "lan*", "phy*" } udp dport != { 53, ... } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 ...
    ...
    chain ark_gaming_forward {
        type filter hook forward priority filter - 5; policy accept;
        meta l4proto { tcp, udp } ct mark & 0x000000ff == 0x000000a0 ct state { related, established } accept ...
    }
    ```
  - **Depois:**
    ```sh
    # BQL limit_min=0 para links <= 100Mbps (evita bloat no TX ring); 16384 apenas em >= 200Mbps
    [ -w "$bql_f" ] && echo "${_bql_min:-0}" > "$bql_f" 2>/dev/null || true
    ...
    if [ -d "${ARK_ROOT:-}/sys/class/net/eth0" ]; then
        [ -z "${ARK_ROOT:-}" ] && command -v ethtool >/dev/null 2>&1 && ethtool -A eth0 autoneg off rx off tx off 2>/dev/null || true
    ...
    # Em nft: usar apenas "br-*" (nunca "lan*", pois lanN pode ser WAN2) e remover chain ark_gaming_forward (no-op)
    iifname != "br-*" return comment "ARK: Restrict gaming marking strictly to LAN bridges"
    udp dport { 88, 500, ... } meta length <= 512 ip dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 return
    udp dport { 88, 500, ... } meta length <= 512 ip6 dscp set cs4 ct mark set (ct mark & 0xffffff00) | 0x000000a0 return
    ```
  - **Impacto:** Fecha vetor de promoção DSCP a partir de WAN2/DSA, remove custo de hook por pacote no forward e elimina 6–26 ms de fila fixa no TX ring em uplinks lentos.

### `ark_get_sqm_engine()` (`root/usr/lib/ark/modules/sqm.sh:L656-L668`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o motor SQM ativo (`cake` ou `hfsc_fq_codel`), consultando primeiro `equipe_dashboard.settings.sqm_engine` e depois inspecionando `sqm` UCI.
- **Contrato / forma correta de chamar:** Sem argumentos. Imprime `cake` ou `hfsc_fq_codel` em stdout (sem newline). Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L750` (`get_system_hardware_sqm_audit`), `L1031` (`ensure_sqm_section`), `L2172` (`sqm-waveform-aplus`), `L2433` (`sqm-save-v2`).
- **Auditoria de engenharia:** POSIX limpo. Minor: não passa `-c "$ARK_ROOT/etc/config"` ao `uci`; se a opção global estiver ausente e houver uma fila desabilitada antiga usando `ark_hfsc_fqcodel.qos`, `L663` ainda devolve `hfsc_fq_codel`.
- **Confronto com upstream:** Específico do ARK Router (`ark_hfsc_fqcodel.qos` segue contrato de scripts do `sqm-scripts`).
- **Sugestão (Nota < S):** No fallback `L663`, considerar apenas seções `=queue` habilitadas (ou primeira seção ativa).
  - **Antes (`sqm.sh:L663-L666`):**
    ```sh
    	if uci -q show sqm 2>/dev/null | grep -qE "\.(ark_engine='hfsc_fq_codel'|script='ark_hfsc_fqcodel\.qos')"; then
    		printf 'hfsc_fq_codel'
    		return 0
    	fi
    ```
  - **Depois:**
    ```sh
    	local _s
    	for _s in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
    		[ "$(uci -q get "sqm.$_s.enabled" 2>/dev/null || echo 0)" = "1" ] || continue
    		if [ "$(uci -q get "sqm.$_s.ark_engine" 2>/dev/null)" = "hfsc_fq_codel" ] || \
    		   [ "$(uci -q get "sqm.$_s.script" 2>/dev/null)" = "ark_hfsc_fqcodel.qos" ]; then
    			printf 'hfsc_fq_codel'
    			return 0
    		fi
    	done
    ```
  - **Impacto:** Evita detecção falsa de `hfsc_fq_codel` causada por seção obsoleta/desligada.

### `ark_apply_sqm_engine_to_section()` (`root/usr/lib/ark/modules/sqm.sh:L670-L683`) — Nota: A
- **O que faz e papel arquitetural:** Grava em staging UCI (`sqm.<sec>`) os 3 campos do motor escolhido (`ark_engine`, `qdisc`, `script`).
- **Contrato / forma correta de chamar:** `$1=sec` (nome da seção `sqm`), `$2=eng` (`cake` ou `hfsc_fq_codel`, default `cake`). Não faz `uci commit`. Exit code: resultado do último `uci set`.
- **Chamadores reais e ordem:** `sqm.sh:L1034` (`ensure_sqm_section`), `L1935` (`ark_sqm_select_engine`), `L2172` (`sqm-waveform-aplus`), `L2408, L2433` (`sqm-save-v2`). Todos passam `(section, engine)`.
- **Auditoria de engenharia:** POSIX limpo. Minor: `L675-681` não propagam erro dos dois primeiros `uci set` (somente o 3º define o exit code, relevante porque `ark_sqm_select_engine` em `L1935` confia em `|| { failed=1; break; }`); não valida valores inválidos em `$2` (cai silenciosamente em `cake`).
- **Confronto com upstream:** `qdisc=cake` + `script=layer_cake.qos` e `qdisc=fq_codel` + `script=ark_hfsc_fqcodel.qos` aderem aos nomes esperados em `tohojo/sqm-scripts/src/run-openwrt.sh:L67-68`.
- **Sugestão (Nota < S):** Encadear `|| return 1` nos três `uci set` e validar `$2`.
  - **Antes (`sqm.sh:L674-L682`):**
    ```sh
    	if [ "$eng" = "hfsc_fq_codel" ]; then
    		uci -q set "sqm.$sec.ark_engine=hfsc_fq_codel"
    		uci -q set "sqm.$sec.qdisc=fq_codel"
    		uci -q set "sqm.$sec.script=ark_hfsc_fqcodel.qos"
    	else
    		uci -q set "sqm.$sec.ark_engine=cake"
    		uci -q set "sqm.$sec.qdisc=cake"
    		uci -q set "sqm.$sec.script=layer_cake.qos"
    	fi
    ```
  - **Depois:**
    ```sh
    	case "$eng" in
    		hfsc_fq_codel)
    			uci -q set "sqm.$sec.ark_engine=hfsc_fq_codel" && \
    			uci -q set "sqm.$sec.qdisc=fq_codel" && \
    			uci -q set "sqm.$sec.script=ark_hfsc_fqcodel.qos" || return 1
    			;;
    		cake)
    			uci -q set "sqm.$sec.ark_engine=cake" && \
    			uci -q set "sqm.$sec.qdisc=cake" && \
    			uci -q set "sqm.$sec.script=layer_cake.qos" || return 1
    			;;
    		*) return 2 ;;
    	esac
    ```
  - **Impacto:** Garante detecção imediata de falha parcial de staging no rollback de `ark_sqm_select_engine()`.

### `get_system_hardware_sqm_audit()` (`root/usr/lib/ark/modules/sqm.sh:L685-L784`) — Nota: B
- **O que faz e papel arquitetural:** Coleta capacidades de CPU, hardware offload, memória CAKE, `cake_mq`, DSCP/L4S/ctinfo, autorate, motor SQM, modo ingress, gaming ports, packet steering e BQL, devolvendo um objeto JSON para o modal SQM do LuCI.
- **Contrato / forma correta de chamar:** Sem argumentos. Read-only (`system-hardware-sqm-audit` está em `ark_is_readonly_action`, roda sem `ark_mutation.lock`). Lê `ARK_ROOT`, `ARK_LIB_DIR`, `/proc/cpuinfo`, `/sys/kernel/debug`, UCI. Saída: 1 linha JSON em stdout.
- **Chamadores reais e ordem:** `sqm.sh:L2707` (`handle_sqm system-hardware-sqm-audit`) <- `equipe-dashboard-control:L292` <- `src/modules/network.js:L937`.
- **Auditoria de engenharia (`L2-P2-202`, `L2-P2-209`):**
  1. **Duplicação de detecção PPE (`L709-719`):** Reimplementa manualmente busca em `/sys/kernel/debug/ppe*` e `/sys/devices/platform/soc/*ppe*`, ignorando Qualcomm NSS/ECM e duplicando `ark_has_ppe_offload()` que já existe em `common.sh:L2759` (viola `10-spec-driven-governance.md §2`).
  2. **Hardcode de `wan1` (`L771-772`):** Consulta `ark_get_cake_ingress_mode wan1` e `ark_sqm_ingress_diffserv_cutoff_kbps wan1`, ignorando ambientes onde apenas `wan2` está ativo ou com cutoff próprio.
  3. **Inconsistência de `ARK_ROOT` (`L686, L710, L713, L726-727` vs `L739, L754, L767`):** Lê `/proc/cpuinfo` e `/sys` reais do host mas arquivos `.state` dentro de `${ARK_ROOT:-}`.
  4. **JSON parcialmente escapado (`L782-783`):** `$cpu_arch`, `$cake_memlimit` e `$sqm_engine` não passam por `json_escape` (baixo risco hoje, mas viola higiene de serialização).
  5. **8× `SC2155`** (`local x="$(cmd)"` em `L686, 688, 726, 728, 750, 770-772`).
- **Confronto com upstream:** Em OpenWrt `24.10` e `25.12` (`package/network/config/netifd/files/usr/libexec/network/packet-steering.uc:L24-27`), `network.globals.packet_steering='2'` habilita steering em todas as CPUs (`all_cpus = true`). `L763` testa apenas `= "1"`, reportando `"packet_steering_active":false` quando `packet_steering='2'`!
- **Sugestão (Nota < S):** Reusar `ark_has_ppe_offload`, aceitar `packet_steering` em `1|2`, prefixar `${ARK_ROOT:-}` em `/proc` e escapar todos os campos string JSON (`L2-P2-202`).
  - **Antes (`sqm.sh:L709-L719, L763`):**
    ```sh
    	local hw_flowoffload_capable=0 _ppe_dir
    	if [ -d /sys/kernel/debug/ppe0 ] || [ -d /sys/kernel/debug/ppe1 ] || [ -f /sys/kernel/debug/ppe/offload_stats ]; then
    		hw_flowoffload_capable=1
    	...
    	if [ "$cpu_cores" -gt 1 ] && [ "$(uci -q get network.globals.packet_steering 2>/dev/null || echo 0)" = "1" ]; then
    		packet_steering_active=1
    	fi
    ```
  - **Depois:**
    ```sh
    	local hw_flowoffload_capable=0 _ps_val
    	command -v ark_has_ppe_offload >/dev/null 2>&1 && ark_has_ppe_offload && hw_flowoffload_capable=1
    	...
    	_ps_val="$(uci -q get network.globals.packet_steering 2>/dev/null || echo 0)"
    	if [ "$cpu_cores" -gt 1 ] && { [ "$_ps_val" = "1" ] || [ "$_ps_val" = "2" ]; }; then
    		packet_steering_active=1
    	fi
    ```
  - **Impacto:** Elimina duplicação, reconhece Qualcomm NSS/ECM e OpenWrt 24.10+ `packet_steering=2`, e estabiliza testes em sandbox.

### `sqm_apply_upload_only()` (`root/usr/lib/ark/modules/sqm.sh:L786-L818`) — Nota: B
- **O que faz e papel arquitetural:** Ativa SQM em modo *upload-only* (`download=0`, `upload=$2`) para uma WAN, sincroniza estado da feature, reinicia SQM, reconcilia offload e promove `cake_mq`.
- **Contrato / forma correta de chamar:** `$1=wan` (default `wan`), `$2=up_kbps` (obrigatório `> 0`). Requer `ark_mutation.lock` (adquirido por `equipe-dashboard-control`). Imprime `ok` em sucesso; retorna `1` ou chama `exit 2` (!) em erro.
- **Chamadores reais e ordem:** `sqm.sh:L2711` (`handle_sqm sqm-apply-upload-only`).
- **Auditoria de engenharia (`L2-P1-213`):**
  1. **Não define `sqm.$sec.ark_dl_unlimited=1` (`L809`):** Quando `sqm-toggle 1` (`L2067-2069`) ou `ark_wan_sqm_sync_from_plan()` (`L1281, L1294-1299`) rodar depois, verá `download=0` com `ark_dl_unlimited != 1` e **sobrescreverá `download=0` com a velocidade do plano**, quebrando silenciosamente o modo upload-only!
  2. **`exit 2` dentro de função de biblioteca (`L790, L794`):** Se invocada por outro script que deu `source sqm.sh`, encerra o processo inteiro em vez de `return 2`.
  3. **Validação incompleta de `$up_kbps` (`L794`):** Não chama `valid_sqm_rate "$up_kbps"`, permitindo valores gigantes ou fora do teto (`100000000`).
  4. **Sem rollback em falha (`L811-815`):** Se `ark_sqm_restart_checked` ou `sync_sqm_flow_offload` falhar, `sqm` e `equipe_dashboard.sqm` já ficaram commitados; e `L816` ignora erro de `ark_promote_cake_mq`.
  5. **Ponto positivo:** Chama `ark_sqm_sync_feature_state 1` (`L812`) *antes* de habilitar/reiniciar `/etc/init.d/sqm` (`L813-814`), respeitando `AL-ARK-021`.
- **Confronto com upstream:** `tohojo/sqm-scripts/src/functions.sh` trata `DOWNLINK=0` corretamente desabilitando a fase `ingress` (upload-only suportado nativamente).
- **Sugestão (Nota < S):** Trocar `exit 2` por `return 2`, validar via `valid_sqm_rate`, gravar `ark_dl_unlimited=1` e checar `ark_promote_cake_mq` (`L2-P1-213`).
  - **Antes (`sqm.sh:L790-L794, L808-L811`):**
    ```sh
    		exit 2
    	fi
    	local wan="${1:-wan}"
    	local up_kbps="${2:-0}"
    	[ -n "$up_kbps" ] && [ "$up_kbps" -gt 0 ] 2>/dev/null || { echo 'Velocidade de upload invalida' >&2; exit 2; }
    	...
    	uci -q set "sqm.$sec.enabled=1"
    	uci -q set "sqm.$sec.download=0"
    	uci -q set "sqm.$sec.upload=$up_kbps"
    ```
  - **Depois:**
    ```sh
    		return 2
    	fi
    	local wan="${1:-wan}"
    	local up_kbps="${2:-0}"
    	valid_sqm_rate "$up_kbps" && [ "$up_kbps" -gt 0 ] || { echo 'Velocidade de upload invalida' >&2; return 2; }
    	...
    	uci -q set "sqm.$sec.enabled=1"
    	uci -q set "sqm.$sec.ark_dl_unlimited=1"
    	uci -q set "sqm.$sec.download=0"
    	uci -q set "sqm.$sec.upload=$up_kbps"
    ```
  - **Impacto:** Preserva o modo upload-only em futuros toggles/syncs de plano e evita aborto abrupto de chamadores em shell.

### `ensure_qos_equipe()` (`root/usr/lib/ark/modules/sqm.sh:L820-L830`) — Nota: A
- **O que faz e papel arquitetural:** Inicializa `/etc/config/qos_equipe` com seção padrão `guest_limit 'guest'` (`enabled='1'`, `upload_kbps='1500'`, `download_kbps='0'`) caso o arquivo ainda não exista.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Cria `${ARK_ROOT:-}/etc/config/qos_equipe` se ausente. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L2566, L2569` (`sqm-save-v2`), `L2662, L2668` (`sqm-save`), `ezsetup.sh:L1144`.
- **Auditoria de engenharia:** POSIX limpo, respeita `ARK_ROOT`. Dois detalhes menores: escrita direta `>"$qos_cfg"` (não-atômica, embora só rode na criação inicial) e default `upload_kbps='1500'` inesperado quando o chamador configura apenas `guest_download` (em `L2569`/`L2668`, `guest_upload` acaba ficando em `1500` sem ter sido pedido).
- **Confronto com upstream:** Configuração UCI própria do ARK Router; formato `config <type> '<name>'` / `\toption <k> '<v>'` compatível com OpenWrt `uci`.
- **Sugestão (Nota < S):** Escrever via arquivo temporário + `mv` e inicializar `upload_kbps='0'` quando chamado sob demanda por `guest_download` (ou manter `1500` só no `ezsetup`).
  - **Antes (`sqm.sh:L824-L829`):**
    ```sh
    	{
    		echo "config guest_limit 'guest'"
    		echo "	option enabled '1'"
    		echo "	option upload_kbps '1500'"
    		echo "	option download_kbps '0'"
    	} >"$qos_cfg"
    ```
  - **Depois:**
    ```sh
    	local tmp_cfg="${qos_cfg}.tmp.$$"
    	{
    		printf "config guest_limit 'guest'\n\toption enabled '1'\n\toption upload_kbps '1500'\n\toption download_kbps '0'\n"
    	} >"$tmp_cfg" && mv -f "$tmp_cfg" "$qos_cfg"
    ```
  - **Impacto:** Evita arquivo UCI truncado em caso de falta de energia ou corrida na primeira criação.

### `ark_sqm_ack_filter_opt()` (`root/usr/lib/ark/modules/sqm.sh:L832-L842`) — Nota: A
- **O que faz e papel arquitetural:** Decide entre `ack-filter` e `no-ack-filter` para o CAKE egress com base na assimetria `download >= 5 * upload`.
- **Contrato / forma correta de chamar:** `$1=down_kbps`, `$2=up_kbps`. Imprime `ack-filter` ou `no-ack-filter` sem newline. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L1025` (`ensure_sqm_section`), `L2199` (`sqm-waveform-aplus`), `L2415` (`sqm-save-v2`), `doctor.sh:L291`. Todos passam `(download, upload)` na ordem correta.
- **Auditoria de engenharia:** Sanitização funcional, mas faz 2 forks para `grep -Eq` em vez de `case "$var" in ''|*[!0-9]*)` puro POSIX (e aceita strings com zeros à esquerda que viram octal em `$((...))`).
- **Confronto com upstream:** **Tecnicamente correto!** Em `iproute2/tc/q_cake.c:L323-326`, `ack-filter` (`CAKE_ACK_FILTER`) e `no-ack-filter` (`CAKE_ACK_NONE`) são keywords exatas. Em `net/sched/sch_cake.c?h=v6.12:L1138-1200` (`cake_ack_filter`), o modo padrão remove apenas ACKs puros redundantes (preservando SACK, ECE/CWR, flags de controle e o ACK mais recente), sendo a recomendação clássica de `cake@lists.bufferbloat.net` para enlaces assimétricos (`>= 5:1` como DOCSIS/ADSL) sem degradar links simétricos FTTH.
- **Sugestão (Nota < S):** Substituir `grep -Eq` por `case` POSIX (zero forks, bloqueia octal `0[0-9]*`).
  - **Antes (`sqm.sh:L835-L836`):**
    ```sh
    	printf '%s' "$down_kbps" | grep -Eq '^[0-9]+$' || down_kbps=0
    	printf '%s' "$up_kbps" | grep -Eq '^[0-9]+$' || up_kbps=0
    ```
  - **Depois:**
    ```sh
    	case "$down_kbps" in ''|*[!0-9]*|0[0-9]*) down_kbps=0 ;; esac
    	case "$up_kbps" in ''|*[!0-9]*|0[0-9]*) up_kbps=0 ;; esac
    ```
  - **Impacto:** Elimina 2 subshells/forks por chamada e evita interpretação octal em BusyBox `ash`.

### `ark_sqm_ingress_rtt_opt()` (`root/usr/lib/ark/modules/sqm.sh:L844-L863`) — Nota: B
- **O que faz e papel arquitetural:** Calcula o parâmetro `rtt <N>ms` do CAKE ingress (`rtt 150ms` para Starlink, `rtt 20ms` acima de 500 Mbps, `rtt 100ms` nos demais casos).
- **Contrato / forma correta de chamar:** `$1=net_sec` (default `wan`, aceita `wan1`->`wan`), `$2=down_kbps` (default `0`, força leitura UCI). Imprime `rtt <N>ms` sem newline. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L1026` (`$section`, `$down_k`), `L2200` (`$network_section`, `$down_aplus`), `L2416` (`${net_name:-$section}`, `$download`), `doctor.sh:L293` (`$wan`, `$down_doc`), `ezsetup.sh:L898, L927` (`$sec`, omitindo `$2`!).
- **Auditoria de engenharia (`L2-P2-204`, `L2-P2-209`):**
  1. **Fallback incorreto de seção em `L847-850`:** Ao reescrever `wan1 -> wan`, `L849` tenta `uci get sqm.wan.download` (que não existe, pois a seção UCI chama-se `sqm.wan1`) e cai em `sqm.wan1.download`; quando chamada para `wan2` sem `$2` (ex.: `ezsetup.sh:L898, L927` com `wan2` ainda sem `download`), `|| uci get sqm.wan1.download` puxa erroneamente a velocidade da `wan1`!
  2. `SC2155` em `L851` (`local preset="$(...)"`) e fork `grep -Eq` em `L848`.
- **Confronto com upstream (`L2-P1-203`):**
  - Em `iproute2/tc/q_cake.c:L131-139`, `rtt 20ms` define `interval = 20000 us` (20 ms) e `target = interval / 20 = 1000 us` (1 ms). Em `net/sched/sch_cake.c?h=v6.12:L503-526` (`cobalt_should_drop`), `interval` é o tempo mínimo esperado de resposta de controle fim-a-fim (RTT real do fluxo até o servidor remoto).
  - **Anti-padrão clássico de CAKE (`cake@lists.bufferbloat.net` / RFC 8289 §4.2):** A velocidade do enlace local (`> 500 Mbps` GPON/XGS-PON) **não encurta o RTT da Internet** para servidores remotos (tipicamente 30–120 ms). A RFC 8289 §4.2 (`Setting INTERVAL`) estabelece expressamente que *"For devices intended for the normal terrestrial Internet, INTERVAL SHOULD have a value of 100 ms"* justamente porque um `INTERVAL` menor que o RTT real de fluxos TCP longos provoca *overdropping* — disparando marcação/descarte COBALT em 20 ms antes mesmo de o transmissor receber o feedback do primeiro sinal, induzindo múltiplas reduções de `cwnd` no mesmo RTT e colapsando o throughput single-flow de alto BDP (o próprio efeito que motivou a remoção arriscada da flag `ingress` em `ark_sqm_ingress_mode_opt()`!). O padrão `rtt 100ms` (preset `internet`, `q_cake.c:L36`) deve ser mantido em WANs residenciais genéricas; `rtt 150ms` para Starlink faz sentido pela variabilidade LEO.
- **Sugestão (Nota < S):** Manter `rtt 100ms` para WANs `> 500 Mbps` (ou no mínimo `rtt 50ms` apenas se explicitamente opt-in para links regionais) e corrigir a resolução de seção `sqm_sec` sem misturar `wan2` com `wan1` (`L2-P1-203`, `L2-P2-204`).
  - **Antes (`sqm.sh:L847-L862`):**
    ```sh
    	case "$net_sec" in wan1) net_sec="wan" ;; esac
    	if ! printf '%s' "$down_kbps" | grep -Eq '^[0-9]+$' || [ "$down_kbps" -eq 0 ]; then
    		down_kbps="$(uci -q get "sqm.$net_sec.download" || uci -q get "sqm.wan1.download" || echo 0)"
    	fi
    	...
    	elif [ "$down_kbps" -gt 500000 ] 2>/dev/null; then
    		printf 'rtt 20ms'
    	else
    		printf 'rtt 100ms'
    	fi
    ```
  - **Depois:**
    ```sh
    	local sqm_sec="$net_sec"
    	case "$net_sec" in wan1) net_sec="wan" ;; wan) sqm_sec="wan1" ;; esac
    	case "$down_kbps" in
    		''|*[!0-9]*|0) down_kbps="$(uci -q get "sqm.$sqm_sec.download" 2>/dev/null || echo 0)" ;;
    	esac
    	...
    	else
    		printf 'rtt 100ms'
    	fi
    ```
  - **Impacto:** Preserva throughput single-flow em enlaces Gigabit de médio/alto RTT (RFC 8289) e elimina contaminação `wan1 -> wan2`.

### `ark_sqm_ingress_mode_opt()` (`root/usr/lib/ark/modules/sqm.sh:L865-L884`) — Nota: B
- **O que faz e papel arquitetural:** Decide se a keyword `ingress` do CAKE será incluída em `iqdisc_opts` (omite `ingress` quando `down_kbps > 500000`).
- **Contrato / forma correta de chamar:** `$1=down_kbps`, `$2=net_sec` (default `wan`). **Atenção:** ordem dos argumentos **invertida** em relação a `ark_sqm_ingress_rtt_opt($net_sec, $down)` e `ark_cake_use_besteffort_ingress($net_sec, $down)`! Imprime `ingress` ou string vazia.
- **Chamadores reais e ordem:** `sqm.sh:L1027`, `L2201`, `L2417`, `doctor.sh:L295` — todos passam `($down, $sec)` corretamente, embora o código de `L869-872` inclua heurística defensiva para suportar `$1=sec`.
- **Auditoria de engenharia (`L2-P2-204`):** Mesma contaminação `sqm.wan1.download` no fallback para `wan2` (`L872, L874`), inversão de assinatura em relação aos helpers irmãos e `grep -Eq` em vez de `case`.
- **Confronto com upstream (`L2-P1-203`):**
  - Em `net/sched/sch_cake.c?h=v6.12:L1534-1535`, `L1776-1777` e `L2147-2167`, `CAKE_FLAG_INGRESS` faz três coisas específicas: (1) contabiliza pacotes descartados por COBALT/overflow (`cake_advance_shaper(..., drop=true)`) contra o shaper — moldando a **taxa de chegada** no gargalo do ISP em vez da taxa de entrega pós-descarte; (2) na linha `L2148-2150`, passa `b->bulk_flow_count` para `cobalt_should_drop()`, adicionando folga `mtu_time * bulk_flows * 2` (`L515`) ao limiar `over_target`; (3) faz `goto retry` (`L2167`) após drop para respeitar o ritmo de chegada.
  - **Problema de omitir `ingress` em `ifb4wan` (`> 500 Mbps`):** Sem `CAKE_FLAG_INGRESS`, pacotes descartados **não consomem orçamento do shaper**; sob rajadas UDP/QUIC/BitTorrent não-responsivas, o tráfego que chega na OLT/ISP ultrapassa `bandwidth` continuamente, enchendo o buffer upstream do ISP e destruindo o controle de bufferbloat! Além disso, o problema de RTO/esgotamento de janela descrito em `L876-878` decorre primariamente do `rtt 20ms` (`target 1ms`) imposto por `ark_sqm_ingress_rtt_opt()` combinado com ausência de `nonat` (`L2-P0-201`), não de `CAKE_FLAG_INGRESS`. Ainda, em `q_cake.c:L319-322`, se `tc qdisc change` for usado depois, omitir `ingress` não limpa `CAKE_FLAG_INGRESS` — seria necessário emitir `egress` explicitamente.
- **Sugestão (Nota < S):** Manter `ingress` em `ifb4*` (corrigindo `rtt 100ms` em `ark_sqm_ingress_rtt_opt` e `nonat` em Turbo) e padronizar assinatura para `(net_sec, down_kbps)` (`L2-P1-203`, `L2-P2-204`).
  - **Antes (`sqm.sh:L879-L883`):**
    ```sh
    	if [ "$down_kbps" -gt 500000 ] 2>/dev/null; then
    		printf ''
    	else
    		printf 'ingress'
    	fi
    ```
  - **Depois:**
    ```sh
    	# Mantem modo ingress do CAKE em toda faixa de velocidade para contabilizar drops no shaper (sch_cake.c:CAKE_FLAG_INGRESS)
    	printf 'ingress'
    ```
  - **Impacto:** Mantém controle efetivo de bufferbloat de entrada sob tráfego UDP/não-responsivo também em planos Gigabit (`> 500 Mbps`).

### `ark_sqm_ifb_cake_mq_min_kbps()` (`root/usr/lib/ark/modules/sqm.sh:L886-L896`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o limiar mínimo de download (kbps) para ativar `cake_mq` em `ifb4*` via opt-in UCI (`sqm.<sec>.ark_ifb_mq_min_kbps`), retornando `0` (desativado) por padrão.
- **Contrato / forma correta de chamar:** `$1=net_sec` (default `wan1`). Lê `ARK_ROOT`. Imprime inteiro `>= 0` com newline. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L272` (`ark_promote_cake_mq`), `L937` (`ark_sqm_ingress_diffserv_cutoff_kbps`).
- **Auditoria de engenharia:** **Respeita integralmente `AL-ARK-024`** (desativa `cake_mq` automático em `ifb*` por padrão retornando `0`, permitindo apenas opt-in explícito positivo). Único detalhe menor: `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` sem proteção quebra se `ARK_ROOT` tiver espaços (`L2-P2-209`).
- **Confronto com upstream:** Em `drivers/net/ifb.c?h=v6.12:L338-341`, IFB multi-fila depende de `skb_get_queue_mapping()` (herdando a fila RX da NIC física; se a WAN for single-queue ou PPPoE virtual, todo o tráfego cai em `tx-0`, gerando contention e fragmentando `dual-dsthost` entre sub-instâncias `cake_mq`). Desabilitar `cake_mq` automático em `ifb*` é decisão sólida.
- **Sugestão (Nota < S):** Encapsular chamada `uci` em helper que preserve espaços em `ARK_ROOT` (`if [ -n "${ARK_ROOT:-}" ]; then uci -q -c "$ARK_ROOT/etc/config" ...`).
  - **Antes (`sqm.sh:L889`):**
    ```sh
    		override="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$net_sec.ark_ifb_mq_min_kbps" 2>/dev/null || true)"
    ```
  - **Depois:**
    ```sh
    		if [ -n "${ARK_ROOT:-}" ]; then
    			override="$(uci -q -c "$ARK_ROOT/etc/config" get "sqm.$net_sec.ark_ifb_mq_min_kbps" 2>/dev/null || true)"
    		else
    			override="$(uci -q get "sqm.$net_sec.ark_ifb_mq_min_kbps" 2>/dev/null || true)"
    		fi
    ```
  - **Impacto:** Garante compatibilidade com diretórios `ARK_ROOT` contendo espaços (como o próprio workspace macOS).

### `ark_get_cake_ingress_mode()` (`root/usr/lib/ark/modules/sqm.sh:L898-L911`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o modo de ingress do CAKE (`auto`, `turbo` ou `full`), checando primeiro a seção `sqm.<sec>.cake_ingress_mode` e depois `equipe_dashboard.settings.cake_ingress_mode`, com default `auto`.
- **Contrato / forma correta de chamar:** `$1=sec` (opcional). Lê `ARK_ROOT`. Imprime `auto`, `turbo` ou `full` com newline. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L771` (`get_system_hardware_sqm_audit`), `L981` (`ark_cake_use_besteffort_ingress`), `L1047` (`ensure_sqm_section`).
- **Auditoria de engenharia:** POSIX limpo, validação estrita por whitelist `auto|turbo|full`. Mesmo detalhe menor de quoting em `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` (`L901, L906`).
- **Confronto com upstream:** Política de alto nível interna do ARK Router para controlar `diffserv4` vs `besteffort` no CAKE ingress.
- **Sugestão (Nota < S):** Proteger `-c "$ARK_ROOT/etc/config"` contra espaços (mesmo padrão da ficha anterior).
  - **Antes (`sqm.sh:L901`):**
    ```sh
    		mode="$(uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "sqm.$sec.cake_ingress_mode" 2>/dev/null || true)"
    ```
  - **Depois:**
    ```sh
    		if [ -n "${ARK_ROOT:-}" ]; then
    			mode="$(uci -q -c "$ARK_ROOT/etc/config" get "sqm.$sec.cake_ingress_mode" 2>/dev/null || true)"
    		else
    			mode="$(uci -q get "sqm.$sec.cake_ingress_mode" 2>/dev/null || true)"
    		fi
    ```
  - **Impacto:** Robustez de sandbox em caminhos com espaços.

### `ark_sqm_ingress_diffserv_cutoff_kbps()` (`root/usr/lib/ark/modules/sqm.sh:L913-L976`) — Nota: B
- **O que faz e papel arquitetural:** Calcula o teto de download (kbps) por arquitetura/núcleos/CPU part acima do qual o modo `auto` troca CAKE ingress de `diffserv4`+`dual-dsthost` para `besteffort`+`flows`.
- **Contrato / forma correta de chamar:** `$1=net_sec` (default `wan1`). Lê `ARK_ROOT`, `ARK_TEST_ARCH`, `/proc/cpuinfo`, UCI `sqm`. Imprime inteiro (kbps) sem newline. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L772` (`get_system_hardware_sqm_audit`), `L986` (`ark_cake_use_besteffort_ingress`), `doctor.sh:L307`.
- **Auditoria de engenharia (`L2-P2-205`):**
  1. **Divergência lógica em `L939-943`:** Se `ark_ifb_mq_min_kbps` for configurado (ex.: `1000000`, 1 Gbps) e o download atual for `500000` (500 Mbps), `ark_promote_cake_mq()` (`L273`) **não** promoverá `ifb4*` para `cake_mq`, mas `L940` testa apenas `[ "$ifb_min" -gt 0 ]` e devolve imediatamente `2500000`, forçando `diffserv4` mesmo em IFB mono-fila!
  2. Mesmo detalhe de `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` sem proteção a espaços (`L916, L939`).
- **Confronto com upstream:** Confrontado com `arch/arm64/include/asm/cputype.h?h=v6.12:L68-91`: `0xd07` (Cortex-A57), `0xd08` (A72), `0xd09` (A73), `0xd0a` (A75), `0xd0b` (A76), `0xd0d` (A77), `0xd40` (Neoverse-V1), `0xd41` (A78), `0xd44` (X1), `0xd47` (A710), `0xd4d` (A715) correspondem a núcleos big/performance — porém o wildcard `0xd4*` (`L958`) também captura **`0xd46` (`ARM_CPU_PART_CORTEX_A510`)**, que é núcleo LITTLE in-order de menor IPC!
- **Sugestão (Nota < S):** Em `L940`, só elevar cutoff para `2500000` quando o IFB multi-fila realmente existir (ou `download >= ifb_min`), e excluir `0xd46` (Cortex-A510) do bucket de 650 Mbps (`L2-P2-205`).
  - **Antes (`sqm.sh:L940, L958`):**
    ```sh
    		if [ "$ifb_min" -gt 0 ] 2>/dev/null || { [ -n "$iface" ] && [ -d "${ARK_ROOT:-}/sys/class/net/ifb4${iface}/queues/tx-1" ]; }; then
    			printf '2500000'
    			return 0
    		fi
    ...
    				case "$cpu_part" in
    					0xd07|0xd08|0xd09|0xd0a|0xd0b|0xd0d|0xd4*) printf '650000' ;;
    ```
  - **Depois:**
    ```sh
    		local _sec_dl
    		_sec_dl="$(uci -q get "sqm.$net_sec.download" 2>/dev/null || echo 0)"
    		case "$_sec_dl" in ''|*[!0-9]*) _sec_dl=0 ;; esac
    		if { [ "$ifb_min" -gt 0 ] && [ "$_sec_dl" -ge "$ifb_min" ]; } 2>/dev/null || \
    		   { [ -n "$iface" ] && [ -d "${ARK_ROOT:-}/sys/class/net/ifb4${iface}/queues/tx-1" ]; }; then
    			printf '2500000'
    			return 0
    		fi
    ...
    				case "$cpu_part" in
    					0xd46) printf '330000' ;;
    					0xd07|0xd08|0xd09|0xd0a|0xd0b|0xd0d|0xd4*) printf '650000' ;;
    ```
  - **Impacto:** Evita superestimar capacidade de CPU em Cortex-A510 e quando `ifb_min > download`.

### `ark_cake_use_besteffort_ingress()` (`root/usr/lib/ark/modules/sqm.sh:L978-L989`) — Nota: S
- **O que faz e papel arquitetural:** Predicado limpo que decide se o CAKE ingress deve operar em modo Turbo (`besteffort` + `flows`) conforme `cake_ingress_mode` (`turbo`/`full`/`auto` vs cutoff de CPU).
- **Contrato / forma correta de chamar:** `$1=net_sec` (default `wan1`), `$2=down_kbps` (default `0`). Exit code `0` (usar `besteffort`) ou `1` (usar `diffserv4`).
- **Chamadores reais e ordem:** `sqm.sh:L1101, L1109` (`ensure_sqm_section`), `L2210` (`sqm-waveform-aplus`), `L2462, L2515` (`sqm-save-v2`), `doctor.sh:L301`, `ezsetup.sh:L900, L929`. Todos passam `(section, download)` na ordem correta.
- **Auditoria de engenharia:** POSIX puro, zero forks próprios, sanitização via `case`, sem efeitos colaterais, comportamento previsível quando `down_kbps=0` (`0 > cutoff` é falso -> retorna `1`).
- **Confronto com upstream:** Coerente com a arquitetura do `sch_cake.c` (`CAKE_DIFFSERV_BESTEFFORT` reduz custo de classificação DSCP e evita 4 heaps/tins quando a CPU single-core satura).
- **Sugestão:** Nenhuma (Nota S).

### `ark_qdisc_opt_swap()` (`root/usr/lib/ark/modules/sqm.sh:L991-L1017`) — Nota: B
- **O que faz e papel arquitetural:** Substitui um token isolado `$2` por `$3` na string de opções `qdisc_opts` (`$1`), preservando pares chave-valor e deduplicando flags repetidas.
- **Contrato / forma correta de chamar:** `$1=opts_string`, `$2=old_token` (vazio apenas normaliza/deduplica), `$3=new_token` (vazio remove `$2`). Imprime string normalizada em stdout. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L1111, L1115, L1124, L1128, L1142, L1179` (`ensure_sqm_section`), `L2517, L2520, L2527, L2530, L2537, L2559` (`sqm-save-v2`).
- **Auditoria de engenharia (`L2-P2-203`):** Implementação POSIX/awk concisa, mas com **três bordas reais**: (1) `L1005` lista apenas `rtt|memlimit|overhead|mpu|target|interval` como pares chave-valor, omitindo `bandwidth` e `fwmark` (que também consomem argumento); (2) deduplica *qualquer* flag não-par via `seen[tok]`, destruindo repetições válidas de `ether-vlan` (QinQ / double-VLAN); (3) **não** deduplica pares repetidos (ex.: dois `rtt 100ms rtt 20ms` permanecem ambos porque `pair=1` pula `seen[]`).
- **Confronto com upstream:** Em `iproute2/tc/q_cake.c:L117, L283-286, L336`: `bandwidth <rate>` e `fwmark <mask>` exigem 1 argumento; e `ether-vlan` tem o comentário explícito `/* 802.1q VLAN tag - may be repeated */` (`overhead += 4` por ocorrência).
- **Sugestão (Nota < S):** Incluir `bandwidth`/`fwmark` nos pares e excetuar `ether-vlan` da deduplicação (`L2-P2-203`).
  - **Antes (`sqm.sh:L1005-L1013`):**
    ```awk
    			if (tok == "rtt" || tok == "memlimit" || tok == "overhead" || tok == "mpu" || tok == "target" || tok == "interval") {
    				pair = 1
    				out = (out == "" ? tok : out " " tok)
    				continue
    			}
    			if (!seen[tok]) {
    				seen[tok] = 1
    				out = (out == "" ? tok : out " " tok)
    			}
    ```
  - **Depois:**
    ```awk
    			if (tok == "rtt" || tok == "memlimit" || tok == "overhead" || tok == "mpu" || tok == "target" || tok == "interval" || tok == "bandwidth" || tok == "fwmark") {
    				pair = 1
    				out = (out == "" ? tok : out " " tok)
    				continue
    			}
    			if (tok == "ether-vlan" || !seen[tok]) {
    				seen[tok] = 1
    				out = (out == "" ? tok : out " " tok)
    			}
    ```
  - **Impacto:** Preserva configurações QinQ (`ether-vlan ether-vlan`) e evita corromper `fwmark`/`bandwidth` em opções avançadas.

### `ensure_sqm_section()` (`root/usr/lib/ark/modules/sqm.sh:L1019-L1210`) — Nota: C
- **O que faz e papel arquitetural:** Reconciliador central de uma seção UCI `sqm.<section>`: garante interface, motor (`cake`/`hfsc_fq_codel`), `use_mq=0`, opções avançadas `eqdisc_opts`/`iqdisc_opts` (diffserv, NAT, host fairness, `wash`, `ack-filter`, `split-gso`, `rtt`, `ingress`, `memlimit`) e enquadramento `linklayer`/`overhead`/`tcMPU`.
- **Contrato / forma correta de chamar:** `$1=section` (ex.: `wan1`), `$2=device` (ex.: `eth1`, `pppoe-wan`). Lê UCI `sqm.<section>.download`/`.upload` *existentes* — portanto o chamador **DEVE** gravar novas taxas antes de chamá-la! Não executa `uci commit`.
- **Chamadores reais e ordem:**
  - Corretos (gravam taxas antes ou re-chamam depois): `sqm.sh:L1317`, `L2413`; `network.sh:L1108, L1125, L2290, L2301, L2306`; `ezsetup.sh:L1753`.
  - **Com ordem incorreta:** `sqm.sh:L807` (`sqm_apply_upload_only` grava `download=0`/`upload=$up_kbps` *depois* em `L809-810`, deixando `eqdisc_opts` com `ack-filter` calculado da taxa antiga!); `sqm.sh:L2647, L2650` (`sqm-save` chama `ensure_sqm_section` *antes* de aplicar `wan1_download`/`wan1_upload` em `L2657-2660` — `L2-P1-210`!).
- **Auditoria de engenharia & Confronto com upstream:**
  1. **Bug P0 — `nonat` omitido no modo Turbo deixa `CAKE_FLOW_NAT_FLAG` ligado (`L2-P0-201`, `L1101-1102, L1118-1121`):** No modo `besteffort flows`, `L1102` gera `besteffort flows wash ...` (sem `nonat`) e `L1118-1121` apenas remove a palavra `nat`. Contudo, no upstream `tohojo/sqm-scripts`: `src/defaults.sh:L54` define `INGRESS_CAKE_OPTS="diffserv3 nat"` e `src/layer_cake.qos:L43-44` executa `tc qdisc add dev $DEV root ... ${INGRESS_CAKE_OPTS} ${IQDISC_OPTS}`. Em `iproute2/tc/q_cake.c:L182-185, L390-391`, `nat` fixa `nat = 1` e **só `nonat` o zera (`nat = 0`)**. Logo, `sch_cake.c` recebe `TCA_CAKE_NAT=1` e em `net/sched/sch_cake.c?h=v6.12:L648-662` (`cake_hash`), `(!hash_flows || (use_skbhash && !nat_enabled))` avalia para **falso**, forçando `skb_flow_dissect_flow_keys()` + lookup `nf_conntrack_find_get()` + hashing de hosts em 100% dos pacotes Gigabit! O modo Turbo perde o principal ganho de CPU que se propõe entregar.
  2. **Bug P0 — `grep -qw 'split-gso'` casa falsamente `'no-split-gso'` (`L2-P0-208`, `L1144, L1149-1151`):** Em POSIX/BusyBox `grep -w`, `-` não é caractere de palavra, então `printf 'no-split-gso' | grep -qw 'split-gso'` retorna `0` (verificado empiricamente)! Além disso, em `L1149-1151`, quando `gso_opt="no-split-gso"` e `cur_iq` contém `split-gso` junto com `no-split-gso`, `L1150` remove `split-gso` **sem setar `iq_changed=1`**.
  3. **Semântica conflitante de `squash_ingress=1` (`L2-P1-213`, `L1051, L1107`):** Em `sqm-scripts/src/run-openwrt.sh:L75`, `squash_ingress=1` exporta `IGNORE_DSCP_INGRESS=1`, fazendo `layer_cake.qos:L40` concatenar `besteffort` a `INGRESS_CAKE_OPTS` (que só é sobreposto em modo `full` porque `iqdisc_opts` traz `diffserv4` depois). E se o usuário configurar `squash_ingress=0`, `L1107` pula **todo** o bloco de atualização de `iqdisc_opts` (`rtt`, `split-gso`, `ingress`, `memlimit`, `cake_ingress_mode`).
  4. **`ingress_ecn=ECN` / `egress_ecn=NOECN` inócuos no CAKE (`L2-P1-213`, `L1052-1053`):** `layer_cake.qos` e `piece_of_cake.qos` jamais lêem `IECN`/`EECN` (`get_ecn()` em `sqm-scripts/src/functions.sh:L818-848` só se aplica a `*codel|*pie|*red`), e `sch_cake.c` não possui opção `noecn` (COBALT sempre faz marcação ECN para pacotes ECT). Só tem efeito no motor `ark_hfsc_fqcodel.qos`.
  5. **Escrita UCI espúria em `L1157-1159` + presets omitidos em `L1160` (`L2-P2-203`):** `L1159` seta `iq_changed=1` incondicionalmente mesmo quando `$cur_iq` já tem exatamente `$irtt_opt`; `L1160` omite os presets válidos `internet`, `oceanic`, `satellite`, `interplanetary` de `iproute2/tc/q_cake.c:L31-40`.
  6. **Ponto validado (AL-ARK-024):** `L1056` fixa `use_mq=0`, impedindo `sqm-scripts/src/functions.sh:L290` (`create_ifb`) de instanciar IFB multi-fila automaticamente.
  7. **Higiene:** `SC2155` em `L1057, L1099, L1190`; `L1194` usa `overhead=44` fixo para `pppoe*` (inconsistente com `34` em `> 500 Mbps` usado em `L1312, L2192, L2451`).
- **Sugestão (Nota < S):** Emitir `nonat` no modo Turbo (e trocar `nonat -> nat` no modo Full), substituir `grep -qw` por casamento de token delimitado por espaço em opções hifenizadas, só setar `iq_changed=1` quando a string efetivamente mudar e incluir `internet|oceanic|satellite|interplanetary` em `L1160` (`L2-P0-201`, `L2-P0-208`).
  - **Antes (`sqm.sh:L1101-L1105, L1118-L1121, L1131-L1134, L1149-L1155`):**
    ```sh
    		if ark_cake_use_besteffort_ingress "$section" "$down_k"; then
    			cur_iq="$(printf 'besteffort flows wash %s %s %s memlimit %s' "$gso_opt" "$imode_opt" "$irtt_opt" "$mlim" | tr -s ' ')"
    ...
    			if printf '%s' "$cur_iq" | grep -qw 'nat'; then
    				cur_iq="$(printf '%s' "$cur_iq" | sed -E 's/(^| )nat( |$)/ /g' | tr -s ' ' | sed 's/^ //; s/ $//')"
    				iq_changed=1
    			fi
    		else
    ...
    			if ! printf '%s' "$cur_iq" | grep -qw 'nat'; then
    				cur_iq="$cur_iq nat"
    				iq_changed=1
    			fi
    		fi
    ...
    		else
    			if printf '%s' "$cur_iq" | grep -qw 'split-gso'; then
    				cur_iq="$(printf '%s' "$cur_iq" | sed -E 's/(^| )split-gso( |$)/ /g' | tr -s ' ' | sed 's/^ //; s/ $//')"
    			fi
    ```
  - **Depois:**
    ```sh
    		if ark_cake_use_besteffort_ingress "$section" "$down_k"; then
    			cur_iq="$(printf 'besteffort flows nonat wash %s %s %s memlimit %s' "$gso_opt" "$imode_opt" "$irtt_opt" "$mlim" | tr -s ' ')"
    ...
    			if printf '%s' "$cur_iq" | grep -qE '(^|[[:space:]])nat([[:space:]]|$)'; then
    				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'nat' 'nonat')"
    				iq_changed=1
    			elif ! printf '%s' "$cur_iq" | grep -qE '(^|[[:space:]])nonat([[:space:]]|$)'; then
    				cur_iq="$cur_iq nonat"
    				iq_changed=1
    			fi
    		else
    ...
    			if printf '%s' "$cur_iq" | grep -qE '(^|[[:space:]])nonat([[:space:]]|$)'; then
    				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'nonat' 'nat')"
    				iq_changed=1
    			elif ! printf '%s' "$cur_iq" | grep -qE '(^|[[:space:]])nat([[:space:]]|$)'; then
    				cur_iq="$cur_iq nat"
    				iq_changed=1
    			fi
    		fi
    ...
    		else
    			if printf '%s' "$cur_iq" | grep -qE '(^|[[:space:]])split-gso([[:space:]]|$)'; then
    				cur_iq="$(ark_qdisc_opt_swap "$cur_iq" 'split-gso' 'no-split-gso')"
    				iq_changed=1
    			fi
    ```
  - **Impacto:** Desativa de fato `CAKE_FLOW_NAT_FLAG` no modo Turbo, habilitando o fast-path `use_skbhash && !nat_enabled` em `sch_cake.c:L648` (economia expressiva de CPU/conntrack em 500 Mbps–1 Gbps) e elimina bug de `grep -qw` em `no-split-gso`.

### `sqm_section_for_network()` (`root/usr/lib/ark/modules/sqm.sh:L1212-L1214`) — Nota: A
- **O que faz e papel arquitetural:** Mapeia nome lógico de rede WAN (`wan` -> `wan1`, `wanN` -> `wanN`) para o nome da seção UCI em `/etc/config/sqm`.
- **Contrato / forma correta de chamar:** `$1=network_section`. Imprime nome da seção SQM sem newline; retorna `1` se inválido.
- **Chamadores reais e ordem:** `sqm.sh:L795, L1259, L1931, L1980, L2058, L2166, L2237, L2261, L2298`; `network.sh:L702, L770, L1010, L1103, L1995, L1999, L2279`; `doctor.sh:L210`.
- **Auditoria de engenharia:** Zero forks, POSIX puro. Detalhe menor (`L2-P2-210`): o glob `wan[0-9]*` casa strings não-numéricas após o 1º dígito (ex.: `wan1_foo`, `wan2;id`) e aceita `wan1` mapeando para o mesmo `wan1` que `wan`.
- **Confronto com upstream:** Convenção interna de seções UCI do ARK Router.
- **Sugestão (Nota < S):** Rejeitar caracteres não-numéricos após `wan`.
  - **Antes (`sqm.sh:L1213`):**
    ```sh
    	case "$1" in wan) printf wan1 ;; wan[0-9]*) printf '%s' "$1" ;; *) return 1 ;; esac
    ```
  - **Depois:**
    ```sh
    	case "$1" in
    		wan) printf wan1 ;;
    		wan[0-9]*[!0-9]*) return 1 ;;
    		wan[0-9]*) printf '%s' "$1" ;;
    		*) return 1 ;;
    	esac
    ```
  - **Impacto:** Bloqueia nomes de seção malformados antes de montar chaves UCI `sqm.$sec.*`.

### `ark_network_for_sqm_section()` (`root/usr/lib/ark/modules/sqm.sh:L1216-L1218`) — Nota: A
- **O que faz e papel arquitetural:** Mapeamento inverso de seção UCI `sqm` (`wan1` -> `wan`, `wanN` -> `wanN`) para nome lógico de rede em `/etc/config/network`.
- **Contrato / forma correta de chamar:** `$1=sqm_section`. Imprime nome de rede sem newline; retorna `1` se inválido.
- **Chamadores reais e ordem:** `sqm.sh:L1323` (`ark_wan_plan_sync_from_sqm`), `L2587` (`sqm-save-v2`), `L2679` (`sqm-save`).
- **Auditoria de engenharia:** Mesmo detalhe menor de glob frouxo `wan[0-9]*` de `sqm_section_for_network()` (`L2-P2-210`).
- **Confronto com upstream:** Convenção interna de seções UCI do ARK Router.
- **Sugestão (Nota < S):** Rejeitar `wan[0-9]*[!0-9]*` antes de `wan[0-9]*`.
  - **Antes (`sqm.sh:L1217`):**
    ```sh
    	case "$1" in wan1) printf wan ;; wan[0-9]*) printf '%s' "$1" ;; *) return 1 ;; esac
    ```
  - **Depois:**
    ```sh
    	case "$1" in
    		wan1) printf wan ;;
    		wan[0-9]*[!0-9]*) return 1 ;;
    		wan[0-9]*) printf '%s' "$1" ;;
    		*) return 1 ;;
    	esac
    ```
  - **Impacto:** Simetria estrita de validação com `sqm_section_for_network()`.

### `ark_valid_margin_mode()` (`root/usr/lib/ark/modules/sqm.sh:L1220-L1225`) — Nota: S
- **O que faz e papel arquitetural:** Valida o modo de margem de headroom do SQM (`auto`, `conservative`, `exact`, `custom`, ou `pct_0`..`pct_50`).
- **Contrato / forma correta de chamar:** `$1=mode`. Sem saída; exit code `0` (válido) ou `1` (inválido).
- **Chamadores reais e ordem:** `sqm.sh:L1272` (`ark_wan_sqm_sync_from_plan`), `L1339` (`ark_wan_plan_sync_from_sqm`), `L2345` (`sqm-save-v2`).
- **Auditoria de engenharia:** POSIX puro, zero forks, `${1:-}` seguro sob `set -u`, cobertura exata do intervalo `pct_0`..`pct_50` sem aceitar `pct_00` ou `pct_51`.
- **Confronto com upstream:** Alinhado à recomendação `cake@lists.bufferbloat.net` de headroom (tipicamente 5%–15% abaixo da taxa bruta contratada para manter a fila no roteador).
- **Sugestão:** Nenhuma (Nota S).

### `ark_sqm_calc_rate_with_margin()` (`root/usr/lib/ark/modules/sqm.sh:L1227-L1253`) — Nota: A
- **O que faz e papel arquitetural:** Calcula a taxa efetiva de shaping (kbps) com arredondamento inteiro a partir da taxa contratada do plano, direção (`download`/`upload`) e modo de margem.
- **Contrato / forma correta de chamar:** `$1=plan_kbps` (inteiro `>= 0`), `$2=dir` (`download`|`upload`, default `download`), `$3=mode` (`exact`|`pct_0..50`|`conservative`|`auto`; rejeita `custom` com exit `1`). Imprime inteiro com newline.
- **Chamadores reais e ordem:** `sqm.sh:L1286, L1290, L1297, L1301` (`ark_wan_sqm_sync_from_plan`). Todos na ordem correta.
- **Auditoria de engenharia:** POSIX puro, arredondamento correto `(+ 50) / 100` e `(+ 500) / 1000`. Detalhe menor (`L2-P2-210`): `L1229` aceita strings com zero à esquerda (ex.: `0100`), que `$((...))` interpreta em **octal** (`64`) em BusyBox `ash`/POSIX sh!
- **Confronto com upstream:** Margens padrão `auto` (90% DL / 93% UL) e `conservative` (87,5% DL / 93% UL) estão perfeitamente alinhadas às recomendações do OpenWrt SQM HOWTO e `cake@lists.bufferbloat.net` (85%–95%).
- **Sugestão (Nota < S):** Rejeitar zeros à esquerda (`0[0-9]*`) em `L1229` (como `ark_sqm_autorate_step` já faz em `L1594`).
  - **Antes (`sqm.sh:L1229`):**
    ```sh
    	case "$plan_kbps" in ''|*[!0-9]*) return 1 ;; esac
    ```
  - **Depois:**
    ```sh
    	case "$plan_kbps" in ''|*[!0-9]*|0[0-9]*) return 1 ;; esac
    ```
  - **Impacto:** Impede cálculo silenciosamente errado por interpretação octal.

### `ark_wan_sqm_sync_from_plan()` (`root/usr/lib/ark/modules/sqm.sh:L1255-L1319`) — Nota: B
- **O que faz e papel arquitetural:** Deriva `sqm.<sec>.download`, `.upload` e `.overhead` a partir do plano contratado gravado em `network.<iface>.ark_plan_{dl,ul}_kbps`, respeitando `ark_margin_mode` e `ark_dl_unlimited`.
- **Contrato / forma correta de chamar:** `$1=net_iface` (default `wan`), `$2=mode_override` (opcional). Lê `ARK_ROOT`, UCI `network` e `sqm`. **Atenção:** executa `uci commit sqm` internamente em `L1318`!
- **Chamadores reais e ordem:** `sqm.sh:L2068` (`handle_sqm sqm-toggle`, **dentro** de um loop transacional antes da validação de todas as WANs!), `network.sh:L1141`.
- **Auditoria de engenharia (`L2-P1-209`, `L2-P1-212`, `L2-P2-210`):**
  1. **Commit prematuro durante transação de `sqm-toggle` (`L1318` + `L2060, L2068`):** Como `L1318` executa `uci commit sqm` incondicionalmente, se `sqm-toggle 1` processar `wan1` (commitando `wan1` em flash) e em seguida falhar `valid_net_device` na `wan2` (`L2060`), `L2060` apaga `$sqm_stage` e dá `exit 2` sem restaurar `/etc/config/sqm`!
  2. **Fallback inconsistente de modo (`L1270` vs `L1272`):** Ausente -> `auto`, inválido -> `pct_10`.
  3. **Dupla chamada a `ensure_sqm_section` (`L1275` e `L1317`):** A primeira chamada (`L1275`) recalcula `eqdisc_opts`/`iqdisc_opts` com as taxas *antigas* apenas para ser refeita em `L1317` (desperdício de ~20 forks de `uci`/`sed`/`awk`).
  4. **Vazamento de sandbox (`L1258`):** `[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]` cai no host quando ausente em `ARK_ROOT` (e `${ARK_ROOT}` sem `:-`).
- **Confronto com upstream:** `L1310-1315` troca `overhead` PPPoE de `44` para `34` acima de 500 Mbps — porém o overhead L1/L2 (PPPoE 8B + VLAN 4B + Ethernet/FCS/IFG) é propriedade física do encapsulamento (`net/sched/sch_cake.c?h=v6.12:L1301-1314`), não função da taxa contratada (e diverge de `ensure_sqm_section` `L1194` que grava `44` fixo).
- **Sugestão (Nota < S):** Suportar flag opcional `no_commit` (ou deixar commit ao chamador transacional), remover chamada redundante `L1275` (bastando criar a seção se ausente) e isolar `ARK_ROOT` (`L2-P1-209`).
  - **Antes (`sqm.sh:L1258, L1275, L1318`):**
    ```sh
    	[ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ] || return 0
    	...
    	ensure_sqm_section "$sqm_sec" "$sqm_dev"
    	...
    	ensure_sqm_section "$sqm_sec" "$sqm_dev"
    	uci commit sqm 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    	local _sqm_cfg="${ARK_ROOT:-}/etc/config/sqm"
    	[ -f "$_sqm_cfg" ] || return 0
    	...
    	uci -q get "sqm.${sqm_sec}" >/dev/null 2>&1 || uci -q set "sqm.${sqm_sec}=queue"
    	...
    	ensure_sqm_section "$sqm_sec" "$sqm_dev"
    	[ "${3:-commit}" = "no_commit" ] || uci commit sqm 2>/dev/null || true
    ```
  - **Impacto:** Elimina commit parcial no `sqm-toggle`, corta pela metade os forks de `ensure_sqm_section` e respeita isolamento de sandbox.

### `ark_wan_plan_sync_from_sqm()` (`root/usr/lib/ark/modules/sqm.sh:L1321-L1343`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza de volta `network.<iface>.ark_plan_{dl,ul}_kbps` (commitando `network`) e grava `sqm.<sec>.ark_margin_mode` em staging UCI (sem commitar `sqm`).
- **Contrato / forma correta de chamar:** `$1=sqm_sec` (default `wan1`), `$2=plan_dl`, `$3=plan_ul`, `$4=margin_mode`. **Requer que o chamador execute `uci commit sqm` DEPOIS** caso `$4` seja passado!
- **Chamadores reais e ordem:**
  - Correto (antes de `uci commit sqm`): `sqm.sh:L2579` (`sqm-save-v2` loop `plan=`).
  - **Chamadores COM BUG DE ORDEM (`L2-P1-210`):** `sqm.sh:L2597` (`sqm-save-v2` backfill legado, chamado **após** `uci commit sqm` em `L2583`!) e `sqm.sh:L2689` (`sqm-save` backfill legado, chamado **após** `uci commit sqm` em `L2675`!) — deixam `sqm.<sec>.ark_margin_mode=exact` preso sem commit em `/tmp/.uci/sqm`!
  - Outros chamadores: `network.sh:L2315`, `ezsetup.sh:L1757`.
- **Auditoria de engenharia (`L2-P1-210`, `L2-P1-212`):** Assimetria de commit (`uci commit network` dentro, mas `sqm` sem commit) armou o bug em `L2597`/`L2689`; além disso `L1338` vaza para `/etc/config/sqm` do host quando `ARK_ROOT` está definido.
- **Confronto com upstream:** Lógica UCI interna do ARK Router.
- **Sugestão (Nota < S):** Corrigir isolamento `ARK_ROOT` em `L1338` e commitar `sqm` explicitamente nos chamadores `L2597`/`L2689` (ou receber flag `commit_sqm`) (`L2-P1-210`).
  - **Antes (`sqm.sh:L1338-L1342`):**
    ```sh
    	if { [ -f "${ARK_ROOT}/etc/config/sqm" ] || [ -f /etc/config/sqm ]; } && uci -q get "sqm.${sqm_sec}" >/dev/null 2>&1; then
    		if ark_valid_margin_mode "$margin_mode"; then
    			uci -q set "sqm.${sqm_sec}.ark_margin_mode=${margin_mode}"
    		fi
    	fi
    ```
  - **Depois:**
    ```sh
    	if [ -f "${ARK_ROOT:-}/etc/config/sqm" ] && uci -q get "sqm.${sqm_sec}" >/dev/null 2>&1; then
    		if ark_valid_margin_mode "$margin_mode"; then
    			uci -q set "sqm.${sqm_sec}.ark_margin_mode=${margin_mode}"
    			[ "${5:-}" = "commit_sqm" ] && uci commit sqm 2>/dev/null || true
    		fi
    	fi
    ```
  - **Impacto:** Garante persistência determinística de `ark_margin_mode=exact` sem sujar `/tmp/.uci/sqm`.

### `apply_guest_tc_limit()` (`root/usr/lib/ark/modules/sqm.sh:L1345-L1371`) — Nota: C
- **O que faz e papel arquitetural:** Aplica limite de banda da rede visitante (`br-guest` via `guest_l3_device`) usando `tbf` no egress (download do visitante) e `u32` + `act_police` no ingress (upload do visitante).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `qos_equipe.guest.*` e `ubus` via `guest_l3_device()`. Exige `tc`, `sch_tbf`, `sch_ingress`, `cls_u32`, `act_police`. Imprime `guest-limit-applied ...`; exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L2622` (`sqm-save-v2`), `L2703` (`sqm-save`), `wifi.sh:L904`, `ezsetup.sh:L1766` — todos ignorando retorno com `>/dev/null 2>&1 || true`.
- **Auditoria de engenharia & Confronto com upstream:**
  1. **BUG P0 — `police burst 64kbit` (8192 B) descarta 100% de pacotes GRO > 8 KiB em `br-guest` (`L2-P0-202`, `L1364, L1368` + `L1534`):**
     - Em `iproute2/lib/utils_math.c:L110-111` (`get_size`), `64kbit` é convertido para `64 * (1024 / 8) = 8192 bytes`.
     - Em `linux/net/sched/act_police.c?h=v6.12:L288-290` (`tcf_police_act`), `toks` é saturado em `p->tcfp_burst` (`psched_l2t_ns(rate, 8192)`) e subtrai `psched_l2t_ns(&p->rate, qdisc_pkt_len(skb))`.
     - Como `ark_sync_lan_selective_offload()` (`sqm.sh:L1531-1534`) força `gro on` e `gro_max_size 65536` em **todo `br-*`** (incluindo `br-guest`!), qualquer SKB coalescido por GRO acima de 8 KiB gera `toks < 0` mesmo com o balde 100% cheio e sofre **drop incondicional (`TC_ACT_SHOT`)**, travando o upload TCP de clientes visitantes!
  2. **BUG P1 — Bypass 2× de upload em clientes dual-stack (`L2-P1-207`, `L1364` vs `L1368`):** Instala dois filtros `u32` com duas instâncias *independentes* de `act_police` (`protocol ip` e `protocol ipv6`), cada uma com seu próprio balde de `${upload}kbit` — um visitante usando IPv4 + IPv6 simultaneamente consegue **2×** a banda de upload configurada! Além disso, `L1368` engole falhas do filtro IPv6 (`2>/dev/null || true`).
  3. **BUG P1 — `tbf` + `bfifo` tail-drop sem AQM e segmentação GSO forçada (`L2-P1-207`, `L1357`):** Em `linux/net/sched/sch_tbf.c?h=v6.12:L436`, `tbf` cria uma fila filha `bfifo` (FIFO tail-drop puro, sem FQ/CoDel -> bufferbloat intra-visitante quando 1 cliente satura `latency 50ms`), e em `sch_tbf.c:L246-249` qualquer GSO `> max_size` (`8192` B, enquanto `L1534` força `gso_max_size 65536`!) força `tbf_segment()` (`skb_gso_segment` em software) a cada pacote.
  4. **Segurança/Sandbox (`L2-P1-212`, `L2-P2-209`):** Não checa `[ -z "${ARK_ROOT:-}" ]` antes de executar `tc`; grava logs em caminhos fixos previsíveis `/tmp/ark-guest-tc-download.log` e `/tmp/ark-guest-tc-upload.log` (risco de symlink em `/tmp` e arquivos órfãos).
- **Sugestão (Nota < S):** Substituir `tbf` por `cake bandwidth "${download}kbit" besteffort dual-dsthost` (ou anexar `fq_codel` sob `tbf` com `burst 64kb`), usar um **único** policer compartilhado `protocol all` com `burst 128k` (acima de 64 KiB GRO) e guardar `ARK_ROOT` (`L2-P0-202`, `L2-P1-207`).
  - **Antes (`sqm.sh:L1356-L1369`):**
    ```sh
    	if [ "$download" -gt 0 ]; then
    		tc qdisc replace dev "$dev" root tbf rate "${download}kbit" burst 64kbit latency 50ms 2>/tmp/ark-guest-tc-download.log || {
    			cat /tmp/ark-guest-tc-download.log >&2
    			return 1
    		}
    	fi
    	if [ "$upload" -gt 0 ]; then
    		tc qdisc add dev "$dev" ingress 2>/dev/null || true
    		tc filter add dev "$dev" parent ffff: protocol ip u32 match ip src 0.0.0.0/0 police rate "${upload}kbit" burst 64kbit drop flowid :1 2>/tmp/ark-guest-tc-upload.log || {
    			cat /tmp/ark-guest-tc-upload.log >&2
    			return 1
    		}
    		tc filter add dev "$dev" parent ffff: protocol ipv6 u32 match u32 0 0 police rate "${upload}kbit" burst 64kbit drop flowid :1 2>/dev/null || true
    	fi
    ```
  - **Depois:**
    ```sh
    	[ -z "${ARK_ROOT:-}" ] || return 0
    	local tc_err
    	if [ "$download" -gt 0 ]; then
    		if ! tc_err="$(tc qdisc replace dev "$dev" root cake bandwidth "${download}kbit" besteffort dual-dsthost 2>&1)"; then
    			tc_err="$(tc qdisc replace dev "$dev" root tbf rate "${download}kbit" burst 64kb latency 50ms 2>&1)" || {
    				printf '%s\n' "$tc_err" >&2; return 1
    			}
    		fi
    	fi
    	if [ "$upload" -gt 0 ]; then
    		tc qdisc add dev "$dev" ingress 2>/dev/null || true
    		# Unico policer protocol all (evita bypass 2x IPv4+IPv6) com burst 128kb (> 64KiB GRO)
    		tc_err="$(tc filter add dev "$dev" parent ffff: protocol all prio 10 u32 match u32 0 0 police rate "${upload}kbit" burst 128kb drop flowid :1 2>&1)" || {
    			printf '%s\n' "$tc_err" >&2; return 1
    		}
    	fi
    ```
  - **Impacto:** Elimina perda de 100% de pacotes GRO > 8 KiB no upload visitante, fecha bypass 2× dual-stack, adiciona FQ/AQM no download visitante e elimina arquivos temporários fixos em `/tmp`.

### `ark_sqm_save_offload_state()` (`root/usr/lib/ark/modules/sqm.sh:L1373-L1425`) — Nota: A
- **O que faz e papel arquitetural:** Captura de forma idempotente e validada o estado original de `firewall.@defaults[0].flow_offloading{,_hw}` e QSDK ECM `front_end_{ipv4,ipv6}_stop` em `sqm.ark_offload_snapshot` (`config state`) antes que o SQM os desative.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `firewall` e `sqm`, e `/sys/kernel/debug/ecm/front_end_*_stop`. Commita `sqm` somente se criou/atualizou snapshot. Exit code `0` ou `1` (falha segura em snapshot corrompido).
- **Chamadores reais e ordem:** `sqm.sh:L1436, L1440` (`sync_sqm_flow_offload`).
- **Auditoria de engenharia:** **Implementação exemplar de preservação de estado e `AL-ARK-017`!**
  - Grava `sqm.ark_offload_snapshot.enabled=0` (`L1378, L1410`), garantindo compatibilidade com `tohojo/sqm-scripts/src/run-openwrt.sh:L47,L137`.
  - Grava `saved_ecm_{ipv4,ipv6}=__unset__` quando ausente (`L1386, L1418, L1421`) e preenche o valor real se o módulo ECM subir posteriormente antes da primeira escrita (`L1394-1403`).
  - Gate `ready=1` gravado por último (`L1423`) impede restauração sobre snapshot parcial.
  - Único detalhe menor: usa `uci -q` sem `-c "$ARK_ROOT/etc/config"` (depende de wrapper `uci` no `PATH` dos testes, enquanto `stop_file` usa `${ARK_ROOT:-}`).
- **Confronto com upstream:** `tohojo/sqm-scripts/src/run-openwrt.sh:L47,L137` confirmado diretamente: `config_foreach start_sqm_section` lê `enabled` de *toda* seção de `/etc/config/sqm` via `[ "$(config_get "$section" enabled)" -eq 1 ]`, exigindo `enabled='0'` na seção `config state 'ark_offload_snapshot'`.
- **Sugestão (Nota < S):** Alinhar o caminho UCI quando `ARK_ROOT` está definido (se não houver wrapper no `PATH`), preservando exatamente o contrato atual.
  - **Antes (`sqm.sh:L1375`):**
    ```sh
    	if [ "$(uci -q get sqm.ark_offload_snapshot)" = "state" ]; then
    ```
  - **Depois:** Usar wrapper/helper `_ark_sqm_uci` consistente em todo `sqm.sh` que passe `-c "$ARK_ROOT/etc/config"` quando `ARK_ROOT` estiver definido e `uci` for o binário real.
  - **Impacto:** Consistência de sandbox sem alterar a lógica já excelente do snapshot.

### `sync_sqm_flow_offload()` (`root/usr/lib/ark/modules/sqm.sh:L1427-L1502`) — Nota: C
- **O que faz e papel arquitetural:** Desativa SW/HW Flow Offloading (`fw4`/`fw3`) e QSDK ECM quando SQM está ativo (ou restaura do snapshot `sqm.ark_offload_snapshot` quando SQM desliga e não há `mwan3` multi-WAN, `user_disabled` ou limites por dispositivo), além de sincronizar LAN selective offload, hybrid flow offload e priority devices.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_LIB_DIR`, UCI `sqm`/`firewall`/`equipe_perf`/`equipe_devices`/`mwan3`. Pode recarregar `firewall` e mutar debugfs ECM. Exit code `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L815, L2127, L2620, L2701`; `ezsetup.sh:L951, L1775, L2362`; `network.sh:L1178`; `devices.sh:L1758, L1841`.
- **Auditoria de engenharia & Confronto com upstream:**
  1. **BUG P0 — `nft delete flowtable inet fw4 ft || return 1` falha com `-EBUSY` quando `@ft` ainda está referenciado (`L2-P0-205`, `L1469-1473`):**
     - Verificado em `linux/net/netfilter/nf_tables_api.c?h=v6.12:L8948-8951` (`nf_tables_delflowtable`):
       ```c
       if (flowtable->use > 0) {
           NL_SET_BAD_ATTR(extack, attr);
           return -EBUSY;
       }
       ```
     - Se `firewall.@defaults[0].flow_offloading` já estava `0` no UCI (ex.: editado sem reload -> `changed=0`, pulando `"$firewall_init" reload` em `L1465-1468`), o `inet fw4` ainda possui `flow add @ft` em `chain forward`. Nesse caso, `nft delete flowtable inet fw4 ft` retorna **`-EBUSY`**, e `|| return 1` **aborta a função inteira** antes de desativar QSDK ECM (`L1474-1490`), `ark_sync_lan_selective_offload` (`L1491`) e `ark_sync_hybrid_flow_offload` (`L1499`)!
  2. **BUG P1 — Perda permanente do snapshot `sqm.ark_offload_snapshot` e reativação indevida do QSDK ECM com `equipe_devices` ativo (`L2-P1-206`, `L1452, L1478, L1492-1495`):**
     - Quando SQM desliga (`sqm_active=0`), `user_disabled=0`, `saved=1` e existe limite por dispositivo em `equipe_devices` (`dl_kbps`/`ul_kbps` > 0):
       - `L1452` corretamente mantém `flow_offloading=0` (não restaura `saved_flow_offloading`);
       - **PORÉM `L1478` NÃO checa `equipe_devices`** — restaura `saved_ecm_ipv4/ipv6` (reativando bypass de hardware QSDK ECM sobre limites por dispositivo!);
       - **E PIOR: `L1492-1495` DELETA `sqm.ark_offload_snapshot`** mesmo sem ter restaurado `flow_offloading`! Diferente de `mwan_count >= 2` (`L1447`, que faz `return 0` preservando o snapshot), quando os limites por dispositivo forem removidos depois, o usuário perdeu para sempre o `saved_flow_offloading=1` original!
  3. **Pontos positivos:** `L1439` não inventa offload ligado sem snapshot prévio; `L1446-1447` preserva snapshot durante multi-WAN `mwan3`; `L1488-1490` executa `defunct_all` no ECM para derrubar fluxos já acelerados antes do SQM.
- **Sugestão (Nota < S):** Em `L1470-1472`, recarregar `fw4` se `flowtable ft` ainda existir (em vez de `nft delete flowtable` isolado com `-EBUSY`), e checar `dev_limits` antes de restaurar ECM e antes de deletar `sqm.ark_offload_snapshot` (`L2-P0-205`, `L2-P1-206`).
  - **Antes (`sqm.sh:L1452, L1469-L1473, L1478, L1492-L1495`):**
    ```sh
    	if [ "$sqm_active" = "1" ] && [ -z "${ARK_ROOT:-}" ] && is_fw4; then
    		if nft list flowtable inet fw4 ft >/dev/null 2>&1; then
    			nft delete flowtable inet fw4 ft 2>/dev/null || return 1
    		fi
    	fi
    	...
    		if [ "$sqm_active" = "0" ] && [ "$user_disabled" = "0" ]; then
    			target="$(uci -q get "sqm.ark_offload_snapshot.saved_ecm_$opt")"
    		fi
    	...
    	elif [ "$saved" = "1" ]; then
    		uci -q delete sqm.ark_offload_snapshot || return 1
    		uci commit sqm || return 1
    	fi
    ```
  - **Depois:**
    ```sh
    	local dev_limits=0
    	uci -q show equipe_devices 2>/dev/null | grep -Eq "\.(dl_kbps|ul_kbps)='[1-9]" && dev_limits=1
    	# Em L1452 e L1478, exigir [ "$dev_limits" = "0" ]
    	if [ "$sqm_active" = "1" ] && [ -z "${ARK_ROOT:-}" ] && is_fw4; then
    		if nft list flowtable inet fw4 ft >/dev/null 2>&1; then
    			"$firewall_init" reload >/dev/null 2>&1 || return 1
    			if nft list flowtable inet fw4 ft >/dev/null 2>&1; then
    				nft delete flowtable inet fw4 ft 2>/dev/null || return 1
    			fi
    		fi
    	fi
    	...
    	elif [ "$saved" = "1" ] && { [ "$user_disabled" = "1" ] || [ "$dev_limits" = "0" ]; }; then
    		uci -q delete sqm.ark_offload_snapshot || return 1
    		uci commit sqm || return 1
    	fi
    ```
  - **Impacto:** Elimina falha `-EBUSY` no `fw4`, impede bypass ECM sobre limites por dispositivo e preserva `sqm.ark_offload_snapshot` até que todas as restrições cessem.

### `ark_sqm_purge_dev_runtime()` (`root/usr/lib/ark/modules/sqm.sh:L1504-L1521`) — Nota: B
- **O que faz e papel arquitetural:** Limpa qdiscs `root`/`ingress` de uma interface WAN antiga/desativada, derruba/remove `ifb4$dev` e restaura GRO/GSO/TSO e caps 64 KiB na interface física.
- **Contrato / forma correta de chamar:** `$1=dev`. No-op em sandbox (`[ -z "${ARK_ROOT:-}" ] || return 0`). Sempre retorna `0`.
- **Chamadores reais e ordem:** `network.sh:L715-717, L727, L793-795, L1169, L1171` (ao converter WAN para LAN ou trocar interface WAN).
- **Auditoria de engenharia (`L2-P1-205`):** Seguro em sandbox, POSIX limpo. Porém `L1517` força `ethtool -K "$dev" gro on gso on tso on` e `L1518` fixa `65536 65536 1000` sem consultar estado prévio ou perfil de hardware (`ark_hw_apply_iface_latency`): em NICs onde o driver ou usuário mantinha `tso off` por errata de silício (ou quando outro SQM ainda requer perfil específico), forçar `tso on` viola preservação de estado.
- **Confronto com upstream:** `tc qdisc del dev "$dev" ingress` limpa automaticamente os filtros `parent ffff:` associados (`net/sched/sch_ingress.c`), e `ip link del dev "ifb4${dev}"` destrói o IFB órfão corretamente.
- **Sugestão (Nota < S):** Delegar a restauração de offload/caps para `ark_hw_apply_iface_latency "$dev"` (evitando forçar `tso on` arbitrariamente).
  - **Antes (`sqm.sh:L1516-L1519`):**
    ```sh
    	if [ -d "/sys/class/net/${dev}" ]; then
    		command -v ethtool >/dev/null 2>&1 && ethtool -K "$dev" gro on gso on tso on 2>/dev/null || true
    		ark_sqm_apply_link_caps "$dev" 65536 65536 1000
    	fi
    ```
  - **Depois:**
    ```sh
    	if [ -d "/sys/class/net/${dev}" ]; then
    		if command -v ark_hw_apply_iface_latency >/dev/null 2>&1; then
    			ark_hw_apply_iface_latency "$dev"
    		else
    			ark_sqm_apply_link_caps "$dev" 65536 65536 1000
    		fi
    	fi
    ```
  - **Impacto:** Respeita o perfil de latência/hardware da placa sem ativar `tso on` em drivers incompatíveis.

### `ark_sync_lan_selective_offload()` (`root/usr/lib/ark/modules/sqm.sh:L1523-L1552`) — Nota: C
- **O que faz e papel arquitetural:** Com SQM ativo na WAN, reabilita GRO/GSO/TSO 64 KiB em bridges (`br-*`), APs `phy*` e portas físicas escravizadas (`master`), desabilita pause frames e instala `fq_codel` nas portas físicas LAN.
- **Contrato / forma correta de chamar:** Sem argumentos. No-op em sandbox (`[ -z "${ARK_ROOT:-}" ] || return 0`). Lê `/sys/class/net/*` e chama `ark_sqm_owns_device()` (`common.sh:L942`). Retorna `0`.
- **Chamadores reais e ordem:** `sqm.sh:L1491` (`sync_sqm_flow_offload`), `network.sh:L722, L796, L1173`, `root/etc/init.d/ark-hardware-tune:L418`.
- **Auditoria de engenharia & Confronto com upstream:**
  1. **BUG P0 — Destrói `qdisc mq` multi-fila em NICs LAN físicas (`L2-P0-204`, `L1547`):**
     - `tc qdisc replace dev "$br_name" root fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn` substitui a qdisc **raiz** `mq` (criada pelo kernel/hw-tune em NICs com múltiplas TXQs `tx-1+`, como Intel `igc`/`ixgbe`, `mvpp2`, `mtk_soc_eth` ou RTL8125/2.5G) por uma única instância `fq_codel` raiz! Isso serializa todas as filas TX por trás de **um único spinlock de qdisc**, contradizendo `ark-hardware-tune:L395-399` e `sqm.sh:L490-494` (que preservam `mq` e trocam apenas `parent 1:${subq}`).
  2. **BUG P0 — Causa quebra de upload na rede visitante `br-guest` (`L2-P0-202`, `L1531-1534`):**
     - O glob `br-*` casa **`br-guest`**, forçando `gro on` e `gro_max_size 65536` + `gso_max_size 65536`! Isso colide frontalmente com `apply_guest_tc_limit()` (`L1357, L1364, L1368`), cujo `police burst 64kbit` (8192 B) passa a descartar 100% dos pacotes GRO > 8 KiB (`act_police.c:L288-290`).
  3. **BUG P1 — `ethtool -K` / `gro_max_size` inefetivos em `phy*` e `ethtool -A off` / `tso on` sem preservação de estado (`L2-P1-205`, `L1533-1534, L1544, L1546`):** Em interfaces `mac80211` (`phy0-ap0`), o driver usa `IFF_NO_QUEUE` + FQ-CoDel/AQL interno (`net/mac80211/tx.c`), onde `ethtool -K tso on` e `txqueuelen 1000` não se aplicam; e `[ -e "$br_dev/master" ]` (`L1541`) casa qualquer dispositivo escravo (ex.: `bond0` WAN), não apenas escravos de `br-lan` (verifique `readlink "$br_dev/master"`!).
- **Sugestão (Nota < S):** Preservar `qdisc mq` em NICs multi-fila (substituindo apenas `parent 1:N`), restringir escravos físicos aos membros de `br-lan` (via `readlink "$br_dev/master"`), e não elevar `gro_max_size` em `br-guest` se `qos_equipe.guest.enabled=1` (`L2-P0-202`, `L2-P0-204`).
  - **Antes (`sqm.sh:L1541-L1548`):**
    ```sh
    				[ -e "$br_dev/master" ] || continue
    				command -v ark_sqm_owns_device >/dev/null 2>&1 && ark_sqm_owns_device "$br_name" && continue
    				seen="$seen$br_name "
    				command -v ethtool >/dev/null 2>&1 && ethtool -K "$br_name" gro on gso on tso on 2>/dev/null || true
    				ark_sqm_apply_link_caps "$br_name" 65536 65536 1000
    				command -v ethtool >/dev/null 2>&1 && ethtool -A "$br_name" autoneg off rx off tx off 2>/dev/null || true
    				tc qdisc replace dev "$br_name" root fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    				[ -L "$br_dev/master" ] || continue
    				case "$(basename "$(readlink "$br_dev/master" 2>/dev/null || true)")" in
    					br-lan) ;;
    					*) continue ;;
    				esac
    				command -v ark_sqm_owns_device >/dev/null 2>&1 && ark_sqm_owns_device "$br_name" && continue
    				seen="$seen$br_name "
    				command -v ethtool >/dev/null 2>&1 && ethtool -K "$br_name" gro on gso on 2>/dev/null || true
    				ark_sqm_apply_link_caps "$br_name" 65536 65536 1000
    				if [ -d "$br_dev/queues/tx-1" ] && tc qdisc show dev "$br_name" 2>/dev/null | grep -q '^qdisc mq '; then
    					local _fq_p
    					for _fq_p in $(tc qdisc show dev "$br_name" 2>/dev/null | awk '/qdisc fq_codel/ {for(i=1;i<=NF;i++) if($i=="parent") print $(i+1)}'); do
    						tc qdisc replace dev "$br_name" parent "$_fq_p" fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn 2>/dev/null || true
    					done
    				else
    					tc qdisc replace dev "$br_name" root fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn 2>/dev/null || true
    				fi
    ```
  - **Impacto:** Mantém escalonamento multi-fila `mq` em NICs LAN 2.5G/10G, evita aplicar regras LAN a portas WAN em `bond`/`br-wan` e desacopla `br-guest`.

### `ark_sqm_autorate_toggle()` (`root/usr/lib/ark/modules/sqm.sh:L1554-L1572`) — Nota: B
- **O que faz e papel arquitetural:** Liga/desliga `equipe_dashboard.settings.sqm_autorate`; ao desligar (`0`), se existir estado runtime `ark_autorate_*.state`, restaura as taxas configuradas via `ark_sqm_restart_checked` + `ark_promote_cake_mq` e remove os arquivos de estado.
- **Contrato / forma correta de chamar:** `$1=state` (`0` ou `1`, default `0`). Requer `ark_mutation.lock`. Imprime `ok`. Exit code `0`, `1` ou `exit 2` (!).
- **Chamadores reais e ordem:** `sqm.sh:L2715` (`handle_sqm sqm-autorate-toggle`).
- **Auditoria de engenharia (`L2-P1-208`, `L2-P2-208`):**
  1. **`exit 2` dentro de função de biblioteca (`L1556`):** Deve ser `return 2` para não matar chamadores que dão `source sqm.sh`.
  2. **Recurso sem coletor real em produção (`L1591`):** Verificado com `rg -n 'sqm-autorate' root/ src/ tests/` — nenhum daemon, cron ou hotplug invoca `sqm-autorate-step` em runtime; ligar `sqm_autorate=1` grava apenas a flag UCI sem iniciar nenhum coletor de latência/carga.
  3. **Falha parcial no desligamento (`L1559` vs `L1565-1567`):** `equipe_dashboard` já foi commitado com `sqm_autorate=0` antes de `ark_sqm_restart_checked || return 1`; se o restart falhar, `ark_autorate_*.state` permanece (preservando o rastro de que as taxas não foram restauradas — bom comportamento defensivo!), mas `L1565` dispara restart mesmo se todas as filas SQM estiverem `enabled='0'`.
- **Confronto com upstream:** Alinhado à ideia de autorate externo (como `cake-autorate`), mas sem o loop de sondagem ICMP/OWD + medição de carga em `/sys/class/net/<dev>/statistics/{rx,tx}_bytes`.
- **Sugestão (Nota < S):** Trocar `exit 2` por `return 2` e só reiniciar `/etc/init.d/sqm` no toggle `0` se houver ao menos uma fila `sqm.*.enabled='1'`.
  - **Antes (`sqm.sh:L1556, L1565-L1566`):**
    ```sh
    	case "$state" in 0|1) ;; *) echo 'Estado Autorate invalido' >&2; exit 2 ;; esac
    	...
    			ark_sqm_restart_checked || return 1
    			ark_promote_cake_mq || return 1
    ```
  - **Depois:**
    ```sh
    	case "$state" in 0|1) ;; *) echo 'Estado Autorate invalido' >&2; return 2 ;; esac
    	...
    			if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
    				ark_sqm_restart_checked || return 1
    				ark_promote_cake_mq || return 1
    			fi
    ```
  - **Impacto:** Evita reinício desnecessário com SQM desligado e corrige `exit` em função de biblioteca.

### `ark_sqm_autorate_step()` (`root/usr/lib/ark/modules/sqm.sh:L1574-L1796`) — Nota: C
- **O que faz e papel arquitetural:** Executa um passo do controlador AIMD de taxa dinâmica (decremento `-12%` em atraso acima do limiar `15 ms` / `35 ms` Starlink, sondagem `+5%` sob carga `>= 70%` limpa, retorno elástico `+15%` sob carga `< 50%`, escudo anti-apagão L2 e histerese `confirm_ticks`), aplicando `tc qdisc change` (CAKE/`cake_mq`) ou `tc class change` (HFSC) e gravando `ark_autorate_<sec>.state`.
- **Contrato / forma correta de chamar:** Pares `load_pct=<0..100>` e `delay_ms=<0..60000>` obrigatórios; opcionais `loss_pct=<0..100>`, `blackout_sec=<0..60>`, `confirm_ticks=<1..5>`. Exige `equipe_dashboard.settings.sqm_autorate=1`. Imprime JSON em stdout; exit `0`, `1` (desligado) ou `2` (parâmetros inválidos).
- **Chamadores reais e ordem:** `sqm.sh:L2719` (`handle_sqm sqm-autorate-step`). Nenhum coletor/cron/daemon em `root/` ou `src/` o chama atualmente (apenas testes em `tests/test_hardware_tune.py` e `tests/test_sqm_reliability.py`).
- **Auditoria de engenharia & Confronto com upstream (`L2-P1-208`, `L2-P2-209`):**
  1. **Ponto positivo de sanitização (`L1592-1619`):** Rejeita amostras vazias, não-numéricas, zeros à esquerda (`0[0-9]*`) e inteiros gigantes (`????????*`) — validação rigorosa exemplar!
  2. **Cegueira direcional DL/UL (`L1662-1665`):** Atribui o mesmo `override_load` e `override_delay` simultaneamente para download e upload (`load_dl_pct=load_ul_pct`, `delay_dl_ms=delay_ul_ms`). Se apenas o upload congestionar (caso mais comum em links assimétricos), derruba **também** o download em `-12%` por tick sem necessidade! (No ecossistema `cake@lists.bufferbloat.net` / `cake-autorate`, carga e OWD são avaliados por direção.)
  3. **Corrupção de parâmetros HFSC e risco `m2=0` (`L1738-1747, L1755-1761`):**
     - `ark_hfsc_fqcodel.qos:L144-236, L285-288` constrói classes `1:10`/`1:20`/`1:30` com `rt_d` específico por perfil (`4ms` Starlink, `2ms` cabo, `1ms` fibra), `rt_pct` variável (`10%..30%`), piso `>= 64kbit` e respeito a `LINKLAYER=none`.
     - `ark_sqm_autorate_step` **sobrescreve** com valores fixos `d 1ms`, `40%/20%/70%/10%`, aplica `hfsc_scale=955/940` mesmo quando `linklayer=none` e **não impõe piso mínimo `>= 64kbit`**! Em taxas baixas (`eff_ul < 10`), `eff_ul * 10 / 100` trunca para **`0kbit`**; em `linux/net/sched/sch_hfsc.c?h=v6.12:L948-951`, quando `fsc->m1 == 0 && fsc->m2 == 0`, o kernel trata `fsc = NULL` e **silenciosamente mantém a curva antiga** na classe `1:30` acima do teto `1:1`!
  4. **Falso positivo silencioso em falhas `tc` (`L1744-1766`):** Todos os `tc class change` e `tc qdisc change` usam `2>/dev/null || true`, mas `L1770-1795` ainda gravam `cur_dl=$new_dl` / `cur_ul=$new_ul` no `$state_file` e retornam `"ok":true` mesmo se o kernel rejeitou a mudança!
  5. **Edge case `loss_pct=100` sem `blackout_sec` (`L1614, L1680`):** Se o chamador informar `loss_pct=100` sem passar `blackout_sec`, `L1614` atribui `override_blackout_sec="0"`, que satisfaz `[ "$override_blackout_sec" -le 3 ]` (`L1680`), tratando um apagão prolongado como micro-apagão curto (`hold_blackout`)!
  6. **Escrita não-atômica em `$state_file` (`L1781`) e perda de multi-WAN no JSON (`L1783-1795`):** `> "$state_file"` trunca o arquivo antes de preencher (corrida com `ark_sqm_autorate_status`), e em multi-WAN (`wan1`+`wan2`) apenas a última seção sobrevive em `out_*`.
  7. **Confronto com `sch_cake.c` / `cake_mq`:** `tc qdisc change dev ... root cake bandwidth "${new_ul}kbit"` (`L1751, L1765`) é válido e preserva os demais parâmetros em Linux `v6.6`/`v6.12` (`net/sched/sch_cake.c?h=v6.12:L2583-2585`) e no `cake_mq` do OpenWrt `25.12` (`700-04-v7.0-net-sched-sch_cake-Share-config-across-cake_mq-sub-q.patch:L283-305`, que implementa `cake_mq_change` propagando para todas as sub-qdiscs). Não usar `autorate-ingress` nativo do CAKE (`sch_cake.c:L1799`) é decisão tecnicamente coerente com `cake@lists.bufferbloat.net` para links variáveis com feedback de delay externo — falta apenas ligar o coletor real e separar DL/UL.
- **Sugestão (Nota < S):** Suportar parâmetros direcionais (`dl_load_pct`/`ul_load_pct`, `dl_delay_ms`/`ul_delay_ms`), exigir `blackout_sec >= 1` no escudo de apagão, impor piso `>= 64` no HFSC, verificar status do `tc` antes de avançar `cur_dl`/`cur_ul` e gravar `$state_file` via `mktemp`+`mv` (`L2-P1-208`).
  - **Antes (`sqm.sh:L1680, L1745-L1751, L1781`):**
    ```sh
    		if [ "$override_loss_pct" -eq 100 ] 2>/dev/null && [ "$override_blackout_sec" -le 3 ] 2>/dev/null; then
    			last_action="hold_blackout"
    ...
    					tc class change dev "$iface" parent 1:1 classid 1:30 hfsc ls m2 "$((eff_ul * 10 / 100))kbit" ul rate "${eff_ul}kbit" 2>/dev/null || true
    				else
    					qdisc_type="cake"
    					tc qdisc show dev "$iface" 2>/dev/null | grep -q "cake_mq" && qdisc_type="cake_mq"
    					tc qdisc change dev "$iface" root "$qdisc_type" bandwidth "${new_ul}kbit" 2>/dev/null || true
    				fi
    ...
    		} > "$state_file"
    ```
  - **Depois:**
    ```sh
    		if [ "$override_loss_pct" -eq 100 ] 2>/dev/null && [ "$override_blackout_sec" -ge 1 ] 2>/dev/null && [ "$override_blackout_sec" -le 3 ] 2>/dev/null; then
    			last_action="hold_blackout"
    ...
    					local _b_ul=$((eff_ul * 10 / 100)); [ "$_b_ul" -lt 64 ] && _b_ul=64
    					tc class change dev "$iface" parent 1:1 classid 1:30 hfsc ls m2 "${_b_ul}kbit" ul rate "${eff_ul}kbit" 2>/dev/null || new_ul="$cur_ul"
    				else
    					qdisc_type="cake"
    					tc qdisc show dev "$iface" 2>/dev/null | grep -q "cake_mq" && qdisc_type="cake_mq"
    					tc qdisc change dev "$iface" root "$qdisc_type" bandwidth "${new_ul}kbit" 2>/dev/null || new_ul="$cur_ul"
    				fi
    ...
    		} > "${state_file}.tmp.$$" && mv -f "${state_file}.tmp.$$" "$state_file"
    ```
  - **Impacto:** Elimina falso positivo quando `tc` falha, impede `m2=0` no `sch_hfsc.c`, fecha erro de `blackout_sec=0` e torna persistência de estado atômica.

### `ark_sqm_autorate_status()` (`root/usr/lib/ark/modules/sqm.sh:L1798-L1813`) — Nota: B
- **O que faz e papel arquitetural:** Lê `${ARK_ROOT:-}/tmp/ark_autorate_wan1.state` e imprime o status JSON do autorate (`enabled`, taxas atuais/base, última ação, delay, carga).
- **Contrato / forma correta de chamar:** Sem argumentos. Read-only (`*-status` está em `ark_is_readonly_action`, roda sem lock). Imprime 1 linha JSON em stdout. Exit code `0`.
- **Chamadores reais e ordem:** `sqm.sh:L2725` (`handle_sqm sqm-autorate-status`).
- **Auditoria de engenharia (`L2-P2-206`):**
  1. **Hardcode de `wan1` (`L1799`):** Ignora `ark_autorate_wan2.state` (ou qualquer seção que não seja `wan1`).
  2. **Fallback `|| echo` morto (`L1803-1809`):** `awk` sempre retorna exit code `0` mesmo quando nenhuma linha casa o padrão! Se `$state_file` estiver truncado (por escrita não-atômica em `L1781`) ou faltar alguma chave, `cur_dl`/`last_action` viram strings vazias `""` (e `printf '%d' ""` gera aviso ou `0`, enquanto `last_action` vira `""` em vez de `"idle"`).
  3. **7 forks de `awk` sobre o mesmo arquivo de 10 linhas** em vez de um único loop `while IFS='=' read -r k v` em shell puro (zero forks), além de `$last_action` sem `json_escape`.
- **Confronto com upstream:** Telemetria interna do ARK Router.
- **Sugestão (Nota < S):** Ler o arquivo em um único loop `read`, sanitizar inteiros/string com `json_escape` e aceitar seção opcional `$1` (default `wan1`) (`L2-P2-206`).
  - **Antes (`sqm.sh:L1802-L1812`):**
    ```sh
    	if [ -f "$state_file" ]; then
    		cur_dl="$(awk -F= '/^cur_dl=/{print $2}' "$state_file" 2>/dev/null || echo 0)"
    		...
    		last_action="$(awk -F= '/^last_action=/{print $2}' "$state_file" 2>/dev/null || echo idle)"
    		...
    	fi
    	printf '{"enabled":%s,"cur_dl_kbps":%d,"cur_ul_kbps":%d,"base_dl_kbps":%d,"base_ul_kbps":%d,"action":"%s","delay_ms":%d,"load_pct":%d}\n' \
    		"$(bool "$enabled")" "$cur_dl" "$cur_ul" "$base_dl" "$base_ul" "$last_action" "$delay_ms" "$load_pct"
    ```
  - **Depois:**
    ```sh
    	local k v
    	if [ -r "$state_file" ]; then
    		while IFS='=' read -r k v; do
    			case "$k" in
    				cur_dl) cur_dl="$v" ;; cur_ul) cur_ul="$v" ;;
    				base_dl) base_dl="$v" ;; base_ul) base_ul="$v" ;;
    				last_action) [ -n "$v" ] && last_action="$v" ;;
    				delay_ms) delay_ms="$v" ;; load_pct) load_pct="$v" ;;
    			esac
    		done < "$state_file"
    	fi
    	for k in cur_dl cur_ul base_dl base_ul delay_ms load_pct; do
    		eval "case \"\$$k\" in ''|*[!0-9]*) $k=0 ;; esac"
    	done
    	printf '{"enabled":%s,"cur_dl_kbps":%d,"cur_ul_kbps":%d,"base_dl_kbps":%d,"base_ul_kbps":%d,"action":"%s","delay_ms":%d,"load_pct":%d}\n' \
    		"$(bool "$enabled")" "$cur_dl" "$cur_ul" "$base_dl" "$base_ul" "$(json_escape "$last_action")" "$delay_ms" "$load_pct"
    ```
  - **Impacto:** Elimina 7 forks por consulta, garante JSON sempre válido mesmo sob arquivo truncado e previne erro em `printf %d`.

### `ark_sqm_verify_device()` (`root/usr/lib/ark/modules/sqm.sh:L1815-L1838`) — Nota: A
- **O que faz e papel arquitetural:** Verifica via `tc qdisc show` / `tc class show` se a qdisc raiz esperada (`(cake|cake_mq)` ou `hfsc`) e, no modo HFSC, as classes `1:{1,10,20,30}` e folhas `fq_codel` estão efetivamente instaladas no kernel.
- **Contrato / forma correta de chamar:** `$1=dev`, `$2=kind` (regex ERE de qdisc, ex.: `hfsc` ou `(cake|cake_mq)`). Requer `tc`. Mensagens de erro em stderr; exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L1856, L1863` (`ark_sqm_verify_queues`).
- **Auditoria de engenharia:** Implementação limpa e alinhada à política Zero Falso Positivo! Detalhe menor: para `hfsc`, não valida que o handle raiz é `1:` nem se os filtros `tc filter` (`ark_hfsc_apply_filters`) foram instalados — e dispara 7 processos `grep -Eq` sobre variáveis já em memória (aceitável em cold path).
- **Confronto com upstream:** Saída `tc qdisc show` (`qdisc cake 8001: root ...`, `qdisc cake_mq 8001: root ...`, `qdisc hfsc 1: root ...`, `qdisc fq_codel 110: parent 1:10 ...`) e `tc class show` (`class hfsc 1:1 ...`) conferem exatamente com `iproute2/tc/q_cake.c`, `q_hfsc.c`, `q_fq_codel.c` e `ark_hfsc_fqcodel.qos:L284-306`.
- **Sugestão (Nota < S):** No ramo `hfsc`, exigir `handle 1:` na raiz (`^qdisc hfsc 1: root`) para evitar falso positivo se existir `hfsc` com outro handle.
  - **Antes (`sqm.sh:L1818`):**
    ```sh
    	printf '%s\n' "$dump" | grep -Eq "^qdisc $kind .* root( |$)" || {
    ```
  - **Depois:**
    ```sh
    	local root_pat="^qdisc $kind .* root( |$)"
    	[ "$kind" = "hfsc" ] && root_pat='^qdisc hfsc 1: root( |$)'
    	printf '%s\n' "$dump" | grep -Eq "$root_pat" || {
    ```
  - **Impacto:** Garante aderência estrita ao handle `1:` usado por `ark_hfsc_fqcodel.qos` e `ark_sqm_autorate_step`.

### `ark_sqm_verify_queues()` (`root/usr/lib/ark/modules/sqm.sh:L1840-L1867`) — Nota: A
- **O que faz e papel arquitetural:** Percorre todas as filas `sqm.*=queue` habilitadas, verificando a qdisc egress (`upload > 0`) e o redirecionamento `mirred` + qdisc IFB ingress (`download > 0`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `sqm`, `${ARK_ROOT:-}/sys/class/net/$dev` e executa `tc`. Exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L1917` (`ark_sqm_restart_checked`, apenas quando `ARK_ROOT` está vazio).
- **Auditoria de engenharia:** Boa disciplina de verificação pós-restart! Dois detalhes menores: (1) em `L1851-1853`, pula interfaces `pppoe-*` ausentes (correto para PPPoE offline), mas falha e provoca rollback se uma `wan2` física/VLAN estiver com link down ou ainda não criada; (2) `L1842-1845` não passam `-c "$ARK_ROOT/etc/config"` ao `uci` embora `L1852` use `${ARK_ROOT:-}`.
- **Confronto com upstream:** `L1861` extrai o nome do IFB procurando `device` após `mirred` e removendo `)` — 100% aderente a `iproute2/tc/m_mirred.c:L297,L302` (`"(Egress Redirect to device %s)"`). `L1848` cobre tanto `cake` quanto `cake_mq` (`openwrt-25.12` `001-1-tc-cake-add-cake_mq-support.patch`).
- **Sugestão (Nota < S):** Validar `valid_net_device "$dev"` antes de chamar `tc` e ignorar dispositivos secundários `wan2+` ausentes em `/sys/class/net` (ou logar aviso explícito em vez de abortar `wan1`).
  - **Antes (`sqm.sh:L1851-L1853`):**
    ```sh
    		case "$dev" in
    			pppoe-*) [ -d "${ARK_ROOT:-}/sys/class/net/$dev" ] || continue ;;
    		esac
    ```
  - **Depois:**
    ```sh
    		valid_net_device "$dev" || { echo "Dispositivo SQM invalido: $dev" >&2; return 1; }
    		case "$dev" in
    			pppoe-*|*.*) [ -d "${ARK_ROOT:-}/sys/class/net/$dev" ] || continue ;;
    		esac
    ```
  - **Impacto:** Evita rollback indevido quando uma VLAN WAN secundária ainda não subiu e impede passagem de nome de dispositivo malformado ao `tc`.

### `ark_sqm_sync_memory_limits()` (`root/usr/lib/ark/modules/sqm.sh:L1869-L1897`) — Nota: A
- **O que faz e papel arquitetural:** Garante `sqm.ark_offload_snapshot.enabled=0` (`AL-ARK-017`) e sincroniza exatamente um `memlimit <valor>` (via `ark_cake_memlimit`) em `eqdisc_opts` e `iqdisc_opts` de todas as filas `cake` habilitadas.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê/escreve UCI `sqm` e commita apenas se `changed=1`. Exit code `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L1914` (`ark_sqm_restart_checked`).
- **Auditoria de engenharia (`L2-P2-207`):**
  - **Respeita `AL-ARK-017`** em `L1871-1874` (autocura `sqm.ark_offload_snapshot.enabled=0`).
  - **Detalhe 1 (`L1878-1879`):** Exige `[ "$engine" = "cake" ]` — pula seções `cake` legadas/stock que têm `qdisc=cake` + `script=layer_cake.qos` mas ainda não receberam `ark_engine='cake'`!
  - **Detalhe 2 (`L1889`):** `sed -E 's/(^|[[:space:]])memlimit[[:space:]]+[^[:space:]]+//g; s/[[:space:]]+$//'` deixa um espaço inicial quando `memlimit` é o primeiro token seguido de outras opções (ex.: `"memlimit 16M diffserv4"` -> `" diffserv4 memlimit 32M"`).
- **Confronto com upstream:** `memlimit` corresponde a `TCA_CAKE_MEMORY` em `iproute2/tc/q_cake.c:L329-335` e `net/sched/sch_cake.c?h=v6.12:L2538-2539,L2662-2664` (`get_size` aceita sufixos `M`/`K` gerados por `qos-resources.sh:L150-152`).
- **Sugestão (Nota < S):** Tratar `ark_engine` vazio como `cake` quando `script` é `layer_cake.qos`/`piece_of_cake.qos`, e limpar espaços iniciais em `L1889` (`L2-P2-207`).
  - **Antes (`sqm.sh:L1878-L1881, L1889`):**
    ```sh
    		engine="$(uci -q get "sqm.$sec.ark_engine" || true)"
    		[ "$engine" = "cake" ] || continue
    		script="$(uci -q get "sqm.$sec.script" || true)"
    		case "$script" in layer_cake.qos|piece_of_cake.qos) ;; *) continue ;; esac
    		...
    			updated="$(printf '%s' "$current" | sed -E 's/(^|[[:space:]])memlimit[[:space:]]+[^[:space:]]+//g; s/[[:space:]]+$//')"
    ```
  - **Depois:**
    ```sh
    		engine="$(uci -q get "sqm.$sec.ark_engine" || true)"
    		[ -z "$engine" ] || [ "$engine" = "cake" ] || continue
    		script="$(uci -q get "sqm.$sec.script" || true)"
    		case "$script" in layer_cake.qos|piece_of_cake.qos) ;; *) continue ;; esac
    		...
    			updated="$(printf '%s' "$current" | sed -E 's/(^|[[:space:]])memlimit[[:space:]]+[^[:space:]]+//g; s/^[[:space:]]+//; s/[[:space:]]+$//')"
    ```
  - **Impacto:** Cobre seções `sqm` legadas sem `ark_engine` e mantém `eqdisc_opts`/`iqdisc_opts` limpas.

### `get_sqm_resource_plan()` (`root/usr/lib/ark/modules/sqm.sh:L1899-L1911`) — Nota: A
- **O que faz e papel arquitetural:** Exporta em JSON o plano determinístico de orçamento de memória QoS (RAM total, teto QoS, unidades de shaper, `cake_memlimit`, partições HFSC `rt`/`be`/`bulk`, presença de `act_ctinfo` e candidato `cake_mq`).
- **Contrato / forma correta de chamar:** Sem argumentos. Read-only (`sqm-resource-plan` está em `ark_is_readonly_action`, sem lock). Lê `ARK_ROOT`, `ARK_LIB_DIR`. Imprime JSON em stdout; exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L2722` (`handle_sqm sqm-resource-plan`).
- **Auditoria de engenharia (`L2-P2-210`):** Excelente honestidade de telemetria (`"capacity_measured":false,"capabilities_validated":false` — zero falso positivo!). Minor: `L1905` e `L1909-1910` chamam separadamente `ark_qos_direction_budget_bytes`, `ark_qos_memory_kb`, `ark_qos_total_budget_kb`, `ark_qos_shaper_units` e `ark_qos_cake_memlimit` (que recomputa `ark_qos_direction_budget_bytes` -> `ark_qos_shaper_units` -> `uci show sqm` + `ark_qos_mq_candidate` mais uma vez), multiplicando forks e criando pequena janela TOCTOU já que roda sem lock.
- **Confronto com upstream:** Orçamentos `mem_rt = bytes/4`, `mem_turbo = bytes/2`, `mem_bulk = bytes/4` espelham fielmente `ark_hfsc_fqcodel.qos:L132-133,L306` e `sch_fq_codel.c?h=v6.12:L439-441` (`TCA_FQ_CODEL_MEMORY_LIMIT`, teto 2 GiB).
- **Sugestão (Nota < S):** Calcular `mem_kb`, `total_kb`, `units`, `bytes` e derivar `memlimit` localmente uma única vez.
  - **Antes (`sqm.sh:L1905-L1910`):**
    ```sh
    	bytes="$(ark_qos_direction_budget_bytes)" || return 1
    	ark_qos_module_present act_ctinfo && ctinfo=1
    	ark_qos_mq_candidate && mq=1
    	printf '...'\
    		"$cores" "$(ark_qos_memory_kb)" "$(ark_qos_total_budget_kb)" "$(ark_qos_shaper_units)" \
    		"$bytes" "$(ark_qos_cake_memlimit)" ...
    ```
  - **Depois:**
    ```sh
    	local mem_kb total_kb units mlim
    	mem_kb="$(ark_qos_memory_kb)"
    	total_kb="$(ark_qos_total_budget_kb)"
    	units="$(ark_qos_shaper_units)"
    	bytes=$(( (total_kb / units) * 1024 ))
    	[ "$bytes" -gt 0 ] || return 1
    	if [ "$((bytes % 1048576))" -eq 0 ]; then mlim="$((bytes / 1048576))M"; else mlim="$((bytes / 1024))K"; fi
    	ark_qos_module_present act_ctinfo && ctinfo=1
    	ark_qos_mq_candidate && mq=1
    	printf '...' "$cores" "$mem_kb" "$total_kb" "$units" "$bytes" "$mlim" ...
    ```
  - **Impacto:** Reduz ~70% dos subshells/forks e garante consistência interna entre `units`, `bytes` e `cake_memlimit`.

### `ark_sqm_restart_checked()` (`root/usr/lib/ark/modules/sqm.sh:L1913-L1918`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza `memlimit`, reinicia `/etc/init.d/sqm` e (fora de `ARK_ROOT`) valida as qdiscs instaladas via `ark_sqm_verify_queues()`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `ark_mutation.lock`. Exit code `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L814, L1565, L1941, L1959, L1991, L2008, L2102, L2225, L2608, L2700`.
- **Auditoria de engenharia:** Concisa, limpa e garante pós-verificação real do `tc` (zero falso positivo). Observação arquitetural: todos os chamadores executam `ark_sqm_restart_checked` *antes* de `ark_promote_cake_mq`, então a pós-verificação valida o estado base do `/etc/init.d/sqm` (CAKE mono-fila), mas não re-verifica após a substituição para `cake_mq` ou após `ark_apply_ingress_voice_tin_filters`.
- **Confronto com upstream:** `/etc/init.d/sqm restart` invoca `sqm-scripts` `stop` e `start` com lock `LOCKDIR="${SQM_STATE_DIR}/sqm-run.lock"` (`run-openwrt.sh:L17,L98-123`).
- **Sugestão (Nota < S):** Manter enxuta como está e chamar `ark_sqm_verify_queues` também após `ark_promote_cake_mq` nos fluxos críticos (ou aceitar flag opcional `--with-promote`).
  - **Antes (`sqm.sh:L1913-L1918`):** Apenas verifica antes de `ark_promote_cake_mq`.
  - **Depois:** Nos chamadores (`L2128, L2621`), após `ark_promote_cake_mq`, revalidar `[ -n "${ARK_ROOT:-}" ] || ark_sqm_verify_queues` quando SQM está ativo.
  - **Impacto:** Fecha lacuna de verificação caso `ark_promote_cake_mq` deixe qdisc/filtro corrompido.

### `ark_sqm_select_engine()` (`root/usr/lib/ark/modules/sqm.sh:L1920-L1967`) — Nota: B
- **O que faz e papel arquitetural:** Alterna atomicamente o motor SQM (`cake` <-> `hfsc_fq_codel`) em todas as WANs ativas, com backup em `mktemp -d` e rollback completo em caso de falha na validação ou restart.
- **Contrato / forma correta de chamar:** `$1=engine` (`cake`|`hfsc_fq_codel`, pré-validado por `handle_sqm`). Requer `ark_mutation.lock` e `/etc/config/sqm` existente. Imprime `ok`; exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L2134` (`handle_sqm sqm-engine-select`).
- **Auditoria de engenharia (`L2-P1-214`):**
  1. **Rollback suja flash em `equipe_dashboard` (`L1953-1958`):** `equipe_dashboard` só é commitado em `L1944` (quando `failed=0`). No rollback (`L1946`), em vez de um simples `uci -q revert equipe_dashboard`, o código faz `uci delete`/`set` + **`uci commit equipe_dashboard`**, podendo commitar alterações staged não relacionadas ou persistir uma seção vazia `config dashboard 'settings'`!
  2. **Restart espúrio no rollback com SQM desligado (`L1959`):** `L1940` só reinicia SQM quando `sqm.*.enabled='1'`, mas no rollback `L1959` chama `ark_sqm_restart_checked` incondicionalmente mesmo com SQM desativado!
  3. **Backup descartado antes de `ark_promote_cake_mq` (`L1964-1965`):** Remove `$stage` em `L1964` antes de `ark_promote_cake_mq || return 1`, e `cp "$stage/sqm" "${ARK_ROOT:-}/etc/config/sqm"` (`L1949`) é sobrescrita não-atômica (diferente de staging no mesmo filesystem + `mv`).
- **Confronto com upstream:** Boa prática de nunca tentar restaurar via dumps de `tc` e sim reconstruir via `/etc/init.d/sqm restart`.
- **Sugestão (Nota < S):** Usar `uci -q revert equipe_dashboard` no rollback e condicionar `L1959` a `sqm` habilitado (`L2-P1-214`).
  - **Antes (`sqm.sh:L1953-L1959`):**
    ```sh
    		if [ "$old_engine" = "__unset__" ]; then
    			uci -q delete equipe_dashboard.settings.sqm_engine 2>/dev/null || true
    		else
    			uci -q set "equipe_dashboard.settings.sqm_engine=$old_engine" || return 1
    		fi
    		uci commit equipe_dashboard || return 1
    		ark_sqm_restart_checked >/dev/null 2>&1 || echo 'Falha tambem ao reconstruir o motor SQM anterior' >&2
    ```
  - **Depois:**
    ```sh
    		uci -q revert equipe_dashboard 2>/dev/null || true
    		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
    			ark_sqm_restart_checked >/dev/null 2>&1 || echo 'Falha tambem ao reconstruir o motor SQM anterior' >&2
    		fi
    ```
  - **Impacto:** Evita escrita desnecessária em flash no rollback e impede restart de SQM desligado.

### `ark_sqm_set_cake_ingress_mode()` (`root/usr/lib/ark/modules/sqm.sh:L1969-L2016`) — Nota: B
- **O que faz e papel arquitetural:** Alterna `cake_ingress_mode` (`auto`|`turbo`|`full`) globalmente e em todas as WANs ativas, regerando `iqdisc_opts` via `ensure_sqm_section` com backup/rollback em `mktemp -d`.
- **Contrato / forma correta de chamar:** `$1=mode` (`auto`|`turbo`|`full`, pré-validado em `L2137`). Requer `ark_mutation.lock`. Imprime `ok`; exit `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L2139` (`handle_sqm sqm-cake-ingress-mode`).
- **Auditoria de engenharia (`L2-P1-213`, `L2-P1-214`):**
  1. **No-op silencioso quando `squash_ingress='0'` (`L1985` -> `L1107`):** `L1985` delega a atualização de `iqdisc_opts` para `ensure_sqm_section()`, mas `ensure_sqm_section` (`L1107`) pula completamente a atualização se `sqm.<sec>.squash_ingress` for `'0'`. O comando retorna `ok` e reinicia o SQM, **sem ter trocado `diffserv4`/`besteffort` em `iqdisc_opts`**!
  2. **Mesmos 3 defeitos de rollback de `ark_sqm_select_engine()` (`L2002-2009, L2013-2014`):** `uci commit equipe_dashboard` no rollback em vez de `uci revert`; `ark_sqm_restart_checked` incondicional mesmo com SQM desligado; remoção de `$stage` antes de `ark_promote_cake_mq`.
  3. **Duplicação estrutural:** ~45 linhas idênticas a `ark_sqm_select_engine()`.
- **Confronto com upstream:** `cake_ingress_mode` depende de `ensure_sqm_section` emitir `nonat` em `turbo` (`L2-P0-201`) para realmente desativar NAT lookup em `sch_cake.c:L648`.
- **Sugestão (Nota < S):** Usar `uci -q revert equipe_dashboard`, condicionar restart no rollback a SQM ativo, e garantir que `ensure_sqm_section` atualize `diffserv4`/`besteffort` independentemente de `squash_ingress` quando `cake_ingress_mode` mudar (`L2-P1-213`, `L2-P1-214`).
  - **Antes (`sqm.sh:L2002-L2008`):**
    ```sh
    		if [ "$old_mode" = "__unset__" ]; then
    			uci -q delete equipe_dashboard.settings.cake_ingress_mode 2>/dev/null || true
    		else
    			uci -q set "equipe_dashboard.settings.cake_ingress_mode=$old_mode" || return 1
    		fi
    		uci commit equipe_dashboard || return 1
    		ark_sqm_restart_checked >/dev/null 2>&1 || echo 'Falha tambem ao reconstruir modo Ingress anterior' >&2
    ```
  - **Depois:**
    ```sh
    		uci -q revert equipe_dashboard 2>/dev/null || true
    		if uci -q show sqm 2>/dev/null | grep -q "\.enabled='1'"; then
    			ark_sqm_restart_checked >/dev/null 2>&1 || echo 'Falha tambem ao reconstruir modo Ingress anterior' >&2
    		fi
    ```
  - **Impacto:** Rollback limpo sem escrita em flash e sem reinício indevido quando SQM está desativado.

### `ark_sqm_disable_stale_queues()` (`root/usr/lib/ark/modules/sqm.sh:L2018-L2026`) — Nota: A
- **O que faz e papel arquitetural:** Desabilita (`enabled=0`) qualquer seção `sqm.*=queue` que não pertença à lista de seções ativas passada em `$1`.
- **Contrato / forma correta de chamar:** `$1=active_sections` (nomes separados por espaço; `' '` desabilita todas). Não executa `uci commit`.
- **Chamadores reais e ordem:** `sqm.sh:L2083, L2085` (`handle_sqm sqm-toggle`). Note que `sqm-save-v2` (`L2378`) **deveria** chamá-la em vez de reimplementar um filtro restrito a `wan[0-9]*` (`L2-P2-208`).
- **Auditoria de engenharia:** POSIX limpo; filtra `=queue$` corretamente, preservando `config state 'ark_offload_snapshot'` (`AL-ARK-017`). Minor: não verifica exit code de `uci set` e não passa `-c "$ARK_ROOT/etc/config"`.
- **Confronto com upstream:** Evita que a seção default `config queue 'eth1'` do pacote `sqm-scripts` continue ativa sobre uma porta LAN após remapeamento.
- **Sugestão (Nota < S):** Propagar falha de `uci set` com `|| return 1` e reutilizá-la em `sqm-save-v2` (`L2378`).
  - **Antes (`sqm.sh:L2023`):**
    ```sh
    			*) uci -q set "sqm.$existing_section.enabled=0" ;;
    ```
  - **Depois:**
    ```sh
    			*) uci -q set "sqm.$existing_section.enabled=0" || return 1 ;;
    ```
  - **Impacto:** Detecta erro de escrita em staging UCI e unifica desativação de filas legadas.

### `ark_sqm_sync_feature_state()` (`root/usr/lib/ark/modules/sqm.sh:L2028-L2036`) — Nota: A
- **O que faz e papel arquitetural:** Persiste `equipe_dashboard.sqm.enabled` e `user_disabled=$((1 - desired))` no UCI e invalida o cache `ark-features.cache`.
- **Contrato / forma correta de chamar:** `$1=desired` (`0` ou `1`). Commita `equipe_dashboard`. Exit code `0` ou `1`.
- **Chamadores reais e ordem:** `sqm.sh:L812, L2095, L2607, L2616, L2696, L2698`; `ezsetup.sh:L323`. Em todos os fluxos de ativação, é chamada **antes** de subir `/etc/init.d/sqm`, respeitando `AL-ARK-021`!
- **Auditoria de engenharia (`L2-P1-212`):** POSIX limpo e excelente propagação de erros `|| return 1`. Único bug menor: `L2035` executa `rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache` — sempre deleta `/tmp/ark-features.cache` do **host** mesmo quando rodando em sandbox `ARK_ROOT`!
- **Confronto com upstream:** Controle de estado de feature próprio do ARK Router (`AL-ARK-021`).
- **Sugestão (Nota < S):** Deletar apenas `"${ARK_ROOT:-}/tmp/ark-features.cache"` (que já resolve para `/tmp/ark-features.cache` quando `ARK_ROOT` é vazio).
  - **Antes (`sqm.sh:L2035`):**
    ```sh
    	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" /tmp/ark-features.cache 2>/dev/null || true
    ```
  - **Depois:**
    ```sh
    	rm -f "${ARK_ROOT:-}/tmp/ark-features.cache" 2>/dev/null || true
    ```
  - **Impacto:** Fecha vazamento de sandbox sobre `/tmp/ark-features.cache` do host.

### `handle_sqm()` (`root/usr/lib/ark/modules/sqm.sh:L2038-L2728`) — Nota: C
- **O que faz e papel arquitetural:** Despachante principal (691 linhas) dos 15 comandos CLI/RPC do subsistema SQM (`sqm-toggle`, `sqm-engine-select`, `sqm-cake-ingress-mode`, `irqbalance-toggle`, `sqm-waveform-aplus`, `sqm-gaming-ports`, `sqm-packet-steering`, `sqm-save-v2`, `sqm-save`, `system-hardware-sqm-audit`, `sqm-apply-upload-only`, `sqm-autorate-toggle`, `sqm-autorate-step`, `sqm-resource-plan`, `sqm-autorate-status`).
- **Contrato / forma correta de chamar:** `$1=action`, `$2...=args`. Invocado sob `ark_mutation.lock` por `equipe-dashboard-control` (exceto ações read-only `system-hardware-sqm-audit`, `sqm-resource-plan`, `sqm-autorate-status`).
- **Chamadores reais e ordem:**
  - `root/usr/sbin/equipe-dashboard-control:L292` (para todos os `sqm-*|irqbalance-*|system-hardware-sqm-audit`).
  - `root/usr/lib/ark/modules/ezsetup.sh:L325` (`handle_sqm sqm-toggle "$desired"`) e `L388` (`handle_sqm irqbalance-toggle "$desired"`).
  - Frontend LuCI: `src/modules/lifecycle.js:L177`; `src/modules/network.js:L492, L633, L698, L734, L768, L937, L1651-1710`; `src/modules/doctor_perf.js:L988, L1015`.
- **Auditoria de engenharia & Confronto com upstream (todos os 15 ramos verificados):**
  1. **BUG P0 — Campos `linklayer`, `overhead`, `eqdisc_opts` e `iqdisc_opts` sem validação em `sqm-save-v2` + sem rollback de `/etc/config/sqm` (`L2-P0-206`, `L2290-2312, L2394-2397, L2470-2562, L2608-2613`):**
     - O loop de validação (`L2290-2312`) valida apenas os campos 1–6 de `wan=...`, deixando os campos 7 (`linklayer`), 8 (`overhead`), 9 (`eqdisc_opts`) e 10 (`iqdisc_opts`) completamente livres para receber qualquer string (espaços, caracteres glob `*`/`?`, flags `tc` arbitrárias como `bandwidth 1kbit`, `unlimited`, `fwmark`, `overhead` não-numérico ou fora de `-64..256` em `q_cake.c:L302`, ou `linklayer` inválido). Esses valores são gravados no UCI e depois expandidos **sem aspas** em `ark_promote_cake_mq()` (`L255, L263, L323`) e em `tohojo/sqm-scripts/src/layer_cake.qos:L26,L44`!
     - Pior: se uma opção inválida fizer `ark_sqm_restart_checked` falhar em `L2608`, o tratamento de erro `L2609-2612` reverte apenas `equipe_dashboard.sqm` e **não possui backup/rollback de `/etc/config/sqm`** (diferente de `sqm-toggle` e `ark_sqm_select_engine`), deixando `/etc/config/sqm` quebrado em flash!
  2. **BUG P0 — Omissão de `nonat` em `sqm-waveform-aplus` (`L2211`) e `sqm-save-v2` (`L2463, L2522-2524`, e quando `chkNat` é desmarcado na UI `network.js:L1668`) (`L2-P0-201`):**
     - Mesmo mecanismo comprovado em `ensure_sqm_section()`: `sqm-scripts/src/defaults.sh:L54-55` prepende `diffserv3 nat` em `INGRESS_CAKE_OPTS`/`EGRESS_CAKE_OPTS`, mantendo `CAKE_FLOW_NAT_FLAG` ativo no kernel (`sch_cake.c:L648-662`) se `nonat` não for emitido explicitamente.
  3. **BUG P0 — `sqm-save-v2` `L2538-2543` (`grep -qw 'split-gso'` + duplicação `split-gso`/`no-split-gso` em QSDK ECM) (`L2-P0-208`):**
     - Em `L2538`, `grep -qw 'split-gso'` casa falsamente `'no-split-gso'`; e no ramo `else` (`gso_opt="no-split-gso"`, `L2541-2543`), `split-gso` jamais é removido antes de anexar `no-split-gso`.
  4. **BUG P1 — Rollback quebrado com `SC2015` (grava literal `__unset__` no UCI!) + vazamento de commit parcial em `sqm-toggle` (`L2-P1-209`, `L2060, L2068, L2105-2106, L2117-2118, L2609-2610`):**
     - `[ "$prev_feat_en" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.enabled || uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"`: quando `prev_feat_en` é `"__unset__"` e `uci delete` retorna != 0 (opção já ausente), o `||` executa e grava literalmente `enabled='__unset__'` no UCI!
     - Em `sqm-toggle`, `L2068` chama `ark_wan_sqm_sync_from_plan` (que faz `uci commit sqm` em `L1318`); se uma WAN seguinte falhar `valid_net_device` em `L2060`, `$sqm_stage` é removido com `rm -rf` **sem restaurar `/etc/config/sqm`**!
  5. **BUG P1 — Bugs de ordem UCI em `sqm-save-v2` e `sqm-save` (`L2-P1-210`):**
     - `sqm-save-v2` (`L2597`) e `sqm-save` (`L2689`) chamam `ark_wan_plan_sync_from_sqm ... "exact"` **após** `uci commit sqm` (`L2583`/`L2675`), deixando `sqm.<sec>.ark_margin_mode=exact` sem commit em `/tmp/.uci/sqm`.
     - `sqm-save` (`L2647, L2650`) chama `ensure_sqm_section` **antes** de gravar `wan1_download`/`wan1_upload` (`L2657-2660`), calculando `ack-filter`/`rtt`/`ingress`/`besteffort` sobre taxas antigas; e `L2700` executa `ark_sqm_restart_checked` mesmo quando todas as filas foram desabilitadas (em vez de `stop`+`disable` como `sqm-save-v2` `L2617-2618`).
  6. **BUG P1 — `sqm-waveform-aplus 0` não restaura estado anterior (`L2-P1-205`, `L2171-2217`):**
     - Ligar (`1`) sobrescreve 15+ opções (`linklayer`, `overhead`, `tcMTU/TSIZE/MPU`, `eqdisc_opts`, `iqdisc_opts`, `squash_*`, `*_ecn`) sem snapshot `saved_*`; desligar (`0`) apenas seta `waveform_aplus=0`, deixando todas as sobrescritas permanentes.
  7. **BUG P1 — `irqbalance-toggle` (`L2141-2157`, `L2-P1-212`):**
     - Ignora `ARK_ROOT` completamente (executa `/etc/init.d/irqbalance` real do host); ao desligar (`$2 = 0`, `L2154`), não grava `equipe_dashboard.irqbalance.user_disabled=1` (assimetria com `AL-ARK-021` em `L2151`), não garante `irqbalance.irqbalance=irqbalance` se ausente e não checa falha de `init.d`.
  8. **BUG P2 — Higiene, filas legadas, chamadores e vazamento de globais (`L2-P2-208`, `L2-P2-209`):**
     - `sqm-save-v2` (`L2378`) filtra apenas `wan[0-9]*` em vez de chamar `ark_sqm_disable_stale_queues "$submitted_sections"`, deixando uma seção stock `sqm.eth1=queue` habilitada.
     - `sqm-gaming-ports` (`L2248, L2250`) passa `"1"`/`"0"` ignorados para `ark_sync_gaming_ports_and_bql`.
     - Usa `exit 2`/`exit 3`/`exit 4` em vários ramos de função de biblioteca (quando `ezsetup.sh:L325` chama `handle_sqm sqm-toggle "$desired"` na mesma shell, `exit` aborta todo o `ezsetup`!).
     - Falta braço default `*) echo "Acao SQM desconhecida: $1" >&2; return 2 ;;` no `case "$1"` (retorna `0` silenciosamente para ação desconhecida!).
     - ~18 variáveis sem `local` (`wan_device`, `sqm_section`, `mlim_aplus`, `down_aplus`, `up_aplus`, `wan_proto`, `ack_aplus`, `irtt_aplus`, `imode_aplus`, `eq_aplus`, `iq_aplus`, `existing_section`, `wan1_dev`, `wan2_dev`, `wan_fields`, `expected_section`, `expected_device`, `network_device`, `net_name`), além de `sqm_any_on` não usada (`SC2034`) e 6× `SC2155` (`L2415-2417, L2432, L2447, L2492`).
     - Fallback para host `/etc/config/sqm` em `L2045, L2133, L2138, L2160, L2232, L2259, L2278, L2626`.
- **Sugestão (Nota < S):** Validar estritamente `linklayer`/`overhead`/`eqdisc_opts`/`iqdisc_opts` em `sqm-save-v2` com whitelist de tokens CAKE + staging/rollback de `/etc/config/sqm`, corrigir `SC2015` com `if/else`, usar `ark_sqm_disable_stale_queues`, mover `ark_wan_plan_sync_from_sqm` para antes de `uci commit sqm`, corrigir `nonat` e `split-gso`, declarar todos os `local`, adicionar ramo `*)` e trocar `exit` por `return` (`L2-P0-206`, `L2-P1-209`, `L2-P1-210`, `L2-P2-208`).
  - **Antes (`sqm.sh:L2105-L2106, L2291-L2293, L2378-L2383, L2583-L2599`):**
    ```sh
    				[ "$prev_feat_en" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.enabled || uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"
    				[ "$prev_feat_udis" = "__unset__" ] && uci -q delete equipe_dashboard.sqm.user_disabled || uci -q set "equipe_dashboard.sqm.user_disabled=$prev_feat_udis"
    ...
    				wan)
    					wan_fields="$(printf '%s' "$value" | awk -F'|' '{print NF}')"
    					[ "$wan_fields" -ge 6 ] && [ "$wan_fields" -le 10 ] || { echo 'Perfil WAN SQM invalido' >&2; exit 2; }
    					# campos 7..10 (linklayer, overhead, eqdisc_opts, iqdisc_opts) nao validados!
    ...
    		for existing_section in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\(wan[0-9]*\)=queue$/\1/p'); do
    ...
    		uci commit sqm || return 1
    		# L2597 chama ark_wan_plan_sync_from_sqm DEPOIS do commit!
    ```
  - **Depois:**
    ```sh
    				if [ "$prev_feat_en" = "__unset__" ]; then
    					uci -q delete equipe_dashboard.sqm.enabled 2>/dev/null || true
    				else
    					uci -q set "equipe_dashboard.sqm.enabled=$prev_feat_en"
    				fi
    				if [ "$prev_feat_udis" = "__unset__" ]; then
    					uci -q delete equipe_dashboard.sqm.user_disabled 2>/dev/null || true
    				else
    					uci -q set "equipe_dashboard.sqm.user_disabled=$prev_feat_udis"
    				fi
    ...
    				wan)
    					# Validar tambem campos 7..10:
    					# linklayer: ''|none|ethernet|atm|ptm
    					# overhead: '' ou inteiro em -64..256 (q_cake.c:L302)
    					# eqdisc_opts / iqdisc_opts: somente [A-Za-z0-9_ -] e tokens CAKE permitidos (sem globs/metacaracteres)
    					case "$v_ll" in ''|none|ethernet|atm|ptm) ;; *) echo 'Linklayer SQM invalido' >&2; return 2 ;; esac
    					case "$v_ov" in
    						'') ;;
    						-[0-9]*|[0-9]*)
    							case "${v_ov#-}" in ''|*[!0-9]*) echo 'Overhead SQM invalido' >&2; return 2 ;; esac
    							[ "$v_ov" -ge -64 ] && [ "$v_ov" -le 256 ] || { echo 'Overhead SQM fora de -64..256' >&2; return 2; }
    							;;
    						*) echo 'Overhead SQM invalido' >&2; return 2 ;;
    					esac
    					case "$v_eq$v_iq" in *[!A-Za-z0-9_[:space:]-]*) echo 'Opcoes qdisc invalidas' >&2; return 2 ;; esac
    ...
    		ark_sqm_disable_stale_queues "$submitted_sections"
    ...
    		# Executar backfill ark_wan_plan_sync_from_sqm ANTES de uci commit sqm (e com backup/rollback de $sqm_cfg)
    		uci commit sqm || return 1
    ```
  - **Impacto:** Fecha injeção de opções `tc`/globs via RPC `sqm-save-v2`, impede corrupção de UCI com `__unset__`, assegura commit de `ark_margin_mode`, elimina filas stock residuais (`eth1`) e provê rollback transacional completo.

---

## Achados da Parte 2

| ID | Sev | arquivo:linhas | resumo | referência |
|---|---|---|---|---|
| `L2-P0-201` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L1101-1102, L1118-1121, L2211, L2463, L2522-2524` | Modo Turbo (`besteffort flows`) apenas remove `nat` sem emitir `nonat`; `sqm-scripts` prepende `INGRESS_CAKE_OPTS="diffserv3 nat"`, mantendo `CAKE_FLOW_NAT_FLAG` ativo e anulando o fast-path `use_skbhash && !nat_enabled` no kernel (conntrack lookup em 100% dos pacotes) | `tohojo/sqm-scripts` `src/defaults.sh:L54`, `src/layer_cake.qos:L43-44`; `iproute2` `tc/q_cake.c:L182-185,L390-391`; Linux v6.12 `net/sched/sch_cake.c:L648-662` |
| `L2-P0-202` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L1364, L1368, L1531-1534` | `apply_guest_tc_limit()` aplica `police burst 64kbit` (`8192 B`) em `br-guest` enquanto `ark_sync_lan_selective_offload()` força `gro on` + `gro_max_size 65536` em `br-*`, fazendo `tcf_police_act()` descartar 100% dos pacotes GRO > 8 KiB mesmo com balde cheio | `iproute2` `lib/utils_math.c:L110-111`; Linux v6.12 `net/sched/act_police.c:L288-290` |
| `L2-P0-203` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L557, L561-566` | Chain `ark_gaming_ports` (`fw4`) usa `iifname { "br-*", "lan*", "phy*" }`, casando portas DSA `lan*` desacopladas e promovidas a `wan2` (contradizendo `15-ark-dscp-priority.nft:L26`) e promovendo tráfego WAN2 não confiável `<= 512B` a `CS4` + `ct mark 0xa0` | `root/etc/nftables.d/15-ark-dscp-priority.nft:L26-28` |
| `L2-P0-204` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L1547` | `ark_sync_lan_selective_offload()` executa `tc qdisc replace dev "$br_name" root fq_codel ...`, destruindo a raiz `mq` em NICs físicas LAN multi-fila e serializando todas as TXQs em um único lock | `root/etc/init.d/ark-hardware-tune:L395-399`; Linux v6.12 `net/sched/sch_fq_codel.c` |
| `L2-P0-205` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L1469-1473` | `sync_sqm_flow_offload()` chama `nft delete flowtable inet fw4 ft \|\| return 1`, que falha com `-EBUSY` se `chain forward` ainda referenciar `@ft` (quando `changed=0` pulou `firewall reload`), abortando antes de desativar QSDK ECM e LAN selective offload | Linux v6.12 `net/netfilter/nf_tables_api.c:L8948-8951` |
| `L2-P0-206` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L2290-2312, L2394-2397, L2470-2562, L2608-2613` | `sqm-save-v2` não valida campos 7–10 (`linklayer`, `overhead`, `eqdisc_opts`, `iqdisc_opts`), gravando texto arbitrário que sofre word-splitting/globbing sem aspas no `tc` (`L255, L263, L323` e `layer_cake.qos:L26,L44`), e não possui backup/rollback de `/etc/config/sqm` em falha de restart | `tohojo/sqm-scripts` `src/layer_cake.qos:L26,L44`; `iproute2` `tc/q_cake.c:L302` |
| `L2-P0-207` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L68-118` | `ark_sync_sqm_gaming_dns()` viola Preservação de Estado: roda sempre que SQM liga (mesmo com `gaming_ports=0`), desabilita `https-dns-proxy`, apaga todos os servidores `dnsmasq` sem `saved_*`, impõe `allservers='1'` (`--all-servers`, contradizendo comentário `"sem rajada duplicada"`) e nunca restaura | `10-spec-driven-governance.md §1`; OpenWrt `24.10` `dnsmasq.init:L1015` |
| `L2-P0-208` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L1144, L1149-1151, L2538, L2541-2543` | `grep -qw 'split-gso'` casa falsamente `'no-split-gso'` (hífen não é word-char); `ensure_sqm_section` esquece `iq_changed=1` em `L1150` e `sqm-save-v2` `L2542` deixa `split-gso` e `no-split-gso` juntos em QSDK ECM | POSIX `grep -w` + `iproute2` `tc/q_cake.c:L162-165` |
| `L2-P0-209` | **P0** | `root/usr/lib/ark/modules/sqm.sh:L54-65` | Em `cake_mq`, fallback `skbedit priority ${cake_handle}2` (`8001:2`) nunca casa nas sub-instâncias filhas `cake` porque `qdisc_create_dflt` cria filhos com `sch->handle == 0`; além disso, autocura `mirred` em `L60-65` é inalcançável quando `ingress ffff:` sumiu pois `L58` retorna `1` antes | Linux v6.12 `net/sched/sch_generic.c:L1002-1027`, `sch_cake.c:L1624-1627`; OpenWrt `25.12` `backport-6.12/700-01-v7.0-*.patch` |
| `L2-P1-201` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L568-571` | `chain ark_gaming_forward` (`priority filter - 5; policy accept; ... accept`) é 100% no-op no Netfilter: `NF_ACCEPT` não pula `chain forward` do `fw4` (`priority 0`), desperdiçando CPU em todo pacote encaminhado | Linux v6.12 `net/netfilter/core.c:L625-629` (`nf_hook_slow`) |
| `L2-P1-202` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L561-564` | Regras UDP em `ark_gaming_ports` são redundantes (L563-564 é superconjunto estrito de L561-562, sem `return` -> dupla avaliação/marcação) e promovem quase todo UDP `<= 512B` para `CS4` + `ct mark 0xa0` persistente até 2 MB | `root/etc/nftables.d/15-ark-dscp-priority.nft:L45-53` |
| `L2-P1-203` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L857-860, L876-883` | Links `> 500 Mbps` recebem `rtt 20ms` (`target 1ms` < RTT real Internet -> *overdropping* e queda TCP single-flow em alto BDP) e perdem a flag `ingress` (`CAKE_FLAG_INGRESS`), deixando drops fora do shaper e permitindo enchimento de fila da OLT sob rajadas UDP | RFC 8289 §4.2; `iproute2` `tc/q_cake.c:L131-139,L319-322`; Linux v6.12 `net/sched/sch_cake.c:L503-526,L1534,L2147-2167` |
| `L2-P1-204` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L460` | BQL `limit_min=16384` fixo impede o DQL de encolher abaixo de 16 KiB em uplinks lentos, introduzindo 6,5–26,2 ms de bufferbloat permanente no anel TX abaixo do CAKE | Linux v6.12 `lib/dynamic_queue_limits.c`, `net/core/net-sysfs.c:L1510-1511` |
| `L2-P1-205` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L437, L450, L483, L622-628, L649-650, L1517, L1544-1546, L2171-2217` | Múltiplas violações de preservação de estado (`saved_*`): `nf_conntrack_udp_timeout{,_stream}` restaura defaults fixos `30/120`; `dev_weight=256`, `netdev_budget=1200`, `nlbwmon.refresh_interval=5m`, `ethtool -A off`, `ethtool -K tso on` e `sqm-waveform-aplus 1` nunca salvam/restauram estado original | `10-spec-driven-governance.md §1`; Linux v6.12 `net/netfilter/nf_conntrack_proto_udp.c:L28-29`, `net/core/sysctl_net_core.c:L394,L552` |
| `L2-P1-206` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L1452, L1478, L1492-1495` | Com `equipe_devices` ativo ao desligar SQM, `sync_sqm_flow_offload()` mantém `flow_offloading=0` mas reativa QSDK ECM (`L1478`) e deleta permanentemente `sqm.ark_offload_snapshot` (`L1493`), perdendo o estado original do usuário | `10-spec-driven-governance.md §1` |
| `L2-P1-207` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L1357, L1364, L1368` | `apply_guest_tc_limit()` instala dois policers independentes (`ip` e `ipv6`) permitindo bypass 2× de upload dual-stack, e usa `tbf` (`bfifo` tail-drop sem AQM + `burst 64kbit` forçando `tbf_segment()` em todo GSO > 8 KiB) | Linux v6.12 `net/sched/sch_tbf.c:L246-249,L436`, `net/sched/act_police.c` |
| `L2-P1-208` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L1574-1796` | `ark_sqm_autorate_step()` corta DL e UL com a mesma amostra, corrompe curvas HFSC (`d 1ms`, sem piso `64kbit` -> `m2=0` ignorado pelo kernel), trata `loss_pct=100` sem `blackout_sec` como apagão curto (`0 <= 3`), mascara falhas `tc` reportando `ok:true` e não possui coletor conectado | Linux v6.12 `net/sched/sch_hfsc.c:L948-951`; `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L144-236` |
| `L2-P1-209` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L1318, L2060, L2068, L2105-2106, L2117-2118, L2609-2610` | Rollback quebrado (`SC2015`: `&& uci delete \|\| uci set ...=__unset__` grava a string literal `__unset__` no UCI quando `delete` falha) e vazamento de commit parcial em `sqm-toggle` quando WAN1 commita via `ark_wan_sqm_sync_from_plan` (`L1318`) e WAN2 falha `L2060` | ShellCheck `SC2015`; `10-spec-driven-governance.md §1` |
| `L2-P1-210` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L2583-2599, L2647-2660, L2675-2691, L2695-2700` | `sqm-save-v2` (`L2597`) e `sqm-save` (`L2689`) chamam `ark_wan_plan_sync_from_sqm` *após* `uci commit sqm` (deixando `ark_margin_mode=exact` sem commit); `sqm-save` chama `ensure_sqm_section` *antes* de gravar novas velocidades e faz `restart` mesmo com SQM todo desligado | `root/usr/lib/ark/modules/sqm.sh:L1340` |
| `L2-P1-211` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L147-348` | `ark_promote_cake_mq()` aborta multi-WAN e pula `ark_sync_gaming_ports_and_bql` em `L228`, executa `/etc/init.d/sqm restart` dentro do loop de seções (`L264, L329, L332, L342`, derrubando `cake_mq` de WAN anterior já gravada no `.state`), aplica `mpu 64` em ATM sem `tcMPU`, desliga `rx-gro-list` globalmente mesmo com SQM off (`L182`) e omite `*_CAKE_OPTS` padrão | `tohojo/sqm-scripts` `src/defaults.sh:L12,L54-55`, `src/functions.sh:L403-423`, `src/layer_cake.qos:L26,L44` |
| `L2-P1-212` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L20-28, L36-44, L482-495, L1258, L1338, L1345, L2035, L2045, L2152-2154` | Vazamentos de sandbox `ARK_ROOT` (`L482-495` toca `eth0`/`ethtool`/`tc` reais em `ARK_SQM_TEST_BQL=1`; `L2035` remove `/tmp/ark-features.cache` do host; fallbacks `/etc/config/sqm` e `/etc/nftables.d/`), `ark_has_l4s_dscp` retorna true em `fw3` e `irqbalance-toggle 0` ignora `ARK_ROOT` e não grava `user_disabled=1` (`AL-ARK-021`) | `00-aprendizados-ativos.md` (`AL-ARK-021`) |
| `L2-P1-213` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L786-818, L1051-1053, L1107, L1985` | `squash_ingress=0` transforma `ensure_sqm_section` (`L1107`) e `ark_sqm_set_cake_ingress_mode` (`L1985`) em no-op silencioso sobre `iqdisc_opts`; `ingress_ecn`/`egress_ecn` são inócuos no `layer_cake.qos`/CAKE; `sqm_apply_upload_only` não seta `ark_dl_unlimited=1` (sendo revertido no próximo toggle) | `tohojo/sqm-scripts` `src/run-openwrt.sh:L75`, `src/functions.sh:L818-848`, `src/layer_cake.qos:L40` |
| `L2-P1-214` | **P1** | `root/usr/lib/ark/modules/sqm.sh:L1920-2016` | `ark_sqm_select_engine()` e `ark_sqm_set_cake_ingress_mode()` commitam `equipe_dashboard` no rollback em vez de `uci revert`, chamam `ark_sqm_restart_checked` no rollback mesmo com SQM desligado e removem `$stage` antes de `ark_promote_cake_mq` | `root/usr/lib/ark/modules/sqm.sh:L1946-1965, L1996-2014` |
| `L2-P2-201` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L364-377` | Código morto `_ark_sqm_is_high_band()` (0 chamadores) com suposição frágil `phyN -> radioN` incompatível com Wi-Fi 7 single-wiphy multi-band | Linux v6.12 `mac80211` multi-radio wiphy |
| `L2-P2-202` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L685-784` | `get_system_hardware_sqm_audit()` duplica detecção PPE (`common.sh:ark_has_ppe_offload`), fixa `wan1`, ignora `packet_steering='2'` do OpenWrt 24.10+ e não aplica `json_escape` em todos os campos string | OpenWrt `24.10` `packet-steering.uc:L24-27`; `10-spec-driven-governance.md §2` |
| `L2-P2-203` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L991-1017, L1157-1160` | `ark_qdisc_opt_swap()` omite pares `bandwidth`/`fwmark` e remove `ether-vlan` repetido (QinQ); `ensure_sqm_section` omite presets `internet`/`oceanic`/`satellite`/`interplanetary` e seta `iq_changed=1` mesmo sem alteração | `iproute2` `tc/q_cake.c:L31-40,L117,L283-286,L336` |
| `L2-P2-204` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L844-884` | Assinatura invertida entre `ark_sqm_ingress_rtt_opt($sec, $down)` e `ark_sqm_ingress_mode_opt($down, $sec)` + fallback indevido `sqm.wan1.download` ao consultar `wan2` sem download | `root/usr/lib/ark/modules/ezsetup.sh:L898,L927` |
| `L2-P2-205` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L939-943, L958` | `ark_sqm_ingress_diffserv_cutoff_kbps()` devolve `2500000` sempre que `ark_ifb_mq_min_kbps > 0` mesmo se `download < ifb_min`; wildcard `0xd4*` inclui `0xd46` (Cortex-A510 LITTLE) | Linux v6.12 `arch/arm64/include/asm/cputype.h:L68-91` |
| `L2-P2-206` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L1798-1813` | `ark_sqm_autorate_status()` fixa `wan1`, dispara 7 forks `awk` com fallback `\|\| echo` morto (`awk` sempre sai `0`) e não escapa `last_action` em JSON | BusyBox `ash` / POSIX `awk` |
| `L2-P2-207` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L1878-1889` | `ark_sqm_sync_memory_limits()` ignora filas `cake` legadas sem `ark_engine='cake'` e deixa espaço inicial em `sed` quando `memlimit` é o primeiro token | `iproute2` `tc/q_cake.c:L329-335` |
| `L2-P2-208` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L2038-2728` | `sqm-save-v2` `L2378` não desativa filas stock não-`wan*` (ex.: `eth1`); `sqm-gaming-ports` passa args `"1"`/`"0"` mortos; `handle_sqm` falta ramo `*)`, usa `exit` dentro de biblioteca (quebrando `ezsetup.sh:L325`) e vaza ~18 globais não-`local` | `root/usr/lib/ark/modules/ezsetup.sh:L325`; `10-spec-driven-governance.md §1` |
| `L2-P2-209` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L15-18, L53, L149, L388, L404-405, L553, L584, L686..2492, L1357, L1364, L1781` | Higiene POSIX/ShellCheck e atomicidade: 7 variáveis não usadas (`SC2034`), 15× `SC2155`, escritas não-atômicas/caminhos fixos em `/tmp/*.{state,log,nft,sh}`, `${ARK_ROOT:+-c ...}` sem proteção a espaços, e `ark_has_cake_mq()` não verifica suporte no binário `tc` | `shellcheck -s sh`; OpenWrt `25.12` `001-1-tc-cake-add-cake_mq-support.patch` |
| `L2-P2-210` | **P2** | `root/usr/lib/ark/modules/sqm.sh:L1193-1200, L1212-1218, L1227-1253, L1310-1316, L1899-1911` | Globs frouxos `wan[0-9]*`, octal `0[0-9]*` em `ark_sqm_calc_rate_with_margin`, overhead PPPoE alternando `34`/`44` por velocidade `> 500 Mbps` (inconsistente com `L1194`), e recomputação redundante sem lock em `get_sqm_resource_plan` | Linux v6.12 `net/sched/sch_cake.c:L1301-1314` |

---

## Referências consultadas

1. **Linux Kernel `v6.6` — `net/sched/sch_cake.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.6
2. **Linux Kernel `v6.12` — `net/sched/sch_cake.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.12
3. **Linux Kernel `v6.6` — `net/sched/sch_fq_codel.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.6
4. **Linux Kernel `v6.12` — `net/sched/sch_fq_codel.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.12
5. **Linux Kernel `v6.6` — `net/sched/sch_hfsc.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_hfsc.c?h=v6.6
6. **Linux Kernel `v6.12` — `net/sched/sch_hfsc.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_hfsc.c?h=v6.12
7. **Linux Kernel `v6.12` — `net/sched/sch_tbf.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_tbf.c?h=v6.12
8. **Linux Kernel `v6.12` — `net/sched/act_police.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_police.c?h=v6.12
9. **Linux Kernel `v6.12` — `net/sched/act_mirred.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_mirred.c?h=v6.12
10. **Linux Kernel `v6.12` — `net/sched/act_ctinfo.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_ctinfo.c?h=v6.12
11. **Linux Kernel `v6.12` — `net/sched/sch_generic.c` (`qdisc_create_dflt`):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_generic.c?h=v6.12
12. **Linux Kernel `v6.12` — `drivers/net/ifb.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ifb.c?h=v6.12
13. **Linux Kernel `v6.12` — `lib/dynamic_queue_limits.c` e `include/linux/dynamic_queue_limits.h`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/dynamic_queue_limits.c?h=v6.12 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/linux/dynamic_queue_limits.h?h=v6.12
14. **Linux Kernel `v6.12` — `net/core/net-sysfs.c` (BQL sysfs):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12
15. **Linux Kernel `v6.6` e `v6.12` — `net/core/rtnetlink.c` (`IFLA_GSO/GRO_*`):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.6 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.12
16. **Linux Kernel `v5.4`, `v5.15`, `v6.6`, `v6.12` — `net/core/sysctl_net_core.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.6 e https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.12
17. **Linux Kernel `v6.12` — `net/ethtool/common.c` (`rx-gro-list`):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ethtool/common.c?h=v6.12
18. **Linux Kernel `v6.12` — `net/netfilter/core.c` (`nf_hook_slow`):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/core.c?h=v6.12
19. **Linux Kernel `v6.12` — `net/netfilter/nf_tables_api.c` (`nf_tables_delflowtable`):** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_tables_api.c?h=v6.12
20. **Linux Kernel `v6.12` — `net/netfilter/nf_conntrack_proto_udp.c`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_udp.c?h=v6.12
21. **Linux Kernel `v6.12` — `arch/arm64/include/asm/cputype.h`:** https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/arm64/include/asm/cputype.h?h=v6.12
22. **OpenWrt `openwrt-25.12` — backport `cake_mq` (Linux v7.0):**
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-01-v7.0-net-sched-Export-mq-functions-for-reuse.patch
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-03-v7.0-net-sched-sch_cake-Add-cake_mq-qdisc-for-using-cake-.patch
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-04-v7.0-net-sched-sch_cake-Share-config-across-cake_mq-sub-q.patch
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-05-v7.0-net-sched-sch_cake-share-shaper-state-across-sub-ins.patch
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/701-02-v7.0-net-sched-sch_cake-fixup-cake_mq-rate-adjustment-for.patch
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch
23. **OpenWrt `openwrt-24.10` — `packet-steering.uc` e `dnsmasq.init`:**
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init
24. **Upstream `tohojo/sqm-scripts` (`master`) e `openwrt/packages` (`master`):**
    - https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh
    - https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh
    - https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh
    - https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/piece_of_cake.qos
    - https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/layer_cake.qos
    - https://raw.githubusercontent.com/openwrt/packages/master/net/sqm-scripts/Makefile
25. **Upstream `iproute2` (`tc/q_cake.c`, `tc/m_police.c`, `tc/m_mirred.c`, `tc/q_tbf.c`, `tc/tc_util.c`, `lib/utils_math.c`):**
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_cake.c
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_police.c
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_mirred.c
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_tbf.c
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/tc_util.c
    - https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils_math.c
26. **IETF RFC 8289 (Controlled Delay Active Queue Management, §4.2 Setting INTERVAL) e RFC 9332 (Dual-Queue Coupled AQM / L4S):** https://www.rfc-editor.org/rfc/rfc8289.txt e https://www.rfc-editor.org/rfc/rfc9332.txt
