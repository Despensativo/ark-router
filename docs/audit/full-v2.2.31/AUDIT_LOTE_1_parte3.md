# Auditoria ARK Router v2.2.31 — Lote 1, Parte 3 (`root/usr/lib/ark/common.sh` L1831–L3798)

- **Escopo:** `root/usr/lib/ark/common.sh` linhas `L1831–L3798` (`ark_sanitize_lan_ipv6()` até `ark_jool_instance_running()`).
- **Versão verificada:** `2.2.31` confirmada sem divergência em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Arquivos auditados:** `root/usr/lib/ark/common.sh` (fatia `L1831–L3798` de 3798 linhas totais).
- **Funções encontradas: 73 | Funções auditadas: 73/73** *(Nota de recontagem: o brief estimou 72 funções; a recontagem real com o comando canônico retornou **73** definições, incluindo `_ark_set_single_device_mtu()` e as one-liners `ez_get()`/`ez_set()` em L2670/L2672. Todas as 73 possuem ficha individual abaixo.)*
- **Comando de contagem usado:**
  ```sh
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/common.sh | awk -F: '$1>=1831 && $1<=3798' | wc -l
  # Saída real: 73
  ```
- **Análise estática auxiliar:** `shellcheck -s sh -e SC3043 -f gcc root/usr/lib/ark/common.sh | awk -F: '$2>=1831'` (apontou 22 avisos `SC2155` de `local var="$(...)"` e 1 `SC2034` em `L2794` de `find_dhcp_host`).

---

## Fichas por função (`root/usr/lib/ark/common.sh` L1831–L3798)

### `ark_sanitize_lan_ipv6()` (`root/usr/lib/ark/common.sh:L1831-L1902`) — Nota: C
- **O que faz e papel arquitetural:** Sanitiza flags de Router Advertisement (`dhcp.lan.ra_*`) para compatibilidade SLAAC/Apple iOS e remove endereços estáticos de WAN PPPoE eventualmente vazados em `network.lan.ip6addr`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT` (opcional), `dhcp.lan.*`, `equipe_dashboard.ipv6.mode`, `network.lan.ip6addr`. Exige `common.sh` carregado (`ark_is_satellite_or_ap`, `ark_rfc9096_odhcpd_ok`, `ark_sync_rfc9096_odhcpd`). Escreve e commita UCI `dhcp` e `network`; recarrega `odhcpd`. Retorna sempre `0`. Não adquire `ark_mutation.lock` (chamador deve serializar).
- **Chamadores reais e ordem:** Boot/shutdown via `root/etc/init.d/ark-safe-shutdown:L16` (`ark_sanitize_lan_ipv6 2>/dev/null || true`). Nenhum chamador com argumentos inválidos.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` (L1839) é expandido sem aspas (`$uci_cmd`) — **quebra por word-splitting se `ARK_ROOT` tiver espaços** (`L1-P1-301`). SC2155 em L1844, L1845, L1878.
  - *Segurança / Isolamento de sandbox:* L1895 executa `/etc/init.d/odhcpd reload` **sem checar `[ -z "$root_prefix" ]`**, vazando reload para o sistema hospedeiro mesmo sob `ARK_ROOT` (`L1-P1-302`). L1837 chama `ark_is_satellite_or_ap` (que também lê UCI do host ignorando `ARK_ROOT`).
  - *Preservação de estado / Hardcode:* L1881 hardcoda prefixo específico `*feca:e2a2*|*FECA:E2A2*` (prefixo particular de laboratório/ISP, inútil para qualquer outra operadora) (`L1-P1-302`). L1847–L1873 sobrescreve `ra_flags`, `ra_slaac`, `ra_default`, `ra_mininterval='20'`, `ra_maxinterval='60'` sem salvar estado prévio em `saved_*`.
- **Confronto com upstream:** Em `openwrt/odhcpd` (`master`, `README.md:L102-L109`, `src/config.c:L166-L172,L322-L329`), os padrões são `ra_flags=other-config`, `ra_slaac=1`, `ra_default=0`, `ra_mininterval=200`, `ra_maxinterval=600` (conforme RFC 4861 §6.2.1). Reduzir `ra_mininterval`/`ra_maxinterval` para `20`/`60` s aumenta 10× o multicast RA na WLAN, acordando dispositivos móveis em DTIM sleep com maior gasto de bateria.
- **Sugestão (Nota C -> A):** Substituir `$uci_cmd` por função auxiliar `_ark_uci()`, proteger `/etc/init.d/odhcpd reload` com `[ -z "$root_prefix" ]`, trocar `*feca:e2a2*` por detecção dinâmica contra prefixos das interfaces WAN (`ubus call network.interface.wan6 status`) e preservar opções originais em `saved_*`.
  ```sh
  # Antes (L1839, L1881, L1895)
  local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
  ...
  *feca:e2a2*|*FECA:E2A2*)
  ...
  [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true

  # Depois
  _ark_uci() {
  	if [ -n "$root_prefix" ]; then uci -q -c "$root_prefix/etc/config" "$@"; else uci -q "$@"; fi
  }
  # Comparar prefixo /64 de $pfx contra prefixos WAN ativos (ou prefixo /64 da interface pppoe-*)
  # e guardar reload sob sandbox:
  [ -z "$root_prefix" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
  ```
  *Impacto:* Elimina vazamento em testes sandbox, remove hardcode de ISP e evita quebra com caminhos contendo espaços.

---

### `ark_ipv6_expand_prefix64()` (`root/usr/lib/ark/common.sh:L1905-L1935`) — Nota: B
- **O que faz e papel arquitetural:** Filtro stdin->stdout em `awk` que normaliza endereços/prefixos IPv6 GUA (`2000::/3`), incluindo notação comprimida `::`, para os 4 primeiros hextetos canônicos (`xxxx:xxxx:xxxx:xxxx`).
- **Contrato / forma correta de chamar:** Recebe endereços IPv6 (um por linha, com ou sem `/prefixlen` e `%zone`) em `stdin`; imprime `xxxx:xxxx:xxxx:xxxx` em minúsculas em `stdout`. Sem globais, sem locks, exit code do `awk` (`0`).
- **Chamadores reais e ordem:** `common.sh:L2010,L2025,L2038,L2051,L2068` (`ark_ipv6_prefix_hygiene`); `modules/doctor.sh:L1058,L1063`. Todos passam linhas IPv6 via pipe.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `awk` POSIX puro (compatível com BusyBox `awk`), sem bashisms. Custo: 1 fork por invocação (o problema de O(N) forks está no chamador `ark_ipv6_prefix_hygiene`, não aqui).
  - *Validação de entrada:* L1911 `addr !~ /^[23][0-9a-f]*:/` aceita hextetos curtos que **não** pertencem a `2000::/3` (ex.: `200::1` expande para `0200:0000:0000:0000` e `3::1` para `0003:0000:0000:0000`, ambos fora do espaço GUA `2000::/3` definido na RFC 4291 / IANA) (`L1-P2-301`). Também não rejeita múltiplos `::` (`2001::db8::1`) nem hextetos com mais de 4 dígitos hexadecimais ou caracteres não-hex nos hextetos 2–4.
- **Confronto com upstream:** O espaço Global Unicast `2000::/3` exige primeiro hexteto entre `2000` e `3fff` (exatamente 4 dígitos hex começando com `2` ou `3`, salvo zeros à esquerda impossíveis em `2000..3fff`). Ver RFC 4861 / IANA IPv6 Global Unicast (`2000::/3`).
- **Sugestão (Nota B -> S):** Restringir o primeiro hexteto a 4 dígitos `[23][0-9a-f]{3}:`, rejeitar múltiplos `::` e validar cada hexteto de `1..4`.
  ```awk
  # Antes (L1911-L1912)
  if (addr !~ /^[23][0-9a-f]*:/) next
  if (index(addr, "::") > 0) {

  # Depois
  if (addr !~ /^[23][0-9a-f][0-9a-f][0-9a-f]:/) next
  if (gsub(/::/, "::", addr) > 1) next
  if (index(addr, "::") > 0) {
  ...
  # Dentro do loop i=1..4:
  if (h !~ /^[0-9a-f]+$/ || length(h) > 4) next
  ```
  *Impacto:* Elimina falsos positivos de endereços não-GUA e entradas malformadas sem custo adicional de CPU.

---

### `ark_has_active_device_limits()` (`root/usr/lib/ark/common.sh:L1937-L1951`) — Nota: B
- **O que faz e papel arquitetural:** Predicado booleano que verifica se existe ao menos um dispositivo em `/etc/config/equipe_devices` com `limit_enabled='1'` e banda (`limit_down` ou `limit_up`) > 0.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `equipe_devices`. Sem locks. Exit code: `0` se houver limite ativo, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/doctor.sh:L539` (`ark_has_active_device_limits && has_dev_limits=1`).
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Variáveis `local` corretas; sanitização numérica segura com `case`. Porém faz `3*N + 1` forks de `uci` (L1939–L1943) para `N` dispositivos cadastrados (em redes de eventos com 60 dispositivos = 181 processos `uci`) (`L1-P2-302`).
  - *Isolamento `ARK_ROOT`:* Ignora `${ARK_ROOT}` (invoca `uci -q` diretamente no host).
  - *Segurança:* Somente leitura, sem expansão perigosa.
- **Confronto com upstream:** OpenWrt `uci show <package>` retorna todas as opções em uma única passagem de disco/parse, padrão recomendado pelo OpenWrt em scripts de auditoria.
- **Sugestão (Nota B -> S):** Substituir o loop de múltiplos `uci get` por único `uci show | awk`, respeitando `ARK_ROOT`.
  ```sh
  # Antes (L1937-L1951)
  for sec in $(uci -q show equipe_devices 2>/dev/null | grep '=device$' | cut -d. -f2 | cut -d= -f1); do
  	en="$(uci -q get "equipe_devices.$sec.limit_enabled" 2>/dev/null || echo 0)"
  	...

  # Depois
  ark_has_active_device_limits() {
  	local rc=1
  	{ if [ -n "${ARK_ROOT:-}" ]; then uci -q -c "$ARK_ROOT/etc/config" show equipe_devices; else uci -q show equipe_devices; fi; } 2>/dev/null | awk -F= '
  		/\.limit_enabled=/ { s=$1; sub(/^equipe_devices\./,"",s); sub(/\.limit_enabled$/,"",s); gsub(/\047/,"",$2); en[s]=$2 }
  		/\.limit_down=/    { s=$1; sub(/^equipe_devices\./,"",s); sub(/\.limit_down$/,"",s);    gsub(/\047/,"",$2); dl[s]=$2+0 }
  		/\.limit_up=/      { s=$1; sub(/^equipe_devices\./,"",s); sub(/\.limit_up$/,"",s);      gsub(/\047/,"",$2); ul[s]=$2+0 }
  		END { for (s in en) if (en[s]=="1" && (dl[s]>0 || ul[s]>0)) exit 0; exit 1 }
  	'
  }
  ```
  *Impacto:* Reduz de O(3N) para 2 forks constantes (~10–50× mais rápido em `doctor.sh`) e respeita `ARK_ROOT`.

---

### `ark_ipv6_prefix_hygiene()` (`root/usr/lib/ark/common.sh:L1954-L2099`) — Nota: C
- **O que faz e papel arquitetural:** Executa higiene de IPv6 pós-reconexão PPPoE: desativa `accept_ra` em `br-lan`/`br-guest`/`pppoe-*`, isola rota default do próprio roteador (`iif lo`) na tabela 253 (prio 32767), purga endereços/rotas/vizinhos GUA obsoletos na `br-lan` e manipula `/tmp/odhcpd-piodir` + `odhcpd`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT` (retorna `0` imediatamente se definido). Exige `ubus`, `jsonfilter`, `ip`, `ark_is_satellite_or_ap`, `ark_ipv6_expand_prefix64`. Altera sysctl, tabela de rotas/regras IPv6, endereços/NDP da `br-lan`, `/tmp/odhcpd-piodir` e reinicia `odhcpd`. Não usa lock. Retorna `0`.
- **Chamadores reais e ordem:** Hotplugs `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L36,L40`, `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L60,L99,L129,L139,L167,L286`, `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene:L10,L12`; init `root/etc/init.d/ark-hardware-tune:L427`; auditoria `root/usr/lib/ark/modules/doctor.sh:L1103`.
- **Auditoria de engenharia:**
  - **BUG P0 — Sabotagem da RFC 9096 §3.5 (`L1-P0-301`, L2064–L2096):** Quando detecta prefixo antigo em `/tmp/odhcpd-piodir/*`, executa `/etc/init.d/odhcpd reload`, **apaga `rm -rf /tmp/odhcpd-piodir/*` (L2082)** e imediatamente executa `/etc/init.d/odhcpd restart` (L2095). Ao reiniciar com `piodir` vazio, o `odhcpd` perde o registro dos prefixos obsoletos e **deixa de anunciar RAs com `Valid Lifetime = 0` e `Preferred Lifetime = 0`**, deixando clientes LAN (sobretudo celulares Wi-Fi em power-save) presos no prefixo morto até expirar o lifetime original (45–90 min)!
  - **Concorrência / Debounce TOCTOU (`L1-P1-303`, L1959–L1967):** 3 hooks distintos (`15-ark-ipv6-hygiene`, `05-ark-pppoe-babyjumbo`, `10-ark-ipv6-hygiene`) disparam simultaneamente na reconexão PPPoE. O debounce via `/tmp/ark-ipv6-hygiene.ts` faz `cat` + `>` sem lock nem `mv` atômico, permitindo execução concorrente de duas instâncias e duplo `odhcpd restart`. Mesmo problema de escrita não-atômica em `/tmp/ark-active-lan-v6pfx` (L2090).
  - **Roteamento IPv6 / Multi-PPPoE (`L1-P1-303`, L1982–L2003):** (a) O loop `for ppp_path in /sys/class/net/pppoe-*` usa `ip -6 route replace default ... table 253` — em Dual-PPPoE (`pppoe-wan` + `pppoe-wan2`), o segundo sobrescreve a rota do primeiro na tabela 253. (b) Se a operadora instalar rota default ponto-a-ponto sem `via` (`default dev pppoe-wan proto static`), `$gw` (L1990) fica vazio e a tabela 253 não é preenchida, mas L1998–L2001 ainda apaga a rota `proto ra`, podendo deixar o roteador (`iif lo`) sem rota default IPv6. (c) `ip -6 rule del prio 32767` remove qualquer regra existente na prio 32767.
  - **Performance / Forks (`L1-P1-303`, L2024–L2061):** Invoca `ark_ipv6_expand_prefix64` (fork de `awk`) **uma vez por endereço, rota e vizinho NDP** (`ip -6 neigh show dev br-lan`). Em LAN com 150 clientes IPv6, gera >160 forks de `awk` a cada evento PPPoE.
  - *POSIX:* L1959 usa `${root_prefix}` após L1956 garantir `[ -z "$root_prefix" ]` (código morto); SC2155 em L2088.
- **Confronto com upstream:**
  - `openwrt/odhcpd` (`master`, `src/router.c:L611-L629,L872-L905` e `src/statefiles.c:L220-L340`): `piodir` foi introduzido exatamente para implementar RFC 9096 §3.5 (*"Any prefixes that were previously advertised by the CE router via PIOs in RA messages, but that have now become stale, MUST be advertised with PIOs that have the 'Valid Lifetime' and the 'Preferred Lifetime' set to 0"*). O próprio `odhcpd` expira entradas vencidas em `router_clear_expired_ra_pio()` (`router.c:L579-L609`). Apagar `piodir` manualmente anula o mecanismo.
  - Kernel Linux `v6.12` (`net/ipv6/fib6_rules.c:L525-L531`): regras default IPv6 são apenas `0 -> RT6_TABLE_LOCAL` e `32766 (0x7FFE) -> RT6_TABLE_MAIN` (não existe regra default 32767 em IPv6; tabela 253 é `RT_TABLE_DEFAULT`). `Documentation/networking/ip-sysctl.rst:L2276-L2292`: `accept_ra=0` em `br-lan`/`br-guest` é correto para roteador (impede RAs maliciosos da LAN).
- **Sugestão (Nota C -> A):**
  1. **Não apagar `/tmp/odhcpd-piodir/*`** — apenas recarregar `odhcpd` (`reload` / `SIGUSR1` ou `ubus`) para disparar RAs de deprecação RFC 9096 §3.5 imediatamente preservando o histórico de PIOs.
  2. Suportar rota PPPoE sem `via` na tabela 253 (`ip -6 route replace default ${gw:+via "$gw"} dev "$ppp_dev" table 253`).
  3. Serializar com `flock` (ou lock de diretório) e fazer o filtro de endereços/rotas/vizinhos em uma única passagem `awk`.
  ```sh
  # Antes (L2064-L2097)
  if [ "$stale_pio" -eq 1 ]; then
  	[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
  	rm -rf /tmp/odhcpd-piodir/* 2>/dev/null || true
  	purged=1
  fi
  ...
  if [ "$purged" -eq 1 ]; then
  	[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
  fi

  # Depois
  # Preserva /tmp/odhcpd-piodir para que o odhcpd envie PIOs com valid=0/preferred=0 (RFC 9096 §3.5)
  if [ "$purged" -eq 1 ]; then
  	[ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd reload >/dev/null 2>&1 || true
  fi
  ```
  *Impacto:* Restaura deprecação instantânea RFC 9096 §3.5 para clientes LAN (iOS/Android/macOS/Windows), elimina >150 forks por reconexão e fecha a corrida de hotplug.

---

