# Auditoria Técnica ARK Router v2.2.31 — Lote 5B (Parte 1: `system.sh`, `ark-web-watchdog`, `init.d` e `uci-defaults`)

- **Escopo da Parte 1:** `root/usr/lib/ark/modules/system.sh`, `root/usr/sbin/ark-web-watchdog`, `root/etc/init.d/ark-clock-preserver`, `root/etc/init.d/ark-safe-shutdown`, `root/etc/init.d/ark-speedify`, `root/etc/init.d/ark-zerotier-ram`, `root/etc/uci-defaults/99-ark-router-dhcp-sanitize`, `root/etc/uci-defaults/99-ark-router-leds`, `root/etc/uci-defaults/99-ark-router-ntp-clock`, `root/etc/uci-defaults/99-ark-router-uhttpd`, `root/etc/uci-defaults/99-ark-router-upnp`.
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Comando oficial de contagem de funções shell:**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' <arquivo>
  ```
- **Comando auxiliar para funções embutidas (ucode/Python dentro de heredocs):**
  ```sh
  rg -n '^[[:space:]]*(function[[:space:]]+[A-Za-z_]|def[[:space:]]+[A-Za-z_])' root/usr/lib/ark/modules/system.sh
  ```

## Resumo de Cobertura (Parte 1)

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Observação |
|---|---:|---:|---:|---|
| `root/usr/lib/ark/modules/system.sh` | 2265 | 31 shell (+5 ucode, +2 Python embutidas em `nat_stun_probe_json`) | 31/31 (+7/7 embutidas) | Todas as 31 funções shell + todos os ramos inline de `handle_system()` |
| `root/usr/sbin/ark-web-watchdog` | 12 | 0 | Script inteiro (1/1 bloco) | Binário de sonda observacional HTTP local |
| `root/etc/init.d/ark-clock-preserver` | 45 | 3 | 3/3 | `save_clock`, `start`, `stop` |
| `root/etc/init.d/ark-safe-shutdown` | 29 | 2 | 2/2 | `start`, `stop` |
| `root/etc/init.d/ark-speedify` | 20 | 2 | 2/2 | `start`, `stop` |
| `root/etc/init.d/ark-zerotier-ram` | 53 | 4 | 4/4 | `boot`, `start`, `start_service`, `stop` |
| `root/etc/uci-defaults/99-ark-router-dhcp-sanitize` | 506 | 0 | Script inteiro (13/13 blocos lógicos) | Script de sanitização/migração multi-subsistema |
| `root/etc/uci-defaults/99-ark-router-leds` | 37 | 0 | Script inteiro (3/3 blocos lógicos) | Hotplugs WAN LED + calibração inicial |
| `root/etc/uci-defaults/99-ark-router-ntp-clock` | 61 | 0 | Script inteiro (5/5 blocos lógicos) | TZ, sysntpd, interceptação NTP, clock preserver |
| `root/etc/uci-defaults/99-ark-router-uhttpd` | 51 | 0 | Script inteiro (4/4 blocos lógicos) | ubus_prefix, ubus_socket, symlinks, ubus_cors |
| `root/etc/uci-defaults/99-ark-router-upnp` | 60 | 0 | Script inteiro (2/2 blocos lógicos) | Config STUN/taxa UPnP + include `fw4-upnp-resync.sh` |
| **Total Parte 1** | **3139** | **42 shell (+7 embutidas) + 6 scripts** | **42/42 (+7/7) + 6/6 scripts** | **100% de cobertura** |

---

## 1. `root/usr/lib/ark/modules/system.sh`

**Funções encontradas: 31 shell (+ 5 ucode e 2 Python embutidas em `nat_stun_probe_json`) | Funções auditadas: 31/31 (+ 7/7 embutidas)**

Cabeçalho de carregamento (`system.sh:L1-L14`): guarda de reentrância `_ARK_SYSTEM_SH_LOADED`, carrega `common.sh`, `logging.sh`, `validation.sh`, `led.sh` e `modules/system_hardware_leds.sh`.

### `system_perf_status_json()` (`root/usr/lib/ark/modules/system.sh:L16-L38`) — Nota: A
- **O que faz e papel arquitetural:** Entrega o payload JSON de estado de desempenho do sistema com cache de 30s em `/tmp/ark-perf-cache.json`, atualizando em voo `conntrack_count` e `mem_avail_kb` mesmo no cache hit.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; exige `system_perf_status_raw` no mesmo módulo. Read-only (`ark_is_readonly_action` casa `*-status`, sem `ark_mutation.lock`). Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `root/usr/lib/ark/modules/system.sh:L2001` via RPC `equipe-dashboard-control system-perf-status` (`root/usr/sbin/equipe-dashboard-control:L318-L320`); UI em `src/modules/lifecycle.js:L279`. Observação: `equipe-dashboard-control` também possui um fast-path de cache próprio antes de carregar módulos.
- **Auditoria de engenharia:** POSIX/BusyBox `ash` compatível (SC2155 menor em `local cc="$(...)"` L26-L27). Escrita atômica via `$$.tmp` + `mv -f` (L33-L36), protegendo leitores concorrentes. Sem risco de injeção pois `cc` e `ma` vêm de `/proc/sys/net/netfilter/nf_conntrack_count` e `/proc/meminfo`, porém não valida numericamente `$cc` e `$ma` antes de interpolar no `sed` (L28) e não respeita `ARK_ROOT` ao ler `/proc/...` em testes sandbox.
- **Confronto com upstream:** `/proc/sys/net/netfilter/nf_conntrack_count` (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12) e `/proc/meminfo` (`MemAvailable` com fallback `MemFree`) estão corretos para kernels 4.14–6.12.
- **Sugestão (L5B-P2-101):** Sanitizar `$cc` e `$ma` como inteiros antes do `sed` para evitar corrupção do JSON caso a leitura falhe ou retorne vazio:
  ```sh
  # Antes (system.sh:L26-L28)
  local cc="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
  local ma="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
  sed -e "s/\"conntrack_count\":[0-9]*/\"conntrack_count\":$cc/" -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$ma/" "$perf_cache"

  # Depois
  local cc ma
  cc="$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo 0)"
  ma="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null)"
  [ -n "$ma" ] || ma="$(awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
  case "$cc" in ''|*[!0-9]*) cc=0 ;; esac
  case "$ma" in ''|*[!0-9]*) ma=0 ;; esac
  sed -e "s/\"conntrack_count\":[0-9]*/\"conntrack_count\":$cc/" -e "s/\"mem_avail_kb\":[0-9]*/\"mem_avail_kb\":$ma/" "$perf_cache"
  ```
  Impacto: robustez do JSON de cache em sistemas sem `nf_conntrack` carregado ou com `awk` vazio (observe também que `awk` retorna exit code `0` mesmo sem encontrar `MemAvailable:`, tornando o `|| awk '/MemFree:/'` inalcançável quando `/proc/meminfo` existe mas não tem `MemAvailable`).

### `system_perf_status_raw()` (`root/usr/lib/ark/modules/system.sh:L40-L134`) — Nota: B
- **O que faz e papel arquitetural:** Coleta do UCI, `/proc`, `/sys` e `df` todas as métricas e flags de performance (`conntrack`, RAM, overlay/root, `irqbalance`, `speedify`, `nlbwmon`, DNS, `igmp_snooping`) e emite o JSON bruto.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`detect_dns_blocker`, `json_escape`) e `validation.sh` (`valid_ip`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** Apenas `system_perf_status_json()` em `root/usr/lib/ark/modules/system.sh:L33`.
- **Auditoria de engenharia:**
  1. **L54:** usa `which speedify_cli` — `which` não é POSIX (em OpenWrt/BusyBox existe, mas a regra do projeto exige `command -v`).
  2. **L71:** `awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ ...'` — `awk` sempre retorna `0` se `/proc/meminfo` for legível mesmo sem casar `MemAvailable:`, então o fallback `MemFree` nunca dispara; se vazio, `mem_avail_kb=""` gera JSON inválido `"mem_avail_kb":,`.
  3. **L67-L71 e L132:** `conntrack_count`, `conntrack_max`, `mem_total_kb`, `mem_avail_kb` não têm guarda numérica `case ... in ''|*[!0-9]*)` antes da interpolação sem aspas no JSON (L132).
  4. **L115-L118:** faz 3 subshells extras com `awk` sobre `$root_df` (`set -- $root_df` eliminaria 3 forks no caminho quente).
  5. **L83-L108:** lógica de filtragem de `dns_servers` duplicada integralmente com `dns_turbo_status_json()` (L1019-L1044).
  6. **L129-L130:** lê `network.lan.igmp_snooping` e `/sys/class/net/br-lan/bridge/multicast_snooping`, porém em OpenWrt 21.02+/DSA o atributo UCI de IGMP snooping reside na seção `config device` (`br-lan`), não necessariamente em `network.lan` (embora `netifd` ainda suporte fallback legado).
- **Confronto com upstream:** `command -v` é o built-in POSIX exigido em BusyBox `ash`; `multicast_snooping` em sysfs bridge Linux (`/sys/class/net/<br>/bridge/multicast_snooping`) é válido no kernel 6.6/6.12.
- **Sugestão (L5B-P2-102):** Substituir `which` por `command -v`, fazer fallback correto de `MemAvailable`/`MemFree` em um único `awk` e validar inteiros:
  ```sh
  # Antes (system.sh:L54, L70-L71, L115-L118)
  speedify_cli_bin="$(which speedify_cli 2>/dev/null || echo '')"
  mem_total_kb="$(awk '/MemTotal:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
  mem_avail_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
  root_df="$(df -k / 2>/dev/null | awk 'NR==2{print $2,$3,$4}')"
  root_total_kb="$(printf '%s' "$root_df" | awk '{print $1}')"

  # Depois
  speedify_cli_bin="$(command -v speedify_cli 2>/dev/null || true)"
  set -- $(awk '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} /^MemFree:/{f=$2} END{printf "%d %d\n", t+0, (a>0?a:f)+0}' /proc/meminfo 2>/dev/null || echo "0 0")
  mem_total_kb="${1:-0}"; mem_avail_kb="${2:-0}"
  case "$conntrack_count" in ''|*[!0-9]*) conntrack_count=0 ;; esac
  case "$conntrack_max" in ''|*[!0-9]*) conntrack_max=0 ;; esac
  set -- $(df -k / 2>/dev/null | awk 'NR==2{print $2,$3,$4}')
  root_total_kb="${1:-0}"; root_used_kb="${2:-0}"; root_avail_kb="${3:-0}"
  ```
  Impacto: elimina 4 forks por coleta e impede JSON corrompido em kernels sem `MemAvailable` ou `nf_conntrack`.

### `dmz_status_json()` (`root/usr/lib/ark/modules/system.sh:L136-L185`) — Nota: B
- **O que faz e papel arquitetural:** Lê o estado da regra UCI `firewall.ark_dmz` e metadados salvos em `equipe_dashboard.dmz`, resolvendo MAC e hostname via `/tmp/dhcp.leases`, `ip neigh` e `equipe_devices`.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`find_dhcp_host`, `json_escape`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2017` via RPC `dmz-status`; UI em `src/modules/system.js:L1983,L2073`.
- **Auditoria de engenharia:**
  1. **L158-L162:** Se `firewall.ark_dmz.dest_ip` foi alterado diretamente em `/etc/config/firewall` (ex.: LuCI Firewall) enquanto `equipe_dashboard.dmz.enabled=1`, `dest_ip="$saved_ip"` **sobrescreve o valor real ativo do firewall** com o cache obsoleto de `equipe_dashboard.dmz.dest_ip` (divergência entre UI e regra efetiva no kernel).
  2. **L143:** `src_zone="wan"` é fixo, nunca lê `uci -q get firewall.ark_dmz.src` (mesmo `dmz_set` aceitando `$5` como `wan_src`).
  3. **L167/L170:** `ip neigh show` com IP em estado `FAILED` ou `INCOMPLETE` tem `$5` como `"FAILED"` (pois não existe campo `lladdr`), atribuindo `mac="FAILED"` quando não filtrado por `$4=="lladdr"`!
- **Confronto com upstream:** `ip neigh show` (`iproute2`) omite `lladdr <mac>` em entradas `FAILED`/`INCOMPLETE`, deslocando a coluna `$5` para o estado da entrada.
- **Sugestão (L5B-P1-101):** Priorizar o valor ativo de `firewall.ark_dmz.dest_ip` quando `enabled=true`, ler `src_zone` do UCI e filtrar `$4=="lladdr"` no `ip neigh`:
  ```sh
  # Antes (system.sh:L143, L158-L162, L170)
  src_zone="wan"
  ...
  if [ "$saved_enabled" = 1 ] && [ -n "$saved_ip" ]; then
      dest_ip="$saved_ip"
      [ -n "$saved_mac" ] && mac="$saved_mac"
      [ -n "$saved_name" ] && device_name="$saved_name"
  fi
  ...
  mac="$(ip neigh show 2>/dev/null | awk -v ip="$dest_ip" '$1==ip {print toupper($5); exit}')"

  # Depois
  src_zone="$(uci -q get firewall.ark_dmz.src || printf 'wan')"
  if [ "$enabled" = "false" ] && [ -n "$saved_ip" ]; then
      dest_ip="$saved_ip"
  fi
  if [ -n "$dest_ip" ] && [ "$dest_ip" = "$saved_ip" ]; then
      [ -n "$saved_mac" ] && mac="$saved_mac"
      [ -n "$saved_name" ] && device_name="$saved_name"
  fi
  ...
  mac="$(ip neigh show 2>/dev/null | awk -v ip="$dest_ip" '$1==ip && $4=="lladdr" {print toupper($5); exit}')"
  ```
  Impacto: fidelidade entre regra ativa no firewall e status reportado; evita MAC inválido `"FAILED"` contaminando a seção `equipe_devices`.

### `dmz_set()` (`root/usr/lib/ark/modules/system.sh:L187-L261`) — Nota: C
- **O que faz e papel arquitetural:** Ativa ou desativa DMZ (DNAT `proto=all` da zona WAN para um IP da LAN), opcionalmente fixando reserva DHCP estática para o MAC informado e recarregando `firewall` preservando UPnP em `fw4`.
- **Contrato / forma correta de chamar:** `dmz_set <enable:0|1|true|on> [ip] [mac] [name] [wan_src=wan]`. Requer `common.sh` (`same_managed_subnet`, `find_dhcp_host`, `is_fw4`, `ark_fw4_reload_preserving_upnp`) e `validation.sh` (`valid_ipv4`, `valid_mac`, `device_suffix`). Executa sob `ark_mutation.lock` quando chamada via `equipe-dashboard-control`. Saída `ok`; `exit 2` em entrada inválida.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2021` via RPC `dmz-set`; UI em `src/modules/system.js:L1914` (`['dmz-set','0']`), `L2038`, `L2280`, `L2310` (`['dmz-set','1',finalIp,finalMac,finalName]`) — ordem dos 4 primeiros argumentos confere.
- **Auditoria de engenharia:**
  1. **BUG real (`system.sh:L206`):** `sed 's/[^a-zA-Z0-9_-]/-/g; s/\-{2,\}/-/g; s/^-//; s/-$//'` tem a barra invertida no lugar errado (`\-{2,\}` em vez de `-\{2,\}`). Testado localmente: `printf 'a---b' | sed 's/\-{2,\}/-/g'` retorna `a---b` inalterado (nunca colapsa hífens consecutivos). Além disso, permite `_`, que viola estritamente RFC 1123 §2.1 para hostnames DNS.
  2. **Escopo global (`system.sh:L188,L190`):** variável `ip` não é declarada `local` (vaza para o shell chamador).
  3. **Validação ausente em `wan_src` (`system.sh:L193,L223`):** `$5` vai direto para `uci -q set "firewall.ark_dmz.src=$wan_src"` sem validar padrão de nome de zona UCI (`^[a-zA-Z0-9_]+$`).
  4. **Falha silenciosa em `equipe_devices` (`system.sh:L216-L218`):** tenta gravar `equipe_devices.$sec_name.name` e `.mac` sem antes criar a seção `uci -q set "equipe_devices.$sec_name=device"` (no UCI, `set pkg.sec.opt=val` falha silenciosamente se a seção `pkg.sec` não existir).
  5. **Uso de `exit 2` dentro de função de biblioteca (`L197,L198,L201`):** encerra o processo inteiro se outro módulo fizer `source system.sh` e chamar `dmz_set` diretamente (deveria usar `return 2`).
- **Confronto com upstream:**
  - RFC 1123 §2.1 (https://datatracker.ietf.org/doc/html/rfc1123): rótulos de hostname aceitam apenas `[A-Za-z0-9-]` (sem `_`, sem hífen inicial/final).
  - OpenWrt `fw4` redirect (`fw4.uc:L2857-L2960`, https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc): `target='DNAT'`, `src='wan'`, `dest='lan'`, `proto='all'`, `dest_ip=$ip` é a forma canônica de DMZ em fw4 e fw3.
- **Sugestão (L5B-P1-102):** Corrigir `local ip`, validar `wan_src`, corrigir regex BRE `s/-\{2,\}/-/g`, criar seção `equipe_devices.$sec_name=device` e usar `return 2`:
  ```sh
  # Antes (system.sh:L188-L218)
  local enable mac name wan_src suffix sec_name host clean_host_name
  ...
  ip="$(printf '%s' "${2:-}" | tr -d ' ,;\t\r\n')"
  ...
  clean_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9_-]/-/g; s/\-{2,\}/-/g; s/^-//; s/-$//')"
  ...
  [ -n "$name" ] && uci -q set "equipe_devices.$sec_name.name=$name"

  # Depois
  local enable ip mac name wan_src suffix sec_name host clean_host_name
  ...
  case "$wan_src" in ''|*[!a-zA-Z0-9_]*) echo "Zona WAN inválida" >&2; return 2 ;; esac
  ...
  clean_host_name="$(printf '%s' "${name:-ark-$suffix}" | sed 's/[^a-zA-Z0-9-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
  ...
  uci -q set "equipe_devices.$sec_name=device"
  [ -n "$name" ] && uci -q set "equipe_devices.$sec_name.name=$name"
  ```
  Impacto: corrige sanitização de hostname DHCP, evita falha silenciosa ao salvar nome em `equipe_devices`, impede vazamento de variável global e valida `wan_src`.

### `upnp_status_json()` (`root/usr/lib/ark/modules/system.sh:L263-L412`) — Nota: B
- **O que faz e papel arquitetural:** Lê toda a configuração UCI do `miniupnpd`, calcula taxas de link automáticas (sysfs link speed / SQM), detecta processo/instalação/firewall engine e serializa leases ativos de `/var/run/miniupnpd.leases` em JSON.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`ark_firewall_engine`, `json_escape`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2024` via RPC `upnp-status`; UI em `src/modules/system.js:L1618`.
- **Auditoria de engenharia:**
  1. **L274:** Default de leitura para `upnpd.config.igdv1` é `0`, enquanto o pacote upstream `openwrt/packages` (`upnpd.config` em `openwrt-24.10`/`master`) traz `option igdv1 1` por padrão — quando a opção não existe no UCI, `miniupnpd.init:L141` (`upnpd_write_bool igdv1 0 force_igd_desc_v1`) também usa default `0`, então o comportamento coincide com `miniupnpd.init`.
  2. **L282:** Lê e expõe `upnpd.config.clean_ruleset_interval` (default `600`), mas **em OpenWrt 24.10 e 25.12 (`master`) `miniupnpd.init` removeu completamente o suporte a `clean_ruleset_interval`** (só existia até `openwrt-23.05:L91,L160`), induzindo o usuário a acreditar que a opção tem efeito.
  3. **L354-L386:** Lê apenas `upnp_lease_file` (IPv4); **nunca lê `upnp_lease_file6` (`/var/run/miniupnpd.leases6`)**, portanto pinholes IPv6 ativos ficam invisíveis no painel mesmo com `ipv6_pinholes: true`.
  4. **L370-L378:** Dentro do `while` de leases, faz até 2 `awk` + 1 `tr` + 1 `uci` **por lease** (N*4 forks). Com 30 leases UPnP ativos, gera ~120 forks por consulta.
  5. **L363:** `while IFS=':' read -r proto ext_port int_addr int_port expires desc` — se `desc` contiver `:`, o `read` com `desc` como última variável preserva corretamente o resto da linha, mas `awk -F:` na L361 assume `ext_port` na coluna `$2` (correto para formato `TCP:port:ip:intport:ts:desc` do `miniupnpd`).
- **Confronto com upstream:**
  - `openwrt/packages` `net/miniupnpd/files/miniupnpd.init` (`openwrt-24.10` e `master`, https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init): L156-L157 define `lease_file` e `lease_file6`; `clean_ruleset_interval` ausente em 24.10/master (presente apenas em `openwrt-23.05:L91,L160`, https://raw.githubusercontent.com/openwrt/packages/openwrt-23.05/net/miniupnpd/files/miniupnpd.init).
  - RFC 6887 (https://datatracker.ietf.org/doc/html/rfc6887) e `miniupnpd`: `enable_natpmp=yes` ativa tanto NAT-PMP (RFC 6886) quanto PCP (RFC 6887).
- **Sugestão (L5B-P2-103):** Incluir detecção de suporte a `clean_ruleset_interval` no `miniupnpd.init` (ou sinalizar no JSON) e ler `upnp_lease_file6` para exibir pinholes IPv6; evitar `awk` duplicado em `/tmp/dhcp.leases`:
  ```sh
  # Antes (system.sh:L370-L373)
  if [ -f /tmp/dhcp.leases ]; then
      mac="$(awk -v ip="$int_addr" '$3==ip {print toupper($2); exit}' /tmp/dhcp.leases)"
      dev_name="$(awk -v ip="$int_addr" '$3==ip && $4 != "*" {print $4; exit}' /tmp/dhcp.leases)"
  fi

  # Depois
  if [ -f /tmp/dhcp.leases ]; then
      set -- $(awk -v ip="$int_addr" '$3==ip {print toupper($2), ($4=="*"?"":$4); exit}' /tmp/dhcp.leases)
      mac="${1:-}"; dev_name="${2:-}"
  fi
  ```
  Impacto: reduz forks por lease pela metade e melhora visibilidade de pinholes IPv6.

### `upnp_save()` (`root/usr/lib/ark/modules/system.sh:L414-L511`) — Nota: B
- **O que faz e papel arquitetural:** Persiste configuração completa do `miniupnpd` em `/etc/config/upnpd`, registra o include `firewall.ark_upnp_resync` em `fw4` e ativa/reinicia ou desativa o daemon `miniupnpd`.
- **Contrato / forma correta de chamar:** `upnp_save <enabled> <enable_upnp> <enable_natpmp> <secure_mode> <use_stun> <stun_host> <clean_interval> <listen_port> [down_mbps] [up_mbps] [igdv1] [ipv6_pinholes]`. Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2053` via RPC `upnp-save`; UI em `src/modules/system.js:L1805-L1819` — os 12 parâmetros batem exatamente em ordem e tipo.
- **Auditoria de engenharia:**
  1. **L460 (Opção UCI morta em OpenWrt 24.10/25.12):** grava `upnpd.config.clean_ruleset_interval=$clean_interval`, mas `/etc/init.d/miniupnpd` em `openwrt-24.10` e `master` não lê nem emite `clean_ruleset_interval` em `/var/etc/miniupnpd.conf` (L5B-P1-103).
  2. **L459:** sobrescreve `upnpd.config.stun_port='3478'` incondicionalmente, apagando qualquer porta STUN customizada previamente configurada no UCI (mesmo `upnp_status_json:L280` lendo `upnpd.config.stun_port`).
  3. **L421/L458 (`stun_host`):** remove espaços/aspas/quebras de linha, mas não valida formato de hostname/IP (`case "$stun_host" in -*|*[!a-zA-Z0-9._-]*`). Como `miniupnpd.init:L147` faz `echo "ext_stun_host=$stun_host"` sem aspas para `/var/etc/miniupnpd.conf`, caracteres como `#` ou `=` corrompem o arquivo de configuração gerado.
  4. **L465:** sobrescreve `upnpd.config.external_iface='wan'` sempre que `network.wan.proto` existir, quebrando setups Multi-WAN ou com `external_iface`/`external_zone` customizada (upstream `upnpd.config:L10` comenta explicitamente `#by default, looked up dynamically from ubus`).
  5. **L471-L484 (Overflow de 32 bits em `miniupnpd`):** permite até `100000` Mbps (`down_kbs=12800000`). No `miniupnpd.init:L152` (`bitrate_down=$((download * 1024 * 8))`), `12800000 * 8192 = 104,857,600,000` excede `UINT32_MAX` (`4,294,967,295`, ~4095 Mbps) usado por `miniupnpd` (`unsigned int bitrate_down`) e `INT32_MAX` em shells 32-bit!
  6. **L504-L508 (Preservação de estado / AL-ARK-021):** ao desativar (`enabled=0`), para e desabilita `miniupnpd`, mas **não registra `user_disabled`** (`ark_set_feature_user_disabled upnp`), embora o ramo `enabled=1` chame `ark_clear_feature_user_disabled upnp` (L490).
  7. **L491:** usa `[ -f ... -o -f ... ]` (SC2166 — operador `-o` obsoleto em POSIX `test`).
- **Confronto com upstream:**
  - `openwrt/packages` `net/miniupnpd/files/miniupnpd.init` (`master`: https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init L137-L154, L174-L181; `openwrt-24.10`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init).
  - `openwrt/packages` `net/miniupnpd/files/upnpd.config` (`master`: https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/upnpd.config).
  - `openwrt/firewall4` `fw4.uc:L3506-L3526` (https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc): confirma `type='script'`, `fw4_compatible='1'`, `reload='1'` para includes de script no `fw4`.
- **Sugestão (L5B-P1-103):** Validar `stun_host`, respeitar `stun_port`/`external_iface` customizados, limitar `down_mbps`/`up_mbps` a `4000` (seguro contra overflow 32-bit em `bitrate_down`/`bitrate_up`) e preservar `user_disabled` ao desativar:
  ```sh
  # Antes (system.sh:L421, L458-L466, L471)
  stun_host="$(printf '%s' "${6:-stun.cloudflare.com}" | tr -d ' ,;\t\r\n"'\''')"
  ...
  uci -q set "upnpd.config.stun_host=$stun_host"
  uci -q set upnpd.config.stun_port='3478'
  ...
  if [ -n "$wan_p" ] && [ "$wan_p" != "none" ] && [ "$wan_p" != "dhcpv6" ]; then
      uci -q set upnpd.config.external_iface='wan'
  fi
  if [ "$down_mbps" -ge 1 ] 2>/dev/null && [ "$down_mbps" -le 100000 ] 2>/dev/null; then

  # Depois
  case "$stun_host" in ''|-*|*[!a-zA-Z0-9._-]*) stun_host="stun.cloudflare.com" ;; esac
  uci -q set "upnpd.config.stun_host=$stun_host"
  [ -n "$(uci -q get upnpd.config.stun_port || true)" ] || uci -q set upnpd.config.stun_port='3478'
  if [ -z "$(uci -q get upnpd.config.external_iface || true)" ] && [ -z "$(uci -q get upnpd.config.external_zone || true)" ]; then
      [ -n "$wan_p" ] && [ "$wan_p" != "none" ] && [ "$wan_p" != "dhcpv6" ] && uci -q set upnpd.config.external_iface='wan'
  fi
  if [ "$down_mbps" -ge 1 ] 2>/dev/null && [ "$down_mbps" -le 4000 ] 2>/dev/null; then
  ```
  Impacto: evita corrupção de `miniupnpd.conf`, evita overflow de `bitrate_down`/`bitrate_up` em routers 32-bit/miniupnpd e respeita Multi-WAN.

### `upnp_delete_lease()` (`root/usr/lib/ark/modules/system.sh:L513-L532`) — Nota: B
- **O que faz e papel arquitetural:** Remove uma entrada específica (`proto` + `ext_port`) dos arquivos de lease do `miniupnpd` e reinicia o serviço para sincronizar o firewall.
- **Contrato / forma correta de chamar:** `upnp_delete_lease <TCP|UDP> <port>`. Sob `ark_mutation.lock`. Saída `ok`; `exit 2` se protocolo/porta inválidos.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2057` via RPC `upnp-delete-lease`; UI em `src/modules/system.js:L1846` (`['upnp-delete-lease', String(proto), String(extPort)]`).
- **Auditoria de engenharia:**
  1. **L518:** Valida apenas dígitos (`*[!0-9]*`), não valida intervalo `1..65535`.
  2. **L520:** Se `upnpd.config.upnp_lease_file` for `/var/run/miniupnpd.leases`, o loop reescreve o mesmo arquivo duas vezes.
  3. **L520-L530:** Se `miniupnpd` NÃO estiver rodando, remove do arquivo mas não limpa regras residuais no kernel; e se estiver rodando, reinicia o daemon inteiro (derrubando temporariamente todos os outros mapeamentos UPnP e alterando `bootid`/`configid`), além de ignorar `upnp_lease_file6`.
  4. **L517-L518:** usa `exit 2` em vez de `return 2`.
- **Confronto com upstream:** `miniupnpd.init:L205-L216` (`openwrt/packages` `master`, https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init) executa flush das chains `upnp_forward`/`upnp_prerouting`/`upnp_postrouting` no `stop_service()` durante `restart`, então o restart de fato remove a regra do kernel enquanto o daemon estiver ativo.
- **Sugestão (L5B-P2-104):** Validar `1 <= target_port <= 65535`, deduplicar `lease_file` e usar `return 2`:
  ```sh
  # Antes (system.sh:L517-L518)
  case "$target_proto" in TCP|UDP) ;; *) echo "Protocolo inválido" >&2; exit 2 ;; esac
  case "$target_port" in ''|*[!0-9]*) echo "Porta inválida" >&2; exit 2 ;; esac

  # Depois
  case "$target_proto" in TCP|UDP) ;; *) echo "Protocolo inválido" >&2; return 2 ;; esac
  case "$target_port" in ''|*[!0-9]*) echo "Porta inválida" >&2; return 2 ;; esac
  if [ "$target_port" -lt 1 ] || [ "$target_port" -gt 65535 ]; then
      echo "Porta fora do intervalo (1-65535)" >&2; return 2
  fi
  ```
  Impacto: rejeita portas fora da faixa válida e evita encerramento abrupto do chamador.

### `upnp_clear_leases()` (`root/usr/lib/ark/modules/system.sh:L534-L552`) — Nota: B
- **O que faz e papel arquitetural:** Zera arquivos de lease UPnP, executa flush das chains UPnP no `fw4`/`fw3` e reinicia o `miniupnpd` se em execução.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`is_fw4`, `is_fw3`). Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2060` via RPC `upnp-clear-leases`; UI em `src/modules/system.js:L1855`.
- **Auditoria de engenharia:**
  1. **L536:** Zera `upnp_lease_file`, `/var/run/miniupnpd.leases` e `/tmp/upnp.leases`, mas **esquece `upnp_lease_file6` (`/var/run/miniupnpd.leases6`)**.
  2. **L540-L546 (Flush incompleto das chains UPnP):** em `fw4` faz flush apenas de `upnp_prerouting` e `upnp_forward`, **omitindo `upnp_postrouting`** (NAT reflection / SNAT hairpinning criado pelo `miniupnpd`). Em `fw3` omite `iptables -t nat -F MINIUPNPD-POSTROUTING` e `ip6tables -t filter -F MINIUPNPD` (pinholes IPv6). Quando `miniupnpd` já está parado, essas regras permanecem órfãs no kernel!
