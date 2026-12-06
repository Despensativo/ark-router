# Auditoria Técnica Completa — ARK Router v2.2.31 — LOTE 4 (Parte 3: Doctor, uci-defaults e Hotplugs)

- **Escopo:** `root/usr/lib/ark/modules/doctor.sh`, `root/etc/uci-defaults/99-ark-router-doctor`, `root/etc/hotplug.d/firewall/99-ark-doctor`, `root/etc/hotplug.d/iface/99-ark-doctor`, `root/etc/hotplug.d/net/99-ark-doctor` (caminhos relativos a `GitHub/luci-app-ark-router`).
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Modo de auditoria:** Somente leitura do código-fonte, leitura integral por janelas ≤150 linhas de todas as 3.217 linhas do escopo, confronto cruzado com módulos internos (`common.sh`, `sqm.sh`, `hw-tune.sh`, `wifi.sh`, `system.sh`, `system_hardware_leds.sh`, `network_ipv6_mwan.sh`, `ezsetup.sh`, `equipe-dashboard-control`) e fontes primárias upstream.
- **Funções encontradas: 7 | auditadas: 7/7** (mais 4 scripts sem funções auditados integralmente por script + blocos lógicos).
- **Blocos em `ark_doctor_audit()`:** **46 cabeçalhos numerados** (`# 1.` … `# 27.`, incluindo `# 12b.` duplicado em L1604 e L1733 e lacuna de numeração `# 18..# 25`) + **4 sub-blocos não numerados com mutação/efeito** (`L286-L414` SQM `iqdisc_opts`/`eqdisc_opts`/`cake_mq`, `L2310-L2322` pós-Wi-Fi `wifi reload` + AQL, `L2640-L2747` Dual-DoH vs SQM/Gaming DNS, `L2974-L3031` serialização JSON/log) = **50 blocos/sub-blocos auditados (50/50)**.

## Inventário e Comandos de Contagem Reais

```sh
cd "/Users/user/Desktop/FEITOS COM IA/Ark-Router/GitHub/luci-app-ark-router"
for f in \
  root/usr/lib/ark/modules/doctor.sh \
  root/etc/uci-defaults/99-ark-router-doctor \
  root/etc/hotplug.d/firewall/99-ark-doctor \
  root/etc/hotplug.d/iface/99-ark-doctor \
  root/etc/hotplug.d/net/99-ark-doctor; do
  cnt="$(rg -c '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f" 2>/dev/null || echo 0)"
  echo "$f => $cnt"
done
rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/doctor.sh
rg -c '^\t*# ?[0-9]+' root/usr/lib/ark/modules/doctor.sh
```

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Blocos / Sub-blocos |
|---|---:|---:|---:|---|
| `root/usr/lib/ark/modules/doctor.sh` | 3.163 | 7 | 7/7 | 46 numerados + 4 não numerados (50/50) |
| `root/etc/uci-defaults/99-ark-router-doctor` | 25 | 0 | N/A (script completo) | 2 blocos lógicos (cron + UCI `auto_heal`) |
| `root/etc/hotplug.d/firewall/99-ark-doctor` | 7 | 0 | N/A (script completo) | 1 bloco lógico |
| `root/etc/hotplug.d/iface/99-ark-doctor` | 10 | 0 | N/A (script completo) | 2 blocos lógicos (filtros + spawn) |
| `root/etc/hotplug.d/net/99-ark-doctor` | 12 | 0 | N/A (script completo) | 2 blocos lógicos (filtros + spawn) |
| **Total** | **3.217** | **7** | **7/7** | **57 blocos/sub-blocos** |

Funções retornadas pelo `rg -n` em `root/usr/lib/ark/modules/doctor.sh`:
1. `L23`: `_ark_dns_probe_local_port()`
2. `L38`: `ark_doctor_audit()`
3. `L66`: `add_check()` (aninhada em `ark_doctor_audit`)
4. `L3033`: `doctor_get_status()`
5. `L3044`: `doctor_get_log()`
6. `L3055`: `doctor_release_lock()`
7. `L3062`: `handle_doctor()`

---

## Matriz Completa: Modo `--auto` (`auto_fix=0`) vs `--fix` (`auto_fix=1`)

### A. Escritas e mutações executadas SEM consentimento do usuário (modo `--auto`, `doctor-run`, `doctor-status` sem cache)

Em `handle_doctor()` (`doctor.sh:L3094-L3102`), `--auto`/`auto` força `_auto_fix=0` (inclusive quando combinado com `--fix`) e `doctor-run`/`run` também força `_auto_fix=0`, conforme `tests/feature_contracts.yaml:L2876-L2928` (`ARK-DIAG-001`) e `docs/DOCTOR_SAFETY_MODEL.md:L7-L17`. Contudo, a auditoria do código real comprova **uma escrita persistente indevida em Flash** além dos arquivos temporários esperados:

| Origem (`arquivo:linha`) | O que modifica em `--auto` / `auto_fix=0` | Permitido por `ARK-DIAG-001`? | Risco / Observação |
|---|---|---|---|
| `doctor.sh:L2354-L2358` -> `system.sh:L1982-L1994` | Carrega `/usr/lib/ark/modules/system.sh` (2.265 linhas) e grava `/etc/ark-clock.epoch` no `/overlay` (Flash SPI) sempre que `cur_year >= 2025` | **NÃO (`L4-P0-70`)** | Desgaste contínuo de Flash NOR 16 MB em todo cron/hotplug/`doctor-run`; ignora `ARK_ROOT` e viola o contrato de modo puramente observacional |
| `doctor.sh:L2987-L2991` | Grava `/tmp/ark-doctor-last.json` via `${_state_file}.$$.tmp` + `mv` | Sim (cache temporário) | Nome `.tmp` previsível com `$$`; sem lock quando chamado via `doctor_get_status()` (`L4-P0-72`, `L4-P2-71`) |
| `doctor.sh:L2994-L3012` | Anexa em `/var/log/ark-doctor.log` e rotaciona para `.old` (>256 KB) | Sim (log temporário em `/var` = `/tmp`) | `printf '%b'` vulnerável a truncamento/injeção via SSID (`L4-P0-79`); rotação sem lock em `doctor_get_status()` |
| `doctor.sh:L3109, L3140` | Cria `/tmp/ark-doctor.lockdir/pid` e grava `/tmp/ark-doctor-auto.ts` | Sim (lock/coalescência) | Caminho diverge de `equipe-dashboard-control:L27` (`/var/lock/ark-doctor.lockdir`), quebrando coalescência 0ms (`L4-P0-71`) |

### B. Inventário exaustivo de TODAS as mutações no modo `--fix` (`auto_fix=1`)

Cada ramo com mutação em `doctor.sh` (acionado via `ark-doctor --fix`, `doctor-fix`, `fix-run`, `audit-system --fix`):

| Bloco | `arquivo:linhas` | O que altera no sistema | Sobrescreve outros módulos? | Preserva `saved_*` / `user_disabled`? |
|---|---|---|---|---|
| `#1` RAM | `doctor.sh:L122-L128` | `sync`; `echo 3 > /proc/sys/vm/drop_caches` | Degrada page cache/slab ativo (`L4-P1-74`) | N/A |
| `#1b` ZRAM | `doctor.sh:L154-L157` | `sysctl -w vm.swappiness=15` (apenas MIPS 1-core) | Não persistente; ignora `ARK_ROOT` (`L4-P1-74`) | Não salva `saved_*` |
| `#3` SQM iface | `doctor.sh:L219-L223` | `uci set sqm.<sec>.interface=...; commit sqm` (sem restart!) | Não (alinhamento) | Não |
| `#3.1` SQM overhead | `doctor.sh:L264-L277` | `linklayer`, `linklayer_advanced=1`, `overhead`, `tcMTU=2047`, `tcTSIZE=512`, `tcMPU`, `mpu` (inexistente), `linklayer_adaptation_mechanism=default`, `commit sqm`, `/etc/init.d/sqm restart`, `ark_promote_cake_mq` | **SIM:** sobrescreve `linklayer=atm` (ADSL) e lê `mpu` inexistente (`L4-P0-73`) | Não |
| `#3.1` SQM opts | `doctor.sh:L349-L414` | `qdisc_advanced=1`, `qdisc_really_really_advanced=1`, reescreve `iqdisc_opts`/`eqdisc_opts` (CAKE), `commit sqm`, `sqm restart`, `ark_promote_cake_mq` (sem `add_check`!) | **SIM:** corrompe motor `hfsc_fq_codel` (`qdisc=fq_codel`) com flags CAKE (`L4-P0-73`) | Não |
| `#4` Baby Jumbo | `doctor.sh:L428-L436, L490-L530` | `ark_ensure_phys_device_mtu`, `network.<wan>.mtu`/`device_mtu`, `/tmp/ark-mtu-probed-<wan>`, `ip link set mtu 1508`, executa `05-ark-pppoe-babyjumbo`, `ark_ensure_wan_mtu_fix`, `ark_sync_lan_ipv6_ra_mtu` | Pode colidir com `mtu_mode=manual` se `cur_mtu=1500`; grava `/tmp` ignorando `ARK_ROOT` | Não |
| `#5` Offload | `doctor.sh:L565-L625` | Altera `firewall.@defaults[0].flow_offloading`/`_hw`, `nft delete flowtable inet fw4 ft`, `firewall reload`, `ark-hardware-tune reload` | **SIM:** religa `flow_offloading=1` sobre Full Cone NAT e IPv6-Only/Jool NAT64 (`L4-P0-74`) | **Viola:** não grava `sqm.ark_offload_snapshot`; respeita `flow_offload_user_disabled` apenas ao religar |
| `#6` HW Offload | `doctor.sh:L636-L652` | Zera `flow_offloading`/`flow_offloading_hw` em QSDK ECM ou sem PPE, `firewall reload` | Alinhado com QSDK/PPE | Não grava `saved_*` |
| `#7` dnsmasq | `doctor.sh:L664-L667` | `/etc/init.d/dnsmasq restart` | Não (recuperação de daemon morto) | N/A |
| `#8a/b/c` AP | `doctor.sh:L694-L743` | Em modo AP: desativa `dhcp.lan` (IPv4/RA/DHCPv6), desativa filas `sqm`, desativa interfaces `mwan3` | Não (política de AP) | Não grava `saved_*` |
| `#8d` IGMP | `doctor.sh:L776-L784` | `network.lan.igmp_snooping=1`, `network.<br-lan>.igmp_snooping=1`, `echo 1 > .../multicast_snooping` | Não | N/A |
| `#9` Mesh órfã | `doctor.sh:L807-L815` | `ip link nomaster/down`, `iw dev del`, `ip link delete` | Não (apenas se zero `mode=mesh` no UCI) | N/A |
| `#10` fw3 UPnP | `doctor.sh:L868-L871` | `ark_migrate_upnp_variant` (troca pacote `miniupnpd-nftables` -> `miniupnpd` no `fw3`) | Não (somente `fw3`) | N/A |
| `#11` WAN6 | `doctor.sh:L944-L960` | `enable_ipv6_dual_stack` (se `wan6` ausente) ou `ark_cleanup_dhcpv6_orphans` + `ark_sanitize_wan6_config` + `ifup` | **SIM:** `enable_ipv6_dual_stack` sobrescreve `ipv6.mode` (`ipv6_only`/`nptv6`/`selective`/`ipv6_clat`) para `dual_stack` (`L4-P0-75`) | Não |
| `#11b` RFC 9096 | `doctor.sh:L977-L981` | `ark_sync_rfc9096_odhcpd` (`piodir`, `max_preferred_lifetime=45m`, `max_valid_lifetime=90m`, `ra_useleasetime=0`), `commit dhcp` (sem restart `odhcpd`) | Ineficaz no OpenWrt 24.10 (`piofolder`), opção `ra_useleasetime` inexistente (`L4-P0-76`) | Não |
| `#11b.2` SLAAC | `doctor.sh:L1003-L1014` | Remove `managed-config`, força `other-config`, `ra_slaac=1`, `ra_default=1`, `ra_mininterval=20`, `ra_maxinterval=60`, `odhcpd restart` | Sobrescreve DHCPv6 stateful (`managed-config`) e aumenta 10× tráfego RA (`L4-P2-72`) | Não |
| `#11b.3` Sub-rede/PIO | `doctor.sh:L1079-L1107` | Deleta `network.lan.ip6addr` (`*feca:*`), remove `/etc/hotplug.d/iface/*ipv6-slaac*`, `*.disabled`, `._*`, deleta IPs/rotas `2804:*:feca:*` e rotas `expires` na `br-lan`, **`rm -rf /tmp/odhcpd-piodir/*`**, `ark_ipv6_prefix_hygiene`, `odhcpd restart` | **SIM:** sabota RFC 9096 do Bloco `#11b`, pode apagar prefixo legítimo contendo `feca:` e rotas IPv6 em modo AP (`L4-P0-76`) | Não |
| `#11b.4` MAC/netdev | `doctor.sh:L1147-L1150, L1164-L1167` | `ark_ensure_phys_device_mac "$p" ""`, `nft delete table netdev ark_ipv6_*` | Não (limpa colisão/tabela órfã) | Não |
| `#11b.5` 464xlat | `doctor.sh:L1194-L1203` | Deleta seções `network.*` com `proto='464xlat'` em modo não-`ipv6_clat` | Pode remover 464xlat configurado manualmente em operadora móvel/dual-stack | Não |
| `#11c` IPv6 / NPTv6 | `doctor.sh:L1238-L1401` | Ajusta `dhcp.lan` (`ra`/`dhcpv6`/`ndp`), `filter_aaaa`, `dhcp.wan`, `ark_sync_lan_ipv6_dns`, `dnsmasq`/`odhcpd`, `firewall.@zone[$z_idx].masq6`, migra `nptv6` single-WAN para `dual_stack` | L1397 reverte `nptv6` em single-WAN para `dual_stack`; L1381 grava em `@zone[$z_idx]` inválido se zona `wan` não existir (`L4-P1-76`) | Não |
| `#11c.2` Jool NAT64 | `doctor.sh:L1481-L1522` | `ark_reconcile_dhcp_v6only_devices`, `ark_sync_nat64_jool`, `sync_ipv6_selective_firewall`, `ark_sync_lan_ipv6_dns`, `firewall reload`, `odhcpd restart` | Não (reconciliação com `network_ipv6_mwan.sh`) | N/A |
| `#11d` mwan3 | `doctor.sh:L1563-L1568` | `ensure_mwan3_ark_config`, `commit mwan3`, `mwan3 reload` | Não | N/A |
| `#12` Rádios fábrica | `doctor.sh:L1592-L1595` | `ark_auto_enable_factory_wifi` | Não (respeita `wifi_user_disabled=1`) | Respeita `wifi_user_disabled` |
| `#12b` (1º) Crypto | `doctor.sh:L1699-L1719` | Unifica `encryption` (`sae-mixed`/`psk2`, `sae`+`ieee80211w=2` em 6 GHz) | Respeita `split_enc=1`; assimetria `sae` vs `sae-mixed` (`L4-P2-71`) | Não grava `saved_*` |
| `#12b` (2º) WPA3/11r | `doctor.sh:L1739-L1767` | Remove `wnm_sleep_mode`; remove `ieee80211r`, `ft_over_ds`, `ft_psk_generate_local`, `mobility_domain` em todo `*sae*|*owe*` | **SIM:** quebra FT-SAE válido (com `ft_psk_generate_local=0`) em multi-AP (`L4-P1-71`) | Não |
| `#12c` usteer/QSDK | `doctor.sh:L1791-L1809, L1895-L2028` | QSDK: seta `rrm`, `11k/v`, `rnr`, `disassoc_low_ack=0`, `cfg80211tool`. usteer: seta `11k/v`/`rnr`/`auth_cache`/`disassoc_low_ack=0`, `ark_usteer_apply_defaults` (`local_mode=1`), instala `usteer` via `apk`/`opkg` pela internet, `enable`+`restart`, grava `usteer_enabled=1` | **SIM:** sobrescreve `local_mode=0` multi-AP; ignora `usteer.user_disabled`/`user_removed` e briga com Bloco `#26` (`L4-P0-77`, `L4-P1-71`) | **Viola AL-ARK-021** |
| `#12d` Mobile/IoT | `doctor.sh:L2065-L2197` | Força `wpa_group_rekey=0`, `disassoc_low_ack=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `multicast_to_unicast` (0 em 2.4G / 1 em 5-6G), `dtim_period=1` (2.4G), `he_twt_required=0`, `he_twt_responder=0`, `legacy_rates=0`, deleta `beacon_rate`/`twt_responder` | **SIM:** sobrescreve escolha de desligar `wifi-iot-optimize`, desativa rotação GTK, força `dtim_period=1` e dispara `wifi reload` em defaults stock (`L4-P1-71`) | Não |
| `#12e` Zumbis + AQL | `doctor.sh:L2284-L2322` | `ubus call hostapd.<wif> del_client`, `iw dev <wif> station del`; background `(sleep 1; wifi reload; sleep 2; ark_hw_apply_wifi_aql ...)` | **SIM:** safelist quebrada pode expulsar clientes pessoais (`L4-P0-80`); `ark_hw_apply_wifi_aql restore` ignora `wifi6_accel=0` (`L4-P1-71`) | Não |
| `#13` NTP/Relógio | `doctor.sh:L2333-L2370` | Normaliza TZ `BRT3BRST`->`<-03>3`; reinicia `ark-clock-preserver`/`sysntpd`; força `system.ntp.enable_server=1`; habilita `ark-clock-preserver` | **SIM:** ignora `clock_preserver.user_disabled` (briga com Bloco `#26`, `L4-P0-77`); liga servidor NTP LAN sem consentimento | **Viola AL-ARK-021** |
| `#15` CPU/PS/IRQ | `doctor.sh:L2413-L2465` | `ark_sync_packet_steering`, `ark-hardware-tune reload`, `sysctl net.ipv6.conf.<dev>.disable_ipv6=1`, `network.<w>_modem.ipv6=0`, para/desabilita `irqbalance` + `killall -9` | Sobrescreve `packet_steering=2` do OpenWrt 24.10/25.12 (`L4-P1-72`); ignora `irqbalance` explícito | Não |
| `#16` AP daemons | `doctor.sh:L2506-L2524` | Para e desabilita `miniupnpd`, `mwan3`, `sqm`, `nlbwmon` em modo AP | Não (política de AP) | Não grava `saved_*` |
| `#17` UPnP/CLAT | `doctor.sh:L2534, L2547-L2575` | `ark_sync_clat_p2p_routes`, força `upnpd.config.use_stun=1`, `stun_host=stun.cloudflare.com`, `stun_port=3478`, `external_iface=wan`, `miniupnpd restart` | Sobrescreve `use_stun=0` ou `stun_port` customizado pelo usuário | Não |
| `#26` Pós-upgrade | `doctor.sh:L2631-L2634` | `ark_post_upgrade_hygiene "fix"` (reaplica `user_disabled`, remove `mwan3.lua`, Circuit Breaker AdGuard, tema ARK, limpa `.apk-new`/`-opkg`) | Entra em conflito direto com `#12c` (`usteer`) e `#13` (`clock_preserver`) na mesma execução (`L4-P0-77`) | Aplica `user_disabled` (mas via `common.sh`) |
| `#26` (DoH vs SQM) | `doctor.sh:L2671-L2738` | Com SQM ativo: **desativa Dual-DoH (`dns_doh_enabled=0`), para/desabilita `https-dns-proxy`, limpa `dnsmasq.server`, força `1.1.1.1` + `2001:4860:4860::8888` UDP 53**; sem SQM: restaura `https-dns-proxy` | **SIM:** rebaixa DNS criptografado do usuário para plaintext e destrói servidores `/domínio/ip` (`L4-P0-78`) | **Não grava `saved_*`** |
| `#26b` AdGuard | `doctor.sh:L2755-L2779` | Reinicia `adguardhome`; salva `saved_dns_cachesize` e zera `dnsmasq.cachesize=0` | Não (alinhado com `adblock.sh`) | **Sim** (`saved_dns_cachesize`) |
| `#26c` DNS LAN/Up | `doctor.sh:L2814-L2961` | Reescreve DHCP Option 6 (`apply_lan_dhcp_dns`), `dhcp.lan.dns` (`ark_sync_lan_ipv6_dns`), `noresolv=1`, reduz `dnsmasq.server` para 2 provedores em `allservers=1`, `dnsmasq`/`odhcpd` restart | **SIM:** apaga entradas `127.*`/`::1` e remove `#port` de servidores customizados (`L4-P1-77`) | Não |

---

## Arquivo 1: `root/usr/lib/ark/modules/doctor.sh` (3.163 linhas — 7/7 funções auditadas)

### Cabeçalho e bootstrap (`root/usr/lib/ark/modules/doctor.sh:L1-L21`)
- **O que faz:** Guarda de inclusão `_ARK_DOCTOR_SH_LOADED`, resolve `_lib` e carrega condicionalmente `common.sh`, `modules/sqm.sh` e `modules/network.sh`.
- **Observação:** Em L11, `[ -d "$_lib" ] || _lib="$(dirname "$0")/.."` funciona quando executado diretamente, mas se sourced de outro diretório sem `ARK_LIB_DIR` e sem `/usr/lib/ark`, `$0` é o script chamador (aceitável pois `equipe-dashboard-control` sempre exporta/define `ARK_LIB_DIR`).

---

### `_ark_dns_probe_local_port()` (`root/usr/lib/ark/modules/doctor.sh:L23-L36`) — Nota: **C**
- **O que faz e papel arquitetural:** Sonda a saúde funcional de resolução DNS em portas locais loopback (`127.0.0.1`: `5053`/`5054` do `https-dns-proxy` e `5335` do AdGuard Home) usando `nslookup`, para detectar daemons vivos mas travados.
- **Contrato / forma correta de chamar:** `_ark_dns_probe_local_port [port=53] [domain=cloudflare.com]`. Lê `ARK_ROOT` e `ARK_DOCTOR_FORCE_DNS_PROBE`. Não exige lock. Retorna `0` (saudável/pulado) ou `1` (falha na resolução).
- **Chamadores reais e ordem:** Chamada apenas internamente em `ark_doctor_audit()`: `doctor.sh:L2734` (`_ark_dns_probe_local_port 5053`, `_ark_dns_probe_local_port 5054`) e `doctor.sh:L2754` (`_ark_dns_probe_local_port 5335`). Argumentos em ordem e tipo corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Usa `local` (válido em BusyBox `ash`), quoting adequado em `"$port"` e `"$domain"`.
  - *Segurança:* Argumentos vêm de literais fixos (`5053`, `5054`, `5335`); se chamada com `$2` externo, falta `--` antes de `"$domain"`.
  - *Confiabilidade/compatibilidade (`L4-P1-78`):*
    1. Em OpenWrt 19.07–21.02 (e builds sem `busybox` `FEATURE_NSLOOKUP_OPENWRT_LONG_OPTIONS` / `nslookup` completo), o applet `nslookup` do BusyBox não aceita `-port=$port` (em OpenWrt 22.03+ `busybox` inclui o patch `nslookup_openwrt` que aceita `-port=N`). Se o binário não suportar `-port=`, `out` fica vazio, `ans_count=0` e a função retorna `1` permanentemente — levando `--fix` a reiniciar `https-dns-proxy` e `adguardhome` em toda execução!
    2. Se `nslookup` não estiver instalado (L26: `command -v nslookup >/dev/null 2>&1 || return 0`), retorna `0` (falso positivo de saúde).
    3. L34 `printf '%s\n' "$out" | grep -q 'Name:' && return 0`: embora na maioria dos outputs `Name:` só apareça em resposta positiva, `ans_count="$(... | grep -c '^Address' || echo 0)"` duplica a saída (`0\n0`) se `grep -c` retornar exit code `1` (nenhuma linha casada!), porque `grep -c` imprime `0` em stdout E retorna status `1`, disparando `|| echo 0` -> `ans_count="0\n0"` -> `[ "$ans_count" -ge 2 ]` falha com `sh: bad number` (silenciado por `2>/dev/null`).