### `ark_auto_enable_factory_wifi()` (`root/usr/lib/ark/common.sh:L2103-L2137`) — Nota: B
- **O que faz e papel arquitetural:** Habilita rádios Wi-Fi (`disabled=0`) apenas quando **todos** os rádios estão no estado virgem de fábrica do OpenWrt (`disabled=1`) e o usuário não desativou explicitamente o Wi-Fi (`wifi_user_disabled != 1`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `equipe_dashboard.main.wifi_user_disabled`, `wireless.@wifi-device`. Exige `ark_qca_coldboot_busy`. Retorna `0` se opt-out/sem config/ativou rádios; retorna `1` se algum rádio já estava ativo.
- **Chamadores reais e ordem:** `root/etc/uci-defaults/99-ark-router-theme:L60` (primeiro boot) e `root/usr/lib/ark/modules/doctor.sh:L1593`.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `$uci_cmd` sem aspas (L2106) quebra se `ARK_ROOT` tiver espaços (`L1-P1-301`). SC2155 em L2108, L2121. L2119 e L2126 executam `uci show wireless` duas vezes e a regex `[a-zA-Z0-9_]*` ignora seções com hífen.
  - *Concorrência / Segurança:* Respeita corretamente `ark_qca_coldboot_busy` (guardrail DNR-03 para IPQ5332) e `wifi_user_disabled=1`. Porém em L2132 dispara `(sleep 1; wifi reload ...; rm -f ...)` em background sem coordenar com `ark_mutation.lock` ou `ark_invalidate_caches()` (remove manualmente apenas `ark-stations-cache.*` e `ark-hw-cache.*`, esquecendo `ark-iw-info.cache`).
  - *Contrato de saída:* Retorna `1` no caso normal (rádios já ligados) e `0` nos demais — confuso, embora os chamadores usem `|| true`.
- **Confronto com upstream:** No OpenWrt stock (`package/network/config/wifi-scripts`), `wifi config` cria todos os `wifi-device` com `option disabled '1'` por segurança no primeiro boot. O critério `total_radios == disabled_radios` com flag `wifi_user_disabled` respeita a intenção do usuário.
- **Sugestão (Nota B -> A):** Usar `_ark_uci`, iterar uma única vez salvando a lista de rádios, e chamar `ark_invalidate_caches` no subshell.
  ```sh
  # Antes (L2119-L2132)
  for r in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-device$/\1/p'); do ...
  ...
  (sleep 1; wifi reload >/dev/null 2>&1 || wifi up >/dev/null 2>&1 || true; rm -f "${ARK_ROOT}/tmp"/ark-stations-cache.* "${ARK_ROOT}/tmp"/ark-hw-cache.* 2>/dev/null || true) </dev/null >/dev/null 2>&1 &

  # Depois
  radios="$(_ark_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-device$/\1/p')"
  for r in $radios; do ... done
  # No background subshell:
  (sleep 1; wifi reload >/dev/null 2>&1 || wifi up >/dev/null 2>&1 || true; ark_invalidate_caches) </dev/null >/dev/null 2>&1 &
  ```
  *Impacto:* Menos forks, suporta `ARK_ROOT` com espaços e invalida também `ark-iw-info.cache`.

---

### `ark_dev_supports_mtu()` (`root/usr/lib/ark/common.sh:L2140-L2171`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se a interface física base suporta o MTU solicitado (ex.: 1508 para PPPoE RFC 4638 Baby Jumbo) checando driver blacklist (`ag71xx`, `fec`), `maxmtu` do kernel via netlink (`ip -d link show`) e, se necessário, teste live `ip link set`.
- **Contrato / forma correta de chamar:** `$1=dev_name`, `$2=req_mtu` (default `1508`). Lê `ARK_ROOT`, `ARK_TEST_DEV_MTU`. Retorna `0` se suportado, `1` se não suportado ou `$1` vazio.
- **Chamadores reais e ordem:** `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L283` (`eth0 1508`); `common.sh:L2278` (`ark_ensure_phys_device_mtu`).
- **Auditoria de engenharia:**
  - **Interrupção de tráfego live (`L1-P1-304`, L2163–L2168):** Mesmo quando o kernel já reporta `maxmtu` via `ip -d link show` (`IFLA_MAX_MTU`), a função só retorna cedo em caso de *falha* (`req_mtu > max_k_mtu`, L2156) e prossegue executando `ip link set "$base_dev" mtu "$req_mtu"` seguido de `ip link set "$base_dev" mtu "$orig_mtu"` em interface em produção! Em drivers como `stmmac`/`dwmac`, `r8169`, `mvneta` e versões mais antigas de `mtk_soc_eth`, `.ndo_change_mtu` reinicia os anéis RX/TX DMA e descarta pacotes ou derruba temporariamente a portadora (e um SIGTERM entre L2163 e L2165 deixa o MTU alterado).
  - *POSIX:* SC2155 em L2155 e L2159; L2146 não sanitiza `$req_mtu` não numérico antes de `-le` (suprimido por `2>/dev/null`).
- **Confronto com upstream:**
  - Kernel Linux `v6.12` (`net/core/rtnetlink.c:L1145`): o kernel expõe `IFLA_MAX_MTU` (`maxmtu` em `ip -d link show`) diretamente de `net_device->max_mtu` (desde Linux 4.10).
  - OpenWrt `openwrt-24.10` (`target/linux/ath79/files/drivers/net/ethernet/atheros/ag71xx/ag71xx_main.c:L39-L42,L1466-L1471`): `ag71xx` limita hardware MFL em SoCs antigos; já em Linux `v6.12` (`drivers/net/ethernet/freescale/fec_main.c:L4525`), `fec` define `ndev->max_mtu = PKT_MAXBUF_SIZE - ETH_HLEN - ETH_FCS_LEN` (~2032 B), tornando a blacklist de `fec` conservadora em kernels modernos.
- **Sugestão (Nota B -> A):** Se `max_k_mtu` foi retornado pelo kernel e `req_mtu <= max_k_mtu` (com exceção de drivers sabidamente mentirosos), retornar `0` sem disparar `ip link set` destrutivo no caminho de dados.
  ```sh
  # Antes (L2155-L2168)
  local max_k_mtu="$(ip -d link show "$base_dev" 2>/dev/null | sed -n 's/.*maxmtu \([0-9][0-9]*\).*/\1/p' | head -n 1)"
  if [ -n "$max_k_mtu" ] && [ "$req_mtu" -gt "$max_k_mtu" ] 2>/dev/null; then
  	return 1
  fi
  ...
  if ip link set "$base_dev" mtu "$req_mtu" 2>/dev/null; then ...

  # Depois
  local max_k_mtu
  max_k_mtu="$(ip -d link show "$base_dev" 2>/dev/null | sed -n 's/.*maxmtu \([0-9][0-9]*\).*/\1/p' | head -n 1)"
  if [ -n "$max_k_mtu" ] 2>/dev/null; then
  	[ "$req_mtu" -le "$max_k_mtu" ] 2>/dev/null && return 0
  	return 1
  fi
  ```
  *Impacto:* Elimina resets espúrios de DMA e quedas momentâneas de tráfego durante checagens de Baby Jumbo.

---

### `_ark_set_single_device_mtu()` (`root/usr/lib/ark/common.sh:L2175-L2253`) — Nota: B
- **O que faz e papel arquitetural:** Helper interno que consolida seções `config device` duplicadas para uma interface física ou VLAN 802.1Q, aplica `mtu` no UCI `network`, preenche atributos `type=8021q`/`ifname`/`vid` quando `*.*`, commita e aplica o MTU no kernel.
- **Contrato / forma correta de chamar:** `$1=dev_name`, `$2=target_mtu` (default `1508`). Lê `ARK_ROOT`. Exige `is_swconfig`. Altera e commita `network`, altera MTU no kernel/sysfs. Retorna `1` se `$1` vazio, `0` caso contrário.
- **Chamadores reais e ordem:** Exclusivamente `common.sh:L2279,L2280,L2285,L2287` (`ark_ensure_phys_device_mtu`).
- **Auditoria de engenharia:**
  - **Perda de estado na deduplicação (`L1-P1-305`, L2188–L2222):** Ao remover seções `config device` duplicadas para o mesmo `name`, preserva apenas `macaddr` (`mac_to_keep`) e descarta silenciosamente outras opções (`ports`, `ipv6`, `igmp_snooping`, `txqueuelen`, `rpfilter`) que estivessem nas seções secundárias. Pior no ramo `is_swconfig` (L2198–L2211): apaga **todas** as seções `config device` para `eth0|eth0.*`, perdendo inclusive `macaddr`!
  - *Validação / POSIX:* Não valida se `$target_mtu` é numérico no intervalo válido `[68..9000]`. `$uci_cmd` sem aspas quebra se `ARK_ROOT` tiver espaços (`L1-P1-301`). SC2155 em L2191.
  - *Concorrência:* Executa `uci commit network` sem adquirir `ark_mutation.lock` (depende do chamador; em `05-ark-pppoe-babyjumbo:L146` é chamado **antes** de adquirir o lock na L149!).
- **Confronto com upstream:** Em `openwrt/netifd` (`master`, `device.c:L446-L449` e `vlandev.c:L32-L37`), `config device` aceita `mtu >= 68`, `type='8021q'`, `ifname`, `vid`, `macaddr`. O tratamento especial para `swconfig` (`eth0|eth0.*`) evita conflito real com VLANs criadas por `config switch_vlan` no OpenWrt 19.07.
- **Sugestão (Nota B -> A):** Validar `$target_mtu`, usar `_ark_uci`, preservar `macaddr` (transferindo para `network.<iface>.macaddr` se necessário no ramo swconfig) e não apagar seções com opções extras sem migrá-las.
  ```sh
  # Antes (L2178-L2182)
  local target_mtu="${2:-1508}"
  [ -n "$dev_name" ] || return 1
  local root_prefix="${ARK_ROOT:-}"
  local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"

  # Depois
  local target_mtu="${2:-1508}"
  [ -n "$dev_name" ] || return 1
  case "$target_mtu" in ''|*[!0-9]*) return 1 ;; esac
  [ "$target_mtu" -ge 68 ] && [ "$target_mtu" -le 9000 ] || return 1
  # E no ramo swconfig (L2201), só deletar se type=8021q ou sem macaddr customizado
  ```
  *Impacto:* Evita corrupção de `network` por MTU inválido e perda de propriedades de `config device`.

---

### `ark_ensure_phys_device_mtu()` (`root/usr/lib/ark/common.sh:L2255-L2288`) — Nota: B
- **O que faz e papel arquitetural:** Orquestra a configuração de MTU em interface física e, caso seja subinterface VLAN 802.1Q (`*.*` ou `device` com `option ifname`), aplica primeiro na interface pai e depois na filha, fazendo fallback para 1500 se o driver não suportar `>1500`.
- **Contrato / forma correta de chamar:** `$1=phys_dev`, `$2=target_mtu` (default `1508`). Lê `ARK_ROOT`. Exige `ark_dev_supports_mtu`, `_ark_set_single_device_mtu`. Retorna `0` se aplicou `$target_mtu`, `1` se `$1` vazio ou se recuou para 1500 por limite de hardware.
- **Chamadores reais e ordem:** 29 referências: `05-ark-pppoe-babyjumbo:L35,L146`, `modules/ezsetup.sh:L1671,L1701`, `modules/doctor.sh:L429,L491`, `modules/network.sh:L141,L157,L160,L178,L194,L683,L751,L855,L868,L1871,L1899,L2400,L2407,L2415,L2434,L2441,L2446` e `pppoe-turbo.sh`. Todos passam `(dev, mtu)`.
- **Auditoria de engenharia:**
  - *POSIX:* `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` (`L1-P1-301`). Loop L2269–L2274 faz 1 `uci get` por `config device`.
  - *Preservação de estado:* Em L2279–L2281, quando `ark_dev_supports_mtu` falha para `target_mtu > 1500`, força incondicionalmente `1500` em pai e filho mesmo que o usuário tivesse um MTU menor configurado (ex.: `1480`), e realiza dois `uci commit network` separados (um no pai, outro no filho).
- **Confronto com upstream:** Alinhado com a exigência do kernel Linux (802.1Q VLAN `vlan_dev_change_mtu` impede MTU da VLAN acima do MTU da interface real pai) e com RFC 4638 (MTU físico 1508 para PPPoE 1500).
- **Sugestão (Nota B -> A):** Usar `_ark_uci` e, no fallback L2278, só rebaixar para `1500` se o MTU atual for `> 1500` (não sobrescrever MTUs `< 1500`).
  ```sh
  # Antes (L2278-L2282)
  if [ "$target_mtu" -gt 1500 ] 2>/dev/null && ! ark_dev_supports_mtu "${parent_dev:-$phys_dev}" "$target_mtu"; then
  	[ -n "$parent_dev" ] && [ "$parent_dev" != "$phys_dev" ] && _ark_set_single_device_mtu "$parent_dev" 1500
  	_ark_set_single_device_mtu "$phys_dev" 1500
  	return 1
  fi

  # Depois
  if [ "$target_mtu" -gt 1500 ] 2>/dev/null && ! ark_dev_supports_mtu "${parent_dev:-$phys_dev}" "$target_mtu"; then
  	local cur_p_mtu
  	cur_p_mtu="$(cat "${root_prefix}/sys/class/net/${parent_dev:-$phys_dev}/mtu" 2>/dev/null || echo 1500)"
  	[ "${cur_p_mtu:-1500}" -gt 1500 ] 2>/dev/null && {
  		[ -n "$parent_dev" ] && [ "$parent_dev" != "$phys_dev" ] && _ark_set_single_device_mtu "$parent_dev" 1500
  		_ark_set_single_device_mtu "$phys_dev" 1500
  	}
  	return 1
  fi
  ```
  *Impacto:* Preserva MTUs inferiores a 1500 configurados manualmente e evita commits desnecessários.

---

### `ark_ensure_wan_mtu_fix()` (`root/usr/lib/ark/common.sh:L2291-L2311`) — Nota: A
- **O que faz e papel arquitetural:** Garante `mtu_fix='1'` (TCP MSS clamping dinâmico por rota) em todas as zonas de firewall WAN e túneis VPN (`wan*`, `wireguard`, `zerotier`, `tailscale`, `amneziawg*`, `clat*`, `vpn*`) e recarrega o firewall se houver mudança.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Altera e commita UCI `firewall`; recarrega `/etc/init.d/firewall` se `ARK_ROOT` vazio e `changed=1`. Exit code `0`.
- **Chamadores reais e ordem:** `05-ark-pppoe-babyjumbo:L20`, `modules/network.sh:L200,L2508`, `modules/doctor.sh:L433,L504,L528`.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* `$uci_cmd` sem aspas (L2294) quebra com espaços em `ARK_ROOT` (`L1-P1-301`). Boas práticas: só commita e recarrega firewall se `changed=1` (idempotente) e respeita `[ -z "$root_prefix" ]` antes de chamar `/etc/init.d/firewall reload`.
  - *Segurança / Estado:* Seguro; `mtu_fix=1` é proteção anti-blackhole TCP tanto em `fw3` quanto em `fw4`.
- **Confronto com upstream:** Validado em `openwrt/firewall4` (`master`, `root/usr/share/firewall4/templates/ruleset.uc:L434,L468` e `zone-mssfix.uc:L1-L8`): `mtu_fix=1` gera regras nftables `tcp flags syn / syn,fin,rst tcp option maxseg size set rt mtu` em egress e ingress, ajustando o MSS automaticamente ao PMTU real da rota.
- **Sugestão (Nota A -> S):** Substituir `$uci_cmd` por função auxiliar `_ark_uci` para suportar `ARK_ROOT` com espaços.
  ```sh
  # Antes (L2294)
  local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
  # Depois: usar _ark_uci com aspas em "$root_prefix/etc/config"
  ```
  *Impacto:* Portabilidade total em sandboxes com espaços no caminho.

---

### `ark_probe_path_mtu()` (`root/usr/lib/ark/common.sh:L2315-L2409`) — Nota: D
- **O que faz e papel arquitetural:** Sonda o Path MTU (PMTUD) de uma interface WAN contra alvos públicos Anycast (`1.1.1.1`, `8.8.8.8`, `9.9.9.9`) ou alvo customizado, grava o resultado em `/tmp/ark-mtu-probed-<iface>` e imprime o MTU descoberto em `stdout`.
- **Contrato / forma correta de chamar:** `$1=iface` (default `wan`), `$2=custom_target` (opcional). Lê `ARK_ROOT`, UCI `network.<iface>.*`, `/sys/class/net/<dev>/mtu`. Exige `traceroute`. Grava `/tmp/ark-mtu-probed-$iface` e imprime inteiro MTU. Exit code `0`.
- **Chamadores reais e ordem:** `05-ark-pppoe-babyjumbo:L90`, `modules/network.sh:L1941,L2431`, `root/usr/lib/ark/pppoe-turbo.sh:L280`.
- **Auditoria de engenharia:**
  - **BUG P0 #1 — Falso positivo garantido em PMTU blackhole (`L1-P0-302`, L2395):** Em BusyBox `traceroute`, qualquer hop que **expira por timeout** (pacote DF descartado silenciosamente pelo roteador/ONT!) imprime ` 1  *` e ` 2  *`. A regex da L2395 `grep -qE '^[[:space:]]*[12][[:space:]]'` **casa literalmente com ` 1  *`**! Assim, na presença de um buraco negro de PMTU, a função declara sucesso na **primeira iteração** (`1500` ou `2000`)! (Note que `05-ark-pppoe-babyjumbo:L206` já usa a regex correta `grep -Eq ' [0-9]+\.[0-9]+ ms'`, comprovando o defeito em `common.sh`.)
  - **BUG P0 #2 — BusyBox `traceroute -F` é NO-OP no Linux (`L1-P0-302`, L2380):** O BusyBox upstream (`networking/traceroute.c:L1022-L1025`) aplica `-F` exclusivamente dentro de `#ifdef IP_DONTFRAG`, constante BSD que **não existe** nos headers do kernel Linux (`include/uapi/linux/in.h` define apenas `IP_MTU_DISCOVER` / `IP_PMTUDISC_DO`), e o OpenWrt (`openwrt-24.10` `package/utils/busybox/patches/`) não aplica patch para isso. Sem o pacote completo `iputils-ping`/`traceroute`, os pacotes saem **sem bit DF garantido**, invalidando o PMTUD.
  - **Escopo global / Path traversal / Escrita dupla (`L1-P2-303`):** (a) L2348 `for h in ...` não declara `local h`, poluindo a variável global `$h` do chamador! (b) `$iface` não é validado antes de gravar em `/tmp/ark-mtu-probed-$iface` (risco de path traversal se chamador repassar argumento RPC não sanitizado). (c) L2361–L2362 e L2405–L2406 gravam o mesmo arquivo **duas vezes** quando `root_prefix=""`, de forma não-atômica (`>`). (d) L2322 testa `[ ! -d "/sys/class/net" ]` — em testes sandbox em hosts Linux (onde `/sys/class/net` existe), o bypass de mock falha e executa `traceroute` real! (e) Comentário L2313 promete IPv4 e IPv6, mas código só sonda IPv4 (`-4`). (f) `$uci_cmd` sem aspas (`L1-P1-301`); SC2155 em L2323, L2328, L2334, L2342.
- **Confronto com upstream:**
  - BusyBox `master` (`networking/traceroute.c:L1022-L1025,L1132,L1152-L1155`): `#ifdef IP_DONTFRAG ... setsockopt_1(sndsock, IPPROTO_IP, IP_DONTFRAG); #endif` e `printf("%2d", ttl); ... printf("  *");`.
  - Linux `v6.12` (`include/uapi/linux/in.h:L108,L133-L137`): define `IP_MTU_DISCOVER` (`10`), `IP_PMTUDISC_DO` (`2`), `IP_PMTUDISC_PROBE` (`3`), e **não** define `IP_DONTFRAG`.
- **Sugestão (Nota D -> A):** Validar `$iface`, declarar `local h`, usar `ping -4 -M do -s $((cand - 28))` (iputils) quando disponível ou validar resposta real com RTT (`[0-9]+\.[0-9]+ ms`) no `traceroute` (preferindo `traceroute` completo se presente e sinalizando ausência de DF no BusyBox), e gravar cache atomicamente (`tmp` + `mv`).
  ```sh
  # Antes (L2348, L2395, L2405-L2406)
  for h in 1.1.1.1 8.8.8.8 9.9.9.9; do ...
  if printf '%s' "$out" | grep -qE '^[[:space:]]*[12][[:space:]]'; then
  	best_mtu="$cand"
  	break
  fi
  printf '%s\n' "$best_mtu" > "${root_prefix}/tmp/ark-mtu-probed-$iface" 2>/dev/null || true
  [ -z "$root_prefix" ] && printf '%s\n' "$best_mtu" > "/tmp/ark-mtu-probed-$iface" 2>/dev/null || true

  # Depois
  local h
  case "$iface" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
  # Preferir iputils ping -M do quando suportado (DF real via IP_PMTUDISC_DO no Linux):
  if ping -4 -M do -c 1 -W 1 127.0.0.1 >/dev/null 2>&1; then
  	if ping -4 -M do -I "$dev" -s "$((cand - 28))" -c 1 -W 1 "$target" >/dev/null 2>&1; then
  		best_mtu="$cand"; break
  	fi
  elif printf '%s' "$out" | grep -Eq '^[[:space:]]*[12][[:space:]]+[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+.*[0-9]+\.[0-9]+[[:space:]]*ms'; then
  	best_mtu="$cand"; break
  fi
  # Escrita atômica única:
  local _cache_f="${root_prefix}/tmp/ark-mtu-probed-$iface"
  printf '%s\n' "$best_mtu" > "${_cache_f}.$$.tmp" 2>/dev/null && mv -f "${_cache_f}.$$.tmp" "$_cache_f" 2>/dev/null || true
  ```
  *Impacto:* Corrige detecção real de buraco negro PMTU em fibras/PPPoE/4G/Starlink e elimina poluição de variável global e escrita dupla.

---

### `ark_get_min_wan_mtu()` (`root/usr/lib/ark/common.sh:L2412-L2481`) — Nota: B
- **O que faz e papel arquitetural:** Calcula o menor MTU efetivo de Camada 3 entre as interfaces `wan[0-9]*` configuradas (cobrindo PPPoE, DHCP, Static e modems 4G/5G QMI/MBIM/NCM/WWAN/3G/ModemManager), considerando MTU manual, sysfs, cache sondado e defaults.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `network.wan*.*`, `equipe_dashboard.wan_profiles.*_manual_mtu`, `/sys/class/net/*/mtu`, `/tmp/ark-mtu-probed-*`. Imprime inteiro MTU (`>=1280`, fallback `1500`) em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L2491` (`ark_optimal_wg_mtu`), `common.sh:L2521` (`ark_sync_lan_ipv6_ra_mtu`).
- **Auditoria de engenharia:**
  - *Lógica de WANs inativas (`L1-P2-304`, L2417):* Não verifica `network.$w.disabled='1'` nem `network.$w.auto='0'`. Uma `wan2` desativada com `proto=pppoe` (default 1492) ou `mtu=1400` reduz artificialmente `min_wan_mtu`, rebaixando `ra_mtu` da LAN e o MTU do WireGuard mesmo quando apenas a `wan` 1500B está ativa!
  - *Protocolos:* L2444 não inclui `qmi-sh` (usado em `speedify.sh:L506`), `6in4`, `6rd` ou `dslite`.
  - *POSIX:* `$uci_cmd` sem aspas (`L1-P1-301`). Boa proteção em L2459–L2461: ignora `k_mtu > 1500` (portas DSA/Baby Jumbo 1504/1508).
- **Confronto com upstream:** No OpenWrt `netifd`, interfaces podem ser desabilitadas via `option disabled '1'` ou `option auto '0'` (mantendo `proto`). Respeitar essas flags evita cálculo contaminado por perfis inativos.
- **Sugestão (Nota B -> A):** Pular interfaces com `disabled=1` ou `auto=0` e usar `_ark_uci`.
  ```sh
  # Antes (L2417-L2418)
  for w in $($uci_cmd show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
  	proto="$($uci_cmd get "network.$w.proto")"

  # Depois
  for w in $(_ark_uci show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p'); do
  	[ "$(_ark_uci get "network.$w.disabled" || echo 0)" = "1" ] && continue
  	[ "$(_ark_uci get "network.$w.auto" || echo 1)" = "0" ] && continue
  	proto="$(_ark_uci get "network.$w.proto")"
  ```
  *Impacto:* Impede que WANs secundárias desativadas degradem `ra_mtu` e o MTU do WireGuard.

---

### `ark_optimal_wg_mtu()` (`root/usr/lib/ark/common.sh:L2487-L2511`) — Nota: A
- **O que faz e papel arquitetural:** Calcula o MTU ótimo para túneis WireGuard (`wg0`, `wgclient`): `1380` para Starlink/4G/5G ou `min_wan_mtu <= 1460`, ou `min_wan_mtu - 80` limitado em `[1280, 1420]`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `equipe_dashboard.wan_profiles.*`, `equipe_dashboard.main.starlink_mode`, `starlink_telemetry.global.enabled`. Exige `ark_get_min_wan_mtu`. Imprime inteiro em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L2534` (`ark_sync_lan_ipv6_ra_mtu`); `modules/vpn.sh:L870,L1039,L1298`.
- **Auditoria de engenharia:**
  - *POSIX:* `$uci_cmd` sem aspas (`L1-P1-301`). L2492 checa apenas `wan wan1 wan2`, omitindo `wan3`/`wan4` (inconsistente com `ark_get_min_wan_mtu` que itera `wan[0-9]*`).
  - *Cálculo:* Correto, conservador e sem risco de underflow (`[ "$opt_mtu" -lt 1280 ] && opt_mtu=1280`).
- **Confronto com upstream:** Validado em Linux `v6.12` (`drivers/net/wireguard/device.c:L280-L281`): `overhead = MESSAGE_MINIMUM_LENGTH (32) + sizeof(struct udphdr) (8) + max(sizeof(struct ipv6hdr) (40), sizeof(struct iphdr) (20)) = 80` bytes -> `1500 - 80 = 1420`, `1492 - 80 = 1412`, mínimo IPv6 RFC 8200 = `1280`. Exato!
- **Sugestão (Nota A -> S):** Usar `_ark_uci` e iterar `wan wan1 wan2 wan3 wan4`.
  ```sh
  # Antes (L2492)
  for w in wan wan1 wan2; do
  # Depois
  for w in wan wan1 wan2 wan3 wan4; do
  ```
  *Impacto:* Cobertura consistente em roteadores Multi-WAN de 4 links e compatibilidade com `ARK_ROOT` contendo espaços.

---

### `ark_sync_lan_ipv6_ra_mtu()` (`root/usr/lib/ark/common.sh:L2515-L2552`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza `dhcp.lan.ra_mtu` (limitado em `<= 1500`) e o MTU das interfaces WireGuard (`wg0`, `wgclient`, somente se ainda em valores gerenciados/padrão) com base em `ark_get_min_wan_mtu` e `ark_optimal_wg_mtu`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Exige `ark_get_min_wan_mtu`, `ark_optimal_wg_mtu`. Altera/commita `dhcp` e `network`, recarrega `odhcpd` e aplica `ip link set dev <wg> mtu`. Não adquire lock. Exit code `0`.
- **Chamadores reais e ordem:** `05-ark-pppoe-babyjumbo:L58,L98,L127,L137,L165,L281`, `modules/network.sh:L201,L2509`, `pppoe-turbo.sh:L290`, `modules/doctor.sh:L434,L516,L529`.
- **Auditoria de engenharia:**
  - *Vazamento de sandbox e modo AP (`L1-P2-304`, L2518):* `[ -f "${root_prefix}/etc/config/dhcp" ] || [ -f /etc/config/dhcp ] || return 0` checa `/etc/config/dhcp` do **host** mesmo quando `ARK_ROOT` está definido! Também não verifica `ark_is_satellite_or_ap` (em modo AP sem servidor RA, commita `dhcp` e tenta recarregar `odhcpd` à toa).
  - *Preservação de estado:* Excelente guarda em L2538 para WireGuard (só atualiza se vazio ou `1420|1412|1380`, preservando MTU manual do usuário). Porém em L2544 executa `ip link set dev "$wg_if" mtu "$opt_wg_mtu"` mesmo quando `cur_wg_mtu == opt_wg_mtu` (fork desnecessário a cada hotplug).
  - *POSIX:* `$uci_cmd` sem aspas (`L1-P1-301`).
- **Confronto com upstream:** Em `openwrt/odhcpd` (`master`, `src/config.c:L1586-L1599`), `ra_mtu` é automaticamente limitado ao `if_mtu` da interface (`br-lan`, 1500) e ao intervalo `[1280, 65535]`; o clamp `<= 1500` na L2525 evita anunciar MTU > 1500 para clientes L2 da LAN.
- **Sugestão (Nota B -> A):** Corrigir guarda de `ARK_ROOT` na L2518, pular `ra_mtu` em modo AP/satélite e só invocar `ip link set` quando o MTU efetivo da interface divergir.
  ```sh
  # Antes (L2518, L2543-L2545)
  [ -f "${root_prefix}/etc/config/dhcp" ] || [ -f /etc/config/dhcp ] || return 0
  ...
  if [ -z "$root_prefix" ] && [ -d "/sys/class/net/$wg_if" ]; then
  	ip link set dev "$wg_if" mtu "$opt_wg_mtu" 2>/dev/null || true
  fi

  # Depois
  [ -f "${root_prefix}/etc/config/dhcp" ] || return 0
  ...
  if [ -z "$root_prefix" ] && [ -d "/sys/class/net/$wg_if" ] && [ "$(cat "/sys/class/net/$wg_if/mtu" 2>/dev/null)" != "$opt_wg_mtu" ]; then
  	ip link set dev "$wg_if" mtu "$opt_wg_mtu" 2>/dev/null || true
  fi
  ```
  *Impacto:* Elimina vazamento de sandbox e evita chamadas `ip link set` redundantes em túneis WireGuard ativos.

---

### `ark_ensure_phys_device_mac()` (`root/usr/lib/ark/common.sh:L2557-L2662`) — Nota: C
- **O que faz e papel arquitetural:** Consolida clonagem de MAC em seções `config device` da porta física (e aplica live via `ip link set`) ou, quando `$2` é vazio, remove a clonagem e tenta restaurar o MAC permanente de fábrica via `ethtool -P`, sysfs, `ip -d link` ou `/etc/board.json`.
- **Contrato / forma correta de chamar:** `$1=phys_dev`, `$2=target_mac` (vazio para restaurar fábrica). Lê `ARK_ROOT`, `/etc/board.json`. Exige `is_swconfig`. Altera e **commita** UCI `network` e modifica endereço MAC no kernel. Retorna `1` se `$1` vazio, `0` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L3065` (`add_lan_port`), `modules/network.sh:L210,L212,L215,L217,L684,L686,L752,L856,L858,L869,L1872,L1896`, `modules/doctor.sh:L1148`.
- **Auditoria de engenharia:**
  - **Ausência de validação de MAC (`L1-P1-306`, L2605–L2618):** Aceita qualquer string não-vazia em `$target_mac` sem validar formato `XX:XX:XX:XX:XX:XX` nem rejeitar endereço multicast (bit 0 do primeiro octeto = 1) ou `00:00:00:00:00:00`, corrompendo `network.@device[*].macaddr`.
  - **Destruição de opções de `config device` (`L1-P1-306`, L2624–L2630 e L2577–L2583):** Ao limpar clonagem, apaga toda a seção `config device` checando apenas 4 opções (`mtu`, `ports`, `type`, `vid`) — destruindo silenciosamente `ipv6`, `igmp_snooping`, `rpfilter`, `txqueuelen`, `promisc`, `dadtransmits`, `multicast`! E no ramo `is_swconfig` (L2580–L2582) apaga todas as seções `eth0|eth0.*` incondicionalmente.
  - **Falha silenciosa `-EBUSY` no kernel (`L1-P1-306`, L2617, L2658):** `ip link set dev "$phys_dev" address ...` em interface `UP` retorna `-EBUSY` na maioria dos drivers Ethernet sem `IFF_LIVE_ADDR_CHANGE`; suprimido por `2>/dev/null || true`, deixando kernel e UCI dessincronizados até um `network reload` / `ifdown+ifup`.
  - **Fallback com colisão WAN/LAN em `board.json` (L2651, L2653):** Se `wan.macaddr` estiver ausente, cai para `lan.macaddr` (e vice-versa), podendo atribuir MAC duplicado entre portas WAN e LAN.
  - **Caminho sysfs inexistente no Linux mainline (L2638):** `/sys/class/net/$phys_dev/perm_addr` não existe em `net/core/net-sysfs.c` (código morto inofensivo, pois `ethtool -P` e `ip -d link` cobrem antes/depois).
  - *POSIX:* `$uci_cmd` sem aspas (`L1-P1-301`); SC2155 em L2624–L2627.
- **Confronto com upstream:**
  - Linux `v6.12` (`net/ethernet/eth.c:L275-L284`): `eth_prepare_mac_addr_change()` retorna `-EBUSY` se `!(dev->priv_flags & IFF_LIVE_ADDR_CHANGE) && netif_running(dev)` e `-EADDRNOTAVAIL` se `!is_valid_ether_addr()`.
  - Linux `v6.12` (`net/core/net-sysfs.c:L164`, `net/core/rtnetlink.c:L1962-L1964`): sysfs expõe apenas `address`; o endereço permanente sai via rtnetlink `IFLA_PERM_ADDRESS` (`ip -d link show` -> `permaddr`) e `ETHTOOL_GPERMADDR` (`ethtool -P`).
  - `openwrt/openwrt` (`openwrt-23.05`/`24.10`, `package/base-files/files/bin/config_generate:L119-L150`): `board.json` pode ter `network.wan.macaddr` e `network.lan.macaddr` distintos.
- **Sugestão (Nota C -> A):** Validar `$target_mac` (unicast, 6 octetos hex), só apagar a seção `device` se nenhuma outra opção além de `name` permanecer (via `uci show "network.$primary_sec"`), e não cruzar fallback entre `wan.macaddr` e `lan.macaddr`.
  ```sh
  # Antes (L2605-L2630)
  if [ -n "$target_mac" ]; then
  	target_mac="$(printf '%s' "$target_mac" | tr 'a-f' 'A-F')"
  ...
  if [ -z "$dev_mtu" ] && [ -z "$dev_ports" ] && [ -z "$dev_type" ] && [ -z "$dev_vid" ]; then
  	$uci_cmd delete "network.$primary_sec"
  fi

  # Depois
  if [ -n "$target_mac" ]; then
  	target_mac="$(printf '%s' "$target_mac" | tr 'a-f' 'A-F')"
  	printf '%s' "$target_mac" | grep -Eq '^[0-9A-F]{2}(:[0-9A-F]{2}){5}$' || return 1
  	[ "$target_mac" != "00:00:00:00:00:00" ] && [ "$target_mac" != "FF:FF:FF:FF:FF:FF" ] || return 1
  	case "${target_mac%%:*}" in *[13579BDF]) return 1 ;; esac # rejeita multicast
  ...
  # Na limpeza: remover seção apenas se restarem somente =device e .name=
  if [ "$(_ark_uci show "network.$primary_sec" 2>/dev/null | grep -cvE '(=device$|\.name=)')" -eq 0 ]; then
  	_ark_uci delete "network.$primary_sec"
  fi
  ```
  *Impacto:* Bloqueia MACs inválidos/multicast, preserva todas as propriedades de `config device` e evita colisão MAC entre WAN e LAN.

---

### `ez_get()` (`root/usr/lib/ark/common.sh:L2670-L2670`) — Nota: A
- **O que faz e papel arquitetural:** Primitiva one-liner de leitura de chaves UCI da seção `equipe_dashboard.setup.<chave>` com valor default em `$2`.
- **Contrato / forma correta de chamar:** `$1=chave`, `$2=default`. Lê UCI `equipe_dashboard.setup.$1`. Imprime valor sem newline em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 102 referências: `common.sh:L2681` (`cleanup_backup`) e 101 chamadas em `root/usr/lib/ark/modules/ezsetup.sh` (L993–L1790). Todos passam `(key, default)`.
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Compacta, segura e com quoting correto (`"$1"`, `"$2"`). Sem variáveis globais vazadas.
  - *Isolamento `ARK_ROOT`:* Não aplica `${ARK_ROOT:+-c "$ARK_ROOT/etc/config"}`, lendo sempre o UCI do host em testes sandbox.
  - *Performance:* 1 fork `uci get` por chave (em `ez-setup-status` gera ~40 forks; aceitável pois não está no fast-path de polling contínuo de 2–3 s).
- **Confronto com upstream:** Uso padrão de `uci -q get` (retorna 1 se opção ausente, acionando o fallback `|| printf '%s' "$2"`).
- **Sugestão (Nota A -> S):** Respeitar `ARK_ROOT` opcionalmente.
  ```sh
  # Antes (L2670)
  ez_get() { uci -q get "equipe_dashboard.setup.$1" 2>/dev/null || printf '%s' "$2"; }
  # Depois
  ez_get() { uci -q ${ARK_ROOT:+-c "$ARK_ROOT/etc/config"} get "equipe_dashboard.setup.$1" 2>/dev/null || printf '%s' "$2"; }
  ```
  *Impacto:* Isolamento total em testes unitários com `ARK_ROOT`.

---

### `ez_set()` (`root/usr/lib/ark/common.sh:L2672-L2672`) — Nota: A
- **O que faz e papel arquitetural:** Primitiva one-liner que garante a seção `equipe_dashboard.setup=ezsetup` e define a opção `$1=$2` sem commitar (permite batching pelo chamador).
- **Contrato / forma correta de chamar:** `$1=chave`, `$2=valor`. Altera staging UCI `equipe_dashboard` (chamador deve executar `uci commit equipe_dashboard`). Exit code do segundo `uci -q set`.
- **Chamadores reais e ordem:** `common.sh:L867` (`ez_backup`), `modules/ezsetup.sh:L956` (`ez_progress`), `L1509` (loop de chaves validadas), `L1788` (`ez_set state applied`).
- **Auditoria de engenharia:**
  - *POSIX/BusyBox ash:* Quoting correto. Ignora `ARK_ROOT`. Executa dois forks `uci` (`set setup=ezsetup` a cada chamada, mesmo em lotes de 30 chaves em `ezsetup.sh`).
  - *Segurança:* Não valida caracteres de `$1` (chaves são whitelisted nos chamadores atuais).
- **Confronto com upstream:** Compatível com `uci set <config>.<section>=<type>` e `<config>.<section>.<option>=<value>` em OpenWrt 19.07–25.12.
- **Sugestão (Nota A -> S):** Respeitar `ARK_ROOT` e validar `$1` como identificador UCI (`[a-zA-Z0-9_]`).
  ```sh
  # Antes (L2672)
  ez_set() { uci -q set equipe_dashboard.setup=ezsetup; uci -q set "equipe_dashboard.setup.$1=$2"; }
  # Depois
  ez_set() {
  	case "$1" in ''|*[!A-Za-z0-9_]*) return 1 ;; esac
  	if [ -n "${ARK_ROOT:-}" ]; then
  		uci -q -c "$ARK_ROOT/etc/config" set equipe_dashboard.setup=ezsetup
  		uci -q -c "$ARK_ROOT/etc/config" set "equipe_dashboard.setup.$1=$2"
  	else
  		uci -q set equipe_dashboard.setup=ezsetup
  		uci -q set "equipe_dashboard.setup.$1=$2"
  	fi
  }
  ```
  *Impacto:* Isolamento `ARK_ROOT` e defesa em profundidade contra injeção de chave UCI.

---

### `cleanup_backup()` (`root/usr/lib/ark/common.sh:L2674-L2687`) — Nota: B
- **O que faz e papel arquitetural:** Gera um snapshot `.tar.gz` em `/tmp` via `sysupgrade -b` (com fallback para `ez_backup`) antes de ações destrutivas de limpeza ou desativação de IPv6, registrando o caminho em `equipe_dashboard.cleanup.last_backup`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Exige `sysupgrade` ou `ez_backup` + `ez_get`. Grava arquivo em `/tmp`, commita `equipe_dashboard`, imprime caminho em `stdout`. Exit code `0` em sucesso, `1` em falha.
- **Chamadores reais e ordem:** `modules/ezsetup.sh:L195` (`cleanup-*`), `modules/network.sh:L2808` (`ipv6-disable`).
- **Auditoria de engenharia:**
  - **Segurança — Backup com credenciais legível por todos em `/tmp` (`L1-P1-307`, L2679–L2680):** `sysupgrade -b "$file"` inclui `/etc/shadow`, chaves privadas WireGuard/Dropbear e senhas PPPoE/Wi-Fi em `/etc/config/*`. Não define `umask 077` nem `chmod 600 "$file"`, criando o tarball em `/tmp` (diretório `1777`) com permissão default `0644`! Além disso, o nome é previsível (`$stamp-$$`) sem `mktemp`.
  - **Consumo de RAM/tmpfs (`L1-P1-307`):** Diferentemente de `ez_backup` (L865, que mantém apenas os 3 mais recentes), `cleanup_backup` **nunca poda** arquivos `ark-router-before-cleanup-*.tar.gz` antigos em `/tmp`.
  - *Isolamento `ARK_ROOT`:* L2680 chama `sysupgrade -b` (que lê `/etc` real, ignorando `ARK_ROOT`) e L2683–L2685 ignoram `ARK_ROOT` no `uci`.
- **Confronto com upstream:** Validado em `openwrt/openwrt` (`openwrt-24.10`, `package/base-files/files/sbin/sysupgrade:L50,L96-L99`): `-b|--create-backup <file>` cria `.tar.gz` com todos os arquivos listados em `/etc/sysupgrade.conf` e `/lib/upgrade/keep.d/` usando o `umask` corrente do processo.
- **Sugestão (Nota B -> A):** Aplicar `(umask 077; sysupgrade -b ...)` + `chmod 600`, pular `sysupgrade` quando `ARK_ROOT` estiver definido, e rotacionar mantendo os 3 backups mais recentes.
  ```sh
  # Antes (L2680-L2686)
  if command -v sysupgrade >/dev/null 2>&1; then sysupgrade -b "$file" >/dev/null 2>&1 || return 1
  else ez_backup >/dev/null || return 1; file="$(ez_get backup '')"
  fi

  # Depois
  if [ -z "${ARK_ROOT:-}" ] && command -v sysupgrade >/dev/null 2>&1; then
  	(umask 077 && sysupgrade -b "$file" >/dev/null 2>&1) || return 1
  	chmod 600 "$file" 2>/dev/null || true
  	ls -1t "$_tmp_base"/ark-router-before-cleanup-*.tar.gz 2>/dev/null | tail -n +4 | xargs rm -f 2>/dev/null || true
  else
  	ez_backup >/dev/null || return 1; file="$(ez_get backup '')"
  fi
  ```
  *Impacto:* Protege `/etc/shadow` e chaves VPN contra leitura local em `/tmp` e impede crescimento ilimitado da tmpfs.

---

### `ark_kill_package_fetchers()` (`root/usr/lib/ark/common.sh:L2689-L2694`) — Nota: B
- **O que faz e papel arquitetural:** Encerra processos `apk`/download de pacotes travados varrendo `ps w` por padrões de URL/comando do gerenciador `apk`.
- **Contrato / forma correta de chamar:** Sem argumentos. Sem globais/locks. Envia `SIGTERM` para todos os PIDs casados. Exit code `0`.
- **Chamadores reais e ordem:** Exclusivamente `common.sh:L2704,L2707` (`ark_run_limited`).
- **Auditoria de engenharia:**
  - **Kill colateral amplo e lacuna `opkg` (`L1-P2-305`, L2691–L2693):** (a) Varre a tabela global de processos sem restringir aos filhos do comando expirado e sem excluir `$$`, podendo matar um `apk`/`curl` legítimo de outra sessão ou script de manutenção. (b) Envia apenas `SIGTERM` (mesmo na segunda chamada em `ark_run_limited:L2707` após `kill -9 "$pid"`, nunca escalando para `SIGKILL` nos fetchers travados em rede). (c) Não casa `opkg update` / `opkg install` em OpenWrt 19.07–24.10!
  - *POSIX:* Pipe `| while read -r pid` roda em subshell (inofensivo aqui pois não exporta variáveis).
- **Confronto com upstream:** OpenWrt 19.07–24.10 usa `opkg` (`uclient-fetch`/`wget` baixando `Packages.gz` / `*.ipk`) e OpenWrt 25.12 usa `apk` (`packages.adb` / `APKINDEX`).
- **Sugestão (Nota B -> A):** Aceitar um parâmetro opcional de sinal (`SIGTERM`/`KILL`), excluir `$$`, e cobrir também `opkg` (ou melhor: isolar processo em subgrupo/PPID em `ark_run_limited` para matar apenas a árvore do processo expirado).
  ```sh
  # Antes (L2689-L2694)
  ark_kill_package_fetchers() {
  	local pid
  	ps w 2>/dev/null | awk '/downloads\.openwrt\.org|packages\.adb|APKINDEX|apk update|apk fetch/ && !/awk/ {print $1}' | while read -r pid; do
  		[ -n "$pid" ] && kill "$pid" 2>/dev/null || true
  	done
  }

  # Depois
  ark_kill_package_fetchers() {
  	local sig="${1:-TERM}" pid
  	ps w 2>/dev/null | awk -v self="$$" '/downloads\.openwrt\.org|packages\.adb|APKINDEX|apk (update|fetch|add)|opkg (update|install)|Packages\.gz/ && !/awk/ && $1 != self {print $1}' | while read -r pid; do
  		[ -n "$pid" ] && kill "-$sig" "$pid" 2>/dev/null || true
  	done
  }
  ```
  *Impacto:* Compatibilidade dual `opkg`/`apk`, proteção contra suicídio de PID e limpeza efetiva com `KILL` na segunda passagem.

---

### `ark_run_limited()` (`root/usr/lib/ark/common.sh:L2696-L2715`) — Nota: B
- **O que faz e papel arquitetural:** Executa um comando arbitrário com timeout em segundos (`$1`), encerrando-o com `SIGTERM`/`SIGKILL` e retornando `124` se exceder o limite.
- **Contrato / forma correta de chamar:** `$1=seconds` (inteiro positivo), `$2..$N=comando e argumentos`. Exige `ark_kill_package_fetchers`. Retorna o exit code do comando ou `124` em timeout.
- **Chamadores reais e ordem:** `modules/speedify.sh:L197,L198,L690,L691`; `modules/devices.sh:L1554,L1564,L1573,L1576,L1772,L1773`. Todos passam `(segundos, cmd, args...)`.
- **Auditoria de engenharia:**
  - **Efeito colateral global em timeouts não-`apk` (`L1-P2-305`, L2704, L2707):** Quando chamado para `speedtest-go` (`devices.sh:L1772-L1773`) ou `$cli disconnect` (`speedify.sh:L690-L691`), um timeout dispara `ark_kill_package_fetchers` globalmente!
  - **Falta de validação de `$seconds` (`L1-P2-305`, L2697, L2702):** Se `$seconds` for vazio ou não-numérico, `[ "$i" -ge "$seconds" ]` gera erro no `ash` e o loop pode rodar indefinidamente até o comando terminar.
  - *Processos netos órfãos / Granularidade:* Só mata `$pid`, não os processos filhos de `$pid` (se `$2` for um wrapper shell). Polling de `sleep 1` adiciona até 1 s de latência em comandos rápidos (ex.: `speedify_cli disconnect` que termina em 100 ms ainda espera o `sleep 1` completar se o `while` iniciou antes da saída).
- **Confronto com upstream:** `timeout` (GNU/BusyBox) adota exit code `124` para timeout (contrato seguido corretamente aqui). Em BusyBox no OpenWrt, `timeout -k 2 "$seconds" "$@"` pode não estar habilitado em builds antigos (`19.07`), justificando o wrapper POSIX.
- **Sugestão (Nota B -> A):** Validar `$seconds` numérico e só invocar `ark_kill_package_fetchers` quando o comando for `apk`/`opkg`.
  ```sh
  # Antes (L2697-L2708)
  local seconds="$1" pid i=0
  shift
  ...
  	ark_kill_package_fetchers

  # Depois
  local seconds="$1" cmd_bin pid i=0
  case "$seconds" in ''|*[!0-9]*) seconds=30 ;; esac
  shift
  cmd_bin="${1:-}"
  ...
  	case "$cmd_bin" in apk|opkg|*/apk|*/opkg) ark_kill_package_fetchers TERM ;; esac
  ```
  *Impacto:* Elimina kills colaterais durante timeouts de Speedtest/Speedify e previne loop infinito em argumento inválido.

---

### `guest_l3_device()` (`root/usr/lib/ark/common.sh:L2717-L2722`) — Nota: A
- **O que faz e papel arquitetural:** Obtém o netdev de Camada 3 (`l3_device`, fallback `device`) da interface UCI `guest` via `ubus` e valida o nome com `valid_net_device`.
- **Contrato / forma correta de chamar:** Sem argumentos. Exige `ubus`, `jsonfilter` e `validation.sh` (`valid_net_device`). Imprime nome da interface em `stdout`; retorna `0` se válido, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/sqm.sh:L1347` (`dev="$(guest_l3_device || true)"`).
- **Auditoria de engenharia:**
  - *Performance:* Executa `ubus call network.interface.guest status` **duas vezes** (L2719 e L2720) quando `l3_device` está ausente, em vez de capturar o JSON uma única vez.
  - *POSIX / Segurança:* Variável `local dev`, validação de device com `valid_net_device` (`validation.sh:L141`). Limpo e seguro.
