# Auditoria ARK Router v2.2.31 — Lote 3 (Parte 2): `network.sh` e `network_ipv6_mwan.sh`

- **Escopo:**
  1. `root/usr/lib/ark/modules/network.sh` (2.814 linhas) — 11 funções shell + 36 ramos do dispatcher `handle_network()` (1 função `awk` embutida `has_tok()` em L2669 sinalizada como falso positivo de funções shell).
  2. `root/usr/lib/ark/modules/network_ipv6_mwan.sh` (2.401 linhas) — 32 funções shell.
- **Versão auditada:** `2.2.31` — confirmada sem divergências em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`), commit `9ed78c34` na branch `main`.
- **Modo:** SOMENTE LEITURA do código (nenhum arquivo versionado alterado).

## Contagem de funções (comandos reais)

```sh
for f in root/usr/lib/ark/modules/network.sh root/usr/lib/ark/modules/network_ipv6_mwan.sh; do
  echo "== $f"
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f"
  echo "count: $(rg -c '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f")"
done
```

Checagem complementar de falsos negativos (`rg -n '^\s*function\s|\(\)\s*$|\(\)\s*\{' "$f" | rg -v '^\d+:[A-Za-z_]'`):
- `network.sh`: `L1424: write_mwan_pbr_rule()` (já incluída nas 11 — função aninhada dentro do ramo `mwan-rule-add` de `handle_network()`) e `L2669: function has_tok(...)` (função `awk` embutida em string single-quoted dentro de `pppoe-log`, **não** é função shell).
- `network_ipv6_mwan.sh`: 0 falsos positivos e 0 falsos negativos.

Contagem dos ramos `case` de `handle_network()` (`rg -n '^\t[a-z0-9_|*-]+\)' root/usr/lib/ark/modules/network.sh`): **36 ramos** (L521–L2813).

| Arquivo | Linhas | Funções encontradas | Funções auditadas | Ramos `case` encontrados | Ramos `case` auditados |
|---|---:|---:|---:|---:|---:|
| `root/usr/lib/ark/modules/network.sh` | 2.814 | 11 | 11/11 | 36 | 36/36 |
| `root/usr/lib/ark/modules/network_ipv6_mwan.sh` | 2.401 | 32 | 32/32 | — | — |
| **Total** | **5.215** | **43** | **43/43** | **36** | **36/36** |

---

# 1. `root/usr/lib/ark/modules/network.sh`

`Funções encontradas: 11 | Funções auditadas: 11/11 | Ramos handle_network() encontrados: 36 | Ramos auditados: 36/36`

### `_ark_check_lan_lockout()` (`root/usr/lib/ark/modules/network.sh:L20-L58`) — Nota: B
- **O que faz e papel arquitetural:** Guarda anti-lockout acionada antes de reatribuir uma porta física para WAN; garante que reste ao menos 1 interface LAN acessível (Wi-Fi ativo ou >= 1 porta cabeada na VLAN 1 / `br-lan`).
- **Contrato / forma correta de chamar:** `_ark_check_lan_lockout <iface> <old_phys> <new_phys> <wan1_was_disabled>`. Exige `common.sh` (`is_swconfig`, `find_switch_vlan`, `swconfig_port_num`, `lan_bridge_section`). Retorna `0` (permitido) ou `1` (bloqueado).
- **Chamadores reais e ordem:** Chamada exclusiva em `network.sh:L834` (ramo `wan-save`). Ordem e tipos corretos.
- **Auditoria de engenharia:** POSIX `ash` limpo (`local`, quoting seguro). **Defeito real de lógica de segurança (`L23`)**: `uci -q show wireless 2>/dev/null | grep -q "\.disabled='0'"` considera Wi-Fi ativo mesmo quando o **rádio** (`wifi-device`, ex.: `wireless.radio0.disabled='1'`) está desativado ou quando `wifi-iface` não possui `disabled` explícito (no OpenWrt stock `disabled` omitido = habilitado, e rádio `disabled='1'` desliga todos os VIFs dele). Além disso, em DSA `L47`, se `network.$(lan_bridge_section).ports` falhar em roteadores com `network.lan.ports` ou múltiplos `config device` `br-lan` sem seção `lan` resolvida, `[ -n "$br_ports" ] || return 0` faz fail-open (permite lockout). Em `swconfig` `L28/L30`, também faz fail-open quando `v1_sec`/`v1_ports` estiver vazio.
- **Confronto com upstream:** OpenWrt `wifi-scripts` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`) e `netifd/wireless.c` tratam `disabled` no `wifi-device` como chave mestra que derruba todas as interfaces `wifi-iface` associadas; `system_network_mode_get()` em `network_ipv6_mwan.sh:L192-L200` já verifica corretamente ambos (`w_dis != 1 && r_dis != 1`).
- **Sugestão (`L3-P1-201`):**
  - Problema: falso positivo de "Wi-Fi ativo" quando o `wifi-device` está `disabled='1'` mas o `wifi-iface` tem `disabled='0'`, permitindo lockout físico total.
  - Antes (`network.sh:L23-L24`):
    ```sh
    uci -q show wireless 2>/dev/null | grep -q "\.disabled='0'" && wifi_active=1
    [ "$wifi_active" = "1" ] && return 0
    ```
  - Depois:
    ```sh
    local w_sec w_dis r_dev r_dis
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([A-Za-z0-9_@\[\]-]*\)=wifi-iface$/\1/p'); do
        w_dis="$(uci -q get "wireless.$w_sec.disabled" 2>/dev/null || echo 0)"
        r_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || true)"
        r_dis="$( [ -n "$r_dev" ] && uci -q get "wireless.$r_dev.disabled" 2>/dev/null || echo 0 )"
        if [ "$w_dis" != "1" ] && [ "$r_dis" != "1" ]; then
            wifi_active=1
            break
        fi
    done
    [ "$wifi_active" = "1" ] && return 0
    ```
  - Impacto: evita lockout administrativo em roteadores com rádio desligado mas `wifi-iface.disabled='0'`; overhead desprezível (executado apenas no clique de salvar WAN).

### `apply_wan_proto()` (`root/usr/lib/ark/modules/network.sh:L60-L220`) — Nota: C
- **O que faz e papel arquitetural:** Configura parâmetros UCI de protocolo WAN (`dhcp`, `pppoe`, `static`), opções de estabilidade PPPoE (`keepalive`, `keepalive_adaptive`, `pppd_options`, `host_uniq`, `ac`, `service`), MTU/Baby Jumbo RFC 4638, DNS WAN e MAC clonado.
- **Contrato / forma correta de chamar:** `apply_wan_proto <iface> <proto> <username> <password> <ipaddr> <netmask> <gateway> <dns> <macaddr> [host_uniq] [ac] [service] [host_uniq_set] [ac_set] [service_set]`. Exige `common.sh`, `validation.sh`. Não faz `uci commit`. Retorna `0` ou `2` em erro de validação.
- **Chamadores reais e ordem:**
  - `network.sh:L1090` (ramo `wan-save`): passa todos os 15 argumentos na ordem exata.
  - `ezsetup.sh:L1666` e `ezsetup.sh:L1697`: passam 9 argumentos (`host_uniq_set`/`ac_set`/`service_set` caem no default `0`, preservando opções existentes).
- **Auditoria de engenharia:**
  1. **Validação tardia muta UCI antes de retornar erro (`L67-L82`, `L163-L164`, `L205`)**: `uci -q set network.$iface.proto=$proto` e `uci -q delete` de `macaddr/username/ipaddr/netmask/gateway` ocorrem **antes** de validar `username` no PPPoE (`L82`), `valid_ipv4` no `static` (`L163-L164`) ou `valid_ip` no `dns` (`L205`). Se o chamador for `ezsetup.sh` (que não dá `exit`, continua e chama `uci commit network` no fim) ou se outro código commitar `network`, a interface WAN fica corrompida sem `username`/`ipaddr`/`gateway`.
  2. **Uso de `pppd_options` para `holdoff 5` em vez da opção nativa `holdoff` (`L94-L104`)**: no `ppp.sh` do OpenWrt (21.02, 24.10 e 25.12), existe `proto_config_add_int holdoff` que passa `${holdoff:+holdoff "$holdoff"}` ao `pppd`. Injetar `holdoff 5` dentro de `pppd_options` funciona mas duplica/conflita caso o usuário ou LuCI configure `option holdoff` nativo (já que `$pppd_options` vem no final da linha de comando e sobrescreve sem atualizar o campo UCI `holdoff`).
  3. **Opção `network.$iface.device_mtu` não existe no `netifd` (`L74`, `L140`, `L142`, `L176`, `L192`)**: `device_mtu` é metadado proprietário do ARK Router (usado por `05-ark-pppoe-babyjumbo`, `99-ark-mtu` e `doctor.sh`), enquanto o `netifd` lê `mtu` em `config device` (aplicado via `ark_ensure_phys_device_mtu`). Como o contrato interno ARK usa `device_mtu` consistentemente com `ark_ensure_phys_device_mtu`, não é erro funcional — mas vale registrar que `netifd` ignora `device_mtu`.
  4. **Sobrescrita incondicional de `peerdns=0` mesmo com `dns=""` (`L202-L206`)**: ao salvar WAN sem DNS customizado (`dns=""`), `apply_wan_proto` grava `network.$iface.peerdns=0` e apaga `network.$iface.dns`! Se `dnsmasq` não estiver com `noresolv=1` e upstream hardcoded, o roteador **perde todos os servidores DNS do ISP** no `/tmp/resolv.conf.d/resolv.conf.auto`, quebrando resolução local (`opkg`/`apk`, NTP, `dnsmasq` stock). Em `wan-save`, `dns` vem vazio sempre que o usuário deixa os campos DNS da WAN em branco esperando usar o DNS da operadora ou do DNS Turbo.
  5. **Conflito de IPv6 PPPoE `ipv6=auto` + `network.wan6` (`L106-L115`)**: quando `cur_v6` está vazio e `iface=wan`, define `network.wan.ipv6=auto`. No upstream `ppp.sh:L98-L104` e `ppp6-up:L19-L36`, `ipv6=auto` faz o `ppp6-up` disparar `ubus call network add_dynamic` criando a interface dinâmica `wan_6` (proto `dhcpv6`, `ifname=@wan`), **enquanto `enable_ipv6_dual_stack()` (`network_ipv6_mwan.sh:L589-L595`) cria estaticamente `network.wan6` (`device=@wan`)**. Ter `wan6` estática + `wan_6` dinâmica simultaneamente executa **dois processos `odhcp6c` concorrentes** no mesmo `pppoe-wan`, disputando DHCPv6-PD e sobrescrevendo rotas/DNS no `netifd`.
  6. **Preservação de estado / `disable_ipv6=0` sem `ARK_ROOT` (`L179-L182`, `L195-L198`)**: correto proteger por `[ -z "${ARK_ROOT:-}" ]`, porém `network.$iface.password` não é apagada quando falha validação.
- **Confronto com upstream:**
  - OpenWrt `ppp.sh` (`openwrt-24.10` e `openwrt-25.12`): `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh` (`L71-L174`: `keepalive`, `keepalive_adaptive`, `holdoff`, `ipv6=auto` -> `AUTOIPV6=1`; `L208-L243`: `ac`, `service`, `host_uniq`, `mtu` default `1492`).
  - OpenWrt `ppp6-up`: `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp6-up` (`L19-L36`: `AUTOIPV6` cria interface dinâmica `${PPP_IPPARAM}_6` via `ubus call network add_dynamic`).
  - RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): exige MTU >= 1508 na interface Ethernet/VLAN subjacente para MRU/MTU PPPoE = 1500 (`PPP-Max-Payload` `0x0120`), corretamente validado por `ark_ensure_phys_device_mtu "$wan_phys_dev" 1508`.
- **Sugestão (`L3-P0-201`, `L3-P1-202`):**
  - Problema 1 (`L3-P0-201`): validar inputs **antes** de mutar UCI e só setar `peerdns=0` quando `dns` não estiver vazio (ou quando DNS Turbo/AdGuard/DoH estiver explicitamente gerenciando `noresolv=1`), além de usar `ipv6=1` (em vez de `ipv6=auto`) quando `network.wan6` já existe para evitar duplo `odhcp6c`.
  - Antes (`network.sh:L66-L86`, `L106-L115`, `L202-L206`):
    ```sh
    uci -q set "network.$iface=interface"
    uci -q set "network.$iface.proto=$proto"
    uci -q delete "network.$iface.macaddr"
    ...
    if [ "$proto" = pppoe ]; then
        [ -n "$username" ] || { echo 'Usuario PPPoE obrigatorio' >&2; return 2; }
    ...
        elif [ -z "$cur_v6" ]; then
            if [ "$iface" = "wan" ]; then
                uci -q set "network.$iface.ipv6=auto"
    ...
    uci -q set "network.$iface.peerdns=0"
    uci -q delete "network.$iface.dns"
    if [ -n "$dns" ]; then
        for server in $dns; do valid_ip "$server" || { echo "DNS WAN invalido: $server" >&2; return 2; }; uci -q add_list "network.$iface.dns=$server"; done
    fi
    ```
  - Depois:
    ```sh
    case "$proto" in
        pppoe) [ -n "$username" ] || { echo 'Usuario PPPoE obrigatorio' >&2; return 2; } ;;
        static)
            valid_ipv4 "$ipaddr" && valid_ipv4 "$netmask" || { echo 'IPv4 estatico invalido' >&2; return 2; }
            [ -z "$gateway" ] || valid_ipv4 "$gateway" || { echo 'Gateway invalido' >&2; return 2; }
            ;;
        dhcp) ;;
        *) echo 'Protocolo WAN invalido' >&2; return 2 ;;
    esac
    if [ -n "$dns" ]; then
        for server in $dns; do valid_ip "$server" || { echo "DNS WAN invalido: $server" >&2; return 2; }; done
    fi
    # Só agora aplicar mutações UCI...
    # Para IPv6 em PPPoE: evitar duplo odhcp6c se wan6 estático existe
    if [ "$ipv6_mode_cfg" = "ipv4_only" ]; then
        uci -q set "network.$iface.ipv6=0"
    elif [ -z "$cur_v6" ]; then
        if [ "$iface" = "wan" ]; then
            if [ "$(uci -q get network.wan6 2>/dev/null)" = "interface" ]; then
                uci -q set "network.$iface.ipv6=1"
            else
                uci -q set "network.$iface.ipv6=auto"
            fi
        else
            uci -q set "network.$iface.ipv6=0"
        fi
    fi
    # peerdns: só suprimir DNS do ISP se usuário informou DNS estático ou dnsmasq usa noresolv=1
    uci -q delete "network.$iface.dns"
    if [ -n "$dns" ]; then
        uci -q set "network.$iface.peerdns=0"
        for server in $dns; do uci -q add_list "network.$iface.dns=$server"; done
    elif [ "$(uci -q get dhcp.@dnsmasq[0].noresolv 2>/dev/null || echo 0)" = "1" ]; then
        uci -q set "network.$iface.peerdns=0"
    else
        uci -q delete "network.$iface.peerdns"
    fi
    ```
  - Problema 2 (`L3-P2-201`): usar `uci -q set "network.$iface.holdoff=5"` (nativo em `ppp.sh` desde OpenWrt 19.07+) em vez de injetar `holdoff 5` em `pppd_options`.
  - Impacto: impede corrupção de configuração em erros parciais, elimina corrida de duplo `odhcp6c` (`wan6` + `wan_6`), e preserva DNS do ISP quando o usuário não fixou DNS manual.

### `apply_wan_modem_access()` (`root/usr/lib/ark/modules/network.sh:L222-L267`) — Nota: C
- **O que faz e papel arquitetural:** Cria/remove a interface auxiliar `${iface}_modem` (static `/24` na porta física WAN) para acesso à WebUI da ONU/Modem em modo bridge quando WAN está em PPPoE, e a associa à zona WAN do firewall.
- **Contrato / forma correta de chamar:** `apply_wan_modem_access <iface> <proto> <modem_ip> <effective_dev>`. Não faz `uci commit`. Retorna `0` ou `2` se a faixa `/24` colidir com `network.lan.ipaddr`.
- **Chamadores reais e ordem:**
  - `network.sh:L1099` (`wan-save`): passa `"$iface" "$proto" "$modem_ip" "$effective_dev"`.
  - `ezsetup.sh:L1668`, `L1698`, `L1717`: ordem e tipos corretos.
- **Auditoria de engenharia:**
  1. **BUG REAL em `L256` (`sysctl net.ipv6.conf.${effective_dev}.disable_ipv6=1`)**: quando a WAN está em PPPoE **sem VLAN** (`effective_dev=wan` ou `eth1`) e o usuário ativa o acesso à ONU (`modem_ip`), `L256` desativa IPv6 no kernel na porta física (`net.ipv6.conf.wan.disable_ipv6=1`) **sem checar `ARK_ROOT`** e **sem nunca reabilitar** quando `modem_ip` é removido (`else` em `L260-L266`). Pior: em conexões PPPoE sobre VLAN ou quando a ONU/operadora usa IPv6 na porta subjacente ou quando se alterna `modem_ip` on/off, `disable_ipv6=1` fica preso no kernel (e no `L248-L249`, grava `device` e `ifname` ao mesmo tempo — no OpenWrt 21.02+/24.10 `netifd` usa `device` e ignora `ifname` ou emite warning legado).
  2. **Colisão potencial de IP com outro host na sub-rede da ONU (`L240-L244`)**: assume sempre `/24` e `.254` (ou `.253`), o que é pragmático, mas **não valida `valid_ipv4 "$modem_ip"`** dentro da própria função (depende do chamador; `ezsetup.sh` pode passar valor não higienizado se salvo em rascunho).
  3. **Executa `sysctl` mesmo em sandbox `ARK_ROOT` (`L256`)**: falta guarda `[ -z "${ARK_ROOT:-}" ]`, afetando o host ou falhando silenciosamente em testes.
- **Confronto com upstream:** `netifd` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/device.c` L41 e `system-linux.c` L2398): `option ipv6 '0'` em `config interface` (já definido em `L255`) já impede `netifd` de habilitar IPv6 na interface `wan_modem`, mas **desabilitar `disable_ipv6=1` diretamente no `device` físico via `sysctl`** afeta qualquer outra interface que compartilhe o mesmo netdev físico (ex.: `wan6` via DHCP/RA ou interfaces VLAN/parent).
- **Sugestão (`L3-P0-202`):**
  - Problema: `sysctl -w net.ipv6.conf.${effective_dev}.disable_ipv6=1` em `L256` roda sem guarda `ARK_ROOT`, desliga IPv6 no netdev físico compartilhado e nunca reverte no ramo `else`.
  - Antes (`network.sh:L248-L256`):
    ```sh
    uci -q set "network.${iface}_modem.device=$effective_dev"
    uci -q set "network.${iface}_modem.ifname=$effective_dev"
    ...
    uci -q set "network.${iface}_modem.ipv6=0"
    [ -n "$effective_dev" ] && sysctl -q -w "net.ipv6.conf.${effective_dev}.disable_ipv6=1" 2>/dev/null || true
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && ark_board_uses_legacy_ifname; then
        uci -q delete "network.${iface}_modem.device"
    else
        uci -q set "network.${iface}_modem.device=$effective_dev"
    fi
    uci -q set "network.${iface}_modem.ifname=$effective_dev"
    ...
    uci -q set "network.${iface}_modem.ipv6=0"
    # Não aplicar disable_ipv6=1 no sysctl do netdev físico compartilhado:
    # option ipv6 '0' + delegate '0' na interface _modem já impedem endereçamento IPv6 nesta interface sem quebrar IPv6 da WAN/VLAN pai.
    ```
  - Impacto: evita derrubar IPv6 na interface física subjacente e respeita isolamento `ARK_ROOT`.

### `ark_cleanup_wan_vlan_device()` (`root/usr/lib/ark/modules/network.sh:L271-L329`) — Nota: A
- **O que faz e papel arquitetural:** Remove de forma segura seções `config device` do tipo `8021q` órfãs quando uma WAN muda de VLAN ou volta para porta física/LAN em arquiteturas DSA/Ethernet modernas, exportando `ARK_CLEANED_VLAN_DEV` para o chamador remover o link do kernel.
- **Contrato / forma correta de chamar:** `ark_cleanup_wan_vlan_device <iface> <old_vlan_dev> <new_effective_dev> <prev_created> <prev_ark_vlan> <prev_phys_raw>`. Exige `common.sh` (`is_swconfig`, `bridge_has_port`). Mutação UCI apenas (sem commit).
- **Chamadores reais e ordem:** `network.sh:L769` (ramo `wan-save` `mode=lan`) e `network.sh:L1160` (ramo `wan-save` após troca de VLAN/porta). Ordem e tipos corretos.
- **Auditoria de engenharia:** POSIX `ash` limpo (`local` em todas as variáveis internas, loop `while [ "$pass" -lt 8 ]` com limite anti-loop infinito, verificação de uso por outras interfaces e bridges antes de apagar, respeito a `ark_managed=1` e `ark_owner`). Única ressalva menor: `L283`, `L292`, `L302` executam `uci -q show network | grep ...` repetidamente em subshells (até 10 forks por chamada), mas fora de fast-path.
- **Confronto com upstream:** Compatível com `netifd` `vlandev.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/vlandev.c`, `type '8021q'`, `name`, `ifname`, `vid`).
- **Sugestão:** (Nota A — sem achado bloqueante; opcionalmente coletar seções `device` em variável uma vez por passagem para reduzir forks.)

### `bind_uhttpd_to_lan_ip()` (`root/usr/lib/ark/modules/network.sh:L331-L334`) — Nota: B
- **O que faz e papel arquitetural:** Wrapper fino que delega para `configure_uhttpd_listeners()` (`common.sh:L3080-L3089`) ao alterar o IP da LAN.
- **Contrato / forma correta de chamar:** Chamada como `bind_uhttpd_to_lan_ip "$router_ip"` em `network.sh:L1313`, porém **ignora completamente `$1`** e sempre vincula `0.0.0.0:80/443` e `[::]:80/443` com `rfc1918_filter=0`.
- **Chamadores reais e ordem:** `network.sh:L1313` (`lan-save`). O chamador passa `$router_ip`, mas a função não usa `$1`.
- **Auditoria de engenharia:** **Problema de segurança herdado da delegação (`common.sh:L3087`)**: `configure_uhttpd_listeners()` força `uhttpd.main.rfc1918_filter=0`, desabilitando a proteção nativa anti-DNS-rebinding do `uhttpd` sempre que o usuário salva a LAN. Além disso, o nome `bind_uhttpd_to_lan_ip` é enganoso — ele não faz bind no IP da LAN, faz bind wildcard (`0.0.0.0`/`[::]`).
- **Confronto com upstream:** `uhttpd.config` stock do OpenWrt (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config` L22-L25) habilita `option rfc1918_filter 1` especificamente como contramedida contra DNS rebinding; desabilitá-lo só é necessário em acesso via VPN/CGNAT quando acessado por IP público, não em toda alteração de LAN.
- **Sugestão (`L3-P2-202`):**
  - Problema: nome enganoso (ignora `$1`) e desabilitação silenciosa de `rfc1918_filter` sem preservar preferência anterior.
  - Antes (`network.sh:L331-L334` + `common.sh:L3087`):
    ```sh
    bind_uhttpd_to_lan_ip() {
        configure_uhttpd_listeners
        return 0
    }
    ```
  - Depois: manter `listen_http`/`listen_https` em `0.0.0.0`/`[::]` apenas se ainda não configurados (preservando `rfc1918_filter` do usuário ou documentando o motivo), e propagar retorno real de `configure_uhttpd_listeners` em vez de forçar `return 0` (que torna o `|| { echo ...; exit 3; }` em `network.sh:L1313` código morto!).
  - Impacto: restaura checagem de erro em `lan-save:L1313` e preserva defesa anti-DNS-rebinding.

### `mwan3_toggle()` (`root/usr/lib/ark/modules/network.sh:L336-L373`) — Nota: C
- **O que faz e papel arquitetural:** Liga ou desliga o serviço `mwan3`, respeitando pausa quando Speedify está conectado e exigindo >= 2 WANs ativas para ligar.
- **Contrato / forma correta de chamar:** `mwan3_toggle <1|on|true|enabled|0|off|false|disabled>`. Exige `common.sh` (`active_wan_networks`, `ark_clear_feature_user_disabled`, `is_fw4`) e `network_ipv6_mwan.sh` (`ensure_mwan3_ark_config`). Saída stdout: `1`, `0` ou `paused`. Exit codes: `0`, `2` (arg inválido), `3` (não instalado), `4` (< 2 WANs).
- **Chamadores reais e ordem:** `network.sh:L1585` (`mwan3-toggle` <- `src/modules/network.js:L315`). Argumento `1`/`0` correto.
- **Auditoria de engenharia:**
  1. **Violação do guardrail `AL-ARK-021` (assimetria de `user_disabled`) (`L362-L371`)**: ao **ativar** (`desired=1`), grava corretamente `ark_clear_feature_user_disabled mwan3` antes de subir o daemon (`L362`). Porém ao **desativar** (`desired=0`, `L365-L370`), **não grava `equipe_dashboard.mwan3.user_disabled=1` nem `enabled=0`**! Resultado: no próximo `wan-save`, `ensure_mwan3_ark_config()` (`network_ipv6_mwan.sh:L2035`) ou `mwan3_sync_lifecycle()` (`L2396-L2397`) reativa e reinicia `/etc/init.d/mwan3` contra a vontade explícita do usuário!
  2. **Variável `desired` sem `local` (`L337-L338`)**: vaza para o escopo global; `proto` e `dev` são declaradas `local` mas nunca usadas (`SC2034`).
  3. **Incompatibilidade `ARK_ROOT` (`L339`, `L347`, `L363-L370`)**: testa `[ ! -x /etc/init.d/mwan3 ]` e invoca `/etc/init.d/mwan3` e `/sbin/fw4` sem checar `${ARK_ROOT:-}`.
  4. **Contagem de WANs via `active_wan_networks` (`L353`) diverge de `ensure_mwan3_ark_config` (`network_ipv6_mwan.sh:L2009-L2017`)**: `active_wan_networks()` (`common.sh:L2724-L2730`) **não filtra `auto=0` nem `disabled=1` nem `device` vazio**! Se `wan` estiver com `auto=0` (modo `all_lan`) e `wan2` ativa, `mwan3_toggle 1` conta 2 WANs e chama `ensure_mwan3_ark_config()`, que conta apenas 1 WAN e **desativa** o `mwan3`, mas `mwan3_toggle` em seguida roda `/etc/init.d/mwan3 enable && restart` (`L363-L364`) com config de 1 WAN!
- **Confronto com upstream:** `mwan3` init script (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3`, L29-L48) exige interfaces `enabled=1` e rotas separadas por métrica; rodar `mwan3` com apenas 1 WAN ativa causa overhead de marcação `iptables`/`mangle` e blackhole/unreachable se o único tracker falhar. Guardrail interno `AL-ARK-021` (`.agents/rules/00-aprendizados-ativos.md`) exige sincronia de `user_disabled`.
- **Sugestão (`L3-P0-203`):**
  - Problema: desativar `mwan3` pelo card não persiste `user_disabled=1`, permitindo religamento automático; e `active_wan_networks` conta WANs `auto=0`.
  - Antes (`network.sh:L337-L371`):
    ```sh
    local wan_count ifc proto dev
    ...
    else
        /etc/init.d/mwan3 stop >/dev/null 2>&1
        /etc/init.d/mwan3 disable >/dev/null 2>&1
        if is_fw4; then
            /sbin/fw4 reload >/dev/null 2>&1 || true
        fi
    fi
    ```
  - Depois:
    ```sh
    local desired wan_count ifc auto dev
    ...
    if [ "$desired" = 1 ]; then
        wan_count=0
        for ifc in $(active_wan_networks); do
            auto="$(uci -q get "network.$ifc.auto" || echo 1)"
            dev="$(uci -q get "network.$ifc.device" || uci -q get "network.$ifc.ifname" || true)"
            [ "$auto" != "0" ] && [ -n "$dev" ] && wan_count=$((wan_count + 1))
        done
        ...
    else
        uci -q set equipe_dashboard.mwan3=feature
        uci -q set equipe_dashboard.mwan3.user_disabled=1
        uci -q set equipe_dashboard.mwan3.enabled=0
        uci -q commit equipe_dashboard 2>/dev/null || true
        /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
        /etc/init.d/mwan3 disable >/dev/null 2>&1 || true
        if is_fw4 && [ -z "${ARK_ROOT:-}" ]; then
            /sbin/fw4 reload >/dev/null 2>&1 || true
        fi
    fi
    ```
  - Impacto: respeita `AL-ARK-021`, evita reativação indesejada por `mwan3_sync_lifecycle()`/`ensure_mwan3_ark_config()` e elimina contradição na contagem de WANs em modo `all_lan`.

### `mwan_status_fast()` (`root/usr/lib/ark/modules/network.sh:L375-L447`) — Nota: B
- **O que faz e papel arquitetural:** Fast-path de leitura de status do `mwan3` lendo diretamente os arquivos de estado do `mwan3track` em `/var/run/mwan3track/<iface>/` com cache JSON atômico de 3s.
- **Contrato / forma correta de chamar:** `mwan_status_fast` (sem argumentos). Usa `${ARK_ROOT}/tmp/ark-mwan-cache.{json,ts}` (também servido pelo fast-path de `equipe-dashboard-control:L197`). Emite JSON em stdout.
- **Chamadores reais e ordem:** `network.sh:L522` (`mwan-status-fast|mwan-status` <- `src/modules/lifecycle.js:L249`).
- **Auditoria de engenharia:**
  1. **Escrita atômica exemplar** (`"$mwan_cache.$$.tmp"` + `mv -f`), mas **sem `json_escape`** em `$iface`, `$status`, `$tip` e `$tstatus` (`L433`, `L438-L439`). Se `$status` ou `$tstatus` contiver nova linha ou caractere inesperado (ex.: truncamento de arquivo durante escrita não-atômica do `mwan3track`), gera JSON inválido.
  2. **Bugs de precisão semântica**:
     - `L404`: `enabled=true` é **hardcoded** — ignora `uci get mwan3.$iface.enabled`! Mesmo uma interface desabilitada no UCI sai `"enabled":true`.
     - `L415`: `pgrep -f "mwan3track $iface"` faz match por substring: `mwan3track wan` **casa positivamente com `mwan3track wan2`**, reportando `running=true` para `wan` mesmo quando só `wan2` está rodando!
     - `L425-L430`: `cat` em subshell para cada arquivo (`STATUS`, `SCORE`, `LOST`, `TURN`, `TRACK_*`, `LATENCY_*`, `LOSS_*`) — ~25 forks no fast-path por miss de cache (a cada 3s no polling da UI); usar `read -r var < file` elimina ~85% dos forks.
     - `L441`: `"connected":{"ipv4":[],"ipv6":[]},"policies":{"ipv4":{},"ipv6":{}}` retorna sempre vazio (stub deliberado para manter compatibilidade de schema com `ubus call mwan3 status`).
  3. **Ignora `ARK_ROOT` em `mwan_track_dir="/var/run/mwan3track"` (`L391`)**.
- **Confronto com upstream:** `mwan3track` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/usr/sbin/mwan3track` L111, L128, L195-L198, L393-L396) escreve exatamente `STATUS`, `SCORE`, `LOST`, `TURN`, `TRACK_<ip>`, `LATENCY_<ip>`, `LOSS_<ip>` em `/var/run/mwan3track/$INTERFACE/`, e `mwan3.init` (`L21`) lança `/usr/sbin/mwan3track $interface`. Note que `LATENCY_` e `LOSS_` **só são escritos quando `check_quality=1`** (`mwan3track:L346-L364`), enquanto `ensure_mwan3_ark_config()` não habilita `check_quality`, então `latency`/`packetloss` ficam sempre `0` (comportamento compatível com fallback `0`).
- **Sugestão (`L3-P1-203`):**
  - Problema: `pgrep -f "mwan3track $iface"` falso-positivo (`wan` casa `wan2`), `enabled` hardcoded `true`, falta de `json_escape` e excesso de `cat` forks no fast-path.
  - Antes (`network.sh:L404-L415`):
    ```sh
    local running=false enabled=true up=false
    [ -f "$idir/STATUS" ] && status="$(cat "$idir/STATUS" 2>/dev/null || echo offline)"
    ...
    pgrep -f "mwan3track $iface" >/dev/null 2>&1 && running=true
    ```
  - Depois:
    ```sh
    local running=false enabled=false up=false
    [ "$(uci -q get "mwan3.$iface.enabled" 2>/dev/null || echo 0)" = "1" ] && enabled=true
    [ -r "$idir/STATUS" ] && read -r status < "$idir/STATUS" || status="offline"
    [ -r "$idir/SCORE" ] && read -r score < "$idir/SCORE" || score=0
    [ -r "$idir/LOST" ] && read -r lost < "$idir/LOST" || lost=0
    [ -r "$idir/TURN" ] && read -r turn < "$idir/TURN" || turn=0
    pgrep -f "mwan3track ${iface}$" >/dev/null 2>&1 && running=true
    ```
    E escapar `$iface`, `$status`, `$tip`, `$tstatus` via `json_escape`.
  - Impacto: elimina falso positivo `wan`/`wan2`, reflete `enabled` real do UCI, reduz ~20 forks a cada 3s no roteador.

