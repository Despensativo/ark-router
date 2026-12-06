# Auditoria Técnica — LOTE 2 (Índice Consolidado): Datapath Kernel, Hardware Tune, SQM/QoS, Flowtable Híbrido e nftables

- **Projeto / Versão verificada:** ARK Router `2.2.31` — confirmada sem divergência em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Auditor responsável:** `lote2` (revisor principal `netdev` / `netfilter-devel` / `cake@lists.bufferbloat.net`; fatias delegadas integradas de `lote2-sqm` e `lote2-nft`, ambos encerrados).
- **Modo:** Somente leitura do código-fonte (`git status --short root/ src/ Makefile scripts/ tests/` vazio).
- **Estrutura entregue:**
  - **Índice consolidado:** [AUDIT_LOTE_2.md](AUDIT_LOTE_2.md) (este arquivo)
  - **Parte 1 (1.714 linhas):** [AUDIT_LOTE_2_parte1.md](AUDIT_LOTE_2_parte1.md) — `hw-tune.sh`, `ark-hardware-tune`, `98-ark-hardware-tune`, `90-ark-rps-tune`, `99-ark-conntrack.conf`
  - **Parte 2 (1.647 linhas):** [AUDIT_LOTE_2_parte2.md](AUDIT_LOTE_2_parte2.md) — `modules/sqm.sh`
  - **Parte 3 (1.377 linhas):** [AUDIT_LOTE_2_parte3.md](AUDIT_LOTE_2_parte3.md) — `qos-ingress.sh`, `qos-resources.sh`, `ark_hfsc_fqcodel.qos` (+ `.qos.help`), `ark-firewall-guard`, `15-ark-dscp-priority.nft` (regra por regra)

---

## Cobertura Completa (12/12 Arquivos | 120/120 Funções | 69/69 Regras nft)

Comando real de contagem de funções executado em toda a raiz `GitHub/luci-app-ark-router`:
```sh
for f in \
  root/usr/lib/ark/hw-tune.sh \
  root/usr/lib/ark/qos-ingress.sh \
  root/usr/lib/ark/qos-resources.sh \
  root/usr/lib/ark/modules/sqm.sh \
  root/usr/lib/sqm/ark_hfsc_fqcodel.qos \
  root/usr/lib/sqm/ark_hfsc_fqcodel.qos.help \
  root/etc/init.d/ark-hardware-tune \
  root/etc/init.d/ark-firewall-guard \
  root/etc/nftables.d/15-ark-dscp-priority.nft \
  root/etc/hotplug.d/iface/98-ark-hardware-tune \
  root/etc/hotplug.d/net/90-ark-rps-tune \
  root/etc/sysctl.d/99-ark-conntrack.conf; do
  n=$(wc -l < "$f")
  c=$(rg -c '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f" 2>/dev/null || echo 0)
  echo "$f lines=$n funcs=$c"
done
```

| # | Arquivo (ordem do escopo) | Linhas | Funções encontradas | Funções auditadas | Cobertura adicional | Parte |
|---:|---|---:|---:|---:|---|---|
| 1 | `root/usr/lib/ark/hw-tune.sh` | 2134 | 36 | 36/36 | — | [Parte 1](AUDIT_LOTE_2_parte1.md) |
| 2 | `root/usr/lib/ark/qos-ingress.sh` | 52 | 1 | 1/1 | — | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 3 | `root/usr/lib/ark/qos-resources.sh` | 184 | 10 | 10/10 | — | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 4 | `root/usr/lib/ark/modules/sqm.sh` | 2728 | 50 | 50/50 | Todos os braços `case` de `handle_sqm` | [Parte 2](AUDIT_LOTE_2_parte2.md) |
| 5 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos` | 349 | 9 | 9/9 | + bloco top-level | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 6 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos.help` | 1 | 0 | 0/0 | 1/1 ficha de arquivo `.help` | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 7 | `root/etc/init.d/ark-hardware-tune` | 487 | 10 | 10/10 | — | [Parte 1](AUDIT_LOTE_2_parte1.md) |
| 8 | `root/etc/init.d/ark-firewall-guard` | 63 | 2 | 2/2 | — | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 9 | `root/etc/nftables.d/15-ark-dscp-priority.nft` | 152 | 0 | 0/0 | 2/2 sets + 3/3 chains + **69/69 regras** individuais | [Parte 3](AUDIT_LOTE_2_parte3.md) |
| 10 | `root/etc/hotplug.d/iface/98-ark-hardware-tune` | 107 | 2 | 2/2 | + 3/3 blocos top-level | [Parte 1](AUDIT_LOTE_2_parte1.md) |
| 11 | `root/etc/hotplug.d/net/90-ark-rps-tune` | 94 | 0 | 0/0 | Ficha do script + 6/6 blocos lógicos | [Parte 1](AUDIT_LOTE_2_parte1.md) |
| 12 | `root/etc/sysctl.d/99-ark-conntrack.conf` | 9 | 0 | 0/0 | Ficha do arquivo + 6/6 diretivas sysctl | [Parte 1](AUDIT_LOTE_2_parte1.md) |
| | **Total Lote 2** | **6360** | **120** | **120/120** | **2 scripts sem funções, 2 sets, 3 chains, 69 regras, 1 `.help`** | **100% N/N** |

---

## Síntese Arquitetural e Confronto com Upstream

### 1. Veredicto `cake_mq` (Upstream Linux vs OpenWrt)
- Verificado diretamente em `git.kernel.org`: `net/sched/sch_cake.c` nas tags **`v6.6`** e **`v6.12`** **não possui** `cake_mq` (`0` ocorrências).
- `cake_mq` entrou upstream apenas no **Linux v7.0** (Toke Høiland-Jørgensen & Jonas Köppeler) e existe no **OpenWrt `openwrt-25.12`** como backport oficial em `target/linux/generic/backport-6.12/700-01..701-02-v7.0-*.patch` + `package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch` (ausente em `openwrt-24.10`).
- **Defeitos encontrados na integração ARK:** `ark_qos_mq_candidate()` usa `grep -qw cake_mq /proc/kallsyms` (nunca casa `cake_mq_qdisc_ops` pois `_` é caractere de palavra, `L2-P1-301`) e não valida suporte de `tc` (`L2-P2-209`); sob `cake_mq`, o fallback `skbedit priority ${cake_handle}2` (`8001:2`) nunca casa nas sub-instâncias filhas `cake` criadas com `sch->handle == 0` por `qdisc_create_dflt` (`L2-P0-209`, `L2-P1-313`).

### 2. Verificação dos Guardrails do Projeto (`AL-ARK-013`, `017`, `021`, `022`, `024`, `025`)
- **`AL-ARK-013` (`netdev_budget_usecs` sob `HZ=100`):** **RESPEITADO** em `hw-tune.sh:L327-L345` (`ark_hw_apply_budget_usecs` escalona `target -> 8000 -> 10000 -> 20000`); confirmado no kernel `linux-6.6.y:L34,L617` e `linux-6.12.y:L37,L584` (`netdev_budget_usecs_min = 2 * USEC_PER_SEC / HZ`).
- **`AL-ARK-017` (`sqm.ark_offload_snapshot` com `enabled='0'` e `saved_ecm_*='__unset__'`):** **RESPEITADO** em `sqm.sh:L1378,L1386,L1410-L1421,L1871-L1874`; porém `sync_sqm_flow_offload()` perde o snapshot permanentemente ao desligar SQM enquanto `equipe_devices` tem limites (`L2-P1-206`).
- **`AL-ARK-021` (`user_disabled` e corrida de daemon):** **PARCIAL** — respeitado nos fluxos principais de `sqm.sh`, mas violado em `sqm.sh:L2154` (`irqbalance-toggle 0` não grava `user_disabled=1`, `L2-P1-212`).
- **`AL-ARK-022` (`readlink -f` para NIC USB `xhci_hcd`):** **RESPEITADO** em `hw-tune.sh:L679-L683`.
- **`AL-ARK-024` (`cake_mq` em `ifb*` e SoCs QDMA/DSA):** **PARCIAL** — respeitado em `sqm.sh` (`ark_sqm_ifb_cake_mq_min_kbps=0`, `use_mq=0`, `ark_qos_egress_mq_eligible`), mas `qos-resources.sh:L109-L118` (`ark_qos_shaper_units`) ainda superestima `dl_children` em `ifb4*` multi-TXQ (`L2-P1-303`), e a denylist de `qos-resources.sh` omite `nss-dp`/`edma`/`asix`/`lan78xx` (`L2-P2-302`).
- **`AL-ARK-025` (`ark-pppoe-padt flush` apenas em `boot()`):** **RESPEITADO** em `ark-hardware-tune:L15-L20`.

