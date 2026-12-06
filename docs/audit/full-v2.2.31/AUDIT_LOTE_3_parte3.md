# Auditoria Técnica ARK Router v2.2.31 — LOTE 3 (Parte 3: PPPoE Turbo, Topologia DSA, NetWatch, Init.d, Hotplug, PPP, odhcp6c, uci-defaults e mwan3.lua)

- **Escopo da Parte 3 (16 arquivos do Lote 3):**
  - `root/usr/lib/ark/pppoe-turbo.sh`
  - `root/usr/lib/ark/modules/port_topology.sh`
  - `root/usr/lib/ark/modules/netwatch.sh`
  - `root/etc/init.d/ark-pppoe-early`, `ark-netwatch`, `ark-autowan`, `equipe-traffic-history`, `ark-port-ledd`, `ark-rainbowd`
  - `root/etc/ppp/ip-up.d/99-ark-mtu`
  - `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo`, `15-ark-ipv6-hygiene`, `55-ark-upnp-resync`
  - `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene`
  - `root/etc/uci-defaults/99-ark-router-mwan3`
  - `root/usr/lib/lua/luci/controller/mwan3.lua`
- **Versão conferida:** `VERSION` = `2.2.31`, `Makefile` (`PKG_VERSION:=2.2.31`), `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`) — sem divergência.
- **Comandos de contagem executados:**
  - Shell (15 arquivos): `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' <arquivo>`
  - Lua (1 arquivo): `rg -n '^[[:space:]]*(local[[:space:]]+)?function[[:space:]]+[A-Za-z_][A-Za-z0-9_.:]*[[:space:]]*\(' root/usr/lib/lua/luci/controller/mwan3.lua`

| Arquivo | Tipo | Funções encontradas | Funções auditadas | Notas / Blocos |
|---|---|---:|---:|---|
| `root/usr/lib/ark/pppoe-turbo.sh` | Shell | 5 | 5/5 | — |
| `root/usr/lib/ark/modules/port_topology.sh` | Shell | 23 | 23/23 | — |
| `root/usr/lib/ark/modules/netwatch.sh` | Shell | 39 | 39/39 | + 5 helpers AWK inline cobertos nas fichas pai |
| `root/etc/init.d/ark-pppoe-early` | init.d | 3 | 3/3 | — |
| `root/etc/init.d/ark-netwatch` | init.d | 3 | 3/3 | — |
| `root/etc/init.d/ark-autowan` | init.d | 3 | 3/3 | — |
| `root/etc/init.d/equipe-traffic-history` | init.d | 1 | 1/1 | — |
| `root/etc/init.d/ark-port-ledd` | init.d | 3 | 3/3 | — |
| `root/etc/init.d/ark-rainbowd` | init.d | 2 | 2/2 | — |
| `root/etc/ppp/ip-up.d/99-ark-mtu` | ip-up.d | 0 | Script inteiro + 3 blocos | Sem funções shell |
| `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo` | hotplug | 2 | 2/2 + 5 blocos top-level | Funções + fluxo principal |
| `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene` | hotplug | 0 | Script inteiro + 3 blocos | Sem funções shell |
| `root/etc/hotplug.d/iface/55-ark-upnp-resync` | hotplug | 0 | Script inteiro + 3 blocos | Sem funções shell |
| `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene` | odhcp6c | 0 | Script inteiro + 1 bloco | Sem funções shell |
| `root/etc/uci-defaults/99-ark-router-mwan3` | uci-defaults | 0 | Script inteiro + 3 blocos | Sem funções shell |
| `root/usr/lib/lua/luci/controller/mwan3.lua` | Lua | 8 | 8/8 | Inclui 3 funções aninhadas |
| **Total Parte 3** | **16 arquivos** | **92** | **92/92 + 5 scripts sem função** | **100% coberto** |

---

## 1. `root/usr/lib/ark/pppoe-turbo.sh`

`Funções encontradas: 5 | Funções auditadas: 5/5`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/pppoe-turbo.sh`

### `_ark_pppoe_bras_vendor()` (`root/usr/lib/ark/pppoe-turbo.sh:L12-L41`) — Nota: S
- **O que faz e papel arquitetural:** Mapeia o OUI (primeiros 3 octetos do endereço MAC do Access Concentrator BRAS) para o nome do fabricante (`Huawei`, `Nokia`, `Juniper`, `Cisco`, `ZTE`, `MikroTik`, `Furukawa` ou `Generic`) exibido no X-Ray PPPoE.
- **Contrato / forma correta de chamar:** `$1` = endereço MAC (`aa:bb:cc:dd:ee:ff` ou maiúsculas); sem variáveis globais nem locks; escreve o nome do fabricante em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ark_pppoe_xray_json()` (`root/usr/lib/ark/pppoe-turbo.sh:L104`). Argumento compatível (`$ac_mac` lido de `/proc/net/pppoe`).
- **Auditoria de engenharia:** POSIX puro (`local`, quoting seguro, `printf | tr | cut`). Zero risco de injeção ou efeito colateral. Custo de 2 forks (`tr`, `cut`) em caminho sob demanda (RPC `pppoe-xray`), aceitável.
- **Confronto com upstream:** Formato do campo `Address` em `/proc/net/pppoe` confirmado em Linux `v6.12` `drivers/net/ppp/pppoe.c:L1042-L1043` (`seq_printf(seq, "%08X %pM %8s\n", ...)` — `%pM` sempre emite `xx:xx:xx:xx:xx:xx` com dois dígitos minúsculos separados por `:`) (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`).
- **Sugestão (se Nota < S):** N/A — implementação limpa e correta.

### `_ark_pppoe_sid_to_hex()` (`root/usr/lib/ark/pppoe-turbo.sh:L43-L63`) — Nota: D
- **O que faz e papel arquitetural:** Converte a coluna `Id` (hexadecimal de 8 dígitos em `/proc/net/pppoe`) para a representação canônica `0xXXXX` (network byte order / big-endian) do Session ID PPPoE (RFC 2516).
- **Contrato / forma correta de chamar:** `$1` = string hex crua de `/proc/net/pppoe` (ex. `00003412`); lê `ARK_ARCH` (override opcional para testes, fallback `uname -m`); emite `0xXXXX` em stdout e retorna `0`.
- **Chamadores reais e ordem:** `ark_pppoe_xray_json()` (`root/usr/lib/ark/pppoe-turbo.sh:L103`).
- **Auditoria de engenharia:** POSIX puro. **Defeito crítico (P0 — `L3-P0-304`):** A detecção de endianness (L48-L53) testa `uname -m` contra `mips*el*|mips*le*` antes de `mips*|powerpc*|ppc*) is_be=1`. No kernel Linux, `uname -m` **nunca** emite `mipsel` nem `mipsle`: para toda arquitetura MIPS 32-bit (tanto Big-Endian `ath79` quanto Little-Endian `ramips/mt7621`, `mt7628`, `mt7620`), `UTS_MACHINE` é literalmente `mips` (e `mips64` para 64-bit). Assim, em todos os roteadores OpenWrt `ramips/mt7621` (LE), `is_be` vira `1` por engano e o Session ID é emitido com os 2 bytes invertidos (`0x3412` em vez de `0x1234`).
- **Confronto com upstream:**
  - Linux `v6.12` `arch/mips/Makefile:L45,L49` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/mips/Makefile?h=v6.12`): define `UTS_MACHINE := mips` (32-bit) e `UTS_MACHINE := mips64` (64-bit) independentemente de `CONFIG_CPU_LITTLE_ENDIAN`.
  - Linux `v6.12` `drivers/net/ppp/pppoe.c:L1042-L1043` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`): `po->pppoe_pa.sid` (`__be16`, RFC 2516 Seção 4) é promovido a inteiro host e formatado com `%08X` — em CPUs little-endian os bytes ficam invertidos na coluna `Id` e exigem byte-swap.
  - RFC 2516 Seção 4 (`https://www.rfc-editor.org/rfc/rfc2516.txt`): `SESSION_ID` é campo de 16 bits em network byte order.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-304`): `uname -m` não distingue MIPS LE (`mt7621`) de MIPS BE (`ath79`).
  - Antes (`root/usr/lib/ark/pppoe-turbo.sh:L48-L53`):
    ```sh
    arch="${ARK_ARCH:-$(uname -m 2>/dev/null || printf 'aarch64')}"
    case "$arch" in
    	mips*el*|mips*le*) is_be=0 ;;
    	mips*|powerpc*|ppc*) is_be=1 ;;
    	*) is_be=0 ;;
    esac
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ARCH:-}" ]; then
    	case "$ARK_ARCH" in
    		mips*el*|mips*le*) is_be=0 ;;
    		mips*|powerpc*|ppc*) is_be=1 ;;
    		*) is_be=0 ;;
    	esac
    elif [ -r /bin/sh ] && command -v hexdump >/dev/null 2>&1; then
    	# Byte 5 do cabecalho ELF (EI_DATA): 01=LSB (LE), 02=MSB (BE)
    	[ "$(dd if=/bin/sh bs=1 skip=5 count=1 2>/dev/null | hexdump -ve '1/1 "%02x"')" = "02" ] && is_be=1
    elif [ -r /etc/openwrt_release ]; then
    	case "$(sed -n "s/^DISTRIB_ARCH=['\"]*\\([^'\"]*\\).*/\\1/p" /etc/openwrt_release 2>/dev/null)" in
    		mips_*|mips64_*|powerpc*) is_be=1 ;;
    	esac
    fi
    ```
  - Impacto: Corrige a inversão de Session ID em 100% dos roteadores `ramips/mt7621` e demais MIPS LE sem custo perceptível de CPU/RAM.

### `ark_pppoe_xray_json()` (`root/usr/lib/ark/pppoe-turbo.sh:L65-L179`) — Nota: B
- **O que faz e papel arquitetural:** Coleta telemetria completa de uma sessão PPPoE (`/proc/net/pppoe`, `ubus network.interface.<iface>`, prefixo IPv6, MTU kernel/sondado/curado, presença do ledger PADT) e emite um objeto JSON consolidado para a UI.
- **Contrato / forma correta de chamar:** `$1` = nome lógico da interface UCI (default `wan`, sanitizado por `^[A-Za-z0-9_.-]+$`). Lê `ARK_ROOT`, `ARK_PPPOE_XRAY_IPV4`, `ARK_PPPOE_XRAY_IPV6`. Requer `common.sh` (para `ark_classify_ipv4_scope`, `json_escape`; carregado no topo L8-L10). Read-only (sem lock).
- **Chamadores reais e ordem:** `handle_network()` ramo `pppoe-xray` em `root/usr/lib/ark/modules/network.sh:L2637` (despachado por `equipe-dashboard-control:L294`).
- **Auditoria de engenharia:**
  - POSIX: **Defeito (`L3-P2-302`):** (1) L73 declara `local ... raw_sid ac_mac proc_dev` sem inicializar (`=""`). Sob `set -u`, se `/proc/net/pppoe` não existir ou estiver vazio, L169 `"$(json_escape "$ac_mac")"` aborta com `parameter not set`; (2) L68 `local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` sofre word-splitting em `$uci_cmd` (L79-L81, L140) se `ARK_ROOT` contiver espaços (como no ambiente macOS do projeto).
  - Segurança: `$iface` é sanitizado contra caracteres fora de `[A-Za-z0-9_.-]`; todos os campos string passam por `json_escape`; todos os numéricos passam por validação `*[!0-9]*`.
  - Herda o defeito `L3-P0-304` em L103 (`_ark_pppoe_sid_to_hex`).
- **Confronto com upstream:** Em Linux `v6.12` `drivers/net/ppp/pppoe.c:L1040-L1043` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`), a 3ª coluna (`Device`) de `/proc/net/pppoe` é sempre `po->pppoe_pa.dev` (a interface subjacente Ethernet/VLAN, ex. `eth1` ou `eth1.100`, nunca `pppoe-wan`); a lógica da L89 (`$3 == pd || (wd != "" && $3 == wd) || (wi != "" && $3 == wi)`) encontra a linha via `wan_dev`/`wan_ifn`. Em `openwrt-24.10` `ppp.sh:L123` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`), `pppname` default é `pppoe-<config>`, mas se o usuário configurar `option pppname` customizado no UCI, `ppp_dev="pppoe-${iface}"` (L82) não encontrará `/sys/class/net/$ppp_dev` (deveria consultar `@.l3_device` do `ubus` primeiro).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-302`): `ac_mac` não inicializada sob `set -u`, word-splitting em `$uci_cmd` quando `ARK_ROOT` tem espaços, e ausência de fallback para `l3_device` do `ubus`.
  - Antes (`root/usr/lib/ark/pppoe-turbo.sh:L68-L82`):
    ```sh
    local uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    ...
    local wan_dev wan_ifn wan_proto ppp_dev proc_file row raw_sid ac_mac proc_dev
    ...
    wan_proto="$($uci_cmd get "network.${iface}.proto" 2>/dev/null || true)"
    ```
  - Depois:
    ```sh
    _xray_uci_get() {
    	if [ -n "$root_prefix" ]; then
    		uci -q -c "$root_prefix/etc/config" get "$1" 2>/dev/null || true
    	else
    		uci -q get "$1" 2>/dev/null || true
    	fi
    }
    local wan_dev="" wan_ifn="" wan_proto="" ppp_dev="" proc_file="" row="" raw_sid="" ac_mac="" proc_dev=""
    ...
    wan_proto="$(_xray_uci_get "network.${iface}.proto")"
    ```
  - Impacto: Evita quebra sob `set -u` e em testes com caminhos contendo espaços; sem custo adicional de RAM/CPU.

### `ark_pppoe_passive_mtu_heal()` (`root/usr/lib/ark/pppoe-turbo.sh:L181-L294`) — Nota: C
- **O que faz e papel arquitetural:** Monitora contadores SNMP/netstat do kernel quando `pppoe-<iface>` opera com MTU > 1492 (Baby Jumbo RFC 4638) e, diante de sinais de falha de PMTUD ou retransmissões elevadas, dispara `ark_probe_path_mtu` e reduz dinamicamente o MTU da interface PPPoE sem derrubar a sessão.
- **Contrato / forma correta de chamar:** `$1` = nome lógico da interface (default `wan`). Lê `ARK_ROOT`, `ARK_NETWATCH_NOW_EPOCH`. Requer `common.sh` (para `ark_probe_path_mtu`, `ark_sync_lan_ipv6_ra_mtu`). Escreve estado em `/tmp/ark-pmtud-passive-<iface>.{state,ts}` e `/tmp/ark-pmtud-healed-<iface>` / `/tmp/ark-mtu-probed-<iface>`. Sem lock explícito.
- **Chamadores reais e ordem:** `netwatch_collect_tick()` (`root/usr/lib/ark/modules/netwatch.sh:L1523`, a cada 15s) e `ark-netwatchd.uc:L1506` (via subshell a cada 15s quando `pppoe-*`).
- **Auditoria de engenharia:**
  - POSIX: Limpo (`local`, validação numérica `*[!0-9]*`, `IFS='|' read`).
  - Segurança: `$iface` não é validado antes de compor caminhos `/tmp/ark-pmtud-passive-${iface}.state` (se chamado diretamente por CLI/terceiro com `../`, risco de path traversal; os chamadores atuais passam `wan_iface` já validado). Arquivos em `/tmp` são escritos diretamente sem `mktemp`/`mv` atômico.
  - **Defeito arquitetural sério (P1 — `L3-P1-301`):** A heurística de gatilho (L193-L267) lê `/proc/net/netstat` (`TcpExt: TCPMTUPFail`) e `/proc/net/snmp` (`Ip: FragFails`, `Tcp: OutSegs`, `Tcp: RetransSegs`). Em um roteador Linux:
    1. `TCP_MIB_OUTSEGS` / `TCP_MIB_RETRANSSEGS` (`net/ipv4/tcp_output.c:L3395`) e `LINUX_MIB_TCPMTUPFAIL` (`net/ipv4/tcp_input.c:L2797`) contabilizam **exclusivamente sockets TCP locais terminados no próprio roteador** (SSH, LuCI/uhttpd, DNS local), **nunca** fluxos TCP encaminhados dos clientes LAN para a internet! Além disso, `TCPMTUPFail` só ocorre se `net.ipv4.tcp_mtu_probing` > 0 (RFC 4821 PLPMTUD, desativado por padrão = 0 no kernel).
    2. `IPSTATS_MIB_FRAGFAILS` (`net/ipv4/ip_output.c:L590`) só incrementa quando um pacote com bit DF excede o MTU **da interface local de saída** (`pppoe-wan`, que está em 1500!). Como os clientes LAN enviam quadros ≤ 1500B, eles cabem perfeitamente na `pppoe-wan` (1500B) e só são descartados silenciosamente **a montante no BRAS/LNS da operadora** — portanto `FragFails` no roteador permanece `0` durante um buraco negro RFC 4638 real!
    3. Em sentido oposto, se o administrador abrir o LuCI por Wi-Fi ruidoso e o `uhttpd` sofrer ≥ 5% de retransmissões (`d_out >= 40` e `d_ret * 20 >= d_out`, L265), a função dispara falsamente `ark_probe_path_mtu` (e se a WAN tiver perda momentânea, pode rebaixar indevidamente o MTU).
  - Cooldown de 300s (L274) protege contra tempestade de sondas.
- **Confronto com upstream:**
  - Linux `v6.12` `net/ipv4/ip_output.c:L587-L594` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/ip_output.c?h=v6.12`): `IPSTATS_MIB_FRAGFAILS` só incrementa quando `!skb->ignore_df` falha na fragmentação local.
  - Linux `v6.12` `net/ipv4/tcp_output.c:L3393-L3395` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_output.c?h=v6.12`) e `net/ipv4/tcp_input.c:L2792-L2798` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_input.c?h=v6.12`): `TCP_MIB_RETRANSSEGS` e `LINUX_MIB_TCPMTUPFAIL` pertencem exclusivamente à pilha TCP local (`struct sock *sk`), inexistentes no forwarding IP (`ip_forward`).
  - RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): um buraco negro de Baby Jumbo ocorre quando o BRAS negocia `PPP-Max-Payload=1500` no LCP mas o LNS/transporte a montante limita em 1492B e descarta pacotes DF=1 sem emitir ICMP Type 3 Code 4 (ou o firewall descarta).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-301`): Contadores TCP/IP locais não observam tráfego encaminhado LAN->WAN e geram falso positivo via LuCI/Wi-Fi.
  - Antes (`root/usr/lib/ark/pppoe-turbo.sh:L262-L268`):
    ```sh
    local trigger=0
    if [ "$d_mtup" -gt 0 ] || [ "$d_frag" -gt 0 ]; then
    	trigger=1
    elif [ "$d_out" -ge 40 ] && [ $((d_ret * 20)) -ge "$d_out" ]; then
    	trigger=1
    fi
    [ "$trigger" = "1" ] || return 0
    ```
  - Depois: Substituir a dependência exclusiva de `/proc/net/snmp` por uma sonda periódica leve de 1 pacote DF=1 de 1500B (cooldown ≥ 300s após `ifup` e a cada 15 min, ou acionada por queda de fluxos encaminhados / contador `icmp_frag_needed` em `nft` se disponível) combinada com sanitização de `$iface`:
    ```sh
    case "$iface" in ''|*[!A-Za-z0-9_.-]*) return 0 ;; esac
    # Cooldown de 300s e verificacao ativa leve DF=1500 no caminho real PPPoE em vez de depender apenas de TCP local
    local trigger=0
    if [ "$d_mtup" -gt 0 ] || [ "$d_frag" -gt 0 ]; then
    	trigger=1
    elif [ "$last_ts" = "0" ] || [ $((now - last_ts)) -ge 900 ]; then
    	trigger=1
    fi
    ```
  - Impacto: Detecta buracos negros reais de tráfego encaminhado LAN->WAN em Baby Jumbo RFC 4638 e elimina falsos gatilhos por retransmissão TCP na LAN/Wi-Fi do LuCI; custo de 1 sonda a cada 15 min (~desprezível).

### `ark_pppoe_classify_log()` (`root/usr/lib/ark/pppoe-turbo.sh:L296-L336`) — Nota: S
- **O que faz e papel arquitetural:** Analisa logs do `pppd`/`netifd` (passados em `$1` ou stdin) do evento mais recente ao mais antigo e devolve `CODIGO|Descrição` (`PADO_TIMEOUT`, `AUTH_FAILED`, `LCP_ECHO_TIMEOUT`, `PEER_TERMINATED`, `SESSION_UP` ou `UNKNOWN`).
- **Contrato / forma correta de chamar:** `$1` opcional (texto de log) ou leitura via stdin. Sem globais/locks. Saída `CODIGO|mensagem\n` em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_network()` em `root/usr/lib/ark/modules/network.sh:L2726` (`printf '%s\n' "$out" | ark_pppoe_classify_log`).
- **Auditoria de engenharia:** POSIX puro (`awk` compatível com BusyBox `awk`), leitura reversa (`for (i = NR; i >= 1; i--)`) garantindo prioridade ao evento mais recente, fallback limpo para entrada vazia. Sem riscos de segurança.
- **Confronto com upstream:** As strings correspondem às mensagens reais do `pppd` / plugin `pppoe.so` (`openwrt-24.10` `package/network/services/ppp` / `ppp-project/ppp` `pppd/plugins/pppoe/discovery.c`, `pppd/lcp.c`, `pppd/auth.c`).
- **Sugestão (se Nota < S):** N/A — exemplar.

---

## 2. `root/usr/lib/ark/modules/port_topology.sh`

`Funções encontradas: 23 | Funções auditadas: 23/23`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/port_topology.sh`

### `_ark_pt_board_file()` (`root/usr/lib/ark/modules/port_topology.sh:L12-L19`) — Nota: S
- **O que faz e papel arquitetural:** Resolve o caminho do `/etc/board.json` respeitando o prefixo de sandbox `ARK_ROOT`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; imprime o caminho existente em stdout (ou vazio) e retorna `0`.
- **Chamadores reais e ordem:** `ark_port_is_dsa_conduit` (`L183`), `ark_port_native_wan_dev` (`L329`), `ark_port_discover_all` (`L448`, `L484`).
- **Auditoria de engenharia:** POSIX puro, quoting seguro, sem forks. Só faz fallback para `/etc/board.json` do host se `ARK_ROOT` estiver vazio (bom isolamento de testes).
- **Confronto com upstream:** `/etc/board.json` é gerado no primeiro boot por `/bin/board_detect` (`openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh`, `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh`).
- **Sugestão (se Nota < S):** N/A.

### `_ark_pt_sys_net_dir()` (`root/usr/lib/ark/modules/port_topology.sh:L21-L27`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o diretório `sysfs` de interfaces de rede (`${ARK_ROOT}/sys/class/net` ou `/sys/class/net`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; imprime caminho em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_is_dsa_conduit` (`L157`), `ark_port_is_physical_candidate` (`L256`), `ark_port_detect_bus` (`L277`), `ark_port_native_wan_dev` (`L343`), `ark_port_owner_wan` (`L402`), `ark_port_discover_all` (`L445`), `_ark_pt_read_port_telemetry` (`L589`), `ark_port_emit_hardware_json` (`L676`).
- **Auditoria de engenharia:** POSIX puro, zero forks, seguro.
- **Confronto com upstream:** Interface padrão `sysfs` do kernel Linux (`net/core/net-sysfs.c`, `v6.12`).
- **Sugestão (se Nota < S):** N/A.

### `_ark_pt_strip_vlan()` (`root/usr/lib/ark/modules/port_topology.sh:L29-L35`) — Nota: S
- **O que faz e papel arquitetural:** Remove sufixo `.VID` (ex.: `eth1.100` -> `eth1`) usando expansão POSIX pura sem forks.
- **Contrato / forma correta de chamar:** `$1` = nome de interface; imprime nome base em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_is_dsa_conduit` (`L181`), `ark_port_native_wan_dev` (`L332`, `L340`), `ark_port_owner_wan` (`L374`), `ark_port_discover_all` (`L487`).
- **Auditoria de engenharia:** POSIX puro (`${dev%%.*}`), zero forks, seguro. Observação: remove tudo após o primeiro ponto (adequado para interfaces Linux `dev.vid` e `dev.svid.cvid`).
- **Confronto com upstream:** Nomenclatura padrão `8021q` do `netifd` / `ip link add type vlan` no OpenWrt.
- **Sugestão (se Nota < S):** N/A.

### `_ark_pt_resolve_base_phys()` (`root/usr/lib/ark/modules/port_topology.sh:L37-L60`) — Nota: A
- **O que faz e papel arquitetural:** Resolve a porta física pai de um dispositivo VLAN (`type '8021q'` no UCI `network`, ex.: `wan.600` -> `wan` ou dispositivo customizado via `option ifname`), mantendo intacto em `swconfig`.
- **Contrato / forma correta de chamar:** `$1` = nome do dispositivo; requer `common.sh` (`is_swconfig`). Imprime nome físico base em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_owner_wan` (`L401`), `ark_port_discover_all` (`L511`).
- **Auditoria de engenharia:** POSIX puro (`local`, quoting seguro). Em sistemas com muitas seções `device` no UCI, executa 2–3 forks de `uci get` por seção `device` no loop (L43-L53) apenas quando `$dev_name` contém `.`. Só verifica `type='8021q'` (não verifica `type='8021ad'` para QinQ).
- **Confronto com upstream:** Seções UCI `config device` com `option type '8021q'` e `option ifname` (ou `option name`) são padrão do `netifd` OpenWrt 21.02–25.12 (`openwrt.org/docs/guide-user/network/dsa/dsa-mini-tutorial`).
- **Sugestão (se Nota < S):** Aceitar também `8021ad` em L46 (`[ "$d_type" = "8021q" ] || [ "$d_type" = "8021ad" ]`) para ambientes QinQ. Impacto: compatibilidade extra sem custo de CPU.

### `ark_port_format_max_speed_label()` (`root/usr/lib/ark/modules/port_topology.sh:L62-L86`) — Nota: S
- **O que faz e papel arquitetural:** Converte velocidade numérica em Mbps para rótulo legível (`100G`, `40G`, `25G`, `10G`, `5G`, `2.5G`, `1G`, `100M`, `10M`).
- **Contrato / forma correta de chamar:** `$1` = velocidade em Mbps (default `1000`); imprime rótulo em stdout, exit `0`.
- **Chamadores reais e ordem:** `_ark_pt_read_port_telemetry` (`L661`).
- **Auditoria de engenharia:** POSIX puro, sanitização `*[!0-9]*`, zero forks, ordem decrescente correta.
- **Confronto com upstream:** Padrões IEEE 802.3 (`10M` a `100G`, incluindo NBASE-T 2.5G/5G IEEE 802.3bz).
- **Sugestão (se Nota < S):** N/A.

### `ark_port_sanitize_speed_mbps()` (`root/usr/lib/ark/modules/port_topology.sh:L88-L98`) — Nota: S
- **O que faz e papel arquitetural:** Sanitiza leitura bruta de `/sys/class/net/<dev>/speed`, descartando valores inválidos (`-1`, `65535` não — espera: `65535` passa, veja nota abaixo! — e strings não numéricas) fora de `10..400000`.
- **Contrato / forma correta de chamar:** `$1` = leitura bruta de velocidade; imprime inteiro `0` ou `10..400000`, exit `0`.
- **Chamadores reais e ordem:** `ark_port_parse_max_speed_mbps` (`L104`), `_ark_pt_read_port_telemetry` (`L640`).
- **Auditoria de engenharia:** POSIX puro, zero forks. Observação menor: alguns drivers antigos sem link devolvem `65535` (`SPEED_UNKNOWN` truncado para `u16`), embora no Linux `v6.6`/`v6.12` `net-sysfs.c` emita `-1` (`(s32)SPEED_UNKNOWN`), corretamente filtrado por `*[!0-9]*`.
- **Confronto com upstream:** Linux `v6.12` `include/uapi/linux/ethtool.h` (`SPEED_UNKNOWN = -1`) e `net/core/net-sysfs.c` (`speed_show`).
- **Sugestão (se Nota < S):** N/A (Nota S; opcionalmente rejeitar `65535` para drivers legacy 19.07).

### `ark_port_parse_max_speed_mbps()` (`root/usr/lib/ark/modules/port_topology.sh:L100-L135`) — Nota: C
- **O que faz e papel arquitetural:** Determina a capacidade máxima nominal (Mbps) de uma porta física combinando `active_raw`, saída JSON de `ubus call network.device status`, saída de `ethtool` e string `swconfig`.
- **Contrato / forma correta de chamar:** `$1` = `dev` (não utilizado no corpo), `$2` = `active_raw`, `$3` = `ubus_json`, `$4` = `ethtool_out`, `$5` = `sw_link`. Imprime `max_mbps` (default `1000`) em stdout, exit `0`.
- **Chamadores reais e ordem:** `_ark_pt_read_port_telemetry` (`L660`). Argumentos na ordem correta.
- **Auditoria de engenharia:**
  - POSIX: Limpo (`awk` padrão, `case` em ordem decrescente evitando que `10000base` case `1000base`).
  - **Defeito real (P1 — `L3-P1-302`):** Embora L107-L114 filtre cuidadosamente `ethtool_out` para extrair apenas `Supported link modes:` e `Advertised link modes:` (excluindo `Link partner advertised link modes:`), L115 concatena o `$ubus_json` **inteiro sem filtro** em `combined="${ubus_json} ${modes_block} ${sw_link}"`. O JSON de `ubus call network.device status` emitido pelo `netifd` contém **três** arrays: `"link-advertising"`, `"link-partner-advertising"` e `"link-supported"`. Consequentemente, sempre que uma porta física **1G** do roteador estiver conectada a uma ONT, switch ou PC **2.5G / 5G / 10G**, o array `"link-partner-advertising"` conterá `"2500baseT-F"` (ou `"10000baseT-F"`), o `case` em L118-L128 casará `*2500base*` (retornando `2500` em vez de `1000`) e `_ark_pt_read_port_telemetry:L664` marcará falsamente `link_degraded: true` em um link 1 Gbps perfeitamente saudável!
