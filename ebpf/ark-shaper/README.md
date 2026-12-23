# Frente C — `ark-shaper v2`: Dataplane Híbrido eBPF EDT + `sch_fq` & Controlador `#![no_std]` em Rust

> **AVISO DE ISOLAMENTO (ARK-Lab P&D Offline):** Este diretório faz parte exclusivamente do laboratório isolado `ARK-Lab/`. Nenhum artefato daqui deve ser enviado a repositórios remotos ou aplicado em roteadores físicos sem aprovação explícita.

---

## 1. Visão Geral & Motivação Arquitetural

No `sch_cake` tradicional, todo pacote passa por hash associativo de 8 vias, escalonador DRR/deficit por tin, AQM COBALT, `skb_gso_segment()` em software (`split-gso`) e um `qdisc` root spinlock global (ou sincronização entre filas no `cake_mq`), gerando alto custo de CPU e milhares de interrupções `HRTIMER/s` por gigabit em SoCs ARM Cortex-A53.

O **`ark-shaper`** substitui a modelagem monolítica baseada em filas bloqueantes pelo paradigma **EDT (*Earliest Departure Time*)** acoplado ao `sch_fq` (`mq + fq` multi-fila) do Linux `6.12`:

1. **Execução `TCX` Lockless com Chaining Seguro (`BPF_TCX_EGRESS` + `TC_ACT_UNSPEC`)**: `ark_shaper_tc.bpf.c` roda diretamente em `sch_handle_egress()` via RCU antes de qualquer lock de `qdisc` e retorna `TC_ACT_UNSPEC` (`TCX_NEXT`) nos pacotes admitidos, encadeando sem atrito com programas `TC`/`TCX` co-residentes como o **`einat-ebpf`**.
2. **Cobertura Universal L2/L3/L4 (`v2`)**: parser para Ethernet (`IPv4`, `IPv6`, até 2 tags `802.1Q`/`802.1AD`, `ETH_P_PPP_SES`) e interfaces L3 puras `ARPHRD_PPP` (`pppoe-wan`), extraindo portas/SPIs em `TCP`, `UDP`, `SCTP (132)`, `UDP-Lite (136)`, `DCCP (33)`, `ESP (50)`, `AH (51)`, `ICMP` e `ICMPv6` (mais hash 3-tupla para `GRE`, `IPIP`, `SIT`, `IGMP`, `OSPF`) e protegendo quadros críticos (`ARP`, `802.1X PAE`, `LLDP`, `PPP LCP/IPCP`, `ICMPv6 ND/RA` e **Path MTU Discovery** `ICMP Frag-Needed` / `ICMPv6 Packet-Too-Big`) com zero drop.
3. **Relógio Virtual EDT Lock-Free em Ponto Fixo Q32**: calcula `wire_bytes = pkt_len + overhead_bytes * gso_segs` (usando `skb->wire_len` do kernel para contabilização exata de super-pacotes GSO) e `delay_ns = ((p_hi + p_lo + 0x8000ULL) >> 16)` **sem divisão de 64 bits** (`0,1 Mbps..100 Gbps`, erro `<= 0,5 ns`), avançando `horizon_ns` via instrução atômica ARM64 `CMPXCHG` (`__sync_val_compare_and_swap`).
4. **Boost Universal até Full-MTU (`1.600 B`) & Teto Agregado de `25%` (`v2`)**: um mapa `BPF_MAP_TYPE_LRU_HASH` de **4.096 fluxos** rastreia créditos de cadência por fluxo 5-tupla (`init = 3.600 B`, `max = 4.800 B`, recarga `~183 B/ms ≈ 1,46 Mbps` normal / `~488 B/ms` high-DSCP) para **qualquer pacote não-GSO até `1.600 B` (`56 B`, `600 B`, `1.380 B`, `1.500 MTU`)**. Fluxos esparsos recebem **`skb->tstamp = now`** + **`skb->priority = 6` (banda 0 do `sch_fq`)**, nunca sofrem drop CoDel enquanto `credit_bytes >= 0`, possuem horizonte elástico `4× max_ns` (`100 ms`) e são protegidos contra *SYN/connection floods* pelo orçamento global `sparse_budget_ns` (`<= 25%` da banda do link).
5. **Escudo Anti-Torrent / P2P Swarm (`ark_swarm_map`, `512` entradas, `v2`)**: detecta portas locais de alto *fanout* (`µTP`/DHT BitTorrent comunicando com `>= 6` destinos/portas distintos em `250 ms` com `port_credit < 0`, ou `>= 12` peers em rajada, isentando DNS/NTP/DHCP/ICMP), bloqueando o boost esparso de novos peers daquela porta, rebaixando-a para a **Banda 2 (`ARK_PRIO_BULK`)** do `sch_fq` com alvo AQM mais estrito (`3,75 ms`; `2,5 ms` para `DSCP CS1/LE`) e contabilizando `swarm_demoted`.
6. **AQM Per-Flow COBALT-lite + ECN Nativo**: entre `target_sojourn_ns` (`5 ms`) e `max_sojourn_ns` (`25 ms`), cada fluxo *bulk* (`credit_bytes < 0`) mantém estado CoDel individual (`next_mark_ns`, `mark_count`, com reset automático após `dt > interval_ns`). Fluxos `ECT(0)`/`ECT(1)` recebem marcação lossless **`bpf_skb_ecn_set_ce(skb)`**; fluxos `Not-ECT` recebem descartes espaçados *antes* de avançar `horizon_ns`; acima de `max_sojourn_ns`, `TC_ACT_SHOT` protege o horizonte rígido.
7. **Escalonamento Multi-Core `mq + sch_fq` + Auto-Escala Multi-Gigabit de TSO/GSO (`16 KB / 32 KB / 64 KB`)**: em interfaces multi-TXQ (`veth` 4Q, `eth1` QDMA ou `pppoe-wan` 4Q da Frente B), `ark-shaperd` instancia `sch_mq` com um `sch_fq` independente por fila TX (`timer_slack 10us`, `nopacing`) e escala automaticamente `gso_max_size` e `gso_ipv4_max_size` em `attach`, `set-rate` e `autorate` (`<= 1200 Mbps -> 16384 B`, `<= 3000 Mbps -> 32768 B`, `> 3000 Mbps -> 65536 B`).
8. **Controlador & Autorate `#![no_std]` em Rust (`ark-shaperd`, `129.3 KiB` estático)**: binário `aarch64-unknown-linux-musl` 100% estático, **zero crates externas**, com carregador ELF64 relocável próprio, syscalls `bpf(2)` diretos, bytecode eBPF `v2` embutido e malha fechada `autorate` (`probe_up` / `step_down` / `decay_base`).