- **Confronto com upstream:** `openwrt/packages` `net/miniupnpd/files/miniupnpd.init:L205-L216` (`master` e `openwrt-24.10`, https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init) limpa explicitamente `upnp_forward`, `upnp_prerouting` **e `upnp_postrouting`** (fw4) e `MINIUPNPD`, `MINIUPNPD-POSTROUTING`, `filter MINIUPNPD` e `ip6tables filter MINIUPNPD` (fw3).
- **Sugestão (L5B-P1-104):** Alinhar o flush e a limpeza de leases ao `stop_service()` upstream do `miniupnpd`:
  ```sh
  # Antes (system.sh:L536-L546)
  for lease_file in "$(uci -q get upnpd.config.upnp_lease_file || printf '/var/run/miniupnpd.leases')" /var/run/miniupnpd.leases /tmp/upnp.leases; do
      [ -f "$lease_file" ] && : > "$lease_file" 2>/dev/null || true
  done
  if is_fw4; then
      nft flush chain inet fw4 upnp_prerouting >/dev/null 2>&1 || true
      nft flush chain inet fw4 upnp_forward >/dev/null 2>&1 || true
  elif is_fw3; then
      iptables -t nat -F MINIUPNPD >/dev/null 2>&1 || true
      iptables -F MINIUPNPD >/dev/null 2>&1 || true
  fi

  # Depois
  for lease_file in "$(uci -q get upnpd.config.upnp_lease_file || printf '/var/run/miniupnpd.leases')" "$(uci -q get upnpd.config.upnp_lease_file6 || printf '/var/run/miniupnpd.leases6')" /var/run/miniupnpd.leases /var/run/miniupnpd.leases6 /tmp/upnp.leases; do
      [ -f "$lease_file" ] && : > "$lease_file" 2>/dev/null || true
  done
  if is_fw4; then
      nft flush chain inet fw4 upnp_prerouting >/dev/null 2>&1 || true
      nft flush chain inet fw4 upnp_forward >/dev/null 2>&1 || true
      nft flush chain inet fw4 upnp_postrouting >/dev/null 2>&1 || true
  elif is_fw3; then
      iptables -t nat -F MINIUPNPD >/dev/null 2>&1 || true
      iptables -t nat -F MINIUPNPD-POSTROUTING >/dev/null 2>&1 || true
      iptables -t filter -F MINIUPNPD >/dev/null 2>&1 || true
      command -v ip6tables >/dev/null 2>&1 && ip6tables -t filter -F MINIUPNPD >/dev/null 2>&1 || true
  fi
  ```
  Impacto: impede permanência de regras SNAT/hairpin e pinholes IPv6 órfãos após limpar leases.

### `nat_status_json()` (`root/usr/lib/ark/modules/system.sh:L554-L627`) — Nota: A
- **O que faz e papel arquitetural:** Consome os pares `KEY=VAL` de `ark_nat_detect_capabilities()` (`common.sh:L1256`) e formata o relatório JSON de topologia NAT (engine, Full Cone, EIM, UPnP, DMZ, offload, WAN IP/scope e lista de alertas).
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`ark_nat_detect_capabilities`, `json_escape`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2067` via RPC `nat-status`; UI em `src/modules/system.js:L1111`.
- **Auditoria de engenharia:** POSIX `ash` limpo, todas as variáveis `local`, usa `json_escape` para strings e gera booleans literais `true`/`false`. Único detalhe menor: na L610 `"fw4_fullcone_mode":%s` interpola `$fw4_fc_mode` sem guarda numérica (`case "$fw4_fc_mode" in ''|*[!0-9]*) fw4_fc_mode=0 ;; esac`).
- **Confronto com upstream:** Alinhado com `firewall4` (`fullcone` em forks como ImmortalWrt vs stock OpenWrt sem `nft_fullcone`) e detecção de conflito entre `flow_offloading` e NAT/QoS.
- **Sugestão (L5B-P2-105):** Validar `$fw4_fc_mode` como inteiro antes do `printf` (L605/L610).
  ```sh
  # Antes (system.sh:L610)
  "$fw4_fc_mode" \

  # Depois
  case "$fw4_fc_mode" in ''|*[!0-9]*) fw4_fc_mode=0 ;; esac
  "$fw4_fc_mode" \
  ```
  Impacto: garante JSON válido mesmo se `ark_nat_detect_capabilities` retornar `FW4_FC_MODE=` vazio.

### `nat_fullcone_set()` (`root/usr/lib/ark/modules/system.sh:L629-L732`) — Nota: B
- **O que faz e papel arquitetural:** Configura o modo Full Cone NAT (`0`=desligado, `1`=Full Cone, `2`=Full Cone compatível/restrito) suportando `fw4` com `kmod-nft-fullcone`, `einat-ebpf` ou `fw3` com `xt_FULLCONENAT`, capturando estado anterior em `saved_fullcone`/`saved_einat_enabled`.
- **Contrato / forma correta de chamar:** `nat_fullcone_set <0|1|2>`. Exige `common.sh` (`is_fw4`, `is_fw3`, `ark_has_fw4_fullcone_support`, `ark_has_einat_ebpf`, `ark_has_fw3_fullcone_support`, `ark_fw4_reload_preserving_upnp`, `firewall_wan_zone_section`). Sob `ark_mutation.lock`. Saída `ok`; `exit 2` se inválido/não suportado.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2071` via RPC `nat-fullcone-set`; UI em `src/modules/system.js:L1206` (`['nat-fullcone-set', String(modeVal)]`).
- **Auditoria de engenharia:**
  1. **L650-L656 e L721-L725 (Preservação de estado correta na maioria dos casos, porém incompleta no ramo `einat`):** captura `saved_fullcone` / `saved_einat_enabled` com `__unset__`. Contudo, no ramo `einat-ebpf` (L676-L678), ao desativar (`mode=0`), grava `einat.global.enabled=0` em vez de restaurar `saved_einat_enabled` (se era `__unset__`, deveria deletar) e não limpa a seção se criada.
  2. **L654:** No ramo `fw4`, se `saved_fc` era `"1"` (usuário já tinha fullcone antes do ARK) e chama `mode=0`, grava `'0'` (correto para ação explícita de desligar).
  3. **L636,L667,L701,L707,L711,L714:** usa `exit 2` em vez de `return 2` dentro de função carregada por `source`.
  4. **L640,L660-L661:** usa `uci` sem `-c "$ARK_ROOT/etc/config"`, embora a L669/L683 tente respeitar `ARK_ROOT` — inconsistência em ambiente sandbox de testes.
- **Confronto com upstream:** `openwrt/firewall4` oficial (`master`, `openwrt-24.10`, `openwrt-25.12`: https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc) **não possui** opção `fullcone` (a verificação prévia via `ark_has_fw4_fullcone_support` está correta e evita aplicar opção inexistente em OpenWrt oficial, onde a mensagem de erro na L700 é tecnicamente acurada).
- **Sugestão (L5B-P2-106):** Trocar `exit 2` por `return 2` e tratar `saved_einat_enabled="__unset__"` no desarme do `einat`:
  ```sh
  # Antes (system.sh:L676-L678)
  uci -q set einat.global=einat
  uci -q set "einat.global.enabled=$mode"
  uci commit einat 2>/dev/null || true

  # Depois
  uci -q set einat.global=einat
  if [ "$mode" = "0" ] && [ "$saved_fc" = "__unset__" ]; then
      uci -q delete einat.global.enabled >/dev/null 2>&1 || true
  else
      uci -q set "einat.global.enabled=$mode"
  fi
  uci commit einat 2>/dev/null || true
  ```
  Impacto: aderência estrita à preservação de estado e segurança ao chamar `nat_fullcone_set` em subshells/testes.