- **Confronto com upstream:** `openwrt/netifd` `system-linux.c:L3887-L3897` (`https://raw.githubusercontent.com/openwrt/netifd/master/system-linux.c`): `system_if_dump_link()` serializa explicitamente `"link-advertising"`, `"link-partner-advertising"` e `"link-supported"` no retorno de `ubus call network.device status`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-302`): `"link-partner-advertising"` dentro de `$ubus_json` contamina a detecção da capacidade máxima da porta local.
  - Antes (`root/usr/lib/ark/modules/port_topology.sh:L115`):
    ```sh
    combined="${ubus_json} ${modes_block} ${sw_link}"
    ```
  - Depois:
    ```sh
    local ubus_modes=""
    if [ -n "$ubus_json" ] && command -v jsonfilter >/dev/null 2>&1; then
    	ubus_modes="$(printf '%s' "$ubus_json" | jsonfilter -e '@["link-supported"][*]' -e '@["link-advertising"][*]' 2>/dev/null | tr '\n' ' ')"
    fi
    combined="${ubus_modes} ${modes_block} ${sw_link}"
    ```
  - Impacto: Elimina 100% dos falsos alertas de "link degradado" em portas 1G conectadas a equipamentos 2.5G/10G; adiciona apenas 1 chamada rápida a `jsonfilter` (binário C) já presente em todo OpenWrt.

### `_ark_pt_bridge_ports()` (`root/usr/lib/ark/modules/port_topology.sh:L137-L144`) — Nota: A
- **O que faz e papel arquitetural:** Lista as portas configuradas na bridge LAN (`network.<br>.ports` DSA e `network.lan.ifname` legado).
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`lan_bridge_section`). Imprime portas separadas por espaço/quebra de linha em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_is_dsa_conduit` (`L179`), `ark_port_is_8021q_subdev` (`L204`), `ark_port_is_physical_candidate` (`L255`), `ark_port_discover_all` (`L497`).
- **Auditoria de engenharia:** POSIX puro. Observação menor: é chamado múltiplas vezes durante `ark_port_discover_all` (1x por candidato em `ark_port_is_physical_candidate` + `ark_port_is_8021q_subdev` + `ark_port_is_dsa_conduit`), gerando ~3x `uci get` por porta (impacto pequeno em roteadores com 4–8 portas, mas cacheável em variável de módulo).
- **Confronto com upstream:** OpenWrt 21.02–25.12 usa `config device` `name='br-lan'` + `list ports`; OpenWrt 19.07 usa `network.lan.ifname`.
- **Sugestão (se Nota < S):** Aceitar um parâmetro opcional ou cachear na chamada de `ark_port_discover_all` para reduzir ~15 forks de `uci` por coleta de telemetria.

### `_ark_pt_list_contains()` (`root/usr/lib/ark/modules/port_topology.sh:L146-L152`) — Nota: S
- **O que faz e papel arquitetural:** Verifica pertinência exata de um token (`$2`) em uma lista separada por espaços (`$1`).
- **Contrato / forma correta de chamar:** `$1` = lista separada por whitespace, `$2` = item exato. Retorna `0` se encontrado, `1` caso contrário.
- **Chamadores reais e ordem:** `ark_port_is_dsa_conduit` (`L180`, `L188`), `ark_port_is_8021q_subdev` (`L205`), `ark_port_is_physical_candidate` (`L266`).
- **Auditoria de engenharia:** POSIX puro, sem forks. Atenção implícita: depende de `IFS` padrão (whitespace); se um chamador alterar `IFS` globalmente, `for item in $haystack` mudaria de delimitador (todos os chamadores atuais usam `IFS` padrão).
- **Confronto com upstream:** Idioma POSIX `/bin/sh` padrão.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_is_dsa_conduit()` (`root/usr/lib/ark/modules/port_topology.sh:L154-L194`) — Nota: A
- **O que faz e papel arquitetural:** Identifica se uma interface (ex.: `eth0` em SoCs MediaTek Filogic/MT7621) é o conduit (master CPU) de um switch DSA, para excluí-la da lista de portas físicas externas manipuláveis pelo usuário.
- **Contrato / forma correta de chamar:** `$1` = nome da interface; lê `ARK_ROOT` (via `_ark_pt_sys_net_dir`/`_ark_pt_board_file`). Retorna `0` se for DSA conduit, `1` caso contrário.
- **Chamadores reais e ordem:** `ark_port_is_physical_candidate` (`L251`), `ark_port_native_wan_dev` (`L345`), `root/usr/lib/ark/modules/network.sh:L823`.
- **Auditoria de engenharia:** POSIX puro, boa lógica de fallback para sandbox e `board.json` (protege contra falso positivo quando `eth0` é porta LAN/WAN real em x86/mini-PC). **Observação (`L3-P2-303`):** L168 testa `[ -d "${parent_dir}/dsa" ]` sobre a porta de usuário (`lan1`), onde o diretório sysfs `dsa/` **nunca** existe no kernel Linux — o grupo sysfs `dsa/` (`dsa/tagging`) é criado na interface **conduit** (`${net_dir}/${dev}/dsa`), não na porta de usuário! Funciona hoje porque a condição usa `|| [ -n "$sw_id" ]` (`phys_switch_id` existe nas portas de usuário) e o fallback `lan[0-9]*|wan|port[0-9]*` (L172), mas verificar `[ -d "${net_dir}/${dev}/dsa" ]` direto no início da função detectaria o conduit em O(1) mesmo antes de varrer `/*/lower_*`.
- **Confronto com upstream:**
  - Linux `v6.12` `net/dsa/user.c:L2787` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/dsa/user.c?h=v6.12`): `netdev_upper_dev_link(conduit, user_dev, NULL)` cria o symlink `lower_<conduit>` dentro de `/sys/class/net/<user_dev>/` (confirmando o glob `/*/lower_${dev}` de L160).
  - Linux `v6.12` `net/dsa/conduit.c:L401` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/dsa/conduit.c?h=v6.12`) e `Documentation/networking/dsa/dsa.rst:L152` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/dsa/dsa.rst?h=v6.12`): `sysfs_create_group(&dev->dev.kobj, &dsa_group)` cria `/sys/class/net/<conduit>/dsa/tagging` no **conduit**, não na porta de usuário.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-303`): Teste `[ -d "${parent_dir}/dsa" ]` no alvo errado.
  - Antes (`root/usr/lib/ark/modules/port_topology.sh:L158-L170`):
    ```sh
    net_dir="$(_ark_pt_sys_net_dir)"

    # Canonical kernel DSA indicator...
    for match in "${net_dir}"/*/lower_"${dev}"; do
    ...
    	if [ -d "${parent_dir}/dsa" ] || [ -n "$sw_id" ]; then
    		return 0
    	fi
    ```
  - Depois:
    ```sh
    net_dir="$(_ark_pt_sys_net_dir)"
    # Diretorio sysfs dsa/ (dsa/tagging) e criado diretamente no conduit (net/dsa/conduit.c:401)
    [ -d "${net_dir}/${dev}/dsa" ] && return 0

    for match in "${net_dir}"/*/lower_"${dev}"; do
    ...
    	if [ -n "$sw_id" ]; then
    		return 0
    	fi
    ```
  - Impacto: Fast-path O(1) em kernel 5.17+ (6.6/6.12) sem varrer todos os diretórios `/sys/class/net/*/lower_*`.

### `ark_port_is_8021q_subdev()` (`root/usr/lib/ark/modules/port_topology.sh:L196-L233`) — Nota: S
- **O que faz e papel arquitetural:** Distingue subinterfaces virtuais VLAN 802.1Q (ex.: `wan.600`, `eth1.100`) de portas físicas particionadas de switch anexadas à `br-lan` (ex.: Qualcomm IPQ `eth1.1`, `eth1.2` ou `swconfig` `eth0.1`).
- **Contrato / forma correta de chamar:** `$1` = nome da interface; requer `common.sh` (`is_swconfig`). Retorna `0` se for subinterface VLAN virtual, `1` caso contrário.
- **Chamadores reais e ordem:** `ark_port_is_physical_candidate` (`L252`).
- **Auditoria de engenharia:** POSIX puro, trata corretamente o caso especial Qualcomm IPQ (`eth1.1`/`eth1.2` na `br-lan` retorna `1` antes de checar `/proc/net/vlan`), respeita `ARK_ROOT` em `/proc/net/vlan/$dev`.
- **Confronto com upstream:** `/proc/net/vlan/<dev>` é criado pelo módulo Linux `8021q` (`net/8021q/vlanproc.c`); `config device` `type '8021q'` é o padrão `netifd`.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_is_physical_candidate()` (`root/usr/lib/ark/modules/port_topology.sh:L235-L273`) — Nota: A
- **O que faz e papel arquitetural:** Decide se um netdev é candidato a porta física externa manipulável (rejeita virtuais `lo`, `br-*`, `ifb*`, Wi-Fi, VPNs, `pppoe-*`, conduits DSA, subinterfaces 802.1Q e troncos pais de portas particionadas).
- **Contrato / forma correta de chamar:** `$1` = nome de interface; usa `_ark_pt_bridge_ports`, `_ark_pt_sys_net_dir`, `ark_port_is_dsa_conduit`, `ark_port_is_8021q_subdev`. Retorna `0` se candidata física, `1` se excluída.
- **Chamadores reais e ordem:** `ark_port_discover_all` (`L476`, `L488`, `L499`, `L512`).
- **Auditoria de engenharia:** POSIX puro. Observação menor: L244 aceita `enp*`, `eno*`, `ens*`, `enx*`, `sfp*` via wildcard `*` sem restringir caracteres não-alfanuméricos (embora `sysfs` não contenha aspas/espaços, nomes vindos do UCI em `ark_port_discover_all:L498,L512` deveriam ser filtrados contra `*[!A-Za-z0-9_.-]*` antes de entrar em `ubus call ... "{\"name\":\"$dev\"}"`). Também exclui interfaces `wwan*` / `rmnet*` (modems celulares), o que é intencional para topologia de portas Ethernet físicas.
- **Confronto com upstream:** Nomenclatura consistente com interfaces Ethernet/DSA/systemd predictable names (`enp*`, `eno*`, `ens*`, `enx*`, `eth*`, `lan*`, `wan*`, `sfp*`, `usb*`) no OpenWrt e kernel Linux.
- **Sugestão (se Nota < S):** Adicionar `case "$dev" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac` logo após L237 para blindagem defensiva contra entradas malformadas no UCI.

### `ark_port_detect_bus()` (`root/usr/lib/ark/modules/port_topology.sh:L275-L314`) — Nota: A
- **O que faz e papel arquitetural:** Classifica o barramento físico da porta (`swconfig`, `sfp`, `dsa`, `usb`, `pcie` ou `ethernet`) para ícones e diagnósticos da UI.
- **Contrato / forma correta de chamar:** `$1` = `dev`, `$2` = `ethtool_out` (opcional); requer `common.sh` (`is_swconfig`). Imprime tipo do barramento em stdout, exit `0`.
- **Chamadores reais e ordem:** `_ark_pt_read_port_telemetry` (`L662`).
- **Auditoria de engenharia:** POSIX puro. **Conformidade positiva com AL-ARK-022:** L303 usa `readlink -f "$sys_dev" || readlink "$sys_dev"` e L305 testa `*/usb*` **antes** de `*/pci*|*/virtio*` (L306), classificando corretamente NICs USB penduradas em `xhci_hcd` (cujo caminho sysfs contém `/pci.../usb...`) como `usb`! **Observação (`L3-P2-303`):** L289 testa `[ -d "${net_dir}/${dev}/dsa" ]` em porta de usuário (onde `dsa/` não existe; classifica DSA corretamente via `phys_switch_id` na mesma linha ou via `lower_*` em L293-L300).
- **Confronto com upstream:** Linux `v6.12` `net/dsa/conduit.c:L401` (`dsa/` fica no conduit) e `net/core/net-sysfs.c:L576` (`phys_switch_id_show` existe nas portas DSA).
- **Sugestão (se Nota < S):** Remover a checagem morta `[ -d "${net_dir}/${dev}/dsa" ]` em L289 (manter `[ -n "$sw_id" ]`) ou ler `uevent` (`DEVTYPE=dsa`, definido por `dsa_type` em `net/dsa/user.c:L2543-L2545`), que é o atributo sysfs canônico de portas DSA no kernel Linux.

### `ark_port_native_wan_dev()` (`root/usr/lib/ark/modules/port_topology.sh:L316-L356`) — Nota: S
- **O que faz e papel arquitetural:** Descobre a porta WAN física nativa de fábrica do roteador na ordem de prioridade: baseline salvo (`network.ark_ports.saved_native_wan_dev`) -> `swconfig` (`ark_board_switch_wan_port`) -> `/etc/board.json` -> UCI `network.wan` -> heurística sysfs (`eth1`, `wan`, `lan5`, `port5`, `eth2`, `enp1s0`).
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`is_swconfig`, `ark_board_switch_wan_port`). Imprime nome do dispositivo (ou número da porta em `swconfig`) em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_native_wan_name` (`L360`), `ark_port_capture_baseline` (`L418`), `root/usr/lib/ark/modules/network_ipv6_mwan.sh:L54`, `root/usr/lib/ark/modules/network.sh:L840`.
- **Auditoria de engenharia:** POSIX puro, preserva o baseline de fábrica (evitando perda da identidade da WAN nativa após remapeamento WAN<->LAN ou AutoWAN), exclui conduits DSA em L345.
- **Confronto com upstream:** Chaves `@.network.wan.device`, `@.network.wan.ports[0]` e `@.network.wan.ifname` cobrem todas as versões de `board.json` do OpenWrt 19.07 a 25.12.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_native_wan_name()` (`root/usr/lib/ark/modules/port_topology.sh:L358-L366`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o nome lógico da porta WAN nativa (`wan` em `swconfig`, ou o netdev físico em DSA/Multi-NIC).
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`is_swconfig`). Imprime nome em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_order_list` (`L524`), `ark_port_emit_hardware_json` (`L680`).
- **Auditoria de engenharia:** POSIX puro, conciso e consistente com o modelo de nomes usado por `ark_port_discover_all` em modo `swconfig` (onde a porta WAN recebe o rótulo `wan`).
- **Confronto com upstream:** Compatível com `swconfig` e DSA OpenWrt.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_owner_wan()` (`root/usr/lib/ark/modules/port_topology.sh:L368-L410`) — Nota: A
- **O que faz e papel arquitetural:** Determina qual interface lógica WAN (`wan`, `wan2`, `wan3`, ...) é proprietária atualmente de uma porta física (`$1`), respeitando `wan1_disabled`, AutoWAN `wan_to_lan` e VLANs 802.1Q.
- **Contrato / forma correta de chamar:** `$1` = porta física; requer `common.sh` (`is_swconfig`, `swconfig_port_num`, `ark_board_switch_wan_port`). Imprime nome da interface WAN proprietária e retorna `0`, ou retorna `1` se a porta está em LAN.
- **Chamadores reais e ordem:** `ark_port_order_list` (`L528`), `ark_port_emit_hardware_json` (`L692`), `root/usr/lib/ark/modules/network.sh:L828`.
- **Auditoria de engenharia:** POSIX puro. Observação menor: L378 limita a busca ao padrão `network.(wan[0-9]*)=interface` (não captura interfaces WAN nomeadas fora desse padrão, como `wwan` ou `wan_fiber`); L380 ignora `*6` (correto para `wan6`/`wan2_6`, mas ignoraria uma hipotética `wan6` IPv4 — não existe na convenção ARK). Em `swconfig` (L397), mapeia explicitamente `eth0.2` -> `ark_board_switch_wan_port`.
- **Confronto com upstream:** Convenção padrão de interfaces `wan`/`wan6` do OpenWrt `netifd` e multi-WAN (`wan2`, `wan3`) do ARK Router.
- **Sugestão (se Nota < S):** Em L380, restringir o skip para `wan6|*_6` (evitando casar uma hipotética `wan16`) se algum dia o multi-WAN ultrapassar 5 links.

### `ark_port_capture_baseline()` (`root/usr/lib/ark/modules/port_topology.sh:L412-L428`) — Nota: A
- **O que faz e papel arquitetural:** Captura de forma idempotente (somente se ainda não existir) o estado original da porta WAN nativa (`saved_native_wan_dev`, `saved_swconfig_wan_port`, `saved_wan_auto`) na seção `network.ark_ports` antes de qualquer remapeamento.
- **Contrato / forma correta de chamar:** Sem argumentos; **não executa `uci commit network`** (contrato implícito: o chamador deve commitar `network` dentro do seu lock de mutação `ark_mutation.lock`). Requer `common.sh`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/network_ipv6_mwan.sh:L283`, `root/usr/lib/ark/modules/network.sh:L659,L839` (todos dentro de fluxos que dão `uci commit network`).
- **Auditoria de engenharia:** Respeita a regra de preservação de estado (`saved_*`), idempotente (retorna `0` imediatamente se `saved_native_wan_dev` já estiver preenchido).
- **Confronto com upstream:** Uso padrão de `uci set` sem commit intermediário para atomicidade de transação UCI.
- **Sugestão (se Nota < S):** Documentar explicitamente no comentário da função que o chamador é responsável por `uci commit network` sob `ark_mutation.lock`.

### `_ark_pt_nat_key()` (`root/usr/lib/ark/modules/port_topology.sh:L430-L441`) — Nota: S
- **O que faz e papel arquitetural:** Gera chave de ordenação natural com zero-padding de 5 dígitos para números em nomes de porta (ex.: `lan2` -> `lan00002`, `lan10` -> `lan00010`), garantindo `lan2` antes de `lan10` no `sort`.
- **Contrato / forma correta de chamar:** `$1` = nome da interface; imprime chave normalizada em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_order_list` (`L546`).
- **Auditoria de engenharia:** POSIX puro (`awk` compatível com BusyBox `awk`, usa `match`/`RSTART`/`RLENGTH`). Seguro.
- **Confronto com upstream:** `match()` com `RSTART`/`RLENGTH` é POSIX AWK padrão e suportado no BusyBox `awk`.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_discover_all()` (`root/usr/lib/ark/modules/port_topology.sh:L443-L520`) — Nota: C
- **O que faz e papel arquitetural:** Descobre e deduplica todas as portas Ethernet físicas do equipamento a partir de 4 fontes (em `swconfig`: `board.json` switch; em DSA/Multi-NIC: `sysfs`, `board.json`, portas `br-lan` no UCI e portas físicas das WANs ativas no UCI).
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`is_swconfig`, `ark_board_switch_wan_port`). Emite uma porta por linha em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_emit_hardware_json` (`L686`), `root/usr/sbin/ark-autowan-daemon:L238`.
- **Auditoria de engenharia:**
  - POSIX: Limpo em DSA/Multi-NIC (deduplicação via `case " $seen "`).
  - **Defeito real em modo `swconfig` (P1 — `L3-P1-303`):** Em L451-L458:
    ```sh
    for num_p in $(jsonfilter -i "$bfile" -e '@.switch.*.ports[*].num' 2>/dev/null || true); do
    	case "$num_p" in ''|*[!0-9]*) continue ;; esac
    	[ "$num_p" = "0" ] && [ "$wan_p" != "0" ] && continue
    ```
    O filtro presume que a porta CPU do switch `swconfig` é sempre a porta `0`. Porém, em `board.json` do OpenWrt (`ucidef_add_switch`), portas de switch externas possuem `"role": "lan"` ou `"role": "wan"`, enquanto portas CPU possuem `"device": "eth0"` (sem `"role"`). Em diversos SoCs `swconfig` populares (MT7620/MT7628, AR8327/QCA8337, BCM53xx), a porta CPU é `6` ou `5` e a porta `0` é uma porta **LAN física real** (`0:lan`). O código atual (1) **descarta a porta LAN física `0`** e (2) **inclui a porta CPU `6` ou `5` como falsa porta `lan6`/`lan5`**!
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh:L249-L292` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh`): `ucidef_add_switch` grava `device` (sem `role`) para entradas `[0-9]*@*` (portas CPU) e grava `role` (`lan`/`wan`) apenas para entradas `[0-9]*:*` (portas externas).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-303`): Heurística `num_p == 0` falha quando CPU != 0 e porta 0 é LAN.
  - Antes (`root/usr/lib/ark/modules/port_topology.sh:L451-L454`):
    ```sh
    for num_p in $(jsonfilter -i "$bfile" -e '@.switch.*.ports[*].num' 2>/dev/null || true); do
    	case "$num_p" in ''|*[!0-9]*) continue ;; esac
    	[ "$num_p" = "0" ] && [ "$wan_p" != "0" ] && continue
    ```
  - Depois:
    ```sh
    local _sw_ports
    _sw_ports="$(jsonfilter -i "$bfile" -e '@.switch.*.ports[@.role="lan"].num' -e '@.switch.*.ports[@.role="wan"].num' 2>/dev/null || true)"
    [ -n "$_sw_ports" ] || _sw_ports="$(jsonfilter -i "$bfile" -e '@.switch.*.ports[*].num' 2>/dev/null || true)"
    for num_p in $_sw_ports; do
    	case "$num_p" in ''|*[!0-9]*) continue ;; esac
    ```
  - Impacto: Corrige enumeração de portas em todos os roteadores `swconfig` com porta CPU em 5/6 e LAN na porta 0, mantendo fallback para `board.json` sem `role`.

### `ark_port_order_list()` (`root/usr/lib/ark/modules/port_topology.sh:L522-L549`) — Nota: S
- **O que faz e papel arquitetural:** Ordena deterministicamente a lista de portas vinda via stdin: WAN1 (`00`) -> WAN2..N (`02..09`) -> WAN nativa em LAN (`10`) -> LAN/port (`20`) -> eth/PCIe (`30`) -> SFP (`40`) -> USB (`50`) -> demais (`60`), com desempate por ordenação natural (`_ark_pt_nat_key`).
- **Contrato / forma correta de chamar:** Lê nomes de interface um por linha via stdin; imprime lista ordenada um por linha em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_emit_hardware_json` (`L686`).
- **Auditoria de engenharia:** POSIX puro (`LC_ALL=C sort`, `cut -d: -f3-`). Observação menor: se um hipotético `wan10` ou `wan20` existir, `rank` (`10`/`20`) colidiria com WAN nativa (`10`) ou LAN (`20`) — irrelevante na prática (multi-WAN suporta até ~4 links).
- **Confronto com upstream:** `LC_ALL=C sort` é padrão POSIX/BusyBox.
- **Sugestão (se Nota < S):** N/A.

### `ark_port_label_for_dev()` (`root/usr/lib/ark/modules/port_topology.sh:L551-L584`) — Nota: S
- **O que faz e papel arquitetural:** Gera o rótulo amigável em português para cada porta (`Porta WAN Física`, `Porta WAN (em LAN)`, `LAN N`, `Porta N`, `SFP N`, `USB N` ou nome em maiúsculas).
- **Contrato / forma correta de chamar:** `$1` = `dev`, `$2` = `native_name`, `$3` = `cur_role` (`wan1`, `wan2`, `lan`). Imprime rótulo em stdout, exit `0`.
- **Chamadores reais e ordem:** `ark_port_emit_hardware_json` (`L711`).
- **Auditoria de engenharia:** POSIX puro, trata `eth1.1`/`eth1.2` (Qualcomm IPQ), `lan*`, `port*`, `sfp*`, `usb*` sem falhas.
- **Confronto com upstream:** N/A (convenção de UI ARK Router).
- **Sugestão (se Nota < S):** N/A.

### `_ark_pt_read_port_telemetry()` (`root/usr/lib/ark/modules/port_topology.sh:L586-L667`) — Nota: B
- **O que faz e papel arquitetural:** Coleta carrier, velocidade negociada (Mbps), duplex, capacidade máxima (via `ark_port_parse_max_speed_mbps`), barramento (via `ark_port_detect_bus`) e flag `link_degraded` para uma porta, populando variáveis globais `_PT_*`.
- **Contrato / forma correta de chamar:** `$1` = `dev`. Popula as 7 globais `_PT_CARRIER`, `_PT_SPEED_MBPS`, `_PT_DUPLEX`, `_PT_MAX_MBPS`, `_PT_MAX_LABEL`, `_PT_BUS`, `_PT_DEGRADED`. Lê `ARK_ROOT`, `ARK_ALLOW_PORT_TOOLS_IN_SANDBOX`.
- **Chamadores reais e ordem:** `ark_port_emit_hardware_json` (`L691`).
- **Auditoria de engenharia:**
  - POSIX: Limpo, trata `swconfig` (`switch0`/`switch1`) e `sysfs`+`ubus`+`ethtool`.
  - **Defeito menor (`L3-P2-303`):** Em L645-L647 (`elif command -v ethtool`), quando `ARK_ROOT` está definido (modo sandbox) e `ARK_ALLOW_PORT_TOOLS_IN_SANDBOX=0`, a função pula `ubus`, mas ainda executa `ethtool "$dev"` contra o kernel do **host**!
  - **Defeito propagado (`L3-P1-302`):** L643 passa o JSON bruto de `ubus call network.device status` para `ark_port_parse_max_speed_mbps` (L660), fazendo L664 disparar `_PT_DEGRADED="true"` falsamente quando o parceiro remoto anuncia 2.5G/10G em porta 1G.
  - Segurança: L643 interpola `$dev` em JSON (`"{\"name\":\"$dev\"}"`); embora `$dev` venha de `ark_port_discover_all` -> `ark_port_is_physical_candidate`, sanitizar `$dev` contra aspas/barras evita quebra de JSON se houver nome inesperado no UCI.
- **Confronto com upstream:** `ubus call network.device status` (`openwrt/netifd` `system-linux.c:L3887-L3897`, `https://raw.githubusercontent.com/openwrt/netifd/master/system-linux.c`); `swconfig dev switch0 port N get link` (`openwrt-24.10` `package/network/config/swconfig`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-303`): Execução indesejada de `ethtool` do host em sandbox quando `ARK_ALLOW_PORT_TOOLS_IN_SANDBOX=0`.
  - Antes (`root/usr/lib/ark/modules/port_topology.sh:L642-L647`):
    ```sh
    if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_ALLOW_PORT_TOOLS_IN_SANDBOX:-0}" = "1" ]; then
    	command -v ubus >/dev/null 2>&1 && dev_status="$(ubus call network.device status "{\"name\":\"$dev\"}" 2>/dev/null || true)"
    	command -v ethtool >/dev/null 2>&1 && dev_eth="$(ethtool "$dev" 2>/dev/null || true)"
    elif command -v ethtool >/dev/null 2>&1; then
    	dev_eth="$(ethtool "$dev" 2>/dev/null || true)"
    fi
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] || [ "${ARK_ALLOW_PORT_TOOLS_IN_SANDBOX:-0}" = "1" ]; then
    	command -v ubus >/dev/null 2>&1 && dev_status="$(ubus call network.device status "{\"name\":\"$(json_escape "$dev")\"}" 2>/dev/null || true)"
    	command -v ethtool >/dev/null 2>&1 && dev_eth="$(ethtool "$dev" 2>/dev/null || true)"
    fi
    ```
  - Impacto: Garante hermetismo total de testes sandbox e evita escape quebrado no payload `ubus`.

### `ark_port_emit_hardware_json()` (`root/usr/lib/ark/modules/port_topology.sh:L669-L732`) — Nota: A
- **O que faz e papel arquitetural:** Serializa o fragmento JSON `"ports":{...},"port_topology":{...}` com telemetria, papel atual/nativo, remapeamento e ordem determinística de todas as portas físicas, embutido na resposta de `system-hardware-info`.
- **Contrato / forma correta de chamar:** Sem argumentos; requer `common.sh` (`is_swconfig`, `json_escape`). Escreve fragmento JSON (sem chaves externas `{}`) em stdout, exit `0`.
- **Chamadores reais e ordem:** `root/usr/lib/ark/modules/system_hardware_leds.sh:L1990`. Consumido pelo frontend em `src/core/helpers.js:L63,L162`.
- **Auditoria de engenharia:** POSIX puro, todo campo string passa por `json_escape` e todos os inteiros/booleanos (`_PT_SPEED_MBPS`, `_PT_CARRIER`, `_PT_MAX_MBPS`, `_PT_DEGRADED`, `idx`, `remapped`, `dis_bool`) são garantidamente válidos. Observação menor: L676 classifica `arch="multinic"` sempre que `/sys/class/net/lan1` e `lan2` não existem — em boards DSA com nomes `port1..port4` (ex.: alguns switches Marvell/Qualcomm), reportaria `multinic` em vez de `dsa` mesmo quando `_PT_BUS` detectou `dsa`.
- **Confronto com upstream:** Convenção DSA OpenWrt (`board.json` / DTS labels `lan1..lanN` ou `port1..portN`).
- **Sugestão (se Nota < S):** Se qualquer porta iterada tiver `_PT_BUS = "dsa"`, ajustar `arch="dsa"` antes de emitir `"port_topology"` em L730.

---

## 3. `root/usr/lib/ark/modules/netwatch.sh`

