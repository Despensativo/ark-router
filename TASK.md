# ARK Router — Homologação MT7981B PPPoE/DHCP, HFSC `memory_limit`, Prévia SQM & `doctor_adv.sh` (`v2.2.49`)

- **Data**: 21/12/2026
- **Objetivo**: Consolidar a homologação real em `Cudy WR3000 v1` (`MT7981B`, `6.12.122 ark_rev=4`), generalizar o Perfil `C` para 2-core (DHCP + PPPoE), corrigir `drop_overmemory` do HFSC Turbo, adicionar prévia visual de velocidade estimada no modal SQM, integrar `doctor_adv.sh` com autocura DHCPv4/RPS e fechar 100% da paridade i18n PT-BR/EN/ES.
- **Etapas**:
  1. [x] **Homologação & Datapath 2-Core (`MT7981B`)**: PPPoE VLAN 100 `400/300 Mbps` `A+` bidirecional (`500/350` balanceado) e DHCP `500/500 Mbps` `A+` (Cabo & Wi-Fi `HE160`); Perfil `C` generalizado para DHCP + PPPoE (`hw-tune.sh`), `CAKE 1Q` `16Mb` (`no-split-gso`), fallback Best Effort sem `act_pedit`/`act_csum` em flash 16 MB SPI-NOR (`sqm.sh`, `qos-resources.sh`) e alinhamento `ram_tier` `256 MB` (`system_hardware_leds.sh`).
  2. [x] **HFSC Turbo, Prévia SQM & Doctor/Hotplug**: `memory_limit` calibrado (`mem_rt`/`mem_bulk`/`mem_turbo`: `2/12/2 MB` em 256 MB, `4/24/4 MB` em 512 MB, `4/56/4 MB` em 1 GB) em `ark_hfsc_fqcodel.qos`; prévia `arkEstimateSqmGoodputMbps` (`ex-qos-goodput-preview`) exclusiva do modal SQM (`helpers.js`, `network.js`); `doctor_adv.sh`, autocura `dhcp.lan.dhcpv4='disabled'` (`doctor.sh`), hotplugs `90-ark-rps-tune` e `98-ark-hardware-tune`.
  3. [x] **i18n Triplo, Bump `2.2.49` & Pacotes Locais**: `doctor_adv.sh` registrado em `audit_i18n.py`, `7.445` chaves em paridade 1:1:1 (`po/{pt-br,en,es}/ark.po`) + regras dinâmicas em `formatters.js` (`0` vazamentos `--strict`), bump `2.2.48 -> 2.2.49` e compilação local `.apk`/`.ipk` + `sha256sums-v2.2.49.txt` (Git local, sem commit/push nem deploy físico).

---

# ARK Router — Otimizações SQM/BQL/AQL, Gate Linux 7.2 `cake_mq`, RSS 4-Core & DHCP Option 61 (`v2.2.39`)

- **Data**: 15/12/2026
- **Objetivo**: Integrar otimizações de userspace e prontidão para kernels futuros validadas no estudo MilkFlint vs. ARK Router (`sqm.sh`, `qos-resources.sh`, `hw-tune.sh`, `network.sh`, `src/modules/network.js`), com testes completos, VM ARM64 e validação A/B ao vivo (`73.1` & `73.10`).
- **Etapas**:
  1. [x] **QoS, SQM & Hardware Tuning**: Desacoplamento LAN `eth0` `256 KB` BQL / `5ms fq_codel` / PAUSE off / Wi-Fi AQL sob `sqm_on=1`; gate Linux `>= 7.2` em `ark_sqm_ifb_cake_mq_min_kbps()`; proteção `mtk_soc_eth` egress `cake_mq` e teto de `dl_children`/`children` por nº de núcleos; RSS 4-core em 3 CPUs (`1,3,0` isolando Wi-Fi `CPU2`), guarda `rxhash` em NICs RSS e opt-in `lan_rps_spread` (`auto` confirmado em A/B real).
  2. [x] **DHCP Option 61 (`clientid`) & i18n Triplo**: `ark_encode_dhcp_clientid()` POSIX/BusyBox (`hexdump`/`od`/`awk`, `RE_DUP_MAX<=255`), persistência em `wan-save` (`proto=dhcp`), campo no modal `editWan()` e `7.246` chaves em `po/{pt-br,en,es}/ark.po`.
  3. [x] **QA, VM ARM64, Deploy Real & Release `v2.2.39`**: Suíte local `100%`, VM OpenWrt 24.10.1 ARM64 `-snapshot`, Waveform `A+` (`788,3/513,1 Mbps`, `+2/+0 ms`, P95 `< 20 ms`), upgrade ao vivo em `73.1` (`-full`, `40/40 OK`) e `73.10` (`-ap`, `34/34 OK`), push `origin main` e GitHub Release `v2.2.39` (`21` assets).

