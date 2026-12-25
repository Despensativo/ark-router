# Changelog

## 3.0.3

- **Atualização Incremental v3.0.3 (25/12/2026)**:
  - Central do Kernel inteligente: detecta coluna opcional ark_ver (catalog.txt) e image.sha256 imutável mesmo com kernel/vermagic idêntico, sem sugerir downgrade quando o ARK Router local já é mais recente (ex.: W6x). Inclui UI/i18n triplo e testes regressivos.

## 3.0.2

- **Atualização Incremental v3.0.2 (25/12/2026)**:
  - hw-tune.sh passa a respeitar ark_shaper.main.gso_max_bytes manual (1500..65536 B) sem sobrescrever para 8192/16384/32768 em boot/hotplug/doctor, mantendo auto-escala quando gso_max_bytes=0; adicionado teste de regressão test_15b.

## 3.0.1

- **Atualização Incremental v3.0.1 (25/12/2026)**:
  - Correção definitiva de timeout RPC na tela inicial, invalidação automática de ark-hw-static-v3.json ao trocar porta WAN, fast-path de features e device-stations em passada única awk, fallback unknown no mwan_status_fast, ACL ark.turbo/ark_shaper e stub protocol/amneziawg.js.

## 3.0.0 (2026-12-23)

- **Lançamento Oficial ARK Router v3.0.0 — Motores Próprios eBPF/Rust, UI v3 Turbo & Blindagem OTA**:
  - **⚡ 3º Motor de QoS: `ARK Shaper v2` (C/eBPF TCX + Rust `#![no_std]`)**: pacing EDT em microssegundos, proteção VIP Full-MTU para jogos/VoIP/ACKs (configurável até `1600 B`), Escudo Anti-Torrent Swarm automático, Hybrid Autorate configurável e suporte nativo a PPPoE `4Q` lockless (`ark_rev=7`). Empacotado em `ebpf/ark-shaper/` (GPL-2.0) e distribuído como complemento automático `ark-ebpf-engines-aarch64.apk` em ARM64 Linux `>= 6.6`.
  - **🛡️ `ARK Cone v1.0` (C/eBPF + Rust `BTF=n`)**: Full-Cone NAT1 (RFC 4787) sem exigir `BTF=y` (compatível inclusive com roteadores `16 MB` SPI-NOR), preservação 1:1 de portas para consoles/WhatsApp/Discord (`1024–65535`), Escudo Anti-Port-Sweep e sincronia dinâmica UPnP/NAT-PMP (`ebpf/ark-cone/`, GPL-2.0).
  - **🚀 Interface UI v3 Turbo & RPC `ucode` Fast-Path**: code-splitting nativo AMD em `overview.js` + 4 chunks sob demanda (`chunk-{system,wan-adv,wifi-adv,extras}.js`), tree-shaking de dicionários `i18n.{en,es}.js`, navegação mobile-first em 5 abas inferiores, módulo `rpcd/ucode/ark.turbo` + `ark-turbo-telemetry` e `uhttpd` turbo (`max_requests=16`, `http_keepalive=20`).
  - **🔒 Blindagem OTA & Remoção de `owut`/`attendedsysupgrade*`**: removidos de todos os perfis (`full`, `lite`, `ap`) para impedir sobrescrita acidental de kernels customizados ARK; Central Kernel OTA com trava anti-downgrade (`ahead_of_catalog`) e reconhecimento de feeds híbridos local+remoto.
  - **🧩 Modularização Estrita (< 4.000 linhas) & Correções `25.12.7` (`apk 3.0.5`)**: extração de `ark-shaper-lib.sh`, `doctor_adv.sh` e `render_tabs.js`; correções `ark_apk_add_mwan3()` (evita sequestro de rota mid-transaction), remoção de `ksmbd-utils` (fundido em `ksmbd-server`), `kmod-sched` + `kmod-sched-bpf` integrados, guardas fail-closed de dependência na UI/backend, defaults seguros `0/0/0` em instalações limpas e auto-import de `sqm.wan1` em upgrades `v2.2.x`.
  - **🌎 i18n Triplo (`7.518` chaves PT-BR/EN/ES, `0` vazamentos)** e guia completo [`docs/INSTALL_ZERO_TO_HERO_V3.md`](docs/INSTALL_ZERO_TO_HERO_V3.md).
  - **Arquitetura de Kernel Complementar**: homologado junto ao **[`Despensativo/ark-router-kernel` `v25.12.7-ark7`](https://github.com/Despensativo/ark-router-kernel)** (`Acer Predator W6x -stock` e `Cudy WR3000 v1 16 MB`).

## 2.2.49

- **Atualização Incremental v2.2.49 (21/12/2026)**:
  - Homologacao MT7981B 2-core PPPoE/DHCP (Perfil C + CAKE 1Q + SFO post-IFB + fallback Best Effort 16 MB), correcao memory_limit 12Mb+ no HFSC Turbo, previa visual de velocidade estimada no modal SQM, modulo doctor_adv.sh + autocura DHCPv4/RPS e paridade total i18n PT-BR/EN/ES.

## 2.2.48

- **Atualização Incremental v2.2.48 (17/12/2026) — Remediação Universal em 3 Ondas (10 P0 + 23 P1)**:
  - **Onda 1 — Datapath Universal, Full Cone NAT, Stock 6.12 & Proteção Wi-Fi/HUB (`V-P0-1..10`)**:
    - `einat` com filtro `oifname`/`iifname` em `srcnat_wan`/`forward_wan` (fim do blackhole IPv4 em `wwan*`, `ark_clat6`, `wan_modem`, `wan5+` e `wan2` tardia), `fw4 reload` garantido no `nat_fullcone_set`, trava anti-exposição em Double NAT (`wan_scope=private`) e helper centralizado `ark_can_restore_fw4_offload()` impedindo religar PPE/SFO sobre `einat`, `fullcone`, Jool NAT64, `mwan3`, Speedify ou limites de dispositivos.
    - Reconexão PPPoE: verificação ao vivo de dispositivos em `nft list flowtable inet ark_hybrid_ft ark_ft` + recarga no `98-ark-hardware-tune` `_ark_ht_pppoe_ifup` (elimina perda silenciosa do offload de download pós-reconexão).
    - OpenWrt 25.12 Stock: `ark_qos_egress_mq_eligible()` exige `ARK_KCAP_CAKE_MQ_SAFE=1` e adiciona `bcmgenet*` à denylist (evita o bug de ~470 ms em Qualcomm `nss-dp`, `x86_64` e RPi 4 sem `701-03`).
    - Wi-Fi & Roaming: `wifi.sh`/`ark-rrmd.uc`/`rrm.sh` preservam canais manuais (como canal 44 Apple AWDL) e `HE160` Multi-AP; sentinela `__ark_usteer_none__` elimina wildcard do `usteer` em roteadores Solo com SSIDs separados; Modo HUB (`hub_wifi_policy=off`) grava `wifi_user_disabled=1` e estaciona daemons de roaming.
  - **Onda 2 — Preservação `sysupgrade`, 2-Core Filogic, Ordem de Boot/Pacotes & Roaming (`V-P1-1..19`)**:
    - Novo `/lib/upgrade/keep.d/luci-app-ark-router` preservando `/etc/modules.d/mt7915e` (`wed_enable=N`), `mt7996e`, `99-ark-*.conf`, `99-z-ark-*.conf`, `ark-clock.epoch` e `ark-pppoe-ledger.json` em `sysupgrade`; `ark_einat_configured()` vs `ark_einat_running()` com detecção `FAIL`/auto-rollback no Doctor; carving UPnP + AmneziaWG + fail-closed `<1024` portas + `hairpin_if` opt-in no `einat`; `starlink.sh` sem wildcards em sets `nft`; Speedify/Auto-WAN `wwan*` + marca `ipv6_clat` `0x4000/0x4000`.
    - `hw-tune.sh`/`sqm.sh`/`qos-resources.sh`: RPS `3` (CPU0+1) em roteadores 2-core MT7981B com `ifb4* cake_mq`, divisão de `memory_limit` por fila + `low_ram < 300000 KB`, helper unificado `ark_sqm_restart_with_accel()`, GRO/GSO assimétricos preservados, `ark-pppoe-padt.uc` com re-check pós-2s, `99-z-ark-*.conf` para overrides do usuário, `uci-defaults` antes dos daemons nos 4 empacotadores e folga `>= 1,5 MiB` JFFS2 no `kernel_ota.sh` (16 MB SPI-NOR).
    - Roaming & Drivers: parser 802.11k RCPI com bounds de sanidade (Apple `rsni=0`/`255` e IEEE), `tx_burst='0.0'` (OpenWrt `23.05`/`24.10`/`25.12`), `he_mu_edca_ac_*_timer` restrito a `>= 25.12`, proteção de videochamadas no `airtime_soft_btm` e `Sticky56`, `beacon_11k` estritamente opt-in, `peers[].rssi_dbm` real no `rrm-status` e exclusão de redes `*guest*` no QSDK/IoT.
  - **Onda 3 — Eliminação de Falsos Positivos Doctor, Kernel OTA & UI (`V-P1-20..23`)**:
    - Teto de overlay compacto elevado de `4096` para `8192 KB` (elimina falso `WARN` em 16 MB SPI-NOR `4,2 MiB`), normalização `awk '{print $1}'` no manifest do `kernel_ota.sh`, Doctor exigindo `sqm_compat=Y`/`nf_ingress=Y` ao vivo e auditando Dual-DoH fora do `elif` de SQM, checkbox Hybrid Flow Offload corrigido no Kernel ARK, 4 selos/modais de Hardware/Offload unificados (`SFO pós-IFB` / `Bridger L2` / `BTF/eBPF`), `upnp_active` via `pidof miniupnpd`, rótulo STUN `LOCAL_OUTPUT_NOT_LAN_NAT`, recomendação AWDL canal 44 ETSI e `7.417` chaves i18n sincronizadas (PT-BR/EN/ES).
  - **Validação**: `bash tests/run_local_tests.sh` (`820` casos Python incluindo `12/12` novas regressões em `test_v2248_audit_p0_p1_regressions.py` + `7` suites JS + `76/76` contratos), `audit_i18n/docs/shell/state_preservation --strict`, `offline-review` (`FAIL=0`) e captura visual `14/14` Desktop/Mobile (`0px` overflow, `0` erros JS).

## 2.2.47

- **Atualização Incremental v2.2.47 (17/12/2026)**:
  - **Full Cone NAT (NAT 1 / RFC 4787) via eBPF TCX (`einat.sh`, `ark-einat`, `96-ark-einat`, `hw-tune.sh`, `common.sh`, `system.js`, `render.js`, `doctor.sh`)**:
    - **Coexistência nativa com SFO pós-IFB + SQM `cake`/`cake_mq` (`ARK Kernel ark3` com `BTF=y`)**: executa `einat-ebpf` na WAN em 3 modos (`0` Desativado / Cone EIM, `1` Híbrido UDP recomendado, `2` Total TCP + UDP), mantendo `meta l4proto { tcp, udp }` para fluxos bulk (`> 65 KB`, `avgpkt > 700 B`, incluindo HTTP/3 QUIC `UDP 443`) no `ark_hybrid_ft` sem perda de banda nem sobrecarga de CPU.
    - **Proteção automática de Port Forwarding, WireGuard e DMZ (`einat.sh`, `ark-einat`)**: escaneia redirecionamentos `firewall.@redirect[*]`, regras de entrada `firewall.@rule[*]` e `network.*.listen_port` (WireGuard), recorta automaticamente `udp_ranges`/`tcp_ranges` respeitando o teto `MAX_PORT_RANGES = 4` do `einat`, injeta preservação de porta de origem em `srcnat_wan` para hosts DNAT e recarrega o serviço de forma idempotente via trigger `procd` no `firewall`.
    - **UX direta na WAN & Diagnóstico**: card `Motor NAT & Full Cone (NAT Aberto)` promovido logo abaixo da placa `WAN 1` em `Internet & Multi-WAN`, linha clicável `NAT / Full Cone` diretamente dentro do cartão `WAN 1`, atalho lateral renomeado para `NAT, Full Cone & Portas`, limpeza segura em `pre-deinstall` (APK/IPK/Makefile) e auditoria no `Ark Doctor`.
    - **Validado em hardware real (`Acer Predator Connect W6x` com `v25.12.6-ark3-w6x-complete`)**: `5/5` STUN RFC 5780 `Full Cone (NAT 1 / Open)`, `704,0 / 631,8 Mbps` Wi-Fi 5 GHz (`A+`, `+1/+1 ms`, canal 44 `HE160` alinhado ao Apple AWDL), `682,3 / 621,4 Mbps` cabo (`networkQuality High 31 ms`), `ark-doctor` `42/42 [OK]` e `Cudy WR3000 v1` (16 MB SPI-NOR, `BTF=n`) intacto.

## 2.2.46

- **Atualização Incremental v2.2.46 (17/12/2026)**:
  - **Roaming Wi-Fi Inteligente Multi-AP (`ark-rrmd-11k.uc`, `ark-rrmd-btm.uc`, `ark-rrmd.uc`, `ark-roam-rebind.uc`, `roaming.sh`, `rrm.sh`, `rrm.js`)**:
    - **Fix P0 Apple RCPI 802.11k (`ark-rrmd-11k.uc`)**: decodifica corretamente relatórios 802.11k de clientes iOS/macOS com `rsni == 0` (RSSI assinado 8-bit em `rcpi` 128..254) sem interferir em iOS padrão IEEE (`rsni == 255`), e ativa automaticamente coleta passiva `mode=2` (Beacon Table) em redes Multi-AP (`mx(len(ps), len(keys(ri)))` — cobrindo Master e APs satélites, mantendo `0 B` RAM quando explicitamente `beacon_11k_enabled='0'` ou roteador solo).
    - **Sticky Soft BTM *Flow/VoIP-Aware* (`ark-rrmd-btm.uc`, lazy-loaded `0755`)**: motor Soft BTM extraído para módulo lazy-loaded (`0 B` RAM em roteador solo ou perfil conservador, mantendo `ark-rrmd.uc` em `28,1 KB < 29,5 KB`), fundindo cache 802.11k (`<= 120s`), veto automático em fluxos ativos/VoIP/jogos, `disassociation_imminent=false` (zero kick) e backoff exponencial (`120s → 300s → 900s → 1800s → 3600s`).
    - **Ordem léxica `ucode` (`[AL-ARK-041]`)**: corrigido forward-reference em `let` encadeado de `ark-rrmd.uc` (`bof`/`ub`/`ubc`/`ubc_`/`abtm`/`bnr` declarados antes de `btx`/`r11k`), blindado por teste de regressão em `test_ark_rrmd_solver_and_tpc.py`.
    - **Alinhamento `ark-roam-rebind.uc`, `roaming.sh`, `rrm.sh` e UI RRM**: espera do BTM firme alinhada ao timer 802.11v (`10s` / stale `24s`) com fusão 802.11k; `usteer` calibrado para `band_steering_min_snr=-58` e `steer_reject_timeout=300000` (`180000` denso); `ark-rrmd` permanece ativo em `channel_mode=manual` quando o perfil de roaming não é conservador; novo Advisor visual **`Sobreposição 5 GHz`** (`rrm.js`) quando RSSI inter-AP excede `-62 dBm`.
  - **Proteção Unificada MediaTek `WED v2 WO RRO` (`hw-tune.sh`, `doctor.sh`, `wifi.sh`, `system_hardware_leds.sh`, `render.js`)**:
    - Detecção unificada de bounce `WED WO RRO` (`R2Q > 0 && Q2B == 0 && PPE BND == 0`) e risco em APs `MT7981B` (`ark_hw_is_mt7981_soc()`, `ark_hw_wed_set_disabled()`, `ark_hw_doctor_audit_wed()`), deduplicação limpa de `wed_enable` em `/etc/modules.conf`, exposição JSON (`wed_wo_rro_bounce`, `wed_wo_rro_risk`), alerta visual no dashboard e tradução completa PT-BR/EN/ES (`7.356` chaves PO).
    - Validado ao vivo em hardware real: `Acer Predator Connect W6x` (`701,9 / 656,3 Mbps` cabo e `698,8 / 647,4 Mbps` Wi-Fi, **`A+ +0/+0 ms`**) e `Cudy WR3000 v1` AP (`669,0 / 597,5 Mbps` `HE160` ch 104, **`A+ +0/+0 ms`**, **49×** sobre `12,1 Mbps` com `wed_enable=Y`) com roaming ida e volta `802.11r` (`auth_alg=ft`) e `24/24` dispositivos online.

## 2.2.45

- **Atualização Incremental v2.2.45 (17/12/2026)**:
  - **Auditoria Forense Integral & Blindagem de Estado, Flash 16 MB SPI-NOR, Datapath e Pacotes (`P0-1..P0-5`, `P1-1..P1-10`, `P2-1..P2-5`)**:
    - **P0 — Preservação de Estado, `uci-defaults` e Proteção JFFS2 16 MB (`P0-1..P0-5`)**:
      - `devices.sh` (`P0-1`): `flush_stale_leases()` 100% isolado em `ARK_ROOT`, proteção integral de `dhcp.host` multi-MAC (`list mac`), inclusão de clientes Multi-AP (`usteer remote_hosts` + `get_clients`), sondagem ICMP prévia de entradas ARP `0x0` + vizinhos IPv6 (`REACHABLE|STALE|DELAY`) e preservação de políticas `ipv6_allowed`, `saved_v4_ip`, `saved_ip_protocol` e `dmz.mac`.
      - `uci-defaults` idempotentes (`P0-2`): `99-ark-router-leds` sem heredocs e sem sobrescrever preset existente; `99-ark-router-dhcp-sanitize` preserva `cachesize=0` e `1000..50000`, sincroniza `use-stale-cache=3600` apenas fora de AP/HUB com `cachesize > 0` e preserva `file_path` externos do AdGuard Home; `99-ark-router-ntp-clock` preserva NTP customizado e desativa `ark_ntp_intercept` em AP/HUB; `99-ark-router-upnp` preserva `use_stun='0'` e `stun_host` customizado.
      - YAML/Doctor/SQM (`P0-3`): `sync_adguard_ipv6()` preserva `fallback_dns: []`, gera bloco válido para `bootstrap_dns` e valida `AdGuardHome --check-config` com rollback automático; `doctor.sh --fix` preserva `#porta`, loopback e domínios `/.../` sob `allservers=1` e usa snapshot reversível ao desativar offload sob túnel WAN; `ezsetup.sh` preserva `script`/`*qdisc_opts` quando `waveform_aplus='0'`.
      - Auto-WAN & Multi-WAN (`P0-4`): `autowan-wan-to-lan revert` respeita `wan_to_lan='1'` / `saved_wan_auto`, e `autowan-toggle` salva e restaura `saved_mwan_mode`, `saved_mwan_use_policy` e `saved_mwan_rule_policies`.
      - Proteção SPI-NOR 16 MB & Modo AP/HUB (`P0-5`): `equipe-traffic-history` e `ark-clock-preserver` suprimem gravações em `/etc` quando `overlay_total_kb <= 4096` ou em AP/HUB, e os `post-install` (`Makefile`, APK e IPK) param e desabilitam serviços L3 redundantes em AP/HUB.
    - **P1 — Datapath, Kernel OTA, Wi-Fi 6/7, Doctor, AdGuard e Empacotamento (`P1-1..P1-10`)**:
      - Baby Jumbo PPPoE (`P1-1`): `05-ark-pppoe-babyjumbo` ignora interfaces auxiliares (`*_modem`, `*_mgmt`, `wan6`, `*_6`) e bloqueia redução de MTU `< 1500` em NICs físicas portadoras de PPPoE ativo.
      - Kernel OTA & Catálogo Multi-Board (`P1-2`): fallback GitHub Asset API (`ark_github_release_asset_api_url` em `common.sh`), normalização POSIX de sufixos de versão de `kmod-*`, detecção de atualização `ark1 -> ark2` sob mesmo `vermagic` / feed legado e publicação de `manifest-<board_slug>.txt` por modelo.
      - ARK Doctor (`P1-3`): leitura POSIX `df -Pk` com limiar `<= 512 KB` em overlays de 16 MB, checagem real `pgrep -x usteerd`, auditoria e correção de `he_mu_edca_ac_{be,bk,vi,vo}_timer='1'` em rádios `HE*/EHT*`, reparo de `attendedsysupgrade` em `--fix` e sincronia `ark_dnsmasq_sync_stale_cache`.
      - `procd`, Flowtable, SQM e Wi-Fi (`P1-4..P1-7`): remoção de `USE_PROCD=0` inválido (`ark-pppoe-early`, `ark-zerotier-ram`); filtro estrito de portas `master` da bridge LAN e exclusão de NICs WAN no flowtable e `ark_egress_wash`; promoção `cake_mq` antes do cálculo de `memlimit`, validação `ARK_KCAP_CAKE_MQ_SAFE=1`, fallback `hybrid_flow_offload="auto"` no `ark2` e restauração de GRO em `br-guest` quando Guest QoS `0/0`; reversão completa de snapshots/AQL em `wifi-wifi6-toggle 0`, sync `he_mu_edca_ac_*_timer='1'` em `HE20` 2.4 GHz, escopo estrito LAN AP em `wifi-roaming-toggle` e guardas FullCone/EINAT/mwan3 em `_ark_nat64_sync_offload`.
      - AdGuard, NetWatch e Conffiles (`P1-8..P1-10`): teto de `16 MB` nos sub-caches e migração `querylog.file_enabled: false` no AdGuard Home; `ark-netwatchd.uc` valida `st.up === true` antes de fixar `cfg_dev` (com fallback limpo em AP/`all_lan`); unificação de `99-ark-led-wan`, alinhamento de `conffiles`/`.apk-new` nos 3 builders e supressão de upstreams IPv6 diretos sem rota default IPv6 sob `allservers=1`.
    - **P2 — Higiene `/etc/config`, Telemetria Flash, Parsers e Segurança (`P2-1..P2-5`)**:
      - Migração do backup de perfil para `/etc/ark-router/ark_last_profile_backup.tar.gz` com validação anti-traversal `ark_tar_archive_is_safe` e limpeza automática de `.bak*`/`.apk` órfãos no Doctor (`P2-1`); cadência de snapshot `ark-netwatchd` de `6h` na Flash interna vs `5m` em USB e guardas de sysctl stock (`P2-2`); parsers `jsonfilter` + `awk` não-guloso (`P2-3`); preservação `saved_wan_mgmt_auto`, `lan-igmp-toggle` e `saved_nptv6_masq6` (`P2-4`); sincronização automática do `dest_ip` de `modem_gui`/`modem_telnet` com `network.wan.modem_ip` e remoção segura de `adguard_pass` legado em texto claro (`P2-5`).

## 2.2.44

- **Atualização Incremental v2.2.44 (16/12/2026)**:
  - **Blindagem Anti-Brick & Dupla Confirmação 3s na Central do Kernel ARK (`kernel_ota.sh`, `kernel_ota.js`, `system.js`)**:
    - Travas fail-closed extras: bloqueio de salto de versão major (`23.05`/`24.10 opkg` → `25.12 apk`), rejeição explícita de firmware OEM/QSDK, exigência de selo `VALIDATED_HW` e nome `*sysupgrade*` (bloqueia `factory`/`initramfs`/`uboot`/`bl2`/`fip`), falha fechada se `kmods-list.txt` não carregar, checagem de tamanho real da imagem vs. partição MTD `firmware` e ocultação inteligente do botão *Restaurar OpenWrt Stock* quando o roteador já roda Stock.
    - UI: correção do selo inicial (`hardwareInfo` + sincronização dinâmica via `ex-kernel-ota-top-pill`), dupla confirmação obrigatória (checkbox + trava de contagem regressiva de `3s`) tanto para atualizar/instalar ARK Kernel quanto para restaurar Stock, modal dedicado de progresso ao vivo (SHA-256 + `sysupgrade -T`) e atalho 1-clique **`Gerenciar / Atualizar Kernel`** no modal `Hardware & Silício`.

## 2.2.43

- **Atualização Incremental v2.2.43 (16/12/2026)**:
  - 2.2.43 Central Inteligente do Kernel ARK & OpenWrt Stock (Dual-Track OTA com auditoria prévia de kmods e pacotes, trava anti-brick -stock/-ubootmod, SHA-256 + sysupgrade -T, restauração Stock 1-clique e auto-migração de feed legado no ARK Doctor)

## 2.2.42

- **Atualização Incremental v2.2.42 (16/12/2026)**:
  - Otimizações universais Wi-Fi 5/6 GHz (tx_burst=0, cwmin=31, MU-EDCA 8ms, AQL proporcional 1.2x), GRO 16KB até 1.2G, Guest SQM nonat, dnsmasq use-stale-cache não-destrutivo, bloqueio canary DoH/iCloud Private Relay, proteção flash QueryLog AdGuard Home e limpeza 1-clique de MACs offline

## 2.2.41

- **Atualização Incremental v2.2.41 (15/12/2026)**:
  - **Separação Limpa Kernel Stock vs. Kernel Customizado ARK (`qos-resources.sh`, `hw-tune.sh`, `sqm.sh`, `doctor.sh`, `netwatch.sh`, `ark-netwatchd.uc`, `src/modules/network.js`)**:
    - Contrato fail-closed `ark_kernel_caps_load()` com detecção ao vivo via `sysfs` (`nf_flow_table/parameters/sqm_compat` + `ifb/parameters/nf_ingress` e `/sys/kernel/ark_caps`), fallback ROM validado estritamente por `uname -r`/`/proc/version`, suporte nativo a Linux `>= 7.2` e interruptor A/B `equipe_perf.settings.ark_kernel_accel` (`auto` | `off`).
    - Integração SFO pós-`ifb` nativa via `ark_hybrid_ft` (dispositivo L3/SQM `pppoe-wan`, limiar `65536 B`, sincronização automática de `sqm_compat`/`nf_ingress`, auto-desativação de `ark_wifi_tag` redundante, bypass de fallback RX no `netwatch.sh`/`ark-netwatchd.uc` e RPS `0xb` para `cake_mq` 4-core + Wi-Fi).
    - Pré-requisitos de segurança e confiabilidade para Kernel Customizado & Stock: correção do `memlimit` multi-fila `999-9915` em `mtk_soc_eth` (evitando sub-reserva `4×` de RAM), previsão de sub-filas `ifb4*` antes da promoção (`doctor.sh` sem falsos `WARN`), guarda `Jool NAT64` / `ipv6_only` em `ark_sync_hybrid_flow_offload()`, guarda anti-regressão `WireGuard`/`AmneziaWG` em `ark_sqm_ifb_cake_mq_min_kbps()`, desbloqueio dual-core Filogic 820 (`MT7981B`) no Kernel ARK e preservação da taxa `_ifb_gro_sz` em `ark_promote_cake_mq()`.
    - `doctor.sh`: separação explícita SW vs. HW offload (`flow_offloading_hw=1` + SQM permanece sempre `FAIL`) + checagens exclusivas do Kernel Customizado (consistência `sysfs` e feed `apk` de `kmods`), com zero alteração de checks em OpenWrt Stock.
    - LuCI Rede → QoS/SQM: banner de perfil do kernel (`Kernel Stock OpenWrt` vs. `ARK Turbo Kernel`) com switch A/B ao vivo, paridade 100% PT-BR / EN / ES (`7.276` chaves PO) e suíte de testes duplos Stock vs. Kernel ARK (`test_qos_resources.py`, `test_hardware_tune.py`, `test_onda2_frontend_spa.mjs`).

## 2.2.40

- **Atualização Incremental v2.2.40 (15/12/2026)**:
  - **Estabilização de Wi-Fi Bufferbloat por Padrão — Opção A (`hw-tune.sh`, `15-ark-dscp-priority.nft`, `wifi.sh`)**:
    - Lavagem DSCP de egressão em `netdev` (`ark_egress_wash` em `br-lan` e portas LAN) para pacotes acelerados por flow offload (`ark_hybrid_ft`), neutralizando DSCPs não confiáveis vindos da WAN (`CS4`/`AF41`/`EF` espúrios que inflam filas WMM `AC_VI`/`AC_VO`) enquanto preserva integralmente marcações intencionais via bit `0x01000000` em `15-ark-dscp-priority.nft`.
    - Calibração Wi-Fi AQL sweet spot de `2.5 ms` (`1500/2500` para `BE`/`VI`) em rádios `HE160`/`HE80` para reduzir picos de latência sob carga sem sacrificar throughput Gigabit/Wi-Fi 6.
    - Sincronização de `iw_qos_map_set` (RFC 8325) também na clonagem de interfaces AP/Satélite (`wifi.sh:_ark_sat_apply_ap_iface`) quando `wifi6_accel != 0`.
  - **Modo Híbrido Wi-Fi SQM Opt-In — Opção B (`hw-tune.sh`, `sqm.sh`, `90-ark-rps-tune`, `src/modules/network.js`, `po/{pt-br,en,es}/ark.po`)**:
    - Novo modo opt-in `equipe_perf.settings.hybrid_wifi_mode` (`fast` padrão | `sqm`) com teto opcional `hybrid_wifi_dl_kbps` (zero bloat em modo `fast`, sem tabelas extras quando desativado).
    - Isolamento seletivo de tráfego Wi-Fi via `ark_wifi_tag` (`netdev`) e `ark_wifi_ct_tag` (`inet`) para rotear downloads de clientes sem fio pelo shaper SQM CAKE enquanto mantém clientes cabeados acelerados no flow offload, com resincronização automática em hotplug de VAPs (`90-ark-rps-tune`).
    - Controles dedicados na aba Rede → QoS/SQM do LuCI (`src/modules/network.js`) com paridade 100% PT-BR / EN / ES (`7.254` chaves PO) e cobertura completa de testes automatizados (`test_hardware_tune.py`, `test_sqm_reliability.py`, `test_onda3_boot_datapath_p1.py`, `test_loop_prevention.py`, `test_onda2_frontend_spa.mjs`).

## 2.2.39

- **Atualização Incremental v2.2.39 (15/12/2026)**:
  - **Desacoplamento LAN BQL / `fq_codel` / PAUSE / Wi-Fi AQL sob SQM (`sqm.sh`)**: `eth0` `BQL limit_max=262144` (`256 KB`), `fq_codel target 5ms`, desativação de quadros PAUSE (`rx`/`tx`), re-sincronização RPS e Wi-Fi AQL por banda agora aplicam sempre que o SQM está ativo (`sqm_on=1`), independentemente de `gaming_ports` (mantendo `eth1` `limit_min=16384` e `netdev_budget` sob `gaming_ports=1`).
  - **Prontidão Linux `>= 7.2` para `cake_mq` & Proteção `mtk_soc_eth` (`sqm.sh`, `qos-resources.sh`)**: gate de kernel em `ark_sqm_ifb_cake_mq_min_kbps()` (leitura determinística via `osrelease` sem vazamento de host, mantendo `0` em OpenWrt `24.10` `6.6` e `25.12` `6.12` sem o patch upstream `701-03` e destravando automaticamente `500000` Kbps em PPPoE / `1000000` Kbps em Ethernet no Linux `>= 7.2` com `>= 4` núcleos); bloqueio de `cake_mq` egress padrão em `mtk_soc_eth` (`mtk_select_queue()` ignora `xps_cpus`, preservando override `sqm.<sec>.ark_egress_mq=1`) e limitação de `dl_children`/`children` pelo nº de núcleos ativos para evitar diluição de `memlimit` por 16 filas.
  - **Afinidade IRQ RSS 4-Core (3 CPUs), Guarda `rxhash` & `lan_rps_spread` (`hw-tune.sh`)**: distribuição de IRQs Ethernet multi-queue RSS em 3 núcleos (`CPU1`, `CPU3`, `CPU0`) mantendo `CPU2` isolada para Wi-Fi em roteadores 4-core; proteção de NICs pai multi-queue RSS (`rx_queues > 1`) contra `ethtool -K <phys> rxhash off`; novo ajuste opt-in `equipe_perf.settings.lan_rps_spread` (`auto` | `1` | `0`).
  - **DHCP Option 61 (`clientid`) Nativo & i18n Triplo (`network.sh`, `src/modules/network.js`, `po/{pt-br,en,es}/ark.po`)**: codificador `ark_encode_dhcp_clientid()` (`hexdump` primário com fallbacks `od`/`awk`, compatível com BusyBox e `RE_DUP_MAX=255` do `musl`, aceitando ASCII `usuario@skydsl|senha`, `hex:`, `0x`, `aa:bb:...` e hex puro `>= 12`), integrado ao `wan-save` (`proto=dhcp`), modal `editWan()` com decodificação reversa amigável para ASCII e `7.246` chaves i18n em 100% de paridade (`PT-BR`/`EN`/`ES`).

## 2.2.38

- **Atualização Incremental v2.2.38 (14/12/2026)**:
  - **3º Sabor Oficial `luci-app-ark-router-ap` (16 MB SPI Flash) & Saneamento Fase 0**: novo perfil dedicado AP/Satélite L2 (`11` dependências essenciais, zero bloat L3 `mwan3`/`sqm`/`tc-full`/`miniupnpd`/`nlbwmon`/`irqbalance`/`kmod-tun` e auto-detecção OTA `actual_profile: 'ap'`), guarda de espaço `/overlay` calibrada em `650 KiB` (upgrade) vs `1.500 KiB` (instalação limpa `ap`), correção do loop de PIO IPv6 expirado em `ark-ipv6-hygiene`, `dhcp_fingerprint.sh` 100% POSIX sem `tr` compatível com `dnsmasq ujail`, skip de EEE em `eth1` no Acer Predator Connect W6x (`hw-tune.sh`), eliminação de falsos positivos em `doctor.sh` (incluindo `wpa_group_rekey='0'` reconhecido como hardening válido anti-queda de roaming) e tradução EN/ES integral das mensagens dinâmicas do Doctor em `src/core/formatters.js`.
  - **ARK Smart RRM & Roaming 2.0 em 4 Camadas (Fases 1–3)**: `ark-cluster-api` com autenticação `ARK-HMAC-SHA256` POSIX, pinning TLS `cluster-master.crt`, reconexão de cluster por janela de `180s` e bloqueio `403` fora de `leases` em `ark-mesh-export`; daemon `ark-rrmd.uc` em `ucode` (100% compatível com `musl` POSIX ERE `[AL-ARK-032]`) com solver global de canais DSATUR + 2-opt (`2.4`/`5`/`6 GHz` PSC, migração CSA sem queda e rollback transacional 2PC), Auto-TPC com **Veto CHD Universal Multi-VAP** e Airtime Soft BTM; `ark-roam-rebind.uc` Sub-módulo 3 (sticky `5`/`6 GHz` peer-verificado com guarda `ap_has_btm` e pruning de heap) somado ao silenciamento de kicks/probes quebrados do `usteer` (`roaming.sh`); painel LuCI `Smart RRM & Multi-AP` (`src/modules/rrm.js`, `rrm.sh`) e `7.242` chaves i18n sincronizadas (`PT-BR`/`EN`/`ES`, + `1.205` strings de UI do backend auditadas).
  - **Fase 4 — Recursos Avançados Opt-In (`19.07`–`25.12+`, Multi-Chipset)**: FT-SAE centralizado (`WPA3 + 802.11r`, 8 portões de elegibilidade, descoberta de BSSID real via `ubus`, `option nasid` e sincronização HMAC de chaves `r0kh`/`r1kh`), Preamble Puncturing Wi-Fi 7 ACS (`punct_acs_threshold=75`, 6 portões `[ PUNCT ]` e bloqueio preventivo de CSA em `EHT*`), coleta passiva 802.11k Global Operating Classes Table E-4 (`ark-rrmd-11k.uc` lazy-loaded via `ub.subscriber`, `0 B` de RAM quando desativado) e prontidão AFC `6 GHz` Standard Power com trava regulatória Anatel BR (`5925–6425 MHz`) e watchdog automático de fallback LPI (`src/modules/rrm_adv.js`, `rrm_adv.sh`).
  - **Hardening de Daemons, SQM Quad-Core, TLS/Self-Update, i18n OOTB & UX (14/12/2026)**: payload ICMP dinâmico por sonda (`ark-netwatchd.uc`); fixação de canal de peers em `local_auto` e filtro de beacons `DIRECT-*` de clientes conectados (`ark-rrmd.uc`) + rebind `Scenario-A` para IoT de borda com alta falha TX e proteção contra downgrade `5 -> 2.4 GHz` (`ark-roam-rebind.uc`); isolamento NAPI/RPS em 4 núcleos no Filogic/MT6000, bypass de filtros `tc` em ingress `besteffort` e desbloqueio de `cake_mq` com validação de fila RSS `rx-1` (`hw-tune.sh`, `sqm.sh`, `qos-resources.sh`, hotplugs `90-ark-rps-tune` e `98-ark-hardware-tune`); `install.sh` e Self-Update com diagnóstico estrito de TLS/CA/clock (`TLS_NO_CA`..`NET_ERROR`), `releases/latest` autoritativo com trava anti-downgrade, dependências `ca-bundle`/`curl` nos sabores Lite/Full (sem `luci-i18n-*-pt-br` forçado) e eliminação de classes POSIX em `tr` no BusyBox (`[AL-ARK-034]`, auditoria `10/10`); detecção OOTB de idioma via `Accept-Language`/`navigator.languages`, além de descoberta direta de SQM no Cockpit e UX de Hybrid Flow Offload em ARM64 (`>= 550 Mbps`).

## 2.2.37

- **Atualização Incremental v2.2.37 (08/12/2026)**:
  - **Internacionalização integral (EN/ES/PT-BR)**: revisão completa dos catálogos (`6.169` chaves PO em 100% de paridade entre `pt-br`/`en`/`es`, `5.960` chaves EN em `i18n.en.js`, zero "Portunglish"), sincronização de idioma em runtime (`luci.main.lang` ↔ `equipe_dashboard.main.language` e `ez-setup-save`), cobertura de atributos e `<optgroup>` no `MutationObserver`, localização das 19 funções de `ark-theme.js`, templates `header.ut`/`header.htm`, `starlink/index.html`, `telemetry.js` e blindagem do auditor `scripts/audit_i18n.py`.
  - **Compatibilidade OpenWrt 25.12 / AdGuard Home 1.0.1 / LuCI 26.339**: parser de clientes persistentes em `devices.sh` compatível com YAML ordenado A-Z e `ucode` (`[[:cntrl:]]` e `index()` de 2 argumentos), `chown adguardhome:adguardhome` + `chmod 0600` pós-`--check-config` em `adblock.sh`/`common.sh`, higiene de `dhcp.apk-new`/`dhcp-opkg` em `ark_post_upgrade_hygiene` e ajuste visual de `.ifacebox-descr` em `cascade.css`.
  - **Resiliência 16 MB SPI, Doctor, UPnP & SQM**: staging/rollback de headroom JFFS2 em `ezsetup.sh:ark_install_package_file` para upgrades em flash 16 MB, limpeza `SC2221/SC2222` e guarda anti-falso-positivo de `mwan3` em Modo AP/Satélite no `doctor.sh`, lock/debounce coordenado de UPnP resync (`55-ark-upnp-resync`, `fw4-upnp-resync.sh`, `doctor.sh`) e margens assimétricas de SQM (`pct_<dl>_<ul>` em `sqm.sh`/`network.sh`).

## 2.2.36

- **Atualização Incremental v2.2.36 (07/12/2026)**:
  - Offload híbrido seletivo bidirecional (`ark_hybrid_ft` em `hw-tune.sh`): além do download (`ct reply`), ativa automaticamente `ct original` (fluxos bulk `cs0` > 256 KB e `avgpkt > 700B`) quando o upload configurado no SQM excede o cutoff de CPU (`400 Mbps` no Cortex-A53 Quad-Core) ou em modo `force`, preservando 100% do shaper CAKE Egress (`diffserv4`, `split-gso`, filas Voice/Video) e eliminando saturação de CPU em fibras simétricas (`800/800 Mbps`, validado ao vivo com Waveform `A+` `+0 ms / +0 ms`).

## 2.2.35

- **Atualização Incremental v2.2.35 (07/12/2026)**:
  - Perfis PPPoE agora salvam e restauram em 1 clique a VLAN da operadora (incluindo remoção automática ao alternar para perfil sem VLAN) e as velocidades contratadas de Download/Upload (sincronizadas automaticamente com o SQM CAKE ao salvar a WAN), com retrocompatibilidade para perfis legados e testes unitários de backend e SPA.

## 2.2.34

- **Atualização Incremental v2.2.34 (07/12/2026)**:
  - Correcoes de resiliencia no upgrade Multi-AP (anti-SIGSEGV do usteerd apos wifi reload, espera nao-fatal waiting_usteer no ark-roam-rebind e filtro de interfaces Guest/desativadas no Doctor).

## 2.2.33

- **Atualização Incremental v2.2.33 (07/12/2026)**:
  - Calibracao cientifica de roaming Multi-AP (iOS/Snapdragon/Android via usteer/hostapd em roaming.sh), purga race-free de sessoes zumbis via Bridge FDB (<6s) e recuperacao segura de dispositivos IoT 2.4 GHz pos-reboot com quarentena anti-flap 24h (ark-roam-rebind.uc), com migracao idempotente no post-upgrade (roam_calib_ver=2).

## 2.2.32

- **Atualização Incremental v2.2.32 (07/12/2026)**:
  - Split inteligente de IRQs em APs Dual-Core/3-Core (hw-tune.sh), integracao nativa do acelerador MediaTek WED L2 (bridger, OpenWrt >= 23.05 + Doctor 'Blindagem AP: WED + Bridger') e clonagem inteligente de AP cabeado multi-SSID (canais anti-interferencia automaticos, criptografia/PMF/isolamento fieis, 802.11r simetrico em psk2, rrm_beacon_report=0 e usteer local_mode=0 multi-AP).

## 2.2.31

- **Atualização Incremental v2.2.31 (06/12/2026)**:
  - Paridade OpenWrt 19.07/fw3 (limites hashlimit, prioridade MAC CONNMARK, offload híbrido, PADT POSIX, archive.openwrt.org e polimento visual LuCI 19.07) + blindagem anti-bootloop completa para Qualcomm QSDK / Acer Predator Connect T7 (mld-wifi0, coldboot probe lock DNR-03, PCIe ASPM/QCN9224, IRQ EDMA, EEE eth0 DNR-08, isolamento qca-nss-ecm vs xt_FLOWOFFLOAD, proteção ABI openwrt_base, switch1, no-split-gso e VAPs/Admin no Ark Setup)

## 2.2.30

- **Atualização Incremental v2.2.30 (05/12/2026)**:
  - Wi-Fi Gaming Low-Latency v2.2.30: matriz AQL/AQM 5 larguras (20-320MHz, VI<=BE, fq_memory_limit escalonado), RT mt76-tx no CPU0, guarda TCP+UDP AC_VI, WMM RFC 8325, he_twt_responder=0, fim da tempestade hotplug guest e blindagem de persistência em fw4 reload (ark_gaming_ports), sysctl rmem_max/wmem_max, wifi reconf e perfil Gigabit

## 2.2.29

- **Atualização Incremental v2.2.29 (04/12/2026)**:
  - Arquitetura D+ validada em benchmark 5-vias (roaming Wi-Fi seguro, ct reply bytes + avgpkt > 700 dobrando UL RPM, compensacao L2 rx_bytes no NetWatch, prioridade por MAC via ct mark, PADT S21 e AQL guard)

## 2.2.28

- **Atualização Incremental v2.2.28 (04/12/2026)**:
  - Endurecimento nftables ark_hybrid_ft (priority filter + 5, ct state established e recarga atômica), blindagem completa de troca dinâmica de portas/VLANs WAN<->LAN e hotplug multi-arquitetura

## 2.2.27

- **Atualização Incremental v2.2.27 (04/12/2026)**:
  - Smart Hybrid Auto-Gate SQM por arquitetura, plano contratado unificado WAN<->SQM por porcentagem, blindagem autorate 93s e daemon NetWatch Zero-Fork em ucode (0,30% CPU)

## 2.2.26

- **Atualização Incremental v2.2.26 (04/12/2026)**:
  - Suíte PPPoE Turbo (PADT nativo ucode, Baby Jumbo RFC 4638, IPv6 RFC 9096 e Raio-X), Modo Híbrido Seletivo SQM CAKE + Flowtable (LAN/Wi-Fi completo) e calibração Wi-Fi 6 AQL por banda.

## 2.2.25

- **Atualização Incremental v2.2.25 (03/12/2026)**:
  - Topologia universal de portas (10M–100G), troca atômica WAN1↔LAN, Modo Tudo LAN e blindagem 64KB GRO/GSO na intranet sem SQM órfão

## 2.2.24

- **Atualização Incremental v2.2.24 (03/12/2026)**:
  - Modo Gamer SQM unificado no Hero e controle inteligente de Download CAKE por hardware

## 2.2.23

- **Atualização Incremental v2.2.23 (03/12/2026)**:
  - Blindagem universal cake_mq multi-SoC (IFB mono-fila + filtro QDMA/DSA em Egress com autocura) e auto-ressincronizacao fw4 de leases miniupnpd em upnp_prerouting

## 2.2.22

- **Atualização Incremental v2.2.22 (03/12/2026)**:
  - Painel de Telemetria em Tempo Real Zero-Fork (ARK-DIAG-005), equivalência matemática GSO/GRO + filtros IPv6 no HFSC+FQ-CoDel, CAKE-MQ/RPS/DSCP dinâmico, suporte Wi-Fi rádio único com leitura real de largura no ar (iwinfo), desativação padrão de economia de energia (ASPM/RuntimePM/USB/Wi-Fi/EEE) e janela rolante de 60s + proteção pós-boot no NetWatch.

## 2.2.21

- **Atualização Incremental v2.2.21 (01/12/2026)**:
  - SQM orphan wan2 & single-restart guard, quad-core RX/TX NAPI+RPS isolation, eth0 LAN fq_codel/BQL tuning & NetWatch UDP/saturation forensic fix

## 2.2.20

- **Atualização Incremental v2.2.20 (01/12/2026)**:
  - Ciclo de vida da VLAN WAN (apenas Desativado e Personalizado 1-4094 com rastreamento e remocao segura de devices 802.1Q criados pelo ARK), NetWatch multi-escala (Lupa 1s e 3 pistas 1h-7d) e ajustes de hardware-tune, SQM e Doctor.

## 2.2.19

- **Atualização Incremental v2.2.19 (30/11/2026)**:
  - Monitor NetWatch 1s (ARK-DIAG-004) com sondas paralelas ICMP+UDP, gráficos multi-escala (5m–7d), exportação nativa Excel (.xlsx) em 3 abas estilizadas (Resumo, Incidentes e Série Temporal) sem aviso CSV e backend netwatch-export otimizado em único awk compatível com teto 256 KiB do rpcd/ubus.

## 2.2.18

- **Atualização Incremental v2.2.18 (25/11/2026)**:
  - Isolamento da topologia Wi-Fi entre SSIDs extras LAN (phy0-ap1) e Visitantes, descoberta nativa de dispositivos cabeados/bridge em IPv6 Puro (SLAAC/NDP via ip -6 neigh) sem falsos positivos de WAN e reconciliação automática de tags DHCP ark_v6only com equipe_devices e Jool NAT64 no Ark Doctor.

## 2.2.17

- **Atualização Incremental v2.2.17 (25/11/2026)**:
  - Auditoria Sênior/Principal (Ondas 1–4): permissão granular de entrada na VPN Cliente wgclient (Admin SSH+Web, Bloqueado, Faixas CIDR da LAN e Rede Toda), pareamento seguro Mesh com token efêmero de 3 min e proteção anti-DNS-Rebinding, wrapper RPCD somente-leitura (/usr/libexec/ark-theme-ro), TLS estrito + sha256sums no OTA, proteção DSA lan4 como wan2, guarda unificada de Flow Offload/PPE com mwan3, validação /proc/pid/cmdline nos daemons, prerm/postrm restaurando tema Bootstrap na remoção, limpeza de 350 MB de binários rastreados no Git, blindagem XSS e 100% i18n PT/EN/ES.

## 2.2.16

- **Atualização Incremental v2.2.16 (25/11/2026)**:
  - Remediação completa dos 15 achados P0 e 10 blocos P1 do Super Manual (segurança Starlink/ksmbd/probe, IPv6/NAT64, limites vs Flow Offloading, SQM/AQL/Conntrack RFC 5382, Wi-Fi/MLO/Doctor, AdBlock/DNS, Speedify/ZeroTier/AmneziaWG), fix de recursão ark-hardware-tune/sqm validado no W6x (OpenWrt 25.12.6) e limpeza de symlinks rc.d legados.

## 2.2.15

- **Atualização Incremental v2.2.15 (24/11/2026)**:
  - Auditoria completa (AUD-001..AUD-011), endurecimento TLS/mesh-export, tema <60KB com ark-guides.js sob demanda, limpeza de overview_v2.* e correção Jool NAT64 Running no Ark Doctor.

## 2.2.14

- **IPv6 Puro (Por Dispositivo & Global) com Fallback Automático NAT64/DNS64 em Kernel (Jool) + ARK Doctor IPv6 Inteligente (19/11/2026)**:
  - **Empacotamento Nativo Jool NAT64 (`Makefile`, `scripts/build-apk-mac.py`, `scripts/build-apk-manual-wsl.sh`)**:
    - Dependências `kmod-jool-netfilter` e `jool-tools-netfilter` integradas nativamente ao pacote `luci-app-ark-router-full` (versão Lite preservada sem dependência fixa para 16 MB SPI Flash / instalação sob demanda).
  - **IPv6 Puro Individual por Dispositivo (RFC 8925 Option 108) & Modo Global `ipv6_only` (`root/usr/lib/ark/modules/devices.sh`, `network_ipv6_mwan.sh`, `src/modules/devices.js`, `network_modals.js`)**:
    - Novo seletor tri-estado por dispositivo (`⚡ Pilha Dupla` / `🟣 IPv6 Puro (Sem IPv4)` / `🚫 IPv4 Puro`) com badge dedicado, bloqueio automático de conflitos IPv4, snapshot `saved_v4_ip` (Anti-Blind-Restore), RFC 8925 Option 108 (`dhcp.ark_v6only`) compatível com iPadOS/iOS/macOS/Android/Windows e isolamento `fw4` (`nftables` `set ipv6_only_macs`) + `fw3` (`iptables`).
    - Ativação automática sob demanda do **Jool Kernel NAT64** (`ark_nat64`, prefixo `64:ff9b::/96`, `lowest-ipv6-mtu 1280`, persistência `/etc/ark/ark_nat64.sh` + `firewall.ark_nat64`) e **DNS64** em dois cenários inteligentes:
      - **Por dispositivo em rede Pilha Dupla**: redirecionamento cirúrgico por MAC (`chain prerouting_dns64` -> `2606:4700:4700::64`) mantendo todos os demais dispositivos Dual-Stack 100% intactos (`2606:4700:4700::1111`).
      - **Modo Global `ipv6_only` (IPv6 como primário na LAN)**: anuncia `dhcp.lan.dns` DNS64 (`2606:4700:4700::64`, `2606:4700:4700::6400`) + `dhcp.lan.ra_pref64='64:ff9b::/96'` para suporte nativo a 464XLAT/CLAT.
      - Desligamento e limpeza automáticos do Jool NAT64 (0% CPU em standby) quando nenhum dispositivo ou modo IPv6 Puro estiver ativo.
    - **Higiene DNSv6 em Modo Relay / AllServers / Hotplug (`network_ipv6_mwan.sh`, `system.sh`, `15-ark-ipv6-hygiene`)**:
      - Nova função idempotente `ark_sync_lan_ipv6_dns()` impede vazamento de `fe80::1` link-local em modo Relay IPv6 (configurando `dhcpv6=server` local com Cloudflare IPv6 + fallback automático para DNS IPv6 global da operadora / ULA) e regra `ARK-FastFail-LAN-DoH-Relay-v6` para evitar fallback lento de DoT porta 853.
  - **ARK Doctor Inteligente — Zero Falsos Positivos em IPv6/NAT64 & Higiene (`root/usr/lib/ark/modules/doctor.sh`, `common.sh`)**:
    - Nova auditoria autônoma **`NAT64 / DNS64 (Jool IPv6 Puro)`** com auto-reparo (`--fix`) para standby limpo, instância Jool, persistência `/etc/ark/ark_nat64.sh`, `prerouting_dns64`, DNS64 e `ra_pref64`.
    - `Coerência IPv6 (Dashboard vs LAN)` atualizada para reconhecer `ra=relay` + `dhcpv6=server` como válido, auditar `fe80::` e `PREF64`/`DNS64` em `ipv6_only`, e `Tabela de Clientes` isenta de falso aviso quando `dhcp.lan.ignore=1` é intencional no modo `ipv6_only`.
    - Correção de falso positivo em `running ksmbd` (`pgrep -f ksmbd` -> `pgrep -x ksmbd.mountd`).
  - **Testes & Cobertura i18n (`tests/test_wan_matrix.py`, `po/{en,es,pt-br}/ark.po`)**:
    - Adicionados `test_37` a `test_41` cobrindo IPv6 Puro (`fw4`/`fw3`), DNSv6 Relay/AllServers, ciclo completo Jool NAT64/DNS64 e ARK Doctor zero falso positivo + auto-reparo; 100% traduzido em PT-BR, EN e ES.

## 2.2.13

- **Atualização Incremental v2.2.13 (19/11/2026)**:
  - Ajustes incrementais pré-integração NAT64/DNS64.

## 2.2.12

- **Atualização Incremental v2.2.12 (18/11/2026)**:
  - Correção do botão Editar Internet (inicialização de field antes de vlanField).
  - **Auto-MTU Inteligente Universal & Modo Manual Soberano (1280 a 2000B, incluindo Mini Jumbo)**:
    - **Backend (`root/usr/lib/ark/common.sh`, `root/usr/lib/ark/modules/network.sh`)**:
      - Nova função `ark_probe_path_mtu` para sondagem ativa PMTUD com flag Don't Fragment (`-F`) detectando diretamente respostas ICMP `!F-<mtu>` em <0.1s.
      - Novo comando RPC `wan-probe-mtu` para teste sob demanda na interface web.
      - Suporte a `mtu_mode` (`auto` | `manual`) e `manual_mtu` (1280 a 2000B) em `wan-optimize-status` e `wan-optimize-set`, com ajuste automático da porta física (incluindo Baby Jumbo 1508B e Mini Jumbo até 2000B).
      - Sincronização em cascata para TCP MSS Clamping (`firewall mtu_fix=1`), IPv6 Router Advertisement (`dhcp.lan.ra_mtu`, com clamping seguro $\le 1500$ na LAN) e túneis WireGuard (`wg0`/`wgclient` em $\text{MTU} - 80$, ex.: 1412B para WAN 1492B).
    - **Hotplug Universal (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo`)**:
      - Generalizado para atuar em todas as WANs (PPPoE, DHCP, IP Fixo atrás de ONT, 4G/5G, Starlink) no evento `ifup`, garantindo persistência do MTU manual ou sondagem assíncrona no boot.
    - **Frontend (`src/modules/network_modals.js` & bundle `overview.js`)**:
      - Novo seletor no modal de Otimização de Conexão entre **Automático Inteligente (Fast PMTUD)** com botão de sondagem ao vivo e **Modo Manual / Personalizado** com chips rápidos (`1492`, `1500`, `1460`, `1420`, `1380`, `2000`), campo numérico livre (1280–2000B) e preview dinâmico da cascata TCP MSS / IPv6 RA / WireGuard.
    - **Testes & Homologação (`tests/test_wan_matrix.py`)**:
      - Adicionado `test_38_universal_auto_and_manual_mtu` (38/38 testes aprovados) e validação em hardware real (Acer Predator W6x) pós-reboot com LAN 1500B, WAN 1492B, IPv6 RA 1492B e WireGuard 1412B (0% perda sem fragmentação).

## 2.2.11

- **Atualização Incremental v2.2.11 (18/11/2026)**:
  - Compilação e atualização incremental de pacote.

## 2.2.10

- **Atualização Incremental v2.2.10 (18/11/2026)**:
  - Adiciona assistente de VLAN WAN, filtro de abas e correcoes de toasts e status

## 2.2.9

- **Atualização Incremental v2.2.9 (17/11/2026)**:
  - Compilação e atualização incremental de pacote.

## 2.2.8

- **Atualização Incremental v2.2.8 (16/11/2026)**:
  - Compilação e atualização incremental de pacote.

## 2.2.7

- **Atualização Incremental v2.2.7 (12/11/2026)**:
  - Salvaguarda inteligente pós-upgrade: autocura contra drift de serviços reativados indevidamente no `apk`/`opkg upgrade`, remoção de controllers Lua órfãos em OpenWrt 25.x (ucode puro), preservação automática do Circuit Breaker do AdGuardHome e saneamento seletivo de arquivos `.apk-new`/`-opkg`.
  - Check #26 do ARK Doctor ("Higiene Pós-Upgrade e Pacotes") com diagnóstico preciso via regex de limites de palavras e hook de boot no `ark-hardware-tune`.

## 2.2.5

- **Atualização Incremental v2.2.5 (11/11/2026)**:
  - Modo HUB: Switch Gigabit L2 puro e Wi-Fi sob demanda

## 2.2.4

- **🛡️ Auditoria Determinística ECC (39/39 pts), AgentShield Grade A (100/100), Dimensionamento Dinâmico de Conntrack e Otimização Multi-Core de QoS/IFB (08/11/2026)**:
  - **Governança e Hardening ECC Determinístico (`harness-audit.js` & `AgentShield`)**:
    - Alcance de **39 / 39 pontos (100% de conformidade, 16/16 checks)** no harness de integridade contínua.
    - Classificação máxima **Grade A (100/100)** no AgentShield com 0 vulnerabilidades.
    - Estabelecimento de políticas de segurança e automação: `SECURITY.md`, `.github/CODEOWNERS`, `.github/dependabot.yml`, `.claude/hooks.json` e `.mcp.json`.
  - **Dimensionamento Dinâmico de Recursos & Conntrack (`ark-hardware-tune`, `99-ark-conntrack.conf`)**:
    - Calibração de `net.netfilter.nf_conntrack_max` baseada no perfil de hardware e memória RAM: 65.536 entradas para dispositivos flagships (1GB+ RAM, ex: Acer Predator Connect W6x e T7), 16.384 para dispositivos intermediários (256MB RAM) e 4.096 para dispositivos compactos (128MB RAM), eliminando riscos de Kernel Panic por OOM.
    - Otimização de timeouts de conexão (`tcp_timeout_established` em 7200s, `tcp_timeout_close_wait` em 30s) para suporte massivo a conexões concorrentes de jogos e P2P.
  - **Eficiência de Rede & Despacho Multi-Core de QoS (`sqm.sh`, `ark-hardware-tune`)**:
    - Calibração de filas IFB e afinidade de interrupções multi-core para eliminar estrangulamentos de CPU ao saturar conexões gigabit (>900 Mbps) sob QoS ativo.
  - **Homologação Estrita em Ambiente Virtual UTM e Roteador Físico W6x (`192.168.73.1`)**:
    - Bateria canônica de 226 testes executada na VM UTM OpenWrt com 100% de aprovação (226/226 passed).
    - Deploy físico, simulação (`apk add --simulate`) e upgrade com sucesso no hardware real (`192.168.73.1`).
    - Validação de integridade de runtime (uhttpd, rpcd, conntrack 65536, HTTP 200) e inspeção visual via Playwright nos formatos Desktop e Mobile 390px.

## 2.2.3

- **Atualização Incremental v2.2.3 (08/11/2026)**:
  - Compilação e atualização incremental de pacote.

## 2.2.2

- **Atualização Incremental v2.2.2 (08/11/2026)**:
  - Desacoplamento Starlink/Speedify e saneamento de concorrência

## 2.2.1

- **🎯 Promoção Ingress `u32` para UDP Curto (`<= 256B`) na Fila `Voice` / `1:10` com Guarda Anti-Reordenação `QUIC 443` (`[AL-ARK-103]`) & Blindagem Lógica de Locks, Caches, UI e Ordem de Execução SQM (04/11/2026)**:
  - **Promoção Universal de UDP Curto (`<= 256B`) no Ingress (`sqm.sh` & `ark_hfsc_fqcodel.qos` — `[AL-ARK-103]`)**:
    - No código do `sch_cake.c` (`cake_select_tin()`), quando a regra `pref 1` do Ingress carimba `skbedit priority ${cake_handle}2` (`Best Effort`), o CAKE obedece ao `skb->priority` e **ignora completamente o DSCP do cabeçalho IP** antes do redirecionamento `mirred` para `ifb4*`. Por isso, sondas de latência WebRTC (`bufferspeed.com`), VoIP e pacotes UDP de jogos que chegavam da internet em portas altas efêmeras não casavam nas regras de ICMP/DNS e ficavam presos na fila `Best Effort` (`+76 ms`) atrás dos 16 fluxos pesados de Download TCP.
    - `ark_apply_ingress_voice_tin_filters` (`sqm.sh`) e `ark_hfsc_apply_filters` (`ark_hfsc_fqcodel.qos`) agora promovem todo pacote **UDP curto (`<= 256 bytes`: `match u16 0x0000 0xff00 at 2` no IPv4 e `at 4` no IPv6)** diretamente para a **Tin `Voice` (`${cake_handle}4`, atraso médio de `9 µs` / `0,009 ms`)** no CAKE e para a **Fila `1:10` Real-Time (`prio 7`/`prio 8`)** no HFSC, mantendo guarda explícita para **`UDP sport/dport 443` (`QUIC / HTTP3`)** na fila `Best Effort` / `1:20` (`pref 6`/`pref 7` no CAKE, `prio 5`/`prio 6` no HFSC) para zero reordenação de pacotes.
  - **Idempotência de Locks de Mutação, Invalidação Atômica de Caches & Fechamento de Descritores em Subshells (`common.sh`, `serialized-job.sh`, `equipe-dashboard-control`, `doctor.sh`, `wifi.sh`, `network.sh`, `network_ipv6_mwan.sh`, `devices.sh`, `ezsetup.sh`)**:
    - Posse estrita do lock (`_ark_has_mut_lock=1` vs variável herdada `ARK_MUTATION_LOCK_HELD`), remoção da condição de corrida `[ -z "$owner_pid" ]`, avaliação de `ark_is_mutating_action "$ACTION" "$@"` com todos os argumentos posicionais (`wifi-band-steer set`, `vpn-killswitch toggle`, `feature-toggle`), e invalidação atômica de todos os caches (`ark-hw-cache`, `ark-perf-cache`, `ark-stations-cache`, `ark-mwan-cache`, `ark-features.cache`) **antes** de liberar `/tmp/ark_mutation.lock` (e `fetchCapabilities(true)` no frontend JS).
    - Fechamento explícito de descritores (`</dev/null >/dev/null 2>&1 &`) em 29 subshells assíncronos de segundo plano e recarga `service rpcd reload` em segundo plano no `system-package-op` para nunca derrubar a resposta HTTP/ubus da própria chamada RPC.
  - **Ordem Determinística de Promoção SQM/CAKE & Prevenção de Reabertura Fantasma de Modais (`sqm.sh`, `devices.sh`, `ezsetup.sh`, `doctor.sh`, `lifecycle.js`, `formatters.js`, `network_modals.js`)**:
    - Execução sequencial de `switchProfile` (`profile` ➔ `sqm-toggle`) e garantia de que `/etc/init.d/sqm restart/stop` sempre execute **antes** de `sync_sqm_flow_offload` + `ark_promote_cake_mq` em todas as 10 rotas de mutação SQM.
    - Guarda `_arkModalClosing` em `closeModal` (`src/core/formatters.js`) impedindo que cliques em botões ou no backdrop durante os `180ms` da animação de saída reabram um modal fantasma, e preservação do modal da Central de Desempenho aberto ao alternar switches individuais.
  - **Suíte de Testes Locais `25x` Mais Rápida & Internacionalização Tripla `100%` (`5.005` chaves)**: Execução completa da suíte (`pytest` + auditorias) acelerada para `~3.8s` e cobertura 100% validada em PT-BR, EN e ES (`5.005` chaves).

## 2.2.0

- **⚡ Engenharia de Execução Ultra-Rápida (`-93,4%` Latência RPC / `15x`), Coalescência de Hotplugs em `0ms`, Blindagem de Cold-Boot & Mapa Determinístico `CODE_MAP.md` (04/11/2026)**:
  - **Fast-Path de Cache em RAM no Topo do Dispatcher (`equipe-dashboard-control`, `system.sh`, `system_hardware_leds.sh`, `network.sh`, `doctor.sh`)**: As rotas de polling de alta frequência (`system-perf-status`, `system-hardware-info`, `mwan-status-fast`/`mwan-status` e `doctor-status`) agora respondem diretamente da RAM (`/tmp/ark-*-cache.json`) no topo de `equipe-dashboard-control` **antes** do parser `/bin/ash` carregar `common.sh` e os módulos `.sh` (~10.400 linhas), atualizando em tempo real os contadores voláteis (`/proc/stat` `usage_pct`, `/proc/meminfo` `mem_avail_kb` e `nf_conntrack_count`). No hardware real (`Acer Predator W6x` `MT7986`), o tempo de 20 chamadas RPC consecutivas caiu de **`1.96 s` (`98.0 ms/chamada`) para `0.13 s` (`6.5 ms/chamada`) — 15x mais rápido (`-93,4%` de tempo de CPU)**.
  - **Coalescência Non-Blocking de Hotplugs & Isenção de Lock para LEDs (`equipe-dashboard-control`, `common.sh`)**: Chamadas automáticas de segundo plano (`ark-doctor --auto` / `audit-system --auto`) verificam imediatamente no topo do dispatcher se já existe uma auditoria ou transação ativa (`kill -0` em `/tmp/ark-doctor.lockdir/pid` ou `/tmp/ark_mutation.lock/pid`) e saem em `0ms` em vez de enfileirar dezenas de processos no timeout de `12s`. As ações de LED (`update-wan-led` e `update-led-alert`, que operam apenas em `/sys/class/leds/`) foram classificadas em `ark_is_readonly_action()`, eliminando qualquer contenção com o lock global de UCI.
  - **Early-Exit em Hotplugs de Rede & Blindagem de Cold-Boot (`90-ark-rps-tune`, `98-ark-hardware-tune`, `99-ark-led-wan`, `99-ark-router-leds`, `99-ark-router-dhcp-sanitize`, `ark-wireguard-wan-sync`)**:
    - Filtragem imediata de interfaces virtuais/wireless (`lo|ifb*|wlan*|phy*|ath*|ra*|mld*|wg*|zt*|tun*|tap*|br-*|wan6*`) antes de carregar bibliotecas `.sh`, zerando spawns desnecessários em tempestades de boot/reconexão.
    - Correção da opção UCI `dhcp.@dnsmasq[0].dnsforwardmax='3000'` (lida pelo `/etc/init.d/dnsmasq` do OpenWrt para gerar `--dns-forward-max=3000`), eliminando definitivamente o estrangulamento `Maximum number of concurrent DNS queries reached (max: 150)` durante a reconexão simultânea de clientes pós-reboot.
    - Fallback DNS direto (`nslookup <endpoint> 1.1.1.1`) em `ark-wireguard-wan-sync` quando o `https-dns-proxy` local ainda está inicializando no cold-boot, eliminando travamentos de `getaddrinfo()` em túneis WireGuard.
  - **Mapa Determinístico de Código (`docs/CODE_MAP.md`) & Mapa Mestre de Documentação em 4 Camadas (`docs/README.md`, `PLAYBOOK.md`, `audit_docs.py`)**: Novo gerador `scripts/generate_code_map.py` (integrado ao `tests/run_local_tests.sh`) que indexa todas as rotas CLI/RPC, locks/caches, daemons, hotplugs e todas as funções `.sh` e métodos `.js` com linha inicial e final exata (`StartLine`–`EndLine`), acompanhado da catalogação de 100% dos 37 arquivos `.md` em `docs/README.md` (protegida pela trava #9 em `scripts/audit_docs.py`) e índice de salto rápido no `PLAYBOOK.md`.
  - **Homologação Real no Cloudflare Speed Test (`speed.cloudflare.com`)**: Ping ocioso `4.86 ms` (Jitter `0.19 ms`), Download saturado (`740.6 Mbps` TCP / `~778 Mbps` wire) com ping sob carga de **`4.97 ms` (`+0.08 ms` bufferbloat)**, Upload com ping sob carga de **`4.63–4.72 ms` (`+0.00 ms` bufferbloat)** e `0` drops nas filas `1:10` Real-Time e GMAC `eth1`.

## 2.1.9

- **🏆 Engenharia Master de QoS Dual-Engine (`HFSC + FQ-CoDel Turbo` vs `CAKE Layer Cake`), RPS Multi-Core Simétrico `7/3`, BQL `512 KB` Anti-Drop PPPoE & Isolamento `IEEE 802.3x` (03/11/2026)**:
  - **Arquitetura Dual-Engine de QoS com Escolha Inteligente no Painel (`sqm.sh`, `ark_hfsc_fqcodel.qos`, `render.js`, `network.js`)**:
    - **🛡️ Opção 1 — `CAKE (Layer Cake / DiffServ4)`**: Motor clássico `sch_cake` com isolamento automático por host (`dual-srchost` / `dual-dsthost`), `nat`, `wash`, `no-split-gso` e 4 filas DiffServ (`Voice CS4/CS6`, `Video AF41`, `Best Effort CS0`, `Bulk CS1`).
    - **🚀 Opção 2 — `HFSC + FQ-CoDel Turbo (Gamer & Gigabit Inteligente)`**: Novo motor `/usr/lib/sqm/ark_hfsc_fqcodel.qos` que combina curvas matemáticas **HFSC (`Hierarchical Fair Service Curve`)** em 3 classes elásticas com **FQ-CoDel (`1024` fluxos hash)**:
      - **Fila `1:10` Real-Time (`rt` curve)**: Curva em duas inclinações (`m1 = 40%` durante `d = 8ms`, `m2 = 20%`) exclusiva para pacotes pequenos (`<= 511 bytes` via guarda `u32 match u16 0x0000 0xfe00 at 2`) de Jogos UDP, VoIP, ICMP Ping, DNS, `L4S ECT(1)` e TCP SYN/ACK, garantindo despacho determinístico em **`< 1 ms`** e bloqueando super-pacotes GRO de `16 KB` de invadirem a fila de tempo real.
      - **Fila `1:20` Interactive & Speed (`FQ-CoDel Turbo`)**: `ls` elástico até `100%` da banda (`ul rate ${RATE}kbit`), `quantum 1514` (1 quadro Ethernet por rodada DRR, substituindo o padrão `6056` do kernel), `flows 1024` e suporte nativo a **`ce_threshold` (L4S RFC 9332)**.
      - **Fila `1:30` Bulk Scavenger (`CS1`)**: Isola torrents, backups e atualizações pesadas no Upload (`m2 = 5%`), liberando `95%` da banda instantaneamente e restringindo o filtro `CS1` ao Egress para evitar estrangulamento de Download quando provedores remarcam tráfego para `CS1`.
  - **Calibração Automática por Perfil de WAN (`xpon_bridge`, `xpon_vlan`, `dhcp_cable`, `mobile_starlink`) & MTU Inteligente (`T-093`)**:
    - **Fibra GPON/XPON PPPoE (`xpon_bridge` / `xpon_vlan`)**: Overhead exato `34B` (`38B` c/ VLAN `802.1Q`), `mpu 64`, `target 2ms / interval 40ms / ce_threshold 1.5ms` ($\ge 300$ Mbps) e suporte nativo a **RFC 4638 Baby Jumbo Frames** (`eth1=1508` ➔ `pppoe-wan=1500` zero fragmentação).
    - **Cabo DOCSIS / IPoE (`dhcp_cable`)**: Overhead `18B` (`mpu 64`) e `target 4ms / interval 60ms` para absorver o jitter natural de requisição/concessão DOCSIS sem perda de velocidade.
    - **Starlink, 4G/5G & Rádio (`mobile_starlink`)**: Overhead `18B`, `target 10ms / interval 120ms / ce_threshold 5ms` e integração elástica com o **ARK Autorate** (`tc class change` em tempo real sem derrubar conexões).
    - **RFC 4821 PLPMTUD & MTU Dinâmico**: `tcp_mtu_probing=1` + `tcp_base_mss=1024` ativos globalmente, cálculo automático de MTU para WireGuard (`1412` em PPPoE `1492`, `1420` em Baby Jumbo/IPoE `1500`, `1380` em `mobile_starlink`) e `mtu_fix=1` na zona `zerotier`.
  - **Base BufferSpeed de 80+ Portas de Jogos, NAT Aberto Assistido (`180s`) & Escalonamento Multi-Core Simétrico (`[AL-ARK-100..102]`)**:
    - **80+ Jogos, Consoles & Cloud Gaming (`sqm_gaming_ports`)**: Novo botão de 1 clique no Card e Modal de QoS que ativa marcação bidirecional (`CS4` + `ct mark 0xa0`) para PS5/PSN, Xbox Live, Nintendo Switch, CS2/Valve, Valorant, Call of Duty/Warzone, Fortnite, EA FC/Apex, League of Legends, Overwatch 2, Roblox, Minecraft, Discord Voz e GeForce NOW/Xbox Cloud, acompanhado de fast-path no firewall (`ark_gaming_forward`) e timeout UDP estendido para `180s` (NAT Aberto estável).
    - **Eliminação da Fila Oculta de `159 ms` na `CPU2` sob Carga Combinada (`[AL-ARK-100]`)**: Em testes simultâneos `16 Down + 16 Up`, fixar todas as portas LAN em um único núcleo (`rps_cpus=1`) acumulava `1.285 pacotes` na fila FIFO `input_pkt_queue` da `CPU2` (`159.09 ms` de atraso antes da bridge). O `ark-hardware-tune` e o `90-ark-rps-tune` agora aplicam **RPS Multi-Core `rps_cpus=7` (`CPU0+CPU1+CPU2`)** nas portas LAN (`lan1..lan4`) e **`rps_cpus=3` (`CPU0+CPU1`)** em `pppoe-wan` e rádios Wi-Fi (`phy*`), mantendo a **`CPU3` (`IRQ 123`) 100% dedicada ao DMA RX** (`0%` perda) e elevando o orçamento NAPI (`net.core.dev_weight=256`, `net.core.netdev_budget=1200`). Resultado: o atraso interno de Upload do roteador (`Rtr_UL_Delay`) caiu de `50–159 ms` para **`0.10–0.44 ms`**.
    - **Eliminação de Descartes Secundários PPPoE (`0x8864`) no GMAC (`[AL-ARK-101]`)**: O `fq_codel` da interface física `eth1` abaixo da `pppoe-wan` não enxerga bits ECN em quadros PPPoE (`0x8864`), causando `4.293` descartes silenciosos de TCP sob estresse. O ARK agora calibra `limit_min=524288` (`512 KB`) no BQL físico de `eth0`/`eth1` e ajusta a folha `fq_codel` do GMAC para `target 50ms interval 500ms quantum 1514 noecn`, transferindo 100% do controle AQM para o motor SQM da `pppoe-wan` com **zero descartes secundários (`dropped 0`)** e backlog físico `< 0.5 ms`.
    - **Isolamento de Tempestades de Pause Frames `IEEE 802.3x` (`[AL-ARK-102]`)**: Desativação automática de controle de fluxo L2 (`ethtool -A ... autoneg off rx off tx off`) nas portas do switch DSA e GMACs, impedindo que adaptadores USB-Ethernet de clientes pausem o transmissor físico do roteador (`RxPause: 327.455` ➔ `+0`) e preservando o ping de toda a casa.
  - **Documentação Científica Completa**: Inclusão da [`ENCICLOPEDIA_MASTER_QOS_KERNEL_LINUX_ARK_2026.md`](docs/ENCICLOPEDIA_MASTER_QOS_KERNEL_LINUX_ARK_2026.md) e [`ENGENHARIA_QOS_DUAL_ENGINE_E_MTU_2026_11.md`](docs/ENGENHARIA_QOS_DUAL_ENGINE_E_MTU_2026_11.md).
  - **Internacionalização 100% Homologada & Empacotamento Local `v2.1.9-r1`**: Cobertura tripla completa (`4.502` chaves em PT-BR, EN e ES) e pacotes `.apk`/`.ipk` compilados localmente com auditoria `9/9` aprovada.

## 2.1.8

- **🚀 Motor SQM/CAKE Next-Gen (Inspirado no QoSmate + Qosify + `cake_mq`) & Unificação de Baixa Latência Nativa (01/11/2026)**:
  - **Auto-Classificação DSCP Zero-Config + Persistência Bidirecional `ct mark` (`0x80 | dscp`) & Fast-Path WAN TCP**: Regras em `/etc/nftables.d/15-ark-dscp-priority.nft` (e paridade em `fw3` legado) classificam automaticamente jogos em tempo real (portas competitivas e heurística comportamental UDP `<= 256B` ➔ `CS4`), VoIP/Discord (`5060–5061`, `50000–50100` ➔ `CS4`), videoconferências WebRTC/Zoom/Teams (`3478–3497`, `8801–8810` ➔ `AF41`), DNS/NTP/DHCP (`CS6`) e BitTorrent/P2P (`6881–6889`, `51413` ➔ `CS1` Bulk), gravando no `ct mark` (byte inferior `0x000000ff`, preservando `mwan3` em `0xffffff00`), restaurando o DSCP nos pacotes de Download e aplicando saída rápida (`return`) para downloads TCP massivos não marcados.
  - **Desbloqueio Multicore de Download PPPoE + IFB (`ark-hardware-tune` & `90-ark-rps-tune`)**: No pipeline `eth1 ➔ pppoe-wan ➔ ifb4pppoe-wan`, o `ifb_ri_tasklet` restaura `skb->dev = pppoe-wan` após o `split-gso` do CAKE (~62.000 pps). O `ark-hardware-tune` agora ativa `rps_cpus = $rps_mask` em `pppoe*` (distribuindo os pacotes pós-CAKE entre todos os núcleos) e desativa `rps_cpus = 0` no portador físico bruto do PPPoE (`eth1`) e no `ifb*` (`rx-gro-list off`), eliminando a contenção de spinlock pré-CAKE e o gargalo mono-core pós-CAKE, além de fixar a afinidade de CPU das threads `napi/mtk_eth-*` e `napi/phy*` e calibrar o `aql_txq_limit` do Wi-Fi 5 GHz/6 GHz (`3500/6000 us`, `aql_threshold 24000 us`) para evitar inanição de DMA em canais `HE160`.
  - **Inteligência Adaptativa de `ack-filter`, `rtt` e `cake_mq` (`sqm.sh` & `doctor.sh`)**: Ativação dinâmica de `ack-filter` exclusivamente em conexões assimétricas ($\ge 5:1$) e `no-ack-filter` em fibra simétrica; `rtt 100ms` (`target 5ms`) calibrado para rajadas GRO de 68 KB em fibra de alta velocidade e `rtt 150ms` para Starlink/Satélite; promoção seletiva para `cake_mq` apenas em interfaces físicas multi-fila reais (`queues/tx-1`) mantendo `use_mq=0` nas interfaces virtuais `ifb4*`.
  - **Simplificação da Interface (Remoção do "Modo Gamer" Redundante)**: Como todas as otimizações de baixa latência, anti-bufferbloat e priorização de jogos agora operam 100% do tempo por padrão, o botão/seletor de perfil operacional "Modo Gamer" foi removido da interface.
  - **Empacotamento Local v2.1.8-r1**: Pacotes APK e IPK compilados localmente com auditoria completa aprovada.

## 2.1.7

- **⚡ Controle Direto de Potência Wi-Fi (dBm) & Blindagem Automática do LuCI (31/10/2026)**:
  - **Ajuste de Potência de Transmissão por Rádio (dBm / mW)**: Novo modal interativo no cartão Wi-Fi (`Potência (dBm)`) que consulta diretamente os níveis suportados pelo chip de RF via `iwinfo txpowerlist`, oferecendo seleção precisa em dBm e presets rápidos: *Máxima do Hardware*, *Balanceada Anti-Sticky (15 / 20 dBm)* e *Baixa / Apartamento (12 / 14 dBm)*.
  - **Proteção e Autocura Automática após LuCI ("Salvar e Aplicar")**: Gancho idempotente instalado em `/sbin/reload_config` e script de hotplug `/etc/hotplug.d/net/99-ark-doctor`. Qualquer alteração realizada nos menus genéricos do LuCI tradicional aciona o Ark Doctor silenciosamente com autocura (`--auto`), impedindo que o LuCI desative otimizações críticas como `legacy_rates=0` ou `multicast_to_unicast=1`.
  - **Blindagem de Sono e Estabilidade para IoT e Mobile**: Parâmetros de RF blindados contra desconexões cíclicas (`wpa_group_rekey=0`, `skip_inactivity_poll=0`, `max_inactivity=86400`, `disassoc_low_ack=0` e `twt_responder=0`).
  - **Internacionalização 100% Homologada**: Cobertura tripla completa (PT-BR, EN e ES) com novos termos de RF e potência certificados.
  - **Empacotamento Local v2.1.7-r1**: Pacotes APK e IPK compilados localmente com integridade validada em 87 testes automatizados.

## 2.0.3

- **🚫 Fim Definitivo do Cache de Interface no Navegador (`mtime` Dinâmico + `resource_version` Automático) (19/10/2026)**:
  - **Invalidação Automática por Timestamp de Disco (`header.ut` / `header.htm`)**: Os templates do tema ARK (`ucode` no OpenWrt 22.03–25.12+ e `Lua` no OpenWrt 19.07–21.02) agora calculam dinamicamente `ark_rev = <versão>-<mtime_overview>-<mtime_theme>` direto do sistema de arquivos e injetam uma tag sentinela `<script type="application/json" src=".../luci.js?v={{ ark_rev }}"></script>` antes do carregador base do LuCI, fazendo com que `L.require('view.equipe-dashboard.overview')` utilize `?v=<ark_rev>` em vez da versão estática do firmware.
  - **Sincronização Total de Assets (`overview.css`, `cascade.css`, `mobile.css`, `ark-theme.js` e `i18n.*.js`)**: Todos os recursos estáticos e dicionários de idioma usam `window.ARK_ASSET_REV`, garantindo que qualquer atualização OTA ou alteração de arquivo em disco seja carregada imediatamente no primeiro acesso, sem necessidade de limpar cache do navegador.
  - **Expurgo Ativo Pós-OTA (`render.js` & `system.js`)**: Ao concluir uma atualização OTA ou detectar mudança de versão, o painel invalida o cache HTTP do `overview.js` (`fetch(..., { cache: 'reload' })`), limpa `ark_caps` em `sessionStorage`/`localStorage` e recarrega com cache-buster automático.

## 2.0.2

- **⚡ Otimização RF 2.4 GHz (`256-QAM` + Anti-Saturação `22 dBm`), OTA Instantâneo & Blindagem de Boot (19/10/2026)**:
  - **Otimização Autônoma Wi-Fi 2.4 GHz (`vendor_vht=1` + Teto Anti-Saturação `22 dBm`)**: Ativa automaticamente `256-QAM` (`vendor_vht=1`) no rádio 2.4 GHz (+33% de velocidade física para clientes Wi-Fi 5 sem afetar dispositivos IoT) e limita automaticamente a potência do 2.4 GHz a `22 dBm` em roteadores Dual-Band quando em automático (`30 dBm`), eliminando saturação de LNA (`-15 dBm`), zerando tempestades de `tx failed` e destravando o *Band Steering* (`802.11v BSS Transition`) para o 5 GHz (`160 MHz`).
  - **Verificador OTA Instantâneo (`self-update-check force` + Cache-Buster CDN)**: O botão "Verificar atualização" agora força consulta em tempo real ao GitHub (`force`) com cache-buster `?t=<timestamp>` no CDN Fastly, TTL reduzido para 5 minutos em respostas negativas e suporte a `./data.tar.gz` na extração de contingência de `.ipk`.
  - **Blindagem de Boot (`https-dns-proxy` + `ark-hardware-tune` + `cronloglevel`)**: Limpeza completa de seções anônimas UCI do `https-dns-proxy` (`@https-dns-proxy[0]`) evitando colisão na porta `5054` no boot, *debounce* de 10 segundos no `ark-hardware-tune` contra disparos simultâneos de hotplug (`wan` + `wan6`) e ajuste automático de `cronloglevel='9'`.

## 2.0.1

- **🛡️ Autocura Universal & Compatibilidade Multi-Geração OpenWrt (`19.07` a `25.12+`) (19/10/2026)**:
  - **Introspecção de Topologia `/etc/board.json` (`swconfig` vs `DSA`)**: Detecção autônoma da porta física de WAN (`port 5`, `eth1`, `wan`) e da porta de CPU (`0t`/`6t`) sem sobrescrever `switch_vlan` com dígitos de `eth0.2`, mantendo `network.wan.ifname` e `network.wan.device` sincronizados e removendo seções `config device` (`type='8021q'`) conflitantes em sistemas `swconfig`.
  - **Auto-MTU Inteligente & Blindagem L2 (`eth0.2` em `1500` + `pppoe-wan` em `1492`)**: Verificação prévia somente-leitura (`ark_dev_supports_mtu`) do teto real do driver (`maxmtu` e `ag71xx`/`fec`) antes de `ip link set`, preservando a camada L2 (`eth0`/`eth0.2`) em `1500` bytes sem resetar os anéis DMA e mantendo `pppoe-wan` em `1492` bytes quando Baby Jumbo (`1508`) não é suportado pelo silício.
  - **Auto-Instalação de Clientes/Servidores IPv6 (`odhcp6c` + `odhcpd-ipv6only`) & Fallback IPv4 no `wget`**: Instalação automática sob demanda de `odhcp6c` e `odhcpd-ipv6only` com registro de handler `"dhcpv6"` no `netifd` e wrapper `/usr/bin/wget` (`-4`) quando a `br-lan` possui ULA IPv6 sem rota default IPv6 ativa.
  - **Dual-DoH Universal (`19.07` + `23.05+`) & DNS Turbo sem Falsos Positivos**: Suporte simultâneo a `update_dnsmasq_config='-'` (OpenWrt 19.07) e `dnsmasq_config_update='-'` (OpenWrt 23.05+) no `https-dns-proxy`, além de verificação de processo ativo em `detect_dns_blocker()`.
  - **Classificação em Duas Passagens de Rádios Wi-Fi (`radio0=5GHz` / `radio1=2.4GHz`) & IGMP Snooping Híbrido**: Priorização de `band`/`hwmode`/`htmode` antes do fallback por nome (`radio0`/`radio1`) no frontend e backend, e suporte tanto a `config device` (`DSA`) quanto a `network.lan.type='bridge'` (`19.07`) no Ark Doctor.

## 2.0.0

- **🚀 Nova Arquitetura V2: Cockpit Executivo Status-Only & Central de Recursos (19/10/2026)**:
  - **Separação Estrutural Cockpit vs. Central de Recursos**: O **Cockpit** (`panel === 'cockpit'`) agora é 100% focado em telemetria operacional e leitura rápida (WANs, LAN, Wi-Fi, Top Clientes, Saúde e Processos), sem cartões de configuração pesados nem controles de instalação na tela inicial.
  - **Central de Recursos Unificada (`features`)**: Catálogo executivo para gerenciamento de **Serviços Nativos** (com interruptor rápido Ativar/Desativar) e **Plugins Opcionais de Sistema** (Ciclo de Vida Completo: Instalar, Ativar, Desativar com confirmação cautelosa e Remover pacote).
  - **Modo Desenvolvedor (`ark_dev_mode`)**: Oculta da barra lateral e das abas de domínio os plugins opcionais ainda não instalados no roteador por padrão; quando ativado na Central de Recursos, exibe todos os módulos com barra de ciclo de vida inline (`.ex-inline-plugin-lifecycle-bar`).
  - **Navegação Responsiva Desktop, Tablet e Mobile**: Barra superior mobile com gaveta deslizante (`ex-v2-mobile-bar`), pílulas de status compactas no topo sem sobreposição e modais 100% contidos na viewport (360px a 1440px+).

- **🔒 DNS Privado Inteligente: Dual-DoH (`https-dns-proxy`) 1-Clique + HTTP/3 QUIC (`h3://`) & Escudo Portas 53/853 (19/10/2026)**:
  - **Ativação 1-Clique de Dual-DoH (`dns-turbo-doh`)**: Novo botão interativo no modal **DNS Turbo & Cache** (Ark Doctor) que instala automaticamente `https-dns-proxy` via `apk`/`opkg` e configura redundância dupla HTTPS em `127.0.0.1#5053` (Cloudflare) + `127.0.0.1#5054` (Google) integrada ao `dnsmasq`.
  - **Suporte Nativo a HTTP/3 QUIC (`h3://`) no AdGuard Home**: Ao provisionar o motor AdGuard Home, o ARK Router configura nativamente os upstreams `h3://1.1.1.1/dns-query`, `h3://8.8.8.8/dns-query` e `https://dns.quad9.net/dns-query` com `enable_http3: true` (UDP 443 zero head-of-line blocking).
  - **Escudo DNS Forçado Completo (Portas 53 + DoT 853)**: Interceptação transparente (`DNAT`) de DNS legado TCP/UDP 53 combinada ao bloqueio `REJECT` de DNS-over-TLS (`TCP/UDP 853` — RFC 7858), forçando Smart TVs, Chromecasts e celulares Android com *Private DNS* a utilizarem o resolvedor seguro e filtrado da LAN sem lentidão de timeout.

- **🌐 Auto-MTU Inteligente & Baby Jumbo Frames (RFC 4638 — PPPoE 1500 Puro) (19/10/2026)**:
  - **Sondagem ICMP Real sem Fragmentação**: Teste automático de descoberta de PMTU (`1472` bytes payload / `1500` bytes IP) e verificação de suporte a Baby Jumbo Frames (`1508` bytes na porta física Ethernet para PPPoE `1500` puro sem overhead de 8 bytes).
  - **Feedback Visual Persistente no Card e no Modal**: Exibição imediata do diagnóstico ativo (ex.: `1500 B • RFC 4638 Baby Jumbo elegível` ou `1500 B • Ótimo`) tanto na pílula do card **Auto-MTU & MSS Clamping** quanto dentro do modal interativo, com persistência automática em `/etc/config/ark`.

- **🍎 Inteligência Wi-Fi 6/6E/7: Apple MacBook (`awdl0` 160 MHz) & Fast Roaming 802.11k/v Puro (19/10/2026)**:
  - **Diagnóstico Cirúrgico para Linha MacBook (M1 a M5)**: Quando o rádio 5 GHz opera em **160 MHz** fora dos canais preferenciais da Apple (`44` ou `149`), o painel exibe um alerta contextual exclusivo explicando a limitação do driver `awdl0` (AirDrop/Sidecar/Handoff travando a largura em 80 MHz / ~660–720 Mbps) e como destravar `160 MHz` (`2400 Mbps` PHY / `1.4+ Gbps` reais). O aviso permanece oculto em `20/40/80/240/320 MHz`.
  - **802.11v (`bss_transition=1`) Sem `wnm_sleep_mode`**: O guardião `ark-wifi-roam-guard` mantém `bss_transition=1`, `ieee80211k=1` e `rnr=1` ativos, mas remove explicitamente `wnm_sleep_mode` para eliminar atrasos de entrega multicast/GTK e quedas silenciosas em smartphones em repouso.

- **⚡ Servidor SMB 3.1.1 em Kernel (`ksmbd`), Central Wake-on-LAN & IPv6 ULA/WAN Isolation (19/10/2026)**:
  - **Servidor de Arquivos USB (`ksmbd`)**: Substituição do Samba4 pesado em espaço de usuário pelo módulo de kernel `ksmbd` (`kmod-fs-ksmbd` + `ksmbd-server`), entregando transferências SMB 3.1.1 de alta velocidade com consumo mínimo de RAM e Flash.
  - **Central Wake-on-LAN (WoL)**: Despertar remoto via Magic Packet (`etherwake`) com lista de dispositivos favoritos, seleção de interface (`br-lan`) e disparo em 1 clique.
  - **Detecção Universal de Prefixo IPv6 ULA (`fdXX:`) & Isolamento Multi-WAN**: Reconhecimento preciso de qualquer prefixo RFC 4193 (`fd00:` a `fdff:`, incluindo `fd73:192:168::/64`) e isolamento estrito de anúncios RA (`ra='disabled'`) nas interfaces WAN para impedir vazamento de prefixo LAN para modems upstream.

- **🌍 Internacionalização Tripla Completa (PT-BR, EN, ES — 4.423 Chaves) (19/10/2026)**:
  - Cobertura 100% auditada (`audit_i18n.py --strict`) em Português (Brasil), Inglês e Espanhol neutro para todos os novos painéis, modais, avisos de hardware e diagnósticos da versão `2.0.0`.

## 1.5.17

- **📶 Inteligência Dinâmica Wi-Fi, 802.11v (WNM) e RNR (13/10/2026)**:
  - **Detecção Universal de WNM (`ark_hostapd_has_wnm`)**: Identifica em tempo de execução a presença de suporte WNM no daemon `wpad`/`hostapd`, ativando `bss_transition=1` e `wnm_sleep_mode=1` com segurança sem quebrar builds com `wpad-basic`.
  - **Reduced Neighbor Report (RNR) & 802.11k Ativos**: Anúncio proativo de vizinhança entre 2.4GHz, 5GHz e 6GHz, acelerando a descoberta de canais e transição transparente de clientes modernos.
  - **Calibração Avançada do Assistente de Banda (`usteer`)**: Ajuste automático de limiares para velocidade máxima (`band_steering_min_snr '-70'`, `kick_threshold '-78'`), forçando migração para canais 5GHz HE160 de 2.4 Gbps.
  - **Blindagem Qualcomm SON (`ark_has_qualcomm_son`)**: Detecção de módulos proprietários QSDK (`hyd`, `hyfi_bridging`), abortando daemons de steering conflitantes e prevenindo travamentos de kernel.

- **📱 Padrão Arquitetural Mobile-First: Tabelas, Abas e Ações no LuCI (13/10/2026)**:
  - **Contenção Estrita de Viewport**: `#view` e `#maincontent` limitados a `max-width: 100% !important; box-sizing: border-box !important;`, eliminando 100% dos estouros laterais de até 1.018px em smartphones (360px a 390px).
  - **Desbloqueio de Scroll em Abas Ativas (`network/routes`)**: Remoção de `overflow: visible !important` em `[data-tab-active="true"]` e aplicação de regra de alta especificidade com rolagem touch (`overflow-x: auto !important; -webkit-overflow-scrolling: touch !important;`).
  - **Encapsulamento Dinâmico de Tabelas Órfãs (`network/wireless`)**: Empacotamento de `#wifi_assoclist_table` em cartão dedicado `.ark-assoclist-card` com contador ao vivo (`#ark-assoclist-count`), contêiner `.ark-table-responsive` e indicador tátil de deslize lateral (`.ark-table-swipe-hint`).
  - **Barra de Ações Ergonômica Mobile (`.cbi-page-actions`)**: Botão principal "Salvar e Aplicar" ocupando 100% da largura superior (altura mínima 44px), e botões "Salvar" / "Descartar" balanceados em 50%/50% na linha inferior (altura mínima 42px).

- **⏱️ Preservador de Horário & Fake-RTC (`ark-clock-preserver`) (13/10/2026)**:
  - Inicialização segura de relógio via época salva em Flash/RAM (`/etc/ark-clock.epoch`), evitando expiração de certificados TLS e falhas no LuCI antes do sincronismo NTP.
  - Interceptação de tráfego NTP (UDP 123) e servidor local ativo para distribuição precisa de hora na rede LAN.

- **🛡️ Auto-Recuperação de Telemetria e Processos (`status/processes`) (13/10/2026)**:
  - Cooldown e trava de concorrência em `injectRealProcessMemory()`, eliminando loops infinitos do `MutationObserver` e exaustão de subprocessos do BusyBox.
  - Auto-recuperação resiliente para renderização da lista de processos em cenários de sobrecarga.

## 1.5.16

- **🌐 Isolamento Canônico de IPv6 & Fim do Sequestro de Socket na WAN (12/10/2026)**:
  - **Vinculação Estrita de Interfaces DHCPv6**: Pareamento canônico de interfaces IPv6 com seus respectivos dispositivos de WAN pai (`wan` ➔ `wan6` em `@wan`, `wan2` ➔ `wan2_6` em `@wan2`).
  - **Expurgo Automático de Interfaces Órfãs**: Ao converter uma porta WAN secundária para LAN, suas interfaces de IPv6 e registros de firewall são cirurgicamente removidos, prevenindo loops de recarga no `netifd` e erros de `Invalid argument`.
  - **Exclusividade Mútua na Delegação de Prefixo**: Em cenários Multi-WAN, a WAN primária delega o prefixo para a LAN (`delegate=1`), enquanto as WANs secundárias operam com `delegate=0`, eliminando colisões de roteamento e *blackholes* de tráfego.

- **🛡️ Blindagem de Modo Ponto de Acesso / Ponte (AP / Bridge Mode) (12/10/2026)**:
  - **Passagem L2 Transparente**: Reconhecimento automático do tráfego IPv6 fluindo via switch bridge de Camada 2 a partir do roteador mestre upstream.
  - **Bypass no Ark Doctor e Sanitizadores**: Sanitizadores e auditorias ignoram a exigência de `wan6` local quando o roteador opera como satélite/ponte/AP, reportando status verde sem alertas indevidos.

- **🔥 Pureza de Firewall fw4 no Multi-WAN (mwan3) (12/10/2026)**:
  - **Contador Preciso de WANs Ativas**: O ciclo de vida do `mwan3` agora ignora interfaces companheiras de IPv6 (`wan6`, `*_6`, proto `dhcpv6`), identificando corretamente cenários com apenas 1 WAN física.
  - **Standby Automático & Eliminação de Regras Legadas**: Em Single-WAN, o `mwan3` entra em standby imediato e o `fw4` é recarregado, eliminando 100% das regras legadas de `iptables` e operando com `nftables` puro.

## 1.5.15

- **🚀 Checador Inteligente de Nova Versão & Diagnóstico de Espaço em Disco (12/10/2026)**:
  - **Checagem em Segundo Plano com Cache Duplo**: Execução não intrusiva com cache de 12 horas no backend (`/tmp/ark-router-update-check.json`) e throttling no frontend (`localStorage`), evitando requisições desnecessárias.
  - **Banner Dinâmico com Opção de Ocultar**: Notificação visual sutil logo abaixo do Hero, com botão "Ocultar ✕" que persiste por versão no navegador.
  - **Modal Completa de Confirmação & Changelog**: Exibição da versão instalada vs nova versão (`v{current}` ➔ `v{latest}`), pacote de destino (`.apk`/`.ipk`) e lista detalhada de novidades.
  - **Ponto de Corte de Armazenamento no Limite Físico (650 KB)**: Diagnóstico visual de espaço na partição Flash (`/overlay`) e RAM (`/tmp`). Se o espaço livre for inferior a 650 KB, o sistema alerta e bloqueia a gravação para evitar corrupção do JFFS2/UBIFS, oferecendo botão para purgar a flash. Entre 650 KB e 1200 KB, emite aviso de margem estreita e prossegue substituindo os arquivos.
  - **Garantias de Blindagem**: Backup automático de configurações antes do update, preservando 100% das senhas, regras de firewall e redes Wi-Fi sem queda de conexão.

- **⚖️ Blindagem Multicore de Interrupções (IRQ Balance) (12/10/2026)**:
  - Detecção nativa em nível de silício para MediaTek Filogic (WED/PPE) e Qualcomm IPQ/NSS. O toggle manual é protegido e substituído por selo verde Nativo por Hardware com anéis de DMA dedicados.

- **🌐 Internacionalização Tripla (i18n) (12/10/2026)**:
  - 100% de cobertura e paridade estrita nos 3 idiomas suportados: Português do Brasil (PT-BR), Inglês (EN) e Espanhol (ES).

## 1.5.14

- **🎛️ Toggles Inteligentes no Card Principal "Desempenho & Blindagem de Memória" (11/10/2026)**:
  - Os controles de Compressão de Memória RAM (ZRAM) e Abertura Automática de Portas (UPnP / IGD) agora estão integrados como switches interativos de primeiro nível diretamente no card principal do dashboard.
  - Indicadores dinâmicos de status em tempo real, badges informativos coloridos e persistência segura em tempo de execução.

- **🗜️ Compressão de Memória RAM Inteligente (ZRAM / LZ4) (11/10/2026)**:
  - Cria disco virtual de swap comprimido na RAM com algoritmo LZ4 ultrarrápido, duplicando a capacidade efetiva sem desgaste na memória Flash.
  - Trava de Segurança de 5 Segundos: Em roteadores com 512 MB ou mais de RAM física, o switch exige confirmação temporizada de 5s para evitar gasto desnecessário de ciclos de CPU em equipamentos de ponta.
  - Modo Protegido para CPUs Mononúcleo (MIPS): Detecta processadores modestos e limita o disco a 32 MB com swappiness=15, evitando gargalo de processamento.
  - Ativação Imediata: Em roteadores multicore com até 256 MB (ex: Cudy WR3000), opera nativamente com alocação otimizada (116 MB LZ4).

- **🎮 Blindagem de Portas WAN (UPnP / IGD) (11/10/2026)**:
  - Modo Seguro (Padrão): Mantém portas WAN protegidas contra abertura arbitrária e não autorizada por aplicativos na rede local.
  - Modo Dinâmico: Permite abertura sob demanda para consoles (Xbox/PlayStation) com alertas visuais explícitos de segurança e atualização imediata do contador de otimizações.

- **🩺 Ark Doctor (Auditoria & Autocura) (11/10/2026)**:
  - Adicionado teste de integridade da ZRAM (Check 1b: Coerência de ZRAM) com verificação de montagem LZ4 em /dev/zram0 e autocura de vm.swappiness.
  - Diagnóstico em tempo de execução 100% aprovado (0 erros, 0 avisos).

## 1.5.11

- **🧠 Steering de IRQs Multicore de Rede e Correção de Sysctl Linux 6.x (08/10/2026)**:
  - **Desafogamento Crítico da CPU0**: O controlador ARM GICv3 direcionava 100% das interrupções de hardware Wi-Fi (`mt7915e`, >167M eventos) e Ethernet (`15100000.ethernet`, >136M eventos) para a CPU0. Criada função `ark_tune_irq_affinity` no `/etc/init.d/ark-hardware-tune`:
    - Wi-Fi fixado na CPU 2 (Core mask 0x4).
    - Ethernet WAN/LAN fixada na CPU 1 (Core mask 0x2).
    - CPU 0 aliviada para tarefas de SO, userspace, uhttpd e DNS.
    - CPU 3 dedicada para SQM / CAKE e softirqs.
  - **Correção de Sysctl no Linux 6.x (`Invalid argument`)**: `net.core.netdev_budget_usecs` ajustado universalmente de 2000 para 20000 (20 ms), eliminando o aborto de `sysctl -p` no kernel 6.x e garantindo a aplicação de todas as diretivas de rede.

- **📊 Telemetria de Memória Real de Processos (RSS) & Habilitação de htop (08/10/2026)**:
  - **Consumo Real de RAM (RSS)**: Integrada telemetria precisa de memória física real residente (RSS) via `/usr/sbin/equipe-dashboard-control system-processes-telemetry` na modal de Especificações Técnicas de Hardware.
  - **Eliminação de Falsos Alertas**: Distinção clara entre memória virtual (`VSZ`) e memória residente (`RSS`), identificando corretamente binários Go/Rust (como `speedtest-go`) sem alarmismo falso de consumo de RAM.

- **🎨 Seletor Dinâmico de Temas LuCI e Redesenho da Central de Recursos (08/10/2026)**:
  - **Seletor Universal de Temas**: Suporte à alternância nativa entre o Tema ARK e o Tema Bootstrap/Material diretamente no painel de Aparência.
  - **Layout Otimizado**: Reorganização dos blocos visuais da Central de Recursos para melhor usabilidade móvel e desktop.

- **📶 Suporte e Guardrails para Wi-Fi 6E / Wi-Fi 7 (6 GHz até 320 MHz) (08/10/2026)**:
  - **Canalização 6 GHz**: Separação estrita de canalização IEEE 802.11be, permitindo largura de 320 MHz exclusivamente na banda de 6 GHz e limitando 5 GHz ao teto físico de 160 MHz.
  - **Fallback Seguro**: Comutação automática para canais seguros (ex.: Canal 36) ao selecionar 160 MHz em 5 GHz para máxima estabilidade operacional.

- **🎯 Trava de Exclusão Mútua Estrita entre Fastpath (Flow Offload) e SQM/CAKE (08/10/2026)**:
  - **Prevenção de Conflito de Kernel**: Desativação recíproca automática com feedback visual no painel para impedir que o offload de hardware/software desvie pacotes da fila de controle do SQM/CAKE.

- **🌐 Portão de Pré-Release de Internacionalização (Pre-Release Gate) 100% i18n (08/10/2026)**:
  - **Cobertura Completa nos 3 Idiomas**: 100% de paridade simétrica entre Português (Brasil), Inglês e Espanhol neutro em todos os componentes, modais e kickers do painel.

## 1.5.10

- **⚡ Auto-Enforcement Condicional de MTU 1500 em PPPoE com Baby Jumbo (RFC 4638) (08/10/2026)**:
  - **Hook Nativo de Hotplug (`05-ark-pppoe-babyjumbo`)**: Adicionado hook dinâmico em `/etc/hotplug.d/iface/` disparado pelo `netifd` a cada subida de link (`ifup`).
  - **Execução Estritamente Condicional**: O ajuste é acionado única e exclusivamente quando a chave **Baby Jumbo / MTU 1508** estiver ativada na respectiva interface no UCI (`device_mtu='1508'`). Se desativada, encerra imediatamente sem alterar o MTU negociado pela operadora.
  - **Superação de Restrições LCP em BNGs**: Corrige o problema em que concentradores de operadoras (ex.: Juniper/Huawei) forçam 1492 no aperto de mão LCP mesmo com a porta física suportando 1508 bytes, elevando o túnel para 1500 bytes de forma transparente e registrando log no sistema.
  - **Multi-WAN & Nomes Arbitrários**: Identifica qualquer interface PPPoE dinamicamente, suportando Dual-WAN/Triple-WAN e nomes customizados de interface.
  - **Auditoria no Doctor ARK**: Validação de integridade e permissões executáveis do hook integrada ao `doctor.sh`.
  - **Empacotamento Nativo**: Permissões e inclusão integradas aos scripts de build local `build-ipk-wsl.sh` e `build-apk-manual-wsl.sh`.

- **🔐 Simplificação da Tela de Senhas do Administrador (06/10/2026)**:
  - **Remoção do Card Superior Informativo**: Removido o banner de guia redundante da tela de administração de senhas (`admin/system/admin`), deixando a interface mais limpa e focada.
  - **Requisito Mínimo de 4 Caracteres**: Substituídas as regras complexas (maiúsculas, minúsculas, números e símbolos especiais) por uma validação clara e objetiva com requisito mínimo de 4 caracteres (`Mínimo 4 Caracteres`), aceitando senhas simples com validação imediata.
  - **Ocultação de Texto Legado e i18n Completo**: Ocultada a mensagem legada não traduzida do LuCI (*"Password strength: More Characters"*) e traduzido o rótulo de confirmação para *"Confirmar Senha"*.
  - **Auditoria de i18n e Validação Visual**: Cobertura i18n mantida em 100% (PT-BR, EN, ES) e interface validada no ambiente virtual VirtualBox com screenshots headless.

## 1.5.9

- **🛡️ Blindagem Anti-MAC Collision, Desbloqueio Netdev & Restauração Completa de IPv6 (04/10/2026)**:
  - **Eliminação de Conflito de MAC na Bridge LAN**:
    - Corrigido conflito em que portas LAN (como `eth1` interconectada a APs secundários) mantinham endereços MAC clonados de WANs migradas, confundindo a tabela de roteamento e comutação do hardware switch / PPE (MediaTek Filogic 830) e descartando quadros multicast e Router Advertisements (RA).
    - `add_lan_port()` em `network.sh` agora remove automaticamente qualquer `option macaddr` residual ao adicionar qualquer interface à bridge `br-lan`.
  - **Fim do Bloqueio Netdev Destrutivo no Firewall IPv6 Seletivo**:
    - Eliminada a geração incorreta de tabelas `table netdev ark_ipv6_${bname} { ether type ip6 drop }` que derrubavam o tráfego IPv6 de portas físicas inteiras quando um único dispositivo atrás de um AP ou switch tinha o IPv6 desativado no painel.
    - O filtro seletivo de dispositivos passa a operar com 100% de pureza e precisão na tabela `inet` (`@blocked_macs`), preservando o tráfego IPv6 de todos os demais aparelhos na mesma porta.
  - **Blindagem em 3 Camadas no Doctor ARK e Interface Gráfica**:
    - **Doctor ARK (`doctor.sh`)**: Adicionada checagem `11b.4 Anti-MAC Collision` que detecta portas LAN com MAC duplicado da WAN e tabelas netdev parasitas, aplicando auto-correção imediata e restauração do MAC de fábrica do `board.json`.
    - **Interface Web (`network.js` & `overview.js`)**: Validação ativa na modal de WAN que bloqueia a clonagem de um MAC já em uso por outra conexão WAN ativa.
    - **Auditoria de i18n**: 100% de cobertura nos 3 idiomas (PT-BR, EN, ES) validada via `scripts/audit_i18n.py`.

- **📶 IGMP Snooping Nativo Integrado no Dashboard ARK Router (04/10/2026)**:
  - Adicionado toggle nativo de **Proteção Multicast & Wi-Fi (IGMP Snooping)** diretamente no card de Rede Principal (LAN / DHCP) do Overview e na modal de configurações de rede.
  - Mitigação transparente de saturação de Wi-Fi por tráfego multicast (IPTV / AirPlay / mDNS).
  - Testado e validado em tempo real em hardware real com persistência completa pós-reboot e verificação visual por screenshot headless.

- **💡 HAL de LEDs e Daemons de Iluminação Dinâmica (`ark-rainbowd` / `ark-port-ledd`)**:
  - Implementação de daemons para controle de LEDs de portas físicas e iluminação RGB para plataformas Acer Predator W6x e T7.

- **🚀 Instalador Shell Universal (`scripts/install.sh`) com Detecção de Arquitetura**:
  - Detecção inteligente de CPU (`can_run_aarch64`) selecionando automaticamente perfil Lite em roteadores ARM 32-bit (como Acer Predator T7 `armv7l`), prevenindo erros de execução com binários 64-bit.
  - Suporte resiliente a download com fallback em cascata entre `curl`, `wget` e `uclient-fetch`, além de auto-correção de relógio RTC/NTP para evitar falhas de certificado TLS.

## 1.5.8

- **📱 Correção de Rolagem em Dispositivos Móveis e Preservação de Posição de Tela (02/10/2026)**:
  - **Fim da Trava de Rolagem para Cima no Ark - Setup (Issue 1)**:
    - Eliminado o conflito de múltiplos contêineres de scroll aninhados com `overscroll-behavior: contain` e `overflow-x: hidden` (que computava `overflow-y: auto` no elemento filho `.modal`, bloqueando o encadeamento de rolagem para o overlay pai).
    - Desacoplamento estrito: `#modal_overlay` opera como contêiner exclusivo de rolagem com aceleração por hardware (`-webkit-overflow-scrolling: touch; touch-action: pan-y;`), enquanto `.modal`, `.ex-ez-setup` e `.ex-ez-section` utilizam `overflow: visible` e `overscroll-behavior: auto`. O modal agora rola livremente tanto para baixo quanto para cima em smartphones sem nenhum travamento.
  - **Preservação e Restauração Inteligente de Posição ao Fechar Modais (Issue 2)**:
    - Removida a declaração `height: 100vh !important;` de `body.modal-overlay-active`, que causava o colapso instantâneo da altura do documento e resetava forçadamente o scroll para `0px` ao abrir qualquer pop-up.
    - Implementado gerenciador global de rolagem (`ArkTheme.initModalScrollPreservation` em `ark-theme.js` e `closeModal` em `formatters.js`): rastreia a posição ativa (`window.scrollY`, `.main-right` e `.main`) e restaura com precisão cirúrgica a viewport quando o modal é fechado (via botão Fechar, "×", clique no backdrop ou tecla Escape).
  - **Validação Automatizada por Screenshot (Pixel 7 Headless 412x915)**:
    - Testado em navegador com emulação touch: rolagem descendente até 1200px e retorno completo ao topo (0px) no Ark - Setup com 100% de sucesso.
    - Preservação da posição de visualização da página com desvio de 0px após fechar pop-ups e zero erros no console (`mobile_scroll_restored_after_modal.png`).

- **🎯 Correção de Dropdowns LuCI Achatados/Ilegíveis em Modais (`cbi-dropdown`) (02/10/2026)**:
  - **Causa Raiz & Resolução Geométrica (`cascade.css`)**:
    - O motor de posicionamento inline do LuCI aplicava `bottom: 34px` quando abria para cima, colidindo com `top: calc(100% + 4px) !important;` que achatava a caixa suspensa para meros 10px de altura.
    - Isolamento de direção: `.cbi-dropdown[open] > ul[style*="bottom"]` agora força `top: auto !important; bottom: calc(100% + 4px) !important;`, enquanto a abertura normal descendente recebe `bottom: auto !important; top: calc(100% + 4px) !important;`.
    - Adicionado `max-height: 280px !important; overflow-y: auto !important; -webkit-overflow-scrolling: touch !important;` e liberação de overflow nos contêineres `.modal .cbi-section` para evitar corte visual. Altura computada restabelecida para **290px** com rolagem perfeita.

- **🚫 Fim da Piscadela do Botão Fechar ("×") Durante Aplicação de Mudanças (02/10/2026)**:
  - No `ark-theme.js`, a rotina de injeção `enhanceModals()` agora detecta ativamente estados de progresso/carregamento (`isApplyingModal` checando spinners `.spinning`, `.cbi-progressbar`, `[data-indicator="apply"]` e títulos de salvamento/reboot).
  - Modais aplicando alterações nunca recebem o botão "×" e qualquer botão remanescente é removido imediatamente, eliminando o piscar durante telas de progresso.

- **🛡️ AdGuard Home: Eliminação de Queda de Internet, URL `/24:3000` & Telemetria em Tempo Real (02/10/2026)**:
  - **Higienização de Máscara CIDR**: Removido o sufixo `/24` do IP da LAN (`${lan_ip%%/*}`) tanto no backend (`adblock.sh`) quanto na URL do painel (`adblock.js`), impedindo URLs inválidas como `http://192.168.1.1/24:3000`.
  - **Blindagem Contra Bloqueio de DNS no Setup Inicial**: Pré-configuração de `adguardhome.yaml` com chave `users: []` e servidores upstream diretos (`1.1.1.1`, `8.8.8.8`). Evita que o AdGuard Home fique travado no assistente de instalação sem responder na porta 5335 enquanto o `dnsmasq` está com `noresolv='1'`.
  - **Telemetria e Estatísticas no Dashboard**: O backend agora consulta `/control/stats` e expõe métricas em tempo real (Status DNS, Total de Consultas, Consultas Bloqueadas com porcentagem e Latência Média) no card do AdGuard Home.

- **🚀 SQM CAKE Turbinado: Calculadora Dupla (Down/Up), Integração Fast.com & Parâmetros Avançados (02/10/2026)**:
  - **Preenchimento Automático do Fast.com**: Ao concluir o teste de velocidade no dashboard, os resultados de Download e Upload são salvos e preenchidos automaticamente na configuração do SQM com cálculo de -7% para prevenção de Bufferbloat.
  - **Calculadora Dupla de Banda**: Adicionada calculadora interativa tanto para Download quanto para Upload com ajuste automático de overhead.
  - **Acordeão de Parâmetros Avançados CAKE**:
    - Seletor de Link Layer Framing Overhead: Nenhum (0), Cable DOCSIS (18), GPON IPoE (26), PPPoE VLAN (34), GPON PPPoE (44 - Recomendado para fibra) e ATM (44).
    - Opções avançadas de qdisc: `nat`, `dual-srchost`/`dual-dsthost` (equidade por dispositivo), `ack-filter`, `wash` e `diffserv4`.
    - Persistência completa no backend `sqm-save-v2` (`root/usr/lib/ark/modules/sqm.sh`) em `/etc/config/sqm`.

- **🌐 Tradução Abrangente de Telas Nativas do LuCI (`translateRemainingUI`) (02/10/2026)**:
  - Expansão do motor de tradução dinâmica no `ark-theme.js` para telas nativas (como `/admin/network/network`), traduzindo termos em inglês que escapavam do catálogo ("Create interface" -> "Criar Interface", "Protocol of the new interface" -> "Protocolo da nova interface", "DHCP client" -> "Cliente DHCP (Automático)", "Device" -> "Dispositivo de Rede", etc.).
  - Adição de 10 novas chaves aos catálogos `en.js` e `es.js` com 100% de conformidade no script de auditoria `scripts/audit_i18n.py`.

- **🎨 Auditoria e Blindagem Estrutural do LuCI Padrão (Modo Básico vs Avançado) (02/10/2026)**:
  - **Eliminação Definitiva do Scroll Horizontal no LuCI Padrão**:
    - Substituição de `calc(100vw - 230px)` por `calc(100% - 230px) !important;` no `#maincontent` e `.main` (`cascade.css` e `mobile.css`). `100vw` computava a calha da barra de rolagem vertical (15-17px) gerando overflow horizontal forçado. Adicionado `overflow-x: hidden !important;` ao `html, body`.
  - **Descompressão do Centro de Comando Wi-Fi (`admin/network/wireless`)**:
    - Inclusão de `flex-wrap: wrap;` e `min-width: 0; word-break: break-word;` no `.ark-radio-header`, `.ark-radio-title-wrap` e ações de rádio. Títulos longos não são mais espremidos verticalmente e mantêm espaçamento ergonômico.
  - **Arquitetura Dinâmica Multi-Rádio no LuCI**:
    - Substituição do template estático por `getOrCreateRadioCard()` no `ark-theme.js`, compatibilizando roteadores com 1, 2, 3 ou 4 rádios simultâneos (2.4 GHz, 5 GHz e 6 GHz Wi-Fi 6E/7 com destaque ciano `.radio-6g`).
  - **Blindagem de Web Components (`<cbi-dropdown>`)**:
    - Protegida a integridade do DOM interno de seletores avançados do LuCI, garantindo que o motor de tradução não interfira em elementos customizados ou eventos de clique.
  - **Seletor Interativo de Modo de Interface (⚡ Básico / 🛠️ Avançado)**:
    - Injetadas pílulas de alternância instantânea no rodapé da barra lateral (`.ark-mode-switch-wrap`), permitindo ao usuário escolher entre o visual limpo moderno ou as tabelas técnicas completas do LuCI, persistido via `localStorage`.
  - **Auditoria Automatizada Completa em 11 Páginas Nativas**:
    - 100% aprovado com 0 erros de JavaScript e 0 barras de rolagem horizontais em Visão Geral, Interfaces, Sem Fio, Firewall, Diagnósticos, Sistema, Administração, Backup/Flash, Reinicialização, Tempo Real e Processos.


## 1.5.7

- **⚡ Modularização de Idiomas Sob Demanda (Code-Splitting de i18n com Handshake de Versão) (02/10/2026)**:
  - **Eliminação de Dicionários Inativos em Português**:
    - Divisão cirúrgica do dicionário monolítico `src/core/i18n.js` (3.410 linhas / ~320 KB) em `loader.js` (44 linhas), `en.js` (1.602 chaves) e `es.js` (1.602 chaves).
    - O idioma nativo (Português do Brasil) agora embarca 0 bytes extras e nenhuma chave inativa. Dicionários de Inglês e Espanhol são carregados dinamicamente sob demanda (`i18n.en.js` e `i18n.es.js`) somente se o usuário selecionar esses idiomas.
  - **Redução Massiva no Tamanho do Bundle Principal**:
    - O bundle de produção `overview.js` encolheu de **1.022 KB para 701 KB (-31.4% / -320 KB)** e de **20.718 para 14.018 linhas de JavaScript**.
  - **Handshake Automático de Versão (`ARK_BUILD_VERSION`)**:
    - Injeção da versão ativa do firmware no bundle de frontend e comparação com a versão do servidor no carregamento.
    - Se a versão do navegador divergir da versão do roteador (ex: após atualização de firmware com cache preso no navegador), o painel invalida o cache automaticamente e recarrega a página de forma transparente, eliminando a necessidade de `Ctrl + F5`.
  - **Auditorias & Validação em Roteador Real**:
    - 100% de cobertura nos 3 idiomas (1.602 chaves auditadas via `scripts/audit_i18n.py`).
    - Validado no D-Link DGL-5500 (`192.168.73.3`): tempo de carregamento com cache em disco despencou para **3.63 segundos** com zero erros no console.

- **🚀 Auto-Cura de Processos Zumbis (`rpcd`), Cache em RAM e Polling Adaptativo (02/10/2026)**:
  - **Watchdog Anti-Zumbi (Auto-Cura de Daemon)**:
    - Integrado ao daemon `equipe-traffic-history` (`/usr/sbin/equipe-traffic-history`): monitora periodicamente o acúmulo de processos `rpcd` zumbis causados por travamentos de bibliotecas de terceiros (`iwinfo.so`). Ao detectar >= 3 processos travados por mais de 30 segundos, executa auto-recuperação limpa dos serviços web/RPC sem derrubar a conexão de internet.
  - **Caches Semiestáticos em RAM (`/tmp/`)**:
    - `system-hardware-info`: Cache JSON em memória de 30 segundos (`/tmp/ark-hw-cache.json`) com leitura de CPU em tempo real direto via `/proc/stat` em 0.1ms, dispensando chamadas contínuas de `swconfig` e leituras térmicas repetidas.
    - `device-fingerprints`: Cache JSON em memória de 20 segundos (`/tmp/ark-fp-cache.json`) para impressões digitais de dispositivos.
  - **Polling Adaptativo e Escalonado**:
    - Detecção automática de processadores econômicos (`isEconomicHardware`: CPUs MIPS, single-core ou clock < 1.0 GHz).
    - Intervalo de atualização ajustado suavemente para 5 segundos (`modo econômico`), com ignoramento de consultas de Multi-WAN quando em modo Ponto de Acesso / Secundário.
    - Load average no hardware econômico caiu de **6.43 para < 0.20**, com uso de CPU em repouso variando entre **0% e 9%**.

- **🔥 Pré-aquecimento no Boot (Pre-caching) e Invalidação Dirigida a Eventos (02/10/2026)**:
  - **Pré-aquecimento no Boot (`/etc/init.d/ark-hardware-tune`)**:
    - Disparo de rotina em segundo plano aos 12 segundos pós-boot com prioridade mínima (`nice -n 19`), gerando antecipadamente na RAM todos os arquivos de telemetria e inventário antes do primeiro acesso do usuário.
  - **Invalidação Dirigida a Eventos (Sem Polling Desperdiçado)**:
    - Conexão e desconexão de cabos de rede e subida/descida de interfaces (`/etc/hotplug.d/net/95-ark-cache-invalidate` e `/iface/95-ark-cache-invalidate`) limpam imediatamente os caches de hardware e portas.
    - Eventos de clientes Wi-Fi e DHCP (`add`, `old`, `del` em `dhcp_fingerprint.sh`) invalidam os caches de estações instantaneamente na ocorrência do evento.

- **⚡ Provedor Ultraleve de Status Multi-WAN (`mwan_status_fast`) (02/10/2026)**:
  - Criação de leitor direto de status em memória RAM a partir de `/var/run/mwan3track/`, eliminando dezenas de forks de subprocessos pesados (`iptables -S`, `ip6tables` e `ipset list`).
  - Tempo de resposta da telemetria de Multi-WAN reduzido de 3,5s para **< 15 milissegundos**.

- **🔌 Toggle DHCP Server na LAN e Cascata IPv6 NDP Relay (02/10/2026)**:
  - **Toggle DHCP Server na LAN**: Switch interativo no modal "Editar IP & DHCP", permitindo desativar o DHCP IPv4 com alertas explicativos. No Modo AP, o switch é travado em desativado com aviso educativo.
  - **Modal de Confirmação com Trava de 3 Segundos**: Contagem regressiva obrigatória ao reverter do Modo AP para o Modo Roteador Principal, exigindo escolha consciente do estado do DHCP.
  - **Card Educativo de Repasse IPv6 (NDP Relay)**: Detalhamento explícito para operadoras que entregam apenas prefixo /64 em conexões em cascata.

- **🛡️ Trava de Segurança SQM (3s) em Hardware Econômico e Recomendações de Silício Wi-Fi por Arquitetura (02/10/2026)**:
  - **Trava de Confirmação Consciente no SQM / CAKE (`src/modules/network.js`)**:
    - Em hardwares com CPU single-core ou MIPS (`isEconomicHardware`, ex: D-Link DGL-5500 QCA9558), o interruptor de ativação do SQM é bloqueado por um modal com contagem regressiva obrigatória de 3 segundos (`Aguarde 3 s... 2 s... 1 s...`).
    - Alerta detalhado informando o teto de processamento por software do CAKE nesta CPU (~80–100 Mbps) e o risco de gargalo de 100% em conexões mais rápidas, orientando o usuário a definir Download em 0 (ilimitado) em "Editar limites" para moldar apenas o Upload sem sobrecarregar o processador.
    - Em hardwares modernos com acelerador em silício (`hw_flowoffload_capable`, como MediaTek Filogic PPE), o modal informa transparentemente que o acelerador operará em modo híbrido/software com total capacidade na CPU multicore.
  - **Badges Contextuais no Card do Painel Principal (`src/modules/render.js`)**:
    - O card CAKE / SQM passa a exibir aviso informativo imediato sobre a capacidade de processamento do hardware detectado (Single-Core vs Multicore com PPE).
    - Modal de limites (`editSqmLimits`) enriquecido com o alerta `modernPpeNotice` e atalho rápido de otimização de Upload.
  - **Otimizações e Dicas de Silício Wi-Fi no Modal de Configuração (`src/modules/wifi.js`)**:
    - **Card de Silício (`hwWifiBanner`)**:
      - Em MIPS Legado / Atheros (chips `ath9k` e `ath10k`): explicita a aceleração criptográfica AES em silício do hardware, orientando o uso de WPA2-PSK puro e largura de 20 MHz no 2,4 GHz para evitar tempestades de retransmissões que afetam CPUs de 1 núcleo.
      - Em ARM Moderno (Filogic / Broadcom): explicita o suporte nativo a WPA3-SAE com PMF, aceleração WED / DMA direto e canais largos (80/160 MHz) para baixa latência.
    - **Feedback em Tempo Real no Seletor de Criptografia (`encAlert`)**:
      - WPA2-PSK (`psk2`): destaca a aceleração direta por hardware nos chips Atheros/MIPS e a compatibilidade universal com IoT.
      - WPA2/WPA3 Misto (`sae-mixed`): alerta sobre o maior consumo de CPU em MIPS single-core durante o handshake WPA3 vs padrão recomendado para hardwares modernos.
      - WPA3-SAE Puro (`sae`): alerta sobre a exigência mandatória de PMF e bloqueio de aparelhos legados.
      - Sem Senha (`none`): alerta vermelho imediato de rede aberta.
    - **Canal 2,4 GHz (`showManualChannelsModal`)**: Inclui dica contextual recomendando largura de 20 MHz (HT20) em processadores de 1 núcleo para mitigar erros de CRC.
  - **Auditorias & Integridade**:
    - 100% de cobertura nos 3 idiomas (PT-BR, EN, ES) com 1.601 chaves auditadas em `scripts/audit_i18n.py`.
    - 100% de conformidade POSIX e isolamento fw3/fw4 em `scripts/audit_shell_scripts.py`.
    - Suíte de testes locais de hardware e satélite 100% aprovada.

- **📶 Controle Seletivo de Frequências Wi-Fi (Toggles 2.4 GHz, 5 GHz e 6 GHz / Wi-Fi 7) e Resiliência de RF (02/10/2026)**:
  - **Toggles Independentes por Frequência no Modal Wi-Fi**:
    - Adicionados seletores independentes no modal de edição de rede (`editWifiNetwork`) permitindo ativar ou desativar frequências específicas individualmente (ex: operar apenas em 2.4 GHz e manter 5 GHz desligado, ou vice-versa).
    - Suporte nativo a roteadores Dual-Band (2.4 GHz e 5 GHz) e Tri-Band / Wi-Fi 7 (6 GHz) com cores distintas (Âmbar 2.4G, Azul 5G e Esmeralda 6G).
    - Status em tempo real ("Ativa" / "Desativada"), dicas dinâmicas de SSID por frequência e adaptação visual com esmaecimento de campos de nome de rede quando em modo separado (Split).
  - **Trava de Segurança Anti-Lockout Reativa**:
    - Proteção no frontend e backend (`wifi.sh`): impede que o usuário desative todas as bandas de frequência simultaneamente, prevenindo perda total de conectividade sem fio. Exibe alerta em tempo real e bloqueia o botão de salvar.
  - **Backend Cirúrgico no UCI Wireless (`root/usr/lib/ark/modules/wifi.sh`)**:
    - Novos parâmetros `enable_2g`, `enable_5g` e `enable_6g` no comando `wifi-settings`.
    - Controle aplicado diretamente nas seções de interface `default_radioX` via `disabled='0'|'1'`, garantindo que a transmissão de radiofrequência e emissão de beacons cessem de imediato pelo `hostapd` com repouso dos amplificadores de potência (PA/LNA).
    - Preserva o estado de canais DFS (sem a penalidade de 60 segundos de silêncio obrigatório do Radar CAC ao religar a rede) e mantém intactas quaisquer redes secundárias ou de convidados associadas ao mesmo chip.
    - Reativação automática do dispositivo de rádio (`wireless.$radio.disabled=0`) ao habilitar qualquer banda.
  - **Internacionalização e Estilo**:
    - 28 novas strings integradas e auditadas em Português (Brasil), Inglês e Espanhol neutro (`audit_i18n.py`).
    - Estilização de chips inativos (`.is-disabled`) no painel de visão geral (`render.js` e `overview.css`).
  - **Validação Visual Rigorosa e Teste Físico**:
    - 5 cenários validados visualmente via automação Chrome Headless (`scripts/verify_wifi_modal_visual.py`).

## 1.5.6

- **🌐 Compatibilidade Internacional, Blindagem Anti-Blackout Multi-WAN e Resiliência SQM/AdGuard (02/10/2026)**:
  - **i18n & Normalização Global de Tradução**:
    - Normalização com `.trim()` e preservação estrita de espaçamento em nós de texto do DOM no `translateText()`, garantindo tradução integral para Inglês e Espanhol em todos os cards, seções e modais.
    - Detecção dinâmica de idioma via `ark_language()` no `common.sh`, herdando automaticamente `luci.main.lang` em novas instalações internacionais e respeitando escolhas explícitas do usuário.
  - **Blindagem Anti-Blackout de Internet no Multi-WAN (mwan3)**:
    - Desativação automática do serviço `mwan3` quando o roteador opera em Single-WAN (1 única WAN ativa), eliminando sequestro de rotas padrão por falsos positivos.
    - Transição do alvo de ping padrão de `registro_br` (200.160.2.3 no Brasil) para Anycast global Cloudflare (`1.1.1.1 1.0.0.1 8.8.8.8`).
    - Configuração de `initial_state=online`, relaxamento do timeout de ping de 2s para 4s e intervalo de 10s para acomodar latências internacionais sem quedas de rota.
  - **Domínio Regulatório Wi-Fi Abrangente**:
    - Expansão do seletor regulatório para lista global completa ISO 3166-1 (incluindo Paquistão `PK`, Índia `IN`, Arábia Saudita `SA`, Turquia `TR`, etc.) no Assistente Inicial e no modal Wi-Fi.
    - Detecção dinâmica do dispositivo de rádio (`radio0`/`wlan0`) sem amarras a drivers proprietários MediaTek.
  - **Calibração Universal de SQM com Fallback HTTP Multi-Stream**:
    - Suporte a medição de velocidade em sistemas `opkg` ou sem binário `speedtest-go`, utilizando o motor nativo paralelo Fast.com/Cloudflare (`speedtest_download_fallback_mbps` e `speedtest_upload_fallback_mbps`).
    - O SQM automático não falha mais por dependência de pacotes externos, calculando taxas de shaper em qualquer arquitetura.
  - **Circuit Breaker Estrito para AdGuard Home**:
    - Validação de execução prévia antes de qualquer redirecionamento de DNS no `dnsmasq`: se o binário não puder ser instalado ou o AdGuard Home não estiver escutando na porta `5335`, a ativação é abortada e o DNS padrão é mantido intacto.
    - Geração automática de arquivo YAML inicial configurado para a porta `5335` e porta web `3000`, evitando colisões com a porta 53 do dnsmasq e impedindo blackouts na rede local.

## 1.5.5

- **🛡️ Blindagem Quádrupla IPv6 SLAAC Apple, Isolamento de Sub-redes WAN/LAN e Auto-Cura de Boot (30/09/2026)**:
  - **Compatibilidade Apple iOS / macOS (RFC 4862 & RFC 8106)**:
    - **Expurgo Automático de `managed-config` (M-bit)**: O iOS/macOS não suporta DHCPv6 com estado para atribuição de endereços em redes locais. Forçamento de `other-config` (O-bit) com `ra_slaac=1` e `ra_default=1`, garantindo entrega de endereços globais via SLAAC puro e DNS stateless (RDNSS).
    - **Intervalos de RA Acelerados para APs e Mobile**: Ajuste de `ra_mininterval='20'` e `ra_maxinterval='60'` no `odhcpd`, assegurando recuperação imediata de prefixos globais por celulares e APs satélites (ex: Acer Predator T7).
  - **Isolamento Estrito de Sub-redes WAN na Bridge LAN**:
    - **Detecção e Expurgo de Prefixos de WAN PPPoE na LAN**: Purga automática de qualquer endereço estático pertencente à WAN (`feca:e2a2` etc.) indevidamente adicionado a `network.lan.ip6addr`, eliminando blackholes de tráfego. Suporte simultâneo a opções escalares (`option`) e listas (`list`) no UCI.
  - **Proteção e Preservação de Modos Operacionais**:
    - **Respeito a IPv4 Puro (`ipv4_only`)**: Rotinas de boot e auditoria agora respeitam quando o usuário desativa o IPv6, não ativando flags de RA e não interferindo no `odhcpd`.
    - **Modo IPv6 Full e Seletivo**: Total compatibilidade e coerência garantida em `ipv6_only`, `dual_stack`, `selective` e `relay`.
  - **Auditoria e Auto-Cura Viva (`ark-doctor`)**:
    - Novas checagens `11b.2` (*Compatibilidade SLAAC Apple*) e `11b.3` (*Isolamento de Sub-rede WAN/LAN*) com auto-reparo instantâneo via `ark-doctor --fix`.
  - **Persistência de Boot no Kernel (`ark-safe-shutdown` / `common.sh`)**:
    - Invocação de `ark_sanitize_lan_ipv6` em todo boot do roteador (`START=99`), garantindo que nenhuma alteração manual externa possa reintroduzir as falhas.

## 1.5.2

- **⚡ WireGuard Client Instantâneo, BitTorrent PBR Amplo Seguro, Calibração de Hardware e Blindagem AdGuard Home (20/09/2026)**:
  - **⚡ Conexão e Edição Instantânea do Cliente WireGuard (Zero Timeout)**:
    - **Eliminação Definitiva do Erro *"Request timeout"***: Ao alterar o endereço do servidor VPN (`Endpoint = ...`) ou importar um arquivo `.conf`, o backend agora persiste os dados UCI e responde `ok` ao LuCI RPC de forma instantânea (< 100ms), reduzindo o tempo de resposta no roteador real de 12s para impressionantes **0.730s**!
    - **Execução Assíncrona e Desacoplada no Kernel**: O recarregamento pesado do firewall `fw4` (`/etc/init.d/firewall reload`), a subida da interface (`/sbin/ifup wgclient`) e a sincronização do endpoint (`/usr/sbin/ark-wireguard-wan-sync`) rodam em um subshell em segundo plano totalmente desvinculado (`</dev/null >/dev/null 2>&1 &`), liberando imediatamente a requisição HTTP e evitando estouro de timeout do LuCI RPC.
    - **Proteção Transitória no Frontend**: Tratamento inteligente com `reloadAfterExpectedDisconnect(err, ...)` em `src/modules/vpn.js` e no bundle `overview.js`, absorvendo micro-oscilações decorrentes de reorganização de rotas de rede sem travamentos ou alertas falsos na tela.
  - **🌐 BitTorrent PBR Safe Wide Mode (Balanceamento Amplo Seguro nas 2 WANs)**:
    - **Cobertura de 64.500+ Portas Dinâmicas**: Distribuição balanceada 50/50 de tráfego P2P/BitTorrent nas faixas `1024:8079, 8081:8442, 8444:65535` em TCP e UDP, maximizando as taxas de download em conexões Dual-WAN simultâneas.
    - **Blindagem de Portas Críticas de Sistema**: Proteção estrita das portas de sistema (80, 443, 53, 22, 8080, 8443) mantidas 100% na WAN1 primária (`wan_then_wan2`), evitando que navegação web segura, bancos, jogos ou tráfego QUIC/HTTP3 sofram alternância ou quedas de sessão.
    - **Modal Visual Interativo (`showMwanTorrentModal`)**: Novo botão "⚙️ Portas" no card de BitTorrent com seleção clara entre 3 modos: *Modo Amplo Seguro (Recomendado)*, *Modo Clássico* (51413 e 6881-6999) e *Personalizado*.
  - **🛡️ Blindagem Total Anti-Religamento do AdGuard Home (Circuit Breaker no Kernel e Hotplug)**:
    - **Causa Raiz Identificada no Boot (`/etc/mwan3.user`)**: Descoberto e eliminado o gatilho residual em `/etc/mwan3.user` herdado de versões legadas de failover, onde qualquer evento de rede do netifd/mwan3track (`ACTION=connected` ou `ACTION=ifup`) invocava incondicionalmente `/etc/init.d/adguardhome restart &` ao subir as interfaces WAN, religando o daemon à revelia da configuração do usuário.
    - **Hard Circuit Breaker em `/etc/init.d/adguardhome`**: Injeção direta no topo de `start_service()` e `boot()` do script de serviço: se `adblock_enabled='0'` ou `adguard_enabled='0'`, o script aborta imediatamente retornando código 0, sem instanciar `ujail`, sem abrir instâncias no `procd` e sem tocar no binário `/usr/bin/AdGuardHome`.
    - **Sanitização Universal no Boot e Desativação (`99-ark-router-dhcp-sanitize` e `adblock.sh`)**: O instalador e o módulo `adblock_disable()` agora corrigem automaticamente o arquivo `/etc/mwan3.user` e injetam a trava de segurança no `/etc/init.d/adguardhome` com sintaxe pura POSIX `awk`.
    - **Vigilância Ativa no Watchdog (`ark-firewall-guard`)**: No boot do roteador, se o AdGuard estiver configurado como desativado, o watchdog extermina sumariamente qualquer processo fantasma (`killall -9 AdGuardHome adguardhome`), cancela o registro no ubus (`ubus call service delete '{"name":"adguardhome"}'`) e remove links órfãos em `/etc/rc.d/`.
    - **Eliminação do Fallback Permissivo**: Substituição em todo o codebase de `[ "$(uci -q get equipe_perf.settings.adblock_enabled || echo 1)" != "0" ]` por validação explícita afirmativa `[ "$(uci -q get ... || echo 0)" = "1" ]`, prevenindo ativações acidentais quando a chave não existir.
  - **🎯 Latência Interna Zero-Drop com Classificação DSCP Nftables (`15-ark-dscp-priority.nft`)**:
    - Priorização cirúrgica no kernel de pacotes sensíveis: ICMP/ICMPv6 (Ping Echo e Reply) e DNS (portas 53, 853, 5353) marcados com `CS6` (Network Control / Latência Mínima).
    - Controle de sessão TCP (SYN, RST, FIN) marcado com `CS5` (Immediate Handshake / Teardown).
    - Encaminhamento automático para o tin `Voice` do agendador CAKE (`diffserv4`), alcançando latência de 2 µs a 9 µs com **0 drops** absolutos, mesmo sob tráfego simultâneo intenso de centenas de Mbps de BitTorrent.
  - **⚡ Calibração de Hardware Adaptativa Multi-Tier (`ark-hardware-tune`)**:
    - Daemon inteligente de inicialização e calibração dinâmica (`/etc/init.d/ark-hardware-tune`) que detecta CPU e RAM e aplica perfis sob medida:
      - **Low-Spec ($\le$ 192 MB RAM / 1 Core - ex: D-Link DGL-5500)**: Memória protegida com buffers leves (`rmem/wmem 1MB`, `fq_codel 2Mb limit 1024`, `netdev_budget=300`), RPS desativado e suporte 100% puro ao firewall legado `fw3 / iptables` sem invocar `fw4`.
      - **Mid-Spec (192 MB a 512 MB RAM / 2 Cores - ex: Cudy WR3000 v1)**: Buffers equilibrados de 4 MB, `txqueuelen 1500`, RPS em 2 núcleos (máscara 3) e RFS com 16.384 entradas.
      - **High-Spec (> 512 MB RAM / $\ge$ 4 Cores - ex: Acer Predator W6x MT7986 / x86_64)**: Buffers de 8 MB, `txqueuelen 2048`, RPS em todos os 4 núcleos (máscara `f`), RFS com 32.768 fluxos e `netdev_budget=600`, eliminando gargalos de driver (`NETDEV_TX_BUSY`) e estabilizando o ping interno do PC Gamer em média de **0 ms**.
  - **🚀 Calibração de Buffer Multi-Fila LAN (`fq_codel 16MB`)**:
    - Ajuste de `memory_limit 16Mb limit 20480 target 5ms quantum 1526` em todas as filas de hardware do adaptador `eth0`, garantindo 0b de backlog e eliminando perdas de pacotes sob cargas gigabit simétricas.
  - **🧹 Saneamento de Rotas Fantasma IPv6 na Bridge Local (`br-lan`)**:
    - Purga de prefixos estáticos/órfãos residuais na interface local (`br-lan`), permitindo que apenas o prefixo dinâmico delegado do provedor (`/64`) anuncie nos clientes.
  - **🩺 Auditoria e Diagnóstico Aprofundado no ARK Doctor (`ark-doctor`)**:
    - Novas checagens de pureza do firewall (`fw4` vs `fw3`), alinhamento de MTU Baby Jumbo (1508/1500 bytes em PPPoE), taxa de ocupação da tabela de NAT/Conntrack e monitoramento de canais Wi-Fi.

## 1.5.1

- **🛡️ Dupla Blindagem Automática: Anti-Zumbi DHCPv6/WAN6 e Auto-Ativação Inteligente de Wi-Fi (19/09/2026)**:
  - **⚡ Blindagem Anti-Zumbi DHCPv6 e Sanitização Canônica de WAN6 (`ark_cleanup_dhcpv6_orphans`, `ark_sanitize_wan6_config`)**:
    - Elimina o problema de saturação de 98% da CPU causado por processos órfãos (`odhcp6c` com PPID 1) e recargas infinitas de `firewall4`/`nlbwmon`.
    - Auto-sanitiza no primeiro boot e na instalação (`99-ark-router-theme`) qualquer configuração de WAN6 do OpenWrt original que use `device 'wan'` (sem `@`), convertendo para o alias canônico `device '@wan'` com `reqaddress 'try'` e `reqprefix 'auto'`.
    - Limpeza preventiva de processos órfãos no boot do sistema (`/etc/init.d/ark-safe-shutdown`).
  - **📶 Auto-Ativação Inteligente de Wi-Fi de Fábrica com Preservação Sagrada de Estado (`ark_auto_enable_factory_wifi`)**:
    - Detecta rádios físicos bloqueados pelo padrão virgem de fábrica do OpenWrt (`disabled '1'`) e ativa-os automaticamente no primeiro boot/instalação.
    - Preservação Estrita da Escolha do Usuário: caso o administrador desative o Wi-Fi no painel, o estado intencional é persistido em `equipe_dashboard.main.wifi_user_disabled='1'`, impedindo terminantemente que o rádio seja religado sozinho.
  - **🩺 Auditoria e Auto-Cura no ARK Doctor**:
    - Adicionadas checagens dedicadas de integridade da WAN6 e de detecção de bloqueio de fábrica de rádio Wi-Fi com resolução automatizada em 1 clique (`--fix`).
  - **📦 Telemetria com Barra de Progresso Inteligente em 'Instalar Tudo' e 'EZ Setup'**:
    - Modal de progresso com contador de passos dinâmico, barra de gradiente animada, console monospaçado de log real e contagem regressiva de recarga.
  - **🔄 Reinicialização Segura com Proteção em Dupla Camada (Double-Shield Storage Reboot)**:
    - Gancho de encerramento seguro (`ark-safe-shutdown`), parada graciosa de daemons/servidores web e descarga tripla de buffers de memória RAM (`sync; sync; sync`) para proteção de mídias USB/SD contra corrupção.
  - **🌐 Sincronização Bidirecional e UX de DNS LAN (`dns_dhcp_option6_sync`)**:
    - Sincronização automática e transparente entre `uci network.lan.dns` e a opção de DHCP para clientes locais (`dhcp.lan.dhcp_option='6,...'`), garantindo que servidores DNS customizados configurados pelo usuário na aba de Rede Local sejam imediatamente refletidos na interface e anunciados a todos os dispositivos clientes sem dessincronização visual.
  - **🚀 Otimização de Buffers de Armazenamento para Downloads Ultrarrápidos (`sysctl vm.dirty_*`)**:
    - Calibração de `vm.dirty_background_ratio` e `vm.dirty_ratio` no kernel para gravações intensivas em SSDs e mídias externas via Aria2/BitTorrent, eliminando gargalos de I/O em taxas de transferência de 200MB/s+ sem engasgos de CPU.
  - **📦 Arquitetura Limpa e Standalone para Integrações de Terceiros (`contrib/alldebrid/`)**:
    - Desacoplamento estrutural: integrações experimentais ou de serviços externos de download (como AllDebrid bridge/API) foram encapsuladas em diretório autônomo `contrib/alldebrid/` com daemon de inicialização e documentação próprios, mantendo a árvore base do ARK Router leve, enxuta e focada em telecomunicações puras.

## 1.0.2

- **🚀 Arquitetura Modular, Purga Ativa de Mesh, Segurança Hostapd e Telemetria Multi-AP (17/09/2026)**:
  - **🧩 Modularização Completa de Backend e Frontend (< 4.000 linhas por arquivo)**:
    - O backend monolítico `equipe-dashboard-control` foi modularizado em módulos concisos sob `/usr/lib/ark/modules/` (`wifi.sh`, `devices.sh`, `network.sh`, `doctor.sh`, `adblock.sh`, `vpn.sh`, `sqm.sh`, `starlink.sh`, `speedify.sh`, `system.sh`, `ezsetup.sh`).
    - O frontend LuCI SPA foi decomposto em módulos modulares em `src/modules/` com empacotamento automatizado via `scripts/build_frontend_bundle.py` e minificação via esbuild.
  - **🧹 Purgador Ativo de Interfaces Órfãs de Mesh no Kernel (`wifi_cleanup_mesh_interfaces`)**:
    - Detecção dinâmica de interfaces do tipo `mesh point` via `iw dev` e `ip link`, desacoplamento imediato da bridge (`nomaster`), desligamento e destruição da interface no driver (`iw dev <iface> del`).
    - Elimina completamente o problema de interfaces fantasmas residuais que provocavam loops de broadcast e pings instáveis de 70ms+ na rede local após desativação pelo botão.
  - **🛡️ Blindagem de Sintaxe Hostapd para `wpad-basic-mbedtls`**:
    - Remoção de diretivas cruas problemáticas (`bss_transition`, `wnm_sleep_mode`) que impediam compilação do arquivo de configuração pelo hostapd do OpenWrt.
    - Padronização estrita com os parâmetros oficiais suportados: `ieee80211v=1`, `ieee80211k=1`, `rrm_neighbor_report=1` e `ieee80211r=1`.
    - Suíte de 22 testes unitários (`tests/test_wifi_hostapd_safety.py`) validando todas as combinações de segurança.
  - **👥 Correção da Telemetria de Estações Wi-Fi Multi-AP (`device_get_stations`)**:
    - Implementação de polling agregado sobre todas as interfaces sem fio (`iwinfo assoclist` e `iw dev <iface> station dump`).
    - Resolução definitiva do contador que marcava incorretamente "0 conectados" na interface quando dispositivos estavam associados.
  - **🩺 ARK Doctor: Check #9 e Autocura (`--fix`)**:
    - Inclusão da checagem e saneamento automático de interfaces mesh ativas no `ark-doctor`.
  - **🌎 Internacionalização Tripla Integral (PT-BR, EN, ES)**:
    - Auditoria automatizada (`scripts/audit_i18n.py`) aprovando 100% de paridade entre Português (Brasil), Inglês e Espanhol neutro em todos os módulos e strings de interface.

- **🌐 Blindagem Dual-WAN, Correção do DNS Turbo e Robustez IPv6 (14/09/2026)**:
  - **🛡️ Prevenção Ativa de Buraco Negro IPv6 (Apple / Multi-OS Black Hole)**:
    - Validação e imposição de métricas distintas de rota IPv4 e IPv6: Métrica `10` na WAN 1 primária (`pppoe-wan`) e Métrica `20` na WAN 2 secundária (`pppoe-wan2`).
    - Desativação explícita de IPv6 na WAN 2 (`ipv6=0`, `accept_ra=0`), eliminando o descarte de pacotes de atualizações de apps da Apple e conexões que tentavam rotear IPv6 pela interface da Claro sem suporte externo.
    - MSS Clamping ativo e verificado no NFTables (`inet fw4 forward_mss_clamp`) em 1452 bytes (IPv4) e 1432 bytes (IPv6).
  - **⚡ Correção Crítica no DNS Turbo Paralelo (All-Servers)**:
    - Corrigido falso-positivo no detector `detect_dns_blocker` em `equipe-dashboard-control`: a busca por `grep -q 'running'` causava casamento indevido com a string `"not running"`, e `pgrep -f 'AdGuardHome'` casava com subprocessos de inspeção.
    - Implementada filtragem exata com `pgrep -x` e descarte de linhas negativas, restaurando a ativação real do modo DNS Turbo Paralelo sem bloqueio fantasma.
  - **🔄 Blindagem do Speedify Assist nas WANs**:
    - O assistente `speedify_prepare_wans` agora preserva as métricas de rota existentes (10 e 20) e as flags `ipv6=1` configuradas, evitando substituição destrutiva de configurações de rede.
  - **🎯 Correção na Seleção de Dispositivo DMZ**:
    - Corrigida a extração de endereço IP nos cards de dispositivos do modal de DMZ (`l.ipaddr` vs `l.ip`), garantindo preenchimento imediato ao tocar no dispositivo.
  - **🛡️ Bloqueio de Anúncios SLAAC/RA via Netdev Egress (`table netdev ark_ipv6_<port>`)**:
    - Implementado bloqueio físico de anúncios de rota SLAAC (`Router Advertisements` - ICMPv6 RA) e DHCPv6 na porta ethernet física do dispositivo com `ipv6_allowed='0'`, impedindo que sistemas como Android TV recebam pacotes multicast da bridge e gerem endereços IPv6 na interface.
  - **🔧 Correção de Prefixo ULA Hexadecimal no Chaveamento IPv6**:
    - Substituído o prefixo inválido `fd00:ark:lan::/48` (`r, k, l, n` não são dígitos hexadecimais válidos) pelo prefixo padrão RFC 4193 `fd73:0192:0168::/48`, garantindo conformidade com os parsers de kernel e daemons de rede.
    - Adicionada preservação de ULA ao desativar IPv6 para manter estabilidade na rede local.

## 1.0.1

- **🛡️ Preservação Extrema de Flash SPI & Ergonomia Mobile (13/09/2026)**:
  - **💾 Redução Drástica de Desgaste na Flash SPI (`equipe-traffic-history`)**:
    - Intervalo de persistência dos CSVs na Flash (`/etc/equipe-traffic-history.csv` e `/etc/equipe-wan-daily.csv`) alterado de 1 hora para cada 12 horas (`minute % 720 == 0`), reduzindo em 92% os ciclos de gravação/apagamento na partição JFFS2/UBIFS.
    - Implementada sincronização atômica imediata (`flush_to_persist`) no trap de encerramento do serviço (`SIGTERM`, `SIGHUP`, `SIGINT`), garantindo que qualquer reboot ordenado ou parada de serviço salve o estado mais recente em disco sem perda de dados.
  - **📱 Touch Target Mobile Conforme Diretrizes (`min-height: 40px`)**:
    - Ajustada a classe `.ex-mini-button` em `overview.css` para garantir altura mínima útil de 40px, `box-sizing: border-box`, `user-select: none` e `-webkit-tap-highlight-color: transparent`, prevenindo toques acidentais e zoom duplo em smartphones.
  - **🪟 Sincronização Reativa do Bloqueio de Rolagem em Modais**:
    - O tema Ark (`ark-theme.js`) agora adiciona ativamente a classe `modal-overlay-active` ao `document.body` sempre que um modal nativo do LuCI é detectado, travando a rolagem do contêiner `.main-right` e evitando deslocamentos acidentais da tela no mobile.

## 1.0.0

- **🎉 Marco Oficial da Versão 1.0.0 do ARK Router (13/09/2026)**:
  - **🔄 Cachebuster Dinâmico de Assets no Frontend (Zero Manutenção)**:
    - O tema Ark (`header.ut` no OpenWrt 24.x/25.x com Ucode e `header.htm` no OpenWrt 19.07 com Lua) agora lê dinamicamente `/usr/share/ark-router/VERSION`.
    - Todas as folhas de estilo e scripts (`cascade.css`, `mobile.css`, `ark-theme.js`, `cbi.js`, `overview.css`) recebem automaticamente o parâmetro de versão exato (`?v=1.0.0`), forçando todos os celulares e computadores a baixarem o código mais recente sem necessidade de limpeza manual de cache no navegador.
  - **🎮 Correção e Estabilidade Total do MiniUPnPd (Consoles / Videogames / NAT Aberto)**:
    - Removida a dependência obrigatória de STUN externo (`use_stun='0'`), eliminando o crash prematuro no boot (`Performing STUN failed. EXITING`).
    - O daemon `miniupnpd` agora detecta a WAN diretamente e permanece 100% ativo servindo portas para consoles e computadores na rede.
  - **📈 Resolução do Alerta de Buffer Truncado no `nlbwmon` (`net.core.rmem_max`)**:
    - Ajustado `net.core.rmem_max = 1048576` (1 MB) via sysctl de memória, garantindo que o monitor de tráfego aloque seu buffer Netlink integral sem alertas de truncamento no log do kernel e sem descarte de estatísticas em downloads de alta velocidade.
  - **⚡ Cachesize Inteligente do Dnsmasq Balanceado por Hardware**:
    - Otimização automática em `99-ark-router-dhcp-sanitize`: roteadores com 128 MB de RAM utilizam `5000` entradas (economia de RAM), enquanto dispositivos com 256 MB ou mais utilizam `10000` entradas (teto máximo seguro recomendado pelo autor do dnsmasq sem gerar avisos de colisão de hash).
  - **🛡️ Estabilidade de Kernel e Wi-Fi**:
    - Ajustes de memória virtual (`vfs_cache_pressure = 150`, `dirty_ratio = 10`, `dirty_background_ratio = 5`, `swappiness = 30`) e Auto-Trim de cache via cron.
    - Preservação estrita dos daemons `wpad` e `wpa_supplicant` exigidos pelo `netifd` (`ubus wait_for wpa_supplicant`) na inicialização física dos rádios, garantindo inicialização de Wi-Fi sem timeouts.

## 0.9.99

- **🛡️ Auditoria Completa de Estabilidade, Hardware & Flash Wear (13/09/2026)**:
  - **Preservação de Flash SPI (ARK-07)**: Correção da rotina de persistência em `equipe-traffic-history` (`minute % 60 == 0`), eliminando o bug de saturação que gravava na Flash a cada minuto (redução de 60× no desgaste físico da Flash SPI de 16 MB).
  - **Otimização de CPU no Histórico de Tráfego**: `tail -n 1440` executado estritamente na virada do minuto (`new_minute == 1`), eliminando 11 de cada 12 regravações por minuto em `/tmp`.
  - **Trava Singleton por Pidfile**: Daemon `equipe-traffic-history` agora valida `/var/run/equipe-traffic-history.pid` com detecção de processo ativo e trap de encerramento, impedindo instâncias duplicadas e loops concorrentes em segundo plano.
  - **Proteção de Flash em Roteadores com ROM Read-Only**: `equipe-dashboard-control` agora detecta se `zerotier-one` ou `libstdc++` já estão em `/rom/` (SquashFS). Em caso afirmativo, remove tarballs residuais e cancela a compactação para RAM, impedindo a gravação de ~1 MB desnecessário na partição `/overlay` em dispositivos como Cudy WR3000 v1.
  - **Estabilidade de LAN em Failover (ARK-08)**: Removido flush global de conntrack em `ark-wireguard-wan-sync`, evitando quedas em chamadas e conexões locais durante oscilações de link secundário.
  - **Travas de Concorrência (ARK-05)**: Corrigidas checagens de jobs em execução para `grep -qE '("state":"running"|^running)'` em `self-update`, `manual-update` e `speedtest`.
  - **Preservação de Overhead no SQM (ARK-16)**: `ensure_sqm_section` preserva configurações customizadas de `linklayer` (PPPoE, Ethernet, ATM).
  - **Segurança na Exclusão de Perfil PPPoE (ARK-14)**: `pppoe-profile-delete` valida o tipo `pppoe_profile` antes da remoção, protegendo a seção global `main`.
  - **Sanitização de YAML no AdGuard Home (ARK-04)**: Escape de barras invertidas (`\\`) e validação rigorosa de identificadores de clientes e serviços.
  - **Blindagem do DOM e Tema (ARK-18 & ARK-19)**:
    - Guarda `isMutatingSelf` no `MutationObserver` do tema Ark para evitar loops infinitos no DOM.
    - Limpeza rigorosa de listeners globais de tecla `Escape`.
    - Tratamento seguro de SSIDs com espaços e prevenção de XSS no renderizador de cartões wireless via `.textContent`.
    - Poda automática de MACs inativos da memória do navegador (`deviceRatesSmoothed` e `wifiPrevious`).
    - Null-safety defensiva em `iface()`, `friendlyMap()`, topologia Wi-Fi e `trafficMap()`.
  - **Escapamento RFC 8259 em JSON (ARK-12)**: `json_escape` com suporte a quebras de linha (`\n`), retornos de carro (`\r`) e tabulações (`\t`).
  - **Sanitização contra Injeção no Export WireGuard (ARK-13)**: Sanitização com `tr -d '\r\n '` para `$client_ip`, `$endpoint` e `$server_port`.
  - **⚡ Otimização Fina de Memória Virtual do Kernel (Sysctl Tuning)**:
    - Criação de `/etc/sysctl.d/99-ark-memory.conf` (`vfs_cache_pressure = 150`, `dirty_ratio = 10`, `dirty_background_ratio = 5`, `swappiness = 30`).
    - Faz o kernel liberar caches de arquivos e diretórios da flash com agilidade e descarregar páginas sujas aos poucos, preservando RAM livre para pacotes de tráfego intenso e eliminando retenção artificial em roteadores de 128 MB e 256 MB.
  - **🧹 Rotina Silenciosa de Auto-Trim de Cache de Memória RAM**:
    - Seletor flexível no painel (`1h`, `2h`, `6h`, `12h`, `24h` ou Desativado) integrado ao cron do sistema (`sync && echo 3 > /proc/sys/vm/drop_caches`).
    - Limpeza 100% segura que não afeta conexões ativas nem causa perda de pacotes.
    - Botão de purga manual em tempo real integrado à interface LuCI.
  - **📶 Blindagem e Estabilidade do Subsistema Wi-Fi (mac80211 / wpad)**:
    - Preservação estrita dos daemons `wpad` e `wpa_supplicant` requeridos pelo `netifd` (`ubus wait_for wpa_supplicant`) na inicialização dos rádios físicos, garantindo estabilidade e conexão instantânea dos aparelhos em 2.4 GHz e 5 GHz.
- **🚀 Firmware Sysupgrade Otimizado com Instalação Interna (Cudy WR3000 v1 / OpenWrt 25)**:
  - Compilação no ImageBuilder com ARK Router v0.9.99 minificado embutido diretamente na partição SquashFS ROM.
  - Inclusão embutida de `wireguard-tools`, `kmod-wireguard`, `luci-proto-wireguard`, `tc-full`, `kmod-sched-act-police` e `zram-swap`.
  - Remoção de pacotes obsoletos (`curl`) poupando ~786 KB.
  - Partição `/overlay` (`rootfs_data`) liberada com **~3,2 MB 100% livres (0 KB gastos pelo sistema)** para dados e customizações do usuário.


---

## Historico Completo de Releases Anteriores

Para economizar contexto de IA e manter a leitura agil, o changelog detalhado de todas as releases anteriores (da v0.1.0 ate a v0.9.98) foi arquivado em:

📄 **[docs/CHANGELOG-COMPLETO.md](docs/CHANGELOG-COMPLETO.md)**