### `nat_stun_probe_json()` (`root/usr/lib/ark/modules/system.sh:L734-L1004`) — Nota: B
- **O que faz e papel arquitetural:** Executa sonda STUN UDP contra o servidor configurado e um servidor secundário (Google STUN) usando, em cascata, `stunclient`, `ucode` (`socket.so`), `python3` ou fallback passivo via `logread`/topologia WAN, retornando IP externo, porta mapeada e classificação `mapping_behavior`.
- **Contrato / forma correta de chamar:** `nat_stun_probe_json [stun_host] [stun_port=3478]`. Lê `ARK_ROOT`. Exige `common.sh` (`ark_wan_ipv4_get`, `ark_classify_ipv4_scope`, `json_escape`). Read-only (`nat-stun-probe` em `ark_is_readonly_action`). Saída JSON em stdout; `exit 2` em entrada inválida.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2075` via RPC `nat-stun-probe`; UI em `src/modules/system.js:L1219` (`['nat-stun-probe']`).
- **Sub-fichas das funções embutidas:**
  - `pack_be16(n)` (`system.sh:L798`, ucode): serializa inteiro 16-bit big-endian via `chr()` — correto.
  - `pack_be32(n)` (`system.sh:L799`, ucode): serializa inteiro 32-bit big-endian via `chr()` — correto.
  - `u16(s, o)` (`system.sh:L800`, ucode): lê uint16 big-endian em offset `o` — vulnerável a `ord()` retornando `null` se não houver checagem de limites prévia no chamador.
  - `rand_tid(seed)` (`system.sh:L802-L812`, ucode): lê 12 bytes de `/dev/urandom` com fallback determinístico `(i+1)*41+seed` — aceitável para Transaction ID efêmero de diagnóstico.
  - `probe_one(s, h, p, seed)` (`system.sh:L814-L842`, ucode): envia Binding Request RFC 5389 (`0x0001`, magic `0x2112a442`) e analisa `0x0020` (`XOR-MAPPED-ADDRESS`) / `0x0001` (`MAPPED-ADDRESS`). **Defeitos:** (a) L822 não valida o Magic Cookie (`bytes 4..7 == 0x2112a442`) na resposta, diferentemente do ramo Python L907; (b) L829-L838 não verifica `pos + 4 + alen <= end` (se um pacote UDP truncado declarar `alen=8` perto do fim, `ord(msg, pos+11)` retorna `null` e `null ^ magic[3]` gera IP corrompido silenciosamente); (c) se chegar um pacote espúrio (ou resposta atrasada de `r1`) no socket UDP reutilizado, `recv()` lê um único pacote e retorna `null` sem descartar datagramas de `tid` diferente.
  - `parse_stun(data, tid)` (`system.sh:L903-L927`, Python): valida cabeçalho 20B, `mtype==0x0101`, `magic==0x2112A442`, `rtid==tid`, checa `len(val) >= 8` (seguro contra truncamento) e respeita padding de 4 bytes RFC 5389 — correto.
  - `probe_one(sock, target_host, target_port)` (`system.sh:L929-L938`, Python): respeita **AL-ARK-018** passando `target_host.encode("ascii")` em `socket.getaddrinfo()` para funcionar em `python3-light` sem `encodings.idna` — excelente!
- **Auditoria de engenharia:**
  1. **Classificação enganosa de NAT Behavior (`system.sh:L865` e `L968`, L5B-P1-105):**
     `mapping = (r1 && r2) ? ((r1.port == r2.port) ? "EIM" : "EDM_SYMMETRIC") : "SINGLE_SERVER"`.
     - Primeiro: compara apenas `r1.port == r2.port`, **ignorando `r1.ip == r2.ip`**! Em CGNAT multi-IP com preservação de porta, `r1.ip != r2.ip` ainda é mapeamento dependente de endpoint (EDM), mas é classificado falsamente como `EIM`.
     - Segundo (mecanismo de rede / RFC 5780 §4.3): a sonda roda **no próprio roteador** usando o mesmo socket UDP `s`. Quando o roteador possui IP público na WAN (`behind_upstream_nat: false`), **não existe NAT no caminho** — `r1.port == r2.port` é trivialmente verdadeiro pois ambos saem da mesma porta efêmera local do roteador! Isso mede apenas eventual NAT *upstream* (CGNAT/ONT), nunca o comportamento NAT LAN→WAN do próprio roteador.
  2. **L773-L776 (JSON inválido potencial no ramo `stunclient`):** `${ext_port:-0}` é interpolado sem aspas e sem sanitização numérica (`case "$ext_port" in ''|*[!0-9]*) ext_port=0 ;; esac`).
  3. **L1000:** `[ "$wan_scope" = "cgnat" -o "$wan_scope" = "private" ]` usa `-o` (SC2166).
- **Confronto com upstream:**
  - RFC 5389 §6 e §15.2 (https://datatracker.ietf.org/doc/html/rfc5389): cabeçalho 20 bytes exige verificação do Magic Cookie `0x2112A442` e checagem de limites TLV com alinhamento de 32 bits.
  - RFC 5780 §4.3 (https://datatracker.ietf.org/doc/html/rfc5780): NAT Mapping Behavior (EIM vs ADM/APDM) exige igualdade de **(IP mapeado, porta mapeada)** vistos de um cliente atrás do NAT sob teste.
- **Sugestão (L5B-P1-105):** Validar magic cookie e `pos + 4 + alen <= end` no ucode, exigir `r1.ip == r2.ip && r1.port == r2.port`, e distinguir `"DIRECT_PUBLIC"` quando `!behind` (sem NAT upstream):
  ```js
  // Antes (system.sh:L822, L829, L865)
  if (u16(msg, 0) != 0x0101 || substr(msg, 8, 12) != tid) return null;
  ...
  if (alen >= 8 && (atype == 0x0020 || atype == 0x0001) && ord(msg, pos + 5) == 1) {
  ...
  let mapping = (r1 && r2) ? ((r1.port == r2.port) ? "EIM" : "EDM_SYMMETRIC") : "SINGLE_SERVER";

  // Depois
  if (u16(msg, 0) != 0x0101 || substr(msg, 4, 4) != pack_be32(0x2112a442) || substr(msg, 8, 12) != tid) return null;
  ...
  if (alen >= 8 && pos + 4 + alen <= end && (atype == 0x0020 || atype == 0x0001) && ord(msg, pos + 5) == 1) {
  ...
  let behind = (wan_ip != "" && pri.ip != "" && pri.ip != wan_ip) ? true : false;
  let mapping = !behind ? "DIRECT_NO_UPSTREAM_NAT" : ((r1 && r2) ? ((r1.ip == r2.ip && r1.port == r2.port) ? "EIM" : "EDM_SYMMETRIC") : "SINGLE_SERVER");
  ```
  Impacto: elimina falsos positivos de EIM em CGNAT multi-IP e pacote truncado em `ucode`, além de evitar falsa impressão de teste NAT local quando a WAN é pública.

### `dns_turbo_status_json()` (`root/usr/lib/ark/modules/system.sh:L1006-L1074`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o estado JSON do DNS Turbo (`allservers`, lista filtrada de servidores, `filter_aaaa`, `dhcp_fallback`, bloqueador ativo, DoH instalado/ativo, `cachesize` e RAM total).
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`detect_dns_blocker`, `ark_has_doh_proxy`, `json_escape`) e `validation.sh` (`valid_ip`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2085` via RPC `dns-turbo-status`; `dns_turbo_doh_toggle()` em `system.sh:L1263`; UI em `src/modules/doctor_perf.js:L93`.
- **Auditoria de engenharia:**
  1. **L1069, L1072:** `cachesize` é interpolado sem aspas no JSON (`"cachesize":%s`) sem guarda `case "$cachesize" in ''|*[!0-9]*) cachesize=150 ;; esac`.
  2. **L1065:** Verifica `127\.0\.0\.1#5053` para `doh_active`, ignorando porta secundária `#5054` caso configurada pelo `https-dns-proxy` (embora `#5053` seja a primária padrão).
  3. Duplica a lógica de sanitização de `servers` de `system_perf_status_raw` (L81-L109).
- **Confronto com upstream:** `dnsmasq.init` (`openwrt-24.10`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init L1015-L1029) confirma chaves UCI `allservers`, `filter_aaaa`, `cachesize`, `server`.
- **Sugestão (L5B-P2-107):** Validar `$cachesize` como inteiro antes do `printf` na L1072:
  ```sh
  # Antes (system.sh:L1069)
  cachesize="$(uci -q get dhcp.@dnsmasq[0].cachesize || echo 150)"

  # Depois
  cachesize="$(uci -q get dhcp.@dnsmasq[0].cachesize || echo 150)"
  case "$cachesize" in ''|*[!0-9]*) cachesize=150 ;; esac
  ```
  Impacto: garante JSON válido caso `cachesize` no UCI esteja corrompido.

### `dns_turbo_save()` (`root/usr/lib/ark/modules/system.sh:L1076-L1217`) — Nota: D
- **O que faz e papel arquitetural:** Salva servidores DNS upstream, `allservers`, fallback DHCP, `cachesize`, `use-stale-cache`, integra com AdGuard Home / `https-dns-proxy` (DoH), sincroniza DNS LAN IPv4/IPv6 e reinicia `dnsmasq`.
- **Contrato / forma correta de chamar:** `dns_turbo_save <allservers> <dns1> <dns2> <dns3> <dns4> [fallback=0] [cache_sz]`. Requer `common.sh`, `validation.sh` (`valid_ip`), carrega sob demanda `network.sh` (`apply_lan_dhcp_dns`) e `network_ipv6_mwan.sh` (`ark_sync_lan_ipv6_dns`). Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2090` via RPC `dns-turbo-save`; `dns_turbo_doh_toggle()` em `system.sh:L1262`; UI em `src/modules/doctor_perf.js:L508` (`['dns-turbo-save', alls, s1, s2, '', '', '0', String(selectedCache)]` — argumentos batem).
- **Auditoria de engenharia:**
  1. **P0 — APAGÃO TOTAL DE DNS NA LAN (`system.sh:L1131-L1165`, L5B-P0-101):**
     Na L1131, a função executa `uci -q delete dhcp.@dnsmasq[0].server` (apagando TODOS os servidores upstream do `dnsmasq`). Em seguida:
     - L1134 trata `if [ "$blocker_name" = "AdGuard Home" ]` (re-adiciona `127.0.0.1#5335` ou `$valid_servers`);
     - **L1154-L1155:** `elif [ -n "$blocker_name" ]; then uci -q set dhcp.@dnsmasq[0].noresolv='1'` — **NÃO RE-ADICIONA NENHUM `dhcp.@dnsmasq[0].server`!**
     Verificado em `common.sh:L871-L921`: `detect_dns_blocker()` retorna `"Bloqueador em Nuvem"`, `"Adblock Fast"`, `"Adblock"` ou `"Pi-hole"`! Tanto `adblock` quanto `adblock-fast` no OpenWrt funcionam como blocklists no próprio `dnsmasq` (dependem dos upstreams do `dnsmasq`) e `"Bloqueador em Nuvem"` depende exclusivamente de `dhcp.@dnsmasq[0].server` (ex.: `1.1.1.2`, `94.140.14.14`). Resultado: ao salvar DNS Turbo enquanto qualquer um desses bloqueadores estiver ativo, o `dnsmasq` reinicia com `noresolv=1` e **zero servidores upstream**, derrubando 100% da resolução DNS da rede inteira (`REFUSED`/`SERVFAIL`)!
  2. **L1203-L1205 (Sobrescrita destrutiva de `extraconftext`, L5B-P1-106):** `uci -q set "dhcp.@dnsmasq[0].extraconftext=use-stale-cache=3600"` **apaga qualquer outra diretiva customizada** que o usuário tivesse em `dhcp.@dnsmasq[0].extraconftext` (diferente de `99-ark-router-dhcp-sanitize:L122-L127`, que preserva e anexa).
  3. **L1077, L1092:** variável `ip` não declarada `local` (vaza para o escopo global).
  4. **L1103-L1104:** usa `/etc/config/equipe_perf` hardcoded sem respeitar `ARK_ROOT`.
  5. **L1125:** `for s in $(uci -q get dhcp.@dnsmasq[0].server)` — se alguma entrada contiver glob (`*`), word-splitting expande pathname (risco baixo para IPs/domínios, mas má prática POSIX sem `set -f`).
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/network/services/dnsmasq/files/dnsmasq.init` (`openwrt-24.10`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init L1015-L1029, L1183-L1184): `noresolv='1'` passa `--no-resolv` ao `dnsmasq`, fazendo-o ignorar `/tmp/resolv.conf.auto`; sem `server`, não existe upstream. `extraconftext` é escrito integralmente em `$dnsmasqconfdir/$EXTRACONFFILE`.
  - `dnsmasq` manpage (https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html) e RFC 8767 (https://datatracker.ietf.org/doc/html/rfc8767): `--use-stale-cache=3600` (dnsmasq >= 2.89) e `--dns-forward-max` (`dnsforwardmax` no UCI).
- **Sugestão (L5B-P0-101 e L5B-P1-106):** Re-adicionar `$valid_servers` também no ramo `elif [ -n "$blocker_name" ]` (exceto se o bloqueador for um resolver local separado com porta própria, como Pi-hole), declarar `local ip` e preservar `extraconftext` existente:
  ```sh
  # Antes (system.sh:L1154-L1155, L1203-L1205)
  elif [ -n "$blocker_name" ]; then
      uci -q set dhcp.@dnsmasq[0].noresolv='1'
  ...
  if [ -z "${ARK_ROOT:-}" ] && dnsmasq --help 2>&1 | grep -q 'use-stale-cache'; then
      uci -q set "dhcp.@dnsmasq[0].extraconftext=use-stale-cache=3600"
  fi

  # Depois
  elif [ -n "$blocker_name" ]; then
      for ip in $valid_servers; do
          uci -q add_list "dhcp.@dnsmasq[0].server=$ip"
      done
      uci -q set dhcp.@dnsmasq[0].noresolv='1'
  ...
  if [ -z "${ARK_ROOT:-}" ] && dnsmasq --help 2>&1 | grep -q 'use-stale-cache'; then
      local cur_extra
      cur_extra="$(uci -q get dhcp.@dnsmasq[0].extraconftext || true)"
      if ! printf '%s' "$cur_extra" | grep -q 'use-stale-cache'; then
          if [ -n "$cur_extra" ]; then
              uci -q set "dhcp.@dnsmasq[0].extraconftext=${cur_extra}
  use-stale-cache=3600"
          else
              uci -q set "dhcp.@dnsmasq[0].extraconftext=use-stale-cache=3600"
          fi
      fi
  fi
  ```
  Impacto: elimina queda total de DNS na LAN quando `adblock`, `adblock-fast` ou Bloqueador em Nuvem está ativo, e preserva configurações customizadas do usuário no `dnsmasq`.

### `dns_turbo_doh_toggle()` (`root/usr/lib/ark/modules/system.sh:L1219-L1264`) — Nota: B
- **O que faz e papel arquitetural:** Instala sob demanda `https-dns-proxy` via `apk`/`opkg`, persiste `equipe_perf.settings.dns_doh_enabled`, re-executa `dns_turbo_save()` com os servidores salvos/padrão e retorna `dns_turbo_status_json()`.
- **Contrato / forma correta de chamar:** `dns_turbo_doh_toggle <1|true|on|install|0|false|off>`. Exige `common.sh` (`ark_has_doh_proxy`) e `dns_turbo_save`/`dns_turbo_status_json`. Sob `ark_mutation.lock`. Saída JSON de status; exit code `1` se falhar instalação.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2095` via RPC `dns-turbo-doh`; UI em `src/modules/doctor_perf.js:L390` (`['dns-turbo-doh', enableVal]`).
- **Auditoria de engenharia:**
  1. **L1224-L1228:** Chama `apk update` / `apk add https-dns-proxy` e `opkg update` / `opkg install https-dns-proxy` **de forma síncrona sem timeout** dentro de uma chamada RPC segurando `ark_mutation.lock`! Se a WAN estiver lenta ou o mirror travar, trava o mutex global de mutações e estoura o timeout HTTP do uhttpd/LuCI.
  2. **L1235-L1236:** ignora `ARK_ROOT` ao tocar `/etc/config/equipe_perf`.
  3. **L1256-L1262:** ao reaplicar `dns_turbo_save`, se `servers` tiver mais de 4 entradas, descarta silenciosamente a 5ª em diante (compatível com os 4 slots de `dns_turbo_save`).
  4. **L1262:** descarta stdout de `dns_turbo_save`, mas se `dns_turbo_save` falhar não verifica o código de retorno antes de imprimir `dns_turbo_status_json`.
- **Confronto com upstream:** `apk add` / `opkg install` respeita a dualidade `25.12`/`<=24.10` da governança; `https-dns-proxy` no OpenWrt escuta em `127.0.0.1#5053`/`5054`.
- **Sugestão (L5B-P2-108):** Usar `ark_run_limited` (já presente em `common.sh`) com timeout de 60–90s nos comandos `apk`/`opkg` para impedir deadlock no mutex global:
  ```sh
  # Antes (system.sh:L1225-L1227)
  apk add https-dns-proxy >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add https-dns-proxy >/dev/null 2>&1; } || true

  # Depois
  ark_run_limited 90 apk add https-dns-proxy >/dev/null 2>&1 || { ark_run_limited 60 apk update >/dev/null 2>&1 || true; ark_run_limited 90 apk add https-dns-proxy >/dev/null 2>&1; } || true
  ```
  Impacto: evita retenção indefinida de `ark_mutation.lock` se o repositório estiver inacessível.

### `_ark_dns_now_ms()` (`root/usr/lib/ark/modules/system.sh:L1266-L1275`) — Nota: S
- **O que faz e papel arquitetural:** Helper interno que retorna timestamp monotônico em milissegundos usando `ucode` `clock(true)` (preferencial), `/proc/uptime` via `awk` ou `date +%s` multiplicado por 1000.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`. Saída inteira em ms no stdout; exit code `0`.
- **Chamadores reais e ordem:** `_ark_dns_probe_single()` em `system.sh:L1302,L1309`.
- **Auditoria de engenharia:** POSIX `ash` limpo, sem bashisms, zero efeitos colaterais, fallback em 3 camadas bem ordenado e seguro em sandbox (`[ -z "${ARK_ROOT:-}" ]`).
- **Confronto com upstream:** `ucode` `clock(true)` retorna `[sec, nsec]` do relógio monotônico (`CLOCK_MONOTONIC`, https://ucode.mein.io/); `/proc/uptime` tem resolução de 10ms em todos os kernels Linux 4.x–6.12.

### `_ark_dns_probe_single()` (`root/usr/lib/ark/modules/system.sh:L1277-L1318`) — Nota: B
- **O que faz e papel arquitetural:** Mede a latência real de resolução DNS (`A`) de um domínio contra um servidor IP específico via `ucode` + `popen("nslookup ...")` ou fallback shell com `_ark_dns_now_ms()`.
- **Contrato / forma correta de chamar:** `_ark_dns_probe_single <domain> <ip>`. Lê `ARK_ROOT`. Saída `1|<ms>` ou `0|0` em stdout; exit code `0`.
- **Chamadores reais e ordem:** `dns_turbo_benchmark_json()` em `system.sh:L1369`.
- **Auditoria de engenharia:**
  1. **L1287 (injeção de opção via hífen inicial):** `match(dom, /^[A-Za-z0-9.-]+$/)` permite `$domain` começando com `-` (ex.: `ARK_DNS_BENCHMARK_DOMAIN="-port=..."`), que é interpolado sem `--` na linha de comando do `popen()` (L1289), passando flags arbitrárias para `nslookup`.
  2. **L1288-L1289 e L1304-L1308:** No OpenWrt stock (`package/utils/busybox/Config-defaults.in`), `CONFIG_BUSYBOX_DEFAULT_TIMEOUT` é `n`, portanto `timeout` normalmente não existe; o fallback usa `nslookup -type=a -timeout=2`. Porém, em `BusyBox` antigo/sem patch `nslookup_lede` (ou se o servidor não responder), o comando `nslookup` pode tentar múltiplas retentativas (padrão 2×2s = 4s).
  3. **L1297:** `length(match(out, /^Address/gm) || []) >= 2` — correto para distinguir `Address 1:` do servidor vs `Address:` da resposta no output do `nslookup` OpenWrt.
- **Confronto com upstream:** `openwrt/openwrt` `package/utils/busybox/Config-defaults.in` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in): confirma `CONFIG_BUSYBOX_DEFAULT_TIMEOUT` default `n`.
- **Sugestão (L5B-P2-109):** Rejeitar hífen inicial na regex de `dom` (`^[A-Za-z0-9][A-Za-z0-9.-]*$`):
  ```js
  // Antes (system.sh:L1287)
  if (!match(dom, /^[A-Za-z0-9.-]+$/) || !match(ip, /^[0-9a-fA-F:.]+$/)) exit(1);

  // Depois
  if (!match(dom, /^[A-Za-z0-9][A-Za-z0-9.-]*$/) || !match(ip, /^[0-9a-fA-F:.]+$/)) exit(1);
  ```
  Impacto: impede argument injection de flags ao `nslookup` caso `ARK_DNS_BENCHMARK_DOMAIN` seja influenciado externamente.

### `dns_turbo_benchmark_json()` (`root/usr/lib/ark/modules/system.sh:L1320-L1412`) — Nota: B
- **O que faz e papel arquitetural:** Executa benchmark de latência DNS contra lista customizada ou 5 provedores padrão + DNS do ISP detectado em `resolv.conf.auto`, ordena por menor latência e retorna JSON com resultados e top-2 recomendados.
- **Contrato / forma correta de chamar:** `dns_turbo_benchmark_json [ip1 ip2 ...]`. Lê `ARK_DNS_BENCHMARK_DOMAIN` e `ARK_ROOT`. Exige `common.sh` (`json_escape`), `validation.sh` (`valid_ip`) e `_ark_dns_probe_single()`. Read-only (`dns-turbo-benchmark` em `ark_is_readonly_action`). Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2099` via RPC `dns-turbo-benchmark`; UI em `src/modules/doctor_perf.js:L277,L340`. Nota: `docs/CODE_MAP.md:L45` listava como mutação, mas `common.sh:L3465` já inclui `dns-turbo-benchmark` em `ark_is_readonly_action` (correto).
- **Auditoria de engenharia:**
  1. **L1322, L1365:** `tmp_res="/tmp/ark-dns-bench.$$"` usa nome previsível em `/tmp` sem `mktemp` e sem `trap` de limpeza caso o processo seja morto por timeout HTTP (deixando arquivo órfão em `/tmp`). Em OpenWrt `10-default.conf:L9` ativa `fs.protected_symlinks=1`, mitigando symlink attack, mas `mktemp` é mais limpo.
  2. **L1366-L1379:** Sonda todos os candidatos **sequencialmente** — com 6 servidores inalcançáveis (WAN offline) e timeout de 2–4s cada, bloqueia a resposta RPC por 12–24s (paralelizar com subshells em background reduziria o pior caso para ~2–4s).
  3. **L1328-L1333:** Se o usuário passar IPs inválidos como argumentos, `$candidates` fica vazio e faz fallback silencioso para os 5 provedores padrão em vez de retornar erro ou lista vazia.
- **Confronto com upstream:** `/tmp/resolv.conf.d/resolv.conf.auto` (OpenWrt 21.02+, criado por `/etc/init.d/boot:L35-L37`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot) e `/tmp/resolv.conf.auto` (legado 19.07) — compatibilidade de versões correta.
- **Sugestão (L5B-P2-110):** Usar `mktemp /tmp/ark-dns-bench.XXXXXX` (com fallback `$$`) e sondar os candidatos em paralelo com `wait`:
  ```sh
  # Antes (system.sh:L1322, L1366-L1379)
  local tmp_res="/tmp/ark-dns-bench.$$"
  ...
  for entry in $candidates; do
      out="$(_ark_dns_probe_single "$domain" "$ip")"
      ...
  done

  # Depois
  local tmp_res
  tmp_res="$(mktemp /tmp/ark-dns-bench.XXXXXX 2>/dev/null || echo "/tmp/ark-dns-bench.$$")"
  for entry in $candidates; do
      (
          name="${entry%%|*}"; ip="${entry#*|}"
          out="$(_ark_dns_probe_single "$domain" "$ip")"
          ok="${out%%|*}"; ms="${out#*|}"
          if [ "$ok" = "1" ]; then
              case "$ms" in ''|*[!0-9]*) ms=1 ;; esac; [ "$ms" -lt 1 ] && ms=1
              printf '%06d|1|%s|%s|%d\n' "$ms" "$name" "$ip" "$ms" > "${tmp_res}.${ip}"
          else
              printf '999999|0|%s|%s|0\n' "$name" "$ip" > "${tmp_res}.${ip}"
          fi
      ) &
  done
  wait
  cat "${tmp_res}."* 2>/dev/null > "$tmp_res"
  rm -f "${tmp_res}."* 2>/dev/null || true
  ```
  Impacto: reduz latência do benchmark em até 6x (de 12–24s para ~2–4s em caso de timeout) e melhora higiene de `/tmp`.

### `network_capacity_status_json()` (`root/usr/lib/ark/modules/system.sh:L1414-L1431`) — Nota: B
- **O que faz e papel arquitetural:** Lê parâmetros atuais de capacidade de rede (`nf_conntrack_max`, `nf_conntrack_count`, `nf_conntrack_tcp_timeout_established`, `dnsforwardmax`, `cachesize`, `leasetime`, RAM, `tcp_congestion_control`, suporte BBR e `ethtool`) e retorna JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2102` via RPC `network-capacity-status`; UI em `src/modules/doctor_perf.js:L533`.
- **Auditoria de engenharia:**
  1. **L1429-L1430:** `dhcp_leasetime` e `tcp_cc` são interpolados em JSON **sem `json_escape`**, e todos os 6 campos numéricos (`conntrack_max`, `conntrack_count`, `conntrack_tcp_timeout`, `dns_forward_max`, `cachesize`, `mem_total_mb`) não têm validação numérica `case ... in ''|*[!0-9]*)` — qualquer valor malformado no UCI quebra `JSON.parse()` na UI.
  2. **L1426:** `grep -q "\bbbr\b"` — `\b` é extensão GNU em BRE; em BusyBox `grep` funciona apenas se compilado com regex compatível, mas `grep -qw bbr` é o idioma padrão portável (já usado em `99-ark-router-dhcp-sanitize:L442`).
- **Confronto com upstream:** `/proc/sys/net/ipv4/tcp_available_congestion_control` e `net.ipv4.tcp_congestion_control` conforme `Documentation/networking/ip-sysctl.rst:L398` (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12).
- **Sugestão (L5B-P2-111):** Validar inteiros, aplicar `json_escape` em `$dhcp_leasetime` e `$tcp_cc`, e trocar `\bbbr\b` por `grep -qw bbr`:
  ```sh
  # Antes (system.sh:L1426, L1429-L1430)
  grep -q "\bbbr\b" /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null && bbr_supported=true
  ...
  printf '{"conntrack_max":%s,...,"dhcp_leasetime":"%s","mem_total_mb":%s,"tcp_congestion_control":"%s",...}\n' \
      "$conntrack_max" "$conntrack_count" "$conntrack_tcp_timeout" "$dns_forward_max" "$cachesize" "$dhcp_leasetime" "$mem_total_mb" "$tcp_cc" "$bbr_supported" "$gro_supported"

  # Depois
  grep -qw "bbr" /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null && bbr_supported=true
  for _n in conntrack_max conntrack_count conntrack_tcp_timeout dns_forward_max cachesize; do
      eval "case \"\$$_n\" in ''|*[!0-9]*) $_n=0 ;; esac"
  done
  printf '{"conntrack_max":%s,"conntrack_count":%s,"conntrack_tcp_timeout":%s,"dns_forward_max":%s,"cachesize":%s,"dhcp_leasetime":"%s","mem_total_mb":%s,"tcp_congestion_control":"%s","bbr_supported":%s,"gro_supported":%s}\n' \
      "$conntrack_max" "$conntrack_count" "$conntrack_tcp_timeout" "$dns_forward_max" "$cachesize" "$(json_escape "$dhcp_leasetime")" "$mem_total_mb" "$(json_escape "$tcp_cc")" "$bbr_supported" "$gro_supported"
  ```
  Impacto: evita quebra de JSON por valores UCI arbitrários e melhora portabilidade BusyBox.

### `network_capacity_save()` (`root/usr/lib/ark/modules/system.sh:L1433-L1497`) — Nota: C
- **O que faz e papel arquitetural:** Aplica e persiste limites de conntrack, timeouts TCP, controle de congestionamento TCP, `dnsforwardmax`, `cachesize` e `dhcp.lan.leasetime`, reiniciando `dnsmasq`.
- **Contrato / forma correta de chamar:** `network_capacity_save [ct_max=131072] [fwd_max=2000] [cache_sz=10000] [lease_time=2h] [tcp_timeout=432000] [tcp_cc]`. Lê `ARK_ROOT`. Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2106` via RPC `network-capacity-save`; UI em `src/modules/doctor_perf.js:L719` (`['network-capacity-save', ctVal, fwdVal, cacheVal, leaseVal, timeoutVal]` — nunca passa o 6º argumento `tcp_cc`).
- **Auditoria de engenharia:**
  1. **P1 — Precedência alfabética invertida em `/etc/sysctl.d/` (`system.sh:L1460`, L5B-P1-107):** grava `net.netfilter.nf_conntrack_max=$ct_max` em `99-ark-conntrack-max.conf`. Porém `system_hardware_leds.sh:L1452-L1454` grava `net.netfilter.nf_conntrack_max=...` em `99-ark-hardware-tune.conf`. No boot, `/etc/init.d/sysctl` aplica `/etc/sysctl.d/*.conf` em ordem lexicográfica: `99-ark-conntrack-max.conf` (`c`) roda **ANTES** de `99-ark-hardware-tune.conf` (`h`), portanto a configuração salva pelo usuário é **sobrescrita silenciosamente no próximo boot**!
  2. **P1 — Ausência total de validação de `lease_time` e limites de `ct_max`/`fwd_max`/`cache_sz`/`tcp_timeout` (`system.sh:L1442-L1446`, L5B-P1-108):**
     - `lease_time` não é validado (deveria aceitar `^[0-9]+[mhd]?$` ou `infinite`). Qualquer valor malformado (ex.: com vírgula ou espaço) vai para `dhcp.lan.leasetime`, gerando `--dhcp-range=...,<lixo>` que **impede o `dnsmasq` de subir**, derrubando DHCP/DNS da LAN inteira!
     - `ct_max` sem teto/piso permite `ct_max=0` (derruba roteamento) ou valores absurdos causando OOM em routers com 128 MB de RAM; `tcp_timeout=1` mata conexões TCP ociosas a cada segundo.
  3. **L1453-L1459 (`tcp_cc` não persistido):** `sysctl -w net.ipv4.tcp_congestion_control=$tcp_cc` altera apenas em RAM; nunca grava em `/etc/sysctl.d/`, perdendo o ajuste no reboot.
  4. **L1471-L1474 (Divórcio com default OpenWrt `11-nf-conntrack.conf`):** quando `tcp_timeout > 7440`, apaga `99-ark-conntrack.conf`, fazendo o reboot cair no `11-nf-conntrack.conf` do OpenWrt (`7440s`), ignorando o `tcp_timeout` escolhido (ex.: `432000`). Também não restaura em runtime `close_wait`/`fin_wait`/`time_wait`.
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/base-files/files/etc/init.d/sysctl` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl): carrega `/etc/sysctl.d/*.conf` em ordem de glob alfabético.
  - `openwrt/openwrt` `package/kernel/linux/files/sysctl-nf-conntrack.conf:L6` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf): OpenWrt já fixa `net.netfilter.nf_conntrack_tcp_timeout_established=7440`.
  - `openwrt/openwrt` `dnsmasq.init:L572,L614` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init): injeta `leasetime` diretamente em `--dhcp-range=...,$leasetime`.
- **Sugestão (L5B-P1-107 e L5B-P1-108):** Validar `lease_time` e impor limites seguros; persistir overrides em `99-z-ark-capacity.conf` (sorts após `99-ark-hardware-tune.conf`) incluindo `tcp_cc` e `tcp_timeout`:
  ```sh
  # Antes (system.sh:L1442-L1460)
  case "$ct_max" in ''|*[!0-9]*) ct_max=131072 ;; esac
  ...
  [ -n "$lease_time" ] || lease_time="2h"
  ...
  printf 'net.netfilter.nf_conntrack_max=%s\n' "$ct_max" > "${sysctl_dir}/99-ark-conntrack-max.conf"

  # Depois
  case "$ct_max" in ''|*[!0-9]*) ct_max=65536 ;; esac
  [ "$ct_max" -lt 4096 ] && ct_max=4096; [ "$ct_max" -gt 524288 ] && ct_max=524288
  [ "$fwd_max" -lt 150 ] && fwd_max=150; [ "$fwd_max" -gt 10000 ] && fwd_max=10000
  [ "$cache_sz" -lt 150 ] && cache_sz=150; [ "$cache_sz" -gt 50000 ] && cache_sz=50000
  [ "$tcp_timeout" -lt 300 ] && tcp_timeout=300; [ "$tcp_timeout" -gt 432000 ] && tcp_timeout=432000
  case "$lease_time" in
      infinite) ;;
      *[!0-9mhd]*|'') lease_time="2h" ;;
      [0-9]*|[0-9]*[mhd]) ;;
      *) lease_time="2h" ;;
  esac
  ...
  {
      printf 'net.netfilter.nf_conntrack_max=%s\n' "$ct_max"
      printf 'net.netfilter.nf_conntrack_tcp_timeout_established=%s\n' "$tcp_timeout"
      case "$tcp_cc" in bbr|cubic|reno) printf 'net.ipv4.tcp_congestion_control=%s\n' "$tcp_cc" ;; esac
  } > "${sysctl_dir}/99-z-ark-capacity.conf"
  ```
  Impacto: evita crash do `dnsmasq` por `leasetime` inválido, evita OOM/parada de NAT por `ct_max` extremo e garante que os overrides sobrevivam ao boot após `99-ark-hardware-tune.conf`.

### `system_perf_save()` (`root/usr/lib/ark/modules/system.sh:L1499-L1679`) — Nota: C
- **O que faz e papel arquitetural:** Salva e aplica o conjunto principal de chaves de performance: `conntrack_recycle`, `ram_autopurge`, `speedify_encryption`, `speedify_log_cap`, `nlbwmon_lite`, `dns_allservers`, `wifi_supplicant_disable`, `ram_trim_interval` e `igmp_snooping`.
- **Contrato / forma correta de chamar:** `system_perf_save <conntrack_recycle> <ram_autopurge> <speedify_encryption> <speedify_log_cap> <nlbwmon_lite> <dns_allservers> <wifi_supplicant_disable> <ram_trim_interval> [igmp_snooping]`. Lê `ARK_ROOT`. Exige `common.sh` (`detect_dns_blocker`). Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2006` via RPC `system-perf-save`; UI em `src/modules/doctor_perf.js:L880-L891` (os 9 argumentos batem exatamente).
- **Auditoria de engenharia:**
  1. **P1 — `nlbwmon_lite` usa chave UCI inexistente + falta `uci commit nlbwmon` + sem restauração ao desligar (`system.sh:L1661-L1667`, L5B-P1-109):**
     - L1663 escreve `nlbwmon.@nlbwmon[0].compress_interval=1h` — **esta opção NÃO EXISTE no `nlbwmon`**! Confrontado com `openwrt/packages` `net/nlbwmon/files/nlbwmon.init:L67-L76`: as opções reais são `commit_interval`, `refresh_interval`, `database_compress` (booleano) e `database_limit`.
     - L1663-L1666 **nunca chama `uci commit nlbwmon`** antes de `/etc/init.d/nlbwmon restart`, deixando alterações presas no delta `/tmp/.uci/nlbwmon` (não efetivas em `/etc/config/nlbwmon` e perdidas no reboot).
     - Quando `nlbwmon_lite=0`, não há ramo `else` para restaurar `database_limit` original (`saved_*`).
  2. **P1 — Violação de preservação de estado (`saved_*`) em `conntrack_recycle=0` e `ram_autopurge=0` (`system.sh:L1587-L1593, L1618-L1628`, L5B-P1-110):**
     - Ao desligar `conntrack_recycle`, grava `432000` (default vanilla do kernel, **sobrescrevendo** o padrão RFC 5382 `7440` do OpenWrt em `11-nf-conntrack.conf`!) sem capturar `saved_*` e sem restaurar `close_wait`/`fin_wait`/`time_wait`.
     - Ao desligar `ram_autopurge`, restaura valores fixos `100/20/10/60` em vez de `saved_*` e ainda altera `net.core.rmem_max=1048576` mesmo desligando a função (L1623).
  3. **P1 — Mutação invasiva de `/etc/init.d/wpad` e `uci delete wireless.globals` (`system.sh:L1630-L1635`, L5B-P1-111):**
     - `uci -q delete wireless.globals` apaga a seção inteira `wireless.globals` a cada salvamento de qualquer opção de performance (inclusive quando o usuário só alterou `igmp_snooping`!), destruindo eventuais outras opções em `wireless.globals`.
     - `sed -i ... /etc/init.d/wpad` reescreve um arquivo pertencente ao pacote `wpad-*` em overlayfs, quebrando integridade de pacote (`apk verify`).
  4. **L1639-L1645 (Flash wear + restart desnecessário de `cron`):** a cada salvamento de performance, faz `sed -i '/drop_caches/d' /etc/crontabs/root` (gravando em `/etc/crontabs/root` em flash mesmo quando `drop_caches` não existe no arquivo!) e reinicia `/etc/init.d/cron` sempre.
  5. **L1670:** variável `igmp_val` não declarada `local` (vaza para escopo global).
  6. **L1676:** dispara `/etc/init.d/ark-hardware-tune start` síncrono ao final de TODO `system_perf_save` (mesmo quando só alterou `dns_allservers`), o que reescreve `99-ark-hardware-tune.conf` e recarrega IRQ/CPU/TCP.
  7. **L1546:** `for s in $(uci -q get dhcp.@dnsmasq[0].server)` sem `set -f`; L1553 sem validação `valid_ip`.
- **Confronto com upstream:**
  - `openwrt/packages` `net/nlbwmon/files/nlbwmon.init:L62-L78` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nlbwmon/files/nlbwmon.init) e `nlbwmon.config` (https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nlbwmon/files/nlbwmon.config): comprovam ausência de `compress_interval`.
  - `openwrt/openwrt` `package/kernel/linux/files/sysctl-nf-conntrack.conf:L6` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf) e RFC 5382 REQ-5 (https://datatracker.ietf.org/doc/html/rfc5382): padrão OpenWrt já é `7440s`.
  - `kernel.vm.rst` L197-L204, L943, L1005-L1019 (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/sysctl/vm.rst?h=v6.12): `vfs_cache_pressure=150` é válido para liberar dentry/inode cache; `dirty_ratio=10`/`dirty_background_ratio=5` são válidos.
  - `openwrt/openwrt` `package/network/services/hostapd/files/wpad.init:L27` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/wpad.init): upstream já usa `if [ -x "/usr/sbin/wpa_supplicant" ]; then`.
- **Sugestão (L5B-P1-109, L5B-P1-110, L5B-P1-111):** Corrigir `nlbwmon_lite` (opções reais + `saved_*` + `uci commit`), só tocar `/etc/crontabs/root` quando contiver `drop_caches`, usar `saved_*` em `conntrack`/`vm.*`, remover apenas a opção `wireless.globals.supplicant` e declarar `local igmp_val`:
  ```sh
  # Antes (system.sh:L1631-L1645, L1661-L1674)
  uci -q delete wireless.globals 2>/dev/null || true
  ...
  sed -i '/drop_caches/d' /etc/crontabs/root 2>/dev/null || true
  /etc/init.d/cron restart >/dev/null 2>&1 || true
  ...
  if [ -f /etc/config/nlbwmon ]; then
      if [ "$nlbwmon_lite" = 1 ]; then
          uci -q set nlbwmon.@nlbwmon[0].compress_interval=1h
          uci -q set nlbwmon.@nlbwmon[0].database_limit=2000
      fi
      /etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
  fi

  # Depois
  if [ -n "$(uci -q get wireless.globals.supplicant || true)" ]; then
      uci -q delete wireless.globals.supplicant 2>/dev/null || true
      uci commit wireless 2>/dev/null || true
  fi
  if [ -f /etc/crontabs/root ] && grep -q 'drop_caches' /etc/crontabs/root 2>/dev/null; then
      sed -i '/drop_caches/d' /etc/crontabs/root 2>/dev/null || true
      [ -x /etc/init.d/cron ] && /etc/init.d/cron restart >/dev/null 2>&1 || true
  fi
  if [ -f /etc/config/nlbwmon ]; then
      if [ "$nlbwmon_lite" = 1 ]; then
          [ -n "$(uci -q get equipe_perf.settings.saved_nlbwmon_limit || true)" ] || \
              uci -q set "equipe_perf.settings.saved_nlbwmon_limit=$(uci -q get nlbwmon.@nlbwmon[0].database_limit || echo __unset__)"
          [ -n "$(uci -q get equipe_perf.settings.saved_nlbwmon_commit || true)" ] || \
              uci -q set "equipe_perf.settings.saved_nlbwmon_commit=$(uci -q get nlbwmon.@nlbwmon[0].commit_interval || echo __unset__)"
          uci -q set nlbwmon.@nlbwmon[0].commit_interval='6h'
          uci -q set nlbwmon.@nlbwmon[0].database_compress='1'
          uci -q set nlbwmon.@nlbwmon[0].database_limit='2000'
      else
          local _sl _sc
          _sl="$(uci -q get equipe_perf.settings.saved_nlbwmon_limit || true)"
          _sc="$(uci -q get equipe_perf.settings.saved_nlbwmon_commit || true)"
          [ "$_sl" = "__unset__" ] && uci -q delete nlbwmon.@nlbwmon[0].database_limit || { [ -n "$_sl" ] && uci -q set "nlbwmon.@nlbwmon[0].database_limit=$_sl"; }
          [ "$_sc" = "__unset__" ] && uci -q delete nlbwmon.@nlbwmon[0].commit_interval || { [ -n "$_sc" ] && uci -q set "nlbwmon.@nlbwmon[0].commit_interval=$_sc"; }
      fi
      uci commit equipe_perf 2>/dev/null || true
      uci commit nlbwmon 2>/dev/null || true
      /etc/init.d/nlbwmon restart >/dev/null 2>&1 || true
  fi
  ```
  Impacto: reduz desgaste de flash em `/etc/crontabs/root`, corrige bug de opção morta/uncommitted no `nlbwmon`, e garante reversibilidade `saved_*`.

### `system_processes_telemetry()` (`root/usr/lib/ark/modules/system.sh:L1683-L1695`) — Nota: A
- **O que faz e papel arquitetural:** Encaminha para o fast-path `system-processes-telemetry` de `equipe-dashboard-control` (que lê `/proc/*/stat` sem carregar bibliotecas) e devolve um JSON vazio seguro como fallback.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` e `ARK_LIB_DIR`. Read-only. Saída JSON em stdout; propaga exit code do binário ou `0` no fallback.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2109` (apenas alcançável se `system.sh` for chamado diretamente; via `equipe-dashboard-control system-processes-telemetry` é interceptado antes na L45 de `root/usr/sbin/equipe-dashboard-control`). UI chama via `src/modules/system.js:L3002`, `telemetry.js:L512,L1112`, `ark-theme.js:L1861` (via `/usr/libexec/ark-theme-ro`).
- **Auditoria de engenharia:** POSIX limpo, sem riscos de segurança. Risco teórico de recursão infinita somente se `equipe-dashboard-control` perder o fast-path da L45 (improvável, pois está na mesma release).
- **Confronto com upstream:** `/proc` padrão Linux; sem desvios.
- **Sugestão:** Nenhuma alteração crítica necessária (Nota A por depender da invariante do fast-path em `equipe-dashboard-control:L45` para não entrar em recursão).

### `system_memory_purge()` (`root/usr/lib/ark/modules/system.sh:L1697-L1704`) — Nota: C
- **O que faz e papel arquitetural:** Faz `sync`, escreve `3` em `/proc/sys/vm/drop_caches`, remove temporários/logs em `/tmp` e retorna `mem_available_kb` em JSON.
- **Contrato / forma correta de chamar:** Sem argumentos. Sob `ark_mutation.lock`. Saída JSON `{"ok":true,"mem_available_kb":...}`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2113` via RPC `system-memory-purge`; UI em `src/modules/doctor_perf.js:L807`.
- **Auditoria de engenharia:**
  1. **P1 — Wildcard destrutivo `rm -f /tmp/*.tmp` (`system.sh:L1701`, L5B-P1-112):** Apagar TODOS os `*.tmp` na raiz de `/tmp` cria condição de corrida com escritas atômicas (`mv *.tmp alvo`) de outros processos do sistema e do próprio ARK (como `system.sh:L33,L35` que usa `/tmp/ark-perf-cache.json.$$.tmp` e `/tmp/ark-perf-cache.ts.$$.tmp`!). Também duplica o ramo `ram-purge-now` (`system.sh:L2008-L2015`).
  2. **L1702:** Mesmo bug do `awk '/MemAvailable:/ ... || awk '/MemFree:/ ...'` (retorno 0 do primeiro `awk` impede o fallback; falta guarda numérica antes do JSON).
- **Confronto com upstream:** `Documentation/admin-guide/sysctl/vm.rst:L229-L250` (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/sysctl/vm.rst?h=v6.12): documenta `sync` seguido de `echo 3 > /proc/sys/vm/drop_caches` como operação não destrutiva de diagnóstico que causa re-leitura de caches (SquashFS/pagecache).
- **Sugestão (L5B-P1-112):** Restringir limpeza a padrões exclusivos do ARK com idade segura ou prefixo específico, nunca `/tmp/*.tmp` global:
  ```sh
  # Antes (system.sh:L1701-L1703)
  rm -f /tmp/speedify*.log.1 /tmp/*.tmp /tmp/ark-router-*.log 2>/dev/null || true
  free_kb="$(awk '/MemAvailable:/ {print $2; exit}' /proc/meminfo 2>/dev/null || awk '/MemFree:/ {print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)"
  printf '{"ok":true,"mem_available_kb":%s}\n' "$free_kb"

  # Depois
  rm -f /tmp/speedify*.log.1 /tmp/ark-router-*.log 2>/dev/null || true
  free_kb="$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} END{printf "%d\n", (a>0?a:f)+0}' /proc/meminfo 2>/dev/null || echo 0)"
  case "$free_kb" in ''|*[!0-9]*) free_kb=0 ;; esac
  printf '{"ok":true,"mem_available_kb":%s}\n' "$free_kb"
  ```
  Impacto: elimina corrida de exclusão de arquivos temporários em voo de outros daemons e do próprio cache do ARK.

### `system_storage_purge()` (`root/usr/lib/ark/modules/system.sh:L1706-L1721`) — Nota: C
- **O que faz e papel arquitetural:** Tenta liberar espaço em `/overlay` removendo caches de `apk`/`opkg`/`luci`, compactando ZeroTier para RAM (`zerotier_ram_compress`), limpando backups `.lastGood*` do Speedify e retornando espaço livre em `/overlay`.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`zerotier_ram_compress`). Sob `ark_mutation.lock`. Saída JSON `{"ok":true,"overlay_free_kb":...,"overlay_total_kb":...}`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2116` via RPC `system-storage-purge`; UI em `src/modules/doctor_perf.js:L829` e `src/modules/system.js:L353`.
- **Auditoria de engenharia:**
  1. **P1 — Mesmo wildcard destrutivo `rm -f /tmp/*.tmp` e `/tmp/apk*` (`system.sh:L1709,L1716`, L5B-P1-112):**
     - `rm -rf /tmp/apk*` pode apagar diretórios/locks ou downloads de um `apk` concorrente.
     - `rm -f /tmp/*.tmp` pode apagar temporários atômicos em voo no `/tmp`.
  2. **Confusão `/var` vs `/overlay` (L1709):** Em OpenWrt (`package/base-files/Makefile:L223-L224`, `$(LN) tmp $(1)/var`), `/var` é symlink para `/tmp` (`tmpfs` em RAM). Portanto, apagar `/var/cache/apk/*`, `/tmp/opkg-lists/*` e `/tmp/luci-modulecache/*` **libera RAM (`tmpfs`), não Flash (`/overlay`)** — apenas `zerotier_ram_compress` e `rm -f /etc/ark-router/speedify/runtime/*.lastGood*` (L1710-L1713) efetivamente liberam `/overlay`.
  3. **L1714:** se `/overlay` não existir (ex.: instalação x86 ext4/squashfs sem overlay separado ou teste), `overlay_total` cai no default fictício `65536` e `overlay_free` em `0` (reportando 0 KB livre).
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/Makefile:L223-L224` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/Makefile) confirma `/var -> tmp` (`tmpfs`).
- **Sugestão (L5B-P1-112):** Remover `/tmp/*.tmp` e restringir `/tmp/apk*` a caches conhecidos (`/var/cache/apk/*` somente se não houver processo `apk` ativo), e usar fallback `df -k /` quando `/overlay` não estiver montado:
  ```sh
  # Antes (system.sh:L1709, L1716)
  rm -rf /var/cache/apk/* /tmp/apk* /tmp/opkg-lists/* /tmp/luci-modulecache/* 2>/dev/null || true
  ...
  rm -f /tmp/*.tmp /tmp/*.log.1 2>/dev/null || true

  # Depois
  if ! pidof apk >/dev/null 2>&1; then
      rm -rf /var/cache/apk/* 2>/dev/null || true
  fi
  rm -rf /tmp/opkg-lists/* /tmp/luci-modulecache/* 2>/dev/null || true
  rm -f /tmp/speedify*.log.1 2>/dev/null || true
  ```
  Impacto: evita corromper execuções concorrentes de `apk` e escritas atômicas em `/tmp`.

### `zram_status_json()` (`root/usr/lib/ark/modules/system.sh:L1724-L1771`) — Nota: A
- **O que faz e papel arquitetural:** Detecta suporte ao módulo `zram`, se o swap ZRAM está ativo em `/proc/swaps`, tamanho/uso em MB, perfil de RAM/CPU (MIPS mono-core vs RAM >= 512 MB), recomendação e `vm.swappiness`.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`bool`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2078` via RPC `zram-status` (sem chamador direto em `src/modules/` — consumido via CLI/testes ou inspeção manual).
- **Auditoria de engenharia:**
  1. SC2155 em várias atribuições `local var="$(...)"` (L1725-L1767), inofensivo em BusyBox `ash` pois usa `|| echo ...`, mas mesma questão de `MemAvailable`/`MemFree` em L1726.
  2. **L1738:** `apk list -I 2>/dev/null | grep -q kmod-zram` e `opkg list-installed` — se `zram` não estiver carregado, chama `apk`/`opkg` em rota read-only (pesado); melhor checar `/lib/modules/$(uname -r)/zram.ko*` (inclui `.gz`/`.xz` ou `modinfo zram`) antes de invocar gerenciador de pacotes.
  3. **L1767, L1769:** `swappiness` formatado com `%d` sem guarda numérica (`case "$swappiness" in ''|*[!0-9]*) swappiness=60 ;; esac`), podendo falhar `printf` se `sysctl` retornar string vazia.
- **Confronto com upstream:** `/proc/swaps` e `/sys/module/zram` seguem `Documentation/admin-guide/blockdev/zram.rst` (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/blockdev/zram.rst?h=v6.12).
- **Sugestão (L5B-P2-112):** Validar `$swappiness` como inteiro e usar `awk` único para `MemTotal`/`MemAvailable`/`MemFree`.
  ```sh
  # Antes (system.sh:L1767)
  local swappiness="$(sysctl -n vm.swappiness 2>/dev/null || echo 60)"

  # Depois
  local swappiness
  swappiness="$(sysctl -n vm.swappiness 2>/dev/null || echo 60)"
  case "$swappiness" in ''|*[!0-9]*) swappiness=60 ;; esac
  ```
  Impacto: evita erro de conversão `%d` em `printf` e JSON inválido.

### `zram_toggle()` (`root/usr/lib/ark/modules/system.sh:L1773-L1818`) — Nota: C
- **O que faz e papel arquitetural:** Ativa ou desativa swap em `/dev/zram0` (50% da RAM, teto 32 MB em MIPS mono-core), ajusta `vm.swappiness` e persiste `equipe_perf.settings.zram_enabled` (lido no boot por `root/etc/init.d/ark-hardware-tune:L176-L212`).
- **Contrato / forma correta de chamar:** `zram_toggle <1|true|0|false>`. Exige `common.sh` (`ark_clear_feature_user_disabled`). Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2082` via RPC `zram-toggle`; `ezsetup.sh:L391`; UI em `src/modules/doctor_perf.js:L22,L60,L1140`.
- **Auditoria de engenharia:**
  1. **P1 — Falso positivo de sucesso + `EBUSY` por falta de `reset` prévio (`system.sh:L1786-L1798`, L5B-P1-113):**
     - Conforme `Documentation/admin-guide/blockdev/zram.rst:L319-L328`, `comp_algorithm` e `disksize` só podem ser alterados quando `disksize == 0` (após `echo 1 > /sys/block/zram0/reset`). Se `/dev/zram0` já foi inicializado anteriormente (sem estar em `/proc/swaps`), escrever em `comp_algorithm` e `disksize` falha silenciosamente (`EBUSY`, `2>/dev/null || true`).
     - Mesmo se `kmod-zram` não existir (`/dev/zram0` inexistente) ou `swapon` falhar, a função **grava `zram_enabled='1'` e retorna `ok` (exit 0)**, violando Zero Falso Positivo!
  2. **Conflito com pacote `zram-swap` do OpenWrt (`system.sh:L1808-L1815`):** `ezsetup.sh:L417` instala `zram-swap` (que instala `/etc/init.d/zram`, `START=15`). Ao chamar `zram_toggle 0`, `zram_toggle` faz `swapoff`, mas **não desabilita `/etc/init.d/zram`** — no próximo boot `S15zram` ativa ZRAM novamente e `S99ark-hardware-tune` desativa depois (desperdício/corrida no boot).
  3. **Preservação de estado (`L1800-L1804, L1808-L1815`):** sobrescreve `vm.swappiness` em runtime (15 ou 60) sem salvar em `saved_swappiness` e sem restaurar ao desligar; ao desligar (`state=0`), não chama `ark_set_feature_user_disabled zram` (embora ao ligar chame `ark_clear_feature_user_disabled zram`).
  4. **L1806/L1813:** se `/etc/config/equipe_perf` ou a seção `equipe_perf.settings` não existir ainda, `uci -q set equipe_perf.settings.zram_enabled=...` falha silenciosamente (não cria `equipe_perf.settings=performance` antes).
- **Confronto com upstream:**
  - Kernel Linux `Documentation/admin-guide/blockdev/zram.rst:L91-L152, L319-L343` (https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/blockdev/zram.rst?h=v6.12): exige `reset` antes de reconfigurar `comp_algorithm`/`disksize`.
  - OpenWrt `package/system/zram-swap/files/zram.init:L2,L26-L58` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/files/zram.init): `START=15`, valida `comp_algorithm` antes de escrever e usa `zram_reset`.
- **Sugestão (L5B-P1-113):** Garantir `reset` antes de configurar `zram0`, verificar se `/proc/swaps` realmente ativou `zram0` (falhando com erro real caso contrário), criar seção `equipe_perf.settings=performance` e sincronizar `/etc/init.d/zram`:
  ```sh
  # Antes (system.sh:L1787-L1798, L1806)
  modprobe zram num_devices=1 2>/dev/null || true
  if [ -b /dev/zram0 ]; then
      echo lz4 > /sys/block/zram0/comp_algorithm 2>/dev/null || echo zstd > /sys/block/zram0/comp_algorithm 2>/dev/null || true
      ...
      echo $zram_size_bytes > /sys/block/zram0/disksize 2>/dev/null || true
      mkswap /dev/zram0 >/dev/null 2>&1 || true
      swapon -p 10 /dev/zram0 >/dev/null 2>&1 || true
  fi
  ...
  uci -q set equipe_perf.settings.zram_enabled='1'

  # Depois
  modprobe zram num_devices=1 2>/dev/null || true
  if [ ! -b /dev/zram0 ]; then
      echo "Modulo kmod-zram indisponivel neste firmware" >&2
      return 1
  fi
  echo 1 > /sys/block/zram0/reset 2>/dev/null || true
  echo lz4 > /sys/block/zram0/comp_algorithm 2>/dev/null || echo zstd > /sys/block/zram0/comp_algorithm 2>/dev/null || echo lzo > /sys/block/zram0/comp_algorithm 2>/dev/null || true
  echo "$zram_size_bytes" > /sys/block/zram0/disksize 2>/dev/null || { echo "Falha ao definir disksize ZRAM" >&2; return 1; }
  mkswap /dev/zram0 >/dev/null 2>&1 && swapon -p 10 /dev/zram0 >/dev/null 2>&1 || { echo "Falha ao ativar swap ZRAM" >&2; return 1; }
  [ -f /etc/config/equipe_perf ] || touch /etc/config/equipe_perf
  uci -q set equipe_perf.settings=performance
  uci -q set equipe_perf.settings.zram_enabled='1'
  ```
  Impacto: elimina falso positivo quando `kmod-zram` falta ou `zram0` retorna `EBUSY`, e evita falha silenciosa ao gravar `zram_enabled` em UCI virgem.

### `get_ntp_status()` (`root/usr/lib/ark/modules/system.sh:L1824-L1859`) — Nota: A
- **O que faz e papel arquitetural:** Retorna JSON com data/hora atual, epoch, `timezone`/`zonename`, status do cliente/servidor `sysntpd`, regra de interceptação NTP, existência de `/etc/ark-clock.epoch` e lista de servidores NTP.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh` (`json_escape`). Read-only. Saída JSON em stdout; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2241` via RPC `ntp-status`; UI em `src/modules/system.js:L3661`.
- **Auditoria de engenharia:**
  1. **L1834-L1837:** `clock_preserver_active` verifica apenas `[ -f /etc/ark-clock.epoch ]`, não se `/etc/init.d/ark-clock-preserver` está habilitado (e dado o P0 de `USE_PROCD=0` em `ark-clock-preserver`, o serviço está na prática inoperante mesmo quando o arquivo existe!).
  2. **L1827, L1849:** `cur_epoch` não tem guarda numérica antes de ser interpolado sem aspas no JSON.
  3. **L1841:** `for s in $(uci -q get system.ntp.server)` — seguro para hostnames normais, porém `json_escape` é aplicado corretamente na L1843.
- **Confronto com upstream:** Opções `system.@system[0].timezone`, `zonename`, `system.ntp.enabled`, `enable_server`, `server` conferem com OpenWrt `base-files` (`etc/init.d/system`) e `busybox` (`sysntpd:L31-L38`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/sysntpd).
- **Sugestão (L5B-P2-113):** Validar `cur_epoch` como inteiro e verificar `/etc/init.d/ark-clock-preserver enabled` em conjunto com `/etc/ark-clock.epoch`.
  ```sh
  # Antes (system.sh:L1827)
  local cur_epoch="$(date +%s 2>/dev/null || echo 0)"

  # Depois
  local cur_epoch
  cur_epoch="$(date +%s 2>/dev/null || echo 0)"
  case "$cur_epoch" in ''|*[!0-9]*) cur_epoch=0 ;; esac
  ```
  Impacto: protege o JSON contra retorno vazio de `date`.

### `ntp_sync_browser()` (`root/usr/lib/ark/modules/system.sh:L1861-L1924`) — Nota: C
- **O que faz e papel arquitetural:** Sincroniza o relógio do roteador usando o epoch Unix enviado pelo navegador, salva `/etc/ark-clock.epoch` e converte o timezone/offset do navegador para `system.@system[0].zonename` e `timezone` (string POSIX TZ).
- **Contrato / forma correta de chamar:** `ntp_sync_browser <target_epoch> [target_tz_name] [target_offset_min]`. Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2244` via RPC `ntp-sync-browser`; UI em `src/modules/system.js:L3766` (`['ntp-sync-browser', String(nowEpoch), browserTz, String(browserOffsetMin)]` — ordem confere).
- **Auditoria de engenharia:**
  1. **P1 — String POSIX TZ malformada para offsets >= 10h, fracionários e crash aritmético (`system.sh:L1898-L1911`, L5B-P1-114):**
     - `case "$target_offset_min" in ''|*[!0-9-]*) ;;` aceita `"-"` ou `"1-2"`, causando erro de sintaxe aritmética em `$((target_offset_min / 60))` no BusyBox `ash`!
     - Para `|offset_hours| >= 10` (ex.: `Australia/Sydney` UTC+10, `Pacific/Auckland` UTC+12, `Pacific/Honolulu` UTC-10), `<-0${offset_hours}>` gera **`<-010>10`** e **`<+012>-12`** (abreviação corrompida com zero extra!).
     - Fusos não-inteiros (ex.: `Asia/Kolkata` `-330` = UTC+5:30, `Asia/Kathmandu` `-345`) perdem os minutos pela divisão inteira (`<+05>-5`).
  2. **P1 — Não aplica `/tmp/TZ` em runtime (`system.sh:L1916-L1920`, L5B-P1-115):** grava `system.@system[0].timezone` e executa `uci commit system`, mas **nunca chama `/etc/init.d/system reload`**! No OpenWrt (`etc/init.d/system:L20-L25`), o musl libc só passa a usar o novo fuso quando `/tmp/TZ` (apontado por `/etc/TZ`) é reescrito e `hwclock -u --systz` é executado. Sem o reload, `date` e os logs continuam no fuso antigo até o próximo reboot!
  3. **L1872:** grava `/etc/ark-clock.epoch` diretamente (`>`) em vez de escrita atômica (`tmp + mv`), sujeito a truncamento se faltar energia durante o write em Flash/overlayfs.
  4. **L1877, L1917:** não valida `$target_tz_name` (aceita caracteres arbitrários no `zonename`).
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/base-files/files/etc/init.d/system:L20-L25` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/system): mostra que `/etc/init.d/system reload` é obrigatório para atualizar `/tmp/TZ` e o offset do kernel (`hwclock -u --systz`).
  - POSIX TZ (`IEEE Std 1003.1` / `musl`): formato `<±HHMM>±H[:MM]` com 2 dígitos por campo.
- **Sugestão (L5B-P1-114 e L5B-P1-115):** Validar `target_offset_min` com regex estrita de inteiro com sinal opcional, suportar `>=10h` e minutos, gravar `/etc/ark-clock.epoch` atomicamente e recarregar `/etc/init.d/system`:
  ```sh
  # Antes (system.sh:L1872, L1898-L1920)
  printf '%s\n' "$target_epoch" > /etc/ark-clock.epoch
  ...
  case "$target_offset_min" in
      ''|*[!0-9-]*) ;;
      *)
          local offset_hours=$((target_offset_min / 60))
          if [ "$offset_hours" -gt 0 ]; then
              posix_tz="<-0${offset_hours}>${offset_hours}"
          elif [ "$offset_hours" -lt 0 ]; then
              local pos_hours=$(( -offset_hours ))
              posix_tz="<+0${pos_hours}>-${pos_hours}"
          else
              posix_tz="UTC"
          fi
          ;;
  esac
  ...
  if [ -n "$posix_tz" ]; then
      uci -q set system.@system[0].zonename="$target_tz_name"
      uci -q set system.@system[0].timezone="$posix_tz"
      uci commit system
  fi

  # Depois
  printf '%s\n' "$target_epoch" > /etc/ark-clock.epoch.tmp && mv -f /etc/ark-clock.epoch.tmp /etc/ark-clock.epoch
  ...
  if printf '%s' "$target_offset_min" | grep -qE '^-?[0-9]+$'; then
      local abs_m sign_lbl sign_off hh mm
      if [ "$target_offset_min" -gt 0 ]; then
          abs_m="$target_offset_min"; sign_lbl="-"; sign_off=""
      elif [ "$target_offset_min" -lt 0 ]; then
          abs_m=$(( -target_offset_min )); sign_lbl="+"; sign_off="-"
      else
          abs_m=0
      fi
      if [ "$abs_m" -eq 0 ]; then
          posix_tz="UTC"
      elif [ "$abs_m" -le 840 ]; then
          hh=$(( abs_m / 60 )); mm=$(( abs_m % 60 ))
          if [ "$mm" -eq 0 ]; then
              posix_tz="$(printf '<%s%02d>%s%d' "$sign_lbl" "$hh" "$sign_off" "$hh")"
          else
              posix_tz="$(printf '<%s%02d%02d>%s%d:%02d' "$sign_lbl" "$hh" "$mm" "$sign_off" "$hh" "$mm")"
          fi
      fi
  fi
  ...
  case "$target_tz_name" in ''|*[!A-Za-z0-9/_+-]*) target_tz_name="UTC" ;; esac
  if [ -n "$posix_tz" ]; then
      uci -q set "system.@system[0].zonename=$target_tz_name"
      uci -q set "system.@system[0].timezone=$posix_tz"
      uci commit system
      [ -x /etc/init.d/system ] && /etc/init.d/system reload >/dev/null 2>&1 || true
  fi
  ```
  Impacto: corrige fusos mundiais (`>=10h` e fracionários), impede crash de sintaxe em `ash` e faz o novo fuso entrar em vigor imediatamente sem reboot.

### `ntp_configure_smart()` (`root/usr/lib/ark/modules/system.sh:L1926-L1963`) — Nota: C
- **O que faz e papel arquitetural:** Configura `sysntpd` como cliente+servidor com NTP.br/Cloudflare/Google, cria regra de interceptação DNAT UDP/123 da LAN para o roteador, habilita `ark-clock-preserver` e dispara restart de `sysntpd` e reload de `firewall` em background.
- **Contrato / forma correta de chamar:** Sem argumentos; exige `common.sh`. Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2247` via RPC `ntp-configure-smart`; UI em `src/modules/system.js:L3785`.
- **Auditoria de engenharia:**
  1. **P1 — Corrida de firewall + bypass de `is_fw4()`/`ark_fw4_reload_preserving_upnp` (`system.sh:L1953-L1960`, L5B-P1-116):**
     - Executa `/etc/init.d/firewall reload` e `/etc/init.d/sysntpd restart` em subshell desacoplado `( ... ) &`, retornando `echo 'ok'` imediatamente e **liberando `ark_mutation.lock` enquanto o reload do firewall ainda está rodando**! Isso cria corrida com mutações subsequentes de firewall/SQM/UPnP.
     - Chama `command -v fw4` / `command -v fw3` diretamente (violando governança `is_fw4`/`is_fw3`) e chama `/etc/init.d/firewall reload` sem `ark_fw4_reload_preserving_upnp` (limpando temporariamente regras UPnP em `fw4`).
  2. **Bind de servidor NTP em todas as interfaces (`system.sh:L1929`):** define `system.ntp.enable_server='1'` sem `system.ntp.interface='lan'`; conforme `sysntpd:L57-L67`, `ntpd -l` passa a escutar em `0.0.0.0:123` e `[::]:123` (depende do firewall da WAN para bloquear amplificação NTP).
  3. **Interação com P0 de `ark-clock-preserver` (`L1948-L1951`):** habilita e inicia `ark-clock-preserver`, que atualmente é no-op devido a `USE_PROCD=0` (ver ficha de `ark-clock-preserver`).
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/utils/busybox/files/sysntpd:L57-L67` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/sysntpd): `option interface 'lan'` adiciona `-I br-lan` ao `busybox ntpd`, restringindo o servidor NTP apenas à LAN.
  - `openwrt/firewall4` `fw4.uc:L2950-L3012` (https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc): `redirect` com `target='DNAT'`, `src='lan'`, `proto='udp'`, `src_dport='123'`, `dest_port='123'` sem `dest`/`dest_ip` compila corretamente para `redirect to :123` local.
- **Sugestão (L5B-P1-116):** Adicionar `system.ntp.interface='lan'`, usar `is_fw4` + `ark_fw4_reload_preserving_upnp` sincronamente dentro do `ark_mutation.lock`:
  ```sh
  # Antes (system.sh:L1929, L1953-L1960)
  uci -q set system.ntp.enable_server='1'
  ...
  (
      /etc/init.d/sysntpd restart >/dev/null 2>&1 || true
      if command -v fw4 >/dev/null 2>&1; then
          /etc/init.d/firewall reload >/dev/null 2>&1 || true
      elif command -v fw3 >/dev/null 2>&1; then
          /etc/init.d/firewall reload >/dev/null 2>&1 || true
      fi
  ) </dev/null >/dev/null 2>&1 &

  # Depois
  uci -q set system.ntp.enable_server='1'
  uci -q set system.ntp.interface='lan'
  ...
  /etc/init.d/sysntpd restart >/dev/null 2>&1 || true
  if is_fw4; then
      ark_fw4_reload_preserving_upnp
  elif is_fw3; then
      /etc/init.d/firewall reload >/dev/null 2>&1 || true
  fi
  ```
  Impacto: elimina corrida fora de lock no firewall, preserva regras UPnP e restringe o listener UDP/123 do `ntpd` à interface LAN.

### `ntp_intercept_toggle()` (`root/usr/lib/ark/modules/system.sh:L1965-L1980`) — Nota: C
- **O que faz e papel arquitetural:** Ativa ou desativa a regra UCI `firewall.ark_ntp_intercept` e recarrega o firewall.
- **Contrato / forma correta de chamar:** `ntp_intercept_toggle <1|true|0|false>`. Sob `ark_mutation.lock`. Saída `ok`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2250` via RPC `ntp-intercept-toggle`; UI em `src/modules/system.js:L3712`.
- **Auditoria de engenharia:**
  1. **P1 — Falha silenciosa se a seção `firewall.ark_ntp_intercept` ainda não existir (`system.sh:L1972`, L5B-P1-117):**
     `uci -q set "firewall.ark_ntp_intercept.enabled=$state"` falha silenciosamente quando a seção `firewall.ark_ntp_intercept` não existe (o que ocorre em instalações por pacote onde `Makefile:L138-L142` **não executa** `99-ark-router-ntp-clock` no `postinst`, ou se o usuário deletou a regra), e ainda assim imprime `ok`!
  2. **L1975-L1977:** usa `command -v fw4 || command -v fw3` em vez de `is_fw4` + `ark_fw4_reload_preserving_upnp`.
- **Confronto com upstream:** Comportamento `uci set pkg.sec.opt=val` do OpenWrt exige existência prévia de `pkg.sec=<type>`.
- **Sugestão (L5B-P1-117):** Criar a seção completa se ausente ao ativar (`state=1`) e usar `is_fw4`/`ark_fw4_reload_preserving_upnp`:
  ```sh
  # Antes (system.sh:L1972-L1977)
  uci -q set "firewall.ark_ntp_intercept.enabled=$state"
  uci commit firewall
  if command -v fw4 >/dev/null 2>&1 || command -v fw3 >/dev/null 2>&1; then
      /etc/init.d/firewall reload >/dev/null 2>&1 || true
  fi

  # Depois
  if [ "$state" = "1" ] && ! uci -q get firewall.ark_ntp_intercept >/dev/null 2>&1; then
      uci -q set firewall.ark_ntp_intercept=redirect
      uci -q set firewall.ark_ntp_intercept.name='Interceptar NTP UDP 123'
      uci -q set firewall.ark_ntp_intercept.src='lan'
      uci -q set firewall.ark_ntp_intercept.proto='udp'
      uci -q set firewall.ark_ntp_intercept.src_dport='123'
      uci -q set firewall.ark_ntp_intercept.dest_port='123'
      uci -q set firewall.ark_ntp_intercept.target='DNAT'
  fi
  if uci -q get firewall.ark_ntp_intercept >/dev/null 2>&1; then
      uci -q set "firewall.ark_ntp_intercept.enabled=$state"
      uci commit firewall
  fi
  if is_fw4; then
      ark_fw4_reload_preserving_upnp
  elif is_fw3; then
      /etc/init.d/firewall reload >/dev/null 2>&1 || true
  fi
  ```
  Impacto: garante que ativar o toggle na UI crie a regra mesmo em instalações onde `99-ark-router-ntp-clock` não rodou.

### `time_save_clock()` (`root/usr/lib/ark/modules/system.sh:L1982-L1994`) — Nota: A
- **O que faz e papel arquitetural:** Salva o timestamp Unix atual em `/etc/ark-clock.epoch` sob demanda se o relógio for plausível (`ano >= 2025` e `epoch >= 1735689600`).
- **Contrato / forma correta de chamar:** Sem argumentos. Sob `ark_mutation.lock`. Saída `ok` ou `clock_invalid`; exit code `0`.
- **Chamadores reais e ordem:** `handle_system()` em `system.sh:L2252-L2254` via RPC `time-save-clock` ou `clock-save` (nenhum cron periódico chama esta função — sem flash wear contínuo).
- **Auditoria de engenharia:** Valida numericamente `cur_epoch` e `cur_year`, protege contra gravar relógio de 1970. Único ponto menor: grava direto com `>` em vez de escrita atômica (`tmp + mv`), e SC2155 em `local cur_epoch="$(...)"`.
- **Confronto com upstream:** Escrita em `/etc` (overlayfs JFFS2/UBIFS) deve ser atômica via `tmp` no mesmo filesystem + `mv -f` para não deixar arquivo de 0 bytes em corte súbito de energia.
- **Sugestão (L5B-P2-114):** Tornar escrita atômica:
  ```sh
  # Antes (system.sh:L1989)
  printf '%s\n' "$cur_epoch" > /etc/ark-clock.epoch

  # Depois
  printf '%s\n' "$cur_epoch" > /etc/ark-clock.epoch.tmp && mv -f /etc/ark-clock.epoch.tmp /etc/ark-clock.epoch
  ```
  Impacto: previne `/etc/ark-clock.epoch` vazio/truncado em queda de energia.

### `handle_system()` (`root/usr/lib/ark/modules/system.sh:L1996-L2261`) — Nota: C
- **O que faz e papel arquitetural:** Dispatcher central das ações RPC de sistema, performance, DMZ, UPnP, NAT, ZRAM, DNS Turbo, capacidade de rede, HTTPS redirect, ASU, LEDs, Transmission, armazenamento seguro e NTP.
- **Contrato / forma correta de chamar:** `handle_system <action> [args...]`. Chamado por `root/usr/sbin/equipe-dashboard-control:L318-L320`, `ezsetup.sh:L351,L391` e entrada direta em `system.sh:L2263-L2265`.
- **Auditoria de engenharia geral + sub-fichas de TODOS os ramos inline (os ramos que apenas delegam já foram auditados em suas respectivas funções acima ou em `AUDIT_LOTE_5B_parte2.md` para LEDs/hardware):**
  - **Escopo global (`L1997,L2028,L2125-L2143,L2154,L2162,L2223-L2232`):** nenhuma variável interna dos ramos inline (`action`, `state`, `count`, `target_wan`, `token`, `source_ip`, `fast_meta`, `bind_arg`, `cert`, `key`, `val`, `cfg`, `port_fwd`, `enc`, `lpd`, `utp`, `p_torrent`, `mem_total_kb`, `mem_avail_kb`) é declarada `local`!
  - **`ram-purge-now` (`L2008-L2015`):** duplica `system_memory_purge()` (mesmo bug `MemAvailable`/`MemFree` em L2013 e sem guarda numérica no JSON).
  - **`upnp-toggle` (`L2026-L2050`):** (a) ao ligar (`state=1`), define `use_stun=1` e `stun_host=stun.cloudflare.com`, mas **esquece `stun_port=3478`** e **não registra `firewall.ark_upnp_resync`** em `fw4`; (b) ao desligar (`state=0`), zera `enable_upnp` e `enable_natpmp` (destruindo preferências do usuário sem `saved_*`) e **não chama `ark_set_feature_user_disabled upnp`** (embora `state=1` chame `ark_clear_feature_user_disabled upnp` na L2040).
  - **`upnp-restart` (`L2062-L2065`):** reinicia `miniupnpd` se executável e imprime `ok` — simples e correto.
  - **`hardware-tune` (`L2118-L2123`):** executa `/etc/init.d/ark-hardware-tune start` sem capturar erro e sempre retorna `{"ok":true,...}`.
  - **`fast-targets` (`L2124-L2150`, L5B-P1-118):**
    1. `count="${2:-8}"` não é validado como inteiro e é interpolado direto na URL `&urlCount=${count}` (URL parameter injection).
    2. `target_wan="${3:-}"` não é validado antes de `ubus call "network.interface.$target_wan" status`.
    3. `token="YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm"` é o token cliente público hardcoded da página Fast.com/Netflix (base64 de `asdfasdlfnsdafhasdfhkalf` — **não é segredo privado**).
    4. **L2138-L2139 (`--bind-address` quebrado com `uclient-fetch`):** quando `curl` não está instalado, tenta `ark_wget_tls --bind-address=$source_ip ...`. Em OpenWrt padrão (e forçosamente quando `99-ark-router-dhcp-sanitize:L309-L319` substituiu `/usr/bin/wget` por wrapper de `/bin/uclient-fetch`!), `uclient-fetch` **não suporta `--bind-address`** (verificado em `openwrt/uclient` `uclient-fetch.c:L655-L676`, https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c), falhando sempre e caindo na L2142 sem bind (testando a WAN errada em Multi-WAN!).
    5. **L2149:** usa `exit 0` em vez de `return 0`, encerrando o processo chamador.
  - **`https-redirect` (`L2151-L2160`):** valida `0|1`, confere `listen_https`, `-r "$cert"` e `-r "$key"` antes de habilitar `uhttpd.main.redirect_https=1`, e agenda `(sleep 1; /etc/init.d/uhttpd restart) &` para não cortar a resposta HTTP em curso — design correto e seguro contra lockout! (Única melhoria menor: `return 2`/`return 3` em vez de `exit`).
  - **`asu-check-status` (`L2161-L2167`) e `asu-check-toggle` (`L2168-L2176`):** validam `0|1`, criam `/etc/config/attendedsysupgrade` se ausente e gravam `attendedsysupgrade.client.login_check_for_upgrades` — corretos (apenas respeitar `ARK_ROOT` e `return 2`).
  - **Ramos LED/Hardware (`L2177-L2217`):** delegam 1:1 para funções em `system_hardware_leds.sh` e `led.sh` (auditadas na Parte 2).
  - **`transmission-harden` (`L2218-L2221`):** delega para `ark_harden_transmission_config` (`common.sh:L1635`) — correto.
  - **`transmission-audit` (`L2222-L2235`):** respeita `ARK_ROOT`, mas **interpola `$port_fwd`, `$enc`, `$lpd`, `$utp`, `$p_torrent` em JSON sem `json_escape`** (L2233) e passa `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}` sem aspas na expansão.
  - **`safe-storage-reboot` (`L2236-L2239`):** delega para `ark_safe_storage_reboot` (`common.sh:L1538`). Observação: `ark_safe_storage_reboot` remonta `/mnt/*` como `ro` e encerra `nginx`/`ksmbd`/`transmission`, mas não dispara `reboot` — o nome da ação é um "pre-reboot safe storage flush", funcionando como esperado quando precedendo `reboot`.
- **Confronto com upstream:**
  - `openwrt/uclient` `uclient-fetch.c:L655-L676` (https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c): lista completa de `longopts` confirma ausência de `--bind-address`.
  - `openwrt/openwrt` `package/network/services/uhttpd/files/uhttpd.init:L215` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init): `redirect_https` mapeia para flag `-q` do `uhttpd`.
- **Sugestão (L5B-P1-118):** Declarar variáveis `local` em `handle_system()`, validar `count` e `target_wan` em `fast-targets`, usar `return` em vez de `exit`, aplicar `json_escape` em `transmission-audit` e completar `upnp-toggle` (`stun_port`, `ark_upnp_resync`, `saved_*`):
  ```sh
  # Antes (system.sh:L2125-L2149)
  count="${2:-8}"
  target_wan="${3:-}"
  ...
  exit 0

  # Depois
  local count="${2:-8}" target_wan="${3:-}" token="YXNkZmFzZGxmbnNkYWZoYXNkZmhrYWxm" source_ip="" fast_meta="" bind_arg=""
  case "$count" in ''|*[!0-9]*) count=8 ;; esac
  [ "$count" -lt 1 ] && count=1; [ "$count" -gt 16 ] && count=16
  case "$target_wan" in *[!a-zA-Z0-9_]*) target_wan="" ;; esac
  ...
  return 0
  ```
  Impacto: elimina injeção de query string em `fast-targets`, evita vazamento de variáveis globais e encerra vazamento de processo em chamadas por `source`.

---

## 2. `root/usr/sbin/ark-web-watchdog`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (1/1 bloco lógico)**

### Script `ark-web-watchdog` (`root/usr/sbin/ark-web-watchdog:L1-L12`) — Nota: B
- **O que faz e papel arquitetural:** Sonda observacional que faz até 2 requisições HTTP (`wget -q -T 3 -O /dev/null http://127.0.0.1/`) com intervalo de 1s e registra aviso no `syslog` (`logger -t ark-watchdog`) caso falhem, sem reiniciar serviços nem alterar ACLs.
- **Contrato / forma correta de chamar:** Invocação direta `/usr/sbin/ark-web-watchdog` (sem argumentos). Sem locks. Sem saída em stdout; sempre retorna exit code `0`.
- **Chamadores reais e ordem:** **Nenhum chamador automatizado** no repositório (verificado via `rg -n 'ark-web-watchdog' root/` — não há entrada de `cron`, `init.d` nem `hotplug.d`; referenciado apenas em `scripts/generate_code_map.py:L257` e `scripts/generate_feature_contracts.py:L1749-L1750`).
- **Auditoria de engenharia:**
  1. POSIX `ash` estrito e seguro (somente leitura, sem injeção, sem escrita em Flash).
  2. **Falso alarme com `redirect_https=1` (`ark-web-watchdog:L5,L9`, L5B-P2-115):** Quando o usuário ativa `https-redirect 1` (`uhttpd.main.redirect_https=1`), `http://127.0.0.1/` devolve `302 Found` para `https://127.0.0.1/` com certificado autoassinado. Tanto `uclient-fetch` (`uclient-fetch.c:L519-L528`, retorna exit code `5`) quanto `wget-ssl` falham a validação TLS do redirecionamento (pois não passam `--no-check-certificate` nem evitam seguir redirect), disparando falso aviso `"HTTP local na porta 80 sem resposta"` no `syslog` mesmo com o `uhttpd` perfeitamente saudável! Além disso, assume porta 80 fixa sem consultar `uhttpd.main.listen_http`.
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/network/services/uhttpd/files/uhttpd.init:L215` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init): `redirect_https=1` passa `-q`, redirecionando HTTP:80 para HTTPS:443.
  - `openwrt/uclient` `uclient-fetch.c:L519-L528` (https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c): `UCLIENT_ERROR_SSL_INVALID_CERT` e `UCLIENT_ERROR_SSL_CN_MISMATCH` retornam erro `5` quando `verify=true`.
- **Sugestão (L5B-P2-115):** Passar `--no-check-certificate` apenas na sonda loopback `127.0.0.1` (ou checar `uhttpd.main.redirect_https` / `listen_http`) para eliminar falsos alarmes quando HTTPS redirect estiver ativo:
  ```sh
  # Antes (ark-web-watchdog:L5, L9)
  if wget -q -T 3 -O /dev/null http://127.0.0.1/ >/dev/null 2>&1; then
  ...
  if ! wget -q -T 3 -O /dev/null http://127.0.0.1/ >/dev/null 2>&1; then

  # Depois
  url="http://127.0.0.1/"
  [ "$(uci -q get uhttpd.main.redirect_https 2>/dev/null)" = "1" ] && url="https://127.0.0.1/"
  if wget -q --no-check-certificate -T 3 -O /dev/null "$url" >/dev/null 2>&1; then
      exit 0
  fi
  sleep 1
  if ! wget -q --no-check-certificate -T 3 -O /dev/null "$url" >/dev/null 2>&1; then
      logger -t ark-watchdog "AVISO: endpoint web local ($url) sem resposta. Confira servidor, porta e logs; nenhuma configuracao ou servico foi alterado."
  fi
  ```
  Impacto: evita falsos positivos quando `https-redirect` está habilitado.

---

## 3. `root/etc/init.d/ark-clock-preserver`

**Funções encontradas: 3 | Funções auditadas: 3/3**

> **ACHADO CRÍTICO DO ARQUIVO (`L5B-P0-102`):** A linha `9` declara `USE_PROCD=0`. No `/etc/rc.common` do OpenWrt (verificado nas branches `openwrt-19.07:L105`, `openwrt-22.03:L125`, `openwrt-23.05:L125`, `openwrt-24.10:L121`, `openwrt-25.12:L121` e `master:L121`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common), após fazer `. "$initscript"` (L119), o `rc.common` testa **`[ -n "$USE_PROCD" ]`** (L121). Como `"0"` é uma string não vazia, **`[ -n "0" ]` é VERDADEIRO**, fazendo o `rc.common` **SOBRESCREVER** `start()` (L137-L142 → `rc_procd start_service "$@"`) e **SOBRESCREVER** `stop()` (L156-L163 → `stop_service "$@"`). Como `ark-clock-preserver` **não define `start_service()` nem `stop_service()`**, ele herda os stubs vazios `return 0` de `rc.common:L91-L97`. **Consequência comprovada:** tanto `boot`/`start` (restaurar horário) quanto `stop`/`shutdown` (gravar `/etc/ark-clock.epoch`) são **100% NO-OP / CÓDIGO MORTO** em todas as versões do OpenWrt 19.07–25.12!

### `save_clock()` (`root/etc/init.d/ark-clock-preserver:L13-L23`) — Nota: B
- **O que faz e papel arquitetural:** Grava o epoch Unix atual em `/etc/ark-clock.epoch` se o ano for `>= 2025` e `epoch >= 1735689600`.
- **Contrato / forma correta de chamar:** Helper interno sem argumentos; usa global `EPOCH_FILE="/etc/ark-clock.epoch"`. Sem saída; exit code `0`.
- **Chamadores reais e ordem:** `start()` (L37) e `stop()` (L43) — **ambos inalcançáveis atualmente** devido ao bug `USE_PROCD=0` (`L5B-P0-102`).
- **Auditoria de engenharia:** Variáveis `cur_epoch` e `cur_year` não são `local` (aceitável em init isolado, mas `local` é melhor prática). Escreve diretamente com `>` em `/etc/ark-clock.epoch` (Flash/overlayfs) sem escrita atômica (`tmp + mv`), arriscando arquivo vazio em corte de energia durante shutdown. Quanto a flash wear: só gravaria uma vez por shutdown/reboot (baixo desgaste).
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/etc/init.d/sysfixtime` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysfixtime): o OpenWrt já possui `sysfixtime` (`START=00`, `STOP=90`) que no boot busca o mtime mais recente de `/etc/*` e ajusta o relógio se `curtime < maxtime`. Gravar `/etc/ark-clock.epoch` no `stop()` (`STOP=02`) também atualiza o mtime em `/etc`, beneficiando o `sysfixtime` caso `ark-clock-preserver` realmente execute.
- **Sugestão (L5B-P2-116):** Usar `local` e escrita atômica (`tmp + mv`):
  ```sh
  # Antes (ark-clock-preserver:L21)
  printf '%s\n' "$cur_epoch" > "$EPOCH_FILE"

  # Depois
  printf '%s\n' "$cur_epoch" > "${EPOCH_FILE}.tmp" && mv -f "${EPOCH_FILE}.tmp" "$EPOCH_FILE"
  ```
  Impacto: evita arquivo truncado/corrompido em queda de energia durante desligamento.

### `start()` (`root/etc/init.d/ark-clock-preserver:L25-L40`) — Nota: D
- **O que faz e papel arquitetural:** Deveria restaurar o relógio do sistema no boot a partir de `/etc/ark-clock.epoch` (ou gravar o relógio atual se o arquivo não existir).
- **Contrato / forma correta de chamar:** Invocado via `/etc/rc.d/S01ark-clock-preserver boot` ou `/etc/init.d/ark-clock-preserver start`. Chamado por `99-ark-router-ntp-clock:L58`, `system.sh:L1950`, `doctor.sh:L2343`, `ezsetup.sh:L309`.
- **Chamadores reais e ordem:** `/etc/rc.common` (`boot()` → `start()`), `99-ark-router-ntp-clock:L58`, `system.sh:L1950`, `doctor.sh:L2343`, `ezsetup.sh:L309`. **Nenhum deles executa esta função por causa de `USE_PROCD=0`!**
- **Auditoria de engenharia:**
  1. **P0 (`L5B-P0-102`, `ark-clock-preserver:L9`):** `USE_PROCD=0` faz `rc.common:L121` sobrescrever `start()` com `rc_procd start_service "$@"`, tornando `start()` **100% morto**.
  2. **P1 (`L5B-P1-119`, `ark-clock-preserver:L31`):** Mesmo após remover `USE_PROCD=0`, a condição `if [ "$cur_year" -lt 2025 ] && [ "$saved_epoch" -ge 1735689600 ]` falha na maioria dos firmwares construídos em 2025/2026! Porque `S00sysfixtime` (`START=00`) roda **antes** de `S01ark-clock-preserver` (`START=01`) e avança o relógio para o mtime mais recente em `/etc` (já com ano `>= 2025`), fazendo `[ "$cur_year" -lt 2025 ]` ser **FALSO** e impedindo a restauração de um `$saved_epoch` mais novo! Deve comparar `[ "$cur_epoch" -lt "$saved_epoch" ]`.
  3. Além disso, `Makefile` `prerm` (`ArkCommonPrerm:L179`) esquece de listar `ark-clock-preserver`, e `Makefile` `postinst` não executa `99-ark-router-ntp-clock` nem habilita `ark-clock-preserver`.
- **Confronto com upstream:**
  - `openwrt/openwrt` `package/base-files/files/etc/rc.common:L30-L32,L91-L93,L119-L142` (`openwrt-24.10` / `openwrt-25.12`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common).
  - `openwrt/openwrt` `package/base-files/files/etc/init.d/sysfixtime:L4,L10-L18` (`openwrt-24.10`: https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysfixtime): compara `[ $curtime -lt $maxtime ]` e usa `date -s @$maxtime`.
  - Documentação procd: https://openwrt.org/docs/guide-developer/procd-init-scripts (scripts não-procd **não devem definir** `USE_PROCD`).
- **Sugestão (L5B-P0-102 e L5B-P1-119):** Remover `USE_PROCD=0` e comparar epochs diretamente (`cur_epoch < saved_epoch`):
  ```sh
  # Antes (ark-clock-preserver:L7-L9, L25-L34)
  START=01
  STOP=02
  USE_PROCD=0
  ...
  start() {
      cur_year="$(date +%Y 2>/dev/null || echo 0)"
      case "$cur_year" in ''|*[!0-9]*) cur_year=0 ;; esac
      if [ -f "$EPOCH_FILE" ]; then
          saved_epoch="$(cat "$EPOCH_FILE" 2>/dev/null | tr -d ' \r\n')"
          case "$saved_epoch" in ''|*[!0-9]*) saved_epoch=0 ;; esac
          if [ "$cur_year" -lt 2025 ] && [ "$saved_epoch" -ge 1735689600 ]; then
              date -u -s "@$saved_epoch" >/dev/null 2>&1

  # Depois
  START=01
  STOP=02
  ...
  start() {
      local cur_epoch saved_epoch
      cur_epoch="$(date +%s 2>/dev/null || echo 0)"
      case "$cur_epoch" in ''|*[!0-9]*) cur_epoch=0 ;; esac
      if [ -f "$EPOCH_FILE" ]; then
          saved_epoch="$(tr -d ' \r\n' < "$EPOCH_FILE" 2>/dev/null || echo 0)"
          case "$saved_epoch" in ''|*[!0-9]*) saved_epoch=0 ;; esac
          if [ "$saved_epoch" -ge 1735689600 ] && [ "$cur_epoch" -lt "$saved_epoch" ]; then
              date -u -s "@$saved_epoch" >/dev/null 2>&1
  ```
  Impacto: restaura o funcionamento real do Fake RTC Preserver no boot e evita falha quando `sysfixtime` já definiu ano `>= 2025`.

### `stop()` (`root/etc/init.d/ark-clock-preserver:L42-L45`) — Nota: D
- **O que faz e papel arquitetural:** Deveria invocar `save_clock` no desligamento/reboot (`K02ark-clock-preserver shutdown`) antes do `K90umount`.
- **Contrato / forma correta de chamar:** Invocado via `/etc/rc.d/K02ark-clock-preserver shutdown` ou `/etc/init.d/ark-clock-preserver stop`.
- **Chamadores reais e ordem:** `/etc/rc.common` (`shutdown()` → `stop()`), `ezsetup.sh:L311`.
- **Auditoria de engenharia:** **P0 (`L5B-P0-102`):** Sobrescrita pelo `rc.common:L156-L163` por causa de `USE_PROCD=0` (L9), **nunca executa `save_clock` no shutdown/reboot**!
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/etc/rc.common:L34-L36,L95-L97,L156-L163` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common) e `umount:L4` (`STOP=90`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/umount) — `STOP=02` é adequado para rodar antes de `K90umount` assim que `USE_PROCD=0` for removido.
- **Sugestão (L5B-P0-102):** Remover `USE_PROCD=0` na L9 (ou converter o script inteiro para `USE_PROCD=1` implementando `start_service()` e `stop_service()`). Impacto: habilita efetivamente o salvamento de timestamp no desligamento.

---

## 4. `root/etc/init.d/ark-safe-shutdown`

**Funções encontradas: 2 | Funções auditadas: 2/2**

> **ACHADO CRÍTICO DO ARQUIVO (`L5B-P0-103`):** Idêntico a `ark-clock-preserver`, a linha `9` declara `USE_PROCD=0`. No `/etc/rc.common:L121`, `[ -n "0" ]` é **VERDADEIRO**, sobrescrevendo tanto `start()` quanto `stop()` com stubs vazios `start_service()` / `stop_service()`. **Consequência comprovada:** a proteção inteira de desligamento seguro de unidades USB (`ark_safe_storage_reboot` — pausa do Transmission/Aria2, flush de telemetria Starlink/NetWatch, `killall -USR1 nlbwmon`, `sync` e `mount -o remount,ro /mnt/*`) **NUNCA É EXECUTADA** no `reboot` ou `poweroff`, nem a higienização IPv6 do boot!

### `start()` (`root/etc/init.d/ark-safe-shutdown:L11-L19`) — Nota: D
- **O que faz e papel arquitetural:** Deveria rodar no fim do boot (`START=99`) para executar `ark_cleanup_dhcpv6_orphans`, `ark_sanitize_wan6_config` e `ark_sanitize_lan_ipv6` de `common.sh`.
- **Contrato / forma correta de chamar:** Invocado via `/etc/rc.d/S99ark-safe-shutdown boot` (habilitado em `Makefile:L132,L155` e `99-ark-router-theme:L50`).
- **Chamadores reais e ordem:** `/etc/rc.common` (`boot()` → `start()`), `ezsetup.sh:L316`. **Inalcançável** por causa de `USE_PROCD=0`.
- **Auditoria de engenharia:** **P0 (`L5B-P0-103`, `ark-safe-shutdown:L9`):** Sobrescrita por `rc.common:L137-L142` devido a `USE_PROCD=0`. Além disso, há acoplamento arquitetural estranho: lógica de saneamento DHCPv6/WAN6/LAN IPv6 vive dentro do `start()` de um script chamado `ark-safe-shutdown` (se o usuário desativar o recurso `safe_shutdown` na UI, desabilita silenciosamente a limpeza IPv6 do boot!).
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/etc/rc.common:L121,L137-L142` (`openwrt-24.10` e `openwrt-25.12`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common).
- **Sugestão (L5B-P0-103):** Remover a linha `USE_PROCD=0` (L9):
  ```sh
  # Antes (ark-safe-shutdown:L7-L9)
  START=99
  STOP=05
  USE_PROCD=0

  # Depois
  START=99
  STOP=05
  ```
  Impacto: reativa imediatamente tanto o hook de boot quanto a proteção real de shutdown USB.

### `stop()` (`root/etc/init.d/ark-safe-shutdown:L21-L29`) — Nota: D
- **O que faz e papel arquitetural:** Deveria interceptar qualquer shutdown/reboot em `STOP=05` (muito antes de `K90umount`) para chamar `ark_safe_storage_reboot` (`common.sh:L1538-L1622`) — pausando Transmission/Aria2, enviando PADT PPPoE, descarregando telemetria Starlink/NetWatch/nlbwmon, executando `sync` e remontando `/mnt/*` como somente leitura (`ro`).
- **Contrato / forma correta de chamar:** Invocado via `/etc/rc.d/K05ark-safe-shutdown shutdown` ou `/etc/init.d/ark-safe-shutdown stop`.
- **Chamadores reais e ordem:** `/etc/rc.common` (`shutdown()` → `stop()`), `Makefile:L179-L180` (`ArkCommonPrerm`). **ATENÇÃO ao `prerm`:** ao corrigir `USE_PROCD=0`, observe que `Makefile:L179-L180` roda `/etc/init.d/ark-safe-shutdown stop` na desinstalação do pacote! Se `stop()` executar `ark_safe_storage_reboot`, **desinstalar `luci-app-ark-router` vai derrubar `nginx`/`ksmbd`/`transmission`, cortar PPPoE e remontar todos os discos `/mnt/*` como `ro` em um roteador ligado!** Por isso, a proteção de desligamento deve viver em `shutdown()` (ou verificar se está em shutdown), não no `stop()` genérico chamado durante uninstall!
- **Auditoria de engenharia:**
  1. **P0 (`L5B-P0-103`, `ark-safe-shutdown:L9`):** Sobrescrita por `rc.common:L156-L163` por causa de `USE_PROCD=0` → **nunca executa no shutdown/reboot!**
  2. **Risco latente pós-correção (`ark-safe-shutdown:L21` + `Makefile:L179-L180`):** Como `rc.common:L34-L36` define `shutdown() { stop; }`, implementar a rotina destrutiva (`remount,ro`, `ark_graceful_pppoe_teardown`) em `shutdown()` (e deixar `stop()` apenas fazendo `sync`) evita que um `stop` administrativo ou `prerm` derrube PPPoE e bloqueie discos USB em modo `ro` com o sistema em operação!
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/etc/rc.common:L34-L36,L121,L156-L163` e `package/base-files/files/etc/init.d/umount:L4` (`STOP=90`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/umount): procd executa `/etc/rc.d/K* shutdown` em ordem crescente (K05 antes de K90).
- **Sugestão (L5B-P0-103):** Remover `USE_PROCD=0` e mover `ark_safe_storage_reboot` para `shutdown()` (mantendo `stop()` seguro):
  ```sh
  # Antes (ark-safe-shutdown:L7-L9, L21-L29)
  START=99
  STOP=05
  USE_PROCD=0
  ...
  stop() {
      if [ -f /usr/lib/ark/common.sh ]; then
          . /usr/lib/ark/common.sh
          ark_safe_storage_reboot
      else
          sync; sync
      fi
  }

  # Depois
  START=99
  STOP=05
  ...
  shutdown() {
      if [ -f /usr/lib/ark/common.sh ]; then
          . /usr/lib/ark/common.sh
          ark_safe_storage_reboot
      else
          sync; sync
      fi
  }

  stop() {
      sync
  }
  ```
  Impacto: ativa proteção real de USB/armazenamento em todo shutdown/reboot e evita que `prerm` ou `service stop` derrube PPPoE/USB em runtime.

---

## 5. `root/etc/init.d/ark-speedify`

**Funções encontradas: 2 | Funções auditadas: 2/2**

*(Nota positiva: diferente dos scripts acima, `ark-speedify` **não** define `USE_PROCD=0`, portanto suas funções `start()` e `stop()` efetivamente executam via `rc.common`.)*

### `start()` (`root/etc/init.d/ark-speedify:L6-L12`) — Nota: C
- **O que faz e papel arquitetural:** Se `equipe_dashboard.speedify.autostart=1`, agenda em background um `sleep 25` seguido de `/usr/sbin/equipe-dashboard-control speedify-autostart-run`.
- **Contrato / forma correta de chamar:** Invocado no boot (`START=98`) ou via `/etc/init.d/ark-speedify start`. Grava log em `/tmp/ark-speedify-autostart.log`.
- **Chamadores reais e ordem:** `/etc/rc.common`, `root/usr/lib/ark/modules/speedify.sh` (auditado na Parte 2).
- **Auditoria de engenharia:**
  1. **P1 — Corrida entre `start()` (subshell `sleep 25`) e `stop()` (`ark-speedify:L8-L11`, L5B-P1-120):** O subshell `( sleep 25; equipe-dashboard-control speedify-autostart-run ) &` não grava seu próprio PID (ex.: `/tmp/ark-speedify-autostart.pid`). Se `stop` ou `restart` for chamado nos 25 segundos seguintes ao boot, o subshell continua vivo e **inicia o Speedify após o usuário tê-lo parado** (e em `restart`, cria dois subshells concorrentes).
  2. **Sem supervisão `procd` (`respawn`):** se o daemon `speedify` cair após iniciado, nunca é reiniciado automaticamente; e `sleep 25` fixo falha se a WAN demorar > 25s (ex.: PPPoE/modem 4G).
- **Confronto com upstream:** https://openwrt.org/docs/guide-developer/procd-init-scripts — recomenda `procd` com `procd_set_param respawn` e `service_triggers` (`procd_add_raw_trigger 'interface.*.up'`) em vez de `sleep` cego em subshell.
- **Sugestão (L5B-P1-120):** Gravar PID do agendador em `/tmp/ark-speedify-autostart.pid` (e encerrá-lo no `stop()`) para eliminar a corrida:
  ```sh
  # Antes (ark-speedify:L8-L11)
  (
      sleep 25
      /usr/sbin/equipe-dashboard-control speedify-autostart-run
  ) >/tmp/ark-speedify-autostart.log 2>&1 &

  # Depois
  stop
  (
      sleep 25
      [ "$(uci -q get equipe_dashboard.speedify.autostart || printf 0)" = 1 ] || exit 0
      /usr/sbin/equipe-dashboard-control speedify-autostart-run
  ) >/tmp/ark-speedify-autostart.log 2>&1 &
  printf '%s\n' "$!" > /tmp/ark-speedify-autostart.pid
  ```
  Impacto: evita inicialização fantasma do Speedify após `stop`/`restart` dentro da janela de 25s.

### `stop()` (`root/etc/init.d/ark-speedify:L14-L20`) — Nota: C
- **O que faz e papel arquitetural:** Tenta encerrar o daemon `speedify` lendo `/tmp/ark-speedify.pid` e executando `pkill -f '/speedify -d /etc/ark-router/speedify/runtime'`.
- **Contrato / forma correta de chamar:** Invocado em shutdown (`STOP=10`) ou via `/etc/init.d/ark-speedify stop` (`ezsetup.sh:L381`, `speedify.sh:L959`).
- **Chamadores reais e ordem:** `/etc/rc.common`, `ezsetup.sh:L381`, `speedify.sh:L959`. (Nota: `ark-speedify` está ausente da lista `for svc in ...` de `Makefile:L179` `ArkCommonPrerm`).
- **Auditoria de engenharia:**
  1. **P1 — Dependência de `pkill` ausente no OpenWrt stock + risco de PID reuse (`ark-speedify:L15-L19`, L5B-P1-121):**
     - Verificado em `openwrt/openwrt` `package/utils/busybox/Config-defaults.in` (`openwrt-24.10`): `CONFIG_BUSYBOX_DEFAULT_PKILL` é **`default n`**! Logo `pkill` **não existe no OpenWrt padrão**, tornando a linha 19 um no-op silencioso quando `/tmp/ark-speedify.pid` está ausente ou desatualizado.
     - Na L15-L17, `kill "$pid"` não verifica se `/proc/$pid/cmdline` realmente pertence ao processo `speedify` (risco de PID reuse matar outro daemon após crash do Speedify!) e não apaga `/tmp/ark-speedify.pid` nem envia `SIGKILL` após timeout caso ignore `SIGTERM`.
- **Confronto com upstream:** `openwrt/openwrt` `package/utils/busybox/Config-defaults.in` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in): `CONFIG_BUSYBOX_DEFAULT_PGREP=y`, `CONFIG_BUSYBOX_DEFAULT_PKILL=n`.
- **Sugestão (L5B-P1-121):** Cancelar o PID de autostart, validar `/proc/$pid/cmdline` antes de `kill`, limpar pidfile e usar `pgrep -f` (presente por padrão no BusyBox OpenWrt) em vez de `pkill`:
  ```sh
  # Antes (ark-speedify:L14-L20)
  stop() {
      pid="$(cat /tmp/ark-speedify.pid 2>/dev/null || true)"
      if [ -n "$pid" ]; then
          kill "$pid" >/dev/null 2>&1 || true
      fi
      pkill -f '/speedify -d /etc/ark-router/speedify/runtime' >/dev/null 2>&1 || true
  }

  # Depois
  stop() {
      local pid apid
      apid="$(cat /tmp/ark-speedify-autostart.pid 2>/dev/null || true)"
      case "$apid" in ''|*[!0-9]*) ;; *) kill "$apid" >/dev/null 2>&1 || true ;; esac
      rm -f /tmp/ark-speedify-autostart.pid
      pid="$(cat /tmp/ark-speedify.pid 2>/dev/null || true)"
      case "$pid" in
          ''|*[!0-9]*) ;;
          *)
              if [ -r "/proc/$pid/cmdline" ] && tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q 'speedify'; then
                  kill "$pid" >/dev/null 2>&1 || true
              fi
              ;;
      esac
      rm -f /tmp/ark-speedify.pid
      for pid in $(pgrep -f '/speedify -d /etc/ark-router/speedify/runtime' 2>/dev/null || true); do
          kill "$pid" >/dev/null 2>&1 || true
      done
  }
  ```
  Impacto: funciona em 100% dos firmwares OpenWrt sem `procps-ng-pkill`, evita matar PID reciclado e limpa o agendador pendente.

---

## 6. `root/etc/init.d/ark-zerotier-ram`

**Funções encontradas: 4 | Funções auditadas: 4/4**

### `boot()` (`root/etc/init.d/ark-zerotier-ram:L6-L8`) — Nota: B
- **O que faz e papel arquitetural:** Sobrescreve `boot()` do `rc.common` chamando `start_service` diretamente no boot (`START=19`, bem antes de `/etc/init.d/zerotier` que tem `START=90`).
- **Contrato / forma correta de chamar:** Invocado via `/etc/rc.d/S19ark-zerotier-ram boot`.
- **Chamadores reais e ordem:** `/etc/rc.common:L190` (`boot "$@"`). Habilitado em `Makefile:L133,L156`, `common.sh:L3127` e `vpn.sh:L159,L320`.
- **Auditoria de engenharia:** **Efeito colateral de `USE_PROCD=0` (`ark-zerotier-ram:L4`, L5B-P1-122):** Como `rc.common` não sobrescreve `boot()`, o boot escapa do bug por acidente chamando `start_service` direto — porém `USE_PROCD=0` continua ativando o bloco `[ -n "$USE_PROCD" ]` em `rc.common:L121`, fazendo `/etc/init.d/ark-zerotier-ram start` (chamado por `vpn.sh:L166`) executar `rc_procd start_service` e registrar um serviço vazio no `procd` via `ubus`!
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/files/etc/rc.common:L121-L142` (`openwrt-24.10`) e `openwrt/packages` `net/zerotier/files/etc/init.d/zerotier:L3` (`START=90`, https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier) — `START=19 < 90` garante descompactação antes do daemon ZeroTier.
- **Sugestão (L5B-P1-122):** Remover `USE_PROCD=0` na L4:
  ```sh
  # Antes (ark-zerotier-ram:L3-L4)
  START=19
  USE_PROCD=0

  # Depois
  START=19
  ```
  Impacto: evita sobrescrita de `start()`/`stop()` pelo `rc.common:L121` e elimina registro de serviço vazio no `procd`.

### `start()` (`root/etc/init.d/ark-zerotier-ram:L10-L12`) — Nota: C
- **O que faz e papel arquitetural:** Chama `start_service`.
- **Contrato / forma correta de chamar:** Invocado via `/etc/init.d/ark-zerotier-ram start` (`vpn.sh:L166`).
- **Chamadores reais e ordem:** `vpn.sh:L166`.
- **Auditoria de engenharia:** Por causa de `USE_PROCD=0` na L4, esta definição de `start()` é **sobrescrita** por `rc.common:L137` (código morto! O que roda é `rc_procd start_service`, que por acaso chama `start_service()`, mas chama `ubus call service set` desnecessariamente criando entrada vazia no `procd`).
- **Confronto com upstream:** `rc.common:L121,L137-L142` (https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common).
- **Sugestão (L5B-P1-122):** Remover `USE_PROCD=0` na L4 para que `start()` e `stop()` operem em modo init simples sem criar instância fantasma no `procd`.

### `start_service()` (`root/etc/init.d/ark-zerotier-ram:L14-L49`) — Nota: B
- **O que faz e papel arquitetural:** Em roteadores de baixa flash onde `/usr/bin/zerotier-one` não é binário real (é symlink), extrai `/etc/ark-router/zerotier-pkg.tar.gz` (ou `zerotier-libs.tar.gz`) para `/tmp` (RAM) e cria symlinks de `libstdc++.so.6` e `zerotier-one`.
- **Contrato / forma correta de chamar:** Sem argumentos; chamado por `boot()` / `start()`. Exit code `0`.
- **Chamadores reais e ordem:** `ark-zerotier-ram:L7,L11` e `rc.common:L138` (indiretamente via `USE_PROCD=0`).
- **Auditoria de engenharia:**
  1. Boa prática anti-flash-wear: checa `[ -e "/usr/lib/$lib_base" ]` antes de `ln -sf`, evitando reescrever overlayfs em boots subsequentes quando o symlink já existe e aponta para alvo válido em `/tmp`.
  2. **Defeito (`ark-zerotier-ram:L26,L40`):** não verifica o exit code de `tar -xzf` (se `/tmp` ficar sem espaço ou o arquivo estiver corrompido, prossegue silenciosamente e pode deixar symlinks quebrados ou sem aviso no syslog).
  3. **Defeito (`ark-zerotier-ram:L31-L34,L45-L47`):** se o symlink `/usr/lib/libstdc++.so.6` já existia como **symlink quebrado** apontando para uma versão antiga de `libstdc++.so.6.*` (pois `[ -e ]` testa existência do alvo, retorna falso para symlink quebrado, e `ln -sf` substitui), funciona bem — porém na L34 `[ -e /usr/bin/zerotier-one ]` só cria o symlink se `/tmp/usr/bin/zerotier-one` foi extraído? **Não!** L34 cria o symlink mesmo se `/tmp/usr/bin/zerotier-one` **não existir** (após `tar` falhar)!
  4. **Sysupgrade:** `/etc/ark-router/zerotier-pkg.tar.gz` não está em `conffiles` nem `/lib/upgrade/keep.d`, portanto não sobrevive a sysupgrade (aceitável pois o pacote `zerotier` também precisará ser reinstalado após sysupgrade).
- **Confronto com upstream:** `openwrt/packages` `net/zerotier/files/etc/init.d/zerotier:L3` (`START=90`, https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier); `openwrt/openwrt` `sbin/sysupgrade:L161-L167` (`keep.d`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade).
- **Sugestão (L5B-P2-117):** Verificar exit code do `tar -xzf` e existência de `/tmp/usr/bin/zerotier-one` antes de criar symlink e logar falha no syslog:
  ```sh
  # Antes (ark-zerotier-ram:L26, L34)
  tar -xzf /etc/ark-router/zerotier-pkg.tar.gz -C /tmp/ 2>/dev/null
  ...
  [ -e /usr/bin/zerotier-one ] || ln -sf /tmp/usr/bin/zerotier-one /usr/bin/zerotier-one

  # Depois
  if ! tar -xzf /etc/ark-router/zerotier-pkg.tar.gz -C /tmp/ 2>/dev/null; then
      logger -t ark-zerotier-ram "ERRO: falha ao extrair zerotier-pkg.tar.gz em /tmp (RAM insuficiente ou arquivo corrompido)"
      return 1
  fi
  ...
  if [ -f /tmp/usr/bin/zerotier-one ]; then
      chmod +x /tmp/usr/bin/zerotier-one 2>/dev/null || true
      [ -e /usr/bin/zerotier-one ] || ln -sf /tmp/usr/bin/zerotier-one /usr/bin/zerotier-one
  fi
  ```
  Impacto: evita symlinks quebrados e dá diagnóstico real em caso de falta de RAM no boot.

### `stop()` (`root/etc/init.d/ark-zerotier-ram:L51-L53`) — Nota: A
- **O que faz e papel arquitetural:** No-op (`return 0`), pois o script apenas prepara arquivos em `/tmp` no boot.
- **Contrato / forma correta de chamar:** Invocado via `/etc/init.d/ark-zerotier-ram stop`.
- **Chamadores reais e ordem:** `Makefile:L179-L180` (`ArkCommonPrerm`).
- **Auditoria de engenharia:** Sobrescrito por `rc.common:L156` enquanto `USE_PROCD=0` existir (L5B-P1-122); corrigido ao remover `USE_PROCD=0`.
- **Confronto com upstream:** `rc.common:L15-L17,L156`.
- **Sugestão:** Coberta por `L5B-P1-122`.

---

## 7. `root/etc/uci-defaults/99-ark-router-dhcp-sanitize`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (13/13 blocos lógicos)**

> **Observação de ciclo de vida (`openwrt/openwrt` `boot:L7-L17`, `uci-defaults`):** No boot nativo do OpenWrt, `uci_apply_defaults()` executa cada arquivo em `/etc/uci-defaults/*` e o **remove** se retornar `0`. Porém `Makefile:L142,L167` executa `/bin/sh /etc/uci-defaults/99-ark-router-dhcp-sanitize` no `postinst` **sem removê-lo**, fazendo-o rodar duas vezes (no `postinst` de cada instalação/upgrade E novamente no próximo boot!). Portanto, toda mutação aqui precisa ser estritamente idempotente e nunca destruir configurações de usuário ou de outros pacotes.

### Bloco 1 — Sanitização de hostnames DHCP e `dhcp.lan.force=1` (`99-ark-router-dhcp-sanitize:L1-L20`) — Nota: B
- **O que faz e papel arquitetural:** Sanitiza todas as chaves `dhcp.*.name` contra caracteres inválidos e força `dhcp.lan.force='1'` (evita desativação do servidor DHCP por detecção de rogue server).
- **Contrato / chamadores:** Executado no `postinst` (`Makefile:L142,L167`) e no boot (`etc/init.d/boot:L56`).
- **Auditoria de engenharia:**
  1. **L8:** `sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//'` corrige corretamente o escape `-\{2,\}` (diferente de `dmz_set:L206`), porém ainda aceita `_` (que viola RFC 1123 §2.1).
  2. **L5:** `grep -E '\.name='` casa qualquer seção em `/etc/config/dhcp` com `.name=` (não apenas `=host`).
  3. **L17-L20:** `dhcp.lan.force='1'` força DHCP ativo na LAN mesmo que o usuário tenha deixado `force=0` intencionalmente (ex.: router em modo Dumb AP ou rede corporativa onde rogue-check protege contra conflito DHCP!).
- **Confronto com upstream:** `dnsmasq.init:L561-L567` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init); RFC 1123 §2.1 (https://datatracker.ietf.org/doc/html/rfc1123).
- **Sugestão (L5B-P2-118):** Só definir `dhcp.lan.force='1'` se `dhcp.lan.ignore != '1'` e `dhcp.lan.force` estiver vazio; remover `_` da classe permitida em hostnames:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L8, L17-L20)
  clean_name="$(printf '%s' "$cur_name" | sed 's/[^a-zA-Z0-9_-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
  if [ "$(uci -q get dhcp.lan.force)" != "1" ]; then
      uci -q set dhcp.lan.force='1'
      changed=1
  fi

  # Depois
  clean_name="$(printf '%s' "$cur_name" | sed 's/[^a-zA-Z0-9-]/-/g; s/-\{2,\}/-/g; s/^-//; s/-$//')"
  if [ "$(uci -q get dhcp.lan.ignore || echo 0)" != "1" ] && [ -z "$(uci -q get dhcp.lan.force || true)" ]; then
      uci -q set dhcp.lan.force='1'
      changed=1
  fi
  ```
  Impacto: adere estritamente à RFC 1123 e respeita modos Dumb AP (`dhcp.lan.ignore=1`).

### Bloco 2 — Blindagem IPv6 / `odhcpd` RFC 9096 (`99-ark-router-dhcp-sanitize:L22-L78`) — Nota: C
- **O que faz e papel arquitetural:** Configura `dhcp.odhcpd.piodir='/tmp/odhcpd-piodir'`, limites de lifetime `45m`/`90m`, `ra_useleasetime='0'`, remove `managed-config`, adiciona `other-config`, define `ra_slaac='1'`, `ra_default='1'`, `ra_mininterval='20'`, `ra_maxinterval='60'`.
- **Contrato / chamadores:** Executado no `postinst` e `uci-defaults` do boot se `dhcp.lan.ra != disabled` e `equipe_dashboard.ipv6.mode != ipv4_only`.
- **Auditoria de engenharia:**
  1. **P1 — Semântica invertida de `ra_default='1'` (`99-ark-router-dhcp-sanitize:L68-L72`, L5B-P1-123):**
     O comentário na L68 afirma: `# Modo 1 (ra_default=1): anuncia como gateway padrao apenas se houver rota IPv6 default ativa na WAN`.
     **Confrontado diretamente com o código-fonte upstream do `odhcpd` (`src/router.c:L706-L719` e `README.md:L102`), é o OPOSTO:**
     - `ra_default=0` (padrão) verifica `parse_routes()` (só anuncia gateway padrão se houver rota default IPv6 ativa na WAN **e** prefixo público).
     - `ra_default=1` executa `if (iface->default_router) { default_route = true; }` (**ignora completamente a checagem de rota default IPv6 na WAN!**), anunciando o roteador como gateway IPv6 padrão mesmo sem rota IPv6 funcional na WAN, causando **blackhole de IPv6** (travamento de 20–30s em apps iOS/Android/macOS antes do fallback Happy Eyeballs para IPv4)!
  2. **L35 (`piodir='/tmp/odhcpd-piodir'`):** Em `/tmp` (`tmpfs`), os PIOs antigos são perdidos em um reboot do roteador (RFC 9096 §3.5 recomenda armazenamento que sobreviva a reinicializações curtas, embora `/tmp` seja aceitável para evitar flash wear em reconexões PPPoE sem reboot).
  3. **L73-L77 (`ra_mininterval=20`, `ra_maxinterval=60`):** valores agressivos (upstream default `200`/`600`), aumentam multicast Wi-Fi (wake-ups de bateria em dispositivos móveis).
- **Confronto com upstream:**
  - `openwrt/odhcpd` `README.md:L69,L100-L110` (https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md) e `src/router.c:L706-L719` (https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c): `ra_default`: `0` = default (checa rota default e prefixo público), `1` = ignora falta de rota default (`default_route = true`), `2` = ignora falta de rota default e de prefixo público (`valid_prefix = true`).
  - RFC 9096 §3.5 (https://datatracker.ietf.org/doc/html/rfc9096): `max_preferred_lifetime=45m` (2700s) e `max_valid_lifetime=90m` (5400s) estão perfeitamente aderentes à RFC 9096!
- **Sugestão (L5B-P1-123):** Usar `ra_default='0'` (comportamento real desejado pelo comentário da L68):
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L68-L72)
  # Modo 1 (ra_default=1): anuncia como gateway padrao apenas se houver rota IPv6 default ativa na WAN
  if [ "$(uci -q get dhcp.lan.ra_default)" != "1" ]; then
      uci -q set dhcp.lan.ra_default='1'
      changed=1
  fi

  # Depois
  # Modo 0 (ra_default=0, padrao odhcpd): anuncia como gateway padrao apenas se houver rota IPv6 default ativa na WAN e prefixo publico
  if [ "$(uci -q get dhcp.lan.ra_default)" = "1" ] || [ "$(uci -q get dhcp.lan.ra_default)" = "2" ]; then
      uci -q set dhcp.lan.ra_default='0'
      changed=1
  fi
  ```
  Impacto: evita blackhole IPv6 em clientes Apple/Android quando a WAN perde rota default IPv6.

### Bloco 3 — Remoção hardcoded de prefixo `*feca:e2a2*` em `network.lan.ip6addr` (`99-ark-router-dhcp-sanitize:L80-L92`) — Nota: A
- **O que faz e papel arquitetural:** Remove entradas residuais contendo `feca:e2a2` indevidamente injetadas em `network.lan.ip6addr`.
- **Contrato / chamadores:** Executado no `postinst` / boot.
- **Auditoria de engenharia:** Idempotente, seguro, só toca `network` quando encontra a substring específica. Único ponto de higiene: prefixo específico de ambiente/laboratório hardcoded no script global (`feca:e2a2`).
- **Confronto com upstream:** `uci del_list` / `uci delete` padrão OpenWrt.
- **Sugestão:** Nenhuma correção urgente (Nota A — migração pontual de legado).

### Bloco 4 — Otimização `cachesize`, `dnsforwardmax` e `use-stale-cache` (`99-ark-router-dhcp-sanitize:L94-L131`) — Nota: C
- **O que faz e papel arquitetural:** Ajusta `dhcp.@dnsmasq[0].cachesize`, `dnsforwardmax` e adiciona `use-stale-cache=3600` em `extraconftext` se suportado pelo `dnsmasq`.
- **Contrato / chamadores:** Executado no `postinst` e boot.
- **Auditoria de engenharia:**
  1. **P1 — Quebra contrato do AdGuard Home ao sobrescrever `cachesize=0` (`99-ark-router-dhcp-sanitize:L103-L107`, L5B-P1-124):**
     `if [ -z "$cur_cache" ] || [ "$cur_cache" -gt 10000 ] || [ "$cur_cache" -lt 1000 ]` sobrescreve `cachesize='0'` (configurado intencionalmente por `dns_turbo_save:L1146` e `network_capacity_save:L1487` quando AdGuard Home está ativo na porta 5335!) por `5000`/`10000` em toda atualização de pacote, reativando double-caching e quebrando estatísticas por cliente do AdGuard Home! Além disso, não valida se `$cur_cache` é inteiro (se não for, `[ ... -gt 10000 ]` emite erro em `ash`).
  2. **P2 — Grava chave UCI inexistente `dns_forward_max` (`99-ark-router-dhcp-sanitize:L113`, L5B-P2-119):** grava `dhcp.@dnsmasq[0].dns_forward_max=$target_fwd`, contradizendo diretamente `system.sh:L1208-L1212` e `L1484` que removem essa chave legada duplicada (confirmado em `dnsmasq.init:L1029`: a única chave válida é `dnsforwardmax`).
  3. **L119-L130 (`use-stale-cache=3600`):** preserva `cur_extraconf` existente antes de anexar — **correto** (melhor que `system.sh:L1204`).
- **Confronto com upstream:** `dnsmasq.init:L1028-L1029,L1183-L1184` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init); RFC 8767 (https://datatracker.ietf.org/doc/html/rfc8767).
- **Sugestão (L5B-P1-124 e L5B-P2-119):** Não sobrescrever `cachesize='0'` quando `127.0.0.1#5335` (AdGuard Home) estiver ativo, validar numericamente `cur_cache` e parar de gravar `dns_forward_max`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L103-L115)
  cur_cache="$(uci -q get dhcp.@dnsmasq[0].cachesize || true)"
  if [ -z "$cur_cache" ] || [ "$cur_cache" -gt 10000 ] || [ "$cur_cache" -lt 1000 ]; then
      uci -q set "dhcp.@dnsmasq[0].cachesize=$target_cache"
      changed=1
  fi
  ...
  if [ -z "$cur_fwd" ] || [ "$cur_fwd" -lt 500 ] 2>/dev/null; then
      uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$target_fwd"
      uci -q set "dhcp.@dnsmasq[0].dns_forward_max=$target_fwd"
      changed=1
  fi

  # Depois
  _agh_on=0
  uci -q get dhcp.@dnsmasq[0].server 2>/dev/null | grep -q '127\.0\.0\.1#5335' && _agh_on=1
  cur_cache="$(uci -q get dhcp.@dnsmasq[0].cachesize || true)"
  if [ "$_agh_on" = "0" ]; then
      case "$cur_cache" in
          ''|*[!0-9]*) uci -q set "dhcp.@dnsmasq[0].cachesize=$target_cache"; changed=1 ;;
          *) if [ "$cur_cache" -gt 10000 ] || [ "$cur_cache" -lt 1000 ]; then
                 uci -q set "dhcp.@dnsmasq[0].cachesize=$target_cache"; changed=1
             fi ;;
      esac
  fi
  ...
  if [ -z "$cur_fwd" ] || [ "$cur_fwd" -lt 500 ] 2>/dev/null; then
      uci -q set "dhcp.@dnsmasq[0].dnsforwardmax=$target_fwd"
      uci -q delete dhcp.@dnsmasq[0].dns_forward_max 2>/dev/null || true
      changed=1
  fi
  ```
  Impacto: protege integração AdGuard Home + dnsmasq em upgrades e elimina chave UCI fantasma `dns_forward_max`.

### Bloco 5 — Otimização `nlbwmon` `refresh_interval` (`99-ark-router-dhcp-sanitize:L133-L140`) — Nota: S
- **O que faz e papel arquitetural:** Ajusta `nlbwmon.@nlbwmon[0].refresh_interval` de `2s` (ou vazio) para `30s` e reinicia `nlbwmon`.
- **Contrato / chamadores:** Executado no `postinst` / boot se `/etc/config/nlbwmon` existir.
- **Auditoria de engenharia:** Idempotente, chama `uci commit nlbwmon` antes de reiniciar e usa a opção real `refresh_interval`.
- **Confronto com upstream:** `openwrt/packages` `net/nlbwmon/files/nlbwmon.config:L13` e `nlbwmon.init:L69` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nlbwmon/files/nlbwmon.init): default oficial é `30s`.

### Bloco 6 — Patch de `/etc/init.d/adguardhome`, `/etc/mwan3.user`, kill de processos e `adguardhome.yaml` (`99-ark-router-dhcp-sanitize:L141-L215`) — Nota: D
- **O que faz e papel arquitetural:** Injeta `--logfile` e circuit breaker em `/etc/init.d/adguardhome`, protege `/etc/mwan3.user` contra restart indevido, mata processos AdGuardHome se desabilitado e edita `/etc/adguardhome/adguardhome.yaml` redirecionando `querylog` e `statistics` para `/tmp/adguardhome/`.
- **Contrato / chamadores:** Executado no `postinst` e boot.
- **Auditoria de engenharia:**
  1. **P0 — AdGuard Home QUEBRADO após reboot e bloqueado pelo `ujail` em OpenWrt 25.12 (`99-ark-router-dhcp-sanitize:L206-L214`, L5B-P0-104):**
     - L207-L210 cria `/tmp/adguardhome` (em `tmpfs` volátil!) e reescreve `/etc/adguardhome/adguardhome.yaml` fixando `querylog.file_path: "/tmp/adguardhome/querylog.json"` e `statistics.file_path: "/tmp/adguardhome/stats.db"`.
     - **Mecanismo 1 (perda após reboot):** Nenhum script de boot no repositório recria `/tmp/adguardhome` (verificado por `rg -n '/tmp/adguardhome' root/`). Após o primeiro reboot, `/tmp/adguardhome` desaparece; o daemon rodando como usuário sem privilégios `adguardhome:adguardhome` falha ao abrir/criar `stats.db` e `querylog.json`.
     - **Mecanismo 2 (bloqueio de sandbox `ujail`):** No upstream `openwrt/packages` (`master` / OpenWrt 25.12, `adguardhome.init:L84-L91`), `adguardhome` executa dentro de `ujail` (`procd_add_jail adguardhome log procfs`) montando RW **apenas** `$config_dir` (`/etc/adguardhome`) e `$work_dir` (`/var/lib/adguardhome`) — **`/tmp/adguardhome` NÃO está montado no `ujail`!**
     - **Ironia arquitetural:** No OpenWrt (`package/base-files/Makefile:L223-L224`, `$(LN) tmp $(1)/var`), `/var` **já é symlink para `/tmp` (`tmpfs`, RAM)**! Portanto o `$work_dir` padrão (`/var/lib/adguardhome`) **já está em RAM** (zero desgaste de Flash!), é recriado + `chown` a cada start por `adguardhome.init:L59-L60`, e é montado RW no `ujail` na L87! Redirecionar para `/tmp/adguardhome` é desnecessário e destrutivo.
  2. **L142-L168 (Patch frágil de `/etc/init.d/adguardhome`):** Em `openwrt-24.10`, `adguardhome.init` usa `-c "$CONFIG_FILE"` (sem `--config`), logo L143 não casa nada; em `master`/`25.12`, já contém `--logfile syslog` (L71), logo L142 pula; e `sed -i` / `awk` em `/etc/init.d/adguardhome` corrompe propriedade do pacote em `apk verify`.
  3. **L191-L192:** usa `pkill -9 -f` (ausente no BusyBox stock, mas mitigado por `killall -9` na L190).
  4. **L214:** `chmod 644 /etc/adguardhome/adguardhome.yaml` torna o arquivo legível por qualquer usuário local (`world-readable`), quando `adguardhome.yaml` contém o **hash bcrypt da senha web** do AdGuard Home e `adguardhome.init:L56` restringe `/etc/adguardhome` a `0700`!
- **Confronto com upstream:**
  - `openwrt/packages` `net/adguardhome/files/adguardhome.init:L56-L91` (`master`: https://raw.githubusercontent.com/openwrt/packages/master/net/adguardhome/files/adguardhome.init; `openwrt-24.10`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init).
  - `openwrt/openwrt` `package/base-files/Makefile:L223-L224` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/Makefile): `/var -> tmp`.
- **Sugestão (L5B-P0-104):** Apontar `querylog.file_path` e `statistics.file_path` para dentro de `/var/lib/adguardhome` (que já é `tmpfs` via `/var -> /tmp`, recriado no `start_service` e montado RW no `ujail`) e restringir permissão para `600`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L207-L214)
  mkdir -p /tmp/adguardhome 2>/dev/null || true
  chown adguardhome:adguardhome /tmp/adguardhome 2>/dev/null || true
  awk '... "file_path: \"/tmp/adguardhome/querylog.json\"" ... "file_path: \"/tmp/adguardhome/stats.db\"" ...' /etc/adguardhome/adguardhome.yaml > /tmp/adg_tmp.yaml && mv /tmp/adg_tmp.yaml /etc/adguardhome/adguardhome.yaml 2>/dev/null || true
  chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
  chmod 644 /etc/adguardhome/adguardhome.yaml 2>/dev/null || true

  # Depois
  mkdir -p /var/lib/adguardhome/data 2>/dev/null || true
  awk '/^querylog:/{in_q=1} /^statistics:/{in_s=1} /^[^ ]/{if($1!="querylog:" && $1!="statistics:") {in_q=0; in_s=0}} in_q && /^[[:space:]]*file_path:/ {sub(/file_path:.*/, "file_path: \"/var/lib/adguardhome/data/querylog.json\"");} in_s && /^[[:space:]]*file_path:/ {sub(/file_path:.*/, "file_path: \"/var/lib/adguardhome/data/stats.db\"");} {print}' /etc/adguardhome/adguardhome.yaml > /etc/adguardhome/adguardhome.yaml.tmp && mv -f /etc/adguardhome/adguardhome.yaml.tmp /etc/adguardhome/adguardhome.yaml 2>/dev/null || true
  chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome 2>/dev/null || true
  chmod 600 /etc/adguardhome/adguardhome.yaml 2>/dev/null || true
  ```
  Impacto: mantém zero escrita em Flash (pois `/var` é `tmpfs`), sobrevive a reboots, funciona sob `ujail` em OpenWrt 25.12 e protege o hash de senha em `adguardhome.yaml`.

### Bloco 7 — Higienização de flag residual `adblock_cloud` (`99-ark-router-dhcp-sanitize:L217-L234`) — Nota: B
- **O que faz e papel arquitetural:** Limpa `equipe_perf.settings.adblock_cloud=0` se `dhcp.@dnsmasq[0].server` não contiver IPs conhecidos de bloqueadores DNS em nuvem.
- **Contrato / chamadores:** Executado no `postinst` / boot.
- **Auditoria de engenharia:** **Lista divergente de provedores (L221 vs `common.sh:L891` e `system.sh:L1110`):** L221 **esquece** `9.9.9.9`, `149.112.112.112` (Quad9), `76.76.2.*`/`76.76.10.*` (ControlD), `45.90.28.*`/`45.90.30.*` (NextDNS), `185.228.169.*` (CleanBrowsing secundário) e `127.0.0.1#5053`/`5054` (DoH)! Assim, em qualquer upgrade de pacote, usuários com Quad9, ControlD, NextDNS ou DoH cloud adblock têm `adblock_cloud` **zerado indevidamente**!
- **Confronto com upstream:** Inconsistência interna com `root/usr/lib/ark/common.sh:L891` e `root/usr/lib/ark/modules/system.sh:L1110`.
- **Sugestão (L5B-P2-120):** Alinhar o `case` da L221 exatamente à lista de `common.sh:L891`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L220-L221)
  case " $cur_dns_srv " in
      *" 1.1.1.2 "*|*" 1.0.0.2 "*|*" 1.1.1.3 "*|*" 1.0.0.3 "*|*" 94.140.14."* |*" 94.140.15."* |*" 208.67.222.123 "*|*" 208.67.220.123 "*|*" 185.228.168."* ) ;;

  # Depois
  case " $cur_dns_srv " in
      *" 127.0.0.1#5053"*|*" 127.0.0.1#5054"*|*" 1.1.1.2 "*|*" 1.0.0.2 "*|*" 1.1.1.3 "*|*" 1.0.0.3 "*|*" 94.140.14."* |*" 94.140.15."* |*" 208.67.222.123 "*|*" 208.67.220.123 "*|*" 185.228.168."* |*" 185.228.169."* |*" 9.9.9.9 "*|*" 149.112.112.112 "*|*" 76.76.2."* |*" 76.76.10."* |*" 45.90.28."* |*" 45.90.30."* ) ;;
  ```
  Impacto: impede que upgrades apaguem `adblock_cloud=1` para usuários de Quad9, ControlD, NextDNS ou DoH.

### Bloco 8 — Higienização `swconfig` legado (`99-ark-router-dhcp-sanitize:L236-L306`) — Nota: B
- **O que faz e papel arquitetural:** Repara `switch_vlan` 2 com portas `02 *`, remove `config device` (`eth0`/`eth0.*`) conflitantes com `swconfig` e limpa `device_mtu=1508`/`mtu=1492` quando o driver não suporta Baby Jumbo.
- **Contrato / chamadores:** Carrega `common.sh` (L240); pula em QSDK ECM, Acer Predator T7 e placas com `switch1`.
- **Auditoria de engenharia:**
  1. **L269-L277 (Potencial quebra em OpenWrt 21.02–24.10 com `swconfig` + `netifd` moderno):** Em vários alvos `ath79`/`ar71xx`/`ramips` modernos que ainda usam `swconfig`, o `netifd` usa legitimamente seções `config device` (`name='eth0'` ou `eth0.2`) para definir `macaddr`, `mtu` ou `igmp_snooping`. Deletar **toda** seção `config device` cujo `name` seja `eth0` ou `eth0.*` (sem checar `type=8021q` conforme o comentário da L238 promete!) apaga configurações válidas de MAC/MTU do usuário!
  2. Demais proteções (QSDK/T7 skip, verificação de `autowan.wan_to_lan`, `ark_dev_supports_mtu`) estão bem pensadas.
- **Confronto com upstream:** `netifd` UCI `config device` (OpenWrt 21.02+) — o próprio comentário da L238 diz `com type=8021q`, mas o código L270-L276 não testa `type=8021q`.
- **Sugestão (L5B-P2-121):** Verificar `type=8021q` antes de deletar `network.$dsec`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L270-L276)
  dname="$(uci -q get "network.$dsec.name" || true)"
  case "$dname" in
      eth0|eth0.*)
          uci -q delete "network.$dsec"
          net_fixed=1
          ;;
  esac

  # Depois
  dname="$(uci -q get "network.$dsec.name" || true)"
  dtype="$(uci -q get "network.$dsec.type" || true)"
  if [ "$dtype" = "8021q" ]; then
      case "$dname" in
          eth0|eth0.*)
              uci -q delete "network.$dsec"
              net_fixed=1
              ;;
      esac
  fi
  ```
  Impacto: preserva configurações válidas de MAC/MTU em `config device` para alvos `swconfig` modernos.

