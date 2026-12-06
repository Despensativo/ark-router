# Verificação B — Auditoria Técnica ARK Router v2.2.31

Verificador: `verifier-b`
Escopo verificado: `lote3` (`AUDIT_LOTE_3*.md`), `lote4` (`AUDIT_LOTE_4*.md`), `lote5a` (`AUDIT_LOTE_5A*.md`).
Commit base inspecionado (somente leitura): `9ed78c34` (`VERSION` = `2.2.31`, `Makefile` `PKG_VERSION:=2.2.31`, `root/usr/lib/ark/common.sh:L8` `ARK_ROUTER_VERSION="2.2.31"`).

---

## Lote 5A (`AUDIT_LOTE_5A*.md`) — Rodada 1: **REPROVADO (ajustes pontuais de formatação/protocolo)**

### 1. Cobertura (recontagem independente com `rg`)
Recontagem executada na raiz `GitHub/luci-app-ark-router` com `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?'`:

| Arquivo do brief | Linhas | Funções `rg` | Reportado | Fichas presentes | Status |
|---|---:|---:|---|---|---|
| `root/usr/lib/ark/modules/adblock.sh` | 1.633 | 15 | 15/15 | 15/15 | OK |
| `root/usr/lib/ark/modules/devices.sh` | 2.319 | 23 | 23/23 | 23/23 (+5 sub-fichas `device_get_stations_raw` + 18 braços `handle_devices` agrupados como 17) | Contagem `17/17` -> corrigir para `18/18` |
| `root/usr/lib/ark/modules/ezsetup.sh` | 2.855 | 45 | 45/45 | 45/45 (+37/37 sub-fichas `handle_ezsetup`) | OK |
| `root/usr/lib/ark/modules/vpn.sh` | 1.650 | 41 | 41/41 | 41/41 | OK |
| `root/usr/sbin/ark-wireguard-wan-sync` | 70 | 0 | 0/0 (3/3 blocos) | Script + 3/3 blocos | OK |
| `root/etc/hotplug.d/iface/30-wireguard-wan` | 12 | 0 | 0/0 (1/1 bloco) | Script completo | OK |
| `root/lib/netifd/proto/amneziawg.sh` | 241 | 6 | 6/6 | 6/6 | OK |
| **TOTAL** | **8.780** | **130** | **130/130 (+2 scripts)** | **130/130 (+2 scripts)** | OK (exceto contagem 17 vs 18 braços `handle_devices`) |

- Frases proibidas (`etc.` fora de `/etc/`, `demais seguem`, `entre outras`, `seguem o mesmo padrão`): **0** nos 4 arquivos.
- Vazamento de segredos (`ARK_ROUTER_TEST_PASSWORD`, credenciais, tokens): **0** nos 4 arquivos.