---

## 2. Estrutura do Diretório

```text
02-ark-shaper-ebpf-rust/
├── bpf/
│   ├── ark_shaper_common.h       # ABI C <-> Rust compartilhada (cfg, edt_state, flow, telemetry)
│   └── ark_shaper_tc.bpf.c       # Dataplane eBPF SEC("tc") (Ethernet/VLAN/PPPoE-Ses/ARPHRD_PPP)
├── rust/ark-shaperd/
│   ├── Cargo.toml                # Zero dependências, opt-level="z", lto=true, panic="abort", strip=true
│   └── src/
│       ├── abi.rs                # Structs #[repr(C)] com asserts estáticos + ponto fixo inteiro
│       ├── bpf_sys.rs            # Wrappers diretos __NR_bpf (280), TCX, bpffs e libc musl
│       ├── elf_loader.rs         # Parser/relocador ELF64 R_BPF_64_64 sem libbpf/libelf
│       └── main.rs               # CLI (#![no_std] + alloc): attach, set-rate, status, autorate, detach
├── scripts/
│   ├── build.sh                  # Build offline reproduzível via ark-lab-builder:local + gate < 400 KB
│   ├── udp_probe60.c             # Sonda dual-thread CLOCK_MONOTONIC (UDP 60 Hz + ICMP 25 Hz em JSON)
│   └── bench_ark_shaper.sh       # Suite 4-vias (3 reps) + set-rate + ECN + autorate + PPPoE 4Q (porta 22242)
└── results/
    └── ark_shaper_benchmark.json # Relatório completo certificado na VM ARM64 HVF 4-vCPU (Linux 6.12.122)
```

---

## 3. Verificação de Compilação, Tamanho Binário e Verificador BPF

Compilado via `bash scripts/build.sh` em `ark-lab-builder:local` (`clang 18.1.3` + `rustc 1.100.1`):

| Artefato (`v2`) | Formato | Tamanho Exato | Teto / Gate | Status |
|---|---|---:|---:|---|
| `bpf/ark_shaper_tc.bpf.o` | `ELF 64-bit LSB relocatable, eBPF` (`-g` + BTF, `1.726` instruções) | **`82.112 B`** (`80,2 KiB`) | `0` erros no verificador Linux `6.12.122` | **PASS** |
| `bpf/ark_shaper_tc.slim.bpf.o` | Bytecode eBPF `v2` stripped embutido no `ark-shaperd` | **`21.008 B`** (`20,5 KiB`) | Embutido via `include_bytes!` | **PASS** |
| `build/ark-shaperd` | `ELF 64-bit LSB executable, ARM aarch64, statically linked, stripped` | **`132.416 B`** (`129,3 KiB`) | **`< 409.600 B` (`400 KiB`)** (`3,09×` abaixo!) | **PASS** |