`Funções encontradas: 39 | Funções auditadas: 39/39`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/usr/lib/ark/modules/netwatch.sh`
*(Nota: os 5 helpers `function` dentro de strings AWK inline nas linhas L714, L1684, L1689, L1770, L2005 e L2015 são analisados nas fichas das respectivas funções shell hospedeiras.)*

### `_netwatch_now()` (`root/usr/lib/ark/modules/netwatch.sh:L10-L16`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o timestamp Unix atual em segundos, permitindo injeção determinística em testes via `ARK_NETWATCH_NOW_EPOCH`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_NETWATCH_NOW_EPOCH`; imprime epoch inteiro em stdout, exit `0`.
- **Chamadores reais e ordem:** `_netwatch_now_ms` (`L421`), `netwatch_collect_tick` (`L986`), `netwatch_status_json` (`L1641`), `netwatch_history_json` (`L1660`), `netwatch_start` (`L1900`), `netwatch_stop` (`L1953`), `netwatch_export_csv` (`L1991`).
- **Auditoria de engenharia:** POSIX puro, 1 fork (`date +%s`) em produção.
- **Confronto com upstream:** `date +%s` suportado em BusyBox `date` desde OpenWrt 19.07 até 25.12.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_sys_uptime_sec()` (`root/usr/lib/ark/modules/netwatch.sh:L18-L29`) — Nota: S
- **O que faz e papel arquitetural:** Lê o tempo de boot do sistema (`/proc/uptime`) em segundos inteiros para suprimir falsos alarmes nos primeiros 90s pós-boot enquanto PPPoE/DHCP negocia.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_NETWATCH_UPTIME_SEC` e `ARK_ROOT`; imprime inteiro (default `9999`), exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1035`).
- **Auditoria de engenharia:** POSIX puro, sanitiza `*[!0-9]*`. Em produção, 1 fork de `awk` (chamado só no cache miss a cada 15s); poderia usar `read -r up _ < /proc/uptime; up="${up%%.*}"` sem fork.
- **Confronto com upstream:** `/proc/uptime` do kernel Linux (`fs/proc/uptime.c`).
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_fmt_ts()` (`root/usr/lib/ark/modules/netwatch.sh:L31-L39`) — Nota: S
- **O que faz e papel arquitetural:** Formata um epoch Unix para string legível (`%Y-%m-%d %H:%M:%S` ou formato em `$2`), suportando GNU/BusyBox `date -d "@epoch"` e BSD/macOS `date -r epoch`.
- **Contrato / forma correta de chamar:** `$1` = epoch inteiro, `$2` = formato `strftime` opcional. Imprime string formatada ou `—`, exit `0`.
- **Chamadores reais e ordem:** `_netwatch_write_status_json` (`L883`, `L904`), `netwatch_export_csv` (`L1991`).
- **Auditoria de engenharia:** POSIX puro, quoting seguro, portátil entre BusyBox e macOS (testes locais).
- **Confronto com upstream:** BusyBox `date` com `CONFIG_FEATURE_DATE_ISOFMT`/`date -d @epoch` ativo no OpenWrt.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_tz_offset()` (`root/usr/lib/ark/modules/netwatch.sh:L41-L56`) — Nota: S
- **O que faz e papel arquitetural:** Calcula o offset do fuso horário local em segundos (ex.: `-0300` -> `-10800`) para formatar horas locais em AWK sem depender de `strftime()` (ausente no BusyBox `awk`).
- **Contrato / forma correta de chamar:** Sem argumentos; imprime inteiro com sinal em stdout, exit `0`.
- **Chamadores reais e ordem:** `netwatch_history_json` (`L1679`), `netwatch_export_csv` (`L1992`).
- **Auditoria de engenharia:** POSIX puro, remove zero à esquerda (`${tz_h#0}`) evitando interpretação octal em `$((...))` para `08`/`09`! Muito bem construído.
- **Confronto com upstream:** BusyBox `awk` não garante `strftime()` em todas as compilações OpenWrt; calcular offset via `date +%z` e aritmética modular em AWK é a prática correta.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_ram_dir()` (`root/usr/lib/ark/modules/netwatch.sh:L58-L60`) — Nota: S
- **O que faz e papel arquitetural:** Retorna o diretório base em tmpfs (`/tmp/ark-netwatch` ou `${ARK_ROOT}/tmp/ark-netwatch`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; imprime caminho em stdout, exit `0`.
- **Chamadores reais e ordem:** `_netwatch_invalidate_env_cache` (`L64`), `netwatch_collect_tick` (`L982`), `netwatch_flush_persist` (`L1557`), `netwatch_restore_persist` (`L1581`), `_netwatch_sync_daemon_ram` (`L1617`), `netwatch_status_json` (`L1628`), `netwatch_history_json` (`L1659`), `netwatch_config_set` (`L1867`), `netwatch_stop` (`L1951`), `netwatch_clear` (`L1966`), `netwatch_export_csv` (`L1986`), `root/usr/sbin/ark-netwatchd:L23`.
- **Auditoria de engenharia:** POSIX puro, zero forks.
- **Confronto com upstream:** `/tmp` no OpenWrt é montado em `tmpfs` (RAM), protegendo a flash contra desgaste.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_invalidate_env_cache()` (`root/usr/lib/ark/modules/netwatch.sh:L62-L66`) — Nota: S
- **O que faz e papel arquitetural:** Remove os arquivos de cache de curta duração (`tick_env.cache` e `status_cfg.cache`) após mutações de configuração ou incidentes.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT` via `_netwatch_ram_dir`; exit `0`.
- **Chamadores reais e ordem:** `netwatch_ensure_config` (`L108`, `L115`, `L121`, `L127`), `netwatch_collect_tick` (`L1037`, `L1456`, `L1534`), `netwatch_config_set` (`L1864`), `netwatch_start` (`L1930`), `netwatch_stop` (`L1946`).
- **Auditoria de engenharia:** POSIX puro, `rm -f` seguro e idempotente.
- **Confronto com upstream:** N/A (cache interno).
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_uci_get()` (`root/usr/lib/ark/modules/netwatch.sh:L68-L78`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper de leitura para opções de `equipe_dashboard.netwatch.<key>` com valor default em `$2`.
- **Contrato / forma correta de chamar:** `$1` = chave UCI, `$2` = valor default (opcional). Imprime valor em stdout, exit `0`.
- **Chamadores reais e ordem:** `netwatch_ensure_config` (`L111`, `L117`, `L123`), `netwatch_detect_storage_tier` (`L192`), `_netwatch_write_status_json` (`L805-L814`), `netwatch_collect_tick` (`L1014-L1022`), `netwatch_status_json` (`L1642-L1643`), `netwatch_config_set` (`L1871-L1877`, `L1891`), `netwatch_start` (`L1909-L1910`), `netwatch_stop` (`L1954`), `root/usr/sbin/ark-netwatchd:L42,L65`.
- **Auditoria de engenharia:** POSIX puro, quoting seguro. Nota: assume que `uci` já recebeu `-c` via wrapper do ambiente de teste ou que `ARK_ROOT` é transparente via stub `uci` em `PATH`.
- **Confronto com upstream:** CLI `uci -q get` padrão do OpenWrt.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_uci_set()` (`root/usr/lib/ark/modules/netwatch.sh:L80-L84`) — Nota: S
- **O que faz e papel arquitetural:** Wrapper de escrita staged (`uci set`) em `equipe_dashboard.netwatch.<key>=<val>`.
- **Contrato / forma correta de chamar:** `$1` = chave, `$2` = valor. Não commita (exige `uci commit equipe_dashboard` posterior).
- **Chamadores reais e ordem:** `netwatch_ensure_config` (`L95-L106`, `L113`, `L119`, `L125`), `netwatch_collect_tick` (`L1531-L1532`), `netwatch_config_set` (`L1822-L1862`), `netwatch_start` (`L1901-L1928`), `netwatch_stop` (`L1943-L1944`).
- **Auditoria de engenharia:** POSIX puro, argumento único devidamente entre aspas (`"equipe_dashboard.netwatch.${key}=${val}"`), prevenindo word-splitting.
- **Confronto com upstream:** CLI `uci -q set` padrão do OpenWrt.
- **Sugestão (se Nota < S):** N/A.

### `netwatch_ensure_config()` (`root/usr/lib/ark/modules/netwatch.sh:L86-L129`) — Nota: B
- **O que faz e papel arquitetural:** Garante existência do arquivo `/etc/config/equipe_dashboard` e da seção `netwatch` com defaults obrigatórios (`targets`, `probe_mode`, `interval_sec='1'`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; **executa `uci commit equipe_dashboard`** sempre que cria a seção ou repara qualquer um dos 3 campos.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1013`), `netwatch_flush_persist` (`L1554`), `netwatch_status_json` (`L1626`), `netwatch_history_json` (`L1652`), `netwatch_config_set` (`L1814`), `netwatch_start` (`L1898`), `netwatch_stop` (`L1941`), `netwatch_clear` (`L1964`), `root/usr/sbin/ark-netwatchd:L41`.
- **Auditoria de engenharia:**
  - **Defeito (`L3-P2-304`):** Esta função é invocada a partir de endpoints **read-only** sem lock (`netwatch_status_json`, `netwatch_history_json` — classificados como read-only em `common.sh:L3465`). Caso a seção falte ou `interval_sec != 1`, ela escreve em flash (`uci commit equipe_dashboard`) **sem `ark_mutation.lock`**, podendo commitar alterações parciais não relacionadas de outro módulo que estejam em `/tmp/.uci/equipe_dashboard`! Além disso, em L111-L128 faz até 3 `uci commit` separados em vez de 1 único commit consolidado via flag `dirty=1`.
- **Confronto com upstream:** `uci commit <package>` grava em `/etc/config/<package>` (overlay/flash) todo delta pendente em `/tmp/.uci/<package>` (`https://openwrt.org/docs/guide-user/base-system/uci`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-304`): Múltiplos `uci commit` e escrita em flash a partir de leitores sem lock.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L111-L129`):
    ```sh
    cur="$(_netwatch_uci_get targets '')"
    if [ -z "$cur" ]; then
    	_netwatch_uci_set targets "$_NETWATCH_DEFAULT_TARGETS"
    	uci -q commit equipe_dashboard 2>/dev/null || true
    	_netwatch_invalidate_env_cache
    fi
    ...
    ```
  - Depois: Consolidar com `local dirty=0` (um único `uci commit` no final) e aceitar flag `--readonly` (ou omitir escrita quando chamado por `netwatch_status_json`/`netwatch_history_json`, usando defaults em memória).
  - Impacto: Evita desgaste desnecessário de flash SPI e elimina commits concorrentes fora de `ark_mutation.lock`.

### `_netwatch_is_safe_usb_partition()` (`root/usr/lib/ark/modules/netwatch.sh:L131-L156`) — Nota: A
- **O que faz e papel arquitetural:** Valida se um dispositivo de bloco (`/dev/sd*`, `/dev/nvme*`, `/dev/mmcblk*`) é uma partição externa segura para armazenamento de longo prazo (30 dias), rejeitando flash interna (`mtd`, `ubi`, `rom`, `zram`, `loop`) e pontos de montagem do sistema (`/`, `/overlay`, `/etc`, `/usr`, `/var`, `/tmp`).
- **Contrato / forma correta de chamar:** `$1` = caminho `/dev/...`; lê `ARK_ROOT`. Retorna `0` se seguro, `1` se rejeitado.
- **Chamadores reais e ordem:** `_netwatch_find_usb_dir` (`L168`, `L181`).
- **Auditoria de engenharia:** POSIX puro, excelente validação contra traversal (`*/*|*..*`), bloqueia corretamente `extroot` em `/overlay` (L152). Observação menor: em L150 `awk ... "${ARK_ROOT:-}/proc/mounts" /proc/mounts`, se `ARK_ROOT` estiver vazio, passa `/proc/mounts` duas vezes (inofensivo, mas desnecessário); se `ARK_ROOT` estiver definido em teste e o `dev` não constar no mock, cai para o `/proc/mounts` do host.
- **Confronto com upstream:** Convenção sysfs `/sys/class/block/<bname>` e `/proc/mounts` do kernel Linux (`v6.6`/`v6.12`).
- **Sugestão (se Nota < S):** Em L149-L150, selecionar o arquivo de mounts único (`local mfile="${ARK_ROOT:-}/proc/mounts"; [ -r "$mfile" ] || [ -n "${ARK_ROOT:-}" ] || mfile="/proc/mounts"`), evitando vazar `/proc/mounts` do host em sandbox.

### `_netwatch_find_usb_dir()` (`root/usr/lib/ark/modules/netwatch.sh:L158-L188`) — Nota: A
- **O que faz e papel arquitetural:** Localiza uma partição USB montada e gravável sob `/mnt/*` aprovada por `_netwatch_is_safe_usb_partition` (ou override `ARK_NETWATCH_USB_DIR`) e retorna `<mp>/ark-netwatch`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_NETWATCH_USB_DIR` e `ARK_ROOT`; imprime caminho e retorna `0`, ou retorna `1` se não encontrado.
- **Chamadores reais e ordem:** `netwatch_detect_storage_tier` (`L212`).
- **Auditoria de engenharia:** POSIX puro. Observação menor: em L179, se `ARK_ROOT` está definido (sandbox) e `${ARK_ROOT}/proc/mounts` não encontrou USB, o segundo loop (`L176-L186`) consulta `/proc/mounts` do **host** (deveria restringir a `[ -z "${ARK_ROOT:-}" ]`).
- **Confronto com upstream:** `block-mount` do OpenWrt monta partições USB em `/mnt/<label|sdXn>`.
- **Sugestão (se Nota < S):** Adicionar `[ -z "${ARK_ROOT:-}" ] && [ -r /proc/mounts ]` em L179 para hermetismo em testes.

### `netwatch_detect_storage_tier()` (`root/usr/lib/ark/modules/netwatch.sh:L190-L252`) — Nota: S
- **O que faz e papel arquitetural:** Classifica automaticamente o hardware em 4 tiers de retenção (`usb` 30d, `high` ≥450MB RAM + ≥10MB overlay = 7d, `mid` ≥200MB RAM + >4MB overlay = 48h, `compact` RAM circular sem flash) respeitando `storage_policy=ram`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_NETWATCH_MEM_KB`, `ARK_NETWATCH_OVERLAY_KB`, `ARK_ROOT` e UCI `storage_policy`. Emite 9 campos separados por `|`: `tier|label|persist_dir|fine_max|min_max|evt_max|can_persist|mem_kb|overlay_kb`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1024`), `netwatch_flush_persist` (`L1558`), `netwatch_restore_persist` (`L1584`), `netwatch_status_json` (`L1640`), `netwatch_stop` (`L1952`), `netwatch_clear` (`L1970`).
- **Auditoria de engenharia:** POSIX puro, protege flash SPI de 16 MB (`compact` -> `can_persist=0` quando overlay ≤ 4 MB ou RAM < 200 MB), validação numérica defensiva de `mem_kb` e `overlay_kb`.
- **Confronto com upstream:** `/proc/meminfo` (`MemTotal`) e `df -k /overlay` (BusyBox `df` — coluna 4 = Available KB).
- **Sugestão (se Nota < S):** N/A — excelente proteção de flash embarcada.

### `_netwatch_valid_host()` (`root/usr/lib/ark/modules/netwatch.sh:L254-L266`) — Nota: A
- **O que faz e papel arquitetural:** Valida se um alvo (`$1`) é um endereço IP válido (IPv4/IPv6 via `valid_ip`) ou hostname FQDN válido (≤ 96 caracteres, sem `-` inicial, sem `..`, sem `0.0.0.0`/`::`).
- **Contrato / forma correta de chamar:** `$1` = host; requer `validation.sh` (`valid_ip`). Retorna `0` se válido, `1` se inválido.
- **Chamadores reais e ordem:** `_netwatch_validate_targets` (`L290`), `netwatch_collect_tick` (`L1120`).
- **Auditoria de engenharia:** POSIX puro, excelente prevenção contra injeção de opções (`-*`) e command injection (`^[A-Za-z0-9.:_-]+$`). **Inconsistência funcional (`L3-P2-307`):** Aceita endereços IPv6 válidos via `valid_ip`, mas `_netwatch_probe_udp` (`L475`, `AF_INET` hardcoded; `L566`, `traceroute -4`) e `_netwatch_run_ondrop_trace` (`L683`, `traceroute -4`) só suportam IPv4 — alvos IPv6 configurados pelo usuário falharão sempre em UDP/traceroute.
- **Confronto com upstream:** RFC 1123 (hostnames) e `valid_ip` em `root/usr/lib/ark/validation.sh:L28`.
- **Sugestão (se Nota < S):** Ou suportar `AF_INET6`/`traceroute6` nos probes quando `$host` contém `:`, ou restringir `_netwatch_valid_host` a IPv4/FQDN até que IPv6 seja implementado nas sondas.

### `_netwatch_sanitize_label()` (`root/usr/lib/ark/modules/netwatch.sh:L268-L273`) — Nota: B
- **O que faz e papel arquitetural:** Sanitiza o rótulo de um alvo removendo delimitadores (`|`, `;`, `\r`, `\n`, `\t`, `"`), colapsando espaços e limitando a 36 caracteres.
- **Contrato / forma correta de chamar:** `$1` = rótulo bruto; imprime rótulo sanitizado em stdout, exit `0`.
- **Chamadores reais e ordem:** `_netwatch_validate_targets` (`L291`).
- **Auditoria de engenharia:** **Defeito (`L3-P1-304`):** Remove `|;\r\n\t"` mas **não remove barra invertida `\`** (nem `,`). Quando um rótulo contém `\` (ex.: `ISP\Link`), `netwatch_config_set:L1878` passa `$(json_escape "$tr")` via `awk -v tr=...`, onde `awk -v` interpreta `\\` de volta para `\` simples, gerando JSON sintaticamente inválido em `status.json`! Além disso, `tr '|;\r\n\t"' '     '` tem 6 caracteres no conjunto 1 e 5 espaços no conjunto 2 (em POSIX `tr`, o último caractere é repetido no BusyBox/GNU, mas em BSD `tr` sem repetição depende da versão; especificar 6 espaços ou `[ *]` é mais seguro).
- **Confronto com upstream:** POSIX `awk` (`-v var=val` processa sequências de escape `\n`, `\t`, `\\`, `\"` conforme IEEE Std 1003.1: `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/awk.html`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-304`): `\` sobrevive no rótulo e quebra `awk -v` em `netwatch_config_set`.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L271`):
    ```sh
    cleaned="$(printf '%s' "$lbl" | tr '|;\r\n\t"' '     ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-36)"
    ```
  - Depois:
    ```sh
    cleaned="$(printf '%s' "$lbl" | tr '|;\\\r\n\t"' '       ' | sed 's/  */ /g; s/^ //; s/ $//' | cut -c1-36)"
    ```
  - Impacto: Elimina corrupção de JSON em `status.json` com custo zero.

### `_netwatch_validate_targets()` (`root/usr/lib/ark/modules/netwatch.sh:L275-L305`) — Nota: S
- **O que faz e papel arquitetural:** Valida e normaliza a lista de até 8 alvos no formato `host|label|proto|port;...`, verificando host, rótulo, protocolo (`both|icmp|udp`) e porta (`1..65535`).
- **Contrato / forma correta de chamar:** `$1` = lista bruta separada por `;`; requer `validation.sh` (`valid_uint_range`). Emite lista normalizada e retorna `0`, ou `1` se inválida.
- **Chamadores reais e ordem:** `netwatch_config_set` (`L1856`).
- **Auditoria de engenharia:** POSIX puro, restaura `IFS="$old_ifs"` em **todos** os caminhos de retorno (incluindo erros em L285, L290, L296, L299). Atenção menor: `for entry in $raw` com `IFS=';'` ainda sofre globbing de pathname se `$raw` contiver `*` ou `?` (mitigado por `_netwatch_valid_host` no campo `host`, mas um rótulo contendo `*` seria expandido para arquivos do CWD antes do `cut`!). Usar `set -f` localmente (ou loop com `read`) evita pathname expansion no rótulo.
- **Confronto com upstream:** Comportamento padrão POSIX `sh` word-splitting + pathname expansion em `for x in $var`.
- **Sugestão (se Nota < S):** N/A (Nota S com observação de endurecimento: envolver o loop com `set -f` em subshell para neutralizar `*` no campo `label`).

### `_netwatch_resolve_wan()` (`root/usr/lib/ark/modules/netwatch.sh:L307-L370`) — Nota: D
- **O que faz e papel arquitetural:** Resolve a interface WAN ativa (`wan`, `wan2`, `wan3` ou explícita), seu dispositivo L3 (`pppoe-wan`/`eth1`), porta física base, IP WAN, uptime e IP do gateway/ONT.
- **Contrato / forma correta de chamar:** `$1` = interface requisitada (`auto` ou nome UCI). Lê `ARK_ROOT`. Requer `common.sh` (`get_active_online_wan_dev`, `get_primary_wan_dev`, `ark_wan_base_phys_dev`). Emite `wan_iface|l3_dev|phys_dev|wan_ip|wan_uptime|gw_ip`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1029`).
- **Auditoria de engenharia:**
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** Em L311-L316:
    ```sh
    if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
    	. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
    ```
    Não verifica `[ -n "${ARK_ROOT:-}" ]`! Em produção (`ARK_ROOT` vazio), qualquer processo ou usuário local não privilegiado (ex.: `nobody`, `dnsmasq`, `adguardhome`, `https-dns-proxy` — já que `/tmp` no OpenWrt tem permissão `1777` world-writable) pode criar `/tmp/ark_netwatch_mock_env.sh` e obter **execução arbitrária de shell como `root`** assim que `netwatch-start`, `netwatch-probe-once` ou o daemon fallback rodar! (Note que `devices.sh:L533` corretamente exige `[ -n "${ARK_ROOT:-}" ]` antes de ler mocks em `/tmp`.)
  - Funcional: Em L348 (`jsonfilter -e '@.route[@.target="0.0.0.0"].nexthop'`) e L361/L364 (`ip -4 route show default ... /via/`), em links PPPoE onde a rota default não traz `via` (ou `nexthop=0.0.0.0`), `nw_gw_ip` pode ficar vazio (não extrai o endereço `peer` de `ip -4 addr show dev pppoe-wan`), embora em OpenWrt `ppp-up:L9` normalmente adicione `proto_add_ipv4_route 0.0.0.0 0 "$IPREMOTE"`.
- **Confronto com upstream:**
  - `openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up:L8-L9` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`): `proto_add_ipv4_route 0.0.0.0 0 "$IPREMOTE"` popula `nexthop` na maioria dos casos PPPoE.
  - Permissão `/tmp` (`01777`) definida por `procd`/`base-files` no OpenWrt: arquivos em `/tmp` nunca devem ser executados ou carregados com `.` por `root`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-302`): `. /tmp/ark_netwatch_mock_env.sh` ativo em produção como `root`.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L311-L312`):
    ```sh
    if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
    	. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh" ]; then
    	. "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Impacto: Fecha escalonamento local de privilégio para `root` sem alterar o comportamento em testes sandbox (onde `ARK_ROOT` é sempre definido).

### `_netwatch_probe_icmp()` (`root/usr/lib/ark/modules/netwatch.sh:L372-L395`) — Nota: D
- **O que faz e papel arquitetural:** Executa 1 sonda ICMP (`ping -c 1 -W 1`) opcionalmente vinculada à interface WAN (`-I "$bind_dev"`) e extrai RTT e TTL no formato `OK|<rtt>|<ttl>` ou `DOWN|0|0`.
- **Contrato / forma correta de chamar:** `$1` = host, `$2` = `bind_dev` (opcional). Lê `ARK_ROOT`. Imprime `OK|rtt|ttl` (exit `0`) ou `DOWN|0|0` (exit `1`).
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1142`).
- **Auditoria de engenharia:**
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** L376-L378 executa `"${ARK_ROOT:-}/tmp/ark_mock_icmp_probe"` sem checar `[ -n "${ARK_ROOT:-}" ]` — em produção executa `/tmp/ark_mock_icmp_probe` como `root` se criado por qualquer usuário local em `/tmp` (`1777`).
  - Conformidade positiva com guardrails: respeita AL-ARK-001 (não usa `-i` float no BusyBox `ping`) e AL-ARK-007 (casa tanto `icmp_seq=` quanto `seq=`).
  - Observação (`L3-P2-307`): Não passa `-6` nem invoca `ping6` para alvos IPv6 (em OpenWrt 19.07–21.02 BusyBox `ping` pode exigir `ping6` para IPv6).
- **Confronto com upstream:** BusyBox `ping` (`-c 1 -W 1 -I <dev>`, formato `seq=0 ttl=57 time=4.123 ms`); `/tmp` montado com `mode=01777` em `openwrt/procd` `initd/early.c:L94` (`https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-302`): Execução de `/tmp/ark_mock_icmp_probe` em produção.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L376-L378`):
    ```sh
    if [ -x "${ARK_ROOT:-}/tmp/ark_mock_icmp_probe" ]; then
    	"${ARK_ROOT:-}/tmp/ark_mock_icmp_probe" "$host" "$bind_dev"
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/tmp/ark_mock_icmp_probe" ]; then
    	"${ARK_ROOT}/tmp/ark_mock_icmp_probe" "$host" "$bind_dev"
    ```
  - Impacto: Fecha escalonamento local de privilégio para `root`.

### `_netwatch_now_ms()` (`root/usr/lib/ark/modules/netwatch.sh:L397-L423`) — Nota: S
- **O que faz e papel arquitetural:** Retorna tempo monotônico em milissegundos a partir de `/proc/uptime` usando aritmética pura de shell (zero forks em produção Linux), com fallback `awk` e `_netwatch_now`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; imprime inteiro em ms em stdout, exit `0`.
- **Chamadores reais e ordem:** `_netwatch_probe_udp` (`L537`, `L543`), `root/usr/sbin/ark-netwatchd:L68,L74`.
- **Auditoria de engenharia:** POSIX puro, zero forks no caminho rápido (`read < /proc/uptime`), trata corretamente padding decimal de 1, 2 ou 3 dígitos e uptime < 1s (removendo zeros à esquerda para evitar octal). Muito bem implementado.
- **Confronto com upstream:** `/proc/uptime` emite segundos com 2 casas decimais (`%.2f`, `fs/proc/uptime.c` Linux `v6.12`).
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_probe_udp()` (`root/usr/lib/ark/modules/netwatch.sh:L425-L584`) — Nota: D
- **O que faz e papel arquitetural:** Executa sonda UDP (DNS porta 53, NTP 123, STUN 3478/19302 ou payload genérico) via `ucode` `socket` nativo (Path 1), fallback `uloop` + `nslookup` (quando `ucode-mod-socket` ausente), ou fallback shell `nslookup`/`traceroute` (Path 2 para OpenWrt 19.07–22.03).
- **Contrato / forma correta de chamar:** `$1` = host, `$2` = port, `$3` = `bind_dev` (opcional). Lê `ARK_ROOT`. Imprime `OK|<rtt>|<OK|SERVER_ERR|ICMP_UNREACH>` (exit `0`) ou `DOWN|0|<TIMEOUT|DNS_ERR|SOCK_ERR|CONN_ERR>` (exit `1`).
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1146`).
- **Auditoria de engenharia:**
  - **BUG CRÍTICO COMPROVADO (P0 — `L3-P0-301`):** Em L475-L526 (Path 1, ativo em todo OpenWrt 23.05/24.10/25.12 com `ucode-mod-socket`):
    1. L475 chama `let addrs = socket.addrinfo(host, "" + port, { family: socket.AF_INET, socktype: socket.SOCK_DGRAM });`. Em `jow-/ucode`, `socket.addrinfo()` retorna um array de objetos `AddressInfo` (`{ flags, family, socktype, protocol, addr: { family, address, port }, canonname }`), **onde `address` e `port` ficam dentro de `addrs[0].addr`**, não no objeto raiz `addrs[0]`.
    2. L483 chama **`s.connect(addrs[0])`** em vez de **`s.connect(addrs[0].addr)`**!
    3. Em `ucode` (`lib/socket.c:L748-L840`, `uv_to_sockaddr()`), `addrs[0]` é um `UC_OBJECT` com `family = 2` (`AF_INET`), `port = NULL` (`ucv_to_unsigned(NULL) == 0`, `errno = 0`) e `address = NULL` (`sin_addr` permanece `0.0.0.0`). Assim `connect(sockfd, 0.0.0.0:0)` é invocado no kernel!
    4. No kernel Linux (`net/ipv4/datagram.c:L48` -> `include/net/route.h:L325` -> `net/ipv4/route.c:L2723-L2731`), `ip_route_output_key_hash_rcu()` vê `!fl4->daddr`, **reescreve o destino para `127.0.0.1` (`INADDR_LOOPBACK`) e sobrescreve `fl4->flowi4_oif = LOOPBACK_IFINDEX`** (mesmo quando `SO_BINDTODEVICE` foi aplicado em L480!), fazendo `connect()` retornar `0` (`TCP_ESTABLISHED`) com `inet_dport = 0`!
    5. Em L497, `s.send(pkt)` (cujo retorno nem sequer é verificado!) entra em `udp_sendmsg()` (`net/ipv4/udp.c:L1126-L1135`) no fast-path conectado (`dport == 0` só é rejeitado em sockets não conectados na L1124!) e transmite o pacote DNS/NTP/STUN para **`127.0.0.1:0` (localhost porta 0)**!
    6. O loopback local devolve imediatamente `ICMP_PORT_UNREACH` (`ECONNREFUSED`), `socket.poll(900, [s, socket.POLLIN])` desperta em ~0,2 ms com `POLLERR`, `s.recv(512)` retorna `null` com `s.error() == "Connection refused"`, e **L521-L523 casa `"refused"` e imprime `OK|0.2|ICMP_UNREACH`!**
    7. **Consequência prática:** 100% das sondas UDP executadas pelo caminho shell (`netwatch-probe-once`, o 1º tick de `netwatch-start` e todo o daemon fallback) **jamais enviam pacotes à internet e reportam falso positivo `OK` de 0,2 ms até com o cabo WAN desconectado!**
    8. Ademais, L475 força `family: socket.AF_INET` (quebrando alvos IPv6 aceitos por `_netwatch_valid_host`).
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** L430-L432 executa `"${ARK_ROOT:-}/tmp/ark_mock_udp_probe"` sem checar `[ -n "${ARK_ROOT:-}" ]` (LPE local para `root` via `/tmp` world-writable).
  - Conformidade parcial com AL-ARK-026: L498 usa a assinatura correta `socket.poll(900, [s, socket.POLLIN])` (timeout primeiro) e L502 checa `!ready[0][1]` (`revents == 0` no timeout) — correto!
  - Observação menor (L450-L465): No fallback `!socket` (`port == 53`), grava saída em `/tmp/nw_u53_<safe_h>_<sec>_<nsec>.tmp` e executa `system("kill -9 " + c_pid)` (embora `host` seja validado por `/^[A-Za-z0-9.:_-]+$/` em L444 e `c_pid` seja inteiro; `kill -9` poderia ser substituído por `proc.kill(9)` ou `uloop` direto se suportado).
- **Confronto com upstream:**
  - `jow-/ucode` `master` `lib/socket.c:L1505-L1516, L748-L840, L2873-L2915, L3613-L3650` (`https://raw.githubusercontent.com/jow-/ucode/master/lib/socket.c`): `st_addrinfo` aninha `SocketAddress` no membro `.addr`; `uv_to_sockaddr()` busca `address`/`port` na raiz do objeto passado.
  - Linux `v6.12` `net/ipv4/datagram.c:L19-L89` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/datagram.c?h=v6.12`), `include/net/route.h:L315-L334` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/route.h?h=v6.12`), `net/ipv4/route.c:L2723-L2731` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/route.c?h=v6.12`) e `net/ipv4/udp.c:L1122-L1136` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/udp.c?h=v6.12`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-301` + `L3-P0-302`): Passar `addrs[0].addr` (e checar retorno de `s.send(pkt)` e `addr.family`) + guardar mock atrás de `[ -n "${ARK_ROOT:-}" ]`.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L430-L433, L475-L498`):
    ```sh
    if [ -x "${ARK_ROOT:-}/tmp/ark_mock_udp_probe" ]; then
    	"${ARK_ROOT:-}/tmp/ark_mock_udp_probe" "$host" "$port" "$bind_dev"
    	return $?
    fi
    ...
    let addrs = socket.addrinfo(host, "" + port, { family: socket.AF_INET, socktype: socket.SOCK_DGRAM });
    if (!addrs || !length(addrs)) { printf("DOWN|0|DNS_ERR\n"); exit(1); }
    let s = socket.create(socket.AF_INET, socket.SOCK_DGRAM);
    ...
    if (s.connect(addrs[0]) != true) { s.close(); printf("DOWN|0|CONN_ERR\n"); exit(1); }
    ...
    s.send(pkt);
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/tmp/ark_mock_udp_probe" ]; then
    	"${ARK_ROOT}/tmp/ark_mock_udp_probe" "$host" "$port" "$bind_dev"
    	return $?
    fi
    ...
    let fam = (index(host, ":") >= 0) ? socket.AF_INET6 : socket.AF_INET;
    let addrs = socket.addrinfo(host, "" + port, { family: fam, socktype: socket.SOCK_DGRAM });
    if (!addrs || !length(addrs) || !addrs[0].addr) { printf("DOWN|0|DNS_ERR\n"); exit(1); }
    let s = socket.create(addrs[0].family || fam, socket.SOCK_DGRAM);
    ...
    if (s.connect(addrs[0].addr) != true) { s.close(); printf("DOWN|0|CONN_ERR\n"); exit(1); }
    ...
    if (s.send(pkt) <= 0) { s.close(); printf("DOWN|0|SEND_ERR\n"); exit(1); }
    ```
  - Impacto: Restaura 100% da integridade das sondas UDP no caminho shell (eliminando o falso positivo de localhost `0.2ms ICMP_UNREACH`), adiciona suporte a IPv6 e fecha LPE local em `/tmp`.