### 2. Exatidão (amostra de 26 fichas / achados conferidos diretamente no código real)
Todos os 26 itens amostrados foram confirmados no código-fonte real com linhas e mecanismos exatos (0 falsos positivos):
- **Parte 1 (`adblock.sh`, `vpn.sh`, `ark-wireguard-wan-sync`, `30-wireguard-wan`, `amneziawg.sh`):**
  1. `L5A-P0-01` (`adblock.sh:L108-121`) — confirmado; ressalva de precisão factual: `uclient-fetch.c:L732-L733` faz `memset(optarg, '*', strlen(optarg))` após o parse (mantendo janela de corrida + exposição integral em `wget` e ACL `rpcd` `equipe_perf`).
  2. `L5A-P0-02` (`adblock.sh:L295`) — confirmado (`address='/$d/0.0.0.0'` sem `address_as_local`).
  3. `L5A-P0-03` (`adblock.sh:L833-835`) — confirmado (`${10:-__KEEP_EXISTING__}`, `${12:-__KEEP_EXISTING__}`).
  4. `L5A-P0-04` (`adblock.sh:L1179-1205,L1373-1411`) — confirmado (deadlock real do Circuit Breaker no re-enable).
  5. `L5A-P0-05` (`adblock.sh:L1132-1178`) — confirmado (`filtering_enabled: true` sob `dns:`, `users: []`, `/etc/adguardhome/adguardhome.yaml`).
  6. `L5A-P0-06` (`adblock.sh:L1024-1052`, `src/modules/adblock.js:L828`) — confirmado (desalinhamento posicional no modo Cloud).
  7. `L5A-P0-07` (`vpn.sh:L17-42`) — confirmado (`eval "$(ipcalc.sh ...)"`, fallback `/25-/28`).
  8. `L5A-P0-08` (`vpn.sh:L147-154`) — confirmado (deleta todas as seções `=zerotier` exceto `head -n1`).
  9. `L5A-P0-09` (`vpn.sh:L955-990`) — confirmado.
  10. `L5A-P0-10` (`vpn.sh:L1254-1280`) — confirmado.
  11. `L5A-P0-11` (`git ls-files -s root/lib/netifd/proto/amneziawg.sh` = `100644`, ausente de `Makefile:L77-80` `ArkEnsureExecPerms`) — confirmado.
  12. `L5A-P0-12` (`amneziawg.sh:L27-30` `proto_config_add_int "awg_h1..h4"`) — confirmado.
  13. `L5A-P0-13` (`amneziawg.sh:L8-9,L155-203`) — confirmado.
  14. `L5A-P0-14` (`vpn.sh:L379-382` `wg show wg0 dump > /tmp/ark-wg0-dump.$$`) — confirmado.
  15. `L5A-P0-15` (`vpn.sh:L1088-1090,L1120` vs `src/modules/vpn.js:L401`) — confirmado (`*/*` bloqueia ~49,2% das chaves Base64).
  16. `L5A-P1-15/16/17` (`ark-wireguard-wan-sync:L5-40`, `30-wireguard-wan:L4-12`) + `AL-ARK-026` (`vpn.sh:L1181,L1200`) — confirmados.
- **Parte 2 (`ezsetup.sh`):**
  17. `L5A-P0-201` (`ezsetup.sh:L124-190` `/overlay/upper/...`) — confirmado.
  18. `L5A-P0-204` (`ezsetup.sh:L2568` `opkg install http://archive.openwrt.org/releases/19.07.10/...`) — confirmado.
  19. `L5A-P0-205` (`ezsetup.sh:L2759-2771` path traversal em `theme`) — confirmado.
  20. `L5A-P0-206` (`ezsetup.sh:L2100-2140` segredos Starlink em `features` + `/tmp/ark-features.cache`) — confirmado.
  21. `L5A-P0-209` (`ezsetup.sh:L1695-1711` `network.wan2.device` antes de `apply_wan_proto` e precedência `&& ||`) — confirmado.
  22. `L5A-P0-212` (`ezsetup.sh:L60-65`) — confirmado.
- **Parte 3 (`devices.sh`):**
  23. `L5A-P0-301` (`devices.sh:L24-92` `wifi_macs` com `\n` + `killall -HUP dnsmasq`) — confirmado.
  24. `L5A-P0-304` (`devices.sh:L1360-1466` YAML + `except Exception: pass`) — confirmado.
  25. `L5A-P0-306` (`devices.sh:L1704-1720` + `dhcp_fingerprint.sh:L13,22,25,26,48` `exit 0` sob `source`) — confirmado.
  26. `L5A-P0-308` (`devices.sh:L265-267,L353` EHT-MCS 12–15 invertido + `MLD MAC:`), `L5A-P0-309` (`devices.sh:L691,L724` `curl -w ... || printf '0'`), `L5A-P0-310` (`devices.sh:L1794-1804`), `L5A-P0-312` (`devices.sh:L2109`), `L5A-P0-313` (`devices.sh:L1851-1852`), `L5A-P0-314` (`devices.sh:L2070-2072`), `L5A-P0-315` (`devices.sh:L1874,L2111`) — todos confirmados.