- **Confronto com upstream:** `ubus call network.interface.<name> status` do `netifd` expõe `l3_device` e `device` em todos os OpenWrt 19.07–25.12.
- **Sugestão (Nota A -> S):** Cachear a saída do `ubus` em variável local.
  ```sh
  # Antes (L2718-L2721)
  local dev
  dev="$(ubus call network.interface.guest status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
  [ -n "$dev" ] || dev="$(ubus call network.interface.guest status 2>/dev/null | jsonfilter -e '@.device' 2>/dev/null || true)"

  # Depois
  local st dev
  st="$(ubus call network.interface.guest status 2>/dev/null || true)"
  dev="$(printf '%s' "$st" | jsonfilter -e '@.l3_device' 2>/dev/null || true)"
  [ -n "$dev" ] || dev="$(printf '%s' "$st" | jsonfilter -e '@.device' 2>/dev/null || true)"
  ```
  *Impacto:* Elimina 1 IPC `ubus` redundante quando a interface guest ainda não tem `l3_device`.

---

### `active_wan_networks()` (`root/usr/lib/ark/common.sh:L2724-L2730`) — Nota: B
- **O que faz e papel arquitetural:** Enumera em `stdout` (um por linha) os nomes das seções UCI `network.wan[0-9]*` cujo `proto` seja `dhcp`, `pppoe` ou `static`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network`. Imprime nomes de interfaces WAN em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 16 referências: `common.sh:L1510`, `modules/doctor.sh:L206,L546`, `modules/starlink.sh:L24,L116,L179`, `modules/sqm.sh:L1442,L1930,L1979,L2057,L2165,L2236,L2260`, `modules/network.sh:L353,L1981,L1998`.
- **Auditoria de engenharia:**
  - **Cegueira para WAN 4G/5G e WANs desativadas (`L1-P1-308`, L2726–L2729):** (1) Aceita somente `dhcp|pppoe|static`, **omitindo** protocolos celulares/USB suportados pelo restante do projeto (`qmi`, `qmi-sh`, `mbim`, `ncm`, `wwan`, `3g`, `modemmanager`, `dhcpv6` — compare com `ark_get_min_wan_mtu:L2444` e `speedify.sh:L506`). Em roteadores com modem 4G/5G, `active_wan_networks()` retorna vazio, quebrando SQM, Starlink e Doctor! (2) Não checa `network.<w>.disabled='1'` nem `network.<w>.auto='0'`, reportando como "ativa" uma `wan2` desativada.
  - *Isolamento `ARK_ROOT`:* Ignora `ARK_ROOT` (`uci -q` direto no host).
  - *POSIX:* Quoting adequado; `while IFS= read -r` limpo.
- **Confronto com upstream:** `openwrt/openwrt` (`netifd`) suporta `proto` `qmi`, `mbim`, `ncm`, `wwan`, `3g`, `modemmanager`, `dhcpv6` além de `dhcp`/`pppoe`/`static`, e controla ativação com `disabled` e `auto`.
- **Sugestão (Nota B -> A):** Filtrar `disabled=1`/`auto=0`, expandir protocolos de modem/IPv6 e respeitar `ARK_ROOT`.
  ```sh
  # Antes (L2724-L2730)
  active_wan_networks() {
  	local network_section proto
  	uci -q show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p' | while IFS= read -r network_section; do
  		proto="$(uci -q get "network.$network_section.proto")"
  		case "$proto" in dhcp|pppoe|static) printf '%s\n' "$network_section" ;; esac
  	done
  }

  # Depois
  active_wan_networks() {
  	local network_section proto dis auto
  	_ark_uci show network 2>/dev/null | sed -n 's/^network\.\(wan[0-9]*\)=interface$/\1/p' | while IFS= read -r network_section; do
  		dis="$(_ark_uci get "network.$network_section.disabled" || echo 0)"
  		auto="$(_ark_uci get "network.$network_section.auto" || echo 1)"
  		[ "$dis" = "1" ] || [ "$auto" = "0" ] && continue
  		proto="$(_ark_uci get "network.$network_section.proto")"
  		case "$proto" in dhcp|pppoe|static|qmi|qmi-sh|mbim|ncm|wwan|3g|modemmanager|dhcpv6) printf '%s\n' "$network_section" ;; esac
  	done
  }
  ```
  *Impacto:* Restaura SQM/Doctor/MWAN em WANs 4G/5G e elimina atuação em WANs desativadas.

---

### `ark_wan_base_phys_dev()` (`root/usr/lib/ark/common.sh:L2733-L2756`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o dispositivo físico pai de uma subinterface VLAN 802.1Q (`*.*`) via `config device` (`type=8021q` -> `ifname`) ou fallback `${dev_name%%.*}` em plataformas não-swconfig.
- **Contrato / forma correta de chamar:** `$1=dev_name`. Exige `is_swconfig`. Imprime nome base em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 9 chamadas reais: `modules/network_ipv6_mwan.sh:L289`, `modules/netwatch.sh:L357`, `modules/network.sh:L79,L660,L738,L749,L806,L807` (mais 1 comentário L269).
- **Auditoria de engenharia:**
  - *Performance / Forks:* Chama `is_swconfig` (L2736, que executa `swconfig dev switch0 show`) **mesmo quando `$dev_name` não contém ponto (`*.*`)**, desperdiçando um fork de `swconfig` em toda chamada para interfaces físicas (`wan`, `eth1`).
  - *Isolamento `ARK_ROOT`:* Ignora `ARK_ROOT` nos comandos `uci -q` (L2739–L2743).
  - *POSIX:* Variáveis `local` e quoting corretos.
- **Confronto com upstream:** Schema `config device` com `type='8021q'` e `ifname` verificado em `openwrt/netifd` (`master`, `vlandev.c:L32-L37`).
- **Sugestão (Nota A -> S):** Inverter a ordem para testar `case "$dev_name" in *.*)` antes de chamar `is_swconfig`, e respeitar `ARK_ROOT`.
  ```sh
  # Antes (L2736-L2738)
  if ! is_swconfig; then
  	case "$dev_name" in
  		*.*)

  # Depois
  case "$dev_name" in
  	*.*)
  		if ! is_swconfig; then
  ```
  *Impacto:* Elimina fork desnecessário de `swconfig` no caminho comum sem VLAN.

---

### `ark_has_ppe_offload()` (`root/usr/lib/ark/common.sh:L2759-L2775`) — Nota: B
- **O que faz e papel arquitetural:** Detecta capacidade de hardware offloading PPE/WED/NSS/ECM verificando nós em `/sys/kernel/debug`, `/sys/module`, plataforma WED (`15010000.wed`) e fallback heurístico em `/tmp/sysinfo/{board_name,model}` para SoCs MediaTek.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, sysfs/debugfs e `/tmp/sysinfo/*`. Exit code `0` se detectado, `1` caso contrário.
- **Chamadores reais e ordem:** `modules/network.sh:L2245`, `modules/doctor.sh:L533`.
- **Auditoria de engenharia:**
  - **Vazamento de host em sandbox (`L1-P2-308`, L2771):** O `grep` passa **tanto** `/tmp/sysinfo/board_name /tmp/sysinfo/model` (host!) **quanto** `"${root_prefix}/tmp/sysinfo/..."` incondicionalmente! Sob `ARK_ROOT`, lê a identidade do hospedeiro.
  - **Falso positivo em MT7621 legado (`L1-P2-308`, L2771):** Assume PPE ativo para qualquer `mt7621` pelo nome da placa, embora o OpenWrt `19.07` e `21.02` (kernels 4.14/5.4) não possuam driver mainline de `mtk_ppe` no MT7621 (introduzido em OpenWrt 22.03 / Linux 5.10).
  - *Hardware Filogic 880 / MT7622:* L2765 checa apenas `15010000.wed` (MT7981/MT7986); MT7622 usa `10300000.wed` (coberto pelo glob `debug/ppe*` se debugfs montado).
- **Confronto com upstream:** Em OpenWrt `22.03–25.12` (`target/linux/mediatek`, `net/ethernet/mediatek/mtk_ppe_debugfs.c`), o kernel expõe `/sys/kernel/debug/mtk_ppe/entries` (ou `/sys/kernel/debug/ppe*` em QSDK/vendors). Em `19.07`/`21.02`, MT7621 não possui `mtk_ppe` no `nf_flow_table`.
- **Sugestão (Nota B -> A):** Isolar caminhos de `/tmp/sysinfo` sob `ARK_ROOT` e restringir o fallback heurístico `mt7621` para kernel `>= 5.10` (ou `is_fw4`).
  ```sh
  # Antes (L2771)
  if grep -qiE 'mt7981|mt7986|mt7988|mt7621|mt7622|filogic' /tmp/sysinfo/board_name /tmp/sysinfo/model "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/sysinfo/model" 2>/dev/null; then

  # Depois
  if grep -qiE 'mt7981|mt7986|mt7988|mt7622|filogic' "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/sysinfo/model" 2>/dev/null; then
  	return 0
  fi
  if is_fw4 && grep -qiE 'mt7621' "${root_prefix}/tmp/sysinfo/board_name" "${root_prefix}/tmp/sysinfo/model" 2>/dev/null; then
  	return 0
  fi
  ```
  *Impacto:* Corrige isolamento em testes sandbox e evita indicar offload PPE inexistente em MT7621 OpenWrt 19.07/21.02.

---

### `sqm_device_for_network()` (`root/usr/lib/ark/common.sh:L2777-L2791`) — Nota: B
- **O que faz e papel arquitetural:** Resolve o nome do netdev de Camada 3 no qual o SQM (`tc`/CAKE) deve ser anexado para uma seção UCI `network.<sec>` (`pppoe-<sec>` para PPPoE, senão `ubus l3_device`, senão `network.<sec>.device`, senão `<sec>`).
- **Contrato / forma correta de chamar:** `$1=network_section` (ex.: `wan`, `wan2`). Exige `uci`, `ubus`, `jsonfilter`. Imprime nome do dispositivo em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 18 referências: `modules/doctor.sh:L209`, `modules/sqm.sh:L796,L1274,L1932,L1981,L2059,L2167,L2238,L2262,L2303,L2401,L2646,L2649`, `modules/starlink.sh:L25,L186`, `modules/network.sh:L1957,L2280,L2381`.
- **Auditoria de engenharia:**
  - **Lacuna OpenWrt 19.07 (`ifname`) (`L1-P2-306`, L2788–L2789):** Quando a interface está temporariamente `down` (`ubus l3_device` vazio) em OpenWrt 19.07/21.02 legado, L2788 consulta apenas `network.$network_section.device` e **não** faz fallback para `network.$network_section.ifname` (ex.: `eth0.2`), caindo em L2789 para literal `"wan"` (que não existe em `/sys/class/net` em swconfig!), quebrando `sqm`!
  - *Isolamento `ARK_ROOT`:* Ignora `ARK_ROOT`.
  - *Qualidade:* Excelente proteção em L2785–L2787 evitando reutilizar `pppoe-*` residual quando o `proto` já mudou de `pppoe` para `dhcp`.
- **Confronto com upstream:** `openwrt/packages` (`openwrt-24.10`, `net/sqm-scripts/Makefile`) + `tohojo/sqm-scripts` (`master`, `platform/openwrt/sqm-init`) exigem o nome real de netdev Linux em `sqm.<sec>.interface`. OpenWrt `19.07` usava `option ifname`; `21.02+` migrou para `option device`.
- **Sugestão (Nota B -> A):** Adicionar fallback para `network.$network_section.ifname` antes de usar `$network_section` e respeitar `ARK_ROOT`.
  ```sh
  # Antes (L2788-L2789)
  [ -n "$device" ] || device="$(uci -q get "network.$network_section.device")"
  [ -n "$device" ] || device="$network_section"

  # Depois
  [ -n "$device" ] || device="$(_ark_uci get "network.$network_section.device")"
  [ -n "$device" ] || device="$(_ark_uci get "network.$network_section.ifname")"
  [ -n "$device" ] || device="$network_section"
  ```
  *Impacto:* Garante resolução correta do dispositivo SQM em OpenWrt 19.07/swconfig mesmo com WAN offline.

---

### `find_dhcp_host()` (`root/usr/lib/ark/common.sh:L2793-L2802`) — Nota: B
- **O que faz e papel arquitetural:** Busca em `/etc/config/dhcp` o nome da primeira seção `config host` cuja opção `mac` corresponda ao MAC passado em `$1`.
- **Contrato / forma correta de chamar:** `$1=MAC` (atualmente exige **MAIÚSCULAS**!). Imprime nome da seção (ex.: `ark_aabbccddeeff` ou `cfg03fe63`) em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L933`, `modules/system.sh:L177,L204`, `modules/devices.sh:L1933,L2071,L2088`. *(Verificado: todos os chamadores atuais normalizam `$mac` para maiúsculas antes da chamada, mitigando o bug hoje, mas o contrato da função é frágil.)*
- **Auditoria de engenharia:**
  - **Assimetria de case e falha em `list mac` multi-MAC (`L1-P2-306`, L2796–L2801):** (1) L2798 compara `toupper(value) == wanted` sem aplicar `toupper(wanted)` — qualquer novo chamador que passe MAC minúsculo falhará silenciosamente criando reservas duplicadas. (2) No OpenWrt `dnsmasq`, `config host` suporta `list mac` com múltiplos MACs (`dhcp.h1.mac='aa:bb:...' 'cc:dd:...'`). `gsub(/^\047|\047$/, "", value)` não separa elementos da lista, falhando em qualquer host com múltiplos MACs!
  - *POSIX / Shellcheck:* `local value key` (L2794) são variáveis mortas no shell (usadas apenas dentro do `awk` — `SC2034`). Ignora `ARK_ROOT`.
- **Confronto com upstream:** Em `openwrt/openwrt` (`openwrt-24.10`, `package/network/services/dnsmasq/files/dnsmasq.init:L347-L365`), `dhcp_host_add()` lê `config_get macs "$cfg" mac` aceitando múltiplos MACs na lista `mac`.
- **Sugestão (Nota B -> S):** Remover `local value key`, normalizar `toupper(wanted)` e percorrer todos os tokens de `mac` na linha.
  ```sh
  # Antes (L2793-L2802)
  find_dhcp_host() {
  	local value key
  	uci -q show dhcp 2>/dev/null | awk -F= -v wanted="$1" '
  		/\.mac=/ {
  			value=$2; gsub(/^\047|\047$/, "", value)
  			if (toupper(value) == wanted) {
  				key=$1; sub(/^dhcp\./, "", key); sub(/\.mac$/, "", key); print key; exit
  			}
  		}'
  }

  # Depois
  find_dhcp_host() {
  	_ark_uci show dhcp 2>/dev/null | awk -F= -v wanted="$1" '
  		BEGIN { wanted = toupper(wanted) }
  		/\.mac=/ {
  			n = split($2, arr, /[ \t]+/)
  			for (i = 1; i <= n; i++) {
  				v = arr[i]; gsub(/^\047|\047$/, "", v)
  				if (toupper(v) == wanted) {
  					k = $1; sub(/^dhcp\./, "", k); sub(/\.mac$/, "", k); print k; exit
  				}
  			}
  		}'
  }
  ```
  *Impacto:* Elimina duplicação de leases com MAC minúsculo ou `list mac` multi-interface e limpa aviso `SC2034`.

---

### `sanitize_dhcp_hostnames()` (`root/usr/lib/ark/common.sh:L2804-L2817`) — Nota: B
- **O que faz e papel arquitetural:** Sanitiza nomes de hosts no `/etc/config/dhcp` removendo caracteres inválidos (`[^a-zA-Z0-9_-]`) para evitar que o `dnsmasq` rejeite a configuração ao iniciar.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê e commita UCI `dhcp` se houver alteração. Exit code `0`.
- **Chamadores reais e ordem:** `modules/adblock.sh:L1312`, `modules/system.sh:L1213`, `modules/devices.sh:L2256`, `modules/network.sh:L1314`.
- **Auditoria de engenharia:**
  - **Filtro de seção amplo demais (`L1-P2-306`, L2806):** `uci -q show dhcp | grep -E '\.name='` seleciona **qualquer** seção do `dhcp` com opção `.name` — incluindo `config domain` (onde `option name 'router.lan'` TEM ponto legítimo!) ou `config cname`! Ao rodar `sed 's/[^a-zA-Z0-9_-]/-/g'`, transforma `option name 'app.lan'` de um `config domain` em `app-lan`, quebrando registros DNS locais customizados!
  - *Performance / Isolamento:* Ignora `ARK_ROOT`; executa 2 forks (`uci get` + `sed`) por seção.
- **Confronto com upstream:** Em `openwrt/openwrt` (`openwrt-24.10`, `package/network/services/dnsmasq/files/dnsmasq.init`), tanto `config host` quanto `config domain` e `config srvhost` usam a opção `name` — porém apenas `config host` representa nomes curtos de cliente DHCP (sem pontos), enquanto `config domain` contém FQDNs com `.`.
- **Sugestão (Nota B -> A):** Restringir a varredura exclusivamente às seções `=host$` de `/etc/config/dhcp`.
  ```sh
  # Antes (L2806)
  for h in $(uci -q show dhcp 2>/dev/null | grep -E '\.name=' | cut -d. -f2 | cut -d= -f1 | sort -u); do

  # Depois
  for h in $(_ark_uci show dhcp 2>/dev/null | sed -n 's/^dhcp\.\([^.=]*\)=host$/\1/p'); do
  ```
  *Impacto:* Impede corrupção de registros DNS `config domain` com pontos em `/etc/config/dhcp`.

---

### `apply_lan_dhcp_dns()` (`root/usr/lib/ark/common.sh:L2819-L2831`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza a opção DHCP 6 (DNS servers) em `dhcp.lan.dhcp_option` substituindo qualquer entrada `6,*` anterior e preservando demais opções DHCP.
- **Contrato / forma correta de chamar:** `$1=dns` (IPs separados por espaço; vazio remove opção 6). Não commita `dhcp` (chamador deve executar `uci commit dhcp`). Exit code `0` (ou status do último comando).
- **Chamadores reais e ordem:** 14 referências em `modules/adblock.sh:L1307,L1309`, `modules/network.sh:L1309,L1311`, `modules/system.sh:L1183,L1185,L1562`, `modules/doctor.sh:L2817,L2819`.
- **Auditoria de engenharia:**
  - **Word-splitting em opções DHCP com espaços (`L1-P2-306`, L2821–L2829):** `uci -q get dhcp.lan.dhcp_option` retorna todos os elementos da lista separados por espaço na mesma linha; `for opt in $old_options` quebra qualquer opção DHCP legítima contendo espaço (ex.: opção `43`, `119` ou `252` com texto/lista) em múltiplos itens inválidos.
  - **Cobertura incompleta da opção 6:** `case "$opt" in 6,*)` não remove `option:dns-server,...` nem `6` (forma sem IPs usada no `dnsmasq` para suprimir anúncio de DNS).
  - *Exit code sutil (L2830):* Quando `$dns` está vazio, `[ -n "$dns" ] && ...` termina a função com **exit code 1**, podendo abortar chamadores que chequem `||` ou `set -e`!
  - *Isolamento:* Ignora `ARK_ROOT`.
- **Confronto com upstream:** `openwrt/openwrt` (`openwrt-24.10`, `package/network/services/dnsmasq/files/dnsmasq.init:L262`) converte cada item de `list dhcp_option` em `--dhcp-option=<item>`.
- **Sugestão (Nota B -> A):** Ler itens preservando quoting via `uci -d '\n' get` (ou `uci show`), tratar `6|6,*|option:dns-server*`, respeitar `ARK_ROOT` e finalizar com `return 0`.
  ```sh
  # Antes (L2821-L2831)
  old_options="$(uci -q get dhcp.lan.dhcp_option 2>/dev/null || true)"
  uci -q delete dhcp.lan.dhcp_option
  for opt in $old_options; do ... done
  [ -n "$dns" ] && uci -q add_list dhcp.lan.dhcp_option="6,$(printf '%s' "$dns" | tr ' ' ',')"
  }

  # Depois
  old_options="$(_ark_uci -d '
  ' get dhcp.lan.dhcp_option 2>/dev/null || true)"
  _ark_uci delete dhcp.lan.dhcp_option
  printf '%s\n' "$old_options" | while IFS= read -r opt; do
  	[ -n "$opt" ] || continue
  	case "$opt" in 6|6,*|option:dns-server|option:dns-server,*) ;; *) _ark_uci add_list "dhcp.lan.dhcp_option=$opt" ;; esac
  done
  [ -n "$dns" ] && _ark_uci add_list "dhcp.lan.dhcp_option=6,$(printf '%s' "$dns" | tr ' ' ',')"
  return 0
  ```
  *Impacto:* Preserva opções DHCP complexas com espaços e corrige exit code `1` quando `$dns` é vazio.

---

### `same_managed_subnet()` (`root/usr/lib/ark/common.sh:L2833-L2861`) — Nota: B
- **O que faz e papel arquitetural:** Valida se um IPv4 candidato (`$1`) pertence à sub-rede das interfaces gerenciadas `lan` ou `guest` e difere do próprio IP do roteador.
- **Contrato / forma correta de chamar:** `$1=candidate_ipv4`. Exige `ubus`/`jsonfilter` ou `uci` e opcionalmente `ipcalc.sh`. Exit code `0` se pertence à sub-rede (e != router IP), `1` caso contrário.
- **Chamadores reais e ordem:** `modules/devices.sh:L1871,L1904,L2069`, `modules/system.sh:L198` (DMZ).
- **Auditoria de engenharia:**
  - **Quebra em máscaras não-classful (`/22`, `/23`, `/25`–`/30`) e rede/broadcast (`L1-P2-306`, L2843–L2858):** (1) Quando `ubus` não retorna `prefix` (interface down ou sandbox), o `case "$netmask"` reconhece apenas `/24`, `/16` e `/8`, forçando `/24` em redes `/22` (`255.255.252.0`, comuns em eventos!) ou `/25` — rejeitando IPs válidos ou aceitando IPs fora da sub-rede. (2) Mesmo com `ipcalc.sh`, não rejeita o **endereço de rede** (`NETWORK`, ex.: `.0`) nem o **broadcast** (`BROADCAST`, ex.: `.255`), permitindo configurar DMZ ou reserva estática no IP de broadcast! (3) Sem `ipcalc.sh` (L2857), `${managed_ip%.*}` assume sempre `/24`. (4) Chama `ubus call network.interface.$managed status` **duas vezes** por interface (L2836–L2837). Ignora `ARK_ROOT`.
- **Confronto com upstream:** Validado em `openwrt/openwrt` (`openwrt-24.10`, `package/base-files/files/bin/ipcalc.sh:L1-L30`): `ipcalc.sh` aceita diretamente `ipcalc.sh "$managed_ip" "$netmask"` (sem precisar traduzir máscara para CIDR) e imprime `NETWORK=...` e `BROADCAST=...`.
- **Sugestão (Nota B -> A):** Cachear o JSON do `ubus`, passar `"$managed_ip" "$netmask"` diretamente ao `ipcalc.sh` quando `prefix` faltar e rejeitar `candidate == NETWORK || candidate == BROADCAST`.
  ```sh
  # Antes (L2852-L2855)
  if command -v ipcalc.sh >/dev/null 2>&1; then
  	network="$(ipcalc.sh "$managed_ip/$prefix" 2>/dev/null | sed -n 's/^NETWORK=//p')"
  	candidate_network="$(ipcalc.sh "$candidate/$prefix" 2>/dev/null | sed -n 's/^NETWORK=//p')"
  	[ -n "$network" ] && [ "$network" = "$candidate_network" ] && return 0

  # Depois
  if command -v ipcalc.sh >/dev/null 2>&1; then
  	spec="${prefix:+$managed_ip/$prefix}"
  	[ -n "$spec" ] || spec="$managed_ip ${netmask:-255.255.255.0}"
  	eval "$(ipcalc.sh $spec 2>/dev/null | grep -E '^(NETWORK|BROADCAST|PREFIX)=')"
  	[ -n "${NETWORK:-}" ] && [ "$candidate" != "$NETWORK" ] && [ "$candidate" != "${BROADCAST:-}" ] || continue
  	candidate_network="$(ipcalc.sh "$candidate/${PREFIX:-24}" 2>/dev/null | sed -n 's/^NETWORK=//p')"
  	[ "$NETWORK" = "$candidate_network" ] && return 0
  ```
  *Impacto:* Suporte exato a qualquer máscara CIDR `/8`–`/30` e bloqueio de endereços de rede/broadcast em DMZ e reservas DHCP.

---

### `sync_adguard_ipv6()` (`root/usr/lib/ark/common.sh:L2863-L2895`) — Nota: D
- **O que faz e papel arquitetural:** Habilita ou desabilita resolução AAAA e servidores IPv6 (`bootstrap_dns`/`fallback_dns`) no arquivo YAML do AdGuard Home, valida a configuração com `--check-config` e recarrega o serviço (revertendo em caso de erro).
- **Contrato / forma correta de chamar:** `$1=enable_ipv6` (`1`/`true` ou `0`/`false`; se omitido, infere de `equipe_dashboard.ipv6.mode`). Edita `/etc/adguardhome/adguardhome.yaml`, altera dono/permissões e recarrega `/etc/init.d/adguardhome`. Exit code `0`.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L661` (`true`), `L1909` (`false`); `modules/adblock.sh:L893` (sem args).
- **Auditoria de engenharia:**
  - **SEGURANÇA P0 — Exposição de credenciais admin via `chmod 644` e `.bak_ipv6` (`L1-P0-303`, L2870, L2884, L2892):** `/etc/adguardhome/adguardhome.yaml` contém o bloco `users:` com hashes bcrypt da conta administrativa (protegido com `chmod 600` em `adblock.sh:L1164,L1168,L1177`). `sync_adguard_ipv6` executa **`chmod 644 "$yaml"`** tanto no sucesso quanto no rollback, tornando o arquivo legível por qualquer usuário/serviço local! Além disso, L2870 faz `cp -f "$yaml" "${yaml}.bak_ipv6"` com umask padrão (`0644`) e **nunca remove `${yaml}.bak_ipv6`** após sucesso, deixando cópia world-readable permanente na flash.
  - **Corrupção de YAML com listas vazias inline e edição não-atômica (`L1-P1-309`, L2872–L2882):** (1) Se `bootstrap_dns: []` ou `fallback_dns: []` existir em formato YAML inline vazio, `sed -i '/bootstrap_dns:/a \    - 2606:...'` produz YAML sintaticamente inválido (`bootstrap_dns: []\n    - 2606:...`), disparando rollback em L2889 em toda tentativa de ativar IPv6! (2) `\n` dentro do comando `a` do `sed` é extensão GNU e pode falhar/inserir literal em variantes POSIX/BusyBox `sed`. (3) Múltiplos `sed -i` reescrevem a flash in-place em vez de staging em arquivo temporário + `mv` atômico. (4) Hardcoda `/etc/adguardhome/adguardhome.yaml`, ignorando `ARK_ROOT`, `uci get adguardhome.config.config` e o padrão upstream `/etc/adguardhome.yaml`. (5) `chown -R adguardhome:adguardhome /etc/adguardhome /var/lib/adguardhome` (L2883) percorre recursivamente toda a base de dados/logs na flash em todo toggle.
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10`, `net/adguardhome/files/adguardhome.init:L24`): caminho padrão é `/etc/adguardhome.yaml` (configurável em `adguardhome.config.config`).
  - `AdguardTeam/AdGuardHome` (`master`, `internal/home/options.go:L186-L190`): `--check-config` existe e valida o YAML saindo com código != 0 se corrompido (uso em L2886 é válido).
  - Linux `chmod(2)` (`https://man7.org/linux/man-pages/man2/chmod.2.html`): `chmod 644` concede permissão `S_IRGRP | S_IROTH` a todos os usuários/serviços locais, revogando a proteção `0600` (`S_IRUSR | S_IWUSR`) de segredos/hashes bcrypt em `users:`.
- **Sugestão (Nota D -> A):** Manter `chmod 600` em `$yaml`, usar arquivo temporário em `/tmp` com `umask 077`, validar antes de `mv -f` atômico, remover backup ao final, tratar `bootstrap_dns: []` (convertendo para bloco YAML) e respeitar `ARK_ROOT` / `adguardhome.config.config`.
  ```sh
  # Antes (L2864, L2870-L2893)
  local enable_ipv6="${1:-}" cur_mode yaml="/etc/adguardhome/adguardhome.yaml"
  ...
  cp -f "$yaml" "${yaml}.bak_ipv6" 2>/dev/null || true
  sed -i '/^[[:space:]]*bootstrap_dns:/a \    - 2606:4700:4700::1111\n    - 2001:4860:4860::8888' "$yaml"
  ...
  chmod 644 "$yaml" 2>/dev/null || true

  # Depois
  local tmp_yaml
  tmp_yaml="${yaml}.tmp.$$"
  (umask 077 && cp -p "$yaml" "$tmp_yaml") || return 1
  # Usar awk (portátil BusyBox) tratando tanto `bootstrap_dns:` quanto `bootstrap_dns: []`,
  # validar /usr/bin/AdGuardHome --config "$tmp_yaml" --check-config ANTES de substituir:
  if [ ! -x /usr/bin/AdGuardHome ] || /usr/bin/AdGuardHome --config "$tmp_yaml" --check-config >/dev/null 2>&1; then
  	chmod 600 "$tmp_yaml" 2>/dev/null || true
  	chown adguardhome:adguardhome "$tmp_yaml" 2>/dev/null || true
  	mv -f "$tmp_yaml" "$yaml"
  else
  	rm -f "$tmp_yaml"
  	logger -t ark-adguard "Configuracao YAML do AdGuard invalida ao sincronizar IPv6; mantida versao anterior."
  	return 1
  fi
  ```
  *Impacto:* Fecha vazamento de credenciais (`0600`), elimina corrupção de YAML com `[]`, reduz escrita na flash e torna a atualização atômica.

---

### `firewall_wan_zone_section()` (`root/usr/lib/ark/common.sh:L2897-L2901`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o identificador da seção UCI em `/etc/config/firewall` cujo `name` seja `'wan'`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `firewall`. Imprime o nome da seção (ex.: `@zone[1]` ou `cfg03dc81`) em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 19 referências: `common.sh:L1286,L1441,L1751,L1762`, `modules/network_ipv6_mwan.sh` (7×), `modules/network.sh` (4×), `modules/ezsetup.sh` (2×), `modules/speedify.sh:L501`, `modules/system.sh:L713`.
- **Auditoria de engenharia:**
  - *POSIX / Performance:* 2 forks (`uci show | awk`), âncora exata `/\.name='\''wan'\''$/`, sem variáveis globais. Muito limpo!
  - *Isolamento:* Ignora `ARK_ROOT`.
- **Confronto com upstream:** `uci show firewall` formata valores escalares com aspas simples `firewall.<sec>.name='wan'` em todas as versões OpenWrt `19.07–25.12` (`fw3` e `fw4`).
- **Sugestão (Nota A -> S):** Usar `_ark_uci` para suportar `ARK_ROOT`.
  ```sh
  # Antes (L2898)
  uci -q show firewall 2>/dev/null | awk -F= '...'
  # Depois
  _ark_uci show firewall 2>/dev/null | awk -F= '...'
  ```
  *Impacto:* Compatibilidade com testes sandbox sob `ARK_ROOT`.

---

### `firewall_zone_has_network()` (`root/usr/lib/ark/common.sh:L2903-L2906`) — Nota: A
- **O que faz e papel arquitetural:** Predicado booleano que verifica se a rede `$2` está listada em `firewall.$1.network`.
- **Contrato / forma correta de chamar:** `$1=section`, `$2=network_name`. Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L498`, `modules/speedify.sh:L506`, `modules/network.sh:L258,L1152`, `modules/ezsetup.sh:L1711`.
- **Auditoria de engenharia:**
  - *Segurança / Regex (`L1-P2-307`, L2905):* `grep -qx "$network"` interpreta `$network` como expressão regular (`.` vira wildcard e string começando com `-` vira flag). Deve usar `grep -Fqx -- "$network"`. Ignora `ARK_ROOT`.
- **Confronto com upstream:** `uci -q get firewall.<sec>.network` devolve a lista de redes separadas por espaço em `fw3` e `fw4`.
- **Sugestão (Nota A -> S):** Usar `grep -Fqx --` e `_ark_uci`.
  ```sh
  # Antes (L2905)
  uci -q get "firewall.$section.network" 2>/dev/null | tr ' ' '\n' | grep -qx "$network"
  # Depois
  _ark_uci get "firewall.$section.network" 2>/dev/null | tr ' ' '\n' | grep -Fqx -- "$network"
  ```
  *Impacto:* Comparação literal exata sem interpretação de regex ou flags.

---

### `lan_bridge_section()` (`root/usr/lib/ark/common.sh:L2908-L2910`) — Nota: B
- **O que faz e papel arquitetural:** Localiza a seção UCI `config device` da bridge `br-lan` em `/etc/config/network`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network`. Imprime identificador da seção em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L2913,L3062,L3075`; `modules/port_topology.sh:L139`; `modules/network.sh:L47`.
- **Auditoria de engenharia:**
  - **Regex frouxa (`L1-P2-307`, L2909):** `/\.name=.br-lan./` não é ancorada no final e usa `.` como curinga — casa com `br-lan2`, `br-lan-guest` ou `Xbr-lanY`! Além disso, falta `2>/dev/null` no `uci -q show network` e ignora `ARK_ROOT`.
- **Confronto com upstream:** `openwrt/openwrt` (`openwrt-24.10`/`25.12`, `package/base-files/files/bin/config_generate:L115`) cria `config device` com `option name 'br-lan'`, serializado em `uci show` como `network.<sec>.name='br-lan'`.
- **Sugestão (Nota B -> S):** Ancorar exatamente em `/\.name='\''br-lan'\''$/` e usar `_ark_uci`.
  ```sh
  # Antes (L2909)
  uci -q show network | awk -F= '/\.name=.br-lan./ { key=$1; sub(/^network\./, "", key); sub(/\.name$/, "", key); print key; exit }'
  # Depois
  _ark_uci show network 2>/dev/null | awk -F= '/\.name='\''br-lan'\''$/ { key=$1; sub(/^network\./, "", key); sub(/\.name$/, "", key); print key; exit }'
  ```
  *Impacto:* Evita falso casamento com bridges auxiliares (`br-lan2`, `br-lan-iot`).

---

### `lan_bridge_port_count()` (`root/usr/lib/ark/common.sh:L2912-L2916`) — Nota: A
- **O que faz e papel arquitetural:** Conta quantas portas físicas/lógicas estão atualmente vinculadas à bridge `br-lan` (`network.<br>.ports`).
- **Contrato / forma correta de chamar:** Sem argumentos. Exige `lan_bridge_section`. Imprime inteiro em `stdout` (`0` se `br-lan` ausente). Exit code `0`.
- **Chamadores reais e ordem:** `modules/speedify.sh:L446` (`count="$(lan_bridge_port_count)"`, guarda anti-lockout antes de remover `lan1`).
- **Auditoria de engenharia:**
  - *Portabilidade (`wc -w`):* BusyBox `wc -w` imprime número sem espaços, mas BSD/macOS `wc -w` imprime espaços à esquerda (ex.: `"       4"`), o que pode quebrar comparações de string em testes unitários locais no macOS. SC2155 em L2913.
  - *OpenWrt 19.07 legado:* Em `19.07` (sem `config device` `br-lan`, usando `network.lan.ifname`), retorna `0` (o que em `speedify.sh:L446` atua de forma segura/fail-closed impedindo remoção). Ignora `ARK_ROOT`.
- **Confronto com upstream:** `openwrt/openwrt` (`openwrt-24.10`/`25.12`, `config_generate:L118`) armazena portas da bridge em `list ports` da seção `config device` de `br-lan`.
- **Sugestão (Nota A -> S):** Remover espaços de `wc -w`, separar declaração `local br` e respeitar `ARK_ROOT`.
  ```sh
  # Antes (L2912-L2916)
  lan_bridge_port_count() {
  	local br="$(lan_bridge_section)"
  	[ -n "$br" ] || { printf 0; return 0; }
  	uci -q get "network.$br.ports" 2>/dev/null | wc -w
  }

  # Depois
  lan_bridge_port_count() {
  	local br cnt
  	br="$(lan_bridge_section)"
  	[ -n "$br" ] || { printf '0'; return 0; }
  	cnt="$(_ark_uci get "network.$br.ports" 2>/dev/null | wc -w | tr -d ' ')"
  	printf '%s' "${cnt:-0}"
  }
  ```
  *Impacto:* Saída limpa e idêntica em BusyBox e macOS/BSD.

---

### `find_switch_vlan()` (`root/usr/lib/ark/common.sh:L2918-L2930`) — Nota: B
- **O que faz e papel arquitetural:** Encontra o índice UCI `@switch_vlan[N]` correspondente a um ID de VLAN swconfig (`$1`).
- **Contrato / forma correta de chamar:** `$1=target_vlan` (inteiro, ex.: `1` ou `2`). Imprime `@switch_vlan[N]` em `stdout`. Exit code `0` se encontrado, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L2934,L2949`, `modules/network_ipv6_mwan.sh:L420`, `modules/network.sh:L27,L677,L760,L892,L1599,L1657`.
- **Auditoria de engenharia:**
  - *Robustez / Forks:* Faz loop linear com `uci -q get network.@switch_vlan[$idx].vlan` (1 fork por VLAN) e **interrompe prematuramente** (`[ -z "$v" ] && break`) se existir uma seção `@switch_vlan[k]` sem opção `vlan` antes da seção desejada. Não distingue `device` em placas com múltiplos switches (`switch0`/`switch1`). Ignora `ARK_ROOT`.
- **Confronto com upstream:** Em OpenWrt legado `swconfig` (`19.07`–`22.03`), `uci show network` lista todas as `config switch_vlan` com `.vlan='<id>'` e `.device='switch0'`.
- **Sugestão (Nota B -> A):** Usar único `uci show network | awk` filtrando por `switch_vlan` e `.vlan='$target_vlan'`.
  ```sh
  # Antes (L2919-L2929)
  local target_vlan="$1" idx=0 v
  while true; do
  	v="$(uci -q get "network.@switch_vlan[$idx].vlan")"
  	[ -z "$v" ] && break
  	if [ "$v" = "$target_vlan" ]; then echo "@switch_vlan[$idx]"; return 0; fi
  	idx=$((idx + 1))
  done
  return 1

  # Depois
  local target_vlan="$1" sec
  sec="$(_ark_uci show network 2>/dev/null | awk -F= -v tv="$target_vlan" '
  	/=switch_vlan$/ { s=$1; sub(/^network\./,"",s); is_sv[s]=1 }
  	/\.vlan=/ { s=$1; sub(/^network\./,"",s); sub(/\.vlan$/,"",s); v=$2; gsub(/\047/,"",v); if (is_sv[s] && v==tv) { print s; exit } }
  ')"
  [ -n "$sec" ] && { printf '%s\n' "$sec"; return 0; }
  return 1
  ```
  *Impacto:* 1 único `uci` fork, imune a seções parciais sem `.vlan` e funciona também com `switch_vlan` nomeadas.

---

### `swconfig_remove_port_from_vlan()` (`root/usr/lib/ark/common.sh:L2932-L2945`) — Nota: B
- **O que faz e papel arquitetural:** Remove uma porta física (`$p` ou `${p}t`) da lista `ports` de uma VLAN `swconfig` (`$target_vlan`, default `1`) no staging UCI.
- **Contrato / forma correta de chamar:** `$1=port_num`, `$2=target_vlan` (default `1`). Exige `find_switch_vlan`. Altera `network.<sec>.ports` sem commitar. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3072`, `modules/network_ipv6_mwan.sh:L300,L303`, `modules/network.sh:L674,L848,L1763,L1790,L1819,L1856`.
- **Auditoria de engenharia:**
  - *Sufixo `u` ausente:* Em `swconfig`, portas untagged podem aparecer explicitamente como `${p}u` (geradas por `ucidef_add_switch` quando `want_untag=1`); L2939 só casa `"$p"|"$p"t`, deixando `"${p}u"` intacto!
  - *Validação / Isolamento:* Não valida se `$p` é numérico e ignora `ARK_ROOT`.
- **Confronto com upstream:** Verificado em `openwrt/openwrt` (`openwrt-24.10`, `package/base-files/files/lib/functions/uci-defaults.sh:L267-L274`): portas de switch podem portar sufixos `t` (tagged) ou `u` (untagged).
- **Sugestão (Nota B -> A):** Incluir `"${p}u"` no `case`, validar `$p` e usar `_ark_uci`.
  ```sh
  # Antes (L2938-L2941)
  case "$item" in
  	"$p"|"$p"t) continue ;;
  	*) new_ports="$new_ports $item" ;;
  esac

  # Depois
  case "$item" in
  	"$p"|"${p}t"|"${p}u") continue ;;
  	*) new_ports="$new_ports $item" ;;
  esac
  ```
  *Impacto:* Remove corretamente portas marcadas com sufixo `u` em configurações `swconfig`.

---

### `swconfig_add_port_to_vlan()` (`root/usr/lib/ark/common.sh:L2947-L2968`) — Nota: B
- **O que faz e papel arquitetural:** Adiciona a porta `$p` (se ainda ausente) à lista `ports` de uma VLAN `swconfig` (`$target_vlan`, default `1`), tentando inseri-la antes da porta CPU.
- **Contrato / forma correta de chamar:** `$1=port_num`, `$2=target_vlan` (default `1`). Exige `find_switch_vlan`. Altera `network.<sec>.ports` sem commitar. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3058`, `modules/network_ipv6_mwan.sh:L416`, `modules/network.sh:L1764,L1789,L1818,L1857`.
- **Auditoria de engenharia:**
  - **Hardcode de porta CPU `0t` (`L1-P2-307`, L2958):** Hardcoda `[ "$item" = "0t" ]` em vez de consultar `ark_board_switch_cpu_tag()` (definida logo abaixo em L3008!), ignorando switches com CPU em `6t` (MT7620/MT7621/AR8337). Embora L2965 anexe `$p` ao final (funcional no driver `swconfig`), a ordenação fica inconsistente. Além disso, L2953 não verifica `"${p}u"` (duplicaria porta já presente como `3u`). Ignora `ARK_ROOT`.
- **Confronto com upstream:** Em `openwrt/openwrt` (`uci-defaults.sh:L156-L163`), a porta CPU varia por SoC (`0t`, `6t` ou `0t 6t`).
- **Sugestão (Nota B -> A):** Usar `ark_board_switch_cpu_tag`, checar `${p}u` e usar `_ark_uci`.
  ```sh
  # Antes (L2953, L2958)
  if [ "$item" = "$p" ] || [ "$item" = "${p}t" ]; then return 0; fi
  ...
  if [ "$item" = "0t" ] && [ "$added" = 0 ]; then

  # Depois
  local cpu_tag
  cpu_tag="$(ark_board_switch_cpu_tag 2>/dev/null || echo '0t')"
  if [ "$item" = "$p" ] || [ "$item" = "${p}t" ] || [ "$item" = "${p}u" ]; then return 0; fi
  ...
  if [ "$item" = "$cpu_tag" ] && [ "$added" = 0 ]; then
  ```
  *Impacto:* Compatibilidade com switches de porta CPU `6t` e prevenção de porta duplicada com sufixo `u`.

---

### `ark_board_switch_role_ports()` (`root/usr/lib/ark/common.sh:L2971-L2987`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `/etc/board.json` para obter a string de portas do switch associadas a um papel (`wan` ou `lan`), com fallback `"5 0t"` / `"1 2 3 4 0t"`.
- **Contrato / forma correta de chamar:** `$1=role` (default `wan`). Lê `ARK_ROOT` e `/etc/board.json`. Exige `jsonfilter`. Imprime portas em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `root/etc/uci-defaults/99-ark-router-dhcp-sanitize:L253`; `common.sh:L2998,L3010`.
- **Auditoria de engenharia:**
  - **Vazamento de `/etc/board.json` do host sob `ARK_ROOT` (`L1-P2-307`, L2974):** `[ -f "$bfile" ] || bfile="/etc/board.json"` lê o `board.json` do host se o sandbox não criar um.
  - *Injeção em expressão `jsonfilter`:* L2977 interpola `$role` dentro de aspas duplas em `"@.switch.*.roles[@.role=\"$role\"].ports"` sem restringir `$role` a `[a-z0-9_-]`.
  - *Fallback específico de placa:* `5 0t` / `1 2 3 4 0t` é layout AR8216/AR8327 (só dispara se `board.json` estiver ausente).
- **Confronto com upstream:** Validado em `openwrt/openwrt` (`openwrt-24.10`, `package/base-files/files/lib/functions/uci-defaults.sh:L161-L163`): `switch.<name>.roles` contém objetos com `role` e `ports`.
- **Sugestão (Nota B -> A):** Não vazar para `/etc/board.json` quando `ARK_ROOT` está definido e validar `$role`.
  ```sh
  # Antes (L2972-L2974)
  local role="${1:-wan}"
  local bfile="${ARK_ROOT:-}/etc/board.json"
  [ -f "$bfile" ] || bfile="/etc/board.json"

  # Depois
  local role="${1:-wan}"
  case "$role" in ''|*[!a-zA-Z0-9_-]*) role="wan" ;; esac
  local bfile="${ARK_ROOT:-}/etc/board.json"
  ```
  *Impacto:* Isolamento limpo de sandbox e validação estrita de entrada.

---

### `ark_board_switch_wan_port()` (`root/usr/lib/ark/common.sh:L2989-L3006`) — Nota: A
- **O que faz e papel arquitetural:** Determina o número da porta física WAN no switch `swconfig` a partir de `/etc/board.json` (`ports[@.role="wan"].num`, fallback via `ark_board_switch_role_ports wan`, fallback final `5`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/etc/board.json`. Exige `jsonfilter`, `ark_board_switch_role_ports`. Imprime número da porta em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** 19 referências: `uci-defaults/99-ark-router-dhcp-sanitize:L254`, `common.sh:L3036,L3056`, `modules/network_ipv6_mwan.sh` (4×), `modules/network.sh` (7×), `modules/port_topology.sh` (5×).
- **Auditoria de engenharia:**
  - *Isolamento `ARK_ROOT` (`L1-P2-307`, L2991):* Mesmo vazamento `[ -f "$bfile" ] || bfile="/etc/board.json"` quando `ARK_ROOT` está definido.
  - *POSIX:* `local` e quoting limpos; pula portas tagged (`*t`) corretamente.
- **Confronto com upstream:** Schema `@.switch.*.ports[@.role="wan"].num` verificado em `openwrt/openwrt` (`openwrt-24.10`, `uci-defaults.sh:L145-L152`).
- **Sugestão (Nota A -> S):** Remover fallback para `/etc/board.json` do host quando `ARK_ROOT` estiver definido.
  ```sh
  # Antes (L2990-L2991)
  local bfile="${ARK_ROOT:-}/etc/board.json"
  [ -f "$bfile" ] || bfile="/etc/board.json"
  # Depois
  local bfile="${ARK_ROOT:-}/etc/board.json"
  ```
  *Impacto:* Testes sandbox determinísticos sem interferência do host.

---

### `ark_board_switch_cpu_tag()` (`root/usr/lib/ark/common.sh:L3008-L3016`) — Nota: A
- **O que faz e papel arquitetural:** Retorna a porta CPU tagueada do switch (ex.: `0t` ou `6t`) extraída de `ark_board_switch_role_ports wan`, com fallback `0t`.
- **Contrato / forma correta de chamar:** Sem argumentos. Exige `ark_board_switch_role_ports`. Imprime `<num>t` em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L309,L414`, `modules/network.sh:L679,L898,L902,L1642`.
- **Auditoria de engenharia:**
  - *Edge case:* Se uma placa tiver porta WAN tagueada antes da CPU em `roles[].ports`, o primeiro `*t` casaria a porta WAN em vez da porta CPU (em `uci-defaults.sh` portas com `device` identificam inequivocamente a porta CPU via `@.switch.*.ports[@.device].num`). Na prática, a maioria das placas swconfig tem WAN untagged e apenas a CPU com `t`.
- **Confronto com upstream:** `openwrt/openwrt` (`openwrt-24.10`, `uci-defaults.sh:L146-L159`): portas CPU sempre definem `"device": "eth0"` em `switch.*.ports[]`.
- **Sugestão (Nota A -> S):** Consultar primeiro `@.switch.*.ports[@.device].num` no `board.json` (adicionando `t`), mantendo o loop atual como fallback.
  ```sh
  # Antes (L3008-L3016)
  for item in $(ark_board_switch_role_ports wan); do
  	case "$item" in *t) printf '%s' "$item"; return 0 ;; esac
  done
  printf '0t'

  # Depois (preferir porta com campo .device em board.json)
  local bfile="${ARK_ROOT:-}/etc/board.json" cpu_n=""
  if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
  	cpu_n="$(jsonfilter -i "$bfile" -e '@.switch.*.ports[@.device].num' 2>/dev/null | head -n 1 || true)"
  	[ -n "$cpu_n" ] && { printf '%st' "$cpu_n"; return 0; }
  fi
  ```
  *Impacto:* Imune a placas com porta WAN tagueada.

---

### `ark_board_uses_legacy_ifname()` (`root/usr/lib/ark/common.sh:L3018-L3028`) — Nota: B
- **O que faz e papel arquitetural:** Detecta se a placa/versão OpenWrt utiliza sintaxe legada `option ifname` (OpenWrt 19.07 / `swconfig`) em vez de `option device` (OpenWrt 21.02+ / DSA).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/etc/board.json`. Exige `is_swconfig`, `jsonfilter`. Exit code `0` se legado `ifname`, `1` se moderno `device`.
- **Chamadores reais e ordem:** `modules/network.sh:L975,L1879` (ambos já guardados com `[ -z "${ARK_ROOT:-}" ]`).
- **Auditoria de engenharia:**
  - *Isolamento / SC2155 / Forks:* L3019 chama `is_swconfig` (ignora `ARK_ROOT`); L3021 vaza para `/etc/board.json` do host sob `ARK_ROOT`; L3023–L3024 têm SC2155 e invocam `jsonfilter` duas vezes sobre o mesmo arquivo.
- **Confronto com upstream:** `openwrt/openwrt` (`19.07` vs `21.02–25.12`): `board.json` migrou de `network.<iface>.ifname` para `network.<iface>.device`/`ports` na transição DSA/netifd do OpenWrt 21.02.
- **Sugestão (Nota B -> A):** Remover fallback para host `/etc/board.json` sob `ARK_ROOT`, separar `local` das atribuições e extrair ambos os campos ou checar `ARK_ROOT` antes de `is_swconfig`.
  ```sh
  # Antes (L3019-L3025)
  is_swconfig && return 0
  local bfile="${ARK_ROOT:-}/etc/board.json"
  [ -f "$bfile" ] || bfile="/etc/board.json"
  if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
  	local has_ifname="$(jsonfilter -i "$bfile" -e '@.network.wan.ifname' 2>/dev/null || true)"
  	local has_device="$(jsonfilter -i "$bfile" -e '@.network.wan.device' 2>/dev/null || true)"

  # Depois
  [ -z "${ARK_ROOT:-}" ] && is_swconfig && return 0
  local bfile="${ARK_ROOT:-}/etc/board.json" has_ifname has_device
  if [ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1; then
  	has_ifname="$(jsonfilter -i "$bfile" -e '@.network.wan.ifname' 2>/dev/null || true)"
  	has_device="$(jsonfilter -i "$bfile" -e '@.network.wan.device' 2>/dev/null || true)"
  ```
  *Impacto:* Isolamento em testes sandbox e eliminação de SC2155.

---

### `swconfig_port_num()` (`root/usr/lib/ark/common.sh:L3030-L3045`) — Nota: A
- **O que faz e papel arquitetural:** Converte nomes lógicos/físicos (`wan`, `lanN`, `portN`, `N` de `0..29`) em número de porta `swconfig`, rejeitando interfaces não-switch (`eth*`, `br-*`, `wlan*`, `pppoe-*`, `@*`).
- **Contrato / forma correta de chamar:** `$1=port_or_dev`. Exige `ark_board_switch_wan_port`. Imprime número da porta em `stdout` e retorna `0`; retorna `1` se não mapeável.
- **Chamadores reais e ordem:** 12 referências: `common.sh:L3055,L3071`, `modules/network_ipv6_mwan.sh:L297,L412`, `modules/network.sh:L31,L32,L670,L845,L880`, `modules/port_topology.sh:L372,L394,L601`.
- **Auditoria de engenharia:**
  - *POSIX / Segurança:* Pattern matching `case` limpo, sem regex vulnerável; `tr -cd '0-9'` seguro.
  - *Premissa de mapeamento:* Para `lan[0-9]`, assume mapeamento identidade (`lan1 -> 1`, `lan4 -> 4`), o que falha em placas `swconfig` onde o rótulo impresso no chassi tem ordem invertida no `board.json` (`index` vs `num`, ex.: `lan1` = porta física `4`). Aceitável como heurística com ressalva documentada.
- **Confronto com upstream:** `openwrt/openwrt` (`openwrt-24.10`, `uci-defaults.sh:L146-L151`) distingue `num` (porta do switch) e `index` (rótulo no gabinete) em `switch.*.ports[]`.
- **Sugestão (Nota A -> S):** Consultar `@.switch.*.ports[@.role="lan"]` no `board.json` mapeando `index` -> `num` quando disponível, com fallback para o `tr -cd '0-9'` atual.
  ```sh
  # Antes (L3039-L3042)
  lan[0-9]|lan[1-2][0-9]|port[0-9]|port[1-2][0-9]|[0-9]|[1-2][0-9])
  	printf '%s' "$1" | tr -cd '0-9'
  	return 0 ;;

  # Depois (se prefixo lanN, tentar lookup de index->num em board.json antes do fallback numérico)
  lan[0-9]|lan[1-2][0-9])
  	local idx="${1#lan}" bfile="${ARK_ROOT:-}/etc/board.json" mapped=""
  	[ -f "$bfile" ] && command -v jsonfilter >/dev/null 2>&1 && \
  		mapped="$(jsonfilter -i "$bfile" -e "@.switch.*.ports[@.role=\"lan\" && @.index=$idx].num" 2>/dev/null | head -n 1 || true)"
  	printf '%s' "${mapped:-$idx}"
  	return 0 ;;
  ```
  *Impacto:* Mapeamento exato mesmo em roteadores `swconfig` com portas LAN numeradas em ordem reversa.

---

### `bridge_has_port()` (`root/usr/lib/ark/common.sh:L3047-L3050`) — Nota: A
- **O que faz e papel arquitetural:** Predicado booleano que verifica se a porta `$2` pertence à lista `network.$1.ports`.
- **Contrato / forma correta de chamar:** `$1=bridge_section`, `$2=port_name`. Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `modules/network.sh:L294`, `common.sh:L3064` (`add_lan_port`).
- **Auditoria de engenharia:**
  - *Regex sem `-F` (`L1-P2-307`, L3049):* `grep -qx "$port"` interpreta pontos em nomes VLAN (`eth0.10`) como curinga regex (casaria `eth0X10`). Deve usar `grep -Fqx -- "$port"`. Ignora `ARK_ROOT`.
- **Confronto com upstream:** `uci -q get network.<br>.ports` lista portas separadas por espaço em OpenWrt `21.02–25.12`.
- **Sugestão (Nota A -> S):** Usar `grep -Fqx --` e `_ark_uci`.
  ```sh
  # Antes (L3049)
  uci -q get "network.$br.ports" 2>/dev/null | tr ' ' '\n' | grep -qx "$port"
  # Depois
  _ark_uci get "network.$br.ports" 2>/dev/null | tr ' ' '\n' | grep -Fqx -- "$port"
  ```
  *Impacto:* Comparação exata de nomes de subinterfaces VLAN com pontos.

---

### `add_lan_port()` (`root/usr/lib/ark/common.sh:L3052-L3066`) — Nota: B
- **O que faz e papel arquitetural:** Reintegra uma porta física à LAN — em VLAN 1 (`swconfig`, protegendo a porta WAN nativa salvo `$2=1`) ou em `br-lan` (`DSA`), limpando clonagem de MAC residual nessa porta.
- **Contrato / forma correta de chamar:** `$1=port`, `$2=allow_native_wan` (`0` default, `1` permite adicionar porta WAN nativa à LAN em modo AP/conversão). Exige `is_swconfig`, `swconfig_port_num`, `ark_board_switch_wan_port`, `swconfig_add_port_to_vlan`, `lan_bridge_section`, `bridge_has_port`, `ark_ensure_phys_device_mac`. Exit code `0`.
- **Chamadores reais e ordem:** 14 referências: `modules/network_ipv6_mwan.sh:L299,L302,L313,L315`, `modules/ezsetup.sh:L1715`, `modules/network.sh:L673,L689,L753,L849,L861,L870,L1800,L1829,L1873`.
- **Auditoria de engenharia:**
  - **Commit UCI prematuro (`L1-P2-307`, L3065):** Em modo DSA, `add_lan_port` adiciona a porta em staging (`uci add_list`) e imediatamente chama `ark_ensure_phys_device_mac "$port" ""`, que executa **`uci commit network`** (L2632) — commitando prematuramente mudanças incompletas do chamador no arquivo `network`!
  - *Validação / Isolamento:* Não valida `$port` e ignora `ARK_ROOT` no `uci`/`is_swconfig`.
- **Confronto com upstream:** Em OpenWrt DSA (`21.02–25.12`), portas adicionadas a `br-lan` não devem manter `macaddr` clonado da WAN antiga (correto limpar MAC), mas a transação UCI deve ser commitada atomicamente pelo chamador.
- **Sugestão (Nota B -> A):** Permitir flag opcional de no-commit em `ark_ensure_phys_device_mac` ou mover a limpeza de MAC para antes/junto do commit do chamador, e usar `_ark_uci`.
  ```sh
  # Antes (L3064-L3065)
  bridge_has_port "$br" "$port" || uci -q add_list "network.$br.ports=$port"
  ark_ensure_phys_device_mac "$port" ""

  # Depois (com parâmetro opcional no_commit=1 em ark_ensure_phys_device_mac)
  bridge_has_port "$br" "$port" || _ark_uci add_list "network.$br.ports=$port"
  ARK_UCI_NO_COMMIT=1 ark_ensure_phys_device_mac "$port" ""
  ```
  *Impacto:* Preserva atomicidade transacional de UCI `network` durante conversões WAN/LAN.

---

### `remove_lan_port()` (`root/usr/lib/ark/common.sh:L3068-L3078`) — Nota: A
- **O que faz e papel arquitetural:** Remove uma porta física da VLAN 1 (`swconfig`) ou da bridge `br-lan` (`DSA`) no staging UCI `network` (sem commitar).
- **Contrato / forma correta de chamar:** `$1=port`. Exige `is_swconfig`, `swconfig_port_num`, `swconfig_remove_port_from_vlan`, `lan_bridge_section`. Exit code `0`.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L415,L426`, `modules/speedify.sh:L448`, `modules/ezsetup.sh:L1685`, `modules/network.sh:L873,L1775,L1868`.
- **Auditoria de engenharia:**
  - *Anti-lockout:* Não impede remover a última porta LAN (responsabilidade delegada a chamadores como `speedify.sh:L446`, embora `network.sh` nem sempre cheque via `lan_bridge_port_count`). Ignora `ARK_ROOT`.
  - *POSIX:* Limpa, quoting correto, variáveis `local`.
- **Confronto com upstream:** `uci del_list network.<br>.ports=<port>` é o padrão canônico OpenWrt DSA (`21.02–25.12`).
- **Sugestão (Nota A -> S):** Usar `_ark_uci` para suportar `ARK_ROOT` e validar `$port` não vazio.
  ```sh
  # Antes (L3069)
  local port="$1" p br
  # Depois
  local port="$1" p br
  [ -n "$port" ] || return 1
  ```
  *Impacto:* Rejeição limpa de argumento vazio e compatibilidade com sandbox `ARK_ROOT`.

---

### `configure_uhttpd_listeners()` (`root/usr/lib/ark/common.sh:L3080-L3089`) — Nota: C
- **O que faz e papel arquitetural:** Reconfigura o servidor web `uhttpd` (LuCI) para escutar em todas as interfaces (`0.0.0.0:80/443`, `[::]:80/443`), desativa `rfc1918_filter` e commita `uhttpd`.
- **Contrato / forma correta de chamar:** Sem argumentos. Altera e commita `/etc/config/uhttpd` (chamador reinicia `uhttpd`). Exit code do `uci commit uhttpd`.
- **Chamadores reais e ordem:** `modules/vpn.sh:L108` (`zerotier_configure_access`), `modules/network.sh:L332` (`bind_uhttpd_to_lan_ip` — apesar do nome da função chamadora sugerir bind no IP da LAN, delega para wildcard `0.0.0.0`!).
- **Auditoria de engenharia:**
  - **SEGURANÇA P1 — Desativação de proteção anti-DNS-rebinding (`L1-P1-310`, L3087):** Define incondicionalmente `uhttpd.main.rfc1918_filter=0`, removendo a flag `-R` do `uhttpd`. Isso permite ataques de DNS rebinding a partir de páginas maliciosas na web contra o painel administrativo LuCI (acessível via IP RFC1918 da LAN).
  - **Preservação de estado (`L1-P1-310`, L3081–L3087):** Apaga e sobrescreve `listen_http`, `listen_https` e `rfc1918_filter` sem salvar em `saved_*`, destruindo portas customizadas (ex.: `8080`/`8443`) ou restrições de bind apenas ao IP LAN configuradas pelo administrador.
  - *Isolamento:* Ignora `ARK_ROOT`.
- **Confronto com upstream:** Validado em `openwrt/openwrt` (`openwrt-24.10`, `package/network/services/uhttpd/files/uhttpd.config:L18-L21` e `uhttpd.init:L172`): *"Reject requests from RFC1918 IP addresses directed to the servers public IP(s). This is a DNS rebinding countermeasure. `option rfc1918_filter 1`"* (`append_bool "$cfg" rfc1918_filter "-R" 0`). Note que o acesso via ZeroTier/WireGuard (RFC1918/CGNAT) **não exige** desligar `rfc1918_filter` quando o IP de destino também é privado (ou pode usar `rfc1918_filter=1` preservando proteção na WAN pública).
- **Sugestão (Nota C -> A):** Preservar `rfc1918_filter='1'` por padrão (ou salvar em `saved_*` caso explicitamente requerido), preservar portas customizadas já configuradas e suportar `ARK_ROOT`.
  ```sh
  # Antes (L3080-L3089)
  configure_uhttpd_listeners() {
  	uci -q delete uhttpd.main.listen_http
  	uci -q delete uhttpd.main.listen_https
  	uci -q add_list "uhttpd.main.listen_http=0.0.0.0:80"
  	uci -q add_list "uhttpd.main.listen_https=0.0.0.0:443"
  	uci -q add_list "uhttpd.main.listen_http=[::]:80" 2>/dev/null || true
  	uci -q add_list "uhttpd.main.listen_https=[::]:443" 2>/dev/null || true
  	uci -q set uhttpd.main.rfc1918_filter=0
  	uci commit uhttpd
  }

  # Depois
  configure_uhttpd_listeners() {
  	local cur_http cur_https
  	cur_http="$(_ark_uci get uhttpd.main.listen_http 2>/dev/null || true)"
  	cur_https="$(_ark_uci get uhttpd.main.listen_https 2>/dev/null || true)"
  	# Salva estado original uma única vez antes de alterar:
  	if [ -z "$(_ark_uci get equipe_dashboard.uhttpd_saved.captured 2>/dev/null || true)" ]; then
  		_ark_uci set equipe_dashboard.uhttpd_saved=state
  		_ark_uci set "equipe_dashboard.uhttpd_saved.listen_http=${cur_http:-__unset__}"
  		_ark_uci set "equipe_dashboard.uhttpd_saved.listen_https=${cur_https:-__unset__}"
  		_ark_uci set "equipe_dashboard.uhttpd_saved.rfc1918_filter=$(_ark_uci get uhttpd.main.rfc1918_filter 2>/dev/null || echo __unset__)"
  		_ark_uci set equipe_dashboard.uhttpd_saved.captured='1'
  		_ark_uci commit equipe_dashboard 2>/dev/null || true
  	fi
  	# Garante wildcard apenas se ainda não houver listener wildcard, mantendo rfc1918_filter=1:
  	printf '%s' "$cur_http" | grep -q '0\.0\.0\.0:' || _ark_uci add_list "uhttpd.main.listen_http=0.0.0.0:80"
  	printf '%s' "$cur_http" | grep -q '\[::\]:' || _ark_uci add_list "uhttpd.main.listen_http=[::]:80"
  	printf '%s' "$cur_https" | grep -q '0\.0\.0\.0:' || _ark_uci add_list "uhttpd.main.listen_https=0.0.0.0:443"
  	printf '%s' "$cur_https" | grep -q '\[::\]:' || _ark_uci add_list "uhttpd.main.listen_https=[::]:443"
  	_ark_uci commit uhttpd
  }
  ```
  *Impacto:* Mantém a defesa anti-DNS-rebinding do OpenWrt ativa e preserva portas/listeners customizados do administrador.

---

### `zerotier_ram_compress()` (`root/usr/lib/ark/common.sh:L3091-L3131`) — Nota: D
- **O que faz e papel arquitetural:** Em roteadores com `/overlay <= 16 MiB`, comprime `/usr/lib/libstdc++.so.6.*` e `/usr/bin/zerotier-one` em `/etc/ark-router/zerotier-pkg.tar.gz`, extrai em `/tmp` (RAM) e substitui os binários em flash por symlinks para `/tmp`, economizando espaço no JFFS2/UBIFS.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer root e sistema real (ignora `ARK_ROOT`). Modifica `/etc/ark-router/zerotier-pkg.tar.gz`, `/usr/lib/libstdc++.so.6*`, `/usr/bin/zerotier-one`, `/tmp/usr/*` e habilita `/etc/init.d/ark-zerotier-ram`. Exit code `0` (ou status do último comando).
- **Chamadores reais e ordem:** `modules/vpn.sh:L132,L139,L146`; `modules/system.sh:L1710` (`system_storage_purge`, chamado **mesmo sem ZeroTier instalado**!).
- **Auditoria de engenharia:**
  - **BUG P0 — Exclusão destrutiva de `libstdc++.so.6.*` e `/usr/bin/zerotier-one` sob `ENOSPC` ou sem ZeroTier instalado (`L1-P0-304`, L3116–L3126):**
    1. L3120 `tar -czf /etc/ark-router/zerotier-pkg.tar.gz "$usr_lib" /usr/bin/zerotier-one 2>/dev/null` e L3121 `tar -xzf ...` **não têm nenhuma checagem de exit code** (`&&` ausente)!
    2. L3117 verifica apenas `[ -n "$usr_lib" ] && [ ! -L "$usr_lib" ]`, **sem verificar `[ -f /usr/bin/zerotier-one ]`!** Quando o usuário aciona `system-storage-purge` (`system.sh:L1710`) em um roteador `<= 16 MiB` que possui `libstdcpp` (por exemplo por `iperf3`, `nmap` ou `transmission`) **sem** ZeroTier instalado — ou quando o `/overlay` cheio retorna `ENOSPC` durante `tar -czf` — o `tar` falha/trunca e **L3122 executa incondicionalmente `rm -f "$usr_lib" /usr/bin/zerotier-one`**, apagando permanentemente a `libstdc++.so.6.*` do sistema e substituindo-a por symlinks quebrados para `/tmp/usr/...`!
  - **Escrita não-atômica na flash:** L3120 grava diretamente em `/etc/ark-router/zerotier-pkg.tar.gz`; queda de energia durante a compactação deixa o tarball corrompido permanentemente, impedindo o boot de extrair ZeroTier e `libstdc++`.
  - *Symlink em `/tmp` e `df` wrapping:* L3093 `df -k /overlay | awk 'NR==2{print $2}'` quebra se o nome do dispositivo quebrar linha no `df` (usar `df -Pk /overlay`). L3105 extrai para `/tmp/` sem checar se `/tmp/usr` é symlink ou validar integridade do arquivo.
- **Confronto com upstream:** `openwrt/packages` (`openwrt-24.10`, `net/zerotier/Makefile:L27`): `DEPENDS:=+libpthread +libstdcpp +kmod-tun +ip +libminiupnpc +libnatpmp +libatomic` confirma a dependência de `libstdcpp`, mas `libstdcpp` é compartilhada por vários outros pacotes OpenWrt.
- **Sugestão (Nota D -> A):** Exigir `[ -f /usr/bin/zerotier-one ] && [ ! -L /usr/bin/zerotier-one ]`, gravar tarball em arquivo temporário `.tmp`, testar extração e integridade (`[ -s "/tmp/usr/lib/$lib_base" ] && [ -x /tmp/usr/bin/zerotier-one ]`), fazer `mv -f` atômico e **somente então** remover os arquivos originais e criar symlinks.
  ```sh
  # Antes (L3116-L3127)
  usr_lib="$(find /usr/lib -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
  if [ -n "$usr_lib" ] && [ ! -L "$usr_lib" ]; then
  	lib_base="$(basename "$usr_lib")"
  	mkdir -p /etc/ark-router /tmp
  	tar -czf /etc/ark-router/zerotier-pkg.tar.gz "$usr_lib" /usr/bin/zerotier-one 2>/dev/null
  	tar -xzf /etc/ark-router/zerotier-pkg.tar.gz -C /tmp/ 2>/dev/null
  	rm -f "$usr_lib" /usr/bin/zerotier-one /etc/ark-router/zerotier-libs.tar.gz 2>/dev/null || true
  	ln -sf "/tmp/usr/lib/$lib_base" "/usr/lib/$lib_base"

  # Depois
  usr_lib="$(find /usr/lib -maxdepth 1 -type f -name 'libstdc++.so.6.*' 2>/dev/null | head -n 1)"
  if [ -n "$usr_lib" ] && [ ! -L "$usr_lib" ] && [ -f /usr/bin/zerotier-one ] && [ ! -L /usr/bin/zerotier-one ]; then
  	local pkg_tmp="/etc/ark-router/zerotier-pkg.tar.gz.tmp.$$"
  	lib_base="$(basename "$usr_lib")"
  	mkdir -p /etc/ark-router /tmp || return 1
  	if tar -czf "$pkg_tmp" "$usr_lib" /usr/bin/zerotier-one 2>/dev/null \
  		&& tar -xzf "$pkg_tmp" -C /tmp/ 2>/dev/null \
  		&& [ -s "/tmp/usr/lib/$lib_base" ] && [ -s /tmp/usr/bin/zerotier-one ] \
  		&& mv -f "$pkg_tmp" /etc/ark-router/zerotier-pkg.tar.gz; then
  		chmod +x /tmp/usr/bin/zerotier-one 2>/dev/null || true
  		ln -sf "/tmp/usr/lib/$lib_base" "/usr/lib/$lib_base"
  		ln -sf "$lib_base" /usr/lib/libstdc++.so.6
  		ln -sf /tmp/usr/bin/zerotier-one /usr/bin/zerotier-one
  		rm -f /etc/ark-router/zerotier-libs.tar.gz 2>/dev/null || true
  		[ -x /etc/init.d/ark-zerotier-ram ] && /etc/init.d/ark-zerotier-ram enable >/dev/null 2>&1 || true
  	else
  		rm -f "$pkg_tmp" 2>/dev/null || true
  		return 1
  	fi
  fi
  ```
  *(Nota: `ln -sf` sobre o caminho original substitui o arquivo atomicamente no diretório `/usr/lib` e `/usr/bin` sem janela em que `libstdc++.so.6.*` deixe de existir!)*
  *Impacto:* Elimina risco de perda permanente de `libstdc++` e ZeroTier em flash 16 MiB cheia ou sem ZeroTier.

---

### `get_primary_wan_dev()` (`root/usr/lib/ark/common.sh:L3133-L3159`) — Nota: B
- **O que faz e papel arquitetural:** Determina o dispositivo WAN primário consultando em cascata UCI `network.wan`/`wan1`, `ubus` (`l3_device`/`device`), `wan2` e existência em `/sys/class/net/{wan,eth1,eth0.2}`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI `network`, `ubus` e `/sys/class/net`. Imprime nome do dispositivo em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3200` (`get_active_online_wan_dev`), `modules/netwatch.sh:L352`.
- **Auditoria de engenharia:**
  - *Parse frágil e forks:* L3139 e L3142 invocam `ubus call network.interface.wan status` **duas vezes** e extraem campos JSON com `grep -o '"l3_device": "[^"]*"' | cut -d'"' -f4` em vez de `jsonfilter` (quebra se o espaçamento do JSON variar). SC2155 em L3134.
  - *Fallback cego:* L3155 retorna `"eth0.2"` mesmo se não existir em `/sys/class/net`. Ignora `ARK_ROOT`.
- **Confronto com upstream:** `jsonfilter` é pacote obrigatório do `base-files` em todo OpenWrt (`19.07–25.12`) e é a forma canônica de parsear `ubus call network.interface.* status`.
- **Sugestão (Nota B -> A):** Cachear saída do `ubus` e usar `jsonfilter`.
  ```sh
  # Antes (L3138-L3143)
  if [ -z "$dev" ]; then
  	dev="$(ubus call network.interface.wan status 2>/dev/null | grep -o '"l3_device": "[^"]*"' | cut -d'"' -f4 || true)"
  fi
  if [ -z "$dev" ]; then
  	dev="$(ubus call network.interface.wan status 2>/dev/null | grep -o '"device": "[^"]*"' | cut -d'"' -f4 || true)"
  fi

  # Depois
  if [ -z "$dev" ] && command -v jsonfilter >/dev/null 2>&1; then
  	local st
  	st="$(ubus call network.interface.wan status 2>/dev/null || true)"
  	dev="$(printf '%s' "$st" | jsonfilter -e '@.l3_device' -e '@.device' 2>/dev/null | head -n 1 || true)"
  fi
  ```
  *Impacto:* Menos IPC `ubus` e parse JSON estruturado imune a formatação.

---

### `get_active_online_wan_dev()` (`root/usr/lib/ark/common.sh:L3161-L3201`) — Nota: B
- **O que faz e papel arquitetural:** Identifica o dispositivo WAN atualmente online (ou `br-lan` em modo AP), verificando rota default IPv4, status `ubus` das interfaces `wan*`, `carrier=1` em sysfs e fallback para `get_primary_wan_dev`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê UCI, `ip route`, `ubus`, `/sys/class/net/*/carrier`. Exige `get_primary_wan_dev`. Imprime nome do netdev (ou vazio se `wan1_disabled=1` e todas offline). Exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/led.sh:L640`; `modules/system_hardware_leds.sh:L53,L189,L562,L710`; `modules/netwatch.sh:L351`.
- **Auditoria de engenharia:**
  - **Bug no parse de `ip route show default` para PPPoE / ponto-a-ponto (`L1-P1-311`, L3166):** `ip route show default | awk '/default/{print $5; exit}'` pressupõe formato `default via <gw> dev <IFACE>` (5º campo). Em conexões **PPPoE** ou **WireGuard/tun** sem `via`, o kernel imprime `default dev pppoe-wan proto static metric 10` — o 5º campo (`$5`) é `"static"`! `[ -e "/sys/class/net/static" ]` falha, desperdiçando o fast-path e disparando o loop pesado de até 5 chamadas `ubus` (L3172–L3185)!
  - **Cegueira para WAN IPv6-only (`L1-P1-311`):** Não consulta `ip -6 route show default` caso não haja rota default IPv4.
  - *Parse frágil e duplicação:* L3176–L3178 usa `echo "$status" | grep -o '"l3_device": "[^"]*"'` em vez de `jsonfilter`. L3162 reimplementa detecção de modo AP de forma diferente de `ark_is_satellite_or_ap()`. SC2155 em L3166. Ignora `ARK_ROOT`.