### `_netwatch_read_wan_counters()` (`root/usr/lib/ark/modules/netwatch.sh:L586-L628`) — Nota: D
- **O que faz e papel arquitetural:** Lê contadores sysfs da interface WAN L3 (`rx_bytes`, `tx_bytes`, `rx_dropped`) e física (`carrier`, `carrier_changes`, `rx_crc_errors`, `speed`), compensando bypass de offload híbrido (`ark-hybrid-offload.nft`) em `pppoe-*`.
- **Contrato / forma correta de chamar:** `$1` = `l3_dev`, `$2` = `phys_dev`. Lê `ARK_ROOT`. Emite `rx|tx|car|car_chg|crc|drop|spd` em stdout, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1071`).
- **Auditoria de engenharia:**
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** L591-L593 faz `. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"` sem checar `[ -n "${ARK_ROOT:-}" ]` — escalonamento local de privilégio para `root` em produção via `/tmp`.
  - Pontos positivos: zero forks (`read -r < /sys/class/net/...`), compensação de bytes PPPoE sob offload híbrido (`L611-L618`, subtrai 8 bytes por pacote PPPoE), sanitização numérica de todas as 7 colunas. Observação menor: em L615-L616, se o `phys_dev` também usa VLAN 802.1Q ou encapsulamento misto, o overhead real de L2 pode variar 4 bytes, aceitável como estimativa de throughput.
- **Confronto com upstream:** `/sys/class/net/<dev>/statistics/*` e `/sys/class/net/<dev>/{carrier,carrier_changes,speed}` do kernel Linux `v6.12` (`https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`); `/tmp` `01777` em `openwrt/procd` `initd/early.c:L94` (`https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-302`): `. /tmp/ark_netwatch_mock_env.sh` ativo em produção.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L591-L593`):
    ```sh
    if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
    	local nw_rx_bytes nw_tx_bytes nw_carrier nw_carrier_changes nw_rx_crc_errors nw_rx_dropped nw_link_speed
    	. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh" ]; then
    	local nw_rx_bytes nw_tx_bytes nw_carrier nw_carrier_changes nw_rx_crc_errors nw_rx_dropped nw_link_speed
    	. "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Impacto: Fecha LPE local para `root`.

### `_netwatch_sqm_limits_kbps()` (`root/usr/lib/ark/modules/netwatch.sh:L630-L650`) — Nota: D
- **O que faz e papel arquitetural:** Lê os tetos de download e upload (kbps) da primeira fila SQM habilitada em `/etc/config/sqm` para detectar saturação de banda (80% do limite -> classificação `LOCAL_BUFFERBLOAT`).
- **Contrato / forma correta de chamar:** `$1` = `wan_iface` (parâmetro recebido mas não utilizado na filtragem da fila SQM). Lê `ARK_ROOT`. Imprime `dl|ul`, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1048`).
- **Auditoria de engenharia:**
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** L633-L635 executa `. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"` sem guarda `[ -n "${ARK_ROOT:-}" ]` — LPE local para `root` em produção.
  - Funcional (menor): Em Multi-WAN com SQM em `wan` e `wan2`, `$wan_iface` é ignorado e L645 retorna a primeira seção `sqm` habilitada com `interface` não vazio (mesmo que pertença a outra WAN).
- **Confronto com upstream:** Schema UCI de `sqm-scripts` (`config queue`, opções `enabled`, `interface`, `download`, `upload` em `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`); `/tmp` `01777` em `openwrt/procd` `initd/early.c:L94` (`https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-302`): `. /tmp/ark_netwatch_mock_env.sh` sem checar `ARK_ROOT`.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L633-L635`):
    ```sh
    if [ -f "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh" ]; then
    	local nw_sqm_dl_kbps nw_sqm_ul_kbps
    	. "${ARK_ROOT:-}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -f "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh" ]; then
    	local nw_sqm_dl_kbps nw_sqm_ul_kbps
    	. "${ARK_ROOT}/tmp/ark_netwatch_mock_env.sh"
    ```
  - Impacto: Fecha LPE local para `root`.

### `_netwatch_target_key()` (`root/usr/lib/ark/modules/netwatch.sh:L652-L654`) — Nota: S
- **O que faz e papel arquitetural:** Gera chave de nome de arquivo segura (`[A-Za-z0-9_]`, até 48 chars) para armazenar estado e janela p95 de cada alvo em `state/t_<key>.{state,win}`.
- **Contrato / forma correta de chamar:** `$1` = string identificadora (`${host}_${port}`); imprime chave segura, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1181`).
- **Auditoria de engenharia:** POSIX puro, bloqueia path traversal substituindo caracteres não alfanuméricos por `_`.
- **Confronto com upstream:** `tr -c` e `cut -c` são POSIX e suportados no BusyBox.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_update_p95()` (`root/usr/lib/ark/modules/netwatch.sh:L656-L668`) — Nota: A
- **O que faz e papel arquitetural:** Anexa nova amostra de RTT à janela deslizante de 30 amostras (`win_file`), trunca para 30 linhas via `tail`+`mv` atômico e calcula o 95º percentil em AWK.
- **Contrato / forma correta de chamar:** `$1` = `win_file`, `$2` = valor numérico de latência. Imprime p95 com 1 casa decimal (`%.1f`), exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1318`, `L1320`).
- **Auditoria de engenharia:** POSIX puro, `mv` atômico por `$$`. Observação: quando `netwatch_collect_tick:L1320` passa `"0"` durante falhas, a função aceita e insere `0` na janela (defeito do chamador em `L3-P1-306`). Além disso, executa 2 forks (`tail`, `awk`) por alvo a cada segundo no modo shell.
- **Confronto com upstream:** BusyBox `tail`/`awk` padrão.
- **Sugestão (se Nota < S):** Ignorar valores `<= 0` ao ordenar (`$1 + 0 > 0 { a[++n] = $1 + 0 }`) para que falhas nunca diluam o p95, mesmo se o chamador enviar `0`.

### `_netwatch_run_ondrop_trace()` (`root/usr/lib/ark/modules/netwatch.sh:L670-L693`) — Nota: D
- **O que faz e papel arquitetural:** Executa `traceroute -4` até 10 saltos sob queda persistente (cooldown 10 min) e registra o último salto responsivo em `${ram_dir}/last_trace.txt`.
- **Contrato / forma correta de chamar:** `$1` = `host`, `$2` = `bind_dev`, `$3` = `ram_dir`. Lê `ARK_ROOT`. Escreve `last_trace.txt`, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1477` síncrono se mock existir, `L1479` assíncrono em produção).
- **Auditoria de engenharia:**
  - **Vulnerabilidade crítica de segurança (P0 — `L3-P0-302`):** L676-L678 executa `"${ARK_ROOT:-}/tmp/ark_mock_traceroute"` sem checar `[ -n "${ARK_ROOT:-}" ]` — LPE local para `root` em produção via `/tmp`.
  - Escrita não atômica em `last_trace.txt` (`>` direto); também hardcoded em `-4` (não traça alvos IPv6, `L3-P2-307`).
- **Confronto com upstream:** BusyBox `traceroute` (`-4 -n -q 1 -w 1 -m 10 -i <dev>`, `mirror/busybox` `networking/traceroute.c:L343-L345`, `https://raw.githubusercontent.com/mirror/busybox/master/networking/traceroute.c`); `/tmp` `01777` em `openwrt/procd` `initd/early.c:L94` (`https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-302`): Execução de `/tmp/ark_mock_traceroute` em produção.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L676-L678`):
    ```sh
    if [ -x "${ARK_ROOT:-}/tmp/ark_mock_traceroute" ]; then
    	out="$("${ARK_ROOT:-}/tmp/ark_mock_traceroute" "$host" "$bind_dev" 2>/dev/null || true)"
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/tmp/ark_mock_traceroute" ]; then
    	out="$("${ARK_ROOT}/tmp/ark_mock_traceroute" "$host" "$bind_dev" 2>/dev/null || true)"
    ```
  - Impacto: Fecha LPE local para `root`.

### `_netwatch_append_minute()` (`root/usr/lib/ark/modules/netwatch.sh:L695-L765`) — Nota: C
- **O que faz e papel arquitetural:** Agrega amostras de 1 segundo em buckets de 1 minuto (`minute.csv`, 9 colunas), mantendo severidade de pior caso (helper AWK `sev()` L714-L718), média positiva de latência, pico de jitter, perda média, total de amostras e quedas, com corte circular em `min_max`.
- **Contrato / forma correta de chamar:** `$1`=`ram_dir`, `$2`=`min_max`, `$3`=`now`, `$4`=`code`, `$5`=`icmp_ms`, `$6`=`udp_ms`, `$7`=`jit_ms`, `$8`=`loss_pct`, `$9`=`icmp2_ms` (opcional, default `0`). Atualiza `${ram_dir}/minute.csv`, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1445`). Todos os 9 argumentos conferem.
- **Auditoria de engenharia:**
  - Matemática da agregação: Bem pensada (L727-L745 calcula média apenas sobre amostras com latência positiva para evitar que 1 timeout zere a média do minuto inteiro; L725 preserva o código de severidade mais alto no minuto).
  - **Defeito de performance e corrida (P1 — `L3-P1-306`):** Em L754-L756:
    ```sh
    sed '$d' "$minute_file" > "${minute_file}.tmp.$$" 2>/dev/null || : > "${minute_file}.tmp.$$"
    mv "${minute_file}.tmp.$$" "$minute_file" 2>/dev/null || true
    printf '%s\n' "$out_row" >> "$minute_file"
    ```
    1. A **cada tick de 1 segundo** (59 vezes por minuto), `sed '$d'` lê e reescreve o arquivo `minute.csv` **inteiro** (até 43.200 linhas / ~2,5 MB no tier USB ou 10.080 linhas / ~600 KB no tier high), causando custo O(N)/s de CPU e tmpfs!
    2. Há uma **janela de corrida** entre `mv` (arquivo sem o minuto atual) e `printf >>`: leitores concorrentes (`netwatch_history_json`) veem o minuto corrente desaparecer intermitentemente! (Deveria escrever `out_row` no `.tmp.$$` **antes** do `mv`, ou manter o minuto aberto em `state/cur_minute.row` e só anexar a `minute.csv` na virada do minuto!)
- **Confronto com upstream:** Operações atômicas em `tmpfs` POSIX exigem escrever todo o novo conteúdo no arquivo temporário antes de `rename(2)` (`mv`), conforme `https://openwrt.org/docs/guide-user/base-system/uci` e POSIX `rename(2)`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-306`): Reescrita O(N) a cada 1s e janela não-atômica entre `mv` e `>>`.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L754-L756`):
    ```sh
    sed '$d' "$minute_file" > "${minute_file}.tmp.$$" 2>/dev/null || : > "${minute_file}.tmp.$$"
    mv "${minute_file}.tmp.$$" "$minute_file" 2>/dev/null || true
    printf '%s\n' "$out_row" >> "$minute_file"
    ```
  - Depois (mínimo atômico; idealmente separar o bucket em curso em `state/cur_minute.csv` e só fazer append ao `minute.csv` na troca de minuto):
    ```sh
    { sed '$d' "$minute_file" 2>/dev/null || true; printf '%s\n' "$out_row"; } > "${minute_file}.tmp.$$" 2>/dev/null \
    	&& mv "${minute_file}.tmp.$$" "$minute_file" 2>/dev/null || rm -f "${minute_file}.tmp.$$" 2>/dev/null || true
    ```
  - Impacto: Elimina a janela de corrida imediatamente; mover o minuto em aberto para um arquivo próprio de 1 linha reduz em ~60x o I/O e CPU do modo shell.

### `_netwatch_write_status_json()` (`root/usr/lib/ark/modules/netwatch.sh:L767-L963`) — Nota: A
- **O que faz e papel arquitetural:** Serializa o snapshot completo de estado do NetWatch (`/tmp/ark-netwatch/status.json`) usando caches curtos (`status_cfg.cache`, `ram_bytes.cache`, `events_json.cache`) e escrita atômica via `.tmp.$$` + `mv`.
- **Contrato / forma correta de chamar:** 12 argumentos posicionais (`$1..$12`: `ram_dir`, `tier_info`, `now`, `running`, `completed`, `verdict_code`, `verdict_text`, `wan_iface`, `wan_rx_mbps`, `wan_tx_mbps`, `targets_json`, `trace_hint`). Requer `common.sh` (`json_escape`, `json_bool_value`). Escreve `status.json`, exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1042`, `L1549`), `netwatch_status_json` (`L1646`), `netwatch_stop` (`L1958`). Todas as chamadas passam exatamente os 12 argumentos na ordem correta.
- **Auditoria de engenharia:** POSIX puro, bom uso de caches com TTL de 10s e assinatura `linhas|bytes` para `events_json.cache`, saída JSON estruturada com identação compatível com `ark-netwatchd.uc:L870-L908`, `mv` atômico em L962. Observação menor: L880 usa `IFS="$(printf '\t')"` com `read -r`; se `e_tr` (12º campo) contiver `\t` ou se um campo intermediário estiver vazio em TSV, no POSIX `read` tabs consecutivos são **colapsados** quando `IFS` contém apenas whitespace (`\t`)! (Se `e_wan` ou `e_sum` ficar vazio, os campos subsequentes deslocam à esquerda). No código atual todos os campos até `e_sum` têm fallback não-vazio, mitigando o colapso, mas vale atenção.
- **Confronto com upstream:** Regra POSIX `sh` `IFS` whitespace collapsing (`IEEE Std 1003.1`, Field Splitting).
- **Sugestão (se Nota < S):** Documentar invariante de campos não-vazios em `events.tsv` (ou serializar eventos fechados em AWK usando `split(line, f, "\t")`, que nunca colapsa delimitadores consecutivos).

### `netwatch_collect_tick()` (`root/usr/lib/ark/modules/netwatch.sh:L965-L1551`) — Nota: C
- **O que faz e papel arquitetural:** Executa 1 ciclo completo de coleta (1s): lê ambiente (com cache de 15s), calcula throughput/saturação WAN e eventos físicos/PPPoE, dispara sondas ICMP+UDP em paralelo para todos os alvos + gateway, computa jitter RFC 3550 (EWMA 1/16), perda recente (janela 60s), p95, classifica causa-raiz forense (`LOCAL_LINK_FLAP`, `PPPOE_SESSION_RESET`, `ONT_GATEWAY_DOWN`, `ISP_OUTAGE`, `UDP_THROTTLE_CGNAT`, `LOCAL_BUFFERBLOAT`, `ROUTE_SHIFT`, `TARGET_ONLY`, `DEGRADED`, `HEALTHY`), atualiza séries `fine.csv`/`minute.csv`/incidentes, invoca `ark_pppoe_passive_mtu_heal` a cada 15s em PPPoE, verifica expiração por tempo e grava `status.json`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`, `ARK_NETWATCH_TEST_ENV_CACHE`, `ARK_NETWATCH_PASSIVE_PMTUD`, `ARK_LIB_DIR`. Requer `common.sh`, `validation.sh`. Sem lock próprio sobre `${ram_dir}`.
- **Chamadores reais e ordem:** `netwatch_start` (`L1932`), `handle_netwatch` (`netwatch-probe-once`, `L2116`), `root/usr/sbin/ark-netwatchd:L35,L69`.
- **Auditoria de engenharia:**
  - **Propaga P0s (`L3-P0-301` e `L3-P0-302`):** Chama `_netwatch_resolve_wan`, `_netwatch_probe_icmp`, `_netwatch_probe_udp`, `_netwatch_read_wan_counters`, `_netwatch_sqm_limits_kbps` e `_netwatch_run_ondrop_trace` (e L1476 também testa `[ -x "${ARK_ROOT:-}/tmp/ark_mock_traceroute" ]` sem checar `[ -n "${ARK_ROOT:-}" ]`).
  - **Defeito de concorrência (P1 — `L3-P1-306`):** `netwatch-probe-once` (readonly, sem `ark_mutation.lock`) e `netwatch_start:L1932` executam `netwatch_collect_tick` em shell **simultaneamente** com `ark-netwatchd.uc` se o daemon já estiver ativo! Ambos escrevem em `status.json`, `fine.csv`, `minute.csv`, `events.tsv`, `state/open_incident.state`, `state/wan.prev` e `state/p_*.icmp` (L1128 faz `rm -f "${state_dir}/p_"*.icmp "${state_dir}/p_"*.udp`, podendo apagar arquivos temporários de uma execução paralela!).
  - **Defeito estatístico (P1 — `L3-P1-306`):** Em L1317-L1321:
    ```sh
    if [ "$tick_failed" = "0" ] && [ "$is_ref_pos" = "1" ]; then
    	p95_ms="$(_netwatch_update_p95 "$win_file" "$ref_ms")"
    elif [ -s "$win_file" ]; then
    	p95_ms="$(_netwatch_update_p95 "$win_file" "0")"
    fi
    ```
    Durante uma queda (`tick_failed=1`), insere `"0"` na janela de 30 amostras de latência (`win_file`), **diluindo o `p95_ms` para `0.0`** à medida que a queda persiste (em vez de ler o último p95 sem poluir a janela com zeros)!
  - **Custo de CPU/forks no modo fallback shell:** Em cada tick de 1s com 2 alvos + gateway, o loop shell dispara ~35–50 forks (`subshells`, `ping`, `ucode`, `awk` por alvo, `tail`+`mv` no p95, `sed '$d'` no `minute.csv`, `wc`, `cat`). Em roteadores MIPS/ARM de 1–2 núcleos (quando `ucode` não existe no OpenWrt 19.07–22.03), isso consome CPU significativa (motivo pelo qual `ark-netwatchd.uc` foi introduzido para 23.05+, mas `netwatch-probe-once` e o 1º tick de `netwatch-start` ainda executam esse caminho shell!).
  - Pontos positivos: cálculo de jitter segue RFC 3550 Seção 6.4.1 (`J = J + (|D| - J) / 16`), supressão de falsos alarmes nos primeiros 90s pós-boot (L1036), separação inteligente de `PPPOE_SESSION_RESET` vs `ISP_OUTAGE` (L1429-L1436).
- **Confronto com upstream:** RFC 3550 Seção 6.4.1 (fórmula de jitter `1/16`, `https://www.rfc-editor.org/rfc/rfc3550.txt`); `openwrt/procd` `initd/early.c:L94` (`https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`) para `/tmp` `01777`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-306` + `L3-P0-302`): Poluição do p95 com `"0"`, mock sem guarda de `ARK_ROOT` em L1476, e falta de lock/exclusão contra execuções paralelas.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L1317-L1321, L1476`):
    ```sh
    if [ "$tick_failed" = "0" ] && [ "$is_ref_pos" = "1" ]; then
    	p95_ms="$(_netwatch_update_p95 "$win_file" "$ref_ms")"
    elif [ -s "$win_file" ]; then
    	p95_ms="$(_netwatch_update_p95 "$win_file" "0")"
    fi
    ...
    if [ -x "${ARK_ROOT:-}/tmp/ark_mock_traceroute" ]; then
    ```
  - Depois:
    ```sh
    if [ "$tick_failed" = "0" ] && [ "$is_ref_pos" = "1" ]; then
    	p95_ms="$(_netwatch_update_p95 "$win_file" "$ref_ms")"
    elif [ -s "$win_file" ]; then
    	p95_ms="$(awk '{a[NR]=$1} END{if(NR==0){printf "0.0";exit} for(i=1;i<=NR;i++)for(j=i+1;j<=NR;j++)if(a[i]>a[j]){t=a[i];a[i]=a[j];a[j]=t} idx=int(NR*0.95);if(idx<1)idx=1;printf "%.1f",a[idx]}' "$win_file" 2>/dev/null || printf '0.0')"
    fi
    ...
    if [ -n "${ARK_ROOT:-}" ] && [ -x "${ARK_ROOT}/tmp/ark_mock_traceroute" ]; then
    ```
  - Impacto: Preserva acurácia do p95 durante quedas e fecha o hook de `/tmp` em produção; ademais, usar arquivos temporários com `$$` (`p_$$_${p_idx}.icmp`) impede colisão entre chamadas simultâneas.

### `netwatch_flush_persist()` (`root/usr/lib/ark/modules/netwatch.sh:L1553-L1577`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza buffers em RAM do daemon `ucode` (`_netwatch_sync_daemon_ram`) e salva snapshot compactado (`snapshot.tar.gz`) de forma atômica no `persist_dir` (USB ou `/etc/ark_netwatch`) quando `can_persist=1` e overlay > 2048 KB.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; respeita tier de armazenamento e piso de 2 MB livre em overlay. Exit `0`.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1546`), `netwatch_stop` (`L1950`), `handle_netwatch` (`netwatch-flush`, `L2126`), `root/usr/sbin/ark-netwatchd:L28,L39,L72`, `root/etc/init.d/ark-netwatch:L32`.
- **Auditoria de engenharia:** POSIX puro, protege flash contra esgotamento (`overlay_kb <= 2048` aborta), escrita atômica `.tmp` + `mv`, usa `COPYFILE_DISABLE=1` (boa prática macOS/APFS). Observação menor: em L1570-L1571, se nenhum dos 4 arquivos (`minute.csv`, `fine.csv`, `events.tsv`, `status.json`) existir, `tar -czf ... -C "$ram_dir"` recebe zero operandos (retorna erro suprimido por `2>/dev/null || true`, mas cria arquivo vazio limpo pelo `rm -f` em L1575). Melhor checar `[ -n "$files" ] || return 0` antes de invocar `tar`.
- **Confronto com upstream:** BusyBox `tar -czf` padrão do OpenWrt.
- **Sugestão (se Nota < S):** Guardar a lista de arquivos existentes em `local files` e retornar `0` se vazia antes de chamar `tar` (evita fork inútil e erro silencioso em diretórios limpos).

### `netwatch_restore_persist()` (`root/usr/lib/ark/modules/netwatch.sh:L1579-L1591`) — Nota: S
- **O que faz e papel arquitetural:** Restaura `snapshot.tar.gz` para `/tmp/ark-netwatch` caso `minute.csv` ainda esteja vazio (ex.: pós-reboot), invalidando caches de JSON/RAM em `state/`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; idempotente (sai `0` imediatamente se `minute.csv` já for não-vazio).
- **Chamadores reais e ordem:** `netwatch_status_json` (`L1634`), `root/usr/sbin/ark-netwatchd:L61`.
- **Auditoria de engenharia:** POSIX puro, idempotente, invalida corretamente os 3 arquivos de cache em `state/` após extrair o snapshot.
- **Confronto com upstream:** BusyBox `tar -xzf` padrão.
- **Sugestão (se Nota < S):** N/A.

### `_netwatch_daemon_running()` (`root/usr/lib/ark/modules/netwatch.sh:L1593-L1603`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se o daemon NetWatch está em execução checando o PID gravado em `${ARK_ROOT}/tmp/ark-netwatch/daemon.pid` ou `/var/run/ark-netwatchd.pid` via `kill -0`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`; retorna `0` se ativo, `1` caso contrário.
- **Chamadores reais e ordem:** `netwatch_collect_tick` (`L1038`, `L1067`), `netwatch_status_json` (`L1644`).
- **Auditoria de engenharia:** **Defeito menor (`L3-P2-307`):** Diferentemente de `_netwatch_sync_daemon_ram:L1612-L1616`, não valida `/proc/${pid}/comm` (ou `/proc/${pid}/cmdline`) contra reciclagem de PID após crash abrupto (se o sistema reutilizar o PID obsoleto para outro processo, reportará `running=1` falsamente). Além disso, se `ARK_ROOT` está definido (teste sandbox) e `${ARK_ROOT}/tmp/ark-netwatch/daemon.pid` não existe, L1596 faz fallback para `/var/run/ark-netwatchd.pid` do **host**!
- **Confronto com upstream:** `openwrt/procd` `initd/early.c:L98` (`/tmp/run` `0755`, `https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`) e `/proc/<pid>/comm` no Linux `procfs`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-307`): Reutilização de PID e vazamento para `/var/run` do host em sandbox.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L1595-L1601`):
    ```sh
    pid_file="${ARK_ROOT:-}/tmp/ark-netwatch/daemon.pid"
    [ -f "$pid_file" ] || pid_file="/var/run/ark-netwatchd.pid"
    if [ -r "$pid_file" ]; then
    	read -r pid < "$pid_file" 2>/dev/null || pid=""
    	case "$pid" in ''|*[!0-9]*) return 1 ;; esac
    	kill -0 "$pid" 2>/dev/null && return 0
    fi
    ```
  - Depois:
    ```sh
    if [ -n "${ARK_ROOT:-}" ]; then
    	pid_file="${ARK_ROOT}/tmp/ark-netwatch/daemon.pid"
    else
    	pid_file="/var/run/ark-netwatchd.pid"
    	[ -f "$pid_file" ] || pid_file="/tmp/ark-netwatch/daemon.pid"
    fi
    if [ -r "$pid_file" ]; then
    	read -r pid < "$pid_file" 2>/dev/null || pid=""
    	case "$pid" in ''|*[!0-9]*) return 1 ;; esac
    	if kill -0 "$pid" 2>/dev/null; then
    		if [ -z "${ARK_ROOT:-}" ] && [ -r "/proc/${pid}/comm" ]; then
    			local comm=""
    			read -r comm < "/proc/${pid}/comm" 2>/dev/null || comm=""
    			case "$comm" in ucode|ark-netwatchd*|sh|ash) return 0 ;; *) return 1 ;; esac
    		fi
    		return 0
    	fi
    fi
    ```
  - Impacto: Evita falso positivo por PID reciclado e isola sandbox do host.

