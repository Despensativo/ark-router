# Plano Mestre Unificado — ARK Smart RRM, Roaming 2.0 & Saneamento Multi-AP (`v2.2.37 → v2.3+`)

**Versão Base Auditada**: ARK Router `v2.2.37` ([VERSION](../VERSION))  
**Documentos Unificados**: `PROPOSTA_ARK_SMART_RRM.md` (Arquitetura RRM em 4 camadas) + `estudo_roaming_wifi_73_1_73_10.md` (Auditoria empírica em `192.168.73.1` Acer W6x e `192.168.73.10` Cudy WR3000 v1 + código C do `usteer@1d6524c6` e `hostapd`/`wpad`)  
**Status**: Documento Canônico de Arquitetura & Execução (catalogado em [`docs/README.md`](README.md) — Camada 2; Etapa 0 ativa em produção + Fases 0–4 implementadas e validadas em VM — Marco M1 pendente de aprovação)  
**Público-Alvo**: OpenWrt `mac80211` (21.02 / 24.10 / 25.12+), APs 16 MB SPI NOR (`cudy,wr3000-v1`), Wi-Fi 7 (`EHT320` / 6 GHz), Ultra-Lite (128 MB) e Qualcomm QSDK (`qcawificfg80211` / Acer Predator Connect T7)

> [!IMPORTANT]
> **Fonte Canônica do Repositório**: Este documento reside em `docs/ARK_SMART_RRM_AND_ROAMING_PLAN.md` e está catalogado em [`docs/README.md`](README.md) (Camada 2), atendendo à auditoria estrita de [`scripts/audit_docs.py`](../scripts/audit_docs.py).

---

## 1. Resumo Executivo & Diagnóstico Unificado (`v2.2.37` + Campo `73.1` / `73.10`)

### 1.1 Visão Arquitetural & Conflitos Resolvidos na Unificação

A fusão da proposta **ARK Smart RRM** com a auditoria ao vivo em `73.1` (Acer W6x, OpenWrt `25.12.6`, `wpad-mbedtls`) e `73.10` (Cudy WR3000 v1, OpenWrt `25.12.5`, `wpad-basic-mbedtls`, 16 MB Flash) revelou **6 pontos críticos** em que o desenho puramente teórico teria falhado em produção — todos já reconciliados neste documento único:

| # | Ponto de Conflito entre os 2 Documentos | Evidência Real em Código C / Produção (`73.1` / `73.10`) | Decisão Unificada Canônica |
|---|---|---|---|
| **C1** | **RRM propunha `usteer` com `assoc_steering='1'`, `load_balancing_threshold='4'`, `roam_scan_snr='-70'`, `load_kick_enabled='1'` (Denso)** | 4 bugs upstream comprovados em **`usteer@1d6524c6`**: (1) `sta.c:197-199` tem subtração invertida (`uint32_t` underflow) e `policy.c:241-248` omite `ret = true;` → bloqueio eterno Status 17; (2) `policy.c:89-115,219` rejeita 5 GHz porque 2.4 GHz chega +10..17 dB mais forte → deadlock 5G↔2.4G; (3) `600-ubus_support.patch` intercepta **802.11r FT Reassociation** com Status 17; (4) `policy.c:373-374` ignora `METHOD_NOT_FOUND` em `wpad-basic-mbedtls` e ignora `si->bss_transition`, gerando **17 kicks/55min no S23 (`73.10`)**, ping-pong de 26s no iPhone e 61% BTMs sem resposta no `73.1` (`18 TX / 7 RX`); (5) `policy.c:110-112` mantém `A && !A` em `has_better_load`. | **Desacoplamento limpo**: `usteer` fica com `roam_scan_snr='0'`, `roam_trigger_snr='0'`, `assoc_steering='0'`, `load_balancing_threshold='0'`, `load_kick_enabled='0'` (mantendo 802.11k NR, UDP sync `remote_info`/`get_clients`, `BSS-TM-Query` e `band_steering` suave 2.4G→5/6G sem kick). Sticky clients 5/6 GHz vão para **`ark-roam-rebind.uc` Sub-módulo 3** (peer-verificado + `ap_has_btm` + `si->btm`); balanceamento de carga vai para **`ark-rrmd.uc` Airtime-Weighted Soft BTM**. |
| **C2** | **RRM propunha `rrm_beacon_report='1'` em `mac80211` via `usteer`** | `usteer/local_node.c:865` já força `beacon_report=1` em RAM; `usteer/ubus.c:749` hardcoda Operating Classes US Table E-1 (`1`/`12`) em vez de Global E-4 (`81`/`115`/`128`), recebendo 101 frames vazios (`BSSID=00:..:00`) descartados em `local_node.c:228`, e `policy.c` nem lê `measurements`. | Manter **`rrm_beacon_report='0'` por padrão em UCI em todos os perfis `mac80211`** (preservando `'1'` só em QSDK). Telemetria 802.11k futura fica reservada para o próprio `ark-rrmd.uc` usando **Global Table E-4** (`mode=2` Beacon Table / `mode=0` Passive). |
| **C3** | **RRM definia Auto-TPC 2.4G `8–14 dBm EIRP` (`5–11 dBm` conduzido) + CHD apenas para clientes `"não-IoT < -78 dBm"` + Auto-TPC padrão no pareamento** | No `73.1` 2.4 GHz (`txpower=20 dBm`), `CAMERA-PORTA-GARAGEM` opera em **`-67 dBm`** com **`9,5–9,7% tx_failed`** e **0 visibilidade no `73.10`**; `TV-QUARTO` opera em `-60/-61 dBm`, MCS4 (`6,4–7% tx_failed`). Cortar potência para `11–15 dBm` derrubaria ambos. | **CHD Universal (inclui IoT isolado)** com veto por RSSI, `tx_failed >= 5%`, `retries >= 15%` e `MCS <= 4`, **precedência absoluta** sobre offset `-6 dB` e delta entre peers, passo `-2 dB` + auto-reversão. No *Satellite Wizard*: **preset estático seguro `17/20/23 dBm`** por padrão + **Auto-TPC opt-in assistido** via simulação com prévia CHD. |
| **C4** | **RRM assumia `Cudy WR3000 v1` (16 MB) com `wpad-mbedtls` + espaço para `+80 KB` de Smart RRM** | No `73.10` real, `luci-app-ark-router` puxa **~3,3 MB unpacked** de hard-deps de roteador (`mwan3`/`sqm`/`tc-full`/`upnp`/`nlbwmon`/`irqbalance`), sobrando só **`1316 KiB`** livres no `/overlay` (já houve **`ENOSPC`** em `/var/log/apk.log` ao extrair `overview.js` de `1,32 MB`), e o AP roda `wpad-basic-mbedtls` em `/rom`. | **Pré-requisito obrigatório na Fase 0 (`v2.2.38`)**: criar o 3º sabor oficial **`luci-app-ark-router-ap`** (sem hard-deps de roteador) + **Sysupgrade `25.12.6`** via ImageBuilder/Firmware Selector embutindo `wpad-mbedtls`, `usteer` e `bridger` na SquashFS `/rom` → eleva a folga real de `/overlay` para **`~2,7–3,0 MiB` livres**! |
| **C5** | **RRM dizia `ieee80211r='0'` em 2.4G e `wpa_group_rekey='0'` global** | Em `73.1` (`06:33–06:37`), `11r` só em 5G quebrou continuidade FT na descida `5G↔2.4G` do iPhone (`4x did not acknowledge`). Já `wifi.sh:887` (`L4-P0-48`) impõe `wpa_group_rekey='86400'`, enquanto 5/6 IoTs em `CASA_ARK` 2.4G têm `mfp=False`. | **Política por SSID**: `802.11r` simétrico (`2.4G + 5G`, `reassociation_deadline='20000'`) em SSIDs `psk2` mobile (`isolate='0'`), e `'0'` em SAE (`T-039`) e IoT (`isolate='1'`). `wpa_group_rekey='86400'` em redes modernas/5G/6G e `'0'` preservado em 2.4G IoT `isolate='1'`. |
| **C6** | **Bugs de produção ausentes do RRM original** | 4 falsos `OK` em `doctor.sh`, loop `334x`/`326` reloads `odhcpd` em `ark-ipv6-hygiene`, `17x kern.warn` `ethtool --show-eee eth1` no W6x, `log_size='64'` (só 55 min de log no `73.10`), resíduos `dhcp.lan` em AP (`dhcpv6='server'`, `/tmp/dhcp.leases`) e `leasetime='1h'` gerando `2.428` linhas DHCP. | Incorporados diretamente na **Etapa 0 (Produção)** e na **Fase 0 Unificada (`v2.2.38`)** antes da Fase 1 do Smart RRM. |

### 1.2 Matriz Diagnóstica Completa (`ARK v2.2.37` + Produção)