- **Confronto com upstream:** `iproute2` / BusyBox `ip route show` imprime `dev <ifname>` na posição 3 em rotas ponto-a-ponto sem gateway `via` e na posição 5 em rotas com `via <gw>`; o parser deve procurar o token `"dev"` e retornar `$(i+1)`.
- **Sugestão (Nota B -> A):** Extrair o campo após `"dev"` em `ip route` (com fallback `ip -6 route`) e trocar `grep -o` por `jsonfilter`.
  ```sh
  # Antes (L3166)
  local def_dev="$(ip route show default 2>/dev/null | awk '/default/{print $5; exit}')"

  # Depois
  local def_dev
  def_dev="$(ip route show default 2>/dev/null | awk '/^default /{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
  [ -n "$def_dev" ] || def_dev="$(ip -6 route show default 2>/dev/null | awk '/^default /{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
  ```
  *Impacto:* Fast-path funcional em PPPoE e IPv6-only, reduzindo forks em hotplugs de LED (`update-wan-led`) e `netwatch`.

---

### `get_internet_led_sysfs()` (`root/usr/lib/ark/common.sh:L3203-L3234`) — Nota: A
- **O que faz e papel arquitetural:** Descobre o nó sysfs do LED indicador principal de Internet/WAN (priorizando nomes canônicos, depois glob em `/sys/class/leds` excluindo cores de alerta, depois LEDs multicolor com `multi_intensity` e `rgb:status`).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `/sys/class/leds/*`. Imprime nome do LED em `stdout` e retorna `0`; retorna `1` se nenhum LED encontrado.
- **Chamadores reais e ordem:** `root/usr/lib/ark/led.sh:L689`; `modules/system_hardware_leds.sh:L54,L711`.
- **Auditoria de engenharia:**
  - *Isolamento `ARK_ROOT` (`L1-P2-310`, L3210–L3232):* Lê `/sys/class/leds` fixo ignorando `ARK_ROOT`, enquanto `led.sh` usa `_get_led_sys` que respeita `ARK_ROOT`! Isso faz testes sandbox de `led.sh` falharem ao delegar para `get_internet_led_sysfs`.
  - *POSIX / Segurança:* Quoting correto, sem bashisms, zero riscos de injeção.