### `_netwatch_sync_daemon_ram()` (`root/usr/lib/ark/modules/netwatch.sh:L1605-L1623`) — Nota: S
- **O que faz e papel arquitetural:** Se o daemon `ark-netwatchd.uc` estiver rodando, envia `SIGUSR1` para forçar descarga síncrona dos ring buffers em memória para `tmpfs` (`/tmp/ark-netwatch/*`) e aguarda até ~155 ms pelo aparecimento de `state/flush.stamp`.
- **Contrato / forma correta de chamar:** Sem argumentos; no-op se `ARK_ROOT` estiver definido ou se o processo em `/var/run/ark-netwatchd.pid` não for `ucode`/`ark-netwatchd.u*`. Exit `0`.
- **Chamadores reais e ordem:** `netwatch_flush_persist` (`L1555`), `netwatch_history_json` (`L1653`), `netwatch_export_csv` (`L1984`).
- **Auditoria de engenharia:** Muito bem projetada: valida `/proc/${pid}/comm` antes de enviar `SIGUSR1` (impedindo matar um processo errado com `SIGUSR1`, cuja ação default é `Term`), usa espera sub-segundo via `uloop.timer` sem BusyBox `sleep` float (respeitando AL-ARK-001/AL-ARK-025) e casa perfeitamente com `ark-netwatchd.uc:L1574-L1576` (`uloop.signal("SIGUSR1", ...)`).
- **Confronto com upstream:** `jow-/ucode` `lib/uloop.c` (`uloop.signal`, `uloop.timer` em milissegundos).
- **Sugestão (se Nota < S):** N/A — exemplar.

### `netwatch_status_json()` (`root/usr/lib/ark/modules/netwatch.sh:L1625-L1649`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o JSON de status atual do NetWatch (fast-path: lê `/tmp/ark-netwatch/status.json` se existir; caso contrário tenta restaurar snapshot persistido ou sintetiza estado `IDLE`).
- **Contrato / forma correta de chamar:** Sem argumentos; read-only (sem `ark_mutation.lock`). Imprime JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `netwatch_config_set` (`L1894`), `netwatch_start` (`L1937`), `netwatch_stop` (`L1960`), `netwatch_clear` (`L1980`), `handle_netwatch` (`netwatch-status`, `L2101`; `netwatch-probe-once`, `L2117`). Chamado periodicamente pela UI (`src/modules/netwatch.js:L1673`).
- **Auditoria de engenharia:** Fast-path extremamente eficiente (1 `cat` quando `status.json` existe), porém herda o side-effect `L3-P2-304` por chamar `netwatch_ensure_config` (L1626) antes mesmo de verificar `[ -s "$status_file" ]` (causando 3–4 forks de `uci get` em **cada** poll da UI, quando deveria checar `status.json` primeiro ou pular `netwatch_ensure_config` no fast-path!).
- **Confronto com upstream:** N/A (endpoint interno de telemetria).
- **Sugestão (se Nota < S):** Mover o fast-path `[ -s "$status_file" ] && { cat "$status_file"; return 0; }` para **antes** de `netwatch_ensure_config`, economizando 4 forks de `uci` a cada poll da dashboard!

### `netwatch_history_json()` (`root/usr/lib/ark/modules/netwatch.sh:L1651-L1811`) — Nota: A
- **O que faz e papel arquitetural:** Gera a série temporal reamostrada (em `num_slots` fixos) e a lista de eventos/outages para a janela solicitada (`5m`, `15m`, `1h`, `6h`, `24h`, `7d`) a partir de `fine.csv`/`minute.csv` e `events.tsv`/`open_incident.state`.
- **Contrato / forma correta de chamar:** `$1` = janela (`5m|15m|1h|6h|24h|7d`, default `5m`; `handle_netwatch` passa default `1h`). Read-only (sem `ark_mutation.lock`). Imprime JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-history`, `L2104`) <- `src/modules/netwatch.js:L1676`.
- **Auditoria de engenharia:** POSIX puro; helpers AWK inline `sev()` (L1684), `fmt_lbl()` (L1689) e `ev_type()` (L1770) compatíveis com BusyBox `awk`; preserva severidade de pico por slot, limita eventos a 2000 entradas (L1803) e limpa arquivo temporário `hist_sample.$$` (L1761). Observação menor de performance: L1748-L1760 faz um loop `while read` em shell executando `json_escape` (subshell + `sed`) 2x por slot (150–180 slots = ~300–360 forks) sobre `lbl` (`HH:MM:SS`) e `code` (`HEALTHY`/`ISP_OUTAGE`), quando o próprio AWK já poderia emitir as linhas JSON diretamente (reduzindo ~350 forks por refresh do gráfico!). Herda `L3-P2-304` via `netwatch_ensure_config` em L1652.
- **Confronto com upstream:** BusyBox `awk` padrão (`LC_ALL=C` evita erro de separador decimal por locale).
- **Sugestão (se Nota < S):** Emitir os objetos JSON de `points` e `outages` diretamente no bloco `END` do AWK (evitando 300+ forks de subshell/`json_escape` por consulta de histórico no roteador).

### `netwatch_config_set()` (`root/usr/lib/ark/modules/netwatch.sh:L1813-L1895`) — Nota: C
- **O que faz e papel arquitetural:** Atualiza parâmetros de configuração do NetWatch no UCI (`mode`, `duration_value`, `interval_sec`, `probe_mode`, `wan_iface`, `auto_gateway`, `on_drop_traceroute`, `storage_policy`, `targets`), aplica patch imediato no `status.json`, reinicia o serviço se estiver ativo e devolve o novo `status.json`.
- **Contrato / forma correta de chamar:** `$@` = pares `chave=valor`. Chamado sob `ark_mutation.lock` via `equipe-dashboard-control`. Retorna `2` em erro de validação, `0` em sucesso com JSON em stdout.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-config-set`, `L2107`) <- `src/modules/netwatch.js:L2431,L2575`.
- **Auditoria de engenharia:** **Quatro defeitos reais (`L3-P1-304`):**
  1. **Validação incompatível de `duration_value` (L1827):** `valid_uint_range "$v" 5 604800` rejeita valores `1..4`, mas no modo `hours` (`netwatch_start:L1917`), o intervalo válido é `1..720` horas! Se a UI/CLI enviar `mode=hours duration_value=1` (ou `2`, `3`, `4`) via `netwatch-config-set`, é rejeitado com exit 2!
  2. **Corrupção de JSON via `awk -v` com barra invertida (L1878):** Passa `-v tr="$(json_escape "$tr")"`. Como `_netwatch_sanitize_label` não remove `\`, se um rótulo contiver `\` (ex.: `A\B`), `json_escape` vira `A\\B`, e `awk -v` interpreta `\\` de volta para `\` simples ao atribuir `tr`, gravando `"targets_raw": "1.1.1.1|A\B|both|53"` — **JSON inválido** que quebra `JSON.parse()` no frontend!
  3. **`wan_iface` omitido no patch de `status.json` (L1878-L1888):** Se o usuário alterar `wan_iface=wan2`, `status.json` continua exibindo o `wan_iface` antigo até o próximo tick.
  4. **Mutação parcial UCI em erro de validação (L1823, L1827, L1833, L1839, L1843, L1847, L1850, L1853, L1856):** Retorna `2` no meio do loop `for kv in "$@"` **sem chamar `uci -q revert equipe_dashboard`**, deixando alterações anteriores já aplicadas via `_netwatch_uci_set` presas em `/tmp/.uci/equipe_dashboard` (que serão commitadas silenciosamente na próxima mutação de qualquer outro módulo!).
- **Confronto com upstream:** UCI staged delta em `/tmp/.uci/<pkg>` exige `uci revert <pkg>` ao abortar transação (`https://openwrt.org/docs/guide-user/base-system/uci`); POSIX `awk -v` processa escapes `\` (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/awk.html`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-304`): Rejeição de 1..4 horas, escape quebrado em `awk -v`, falta de `wan_iface` no patch e ausência de `uci revert` em falha.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L1826-L1829, L1878-L1888`):
    ```sh
    duration_value)
    	valid_uint_range "$v" 5 604800 || { echo "Duração inválida: $v" >&2; return 2; }
    	_netwatch_uci_set duration_value "$v"
    	;;
    ...
    awk -v md="$md" ... -v tr="$(json_escape "$tr")" '
    ```
  - Depois:
    ```sh
    # Em cada erro de validacao: uci -q revert equipe_dashboard 2>/dev/null || true; return 2
    duration_value)
    	valid_uint_range "$v" 1 604800 || { uci -q revert equipe_dashboard 2>/dev/null || true; echo "Duração inválida: $v" >&2; return 2; }
    	_netwatch_uci_set duration_value "$v"
    	;;
    ...
    # Passar strings arbitrarias (targets_raw) via ENVIRON["NW_TR"] em vez de -v (awk nao interpreta escapes em ENVIRON)
    # e atualizar tambem "wan_iface" no patch do status.json.
    NW_TR="$(json_escape "$tr")" NW_WI="$(json_escape "$wi")" awk -v md="$md" -v dv="$dv" -v pm="$pm" -v ag="$ag" -v ot="$ot" -v sp="$sp" '
    ...
    /^[[:space:]]*"wan_iface":/ { print "  \"wan_iface\": \"" ENVIRON["NW_WI"] "\","; next }
    /^[[:space:]]*"targets_raw":/ { print "  \"targets_raw\": \"" ENVIRON["NW_TR"] "\","; next }
    { print }
    ' "$status_file" > "${status_file}.tmp.$$" 2>/dev/null && mv "${status_file}.tmp.$$" "$status_file" 2>/dev/null || true
    ```
  - Impacto: Garante atomicidade de transações UCI, suporte completo a 1–4 horas e integridade sintática de `status.json`.