- **Confronto com upstream:** Em BusyBox `1.36.1` (`https://raw.githubusercontent.com/mirror/busybox/1_36_1/networking/nslookup.c` `L889-L915`) e `openwrt-24.10` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` `L2526-L2534`), o suporte a `-port=N` depende de `CONFIG_FEATURE_NSLOOKUP_BIG=y` (padrão no OpenWrt 22.03–25.12, mas ausente em builds mínimos ou `nslookup` básico de OpenWrt 19.07). Em POSIX `grep -c` (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/grep.html`), `grep -c` sempre imprime `0` e sai com status `1` quando 0 linhas casam.
- **Sugestão (Nota C -> A):** (`L4-P1-78`)
  - *Problema:* `grep -c ... || echo 0` gera string multilinha `"0\n0"`, `-port=` não é testado contra BusyBox legado e `nslookup` ausente retorna falso `OK`.
  - *Antes (`doctor.sh:L27-L35`):*
    ```sh
    	if command -v timeout >/dev/null 2>&1; then
    		out="$(timeout 2 nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
    	else
    		out="$(nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
    	fi
    	ans_count="$(printf '%s\n' "$out" | grep -c '^Address' 2>/dev/null || echo 0)"
    	[ "$ans_count" -ge 2 ] 2>/dev/null && return 0
    	printf '%s\n' "$out" | grep -q 'Name:' && return 0
    	return 1
    ```
  - *Depois:*
    ```sh
    	# Verifica suporte a -port= (evita falso-FAIL em BusyBox legado 19.07)
    	nslookup -port="$port" "$domain" 127.0.0.1 2>&1 | grep -qi 'unrecognized\|invalid option\|BusyBox' && return 0
    	if command -v timeout >/dev/null 2>&1; then
    		out="$(timeout 2 nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
    	else
    		out="$(nslookup -port="$port" "$domain" 127.0.0.1 2>/dev/null || true)"
    	fi
    	ans_count="$(printf '%s\n' "$out" | awk '/^Address/{c++} END{print c+0}')"
    	[ "$ans_count" -ge 2 ] && return 0
    	printf '%s\n' "$out" | grep -q '^Name:' && return 0
    	return 1
    ```
  - *Impacto:* Elimina erro oculto de inteiro multilinha e evita reinícios indevidos de `adguardhome`/`https-dns-proxy` em OpenWrt 19.07.

---

### `add_check()` (`root/usr/lib/ark/modules/doctor.sh:L66-L90`, aninhada em `ark_doctor_audit`) — Nota: **B**
- **O que faz e papel arquitetural:** Acumula cada item auditado no array JSON `checks`, atualiza contadores `warnings`/`errors`, registra alertas em `log_details` e imprime saída colorida ANSI quando `format=text`.
- **Contrato / forma correta de chamar:** `add_check <c_name> <c_status:OK|WARN|FAIL|FIXED> <c_msg>`. Depende das variáveis dinâmicas de `ark_doctor_audit()`: `warnings`, `errors`, `checks`, `log_details`, `format`, e do helper `json_escape` (`common.sh:L51`).
- **Chamadores reais e ordem:** Chamada ~120 vezes exclusivamente dentro de `ark_doctor_audit()` (`doctor.sh:L128-L2971`). Todas as chamadas passam 3 argumentos corretos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Declaração de função aninhada dentro de outra função é suportada em POSIX/ash, mas **sobrescreve/vaza `add_check` no escopo global do shell** após `ark_doctor_audit()` retornar (não é destruída ao sair da função pai).
  - *Segurança (`L4-P0-79`):* L74-L75 usa `json_escape` corretamente para JSON. Porém L79 acumula `log_details="${log_details}  [${c_status}] ${c_name}: ${c_msg}\n"`, que depois é impresso em `L3002` com `printf '%b' "$log_details"`. Como `c_msg` inclui SSIDs Wi-Fi (`$chk_ssid`) e strings de configuração, escapes `\c`, `\n`, `\r`, `\033` presentes em `c_msg` são interpretados por `printf '%b'`, permitindo truncamento de log (`\c`) ou forjamento de linhas/ANSI em `/var/log/ark-doctor.log`.
  - *Consistência:* Excelente invariante em L70-L73: `warnings` e `errors` derivam exclusivamente dos checks emitidos (`WARN`/`FAIL`), garantindo coerência entre `checks[]` e os totais JSON. Entretanto, `fixes_applied` é incrementado fora de `add_check()` e vários ramos incrementam `fixes_applied` sem emitir `FIXED` (ex.: `L411`, `L2336`, `L2365`, `L2369`, `L2415`, `L2423`), quebrando a paridade `fixes_applied == count(FIXED)`.
- **Confronto com upstream:** POSIX `printf` especificação `%b` (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/printf.html`): `\c` em `%b` interrompe imediatamente toda saída subsequente do comando `printf`.
- **Sugestão (Nota B -> S):** (`L4-P0-79`)
  - *Problema:* Uso de `\n` literal + `printf '%b'` interpreta escapes de dados não confiáveis em `c_msg`; função `add_check` vaza no namespace global.
  - *Antes (`doctor.sh:L78-L80` e `L3001-L3002`):*
    ```sh
    		if [ "$c_status" != "OK" ]; then
    			log_details="${log_details}  [${c_status}] ${c_name}: ${c_msg}\n"
    		fi
    ...
    		if [ -n "$log_details" ]; then
    			printf '%b' "$log_details"
    ```
  - *Depois:*
    ```sh
    		if [ "$c_status" != "OK" ]; then
    			log_details="${log_details}  [${c_status}] ${c_name}: ${c_msg}
    "
    		fi
    ...
    		if [ -n "$log_details" ]; then
    			printf '%s' "$log_details"
    ```
  - *Impacto:* Segurança (elimina log forging e truncamento via SSID/hostname); custo zero de CPU/RAM.

---

### `ark_doctor_audit()` (`root/usr/lib/ark/modules/doctor.sh:L38-L3031`) — Nota: **D**
- **O que faz e papel arquitetural:** Motor monolítico de 2.994 linhas que audita 46+ aspectos do roteador (RAM, ZRAM, Flash, OOM, SQM, Baby Jumbo MTU, Flow Offloading, PPE/ECM, DHCP/dnsmasq, modo AP, IGMP snooping, Mesh, fw4/fw3, WAN6/odhcp6c, RFC 9096/odhcpd, SLAAC, colisão MAC, 464xlat, coerência IPv6/NPTv6, Jool NAT64, mwan3, Wi-Fi/WPA3/11r/usteer/QSDK/Mobile-IoT/zumbis/AQL, NTP/relógio, conntrack, packet_steering/irqbalance, UPnP/STUN/NAT Full Cone, higiene pós-upgrade, Dual-DoH, AdGuard Home, arquitetura DNS e TCP) e, quando `auto_fix=1`, aplica reparos em lote não-transacionais, persistindo JSON em `/tmp/ark-doctor-last.json` e histórico em `/var/log/ark-doctor.log`.
- **Contrato / forma correta de chamar:** `ark_doctor_audit [auto_fix=0|1] [format=text|json]`. Lê `ARK_ROOT`, `ARK_LIB_DIR`, `ARK_LOCK_DIR`, `ARK_DOCTOR_FORCE_DNS_PROBE`. Exige `common.sh`, `sqm.sh` e `network.sh` carregados; deveria exigir `ark-doctor.lockdir` (e `ark_mutation.lock` quando `auto_fix=1`), mas `doctor_get_status()` viola o primeiro (`L4-P0-72`) e invocação direta de `doctor.sh --fix` viola o segundo. Exit code sempre `0` (mesmo com falhas críticas).
- **Chamadores reais e ordem:**
  - `doctor.sh:L3040` (`doctor_get_status` -> `ark_doctor_audit 0 json`) — **sem lock** (`L4-P0-72`).
  - `doctor.sh:L3139` (`handle_doctor` em `--auto` -> `ark_doctor_audit "$_auto_fix" "$_format" >/dev/null 2>&1`).
  - `doctor.sh:L3142` (`handle_doctor` em manual -> `ark_doctor_audit "$_auto_fix" "$_format"`).
- **Auditoria transversal da função (antes das sub-fichas):**
  - *POSIX/BusyBox ash (`L4-P1-73`, `L4-P2-70`):* Declara ~130 variáveis `local` no topo (`L39-L55`), mas deixa escapar >20 globais sem `local` (`errors`, `warnings`, `fixes_applied`, `checks`, `top_info`, `cur_iq`, `cur_eq`, `flow_user_disabled`, `hp_f`, `bad_ip6`, `bad_rt6`, `exp_rt6`, `nat64_orphan_dhcp_cnt`, `nat64_h`, `nat64_hmac`, `nat64_dsec`, `_ap`). Usa `uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` (`L64`, repetido em `L889`) — **word-splitting quebra se `ARK_ROOT` tiver espaço**; pior, mais da metade dos blocos ignora `$uci_cmd` e chama `uci -q` diretamente, vazando leituras/escritas para `/etc/config` do host sob `ARK_ROOT`. Usa `[ ... -o ... ]` (SC2166) em `L2535` e `L2544`.
  - *Concorrência/atomicidade/estado:* Não há transação nem rollback por bloco; dezenas de `uci commit` + reloads individuais de `firewall`, `sqm`, `dnsmasq`, `odhcpd`, `mwan3`, `usteer`, `miniupnpd`, `wifi reload` (assíncrono fora de lock). Viola `ARK-DIAG-001` no modo observacional via `time_save_clock` (`L2357`, `L4-P0-70`). Contradiz outros módulos (`sqm.sh`, `system_hardware_leds.sh`, `network_ipv6_mwan.sh`, `wifi.sh`, `common.sh`) e contradiz a si mesmo na mesma execução (`#5` vs `#17b`, `#11b` vs `#11b.3`, `#12c`/`#13` vs `#26`).
  - *Custo de CPU/RAM:* Mesmo em `--auto` observacional, executa centenas de forks (`uci`, `awk`, `sed`, `grep`, `iw`, `ip`, `nft`, `ubus`, `sysctl`, `dmesg`, `df`, `pgrep`, `nslookup`) e ainda faz `source` do arquivo `/usr/lib/ark/modules/system.sh` de 2.265 linhas (`L2356`) em toda execução!
- **Sugestão transversal (`L4-P1-73`, `L4-P2-70`):** Substituir a variável escalar `uci_cmd` (quebrada por word-splitting com espaços em `ARK_ROOT`) por uma função helper `_doc_uci()` usada em 100% dos blocos e declarar todas as variáveis auxiliares como `local`:
  - *Antes (`doctor.sh:L58-L64`):*
    ```sh
    	errors=0
    	warnings=0
    	fixes_applied=0
    	checks=""
    	root_prefix="${ARK_ROOT:-}"
    	uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    ```
  - *Depois:*
    ```sh
    	local errors=0 warnings=0 fixes_applied=0 checks="" top_info="" cur_iq="" cur_eq="" flow_user_disabled=""
    	_doc_uci() {
    		if [ -n "${ARK_ROOT:-}" ]; then
    			uci -q -c "${ARK_ROOT}/etc/config" "$@"
    		else
    			uci -q "$@"
    		fi
    	}
    ```
  - *Impacto:* Preserva isolamento `ARK_ROOT` mesmo em diretórios com espaços e elimina >20 vazamentos de variáveis globais.

#### Sub-fichas completas de TODOS os blocos de `ark_doctor_audit()`

##### Sub-bloco `# 1.` Checagem de Hardware e Memória (`doctor.sh:L98-L134`) — Nota: **C**
- **O que faz:** Lê `MemTotal` e `MemAvailable` (fallback `MemFree`) em `/proc/meminfo`. Se `mem_free_mb < 20`, identifica o maior processo por RSS em `/proc/[0-9]*/statm` + `comm`; em `--fix`, executa `sync` e `echo 3 > /proc/sys/vm/drop_caches`.
- **Auditoria de engenharia:** Em L107, `r[pid]=$2*4` assume `PAGE_SIZE=4 KiB` (correto em ARM/ARM64/MIPS/x86_64 OpenWrt padrão). `top_info` (L121) não é `local`. Em `--fix` (L122-L128), não verifica `[ -z "$ARK_ROOT" ]` e reporta `"FIXED"` sem sequer confirmar se `mem_free_mb >= 20` após o drop.
- **Confronto com upstream (`L4-P1-74`):** No kernel Linux (`https://raw.githubusercontent.com/torvalds/linux/v6.12/mm/show_mem.c` (`L32-L67`), `si_mem_available()`), `MemAvailable` **já inclui** `NR_ACTIVE_FILE` + `NR_INACTIVE_FILE` (page cache) e `NR_SLAB_RECLAIMABLE_B` (dentries/inodes reclamáveis). Na documentação oficial (`https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/admin-guide/sysctl/vm.rst` (`L229-L254`)), `drop_caches` é ferramenta de diagnóstico e descarta caches limpos causando re-leitura imediata da Flash/squashfs e degradação de latência, sem resolver pressão real de memória anônima (que é o que faz `MemAvailable` cair abaixo de 20 MB).
- **Sugestão (`L4-P1-74`):** Em `--fix`, não usar `drop_caches` como reparo cego (ou só emitir `FIXED` se `mem_free_mb` subir para `>= 20` com guarda `ARK_ROOT`):
  - *Antes (`doctor.sh:L122-L128`):*
    ```sh
    		if [ "$auto_fix" = 1 ]; then
    			sync 2>/dev/null || true
    			echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
    			mem_free_kb="$(awk '/MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
    			mem_free_mb=$((mem_free_kb / 1024))
    			fixes_applied=$((fixes_applied + 1))
    			add_check "Memoria RAM" "FIXED" "Caches reciclados. Memoria livre recuperada para ${mem_free_mb}MB.${top_info}"
    ```
  - *Depois:*
    ```sh
    		if [ "$auto_fix" = 1 ] && [ -z "${ARK_ROOT:-}" ]; then
    			add_check "Memoria RAM" "WARN" "RAM critica: ${mem_free_mb}MB disponiveis de ${mem_total_mb}MB.${top_info} Identifique ou reduza servicos consumidores em vez de descartar caches."
    ```

##### Sub-bloco `# 1b.` Coerência de ZRAM e Compressão de RAM (`doctor.sh:L136-L172`) — Nota: **C**
- **O que faz:** Detecta ZRAM em `/proc/swaps`, número de CPUs e arquitetura MIPS 1-core; alerta se ZRAM estiver ativo com `>= 512 MB` RAM; em MIPS 1-core com `vm.swappiness > 25` e `--fix`, aplica `sysctl -q -w vm.swappiness=15`.
- **Auditoria de engenharia (`L4-P1-74`):**
  1. **Crash aritmético TOCTOU (`L148-L149`):** `swap_size_mb=$(( $(echo "$swap_line" | awk '{print $3}') / 1024 ))`. Se o dispositivo ZRAM for desmontado entre `L138` e `L147`, `$3` fica vazio e `$(( / 1024 ))` gera erro fatal de sintaxe aritmética no BusyBox `ash`, abortando toda a auditoria.
  2. **Não persistência e vazamento `ARK_ROOT` (`L155`):** `sysctl -q -w vm.swappiness=15` não checa `[ -z "${ARK_ROOT:-}" ]` e não persiste em `/etc/sysctl.d/`, perdendo o ajuste no próximo reboot.
- **Confronto com upstream:** `/proc/swaps` colunas `Filename Type Size Used Priority` (Linux `mm/swapfile.c`); `vm.swappiness` em `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/admin-guide/sysctl/vm.rst`.
- **Sugestão (`L4-P1-74`):**
  - *Antes (`doctor.sh:L147-L156`):*
    ```sh
    		local swap_line="$(grep zram /proc/swaps 2>/dev/null | head -n 1)"
    		local swap_size_mb=$(( $(echo "$swap_line" | awk '{print $3}') / 1024 ))
    		local swap_used_mb=$(( $(echo "$swap_line" | awk '{print $4}') / 1024 ))
    		...
    			if [ "$auto_fix" = 1 ]; then
    				sysctl -q -w vm.swappiness=15 2>/dev/null || true
    ```
  - *Depois:*
    ```sh
    		local swap_line swap_sz_kb swap_us_kb swap_size_mb swap_used_mb
    		swap_line="$(grep zram "${ARK_ROOT:-}/proc/swaps" 2>/dev/null | head -n 1)"
    		swap_sz_kb="$(printf '%s\n' "$swap_line" | awk '{print $3+0}')"
    		swap_us_kb="$(printf '%s\n' "$swap_line" | awk '{print $4+0}')"
    		swap_size_mb=$(( swap_sz_kb / 1024 ))
    		swap_used_mb=$(( swap_us_kb / 1024 ))
    		...
    			if [ "$auto_fix" = 1 ]; then
    				printf 'vm.swappiness=15\n' > "${ARK_ROOT:-}/etc/sysctl.d/99-ark-zram-swappiness.conf" 2>/dev/null || true
    				[ -z "${ARK_ROOT:-}" ] && sysctl -q -w vm.swappiness=15 2>/dev/null || true
    ```

##### Sub-bloco `# 2.` Espaço em Flash `/overlay` (`doctor.sh:L174-L185`) — Nota: **A**
- **O que faz:** Consulta `df -k "${ARK_ROOT}/overlay"`, valida inteiro e emite `WARN` se desconhecido ou `<= 2048 KB`, preservando locks e temporários de terceiros.
- **Auditoria de engenharia:** Correto, seguro, respeita `ARK_ROOT` e `docs/DOCTOR_SAFETY_MODEL.md:L27`. Única ressalva menor: em dispositivos x86/ARM com squashfs+ext4/extroot ou rootfs direto sem mount `/overlay` separado, `df -k /overlay` pode falhar e cair no fallback `WARN` "Espaco livre desconhecido" (enquanto `#12c` em L1821 usa fallback `df -k /`).
- **Sugestão:** Adicionar fallback controlado para `df -k "${ARK_ROOT:-/}"` quando `/overlay` não existir como ponto de montagem (ex.: x86/ext4), mantendo `WARN` se `df` falhar de fato.

##### Sub-bloco `# 2b.` Saúde do Storage (Read-Only) (`doctor.sh:L187-L195`) — Nota: **A**
- **O que faz:** Verifica em `/proc/mounts` se `/overlay` (ou `/` quando `/overlay` existe) está montado com opção `ro,`.
- **Auditoria de engenharia:** Leitura limpa e sem mutações. Pequeno detalhe: `grep -q "^ro,"` não casa se `ro` for a única opção de montagem (`^ro$` ou `(^|,)ro(,|$)`), embora no Linux `overlayfs`/`jffs2`/`ubifs` quase sempre haja opções adicionais após `ro,`. Também lê `/proc/mounts` sem `${ARK_ROOT}`.
- **Sugestão:** Usar `awk '$2 == "/overlay" {print $4}' "${ARK_ROOT:-}/proc/mounts" | grep -Eq '(^|,)ro(,|$)'`.

##### Sub-bloco `# 2c.` OOM Killer no Kernel (`doctor.sh:L197-L202`) — Nota: **A**
- **O que faz:** Busca `"Out of memory: Killed process"` em `dmesg` e emite `WARN` se presente.
- **Auditoria de engenharia:** Correto e puramente observacional. Em kernels 6.6/6.12 (`mm/oom_kill.c`), a mensagem canônica continua sendo `"Out of memory: Killed process %d (%s)..."` (`https://raw.githubusercontent.com/torvalds/linux/v6.12/mm/oom_kill.c`). Apenas observar que `dmesg` sem timestamp não distingue OOM de dias atrás no ring buffer (informativo, `WARN` é adequado).

##### Sub-bloco `# 3.` Interfaces WAN & Alinhamento de Interface SQM (`doctor.sh:L204-L230, L415-L418`) — Nota: **B**
- **O que faz:** Itera `active_wan_networks`, verifica se a seção SQM ativa (`sqm.<sec>.enabled=1`) aponta para o dispositivo L3 esperado (`sqm_device_for_network "$wan"`, ex.: `pppoe-wan` em PPPoE); em `--fix`, corrige `sqm.<sec>.interface`.
- **Auditoria de engenharia:**
  1. Usa `uci -q` sem `${ARK_ROOT:+-c ...}` (`L4-P1-73`).
  2. **Falta de restart do serviço (`L219-L223`, `L4-P2-71`):** Quando apenas `sqm.$sqm_sec.interface` diverge (e overhead/`iqdisc_opts`/`eqdisc_opts` estão corretos), faz `uci commit sqm` e declara `"FIXED"`, mas **nunca chama `/etc/init.d/sqm restart`**, deixando o SQM ativo na interface errada até um reinício futuro!
- **Sugestão:** Adicionar `[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart >/dev/null 2>&1 || true` (ou consolidar um único `sqm_needs_restart=1` ao fim do bloco `#3`).

##### Sub-bloco `# 3.1.` Enquadramento e Overhead SQM (`doctor.sh:L231-L284`) — Nota: **D**
- **O que faz:** Audita e em `--fix` corrige `overhead`, `linklayer`, `linklayer_advanced`, `tcMTU`, `tcTSIZE`, `tcMPU`, `mpu` e `linklayer_adaptation_mechanism` em `sqm.<sec>` conforme `proto` (`pppoe` -> `44/ethernet/64`; `dhcp|static` -> `18/ethernet/64`), reiniciando `/etc/init.d/sqm` e chamando `ark_promote_cake_mq`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-73`):**
  1. **Leitura de opção UCI inexistente `sqm.<sec>.mpu` (`L234, L254, L258, L271`):** Em upstream `sqm-scripts` (`https://raw.githubusercontent.com/tohojo/sqm-scripts/33a89d8e7f6c82acc0adced84cf5cd95447e6bb5/src/run-openwrt.sh` (`L53-L57`), OpenWrt 24.10 `v1.6.0`, e `master:L53-L57`), a única opção UCI lida para MPU é **`tcMPU`** (`export STAB_MPU=$(config_get "$section" tcMPU)`). A opção `mpu` **não existe** no `sqm-scripts`. Logo, qualquer roteador configurado legitimamente via `luci-app-sqm` com `tcMPU='64'` dispara falso `FAIL` (`mpu=0`) em L234/254/258!
  2. **Sobrescrita destrutiva de ADSL/ATM (`L241-L273`):** Para `proto=pppoe`, exige `linklayer=ethernet` e `overhead` em `{44,34,28}`. Usuários em ADSL/PPPoE que configuraram `linklayer=atm` (compensação de células ATM 53 bytes no `tc-cake`) têm seu enquadramento destruído para `ethernet` no `--fix`.
  3. **Falta de guarda `ARK_ROOT` (`L274`):** `[ "$sqm_enabled" = 1 ] && [ -x /etc/init.d/sqm ] && /etc/init.d/sqm restart` reinicia o SQM real do host mesmo sob `ARK_ROOT`.
- **Sugestão (Nota D -> A):** (`L4-P0-73`)
  - *Antes (`doctor.sh:L234, L253-L256`):*
    ```sh
    cur_mpu="$(uci -q get "sqm.$sqm_sec.mpu")"
    ...
    if [ "$proto" = "pppoe" ]; then
        if { [ "$cur_ov" != "44" ] && [ "$cur_ov" != "34" ] && [ "$cur_ov" != "28" ]; } || [ "$cur_ll" != "ethernet" ] || { [ "$cur_mpu" != "64" ] && [ "$cur_mpu" != "84" ]; }; then
            ov_mismatch=1
        fi
    ```
  - *Depois:*
    ```sh
    cur_mpu="$(uci -q get "sqm.$sqm_sec.tcMPU" || uci -q get "sqm.$sqm_sec.mpu")"
    ...
    if [ "$proto" = "pppoe" ] && [ "$cur_ll" != "atm" ]; then
        if { [ "$cur_ov" != "44" ] && [ "$cur_ov" != "34" ] && [ "$cur_ov" != "28" ]; } || [ "$cur_ll" != "ethernet" ] || { [ "$cur_mpu" != "64" ] && [ "$cur_mpu" != "84" ]; }; then
            ov_mismatch=1
        fi
    ```
  - *Impacto:* Elimina falso `FAIL` em configurações `tcMPU` padrão OpenWrt e preserva enquadramento ADSL/ATM.

##### Sub-bloco não numerado (dentro do `# 3`): Calibração `iqdisc_opts`/`eqdisc_opts` CAKE e promoção `cake_mq` (`doctor.sh:L286-L414`) — Nota: **D**
- **O que faz:** Audita e em `--fix` reescreve `iqdisc_opts` e `eqdisc_opts` (`diffserv4`/`besteffort`, `nat`, `wash`, `split-gso`/`no-split-gso`, `rtt`, `ingress`, `ack-filter`/`no-ack-filter`, `memlimit`), reinicia `/etc/init.d/sqm` e invoca `ark_promote_cake_mq` incondicionalmente em `L414`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-73`):**
  1. **Corrupção de `hfsc_fq_codel` / `fq_codel` (`L286-L414`):** `sqm.sh:L656-L683` e `L1033-L1035` oferecem dois motores SQM oficiais no ARK Router: `cake` e `hfsc_fq_codel` (`qdisc=fq_codel`, `script=ark_hfsc_fqcodel.qos`). `doctor.sh:L286-L414` **nunca verifica `qdisc` nem `ark_engine`**! Se o usuário escolheu `hfsc_fq_codel`, `--fix` sobrescreve `iqdisc_opts` e `eqdisc_opts` com opções exclusivas de `sch_cake` (`diffserv4 nat dual-dsthost wash split-gso rtt 100ms memlimit 64M no-ack-filter`), reinicia `/etc/init.d/sqm` (quebrando `tc qdisc add ... fq_codel` no kernel!) e ainda invoca `ark_promote_cake_mq`.
  2. **Bug real de regex `grep -qw` com hífen (`L340, L393, L395`):** Em POSIX/BusyBox `grep -w`, `-` não é caractere de palavra (`[A-Za-z0-9_]`), logo `grep -qw 'ack-filter'` **casa positivamente dentro de `'no-ack-filter'`** (verificado empiricamente)! O próprio `sqm.sh:L1072` já corrigiu esse bug usando `grep -qE "(^|[[:space:]])${ack_opt}([[:space:]]|$)"`, mas `doctor.sh` manteve `grep -qw` — fazendo o Doctor falhar em detectar ausência de `ack-filter` em conexões assimétricas ≥5:1.
  3. **Mutação silenciosa sem `add_check` (`L348-L414`):** `iq_mismatch`/`eq_mismatch` nunca emitem `add_check` (nem `WARN` em `auto_fix=0`, nem `FIXED` em `auto_fix=1`), embora incrementem `fixes_applied` em `L411`, gerando divergência entre o contador `fixes_applied` e o array `checks[]`. Em modo upload-only (`download=0`, `sqm.sh:L786-L818`), reescreve `iqdisc_opts` desnecessariamente; `L414` roda `ark_promote_cake_mq` incondicionalmente em todo `--fix`.
- **Sugestão (Nota D -> A):** (`L4-P0-73`)
  - *Antes (`doctor.sh:L286, L340`):*
    ```sh
    local exp_mlim="64M"
    ...
    if printf '%s' "$cur_eq" | grep -qw 'rtt 50ms' || ! printf '%s' "$cur_eq" | grep -qw "$exp_ack" || ! printf '%s' "$cur_eq" | grep -q "memlimit $exp_mlim"; then
    ```
  - *Depois:*
    ```sh
    local cur_qdisc cur_eng
    cur_qdisc="$(uci -q get "sqm.$sqm_sec.qdisc" || echo cake)"
    cur_eng="$(uci -q get "sqm.$sqm_sec.ark_engine" || echo cake)"
    if [ "$cur_qdisc" = "cake" ] && [ "$cur_eng" != "hfsc_fq_codel" ]; then
        ...
        if printf '%s' "$cur_eq" | grep -qE '(^|[[:space:]])rtt 50ms([[:space:]]|$)' || ! printf '%s' "$cur_eq" | grep -qE "(^|[[:space:]])${exp_ack}([[:space:]]|$)" || ! printf '%s' "$cur_eq" | grep -q "memlimit $exp_mlim"; then
            eq_mismatch=1
        fi
        # emitir add_check "SQM CAKE $wan" "WARN"/"FIXED" e consolidar um unico sqm restart com [ -z "$ARK_ROOT" ]
    fi
    ```
  - *Impacto:* Evita corrupção total do motor `hfsc_fq_codel`, corrige `ack-filter` em links assimétricos e alinha `fixes_applied` com `checks[]`.

##### Sub-bloco `# 4.` Checagem de MTU e Baby Jumbo (1508) (`doctor.sh:L420-L530`) — Nota: **B**
- **O que faz:** Remove resíduo `device_mtu=1508` de WANs não-PPPoE; em WANs PPPoE com `device_mtu=1508` ou `mtu=1500`, verifica seções `config device` duplicadas/sem `mtu=1508` e MTU real no kernel (`phys_dev` e `pppoe-$wan` vs `/tmp/ark-mtu-probed-$wan`), corrigindo via `ark_ensure_phys_device_mtu`, `05-ark-pppoe-babyjumbo`, `ark_ensure_wan_mtu_fix` e `ark_sync_lan_ipv6_ra_mtu`.
- **Auditoria de engenharia:**
  - *Pontos positivos:* Respeita `is_swconfig` (`L471-L478`, `L495`), respeita teto descoberto por PMTUD em `/tmp/ark-mtu-probed-$wan` (`L461-L466`), e tem fallback limpo para `1492` quando `ark_ensure_phys_device_mtu "$phys_dev" 1508` falha (`ag71xx`/`fec`).
  - *Defeitos reais:*
    1. L501 grava `"/tmp/ark-mtu-probed-$wan"` sem prefixo `${ARK_ROOT}` (`L4-P1-73`).
    2. L527-L530 roda `ark_ensure_wan_mtu_fix` e `ark_sync_lan_ipv6_ra_mtu` em todo `--fix` mesmo fora de qualquer defeito detectado (e sem emitir `add_check`).
    3. Usa `uci -q` direto (L421-L446, L492-L503) em vez de `$uci_cmd`.
    4. Em L510-L512, chama `05-ark-pppoe-babyjumbo` diretamente, o qual dispara `_ark_pppoe_probe_worker` em background (`05-ark-pppoe-babyjumbo:L293`) após o `doctor` encerrar — aceitável pois o worker adquire `ark_try_lock_dir` em `L262`, mas pode executar `uci commit network` após o fim do `doctor --fix`.
- **Confronto com upstream:** RFC 4638 (PPPoE MRU/MTU 1500 sobre Ethernet 1508 bytes); OpenWrt `netifd` `config device` `option mtu 1508` + `config interface wan` `option mtu 1500`.
- **Sugestão:** Prefixar `/tmp/ark-mtu-probed-$wan` com `${ARK_ROOT:-}` em L501, padronizar `uci` com `ARK_ROOT`, e só invocar `ark_ensure_wan_mtu_fix`/`ark_sync_lan_ipv6_ra_mtu` quando houver desvio real detectado.

##### Sub-bloco `# 5.` Conflitos: Flow Offloading vs SQM vs Multi-WAN vs Limites por Dispositivo vs AP/HUB vs QSDK ECM + `qosify` (`doctor.sh:L532-L631`) — Nota: **D**
- **O que faz:** Detecta conflito `qosify` vs SQM (apenas `WARN`); desativa `flow_offloading`/`flow_offloading_hw` se conflitar com SQM, Multi-WAN (≥2 WANs `mwan3`), limites por dispositivo ou Qualcomm QSDK `qca-nss-ecm`; e se `flow_offloading=0` sem esses impedimentos (e `flow_offload_user_disabled != 1`), religa `flow_offloading=1` (+ `_hw=1` se PPE presente).
- **Auditoria de engenharia e conflito com outros módulos (`L4-P0-74`):**
  1. **Contradição direta com `system_hardware_leds.sh:L1264-L1275` e com o próprio Bloco `#17b` (`doctor.sh:L2611-L2612`):** A condição L615 (`elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$flow_user_disabled" != "1" ]`) **NÃO verifica**:
     - se Full Cone NAT (`nft_fullcone` / `einat` / `firewall.@defaults[0].fullcone=1|2`) está ativo — `doctor --fix` religa `flow_offloading=1` no Bloco `#5`, e 2.000 linhas depois no Bloco `#17b` (`L2611`) reporta `WARN: Full Cone ativo com Flow Offloading habilitado: fast-path pode contornar o mapeamento fullcone`!
     - se IPv6-Only (`equipe_dashboard.ipv6.mode=ipv6_only`) ou Jool NAT64 está ativo — o flowtable `ft` do `fw4` faz bypass do hook netfilter do Jool NAT64 (exatamente por isso `system_hardware_leds.sh:L1264-L1267` mantém `flow_offloading=0`).
  2. **Violação de preservação de estado (`saved_*` / `ark_offload_snapshot`):** Em L565-L608, ao desativar offload por SQM/Multi-WAN/Limites, modifica `firewall.@defaults[0]` diretamente **sem chamar `ark_sqm_save_offload_state` (`sqm.sh:L1373`)** e sem pausar o offload Qualcomm ECM (`front_end_ipv4_stop`/`front_end_ipv6_stop`/`defunct_all`), quebrando a restauração fiel em `sync_sqm_flow_offload()` (`sqm.sh:L1427-L1502`). E em L615-L625, se o roteador veio de fábrica com `flow_offloading=0` (sem `flow_offload_user_disabled`), o Doctor impõe `flow_offloading=1` + `flow_offloading_hw=1` sem histórico salvo.
  3. **Falta de guarda `ARK_ROOT`:** L570, L583, L596, L607, L622 chamam `/etc/init.d/firewall reload` sem `[ -z "${ARK_ROOT:-}" ]`; L591-L598 não recarrega `ark-hardware-tune`.
- **Confronto com upstream:** `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` (`L16-L27, L140-L142`)) insere `flowtable ft` com `hook ingress priority 0` e `meta l4proto { tcp, udp } flow offload @ft` em `forward`, contornando `sch_cake` no egress/ingress, regras de marcação `mwan3`, limites por dispositivo em `forward`, `nft_fullcone` e hooks NAT64 do Jool.
- **Sugestão (Nota D -> A):** (`L4-P0-74`)
  - *Antes (`doctor.sh:L564-L573, L615-L625`):*
    ```sh
    	if [ "$flow_offload" = "1" ] && [ "$sqm_has_active" = "1" ]; then
    		if [ "$auto_fix" = 1 ]; then
    			uci -q set firewall.@defaults[0].flow_offloading=0
    			uci -q set firewall.@defaults[0].flow_offloading_hw=0
    			uci commit firewall
    ...
    	elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$flow_user_disabled" != "1" ]; then
    ```
  - *Depois:*
    ```sh
    	local has_fullcone=0 has_nat64_v6only=0
    	[ "$(uci -q get equipe_dashboard.ipv6.mode 2>/dev/null || true)" = "ipv6_only" ] && has_nat64_v6only=1
    	if command -v ark_einat_active >/dev/null 2>&1 && ark_einat_active; then
    		has_fullcone=1
    	elif case "$(uci -q get firewall.@defaults[0].fullcone 2>/dev/null || echo 0)" in 1|2) true ;; *) false ;; esac; then
    		has_fullcone=1
    	fi
    	if [ "$flow_offload" = "1" ] && [ "$sqm_has_active" = "1" ]; then
    		if [ "$auto_fix" = 1 ]; then
    			command -v sync_sqm_flow_offload >/dev/null 2>&1 && sync_sqm_flow_offload || {
    				uci -q set firewall.@defaults[0].flow_offloading=0
    				uci -q set firewall.@defaults[0].flow_offloading_hw=0
    				uci commit firewall
    				[ -z "${ARK_ROOT:-}" ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
    			}
    ...
    	elif [ "$flow_offload" = "0" ] && [ "$sqm_has_active" = "0" ] && [ "$mwan_active_count" -lt 2 ] && [ "$has_dev_limits" = "0" ] && [ "$is_ap_or_hub" = "0" ] && [ "$has_fullcone" = "0" ] && [ "$has_nat64_v6only" = "0" ] && [ "$flow_user_disabled" != "1" ]; then
    ```
  - *Impacto:* Elimina quebra de Full Cone NAT e Jool NAT64, preserva snapshot `saved_*` e unifica política com `sqm.sh` e `system_hardware_leds.sh`.