**Prova do Verificador eBPF `v2` (`BPF_LOG_STATS`) + Teste `56 B / 600 B / 1.380 B` + Enxame Torrent no Kernel `Linux 6.12.122` (`tainted = 0`):**
```text
ark-shaperd: attached to wan0 (ifindex=12, mode=tcx_egress, qdisc=mq+fq, l2=ether, insns=1726, rate=500.000 Mbps, overhead=24 B, target=5.000 ms, max=25.000 ms, gso_max=16384)
verifier: processed 96105 insns (limit 1000000) max_states_per_insn 19 total_states 6383 peak_states 1555 mark_read 51
P56   (16x TCP sat): sent=100 rcvd=100 loss=0.000% avg=0.046 ms p95=0.114 ms p99=0.258 ms
P600  (16x TCP sat): sent=100 rcvd=100 loss=0.000% avg=0.050 ms p95=0.090 ms p99=0.122 ms
P1380 (16x TCP sat): sent=100 rcvd=100 loss=0.000% avg=0.041 ms p95=0.075 ms p99=0.201 ms
SWARM (200 pkts, fanout=20, src_port=51413): swarm_demoted=189, sparse_boosted=546
```

---

## 4. Benchmark Comparativo 4-Vias (VM 4-vCPU ARM64 HVF, Gargalo `500 Mbps` + Buffer ONT `50 ms`)

- **Topologia**: `ns_lan` (`16×` fluxos TCP `iperf3` + sonda ICMP `25 Hz` + sonda jogo/VoIP UDP `60 Hz` `120 B`) $\rightarrow$ `DUT Router` (`wan0` 4-TXQ/4-RXQ) $\rightarrow$ `ns_ont` (bridge L2 + `tbf rate 500mbit burst 64kb latency 50ms`) $\rightarrow$ `ns_wan`.
- **Baseline sem carga (idle)**: ICMP 40 Hz `avg 0,084 ms / p95 0,117 ms / p99 0,251 ms` | UDP 60 Hz `avg 0,115 ms / p95 0,178 ms / p99 0,379 ms` (`0,0%` perda).
- **Média de `3` repetições por modo** (dados brutos completos em `results/ark_shaper_benchmark.json`):