### 3. Referências (verificação de URLs e conteúdo upstream)
- **114/114 URLs** listadas em `## Referências consultadas` retornaram **HTTP 200** via `curl -sL`.
- **25 arquivos upstream abertos e inspecionados linha a linha:** `uclient-fetch.c`, `dnsmasq.init` (24.10), `dhcp-script.sh` (24.10), `adguardhome.init` (24.10), `AdGuardHome` `config.go` & `filtering.go` (`v0.107.57`), `zerotier` init (24.10), `wireguard-tools` `show.c` & `encoding.c`, `amneziawg-tools` `config.c`, `awg-openwrt` `amneziawg.sh`, `netifd` `handler.c` & `interface.c` (19.07), `imp/dnsmasq` (`v2.86/src/option.c`, `v2.87/src/dhcp-common.c`, `master/src/lease.c`, `master/src/dnsmasq.c`), Linux `overlayfs.rst` (`v6.12`), `net/wireless/util.c`, `iw/station.c`, `apk-tools` `v3.0.0` (`app_del.c`, `apk.8.scd`), `hostapd` `hostap_2_11` `ap_config.c`, `sqm-scripts` `start-sqm`, `luci` `openwrt-24.10` `runtime.uc`. Todos os caminhos, linhas e comportamentos batem (única nuance: `uclient-fetch.c:L732-L733` mascara `optarg` com `'*'` após o parse).