##### Sub-bloco `# 6.` Checagem de Hardware Offload vs Capacidade do Silício (`doctor.sh:L633-L658`) — Nota: **A**
- **O que faz:** Desativa `flow_offloading_hw` se QSDK ECM for o dono do offload em silício ou se o SoC não possuir acelerador PPE (`has_ppe=0`).
- **Auditoria de engenharia:** Lógica correta e importante (em MediaTek/Qualcomm sem PPE, `flags offload` no `flowtable ft` do `fw4` pode falhar ou gerar warnings de driver). Pequenos ajustes: falta `[ -z "${ARK_ROOT:-}" ]` antes de `/etc/init.d/firewall reload` (L640, L650) e usa `uci -q` sem `$uci_cmd`.
- **Confronto com upstream:** `firewall4` `ruleset.uc:L25-L27` (`if (fw4.default_option("flow_offloading_hw")): flags offload;`).

##### Sub-bloco `# 7.` Checagem de Clientes e Leases (`doctor.sh:L660-L687`) — Nota: **A**
- **O que faz:** Em modo Gateway, verifica se `dnsmasq` está vivo (reiniciando em `--fix` se morto), reconhece `dhcp.lan.ignore=1` como intencional em `ipv6_only`, e conta leases em `/tmp/dhcp.leases` (fallback `/var/dhcp.leases`).
- **Auditoria de engenharia:** Boa integração com `ipv6_only` (`L672-L674`). Detalhes menores: L665 chama `/etc/init.d/dnsmasq restart` sem guarda `[ -z "${ARK_ROOT:-}" ]` e reporta `"FIXED"` sem checar `pidof dnsmasq` pós-restart; L661 usa `uci -q` puro enquanto L672 usa `$uci_cmd`.

##### Sub-bloco `# 8.` / `# 8a.` Modo Ponto de Acesso (AP): DHCP Server (`doctor.sh:L689-L707`) — Nota: **C**
- **O que faz:** Sob guarda `if ark_is_satellite_or_ap` (`# 8.`, `L689-L690`), verifica se `dhcp.lan.ignore=1`; em `--fix`, grava `dhcp.lan.ignore='1'`, `ra='disabled'`, `dhcpv6='disabled'`, comita `dhcp` e recarrega `dnsmasq`.
- **Auditoria de engenharia (`L4-P2-71`, `L4-P1-73`):** Desativa `ra` e `dhcpv6` no UCI mas **esquece de recarregar/reiniciar `/etc/init.d/odhcpd`**, mantendo RAs e DHCPv6 rogue ativos até o próximo reboot! Também não guarda `[ -z "${ARK_ROOT:-}" ]` em `L699` e usa `uci -q` sem `$uci_cmd`.
- **Sugestão:** Adicionar `[ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true` e guarda `ARK_ROOT` em `dnsmasq reload`.

##### Sub-bloco `# 8b.` Modo Ponto de Acesso (AP): SQM Residual (`doctor.sh:L709-L728`) — Nota: **B**
- **O que faz:** Em modo AP, verifica se alguma fila `config queue` em `/etc/config/sqm` está `enabled=1`; em `--fix`, seta `enabled=0` em todas as filas, comita `sqm` e roda `/etc/init.d/sqm stop`.
- **Auditoria de engenharia:** Falta guarda `[ -z "${ARK_ROOT:-}" ]` em `L720`, usa `uci -q` direto, não salva `saved_*` para eventual retorno ao modo Gateway, e duplica parcialmente o stop do Bloco `#16` (`L2516`).

##### Sub-bloco `# 8c.` Modo Ponto de Acesso (AP): Multi-WAN Residual (`doctor.sh:L730-L750`) — Nota: **B**
- **O que faz:** Em modo AP, verifica se alguma `config interface` em `/etc/config/mwan3` está `enabled=1`; em `--fix`, seta `enabled=0`, comita `mwan3` e roda `/etc/init.d/mwan3 stop`.
- **Auditoria de engenharia:** Falta guarda `[ -z "${ARK_ROOT:-}" ]` em `L741`, usa `uci -q` direto, não salva `saved_*`, e duplica parcialmente o stop do Bloco `#16` (`L2512`).

##### Sub-bloco `# 8d.` Proteção Multicast (IGMP Snooping) (`doctor.sh:L752-L789`) — Nota: **A**
- **O que faz:** Verifica coerência entre UCI (`network.lan.igmp_snooping` e `config device` de `br-lan`, contemplando DSA e legado `type=bridge`) e `/sys/class/net/br-lan/bridge/multicast_snooping`, corrigindo em `--fix`.
- **Auditoria de engenharia:** Bem desenhado para OpenWrt 19.07 (swconfig) até 25.12 (DSA). Apenas falta guarda `[ -z "${ARK_ROOT:-}" ]` na escrita L782 (`echo 1 > /sys/class/net/br-lan/bridge/multicast_snooping`) e uso de `$uci_cmd` consistente.
- **Confronto com upstream:** Linux kernel bridge sysfs `/sys/class/net/<br>/bridge/multicast_snooping` (`net/bridge/br_sysfs_br.c`); OpenWrt `netifd` `option igmp_snooping '1'`.

##### Sub-bloco `# 9.` Checagem de Interfaces Mesh Órfãs no Kernel (`doctor.sh:L791-L821`) — Nota: **A**
- **O que faz:** Se não existir nenhum `wifi-iface` com `mode='mesh'` no UCI mas `iw dev` listar interfaces `type mesh point`, remove-as no `--fix` (`nomaster`, `down`, `iw dev del`, `ip link delete`).
- **Auditoria de engenharia:** Lógica limpa e segura. Falta apenas guarda `[ -z "${ARK_ROOT:-}" ]` antes de consultar `iw dev` / destruir interfaces do host (L801, L809-L812) e uso de `$uci_cmd` em L793-L794.

##### Sub-bloco `# 10.` Pureza e Integridade do Firewall (`fw4` vs `fw3` / `iptables`) (`doctor.sh:L823-L882`) — Nota: **B**
- **O que faz:** Em `fw4`, inspeciona `/proc/net/ip_tables_names`/`ip6_tables_names`, `/etc/firewall.user`, `ark_upnp_is_legacy_iptables` e `sqm` com `simple.qos` **sem tocar nem apagar nada mesmo em `--fix`** (apenas `WARN`). Em `fw3`, se `miniupnpd-nftables` estiver instalado, migra via `ark_migrate_upnp_variant` em `--fix`, ou valida `iptables -n -L FORWARD`.
- **Auditoria de engenharia:**
  - *Pontos positivos:* Em `fw4`, respeita integralmente `ARK-DIAG-001` (`cannot_modify: firewall.user e regras de terceiros`) e evita invocar `iptables -L` (que carregaria módulos kernel `ip_tables` por autoload!).
  - *Defeitos reais:*
    1. **Código morto (`L829, L853-L858`, `L4-P2-71`):** `legacy_rules` recebe apenas `""` ou a string literal `"loaded"`. Portanto os ramos `elif echo "$legacy_rules" | grep -qiE 'miniupnpd|upnp'`, `'docker'` e `'mwan3'` **nunca são atingíveis**.
    2. **Falso `FIXED` no `fw3` (`L868-L871`, `L4-P1-76`):** `ark_migrate_upnp_variant >/dev/null 2>&1 || true` descarta falha (ex.: sem internet para baixar `miniupnpd`) e ainda assim reporta `"FIXED"`.
    3. **Futuro falso positivo em `simple.qos` (`L843, L851-L852`, `L4-P2-72`):** Em OpenWrt 24.10 (`sqm-scripts 1.6.0`, commit `33a89d8e`) e 25.12 (`sqm-scripts 1.7.2`, commit `20ba9263`), `simple.qos` realmente ainda chama `verify_iptables` (`L233`). Porém no `master` upstream (`https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/simple.qos` (`L39-L115`)), `simple.qos` já foi portado para `nftables` (`nft_setup`).
- **Sugestão (`L4-P2-71`, `L4-P1-76`, `L4-P2-72`):** Remover código morto `L853-L858`, checar retorno real em `fw3` e inspecionar `simple.qos`:
  - *Antes (`doctor.sh:L843, L853-L858, L868-L871`):*
    ```sh
    		if uci -q show sqm 2>/dev/null | grep -q "\.script='simple.qos'"; then sqm_is_legacy=1; fi
    		...
    			elif echo "$legacy_rules" | grep -qiE 'miniupnpd|upnp'; then ...
    		...
    			if [ "$auto_fix" = 1 ]; then
    				ark_migrate_upnp_variant >/dev/null 2>&1 || true
    				fixes_applied=$((fixes_applied + 1))
    				add_check "Integridade do Firewall (fw3 iptables)" "FIXED" "..."
    ```
  - *Depois:*
    ```sh
    		if _doc_uci show sqm 2>/dev/null | grep -q "\.script='simple.qos'" && grep -q 'verify_iptables' "${ARK_ROOT:-}/usr/lib/sqm/simple.qos" 2>/dev/null; then sqm_is_legacy=1; fi
    		# (remover ramos inatingiveis L853-L858 sobre $legacy_rules)
    		...
    			if [ "$auto_fix" = 1 ]; then
    				if ark_migrate_upnp_variant >/dev/null 2>&1 && ! ark_upnp_is_legacy_nftables_on_fw3; then
    					fixes_applied=$((fixes_applied + 1))
    					add_check "Integridade do Firewall (fw3 iptables)" "FIXED" "..."
    				else
    					add_check "Integridade do Firewall (fw3 iptables)" "WARN" "Falha ao migrar miniupnpd-nftables (verifique acesso ao repositorio)."
    				fi
    ```

##### Sub-bloco `# 11.` Blindagem WAN6 e Processos DHCPv6 (`doctor.sh:L884-L967`) — Nota: **D**
- **O que faz:** Em modo Gateway, detecta processos `odhcp6c` órfãos (`PPid: 1`), interfaces `proto=dhcpv6` sem alias `@<parent_wan>` ou duplicadas/órfãs, e ausência de qualquer `wan6` quando `equipe_dashboard.ipv6.mode` está em `{dual_stack, selective, nptv6, ipv6_only, ipv6_clat}`. Em `--fix`, chama `enable_ipv6_dual_stack` ou `ark_cleanup_dhcpv6_orphans` + `ark_sanitize_wan6_config` + `ifup`.
- **Auditoria de engenharia (`L4-P0-75`, `L4-P1-76`):**
  1. **Destruição silenciosa do modo IPv6 do usuário (`L939-L947`):** Se `v6_mode` for `selective`, `nptv6`, `ipv6_only` ou `ipv6_clat` e `wan6` estiver ausente, `--fix` chama `enable_ipv6_dual_stack` (`network_ipv6_mwan.sh:L567-L655`), que executa `uci set equipe_dashboard.ipv6.mode='dual_stack'` (`L652`) e reconfigura `dhcp.lan` como Dual-Stack, destruindo o modo IPv6 escolhido pelo usuário!
  2. **Falso `FIXED` (`L945, L953-L954`):** Suprime saída/retorno (`|| true`) de `enable_ipv6_dual_stack`, `ark_cleanup_dhcpv6_orphans` e `ark_sanitize_wan6_config`, emitindo `FIXED` mesmo em falha.
  3. **Incompatibilidade BusyBox em `ark_cleanup_dhcpv6_orphans` (`common.sh:L1705`):** Chama `sleep 0.2` (float) e `ps w` fallback; embora o bug de `sleep 0.2` esteja em `common.sh`, é acionado diretamente por `L953`.
  4. **L891 (`pgrep`/`ps`):** Em `ARK_ROOT`, `L891-L897` ainda lê `/proc/$pid/status` do host sem guardar `[ -z "$root_prefix" ]`.
- **Confronto com upstream:** OpenWrt `netifd` alias de interface `@wan` (`openwrt.org/docs/guide-user/network/ipv6/configuration`). `odhcp6c` gerido por `netifd` tem `PPid` igual ao PID do `netifd` (não `1`); `PPid=1` indica instância desacoplada/órfã.
- **Sugestão (Nota D -> A):** (`L4-P0-75`)
  - *Antes (`doctor.sh:L943-L948`):*
    ```sh
    		if [ "$missing_wan6" = 1 ]; then
    			if [ "$auto_fix" = 1 ]; then
    				enable_ipv6_dual_stack >/dev/null 2>&1 || true
    				fixes_applied=$((fixes_applied + 1))
    				add_check "Blindagem WAN6 e DHCPv6" "FIXED" "Interface wan6 ausente em modo Dual-Stack. Criada e vinculada a @wan com DHCPv6 client ativo."
    ```
  - *Depois:*
    ```sh
    		if [ "$missing_wan6" = 1 ]; then
    			if [ "$auto_fix" = 1 ]; then
    				$uci_cmd set network.wan6=interface
    				$uci_cmd set network.wan6.proto='dhcpv6'
    				$uci_cmd set network.wan6.device='@wan'
    				$uci_cmd set network.wan6.reqaddress='try'
    				$uci_cmd set network.wan6.reqprefix='auto'
    				$uci_cmd set network.wan6.norelease='1'
    				$uci_cmd commit network && {
    					[ -z "$root_prefix" ] && ifup wan6 >/dev/null 2>&1 || true
    					fixes_applied=$((fixes_applied + 1))
    					add_check "Blindagem WAN6 e DHCPv6" "FIXED" "Interface wan6 criada em @wan preservando o modo $v6_mode."
    				}
    ```
  - *Impacto:* Preserva integralmente `ipv6_only`, `nptv6`, `selective` e `ipv6_clat`.