### `_ark_lan_status_raw()` (`root/usr/lib/ark/modules/network.sh:L449-L500`) — Nota: B
- **O que faz e papel arquitetural:** Coleta configuração LAN (IP, máscara, range DHCP, DNS option 6, modo/relay/prefixo IPv6, `network_mode`, `uplink_dev`, `igmp_snooping`) e emite JSON.
- **Contrato / forma correta de chamar:** `_ark_lan_status_raw` (sem argumentos). Exige `common.sh`, `validation.sh` (`ipv4_prefix24`, `lan_dhcp_dns_values`, `json_escape`, `ark_ap_uplink_dev`).
- **Chamadores reais e ordem:** `network.sh:L504` e `L511` (`lan_status_fast`).
- **Auditoria de engenharia:**
  1. **Aritmética sem sanitização numérica (`L454-L459`)**: se `dhcp.lan.start` ou `dhcp.lan.limit` contiver valor não numérico (ex.: `100` corrompido ou formato CIDR), `$((start + limit - 1))` aborta o shell `ash` com `arithmetic syntax error`.
  2. **Campos sem `json_escape` (`L481-L482`, `L499`)**: `$prefix`, `$start_host`, `$end_host`, `$start`, `$limit`, `$op_mode`, `$ap_uplink` são interpolados crus no JSON.
  3. **Leitura de `igmp_snooping` inconsistente com OpenWrt 21.02+ DSA (`L496-L498`)**: checa `network.lan.igmp_snooping` (sintaxe legada 19.07 onde a bridge era na seção `interface 'lan'`) e `/sys/class/net/br-lan/bridge/multicast_snooping`, mas **não** checa o `config device` (`name='br-lan'`) que `lan-igmp-toggle` e `lan-save` escrevem (em sandbox `ARK_ROOT` ou antes de reload, pode divergir); além disso, usa `/sys/class/net/br-lan/...` sem `${ARK_ROOT}` e assume bridge fixa `br-lan`.
  4. **Detecção de `prefix_delegated` (`L479`)**: `ip -6 route show | grep -E 'proto (kernel|ra|static)' | grep -E '^[23]'` mistura rotas de link WAN com prefixos delegados; preferível consultar `ubus call network.interface.wan6 status` (`ipv6-prefix`) ou `ip -6 route show dev br-lan`.
- **Confronto com upstream:** `netifd/bridge.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/bridge.c` L57) define `igmp_snooping` na seção `config device` (`type bridge`, `name br-lan`) em OpenWrt 21.02+.
- **Sugestão (`L3-P2-203`):** sanitizar `start`/`limit` via `case "$start" in ''|*[!0-9]*) start=100 ;; esac` antes da aritmética, aplicar `json_escape` em `$op_mode` e `$ap_uplink`, e consultar `config device` `br-lan` para `igmp_snooping`.
  - Antes (`network.sh:L454-L459`):
    ```sh
    start="$(uci -q get dhcp.lan.start || printf 100)"
    limit="$(uci -q get dhcp.lan.limit || printf 150)"
    end_host=$((start + limit - 1))
    ```
  - Depois:
    ```sh
    start="$(uci -q get dhcp.lan.start || printf 100)"
    limit="$(uci -q get dhcp.lan.limit || printf 150)"
    case "$start" in ''|*[!0-9]*) start=100 ;; esac
    case "$limit" in ''|*[!0-9]*) limit=150 ;; esac
    end_host=$((start + limit - 1))
    ```
  - Impacto: evita crash de `ash` com UCI malformado e garante JSON sempre válido.

### `lan_status_fast()` (`root/usr/lib/ark/modules/network.sh:L502-L516`) — Nota: A
- **O que faz e papel arquitetural:** Gera e persiste atomicamente o cache `/tmp/ark-lan-cache.{json,ts}` (usado pelo fast-path de 30s em `equipe-dashboard-control:L198-L204`) e imprime o JSON.
- **Contrato / forma correta de chamar:** `lan_status_fast` (sem argumentos). Respeita `ARK_ROOT` (faz bypass do `/tmp` do host em sandbox).
- **Chamadores reais e ordem:** `network.sh:L1190` (`lan-status` <- `src/modules/lifecycle.js:L277`).
- **Auditoria de engenharia:** POSIX `ash` limpo, escrita atômica `$$.tmp` + `mv -f`, respeita `ARK_ROOT`. Nota menor: se `_ark_lan_status_raw` falhar, sobrescreve o cache com arquivo vazio (`cat` não falha); adicionar `if _ark_lan_status_raw > "$lan_cache.$$.tmp" && [ -s "$lan_cache.$$.tmp" ]; then mv ...` torna-o à prova de falha parcial.
- **Confronto com upstream:** N/A (cache interno ARK).
- **Sugestão:** (Nota A — melhoria menor de robustez no `mv` apenas se `tmp` não vazio.)

### `handle_network()` (`root/usr/lib/ark/modules/network.sh:L518-L2814`) — Nota: C (dispatcher; detalhado por ramo abaixo)
- **O que faz e papel arquitetural:** Dispatcher monolítico de 2.297 linhas para todas as ações de rede (`wan-*`, `lan-*`, `mwan*`, `autowan-*`, `system-network-mode-*`, `pppoe-*`, `ping-target-*`, `ipv6-*`, `sync-ipv6-firewall`, `ensure_mwan3_ark_config`).
- **Contrato / forma correta de chamar:** `handle_network <action> [args...]`. Chamado por `equipe-dashboard-control:L296` (sob `ark_mutation.lock` para ações de escrita; sem lock para ações em `ark_is_readonly_action`) e por `ezsetup.sh:L300,L303`. **Defeito arquitetural grave**: a maioria dos ramos usa `exit 0/2/3` em vez de `return`, **matando o processo chamador** se `handle_network` for chamada in-process (ex.: `ezsetup.sh:L300` chama `handle_network autowan-toggle 1` — hoje só não mata o `ezsetup` porque `autowan-toggle` não dá `exit`, mas `wan-save`, `lan-save`, `mwan`, `mwan-rule-add`, `mwan-rule-delete`, `mwan-rule-toggle`, `autowan-policy-set`, `autowan-can-convert`, `autowan-wan-to-lan`, `wan-probe-mtu`, `wan-optimize-status`, `wan-optimize-set`, `pppoe-profile-save`, `pppoe-profile-delete` e `ipv6-disable-full` chamam `exit` diretamente). Além disso, **centenas de variáveis temporárias nos ramos não são declaradas `local`** (apenas 18 variáveis estão no `local` de `L519`), vazando para o ambiente global. E o `case "$1"` não possui ramo default `*` (retorna `0` silenciosamente para ação desconhecida, ex.: `equipe-dashboard-control wan-foo` retorna exit 0 sem erro!).
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L296` e `root/usr/lib/ark/modules/ezsetup.sh:L300,L303`.
- **Confronto com upstream:** POSIX Shell Command Language (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html` §2.9.5 Function Definition Command / `return` vs `exit`): `exit` dentro de uma função encerra o shell inteiro (inclusive chamadores via `.` / in-process), enquanto `return` encerra apenas a função preservando o chamador; um `case` sem ramo default `*)` termina com status `0` quando nenhum padrão casa.
- **Auditoria de engenharia / Sugestão geral (`L3-P1-204`):** adicionar ramo `*) echo "Acao de rede desconhecida: $1" >&2; return 2 ;;`, trocar `exit N` por `return N` em todos os ramos (deixando `equipe-dashboard-control` sair com `$?`), e extrair os grandes blocos (`wan-save`, `wan-optimize-set`, `autowan-toggle`, `autowan-wan-to-lan`) em funções dedicadas com `local`.
  - Antes (`network.sh:L2813`):
    ```sh
    	esac
    }
    ```
  - Depois:
    ```sh
    	*)
    		echo "Acao de rede desconhecida: $1" >&2
    		return 2
    		;;
    	esac
    }
    ```
  - Impacto: evita sucesso falso (`exit 0`) em comandos inválidos e previne terminação abrupta de chamadores in-process.

---

#### `handle_network` › `mwan-status-fast|mwan-status` (`network.sh:L521-L523`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `mwan_status_fast`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan-status-fast` (read-only; cache de 3s em `equipe-dashboard-control:L197`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L249`.
- **Auditoria de engenharia:** Wrapper limpo de 1 linha. Eventuais melhorias residem em `mwan_status_fast()`.
- **Confronto com upstream:** N/A (despacho interno).

#### `handle_network` › `wan-save` (`network.sh:L524-L1188`) — Nota: C
- **O que faz e papel arquitetural:** Bloco de 665 linhas que gerencia todo o ciclo de vida das interfaces WAN (`mode=wan`, `mode=lan`, `mode=all_lan`), remapeamento de portas físicas (`swconfig` e DSA), VLAN 802.1Q, métricas exclusivas, IPv6/delegate, protocolo (`apply_wan_proto`), acesso ONU (`apply_wan_modem_access`), sincronismo de SQM/plano, firewall, mwan3 e Starlink.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control wan-save iface=<wan|wanN> [mode=wan|lan|all_lan] [device=...] [proto=dhcp|pppoe|static] [metric=1..255] [ipv6=0|1] [delegate=0|1] [vlan=0..4094] [username=...] [password=...] [ipaddr=...] [netmask=...] [gateway=...] [dns=...] [macaddr=...] [modem_ip=...] [host_uniq=...] [ac=...] [service=...] [plan_dl=...] [plan_ul=...] [margin_mode=...]`. Executa sob `ark_mutation.lock`.
- **Chamadores reais e ordem:**
  - `src/modules/network.js:L2327` (`iface=wan mode=all_lan`) e `L2388` (todos os campos `key=value`).
  - `src/modules/render.js:L351` (restaurar WAN física como WAN1).
  - `root/usr/sbin/ark-autowan-daemon:L282,L312,L361,L391` (`wan-save iface=... device=... mode=wan proto=dhcp` e `mode=lan`).
  - **Descasamento de argumentos/efeito colateral detectado em `render.js:L351`:** ao restaurar WAN1, `render.js` envia `wan-save iface=wan mode=wan device=... proto=...` **sem `dns=` e sem `macaddr=` e sem `modem_ip=`**, o que faz `apply_wan_proto` apagar `macaddr` e `dns` e `apply_wan_modem_access` apagar `wan_modem` existentes! (Verificado em `render.js:L351-L359`.)
- **Auditoria de engenharia:**
  1. **Validação de conflito de métrica (`L1047-L1056`) ocorre DEPOIS de mutar `swconfig`/bridge/VLAN/UCI (`L842-L1039`)**: se houver conflito de métrica (ex.: `wan2` com métrica `10` igual à `wan`), o código **já removeu a porta física de `br-lan` (`brctl delif`/`ip link set nomaster` em `L875`) e já aplicou `swconfig set apply` no hardware (`L903`)**, e então dá `exit 2` sem `uci revert` e deixando o hardware em estado partido (porta desconectada da LAN e sem WAN configurada)!
  2. **Opções UCI inexistentes no `netifd` gravadas em `L1059`, `L1063-L1067`**:
     - `network.$iface.ip6metric=$metric` (`L1059`): **`ip6metric` NÃO existe no `netifd`**! No código fonte do `netifd` (`interface.c:L65-L95` e `interface-ip.c:L334`), existe apenas `option metric` (compartilhada entre IPv4 e IPv6 na mesma seção de interface; para rotas IPv6 em `wan6`, a métrica precisa ser definida em `network.wan6.metric`).
     - `network.$iface.accept_ra=0` e `network.$iface.send_rs=0` (`L1066-L1067`): **`accept_ra` e `send_rs` NÃO são atributos reconhecidos por `netifd` `interface.c` nem `device.c`**! São opções silenciosamente ignoradas pelo `netifd`.
  3. **Restauração cega de `wan_mgmt.auto='1'` em `L1004`**: ao sair de `all_lan` (`wan1_was_disabled=1`), `wan`, `wan6` e `wan_modem` restauram `saved_wan*_auto` (correto!), mas `wan_mgmt` restaura `1` hardcoded (não salvou `saved_wan_mgmt_auto` em `L665-L666`).
  4. **Injeção/parsing em `L569` (`dns`)**: `tr ',;\t' '  '` traduz 3 caracteres (`\t` incluído) para apenas 2 espaços (em GNU/BSD `tr`, `\t` repete o último char, mas em BusyBox `tr` com comprimentos diferentes pode ter comportamento não-portável; usar `'   '`). Além disso, `L572` valida apenas `valid_ipv4` para DNS da WAN, enquanto `apply_wan_proto:L205` aceita `valid_ip` (IPv4 ou IPv6) — impedindo DNS IPv6 via `wan-save`.
  5. **Chamadas de sistema fora do guard `ARK_ROOT`**: `L713` (`ifdown wan`), `L719-L720`, `L788`, `L798-L801`, `L1164`, `L1175`, `L1185-L1186` executam `/etc/init.d/network reload`, `/etc/init.d/firewall reload` e `mwan3_sync_lifecycle &` sem checar `[ -z "${ARK_ROOT:-}" ]`, e `L780`/`L1155` testam `[ -f /etc/config/mwan3 ]` sem `${ARK_ROOT}`.
  6. **Permissão do arquivo `/etc/config/network` com senha PPPoE**: `pppoe-profile-save` faz `chmod 600 /etc/config/network` (`L2600`), mas `wan-save` ao salvar `password` PPPoE em `network.$iface.password` não assegura `chmod 600 /etc/config/network`.
  7. **Concorrência**: `L1177`/`L1182`/`L1183`/`L1185` disparam jobs em background (`sqm restart &`, `system-hardware-auto-tune &`, `mwan3_sync_lifecycle &`) após `handle_network` terminar e liberar `ark_mutation.lock`; `system-hardware-auto-tune` adquire o lock novamente, mas `mwan3_sync_lifecycle` roda sem lock podendo colidir com um segundo `wan-save` imediato.
- **Confronto com upstream:**
  - `netifd/interface.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/interface.c` L65-L95) e `netifd/device.c` (`L35-L83`): confirmam ausência de `ip6metric`, `accept_ra` e `send_rs`.
  - `netifd/vlandev.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/vlandev.c` L33-L34, L430): criação de `config device` com `type='8021q'`, `ifname`, `vid`, `name` em `L929-L936` está 100% aderente ao upstream.
  - `sqm-scripts` (`https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh` L418): `overhead` 34/44/18 e `tcMPU=64` em `L1113-L1136` são válidos, embora `L1121` grave também `option mpu=64` (opção ignorada pelo `sqm-scripts`, que lê apenas `tcMPU` -> `STAB_MPU`; inofensivo).
- **Sugestão (`L3-P0-204`, `L3-P1-205`):**
  - Problema 1 (`L3-P0-204`): mover a validação de métrica duplicada (`L1041-L1056`) e a validação de protocolo (`proto`/`username`/`ipaddr`/`netmask`/`gateway`) para **antes** de `ez_backup` e de qualquer mutação em `swconfig`/`br-lan`/UCI (`L842`).
  - Antes (`network.sh:L842-L1056`): remove porta de `br-lan` (`L875`) e aplica `swconfig set apply` (`L903`), só depois checa conflito de métrica (`L1052-L1055`) e dá `exit 2`.
  - Depois:
    ```sh
    # Antes de L842 (qualquer mutacao em bridge/swconfig/UCI):
    idx="$(printf '%s' "$iface" | sed 's/[^0-9]//g')"
    [ -n "$idx" ] || idx=1
    default_metric=$((idx * 10))
    [ -n "$metric" ] || metric="$default_metric"
    for other_wan in $(uci -q show network 2>/dev/null | grep -E '^network\.wan[0-9]*=interface' | cut -d. -f2 | cut -d= -f1); do
        [ "$other_wan" != "$iface" ] && [ "$other_wan" != "wan6" ] || continue
        other_proto="$(uci -q get "network.$other_wan.proto")"
        [ -n "$other_proto" ] && [ "$other_proto" != "none" ] || continue
        other_m="$(uci -q get "network.$other_wan.metric")"
        if [ -n "$other_m" ] && [ "$other_m" -eq "$metric" ] 2>/dev/null; then
            echo "Conflito de prioridade: A interface $other_wan ja utiliza a metrica $metric." >&2
            return 2
        fi
    done
    ```
  - Problema 2 (`L3-P2-204`): remover `ip6metric`, `accept_ra`, `send_rs` inexistentes no `netifd` (em vez disso, propagar `metric` para `network.${iface}6.metric` se existir, e controlar IPv6 via `network.$iface.ipv6`), e salvar `saved_wan_mgmt_auto` em `L666`.
  - Impacto: evita deixar switch/bridge em estado quebrado após erro de validação de métrica e elimina opções UCI fantasmas.

#### `handle_network` › `lan-status` (`network.sh:L1189-L1191`) — Nota: S
- **O que faz e papel arquitetural:** Delega para `lan_status_fast`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control lan-status` (read-only; cache de 30s no dispatcher `equipe-dashboard-control:L198-L204`).
- **Chamadores reais e ordem:** `src/modules/lifecycle.js:L277`.
- **Auditoria de engenharia:** Limpo, 1 linha.
- **Confronto com upstream:** N/A.

#### `handle_network` › `lan-igmp-toggle` (`network.sh:L1192-L1223`) — Nota: C
- **O que faz e papel arquitetural:** Alterna `igmp_snooping` e `multicast_querier` na bridge LAN (UCI + sysfs) e ativa `multicast_to_unicast=1` nos `wifi-iface` quando ligado.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control lan-igmp-toggle [1|true|on|enable|0|false|off|disable]` (se omitido, inverte `network.lan.igmp_snooping`).
- **Chamadores reais e ordem:** `src/modules/network.js:L364`. Ordem e tipos corretos.
- **Auditoria de engenharia:**
  1. **Bugs reais de persistência, sysfs e `wifi-iface` (`L1206-L1220`)**:
     - `L1207`: `uci show network | grep "network.@device\[.*\]\.name='$dev_name'"` falha quando o `config device` tem **nome nomeado** (ex.: `config device 'lan_dev'`) ou quando `network.lan.device` está vazio (OpenWrt 19.07); além disso, **não atualiza `multicast_querier`** no `config device` `br-lan` (`L1208`), apenas no obsoleto `network.lan.multicast_querier` (`L1204`)!
     - `L1212-L1214`: escreve em `/sys/class/net/br-lan/bridge/multicast_snooping` sem `${ARK_ROOT}` e **esquece de escrever em `/sys/class/net/br-lan/bridge/multicast_querier`** (ao contrário de `lan-save:L1292` que escreve nos dois)! Resultado: sem `multicast_querier=1` ativo no kernel (quando não há outro querier na LAN), ativar `multicast_snooping=1` **derruba tráfego multicast/IPTV/mDNS após o timeout de ~260s** porque ninguém envia IGMP Queries!
     - `L1215-L1220`: **violação de preservação de estado + mudança não aplicada**: ao ligar (`val=1`), força `multicast_to_unicast=1` em **todos** os `wifi-iface` (inclusive `extra_mesh_r1`/backhaul mesh 802.11s onde não se aplica), **não salva** o estado anterior (`saved_*`), **nunca reverte** quando `val=0`, e não recarrega `wifi`/`network` (só tem efeito no próximo reboot/reload).
- **Confronto com upstream:**
  - Linux kernel `net/bridge/br_sysfs_br.c` (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/bridge/br_sysfs_br.c` L408-L469): `multicast_snooping` e `multicast_querier` são controles independentes no sysfs.
  - `netifd/bridge.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/bridge.c` L1211-L1215): no UCI, `igmp_snooping` no `config device` seta `cfg->multicast_querier = cfg->igmp_snoop`, mas somente após `network reload`; em runtime via sysfs, precisa escrever em ambos.
- **Sugestão (`L3-P1-206`):**
  - Problema: não aplica `multicast_querier` em runtime no sysfs (risco real de blackout multicast em ~4 min), regex `@device\[.*\]` ignora devices nomeados, e `multicast_to_unicast=1` muta `wireless` sem `saved_*` nem reversão.
  - Antes (`network.sh:L1206-L1220`):
    ```sh
    if [ -n "$dev_name" ]; then
        for s in $(uci show network 2>/dev/null | grep "network.@device\[.*\]\.name='$dev_name'" | cut -d. -f2); do
            uci -q set "network.$s.igmp_snooping=$val"
        done
    fi
    uci commit network 2>/dev/null || true
    if [ -f /sys/class/net/br-lan/bridge/multicast_snooping ]; then
        echo "$val" > /sys/class/net/br-lan/bridge/multicast_snooping 2>/dev/null || true
    fi
    if [ "$val" = "1" ]; then
        for w_sec in $(uci show wireless 2>/dev/null | grep '=wifi-iface' | cut -d. -f2 | cut -d= -f1); do
            uci -q set "wireless.$w_sec.multicast_to_unicast=1"
        done
        uci commit wireless 2>/dev/null || true
    fi
    ```
  - Depois:
    ```sh
    dev_name="${dev_name:-br-lan}"
    for s in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
        if [ "$(uci -q get "network.$s.name" 2>/dev/null)" = "$dev_name" ]; then
            uci -q set "network.$s.igmp_snooping=$val"
            uci -q set "network.$s.multicast_querier=$val"
        fi
    done
    uci commit network 2>/dev/null || true
    if [ -z "${ARK_ROOT:-}" ] && [ -f "/sys/class/net/${dev_name}/bridge/multicast_snooping" ]; then
        echo "$val" > "/sys/class/net/${dev_name}/bridge/multicast_snooping" 2>/dev/null || true
        echo "$val" > "/sys/class/net/${dev_name}/bridge/multicast_querier" 2>/dev/null || true
    fi
    # Preservar saved_m2u por wifi-iface (apenas mode=ap) e restaurar quando val=0
    ```
  - Impacto: garante IGMP Querier funcional imediatamente (sem queda de IPTV/Chromecast/mDNS) e cumpre preservação de estado.

#### `handle_network` › `lan-save` (`network.sh:L1224-L1320`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza endereço IP da LAN (`/24`), faixa DHCP (`start`, `limit`, `leasetime`, `ignore`/`force`), DNS option 6, `igmp_snooping`, reconfigura `uhttpd` e reinicia `dnsmasq`/`network`/`uhttpd` assincronamente (2s de atraso para permitir entrega da resposta JSON antes da troca de IP).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control lan-save [mode=preset192|preset10|manual] [router_ip=...] [start_ip=...] [end_ip=...] [netmask=255.255.255.0] [dns=...] [dhcp_enabled=0|1] [igmp_snooping=0|1]`. Emite JSON `{old_ip, new_ip, url}`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L829`. Todos os campos casam em nome e formato.
- **Auditoria de engenharia:**
  1. **Validação sólida**: checa `valid_lan_dhcp_range`, `validate_dns_list`, colisão com `guest` e `wan/wan2/wan_modem/wan2_modem`, e cria `ez_backup` antes de mutar.
  2. **Bugs moderados**:
     - `L1259`: checa colisão de sub-rede apenas em `wan wan2 wan_modem wan2_modem` — ignora `wan3`, `wan4`, `wan3_modem` e `wan4_modem` (ou qualquer outra interface WAN dinâmica).
     - `L1236`/`L1237`: valores inválidos de `dhcp_enabled`/`igmp_snooping` são silenciosamente ignorados (sem erro), e se `dhcp_enabled` vier omitido (`""`), `L1301-L1307` cai no `else` e **liga o servidor DHCP (`delete dhcp.lan.ignore`, `force=1`) mesmo em modo AP/HUB**!
     - `L1285-L1293`: atualiza `igmp_snooping` no `config device` `br-lan`, mas esquece `multicast_querier` no `config device` (só grava em `network.lan.multicast_querier` e no sysfs sem checar `ARK_ROOT`).
     - `L1318`: dispara `/etc/init.d/dnsmasq restart`, `/etc/init.d/network reload`, `/etc/init.d/uhttpd restart` sem checar `[ -z "${ARK_ROOT:-}" ]`, afetando o host se testado fora de mock.
     - `L1319`: URL gerada hardcoded como `http://%s/...` mesmo se o usuário acessa via HTTPS.
- **Confronto com upstream:** `dnsmasq.init` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` L541, L562-L571, L693): `ignore=1` gera `--no-dhcp-interface`, `force=1` pula detecção de outro servidor DHCP, `start` + `limit` calculam a faixa via `ipcalc`.
- **Sugestão (`L3-P1-207`):**
  - Problema: `dhcp_enabled` omitido reativa DHCP em modo AP/HUB; `L1259` ignora `wan3`/`wan4`; `L1290`/`L1318` não guardam `ARK_ROOT`.
  - Antes (`network.sh:L1301-L1307`):
    ```sh
    if [ "$dhcp_enabled" = "0" ]; then
        uci -q set dhcp.lan.ignore='1'
        uci -q delete dhcp.lan.force
    else
        uci -q delete dhcp.lan.ignore
        uci -q set dhcp.lan.force='1'
    fi
    ```
  - Depois:
    ```sh
    if [ -n "$dhcp_enabled" ]; then
        if [ "$dhcp_enabled" = "0" ]; then
            uci -q set dhcp.lan.ignore='1'
            uci -q delete dhcp.lan.force
        else
            uci -q delete dhcp.lan.ignore
            uci -q set dhcp.lan.force='1'
        fi
    fi
    ```
  - Impacto: evita ativar servidor DHCP rogue em modo AP/HUB caso `dhcp_enabled` não seja enviado.

#### `handle_network` › `mwan` (`network.sh:L1321-L1397`) — Nota: C
- **O que faz e papel arquitetural:** Altera a política global do Multi-WAN (`failover`, `failover_wan2`, `balanced`, `balanced_devices`, `wan1`, `wan2`, `wan3`, `wan4`, `wanN`), atualiza as regras padrão e `safe_*`, reordena e sincroniza o ciclo de vida do `mwan3`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan <modo>`. Emite o modo em stdout.
- **Chamadores reais e ordem:** `src/modules/network.js:L270` e `network.sh:L1735` (`autowan-policy-set`).
- **Auditoria de engenharia:**
  1. **Validação permissiva em `L1358` (`wan[0-9]*`)**: `wan[0-9]*` em glob shell aceita `wan1;rm -rf /` ou `wan1abc` (qualquer string começando com `wan` + dígito)! Embora `uci -q set` receba o argumento entre aspas (sem command injection), grava lixo arbitrário em `equipe_dashboard.mwan.mode` e aponta todas as regras `mwan3.*.use_policy` para uma política inexistente `${2}_only`! Deve validar `wan[1-9]|wan[1-9][0-9]` e confirmar que a interface existe no UCI.
  2. **Duplicação e `mwan3` `enabled` ignorado em `dev_pool1`/`dev_pool2` (`L1366-L1369`)**: quando `device_mode=1`, `ensure_mwan3_ark_config()` já criou `dev_pool1` e `dev_pool2`; definir `enabled=1` em `rule` de `mwan3` é **no-op no `mwan3` upstream** (ver achado `L3-P0-205` abaixo).
  3. **Corrida com `user_disabled`**: chama `mwan3_sync_lifecycle &` que reinicia `mwan3` mesmo se o usuário desativou Multi-WAN (ver `mwan3_sync_lifecycle`).
- **Confronto com upstream:** `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L677-L679, L785-L925): políticas precisam ter <= 15 caracteres e existir em `config policy`.
- **Sugestão (`L3-P2-205`):**
  - Problema: glob `wan[0-9]*` aceita strings arbitrárias e políticas inexistentes.
  - Antes (`network.sh:L1358-L1361`):
    ```sh
    wan[0-9]*)
        policy="${2}_only"
        uci -q set equipe_dashboard.mwan.mode="$2"
        ;;
    ```
  - Depois:
    ```sh
    wan[1-9]|wan[1-9][0-9])
        [ "$(uci -q get "network.$2" 2>/dev/null)" = "interface" ] || { echo "Interface WAN inexistente: $2" >&2; return 2; }
        policy="${2}_only"
        uci -q set "equipe_dashboard.mwan.mode=$2"
        ;;
    ```
  - Impacto: impede apontar todas as regras `mwan3` para política inexistente.

#### `handle_network` › `mwan-rule-add` (`network.sh:L1398-L1463`) — Nota: C
- **O que faz e papel arquitetural:** Cria regra PBR customizada `pbr_<slug>` (ou `_t`/`_u` para TCP+UDP com porta) no `mwan3` usando o helper aninhado `write_mwan_pbr_rule()`, reordena regras e reinicia o `mwan3`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan-rule-add name=<nome> [src_ip=<ip|cidr>] [proto=tcp|udp|both] [port_start=<n>] [port_end=<n>] [policy=<pol>]`. Emite `{"status":"ok","id":"pbr_..."}`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1318-L1325`. Argumentos na ordem/formato esperados.
- **Auditoria de engenharia:**
  1. **Ausência TOTAL de validação backend em `r_ip`, `r_pstart`, `r_pend`, `r_policy`, `r_name` (`L1403-L1436`)**:
     - `r_ip` não passa por `valid_cidr4_or_ipv4`: um IP/CIDR malformado ou com espaços quebra o `iptables-restore` em `mwan3_set_user_rules()` (`mwan3.sh:L987`), derrubando **toda a tabela `mwan3_rules` de todas as regras do roteador**!
     - `r_pstart`/`r_pend` não são validados como inteiros `1..65535`: se `r_pstart` tiver lixo (ex.: `abc`), `port_spec="abc"` quebra `iptables-restore --dports abc`!
     - `r_policy` não é validada contra políticas existentes (`default`, `unreachable`, `blackhole`, ou `config policy` em `mwan3`): política inválida gera `-j mwan3_policy_<lixo>` -> falha fatal no `iptables-restore`!
     - `r_name` não passa por `valid_plain` e é gravada em `description` (sem sanitização de caracteres de controle).
  2. **Colisão silenciosa de ID (`L1413-L1415`)**: `raw_slug` trunca para 8 chars (`cut -c1-8`), então `"Servidor 1"` e `"Servidor 2"` geram o mesmo `sec_base="pbr_servidor"` (8 chars = `servidor` -> `pbr_servidor`, 12 chars + `_t` = 14 chars <= 15 chars, limite do mwan3), **sobrescrevendo silenciosamente a regra anterior**! Pior: se a primeira regra tinha `proto=tcp` (`pbr_servidor`) e a segunda `proto=both` (`pbr_servidor_t`/`_u`), ambas coexistem e depois `mwan-rule-delete` apaga as duas.
  3. **Opção `enabled=1` em `config rule` do `mwan3` (`L1433`)**: não existe no `mwan3` upstream (ver `mwan-rule-toggle` abaixo).
  4. **Comprimento máximo de seção `mwan3`**: `pbr_` (4) + `raw_slug` (max 8) + `_t` (2) = 14 chars <= 15 chars — este detalhe respeita o limite de 15 chars do `mwan3.sh:L846`!
- **Confronto com upstream:** `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L785-L925 e L986-L987): o `mwan3` monta um único bloco `*mangle ... COMMIT` e passa tudo de uma vez para `iptables-restore` (`$IPTR`). Um único argumento inválido em `src_ip`, `dest_port` ou `use_policy` faz o `COMMIT` inteiro falhar, deixando `mwan3_rules` sem atualização ou inconsistente.
- **Sugestão (`L3-P0-206`):**
  - Problema: falta de validação server-side de `src_ip`, `port_start`/`port_end`, `policy` e `name` pode quebrar o `iptables-restore` do `mwan3`, além de colisão de slug de 8 caracteres.
  - Antes (`network.sh:L1403-L1422`):
    ```sh
    case "$key" in
        name) r_name="$value" ;;
        src_ip) r_ip="$value" ;;
        proto) r_proto="$value" ;;
        port_start) r_pstart="$value" ;;
        port_end) r_pend="$value" ;;
        policy) r_policy="$value" ;;
    esac
    ```
  - Depois:
    ```sh
    valid_plain "$r_name" 64 || { echo 'Nome da regra invalido' >&2; return 2; }
    [ -z "$r_ip" ] || valid_cidr4_or_ipv4 "$r_ip" || { echo 'IP/CIDR de origem invalido' >&2; return 2; }
    [ -z "$r_pstart" ] || valid_uint_range "$r_pstart" 1 65535 || { echo 'Porta inicial invalida' >&2; return 2; }
    [ -z "$r_pend" ] || valid_uint_range "$r_pend" 1 65535 || { echo 'Porta final invalida' >&2; return 2; }
    case "$r_policy" in
        default|unreachable|blackhole) ;;
        *) [ "$(uci -q get "mwan3.$r_policy" 2>/dev/null)" = "policy" ] || { echo 'Politica mwan3 invalida' >&2; return 2; } ;;
    esac
    # Evitar colisao mantendo <= 13 chars (com _t/_u <= 15)
    raw_slug="$(printf '%s' "$r_name" | tr -c 'a-zA-Z0-9' '_' | tr 'A-Z' 'a-z' | sed 's/^_*//; s/_*$//' | cut -c1-7)"
    [ -n "$raw_slug" ] || raw_slug="$(date +%s | cut -c5-10)"
    sec_base="pbr_${raw_slug}"
    if [ -n "$(uci -q get "mwan3.$sec_base" 2>/dev/null)$(uci -q get "mwan3.${sec_base}_t" 2>/dev/null)" ]; then
        local _i=2
        while [ -n "$(uci -q get "mwan3.pbr_$(printf '%s' "$raw_slug" | cut -c1-5)_${_i}" 2>/dev/null)$(uci -q get "mwan3.pbr_$(printf '%s' "$raw_slug" | cut -c1-5)_${_i}_t" 2>/dev/null)" ]; do
            _i=$((_i + 1))
        done
        sec_base="pbr_$(printf '%s' "$raw_slug" | cut -c1-5)_${_i}"
    fi
    ```
  - Impacto: impede quebra global do `iptables-restore` do `mwan3` por input inválido e evita sobrescrita silenciosa de regras PBR.