---

# ARK Router — Revisão Integral i18n EN/ES, OpenWrt 25.12 / AdGuard 1.0.1 & Headroom JFFS2 16 MB (`v2.2.37`)

- **Data**: 08/12/2026
- **Objetivo**: Garantir localização completa em Inglês e Espanhol sem vazamentos de Português, compatibilidade plena com OpenWrt 25.12 / AdGuard Home 1.0.1 / LuCI 26.339 e upgrades seguros em roteadores 16 MB SPI Flash.
- **Etapas**:
  1. [x] **i18n EN/ES & Auditoria Blindada**: 6.169 chaves PO em 100% de paridade (`pt-br`/`en`/`es`), 5.960 chaves EN em `i18n.en.js` (0 Portunglish), sincronismo runtime `luci.main.lang`/`ez-setup-save`, `MutationObserver` cobrindo atributos e `<optgroup>`, 19 funções de `ark-theme.js`, `header.ut`/`header.htm`, `starlink/index.html`, `telemetry.js` e `scripts/audit_i18n.py --strict`.
  2. [x] **OpenWrt 25.12 / AdGuard 1.0.1 / LuCI 26.339 & Resiliência**: `devices.sh` (YAML ordenado A-Z + `ucode` `[[:cntrl:]]`/`index()` 2 args), `adblock.sh`/`common.sh` (`chown`+`0600` pós-`--check-config`, higiene `dhcp.apk-new`), `cascade.css` (`.ifacebox-descr`), `doctor.sh` (`SC2221/SC2222` + guarda `mwan3` AP/Satélite), staging/rollback JFFS2 16 MB em `ezsetup.sh:ark_install_package_file`, coordenação de lock UPnP resync e margens SQM assimétricas (`pct_<dl>_<ul>`).
  3. [x] **Release `v2.2.37`**: Empacotamento `.apk`/`.ipk`, gates de auditoria/testes, deploy e verificação independente ao vivo em `192.168.73.1` (Full) e `192.168.73.10` (Lite 16 MB) e push para `origin main`.

---

# ARK Router — Offload Híbrido Seletivo Bidirecional para Uploads > Cutoff (`v2.2.36`)

- **Data**: 07/12/2026
- **Objetivo**: Eliminar o gargalo de CPU em uploads de fibra simétrica (`800/800 Mbps` PPPoE com SQM CAKE) mantendo 100% do shaper CAKE Egress (`diffserv4`, `split-gso`, Voice/Video intactos).
- **Etapas**:
  1. [x] Diagnóstico e benchmark A/B ao vivo em `192.168.73.1` (Acer W6x / Filogic 830 Cortex-A53, SIM `800/800`): isolada saturação `CPU0/CPU1` (`91–96%`) por ausência de `ct original` em `ark_hybrid_ft`; provado ganho do Nível 1 (`ct original` SW) saindo de `466 Mbps / 40 ms (picos 95 ms)` para **Waveform `A+` (`+0 ms` Down / `+0 ms` Up)**, **`817/630–680 Mbps`**, **`19 ms` flat** e **Jitter `0 ms`**, preservando `100%` do CAKE Egress (`Voice 7us/23us`, `Video 4us/24us`).
  2. [x] Implementação em `root/usr/lib/ark/hw-tune.sh` (`_ark_write_hybrid_ft_nft` + `ark_sync_hybrid_flow_offload` avaliando independentemente `max_sqm_dl` e `max_sqm_ul` vs `cutoff_kbps`) e testes de regressão nos 4 quadrantes + `force` em `tests/test_hardware_tune.py` (`102/102` testes + `offline-review.sh --full` `FAIL=0`).
  3. [x] Release `v2.2.36`, empacotamento `.apk`/`.ipk`, upgrade ao vivo em `192.168.73.1` e sincronização Git.

---

# ARK Router — Perfis PPPoE com VLAN e Velocidades Contratadas (`v2.2.35`)