### 3. Convergências Críticas de Datapath (Flowtable × nftables × SQM × `qosify`)
1. **Conflito Flowtable × `15-ark-dscp-priority.nft` (`L2-P1-102` ↔ `L2-P0-305`):** Em `net/core/dev.c` (`v6.6:L5412-5421`, `v6.12:L5526-5541`), a ordem de hooks na recepção é `sch_handle_ingress()` (`tc ingress` -> `ifb4*` -> CAKE) -> `nf_ingress()` (`NF_NETDEV_INGRESS` do flowtable -> `NF_STOLEN`) -> `NF_INET_PRE_ROUTING` (`15-ark-dscp-priority.nft` em `mangle - 5 = -155`). Portanto, embora o SW flowtable **não** contorne `tc`/SQM, todo fluxo offloadado (por `flow_offloading=1` ou por `ark_hybrid_ft` após **256 KiB**) **contorna integralmente** o wash DSCP de WAN (`L27-L28`), a demolição Dynamic Bulk de **128 MiB** (`L33-L36`), o anti-sequestro de **2 MiB** (`L45-L48`) e o restore de `ct mark` (`L52-L57`). Sob `flow_offloading_hw=1` (PPE/WED), até `tc` é pulado. Como alternativa arquitetural upstream do OpenWrt, **`qosify`** (`openwrt/qosify/qosify-bpf.c`) opera via **eBPF `cls_bpf` no hook `tc`**, executando **antes** de `NF_NETDEV_INGRESS`, classificando e lavando DSCP sem perder efetividade com SW flowtable e sem percorrer 30+ regras nftables por pacote.
2. **Bypass de limites por dispositivo (`L2-P0-101` ↔ `L2-P1-206`):** Tanto `hw-tune.sh:L1735` (`ark_sync_hybrid_flow_offload`) quanto `sqm.sh:L1452` (`sync_sqm_flow_offload`) greppam chaves UCI inexistentes (`dl_kbps`/`ul_kbps`) em `equipe_devices` em vez de `limit_enabled`/`limit_down`/`limit_up` (usadas por `devices.sh` e `common.sh:ark_has_active_device_limits`), permitindo que fluxos offloadados contornem limitadores de banda por dispositivo.
3. **Inversão de timeout Flowtable × Conntrack (`L2-P0-103` ↔ `L2-P1-107`):** `ark-hardware-tune:L90` define `nf_flowtable_udp_timeout=180` enquanto `99-ark-conntrack.conf:L9` define `nf_conntrack_udp_timeout_stream=120`. Em `nf_flow_table_core.c` (`flow_offload_fixup_ct`, v6.6 `L182-192`, v6.12 `L189-199`), `timeout = 120 - 180 = -60 -> 0`, expirando o mapeamento NAT UDP imediatamente no teardown; `nf_flowtable_tcp_timeout=1800` retém entradas mortas em flowtable/PPE por 30 min (60× default `30s`).
4. **Knobs inexistentes, inócuos ou com falha silenciosa comprovada:**
   - `/sys/module/mtk_eth/parameters/rx_dim_max_us` (`hw-tune.sh:L760`) — inexistente em `mtk_eth_soc.c` v6.6/v6.12 (`L2-P2-101`).
   - `iwlmld` em `/etc/modules.d/iwlwifi` (`hw-tune.sh:L971`) — inexistente em v6.6/v6.12 (`L2-P1-104`).
   - `iptables ! -i br-lan ! -i lo` e `! --dport 53 ! --dport 443` (`ark-hardware-tune:L324-325,L348-349`) — erro sintático fatal engolido por `2>/dev/null || true` (`L2-P0-102`).
   - Omissão de `noecn` em `tc qdisc replace ... fq_codel` (`ark-hardware-tune:L394-400`) — `sch_fq_codel` tem `ecn=true` por padrão (`L2-P1-103`).
   - Máscaras hex sem vírgula a cada 8 dígitos para `> 32` CPUs (`hw-tune.sh:L10-55`, `ark-hardware-tune:L22-38`) — `-EOVERFLOW` em `bitmap_parse()` (`L2-P1-101`).
   - `masquerade persistent` (`15-ark-dscp-priority.nft:L146-151`) — no-op para portas UDP/single-IP em `nf_nat_core.c` e sequestra `fw4` `srcnat` (`L2-P0-302`).
   - `chain ark_gaming_forward` (`sqm.sh:L568-571`) — 100% no-op no Netfilter (`L2-P1-201`).
   - Modo Turbo sem `nonat` contra `INGRESS_CAKE_OPTS="diffserv3 nat"` (`L2-P0-201`) e `grep -qw 'split-gso'` casando `'no-split-gso'` (`L2-P0-208`).
5. **Preservação de Estado (`saved_*`):** Violações sistêmicas em `ark_hw_disable_power_saving()` (`L2-P1-104`), `ark-hardware-tune` sem `stop()`/`saved_*` (`L2-P1-106`), `ark_sync_sqm_gaming_dns()` (`L2-P0-207`), `ark_sync_gaming_ports_and_bql()`/`sqm-waveform-aplus` (`L2-P1-205`) e `ark_hfsc_fqcodel.qos:sqm_stop()` fixando `txqueuelen 1000` em `pppoe-wan` (`L2-P1-307`).

---

## Achados do Lote

**Totais consolidados do Lote 2:** **19 P0 | 36 P1 | 23 P2** (**78 achados verificados**, zero falsos positivos).
- **Parte 1 (`L2-*-1xx`):** 4 P0 | 8 P1 | 8 P2 (20 achados)
- **Parte 2 (`L2-*-2xx`):** 9 P0 | 14 P1 | 10 P2 (33 achados)
- **Parte 3 (`L2-*-3xx`):** 6 P0 | 14 P1 | 5 P2 (25 achados)