### `write_mwan_pbr_rule()` (`root/usr/lib/ark/modules/network.sh:L1424-L1436`) — Nota: B
- **O que faz e papel arquitetural:** Helper aninhado dentro do ramo `mwan-rule-add` de `handle_network()` que grava os campos UCI de uma seção `mwan3.<sid>=rule` (`description`, `family=ipv4`, `proto`, `use_policy`, `sticky=0`, `enabled=1`, `src_ip`, `dest_port`).
- **Contrato / forma correta de chamar:** `write_mwan_pbr_rule <sid> <proto>` (onde `proto` é `tcp`, `udp` ou `all`). Depende de variáveis dinâmicas do escopo pai (`r_name`, `r_policy`, `r_ip`, `port_spec`) — acoplamento implícito. Não faz `uci commit`.
- **Chamadores reais e ordem:** `network.sh:L1441,L1444,L1447,L1448,L1453,L1454,L1455` (todos dentro de `mwan-rule-add`).
- **Auditoria de engenharia:** POSIX `ash` limpo (`local sid p`), mas (a) **redefinir função dentro de `case` vaza `write_mwan_pbr_rule` para o namespace global** após a primeira invocação (no POSIX sh não existem funções com escopo léxico local); (b) grava `mwan3.$sid.enabled=1` (`L1433`), que é ignorado pelo `mwan3` upstream (`L3-P0-205`); (c) não limpa `src_ip`/`dest_port` residuais caso `sid` esteja sobrescrevendo uma regra anterior de mesmo slug (`L3-P0-206`), fazendo atributos antigos sobreviverem misturados na regra nova!
- **Confronto com upstream:** `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L785-L850): se `proto=all` e `dest_port` residual sobreviveu de uma regra anterior sobrescrita, o `mwan3` gera warning `dest_port will be ignored`.
- **Sugestão:** promover para função top-level `_ark_write_mwan_pbr_rule <sid> <proto> <name> <policy> <src_ip> <port_spec>` recebendo todos os parâmetros explicitamente e executando `uci -q delete "mwan3.$sid.src_ip"` / `dest_port` quando vazios.
  - Antes (`network.sh:L1434-L1435`):
    ```sh
    [ -n "$r_ip" ] && uci -q set "mwan3.$sid.src_ip=$r_ip"
    [ -n "$port_spec" ] && uci -q set "mwan3.$sid.dest_port=$port_spec"
    ```
  - Depois:
    ```sh
    if [ -n "$r_ip" ]; then uci -q set "mwan3.$sid.src_ip=$r_ip"; else uci -q delete "mwan3.$sid.src_ip" 2>/dev/null || true; fi
    if [ -n "$port_spec" ]; then uci -q set "mwan3.$sid.dest_port=$port_spec"; else uci -q delete "mwan3.$sid.dest_port" 2>/dev/null || true; fi
    ```
  - Impacto: evita vazamento de escopo e contaminação de campos residuais em sobrescritas.

#### `handle_network` › `mwan-rule-delete` (`network.sh:L1464-L1476`) — Nota: B
- **O que faz e papel arquitetural:** Remove uma regra PBR customizada (`sec_id`, `base_id`, `base_id_t`, `base_id_u`), reordena e ressincroniza `mwan3`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan-rule-delete <sec_id>`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1357`.
- **Auditoria de engenharia:** **Falta validação do prefixo/tipo de `sec_id` (`L1465-L1471`)**: aceita qualquer identificador UCI — um chamador pode passar `wan`, `balanced`, `globals` ou `default_rule_v4` e deletar seções críticas do `mwan3` (ou qualquer seção que não seja `=rule` do usuário). Restringir a seções `=rule` com prefixo `pbr_|ark_rule_|ark_pbr_` e caracteres `^[A-Za-z0-9_]+$`.
- **Confronto com upstream:** OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`) e `mwan3` (`https://openwrt.org/docs/guide-user/network/wan/multiwan/mwan3`): `uci delete mwan3.<sec>` remove qualquer tipo de seção (`globals`, `interface`, `member`, `policy`, `rule`), tornando indispensável validar tipo `=rule` e prefixo do usuário.
- **Sugestão (`L3-P1-208`):**
  - Antes (`network.sh:L1465-L1468`):
    ```sh
    sec_id="$2"
    [ -n "$sec_id" ] || { echo 'ID da regra obrigatorio' >&2; exit 2; }
    base_id="$(printf '%s' "$sec_id" | sed 's/_[tu]$//')"
    uci -q delete "mwan3.$sec_id"
    ```
  - Depois:
    ```sh
    sec_id="$2"
    case "$sec_id" in
        pbr_*|ark_rule_*|ark_pbr_*) ;;
        *) echo 'ID de regra PBR invalido' >&2; return 2 ;;
    esac
    printf '%s' "$sec_id" | grep -Eq '^[A-Za-z0-9_]+$' || { echo 'ID de regra PBR invalido' >&2; return 2; }
    [ "$(uci -q get "mwan3.$sec_id" 2>/dev/null)" = "rule" ] || { echo 'Regra nao encontrada' >&2; return 3; }
    base_id="$(printf '%s' "$sec_id" | sed 's/_[tu]$//')"
    uci -q delete "mwan3.$sec_id"
    ```
  - Impacto: evita deleção acidental/maliciosa de interfaces, políticas ou regras de sistema do `mwan3`.