- **Data**: 07/12/2026
- **Objetivo**: Salvar e restaurar por perfil PPPoE a tag VLAN da operadora (incluindo modo explícito "sem VLAN") e as velocidades contratadas de Download/Upload (em Kbps no UCI `equipe_dashboard`, sincronizadas com `wan-save`/SQM CAKE), mantendo retrocompatibilidade total com perfis legados.
- **Etapas**:
  1. [x] Backend `root/usr/lib/ark/modules/network.sh`: helper `_ark_pppoe_profiles_json()` unificado + validação/persistência de `vlan`, `vlan_mode` (`custom`/`none`), `plan_dl` e `plan_ul` em `pppoe-profile-save`.
  2. [x] Frontend `src/modules/network.js` + i18n triplo (`po/{pt-br,en,es}/ark.po`) + `overview.js`: exibição de VLAN e ↓/↑ Mbps no seletor de perfis, restauração/remoção automática de VLAN e preenchimento de Download/Upload em 1 clique, prévia ao vivo ao salvar perfil.
  3. [x] Testes (`tests/test_wan_matrix.py`, `tests/test_onda2_frontend_spa.mjs`), auditorias (`offline-review.sh --full`, `visual_capture.py --mode offline --strict`), empacotamento `v2.2.35` (`.apk`/`.ipk`), upgrade ao vivo em `192.168.73.1` e sincronização Git.

---

# ARK Router — Calibração Científica de Roaming Multi-AP, Purga FDB Race-Free & Recuperação IoT 2.4 GHz (`v2.2.33`)

- **Data**: 07/12/2026
- **Objetivo**: Consolidar a calibração científica de roaming Multi-AP (`usteer`/`hostapd`) em módulo dedicado (`roaming.sh`), adicionar purga race-free de sessões zumbis via Bridge FDB (`<6s`) e recuperação segura pós-reboot para dispositivos IoT 2.4 GHz com quarentena anti-flap de 24h (`ark-roam-rebind.uc`), com migração idempotente pós-upgrade (`roam_calib_ver=2`) preservando `Solo` e `QSDK`.
- **Etapas**:
  1. [x] **Módulo `root/usr/lib/ark/roaming.sh` & Migração Idempotente**: Tabela calibrada Solo (`local_mode=1`, `max_inactivity=600`) vs Multi-AP (`local_mode=0`, `roam_scan_snr=-68`, `roam_trigger_snr=-75`, `signal_diff_threshold=7`, `roam_kick_delay=10000`, `max_retry_band=5`, `max_inactivity` `60/120`, `rrm_beacon_report=0`, `reassociation_deadline=20000`), migração `ark_roaming_upgrade_migrate` (`roam_calib_ver=2`) em `99-ark-router-wifi`, delegação limpa em `common.sh`, `wifi.sh` e `doctor.sh` (auditoria + limpeza de `ark-roaming-sync` legado).
  2. [x] **Daemon `ark-roam-rebind` (`ucode` + `procd`)**: Purga race-free de sessões zumbis via Bridge FDB (`rtnl`/`nl80211`) + recuperação pós-reboot de clientes IoT 2.4 GHz em quarentena anti-flap 24h, integração `wifi-roam-rebind-{status,toggle,trigger,reset}` e overlay live de UCI em `status`.
  3. [x] **UI, i18n Triplo, Testes & Release `v2.2.33`**: Painel de controle IoT Rebind no LuCI (`src/modules/wifi.js`), 26 chaves em `po/{pt-br,en,es}/ark.po`, suíte TDD `tests/test_roaming_calibration_and_rebind.py`, `run_local_tests.sh`, `offline-review.sh --full`, pacotes `.apk`/`.ipk` e validação ao vivo em `192.168.73.1` (Acer W6x Full) e `192.168.73.10` (Cudy WR3000 Lite).
  4. [x] **Resiliência Pós-Upgrade Multi-AP (`v2.2.34`)**: Corrigidos os 3 achados de hardware real: espera `sleep 6` após `wifi reload` + retry `pidof usteerd` em `roaming.sh` (fim do `SIGSEGV 139` no `usteerd`), espera não-fatal `waiting_usteer` preservando `local_mode` em `ark-roam-rebind.uc` (fim do crash-loop no `procd`), e filtro de interfaces `disabled='1'`/Guest + compatibilidade `wpa_group_rekey>=86400` (`L4-P0-48`) no Bloco #12d do `doctor.sh`, com testes de regressão e prova ao vivo em `73.1` e `73.10`.