### Bloco 9 — Substituição do symlink `/usr/bin/wget` por wrapper `uclient-fetch -4` (`99-ark-router-dhcp-sanitize:L308-L319`) — Nota: D
- **O que faz e papel arquitetural:** Quando `/usr/bin/wget` é symlink e `/bin/uclient-fetch` existe, remove `/usr/bin/wget` e cria um script wrapper que força `/bin/uclient-fetch -4 "$@"` quando não há rota default IPv6.
- **Contrato / chamadores:** Executado no `postinst` e boot.
- **Auditoria de engenharia:**
  1. **P0 — Destrói `wget-ssl` (GNU wget), quebra flags GNU (como `--bind-address` em `system.sh:L2138`), quebra URLs IPv6 locais e corrompe `ALTERNATIVES` de `apk`/`opkg` (`99-ark-router-dhcp-sanitize:L309-L319`, L5B-P0-105):**
     - Verificado nos Makefiles upstream do OpenWrt: **`wget-ssl`** (`openwrt/packages` `net/wget/Makefile:L50`) instala `ALTERNATIVES:=300:/usr/bin/wget:/usr/libexec/wget-ssl` (ou seja, `/usr/bin/wget` **É um symlink**!), e `uclient-fetch` (`package/libs/uclient/Makefile:L36`) é parte da imagem base (ou seja, `/bin/uclient-fetch` **SEMPRE existe**!).
     - Portanto, `[ -L /usr/bin/wget ] && [ -x /bin/uclient-fetch ]` é **VERDADEIRO mesmo quando o usuário instalou GNU `wget-ssl`**! O script faz `rm -f /usr/bin/wget` e substitui silenciosamente GNU `wget-ssl` por `/bin/uclient-fetch`, quebrando todas as opções exclusivas do GNU wget (incluindo `--bind-address=$source_ip` usado pelo próprio `system.sh:L2138`, `--tries`, `--header` múltiplo e download recursivo).
     - Mesmo quando `/usr/bin/wget` apontava para `/bin/uclient-fetch`: forçar `-4` sempre que `ip -6 route show default` estiver vazio **quebra explicitamente `wget -6 ...` e requisições a endereços IPv6 locais (`http://[::1]/`, `http://[fd00::1]/`, `http://[fe80::...]/`)** em redes sem rota default IPv6!
     - Por fim, substituir um arquivo gerenciado pelo sistema de `ALTERNATIVES` do `apk`/`opkg` quebra atualizações e `apk verify`.
