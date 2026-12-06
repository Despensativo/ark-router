# Auditoria Técnica — Fase 0: Versões, Arquitetura Global e Ordem de Execução (ARK Router v2.2.31)

- **Escopo:** Inventário de versões/stacks detectadas no código vs. upstream atual (`2026-12-06`), ordem exata de boot `/etc/rc.d`, ordem de `uci-defaults`, `ppp/ip-up.d`, `hotplug.d/{iface,net,firewall}`, `odhcp6c.user.d`, `sysctl.d`, includes `fw4`/`fw3` (`15-ark-dscp-priority.nft`, `fw4-upnp-resync.sh`, `fw3-resync.sh`), e conflitos reais de sobrescrita cruzada (*cross-script clobbering*).
- **Versão verificada no repositório (sem divergências):**
  - `VERSION`: `2.2.31`
  - `root/usr/share/ark-router/VERSION`: `2.2.31`
  - `Makefile:L4`: `PKG_VERSION:=2.2.31`
  - `root/usr/lib/ark/common.sh:L8`: `ARK_ROUTER_VERSION="2.2.31"`
  - Commit `HEAD`: `9ed78c34` (tag `v2.2.31`).
- **Natureza da auditoria:** Somente leitura do código-fonte. Nenhum arquivo versionado foi editado; bundles gerados (`overview.js`, `po/*/ark.po`) excluídos. Referências primárias consolidadas em [`REFERENCIAS_FASE_0.md`](./REFERENCIAS_FASE_0.md).

## Inventário de Arquivos da Fase 0 e Contagem de Funções

Comando real executado a partir de `GitHub/luci-app-ark-router`:
```sh
for f in root/etc/init.d/* root/etc/hotplug.d/*/* root/etc/ppp/ip-up.d/* root/etc/odhcp6c.user.d/* root/etc/uci-defaults/* root/etc/sysctl.d/* root/etc/nftables.d/* root/usr/lib/ark/fw4-upnp-resync.sh root/usr/lib/ark/fw3-resync.sh; do
  cnt=$(rg -c '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f" 2>/dev/null || echo 0)
  printf "%-55s %3s funcs  %4s lines\n" "$f" "$cnt" "$(wc -l <"$f")"
done
```

| Categoria / Arquivo | Linhas | Funções encontradas | Cobertura Fase 0 (orquestração/ordem) |
|---|---:|---:|---|
| `root/etc/init.d/ark-autowan` | 28 | 3 | 3/3 (`start_service`, `stop_service`, `service_triggers`) |
| `root/etc/init.d/ark-clock-preserver` | 45 | 3 | 3/3 (`save_clock`, `start`, `stop`) |
| `root/etc/init.d/ark-firewall-guard` | 63 | 2 | 2/2 (`boot`, `start_service`) |
| `root/etc/init.d/ark-hardware-tune` | 487 | 10 | 10/10 (`ark_tune_preserve_root`, `boot`, `ark_calculate_rps_mask`, `ark_tune_irq_affinity`, `ark_tune_wifi_aql`, `ark_tune_tcp_stack`, `ark_hardware_tune_apply`, `ark_hardware_tune_warmup`, `start`, `reload`) |
| `root/etc/init.d/ark-netwatch` | 39 | 3 | 3/3 (`start_service`, `stop_service`, `reload_service`) |
| `root/etc/init.d/ark-port-ledd` | 30 | 3 | 3/3 (`start_service`, `service_stopped`, `service_triggers`) |
| `root/etc/init.d/ark-pppoe-early` | 19 | 3 | 3/3 (`boot`, `start`, `stop`) |
| `root/etc/init.d/ark-rainbowd` | 22 | 2 | 2/2 (`start_service`, `service_triggers`) |
| `root/etc/init.d/ark-safe-shutdown` | 29 | 2 | 2/2 (`start`, `stop`) |
| `root/etc/init.d/ark-speedify` | 20 | 2 | 2/2 (`start`, `stop`) |
| `root/etc/init.d/ark-zerotier-ram` | 53 | 4 | 4/4 (`boot`, `start`, `start_service`, `stop`) |
| `root/etc/init.d/equipe-traffic-history` | 14 | 1 | 1/1 (`start_service`) |
| `root/etc/init.d/starlink-telemetry` | 44 | 4 | 4/4 (`start_service`, `stop_service`, `service_triggers`, `reload_service`) |
| `root/etc/uci-defaults/` (9 scripts) | 1126 | 0 | 9/9 scripts mapeados integralmente |
| `root/etc/hotplug.d/iface/` (8 scripts) | 538 | 4 | 8/8 scripts + 4/4 funções (`_ark_pppoe_ensure_parent_floor`, `_ark_pppoe_probe_worker`, `_ark_ht_can_run_ip`, `_ark_ht_pppoe_ifup`) |
| `root/etc/hotplug.d/net/` (5 scripts) | 151 | 0 | 5/5 scripts mapeados integralmente |
| `root/etc/hotplug.d/firewall/99-ark-doctor` | 7 | 0 | 1/1 script mapeado integralmente |
| `root/etc/ppp/ip-up.d/99-ark-mtu` | 41 | 0 | 1/1 script mapeado integralmente |
| `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene` | 16 | 0 | 1/1 script mapeado integralmente |
| `root/etc/sysctl.d/99-ark-conntrack.conf` | 9 | — | 1/1 arquivo mapeado integralmente |
| `root/etc/nftables.d/15-ark-dscp-priority.nft` | 152 | — | 1/1 arquivo (2 sets, 3 chains) mapeado integralmente |
| `root/usr/lib/ark/fw4-upnp-resync.sh` | 58 | 2 | 2/2 (`ark_fw4_upnp_resync_hook`, `ark_fw4_gaming_ports_resync_hook`) |
| `root/usr/lib/ark/fw3-resync.sh` | 20 | 1 | 1/1 (`_ark_fw3_resync_run`) |
| **Total do inventário de orquestração Fase 0** | **3011** | **49** | **42 arquivos (40 scripts + 2 declarativos `sysctl.d`/`nftables.d`) / 49 funções (100% cobertos)** |

> **Observação de inventário:** O prompt citou "os 9" em `/etc/hotplug.d/iface/`, porém `find root/etc/hotplug.d/iface -type f` retorna exatamente **8 scripts** (`05-ark-pppoe-babyjumbo`, `15-ark-ipv6-hygiene`, `30-wireguard-wan`, `55-ark-upnp-resync`, `95-ark-cache-invalidate`, `98-ark-hardware-tune`, `99-ark-doctor`, `99-ark-led-wan`). Em `/etc/uci-defaults/` há exatamente **9 scripts**, em `/etc/init.d/` exatamente **13 scripts** e em `/etc/hotplug.d/net/` exatamente **5 scripts**.

---

## 1. Matriz de Versões e Stacks Detectadas no Código vs. Estado Atual Upstream (`2026-12-06`)

### 1.1 Mapa Global de Compatibilidade (Diagrama Mermaid)

```mermaid
flowchart LR
    subgraph OS["Camada OpenWrt & Kernel"]
        OW19["19.07.10 / QSDK SPF-12.2<br/>Kernel 4.14 / 5.4 QCA<br/>opkg + fw3 + swconfig + Lua"]
        OW24["openwrt-24.10.8 (LTS)<br/>Kernel 6.6.159 (CONFIG_HZ=100)<br/>opkg + fw4 + DSA + ucode"]
        OW25["openwrt-25.12.6 (Atual)<br/>Kernel 6.12.120 + cake_mq backport<br/>apk 3.0.5 + fw4 + wifi-scripts ucode"]
    end

    subgraph DET["Detecção em Runtime (ARK Router v2.2.31)"]
        D_PKG["ark_has_apk / ark_has_opkg<br/>common.sh:L67-73"]
        D_FW["ark_firewall_engine -> fw4/fw3<br/>common.sh:L207-229"]
        D_SW["is_swconfig / ark_port_is_dsa_conduit<br/>common.sh:L231 / port_topology.sh:L154"]
        D_QCA["ark_has_qca_wifi / ark_has_qsdk_ecm<br/>common.sh:L76-152, L3253-3269"]
        D_QOS["ark_qos_mq_candidate / egress_mq<br/>qos-resources.sh:L35-86"]
        D_UC["command -v ucode / lua<br/>ark-netwatchd:L46 / ark-pppoe-padt:L6"]
    end

    OW19 --> D_PKG & D_FW & D_SW & D_QCA
    OW24 --> D_PKG & D_FW & D_SW & D_UC
    OW25 --> D_PKG & D_FW & D_SW & D_QOS & D_UC
```

### 1.2 Matriz Completa de Stacks, Pontos de Detecção no Código e Confronto Upstream

| Componente / Stack | Faixa/Estado Detectado no Código | Onde é Detectado (`arquivo:linha`) | Estado Atual Upstream (`2026-12-06`) | Alinhamento e Divergências Reais |
|---|---|---|---|---|
| **OpenWrt Releases** | `19.07` (EOL / QSDK `19.07-SNAPSHOT`), `21.02`, `22.03`, `23.05`, `24.10`, `25.12` (`DISTRIB_RELEASE` / `DISTRIB_TARGET`) | `common.sh:L161,L181,L265`; `ezsetup.sh:L1947,L2568`; `system_hardware_leds.sh:L985,L1597-1598`; `doctor.sh:L2393` | `openwrt-25.12`: **`25.12.6`**; `openwrt-24.10`: **`24.10.8`**; `23.05.6`, `22.03.7`, `21.02.7`, `19.07.10` (EOL -> `archive.openwrt.org`) | **Alinhado** na migração `downloads.openwrt.org/releases/19.07.` -> `archive.openwrt.org` (`common.sh:L181-184`) e na proteção ABI QSDK (`common.sh:L166-178`). |
| **Linux Kernel & `CONFIG_HZ`** | `uname -r` para módulos (`4.14`, `5.4` QSDK, `6.6`, `6.12+`); fallback `gso_ipv4_max_size` (`<=6.2`); `netdev_budget_usecs` escalonado até `20000` | `common.sh:L187`; `qos-resources.sh:L29,L40`; `hw-tune.sh:L327-345,L348-379` | Kernel.org LTS ativos: `6.18.67`, **`6.12.121`** (base `25.12`: `6.12.120`), **`6.6.164`** (base `24.10`: `6.6.159`), `6.1.194`; `5.15`/`5.10` EOL. OpenWrt `generic/config-6.6` e `config-6.12` compilam **`CONFIG_HZ=100`** (`2*USEC_PER_SEC/HZ = 20000us`). | **Atenção:** No Linux upstream `v6.6`/`v6.12` (`net/core/sysctl_net_core.c:L575-581`), `netdev_budget_usecs` tem `.extra1 = SYSCTL_ZERO` (aceita `4000` e `8000` sem `EINVAL`, embora `usecs_to_jiffies(4000)` com `HZ=100` arredonde para `1 jiffy = 10ms`); em kernels com patch/validação de piso `2 jiffies`, `ark_hw_apply_budget_usecs()` escalona corretamente até `20000`. |
| **Firewall (`fw3` vs `fw4`)** | `ark_firewall_engine()` checa `command -v fw4`, `[ -x /sbin/fw4 ]` ou `nft list table inet fw4`; `is_fw4()` / `is_fw3()` | `common.sh:L207-229`; `hw-tune.sh:L1596,L1660,L1679-1686`; `sqm.sh:L548,L633`; `fw3-resync.sh:L6-8`; `99-ark-router-upnp:L47` | `firewall4` é default desde `22.03` (`include/target.mk:L54`); `24.10`: `2024-12-18` (`18fc0ead`); `25.12`: `2025-03-17` (`b6e51575`); `nftables` `1.1.1` (`24.10`) / `1.1.6` (`25.12`). | **Defeito real (`F0-P1-01`):** `root/etc/hotplug.d/firewall/99-ark-doctor` nunca dispara no `fw4` (pois `fw4` não chama `/sbin/hotplug-call firewall`; somente `fw3` chamava). Além disso, `option reload '1'` em `firewall.ark_upnp_resync` é marcada como `UNSUPPORTED` no `fw4.uc:L3214`. |
| **Switch (`swconfig` vs DSA)** | `is_swconfig()` (`swconfig dev switch0 show`); `ark_port_is_dsa_conduit()`; `DEVTYPE=dsa` em `uevent`; proteção `switch1` em T7 | `common.sh:L231-233`; `port_topology.sh:L154`; `qos-resources.sh:L69-73`; `99-ark-router-dhcp-sanitize:L242-251`; `ark-autowan-daemon:L100-219,L325`; `ark-port-ledd:L56-70` | DSA é padrão em `filogic`, `mt7621`, `qualcommax`, `mvebu` (`23.05+`); `swconfig` restrito a `19.07`/QSDK/targets legados (`ath79` antigos). | **Correto:** Isolamento de `DEVTYPE=dsa` na elegibilidade `cake_mq` e guarda `_ark_skip_legacy_sw0` impedem corrupção de VLAN em QSDK/DSA. |
| **Gerenciador de Pacotes (`opkg` vs `apk`)** | `ark_has_apk()` (`command -v apk`), `ark_has_opkg()` (`command -v opkg`); limpeza `.apk-new`/`-opkg`; `/lib/apk/packages/` vs `/usr/lib/opkg/info/` | `common.sh:L67-73,L414-420,L672-674,L763-781`; `system.sh:L1224-1228`; `wifi.sh:L467,L1765-1775`; `adblock.sh:L1115-1118`; `network_ipv6_mwan.sh:L1302-1305,L1636-1639`; `speedify.sh:L32,L52,L196-201` | `openwrt-24.10`: `opkg` padrão (`apk` experimental `3.0.0_pre20241028`); **`openwrt-25.12`**: **`apk-tools 3.0.5`** padrão (formato ADBv3). | **Lacuna (`F0-P2-01`):** `wifi.sh:L621,L837,L921` checam `opkg list-installed \| grep "^wpad-basic -"` sem branch `apk list -I` (diferente de `common.sh:L130-140`, que checa `apk` e `opkg`). Em `25.12` com `wpad-basic-mbedtls`, esse check em `wifi.sh` não detecta `wpad-basic`. |
| **Runtime de Scripts (`ucode` vs `Lua` vs `POSIX sh`)** | `command -v ucode` + check módulos `fs`/`socket`/`uloop`/`uci`/`ubus`; remoção de `mwan3.lua` órfão quando `/usr/bin/lua` ausente; fallback `lua`/`python3`/`sh` | `ark-netwatchd:L46-48`; `ark-pppoe-padt:L6-16`; `ark-rainbowd:L7,L188`; `system.sh:L786,L1267`; `common.sh:L640-649,L725-735`; `99-ark-router-mwan3:L5-7`; `vpn.sh` | `openwrt-24.10`: `ucode 2025-07-18` (LuCI 100% ucode); `openwrt-25.12`: `ucode 2026-07-09` (LuCI + `wifi-scripts` em ucode, Lua não instalado por padrão). | **Correto:** Daemons críticos (`ark-netwatchd.uc`, `ark-pppoe-padt.uc`, `ark-rainbowd.uc`) fazem feature-detection real de módulos ucode antes do `exec`, preservando fallback `19.07`. |
| **`wpad` / `hostapd` / `wifi-scripts`** | `ark_hostapd_has_wnm()`, `ark_has_qca_wifi()`, `ark_qca_coldboot_busy()`, opções UCI `he_bss_color*`, `he_spr_*`, `he_twt_*`, `iw_qos_map_set` | `common.sh:L76-152`; `99-ark-router-wifi:L10-13,L161-235`; `wifi.sh:L462-479,L621,L837,L921,L2414-2560`; `doctor.sh:L1809-1875` | `24.10`: `hostapd 2024-09-15` + `wifi-scripts` shell (`mac80211.sh` + `hostapd.sh`); `25.12`: `hostapd 2025-08-26` + `wifi-scripts` **ucode** (`CONFIG_WIFI_SCRIPTS_UCODE=y`, schema JSON em `/usr/share/schema/wireless.*.json`). | **Divergência (`F0-P2-02`):** `99-ark-router-wifi:L179` escreve `he_twt_responder=0`, opção **inexistente** no `mac80211.sh` (`24.10`) e no schema `wireless.wifi-device.json` (`25.12` só possui `he_twt_required`). Já `iw_qos_map_set` é suportado em `24.10` (`hostapd.sh:L1149`) e como alias para `qos_map_set` em `25.12` (`wireless.wifi-iface.json:L536-539`). |
| **`usteer`** | Presença `/usr/sbin/usteerd` / `/sbin/usteerd` / `/etc/init.d/usteer`; bloqueado sob `ark_has_qualcomm_son()` | `common.sh:L146-152,L408,L432,L544-549`; `wifi.sh:L122-123,L895,L1629-1631,L1740-1836` | `24.10`: `2022-08-18` (`7d2b17c9`); `25.12`: **`2025-10-04`** (`1d6524c6`). Init `START=50`, triggers `usteer` + `interface.*` (2000ms). | **Alinhado:** Bloqueio sob Qualcomm SON e guardrail `AL-ARK-004` (`ssid_list` sem SSID banda-única). |
| **Drivers Wi-Fi (`mt76`, `ath11k`, `ath12k`, QSDK `qcawificfg80211`)** | Detecção via `/proc/interrupts`, `/proc/device-tree/compatible`, `/etc/config/wireless`, `/sys/module/qca_nss_ecm`, `/usr/sbin/cfg80211tool`, `/sys/kernel/debug/ieee80211/phy*/mt76` | `common.sh:L76-121,L247-271,L3253-3269`; `hw-tune.sh:L254,L700-790,L867-960,L2052`; `system_hardware_leds.sh:L354,L360,L817,L843`; `98-ark-mlo-bridge:L15` | `24.10`: `mac80211` backports `6.12.96`, `mt76` `2025-11-06`; `25.12`: `mac80211` backports `6.18.55`, `mt76` `2026-03-19` (`ath11k`/`ath12k` via `mac80211` backports). | **Alinhado:** Blindagem QSDK coldboot (`ark_qca_coldboot_busy` < 95s + check `insmod`) e desacoplamento `mt76-tx` RT vs `napi/phy*` estão coerentes com kernel `6.6`/`6.12`. |
| **QoS (`sch_cake`, `cake_mq`, `fq_codel`, `sqm-scripts`)** | `ark_qos_mq_candidate()` (`sch_cake_mq`, `/proc/kallsyms`, `sch_cake.ko`, `modinfo`), `ark_qos_egress_mq_eligible()`, `ark_has_ctinfo()`, `ark_has_qsdk_ecm()` (`no-split-gso`) | `qos-resources.sh:L25-86,L161-184`; `qos-ingress.sh:L7-52`; `sqm.sh:L15-66,L147-265`; `99-ark-router-dhcp-sanitize:L398-502`; `Makefile:L12-21` | `cake_mq` entrou **upstream no Linux `v7.0`** (`net/sched/sch_cake.c:L3334-3366`, ausente no `v6.19`) e foi **backportado no `openwrt-25.12`** (9 patches `backport-6.12/700-*..701-*` + `iproute2 6.18.0`). Ausente no `openwrt-24.10` (`6.6.159`, `iproute2 6.11.0`). `sqm-scripts`: `1.6.0` (`24.10`) / `1.7.2` (`25.12`). | **Alinhado + ressalva:** A detecção dinâmica de `cake_mq` e a exclusão de `ifb*`, `DEVTYPE=dsa`, `mtk_soc_eth`, `ess_edma` (`AL-ARK-024`) protegem contra regressões no `25.12`. **Atenção:** O comentário em `15-ark-dscp-priority.nft:L23` afirma que `sch_cake.c` faz short-circuit de `wash` em `besteffort`; no Linux `v6.6` e `v6.12` (`net/sched/sch_cake.c:L1614-1619`), `if (wash) cake_handle_diffserv(skb, wash)` executa **antes** de `if (q->tin_mode == CAKE_DIFFSERV_BESTEFFORT)` (o short-circuit só existia em kernels antigos pré-fix, mas manter o wash em nftables continua útil quando SQM está desligado). |
| **`miniupnpd`** | `pidof miniupnpd`, `/etc/config/upnpd`, `/var/run/miniupnpd.leases`, `nft list chain inet fw4 upnp_prerouting` | `99-ark-router-upnp:L4-58`; `55-ark-upnp-resync:L17-38`; `fw4-upnp-resync.sh:L6-40`; `system.sh:L489-510`; `doctor.sh:L2571` | `24.10` e `25.12`: **`2.3.9`** (`miniupnpd-nftables`). Init `START=94`, `STOP=15`; hotplug `/etc/hotplug.d/iface/50-miniupnpd`. | **Alinhado com nuance:** Como `50-miniupnpd` só reinicia quando `ext_ifname` muda no `/var/etc/miniupnpd.conf`, a combinação `fw4-upnp-resync.sh` + `55-ark-upnp-resync` resolve o esvaziamento de `upnp_prerouting` no `fw4 reload`, mas veja o lock duplicado em §3. |
| **`mwan3`** | `/etc/config/mwan3`, `pgrep -f mwan3rtmon\|mwan3track`, `/etc/mwan3.user` | `99-ark-router-mwan3:L5-34`; `99-ark-router-dhcp-sanitize:L171-186`; `common.sh:L397,L429,L496-500`; `hw-tune.sh:L1539-1541,L1717-1719` | `24.10`: `2.11.16`; `25.12`: **`2.12.0`**. Init `START=19`; hotplug `iface/15-mwan3` e `iface/16-mwan3-user`. | **Alinhado:** Desativa `mwan3` em Single-WAN e bloqueia `flow_offloading` / `ark_hybrid_ft` quando `mwan_cnt >= 2`. |
| **`jool` (NAT64)** | `command -v jool`, `ark_jool_instance_running()` (`network_ipv6_mwan.sh`) | `network_ipv6_mwan.sh:L787,L1091,L1635-1642,L1777-1780`; `Makefile:L48` | `24.10`: `4.1.14`; `25.12`: **`4.1.15`**. Init `START=54`, `STOP=54` (`USE_PROCD=0`). | **Alinhado** (`AL-ARK-014`). |
| **`odhcpd`** | `/etc/config/dhcp` (`dhcp.odhcpd.piodir`, `max_preferred_lifetime`, `max_valid_lifetime`, `ra_useleasetime`) | `99-ark-router-dhcp-sanitize:L24-78`; `common.sh:L1806-1828`; `10-ark-ipv6-hygiene` | `24.10`: `2025-10-02` (`b14cf98c`, **usa opção `piofolder`** em `src/config.c:L224`); `25.12`: `2026-06-29` (`5d7be43f`, **renomeou para `piodir`** em `src/config.c:L234`). Init `START=35`, `STOP=85`. | **Defeito real (`F0-P0-01`):** `99-ark-router-dhcp-sanitize:L34-37` e `common.sh:L1811,L1823` gravam apenas `dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'`. No **OpenWrt `24.10`**, o binário `odhcpd` (`b14cf98c`) lê exclusivamente `ODHCPD_ATTR_PIOFOLDER` (`piofolder`) e ignora `piodir`! Se `dhcp.odhcpd.piofolder` não estiver setado (ou em upgrades/clean configs), RFC 9096 fica inativo no `24.10`. |
| **`dnsmasq`** | `dnsmasq --help \| grep use-stale-cache`, `dhcp.@dnsmasq[0].{cachesize,dnsforwardmax,extraconftext}` | `99-ark-router-dhcp-sanitize:L95-131`; `system.sh:L1483-1490`; `ark-firewall-guard:L32-36` | `24.10` e `25.12`: **`2.93`**. Init `START=19`, `BOOT=1` aguarda interface triggers; `dnsmasq.init:L1029` lê `dnsforwardmax` (e `L1183` lê `extraconftext`). | **Minor (`F0-P2-03`):** `99-ark-router-dhcp-sanitize:L113` grava também `dns_forward_max` (chave inexistente no `dnsmasq.init` desde `19.07`, que sempre usou `dnsforwardmax`), enquanto `system.sh:L1484` deleta `dns_forward_max` — gera drift cosmético. |
| **`AdGuardHome`** | `/usr/bin/AdGuardHome`, `/etc/init.d/adguardhome`, `/etc/adguardhome/adguardhome.yaml`, `pgrep -f AdGuardHome` | `99-ark-router-dhcp-sanitize:L142-215`; `common.sh:L514-521,L602-630,L738-750`; `ark-firewall-guard:L23-31`; `adblock.sh` | `24.10`: `0.107.57` (sem `ujail`, config default `/etc/adguardhome.yaml`, `START=19`); `25.12`: **`1.0.1`** (**com `procd_add_jail`**, `--logfile syslog` na L71 do init, config `/etc/adguardhome/adguardhome.yaml`, e instala `/etc/sysctl.d/50-adguardhome.conf` com `rmem_max=7500000`). | **Defeito real (`F0-P0-02`):** No **`openwrt-25.12`**, `adguardhome.init:L86-95` roda `AdGuardHome` em **`ujail`**, montando RW apenas `$config_dir`, `$work_dir` e lista UCI `jail_mount_rw` — **`/tmp/adguardhome` NÃO é montado na jail!** Porém `99-ark-router-dhcp-sanitize:L207-210` injeta `file_path: "/tmp/adguardhome/querylog.json"` e `"/tmp/adguardhome/stats.db"` sem adicionar `adguardhome.config.jail_mount_rw='/tmp/adguardhome'`. Além disso, em `25.12`, `adguardhome.init:L71` já contém `--logfile syslog`, então `L142` (`! grep -q -- '--logfile'`) não altera nada e o AdGuard continua logando no syslog apesar da intenção do script. |
| **`https-dns-proxy`** | `ark_has_doh_proxy()` (`/usr/sbin/https-dns-proxy`), `pgrep -f https-dns-proxy` | `common.sh:L3272-3436`; `95-ark-cache-invalidate:L8-10`; `sqm.sh:L68-118`; `doctor.sh:L2640-2725`; `system.sh:L1220-1264` | `24.10` e `25.12`: **`2026.05.06`**. Init `START=20`, `STOP=15`; usa `service_triggers` `interface.*.up` (5000ms) e `interface.*` para `wan`/`wan6`. | **Atenção:** Como o init stock já recarrega em `interface.*` (`wan`/`wan6`), o reload extra em `95-ark-cache-invalidate:L8-10` é redundante em `24.10`/`25.12` (benigno, mas gera duplo reload no `ifup`). Ver também conflito DoH vs SQM em §4. |