---

# ARK Router — Split IRQ Dual-Core AP/3-Core & Integração Nativa `bridger` (MediaTek WED L2)

- **Data**: 07/12/2026
- **Objetivo**: Corrigir a saturação de CPU única em APs Dual-Core (ex.: MT7981 / Cudy WR3000) e tri-core no `hw-tune.sh` (preservando `CPU0` livre para PPPoE/SQM em modo roteador) e integrar suporte nativo ao pacote oficial `bridger` (acelerador eBPF L2 para MediaTek WED em Modo AP no OpenWrt `>= 23.05`).
- **Etapas**:
  1. [x] Diagnóstico ao vivo (`192.168.73.1` Acer W6x + `192.168.73.10` Cudy WR3000): isolado gargalo IRQ Dual-Core (`CPU1` a 100% vs `CPU0` ocioso), confirmado AWDL no canal 116 vs canal 149 (iPhone `29 ms`, `831/429 Mbps`, `+1 ms` up) e provado ganho `12x` menos interrupções Wi-Fi com `WED v2 + bridger`.
  2. [x] `root/usr/lib/ark/hw-tune.sh` & `ark-hardware-tune`: Split automático `CPU0=Ethernet` / `CPU1=Wi-Fi` para APs Dual-Core (sem PPPoE/SQM), `CPU2=Wi-Fi` em tri-core, `ark_hw_bridger_ensure_uplink()` (limpa `wan` da blacklist do `bridger` quando em `br-lan`) e telemetria `bridger_installed`/`bridger_active`/`wed_missing_bridger`.
  3. [x] Backend, Doctor & Frontend: Registrado `bridger` em `common.sh`, `ezsetup.sh` (elegibilidade OpenWrt `>= 23.05` + MediaTek WED + Modo AP + flash livre), `wifi.sh`, `system_hardware_leds.sh`, `doctor.sh` (`Blindagem AP: WED + Bridger`), `src/core/constants.js`, `src/modules/render.js`, i18n triplo (`pt-br`/`en`/`es`) e bundle `overview.js`.
  4. [x] Testes TDD (`tests/test_bridger_and_dualcore_ap.py` + `tests/test_hardware_tune.py`), suíte local completa, `offline-review.sh --full`, empacotamento `.apk`/`.ipk` e deploy verificado ao vivo em `192.168.73.1` (Full) e `192.168.73.10` (Lite).
  5. [x] **Clonagem Inteligente de AP Cabeado (`ark-mesh-export` + `wifi-mesh-pair-open` + `wifi-mesh-satellite-apply` + UI)**: Corrigidas todas as 7 lacunas (canais opostos automáticos no modo cabo `36->149` / `1->11` com clamp `HE80`/`HE20`, exportação e clonagem multi-SSID de todas as redes LAN sem guest, preservação fiel de `encryption`/`ieee80211w`/`isolate`, `802.11r` simétrico em `psk2` preservando `mobility_domain` e bloqueando SAE, `rrm_beacon_report=0` + `DTIM 1` + `uapsd=0`, `usteer local_mode=0` multi-AP sem regressão pelo Doctor, e disparo imediato de `ark-hardware-tune` + `bridger` + limpeza `dnsmasq`/`odhcpd`/`mwan3` no AP).

---

# ARK Router — Remediação Integral da Auditoria v2.2.31 (Ondas 0, 1, 2 e 3 — 242/242 P0s + P1 Eixos A1–A6)