- **Confronto com upstream:**
  - `openwrt/packages` `net/wget/Makefile:L50` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/wget/Makefile): `ALTERNATIVES:=300:/usr/bin/wget:/usr/libexec/wget-ssl`.
  - `openwrt/openwrt` `package/libs/uclient/Makefile:L36` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/libs/uclient/Makefile): `ALTERNATIVES:=200:/usr/bin/wget:/bin/uclient-fetch`.
  - `openwrt/uclient` `uclient-fetch.c:L655-L676,L700` (https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c): `uclient-fetch` não aceita `--bind-address` e interpreta `-4` sobrescrevendo o endereço de destino para `AF_INET`.
- **Sugestão (L5B-P0-105):** **Remover completamente** a sobrescrita de `/usr/bin/wget` (L309-L319) e tratar fallback IPv4 apenas dentro dos helpers do ARK (`ark_wget_tls` / `ark_uclient_tls` em `common.sh`), ou, no mínimo, verificar `[ "$(readlink /usr/bin/wget)" = "/bin/uclient-fetch" ]` e nunca injetar `-4` se os argumentos contiverem `-6` ou URL com `[` (IPv6 literal):
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L309-L319)
  if [ -L /usr/bin/wget ] && [ -x /bin/uclient-fetch ]; then
      rm -f /usr/bin/wget
      cat << 'WEOF' > /usr/bin/wget
  ...
  WEOF
      chmod 0755 /usr/bin/wget
  fi

  # Depois
  # Nao sobrescrever /usr/bin/wget (gerenciado por ALTERNATIVES do apk/opkg: wget-ssl vs uclient-fetch).
  # Em vez disso, o fallback IPv4 sem rota default IPv6 deve ficar encapsulado em ark_uclient_tls() (common.sh).
  ```
  Impacto: preserva GNU `wget-ssl`, restaura `--bind-address` em Multi-WAN, não quebra IPv6 ULA/link-local e mantém integridade de pacotes `apk`/`opkg`.

### Bloco 10 — Auto-reparo de SSIDs 5G/2.4G invertidos (`99-ark-router-dhcp-sanitize:L321-L345`) — Nota: A
- **O que faz e papel arquitetural:** Se `radio0` for 5 GHz (`11a`/`5g`) e `radio1` for 2,4 GHz (`11g`/`11b`/`2g`), e `default_radio1.ssid` contiver `5G`/`5g` enquanto `default_radio0.ssid` não contiver, troca os SSIDs entre as duas seções.
- **Contrato / chamadores:** Executado no `postinst` / boot.
- **Auditoria de engenharia:** Criterioso (verifica ambos os radios e a ausência de `5G` no `s0`), idempotente. Ponto menor: se `s0` e `s1` tinham senhas (`key`) ou `encryption` diferentes, troca apenas o `ssid` sem trocar as credenciais (raro em primeiro setup, mas pode surpreender em upgrade se o usuário nomeou uma rede 2.4G com "5G" propositalmente).
- **Confronto com upstream:** `wireless.radio*.band` (`5g`/`2g` em OpenWrt 21.02+) e `hwmode` (`11a`/`11g` em 19.07) — compatibilidade de versões correta.
- **Sugestão:** Nenhuma correção crítica (Nota A).

### Bloco 11 — Limpeza de arquivos órfãos `nftables.d`, `ark_priority_*`, `guest_forwarding` e `pppd debug` (`99-ark-router-dhcp-sanitize:L347-L372`) — Nota: S
- **O que faz e papel arquitetural:** Remove artefatos legados `20-mss-clamping.nft`/AppleDouble `._*` de `/etc/nftables.d/`, amplia regras `ark_priority_*` de `ipv4` para `any`, remove duplicata `firewall.guest_forwarding` quando `guest_wan` existe e limpa `network.wan*.debug=1`.
- **Contrato / chamadores:** Executado no `postinst` / boot.
- **Auditoria de engenharia:** POSIX puro, idempotente, só faz `uci commit` quando houve mudança real (`fw_sanitized=1` / `_dbg_dirty=1`), sem escrita desnecessária em Flash.
- **Confronto com upstream:** `firewall4` carrega `/etc/nftables.d/*.nft`, onde arquivos AppleDouble `._*.nft` quebram o parser `nft` — remoção preventiva é excelente.

### Bloco 12 — Proteção contra `nptv6`/`masq6=1` preso em Single-WAN (`99-ark-router-dhcp-sanitize:L374-L395`) — Nota: A
- **O que faz e papel arquitetural:** Se houver menos de 2 WANs IPv4 ativas e `equipe_dashboard.ipv6.mode=nptv6`, reverte para `dual_stack` e remove `masq6=1` da zona WAN no firewall.
- **Contrato / chamadores:** Executado no `postinst` / boot.
- **Auditoria de engenharia:** Lógica clara, porém na L376 verifica apenas `wan wan2 wan3 wan4` (se o usuário tiver uma 2ª WAN com nome `wwan`, `starlink` ou `modem`, `active_wans_cnt` conta apenas `1` e pode desativar NPTv6 proposital!).
- **Confronto com upstream:** `firewall4` `zone.masq6` (`fw4.uc`); em Single-WAN com PD nativo, `masq6=1` de fato quebra conectividade IPv6 direta e offload.
- **Sugestão (L5B-P2-122):** Incluir todas as interfaces da zona `wan` do firewall na contagem de WANs ativas antes de reverter `nptv6`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L376)
  for w in wan wan2 wan3 wan4; do

  # Depois
  wan_ifaces="$(uci -q show firewall 2>/dev/null | sed -n 's/^firewall\.\([^.=]*\)\.name=.wan.$/\1/p' | while read -r z; do uci -q get "firewall.$z.network" 2>/dev/null; done)"
  for w in ${wan_ifaces:-wan wan2 wan3 wan4}; do
  ```
  Impacto: evita desativar NPTv6 em setups Multi-WAN que utilizam interfaces como `wwan`, `starlink` ou `modem`.

### Bloco 13 — Higienização de filas SQM/CAKE e limpeza de caches `/tmp` (`99-ark-router-dhcp-sanitize:L397-L506`) — Nota: B
- **O que faz e papel arquitetural:** Normaliza `iqdisc_opts` e `eqdisc_opts` das filas SQM (`diffserv4`, `nat`, `dual-dsthost`/`dual-srchost`, `wash`, `ingress`, `rtt`, `memlimit`, `no-split-gso` em QSDK ECM), desabilita `flow_offloading`/`flow_offloading_hw` se SQM ativo, deleta flowtable `inet fw4 ft` e limpa caches `/tmp/ark-*.cache`.
- **Contrato / chamadores:** Executado no `postinst` / boot; retorna `exit 0`.
- **Auditoria de engenharia:**
  1. **L440-L487 (Escopo de `qdisc` não verificado!):** O loop itera sobre **todas** as seções `config queue` em `/etc/config/sqm` sem checar se `sqm.$sq.qdisc` é `cake` (ou `cake_mq`)! Se o usuário configurou `fq_codel` (ex.: `ark_hfsc_fqcodel.qos` ou `simple.qos`), injetar `nat dual-dsthost wash ingress memlimit ...` em `iqdisc_opts`/`eqdisc_opts` **quebra completamente `tc qdisc add ... fq_codel`** (opções inválidas para `fq_codel`)!
  2. **L493-L501 (Violação de preservação de estado `saved_*` / AL-ARK-017):** Ao detectar `sqm_is_on=1` com `flow_offloading=1`, zera `firewall.@defaults[0].flow_offloading='0'` e `flow_offloading_hw='0'` **sem capturar o snapshot `ark_offload_snapshot` (`saved_*`)**, quebrando a restauração quando o usuário desativar o SQM depois!
  3. **L444:** `sed 's/\bbesteffort\b/diffserv4/g'` usa `\b` (extensão GNU em BRE, menos portável em BusyBox antigo).
- **Confronto com upstream:** `tohojo/sqm-scripts` (`simple.qos` com `fq_codel` rejeita parâmetros exclusivos de `sch_cake.c`: `nat`, `dual-dsthost`, `wash`, `memlimit`). Guardrail do projeto `AL-ARK-017` exige `ark_offload_snapshot` antes de alterar `flow_offloading`.
- **Sugestão (L5B-P1-125):** Filtrar apenas filas cujo `qdisc` seja `cake`/`cake_mq` (ou vazio) e chamar `ark_offload_snapshot` antes de zerar `flow_offloading`:
  ```sh
  # Antes (99-ark-router-dhcp-sanitize:L425-L426, L496-L498)
  for sq in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
      [ "$(uci -q get "sqm.$sq.enabled")" = "1" ] && sqm_is_on=1
  ...
  uci -q set firewall.@defaults[0].flow_offloading='0'
  uci -q set firewall.@defaults[0].flow_offloading_hw='0'

  # Depois
  for sq in $(uci -q show sqm 2>/dev/null | sed -n 's/^sqm\.\([^.=]*\)=queue$/\1/p'); do
      [ "$(uci -q get "sqm.$sq.enabled")" = "1" ] && sqm_is_on=1
      _sq_qdisc="$(uci -q get "sqm.$sq.qdisc" 2>/dev/null || echo cake)"
      case "$_sq_qdisc" in cake|cake_mq) ;; *) continue ;; esac
  ...
  command -v ark_offload_snapshot >/dev/null 2>&1 && ark_offload_snapshot
  uci -q set firewall.@defaults[0].flow_offloading='0'
  uci -q set firewall.@defaults[0].flow_offloading_hw='0'
  ```
  Impacto: impede quebra de filas SQM baseadas em `fq_codel`/`hfsc` e preserva `saved_*` de offload conforme AL-ARK-017.

---

## 8. `root/etc/uci-defaults/99-ark-router-leds`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (3/3 blocos lógicos)**

### Bloco 1 — Criação de `/etc/hotplug.d/iface/99-ark-led-wan` (`99-ark-router-leds:L5-L17`) — Nota: B
- **O que faz e papel arquitetural:** Sobrescreve `/etc/hotplug.d/iface/99-ark-led-wan` com um hook que dispara `/usr/sbin/equipe-dashboard-control update-wan-led &` em eventos `ifup`/`ifdown` de `wan*`, `lan` ou `rescue`.
- **Auditoria de engenharia:** **Duplicação + falta de debounce:** O arquivo `root/etc/hotplug.d/iface/99-ark-led-wan` **já é empacotado estaticamente** no repositório (com conteúdo idêntico!). Reescrevê-lo no `uci-defaults` provoca escrita desnecessária em overlayfs (`flash wear` extra no `postinst`) e o hook não possui debounce/lock (múltiplos `ifup`/`ifdown` simultâneos em Multi-WAN geram corridas de escrita nos sysfs de LED).
- **Confronto com upstream:** `openwrt/openwrt` hotplug `iface` (https://openwrt.org/docs/guide-user/base-system/hotplug).

### Bloco 2 — Criação de `/etc/hotplug.d/net/99-ark-led-wan` (`99-ark-router-leds:L19-L28`) — Nota: B
- **O que faz e papel arquitetural:** Sobrescreve `/etc/hotplug.d/net/99-ark-led-wan` disparando `update-wan-led &` em `add`/`remove`/`change` de qualquer netdev fora da lista de exclusão.
- **Auditoria de engenharia:**
  1. **Drift com o arquivo empacotado:** O arquivo empacotado `root/etc/hotplug.d/net/99-ark-led-wan:L4` testa `${INTERFACE:-}`, enquanto `99-ark-router-leds:L23` sobrescreve com `${INTERFACE:-${DEVICENAME:-}}` — divergência entre duas cópias do mesmo hotplug!
  2. **Tempestade de hotplug no boot (`99-ark-router-leds:L22-L26`, L5B-P1-126):** Eventos `net` (`add`/`change`) disparam para **cada porta DSA, VLAN, interface virtual e carrier change** durante o boot. Sem debounce nem lock, cada evento faz fork de `/usr/sbin/equipe-dashboard-control update-wan-led` em background (que carrega `common.sh`, `system.sh`, `led.sh`, `system_hardware_leds.sh` — milhares de linhas de shell em paralelo!), consumindo picos de CPU/RAM e correndo na escrita de `/sys/class/leds/*`.
- **Sugestão (L5B-P1-126):** Remover a geração duplicada dos hotplugs em `99-ark-router-leds:L5-L28` e adicionar debounce via lockdir com timestamp em `root/etc/hotplug.d/net/99-ark-led-wan`:
  ```sh
  # Antes (99-ark-router-leds:L19-L28)
  cat << 'EOF' > /etc/hotplug.d/net/99-ark-led-wan
  ...
  /usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 &
  EOF

  # Depois (apenas no arquivo empacotado root/etc/hotplug.d/net/99-ark-led-wan)
  mkdir /tmp/ark-led-wan.lock 2>/dev/null || exit 0
  (
      sleep 1
      /usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 || true
      rmdir /tmp/ark-led-wan.lock 2>/dev/null || true
  ) </dev/null >/dev/null 2>&1 &
  ```
  Impacto: elimina escrita duplicada em Flash e evita tempestade de forks concorrentes durante o boot.

### Bloco 3 — Calibração e aplicação forçada de `set-led-preset smart` (`99-ark-router-leds:L30-L37`) — Nota: C
- **O que faz e papel arquitetural:** Executa `led-calibrate-curves`, `set-led-preset smart` e `update-wan-led`.
- **Contrato / chamadores:** Executado no `postinst` (`Makefile:L140,L165`) **a cada instalação ou atualização de pacote**, além do primeiro boot via `/etc/init.d/boot`.
- **Auditoria de engenharia:** **P1 — Sobrescreve preset de LED escolhido pelo usuário em todo upgrade (`99-ark-router-leds:L33`, L5B-P1-127):** Como `Makefile:L140,L165` chama `99-ark-router-leds` em toda atualização e a L33 chama `set-led-preset smart` **sem verificar se o usuário já escolheu outro preset** (ex.: `night` / modo escuro no quarto, ou cor RGB customizada), toda atualização do ARK Router **acende os LEDs de volta no modo `smart`**, violando a preservação de estado do usuário!
- **Confronto com upstream:** https://openwrt.org/docs/guide-developer/uci-defaults — scripts `uci-defaults` não devem sobrescrever escolhas já persistidas pelo usuário.
- **Sugestão (L5B-P1-126 e L5B-P1-127):** Eliminar geração duplicada dos hotplugs (manter apenas os arquivos empacotados em `root/etc/hotplug.d/`, adicionando debounce simples via timestamp/mkdir em `/tmp`) e só aplicar `set-led-preset smart` se nenhum preset prévio estiver configurado em UCI:
  ```sh
  # Antes (99-ark-router-leds:L31-L35)
  if [ -x /usr/sbin/equipe-dashboard-control ]; then
      /usr/sbin/equipe-dashboard-control led-calibrate-curves >/dev/null 2>&1 || true
      /usr/sbin/equipe-dashboard-control set-led-preset smart >/dev/null 2>&1 || true
      /usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 || true
  fi

  # Depois
  if [ -x /usr/sbin/equipe-dashboard-control ]; then
      /usr/sbin/equipe-dashboard-control led-calibrate-curves >/dev/null 2>&1 || true
      cur_preset="$(uci -q get equipe_dashboard.leds.preset || uci -q get equipe_dashboard.main.led_preset || true)"
      if [ -z "$cur_preset" ]; then
          /usr/sbin/equipe-dashboard-control set-led-preset smart >/dev/null 2>&1 || true
      fi
      /usr/sbin/equipe-dashboard-control update-wan-led >/dev/null 2>&1 || true
  fi
  ```
  Impacto: preserva modo noturno/customizado do usuário em upgrades e reduz forks/corridas de LED no boot.

---

## 9. `root/etc/uci-defaults/99-ark-router-ntp-clock`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (5/5 blocos lógicos)**

### Bloco 1 — Higiene de fuso horário (`99-ark-router-ntp-clock:L5-L19`) — Nota: A
- **O que faz e papel arquitetural:** Se o fuso estiver no default virgem `UTC` (ou vazio), define `America/Sao_Paulo` (`<-03>3`); se contiver strings antigas `BRT3BRST*` (horário de verão extinto), corrige para `<-03>3`.
- **Auditoria de engenharia:** Boa "regra de não-intervenção" (respeita fusos customizados diferentes de `UTC` e `BRT3BRST*`). Ponto menor: presume Brasil (`America/Sao_Paulo`) para qualquer instalação virgem em `UTC` (adequado ao público-alvo principal, mas notável em deployments internacionais; `ntp_sync_browser` permite ajustar depois).
- **Confronto com upstream:** `<-03>3` é a string POSIX TZ oficial da IANA `tzdata` para `America/Sao_Paulo` após 2019 (sem DST).

### Bloco 2 — Ativação de `sysntpd` como servidor (`99-ark-router-ntp-clock:L21-L24`) — Nota: B
- **O que faz e papel arquitetural:** Habilita `system.ntp.enabled='1'` e `system.ntp.enable_server='1'`.
- **Auditoria de engenharia:** Mesmo detalhe de `ntp_configure_smart()`: ativa `enable_server='1'` **sem** `system.ntp.interface='lan'`, fazendo `busybox ntpd -l` escutar em `0.0.0.0:123` e `[::]:123` (todas as interfaces, em vez de restringir à LAN).
- **Confronto com upstream:** `openwrt/openwrt` `package/utils/busybox/files/sysntpd:L57-L67` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/sysntpd).
- **Sugestão (L5B-P2-123):** Restringir o servidor NTP local à LAN se não houver interface configurada:
  ```sh
  # Antes (99-ark-router-ntp-clock:L22-L24)
  uci -q set system.ntp=timeserver
  uci -q set system.ntp.enabled='1'
  uci -q set system.ntp.enable_server='1'

  # Depois
  uci -q set system.ntp=timeserver
  uci -q set system.ntp.enabled='1'
  uci -q set system.ntp.enable_server='1'
  [ -n "$(uci -q get system.ntp.interface || true)" ] || uci -q set system.ntp.interface='lan'
  ```
  Impacto: reduz superfície de exposição UDP/123 na WAN.

### Bloco 3 — Pool NTP de alta disponibilidade (`99-ark-router-ntp-clock:L26-L38`) — Nota: S
- **O que faz e papel arquitetural:** Substitui a lista de servidores NTP por `a.st1.ntp.br`, `b.st1.ntp.br`, `time.cloudflare.com`, `time.google.com` **somente** se os servidores atuais contiverem `openwrt.pool.ntp.org` ou estiverem vazios, e faz `uci commit system`.
- **Auditoria de engenharia:** Exemplar em preservação de escolha do usuário e idempotência.

### Bloco 4 — Interceptação NTP UDP/123 no firewall (`99-ark-router-ntp-clock:L40-L53`) — Nota: A
- **O que faz e papel arquitetural:** Cria regra `firewall.ark_ntp_intercept` (`redirect` LAN UDP/123 → porta 123 do roteador) se ainda não existir.
- **Auditoria de engenharia:** Idempotente (`if ! uci -q get firewall.ark_ntp_intercept`), preserva se o usuário desativou (`enabled='0'`). Observação de integração: `Makefile:L138-L142,L163-L167` **esquece de chamar `99-ark-router-ntp-clock` no `postinst`** (ele só roda no próximo boot via `/etc/init.d/boot`!).
- **Confronto com upstream:** `openwrt/firewall4` `fw4.uc:L2950-L3012` (https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc): `redirect` com `target=DNAT`, `src=lan`, `dest_port=123` sem `dest_ip` gera regra `redirect` local válida em `fw4` e `fw3`.

### Bloco 5 — Habilitação de `ark-clock-preserver` (`99-ark-router-ntp-clock:L55-L61`) — Nota: C
- **O que faz e papel arquitetural:** Habilita e inicia `/etc/init.d/ark-clock-preserver` e encerra com `exit 0`.
- **Auditoria de engenharia:** O código deste bloco em si é correto, porém **na prática falha silenciosamente** porque `/etc/init.d/ark-clock-preserver` possui `USE_PROCD=0` (`L5B-P0-102`) tornando `start` e `stop` no-ops, e porque `Makefile` `postinst` não executa `99-ark-router-ntp-clock` imediatamente na instalação do pacote.
- **Confronto com upstream:** https://openwrt.org/docs/guide-developer/uci-defaults (exit `0` garante remoção pelo `/etc/init.d/boot`).

---

## 10. `root/etc/uci-defaults/99-ark-router-uhttpd`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (4/4 blocos lógicos)**

### Bloco 1 — `ubus_prefix='/ubus'` (`99-ark-router-uhttpd:L4-L10`) — Nota: S
- **O que faz e papel arquitetural:** Se `/etc/config/uhttpd` e `/usr/lib/uhttpd_ubus.so` existirem, garante `uhttpd.main.ubus_prefix='/ubus'`.
- **Auditoria de engenharia:** Seguro, idempotente, checa o plugin `/usr/lib/uhttpd_ubus.so` antes de alterar.
- **Confronto com upstream:** `uhttpd.init:L154` (`-u /ubus`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init) e https://openwrt.org/docs/guide-user/services/webserver/uhttpd.

### Bloco 2 — Sanitização de `ubus_socket` (`99-ark-router-uhttpd:L11-L28`) — Nota: A
- **O que faz e papel arquitetural:** Se `uhttpd.main.ubus_socket` apontar para caminho inexistente, redireciona para `/var/run/ubus/ubus.sock`, `/var/run/ubus.sock` ou remove a opção para usar o default compilado.
- **Auditoria de engenharia:** Cuidado de compatibilidade útil entre OpenWrt 19.07 (`/var/run/ubus.sock`) e 21.02+ (`/var/run/ubus/ubus.sock`). Detalhe menor: se rodar no boot (`S10boot`, antes de `ubusd` criar o socket caso não esteja pronto ainda — embora no OpenWrt `procd` inicie `ubusd` antes de `S10boot`), removeria `ubus_socket` para cair no default compilado (que é seguro!).
- **Confronto com upstream:** `uhttpd.config:L70` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config): `# option ubus_socket /var/run/ubus/ubus.sock`.

### Bloco 3 — Symlink de compatibilidade de `ubus.sock` (`99-ark-router-uhttpd:L30-L36`) — Nota: C
- **O que faz e papel arquitetural:** Cria symlink de compatibilidade entre `/var/run/ubus/ubus.sock` e `/var/run/ubus.sock` em ambos os sentidos.
- **Auditoria de engenharia:**
  1. **P1 — Contradição lógica / código morto no `elif` (`99-ark-router-uhttpd:L33`, L5B-P1-128):**
     ```sh
     elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]; then
     ```
     A condição testa simultaneamente que `/var/run/ubus.sock` **é um socket existente** (`-S`) **E NÃO existe** (`! -e`)! Isso é **matematicamente impossível (SEMPRE FALSO)** — deveria testar `[ ! -e /var/run/ubus/ubus.sock ]`! Em OpenWrt 19.07 (onde o socket real fica em `/var/run/ubus.sock`), o symlink `/var/run/ubus/ubus.sock` **nunca é criado**.
  2. Além disso, `/var/run` está em `tmpfs` (`/tmp/run`), então qualquer symlink criado em `uci-defaults` **desaparece após o próximo reboot**!
- **Confronto com upstream:** `openwrt/openwrt` `package/base-files/Makefile:L227` (`$(LN) /tmp/run $(1)/var/run`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/Makefile): `/var/run` é volátil (`tmpfs`).
- **Sugestão (L5B-P1-128):** Corrigir o caminho na L33 para `/var/run/ubus/ubus.sock`:
  ```sh
  # Antes (99-ark-router-uhttpd:L33)
  elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]; then

  # Depois
  elif [ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus/ubus.sock ]; then
  ```
  Impacto: corrige a condição sempre-falsa no caminho legado 19.07.

### Bloco 4 — Remoção de `ubus_cors` e restart condicional do `uhttpd` (`99-ark-router-uhttpd:L38-L51`) — Nota: A
- **O que faz e papel arquitetural:** Remove `uhttpd.main.ubus_cors` se presente (endurecimento contra abuso cross-origin do `/ubus`!), faz `uci commit uhttpd` e reinicia `uhttpd` se habilitado.
- **Auditoria de engenharia:**
  1. **Excelente medida de segurança:** desativar `ubus_cors` (`-X` no `uhttpd`) impede requisições CORS de origens arbitrárias ao endpoint JSON-RPC `/ubus` (contrariando apenas o comentário desatualizado da L2 que ainda diz `"e CORS habilitado"`!).
  2. **Observação sobre `rfc1918_filter`:** O script não verifica nem garante `uhttpd.main.rfc1918_filter='1'` (default OpenWrt em `uhttpd.config:L21` já é `1`, protegendo contra DNS rebinding; verificar/preservar é bom).
- **Confronto com upstream:** `uhttpd.init:L156,L172` e `uhttpd.config:L21` (`openwrt-24.10`, https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config; https://openwrt.org/docs/guide-user/services/webserver/uhttpd): `ubus_cors` passa `-X` (permite `Access-Control-Allow-Origin` para qualquer origem — recomendado manter desligado); `rfc1918_filter=1` passa `-R`.
- **Sugestão (L5B-P2-124):** Atualizar o comentário enganoso da L2 (`"desabilita CORS irrestrito"`):
  ```sh
  # Antes (99-ark-router-uhttpd:L2)
  # Assegura que uhttpd tenha suporte ubus e CORS habilitado para comunicação LuCI / JSON-RPC

  # Depois
  # Assegura suporte ubus no uhttpd e remove ubus_cors irrestrito para segurança LuCI / JSON-RPC
  ```
  Impacto: alinha documentação interna ao comportamento efetivo de endurecimento das L38–L41.

---

## 11. `root/etc/uci-defaults/99-ark-router-upnp`

**Funções encontradas: 0 | Funções auditadas: Script inteiro (2/2 blocos lógicos)**

### Bloco 1 — Configuração global `upnpd` (`99-ark-router-upnp:L4-L44`) — Nota: B
- **O que faz e papel arquitetural:** Configura `use_stun='1'`, `stun_host='stun.cloudflare.com'`, `stun_port='3478'`, corrige `external_iface='wan'` se vazio ou `ark_clat6`, eleva `download`/`upload` de 1024/512 KB/s para 128000 KB/s (1000 Mbps) e define modo seguro (`enabled=0`) se nunca configurado.
- **Contrato / chamadores:** Executado no `postinst` (`Makefile:L139,L164`) em toda instalação/upgrade e no boot via `uci-defaults`.
- **Auditoria de engenharia:**
  1. **P1 — Sobrescreve escolha do usuário em `use_stun`/`stun_host`/`stun_port` a cada upgrade (`99-ark-router-upnp:L7-L9`, L5B-P1-129):**
     Diferente das L30-L35 (que cuidadosamente verificam `[ -z "$(uci -q get upnpd.config.enabled)" ]`), as L7-L9 sobrescrevem **incondicionalmente** `use_stun='1'`, `stun_host='stun.cloudflare.com'` e `stun_port='3478'` toda vez que o pacote é atualizado — apagando qualquer servidor STUN customizado ou a opção do usuário de desligar STUN (`use_stun='0'`).
  2. **L19-L28:** A troca de `1024`/`512` (defaults ADSL de `upnpd.config:L7-L8`) para `128000` (1000 Mbps) é segura (128000 * 1024 * 8 = 1,048,576,000 bps < `INT32_MAX`, sem overflow!) e preserva valores customizados do usuário.
  3. **L30-L35:** Boa preservação do modo seguro por padrão sem desativar UPnP já habilitado pelo usuário.
- **Confronto com upstream:** `openwrt/packages` `net/miniupnpd/files/upnpd.config` e `miniupnpd.init:L142-L154` (`openwrt-24.10` / `master`: https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init).
- **Sugestão (L5B-P1-129):** Só preencher `use_stun`, `stun_host` e `stun_port` quando estiverem vazios no UCI:
  ```sh
  # Antes (99-ark-router-upnp:L7-L9)
  [ "$(uci -q get upnpd.config.use_stun)" = "1" ] || { uci -q set upnpd.config.use_stun='1'; changed=1; }
  [ "$(uci -q get upnpd.config.stun_host)" = "stun.cloudflare.com" ] || { uci -q set upnpd.config.stun_host='stun.cloudflare.com'; changed=1; }
  [ "$(uci -q get upnpd.config.stun_port)" = "3478" ] || { uci -q set upnpd.config.stun_port='3478'; changed=1; }

  # Depois
  [ -n "$(uci -q get upnpd.config.use_stun)" ] || { uci -q set upnpd.config.use_stun='1'; changed=1; }
  [ -n "$(uci -q get upnpd.config.stun_host)" ] || { uci -q set upnpd.config.stun_host='stun.cloudflare.com'; changed=1; }
  [ -n "$(uci -q get upnpd.config.stun_port)" ] || { uci -q set upnpd.config.stun_port='3478'; changed=1; }
  ```
  Impacto: respeita servidor STUN customizado ou desativação de STUN entre upgrades.

### Bloco 2 — Registro do include `fw4` `ark_upnp_resync` (`99-ark-router-upnp:L46-L60`) — Nota: A
- **O que faz e papel arquitetural:** Registra `firewall.ark_upnp_resync` (`type=script`, `path=/usr/lib/ark/fw4-upnp-resync.sh`, `fw4_compatible=1`, `reload=1`) quando `fw4` está presente e executa o resync imediato se `miniupnpd` já estiver rodando.
- **Auditoria de engenharia:** Idempotente, só faz `uci commit firewall` se houve alteração (`_fw_changed=1`), e usa `. /usr/lib/ark/fw4-upnp-resync.sh` (que não chama `exit` top-level). Ponto menor: L47 usa `command -v fw4` diretamente em vez de `is_fw4` (aceitável num `uci-defaults` leve que não carrega `common.sh`, mas se um firmware tiver `fw4` binário inativo com `fw3`, `is_fw4` seria mais preciso).
- **Confronto com upstream:** `openwrt/firewall4` `fw4.uc:L3506-L3526` (https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc): valida exatamente `type='script'`, `fw4_compatible='1'`, `reload='1'`.

---

## Achados da Parte 1

| ID | Sev | Arquivo:Linhas | Resumo | Referência |
|---|---|---|---|---|
| `L5B-P0-101` | **P0** | `root/usr/lib/ark/modules/system.sh:L1131-L1165` | **Apagão total de DNS na LAN em `dns_turbo_save()`:** L1131 deleta todos os `dhcp.@dnsmasq[0].server` e L1154-L1155 (`elif [ -n "$blocker_name" ]`) seta `noresolv='1'` sem re-adicionar nenhum upstream quando o bloqueador ativo é `Adblock`, `Adblock Fast`, `Bloqueador em Nuvem` ou `Pi-hole` (retornados por `common.sh:L871-L921`), deixando o `dnsmasq` sem servidores upstream. | `dnsmasq.init:L1015-L1029` (openwrt-24.10) |
| `L5B-P0-102` | **P0** | `root/etc/init.d/ark-clock-preserver:L9,L25-L45` | **Fake RTC Clock Preserver 100% morto (`USE_PROCD=0`):** `/etc/rc.common:L121` testa `[ -n "$USE_PROCD" ]` — `"0"` é não vazio, sobrescrevendo `start()` e `stop()` por stubs vazios `start_service()`/`stop_service()`. Nem restaura o relógio no boot nem salva `/etc/ark-clock.epoch` no shutdown. | `rc.common:L91-L97,L121-L163` (openwrt-19.07..25.12) |
| `L5B-P0-103` | **P0** | `root/etc/init.d/ark-safe-shutdown:L9,L11-L29` | **Proteção de shutdown USB 100% morta (`USE_PROCD=0`):** Mesmo bug `[ -n "$USE_PROCD" ]` em `rc.common:L121`: `start()` (saneamento IPv6) e `stop()` (`ark_safe_storage_reboot` — pausa Transmission/Aria2, flush, `remount,ro /mnt/*`) **nunca executam** no boot/shutdown/reboot. Além disso, após corrigir, a rotina destrutiva deve ficar em `shutdown()` para que `prerm` (`Makefile:L180`) não derrube PPPoE/USB em runtime. | `rc.common:L34-L36,L121-L163`; `umount:L4` (openwrt-24.10) |
| `L5B-P0-104` | **P0** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L206-L214` | **AdGuard Home quebrado após reboot e sob `ujail` (OpenWrt 25.12):** redireciona `querylog.file_path` e `statistics.file_path` para `/tmp/adguardhome/` (que some a cada reboot — nada o recria no boot — e NÃO é montado no `ujail` do `adguardhome.init` upstream). `/var/lib/adguardhome` já fica em RAM (`/var -> /tmp`) e é montado RW no `ujail`. Adicionalmente `chmod 644` expõe hash de senha em `adguardhome.yaml`. | `adguardhome.init:L56-L91` (master); `base-files/Makefile:L223-L224` |
| `L5B-P0-105` | **P0** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L309-L319` | **Sobrescrita de `/usr/bin/wget` destrói `wget-ssl` e quebra IPv6 local:** `wget-ssl` e `uclient-fetch` instalam `/usr/bin/wget` como symlink via `ALTERNATIVES`; `[ -L /usr/bin/wget ] && [ -x /bin/uclient-fetch ]` apaga GNU `wget-ssl` e substitui por `uclient-fetch -4`, quebrando `--bind-address` (`system.sh:L2138`), `wget -6`, URLs IPv6 ULA/link-local e `apk verify`. | `net/wget/Makefile:L50`; `uclient/Makefile:L36`; `uclient-fetch.c:L655-L676` |
| `L5B-P1-101` | **P1** | `root/usr/lib/ark/modules/system.sh:L143,L158-L162,L170` | **`dmz_status_json()` sobrescreve `dest_ip` ativo por cache obsoleto e lê MAC errado em `ip neigh`:** `saved_ip` prevalece sobre `firewall.ark_dmz.dest_ip`, `src_zone` é hardcoded `"wan"`, e `awk '$1==ip {print $5}'` captura `"FAILED"` sem checar `$4=="lladdr"`. | `iproute2` (`ip neigh`) |
| `L5B-P1-102` | **P1** | `root/usr/lib/ark/modules/system.sh:L188-L218` | **`dmz_set()` com regex `sed` quebrada, `ip` global, `wan_src` sem validação e `equipe_devices` sem seção:** `s/\-{2,\}/-/g` nunca colapsa hífens (escape no `-` em vez de `{`), `ip` vaza global, `wan_src` sem validação, grava opções em `equipe_devices.$sec_name` sem criar seção `=device`. | RFC 1123 §2.1 |
| `L5B-P1-103` | **P1** | `root/usr/lib/ark/modules/system.sh:L421,L458-L484,L504-L508` | **`upnp_save()` grava opção morta (`clean_ruleset_interval` em 24.10/25.12), sobrescreve `stun_port`/`external_iface`, permite overflow 32-bit em `bitrate_down` e valida mal `stun_host`:** `100000` Mbps gera `104.8 Gbps` (> `UINT32_MAX` em `miniupnpd`); desativar não marca `user_disabled`. | `miniupnpd.init:L137-L154` (openwrt-24.10/master); `upnpd.config` |
| `L5B-P1-104` | **P1** | `root/usr/lib/ark/modules/system.sh:L536-L546` | **`upnp_clear_leases()` faz flush incompleto:** omite `upnp_postrouting` (`fw4`), `MINIUPNPD-POSTROUTING` e `ip6tables MINIUPNPD` (`fw3`), além de não zerar `upnp_lease_file6`, deixando regras SNAT hairpin e pinholes IPv6 órfãos. | `miniupnpd.init:L205-L216` (openwrt-24.10/master) |
| `L5B-P1-105` | **P1** | `root/usr/lib/ark/modules/system.sh:L822,L829-L838,L865,L968` | **`nat_stun_probe_json()` classifica NAT incorretamente e tem parser `ucode` sem bounds/magic check:** compara só `port` (ignora `ip` em CGNAT multi-IP), classifica WAN pública como `EIM` (sonda roda no próprio roteador sem NAT no caminho), e parser ucode não valida magic cookie nem `pos+4+alen <= end`. | RFC 5389 §6/§15.2; RFC 5780 §4.3 |
| `L5B-P1-106` | **P1** | `root/usr/lib/ark/modules/system.sh:L1203-L1205` | **`dns_turbo_save()` sobrescreve `dhcp.@dnsmasq[0].extraconftext`:** apaga quaisquer diretivas customizadas do usuário ao setar `use-stale-cache=3600` diretamente em vez de anexar. | `dnsmasq.init:L1183-L1184` (openwrt-24.10) |
| `L5B-P1-107` | **P1** | `root/usr/lib/ark/modules/system.sh:L1453-L1460` | **`network_capacity_save()` perde `nf_conntrack_max` e `tcp_cc` no reboot:** `99-ark-conntrack-max.conf` carrega antes de `99-ark-hardware-tune.conf` (sobrescrito no boot pelo `sysctl`), e `tcp_congestion_control` nunca é persistido em `/etc/sysctl.d/`. | `etc/init.d/sysctl` (openwrt-24.10); `ip-sysctl.rst:L398` |
| `L5B-P1-108` | **P1** | `root/usr/lib/ark/modules/system.sh:L1442-L1446,L1492` | **`network_capacity_save()` não valida `lease_time` nem impõe limites a `ct_max`/`tcp_timeout`:** `leasetime` malformado derruba o `dnsmasq` na LAN inteira; `ct_max=0` ou gigante trava/OOM o roteador. | `dnsmasq.init:L572,L614`; `nf_conntrack-sysctl.rst:L95,L136` |
| `L5B-P1-109` | **P1** | `root/usr/lib/ark/modules/system.sh:L1661-L1667` | **`system_perf_save()` quebra `nlbwmon_lite`:** usa opção inexistente `compress_interval=1h`, esquece `uci commit nlbwmon` antes do restart e não restaura `database_limit` ao desligar. | `nlbwmon.init:L62-L78`; `nlbwmon.config` (openwrt-24.10) |
| `L5B-P1-110` | **P1** | `root/usr/lib/ark/modules/system.sh:L1587-L1593,L1618-L1628` | **`system_perf_save()` viola preservação de estado (`saved_*`):** ao desligar `conntrack_recycle` impõe `432000` (sobrescrevendo `7440` oficial do OpenWrt) sem restaurar `close_wait`/`fin_wait`/`time_wait`; ao desligar `ram_autopurge` restaura valores fixos e ainda eleva `rmem_max`. | `sysctl-nf-conntrack.conf:L6`; RFC 5382 REQ-5; `vm.rst` |
| `L5B-P1-111` | **P1** | `root/usr/lib/ark/modules/system.sh:L1630-L1645` | **`system_perf_save()` deleta `wireless.globals` inteiro, faz patch em `/etc/init.d/wpad` e grava `/etc/crontabs/root` a cada salvamento:** destrói outras opções em `wireless.globals`, quebra `apk verify` em `wpad` e gera escrita/restart desnecessários em Flash/cron. | `wpad.init:L27` (openwrt-24.10) |
| `L5B-P1-112` | **P1** | `root/usr/lib/ark/modules/system.sh:L1701,L1709,L1716` | **Wildcards destrutivos `rm -f /tmp/*.tmp` e `rm -rf /tmp/apk*` em `system_memory_purge()` e `system_storage_purge()`:** corrida com arquivos temporários atômicos em voo de outros daemons e do próprio ARK; além disso `/var` é `tmpfs` (não libera Flash `/overlay`). | `base-files/Makefile:L223-L224`; `vm.rst:L229-L250` |
| `L5B-P1-113` | **P1** | `root/usr/lib/ark/modules/system.sh:L1784-L1815` | **`zram_toggle()` produz falso positivo (`ok` sem `kmod-zram`), falha com `EBUSY` sem `reset` prévio e não sincroniza `/etc/init.d/zram`:** retorna `ok` e salva `zram_enabled=1` mesmo se `/dev/zram0` não existir ou falhar; sem seção `equipe_perf.settings=performance` falha silenciosamente. | `kernel.zram.rst:L91-L152,L319-L343`; `zram.init:L2,L26-L58` |
| `L5B-P1-114` | **P1** | `root/usr/lib/ark/modules/system.sh:L1898-L1912` | **`ntp_sync_browser()` gera string POSIX TZ inválida (`<-010>10`, `<+012>-12`), descarta fusos `:30`/`:45` e pode dar crash aritmético em `ash`:** `case` aceita `-` no meio (`1-2`) e concatena zero fixo em offsets >= 10h. | POSIX TZ / `musl` |
| `L5B-P1-115` | **P1** | `root/usr/lib/ark/modules/system.sh:L1916-L1920` | **`ntp_sync_browser()` não chama `/etc/init.d/system reload`:** altera `system.@system[0].timezone` no UCI mas `/tmp/TZ` e o kernel (`hwclock -u --systz`) ficam desatualizados até o próximo reboot. | `etc/init.d/system:L20-L25` (openwrt-24.10) |
| `L5B-P1-116` | **P1** | `root/usr/lib/ark/modules/system.sh:L1929,L1953-L1960` | **`ntp_configure_smart()` roda `firewall reload` fora de `ark_mutation.lock`, ignora `is_fw4()`/`ark_fw4_reload_preserving_upnp` e faz bind do `ntpd` em todas as interfaces:** subshell `&` causa corrida com mutações subsequentes e falta `system.ntp.interface='lan'`. | `sysntpd:L57-L67` (openwrt-24.10); `fw4.uc:L2950-L3012` |
| `L5B-P1-117` | **P1** | `root/usr/lib/ark/modules/system.sh:L1972-L1977` | **`ntp_intercept_toggle()` falha silenciosamente se `firewall.ark_ntp_intercept` não existir:** `uci set` sem seção prévia não faz nada e imprime `ok` (ocorre na prática pois `Makefile` `postinst` não roda `99-ark-router-ntp-clock`), além de não usar `is_fw4`/`ark_fw4_reload_preserving_upnp`. | OpenWrt UCI; `fw4.uc` |
| `L5B-P1-118` | **P1** | `root/usr/lib/ark/modules/system.sh:L2026-L2050,L2124-L2150,L2222-L2235` | **`handle_system()` com `fast-targets` sem validação de `count`/`target_wan` e `--bind-address` quebrado em `uclient-fetch`, `upnp-toggle` incompleto, `transmission-audit` sem `json_escape` e variáveis globais + `exit` em biblioteca.** | `uclient-fetch.c:L655-L676` |
| `L5B-P1-119` | **P1** | `root/etc/init.d/ark-clock-preserver:L31` | **`ark-clock-preserver` testa `cur_year -lt 2025` em vez de `cur_epoch -lt saved_epoch`:** como `S00sysfixtime` roda antes de `S01ark-clock-preserver` e já põe o ano em 2025/2026, um `$saved_epoch` mais recente é ignorado mesmo após corrigir `USE_PROCD`. | `sysfixtime:L4,L10-L18` (openwrt-24.10) |
| `L5B-P1-120` | **P1** | `root/etc/init.d/ark-speedify:L8-L11` | **Corrida `start()` (`sleep 25 &`) vs `stop()` em `ark-speedify`:** subshell em background sem PID gravado sobrevive a `stop()`/`restart()` e sobe o Speedify após ser parado; sem supervisão `procd`. | `procd-init-scripts` (openwrt.org) |
| `L5B-P1-121` | **P1** | `root/etc/init.d/ark-speedify:L15-L19` | **`ark-speedify stop()` usa `pkill` (ausente no OpenWrt stock) e `kill "$pid"` sem validar cmdline:** risco de PID reuse matar outro daemon e fallback `pkill -f` é no-op sem `procps-ng-pkill`. | `busybox/Config-defaults.in` (`PKILL=n`, `PGREP=y`) |
| `L5B-P1-122` | **P1** | `root/etc/init.d/ark-zerotier-ram:L4,L10-L12` | **`USE_PROCD=0` em `ark-zerotier-ram`:** sobrescreve `start()`/`stop()` via `rc.common:L121`, registrando serviço vazio no `procd` em chamadas `start` manuais (`vpn.sh:L166`). | `rc.common:L121-L163` (openwrt-24.10) |
| `L5B-P1-123` | **P1** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L68-L72` | **`ra_default='1'` com semântica invertida no `odhcpd`:** comentário espera checagem de rota default IPv6 na WAN (`ra_default=0`), mas `ra_default=1` força `default_route = true` causando blackhole IPv6 quando a WAN perde rota default. | `odhcpd/src/router.c:L706-L719`; `odhcpd/README.md:L102` |
| `L5B-P1-124` | **P1** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L103-L107` | **Sobrescreve `dhcp.@dnsmasq[0].cachesize='0'` do AdGuard Home em todo upgrade:** `[ "$cur_cache" -lt 1000 ]` reativa cache do dnsmasq na frente do AdGuard Home (`127.0.0.1#5335`). | `dnsmasq.init:L1028` |
| `L5B-P1-125` | **P1** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L425-L501` | **Higienização SQM aplica opções exclusivas de `cake` em filas `fq_codel` e zera `flow_offloading` sem `ark_offload_snapshot` (`AL-ARK-017`).** | `AL-ARK-017`; `sqm-scripts` |
| `L5B-P1-126` | **P1** | `root/etc/uci-defaults/99-ark-router-leds:L7-L28` | **Hotplugs `99-ark-led-wan` duplicados (com drift vs arquivos empacotados) e sem debounce/lock:** tempestade de eventos `net` no boot dispara múltiplos `equipe-dashboard-control update-wan-led` paralelos sem trava. | OpenWrt hotplug `net`/`iface` |
| `L5B-P1-127` | **P1** | `root/etc/uci-defaults/99-ark-router-leds:L33` | **Sobrescreve preset de LED do usuário (`set-led-preset smart`) a cada upgrade de pacote:** desfaz modo noturno/cores customizadas porque `Makefile` `postinst` reexecuta `99-ark-router-leds`. | `openwrt.org/docs/guide-developer/uci-defaults` |
| `L5B-P1-128` | **P1** | `root/etc/uci-defaults/99-ark-router-uhttpd:L33` | **Contradição lógica `[ -S /var/run/ubus.sock ] && [ ! -e /var/run/ubus.sock ]`:** sempre falsa; nunca cria `/var/run/ubus/ubus.sock` em OpenWrt 19.07 (além de `/var/run` ser `tmpfs` volátil). | `base-files/Makefile:L227` |
| `L5B-P1-129` | **P1** | `root/etc/uci-defaults/99-ark-router-upnp:L7-L9` | **Sobrescreve `use_stun`, `stun_host` e `stun_port` do usuário a cada upgrade de pacote:** não verifica se as opções já foram definidas antes de forçar defaults Cloudflare. | `miniupnpd.init:L142-L149`; `uci-defaults` |
| `L5B-P2-101` | **P2** | `root/usr/lib/ark/modules/system.sh:L26-L28` | `system_perf_status_json()` sem guarda numérica em `$cc`/`$ma` antes do `sed` e fallback `MemFree` inalcançável (exit 0 do `awk`). | `nf_conntrack-sysctl.rst` |
| `L5B-P2-102` | **P2** | `root/usr/lib/ark/modules/system.sh:L54,L67-L71,L115-L118` | `system_perf_status_raw()` usa `which` (não POSIX), 3 forks extras em `df`, fallback `MemFree` inalcançável e inteiros sem validação antes do JSON. | POSIX `command -v` |
| `L5B-P2-103` | **P2** | `root/usr/lib/ark/modules/system.sh:L282,L354-L386` | `upnp_status_json()` ignora `upnp_lease_file6` (pinholes IPv6 invisíveis), expõe `clean_ruleset_interval` morto em 24.10/25.12 e faz 2 `awk` por lease. | `miniupnpd.init:L156-L157` |
| `L5B-P2-104` | **P2** | `root/usr/lib/ark/modules/system.sh:L517-L526` | `upnp_delete_lease()` não valida faixa de porta `1..65535`, reprocessa arquivo duplicado, ignora `leases6` e usa `exit 2`. | `miniupnpd.init:L205-L216` |
| `L5B-P2-105` | **P2** | `root/usr/lib/ark/modules/system.sh:L610` | `nat_status_json()` interpola `$fw4_fc_mode` sem guarda numérica. | RFC 8259 §6 (`https://datatracker.ietf.org/doc/html/rfc8259`) |
| `L5B-P2-106` | **P2** | `root/usr/lib/ark/modules/system.sh:L636,L676-L678` | `nat_fullcone_set()` usa `exit 2` em função de biblioteca e não trata `__unset__` ao desativar `einat`. | `fw4.uc` |
| `L5B-P2-107` | **P2** | `root/usr/lib/ark/modules/system.sh:L1069,L1072` | `dns_turbo_status_json()` interpola `$cachesize` sem guarda numérica. | `dnsmasq.init:L1028` |
| `L5B-P2-108` | **P2** | `root/usr/lib/ark/modules/system.sh:L1224-L1228` | `dns_turbo_doh_toggle()` roda `apk`/`opkg` sincronamente sem `ark_run_limited` sob `ark_mutation.lock`. | OpenWrt `opkg` Docs (`https://openwrt.org/docs/guide-user/additional-software/opkg`) |
| `L5B-P2-109` | **P2** | `root/usr/lib/ark/modules/system.sh:L1287` | `_ark_dns_probe_single()` permite domínio começando com `-` na regex do `ucode` (argument injection ao `nslookup`). | `busybox/Config-defaults.in` |
| `L5B-P2-110` | **P2** | `root/usr/lib/ark/modules/system.sh:L1322,L1366-L1379` | `dns_turbo_benchmark_json()` usa `/tmp/ark-dns-bench.$$` sem `mktemp`/`trap` e faz probes sequenciais (12–24s em WAN offline). | `etc/init.d/boot:L35-L37` |
| `L5B-P2-111` | **P2** | `root/usr/lib/ark/modules/system.sh:L1426,L1429-L1430` | `network_capacity_status_json()` sem `json_escape` em `dhcp_leasetime`/`tcp_cc`, sem guarda numérica e usa `\bbbr\b` em vez de `grep -qw`. | `ip-sysctl.rst:L398` |
| `L5B-P2-112` | **P2** | `root/usr/lib/ark/modules/system.sh:L1738,L1767-L1769` | `zram_status_json()` interpola `$swappiness` em `%d` sem guarda numérica e consulta `apk`/`opkg` em rota read-only. | `kernel.zram.rst` |
| `L5B-P2-113` | **P2** | `root/usr/lib/ark/modules/system.sh:L1827,L1835` | `get_ntp_status()` sem guarda numérica em `$cur_epoch` e `clock_preserver_active` checa apenas existência do arquivo. | `sysntpd:L31-L38` |
| `L5B-P2-114` | **P2** | `root/usr/lib/ark/modules/system.sh:L1989` | `time_save_clock()` grava `/etc/ark-clock.epoch` sem escrita atômica (`tmp + mv`). | OpenWrt `sysfixtime` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysfixtime`) |
| `L5B-P2-115` | **P2** | `root/usr/sbin/ark-web-watchdog:L5,L9` | `ark-web-watchdog` é órfão (nenhum agendador) e gera falso alarme no syslog quando `uhttpd.main.redirect_https=1` (certificado autoassinado falha verificação TLS). | `uhttpd.init:L215`; `uclient-fetch.c:L519-L528` |
| `L5B-P2-116` | **P2** | `root/etc/init.d/ark-clock-preserver:L21` | `save_clock()` escreve `/etc/ark-clock.epoch` sem atomicidade (`tmp + mv`). | `sysfixtime` |
| `L5B-P2-117` | **P2** | `root/etc/init.d/ark-zerotier-ram:L26,L34,L40` | `start_service()` não valida exit code de `tar -xzf` nem existência de `/tmp/usr/bin/zerotier-one` antes de criar symlink. | `zerotier.init:L3` |
| `L5B-P2-118` | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L8,L17-L20` | Permite `_` em hostname (RFC 1123) e força `dhcp.lan.force='1'` mesmo se `ignore='1'` (Dumb AP). | `dnsmasq.init:L561-L567`; RFC 1123 |
| `L5B-P2-119` | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L113` | Escreve chave UCI inexistente `dhcp.@dnsmasq[0].dns_forward_max`, contradizendo limpeza feita em `system.sh:L1209-L1212,L1484`. | `dnsmasq.init:L1029` |
| `L5B-P2-120` | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L221` | Lista de IPs `adblock_cloud` desatualizada (falta Quad9, ControlD, NextDNS, CleanBrowsing secundário e DoH `127.0.0.1#5053/5054`), limpando a flag em upgrades. | `common.sh:L891`; `system.sh:L1110` |
| `L5B-P2-121` | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L269-L277` | Remove todas as seções `config device` `eth0`/`eth0.*` sem checar `type=8021q` (pode apagar MAC/MTU customizados em `swconfig` moderno). | OpenWrt `netifd` |
| `L5B-P2-122` | **P2** | `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L376` | Contagem Single-WAN para desativar `nptv6` inspeciona só `wan wan2 wan3 wan4` (ignora `wwan`/`starlink`/`modem`). | `fw4.uc` |
| `L5B-P2-123` | **P2** | `root/etc/uci-defaults/99-ark-router-ntp-clock:L24` | Ativa `system.ntp.enable_server='1'` sem restringir `system.ntp.interface='lan'` (`ntpd -l` escuta em todas as interfaces). | `sysntpd:L57-L67` |
| `L5B-P2-124` | **P2** | `root/etc/uci-defaults/99-ark-router-uhttpd:L2,L38-L41` | Comentário da L2 afirma `"CORS habilitado"` enquanto L38-L41 corretamente **remove** `ubus_cors`. | `uhttpd.init:L156`; `uhttpd.config:L21` |

*(Totais Parte 1: **5 P0**, **29 P1**, **24 P2**)*

---

## Referências consultadas (Parte 1)

1. OpenWrt `rc.common` (`openwrt-19.07`, `openwrt-22.03`, `openwrt-23.05`, `openwrt-24.10`, `openwrt-25.12`, `master`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common e https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/rc.common
2. OpenWrt `procd` Init Scripts Guide: https://openwrt.org/docs/guide-developer/procd-init-scripts
3. OpenWrt `uci-defaults` Guide: https://openwrt.org/docs/guide-developer/uci-defaults
4. OpenWrt `uhttpd` Web Server Docs: https://openwrt.org/docs/guide-user/services/webserver/uhttpd
5. OpenWrt `sysupgrade` Technical Reference: https://openwrt.org/docs/techref/sysupgrade
6. OpenWrt `base-files` (`sysfixtime`, `boot`, `umount`, `system`, `sysctl`, `10-default.conf`, `sysupgrade`, `Makefile`, `openwrt-24.10` e `openwrt-25.12`):
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysfixtime
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/etc/init.d/sysfixtime
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/boot
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/umount
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/system
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/init.d/sysctl
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/sysctl.d/10-default.conf
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/Makefile
7. OpenWrt `sysctl-nf-conntrack.conf` (`openwrt-24.10`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/kernel/linux/files/sysctl-nf-conntrack.conf
8. OpenWrt `sysntpd` e `busybox` defaults (`openwrt-24.10`):
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/files/sysntpd
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in
9. OpenWrt `uhttpd` (`openwrt-24.10` e `openwrt-25.12`):
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/uhttpd/files/uhttpd.init
   - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config
10. OpenWrt `dnsmasq.init` (`openwrt-24.10` e `openwrt-25.12`):
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/dnsmasq/files/dnsmasq.init
11. OpenWrt `wpad.init` (`openwrt-24.10`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/hostapd/files/wpad.init
12. OpenWrt `zram-swap` (`openwrt-24.10`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/zram-swap/files/zram.init
13. OpenWrt `uclient` (`uclient-fetch.c` e `Makefile`) e `wget` (`Makefile`):
    - https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/libs/uclient/Makefile
    - https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/wget/Makefile
14. OpenWrt `packages` (`miniupnpd`, `nlbwmon`, `adguardhome`, `zerotier`):
    - https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/miniupnpd.init
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.init
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-23.05/net/miniupnpd/files/miniupnpd.init
    - https://raw.githubusercontent.com/openwrt/packages/master/net/miniupnpd/files/upnpd.config
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug
    - https://raw.githubusercontent.com/miniupnp/miniupnp/master/miniupnpd/miniupnpd.conf
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nlbwmon/files/nlbwmon.init
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nlbwmon/files/nlbwmon.config
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init
    - https://raw.githubusercontent.com/openwrt/packages/master/net/adguardhome/files/adguardhome.init
    - https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/files/etc/init.d/zerotier
15. OpenWrt `odhcpd` (`master`):
    - https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md
    - https://raw.githubusercontent.com/openwrt/odhcpd/master/src/config.c
    - https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c
16. OpenWrt `firewall4` (`master`):
    - https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc
    - https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc
17. Linux Kernel Documentation (`v6.12`):
    - https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/sysctl/vm.rst?h=v6.12
    - https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/admin-guide/blockdev/zram.rst?h=v6.12
    - https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/nf_conntrack-sysctl.rst?h=v6.12
    - https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12
18. `dnsmasq` Official Manual: https://thekelleys.org.uk/dnsmasq/docs/dnsmasq-man.html
19. OpenWrt Hotplug Docs e `ucode`:
    - https://openwrt.org/docs/guide-user/base-system/hotplug
    - https://ucode.mein.io/
20. RFCs IETF:
    - RFC 1123: https://datatracker.ietf.org/doc/html/rfc1123
    - RFC 5382: https://datatracker.ietf.org/doc/html/rfc5382
    - RFC 5389: https://datatracker.ietf.org/doc/html/rfc5389
    - RFC 5780: https://datatracker.ietf.org/doc/html/rfc5780
    - RFC 6887: https://datatracker.ietf.org/doc/html/rfc6887
    - RFC 8259: https://datatracker.ietf.org/doc/html/rfc8259
    - RFC 8767: https://datatracker.ietf.org/doc/html/rfc8767
    - RFC 9096: https://datatracker.ietf.org/doc/html/rfc9096
21. OpenWrt `opkg` Docs: https://openwrt.org/docs/guide-user/additional-software/opkg