| Modo (`wan0` @ `500 Mbps`, wire `1538 B`) | Goodput TCP (`Mbps`) | ICMP `avg / p95 / p99` (`ms`) | Sonda UDP 60 Hz `avg / p95 / p99` (`ms`) | Perda ICMP / UDP | CPU Total Cluster (`0-100%`) | CPU Datapath Kernel (`% / Gbps`) | `HRTIMER` (`softirqs/s`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| 1. `noqueue` (baseline bufferbloat ONT) | `473,93` | `9,082 / 11,457 / 16,831` | `9,072 / 11,471 / 16,266` | `0,0% / 0,0%` | `15,08%` | `31,71` | `4.815,1` |
| 2. `tbf + fq_codel` (`500 Mbps`, `ov 24`) | `475,42` | `0,184 / 0,381 / 0,443` | `0,206 / 0,395 / 0,463` | `0,0% / 0,0%` | `13,87%` | `29,10` | `5.302,1` |
| 3. `sch_cake` (`500 Mbps diffserv4`, `ov 38`) | `469,72` | `0,055 / 0,201 / 0,221` | `0,064 / 0,208 / 0,225` | `0,0% / 0,0%` | `24,29%` | `51,43` | `10.023,8` |
| **4. `ark-shaper` (`TCX` eBPF + `mq+fq`, `ov 24`)** | **`468,33`** | **`0,176 / 0,663 / 0,875`** | **`0,182 / 0,604 / 0,901`** | **`0,0% / 0,0%`** | **`11,57%`** | **`24,56`** | **`2.851,0`** |

### Principais Conclusões Quantitativas
- **Redução de `-52,2%` em CPU de Datapath por Gbps vs `sch_cake`** (`24,56` vs `51,43 %/Gbps`; cluster total `11,57%` vs `24,29%` — mais de **2,1× mais eficiente em CPU** que o `sch_cake`, e **`-15,6%` mais leve** que `tbf + fq_codel`!).
- **Redução de `-71,6%` em interrupções `HRTIMER/s` vs `sch_cake`** (`2.851,0/s` vs `10.023,8/s`).
- **Eliminação de Bufferbloat sub-milissegundo**: reduz a latência sob saturação de `16` fluxos TCP de `9,07 / 16,27 ms` (`noqueue`) para **`0,182 ms` médio e `0,901 ms` `p99`** na sonda de jogo UDP `60 Hz` (`0,0%` perda) mantendo **`99,7%` do goodput do `sch_cake`** (`468,33` vs `469,72 Mbps`).

---

## 5. Validação do Control-Plane (`set-rate`, `ECN CE`, `autorate` e `status --json`)

1. **`set-rate` dinâmico sem reset de fila (`500 -> 250 -> 500 Mbps`)**:
   - Ajuste instantâneo via `BPF_MAP_UPDATE_ELEM` (`ns_per_byte_q32: 68719476736 -> 137438953472`).
   - Goodput medido em `250 Mbps`: **`231,64 Mbps`** payload TCP (~`241 Mbps` wire), sonda UDP 60 Hz **`avg 0,124 ms / p95 0,219 ms / p99 0,275 ms`** (`0,0%` perda), `avg_sojourn_ms = 5,698 ms`.
2. **Marcação ECN CE via `bpf_skb_ecn_set_ce()` (`tcp_ecn=1`)**:
   - **`7.666` pacotes marcados com ECN CE** contra `579` AQM drops (`93,0%` das sinalizações AQM entregues sem perda; `430` horizon drops, `88,4%` CE vs total).
3. **Malha fechada `autorate` (`--min-mbps 180 --base-mbps 320 --max-mbps 490 --ticks 20`)**:
   - **Tick 1 (`step_down`)**: absorve pico inicial (`sojourn = 11,732 ms`) reduzindo `240,0 -> 216,0 Mbps`.
   - **Ticks 2..12 (`probe_up`)**: com link ocupado e `sojourn` estabilizado em `4,04–4,99 ms` (`<= target 5 ms`), escala continuamente **`216,0 -> 454,94 Mbps`**.
   - **Ticks 13..20 (`decay_base`)**: após término da carga, relaxa suavemente **`454,94 -> 342,64 Mbps`** rumo ao `base_mbps = 320,0 Mbps`.

---

## 6. Teste Acoplado Inédito: `ark-shaper` (`l3_ppp` + `mq+fq`) sobre `pppoe-wan` 4-TXQ Lockless (Frente B + Frente C)

Combinando os módulos `ppp_generic.ko` (`tx_queues=4, fast_xmit=1`) + `pppoe.ko` da **Frente B** com o `ark-shaper` anexado diretamente na interface L3 pura **`pppoe-wan`** (`--rate-mbps 500 --overhead 40`, ONT `500 Mbps / 50 ms` na `veth-wan` subjacente, `LCP Echo` ativo a cada `200 ms`):

- **Detecção automática**: `attach_mode: "tcx_egress"`, **`l2_mode: "l3_ppp"`**, **`qdisc: "mq+fq"`** (4 instâncias `sch_fq` independentes `1:1..1:4` sobre `pppoe-wan`!), `gso_max_size: 16384`.
- **Goodput TCP (16 fluxos)**: **`468,87 Mbps`** (`99,5%` da linha PPPoE de `500 Mbps` com `overhead 40 B`).
- **Latência sob carga**:
  - **ICMP `25 Hz`**: **`avg 0,040 ms` | `p99 0,093 ms` | `0,0%` perda**
  - **UDP Jogo `60 Hz`**: **`avg 0,055 ms` | `p99 0,132 ms` | `0,0%` perda**
- **Telemetria `ark-shaperd status --iface pppoe-wan --json`**: `avg_sojourn_ms: 5,438 ms`, `max_sojourn_ms: 24,999 ms`, `sparse_boosted: 488`.
- **Fast-Path Lockless PPPoE**: **`fast_xmit_packets = 323.031`** vs `slow_xmit_packets = 91` (**`99,97%` lockless**), **`tainted = 0`**, **`0` erros `dmesg`**.

---

## 7. Escala Multi-Gigabit (`100M / 1G / 2.5G / 5G / 10G / 25G+`) & Prova Anti-Overflow Q32

Tanto `ark-shaperd` (`attach`, `set-rate`, `autorate`) quanto `calc_edt_delay_ns()` em `bpf/ark_shaper_tc.bpf.c` suportam qualquer taxa entre **`0,1 Mbps` e `100 Gbps`** sem divisão de 64 bits no datapath e com erro de arredondamento `<= 0,5 ns`:

```c
/* bpf/ark_shaper_tc.bpf.c — Q32.32 com preservação de carry de 16 bits e arredondamento 0.5 ULP */
__u64 hi = ns_per_byte_q32 >> 16;
__u64 lo = ns_per_byte_q32 & 0xFFFFULL;
__u64 p_hi = wire_bytes * hi;        /* máx em 0,1 Mbps + 68 KB GSO = 3,56e14 << 1,84e19 (UINT64_MAX) */
__u64 p_lo = (wire_bytes * lo) >> 16;
return (p_hi + p_lo + 0x8000ULL) >> 16;
```

| Banda / Tier | Taxa (`Mbps`) | `ns / byte` | `ns_per_byte_q32` | `gso_max_size` / `gso_ipv4_max_size` | `burst_ns` | `delay_ns` (`1538 B` MTU / TSO máx) | Erro vs Exato |
|---|---:|---:|---:|---:|---:|---:|---:|
| Fast Ethernet (`100M`) | `100` | `80,000` | `343.597.383.680` | **`16.384 B`** | `250 µs` | `123.040 ns` / `1.310.720 ns` | `0,000%` |
| Gigabit (`1G` / W6x `690M–1.2G`) | `1.000` | `8,000` | `34.359.738.368` | **`16.384 B`** | `131 µs` | `12.304 ns` / `131.072 ns` | `0,000%` |
| Multi-Gig `2.5G` (`<= 3.0G`) | `2.500` | `3,200` | `13.743.895.347` | **`32.768 B`** | `104 µs` | `4.922 ns` / `104.858 ns` | `< 0,008%` |
| Multi-Gig `5G` (`> 3.0G`) | `5.000` | `1,600` | `6.871.947.673` | **`65.536 B`** | `104 µs` | `2.461 ns` / `104.858 ns` | `< 0,008%` |
| `10G` SFP+ / XGS-PON | `10.000` | `0,800` | `3.435.973.836` | **`65.536 B`** | `52 µs` | `1.230 ns` / `52.429 ns` | `< 0,032%` |
| `25G` Server / Backbone | `25.000` | `0,320` | `1.374.389.534` | **`65.536 B`** | `50 µs` | `492 ns` / `20.972 ns` | `< 0,032%` |

---

## 8. `ark-shaperd v2.1` — Hot-Reload (`BPF_LINK_UPDATE`) & Reconfiguração Atômica (`set-config`)

A versão **`v2.1`** adiciona controle em tempo real sem desconexão, zero descarte de pacotes e zero reset de telemetria para integração nativa com o painel LuCI (`ARK-Lab/06-luci-ark-shaper/`):

- **Flag de runtime `ARK_CFG_F_SWARM_SHIELD` (`1 << 2`, padrão ON)**: permite habilitar/desabilitar em tempo real o escudo anti-enxame BitTorrent/µTP/DHT (`check_swarm_port()`) preservando `sizeof(struct ark_shaper_cfg) == 64` bytes.
- **`set-config`**: atualiza atomicamente `/sys/fs/bpf/ark_shaper/<iface>/cfg` *in-place* (sem `detach`/`attach`), aceitando qualquer combinação de `--rate-mbps`, `--target-ms`, `--max-ms`, `--overhead`, `--sparse-max-pkt`, `--gso-max <N|auto>`, `--ecn <0|1>`, `--sparse-boost <0|1>`, `--swarm-shield <0|1>` e `--json`, recalculando `ns_per_byte_q32`, `burst_ns`, `interval_ns` e `gso_max_size`.
- **`reload-prog`**: reabre os mapas e o link TCX já fixados em `/sys/fs/bpf/ark_shaper/<iface>/`, reloca o bytecode ELF embutido contra os FDs existentes e executa `bpf(BPF_LINK_UPDATE)` para hot-upgrade `v2.0 -> v2.1` sem perder 1 único pacote ou contador.
- **`status --json` enriquecido**: expõe `sparse_max_pkt`, `gso_max_size` (via Netlink `RTM_GETLINK` `IFLA_GSO_MAX_SIZE`) e `flags: { ecn, sparse_boost, swarm_shield }`.

---

## 9. Reprodução Completa (100% Offline)

```bash
# 1. Compilar ark_shaper_tc.bpf.o + ark-shaperd v2.1 (< 150 KiB) + udp_probe60
bash "/Users/user/Desktop/FEITOS COM IA/Ark-Router/ARK-Lab/02-ark-shaper-ebpf-rust/scripts/build.sh"

# 2. Executar benchmark completo 4-vias + control-plane + PPPoE 4Q na VM isolada (porta SSH 22242)
bash "/Users/user/Desktop/FEITOS COM IA/Ark-Router/ARK-Lab/02-ark-shaper-ebpf-rust/scripts/bench_ark_shaper.sh"
```