##### Sub-bloco `# 11b.` Depreciação de Prefixos IPv6 na LAN (RFC 9096) (`doctor.sh:L969-L988`) — Nota: **C**
- **O que faz:** Verifica via `ark_rfc9096_odhcpd_ok` (`common.sh:L1806-L1816`) se `dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'`, `dhcp.lan.max_preferred_lifetime='45m'`, `max_valid_lifetime='90m'` e `ra_useleasetime='0'` estão presentes; em `--fix`, aplica `ark_sync_rfc9096_odhcpd` e `uci commit dhcp`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-76`, `L4-P2-71`):**
  1. **Opção errada no OpenWrt 24.10 (`piodir` vs `piofolder`):** No `odhcpd` empacotado no OpenWrt `24.10` (`https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` (`L224`) e `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults` (`L5`)), a opção UCI é **`dhcp.odhcpd.piofolder='/tmp/odhcpd-piofolder'`**. A opção `piodir` só passou a existir no OpenWrt `25.12` (`https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` (`L234`) e `openwrt-25.12/.../odhcpd.defaults:L51-L63`, que migra `piofolder` -> `piodir`). Logo, em todo roteador OpenWrt 24.10, `#11b` gera falso `WARN` mesmo com RFC 9096 nativo ativo e grava `piodir` que o `odhcpd` 24.10 ignora!
  2. **Opção inexistente `ra_useleasetime`:** Verificado em `odhcpd` `src/config.c` tanto no `24.10` quanto no `25.12` e `master`: `ra_useleasetime` **não existe** no `odhcpd` upstream.
  3. **Sem restart do `odhcpd` (`L978-L980`):** Executa `$uci_cmd commit dhcp` mas **nunca reinicia `/etc/init.d/odhcpd`**, então as mudanças não entram em vigor (salvo se outro bloco posterior reiniciar o `odhcpd`).
- **Sugestão:** Detectar suporte do binário/versão (`odhcpd` 24.10 `piofolder` vs 25.12+ `piodir`), parar de exigir `ra_useleasetime='0'`, e reiniciar `odhcpd` (quando `[ -z "$root_prefix" ]`) ao aplicar `--fix`.

##### Sub-bloco `# 11b.2` Compatibilidade SLAAC Apple (iOS/macOS) e APs (`doctor.sh:L990-L1021`) — Nota: **B**
- **O que faz:** Se `dhcp.lan.ra_flags` contiver `managed-config` ou `ra_slaac=0`, emite `FAIL`; em `--fix`, remove `managed-config`, seta `other-config`, `ra_slaac=1`, `ra_default=1`, `ra_mininterval=20`, `ra_maxinterval=60` e reinicia `odhcpd`.
- **Auditoria de engenharia e confronto com upstream (`L4-P2-72`):**
  1. **Default stock do OpenWrt 24.10/25.12:** `odhcpd.defaults` (ambas as branches) configura explicitamente `ra_slaac=1` + `managed-config` + `other-config`. Conforme RFC 4861 §4.2 e RFC 4862, a flag `M` (`managed-config`) combinada com PIO `A=1` (`ra_slaac=1`) **não quebra SLAAC em iOS/macOS** (dispositivos Apple obtêm endereço via SLAAC e opcionalmente também via DHCPv6). Classificar o default oficial do OpenWrt como `FAIL` e remover `managed-config` desabilita atribuição stateful DHCPv6 (IA_NA / leases estáticos IPv6) para clientes Windows/Linux/macOS.
  2. **Intervalo de RA agressivo (`ra_mininterval=20`, `ra_maxinterval=60`):** O padrão do `odhcpd` (`src/config.c:L324, L329`) é `ra_maxinterval=600` (`ra_mininterval=200`). Reduzir para 20–60s multiplica por 10× o tráfego multicast ICMPv6 RA no Wi-Fi, acordando clientes móveis/IoT em power-save (contrariando RFC 7772 — *Reducing Energy Consumption of Router Advertisements*).
- **Sugestão (`L4-P2-72`):** Tratar `ra_slaac=0` como `FAIL`, manter `managed-config` (com `ra_slaac=1`) como opção válida (`https://www.rfc-editor.org/rfc/rfc4862.html`) e conservar `ra_maxinterval` moderado conforme RFC 7772 (`https://www.rfc-editor.org/rfc/rfc7772.html`):
  - *Antes (`doctor.sh:L1002-L1011`):*
    ```sh
    		if [ "$has_managed_ra" = 1 ] || [ "$lan_slaac_active" = "0" ]; then
    			if [ "$auto_fix" = 1 ]; then
    				$uci_cmd del_list dhcp.lan.ra_flags='managed-config' 2>/dev/null || true
    				...
    				$uci_cmd set dhcp.lan.ra_mininterval='20'
    				$uci_cmd set dhcp.lan.ra_maxinterval='60'
    ```
  - *Depois:*
    ```sh
    		if [ "$lan_slaac_active" = "0" ]; then
    			if [ "$auto_fix" = 1 ]; then
    				_doc_uci set dhcp.lan.ra_slaac='1'
    				_doc_uci set dhcp.lan.ra_mininterval='60'
    				_doc_uci set dhcp.lan.ra_maxinterval='180'
    ```

##### Sub-bloco `# 11b.3` Sub-redes WAN Conflitantes na Bridge LAN e Hotplugs Fantasmas (`doctor.sh:L1023-L1113`) — Nota: **D**
- **O que faz:** Procura prefixos `*feca:*` em `network.lan.ip6addr`, scripts `/etc/hotplug.d/iface/*ipv6-slaac*` / `*.disabled` / `._*`, sobreposição de prefixo `/64` entre `pppoe-wan` e `br-lan`, rota `^2804:[^:]+:feca:` na `br-lan`, endereços `deprecated` na `br-lan`, `br-lan/accept_ra != 0`, rota default `proto ra` em `pppoe-*`, e prefixos em `/tmp/odhcpd-piodir/*` ausentes de `ubus network.interface.lan`. Em `--fix`, remove tudo isso, faz `rm -rf /tmp/odhcpd-piodir/*`, chama `ark_ipv6_prefix_hygiene` e reinicia `odhcpd`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-76`):**
  1. **Sabotagem direta da RFC 9096 (contradição com `#11b`):** Em `odhcpd` (`https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c` (`L873-L880`)), o propósito exclusivo de `piodir` (`/tmp/odhcpd-piodir`) é **guardar prefixos anteriores que não estão mais ativos na LAN** para continuar anunciando-os nos RAs com `Valid Lifetime = 0` e `Preferred Lifetime = 0` (RFC 9096 §3.5), forçando os clientes LAN a descartarem os IPs antigos imediatamente após troca de prefixo PPPoE! Ao marcar qualquer prefixo não-ativo em `/tmp/odhcpd-piodir/*` como `lan_wan_pfx_conflict=1` (`L1053-L1076`) e executar `rm -rf /tmp/odhcpd-piodir/*` (`L1102`) + restart do `odhcpd` (`L1104`), o Doctor **apaga a memória de depreciação do `odhcpd`**, impedindo que os clientes recebam RAs de lifetime 0 e deixando-os presos no IPv6 morto por até 90 minutos!
  2. **Prefixo pessoal/ISP hardcoded em código de produção (`L1027, L1040, L1082, L1093, L1096`):** `*feca:*` e `^2804:[^:]+:feca:` correspondem a um bloco LACNIC brasileiro específico (`2804::/16`, hexteto `feca`) provavelmente do ambiente de testes do desenvolvedor. Qualquer usuário final cuja operadora delegue um prefixo contendo `:feca:` (ou ULA contendo `feca:`) terá seu IPv6 estático/dinâmico e rotas na `br-lan` **deletados** pelo `--fix`!
  3. **Expurgo de rotas IPv6 em modo AP (`L1043, L1099-L1101`):** Somente `L1046` verifica `! ark_is_satellite_or_ap`. Em modo AP, a `br-lan` aprende rotas IPv6 via RA do roteador mestre, que **sempre** têm `expires <N>sec`. Se qualquer condição disparar `lan_wan_pfx_conflict=1` (ex.: endereço deprecated na `br-lan` em AP), `L1099-L1101` executa `ip -6 route del` em TODAS as rotas com `expires` na `br-lan`, cortando o IPv6 do AP.
  4. **Exclusão de backups do usuário (`L1031, L1092`):** Apaga `/etc/hotplug.d/iface/*.disabled` (arquivos desabilitados deliberadamente pelo administrador).
- **Sugestão (Nota D -> A):** (`L4-P0-76`)
  - *Antes (`doctor.sh:L1023-L1105` — trechos críticos):*
    ```sh
    	for pfx in $($uci_cmd get network.lan.ip6addr 2>/dev/null); do
    		case "$pfx" in *feca:*|*FECA:*) lan_wan_pfx_conflict=1 ;; esac
    	done
    ...
    		if ip -6 route show dev br-lan 2>/dev/null | grep -qiE '^2804:[^:]+:feca:'; then
    			lan_wan_pfx_conflict=1
    		fi
    ...
    				rm -rf /tmp/odhcpd-piodir/* 2>/dev/null || true
    ```
  - *Depois:*
    - Remover completamente as regex hardcoded `*feca:*` e `^2804:[^:]+:feca:`; comparar dinamicamente apenas contra o prefixo `/64` P2P real da `pppoe-wan` (`wan6_p2p_pfx`).
    - Pular o bloco inteiro quando `ark_is_satellite_or_ap` for verdadeiro (como já faz o Bloco `#11`).
    - **Não** deletar `/tmp/odhcpd-piodir/*` nem sinalizar prefixos em depreciação RFC 9096 como conflito; só limpar arquivos corrompidos/órfãos quando excederem o prazo `max_valid_lifetime` (tarefa nativa do próprio `odhcpd`, `src/router.c:L587`).
    - Não apagar `*.disabled` do usuário.
  - *Impacto:* Restaura o funcionamento real da RFC 9096, elimina quebra de clientes com hexteto `feca` e protege IPv6 em modo AP.

##### Sub-bloco `# 11b.4` Conflito de Endereços MAC (Anti-MAC Collision) + tabelas netdev (`doctor.sh:L1115-L1181`) — Nota: **C**
- **O que faz:** Compara o MAC configurado nas WANs (`wan..wan4`) contra o MAC das portas da bridge LAN; em `--fix`, remove clonagem da porta LAN via `ark_ensure_phys_device_mac "$p" ""`. Também detecta e remove tabelas `netdev ark_ipv6_*` no `nftables`.
- **Auditoria de engenharia (`L4-P1-75`):**
  1. **Assunção frágil de `br-lan` como `@device[0]` (`L1135`):** `lan_ports="$($uci_cmd get network.lan.ports || $uci_cmd get network.@device[0].ports || true)"`. Em OpenWrt DSA (21.02–25.12), `network.lan.ports` não existe e `@device[0]` pode ser uma porta WAN criada antes de `br-lan`; deveria localizar a seção `config device` com `option name 'br-lan'`.
  2. **Interrompe após a 1ª colisão (`L1151`):** `break 2` sai dos loops ao encontrar/corrigir a primeira porta LAN conflitante, deixando uma segunda porta em colisão intacta.
  3. **Falso `OK` em modo observacional (`L1177-L1180`):** Quando `mac_collision_found=0` e `rogue_netdev_found=1` com `auto_fix=0` (modo `--auto`/`doctor-run`), cai no `else` (`L1179`) e reporta `"OK"` ocultando a tabela `netdev ark_ipv6_*` parasita!
  4. **Falta de guarda `ARK_ROOT` (`L1161-L1169`):** Executa `nft list tables` / `nft delete table netdev` no host real mesmo sob `ARK_ROOT`.
- **Sugestão (`L4-P1-75`):**
  - *Antes (`doctor.sh:L1135, L1151, L1177-L1180`):*
    ```sh
    	lan_ports="$($uci_cmd get network.lan.ports 2>/dev/null || $uci_cmd get network.@device[0].ports 2>/dev/null || true)"
    	...
    							break 2
    	...
    	elif [ "$rogue_netdev_found" = 1 ] && [ "$auto_fix" = 1 ]; then
    		add_check "Unicidade de MAC WAN/LAN" "FIXED" "Tabelas netdev parasitas removidas do firewall de bridge."
    	else
    		add_check "Unicidade de MAC WAN/LAN" "OK" "Sem colisão de endereços MAC entre portas da bridge LAN e WAN."
    ```
  - *Depois:*
    ```sh
    	lan_ports="$(_doc_uci get network.lan.ports 2>/dev/null || true)"
    	if [ -z "$lan_ports" ]; then
    		for d_sec in $(_doc_uci show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
    			[ "$(_doc_uci get "network.$d_sec.name" 2>/dev/null)" = "br-lan" ] && { lan_ports="$(_doc_uci get "network.$d_sec.ports" 2>/dev/null || true)"; break; }
    		done
    	fi
    	...
    							break
    	...
    	elif [ "$rogue_netdev_found" = 1 ]; then
    		if [ "$auto_fix" = 1 ]; then
    			add_check "Unicidade de MAC WAN/LAN" "FIXED" "Tabelas netdev parasitas removidas do firewall de bridge."
    		else
    			add_check "Unicidade de MAC WAN/LAN" "WARN" "Tabela netdev parasita (ark_ipv6_*) detectada no nftables."
    		fi
    ```

##### Sub-bloco `# 11b.5` Higienização de Túnel 464xlat (`doctor.sh:L1183-L1208`) — Nota: **B**
- **O que faz:** Quando `ipv6.mode != ipv6_clat` e `network.wan.proto` é `pppoe|dhcp|static`, identifica seções `network.*` ativas com `proto='464xlat'` e as deleta em `--fix` (visando eliminar flood DNS `ipv4only.arpa`).
- **Auditoria de engenharia:** Em L1202 faz `commit network` mas não executa `ifdown "$xlat_s"` antes de deletar a seção nem recarrega `network` — a interface `464-*` no kernel/netifd permanece ativa até o próximo reload de rede. Também pode deletar um túnel `464xlat` legitimamente criado pelo usuário numa WAN secundária (ex.: modem LTE `wan2` IPv6-only com `wan` principal PPPoE).
- **Sugestão:** Filtrar apenas seções cujo `tunlink` aponte para a WAN dual-stack (ou com nome `ark_clat*`), e rodar `ifdown "$xlat_s"` antes de deletar quando `[ -z "$root_prefix" ]`.

##### Sub-bloco `# 11c.` Coerência do Protocolo IPv6 (Dashboard vs WAN vs LAN + NPTv6) (`doctor.sh:L1210-L1417`) — Nota: **C**
- **O que faz:** Em modo Gateway, alinha `dhcp.lan.{ra,dhcpv6,ndp}`, `dhcp.@dnsmasq[0].filter_aaaa`, `dhcp.lan.dns`, `ra_pref64`, e (em `nptv6`) `firewall.@zone[wan].masq6` (ativando em Multi-WAN ou removendo e migrando para `dual_stack` em Single-WAN).
- **Auditoria de engenharia (`L4-P1-76`):**
  1. **Escrita fora dos limites em `firewall.@zone[$z_idx]` (`L1358-L1384`):** Se nenhuma zona do firewall tiver `name='wan'` (ex.: renomeada), o loop `while` termina com `z_idx` apontando para um índice inexistente e `wan_masq6=""`. Com `mwan_cnt >= 2`, `L1381` executa `$uci_cmd set "firewall.@zone[$z_idx].masq6=1"` (falha silenciosa por `-q`), incrementa `fixes_applied` e reporta `"FIXED"`!
  2. **Reversão forçada de `nptv6` em Single-WAN (`L1393-L1401`):** Se o usuário escolheu `nptv6` intencionalmente em Single-WAN (ex.: provedor que entrega apenas `/64` sem PD ou necessidade de ULA + NAT66), `--fix` apaga `masq6` e **sobrescreve `equipe_dashboard.ipv6.mode='dual_stack'`**.
  3. **Reload ausente no ramo Multi-WAN (`L1380-L1384`):** Comita `firewall` com `masq6=1`, mas não executa `/etc/init.d/firewall reload` (diferente do ramo Single-WAN em L1399).
  4. **Sem recarregamento de `network` quando `dns` ou `relay` mudam em `dhcp.wan` (`L1260-L1270`):** Em `nptv6` + `relay=1`, ajusta `dhcp.wan` mas só dispara `odhcpd restart` se cair em L1284.
- **Confronto com upstream:** `firewall4` `ruleset.uc:L353-L357` (`zone.masq6` gera masquerade IPv6 em `srcnat_<zone>`).
- **Sugestão (`L4-P1-76`):**
  - *Antes (`doctor.sh:L1358-L1384`):*
    ```sh
    				z_idx=0
    				while true; do
    					z_name="$($uci_cmd get firewall.@zone[$z_idx].name 2>/dev/null || echo '')"
    					[ -z "$z_name" ] && break
    					if [ "$z_name" = "wan" ]; then
    						wan_masq6="$($uci_cmd get firewall.@zone[$z_idx].masq6 2>/dev/null || echo '0')"
    						break
    					fi
    					z_idx=$((z_idx + 1))
    				done
    				...
    					if [ "$wan_masq6" != "1" ]; then
    						if [ "$auto_fix" = 1 ]; then
    							$uci_cmd set "firewall.@zone[$z_idx].masq6=1"
    							$uci_cmd commit firewall
    ```
  - *Depois:*
    ```sh
    				local wan_z_found=0
    				z_idx=0
    				while true; do
    					z_name="$(_doc_uci get "firewall.@zone[$z_idx].name" 2>/dev/null || echo '')"
    					[ -z "$z_name" ] && break
    					if [ "$z_name" = "wan" ]; then
    						wan_z_found=1
    						wan_masq6="$(_doc_uci get "firewall.@zone[$z_idx].masq6" 2>/dev/null || echo '0')"
    						break
    					fi
    					z_idx=$((z_idx + 1))
    				done
    				...
    					if [ "$wan_z_found" = 1 ] && [ "$wan_masq6" != "1" ]; then
    						if [ "$auto_fix" = 1 ] && _doc_uci set "firewall.@zone[$z_idx].masq6=1" && _doc_uci commit firewall; then
    							[ -z "$root_prefix" ] && [ -x /etc/init.d/firewall ] && /etc/init.d/firewall reload >/dev/null 2>&1 || true
    ```

##### Sub-bloco `# 11c.2` Fallback NAT64 / DNS64 (Jool para IPv6 Puro) (`doctor.sh:L1419-L1532`) — Nota: **B**
- **O que faz:** Verifica coerência do Jool NAT64 (`ark_nat64`), tag DHCP `ark_v6only`, `/etc/ark/ark_nat64.sh`, include `firewall.ark_nat64`, chain `prerouting_dns64`, `ra_pref64` e DNS64 (`2606:4700:4700::64`) quando `ipv6_only` global ou por dispositivo está ativo; remove instância/script residual caso nenhum cenário IPv6-only esteja ativo.
- **Auditoria de engenharia:**
  - *Pontos positivos:* Usa corretamente `ark_jool_instance_running "ark_nat64"` (`L1462, L1511`), respeitando o guardrail **AL-ARK-014**!
  - *Defeitos reais:*
    1. `nat64_orphan_dhcp_cnt`, `nat64_h`, `nat64_hmac`, `nat64_dsec` não são declaradas `local` (`L4-P2-70`).
    2. Em `L1460-L1461`: `nat64_issues="pacotes Jool..."` **sobrescreve** o valor anterior de `nat64_issues` definido em `L1458` (`nat64_orphan_dhcp_cnt`), perdendo o diagnóstico de tag DHCP órfã.
    3. Em `L1485-L1498` (`L4-P1-76`): suprime todos os códigos de retorno (`|| true`) e reporta `"FIXED"` sem reverificar se `ark_jool_instance_running "ark_nat64"` passou a retornar `0`.
    4. `L1477` e `L1322` exigem hardcoded o DNS64 da Cloudflare (`2606:4700:4700::64`), gerando falso `WARN`/`FAIL` se o usuário usa DNS64 alternativo (ex.: Google `2001:4860:4860::6464` ou NAT64/DNS64 próprio).
- **Sugestão:** Concatenar `nat64_issues` em L1461 em vez de sobrescrever; verificar pós-condição `ark_jool_instance_running` antes de emitir `FIXED`; declarar variáveis `local`.

##### Sub-bloco `# 11d.` Integridade do Multi-WAN (`mwan3`) (`doctor.sh:L1534-L1577`) — Nota: **B**
- **O que faz:** Verifica se interfaces e members em `/etc/config/mwan3` referenciam seções ativas em `/etc/config/network`; em `--fix`, chama `ensure_mwan3_ark_config`, comita `mwan3` e recarrega `/etc/init.d/mwan3`.
- **Auditoria de engenharia:** Respeita `ARK_ROOT` (`$mwan3_conf`, `$uci_cmd`, `[ -z "$root_prefix" ]`). Contudo, `ensure_mwan3_ark_config >/dev/null 2>&1 || true` (`L1564`) ignora erro antes de declarar `"FIXED"` (`L4-P1-76`), e não checa `equipe_dashboard.mwan3.user_disabled` antes de rodar `/etc/init.d/mwan3 reload` (`L1566` — se `mwan3` estiver desabilitado pelo usuário, `reload` pode ser inócuo ou reiniciar dependendo do init script).
- **Sugestão:** Checar `ark_is_init_enabled mwan3` antes de `reload` e validar retorno de `ensure_mwan3_ark_config`.

##### Sub-bloco `# 12.` Blindagem de Rádios Wi-Fi (Auto-Ativação de Fábrica) (`doctor.sh:L1579-L1602`) — Nota: **A**
- **O que faz:** Se `equipe_dashboard.main.wifi_user_disabled != 1` e **todos** os `wifi-device` estiverem `disabled=1` (estado virgem pós-flash do OpenWrt), emite `WARN` ou ativa via `ark_auto_enable_factory_wifi` em `--fix`.
- **Auditoria de engenharia:** Boa preservação da escolha do usuário (`wifi_user_disabled=1`, verificado com `wifi.sh:L627, L646`). Pequeno detalhe: se `ark_auto_enable_factory_wifi` falhar (retornar `1`), `L1593` tem `|| true` e ainda reporta `"FIXED"`. Além disso, `ark_auto_enable_factory_wifi` (`common.sh:L2132`) dispara seu próprio `(sleep 1; wifi reload) &` em background, que pode concorrer com o segundo `(sleep 1; wifi reload) &` disparado em `doctor.sh:L2311` se `#12b/#12c/#12d` também modificarem `wireless`!

##### Sub-bloco `# 12b.` (1º — rótulo duplicado!) Coerência Criptográfica Wi-Fi (`doctor.sh:L1604-L1731`) — Nota: **B**
- **O que faz:** Para SSIDs presentes em ≥2 `wifi-iface` AP ativas (rede unificada), verifica divergência de senha (`FAIL` somente leitura — corretamente nunca altera senhas!) e divergência de criptografia (respeitando `equipe_dashboard.wifi.split_enc=1` e tratando 6 GHz `sae` como compatível com `sae-mixed`); em `--fix`, unifica para `sae-mixed` (ou `psk2` se nenhuma banda usa SAE; `sae` + `ieee80211w=2` em 6 GHz).
- **Auditoria de engenharia (`L4-P2-71`):**
  1. **Pontos positivos:** Nunca modifica nem expõe `$s_key` em mensagens/logs; respeita `split_enc=1`; trata 6 GHz WPA3 mandatório (`sae` + `ieee80211w=2`, IEEE 802.11ax-2021 / Wi-Fi 6E).
  2. **Glob injection na deduplicação de SSID (`L1627-L1629`):** `case "|${processed_ssids}|" in *"|${chk_ssid}|"*) continue ;; esac` usa `$chk_ssid` sem escape em padrão `case`: um SSID contendo `*`, `?`, `[` ou `|` causa colisões/pulos indevidos na auditoria.
  3. **Comparação assimétrica `sae` vs `sae-mixed` (`L1677`):** `! { [ "$s_enc_norm" = "sae" ] && [ "$first_enc" = "sae-mixed" ]; }` aceita `(banda1=sae-mixed, banda2=sae)` mas rejeita `(banda1=sae, banda2=sae-mixed)` dependendo da ordem das seções no `/etc/config/wireless`!
  4. **PMF ao migrar para `sae-mixed` (`L1712`):** Se a banda tinha `ieee80211w='0'` explícito (de `psk2`) e é unificada para `sae-mixed`, `L1712` não remove nem ajusta `ieee80211w='1'` — e no `hostapd.sh` (`openwrt-24.10:L692`) `set_default ieee80211w 1` **só aplica se `ieee80211w` estiver vazio**, não sobrescrevendo `0`, o que faz `hostapd` falhar ao subir WPA3 SAE!
- **Sugestão:** Tornar a comparação simétrica (`sae`/`sae-mixed`), setar `ieee80211w=1` (ou deletar `0`) ao aplicar `sae-mixed`, e usar `printf '%s\n' "$processed_ssids" | grep -Fxq -- "$chk_ssid"` em vez de `case` com glob.