---

## 2. Ordem Exata de Boot `/etc/rc.d` e Análise de Corridas

### 2.1 Linha do Tempo Consolidada de Boot (`/etc/rc.d/S*` — Stock vs. ARK)

No OpenWrt (`procd/rcS.c:L37,L186-187`), `procd` executa `glob("/etc/rc.d/S*", ...)` **sequencialmente em ordem lexicográfica ASCII** com o argumento `boot` (serviços com mesmo número `SXX` executam em ordem alfabética do nome). Serviços `USE_PROCD=1` registram comandos no `procd` e retornam rápido (os daemons sobem em paralelo em segundo plano); serviços `USE_PROCD=0` (ou sem `USE_PROCD=1`) **bloqueiam** a fila `rcS` até seu `boot()`/`start()` retornar (salvo quando fazem fork em background com `&`).

```mermaid
flowchart TD
    S00["S00 sysfixtime (stock)<br/>S00 urngd (stock)"] --> S01["S01 ark-clock-preserver (ARK)<br/>USE_PROCD=0 | Restaura /etc/ark-clock.epoch"]
    S01 --> S10["S10 boot (stock): kmodloader -> config_generate (24.10)<br/>-> wifi config -> uci_apply_defaults (99-ark-router-*) -> reload_config<br/>S10 system (stock)"]
    S10 --> S11["S11 sysctl (stock): apply_defaults -> 10-default -> 11-nf-conntrack<br/>-> 50-adguardhome (25.12) -> 99-ark-*.conf -> /etc/sysctl.conf"]
    S11 --> S12["S12 log / rpcd (stock)"]
    S12 --> S19["S19 adguardhome*, ark-zerotier-ram (ARK), dnsmasq*,<br/>dropbear*, firewall (fw4/fw3), mwan3, wpad (stock)<br/>(*BOOT=1 aguarda interface.*.up)"]
    S19 --> S20["S20 https-dns-proxy*, network (netifd) (stock)<br/>Dispara bringup WAN/LAN, pppd, hostapd/DFS CAC 60s"]
    S20 --> S21["S21 ark-pppoe-early (ARK, bg)<br/>ark-pppoe-padt flush (espera carrier até 10s)"]
    S21 --> S25["S25 packet_steering (stock 23.05+, se habilitado)<br/>Escreve rps_cpus + taskset NAPI/mt76-tx"]
    S25 --> S35["S35 odhcpd (stock)"]
    S35 --> S50["S50 cron, sqm, uhttpd, usteer (stock)<br/>S54 jool | S60 nlbwmon | S65 ntpd | S80 nginx | S90 irqbalance, zerotier"]
    S90 --> S94["S94 gpio_switch, miniupnpd (stock)"]
    S94 --> S95["S95 ark-autowan (ARK, procd) | S95 done (stock: rc.local)"]
    S95 --> S96["S96 equipe-traffic-history (ARK, procd)<br/>S96 led (stock) | S96 starlink-telemetry (ARK, procd)"]
    S96 --> S97["S97 ark-netwatch (ARK, procd)<br/>S97 ark-port-ledd (ARK, procd)"]
    S97 --> S98["S98 ark-hardware-tune (ARK, bloqueante+warmup bg)<br/>S98 ark-rainbowd (ARK, procd) | S98 ark-speedify (ARK, sleep 25s bg)<br/>S98 sysntpd (stock)"]
    S98 --> S99["S99 ark-firewall-guard (ARK, USE_PROCD=1)<br/>S99 ark-safe-shutdown (ARK, USE_PROCD=0)"]
```

### 2.2 Tabela Completa dos 13 Init Scripts do ARK Router Intercalados com Serviços Stock

| Ordem `SXX` | Serviço | Origem | `STOP` | `USE_PROCD` | `boot()` | `start_service()` / `start()` | `reload_service()` / `reload()` | `service_triggers()` | Habilitado em `postinst`? |
|---|---|---|---|---|---|---|---|---|---|
| `S00` | `sysfixtime` | Stock (`base-files`) | `90` | não | **Sim** (`hwclock_load` + `find_max_time` de `/etc`) | `hwclock_load` | — | Não | Stock |
| `S00` | `urngd` | Stock (`urngd`) | — | `1` | Herda `start` | `/sbin/urngd` | sinal | Não | Stock |
| **`S01`** | **`ark-clock-preserver`** (`root/etc/init.d/ark-clock-preserver:L1-45`) | **ARK** | **`02`** | **`0`** | Herda `start` | `start()` (L25-40): restaura `/etc/ark-clock.epoch` se `year < 2025` e `saved >= 1735689600`; senão `save_clock()` | — | Não | **NÃO em `Makefile:postinst`!** Só em `99-ark-router-ntp-clock:L57` e `doctor.sh:L2367` |
| `S10` | `boot` | Stock (`base-files`) | `90` | não | **Sim**: monta fs, `kmodloader`, `wifi config`, `uci_apply_defaults`, `reload_config` | — | — | Não | Stock |
| `S10` | `system` | Stock (`base-files`) | — | `1` | Herda `start` | hostname/timezone | `reload` | `system` | Stock |
| `S11` | `sysctl` | Stock (`base-files`) | — | não | Herda `start` | `apply_defaults` + `/etc/sysctl.d/*.conf` + `/etc/sysctl.conf` | — | Não | Stock |
| `S12` | `log`, `rpcd` | Stock (`ubox`, `rpcd`) | `89`/— | `1` | `log`: `_BOOT=1` | `logd`, `rpcd` | sim | `log`: `system` | Stock |
| `S19` | `adguardhome` | Stock (`packages`) | `89` | `1` | `ADGUARDHOME_BOOT=1` (aguarda `interface.*.up` 5s) | `AdGuardHome` (`ujail` no `25.12`) | — | `adguardhome` (`25.12`), `interface.*.up` 5s | Opcional |
| **`S19`** | **`ark-zerotier-ram`** (`root/etc/init.d/ark-zerotier-ram:L1-53`) | **ARK** | — | **`0`** | **`boot()` (L6-8)** -> `start_service` | `start()` (L10-12) -> `start_service()` (L14-49): extrai `/etc/ark-router/zerotier-{pkg,libs}.tar.gz` para `/tmp` se `/usr/bin/zerotier-one` ausente/symlink | — | Não | **Sim** (`Makefile:L133,L159`) |
| `S19` | `dnsmasq`, `dropbear`, `firewall` (`fw4`/`fw3`), `mwan3`, `wpad` | Stock | —/`50`/—/—/`21` | `1` | `dnsmasq`/`dropbear`: `BOOT=1`; `firewall`: `QUIET=-q` | sobe daemons / carrega `inet fw4` (inclui `15-ark-dscp-priority.nft` e `run_includes`) | sim | `firewall`, `dhcp`, `mwan3`, `interface.*` | Stock |
| `S20` | `https-dns-proxy`, `network` (`netifd`) | Stock | `15` / `90` | `1` | `https-dns-proxy`: `on_boot` | `netifd` (inicia bringup de switch/LAN/WAN/PPPoE e Wi-Fi via `wpad`) | `ubus call network reload` | `network`, `wireless` (`network`); `interface.*` (`https-dns-proxy`) | Stock |
| **`S21`** | **`ark-pppoe-early`** (`root/etc/init.d/ark-pppoe-early:L1-19`) | **ARK** | — | **`0`** | **`boot()` (L7-11)**: dispara `/usr/sbin/ark-pppoe-padt flush &` em background | `start()` (L13-15): no-op (`return 0`, evita matar sessão ativa fora do boot — `AL-ARK-025`) | — | Não | **Sim** (`Makefile:L136,L162`) |
| `S25` | `packet_steering` | Stock (`netifd` `23.05+`) | — | `1` | Herda `start` | `packet-steering.uc` (`rps_cpus`, `rps_flow_cnt`, `taskset` NAPI/`mt76-tx`) | `reload_service` | `network`, `firewall`, `interface.*` 1000ms | Stock (ARK tenta desativar depois em `S98`) |
| `S35` | `odhcpd` | Stock (`odhcpd`) | `85` | `1` | Herda `start` | `/usr/sbin/odhcpd` | sinal | `dhcp` (`24.10`); `dhcp`, `network`, `system` (`25.12`) | Stock |
| `S50` | `cron`, `sqm`, `uhttpd`, `usteer` | Stock | — | `1` | `sqm`: `SQM_VERBOSITY_MIN=5` | `crond`, `/usr/lib/sqm/run.sh start`, `uhttpd`, `usteerd` | sim | `sqm`, `uhttpd`, `usteer`+`interface.*` | Stock |
| `S54..S90` | `jool` (`54`), `nlbwmon` (`60`), `ntpd` (`65`), `nginx` (`80`), `irqbalance` (`90`), `zerotier` (`90`) | Stock | `54`/—/`65`/—/`10`/— | `0`/`1`/`1`/`1`/`1`/`1` | Herdam `start` | daemons de rede/telemetria/IRQ | sim | `irqbalance`, `zerotier`, `system` | Stock / Opcional |
| `S94` | `gpio_switch`, `miniupnpd` | Stock | `10` / `15` | `1` | Herdam `start` | GPIOs / `miniupnpd` | sim | `system`, `upnpd` | Stock |
| **`S95`** | **`ark-autowan`** (`root/etc/init.d/ark-autowan:L1-28`) | **ARK** | **`10`** | **`1`** | Herda `start` | `start_service()` (L10-20): lança `/usr/sbin/ark-autowan-daemon` se `network.autowan.enabled=1` | — | **`service_triggers()` (L26-28)**: `procd_add_reload_trigger "network"` | Sob demanda (`autowan`) |
| `S95` | `done` | Stock (`base-files`) | — | não | `mount_root done`, remove `/sysupgrade.tgz`, `/etc/rc.local` | — | — | Não | Stock |
| **`S96`** | **`equipe-traffic-history`** (`root/etc/init.d/equipe-traffic-history:L1-14`) | **ARK** | **`10`** | **`1`** | Herda `start` | `start_service()` (L7-14): lança `/usr/sbin/equipe-traffic-history` via procd | — | Não | **Sim** (`Makefile:L138,L164`) |
| `S96` | `led` | Stock (`base-files`) | — | não | Herda `start` | aplica `/etc/config/system` LEDs | — | Não | Stock |
| **`S96`** | **`starlink-telemetry`** (`root/etc/init.d/starlink-telemetry:L1-44`) | **ARK** | **`04`** | **`1`** | Herda `start` | `start_service()` (L10-28): lança `/usr/sbin/starlink-telemetry-daemon run` se `enabled=1` | `reload_service()` (L41-44): `stop; start` | **`service_triggers()` (L37-39)**: `procd_add_reload_trigger "starlink_telemetry"` | Sob demanda |
| **`S97`** | **`ark-netwatch`** (`root/etc/init.d/ark-netwatch:L1-39`) | **ARK** | **`12`** | **`1`** | Herda `start` | `start_service()` (L8-28): valida `enabled=1` e `stop_at`, lança `/usr/sbin/ark-netwatchd run` | `reload_service()` (L36-39): `stop; start` | **NÃO possui `service_triggers()`** | **Sim** (`Makefile:L139,L165`) |
| **`S97`** | **`ark-port-ledd`** (`root/etc/init.d/ark-port-ledd:L1-30`) | **ARK** | **`10`** | **`1`** | Herda `start` | `start_service()` (L9-15): se `/sys/class/leds/aw21018_led`, lança `/usr/sbin/ark-port-ledd` (`service_stopped()` L17-26 limpa LEDs) | — | **`service_triggers()` (L28-30)**: `procd_add_reload_trigger "system"` | **Sim** (`Makefile:L137,L163`) |
| **`S98`** | **`ark-hardware-tune`** (`root/etc/init.d/ark-hardware-tune:L1-487`) | **ARK** | — | **omitido (=0)** | **`boot()` (L15-20)**: roda `ark-pppoe-padt flush` **síncrono** + `start()` | `start()` (L475-483): serializa `ark_hardware_tune_apply` via `ark_serialized_job` + dispara `ark_hardware_tune_warmup` (sleep 12s bg) | `reload()` (L485-487): chama `start` | Não | **Sim** (`Makefile:L135,L161`) |
| **`S98`** | **`ark-rainbowd`** (`root/etc/init.d/ark-rainbowd:L1-22`) | **ARK** | **`10`** | **`1`** | Herda `start` | `start_service()` (L9-18): se `system.led_status.enabled!=0` e `effect=rainbow`, lança `/bin/sh /usr/sbin/ark-rainbowd` | — | **`service_triggers()` (L20-22)**: `procd_add_reload_trigger "system"` | Sob demanda (`led.sh`) |
| **`S98`** | **`ark-speedify`** (`root/etc/init.d/ark-speedify:L1-20`) | **ARK** | **`10`** | **omitido (=0)** | Herda `start` | `start()` (L6-12): se `equipe_dashboard.speedify.autostart=1`, fork `(sleep 25; equipe-dashboard-control speedify-autostart-run) &` | — | Não | Sob demanda (`speedify.sh`) |
| `S98` | `sysntpd` | Stock (`busybox`) | — | `1` | Herda `start` | `/usr/sbin/ntpd` | sim | `system`, `interface.*` | Stock |
| **`S99`** | **`ark-firewall-guard`** (`root/etc/init.d/ark-firewall-guard:L1-63`) | **ARK** | — | **`1`** | **`boot()` (L6-59)**: checa `inet fw4`, chama `ark_optimize_nat_endpoint_independent`, checa `AdGuardHome`/`dnsmasq`, garante tema ARK | `start_service()` (L61-63): chama `boot` | — | Não | **Sim** (`Makefile:L134,L160`) |
| **`S99`** | **`ark-safe-shutdown`** (`root/etc/init.d/ark-safe-shutdown:L1-29`) | **ARK** | **`05`** | **`0`** | Herda `start` | `start()` (L11-19): `ark_cleanup_dhcpv6_orphans`, `ark_sanitize_wan6_config`, `ark_sanitize_lan_ipv6`; `stop()` (L21-29): `ark_safe_storage_reboot` | — | Não | **Sim** (`Makefile:L132,L158`) |