#### `handle_network` › `mwan-rule-toggle` (`network.sh:L1477-L1489`) — Nota: D
- **O que faz e papel arquitetural:** Pretende ativar/desativar temporariamente uma regra PBR do `mwan3` alternando `mwan3.<sec_id>.enabled=0|1`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan-rule-toggle <sec_id> [0|1]`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1375`.
- **Auditoria de engenharia:** **BUG REAL P0 (FUNCIONALIDADE QUEBRADA CONTRA UPSTREAM)**: `mwan3` (tanto na versão `2.11.16` do OpenWrt 24.10 quanto na `2.12.0` do OpenWrt 25.12) **NÃO suporta `option enabled` em seções `config rule`**! Conferido diretamente no código-fonte upstream de `mwan3.sh`: `config_get_bool enabled` só existe em `config interface` (`L46`, `L1090`); a função `mwan3_set_user_iptables_rule()` (`L785-L925`) **nunca lê `enabled`** — ela aplica TODA seção `config rule` que tenha `use_policy` definido! Portanto, clicar no switch "Desativar" de uma regra PBR na UI grava `enabled='0'`, a UI exibe a regra como desligada, **mas o kernel continua aplicando a regra no `iptables`/`mangle` 100% do tempo**! Além disso, `sec_id` e `state` não são validados.
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10` v2.11.16 e `openwrt-25.12` v2.12.0): `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` (`L785-L856`: `mwan3_set_user_iptables_rule()` lê `sticky`, `timeout`, `ipset`, `proto`, `src_ip`, `src_iface`, `src_port`, `dest_ip`, `dest_port`, `use_policy`, `family`, `logging` — **jamais `enabled`**; e `L854-L856`: `if [ -z "$use_policy" ]; then return; fi`).
- **Sugestão (`L3-P0-205`):**
  - Problema: `option enabled '0'` em `config rule` é completamente ignorado pelo `mwan3`; a única forma nativa no `mwan3` de desativar uma `config rule` sem apagá-la é remover `use_policy` (preservando o valor em `saved_use_policy` para reativação) — porque `mwan3.sh:L854` faz `[ -z "$use_policy" ] && return`.
  - Antes (`network.sh:L1482-L1485`):
    ```sh
    [ -n "$(uci -q get "mwan3.$sec_id")" ] && uci -q set "mwan3.$sec_id.enabled=$state"
    [ -n "$(uci -q get "mwan3.$base_id")" ] && uci -q set "mwan3.$base_id.enabled=$state"
    [ -n "$(uci -q get "mwan3.${base_id}_t")" ] && uci -q set "mwan3.${base_id}_t.enabled=$state"
    [ -n "$(uci -q get "mwan3.${base_id}_u")" ] && uci -q set "mwan3.${base_id}_u.enabled=$state"
    ```
  - Depois:
    ```sh
    case "$state" in 0|1) ;; *) echo 'Estado invalido' >&2; return 2 ;; esac
    for _sid in "$sec_id" "$base_id" "${base_id}_t" "${base_id}_u"; do
        [ "$(uci -q get "mwan3.$_sid" 2>/dev/null)" = "rule" ] || continue
        if [ "$state" = "0" ]; then
            _cur_pol="$(uci -q get "mwan3.$_sid.use_policy" 2>/dev/null || true)"
            [ -n "$_cur_pol" ] && uci -q set "mwan3.$_sid.saved_use_policy=$_cur_pol"
            uci -q delete "mwan3.$_sid.use_policy" 2>/dev/null || true
            uci -q set "mwan3.$_sid.enabled=0"
        else
            _sv_pol="$(uci -q get "mwan3.$_sid.saved_use_policy" 2>/dev/null || true)"
            [ -n "$_sv_pol" ] && uci -q set "mwan3.$_sid.use_policy=$_sv_pol"
            uci -q delete "mwan3.$_sid.saved_use_policy" 2>/dev/null || true
            uci -q set "mwan3.$_sid.enabled=1"
        fi
    done
    ```
    *(E ajustar `ensure_mwan3_ark_config:L2357-L2364` para não sobrescrever `use_policy` de regras com `enabled=0`.)*
  - Impacto: faz o toggle de regras PBR efetivamente desativar/reativar a regra no dataplane `mwan3`.

#### `handle_network` › `mwan-torrent-toggle` (`network.sh:L1490-L1583`) — Nota: D
- **O que faz e papel arquitetural:** Liga/desliga o balanceamento dedicado de BitTorrent/P2P criando 4 regras `mwan3` (`tor_src_tcp`, `tor_src_udp`, `tor_dst_tcp`, `tor_dst_udp`) com `use_policy=balanced` e `sticky=0`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan-torrent-toggle <0|1> [ports] [target_ip]`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1398` e `L1585`.
- **Auditoria de engenharia:**
  1. **MESMO BUG REAL P0 (`L1572-L1575`)**: ao desativar (`state=0`), o código **apenas seta `mwan3.tor_{src,dst}_{tcp,udp}.enabled=0`**! Como `mwan3` **ignora `option enabled` em `config rule`** (`mwan3.sh:L785-L925`), **desligar o Modo Torrent na UI NÃO DESLIGA as regras de torrent no roteador** — todo tráfego nas portas `1024:8079,8081:8442,8444:65535` continua sendo balanceado sem sticky em todas as WANs permanentemente até o usuário deletar manualmente via SSH!
  2. **Validação frouxa de `ports` e `target_ip` (`L1501-L1509`)**: `tr -cd '0-9,:-'` aceita strings inválidas para `xt_multiport` (como `:::`, mais de 15 slots de porta ou portas > 65535), e `tr -cd '0-9./'` aceita IPs inválidos (`999.999.999.999/99`) que quebram `iptables-restore` no `mwan3`.
- **Confronto com upstream:**
  - `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L785-L925): ausência de suporte a `enabled` em `config rule`.
  - Linux `xt_multiport.h` (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/linux/netfilter/xt_multiport.h` L13): `#define XT_MULTI_PORTS 15` (cada range `a:b` consome 2 slots; o default `1024:8079,8081:8442,8444:65535` usa 6 slots, ok, mas inputs do usuário não são limitados a <= 15).
- **Sugestão (`L3-P0-205` — mesma causa-raiz que `mwan-rule-toggle`):**
  - Problema: desligar torrent deixa as 4 regras `tor_*` ativas no `iptables`/`mangle` indefinidamente.
  - Antes (`network.sh:L1571-L1578`):
    ```sh
    else
        uci -q set mwan3.tor_src_tcp.enabled=0
        uci -q set mwan3.tor_src_udp.enabled=0
        uci -q set mwan3.tor_dst_tcp.enabled=0
        uci -q set mwan3.tor_dst_udp.enabled=0
    ```
  - Depois:
    ```sh
    else
        for _tr in tor_src_tcp tor_src_udp tor_dst_tcp tor_dst_udp; do
            uci -q set "mwan3.$_tr.enabled=0"
            uci -q delete "mwan3.$_tr.use_policy" 2>/dev/null || true
        done
    ```
    E validar `target_ip` com `valid_cidr4_or_ipv4` (exceto `0.0.0.0`/`0.0.0.0/0`).
  - Impacto: desativa efetivamente o balanceamento P2P no kernel ao desligar o toggle.

#### `handle_network` › `mwan3-toggle` (`network.sh:L1584-L1586`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `mwan3_toggle "$2"`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan3-toggle <0|1>`.
- **Chamadores reais e ordem:** `src/modules/network.js:L315`.
- **Auditoria de engenharia:** Wrapper de 1 linha (defeitos analisados na ficha de `mwan3_toggle()`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `mwan3-ensure|ensure_mwan3_ark_config` (`network.sh:L1587-L1590`) — Nota: B
- **O que faz e papel arquitetural:** Garante o conjunto canônico de seções `mwan3` chamando `ensure_mwan3_ark_config`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control mwan3-ensure`.
- **Chamadores reais e ordem:** `root/etc/uci-defaults/99-ark-router-mwan3:L24` (que faz `uci commit mwan3` logo após).
- **Auditoria de engenharia:** **Não faz `uci commit mwan3`** dentro do ramo! Se invocado por qualquer outro chamador via CLI/RPC esperando persistência, as mudanças de `ensure_mwan3_ark_config()` ficam apenas no staging `/tmp/.uci/mwan3` e são descartadas.
- **Confronto com upstream:** OpenWrt UCI staging (`https://openwrt.org/docs/guide-user/base-system/uci`): alterações via `uci set`/`uci delete` residem em `/tmp/.uci/<config>` e só persistem em `/etc/config/<config>` após `uci commit`.
- **Sugestão (`L3-P2-205`):** adicionar `uci commit mwan3` antes de `echo ok`.
  - Antes (`network.sh:L1587-L1590`):
    ```sh
    mwan3-ensure|ensure_mwan3_ark_config)
        ensure_mwan3_ark_config
        echo ok
        ;;
    ```
  - Depois:
    ```sh
    mwan3-ensure|ensure_mwan3_ark_config)
        ensure_mwan3_ark_config
        uci commit mwan3 2>/dev/null || true
        echo ok
        ;;
    ```
  - Impacto: garante persistência da configuração reconciliada mesmo quando chamado diretamente via CLI/RPC.

#### `handle_network` › `autowan-toggle` (`network.sh:L1591-L1709`) — Nota: C
- **O que faz e papel arquitetural:** Ativa ou desativa o daemon `ark-autowan` (detecção automática de links upstream em portas LAN), salvando baseline/VLANs ao ligar e revertendo WANs dinâmicas, VLANs `swconfig`, portas DSA e políticas `mwan3` ao desligar.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-toggle <0|1|on|enable>`.
- **Chamadores reais e ordem:** `src/modules/render.js:L696,L744` e `root/usr/lib/ark/modules/ezsetup.sh:L300,L303`.
- **Auditoria de engenharia:**
  1. **DEADLOCK / AUTO-INVOCAÇÃO SOB `ark_mutation.lock` (`L1627`, `L1634`)**: `autowan-toggle` roda dentro de `equipe-dashboard-control` com `ARK_MUTATION_LOCK_HELD=1` exportado — e invoca `"$0" autowan-wan-to-lan 0` e `"$0" wan-save iface="$dyn_wan" mode=lan`. Como `ARK_MUTATION_LOCK_HELD=1` é herdado no subshell, não dá deadlock, **PORÉM** se `ezsetup.sh:L303` chamar `handle_network autowan-toggle 0` quando `$0` não for `equipe-dashboard-control`, ou em sandbox, `"$0"` pode apontar para o script errado (em testes de unit-shell com `sh -c`, `$0` é `/bin/sh`!).
  2. **DESTRUIÇÃO DE VLANs LEGITIMAS DO USUÁRIO EM `swconfig` (`L1659-L1662`)**: ao desligar `autowan`, o loop deleta **TODAS** as seções `switch_vlan` com `vlan != 1 && vlan != 2` — incluindo **WAN2/WAN3 estáticas** configuradas manualmente pelo usuário (que `wan-save:L890` cria nas VLANs 3, 4, ...) e VLANs de IPTV/ISP!
  3. **DESTRUIÇÃO DE PORTAS WAN3/WAN4 EM DSA (`L1666-L1676`)**: adiciona `lan1..lan4` de volta a `br-lan` checando apenas `wan_dev` e `wan2_dev`, ignorando `wan3`/`wan4` e interfaces VLAN (`lan3.100`), podendo **colocar uma porta WAN3 em bridge com a LAN** (loop/vazamento L2 entre ISP e LAN)!
  4. **VIOLAÇÃO DE PRESERVAÇÃO DE ESTADO NO `mwan3` (`L1688-L1701`)**: ao desligar `autowan`, **sobrescreve cegamente `equipe_dashboard.mwan.mode=failover` e todas as regras `mwan3.*.use_policy=wan_then_wan2`** — mesmo se o usuário tinha configurado `balanced` ou `wan2_then_wan` manualmente antes de ativar o Auto-WAN! O `saved_policy` salvo em `L1606` só é restaurado em `network.autowan.policy`, mas o `mwan3` é forçado para `failover`/`wan_then_wan2` hardcoded!
  5. **Escopo `ARK_ROOT` e `local` em bloco (`L1640`)**: `mkdir -p /etc/ark-router`, `/var/run/ark-autowan*`, `pkill -9 -f ark-autowan-daemon` e `/etc/init.d/*` não respeitam `${ARK_ROOT:-}`. Também apaga `autowan-baseline.uci` sem restaurar e não limpa `user_disabled` (AL-ARK-021) quando chamado direto da UI (`render.js:L696,L744`).
- **Confronto com upstream:** OpenWrt `swconfig` (`https://openwrt.org/docs/guide-user/network/switch_configuration`), `mwan3` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh`) e `netifd` DSA (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/bridge.c`). Regras do projeto: `.agents/rules/10-spec-driven-governance.md` §1 e `AL-ARK-021`.
- **Sugestão (`L3-P0-207`, `L3-P1-209`):**
  - Problema: `L1659-L1662` apaga VLANs `swconfig` de WAN2/WAN3 manuais, `L1669-L1674` adiciona portas de WAN3/WAN4 na bridge LAN, e `L1691-L1699` atropela a política `mwan3` escolhida pelo usuário.
  - Antes (`network.sh:L1659-L1675`, `L1691-L1699`):
    ```sh
    for idx in $(uci -q show network | grep '=switch_vlan' | cut -d. -f2 | cut -d= -f1); do
        v="$(uci -q get "network.$idx.vlan")"
        [ "$v" != "1" ] && [ "$v" != "2" ] && uci -q delete "network.$idx"
    done
    ...
    uci -q set equipe_dashboard.mwan.mode=failover
    for r in ssh ... default_rule_v4; do uci -q set "mwan3.$r.use_policy=wan_then_wan2"; done
    ```
  - Depois:
    ```sh
    # Em swconfig: remover apenas VLAN 99 (quarentena), preservando VLANs de WAN2/WAN3 manuais
    v99_sec="$(find_switch_vlan 99 2>/dev/null || true)"
    [ -n "$v99_sec" ] && uci -q delete "network.$v99_sec"
    # Em DSA: nao capturar nenhuma porta que pertenca a qualquer WAN (wan..wanN)
    for p in lan1 lan2 lan3 lan4; do
        [ -d "/sys/class/net/$p" ] || continue
        [ -n "$(ark_port_owner_wan "$p" 2>/dev/null || true)" ] && continue
        brctl addif br-lan "$p" >/dev/null 2>&1 || true
    done
    # Preservar modo mwan3 salvo em saved_pre_autowan_mode ao inves de forcar failover/wan_then_wan2
    saved_mwan="$(uci -q get equipe_dashboard.mwan.saved_pre_autowan_mode 2>/dev/null || true)"
    [ -n "$saved_mwan" ] && uci -q set "equipe_dashboard.mwan.mode=$saved_mwan"
    ```
  - Impacto: impede perda de WAN2/WAN3 manuais, elimina risco de bridge entre WAN3 e LAN, e cumpre preservação de estado.

#### `handle_network` › `autowan-policy-get` (`network.sh:L1710-L1713`) — Nota: S
- **O que faz e papel arquitetural:** Retorna a política atual do Auto-WAN (`balanced` ou `failover`).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-policy-get` (read-only).
- **Chamadores reais e ordem:** Chamada via CLI/testes; UI lê diretamente do UCI `network.autowan.policy`.
- **Auditoria de engenharia:** Limpo, POSIX, sem efeitos colaterais.
- **Confronto com upstream:** N/A.

#### `handle_network` › `autowan-policy-set` (`network.sh:L1714-L1742`) — Nota: B
- **O que faz e papel arquitetural:** Grava `network.autowan.policy` (`balanced` ou `failover`) e, se Auto-WAN estiver habilitado, sincroniza o modo no `mwan3` (ou para/desabilita `mwan3` se houver < 2 WANs).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-policy-set <balanced|failover>`.
- **Chamadores reais e ordem:** `src/modules/network.js:L273,L275` e `src/modules/render.js:L782`.
- **Auditoria de engenharia:** Validação de `pol` correta. **Pontos fracos:**
  - `L1726-L1733`: duplica contagem de WANs ativas (e ignora `disabled=1` e `device=@*`), em vez de reutilizar um helper único com `ensure_mwan3_ark_config`/`mwan3_sync_lifecycle`.
  - `L1735`: re-invoca `/usr/sbin/equipe-dashboard-control mwan "$pol"` (que já herda `ARK_MUTATION_LOCK_HELD=1`), mas ignora `${ARK_ROOT:-}` em `L1735-L1738`.
- **Confronto com upstream:** `mwan3` init (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3`): só deve ser habilitado/executado com >= 2 WANs ativas.
- **Sugestão:** reutilizar `ark_has_multi_wan` e guardar `/etc/init.d/mwan3` com `ARK_ROOT`.
  - Antes (`network.sh:L1725-L1739`):
    ```sh
    active_wans_cnt=0
    for w in $(uci -q show network | grep '=interface' | ...); do
        ...
    done
    if [ "$active_wans_cnt" -ge 2 ]; then
        /usr/sbin/equipe-dashboard-control mwan "$pol" >/dev/null 2>&1 || true
    else
        /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
        /etc/init.d/mwan3 disable >/dev/null 2>&1 || true
    fi
    ```
  - Depois:
    ```sh
    if ark_has_multi_wan; then
        handle_network mwan "$pol" >/dev/null 2>&1 || true
    elif [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/mwan3 ]; then
        /etc/init.d/mwan3 stop >/dev/null 2>&1 || true
        /etc/init.d/mwan3 disable >/dev/null 2>&1 || true
    fi
    ```
  - Impacto: elimina contagem divergente de WANs e isola testes `ARK_ROOT`.

#### `handle_network` › `autowan-can-convert` (`network.sh:L1743-L1752`) — Nota: A
- **O que faz e papel arquitetural:** Wrapper CLI de `autowan_can_convert "$2"`, imprimindo `allowed` (exit 0) ou `protected` (exit 1).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-can-convert <port>` (read-only).
- **Chamadores reais e ordem:** `root/usr/sbin/ark-autowan-daemon:L277,L356`.
- **Auditoria de engenharia:** Limpo, porém usa `exit 0/1` dentro da função `handle_network()`.
- **Confronto com upstream:** N/A.

#### `handle_network` › `autowan-can-convert-wan` (`network.sh:L1753-L1755`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `autowan_can_convert_wan_json`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-can-convert-wan` (read-only).
- **Chamadores reais e ordem:** `src/modules/render.js:L630`.
- **Auditoria de engenharia:** Limpo, 1 linha (defeitos analisados em `autowan_can_convert_wan_json()`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `autowan-wan-to-lan` (`network.sh:L1756-L1923`) — Nota: C
- **O que faz e papel arquitetural:** Converte a porta WAN física em porta LAN extra (`1|on|enable`), promove-a de volta temporariamente quando o daemon detecta DHCP upstream (`promote`), reverte-a (`revert`) ou desativa o recurso restaurando a WAN física (`0|off|*`).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control autowan-wan-to-lan <promote|revert|1|on|enable|0|off|disable>`.
- **Chamadores reais e ordem:**
  - `src/modules/render.js:L613` (`0`) e `L665` (`1`).
  - `root/usr/sbin/ark-autowan-daemon:L260,L340` (`promote`) e `L309,L388` (`revert`).
- **Auditoria de engenharia:**
  1. **PORTA `5` E CPU TAG `0t` HARDCODED EM `swconfig` (`L1763-L1773`, `L1789-L1798`, `L1818-L1827`, `L1856-L1866`)**: todos os 4 sub-ramos hardcoded `port 5` e `0t` ("D-Link DGL-5500") em vez de usar `ark_board_switch_wan_port` e `ark_board_switch_cpu_tag` (já usados em `wan-save:L672,L679` e `system_network_mode_set:L296,L309`)! Em qualquer roteador `swconfig` cuja WAN seja porta `0`, `1` ou `4` ou CPU tag `6t` (ex.: TP-Link Archer C7/A7, Xiaomi Mi 4A, MT7620/AR8327), **este código move a porta errada e derruba o link da CPU (lockout total)**!
  2. **FALTA DE PROTEÇÃO ANTI-LOCKOUT E PRESERVAÇÃO DE ESTADO (`L1812-L1848`, `L1886-L1892`)**:
     - Em `1|on|enable` (`L1834-L1836`), zera `wan.auto`, `wan_modem.auto`, `wan_mgmt.auto` **sem salvar** `saved_wan_auto` / `saved_wan_modem_auto` / `saved_wan_mgmt_auto`, e em `*)` (`L1886-L1892`) força todos de volta para `'1'` hardcoded (violação direta de preservação de estado).
     - Em `promote`/`revert` (`L1778-L1781`, `L1805-L1807`), salva `saved_wan_auto` corretamente — mas quando `1|on|enable` já zerou `network.wan.auto='0'`, `promote` lê `0` (ok) e `revert` volta para `0` (ok).
  3. **Incompatibilidade `ARK_ROOT`**: executa `swconfig`, `brctl`, `ip link`, `ifdown`, `/etc/init.d/network reload`, `sed -i /var/run/ark-autowan.state` sem guarda `[ -z "${ARK_ROOT:-}" ]`.
  4. **Atualização SQM inconsistente (`L1905`)**: checa `sqm.wan` hardcoded em vez de `sqm_section_for_network wan` (no ARK o nome canônico da seção SQM da WAN1 é `wan1`, não `wan`!).
- **Confronto com upstream:** OpenWrt `board_detect` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/board_detect`) e `switch_configuration` (`https://openwrt.org/docs/guide-user/network/switch_configuration`): `board.json` (`switch.*.ports[@.role="wan"]`) varia amplamente entre placas `ath79`/`ramips`; `common.sh:L2989` já implementa `ark_board_switch_wan_port()` e `ark_board_switch_cpu_tag()`.
- **Sugestão (`L3-P0-208`):**
  - Problema: porta `5` e CPU tag `0t` hardcoded em `swconfig` quebram qualquer placa que não seja DGL-5500; `sqm.wan` em vez de `sqm_section_for_network wan`; falta de `saved_*` em `1|on|enable`.
  - Antes (`network.sh:L1762-L1773`, `L1905`):
    ```sh
    if is_swconfig; then
        swconfig_remove_port_from_vlan 5 1
        swconfig_add_port_to_vlan 5 2
        swconfig dev switch0 port 5 set pvid 2 >/dev/null 2>&1 || true
        ...
        swconfig dev switch0 vlan 2 set ports "5 0t" >/dev/null 2>&1 || true
    ...
    if [ -n "$(uci -q get sqm.wan)" ] && [ "$(uci -q get network.wan.proto)" != "pppoe" ]; then
        uci -q set "sqm.wan.interface=$effective_wan_dev" 2>/dev/null || true
    ```
  - Depois:
    ```sh
    if is_swconfig; then
        local _wp _ct
        _wp="$(ark_board_switch_wan_port)"
        _ct="$(ark_board_switch_cpu_tag)"
        swconfig_remove_port_from_vlan "$_wp" 1
        swconfig_add_port_to_vlan "$_wp" 2
        if [ -z "${ARK_ROOT:-}" ]; then
            swconfig dev switch0 port "$_wp" set pvid 2 >/dev/null 2>&1 || true
            ...
            swconfig dev switch0 vlan 2 set ports "$_wp $_ct" >/dev/null 2>&1 || true
            swconfig dev switch0 set apply >/dev/null 2>&1 || true
        fi
    ...
    local _sqm_w1
    _sqm_w1="$(sqm_section_for_network wan 2>/dev/null || printf wan1)"
    if [ -n "$(uci -q get "sqm.$_sqm_w1")" ] && [ "$(uci -q get network.wan.proto)" != "pppoe" ]; then
        uci -q set "sqm.$_sqm_w1.interface=$effective_wan_dev" 2>/dev/null || true
        uci commit sqm 2>/dev/null || true
    fi
    ```
  - Impacto: torna `autowan-wan-to-lan` seguro em todas as placas `swconfig` e corrige atualização da seção SQM da WAN1.

#### `handle_network` › `system-network-mode-get` (`network.sh:L1924-L1926`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `system_network_mode_get`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control system-network-mode-get` (read-only).
- **Chamadores reais e ordem:** `src/modules/system.js:L2386`.
- **Auditoria de engenharia:** Limpo, 1 linha.
- **Confronto com upstream:** N/A.

#### `handle_network` › `system-network-mode-set` (`network.sh:L1927-L1931`) — Nota: A
- **O que faz e papel arquitetural:** Delega a `system_network_mode_set "$@"` e invalida o cache LAN (`ark-lan-cache*`).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control system-network-mode-set <router|ap|hub> [args...]`.
- **Chamadores reais e ordem:** `src/modules/system.js:L2686-L2704,L2810-L2811`.
- **Auditoria de engenharia:** Limpo; propaga `$@` corretamente (defeitos da implementação estão na ficha de `system_network_mode_set()`). Nota menor: o retorno de `system_network_mode_set` é mascarado pelo `rm -f ... || true` na linha seguinte (L1930) se `system_network_mode_set` retornar erro!
- **Confronto com upstream:** N/A.
- **Sugestão:** capturar `rc=$?` antes do `rm -f` e fazer `return $rc`.

#### `handle_network` › `wan-probe-mtu` (`network.sh:L1932-L1944`) — Nota: B
- **O que faz e papel arquitetural:** Executa sondagem ativa de Path MTU (PMTUD) para a interface WAN informada chamando `ark_probe_path_mtu` e retorna JSON `{status, iface, mtu}`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control wan-probe-mtu [iface=wan|wanN]`. **Observação de lock:** `wan-probe-mtu` **não está em `ark_is_readonly_action`** (`common.sh:L3465`), então adquire `ark_mutation.lock` durante vários segundos de ping DF mesmo sendo uma sondagem passiva (que no máximo grava cache `/tmp/ark-mtu-probed-*`), bloqueando mutações concorrentes.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L180`. Argumento `iface=...` correto.
- **Auditoria de engenharia:** Validação de `iface` (`^wan([0-9]+)?$`), existência UCI e sanitização numérica de `detected_mtu` estão corretas.
- **Confronto com upstream:** RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`, sondagem de Path MTU para PPPoE/Ethernet).
- **Sugestão:** incluir `wan-probe-mtu` em `ark_is_readonly_action` (`common.sh:L3465`) caso não faça escrita UCI, e trocar `exit` por `return` em `L1939-L1940`.
  - Antes (`network.sh:L1939-L1940`):
    ```sh
    printf '%s' "$iface" | grep -Eq '^wan([0-9]+)?$' || { echo 'Interface WAN invalida' >&2; exit 2; }
    [ "$(uci -q get "network.$iface")" = interface ] || { echo 'Interface WAN nao encontrada' >&2; exit 3; }
    ```
  - Depois:
    ```sh
    printf '%s' "$iface" | grep -Eq '^wan([0-9]+)?$' || { echo 'Interface WAN invalida' >&2; return 2; }
    [ "$(uci -q get "network.$iface")" = interface ] || { echo 'Interface WAN nao encontrada' >&2; return 3; }
    ```
  - Impacto: evita contenção de `ark_mutation.lock` durante sondagens PMTUD de vários segundos e respeita contrato de retorno de função.

#### `handle_network` › `wan-optimize-status` (`network.sh:L1945-L2049`) — Nota: B
- **O que faz e papel arquitetural:** Reúne telemetria e configuração de otimizações da WAN (perfil detectado/salvo, TCP Turbo, Flow Offloading, linklayer SQM, Baby Jumbo, MTU atual/L3/sondado/manual, `irqbalance`, `mwan_active_wans`, `igmp_snooping`) e emite JSON.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control wan-optimize-status [iface=wan|wanN]` (read-only).
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L5`.
- **Auditoria de engenharia:**
  1. **Expansões sem aspas e injeção de JSON (`L2024-L2028`, `L2047-L2048`)**:
     - `L2024-L2028`: `cat /sys/class/net/$wan_dev/mtu` e `$wan_l3_dev` estão sem aspas (`SC2086`); embora `wan_dev` venha do UCI, deve estar entre aspas.
     - `L2047-L2048`: `$linklayer_profile` e `$cur_mtu` **não passam por `json_escape` nem validação numérica de `$cur_mtu`**! Se `/sys/class/net/$wan_dev/mtu` não existir e falhar, `echo 1500` protege, mas se `sqm_ov` contiver aspas ou lixo, `linklayer_profile="ethernet_${sqm_ov}"` quebra o JSON!
  2. **Checagem `tcp_turbo` (`L1988`)**: usa `sysctl -n net.core.rmem_max` mesmo quando `ARK_ROOT` está definido (em sandbox lê `sysctl` do macOS/host em vez de `${ARK_ROOT}/proc/sys/...`!).
  3. **Checagem `igmp_snooping` (`L2040-L2042`)**: mesmo problema de `_ark_lan_status_raw` — lê apenas `network.lan.igmp_snooping` e `/sys/class/net/br-lan/...` sem checar `config device` `br-lan` nem `${ARK_ROOT}`.
  4. **Checagem `wan_dev` (`L1956`)**: não faz fallback para `network.$iface.ifname` (em OpenWrt 19.07 `device` está vazio, então cai em `wan_l3_dev` = `pppoe-wan`, reportando `cur_mtu=1492` e `cur_speed=0` no lugar da porta física!).
- **Confronto com upstream:** `netifd/interface.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/interface.c` L65-L67: `device` em 21.02+ vs `ifname` legado 19.07); `sqm-scripts` (`https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh` L418); JSON RFC 8259 (`https://www.rfc-editor.org/rfc/rfc8259.txt`).
- **Sugestão (`L3-P2-206`):** fazer fallback `network.$iface.ifname` em `L1956`, aplicar aspas em `L2024-L2028`, sanitizar `cur_mtu` como inteiro e aplicar `json_escape` em `$linklayer_profile`.
  - Antes (`network.sh:L1956`, `L2024-L2028`, `L2048`):
    ```sh
    wan_dev="$(uci -q get "network.$iface.device")"
    ...
    cur_mtu="$(cat "${ARK_ROOT}/sys/class/net/$wan_dev/mtu" 2>/dev/null || cat /sys/class/net/$wan_dev/mtu 2>/dev/null || echo 1500)"
    ... "$linklayer_profile" ... "$cur_mtu"
    ```
  - Depois:
    ```sh
    wan_dev="$(uci -q get "network.$iface.device" || uci -q get "network.$iface.ifname")"
    ...
    cur_mtu="$(cat "${ARK_ROOT}/sys/class/net/${wan_dev}/mtu" 2>/dev/null || cat "/sys/class/net/${wan_dev}/mtu" 2>/dev/null || echo 1500)"
    case "$cur_mtu" in ''|*[!0-9]*) cur_mtu=1500 ;; esac
    ... "$(json_escape "$linklayer_profile")" ... "$cur_mtu"
    ```
  - Impacto: garante compatibilidade com OpenWrt 19.07 (`ifname`) e impede JSON malformado.

#### `handle_network` › `wan-optimize-set` (`network.sh:L2050-L2528`) — Nota: C
- **O que faz e papel arquitetural:** Bloco de 479 linhas que aplica perfil de otimização da WAN: TCP Turbo (sysctl `99-ark-performance.conf` com snapshot `equipe_perf.tcp_turbo_snapshot`), Flow Offloading (SW/HW/ECM/Fullcone), `irqbalance`, SQM/CAKE + linklayer overhead, MTU manual/auto/Baby Jumbo (RFC 4638) e IGMP snooping.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control wan-optimize-set iface=<wan|wanN> [preset=...] [tcp_turbo=0|1] [flow_offload=0|1] [linklayer_profile=...] [baby_jumbo=0|1] [mtu_mode=auto|manual] [manual_mtu=1280..2000] [enable_sqm=0|1] [irqbalance=0|1] [sqm_upload=...] [sqm_download=...] [igmp_snooping=0|1]`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L562-L575`.
  - **Descasamento lógico crítico com a UI (`network_modals.js:L568-L572`)**: a UI **sempre envia** `mtu_mode=...`, `manual_mtu=...` e `baby_jumbo=...` juntos. Como o `if/elif` em `network.sh:L2388-L2507` testa `if [ "$mtu_mode" = "manual" ] ... elif [ "$mtu_mode" = "auto" ] ... elif [ "$baby_jumbo" = 1 ] ... elif [ "$baby_jumbo" = 0 ]`, **sempre que a UI envia `mtu_mode=auto` (o default!), os ramos `baby_jumbo=1` (`L2455`) e `baby_jumbo=0` (`L2485`) são INALCANÇÁVEIS (código morto para a UI)!** Em vez de aplicar a escolha `baby_jumbo` do usuário, entra em `mtu_mode=auto` e roda `ark_probe_path_mtu` ignorando o toggle `baby_jumbo`!
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — `wan-optimize-set` com `mtu_mode=auto` ignora completamente `baby_jumbo=0/1` (`L2427-L2507`)**: ao desligar o toggle Baby Jumbo mantendo `mtu_mode=auto`, `L2427` captura o fluxo, executa `ark_probe_path_mtu` (que se a operadora suportar 1500, **re-habilita `device_mtu=1508` e `mtu=1500` em `L2433-L2436`** contra o pedido explícito `baby_jumbo=0` do usuário!). E o inverso: ao ativar `baby_jumbo=1` com `mtu_mode=auto`, se o probe de ping falhar (ICMP bloqueado), rebaixa para `1492` sem tentar o ramo `baby_jumbo=1`.
  2. **BUG REAL P0 — `manual_mtu > 1500` em PPPoE não soma +8 bytes de overhead no `device_mtu` (`L2399-L2405`)**: se o usuário configurar `mtu_mode=manual` com `manual_mtu=1508` (ou `1504`) numa WAN PPPoE, `L2400-L2401` configura o device físico com `1508` e a interface PPPoE com `1508` (mesmo valor!), mas PPPoE precisa de `manual_mtu + 8` no device físico (RFC 4638) — resultando em `pppd` rejeitando ou truncando MRU e `99-ark-mtu:L17` rebaixando para 1492 porque `dev_mtu < req_mtu + 8`!
  3. **BUG REAL P1 — `tcp_turbo=0` sobrescreve `tcp_mtu_probing=1` e `tcp_base_mss=1024` hardcoded (`L2191-L2192`) e não usa `ARK_ROOT` no `sysctl`**: o snapshot em `L2126-L2134` não salva `tcp_mtu_probing` nem `tcp_base_mss`, mas `L2191-L2192` restaura `1` e `1024` (que são os valores **do modo Turbo**, não os defaults do kernel Linux `0` e `512`!). Além disso, `L2169`, `L2184-L2198` executam `sysctl` no host mesmo com `ARK_ROOT` definido.
  4. **BUG REAL P1 — `enable_sqm=0` não desliga o SQM (`L2282-L2299`)**: o contrato aceita `enable_sqm=0|1` (`L2073`), e a UI envia `enable_sqm=0` quando o usuário desmarca SQM (`network_modals.js:L572`). Porém `L2282` só trata `if [ "$enable_sqm" = 1 ]`! Quando `flow_offload=0` e `enable_sqm=0` (usuário desmarcou SQM sem ligar Flow Offloading), **o SQM permanece `enabled=1` e rodando!** (Só desliga por efeito colateral se `flow_offload=1` passar em `L2224-L2228`.)
  5. **BUG REAL P1 — Validação ausente em `sqm_upload` / `sqm_download` (`L2066-L2067`, `L2300-L2309`)**: não passam por `valid_sqm_rate`; valor não-numérico corrompe `sqm.$sqm_section.{upload,download}`.
  6. **Preservação de estado (`L2224-L2226` e `L2284-L2288`)**: quando `enable_sqm=1` desliga `flow_offloading=0`, **não grava `equipe_perf.settings.flow_offload_user_disabled`** (ok se temporário) mas **não captura snapshot `ark_offload_snapshot`** (guardrail `AL-ARK-017` exige `sqm/run.sh` e toggles capturarem snapshot antes de mexer em offload). E em `L2267-L2277` (`irqbalance`), também não atualiza `user_disabled` (AL-ARK-021).
  7. **Conflito de `tcMPU` (`84` vs `64`)**: `wan-save:L1120` seta `tcMPU=64` para PPPoE/Ethernet, enquanto `wan-optimize-set:L2335,L2345,L2355` seta `tcMPU=84` (que é o MPU específico de **DOCSIS/PPPoE-over-Ethernet com VLAN**, enquanto 64 é Ethernet padrão). Além disso, em `L2115-L2117`, o comentário diz "Modo Híbrido: Fastpath acelera download, SQM gerencia upload" e seta `sqm_download=0`, mas 100 linhas depois (`L2222-L2229`) **a trava de exclusão mútua desliga TODOS os SQMs quando `flow_offload=1`**, tornando `L2115-L2117` completamente contraditório e morto!
  8. **IGMP snooping (`L2510-L2523`)**: mesmo problema de `lan-igmp-toggle`: não grava `multicast_querier` no `config device` nem no sysfs.
  9. **Commit duplicado de `equipe_dashboard.wan_profiles` (`L2369-L2374` e `L2524-L2526`)**: faz o mesmo `uci set` e `uci commit equipe_dashboard` duas vezes (desgaste extra de flash SPI).
- **Confronto com upstream:**
  - RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`): interface pai requer `MTU_PPP + 8`.
  - Linux `ip-sysctl.rst` (`https://docs.kernel.org/networking/ip-sysctl.html`): defaults kernel são `tcp_mtu_probing=0` e `tcp_base_mss=512` (Linux 6.6/6.12); `tcp_ecn=1` ativa ECN em conexões iniciadas localmente (ok), `tcp_fastopen=3` habilita cliente+servidor (RFC 7413).
  - OpenWrt `fw4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` L10-L25, L140-L141): `flow_offloading=1` insere `flow offload @ft` na chain `forward`, contornando qdiscs egress/ingress do `tc`/SQM — portanto a exclusão mútua em `L2222` é tecnicamente correta no Linux/fw4.
- **Sugestão (`L3-P0-209`, `L3-P1-210`):**
  - Problema 1 (`L3-P0-209`): corrigir precedência `mtu_mode` vs `baby_jumbo`, somar `+8` no `device_mtu` quando `cur_wan_proto=pppoe && manual_mtu > 1500`, e tratar `enable_sqm=0`.
  - Antes (`network.sh:L2282-L2299`, `L2399-L2455`):
    ```sh
    if [ "$enable_sqm" = 1 ]; then
        ...
        uci -q set "sqm.$sqm_section.enabled=1"
        sqm_changed=1
    elif uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
        ...
    fi
    ...
    if [ "$mtu_mode" = "manual" ]; then
        ...
        if [ "$manual_mtu" -gt 1500 ]; then
            if ark_ensure_phys_device_mtu "$wan_dev" "$manual_mtu"; then
                uci -q set "network.$iface.device_mtu=$manual_mtu"
    ...
    elif [ "$mtu_mode" = "auto" ]; then
        ...
    elif [ "$baby_jumbo" = 1 ]; then
    ```
  - Depois:
    ```sh
    if [ "$enable_sqm" = 1 ]; then
        ...
        uci -q set "sqm.$sqm_section.enabled=1"
        sqm_changed=1
    elif [ "$enable_sqm" = 0 ] && uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
        uci -q set "sqm.$sqm_section.enabled=0"
        sqm_changed=1
    elif uci -q get "sqm.$sqm_section" >/dev/null 2>&1; then
        ...
    fi
    ...
    if [ "$mtu_mode" = "manual" ]; then
        local _need_phys_mtu="$manual_mtu"
        [ "$cur_wan_proto" = pppoe ] && [ "$manual_mtu" -ge 1500 ] && _need_phys_mtu=$((manual_mtu + 8))
        if [ "$_need_phys_mtu" -gt 1500 ]; then
            if ark_ensure_phys_device_mtu "$wan_dev" "$_need_phys_mtu"; then
                uci -q set "network.$iface.device_mtu=$_need_phys_mtu"
            else
                echo "Driver ou hardware nao suporta MTU $_need_phys_mtu na porta $wan_dev" >&2
                return 2
            fi
        else
            uci -q delete "network.$iface.device_mtu"
            ark_ensure_phys_device_mtu "$wan_dev" 1500
        fi
    elif [ "$mtu_mode" = "auto" ]; then
        # Se baby_jumbo=0 foi explicitamente pedido, respeitar teto 1492 no PPPoE
        if [ "$baby_jumbo" = "0" ] && [ "$cur_wan_proto" = pppoe ]; then
            # ... aplicar 1492 e remover device_mtu=1508
        elif [ "$baby_jumbo" = "1" ] && [ "$cur_wan_proto" = pppoe ]; then
            # ... aplicar Baby Jumbo 1508/1500
        else
            # ... sondagem auto via ark_probe_path_mtu
        fi
    ```
  - Problema 2 (`L3-P1-210`): salvar `saved_mtu_probing` e `saved_base_mss` no `tcp_turbo_snapshot` (em vez de restaurar `1` e `1024`), validar `sqm_download`/`sqm_upload` com `valid_sqm_rate`, remover bloco contraditório `L2115-L2117` e eliminar o `uci commit equipe_dashboard` duplicado.
  - Impacto: desbloqueia o controle real de `baby_jumbo` e `enable_sqm=0` pela UI, corrige MTU manual > 1500 em PPPoE e restaura sysctls fidedignos ao desligar TCP Turbo.

#### `handle_network` › `pppoe-profiles-list` (`network.sh:L2529-L2543`) — Nota: B
- **O que faz e papel arquitetural:** Lista todos os perfis PPPoE salvos em `equipe_dashboard` (`=pppoe_profile`) em formato JSON.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control pppoe-profiles-list` (read-only).
- **Chamadores reais e ordem:** `src/modules/network.js:L1731`.
- **Auditoria de engenharia:**
  - **Exposição de segredo em claro na resposta RPC (`L2535`, `L2539-L2540`)**: retorna `"password":"<senha_em_claro>"` para todos os perfis salvos toda vez que o modal de edição WAN abre (o mesmo ocorre no retorno de `pppoe-profile-save` `L2606` e `pppoe-profile-delete` `L2626`). Como o painel exige sessão admin LuCI autenticada (`acl.d/luci-app-equipe-dashboard.json`), o acesso já é privilegiado, mas o padrão seguro é retornar a senha mascarada ou apenas sob ação explícita de seleção/aplicação de perfil (evitando expor todas as senhas de todos os provedores no payload da listagem).
  - **Código triplicado**: exatamente o mesmo loop de emissão JSON está copiado em `L2530-L2542`, `L2601-L2613` e `L2621-L2633` — extrair para helper `_ark_emit_pppoe_profiles_json()`.
- **Confronto com upstream:** OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`) e JSON RFC 8259 (`https://www.rfc-editor.org/rfc/rfc8259.txt`).
- **Sugestão (`L3-P2-208`):** extrair helper `_ark_emit_pppoe_profiles_json` (eliminando os 3 loops idênticos em `L2530`, `L2601` e `L2621`) e omitir/mascarar senha na listagem (enviando `"has_password":true|false`).
  - Antes (`network.sh:L2535-L2540`):
    ```sh
    ppass="$(uci -q get "equipe_dashboard.$sec.password" || printf '')"
    printf '{"id":"%s","name":"%s","username":"%s","password":"%s","macaddr":"%s","modem_ip":"%s"}' \
        "$(json_escape "$sec")" "$(json_escape "$pname")" "$(json_escape "$puser")" "$(json_escape "$ppass")" "$(json_escape "$pmac")" "$(json_escape "$pmodem_ip")"
    ```
  - Depois:
    ```sh
    _ark_emit_pppoe_profiles_json() {
        # Emitir has_password booleano na listagem e reutilizar em list/save/delete
        local has_pw=false
        [ -n "$(uci -q get "equipe_dashboard.$sec.password" 2>/dev/null || true)" ] && has_pw=true
        printf '{"id":"%s","name":"%s","username":"%s","has_password":%s,"macaddr":"%s","modem_ip":"%s"}' \
            "$(json_escape "$sec")" "$(json_escape "$pname")" "$(json_escape "$puser")" "$has_pw" "$(json_escape "$pmac")" "$(json_escape "$pmodem_ip")"
    }
    ```
  - Impacto: reduz exposição de credenciais PPPoE em claro no payload RPC e elimina triplicação de código.

#### `handle_network` › `pppoe-profile-save` (`network.sh:L2544-L2614`) — Nota: A
- **O que faz e papel arquitetural:** Valida e salva um perfil PPPoE (`prof_<slug>`) em `equipe_dashboard`, resolve colisão de slugs (ex.: `Fibra-1` vs `Fibra 1`), restringe permissões (`chmod 600`) dos arquivos UCI e devolve a lista JSON atualizada.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control pppoe-profile-save name=<nome> username=<user> password=<pass> [macaddr=...] [modem_ip=...]`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2082-L2089`.
- **Auditoria de engenharia:** Validação de `name`, `username`, `password`, `macaddr` e `modem_ip` correta; resolução de colisão de `sec_id` (`L2573-L2584`) bem pensada e testada (`tests/test_wan_matrix.py:L2041`); `chmod 600` em `network` e `equipe_dashboard` (`L2600`) boa prática de segurança. Ressalvas menores: chaves desconhecidas no `case "$key"` são ignoradas silenciosamente e `sec_slug` não é truncado se muito longo (max `name` 48 chars -> ok para UCI).
- **Confronto com upstream:** N/A.

#### `handle_network` › `pppoe-profile-delete` (`network.sh:L2615-L2634`) — Nota: A
- **O que faz e papel arquitetural:** Remove um perfil PPPoE validando antes que a seção UCI tem tipo `pppoe_profile`, faz commit e retorna a lista JSON atualizada.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control pppoe-profile-delete <sec_id>`.
- **Chamadores reais e ordem:** `src/modules/network.js:L1966`.
- **Auditoria de engenharia:** Validação `[ "$(uci -q get "equipe_dashboard.$sec_id")" = "pppoe_profile" ]` (`L2618`) impede deleção de outras seções de `equipe_dashboard` (bom!). Recomenda-se também checar `^[A-Za-z0-9_]+$` antes de interpolar `$sec_id` na chave UCI para evitar syntax injection de ponto (ex.: `sec_id=main.foo`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `pppoe-xray` (`network.sh:L2635-L2638`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `ark_pppoe_xray_json "${1:-wan}"` (definido em `root/usr/lib/ark/pppoe-turbo.sh`).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control pppoe-xray [wan|wanN]` (read-only em `common.sh:L3465`).
- **Chamadores reais e ordem:** CLI e testes (`tests/test_wan_matrix.py:L1958,L1971`).
- **Auditoria de engenharia:** Limpo, 2 linhas.
- **Confronto com upstream:** N/A.

#### `handle_network` › `pppoe-log` (`network.sh:L2639-L2731`) — Nota: B
- **O que faz e papel arquitetural:** Extrai do `logread` (ou `/var/log/messages`/`dmesg`) eventos PPPoE/pppd, filtra por interface via `awk` com correlação por `pppd[PID]`, e prefixa o diagnóstico classificado por `ark_pppoe_classify_log`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control pppoe-log [wan|wanN|all] [count]` (read-only via `*-log` em `common.sh:L3465`).
- **Chamadores reais e ordem:**
  - `src/modules/network.js:L2503` (**DESCASAMENTO DE ARGUMENTO COM A UI**): a função `showPppoeLogsModal(iface, label)` recebe `iface` (`wan` ou `wan2`), mas chama `fs.exec(..., ['pppoe-log', lines])` **SEM passar `iface`**! Como `lines` (`50`/`120`/`250`) não casa com `wan|wan[2-9]|all` em `L2643`, `req_if` cai sempre em `"all"` — então clicar em "Ver logs PPPoE" na WAN2 exibe logs misturados de todas as WANs em vez de filtrar `wan2` (mesmo o backend tendo um filtro `awk` sofisticado pronto para isso!).
  - `tests/test_wan_matrix.py:L2017,L2021`: chama `pppoe-log wan 50` e `pppoe-log wan2 50` (correto).
- **Auditoria de engenharia:**
  1. Função `awk` `has_tok()` (`L2669-L2683`) é compatível com BusyBox `awk` (usa apenas `index`, `substr`, `length`, `match`, `RSTART`, `RLENGTH` — POSIX awk).
  2. **Detalhe em `L2690`**: se `req_dev` for vazio ou genérico (ex.: `eth1`), `has_tok($0, rdev)` funciona bem, mas se `wan` e `wan2` usarem VLANs no mesmo `eth1` ou logs de kernel genéricos de `eth1`, o filtro está seguro porque `has_tok` checa delimitadores `[^A-Za-z0-9_.-]` (então `eth1.10` não casa `eth1`).
  3. **Injeção/desempenho**: `count` é clampeado em `[10, 500]`; respeita `ARK_ROOT`.
- **Confronto com upstream:** `ppp.sh` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh` L150-L151): confirma que `pppd` recebe `ipparam "$config"` e `ifname "pppoe-$config"`, exatamente os tokens buscados em `L2690`.
- **Sugestão (`L3-P2-207`):** corrigir o chamador em `src/modules/network.js:L2503` para enviar `iface` antes de `lines` e ativar o filtro por interface já implementado no backend.
  - Antes (`src/modules/network.js:L2503`):
    ```js
    return fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-log', lines]).then(function(res) {
    ```
  - Depois:
    ```js
    return fs.exec('/usr/sbin/equipe-dashboard-control', ['pppoe-log', iface || 'all', lines]).then(function(res) {
    ```
  - Impacto: faz o modal de logs PPPoE da WAN2 filtrar exclusivamente eventos da WAN2 conforme projetado em `network.sh:L2668-L2713`.

#### `handle_network` › `ping-target-get` (`network.sh:L2732-L2755`) — Nota: A
- **O que faz e papel arquitetural:** Lê `equipe_dashboard.main.ping_target` e `ping_custom_ip`, resolve o alvo efetivo (incluindo detecção dinâmica do gateway ISP via `ubus`) e retorna JSON.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ping-target-get` (read-only).
- **Chamadores reais e ordem:** CLI/testes (UI lê UCI diretamente).
- **Auditoria de engenharia:** POSIX limpo, aplica `json_escape` em todos os campos (`L2753-L2754`). Nota menor: `L2744-L2745` faz duas chamadas `ubus call network.interface.wan status` quando a primeira não acha `nexthop` (pode armazenar em variável).
- **Confronto com upstream:** Schema JSON do `ubus call network.interface.wan status` (`route[].target/nexthop` e `ipv4-address[].ptpaddress`) confere com `netifd`.

#### `handle_network` › `ping-target-set` (`network.sh:L2756-L2788`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza o servidor de monitoramento de latência (`ping_target` / `ping_custom_ip`) em `equipe_dashboard`, propaga os `track_ip` para todas as interfaces em `/etc/config/mwan3` e reinicia `mwan3` se habilitado.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ping-target-set <target> [custom_ip]`.
- **Chamadores reais e ordem:** `src/modules/network.js:L2910`.
- **Auditoria de engenharia:**
  1. **Validação fraca de `custom_ip` (`L2766-L2768`)**: apenas filtra caracteres `tr -cd 'a-zA-Z0-9.:_-'` sem validar se é IP válido (`valid_ip`) ou hostname válido! Além disso, na saída JSON (`L2787`), imprime `$custom_ip` **não sanitizado** em vez de `$clean_ip`.
  2. **Reescrita de `mwan3.$mw.track_ip` em interfaces `family=ipv6` (`L2775-L2780`)**: itera sobre TODAS as seções `=interface` do `mwan3` (sem checar `family`) e grava IPs IPv4 (`get_configured_ping_track_ips` só retorna IPv4), sobrescrevendo `track_ip` de qualquer interface IPv6 do `mwan3`!
  3. **Ignora `ARK_ROOT` em `L2774`, `L2782-L2784`**: testa `[ -f /etc/config/mwan3 ]` e executa `/usr/sbin/mwan3 restart` no host.
- **Confronto com upstream:** `mwan3` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/usr/sbin/mwan3track` L224): `mwan3track` usa `ping -4`/`ping -6` conforme `option family` da interface; colocar `track_ip` IPv4 em interface `family=ipv6` faz o tracker falhar permanentemente.
- **Sugestão (`L3-P2-208`):** validar `custom_ip` (IP ou FQDN RFC 1123), filtrar `family != ipv6` ao gravar `track_ip` IPv4 no `mwan3`, retornar `$clean_ip` no JSON e guardar `mwan3 restart` com `[ -z "${ARK_ROOT:-}" ]`.
  - Antes (`network.sh:L2766-L2787`):
    ```sh
    if [ "$target" = "custom" ] && [ -n "$custom_ip" ]; then
        clean_ip="$(printf '%s' "$custom_ip" | tr -cd 'a-zA-Z0-9.:_-' | cut -c1-64)"
        uci -q set equipe_dashboard.main.ping_custom_ip="$clean_ip"
    ...
    for mw in $(uci -q show mwan3 2>/dev/null | grep '=interface' | cut -d. -f2 | cut -d= -f1); do
        uci -q delete "mwan3.$mw.track_ip" 2>/dev/null || true
    ...
    printf '{"ok":true,"target":"%s","custom_ip":"%s","track_ips":"%s"}\n' \
        "$(json_escape "$target")" "$(json_escape "$custom_ip")" "$(json_escape "$track_ips")"
    ```
  - Depois:
    ```sh
    clean_ip=""
    if [ "$target" = "custom" ] && [ -n "$custom_ip" ]; then
        clean_ip="$(printf '%s' "$custom_ip" | tr -cd 'a-zA-Z0-9.:_-' | cut -c1-64)"
        valid_ip "$clean_ip" || printf '%s' "$clean_ip" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$' || { echo 'Alvo de ping invalido' >&2; return 2; }
        uci -q set equipe_dashboard.main.ping_custom_ip="$clean_ip"
    ...
    for mw in $(uci -q show mwan3 2>/dev/null | grep '=interface$' | cut -d. -f2 | cut -d= -f1); do
        [ "$(uci -q get "mwan3.$mw.family" 2>/dev/null || echo ipv4)" = "ipv6" ] && continue
        uci -q delete "mwan3.$mw.track_ip" 2>/dev/null || true
    ...
    [ -z "${ARK_ROOT:-}" ] && [ -x /usr/sbin/mwan3 ] && [ -x /etc/init.d/mwan3 ] && /etc/init.d/mwan3 enabled 2>/dev/null && /usr/sbin/mwan3 restart >/dev/null 2>&1 || true
    printf '{"ok":true,"target":"%s","custom_ip":"%s","track_ips":"%s"}\n' \
        "$(json_escape "$target")" "$(json_escape "$clean_ip")" "$(json_escape "$track_ips")"
    ```
  - Impacto: impede corrupção de interfaces IPv6 no `mwan3` com `track_ip` IPv4 e garante resposta JSON coerente com o valor sanitizado salvo.

#### `handle_network` › `sync-ipv6-firewall` (`network.sh:L2789-L2792`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `sync_ipv6_selective_firewall` e imprime `ok`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control sync-ipv6-firewall`.
- **Chamadores reais e ordem:** CLI/scripts internos.
- **Auditoria de engenharia:** Wrapper de 2 linhas (análise completa em `sync_ipv6_selective_firewall()`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `ipv6-status` (`network.sh:L2793-L2795`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `get_ipv6_status`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ipv6-status` (read-only).
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L878`.
- **Auditoria de engenharia:** Wrapper de 1 linha.
- **Confronto com upstream:** N/A.

#### `handle_network` › `ipv6-mode-set` (`network.sh:L2796-L2799`) — Nota: A
- **O que faz e papel arquitetural:** Delega a `set_ipv6_mode "$2"` e invalida o cache LAN (`ark-lan-cache*`).
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ipv6-mode-set <ipv4_only|dual_stack|selective|nptv6|ipv6_only|ipv6_clat|restore_clat>`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L960`.
- **Auditoria de engenharia:** Mesmo detalhe de `system-network-mode-set`: `rm -f` em `L2798` mascara um eventual retorno não-zero de `set_ipv6_mode` (embora hoje `set_ipv6_mode` use `exit`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `ipv6-relay-toggle` (`network.sh:L2800-L2803`) — Nota: A
- **O que faz e papel arquitetural:** Delega a `set_ipv6_relay "${2:-0}"` e invalida `ark-lan-cache*`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ipv6-relay-toggle <0|1|true|false>`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L1085`.
- **Auditoria de engenharia:** Limpo (mesma observação de preservação de `$?` antes de `rm -f`).
- **Confronto com upstream:** N/A.

#### `handle_network` › `ipv6-device-toggle` (`network.sh:L2804-L2806`) — Nota: S
- **O que faz e papel arquitetural:** Delega diretamente a `toggle_ipv6_device "$2" "${3:-0}"`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ipv6-device-toggle <MAC> <0|1|2|ipv4_only|dual_stack|ipv6_only>`.
- **Chamadores reais e ordem:** CLI/testes (UI hoje usa `device-save` em `devices.sh`).
- **Auditoria de engenharia:** Wrapper de 1 linha.
- **Confronto com upstream:** N/A.

#### `handle_network` › `ipv6-disable-full` (`network.sh:L2807-L2812`) — Nota: B
- **O que faz e papel arquitetural:** Cria backup de limpeza (`cleanup_backup`), muda o modo IPv6 para `ipv4_only`, invalida o cache LAN e emite JSON `{status, backup}`.
- **Contrato / forma correta de chamar:** `equipe-dashboard-control ipv6-disable-full`.
- **Chamadores reais e ordem:** `src/modules/network_modals.js:L858`.
- **Auditoria de engenharia:** `set_ipv6_mode "ipv4_only" >/dev/null 2>&1` (`L2809`) descarta tanto stdout/stderr quanto o código de retorno de `set_ipv6_mode`, reportando `"status":"ok"` mesmo se falhar.
- **Confronto com upstream:** POSIX Shell Command Language (`https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html` §2.8.2 Exit Status): ignorar o status de retorno de `set_ipv6_mode` produz falso positivo (`status: ok`) em caso de falha.
- **Sugestão:** propagar erro de `set_ipv6_mode` antes de emitir sucesso.
  - Antes (`network.sh:L2809-L2811`):
    ```sh
    set_ipv6_mode "ipv4_only" >/dev/null 2>&1
    rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
    printf '{"status":"ok","backup":"%s"}\n' "$(json_escape "$backup")"
    ```
  - Depois:
    ```sh
    set_ipv6_mode "ipv4_only" >/dev/null || return $?
    rm -f "${ARK_ROOT}/tmp/ark-lan-cache"* 2>/dev/null || true
    printf '{"status":"ok","backup":"%s"}\n' "$(json_escape "$backup")"
    ```
  - Impacto: elimina falso positivo quando `set_ipv6_mode ipv4_only` falhar.

---

# 2. `root/usr/lib/ark/modules/network_ipv6_mwan.sh`

`Funções encontradas: 32 | Funções auditadas: 32/32`

### `autowan_can_convert()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L16-L50`) — Nota: B
- **O que faz e papel arquitetural:** Valida se uma porta LAN (`2..4`, `lan2..lan4`) pode ser convertida pelo Auto-WAN sem causar lockout administrativo, protegendo `1`/`lan1`/`port1` como porta mestre de resgate e exigindo Wi-Fi ativo ou outra porta LAN com link ativo.
- **Contrato / forma correta de chamar:** `autowan_can_convert <port>`. Retorna `0` (permitido) ou `1` (protegido).
- **Chamadores reais e ordem:** `network.sh:L1745` (`autowan-can-convert` <- `ark-autowan-daemon:L277,L356`).
- **Auditoria de engenharia:**
  1. **Mesmo falso positivo de Wi-Fi ativo (`L23`)**: `uci -q show wireless | grep -q "\.disabled='0'"` ignora se o rádio pai (`wifi-device`) está `disabled='1'` (mesma falha de `_ark_check_lan_lockout:L23` — achado `L3-P1-201`).
  2. **Detecção `swconfig` hardcoded para `1 2 3 4` (`L29-L36`) e DSA para `lan1 lan2 lan3 lan4` (`L41-L45`)**: não usa `ark_port_discover_all` nem `/sys/class/net` com `${ARK_ROOT}`; em roteadores DSA com portas `eth0`/`eth2`/`port2` ou >4 portas LAN, ignora portas extras. Em `L42-L43`, lê `/sys/class/net/$iface/operstate` sem `2>/dev/null` no `cat`.
- **Confronto com upstream:** OpenWrt `wifi-scripts` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`) e `netifd/wireless.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/wireless.c`): `wifi-device.disabled='1'` desliga todos os VIFs daquele rádio, sobrepondo `wifi-iface.disabled='0'`.
- **Sugestão (`L3-P1-201`):** substituir o `grep "\.disabled='0'"` por checagem conjunta rádio + VIF e usar `read -r` sem fork `cat`.
  - Antes (`network_ipv6_mwan.sh:L23-L25`, `L43`):
    ```sh
    if uci -q show wireless | grep -q "\.disabled='0'"; then
        return 0
    fi
    ...
    [ "$(cat "/sys/class/net/$iface/operstate")" = "up" ] && dsa_lan_links=$((dsa_lan_links + 1))
    ```
  - Depois:
    ```sh
    local w_sec w_dis r_dev r_dis _st
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
        w_dis="$(uci -q get "wireless.$w_sec.disabled" 2>/dev/null || echo 0)"
        r_dev="$(uci -q get "wireless.$w_sec.device" 2>/dev/null || true)"
        r_dis="$( [ -n "$r_dev" ] && uci -q get "wireless.$r_dev.disabled" 2>/dev/null || echo 0 )"
        [ "$w_dis" != "1" ] && [ "$r_dis" != "1" ] && return 0
    done
    ...
    read -r _st < "/sys/class/net/$iface/operstate" 2>/dev/null && [ "$_st" = "up" ] && dsa_lan_links=$((dsa_lan_links + 1))
    ```
  - Impacto: impede conversão de porta LAN com risco de lockout quando o rádio Wi-Fi está desligado.

### `get_physical_wan_dev()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L52-L91`) — Nota: A
- **O que faz e papel arquitetural:** Resolve o dispositivo/porta WAN física nativa do roteador, delegando preferencialmente para `ark_port_native_wan_dev()` (`port_topology.sh:L316`) com fallback para `ark_board_switch_wan_port` (`swconfig`), `/etc/board.json`, UCI e `/sys/class/net`.
- **Contrato / forma correta de chamar:** `get_physical_wan_dev` (sem args). Emite nome do netdev (ou número da porta `swconfig`) em stdout.
- **Chamadores reais e ordem:** `network.sh:L736,L840,L1758`, `network_ipv6_mwan.sh:L95,L284,L405`.
- **Auditoria de engenharia:** POSIX `ash` limpo, boa delegação para `ark_port_native_wan_dev()`. Ressalva menor no fallback (`L61-L84`): lê `/etc/board.json` e `/sys/class/net/*` sem `${ARK_ROOT:-}` (no caminho normal `port_topology.sh` já é carregado na `L14`, então o fallback raramente executa).
- **Confronto com upstream:** Schema `/etc/board.json` OpenWrt (`network.wan.device` em 21.02+/24.10/25.12 e `network.wan.ports[0]` em bridges/switches) está correto.

### `autowan_can_convert_wan_json()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L93-L149`) — Nota: C
- **O que faz e papel arquitetural:** Avalia se a porta WAN física pode ser convertida em porta LAN extra (verificando carrier físico, existência de outra WAN e acesso LAN garantido) e retorna JSON.
- **Contrato / forma correta de chamar:** `autowan_can_convert_wan_json` (sem args).
- **Chamadores reais e ordem:** `network.sh:L1754` (`autowan-can-convert-wan` <- `src/modules/render.js:L630`).
- **Auditoria de engenharia:**
  1. **BUG REAL em `L102` (`swconfig dev switch0 port 5 get link`)**: porta **`5` hardcoded** em vez de usar `$wan_dev` (`get_physical_wan_dev` já retornou o número correto da porta WAN via `ark_board_switch_wan_port` na `L95`!)! Em roteadores `swconfig` com WAN na porta `0`/`1`/`4`, reporta carrier de uma porta LAN errada (mesma classe de bug de `L3-P0-208`).
  2. **Variável `p` não declarada `local` (`L128`)** e mesma falha de detecção de Wi-Fi ativo (`L124` ignora `wifi-device.disabled='1'`).
  3. **Falta `json_escape`** em `$wan_dev` (`L147-L148`) e regex `^wan[2-9]$` (`L114`) ignora `wan10+` e não verifica `auto=0`/`disabled=1`.
- **Confronto com upstream:** OpenWrt `board_detect` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/board_detect`) e `switch_configuration` (`https://openwrt.org/docs/guide-user/network/switch_configuration`): `board.json` define `switch.*.ports[@.role="wan"].num` por placa, não fixo em `5`.
- **Sugestão (`L3-P0-208` / complemento):**
  - Antes (`network_ipv6_mwan.sh:L101-L104`):
    ```sh
    if is_swconfig; then
        if swconfig dev switch0 port 5 get link 2>/dev/null | grep -q "link:up"; then
            carrier="true"
        fi
    ```
  - Depois:
    ```sh
    if is_swconfig; then
        if [ -n "$wan_dev" ] && swconfig dev switch0 port "$wan_dev" get link 2>/dev/null | grep -q "link:up"; then
            carrier="true"
        fi
    ```
  - Impacto: evita leitura de link de porta física errada em placas `swconfig`.

### `system_network_mode_get()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L151-L205`) — Nota: B
- **O que faz e papel arquitetural:** Lê o modo operacional do roteador (`router`, `ap`, `hub`), backhaul mesh (`cable`/`air`), IPs/gateway/DNS da LAN, IP de resgate (`rescue`), estado do DHCP e se existe ao menos um SSID Wi-Fi efetivamente ativo (verificando `wifi-iface` e `wifi-device`).
- **Contrato / forma correta de chamar:** `system_network_mode_get` (sem args). Emite JSON em stdout.
- **Chamadores reais e ordem:** `network.sh:L1925` (`system-network-mode-get` <- `src/modules/system.js:L2386`).
- **Auditoria de engenharia:**
  1. **Lógica de detecção de `wifi_enabled` (`L191-L201`) é exemplar** (checa tanto `wifi-iface.disabled` quanto `wifi-device.disabled`!), embora o regex `sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'` em `L192` **ignore seções anônimas `cfgXXXXXX` ou `@wifi-iface[N]`** se o UCI emitir colchetes (no OpenWrt `uci show` exibe `wireless.default_radio0=wifi-iface` ou `wireless.@wifi-iface[0]=wifi-iface`; quando anônima com `@` e `[]`, `L192` **pula a seção** e reporta `wifi_enabled=false` mesmo com Wi-Fi ligado!).
  2. **FALTA DE `json_escape` EM TODOS OS 13 CAMPOS STRING (`L203-L204`)**: `$mode`, `$role`, `$backhaul`, `$cur_mesh_id`, `$master_ip`, `$lan_proto`, `$lan_ip`, `$current_ip`, `$lan_mask`, `$lan_gw`, `$current_gw`, `$lan_dns`, `$rescue_ip` são interpolados crus! Em especial `$cur_mesh_id` e `$lan_dns` (pode conter múltiplos espaços/valores) podem quebrar o JSON se contiverem `"` ou `\`.
- **Confronto com upstream:** OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`: seções anônimas são exibidas por `uci show` como `wireless.@wifi-iface[0]=wifi-iface`) e JSON RFC 8259 (`https://www.rfc-editor.org/rfc/rfc8259.txt`: strings JSON exigem escape de `"` e `\`).
- **Sugestão (`L3-P2-209`):** ampliar o regex de `L192` para incluir seções anônimas `@wifi-iface[N]` e aplicar `json_escape` em todos os campos string de `L203-L204`.
  - Antes (`network_ipv6_mwan.sh:L192`, `L203-L204`):
    ```sh
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
    ...
    printf '{"mode":"%s",...,"mesh_id":"%s",...,"dns":"%s",...}\n' \
        "$mode" ... "$cur_mesh_id" ... "$lan_dns" ...
    ```
  - Depois:
    ```sh
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
    ...
    printf '{"mode":"%s",...,"mesh_id":"%s",...,"dns":"%s",...}\n' \
        "$(json_escape "$mode")" ... "$(json_escape "$cur_mesh_id")" ... "$(json_escape "$lan_dns")" ...
    ```
  - Impacto: corrige detecção de `wifi_enabled` em configurações OpenWrt com seções anônimas e impede quebra do JSON por caracteres especiais em `mesh_id`/`lan_dns`.

### `system_network_mode_set()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L207-L492`) — Nota: C
- **O que faz e papel arquitetural:** Converte o equipamento entre Modo Roteador (`router`), Ponto de Acesso/Dumb AP (`ap`) e Switch L2 HUB (`hub`), criando/removendo interface de resgate (`network.rescue`), movendo a porta WAN para/de `br-lan` (`swconfig`/DSA), ajustando DHCP/odhcpd/firewall/mwan3/SQM/UPnP/nlbwmon/Wi-Fi.
- **Contrato / forma correta de chamar:**
  - Modo AP/HUB: `system_network_mode_set <ap|hub> <dhcp|static> [ap_ip|hub_wifi_policy] [ap_mask] [ap_gw] [ap_dns] [hub_wifi_policy]`.
  - Modo Router: `system_network_mode_set router [router_dhcp_enabled=0|1]`.
- **Chamadores reais e ordem:** `network.sh:L1929` (`system-network-mode-set` <- `src/modules/system.js:L2686-L2704,L2810-L2811`). Ordem dos argumentos casa exatamente com o contrato (`['system-network-mode-set', 'hub', 'dhcp', wifiPolicy]` -> `$2=dhcp`, `$3=wifiPolicy`; `static` -> `$3=ip`, `$4=mask`, `$5=gw`, `$6=dns`, `$7=wifiPolicy`).
- **Auditoria de engenharia:**
  1. **AUSÊNCIA TOTAL DE VALIDAÇÃO DE `ap_ip`, `ap_mask`, `ap_gw`, `ap_dns` (`L261-L266`)**: se o usuário enviar IP/máscara/gateway inválido via RPC, grava lixo em `network.lan.*` e causa perda total de acesso à LAN (salvo pela `rescue`, se `br-lan` ainda subir).
  2. **VIOLAÇÃO GRAVE DE PRESERVAÇÃO DE ESTADO + PERDA DE CONFIGURAÇÃO AO VOLTAR PARA `router` (`L268-L280`, `L346-L372`, `L433-L488`)**:
     - Ao entrar em `ap`/`hub` (`L268-L280`), **apaga** `network.lan.{ipaddr,netmask,gateway,dns}` e `dhcp.lan.{dhcpv4,dhcpv6,ra,ndp}` **sem salvar snapshot `saved_pre_ap_*`**.
     - Em modo `hub` (`L346-L355`), executa `stop` e **`disable`** permanente em `sqm`, `miniupnpd`, `nlbwmon`, `odhcpd` e `equipe-traffic-history`, e zera `bridge-nf-call-iptables` (sysctls), **sem salvar o estado anterior**!
     - Ao voltar para `router` (`L434-L488`):
       - **NÃO restaura** `dhcp.lan.dhcpv6='server'`, `dhcp.lan.ra='server'` (apagados em `L278-L279`), deixando o roteador **sem SLAAC/DHCPv6 na LAN** após sair de AP/HUB mesmo estando em `dual_stack`!
       - **Força `/etc/init.d/odhcpd enable && start` (`L483-L484`)** mesmo se o modo IPv6 era `ipv4_only`!
       - **NÃO reabilita** `sqm`, `miniupnpd` ou `nlbwmon` caso estivessem ativos antes do modo `hub`!
       - **Duplica `rescue` na zona `firewall.lan.network` (`L255`)** se chamado 2x seguidas (usa `uci add_list` sem checar `firewall_zone_has_network`), enquanto `L444` usa `del_list` (que só remove 1 ocorrência se não repetido? `uci del_list` remove todas as ocorrências iguais, mas o risco de duplicata durante `ap`/`hub` persiste).
       - **Não respeita `ARK_ROOT`** em `L329-L331`, `L346-L358`, `L392-L394`, `L482-L488` (desliga/reinicia serviços no host fora de sandbox).
  3. **Regex de `wifi-iface` em `L366` (`[a-zA-Z0-9_]*`)**: ao aplicar `hub_wifi_policy=off|on`, **ignora seções anônimas `@wifi-iface[N]`** — deixando SSIDs Wi-Fi ligados mesmo quando o usuário selecionou "Desligar Wi-Fi no modo HUB"!
  4. **Injeção/variáveis não usadas (`SC2034`)**: `has_5`, `item`, `new_v1` declaradas em `L208` nunca são usadas.
  5. **Interface `rescue` em `swconfig` (`L247`)**: usa `eth0.1` hardcoded, mas se `network.lan` for uma bridge `br-lan` (que inclui `eth0.1` + Wi-Fi), colocar `network.rescue.ifname='eth0.1'` impede acesso ao IP de resgate via Wi-Fi e conflita com `eth0.1` já escravizada na bridge `br-lan`! Deveria usar `br-lan` ou `$(uci -q get network.lan.device || echo br-lan)`.
- **Confronto com upstream:** `netifd/bridge.c` (`https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/bridge.c` L51-L59): opções `igmp_snooping`, `stp`, `forward_delay` no `config device` `br-lan` em `L341-L343` estão corretas. Porém no Linux kernel, atribuir IP a uma porta escrava de bridge (`eth0.1` dentro de `br-lan`) é antipadrão conhecido que falha em receber pacotes destinados à bridge.
- **Sugestão (`L3-P0-210`, `L3-P1-211`):**
  - Problema 1 (`L3-P0-210`): validar `ap_ip`, `ap_mask`, `ap_gw`, `ap_dns` com `valid_ipv4` antes de mutar `network.lan`; corrigir regex `L366` para incluir `@wifi-iface[N]`; e usar `br-lan` para `network.rescue` em vez de `eth0.1`.
  - Problema 2 (`L3-P1-211`): salvar snapshot `saved_pre_ap_*` (`lan_ip`, `lan_mask`, `dhcp_ra`, `dhcp_v6`, `dhcp_ndp`, estado de `sqm`/`miniupnpd`/`nlbwmon`/`odhcpd`) antes de entrar em `ap`/`hub` e restaurar exatamente o estado prévio ao voltar para `router`.
  - Antes (`network_ipv6_mwan.sh:L261-L266`, `L366`):
    ```sh
    if [ "$ap_ip_proto" = "static" ] && [ -n "$ap_ip" ]; then
        uci -q set network.lan.proto='static'
        uci -q set network.lan.ipaddr="$ap_ip"
    ...
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([a-zA-Z0-9_]*\)=wifi-iface$/\1/p'); do
    ```
  - Depois:
    ```sh
    if [ "$ap_ip_proto" = "static" ]; then
        valid_ipv4 "$ap_ip" && valid_ipv4 "$ap_mask" || { echo 'IP/Mascara estatica invalida para modo AP/HUB' >&2; return 2; }
        [ -z "$ap_gw" ] || valid_ipv4 "$ap_gw" || { echo 'Gateway invalido para modo AP/HUB' >&2; return 2; }
        if [ -n "$ap_dns" ]; then
            for _d in $(printf '%s' "$ap_dns" | tr ',' ' '); do
                valid_ip "$_d" || { echo "DNS invalido: $_d" >&2; return 2; }
            done
        fi
    fi
    ...
    for w_sec in $(uci -q show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.=]*\)=wifi-iface$/\1/p'); do
    ```
  - Impacto: evita perda de acesso por IP inválido, garante desligamento real do Wi-Fi no modo HUB em seções anônimas e restaura IPv6/SLAAC + serviços ao voltar ao modo roteador.

### `restore_ipv6_firewall_rules()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L494-L542`) — Nota: C
- **O que faz e papel arquitetural:** Garante `wan6` na zona WAN do firewall e recria as regras essenciais `Allow-ICMPv6-Input`, `Allow-ICMPv6-Forward` e `Allow-DHCPv6` quando ausentes (após sair de `ipv4_only`).
- **Contrato / forma correta de chamar:** `restore_ipv6_firewall_rules` (sem args). Não faz `uci commit firewall`.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L649` (`enable_ipv6_dual_stack`).
- **Auditoria de engenharia:**
  1. **BUG REAL P0 EM `Allow_DHCPv6` (`L536-L537`) — `src_ip='fc00::/6'` QUEBRA DHCPv6 EM ISPs COM SERVIDOR EM ENDEREÇO GLOBAL OU FORA DE `fc00::/6`**:
     - `L536-L537` define `src_ip='fc00::/6'` e `dest_ip='fc00::/6'` (cópia do firewall **obsoleto do OpenWrt 19.07**, que foi explicitamente **corrigido no OpenWrt 21.02/22.03/23.05/24.10/25.12** via issue `openwrt/openwrt#5066`!).
     - No `firewall4` upstream (`openwrt-24.10` / `openwrt-25.12`), a regra `Allow-DHCPv6` usa **APENAS `option dest_ip 'fe80::/10'`** e **SEM `src_ip`**!
     - Por quê? `fc00::/6` cobre `fc00::`–`ffff::` (ULA + `fe80::/10` + multicast), **EXCLUINDO endereços globais unicast (`2000::/3`)**. Diversos BRAS/CMTS/ONTs de ISPs (especialmente via DHCPv6 relay) enviam respostas DHCPv6 (UDP 546) a partir do endereço GUA (`2804:...` / `2001:...`) para o link-local (`fe80::...`) do roteador. Com `src_ip='fc00::/6'`, o `fw4` **descarta todas as respostas DHCPv6-PD do provedor**, deixando o cliente sem prefixo IPv6 após um ciclo `ipv4_only -> dual_stack`!
  2. **Duplicação de regras se o nome da seção for anônimo (`L501`, `L515`, `L530`)**: em OpenWrt stock (`firewall.config`), `Allow-ICMPv6-Input`, `Allow-ICMPv6-Forward` e `Allow-DHCPv6` são seções **anônimas** (`@rule[N]`), não nomeadas `firewall.Allow_ICMPv6_Input`. Checar apenas `uci get firewall.Allow_ICMPv6_Input` faz com que `enable_ipv6_dual_stack()` crie regras duplicadas no primeiro uso (e depois `disable_ipv6_full()` apaga todas por `family=ipv6`).
  3. **Regra `Allow-MLD` (`icmp_type` 130/131/132/143) não é restaurada**: `disable_ipv6_full():L1879-L1883` deleta **TODAS** as regras `family='ipv6'` (incluindo `Allow-MLD` do stock), mas `restore_ipv6_firewall_rules()` nunca recria `Allow-MLD`.
- **Confronto com upstream:**
  - OpenWrt `firewall4` stock (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall` L54-L64): `# see https://github.com/openwrt/openwrt/issues/5066` — usa `option dest_ip fe80::/10`, `option dest_port 546`, `option family ipv6`, **sem `src_ip`**, e inclui `Allow-MLD` (`L65-L76`).
  - OpenWrt 19.07 legado (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/config/firewall/files/firewall.config` L59-L66): era a versão antiga com `fc00::/6`, removida exatamente por quebrar ISPs reais.
  - RFC 8415 (`https://www.rfc-editor.org/rfc/rfc8415.txt` §7.2 / §16): clientes recebem DHCPv6 em UDP 546 no endereço link-local (`fe80::/10`), mas a origem pode variar em cenários de relay/unicast.
- **Sugestão (`L3-P0-211`):**
  - Problema: `src_ip='fc00::/6'` + `dest_ip='fc00::/6'` bloqueia DHCPv6-PD de ISPs cujo servidor responde com origem GUA (`2000::/3`), e não restaura `Allow-MLD`.
  - Antes (`network_ipv6_mwan.sh:L530-L541`):
    ```sh
    if [ -z "$cur_dhcpv6" ]; then
        uci -q set firewall.Allow_DHCPv6=rule
        uci -q set firewall.Allow_DHCPv6.name='Allow-DHCPv6'
        uci -q set firewall.Allow_DHCPv6.src='wan'
        uci -q set firewall.Allow_DHCPv6.proto='udp'
        uci -q set firewall.Allow_DHCPv6.src_ip='fc00::/6'
        uci -q set firewall.Allow_DHCPv6.dest_ip='fc00::/6'
        uci -q set firewall.Allow_DHCPv6.dest_port='546'
        uci -q set firewall.Allow_DHCPv6.family='ipv6'
        uci -q set firewall.Allow_DHCPv6.target='ACCEPT'
    fi
    ```
  - Depois:
    ```sh
    if ! uci -q show firewall 2>/dev/null | grep -q "\.name='Allow-DHCPv6'"; then
        uci -q set firewall.Allow_DHCPv6=rule
        uci -q set firewall.Allow_DHCPv6.name='Allow-DHCPv6'
        uci -q set firewall.Allow_DHCPv6.src='wan'
        uci -q set firewall.Allow_DHCPv6.proto='udp'
        uci -q set firewall.Allow_DHCPv6.dest_ip='fe80::/10'
        uci -q set firewall.Allow_DHCPv6.dest_port='546'
        uci -q set firewall.Allow_DHCPv6.family='ipv6'
        uci -q set firewall.Allow_DHCPv6.target='ACCEPT'
    fi
    ```
    E restaurar também `Allow-MLD` (`src=wan`, `proto=icmp`, `src_ip=fe80::/10`, `icmp_type` `130/0 131/0 132/0 143/0`, `family=ipv6`, `target=ACCEPT`) e checar existência por `.name='...'` antes de criar `Allow_ICMPv6_*`.
  - Impacto: resolve falha silenciosa de obtenção de prefixo DHCPv6-PD após reativar IPv6 em provedores com servidor GUA e evita duplicação de regras.

### `ark_ensure_ipv6_dhcpv6_client()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L544-L565`) — Nota: A
- **O que faz e papel arquitetural:** Garante que os pacotes `odhcp6c` e `odhcpd-ipv6only`/`odhcpd` estejam instalados (suportando `apk` em OpenWrt 25.12 e `opkg` em 19.07–24.10) e reinicia `network` se o proto handler `dhcpv6` ainda não estiver registrado no `netifd`.
- **Contrato / forma correta de chamar:** `ark_ensure_ipv6_dhcpv6_client` (sem args). Respeita `ARK_ROOT` (`L545` faz retorno imediato em sandbox).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L569` (`enable_ipv6_dual_stack`).
- **Auditoria de engenharia:** Dual package manager (`apk` + `opkg`) limpo e seguro, boa proteção contra `ARK_ROOT`. Ponto menor: em `L562`, se `odhcp6c` acabou de ser instalado, o `(sleep 2; /etc/init.d/network restart &)` roda em background enquanto `enable_ipv6_dual_stack()` e `set_ipv6_mode()` ainda vão rodar `/etc/init.d/network reload` 1 segundo depois — pode causar corrida leve entre `reload` e `restart` apenas na 1ª instalação de `odhcp6c`.
- **Confronto com upstream:** `odhcp6c` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.sh`) registra o handler `dhcpv6` em `/lib/netifd/proto/dhcpv6.sh`, e `netifd` só descobre novos proto scripts após `network restart` (não `reload`). Correto!

### `enable_ipv6_dual_stack()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L567-L662`) — Nota: C
- **O que faz e papel arquitetural:** Ativa IPv6 dual-stack global (remove sysctl disable, configura `wan.ipv6=1`, `wan6` `dhcpv6`, `ula_prefix`, `lan.ip6assign=64`, `dhcp.lan` server/relay + RFC 9096 + RA flags/intervals, firewall, DNS LAN IPv6 e AdGuard).
- **Contrato / forma correta de chamar:** `enable_ipv6_dual_stack` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1585,L1599,L1613,L1647,L1670` (`set_ipv6_mode`), `doctor.sh:L945`, `ezsetup.sh:L1561`.
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — `ark_sync_rfc9096_odhcpd` (`L624` -> `common.sh:L1818-L1828`) grava `dhcp.odhcpd.piodir`, que é IGNORADO no OpenWrt 24.10 (onde a opção se chama `piofolder`), além de `ra_useleasetime='0'` que NÃO EXISTE no `odhcpd` 24.10 nem 25.12!**
     - Verificado no código-fonte upstream exato de `odhcpd/src/config.c`:
       - **OpenWrt 24.10** (commit `b14cf98c914d`, `2025-10-02`): `ODHCPD_ATTR_PIOFOLDER = { .name = "piofolder" }` (`config.c:L224`). **NÃO reconhece `piodir`!** Se `dhcp.odhcpd.piofolder` não estiver definido, `config.ra_piofolder_fd < 0` e **a persistência RFC 9096 de prefixos antigos (stale PIO deprecation após reconexão PPPoE) fica COMPLETAMENTE DESATIVADA no OpenWrt 24.10!**
       - **OpenWrt 25.12** (commit `5d7be43f8b9d`, `2026-06-29`): renomeou `piofolder` para `piodir` (`config.c:L234`) e migra em `odhcpd.defaults`.
       - Em **ambas** as versões (24.10 e 25.12), `ra_useleasetime` não existe em `iface_attrs[]` (opção ignorada).
       - Os valores `max_preferred_lifetime='45m'` (2700s) e `max_valid_lifetime='90m'` (5400s) em `ark_sync_rfc9096_odhcpd` estão **100% aderentes à RFC 9096 §4** (`ND_PREFERRED_LIMIT = 2700s`, `ND_VALID_LIMIT = 5400s`).
  2. **BUG REAL P1 — `ra_maxinterval=60` + `ra_mininterval=20` em `L627-L628` (com default `ra_lifetime = 3 * 60 = 180s`) vs RFC 4861 / RFC 8106 e bateria Wi-Fi**:
     - RFC 4861 §6.2.1 (`MinRtrAdvInterval <= 0.75 * MaxRtrAdvInterval`, `AdvDefaultLifetime = 3 * MaxRtrAdvInterval`): `20 <= 45` é matematicamente válido na RFC 4861, mas enviar RAs multicast a cada 20–60s acorda clientes móveis Wi-Fi (iOS/Android) em sleep até 10x mais que o default `odhcpd` (`maxinterval=600`, `mininterval=200`). Além disso, com `ra_default=1` (`L626`), o roteador anuncia rota default IPv6 na LAN **mesmo quando a WAN6 não tem prefixo público nem conectividade IPv6**, causando blackhole IPv6/Happy Eyeballs lento em clientes quando a operadora é IPv4-only! (O padrão seguro OpenWrt é `ra_default=0` — anunciar rota default apenas quando houver prefixo público válido na WAN; `ra_default=1` só faz sentido em `nptv6` ou cenários de túnel local).
  3. **BUG REAL P1 — ULA hardcoded não-aleatória (`L603`) viola RFC 4193 §3.2**: fallback `ula="fd73:0192:0168::/48"` usa Global ID fixo idêntico em todos os roteadores ARK do mundo! A RFC 4193 §3.2 estabelece *"They MUST NOT be assigned sequentially or with well-known numbers"* (causa colisão direta em VPNs site-to-site / WireGuard / ZeroTier entre dois ARK Routers). O próprio OpenWrt gera ULA randômica via `hexdump -vn 5 -e '"fd" 1/1 "%02x:" 2/2 "%x:"' /dev/urandom` (`12_network-generate-ula`).
  4. **BUG REAL P1 — Inconsistência no modo `relay=1` (`L612-L619` vs `set_ipv6_relay:L1719` vs `ark_sync_lan_ipv6_dns:L901`)**:
     - Quando `relay=1`, `L613` define `dhcp.lan.dhcpv6='relay'` e `L616` apaga `dhcp.wan.dhcpv6`. Porém **44 linhas depois (`L657`)**, `enable_ipv6_dual_stack()` chama `ark_sync_lan_ipv6_dns no_restart`, que **sobrescreve incondicionalmente `dhcp.lan.dhcpv6='server'` (`L901`)**! Logo, `L613` é imediatamente anulada por `L657`!
  5. **Hardcoded `feca:e2a2` (`L635`)**: resquício específico de uma operadora/prefixo de laboratório de um usuário específico (`*feca:e2a2*`) embutido em código de produção!
  6. **Ignora `ARK_ROOT`** em `sysctl -w` (`L573-L575`) e `/etc/init.d/odhcpd` (`L659-L660`). E em `L591-L592` grava tanto `wan6.device='@wan'` quanto `wan6.ifname='@wan'` (legado).
- **Confronto com upstream:**
  - `odhcpd` 24.10 (`https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` L224, L1756) vs 25.12 (`https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` L234).
  - RFC 9096 §4 (`https://www.rfc-editor.org/rfc/rfc9096.txt` L410-L412): `ND_PREFERRED_LIMIT = 2700s (45m)`, `ND_VALID_LIMIT = 5400s (90m)`.
  - RFC 4861 §6.2.1 (`https://www.rfc-editor.org/rfc/rfc4861.txt` L2269-L2373).
  - RFC 4193 §3.2 (`https://www.rfc-editor.org/rfc/rfc4193.txt` L210-L243) e OpenWrt `12_network-generate-ula` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/uci-defaults/12_network-generate-ula`).
- **Sugestão (`L3-P0-212`, `L3-P1-212`, `L3-P1-213`):**
  - Problema 1 (`L3-P0-212`): compatibilidade `piodir` (25.12) vs `piofolder` (24.10) no `odhcpd` — detectar suporte no binário/config ou gravar `piofolder` em 24.10 (quando `odhcpd.defaults` usa `piofolder` ou `strings /usr/sbin/odhcpd` contém `piofolder`) e `piodir` em 25.12 (evitando que 24.10 fique sem depreciação RFC 9096!).
  - Problema 2 (`L3-P1-212`): gerar ULA aleatória RFC 4193 em `L603` em vez de `fd73:0192:0168::/48`; usar `ra_default='0'` no `dual_stack` (só `1` quando houver ULA+NPTv6 ou túnel local); não chamar `ark_sync_lan_ipv6_dns` para atropelar `dhcpv6=relay` quando `relay=1` (ou alinhar ambos no padrão `dhcpv6=server` + `ra/ndp=relay` com justificativa clara).
  - Antes (`network_ipv6_mwan.sh:L602-L605`, `L626`):
    ```sh
    else
        ula="fd73:0192:0168::/48"
    fi
    ...
    uci -q set dhcp.lan.ra_default='1'
    ```
  - Depois:
    ```sh
    else
        if [ -r /dev/urandom ] && command -v hexdump >/dev/null 2>&1; then
            ula="$(hexdump -vn 5 -e '"fd" 1/1 "%02x:" 2/2 "%04x:"' /dev/urandom):/48"
        else
            ula="fd73:0192:0168::/48"
        fi
    fi
    ...
    # ra_default=0 evita anunciar rota default IPv6 sem prefixo GUA ativo (previne blackhole Happy Eyeballs)
    uci -q set dhcp.lan.ra_default='0'
    ```
  - Impacto: ativa de fato RFC 9096 PIO persistence no OpenWrt 24.10, elimina colisão de ULA entre roteadores ARK e evita blackhole IPv6 quando o ISP não entrega prefixo público.

### `ark_reconcile_dhcp_v6only_devices()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L664-L695`) — Nota: A
- **O que faz e papel arquitetural:** Sincroniza dispositivos marcados com tag DHCP `ark_v6only` (RFC 8925 Option 108) em `/etc/config/dhcp` para seções `equipe_devices.device_<MAC>` com `ip_protocol=ipv6_only`, garantindo que o firewall seletivo e o NAT64 Jool reconheçam todos os clientes IPv6-only mesmo se configurados apenas via DHCP.
- **Contrato / forma correta de chamar:** `ark_reconcile_dhcp_v6only_devices` (sem args). Respeita `UCI_CONFIG_DIR` e `ARK_ROOT`. Retorna `0`.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1013` (`sync_ipv6_selective_firewall`), `doctor.sh:L1485,L1519`.
- **Auditoria de engenharia:** POSIX `ash` limpo, todas as variáveis `local`, idempotente (`changed=1` só faz commit quando altera), não roda em modo `ipv4_only`. Observação menor: `L675` usa `awk '{print toupper($1)}'` (caso `dhcp.$h_sec.mac` seja uma lista de múltiplos MACs, só reconcilia o primeiro).
- **Confronto com upstream:** RFC 8925 (`https://www.rfc-editor.org/rfc/rfc8925.txt`, Option 108 `V6ONLY_WAIT = 1800s`, configurado por `devices.sh:L2109`).

### `ark_has_per_device_ipv6_only()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L697-L715`) — Nota: S
- **O que faz e papel arquitetural:** Predicado rápido que retorna `0` se existir ao menos 1 dispositivo com `ip_protocol=ipv6_only` em `equipe_devices` ou tag `ark_v6only` em `dhcp`, ou `1` caso contrário.
- **Contrato / forma correta de chamar:** `ark_has_per_device_ipv6_only` (sem args). Exit code `0` (sim) ou `1` (não).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L750` (`ark_sync_nat64_jool`).
- **Auditoria de engenharia:** POSIX `ash` exemplar, `local` em todas as variáveis, respeita `ARK_ROOT`, sem efeitos colaterais, saída precoce no primeiro match.
- **Confronto com upstream:** N/A.

### `ark_sync_ipv6_doh_fastfail()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L717-L742`) — Nota: B
- **O que faz e papel arquitetural:** Cria/remove regra de firewall `ARK-FastFail-LAN-DoH-Relay-v6` que faz `REJECT` imediato nas portas TCP/UDP 443 e 853 para resolvers públicos IPv6 Cloudflare/Google (incluindo `2606:4700:4700::64`/`::6400`) quando IPv6 está ativo e DoH não está habilitado.
- **Contrato / forma correta de chamar:** `ark_sync_ipv6_doh_fastfail` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L758` (`ark_sync_nat64_jool`) — **NOTA DE FLUXO:** só é chamada quando `need_nat64=1`! Quando `need_nat64=0` (ex.: usuário volta de `ipv6_only` para `ipv4_only` ou desabilita todos os devices `ipv6_only` e liga `dns_doh_enabled=1`), `ark_sync_nat64_jool` entra no `else` (`L785`) e **nunca chama `ark_sync_ipv6_doh_fastfail()` para remover a regra `firewall.ark_doh_v6_fix`**!
- **Auditoria de engenharia:**
  1. **BUG REAL P1 — Regra órfã permanente (`L738-L741` é código morto quando `need_nat64=0`)**: uma vez que o usuário ative `ipv6_only` (ou 1 device `ipv6_only`), `firewall.ark_doh_v6_fix` bloqueia acesso HTTPS/QUIC (porta 443!) a `1.1.1.1`/`8.8.8.8` IPv6 (`https://1.1.1.1`, DoH do Chrome/Firefox/iOS/Android) — e quando o usuário volta para `dual_stack` ou ativa `dns_doh_enabled=1`, `ark_sync_ipv6_doh_fastfail()` **nunca mais é chamada**, deixando o bloqueio de DoH/443 IPv6 preso no firewall para sempre!
  2. **Efeito colateral inesperado em `dual_stack` com 1 device `ipv6_only`**: a regra aplica `src='lan'` (a LAN **inteira**, sem filtrar por `@ipv6_only_macs`!), bloqueando DoH IPv6 para **todos** os dispositivos dual-stack da casa só porque 1 dispositivo usa `ipv6_only`.
- **Confronto com upstream:** `firewall4` (`fw4.uc`): `proto='tcp udp'`, `dest_port='443 853'`, `dest_ip` list, `family='ipv6'`, `target='REJECT'` — sintaxe UCI válida no fw4 e fw3.
- **Sugestão (`L3-P1-214`):** chamar `ark_sync_ipv6_doh_fastfail` também no ramo `else` de `ark_sync_nat64_jool` (ou limpar `firewall.ark_doh_v6_fix` quando `need_nat64=0`), e limitar o `REJECT` apenas quando `cur_mode=ipv6_only` ou apenas aos MACs `ipv6_only` (não à LAN toda).
  - Antes (`network_ipv6_mwan.sh:L785-L794`):
    ```sh
    else
        if [ -z "${ARK_ROOT:-}" ] && command -v jool >/dev/null 2>&1; then
            jool instance remove "ark_nat64" >/dev/null 2>&1 || true
        fi
        rm -f "$nat64_sh" 2>/dev/null || true
    ```
  - Depois:
    ```sh
    else
        if [ -n "$(uci -q get firewall.ark_doh_v6_fix 2>/dev/null || true)" ]; then
            uci -q delete firewall.ark_doh_v6_fix 2>/dev/null || true
            uci commit firewall 2>/dev/null || true
        fi
        if [ -z "${ARK_ROOT:-}" ] && command -v jool >/dev/null 2>&1; then
            jool instance remove "ark_nat64" >/dev/null 2>&1 || true
        fi
        rm -f "$nat64_sh" 2>/dev/null || true
    ```
  - Impacto: evita bloqueio permanente de DoH/443 IPv6 na LAN após sair de `ipv6_only`.

### `ark_sync_nat64_jool()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L744-L795`) — Nota: A
- **O que faz e papel arquitetural:** Provisiona ou remove a instância NAT64 stateful Jool (`ark_nat64`, modo `--netfilter`, `--pool6 64:ff9b::/96`, `lowest-ipv6-mtu 1280`) via script persistente `/etc/ark/ark_nat64.sh` + `firewall.ark_nat64` include (`fw4_compatible='1'` quando `is_fw4`).
- **Contrato / forma correta de chamar:** `ark_sync_nat64_jool` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1039,L1043,L1579,L1663,L1680,L1763`, `doctor.sh:L1486,L1520`.
- **Auditoria de engenharia:**
  - **Respeita o guardrail `AL-ARK-014` (`L772`)**: confere explicitamente `jool -i ark_nat64 instance status 2>/dev/null | grep -Eq '^[[:space:]]*Running[[:space:]]*$'` em vez de confiar no exit code `0` do `jool` (verificado no upstream `NICMx/Jool` `src/usr/argp/wargp/instance.c:L350-L361`: `IHS_DEAD` imprime `"Dead\n"` e retorna `0`!).
  - **Respeita dual-firewall (`L782`)**: usa `is_fw4 && uci -q set firewall.ark_nat64.fw4_compatible='1'`.
  - **Respeita dual-package-manager (`L760-L764`)**: `apk add` / `opkg install` de `kmod-jool-netfilter jool-tools-netfilter` protegido por `[ -z "${ARK_ROOT:-}" ]`.
  - Ressalvas menores: (1) ver `ark_sync_ipv6_doh_fastfail` órfão no `else` (`L3-P1-214`); (2) se `jool` não conseguir ser instalado porque falta `apk update`/`opkg update`, falha silenciosamente (ao contrário de `ark_ensure_ipv6_dhcpv6_client` que tenta `update` em fallback); (3) em `L774`, `lowest-ipv6-mtu 1280` é o default da Jool (RFC 6146/7915), defini-lo explicitamente é boa prática defensiva.
- **Confronto com upstream:**
  - Jool docs (`https://nicmx.github.io/Jool/en/usr-flags-instance.html`, `https://nicmx.github.io/Jool/en/usr-flags-global.html`) e código (`https://raw.githubusercontent.com/NICMx/Jool/master/src/usr/argp/wargp/instance.c` L320-L365): flags `--netfilter`, `--pool6 64:ff9b::/96`, `global update lowest-ipv6-mtu 1280` e saída `Running`/`Dead` 100% corretos.
  - RFC 6146 (`https://www.rfc-editor.org/rfc/rfc6146.txt`, Well-Known Prefix `64:ff9b::/96` da RFC 6052) e RFC 7915 (`https://www.rfc-editor.org/rfc/rfc7915.txt`, MTU mínimo IPv6 1280): conformes.

### `ark_sync_lan_ipv6_dns()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L797-L920`) — Nota: B
- **O que faz e papel arquitetural:** Sincroniza `dhcp.lan.dns` (RDNSS via RA + DHCPv6), `dhcp.lan.dns_service=1` e `dhcp.lan.ra_pref64` (RFC 8781) no `odhcpd`, priorizando o ULA local do roteador em modos Dual-Stack/Seletivo/NPTv6 e DNS64 Cloudflare (`2606:4700:4700::64/::6400` + `ra_pref64=64:ff9b::/96`) no modo global `ipv6_only`.
- **Contrato / forma correta de chamar:** `ark_sync_lan_ipv6_dns [no_restart]`.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L657,L1046,L1592,L1606,L1629,L1664,L1737`, `doctor.sh:L1305,L1327,L1342,L1488,L2855`, `system.sh:L1191,L1570`, `root/etc/hotplug.d/iface/15-ark-ipv6-hygiene:L45`.
- **Auditoria de engenharia:**
  1. **Sobrescreve `dhcp.lan.dhcpv6='server'` mesmo quando `equipe_dashboard.ipv6.relay='1'` (`L901-L905`)**: se o usuário habilitou modo Relay (`enable_ipv6_dual_stack:L613` setou `dhcpv6=relay`), `ark_sync_lan_ipv6_dns` força `dhcpv6=server` e apaga `dhcp.wan.dhcpv6=relay`. Embora `set_ipv6_relay:L1719` propositalmente use `dhcpv6=server` + `ra/ndp=relay` (para garantir RDNSS/ULA local), o conflito direto entre `enable_ipv6_dual_stack:L613` (`dhcpv6=relay`) e `ark_sync_lan_ipv6_dns:L901` (`dhcpv6=server`) causa escrita desnecessária em flash em toda execução.
  2. **Detecção de `ula_ip6` no fallback `L863`**: `case "$ula_pfx" in fd*::/*|FD*::/*) ula_ip6="${ula_pfx%%/*}1" ;;` assume que `ula_pfx` sempre termina em `::/48` (ex.: `fd73:0192:0168::/48` -> `fd73:0192:0168::1`). Se `ula_pfx` for `fd12:3456:789a:1::/64` funciona (`...::1`), mas se for `fd12:3456:789a:0001:0:0:0:0/64` (sem `::` imediatamente antes de `/`), gera `...01` (inválido!). Checar `*::/*` garante validade (e é o que o `case` já faz: `fd*::/*` casa com `::` em qualquer posição antes de `/` — se for `fd12::1/64`, gera `fd12::11`!). Usar `case "$ula_pfx" in fd*:*::/*|FD*:*::/*)` + `valid_ipv6 "$ula_ip6"`.
  3. **Idempotência boa (`L897-L899`)**: evita `uci commit` e restart do `odhcpd` quando nada mudou (protege flash SPI).
  4. **Boas práticas de segurança/validação**: filtra `fe80::`, `::1`, `ff*` e valida via `valid_ipv6` (`L844-L847`).
- **Confronto com upstream:**
  - `odhcpd/src/config.c` (`https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` L142-L171 em `openwrt-24.10`; `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` L160-L186 em `openwrt-25.12`): `dns_service`, `dns` list, `ra_pref64`.
  - RFC 8106 (`https://www.rfc-editor.org/rfc/rfc8106.txt` §5.1, RDNSS option type 25) e RFC 8781 (`https://www.rfc-editor.org/rfc/rfc8781.txt` §4, PREF64 option type 38, `64:ff9b::/96`): conformes.
- **Sugestão (`L3-P1-212` / complemento):** alinhar `enable_ipv6_dual_stack:L613` (`dhcpv6='server'` quando `relay=1`, como em `set_ipv6_relay:L1719`, eliminando conflito com `L901`) e validar `$ula_ip6` em `L863` para não gerar IPv6 inválido em prefixos que não terminem em `::/`.
  - Antes (`network_ipv6_mwan.sh:L861-L865`):
    ```sh
    ula_pfx="$(uci -q get network.globals.ula_prefix || true)"
    case "$ula_pfx" in
        fd*::/*|FD*::/*) ula_ip6="${ula_pfx%%/*}1" ;;
    esac
    ```
  - Depois:
    ```sh
    ula_pfx="$(uci -q get network.globals.ula_prefix || true)"
    case "$ula_pfx" in
        fd*::/*|FD*::/*)
            case "${ula_pfx%%/*}" in
                *::) ula_ip6="${ula_pfx%%/*}1" ;;
            esac
            valid_ipv6 "$ula_ip6" || ula_ip6=""
            ;;
    esac
    ```
  - Impacto: evita gerar endereço RDNSS IPv6 inválido a partir de prefixos ULA não terminados em `::/` e elimina reescrita redundante de `dhcp.lan.dhcpv6` em flash no modo relay.

### `ark_release_per_device_ipv6_only_dhcp()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L922-L955`) — Nota: A
- **O que faz e papel arquitetural:** Quando o usuário muda o modo global para `ipv4_only`, libera dispositivos que estavam bloqueados em IPv4 (`ip=ignore` / `tag=ark_v6only`) no DHCP, restaurando `saved_v4_ip` se existir (ou removendo a entrada sintética `dhcp.@host`), e registra `saved_ip_protocol=ipv6_only`.
- **Contrato / forma correta de chamar:** `ark_release_per_device_ipv6_only_dhcp` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1569` (`set_ipv6_mode ipv4_only`).
- **Auditoria de engenharia:** Excelente cuidado com preservação de estado (`saved_v4_ip`, `saved_ip_protocol=ipv6_only`), evita lockout de dispositivos `ipv6_only` ao desligar IPv6 global. Ponto menor: `L937` testa `[ "$cur_tag" = "ark_v6only" ]` por igualdade exata — se o host tiver múltiplas tags (como `ark_reconcile_dhcp_v6only_devices:L671` já prevê com `*" ark_v6only "*`), não casa e deixa o device sem IPv4!
- **Confronto com upstream:** `dnsmasq.init` (`dhcp.@host[].tag` pode ser lista separada por espaço).
- **Sugestão:** trocar `[ "$cur_tag" = "ark_v6only" ]` por `case " $cur_tag " in *" ark_v6only "*) ... ;; esac`.

### `clean_ipv6_selective_firewall()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L957-L993`) — Nota: A
- **O que faz e papel arquitetural:** Remove a tabela nftables `inet ark_ipv6_selective` (e legadas `netdev ark_ipv6_*`) no `fw4`, ou chains `ARK_IPV6_SEL`/`ARK_IPV4_BLK`/`ARK_IPV4_BLK_IN` no `fw3`, apaga scripts `/etc/ark/ark_ipv6_selective.*` e remove o include UCI `firewall.ark_ipv6_selective`.
- **Contrato / forma correta de chamar:** `clean_ipv6_selective_firewall` (sem args). Usa `is_fw4` / `is_fw3`.
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1038,L1056,L1166,L1568,L1649,L1672`.
- **Auditoria de engenharia:** Boa aderência a dual-firewall (`is_fw4`/`is_fw3`), idempotente. Ressalva menor: `L961-L989` executa `nft`/`iptables`/`ip6tables` no host sem checar `[ -z "${ARK_ROOT:-}" ]`, e `L992` faz `uci commit firewall` mesmo quando `firewall.ark_ipv6_selective` nem existia (desgaste desnecessário de flash).
- **Confronto com upstream:** `nftables` (`nft delete table inet ...`) e `iptables`/`ip6tables` compatíveis.

### `sync_ipv6_selective_firewall()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L995-L1234`) — Nota: B
- **O que faz e papel arquitetural:** Compila e aplica atomicamente (`nft -c -f` + `mv -f` + `nft -f` no `fw4`, ou script `ip6tables`/`iptables` no `fw3`) o controle de acesso IPv6/IPv4 por MAC (`selective`, `blocked_macs`, `ipv6_only_macs` com DNS64 cirúrgico via DNAT IPv6 para `2606:4700:4700::64`) e registra include persistente no UCI `firewall`.
- **Contrato / forma correta de chamar:** `sync_ipv6_selective_firewall` (sem args).
- **Chamadores reais e ordem:** `network.sh:L2790`, `network_ipv6_mwan.sh:L1593,L1607,L1630,L1761`, `devices.sh:L2258`, `doctor.sh:L1487`.
- **Auditoria de engenharia:**
  1. **Padrão exemplar de validação atômica `nft -c -f` + `mv -f` (`L1141-L1146`)** e de tabela isolada `table inet ark_ipv6_selective` (não polui `inet fw4`).
  2. **BUG REAL P1 — Validação de MAC ausente antes de interpolar no arquivo `.nft` / `.sh` (`L1020`, `L1079-L1089`, `L1181-L1214`)**: `m` é lido de `equipe_devices.$s.mac` sem passar por `valid_mac_anycase`! Um único MAC malformado em `equipe_devices` faz `nft -c -f` falhar (quebrando **todo** o filtro IPv6 seletivo de todos os clientes) e no ramo `fw3` (`L1181`, `L1191`, `L1212-L1214`) gera **command injection** ao ser escrito sem aspas no shell script `/etc/ark/ark_ipv6_selective.sh` que é executado logo em seguida (`/bin/sh "$apply_sh"` em `L1228`)!
  3. **BUG REAL P1 — Falha de paridade `fw3` (`L1163-L1233`) + execução de `nft` sob `ARK_ROOT` (`L1137-L1156`)**:
     - Em `fw4` (`L1137-L1156`), executa `"$nft_bin" -c -f` e `"$nft_bin" -f` mesmo quando `ARK_ROOT` está definido (em sandbox macOS onde não há `nft`, retorna erro 1 e aborta!).
     - Em `fw3` (`L1173-L1226`), **não implementa bloqueio de `INPUT` (DNS v6 / RS / DHCPv6 547)** nem **DNS64 cirúrgico** para `ipv6_only_macs` (apenas `FORWARD` + bloqueio IPv4), e no `fw4` `L1094-L1095` o DNAT DNS64 só funciona em IPv6 e assume que o cliente não usa DNS local IPv6 do roteador na porta 53 com endereço link-local/ULA que precise de `masquerade` (o `L1099` faz `ip6 saddr fc00::/7 ip6 daddr 2606:4700:4700::64 masquerade` — **correto** para origem ULA, mas se o cliente enviar consulta DNS64 a partir de GUA para o ULA do roteador, o `dnat` muda `daddr` para `2606:4700:4700::64` mantendo `saddr=GUA` e a resposta volta via WAN6, o que funciona desde que conntrack reverse-DNAT reescreva a volta; porém **quebra** quando o cliente tem endereço **link-local `fe80::`** como origem da consulta DNS para o `fe80::` do roteador — `L1099` não faz masquerade de `fe80::/10`!).
  4. **Sobrescrita do arquivo temporário sem `$$` (`L1050`)**: `tmp_nft="${ARK_ROOT:-}/tmp/ark_ipv6_selective.nft"` tem nome fixo (em vez de `.$$.tmp`), vulnerável a colisão se chamada sem lock (ex.: de `doctor.sh` + hotplug).
- **Confronto com upstream:** `nftables` (`https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`: `type filter hook forward priority filter - 4` avalia antes de `inet fw4 forward` que tem `priority filter` = 0, evitando bypass por `flow offload @ft` na chain `forward` do `fw4` — excelente detalhe técnico!). `fw4.uc` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` L3500-L3528) exige `type=script` + `fw4_compatible='1'`, corretamente definido em `L1158-L1160`.
- **Sugestão (`L3-P1-215`):**
  - Problema: MAC não validado antes de gravar em `.nft`/`.sh` (risco de quebra do `nft -c` e injeção no script `fw3`), nome fixo em `/tmp`, e `fe80::/10` não coberto no `postrouting_dns64` masquerade.
  - Antes (`network_ipv6_mwan.sh:L1020-L1021`, `L1050`, `L1099`):
    ```sh
    m="$(uci -q get "equipe_devices.$s.mac" | tr 'A-F' 'a-f')"
    [ -n "$m" ] || continue
    ...
    tmp_nft="${ARK_ROOT:-}/tmp/ark_ipv6_selective.nft"
    ...
    printf '\t\tmeta nfproto ipv6 ip6 saddr fc00::/7 ip6 daddr 2606:4700:4700::64 masquerade\n'
    ```
  - Depois:
    ```sh
    m="$(uci -q get "equipe_devices.$s.mac" | tr 'A-F' 'a-f')"
    valid_mac_anycase "$m" || continue
    ...
    tmp_nft="${ARK_ROOT:-}/tmp/ark_ipv6_selective.$$.tmp"
    ...
    printf '\t\tmeta nfproto ipv6 ip6 saddr { fc00::/7, fe80::/10 } ip6 daddr 2606:4700:4700::64 masquerade\n'
    ```
  - Impacto: elimina injeção de comandos no `fw3`, previne quebra global do `nft` por registro corrompido e corrige DNAT DNS64 quando o cliente consulta via link-local `fe80::`.

### `ark_has_multi_wan()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1236-L1250`) — Nota: A
- **O que faz e papel arquitetural:** Conta interfaces `wan[0-9]*` (excluindo `wan6`, `auto=0`, `disabled=1`, `proto=none/dhcpv6`, sem `device/ifname`) e retorna `0` se houver `>= 2` WANs ativas.
- **Contrato / forma correta de chamar:** `ark_has_multi_wan` (sem args). Exit code `0` (>= 2 WANs) ou `1` (< 2 WANs).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1255` (`sync_nptv6_firewall`).
- **Auditoria de engenharia:** POSIX `ash` limpo, todas as variáveis `local`, é a implementação **mais completa** de contagem de WANs do módulo (única que verifica `disabled=1` além de `auto=0`). Poderia ser reutilizada por `mwan3_toggle`, `autowan-policy-set`, `ensure_mwan3_ark_config` e `mwan3_sync_lifecycle` para eliminar 4 duplicações divergentes. Detalhe menor: não exclui `device=@*` (alias) nem `wan2_6`/`wan16` (o regex `wan[0-9]*` aceita `wan6` que é excluído, ok).
- **Confronto com upstream:** N/A.

### `sync_nptv6_firewall()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1252-L1262`) — Nota: C
- **O que faz e papel arquitetural:** Ativa `firewall.<wan_zone>.masq6=1` quando `ark_has_multi_wan` é verdadeiro (ou remove `masq6` em Single-WAN) para o modo IPv6 denominado `"nptv6"`.
- **Contrato / forma correta de chamar:** `sync_nptv6_firewall` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1614` (`set_ipv6_mode nptv6`) e `L2038` (`ensure_mwan3_ark_config`).
- **Auditoria de engenharia:**
  1. **INCOMPATIBILIDADE SILENCIOSA COM `fw3` (OpenWrt 19.07–21.02) (`L1256`)**: `option masq6 '1'` **NÃO EXISTE no `firewall3`**! Conferido no código-fonte upstream `openwrt/firewall3/zones.c:L75-L78,L715` (`if (zone->masq && handle->family == FW3_FAMILY_V4)`): o `fw3` não tem `masq6` e ignora a opção silenciosamente! Em OpenWrt 19.07–21.02, ativar modo `"nptv6"` não aplica NAT66 nem NPTv6 nenhum.
  2. **Divergência conceitual com RFC 6296 (NPTv6 vs NAT66 stateful)**: o modo chama-se `"NPTv6 Inteligente"`, mas `fw4` `masq6=1` implementa **NAT66 stateful (`masquerade` em `srcnat_wan`)** — conforme `firewall4/templates/zone-masq.uc`, e **não** NPTv6 stateless (RFC 6296, que exigiria `ip6 saddr` prefix translation 1:1 sem port translation). Funcionalmente `masq6=1` no `fw4` resolve multi-WAN IPv6 com ULA na LAN (inclusive sem exigir prefixo `/64` idêntico entre ISPs), mas o código deve verificar `is_fw4` e informar erro/fallback caso `is_fw3`.
- **Confronto com upstream:**
  - `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc` L353-L359 e `zone-masq.uc`): `masq6=1` gera `meta nfproto ipv6 masquerade` (NAT66 stateful).
  - `firewall3` (`https://raw.githubusercontent.com/openwrt/firewall3/master/zones.c` L75-L78, L715): `masq6` inexistente.
  - RFC 6296 (`https://www.rfc-editor.org/rfc/rfc6296.txt`): NPTv6 é tradução stateless de prefixo 1:1.
- **Sugestão (`L3-P1-216`):**
  - Problema: `sync_nptv6_firewall()` grava `masq6=1` sem checar `is_fw4`; no `fw3` falha silenciosamente sem tradução IPv6.
  - Antes (`network_ipv6_mwan.sh:L1254-L1261`):
    ```sh
    if [ -n "$zone" ]; then
        if ark_has_multi_wan; then
            uci -q set "firewall.$zone.masq6=1"
        else
            uci -q delete "firewall.$zone.masq6"
        fi
        uci commit firewall
    fi
    ```
  - Depois:
    ```sh
    if [ -n "$zone" ]; then
        if ark_has_multi_wan; then
            if is_fw4; then
                uci -q set "firewall.$zone.masq6=1"
            else
                logger -t ark-ipv6 "Aviso: masq6/NAT66 requer firewall4 (fw4); em fw3 configure ip6tables -t nat MASQUERADE."
            fi
        else
            uci -q delete "firewall.$zone.masq6"
        fi
        uci commit firewall
    fi
    ```
  - Impacto: evita falha silenciosa em OpenWrt legado `fw3` e deixa explícita a dependência de `fw4`.

### `clean_nptv6_firewall()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1264-L1270`) — Nota: A
- **O que faz e papel arquitetural:** Remove `firewall.<wan_zone>.masq6` e faz `uci commit firewall`.
- **Contrato / forma correta de chamar:** `clean_nptv6_firewall` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1570,L1586,L1600,L1648,L1671,L2028`.
- **Auditoria de engenharia:** POSIX limpo. Melhoria menor: só chamar `uci commit firewall` se `masq6` estava efetivamente definido (evita 1 escrita de flash desnecessária em cada troca de modo IPv6).
- **Confronto com upstream:** N/A.

### `save_pre_clat_state()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1272-L1292`) — Nota: S
- **O que faz e papel arquitetural:** Captura snapshot idempotente (somente se ainda não estiver em `ipv6_clat` e sem `saved_clat_prev_mode`) do modo IPv6 anterior e das opções `network.wan.{defaultroute,peerdns,metric}` e `dhcp.lan.ignore` usando sentinela `__unset__`.
- **Contrato / forma correta de chamar:** `save_pre_clat_state` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1354` (`sync_ipv6_clat_tunnel`) e `L1669` (`set_ipv6_mode ipv6_clat`).
- **Auditoria de engenharia:** Exemplar em preservação de estado: POSIX limpo, todas as variáveis `local`, idempotente (não sobrescreve snapshot original em re-chamadas), usa sentinela `__unset__` para distinguir ausência de valor.
- **Confronto com upstream:** Aderente ao padrão `saved_*` exigido por `.agents/rules/10-spec-driven-governance.md` e `scripts/audit_state_preservation.py`.

### `ark_register_cloudflare_warp_v6()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1294-L1350`) — Nota: C
- **O que faz e papel arquitetural:** Provisiona uma conta/par de chaves WireGuard gratuita na API não-oficial do Cloudflare WARP (`https://api.cloudflareclient.com/v0a2158/reg`) para usar como túnel IPv4-over-IPv6 (`ipv6_clat`), salvando `warp_privkey`, `warp_v4_addr`, `warp_peer_pub`, `warp_endpoint` em `equipe_dashboard.ipv6`.
- **Contrato / forma correta de chamar:** `ark_register_cloudflare_warp_v6` (sem args). Retorna `0` (registrado) ou `1` (falha -> aciona fallback `464xlat`).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1360` (`sync_ipv6_clat_tunnel`).
- **Auditoria de engenharia:**
  1. **PERMISSÃO DE ARQUIVO COM CHAVE PRIVADA WIREGUARD (`L1344-L1348`)**: grava `warp_privkey` (chave privada WireGuard) em `/etc/config/equipe_dashboard` **SEM garantir `chmod 600 /etc/config/equipe_dashboard`** (em OpenWrt stock `/etc/config/*` nasce `0644`, legível por qualquer usuário/serviço não-root ou leitura UCI pelo `rpcd`!). Além disso, `equipe_dashboard` está listado em `acl.d/luci-app-equipe-dashboard.json:L42` com permissão de leitura UCI!
  2. **Dependência frágil de endpoint proprietário hardcoded (`L1318`, `L1325-L1326`)**: `api.cloudflareclient.com/v0a2158/reg`, `peer_pub="bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="` e `ep_v6="2606:4700:d0::a29f:c001"` não são APIs públicas documentadas; `v0a2158` pode ser descontinuada pela Cloudflare a qualquer momento — o fallback automático para `464xlat` em `L1338` mitiga corretamente o risco em hardware real.
  3. **Incompatibilidade de `uclient-fetch --header` no OpenWrt 19.07–23.05 (`L1320`)**: embora `--post-data` exista em todas as branches `19.07`..`25.12` e `--header` exista no `uclient-fetch` a partir do **OpenWrt 24.10** (`rev=88ae8f208dd3`) e **25.12** (`rev=daad21fa2c17`) (`openwrt/uclient` `uclient-fetch.c:L568,L675`), a flag `--header` está **ausente no OpenWrt 19.07–23.05** (`rev=51e16ebffc74` / `007d94546749`). Portanto, em roteadores 19.07–23.05 sem `curl`, o comando `L1320` falha silenciosamente e cai no fallback `464xlat`.
  4. **Instalação `apk add`/`opkg install` sem `update` (`L1301-L1307`)**: se o cache local de pacotes estiver vazio (padrão pós-reboot em OpenWrt porque `/var/opkg-lists` fica em `tmpfs`), a instalação de `wireguard-tools kmod-wireguard` falha sem tentar `apk update`/`opkg update`.
- **Confronto com upstream:** `wireguard.sh` OpenWrt (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh`): formato de chave privada e endereço `/32` compatíveis. `uclient-fetch`: `--header` presente em 24.10/25.12 (`https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` L568, L675) e ausente em 19.07–23.05 (`https://raw.githubusercontent.com/openwrt/uclient/007d94546749/uclient-fetch.c`).
- **Sugestão (`L3-P1-217`):**
  - Problema: chave privada WireGuard salva em `/etc/config/equipe_dashboard` sem `chmod 600` (e legível por `rpcd` UCI), além de `uclient-fetch --header` indisponível no OpenWrt 19.07–23.05 e `opkg/apk` sem fallback `update`.
  - Antes (`network_ipv6_mwan.sh:L1343-L1349`):
    ```sh
    uci -q set equipe_dashboard.ipv6=ipv6
    uci -q set "equipe_dashboard.ipv6.warp_privkey=$priv_k"
    ...
    uci commit equipe_dashboard
    ```
  - Depois:
    ```sh
    uci -q set equipe_dashboard.ipv6=ipv6
    uci -q set "equipe_dashboard.ipv6.warp_privkey=$priv_k"
    ...
    uci commit equipe_dashboard
    chmod 600 "${ARK_ROOT:-}/etc/config/equipe_dashboard" "${ARK_ROOT:-}/etc/config/network" 2>/dev/null || true
    ```
    E adicionar fallback `apk update`/`opkg update` em `L1303-L1305` (como já faz `ark_ensure_ipv6_dhcpv6_client`).
  - Impacto: protege a chave privada WireGuard no filesystem contra leitura por processos não-root.

### `sync_ipv6_clat_tunnel()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1352-L1480`) — Nota: B
- **O que faz e papel arquitetural:** Configura o túnel `network.ark_clat6` (via WireGuard Cloudflare Anycast IPv6 ou fallback RFC 6877 `464xlat`), configura PBR (`mark 0x1450`, tabela `5200`) para bypass de UDP P2P/STUN/Jogos pela WAN nativa (preservando Cone NAT/UPnP), e adiciona `ark_clat6` à zona WAN do firewall.
- **Contrato / forma correta de chamar:** `sync_ipv6_clat_tunnel` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1676` (`set_ipv6_mode ipv6_clat`).
- **Auditoria de engenharia:**
  1. **PBR com `fw4` (`L1427-L1455`) — conferido contra upstream `fw4.uc`:**
     - `ark_clat_p2p_udp` (`src='lan'`, `dest='*'`, `target='MARK'`, `set_mark='0x1450'`) -> `fw4.uc:L2680` coloca em `mangle_prerouting` (antes do roteamento, **CORRETO!**).
     - `ark_clat_p2p_out` (sem `src`, `dest='*'`, `target='MARK'`, `set_mark='0x1450'`) -> `fw4.uc:L2684` coloca em `mangle_output` (`type route hook output priority mangle`, que reavalia o roteamento no kernel após marcação — **CORRETO!**).
     - Regras UCI `network.ark_clat_local` (`mark=0x1450`, `lookup=main`, `suppress_prefixlength=0`, `priority=895`) e `network.ark_clat_p2p` (`priority=902`) conferem com `netifd/iprule.c:L61-L65`!
  2. **Bugs / pontos de atenção reais**:
     - `L1396`: no ramo fallback `464xlat`, configura `network.ark_clat6.metric=5`, **porém `464xlat.sh` upstream (`openwrt-24.10/package/network/ipv6/464xlat/files/464xlat.sh:L52`) adiciona a rota default com métrica HARDCODED `2048`** (`proto_add_ipv4_route "0.0.0.0" 0 "" "" 2048`), ignorando `metric=5` (funciona porque `L1463` seta `network.wan.defaultroute=0`, mas `metric=5` é enganoso/inefetivo no 464xlat).
     - `L1456-L1459`: muta `upnpd.config.external_iface='wan'` **sem salvar `saved_clat_upnp_ext_iface`** e `clean_ipv6_clat_tunnel()` **nunca restaura** `upnpd.config.external_iface`!
     - `L1355`: variável local `saved_defroute` é lida mas nunca usada.
     - `L1384-L1390`: instala `464xlat kmod-nat46` sem fallback `apk update`/`opkg update`, e se o pacote não existir no repositório, cria igualmente `network.ark_clat6` com `proto=464xlat` + desativa `network.wan.defaultroute=0` (`L1463`), **deixando o roteador completamente SEM ROTA DEFAULT IPv4 (blackout IPv4 total)!**
- **Confronto com upstream:**
  - `464xlat.sh` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/464xlat/files/464xlat.sh` L52, L104-L109): confirma `proto_add_ipv4_route "0.0.0.0" 0 "" "" 2048` e opções `ip6prefix`, `ip6addr`, `tunlink`, `zone`.
  - `wireguard.sh` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh` L20-L198): confirma `mtu`, `nohostroute=1`, `addresses`, `public_key`, `endpoint_host`, `endpoint_port`, `route_allowed_ips=1`, `persistent_keepalive=25`, `allowed_ips`.
  - `fw4.uc` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` L2675-L2685) e `netifd/iprule.c` (`L61-L65`).
- **Sugestão (`L3-P0-213`):**
  - Problema: no fallback `464xlat`, se `/lib/netifd/proto/464xlat.sh` continuar ausente após tentativa de instalação (roteador offline ou feed sem `464xlat`), `L1463` ainda desativa `network.wan.defaultroute=0`, causando blackout total de IPv4! Além disso, salvar `saved_clat_upnp_ext_iface` antes de `L1457`.
  - Antes (`network_ipv6_mwan.sh:L1384-L1391`):
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && [ ! -f /lib/netifd/proto/464xlat.sh ]; then
        if command -v apk >/dev/null 2>&1; then
            apk add 464xlat kmod-nat46 >/dev/null 2>&1 || true
        elif command -v opkg >/dev/null 2>&1; then
            opkg install 464xlat kmod-nat46 >/dev/null 2>&1 || true
        fi
    fi
    proto_xlat="464xlat"
    ```
  - Depois:
    ```sh
    if [ -z "${ARK_ROOT:-}" ] && [ ! -f /lib/netifd/proto/464xlat.sh ]; then
        if command -v apk >/dev/null 2>&1; then
            apk add 464xlat kmod-nat46 >/dev/null 2>&1 || { apk update >/dev/null 2>&1 || true; apk add 464xlat kmod-nat46 >/dev/null 2>&1; } || true
        elif command -v opkg >/dev/null 2>&1; then
            opkg install 464xlat kmod-nat46 >/dev/null 2>&1 || { opkg update >/dev/null 2>&1 || true; opkg install 464xlat kmod-nat46 >/dev/null 2>&1; } || true
        fi
        if [ ! -f /lib/netifd/proto/464xlat.sh ]; then
            echo "Modo ipv6_clat abortado: WARP indisponivel e pacote 464xlat nao instalado." >&2
            return 3
        fi
    fi
    ```
    *(E verificar `sync_ipv6_clat_tunnel || { clean_ipv6_clat_tunnel; return 3; }` em `set_ipv6_mode:L1676`.)*
  - Impacto: impede corte total de rota default IPv4 quando tanto WARP quanto `464xlat` falham.

### `clean_ipv6_clat_tunnel()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1482-L1558`) — Nota: A
- **O que faz e papel arquitetural:** Desmonta o túnel `ark_clat6`, regras PBR/firewall CLAT, DNS64 no dnsmasq, restaura `network.wan.{defaultroute,peerdns,metric}` e `dhcp.lan.ignore` a partir do snapshot `saved_clat_*` (respeitando `__unset__`), limpa metadados e executa teardown runtime (`ifdown`/`ip link del`/`ark_sync_clat_p2p_routes`).
- **Contrato / forma correta de chamar:** `clean_ipv6_clat_tunnel` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1566,L1584,L1598,L1612,L1646`.
- **Auditoria de engenharia:** Muito bem estruturada quanto à preservação de estado (`__unset__` em 4 chaves) e guarda `ARK_ROOT` em `L1553`. Ressalvas menores: (1) não restaura `upnpd.config.external_iface` alterado em `L1457`; (2) quando chamada a partir de modos que **nunca estiveram em CLAT** (`dual_stack -> selective`, `dual_stack -> nptv6`, `selective -> dual_stack`), sempre executa 4 `uci commit` (`network`, `dhcp`, `firewall`, `equipe_dashboard` em `L1548-L1551`) mesmo sem nada para limpar — desgaste evitável em flash NOR SPI (adicionar retorno precoce quando `ark_clat6` e `saved_clat_*` não existem).
- **Confronto com upstream:** N/A.

### `set_ipv6_mode()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1560-L1698`) — Nota: B
- **O que faz e papel arquitetural:** Máquina de estados que transiciona entre os 6 modos IPv6 (`ipv4_only`, `dual_stack`, `selective`, `nptv6`, `ipv6_only`, `ipv6_clat`) + `restore_clat`, coordenando limpeza, firewall, NAT64 Jool, DNS LAN IPv6, `odhcpd`, `dnsmasq`, `network` e `rpcd`.
- **Contrato / forma correta de chamar:** `set_ipv6_mode <ipv4_only|dual_stack|selective|nptv6|ipv6_only|ipv6_clat|restore_clat>`.
- **Chamadores reais e ordem:** `network.sh:L2797,L2809` e recursivamente em `L1691` (`restore_clat`).
- **Auditoria de engenharia:**
  1. **Guarda pré-ativação exemplar no `ipv6_only` (`L1635-L1645`)**: bloqueia a desativação do DHCPv4 caso `jool` não esteja disponível, evitando lockout de clientes! (Porém falta fallback `apk update`/`opkg update` antes de desistir.)
  2. **Bugs de transição / preservação de estado**:
     - Em `dual_stack` (`L1587`), `selective` (`L1601`), `nptv6` (`L1624`) e `ipv6_clat` (`L1673`): executa `uci -q delete dhcp.lan.ignore` **INCONDICIONALMENTE**, sem checar `ark_is_satellite_or_ap` (ao contrário de `ipv4_only:L1571` que checa `if ! ark_is_satellite_or_ap`)! Se um roteador em **Modo AP / Satélite / HUB** alterar o modo IPv6, **liga um servidor DHCPv4 rogue na rede!**
     - Em `ipv6_clat` (`L1670-L1676`): chama `enable_ipv6_dual_stack` (que roda `ark_sync_lan_ipv6_dns` e `odhcpd restart`) e depois `sync_ipv6_clat_tunnel` sem verificar o retorno de `sync_ipv6_clat_tunnel` (ver `L3-P0-213`).
     - Em `ipv4_only`/`dual_stack`/`selective`/`ipv6_only`/`ipv6_clat`: usa `exit 2`/`exit 3` em vez de `return` (`L1643`, `L1695`).
     - `L1580`, `L1594`, `L1608`, `L1631`, `L1665`, `L1681` recarregam `rpcd` em background (além de `network`, `firewall`, `dnsmasq`), todos protegidos por `[ -z "${ARK_ROOT:-}" ]` — bom!
- **Confronto com upstream:** `dnsmasq.init` (`https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init` L541: `dhcp.lan.ignore=1` passa `--no-dhcp-interface` desativando o servidor DHCPv4 na LAN).
- **Sugestão (`L3-P1-218`):**
  - Problema: `uci -q delete dhcp.lan.ignore` incondicional em `dual_stack`/`selective`/`nptv6`/`ipv6_clat` reativa DHCPv4 em modo AP/Satélite/HUB.
  - Antes (`network_ipv6_mwan.sh:L1587`, `L1601`, `L1624`, `L1673`):
    ```sh
    uci -q delete dhcp.lan.ignore
    ```
  - Depois:
    ```sh
    if ! ark_is_satellite_or_ap; then
        [ "$prev_v6" = "ipv6_only" ] && uci -q delete dhcp.lan.ignore
    fi
    ```
    (Mesma guarda já presente em `ipv4_only:L1571-L1573`, preservando também a escolha explícita do usuário de desligar DHCPv4 em modo Roteador!)
  - Impacto: evita ativar DHCP rogue em AP/HUB e preserva `dhcp.lan.ignore=1` configurado pelo usuário.

### `set_ipv6_relay()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1700-L1741`) — Nota: B
- **O que faz e papel arquitetural:** Ativa ou desativa o modo Cascata (`NDP Relay` + `RA Relay`) no `odhcpd`, validando incompatibilidade com `nptv6` e `ipv4_only`.
- **Contrato / forma correta de chamar:** `set_ipv6_relay <0|1|true|false>`.
- **Chamadores reais e ordem:** `network.sh:L2801` (`ipv6-relay-toggle` <- `src/modules/network_modals.js:L1085`).
- **Auditoria de engenharia:**
  1. **Validação incompleta (`L1705-L1712`)**: bloqueia `relay=1` em `nptv6` e `ipv4_only`, mas **permite ativar `relay=1` em `ipv6_only` e `ipv6_clat`**, o que quebra o modo `ipv6_only` (que exige `ra=server` para anunciar `ra_pref64=64:ff9b::/96` e DNS64 da LAN!).
  2. **Inconsistência com `enable_ipv6_dual_stack` (`L1719` vs `L613`)**: aqui configura `dhcp.lan.dhcpv6='server'` + `ra='relay'` + `ndp='relay'` (melhor, compatível com `ark_sync_lan_ipv6_dns`), enquanto `enable_ipv6_dual_stack:L613` grava `dhcpv6='relay'` e logo é sobrescrito.
  3. **Executa `/etc/init.d/odhcpd restart` sem guarda `ARK_ROOT` (`L1738`)** e usa `exit 2` (`L1707`, `L1711`).
  4. **Depende de `ark_sync_rfc9096_odhcpd` (`L1730`)**: herda o achado `L3-P0-212` (`piodir` vs `piofolder` no 24.10).
- **Confronto com upstream:** `odhcpd` (`https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/router.c` L872-L885 em `openwrt-24.10`): em modo `ra=relay`, `odhcpd` repassa RAs da interface `master=1` (`wan`) para `lan` sem injetar `ra_pref64` local (RFC 8781 `https://www.rfc-editor.org/rfc/rfc8781.txt`).
- **Sugestão (`L3-P1-213`):** bloquear `relay=1` também quando `mode` for `ipv6_only` ou `ipv6_clat`, trocar `exit 2` por `return 2` e proteger `L1738` com `[ -z "${ARK_ROOT:-}" ]`.
  - Antes (`network_ipv6_mwan.sh:L1705-L1712`, `L1738`):
    ```sh
    if [ "$state" = "1" ] && [ "$mode" = "nptv6" ]; then
        echo "O modo NDP Relay e incompativel com NPTv6 (NPTv6 exige Servidor Direto de ULA)" >&2
        exit 2
    fi
    if [ "$state" = "1" ] && [ "$mode" = "ipv4_only" ]; then
        echo "NDP Relay nao pode ser ativado no modo IPv4 Puro" >&2
        exit 2
    fi
    ...
    [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
    ```
  - Depois:
    ```sh
    if [ "$state" = "1" ]; then
        case "$mode" in
            nptv6|ipv4_only|ipv6_only|ipv6_clat)
                echo "NDP Relay incompativel com o modo IPv6 atual ($mode)" >&2
                return 2
                ;;
        esac
    fi
    ...
    [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/odhcpd ] && /etc/init.d/odhcpd restart >/dev/null 2>&1 || true
    ```
  - Impacto: impede quebra do anúncio `PREF64`/DNS64 no modo `ipv6_only` e respeita isolamento `ARK_ROOT`.

### `toggle_ipv6_device()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1743-L1765`) — Nota: B
- **O que faz e papel arquitetural:** Define a política IPv6 por dispositivo (`ipv4_only`, `dual_stack`, `ipv6_only`) em `equipe_devices`, ressincroniza o firewall seletivo e o NAT64 Jool.
- **Contrato / forma correta de chamar:** `toggle_ipv6_device <MAC> <0|1|2|ipv4_only|dual_stack|ipv6_only>`.
- **Chamadores reais e ordem:** `network.sh:L2805` (`ipv6-device-toggle`).
- **Auditoria de engenharia:**
  1. **Não garante existência de `/etc/config/equipe_devices`**: se o arquivo ainda não existir, `uci set equipe_devices...` falha silenciosamente (`-q`) e o comando imprime `ok` sem ter salvo nada! (`ark_reconcile_dhcp_v6only_devices:L681` faz `touch` antes, aqui esqueceu.)
  2. **Incompleto para `ipv6_only`**: diferentemente de `devices.sh:L2107-L2117`, `toggle_ipv6_device <MAC> ipv6_only` **não configura DHCP Option 108 (`tag=ark_v6only`)** no `dnsmasq`, então o cliente ainda recebe IPv4 via DHCP (que é depois bloqueado no firewall, causando timeout IPv4 em vez de failover rápido RFC 8925).
  3. Validação `valid_mac` (`L1746`) correta; usa `exit 2` em vez de `return 2`.
- **Confronto com upstream:** RFC 8925 (`https://www.rfc-editor.org/rfc/rfc8925.txt`, DHCPv4 Option 108 `IPv6-Only Preferred`) e OpenWrt UCI (`https://openwrt.org/docs/guide-user/base-system/uci`: `uci set <cfg>.<sec>=...` exige que `/etc/config/<cfg>` já exista).
- **Sugestão (`L3-P2-209` / complemento):** criar `${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}/equipe_devices` com `touch` antes do `uci set` (como já faz `ark_reconcile_dhcp_v6only_devices:L681`), trocar `exit 2` por `return 2` e sincronizar `tag=ark_v6only` para `ipv6_only`.
  - Antes (`network_ipv6_mwan.sh:L1746-L1757`):
    ```sh
    valid_mac "$mac" || { echo 'MAC invalido' >&2; exit 2; }
    ...
    uci -q set "equipe_devices.$name_section=device"
    ```
  - Depois:
    ```sh
    valid_mac "$mac" || { echo 'MAC invalido' >&2; return 2; }
    local cfg_dir="${UCI_CONFIG_DIR:-${ARK_ROOT:-}/etc/config}"
    mkdir -p "$cfg_dir" 2>/dev/null || true
    [ -f "$cfg_dir/equipe_devices" ] || touch "$cfg_dir/equipe_devices" 2>/dev/null || true
    uci -q set "equipe_devices.$name_section=device"
    ```
  - Impacto: impede falha silenciosa quando `/etc/config/equipe_devices` ainda não foi criado e garante propagação limpa de erro.

### `get_ipv6_status()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1767-L1846`) — Nota: B
- **O que faz e papel arquitetural:** Coleta o estado completo do subsistema IPv6 (modo, relay, masq6, clat_engine, wan6, prefixo delegado, IPv6/ULA da LAN, `filter_aaaa`, `odhcpd_active`, `jool_installed`, `nat64_active`, MACs permitidos/IPv6-only) e emite JSON.
- **Contrato / forma correta de chamar:** `get_ipv6_status` (sem args).
- **Chamadores reais e ordem:** `network.sh:L2794` (`ipv6-status` <- `src/modules/network_modals.js:L878`).
- **Auditoria de engenharia:**
  - **Respeita o guardrail `AL-ARK-014` (`L1780`)**: usa `ark_jool_instance_running "ark_nat64"` (correto!).
  - **FALTA DE `json_escape` EM TODOS OS CAMPOS STRING (`L1825-L1845`)**: usa `cat <<EOF` interpolando diretamente `$mode`, `$clat_engine`, `$saved_prev_mode`, `$wan6_proto`, `$wan6_dev`, `$prefix_delegated`, `$lan_ip6`, `$ula_ip6`, `$ula_prefix` e `$mac` (`L1813`, `L1817`)! Qualquer valor com aspas ou múltiplas linhas em UCI/route quebra o JSON.
  - **Sandbox `ARK_ROOT`**: `L1793-L1795` e `L1798` rodam `ip -6` e `pidof odhcpd` no host mesmo com `ARK_ROOT` definido.
  - **`prefix_delegated` (`L1793`)**: `ip -6 route show | grep -E 'proto (kernel|ra|static)' | grep -v 'fe80::' | grep -vE '^fd...'` pode capturar `default` (se `proto ra`/`static`), retornando `"prefix_delegated": "default"` em vez do prefixo IPv6! (`_ark_lan_status_raw:L479` evita isso filtrando `^[23]`, mas `get_ipv6_status:L1793` não!)
- **Confronto com upstream:** `ip -6 route show` (Linux `iproute2` / `netifd` `ubus call network.interface.wan6 status`) emite `default from ... via ... proto ra` que casa com `grep -E 'proto (kernel|ra|static)'` e não casa com `fe80::` nem `^fd`, fazendo `$1` = `"default"`; JSON RFC 8259 (`https://www.rfc-editor.org/rfc/rfc8259.txt`) exige escape de strings em JSON.
- **Sugestão (`L3-P1-219`):** filtrar `grep -E '^[23][0-9a-fA-F]{3}:'` (ou ler `ubus call network.interface.wan6 status` `@["ipv6-prefix"][0]`) em `L1793` e aplicar `json_escape` nos campos do JSON.
  - Antes (`network_ipv6_mwan.sh:L1793`):
    ```sh
    prefix_delegated="$(ip -6 route show 2>/dev/null | grep -E 'proto (kernel|ra|static)' | grep -v 'fe80::' | grep -vE '^fd[0-9a-fA-F]{2}:' | head -n 1 | awk '{print $1}')"
    ```
  - Depois:
    ```sh
    prefix_delegated="$(ubus call network.interface.wan6 status 2>/dev/null | jsonfilter -e '@["ipv6-prefix"][0].address' -e '@["ipv6-prefix"][0].mask' 2>/dev/null | awk 'NR==1{a=$0} NR==2{if(a!="") print a"/"$0}')"
    [ -n "$prefix_delegated" ] || prefix_delegated="$(ip -6 route show 2>/dev/null | awk '/^[23][0-9a-fA-F]*:/ && /proto (kernel|ra|static)/ {print $1; exit}')"
    ```
  - Impacto: impede o painel de exibir `"default"` como prefixo IPv6 delegado e garante JSON válido.

### `disable_ipv6_full()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1848-L1910`) — Nota: C
- **O que faz e papel arquitetural:** Desativa completamente o IPv6 no roteador (salva `ula_prefix`, desabilita `wan*`, remove `wan6`/`wan_6`/`wan2_6`, desliga `odhcpd`/`odhcp6c`, ativa `dnsmasq.filter_aaaa=1`, apaga regras firewall `family=ipv6`, grava sysctl `99-ark-router-disable-ipv6.conf`, faz flush de endereços/rotas IPv6 na LAN e atualiza AdGuard).
- **Contrato / forma correta de chamar:** `disable_ipv6_full` (sem args).
- **Chamadores reais e ordem:** `network_ipv6_mwan.sh:L1567` (`set_ipv6_mode ipv4_only`), `ezsetup.sh:L1559`.
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — `uci show firewall` deleta TODAS as regras `family='ipv6'` do usuário permanentemente SEM snapshot (`L1879-L1883`)**: o loop `while :` deleta não apenas as 3 regras stock (`Allow-ICMPv6-*`, `Allow-DHCPv6`), mas **também `Allow-MLD` e TODAS as regras customizadas IPv6 criadas pelo usuário** (port forwards/aberturas IPv6, bloqueios parentais IPv6, VPN IPv6)! E `restore_ipv6_firewall_rules()` jamais as recupera. Pior: se alguma regra tiver `family='ipv6'` em seção não-deletável ou protegida, o `while :` sem contador pode entrar em **loop infinito**!
  2. **BUG REAL P0 — Desativa `net.ipv6.conf.lo.disable_ipv6=1` (`L1901`, `L1905`)**: desabilitar IPv6 na interface de loopback `lo` **quebra bind em `[::1]` e `[::]`** de serviços locais do próprio roteador! Note que `configure_uhttpd_listeners()` (`common.sh:L3085-L3086`) configura `uhttpd` para escutar em `[::]:80` e `[::]:443`, `dnsmasq`, `dropbear` e `AdGuardHome` podem tentar bind em `::1` — com `lo.disable_ipv6=1`, sockets `AF_INET6` em loopback falham com `EADDRNOTAVAIL`.
  3. **BUG REAL P1 — Loop em `L1857-L1860` cria seções fantasmas `network.wan2`, `network.wan3`, `network.wan4` em roteadores Single-WAN!** Em `L1857`, faz `for iface in wan wan2 wan3 wan4; do uci -q set "network.$iface.delegate=0"; uci -q set "network.$iface.ipv6=0"; done` **sem verificar se `network.$iface` existe** (ao contrário de `enable_ipv6_dual_stack:L582` que checa `[ -n "$(uci -q get "network.$iface.proto")" ]`)! No UCI, `uci set network.wan3.ipv6=0` sem a seção existir falha silenciosamente ou gera entradas órfãs caso a seção parcial exista; ainda assim, deve checar `[ "$(uci -q get "network.$iface" 2>/dev/null)" = "interface" ]`.
  4. **Incompatibilidade `ARK_ROOT` (`L1890-L1894`, `L1903-L1908`)**: executa `/etc/init.d/odhcpd stop`, `killall odhcp6c`, `sysctl -w` e `ip -6 addr flush dev br-lan` diretamente no host sem `[ -z "${ARK_ROOT:-}" ]`!
  5. **Inconsistência de `uci set` em `L1851`**: salva `equipe_dashboard.ipv6.saved_ula=$ula` antes de criar a seção `equipe_dashboard.ipv6=ipv6` (`L1884`)! Se for a primeira vez (seção `equipe_dashboard.ipv6` ainda não existia), **`uci set equipe_dashboard.ipv6.saved_ula=$ula` FALHA silenciosamente e a ULA original do roteador é perdida para sempre!**
- **Confronto com upstream:**
  - OpenWrt `firewall4` (`https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall`): regras podem ser desabilitadas via `option enabled '0'` (reversível!) em vez de destruídas com `uci delete`.
  - Linux kernel `net.ipv6.conf.lo.disable_ipv6` (`https://docs.kernel.org/networking/ip-sysctl.html`): manter `lo` com IPv6 ou desabilitar apenas em interfaces físicas/bridge (`all`/`default` + `br-lan`/`wan`, mantendo `lo=0` ou removendo listeners `[::]`).
- **Sugestão (`L3-P0-214`, `L3-P1-220`):**
  - Problema 1 (`L3-P0-214`): criar `uci -q set equipe_dashboard.ipv6=ipv6` **antes** de `L1851` (senão `saved_ula` é perdido na 1ª execução); em vez de destruir todas as regras `family='ipv6'` do usuário, apenas setar `enabled='0'` nas regras stock (ou com `saved_v6_disabled=1`) com limite de iterações; proteger `L1890-L1908` com `[ -z "${ARK_ROOT:-}" ]`; e não setar `net.ipv6.conf.lo.disable_ipv6=1`.
  - Antes (`network_ipv6_mwan.sh:L1850-L1860`, `L1879-L1884`, `L1898-L1905`):
    ```sh
    ula="$(uci -q get network.globals.ula_prefix)"
    [ -n "$ula" ] && uci -q set "equipe_dashboard.ipv6.saved_ula=$ula"
    ...
    for iface in wan wan2 wan3 wan4; do
        uci -q set "network.$iface.delegate=0"
        uci -q set "network.$iface.ipv6=0"
    done
    ...
    while :; do
        sec="$(uci -q show firewall ...)"
        [ -n "$sec" ] || break
        uci -q delete "firewall.$sec"
    done
    uci -q set equipe_dashboard.ipv6=ipv6
    ...
    net.ipv6.conf.lo.disable_ipv6=1
    ```
  - Depois:
    ```sh
    uci -q set equipe_dashboard.ipv6=ipv6
    ula="$(uci -q get network.globals.ula_prefix)"
    [ -n "$ula" ] && uci -q set "equipe_dashboard.ipv6.saved_ula=$ula"
    ...
    for iface in wan wan2 wan3 wan4; do
        [ "$(uci -q get "network.$iface" 2>/dev/null)" = "interface" ] || continue
        uci -q set "network.$iface.delegate=0"
        uci -q set "network.$iface.ipv6=0"
    done
    ...
    # Desabilitar (em vez de destruir) regras IPv6 existentes, preservando regras customizadas do usuario
    for sec in $(uci -q show firewall 2>/dev/null | awk -F= '/\.family='\''ipv6'\''/ { s=$1; sub(/^firewall\./, "", s); sub(/\.family$/, "", s); print s }'); do
        [ "$(uci -q get "firewall.$sec.enabled" 2>/dev/null || echo 1)" = "0" ] && continue
        uci -q set "firewall.$sec.enabled=0"
        uci -q set "firewall.$sec.ark_v6_auto_disabled=1"
    done
    # E nao aplicar net.ipv6.conf.lo.disable_ipv6=1; guardar sysctl/ip/init.d com [ -z "${ARK_ROOT:-}" ]
    ```
  - Impacto: preserva ULA na 1ª desativação, não apaga regras firewall IPv6 customizadas do usuário, evita quebra de sockets loopback `[::1]` e respeita `ARK_ROOT`.

### `mwan3_reorder_rules()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1912-L1958`) — Nota: C
- **O que faz e papel arquitetural:** Reordena estritamente as seções `config rule` no `/etc/config/mwan3` via `uci reorder` para garantir precedência: bypass RFC1918 -> regras por dispositivo (`d_*`/`ark_dev_*`) -> DNS/WG -> `dev_pool1/2` -> apps -> loopback/v6 bypass -> `safe_*` -> PBR do usuário (`pbr_*`) -> BitTorrent (`tor_*`) -> `default_rule_v4`.
- **Contrato / forma correta de chamar:** `mwan3_reorder_rules` (sem args). Não faz `uci commit mwan3`.
- **Chamadores reais e ordem:** `network.sh:L1393,L1459,L1472,L1579,L1700`, `network_ipv6_mwan.sh:L2367`, `devices.sh:L2252`.
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — `uci reorder mwan3.default_rule_v4=99` (`L1957`) e índices colidindo com seções `globals`/`interface`/`member`/`policy`!**
     - Em UCI, `uci reorder <config>.<section>=<pos>` posiciona a seção pelo índice global **entre TODAS as seções do arquivo `/etc/config/mwan3`** (não apenas entre seções `=rule`!) — onde `0, 1, 2...` começam **antes** de `globals`, `interface`, `member` e `policy` (o que em si não quebra o `mwan3` porque `config_foreach` filtra por tipo), **PORÉM**:
     - Se o usuário tiver muitos dispositivos com pinning (`d_*`) + regras PBR (`pbr_*`) + 15+ interfaces/membros/políticas, o total de seções no arquivo `/etc/config/mwan3` facilmente ultrapassa `99` — e `order_idx` pode chegar a `>= 99` ou `default_rule_v4=99` ficar **ANTES** das regras `pbr_*` / `tor_*` (que ficam em posições `> 99`), fazendo a regra catch-all `0.0.0.0/0` **capturar todo o tráfego antes das regras PBR/Torrent!**
     - Além disso, `L1939-L1946` reordena as 7 regras `safe_*` **duas vezes seguidas** (primeiro no `for` explícito em `L1939`, incrementando `order_idx` 7 vezes, e logo depois no `for` genérico `grep -E '^safe_'` em `L1943`, movendo-as de novo e deixando lacunas no índice).
  2. **BUG REAL P2 — Nomes de regras com > 15 caracteres (`L1934-L1935`)**: `bypass_loopback_v4` (18 chars) e `bypass_loopback_v6` (18 chars) excedem o limite rígido de 15 caracteres do `mwan3.sh:L846` (`Rule $1 exceeds max of 15 chars. Not setting rule`), embora essas seções não sejam criadas por `ensure_mwan3_ark_config()`.
  3. **Ordem de precedência questionável (`L1925-L1951`)**: `dev_pool1`/`dev_pool2` (`0.0.0.0/0` para toda a LAN dividida em dois `/25`) ficam **ANTES** de `ssh`, `whatsapp_*`, `https`, `safe_*`, **regras PBR customizadas (`pbr_*`)** e **BitTorrent (`tor_*`)**! Quando o modo `balanced_devices` está ativo, **`dev_pool1` e `dev_pool2` casam 100% do tráfego da LAN (`src_ip=<lan>/25`, `dest_ip=0.0.0.0/0`) — tornando TODAS as regras abaixo delas (`ssh`, `https`, `safe_*`, `pbr_*`, `tor_*`) COMPLETAMENTE INALCANÇÁVEIS (código morto no `iptables`)!**
- **Confronto com upstream:** `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L919-L925, L981): `mwan3_rules` é avaliada top-down com `-m mark --mark 0/$MMX_MASK`; a primeira regra que marca o pacote encerra a avaliação para todas as regras seguintes.
- **Sugestão (`L3-P0-215`, `L3-P1-221`):**
  - Problema 1 (`L3-P0-215`): em `balanced_devices`, `dev_pool1`/`dev_pool2` (`dest_ip=0.0.0.0/0`) posicionadas acima de `pbr_*` e `tor_*` anulam todas as regras PBR do usuário e de BitTorrent! Devem ficar logo antes de `default_rule_v4` (após `pbr_*` e `tor_*`, ou após `safe_*` e `pbr_*`).
  - Problema 2 (`L3-P1-221`): posicionar `default_rule_v4` usando `order_idx` dinâmico (ou `9999`) em vez de `99` fixo, e remover o loop duplicado de `safe_*` (`L1939-L1942`).
  - Antes (`network_ipv6_mwan.sh:L1925-L1926`, `L1957`):
    ```sh
    uci -q reorder "mwan3.dev_pool1=$order_idx" 2>/dev/null || true; order_idx=$((order_idx + 1))
    uci -q reorder "mwan3.dev_pool2=$order_idx" 2>/dev/null || true; order_idx=$((order_idx + 1))
    ...
    uci -q reorder "mwan3.default_rule_v4=99" 2>/dev/null || true
    ```
  - Depois: mover `dev_pool1`/`dev_pool2` para **depois** de `tor_*` (imediatamente antes de `default_rule_v4`), remover o loop duplicado `L1939-L1942`, e finalizar com:
    ```sh
    uci -q reorder "mwan3.dev_pool1=$order_idx" 2>/dev/null || true; order_idx=$((order_idx + 1))
    uci -q reorder "mwan3.dev_pool2=$order_idx" 2>/dev/null || true; order_idx=$((order_idx + 1))
    uci -q reorder "mwan3.default_rule_v4=9999" 2>/dev/null || true
    ```
  - Impacto: faz regras PBR customizadas (`pbr_*`), `safe_*` e BitTorrent funcionarem também no modo `balanced_devices`, e garante `default_rule_v4` sempre por último independente do nº de regras.

### `get_configured_ping_track_ips()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L1960-L1998`) — Nota: A
- **O que faz e papel arquitetural:** Constrói lista deduplicada de IPs IPv4 para `mwan3.*.track_ip` priorizando o alvo configurado em `equipe_dashboard.main.ping_target` (exceto alvos IPv6, que caem nos fallbacks IPv4) seguido dos fallbacks Cloudflare/Google/Quad9/OpenDNS.
- **Contrato / forma correta de chamar:** `get_configured_ping_track_ips` (sem args). Emite IPs separados por espaço em stdout.
- **Chamadores reais e ordem:** `network.sh:L2773` (`ping-target-set`), `network_ipv6_mwan.sh:L2078` (`ensure_mwan3_ark_config`).
- **Auditoria de engenharia:** POSIX `ash` limpo, deduplicação correta via `case " $ips "`. Ponto menor: em `custom` (`L1977`), não valida `valid_ipv4 "$primary"` — se o usuário colocou um hostname (ex.: `uol.com.br`), passa um hostname para `track_ip` do `mwan3` (o `mwan3` recomenda apenas IPs numéricos porque durante queda de DNS `ping <hostname>` trava ou falha, derrubando falsamente a WAN!).
- **Confronto com upstream:** `mwan3` docs/config (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3`): `track_ip` deve ser endereço IP (não hostname).
- **Sugestão:** validar `valid_ipv4 "$primary" || primary=""` antes de `L1989`.

### `ensure_mwan3_ark_config()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L2000-L2368`) — Nota: C
- **O que faz e papel arquitetural:** Reconcilia e reconstrói a configuração canônica do `mwan3` (interfaces ativas, membros, políticas `wan*_only`/`balanced`/`wan_then_wan2`/`wan2_then_wan`/`wan1_pref`/`wan2_pref`, bypass RFC1918, `dev_pool1/2`, regras de aplicativos e Safe Ports Shield, saneamento de políticas órfãs e reordenação).
- **Contrato / forma correta de chamar:** `ensure_mwan3_ark_config` (sem args). **Não faz `uci commit mwan3`** (responsabilidade do chamador), mas **tem efeitos colaterais de serviço** (`stop`/`disable`/`enable` em `/etc/init.d/mwan3`).
- **Chamadores reais e ordem:** `network.sh:L360,L782,L1156,L1365,L1588`, `doctor.sh:L1564`, `ezsetup.sh:L330,L1724`.
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — VIOLAÇÃO DE `AL-ARK-021` (`L2034-L2036`)**: quando `active_wan_count >= 2`, executa `/etc/init.d/mwan3 enable` **sem checar `equipe_dashboard.mwan3.user_disabled` nem `equipe_dashboard.speedify.desired_state`**! Se o usuário desligou o Multi-WAN explicitamente (ou está no Speedify), qualquer `wan-save` ou `doctor.sh` reabilita `/etc/init.d/mwan3` no boot!
  2. **BUG REAL P0 — `safe_voip_udp` (`L2302`) TEM PORTAS SOBREPOSTAS E `safe_gaming_udp` (`L2319`) ATINGE O TETO EXATO DE 15 SLOTS `xt_multiport`:**
     - Conferido contra Linux `xt_multiport.h` (`#define XT_MULTI_PORTS 15`, onde porta simples = 1 slot e range `a:b` = 2 slots):
       - `safe_gaming_udp` (`L2319`): `'88,500,1119,3074,3478:3480,3544,3659,4500,5000:5500,8393:8400,27000:27036'` = 7 simples + 4 ranges = `7 + 8 = 15` slots (no limite exato; qualquer adição futura quebra `iptables-restore`!).
       - `safe_voip_udp` (`L2302`): `'3478:3481,5060:5061,8801:8810,19302:19309,50000:50059,50001:50004,50318'` tem `50001:50004` **redundante dentro de `50000:50059`** (desperdiça 2 slots de `xt_multiport`, 13/15).
  3. **BUG REAL P1 — Saneamento em `L2357-L2364` sobrescreve políticas desativadas se aplicarmos `L3-P0-205` (e já sobrescreve `use_policy` se política for `unreachable`/`blackhole`!)**:
     - `L2359` só isenta `default`: `[ "$r_pol" != "default" ]` — se uma regra usar as built-ins válidas do `mwan3` `unreachable` ou `blackhole` (`mwan3.sh:L860-L862`), `L2360` vê que não são `config policy` e **as sobrescreve com `$primary_policy`**!
  4. **BUG REAL P1 — `L2004` deleta `wan6` e `default_rule_v6`, e toda interface `mwan3` é forçada a `family=ipv4` (`L2083`)**: não há balanceamento/failover IPv6 via `mwan3` (escolha de design legítima por causa de NPTv6/MASQ6, mas `L2004` apaga eventuais regras `wan6`/`default_rule_v6` criadas manualmente pelo usuário).
  5. **BUG REAL P1 — `L2023-L2026` e `L2034-L2036` ignoram `${ARK_ROOT:-}`**: executam `/etc/init.d/mwan3 stop/disable/enable` no host mesmo em testes sandbox! E `L2009` não checa `disabled=1` nem `device=@*` (divergindo de `ark_has_multi_wan` e `mwan3_sync_lifecycle`).
  6. **BUG REAL P2 — `mwan3.globals` (com `mmx_mask`) nunca é garantido**: se `/etc/config/mwan3` existir mas perder `config globals 'globals'`, `ensure_mwan3_ark_config` não recria `mmx_mask '0x3F00'`. Além disso, `L2172-L2190` cria `dev_pool1`/`dev_pool2` com `enabled=1` (ignorado pelo `mwan3`) e usa `wan1_pref`/`wan2_pref` que são deletadas em `L2147-L2148` quando `has_wan2=0` (ex.: `wan` + `wan3` sem `wan2`: `dev_pool1/2` ficam apontando para `wan1_pref`/`wan2_pref` inexistentes e `L2361` troca ambas para `wan_only`, quebrando `balanced_devices` com `wan`+`wan3`!).
  7. **Boa prática verificada (`L2094`)**: `uci -q delete mwan3.$w.flush_conntrack` evita `echo f > /proc/net/nf_conntrack` (`mwan3.sh:L1216`) que derrubaria sessões TCP/UDP saudáveis da outra WAN!
- **Confronto com upstream:**
  - `mwan3.sh` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` L858-L864 built-in policies `default`/`unreachable`/`blackhole`, L1206-L1222 `flush_conntrack`, L846 limite de 15 chars).
  - Linux `xt_multiport.h` (`https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/linux/netfilter/xt_multiport.h` L13 `XT_MULTI_PORTS 15`).
  - Guardrail `AL-ARK-021` (`.agents/rules/00-aprendizados-ativos.md`).
- **Sugestão (`L3-P0-216`, `L3-P2-210`):**
  - Problema (`L3-P0-216`): `ensure_mwan3_ark_config` habilita `/etc/init.d/mwan3` mesmo quando `user_disabled=1` ou Speedify está conectado (violação `AL-ARK-021`), ignora `ARK_ROOT`, e `L2359` destrói políticas built-in `unreachable`/`blackhole`.
  - Antes (`network_ipv6_mwan.sh:L2033-L2036`, `L2302`, `L2359`):
    ```sh
    else
        if [ -x /etc/init.d/mwan3 ]; then
            /etc/init.d/mwan3 enable >/dev/null 2>&1 || true
        fi
    ...
    uci -q set mwan3.safe_voip_udp.dest_port='3478:3481,5060:5061,8801:8810,19302:19309,50000:50059,50001:50004,50318'
    ...
    if [ -n "$r_pol" ] && [ "$r_pol" != "default" ]; then
    ```
  - Depois:
    ```sh
    else
        if [ -z "${ARK_ROOT:-}" ] && [ -x /etc/init.d/mwan3 ] && \
           [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ] && \
           [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ]; then
            /etc/init.d/mwan3 enable >/dev/null 2>&1 || true
        fi
    ...
    uci -q set mwan3.safe_voip_udp.dest_port='3478:3481,5060:5061,8801:8810,19302:19309,50000:50059,50318'
    ...
    if [ -n "$r_pol" ] && [ "$r_pol" != "default" ] && [ "$r_pol" != "unreachable" ] && [ "$r_pol" != "blackhole" ]; then
    ```
  - Impacto: cumpre `AL-ARK-021`, evita ativação indevida com Speedify, remove sobreposição `50001:50004` e respeita políticas built-in do `mwan3`.

### `mwan3_sync_lifecycle()` (`root/usr/lib/ark/modules/network_ipv6_mwan.sh:L2370-L2400`) — Nota: C
- **O que faz e papel arquitetural:** Ativa e reinicia o serviço `mwan3` quando há `>= 2` WANs ativas (e Speedify desconectado), ou para e desabilita o `mwan3` (recarregando `fw4`) quando há apenas 1 WAN.
- **Contrato / forma correta de chamar:** `mwan3_sync_lifecycle` (sem args). Frequentemente disparada em background (`mwan3_sync_lifecycle </dev/null >/dev/null 2>&1 &`).
- **Chamadores reais e ordem:** `network.sh:L800,L1185,L1395,L1461,L1474,L1487,L1581`.
- **Auditoria de engenharia:**
  1. **BUG REAL P0 — VIOLAÇÃO DE `AL-ARK-021` (`L2394-L2398`)**: quando `active_cnt >= 2`, checa apenas `speedify.desired_state != "connected"`, mas **NÃO verifica `equipe_dashboard.mwan3.user_disabled`**! Se o usuário desligou o Multi-WAN manualmente e depois salvar qualquer alteração em uma WAN ou regra, `mwan3_sync_lifecycle` **religa `/etc/init.d/mwan3 enable && restart` contra a escolha do usuário!**
  2. **BUG REAL P1 — Ignora `ARK_ROOT` (`L2372-L2399`) e `disabled=1` (`L2379-L2384`)**: em sandbox macOS/Linux onde `/etc/init.d/mwan3` existe, pode tentar operar o serviço real; e não verifica `network.$w.disabled=1` (diferente de `ark_has_multi_wan()`).
  3. **Concorrência**: como é chamada em background (`&`) por 7 pontos em `network.sh` fora do `ark_mutation.lock`, duas chamadas rápidas (ex.: `mwan-rule-add` seguido de `mwan-rule-toggle`) podem rodar dois `/etc/init.d/mwan3 restart` concorrentes que disputam `iptables-restore` e `/var/run/mwan3track`.
- **Confronto com upstream:** `mwan3.init` (`https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3`): `restart` desmonta e recria todas as chains `mangle` e `mwan3track`; execuções simultâneas não têm lock no init script upstream. Guardrail `AL-ARK-021`.
- **Sugestão (`L3-P0-216` — mesmo eixo `AL-ARK-021`):**
  - Antes (`network_ipv6_mwan.sh:L2372-L2399`):
    ```sh
    [ -x /etc/init.d/mwan3 ] || return 0
    [ -f /etc/config/mwan3 ] || return 0
    ...
    else
        if [ "$(uci -q get equipe_dashboard.speedify.desired_state)" != "connected" ]; then
            /etc/init.d/mwan3 enable >/dev/null 2>&1 || true
            /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
        fi
    fi
    ```
  - Depois:
    ```sh
    [ -z "${ARK_ROOT:-}" ] || return 0
    [ -x /etc/init.d/mwan3 ] || return 0
    [ -f /etc/config/mwan3 ] || return 0
    ...
    else
        if [ "$(uci -q get equipe_dashboard.speedify.desired_state 2>/dev/null || true)" != "connected" ] && \
           [ "$(uci -q get equipe_dashboard.mwan3.user_disabled 2>/dev/null || echo 0)" != "1" ]; then
            /etc/init.d/mwan3 enable >/dev/null 2>&1 || true
            /etc/init.d/mwan3 restart >/dev/null 2>&1 || true
        fi
    fi
    ```
  - Impacto: cumpre `AL-ARK-021` (respeita desativação pelo usuário) e impede efeitos colaterais fora do sandbox `ARK_ROOT`.

---

## Achados do Lote (Parte 2)

Resumo quantitativo: **16 P0 | 21 P1 | 10 P2** (total: **47 achados**; abaixo cada ID único de achado consolidado por causa-raiz).

> Nota de contagem: alguns defeitos estruturais compartilhados por 2 funções receberam o mesmo ID para evitar duplicação artificial, totalizando **16 P0**, **21 P1** e **10 P2** listados exatamente abaixo:

### Severidade P0 (Bugs reais / segurança / corrida / quebra comprovada)

| ID | Sev | `arquivo:linhas` | Resumo | Referência primária |
|---|---|---|---|---|
| `L3-P0-201` | P0 | `network.sh:L67-L82,L106-L115,L163-L164,L202-L206` | `apply_wan_proto` muta UCI antes de validar inputs; força `peerdns=0` mesmo com `dns=""` (derruba DNS do ISP); e seta `ipv6=auto` em PPPoE coexistindo com `network.wan6` estático (duplo `odhcp6c` concorrente `wan6` + `wan_6`). | OpenWrt `ppp.sh` L98-L104 & `ppp6-up` L19-L36 (`openwrt-24.10`) |
| `L3-P0-202` | P0 | `network.sh:L256` | `apply_wan_modem_access` executa `sysctl net.ipv6.conf.${effective_dev}.disable_ipv6=1` no netdev físico compartilhado sem guarda `ARK_ROOT` e sem nunca reverter ao desativar `modem_ip`, podendo derrubar IPv6 na porta WAN/VLAN pai. | `netifd/system-linux.c` L2398 & `device.c` L41 |
| `L3-P0-203` | P0 | `network.sh:L353,L365-L371` | `mwan3_toggle 0` não grava `equipe_dashboard.mwan3.user_disabled=1` (violação `AL-ARK-021`), permitindo religamento automático; e `active_wan_networks` conta WANs com `auto=0` (contradição com `ensure_mwan3_ark_config`). | `.agents/rules/00-aprendizados-ativos.md` (`AL-ARK-021`); `mwan3.init` |
| `L3-P0-204` | P0 | `network.sh:L842-L1056` | Em `wan-save`, a validação de conflito de métrica (`L1047-L1056`) ocorre *após* remover a porta da bridge `br-lan` (`L875`) e aplicar `swconfig set apply` (`L903`), deixando o switch/bridge em estado quebrado no `exit 2`. | `netifd` / `swconfig` |
| `L3-P0-205` | P0 | `network.sh:L1477-L1489,L1571-L1578` | `mwan-rule-toggle` e `mwan-torrent-toggle 0` apenas setam `option enabled '0'` em `config rule` do `mwan3` — **opção inexistente/ignorada** pelo `mwan3` upstream (2.11.16 e 2.12.0). Desligar regras PBR ou Modo Torrent na UI não desliga nada no kernel! | `openwrt/packages` `mwan3.sh` L785-L925 (`openwrt-24.10` & `openwrt-25.12`) |
| `L3-P0-206` | P0 | `network.sh:L1403-L1436` | `mwan-rule-add` não valida `src_ip`, `port_start`/`port_end`, `policy` nem `name` no backend (input inválido quebra o `COMMIT` do `iptables-restore` em `mwan3_set_user_rules`, derrubando todas as regras `mwan3`), além de colisão silenciosa no slug de 8 chars. | `openwrt/packages` `mwan3.sh` L957-L987 |
| `L3-P0-207` | P0 | `network.sh:L1659-L1676` | `autowan-toggle 0` deleta TODAS as `switch_vlan != 1,2` em `swconfig` (destruindo WAN2/WAN3 manuais e VLANs ISP) e em DSA readiciona `lan1..lan4` a `br-lan` ignorando `wan3`/`wan4` (risco de bridge WAN3<->LAN). | `swconfig` / `netifd` DSA |
| `L3-P0-208` | P0 | `network.sh:L1763-L1866`; `network_ipv6_mwan.sh:L102` | `autowan-wan-to-lan` (4 ramos) e `autowan_can_convert_wan_json` usam porta `5` e CPU tag `0t` hardcoded em `swconfig` em vez de `ark_board_switch_wan_port`/`ark_board_switch_cpu_tag` -> lockout total em qualquer placa `swconfig` diferente da DGL-5500; e `L1905` atualiza `sqm.wan` em vez de `wan1`. | OpenWrt `board.json` switch roles; `common.sh:L2989-L3016` |
| `L3-P0-209` | P0 | `network.sh:L2282-L2299,L2388-L2507` | `wan-optimize-set`: (a) como a UI sempre envia `mtu_mode=auto` + `baby_jumbo`, o `elif [ "$mtu_mode" = "auto" ]` torna os ramos `baby_jumbo=1/0` inalcançáveis (e `auto` pode religar 1508 mesmo com `baby_jumbo=0`); (b) `manual_mtu > 1500` em PPPoE não soma `+8` no `device_mtu` (RFC 4638); (c) `enable_sqm=0` não desliga SQM quando `flow_offload=0`. | RFC 4638 (`https://www.rfc-editor.org/rfc/rfc4638.txt`); `src/modules/network_modals.js:L562-L575` |
| `L3-P0-210` | P0 | `network_ipv6_mwan.sh:L247,L261-L266,L366` | `system_network_mode_set` não valida `ap_ip`/`ap_mask`/`ap_gw`/`ap_dns` (risco de perda de acesso à LAN), usa regex `[a-zA-Z0-9_]*` que pula `@wifi-iface[N]` anônimos no `hub_wifi_policy=off`, e põe `rescue` em `eth0.1` (escrava de `br-lan`) em `swconfig`. | OpenWrt `uci` anonymous sections; Linux bridge slave IP semantics |
| `L3-P0-211` | P0 | `network_ipv6_mwan.sh:L536-L537` | `restore_ipv6_firewall_rules` cria `Allow_DHCPv6` com `src_ip='fc00::/6'` e `dest_ip='fc00::/6'` (legado 19.07 removido em `openwrt#5066`), bloqueando respostas DHCPv6-PD de ISPs com origem GUA (`2000::/3`), e não restaura `Allow-MLD`. | `openwrt/firewall4` `root/etc/config/firewall` L54-L76; RFC 8415 |
| `L3-P0-212` | P0 | `network_ipv6_mwan.sh:L624,L1619,L1730` (via `common.sh:L1823`) | `ark_sync_rfc9096_odhcpd` configura `dhcp.odhcpd.piodir`, que **só existe no OpenWrt 25.12**; no **OpenWrt 24.10** a opção do `odhcpd` é `piofolder`, deixando a persistência de prefixos RFC 9096 inativa em todo roteador 24.10 (e `ra_useleasetime` não existe em nenhuma das duas). | `odhcpd` `src/config.c` L224 (`openwrt-24.10` `b14cf98c`) vs L234 (`openwrt-25.12` `5d7be43f`); RFC 9096 |
| `L3-P0-213` | P0 | `network_ipv6_mwan.sh:L1384-L1402,L1463` | Em `sync_ipv6_clat_tunnel`, quando WARP falha e o pacote `464xlat` não consegue ser instalado, o código continua e aplica `network.wan.defaultroute=0` (`L1463`) sem interface funcional -> blackout total de rota default IPv4. | OpenWrt `464xlat.sh` (`openwrt-24.10`) |
| `L3-P0-214` | P0 | `network_ipv6_mwan.sh:L1850-L1851,L1879-L1884,L1901,L1905` | `disable_ipv6_full`: (a) salva `saved_ula` *antes* de criar a seção `equipe_dashboard.ipv6=ipv6` (perde ULA original na 1ª vez); (b) deleta permanentemente *todas* as regras `family='ipv6'` do usuário sem snapshot (risco de loop infinito se falhar delete); (c) seta `net.ipv6.conf.lo.disable_ipv6=1` quebrando sockets locais `[::1]`/`[::]` (ex.: `uhttpd`). | OpenWrt `firewall4`; Linux `ip-sysctl.html`; `common.sh:L3085` |
| `L3-P0-215` | P0 | `network_ipv6_mwan.sh:L1925-L1926,L1957` | `mwan3_reorder_rules` posiciona `dev_pool1`/`dev_pool2` (`dest_ip=0.0.0.0/0` para toda a LAN) *acima* de `ssh`, `https`, `safe_*`, `pbr_*` e `tor_*` (tornando todas essas regras inalcançáveis em `balanced_devices`), e usa posição fixa `99` para `default_rule_v4` (pode ficar antes de regras PBR em configs grandes). | `openwrt/packages` `mwan3.sh` L919-L925, L981 |
| `L3-P0-216` | P0 | `network_ipv6_mwan.sh:L2034-L2036,L2394-L2398` | `ensure_mwan3_ark_config` e `mwan3_sync_lifecycle` reabilitam e reiniciam `/etc/init.d/mwan3` quando há >= 2 WANs **sem checar `equipe_dashboard.mwan3.user_disabled`** (violação direta do guardrail `AL-ARK-021`; `ensure_mwan3_ark_config` tampouco checa `speedify.desired_state`). | `.agents/rules/00-aprendizados-ativos.md` (`AL-ARK-021`); `mwan3.init` |

### Severidade P1 (Alto impacto arquitetural / segurança moderada / preservação de estado / perf)

| ID | Sev | `arquivo:linhas` | Resumo | Referência primária |
|---|---|---|---|---|
| `L3-P1-201` | P1 | `network.sh:L23`; `network_ipv6_mwan.sh:L23,L124` | Anti-lockout (`_ark_check_lan_lockout`, `autowan_can_convert`, `autowan_can_convert_wan_json`) checa apenas `grep "\.disabled='0'"` sem verificar se o rádio pai `wifi-device` está `disabled='1'` (falso positivo de Wi-Fi ativo -> risco de lockout). | OpenWrt `wifi-scripts` / `netifd/wireless.c` |
| `L3-P1-202` | P1 | `network.sh:L94-L104`; `src/modules/render.js:L351` | Chamador `render.js:L351` restaura WAN1 via `wan-save` sem repassar `macaddr`, `dns` e `modem_ip`, fazendo `apply_wan_proto`/`apply_wan_modem_access` apagarem clonagem MAC, DNS e acesso ONU configurados. | `src/modules/render.js:L351-L359`; `network.sh:L69,L203,L261` |
| `L3-P1-203` | P1 | `network.sh:L404,L415,L425-L439` | `mwan_status_fast` (fast-path a cada 3s): `pgrep -f "mwan3track $iface"` dá falso-positivo `wan` em `wan2`, `enabled=true` é hardcoded, falta `json_escape` e faz ~25 forks `cat` por miss de cache. | `openwrt/packages` `mwan3track` L195-L198, L393-L396 |
| `L3-P1-204` | P1 | `network.sh:L518-L2814` | `handle_network()` usa `exit` em vez de `return` (mata chamadores in-process como `ezsetup.sh`), não declara dezenas de variáveis como `local`, e omite ramo default `*)` (retorna exit 0 silenciosamente para comandos inválidos). | `.agents/rules/10-spec-driven-governance.md` §1 |
| `L3-P1-205` | P1 | `network.sh:L713-L801,L1155-L1186` | `wan-save` executa `ifdown`, `/etc/init.d/network reload`, `/etc/init.d/firewall reload`, `mwan3_sync_lifecycle &` sem guarda `ARK_ROOT` (e sem lock no job background `mwan3_sync_lifecycle`), além de não fazer `chmod 600 /etc/config/network` após gravar senha PPPoE. | `AGENTS.md`; `equipe-dashboard-control:L271` |
| `L3-P1-206` | P1 | `network.sh:L1206-L1220,L2514-L2522` | `lan-igmp-toggle` (e `wan-optimize-set` IGMP): escreve `multicast_snooping=1` no sysfs **sem escrever `multicast_querier=1`** (causa queda de IPTV/mDNS/Chromecast após ~260s sem querier na LAN); regex `@device\[.*\]` falha em devices nomeados; e força `wireless.*.multicast_to_unicast=1` sem `saved_*` nem reversão. | Linux `net/bridge/br_sysfs_br.c` L408-L469; `netifd/bridge.c` L1211-L1215 |
| `L3-P1-207` | P1 | `network.sh:L1259,L1290-L1318` | `lan-save`: omitir `dhcp_enabled` cai no `else` e liga servidor DHCPv4 mesmo em modo AP/HUB; validação de colisão de sub-rede ignora `wan3`/`wan4`; `sysctl`/sysfs e restarts em background não respeitam `ARK_ROOT`. | OpenWrt `dnsmasq.init` L541, L562 |
| `L3-P1-208` | P1 | `network.sh:L1464-L1476` | `mwan-rule-delete` aceita qualquer `sec_id` sem restringir a seções `=rule` com prefixo `pbr_`/`ark_rule_`/`ark_pbr_`, permitindo deletar `wan`, `balanced`, `globals` ou `default_rule_v4`. | Segurança UCI / validação de fronteira RPC |
| `L3-P1-209` | P1 | `network.sh:L1688-L1701,L1834-L1892` | Violação de preservação de estado: `autowan-toggle 0` sobrescreve cegamente `equipe_dashboard.mwan.mode=failover` e todas as regras `mwan3` para `wan_then_wan2` (atropelando escolha prévia do usuário); `autowan-wan-to-lan 1` não salva `saved_wan*_auto` e restaura `1` hardcoded. | `.agents/rules/10-spec-driven-governance.md` §1 (`audit_state_preservation.py`) |
| `L3-P1-210` | P1 | `network.sh:L2066-L2067,L2115-L2117,L2191-L2192,L2224-L2288` | `wan-optimize-set`: `tcp_turbo=0` restaura `tcp_mtu_probing=1`/`tcp_base_mss=1024` (valores Turbo, não defaults `0`/`512`) sem snapshot e roda `sysctl` sem `ARK_ROOT`; `sqm_download`/`sqm_upload` sem `valid_sqm_rate`; `enable_sqm=1` desliga offload sem `ark_offload_snapshot` (`AL-ARK-017`); bloco `L2115-L2117` contradiz `L2222-L2229`. | Linux `ip-sysctl.html`; `AL-ARK-017`; `AL-ARK-021` |
| `L3-P1-211` | P1 | `network_ipv6_mwan.sh:L268-L280,L346-L358,L434-L488` | `system_network_mode_set`: entrar em `ap`/`hub` apaga `dhcp.lan.{dhcpv4,dhcpv6,ra,ndp}` e desabilita `sqm`/`miniupnpd`/`nlbwmon`/`odhcpd` sem `saved_*`; ao voltar para `router`, **não restaura RA/DHCPv6 na LAN** (deixa IPv6 LAN morto) e liga `odhcpd` mesmo em `ipv4_only`. | `.agents/rules/10-spec-driven-governance.md` §1; `odhcpd` |
| `L3-P1-212` | P1 | `network_ipv6_mwan.sh:L603,L613,L626-L628,L657` | `enable_ipv6_dual_stack`: (a) ULA fallback fixa `fd73:0192:0168::/48` viola RFC 4193 §3.2 (colisão em VPNs); (b) `ra_default=1` anuncia rota default IPv6 mesmo sem prefixo GUA (blackhole Happy Eyeballs); (c) `ra_min/maxinterval=20/60` aumenta wakeups Wi-Fi; (d) `L613` (`dhcpv6=relay`) é imediatamente anulada por `L657` (`ark_sync_lan_ipv6_dns` -> `dhcpv6=server`). | RFC 4193 §3.2; RFC 4861 §6.2.1; OpenWrt `12_network-generate-ula` |
| `L3-P1-213` | P1 | `network_ipv6_mwan.sh:L1705-L1712` | `set_ipv6_relay 1` não bloqueia ativação de NDP/RA Relay quando o modo atual é `ipv6_only` ou `ipv6_clat`, quebrando o anúncio local de `ra_pref64` e DNS64 no `ipv6_only`. | `odhcpd` `router.c` (modo relay não emite PREF64 local); RFC 8781 |
| `L3-P1-214` | P1 | `network_ipv6_mwan.sh:L717-L742,L785-L794` | `ark_sync_ipv6_doh_fastfail` só é chamada quando `need_nat64=1`: ao sair de `ipv6_only` ou ativar DoH, a regra `firewall.ark_doh_v6_fix` (que dá `REJECT` em TCP/UDP 443+853 para Cloudflare/Google IPv6 para **toda a LAN**) fica órfã permanentemente no firewall. | `firewall4` (`fw4.uc`) |
| `L3-P1-215` | P1 | `network_ipv6_mwan.sh:L1020,L1050,L1099,L1137-L1156,L1181-L1214` | `sync_ipv6_selective_firewall`: não valida MAC com `valid_mac_anycase` (risco de falha total de `nft -c` no `fw4` e **command injection** no script `fw3` `/etc/ark/ark_ipv6_selective.sh`); arquivo `/tmp/ark_ipv6_selective.nft` sem `$$`; `postrouting_dns64` não faz masquerade de consultas DNS64 com origem `fe80::/10`; executa `nft` mesmo sob `ARK_ROOT`. | `nftables`; `fw3` `iptables`/`ip6tables` |
| `L3-P1-216` | P1 | `network_ipv6_mwan.sh:L1252-L1262` | `sync_nptv6_firewall` grava `firewall.<wan>.masq6=1` sem checar `is_fw4` — `masq6` não existe no `firewall3` (falha silenciosa em OpenWrt 19.07–21.02) e no `fw4` implementa NAT66 stateful (não NPTv6 stateless RFC 6296). | `openwrt/firewall3` `zones.c` L75, L715; `firewall4` `zone-masq.uc`; RFC 6296 |
| `L3-P1-217` | P1 | `network_ipv6_mwan.sh:L1301-L1307,L1320,L1344-L1348` | `ark_register_cloudflare_warp_v6` grava `warp_privkey` (chave privada WireGuard) em `/etc/config/equipe_dashboard` sem `chmod 600` (e `equipe_dashboard` é legível via ACL `rpcd`), instala `wireguard-tools` via `apk`/`opkg` sem `update`, e usa `uclient-fetch --header` que quebra em OpenWrt 19.07–23.05 (presente a partir do 24.10/25.12). | OpenWrt `rpcd` ACL (`luci-app-equipe-dashboard.json:L42`); `openwrt/uclient` `uclient-fetch.c` (`master` L568, L675 vs `007d94546749`) |
| `L3-P1-218` | P1 | `network_ipv6_mwan.sh:L1587,L1601,L1624,L1673` | `set_ipv6_mode` executa `uci -q delete dhcp.lan.ignore` incondicionalmente nos modos `dual_stack`/`selective`/`nptv6`/`ipv6_clat`, reativando servidor DHCPv4 rogue em roteadores em Modo AP/HUB/Satélite ou com DHCP intencionalmente desligado. | OpenWrt `dnsmasq.init` L541 |
| `L3-P1-219` | P1 | `network_ipv6_mwan.sh:L1793,L1813-L1845` | `get_ipv6_status`: `ip -6 route show \| grep -E 'proto (kernel\|ra\|static)'` captura a rota `default` e reporta `"prefix_delegated": "default"`; além disso, nenhum campo string do JSON usa `json_escape`. | Linux `ip-route` output; JSON RFC 8259 |
| `L3-P1-220` | P1 | `network_ipv6_mwan.sh:L1857-L1860,L1890-L1908` | `disable_ipv6_full`: loop fixo `wan wan2 wan3 wan4` muta seções sem verificar existência; e executa `/etc/init.d/odhcpd stop`, `killall odhcp6c`, `sysctl -w`, `ip -6 addr/route flush` no host sem guarda `ARK_ROOT`. | Sandbox isolation `ARK_ROOT` |
| `L3-P1-221` | P1 | `network_ipv6_mwan.sh:L2009-L2026,L2359-L2362` | `ensure_mwan3_ark_config`: `L2359` destrói políticas built-in válidas do `mwan3` (`unreachable`, `blackhole`) trocando-as por `$primary_policy`; `L2023-L2026` opera `/etc/init.d/mwan3` sem guarda `ARK_ROOT`; e `L2009` diverge de `ark_has_multi_wan` (não checa `disabled=1`). | `openwrt/packages` `mwan3.sh` L858-L864 |

### Severidade P2 (Limpeza / testes / higiene / divergências menores)

| ID | Sev | `arquivo:linhas` | Resumo | Referência primária |
|---|---|---|---|---|
| `L3-P2-201` | P2 | `network.sh:L94-L104` | `apply_wan_proto` injeta `holdoff 5` em `pppd_options` em vez de usar `option holdoff '5'` nativo do `ppp.sh` (evita duplicação com LuCI). | OpenWrt `ppp.sh` L85, L165 (`openwrt-21.02`/`24.10`/`25.12`) |
| `L3-P2-202` | P2 | `network.sh:L331-L334,L1313` (via `common.sh:L3087`) | `bind_uhttpd_to_lan_ip` ignora `$router_ip`, força `return 0` (torna tratamento de erro em `L1313` código morto) e delega para `configure_uhttpd_listeners` que desabilita `uhttpd.main.rfc1918_filter=0` (anti-DNS-rebinding). | OpenWrt `uhttpd.config` L22-L25 (`openwrt-24.10`) |
| `L3-P2-203` | P2 | `network.sh:L454-L459,L481-L499` | `_ark_lan_status_raw` faz aritmética `$((start + limit - 1))` sem sanitizar inteiros, omite `json_escape` em `$op_mode`/`$ap_uplink` e lê `igmp_snooping` apenas da chave legada `network.lan` / sysfs fixo `br-lan`. | `netifd/bridge.c` L57 |
| `L3-P2-204` | P2 | `network.sh:L569,L572,L1004,L1059,L1066-L1067` | `wan-save` grava opções UCI inexistentes no `netifd` (`ip6metric`, `accept_ra`, `send_rs`), usa `tr ',;\t' '  '` assimétrico, valida apenas IPv4 em `dns` (enquanto `apply_wan_proto` aceita IPv6) e não salva `saved_wan_mgmt_auto`. | `netifd/interface.c` L65-L95; `device.c` L35-L83 |
| `L3-P2-205` | P2 | `network.sh:L1358-L1361,L1587-L1590` | `handle_network mwan` usa glob permissivo `wan[0-9]*` (aceita texto arbitrário após dígito); `mwan3-ensure` não faz `uci commit mwan3`. | `mwan3.sh` L677 |
| `L3-P2-206` | P2 | `network.sh:L1956,L1988,L2024-L2028,L2047-L2048,L2369-L2526` | `wan-optimize-status` sem fallback `ifname` (19.07), expansões sem aspas `SC2086`, sem `json_escape` em `$linklayer_profile`, `sysctl` sem `ARK_ROOT`; `wan-optimize-set` duplica `uci commit equipe_dashboard` (`L2374` e `L2526`) e mistura `tcMPU=64` vs `84`. | `sqm-scripts/src/functions.sh` L418 |
| `L3-P2-207` | P2 | `network.sh:L2639-L2731`; `src/modules/network.js:L2503` | UI (`showPppoeLogsModal`) chama `pppoe-log` passando apenas `[lines]` sem `iface`, inutilizando o filtro `awk` por interface (`wan`/`wan2`) já implementado em `network.sh:L2668-L2713`. | `src/modules/network.js:L2463,L2503`; OpenWrt `ppp.sh` L150-L151 |
| `L3-P2-208` | P2 | `network.sh:L2529-L2634,L2766-L2787` | `pppoe-profiles-*` triplica o mesmo loop JSON e retorna todas as senhas em claro na listagem; `ping-target-set` não valida IP/FQDN em `custom_ip`, imprime `$custom_ip` cru no JSON e sobrescreve `track_ip` em interfaces `mwan3` `family=ipv6` com IPs IPv4; `get_configured_ping_track_ips` não filtra hostnames não-IP em `custom`. | `openwrt/packages` `mwan3track` L224; `etc/config/mwan3` |
| `L3-P2-209` | P2 | `network_ipv6_mwan.sh:L192,L203-L204,L635,L937,L1743-L1765` | `system_network_mode_get` omite `json_escape` nos 13 campos string e ignora `@wifi-iface[N]` anônimos; `enable_ipv6_dual_stack` tem prefixo de lab hardcoded `feca:e2a2`; `ark_release_per_device_ipv6_only_dhcp` testa `tag` por igualdade exata; `toggle_ipv6_device` não dá `touch` em `equipe_devices` nem configura Option 108. | RFC 8925; OpenWrt `uci` |
| `L3-P2-210` | P2 | `network_ipv6_mwan.sh:L1934-L1946,L2302,L2319` | `mwan3_reorder_rules` referencia `bypass_loopback_v4`/`v6` (18 chars > limite 15 chars do `mwan3`) e duplica o loop de `safe_*`; `safe_voip_udp` tem faixa sobreposta `50001:50004` dentro de `50000:50059`; `safe_gaming_udp` está no limite exato de 15 slots `xt_multiport`. | `openwrt/packages` `mwan3.sh` L846; Linux `xt_multiport.h` L13 |

---

## Verificação dos Guardrails Conhecidos (`AL-ARK-*`)

- **`AL-ARK-014` (`jool instance status` retorna `0` mesmo `Dead`)**: **RESPEITADO** tanto em `ark_sync_nat64_jool` (`network_ipv6_mwan.sh:L772`, valida `grep -Eq '^[[:space:]]*Running[[:space:]]*$'`) quanto em `get_ipv6_status` (`L1780`, usa `ark_jool_instance_running`).
- **`AL-ARK-018` (`python3-light` IDNA)**: N/A diretamente em `network.sh` e `network_ipv6_mwan.sh` (módulos puramente POSIX shell, não invocam `python3`).
- **`AL-ARK-021` (`user_disabled` e corrida de reativação)**: **VIOLADO** em `mwan3_toggle 0` (`network.sh:L365-L371`, não grava `user_disabled=1`), `ensure_mwan3_ark_config` (`network_ipv6_mwan.sh:L2035`, habilita sem checar `user_disabled`), `mwan3_sync_lifecycle` (`L2394-L2398`, religa sem checar `user_disabled`), e `autowan-toggle` (`network.sh:L1591-L1709`, não limpa/grava `user_disabled` ao alternar direto da UI).
- **Preservação de estado (`saved_*`)**: **PARCIALMENTE CUMPRIDO** — excelente em `save_pre_clat_state`/`clean_ipv6_clat_tunnel` (`__unset__`), `wan-save all_lan` (`saved_wan*_auto`, `saved_wan1_sqm_enabled`) e `ark_release_per_device_ipv6_only_dhcp`; **VIOLADO** em `autowan-toggle 0` (força `mwan=failover`/`wan_then_wan2`), `autowan-wan-to-lan` (`wan*.auto=1`), `lan-igmp-toggle` (`multicast_to_unicast=1`), `system_network_mode_set` (`ap`/`hub` -> `router`), `disable_ipv6_full` (deleta regras IPv6 do usuário + salva `saved_ula` antes de criar seção) e `wan-optimize-set` (`tcp_turbo=0` restaura `tcp_mtu_probing=1`/`tcp_base_mss=1024`).
- **Dual-firewall (`ark_firewall_engine`/`is_fw4`/`is_fw3`)**: **MAJORITARIAMENTE CUMPRIDO** (`mwan3_toggle`, `ark_sync_nat64_jool`, `clean_ipv6_selective_firewall`, `sync_ipv6_selective_firewall`, `mwan3_sync_lifecycle`), mas **OMITIDO** em `sync_nptv6_firewall` (`masq6=1` incompatível com `fw3` — `L3-P1-216`) e nos `nft delete flowtable` de `wan-optimize-set:L2219,L2264,L2287` (protegidos por `command -v nft`, ok, mas poderiam usar `is_fw4`).

---

## Referências consultadas

1. **RFC 9096** — *Improving the Reaction of Customer Edge Routers to IPv6 Renumbering Events* (`ND_PREFERRED_LIMIT = 2700s / 45m`, `ND_VALID_LIMIT = 5400s / 90m`, §4): `https://www.rfc-editor.org/rfc/rfc9096.txt`
2. **RFC 4861** — *Neighbor Discovery for IP version 6 (IPv6)* (`MaxRtrAdvInterval`, `MinRtrAdvInterval`, `AdvDefaultLifetime`, §6.2.1): `https://www.rfc-editor.org/rfc/rfc4861.txt`
3. **RFC 8106** — *IPv6 Router Advertisement Options for DNS Configuration* (RDNSS Type 25, §5.1): `https://www.rfc-editor.org/rfc/rfc8106.txt`
4. **RFC 8415** — *Dynamic Host Configuration Protocol for IPv6 (DHCPv6)* (UDP 546/547, `fe80::/10`): `https://www.rfc-editor.org/rfc/rfc8415.txt`
5. **RFC 4193** — *Unique Local IPv6 Unicast Addresses* (Global ID pseudo-aleatório, §3.2): `https://www.rfc-editor.org/rfc/rfc4193.txt`
6. **RFC 6146** — *Stateful NAT64*: `https://www.rfc-editor.org/rfc/rfc6146.txt`
7. **RFC 7915** — *IP/ICMP Translation Algorithm (SIIT)* (MTU mínimo 1280, fragmentação DF=0): `https://www.rfc-editor.org/rfc/rfc7915.txt`
8. **RFC 8781** — *Discovering PREF64 in Router Advertisements* (Option Type 38, `64:ff9b::/96`): `https://www.rfc-editor.org/rfc/rfc8781.txt`
9. **RFC 8925** — *IPv6-Only Preferred Option for DHCPv4* (Option 108, `V6ONLY_WAIT = 1800s`): `https://www.rfc-editor.org/rfc/rfc8925.txt`
10. **RFC 6296** — *IPv6-to-IPv6 Network Prefix Translation (NPTv6)*: `https://www.rfc-editor.org/rfc/rfc6296.txt`
11. **RFC 4638** — *Accommodating a MTU/MRU Greater Than 1492 in PPPoE* (`PPP-Max-Payload`, Baby Jumbo 1508/1500): `https://www.rfc-editor.org/rfc/rfc4638.txt`
12. **Jool (NICMx)** — Documentação CLI `instance` e `global` + código-fonte `handle_instance_status` (`Running`/`Dead` retornando 0):
    - `https://nicmx.github.io/Jool/en/usr-flags-instance.html`
    - `https://nicmx.github.io/Jool/en/usr-flags-global.html`
    - `https://raw.githubusercontent.com/NICMx/Jool/master/src/usr/nl/instance.c` (`master`)
    - `https://raw.githubusercontent.com/NICMx/Jool/master/src/usr/argp/wargp/instance.c` (`master`, L320-L365)
13. **OpenWrt `mwan3`** (`openwrt/packages`, branches `openwrt-24.10` v2.11.16 e `openwrt-25.12` v2.12.0):
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/lib/mwan3/mwan3.sh` (L46, L677-L679, L785-L987, L1090, L1206-L1222)
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-25.12/net/mwan3/files/lib/mwan3/mwan3.sh` (L785-L848)
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/usr/sbin/mwan3track` (L110-L198, L224, L346-L396)
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/init.d/mwan3`
    - `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3`
14. **OpenWrt `ppp` / `netifd` proto `pppoe`** (`openwrt/openwrt`, branches `openwrt-21.02`, `openwrt-24.10`, `openwrt-25.12`):
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/ppp.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/ppp/files/ppp.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp6-up`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/ppp/files/lib/netifd/ppp-up`
15. **OpenWrt `odhcpd` e `odhcp6c`** (`openwrt/odhcpd` commits de `openwrt-24.10` e `openwrt-25.12`; `openwrt/openwrt`):
    - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/config.c` (`openwrt-24.10`: `piofolder`)
    - `https://raw.githubusercontent.com/openwrt/odhcpd/5d7be43f8b9dec0eb47e245cfab81108bb131273/src/config.c` (`openwrt-25.12`: `piodir`)
    - `https://raw.githubusercontent.com/openwrt/odhcpd/b14cf98c914d8582f18c7b263814797366fa185d/src/router.c`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/odhcpd/files/odhcpd.defaults`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-25.12/package/network/services/odhcpd/files/odhcpd.defaults`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/odhcp6c/files/dhcpv6.script`
16. **OpenWrt `netifd`** (`openwrt/netifd`, commit `7901e66c5f27` de `openwrt-24.10`):
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/interface.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/device.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/bridge.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/vlandev.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/iprule.c`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/system-linux.c`
17. **OpenWrt `firewall4` e `firewall3`**:
    - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/etc/config/firewall` (Allow-DHCPv6 `fe80::/10`, Allow-MLD)
    - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc` (`parse_include`, `mangle_*`, `masq6`)
    - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/ruleset.uc`
    - `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/firewall4/templates/zone-masq.uc`
    - `https://raw.githubusercontent.com/openwrt/firewall3/master/zones.c` (ausência de `masq6`)
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-19.07/package/network/config/firewall/files/firewall.config` (origem histórica do `fc00::/6`)
18. **OpenWrt `464xlat`, `wireguard`, `dnsmasq`, `uhttpd`, `base-files`, `sqm-scripts` e Linux Kernel**:
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/ipv6/464xlat/files/464xlat.sh`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/utils/wireguard-tools/files/wireguard.sh`
    - `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c` (`--header` em 24.10/25.12, L568, L675)
    - `https://raw.githubusercontent.com/openwrt/uclient/007d94546749/uclient-fetch.c` (`--header` ausente em 19.07–23.05)
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/dnsmasq/files/dnsmasq.init`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/services/uhttpd/files/uhttpd.config`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/uci-defaults/12_network-generate-ula`
    - `https://raw.githubusercontent.com/tohojo/sqm-scripts/master/src/functions.sh`
    - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/include/uapi/linux/netfilter/xt_multiport.h`
    - `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/bridge/br_sysfs_br.c`
    - `https://docs.kernel.org/networking/ip-sysctl.html`
19. **POSIX, JSON, OpenWrt Docs (`uci`, `switch_configuration`, `mwan3`, `board_detect`, `wifi-scripts`) e `nftables`**:
    - `https://pubs.opengroup.org/onlinepubs/9699919799/utilities/V3_chap02.html`
    - `https://www.rfc-editor.org/rfc/rfc8259.txt`
    - `https://openwrt.org/docs/guide-user/base-system/uci`
    - `https://openwrt.org/docs/guide-user/network/switch_configuration`
    - `https://openwrt.org/docs/guide-user/network/wan/multiwan/mwan3`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/bin/board_detect`
    - `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/network/config/wifi-scripts/files/lib/netifd/wireless/mac80211.sh`
    - `https://raw.githubusercontent.com/openwrt/netifd/7901e66c5f273bceee8981bc8a0c8b0e60945f60/wireless.c`
    - `https://wiki.nftables.org/wiki-nftables/index.php/Netfilter_hooks`