##### Sub-bloco `# 12b.` (2º — rótulo duplicado!) Compatibilidade WPA3 vs 802.11r (FT-SAE) e `wnm_sleep_mode` (`doctor.sh:L1733-L1773`) — Nota: **C**
- **O que faz:** Itera todos os `wifi-iface`, remove `wnm_sleep_mode=1` silenciosamente em `--fix` (sem `add_check`!), e sempre que `encryption` casa `*sae*|*owe*` com `ieee80211r=1`, remove `ieee80211r`, `ft_over_ds`, `ft_psk_generate_local` e `mobility_domain`.
- **Auditoria de engenharia e confronto com upstream (`L4-P1-71`):**
  1. **Contradição com o próprio comentário e com `hostapd.sh` 24.10/25.12:** O comentário em `L1734` afirma corretamente que o problema é `ft_psk_generate_local=1` em redes WPA3. Porém o código em `L1746-L1759` **nunca lê `ft_psk_generate_local`**, deletando `ieee80211r` e `mobility_domain` de **toda** rede WPA3/OWE! No OpenWrt `24.10` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh` (`L969-L975`)) e `25.12` (`L935-L942`), combinados com `netifd-wireless.sh:L270-L276` (`sae` -> `auth_type=sae`, `sae-mixed` -> `auth_type=psk-sae`), o `hostapd.sh` **já define `set_default ft_psk_generate_local 0`** para `sae` e `psk-sae` e deriva automaticamente `r0kh`/`r1kh`! Assim, em instalações multi-AP usando FT-SAE válido (`ft_psk_generate_local=0`), `doctor --fix` destrói o Fast Transition 802.11r!
  2. **Remoção silenciosa de `wnm_sleep_mode=1` (`L1738-L1743`):** Não emite `add_check` nem incrementa `fixes_applied`, mas dispara `wifi_needs_reload=1` (derrubando todos os clientes Wi-Fi).
  3. **Uso de `uci -q` sem `$uci_cmd` em `L1737`** (`L4-P1-73`) e **rótulo `# 12b.` duplicado** (`L1604` e `L1733`).
- **Sugestão:** Em `*sae*|*owe*` com `ieee80211r=1`, verificar se `ft_psk_generate_local=1` (e nesse caso corrigir para `ft_psk_generate_local=0`, ou avisar em `WARN` se `r0kh`/`r1kh` ausentes em OpenWrt legado <22.03), preservando FT-SAE válido em 24.10/25.12.

##### Sub-bloco `# 12c.` Auditoria e Autocura de Band Steering (`usteer` / Qualcomm QSDK / SON) (`doctor.sh:L1775-L2040`) — Nota: **D**
- **O que faz:** (1) Em Qualcomm QSDK/SON (`ark_has_qualcomm_son`), calibra `rrm=1`, `ieee80211k/rrm_*/bss_transition/rnr/disassoc_low_ack=0` e `cfg80211tool` (`wifi2`/`ath2`) sem instalar `usteer`. (2) Em OpenWrt padrão com SSID unificado (salvo `equipe_dashboard.wifi.usteer_enabled=0`), verifica se `usteer` está instalado e ativo; em `--fix`, calibra opções 802.11k/v/RNR/`auth_cache`/`disassoc_low_ack=0`, roda `ark_usteer_apply_defaults`, habilita/inicia `usteer`, ou **baixa e instala `usteer` via internet (`apk add`/`opkg install`)** se `/overlay >= 1200 KB`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-77`, `L4-P1-71`):**
  1. **Violação direta de AL-ARK-021 (`user_disabled`/`user_removed`) e briga com o Bloco `#26` na mesma execução (`L4-P0-77`):** `L1817` só testa `equipe_dashboard.wifi.usteer_enabled = 0`. Se o usuário desativou ou removeu `usteer` pelo Gerenciador de Recursos (`ezsetup.sh:L268`, `equipe_dashboard.usteer.user_disabled=1` ou `user_removed=1`), `#12c` **ignora essa política**: sob `--fix`, chega a **reinstalar `usteer` via internet** (`L1991-L1997`), habilita e inicia o daemon (`L1964-L1965` / `L2021-L2022`) **ANTES** de gravar `usteer_enabled=1` (`L1968` / `L2024` — invertendo a ordem exigida por AL-ARK-021!), e **nunca chama `ark_clear_feature_user_disabled usteer`**. Resultado: 600 linhas depois, na mesma execução de `--fix`, o Bloco `#26` (`L2628-L2634` -> `ark_post_upgrade_hygiene`) vê `usteer.user_disabled=1` com daemon rodando e **desliga e desabilita `usteer` novamente**!
  2. **Sobrescrita de `local_mode=0` multi-AP (`L1886, L1922` -> `common.sh:L3694`):** Em `usteer` upstream (`https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/config/usteer` (`L11`)), `local_mode='0'` habilita troca de estado entre múltiplos APs na LAN. `L1886` considera `usteer_lm != "1"` como erro de calibração e força `local_mode='1'`, quebrando coordenação multi-AP! (Nota: os valores negativos `-70`/`-74`/`-78` em `band_steering_min_snr`/`roam_scan_snr`/`roam_trigger_snr` e `link_measurement_interval=0` **são válidos** no `usteer` upstream, pois o `usteer` trata valores negativos como dBm absolutos; porém `max_retries='3'` em `common.sh:L3706` **não existe** em `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/init.d/usteer` (`L84-L95`), cujo nome real é `max_retry_band`.)
  3. **Opção UCI obsoleta `ieee80211v` (`L1908, L1911, L1954, L1957, L2012, L2015`):** Removida do OpenWrt `hostapd.sh` (`24.10` e `25.12` usam apenas `bss_transition`).
  4. **Sobrescrita da variável `overlay_free_kb` (`L1820`):** Redeclara `local overlay_free_kb` ignorando `ARK_ROOT` (`df -k /overlay`), e em `L1985` faz `ping -c 1 -W 2 1.1.1.1` / `8.8.8.8` + `apk add`/`opkg install` sem guardar `[ -z "$root_prefix" ]`!
  5. **QSDK `cfg80211tool` hardcoded (`L1804-L1805`):** Assume `wifi2`/`ath2` como rádio 6 GHz sem guarda `ARK_ROOT` (pode não corresponder a todos os alvos QSDK).
- **Sugestão (Nota D -> A):** (`L4-P0-77`, `L4-P1-71`)
  - *Antes (`doctor.sh:L1817-L1819`):*
    ```sh
    	elif [ "$($uci_cmd get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '')" = "0" ]; then
    		add_check "Band Steering (usteer)" "OK" "Band Steering (usteer) desativado manualmente pelo usuario."
    ```
  - *Depois:*
    ```sh
    	elif [ "$($uci_cmd get equipe_dashboard.wifi.usteer_enabled 2>/dev/null || echo '')" = "0" ] || \
    	     [ "$($uci_cmd get equipe_dashboard.usteer.user_disabled 2>/dev/null || echo 0)" = "1" ] || \
    	     [ "$($uci_cmd get equipe_dashboard.usteer.user_removed 2>/dev/null || echo 0)" = "1" ]; then
    		add_check "Band Steering (usteer)" "OK" "Band Steering (usteer) desativado/removido manualmente pelo usuario (preservado)."
    ```
  - Nunca executar `apk add`/`opkg install` em `--fix` (apenas emitir `WARN` recomendando instalação explícita); gravar `usteer_enabled=1` e `ark_clear_feature_user_disabled usteer` **antes** de `enable`/`restart`; não forçar `local_mode=1` se o usuário tiver configurado `local_mode=0` (multi-AP); remover `ieee80211v`.

##### Sub-bloco `# 12d.` Estabilidade Wi-Fi Mobile & IoT (`doctor.sh:L2042-L2204`) — Nota: **D**
- **O que faz:** Audita e em `--fix` impõe em **todas** as interfaces AP (`all_ap_secs`, incluindo interfaces `disabled=1`!): `wpa_group_rekey=0`, `disassoc_low_ack=0`, `skip_inactivity_poll=0`, `max_inactivity=600`, `multicast_to_unicast=0` (2.4 GHz) / `1` (5/6 GHz), `dtim_period=1` (2.4 GHz); e em todos os rádios: `he_twt_required=0`, `he_twt_responder=0`, deleção de `twt_responder`, e em 2.4 GHz `legacy_rates=0` + deleção de `beacon_rate`.
- **Auditoria de engenharia e confronto com upstream (`L4-P1-71`):**
  1. **Desativação permanente de rotação GTK (`wpa_group_rekey=0`, `L2063-L2068`):** Em `hostapd.conf` (`https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf` (`L2037-L2039`)), o padrão seguro para CCMP/GCMP já é `86400` segundos (24 horas), não 5 minutos! Definir `wpa_group_rekey=0` desativa indefinidamente a rotação da chave de grupo (GTK): qualquer cliente desconectado ou revogado continua podendo decifrar tráfego broadcast/multicast até o próximo reinício do `hostapd`.
  2. **Falsos positivos e `wifi reload` desnecessário em OpenWrt 24.10/25.12 stock (`L2080-L2087`, `L2153-L2161`):**
     - Em `hostapd.sh` (`openwrt-24.10:L620`, `openwrt-25.12:L575`), `set_default skip_inactivity_poll 0` já é `0` quando omitido. `L2081` testa `[ "$cur_skip_poll" != "0" ]`, acusando uma opção vazia (que já equivale a `0`!) como *"Sondagem hostapd desligada causando expulsão prematura"* (o exato oposto do comportamento real!).
     - Em `hostapd.sh` (`openwrt-24.10:L151`, `openwrt-25.12:L160`), `set_default legacy_rates 0` já é `0` quando omitido. `L2154` testa `[ "$cur_leg" != "0" ]`, acusando falso `WARN` em todo OpenWrt 24.10/25.12 stock e disparando `wifi reload` (queda de todos os clientes!).
     - Em `netifd-wireless.sh` (`openwrt-24.10:L309`), `multicast_to_unicast` já assume default `1` quando omitido em 5/6 GHz; `L2117` também dispara falso `WARN` em 5/6 GHz stock!
  3. **Opção UCI fantasma `he_twt_responder` e curto-circuito no `||` (`L2140-L2148`):** Em `mac80211.sh` (`openwrt-24.10:L60, L452, L475` e `openwrt-25.12:L60, L452, L474`), apenas **`he_twt_required`** existe; `he_twt_responder` não existe no schema `wifi-scripts` do OpenWrt. Além disso, `L2140` encadeia `uci get he_twt_required || uci get he_twt_responder || uci get twt_responder`: se `he_twt_required=0` (retorno 0), o `||` sofre curto-circuito e nunca detecta `twt_responder=1` ou `he_twt_responder=1`!
  4. **Dreno de bateria com `dtim_period=1` (`L2125-L2134`):** Em `mac80211.sh:L567`, o padrão OpenWrt é `2`. Forçar `dtim_period=1` acorda todo dispositivo móvel/IoT em power-save a cada beacon (100 ms em vez de 200 ms), dobrando despertares de rádio em 2.4 GHz.
  5. **Incorreção factual nas mensagens (`L2177, L2202`):** Informa *"abaixo de 24h"* / *"sono blindado 24h"*, mas seta `max_inactivity=600` (`ap_max_inactivity=600` em `hostapd.conf:L525-L526`), que são **600 segundos = 10 minutos** (o default do `hostapd` é 300s = 5 minutos).
  6. **Sobrescrita da escolha do usuário em `wifi.sh`:** Quando o usuário desliga `wifi-iot-optimize 0` (`wifi.sh:L1441-L1453`, que deleta `disassoc_low_ack` e seta `iot_stability=0`), o próximo `doctor --fix` reimpõe tudo de volta!
- **Sugestão (`L4-P1-71`):**
  - *Antes (`doctor.sh:L2062-L2086, L2140-L2161`):*
    ```sh
    			local cur_rekey="$($uci_cmd get "wireless.$chk_iface.wpa_group_rekey" 2>/dev/null || echo '')"
    			if [ "$cur_rekey" != "0" ]; then ... $uci_cmd set "wireless.$chk_iface.wpa_group_rekey=0"
    			local cur_skip_poll="$($uci_cmd get "wireless.$chk_iface.skip_inactivity_poll" 2>/dev/null || echo '')"
    			if [ "$cur_skip_poll" != "0" ]; then ...
    			local cur_twt="$($uci_cmd get "wireless.$r.he_twt_required" 2>/dev/null || $uci_cmd get "wireless.$r.he_twt_responder" 2>/dev/null || $uci_cmd get "wireless.$r.twt_responder" 2>/dev/null || echo '0')"
    			local cur_leg="$($uci_cmd get "wireless.$r.legacy_rates" 2>/dev/null || echo '')"
    			if [ "$cur_leg" != "0" ]; then ...
    ```
  - *Depois:*
    ```sh
    			# Tratar "" como default 0 em skip_inactivity_poll e legacy_rates (hostapd.sh 24.10/25.12)
    			local cur_skip_poll="$(_doc_uci get "wireless.$chk_iface.skip_inactivity_poll" 2>/dev/null || echo '0')"
    			[ "$cur_skip_poll" = "1" ] && { skip_poll_forced=$((skip_poll_forced + 1)); [ "$auto_fix" = 1 ] && _doc_uci set "wireless.$chk_iface.skip_inactivity_poll=0"; }
    			# Preservar rotacao GTK segura (86400s = 24h) em vez de 0 permanente
    			local cur_rekey="$(_doc_uci get "wireless.$chk_iface.wpa_group_rekey" 2>/dev/null || echo '86400')"
    			[ "$cur_rekey" -gt 0 ] 2>/dev/null && [ "$cur_rekey" -lt 3600 ] && { rekey_mismatch=$((rekey_mismatch + 1)); [ "$auto_fix" = 1 ] && _doc_uci set "wireless.$chk_iface.wpa_group_rekey=86400"; }
    			# Checar he_twt_required e chave legada twt_responder separadamente (sem he_twt_responder fantasma)
    			if [ "$(_doc_uci get "wireless.$r.he_twt_required" 2>/dev/null || echo 0)" = "1" ] || [ "$(_doc_uci get "wireless.$r.twt_responder" 2>/dev/null || echo 0)" = "1" ]; then
    				twt_mismatch=$((twt_mismatch + 1))
    				[ "$auto_fix" = 1 ] && { _doc_uci set "wireless.$r.he_twt_required=0"; _doc_uci delete "wireless.$r.twt_responder" 2>/dev/null || true; }
    			fi
    			local cur_leg="$(_doc_uci get "wireless.$r.legacy_rates" 2>/dev/null || echo '0')"
    			[ "$cur_leg" = "1" ] && { legacy_mismatch=$((legacy_mismatch + 1)); [ "$auto_fix" = 1 ] && _doc_uci set "wireless.$r.legacy_rates=0"; }
    ```

##### Sub-bloco `# 12e.` Higiene de Nós Zumbis IoT & Ar 2.4 GHz (`doctor.sh:L2206-L2308`) — Nota: **D**
- **O que faz:** Em interfaces AP 2.4 GHz, lê `iw dev <wif> station dump` (ou `${ARK_ROOT}/tmp/mock_iw_station_dump`), seleciona estações com `inactive time >= 600000` ms e `tx failed >= 500`, filtra safelist por hostname (DHCP leases + UCI `dhcp`), e em `--fix` desconecta via `ubus call hostapd.<wif> del_client` + `iw dev <wif> station del`.
- **Auditoria de engenharia e confronto com upstream (`L4-P0-80`, `L4-P2-71`):**
  1. **Safelist de dispositivos pessoais quebrada em `uci show dhcp` (`L2274-L2276`, `L4-P0-80`):**
     ```sh
     cand_host="$($uci_cmd show dhcp 2>/dev/null | grep -i "$cand_mac" -B 2 | awk -F= '/\.name=/{print tolower($2)}' | tr -d "'\"" | head -n 1)"
     ```
     - **Opção `-B 2` após o padrão `"$cand_mac"`:** Sob `POSIXLY_CORRECT` / `grep` POSIX estrito, `-B` e `2` são interpretados como nomes de arquivos (`grep: -B: No such file or directory`), falhando silenciosamente e deixando `cand_host=""`.
     - **Ordem UCI quebrada:** Em `/etc/config/dhcp`, `dhcp.<sec>.name=` frequentemente vem **DEPOIS** de `.mac=` (ou a >2 linhas quando há `ip`, `dns`, `tag`, `duid`), e `-B 2` pode capturar o `.name=` da seção `host` **anterior**!
     - **Consequência:** Celulares/notebooks com reserva DHCP estática (sem entrada ativa em `/tmp/dhcp.leases` ou com hostname `*`) perdem a proteção da safelist e recebem deauth forçado (`del_client` + `station del`)! Enquanto isso, `common.sh:L2793` já provê `find_dhcp_host()` que faz a busca exata por seção!
  2. **Falso match na safelist por substring `pc` (`L2277`, `L4-P2-71`):** `grep -qiE '...|pc|...'` sem fronteira casa `ipcam`/`ipcamera` (excluindo câmeras IP zumbis da limpeza).
  3. **Validação de `$cand_mac` (`L2286`):** Interpola `$cand_mac` em JSON `ubus` sem validar formato MAC (`^[0-9a-fA-F:]{17}$`).
- **Sugestão (Nota D -> A):** (`L4-P0-80`)
  - *Antes (`doctor.sh:L2274-L2276`):*
    ```sh
    				if [ -z "$cand_host" ]; then
    					cand_host="$($uci_cmd show dhcp 2>/dev/null | grep -i "$cand_mac" -B 2 | awk -F= '/\.name=/{print tolower($2)}' | tr -d "'\"" | head -n 1)"
    				fi
    ```
  - *Depois:*
    ```sh
    				if [ -z "$cand_host" ] || [ "$cand_host" = "*" ]; then
    					local cand_sec=""
    					cand_sec="$($uci_cmd show dhcp 2>/dev/null | awk -F= -v m="$(printf '%s' "$cand_mac" | tr 'a-f' 'A-F')" '
    						/\.mac=/ { v=$2; gsub(/^\047|\047$/, "", v); if (toupper(v)==m) { k=$1; sub(/^dhcp\./,"",k); sub(/\.mac$/,"",k); print k; exit } }')"
    					[ -n "$cand_sec" ] && cand_host="$($uci_cmd get "dhcp.$cand_sec.name" 2>/dev/null | tr 'A-Z' 'a-z' || true)"
    				fi
    ```

##### Sub-bloco não numerado (pós-Bloco `# 12`): Recarga assíncrona `wifi reload` e reaplicação AQL (`doctor.sh:L2310-L2322`) — Nota: **C**
- **O que faz:** Se qualquer sub-bloco de `#12` marcou `wifi_needs_reload=1` com `auto_fix=1`, dispara subshell em background `(sleep 1; wifi reload; rm -f caches; sleep 2; . hw-tune.sh; ark_hw_apply_wifi_aql sqm|restore) &`.
- **Auditoria de engenharia e confronto com upstream (`L4-P1-71`):**
  1. **Execução fora de lock:** Roda em background (`&`) **depois** que `handle_doctor()` já liberou `ark-doctor.lockdir` e `ark_mutation.lock` — correndo contra mutações subsequentes e contra os próprios hotplugs `net/99-ark-doctor` que `wifi reload` dispara!
  2. **Sem guarda `[ -z "${ARK_ROOT:-}" ]`:** Em testes sob `ARK_ROOT` com `auto_fix=1` e `wifi_needs_reload=1`, executa `wifi reload` real!
  3. **Corrida com `wifi reload` / DFS vs `mac80211` debugfs AQL:** `wifi reload` no OpenWrt 24.10/25.12 é assíncrono (bringup de `hostapd` e CAC DFS levam 3–60s); `sleep 2` aplica AQL no debugfs (`https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/debugfs.c` (`L96-L361, L667-L675`) e `v6.6`: `aql_enable`, `aql_threshold`, `aql_txq_limit`, `airtime_flags`, `aqm` — todos caminhos reais verificados) antes de a largura estabilizar em `iw dev` (`hw-tune.sh:L2026`).
  4. **Violação de `wifi6_accel=0` (`L2318`):** Quando SQM está desligado, chama `ark_hw_apply_wifi_aql "restore"`: olhando `hw-tune.sh:L1955-L1958`, o modo `"restore"` **ignora `equipe_dashboard.wifi.wifi6_accel=0`** e ainda grava `aql_enable=1`, `airtime_flags=3`, `aql_threshold`, `aql_txq_limit` e `aqm`!
- **Sugestão:** Guardar `L2310` com `[ -z "${ARK_ROOT:-}" ]`; não sobrescrever AQL quando `wifi6_accel=0`; sincronizar com `ark-hardware-tune` ou aguardar estabilização do rádio antes de aplicar AQL.

##### Sub-bloco `# 13.` Sincronização de Horário (NTP) & Preservação de Relógio (`doctor.sh:L2324-L2376`) — Nota: **D**
- **O que faz:** Normaliza fuso `BRT3BRST*` -> `<-03>3` em `--fix`; se `cur_year < 2025`, inicia `ark-clock-preserver` e reinicia `sysntpd`; caso contrário (`cur_year >= 2025`), carrega `/usr/lib/ark/modules/system.sh` e executa `time_save_clock` **incondicionalmente** (mesmo com `auto_fix=0`!), e em `--fix` força `system.ntp.enable_server='1'` e habilita `ark-clock-preserver`.
- **Auditoria de engenharia (`L4-P0-70`, `L4-P0-77`, `L4-P1-73`):**
  1. **ESCRITA EM FLASH NO MODO `--auto` / `doctor-run` SOMENTE-LEITURA (`L2354-L2358`, `L4-P0-70`):**
     ```sh
     	else
     		# Grava periodicamente a data valida no Fake RTC preserver
     		if [ -f /usr/lib/ark/modules/system.sh ]; then
     			. /usr/lib/ark/modules/system.sh
     			time_save_clock >/dev/null 2>&1 || true
     		fi
     ```
     `time_save_clock` (`system.sh:L1982-L1994`) faz `printf '%s\n' "$cur_epoch" > /etc/ark-clock.epoch` diretamente no `/overlay` (Flash SPI)! Isso executa:
     - Em **toda** execução de `ark-doctor --auto` (cron horário + cada hotplug `iface`/`net`/`firewall`), `doctor-run` e `doctor-status` sem cache — violando diretamente `ARK-DIAG-001` (`cannot_modify: rede, serviços ou UCI em modo run/auto`) e `docs/DOCTOR_SAFETY_MODEL.md:L9-L10`!
     - Desgasta a Flash NOR 16 MB com gravações repetidas em `/etc/ark-clock.epoch` (e sem atomicidade `mv`).
     - **Carrega 2.265 linhas extras de `system.sh`** no interpretador `ash` em toda auditoria!
     - **Ignora `ARK_ROOT`**: testa `-f /usr/lib/ark/modules/system.sh` e escreve `/etc/ark-clock.epoch` no host real!
  2. **Violação de AL-ARK-021 em `ark-clock-preserver` (`L2367-L2370`, `L4-P0-77`):** Reabilita `ark-clock-preserver` sem checar `equipe_dashboard.clock_preserver.user_disabled=1` (e sem `add_check`). 260 linhas depois, no Bloco `#26`, `ark_post_upgrade_hygiene` (`common.sh:L578-L580`) desabilita o serviço de volta! (Nota: `S01ark-clock-preserver` confere com `START=01` em `root/etc/init.d/ark-clock-preserver:L7`.)
  3. **Mutações silenciosas sem `add_check` e sem reload efetivo:** `L2332-L2338` (TZ `<-03>3` não chama `/etc/init.d/system reload`, logo `/tmp/TZ` só atualiza no reboot!) e `L2360-L2366` (liga `system.ntp.enable_server=1` mesmo que o admin tenha desligado servidor NTP na LAN) incrementam `fixes_applied` sem emitir `FIXED`, e não checam `ARK_ROOT`.
  4. **Variável morta:** `clock_has_fake_rtc` (`L2328-L2329`) nunca é lida.
- **Sugestão (Nota D -> A):** (`L4-P0-70`, `L4-P0-77`)
  - *Antes (`doctor.sh:L2354-L2370`):*
    ```sh
    		if [ -f /usr/lib/ark/modules/system.sh ]; then
    			. /usr/lib/ark/modules/system.sh
    			time_save_clock >/dev/null 2>&1 || true
    		fi
    ...
    		if [ -x /etc/init.d/ark-clock-preserver ] && [ ! -f /etc/rc.d/S01ark-clock-preserver ] && [ "$auto_fix" = 1 ]; then
    			/etc/init.d/ark-clock-preserver enable >/dev/null 2>&1 || true
    ```
  - *Depois:*
    - Remover completamente a chamada a `time_save_clock` (e o `. /usr/lib/ark/modules/system.sh`) de `ark_doctor_audit()` — a persistência do relógio pertence exclusivamente ao init script `ark-clock-preserver` (`stop()` no shutdown/reboot e/ou cron dedicado diário se o usuário ativou o recurso), nunca a um auditor de diagnóstico observacional!
    - Em `L2367`, verificar `[ -z "${ARK_ROOT:-}" ]` e `[ "$($uci_cmd get equipe_dashboard.clock_preserver.user_disabled 2>/dev/null || echo 0)" != "1" ]`, além de emitir `add_check` coerente.
  - *Impacto:* Restaura o contrato somente-leitura de `--auto`/`doctor-run`, elimina desgaste de Flash SPI em hotplugs e economiza ~2.265 linhas de parse em toda execução.