- **Confronto com upstream:** Validado em Linux `v6.12` (`Documentation/leds/leds-class-multicolor.rst:L28-L38`): LEDs multicolor expõem `/sys/class/leds/<led>/multi_intensity` e `multi_index`. Convenção OpenWrt de nomes de LEDs: `<board>:<color>:<function>` (ex.: `d-link:green:planet`, `green:internet`, `rgb:status`).
- **Sugestão (Nota A -> S):** Respeitar `ARK_ROOT` via `local led_base="${ARK_ROOT:-}/sys/class/leds"`.
  ```sh
  # Antes (L3210)
  if [ -e "/sys/class/leds/$cand" ]; then
  # Depois
  local led_base="${ARK_ROOT:-}/sys/class/leds"
  if [ -e "$led_base/$cand" ]; then
  ```
  *Impacto:* Alinha o isolamento de sandbox com `led.sh`.

---

### `get_internet_alert_led_sysfs()` (`root/usr/lib/ark/common.sh:L3236-L3248`) — Nota: A
- **O que faz e papel arquitetural:** Descobre o nó sysfs do LED secundário de alerta de desconexão WAN (laranja/vermelho/âmbar) a partir de lista priorizada.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `/sys/class/leds/*`. Imprime nome do LED e retorna `0`; retorna `1` se ausente.
- **Chamadores reais e ordem:** `root/usr/lib/ark/led.sh:L698`; `modules/system_hardware_leds.sh:L55,L712`.
- **Auditoria de engenharia:**
  - *Isolamento e cobertura (`L1-P2-310`, L3238–L3246):* Ignora `ARK_ROOT`. Além disso, ao contrário de `get_internet_led_sysfs`, não possui fallback por glob (`*orange*wan*`, `*red*internet*`, `<vendor>:amber:wan`), falhando em placas com prefixo de fabricante no sysfs além de `d-link:orange:planet`.
- **Confronto com upstream:** Nomenclatura de LEDs OpenWrt DTS (`<vendor>:<color>:<function>`, ex.: `tplink:amber:wan`, `netgear:amber:internet`).
- **Sugestão (Nota A -> S):** Respeitar `ARK_ROOT` e adicionar fallback por glob restrito a `orange|red|amber` + `planet|internet|wan`.
  ```sh
  # Antes (L3242)
  if [ -e "/sys/class/leds/$cand" ]; then
  # Depois
  local led_base="${ARK_ROOT:-}/sys/class/leds" p b
  # ... checar "$led_base/$cand", depois glob:
  for p in "$led_base"/*planet* "$led_base"/*internet* "$led_base"/*wan*; do
  	[ -e "$p" ] || continue
  	b="$(basename "$p")"
  	case "$b" in *orange*|*red*|*amber*) printf '%s' "$b"; return 0 ;; esac
  done
  ```
  *Impacto:* Suporte automático a LEDs de alerta com prefixo de fabricante e isolamento `ARK_ROOT`.

---

### `ark_has_qsdk_ecm()` (`root/usr/lib/ark/common.sh:L3253-L3263`) — Nota: B
- **O que faz e papel arquitetural:** Detecta se o roteador executa sob kernel Qualcomm QSDK com `qca-nss-ecm` (isolando workarounds como `no-split-gso` no CAKE e coordenação `front_end_ipv4_stop` sem afetar MediaTek Filogic).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `/sys/kernel/debug/ecm`, `/sys/module/qca_nss_ecm` e delega fallback para `ark_has_qca_wifi`. Exit code `0` se QSDK ECM detectado, `1` caso contrário.
- **Chamadores reais e ordem:** 16 referências: `hotplug.d/net/90-ark-rps-tune:L17`, `init.d/ark-hardware-tune:L265,L377`, `uci-defaults/99-ark-router-dhcp-sanitize:L243,L439`, `hw-tune.sh:L701,L868`, `common.sh:L3268`, `modules/doctor.sh:L297`, `modules/ezsetup.sh:L1714`, `modules/sqm.sh:L222,L1087,L2203,L2419`.
- **Auditoria de engenharia:**
  - **Heurística de fallback ampla (`L1-P2-308`, L3262):** Termina com `ark_has_qca_wifi`, que retorna `0` sempre que existir `cfg80211tool` ou `qcawificfg80211` em `wireless`. Em um sistema QSDK onde `qca-nss-ecm` tenha sido descarregado/desativado pelo usuário (ou sem módulo ECM compilado), `ark_has_qsdk_ecm()` ainda retorna `0`, desativando `flow_offloading` padrão do firewall (`ark_qsdk_ecm_owns_offload`) e aplicando `no-split-gso` no CAKE.
  - *POSIX / Isolamento:* Respeita `ARK_ROOT` corretamente nas checagens sysfs/debugfs (L3255–L3261).
- **Confronto com upstream:** Em kernels Qualcomm QSDK (SPF-11/12, Kernel 5.4), o módulo `qca-nss-ecm` expõe `/sys/module/qca_nss_ecm` e `/sys/kernel/debug/ecm` (e `/proc/sys/net/bridge/bridge-nf-call-iptables` + `ecm` em `/proc/modules` ou `/sys/kernel/debug/qca-nss-dp`).
- **Sugestão (Nota B -> A):** Checar `/sys/kernel/debug/qca-nss*` e `/proc/modules` antes de recorrer à heurística `ark_has_qca_wifi`, ou distinguir detecção de kernel QSDK (para `no-split-gso`) de ECM efetivamente carregado (para `front_end_ipv4_stop` / `owns_offload`).
  ```sh
  # Antes (L3262)
  ark_has_qca_wifi
  # Depois (verificar também /sys/kernel/debug/qca-nss* e /proc/modules antes do fallback)
  [ -e "${root_prefix}/sys/kernel/debug/qca-nss-dp" ] && return 0
  grep -q '^qca_nss_ecm ' "${root_prefix}/proc/modules" 2>/dev/null && return 0
  ark_has_qca_wifi
  ```
  *Impacto:* Detecção mais precisa quando `debugfs` não está montado, mantendo compatibilidade com Acer Predator T7.

---

### `ark_qsdk_ecm_owns_offload()` (`root/usr/lib/ark/common.sh:L3267-L3269`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper semântico indicando que o motor proprietário Qualcomm QSDK ECM/PPE detém o offload de fluxo em silício, proibindo ativação paralela de `flow_offloading`/`xt_FLOWOFFLOAD`.
- **Contrato / forma correta de chamar:** Sem argumentos. Delega para `ark_has_qsdk_ecm`. Exit code `0` se ECM controla offload, `1` caso contrário.
- **Chamadores reais e ordem:** `modules/system_hardware_leds.sh:L1276`, `modules/network.sh:L2236`, `modules/doctor.sh:L602,L613,L635`.
- **Auditoria de engenharia:**
  - Clean, expressivo e sem efeitos colaterais; herda a ressalva de fallback de `ark_has_qsdk_ecm()` (se `qca_nss_ecm` não estiver carregado mas `cfg80211tool` existir, bloqueia `flow_offloading` desnecessariamente).
- **Confronto com upstream:** Em Qualcomm QSDK (Kernel 5.4 / `fw3`), `qca-nss-ecm` intercepta conntrack/netfilter em paralelo e conflita com `xt_FLOWOFFLOAD`, causando kernel oops/instabilidade — o guardrail faz pleno sentido técnico.
- **Sugestão (Nota A -> S):** Verificar efetivamente presença de ECM ativo (`debug/ecm` ou `module/qca_nss_ecm` ou `ecm` em `/proc/modules`), sem cair em `ark_has_qca_wifi` caso o módulo ECM tenha sido explicitamente descarregado.
  ```sh
  # Antes (L3267-L3269)
  ark_qsdk_ecm_owns_offload() {
  	ark_has_qsdk_ecm
  }
  # Depois
  ark_qsdk_ecm_owns_offload() {
  	local root_prefix="${ARK_ROOT:-}"
  	[ -d "${root_prefix}/sys/kernel/debug/ecm" ] || [ -d "${root_prefix}/sys/module/qca_nss_ecm" ] || grep -q '^qca_nss_ecm ' "${root_prefix}/proc/modules" 2>/dev/null
  }
  ```
  *Impacto:* Evita bloquear `flow_offloading` se ECM não estiver realmente carregado no kernel.

---

### `ark_has_doh_proxy()` (`root/usr/lib/ark/common.sh:L3272-L3279`) — Nota: S
- **O que faz e papel arquitetural:** Detecta de forma determinística se o daemon `https-dns-proxy` está instalado e executável (respeitando `ARK_ROOT` sem vazar para o `PATH` do host).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Exit code `0` se presente, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L3291`, `modules/doctor.sh:L2640`, `modules/adblock.sh:L210`, `modules/system.sh:L1063,L1223`.
- **Auditoria de engenharia:**
  - *POSIX / Isolamento / Segurança:* Exemplar: usa `local root_prefix`, isola totalmente quando `ARK_ROOT` está definido (`[ -x "$root_prefix/usr/sbin/https-dns-proxy" ]`), e no runtime real faz fallback `[ -x /usr/sbin/https-dns-proxy ] || command -v https-dns-proxy`. Zero forks desnecessários, zero riscos.
- **Confronto com upstream:** Validado em `openwrt/packages` (`openwrt-24.10` e `openwrt-25.12`, `net/https-dns-proxy/files/etc/init.d/https-dns-proxy`): o binário é instalado em `/usr/sbin/https-dns-proxy`.
- **Sugestão:** Nenhuma (Nota S).

---

### `ark_sync_doh_proxy()` (`root/usr/lib/ark/common.sh:L3285-L3436`) — Nota: C
- **O que faz e papel arquitetural:** Provisiona, atualiza ou desativa duas instâncias locais de `https-dns-proxy` (RFC 8484 DoH em `127.0.0.1:5053` e `:5054`) nos modos `disable`, `turbo` e `cloud`, blindando `https-dns-proxy.config` contra sobrescrita de `dnsmasq` e colisão de interceptação DNS, e vinculando `dhcp.@dnsmasq[0]` às portas locais.
- **Contrato / forma correta de chamar:** `$1=mode` (`disable`|`turbo`|`cloud`), `$2=arg1` (servidores em `turbo` ou nome do provedor em `cloud`), `$3=arg2` (parental bool para `adguard_dns`), `$4=arg3` (`nextdns` profile ID). Lê `ARK_ROOT`. Exige `ark_has_doh_proxy`. Altera e commita `https-dns-proxy` e `dhcp`; controla `/etc/init.d/https-dns-proxy` (não reinicia `dnsmasq` — responsabilidade do chamador). Retorna `0` se DoH ativo, `1` se desativado/indisponível.
- **Chamadores reais e ordem:** 13 referências: `modules/adblock.sh:L928,L952,L1331,L1334`, `modules/system.sh:L1143,L1156,L1159`, `modules/sqm.sh:L92`, `modules/doctor.sh:L2676,L2713,L2715`. Todos passam argumentos na ordem correta.
- **Auditoria de engenharia:**
  - **Preservação de estado e quebra potencial de DNS no modo `disable` (`L1-P1-312`, L3291–L3316, L3433):**
    1. Ao habilitar (L3433), define `dhcp.@dnsmasq[0].noresolv='1'` sem salvar o valor anterior em `saved_*`, e apaga todas as seções `https-dns-proxy` existentes (L3321–L3324) sem backup.
    2. Ao desabilitar (L3304–L3309), remove `127.0.0.1#5053` e `127.0.0.1#5054` de `dhcp.@dnsmasq[0].server`, **mas deixa `noresolv='1'` intacto**! Se qualquer chamador invocar `ark_sync_doh_proxy disable` sem repor `server` nem zerar `noresolv`, o `dnsmasq` fica sem nenhum upstream DNS!
  - **Bootstrap apenas IPv4 quebra WANs IPv6-only (`L1-P1-312`, L3336–L3400):** Todos os perfis definem `bootstrap_dns` exclusivamente com IPs IPv4 (`1.1.1.1,1.0.0.1`, `8.8.8.8,8.8.4.4`, `9.9.9.9,149.112.112.112`, `94.140.14.14,94.140.15.15`, `45.90.28.0,45.90.30.0`), diferentemente do default upstream OpenWrt que inclui IPv4 + IPv6 (`2606:4700:4700::1111,2606:4700:4700::1001`). Em WAN IPv6-only, `https-dns-proxy` falha ao resolver o hostname do endpoint DoH no arranque.
  - *Override silencioso em `turbo` (L3341–L3352):* Mapeia apenas Quad9, AdGuard e Google; se o usuário escolheu OpenDNS (`208.67.*`) ou servidor customizado no DNS Turbo, a função substitui silenciosamente por Cloudflare + Google.
  - *POSIX / Limpeza:* `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` (`L1-P1-301`); L3313 `killall -9 https-dns-proxy` é abrupto após `/etc/init.d/https-dns-proxy stop`; os loops `for s in ...` (L3294–L3296, L3322–L3324) são redundantes após `while delete @https-dns-proxy[0]`; sanitização de `clean_nd_id` (L3386 `tr -cd 'a-zA-Z0-9_-'`) é bem feita contra injeção de URL/UCI!
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10` e `openwrt-25.12`, `net/https-dns-proxy/files/etc/init.d/https-dns-proxy:L260-L325` e `files/etc/config/https-dns-proxy`): confirma todas as opções usadas (`dnsmasq_config_update='-'` bloqueia alteração do `dnsmasq` pois falha `= '*'` e `is_alnum`; `force_dns='0'`, `notrack_dns='0'`, `bootstrap_dns`, `resolver_url`, `listen_addr`, `listen_port`, `user`, `group`). `update_dnsmasq_config='-'` mantém compatibilidade com versões pré-23.05. O config upstream inclui IPs IPv4 e IPv6 em `bootstrap_dns` (ex.: `1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001`).
  - RFC 8484 (DNS Queries over HTTPS): URLs configuradas correspondem aos endpoints RFC 8484 oficiais.
- **Sugestão (Nota C -> A):** Incluir IPs IPv6 nos `bootstrap_dns`, capturar/restaurar `saved_noresolv` quando nenhum `server` restar em `disable`, usar `_ark_uci` e remover `killall -9` (ou só usá-lo se `pgrep` ainda encontrar processo após `stop`).
  ```sh
  # Antes (L3307-L3309, L3336-L3339, L3433)
  $uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5053' 2>/dev/null || true
  $uci_cmd del_list dhcp.@dnsmasq[0].server='127.0.0.1#5054' 2>/dev/null || true
  uci ${root_prefix:+-c "$root_prefix/etc/config"} commit dhcp 2>/dev/null || true
  ...
  b1="1.1.1.1,1.0.0.1"
  ...
  $uci_cmd set dhcp.@dnsmasq[0].noresolv='1'

  # Depois
  # Em enable: salvar noresolv original se ainda não salvo:
  if [ -z "$(_ark_uci get equipe_perf.settings.saved_doh_noresolv 2>/dev/null || true)" ]; then
  	_ark_uci set "equipe_perf.settings.saved_doh_noresolv=$(_ark_uci get dhcp.@dnsmasq[0].noresolv 2>/dev/null || echo __unset__)"
  	_ark_uci commit equipe_perf 2>/dev/null || true
  fi
  # Incluir IPv6 no bootstrap_dns (quando ipv6 != ipv4_only):
  b1="1.1.1.1,1.0.0.1,2606:4700:4700::1111,2606:4700:4700::1001"
  b2="8.8.8.8,8.8.4.4,2001:4860:4860::8888,2001:4860:4860::8844"
  # Em disable: se dhcp.@dnsmasq[0].server ficar vazio, restaurar saved_doh_noresolv (ou remover noresolv)
  if [ -z "$(_ark_uci get dhcp.@dnsmasq[0].server 2>/dev/null || true)" ]; then
  	local _sv_nr
  	_sv_nr="$(_ark_uci get equipe_perf.settings.saved_doh_noresolv 2>/dev/null || echo '')"
  	if [ "$_sv_nr" = "__unset__" ] || [ -z "$_sv_nr" ]; then
  		_ark_uci delete dhcp.@dnsmasq[0].noresolv 2>/dev/null || true
  	else
  		_ark_uci set "dhcp.@dnsmasq[0].noresolv=$_sv_nr"
  	fi
  fi
  ```
  *Impacto:* Evita blackout DNS ao desabilitar DoH, habilita DoH em WANs IPv6-only e cumpre preservação de estado `saved_*`.

---

### `ark_is_readonly_action()` (`root/usr/lib/ark/common.sh:L3442-L3477`) — Nota: C
- **O que faz e papel arquitetural:** Classificador central do guarda transacional (`equipe-dashboard-control:L271`) que decide quais comandos RPC/CLI podem executar sem adquirir `/tmp/ark_mutation.lock`.
- **Contrato / forma correta de chamar:** `"$@"` (todos os argumentos recebidos por `equipe-dashboard-control`, sendo `$1=action` e `$2=subcommand`). Sem globais, sem forks externos (POSIX `case` puro). Exit code `0` = somente leitura (pula lock), `1` = mutação (exige `ark_acquire_mutation_lock`).
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L271` (`if ! ark_mutation_lock_is_held && ! ark_is_readonly_action "$@"; then`).
- **Auditoria de engenharia:**
  - **Ações MUTANTES classificadas erroneamente como read-only (`L1-P1-313`, L3462):**
    1. `led-calibrate-curves`: invoca `ark_led_calibrate_curves()` (`root/usr/lib/ark/led.sh:L145-L180`), que executa `/etc/init.d/ledd stop && disable`, grava sysfs (`trigger`, `breath_time`, `blink_time`) e executa `/etc/init.d/ark-port-ledd enable && start`!
    2. `update-wan-led` e `update-led-alert`: invocam `update_wan_led()` (`modules/system_hardware_leds.sh:L60-L66,L96-L97`), que cria `/etc/hotplug.d/iface/99-ark-led-wan` e `/etc/hotplug.d/net/99-ark-led-wan`, ativa/inicia `/etc/init.d/ark-rainbowd` e escreve nos nós sysfs de LED concorrentemente com `set-led-*`!
  - **Falsos mutantes e entrada fantasma (`L1-P2-309`, L3468–L3474):**
    1. `profile`, `feature-dev-mode`, `feature-menu-policy` (`modules/ezsetup.sh:L2353,L2406,L2421`) e `ksmbd-control` (`modules/storage_wol.sh:L445`) tratam `$sub=""` (sem 2º argumento) como `status` (leitura), mas L3469 só casa `status|get|...` não-vazio, adquirindo o lock de mutação em consultas sem 2º argumento.
    2. `adblock-blacklist` e `adblock-whitelist` sem `$2` são leitura pura (`modules/adblock.sh:L1597,L1611`), mas caem em mutação.
    3. `nlbwmon-action` (L3468) **não é** uma ação do `equipe-dashboard-control` (é o binário separado `/usr/libexec/nlbwmon-action` invocado diretamente pelo LuCI ACL).
  - *Acertos verificados contra todos os 271 ramos dos módulos (`python3` cross-check):* `audit-system`/`ark-doctor` com `--auto` tem precedência sobre `--fix` (espelhando `doctor.sh:L3095`, alinhado com AL-ARK-021); `doctor-run` retorna `0` (alinhado com `doctor.sh:L3102`); todos os demais 74 ramos `*-status`/`*-get`/`*-list`/`*-check`/`*-audit`/`*-info`/`*-discover`/`*-log` verificados não realizam mutações UCI destrutivas (nota: `self-update-check` grava apenas seu cache próprio atomicamente em `/tmp/ark-router-update-check.json.$$.tmp`).
  - *Performance:* Zero forks (builtins `case`/`for` puros) — exemplar no fast-path.