> **Observação de Shutdown (`KXX`):** `K02ark-clock-preserver` grava `/etc/ark-clock.epoch` cedo; `K04starlink-telemetry` faz flush do buffer em flash antes de `K05ark-safe-shutdown` desmontar/remontar USB `ro` (`ark_safe_storage_reboot`). Porém `K12ark-netwatch` (L30-34) tenta fazer `ark-netwatchd flush` (que pode persistir em USB, ver `ark-netwatchd.uc:L278`) **depois** de `K05ark-safe-shutdown` já ter remontado o USB como `ro`! (`F0-P1-02`). Além disso, `Makefile:L183` (`prerm`) lista 11 serviços e **omite** `ark-clock-preserver` e `ark-speedify`, deixando symlinks órfãos `/etc/rc.d/S01ark-clock-preserver`, `K02ark-clock-preserver`, `S98ark-speedify`, `K10ark-speedify` após desinstalação (`F0-P2-04`).

---

### 2.3 Análise Detalhada das 5 Corridas Críticas de Boot

#### Corrida 1 — `S20network` vs `S21ark-pppoe-early` vs Carrier Físico da WAN + `S98ark-hardware-tune:boot()`
- **Mecanismo real:**
  1. `S20network` (`USE_PROCD=1`) apenas registra `/sbin/netifd` no `procd` e retorna imediatamente (~10–50ms). O `netifd` começa assincronamente a subir as interfaces físicas (`eth1`/`wan`), VLANs (`eth1.10`) e a disparar `/usr/sbin/pppd` (que envia `PADI` assim que o link L2 sobe).
  2. Logo em seguida (~50ms depois), `S21ark-pppoe-early:boot()` (`root/etc/init.d/ark-pppoe-early:L7-10`) lança `/usr/sbin/ark-pppoe-padt flush &` em background.
  3. Em `root/usr/lib/ark/ark-pppoe-padt.uc:L341-394`, `cmd_flush()` chama `is_session_active()` (L355) uma única vez **no início** (quando `pppoe-wan` ainda não existe), depois aguarda o carrier físico em `wait_for_carrier(tx_dev, 100)` (L268-277, polling a cada `100ms` por até **10 segundos**). Quando `carrier == 1`, envia 2 pulsos raw `PADT` espaçados em `150ms` (L373-381) usando o `session_id` antigo gravado no ledger (`/etc/ark-pppoe-ledger.json`).
  4. **Duas corridas reais:**
     - **(a) Corrida benigna/intencional com PADI:** Em links GPON/ONT com autonegociação Ethernet 1G/2.5G demorando 2–4s, `netifd` e `ark-pppoe-early` acordam no mesmo instante em que o carrier sobe; como o `PADT` leva o `session_id` **antigo** do boot anterior e `pppd` negocia um novo `session_id` via `PADI`/`PADO`/`PADR`, o `PADT` não derruba a nova sessão — **exceto** se `pppd` já estabeleceu a nova sessão antes de `cmd_flush` terminar `wait_for_carrier` E o BRAS reutilizar o mesmo `session_id` (raro, mas `is_session_active()` não é re-verificada após `wait_for_carrier()`).
     - **(b) Corrida real em `S98ark-hardware-tune:boot()` (`root/etc/init.d/ark-hardware-tune:L15-20`) — `F0-P1-03`:** O `boot()` de `ark-hardware-tune` chama `/usr/sbin/ark-pppoe-padt flush >/dev/null 2>&1 || true` **de forma SÍNCRONA** (sem `&`) **antes** de `start()`. Se o cabo WAN estiver desconectado no boot (ou em failover/AP), `wait_for_carrier(tx_dev, 100)` bloqueia `rcS` por **10 segundos por interface PPPoE no ledger** (20s em Dual-WAN!), atrasando `S98sysntpd`, `S99ark-firewall-guard` e `S99ark-safe-shutdown` — e repetindo um flush que `S21ark-pppoe-early` já disparou! Se a WAN já subiu, `is_session_active()` pula (`skipped_active`), mas com cabo desconectado sempre há bloqueio síncrono de 10s×N.

#### Corrida 2 — `S98ark-hardware-tune` (e `net/90-ark-rps-tune`) Durante DFS CAC de 60s em `HE160`/`EHT160`
- **Mecanismo real:**
  1. `S19wpad` inicia `hostapd` e `S20network` (`netifd`) aplica `/etc/config/wireless`. Em canais DFS ou `HE160`/`VHT160`/`EHT160` (canais 36–64 ou 100–128), `hostapd` invoca `NL80211_CMD_START_RADAR_DETECTION` (`ieee80211_start_radar_detection()` em `linux/net/mac80211/cfg.c:L3468`) entrando em estado **DFS CAC por 60 segundos** (ou 600s em canais meteorológicos 120–128).
  2. Durante o CAC de 60s, a interface `phy1-ap0` já existe no kernel (disparou `net/add` -> `90-ark-rps-tune` rodou `sleep 1; ark_hw_apply_wifi_aql`), **mas ainda não concluiu `start_ap`**. Em `net/mac80211/cfg.c:L4288-4313` (`ieee80211_cfg_get_channel`), enquanto `link->conf->chanctx_conf` ainda não está atribuído ou a interface está em CAC/down, `iw dev` pode **não reportar `width: 160 MHz`** (retornando `0` ou largura parcial).
  3. Quando `S98ark-hardware-tune` executa no boot (~2–8s após `S20network`, bem dentro da janela de 60s do CAC):
     - `ark_hw_apply_wifi_aql()` (`root/usr/lib/ark/hw-tune.sh:L2010-2048`) lê primeiro `htmode` do UCI (`HE160` -> `max_width=160`), mas depois consulta `iw dev` (L2026-2039). Se `iw dev` retornar `width: 0` (sem canal ainda), ele mantém `160` do UCI (bom!). **Porém**, em arquiteturas single-wiphy multi-band (`mt7996`/Wi-Fi 7 ou drivers onde 2.4 GHz `20 MHz` compartilha `phy#0` com 5 GHz em CAC), `iw dev` retorna `iw_w=20` (da interface 2.4 GHz já `UP`), e a linha **`hw-tune.sh:L2039`** faz `[ "$iw_w" -gt 0 ] && max_width="$iw_w"` — **rebaixando `max_width` de `160` para `20` MHz** e gravando `aql_threshold=14000`, `fq_limit=2048`, `fq_quantum=300` em vez de `24000`/`8192`/`1200`!
     - Além disso, quando o CAC termina após 60s e o AP entra em `ENABLED`, **não há nenhum evento `net/add`** novo (a netdev já existia desde `t=2s`), portanto `ark_hw_apply_wifi_aql()` nunca é reexecutado após o fim do CAC (`F0-P1-04`).
     - Ponto positivo verificado: `ark_hw_detect_wifi_active()` (`hw-tune.sh:L243-274`) faz fallback para UCI (`has_enabled_radio`) e `/proc/interrupts` (`has_irq`), logo **não** classifica erroneamente o Wi-Fi como desligado durante o CAC, preservando o isolamento de CPU2 para Wi-Fi no RPS/IRQ. E `iw dev <ap> set power_save off` (`hw-tune.sh:L956`, `90-ark-rps-tune:L26`) retorna `-EOPNOTSUPP` inofensivamente em interfaces `AP` (`net/mac80211/cfg.c:L3285`), sem interromper o CAC.

#### Corrida 3 — `S99ark-firewall-guard` vs `S19adguardhome` (5s trigger), `S19dnsmasq`, `S19firewall` e `S25packet_steering`
- **Mecanismo real:**
  1. `S99ark-firewall-guard` (`root/etc/init.d/ark-firewall-guard:L1-63`) tem `START=99`, `USE_PROCD=1`, e define `boot()` (L6-59) chamando `ark_optimize_nat_endpoint_independent` e checando processos `AdGuardHome` (L26-31) e `dnsmasq` (L32-36).
  2. **Corrida com `AdGuardHome` (`F0-P2-05`):** O init upstream do `adguardhome` (`24.10:L37-43` e `25.12:L100-108`) intencionalmente **não sobe** o daemon no `boot()`; ele agenda `procd_add_raw_trigger 'interface.*.up' 5000 /etc/init.d/adguardhome restart` (atraso de **5 segundos** após a interface subir). Em roteadores rápidos (Filogic/x86/IPQ) onde `S00..S99` termina em 2–4 segundos, `S99ark-firewall-guard` executa **antes** dos 5s do trigger e gera falso positivo no syslog (`"AVISO: AdGuard Home solicitado, processo nao observado"`). O mesmo ocorre com `dnsmasq` se todas as interfaces ainda estiverem subindo.
  3. **Interação com `S99ark-safe-shutdown`:** Em `S99`, `ark-firewall-guard` roda antes de `ark-safe-shutdown` (ordem alfabética `'f' < 's'`). Como `ark-firewall-guard` só faz reload de `fw4` se restaurar `zone-masq.uc` de `/rom` ou ajustar `fullcone`, e usa `ark_fw4_reload_preserving_upnp()`, não há corrida destrutiva com `miniupnpd` (`S94`).

#### Corrida 4 — `S97ark-netwatch` vs `S01ark-clock-preserver`, `S98sysntpd` e Bringup Tardio da WAN
- **Mecanismo real (`F0-P0-03`):**
  1. `S97ark-netwatch` (`root/etc/init.d/ark-netwatch:L8-20`) roda **antes** de `S98sysntpd` (NTP) e frequentemente **antes** da WAN PPPoE concluir autenticação.
  2. Na inicialização, `start_service()` (L13-20) compara `stop_at` (timestamp Unix alvo de uma sessão temporizada) com `now_ts="$(date +%s)"`:
     - Se `S01ark-clock-preserver` **não estiver habilitado** (lembre: `Makefile:postinst` **não** habilita `ark-clock-preserver`!), o relógio no boot vem de `S00sysfixtime` (`find_max_time` de `/etc`). Se o roteador ficou desligado por mais tempo que `stop_at`, `sysfixtime` pode ficar no passado (iniciando sessão já expirada até `S98sysntpd` corrigir o relógio); inversamente, se um arquivo em `/etc` tiver mtime futuro (ex.: pacote extraído com fuso errado), `now_ts >= stop_at` **desliga permanentemente** o NetWatch (`enabled='0'`, L16-19) antes do NTP sincronizar!
  3. Quanto à WAN ainda `down`: `ark-netwatchd.uc:L1133-1142` trata isso corretamente — entra em estado `IDLE` (`"Aguardando conexão inicial da WAN (PPPoE/DHCP) pós-boot..."`) e só abre o socket ICMP com `SO_BINDTODEVICE` quando `wan.l3_dev` e `wan_ip`/`gw_ip` existem, checando mudança de `ifindex` (`AL-ARK-027`).
  4. **Corrida com `ark-netwatchd` fallback POSIX (`root/usr/sbin/ark-netwatchd:L46`):** Na linha 46, o wrapper checa `[ -x /usr/bin/ucode ]` e faz `exec /usr/bin/ucode ark-netwatchd.uc run`. Não há `service_triggers()` no `root/etc/init.d/ark-netwatch` (ao contrário de `starlink-telemetry` e `ark-autowan`), portanto alterações em `equipe_dashboard.netwatch.*` feitas via UCI fora do controlador só são percebidas a cada 5 ticks no loop interno (`L1120`) se já estiver rodando, e se estava desligado nunca auto-inicia por trigger procd.

#### Corrida 5 — `S25packet_steering` (Stock `23.05+`) vs `S98ark-hardware-tune` e `net/90-ark-rps-tune`
- **Mecanismo real (`F0-P0-04` — ver também Conflito #1 em §4):**
  1. No OpenWrt `24.10`/`25.12`, `/etc/init.d/packet_steering` (`START=25`) roda **73 slots antes** de `S98ark-hardware-tune` e registra triggers permanentes no `procd`: `reload_trigger "network"`, `reload_trigger "firewall"` e `raw_trigger "interface.*" 1000 /etc/init.d/packet_steering reload`.
  2. No primeiro boot após instalação (ou após `sysupgrade` onde `packet_steering` volta habilitado no `/etc/rc.d/S25packet_steering`), `S25packet_steering` roda no boot e, enquanto `S98ark-hardware-tune` ainda não desabilitou `/etc/init.d/packet_steering`, **cada evento `interface.*` (WAN up, LAN up, Wi-Fi up) e cada `firewall reload` dispara `packet-steering.uc` 1 segundo depois**, sobrescrevendo `rps_cpus`, `rps_flow_cnt` e afinidade `taskset` de `napi/*` e `mt76-tx`!
  3. Pior ainda: em `hw-tune.sh:L1387-1393`, `ark_sync_packet_steering()` **grava `network.globals.packet_steering=1`** (L1383) e chama `/etc/init.d/packet_steering stop; disable` (L1390-1391). **Porém**, no `procd`, `disable` apenas remove o symlink `/etc/rc.d/S25packet_steering` (para o próximo boot) — se `stop` não remover ou se qualquer outro script/upgrade re-registrar `packet_steering`, e sobretudo durante o **primeiro boot** entre `S25` e `S98`, `packet_steering` tem `network.@globals[0].packet_steering=1` e continua sobrescrevendo `rps_cpus`/`napi` a cada reload de `network`/`firewall` até ser parado! (E em `24.10`/`25.12`, `packet_steering` lê `network.@globals[0].packet_steering`, onde vazio ou `1` **habilita**; somente `'0'` desativa.)

---

## 3. Ordem de `uci-defaults`, PPP, Hotplug, `odhcp6c.user.d`, `sysctl.d` e Includes de Firewall

### 3.1 `/etc/uci-defaults/99-ark-router-*` (Ordem Alfabética e Interação com Stock)

No `boot()` de `/etc/init.d/boot` (`START=10`), `uci_apply_defaults()` executa `files="$(ls)"` em ordem lexicográfica ASCII (`24.10:L10-16` remove cada arquivo imediatamente ao retornar `0` antes do `uci commit` final; `25.12:L10-19` acumula `$applied`, faz `uci commit && sync` e só depois `rm -f $applied`). Na instalação/upgrade em runtime (`opkg`/`apk`), `default_postinst()` (`lib/functions.sh:L374-380` em `24.10`; `L384-390` em `25.12`) executa os scripts listados no `.list` do pacote e os remove, **seguido** do `postinst-pkg` do `Makefile`!

**Ordem de execução vs. `uci-defaults` stock:**
1. Stock `00_uhttpd_ubus` (`uhttpd`), `12_network-generate-ula` (`base-files`), `15_odhcpd` (`odhcpd` — cria `dhcp.odhcpd` com `piofolder` em `24.10` ou `piodir` em `25.12`), `30_luci-theme-bootstrap` (`luci-theme-bootstrap` — define `luci.main.mediaurlbase=/luci-static/bootstrap`), `30_uboot-envtools` (`boot` já executa antes na L52).
2. Em seguida, os **9 scripts ARK** em ordem alfabética exata (`99-ark-router-*`):

| # | Script (`/etc/uci-defaults/...`) | Linhas | O que altera (UCI / Arquivos / Serviços) | Interações e Problemas Detectados |
|---:|---|---:|---|---|
| 1 | `99-ark-router-dhcp-sanitize` | 506 | Sanitiza hostnames DHCP (L5-14); `dhcp.lan.force=1`; SLAAC/RA + `dhcp.odhcpd.piodir` (L24-78); limpa IPv6 `feca:e2a2` da LAN (L81-92); `dnsmasq` `cachesize`/`dnsforwardmax`/`use-stale-cache` (L95-131); `nlbwmon` `30s` (L134-140); patcha `/etc/init.d/adguardhome`, `/etc/mwan3.user` e `/etc/adguardhome/adguardhome.yaml` (L142-215); sanitiza `adblock_cloud` (L218-234); fix legado `swconfig switch0` (L242-306); substitui symlink `/usr/bin/wget` por wrapper IPv4-fallback (L309-319); corrige SSIDs 2.4/5G invertidos (L322-345); apaga `20-mss-clamping.nft` (L348); sanitiza `ark_priority_*`, `guest_forwarding`, `pppd debug`, `nptv6` Single-WAN (L351-395); higieniza opções SQM/CAKE + desliga `flow_offloading` se SQM ativo (L398-502). | **a)** `F0-P0-01`: grava `piodir` sem `piofolder` (quebra RFC 9096 no `24.10`). **b)** `F0-P0-02`: no `25.12`, redireciona AdGuardHome `querylog`/`stats.db` para `/tmp/adguardhome` sem `jail_mount_rw`, e `--logfile` já existe na L71 do `adguardhome.init` (`--logfile syslog`). **c)** L491 chama `/etc/init.d/sqm restart` durante `S10boot` (antes de `S20network` subir as interfaces WAN!). **d)** L309-319 sobrescreve `/usr/bin/wget` (conflita com verificação de integridade `apk audit` no `25.12`). |
| 2 | `99-ark-router-doctor` | 25 | Agenda `0 * * * * /usr/sbin/ark-doctor --auto` em `/etc/crontabs/root` + `/etc/init.d/cron restart`; seta `equipe_dashboard.doctor.auto_heal='1'`. | **Não é chamado pelo `postinst` do `Makefile` (`L140-144`)** nem pelos packagers locais (`build-apk-mac.py`/`build-ipk-mac.py`) — depende de `default_postinst()` ou de um reboot! |
| 3 | `99-ark-router-leds` | 37 | **Sobrescreve** `/etc/hotplug.d/iface/99-ark-led-wan` (L7-17) e `/etc/hotplug.d/net/99-ark-led-wan` (L19-28) via heredoc; chama `equipe-dashboard-control` `led-calibrate-curves`, `set-led-preset smart`, `update-wan-led`. | **Divergência (`F0-P2-06`):** o heredoc em L23 grava `case "${INTERFACE:-${DEVICENAME:-}}"` enquanto o arquivo versionado `root/etc/hotplug.d/net/99-ark-led-wan:L4` tem apenas `case "${INTERFACE:-}"` (e sobrescrever o arquivo versionado no first boot/postinst cria drift com `apk audit`). |
| 4 | `99-ark-router-mwan3` | 36 | Remove `/usr/lib/lua/luci/controller/mwan3.lua` se sem `/usr/bin/lua`; conta WANs ativas: se `>= 2` roda `mwan3-ensure` + `mwan3 enable`, senão `mwan3 stop && disable`. | **Não é chamado no `postinst` local (`build-apk-mac.py`/`build-ipk-mac.py`)**. Em `S10boot`, `/etc/config/network` já existe (`config_generate` rodou antes). |
| 5 | `99-ark-router-ntp-clock` | 61 | Se timezone=`UTC`/vazio, seta `America/Sao_Paulo` (`<-03>3`); ativa servidor NTP local (`enable_server=1`); troca `openwrt.pool.ntp.org` por `ntp.br`+Cloudflare+Google; cria redirect `firewall.ark_ntp_intercept` (LAN UDP 123); habilita e inicia `ark-clock-preserver`. | **Lacuna (`F0-P1-05`):** Como `99-ark-router-ntp-clock` **NÃO** é invocado pelo `postinst` (`Makefile:L140-144`, `build-apk-mac.py:L116-120`, `build-ipk-mac.py:L47-51`), em instalações manuais com `.apk`/`.ipk` locais (onde `default_postinst` não roda), `ark-clock-preserver` nunca é habilitado e `ark_ntp_intercept` nunca é criado até o próximo boot! |
| 6 | `99-ark-router-theme` | 89 | Define tema ARK padrão em `luci.main.mediaurlbase` (sobrescrevendo `30_luci-theme-bootstrap`, mas preservando escolha se `theme_customized=1`); desativa popup `attendedsysupgrade`; habilita `ark-safe-shutdown`; chama `ark_sanitize_wan6_config`, `ark_cleanup_dhcpv6_orphans`; se `99-ark-router-wifi` não existir, chama `ark_auto_enable_factory_wifi` e `ark-hardware-tune start`; roda `feature-enforce-policies`; define idioma `pt-br`/`pt_br`. | **Boa coordenação** com `99-ark-router-wifi` via guarda `[ ! -f /etc/uci-defaults/99-ark-router-wifi ]` (L59, L68). **Porém** no `Makefile:postinst` (L140), `99-ark-router-theme` roda **primeiro** enquanto `99-ark-router-wifi` **não** é chamado no `postinst` nem removido; se `default_postinst()` já removeu `99-ark-router-wifi`, o `postinst` roda `99-ark-router-theme` **uma segunda vez** (chamando `ark-hardware-tune start` síncrono em `postinst`!). |
| 7 | `99-ark-router-uhttpd` | 51 | Seta `uhttpd.main.ubus_prefix='/ubus'`, corrige `ubus_socket` (`/var/run/ubus/ubus.sock` vs `/var/run/ubus.sock`), remove `ubus_cors`, reinicia `uhttpd`. | **Bug de lógica em L33 (`F0-P2-07`):** `elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]; then` é **tautologicamente falso** (deveria testar `[ ! -e /var/run/ubus/ubus.sock ]`), nunca criando o symlink reverso `/var/run/ubus/ubus.sock`. |
| 8 | `99-ark-router-upnp` | 60 | Configura `upnpd.config.{use_stun=1, stun_host=stun.cloudflare.com, stun_port=3478, download=128000, upload=128000}`, preserva `enabled` (default `0`), registra `firewall.ark_upnp_resync` (`include`, `script`, `/usr/lib/ark/fw4-upnp-resync.sh`, `fw4_compatible=1`, `reload=1`). | **Conflito de ordem no `postinst`:** No `S10boot`, roda em ordem alfabética (item 8), mas no `Makefile:L140-144` o `postinst` executa na ordem **invertida**: `theme -> upnp -> leds -> uhttpd -> dhcp-sanitize` (e nunca roda `doctor`, `mwan3`, `ntp-clock`, `wifi`). |
| 9 | `99-ark-router-wifi` | 261 | Sai cedo se `ark_has_qca_wifi` (blindagem QSDK); mapeia `radio2`/`radio5`/`radio6`; ativa rádios/APs virgens (`country=BR`, SSID `ARK Router*`); otimiza 2.4G (`legacy_rates=0`, `dtim_period=1`, `multicast_to_unicast=0`), 5G (salva UNII-3 160->80), Wi-Fi 6 (`he_bss_color=128`, `he_spr_sr_control=3`, `iw_qos_map_set`, `disassoc_low_ack=0`, `wpa_group_rekey=0`, `max_inactivity=600`, `multicast_to_unicast=1` em 5G/6G); adiciona regra `mwan3.iot_alexa_mqtt`; **deleta `wireless.globals`** (L230); corrige SSIDs invertidos (duplicando lógica de `99-ark-router-dhcp-sanitize:L322-345`); chama `/etc/init.d/ark-hardware-tune start` síncrono (L258). | **a)** L258 chama `/etc/init.d/ark-hardware-tune start` durante `S10boot` — **antes** de `S11sysctl` (que depois sobrescreverá `vm.min_free_kbytes` e `sysctl.d`!), **antes** de `S20network` (interfaces WAN/Wi-Fi ainda não existem, logo RPS/qdiscs/AQL não encontram `phy*`/`pppoe-*`!) e **antes** de `S50sqm` (`F0-P1-06`). **b)** L179 escreve `he_twt_responder=0` (inexistente no schema `24.10`/`25.12`). **c)** L230 deleta `wireless.globals` incondicionalmente (destruindo configurações globais de terceiros). |