### `netwatch_start()` (`root/usr/lib/ark/modules/netwatch.sh:L1897-L1938`) — Nota: C
- **O que faz e papel arquitetural:** Salva parâmetros opcionais de execução (`mode`, `duration_value`, `wan_iface`, `probe_mode`), calcula `stop_at`, habilita `equipe_dashboard.netwatch.enabled=1`, executa 1 tick imediato síncrono, habilita e reinicia `/etc/init.d/ark-netwatch` e devolve `status.json`.
- **Contrato / forma correta de chamar:** `$1`=`mode`, `$2`=`duration_value`, `$3`=`interval_sec` (ignorado, sempre fixado em `'1'`), `$4`=`wan_iface`, `$5`=`probe_mode`. Chamado sob `ark_mutation.lock`.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-start`, `L2110`) <- `src/modules/netwatch.js:L1713` (`['netwatch-start', mode, dur, '1', wanIf, pMode]`). Ordem dos 5 argumentos bate perfeitamente.
- **Auditoria de engenharia:**
  - **Defeito (`L3-P2-304`):** L1904 grava `[ -n "${4:-}" ] && _netwatch_uci_set wan_iface "$4"` **sem validar** com a regex `^[A-Za-z0-9_.-]{1,24}$` (diferente de `netwatch_config_set:L1843`).
  - **Defeito de corrida (`L3-P1-306`):** L1932 executa `netwatch_collect_tick` em shell **antes** de parar/reiniciar o daemon (`L1935`), e se o daemon `ark-netwatchd.uc` já estiver rodando (ex.: restart com nova config), ambos escrevem simultaneamente em `status.json`, `fine.csv` e `state/*`. Além disso, em produção com `ucode`, o 1º tick de L1932 executa `_netwatch_probe_udp` quebrado (`L3-P0-301`) gerando uma 1ª amostra falsa de `0.2ms ICMP_UNREACH` antes de `ark-netwatchd.uc` assumir!
  - Conformidade com AL-ARK-021: grava `enabled='1'` e commita UCI **antes** de subir o daemon (correto).
- **Confronto com upstream:** OpenWrt `procd` `/etc/init.d/<svc> enable && restart` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`); `jow-/ucode` `lib/socket.c` (`https://raw.githubusercontent.com/jow-/ucode/master/lib/socket.c`).
- **Sugestão (se Nota < S):**
  - Validar `$4` com `^[A-Za-z0-9_.-]{1,24}$`; parar o serviço antigo antes do tick inicial (ou deixar o daemon `ark-netwatchd.uc` recém-iniciado produzir o 1º tick em 10 ms via `uloop.timer(10, collect_tick)` em `ark-netwatchd.uc:L1602` quando `ucode` estiver presente).
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L1904, L1932-L1936`):
    ```sh
    [ -n "${4:-}" ] && _netwatch_uci_set wan_iface "$4"
    ...
    netwatch_collect_tick
    if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-netwatch ]; then
    	/etc/init.d/ark-netwatch enable >/dev/null 2>&1 || true
    	/etc/init.d/ark-netwatch restart >/dev/null 2>&1 || true
    fi
    ```
  - Depois:
    ```sh
    if [ -n "${4:-}" ]; then
    	printf '%s' "$4" | grep -Eq '^[A-Za-z0-9_.-]{1,24}$' && _netwatch_uci_set wan_iface "$4"
    fi
    ...
    if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-netwatch ]; then
    	/etc/init.d/ark-netwatch stop >/dev/null 2>&1 || true
    fi
    netwatch_collect_tick
    if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/ark-netwatch ]; then
    	/etc/init.d/ark-netwatch enable >/dev/null 2>&1 || true
    	/etc/init.d/ark-netwatch start >/dev/null 2>&1 || true
    fi
    ```
  - Impacto: Elimina corrida de escrita entre `netwatch_start` e instância anterior do daemon e impede `wan_iface` inválido no UCI.

### `netwatch_stop()` (`root/usr/lib/ark/modules/netwatch.sh:L1940-L1961`) — Nota: A
- **O que faz e papel arquitetural:** Desativa `equipe_dashboard.netwatch.enabled=0`, para o daemon procd, faz flush de persistência, atualiza `enabled`/`running` para `false` em `status.json` e retorna o JSON atualizado.
- **Contrato / forma correta de chamar:** Sem argumentos; chamado sob `ark_mutation.lock`. Imprime `status.json`, exit `0`.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-stop`, `L2113`) <- `src/modules/netwatch.js:L1696`.
- **Auditoria de engenharia:** POSIX puro, `sed` em L1956 casa o formato identado emitido tanto por `netwatch.sh:L917-L918` quanto por `ark-netwatchd.uc:L862-L863` (`"enabled": true` / `"running": true`). Observação menor: `/etc/init.d/ark-netwatch stop` (L1948) já invoca `/usr/sbin/ark-netwatchd flush` dentro de `stop_service()`, e L1950 chama `netwatch_flush_persist` **uma segunda vez** (dupla escrita de `snapshot.tar.gz` na flash em tiers `mid`/`high`!).
- **Confronto com upstream:** `rc.common:L158` executa `stop_service` dentro de `stop`.
- **Sugestão (se Nota < S):** Evitar a segunda chamada redundante a `netwatch_flush_persist` em L1950 quando `/etc/init.d/ark-netwatch stop` já foi executado com sucesso (poupando 1 ciclo de gravação em flash SPI a cada pausa manual).

### `netwatch_clear()` (`root/usr/lib/ark/modules/netwatch.sh:L1963-L1981`) — Nota: C
- **O que faz e papel arquitetural:** Apaga todos os dados em RAM (`fine.csv`, `minute.csv`, `events.tsv`, `status.json`, `last_trace.txt`, `state/`), remove `snapshot.tar.gz` persistido, envia `SIGHUP` ao daemon para zerar buffers em memória e retorna novo `status.json`.
- **Contrato / forma correta de chamar:** Sem argumentos; chamado sob `ark_mutation.lock`. Imprime JSON em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-clear`, `L2120`) <- `src/modules/netwatch.js:L2646`.
- **Auditoria de engenharia:**
  - **Defeito real (P1 — `L3-P1-305`):** Em L1975-L1979:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && [ -r /var/run/ark-netwatchd.pid ]; then
    	local _clr_pid=""
    	read -r _clr_pid < /var/run/ark-netwatchd.pid 2>/dev/null || _clr_pid=""
    	case "$_clr_pid" in ''|*[!0-9]*) ;; *) kill -HUP "$_clr_pid" 2>/dev/null || true ;; esac
    fi
    ```
    1. **Não valida `/proc/${_clr_pid}/comm`** antes de enviar `SIGHUP` (diferente de `_netwatch_sync_daemon_ram:L1612-L1616`) — se o PID no arquivo estiver obsoleto e reciclado pelo kernel, envia `SIGHUP` a um processo aleatório do sistema!
    2. **Quebra no daemon fallback shell (`root/usr/sbin/ark-netwatchd:L60`):** `ark-netwatchd` registra `trap '_nw_daemon_exit' INT TERM HUP EXIT`! Portanto, em OpenWrt 19.07–22.03 (ou quando `ARK_NETWATCH_FORCE_SH=1`), enviar `SIGHUP` **mata o daemon shell** (forçando respawn do procd após 5s) e dispara `_nw_daemon_exit` -> `netwatch_flush_persist`! Apenas `ark-netwatchd.uc:L1578` trata `SIGHUP` como reset in-memory!
- **Confronto com upstream:** Comportamento de `trap ... HUP` em POSIX/BusyBox `ash` e `uloop.signal("SIGHUP", ...)` em `jow-/ucode` (`https://raw.githubusercontent.com/jow-/ucode/master/lib/socket.c` / `ark-netwatchd.uc:L1578`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-305`): `kill -HUP` sem validar `comm` mata o daemon fallback shell ou um PID reciclado.
  - Antes (`root/usr/lib/ark/modules/netwatch.sh:L1975-L1979`):
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && [ -r /var/run/ark-netwatchd.pid ]; then
    	local _clr_pid=""
    	read -r _clr_pid < /var/run/ark-netwatchd.pid 2>/dev/null || _clr_pid=""
    	case "$_clr_pid" in ''|*[!0-9]*) ;; *) kill -HUP "$_clr_pid" 2>/dev/null || true ;; esac
    fi
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && [ -r /var/run/ark-netwatchd.pid ]; then
    	local _clr_pid="" _clr_comm=""
    	read -r _clr_pid < /var/run/ark-netwatchd.pid 2>/dev/null || _clr_pid=""
    	case "$_clr_pid" in
    		''|*[!0-9]*) ;;
    		*)
    			[ -r "/proc/${_clr_pid}/comm" ] && read -r _clr_comm < "/proc/${_clr_pid}/comm" 2>/dev/null || _clr_comm=""
    			case "$_clr_comm" in
    				ucode|ark-netwatchd.u*) kill -HUP "$_clr_pid" 2>/dev/null || true ;;
    			esac
    			;;
    	esac
    fi
    ```
  - Impacto: Protege processos alheios contra PID reciclado e impede que "Limpar histórico" mate o daemon fallback shell (que já lê os arquivos limpos do `tmpfs` no próximo tick).

### `netwatch_export_csv()` (`root/usr/lib/ark/modules/netwatch.sh:L1983-L2094`) — Nota: A
- **O que faz e papel arquitetural:** Exporta relatório forense em CSV (incidentes + série temporal recente) respeitando um orçamento configurável de bytes (`ARK_NETWATCH_EXPORT_MAX_BYTES`, default 200 KB) para caber no limite de resposta RPC do `ubus`/`rpcd`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_ROOT`, `ARK_NETWATCH_EXPORT_MAX_BYTES`. Read-only. Emite CSV em stdout, exit `0`.
- **Chamadores reais e ordem:** `handle_netwatch` (`netwatch-export`, `L2123`) <- `src/modules/netwatch.js:L2300`.
- **Auditoria de engenharia:** Implementação AWK limpa e rápida (1 único fork; helpers `fmt_hms()` L2005 e `csv_q()` L2015), divisão inteligente de orçamento 50/50 com redistribuição de sobra (L2051-L2059), respeita o teto de stdout do `rpcd` (~256 KB). Observação menor de segurança/UX: `csv_q()` escapa aspas duplas (`""`), mas não neutraliza prefixos de fórmula Excel (`=`, `+`, `-`, `@`) em rótulos definidos pelo usuário caso o CSV seja aberto no Excel/LibreOffice.
- **Confronto com upstream:** `rpcd` `exec` impõe limite de buffer de resposta (tipicamente ~256 KB–512 KB via `ubus`); limitar a 200 KB evita truncamento silencioso.
- **Sugestão (se Nota < S):** Em `csv_q(s)` (L2015), prefixar `'` se `s ~ /^[=+\-@]/` para mitigar CSV/Excel Formula Injection.

### `handle_netwatch()` (`root/usr/lib/ark/modules/netwatch.sh:L2096-L2134`) — Nota: S
- **O que faz e papel arquitetural:** Dispatcher público das 9 ações RPC `netwatch-*` (`netwatch-status`, `netwatch-history`, `netwatch-config-set`, `netwatch-start`, `netwatch-stop`, `netwatch-probe-once`, `netwatch-clear`, `netwatch-export`, `netwatch-flush`).
- **Contrato / forma correta de chamar:** `$1` = ação `netwatch-*`, `$2..` = argumentos específicos da ação. Requer `common.sh`, `logging.sh`, `validation.sh` (carregados por `equipe-dashboard-control:L263-L265`).
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L334-L337`. Todas as 7 ações chamadas por `src/modules/netwatch.js` (`netwatch-status`, `netwatch-history`, `netwatch-stop`, `netwatch-start`, `netwatch-probe-once`, `netwatch-export`, `netwatch-config-set`, `netwatch-clear`) casam exatamente em nome e argumentos.
- **Auditoria de engenharia:** POSIX puro, delegação limpa, saída `1` e mensagem em stderr para comandos desconhecidos.
- **Confronto com upstream:** Padrão modular do dispatcher ARK Router.
- **Sugestão (se Nota < S):** N/A.

---

## 4. `root/etc/init.d/ark-pppoe-early`

`Funções encontradas: 3 | Funções auditadas: 3/3`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-pppoe-early`

### `boot()` (`root/etc/init.d/ark-pppoe-early:L7-L11`) — Nota: B
- **O que faz e papel arquitetural:** Dispara `/usr/sbin/ark-pppoe-padt flush` em background no boot (`START=21`, imediatamente após `S20network`) para encerrar sessões PPPoE zumbis (RFC 2516 PADT) registradas no ledger antes de o BRAS bloquear a nova discagem.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.d/S21ark-pppoe-early boot` via `/etc/rc.common`. Lê `ARK_ROOT`; retorna `0`.
- **Chamadores reais e ordem:** Habilitado em `Makefile:L136,L162`; executado pelo `procd` no estágio `rcS` na prioridade `S21` (logo após `S20network` iniciar `netifd`).
- **Auditoria de engenharia:**
  - Conformidade positiva com AL-ARK-025: executa `flush` **apenas** em `boot()` (não em `start()`), redirecionando stdin/stdout/stderr para `/dev/null` em background para não travar o boot.
  - **Defeito no cabeçalho (`L3-P2-301`, L5):** Declara `USE_PROCD=0`. Em `/etc/rc.common:L121`, o teste é `[ -n "$USE_PROCD" ]` — a string não-vazia `"0"` é avaliada como **VERDADEIRA**, fazendo `rc.common` carregar `/lib/functions/procd.sh` em `S21` e **sobrescrever** as funções `start()` e `stop()` definidas nas linhas 13–19 por wrappers procd! Felizmente `rc.common` não sobrescreve `boot()`, portanto o boot funciona, mas `start`/`restart`/`stop` passam a registrar um serviço procd vazio no `ubus`.
  - **Observação de corrida com `S20network`:** Como `S20network` sobe o `netifd` em `S20` e `S21ark-pppoe-early` roda em background logo após, pode haver disputa com a primeira discagem `pppd`; essa corrida é mitigada pelo próprio `ark-pppoe-padt flush` pulando sessões já vivas em `/proc/net/pppoe` (`skipped_active`, AL-ARK-025).
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L119-L163` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`): `[ -n "$USE_PROCD" ]` ativa procd para **qualquer** valor não-vazio (inclusive `"0"`). RFC 2516 Seção 5.4 (`https://www.rfc-editor.org/rfc/rfc2516.txt`) define o pacote PADT.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-301`): `USE_PROCD=0` ativa erroneamente o modo procd em `rc.common`.
  - Antes (`root/etc/init.d/ark-pppoe-early:L4-L5`):
    ```sh
    START=21
    USE_PROCD=0
    ```
  - Depois:
    ```sh
    START=21
    # Nao definir USE_PROCD (rc.common testa [ -n "$USE_PROCD" ])
    ```
  - Impacto: Elimina carregamento inútil de `procd.sh` no boot `S21` e impede que `start`/`restart` registrem instância vazia no `procd`.

### `start()` (`root/etc/init.d/ark-pppoe-early:L13-L15`) — Nota: B
- **O que faz e papel arquitetural:** No-op intencional para garantir que `/etc/init.d/ark-pppoe-early start` (ou upgrade/restart manual) nunca dispare `ark-pppoe-padt flush` em runtime derrubando sessões ativas (AL-ARK-025).
- **Contrato / forma correta de chamar:** Invocado por `/etc/init.d/ark-pppoe-early start`; retorna `0`.
- **Chamadores reais e ordem:** `rc.common` (porém atualmente **sobrescrito** por `rc.common:L134` devido a `USE_PROCD=0`, ver `L3-P2-301`).
- **Auditoria de engenharia:** Intenção correta (respeita AL-ARK-025), mas anulada pela linha `USE_PROCD=0` (`L3-P2-301`) que substitui `start()` por `rc_procd start_service "$@"`.
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L121-L139` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-301`): `USE_PROCD=0` em L5 sobrescreve `start()` por wrapper procd.
  - Antes (`root/etc/init.d/ark-pppoe-early:L4-L5`): `START=21` + `USE_PROCD=0`
  - Depois: `START=21` (sem definir `USE_PROCD`).
  - Impacto: Restaura o no-op de `start()` sem registrar instância vazia no procd.

### `stop()` (`root/etc/init.d/ark-pppoe-early:L17-L19`) — Nota: B
- **O que faz e papel arquitetural:** No-op de parada para o script one-shot de boot.
- **Contrato / forma correta de chamar:** Invocado por `/etc/init.d/ark-pppoe-early stop`; retorna `0`.
- **Chamadores reais e ordem:** `Makefile:L183` (no `prerm` de remoção do pacote) / `rc.common` (sobrescrito por `USE_PROCD=0`, `L3-P2-301`).
- **Auditoria de engenharia:** Mesmo efeito de `L3-P2-301`: `USE_PROCD=0` substitui `stop()` por `procd_lock; stop_service; procd_kill`.
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L156-L163` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-301`): `USE_PROCD=0` em L5 sobrescreve `stop()` por `procd_lock; stop_service; procd_kill`.
  - Antes (`root/etc/init.d/ark-pppoe-early:L5`): `USE_PROCD=0`
  - Depois: remover a linha `USE_PROCD=0`.
  - Impacto: Mantém `stop()` como no-op leve sem invocar `procd_kill`.

---

## 5. `root/etc/init.d/ark-netwatch`

`Funções encontradas: 3 | Funções auditadas: 3/3`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-netwatch`

### `start_service()` (`root/etc/init.d/ark-netwatch:L8-L28`) — Nota: A
- **O que faz e papel arquitetural:** Inicia o daemon `/usr/sbin/ark-netwatchd run` sob supervisão `procd` (`START=97`, `STOP=12`, `respawn 3600 5 5`) se `equipe_dashboard.netwatch.enabled=1` e o prazo `stop_at` não tiver expirado.
- **Contrato / forma correta de chamar:** Invocado por `rc.common` (`start` / `boot`). Lê UCI `equipe_dashboard.netwatch.{enabled,stop_at}`. Exit `0`.
- **Chamadores reais e ordem:** `netwatch_start` (`netwatch.sh:L1935`), `netwatch_config_set` (`netwatch.sh:L1892`), `Makefile:L139,L165`.
- **Auditoria de engenharia:** Bom uso de `respawn 3600 5 5` (limita a 5 tentativas em 3600s, evitando crash-loop infinito!). Observação menor: em `START=97`, em roteadores sem bateria RTC caso `sysntpd` ainda não tenha sincronizado e `sysfixtime` avance além de `stop_at` antigo, L15 desabilita corretamente sessões temporizadas vencidas; falta `procd_set_param pidfile /var/run/ark-netwatchd.pid` opcional (o próprio daemon já grava o pidfile).
- **Confronto com upstream:** `openwrt/procd` `service/instance.c:L913` (`https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c`): `respawn_threshold=3600`, `respawn_timeout=5`, `respawn_retry=5` limita corretamente crash-loops.
- **Sugestão (se Nota < S):** N/A (Nota A; opcionalmente adicionar `procd_set_param term_timeout 10` caso `netwatch_flush_persist` em USB lento leve > 5s).

### `stop_service()` (`root/etc/init.d/ark-netwatch:L30-L34`) — Nota: S
- **O que faz e papel arquitetural:** Invoca `/usr/sbin/ark-netwatchd flush` antes do `procd_kill` para descarregar buffers RAM do daemon `ucode` (`SIGUSR1`) e gravar `snapshot.tar.gz` com segurança antes do encerramento ou reboot (`STOP=12`).
- **Contrato / forma correta de chamar:** Invocado por `rc.common:L158` antes de `procd_kill`. Exit `0`.
- **Chamadores reais e ordem:** `rc.common:L158` (via `netwatch_stop` e shutdown `K12ark-netwatch`).
- **Auditoria de engenharia:** **Posição arquiteturalmente correta!** Em `rc.common:L156-L163`, `stop_service()` roda **antes** de `procd_kill` — essencial aqui porque `ark-netwatchd flush` envia `SIGUSR1` ao processo `ark-netwatchd.uc` ainda vivo para que ele descarregue seus ring buffers em RAM para `tmpfs` antes de o `tar` gerar o snapshot!
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L156-L163` (`stop()` executa `procd_lock` -> `stop_service` -> `procd_kill` -> `service_stopped`).
- **Sugestão (se Nota < S):** N/A — exemplar.

### `reload_service()` (`root/etc/init.d/ark-netwatch:L36-L39`) — Nota: A
- **O que faz e papel arquitetural:** Implementa `reload` executando `stop` seguido de `start` (reinício completo com flush de persistência).
- **Contrato / forma correta de chamar:** Invocado por `rc.common:L168` (já sob `procd_lock`).
- **Chamadores reais e ordem:** `/etc/init.d/ark-netwatch reload`.
- **Auditoria de engenharia:** Verificado contra `openwrt-24.10/package/system/procd/files/procd.sh:L48-L60`: `procd_lock()` testa `flock -n 1000` antes de abrir o fd, logo a chamada aninhada `reload` -> `procd_lock` -> `reload_service` -> `stop` -> `procd_lock` **não** causa deadlock. Observação menor: não define `service_triggers` para `equipe_dashboard`, o que é aceitável porque `netwatch_config_set` reinicia explicitamente o serviço.
- **Confronto com upstream:** `openwrt-24.10/package/system/procd/files/procd.sh:L48-L60` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`).
- **Sugestão (se Nota < S):** N/A (Nota A).

---

## 6. `root/etc/init.d/ark-autowan`

`Funções encontradas: 3 | Funções auditadas: 3/3`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-autowan`

### `start_service()` (`root/etc/init.d/ark-autowan:L10-L20`) — Nota: B
- **O que faz e papel arquitetural:** Sobe o daemon `/usr/sbin/ark-autowan-daemon` via `procd` (`START=95`, `STOP=10`) quando `network.autowan.enabled=1`.
- **Contrato / forma correta de chamar:** Invocado por `rc.common` (`start` / `boot` / `reload`). Lê UCI `network.autowan.enabled`. Exit `0`.
- **Chamadores reais e ordem:** `procd` boot/reload; `network.sh` / `network_ipv6_mwan.sh` (toggles AutoWAN).
- **Auditoria de engenharia:**
  - **Defeito (`L3-P1-307`):** L16 define `procd_set_param respawn 3600 5 0`. O 3º parâmetro (`respawn_retry=0`) instrui o `procd` a reiniciar o daemon **infinitamente** a cada 5 segundos se houver erro de sintaxe, dependência quebrada ou saída prematura — gerando consumo contínuo de CPU e spam no `logread` sem jamais desistir!
  - POSIX menor: L11 `local enabled="$(uci ...)"` atribui comando na mesma linha de `local` (aceito no BusyBox `ash`, mas melhor separar em `local enabled; enabled="..."` se `set -e` for usado).
- **Confronto com upstream:** `openwrt/procd` `service/instance.c:L913` (`https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c`): `if (in->respawn_count > in->respawn_retry && in->respawn_retry > 0)` — quando `respawn_retry == 0`, a condição nunca é verdadeira e o respawn é ilimitado!
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-307`): Respawn infinito (`0`) em caso de crash-loop.
  - Antes (`root/etc/init.d/ark-autowan:L16`):
    ```sh
    procd_set_param respawn 3600 5 0
    ```
  - Depois:
    ```sh
    procd_set_param respawn 3600 10 5
    ```
  - Impacto: Mantém resiliência contra falhas transitórias (até 5 reinícios por hora) evitando crash-loop infinito de CPU/log.

### `stop_service()` (`root/etc/init.d/ark-autowan:L22-L24`) — Nota: C
- **O que faz e papel arquitetural:** Limpa os arquivos temporários `/var/run/ark-autowan.state`, `/var/run/ark-autowan-dynamic.list` e `/var/run/ark-autowan.lock` ao parar o serviço.
- **Contrato / forma correta de chamar:** Invocado por `rc.common:L158`.
- **Chamadores reais e ordem:** `rc.common:L158` (executado **ANTES** de `procd_kill`!).
- **Auditoria de engenharia:** **Corrida real de teardown (P1 — `L3-P1-307`):** Em `openwrt-24.10/package/base-files/files/etc/rc.common:L156-L163`, `stop_service()` roda **antes** de `procd_kill` enviar `SIGTERM` ao `ark-autowan-daemon`. Remover `/var/run/ark-autowan.lock` enquanto o daemon ainda está executando quebra a exclusão mútua (se o daemon estiver no meio de uma mutação de porta WAN/LAN) e permite que o daemon ainda vivo recrie `.state`/`.list` antes de morrer, deixando lixo em `/var/run`. Deve ser renomeada para `service_stopped()` (assim como feito corretamente em `ark-port-ledd:L17`).
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L156-L163` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`): `service_stopped` executa após `procd_kill`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-307`): Limpeza de lock/state antes de encerrar o daemon.
  - Antes (`root/etc/init.d/ark-autowan:L22-L24`):
    ```sh
    stop_service() {
    	rm -f /var/run/ark-autowan.state /var/run/ark-autowan-dynamic.list /var/run/ark-autowan.lock 2>/dev/null || true
    }
    ```
  - Depois:
    ```sh
    service_stopped() {
    	rm -f /var/run/ark-autowan.state /var/run/ark-autowan-dynamic.list /var/run/ark-autowan.lock 2>/dev/null || true
    }
    ```
  - Impacto: Garante exclusão mútua durante o teardown e remoção limpa dos arquivos de runtime.

### `service_triggers()` (`root/etc/init.d/ark-autowan:L26-L28`) — Nota: S
- **O que faz e papel arquitetural:** Registra trigger de reload do `procd` sempre que `/etc/config/network` muda, garantindo que ativar/desativar `network.autowan.enabled` via UCI inicie ou encerre a instância automaticamente.
- **Contrato / forma correta de chamar:** Invocado por `procd_close_service` dentro de `rc_procd`.
- **Chamadores reais e ordem:** `procd` (`ubus` `config.change` em `network`).
- **Auditoria de engenharia:** Como `reload_service` não é definido, `rc.common:L170` executa `start` (`rc_procd start_service`): se `enabled=1` e o comando não mudou, `procd` mantém o daemon rodando sem reinício disruptivo; se `enabled=0`, `start_service` retorna sem `procd_open_instance` e `procd` encerra a instância limpa! Correto.
- **Confronto com upstream:** `openwrt-24.10/package/system/procd/files/procd.sh` (`procd_add_reload_trigger`).
- **Sugestão (se Nota < S):** N/A.

---

## 7. `root/etc/init.d/equipe-traffic-history`

`Funções encontradas: 1 | Funções auditadas: 1/1`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/equipe-traffic-history`

### `start_service()` (`root/etc/init.d/equipe-traffic-history:L7-L14`) — Nota: S
- **O que faz e papel arquitetural:** Registra o daemon `/usr/sbin/equipe-traffic-history` sob supervisão `procd` (`START=96`, `STOP=10`, `respawn 3600 5 5`, `stdout 0`, `stderr 1`).
- **Contrato / forma correta de chamar:** Invocado por `rc.common` (`boot` / `start`). Exit `0`.
- **Chamadores reais e ordem:** Habilitado em `Makefile:L138,L164`, encerrado em `Makefile:L183`.
- **Auditoria de engenharia:** Limpo, POSIX puro, usa `respawn 3600 5 5` com teto seguro de 5 retries/hora e redireciona apenas `stderr` para o syslog (`logd`), evitando poluir logs com stdout.
- **Confronto com upstream:** `openwrt/procd` `service/instance.c:L913` e `procd.sh`.
- **Sugestão (se Nota < S):** N/A — exemplar.

---

## 8. `root/etc/init.d/ark-port-ledd`

`Funções encontradas: 3 | Funções auditadas: 3/3`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-port-ledd`

### `start_service()` (`root/etc/init.d/ark-port-ledd:L9-L15`) — Nota: B
- **O que faz e papel arquitetural:** Sobe `/usr/sbin/ark-port-ledd` sob `procd` (`START=97`, `STOP=10`) somente em hardware com controlador LED AW21018 (`/sys/class/leds/aw21018_led`, ex.: Acer Predator Connect W6x/T7).
- **Contrato / forma correta de chamar:** Invocado por `rc.common`; retorna `0` sem abrir instância quando o hardware não tem `aw21018_led` (zero RAM em outros roteadores).
- **Chamadores reais e ordem:** Habilitado em `Makefile:L137,L163`.
- **Auditoria de engenharia:** Excelente guarda de hardware em L10 (`[ -d "/sys/class/leds/aw21018_led" ] || return 0`). **Defeito (`L3-P1-307`):** L13 usa `procd_set_param respawn 3600 5 0` (`respawn_retry=0` = respawn infinito a cada 5s se o daemon falhar ou sair prematuramente).
- **Confronto com upstream:** `openwrt/procd` `service/instance.c:L913` (`https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-307`): Respawn infinito (`0`).
  - Antes (`root/etc/init.d/ark-port-ledd:L13`): `procd_set_param respawn 3600 5 0`
  - Depois: `procd_set_param respawn 3600 10 5`
  - Impacto: Evita loop infinito de respawn em caso de falha persistente do script/sysfs.

### `service_stopped()` (`root/etc/init.d/ark-port-ledd:L17-L26`) — Nota: A
- **O que faz e papel arquitetural:** Após o `procd_kill` encerrar `ark-port-ledd`, remove `/var/run/ark-port-ledd.pid` e apaga os canais LED 2..7 no sysfs `aw21018_led/led`.
- **Contrato / forma correta de chamar:** Invocado por `rc.common:L161` após `procd_kill`. Exit `0`.
- **Chamadores reais e ordem:** `rc.common:L161`.
- **Auditoria de engenharia:** Uso exemplar do hook `service_stopped()` (evitando corrida de teardown!). Observação menor: a variável de loop `t` em L22 não foi declarada `local` (`local node t`).
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/etc/rc.common:L160-L162`.
- **Sugestão (se Nota < S):** Declarar `local node t` em L21.

### `service_triggers()` (`root/etc/init.d/ark-port-ledd:L28-L30`) — Nota: S
- **O que faz e papel arquitetural:** Associa reload do serviço a alterações em `/etc/config/system`.
- **Contrato / forma correta de chamar:** Invocado por `rc_procd`.
- **Chamadores reais e ordem:** `procd` (`config.change` em `system`).
- **Auditoria de engenharia:** Correto e enxuto.
- **Confronto com upstream:** `procd.sh` (`procd_add_reload_trigger`).
- **Sugestão (se Nota < S):** N/A.

---

## 9. `root/etc/init.d/ark-rainbowd`

`Funções encontradas: 2 | Funções auditadas: 2/2`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/init.d/ark-rainbowd`

### `start_service()` (`root/etc/init.d/ark-rainbowd:L9-L18`) — Nota: B
- **O que faz e papel arquitetural:** Sobe `/bin/sh /usr/sbin/ark-rainbowd` via `procd` (`START=98`, `STOP=10`) apenas quando `system.led_status.enabled != 0` e `system.led_status.effect == rainbow`.
- **Contrato / forma correta de chamar:** Invocado por `rc.common`; lê UCI `system.led_status.{enabled,effect}`.
- **Chamadores reais e ordem:** `procd` boot/reload; `led.sh` / `system_hardware_leds.sh`.
- **Auditoria de engenharia:** **Defeito (`L3-P1-307`):** L16 usa `procd_set_param respawn 3600 5 0` (respawn infinito a cada 5s!). Se o roteador não tiver LEDs RGB suportados (ex.: roteador sem RGB com `effect` default `rainbow` e `enabled` default `1`!) e `/usr/sbin/ark-rainbowd` sair com `exit 0` por não encontrar LEDs RGB, o `procd` **reiniciará `/bin/sh /usr/sbin/ark-rainbowd` a cada 5 segundos PARA SEMPRE**! (Confirme em Parte 1 como `ark-rainbowd` se comporta sem hardware RGB).
- **Confronto com upstream:** `openwrt/procd` `service/instance.c:L913` (`https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-307`): Respawn infinito (`0`) + default `enabled=1`/`effect=rainbow` dispara em hardware sem RGB se o serviço estiver habilitado.
  - Antes (`root/etc/init.d/ark-rainbowd:L10-L16`):
    ```sh
    local pwr="$(uci -q get system.led_status.enabled || echo 1)"
    local eff="$(uci -q get system.led_status.effect || echo rainbow)"
    [ "$pwr" != "0" ] && [ "$eff" = "rainbow" ] || return 0
    ...
    procd_set_param respawn 3600 5 0
    ```
  - Depois:
    ```sh
    local pwr eff
    pwr="$(uci -q get system.led_status.enabled || echo 0)"
    eff="$(uci -q get system.led_status.effect || echo static)"
    [ "$pwr" != "0" ] && [ "$eff" = "rainbow" ] || return 0
    ...
    procd_set_param respawn 3600 10 5
    ```
  - Impacto: Impede loop infinito de respawn de 5 em 5 segundos em hardware sem RGB ou diante de falha do daemon.

### `service_triggers()` (`root/etc/init.d/ark-rainbowd:L20-L22`) — Nota: S
- **O que faz e papel arquitetural:** Dispara reload do serviço ao modificar `/etc/config/system`, parando automaticamente `ark-rainbowd` quando o usuário troca o efeito ou desliga o LED.
- **Contrato / forma correta de chamar:** Invocado por `rc_procd`.
- **Chamadores reais e ordem:** `procd` (`config.change` em `system`).
- **Auditoria de engenharia:** Limpo e idiomático para `procd`.
- **Confronto com upstream:** `procd.sh` (`procd_add_reload_trigger`).
- **Sugestão (se Nota < S):** N/A.

---

## 10. `root/etc/ppp/ip-up.d/99-ark-mtu`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script inteiro + 3 blocos lógicos)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/ppp/ip-up.d/99-ark-mtu`

### Script inteiro + blocos lógicos (`root/etc/ppp/ip-up.d/99-ark-mtu:L1-L41`) — Nota: C
- **O que faz e papel arquitetural:** Hook `ip-up.d` executado pelo `pppd` via `/lib/netifd/ppp-up` ao subir uma sessão IPv4 PPPoE, garantindo que a interface `pppoe-*` não fique acima de 1492 bytes quando Baby Jumbo (RFC 4638) ou MTU manual compatível com a porta pai não estiver habilitado.
  - **Bloco 1 — Leitura de argumentos e UCI (`L4-L9`):** Lê `iface="${6:-wan}"` (`ipparam`), `ARK_ROOT`, `dev_mtu`, `req_mtu` e `wan_dev`.
  - **Bloco 2 — Exceções de Baby Jumbo e MTU manual (`L11-L30`):** Libera e sai `0` se `dev_mtu=1508 && req_mtu=1500`; ou se `mtu_mode=manual && req_mtu > 1492 && dev_mtu >= req_mtu + 8`; ou se `1492 < req_mtu <= 1500` e `phys_k_mtu >= req_mtu + 8 || dev_mtu >= req_mtu + 8`.
  - **Bloco 3 — Rebaixamento para 1492 (`L32-L41`):** Se `/sys/class/net/$1/mtu > 1492`, reduz para `1492` via `ip link set dev "$1" mtu 1492` (ou escrita direta em sandbox `ARK_ROOT`).
- **Contrato / forma correta de chamar:** Invocado por `/lib/netifd/ppp-up` com os 6 argumentos do `pppd`: `$1`=ifname (`pppoe-wan`), `$2`=tty, `$3`=speed, `$4`=local_ip, `$5`=remote_ip, `$6`=ipparam (`wan`). Exige permissão executável (`+x`, AL-ARK-025).
- **Chamadores reais e ordem:** `openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up:L15-L19` (`[ -x "$SCRIPT" ] && "$SCRIPT" "$@"`).
- **Auditoria de engenharia:**
  - **Corrida com `05-ark-pppoe-babyjumbo` e incompatibilidade de range (P1 — `L3-P1-309`):**
    1. Em `/lib/netifd/ppp-up:L13-L19`, `proto_send_update "$PPP_IPPARAM"` é executado **ANTES** do loop `/etc/ppp/ip-up.d/*`! Isso faz o `netifd` disparar `/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo` **concorrentemente** com `99-ark-mtu`.
    2. Em modo manual com MTU > 1492 definido via `equipe_dashboard.wan_profiles.<iface>_manual_mtu` (sem `network.<iface>.device_mtu` gravado, ou com MTU 1508–2000 permitido em `05-ark-pppoe-babyjumbo:L40`), `99-ark-mtu:L18` exige `dev_mtu >= req_mtu + 8` e lê apenas `network.$iface.mtu` (não lê `wan_profiles.${iface}_manual_mtu`!), podendo **rebaixar silenciosamente o MTU para 1492 após `05-ark-pppoe-babyjumbo` tê-lo elevado**!
    3. **Permissão no índice Git / working tree (AL-ARK-025):** `root/etc/ppp/ip-up.d/99-ark-mtu` está com modo **`100644` no índice Git** (`git ls-files -s`, alinhado com `L3-P2-103`) e `0700` (`-rwx------`) no working tree macOS em vez de `0755`, e `Makefile:L130,L156` (`postinst`) não inclui `/etc/ppp/ip-up.d/*` no `chmod +x` (depende exclusivamente de `ArkEnsureExecPerms:L78` no build), violando AL-ARK-025 (`0755`).
    4. **Word-splitting em `uci_cmd` (L6-L9, L15):** `uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` quebra se `ARK_ROOT` contiver espaços.
    5. **Exit code implícito (L32):** Se `$1` estiver vazio ou `/sys/class/net/$1` não existir, `[ -n "$1" ] && ...` termina o script com exit code `1` (sem `exit 0` no final).
- **Confronto com upstream:**
  - `openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up:L1-L20` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`): confirma `ipparam="$6"`, `[ -x "$SCRIPT" ]` e ordem `proto_send_update` ANTES de `/etc/ppp/ip-up.d/*`.
  - `openwrt-24.10/package/network/services/ppp/files/ppp.sh:L150,L173` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`): `pppd` recebe `ipparam "$config"` e `${mtu:+mtu $mtu mru $mtu}`.
  - RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): exige interface pai ≥ `MRU + 8` (1508 para MTU 1500).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-309`): Corrida com `05-ark-pppoe-babyjumbo` em modo manual, `uci_cmd` com word-splitting e ausência de `exit 0`.
  - Antes (`root/etc/ppp/ip-up.d/99-ark-mtu:L6-L20, L32-L41`):
    ```sh
    uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    dev_mtu="$($uci_cmd get "network.$iface.device_mtu")"
    req_mtu="$($uci_cmd get "network.$iface.mtu")"
    ...
    if [ "$mtu_mode" = "manual" ] && [ "$req_mtu" -gt 1492 ] && [ "$dev_mtu" -ge $((req_mtu + 8)) ]; then
    	exit 0
    fi
    ...
    [ -n "$1" ] && [ -e "${root_prefix}/sys/class/net/$1" ] && { ... }
    ```
  - Depois:
    ```sh
    _uget() {
    	if [ -n "$root_prefix" ]; then uci -q -c "$root_prefix/etc/config" get "$1" 2>/dev/null || true
    	else uci -q get "$1" 2>/dev/null || true; fi
    }
    dev_mtu="$(_uget "network.$iface.device_mtu")"
    req_mtu="$(_uget "equipe_dashboard.wan_profiles.${iface}_manual_mtu")"
    [ -n "$req_mtu" ] || req_mtu="$(_uget "network.$iface.mtu")"
    ...
    if [ "$mtu_mode" = "manual" ] && [ "$req_mtu" -gt 1492 ] && { [ "$phys_k_mtu" -ge $((req_mtu + 8)) ] || [ "$dev_mtu" -ge $((req_mtu + 8)) ]; }; then
    	exit 0
    fi
    ...
    [ -n "$1" ] && [ -e "${root_prefix}/sys/class/net/$1" ] && { ... }
    exit 0
    ```
  - Impacto: Alinha `99-ark-mtu` com `05-ark-pppoe-babyjumbo`, garante `exit 0` determinístico e suporta `ARK_ROOT` com espaços.

---

## 11. `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo`

`Funções encontradas: 2 | Funções auditadas: 2/2 (+ 5 blocos lógicos top-level)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo`

### Blocos lógicos top-level (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L6-L171, L290-L295`) — Nota: B
- **O que faz e papel arquitetural:** Motor de Auto-MTU e Baby Jumbo RFC 4638 disparado no `ifup` de interfaces WAN:
  - **Bloco A (`L6-L24`):** Filtra `ACTION=ifup` e `INTERFACE` (`wan*`/`wwan*` ou `DEVICE=pppoe-*`), carrega `common.sh`, chama `ark_ensure_wan_mtu_fix` e lê `wan_dev`, `man_mtu`, `mtu_mode`.
  - **Bloco B (`L40-L63`):** Modo `manual` (`1280..2000`): assegura piso físico (`_ark_pppoe_ensure_parent_floor`), grava ledger PADT (`ark-pppoe-padt record`), aplica MTU na `$DEVICE`, sincroniza RA MTU IPv6 e agenda `ark_ipv6_prefix_hygiene` após `sleep 2`.
  - **Bloco C (`L66-L104`):** Aplica MTU explícito `< 1500` se configurado; para WANs não-PPPoE (DHCP/Static/Starlink/QMI) em modo `auto`, dispara subshell assíncrono com `ark_probe_path_mtu`, `ark_sync_lan_ipv6_ra_mtu` e `ark_ipv6_prefix_hygiene` e sai `0`.
  - **Bloco D (`L106-L142`):** Para PPPoE: registra ledger PADT (`ark-pppoe-padt record`), respeita `req_mtu < 1500` sem resetar driver L2, e se não for Baby Jumbo (`1508`/`1500`) apenas registra `cur_ppp_mtu`, sincroniza RA MTU + higiene IPv6 e sai `0`.
  - **Bloco E (`L144-L171` e `L290-L295`):** Para Baby Jumbo (`1508`/`1500`), garante L2 físico em 1508 via `ark_ensure_phys_device_mtu`; se o driver rejeitar 1508, reverte UCI para `mtu=1492` (adquirindo `ark_mutation.lock`), ajusta `$DEVICE` para 1492 e sai; caso contrário dispara `_ark_pppoe_probe_worker` (assíncrono por padrão ou síncrono com `ARK_PPPOE_PROBE_SYNC=1`).
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call iface` (`openwrt-24.10/package/base-files/files/sbin/hotplug-call:L16-L18` — logo `exit 0` sai apenas do subshell, não aborta os scripts seguintes!). Recebe `ACTION`, `INTERFACE`, `DEVICE` do `netifd`.
- **Chamadores reais e ordem:** `netifd` -> `/sbin/hotplug-call iface` na ordem `05` (antes de `11-sqm`, `15-ark-ipv6-hygiene`, `15-mwan3`, `20-firewall`).
- **Auditoria de engenharia:**
  - Positivo: Não bloqueia o `netifd` (sonda em background), verifica `ark_mutation_lock_is_held` antes de adquirir lock no fallback de driver (L148), registra sessão PADT em background (L45, L107).
  - **Defeitos:** (1) L111 `uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"` quebra se `ARK_ROOT` tiver espaços (`L3-P1-309`); (2) L60, L129, L139, L167 disparam `( sleep 2; ark_ipv6_prefix_hygiene ) &`, o que compete diretamente com `15-ark-ipv6-hygiene` (que grava `/tmp/ark-ipv6-hygiene.ts` no mesmo `ifup` e acorda após `sleep 3`, ver `L3-P0-303`); (3) L148-L158: se o script morrer entre `ark_acquire_mutation_lock` e `ark_release_mutation_lock`, não registra `trap` de liberação do lock.
- **Confronto com upstream:** `openwrt-24.10/package/base-files/files/sbin/hotplug-call:L15-L18` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`): confirma execução em subshell `( [ -f $script ] && . $script )`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-309`): `uci_cmd` sofre word-splitting com espaços em `ARK_ROOT` e falta `trap` de liberação de `ark_mutation.lock` em L148-L158.
  - Antes (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L111-L114, L148-L154`):
    ```sh
    uci_cmd="uci -q ${root_prefix:+-c "$root_prefix/etc/config"}"
    dev_mtu="$($uci_cmd get "network.$INTERFACE.device_mtu")"
    ...
    ark_acquire_mutation_lock "hotplug_babyjumbo" || exit 1
    ```
  - Depois:
    ```sh
    _bj_uci() {
    	if [ -n "$root_prefix" ]; then uci -q -c "$root_prefix/etc/config" "$@"
    	else uci -q "$@"; fi
    }
    dev_mtu="$(_bj_uci get "network.$INTERFACE.device_mtu" 2>/dev/null || true)"
    ...
    ark_acquire_mutation_lock "hotplug_babyjumbo" || exit 1
    trap 'ark_release_mutation_lock' EXIT INT TERM
    ```
  - Impacto: Evita lock órfão em interrupção abrupta e suporta caminhos `ARK_ROOT` com espaços.

### `_ark_pppoe_ensure_parent_floor()` (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L29-L37`) — Nota: S
- **O que faz e papel arquitetural:** Garante o invariante físico PPPoE (`phys_mtu >= max(1500, l3_target + 8)`) na porta física pai e VLAN antes de elevar o MTU PPPoE, evitando herança de MTU 1492 residual.
- **Contrato / forma correta de chamar:** `$1` = `l3_target` (default `1492`); lê global `$wan_dev`; requer `ark_ensure_phys_device_mtu` (`common.sh`). Exit `0`.
- **Chamadores reais e ordem:** `05-ark-pppoe-babyjumbo` L43 e L68.
- **Auditoria de engenharia:** POSIX puro, seguro, faz fallback para `1500` se o driver rejeitar `need_phys > 1500`.
- **Confronto com upstream:** RFC 4638 Seção 3 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): 8 octetos de encapsulamento PPPoE (6B header PPPoE + 2B PPP Protocol ID).
- **Sugestão (se Nota < S):** N/A.

### `_ark_pppoe_probe_worker()` (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L176-L288`) — Nota: D
- **O que faz e papel arquitetural:** Worker assíncrono de Path MTU Discovery para Baby Jumbo PPPoE: lê o teto LCP negociado (`lcp_mtu`), sonda IPv4 (`1500..1420`) com Don't Fragment (`traceroute -F` ou `ping -M do`) e opcionalmente IPv6 (`traceroute6`), aplica `best_mtu` no kernel, persiste no UCI caso o caminho real trunque abaixo do LCP, atualiza RA MTU e executa higiene IPv6.
- **Contrato / forma correta de chamar:** Sem argumentos (usa globais `DEVICE`, `INTERFACE`, `root_prefix`, `uci_cmd` do script pai). Requer `common.sh` (`ark_mutation_lock_is_held`, `ark_try_lock_dir`, `ark_release_mutation_lock`, `ark_sync_lan_ipv6_ra_mtu`, `ark_ipv6_prefix_hygiene`).
- **Chamadores reais e ordem:** `05-ark-pppoe-babyjumbo` L291 (síncrono) e L293 (background).
- **Auditoria de engenharia:**
  - **BUG CRÍTICO COMPROVADO (P0 — `L3-P0-305`):** Em L204-L209 (IPv4) e L236-L239 (IPv6):
    ```sh
    if traceroute -4 -n -m 3 -q 1 -w 1 -F -i "$DEVICE" "$probe_target" "$cand" 2>/dev/null | grep -Eq ' [0-9]+\.[0-9]+ ms'; then
    	found_mtu="$cand"
    	break
    fi
    ```
    Dois mecanismos independentes produzem **falso positivo grave de MTU 1500 (criando buraco negro PMTUD real na fibra)**:
    1. **Aprova resposta `!F-<pmtu>` (Fragmentation Needed):** No BusyBox `traceroute` (`networking/traceroute.c:L1215-L1218`), quando um roteador no caminho **rejeita** o pacote DF=1 de 1500B com ICMP Type 3 Code 4, o `traceroute` imprime primeiro o RTT (`2.345 ms`) seguido de ` !F-1492` na mesma linha! Como a linha contém ` 2.345 ms`, `grep -Eq ' [0-9]+\.[0-9]+ ms'` retorna **VERDADEIRO** e aprova `found_mtu=1500` para um MTU que acabou de ser explicitamente rejeitado!
    2. **Aprova apenas pelo salto 1 (`-m 3`):** Mesmo sem `!F`, se o BRAS (salto 1) responde `ICMP Time Exceeded` (`1  100.64.0.1  1.420 ms`) mas o salto 2 ou 3 descarta silenciosamente pacotes > 1492B (`2  *`, `3  *`), `grep -Eq ' [0-9]+\.[0-9]+ ms'` casa a linha do salto 1 e aprova `1500`, deixando o cliente em buraco negro para tráfego externo! O mesmo ocorre no IPv6 em L236 (`traceroute6 -n -m 3 ...`).
  - Pontos positivos: respeita o teto LCP (`[ "$cand" -le "$lcp_mtu" ]`, L202), testa disponibilidade de `ping -4 -M 'do'` antes de usar (L197, evitando falha no BusyBox `ping`), e faz fallback seguro para `1492` se nenhuma sonda responder (L219-L221).
  - Observação secundária: em L262-L271, adquire `ark_mutation.lock` manualmente sem `trap` de liberação caso o worker seja morto durante o `uci commit`.
- **Confronto com upstream:**
  - `mirror/busybox` `master` `networking/traceroute.c:L152-L157, L676-L677, L1215-L1218` (`https://raw.githubusercontent.com/mirror/busybox/master/networking/traceroute.c`): confirma impressão de `<rtt> ms !F-<pmtu>` para `ICMP_UNREACH_NEEDFRAG` (e `!H`/`!N`/`!S`/`!A`/`!C` após o RTT).
  - RFC 4638 Seção 3 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): recomenda verificar end-to-end que payloads de 1500 octetos atravessam o enlace PPPoE + rede de acesso/agregação sem fragmentação.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-305`): `traceroute -m 3 ... | grep -Eq ' [0-9]+\.[0-9]+ ms'` aprova pacotes rejeitados com `!F` ou que param no salto 1.
  - Antes (`root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L204-L209`):
    ```sh
    if [ "$has_tr" = "1" ]; then
    	if traceroute -4 -n -m 3 -q 1 -w 1 -F -i "$DEVICE" "$probe_target" "$cand" 2>/dev/null | grep -Eq ' [0-9]+\.[0-9]+ ms'; then
    		found_mtu="$cand"
    		break
    	fi
    ```
  - Depois: Exigir (a) ausência de `!F`/`!H`/`!N`/`!S` na saída e (b) resposta em salto `>= 2` (ou alcançar `$probe_target` com `-m 12 -f 2`, pulando o salto 1 local do BRAS, ou preferir `ping -4 -M do` quando `iputils-ping` existir):
    ```sh
    if [ "$has_df_ping" = "1" ]; then
    	if ping -4 -M 'do' -I "$DEVICE" -s "$payload" -c 2 -W 1 "$probe_target" >/dev/null 2>&1; then
    		found_mtu="$cand"
    		break
    	fi
    elif [ "$has_tr" = "1" ]; then
    	_tr_out="$(traceroute -4 -n -f 2 -m 8 -q 1 -w 1 -F -i "$DEVICE" "$probe_target" "$cand" 2>/dev/null || true)"
    	if [ -n "$_tr_out" ] && ! printf '%s\n' "$_tr_out" | grep -Eq '![FHNSAC]' && printf '%s\n' "$_tr_out" | grep -Eq '^[[:space:]]*[2-9][0-9]*[[:space:]]+[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+[[:space:]]+[0-9]+\.[0-9]+ ms'; then
    		found_mtu="$cand"
    		break
    	fi
    fi
    ```
    *(Aplicar o mesmo filtro sem `![FHNSAC]` e `-f 2 -m 8` no bloco `traceroute6` em L236.)*
  - Impacto: Elimina falsos positivos de MTU 1500 sob `!F-1492` ou queda pós-BRAS, prevenindo buracos negros reais de navegação HTTPS/PPPoE.

---

## 12. `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script inteiro + 3 blocos lógicos)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/iface/15-ark-ipv6-hygiene`

### Script inteiro + blocos lógicos (`root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L1-L51`) — Nota: D
- **O que faz e papel arquitetural:** Executa higiene de prefixos IPv6 obsoletos (RFC 9096) e sincronização de rotas CLAT (464XLAT/NAT64) e DNS IPv6 da LAN a cada evento `ifup`/`ifupdate` em `wan*` ou `lan`:
  - **Bloco 1 (`L5-L13`):** Filtra `ACTION` (`ifup|ifupdate`) e `INTERFACE` (`wan*|lan`).
  - **Bloco 2 (`L15-L26`):** Debounce de 3 segundos via `/tmp/ark-ipv6-hygiene.ts` (sai `0` se `< 3s`, senão grava `now_ts` em `/tmp/ark-ipv6-hygiene.ts`).
  - **Bloco 3 (`L28-L51`):** Carrega `common.sh`, chama `ark_sync_clat_p2p_routes`, chama `ark_ipv6_prefix_hygiene` sincronamente (L36), e agenda em background após `sleep 3` uma segunda passagem de `ark_ipv6_prefix_hygiene`, `ark_sync_clat_p2p_routes` e `ark_sync_lan_ipv6_dns`.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call iface` na prioridade `15` (`ACTION`, `INTERFACE`). Lê `ARK_ROOT`, `ARK_LIB_DIR`.
- **Chamadores reais e ordem:** `netifd` -> `/sbin/hotplug-call iface` (prioridade `15`, logo após `05-ark-pppoe-babyjumbo` e junto a `15-mwan3`).
- **Auditoria de engenharia:**
  - **BUG CRÍTICO COMPROVADO (P0 — `L3-P0-303`):** Auto-sabotagem determinística pelo arquivo `/tmp/ark-ipv6-hygiene.ts` compartilhado com `ark_ipv6_prefix_hygiene()` em `common.sh:L1959-L1968`!
    1. L26 grava `now_ts` em `${root_prefix}/tmp/ark-ipv6-hygiene.ts`.
    2. Milissegundos depois, L36 chama `ark_ipv6_prefix_hygiene`.
    3. `ark_ipv6_prefix_hygiene()` (`common.sh:L1959-L1967`) lê o **mesmo arquivo** `/tmp/ark-ipv6-hygiene.ts`, vê `now_s - prev_s == 0 < 3` e **retorna `0` imediatamente sem executar nenhuma limpeza** — a chamada síncrona de L36 é 100% morta!
    4. Pior: quando `odhcp6c` dispara `/etc/odhcp6c.user.d/10-ark-ipv6-hygiene` (que chama `ark_ipv6_prefix_hygiene` e grava `now_s` no mesmo `/tmp/ark-ipv6-hygiene.ts`) momentos antes de `netifd` emitir o hotplug `ifupdate` de `wan6`, L22 de `15-ark-ipv6-hygiene` vê `< 3s` e dá **`exit 0` antes mesmo de executar `ark_sync_clat_p2p_routes` (L32) e `ark_sync_lan_ipv6_dns` (L45)**!
- **Confronto com upstream:**
  - `openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script:L238-L242` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`): `odhcp6c` envia `proto_send_update` ao `netifd` (gerando `ifup`/`ifupdate`) e logo em seguida executa `odhcp6c.user.d/*`, fazendo ambos os scripts correrem dentro da mesma janela de 1–2s!
  - RFC 9096 (`https://www.rfc-editor.org/rfc/rfc9096.txt`): recomenda deprecar rapidamente prefixos SLAAC/PIO antigos (Valid/Preferred Lifetime = 0) em troca de prefixo PPPoE/DHCPv6-PD para evitar buracos negros IPv6 nos clientes LAN.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-303`): Colisão de arquivo de debounce entre `15-ark-ipv6-hygiene` e `ark_ipv6_prefix_hygiene()` (`common.sh:L1959`).
  - Antes (`root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L17`):
    ```sh
    ts_file="${root_prefix}/tmp/ark-ipv6-hygiene.ts"
    ```
  - Depois (usar arquivo de debounce próprio do hotplug, separado do debounce interno de `ark_ipv6_prefix_hygiene`, e esperar `sleep 4` no subshell para vencer o debounce interno de 3s):
    ```sh
    ts_file="${root_prefix}/tmp/ark-ipv6-hotplug.ts"
    ...
    (
    	sleep 4
    	ark_ipv6_prefix_hygiene
    	...
    ) >/dev/null 2>&1 &
    ```
  - Impacto: Restaura a execução imediata da limpeza IPv6 em L36 e impede que `10-ark-ipv6-hygiene` cancele `ark_sync_clat_p2p_routes` e `ark_sync_lan_ipv6_dns` durante renovações DHCPv6-PD!

---

## 13. `root/etc/hotplug.d/iface/55-ark-upnp-resync`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script inteiro + 3 blocos lógicos)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/hotplug.d/iface/55-ark-upnp-resync`

### Script inteiro + blocos lógicos (`root/etc/hotplug.d/iface/55-ark-upnp-resync:L1-L41`) — Nota: A
- **O que faz e papel arquitetural:** Agenda um restart único (com debounce de 4s) do `miniupnpd` após `ifup` em `wan|wan1|wan2|wan6` para ressincronizar as chains `upnp_prerouting`/`upnp_forward` após o reload do `fw4` (`20-firewall`) e a estabilização do DNS/STUN:
  - **Bloco 1 (`L6-L18`):** Filtra `ACTION=ifup`, `INTERFACE` (`wan|wan1|wan2|wan6`), modo roteador (`! ark_is_satellite_or_ap`), `upnpd.config.enabled=1` e existência de `/etc/init.d/miniupnpd`.
  - **Bloco 2 (`L20-L28`):** Limpa lock órfão `/tmp/ark_upnp_resync.lock` com idade > 30s.
  - **Bloco 3 (`L30-L41`):** Adquire lock atômico via `mkdir`, grava timestamp e dispara subshell `( sleep 4; rm -rf "$_lock_dir"; ... /etc/init.d/miniupnpd restart ) &`.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/sbin/hotplug-call iface` na prioridade `55` (após `20-firewall` e `50-miniupnpd`).
- **Chamadores reais e ordem:** `netifd` -> `/sbin/hotplug-call iface`.
- **Auditoria de engenharia:**
  - Positivo: Muito bem justificado em fw4 (o `50-miniupnpd` upstream sai silenciosamente quando `ext_ifname` não mudou, mesmo que `20-firewall` tenha recarregado o ruleset `fw4` esvaziando regras dinâmicas do UPnP!); uso de `mkdir` atômico + `sleep 4` coalesce `ifup` simultâneos de `wan` + `wan6` em 1 único restart!
  - **Observação menor (`L3-P2-305`):** (1) `_lock_dir="/tmp/ark_upnp_resync.lock"` reside em `/tmp` (world-writable `1777`); um processo não privilegiado poderia pré-criar `/tmp/ark_upnp_resync.lock` sem arquivo `ts` (DoS permanente do resync, pois L21 exige `[ -r "$_lock_dir/ts" ]` para limpar lock órfão!) — usar `/var/lock/ark_upnp_resync.lock` (ou limpar lock sem `ts` após checar mtime) fecha isso; (2) quando `ext_ifname` muda, `50-miniupnpd` já reinicia `miniupnpd` e 4s depois `55-ark-upnp-resync` reinicia uma 2ª vez (baixo impacto, aceitável para garantir STUN pós-DNS).
- **Confronto com upstream:** `openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug:L1-L40` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug`): confirma que o hotplug stock só reinicia `miniupnpd` se `ext_ifname` mudar em `/var/etc/miniupnpd.conf`, deixando regras perdidas após `fw4 reload` sem resync.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-305`): Lock em `/tmp` vulnerável a pré-criação sem `ts` (DoS local).
  - Antes (`root/etc/hotplug.d/iface/55-ark-upnp-resync:L20-L21`):
    ```sh
    _lock_dir="/tmp/ark_upnp_resync.lock"
    if [ -d "$_lock_dir" ] && [ -r "$_lock_dir/ts" ]; then
    ```
  - Depois:
    ```sh
    mkdir -p /var/lock 2>/dev/null || true
    _lock_dir="/var/lock/ark_upnp_resync.lock"
    if [ -d "$_lock_dir" ]; then
    	if [ -r "$_lock_dir/ts" ]; then ...
    	else rm -rf "$_lock_dir" 2>/dev/null || true; fi
    ```
  - Impacto: Elimina possibilidade de lock travado sem arquivo `ts`.

---

## 14. `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script inteiro + 1 bloco lógico)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene`

### Script inteiro + bloco lógico (`root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene:L1-L16`) — Nota: D
- **O que faz e papel arquitetural:** Gatilho do cliente DHCPv6/SLAAC `odhcp6c` que, nos estados `bound|updated|rebound|ra-updated|informed`, carrega `common.sh` em background e invoca `ark_ipv6_prefix_hygiene`, aguarda `sleep 2` e invoca `ark_ipv6_prefix_hygiene` novamente.
- **Contrato / forma correta de chamar:** Sourced em subshell por `/lib/netifd/dhcpv6.script` com `$1`=device, `$2`=state (`bound|updated|rebound|ra-updated|informed|started|stopped|unbound`).
- **Chamadores reais e ordem:** `openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script:L240-L242` (`for f in /etc/odhcp6c.user.d/*; do [ -f "$f" ] && (. "$f" "$@"); done`).
- **Auditoria de engenharia:**
  - **BUG CRÍTICO COMPROVADO (P0 — `L3-P0-303`):**
    1. L10 chama `ark_ipv6_prefix_hygiene`, que grava `now_s` em `/tmp/ark-ipv6-hygiene.ts` (`common.sh:L1968`).
    2. L11 dorme apenas **`sleep 2`** (2 segundos).
    3. L12 chama `ark_ipv6_prefix_hygiene` novamente — como `now_s - prev_s == 2 < 3` (`common.sh:L1965`), **a 2ª chamada (justamente a que deveria limpar o prefixo antigo após o `odhcpd` propagar o novo PD!) é 100% descartada pelo debounce de 3s todas as vezes!**
    4. Adicionalmente, por gravar `/tmp/ark-ipv6-hygiene.ts` imediatamente em `bound`/`updated`, faz o hotplug `15-ark-ipv6-hygiene` (que dispara 0–1s depois via `netifd` `ifupdate`) abortar antes de executar `ark_sync_clat_p2p_routes` e `ark_sync_lan_ipv6_dns`!
    5. **Frequência de `ra-updated`:** Em ISPs que enviam Router Advertisements a cada poucos segundos, `ra-updated` faz fork de um subshell + leitura de `common.sh` (~3.500 linhas!) repetidamente mesmo quando apenas o `ra` foi renovado sem troca de prefixo PD.
    6. Permissão é `100644` no índice Git (`git ls-files -s`) e `0700` no working tree macOS (inofensivo porque `dhcpv6.script` faz `. "$f"` como `root`, mas inconsistente com `0755` dos demais hooks).
- **Confronto com upstream:** `openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script:L238-L242` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`); RFC 9096 (`https://www.rfc-editor.org/rfc/rfc9096.txt`) e RFC 4861 Seção 6.2.4 (`https://www.rfc-editor.org/rfc/rfc4861.txt`, periodicidade de RAs).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-303`): `sleep 2` é sempre derrotado pelo debounce de 3s em `common.sh:L1965`, além de `ra-updated` disparar forks excessivos carregando `common.sh` inteiro.
  - Antes (`root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene:L5-L16`):
    ```sh
    case "$2" in
    	bound|updated|rebound|ra-updated|informed)
    		if [ -f /usr/lib/ark/common.sh ]; then
    			(
    				. /usr/lib/ark/common.sh
    				ark_ipv6_prefix_hygiene
    				sleep 2
    				ark_ipv6_prefix_hygiene
    			) >/dev/null 2>&1 &
    		fi
    		;;
    esac
    ```
  - Depois:
    ```sh
    case "$2" in
    	bound|updated|rebound|informed)
    		if [ -f /usr/lib/ark/common.sh ]; then
    			(
    				. /usr/lib/ark/common.sh
    				ark_ipv6_prefix_hygiene
    				sleep 4
    				ark_ipv6_prefix_hygiene
    			) >/dev/null 2>&1 &
    		fi
    		;;
    esac
    ```
  - Impacto: Faz a 2ª passada de limpeza IPv6 efetivamente rodar (4s > 3s) e evita tempestade de forks de `common.sh` (3.5k linhas) em cada Router Advertisement periódico (`ra-updated`).

---

## 15. `root/etc/uci-defaults/99-ark-router-mwan3`

`Funções encontradas: 0 | Funções auditadas: 0/0 (script inteiro + 3 blocos lógicos)`
Comando: `rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' root/etc/uci-defaults/99-ark-router-mwan3`

### Script inteiro + blocos lógicos (`root/etc/uci-defaults/99-ark-router-mwan3:L1-L36`) — Nota: B
- **O que faz e papel arquitetural:** Script de primeiro boot (`uci-defaults`, auto-removido quando sai `0`) que alinha o estado do `mwan3` conforme o número de WANs configuradas:
  - **Bloco 1 (`L5-L7`):** Se `/usr/bin/lua` não existir (OpenWrt 23.05+/24.10/25.12 LuCI ucode puro), remove `/usr/lib/lua/luci/controller/mwan3.lua`.
  - **Bloco 2 (`L9-L20`):** Se `/etc/config/mwan3` existir, conta interfaces `wan([0-9]+)?` ativas (`auto != 0`, `proto != none && proto != dhcpv6`, `w != wan6`, com `device`/`ifname`).
  - **Bloco 3 (`L22-L36`):** Se `active_wans >= 2`, invoca `/usr/sbin/equipe-dashboard-control mwan3-ensure` (fallback `ensure_mwan3_ark_config`), commita `mwan3` e habilita `/etc/init.d/mwan3`; se `< 2` (Single-WAN), para e desabilita `mwan3` para manter roteamento puro pelo kernel. Termina com `exit 0`.
- **Contrato / forma correta de chamar:** Executado pelo `/etc/init.d/boot` (e `postinst` de pacotes) como `root`; `exit 0` autoriza o OpenWrt a removê-lo de `/etc/uci-defaults/`.
- **Chamadores reais e ordem:** `/etc/init.d/boot` (`uci_apply_defaults`) e `opkg`/`apk` postinst. As ações `mwan3-ensure` / `ensure_mwan3_ark_config` foram verificadas e existem em `root/usr/sbin/equipe-dashboard-control:L294` -> `root/usr/lib/ark/modules/network.sh:L1587` -> `ensure_mwan3_ark_config()`.
- **Auditoria de engenharia:**
  - Positivo: Idempotente, retorna `exit 0`, excelente decisão arquitetural de desativar `mwan3` em Single-WAN (evitando overhead de `iptables-nft` mangle + `mwan3track` sem necessidade).
  - **Defeitos menores (`L3-P2-306`):**
    1. L5-L7 remove `/usr/lib/lua/luci/controller/mwan3.lua` instalado pelo próprio pacote, violando integridade de manifesto (`apk audit` / `opkg` owned files) — além de checar apenas `/usr/bin/lua` (em alguns builds com `luci-compat`, `liblua` pode estar instalada sem o binário CLI `/usr/bin/lua` ou vice-versa).
    2. L12 usa regex `^wan([0-9]+)?$` — se a segunda WAN for `wwan` (4G/5G/Starlink/Wi-Fi client) ou `lte`, `active_wans` contará apenas `1` e desabilitará `mwan3` no primeiro boot!
- **Confronto com upstream:** OpenWrt `uci-defaults` (`https://openwrt.org/docs/guide-developer/uci-defaults`, executado em ordem alfabética por `/etc/init.d/boot` e removido se exit code = 0).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P2-306`): Regex ignora `wwan*`/`lte*` e `rm -f` muta arquivo de pacote.
  - Antes (`root/etc/uci-defaults/99-ark-router-mwan3:L12`):
    ```sh
    for w in $(uci -q show network | grep '=interface' | cut -d. -f2 | cut -d= -f1 | grep -E '^wan([0-9]+)?$'); do
    ```
  - Depois:
    ```sh
    for w in $(uci -q show network | grep '=interface' | cut -d. -f2 | cut -d= -f1 | grep -E '^(wan|wwan)([0-9]+)?$'); do
    ```
    E idealmente separar `mwan3.lua` para builds Lua ou não sobrescrever o controller do `luci-app-mwan3` em sistemas 23.05+ (ver `L3-P1-308`).
  - Impacto: Evita desabilitar `mwan3` indevidamente em setups WAN + WWAN/4G/5G no primeiro boot.

---

## 16. `root/usr/lib/lua/luci/controller/mwan3.lua`

`Funções encontradas: 8 | Funções auditadas: 8/8`
Comando: `rg -n '^[[:space:]]*(local[[:space:]]+)?function[[:space:]]+[A-Za-z_][A-Za-z0-9_.:]*[[:space:]]*\(' root/usr/lib/lua/luci/controller/mwan3.lua`

### `index()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L12-L61`) — Nota: C
- **O que faz e papel arquitetural:** Registra no dispatcher Lua do LuCI (OpenWrt 19.07–22.03 / `luci-compat`) as rotas de menu e endpoints HTTP de `admin/status/mwan/*` e `admin/network/mwan/*` quando `/etc/config/mwan3` existe.
- **Contrato / forma correta de chamar:** Invocado automaticamente pelo `luci.dispatcher` Lua ao compilar a árvore de menus. Depende do global implícito `nixio` (L13) sem `local nixio = require "nixio"`.
- **Chamadores reais e ordem:** `luci.dispatcher` (Lua). Em sistemas sem `/usr/bin/lua`, o arquivo é removido por `root/etc/uci-defaults/99-ark-router-mwan3:L5-L7`.
- **Auditoria de engenharia:**
  - **Defeito de segurança (`L3-P0-306`):** Na comparação direta com o upstream `openwrt/luci` `openwrt-21.02` (`applications/luci-app-mwan3/luasrc/controller/mwan3.lua:L19,L41`), o fork do ARK **removeu `.acl_depends = { "luci-app-mwan3" }`** das duas rotas raiz (`admin/status/mwan` e `admin/network/mwan`). Sem `.acl_depends`, qualquer usuário autenticado no LuCI (mesmo com perfil ACL restrito sem permissão `luci-app-mwan3`) pode acessar os menus e endpoints de diagnóstico/mutação (`hotplug_ifup`/`hotplug_ifdown`).
  - **Conflito de empacotamento (`L3-P1-308`):** O arquivo sobrepõe o mesmo caminho `/usr/lib/lua/luci/controller/mwan3.lua` de `luci-app-mwan3` em OpenWrt 19.07–22.03 e referencia views/CBIs (`mwan/status_interface`, `mwan/globalsconfig`, `mwan/interface`, `mwan/member`, `mwan/policy`, `mwan/rule`, `mwan/notify`) que não existem a menos que `luci-app-mwan3` legado esteja instalado (enquanto no OpenWrt 24.10 `luci-app-mwan3` migrou para views JS em `admin/status/mwan3` com `menu.d/luci-app-mwan3.json`).
  - Falta `local nixio = require "nixio"` (depende de global vazado pelo dispatcher).
- **Confronto com upstream:**
  - `openwrt/luci` `openwrt-21.02` `applications/luci-app-mwan3/luasrc/controller/mwan3.lua:L16-L42` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-21.02/applications/luci-app-mwan3/luasrc/controller/mwan3.lua`): define `.acl_depends = { "luci-app-mwan3" }`.
  - `openwrt/luci` `openwrt-24.10` `applications/luci-app-mwan3/root/usr/share/luci/menu.d/luci-app-mwan3.json:L1-L25` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/root/usr/share/luci/menu.d/luci-app-mwan3.json`): controlador Lua extinto em favor de JS + ACL JSON.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-306` + `L3-P1-308`): Remoção de `.acl_depends` e falta de `require "nixio"`.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L7-L19`):
    ```lua
    sys = require "luci.sys"
    ut = require "luci.util"
    ...
    entry({"admin", "status", "mwan"},
    	alias("admin", "status", "mwan", "overview"),
    	_("Load Balancing"), 600)
    ```
  - Depois:
    ```lua
    local nixio = require "nixio"
    sys = require "luci.sys"
    ut = require "luci.util"
    ...
    entry({"admin", "status", "mwan"},
    	alias("admin", "status", "mwan", "overview"),
    	_("Load Balancing"), 600).acl_depends = { "luci-app-mwan3" }
    ```
    *(Aplicar `.acl_depends = { "luci-app-mwan3" }` também em `admin/network/mwan` na L41.)*
  - Impacto: Restaura controle de acesso ACL do LuCI e elimina dependência de global `nixio` não declarado.

### `mwan_Status()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L63-L72`) — Nota: S
- **O que faz e papel arquitetural:** Consulta `ubus call mwan3 status '{}'` e retorna o resultado em JSON HTTP (`application/json`), com fallback `{}`.
- **Contrato / forma correta de chamar:** Endpoint HTTP `GET /cgi-bin/luci/admin/status/mwan/interface_status`. Sem argumentos; read-only.
- **Chamadores reais e ordem:** Registrado em `index()` (`L29-L30`); consumido pela view `mwan/status_interface`.
- **Auditoria de engenharia:** Limpo, sem execução de shell (usa `ut.ubus` direto), trata retorno `nil` com `{}`.
- **Confronto com upstream:** `ubus` objeto `mwan3` método `status` (`openwrt-24.10/net/mwan3`).
- **Sugestão (se Nota < S):** N/A.

### `detailedStatus()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L74-L82`) — Nota: S
- **O que faz e papel arquitetural:** Executa `/usr/sbin/mwan3 status` sem argumentos de usuário e retorna a saída em `text/plain`.
- **Contrato / forma correta de chamar:** Endpoint HTTP `GET /cgi-bin/luci/admin/status/mwan/detailed_status`. Sem argumentos; read-only.
- **Chamadores reais e ordem:** Registrado em `index()` (`L31-L32`); consumido pela view `mwan/status_detail`.
- **Auditoria de engenharia:** Comando fixo sem parâmetros externos (zero risco de injection), trata saída vazia graciosamente.
- **Confronto com upstream:** `/usr/sbin/mwan3 status` (`openwrt-24.10/net/mwan3`).
- **Sugestão (se Nota < S):** N/A.

### `diagnosticsData()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L84-L239`) — Nota: D
- **O que faz e papel arquitetural:** Dispatcher HTTP de diagnósticos por interface Multi-WAN (`ping_gateway`, `ping_trackips`, `ping_custom`, `ping_1111`, `ping_google`, `traceroute_custom`, `check_rules`, `check_routes`, `hotplug_ifup`, `hotplug_ifdown`), contendo 3 funções auxiliares aninhadas.
- **Contrato / forma correta de chamar:** Endpoint `.leaf = true` `admin/status/mwan/diagnostics_display/<interface>/<task>[/<custom_target>]` (e parâmetros query/form `target` / `custom_target`).
- **Chamadores reais e ordem:** Registrado em `index()` (`L33-L34`); consumido pela view `root/usr/lib/lua/luci/view/mwan/status_diagnostics.htm` (Lote 6A).
- **Auditoria de engenharia:** **Múltiplos bugs P0 (`L3-P0-306`):**
  1. **Crash HTTP 500 por nil dereference (`L147-L152`):**
     ```lua
     local network = nw:get_network(interface)
     local device = network and network:get_interface()
     device = device:name()
     luci.http.prepare_content("text/plain")
     if device then
     ```
     Se `interface` estiver offline, for inválida ou não tiver dispositivo atribuído, `device` é `nil` e **L149 lança exceção fatal (`attempt to index local 'device' (a nil value)`) antes do `if device then` na L152!**
  2. **Crash HTTP 500 em `ping_trackips` (`L162-L165`):** `local trackips = uci:get("mwan3", interface, "track_ip"); if #trackips > 0 then` — se `track_ip` não estiver configurado, `trackips` é `nil` e `#trackips` **crasha**; se for uma string única em vez de lista, `pairs(trackips)` também crasha!
  3. **Crash HTTP 500 em `check_rules` e bug em `check_routes` (`L194-L198`, `L216-L217`):** Se `interface` não existir em `/etc/config/mwan3`, `getInterfaceNumber(interface)` retorna `nil` -> L195 `1000 + number` **crasha** com erro aritmético em `nil`; e L217 executa `ip route list table nil`.
  4. **Injeção de argumentos em `ping` e `traceroute` (`L179-L192`):** A regex `^[a-zA-Z0-9%-%.:_]+$` permite hífen `-` na **1ª posição** (ex.: `target=-s65000` ou `-f` ou `-m255`), e o comando `ping -I %s -c 5 -W 1 %s` / `traceroute -i %s -q 1 -w 1 -m 15 %s` não usa `--` antes do destino (e `mwan3` `ping` no BusyBox aceita opções após argumentos ou como flag!).
  5. **Mutações via HTTP GET sem verificação POST/CSRF (`L225-L230`):** Como a rota é `.leaf = true` (L34), `GET /admin/status/mwan/diagnostics_display/wan/hotplug_ifdown` executa `/usr/sbin/mwan3 ifdown 'wan'` (derrubando a WAN no mwan3!) sem validar método POST nem token CSRF.
  6. **Poluição de escopo global do módulo (`L85, L100, L120`):** As 3 funções internas foram declaradas sem `local`, sob `module(..., package.seeall)`, sobrescrevendo globais do módulo a cada requisição.
- **Confronto com upstream:** `openwrt/luci` `openwrt-21.02` `applications/luci-app-mwan3/luasrc/controller/mwan3.lua` (bugs #1–#3 e #6 herdados do 21.02; bug #4 introduzido pela customização ARK nos ramos `ping_custom`/`traceroute_custom`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-306`): Crashes nil (`device:name()`, `#trackips`, `1000 + number`), argument injection (`-` inicial), falta de `local` e mutações via GET.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L147-L166, L179-L198, L225-L230`):
    ```lua
    local device = network and network:get_interface()
    device = device:name()
    ...
    local trackips = uci:get("mwan3", interface, "track_ip")
    if #trackips > 0 then
    ...
    if host ~= "" and host:match("^[a-zA-Z0-9%-%.:_]+$") then
    	diag_command("ping -I %s -c 5 -W 1 %s 2>&1", device, host)
    ...
    local number = getInterfaceNumber(interface)
    local iif = 1000 + number
    ```
  - Depois:
    ```lua
    local dev_obj = network and network:get_interface()
    local device = dev_obj and dev_obj:name() or nil
    ...
    local trackips = uci:get("mwan3", interface, "track_ip")
    if type(trackips) == "string" then trackips = { trackips } end
    if type(trackips) == "table" and #trackips > 0 then
    ...
    if host ~= "" and host:match("^[a-zA-Z0-9][a-zA-Z0-9%-%.:_]*$") then
    	diag_command("ping -I %s -c 5 -W 1 -- %s 2>&1", device, host)
    ...
    local number = getInterfaceNumber(interface)
    if not number then
    	luci.http.write("Interface not found in mwan3 config")
    	return
    end
    local iif = 1000 + number
    ```
    E exigir `luci.http.getenv("REQUEST_METHOD") == "POST"` em `hotplug_ifup`/`hotplug_ifdown` + declarar `local function` para os 3 helpers internos.
  - Impacto: Elimina todos os crashes HTTP 500, fecha injeção de opções em `ping`/`traceroute` e protege `ifup`/`ifdown` contra CSRF via GET.

### `getInterfaceNumber()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L85-L98`) — Nota: B
- **O que faz e papel arquitetural:** Percorre as seções `interface` de `/etc/config/mwan3` em ordem para calcular o índice numérico 1-based usado pelo `mwan3` nas tabelas de roteamento (`1..250`) e regras `ip rule` (`1000+N`, `2000+N`).
- **Contrato / forma correta de chamar:** `$1` = `interface` (nome da seção UCI). Retorna inteiro `>= 1` ou `nil` se não existir.
- **Chamadores reais e ordem:** `diagnosticsData()` (`L142`, `L194`, `L216` — chamada redundante em L142 cujo resultado é descartado e recalculado em L194/L216!).
- **Auditoria de engenharia:** Declarada sem `local` (polui tabela do módulo). Retorna `nil` silenciosamente quando a interface não está em `mwan3`, mas os chamadores em L195/L217 não tratam `nil` (`L3-P0-306`).
- **Confronto com upstream:** `openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh:L244-L249` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh`): confirma índices `1000+id` e `2000+id` para regras de interface.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-306`): Declaração global polui tabela do módulo e chamada L142 é descartada.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L85, L142`):
    ```lua
    function getInterfaceNumber(interface)
    ...
    local number = getInterfaceNumber(interface)
    ```
  - Depois:
    ```lua
    local function getInterfaceNumber(interface)
    -- remover L142 duplicada e validar `if not number then ... end` em L194 e L216
    ```
  - Impacto: Elimina poluição global do módulo e evita leitura redundante do UCI `mwan3`.

### `diag_command()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L100-L118`) — Nota: C
- **O que faz e papel arquitetural:** Valida o endereço destino (`addr`), monta o comando shell com `ut.shellquote(device)` e `ut.shellquote(addr)`, abre pipe com `io.popen` e transmite a saída linha a linha na resposta HTTP.
- **Contrato / forma correta de chamar:** `cmd` (template com dois `%s`), `device` (interface L3), `addr` (IP/hostname). Sem retorno (escreve em `luci.http.write`).
- **Chamadores reais e ordem:** `diagnosticsData()` (`L156`, `L165`, `L181`, `L189`).
- **Auditoria de engenharia:**
  - Positivo: usa `ut.shellquote()` tanto para `device` quanto para `addr`, impedindo shell command injection (`;`, `|`, `$()`).
  - **Defeito (`L3-P0-306`):** (1) Declarada sem `local`; (2) L101 `addr:match("^[a-zA-Z0-9%-%.:_]+$")` aceita `-` inicial, permitindo injeção de flags em `ping`/`traceroute` (`-s`, `-f`, `-p`, `-m`) quando os templates não têm `--`; (3) se `addr` falhar na regex, retorna silenciosamente com corpo HTTP vazio (sem mensagem de erro, por exemplo em `ping_gateway` ou `ping_trackips`).
- **Confronto com upstream:** `luci.util.shellquote` (`https://raw.githubusercontent.com/openwrt/luci/openwrt-21.02/applications/luci-app-mwan3/luasrc/controller/mwan3.lua`) envolve com aspas simples (escapa metacaracteres shell, mas não impede o executável filho de interpretar argumento começando com `-` como flag).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-306`): Permite `-` inicial (argument injection em `ping`/`traceroute`) e polui global do módulo.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L100-L102`):
    ```lua
    function diag_command(cmd, device, addr)
    	if addr and addr:match("^[a-zA-Z0-9%-%.:_]+$") then
    		local util = io.popen(cmd %{ut.shellquote(device), ut.shellquote(addr)})
    ```
  - Depois:
    ```lua
    local function diag_command(cmd, device, addr)
    	if addr and addr:match("^[a-zA-Z0-9][a-zA-Z0-9%-%.:_]*$") then
    		local util = io.popen(cmd %{ut.shellquote(device), ut.shellquote(addr)})
    ```
    *(com `--` antes do `%s` final nos templates `ping`/`traceroute` em L156, L165, L181, L189).*
  - Impacto: Bloqueia injeção de flags em `ping`/`traceroute` e remove poluição global.

### `get_gateway()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L120-L138`) — Nota: B
- **O que faz e papel arquitetural:** Consulta `ubus network.interface.<iface>_4` (fallback `<iface>`) e busca a rota com `target == "0.0.0.0"` para retornar o `nexthop` IPv4 usado no teste `ping_gateway`.
- **Contrato / forma correta de chamar:** `interface` = nome lógico da interface; retorna string IP ou `nil`.
- **Chamadores reais e ordem:** `diagnosticsData()` (`L154`).
- **Auditoria de engenharia:** (1) Declarada sem `local`; (2) L132-L133 não filtra `nexthop == "0.0.0.0"` (em algumas interfaces PPPoE ou ponto-a-ponto sem gateway explícito, `nexthop` pode vir `"0.0.0.0"`, fazendo `ping -I pppoe-wan ... 0.0.0.0` pingar localhost em vez de reportar ausência de gateway); (3) L124 interpola `"network.interface.%s_4" % interface` sem sanitizar `interface` (inofensivo no ubus, retorna `nil`).
- **Confronto com upstream:** `openwrt/netifd` `ubus network.interface.<iface> status` (`route[].target` / `route[].nexthop`, `openwrt-21.02` `mwan3.lua` L120-L138 em `https://raw.githubusercontent.com/openwrt/luci/openwrt-21.02/applications/luci-app-mwan3/luasrc/controller/mwan3.lua`).
- **Sugestão (se Nota < S):**
  - Problema (`L3-P0-306`): Declaração global e falta de filtro contra `nexthop == "0.0.0.0"`.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L120, L132-L134`):
    ```lua
    function get_gateway(interface)
    ...
    if dump.route[_].target == "0.0.0.0" then
    	gateway = dump.route[_].nexthop
    end
    ```
  - Depois:
    ```lua
    local function get_gateway(interface)
    ...
    if route.target == "0.0.0.0" and route.nexthop and route.nexthop ~= "0.0.0.0" then
    	gateway = route.nexthop
    end
    ```
  - Impacto: Impede `ping` para `0.0.0.0` (localhost) em interfaces ponto-a-ponto sem nexthop explícito e remove poluição global.

### `troubleshootingData()` (`root/usr/lib/lua/luci/controller/mwan3.lua:L241-L366`) — Nota: C
- **O que faz e papel arquitetural:** Gera um dump diagnóstico `text/plain` contendo versão OpenWrt/LuCI, `ip a show`, `ip route show`, `ip rule show`, tabelas de roteamento `1..250` (extraídas em 1 único `ip route show table all`) e regras de firewall mangle do `mwan3`.
- **Contrato / forma correta de chamar:** Endpoint HTTP `GET /cgi-bin/luci/admin/status/mwan/troubleshooting_display`. Sem argumentos; read-only.
- **Chamadores reais e ordem:** Registrado em `index()` (`L35-L36`); consumido pela view `mwan/status_troubleshooting`.
- **Auditoria de engenharia:**
  - Positivo: A refatoração do ARK em L320-L340 substituiu o loop upstream de **250 forks** (`for i=1,250 do ip route list table %d`) por **1 único fork** (`ip route show table all`), excelente ganho de latência e CPU!
  - **Defeito funcional comprovado (P1 — `L3-P1-308`):** Em L344-L355:
    ```lua
    local has_fw4 = nixio.fs.access("/sbin/fw4") or (sys.exec("nft list table inet fw4 2>/dev/null") ~= "")
    if has_fw4 then
    	output = ut.trim(sys.exec("nft list table inet mwan3 2>/dev/null"))
    	if output == "" then
    		output = ut.trim(sys.exec("nft list chain inet fw4 mangle_forward 2>/dev/null"))
    	end
    	luci.http.write("Output of \"nft list table inet mwan3\"")
    ```
    O pacote upstream **`mwan3` NÃO usa `table inet mwan3`** — tanto no `openwrt-24.10` (`PKG_VERSION:=2.11.16`) quanto no `master`/25.12 (`PKG_VERSION:=2.12.5`), `mwan3` ainda depende de `+iptables +iptables-mod-conntrack-extra +iptables-mod-ipopt` e instala suas regras via `iptables-nft` na tabela **`ip mangle`** / **`ip6 mangle`**! Assim, em todo roteador `fw4`, `nft list table inet mwan3` sempre retorna vazio, o fallback imprime a chain `inet fw4 mangle_forward` (que **não** contém as chains `mwan3_*`!) sob o título enganoso `"Output of \"nft list table inet mwan3\""`, ocultando completamente as regras reais do `mwan3` no troubleshooting!
- **Confronto com upstream:**
  - `openwrt/packages` `openwrt-24.10` `net/mwan3/Makefile:L11,L24-L30` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/Makefile`) e `master` `net/mwan3/Makefile:L11,L24-L30` (`https://raw.githubusercontent.com/openwrt/packages/master/net/mwan3/Makefile`): `mwan3` 2.11.16 e 2.12.5 continuam usando `iptables`/`iptables-nft` (`*mangle` em `files/lib/mwan3/mwan3.sh:L256-L263`).
  - `openwrt/firewall4` `master` `root/usr/share/firewall4/templates/ruleset.uc:L461-L475` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`): `chain mangle_forward` em `table inet fw4` contém apenas regras `fw4` (MSS clamping/custom mangle), jamais regras `mwan3`.
- **Sugestão (se Nota < S):**
  - Problema (`L3-P1-308`): Busca `table inet mwan3` inexistente em vez de `iptables -t mangle` / `nft list table ip mangle`.
  - Antes (`root/usr/lib/lua/luci/controller/mwan3.lua:L344-L355`):
    ```lua
    local has_fw4 = nixio.fs.access("/sbin/fw4") or (sys.exec("nft list table inet fw4 2>/dev/null") ~= "")
    local output = ""
    if has_fw4 then
    	output = ut.trim(sys.exec("nft list table inet mwan3 2>/dev/null"))
    	if output == "" then
    		output = ut.trim(sys.exec("nft list chain inet fw4 mangle_forward 2>/dev/null"))
    	end
    	luci.http.write("Output of \"nft list table inet mwan3\"")
    else
    	output = ut.trim(sys.exec("iptables -L -t mangle -v -n 2>/dev/null"))
    	luci.http.write("Output of \"iptables -L -t mangle -v -n\"")
    end
    ```
  - Depois:
    ```lua
    local output = ut.trim(sys.exec("iptables -L -t mangle -v -n 2>/dev/null"))
    if output ~= "" then
    	luci.http.write("Output of \"iptables -L -t mangle -v -n\"")
    else
    	output = ut.trim(sys.exec("nft list table ip mangle 2>/dev/null"))
    	if output ~= "" then
    		luci.http.write("Output of \"nft list table ip mangle\"")
    	else
    		output = ut.trim(sys.exec("nft list table inet mwan3 2>/dev/null"))
    		luci.http.write("Output of \"nft list table inet mwan3\"")
    	end
    end
    ```
  - Impacto: Exibe as regras reais do `mwan3` tanto em `fw3` (`iptables-legacy`) quanto em `fw4` (`iptables-nft` / `table ip mangle`), mantendo compatibilidade futura caso uma futura versão do `mwan3` migre para `table inet mwan3`.

---

## Achados da Parte 3

| ID | Sev | Arquivo:Linhas | Resumo | Referência |
|---|---|---|---|---|
| `L3-P0-301` | P0 | `root/usr/lib/ark/modules/netwatch.sh:L475-L526` | `_netwatch_probe_udp` passa `addrs[0]` (`AddressInfo`) em vez de `addrs[0].addr` (`SocketAddress`) para `s.connect()`, conectando UDP a `0.0.0.0:0` -> reescrito pelo kernel para `127.0.0.1:0` (mesmo com `SO_BINDTODEVICE`), recebendo `ECONNREFUSED` local e reportando falso positivo `OK\|0.2\|ICMP_UNREACH` mesmo com a WAN offline; `s.send` sem checagem e `AF_INET` hardcoded. | `jow-/ucode` `lib/socket.c:L748-L840,L1505-L1516`; Linux `v6.12` `net/ipv4/route.c:L2723-L2731`, `net/ipv4/udp.c:L1122-L1136` |
| `L3-P0-302` | P0 | `root/usr/lib/ark/modules/netwatch.sh:L311-L316,L376-L379,L430-L433,L591-L598,L633-L638,L676-L679,L1476-L1477` | Hooks de teste `. /tmp/ark_netwatch_mock_env.sh` e execução de `/tmp/ark_mock_{icmp_probe,udp_probe,traceroute}` ativos em **produção** (sem guarda `[ -n "${ARK_ROOT:-}" ]`). Como `/tmp` é `1777`, qualquer processo não privilegiado obtém escalonamento local de privilégio para `root`. | OpenWrt `/tmp` (`01777`); padrão seguro em `devices.sh:L533` |
| `L3-P0-303` | P0 | `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L17-L36`; `root/etc/odhcp6c.user.d/10-ark-ipv6-hygiene:L10-L12` | Auto-sabotagem pelo arquivo de debounce `/tmp/ark-ipv6-hygiene.ts` compartilhado com `common.sh:L1959-L1968` (3s): `15-ark-ipv6-hygiene:L26` grava o timestamp e anula 100% da própria chamada em L36; `10-ark-ipv6-hygiene:L11` faz `sleep 2` (< 3s) anulando 100% da 2ª passada em L12 e ainda cancela `ark_sync_clat_p2p_routes`/`ark_sync_lan_ipv6_dns` no hotplug `ifupdate` subsequente. | `openwrt-24.10` `odhcp6c/files/dhcpv6.script:L238-L242`; RFC 9096; `common.sh:L1959-L1968` |
| `L3-P0-304` | P0 | `root/usr/lib/ark/pppoe-turbo.sh:L43-L63` | `_ark_pppoe_sid_to_hex` usa `uname -m` testando `mips*el*\|mips*le*` antes de `mips*`. No Linux, `UTS_MACHINE` é sempre `mips` para BE e LE, invertendo os bytes do Session ID em 100% dos roteadores `ramips/mt7621` (LE). | Linux `v6.12` `arch/mips/Makefile:L45,L49`, `drivers/net/ppp/pppoe.c:L1042-L1043`; RFC 2516 |
| `L3-P0-305` | P0 | `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L200-L245` | `_ark_pppoe_probe_worker` valida `traceroute -m 3 -F ... \| grep -Eq ' [0-9]+\.[0-9]+ ms'` (e `traceroute6`), aprovando falsamente MTU 1500 tanto quando um salto rejeita o pacote com `<rtt> ms !F-1492` quanto quando só o salto 1 (BRAS) responde e os saltos 2–3 descartam 1500B (buraco negro PMTUD). | `mirror/busybox` `networking/traceroute.c:L152-L157,L1215-L1218`; RFC 4638 |
| `L3-P0-306` | P0 | `root/usr/lib/lua/luci/controller/mwan3.lua:L19,L41,L101,L147-L169,L179-L230` | Múltiplos defeitos críticos em `mwan3.lua`: crashes HTTP 500 por nil dereference (`device:name()` antes de `if device`, `#trackips` sobre `nil`, `1000 + number` com `number == nil`), injeção de flags via `-` inicial em `ping`/`traceroute` sem `--`, remoção de `.acl_depends = { "luci-app-mwan3" }`, e `mwan3 ifup/ifdown` executados via HTTP GET sem CSRF/POST. | `openwrt/luci` `openwrt-21.02` `mwan3.lua:L16-L42` |
| `L3-P1-301` | P1 | `root/usr/lib/ark/pppoe-turbo.sh:L181-L294` | `ark_pppoe_passive_mtu_heal` monitora `/proc/net/snmp` (`Tcp: OutSegs/RetransSegs`, `Ip: FragFails`) e `TCPMTUPFail`, que no kernel Linux só contabilizam tráfego TCP local do roteador ou fragmentação local, permanecendo cegos a buracos negros RFC 4638 de tráfego encaminhado LAN->WAN enquanto sofrem falsos gatilhos por retransmissão Wi-Fi no LuCI. | Linux `v6.12` `net/ipv4/ip_output.c:L587-L594`, `net/ipv4/tcp_output.c:L3393-L3395`, `net/ipv4/tcp_input.c:L2792-L2798`; RFC 4638 |
| `L3-P1-302` | P1 | `root/usr/lib/ark/modules/port_topology.sh:L100-L135,L660-L666` | `ark_port_parse_max_speed_mbps` concatena o JSON bruto de `ubus network.device status`, incluindo `"link-partner-advertising"`; uma porta física 1G ligada a switch/ONT 2.5G/10G é classificada como `2.5G`/`10G` e dispara falso alerta `link_degraded: true`. | `openwrt/netifd` `master` `system-linux.c:L3887-L3897` |
| `L3-P1-303` | P1 | `root/usr/lib/ark/modules/port_topology.sh:L447-L464` | `ark_port_discover_all` (modo `swconfig`) exclui `num_p == 0` assumindo CPU=0 e enumera todas as portas de `board.json` sem filtrar por `role`: em switches com CPU em 5/6 e LAN na porta 0, remove a LAN 0 real e cria falsa porta física para a porta CPU. | `openwrt-24.10` `lib/functions/uci-defaults.sh:L249-L292` |
| `L3-P1-304` | P1 | `root/usr/lib/ark/modules/netwatch.sh:L268-L273,L1813-L1895` | `netwatch_config_set` rejeita `duration_value` de `1..4` (quebrando modo `hours` 1–4h), passa `$(json_escape "$tr")` via `awk -v` que reinterpreta `\` (como `_netwatch_sanitize_label` não remove `\`, corrompe `status.json`), omite `wan_iface` do patch e não executa `uci revert` em erro mid-loop. | POSIX `awk -v`; OpenWrt UCI staged deltas |
| `L3-P1-305` | P1 | `root/usr/lib/ark/modules/netwatch.sh:L1963-L1981` | `netwatch_clear` envia `kill -HUP` ao PID sem validar `/proc/<pid>/comm`; no daemon fallback shell (`ark-netwatchd:L60` com `trap ... HUP`), `SIGHUP` mata o daemon (e pode matar processo alheio se PID reciclado). | `root/usr/sbin/ark-netwatchd:L60`; `ark-netwatchd.uc:L1578` |
| `L3-P1-306` | P1 | `root/usr/lib/ark/modules/netwatch.sh:L754-L756,L1317-L1321,L1932` | `_netwatch_append_minute` reescreve `minute.csv` inteiro (até 43.200 linhas) a cada 1s com janela não-atômica entre `mv` e `>>`; `netwatch_collect_tick:L1320` injeta `"0"` na janela p95 durante falhas (diluindo o p95 para baixo); `netwatch_start`/`netwatch-probe-once` executam `netwatch_collect_tick` concorrentemente com `ark-netwatchd.uc` sem lock. | POSIX `rename(2)` / tmpfs concurrency |
| `L3-P1-307` | P1 | `root/etc/init.d/ark-autowan:L16,L22-L24`; `root/etc/init.d/ark-port-ledd:L13`; `root/etc/init.d/ark-rainbowd:L10-L16` | `ark-autowan` remove lock/state em `stop_service()` **antes** de `procd_kill` (deve ser `service_stopped()`); além disso, `ark-autowan`, `ark-port-ledd` e `ark-rainbowd` configuram `respawn 3600 5 0` (`respawn_retry=0` = respawn infinito a cada 5s, especialmente arriscado em `ark-rainbowd` com default `enabled=1`/`effect=rainbow`). | `openwrt-24.10` `rc.common:L156-L163`; `openwrt/procd` `service/instance.c:L913` |
| `L3-P1-308` | P1 | `root/usr/lib/lua/luci/controller/mwan3.lua:L344-L355` | `troubleshootingData` consulta `nft list table inet mwan3` em sistemas `fw4`, mas upstream `mwan3` (2.11.16 no 24.10 e 2.12.5 no master) ainda usa `iptables-nft` (`table ip mangle`/`ip6 mangle`), retornando vazio ou `fw4 mangle_forward` sem regras `mwan3`; conflita com `luci-app-mwan3`. | `openwrt/packages` `openwrt-24.10` e `master` `net/mwan3/Makefile`, `mwan3.sh:L256-L263`; `openwrt/firewall4` `ruleset.uc:L461-L475` |
| `L3-P1-309` | P1 | `root/etc/ppp/ip-up.d/99-ark-mtu:L6-L41`; `root/etc/hotplug.d/iface/05-ark-pppoe-babyjumbo:L111` | `ppp-up` dispara `proto_send_update` (`ifup` -> `05-ark-pppoe-babyjumbo`) antes de rodar `/etc/ppp/ip-up.d/99-ark-mtu`: em modo manual sem `device_mtu` ou com `wan_profiles.*_manual_mtu > 1492`, `99-ark-mtu` pode rebaixar o MTU para 1492 após o hotplug; `uci_cmd` sofre word-splitting com espaços em `ARK_ROOT`; falta `exit 0` em `99-ark-mtu` e o modo está `100644` no índice Git (`0700` no working tree macOS; AL-ARK-025 exige `0755`). | `openwrt-24.10` `ppp/files/lib/netifd/ppp-up:L13-L19`; AL-ARK-025 |
| `L3-P2-301` | P2 | `root/etc/init.d/ark-pppoe-early:L5,L13-L19` | `USE_PROCD=0` satisfaz `[ -n "$USE_PROCD" ]` em `rc.common:L121`, carregando `procd.sh` em `S21` e sobrescrevendo `start()`/`stop()` por wrappers procd que registram serviço vazio no ubus se `start`/`restart` for chamado. | `openwrt-24.10` `rc.common:L121-L163` |
| `L3-P2-302` | P2 | `root/usr/lib/ark/pppoe-turbo.sh:L68,L73,L169` | `ac_mac` não inicializada em `ark_pppoe_xray_json` quebra sob `set -u` se `/proc/net/pppoe` estiver vazio/ausente; `uci_cmd` sofre word-splitting com espaços em `ARK_ROOT`. | POSIX `set -u` |
| `L3-P2-303` | P2 | `root/usr/lib/ark/modules/port_topology.sh:L168,L289,L645-L647` | Testa `[ -d "<user_port>/dsa" ]`, mas em Linux DSA o sysfs `dsa/` (`dsa/tagging`) existe apenas no **conduit** (`eth0/dsa/`), não nas portas de usuário; `_ark_pt_read_port_telemetry:L645-L647` executa `ethtool` do host mesmo em modo sandbox (`ARK_ALLOW_PORT_TOOLS_IN_SANDBOX=0`). | Linux `v6.12` `net/dsa/conduit.c:L401`, `Documentation/networking/dsa/dsa.rst:L152` |
| `L3-P2-304` | P2 | `root/usr/lib/ark/modules/netwatch.sh:L111-L128,L1626,L1904` | `netwatch_ensure_config` faz até 3 `uci commit equipe_dashboard` em flash a partir de endpoints read-only sem lock (`netwatch_status_json`, `netwatch_history_json`) e antes do fast-path `status.json`; `netwatch_start:L1904` grava `$4` (`wan_iface`) sem regex de validação. | `common.sh:L3465`; OpenWrt UCI |
| `L3-P2-305` | P2 | `root/etc/hotplug.d/iface/55-ark-upnp-resync:L20-L39` | Lock `/tmp/ark_upnp_resync.lock` em `/tmp` world-writable exige `[ -r "$_lock_dir/ts" ]` para expirar órfão (pré-criação sem `ts` trava resync indefinidamente); mover para `/var/lock/` e tratar diretório sem `ts`. | `openwrt-24.10` `net/miniupnpd/files/miniupnpd.hotplug` |
| `L3-P2-306` | P2 | `root/etc/uci-defaults/99-ark-router-mwan3:L5-L7,L12` | Remove `/usr/lib/lua/luci/controller/mwan3.lua` do rootfs (quebrando rastreamento `apk`/`opkg`) e conta apenas `^wan([0-9]+)?$` (ignorando `wwan*` como 2ª WAN no primeiro boot). | OpenWrt `uci-defaults` |
| `L3-P2-307` | P2 | `root/usr/lib/ark/modules/netwatch.sh:L254-L266,L381,L566,L683,L1593-L1603` | `_netwatch_daemon_running` não verifica `/proc/<pid>/comm` contra PID reciclado e vaza para `/var/run` do host em sandbox; `_netwatch_valid_host` aceita IPv6, mas probes UDP/traceroute/ICMP de `netwatch.sh` forçam IPv4 (`AF_INET`/`-4`). | Linux `procfs` `/proc/<pid>/comm` |

---

## Referências consultadas (Parte 3)

1. `jow-/ucode` (`master`, commit `dcfb42f`) `lib/socket.c`: `https://raw.githubusercontent.com/jow-/ucode/master/lib/socket.c`
2. `jow-/ucode` (`master`) `types.c` e `include/ucode/types.h`: `https://raw.githubusercontent.com/jow-/ucode/master/types.c` e `https://raw.githubusercontent.com/jow-/ucode/master/include/ucode/types.h`
3. Linux Kernel `v6.12` `drivers/net/ppp/pppoe.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/net/ppp/pppoe.c?h=v6.12`
4. Linux Kernel `v6.12` `arch/mips/Makefile`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/mips/Makefile?h=v6.12`
5. Linux Kernel `v6.12` `net/ipv4/datagram.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/datagram.c?h=v6.12`
6. Linux Kernel `v6.12` `net/ipv4/udp.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/udp.c?h=v6.12`
7. Linux Kernel `v6.12` `include/net/route.h`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/include/net/route.h?h=v6.12`
8. Linux Kernel `v6.12` `net/ipv4/route.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/route.c?h=v6.12`
9. Linux Kernel `v6.12` `net/ipv4/ip_output.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/ip_output.c?h=v6.12`
10. Linux Kernel `v6.12` `net/ipv4/tcp_output.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_output.c?h=v6.12`
11. Linux Kernel `v6.12` `net/ipv4/tcp_input.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/ipv4/tcp_input.c?h=v6.12`
12. Linux Kernel `v6.12` `net/dsa/user.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/dsa/user.c?h=v6.12`
13. Linux Kernel `v6.12` `net/dsa/conduit.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/dsa/conduit.c?h=v6.12`
14. Linux Kernel `v6.12` `Documentation/networking/dsa/dsa.rst`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/Documentation/networking/dsa/dsa.rst?h=v6.12`
15. Linux Kernel `v6.12` `net/core/net-sysfs.c`: `https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/net/core/net-sysfs.c?h=v6.12`
16. OpenWrt `openwrt-24.10` `package/base-files/files/etc/rc.common`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
17. OpenWrt `openwrt-24.10` `package/base-files/files/sbin/hotplug-call`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/sbin/hotplug-call`
18. OpenWrt `openwrt-24.10` `package/base-files/files/lib/functions/uci-defaults.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/lib/functions/uci-defaults.sh`
19. OpenWrt `openwrt-24.10` `package/system/procd/files/procd.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`
20. OpenWrt `procd` (`master`) `service/instance.c`: `https://raw.githubusercontent.com/openwrt/procd/master/service/instance.c`
21. OpenWrt `netifd` (`master`) `system-linux.c`: `https://raw.githubusercontent.com/openwrt/netifd/master/system-linux.c`
22. OpenWrt `firewall4` (`master`) `root/usr/share/firewall4/templates/ruleset.uc`: `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`
23. OpenWrt `openwrt-24.10` `package/network/services/ppp/files/lib/netifd/ppp-up`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`
24. OpenWrt `openwrt-24.10` `package/network/services/ppp/files/ppp.sh`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`
25. OpenWrt `openwrt-24.10` `package/network/ipv6/odhcp6c/files/dhcpv6.script`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
26. OpenWrt `packages` (`openwrt-24.10` e `master`) `net/mwan3/Makefile` e `files/lib/mwan3/mwan3.sh`: `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/Makefile`, `https://raw.githubusercontent.com/openwrt/packages/master/net/mwan3/Makefile`, `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh`
27. OpenWrt `packages` (`openwrt-24.10`) `net/miniupnpd/files/miniupnpd.hotplug`: `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/miniupnpd/files/miniupnpd.hotplug`
28. OpenWrt `luci` (`openwrt-21.02` e `openwrt-24.10`) `luci-app-mwan3`: `https://raw.githubusercontent.com/openwrt/luci/openwrt-21.02/applications/luci-app-mwan3/luasrc/controller/mwan3.lua` e `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/applications/luci-app-mwan3/root/usr/share/luci/menu.d/luci-app-mwan3.json`
29. BusyBox (`master`) `networking/traceroute.c`: `https://raw.githubusercontent.com/mirror/busybox/master/networking/traceroute.c`
30. PPP Project (`master`) `pppd/plugins/pppoe/common.c`: `https://raw.githubusercontent.com/ppp-project/ppp/master/pppd/plugins/pppoe/common.c`
31. IETF RFC 2516 (PPPoE): `https://www.rfc-editor.org/rfc/rfc2516.txt`
32. IETF RFC 4638 (PPPoE MRU/MTU > 1492): `https://www.rfc-editor.org/rfc/rfc4638.txt`
33. IETF RFC 9096 (Improving General Behavior of CE Routers on IPv6 Prefix Changes): `https://www.rfc-editor.org/rfc/rfc9096.txt`
34. IETF RFC 4861 (Neighbor Discovery for IPv6): `https://www.rfc-editor.org/rfc/rfc4861.txt`
35. IETF RFC 8106 (IPv6 RA Options for DNS Configuration): `https://www.rfc-editor.org/rfc/rfc8106.txt`
36. IETF RFC 3550 (RTP — cálculo de jitter EWMA 1/16, Seção 6.4.1): `https://www.rfc-editor.org/rfc/rfc3550.txt`
37. OpenWrt `procd` (`master`) `initd/early.c` (permissões `/tmp` `01777` e `/tmp/lock` `0755`): `https://raw.githubusercontent.com/openwrt/procd/master/initd/early.c`
38. OpenWrt Docs — UCI system: `https://openwrt.org/docs/guide-user/base-system/uci`
39. OpenWrt Docs — UCI defaults: `https://openwrt.org/docs/guide-developer/uci-defaults`
40. POSIX.1-2017 (`awk` `-v` escapes): `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/awk.html`
41. `tohojo/sqm-scripts` (`master`) `src/defaults.sh`: `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/defaults.sh`