- **Data**: 06/12/2026
- **Objetivo**: Executar de ponta a ponta todas as ondas de remediação da auditoria baseada em fontes primárias (`docs/audit/full-v2.2.31/AUDIT_MASTER_SUMMARY.md`), zerando 100% dos `242` achados `P0` e implementando as otimizações arquiteturais `P1` dos Eixos `A1`–`A6` sem deploy em roteadores físicos nem commit.
- **Etapas**:
  1. [x] **Onda 0 (`61 P0s`)**: Segurança crítica (TLS/MITM, injeção/traversal, isolamento de mocks, `0600` em segredos, ACLs `rpcd`, XSS/SPA/tema LuCI, `USE_PROCD`, `dhcp_fingerprint.sh`, `dns_turbo_save`, `prerm`).
  2. [x] **Onda 1 (`44 P0s`)**: Estabilidade, locks `flock`/TTL, `odhcpd` RFC 9096 (`piofolder`/`piodir`), `ujail`, `S25packet_steering`, `amneziawg.sh`, empacotamento sem colisões e zero Flash wear em endpoints read-only.
  3. [x] **Onda 2 (`128 P0s`)**: Datapath Kernel (`15-ark-dscp-priority.nft`, SQM/CAKE/`cake_mq`, `root mq`, flowtable timeouts, paridade `fw3`), Daemons (`ark-netwatchd.uc`, Starlink Base64 fallback), Wi-Fi/MLO/6 GHz/Mesh, Storage/Apps e checagem universal de `r.code`/rollback na SPA (homologada local + visual + VMs `24.10.1` e `19.07.10`).
  4. [x] **Onda 3 (`9 P0s` finais `L7-P0-21..35` -> `242/242 P0s` + Eixos P1 `A1`–`A6`)**: Contratos/suíte de testes/packaging (`CONFLICTS` Lite/Full, parser `.po` unescape, `test_port_topology_remap.py` no CI), boot/datapath/daemons (`STOP=04`, `fw4` sem `option reload`, `led.sh` POSIX sem `pkill`, `ark-netwatchd.uc` `POLLERR`/ubus reconnect, `dmz_set` `wan_src`), segurança/Wi-Fi/SPA (`sync_dns_intercept` IPv6 `fw4`/`fw3`, `wifi.sh` SAE `apk`/`opkg` + snapshot `wifi-iot-optimize` + cleanup mesh seguro, `helpers.js` 6 GHz/`isSatelliteOrAp`/`surveyInfo`, `i18n` `hasOwnProperty`, `forceReleaseMutationLock` cooldown, `adblock.js` `__CLEAR__` + cookie `SameSite=Strict; max-age=43200; Secure`), sincronização de docs/bundles e validação final.

---

# ARK Router — Implementação Auto-MTU Inteligente Universal & MTU Manual (1280 - 2000B)

- **Data**: 18/11/2026
- **Objetivo**: Implementar controle completo de MTU na WAN com modo Auto-MTU Inteligente Universal (Fast-Probe PMTUD real em IPv4 e IPv6 cobrindo todos os cenários: PPPoE, ONT em Bridge/Router, DHCP, IP Estático, Starlink, 4G/5G) e Modo Manual Soberano (1280 a 2000B, incluindo Mini Jumbo 2000B), com alinhamento em cascata (TCP MSS Clamping, IPv6 RA odhcpd, WireGuard).
- **Etapas**:
  1. [x] Diagnóstico de causa-raiz da fragmentação na rede atual (provado: MTU 1492 no PPPoE da ONT vs 1500 no Acer W6x e Mac).
  2. [x] Backend (`common.sh` e `network.sh`): Implementar `ark_probe_path_mtu`, suporte a `manual_mtu` e `mtu_mode` em `wan-optimize-set`, `wan-optimize-status` e `wan-probe-mtu`, com suporte até 2000B (Mini Jumbo) e alinhamento em cascata (MSS Clamping, odhcpd IPv6 RA e WireGuard).
  3. [x] Hotplug (`05-ark-pppoe-babyjumbo`): Generalizado para todas as WANs no `ifup` respeitando `mtu_mode` manual e automático assíncrono.
  4. [x] Frontend (`src/modules/network_modals.js`): Adicionado controle universal de MTU (Auto-MTU Inteligente com Fast-Probe PMTUD vs Modo Manual com chips 1492, 1500, 1460, 1420, 1380, 2000, input numérico livre e cálculo dinâmico de cascata).
  5. [x] Build: Recompilar bundle frontend com `scripts/build_frontend_bundle.py` e validar contratos RPC.
  6. [x] Testes automatizados: Adicionado `test_38_universal_auto_and_manual_mtu` no `tests/test_wan_matrix.py` (38/38 testes aprovados com Zero Falso Positivo).
  7. [x] Atualizado `docs/CODE_MAP.md` e verificação final.

---

# ARK Router — Correção do Redirecionamento de Clique das Portas Físicas (Topologia Ethernet)