---

### 3.2 `/etc/ppp/ip-up.d/99-ark-mtu` vs `/etc/hotplug.d/iface/*` (Intercalação Stock + ARK)

#### Fluxo exato no evento de subida PPPoE (`netifd` + `pppd`):
1. `pppd` conclui IPCP (e separadamente IPV6CP em dual-stack) e executa `/lib/netifd/ppp-up` (e `/lib/netifd/ppp6-up`).
2. `ppp-up` (`openwrt-24.10`/`25.12`: L4-13) chama **`proto_send_update "$PPP_IPPARAM"`** (notifica assincronamente o `netifd` via ubus para marcar a interface `up` e disparar `/sbin/hotplug-call iface` com `ACTION=ifup`) e **imediatamente em seguida** (L15-20) executa síncrono `[ -x "$SCRIPT" ] && "$SCRIPT" "$@"` para cada script em `/etc/ppp/ip-up.d/*` — incluindo **`99-ark-mtu`** (que exige bit `0755`, garantido em `Makefile:L78`, **mas omitido no `chmod +x` do `postinst` em `Makefile:L130,L156`!** — `F0-P2-08`).
3. Em paralelo/logo após `proto_send_update`, o `netifd` executa `/sbin/hotplug-call iface` (source em subshell, ordem alfabética):