### 4. Motivos de reprovação da Rodada 1 (correções solicitadas a `@lote5a`)
1. **Tabela consolidada `## Achados do Lote` truncada/quebrada em `AUDIT_LOTE_5A.md` (13 linhas):** split em `|` não respeitou `\|`, truncando resumo e apagando a coluna `referência` em `L69` (`L5A-P0-203`), `L75` (`L5A-P0-209`), `L92` (`L5A-P0-309`), `L102` (`L5A-P1-02`), `L127` (`L5A-P1-202`), `L130` (`L5A-P1-205`), `L134` (`L5A-P1-209`), `L137` (`L5A-P1-212`) e quebrando colunas em `L74` (`L5A-P0-208`), `L99` (`L5A-P0-316`), `L138` (`L5A-P1-301`), `L149` (`L5A-P2-01`), `L160` (`L5A-P2-304`).
2. **Pipe não escapado em `AUDIT_LOTE_5A_parte3.md:L1335` (`L5A-P0-307`):** `device-reserve-quick|iot` quebra a tabela em 6 colunas (e causou perda da coluna referência em `AUDIT_LOTE_5A.md:L90`).
3. **Contagem de ramos `case` em `handle_devices` (`17` vs `18`):** `devices.sh:L1724-L2317` possui **18** ramos `case`; `AUDIT_LOTE_5A_parte3.md:L1206` agrupou `flush-stale-leases)` e `device-stations|wifi-stations)` no Braço 17. Separar em Braço 17 e Braço 18 e atualizar `17/17` -> `18/18` na parte 3 e no índice.
4. **Precisão upstream em `L5A-P0-01` (`AUDIT_LOTE_5A_parte1.md:L33,L39`):** mencionar que `uclient-fetch.c:L732-L733` mascara `optarg` com `'*'` após `getopt_long()` (mantendo janela de corrida pré-parse + exposição integral em `wget` + exposição via ACL `rpcd`).
5. **Protocolo regra #6 (URL primária e blocos de código Antes/Depois):**
   - Adicionar URL primária em `L5A-P0-07` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh`) na ficha (`parte1`), tabela e `## Referências consultadas`; e incluir URLs completas na coluna `referência` de `AUDIT_LOTE_5A.md` para os P0/P1 da parte 3 (atualmente copiados sem URL da tabela resumida da parte 3).
   - Em `AUDIT_LOTE_5A_parte1.md`, adicionar blocos cercados de código (` ```sh `) de **Antes/Depois** nas fichas primárias de P1 que hoje têm apenas prosa (`zerotier_late_bind_uhttpd` `L5A-P1-14`, `zerotier_join_network` `L5A-P1-19`, `wireguard_firewall_setup` `L5A-P1-20`, `wireguard_client_access_set` `L5A-P1-21`, `wireguard_client_toggle`/`delete` `L5A-P1-22`).

### Lote 5A — Rodada 2 (pós-#77): **APROVADO**
Re-verificação executada sobre todos os 5 itens de #70:
- **Tabelas Markdown:** `AUDIT_LOTE_5A.md` **109/109** linhas íntegras (5 colunas, 0 truncamentos/pipes quebrados); `parte1` 41/41, `parte2` 36/36, `parte3` 32/32 (inclusive `L5A-P0-307` corrigido).
- **Cobertura:** **130/130** funções + 2 scripts sem funções (4 blocos) + **18/18** braços `case` de `handle_devices` + **37/37** sub-fichas de `handle_ezsetup` + **5/5** sub-fichas de `device_get_stations_raw`; `0` ocorrências de `etc.`/agrupamentos; `0` segredos; `git diff -- root/ src/ Makefile scripts/ tests/` vazio.
- **Precisão & Protocolo #6:** `uclient-fetch.c:L732-L733` (`memset`) documentado em `L5A-P0-01`; `ipcalc.sh` (`openwrt-24.10`, HTTP 200) adicionado a `L5A-P0-07`; **28/28** P0/P1 da parte 3 com URLs primárias completas na tabela consolidada; blocos cercados ```` ```sh ```` de Antes/Depois confirmados nas 6 fichas de `L5A-P1-14, 19, 20, 21, 22`; **115/115 URLs únicas HTTP 200**.
- **Veredito:** **LOTE 5A APROVADO** (**49 P0 / 48 P1 / 12 P2** = 109 achados).

---

## Lote 3 (`AUDIT_LOTE_3*.md`) — Rodada 1: **REPROVADO (1 imprecisão factual em `L3-P1-217` + 1 detalhe em `L3-P1-309`)**

### 1. Cobertura (recontagem independente com `rg`)
Todos os **28/28** arquivos do brief de `lote3` (#4) conferidos:
- **Parte 1 (10 arquivos):** `ark-netwatchd.uc` 36/36 (35 regex + `collect_tick = function()` L1114), `ark-pppoe-padt.uc` 25/25, `ark-rainbowd.uc` 2/2, `ark-netwatchd` 1/1, `ark-pppoe-padt` 0 shell + 3 blocos + 19/19 `def` Python, `ark-autowan-daemon` 10/10, `ark-probe-disconnect` 3/3, `ark-port-ledd` 3/3, `ark-rainbowd` 2/2, `equipe-traffic-history` 8/8 -> **109/109 funções** (`miss=[]`).
- **Parte 2 (2 arquivos):** `network.sh` 11/11 funções + 36/36 ramos `handle_network`, `network_ipv6_mwan.sh` 32/32 funções -> **43/43 funções + 36/36 ramos** (`miss=[]`).
- **Parte 3 (16 arquivos):** `pppoe-turbo.sh` 5/5, `port_topology.sh` 23/23, `netwatch.sh` 39/39, 6 `init.d` (`ark-pppoe-early` 3/3, `ark-netwatch` 3/3, `ark-autowan` 3/3, `equipe-traffic-history` 1/1, `ark-port-ledd` 3/3, `ark-rainbowd` 2/2), `05-ark-pppoe-babyjumbo` 2/2, `mwan3.lua` 8/8 funções nomeadas (+ 1 callback anônimo `function(section)` L90 coberto dentro de `getInterfaceNumber`), e 5/5 scripts sem funções (`99-ark-mtu`, `15-ark-ipv6-hygiene`, `55-ark-upnp-resync`, `10-ark-ipv6-hygiene`, `99-ark-router-mwan3`) -> **92/92 funções + 5 scripts** (`miss=[]`).
- **Total:** **244/244 funções + 5/5 scripts sem função + 36/36 ramos `handle_network`** (100% N/N).
- **Frases proibidas (`etc.`/agrupamentos):** **0** nos 4 arquivos. **Segredos:** **0**. **Tabelas quebradas:** **0** (`AUDIT_LOTE_3.md` 94/94, `parte1` 25/25, `parte2` 47/47, `parte3` 22/22 — todas 5 colunas íntegras). `git diff` limpo.

### 2. Exatidão (amostra de 26 fichas / achados conferidos no código real)
25/26 itens confirmados 100% no código real; **1 falso positivo parcial** identificado em `L3-P1-217`:
- **Confirmados (25):** `L3-P0-101` (`ark-netwatchd.uc:L485-489`), `L3-P0-102` (`L631-635`), `L3-P0-103` (`L1133-1142`), `L3-P0-104` (`L334-339`), `L3-P0-105` (`ark-rainbowd.uc:L65-68`), `L3-P0-106` (`ark-pppoe-padt:L48-101`), `L3-P0-107` (`ark-pppoe-padt:L291-313`), `L3-P0-109` (`ark-probe-disconnect:L113`), `L3-P0-202` (`network.sh:L256`), `L3-P0-205` (`network.sh:L1477-1489,L1571-1578`), `L3-P0-209` (`network.sh:L2282-2299`), `L3-P0-211` (`network_ipv6_mwan.sh:L536-537`), `L3-P0-212` (`L624`), `L3-P0-213` (`L1384-1463`), `L3-P0-214` (`L1850-1905`), `L3-P0-215` (`L1925-1957`), `L3-P0-301` (`netwatch.sh:L475-526`), `L3-P0-302` (`netwatch.sh:L311-316,L376-379,L591-598`), `L3-P0-303` (`15-ark-ipv6-hygiene:L17-36`, `10-ark-ipv6-hygiene:L10-12`, `common.sh:L1959-1968`), `L3-P0-304` (`pppoe-turbo.sh:L43-63`), `L3-P0-305` (`05-ark-pppoe-babyjumbo:L200-245`), `L3-P0-306` (`mwan3.lua:L19,L41,L101,L147-169`), `L3-P1-302` (`port_topology.sh:L100-135`), `L3-P2-103` (`Makefile:L130,L156` + `git ls-files -s`), `L3-P2-204` (`network.sh:L1059-1067` vs `netifd` `interface.c`/`device.c`).
- **Imprecisão factual a corrigir (`L3-P1-217`, `AUDIT_LOTE_3_parte2.md:L1647,L1649,L1651` e `AUDIT_LOTE_3.md:L138`):** afirma que `--header` *"NÃO existe no `uclient-fetch` stock do OpenWrt"* e que `--post-data` só existe em versões específicas. Verificado nos `Makefile` oficiais de `openwrt/openwrt` + `openwrt/uclient`: `--post-data` existe em todas as branches `19.07`..`25.12`, e **`--header` existe em `openwrt-24.10` (`rev=88ae8f208dd3`) e `openwrt-25.12` (`rev=daad21fa2c17`)** (`uclient-fetch.c:L568,L675`), estando ausente **apenas em `openwrt-19.07`..`23.05`** (`rev=51e16ebffc74`/`007d94546749`). O restante de `L3-P1-217` (`warp_privkey` sem `chmod 600` + ACL `rpcd` + `apk`/`opkg` sem `update`) é 100% real.
- **Detalhe menor (`L3-P1-309`):** `root/etc/ppp/ip-up.d/99-ark-mtu` tem modo `0700` no working tree macOS e **`100644` no índice Git** (`git ls-files -s`), ambos incompatíveis com `0755` (`AL-ARK-025`) quando `postinst` omite `/etc/ppp/ip-up.d/*`.

### 3. Referências (verificação de URLs e conteúdo upstream)
- **118/118 URLs** em `## Referências consultadas` retornaram **HTTP 200** via `curl -sL` (5 URLs `git.kernel.org` que sofreram rate-limit 503 em paralelo retornaram 200 em consulta sequencial).
- **14 fontes upstream abertas e inspecionadas linha a linha:** `ucode/lib/socket.c`, `mwan3.sh` (`24.10` e `25.12`), `odhcpd/src/config.c` (`24.10` `piofolder` vs `25.12` `piodir`), `firewall4/root/etc/config/firewall`, `procd/service/instance.c`, Linux `arch/mips/Makefile` (`v6.12`), `net/core/net-sysfs.c` (`v6.12`), `net/dsa/conduit.c` (`v6.12`), BusyBox `traceroute.c`, OpenWrt `ppp-up`, `odhcp6c/dhcpv6.script`, `netifd/system-linux.c`, `netifd/interface.c` & `device.c`. Todos os caminhos, linhas e comportamentos conferem.

### 4. Correções solicitadas a `@lote3`
1. Corrigir a afirmação sobre `uclient-fetch --header`/`--post-data` em `L3-P1-217` (`AUDIT_LOTE_3_parte2.md:L1647,L1649,L1651` + tabela e `AUDIT_LOTE_3.md:L138`) restringindo a ausência de `--header` ao OpenWrt **19.07–23.05** (suportado em `24.10`/`25.12`) com URL primária `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`L568,L675`) / `007d94546749` (HTTP 200) na ficha, tabela e `## Referências consultadas`.
2. Em `L3-P1-309` (`AUDIT_LOTE_3.md:L60,L151` e `AUDIT_LOTE_3_parte3.md`), precisar "`0700` no working tree / `100644` no Git" para `root/etc/ppp/ip-up.d/99-ark-mtu` (consistente com `git ls-files -s` e `L3-P2-103`).

### Lote 3 — Rodada 2 (pós-#93): **APROVADO**
Re-verificação executada sobre os 2 ajustes de #92:
- `L3-P1-217`: corrigido em `AUDIT_LOTE_3_parte2.md` e `AUDIT_LOTE_3.md` para restringir ausência de `uclient-fetch --header` ao OpenWrt 19.07–23.05 (`007d94546749`, suportado em 24.10/25.12 `master/uclient-fetch.c:L568,L675`), com ambas as URLs verificadas **HTTP 200** (`120/120` URLs HTTP 200).
- `L3-P1-309`: precisado `100644` no índice Git (`git ls-files -s`) e `0700` no working tree macOS.
- Integridade preservada: **28/28** arquivos, **244/244** funções + 5 scripts + 36/36 ramos `handle_network`, 94/94 linhas de tabela íntegras, `0` `etc.`, `0` segredos, `git diff` limpo.
- **Veredito:** **LOTE 3 APROVADO** (**31 P0 / 41 P1 / 22 P2** = 94 achados).

---

## Lote 4 (`AUDIT_LOTE_4*.md`) — Rodada 1: **REPROVADO (2 micro-ajustes de referência)**

### 1. Cobertura (recontagem independente com `rg`)
Todos os **8/8** arquivos do brief de `lote4` (#5) conferidos:
- `root/usr/lib/ark/modules/wifi.sh` (2.602L): **17/17** funções + **33/33** ramos `case` de `handle_wifi()` (`miss=[]`).
- `root/usr/lib/ark/modules/doctor.sh` (3.163L): **7/7** funções (incl. `add_check` L66) + **48/48** sub-fichas (`#1..#27` + mutações) + matriz `--auto` vs `--fix` (`miss=[]`).
- Scripts sem funções (**6/6**): `99-ark-router-wifi` (9/9 blocos), `99-ark-router-doctor` (2/2), `98-ark-mlo-bridge` (2/2), `hotplug.d/{firewall,iface,net}/99-ark-doctor` (1+2+2 = 5/5 blocos) -> **18/18 blocos**.
- **Frases proibidas (`etc.`/agrupamentos):** **0** nos 4 arquivos. **Segredos:** **0**. **Tabelas quebradas:** **0** (`AUDIT_LOTE_4.md` 82/82, `parte1` 28/28, `parte2` 30/30, `parte3` 24/24 — todas 5 colunas íntegras). **Blocos cercados Antes/Depois em P0/P1:** 100% (`0` ausentes nas 3 partes). `git diff` limpo.

### 2. Exatidão (amostra de 23 fichas / achados conferidos no código real)
Todos os **23/23** itens amostrados foram 100% confirmados no código real (0 falsos positivos):
- **Parte 1 (`wifi.sh` L1–1470, `99-ark-router-wifi`, `98-ark-mlo-bridge`):** `L4-P0-01` (`wifi.sh:L1003-1016`), `L4-P0-02` (`L614-616`), `L4-P0-03` (`L825-830,L855-887`), `L4-P0-04` (`L899-900`), `L4-P0-05` (`L348-380`), `L4-P0-06` (`L515-555`), `L4-P0-07` (`L1455-1470`), `L4-P0-08` (`99-ark-router-wifi:L61-95`).
- **Parte 2 (`wifi.sh` L1471–2602):** `L4-P0-40` (`L1607-1619`), `L4-P0-41` (`L2046-2051` `uclient-fetch -H`), `L4-P0-42` (`L1471-1492` `country=PA`), `L4-P0-43`/`44` (`L2108-2142`), `L4-P0-45` (`L2348-2365` `awk` em `/rom/etc/config/network`), `L4-P0-47` (`L1642-1650`), `L4-P0-50` (`L2451-2453`).
- **Parte 3 (`doctor.sh` + hotplugs):** `L4-P0-70` (`L2354-2358`), `L4-P0-71` (`doctor.sh:L3104` `/tmp` vs `equipe-dashboard-control:L25-37` `/var/lock`), `L4-P0-72` (`L3033-3042`), `L4-P0-73` (`L231-275`), `L4-P0-74` (`L564-615`), `L4-P0-78` (`L2657-2695`), `L4-P0-79` (`L78-80,L3001-3002`), `L4-P1-70` (`hotplug.d/firewall/99-ark-doctor`).

### 3. Referências (verificação de URLs e conteúdo upstream)
- **120/120 URLs** em `## Referências consultadas` retornaram **HTTP 200** via `curl -sL`.
- **15 arquivos upstream inspecionados linha a linha:** `wireless.wifi-iface.json` (`25.12`), `wireless.wifi-device.json` (`25.12`), `hostapd.sh` (`24.10`), `hostapd/ubus.c` (`24.10`), `wps-hotplug.sh` (`24.10`), `sbin/wifi` (`24.10`), `functions.sh` (`25.12`), `wireless-regdb/db.txt` (`country PA` sem 6 GHz), `w1.fi/wpa_auth.c`, `mt76/mt7915/mmio.c`, `usteer/{remote,ubus}.c`, `init.d/boot` (`24.10`), `packet-steering.uc` (`24.10`), `firewall4/root/sbin/fw4`. Todos os caminhos, linhas e comportamentos batem — **exceto 1 hash trocado no índice** (`L4-P0-76`).

### 4. Correções solicitadas a `@lote4`
1. **Hash trocado em `AUDIT_LOTE_4.md:L104` (`L4-P0-76`):** a célula diz `odhcpd 24.10 src/config.c:L224`, mas aponta para o commit do **25.12** (`5d7be43f8b9dec0eb47e245cfab81108bb131273`, onde `piodir` está em `L234`) em vez do commit do **24.10** (`b14cf98c914d8582f18c7b263814797366fa185d`, onde `piofolder` está em `L224` — já correto em `AUDIT_LOTE_4_parte3.md:L510`). Corrigir `AUDIT_LOTE_4.md:L104` apontando `24.10 L224` para `b14cf98c91...` (e opcionalmente `25.12 L234` para `5d7be43f8b...`).
2. **Protocolo regra #6 (URL primária externa nos P0/P1 da tabela consolidada `AUDIT_LOTE_4.md`):** 2 P0s e 3 P1s citam apenas arquivos internos na coluna `referência`:
   - `L4-P0-47` (`L94`, JSON sem `json_escape`): incluir `https://www.rfc-editor.org/rfc/rfc8259.html` (HTTP 200) na ficha (`parte2`), tabela e `## Referências consultadas`.
   - `L4-P0-72` (`L100`, corrida sem lock `mkdir`): incluir `https://man7.org/linux/man-pages/man2/mkdir.2.html` (HTTP 200) na ficha (`parte3`), tabela e `## Referências consultadas`.
   - `L4-P1-47` (`L127`), `L4-P1-50` (`L130`), `L4-P1-76` (`L137`): propagar URLs primárias externas já presentes em `## Referências consultadas` (`uclient-fetch.c`, OpenWrt `uci`, `firewall4/fw4.uc`).

### Lote 4 — Rodada 2 (pós-#97): **APROVADO**
Re-verificação executada sobre os 2 ajustes de #96:
- `L4-P0-76` (`AUDIT_LOTE_4.md:L104`): commits `odhcpd` corrigidos (`24.10 L224` -> `b14cf98c914d8582f18c7b263814797366fa185d`, `25.12 L234` -> `5d7be43f8b9dec0eb47e245cfab81108bb131273`).
- Protocolo #6: **62/62** P0/P1 em `AUDIT_LOTE_4.md` possuem URL primária externa (`0` sem `https://`); `rfc8259.html` (HTTP 200) adicionado a `L4-P0-47` e `mkdir.2.html` (HTTP 200) adicionado a `L4-P0-72`; **122/122** URLs únicas HTTP 200.
- Integridade preservada: **8/8** arquivos, **24/24** funções (`wifi.sh` 17/17 + **33/33** ramos `handle_wifi`, `doctor.sh` 7/7 + **48/48** sub-fichas) + **6/6** scripts (18/18 blocos), 82/82 linhas de tabela íntegras, `0` `etc.`, `0` segredos, `git diff` limpo.
- **Veredito:** **LOTE 4 APROVADO** (**30 P0 / 32 P1 / 20 P2** = 82 achados).

---

## Resumo Consolidado — Verificador B (`lote3`, `lote4`, `lote5a`)

| Lote | Status | Arquivos | Funções / Blocos | Achados (P0 / P1 / P2) | Fichas amostradas | URLs HTTP 200 (fontes lidas) |
|---|---|---:|---|---:|---:|---|
| `lote3` | **APROVADO** (R2) | 28/28 | 244/244 funções + 5 scripts + 36 ramos | **94** (31 / 41 / 22) | 26 | 120/120 (14 upstream) |
| `lote4` | **APROVADO** (R2) | 8/8 | 24/24 funções + 33 ramos + 48 sub-fichas + 6 scripts | **82** (30 / 32 / 20) | 23 | 122/122 (15 upstream) |
| `lote5a` | **APROVADO** (R2) | 7/7 | 130/130 funções + 2 scripts + 18+37 ramos | **109** (49 / 48 / 12) | 26 | 115/115 (25 upstream) |
| **TOTAL** | **3/3 APROVADOS** | **43/43** | **398/398 funções + 13 scripts + 139 sub-fichas/ramos** | **285** (**110 P0 / 121 P1 / 54 P2**) | **75** | **357 checagens HTTP 200 (54 upstream)** |