- **Data**: 22/11/2026
- **Objetivo**: Corrigir navegação ao clicar nos cards de porta no componente 'TOPOLOGIA FÍSICA ETHERNET' (Portas Físicas de Switch Ethernet). Anteriormente, todas as portas tinham hardcoded `self.switchV2Panel('wan', 'ex-lan-ports-section')`, fazendo o clique na porta WAN navegar incorretamente até a lista de portas LAN.
- **Etapas**:
  1. [x] Identificação de causa-raiz: Linha 3466 de `src/modules/render.js` chamava `self.switchV2Panel('wan', 'ex-lan-ports-section')` para todos os botões de portas físicas indiscriminadamente.
  2. [x] Identificação de cards e alvos: Atribuídos IDs específicos `ex-wan1-card`, `ex-wan2-card`, `ex-ap-uplink-card` e `ex-lan-<port>-card` aos cards correspondentes, com mapeamento dinâmico `targetId` em cada `portDef`.
  3. [x] Suavização e Destaque Visual: Adicionado `scroll-margin-top: 18px` e animação de pulso `@keyframes ex-card-glow-pulse` com classe `.ex-card-target-flash` em `overview.css` para evidenciar claramente a porta/card selecionado.
  4. [x] Bundles & Validação: Sincronizados `overview.js`, `overview_v2.js`, `overview.css` e `overview_v2.css`.
  5. [x] Testes automatizados e visuais: Criado `scripts/verify_switch_ports_navigation.py` com Playwright headless validando clique na porta WAN1 navegando para `#ex-wan1-card` e clique na LAN1 navegando para `#ex-lan-lan1-card`, com 0 erros de console e screenshots gravados em `docs/screenshots/`. Suíte de 232 testes unitários aprovada com 100% de sucesso.

---

# ARK Router — Telemetria em Tempo Real Zero-Fork (`ARK-DIAG-005`), Otimização de Polling & Validação Física (`192.168.73.1`)

- **Data**: 02/12/2026
- **Objetivo**: Entregar painel dedicado sob demanda `Status -> Telemetria em Tempo Real` (`admin/status/ark-telemetry`) via leituras diretas `rpcd` (`/proc/*`, `/sys/*`, `iwinfo.assoclist`), otimizar o polling periódico existente para evitar gargalos quando a aba permanece aberta, gerar pacotes `.ipk`/`.apk` limpos no macOS e validar ao vivo no hardware `192.168.73.1`.
- **Etapas**:
  1. [x] Backend & ACLs: Fast-Path 30s para `lan-status`, cache 30s/`read -r` em `equipe-traffic-history`, campo `"path"` em `thermal_sensors` e rotas `rpcd` incluindo caminhos pós-`realpath()` (`/proc/*/net/{dev,arp}`, `/sys/devices/*/hwmon*/temp*_input`, `/sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq`, `/tmp/log/ark-doctor.log`).
  2. [x] Frontend & Otimização de Polling: Criados `telemetry.js` (`46.6 KB` minificado) e `telemetry.css` (`9.4 KB` minificado), adicionados atalhos diretos na barra lateral `PAINÉIS OPERACIONAIS`, faixa `SAÚDE DO ROTEADOR`, gaveta LuCI, botão de retorno `← ARK Router` e painel completo de Processos Ativos (`% CPU` delta real + `RAM RSS` + ordenação + busca via Fast-Path `/proc/[0-9]*/stat`); implementado polling em 2 camadas + backoff progressivo por inatividade (`3m -> 10s`, `15m -> 30s`) e limpeza de timers SPA em `src/modules/lifecycle.js` e `src/modules/render.js`.
  3. [x] Empacotamento Local Limpo (`v2.2.21-r1`): Corrigido `scripts/build-apk-mac.py` (`--xattrs=no`, diretórios `0755`, normalização ADB `root:root`) e gerados `.ipk` e `.apk` Lite/Full em `dist/sdk/`.
  4. [x] Validação Local, VM & Roteador Físico (`192.168.73.1`): Aprovada suíte local (`5/5`, `8/8` em `test_realtime_telemetry.py`), captura visual offline (`19` capturas, `--strict`), VM QEMU ARM64 (`24.10.1`) e instalação + E2E Playwright ida-e-volta + painel de processos com ACL real no `192.168.73.1` (`24` núcleos, `6` sensores `hwmon`, processos com `% CPU` + `RAM RSS` em `16.6 KB` JSON e `0` erros/negações RPC). Sem `git commit` ou `git push`.