##### Sub-bloco `# 14.` Checagem da Tabela NAT (Conntrack) (`doctor.sh:L2378-L2390`) — Nota: **A**
- **O que faz:** Lê `/proc/sys/net/netfilter/nf_conntrack_count` e `nf_conntrack_max`, calcula percentual de ocupação e emite `WARN` se `>= 85%`, caso contrário `OK`.
- **Auditoria de engenharia:** Leitura limpa, sanitização de inteiros correta (`L2381-L2382`), proteção contra divisão por zero (`ct_max -gt 0`), zero mutações. Detalhe menor: não aplica `${ARK_ROOT}` nos caminhos `/proc/sys/...`.

##### Sub-bloco `# 15.` Governança de Interrupções de CPU (`packet_steering` + PPPoE `disable_ipv6` + `irqbalance`) (`doctor.sh:L2392-L2482`) — Nota: **C**
- **O que faz:** (1) Em multi-core sem `ARK_ROOT`, sincroniza `network.globals.packet_steering` e `/etc/rc.d/S25packet_steering` via `ark_sync_packet_steering` em `--fix`; (2) Dentro do mesmo `if [ "$cpu_cores_chk" -gt 1 ]`, desativa IPv6 link-local na porta física/VLAN pai de WANs PPPoE via `sysctl` e grava `network.${ppp_w}_modem.ipv6=0`; (3) Se `irqbalance` estiver ativo em CPU 1-core ou SoC com filas de hardware nativas (`ark_has_native_hw_queues`), desativa e mata (`killall -9`) em `--fix`.
- **Auditoria de engenharia e confronto com upstream (`L4-P1-72`):**
  1. **Bug de separador `.` no `sysctl` para VLANs PPPoE (`L2433`):** `sysctl -q -w "net.ipv6.conf.${raw_wan_dev}.disable_ipv6=1"`. Quando a WAN PPPoE opera em VLAN 802.1Q (ex.: `eth1.10`, `wan.100`, extremamente comum em FTTH Vivo/Oi/Claro!), o comando `sysctl` interpreta `.` como separador de diretório (`/proc/sys/net/ipv6/conf/eth1/10/disable_ipv6`), falhando silenciosamente com `ENOENT`! No Linux `sysctl(8)`, pontos em nomes de interface devem ser substituídos por `/` (`eth1/10`) ou gravados diretamente em `/proc/sys/net/ipv6/conf/${raw_wan_dev}/disable_ipv6`.
  2. **Roteadores single-core excluídos do bloqueio IPv6 em PPPoE raw (`L2402, L2428-L2446`):** O loop PPPoE `disable_ipv6` está incorretamente aninhado dentro de `if [ "$cpu_cores_chk" -gt 1 ]`, deixando todos os roteadores single-core descobertos.
  3. **Incompatibilidade com `packet_steering=2` do OpenWrt 24.10/25.12 (`L2412`):** Em `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc` (`L26-L28`) (e `25.12`), `network.globals.packet_steering` aceita `'2'` (`all_cpus = true`), que também habilita packet steering. `L2412` checa `[ "$cur_ps" != "1" ]`, sobrescrevendo `2` de volta para `1` via `ark_sync_packet_steering`! (Obs.: o nome `S25packet_steering` em `L2407-L2408` está **correto**, pois `START=25` em `package/network/config/netifd/files/etc/init.d/packet_steering` nas branches `24.10` e `25.12`.)
  4. **Mutações silenciosas sem `add_check`:** `L2413-L2425` incrementa `fixes_applied` sem `add_check`; `L2440-L2446` modifica e comita `network` sem incrementar `fixes_applied` nem emitir `add_check`.
  5. **Guarda `ARK_ROOT` ausente em `irqbalance` (`L2450-L2460`):** Verifica e executa `/etc/init.d/irqbalance stop/disable` + `killall -9 irqbalance` sem `[ -z "${ARK_ROOT:-}" ]`.
- **Sugestão (Nota C -> A):** (`L4-P1-72`)
  - *Antes (`doctor.sh:L2432-L2438`):*
    ```sh
    			if [ -n "$raw_wan_dev" ] && [ "$auto_fix" = 1 ]; then
    				[ -z "$root_prefix" ] && sysctl -q -w "net.ipv6.conf.${raw_wan_dev}.disable_ipv6=1" 2>/dev/null || true
    ```
  - *Depois:*
    ```sh
    			if [ -n "$raw_wan_dev" ] && [ "$auto_fix" = 1 ] && [ -z "$root_prefix" ]; then
    				[ -w "/proc/sys/net/ipv6/conf/${raw_wan_dev}/disable_ipv6" ] && \
    					printf '1\n' > "/proc/sys/net/ipv6/conf/${raw_wan_dev}/disable_ipv6" 2>/dev/null || true
    ```
  - Mover o bloco PPPoE `disable_ipv6` para fora do `if [ "$cpu_cores_chk" -gt 1 ]`; aceitar `1|2` em `cur_ps`; emitir `add_check` para `packet_steering`; guardar `irqbalance` com `[ -z "${ARK_ROOT:-}" ]`.

##### Sub-bloco `# 16.` Blindagem de Modo Ponto de Acesso (AP / Secundário) (`doctor.sh:L2484-L2531`) — Nota: **B**
- **O que faz:** Em modo AP, detecta e em `--fix` para e desabilita `miniupnpd`, `mwan3`, `sqm` e `nlbwmon`.
- **Auditoria de engenharia:** Complementa o Bloco `#8` (que atua no UCI) desligando os init scripts. Defeitos: (1) Sem guarda `[ -z "${ARK_ROOT:-}" ]` em `L2488-L2522`, tocando serviços reais em sandbox; (2) Sem preservação de estado (`saved_*`) para eventual retorno ao modo Gateway; (3) Duplica parcialmente `#8b`/`#8c` (que já chamam `sqm stop` e `mwan3 stop`).
- **Sugestão:** Guardar com `[ -z "${ARK_ROOT:-}" ]` e unificar os stops de `sqm`/`mwan3` com `#8b`/`#8c` para evitar chamadas duplicadas.

##### Sub-bloco `# 17.` Auditoria de Travessia CGNAT / STUN no UPnP (`doctor.sh:L2533-L2584`) — Nota: **B**
- **O que faz:** (1) Em `L2534`, roda `ark_sync_clat_p2p_routes` silenciosamente se `auto_fix=1`; (2) Em Gateway com `upnpd.config.enabled=1`, exige `use_stun=1`, `stun_host` preenchido e `external_iface` não vazio / não `ark_clat6`, corrigindo em `--fix` (`stun.cloudflare.com:3478`, `external_iface='wan'`); (3) No `fw4`, se existirem leases UPnP ativos em `miniupnpd.leases` sem regras `dnat` em `nft list chain inet fw4 upnp_prerouting`, reinicia `miniupnpd`.
- **Auditoria de engenharia e confronto com upstream:**
  - *Pontos positivos:* A checagem da chain `inet fw4 upnp_prerouting` (`L2571`) e das opções UCI `use_stun`, `stun_host`, `stun_port`, `external_iface`, `upnp_lease_file` foi **100% confirmada** contra `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init` (`L61-L88, L140-L176`) (`upnp_table_name=fw4`, `upnp_nat_chain=upnp_prerouting`). A detecção de perda de regras `dnat` após `fw4 reload` resolve um bug real documentado no OpenWrt `miniupnpd-nftables`.
  - *Defeitos reais:*
    1. `L2535` e `L2544` usam `[ ... -o ... ]` (POSIX obsoleto, SC2166).
    2. `L2534` executa `ark_sync_clat_p2p_routes` em silêncio sem incrementar `fixes_applied` nem emitir `add_check`.
    3. `L2548-L2550` impõe `use_stun=1` e `stun_port=3478` mesmo se o usuário tiver desabilitado STUN deliberadamente (ex.: IP público estático, privacidade sem sondagem externa) ou escolhido outra porta STUN.
    4. `L2562` usa `uci -q` sem `${ARK_ROOT:+-c ...}`.
- **Sugestão:** Substituir `-o` por `] || [`; em `L2550`, só setar `stun_port=3478` se `stun_port` estiver vazio (em vez de sobrescrever portas diferentes de 3478); preservar decisão explícita de `use_stun=0` quando a WAN já possui IPv4 público (`WAN_SCOPE=public`).

##### Sub-bloco `# 17b.` Auditoria de Topologia NAT & Full Cone (`doctor.sh:L2586-L2624`) — Nota: **A**
- **O que faz:** Puramente observacional (zero mutações). Consulta `ark_nat_detect_capabilities` (`common.sh:L1256-L1389`) e classifica CGNAT (`100.64.0.0/10`), Double NAT (WAN privada), conflito Full Cone + Flow Offloading, conflito DMZ + UPnP, Full Cone ativo, UPnP/DMZ ou EIM persistent.
- **Auditoria de engenharia:** Bem estruturado, `local` limpo, uso seguro de here-doc sem subshell para `while IFS='=' read -r`. Nota arquitetural importante: a própria existência do alerta `OFFLOAD_CONFLICT` (`L2611-L2612`) expõe a contradição com o Bloco `#5` (`L615`, `L4-P0-74`), que no `--fix` reativa `flow_offloading=1` quando Full Cone está ativo!

##### Sub-bloco `# 26.` Higiene Pós-Upgrade e Integridade de Pacotes (`doctor.sh:L2626-L2638`) — Nota: **B**
- **O que faz:** (Nota: há um salto na numeração de `# 17b.` diretamente para `# 26.`, sem blocos `# 18..# 25`.) Chama `ark_check_post_upgrade_drift _drift_info` (`common.sh:L632-L691`), que audita drift de `user_disabled`, `mwan3.lua` órfão em ucode puro, Circuit Breaker no `/etc/init.d/adguardhome`, registro do tema ARK em `/etc/config/luci` e resíduos `.apk-new`/`-opkg`; em `--fix`, aplica `ark_post_upgrade_hygiene "fix"`.
- **Auditoria de engenharia (`L4-P0-77`, `L4-P1-76`):**
  - *Pontos positivos:* Em `common.sh:L705`, `ark_post_upgrade_hygiene` respeita `ark_mutation.lock` (AL-ARK-021: só aplica realinhamento de `user_disabled` se não houver lock alheio ou se `ARK_MUTATION_LOCK_HELD=1`).
  - *Defeitos reais:*
    1. **Conflito interno na mesma execução `--fix` (`L4-P0-77`):** Como o Bloco `#12c` (`L1963-L2025`, `usteer`) e o Bloco `#13` (`L2367-L2370`, `clock_preserver`) reativam esses serviços sem checar nem limpar `equipe_dashboard.<key>.user_disabled`, o Bloco `#26` logo em seguida detecta drift e desliga ambos os serviços que o próprio `doctor --fix` acabou de religar!
    2. `ark_post_upgrade_hygiene "fix" >/dev/null 2>&1 || true` (`L2632`) suprime erros e sempre emite `"FIXED"`.

##### Sub-bloco não numerado (dentro do `# 26`): Latência DNS Gaming vs Dual-DoH / Transporte Criptografado Dual-DoH (`doctor.sh:L2640-L2747`) — Nota: **D**
- **O que faz:** Em Gateway com `https-dns-proxy` instalado: (1) Se SQM estiver ativo e não houver AdBlock Cloud nem AdGuard Home, detecta Dual-DoH ativo (`dns_doh_enabled=1`, daemon rodando ou porta `5053` no `dnsmasq`) e em `--fix` **desativa o DoH, para/desabilita `https-dns-proxy`, limpa `dhcp.@dnsmasq[0].server` e grava `1.1.1.1` + `2001:4860:4860::8888` (ou `8.8.8.8`) com `noresolv=1` e `allservers=1`**; (2) Se SQM estiver inativo e `dns_doh_enabled=1` sem AdGuard, restaura apontamento `127.0.0.1#5053/#5054` ou reinicia `https-dns-proxy` se morto ou se `_ark_dns_probe_local_port 5053/5054` falhar.
- **Auditoria de engenharia (`L4-P0-78`, `L4-P1-78`):**
  1. **Rebaixamento silencioso de privacidade/segurança (DoH -> UDP 53 plaintext) sem consentimento nem `saved_*` (`L2670-L2694`, `L4-P0-78`):** Um usuário que ativou explicitamente DNS criptografado (`dns_doh_enabled=1`, proteção contra espionagem/sequestro DNS do ISP) e também ativou SQM (anti-bufferbloat) tem o DoH **permanentemente desativado** (`dns_doh_enabled='0'`, `https-dns-proxy stop/disable`) e substituído por DNS em texto claro (`1.1.1.1` + Google) ao executar `doctor --fix`, sem aviso prévio nem snapshot `saved_dns_doh_enabled`!
  2. **Destruição de encaminhadores DNS por domínio (`/*`) (`L2682`, `L2711`, `L4-P0-78`):** Tanto `L2682` quanto `L2711` executam `uci delete dhcp.@dnsmasq[0].server` sem preservar entradas `/*` (ex.: `/corp.internal/10.0.0.53`, split-horizon VPN, domínios locais) — diferentemente do Bloco `#26c.3` (`L2872, L2939-L2941`), que teve o cuidado de preservá-las!
  3. **Acoplamento com `_ark_dns_probe_local_port` (`L2734`, `L4-P1-78`):** Em OpenWrt 19.07/21.02 sem suporte a `nslookup -port=`, `L2734` falha falsamente e reinicia `https-dns-proxy` em todo `--fix`.
- **Sugestão (Nota D -> A):** (`L4-P0-78`)
  - *Antes (`doctor.sh:L2670-L2695`):*
    ```sh
    				if [ "$_doh_match" = "1" ]; then
    					if [ "$auto_fix" = 1 ]; then
    						uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} set equipe_perf.settings.dns_doh_enabled='0'
    						...
    						uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} delete dhcp.@dnsmasq[0].server 2>/dev/null || true
    ```
  - *Depois:*
    - Manter o ramo SQM + DoH como **apenas informativo (`WARN`)** — nunca rebaixar DNS criptografado para plaintext em `--fix` sem ação explícita do usuário no card de DNS!
    - No ramo de reparo de DoH (`L2711`), preservar entradas `/domínio/ip` antes de reescrever `dhcp.@dnsmasq[0].server`.
  - *Impacto:* Preserva confidencialidade/integridade DNS do usuário e evita quebra de split-horizon VPN.

##### Sub-bloco `# 26b.` Saúde Real do AdGuard Home Local & Cache Duplicado no dnsmasq (`doctor.sh:L2749-L2785`) — Nota: **A**
- **O que faz:** Quando AdGuard Home está habilitado e `dnsmasq` aponta para `127.0.0.1#5335`, testa resolução real via `_ark_dns_probe_local_port 5335` (reiniciando `adguardhome` em `--fix` se falhar) e verifica se `dhcp.@dnsmasq[0].cachesize != 0` — neste caso, **salva `saved_dns_cachesize`** (preservação de estado exemplar!) antes de setar `cachesize='0'` e recarregar `dnsmasq`.
- **Auditoria de engenharia:** Único bloco de `doctor.sh` que implementa preservação de estado `saved_*` corretamente (`L2766-L2774`, alinhado com `adblock.sh:L1098-L1099` e `L1342-L1361`) e respeita `ARK_ROOT` em todas as chamadas `uci` e init scripts! Ressalvas menores: (1) herda a fragilidade de `_ark_dns_probe_local_port` em BusyBox legado (`L4-P1-78`); (2) se tudo estiver saudável (porta 5335 respondendo e `cachesize=0`), não emite nenhum `add_check` `OK` (silencioso).
- **Confronto com upstream:** `dnsmasq.init` (`openwrt-24.10:L1028`, `append_parm "$cfg" cachesize "--cache-size"`); `dnsmasq --cache-size=0` desabilita cache local delegando-o ao upstream AdGuard Home.

##### Sub-bloco `# 26c.` / `# 26c.1` Ordem DNS LAN IPv4 (DHCP Option 6) (`doctor.sh:L2787-L2832`) — Nota: **C**
- **O que faz:** Em modo Gateway (`# 26c.`, `L2788-L2800`), lê `network.lan.ipaddr`, `dns_dhcp_fallback`, estado de bloqueadores e `dhcp.lan.dhcp_option` (`6,...`); exige que o roteador (`_d_lan_ip`) venha em 1º lugar e que DNS externos só entrem quando `dns_dhcp_fallback=1` e `_d_blocker=0`; corrige via `apply_lan_dhcp_dns`.
- **Auditoria de engenharia (`L4-P1-73`, `L4-P1-77`):**
  1. **Quebra de isolamento `ARK_ROOT` (`L2815-L2820`, `L4-P1-73`):** `apply_lan_dhcp_dns` (`common.sh:L2819-L2831`) executa `uci -q` direto sem `${ARK_ROOT:+-c ...}`, gravando no `/etc/config/dhcp` do host sob `ARK_ROOT`.
  2. **Sobrescrita de fallback customizado (`L2817`, `L4-P1-77`):** Quando `_d_fb=1` e `_d_first_v4 != _d_lan_ip` (ex.: `6,9.9.9.9,192.168.73.1`), `L2817` hardcodes `1.1.1.1`, descartando o fallback `9.9.9.9` escolhido pelo usuário.
- **Sugestão:** Atualizar `apply_lan_dhcp_dns` para usar `ARK_ROOT` e preservar o primeiro DNS externo customizado do usuário quando `_d_fb=1`.

##### Sub-bloco `# 26c.2` Ordem DNS LAN IPv6 (RDNSS/DHCPv6) (`doctor.sh:L2834-L2866`) — Nota: **A**
- **O que faz:** Em modos não-`ipv4_only`/não-`ipv6_only`, detecta o endereço ULA da `br-lan` (ou deriva de `network.globals.ula_prefix`) e valida que `dhcp.lan.dns` anuncia esse ULA em 1º lugar (sem externos quando `_d_fb=0` ou `_d_blocker=1`); em `--fix`, chama `ark_sync_lan_ipv6_dns no_restart` e marca `_d_reload_od=1`.
- **Auditoria de engenharia:** Respeita `ARK_ROOT` (`L2837`), consolida restart do `odhcpd` ao final do bloco `#26c` (`L2961`). Observação menor: `L2842` (`case "$_d_ula_pfx" in fd*::/*|FD*::/*) _d_ula="${_d_ula_pfx%%/*}1" ;;`) pressupõe que `ula_prefix` termina em `::/<len>` (ex.: `fd73:0192:0168::/48` -> `fd73:0192:0168::1`), correto para prefixos `/48` padrão OpenWrt.

##### Sub-bloco `# 26c.3` Isolamento `noresolv=1` e Eficiência All-Servers (`doctor.sh:L2868-L2962`) — Nota: **C**
- **O que faz:** Com servidores DNS externos configurados em `dhcp.@dnsmasq[0].server`: exige `noresolv=1` e, se `allservers=1` com `>2` servidores ou provedor duplicado, reduz para 2 provedores distintos (preferindo par cruzado IPv4+IPv6), preservando entradas `/*` (`_d_dom_srvs`); ao final (`L2957-L2961`), faz um único `commit dhcp` e reinicia `dnsmasq`/`odhcpd` se necessário.
- **Auditoria de engenharia e confronto com upstream (`L4-P1-77`):**
  1. **Destruição de servidores locais (`127.*`/`::1`) e portas customizadas (`#port`) (`L2870-L2941`):**
     - `L2873` faz `127.*|::1*|0.0.0.0*) continue ;;` **sem guardar essas entradas** em uma lista separada. Quando `L2936` executa `$uci_cmd delete dhcp.@dnsmasq[0].server`, qualquer stub local (`127.0.0.1#5053`, `127.0.0.1#5335`, Unbound `127.0.0.1#5353`) que coexistisse com servidores externos é **apagado**!
     - `L2875` remove `#port` (`sed -E 's/#[0-9]+$//'`) e salva `_d_clean_s` em `_d_ext_srvs`; assim, se o usuário configurou um resolver externo em porta alternativa (ex.: `1.1.1.1#5353`), `L2937-L2938` grava sem a porta!
  2. **Pontos positivos:** Consolida um único `commit dhcp` + `dnsmasq restart` + `odhcpd restart` (`L2957-L2961`), preserva entradas `/domínio/ip` (`_d_dom_srvs`) e valida IPs via `valid_ip` (`L2876`). Conforme `dnsmasq.init` (`openwrt-24.10:L991, L1015`), `noresolv` (`--no-resolv`) e `allservers` (`--all-servers`) são opções oficiais canônicas.
- **Sugestão (Nota C -> A):** (`L4-P1-77`)
  - *Antes (`doctor.sh:L2870-L2877, L2936-L2941`):*
    ```sh
    		for _d_s in $_d_srvs; do
    			case "$_d_s" in
    				/*) _d_dom_srvs="${_d_dom_srvs:+$_d_dom_srvs }$_d_s"; continue ;;
    				127.*|::1*|0.0.0.0*) continue ;;
    			esac
    			_d_clean_s="$(printf '%s' "$_d_s" | sed -E 's/#[0-9]+$//')"
    			if valid_ip "$_d_clean_s"; then _d_ext_srvs="${_d_ext_srvs:+$_d_ext_srvs }$_d_clean_s"
    ...
    					$uci_cmd delete dhcp.@dnsmasq[0].server 2>/dev/null || true
    					$uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_p1"
    					[ -n "$_d_p2" ] && $uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_p2"
    					for _d_s in $_d_dom_srvs; do $uci_cmd add_list "dhcp.@dnsmasq[0].server=$_d_s"; done
    ```
  - *Depois:*
    ```sh
    		local _d_local_srvs=""
    		for _d_s in $_d_srvs; do
    			case "$_d_s" in
    				/*) _d_dom_srvs="${_d_dom_srvs:+$_d_dom_srvs }$_d_s"; continue ;;
    				127.*|::1*|0.0.0.0*) _d_local_srvs="${_d_local_srvs:+$_d_local_srvs }$_d_s"; continue ;;
    			esac
    			_d_clean_s="$(printf '%s' "$_d_s" | sed -E 's/#[0-9]+$//')"
    			if valid_ip "$_d_clean_s"; then _d_ext_srvs="${_d_ext_srvs:+$_d_ext_srvs }$_d_s"
    ...
    					_doc_uci delete dhcp.@dnsmasq[0].server 2>/dev/null || true
    					for _d_s in $_d_local_srvs $_d_p1 $_d_p2 $_d_dom_srvs; do
    						[ -n "$_d_s" ] && _doc_uci add_list "dhcp.@dnsmasq[0].server=$_d_s"
    					done
    ```

##### Sub-bloco `# 27.` Auditoria do Transporte TCP do Host & Anti-Bufferbloat (`doctor.sh:L2964-L2972`) — Nota: **S**
- **O que faz:** Puramente observacional (zero mutações). Lê `net.ipv4.tcp_congestion_control`, `net.ipv4.tcp_notsent_lowat` e `net.ipv4.tcp_fastopen` e emite `OK` informativo.
- **Auditoria de engenharia:** Limpo, seguro, sem efeitos colaterais, compatível com kernels Linux 6.6/6.12 (`Documentation/networking/ip-sysctl.rst`). Nota S (exemplar para check informativo).