- **Confronto com upstream:** Modelo de classificação explícita de ações read-only compatível com serialização de comandos UCI/procd.
- **Sugestão (Nota C -> A):** Remover `led-calibrate-curves`, `update-wan-led` e `update-led-alert` da lista read-only (ou isolar escrita de LED em lock próprio), aceitar `""` em `profile|feature-dev-mode|feature-menu-policy|ksmbd-control` e `adblock-blacklist|adblock-whitelist`, e remover a entrada morta `nlbwmon-action`.
  ```sh
  # Antes (L3462, L3468-L3474)
  doctor-run|doctor-status|doctor-log|update-wan-led|update-led-alert|led-detect-topology|led-calibrate-curves)
  	return 0 ;;
  ...
  profile|feature-dev-mode|feature-menu-policy|ksmbd-control|nlbwmon-action)
  	case "$sub" in
  		status|get|list|check|scan|discover|audit|info) return 0 ;;
  	esac ;;

  # Depois
  doctor-run|doctor-status|doctor-log|led-detect-topology)
  	return 0 ;;
  profile|feature-dev-mode|feature-menu-policy|ksmbd-control)
  	case "$sub" in
  		''|status|get|list|check|scan|discover|audit|info) return 0 ;;
  	esac ;;
  adblock-blacklist|adblock-whitelist)
  	[ -z "$sub" ] && return 0 ;;
  ```
  *Impacto:* Fecha corrida entre `led-calibrate-curves`/`update-wan-led` e mutações `set-led-*`/serviços, e evita travas desnecessárias em leituras sem subcomando.

---

### `ark_try_lock_dir()` (`root/usr/lib/ark/common.sh:L3480-L3503`) — Nota: D
- **O que faz e papel arquitetural:** Primitiva não-bloqueante de exclusão mútua baseada em `mkdir "$lock_path"` + arquivo `$lock_path/pid`, com tentativa de recuperação ("reap") de lock órfão via subdiretório `$lock_path/reap` quando `kill -0 "$owner_pid"` falha.
- **Contrato / forma correta de chamar:** `$1=lock_path`. Escreve `$$` em `$lock_path/pid`. Exit code `0` = lock adquirido, `1` = ocupado ou falha.
- **Chamadores reais e ordem:** `common.sh:L3521` (`ark_acquire_mutation_lock`), `modules/doctor.sh:L3109` (`ark-doctor.lockdir`), `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L262` (`_ark_pppoe_probe_worker` rodando em subshell `&`!).
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - **BUG P0 #1 — Deadlock permanente sem TTL (`L1-P0-305`, L3482–L3485 vs comentário L3440):** Apesar do cabeçalho em L3440 afirmar *"guaranteeing zero ghost locks via kill -0 PID check + 25s stale TTL"*, **NÃO existe nenhum TTL** no código! Se um processo sofrer `SIGKILL` / OOM-kill / falha entre `mkdir "$lock_path"` (L3482) e `printf '%s\n' "$$" > "$lock_path/pid"` (L3498) — ou se um reaper apagar `$lock_path/pid` em L3493 e falhar em L3495 `rmdir "$lock_path"` — o diretório fica sem `pid` válido e L3484 (`case "$owner_pid" in ''|0|*[!0-9]*) return 1 ;; esac`) **recusa a recuperação para sempre até o próximo reboot**, bloqueando 100% das mutações do painel!
  - **BUG P0 #2 — Violação POSIX de `$$` em subshell comprovada em produção (`L1-P0-305`, L3498 + `05-ark-pppoe-babyjumbo:L262,L293-L295`):** Pela especificação POSIX.1-2017 (`Special Parameters`), `$$` **sempre** expande para o PID do shell principal, **nunca** para o PID de um subshell! Em `05-ark-pppoe-babyjumbo:L293`, `_ark_pppoe_probe_worker >/dev/null 2>&1 &` roda em subshell em background enquanto o processo pai encerra imediatamente com `exit 0` (L295). Quando o worker chama `ark_try_lock_dir` (L262), grava em `ark_mutation.lock/pid` o **PID já morto do pai**! Qualquer RPC concorrente vê `kill -0 "$owner_pid"` falhar, **rouba o lock ativo** e executa `uci commit network` em paralelo ao worker!
  - **BUG P0 #3 — Reutilização de PID (`L1-P0-305`, L3485):** No Linux embarcado (`kernel.pid_max = 32768`), após crash de um detentor, o PID é rapidamente reciclado por outro processo (ex.: `dnsmasq`, `uhttpd`, `odhcpd`). `kill -0 "$owner_pid"` apenas testa se *qualquer* processo existe com aquele PID, mantendo o lock travado indefinidamente (não verifica `/proc/$owner_pid/stat` start-time nem `cmdline`).
  - **Por que `mkdir` em vez de `flock`?** O mecanismo `mkdir` tem todas as fragilidades acima (janela entre `mkdir` e `pid`, PID reuse, `$$` em subshell, órfãos), enquanto `flock(2)` é gerenciado pelo kernel Linux (liberado atomicamente no `close()`/`SIGKILL`/saída do processo ou subshell!).
- **Confronto com upstream:**
  - `openwrt/openwrt`: `CONFIG_BUSYBOX_DEFAULT_FLOCK` é **`default y`** em TODAS as gerações suportadas — verificado em `openwrt-19.07` (`package/utils/busybox/Config-defaults.in:L1538`), `openwrt-24.10` (`:L1592`) e `openwrt-25.12` (`:L1598`)!
  - POSIX.1-2017 (`V3_chap02.html#tag_18_05_02` — Special Parameters): *"$$ — Expands to the decimal process ID of the invoked shell. In a subshell, '$$' shall expand to the same value as that of the current shell."*
  - Linux `man2/flock.2`: locks `flock(2)` estão associados à descrição de arquivo aberto no kernel e são liberados automaticamente ao término (inclusive `SIGKILL`) de todos os processos que mantêm o descritor aberto.
- **Sugestão (Nota D -> A):** (1) Usar `flock` em FD dedicado (`exec 9>"$lock_file" && flock -n 9`) como backend primário quando `command -v flock` existir (100% dos roteadores OpenWrt 19.07–25.12); (2) no fallback `mkdir` (para testes macOS sem `flock`), obter o PID real do subshell via `/proc/self` (`readlink /proc/self` ou `sh -c 'echo $PPID'`), gravar `pid` + `starttime` (`/proc/<pid>/stat` campo 22) atomicamente via arquivo temporário + `mv`, e aplicar TTL de 30 s quando `pid` estiver ausente/vazio!
  ```sh
  # Antes (L3480-L3503)
  ark_try_lock_dir() {
  	local lock_path="$1" owner_pid current_pid
  	if ! mkdir "$lock_path" 2>/dev/null; then
  		owner_pid="$(cat "$lock_path/pid" 2>/dev/null)"
  		case "$owner_pid" in ''|0|*[!0-9]*) return 1 ;; esac
  		kill -0 "$owner_pid" 2>/dev/null && return 1
  		...
  	fi
  	if ! printf '%s\n' "$$" > "$lock_path/pid"; then ...

  # Depois (melhoria do fallback mkdir com PID real de subshell + TTL para pid ausente + starttime anti-PID-reuse)
  _ark_self_pid() {
  	if [ -L /proc/self ]; then
  		readlink /proc/self 2>/dev/null || printf '%s' "$$"
  	else
  		sh -c 'echo $PPID' 2>/dev/null || printf '%s' "$$"
  	fi
  }
  ark_try_lock_dir() {
  	local lock_path="$1" my_pid owner_pid owner_st cur_st now_s dir_mt stale=0
  	my_pid="$(_ark_self_pid)"
  	if ! mkdir "$lock_path" 2>/dev/null; then
  		owner_pid="$(cat "$lock_path/pid" 2>/dev/null)"
  		case "$owner_pid" in
  			''|0|*[!0-9]*)
  				# TTL de 25s para diretório órfão cujo criador morreu antes de gravar pid
  				now_s="$(date +%s 2>/dev/null || echo 0)"
  				dir_mt="$(date -r "$lock_path" +%s 2>/dev/null || echo "$now_s")"
  				[ "$now_s" -gt 0 ] && [ $((now_s - dir_mt)) -ge 25 ] && stale=1 || return 1
  				;;
  			*)
  				if kill -0 "$owner_pid" 2>/dev/null; then
  					# Anti-PID-reuse: compara starttime do /proc/<pid>/stat quando gravado
  					owner_st="$(cat "$lock_path/start" 2>/dev/null || true)"
  					if [ -n "$owner_st" ] && [ -r "/proc/$owner_pid/stat" ]; then
  						cur_st="$(awk '{sub(/.*\) /,""); print $20}' "/proc/$owner_pid/stat" 2>/dev/null || true)"
  						[ "$cur_st" = "$owner_st" ] && return 1
  						stale=1
  					else
  						return 1
  					fi
  				else
  					stale=1
  				fi
  				;;
  		esac
  		[ "$stale" = "1" ] || return 1
  		mkdir "$lock_path/reap" 2>/dev/null || return 1
  		rm -f "$lock_path/pid" "$lock_path/start" "$lock_path/ts" "$lock_path/cmd" 2>/dev/null || true
  		rmdir "$lock_path/reap" 2>/dev/null || return 1
  		rmdir "$lock_path" 2>/dev/null || return 1
  		mkdir "$lock_path" 2>/dev/null || return 1
  	fi
  	if ! printf '%s\n' "$my_pid" > "$lock_path/.pid.$my_pid" || ! mv -f "$lock_path/.pid.$my_pid" "$lock_path/pid"; then
  		rm -f "$lock_path/.pid.$my_pid" 2>/dev/null || true
  		rmdir "$lock_path" 2>/dev/null || true
  		return 1
  	fi
  	if [ -r "/proc/$my_pid/stat" ]; then
  		awk '{sub(/.*\) /,""); print $20}' "/proc/$my_pid/stat" > "$lock_path/start" 2>/dev/null || true
  	fi
  	return 0
  }
  ```
  *(Recomendação arquitetural adicional: para `ark_acquire_mutation_lock`, adotar `flock` via FD em OpenWrt e reservar `ark_try_lock_dir` como fallback POSIX.)*
  *Impacto:* Elimina deadlocks permanentes pós-crash, corrida em subshells background (`05-ark-pppoe-babyjumbo`) e trava por reciclagem de PID.

---

### `ark_mutation_lock_is_held()` (`root/usr/lib/ark/common.sh:L3505-L3511`) — Nota: C
- **O que faz e papel arquitetural:** Permite reentrância do lock de mutação verificando as variáveis exportadas `ARK_MUTATION_LOCK_HELD=1` e `ARK_MUTATION_LOCK_PID` para evitar auto-deadlock quando um módulo chama recursivamente `equipe-dashboard-control`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê env `ARK_MUTATION_LOCK_HELD`, `ARK_MUTATION_LOCK_PID`. Exit code `0` se considera o lock já detido pelo processo/pai, `1` caso contrário.
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L271`, `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L148,L259`.
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - **BUG P0 — Bypass do lock por subshells em background (`L1-P0-306`, L3505–L3511):** O `equipe-dashboard-control` exporta `ARK_MUTATION_LOCK_HELD=1` e `ARK_MUTATION_LOCK_PID="$$"` (L274–L275). Vários módulos lançam jobs em **background** chamando `/usr/sbin/equipe-dashboard-control` (verificado em `modules/network_ipv6_mwan.sh:L395` `(sleep 1; /usr/sbin/equipe-dashboard-control system-hardware-auto-tune ...) &` e `modules/network.sh:L729,L1183` `/usr/sbin/equipe-dashboard-control system-hardware-auto-tune ... &`). Enquanto o processo pai ainda estiver vivo no momento em que o filho inicia, o filho herda `ARK_MUTATION_LOCK_HELD=1`, passa no `kill -0 "$ARK_MUTATION_LOCK_PID"`, **pula a aquisição de `ark_mutation.lock`**, e então o pai termina e **libera o lock** enquanto o filho em background continua mutando UCI/sysctl **sem nenhum lock**, colidindo com novos RPCs!
  - **Fail-open com `ARK_MUTATION_LOCK_PID` vazio (`L1-P0-306`, L3507):** Se `ARK_MUTATION_LOCK_HELD=1` estiver no ambiente sem `ARK_MUTATION_LOCK_PID`, a função pula o `kill -0` e retorna `0` incondicionalmente! Tampouco confere se `${ARK_ROOT}/tmp/ark_mutation.lock/pid` ainda contém `$ARK_MUTATION_LOCK_PID` (o pai pode já ter liberado o lock antes de encerrar!).
- **Confronto com upstream:** Variáveis de ambiente exportadas são herdadas por filhos assíncronos (`&`) e nunca refletem o momento em que o pai libera o lock. Em `flock(2)`, um filho assíncrono fecha o FD (`FD_CLOEXEC` ou `exec 9>&-`) e adquire sua própria trava.
- **Sugestão (Nota C -> A):** Exigir `ARK_MUTATION_LOCK_PID` numérico não-vazio, conferir que `${ARK_ROOT}/tmp/ark_mutation.lock/pid` contém exatamente esse PID **e** limpar `ARK_MUTATION_LOCK_HELD`/`ARK_MUTATION_LOCK_PID` ao lançar jobs em background (`env -u ARK_MUTATION_LOCK_HELD -u ARK_MUTATION_LOCK_PID ... &`).
  ```sh
  # Antes (L3505-L3511)
  ark_mutation_lock_is_held() {
  	[ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ] || return 1
  	if [ -n "${ARK_MUTATION_LOCK_PID:-}" ]; then
  		kill -0 "$ARK_MUTATION_LOCK_PID" 2>/dev/null || return 1
  	fi
  	return 0
  }

  # Depois
  ark_mutation_lock_is_held() {
  	local lock_pid=""
  	[ "${ARK_MUTATION_LOCK_HELD:-0}" = "1" ] || return 1
  	case "${ARK_MUTATION_LOCK_PID:-}" in ''|0|*[!0-9]*) return 1 ;; esac
  	kill -0 "$ARK_MUTATION_LOCK_PID" 2>/dev/null || return 1
  	read -r lock_pid < "${ARK_ROOT}/tmp/ark_mutation.lock/pid" 2>/dev/null || return 1
  	[ "$lock_pid" = "$ARK_MUTATION_LOCK_PID" ]
  }
  ```
  *Impacto:* Fecha o bypass fail-open e garante que o lock esteja efetivamente ativo no disco; junto com `unset ARK_MUTATION_LOCK_HELD ARK_MUTATION_LOCK_PID` antes de `&` nos módulos, elimina mutação concorrente de jobs em background.

---

### `ark_acquire_mutation_lock()` (`root/usr/lib/ark/common.sh:L3513-L3534`) — Nota: C
- **O que faz e papel arquitetural:** Adquire a trava global `/tmp/ark_mutation.lock` com espera de até 12 segundos (`max_wait_ticks=12`, `sleep 1`), registrando `pid`, `ts` e `cmd` dentro do diretório do lock.
- **Contrato / forma correta de chamar:** `$1=cmd_name` (default `unknown`). Lê `ARK_ROOT`. Exige `ark_try_lock_dir`. Retorna `0` se adquiriu, `1` após timeout (imprimindo mensagem em `stderr`). **Atenção:** o chamador é hoje obrigado a configurar `_ark_has_mut_lock=1`, exportar `ARK_MUTATION_LOCK_HELD=1`/`ARK_MUTATION_LOCK_PID`, e instalar traps `EXIT`/`INT`/`TERM`/`HUP`!
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L272`, `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L149`.
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - **Truncamento duplo não-atômico de `$lock_dir/pid` (`L1-P1-314`, L3530):** `ark_try_lock_dir()` já gravou `$$` em `$lock_dir/pid` na L3498; L3530 executa novamente `echo "$$" > "$lock_dir/pid"`, abrindo o arquivo com `O_TRUNC` e criando uma janela onde o arquivo `pid` fica temporariamente com 0 bytes enquanto leitores (`equipe-dashboard-control:L31` do AL-ARK-021 `ark-doctor --auto` ou outro `ark_try_lock_dir`) o leem! O `ark-doctor --auto` pode ler `pid` vazio nessa janela e NÃO pular o drift check!
  - **Encapsulamento quebrado — traps omitidos em chamador real (`L1-P1-314`):** Como `ark_acquire_mutation_lock` não configura `_ark_has_mut_lock=1`, `ARK_MUTATION_LOCK_*` nem instala traps, `05-ark-pppoe-babyjumbo:L149-L158` **esquece completamente de instalar traps `EXIT`/`INT`/`TERM`** — se o hotplug for interrompido entre L149 e L158, o lock vaza em `/tmp/ark_mutation.lock`!
  - *Timeout e observabilidade:* 12 s de spin (`sleep 1`) é curto quando uma mutação legítima (`wifi reload` ou `apk add`) dura 15–30 s; a mensagem de erro (L3524) não informa o comando detentor (`$lock_dir/cmd`).
  - *Verificação AL-ARK-021:* A existência de `/tmp/ark_mutation.lock/pid` é checada por `equipe-dashboard-control:L29-L36` para que `ark-doctor --auto` pule verificações de drift durante mutações — o mecanismo é funcional, mas afetado pela janela de truncamento na L3530.
- **Confronto com upstream:** Boas práticas POSIX de encapsulamento de locks e `flock(1)` (BusyBox `flock -w 12`).
- **Sugestão (Nota C -> A):** Remover a reescrita redundante de `$lock_dir/pid` (já gravada atomicamente em `ark_try_lock_dir`), gravar `ts`/`cmd` atomicamente e encapsular `_ark_has_mut_lock=1`, exports e traps dentro da própria função.
  ```sh
  # Antes (L3530-L3533)
  echo "$$" > "$lock_dir/pid" 2>/dev/null
  date +%s > "$lock_dir/ts" 2>/dev/null
  echo "$cmd_name" > "$lock_dir/cmd" 2>/dev/null
  return 0

  # Depois (não truncar pid novamente; encapsular estado e traps)
  date +%s > "$lock_dir/.ts.$$" 2>/dev/null && mv -f "$lock_dir/.ts.$$" "$lock_dir/ts" 2>/dev/null || true
  printf '%s\n' "$cmd_name" > "$lock_dir/.cmd.$$" 2>/dev/null && mv -f "$lock_dir/.cmd.$$" "$lock_dir/cmd" 2>/dev/null || true
  _ark_has_mut_lock=1
  export ARK_MUTATION_LOCK_HELD=1
  export ARK_MUTATION_LOCK_PID="$(cat "$lock_dir/pid" 2>/dev/null || printf '%s' "$$")"
  ark_restore_mutation_trap
  return 0
  ```
  *Impacto:* Elimina a janela de `pid` vazio (AL-ARK-021) e garante traps consistentes em todos os chamadores (inclusive hotplugs).

---

### `ark_release_mutation_lock()` (`root/usr/lib/ark/common.sh:L3536-L3549`) — Nota: C
- **O que faz e papel arquitetural:** Libera `/tmp/ark_mutation.lock` de forma idempotente (verificando `_ark_has_mut_lock=1` e `owner_pid == $$`), limpa variáveis exportadas e traps, e invalida caches de leitura via `ark_invalidate_caches`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `_ark_has_mut_lock`, `ARK_ROOT`. Exige `ark_invalidate_caches`. Exit code `0`.
- **Chamadores reais e ordem:** 12 referências: `equipe-dashboard-control:L276,L277,L339,L345`, `05-ark-pppoe-babyjumbo:L158,L271`, `modules/wifi.sh:L368`, `serialized-job.sh:L19`, `modules/doctor.sh:L3122,L3123`, `common.sh:L3566,L3567`.
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - **Ordem perigosa: `trap -` ANTES de remover o lock (`L1-P1-314`, L3541–L3548):** L3541 desarma `trap - EXIT INT TERM HUP` **antes** de executar `ark_invalidate_caches` (L3542) e **antes** de remover `$lock_dir` (L3547). Se `SIGTERM`/`SIGHUP` chegar durante `ark_invalidate_caches`, o processo termina deixando `$lock_dir` preso em `/tmp`!
  - **Uso de `rm -rf "$lock_dir"` (`L1-P1-314`, L3547):** `rm -rf` sobre um diretório em `/tmp` é desnecessariamente destrutivo e inseguro em corrida com um reaper (ou symlink). O correto é remover apenas os arquivos conhecidos (`pid`, `start`, `ts`, `cmd`) seguidos de `rmdir "$lock_dir"`.
  - **Incompatibilidade com PID de subshell:** Compara `[ "$owner_pid" = "$$" ]` (L3546); se `ark_try_lock_dir` for corrigido para usar `_ark_self_pid`, esta função deve comparar com `$ARK_MUTATION_LOCK_PID` / `_ark_self_pid`.
  - *Ponto positivo:* Executar `ark_invalidate_caches` antes de remover `$lock_dir` evita que uma leitura concorrente imediata pós-lock veja caches pré-mutação.
- **Confronto com upstream:** Padrão seguro de cleanup POSIX: liberar recurso crítico (`rm` explícito + `rmdir`) antes de desarmar sinais ou sob sinais ignorados (`trap '' INT TERM HUP` durante a seção crítica de release).
- **Sugestão (Nota C -> A):** Ignorar sinais temporariamente durante a liberação, invalidar caches, remover arquivos explicitamente + `rmdir`, e somente no final restaurar `trap - EXIT INT TERM HUP`.
  ```sh
  # Antes (L3536-L3549)
  ark_release_mutation_lock() {
  	[ "${_ark_has_mut_lock:-0}" = "1" ] || return 0
  	_ark_has_mut_lock=0
  	export ARK_MUTATION_LOCK_HELD=0
  	export ARK_MUTATION_LOCK_PID=""
  	trap - EXIT INT TERM HUP
  	ark_invalidate_caches
  	local lock_dir="${ARK_ROOT}/tmp/ark_mutation.lock"
  	local owner_pid=""
  	[ -f "$lock_dir/pid" ] && read -r owner_pid < "$lock_dir/pid" 2>/dev/null
  	if [ "$owner_pid" = "$$" ]; then
  		rm -rf "$lock_dir" 2>/dev/null
  	fi
  }

  # Depois
  ark_release_mutation_lock() {
  	[ "${_ark_has_mut_lock:-0}" = "1" ] || return 0
  	_ark_has_mut_lock=0
  	trap '' INT TERM HUP
  	local my_pid="${ARK_MUTATION_LOCK_PID:-$$}"
  	export ARK_MUTATION_LOCK_HELD=0
  	export ARK_MUTATION_LOCK_PID=""
  	ark_invalidate_caches
  	local lock_dir="${ARK_ROOT}/tmp/ark_mutation.lock" owner_pid=""
  	[ -f "$lock_dir/pid" ] && [ ! -L "$lock_dir" ] && read -r owner_pid < "$lock_dir/pid" 2>/dev/null
  	if [ "$owner_pid" = "$my_pid" ]; then
  		rm -f "$lock_dir/pid" "$lock_dir/start" "$lock_dir/ts" "$lock_dir/cmd" 2>/dev/null || true
  		rmdir "$lock_dir" 2>/dev/null || true
  	fi
  	trap - EXIT INT TERM HUP
  }
  ```
  *Impacto:* Elimina vazamento de lock por sinal durante `ark_invalidate_caches` e substitui `rm -rf` por remoção estrita com `rmdir`.

---

### `ark_invalidate_caches()` (`root/usr/lib/ark/common.sh:L3551-L3562`) — Nota: B
- **O que faz e papel arquitetural:** Remove os arquivos de cache JSON/timestamp em `/tmp` ao final de toda mutação (e em recargas assíncronas de serviços) para impedir leituras obsoletas no fast-path de `equipe-dashboard-control`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Remove lista fixa de arquivos em `${ARK_ROOT}/tmp`. Exit code `0`.
- **Chamadores reais e ordem:** 38 referências: `common.sh:L3542` (`ark_release_mutation_lock`), `modules/network.sh`, `modules/devices.sh`, `modules/network_ipv6_mwan.sh`, `modules/wifi.sh`, `modules/doctor.sh:L3146`, `modules/sqm.sh`.
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - **Caches ativos OMITIDOS da invalidação (`L1-P1-314`, L3553–L3561):** Confrontando com todos os leitores/escritores de cache no repositório (`equipe-dashboard-control:L195`, `modules/devices.sh:L1680-L1681`, `modules/wifi.sh:L111,L488,L2400,L2467`, `modules/ezsetup.sh:L1934`, `modules/system_hardware_leds.sh:L1763`), `ark_invalidate_caches()` **NÃO remove**:
    1. `${pfx}/tmp/ark-fp-cache.ts` e `${pfx}/tmp/ark-fp-cache.json` (TTL longo de **120 s** no fast-path de `device-fingerprints` em `equipe-dashboard-control:L195`!). Após renomear/reservar dispositivo ou alterar DHCP, o painel continua recebendo dados obsoletos por até 2 minutos.
    2. `${pfx}/tmp/ark-iw-info.cache` (usado por 4 funções de Wi-Fi/hardware/ezsetup). Após alterar país regulatório, modo Wi-Fi 6/7 ou largura de canal, capacidades `iw` ficam defasadas.
  - *Entradas legadas mortas:* Remove `ark-hw-info-cache.ts`, `ark-perf-status-cache.ts` e `ark_dashboard_cache.json`, que não têm mais nenhum escritor no código atual (inofensivo, porém confuso).
  - *Performance:* 1 único `rm -f` — muito rápido.
- **Confronto com upstream:** Invalidação síncrona de cache por `unlink(2)` em tmpfs é atômica para leitores que já abriram o FD anterior (POSIX unlink semantics).
- **Sugestão (Nota B -> S):** Adicionar `ark-fp-cache.{ts,json}` e `ark-iw-info.cache` à lista de `rm -f`.
  ```sh
  # Antes (L3553-L3561)
  rm -f \
  	"${pfx}/tmp/ark-hw-cache.ts" "${pfx}/tmp/ark-hw-cache.json" "${pfx}/tmp/ark-hw-info-cache.ts" \
  	"${pfx}/tmp/ark-perf-cache.ts" "${pfx}/tmp/ark-perf-cache.json" "${pfx}/tmp/ark-perf-status-cache.ts" \
  	"${pfx}/tmp/ark-stations-cache.ts" "${pfx}/tmp/ark-stations-cache.json" \
  	"${pfx}/tmp/ark-mwan-cache.ts" "${pfx}/tmp/ark-mwan-cache.json" \
  	"${pfx}/tmp/ark-lan-cache.ts" "${pfx}/tmp/ark-lan-cache.json" \
  	"${pfx}/tmp/ark-features.cache" "${pfx}/tmp/ark-router-features.json" \
  	"${pfx}/tmp/ark_dashboard_cache.json" \
  	2>/dev/null || true

  # Depois (inclui ark-fp-cache e ark-iw-info.cache)
  rm -f \
  	"${pfx}/tmp/ark-hw-cache.ts" "${pfx}/tmp/ark-hw-cache.json" \
  	"${pfx}/tmp/ark-perf-cache.ts" "${pfx}/tmp/ark-perf-cache.json" \
  	"${pfx}/tmp/ark-stations-cache.ts" "${pfx}/tmp/ark-stations-cache.json" \
  	"${pfx}/tmp/ark-fp-cache.ts" "${pfx}/tmp/ark-fp-cache.json" \
  	"${pfx}/tmp/ark-iw-info.cache" \
  	"${pfx}/tmp/ark-mwan-cache.ts" "${pfx}/tmp/ark-mwan-cache.json" \
  	"${pfx}/tmp/ark-lan-cache.ts" "${pfx}/tmp/ark-lan-cache.json" \
  	"${pfx}/tmp/ark-features.cache" "${pfx}/tmp/ark-router-features.json" \
  	2>/dev/null || true
  ```
  *Impacto:* Elimina até 120 s de dados obsoletos no dashboard após mutações de dispositivos e Wi-Fi.

---

### `ark_restore_mutation_trap()` (`root/usr/lib/ark/common.sh:L3564-L3571`) — Nota: A
- **O que faz e papel arquitetural:** Restaura os traps `EXIT`/`INT`/`TERM`/`HUP` do lock de mutação após uma sub-rotina com lock próprio (`serialized-job.sh`, `doctor.sh`, `wifi.sh`) sobrescrever temporariamente os traps.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `_ark_has_mut_lock`. Exige `ark_release_mutation_lock`. Exit code `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/serialized-job.sh:L29`, `modules/wifi.sh:L351`, `modules/doctor.sh:L3133,L3154`.
- **Auditoria de engenharia (FOCO ESPECIAL):**
  - *Excelente padrão defensivo:* Resolve corretamente o clássico problema de composição de `trap` em POSIX sh (onde o lock interno precisa chamar `ark_release_mutation_lock` no seu trap composto e depois restaurar o trap do pai).
  - *Detalhes menores (`L1-P2-309`, L3567–L3569):* (1) Usa exit code `130` (`128+SIGINT`) indistintamente para `INT`, `TERM` (`143`) e `HUP` (`129`). (2) Quando `_ark_has_mut_lock != 1`, executa `trap - EXIT INT TERM HUP`, podendo limpar um trap não relacionado de um script chamador externo.
- **Confronto com upstream:** Convenção POSIX de códigos de saída por sinal: `128 + signum` (`HUP=129`, `INT=130`, `TERM=143`).
- **Sugestão (Nota A -> S):** Separar os códigos de retorno por sinal (`129`/`130`/`143`).
  ```sh
  # Antes (L3567)
  trap 'ark_release_mutation_lock; exit 130' INT TERM HUP
  # Depois
  trap 'ark_release_mutation_lock; exit 130' INT
  trap 'ark_release_mutation_lock; exit 143' TERM
  trap 'ark_release_mutation_lock; exit 129' HUP
  ```
  *Impacto:* Semântica POSIX exata de códigos de sinal para supervisores (`procd`/testes).