| Subsistema | Bugs & Lacunas Confirmados | Referências Exatas |
|---|---|---|
| **Canais Auto, 5G 160 MHz & 6G 320 MHz (`B1–B5, B8–B9`)** | `B1`: 6G `channels auto` fixa `37` e sobrescreve QSDK. `B2`: QSDK não grava `channel='auto'`. `B3`: `99-ark-router-wifi` grava `channel='auto'` em 6G `mac80211` (erro `mt76`). `B4`: `wifi_320=true` para todo `wifi_be=true`. `B5`: `wifi-width 160` deixa `acs_exclude_dfs`/`channels` sujos e ignora `doth=1`/ch `100`. `B8`: frontend sem `survey6`/`scan6` + typo `wirelessTopology` + `ch6Select` sem `callFreqList`. `B9`: `wifi_mlo_toggle` ignora QSDK `HT160`/`HT320`. | [`wifi.sh:84-159`](../root/usr/lib/ark/modules/wifi.sh#L84-L159), [`wifi.sh:1136-1137`](../root/usr/lib/ark/modules/wifi.sh#L1136-L1137), [`wifi.sh:1730-2045`](../root/usr/lib/ark/modules/wifi.sh#L1730-L2045), [`99-ark-router-wifi:194-210`](../root/etc/uci-defaults/99-ark-router-wifi#L194-L210), [`system_hardware_leds.sh:1758`](../root/usr/lib/ark/modules/system_hardware_leds.sh#L1758), [`helpers.js:1294-1359`](../src/core/helpers.js#L1294-L1359), [`lifecycle.js:418-423`](../src/modules/lifecycle.js#L418-L423), [`wifi.js:1207,1415-1463`](../src/modules/wifi.js#L1207) |
| **Cluster Mestre ↔ Satélites (`B6–B7`)** | `cluster_token` nunca gravado → HTTP 403 pós-180s (quebra sync `devices.sh`). `B6`: `ark-mesh-export` lê UCI (não `iwinfo`), colide `36`/`48` (mesmo bloco 80 MHz), quebra 802.11s em `auto` e omite 6G. `B7`: downgrade `EHT160 → HE80` e omite `EHT40*`. | [`ark-mesh-export:13-289,379`](../root/www/cgi-bin/ark-mesh-export#L13-L289), [`wifi.sh:2773-3440`](../root/usr/lib/ark/modules/wifi.sh#L2773-L3440), [`devices.sh:2087-2152`](../root/usr/lib/ark/modules/devices.sh#L2087-L2152) |
| **Roaming, `usteer` & `doctor.sh` (`P1–P4`)** | `P1`: `roaming.sh` exige `-68/-75` mesmo sem WNM (`wpad-basic-mbedtls`) e reverte tuning no `--fix`. `P2`: 4 falsos `OK` no `doctor.sh` (`Band Steering 802.11k/v` sem `wnm_capable`, `wpa_group_rekey=0` hardcoded, `wifi_user_disabled=1` checado antes dos rádios e nunca limpo em `wifi-mesh-satellite-apply`, e `dnsmasq operacional` em AP por `/tmp/dhcp.leases` residual). `P3`: `doctor.sh:2544` grava `rekey=0` vs `wifi.sh:887` (`86400`). `P4`: falta descoberta 6G FILS/RNR em `mac80211` e doc `WPAD_UPGRADE_AND_WIFI6_ROAMING.md` defasada. | [`roaming.sh:71-419`](../root/usr/lib/ark/roaming.sh#L71-L419), [`doctor.sh:979-1011,1962-1985,2231-2333,2534-2703`](../root/usr/lib/ark/modules/doctor.sh#L2231-L2333), [`wifi.sh:873-888,3120-3403`](../root/usr/lib/ark/modules/wifi.sh#L873-L888), [`ark-roam-rebind.uc:101-114,349-545`](../root/usr/lib/ark/ark-roam-rebind.uc#L101-L114) |
| **Potência TX & Auto-TPC** | 4 presets "Equilibrado" conflitantes (`15/20/23`, `17/24/24`, `16/auto`, pill UI sem 6G), zero Auto-TPC/CHD e `wifi reload` derrubando clientes. | [`wifi.sh:2053-2139,2719-2772,3340-3366,3695-3700`](../root/usr/lib/ark/modules/wifi.sh#L2053-L2139), [`wifi.js:138,1761-1931`](../src/modules/wifi.js#L1761-L1931) |
| **Infra, IPv6, EEE & Flash 16 MB (`P5–P8`)** | `P5`: `ark-ipv6-hygiene` (`334x`/`326` reloads `odhcpd` em 14h) não filtra PIOs expirados (`time <= now`) + `sleep 3; FORCE=1`. `P6`: `ethtool --show-eee eth1` gera `17x kern.warn` no W6x. `P7`: `dhcp.lan` AP mantém `dhcpv6='server'`/`dhcp_option` legados e `log_size='64'`. `P8`: `luci-app-ark-router` sem sabor `-ap` esgota flash 16 MB (`ENOSPC`). | [`common.sh:2028-2064`](../root/usr/lib/ark/common.sh#L2028-L2064), [`hw-tune.sh:1223-1232`](../root/usr/lib/ark/hw-tune.sh#L1223-L1232), [`Makefile:23-31`](../Makefile#L23-L31), [`build-apk-mac.py:14`](../scripts/build-apk-mac.py#L14) |

### 1.3 Justificativa da Arquitetura Híbrida (Ecossistema OpenWrt 2025–2026)

Não existe pacote comunitário leve para coordenação Multi-AP de canais + Auto-TPC em OpenWrt (`DAWN` tem dependências pesadas/`umdns` e heurísticas instáveis; `prplMesh` exige `>= 32–128 MB` flash e HAL prplOS; `TIP OpenWiFi` exige fork e nuvem). A arquitetura canônica ARK é **híbrida em 4 camadas**:
1. **`usteer` (`mac80211`) — escopo enxuto e livre de bugs**: sincronização UDP Multi-AP, 802.11k Neighbor Reports (`rrm_nr_set`), `BSS-TM-Query` e band-steering suave `2.4G → 5/6G` sem kick.
2. **`ark-rrmd.uc` (`ucode`, `~24–28 KB` flash, `< 2,5 MB` RAM, estado 100% em `/tmp/`)**: Controlador RRM Mestre + Agente Satélite (grafo Multi-AP, DSATUR+2-opt, CSA sem queda, Auto-TPC com CHD universal e Airtime-Weighted Soft BTM).
3. **`ark-roam-rebind.uc` (estendido com Sub-módulo 3)**: purga de zumbis `< 6s` (Sub-mód 1), rebind IoT 2.4 GHz (Sub-mód 2) e rede de segurança 5/6 GHz peer-verificada com checagem de `ap_has_btm` + `si->btm` + VoIP gate (Sub-mód 3).
4. **Fallback POSIX `/bin/sh` (`rrm.sh` + `crond` + `ark-cluster-api`)**: cobertura nativa para **Ultra-Lite (128 MB / OpenWrt 19.07–21.02)** e **Qualcomm QSDK (Acer T7)** mantendo `PKGARCH:=all`.

---

## 2. Etapa 0 — Estabilização Imediata em Produção (`73.1` e `73.10`, Somente UCI)

> [!TIP]
> **Por que rodar a Etapa 0 ANTES de mexer no código do repositório?** Ela resolve **hoje**, em 2 minutos, de forma 100% reversível via UCI e sem risco, todos os sintomas ativos observados nos logs (`17 kicks/55min` no S23, ping-pong de `26s` no iPhone, `465 BEACON-REQ`, `2.428` linhas DHCP e buffer de `55 min` no `73.10`) — enquanto a Fase 0 do código é desenvolvida e testada com calma.

| Alvo | Ação UCI / Operacional | Status | Efeito Real & Guarda |
|---|---|---|---|
| **`73.1` + `73.10`** | **`usteer`**: `roam_scan_snr='0'`, `roam_trigger_snr='0'`, `signal_diff_threshold='10'`, `roam_kick_delay='15000'`, `steer_reject_timeout='120000'`, `roam_trigger_interval='60000'`, `roam_scan_interval='10000'`, `roam_scan_timeout='60000'`, `roam_scan_tries='2'`, `band_steering_interval='120000'`, `band_steering_min_snr='-65'` *(manter `probe_steering='0'`, `assoc_steering='0'`, `min_connect_snr='0'`, `min_snr='0'`, `load_balancing_threshold='0'`, `load_kick_enabled='0'`)* | **GO** | Zera imediatamente os 17 kicks/55min do S23, o ping-pong de 26s do iPhone e o spam de `BEACON-REQ`, preservando 802.11k (`rrm_nr_list`), `ark-roam-rebind` e band-steering suave no `73.1`. **Guarda**: não clicar em *"Corrigir Tudo"* (`doctor --fix`) até o Marco M1 (`--auto` do cron é read-only e apenas exibirá `WARN` cosmético). |
| **`73.10`** | **MANTER** `wpad-basic-mbedtls` e **NÃO** gravar `bss_transition='1'` | **NO-GO** | Bloqueado até o sysupgrade do Marco M1 (`bss_transition=1` derruba `hostapd`; instalar `wpad-mbedtls` via `apk` arrisca `ENOSPC`). |
| **`73.1` + `73.10`** | **802.11r simétrico por SSID**: em `Casa_Ark_6G` 2.4 GHz (`pessoal_radio0` / `ark_clone_2g_2`) setar `ieee80211r='1'`, `ft_over_ds='0'`, `ft_psk_generate_local='1'`, `mobility_domain='a1b2'`, **`reassociation_deadline='20000'`**. Em `CASA_ARK` 5 GHz (`default_radio1`) remover opções `11r`. | **GO** | FT `< 50 ms` simétrico em `Casa_Ark_6G` (`2.4G↔5G` e `5G↔5G`), 4 `nas_identifier`/`r1_key_holder` únicos (`hostapd.uc:84,92`), `0 WARN` no `doctor.sh`, `CASA_ARK` (IoT) 100% sem `11r`. *(Log `nl80211: key addition failed` sob `phy1-ap0` é 100% benigno.)* |
| **`73.1`** | **`wpa_group_rekey`**: `'86400'` em `Casa_Ark_6G` (`pessoal_radio0/1`); **manter `'0'`** em `CASA_ARK` 2.4 GHz (`default_radio0`) | **GO** | Alinha rede mobile (`100% mfp=True`) ao `L4-P0-48` sem risco aos 5 IoTs `mfp=False` em `CASA_ARK` (`isolate='1'` já ativo). |
| **`73.1`** | `dhcp.lan.leasetime='12h'` + migrar ou remover 3 reservas estáticas obsoletas em `192.168.20.x` (`tv-gamer-43`, `TV-QUARTO-SAMSUNG`, `C-mera-Wi-Fi-Smart`) | **GO** | Corta `> 90%` do churn DHCP (`2.428 → ~200` linhas/14h); 100% compatível com fingerprint, controle parental e RA IPv6. |
| **`73.10`** | `system.@system[0].log_size='512'` + sanitizar `dhcp.lan` (`dhcpv6='disabled'`, `dhcpv4='disabled'`, remover `dhcp_option`/`dns` legados de `192.168.30.1`/`fd01:...`, remover `/tmp/dhcp.leases`) + limpeza tática `/overlay` (`apk del qrencode libqrencode`, remover `/overlay/upper/bin/ubus.real` e `equipe-traffic-history.csv`) | **GO** | `+448 KB` RAM máx. (`0 B` flash) para dias de histórico; elimina risco latente de `odhcpd` e falso `dnsmasq operacional`; recupera `~120 KB` táticos preservando `bridger`/`libbpf1`/`wgclient`. |
| **`73.1` + `73.10`** | **Tuning RF (`txpower` e `HE160 → HE80`)** | **ADIADO (Pós-M1)** | **Não** alterar potência na Etapa 0 (`CAMERA-PORTA-GARAGEM` `-67 dBm` / `9,7% tx_failed` sem peer). Testar isoladamente 48h após o Marco M1 (`5G 24→20/22 dBm`, `2.4G` conservador `20→17 dBm`). |

---

## 3. Destravamento de Flash 16 MB (`luci-app-ark-router-ap`) & Sysupgrade `25.12.6`

### 3.1 Orçamento Real JFFS2 Medido no `73.10` (`Cudy WR3000 v1`, 16 MB SPI NOR)

Medições exatas obtidas de `/lib/apk/db/installed` vs `/rom/lib/apk/db/installed` no `73.10`:
- **Estado atual (`OpenWrt 25.12.5`)**: `mtd5` firmware = `15.424 KiB` → `/rom` SquashFS = `5.120 KiB` + `/overlay` JFFS2 (`mtd8`) = `6.080 KiB`, dos quais **`4.764 KiB` (78%) estão ocupados** (`9.984 KiB` unpacked / `3.181 KiB` `.apk` gz; razão JFFS2 real `~48%` do unpacked) restando apenas **`1.316 KiB` livres** (já ocorreu `ENOSPC` em `apk.log`).
- **Peso do payload atual no `/overlay`**:
  - `luci-app-ark-router` (payload ARK): `5.176 KiB` unpacked (`1.367 KiB` `.apk` gz) ≈ **`~2,1–2,4 MiB` em JFFS2** (`overview.js` `1364 KB` + `i18n.en.js` `604 KB` + `i18n.es.js` `608 KB`).
  - Hard-deps de roteador de borda (100% inúteis em AP L2): `mwan3`+iptables/ipset (`~2.025 KB`), `sqm`/`tc-full`/`kmod-sched-*` (`~826 KB`), `miniupnpd`/`nlbwmon`/`irqbalance`/`kmod-tun` (`~517 KB`) = **`~3,3 MB` unpacked (`~1,8–2,1 MiB` em JFFS2)**.
- **Conta realista pós-Pilar 1 (`-ap`) + Pilar 2 (SquashFS `25.12.6`)**:
  1. Trocar `-wpad-basic-mbedtls wpad-mbedtls` (`+250–300 KiB` XZ) e embutir `usteer` + `bridger`/`libbpf1`/`libelf1`/`kmod-sched-*` + `wireguard-tools`/`luci-proto-wireguard` (`+350–450 KiB` XZ) na SquashFS `/rom` faz `/rom` crescer `~650–800 KiB`, reduzindo `mtd8` de `6.080 KiB` para **`~5,1–5,3 MiB`**.
  2. Instalando **`luci-app-ark-router-ap`** (`~2,3–2,6 MiB` em JFFS2 já incluindo configs e `+64–80 KB` do Smart RRM), a folga real final no `/overlay` sobe de `1,3 MiB` para **`~2,7–3,0 MiB` livres (~52–56% livre)** — mais que o dobro da margem atual, comportando `wpad-mbedtls`, upgrades do `overview.js` e todo o Smart RRM com segurança!

### 3.2 Desenho do 3º Sabor Oficial `luci-app-ark-router-ap` (Fase 0A)

- **`DEPENDS` enxuto** ([`Makefile`](../Makefile), [`scripts/build-apk-mac.py`](../scripts/build-apk-mac.py), [`scripts/build-ipk-mac.py`](../scripts/build-ipk-mac.py), [`scripts/build-apk-manual-wsl.sh`](../scripts/build-apk-manual-wsl.sh)):
  `+luci-base +rpcd +iwinfo +luci-app-package-manager +luci-app-attendedsysupgrade +attendedsysupgrade-common +owut +luci-app-uhttpd +luci-i18n-uhttpd-pt-br` — **sem** chamar `augment_qos_dependencies()` e sem `mwan3`/`sqm`/`tc-full`/`miniupnpd`/`nlbwmon`/`irqbalance`/`kmod-tun`.
- **Exclusão mútua tripla**: `CONFLICTS` em `Makefile`, `!pkg` + `provides:luci-app-ark-router-any=1` + `replaces` em `build-apk-mac.py`, `Conflicts`/`Replaces` em `build-ipk-mac.py`, `preinst` exigindo `>= 1500 KB` livres (vs `3500 KB` do Lite).
- **`postinst` enxuto para `-ap`**: não habilitar `ark-pppoe-early`, `ark-zerotier-ram` nem `ark-firewall-guard` em AP L2.
- **Inventário completo de pontos que assumiam apenas 2 sabores (`lite`/`full`)**:
  - `root/usr/lib/ark/modules/ezsetup.sh` (`ark_actual_profile`, `ark_installed_profile`, `ark_update_asset_name`, `ark_remove_opposite_profile`, `ark_install_package_file` `det_pkg`);
  - `scripts/install.sh` e `scripts/uninstall.sh`;
  - `scripts/build-apk-manual-wsl.sh` (chamado por `.github/workflows/build-packages.yml`);
  - `src/modules/system.js` (preservar perfil `ap` no auto-updater para jamais repuxar `mwan3`/`sqm`);
  - Testes & docs: `tests/test_onda1_pkg_ui.py`, `tests/test_onda3_contracts_p1.py`, `tests/test_qos_package_deps.py`, `tests/test_ap_package_flavor.py`, `docs/PACKAGE_PROFILES.md`, `docs/RELEASES.md`, `docs/INSTALL.md`, `docs/ARCHITECTURE.md`, `docs/hardware-budget.md`.

### 3.3 Sysupgrade `25.12.6` & Troca Segura `lite → ap` em JFFS2 16 MB no `73.10` (Marco M1)

- **Por que no Marco M1 (logo após Fase 0 `v2.2.38`) e não antes?** Evita reinstalar `2.2.37` inchado de `mwan3`/`sqm` após o sysupgrade — já sobe direto com **`luci-app-ark-router-ap` `v2.2.38`** + `bss_transition='1'` sob `roaming.sh`/`doctor.sh` corrigidos.
- **Guarda `/overlay` inteligente (`650 KiB` upgrade vs `1.500 KiB` fresh)**: quando `/usr/share/ark-router/VERSION` já existe (`73.10` tem `~1.356 KiB` livres com `luci-app-ark-router` instalado), `install.sh`, `Makefile` e os builders APK/IPK exigem `>= 650 KiB` livres (alinhado ao `ezsetup.sh`), mantendo `>= 1.500 KiB` para instalação limpa de `-ap` (`2.500/3.500 KiB` para `lite`).
- **Procedimento seguro de migração `lite → ap` em JFFS2 16 MB (preservando 100% da config UCI sem pico de `ENOSPC`)**:
  1. `mkdir -p /tmp/ark-m1-cfg && cp -af /etc/config/equipe_* /etc/config/qos_equipe /etc/config/starlink_telemetry /tmp/ark-m1-cfg/ 2>/dev/null || true`
  2. `apk del luci-app-ark-router` *(libera o payload antigo antes da extração na JFFS2)*
  3. `cp -af /tmp/ark-m1-cfg/* /etc/config/ 2>/dev/null || true`
  4. `apk add --allow-untrusted /tmp/luci-app-ark-router-ap.apk`
- **Armadilha de `owut`/ASU**: como `luci-app-ark-router` é pacote local (fora dos feeds OpenWrt), gerar a imagem `cudy_wr3000-v1` OpenWrt **`25.12.6`** via **Firmware Selector / ImageBuilder** com:
  `-wpad-basic-mbedtls wpad-mbedtls usteer bridger luci luci-ssl owut luci-app-attendedsysupgrade wireguard-tools luci-proto-wireguard`
  Validar `sha256sum` + `sysupgrade -T`, aplicar sysupgrade mantendo `/etc/config`, reinstalar `luci-app-ark-router-ap` `v2.2.38` pós-boot e ativar `bss_transition='1'` (`ark_hostapd_has_wnm()` e `ap_has_btm()` passam automaticamente a retornar verdadeiro!).

---

## 4. Camada 1 — Plano de Controle Mestre ↔ Sub-Roteadores (`ark-cluster`)

### 4.1 Correção do `cluster_token` & Autenticação `ARK-HMAC-SHA256`

1. **Segredo Persistente de 256 bits (`ark_cluster_commit_secret()` em `rrm.sh`)**:
   - Gerado de forma estritamente POSIX (`head -c 32 /dev/urandom | hexdump -ve '1/1 "%.2x"'`) no pareamento (`wifi-mesh-pair-open`), entregue **uma única vez** na resposta autenticada de `ark-mesh-export` (janela de 180s) e salvo em `equipe_dashboard.mesh.cluster_token` em ambos os nós.
   - Todo commit do pacote usa `uci commit equipe_dashboard && chmod 600 /etc/config/equipe_dashboard` (pois `uci commit` recria o arquivo com `0644`). Token **sempre mascarado** em logs, `doctor.sh` e payloads públicos.
   - **Migração sem refazer pareamento (`v2.2.37 → v2.2.38+`)**: botão de 1 clique **"Reconectar Cluster (180s)"** na UI para satélites já pareados sem `cluster_token`.
2. **API LAN Autenticada (`root/www/cgi-bin/ark-cluster-api`)**:
   - Roda sobre o `uhttpd` existente com as mesmas guardas de perímetro de `ark-mesh-export` (Host IP literal, FIB LAN/WG/ZT, bloqueio WAN/guest/`pppoe-*`/`fe80::` sem escopo).
   - **Whitelist de headers do `uhttpd`**: o `uhttpd` descarta `X-ARK-*`; **todos** os parâmetros trafegam no header whitelisted **`Authorization`**:
     - `GET /cgi-bin/ark-cluster-api?op=nonce` → `{"nonce":"<16-byte-hex>","ts":<epoch>}` (TTL 30s em `/tmp/ark-cluster-nonces/`, uso único).
     - Requisições autenticadas: `Authorization: ARK-HMAC-SHA256 node=<mac>,ts=<epoch>,nonce=<hex>,sig=<hex>` (`ts` ±60s ou `nonce` obrigatório sem NTP), onde `sig = HMAC-SHA256(cluster_token, METHOD|OP|NODE|TS|NONCE|SHA256(BODY))`.
   - **Criptografia 100% Portável (19.07–25.12 / Ultra-Lite / QSDK)**: RFC 2104 HMAC-SHA256 pura sobre BusyBox `sha256sum` + `awk` + `printf` octal `\NNN` POSIX (fast-path opcional via `openssl`), com comparação de digest em tempo constante (XOR sobre os 64 chars hex).
   - **Transporte Cliente Portável**: `curl` com fallback nativo `uclient-fetch --post-file=... --header="Authorization: ..."`. Sob `uhttpd.main.redirect_https='1'`, usa `/etc/ark-router/ark-router-ca.crt` ou tolera TLS autoassinado exclusivamente nos endpoints RRM (autenticidade/anti-replay já garantidos por HMAC; zero senhas Wi-Fi nesses payloads).
   - **Retrocompatibilidade**: `ark-mesh-export?action=leases` (`devices.sh:2087-2152`) aceita `ARK-HMAC-SHA256` e `Bearer <cluster_token>`, destravando o sync de leases DHCP.

### 4.2 Registro de Peers, Commit em 2 Fases & `rollback_sec` Adaptativo

- **Tabela persistente** `config cluster_peer 'sat_<mac>'` em `/etc/config/equipe_dashboard` (`node_id`, `hostname`, `ip`, `platform`, `backhaul_type`, `backhaul_band`, `has_ucode`, `paired_at`); estado volátil em RAM `/tmp/ark-cluster-peers.json` atualizado por `heartbeat` a cada **60s** (`< 1 KB`, 0 B Flash) e correlacionado com `ubus call usteer remote_info` sem tráfego HTTP extra.
- **Lock global & 2PC**: toda aplicação adquire **`/tmp/ark_mutation.lock`** (pausando `ark-roam-rebind.uc` durante a transição) e grava snapshot de rollback em `/tmp/ark-rrm-rollback.json`.

```mermaid
sequenceDiagram
    participant M as "Mestre (ark-rrmd.uc)"
    participant API as "Sub-Roteador (ark-cluster-api)"
    participant RF as "Sub-Roteador (hostapd / iw / UCI)"

    API->>M: "POST ?op=heartbeat (Authorization: ARK-HMAC-SHA256, 60s)"
    M->>API: "POST ?op=telemetry (survey, freqlist, txpowerlist, CHD)"
    API-->>M: "JSON Telemetria RF + BSSIDs + tx_failed/MCS"
    M->>M: "Grafo Wired/802.11s -> DSATUR+2-opt (<10ms) + Auto-TPC/CHD"
    M->>API: "POST ?op=plan_apply (plan_epoch, csa|reconf|reload, rollback_sec)"
    API->>RF: "Adquire /tmp/ark_mutation.lock + snapshot RAM"
    alt "Wired ou banda nao-backhaul, mesmo width, nao-DFS, mac80211 sem MLO"
        API->>RF: "ubus hostapd.IFACE switch_chan (bcn_count=5) + iw txpower + uci commit"
        RF-->>API: "CSA sem queda de clientes"
    else "Troca width, DFS, backhaul 802.11s, MLO ou QSDK"
        API->>RF: "uci commit + wifi reconf/reload + watchdog DFS (pausa em CAC)"
        RF-->>API: "Radio operacional (Channel != 0)"
    end
    API->>M: "POST ?op=plan_ack (cancela timer rollback; falha reverte snapshot)"
```

- **Ordem & Temporizadores**:
  1. **Cabeado (`wired`)**: aplica primeiro nos satélites escalonados de 3 em 3s, por último no Mestre.
  2. **Wireless `802.11s`**: `ubus switch_chan` falha com `-EBUSY` em multi-VIF AP+Mesh e não envia MCSA → no rádio de backhaul prioriza não-DFS (`36`/`149`) e usa **`plan_stage` sincronizado (`apply_in_sec=10`)** com teste de `ping` ao `master_ip` e rollback automático se isolado; nas bandas não-backhaul (2.4G/6G) CSA opera normalmente.
  3. **`rollback_sec` adaptativo**: **`60s`** (CSA/não-DFS), **`>= 90s`** (DFS 60s, sempre > watchdog 75s), **`100s`** (`plan_stage` 802.11s) — **pausando o contador** enquanto `logread` confirmar `DFS-CAC-START` em curso (65s FCC / 610s radar meteorológico ETSI).

---

## 5. Camada 2 — Smart Auto Channel 2.0 (2.4 / 5 / 6 GHz + 160/320 MHz + Multi-AP)

### 5.1 Realidade Regulatória 6 GHz (`Anatel Ato nº 10.400 / Acórdão nº 203`) & OpenWrt Issue #25019

- **Brasil (`country=BR`)**: em 12/08/2026 a Anatel restringiu o Wi-Fi 6 GHz à faixa **Lower 6 GHz (`5925–6425 MHz`)**, com adequação obrigatória em **01/03/2027**. O pool dinâmico intersepta sempre:
  $$\text{Pool}_{6\text{G}}(r) = \text{PSC}_{\text{valid}} \;\cap\; \text{Mask}_{\text{reg\_policy}}(\text{country}) \;\cap\; \text{LiveFreqs}\big(\texttt{iwinfo freqlist} \setminus \text{NO-IR}\big)$$
  - **BR (Anatel 2026) / EU (ETSI)**: `5925/5945–6425 MHz` → 6 blocos 80 MHz (PSCs `5, 21, 37, 53, 69, 85`), 3 blocos 160 MHz (centros `15, 47, 79`), **1 bloco 320 MHz** (`320-1` c=`31` [1–61] OU `320-2` c=`63` [33–93]).
  - **US (FCC)**: `5925–7125 MHz` → 14 blocos 80 MHz (PSCs `5..213`), 7 blocos 160 MHz, 3 blocos 320 MHz (`320-1` c=`31, 95, 159`).
  - Sempre injetar `list hostapd_options 'acs_exclude_6ghz_non_psc=1'` (`hostapd >= 2.11`).
- **Workaround OpenWrt Issue #25019 (`EHT320` `320-1` vs `320-2`)**:
  - Ancoragem padrão em **`320-1` (centro `31`, PSC `37` / `5` / `21` / `53`)**, evitando o bug do `wifi-scripts` que calcula `seg0=95` para PSC `69/85` em `BR/EU`.
  - Se `320-2` (centro `63`, PSC `69`) for explicitamente escolhido, injetar `eht_bw320_offset=2` e `eht_oper_centr_freq_seg0_idx=63`, com watchdog de fallback `320 → 160 → 80`.
  - **Fix `B4` (`wifi_320`)**: exigir banda 6 GHz presente + flag `320 MHz in the 6 GHz band` real em `iw list` (ou QSDK `wifi2 HT320`).
  - **Preamble Puncturing (Fase 4 opt-in, ver Seção 9.2)**: `list hostapd_options 'punct_acs_threshold=75'` (faixa `50..90`, abandonado `20` após auditoria de `acs.c`), apenas em `channel='auto'` com os 6 gates AND (`\[ PUNCT \]` + `EHT` + `5g`/`6g` `EHT80/160/320`, fora de QSDK) e com CSA `switch_chan` bloqueado em rádios `EHT*`/puncturing.

### 5.2 Política de Largura Multi-AP (6 GHz e 5 GHz — `DFS-FCC` vs `DFS-ETSI`)

- **6 GHz (BR/EU — Lower 6 GHz)**: 1 AP = `EHT320` (`320-1` PSC `37`); 2 APs = **Assimétrica `320 + 160`** (Mestre c=`31` PSC `37` + Satélite c=`79` PSC `69`, 0% overlap) **OU** **Simétrica `160 + 160`** (c=`15` PSC `5/21` + c=`79` PSC `69/85`, roaming mais equilibrado sem viés de scoring iOS); 3 APs = `3× EHT160` (`5, 37, 69`); 4–6 APs = `EHT80` (`5, 21, 37, 53, 69, 85`). Em **US (FCC)**: até 3 APs em `EHT320` (`37, 101, 165`), 4–7 APs em `EHT160`.
- **5 GHz**:
  - **Padrão Auto (Sem DFS)**: países com UNII-3 (`BR`/`US`) usam os 2 blocos não-DFS de 80 MHz (**`36`** + **`149`**, 0% overlap — já provado no `73.1`/`73.10`!). Países sem UNII-3 (`EU`/`DE`) corrigem o bug `36`/`48` de `ark-mesh-export` propondo DFS `52`/`100` (se habilitado) ou 40 MHz (`36`+`44`).
  - **160 MHz (`allow_dfs_160=1`, opt-in)**: em **`DFS-FCC` (`BR`/`US`)**, `ch 36` (`36–64`) + `ch 100` (`100–128`), ambos CAC 60s; em **`DFS-ETSI` (`EU`/`DE`/`UK`)**, `ch 100` 160 MHz invade radar meteorológico `120–128` (**CAC 600s / 10 min**), logo o plano 2-AP prefere Mestre `ch 36` (160 MHz, CAC 60s) + Satélite `ch 100` (**80 MHz**, `100–112`, CAC 60s).
  - **Guarda Zero-Wait DFS (`background_radar=1`)**: só habilitar se `RADAR_BACKGROUND` estiver em `iw list` e fora de kernels/drivers afetados pelo bug `mt76_connac_mcu_rdd_cmd`.
  - **Fixes `B5`/`B7`**: `wifi-width 160` limpa `acs_exclude_dfs`/`channels` e grava `ieee80211h='1'` + `doth='1'`; satélite preserva geração PHY (`EHT160 → EHT80`, `EHT40* → EHT20`).

### 5.3 Grafo Multi-AP, Custo Físico, Histerese & CSA Sem Queda

- **Topologia**: APs cabeados recebem aresta de anti-afinidade ($w_{\text{own}} = 4{,}0$, RSSI virtual de desempate `-85 dBm`); enlaces `802.11s` colapsam em super-nó travado na banda backhaul (bandas não-backhaul divergem livremente).
- **Função de custo linear (mW) + utilização externa**:
  $$U_{\text{ext}}(i, c) = \frac{\max(0,\; \Delta t_{\text{busy}} - \Delta t_{\text{tx}})}{\max(1,\; \Delta t_{\text{active}} - \Delta t_{\text{tx}})}, \quad C_{\text{dB}}(i, c) = 10\log_{10}(1 + I_{\text{lin}}(i, c)) + 25\cdot U_{\text{ext}}(i, c) + \max(0, N_i(c)+95) + P_{\text{reg}}(c)$$
  com pool 2.4 GHz restrito a `{1, 6, 11}` (20 MHz em Multi-AP) e solver **DSATUR + 2-opt** (`< 10 ms` em `ucode` para $N \le 16$).
- **Histerese & Execução**: exige ganho $\ge 10\text{ dB}$ (2.4G) / $\ge 15\text{ dB}$ (5/6G) ou $\ge 10\%$ global (ou resolução de colisão própria) + cooldown **24h**; janela silenciosa `03:00` com gate `< 2 Mbps` (adiamento até `05:00`, nunca `iw scan ap-force` periódico de dia); **CSA sem queda** (`ubus hostapd.<if> switch_chan`, `bcn_count=5`, validando `eht`/`punct` via `ubus -v list`, seguido de `uci commit` sem `wifi reload`) apenas em Wired/não-backhaul, mesmo width e não-DFS.

---

## 6. Camada 3 — Auto-TPC com CHD Universal IoT-Aware

### 6.1 Pathloss Recíproco, Rank Adaptativo & PSD 6 GHz LPI

Para evitar o erro do UniFi (`Auto=Max`, criando assimetria de 12–15 dB contra celulares) e do Cisco TPC v1 (exigir 3 vizinhos):
- **Pathloss físico recíproco** (converge em 1 passo sem oscilar):
  $$PL_{ab} = \frac{(EIRP_a - \text{RSSI}_{b \leftarrow a}) + (EIRP_b - \text{RSSI}_{a \leftarrow b})}{2}$$
- **Rank adaptativo**: $N=1$ (Solo: limites de simetria); $m=1$ (2 APs: $PL_{(1)}$); $m=2$ (3 APs: média $PL_{(1)}, PL_{(2)}$); $m \ge 3$ ($PL_{(3)}$).
- **Alvo EIRP**: $EIRP_{\text{target}}(a) = \text{clamp}(T_{\text{overlap}}(b) + PL_{\text{eff}}(a),\; EIRP_{\min},\; EIRP_{\max})$, com $T_{\text{overlap}} = -67\text{ dBm}$ (5/6G) e $-70\text{ dBm}$ (2.4G).
- **Escalonamento PSD 6 GHz LPI**: $EIRP_{\max,\text{LPI}} = \min(EIRP_{\text{cap}}, \text{PSD}_{\max} + 10\log_{10}(\text{BW}_{\text{MHz}}))$ → **FCC/Anatel BR** (`5 dBm/MHz`, cap `30 dBm`): `18 / 21 / 24 / 27 / 30 dBm` em `20 / 40 / 80 / 160 / 320 MHz`; **ETSI EU** (`10 dBm/MHz`, cap `23 dBm`): teto `23 dBm` em todas as larguras.

### 6.2 Veto CHD Universal (IoT-Aware) — Precedência Absoluta

> [!WARNING]
> **Correção crítica vinda da rede real (`73.1`)**: `CAMERA-PORTA-GARAGEM` (`-67 dBm`, `9,7% tx_failed`, MCS4, sem visibilidade no `73.10`) e `TV-QUARTO` (`-61 dBm`, `6,4% tx_failed`, MCS4) provaram que excluir IoT do CHD quebra dispositivos estacionários de borda.

1. **Classificação Universal**: **qualquer** cliente associado (IoT ou mobile) que nenhum outro AP da frota escute em `>= -72 dBm` é tratado como **STA Isolada de Borda**.
2. **Veto de Redução de Potência** (basta 1 STA Isolada violar qualquer critério):
   - **RSSI**: `signal_avg < -75 dBm` (qualquer banda) **OU** `signal_avg - step_db < -72 dBm` (5/6G) **OU** `signal_avg - step_db < -70 dBm` se `tx_failed >= 5%` ou `MCS <= 4`;
   - **Qualidade de enlace**: `tx_failed / tx_packets >= 5%` (em janela `delta_tx >= 50` pkts) **OU** `tx_retries / tx_packets >= 15%` **OU** `tx_bitrate <= 19,5 Mbps` (2.4G HT20) / `<= 144 Mbps` (5G 80 MHz) sob tráfego ativo.
3. **Precedência Absoluta**: o veto CHD **prevalece** sobre o offset `-6 dB` (2.4G vs 5G) **e** sobre a regra de delta máximo `<= 6 dB` entre peers na mesma banda.
4. **Passo Seguro, Auto-Reversão & Boost**:
   - Em 2.4 GHz com STA isolada, passo de redução limitado a **`-2 dB`/ciclo** (vs `±3 dB` padrão); se `tx_failed` subir `>= +3 p.p.` ou entrar em zona de veto nos 15 min seguintes, **reverte `+2 dB` automaticamente** e trava o piso daquele rádio.
   - **Boost (`+3 dB` até `EIRP_max`)**: se STA isolada ficar `< -78 dBm` (ou `< -74 dBm` com `tx_failed >= 10%`) por `> 60s` sem peer `>= -72 dBm`.
   - **Piso Mesh 802.11s**: nunca reduzir se o enlace mesh cair abaixo de `-65 dBm`.
5. **Conversão Conduzida, Issue #22855 & Throttle de Flash**:
   - $P_{\text{conducted}} = \text{clamp}(\text{round}(EIRP_{\text{target}} - G_{\text{ant}}),\; \mathbf{1},\; P_{\text{txpowerlist\_max}})$ — **jamais gravar `txpower='0'`** (OpenWrt Issue #22855 trata `0` como falsy e reverte para `auto`/máximo!).
   - Aplicação ao vivo sem queda via `iw dev <if> set txpower fixed $((dBm * 100))` (mBm) e persistência em `/etc/config/wireless` com **throttle de Flash `>= 6h`** (ou janela `03:00` / ação manual), preservando `saved_txpower_{2g,5g,6g}` com sentinela `__unset__`.

### 6.3 Faixas Revisadas & Unificação dos 4 Presets Estáticos Conflitantes (`ark_wifi_txpower_profile`)

| Banda | Auto-TPC Multi-AP **sem** STA isolada (Cond. / EIRP*) | Auto-TPC Multi-AP **com** STA isolada (Cond. / EIRP*) | Solo 1 AP (Cond. / EIRP*) | Preset Estático **`balanced`** *(Padrão Satellite Wizard)* | Preset `low` (Cond.) |
|---|---|---|---|---|---|
| **2.4 GHz** | `8–14 dBm` (`11–17 EIRP`) | **`14–20 dBm`** (`17–23 EIRP`) | `14–20 dBm` (`17–23 EIRP`) | **`17 dBm`** *(offset `-3 dB` conservador sem CHD)* | `12 dBm` |
| **5 GHz** | `14–20 dBm` (`17–23 EIRP`) | `16–22 dBm` (`19–25 EIRP`) | `17–23 dBm` (`20–26 EIRP`) | **`20 dBm`** | `16 dBm` |
| **6 GHz (LPI)** | `15–min(21,LPI-G)` | `17–min(23,LPI-G)` | `18–min(24,LPI-G)` | **`23 dBm`** *(clamp LPI/BW)* | `18 dBm` |

*\*Ganho típico `G_ant = 3 dBi`, clamp ao `iwinfo txpowerlist`, piso `>= 1 dBm`. Enquanto o preset estático `balanced` usa offset seguro `-3 dB` (`17/20/23`), o Auto-TPC busca `-6 dB` (`14/20`) subordinado à precedência absoluta do veto CHD.*

---

## 7. Camada 4 — Roaming 2.0, Perfis Unificados & Compatibilidade QSDK / Ultra-Lite

### 7.1 Escada de Roaming Desacoplada (Sem Bugs do `usteer@1d6524c6`)

```mermaid
flowchart TD
    A["Cliente associado na frota ARK"] --> B["Camada Base (usteer): 802.11k rrm_nr_list + UDP sync + BSS-TM-Query + Band Steering suave 2.4G->5/6G (sem kick)"]
    B --> C{"Carga local > 65% por >= 30s e >= 3 STAs?"}
    C -- "Sim + ap_has_btm e si.btm" --> D["ark-rrmd.uc: Airtime-Weighted Soft BTM (disassoc_imminent=0, zero queda)"]
    B --> E{"Cliente 5/6G preso < -82 dBm por 9s?"}
    E -- "Sim" --> F{"Peer ARK escuta >= -72 dBm (delta >= 10 dB) e sem VoIP?"}
    F -- "Nao (isolado na borda)" --> G["NUNCA desconectar (protege IoT e borda)"]
    F -- "Sim (peer verificado)" --> H["ark-roam-rebind.uc Sub-mod 3: Firm BTM (se ap_has_btm && si.btm) -> del_client(ban 5s) + quarentena 24h"]
    B --> I["Sub-mod 1 (Zumbis <6s todas bandas) + Sub-mod 2 (IoT 2.4G 8 portoes)"]
```

- **Airtime-Weighted Soft BTM (`ark-rrmd.uc`)**: substitui integralmente `assoc_steering`/`load_balancing_threshold`/`load_kick_enabled` (todos quebrados em `usteer@1d6524c6`). Usa $\text{Score}(\text{AP}_j) = \text{RSSI}_j - 0{,}25 \cdot \max(0, U_{\text{busy},j}(\%) - 40)$, atua somente em clientes `ap_has_btm() && si->btm`, preserva 802.11r FT e nunca gera deadlock 5G↔2.4G.
- **Invariantes preservados**: `T-039` (`ieee80211r='0'` em `sae`/`sae-mixed`/`owe`/`none`/QSDK), `AL-ARK-004` (`local_mode=1` não lista SSID banda-única em `usteer.ssid_list`), `ipv6='0'`, `wnm_sleep_mode` removido, `disassoc_low_ack='0'`, valores negativos em dBm no `usteer`, e descoberta 6 GHz em `mac80211` (`fils_discovery_max_interval='20'`, `unsol_bcast_probe_resp_interval='20'`, `rnr='1'`).

### 7.2 Tabela Definitiva dos 3 Perfis Unificados (`equipe_dashboard.roaming.profile`, Multi-AP `local_mode='0'`)

| Parâmetro / Componente | **1. Conservador** *(IoT Seguro / Fallback `wpad-basic`)* | **2. Residencial Equilibrado** *(Padrão)* | **3. Denso / Escritório** *(Airtime & Proativo)* | Observação Técnica |
|---|---|---|---|---|
| **Guarda `!ark_hostapd_has_wnm`** | Forçado auto | **Força `0/0` no `usteer` + omite `bss_transition`** | **Força `0/0` no `usteer` + omite `bss_transition`** | Impede crash `hostapd` e loop de kicks |
| `usteer` `roam_scan_snr` / `roam_trigger_snr` | `'0'` / `'0'` | **`'0'` / `'0'`** | **`'0'` / `'0'`** *(sticky via Sub-mód 3)* | Evita `policy.c:426`, `policy.c:373` (sleep/`btm=0`) e spam E-1 |
| `usteer` `signal_diff_threshold` | `'10'` | **`'10'`** | `'8'` | Histerese anti-ping-pong |
| `usteer` `roam_kick_delay` / `steer_reject_timeout` | `'15000'` / `'120000'` | **`'15000'` / `'120000'`** | `'15000'` / `'90000'` | **NUNCA `'0'`** (kick imediato em 1s!) |
| `usteer` `roam_trigger_interval` / `roam_scan_interval` | `'60000'` / `'10000'` | **`'60000'` / `'10000'`** | `'45000'` / `'10000'` | Proteção se roam ativo for usado em debug |
| `usteer` `roam_scan_timeout` / `roam_scan_tries` | `'60000'` / `'2'` | **`'60000'` / `'2'`** | `'60000'` / `'2'` | Cooldown de 60s |
| `usteer` `band_steering_interval` / `band_steering_min_snr` | `'0'` / `'-65'` | **`'120000'` / `'-65'`** *(suave, sem kick)* | **`'90000'` / `'-65'`** *(suave, sem kick)* | **Nunca** setar `min_snr='0'` (vira `noise+0`) |
| `usteer` `assoc_steering` / `probe_steering` / `load_*` / `min_*` | Todos `'0'` | **Todos `'0'`** | **Todos `'0'`** | Bloqueado até correção upstream em `usteer` |
| `hostapd` `rrm_neighbor_report` / `rrm_beacon_report` | `'1'` / **`'0'`** | `'1'` / **`'0'`** | `'1'` / **`'0'`** *(E-4 futuro no `ark-rrmd`)* | 802.11k NR sempre ON; `rnr='1'`; 6G FILS `20` |
| `hostapd` `bss_transition` | `'1'` *(se WNM)* | **`'1'` *(se WNM)*** | **`'1'` *(se WNM)*** | Guardado por `ark_hostapd_has_wnm()` |
| `hostapd` `ieee80211r` (`psk2` apenas; `T-039` OFF em SAE) | `'0'` em tudo | **Simétrico por SSID**: `'1'` (`2.4G+5G`) em `isolate='0'` com mesmo `mobility_domain` + **`reassociation_deadline='20000'`**, `'0'` em `isolate='1'` | Idem Residencial | Elimina fallback 4-way `5G↔2.4G` sem tocar IoT |
| `hostapd` `wpa_group_rekey` | `'0'` (2.4G `isolate='1'`) / `'86400'` (resto) | **`'86400'`** (`isolate='0'`/5G/6G); **`'0'`** (2.4G `isolate='1'`) | **`'86400'`** (todas) | Alinha `L4-P0-48` + protege IoTs `mfp=False` |
| **`ark-roam-rebind.uc` Sub-mód 3** *(sticky 5/6G)* | Desligado *(Sub-mód 1+2)* | **Ativo**: `< -82 dBm` (9s), peer `>= -72 dBm` ($\Delta \ge 10\text{ dB}$), VoIP gate, Firm BTM → `del_client` + quarentena 24h | **Ativo**: `< -78 dBm` (9s), peer `>= -70 dBm` ($\Delta \ge 8\text{ dB}$), VoIP gate, Firm BTM → `del_client` + quarentena 24h | Peer-verificado; zero queda em borda isolada |
| **`ark-rrmd.uc` Airtime Soft BTM** | Desligado | **Ativo (`U_busy > 65%`, `>= 30s`, `>= 3 STAs`, `ap_has_btm && si->btm`, `disassociation_imminent=0`)** | **Ativo (`U_busy > 55%`, `>= 20s`, `>= 3 STAs`, `ap_has_btm && si->btm`, `disassociation_imminent=0`)** | Balanceamento real sem quebrar 802.11r nem IoT |

### 7.3 Matriz de Compatibilidade: QSDK (Acer T7), Ultra-Lite (128 MB) & APs 16 MB

| Perfil de Hardware | Exemplos / SO | Motor RRM | Roaming & Balanceamento | CSA | Auto-TPC | 6 GHz / 320 MHz |
|---|---|---|---|---|---|---|
| **Ultra-Lite** *(128 MB / 16 MB, sem `ucode`)* | DGL-5500, Archer C7 *(19.07–21.02, `fw3`, `wpad-basic`)* | POSIX `rrm.sh` + `crond` + CGI *(0 MB residente)* | 802.11k básico; sem 11v (`wpad-basic`) | Fallback `wifi reload` | `iw set txpower` + UCI | N/A |
| **AP 16 MB Balanced** *(256 MB / 16 MB)* | **Cudy WR3000 v1** *(25.12.6, `fw4`, `ucode`, **`-ap`** + `wpad-mbedtls` em `/rom`)* | **`ark-rrmd.uc`** (`< 2,5 MB` RAM) | `usteer` (0/0) + `ark-roam-rebind.uc` (3 sub-mód) + Airtime BTM | Sim (`switch_chan` não-DFS) | Sim (live `iw` mBm + CHD) | 5 GHz até 160 MHz |
| **High-Perf / Wi-Fi 7** *(512 MB+)* | **Acer W6x**, BPI-R4, x86_64 *(25.12.6, `-full`)* | **`ark-rrmd.uc`** completo | Completo + FILS/RNR 6 GHz | Sim (guardado em MLO) | Sim (+ PSD LPI 6 GHz) | `EHT320` `320-1`/`320-2` + Anatel/ETSI/FCC |
| **Qualcomm QSDK** *(Vendor BSP)* | **Acer Predator T7** *(IPQ5332+QCN9224, 19.07 QSDK)* | POSIX `rrm.sh` + `crond` *(guarda 95s `ark_qca_coldboot_busy`)* | Nativo `qca-hostapd-11be` (`rrm_beacon_report=1`, `bss_transition=1`, FILS/RNR; **zero** `usteer`/`wpad-mbedtls`/`11r`) | `hostapd_cli` / `wifi reload` | `iwconfig`/`cfg80211tool` + UCI | `HT320` + PSC + **DNR-05** (`<= 1` VAP/rádio MLO) |

---

## 8. Sequência Única Ótima, Governança de Código (`< 4.000 L`) & Decisões Aprovadas

### 8.1 Sequência Mestre de Execução (Zero Retrabalho, Zero Dependência Circular)

```mermaid
flowchart LR
    E0["Etapa 0: Producao UCI<br/>73.1 + 73.10 (Hoje)"] --> F0["Fase 0 (v2.2.38):<br/>Sabor -ap + B1-B9 + Bugs<br/>doctor/IPv6/EEE + rrm.sh"]
    F0 --> M1["Marco M1: Rollout v2.2.38<br/>+ Sysupgrade 25.12.6 wpad-mbedtls<br/>+ 48h + RF opcional"]
    M1 --> F1["Fase 1: ark-cluster<br/>+ Smart Auto Channel 2.0"]
    F1 --> F2["Fase 2: Auto-TPC (CHD IoT)<br/>+ Live CSA + QSDK"]
    F2 --> F3["Fase 3: Sub-mod 3 + Airtime BTM<br/>+ Painel RF LuCI (rrm.js)"]
    F3 --> F4["Fase 4 (Opt-In):<br/>FT-SAE + Puncturing + AFC"]
```

| Ordem | Etapa / Fase | Escopo Técnico Exato | Verificação Obrigatória (*Zero Falso Positivo*) |
|---|---|---|---|
| **1** | **Etapa 0 — Produção Imediata (`73.1` + `73.10`)** | Somente UCI (Seção 2): zera 17 kicks S23, ping-pong 26s iPhone, churn DHCP (`1h→12h`), `log_size=512`, limpeza `dhcp.lan` AP e `802.11r` simétrico em `Casa_Ark_6G`. *(Sem alterar código ainda; sem `bss_transition` no `73.10`.)* | Validar `logread` 24h (`0` kicks S23, `0` BEACON-REQ spam), `ubus call hostapd.* rrm_nr_list`, `ark-roam-rebind` ativo e 100% clientes conectados. |
| **2** | **Fase 0 Unificada — Saneamento, Base de Perfis & Sabor `-ap` (`v2.2.38`)** | **0A**: Sabor `luci-app-ark-router-ap` (`Makefile`, `build-apk-mac.py`, `build-ipk-mac.py`, `build-apk-manual-wsl.sh`, `install.sh`, `uninstall.sh`, `ezsetup.sh`, `system.js`, testes, docs).<br>**0B**: Criar **`rrm.sh`** já aqui (extraindo `ark_wifi_txpower_profile()`, `ark_cluster_commit_secret()` + `chmod 600` e pool 6G PSC para aliviar `wifi.sh`!); estruturar `roaming.sh` com os 3 perfis + guarda `!ark_hostapd_has_wnm` + `ark_roaming_expected_beacon_report()` + `11r` simétrico por SSID + `rekey` `86400`/`0`; corrigir os **4 falsos OK** em `doctor.sh`; corrigir `B1–B9` (`wifi.sh`, `99-ark-router-wifi`, `system_hardware_leds.sh`, `ark-mesh-export`, `devices.sh`, `helpers.js`, `lifecycle.js`, `wifi.js`) + sanitização completa de `dhcp.lan` e `log_size=512` em `wifi-mesh-satellite-apply`/`network_ipv6_mwan.sh`; atualizar `WPAD_UPGRADE_AND_WIFI6_ROAMING.md`.<br>**0C**: Corrigir loop `ark-ipv6-hygiene` (`common.sh:2028-2064` filtrando `time <= now` + assinatura `/tmp/ark-ipv6-stale-pios.sig` + sem `sleep 3; FORCE=1` redundante) e skip `ethtool --show-eee eth1` no W6x (`hw-tune.sh:1223`). | `shellcheck -s sh`; `audit_state_preservation.py --strict`; `audit_docs.py` (`< 4000 L` em todos os módulos); `build_frontend_bundle.py` + `build_minified_assets.py` (`AL-ARK-031`); `bash tests/run_local_tests.sh`; `sh scripts/offline-review.sh --full --with-tests`; `visual_capture.py --mode offline --strict` (Desktop + Mobile); validação em VM UTM (`mac_vm.sh start legacy`). |
| **3** | **Marco M1 — Rollout `v2.2.38` + Sysupgrade `25.12.6`/`wpad-mbedtls` no `73.10` + 48h & RF Opcional** | `73.1`: instalar `luci-app-ark-router-full` `v2.2.38` (`0 WARN` no doctor, `0` loop IPv6/EEE).<br>`73.10`: sysupgrade `25.12.6` customizado (`wpad-mbedtls` + `usteer` + `bridger` na SquashFS, `sha256sum` + `sysupgrade -T`) → instalar **`luci-app-ark-router-ap` `v2.2.38`** (`~2,7–3,0 MiB` livres!) → habilitar `bss_transition='1'` (802.11v real + `ap_has_btm()=true`).<br>**Após 48h estáveis**: teste empírico opcional de RF (`5G txpower 24→20/22`, `2.4G` conservador `20→17` monitorando `CAMERA-PORTA-GARAGEM`/`TV-QUARTO`, e escolha `HE160` vs `HE80` no `73.1`). | Confirmar `0 WARN` no `ark-doctor` dos 2 nós, `ubus -v list hostapd.phy1-ap1` exibindo `bss_transition_request` no `73.10`, `/overlay` `>= 2,5 MiB` livres e `0` quedas em 48h. |
| **4** | **Fase 1 — `ark-cluster` + Smart Auto Channel 2.0 (MVP Multi-AP)** | Criar `ark-cluster-api`, `ark-rrmd.uc`, `/etc/init.d/ark-rrmd`, expandir `rrm.sh` e dispatch `rrm-*\|cluster-*` em `equipe-dashboard-control` (HMAC-SHA256 POSIX em `Authorization`, peers, grafo Wired vs 802.11s super-nó, DSATUR+2-opt, 6G Anatel 10.400 + Issue #25019, rollback adaptativo com pausa em CAC e janela `03:00`). | Testes unitários determinísticos do solver `ucode` (1..4 APs Wired/802.11s, BR/EU/US) + vetores RFC 2104 HMAC-SHA256 em BusyBox `ash`/`awk` + teste segurança (WAN/replay/`chmod 600`) + VM UTM com `redirect_https='1'`. |
| **5** | **Fase 2 — Auto-TPC (CHD IoT-Aware) + Live CSA + Agente QSDK** | Implementar Pathloss recíproco, rank adaptativo, PSD 6G LPI, veto CHD universal com precedência absoluta + passo `-2 dB`/auto-reversão, Issue #22855 (`txpower >= 1`), `iw set txpower` mBm com throttle Flash `>= 6h`, `ubus switch_chan` (Wired/não-backhaul) e agente POSIX QSDK (`ark_qca_coldboot_busy`). | Testes unitários Auto-TPC/CHD (simulando `CAMERA-PORTA-GARAGEM` / `TV-QUARTO`, offset, piso mesh `-65 dBm`, PSD BR vs ETSI) + `audit_state_preservation.py --strict` + teste físico autorizado com `ping` contínuo (0 perdas em CSA/TX). |
| **6** | **Fase 3 — Roaming 2.0 (Sub-mód 3 + Airtime BTM) & Painel RF LuCI (`src/modules/rrm.js`)** | Adicionar Sub-mód 3 em `ark-roam-rebind.uc`, Airtime-Weighted Soft BTM em `ark-rrmd.uc`, criar `src/modules/rrm.js` (Cartão "Smart RRM & Multi-AP" + Modal "Simular Otimização / Mapa de RF", ACL `rpcd` para `/tmp/ark-cluster-peers.json` e `/tmp/ark-rrm-state.json`, i18n triplo `pt-BR`/`en`/`es`, gancho `< 15 L` em `render.js`/`wifi.js`). *(`roaming.sh` e `doctor.sh` já estarão prontos desde a Fase 0!)* | `build_frontend_bundle.py` + `build_minified_assets.py` + `offline-review.sh --full --with-tests` + `visual_capture.py --mode offline --strict` (Desktop 1440×900 + Mobile 390×844) + teste de caminhada físico autorizado (iOS/Android/IoT + `iperf3`). |
| **7** | **Fase 4 — Opt-In Avançado (Seção 9)** | **100% opt-in (default `'0'`, 0 B RAM em repouso)**: `rrm_adv.sh` (`0644`) + `ark-rrmd-11k.uc` (`0755`, lazy-loaded) + `rrm_adv.js` — FT-SAE centralizado (8 portões, chave 64-hex, `nasid`, `r0kh`/`r1kh` explícitos, `T-039` preservado), Preamble Puncturing (`punct_acs_threshold=75`, 6 portões `\[ PUNCT \]`, bloqueio CSA em `EHT*`), coleta 802.11k Tabela E-4 (`20 MHz`, `ub.subscriber`, `mode=2` primeiro) e AFC Readiness (5 portões, 4 estados honestos, zero `afc_request_id`, fallback LPI obrigatório, BR CP 41/42). | `shellcheck -s sh`; `audit_state_preservation.py --strict` (`saved_*` / `__unset__`); `audit_docs.py --strict`; testes unitários dedicados (FT-SAE 8 portões, Puncturing `75` vs `20`, 11k E-4, AFC 4 estados + watchdog LPI) + empacotamento 3 sabores sem `afcd`/`libcurl` em `DEPENDS`. |

### 8.2 Governança de Tamanho de Arquivos (Hard Gate `< 4.000` Linhas — `audit_docs.py`)

| Arquivo | Linhas Base (`v2.2.37`) | Folga `< 4.000` | Regra Obrigatória de Contenção |
|---|---:|---:|---|
| `root/usr/lib/ark/modules/wifi.sh` | **3.965** | **35** | **CRÍTICO**: extrair presets TX + `cluster_token` + 6G PSC para `rrm.sh` **antes** de qualquer patch → alvo **`<= 3.880 L`** |
| `root/usr/lib/ark/common.sh` | **3.928** | **72** | **ALTO**: somente patch cirúrgico `ark_ipv6_prefix_hygiene` (`~+15 L`); zero código RRM/cluster aqui |
| `src/modules/wifi.js` | **3.897** | **103** | **ALTO**: somente patch `B8` (`~+30 L → ~3.927 L`); **100%** da UI RRM/perfis nasce em `src/modules/rrm.js` |
| `root/usr/lib/ark/modules/doctor.sh` | **3.777** | **223** | **MODERADO**: 4 fixes (`~+35 L`), delegando perfis a `roaming.sh` (`498 L`) |
| Novos módulos (`rrm.sh`, `ark-rrmd.uc`, `ark-cluster-api`, `ark-rrmd`, `rrm.js`) | `0` | `4.000` | Footprint total novo: **`~64–80 KB` unpacked** (`PKGARCH:=all`, orçamento Lite `< 150 KB` aprovado com ~50% de folga) |

### 8.3 Decisões Arquiteturais Consolidadas (`D1–D6`)

1. **(D1) 6 GHz Brasil (`country=BR`)**: Adotar **Lower 6 GHz (`5925–6425 MHz`, PSCs `5–85`)** conforme Anatel Ato nº 10.400/2026 (obrigatório em mar/2027), com override avançado oculto antes do prazo.
2. **(D2) 6 GHz com 2 APs Cabeados (BR/EU)**: Padrão **Assimétrico `320 + 160 MHz`** (pico máximo no Mestre) oferecendo **Simétrico `160 + 160 MHz`** em 1 clique para roaming mais equilibrado (sem viés de scoring iOS).
3. **(D3) `rrm_beacon_report` em `mac80211`**: Manter **`'0'` por padrão em todos os perfis `mac80211`** (evitando o bug Table E-1 do `usteer`), reservando coleta 802.11k própria com Global Table E-4 para o `ark-rrmd.uc` na Fase 4.
4. **(D4) Potência TX Padrão no *Satellite Wizard***: Adotar o **preset estático seguro `17/20/23 dBm`** por padrão e oferecer o **Auto-TPC (com CHD Universal IoT-Aware)** como *opt-in* assistido no modal *Simular Otimização* (mostrando a prévia de veto CHD antes de reduzir potência).
5. **(D5) 5 GHz `80 MHz` não-DFS vs `160 MHz` DFS**: Manter **`80 MHz` não-DFS (`36 + 149` no BR/US)** como padrão Auto, exigindo opt-in explícito para `160 MHz DFS` (evita 64s de silêncio CAC e viés de scoring iOS).
6. **(D6) Sequência Operacional**: Executar **Etapa 0** (ajustes UCI em `73.1` e `73.10`) e **Fase 0 (`v2.2.38` + criação do 3º sabor `luci-app-ark-router-ap`)**, preservando `wgclient` e `network.rescue` (`192.168.30.1`) no `73.10` e saneando reservas estáticas obsoletas em `192.168.20.x` no `73.1`.

---

## 9. Fase 4 — Recursos Avançados Opt-In (Especificação Validada `19.07`–`25.12+`)

Todos os 4 recursos da Fase 4 nascem **100% opt-in (`'0'` por padrão)**, isolados em módulos carregados sob demanda (**`0 B` de RAM quando desligados**, **zero novas dependências** em `DEPENDS` dos 3 sabores `lite`/`full`/`ap` — `afcd` e `libcurl` jamais entram em `DEPENDS`) e protegidos por `saved_*` (`__unset__`) sob `audit_state_preservation.py --strict`.

### 9.1 FT-SAE Centralizado (`r0kh`/`r1kh` via `ark-cluster`) — 8 Portões & Preservação `T-039`

- **Probe determinístico (`ark_ftsae_probe` em `rrm_adv.sh`)**: rejeita QSDK (`ark_has_qca_wifi || ark_has_qualcomm_son`), exige pacote completo `(wpad|hostapd)(-mesh)?-(mbedtls|openssl|wolfssl)` (rejeitando `*mini*`, `*basic*` e `internal` sem SSL) e executa **prova binária NUL-delimitada** (`strings`, fallback POSIX `tr '\0' '\n'`) com `grep -Fqx` para **todos**: `r0kh`, `r1kh`, `ft_psk_generate_local`, `sae_groups` (universal `19.07`..`25.12+`) e `bss_transition` (evita o falso positivo de `grep -aq bss_transition` por `bss_transition_query_rx` em `wpad-basic-mbedtls` e o falso negativo LTO de `FT-SAE`).
- **Chave 256-bit independente + pares explícitos**:
  - `ft_sae_key` de **64 hex** (256 bits via `/dev/urandom`, suportado desde `hostap 2.7` / OpenWrt `19.07`..`25.12+`, distinto da senha Wi-Fi e do `cluster_token` — elimina a falha do fallback `md5("$mobility_domain/$key")` do OpenWrt que quebra Forward Secrecy). Entregue exclusivamente via `ark-cluster-api?op=ftsae_sync` (`ARK-HMAC-SHA256`, `umask 077`, `chmod 600` em `/etc/config/equipe_dashboard` e `/etc/config/wireless`).
  - **Pares explícitos** cobrindo **VAPs locais cross-banda + todos os peers remotos** do mesmo SSID/MDID (`list r0kh '<mac>,<nasid>,<64hex>'` e `list r1kh '<mac>,<mac>,<64hex>'`), habilitando `pmk_r1_push='1'` 0-RTT (wildcards são ignorados por `pmk_r1_push` em `wpa_auth_ft.c:4975`).
  - **Opções UCI portáveis (`19.07`..`25.12+`)**: **`option nasid '<bssid_12hex_lower>'`** (**nunca** `nas_identifier`, ignorada por `hostapd.sh` em `19.07`..`24.10`), `ieee80211r='1'`, `ft_psk_generate_local='0'` (obrigatório — `'1'` omite `r0kh`/`r1kh` causando Status 53), `ft_over_ds='0'` (sempre `'0'`; `'1'` quebra iOS/macOS), `reassociation_deadline='20000'`, `pmk_r1_push='1'`, **`r0_key_lifetime='10000'`** (**em minutos**, ~6,94 dias em `config_file.c:3062` — nunca gravar `86400` achando que são segundos!), `ieee80211w='2'` (`sae`, recomendado) ou `'1'` (`sae-mixed`, com alerta de interop).
- **8 Portões Go/No-Go Obrigatórios (falha em qualquer um = bloqueio ou rollback seguro para `ieee80211r='0'`)**:
  1. Opt-in explícito (`equipe_dashboard.roaming.ft_sae_enabled='1'`) e perfil `!= conservative`.
  2. Plataforma elegível: `!QSDK`, sem `brcmfmac`, sem `ath10k_ct`, sem `mlo='1'` nos VAPs alvo (`mt76` com `bridger`/WED validado: `ETH_P_RRB` `0x890d` não entra em offload PPE; evitar `bridge_isolate`).
  3. Cluster Multi-AP ativo (`>= 2` nós online com heartbeat `< 180s` e `cluster_token`; nunca em 1 AP solo).
  4. **100% dos peers** reportando `wpad_ft_sae=true && wpad_wnm=true` no heartbeat/telemetry (se 1 peer cair para `wpad-basic`, rollback automático na frota).
  5. SSID elegível e simétrico: `mode='ap'`, `network='lan'`, não-Guest, `isolate!='1'` em todas as bandas do SSID, `encryption` em `sae` ou `sae-mixed` (`owe`/`none`/IoT/Guest sempre `'0'`).
  6. Parâmetros UCI seguros acima + `usteer` `assoc_steering='0'` e `probe_steering='0'` (evita Status 17).
  7. Segredo 64-hex independente + pares `r0kh`/`r1kh` explícitos + `chmod 600`.
  8. Preservação de estado (`equipe_dashboard.roaming.saved_ftsae_*` com sentinela `'__unset__'`) e limpeza completa (`r0kh`, `r1kh`, `pmk_r1_push`, `r0_key_lifetime`, `nasid`, `r1_key_holder`, `ft_iface`, `rxkh_file`) ao desativar/corrigir.
- **Preservação de `T-039`**: com `ft_sae_enabled='0'` (default), comportamento 100% inalterado; `doctor.sh` 12b continua bloqueando e removendo qualquer FT local ilegal em SAE e aceita `OK (FT-SAE centralizado)` somente com os 8 portões válidos.

### 9.2 Preamble Puncturing (`punct_acs_threshold`) — 6 Portões, Escala `75` & Bloqueio CSA em `EHT*`

- **Suporte real & via de injeção**: compilado sob `#ifdef CONFIG_IEEE80211BE` desde `hostap_2_11` (OpenWrt `24.10`/`25.12`/`main`; ausente em `19.07`–`23.05`, onde gera crash `unknown configuration item`). Injetar exclusivamente via **`list hostapd_options 'punct_acs_threshold=<N>'`** (nunca `option eht_puncturing`, que é no-op).
- **Correção crítica da escala (`acs.c:759`)**: como `threshold = factor * punct_acs_threshold / 100`, valor **menor** = limiar mais agressivo (`20` é hiper-agressivo/inválido em 80 MHz e é **rejeitado**). Padrão seguro: **`0` (OFF)**; **opt-in padrão `75`** (faixa permitida `50..90`). Atua exclusivamente com `channel='auto'` (ACS) em `5g`/`6g` `EHT80|EHT160|EHT320` (em canal estático é no-op).
- **6 Portões AND (`ark_punct_probe`)**: (1) `!ark_has_qca_wifi`, (2) `strings` exato `punct_acs_threshold`, (3) `iw phy <phy> info` contendo **`[ PUNCT ]`** (`NL80211_EXT_FEATURE_PUNCT` — evita `-EINVAL` no `driver_nl80211.c:5719` que derruba o AP!), (4) `iw phy` contendo `EHT`, (5) banda `5g`/`6g` + `htmode` em `EHT80|EHT160|EHT320`, (6) `channel='auto'` (sem canal estático DSATUR). Clientes Wi-Fi 5/6 podem sofrer redução de largura (`punct_update_legacy_bw`).
- **Bloqueio obrigatório de CSA em `EHT*` / Puncturing**: `hostapd` `ubus.c:681-797` não aceita `eht`, `320` ou `punct_bitmap` em `switch_chan` (rebaixa EHT→HE e reaproveita bitmap antigo) — tanto `ark-rrmd.uc` quanto `rrm.sh` (`ark_rrm_apply_csa`) forçam `reload` em qualquer rádio `EHT*` ou com puncturing ativo.

### 9.3 Coleta 802.11k Tabela E-4 (`ark-rrmd-11k.uc` Lazy-Loaded)

- **Isolamento de RAM**: implementado em `root/usr/lib/ark/ark-rrmd-11k.uc` (`chmod 0755`, `~5.5–7 KB`), carregado sob demanda via `loadfile()` **somente** quando `equipe_dashboard.rrm.beacon_11k_enabled='1'` (`0 B` RAM quando OFF). Bloqueado em `19.07` (sem `hostapd_ubus_notify_beacon_report`) e QSDK (sem objetos `hostapd.*` no `ubus`). Funciona em `wpad-basic-mbedtls` e `wpad-mbedtls` (`21.02`..`25.12+`).
- **Subscriber `ubus` real do `ucode`**: utiliza **`ub.subscriber(notify_cb, remove_cb)`** → `sub.subscribe("hostapd." + ifname)` (reconciliando inscrições em `remove_cb` e no tick de 15s; `ub.subscribe` não existe).
- **Operating Classes Tabela E-4 (estritamente 20 MHz primárias — nunca `128`/`129` + canal primário!)**:
  - **2.4 GHz**: `81` (`ch 1..13`), `82` (`ch 14`)
  - **5 GHz**: `115` (`36..48`), `118` (`52..64`), `121` (`100..144`), `124` (`149..161`), `125` (`165..177`)
  - **6 GHz**: `131` (`ch 1..233`, PSCs `5,21,37,53,69,85...`)
- **Gating estrito por `sta.rrm[0]`**: exige `(sta.rrm[0] & 0x50) != 0` (**nunca** enviar para IoT `0x00`):
  1. **1ª escolha — `mode=2` (Beacon Table)** se `rrm[0] & 0x40` (iPhone/iPad `0x42`, S23 `0x73`, zero off-channel scan, `duration=10`, `bssid="ff:ff:ff:ff:ff:ff"`, cooldown `>= 60s`/STA).
  2. **Fallback — `mode=0` (Passive)** somente se `!(rrm[0] & 0x40) && (rrm[0] & 0x10)`, `duration=50`, apenas sob carga `< 2 Mbps`, máx. 1 STA/tick, cooldown `>= 300s`. **Nunca `mode=1` Active**.
  3. `reporting_detail: 0` anexado somente se `ub.list("hostapd." + ifn)` expuser `"reporting_detail"` (`25.12.6+`). Mantém UCI `rrm_beacon_report='0'` (Decisão D3 preservada; `bss_mgmt_enable {"beacon_report":true}` apenas em RAM se `usteer` não estiver ativo).
- **Parser `beacon-report`**: descarta `bssid="00:00:00:00:00:00"`, `rep-mode != 0` e `rcpi` `0`/`255`/`>220`; converte em float `rssi_dbm = (rcpi / 2.0) - 110.0` e `snr_db = (rsni == null || rsni == 255) ? null : (rsni / 2.0) - 10.0` (cache limitado a 64 entradas, TTL 600s, exposto em `/tmp/ark-rrm-state.json`).

### 9.4 AFC Readiness & Standard Power 6 GHz Guardado (Zero-Mock, 4 Estados Honestos)

- **Realidade técnica (`hostap` / OpenWrt dez/2026)**: `src/ap/afc.c` e o daemon separado `afcd` (`-lcurl`) foram mesclados no `hostap master` apenas em `2026-08-06`; em OpenWrt `19.07`..`25.12` e até `main`, **`CONFIG_AFC` segue desabilitado** nos `wpad-*` oficiais e não existe pacote `afcd` no feed base. **Proibido** adicionar `afcd`/`libcurl` em `DEPENDS` ou forjar estado `active_sp`.
- **5 Portões Determinísticos (`ark_afc_probe`)**: (1) `has_6g_radio`, (2) `driver_sp_capable` (QSDK classificado como `qsdk_vendor_managed` somente-leitura), (3) `wpad_has_afc` (`strings` exatos `^afcd_sock$` e `^afc_cert_ids$`), (4) `afcd_ready` (binário executável + socket `[ -S "$afcd_sock" ]`), (5) `country_policy`:
  - **US (FCC) / CA (ISED)**: `eligible_commercial` (`5925–6425` U-NII-5 e `6525–6875` U-NII-7, até `36 dBm` EIRP / `23 dBm/MHz` PSD).
  - **BR (Anatel)**: **`regulatory_pending`** — Ato nº `10.400/2026` restringe 6 GHz à faixa Lower `5925–6425 MHz`; Consultas Públicas **`41/2026`** (equipamentos SP) e **`42/2026`** (operadores AFC) encerraram em dez/2026 aguardando homologação/credenciamento → trava `afc_freq_range=5925-6425` e **bloqueia ativação SP** até homologação real.
  - **EU (ETSI)**: `not_permitted` (apenas LPI `23 dBm` / VLP `14 dBm`).
- **Armadilhas críticas & fallback LPI obrigatório**:
  - **ZERO `afc_request_id`**: opção inexistente em `hostapd/config_file.c` (`src/ap/afc.c:313` gera via `os_random()`); emiti-la quebra o `hostapd` mesmo com `CONFIG_AFC=y`.
  - **Watchdog obrigatório (`ark_afc_watchdog`)**: o `hostapd` upstream (`src/ap/afc.c:981-1019`) chama `hostapd_disable_iface()` sem fallback se `afcd` cair. Antes de ativar SP, o ARK salva `saved_reg_power_type` e `saved_hostapd_options` (`__unset__`); em falha de `afcd_sock` ou `Channel: 0`, restaura LPI removendo apenas entradas `afc_*`/`afcd_sock` adicionadas pelo ARK.
- **4 Estados Honestos na UI**: `unavailable` (*Indisponível no hardware/wpad*), `ready_pending` / `regulatory_pending` (*Pronto — aguardando afcd/certificação* ou *BR: Regulatório em implantação — Lower 6 GHz 5925–6425*), `active_sp` (*Ativo — Standard Power*) e `fallback_lpi` (*Fallback LPI* com motivo auditável).

### 9.5 Matriz de Compatibilidade Fase 4 (`19.07`–`25.12+` & Chipsets) & Empacotamento

| OpenWrt / Plataforma | FT-SAE Centralizado | Preamble Puncturing (`75`) | Coleta 802.11k E-4 | AFC Readiness / SP |
|---|---|---|---|---|
| **`19.07`** *(Ultra-Lite / `wpad 2.9`)* | Sim *(só `wpad-openssl`/`wolfssl`, sem `ft_iface`)* | Bloqueado *(sem `CONFIG_IEEE80211BE`)* | Bloqueado *(sem `beacon-report` ubus)* | `unavailable` |
| **`21.02` / `22.03` / `23.05`** | Sim *(só `wpad` completo + Multi-AP)* | Bloqueado *(`23.05` sem `HOSTAPD_IEEE80211BE`)* | Sim *(`23.05+` com `ucode`)* | `unavailable` |
| **`24.10` / `25.12`** | Sim *(`wpad-{mbedtls,openssl,wolfssl}` + `rxkh_file`)* | Só com **`[ PUNCT ]`** (`ath12k` SIM; `mt7996e` NÃO em stock) | Sim *(`wpad-basic` e `wpad` completo; `reporting_detail` em `25.12.6+`)* | `unavailable` *(stock `CONFIG_AFC` OFF)* |
| **`main` (pós-25.12)** | Sim | Sim em `ath12k` e `mt7996e` *(pós-`ab907b18dd`)* | Sim | `ready_pending` *(só builds custom `CONFIG_AFC=y` + `afcd`)* |
| **Qualcomm QSDK** *(Acer T7)* | **PROIBIDO** | **PROIBIDO** | **PROIBIDO** *(sem `ubus hostapd.*`)* | `qsdk_vendor_managed` *(somente leitura)* |

- **Chipsets FT-SAE / Puncturing**: `mt76` (`mt7915`/`mt7981`/`mt7986`/`mt7996`) = FT-SAE GO (WED/`bridger` seguro para `0x890d`), Puncturing só `mt7996e` pós-`ab907b18dd`; `ath12k` = FT-SAE GO + Puncturing SIM; `ath11k` = FT-SAE GO (23.05+); `ath10k-ct` e `brcmfmac` = FT-SAE bloqueado; `mlo='1'` = FT-SAE bloqueado.
- **Empacotamento modular (`lite`, `full`, `ap`)**: `usr/lib/ark/modules/rrm_adv.sh` (**`0644`**), `usr/lib/ark/ark-rrmd-11k.uc` (**`0755`**, regra `[AL-ARK-025]`), `src/modules/rrm_adv.js` empacotado no bundle `overview.js`; **zero** novas dependências em `DEPENDS` (`afcd`/`libcurl` proibidos) e todos os módulos mantidos abaixo do teto de `4.000` linhas (`audit_docs.py --strict`).