##### Sub-bloco não numerado (Epílogo): Serialização JSON, Persistência de Estado e Rotação de Log (`doctor.sh:L2974-L3031`) — Nota: **C**
- **O que faz:** Calcula `_overall_status` (`FAIL` > `WARN` > `OK`), monta `_state_json`, persiste atomicamente em `${ARK_ROOT}/tmp/ark-doctor-last.json` (via `.$$.tmp` + `mv`), anexa resumo em `${ARK_ROOT}/var/log/ark-doctor.log` (rotacionando acima de 256 KB para `.old`), e imprime saída em formato `json` ou `text`.
- **Auditoria de engenharia (`L4-P0-79`, `L4-P2-71`):**
  1. **`printf '%b' "$log_details"` (`L3002`, `L4-P0-79`):** Como analisado na ficha de `add_check()`, interpreta escapes `\c`, `\n`, `\033` presentes em SSIDs/hostnames interpolados em `c_msg`.
  2. **Arquivo temporário previsível `${_state_file}.$$.tmp` (`L2991`, `L4-P2-71`):** Em OpenWrt 24.10/25.12 (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf` (`L9`)), `fs.protected_symlinks=1` mitiga symlink hijacking em `/tmp` sticky (`1777`), porém em ambientes sem `fs.protected_symlinks=1` ou kernels antigos, um redirecionamento `>` para caminho previsível em `/tmp` é vulnerável. Usar `mktemp` (ou subdiretório `0700` pertencente a `root`) elimina o risco.
  3. **Validação de `_epoch_now` (`L2980, L2983`):** Se `date +%s` retornasse saída não-numérica, o JSON ficaria inválido (`"timestamp":...`). Adicionar `case "$_epoch_now" in ''|*[!0-9]*) _epoch_now=0 ;; esac`.
  4. **Pontos positivos:** `mv` atômico para `ark-doctor-last.json` evita leitura de JSON truncado pelo dashboard LuCI (`lifecycle.js:L292`), e `L3004`/`L3019` usam redação honesta (*"nao equivale a homologacao operacional"*).

---

### `doctor_get_status()` (`root/usr/lib/ark/modules/doctor.sh:L3033-L3042`) — Nota: **D**
- **O que faz e papel arquitetural:** Retorna o último JSON de auditoria salvo (`/tmp/ark-doctor-last.json`, com fallback em `ARK_LOCK_DIR`); se o arquivo estiver ausente ou vazio, dispara `ark_doctor_audit 0 json` sob demanda.
- **Contrato / forma correta de chamar:** `doctor_get_status` (sem argumentos). Lê `ARK_ROOT`, `ARK_LOCK_DIR`. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:**
  - `src/modules/lifecycle.js:L414` -> `fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-status'])`.
  - `equipe-dashboard-control:L207-L212` tem fast-path: se `${ARK_ROOT}/tmp/ark-doctor-last.json` existir e não for vazio, faz `cat` e sai em 0ms; só chega em `handle_doctor doctor-status` -> `doctor_get_status()` quando o cache ainda não existe (ex.: primeiro acesso pós-boot).
  - `doctor.sh:L3068-L3070` (`handle_doctor` braço `doctor-status|status`).
- **Auditoria de engenharia (`L4-P0-72`, `L4-P0-70`):**
  - *Concorrência (`L4-P0-72`):* Em `handle_doctor()`, `doctor-status|status` retorna na `L3070` **ANTES** de adquirir o lock atômico baseado em `mkdir(2)` (`https://man7.org/linux/man-pages/man2/mkdir.2.html`, `ark-doctor.lockdir` em `L3109`)! Assim, quando o cache não existe (cold boot com múltiplos clientes LuCI ou hotplug `--auto` simultâneo), `doctor_get_status()` executa `ark_doctor_audit 0 json` **sem nenhum lock**, correndo em paralelo na escrita de `/etc/ark-clock.epoch` (`L2357`), na rotação `mv` de `/var/log/ark-doctor.log` (`L3011`) e duplicando carga de CPU/RAM.
  - *Fallback `ARK_ROOT` (`L3036`):* `[ -s "$_state_file" ] || _state_file="/tmp/ark-doctor-last.json"` lê o arquivo real do host `/tmp/ark-doctor-last.json` mesmo quando `ARK_ROOT` está definido e o arquivo do sandbox ainda não foi gerado!
- **Sugestão (Nota D -> A):** (`L4-P0-72`)
  - *Antes (`doctor.sh:L3033-L3042`):*
    ```sh
    doctor_get_status() {
    	local _state_file="${ARK_ROOT}/tmp/ark-doctor-last.json"
    	[ -s "$_state_file" ] || _state_file="${ARK_LOCK_DIR:-/tmp}/ark-doctor-last.json"
    	[ -s "$_state_file" ] || _state_file="/tmp/ark-doctor-last.json"
    	if [ -s "$_state_file" ]; then
    		cat "$_state_file"
    	else
    		ark_doctor_audit 0 json
    	fi
    }
    ```
  - *Depois:*
    ```sh
    doctor_get_status() {
    	local _state_file="${ARK_ROOT}/tmp/ark-doctor-last.json"
    	[ -s "$_state_file" ] || _state_file="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}/ark-doctor-last.json"
    	if [ -s "$_state_file" ]; then
    		cat "$_state_file"
    	else
    		handle_doctor doctor-run
    	fi
    }
    ```
  - *Impacto:* Serializa o cold-start via `ark-doctor.lockdir` (retornando `busy:true` em vez de empilhar auditorias paralelas) e preserva isolamento `ARK_ROOT`.

---

### `doctor_get_log()` (`root/usr/lib/ark/modules/doctor.sh:L3044-L3053`) — Nota: **A**
- **O que faz e papel arquitetural:** Retorna as últimas 150 linhas de `/var/log/ark-doctor.log` removendo sequências ANSI de cor, para exibição no modal de log do painel LuCI.
- **Contrato / forma correta de chamar:** `doctor_get_log` (sem argumentos). Lê `ARK_ROOT`, `ARK_LOCK_DIR`. Saída texto puro em stdout; exit code `0`.
- **Chamadores reais e ordem:**
  - `src/modules/doctor_perf.js:L1607` -> `fs.exec('/usr/sbin/equipe-dashboard-control', ['doctor-log'])` -> `handle_doctor` (`L3072-L3074`).
  - `root/usr/share/rpcd/acl.d/luci-app-equipe-dashboard.json:L10-L11` concede `"read"` em `/var/log/ark-doctor.log` e `/tmp/log/ark-doctor.log`.
- **Auditoria de engenharia:**
  - *POSIX/Segurança:* Puramente leitura, seguro. Dois detalhes menores:
    1. `L3047`: `[ -f "$_log_file" ] || _log_file="/var/log/ark-doctor.log"` vaza leitura para o host quando `ARK_ROOT` está definido e o log do sandbox não existe.
    2. `L3049`: `sed -e 's/\[[0-9;]*m//g'` remove `[0;32m`, mas deixa o byte ESC (`\033` / `0x1b`) órfão se alguma sequência ANSI foi gravada (em prática `log_details` não inclui cores, apenas o stdout texto inclui).
- **Sugestão (Nota A -> S):** Remover fallback para `/var/log/ark-doctor.log` quando `ARK_ROOT` estiver não vazio; filtrar também o caractere ESC se necessário (`tr -d '\033'`).

---

### `doctor_release_lock()` (`root/usr/lib/ark/modules/doctor.sh:L3055-L3060`) — Nota: **B**
- **O que faz e papel arquitetural:** Libera `ark-doctor.lockdir` verificando antes se o PID dono em `${_lock_path}/pid` corresponde a `$$` (propriedade exclusiva do processo atual).
- **Contrato / forma correta de chamar:** `doctor_release_lock` (sem argumentos). Depende da variável `_lock_path` no escopo dinâmico do chamador (`handle_doctor`). Exit code `0`.
- **Chamadores reais e ordem:** Exclusivamente `handle_doctor()` (`doctor.sh:L3122, L3123, L3132, L3152`).
- **Auditoria de engenharia:**
  - *Pontos positivos:* A verificação `[ "$owner_pid" = "$$" ] || return 0` impede que um processo remova o lock adquirido por outro após recuperação ou timeout — bom design alinhado a `docs/DOCTOR_SAFETY_MODEL.md:L33`.
  - *Defeitos/riscos:*
    1. **Dependência implícita de variável `local` do chamador (`_lock_path`):** Em `handle_doctor()` (`L3106`), `_lock_path` é `local`. Se um trap `EXIT` disparar *após* `handle_doctor()` sair de escopo (por exemplo, em um shell que deu `return` sem restaurar o trap), `_lock_path` estará vazio (`""`), e `cat "/pid"` falhará sem liberar o lock. Além disso, `L3056` usa `local owner_pid="$(...)"` (SC2155).
    2. **Janela mínima entre `rm -f pid` e `rmdir`:** Se o processo morrer entre `L3058` (`rm -f "${_lock_path}/pid"`) e `L3059` (`rmdir "$_lock_path"`), fica um diretório vazio sem `pid` que `ark_try_lock_dir()` (`common.sh:L3484`) trata permanentemente como ocupado (conhecido e documentado em `docs/DOCTOR_SAFETY_MODEL.md:L33`).
- **Sugestão (Nota B -> A):** Armazenar o caminho do lock em variável de módulo `_ARK_DOCTOR_LOCK_PATH` (ou passá-lo explicitamente como `$1` para `doctor_release_lock "$_lock_path"`, expandindo o valor no registro do `trap`) e separar `local owner_pid` da atribuição:
  ```sh
  # Antes (doctor.sh:L3055-L3060)
  doctor_release_lock() {
  	local owner_pid="$(cat "${_lock_path}/pid" 2>/dev/null)"
  	[ "$owner_pid" = "$$" ] || return 0
  	rm -f "${_lock_path}/pid" 2>/dev/null || true
  	rmdir "$_lock_path" 2>/dev/null || true
  }
  # Depois
  doctor_release_lock() {
  	local lp="${1:-${_ARK_DOCTOR_LOCK_PATH:-}}" owner_pid=""
  	[ -n "$lp" ] || return 0
  	[ -r "${lp}/pid" ] && read -r owner_pid < "${lp}/pid" 2>/dev/null || true
  	[ "$owner_pid" = "$$" ] || return 0
  	rm -f "${lp}/pid" 2>/dev/null || true
  	rmdir "$lp" 2>/dev/null || true
  }
  ```

---

### `handle_doctor()` (`root/usr/lib/ark/modules/doctor.sh:L3062-L3158`) + Entrypoint (`L3160-L3163`) — Nota: **D**
- **O que faz e papel arquitetural:** Despachante principal do módulo Doctor: interpreta subcomandos (`doctor-status`, `doctor-log`, `doctor-run`, `doctor-fix`, `status`, `log`, `run`, `fix-run`) e flags (`--fix`, `--json`, `--auto`), impõe política observacional em `--auto`/`doctor-run`, adquire `ark-doctor.lockdir` (com espera até 8s em modo manual ou retorno imediato em `--auto`), aplica debounce de 60s em `--auto`, executa `ark_doctor_audit()` e invalida caches após `--fix`.
- **Contrato / forma correta de chamar:**
  - Via `/usr/sbin/ark-doctor [args]` -> `equipe-dashboard-control ark-doctor [args]` -> `shift; handle_doctor "$@"`.
  - Via RPC LuCI (`src/modules/doctor_perf.js:L1607, L1675, L1702`; `lifecycle.js:L414`) -> `equipe-dashboard-control doctor-{status,log,run,fix}` -> `handle_doctor "$@"`.
  - Via CLI direta `/usr/lib/ark/modules/doctor.sh [args]` (`L3161-L3163`).
  - Lê `ARK_ROOT`, `ARK_LOCK_DIR`, `_ark_has_mut_lock`.
- **Chamadores reais e ordem:**
  - `root/usr/sbin/ark-doctor:L3, L5` -> `equipe-dashboard-control ark-doctor "$@"`.
  - `root/usr/sbin/equipe-dashboard-control:L281-L289` -> `handle_doctor "$@"`.
  - `root/usr/lib/ark/modules/ezsetup.sh:L2271, L2318` -> `/usr/sbin/ark-doctor --auto &`.
  - `root/etc/uci-defaults/99-ark-router-doctor:L9` (cron `0 * * * * /usr/sbin/ark-doctor --auto`).
  - `root/etc/hotplug.d/{firewall,iface,net}/99-ark-doctor` -> `/usr/sbin/ark-doctor --auto`.
  - Todos os chamadores passam argumentos compatíveis com o parser.
- **Auditoria de engenharia (`L4-P0-71`, `L4-P0-72`, `L4-P2-70`):**
  1. **DIVERGÊNCIA CRÍTICA DE CAMINHO DO LOCK COM `equipe-dashboard-control` (`L3104-L3106` vs `equipe-dashboard-control:L25-L37`, `L4-P0-71`):**
     - Em `equipe-dashboard-control:L25-L29`:
       ```sh
       _ark_doc_ldir="${ARK_LOCK_DIR:-}"
       if [ -z "$_ark_doc_ldir" ]; then
           [ -d "${ARK_ROOT}/var/lock" ] && _ark_doc_ldir="${ARK_ROOT}/var/lock" || _ark_doc_ldir="${ARK_ROOT}/tmp"
       fi
       for _ark_lk in "${_ark_doc_ldir}/ark-doctor.lockdir" "${ARK_ROOT}/tmp/ark_mutation.lock"; do
       ```
       No OpenWrt real, `/etc/init.d/boot:L23` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot`) **SEMPRE cria `/var/lock`**. Logo, `equipe-dashboard-control` testa **`/var/lock/ark-doctor.lockdir`**!
     - Em `doctor.sh:L3104-L3106`:
       ```sh
       local _lock_dir="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}"
       [ -d "$_lock_dir" ] || _lock_dir="/tmp"
       local _lock_path="${_lock_dir}/ark-doctor.lockdir"
       ```
       `doctor.sh` cria **`/tmp/ark-doctor.lockdir`**!
     - **Efeito real:** Em toda tempestade de hotplug no OpenWrt, o fast-path 0ms de `equipe-dashboard-control` **NUNCA encontra `ark-doctor.lockdir`** (só funciona para `ark_mutation.lock`). Além disso, `equipe-dashboard-control` não verifica `ark-doctor-auto.ts` (janela de 60s). Assim, cada evento da tempestade faz parse completo de ~11.000 linhas (`common.sh` + `logging.sh` + `validation.sh` + `doctor.sh` + `sqm.sh` + `network.sh`) antes de bater no lock em `L3109` ou no timestamp em `L3131`!
  2. **Mutação `--fix` sem `ark_mutation.lock` na invocação direta (`L3161-L3163`, `L4-P0-72`):** Quando executado diretamente como `/usr/lib/ark/modules/doctor.sh --fix` (que o próprio arquivo suporta em `L3161`), `equipe-dashboard-control` não é executado e `handle_doctor()` nunca adquire `ark_mutation.lock` — permitindo mutações concorrentes com o dashboard/CLI!
  3. **Vazamento de globais e chamada não guardada (`L4-P2-70`):** `_auto_fix`, `_format`, `_is_auto`, `_arg` (`L3063-L3065, L3086`) não são `local`; `L3133` chama `ark_restore_mutation_trap` sem `command -v` (ao contrário de `L3153`); `L3122-L3123` referenciam `_ark_has_mut_lock` não inicializado se standalone.
  4. **Pontos positivos:** A trava de segurança `L3094-L3102` (nem `--auto --fix` nem `doctor-run --fix` elevam para mutação) está alinhada com `common.sh:L3446-L3463` (`ark_is_readonly_action`); e o debounce `L3131` (`[ "$_last" -le "$_now" ] && [ $((_now - _last)) -lt 60 ]`) protege corretamente contra saltos retroativos/futuros de relógio antes do NTP!
- **Sugestão (Nota D -> A):** (`L4-P0-71`, `L4-P0-72`, `L4-P2-70`)
  - *Antes (`equipe-dashboard-control:L25-L29` vs `doctor.sh:L3063-L3065, L3104-L3106`):*
    ```sh
    # equipe-dashboard-control:
    [ -d "${ARK_ROOT}/var/lock" ] && _ark_doc_ldir="${ARK_ROOT}/var/lock" || _ark_doc_ldir="${ARK_ROOT}/tmp"
    for _ark_lk in "${_ark_doc_ldir}/ark-doctor.lockdir" "${ARK_ROOT}/tmp/ark_mutation.lock"; do ...
    # doctor.sh:
    _auto_fix=0; _format="text"; _is_auto=0
    local _lock_dir="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}"
    ```
  - *Depois:*
    ```sh
    # equipe-dashboard-control (fast-path 0ms alinhado com doctor.sh + debounce 60s):
    _ark_doc_ldir="${ARK_LOCK_DIR:-${ARK_ROOT}/tmp}"
    [ -d "$_ark_doc_ldir" ] || _ark_doc_ldir="/tmp"
    for _ark_lk in "${_ark_doc_ldir}/ark-doctor.lockdir" "${ARK_ROOT}/tmp/ark_mutation.lock"; do ... done
    if [ -r "${_ark_doc_ldir}/ark-doctor-auto.ts" ]; then
        read -r _ark_last < "${_ark_doc_ldir}/ark-doctor-auto.ts" 2>/dev/null || _ark_last=0
        _ark_now="$(date +%s 2>/dev/null || echo 0)"
        case "$_ark_last:$_ark_now" in *[!0-9:]*) ;; *) [ "$_ark_last" -le "$_ark_now" ] && [ $((_ark_now - _ark_last)) -lt 60 ] && exit 0 ;; esac
    fi
    # doctor.sh handle_doctor():
    local _auto_fix=0 _format="text" _is_auto=0 _arg
    if [ "$_auto_fix" = 1 ] && command -v ark_mutation_lock_is_held >/dev/null 2>&1 && ! ark_mutation_lock_is_held; then
        ark_acquire_mutation_lock "doctor-fix" || return 1
        _ark_has_mut_lock=1
    fi
    ```
  - *Impacto:* Reduz CPU/RAM em tempestades de hotplug em >95% (0ms em vez de parse de ~11k linhas × N processos) e fecha a corrida de invocação direta `--fix`.

---

## Arquivo 2: `root/etc/uci-defaults/99-ark-router-doctor` (25 linhas — 0 funções, 2 blocos lógicos)

### Script completo `99-ark-router-doctor` (`root/etc/uci-defaults/99-ark-router-doctor:L1-L25`) — Nota: **B**
- **O que faz e papel arquitetural:** Script de pós-instalação/primeiro boot (`uci-defaults`) com 2 blocos lógicos:
  - **Bloco lógico 1 (`L4-L11`):** Garante a linha horária `0 * * * * /usr/sbin/ark-doctor --auto >/dev/null 2>&1` em `/etc/crontabs/root` e reinicia `/etc/init.d/cron`.
  - **Bloco lógico 2 (`L13-L21`):** Inicializa `equipe_dashboard.doctor=doctor` e `equipe_dashboard.doctor.auto_heal='1'` (chave legada que controla o agendamento observacional) sem sobrescrever valor existente; encerra com `exit 0` (`L25`) para autorremoção pelo `uci_apply_defaults`.
- **Contrato / forma correta de chamar:** Executado uma única vez no boot por `/etc/init.d/boot` (`uci_apply_defaults`: `( . "./$(basename $file)" ) && rm -f "$file"`) ou pelo postinst do `opkg`/`apk`. Exige `exit 0` para ser removido; idempotente caso reexecutado.
- **Chamadores reais e ordem:** OpenWrt `/etc/init.d/boot` (`START=10`, ordem alfabética `99-ark-router-doctor`, depois de `99-ark-*` anteriores se houver) e `postinst` de pacote.
- **Auditoria de engenharia (`L4-P1-79`):**
  - *POSIX/BusyBox ash:* 100% POSIX limpo, sem bashisms, variáveis citadas (`"$cron_file"`).
  - *Defeito real no Bloco lógico 2 (`L14-L21`, `L4-P1-79`):* Se `/etc/config/equipe_dashboard` ainda não existir no instante em que `99-ark-router-doctor` rodar (ex.: imagem personalizada/ImageBuilder onde `equipe_dashboard` não é pré-populado ou ordem alfabética anterior a outro `uci-defaults`), `uci set equipe_dashboard.doctor=doctor` falha com `uci: Entry not found` (o `uci` do OpenWrt exige que o arquivo `/etc/config/<package>` exista antes de `uci set`), e como não há `touch /etc/config/equipe_dashboard` nem checagem de erro, o script termina com `exit 0` e é apagado pelo `uci_apply_defaults` sem persistir a seção! (Obs.: `handle_doctor:L3098` faz fallback `|| echo 1`, mitigando o agendamento, mas a seção UCI fica ausente para a UI.)
  - *Bloco lógico 1 (`L8-L11`):* `grep -q "/usr/sbin/ark-doctor --auto"` é idempotente; `/etc/init.d/cron restart` no `boot` (`START=10`) roda antes de `cron` (`START=50`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron` (`L4`)), mas como `procd` já é PID 1 e `cron` exige `/etc/crontabs/*` não vazio (`cron:L15`), chamar `restart` com `|| true` é inócuo no boot e necessário na instalação ao vivo via `opkg`/`apk`.
  - *Ponto positivo:* Comentário e prática `L23-L24` confirmam que `/sbin/reload_config` do OpenWrt **não** é adulterado.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot` (`L7-L16`) (`uci_apply_defaults`: executa em subshell e remove o script somente se exit code == 0); `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron` (`L4-L35`).
- **Sugestão (Nota B -> S):** (`L4-P1-79`)
  - *Antes (`99-ark-router-doctor:L14-L17`):*
    ```sh
    if ! uci -q get equipe_dashboard.doctor >/dev/null; then
    	uci set equipe_dashboard.doctor=doctor
    ```
  - *Depois:*
    ```sh
    [ -f /etc/config/equipe_dashboard ] || touch /etc/config/equipe_dashboard
    if ! uci -q get equipe_dashboard.doctor >/dev/null; then
    	uci set equipe_dashboard.doctor=doctor
    ```
  - *Impacto:* Garante persistência determinística em primeiro boot/ImageBuilder sem depender da ordem alfabética de outros `uci-defaults`.

---

## Arquivo 3: `root/etc/hotplug.d/firewall/99-ark-doctor` (7 linhas — 0 funções, 1 bloco lógico)

### Script completo `firewall/99-ark-doctor` (`root/etc/hotplug.d/firewall/99-ark-doctor:L1-L7`) — Nota: **D**
- **O que faz e papel arquitetural:** Pretende acionar `/usr/sbin/ark-doctor --auto` em background quando o firewall é recarregado, para reavaliar conflitos de Flow Offloading vs SQM.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call firewall` (`( [ -f $script ] && . $script )`). Não valida `$ACTION` nem `$ZONE`/`$DEVICE`.
- **Chamadores reais e ordem:**
  - **OpenWrt `fw4` (22.03, 23.05, 24.10, 25.12): NENHUM CHAMADOR!** Verificado diretamente no código upstream do `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4`, `root/usr/share/firewall4/main.uc`, `root/usr/share/ucode/fw4.uc`): **`fw4` nunca chama `/sbin/hotplug-call firewall`**.
  - **OpenWrt `fw3` legado (19.07–21.02):** Chamado por `fw3_hotplug_zones()` (`https://raw.githubusercontent.com/openwrt/firewall3/master/main.c` (`L189, L307, L327, L396`)) com `ACTION=add` e `ACTION=remove` para **cada** zona/interface durante `fw3 reload`.
- **Auditoria de engenharia (`L4-P1-70`, `L4-P0-71`):**
  1. **Código morto no `fw4` (`L4-P1-70`):** Em todas as versões modernas do OpenWrt (22.03–25.12), o script **nunca é executado** em `fw4 reload` — sua função declarada ("re-verificar conflitos de Flow Offloading vs SQM" ao recarregar o firewall) está completamente quebrada no `fw4`.
  2. **Tempestade de hotplug no `fw3` (`L4-P1-70` + `L4-P0-71`):** No `fw3`, sem filtro `[ "$ACTION" = "add" ]` nem filtro de zona/debounce local, um único `/etc/init.d/firewall reload` dispara `remove` + `add` para `lan`, `wan`, `wan6`, `guest`, `wg0`... gerando 6–12 forks simultâneos de `ark-doctor --auto`, que (devido ao bug de caminho de lock `L4-P0-71`) carregam 11k linhas de shell em paralelo!
  3. **Permissões no `Makefile`:** `Makefile:L130, L156` aplica `chmod +x` em `/etc/hotplug.d/iface/*` e `/etc/hotplug.d/net/*`, omitindo `/etc/hotplug.d/firewall/*` (não é bloqueante porque `hotplug-call` faz `. $script` e não exec, e o git mantém `0755`, mas mostra inconsistência).
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call` (executa `( [ -f $script ] && . $script )`, logo `exit 0` é seguro para outros scripts); `https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4` (sem hotplug firewall); `https://raw.githubusercontent.com/openwrt/firewall3/master/main.c` (`L189, L307, L327, L396`).
- **Sugestão (Nota D -> A):** (`L4-P1-70`)
  - *Antes (`root/etc/hotplug.d/firewall/99-ark-doctor:L1-L7`):*
    ```sh
    #!/bin/sh
    /usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &
    exit 0
    ```
  - *Depois (para compatibilidade `fw3` sem rajada; no `fw4`, migrar gatilho para `procd_add_reload_trigger "firewall"` ou `config include` leve):*
    ```sh
    #!/bin/sh
    [ "$ACTION" = "add" ] || exit 0
    [ -d /tmp/ark-doctor.lockdir ] || [ -d /tmp/ark_mutation.lock ] && exit 0
    /usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &
    exit 0
    ```
  - *Impacto:* Elimina rajadas em `fw3` e documenta/substitui o gatilho inoperante em `fw4`.

---

## Arquivo 4: `root/etc/hotplug.d/iface/99-ark-doctor` (10 linhas — 0 funções, 2 blocos lógicos)