---

### `ark_usteer_expected_ssids()` (`root/usr/lib/ark/common.sh:L3576-L3610`) — Nota: B
- **O que faz e papel arquitetural:** Calcula a lista ordenada de SSIDs LAN ativos elegíveis para o `usteer` — em `local_mode=0`, todos os SSIDs LAN AP; em `local_mode=1` (guardrail **AL-ARK-004**), somente SSIDs presentes em `>= 2` rádios locais distintos, impedindo que o `usteer` zere `hostapd.*.rrm_nr_set` de APs externos em SSIDs banda-única.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `usteer.@usteer[0].local_mode`, `wireless.*`. Imprime 1 SSID por linha em `stdout` (ou vazio se nenhum elegível). Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3653` (`ark_usteer_ssids_dirty`), `common.sh:L3669` (`ark_usteer_sync_ssids`).
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-004):**
  - *Conformidade com AL-ARK-004:* A filtragem `sort -u | cut -d'|' -f2- | sort | uniq -d` sobre pares `radio|ssid` em `local_mode=1` implementa corretamente a regra de só incluir SSIDs multi-banda (`>= 2` rádios ativos). *(Porém veja o efeito colateral quando o retorno é vazio em `ark_usteer_ssids_dirty` e `ark_usteer_sync_ssids` abaixo.)*
  - *POSIX / Edge cases:* `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` (`L1-P1-301`). L3582 `sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'` omite seções `wifi-iface` nomeadas com hífen (ex.: `wifinet-5g`). Realiza 5 forks `uci get` por interface AP (poderia ser uma única passagem `uci show wireless | awk`).
- **Confronto com upstream:** Validado em `openwrt/usteer` (`master`, `local_node.c:L661-L665,L808-L820`): para todo nó habilitado (`ssid_disabled == false`), o `usteer` invoca `ubus rrm_nr_set` sobrescrevendo a lista de vizinhos 802.11k do `hostapd`.
- **Sugestão (Nota B -> A):** Usar `_ark_uci` e aceitar hífen no nome da seção `wifi-iface` (`[^.=]*`).
  ```sh
  # Antes (L3579, L3582)
  uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
  ...
  for sec in $($uci_cmd show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do

  # Depois
  for sec in $(_ark_uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
  ```
  *Impacto:* Compatibilidade com `ARK_ROOT` contendo espaços e seções `wifi-iface` com hífen.

---

### `ark_usteer_configured_ssids()` (`root/usr/lib/ark/common.sh:L3613-L3648`) — Nota: C
- **O que faz e papel arquitetural:** Lê e ordena (1 por linha) os SSIDs atualmente configurados em `usteer.*.ssid_list` via parser `awk` sobre `uci show usteer`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, UCI `usteer`. Imprime SSIDs em `stdout`. Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3655` (`ark_usteer_ssids_dirty`).
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-004):**
  - **Parser quebrado para SSIDs com apóstrofo (`'`) (`L1-P1-315`, L3623–L3633):** O `uci show` escapa apóstrofo literal dentro de strings como `'\''` (ex.: `usteer.@usteer[0].ssid_list='Cafe'\''s WiFi'`). O parser manual em `awk` encerra o token no primeiro `\047` encontrado, dividindo `Cafe's WiFi` em dois tokens corrompidos (`Cafe` e `\''s WiFi`). Como `ark_usteer_expected_ssids` lê via `uci get` (sem escape), `ark_usteer_ssids_dirty` retorna **permanentemente `0` (sujo)** para qualquer rede com apóstrofo no SSID, disparando `uci commit usteer` repetido em toda execução do Doctor!
  - *Escopo de seção e `$uci_cmd`:* `^usteer\.[^.]+\.ssid_list=` agrega todas as seções `usteer`, não apenas `@usteer[0]`. `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` (`L1-P1-301`).
- **Confronto com upstream:** `uci` CLI do OpenWrt (`19.07–25.12`) suporta a flag `-d <delim>` (`uci -q -d $'\n' get usteer.@usteer[0].ssid_list`), que entrega diretamente cada item da lista sem escape de aspas simples!
- **Sugestão (Nota C -> S):** Substituir o parser `awk` frágil por `_ark_uci -d '<newline>' get usteer.@usteer[0].ssid_list | sort -u`.
  ```sh
  # Antes (L3613-L3648)
  ark_usteer_configured_ssids() {
  	local root_prefix uci_cmd
  	root_prefix="${ARK_ROOT:-}"
  	uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
  	$uci_cmd show usteer 2>/dev/null | awk '...' | sort -u
  }

  # Depois
  ark_usteer_configured_ssids() {
  	local nl='
  '
  	_ark_uci -d "$nl" get usteer.@usteer[0].ssid_list 2>/dev/null | awk 'NF > 0' | sort -u
  }
  ```
  *Impacto:* Elimina ~30 linhas de parser frágil, suporta SSIDs com apóstrofos/espaços/caracteres especiais e consulta exatamente `@usteer[0]`.

---

### `ark_usteer_ssids_dirty()` (`root/usr/lib/ark/common.sh:L3651-L3657`) — Nota: B
- **O que faz e papel arquitetural:** Retorna `0` se `usteer.@usteer[0].ssid_list` divergir dos SSIDs esperados por `ark_usteer_expected_ssids()`, ou `1` caso contrário.
- **Contrato / forma correta de chamar:** Sem argumentos. Exige `ark_usteer_expected_ssids`, `ark_usteer_configured_ssids`. Exit code `0` = desincronizado (dirty), `1` = sincronizado (ou sem `exp_ssids`).
- **Chamadores reais e ordem:** `common.sh:L3671` (`ark_usteer_sync_ssids`), `modules/doctor.sh:L1889`.
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-004):**
  - **Violação de AL-ARK-004 quando todos os SSIDs se tornam banda-única (`L1-P1-315`, L3654):** `[ -n "$exp_ssids" ] || return 1` declara o estado "limpo" sempre que `exp_ssids` for vazio. Cenário real: o roteador tinha SSID dual-band `Casa` (`ssid_list='Casa'`); o usuário renomeia o rádio 2,4 GHz para `Casa_2G` e mantém `Casa` apenas em 5 GHz (agora **banda-única**). Em `local_mode=1`, `ark_usteer_expected_ssids` retorna vazio `""`. Por causa de L3654, `ark_usteer_ssids_dirty()` retorna `1` (limpo!), e `Casa` (agora banda-única) **permanece em `usteer.ssid_list`**, fazendo o `usteer` continuar sobrescrevendo `rrm_nr_set` de um SSID banda-única!
- **Confronto com upstream:** Em `openwrt/usteer` (`master`, `local_node.c:L810-L819`), `bool ssid_disabled = config.ssid_list;` — atenção crítica: se `ssid_list` for **deletada/vazia**, `config.ssid_list == NULL` e o `usteer` passa a gerenciar **TODOS** os SSIDs (também violando AL-ARK-004!). Portanto, quando `local_mode=1` e `exp_ssids=""`, a solução correta não é apagar `ssid_list`, mas detectar `dirty` quando algum SSID banda-única estiver listado e parar/desabilitar `usteer` (ou usar sentinela não-casável).
- **Sugestão (Nota B -> A):** Comparar `cur_ssids` mesmo quando `exp_ssids` estiver vazio (se `cur_ssids` contiver algum SSID ativo local que é banda-única, retornar `0` para sinalizar divergência ao `sync`/Doctor).
  ```sh
  # Antes (L3653-L3656)
  exp_ssids="$(ark_usteer_expected_ssids)"
  [ -n "$exp_ssids" ] || return 1
  cur_ssids="$(ark_usteer_configured_ssids)"
  [ "$cur_ssids" != "$exp_ssids" ]

  # Depois
  exp_ssids="$(ark_usteer_expected_ssids)"
  cur_ssids="$(ark_usteer_configured_ssids)"
  if [ -z "$exp_ssids" ]; then
  	# Dirty se ainda houver SSID configurado (ou se ssid_list vazia com local_mode=1)
  	[ -n "$cur_ssids" ] && [ "$cur_ssids" != "__ark_usteer_none__" ] && return 0
  	return 1
  fi
  [ "$cur_ssids" != "$exp_ssids" ]
  ```
  *Impacto:* Garante conformidade contínua com AL-ARK-004 após transições de SSID dual-band para banda-única.

---

### `ark_usteer_sync_ssids()` (`root/usr/lib/ark/common.sh:L3660-L3681`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza `usteer.@usteer[0].ssid_list` no UCI com a saída de `ark_usteer_expected_ssids()` quando divergente e quando `usteer_enabled != 0` (ou `force_sync=1`).
- **Contrato / forma correta de chamar:** `$1=force_sync` (`0` default respeita `equipe_dashboard.wifi.usteer_enabled`; `1` força sincronização). Lê `ARK_ROOT`. Exige `ark_usteer_expected_ssids`, `ark_usteer_ssids_dirty`. Altera e commita `usteer` (não recarrega o serviço — chamador deve recarregar). Exit code `0`.
- **Chamadores reais e ordem:** `common.sh:L3709` (`ark_usteer_apply_defaults`, passa `1`); `modules/wifi.sh:L895,L997,L1013` (passam `0`).
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-004):**
  - **Mesma lacuna AL-ARK-004 com `exp_ssids` vazio (`L1-P1-315`, L3670):** `[ -n "$exp_ssids" ] || return 0` impede limpar/isolar um SSID que passou de dual-band para banda-única.
  - **Cálculo duplicado:** L3669 executa `exp_ssids="$(ark_usteer_expected_ssids)"` e em seguida L3671 chama `ark_usteer_ssids_dirty`, que recalcula `ark_usteer_expected_ssids` (dezenas de forks `uci`) uma segunda vez!
  - *POSIX:* `$uci_cmd` sem aspas quebra com espaços em `ARK_ROOT` (`L1-P1-301`). Boa técnica em L3673–L3677 usando heredoc `while IFS= read -r s_item` (preserva espaços dentro do SSID!).
- **Confronto com upstream:** `openwrt/usteer` (`master`, `openwrt/usteer/files/etc/init.d/usteer:L70`) lê `config_list_foreach "$cfg" ssid_list _add_string` e envia via `ubus call usteer set_config`.
- **Sugestão (Nota B -> A):** Comparar `cur_ssids` diretamente com o `$exp_ssids` já computado (evitando chamada dupla), tratar `exp_ssids=""` sob `local_mode=1` gravando sentinela ou desabilitando o daemon, e usar `_ark_uci`.
  ```sh
  # Antes (L3669-L3679)
  exp_ssids="$(ark_usteer_expected_ssids)"
  [ -n "$exp_ssids" ] || return 0
  if ark_usteer_ssids_dirty; then
  	$uci_cmd delete usteer.@usteer[0].ssid_list 2>/dev/null || true
  	...

  # Depois
  local cur_ssids
  exp_ssids="$(ark_usteer_expected_ssids)"
  cur_ssids="$(ark_usteer_configured_ssids)"
  [ -n "$exp_ssids" ] || exp_ssids="__ark_usteer_none__"
  if [ "$cur_ssids" != "$exp_ssids" ]; then
  	_ark_uci delete usteer.@usteer[0].ssid_list 2>/dev/null || true
  	while IFS= read -r s_item; do
  		[ -n "$s_item" ] && _ark_uci add_list "usteer.@usteer[0].ssid_list=$s_item"
  	done <<EOF
  $exp_ssids
  EOF
  	_ark_uci commit usteer 2>/dev/null || true
  fi
  ```
  *Impacto:* Elimina metade dos forks de `uci` em `wifi.sh` e bloqueia gestão indevida de SSIDs banda-única pelo `usteer`.

---

### `ark_usteer_apply_defaults()` (`root/usr/lib/ark/common.sh:L3684-L3710`) — Nota: C
- **O que faz e papel arquitetural:** Cria/atualiza a seção `usteer.@usteer[0]` com os parâmetros canônicos de calibração do ARK Router (band steering, thresholds de roaming sem kick agressivo, `local_mode=1`) e sincroniza `ssid_list`.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`. Exige `ark_usteer_sync_ssids`. Altera e commita `/etc/config/usteer`. Exit code do `ark_usteer_sync_ssids 1` (`0`).
- **Chamadores reais e ordem:** `modules/wifi.sh:L1781,L1821`; `modules/doctor.sh:L1922,L1962,L2020`.
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-004):**
  - **Opção INEXISTENTE no `usteer` upstream (`L1-P1-315`, L3706):** Grava `usteer.@usteer[0].max_retries='3'`. No código-fonte upstream de `openwrt/usteer`, **`max_retries` não existe** — o nome real do parâmetro é **`max_retry_band`**! O valor `max_retries='3'` é silenciosamente descartado pelo init script do `usteer`, deixando o daemon com o default interno (`5`).
  - **Fato validado (zero falso positivo):** Os valores negativos `band_steering_min_snr='-70'`, `roam_scan_snr='-74'` e `roam_trigger_snr='-78'` **ESTÃO CORRETOS** no upstream `usteer` (`policy.c:L157-L162`: `usteer_snr_to_signal()` faz `if (snr < 0) return snr;`, tratando valores negativos diretamente como RSSI em dBm!). Todas as demais 13 opções (`network`, `syslog`, `local_mode`, `link_measurement_interval`, `min_snr`, `load_balancing_threshold`, `band_steering_threshold`, `load_kick_enabled`, `roam_kick_delay`, `signal_diff_threshold`, `band_steering_interval`) existem exatamente com esses nomes em `openwrt/usteer`!
  - **Sobrescrita de `local_mode='1'` sem preservação `saved_*` (`L1-P1-315`, L3694):** Apesar do comentário L3683 dizer "calibração canônica não-destrutiva", L3694 sobrescreve incondicionalmente `local_mode='1'` (e todos os outros 14 parâmetros), quebrando instalações multi-AP onde o administrador configurou `local_mode='0'` para coordenação entre roteadores via UDP!
  - **Bug em `mkdir -p` sob `ARK_ROOT` (L3689):** `[ -n "$root_prefix" ] || mkdir -p /etc/config` só cria `/etc/config` quando `root_prefix` é **vazio** — sob `ARK_ROOT`, não cria `"${root_prefix}/etc/config"`, fazendo `touch "$usteer_cfg"` falhar se o diretório ainda não existir!
  - *POSIX:* `$uci_cmd` sem aspas (`L1-P1-301`).
- **Confronto com upstream:**
  - `openwrt/usteer` (`master`, `openwrt/usteer/files/etc/init.d/usteer:L60-L90`, `ubus.c:L157-L189`, `usteer.h:L165-L205`, `policy.c:L157-L162`): lista completa de opções suportadas confirma `max_retry_band` (não `max_retries`), confirma tratamento de valores negativos em `*_snr` como RSSI dBm, e confirma remoção da opção legada `kick_threshold` (L3707, correto).
- **Sugestão (Nota C -> A):** Corrigir `max_retries` -> `max_retry_band`, corrigir `mkdir -p "${root_prefix}/etc/config"`, preservar `local_mode='0'` quando configurado explicitamente (e salvar `saved_*`), e usar `_ark_uci`.
  ```sh
  # Antes (L3689, L3694, L3706)
  [ -n "$root_prefix" ] || mkdir -p /etc/config 2>/dev/null || true
  ...
  $uci_cmd set usteer.@usteer[0].local_mode='1'
  ...
  $uci_cmd set usteer.@usteer[0].max_retries='3'

  # Depois
  mkdir -p "${root_prefix}/etc/config" 2>/dev/null || true
  ...
  # Preserva local_mode='0' se administrador optou por cluster multi-AP:
  [ "$(_ark_uci get usteer.@usteer[0].local_mode 2>/dev/null || true)" = "0" ] || _ark_uci set usteer.@usteer[0].local_mode='1'
  ...
  _ark_uci delete usteer.@usteer[0].max_retries 2>/dev/null || true
  _ark_uci set usteer.@usteer[0].max_retry_band='3'
  ```
  *Impacto:* Aplica efetivamente o limite de retentativas no `usteer` upstream, evita quebrar topologias multi-AP (`local_mode=0`) e corrige criação de diretório sob `ARK_ROOT`.

---

### `ark_tls_ca_available()` (`root/usr/lib/ark/common.sh:L3713-L3727`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se existe um bundle ou certificado CA raiz TLS não-vazio no sistema (com suporte a `ARK_ROOT` e `ARK_TLS_CA_FILE` para testes).
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_ROOT`, `ARK_TLS_CA_FILE`. Exit code `0` se CA disponível, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L3733` (`ark_tls_verify_ready`).
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - *POSIX / Isolamento:* Limpa, `local root_prefix f`, quoting perfeito, respeita `ARK_ROOT` e `ARK_TLS_CA_FILE`.
  - *Nuance com `uclient-fetch` (`L1-P2-310`, L3720–L3725):* Retorna `0` se existir apenas `/etc/ssl/cert.pem` ou `/etc/ssl/certs/*.pem` sem nenhum `*.crt`. Porém o `uclient-fetch` upstream (`uclient-fetch.c:L596`) carrega exclusivamente `glob("/etc/ssl/certs/*.crt", ...)`, ignorando `.pem`! Em OpenWrt padrão o pacote `ca-bundle` cria `/etc/ssl/certs/ca-certificates.crt` e o symlink `/etc/ssl/cert.pem -> /etc/ssl/certs/ca-certificates.crt`, mitigando na maioria das imagens, mas imagens customizadas só com `.pem` falharão no `uclient-fetch`.
- **Confronto com upstream:**
  - `openwrt/openwrt` (`openwrt-24.10`, `package/system/ca-certificates/Makefile:L51-L67`): `ca-certificates` instala `/etc/ssl/certs/*.crt`; `ca-bundle` gera `/etc/ssl/certs/ca-certificates.crt` e link `/etc/ssl/cert.pem`.
  - `openwrt/uclient` (`master`, `uclient-fetch.c:L591-L600`): `init_ca_cert()` executa `glob("/etc/ssl/certs/*.crt", ...)`.
- **Sugestão (Nota A -> S):** Documentar ou aceitar parâmetro opcional do cliente (ou restringir o fallback `.pem` quando `curl`/`wget` estiverem ausentes e só `uclient-fetch` existir).
  ```sh
  # Antes (L3720-L3725)
  if [ -s "${root_prefix}/etc/ssl/certs/ca-certificates.crt" ] || [ -s "${root_prefix}/etc/ssl/cert.pem" ]; then
  	return 0
  fi

  # Depois (se apenas uclient-fetch estiver disponível, exigir *.crt que init_ca_cert() realmente carrega)
  if [ -s "${root_prefix}/etc/ssl/certs/ca-certificates.crt" ]; then
  	return 0
  fi
  for f in "${root_prefix}/etc/ssl/certs/"*.crt; do
  	[ -s "$f" ] && return 0
  done
  if command -v curl >/dev/null 2>&1; then
  	[ -s "${root_prefix}/etc/ssl/cert.pem" ] && return 0
  	for f in "${root_prefix}/etc/ssl/certs/"*.pem; do
  		[ -s "$f" ] && return 0
  	done
  fi
  ```
  *Impacto:* Elimina falsos positivos de CA disponível em imagens enxutas apenas com `uclient-fetch` + `.pem`.

---