| ID | Sev | Parte | arquivo:linhas | resumo | referência |
|---|---|---|---|---|---|
| `L2-P0-101` | **P0** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1735` (e `fw3` `L1546-L1547`) | `ark_sync_hybrid_flow_offload()` busca chaves UCI inexistentes (`dl_kbps`/`ul_kbps`) em `equipe_devices` em vez de `limit_enabled`/`limit_down`/`limit_up`, mantendo `ark_hybrid_ft` ativo e permitindo bypass completo dos limites por dispositivo via `NF_STOLEN` no hook `ingress`. | `net/netfilter/nf_flow_table_ip.c:L414-L459` (v6.12); `root/usr/lib/ark/modules/devices.sh:L804-L806,L2220-L2222`; `common.sh:L1937-L1949` |
| `L2-P0-102` | **P0** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L324-L325,L348-L349` | Regras `iptables` com sintaxe inválida (`! -i br-lan ! -i lo` -> `multiple -i flags not allowed`; `! --dport 53 ! --dport 443` -> `multiple --dport flags not allowed`) falham silenciosamente (`2>/dev/null \|\| true`), deixando `fw3` Low-Spec sem wash de WAN e sem classificação UDP gaming (além de faltar `ip6tables` e `fw3-resync.sh`). | `https://ipset.netfilter.org/iptables.man.html`; `https://ipset.netfilter.org/iptables-extensions.man.html` |
| `L2-P0-103` | **P0** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L90-L91` + `root/etc/sysctl.d/99-ark-conntrack.conf:L9` | `nf_flowtable_udp_timeout=180` excede `nf_conntrack_udp_timeout_stream=120`, fazendo `flow_offload_fixup_ct()` calcular `120 - 180 -> 0` e expirar imediatamente o conntrack UDP no teardown; `nf_flowtable_tcp_timeout=1800` (60× default 30s) prende fluxos TCP ociosos por 30 min em flowtable/HW PPE. | `net/netfilter/nf_flow_table_core.c` (v6.6 L163-L193, v6.12 L170-L200); `nf_conntrack_proto_tcp.c:L1615`; `nf_conntrack_proto_udp.c:L278`; `nf_conntrack-sysctl.rst:L220-L230` |
| `L2-P0-104` | **P0** | Parte 1 | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86-L88` + `root/etc/init.d/ark-hardware-tune:L478` + `root/etc/hotplug.d/net/90-ark-rps-tune:L91` | Colisão de lock `/tmp/ark-hardware-tune` em `ark_serialized_job` entre workers heterogêneos (`_ark_ht_pppoe_ifup` vs `ark_hardware_tune_apply`): sob corrida na reconexão PPPoE, o `.pending` re-executa o worker detentor e descarta silenciosamente o outro worker (perdendo calibração completa ou `ark_promote_cake_mq`). | `root/usr/lib/ark/serialized-job.sh:L3-L37` |
| `L2-P0-201` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1101-1102, L1118-1121, L2211, L2463, L2522-2524` | Modo Turbo (`besteffort flows`) apenas remove `nat` sem emitir `nonat`; `sqm-scripts` prepende `INGRESS_CAKE_OPTS="diffserv3 nat"`, mantendo `CAKE_FLOW_NAT_FLAG` ativo e anulando o fast-path `use_skbhash && !nat_enabled` no kernel (conntrack lookup em 100% dos pacotes) | `tohojo/sqm-scripts` `src/defaults.sh:L54`, `src/layer_cake.qos:L43-44`; `iproute2` `tc/q_cake.c:L182-185,L390-391`; Linux v6.12 `net/sched/sch_cake.c:L648-662` |
| `L2-P0-202` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1364, L1368, L1531-1534` | `apply_guest_tc_limit()` aplica `police burst 64kbit` (`8192 B`) em `br-guest` enquanto `ark_sync_lan_selective_offload()` força `gro on` + `gro_max_size 65536` em `br-*`, fazendo `tcf_police_act()` descartar 100% dos pacotes GRO > 8 KiB mesmo com balde cheio | `iproute2` `lib/utils_math.c:L110-111`; Linux v6.12 `net/sched/act_police.c:L288-290` |
| `L2-P0-203` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L557, L561-566` | Chain `ark_gaming_ports` (`fw4`) usa `iifname { "br-*", "lan*", "phy*" }`, casando portas DSA `lan*` desacopladas e promovidas a `wan2` (contradizendo `15-ark-dscp-priority.nft:L26`) e promovendo tráfego WAN2 não confiável `<= 512B` a `CS4` + `ct mark 0xa0` | `root/etc/nftables.d/15-ark-dscp-priority.nft:L26-28` |
| `L2-P0-204` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1547` | `ark_sync_lan_selective_offload()` executa `tc qdisc replace dev "$br_name" root fq_codel ...`, destruindo a raiz `mq` em NICs físicas LAN multi-fila e serializando todas as TXQs em um único lock | `root/etc/init.d/ark-hardware-tune:L395-399`; Linux v6.12 `net/sched/sch_fq_codel.c` |
| `L2-P0-205` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1469-1473` | `sync_sqm_flow_offload()` chama `nft delete flowtable inet fw4 ft \|\| return 1`, que falha com `-EBUSY` se `chain forward` ainda referenciar `@ft` (quando `changed=0` pulou `firewall reload`), abortando antes de desativar QSDK ECM e LAN selective offload | Linux v6.12 `net/netfilter/nf_tables_api.c:L8948-8951` |
| `L2-P0-206` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L2290-2312, L2394-2397, L2470-2562, L2608-2613` | `sqm-save-v2` não valida campos 7–10 (`linklayer`, `overhead`, `eqdisc_opts`, `iqdisc_opts`), gravando texto arbitrário que sofre word-splitting/globbing sem aspas no `tc` (`L255, L263, L323` e `layer_cake.qos:L26,L44`), e não possui backup/rollback de `/etc/config/sqm` em falha de restart | `tohojo/sqm-scripts` `src/layer_cake.qos:L26,L44`; `iproute2` `tc/q_cake.c:L302` |
| `L2-P0-207` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L68-118` | `ark_sync_sqm_gaming_dns()` viola Preservação de Estado: roda sempre que SQM liga (mesmo com `gaming_ports=0`), desabilita `https-dns-proxy`, apaga todos os servidores `dnsmasq` sem `saved_*`, impõe `allservers='1'` (`--all-servers`, contradizendo comentário `"sem rajada duplicada"`) e nunca restaura | `10-spec-driven-governance.md §1`; OpenWrt `24.10` `dnsmasq.init:L1015` |
| `L2-P0-208` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1144, L1149-1151, L2538, L2541-2543` | `grep -qw 'split-gso'` casa falsamente `'no-split-gso'` (hífen não é word-char); `ensure_sqm_section` esquece `iq_changed=1` em `L1150` e `sqm-save-v2` `L2542` deixa `split-gso` e `no-split-gso` juntos em QSDK ECM | POSIX `grep -w` + `iproute2` `tc/q_cake.c:L162-165` |
| `L2-P0-209` | **P0** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L54-65` | Em `cake_mq`, fallback `skbedit priority ${cake_handle}2` (`8001:2`) nunca casa nas sub-instâncias filhas `cake` porque `qdisc_create_dflt` cria filhos com `sch->handle == 0`; além disso, autocura `mirred` em `L60-65` é inalcançável quando `ingress ffff:` sumiu pois `L58` retorna `1` antes | Linux v6.12 `net/sched/sch_generic.c:L1002-1027`, `sch_cake.c:L1624-1627`; OpenWrt `25.12` `backport-6.12/700-01-v7.0-*.patch` |
| `L2-P0-301` | **P0** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L58,L45-48,L62-63,L98-101,L110-115` | Guarda `meta length > 256` em `L58` impede `return` em pacotes `<= 256B` (TCP/uTP/QUIC ACKs) de fluxos já classificados/evictados (`0x80`/`0x88`), fazendo `L62-101`+`L110-113` re-promoverem `ct mark` para `0xa0`/`0xa2` a cada ACK (oscilação/ping-pong entre tins e reordenação intra-fluxo) e obrigando 100% dos pacotes VoIP/gaming a reavaliar 34 regras. | `net/netfilter/nft_ct.c` (v6.12); `wiki.nftables.org` |
| `L2-P0-302` | **P0** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L146-151` | `chain ark_cone_nat` (`priority srcnat - 5` = 95) com `masquerade persistent` é 100% no-op para single-IP NAT e portas UDP (não implementa EIM/RFC 4787) e curto-circuita `nf_nat_inet_fn()`, sequestrando `fw4` `srcnat` (`100`) e mascarando indevidamente UDP em interfaces roteadas/DMZ/VPN/`option masq 0` fora da negação hardcoded. | `net/netfilter/nf_nat_masquerade.c:L67-74`, `net/netfilter/nf_nat_core.c:L548-573,L944-960` (v6.12); RFC 4787 |
| `L2-P0-303` | **P0** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L98-99,L110-111` | Lista UDP de "Competitive Gaming" captura 48.533 portas (`17000-65535`, ~74% do espaço UDP incluindo toda a faixa efêmera IANA 49152–65535 e Linux 32768–60999) + IPsec (`500, 4500`), promovendo BitTorrent/uTP aleatório, VPNs e QUIC não-443 ao Voice Tin (`CS4`/`0xa0`) e à fila RT `1:10` do HFSC. | `net/sched/sch_cake.c` (v6.12); `net/sched/sch_hfsc.c` (v6.12) |
| `L2-P0-304` | **P0** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L27-28,L33-36,L40,L150` | Wildcards de interface (`"br-*"`, `"wlan*"`, `"phy*"`, `"ap*"`, `"wg*"`, `"zt*"`, `"tailscale*"`, `"tun*"`, `"tap*"`, `"connectify*"`, `"docker*"`) dentro de sets anônimos quebram no `nftables 1.0.2` (OpenWrt 22.03 / Linux 5.10), abortando a carga atômica de toda a `table inet fw4` (incluída em `ruleset.uc:L107`) ou casando `"br-*"` literalmente (mascarando UDP da LAN `br-lan`). | `changes-nftables-1.0.3.txt:L14,18,24`; `openwrt-22.03/.../nftables/Makefile:L10`; `firewall4/ruleset.uc:L107` |
| `L2-P0-305` | **P0** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L19-116` | Sob `flowtable` SW (`flow_offloading=1`) ou `ark_hybrid_ft` (256 KB), `NF_NETDEV_INGRESS` retorna `NF_STOLEN` antes de `NF_INET_PRE_ROUTING (-155)`: wash WAN (`L27-28`), Dynamic Bulk 128 MB (`L33-36`), anti-sequestro 2 MB (`L45-48`) e restore `ct mark` (`L52-57`) são completamente contornados; em `flow_offloading_hw=1` (PPE/WED), até `tc` é pulado. | `net/core/dev.c:L5526-5541`, `net/netfilter/nft_flow_offload.c:L314-368`, `net/netfilter/nf_flow_table_ip.c:L414-473` (v6.6/v6.12); `Documentation/networking/nf_flowtable.rst:L15-25` |
| `L2-P0-306` | **P0** | Parte 3 | `root/etc/init.d/ark-firewall-guard:L40-47` | `user_theme` lido do UCI sem sanitização é interpolado em `[ -d "/www/luci-static/$user_theme" ]` e gravado em `luci.main.mediaurlbase` (path traversal `../../...` + ausência de prefixo `${ARK_ROOT:-}` em `/www/luci-static` e `uci`). | `openwrt/luci` `openwrt-24.10/.../etc/config/luci`; `openwrt.org/docs/guide-user/base-system/uci` |
| `L2-P1-101` | **P1** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L10-L55` + `root/etc/init.d/ark-hardware-tune:L22-L38` | Helpers de bitmask prometem suporte até 64 CPUs mas não inserem vírgula separadora a cada 8 dígitos hex (32 bits); para CPUs `32..63`, `bitmap_get_x32_reverse()` retorna `-EOVERFLOW` em `rps_cpus`, `xps_cpus` e `smp_affinity`. | `lib/bitmap-str.c:L433-L510` (v6.12); `lib/bitmap.c:L866-L942` (v6.6); `net/core/net-sysfs.c:L920` |
| `L2-P1-102` | **P1** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1424-L1450,L1795-L1802` | `ark_hybrid_ft` faz offload em 256 KiB via `NF_STOLEN` no hook `ingress`, contornando o wash DSCP de `prerouting` (`15-ark-dscp-priority.nft:L27-L28`, vazando DSCP do ISP após 256 KiB se CAKE não lavar) e anulando a demolição Bulk (`128 MiB -> CS1`, `L33-L36`); `L1795-L1802` inclui todas as portas `lan*` indiscriminadamente (até de `br-guest`/`br-iot`). | `net/netfilter/nf_flow_table_ip.c:L414-L459` (v6.12); `net/core/dev.c:L5530-L5539` (v6.12); `net/sched/sch_cake.c:L1614-L1620` (v6.12) |
| `L2-P1-103` | **P1** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L236-L248,L388-L400` | No tier `low`, omitir `ecn` não desativa ECN (`sch_fq_codel` tem `ecn=true` por padrão, exigindo `noecn`); com `subq_list=""`, `root handle 1: mq` sucede em NIC multi-queue deixando `32Mb`/`10240` default em roteador `<= 192 MB` RAM; nos demais tiers, forka `tc` 16–32× mesmo em NIC single-queue onde `mq` falhou (`-EOPNOTSUPP`). | `net/sched/sch_fq_codel.c` (v6.6 L468-L475, v6.12 L475-L484); `net/sched/sch_mq.c:L67-L95` (v6.6/v6.12) |
| `L2-P1-104` | **P1** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L859-L994` | `ark_hw_disable_power_saving()` sobrescreve destrutivamente `/etc/modules.d/iwlwifi` (apagando opções do usuário e inserindo `iwlmld`, inexistente em v6.6/v6.12) e não salva/restaura estado (`saved_*`) quando `power_save='1'` é reativado. | `drivers/net/wireless/intel/iwlwifi/iwl-drv.c:L2007`; `iwlwifi/mvm/ops.c:L46` (v6.12) |
| `L2-P1-105` | **P1** | Parte 1 | `root/etc/hotplug.d/net/90-ark-rps-tune:L1-L94` | Hotplug `net` nunca verifica `equipe_dashboard.hardware_tune.enabled='0'` (aplicando tuning mesmo desabilitado) e dispara `ark-hardware-tune reload` (+ `warmup`) para cada criação de `ifb*`/`pppoe*`. | `https://openwrt.org/docs/guide-user/base-system/hotplug` |
| `L2-P1-106` | **P1** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L73,L295-L300,L362-L374,L475-L487` | `tcp_limit_output_bytes=262144` reduz em 4× o default Linux 6.6/6.12 (`1048576`); escrita dupla/conflitante de `rps_cpus` ignorando `ark_is_packet_steering_enabled()` em `L365-L368`; restart síncrono de `uhttpd` dentro do caminho de RPC; ausência de `stop()` e de `saved_*` para restauração. | `net/ipv4/tcp_ipv4.c` (v6.6 L3244, v6.12 L3481); `Documentation/networking/ip-sysctl.rst:L1076-L1086` |
| `L2-P1-107` | **P1** | Parte 1 | `root/etc/sysctl.d/99-ark-conntrack.conf:L3,L7,L9` | Comentário da `L3` incorretamente atribui `nf_conntrack_max` a `ark-hardware-tune`; `close_wait=15` diverge de `system.sh` (`30`) e é agressivo para TCP half-closed; `udp_timeout_stream=120` fica abaixo do OpenWrt stock (`180`) e colide com `nf_flowtable_udp_timeout=180`; `system.sh` reescreve/deleta o arquivo omitindo `nf_conntrack_acct=1`. | `package/kernel/linux/files/sysctl-nf-conntrack.conf` (`openwrt-24.10`); `Documentation/networking/nf_conntrack-sysctl.rst` (v6.12) |
| `L2-P1-108` | **P1** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1367-L1422` | `ark_sync_packet_steering()` grava `network.globals.packet_steering` (seção nomeada) enquanto `/etc/init.d/packet_steering` lê `network.@globals[0].packet_steering`; em OpenWrt 22.03/23.05 não inibe `/etc/hotplug.d/net/20-smp-packet-steering`; loop redundante `L1413-L1418`; sem `saved_*`. | `package/network/config/netifd/files/etc/init.d/packet_steering:L17` (`openwrt-24.10` e `openwrt-25.12`) |
| `L2-P1-201` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L568-571` | `chain ark_gaming_forward` (`priority filter - 5; policy accept; ... accept`) é 100% no-op no Netfilter: `NF_ACCEPT` não pula `chain forward` do `fw4` (`priority 0`), desperdiçando CPU em todo pacote encaminhado | Linux v6.12 `net/netfilter/core.c:L625-629` (`nf_hook_slow`) |
| `L2-P1-202` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L561-564` | Regras UDP em `ark_gaming_ports` são redundantes (L563-564 é superconjunto estrito de L561-562, sem `return` -> dupla avaliação/marcação) e promovem quase todo UDP `<= 512B` para `CS4` + `ct mark 0xa0` persistente até 2 MB | `root/etc/nftables.d/15-ark-dscp-priority.nft:L45-53` |
| `L2-P1-203` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L857-860, L876-883` | Links `> 500 Mbps` recebem `rtt 20ms` (`target 1ms` < RTT real Internet -> *overdropping* e queda TCP single-flow em alto BDP) e perdem a flag `ingress` (`CAKE_FLAG_INGRESS`), deixando drops fora do shaper e permitindo enchimento de fila da OLT sob rajadas UDP | RFC 8289 §4.2; `iproute2` `tc/q_cake.c:L131-139,L319-322`; Linux v6.12 `net/sched/sch_cake.c:L503-526,L1534,L2147-2167` |
| `L2-P1-204` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L460` | BQL `limit_min=16384` fixo impede o DQL de encolher abaixo de 16 KiB em uplinks lentos, introduzindo 6,5–26,2 ms de bufferbloat permanente no anel TX abaixo do CAKE | Linux v6.12 `lib/dynamic_queue_limits.c`, `net/core/net-sysfs.c:L1510-1511` |
| `L2-P1-205` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L437, L450, L483, L622-628, L649-650, L1517, L1544-1546, L2171-2217` | Múltiplas violações de preservação de estado (`saved_*`): `nf_conntrack_udp_timeout{,_stream}` restaura defaults fixos `30/120`; `dev_weight=256`, `netdev_budget=1200`, `nlbwmon.refresh_interval=5m`, `ethtool -A off`, `ethtool -K tso on` e `sqm-waveform-aplus 1` nunca salvam/restauram estado original | `10-spec-driven-governance.md §1`; Linux v6.12 `net/netfilter/nf_conntrack_proto_udp.c:L28-29`, `net/core/sysctl_net_core.c:L394,L552` |
| `L2-P1-206` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1452, L1478, L1492-1495` | Com `equipe_devices` ativo ao desligar SQM, `sync_sqm_flow_offload()` mantém `flow_offloading=0` mas reativa QSDK ECM (`L1478`) e deleta permanentemente `sqm.ark_offload_snapshot` (`L1493`), perdendo o estado original do usuário | `10-spec-driven-governance.md §1` |
| `L2-P1-207` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1357, L1364, L1368` | `apply_guest_tc_limit()` instala dois policers independentes (`ip` e `ipv6`) permitindo bypass 2× de upload dual-stack, e usa `tbf` (`bfifo` tail-drop sem AQM + `burst 64kbit` forçando `tbf_segment()` em todo GSO > 8 KiB) | Linux v6.12 `net/sched/sch_tbf.c:L246-249,L436`, `net/sched/act_police.c` |
| `L2-P1-208` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1574-1796` | `ark_sqm_autorate_step()` corta DL e UL com a mesma amostra, corrompe curvas HFSC (`d 1ms`, sem piso `64kbit` -> `m2=0` ignorado pelo kernel), trata `loss_pct=100` sem `blackout_sec` como apagão curto (`0 <= 3`), mascara falhas `tc` reportando `ok:true` e não possui coletor conectado | Linux v6.12 `net/sched/sch_hfsc.c:L948-951`; `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L144-236` |
| `L2-P1-209` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1318, L2060, L2068, L2105-2106, L2117-2118, L2609-2610` | Rollback quebrado (`SC2015`: `&& uci delete \|\| uci set ...=__unset__` grava a string literal `__unset__` no UCI quando `delete` falha) e vazamento de commit parcial em `sqm-toggle` quando WAN1 commita via `ark_wan_sqm_sync_from_plan` (`L1318`) e WAN2 falha `L2060` | ShellCheck `SC2015`; `10-spec-driven-governance.md §1` |
| `L2-P1-210` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L2583-2599, L2647-2660, L2675-2691, L2695-2700` | `sqm-save-v2` (`L2597`) e `sqm-save` (`L2689`) chamam `ark_wan_plan_sync_from_sqm` *após* `uci commit sqm` (deixando `ark_margin_mode=exact` sem commit); `sqm-save` chama `ensure_sqm_section` *antes* de gravar novas velocidades e faz `restart` mesmo com SQM todo desligado | `root/usr/lib/ark/modules/sqm.sh:L1340` |
| `L2-P1-211` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L147-348` | `ark_promote_cake_mq()` aborta multi-WAN e pula `ark_sync_gaming_ports_and_bql` em `L228`, executa `/etc/init.d/sqm restart` dentro do loop de seções (`L264, L329, L332, L342`, derrubando `cake_mq` de WAN anterior já gravada no `.state`), aplica `mpu 64` em ATM sem `tcMPU`, desliga `rx-gro-list` globalmente mesmo com SQM off (`L182`) e omite `*_CAKE_OPTS` padrão | `tohojo/sqm-scripts` `src/defaults.sh:L12,L54-55`, `src/functions.sh:L403-423`, `src/layer_cake.qos:L26,L44` |
| `L2-P1-212` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L20-28, L36-44, L482-495, L1258, L1338, L1345, L2035, L2045, L2152-2154` | Vazamentos de sandbox `ARK_ROOT` (`L482-495` toca `eth0`/`ethtool`/`tc` reais em `ARK_SQM_TEST_BQL=1`; `L2035` remove `/tmp/ark-features.cache` do host; fallbacks `/etc/config/sqm` e `/etc/nftables.d/`), `ark_has_l4s_dscp` retorna true em `fw3` e `irqbalance-toggle 0` ignora `ARK_ROOT` e não grava `user_disabled=1` (`AL-ARK-021`) | `00-aprendizados-ativos.md` (`AL-ARK-021`) |
| `L2-P1-213` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L786-818, L1051-1053, L1107, L1985` | `squash_ingress=0` transforma `ensure_sqm_section` (`L1107`) e `ark_sqm_set_cake_ingress_mode` (`L1985`) em no-op silencioso sobre `iqdisc_opts`; `ingress_ecn`/`egress_ecn` são inócuos no `layer_cake.qos`/CAKE; `sqm_apply_upload_only` não seta `ark_dl_unlimited=1` (sendo revertido no próximo toggle) | `tohojo/sqm-scripts` `src/run-openwrt.sh:L75`, `src/functions.sh:L818-848`, `src/layer_cake.qos:L40` |
| `L2-P1-214` | **P1** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1920-2016` | `ark_sqm_select_engine()` e `ark_sqm_set_cake_ingress_mode()` commitam `equipe_dashboard` no rollback em vez de `uci revert`, chamam `ark_sqm_restart_checked` no rollback mesmo com SQM desligado e removem `$stage` antes de `ark_promote_cake_mq` | `root/usr/lib/ark/modules/sqm.sh:L1946-1965, L1996-2014` |
| `L2-P1-301` | **P1** | Parte 3 | `root/usr/lib/ark/qos-resources.sh:L39-46` | `ark_qos_mq_candidate()` usa `grep -qw cake_mq /proc/kallsyms` (nunca casa `cake_mq_qdisc_ops`/`cake_mq_init` porque `_` é caractere de palavra em `-w`) e `grep -qa` em `sch_cake.ko*` (falha em módulos comprimidos `.ko.xz`/`.ko.zst`/`.ko.gz`). | POSIX `grep -w`; `openwrt/main/.../netsupport.mk:L840-847` |
| `L2-P1-302` | **P1** | Parte 3 | `root/usr/lib/ark/qos-resources.sh:L25-33` | `ark_qos_module_present()` não consulta `modules.builtin` nem `/proc/modules` nem subdiretórios `/lib/modules/<kver>/kernel/net/sched/`: módulos `act_pedit`, `act_csum`, `act_ctinfo`, `sch_cake` não têm `module_param` no kernel v6.12 e geram falso negativo quando compilados built-in (`=y`). | `net/sched/act_pedit.c`, `act_csum.c`, `act_ctinfo.c`, `sch_cake.c` (v6.12) |
| `L2-P1-303` | **P1** | Parte 3 | `root/usr/lib/ark/qos-resources.sh:L93,L109-118` | `ark_qos_shaper_units()` omite `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` no `uci show sqm` e superestima `dl_children` em `ifb4*` multi-TXQ mesmo com `ark_ifb_mq_min_kbps=0` (contrariando AL-ARK-024 e reduzindo `memlimit` por N×). | `openwrt.org/docs/guide-user/base-system/uci`; AL-ARK-024 (`modules/sqm.sh:L886-895`) |
| `L2-P1-304` | **P1** | Parte 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L187-210` | Bloco `if [ "$dir_mode" = "ingress" ]` sobrescreve incondicionalmente os parâmetros AQM calibrados em `L141-182` para `mobile_starlink`/`lte`/`5g` e `dhcp_cable`, aplicando targets de fibra (`2.5ms/50ms`) em links Starlink de alto jitter. | `net/sched/sch_fq_codel.c` (v6.6/v6.12) |
| `L2-P1-305` | **P1** | Parte 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L72-77` | `ark_hfsc_detect_wan_profile()` avalia flags globais (`starlink_mode`/`starlink_telemetry.global.enabled`) antes do `saved_preset` por WAN (`L78`), corrompendo o perfil de WANs de Fibra/Cabo em cenários Multi-WAN com backup Starlink. | `tohojo/sqm-scripts/src/run-openwrt.sh` (seções por interface `sqm`); `openwrt.org/docs/guide-user/base-system/uci` |
| `L2-P1-306` | **P1** | Parte 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L261-273` | Sobrescrita hardcoded de `stab_args` quando casa `*:pppoe*` + `*"mpu 64"*` (ou `*"overhead 34"*`) destrói `linklayer atm`, `STAB_MTU` e `OVERHEAD` explícitos do usuário em ADSL/VDSL PPPoE. | `tohojo/sqm-scripts/src/functions.sh:L385-397` |
| `L2-P1-307` | **P1** | Parte 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L344` (+ `L239-256`) | `sqm_stop()` fixa `txqueuelen 1000` sem `saved_*`, violando preservação de estado e multiplicando por 333× o default do kernel (`3`) em interfaces `pppoe-wan` (bufferbloat severo ao parar SQM). | `drivers/net/ppp/ppp_generic.c:L1639` (v6.12); `tohojo/sqm-scripts/src/functions.sh:L500-505` |
| `L2-P1-308` | **P1** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L5-17,L33-36` | Dynamic Bulk (`L33-36`) testa `ct mark & 0x80 == 0`, tornando fluxos evictados de Voice/Video (`0x80` em `L45-48`) permanentemente imunes à demote para CS1; sets `@ark_bulk_v4`/`@ark_bulk_v6` omitem `inet_proto`, permitindo colisão TCP/UDP na mesma chave. | `net/netfilter/nft_limit.c:L17-62` (v6.12) |
| `L2-P1-309` | **P1** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L62-63` + `ark_hfsc_fqcodel.qos:L291` | Contradição L4S (RFC 9332): `ECT(1)` promovido para `CS4` entra na folha `1:10` do HFSC que possui `noecn` (impedindo marcação CE), e promove fluxos QUIC Apple iOS/macOS (`ECT(1)`) ao Voice Tin (`0xa0`). | RFC 9332 §2; `net/sched/sch_fq_codel.c:L360-365,L403-415` (v6.12) |
| `L2-P1-310` | **P1** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L136-139,L142-143` | `ark_dscp_output` marca `FIN` sem limite de tamanho para `CS5` (reordenação intra-fluxo em serviços locais e downgrade de DNS/DoH TCP `cs6` -> `cs5`) e promove todo tráfego 443 do UID compartilhado `65534` (`nobody`) para `CS6` sem limite de tamanho. | RFC 4594 §3.1; `openwrt/packages/.../https-dns-proxy.init:L276` |
| `L2-P1-311` | **P1** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L66-77,L87,L89,L93,L95` | Regras sem `iifname`/`ct state established`/`meta length` permitem a atacantes externos na WAN injetar ICMP/DNS/NTP 1500B em `CS6`, `udp sport 3478-3497/5349/8801-8810` em `AF41` e `udp sport 5060-5061/50000-50100` em `CS4`, furando o wash WAN de `L27-28`. | RFC 4594; `root/etc/nftables.d/15-ark-dscp-priority.nft:L27-28` |
| `L2-P1-312` | **P1** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L40` + `ark_hfsc_fqcodel.qos:L13-48` | Fast-path WAN (`L40`) cobre apenas TCP — 100% dos downloads QUIC/HTTP3 UDP (< 128 MB) atravessam ~30 regras nftables a 65k+ pps; no HFSC, 13 filtros `u32` lineares são percorridos em todo pacote TCP normal antes de cair em `default 20`. | `net/sched/sch_hfsc.c:L1131-1176`; `openwrt/qosify/qosify-bpf.c` |
| `L2-P1-313` | **P1** | Parte 3 | `root/usr/lib/ark/qos-ingress.sh:L19-20` + chamador `modules/sqm.sh:L54-58` | Fallback `skbedit priority "${cake_handle}2"` mapeia tin 1 (Bulk) em `diffserv8`/`precedence` (`normal_order`) e não casa handles dos qdiscs filhos sob `cake_mq` em `ifb4*`. | `net/sched/sch_cake.c:L361-362,L1624-1628,L2404,L2447` (v6.12) |
| `L2-P1-314` | **P1** | Parte 3 | `root/etc/init.d/ark-firewall-guard:L4,L6,L38-63` | `USE_PROCD=1` sem `procd_open_instance` registra serviço vazio (`0` instâncias) em `start`/`reload` (`running`/`status` sempre inativo); mutação UCI de tema (`luci`, `equipe_dashboard`) ocorre no guarda de firewall sem `ark_mutation.lock` e grava chaves não-padrão em `/etc/config/luci`. | `openwrt-24.10/package/base-files/files/etc/rc.common:L121-142` |
| `L2-P2-101` | **P2** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L733-L794` | Knob morto `/sys/module/mtk_eth/parameters/rx_dim_max_us` (`L760`, inexistente em v6.6/v6.12); filtro NAPI (`L766`) omite `enp*`/`eno*`/`ens*`/`wan*`/`sfp*`; `$NF` em `L734` perde IRQs compartilhados; regex USB BDF sem escape de `.` e sem `xhci-hcd`. | `drivers/net/ethernet/mediatek/mtk_eth_soc.c:L34-L36`; `net/core/dev.c:L1432`; `drivers/usb/host/xhci-pci.c:L171` (v6.12) |
| `L2-P2-102` | **P2** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1341-L1343` | Escrita não-atômica em `/tmp/ark_rxhash_${phys_dev}.saved` sem validação de `$phys_dev` contra `/`/`..` (embora o diagnóstico de `skb->hash` em PPPoE esteja 100% correto no kernel). | `drivers/net/ppp/ppp_generic.c:L2519`; `net/core/skbuff.c:L6112-L6133`; `net/core/dev.c:L4636` (v6.12) |
| `L2-P2-103` | **P2** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L22-L38,L163-L165` | `ark_calculate_rps_mask()` duplicada de `common.sh:L924-L940` e usada apenas em mensagem `logger` enganosa (`RPS Mask: f`). | Governança `10-spec-driven-governance.md` §2 |
| `L2-P2-104` | **P2** | Parte 1 | `root/etc/init.d/ark-hardware-tune:L64,L106-L110` | Parâmetro `mem_kb` não utilizado em `ark_tune_tcp_stack()`, 8 ocorrências `SC2155`, e `cronloglevel='9'` forçado globalmente em flash sem `saved_*`. | `package/utils/busybox/files/cron:L31` (`openwrt-24.10`) |
| `L2-P2-105` | **P2** | Parte 1 | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L28,L56-L58,L75-L80` | Chamadas `uci -q` em `L28` e `L56-L58` ignoram `ARK_ROOT`; ramo `ifup` (`L75`) não tem fallback `proto=pppoe` quando `$DEVICE` vem vazio (diferente de `ifdown` `L28`). | `https://openwrt.org/docs/guide-user/base-system/hotplug` |
| `L2-P2-106` | **P2** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1080,L1096-L1118` | `ark_hw_collect_offload_telemetry()` inclui `mt7921e` (sem `wed_enable`) e não reseta `cfg_hit` por módulo no loop `L1096-L1118`. | `drivers/net/wireless/mediatek/mt76/mt7915/mmio.c:L17`; `mt7996/mmio.c:L18` (v6.12) |
| `L2-P2-107` | **P2** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L1955-L1958,L2126-L2131` | Limpeza de `RTS=512` em `ark_hw_apply_wifi_aql()` consulta `radio${radio_idx}` em vez de `$matched_radios`; opt-out `wifi6_accel=0` não restaura AQL/AQM salvos. | `net/mac80211/debugfs.c:L116-L357,L674` (v6.12) |
| `L2-P2-108` | **P2** | Parte 1 | `root/usr/lib/ark/hw-tune.sh:L327-L345` (e loops `uci`/`awk`) | `ark_hw_apply_budget_usecs()` não sanitiza `$target` não-numérico antes de `-lt`; forks repetidos de `uci`/`awk` em hotplug/loops. | `net/core/sysctl_net_core.c` (`linux-6.6.y:L34,L617`, `linux-6.12.y:L37,L584`) |
| `L2-P2-201` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L364-377` | Código morto `_ark_sqm_is_high_band()` (0 chamadores) com suposição frágil `phyN -> radioN` incompatível com Wi-Fi 7 single-wiphy multi-band | Linux v6.12 `mac80211` multi-radio wiphy |
| `L2-P2-202` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L685-784` | `get_system_hardware_sqm_audit()` duplica detecção PPE (`common.sh:ark_has_ppe_offload`), fixa `wan1`, ignora `packet_steering='2'` do OpenWrt 24.10+ e não aplica `json_escape` em todos os campos string | OpenWrt `24.10` `packet-steering.uc:L24-27`; `10-spec-driven-governance.md §2` |
| `L2-P2-203` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L991-1017, L1157-1160` | `ark_qdisc_opt_swap()` omite pares `bandwidth`/`fwmark` e remove `ether-vlan` repetido (QinQ); `ensure_sqm_section` omite presets `internet`/`oceanic`/`satellite`/`interplanetary` e seta `iq_changed=1` mesmo sem alteração | `iproute2` `tc/q_cake.c:L31-40,L117,L283-286,L336` |
| `L2-P2-204` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L844-884` | Assinatura invertida entre `ark_sqm_ingress_rtt_opt($sec, $down)` e `ark_sqm_ingress_mode_opt($down, $sec)` + fallback indevido `sqm.wan1.download` ao consultar `wan2` sem download | `root/usr/lib/ark/modules/ezsetup.sh:L898,L927` |
| `L2-P2-205` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L939-943, L958` | `ark_sqm_ingress_diffserv_cutoff_kbps()` devolve `2500000` sempre que `ark_ifb_mq_min_kbps > 0` mesmo se `download < ifb_min`; wildcard `0xd4*` inclui `0xd46` (Cortex-A510 LITTLE) | Linux v6.12 `arch/arm64/include/asm/cputype.h:L68-91` |
| `L2-P2-206` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1798-1813` | `ark_sqm_autorate_status()` fixa `wan1`, dispara 7 forks `awk` com fallback `\|\| echo` morto (`awk` sempre sai `0`) e não escapa `last_action` em JSON | BusyBox `ash` / POSIX `awk` |
| `L2-P2-207` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1878-1889` | `ark_sqm_sync_memory_limits()` ignora filas `cake` legadas sem `ark_engine='cake'` e deixa espaço inicial em `sed` quando `memlimit` é o primeiro token | `iproute2` `tc/q_cake.c:L329-335` |
| `L2-P2-208` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L2038-2728` | `sqm-save-v2` `L2378` não desativa filas stock não-`wan*` (ex.: `eth1`); `sqm-gaming-ports` passa args `"1"`/`"0"` mortos; `handle_sqm` falta ramo `*)`, usa `exit` dentro de biblioteca (quebrando `ezsetup.sh:L325`) e vaza ~18 globais não-`local` | `root/usr/lib/ark/modules/ezsetup.sh:L325`; `10-spec-driven-governance.md §1` |
| `L2-P2-209` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L15-18, L53, L149, L388, L404-405, L553, L584, L686..2492, L1357, L1364, L1781` | Higiene POSIX/ShellCheck e atomicidade: 7 variáveis não usadas (`SC2034`), 15× `SC2155`, escritas não-atômicas/caminhos fixos em `/tmp/*.{state,log,nft,sh}`, `${ARK_ROOT:+-c ...}` sem proteção a espaços, e `ark_has_cake_mq()` não verifica suporte no binário `tc` | `shellcheck -s sh`; OpenWrt `25.12` `001-1-tc-cake-add-cake_mq-support.patch` |
| `L2-P2-210` | **P2** | Parte 2 | `root/usr/lib/ark/modules/sqm.sh:L1193-1200, L1212-1218, L1227-1253, L1310-1316, L1899-1911` | Globs frouxos `wan[0-9]*`, octal `0[0-9]*` em `ark_sqm_calc_rate_with_margin`, overhead PPPoE alternando `34`/`44` por velocidade `> 500 Mbps` (inconsistente com `L1194`), e recomputação redundante sem lock em `get_sqm_resource_plan` | Linux v6.12 `net/sched/sch_cake.c:L1301-1314` |
| `L2-P2-301` | **P2** | Parte 3 | `root/usr/lib/ark/qos-ingress.sh:L3-5,L10,L23` + `qos-resources.sh:L164` | `_ARK_QOS_INGRESS_LOADED=1` definido antes do `. qos-resources.sh \|\| return 1`; `modprobe -q` executado mesmo com `ARK_ROOT` preenchido; validação de `$fallback` aceita string sem `:`. | POSIX Shell Command Language (`V3_chap02.html` dot/return); `iproute2/tc/q_cake.c` |
| `L2-P2-302` | **P2** | Parte 3 | `root/usr/lib/ark/qos-resources.sh:L53,L57,L67,L76,L140-141,L162,L178-179` | Padrão `gretap*` sombreado por `gre*` (`SC2221/SC2222`); 3 linhas mortas `L57/L67/L76`; falta `nss-dp`/`edma`/`asix`/`lan78xx` na denylist; `ark_qos_install_ctinfo` sem validação de args e sem `SILENT=1` no rollback; `ark_qos_direction_budget_bytes` sem validação de `$units > 0`. | `shellcheck -s sh`; `tohojo/sqm-scripts/src/functions.sh:L145-158` |
| `L2-P2-303` | **P2** | Parte 3 | `root/usr/lib/sqm/ark_hfsc_fqcodel.qos:L8,L10-11,L34,L44-47,L51,L58-64,L131,L137,L244-255,L291,L294,L297-302,L313-315,L324,L336-338,L342-347` | 4 filtros `u32` mortos UDP 443 -> `1:20` (`L44-47`); `u32` assume IPv4 `IHL==5` (`L34,L36-39`); variáveis mortas `total_ram_kb`/`ce_thresh`/`proto`; chamadas `$IP`/`$TC` sem `SILENT=1` geram `sqm_error` em kernels < 6.3 (`gso_ipv4_max_size`); `L294` ignora `IECN=NOECN`; caminho `/usr/lib/ark/modules/sqm.sh` hardcoded; `return 1` no top-level não aborta `start-sqm:L53`; expansões `SC2086`; `wan..wan4` hardcoded e `uci` sem `-c "$ARK_ROOT/etc/config"`; `do_modules`/`verify_qdisc` duplicados em `sqm_prepare_script`. | `tohojo/sqm-scripts/src/start-sqm:L53`, `src/functions.sh:L145-158,L441-450`; `iproute2/tc/f_u32.c:L521-526` |
| `L2-P2-304` | **P2** | Parte 3 | `root/etc/init.d/ark-firewall-guard:L6-59` | Variáveis globais sem `local` (`adblock_en`, `adguard_en`, `customized`, `user_theme`, `current_theme`); `. common.sh` sem `\|\| return 1`; `pgrep -f` amplo (sujeito a falsos positivos); `${ARK_ROOT}` sem `:-` em `L32`. | POSIX Shell Command Language (`V3_chap02.html`); `openwrt-24.10/.../etc/rc.common` |
| `L2-P2-305` | **P2** | Parte 3 | `root/etc/nftables.d/15-ark-dscp-priority.nft:L23-25,L76,L104-107,L111,L114-115` | Comentário `L23-25` incorreto sobre `sch_cake.c` (verificado em v5.15/v6.6/v6.12 que `wash` executa *antes* de `besteffort`); portas DHCPv6 `546,547` na regra IPv4 `L76`; P2P `L104-107` sem `sport` e sem persistir `ct mark` em conexões entrantes (`L114-115`); typo no comentário `L111` (`AF41/CS4`); `iifname "br-*"` exclui LANs roteadas e Roadwarrior VPN (`wg*`). | `net/sched/sch_cake.c:L1614-1619` (v6.12) / `L1628-1633` (v5.15, v6.6) |

---

## Referências consultadas

Todas as **155 URLs primárias únicas** abaixo foram efetivamente abertas e verificadas (HTTP 200) ao longo das Partes 1, 2 e 3:

### Linux Kernel (git.kernel.org — tags v5.15, v6.6, v6.12, linux-6.6.y, linux-6.12.y) (81)

- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/sysctl/net.rst?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_flowtable.rst?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/scaling.rst?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/arm64/include/asm/cputype.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/amd-pstate.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/cpufreq.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/cpufreq/intel_pstate.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_eth_soc.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_ppe_debugfs.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ethernet/mediatek/mtk_wed_debugfs.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ifb.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/ppp_generic.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/usb/r8152.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/iwl-drv.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/intel/iwlwifi/mvm/ops.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/debugfs.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/mmio.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7915/mmio.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/wireless/mediatek/mt76/mt7996/mmio.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/pci/pcie/aspm.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/usb/core/hcd.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/usb/host/xhci-pci.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/linux/dynamic_queue_limits.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/mac80211.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/sch_generic.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/uapi/linux/netfilter/nf_nat.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/uapi/linux/netfilter_ipv4.h?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap-str.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/bitmap.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/lib/dynamic_queue_limits.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/dev.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/rtnetlink.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/skbuff.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.12.y`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=linux-6.6.y`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/sysctl_net_core.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ethtool/common.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_ipv4.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_ipv4.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/mac80211/debugfs.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/core.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_tcp.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_proto_udp.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_standalone.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_conntrack_standalone.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_core.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_flow_table_ip.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_nat_core.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_nat_masquerade.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nf_tables_api.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_ct.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_flow_offload.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/netfilter/nft_limit.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_csum.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_ctinfo.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_mirred.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_pedit.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/act_police.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_api.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_cake.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_fq_codel.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_generic.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_hfsc.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_hfsc.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_mq.c?h=v6.12`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_mq.c?h=v6.6`
- `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/sched/sch_tbf.c?h=v6.12`

### iproute2 (git.kernel.org — tc/lib) (18)

- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils_math.c`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/lib/utils_math.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/f_u32.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_csum.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_ctinfo.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_mirred.c`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_pedit.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/m_police.c`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/p_ip.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/p_ip6.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_cake.c`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_cake.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_fq_codel.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_hfsc.c?h=v6.12.0`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/q_tbf.c`
- `https://git.kernel.org/pub/scm/network/iproute2/iproute2.git/plain/tc/tc_util.c`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/utils/iproute2/patches/001-1-tc-cake-add-cake_mq-support.patch`

### OpenWrt (openwrt/openwrt, openwrt/firewall4, openwrt/packages, openwrt/luci, openwrt/qosify, openwrt.org) (37)

- `https://openwrt.org/docs/guide-user/base-system/hotplug`
- `https://openwrt.org/docs/guide-user/base-system/uci`
- `https://openwrt.org/docs/guide-user/firewall/firewall_configuration`
- `https://openwrt.org/docs/guide-user/firewall/firewall_configuration#includes_for_2102_and_earlier_with_fw3`
- `https://openwrt.org/docs/guide-user/network/uci_manage_interfaces`
- `https://openwrt.org/docs/guide-user/network/wifi/basic`
- `https://openwrt.org/docs/techref/initscripts`
- `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/rule.uc`
- `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`
- `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`
- `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
- `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/modules/luci-base/root/etc/config/luci`
- `https://raw.githubusercontent.com/openwrt/openwrt/main/package/network/config/qosify/Makefile`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-22.03/package/network/utils/nftables/Makefile`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/modules/netsupport.mk`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/packet_steering`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-01-v7.0-net-sched-Export-mq-functions-for-reuse.patch`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-03-v7.0-net-sched-sch_cake-Add-cake_mq-qdisc-for-using-cake-.patch`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-04-v7.0-net-sched-sch_cake-Share-config-across-cake_mq-sub-q.patch`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/700-05-v7.0-net-sched-sch_cake-share-shaper-state-across-sub-ins.patch`
- `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/target/linux/generic/backport-6.12/701-02-v7.0-net-sched-sch_cake-fixup-cake_mq-rate-adjustment-for.patch`
- `https://raw.githubusercontent.com/openwrt/packages/master/net/https-dns-proxy/Makefile`
- `https://raw.githubusercontent.com/openwrt/packages/master/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
- `https://raw.githubusercontent.com/openwrt/packages/master/net/sqm-scripts/Makefile`
- `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3`
- `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/sqm-scripts/Makefile`
- `https://raw.githubusercontent.com/openwrt/qosify/master/qosify-bpf.c`

### sqm-scripts upstream (tohojo/sqm-scripts) (8)

- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/layer_cake.qos`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/piece_of_cake.qos`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/simple.qos`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/start-sqm`
- `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/stop-sqm`

### Netfilter, nftables, iptables, POSIX e RFCs (IETF) (11)

- `https://ipset.netfilter.org/iptables-extensions.man.html`
- `https://ipset.netfilter.org/iptables.man.html`
- `https://man7.org/linux/man-pages/man8/iptables.8.html`
- `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`
- `https://wiki.nftables.org/wiki-nftables/index.php/Flowtables`
- `https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`
- `https://www.netfilter.org/projects/nftables/files/changes-nftables-1.0.3.txt`
- `https://www.rfc-editor.org/rfc/rfc4594.txt`
- `https://www.rfc-editor.org/rfc/rfc4787.txt`
- `https://www.rfc-editor.org/rfc/rfc8289.txt`
- `https://www.rfc-editor.org/rfc/rfc9332.txt`