### Script completo `iface/99-ark-doctor` (`root/etc/hotplug.d/iface/99-ark-doctor:L1-L10`) — Nota: **B**
- **O que faz e papel arquitetural:**
  - **Bloco lógico 1 (`L5-L6`):** Filtra apenas `ACTION=ifup` e descarta `INTERFACE=loopback`.
  - **Bloco lógico 2 (`L8-L10`):** Lança `/usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &` em background para não bloquear o `netifd`.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call iface` acionado pelo `netifd` com `ACTION`, `INTERFACE`, `DEVICE`.
- **Chamadores reais e ordem:** `netifd` -> `/sbin/hotplug-call iface`, na posição `99` (após `05-ark-pppoe-babyjumbo`, `11-sqm`, `15-mwan3`, `20-firewall`, `50-miniupnpd`).
- **Auditoria de engenharia (`L4-P0-71`):**
  - *Pontos positivos:* Filtra corretamente `ACTION=ifup` (ignorando `ifupdate`/`ifdown`/`iflink`), pula `loopback`, redireciona `</dev/null >/dev/null 2>&1` (evitando herdar descritores de pipe do `netifd`/`procd`!) e roda em `&`.
  - *Risco de tempestade de hotplug:* No boot ou em `network reload`, sobem em rajada `lan`, `wan`, `wan6`, `wan2`, `guest`, `wg0` (`ifup` quase simultâneos). Sem pré-checagem de lock/timestamp no próprio hotplug (e com o bug `L4-P0-71` no fast-path de `equipe-dashboard-control`), cada interface dispara um processo completo de ~11k linhas de shell em paralelo! Além disso, se `ark_mutation.lock` estiver ativo (ex.: wizard aplicando rede), `99-ark-doctor` ainda faz fork de `ark-doctor` -> `equipe-dashboard-control`.
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call` e documentação oficial `https://openwrt.org/docs/guide-user/base-system/hotplug` (`iface` envia `ACTION=ifup|ifdown|ifupdate|iflink`, `INTERFACE`, `DEVICE`).
- **Sugestão (Nota B -> S):** Corrigir `L4-P0-71` em `equipe-dashboard-control` (mesmo `_lock_dir` + checagem de `ark-doctor-auto.ts` < 60s) e pré-filtrar locks ativos antes do fork de `/usr/sbin/ark-doctor`:
  ```sh
  # Antes (hotplug.d/iface/99-ark-doctor:L5-L10)
  [ "$ACTION" = "ifup" ] || exit 0
  [ "$INTERFACE" = "loopback" ] && exit 0
  [ -x /usr/sbin/ark-doctor ] && /usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &
  # Depois
  [ "$ACTION" = "ifup" ] || exit 0
  [ "$INTERFACE" = "loopback" ] && exit 0
  [ -d /tmp/ark-doctor.lockdir ] || [ -d /tmp/ark_mutation.lock ] && exit 0
  [ -x /usr/sbin/ark-doctor ] && /usr/sbin/ark-doctor --auto </dev/null >/dev/null 2>&1 &
  ```

---

## Arquivo 5: `root/etc/hotplug.d/net/99-ark-doctor` (12 linhas — 0 funções, 2 blocos lógicos)

### Script completo `net/99-ark-doctor` (`root/etc/hotplug.d/net/99-ark-doctor:L1-L12`) — Nota: **C**
- **O que faz e papel arquitetural:**
  - **Bloco lógico 1 (`L3-L6`):** Filtra `ACTION` em `add|bind` e `INTERFACE` casando `phy*|wlan*|ath*|ra*|br-lan`.
  - **Bloco lógico 2 (`L7-L10`):** Lança subshell `(sleep 2; /usr/sbin/ark-doctor --auto) </dev/null >/dev/null 2>&1 &`.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call net` acionado por `procd` (`/etc/hotplug.json`) a partir de uevents netlink do kernel Linux (`SUBSYSTEM=net`, variáveis `ACTION`, `INTERFACE`, `DEVPATH`, `DEVICENAME`).
- **Chamadores reais e ordem:** `procd` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json` (`L80-L83`), `exec /sbin/hotplug-call %SUBSYSTEM%`) -> `99-ark-doctor` (após `00-sysctl`).
- **Auditoria de engenharia (`L4-P0-71`, `L4-P1-79`):**
  1. **Tempestade de subshells em `wifi reload` (`L5-L9`, `L4-P1-79` + `L4-P0-71`):** Em um roteador dual/tri-band com rede principal + visitantes + IoT + Mesh, um único `wifi reload` cria 6 a 12 interfaces `phy*-ap*`/`wlan*`/`ath*` em <100 ms. O script dispara **6 a 12 subshells `(sleep 2; /usr/sbin/ark-doctor --auto) &` simultâneos**, que acordam todos juntos exatamente 2 segundos depois e colidem no mesmo milissegundo — e por causa de `L4-P0-71`, todos passam pelo fast-path de `equipe-dashboard-control` e carregam ~11.000 linhas de shell em paralelo!
  2. **Padrão `ACTION=bind` inútil em `SUBSYSTEM=net` (`L3`):** No kernel Linux (`net/core/net-sysfs.c`), `kobject_uevent` para interfaces de rede emite `add`/`remove`/`move` (não `bind`, que pertence ao barramento de drivers PCI/USB); inofensivo, apenas ruído.
  3. **Interação com `doctor.sh:L2313`:** Quando `doctor --fix` roda `wifi reload`, o próprio `net/99-ark-doctor` dispara novos `--auto` 2s depois, os quais, devido a `L4-P0-70`, ainda gravam `/etc/ark-clock.epoch` na Flash!
- **Confronto com upstream:** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json`; `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl` (usa `ACTION=add` e `$DEVICENAME`).
- **Sugestão (Nota C -> A):** (`L4-P1-79`)
  - *Antes (`net/99-ark-doctor:L5-L10`):*
    ```sh
    case "$INTERFACE" in
    	phy*|wlan*|ath*|ra*|br-lan)
    		(sleep 2; /usr/sbin/ark-doctor --auto) </dev/null >/dev/null 2>&1 &
    		;;
    esac
    ```
  - *Depois:*
    ```sh
    case "${INTERFACE:-$DEVICENAME}" in
    	phy*|wlan*|ath*|ra*|br-lan)
    		# Coalesce rajada de 6-12 VIFs em um unico agendamento via mkdir atomico
    		mkdir /tmp/ark-doctor-net-pending.lock 2>/dev/null || exit 0
    		(
    			sleep 2
    			rmdir /tmp/ark-doctor-net-pending.lock 2>/dev/null || true
    			/usr/sbin/ark-doctor --auto
    		) </dev/null >/dev/null 2>&1 &
    		;;
    esac
    ```
  - *Impacto:* Reduz 6–12 subshells concorrentes em `wifi reload` para exatamente **1** execução coalescida.

---

## Achados da parte 3

**Totais:** **11 P0** | **10 P1** | **3 P2** (**24 achados**; nenhum falso positivo, todos comprovados por arquivo:linha e fonte primária).

| ID | Sev | `arquivo:linhas` | Resumo objetivo | Referência primária / interna |
|---|---|---|---|---|
| **L4-P0-70** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L2354-L2358` (+ `system.sh:L1982-L1994`) | Violação do modo observacional (`--auto`/`doctor-run`/`doctor-status`): carrega `system.sh` (2.265 linhas) e grava `/etc/ark-clock.epoch` na Flash SPI (`/overlay`) sem checar `auto_fix=1` nem `ARK_ROOT`, desgastando Flash 16 MB em cada hotplug/cron/audit | `tests/feature_contracts.yaml:L2876-L2928` (`ARK-DIAG-001`), `docs/DOCTOR_SAFETY_MODEL.md:L9-L10` |
| **L4-P0-71** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L3104-L3106` vs `equipe-dashboard-control:L25-L37` | Divergência de caminho do lock quebra coalescência 0ms em tempestade de hotplug: `equipe-dashboard-control` checa `/var/lock/ark-doctor.lockdir` (pois `/etc/init.d/boot` sempre cria `/var/lock`), enquanto `doctor.sh` cria `/tmp/ark-doctor.lockdir` e fast-path não checa `ark-doctor-auto.ts` | `openwrt-24.10` `package/base-files/files/etc/init.d/boot:L23-L24` |
| **L4-P0-72** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L3033-L3042, L3161-L3163` | Corrida sem lock em `doctor_get_status()` (cold start executa `ark_doctor_audit 0 json` sem `ark-doctor.lockdir`, além de vazar fallback para `/tmp` do host sob `ARK_ROOT`) e mutação `--fix` sem `ark_mutation.lock` na invocação direta de `doctor.sh` | Linux `mkdir(2)` (`https://man7.org/linux/man-pages/man2/mkdir.2.html`), `docs/DOCTOR_SAFETY_MODEL.md:L31-L35`, `common.sh:L3513-L3534` |
| **L4-P0-73** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L231-L414` | Bloco `#3.1` corrompe motor SQM `hfsc_fq_codel` com opções exclusivas de CAKE (`diffserv4`/`nat`/`wash`/`memlimit`) sem checar `qdisc`/`ark_engine`, usa `grep -qw` quebrado com hífen (`ack-filter` casa `no-ack-filter`), lê opção UCI inexistente `mpu` (upstream usa `tcMPU`), sobrescreve ADSL `linklayer=atm` para `ethernet` e muta `iqdisc_opts`/`eqdisc_opts` sem `add_check` | `sqm-scripts` `src/run-openwrt.sh:L53-L57` (`v1.6.0`/`master`), `sqm.sh:L656-L683, L1072` |
| **L4-P0-74** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L564-L631` | Bloco `#5` (`--fix`) religa `flow_offloading=1`/`_hw=1` sobre Full Cone NAT (contradizendo Bloco `#17b` na mesma execução!) e sobre IPv6-Only/Jool NAT64; ao desativar offload, não salva `sqm.ark_offload_snapshot` (`saved_*`) nem pausa Qualcomm ECM | `firewall4` `ruleset.uc:L16-L27, L140-L142`, `system_hardware_leds.sh:L1264-L1275`, `sqm.sh:L1373-L1495` |
| **L4-P0-75** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L937-L950` | Bloco `#11` chama `enable_ipv6_dual_stack` quando `wan6` falta em `selective`/`nptv6`/`ipv6_only`/`ipv6_clat`, sobrescrevendo silenciosamente `equipe_dashboard.ipv6.mode='dual_stack'` e destruindo a topologia IPv6 do usuário | `network_ipv6_mwan.sh:L567-L655` (`L652`) |
| **L4-P0-76** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L972-L988, L1023-L1113` | Contradição destrutiva de RFC 9096 + prefixo pessoal hardcoded + quebra de IPv6 em AP: (a) OpenWrt 24.10 `odhcpd` usa `piofolder`, não `piodir` (25.12+), e `ra_useleasetime` não existe; (b) `#11b.3` apaga `/tmp/odhcpd-piodir/*` quando há prefixo antigo, sabotando RFC 9096 §3.5 (`router.c:L873-L880`); (c) regex hardcoded `*feca:*` / `^2804:[^:]+:feca:` pode deletar IPv6 legítimo de clientes; (d) `L1099` deleta rotas `expires` na `br-lan` sem excluir modo AP | `odhcpd` `24.10` `src/config.c:L224`, `25.12` `src/config.c:L234`, `master` `src/router.c:L873-L880`, RFC 9096 §3.5 |
| **L4-P0-77** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L1817, L1939-L2039, L2367-L2370` | Violação de AL-ARK-021 (`user_disabled`/`user_removed`) e briga com Bloco `#26` na mesma execução: `#12c` ignora `usteer.user_disabled`/`user_removed` (chega a rodar `apk add`/`opkg install usteer` via internet e inicia o daemon antes de gravar UCI) e `#13` ignora `clock_preserver.user_disabled`; 260–600 linhas depois, `#26` (`ark_post_upgrade_hygiene`) desliga ambos novamente | Guardrail `AL-ARK-021`, `common.sh:L461-L586, L705-L722` |
| **L4-P0-78** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L2657-L2716` | Downgrade silencioso de privacidade DNS (Dual-DoH -> UDP 53 plaintext `1.1.1.1` + Google) em `--fix` quando SQM está ativo, sem consentimento nem `saved_*`; `L2682` e `L2711` apagam regras split-horizon `/domínio/ip` de `dhcp.@dnsmasq[0].server` | `dnsmasq.init` (`openwrt-24.10`), `doctor.sh:L2872, L2939-L2941` |
| **L4-P0-79** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L78-L80, L3001-L3002` | Injeção de escapes/truncamento de log via `printf '%b' "$log_details"` contendo SSIDs Wi-Fi (`$chk_ssid`) e dados de configuração (`\c` trunca o log, `\n`/`\033` forja entradas/ANSI em `/var/log/ark-doctor.log`) | POSIX `printf` `%b` (IEEE Std 1003.1) |
| **L4-P0-80** | **P0** | `root/usr/lib/ark/modules/doctor.sh:L2274-L2292` | Safelist de dispositivos pessoais no Bloco `#12e` quebrada por `grep -i "$cand_mac" -B 2` em `uci show dhcp`: opção `-B 2` após padrão falha em `grep` POSIX estrito e `-B 2` falha quando `.name=` vem após `.mac=` ou >2 linhas antes (ou captura seção anterior), permitindo deauth (`del_client`/`station del`) de celulares/notebooks com lease estático | POSIX `getopt` / BusyBox `grep`, `common.sh:L2793-L2802` (`find_dhcp_host`) |
| **L4-P1-70** | **P1** | `root/etc/hotplug.d/firewall/99-ark-doctor:L1-L7` | Script totalmente inoperante em `fw4` (OpenWrt 22.03–25.12 nunca dispara `/etc/hotplug.d/firewall/*`) e sem filtro de `$ACTION` em `fw3` legado (dispara rajada por zona/interface em `fw3 reload`) | `firewall4` `sbin/fw4`, `main.uc`, `fw4.uc`; `firewall3` `main.c:L189, L307` |
| **L4-P1-71** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L1733-L1773, L1877-L1935, L2042-L2204, L2310-L2322` | Bloco `#12`: (a) remove `ieee80211r` de todo `*sae*`/`*owe*` mesmo com `ft_psk_generate_local=0` válido; (b) força `usteer.local_mode=1` (quebra multi-AP) e grava opções inexistentes (`ieee80211v`, `max_retries`, `he_twt_responder`); (c) desabilita GTK rekey (`wpa_group_rekey=0`), força `dtim_period=1` (2× wakeups bateria), dá falso `WARN`+`wifi reload` em defaults `24.10/25.12` (`skip_inactivity_poll=""`, `legacy_rates=""`), curto-circuita checagem TWT (`L2140`) e rotula `600s` como "24h"; (d) background `wifi reload`+`sleep 2`+AQL roda fora de lock, sem guarda `ARK_ROOT` e `restore` ignora `wifi6_accel=0` | `openwrt-24.10`/`25.12` `hostapd.sh`, `mac80211.sh`, `netifd-wireless.sh`; `w1.fi` `hostapd.conf:L525, L2039`; `usteer` `init.d` & `config`; `linux/v6.12/net/mac80211/debugfs.c`; `hw-tune.sh:L1955` |
| **L4-P1-72** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L2402-L2447` | Bloco `#15`: `sysctl net.ipv6.conf.${raw_wan_dev}.disable_ipv6=1` falha com `ENOENT` em VLANs (`eth1.10`, separador `.`); PPPoE `disable_ipv6` excluído em 1-core; sobrescreve `packet_steering=2` do OpenWrt 24.10/25.12; mutações sem `add_check` | `openwrt-24.10`/`25.12` `packet-steering.uc:L26-L28`, `init.d/packet_steering:L3` |
| **L4-P1-73** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L64, L206-L882, L1737, L2327-L2375, L2562, L2815-L2820` | Quebra de isolamento `ARK_ROOT` e word-splitting de `$uci_cmd` se `ARK_ROOT` contiver espaços; 10+ blocos e `apply_lan_dhcp_dns` chamam `uci -q` direto; `L501` grava `/tmp/ark-mtu-probed-$wan` hardcoded; ~20 chamadas a `/etc/init.d/*`, `sysctl`, `iw`, `nft`, `wifi reload` sem `[ -z "${ARK_ROOT:-}" ]` | POSIX word-splitting, `common.sh:L2819-L2831` |
| **L4-P1-74** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L122-L128, L147-L157` | `#1` aplica `echo 3 > /proc/sys/vm/drop_caches` em produção apesar de `MemAvailable` já incluir cache reclamável (causa page-fault churn sem confirmar melhoria); `#1b` tem risco de crash aritmético TOCTOU em `/proc/swaps` (`$(( / 1024 ))`) e `vm.swappiness=15` não persiste no reboot | `linux/v6.12` `mm/show_mem.c:L32-L67`, `Documentation/admin-guide/sysctl/vm.rst:L229-L254` |
| **L4-P1-75** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L1135-L1181` | `#11b.4` assume `br-lan` como `@device[0]` (quebra em DSA com outra ordem), para na 1ª colisão (`break 2`), não guarda `nft` com `ARK_ROOT` e emite falso `"OK"` em `auto_fix=0` quando existe tabela `netdev ark_ipv6_*` | OpenWrt DSA `config device` |
| **L4-P1-76** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L868-L871, L945, L1358-L1384, L1485-L1498, L1564` | Escrita em `firewall.@zone[$z_idx]` fora do limite se zona `wan` não existir (sem reload no ramo Multi-WAN `L1381`), e múltiplos ramos que suprimem erros (`\|\| true`) mas incrementam `fixes_applied` e reportam `"FIXED"` sem checar pós-condição | `docs/DOCTOR_SAFETY_MODEL.md:L24, L49-L50` |
| **L4-P1-77** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L2813-L2820, L2870-L2948` | `#26c.3` descarta entradas locais (`127.*`/`::1`) ao limpar `dhcp.@dnsmasq[0].server` e remove `#port` de servidores customizados; `#26c.1` sobrescreve fallback DNS customizado para `1.1.1.1` | `openwrt-24.10` `dnsmasq.init` |
| **L4-P1-78** | **P1** | `root/usr/lib/ark/modules/doctor.sh:L23-L36` | `_ark_dns_probe_local_port`: `grep -c ... \|\| echo 0` produz string multilinha `"0\n0"` (`bad number`), `-port=` falha em BusyBox `nslookup` legado (causando reinícios em loop de DoH/AdGuard em `--fix`), e `nslookup` ausente retorna falso saudável (`0`) | POSIX `grep -c`, OpenWrt `busybox` `nslookup` |
| **L4-P1-79** | **P1** | `root/etc/uci-defaults/99-ark-router-doctor:L14-L21`, `root/etc/hotplug.d/net/99-ark-doctor:L5-L10` | `99-ark-router-doctor` não faz `touch /etc/config/equipe_dashboard` antes de `uci set` (pode falhar silenciosamente e se autoapagar no 1º boot); `hotplug.d/net/99-ark-doctor` dispara 6–12 subshells `(sleep 2; ark-doctor --auto) &` simultâneos em `wifi reload` sem coalescência | `openwrt-24.10` `init.d/boot:L7-L16`, `procd/files/hotplug.json` |
| **L4-P2-70** | **P2** | `root/usr/lib/ark/modules/doctor.sh:L39-L61, L2535, L2544, L3063-L3086, L3133` | Vazamento de >20 variáveis globais sem `local` (`ark_doctor_audit` e `handle_doctor`), 7 variáveis mortas (`max_p`, `max_r`, `q_dir`, `exp_ihost`, `clock_has_fake_rtc`, `cand_inact`, `cand_fail`), `[ ... -o ... ]` obsoleto (SC2166), e `ark_restore_mutation_trap` em `L3133` sem guarda `command -v` | `shellcheck -s sh` (SC2034, SC2154, SC2166) |
| **L4-P2-71** | **P2** | `root/usr/lib/ark/modules/doctor.sh:L221, L699, L853-L858, L979, L1604/1733, L1627, L1677, L2277, L2987-L2991` | Código morto em `#10` (`L853-L858`, `legacy_rules` só vale `"loaded"`), numeração duplicada `#12b.` e lacuna `#18..25`, glob sem escape em `case` de SSID (`L1627`), assimetria `sae`/`sae-mixed` (`L1677`), `pc` casando `ipcam` (`L2277`), falta de restart pós-commit em `#3`/`#8a`/`#11b`, e temp file `.$$.tmp` previsível em `/tmp` | `openwrt-24.10` `sysctl.d/10-default.conf:L9` (`fs.protected_symlinks=1`) |
| **L4-P2-72** | **P2** | `root/usr/lib/ark/modules/doctor.sh:L843, L990-L1021` | `#11b.2` classifica default OpenWrt (`ra_slaac=1` + `managed-config`) como `FAIL` e reduz `ra_maxinterval` de `600s` para `60s` (10× tráfego multicast RA em Wi-Fi, contra RFC 7772); `#10` `L843` assume `simple.qos` == `iptables` (válido em `24.10`/`25.12`, mas upstream `sqm-scripts master` já migrou `simple.qos` para `nftables`) | RFC 4861/4862/7772, `odhcpd` `src/config.c:L324`, `sqm-scripts` `master/src/simple.qos:L39-L115` |

---

## Referências consultadas

1. **OpenWrt `hotplug-call` (`openwrt-24.10` e `openwrt-25.12`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/sbin/hotplug-call`
2. **OpenWrt `uci-defaults` / `/etc/init.d/boot`, `cron`, `sysctl` e `hotplug.d/net/00-sysctl` (`openwrt-24.10`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/cron`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/hotplug.d/net/00-sysctl`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/hotplug.json`
   - `https://openwrt.org/docs/guide-user/base-system/hotplug` (consultado via pesquisa web sobre subsistemas `iface`/`net`/`firewall`)
3. **OpenWrt `packet_steering` (`openwrt-24.10` e `openwrt-25.12`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/etc/init.d/packet_steering`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/netifd/files/etc/init.d/packet_steering`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/netifd/files/usr/libexec/network/packet-steering.uc`
4. **OpenWrt `wifi-scripts` (`mac80211.sh`, `hostapd.sh`, `netifd-wireless.sh`) (`openwrt-24.10` e `openwrt-25.12`) e `hostapd.conf` (`w1.fi`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/config/wifi-scripts/files/lib/netifd/hostapd.sh`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/netifd-wireless.sh`
   - `https://w1.fi/cgit/hostap/plain/hostapd/hostapd.conf`
5. **Linux Kernel `mac80211` debugfs AQL/AQM e gestão de memória (`v6.6` e `v6.12`):**
   - `https://raw.githubusercontent.com/torvalds/linux/v6.6/net/mac80211/debugfs.c`
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/mac80211/debugfs.c`
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/admin-guide/sysctl/vm.rst`
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/mm/show_mem.c`
6. **OpenWrt `odhcpd` e `odhcp6c` (`openwrt-24.10`, `openwrt-25.12`, `master`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/Makefile`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`
   - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` (commit `openwrt-24.10`)
   - `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` (commit `openwrt-25.12`)
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/config.c`
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
7. **OpenWrt `firewall4` (`fw4`), `firewall3` (`fw3`) e `miniupnpd`:**
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/sbin/fw4`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/main.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/init.d/firewall`
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/hotplug.d/iface/20-firewall`
   - `https://raw.githubusercontent.com/openwrt/firewall3/master/main.c`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init`
8. **`sqm-scripts` (`openwrt-24.10` v1.6.0, `openwrt-25.12` v1.7.2, `master`):**
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/sqm-scripts/Makefile`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/sqm-scripts/Makefile`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/33a89d8e7f6c82acc0adced84cf5cd95447e6bb5/src/run-openwrt.sh`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/33a89d8e7f6c82acc0adced84cf5cd95447e6bb5/src/simple.qos`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/20ba92639546075d8e39346dcb88a3cdfe8ee903/src/simple.qos`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/run-openwrt.sh`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/simple.qos`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh`
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`
9. **`usteer`, `dnsmasq`, `BusyBox`, RFCs e padrões POSIX:**
   - `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/init.d/usteer`
   - `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/config/usteer`
   - `https://raw.githubusercontent.com/openwrt/usteer/master/policy.c`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in`
   - `https://raw.githubusercontent.com/mirror/busybox/1_36_1/networking/nslookup.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/findutils/grep.c`
   - `https://raw.githubusercontent.com/mirror/busybox/master/libbb/getopt32.c`
   - `https://openwrt.org/docs/guide-user/base-system/uci`
   - `https://www.rfc-editor.org/rfc/rfc9096.html`
   - `https://www.rfc-editor.org/rfc/rfc4862.html`
   - `https://www.rfc-editor.org/rfc/rfc7772.html`
   - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/printf.html`
   - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/grep.html`
   - `https://man7.org/linux/man-pages/man2/mkdir.2.html`