### `ark_tls_verify_ready()` (`root/usr/lib/ark/common.sh:L3730-L3739`) — Nota: B
- **O que faz e papel arquitetural:** Decide se a validação TLS estrita pode ser executada exigindo bundle CA (`ark_tls_ca_available`) e relógio do sistema `>= 2024-01-01` (`1704067200`), com override `ARK_TLS_STRICT=1` (fail-closed) e `ARK_TLS_CLOCK_EPOCH` para testes.
- **Contrato / forma correta de chamar:** Sem argumentos. Lê `ARK_TLS_STRICT`, `ARK_TLS_CLOCK_EPOCH`, `ARK_ROOT`, `ARK_TLS_CA_FILE`. Exige `ark_tls_ca_available`. Exit code `0` se pronto para validar TLS, `1` caso contrário.
- **Chamadores reais e ordem:** `common.sh:L3743` (`ark_wget_tls`), `L3751` (`ark_curl_tls`), `L3759` (`ark_uclient_tls`), `L3773` (`ark_http_download_strict`).
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - *Ponto forte:* `ARK_TLS_STRICT=1` retorna `0` incondicionalmente (fail-closed: impede os wrappers de rebaixar para `-k`/`--no-check-certificate`, fazendo o cliente TLS falhar se faltar CA).
  - **Piso de relógio defasado (`L1-P2-310`, L3738):** O epoch fixo `1704067200` (`2024-01-01 00:00:00 UTC`) já tem quase 3 anos de defasagem em 2026-12. Roteadores sem RTC recebem do `sysfixtime` a data de compilação da imagem (ex.: meados de 2024 ou 2025), passando em `>= 1704067200` mesmo antes do NTP sincronizar — enquanto certificados TLS emitidos em 2026 têm `NotBefore` posterior (validade típica de 90 dias em Let's Encrypt/DigiCert/GitHub), causando falha de handshake TLS nos wrappers não-estritos!
  - *POSIX:* Limpa, `local epoch`, sanitização numérica correta.
- **Confronto com upstream:** `openwrt/openwrt` (`sysfixtime` init) ajusta o relógio no boot para o mtime mais recente em `/etc` (data do build/último commit), o que já supera `2024-01-01` em qualquer imagem 24.10/25.12 antes do `sysntpd` sincronizar.
- **Sugestão (Nota B -> A):** Atualizar o piso mínimo para a data da release (ou derivar dinamicamente `>=` build timestamp / ano corrente, ex.: `1767225600` = `2026-01-01`) ou checar se `sysntpd`/NTP já sincronizou.
  ```sh
  # Antes (L3738)
  [ "$epoch" -ge 1704067200 ] 2>/dev/null
  # Depois (atualizado para 2026-01-01 = 1767225600)
  [ "$epoch" -ge 1767225600 ] 2>/dev/null
  ```
  *Impacto:* Evita janela de falso-pronto de relógio em imagens 24.10/25.12 antes da primeira sincronização NTP.

---

### `ark_wget_tls()` (`root/usr/lib/ark/common.sh:L3742-L3748`) — Nota: C
- **O que faz e papel arquitetural:** Wrapper de `wget` que exige verificação TLS quando `ark_tls_verify_ready` retorna `0` e rebaixa automaticamente para `wget --no-check-certificate` caso contrário.
- **Contrato / forma correta de chamar:** `"$@"` (argumentos de `wget`). Exige `ark_tls_verify_ready`. Exit code do `wget`. **Restrição de segurança:** NÃO deve ser usado para downloads de código executável/pacotes!
- **Chamadores reais e ordem:** 13 referências:
  - **Downloads executáveis (INSEGURO):** `modules/speedify.sh:L77` (`https://get.speedify.com` — script instalador!), `L86` (`downloads.speedify.com/$ipk_file`), `L185` (pacote `.apk`/`.ipk`), `modules/devices.sh:L1571` (`speedtest-go-$version.apk`).
  - **Metadados / Speedtest:** `modules/ezsetup.sh:L750,L752,L771`; `modules/system.sh:L2139,L2142`; `modules/devices.sh:L679,L693,L726,L779`.
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - **SEGURANÇA P0 — Downgrade silencioso de TLS em downloads de código/pacotes executáveis (`L1-P0-307`, L3742–L3748 + chamadores `speedify.sh:L77,86,185`, `devices.sh:L1571`):** Se o roteador ainda não sincronizou NTP ou não possui `ca-bundle`, `ark_wget_tls` injeta silenciosamente `--no-check-certificate` — inclusive quando chamado por `speedify.sh` (baixando script instalador e pacotes `.ipk`/`.apk`) e `devices.sh` (baixando `speedtest-go.apk`)! Isso permite ataque MITM -> RCE como `root` no roteador! Além disso, não registra sequer um aviso via `logger` ao desativar verificação de certificado.
  - **Compatibilidade BusyBox `wget`:** Em imagens OpenWrt com BusyBox `wget` compilado sem `FEATURE_WGET_OPENSSL` (`busybox/networking/wget.c:L143,L155-L157`), `--no-check-certificate` não é reconhecido (falha imediatamente), ou o binário sequer verifica certificados por padrão. (Em OpenWrt moderno `/usr/bin/wget` costuma ser symlink para `/bin/uclient-fetch`, que aceita `--no-check-certificate`.)
- **Confronto com upstream:** `mirror/busybox` (`master`, `networking/wget.c:L129-L157`) e `openwrt/uclient` (`master`, `uclient-fetch.c:L657,L705-L707`): ambos suportam `--no-check-certificate` quando compilados com SSL, desativando validação de cadeia e CN/SAN (`verify = false;` / `context_set_require_validation`).
- **Sugestão (Nota C -> A):** Migrar todos os downloads de scripts/pacotes (`speedify.sh:L77,86,185`, `devices.sh:L1571`) para `ark_http_download_strict`, registrar `logger -t ark-tls` quando houver downgrade em `ark_wget_tls` e permitir desabilitar downgrade via `ARK_TLS_STRICT=1`.
  ```sh
  # Antes (L3742-L3748)
  ark_wget_tls() {
  	if ark_tls_verify_ready; then
  		wget "$@"
  	else
  		wget --no-check-certificate "$@"
  	fi
  }

  # Depois (com auditoria em syslog e migração dos chamadores de pacotes para ark_http_download_strict)
  ark_wget_tls() {
  	if ark_tls_verify_ready; then
  		wget "$@"
  	else
  		logger -t ark-tls "Aviso: CA ausente ou relogio dessincronizado; wget executado sem validacao TLS apenas para consulta nao-executavel."
  		wget --no-check-certificate "$@"
  	fi
  }
  ```
  *Impacto:* Elimina vetor MITM -> RCE na instalação de Speedify e `speedtest-go` e dá visibilidade em log de qualquer downgrade TLS.

---

### `ark_curl_tls()` (`root/usr/lib/ark/common.sh:L3750-L3756`) — Nota: B
- **O que faz e papel arquitetural:** Wrapper de `curl` que valida TLS por padrão e recua para `curl -k` somente se `ark_tls_verify_ready` falhar.
- **Contrato / forma correta de chamar:** `"$@"` (argumentos de `curl`). Exige `ark_tls_verify_ready`. Exit code do `curl`.
- **Chamadores reais e ordem:** `modules/ezsetup.sh:L743,L745` (`ark_http_get` para metadados de release/changelog), `L768` (`ark_http_download` — hoje sem chamador ativo, pois self-update migrou para `ark_http_download_strict`); `modules/devices.sh:L677,L691,L724,L775` (speedtest Fast.com/Cloudflare).
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - *Segurança:* Os chamadores ativos (`ezsetup.sh` `VERSION`/`releases/latest` e `devices.sh` speedtest) não executam binários diretamente da resposta, mas em `ark_latest_release` (L785) um MITM sob downgrade `-k` poderia falsificar o número de versão `tag` (embora o download final do `.apk`/`.ipk` passe por `ark_http_download_strict` + `sha256sums`). Falta log em `syslog` ao degradar para `-k`.
  - *POSIX:* Quoting `"$@"` correto.
- **Confronto com upstream:** `curl -k` (`--insecure`) desativa totalmente verificação de certificado e hostname.
- **Sugestão (Nota B -> A):** Registrar aviso em `logger -t ark-tls` ao recorrer a `-k` e remover/deprecar `ark_http_download` em `ezsetup.sh` (mantendo apenas `ark_http_download_strict` para arquivos).
  ```sh
  # Antes (L3750-L3756)
  ark_curl_tls() {
  	if ark_tls_verify_ready; then curl "$@"; else curl -k "$@"; fi
  }
  # Depois
  ark_curl_tls() {
  	if ark_tls_verify_ready; then
  		curl "$@"
  	else
  		logger -t ark-tls "Aviso: curl executado com -k (CA ausente ou relogio dessincronizado)."
  		curl -k "$@"
  	fi
  }
  ```
  *Impacto:* Rastreabilidade de segurança e prevenção de uso indevido futuro em downloads de artefatos.

---

### `ark_uclient_tls()` (`root/usr/lib/ark/common.sh:L3758-L3764`) — Nota: B
- **O que faz e papel arquitetural:** Wrapper de `uclient-fetch` que valida TLS quando `ark_tls_verify_ready` retorna `0` e recua para `--no-check-certificate` caso contrário.
- **Contrato / forma correta de chamar:** `"$@"` (argumentos de `uclient-fetch`). Exige `ark_tls_verify_ready`. Exit code do `uclient-fetch`.
- **Chamadores reais e ordem:** `modules/ezsetup.sh:L756` (`ark_http_get`), `L774` (`ark_http_download`).
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - *Segurança / Compatibilidade:* Mesma observação de `ark_curl_tls` (ausência de log de downgrade). Adicionalmente, ver `ark_tls_ca_available`: se o sistema só possuir `.pem` sem `*.crt`, `ark_tls_verify_ready` retorna `0` mas `uclient-fetch` não carrega `.pem` (`uclient-fetch.c:L596`).
- **Confronto com upstream:** Validado em `openwrt/uclient` (`master`, `uclient-fetch.c:L591-L600,L657,L705-L707`): `--no-check-certificate` define `verify = false;` e `context_set_require_validation(ssl_ctx, verify)`.
- **Sugestão (Nota B -> A):** Logar downgrade via `logger -t ark-tls`.
  ```sh
  # Antes (L3758-L3764)
  ark_uclient_tls() {
  	if ark_tls_verify_ready; then uclient-fetch "$@"; else uclient-fetch --no-check-certificate "$@"; fi
  }
  # Depois
  ark_uclient_tls() {
  	if ark_tls_verify_ready; then
  		uclient-fetch "$@"
  	else
  		logger -t ark-tls "Aviso: uclient-fetch executado sem validacao TLS (CA ausente ou relogio dessincronizado)."
  		uclient-fetch --no-check-certificate "$@"
  	fi
  }
  ```
  *Impacto:* Auditoria de downgrades TLS em syslog.

---

### `ark_http_download_strict()` (`root/usr/lib/ark/common.sh:L3767-L3788`) — Nota: C
- **O que faz e papel arquitetural:** Downloader HTTPS estrito destinado a pacotes/binários executáveis (self-update e `sha256sums`), proibindo downgrade para `--no-check-certificate`/`-k` e abortando se CA ou relógio não estiverem válidos.
- **Contrato / forma correta de chamar:** `$1=url` (deve ser `https://...`), `$2=dest`, `$3=timeout` (default `35`). Exige `ark_tls_verify_ready` e um de `curl`/`wget`/`uclient-fetch`. Retorna `0` se arquivo não-vazio foi baixado com sucesso, `1` em falha.
- **Chamadores reais e ordem:** `modules/ezsetup.sh:L2217,L2223,L2229,L2238` (downloads de release `.apk`/`.ipk` e `sha256sums.txt` no self-update).
- **Auditoria de engenharia (FOCO ESPECIAL — TLS):**
  - **SEGURANÇA P0 — 4 brechas no "modo estrito" (`L1-P0-308`, L3767–L3788):**
    1. **Sem validação de esquema `https://`:** Aceita `http://...` (ou `file:///...` no `curl`!) sem erro — qualquer URL HTTP não-criptografada passa por `ark_tls_verify_ready` e baixa em texto puro! (Veja `ezsetup.sh:L2223` passando variável `$url` vinda de metadados remotos!)
    2. **Downgrade HTTPS -> HTTP via redirecionamento 301/302:** `curl -fsSL` (`-L`), `wget` e `uclient-fetch` (`uclient_http_redirect` em `uclient-fetch.c:L197`) seguem redirecionamentos de `https://` para `http://`! No `curl`, é obrigatório restringir `--proto '=https' --proto-redir '=https'`.
    3. **Injeção de opção CLI (`--` ausente):** Nenhum dos 3 clientes (`curl`, `wget`, `uclient-fetch`) usa `--` antes de `"$url"`; uma `$url` começando com `-` é interpretada como flag do cliente!
    4. **Fallthrough após falha TLS:** Se `curl` aborta por certificado inválido/MITM (códigos `35, 51, 58, 60, 77, 83, 90, 91`), o fluxo **continua** para `wget` (L3780) e `uclient-fetch` (L3783)! Em sistemas onde `/usr/bin/wget` é BusyBox compilado sem verificação de CA, esse fallthrough pode **anular** a proteção TLS do `curl`!
  - **Escrita não-atômica e validação de `$timeout`:** Baixa diretamente em `"$dest"` (arquivo parcial visível durante o download e risco se `$dest` for symlink em `/tmp`) em vez de gravar em `"$dest.tmp.$$"` + `mv -f`; não valida `$timeout` numérico.
- **Confronto com upstream:**
  - `curl` manual oficial (`--proto '=https' --proto-redir '=https'`): única forma de impedir downgrade de protocolo em redirects HTTP 3xx com `-L`.
  - `openwrt/uclient` (`master`, `uclient-fetch.c:L196-L202`): segue até 10 redirects via `uclient_http_redirect(cl)` sem bloquear downgrade `https -> http`.
  - `mirror/busybox` (`master`, `networking/wget.c:L129-L157`): verificação de certificado depende de `FEATURE_WGET_OPENSSL` / helper externo.
- **Sugestão (Nota C -> S):** Exigir prefixo `https://`, validar `$timeout` numérico, baixar para arquivo temporário com `mv -f` atômico, passar `--proto '=https' --proto-redir '=https' --` no `curl`, **não** fazer fallthrough quando `curl` falhar por erro TLS (ou usar o primeiro cliente disponível sem fallback para BusyBox `wget` inseguro).
  ```sh
  # Antes (L3767-L3788)
  ark_http_download_strict() {
  	local url dest timeout
  	url="$1"
  	dest="$2"
  	timeout="${3:-35}"
  	rm -f "$dest" 2>/dev/null || true
  	if ! ark_tls_verify_ready; then ... return 1; fi
  	if command -v curl >/dev/null 2>&1; then
  		curl -fsSL -m "$timeout" "$url" -o "$dest" 2>/dev/null && [ -s "$dest" ] && return 0
  	fi
  	if command -v wget >/dev/null 2>&1; then
  		wget -T "$timeout" -q -O "$dest" "$url" 2>/dev/null && [ -s "$dest" ] && return 0
  	fi
  	if command -v uclient-fetch >/dev/null 2>&1; then
  		uclient-fetch -T "$timeout" -q -O "$dest" "$url" 2>/dev/null && [ -s "$dest" ] && return 0
  	fi
  	rm -f "$dest" 2>/dev/null || true
  	return 1
  }

  # Depois
  ark_http_download_strict() {
  	local url dest timeout tmp_dest rc=1
  	url="$1"
  	dest="$2"
  	timeout="${3:-35}"
  	case "$url" in https://*) ;; *) echo "Erro de seguranca TLS: somente URLs https:// sao permitidas." >&2; return 1 ;; esac
  	case "$timeout" in ''|*[!0-9]*) timeout=35 ;; esac
  	[ -n "$dest" ] && [ ! -L "$dest" ] || return 1
  	if ! ark_tls_verify_ready; then
  		echo "Erro de seguranca TLS: certificado CA ausente ou relogio dessincronizado (sincronize NTP antes de baixar pacotes)." >&2
  		return 1
  	fi
  	tmp_dest="${dest}.tmp.$$"
  	rm -f "$tmp_dest" 2>/dev/null || true
  	if command -v curl >/dev/null 2>&1; then
  		curl -fsSL --proto '=https' --proto-redir '=https' -m "$timeout" -o "$tmp_dest" -- "$url" 2>/dev/null
  		rc=$?
  		[ "$rc" -eq 0 ] && [ -s "$tmp_dest" ] && mv -f "$tmp_dest" "$dest" && return 0
  		rm -f "$tmp_dest" 2>/dev/null || true
  		# Não fazer fallback para outro cliente em erro de TLS/certificado (35,51,58,60,77,83,90,91):
  		case "$rc" in 35|51|58|60|77|83|90|91) return 1 ;; esac
  	elif command -v uclient-fetch >/dev/null 2>&1; then
  		uclient-fetch -T "$timeout" -q -O "$tmp_dest" -- "$url" 2>/dev/null && [ -s "$tmp_dest" ] && mv -f "$tmp_dest" "$dest" && return 0
  	elif command -v wget >/dev/null 2>&1; then
  		wget -T "$timeout" -q -O "$tmp_dest" -- "$url" 2>/dev/null && [ -s "$tmp_dest" ] && mv -f "$tmp_dest" "$dest" && return 0
  	fi
  	rm -f "$tmp_dest" 2>/dev/null || true
  	return 1
  }
  ```
  *Impacto:* Fecha protocolo HTTP/file, SSL-stripping via redirect 302, injeção de opção CLI, fallback pós-erro TLS e escrita parcial.

---

### `ark_jool_instance_running()` (`root/usr/lib/ark/common.sh:L3791-L3796`) — Nota: S
- **O que faz e papel arquitetural:** Verifica de forma confiável se uma instância Jool NAT64 está efetivamente em execução (`Running`), contornando o comportamento do CLI upstream `jool` que retorna exit code `0` mesmo quando a instância está `Dead` (guardrail **AL-ARK-014**).
- **Contrato / forma correta de chamar:** `$1=inst` (default `ark_nat64`). Exige binário `jool`. Exit code `0` se instância ativa (`Running`), `1` se ausente, `Dead`, `Status unknown` ou sem `jool`.
- **Chamadores reais e ordem:** `modules/network_ipv6_mwan.sh:L1780`, `modules/doctor.sh:L1462,L1511` (todos passam `"ark_nat64"`).
- **Auditoria de engenharia (FOCO ESPECIAL — AL-ARK-014):**
  - *POSIX / Segurança / Performance:* Exemplar. Declara `local inst`, faz quoting estrito `"$inst"`, testa `command -v jool` antes de invocar, usa âncora completa `grep -Eq '^[[:space:]]*Running[[:space:]]*$'` evitando falsos positivos em mensagens de erro. Cumpre 100% o guardrail AL-ARK-014.
- **Confronto com upstream:** Validado em `NICMx/Jool` (`master`, `src/usr/argp/wargp/instance.c:L320-L357`): `handle_instance_status()` define `RUNNING_MSG = "Running\n"`, `DEAD_MSG = "Dead\n"`, `UNKNOWN_MSG = "Status unknown\n"`; quando `status == IHS_DEAD`, imprime `"Dead\n(Instance '...' does not exist.)\n"` e retorna `pr_result(&result)` com `result.error == 0` (exit code `0`)! A checagem de stdout `^[[:space:]]*Running[[:space:]]*$` é portanto indispensável e exata.
- **Sugestão:** Nenhuma (Nota S).

---

## Achados (parte3)

Resumo de severidades da fatia `common.sh` L1831–L3798 (**73/73 funções auditadas**): **8 P0**, **15 P1**, **10 P2** (total: **33 achados**).

| ID | Sev | Arquivo:Linhas | Resumo | Referência |
|---|---|---|---|---|
| `L1-P0-301` | **P0** | `root/usr/lib/ark/common.sh:L2064-L2096` | `ark_ipv6_prefix_hygiene` apaga `/tmp/odhcpd-piodir/*` antes de `odhcpd restart`, destruindo a memória de prefixos obsoletos e impedindo RAs de deprecação (`Valid/Preferred Lifetime = 0`) da RFC 9096 §3.5 | `openwrt/odhcpd` `src/router.c:L872-L905`, `src/statefiles.c:L220-L340`, RFC 9096 |
| `L1-P0-302` | **P0** | `root/usr/lib/ark/common.sh:L2380-L2399` | `ark_probe_path_mtu`: regex `^[[:space:]]*[12][[:space:]]` casa ` 1  *` (timeout) retornando MTU inflado em PMTU blackhole; ademais BusyBox `traceroute -F` usa `#ifdef IP_DONTFRAG` (inexistente no Linux), sendo no-op no OpenWrt stock | BusyBox `networking/traceroute.c:L1022-L1025,L1132,L1152-L1155`; Linux `v6.12` `include/uapi/linux/in.h:L108,L133-L137` |
| `L1-P0-303` | **P0** | `root/usr/lib/ark/common.sh:L2870,L2884,L2892` | `sync_adguard_ipv6` rebaixa permissão de `/etc/adguardhome/adguardhome.yaml` de `0600` (`adblock.sh:L1164`) para `0644` (expondo hashes bcrypt em `users:`) e deixa `${yaml}.bak_ipv6` world-readable permanente na flash | Linux `chmod(2)` (`man7.org`); `openwrt/packages` `openwrt-24.10` `adguardhome.init:L24`; `AdGuardHome` `options.go:L186-L190`; `adblock.sh:L1164,L1168,L1177` |
| `L1-P0-304` | **P0** | `root/usr/lib/ark/common.sh:L3116-L3126` | `zerotier_ram_compress` executa `tar -czf`/`tar -xzf` sem checar erro antes de `rm -f "$usr_lib" /usr/bin/zerotier-one`; chamado por `system.sh:L1710` mesmo sem ZeroTier ou sob `ENOSPC` em flash `<=16 MiB`, apaga `libstdc++.so.6.*` do sistema deixando symlinks quebrados | `root/usr/lib/ark/modules/system.sh:L1710`; `openwrt/packages` `net/zerotier/Makefile:L27` |
| `L1-P0-305` | **P0** | `root/usr/lib/ark/common.sh:L3480-L3503` | `ark_try_lock_dir`: (1) deadlock permanente sem TTL se o processo morrer antes de gravar `pid` (apesar do comentário L3440 mencionar `25s stale TTL`); (2) bug POSIX `$$` em subshell (`05-ark-pppoe-babyjumbo:L262,L293` grava PID do pai já encerrado -> roubo de lock ativo); (3) vulnerável a reutilização de PID, embora OpenWrt 19.07–25.12 tenha `BUSYBOX_DEFAULT_FLOCK=y` | POSIX.1-2017 `V3_chap02.html` (`$$`); Linux `flock(2)`; `openwrt/openwrt` `Config-defaults.in:L1538/1592/1598` |
| `L1-P0-306` | **P0** | `root/usr/lib/ark/common.sh:L3505-L3511` | `ark_mutation_lock_is_held`: subshells em background chamando `equipe-dashboard-control` (`network_ipv6_mwan.sh:L395`, `network.sh:L729,L1183`) herdam `ARK_MUTATION_LOCK_HELD=1`, pulam o lock enquanto o pai vive e mutam UCI sem lock após o pai sair; além disso, falha aberto se `ARK_MUTATION_LOCK_PID` estiver vazio | POSIX.1-2017 `V3_chap02.html` (herança de env em subshell `&`); Linux `flock(2)`; `equipe-dashboard-control:L271-L277`; `network_ipv6_mwan.sh:L395`; `network.sh:L729,L1183` |
| `L1-P0-307` | **P0** | `root/usr/lib/ark/common.sh:L3742-L3748` | `ark_wget_tls` degrada silenciosamente para `--no-check-certificate` quando falta CA/NTP e é chamado para baixar scripts instaladores e pacotes `.apk`/`.ipk` executáveis (`speedify.sh:L77,L86,L185`, `devices.sh:L1571`), criando vetor MITM -> RCE | `mirror/busybox` `networking/wget.c:L129-L157`; `openwrt/uclient` `uclient-fetch.c:L657,L705-L707` |
| `L1-P0-308` | **P0** | `root/usr/lib/ark/common.sh:L3767-L3788` | `ark_http_download_strict` não valida esquema `https://`, permite downgrade HTTPS->HTTP em redirect 301/302 (`curl -L`, `wget`, `uclient-fetch`), omite `--` antes de `$url` (option injection), faz fallthrough pós-erro TLS e grava diretamente em `$dest` (não atômico) | `openwrt/uclient` `uclient-fetch.c:L196-L202`; `curl` `--proto`/`--proto-redir` |
| `L1-P1-301` | **P1** | `root/usr/lib/ark/common.sh:L1839,2106,2182,2262,2294,2319,2414,2489,2517,2564,3288,3579,3616,3664,3687` | Padrão sistêmico `uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` expandido sem aspas (`$uci_cmd`) em 15 funções: quebra por word-splitting sempre que `ARK_ROOT` contiver espaços | POSIX.1-2017 Field Splitting |
| `L1-P1-302` | **P1** | `root/usr/lib/ark/common.sh:L1881,L1895` | `ark_sanitize_lan_ipv6`: prefixo WAN hardcoded `*feca:e2a2*` (inútil para outros ISPs); `/etc/init.d/odhcpd reload` dispara sem guarda `[ -z "$root_prefix" ]` vazando para o host em sandbox; sobrescreve `ra_*` (`ra_mininterval=20`/`60`) sem `saved_*` | `openwrt/odhcpd` `README.md:L102-L109`; RFC 4861 |
| `L1-P1-303` | **P1** | `root/usr/lib/ark/common.sh:L1959-L2062` | `ark_ipv6_prefix_hygiene`: em multi-PPPoE sobrescreve tabela 253 e em PPPoE ponto-a-ponto sem `via` deleta `proto ra` sem popular tabela 253; debounce `/tmp/ark-ipv6-hygiene.ts` sem lock (TOCTOU entre 3 hotplugs); O(N) forks `awk` sobre `ip -6 neigh` | Linux `v6.12` `net/ipv6/fib6_rules.c:L525-L531` |
| `L1-P1-304` | **P1** | `root/usr/lib/ark/common.sh:L2163-L2168` | `ark_dev_supports_mtu` executa `ip link set "$base_dev" mtu "$req_mtu"` + reversão em interface live mesmo quando `maxmtu` (`IFLA_MAX_MTU`) já confirmou suporte via `ip -d link show`, causando resets de anéis DMA e perda transitória de tráfego | Linux `v6.12` `net/core/rtnetlink.c:L1145`; `ag71xx_main.c:L39-L42`; `fec_main.c:L4525` |
| `L1-P1-305` | **P1** | `root/usr/lib/ark/common.sh:L2188-L2222` | `_ark_set_single_device_mtu` preserva apenas `macaddr` ao deletar seções `config device` duplicadas (descartando `ports`/`ipv6`/`igmp_snooping`/`txqueuelen`) e no ramo `is_swconfig` apaga todas as seções `eth0*` perdendo inclusive `macaddr` | `openwrt/netifd` `device.c:L446-L464`, `vlandev.c:L32-L37` |
| `L1-P1-306` | **P1** | `root/usr/lib/ark/common.sh:L2557-L2662` | `ark_ensure_phys_device_mac` não valida formato/unicast de `$target_mac`, apaga seção `device` checando só 4 opções (`mtu`/`ports`/`type`/`vid`), ignora `-EBUSY` em drivers sem `IFF_LIVE_ADDR_CHANGE` e cruza fallback `wan.macaddr`/`lan.macaddr` em `board.json` | Linux `v6.12` `net/ethernet/eth.c:L275-L284`, `net/core/rtnetlink.c:L1962-L1964`, `net/core/net-sysfs.c:L164` |
| `L1-P1-307` | **P1** | `root/usr/lib/ark/common.sh:L2674-L2687` | `cleanup_backup` invoca `sysupgrade -b` em `/tmp/ark-router-before-cleanup-*.tar.gz` sem `umask 077`/`chmod 600` (expondo `/etc/shadow` e chaves VPN/Wi-Fi em `/tmp`) e nunca poda backups antigos em tmpfs | `openwrt/openwrt` `openwrt-24.10` `sbin/sysupgrade:L50,L96-L99` |
| `L1-P1-308` | **P1** | `root/usr/lib/ark/common.sh:L2724-L2730` | `active_wan_networks` ignora `disabled=1`/`auto=0` e filtra apenas `dhcp\|pppoe\|static`, omitindo WANs 4G/5G (`qmi`/`mbim`/`ncm`/`wwan`/`3g`/`modemmanager`) e `dhcpv6` — quebrando SQM/Doctor/Starlink em WAN celular | `openwrt/openwrt` `netifd` protos WAN |
| `L1-P1-309` | **P1** | `root/usr/lib/ark/common.sh:L2872-L2882` | `sync_adguard_ipv6` usa `sed -i` (não atômico e com `\n` não portátil em `a`) que corrompe YAML quando `bootstrap_dns: []`/`fallback_dns: []` está em lista vazia inline, além de ignorar `ARK_ROOT` e o caminho padrão upstream `/etc/adguardhome.yaml` | `openwrt/packages` `openwrt-24.10` `net/adguardhome/files/adguardhome.init:L24`; `AdGuardHome` `options.go:L186-L190` |
| `L1-P1-310` | **P1** | `root/usr/lib/ark/common.sh:L3080-L3089` | `configure_uhttpd_listeners` desativa `uhttpd.main.rfc1918_filter=0` (removendo defesa anti-DNS-rebinding `-R`) e sobrescreve `listen_http`/`listen_https` customizados sem preservação em `saved_*` | `openwrt/openwrt` `openwrt-24.10` `uhttpd.config:L18-L21`, `uhttpd.init:L172` |
| `L1-P1-311` | **P1** | `root/usr/lib/ark/common.sh:L3166` | `get_active_online_wan_dev` faz `awk '/default/{print $5}'` que quebra em rotas PPPoE/ponto-a-ponto sem `via` (`$5="static"`), forçando fallback lento de múltiplos `ubus call`, e ignora WAN IPv6-only | `iproute2` / BusyBox `ip route show` |
| `L1-P1-312` | **P1** | `root/usr/lib/ark/common.sh:L3285-L3436` | `ark_sync_doh_proxy` define `dhcp.@dnsmasq[0].noresolv='1'` sem `saved_*` e em `disable` remove `127.0.0.1#5053/#5054` deixando `noresolv='1'` (risco de blackout DNS); além disso `bootstrap_dns` é apenas IPv4 (quebra WAN IPv6-only) | `openwrt/packages` `openwrt-24.10`/`25.12` `https-dns-proxy.init:L260-L325` e `etc/config/https-dns-proxy`; RFC 8484 |
| `L1-P1-313` | **P1** | `root/usr/lib/ark/common.sh:L3462` | `ark_is_readonly_action` classifica ações mutantes (`led-calibrate-curves`, `update-wan-led`, `update-led-alert`) como read-only sem lock, permitindo corrida com `set-led-*`, `init.d/ledd`, `ark-port-ledd`, `ark-rainbowd` e gravação de hotplugs em `/etc` | OpenWrt UCI (`openwrt.org/docs/guide-user/base-system/uci`); Linux `flock(2)`; `root/usr/lib/ark/led.sh:L145-L180`; `modules/system_hardware_leds.sh:L60-L66,L96-L97` |
| `L1-P1-314` | **P1** | `root/usr/lib/ark/common.sh:L3513-L3562` | `ark_acquire_mutation_lock` trunca `$lock_dir/pid` pela 2ª vez (janela vazia no check AL-ARK-021) e não encapsula traps (omitidos em `05-ark-pppoe-babyjumbo:L149-158`); `ark_release_mutation_lock` limpa `trap -` antes de invalidar caches e usa `rm -rf`; `ark_invalidate_caches` omite `ark-fp-cache.{ts,json}` (TTL 120s) e `ark-iw-info.cache` | POSIX.1-2017 `V3_chap02.html` (`trap`/subshells); Linux `flock(2)`; `equipe-dashboard-control:L29-L36,L195`; `05-ark-pppoe-babyjumbo:L149-L158` |
| `L1-P1-315` | **P1** | `root/usr/lib/ark/common.sh:L3613-L3710` | `ark_usteer_*`: (1) `ark_usteer_apply_defaults` grava `max_retries='3'` inexistente no upstream (correto: `max_retry_band`) e sobrescreve `local_mode='1'` sem `saved_*`; (2) `ark_usteer_configured_ssids` quebra em SSIDs com `'` causando dirty permanente; (3) `ark_usteer_ssids_dirty`/`sync_ssids` deixam SSID agora banda-única preso em `ssid_list` quando `exp_ssids` fica vazio (violação AL-ARK-004) | `openwrt/usteer` `master` `etc/init.d/usteer:L60-L90`, `ubus.c:L157`, `local_node.c:L808-L820`, `policy.c:L157-L162` |
| `L1-P2-301` | **P2** | `root/usr/lib/ark/common.sh:L1911-L1934` | `ark_ipv6_expand_prefix64`: regex `^[23][0-9a-f]*:` aceita endereços não-GUA de hexteto curto (ex.: `200::1`, fora de `2000::/3`) e não rejeita múltiplos `::` ou hextetos >4 hex | RFC 4861 / IANA `2000::/3` |
| `L1-P2-302` | **P2** | `root/usr/lib/ark/common.sh:L1937-L1951` | `ark_has_active_device_limits` ignora `ARK_ROOT` e dispara `3*N + 1` forks `uci` em vez de único `uci show \| awk` | `root/usr/lib/ark/modules/doctor.sh:L539` |
| `L1-P2-303` | **P2** | `root/usr/lib/ark/common.sh:L2322,L2348,L2361-L2362` | `ark_probe_path_mtu` vaza variável global `h`, faz escrita dupla não-atômica em `/tmp/ark-mtu-probed-$iface` sem validar `$iface`, e bypass de mock falha em hosts Linux com `/sys/class/net` | `root/usr/lib/ark/common.sh:L2315-L2409` |
| `L1-P2-304` | **P2** | `root/usr/lib/ark/common.sh:L2417,L2518` | `ark_get_min_wan_mtu` considera WANs `disabled=1`/`auto=0`; `ark_sync_lan_ipv6_ra_mtu` vaza checagem para `/etc/config/dhcp` do host sob `ARK_ROOT` e não pula modo AP/satélite | `openwrt/odhcpd` `src/config.c:L1586-L1599` |
| `L1-P2-305` | **P2** | `root/usr/lib/ark/common.sh:L2689-L2715` | `ark_run_limited` dispara `ark_kill_package_fetchers` globalmente mesmo em timeouts de `speedtest-go`/`speedify`, não valida `$seconds` numérico, e `ark_kill_package_fetchers` não cobre `opkg` nem exclui `$$` | `modules/devices.sh:L1772-L1773`; `modules/speedify.sh:L690-L691` |
| `L1-P2-306` | **P2** | `root/usr/lib/ark/common.sh:L2777-L2861` | Helpers de rede/DHCP: `sqm_device_for_network` sem fallback `ifname` (19.07); `find_dhcp_host` sem `toupper(wanted)`, quebra em `list mac` e tem SC2034; `sanitize_dhcp_hostnames` altera `.name` de `config domain`; `apply_lan_dhcp_dns` faz word-splitting em `dhcp_option` e retorna `1` com `$dns=""`; `same_managed_subnet` erra máscaras não-classful (`/22`/`/23`/`/25`...) sem `ubus` e aceita rede/broadcast | `openwrt/openwrt` `openwrt-24.10` `dnsmasq.init:L262,L347-L365`, `ipcalc.sh:L1-L30` |
| `L1-P2-307` | **P2** | `root/usr/lib/ark/common.sh:L2903-L3078` | Helpers firewall/bridge/swconfig: `grep -qx` sem `-F` em `firewall_zone_has_network` e `bridge_has_port`; regex não ancorada em `lan_bridge_section`; `swconfig_add_port_to_vlan` hardcoda `0t`; `swconfig_remove_port_from_vlan` não trata `${p}u`; `ark_board_switch_*` vaza `/etc/board.json` do host sob `ARK_ROOT`; `add_lan_port` faz `uci commit network` prematuro via `ark_ensure_phys_device_mac` | `openwrt/openwrt` `openwrt-24.10` `uci-defaults.sh:L138-L297`, `config_generate:L113-L150` |
| `L1-P2-308` | **P2** | `root/usr/lib/ark/common.sh:L2771,L3253-L3269` | `ark_has_ppe_offload` vaza `/tmp/sysinfo/*` do host sob `ARK_ROOT` e assume PPE em MT7621 mesmo em 19.07/21.02; `ark_has_qsdk_ecm` / `ark_qsdk_ecm_owns_offload` recorrem ao fallback amplo `ark_has_qca_wifi` mesmo se `qca_nss_ecm` não estiver carregado | `root/usr/lib/ark/common.sh:L2759-L2775,L3253-L3269` |
| `L1-P2-309` | **P2** | `root/usr/lib/ark/common.sh:L3468-L3474,L3564-L3571` | `ark_is_readonly_action` trata `profile`/`feature-dev-mode`/`feature-menu-policy`/`ksmbd-control` com `$sub=""` e `adblock-{black,white}list` sem `$2` como mutantes (adquirindo lock à toa) e lista `nlbwmon-action` inexistente em `equipe-dashboard-control`; `ark_restore_mutation_trap` usa exit `130` para `TERM` (`143`) e `HUP` (`129`) | `modules/ezsetup.sh:L2353,L2406,L2421`; `modules/storage_wol.sh:L445`; `modules/adblock.sh:L1597,L1611` |
| `L1-P2-310` | **P2** | `root/usr/lib/ark/common.sh:L3203-L3248,L3713-L3739` | `ark_tls_ca_available` retorna `0` com `.pem` isolado embora `uclient-fetch` só carregue `/etc/ssl/certs/*.crt`; piso `1704067200` (2024-01-01) em `ark_tls_verify_ready` está ~3 anos defasado frente a certificados 2026; `get_internet*_led_sysfs` ignoram `ARK_ROOT` | `openwrt/uclient` `uclient-fetch.c:L591-L600`; `openwrt/openwrt` `ca-certificates/Makefile:L51-L67`; Linux `v6.12` `leds-class-multicolor.rst:L28-L38` |

---

## Referências consultadas

Todas as URLs abaixo foram efetivamente abertas e verificadas durante esta auditoria:

1. **OpenWrt `odhcpd` (`master`):**
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/README.md` (`piodir`, `max_preferred_lifetime`, `max_valid_lifetime`, `ra_flags`, `ra_slaac`, `ra_default`, `ra_mininterval`, `ra_maxinterval`, `ra_mtu`)
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/config.c` (`L44-L45,L166-L185,L227,L310-L329,L1586-L1599`)
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/statefiles.c` (`L151-L340`, persistência de `pio.<ifname>` em `piodir`)
   - `https://raw.githubusercontent.com/openwrt/odhcpd/master/src/router.c` (`L530-L665,L850-L906`, deprecação RFC 9096 §3.5 com `valid=0`/`preferred=0`)
2. **OpenWrt `usteer` (`master`):**
   - `https://raw.githubusercontent.com/openwrt/usteer/master/openwrt/usteer/files/etc/init.d/usteer` (`L1-L120`, lista oficial de opções UCI incluindo `max_retry_band` e ausência de `max_retries`)
   - `https://raw.githubusercontent.com/openwrt/usteer/master/ubus.c` (`L157-L189`)
   - `https://raw.githubusercontent.com/openwrt/usteer/master/usteer.h` (`L165-L205`)
   - `https://raw.githubusercontent.com/openwrt/usteer/master/policy.c` (`L76-L86,L156-L207`, `usteer_snr_to_signal` tratando valores `< 0` como RSSI dBm)
   - `https://raw.githubusercontent.com/openwrt/usteer/master/local_node.c` (`L658-L668,L805-L845`, `rrm_nr_set` e `ssid_disabled = config.ssid_list`)
3. **OpenWrt `firewall4` (`master`):**
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` (`L433-L471`, `zone.mtu_fix`)
   - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-mssfix.uc` (`L1-L8`, `tcp option maxseg size set rt mtu`)
4. **OpenWrt `openwrt` (`openwrt-19.07`, `openwrt-23.05`, `openwrt-24.10`, `openwrt-25.12`):**
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/utils/busybox/Config-defaults.in` (`L1538`, `BUSYBOX_DEFAULT_FLOCK default y`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/utils/busybox/Config-defaults.in` (`L1592`, `BUSYBOX_DEFAULT_FLOCK default y`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/utils/busybox/Config-defaults.in` (`L1598`, `BUSYBOX_DEFAULT_FLOCK default y`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-23.05/package/base-files/files/bin/config_generate` (`L90-L155`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/config_generate` (`L10-L115`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/base-files/files/bin/config_generate` (`L10-L129`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh` (`L138-L297`, schema `board.json` switch/ports/roles)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/ipcalc.sh` (`L1-L30`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/sysupgrade` (`L47-L128`, `-b|--create-backup`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config` (`L1-L50`, `rfc1918_filter 1`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.init` (`L169-L175`, `-R`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` (`L164-L365`, `append_server`, `dhcp_option_add`, `dhcp_host_add`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/ca-certificates/Makefile` (`L51-L67`, `/etc/ssl/certs/ca-certificates.crt` e `/etc/ssl/cert.pem`)
   - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/target/linux/ath79/files/drivers/net/ethernet/atheros/ag71xx/ag71xx_main.c` (`L39-L42,L1466-L1471`)
   - `https://github.com/openwrt/openwrt/tree/openwrt-24.10/package/utils/busybox/patches` (ausência de patch para `traceroute` DF no Linux)
5. **OpenWrt `netifd` e `uclient` (`master`):**
   - `https://raw.githubusercontent.com/openwrt/netifd/master/device.c` (`L35-L42,L443-L464`)
   - `https://raw.githubusercontent.com/openwrt/netifd/master/vlandev.c` (`L21-L50`)
   - `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`L55-L61,L192-L202,L591-L609,L657,L705-L707,L710-L954`)
6. **OpenWrt `packages` (`openwrt-23.05`, `openwrt-24.10`, `openwrt-25.12`) e `sqm-scripts` (`master`):**
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-23.05/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/init.d/https-dns-proxy` (`L260-L348`)
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/https-dns-proxy/files/etc/config/https-dns-proxy`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/init.d/https-dns-proxy`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/https-dns-proxy/files/etc/config/https-dns-proxy`
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/adguardhome/files/adguardhome.init` (`L1-L45`)
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/zerotier/Makefile` (`L1-L40`)
   - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/sqm-scripts/Makefile` (`L1-L25`)
   - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/platform/openwrt/sqm-init` (`L1-L25`)
7. **Kernel Linux (`v6.12`):**
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/ipv6/fib6_rules.c` (`L520-L534`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/include/uapi/linux/in.h` (`L108,L133-L146`, `IP_MTU_DISCOVER`/`IP_PMTUDISC_DO`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/drivers/net/wireguard/device.c` (`L277-L282`, overhead 80 B)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/drivers/net/ethernet/freescale/fec_main.c` (`L4525`, `max_mtu`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/net-sysfs.c` (`L164`, apenas `address`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/rtnetlink.c` (`L1145-L1148,L1961-L1965`, `IFLA_MAX_MTU` e `IFLA_PERM_ADDRESS`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/core/dev.c` (`L9087-L9102`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/net/ethernet/eth.c` (`L275-L284`, `IFF_LIVE_ADDR_CHANGE` / `-EBUSY`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/networking/ip-sysctl.rst` (`L2276-L2292`, `accept_ra`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/leds/leds-class-multicolor.rst` (`L9-L40`, `multi_intensity` e `multi_index`)
   - `https://raw.githubusercontent.com/torvalds/linux/v6.12/Documentation/ABI/testing/sysfs-class-led-trigger-netdev` (`L1-L45`)
8. **BusyBox (`master`), Jool (`master`) e AdGuardHome (`master`):**
   - `https://raw.githubusercontent.com/mirror/busybox/master/networking/traceroute.c` (`L343-L353,L1017-L1029,L1129-L1245`)
   - `https://raw.githubusercontent.com/mirror/busybox/master/networking/wget.c` (`L127-L159`)
   - `https://raw.githubusercontent.com/NICMx/Jool/master/src/usr/argp/wargp/instance.c` (`L320-L357`)
   - `https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/internal/home/options.go` (`L186-L191`)
9. **RFCs, POSIX e Man Pages:**
   - `https://www.rfc-editor.org/rfc/rfc4638` (PPPoE Baby Jumbo MRU/MTU > 1492)
   - `https://www.rfc-editor.org/rfc/rfc4861` (IPv6 Neighbor Discovery / Router Advertisements)
   - `https://www.rfc-editor.org/rfc/rfc8484` (DNS Queries over HTTPS — DoH)
   - `https://www.rfc-editor.org/rfc/rfc9096` (Improving General Behavior of IPv6 CE Routers on Flash Renumbering — §3.5)
   - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html` (POSIX.1-2017 Shell Command Language — `$$` em subshells e Field Splitting)
   - `https://man7.org/linux/man-pages/man2/chmod.2.html` (Linux `chmod(2)` — permissões `0600` vs `0644`)
   - `https://man7.org/linux/man-pages/man2/flock.2.html` (Linux `flock(2)`)
   - `https://man7.org/linux/man-pages/man8/ethtool.8.html` (`ethtool -P`)
   - `https://openwrt.org/docs/guide-user/base-system/uci` (OpenWrt UCI — semântica de configuração e commits)