| Ordem | Script (`/etc/hotplug.d/iface/...`) | Origem | Ações / Filtros | Comportamento e Riscos de Corrida |
|---:|---|---|---|---|
| *(pré/paralelo)* | `/etc/ppp/ip-up.d/99-ark-mtu` | **ARK** | Invocado por `ppp-up` **e** `ppp6-up` (2× em dual-stack). Se não for Baby Jumbo (`1508/1500`), nem manual com `dev_mtu >= req+8`, nem `req_mtu <= 1500` com `phys_k_mtu >= req+8`, reduz `mtu` do kernel para `1492` se `cur > 1492`. | **Corrida com `05-ark-pppoe-babyjumbo`:** Como `proto_send_update` dispara `iface/ifup` assincronamente *antes* do loop `ip-up.d`, `99-ark-mtu` e `05-ark-pppoe-babyjumbo` executam quase simultaneamente. Se `req_mtu` não estiver setado (default vazio) e `lcp_mtu` negociou 1492, ambos concordam; em modo Baby Jumbo (`1508/1500`), `99-ark-mtu:L12` dá `exit 0`, evitando conflito com o probe DF do `05-ark-pppoe-babyjumbo`. |
| `00` | `00-netstate` | Stock (`netifd`) | `ifup` -> grava estado `up=1`, `ifname=$DEVICE` em `/var/state/network`. | Precisa rodar primeiro para `network_get_device`. |
| **`05`** | **`05-ark-pppoe-babyjumbo`** | **ARK** | `ifup` em `wan*`/`wwan*`/`pppoe-*`. Chama `ark_ensure_wan_mtu_fix()` (se alterar `mtu_fix`, faz `/etc/init.d/firewall reload` síncrono **antes** de `20-firewall`!), grava `ark-pppoe-padt record` (bg), garante piso físico `>= l3+8`, e lança `_ark_pppoe_probe_worker` (bg, `sleep 1`, testa DF 1500->1420, ajusta MTU, `ark_sync_lan_ipv6_ra_mtu`, `sleep 3; ark_ipv6_prefix_hygiene`). | Se `mtu` cair de 1500 para 1492 no worker (t+2s), `11-sqm` já terá configurado o CAKE com o MTU anterior (impacto baixo pois CAKE usa `overhead` L2, mas `ra_mtu` é sincronizado). |
| `10` | `10-qos` | Stock (`qos-scripts`, se instalado) | Legado; raro em imagens modernas. | — |
| `11` | `11-sqm` | Stock (`sqm-scripts`) | `ifup` -> `/usr/lib/sqm/run.sh stop $dev && start $dev`; `ifdown` -> `stop $dev`. **Recria do zero** qdiscs `cake` e `ifb4<dev>` sem os filtros ARK (`ctinfo`/`pedit` pref 2..5) e sem `cake_mq`! | **Dependência crítica de ordem:** `11-sqm` roda no slot `11`, e quem restaura filtros de ingress, `cake_mq`, BQL e RPS/GSO é **`98-ark-hardware-tune`** no slot `98`. Funciona para `pppoe-*` (pois `98` chama `_ark_ht_pppoe_ifup` com `ark_apply_ingress_voice_tin_filters` + `ark_promote_cake_mq` + `ark_sync_gaming_ports_and_bql`), **MAS** para WAN DHCP/Static (`eth1`/`wan`), `98-ark-hardware-tune:L106` chama `/etc/init.d/ark-hardware-tune start`, que chama `ark_apply_ingress_voice_tin_filters` e `ark_sync_gaming_ports_and_bql`, **e NÃO chama `ark_promote_cake_mq`!** (`F0-P1-07` — ver §4 Conflito #4). |
| `15` | `15-mwan3` | Stock (`mwan3`) | `ifup`/`ifdown`/`connected`/`disconnected` -> regras/rotas Multi-WAN. | Mesmo prefixo `15` que `15-ark-ipv6-hygiene`: `'a' < 'm'`, logo **`15-ark-ipv6-hygiene` roda ANTES de `15-mwan3`**. |
| **`15`** | **`15-ark-ipv6-hygiene`** | **ARK** | `ifup`/`ifupdate` em `wan*`/`lan` (debounce 3s). Chama `ark_sync_clat_p2p_routes`, `ark_ipv6_prefix_hygiene`, e em bg (`sleep 3`) repete ambos + `ark_sync_lan_ipv6_dns`. | Como `15-ark-ipv6-hygiene` roda **antes** de `15-mwan3`, rotas CLAT (`ip rule prio 895/900/902`, table `5200`) podem interagir com regras `mwan3` (`1000+`); as prioridades `895..902` ficam acima do `mwan3`, o que é intencional para tráfego CLAT. |
| `16` | `16-mwan3-user` | Stock (`mwan3`) | Executa `/etc/mwan3.user`. | Sanitizado contra restart indevido do AdGuardHome por `99-ark-router-dhcp-sanitize:L171-186`. |
| `20` | `20-firewall` | Stock (`fw4`/`fw3`) | `ifup`/`ifupdate` em interface com zona -> `fw4 -q reload` (zera e recria `inet fw4`, incluindo `15-ark-dscp-priority.nft` e rodando `run_includes` -> `fw4-upnp-resync.sh`). | **Atenção:** `fw4 reload` **apaga** `upnp_prerouting`, `upnp_forward` e `ark_gaming_ports` dentro de `inet fw4`, e em seguida `run_includes` dispara `fw4-upnp-resync.sh` (restaura `ark_gaming_ports` imediatamente e agenda `sleep 4; miniupnpd restart` se houver leases). **NÃO** apaga `inet ark_hybrid_ft` nem `inet ark_prio_devices` (tabelas separadas). |
| `20` | `20-ntpd` | Stock (ISC `ntpd`, opcional) | `ifup` `wan` -> `/etc/init.d/ntpd restart`. | — |
| **`30`** | **`30-wireguard-wan`** | **ARK** | `ifup`/`ifdown` em `wan*`/`pppoe-wan*` -> `/usr/sbin/ark-wireguard-wan-sync &` (sleep 1s, re-resolve endpoints DNS WireGuard/AmneziaWG). | Roda após `20-firewall` e `15-mwan3`, garantindo rotas/DNS atualizados. |
| `50` | `50-miniupnpd` | Stock (`miniupnpd`) | `ifup` (se rodando) -> só reinicia `miniupnpd` se `$DEVICE` diferir de `ext_ifname` em `/var/etc/miniupnpd.conf`. | Como em reconexão PPPoE `pppoe-wan` mantém o mesmo nome, `50-miniupnpd` dá `exit 0` e **não** restaura `upnp_prerouting` apagada por `20-firewall`! |
| **`55`** | **`55-ark-upnp-resync`** | **ARK** | `ifup` em `wan\|wan1\|wan2\|wan6` -> lock `/tmp/ark_upnp_resync.lock`, `sleep 4`, `/etc/init.d/miniupnpd restart`. | **Colisão de locks (`F0-P2-09`):** `20-firewall` já chamou `fw4-upnp-resync.sh` (lock `/tmp/ark_fw4_upnp_resync.lock`, `sleep 4`, `miniupnpd restart`), e `55-ark-upnp-resync` usa um **segundo lock distinto** (`/tmp/ark_upnp_resync.lock`, `sleep 4`, `miniupnpd restart`), disparando **dois restarts concorrentes** de `miniupnpd` ~4s após `ifup` da WAN! |
| **`95`** | **`95-ark-cache-invalidate`** | **ARK** | Qualquer evento `iface`: remove caches `/tmp/ark-*-cache.*`; se `wan*` `ifup` e `https-dns-proxy` rodando, faz reload/restart em bg. | Redundante com procd trigger do `https-dns-proxy` (`24.10`/`25.12`), mas útil no `19.07`. |
| **`98`** | **`98-ark-hardware-tune`** | **ARK** | `ifdown` PPPoE: remove `ifb4pppoe-*` órfã (L18-44). `ifup` PPPoE: via `ark_serialized_job /tmp/ark-hardware-tune` roda `_ark_ht_pppoe_ifup` (GRO/GSO/NAPI, `ark_hw_apply_rps_all`, voice-tin filters, `ark_promote_cake_mq`, `ark_sync_gaming_ports_and_bql`). `ifup` outras WANs físicas/LAN: dispara `/etc/init.d/ark-hardware-tune start &`. | **Lacuna (`F0-P1-07`):** Para WAN DHCP/Static (não-PPPoE), `ark-hardware-tune start` não chama `ark_promote_cake_mq`, perdendo promoção `cake_mq` após `11-sqm` recriar a fila no `ifup`. |
| **`99`** | **`99-ark-doctor`** | **ARK** | `ifup` (exceto `loopback`) -> `/usr/sbin/ark-doctor --auto &` (observacional, debounce 60s). | Seguro (non-blocking em `equipe-dashboard-control:L21-42`). |
| **`99`** | **`99-ark-led-wan`** | **ARK** | `ifup`/`ifdown` em `wan*\|lan\|rescue` -> `equipe-dashboard-control update-wan-led &`. | Seguro (`readonly` em `common.sh:L3462`). |

---

### 3.3 `/etc/hotplug.d/net/*` (Stock `00-sysctl` + 5 Scripts ARK)

Verificado no código: o projeto **não** inclui `/etc/hotplug.d/net/00-sysctl` próprio (confia no script stock de `base-files`, que em `ACTION=add` filtra linhas `net.*.<DEVICENAME>.*` em `/etc/sysctl.d/*.conf` e `/etc/sysctl.conf`).

| Ordem | Script (`/etc/hotplug.d/net/...`) | Origem | Ações / Interfaces | Comportamento e Interações |
|---:|---|---|---|---|
| `00` | `00-sysctl` | Stock (`base-files`) | `ACTION=add` -> reaplica chaves `net.*.$DEVICENAME.*` de `/etc/sysctl.d/*.conf` e `/etc/sysctl.conf`. | Como os arquivos `99-ark-*.conf` só usam chaves globais (`net.core.*`, `net.netfilter.*`, `net.ipv4.tcp_*`, `net.ipv6.conf.{all,default,lo}.*`), `00-sysctl` não interfere nem reaplica sysctls ARK por interface, exceto se o usuário colocar override por interface em `/etc/sysctl.conf`. |
| *(removido em 23.05+)* | `20-smp-tune` (`19.07`) / `20-smp-packet-steering` (`21.02`–`22.03`) | Stock (`netifd` legado) | Em `19.07`–`22.03`, gravava `rps_cpus`/`xps_cpus` no `net/add` **antes** de `90-ark-rps-tune`. | Em `19.07`–`22.03`, `90-ark-rps-tune` prevalece por ordem alfabética (`90 > 20`). Já em **`23.05`/`24.10`/`25.12`**, virou init `S25packet_steering` com trigger assíncrono `1000ms` — que roda **DEPOIS** de `90-ark-rps-tune` se o serviço não for desativado! |
| **`90`** | **`90-ark-rps-tune`** | **ARK** | `add`/`bind` (ignora `lo\|br-*\|veth*\|mld-wifi*\|soc[0-9]*`). Desliga `power/control` e `iw power_save` (salvo QSDK); suprime IPv6 link-local na porta física PPPoE; aplica RPS/XPS/rxhash/latência; se Wi-Fi (`!QCA`), `(sleep 1; ark_hw_apply_wifi_aql) &`; se `pppoe*\|ifb*\|lan*\|wan*\|eth*...`, `(sleep 1; /etc/init.d/ark-hardware-tune reload) &`. | **Atenção:** Em `add` de `pppoe-wan`, dispara **ao mesmo tempo** `iface/98-ark-hardware-tune` (`_ark_ht_pppoe_ifup`) e `net/90-ark-rps-tune` (`sleep 1; /etc/init.d/ark-hardware-tune reload`). Ambos usam `ark_serialized_job /tmp/ark-hardware-tune` — **PORÉM** `ark_serialized_job` (`serialized-job.sh:L21-38`) guarda apenas um marcador `.pending` e re-executa o **worker do detentor atual do lock** (`"$worker" "$@"`), e não o worker que enfileirou `.pending`! Se `_ark_ht_pppoe_ifup` detiver o lock quando `ark-hardware-tune reload` chegar, `ark-hardware-tune reload` recebe exit `75`, sai, e quem roda de novo é `_ark_ht_pppoe_ifup` (e vice-versa: se `ark_hardware_tune_apply` detiver o lock, `_ark_ht_pppoe_ifup` — que inclui `ark_promote_cake_mq` — é **descartado** e substituído por segunda execução de `ark_hardware_tune_apply`, que **não** chama `ark_promote_cake_mq`!). (**`F0-P0-05`**) |
| **`95`** | **`95-ark-cache-invalidate`** | **ARK** | Qualquer ação `net`: apaga caches `/tmp/ark-*-cache.*`. | Leve e idempotente. |
| **`98`** | **`98-ark-mlo-bridge`** | **ARK** | `add`/`bind` em `mld[0-9]*` (ignora QSDK `ark_has_qca_wifi` e MAC `00:00:00:00:00:00`): vincula interface MLD Wi-Fi 7 `mac80211` à `br-lan`. | Protegido contra interfaces dummy `mld-wifi*` do Predator T7. |
| **`99`** | **`99-ark-doctor`** | **ARK** | `add`/`bind` em `phy*\|wlan*\|ath*\|ra*\|br-lan`: `(sleep 2; /usr/sbin/ark-doctor --auto) &`. | Seguro (coalescido em 0ms se lock ocupado + debounce 60s). |
| **`99`** | **`99-ark-led-wan`** | **ARK** | `add`/`remove`/`change` (ignora virtuais/Wi-Fi): `equipe-dashboard-control update-wan-led &`. | Ver `F0-P2-06` (drift com `99-ark-router-leds`). |

---

### 3.4 `/etc/hotplug.d/firewall/99-ark-doctor`, `/etc/nftables.d/15-ark-dscp-priority.nft`, `odhcp6c.user.d`, `sysctl.d` e `fw4-upnp-resync.sh` / `fw3-resync.sh`

1. **`/etc/hotplug.d/firewall/99-ark-doctor` (7 linhas):**
   - Chama `/usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &`.
   - **Fato upstream verificado (`F0-P1-01`):** No `fw3` (`19.07`/`21.02`), `firewall3/utils.c:L763-799` chamava `/sbin/hotplug-call firewall`. No **`fw4` (`22.03`–`25.12`)**, não existe nenhuma invocação a `/sbin/hotplug-call firewall` (`fw4`, `main.uc`, `fw4.uc`, `firewall.init`). Portanto, em OpenWrt `22.03`–`25.12`, este arquivo é **código morto** em reloads manuais do firewall (no `ifup`, `iface/99-ark-doctor` cobre o evento; em `fw4 reload` puro, nada aciona o Doctor — para rodar no `fw4`, precisaria ser acionado via `fw4-upnp-resync.sh` ou UCI `config include` `type='script'`).
2. **`/etc/nftables.d/15-ark-dscp-priority.nft` (152 linhas):**
   - **Como o `fw4` inclui:** Em `firewall4/root/usr/share/firewall4/templates/ruleset.uc:L104`, o `fw4` emite `include "/etc/nftables.d/*.nft"` **dentro** de `table inet fw4 { ... }`, após `flowtable ft`, helpers e sets UCI, e **antes** das chains base (`input`, `forward`, `output`, `srcnat`, `mangle_*`).
   - **Objetos criados dentro de `table inet fw4`:**
     - Sets dinâmicos `ark_bulk_v4` (L5-10) e `ark_bulk_v6` (L12-17), tamanho `2048`, `timeout 10s`.
     - `chain ark_dscp_prerouting` (L19-116): `type filter hook prerouting priority mangle - 5;` (**-155**, antes de `mangle_prerouting` `-150` e `dstnat` `-100` e `filter` `0`). Faz wash de WAN (`iifname != { "lo", "br-*" }`), demote dinâmico CS1 (>128MB & >5MB/s em 80/443), fast-path exit WAN TCP, anti-hijack de elefantes (>2MB & avgpkt>600B), restauração bidirecional via `ct mark & 0xff`, L4S ECT(1)->CS4, ICMP/DNS/NTP/DHCP->CS6, TCP SYN/RST->CS5, WebRTC->AF41, VoIP/Gaming->CS4, P2P->CS1 e persistência no `ct mark`.
     - `chain ark_dscp_output` (L118-144): `type filter hook output priority mangle - 5;` (**-155**). Prioriza ICMP/DNS/DoH (`skuid 65534` `nobody` porta 443 -> CS6) e TCP control local -> CS5.
     - `chain ark_cone_nat` (L146-151): `type nat hook postrouting priority srcnat - 5;` (**+95**, **antes** de `chain srcnat` `+100` do `fw4`). Aplica `oifname != { "lo", "br-*", "wlan*", ... } meta nfproto ipv4 meta l4proto udp masquerade persistent` (EIM Cone NAT). **Efeito colateral relevante:** Como roda na prioridade `95` (< `100` do `fw4 srcnat`), qualquer pacote UDP IPv4 saindo pela WAN dá match na `ark_cone_nat` primeiro, **impedindo** que regras UCI `config nat` (`snat`) customizadas de UDP ou `masquerade` específica de zona no `fw4` (`priority 100`) sejam alcançadas para UDP, e aplicando `masquerade persistent` inclusive se o usuário desativou `masq` numa zona WAN (ex.: roteamento puro / DMZ / IP público roteado)! (`F0-P1-08`).
3. **`/etc/odhcp6c.user.d/10-ark-ipv6-hygiene` (16 linhas):**
   - Chamado por `/lib/netifd/dhcpv6.script:L249-251` em `openwrt-22.03`..`25.12` (subshell `(. "$f" "$@")`, não exige `+x`). Em `bound|updated|rebound|ra-updated|informed`, dispara em background `ark_ipv6_prefix_hygiene; sleep 2; ark_ipv6_prefix_hygiene`.
   - **Nota de compatibilidade:** Em `openwrt-19.07` e `21.02`, `dhcpv6.script` lê apenas `/etc/odhcp6c.user` (não existe o loop `.user.d/*`), mas `iface/15-ark-ipv6-hygiene` atua como rede de segurança nos eventos `ifup`/`ifupdate`.
4. **`/etc/sysctl.d/99-ark-conntrack.conf` e demais arquivos `99-ark-*.conf` (Ordem Alfabética vs. Stock):**
   - `/etc/init.d/sysctl` (`START=11`) executa `apply_defaults()` e depois `for CONF in /etc/sysctl.d/*.conf /etc/sysctl.conf; do sysctl -e -p "$CONF"; done` em ordem lexicográfica:
     1. `10-default.conf` (stock `base-files`)
     2. `11-br-netfilter.conf` (stock `kmod-br-netfilter`)
     3. `11-nf-conntrack.conf` (stock `kmod-nf-conntrack`: `acct=1`, `established=7440`, `udp=60`, `udp_stream=180`)
     4. `12-tcp-bbr.conf` (stock `kmod-tcp-bbr`: `tcp_congestion_control=bbr`)
     5. `50-adguardhome.conf` (stock **`25.12`**: `rmem_max=7500000`, `wmem_max=7500000`)
     6. **`99-ark-conntrack-max.conf`** *(gerado dinamicamente por `system.sh:L1460`, mas **apagado** por `common.sh:L778`!)*
     7. **`99-ark-conntrack.conf`** *(empacotado no repo, sobrescrito/deletado por `system.sh:L1466,L1471,L1583,L1589`)*
     8. **`99-ark-hardware-tune.conf`** *(gerado por `system_hardware_leds.sh:L1452`)*
     9. **`99-ark-memory.conf`** *(gerado por `system.sh:L1607`)*
     10. **`99-ark-performance.conf`** *(gerado por `network.sh:L2156`)*
     11. **`99-ark-router-disable-ipv6.conf`** *(gerado por `network_ipv6_mwan.sh:L1895`)*
     12. `/etc/sysctl.conf` (override do usuário — vence todos).
   - **Problema de ordenação alfabética:** Veja §4 (Conflitos #2 e #3) — `99-ark-conntrack.conf` perde para `99-ark-hardware-tune.conf` (`'c' < 'h'`), que perde para `99-ark-memory.conf` (`'h' < 'm'`) e `99-ark-performance.conf` (`'m' < 'p'`), e `S98ark-hardware-tune` depois sobrescreve em memória vários deles no boot!
5. **`/usr/lib/ark/fw4-upnp-resync.sh` e `/usr/lib/ark/fw3-resync.sh` — Mapa de Chamadores:**
   - **`fw4-upnp-resync.sh`** (registrado em UCI `firewall.ark_upnp_resync` como `type='script'`, `fw4_compatible='1'`, `reload='1'`):
     - Quem registra na UCI: `99-ark-router-upnp:L49-53`, `system.sh:L493-497` (`upnp_save`), `sqm.sh:L575-580` (`ark_sync_gaming_ports_and_bql`).
     - Quem chama: (1) **`fw4` (`main.uc:L118-135`)** via `run_includes()` em todo `fw4 start`/`reload`/`restart` (faz `. '/usr/lib/ark/fw4-upnp-resync.sh'` com função `config()` envenenada — corretamente respeitada pelo script, que não faz `exit` no topo nem chama `uci`/`functions.sh`); (2) `99-ark-router-upnp:L56` diretamente via `.`.
     - O que faz: restaura `/tmp/ark_gaming_ports.nft` (se `/tmp/ark_sqm_gaming_ports.state` existir e chain `ark_gaming_ports` sumiu) e agenda `sleep 4; /etc/init.d/miniupnpd restart` se houver leases válidos sem regras `dnat` em `upnp_prerouting`.
   - **`fw3-resync.sh`** (registrado em UCI `firewall.ark_fw3_resync` como `type='script'`, `reload='1'`):
     - Quem registra na UCI: `hw-tune.sh:L1512-1516` (`_ark_ensure_fw3_resync_include`, chamado em `ark_sync_hybrid_flow_offload_fw3` e `ark_sync_priority_devices_fw3`) e `sqm.sh:L614-618` (`ark_sync_gaming_ports_and_bql` branch `fw3`).
     - Quem chama: **`fw3`** (`firewall3` `includes.c`) em todo `fw3 start`/`reload`/`restart`. Sai imediatamente se `fw4` existir (L6-7). Re-executa `/tmp/ark_gaming_ports_fw3.sh`, `/tmp/ark-prio-devices-fw3.sh` e `/tmp/ark-hybrid-offload-fw3.sh`.

---

## 4. Matriz de Conflitos de Sobrescrita Cruzada (*Cross-Script Clobbering*)

Todos os conflitos abaixo foram comprovados diretamente nos arquivos-fonte (zero hipóteses).

| ID | Sev | Subsistema / Recurso | Lado A (`arquivo:linhas`) | Lado B (`arquivo:linhas`) | Mecanismo Real de Sobrescrita | Correção Sugerida |
|---|---|---|---|---|---|---|
| **F0-P0-04** | **P0** | **RPS, `rps_flow_cnt` & afinidade NAPI / `mt76-tx`** | `S25packet_steering` stock (`openwrt-24.10`/`25.12` `netifd/files/etc/init.d/packet_steering:L10-25` + `packet-steering.uc`) acionado em todo `network`/`firewall` reload e `interface.*` (+1s) | `hw-tune.sh:L1381-1399` (`ark_sync_packet_steering`), `ark-hardware-tune:L360-374`, `net/90-ark-rps-tune:L52-79` | `ark_sync_packet_steering()` seta `network.globals.packet_steering=1` (valor que **habilita** `packet-steering.uc` no `24.10`/`25.12`!) e apenas chama `/etc/init.d/packet_steering stop; disable`. Se o serviço ainda estiver ativo (ex.: 1º boot entre `S25` e `S98`, ou após upgrade/re-enable), qualquer `firewall reload` ou `interface.*` dispara `packet-steering.uc` 1s depois e **sobrescreve** a topologia RPS desacoplada do ARK e o `taskset` de `mt76-tx`/`napi/*`. Além disso, em `24.10`/`25.12` o init stock lê `network.@globals[0].packet_steering`, e `stop` em `procd` não garante que não haja corrida antes de `S98`. | Quando `ark-hardware-tune` assumir controle do RPS/NAPI, setar `network.globals.packet_steering='0'` (ou manter flag ARK separada em `equipe_dashboard.settings.sqm_packet_steering`), parar/desabilitar `packet_steering` já em `uci-defaults` e em `postinst`, e só habilitar `packet_steering=1` quando `ark-hardware-tune` não existir. |
| **F0-P0-05** | **P0** | **Serialização de hotplug `ark-hardware-tune` (`cake_mq` perdido em PPPoE `ifup`)** | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86-88` (`ark_serialized_job /tmp/ark-hardware-tune _ark_ht_pppoe_ifup ...`) | `root/etc/hotplug.d/net/90-ark-rps-tune:L91` (`sleep 1; /etc/init.d/ark-hardware-tune reload` -> `ark_serialized_job /tmp/ark-hardware-tune ark_hardware_tune_apply`) + `root/usr/lib/ark/serialized-job.sh:L6-38` | Ambos os scripts compartilham o **mesmo** path de lock `/tmp/ark-hardware-tune`, mas passam **workers diferentes**! Em `serialized-job.sh:L21-25`, quando chega um concorrente, ele apenas faz `mkdir "$job.pending"` e retorna `75` sem executar seu worker; quem executa de novo no loop `while` é o **worker do dono original do lock**. Se `ark_hardware_tune_apply` (que **não** chama `ark_promote_cake_mq`) estiver com o lock quando `_ark_ht_pppoe_ifup` chegar, `_ark_ht_pppoe_ifup` é silenciosamente descartado. Inversamente, se `_ark_ht_pppoe_ifup` detiver o lock, um `ark-hardware-tune reload` completo é descartado! | Usar locks distintos por worker (ou fazer `ark_hardware_tune_apply` sempre invocar `ark_promote_cake_mq` e eliminar o worker divergente no mesmo lock). |
| **F0-P0-06** | **P0** | **`nf_conntrack_max` (Capacidade de Rede vs. Higiene Pós-Upgrade / Boot)** | `root/usr/lib/ark/modules/system.sh:L1451-1460` (`network_capacity_save` — botão UI "Salvar Capacidade de Rede") grava `/etc/sysctl.d/99-ark-conntrack-max.conf` | `root/usr/lib/ark/common.sh:L778` (`ark_post_upgrade_hygiene` chamada em **todo** `ark-hardware-tune` `L428` e em `doctor --fix` `L2632`) executa `rm -f /etc/sysctl.d/99-ark-conntrack-max.conf`! E `system_hardware_leds.sh:L1452-1454` grava `nf_conntrack_max` em `99-ark-hardware-tune.conf`. | O usuário configura `nf_conntrack_max` pela UI (`network-capacity-save`) -> grava `99-ark-conntrack-max.conf`. Na próxima execução de `ark-hardware-tune` (qualquer `ifup`, `net/add`, boot) ou `doctor --fix`, `ark_post_upgrade_hygiene` **apaga** `99-ark-conntrack-max.conf`! No próximo boot (`S11sysctl`), o limite escolhido pelo usuário desaparece (ou é sobrescrito por `99-ark-hardware-tune.conf`, que ordena depois de `conntrack-max` mesmo se o arquivo existisse: `'c' < 'h'`). | Persistir `nf_conntrack_max` escolhido pelo usuário em UCI (`equipe_perf.settings.conntrack_max`) e fazê-lo respeitar em `99-ark-hardware-tune.conf`, removendo a divergência entre `99-ark-conntrack-max.conf` e `common.sh:L778`. |
| **F0-P1-07** | **P1** | **`cake_mq` Egress após `11-sqm` em WAN DHCP/Static (não-PPPoE)** | `11-sqm` stock (`sqm-hotplug:L28-35`) recria `qdisc cake` no `ifup` da WAN | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L106` -> `/etc/init.d/ark-hardware-tune:L406-420` | No `ifup` de WAN PPPoE, `98-ark-hardware-tune:L67` chama `ark_promote_cake_mq`. Mas em WAN Ethernet DHCP/Static (justamente os dispositivos multi-queue elegíveis a `cake_mq` no egress, ex.: NICs PCIe `igc`/`igb`/`ixgbe` no `25.12`!), `98-ark-hardware-tune` cai na L106 (`/etc/init.d/ark-hardware-tune start`), cujo bloco L406-420 chama `ark_apply_ingress_voice_tin_filters` e `ark_sync_gaming_ports_and_bql`, **mas omite `ark_promote_cake_mq`** — deixando a interface rebaixada de `cake_mq` para `cake` single-queue até o usuário salvar o SQM novamente. | Chamar `command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq 2>/dev/null \|\| true` em `root/etc/init.d/ark-hardware-tune:L415` (ou na `98-ark-hardware-tune` após `ark-hardware-tune start`). |
| **F0-P1-09** | **P1** | **`nf_conntrack_udp_timeout` / `_stream` & `net.core.dev_weight` / `netdev_budget` (Gaming Ports vs. `ark-hardware-tune` vs. `99-ark-conntrack.conf` vs. `system_hardware_leds.sh`)** | `sqm.sh:L450,L622-623` (`ark_sync_gaming_ports_and_bql`: seta `dev_weight=256`, `netdev_budget=1200`, `udp_timeout=60`, `udp_timeout_stream=240`) | `root/etc/sysctl.d/99-ark-conntrack.conf:L8-9` (`udp=30/120`); `system.sh:L1466` (`udp=30/120`); `system_hardware_leds.sh:L1458-1460,L1480-1481,L1528` (`dev_weight=64, budget=300` em mid/low; `udp=30/120`); `ark-hardware-tune:L241-255,L304-305` (`dev_weight=64, budget=300` em mid/low) | **1)** Em roteador Low/Mid-Spec (`<=512MB`) com SQM + Gaming Ports ativo, `ark-hardware-tune:L304-305` aplica `dev_weight=64, budget=300` e 110 linhas depois chama `ark_sync_gaming_ports_and_bql` (L416), que sobrescreve incondicionalmente para `dev_weight=256, budget=1200` mesmo em hardware single-core/128MB (induzindo softirq starvation)! **2)** Se o usuário clicar em `network-capacity-save` (`system.sh:L1466`), regrava `99-ark-conntrack.conf` com `udp=30/120` sem `nf_conntrack_acct=1` (quebrando `ct bytes` do `15-ark-dscp-priority.nft` até `ark-hardware-tune` rodar em `S98`!). E em `system.sh:L1583` (`system-perf-save`), regrava `99-ark-conntrack.conf` **removendo** `nf_conntrack_acct=1`, `udp_timeout` e `udp_timeout_stream`! | **1)** Em `sqm.sh:L450`, só elevar `dev_weight=256`/`netdev_budget=1200` se `mem_kb > 524288 && cpu_cores >= 2`. **2)** Em `system.sh:L1466,L1583`, preservar sempre `net.netfilter.nf_conntrack_acct=1` e respeitar os timeouts `60/240` quando `gaming_ports=1`. |
| **F0-P1-10** | **P1** | **`rmem_max`/`wmem_max`/`tcp_ecn`/`tcp_congestion_control` (`TCP Turbo` vs. `ark-hardware-tune` vs. `system-hardware-tune` vs. `50-adguardhome.conf`)** | `network.sh:L2119-2185` (`wan-optimize` `tcp_turbo=0/1`: cria/apaga `/etc/sysctl.d/99-ark-performance.conf` e restaura snapshot `rmem_max=212992`, `tcp_ecn=0`, `cca=cubic`, `fastopen=1`) | `ark-hardware-tune:L68-98,L225-290,L311-314` (sempre seta `rmem_max=1..32MB`, `tcp_ecn=2`, `tcp_fastopen=3`, `bbr`) e `system_hardware_leds.sh:L1452-1467,L1528,L1576` (`99-ark-hardware-tune.conf`, e depois chama `ark-hardware-tune reload`!) | **1)** Ao clicar em desativar `TCP Turbo` (`network.sh:L2170-2185`), o sistema restaura `rmem_max=212992`, `tcp_ecn=0`, `cca=cubic` — mas no próximo hotplug/boot `ark-hardware-tune` **re-impõe** `rmem_max=16MB`, `tcp_ecn=2`, `tcp_fastopen=3`, `bbr` sem checar `tcp_turbo`! **2)** `system-hardware-tune` (`system_hardware_leds.sh:L1378-1406`) calcula `rmem=1MB` (tier `standard` 256–512MB) e grava `99-ark-hardware-tune.conf`, mas na L1576 chama `/etc/init.d/ark-hardware-tune reload` que aplica `tcp_buf=4MB` (`Mid-Spec`) em memória, criando divergência imediata entre o arquivo `.conf` (que aplica `1MB` em `S11sysctl`) e o runtime pós-`S98` (`4MB`). **3)** Em `system.sh:L1456` (`network_capacity_save`), trocar `tcp_congestion_control` para `cubic` só roda `sysctl -w` em memória (não persiste em `.conf` e é sobrescrito de volta para `bbr` pelo `ark-hardware-tune:L97` no próximo reload/boot!). | Unificar a fonte de verdade de sysctls de rede: `ark-hardware-tune` deve respeitar `equipe_perf.settings.tcp_cc` e o estado de `tcp_turbo`, e `system_hardware_leds.sh` deve usar os mesmos limites de tier que `ark-hardware-tune`. |
| **F0-P1-11** | **P1** | **Qdisc `mq` + `fq_codel` nas portas LAN (`ark-hardware-tune` vs. `ark_sync_lan_selective_offload` vs. `ark_sync_gaming_ports_and_bql`)** | `root/etc/init.d/ark-hardware-tune:L378-403` (instala `root handle 1: mq` + `parent 1:N fq_codel target 5ms memory_limit $qdisc_mem`) | `root/usr/lib/ark/modules/sqm.sh:L1540-1548` (`ark_sync_lan_selective_offload`: `tc qdisc replace dev "$br_name" root fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn`) chamado na L418 do próprio `ark-hardware-tune`! | Em toda execução de `ark-hardware-tune` com SQM ativo: (1) L389-393 instala `root mq` + sub-filas `fq_codel target 5ms` em todas as portas `eth*`/`lan*`; (2) L416 (`ark_sync_gaming_ports_and_bql`) ajusta `eth0` `mq` para `target 5ms`; (3) L418 (`ark_sync_lan_selective_offload`) **destrói** o `root mq` de toda porta escrava de `br-lan` (`eth*`/`lan*`) substituindo-o por um único **`root fq_codel` single-queue** com `target 10ms` (sem `memory_limit` — default 32MB mesmo em roteadores de 128MB!), anulando o multi-queue TX da NIC LAN e dobrando o `target` de 5ms para 10ms! | Em `ark_sync_lan_selective_offload` (`sqm.sh:L1547`), preservar `root mq` quando presente (atualizando apenas as folhas `parent 1:*`) e repassar `memory_limit` proporcional à RAM + `target 5ms` consistente com `ark-hardware-tune`. |
| **F0-P1-12** | **P1** | **`multicast_to_unicast` em 2.4 GHz (IGMP Snooping toggle vs. `99-ark-router-wifi` / `wifi-iot-optimize` / `doctor --fix`)** | `root/usr/lib/ark/modules/network.sh:L1215-1220` (`lan-igmp-snooping 1`): seta `multicast_to_unicast=1` em **TODAS** as `wifi-iface` (inclusive 2.4 GHz!) | `99-ark-router-wifi:L119`, `wifi.sh:L1418` (`wifi-iot-optimize`), `system_hardware_leds.sh:L1512-1520` e `doctor.sh:L2116-2120` (impõem `multicast_to_unicast=0` em 2.4 GHz para não quebrar mDNS/SSDP de IoT/Alexa, e `1` apenas em 5/6 GHz) | Clicar em ativar IGMP Snooping na UI LAN (`network.sh:L1216-1218`) sobrescreve `multicast_to_unicast=1` nos APs 2.4 GHz (e nem chama `wifi reload`, ficando pendente até o próximo reload). Em seguida, `ark-doctor --fix` (ou `system-hardware-tune` em modo AP) reverte 2.4 GHz para `0`, criando ping-pong de configuração. | Filtrar por banda em `network.sh:L1216-1219` (igual a `system_hardware_leds.sh:L1508-1520`: `0` em `2g`, `1` em `5g`/`6g`). |
| **F0-P1-13** | **P1** | **`irqbalance` (Habilitação inoperante sem UCI `enabled=1` + conflito com `ark_hw_tune_irq_affinity`)** | `system_hardware_leds.sh:L1301-1303` e `network.sh:L2272-2273` (`wan-optimize`) chamam `/etc/init.d/irqbalance enable && start/restart` **SEM** setar `irqbalance.irqbalance.enabled='1'` | `irqbalance.init:L14-17` stock (`config_get_bool enabled irqbalance enabled 0; [ "$enabled" -gt 0 ] \|\| return 0`) + `hw-tune.sh:L642-790` (`ark_hw_tune_irq_affinity` chamada por `ark-hardware-tune` em `S98`) | **1)** O pacote stock `irqbalance` vem com `option enabled '0'` em `/etc/config/irqbalance`. Somente `sqm.sh:L2148` (`irqbalance-toggle`) seta `irqbalance.irqbalance.enabled=1`; `system_hardware_leds.sh:L1302-1303` e `network.sh:L2272-2273` habilitam o init mas o daemon **sai imediatamente com exit 0 sem iniciar** — enquanto `doctor.sh:L2450` e `network.sh:L2039` reportam `irqbalance_active=1` só porque o symlink existe! **2)** Quando `irqbalance` **está** realmente rodando (ativado via `sqm.sh:L2148`), a cada `interval=10s` ele **sobrescreve** toda a afinidade de IRQ gravada por `ark_hw_tune_irq_affinity` em `S98ark-hardware-tune`, destruindo o isolamento CPU1/CPU2/CPU3 sem `banirq` nem `banned_cpulist`! | Quando `ark-hardware-tune` gerencia afinidade de IRQ (`ark_hw_tune_irq_affinity`), desabilitar `irqbalance` (ou configurar `banirq` para IRQs de rede/Wi-Fi). Nos locais que realmente pretendem iniciar `irqbalance`, setar `uci set irqbalance.irqbalance.enabled='1' && uci commit irqbalance` e corrigir a detecção de ativo para checar `pidof irqbalance`. |
| **F0-P1-14** | **P1** | **Dual-DoH (`https-dns-proxy`) vs. SQM (`dns-turbo-doh` vs. `ark_promote_cake_mq` / `doctor --fix`)** | `system.sh:L1220-1264` (`dns-turbo-doh 1`: permite ao usuário ligar Dual-DoH livremente na UI mesmo com SQM ativo, gravando `dns_doh_enabled=1`) | `sqm.sh:L68-118` (`ark_sync_sqm_gaming_dns`, chamada em todo `ark_promote_cake_mq` — inclusive em reconexão PPPoE `98-ark-hardware-tune:L67`!) e `doctor.sh:L2657-2697` (`--fix`) | O usuário liga Dual-DoH no card de DNS (`dns-turbo-doh 1`) -> funciona até a próxima reconexão PPPoE, salvamento de SQM ou `ark-doctor --fix`. Assim que `ark_promote_cake_mq` ou `doctor --fix` roda com SQM ativo (sem AdBlock Cloud/AdGuardHome), ele **desativa silenciosamente** `dns_doh_enabled=0`, para/desabilita `https-dns-proxy` e sobrescreve `dhcp.@dnsmasq[0].server` com `1.1.1.1` / `2001:4860:4860::8888` sem salvar os servidores DNS personalizados do usuário (`saved_*`)! (Viola preservação de estado e cria clobber silencioso da escolha do usuário.) | Ou bloquear `dns-turbo-doh 1` com aviso claro quando SQM estiver ativo, ou (melhor) respeitar uma opção explícita do usuário (`dns_doh_user_force` / não desligar DoH em hotplug silencioso, apenas alertar no Doctor) e sempre preservar `saved_dns_servers`. |
| **F0-P1-15** | **P1** | **Opções Wi-Fi `wifi reload`/`wifi reconf` vs. AQL/AQM (`debugfs`) e `wifi6_accel=0`** | `wifi.sh` (`wifi-dfs-optimize` L1462/1467, `wifi-roaming` L1719/1736, `wifi-mesh` L1869/1897, `country` L2585 e demais 12 chamadas em L481–L2394 que executam `wifi reload` **sem** `_ark_wifi_resync_aql`) + `wifi.sh:L2567-2573` (`wifi-wifi6-toggle 0`) | `hw-tune.sh:L1948-2133` (`ark_hw_apply_wifi_aql`) e `root/etc/init.d/ark-hardware-tune:L54-61` | **1)** Em `wifi.sh:L2571`, desligar `wifi6_accel=0` escreve `echo 0 > $phy/airtime_flags`, mas **na linha seguinte (L2573)** agenda `(sleep 1; wifi reload; sleep 3; /etc/init.d/ark-hardware-tune reload)`. Se o SQM estiver desligado, `ark_tune_wifi_aql` chama `ark_hw_apply_wifi_aql "restore"` — e em `hw-tune.sh:L1955` o guard `[ "$accel_en" = "0" ] && return 0` é **pulado** quando `mode == "restore"`, fazendo a L2051 **regravar `airtime_flags=3` e `aql_enable=1`**, desfazendo o toggle do usuário 4 segundos depois! **2)** Nos ramos de `wifi.sh` que chamam `wifi reload` sem `_ark_wifi_resync_aql` (como `country` L2585 e `wifi-dfs-optimize` L1462/1467), se o driver recriar o phy ou alterar largura (ex.: 160->80 MHz), os limites AQL/AQM ficam desalinhados com a nova largura (salvo se houver `net/add` -> `90-ark-rps-tune`). | Em `hw-tune.sh:L1955`, não reescrever `airtime_flags=3`/`aql_enable=1` quando `wifi6_accel=0` (em modo `restore`, restaurar padrões do kernel em vez de reativar `airtime_flags=3`). E centralizar `wifi reload` num helper que re-sincronize AQL após estabilização (inclusive pós-CAC). |
| **F0-P1-16** | **P1** | **`ark-doctor --auto` (seguro) vs `ark-doctor --fix` (religa `flow_offloading` quebrando Full Cone / Jool NAT64)** | `hotplug.d/{iface,net,firewall}/99-ark-doctor` + cron (`--auto`) e `doctor.sh:L615-625` (`--fix`) | `doctor.sh:L3076-3158` (`handle_doctor`), `common.sh:L3446-3460`, `system_hardware_leds.sh:L1264-1275` | **`--auto` verificado como CORRETO (sem clobber):** `doctor.sh:L3094-3096` força `_auto_fix=0` sempre que `--auto` está presente (mesmo `--auto --fix`), `L3102` força `_auto_fix=0` em `doctor-run`, e `equipe-dashboard-control:L22-41` sai em 0ms se `ark-doctor.lockdir` ou `ark_mutation.lock` existir. **Bug real em `--fix`:** `doctor.sh:L615-625` religa automaticamente `flow_offloading=1` (e `flow_offloading_hw=1` se PPE) quando não há SQM/MWAN/limits e `flow_offload_user_disabled != 1`. Porém `network.sh:L2216-2218` (quando Full Cone desativa offload) e `99-ark-router-dhcp-sanitize:L496-497` não setam `flow_offload_user_disabled`, e `doctor.sh:L615` **não checa `fullcone_active` nem `ipv6_only` (Jool NAT64)** (diferente de `system_hardware_leds.sh:L1264-1275`) — quebrando Full Cone NAT e Jool NAT64 após `--fix`. | Adicionar em `doctor.sh:L615` as mesmas guardas de `system_hardware_leds.sh:L1264-1275`: não religar `flow_offloading` quando `fullcone_active=1` (ou `einat`) ou `equipe_dashboard.ipv6.mode=ipv6_only`. |

---

## 5. Achados Consolidados da Fase 0

| ID | Sev | Arquivo(s):Linhas | Resumo | Referência Primária |
|---|---|---|---|---|
| **F0-P0-01** | **P0** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L34-37`, `root/usr/lib/ark/common.sh:L1811,L1823` | Grava `dhcp.odhcpd.piodir` (opção do `25.12`) mas não `piofolder` (única opção reconhecida pelo `odhcpd` `b14cf98c` no `openwrt-24.10`), desativando depreciação RFC 9096 no `24.10`. | [`odhcpd` 24.10 `src/config.c:L224,L405`](https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c) vs [`25.12` `src/config.c:L234,L470`](https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c) |
| **F0-P0-02** | **P0** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L142-144,L207-210` | No `openwrt-25.12`, `AdGuardHome 1.0.1` roda em `ujail` montando RW apenas `$config_dir`, `$work_dir` e `jail_mount_rw`; injetar `/tmp/adguardhome/{querylog.json,stats.db}` sem `jail_mount_rw='/tmp/adguardhome'` falha dentro da jail; além disso `--logfile syslog` já existe na L71 do init, tornando L142 no-op. | [`adguardhome.init` (`openwrt-25.12`):L71,L86-95](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init) |
| **F0-P0-03** | **P0** | `root/etc/init.d/ark-netwatch:L13-20`, `Makefile:L132-139,L158-165` | `S97ark-netwatch` valida `now_ts >= stop_at` **antes** de `S98sysntpd` (NTP) e `Makefile:postinst` não habilita `S01ark-clock-preserver`; relógio adiantado por `S00sysfixtime` desliga permanentemente o NetWatch no boot (`enabled='0'`). | [`sysfixtime` (`openwrt-25.12`):L10-18,L37-44](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysfixtime) e [`ntpd-hotplug`:L8-12](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/files/ntpd-hotplug) |
| **F0-P0-04** | **P0** | `root/usr/lib/ark/hw-tune.sh:L1380-1399`, `root/etc/init.d/ark-hardware-tune:L374` | `ark_sync_packet_steering()` escreve `network.globals.packet_steering=1` (habilitando `packet-steering.uc` no `24.10`/`25.12`), gerando corrida e sobrescrita de `rps_cpus`/`napi/*`/`mt76-tx` contra `S25packet_steering` e seus triggers `network`/`firewall`/`interface.*` (+1s). | [`packet_steering` (`openwrt-25.12`):L10-25](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering) e [`packet-steering.uc`:L15-34,L55,L70-85](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc) |
| **F0-P0-05** | **P0** | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L86-88`, `root/etc/hotplug.d/net/90-ark-rps-tune:L91`, `root/usr/lib/ark/serialized-job.sh:L6-38` | Dois workers distintos (`_ark_ht_pppoe_ifup` vs `ark_hardware_tune_apply`) compartilham o mesmo lock `/tmp/ark-hardware-tune`; quando concorrem no `add`+`ifup` de `pppoe-wan`, o worker que chega segundo é descartado (`exit 75`) e o primeiro repete a si mesmo — descartando `ark_promote_cake_mq` ou o tune global. | [`hotplug-call` (`openwrt-25.12`):L14-18](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call) |
| **F0-P0-06** | **P0** | `root/usr/lib/ark/modules/system.sh:L1460`, `root/usr/lib/ark/common.sh:L778`, `root/etc/init.d/ark-hardware-tune:L428` | `network_capacity_save` persiste `nf_conntrack_max` em `/etc/sysctl.d/99-ark-conntrack-max.conf`, mas `ark_post_upgrade_hygiene` (rodada em todo `ark-hardware-tune` e `doctor --fix`) **deleta** esse mesmo arquivo, perdendo o ajuste do usuário no boot seguinte. | [`etc/init.d/sysctl` (`openwrt-25.12`):L41-43](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysctl) |
| **F0-P1-01** | **P1** | `root/etc/hotplug.d/firewall/99-ark-doctor:L1-7` | Código morto em `fw4` (`openwrt-22.03`–`25.12`): `firewall4` não chama `/sbin/hotplug-call firewall` (apenas `fw3` chamava). Além disso, `option reload '1'` em `firewall.ark_upnp_resync` (`99-ark-router-upnp:L53`, `system.sh:L497`, `sqm.sh:L580`) é marcada `UNSUPPORTED` no `fw4.uc:L3214`. | [`fw4` `sbin/fw4`](https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/sbin/fw4), [`fw4.uc:L3214`](https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/ucode/fw4.uc), [`fw3` `utils.c:L763-799`](https://raw.githubusercontent.com/openwrt/firewall3/4cd7d4f36bea731bf901cb067456f1d460294926/utils.c) |
| **F0-P1-02** | **P1** | `root/etc/init.d/ark-safe-shutdown:L8`, `root/etc/init.d/ark-netwatch:L6,L30-34` | Ordem de shutdown invertida: `K05ark-safe-shutdown` remonta USB `ro` **antes** de `K12ark-netwatch` executar `ark-netwatchd flush`, impedindo flush de telemetria persistente em USB no reboot/poweroff. | [`procd/rcS.c:L37,L186-187`](https://raw.githubusercontent.com/openwrt/procd/58eb263d5abe03f8c1280bdfa65a3b052614215d/rcS.c) |
| **F0-P1-03** | **P1** | `root/etc/init.d/ark-hardware-tune:L15-20`, `root/usr/lib/ark/ark-pppoe-padt.uc:L268-277,L370` | `S98ark-hardware-tune:boot()` executa `ark-pppoe-padt flush` de forma **síncrona** (sem `&`) redundante com `S21ark-pppoe-early`. Sem cabo WAN conectado, bloqueia `rcS` por **10s × nº de WANs PPPoE**, atrasando `S98sysntpd`/`S99*`. | [`procd/rcS.c`](https://raw.githubusercontent.com/openwrt/procd/58eb263d5abe03f8c1280bdfa65a3b052614215d/rcS.c) |
| **F0-P1-04** | **P1** | `root/usr/lib/ark/hw-tune.sh:L2026-2048`, `root/etc/init.d/ark-hardware-tune:L172` | Durante DFS CAC de 60s em `HE160`/`EHT160` no boot (e em single-wiphy multi-band onde 2.4G `20 MHz` já está UP enquanto 5G está em CAC), `iw dev` retorna `iw_w=20` e sobrescreve `max_width=160` do UCI (L2039), aplicando AQL/AQM de 20 MHz permanentemente (sem re-disparo pós-CAC). | [`linux` `v6.12` `net/mac80211/cfg.c:L3468,L4288-4313`](https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/cfg.c) |
| **F0-P1-05** | **P1** | `Makefile:L140-144,L166-170`, `scripts/build-apk-mac.py:L116-120`, `scripts/build-ipk-mac.py:L47-51` | Os `postinst` empacotados executam apenas 5 dos 9 scripts `uci-defaults` (e fora da ordem alfabética), omitindo `doctor`, `mwan3`, `ntp-clock` e `wifi` — em instalações locais sem `default_postinst`, `ark-clock-preserver` e cron do Doctor só ativam após reboot (e com `default_postinst`, os 5 scripts já foram removidos ou rodam duplicados). | [`base-files/lib/functions.sh:L384-390` (`25.12`)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/lib/functions.sh) e [`include/package-pack.mk:L523-533`](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk) |
| **F0-P1-06** | **P1** | `root/etc/uci-defaults/99-ark-router-wifi:L258`, `99-ark-router-dhcp-sanitize:L491` | Chamam `ark-hardware-tune start` e `/etc/init.d/sqm restart` durante `S10boot` (`uci-defaults`), **antes** de `S11sysctl` (sobrescrevendo `min_free_kbytes`/sysctls) e **antes** de `S20network` (quando interfaces WAN/Wi-Fi ainda não existem). | [`base-files/etc/init.d/boot` (`25.12`):L52](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/boot) e [`etc/init.d/sysctl`](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysctl) |
| **F0-P1-07** | **P1** | `root/etc/hotplug.d/iface/98-ark-hardware-tune:L106`, `root/etc/init.d/ark-hardware-tune:L406-420` | Após `11-sqm` recriar qdisc `cake` no `ifup` de WAN Ethernet DHCP/Static, `ark-hardware-tune start` não chama `ark_promote_cake_mq`, perdendo promoção `cake_mq` no egress multi-queue. | [`sqm-scripts` `sqm-hotplug:L28-35`](https://raw.githubusercontent.com/tohojo/sqm-scripts/20ba92639546075d8e39346dcb88a3cdfe8ee903/platform/openwrt/sqm-hotplug) e [`linux` `v7.0` `sch_cake.c:L3334-3366`](https://raw.githubusercontent.com/torvalds/linux/v7.0/net/sched/sch_cake.c) |
| **F0-P1-08** | **P1** | `root/etc/nftables.d/15-ark-dscp-priority.nft:L146-151` | `chain ark_cone_nat` em `priority srcnat - 5` (`95`, antes de `srcnat` `100` do `fw4`) aplica `masquerade persistent` para todo UDP IPv4 saindo fora de `br-*`/túneis, contornando regras UCI `snat` e aplicando mascaramento mesmo em zonas WAN sem `masq=1`. | [`firewall4` `ruleset.uc:L104,L335-355`](https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/firewall4/templates/ruleset.uc) e [`fw4.uc:L817-823`](https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/ucode/fw4.uc) |
| **F0-P1-09** | **P1** | `root/usr/lib/ark/modules/sqm.sh:L450,L622-623`, `system.sh:L1466,L1583`, `system_hardware_leds.sh:L1458-1460` | Clobber cruzado de `dev_weight`/`netdev_budget` (Gaming Ports força `256`/`1200` mesmo em Low/Mid-Spec) e de `99-ark-conntrack.conf` (`system.sh:L1466,L1583` sobrescreve o arquivo removendo `nf_conntrack_acct=1` e divergindo dos timeouts UDP `60/240` do Gaming Ports). | [`11-nf-conntrack.conf` (`25.12`)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/linux/files/sysctl-nf-conntrack.conf) |
| **F0-P1-10** | **P1** | `root/usr/lib/ark/modules/network.sh:L2170-2185`, `system.sh:L1456`, `system_hardware_leds.sh:L1378-1406,L1576`, `ark-hardware-tune:L68-98,L225-314` | `ark-hardware-tune` sobrescreve em runtime a desativação de `TCP Turbo` (`rmem`/`ecn`/`bbr`), a escolha de `tcp_congestion_control` em `network_capacity_save` e os valores `rmem` gravados em `99-ark-hardware-tune.conf` por `system_hardware_leds.sh`. | [`12-tcp-bbr.conf`](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/kernel/linux/files/sysctl-tcp-bbr.conf) e [`50-adguardhome.conf` (`25.12`)](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.sysctl) |
| **F0-P1-11** | **P1** | `root/etc/init.d/ark-hardware-tune:L389-418`, `root/usr/lib/ark/modules/sqm.sh:L1540-1548` | `ark_sync_lan_selective_offload` (L418) destrói imediatamente o `root handle 1: mq` + `fq_codel target 5ms memory_limit` recém-criado nas portas LAN por `ark-hardware-tune` (L389-399), substituindo por `root fq_codel` single-queue `target 10ms` sem `memory_limit` (default `32 MiB`). | [`linux` `v6.12` `net/sched/sch_fq_codel.c:L477`](https://raw.githubusercontent.com/torvalds/linux/v6.12/net/sched/sch_fq_codel.c) |
| **F0-P1-12** | **P1** | `root/usr/lib/ark/modules/network.sh:L1215-1220`, `doctor.sh:L2116-2120`, `99-ark-router-wifi:L119` | `lan-igmp-snooping 1` força `multicast_to_unicast=1` em todas as `wifi-iface` (incluindo 2.4 GHz), contrariando a política IoT (`0` em 2.4G) imposta por `99-ark-router-wifi`, `wifi-iot-optimize` e `doctor --fix`. | [`wifi-scripts` `ap.uc:L60` (`25.12`)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/ucode/wifi/ap.uc) |
| **F0-P1-13** | **P1** | `root/usr/lib/ark/modules/system_hardware_leds.sh:L1301-1303`, `network.sh:L2272-2273`, `sqm.sh:L2148`, `hw-tune.sh:L642-790` | `system_hardware_leds.sh` e `network.sh` habilitam `/etc/init.d/irqbalance` sem setar `irqbalance.irqbalance.enabled=1` (daemon não sobe, mas UI mostra ativo); quando efetivamente iniciado via `sqm.sh:L2148`, o `irqbalance` (intervalo 10s) sobrescreve a afinidade estática de `ark_hw_tune_irq_affinity` sem `banirq`. | [`irqbalance.init` (`25.12`):L14-17](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/utils/irqbalance/files/irqbalance.init) e [`irqbalance.config`](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/utils/irqbalance/files/irqbalance.config) |
| **F0-P1-14** | **P1** | `root/usr/lib/ark/modules/system.sh:L1220-1264`, `sqm.sh:L68-118`, `doctor.sh:L2657-2697` | `dns-turbo-doh 1` permite ativar Dual-DoH com SQM ativo, mas `ark_promote_cake_mq` (inclusive em reconexão PPPoE!) e `doctor --fix` desligam `https-dns-proxy` silenciosamente e sobrescrevem `dhcp.@dnsmasq[0].server` sem preservar `saved_*`. | [`https-dns-proxy` init (`25.12`)](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/init.d/https-dns-proxy) |
| **F0-P1-15** | **P1** | `root/usr/lib/ark/modules/wifi.sh:L2567-2573`, `root/usr/lib/ark/hw-tune.sh:L1955-1958,L2050-2051` | Desativar `wifi6_accel=0` seta `airtime_flags=0` e logo agenda `ark-hardware-tune reload`; sem SQM, `ark_hw_apply_wifi_aql "restore"` ignora a checagem `wifi6_accel=0` (L1955) e reescreve `airtime_flags=3` e `aql_enable=1` 4s depois. | [`linux` `v6.12` `net/mac80211/debugfs.c:L173-198,L327-359`](https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/debugfs.c) |
| **F0-P1-16** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L615-625`, `system_hardware_leds.sh:L1264-1275` | `ark-doctor --fix` religa `flow_offloading=1` quando não há SQM/MWAN/dev-limits, mas não verifica `fullcone`/`einat` nem `ipv6_only` (Jool NAT64), quebrando ambos após `--fix` (`--auto` verificado seguro). | [`firewall4` `fw4.uc:L477-558`](https://raw.githubusercontent.com/openwrt/firewall4/b6e5157527d361f99ad52eaa6da273cb0f2dfd59/root/usr/share/ucode/fw4.uc) |
| **F0-P2-01** | **P2** | `root/usr/lib/ark/modules/wifi.sh:L621,L837,L921` | Checagem direta de `opkg list-installed \| grep "^wpad-basic -"` sem branch `apk list -I` (quebra detecção de `wpad-basic-mbedtls` em `openwrt-25.12`). | [`apk` `Makefile` (`openwrt-25.12`)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/system/apk/Makefile) |
| **F0-P2-02** | **P2** | `root/etc/uci-defaults/99-ark-router-wifi:L179` | Seta `wireless.$dev.he_twt_responder=0`, opção inexistente no `mac80211.sh` (`24.10`) e no schema `wireless.wifi-device.json` (`25.12`). | [`wireless.wifi-device.json` (`25.12`):L347](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files-ucode/usr/share/schema/wireless.wifi-device.json) |
| **F0-P2-03** | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L113`, `system.sh:L1484` | `dhcp-sanitize` cria chave inexistente `dns_forward_max` que `system.sh` depois deleta (`dnsmasq.init` sempre usou `dnsforwardmax`). | [`dnsmasq.init` (`25.12`):L1029](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init) |
| **F0-P2-04** | **P2** | `Makefile:L183` (`ArkCommonPrerm`) | `prerm` para e desabilita 11 dos 13 init scripts, omitindo `ark-clock-preserver` e `ark-speedify` (deixa symlinks órfãos em `/etc/rc.d/`). | [`include/package-pack.mk:L370,L506-511,L555-556` (`25.12`)](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/include/package-pack.mk) |
| **F0-P2-05** | **P2** | `root/etc/init.d/ark-firewall-guard:L23-36` | Roda em `S99` antes do trigger de 5s (`interface.*.up`) do `adguardhome.init`, podendo logar falso positivo de AdGuardHome ausente em roteadores de boot rápido. | [`adguardhome.init` (`25.12`):L103-107](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/adguardhome/files/adguardhome.init) |
| **F0-P2-06** | **P2** | `root/etc/uci-defaults/99-ark-router-leds:L23`, `root/etc/hotplug.d/net/99-ark-led-wan:L4` | Heredoc em `99-ark-router-leds` sobrescreve arquivo já empacotado com conteúdo divergente (`${INTERFACE:-${DEVICENAME:-}}` vs `${INTERFACE:-}`), causando drift de arquivo versionado. | [`hotplug-call` (`openwrt-25.12`):L12](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call) |
| **F0-P2-07** | **P2** | `root/etc/uci-defaults/99-ark-router-uhttpd:L33` | Condição morta `[ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]` (typo: faltou `/ubus/` no segundo caminho). | [`uhttpd/files/ubus.default` (`25.12`):L7-9](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/uhttpd/files/ubus.default) |
| **F0-P2-08** | **P2** | `Makefile:L130,L156` | `chmod +x` no `postinst` omite `/etc/ppp/ip-up.d/*`, `/etc/hotplug.d/firewall/*` e `/usr/lib/ark/*.uc` (embora `ArkEnsureExecPerms:L78-79` aplique no build, a omissão no `postinst` quebra proteção pós-deploy manual em `19.07` / `AL-ARK-025`). | [`ppp/files/lib/netifd/ppp-up:L15-20`](https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/ppp/files/lib/netifd/ppp-up) |
| **F0-P2-09** | **P2** | `root/etc/hotplug.d/iface/55-ark-upnp-resync:L20-38`, `root/usr/lib/ark/fw4-upnp-resync.sh:L7,L29-38` | Locks separados (`/tmp/ark_upnp_resync.lock` vs `/tmp/ark_fw4_upnp_resync.lock`) disparam dois `/etc/init.d/miniupnpd restart` paralelos ~4s após `ifup` da WAN (via `20-firewall` + `55-ark-upnp-resync`). | [`miniupnpd.hotplug` (`25.12`)](https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/miniupnpd/files/miniupnpd.hotplug) |

**Resumo quantitativo Fase 0:** **6 P0** | **16 P1** | **9 P2** (total: **31 achados** verificados com `arquivo:linhas`, mecanismo real, referência primária HTTP 200 e correção Antes/Depois abaixo; `ark-doctor --auto` foi verificado seguro em §4).

### 5.1 Correções de Código Sugeridas (Antes / Depois) para Todos os 31 Achados (`P0`, `P1` e `P2`)

#### `F0-P0-01` — `odhcpd` `piofolder` (`24.10`) vs `piodir` (`25.12`)
```sh
# Antes (root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L34-37 e common.sh:L1823)
uci -q set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'

# Depois (compatível com odhcpd 24.10 b14cf98c e 25.12 5d7be43f, sem depender de strings)
if [ -x /usr/sbin/odhcpd ] && grep -Fq 'piodir' /usr/sbin/odhcpd 2>/dev/null; then
    uci -q set dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'
else
    uci -q set dhcp.odhcpd.piofolder='/tmp/odhcpd-piofolder'
fi
```

#### `F0-P0-02` — `AdGuardHome` `ujail` + `--logfile` no `openwrt-25.12`
```sh
# Antes (root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L142-144, L207-210)
if [ -f /etc/init.d/adguardhome ] && ! grep -q -- '--logfile' /etc/init.d/adguardhome; then
    sed -i '/procd_append_param command --config/a \	procd_append_param command --logfile /var/lib/adguardhome/adguardhome.log' /etc/init.d/adguardhome
fi
mkdir -p /tmp/adguardhome

# Depois (compatível com ujail + user adguardhome do 25.12 e root do 24.10)
if [ -f /etc/init.d/adguardhome ] && grep -q -- '--logfile syslog' /etc/init.d/adguardhome; then
    sed -i 's|--logfile syslog|--logfile /var/lib/adguardhome/adguardhome.log|' /etc/init.d/adguardhome
fi
mkdir -p /tmp/adguardhome
id adguardhome >/dev/null 2>&1 && chown adguardhome:adguardhome /tmp/adguardhome
if uci -q get adguardhome.config >/dev/null 2>&1; then
    uci -q get adguardhome.config.jail_mount_rw 2>/dev/null | grep -qw '/tmp/adguardhome' || {
        uci -q add_list adguardhome.config.jail_mount_rw='/tmp/adguardhome'
        uci commit adguardhome 2>/dev/null || true
    }
fi
```

#### `F0-P0-03` — `S97ark-netwatch` antes de NTP / `S01ark-clock-preserver`
```sh
# Antes (root/etc/init.d/ark-netwatch:L13-20 e Makefile:L132-139)
stop_at="$(uci -q get equipe_dashboard.netwatch.stop_at 2>/dev/null || printf '0')"
now_ts="$(date +%s)"
if [ -n "$stop_at" ] && [ "$stop_at" -gt 0 ] 2>/dev/null && [ "$now_ts" -ge "$stop_at" ]; then
    uci -q set equipe_dashboard.netwatch.enabled='0'

# Depois (1: habilitar ark-clock-preserver no postinst; 2: criar /etc/hotplug.d/ntp/99-ark-ntp-sync gravando /tmp/ark-ntp-synced em ACTION=stratum; 3: em ark-netwatch)
if [ -n "$stop_at" ] && [ "$stop_at" -gt 0 ] 2>/dev/null && [ "$now_ts" -ge "$stop_at" ] && [ -f /tmp/ark-ntp-synced ]; then
    uci -q set equipe_dashboard.netwatch.enabled='0'
```

#### `F0-P0-04` — `S25packet_steering` (`24.10`/`25.12`) sobrescrevendo RPS/NAPI do ARK
```sh
# Antes (root/usr/lib/ark/hw-tune.sh:L1381-1393)
if [ "$ps_want" = "1" ]; then
    _ark_hw_uci set "network.globals.packet_steering=$ps_want"
    if [ -x /etc/init.d/ark-hardware-tune ] && [ -x /etc/init.d/packet_steering ]; then
        /etc/init.d/packet_steering stop; /etc/init.d/packet_steering disable
    fi

# Depois (evita reativação pelo procd trigger em 24.10/25.12 onde '1' habilita packet-steering.uc)
if [ -x /etc/init.d/ark-hardware-tune ]; then
    [ "$cur_ps" != "0" ] && { _ark_hw_uci set network.globals=globals; _ark_hw_uci set network.globals.packet_steering='0'; _ark_hw_uci commit network; }
    if [ -x /etc/init.d/packet_steering ]; then
        /etc/init.d/packet_steering stop >/dev/null 2>&1 || true
        /etc/init.d/packet_steering disable >/dev/null 2>&1 || true
    fi
    ark_hw_apply_rps_all
fi
```

#### `F0-P0-05` — Lock compartilhado `/tmp/ark-hardware-tune` com workers distintos
```sh
# Antes (root/etc/hotplug.d/iface/98-ark-hardware-tune:L86-88)
ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix"

# Depois (lock dedicado por worker/interface impedindo descarte silencioso por exit 75)
ark_serialized_job "${root_prefix}/tmp/ark-hardware-tune-pppoe-${INTERFACE}" _ark_ht_pppoe_ifup "$lib_dir" "$ppp_dev" "$ifb_dev" "$INTERFACE" "$root_prefix"
```

#### `F0-P0-06` — `ark_post_upgrade_hygiene` apagando `99-ark-conntrack-max.conf`
```sh
# Antes (root/usr/lib/ark/modules/system.sh:L1460 e common.sh:L778)
printf 'net.netfilter.nf_conntrack_max=%s\n' "$ct_max" > "${sysctl_dir}/99-ark-conntrack-max.conf"
# ...e em common.sh:L778:
rm -f "${ARK_ROOT}/etc/sysctl.d/99-ark-conntrack-max.conf" 2>/dev/null || true

# Depois (fonte única em UCI + 99-ark-hardware-tune.conf)
uci -q set equipe_perf.settings=performance
uci -q set "equipe_perf.settings.conntrack_max=$ct_max"
uci -q commit equipe_perf
# Em system_hardware_leds.sh:L1454:
user_ct="$(uci -q get equipe_perf.settings.conntrack_max 2>/dev/null || true)"
[ -n "$user_ct" ] && ct_max="$user_ct"
```

#### `F0-P1-01` — `hotplug.d/firewall/99-ark-doctor` morto no `fw4` e `option reload '1'` UNSUPPORTED
```sh
# Antes (root/usr/lib/ark/fw4-upnp-resync.sh:L57-58 e 99-ark-router-upnp:L53)
ark_fw4_gaming_ports_resync_hook || true
ark_fw4_upnp_resync_hook || true
# 99-ark-router-upnp:L53:
uci -q set firewall.ark_upnp_resync.reload='1'

# Depois (acionar ark-doctor --auto via fw4 run_includes e remover option reload insuportada)
ark_fw4_gaming_ports_resync_hook || true
ark_fw4_upnp_resync_hook || true
[ -x /usr/sbin/ark-doctor ] && /usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &
# Em 99-ark-router-upnp:L53, system.sh:L497, sqm.sh:L580: remover uci set firewall.ark_upnp_resync.reload='1'
```

#### `F0-P1-02` — `K05ark-safe-shutdown` remonta USB `ro` antes de `K12ark-netwatch`
```sh
# Antes (root/etc/init.d/ark-netwatch:L4-6)
USE_PROCD=1
START=97
STOP=12

# Depois (garante flush do buffer NetWatch antes de K05ark-safe-shutdown remontar USB ro)
USE_PROCD=1
START=97
STOP=04
```

#### `F0-P1-03` — `S98ark-hardware-tune:boot()` bloqueante com `ark-pppoe-padt flush` síncrono
```sh
# Antes (root/etc/init.d/ark-hardware-tune:L15-20)
boot() {
	if [ -z "${ARK_ROOT:-}" ] && [ -x /usr/sbin/ark-pppoe-padt ]; then
		/usr/sbin/ark-pppoe-padt flush >/dev/null 2>&1 || true
	fi
	start
}

# Depois (S21ark-pppoe-early já dispara o flush assíncrono no boot; em ark-pppoe-padt.uc:L371 re-checar is_session_active após wait_for_carrier)
boot() {
	start
}
```

#### `F0-P1-04` — Rebaixamento de `HE160`/`EHT160` para `20 MHz` durante DFS CAC em single-wiphy
```sh
# Antes (root/usr/lib/ark/hw-tune.sh:L2038-2039)
case "$iw_w" in ''|*[!0-9]*) iw_w=0 ;; esac
[ "$iw_w" -gt 0 ] && max_width="$iw_w"

# Depois (nunca rebaixar a largura máxima configurada em UCI quando 5G/6G ainda está em DFS CAC)
case "$iw_w" in ''|*[!0-9]*) iw_w=0 ;; esac
[ "$iw_w" -gt "$max_width" ] && max_width="$iw_w"
```

#### `F0-P1-05` — `postinst` executa apenas 5/9 `uci-defaults` fora de ordem e omite `ark-clock-preserver`
```sh
# Antes (Makefile:L139-144)
	[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable 2>/dev/null || true
	[ -f /etc/uci-defaults/99-ark-router-theme ] && /bin/sh /etc/uci-defaults/99-ark-router-theme >/dev/null 2>&1 || true
	[ -f /etc/uci-defaults/99-ark-router-upnp ] && /bin/sh /etc/uci-defaults/99-ark-router-upnp >/dev/null 2>&1 || true
	[ -f /etc/uci-defaults/99-ark-router-leds ] && /bin/sh /etc/uci-defaults/99-ark-router-leds >/dev/null 2>&1 || true
	[ -f /etc/uci-defaults/99-ark-router-uhttpd ] && /bin/sh /etc/uci-defaults/99-ark-router-uhttpd >/dev/null 2>&1 || true
	[ -f /etc/uci-defaults/99-ark-router-dhcp-sanitize ] && /bin/sh /etc/uci-defaults/99-ark-router-dhcp-sanitize >/dev/null 2>&1 || true

# Depois (ordem alfabética completa + remoção ao retornar 0 + enable de ark-clock-preserver)
	[ -x /etc/init.d/ark-clock-preserver ] && /etc/init.d/ark-clock-preserver enable 2>/dev/null || true
	[ -x /etc/init.d/ark-netwatch ] && /etc/init.d/ark-netwatch enable 2>/dev/null || true
	for _ud in /etc/uci-defaults/99-ark-router-*; do
		[ -f "$_ud" ] || continue
		/bin/sh "$_ud" >/dev/null 2>&1 && rm -f "$_ud" || true
	done
```

#### `F0-P1-06` — `ark-hardware-tune start` e `sqm restart` executados cedo demais em `S10boot`
```sh
# Antes (root/etc/uci-defaults/99-ark-router-wifi:L258 e 99-ark-router-dhcp-sanitize:L491)
[ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune start 2>/dev/null || true
# e em dhcp-sanitize:L491:
[ "$sqm_is_on" = "1" ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true

# Depois (só reiniciar serviços em runtime pós-boot; no coldboot S10boot deixar S50sqm e S98ark-hardware-tune rodarem na ordem correta)
if [ -S /var/run/ubus/ubus.sock ] && ubus -t 1 list network.interface >/dev/null 2>&1; then
    [ -x /etc/init.d/ark-hardware-tune ] && /etc/init.d/ark-hardware-tune start 2>/dev/null || true
fi
```

#### `F0-P1-07` — Omissão de `ark_promote_cake_mq` no `ifup` de WAN DHCP/Static
```sh
# Antes (root/etc/init.d/ark-hardware-tune:L414-417)
			done
		fi
		command -v ark_sync_gaming_ports_and_bql >/dev/null 2>&1 && ARK_IN_HARDWARE_TUNE=1 ark_sync_gaming_ports_and_bql 2>/dev/null || true

# Depois (repromove cake_mq após 11-sqm recriar cake no ifup de WAN Ethernet multi-queue)
			done
		fi
		command -v ark_promote_cake_mq >/dev/null 2>&1 && ark_promote_cake_mq 2>/dev/null || true
		command -v ark_sync_gaming_ports_and_bql >/dev/null 2>&1 && ARK_IN_HARDWARE_TUNE=1 ark_sync_gaming_ports_and_bql 2>/dev/null || true
```

#### `F0-P1-08` — `chain ark_cone_nat` em `priority srcnat - 5` ignora `zone.masq` e regras `snat`
```nft
# Antes (root/etc/nftables.d/15-ark-dscp-priority.nft:L146-151)
chain ark_cone_nat {
	type nat hook postrouting priority srcnat - 5; policy accept;
	oifname != { "lo", "br-*", "wlan*", "phy*", "ap*", "wg*", "zt*", "tailscale*", "tun*", "tap*", "connectify*", "docker*" } meta nfproto ipv4 meta l4proto udp masquerade persistent comment "ARK: Endpoint-Independent Mapping (Cone NAT) for UDP Gaming"
}

# Depois (mover para /usr/share/nftables.d/chain-pre/srcnat_wan/10-ark-cone-nat.nft — incluído pelo fw4 apenas quando srcnat_wan existe)
meta nfproto ipv4 meta l4proto udp masquerade persistent comment "ARK: Endpoint-Independent Mapping (Cone NAT) for UDP Gaming"
```

#### `F0-P1-09` — Clobber de `dev_weight`/`netdev_budget` em Low/Mid-Spec e perda de `nf_conntrack_acct=1` em `99-ark-conntrack.conf`
```sh
# Antes (root/usr/lib/ark/modules/sqm.sh:L450 e system.sh:L1466,L1583)
[ -z "${ARK_ROOT:-}" ] && sysctl -w net.core.dev_weight=256 net.core.netdev_budget=1200 >/dev/null 2>&1 || true
# system.sh:L1583:
printf 'net.netfilter.nf_conntrack_tcp_timeout_established=7440\nnet.netfilter.nf_conntrack_tcp_timeout_close_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_fin_wait=30\nnet.netfilter.nf_conntrack_tcp_timeout_time_wait=30\n' > "${sysctl_dir}/99-ark-conntrack.conf"

# Depois (respeitar tier de hardware em sqm.sh e preservar nf_conntrack_acct=1 + timeouts UDP em system.sh)
local _mem_kb _cores
_mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
_cores="$(grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
if [ -z "${ARK_ROOT:-}" ] && [ "${_mem_kb:-0}" -gt 524288 ] && [ "${_cores:-1}" -ge 2 ]; then
    sysctl -w net.core.dev_weight=256 net.core.netdev_budget=1200 >/dev/null 2>&1 || true
fi
# Em system.sh:L1466 e L1583: incluir sempre net.netfilter.nf_conntrack_acct=1 e udp_timeout 60/240 quando gaming_ports=1
```

#### `F0-P1-10` — `ark-hardware-tune` sobrescreve `tcp_congestion_control` e desativação de `TCP Turbo`
```sh
# Antes (root/etc/init.d/ark-hardware-tune:L95-98)
	modprobe tcp_bbr >/dev/null 2>&1 || true
	if grep -q "\bbbr\b" /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
		sysctl -q -w net.ipv4.tcp_congestion_control=bbr 2>/dev/null || true
	fi

# Depois (respeitar equipe_perf.settings.tcp_cc e tcp_turbo=0)
	local _want_cc
	_want_cc="$(uci -q get equipe_perf.settings.tcp_cc 2>/dev/null || echo bbr)"
	[ "$(uci -q get equipe_dashboard.wan_opt.tcp_turbo 2>/dev/null || echo 1)" = "0" ] && _want_cc="cubic"
	[ "$_want_cc" = "bbr" ] && modprobe tcp_bbr >/dev/null 2>&1 || true
	if grep -qw "$_want_cc" /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
		sysctl -q -w "net.ipv4.tcp_congestion_control=$_want_cc" 2>/dev/null || true
	fi
```

#### `F0-P1-11` — `ark_sync_lan_selective_offload` destrói `root mq` e remove `memory_limit`
```sh
# Antes (root/usr/lib/ark/modules/sqm.sh:L1547)
tc qdisc replace dev "$br_name" root fq_codel limit 10240 quantum 1514 target 10ms interval 100ms ecn 2>/dev/null || true

# Depois (preservar root mq multi-queue e respeitar memory_limit proporcional à RAM + target 5ms)
local _qmem="4Mb" _m_kb _q_idx _txq_cnt _tq
_m_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
[ "${_m_kb:-0}" -ge 524288 ] && _qmem="16Mb" || { [ "${_m_kb:-0}" -ge 262144 ] && _qmem="8Mb"; }
if tc qdisc show dev "$br_name" 2>/dev/null | grep -q 'qdisc mq 1:'; then
    _txq_cnt=0
    for _tq in "/sys/class/net/$br_name/queues"/tx-*; do
        [ -d "$_tq" ] && _txq_cnt=$((_txq_cnt + 1))
    done
    _q_idx=1
    while [ "$_q_idx" -le "${_txq_cnt:-1}" ]; do
        tc qdisc replace dev "$br_name" parent "1:${_q_idx}" fq_codel limit 10240 memory_limit "$_qmem" quantum 1514 target 5ms interval 100ms ecn 2>/dev/null || true
        _q_idx=$((_q_idx + 1))
    done
else
    tc qdisc replace dev "$br_name" root fq_codel limit 10240 memory_limit "$_qmem" quantum 1514 target 5ms interval 100ms ecn 2>/dev/null || true
fi
```

#### `F0-P1-12` — `lan-igmp-snooping 1` força `multicast_to_unicast=1` em 2.4 GHz
```sh
# Antes (root/usr/lib/ark/modules/network.sh:L1215-1220)
if [ "$val" = "1" ]; then
	for w_sec in $(uci show wireless 2>/dev/null | grep '=wifi-iface' | cut -d. -f2 | cut -d= -f1); do
		uci -q set "wireless.$w_sec.multicast_to_unicast=1"
	done
	uci commit wireless 2>/dev/null || true
fi

# Depois (preservar 0 em 2.4 GHz para IoT/mDNS e 1 apenas em 5G/6G)
if [ "$val" = "1" ]; then
	for w_sec in $(uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
		w_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || true)"
		w_band="$(uci -q get "wireless.$w_dev.band" 2>/dev/null || true)"
		if [ "$w_band" = "2g" ]; then
			uci -q set "wireless.$w_sec.multicast_to_unicast=0"
		else
			uci -q set "wireless.$w_sec.multicast_to_unicast=1"
		fi
	done
	uci commit wireless 2>/dev/null || true
fi
```

#### `F0-P1-13` — `irqbalance` habilitado sem UCI `enabled=1` e conflito com `ark_hw_tune_irq_affinity`
```sh
# Antes (root/usr/lib/ark/modules/system_hardware_leds.sh:L1301-1303 e network.sh:L2272-2273)
elif [ -x /etc/init.d/irqbalance ]; then
	/etc/init.d/irqbalance enable >/dev/null 2>&1 || true
	/etc/init.d/irqbalance restart >/dev/null 2>&1 || true

# Depois (só habilitar se ark-hardware-tune não controlar afinidade estática, gravando enabled=1 e banirq)
elif [ -x /etc/init.d/irqbalance ] && [ ! -x /etc/init.d/ark-hardware-tune ]; then
	uci -q set irqbalance.irqbalance=irqbalance
	uci -q set irqbalance.irqbalance.enabled='1'
	uci -q commit irqbalance
	/etc/init.d/irqbalance enable >/dev/null 2>&1 || true
	/etc/init.d/irqbalance restart >/dev/null 2>&1 || true
fi
```

#### `F0-P1-14` — Clobber silencioso de Dual-DoH (`https-dns-proxy`) e DNS do usuário em `ark_sync_sqm_gaming_dns`
```sh
# Antes (root/usr/lib/ark/modules/sqm.sh:L99-109)
uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete dhcp.@dnsmasq[0].server 2>/dev/null || true
uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} add_list dhcp.@dnsmasq[0].server='1.1.1.1'

# Depois (respeitar opt-in explícito do usuário para DoH e salvar saved_dns_servers antes de alterar)
[ "$(uci -q get equipe_perf.settings.dns_doh_user_force 2>/dev/null || echo 0)" = "1" ] && return 0
cur_servers="$(uci -q get dhcp.@dnsmasq[0].server 2>/dev/null || true)"
[ -n "$cur_servers" ] && [ -z "$(uci -q get equipe_perf.settings.saved_dns_servers 2>/dev/null || true)" ] && \
    uci -q set "equipe_perf.settings.saved_dns_servers=$cur_servers"
```

#### `F0-P1-15` — `ark_hw_apply_wifi_aql "restore"` reativa `airtime_flags=3` quando `wifi6_accel=0`
```sh
# Antes (root/usr/lib/ark/hw-tune.sh:L1955-1958 e L2050-2051)
	if [ "$mode" != "restore" ]; then
		accel_en="$(_ark_hw_uci get equipe_dashboard.wifi.wifi6_accel || echo '1')"
		[ "$accel_en" = "0" ] && return 0
	fi
	# ... L2050-2051:
	[ -w "$phy_d/aql_enable" ] && echo 1 > "$phy_d/aql_enable" 2>/dev/null || true
	[ -w "$phy_d/airtime_flags" ] && echo 3 > "$phy_d/airtime_flags" 2>/dev/null || true

# Depois (respeitar wifi6_accel=0 em ambos os modos, inclusive restore pós-reload)
	accel_en="$(_ark_hw_uci get equipe_dashboard.wifi.wifi6_accel || echo '1')"
	if [ "$accel_en" = "0" ]; then
		[ "$mode" != "restore" ] && return 0
	fi
	# ... em L2050-2051:
	if [ "$accel_en" != "0" ]; then
		[ -w "$phy_d/aql_enable" ] && echo 1 > "$phy_d/aql_enable" 2>/dev/null || true
		[ -w "$phy_d/airtime_flags" ] && echo 3 > "$phy_d/airtime_flags" 2>/dev/null || true
	fi
```

#### `F0-P1-16` — `ark-doctor --fix` religa `flow_offloading=1` quebrando Full Cone NAT e Jool NAT64
```sh
# Antes (root/usr/lib/ark/modules/doctor.sh:L615)
elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$flow_user_disabled" != "1" ]; then

# Depois (mesmas guardas de system_hardware_leds.sh:L1264-1275 contra Full Cone/einat e ipv6_only)
elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$flow_user_disabled" != "1" ] && [ "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" != "1" ] && [ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || echo dual_stack)" != "ipv6_only" ]; then
```

#### `F0-P2-01` — Detecção `wpad-basic` em `wifi.sh` sem suporte a `apk` (`25.12`)
```sh
# Antes (root/usr/lib/ark/modules/wifi.sh:L621, L837, L921)
if opkg list-installed 2>/dev/null | grep -q "^wpad-basic -"; then

# Depois (reutilizar helper dual opkg/apk compatível com openwrt-25.12)
if { command -v apk >/dev/null 2>&1 && apk list -I 2>/dev/null | grep -q '^wpad-basic'; } || \
   { command -v opkg >/dev/null 2>&1 && opkg list-installed 2>/dev/null | grep -q '^wpad-basic'; }; then
```

#### `F0-P2-02` — Chave inexistente `he_twt_responder=0` em `99-ark-router-wifi`
```sh
# Antes (root/etc/uci-defaults/99-ark-router-wifi:L178-179)
uci -q set "wireless.$dev.he_twt_required=0"
uci -q set "wireless.$dev.he_twt_responder=0"

# Depois (remover he_twt_responder, ausente em mac80211.sh 24.10 e wireless.wifi-device.json 25.12)
uci -q set "wireless.$dev.he_twt_required=0"
```

#### `F0-P2-03` — Chave inexistente `dns_forward_max` em `99-ark-router-dhcp-sanitize`
```sh
# Antes (root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L112-113)
uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$target_fwd"
uci -q set "dhcp.@dnsmasq[0].dns_forward_max=$target_fwd"

# Depois (manter apenas dnsforwardmax e limpar chave legada dns_forward_max)
uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$target_fwd"
uci -q delete dhcp.@dnsmasq[0].dns_forward_max 2>/dev/null || true
```

#### `F0-P2-04` — `Makefile` `ArkCommonPrerm` omite `ark-clock-preserver` e `ark-speedify`
```sh
# Antes (Makefile:L183)
for svc in ark-port-ledd ark-rainbowd equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch; do

# Depois (incluir todos os 13 init scripts empacotados)
for svc in ark-clock-preserver ark-port-ledd ark-rainbowd ark-speedify equipe-traffic-history ark-autowan ark-firewall-guard ark-hardware-tune ark-pppoe-early ark-zerotier-ram ark-safe-shutdown starlink-telemetry ark-netwatch; do
```

#### `F0-P2-05` — Falso positivo de `AdGuardHome` em `S99ark-firewall-guard` antes do trigger de 5s
```sh
# Antes (root/etc/init.d/ark-firewall-guard:L29-31)
elif ! pgrep -f 'AdGuardHome' >/dev/null 2>&1; then
	logger -t ark-guard "AVISO: AdGuard Home solicitado, processo nao observado; confira procd e DNS."
fi

# Depois (ignorar aviso quando em boot inicial com uptime < 15s, aguardando trigger interface.*.up de 5s)
elif ! pgrep -f 'AdGuardHome' >/dev/null 2>&1; then
	_up_s="$(awk '{printf "%d", $1}' /proc/uptime 2>/dev/null || echo 999)"
	[ "${_up_s:-999}" -ge 15 ] && logger -t ark-guard "AVISO: AdGuard Home solicitado, processo nao observado; confira procd e DNS."
fi
```

#### `F0-P2-06` — Heredoc em `99-ark-router-leds` sobrescreve `net/99-ark-led-wan` com conteúdo divergente
```sh
# Antes (root/etc/hotplug.d/net/99-ark-led-wan:L4 e root/etc/uci-defaults/99-ark-router-leds:L19-28)
case "${INTERFACE:-}" in
# ...e 99-ark-router-leds reescreve o arquivo inteiro com heredoc!

# Depois (corrigir diretamente no arquivo empacotado net/99-ark-led-wan:L4 e remover o heredoc de 99-ark-router-leds:L7-28)
case "${INTERFACE:-${DEVICENAME:-}}" in
```

#### `F0-P2-07` — Condição morta em `99-ark-router-uhttpd:L33`
```sh
# Antes (root/etc/uci-defaults/99-ark-router-uhttpd:L33-36)
elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]; then
	mkdir -p /var/run/ubus
	ln -sf /var/run/ubus.sock /var/run/ubus/ubus.sock 2>/dev/null || true
fi

# Depois (testar existência do destino /var/run/ubus/ubus.sock)
elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus/ubus.sock ]; then
	mkdir -p /var/run/ubus
	ln -sf /var/run/ubus.sock /var/run/ubus/ubus.sock 2>/dev/null || true
fi
```

#### `F0-P2-08` — `chmod +x` no `postinst` omite `/etc/ppp/ip-up.d/*`, `/etc/hotplug.d/firewall/*` e `/usr/lib/ark/*.uc`
```sh
# Antes (Makefile:L130 e L156)
chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export 2>/dev/null || true

# Depois (incluir caminhos obrigatórios conforme AL-ARK-025 e ppp-up:L15-20)
chmod +x /usr/sbin/equipe-dashboard-control /usr/sbin/ark-doctor /usr/sbin/equipe-traffic-history /usr/sbin/ark-* /usr/sbin/starlink-* /usr/lib/ark/ark-control /usr/lib/ark/*.sh /usr/lib/ark/*.uc /usr/lib/ark/modules/*.sh /usr/lib/sqm/*.qos /etc/init.d/equipe-traffic-history /etc/init.d/ark-* /etc/init.d/starlink-* /etc/hotplug.d/iface/* /etc/hotplug.d/net/* /etc/hotplug.d/firewall/* /etc/ppp/ip-up.d/* /usr/libexec/ark-starlink-telemetry /usr/libexec/ark-theme-ro /www/cgi-bin/ark-starlink-telemetry /www/cgi-bin/ark-mesh-export 2>/dev/null || true
```

#### `F0-P2-09` — Locks duplicados entre `55-ark-upnp-resync` e `fw4-upnp-resync.sh`
```sh
# Antes (root/etc/hotplug.d/iface/55-ark-upnp-resync:L20 e root/usr/lib/ark/fw4-upnp-resync.sh:L7)
_lock_dir="/tmp/ark_upnp_resync.lock"
# em fw4-upnp-resync.sh:L7:
local lease_f="/var/run/miniupnpd.leases" now_ts=0 lock_d="/tmp/ark_fw4_upnp_resync.lock" old_ts=0

# Depois (unificar o caminho do lock para coalescer ambos os gatilhos em um único restart de miniupnpd)
_lock_dir="/tmp/ark_upnp_resync.lock"
# em fw4-upnp-resync.sh:L7:
local lease_f="/var/run/miniupnpd.leases" now_ts=0 lock_d="/tmp/ark_upnp_resync.lock" old_ts=0
```

---

## 6. Referências Consultadas

Todas as **160 URLs primárias** efetivamente abertas e verificadas (HTTP 200) nesta auditoria estão catalogadas por categoria em [`REFERENCIAS_FASE_0.md`](./REFERENCIAS_FASE_0.md).
