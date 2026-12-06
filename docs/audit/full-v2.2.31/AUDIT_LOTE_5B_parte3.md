# Auditoria ARK Router v2.2.31 — Lote 5B (Parte 3: Starlink, Telemetria, Mailer, Binário ELF, CGIs, Nginx e Procd)

- **Escopo:** Subsistemas Starlink (módulo shell, daemon de telemetria, mailer Resend/SMTP, helper `ark-starlink-telemetry`, binário ELF `starlink-dish`, página pública `/starlink/index.html`, serviço procd `starlink-telemetry`), CGIs expostos (`/www/cgi-bin/ark-mesh-export`, `/www/cgi-bin/ark-starlink-telemetry`) e configuração Nginx (`/etc/nginx/conf.d/ark-starlink.locations`).
- **Repositório canônico:** `GitHub/luci-app-ark-router`
- **Versão verificada:** `2.2.31` — convergente em `VERSION` (`2.2.31`), `Makefile:L4` (`PKG_VERSION:=2.2.31`) e `root/usr/lib/ark/common.sh:L8` (`ARK_ROUTER_VERSION="2.2.31"`).
- **Modo:** Somente leitura (nenhum arquivo de código-fonte foi modificado; nenhum comando destrutivo foi executado).

## Contagem de arquivos e funções

Comandos exatos executados na raiz `GitHub/luci-app-ark-router`:

```sh
# Funções shell (7 scripts)
for f in root/usr/lib/ark/modules/starlink.sh root/usr/sbin/starlink-telemetry-daemon \
  root/usr/sbin/starlink-telemetry-mailer root/usr/libexec/ark-starlink-telemetry \
  root/www/cgi-bin/ark-mesh-export root/www/cgi-bin/ark-starlink-telemetry \
  root/etc/init.d/starlink-telemetry; do
  rg -n '^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\(\)[[:space:]]*\{?' "$f"
done

# Funções/handlers JS inline (HTML)
rg -n '^\s*(async\s+)?function\s+\w+\s*\(|^\s*const\s+\w+\s*=\s*(\([^)]*\)|\w+)\s*=>|^\s*window\.\w+\s*=\s*(async\s+)?function|^\s*q\([^)]+\)\.onclick\s*=\s*\(\)\s*=>|^\(\(\)=>\{|addEventListener\([^,]+,\s*\(\)\s*=>' root/www/starlink/index.html
```

| # | Arquivo | Tipo | Linhas | Funções / unidades encontradas | Auditadas |
|---:|---|---|---:|---:|---:|
| 1 | `root/usr/lib/ark/modules/starlink.sh` | POSIX sh | 426 | 8 | 8/8 |
| 2 | `root/usr/sbin/starlink-telemetry-daemon` | POSIX sh | 443 | 11 (+ dispatch) | 11/11 |
| 3 | `root/usr/sbin/starlink-telemetry-mailer` | POSIX sh | 522 | 8 (+ dispatch) | 8/8 |
| 4 | `root/usr/libexec/ark-starlink-telemetry` | POSIX sh | 205 | 9 (+ dispatch) | 9/9 |
| 5 | `root/usr/bin/starlink-dish` | ELF aarch64 | 1.446.064 B | 1 binário ELF | 1/1 |
| 6 | `root/www/cgi-bin/ark-mesh-export` | POSIX sh CGI | 300 | 6 (+ corpo CGI) | 6/6 |
| 7 | `root/www/cgi-bin/ark-starlink-telemetry` | POSIX sh CGI | 178 | 7 (+ corpo CGI) | 7/7 |
| 8 | `root/etc/nginx/conf.d/ark-starlink.locations` | Nginx conf | 6 | 1 bloco `location` | 1/1 |
| 9 | `root/www/starlink/index.html` | HTML + JS inline | 717 | 21 funções/handlers JS | 21/21 |
| 10 | `root/etc/init.d/starlink-telemetry` | procd init | 44 | 4 | 4/4 |
| **Total** | **10 arquivos** | — | — | **74 funções/handlers + 1 ELF + 1 Nginx** | **100%** |

---

## 1. `root/usr/lib/ark/modules/starlink.sh`

`Funções encontradas: 8 | Funções auditadas: 8/8`

**Observação de cabeçalho (`L1-L12`):** `L8` usa `[ -n "${ARK_LIB_DIR}" ]` sem `:-` (falha sob `set -u` se `ARK_LIB_DIR` não estiver definida). `L12` faz `source` de `modules/network.sh`, que por sua vez faz `source` de `modules/starlink.sh` (`network.sh:L14`); a guarda `_ARK_STARLINK_SH_LOADED`/`_ARK_NETWORK_SH_LOADED` evita recursão infinita.

### `starlink_cgnat_ipv4()` (`root/usr/lib/ark/modules/starlink.sh:L14-L16`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se um endereço IPv4 pertence ao bloco CGNAT `100.64.0.0/10` (RFC 6598) usado por enlaces Starlink.
- **Contrato / forma correta de chamar:** `$1`: string IPv4. Sem globais ou `source` prévio. Exit `0` se no bloco, `1` caso contrário; stdout vazio.
- **Chamadores reais e ordem:** `starlink.sh:L190` (`starlink_public_list_json`), `root/usr/lib/ark/modules/network.sh:L1964, L2084` (ambos passam `$ipaddr`/`$wan_ip` corretamente).
- **Auditoria de engenharia:** POSIX ok, porém faz fork de `awk` em cada checagem e não valida se `$1..$4` são inteiros `0..255` (`100.64.abc.999` retorna exit `0`).
- **Confronto com upstream:** RFC 6598 §7 define `100.64.0.0/10` (`100.64.0.0`–`100.127.255.255`) — https://www.rfc-editor.org/rfc/rfc6598.
- **Sugestão:** Validar os 4 octetos estritamente em shell puro (zero forks):
  - Antes: `printf '%s' "$1" | awk -F. 'NF==4 && $1==100 && $2>=64 && $2<=127 {ok=1} END{exit !ok}'`
  - Depois:
    ```sh
    starlink_cgnat_ipv4() {
    	local o1 o2 o3 o4 rest
    	case "$1" in
    		100.*.*.*) ;;
    		*) return 1 ;;
    	esac
    	o1="${1%%.*}"; rest="${1#*.}"
    	o2="${rest%%.*}"; rest="${rest#*.}"
    	o3="${rest%%.*}"; o4="${rest#*.}"
    	case "$o1$o2$o3$o4" in ''|*[!0-9]*) return 1 ;; esac
    	case "$o4" in *.*) return 1 ;; esac
    	[ "$o2" -ge 64 ] && [ "$o2" -le 127 ] && [ "$o3" -le 255 ] && [ "$o4" -le 255 ]
    }
    ```
  - Impacto: elimina fork `awk` e rejeita strings malformadas.

### `starlink_active_wan_get()` (`root/usr/lib/ark/modules/starlink.sh:L18-L35`) — Nota: A
- **O que faz e papel arquitetural:** Retorna o nome lógico da WAN Starlink ativa (usada na rota padrão para `192.168.100.1/32` pelo app oficial Starlink).
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`active_wan_networks`, `sqm_device_for_network`). Imprime nome da WAN (default `wan`) sem newline; exit `0`.
- **Chamadores reais e ordem:** `starlink.sh:L176, L220`; `root/usr/lib/ark/modules/ezsetup.sh:L2110` (`features`). Todos sem argumentos, ordem correta.
- **Auditoria de engenharia:** Declara `local` corretamente (`L19`). Em `L22`, `awk` não dá `exit` após primeira linha caso haja múltiplas rotas com métricas diferentes para `192.168.100.1/32`, concatenando nomes com newline em `cur_dev`.
- **Confronto com upstream:** `ip -4 route show exact 192.168.100.1/32` conforme `iproute2` (`ip-route(8)`) e OpenWrt `ip-tiny`/`ip-full`; alvo `192.168.100.1` conforme `sparky8512/starlink-grpc-tools` (`starlink_grpc.py:L699`).
- **Sugestão (`L5B-P2-322`):** Encerrar `awk` na primeira rota e usar `local` em `starlink.sh`:
  ```sh
  # Antes (starlink.sh:L22)
  cur_dev="$(ip -4 route show exact 192.168.100.1/32 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") print $(i+1)}' || true)"

  # Depois
  cur_dev="$(ip -4 route show exact 192.168.100.1/32 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}' || true)"
  ```
  Impacto: evita concatenação com newline quando há 2 rotas com métricas distintas.

### `starlink_active_wan_set()` (`root/usr/lib/ark/modules/starlink.sh:L37-L60`) — Nota: C
- **O que faz e papel arquitetural:** Persiste a WAN Starlink ativa em UCI (`equipe_dashboard.starlink.active_wan`) e aplica rota `/32` de runtime para `192.168.100.1`.
- **Contrato / forma correta de chamar:** `$1`: nome lógico WAN (`^wan([0-9]+)?$`). Requer `uci`, `ubus`, `jsonfilter`, `ip`. Não adquire `ark_mutation.lock`. Imprime `ok`; sai com `exit 2`/`exit 3` em erro.
- **Chamadores reais e ordem:** `starlink.sh:L223` via `equipe-dashboard-control starlink-active-wan-set <wan>` chamado por `src/modules/starlink.js:L61`.
- **Auditoria de engenharia:** (1) Usa `exit 2`/`exit 3` (`L40-L41`) dentro de função de biblioteca em vez de `return` (encerra shell se `source`ado). (2) Sem `ark_mutation.lock` durante `uci commit equipe_dashboard` (`L44`). (3) Rota `ip -4 route replace 192.168.100.1/32 ... metric 1` (`L54, L56`) é **efêmera**: nenhum hook em `root/etc/hotplug.d/iface/` a restaura após reconexão WAN ou reboot. (4) Não invalida `/tmp/ark-features.cache` (`ezsetup.sh:L2110` continua devolvendo a `active_wan` antiga por até 20 s).
- **Confronto com upstream:** `ubus call network.interface.<wan> status` e `jsonfilter` válidos em OpenWrt `netifd` (`19.07`–`25.x`); `ip -4 route replace` padrão `iproute2`.
- **Sugestão:** Trocar `exit` por `return`, adquirir lock de mutação, remover `/tmp/ark-features.cache` e restaurar a rota em hotplug `ifup` quando `equipe_dashboard.starlink.active_wan` corresponder à interface.
  - Antes: `printf '%s' "$wan" | grep -Eq '^wan([0-9]+)?$' || { echo 'WAN invalida' >&2; exit 2; }`
  - Depois: `printf '%s' "$wan" | grep -Eq '^wan([0-9]+)?$' || { echo 'WAN invalida' >&2; return 2; }` + `rm -f /tmp/ark-features.cache 2>/dev/null || true`.
  - Impacto: confiabilidade após reconexão/reboot e consistência imediata na UI.

### `starlink_wan_port()` (`root/usr/lib/ark/modules/starlink.sh:L62-L75`) — Nota: B
- **O que faz e papel arquitetural:** Mapeia o nome lógico de WAN (`wan`, `wan2`…) para a porta TCP local dedicada (`9201`, `9202`…).
- **Contrato / forma correta de chamar:** `$1`: nome da WAN. Sem dependências. Imprime número da porta; exit `0`.
- **Chamadores reais e ordem:** `starlink.sh:L125` (`starlink_setup_policy_routing`), `starlink.sh:L187` (`starlink_public_list_json`). (Lógica duplicada em `root/usr/libexec/ark-starlink-telemetry:L27-L39` `wan_to_port()`.)
- **Auditoria de engenharia:** Em `L69-L71`, `wan[0-9]*)` casa com `wan08` (erro de sintaxe octal no `$((9200 + num))` do BusyBox ash!) e `wan2_alt` (erro aritmético), além de não limitar porta `<= 65535`.
- **Confronto com upstream:** POSIX Shell Arithmetic Expansion (IEEE Std 1003.1) e BusyBox `ash` interpretam literais com `0` à esquerda como octal (`08`/`09` = erro de sintaxe).
- **Sugestão:** Sanitizar `num` removendo zeros à esquerda e validando dígitos estritos e limite `1..56335`:
  - Antes: `wan[0-9]*) num="${1#wan}"; echo "$((9200 + num))" ;;`
  - Depois:
    ```sh
    wan[0-9]*)
    	num="${1#wan}"
    	case "$num" in ''|*[!0-9]*) echo 9201; return 0 ;; esac
    	num="${num#"${num%%[!0]*}"}"
    	[ -n "$num" ] && [ "$num" -le 56335 ] && echo "$((9200 + num))" || echo 9201
    	;;
    ```
  - Impacto: impede aborto de script em nomes WAN com zero à esquerda ou sufixos.

### `starlink_wan_table()` (`root/usr/lib/ark/modules/starlink.sh:L77-L90`) — Nota: B
- **O que faz e papel arquitetural:** Mapeia a WAN lógica para a tabela de roteamento Linux dedicada (`5101`, `5102`…).
- **Contrato / forma correta de chamar:** `$1`: nome da WAN. Imprime ID numérico da tabela; exit `0`.
- **Chamadores reais e ordem:** `starlink.sh:L126` (`starlink_setup_policy_routing`).
- **Auditoria de engenharia:** Mesma vulnerabilidade octal/não-numérica de `starlink_wan_port()` (`wan08` / `wan2foo` quebra `$((5100 + num))`). Adicionalmente, `table` é reutilizado diretamente como `fwmark` em `L127` (`0x13ed`…), o que gera colisão de bits com `mwan3` (ver `starlink_setup_policy_routing`).
- **Confronto com upstream:** Linux `rtnetlink` aceita tabelas `1..4294967295` (exceto reservadas `253..255`), portanto `5101+` é válido como `table`, mas impróprio como `fwmark` sem máscara disjunta de `mwan3`.
- **Sugestão:** Aplicar a mesma sanitização decimal/faixa de `starlink_wan_port()` e desacoplar o cálculo de `fwmark` do número da tabela.

### `starlink_setup_policy_routing()` (`root/usr/lib/ark/modules/starlink.sh:L92-L169`) — Nota: D
- **O que faz e papel arquitetural:** Configura `sysctl route_localnet`, tabelas `ip route`/`ip rule` por WAN e tabela nftables `inet ark_starlink` para DNAT/masquerade das portas `9201+` até `192.168.100.1:9200`, registrando include persistente no `firewall`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`is_fw4`, `active_wan_networks`), `nft`, `ip`, `ubus`, `jsonfilter`, `uci`, `sysctl`. Não usa `ark_mutation.lock`. Exit `0` sempre (ignora erros com `|| true`).
- **Chamadores reais e ordem:** `starlink.sh:L174` (`starlink_public_list_json` — disparado por `GET` público!), `starlink.sh:L216` (`starlink-setup-ports`), `root/usr/lib/ark/modules/network.sh:L801, L1186`, `root/usr/sbin/starlink-telemetry-daemon:L241` e `root/usr/libexec/ark-starlink-telemetry:L152` (via CLI `starlink-setup-ports`).
- **Auditoria de engenharia:**
  1. **Colisão de `fwmark` com `mwan3` (`L127-L143`) — P0 (`L5B-P0-309`):** `mark="$(printf '0x%x' "$table")"` produz `0x13ed` (`5101`) e `0x13ee` (`5102`). Bits `8..13` (`0x1300`) colidem diretamente com a máscara padrão `0x3F00` do `mwan3`! Como `mwan3` opera em `mangle` sobrescrevendo/mascarando `0x3F00`, o `fwmark` da telemetria Starlink é corrompido ou capturado pelas regras do `mwan3`.
  2. **Exposição da porta gRPC read-write para `br-*` (incluindo rede Guest!) (`L140-L141`) — P0 (`L5B-P0-309`):** `iifname { "lo", "br-*", "wg*", "zt*" }` casa com `br-guest` e encaminha TCP `9201+` direto para `192.168.100.1:9200` (API gRPC **sem autenticação** da Starlink, que aceita `reboot`, `stow` e `set-heater-*`!). Além disso, `L99` ativa `br-lan.route_localnet=1` desnecessariamente (o destino DNAT `192.168.100.1` não é `127/8`; apenas `lo` precisa de `route_localnet=1` para `output_nat`), enfraquecendo a mitigação da CVE-2020-8558 na LAN.
  3. **Sem suporte `fw3` (`L101-L103`):** `if ! is_fw4; then return 0; fi` aborta sem criar `ip route`, `ip rule` nem regras `iptables`, quebrando telemetria multi-Starlink em OpenWrt `19.07`–`21.02` (viola governança dual-firewall).
  4. **Flash wear & opção inválida no `fw4` (`L153-L165`):** Escreve `/etc/ark/ark_starlink.nft`, `/etc/ark/apply_starlink.sh` e faz `uci commit firewall` **em toda invocação**, sem verificar se houve mudança (`cmp -s`), e grava `firewall.ark_starlink.reload='1'` (`L164`), que é **UNSUPPORTED** no `fw4` (gera aviso em todo reload do firewall).
  5. **Perda de `ip route`/`ip rule` após reboot (`L155-L158`):** `/etc/ark/apply_starlink.sh` só recarrega `nft -f /etc/ark/ark_starlink.nft`, mas nunca restaura `ip route ... table 5101+` nem `ip rule fwmark ... lookup 5101+`! E `L136` nunca limpa regras/rotas obsoletas se uma WAN for removida.
  6. **Corrida sem lock (`L107`):** `/tmp/ark_starlink.nft.$$` sem `ark_mutation.lock` permite concorrência entre `network.sh`, daemon e CGI `action=list`.
- **Confronto com upstream:**
  - `mwan3` `mmx_mask '0x3F00'`: `openwrt/packages` (`openwrt-24.10`) `net/mwan3/files/etc/config/mwan3:L5` — https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3
  - `fw4` `reload` UNSUPPORTED: `openwrt/firewall4` (`master`) `root/usr/share/ucode/fw4.uc:L3500-L3513` — https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc
  - Kernel `route_localnet`: `torvalds/linux` (`v6.12`) `Documentation/networking/ip-sysctl.rst:L1738-L1742` — https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12
- **Sugestão:** Usar `fwmark` fora de `0x3F00` (ex.: `0x40000000 | table` com máscara `0xffff0000` ou `0x00100000 + idx` e `ip rule add fwmark 0x00100001/0x00ff0000 lookup 5101`), restringir `iifname` a `{ "lo" }` (ou LAN explícita `br-lan` sem `br-*` quando exposição direta for explicitamente opt-in), remover `firewall.ark_starlink.reload='1'`, só gravar em `/etc/ark` quando `cmp -s` detectar alteração e adicionar fallback `fw3` (`iptables`).
  - Antes:
    ```sh
    mark="$(printf '0x%x' "$table")"
    prerouting_rules="${prerouting_rules}\t\tiifname { \"lo\", \"br-*\", \"wg*\", \"zt*\" } fib daddr type local tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
    uci -q set firewall.ark_starlink.reload='1'
    ```
  - Depois:
    ```sh
    mark="$(printf '0x4000%04x' "$table")"
    # Expor portas 9201+ apenas em loopback (ou LAN explícita, jamais br-* / guest)
    output_nat_rules="${output_nat_rules}\t\tip daddr 127.0.0.1 tcp dport $port counter dnat ip to 192.168.100.1:9200\n"
    mangle_out_rules="${mangle_out_rules}\t\tip daddr 127.0.0.1 tcp dport $port counter meta mark set $mark\n"
    # Sem uci set firewall.ark_starlink.reload='1' (UNSUPPORTED em fw4)
    ```
  - Impacto: elimina colisão com `mwan3`, bloqueia acesso não autenticado de rede Guest à gRPC da antena e reduz escritas em flash.

### `starlink_public_list_json()` (`root/usr/lib/ark/modules/starlink.sh:L171-L204`) — Nota: C
- **O que faz e papel arquitetural:** Serializa em JSON a lista de WANs ativas com heurística `likely_starlink`, porta dedicada e `active_wan` para a página pública `/starlink/`.
- **Contrato / forma correta de chamar:** Sem argumentos. Requer `common.sh` (`active_wan_networks`, `sqm_device_for_network`, `json_escape`, `bool`) e funções internas do módulo. Imprime JSON em stdout; exit `0`.
- **Chamadores reais e ordem:** `starlink.sh:L213` via `equipe-dashboard-control starlink-public-list`, invocado pelo CGI público `root/www/cgi-bin/ark-starlink-telemetry:L157`.
- **Auditoria de engenharia:** (1) `L173-L175` chama `starlink_setup_policy_routing()` (que altera `sysctl`, `ip rule`, `nft` e faz `uci commit firewall`) durante um `GET` declarado somente leitura! (2) `L195` marca `gateway = 192.168.1.1` como `likely_starlink=true` (falso positivo na maioria dos modems/ONTs domésticos). (3) `L199` usa variável `label` sem declará-la `local`. (4) Expõe IPs públicos/privados e gateways de **todas** as WANs (inclusive não-Starlink) em endpoint sem autenticação quando `public_view=1`.
- **Confronto com upstream:** `ubus call network.interface.<sec> status` e `jsonfilter` compatíveis com OpenWrt `netifd`. DNS Starlink `198.54.100.x` e CGNAT `100.64.0.1` são heurísticas conhecidas; `192.168.1.1` é o gateway padrão mais comum em roteadores/ONTs genéricos (RFC 1918), não específico da Starlink.
- **Sugestão:** Remover side-effect `starlink_setup_policy_routing` deste endpoint GET (preparar portas em `starlink-public-toggle 1` e boot), declarar `local label`, e remover a regra genérica `192.168.1.1` (ou testar conectividade real em `192.168.100.1`).

### `handle_starlink()` (`root/usr/lib/ark/modules/starlink.sh:L206-L426`) — Nota: D
- **O que faz e papel arquitetural:** Dispatcher RPC/CLI para todas as ações `starlink-*` do `equipe-dashboard-control` (telemetria, rota ativa, visualização pública, configuração do daemon/mailer, teste de e-mail e flush manual).
- **Contrato / forma correta de chamar:** `$1`: subcomando (`starlink-telemetry`, `starlink-public-list`, `starlink-setup-ports`, `starlink-active-wan-get`, `starlink-active-wan-set`, `starlink-public-toggle`, `starlink-telemetry-status`, `starlink-telemetry-toggle`, `starlink-always-show-toggle`, `starlink-telemetry-config-get`, `starlink-telemetry-config-set`, `starlink-telemetry-send-test`, `starlink-telemetry-test-status`, `starlink-telemetry-flush`), `$2..$N`: argumentos específicos. Requer `common.sh`, `validation.sh`. Sem `ark_mutation.lock`.
- **Chamadores reais e ordem:** `root/usr/sbin/equipe-dashboard-control:L306-L308`; front-end `src/modules/starlink.js:L61, L124, L137, L174, L213, L244, L264, L274, L769`; CGIs `root/www/cgi-bin/ark-starlink-telemetry:L157, L165`; daemon `starlink-telemetry-daemon:L241`; helper `ark-starlink-telemetry:L152`. Todos passam subcomando e argumentos na ordem esperada.
- **Auditoria de engenharia:**
  1. **Exposição de segredos em texto plano (`L278, L286, L296, L304`) — P0 (`L5B-P0-308`):** `starlink-telemetry-config-get` devolve `resend_api_key` e `smtp_pass` em texto plano no JSON (e `ezsetup.sh:L2100-L2139` replica o mesmo vazamento no endpoint `features`, gravando-os em `/tmp/ark-features.cache` com permissão `0644`!). Além disso, `L242` e `L263` (`toggle` / `always-show-toggle`) fazem `touch` + `uci commit` sem `chmod 600` em `/etc/config/starlink_telemetry` (que nasce `0644` no pacote/Makefile!).
  2. **Falso positivo de sucesso + JSON injection + escrita não-atômica em `starlink-telemetry-send-test` (`L382-L409`) — P1 (`L5B-P1-318`):**
     - `L386, L398`: decide sucesso com `grep -q "sucesso"` na saída combinada (`2>&1`) em vez do **exit code** do mailer! Como o mailer loga `Disparando e-mail via SMTP para $email_to...` (`mailer:L475`), qualquer endereço contendo `sucesso` (ex.: `sucesso@empresa.com`) retorna `success: true` **mesmo quando o envio falha**!
     - `L388, L400`: interpola `$id` no JSON **sem `json_escape "$id"`** (quebra/injeção de JSON).
     - `L395, L400, L402`: sobrescreve `/tmp/starlink-telemetry-test.status` diretamente (`>`) sem `mv` atômico nem lock; subshell `L396-L404` omite `</dev/null`.
  3. **Delta UCI sujo em validação parcial (`L314-L369`) — P1 (`L5B-P1-318`):** Se o 5º par `key=value` falhar com `exit 2`, os 4 pares anteriores ficam gravados em `/tmp/.uci/starlink_telemetry` sem commit (nem `uci revert`), contaminando o próximo `uci commit`. Chaves inválidas como `max_history_hours=abc` ou `provider=foo` são silenciosamente ignoradas com `ok`. `email_from` (`L341-L345`) aceita espaços/vírgulas que quebram `msmtprc`.
  4. **Duplo restart procd (`L369-L375`):** `uci commit starlink_telemetry` aciona `procd_add_reload_trigger` (após 1 s) **e** `L375` chama `/etc/init.d/starlink-telemetry restart` imediatamente -> 2 restarts seguidos.
  5. **Sem `local` em toda a função (26 variáveis globais vazadas)**; `L288-L305` interpola `max_history_hours` e `email_interval` sem validar se são numéricos (JSON inválido se corrompidos); `L253-L256` faz `kill "$(cat /var/run/starlink-telemetry.pid)"` manualmente após `/etc/init.d/starlink-telemetry stop` (risco de PID reusado).
- **Confronto com upstream:** `libuci` (`openwrt/uci` `master/file.c:L822`) preserva o `st_mode` existente no `uci commit`; como `root/etc/config/starlink_telemetry` entra `0644` no pacote, permanece legível a qualquer usuário até `chmod 600` explícito. `procd.sh:L45` define `PROCD_RELOAD_DELAY=1000` (disparando reload assíncrono no `uci commit`).
- **Sugestão:** Mascarar segredos em `config-get` e `features` (retornar `has_resend_api_key: true` / `has_smtp_pass: true`, jamais a chave em claro, e nunca gravá-la em `/tmp/ark-features.cache`), aplicar `chmod 600` no `Makefile`/`postinst` para `/etc/config/starlink_telemetry`, validar todos os pares antes de `uci set` (ou `uci revert` em erro), checar o **exit code** real do mailer, escapar `$id` com `json_escape` e gravar `.status` via `mv -f`.
  - Antes (`L385-L388`):
    ```sh
    out="$(/usr/sbin/starlink-telemetry-mailer send-test 2>&1 || true)"
    if printf '%s' "$out" | grep -q "sucesso"; then
    	id="$(printf '%s' "$out" | grep -o 'ID: [^ ]*' | head -n 1 || printf 'ok')"
    	printf '{"success":true,"message":"Relatório executivo enviado com sucesso! %s","output":"%s"}\n' "$id" "$(json_escape "$out")"
    ```
  - Depois:
    ```sh
    if out="$(/usr/sbin/starlink-telemetry-mailer send-test 2>&1)"; then
    	id="$(printf '%s' "$out" | sed -n 's/.*\(ID: [^[:space:]]*\).*/\1/p' | head -n 1)"
    	[ -n "$id" ] || id="ok"
    	printf '{"success":true,"message":"Relatório executivo enviado com sucesso! %s","output":"%s"}\n' "$(json_escape "$id")" "$(json_escape "$out")"
    ```
  - Impacto: elimina vazamento de credenciais SMTP/Resend, falso positivo de envio e quebra de JSON.

---

## 2. `root/usr/sbin/starlink-telemetry-daemon`

`Funções encontradas: 11 | Funções auditadas: 11/11` (+ bloco CLI dispatch `L438-L443`).

**Observação de configuração (`L8-L13`):** `RAM_DIR` e `FLASH_DIR` são hardcoded (`/tmp/starlink_telemetry` e `/etc/starlink_history`), ignorando `option ram_dir` e `option flash_dir` declarados em `root/etc/config/starlink_telemetry:L9-L10`.

### `log()` (`root/usr/sbin/starlink-telemetry-daemon:L15-L17`) — Nota: S
- **O que faz e papel arquitetural:** Envia mensagem de log ao `logd`/syslog com tag `starlink-telemetry`.
- **Contrato / forma correta de chamar:** `$1`: texto. Exit code de `logger`.
- **Chamadores reais e ordem:** `L140, L163, L180, L199, L205, L211, L220, L247, L269`. Todos corretos.
- **Auditoria de engenharia:** POSIX limpo, citação correta (`"$1"`).
- **Confronto com upstream:** `logger -t <tag> <msg>` padrão BusyBox/OpenWrt `logd`.

### `is_enabled()` (`root/usr/sbin/starlink-telemetry-daemon:L19-L23`) — Nota: A
- **O que faz e papel arquitetural:** Verifica se `starlink_telemetry.global.enabled` está configurado como `'1'`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê global `CONF`. Exit `0` se habilitado, `1` caso contrário.
- **Chamadores reais e ordem:** `L219` (`daemon_run`), `L268` (a cada 10 ticks no loop), `L427` (`daemon_status`).
- **Auditoria de engenharia:** Declara `local en`, seguro. Chamar `uci` a cada 10 ticks dentro do loop (`L267-L268`) gera fork recorrente evitável via reload/sinal `procd`.
- **Confronto com upstream:** `uci -q get` padrão OpenWrt.
- **Sugestão:** Controlar parada via `SIGTERM` do `procd` (reduz forks periódicos de `uci`).

### `get_wan_device()` (`root/usr/sbin/starlink-telemetry-daemon:L25-L32`) — Nota: B
- **O que faz e papel arquitetural:** Resolve o dispositivo de rede (`l3_device` -> `device` -> UCI) para uma interface lógica WAN.
- **Contrato / forma correta de chamar:** `$1`: nome da interface UCI (ex.: `wan`, `wan2`). Imprime nome do dispositivo ou vazio.
- **Chamadores reais e ordem:** `L293, L294` dentro do loop de 1 s em `daemon_run()`.
- **Auditoria de engenharia:** Faz **2 chamadas `ubus call` duplicadas** (`L28` e `L29`) quando `l3_device` está vazio (ex.: interface desconectada), mais `uci get` (`L30`) — executadas para WAN1 e WAN2 **a cada 1 segundo** (4 a 10 forks/s desperdiçados!).
- **Confronto com upstream:** `ubus call network.interface.<iface> status` retorna `l3_device` e `device` no mesmo JSON (`netifd`).
- **Sugestão:** Capturar o JSON de `ubus` uma única vez (e fazer cache por 15–30 s em vez de chamar a cada 1 s).
  - Antes: duas chamadas `ubus call ... | jsonfilter` em `L28-L29`.
  - Depois: `status_json="$(ubus call "network.interface.${iface}" status 2>/dev/null)"` e extrair com um único `jsonfilter` (revalidado apenas a cada 15 s).
  - Impacto: reduz ~4–8 forks/s no loop principal.

### `probe_wan_ping()` (`root/usr/sbin/starlink-telemetry-daemon:L34-L54`) — Nota: B
- **O que faz e papel arquitetural:** Sonda conectividade e latência ICMP de fallback de uma WAN usando `ping` vinculado à interface.
- **Contrato / forma correta de chamar:** `$1`: device, `$2`: alvo IP (default `1.1.1.1`). Imprime `UP|<lat>|0` ou `DOWN|999|100`; exit `0`/`1`.
- **Chamadores reais e ordem:** `L329, L344` (`daemon_run`). Argumentos corretos.
- **Auditoria de engenharia:** (1) `L43` usa `ping -c 1 -W 1 -I "$dev"` (respeita `AL-ARK-001`, inteiros apenas). (2) `L44` testa `grep -q "1 packets received"` — funciona com BusyBox `ping`, mas **falha 100%** se `iputils-ping` estiver instalado (imprime `"1 received"`). (3) `L46`: se `sed` não casar `time=... ms`, inventa latência falsa `25.0`. (4) Quando WAN está offline, `ping -W 1` bloqueia 1 s por WAN no loop síncrono.
- **Confronto com upstream:** BusyBox `networking/ping.c:L492` (`"%lu packets received, "`) — https://raw.githubusercontent.com/mirror/busybox/master/networking/ping.c; `iputils-ping` imprime `"1 received"`.
- **Sugestão (`L5B-P2-323`):** Compatibilizar regex de `ping` com BusyBox e `iputils-ping`:
  ```sh
  # Antes (starlink-telemetry-daemon:L42-L44)
  if printf '%s' "$out" | grep -q "1 packets received"; then
      lat="$(printf '%s' "$out" | sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' | head -n 1)"
      [ -n "$lat" ] || lat="25.0"

  # Depois
  if printf '%s' "$out" | grep -Eq '1 (packets )?received'; then
      lat="$(printf '%s' "$out" | sed -n 's/.*time=\([0-9.]*\)[[:space:]]*ms.*/\1/p' | head -n 1)"
      [ -n "$lat" ] || lat="0"
  ```
  Impacto: evita falso `DOWN` com `iputils-ping` e elimina latência fictícia `25.0`.

### `probe_starlink_grpc()` (`root/usr/sbin/starlink-telemetry-daemon:L56-L81`) — Nota: D
- **O que faz e papel arquitetural:** Consulta telemetria real da antena Starlink via `/usr/libexec/ark-starlink-telemetry query` e normaliza latência, perda e obstrução para o CSV.
- **Contrato / forma correta de chamar:** `$1`: porta (NÃO usada — `SC2034`!), `$2`: device físico, `$3`: nome lógico da WAN (`iface`). Imprime `UP|<lat>|<loss>|<obstr>|OK`; exit `0` se bem-sucedido, `1` caso contrário.
- **Chamadores reais e ordem:** `L322, L337` (`daemon_run`). Passa `("9201", "$wan1_dev", "$wan1_name")` e `("9202", "$wan2_dev", "$wan2_name")`.
- **Auditoria de engenharia:**
  1. **BUG CRÍTICO — Incompatibilidade total de schema JSON (`L70-L72`) — P0 (`L5B-P0-301`):** Extrai `@.pop_ping_latency_ms`, `@.pop_ping_drop_rate` e `@.fraction_obstruction`! Contudo, o binário `root/usr/bin/starlink-dish` (confirmado via inspeção da `.rodata` + consumidores `src/modules/starlink.js:L772-L782` e `root/www/starlink/index.html:L599-L613`) **NÃO emite nenhum desses 3 campos** (a string `fraction_obstruction` sequer existe no binário — `count=0`!): o JSON real emite **`latency_ms`**, **`drop_rate`** e **`fraction_obstructed`**! Consequentemente, TODA coleta gRPC real falha nos 3 `jsonfilter` e grava eternamente os valores sintéticos de fallback **`25.0 ms` / `0.00%` / `0.00%`**!
  2. **Heurística de escala ambígua (`L74`):** `if (v > 0 && v <= 1.0) v = v * 100.0;` converte uma perda real de `0.5%` (se `drop_rate` já vier em `%`, conforme `index.html:L611` e `starlink.js:L782`) em `50.00%`, disparando falso alerta de perda severa (`>= 15%`).
  3. **Pré-teste `ping -I "$dev" 192.168.100.1` (`L63`):** Em Dual-Starlink, `wan2` não tem rota `192.168.100.1/32` na tabela `main` (só na tabela `5102`), podendo falhar o ping e impedir consulta gRPC na WAN2 (que deveria usar a porta dedicada `9202`).
  4. **Parâmetro `$port` morto (`L57`)** e **overhead pesado**: dispara `ark-starlink-telemetry` + binário Rust Tokio `starlink-dish` a cada 1 s.
- **Confronto com upstream:** Protobuf upstream `sparky8512/starlink-grpc-tools` (`starlink_grpc.py:L60, L66, L72, L960-L965` — https://raw.githubusercontent.com/sparky8512/starlink-grpc-tools/main/starlink_grpc.py) usa `pop_ping_latency_ms`, `pop_ping_drop_rate` e `fraction_obstructed` (não `fraction_obstruction`), mas o wrapper local `root/usr/bin/starlink-dish` (`src/main.rs`) traduz para `latency_ms`, `drop_rate`, `fraction_obstructed`.
- **Sugestão:** Corrigir os seletores `jsonfilter` para os nomes reais emitidos por `starlink-dish` (com fallback para nomes protobuf apenas se ausentes), sem fallback numérico silencioso de `25.0` e sem heurística ambígua `<= 1.0`.
  - Antes (`L70-L76`):
    ```sh
    lat="$(printf '%s' "$res" | jsonfilter -e '@.pop_ping_latency_ms' 2>/dev/null || printf '25.0')"
    loss="$(printf '%s' "$res" | jsonfilter -e '@.pop_ping_drop_rate' 2>/dev/null || printf '0.0')"
    obstr="$(printf '%s' "$res" | jsonfilter -e '@.fraction_obstruction' 2>/dev/null || printf '0.0')"
    ```
  - Depois:
    ```sh
    lat="$(printf '%s' "$res" | jsonfilter -e '@.latency_ms' -e '@.pop_ping_latency_ms' 2>/dev/null | head -n 1)"
    loss="$(printf '%s' "$res" | jsonfilter -e '@.drop_rate' -e '@.pop_ping_drop_rate' 2>/dev/null | head -n 1)"
    obstr="$(printf '%s' "$res" | jsonfilter -e '@.fraction_obstructed' 2>/dev/null | head -n 1)"
    [ -n "$lat" ] || return 1
    ```
  - Impacto: restaura coleta real de latência, perda e obstrução de antenas Starlink.

### `simulate_starlink_sample()` (`root/usr/sbin/starlink-telemetry-daemon:L83-L113`) — Nota: B
- **O que faz e papel arquitetural:** Gera amostras sintéticas determinísticas de duas antenas Starlink (com handovers defasados a cada 15 s e perda simultânea a cada 120 ticks) para modo `sample_mode=simulate`.
- **Contrato / forma correta de chamar:** `$1`: inteiro `tick`. Imprime 2 linhas `UP|<lat>|<loss>|<obstr>|OK` em stdout.
- **Chamadores reais e ordem:** `L305` (`daemon_run`).
- **Auditoria de engenharia:** Faz 2 a 4 forks de `awk` por segundo quando um único `awk` pode emitir ambas as linhas (e sem precisar de `head`/`tail`/10× `cut` em `L306-L319`). Funcionalmente correta.
- **Confronto com upstream:** `awk` POSIX (`srand`/`rand`) compatível com BusyBox `awk`.
- **Sugestão:** Consolidar as duas linhas em uma única invocação `awk` (reduz de 16 para 1 fork/s no modo simulação).

### `check_startup_backlog()` (`root/usr/sbin/starlink-telemetry-daemon:L115-L156`) — Nota: B
- **O que faz e papel arquitetural:** Na inicialização do daemon, verifica se há histórico `.csv.gz` pendente na flash e dispara o mailer em segundo plano após aguardar conectividade por até 90 s.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `CONF`, `FLASH_DIR`, `LAST_EPOCH_FILE`.
- **Chamadores reais e ordem:** `L245` (`daemon_run`).
- **Auditoria de engenharia:** (1) `L117` usa `ls -1 "${FLASH_DIR}"/*.csv.gz | wc -l` (`SC2012`). (2) `L125, L139`: `$last_send` não é sanitizado contra conteúdo vazio/não-numérico antes de `[ "$last_send" -eq 0 ]` (erro `bad number` se arquivo corrompido). (3) `L143`: declara `local wait_sec=0` dentro de subshell em background `( ... ) &` (funciona em BusyBox ash por herdar contexto da função, mas não é portável). (4) Sem lock com `check-and-send`, podendo disparar dois e-mails simultâneos se virar a hora nos primeiros 90 s após o boot.
- **Confronto com upstream:** BusyBox `ping -c 1 -W 2` válido (inteiros, respeita `AL-ARK-001`).
- **Sugestão:** Sanitizar `last_send` (`case "$last_send" in ''|*[!0-9]*) last_send=0 ;; esac`), substituir `ls` por contador de glob e usar lock compartilhado no mailer.

### `flush_ram_to_flash()` (`root/usr/sbin/starlink-telemetry-daemon:L158-L208`) — Nota: D
- **O que faz e papel arquitetural:** Compacta arquivos CSV de horas concluídas (ou todos, se `$1=""`) de `/tmp/starlink_telemetry` para `/etc/starlink_history/*.csv.gz` e executa retenção circular com tentativa de envio pré-purge.
- **Contrato / forma correta de chamar:** `$1`: hora atual `YYYYMMDD_HH` (a preservar em RAM) ou `""` (flush total). Sem lock de concorrência!
- **Chamadores reais e ordem:** `L212` (`on_exit` com `""`), `L284` (virada de hora com `"$now_hour"`), `L391` (a cada `flush_ticks` com `"$now_hour"`), `L441` (CLI `flush` com `""` — chamado por `init.d/starlink-telemetry:L33` `stop_service`, `starlink.sh:L419`, `common.sh:L1601`).
- **Auditoria de engenharia:**
  1. **PERDA DE DADOS POR SOBRESCRITA E CORRIDA (`L177-L179`) — P0 (`L5B-P0-302`):** `gzip -c "$csv" > "${target}.tmp" && mv -f "${target}.tmp" "$target"` **sobrescreve incondicionalmente** `${FLASH_DIR}/${YYYYMMDD_HH}.csv.gz` se já existir! Ao executar `flush` manual (ou `stop_service` antes de `procd_kill` -> `on_exit`), o primeiro flush remove `active_${hour}.csv` e grava 30–59 min em `${hour}.csv.gz`; o daemon cria novo `active_${hour}.csv` com 1–2 amostras; o flush seguinte **apaga todos os minutos anteriores**! Além disso, o comando CLI `flush` (`L441`) roda **sem lock**, correndo diretamente contra o daemon ativo.
  2. **Perda de dados se e-mail pré-purge falhar (`L198-L206`) — P1 (`L5B-P1-320`):** Chama `starlink-telemetry-mailer send-daily 2>/dev/null || true` de forma **síncrona** (bloqueia o loop de 1 s por até 20 s+), ignora falha de envio e **apaga imediatamente** os arquivos antigos!
  3. **Purge por `mtime` (`L203`):** `ls -1t` ordena por mtime em vez do carimbo `YYYYMMDD_HH` no nome; se NTP ajustou o relógio após gravação, remove arquivos mais recentes.
  4. **Guarda de espaço falha sem `/overlay` (`L161-L165`):** `df -k /overlay` retorna vazio em alvos x86_64/ext4 sem mountpoint `/overlay`, desabilitando a proteção de 1 MB livre.
- **Confronto com upstream:** `df -Pk "$FLASH_DIR"` é POSIX (IEEE Std 1003.1) e funciona em `overlayfs`, `jffs2`, `ubifs` e `ext4`.
- **Sugestão:** Proteger `flush_ram_to_flash()` com diretório de lock (`/tmp/ark_starlink_flush.lock`), fazer merge quando `"$target"` já existir e checar espaço em `"$FLASH_DIR"`:
  - Antes (`L177-L179`):
    ```sh
    local target="${FLASH_DIR}/${base#active_}.csv.gz"
    gzip -c "$csv" > "${target}.tmp" && mv -f "${target}.tmp" "$target"
    rm -f "$csv"
    ```
  - Depois:
    ```sh
    local target="${FLASH_DIR}/${base#active_}.csv.gz"
    if [ -s "$target" ]; then
    	( zcat "$target" 2>/dev/null; tail -n +2 "$csv" ) | gzip -c > "${target}.tmp" && mv -f "${target}.tmp" "$target"
    else
    	gzip -c "$csv" > "${target}.tmp" && mv -f "${target}.tmp" "$target"
    fi
    rm -f "$csv"
    ```
  - Impacto: elimina perda silenciosa de até 59 min de telemetria em restarts/flushes e corrige guarda de disco em x86_64/ext4.

### `on_exit()` (`root/usr/sbin/starlink-telemetry-daemon:L210-L216`) — Nota: C
- **O que faz e papel arquitetural:** Handler de encerramento (`INT TERM HUP EXIT`) que sincroniza RAM para flash e remove `PID_FILE` e `LOCK_DIR`.
- **Contrato / forma correta de chamar:** Invocado por `trap` (`L234`) ou ao fim do loop (`L397`). Encerra com `exit 0`.
- **Chamadores reais e ordem:** `L234` (`trap on_exit INT TERM HUP EXIT`) e `L397` (chamada explícita após `break`).
- **Auditoria de engenharia:** **Dupla execução garantida (`L215, L234, L397`) — P1 (`L5B-P1-320`):** Não executa `trap - EXIT INT TERM HUP` no início. Quando o loop termina normalmente (`L270` -> `L397`), `on_exit` chama `exit 0`, que dispara novamente o trap `EXIT` no BusyBox `ash`, rodando `flush_ram_to_flash ""` duas vezes! Também colide com `init.d/starlink-telemetry:L33` (`L5B-P0-302`).
- **Confronto com upstream:** POSIX `trap` + BusyBox `ash` disparam `EXIT` ao executar `exit` dentro de handler se o trap não for limpo com `trap - EXIT`.
- **Sugestão:** Inserir `trap - EXIT INT TERM HUP` na primeira linha de `on_exit()` e remover a chamada explícita `L397` (deixando o `EXIT` trap executar uma única vez).

### `daemon_run()` (`root/usr/sbin/starlink-telemetry-daemon:L218-L398`) — Nota: D
- **O que faz e papel arquitetural:** Loop principal residente do daemon de coleta dual-WAN (1 Hz por padrão), gravando CSV horário em RAM, JSON live em `/tmp/starlink_telemetry_live.json` e disparando flush/mailer.
- **Contrato / forma correta de chamar:** Invocado via `starlink-telemetry-daemon run` (pelo `procd`). Lê UCI `starlink_telemetry.global.*`. Adquire `LOCK_DIR` (`/tmp/ark_starlink_telemetry.lock`).
- **Chamadores reais e ordem:** `root/etc/init.d/starlink-telemetry:L21` via `procd_set_param command /usr/sbin/starlink-telemetry-daemon run`, e `L439` CLI.
- **Auditoria de engenharia:**
  1. **Tempestade de forks / CPU (`L265-L395`) — P1 (`L5B-P1-311`):** Com `poll_interval=1`, o loop forka **~25 a 55 processos por segundo** (`date` ×3, `ubus`+`jsonfilter` ×2–4, `uci` ×1, `ping` ×2–4, `ark-starlink-telemetry` + `starlink-dish` Rust/Tokio, `awk` ×2–6, `cut` ×6–10, `cat` ×1). Em enlaces offline ou não-Starlink, `ping -W 1` síncrono (×4) faz cada tick durar **4–5 s** em vez de 1 s.
  2. **Flush periódico a cada 15 min é NO-OP enganoso (`L255, L389-L392`):** `flush_ram_to_flash "$now_hour"` pula `active_${now_hour}` (`L173`), logo o ciclo de 15 min nunca persiste a hora corrente (só persiste na virada da hora `L284` ou `on_exit`), contradizendo o texto da UI (`src/modules/starlink.js:L374`).
  3. **Divisão por zero (`L255`) — P1 (`L5B-P1-320`):** Se `poll_sec=0` ou não-numérico em UCI, `$((flush_min * 60 / poll_sec))` aborta o daemon (gerando loop de respawn no `procd`).
  4. **JSON live não-atômico e sem escape (`L377-L386`) — P1 (`L5B-P1-320`):** `cat > /tmp/starlink_telemetry_live.json` trunca o arquivo no local (corrida de leitura vazia/parcial em `daemon_status()`), e interpola `$wan1_name`, `$wan1_dev`, `$sample_mode`, `$w1_alerts` sem `json_escape`.
  5. **Lock `LOCK_DIR` (`L224-L231`):** `rmdir "$LOCK_DIR"` + `mkdir "$LOCK_DIR"` tem pequena janela TOCTOU entre checagem de `PID_FILE` e `mkdir` (aceitável pois o segundo `mkdir` ainda é atômico).
- **Confronto com upstream:** `date -Iseconds` requer `ENABLE_FEATURE_DATE_ISOFMT` no BusyBox (`coreutils/date.c:L139, L191` — https://raw.githubusercontent.com/mirror/busybox/master/coreutils/date.c); há fallback `|| date '+%Y-%m-%dT%H:%M:%S%z'` (`L277`), o que é bom.
- **Sugestão:** Aumentar `poll_interval` padrão para `5` s (ou migrar o loop de coleta para `ucode` residente sem forks, mantendo shell mínimo), sanitizar `poll_sec >= 1` e `flush_min >= 1`, gravar `/tmp/starlink_telemetry_live.json` via arquivo temporário + `mv -f` e escapar strings JSON.
  - Antes (`L250-L256`): `flush_ticks=$((flush_min * 60 / poll_sec))`
  - Depois:
    ```sh
    case "$poll_sec" in ''|*[!0-9]*|0) poll_sec=5 ;; esac
    case "$flush_min" in ''|*[!0-9]*|0) flush_min=15 ;; esac
    flush_ticks=$((flush_min * 60 / poll_sec))
    ```
  - Impacto: reduz carga de CPU/fork em >80%, elimina crash por divisão por zero e corrige JSON corrompido.

### `daemon_status()` (`root/usr/sbin/starlink-telemetry-daemon:L400-L436`) — Nota: C
- **O que faz e papel arquitetural:** Retorna JSON consolidado do estado do daemon (`enabled`, `running`, `pid`, `hours_saved`, `flash_bytes`, `ram_bytes`, `live`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `PID_FILE`, `FLASH_DIR`, `RAM_DIR`, `/tmp/starlink_telemetry_live.json`. Imprime JSON em stdout; exit `0`.
- **Chamadores reais e ordem:** `starlink.sh:L234` (`starlink-telemetry-status`) -> `src/modules/starlink.js:L274`.
- **Auditoria de engenharia:** (1) `L403, L429`: se `PID_FILE` existir vazio ou corrompido, `$pid` fica vazio ou não-numérico e `"pid": $pid,` gera **JSON sintaticamente inválido**. (2) `L423, L433`: lê `/tmp/starlink_telemetry_live.json` sem checar se não-vazio (`-s`), e como o daemon trunca o arquivo sem `mv` atômico, uma leitura concorrente resulta em `"live": \n}` (JSON inválido!).
- **Confronto com upstream:** `find -maxdepth 1` e `du -sk` suportados pelo BusyBox no OpenWrt `19.07`–`25.x`.
- **Sugestão:** Sanitizar `pid` para inteiro (`case "$pid" in ''|*[!0-9]*) pid=0 ;; esac`) e validar `[ -s /tmp/starlink_telemetry_live.json ]` (ou `jsonfilter -q -e '@.timestamp'`) com fallback `live="{}"`.

---

## 3. `root/usr/sbin/starlink-telemetry-mailer`

`Funções encontradas: 8 | Funções auditadas: 8/8` (+ bloco CLI dispatch `L512-L522`).

**Observação geral:** Nenhum `trap` remove `$TMP_REPORT`, `$TMP_HTML`, `$TMP_ATTACH`, `/tmp/resend_payload_$$.json`, `/tmp/resend_err_$$.log` ou `/tmp/msmtp_err` em caso de `TERM`/`INT` ou saída antecipada.

### `log()` (`root/usr/sbin/starlink-telemetry-mailer:L16-L19`) — Nota: A
- **O que faz e papel arquitetural:** Registra mensagens no syslog (`starlink-mailer`) e espelha em `stderr` para feedback do `send-test`.
- **Contrato / forma correta de chamar:** `$1`: mensagem.
- **Chamadores reais e ordem:** Todas as funções do mailer (`L37, L49, L168, L206, L254, L266, L276, L289, L302, L411, L474, L475, L477, L484, L494, L507`).
- **Auditoria de engenharia:** Cuidado de segurança: em `L266` e `L484`, a resposta bruta de erro da API/SMTP é encaminhada ao syslog e ao `stderr` (cujo conteúdo vai para a UI via `starlink-telemetry-send-test`). Nunca loga `$api_key` ou `$pass` diretamente, o que é correto.
- **Confronto com upstream:** `logger -t` padrão OpenWrt.

### `is_email_enabled()` (`root/usr/sbin/starlink-telemetry-mailer:L21-L25`) — Nota: S
- **O que faz e papel arquitetural:** Verifica se `starlink_telemetry.email.enabled` é `'1'`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `CONF`. Exit `0`/`1`.
- **Chamadores reais e ordem:** `L275` (`send_report`).
- **Auditoria de engenharia:** POSIX limpo, `local en`, citação segura.
- **Confronto com upstream:** `uci -q get` padrão OpenWrt.

### `ensure_msmtprc()` (`root/usr/sbin/starlink-telemetry-mailer:L27-L76`) — Nota: D
- **O que faz e papel arquitetural:** Gera arquivo de configuração do cliente `msmtp` a partir das opções UCI `starlink_telemetry.email.*`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `CONF`. Escreve `/etc/msmtprc` (`0600`). Exit `0` se configurado, `1` se faltar credencial ou houver CR/LF.
- **Chamadores reais e ordem:** `L416` (`send_report` quando `provider != "resend"`).
- **Auditoria de engenharia:**
  1. **Desativação silenciosa de verificação de certificado TLS (`L41-L44`) — P0 (`L5B-P0-306`):** `local tls_trust="tls_certcheck off"` se `/etc/ssl/certs/ca-certificates.crt` não existir! Ignora `/etc/ssl/cert.pem` e o valor padrão `tls_trust_file system` do `msmtp`, transmitindo usuário e senha SMTP para qualquer MITM sem verificação!
  2. **Flash wear + destruição de `/etc/msmtprc` global + credencial persistente em flash (`L54-L74`) — P1 (`L5B-P1-312`):** Remove e reescreve `/etc/msmtprc` no `/overlay` **a cada envio**, sobrescrevendo qualquer configuração manual do usuário, gerando corrida entre envios simultâneos e mantendo a senha SMTP em texto plano permanentemente em `/etc/msmtprc`. (O `msmtp` aceita `-C /tmp/starlink-msmtprc.$$`!)
  3. **`tls_starttls` incorreto para portas `25` e `2525` (`L63`) — P1 (`L5B-P1-312`):** `tls_starttls $([ "$port" = "587" ] && echo "on" || echo "off")` força TLS implícito em qualquer porta != `587`, quebrando STARTTLS nas portas `25` e `2525`. Pela RFC 8314 §3.3, TLS implícito (`tls_starttls off`) aplica-se especificamente à porta `465`.
  4. **Mangling de senhas com espaços/aspas (`L71`):** `msmtp` (`src/conf.c:L1033-L1054` `trim_string()`) remove espaços nas bordas e aspas duplas envolventes `"..."` de argumentos sem aspas; senhas contendo esses caracteres são truncadas silenciosamente.
- **Confronto com upstream:**
  - `msmtp` manual oficial (`tls_starttls`, `tls_certcheck`, `tls_trust_file`, `passwordeval`): https://marlam.de/msmtp/msmtp.html
  - `msmtp` parser (`src/conf.c:L858-L866, L1033-L1054` e `src/msmtp.c:L3516-L3518`): https://raw.githubusercontent.com/marlam/msmtp-mirror/master/src/conf.c e https://raw.githubusercontent.com/marlam/msmtp-mirror/master/src/msmtp.c
  - RFC 8314 §3.3 (Implicit TLS port 465 vs STARTTLS 587): https://www.rfc-editor.org/rfc/rfc8314
- **Sugestão:** Gerar arquivo temporário efêmero `0600` em `/tmp/starlink-msmtprc.$$` (passado via `msmtp -C`), remover no `trap EXIT`, falhar fechado se CA ausente (ou usar `tls_trust_file system`) e inverter lógica de `tls_starttls` para `[ "$port" = "465" ] && echo "off" || echo "on"`.
  - Antes (`L41-L44, L55-L64`):
    ```sh
    local tls_trust="tls_certcheck off"
    if [ -f /etc/ssl/certs/ca-certificates.crt ]; then
    	tls_trust="tls_trust_file /etc/ssl/certs/ca-certificates.crt"
    fi
    rm -f /etc/msmtprc 2>/dev/null || true
    ...
    tls_starttls $([ "$port" = "587" ] && echo "on" || echo "off")
    ```
  - Depois:
    ```sh
    local tls_trust=""
    if [ -s /etc/ssl/certs/ca-certificates.crt ]; then
    	tls_trust="tls_trust_file /etc/ssl/certs/ca-certificates.crt"
    elif [ -s /etc/ssl/cert.pem ]; then
    	tls_trust="tls_trust_file /etc/ssl/cert.pem"
    elif [ "$tls" = "1" ]; then
    	log "Erro TLS: bundle de CAs ausente (/etc/ssl/certs/ca-certificates.crt). Instale ca-bundle."
    	return 1
    fi
    # Gravar em TMP_MSMTPRC="/tmp/starlink-msmtprc.$$" (umask 077) e usar msmtp -C "$TMP_MSMTPRC"
    # tls_starttls $([ "$port" = "465" ] && echo "off" || echo "on")
    ```
  - Impacto: elimina MITM de credenciais SMTP, flash wear em `/etc/msmtprc` e quebra de STARTTLS em portas `25`/`2525`.

### `aggregate_stats()` (`root/usr/sbin/starlink-telemetry-mailer:L78-L132`) — Nota: B
- **O que faz e papel arquitetural:** Lê todos os `.csv.gz` (flash) e `.csv` (RAM) e calcula em `awk` disponibilidade, latência média, perda média/máxima e contadores de redundância dual-WAN.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `FLASH_DIR` e `RAM_DIR`. Imprime 15 campos separados por `|`.
- **Chamadores reais e ordem:** `L304` (`send_report`).
- **Auditoria de engenharia:** (1) `L91-L92` expande `$gz_files` e `$ram_files` sem aspas (`SC2086`). (2) `L116`: `if (total == 0) total = 1;` faz um histórico completamente vazio reportar **`1 amostras` e `100.00%` de disponibilidade combinada**! (3) `L99, L105`: não força `+ 0` na comparação `$5 > w1_max_loss` (se `$5` for string `"9.5"` vs `"10.0"`, em awk comparação com variável inicializada como `0` numérico é numérica após primeiro número, mas se `$5` vier vazio/string pode distorcer).
- **Confronto com upstream:** `zcat` e `awk` POSIX compatíveis com BusyBox.
- **Sugestão:** Iterar os arquivos com `for f in "${FLASH_DIR}"/*.csv.gz; do [ -f "$f" ] && zcat "$f" 2>/dev/null; done` e manter `total = 0` no output (usando `denom = (total > 0) ? total : 1` apenas nas divisões, com `combined_avail = (total > 0) ? ... : 0`).

### `build_attachment()` (`root/usr/sbin/starlink-telemetry-mailer:L134-L156`) — Nota: B
- **O que faz e papel arquitetural:** Consolida todos os arquivos `.csv.gz` e `.csv` da janela em um único `$TMP_ATTACH` (`.csv.gz`) preservando apenas um cabeçalho.
- **Contrato / forma correta de chamar:** Sem argumentos; escreve `$TMP_ATTACH`.
- **Chamadores reais e ordem:** `L395` (`send_report` quando `attach_csv=1`).
- **Auditoria de engenharia:** (1) Mesmo padrão `SC2086` (`zcat $gz_files`, `cat $ram_files`). (2) Mesmo sem nenhum arquivo de amostra, `gzip -c > "$TMP_ATTACH"` produz cabeçalho gzip válido de 20 bytes (`-s "$TMP_ATTACH"` fica **verdadeiro** em `L396`!), enviando anexo vazio! (3) Sem `umask 077` ao criar `/tmp/starlink_25h_export.$$.csv.gz`.
- **Confronto com upstream:** `gzip -c` e `zcat` padrão BusyBox.
- **Sugestão:** Retornar imediatamente sem criar `$TMP_ATTACH` se não houver arquivos `.csv.gz`/`.csv` não-vazios, e iterar com citação segura `"$f"`.

### `send_via_resend()` (`root/usr/sbin/starlink-telemetry-mailer:L158-L270`) — Nota: D
- **O que faz e papel arquitetural:** Monta payload JSON (com HTML e anexo base64) via `ucode` e envia o relatório via HTTPS POST para `https://api.resend.com/emails` usando `curl` ou `uclient-fetch`.
- **Contrato / forma correta de chamar:** `$1=api_key`, `$2=from_email`, `$3=to_email`, `$4=subject`, `$5=html_file`, `$6=attach_file`, `$7=attach_name`. Exit `0` se resposta contiver `"id"`, `1` caso contrário.
- **Chamadores reais e ordem:** `L403` (`send_report` quando `provider=resend`). Ordem correta.
- **Auditoria de engenharia:**
  1. **Bypass TLS enviando chave de API (`L241-L246`) — P0 (`L5B-P0-306`):** No fallback `uclient-fetch`, quando CA ou relógio não estão prontos (`tls_ready=0`), executa `uclient-fetch --no-check-certificate` enviando `Authorization: Bearer $api_key` sem verificar certificado TLS (exposição direta da chave Resend a MITM!).
  2. **Segredo em `/proc/<pid>/cmdline` (`L212, L236, L242`) — P1 (`L5B-P1-313`):** Passa `-H "Authorization: Bearer $api_key"` / `--header="Authorization: Bearer $api_key"` diretamente na linha de comando, visível a processos locais (`ps` / `system-processes`).
  3. **Dependência não verificada de `ucode` (`L175-L204`) — P1 (`L5B-P0-310`):** Não verifica `command -v ucode`; em OpenWrt `19.07`/`21.02` (sem `ucode`), `$tmp_json` fica vazio (0 bytes) e o envio sempre falha com erro opaco.
  4. **Corrupção de timer + falta de `mkdir -p` (`L255`) — P1 (`L5B-P1-312`):** `date +%s > "$LAST_EPOCH_FILE"` falha se `/etc/starlink_history` ainda não existir e **reseta o relógio de envio diário mesmo durante `send-test`**!
  5. **Duplicação de lógica TLS (`L217-L233`)** com `common.sh` e `ark-starlink-telemetry`; `/tmp/resend_payload_$$.json` criado sem `umask 077`.
- **Confronto com upstream:**
  - Resend Send Email API (`POST https://api.resend.com/emails`, `Authorization: Bearer`, `attachments[].content` base64, limite 40 MB): https://resend.com/docs/api-reference/emails/send-email
  - `ucode` `b64enc()` em `jow-/ucode` (`master/lib.c:L5191-L5203`): https://raw.githubusercontent.com/jow-/ucode/master/lib.c (válido em OpenWrt 22.03+, ausente em 19.07–21.02).
  - `uclient-fetch` `--header` e `--post-file`: `openwrt/uclient` (`master/uclient-fetch.c:L656-L672`): https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c
- **Sugestão:** Remover completamente o ramo `--no-check-certificate` (falhar fechado com log orientando instalar `ca-bundle` e sincronizar NTP), passar o header `Authorization` do `curl` via arquivo de config `0600` (`curl -K "$tmp_cfg"`), verificar `command -v ucode` (com erro claro ou fallback), e só atualizar `$LAST_EPOCH_FILE` em `send_report` quando `is_test -eq 0` após `mkdir -p "$FLASH_DIR"`.
  - Antes (`L210-L215, L240-L246`):
    ```sh
    resp="$(curl -4 -s -S -m 20 ... -H "Authorization: Bearer $api_key" ...)"
    ...
    else
    	resp="$(uclient-fetch -4 ... --no-check-certificate ... --header="Authorization: Bearer $api_key" ...)"
    fi
    ```
  - Depois:
    ```sh
    ( umask 077; printf 'header = "Authorization: Bearer %s"\n' "$api_key" > "$curl_cfg" )
    resp="$(curl -4 -s -S -m 20 -K "$curl_cfg" -H "Content-Type: application/json" -d @"$tmp_json" https://api.resend.com/emails 2>"$fetch_err" || true)"
    # No ramo uclient-fetch: se tls_ready != 1, abortar com log e return 1 (nunca --no-check-certificate).
    ```
  - Impacto: bloqueia roubo de API key por MITM e por leitura de `/proc/*/cmdline`.

### `send_report()` (`root/usr/sbin/starlink-telemetry-mailer:L272-L488`) — Nota: D
- **O que faz e papel arquitetural:** Orquestra compilação de estatísticas, geração do relatório HTML, preparo do anexo `.csv.gz` e despacho via Resend API ou SMTP (`msmtp`).
- **Contrato / forma correta de chamar:** `$1`: `is_test` (`0` ou `1`, default `0`). Exit `0` em sucesso ou se desativado (`is_test=0`), `1` em falha.
- **Chamadores reais e ordem:** `L508` (`check_and_send` com `0`), `L513` (`send-daily` com `0`), `L514` (`send-test` com `1`).
- **Auditoria de engenharia:**
  1. **MIME Base64 em linha única >1 MB viola RFC 5322 / RFC 2045 (`L453-L465`) — P0 (`L5B-P0-310`):** `b64enc(fs.readfile(...))` retorna toda a carga base64 (~1,1 MB para 25 h) **sem quebras de linha a cada 76 caracteres**, violando o limite máximo de 998 octetos/linha da RFC 5322 §2.1.1 e a especificação MIME base64 da RFC 2045 §6.8! Servidores SMTP (Gmail, Postfix, Exchange) rejeitam ou corrompem o e-mail. Além disso, carrega >1,1 MB em variável shell `b64_content` (pico de RAM), interpola `"$attach_path"` no código `ucode -e` por concatenação de string em vez de `ARGV`, e quebra totalmente sem `ucode` (19.07–21.02).
  2. **Arquivo temporário fixo `/tmp/msmtp_err` (`L476-L486`) — P1 (`L5B-P1-312`):** Caminho previsível em `/tmp` (risco de colisão/symlink) e **nunca removido no ramo `else` (`L485`)**.
  3. **HTML sem escape (`L357`) — P2 (`L5B-P2-324`):** `$hostname` e `$model` são interpolados crus no HTML.
  4. **Reset indevido de `$LAST_EPOCH_FILE` em `send-test` + ausência de `mkdir -p "$FLASH_DIR"` (`L478`) — P1 (`L5B-P1-312`).**
  5. **`hours_float` incorreto (`L327`):** `t / 3600` assume `poll_interval=1` exato (falso se `poll_interval != 1` ou quando cada tick dura 4–5 s).
  6. **`SC2155` (`L418-L419`)** em `boundary`/`alt_boundary`; `L473-L474` valida `email_to` contra `-*`/espaços/quebras (bom), mas não valida `email_from` no header `From:` (`L422`).
- **Confronto com upstream:**
  - RFC 5322 §2.1.1 (limite estrito de 998 caracteres por linha excluindo CRLF): https://www.rfc-editor.org/rfc/rfc5322
  - RFC 2045 §6.8 (Base64 em MIME deve ser quebrado no máximo a cada 76 caracteres): https://www.rfc-editor.org/rfc/rfc2045
  - BusyBox `date -R` (`OPT_RFC2822`, `coreutils/date.c:L134, L325`): suportado.
- **Sugestão:** Fazer streaming do base64 quebrado em 76 caracteres diretamente para `$TMP_REPORT` (via `base64` / `openssl base64` / `ucode` em chunks de 76 bytes passando o path via `ARGV[0]`), usar `msmtp_err="/tmp/msmtp_err.$$.log"` limpo em `trap`, escapar `hostname`/`model` e só gravar `$LAST_EPOCH_FILE` quando `is_test -eq 0`.
  - Antes (`L453-L464`): `b64_content="$(ucode -e 'let fs = require("fs"); print(b64enc(fs.readfile("'"$attach_path"'")));' 2>/dev/null || true)"`
  - Depois:
    ```sh
    ucode -e '
      let fs = require("fs"), raw = fs.readfile(ARGV[0]);
      if (raw) {
        let b = b64enc(raw);
        for (let i = 0; i < length(b); i += 76) print(substr(b, i, 76), "\n");
      }
    ' "$attach_path" >> "$TMP_REPORT"
    ```
  - Impacto: compatibilidade RFC 5322/2045 com todos os provedores SMTP e economia de RAM.

### `check_and_send()` (`root/usr/sbin/starlink-telemetry-mailer:L490-L510`) — Nota: B
- **O que faz e papel arquitetural:** Verifica se já decorreu `email_interval` horas (com margem de 5 min) desde `$LAST_EPOCH_FILE` e dispara `send_report 0`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `CONF`, `LAST_EPOCH_FILE`. Exit code de `send_report` ou `0`.
- **Chamadores reais e ordem:** `starlink-telemetry-daemon:L286` (na virada de hora, em background) e CLI `L515`.
- **Auditoria de engenharia:** (1) `L499, L502`: não sanitiza `$last_epoch` antes de `$((now_epoch - last_epoch))` (erro aritmético se corrompido). (2) Sem lock contra execução simultânea com `check_startup_backlog()` (`daemon:L152`) ou disparo pré-purge (`daemon:L200`), podendo enviar e-mails duplicados. (3) Se `email_interval=0`, registra log corretamente e sai sem enviar.
- **Confronto com upstream:** `uci -q get` e aritmética POSIX padrão.
- **Sugestão:** Sanitizar `last_epoch` (`case "$last_epoch" in ''|*[!0-9]*) last_epoch=0 ;; esac`) e envolver o despacho em lock `/tmp/ark-starlink-mailer.lock`.

---

## 4. `root/usr/libexec/ark-starlink-telemetry`

`Funções encontradas: 9 | Funções auditadas: 9/9` (+ bloco CLI dispatch `L195-L205`).

**Observação geral (`L10-L21`):** `DISH_IP="192.168.100.1"` (`L10`) nunca é utilizado (`SC2034`). Apenas `_ark_tls_verify_ready()` usa `local`; as demais 8 funções operam exclusivamente com variáveis globais.

### `valid_name()` (`root/usr/libexec/ark-starlink-telemetry:L23-L25`) — Nota: B
- **O que faz e papel arquitetural:** Valida nomes de interface lógica/dispositivo físico contra metacaracteres de shell/path traversal.
- **Contrato / forma correta de chamar:** `$1`: string de nome. Exit `0` se válido, `1` caso contrário.
- **Chamadores reais e ordem:** `L136` (`logical`) e `L143` (`device`) em `query_wan()`.
- **Auditoria de engenharia:** Permite `:` e `.` (`^[A-Za-z0-9_.:-]+$`), o que aceita `..` ou nomes como `wan08` / `wan2.1` que depois causam erro aritmético em `wan_to_port()` (`L34-L35`)! Em `L136`, aceita `logical=".."` (barrado depois por `ubus`, mas frágil).
- **Confronto com upstream:** Nomes de interface Linux (`IFNAMSIZ=16`, sem `/`, sem espaços) e seções UCI (`[A-Za-z0-9_]`).
- **Sugestão:** Para `logical`, exigir `^wan([0-9]+)?$` (ou `^[A-Za-z0-9_]+$`); para `device`, rejeitar `*..*` e leading `-`.

### `wan_to_port()` (`root/usr/libexec/ark-starlink-telemetry:L27-L39`) — Nota: B
- **O que faz e papel arquitetural:** Converte nome lógico da WAN (`wan`, `wan2`…) na porta TCP dedicada (`9201`, `9202`…).
- **Contrato / forma correta de chamar:** `$1`: nome lógico WAN. Imprime porta em stdout; exit `0`.
- **Chamadores reais e ordem:** `L148` (`query_wan`), `L203` (CLI `port`). Duplica `starlink_wan_port()` de `root/usr/lib/ark/modules/starlink.sh:L62-L75`.
- **Auditoria de engenharia:** Sem `local num`; `wan[0-9]*)` casa com `wan08` (erro octal no BusyBox ash) e `wan2.1` (erro de sintaxe aritmética, causando aborto imediato com `set -u`), além de não limitar `<= 65535`.
- **Confronto com upstream:** Mesma regra POSIX/BusyBox `ash` de `starlink_wan_port()`.
- **Sugestão:** Declarar `local num`, validar dígitos estritos sem zero à esquerda e limitar faixa `1..56335` (ou reutilizar helper compartilhado).

### `release_lock()` (`root/usr/libexec/ark-starlink-telemetry:L41-L44`) — Nota: D
- **O que faz e papel arquitetural:** Libera o diretório de lock adquirido por `acquire_lock()`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê/limpa global `CURRENT_LOCK`.
- **Chamadores reais e ordem:** `L53` (`cleanup_starlink`) e `L179` (`query_wan`).
- **Auditoria de engenharia:** **BUG CRÍTICO (`L42`) — P0 (`L5B-P0-303`):** `acquire_lock()` cria o arquivo `$lock_target/pid` (`L72`), mas `release_lock()` executa apenas `rmdir "$CURRENT_LOCK" 2>/dev/null || true` **sem remover `$CURRENT_LOCK/pid` antes!** `rmdir` em diretório não-vazio **SEMPRE falha com `ENOTEMPTY`**. O diretório de lock nunca é removido ao término normal de `query_wan()`, desencadeando a falha em cascata de `acquire_lock()` na chamada seguinte!
- **Confronto com upstream:** `rmdir(2)` POSIX (IEEE Std 1003.1) falha com `ENOTEMPTY`/`EEXIST` sempre que o diretório contém entradas além de `.` e `..` — https://man7.org/linux/man-pages/man2/rmdir.2.html.
- **Sugestão:**
  - Antes (`L42`): `[ -n "$CURRENT_LOCK" ] && rmdir "$CURRENT_LOCK" 2>/dev/null || true`
  - Depois:
    ```sh
    release_lock() {
    	if [ -n "$CURRENT_LOCK" ]; then
    		rm -f "$CURRENT_LOCK/pid" 2>/dev/null || true
    		rmdir "$CURRENT_LOCK" 2>/dev/null || true
    	fi
    	CURRENT_LOCK=""
    }
    ```
  - Impacto: restaura liberação correta do lock por antena.

### `cleanup_starlink()` (`root/usr/libexec/ark-starlink-telemetry:L46-L54`) — Nota: B
- **O que faz e papel arquitetural:** Handler de `trap EXIT INT TERM HUP` que encerra o watchdog e o cliente `starlink-dish`, apaga arquivos temporários e libera o lock.
- **Contrato / forma correta de chamar:** Chamado por `trap` instalado em `L74`. Lê `WATCHDOG_PID`, `CLIENT_PID`, `RESULT_FILE`, `ERROR_FILE`, `TIMEOUT_FILE`, `CURRENT_LOCK`.
- **Chamadores reais e ordem:** `L74` (`acquire_lock`).
- **Auditoria de engenharia:** (1) `L48` chama `pkill -P "$WATCHDOG_PID"` — no BusyBox (OpenWrt `19.07`–`22.03`), `pkill` pode não suportar `-P` (opcional em `procps/pgrep.c`), deixando o processo filho `sleep 7` órfão. (2) Herda o bug de `release_lock()` (`L53`). (3) Se `cleanup_starlink` for disparado por `INT`/`TERM` e sair, o trap `EXIT` ainda pode rodar novamente (deve fazer `trap - EXIT INT TERM HUP`).
- **Confronto com upstream:** BusyBox `pkill` nem sempre inclui `FEATURE_PGREP_PPID` em builds antigos; matar o subshell ou guardar o PID do `sleep` é 100% POSIX.
- **Sugestão:** Limpar `trap - EXIT INT TERM HUP` na entrada e guardar o PID do `sleep` em vez de depender de `pkill -P`.

### `acquire_lock()` (`root/usr/libexec/ark-starlink-telemetry:L56-L75`) — Nota: D
- **O que faz e papel arquitetural:** Serializa consultas concorrentes à mesma antena Starlink via diretório de lock `/tmp/ark-starlink-<wan>.lock`.
- **Contrato / forma correta de chamar:** `$1`: nome lógico da WAN. Define `CURRENT_LOCK` e instala `trap cleanup_starlink`. Exit `0` em sucesso, `1` após 8 s de contenção.
- **Chamadores reais e ordem:** `L146` (`query_wan` — **depois** de `ensure_client`, deixando o download desprotegido!).
- **Auditoria de engenharia:**
  1. **BUG CRÍTICO — Quebra de exclusão mútua em todas as chamadas pares (`L59-L66`) — P0 (`L5B-P0-303`):** Quando `mkdir "$lock_target"` falha (o que **sempre** acontece na 2ª chamada devido ao bug de `release_lock()`!), `L64-L65` detecta PID morto, remove `pid` e faz **`rmdir "$lock_target" 2>/dev/null && break`** — saindo do `while` **SEM TER CRIADO O DIRETÓRIO DE LOCK**! Na linha `L72`, `printf '%s\n' "$$" > "$lock_target/pid"` falha silenciosamente (diretório inexistente) e a consulta prossegue **completamente sem lock**!
  2. **Deadlock permanente se processo morrer entre `mkdir` e gravação de `pid` (`L60`):** Se o diretório existir sem arquivo `pid`, o bloco `if [ -f "$lock_target/pid" ]` nunca executa, travando todas as chamadas futuras por 8 s indefinidamente.
  3. **Sem `local`** em `lock_target`, `waited`, `owner_pid`.
- **Confronto com upstream:** Padrão POSIX de `mkdir` atômico exige `continue` (tentar `mkdir` novamente) após limpar lock obsoleto, jamais `break`.
- **Sugestão:**
  - Antes (`L65`): `rmdir "$lock_target" 2>/dev/null && break`
  - Depois: `rmdir "$lock_target" 2>/dev/null && continue` (e tratar ausência de `$lock_target/pid` após idade > 10 s como lock obsoleto).
  - Impacto: restaura exclusão mútua real entre consultas simultâneas.

### `_ark_tls_verify_ready()` (`root/usr/libexec/ark-starlink-telemetry:L77-L94`) — Nota: C
- **O que faz e papel arquitetural:** Pré-verifica presença de bundle de CAs e relógio sincronizado (`>= 2024-01-01`) antes de baixar o binário executável `starlink-dish`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_TLS_STRICT`, `ARK_ROOT`, `ARK_TLS_CA_FILE`, `ARK_TLS_CLOCK_EPOCH`. Exit `0` se pronto, `1` caso contrário.
- **Chamadores reais e ordem:** `L106` (`ensure_client`).
- **Auditoria de engenharia:** **Inversão semântica de `ARK_TLS_STRICT=1` (`L79`) — P1 (`L5B-P1-319`):** Em `common.sh`, `ark_tls_verify_ready` decide se deve omitir `--no-check-certificate`, portanto `ARK_TLS_STRICT=1` retorna `0` para forçar verificação no cliente HTTP. Aqui, porém, `ensure_client()` **nunca** passa `--no-check-certificate` e usa `_ark_tls_verify_ready()` como **portão de bloqueio pré-download** (`L106`). Assim, definir `ARK_TLS_STRICT=1` **pula** a verificação de CA/relógio e permite invocar `wget` mesmo sem CA bundle (o que em sistemas com BusyBox `wget` sem validação TLS baixa o binário sem checar certificado!). Além disso, duplica a função de `common.sh`.
- **Confronto com upstream:** `tests/test_audit_wave3.py:L82-L85, L122-L128` valida que `ark-starlink-telemetry` nunca usa `--no-check-certificate`, mas não testou `ARK_TLS_STRICT=1` diretamente neste script.
- **Sugestão:** Remover a linha `[ "${ARK_TLS_STRICT:-0}" = "1" ] && return 0` (exigir sempre CA válida + relógio sincronizado neste gate pré-download).

### `ensure_client()` (`root/usr/libexec/ark-starlink-telemetry:L96-L128`) — Nota: C
- **O que faz e papel arquitetural:** Garante disponibilidade do binário `aarch64` `starlink-dish` (RAM `/tmp/starlink-dish`, flash `/usr/bin/starlink-dish` ou download sob demanda em perfil Lite com checagem ELF + SHA-256).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `CLIENT_RAM`, `CLIENT_FLASH`, `CLIENT_URL`, `ARK_STARLINK_DISH_SHA256`. Imprime caminho do binário em stdout; exit `0`/`1`.
- **Chamadores reais e ordem:** `L145` (`query_wan` — **antes** de `acquire_lock`).
- **Auditoria de engenharia:**
  1. **Corrida de download em modo Dual-Starlink (`L110, L125-L126`) — P0/P1 (`L5B-P0-303`):** Como `ensure_client()` roda **antes** do lock (`L145` vs `L146`), e `index.html:L636` dispara `Promise.all` para `wan` e `wan2` em paralelo, dois `wget -q -O /tmp/starlink-dish.new` escrevem simultaneamente no mesmo arquivo temporário, corrompendo o binário ou falhando o SHA-256!
  2. **Ordem de busca insegura (`L101-L102`) — P1 (`L5B-P1-319`):** Prefere `/tmp/starlink-dish` (gravável em tmpfs) **antes** de `/usr/bin/starlink-dish` (SquashFS read-only no perfil Full), e **não reverifica o SHA-256** de `/tmp/starlink-dish` existente!
  3. **Download de branch mutável `main` (`L13`), mitigado pelo hash fixo (`L14`):** Positivo: `ARK_STARLINK_DISH_SHA256` em `L14` (`ed87d999f4b76a43bb10205e0dd73a2730819ce57e37deff76a3fd0bfefcfecd`) **confere exatamente** com `shasum -a 256 root/usr/bin/starlink-dish` e falha fechado se `sha256sum` retornar vazio. Contudo, se alguém passar `ARK_STARLINK_DISH_SHA256=""` no ambiente, `L117` pula a verificação.
  4. **BusyBox `wget` sem TLS (`L103, L110`):** Em OpenWrt sem `uclient-fetch`/`wget-ssl`, `wget` pode ser applet BusyBox sem verificação de certificado; preferir `uclient-fetch`/`curl` ou checar suporte TLS.
- **Confronto com upstream:** `openwrt/uclient` (`uclient-fetch`) valida certificados TLS por padrão quando `ca-bundle` está instalado (`uclient-fetch.c:L701-L712`).
- **Sugestão:** Inverter `L101-L102` (checar `$CLIENT_FLASH` primeiro), validar SHA-256 mesmo se `$CLIENT_RAM` existir (ou baixar para `${CLIENT_RAM}.$$.new` sob lock `/tmp/ark-starlink-download.lock`), e tornar o SHA-256 obrigatório (nunca pular se variável vier vazia).
  - Antes (`L101-L102, L110`):
    ```sh
    [ -x "$CLIENT_RAM" ] && { printf '%s' "$CLIENT_RAM"; return 0; }
    [ -x "$CLIENT_FLASH" ] && { printf '%s' "$CLIENT_FLASH"; return 0; }
    ...
    wget -q -O "${CLIENT_RAM}.new" "$CLIENT_URL"
    ```
  - Depois:
    ```sh
    [ -x "$CLIENT_FLASH" ] && { printf '%s' "$CLIENT_FLASH"; return 0; }
    [ -x "$CLIENT_RAM" ] && [ "$(sha256sum "$CLIENT_RAM" 2>/dev/null | awk '{print $1}')" = "$ARK_STARLINK_DISH_SHA256" ] && { printf '%s' "$CLIENT_RAM"; return 0; }
    # Baixar sob lock dedicado para "${CLIENT_RAM}.$$.new"
    ```
  - Impacto: elimina corrida em dual-WAN e impede execução de binário adulterado em `/tmp`.

### `interface_status()` (`root/usr/libexec/ark-starlink-telemetry:L130-L132`) — Nota: S
- **O que faz e papel arquitetural:** Consulta o status JSON de uma interface `netifd` via `ubus`.
- **Contrato / forma correta de chamar:** `$1`: nome de interface validado previamente. Imprime JSON em stdout.
- **Chamadores reais e ordem:** `L137` (`query_wan`).
- **Auditoria de engenharia:** Simples, citação segura (`"network.interface.$1"`), precedido por `valid_name`.
- **Confronto com upstream:** `ubus call network.interface.<name> status` padrão OpenWrt `netifd`.

### `query_wan()` (`root/usr/libexec/ark-starlink-telemetry:L134-L193`) — Nota: C
- **O que faz e papel arquitetural:** Executa consulta gRPC contra a antena Starlink associada a uma WAN via `127.0.0.1:<port>` sob watchdog de 7 s e retorna o JSON bruto do `starlink-dish`.
- **Contrato / forma correta de chamar:** `$1`: interface lógica WAN (default `wan` no dispatch `L196`). Imprime JSON em stdout ou erro em stderr; exit `0`/`1`/`2`/código do cliente.
- **Chamadores reais e ordem:** `L196` (CLI `query`), chamado por `starlink.sh:L210` (`equipe-dashboard-control starlink-telemetry <wan>`) e `starlink-telemetry-daemon:L67`.
- **Auditoria de engenharia:**
  1. **Falha na detecção de policy routing para `wan2` (`L151-L153`) — P1 (`L5B-P1-319`):** `if ! ip rule show 2>/dev/null | grep -q "lookup 510"; then` casa com `lookup 5101` (`wan`), então se `wan2` (`5102`) subir depois de `wan`, `starlink-setup-ports` **nunca é acionado** e consultas em `127.0.0.1:9202` falham por timeout!
  2. **Arquivos temporários previsíveis em `/tmp` sem `umask 077` (`L155-L157`)**; `pkill -P` (`L174`) não portável em BusyBox antigo; `kill "$CLIENT_PID"` (`L164`) sem fallback `kill -9` após 1 s se travar.
  3. **Variáveis sem `local`** (`logical`, `status_json`, `up`, `device`, `client`, `port`, `code`).
- **Confronto com upstream:** `starlink-dish dish -d http://127.0.0.1:<port>` confere com a CLI embutida no binário (`-d`, `Command: dish | reboot`, default `http://192.168.100.1:9200`).
- **Sugestão:** Calcular a tabela exata (`table=$((port - 9200 + 5100))`) e checar `ip rule show | grep -Eq "lookup ${table}([[:space:]]|$)"`, além de mover `acquire_lock` ou proteger `ensure_client` com lock próprio.

---

## 5. `root/usr/bin/starlink-dish` (Binário ELF aarch64)

`Unidades encontradas: 1 binário ELF (sem funções shell) | Auditadas: 1/1`

### Binário `root/usr/bin/starlink-dish` — Nota: C
- **Identificação e metadados verificados:**
  - `file`: `ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, stripped`
  - Tamanho: `1.446.064 bytes` (~1,38 MiB) | Permissão Git: `100755`
  - SHA-256 verificado (`shasum -a 256`): `ed87d999f4b76a43bb10205e0dd73a2730819ce57e37deff76a3fd0bfefcfecd` (convergente com `ARK_STARLINK_DISH_SHA256` em `root/usr/libexec/ark-starlink-telemetry:L14`).
  - Histórico Git: inserido como blob opaco no commit `d41ff77eb49292e1c52bddb9038011de88076c35` (`feat: persist Starlink client in Full profile`).
- **Origem / proveniência e licenças (inspeção de `strings`):**
  - Compilado em Rust (`rustc` commit `4a4ef493e3a1488c6e321570238084b38948f6db`, target `aarch64-unknown-linux-musl`, path `/app/target/aarch64-unknown-linux-musl/release/`).
  - Crates de terceiros identificadas na `.rodata`: `starlink-grpc-client-0.3.2` (`github.com/andywwright/starlink-grpc-client`, licença **MIT**), `tonic-0.9.2` (MIT), `tower-0.4.13` (MIT), `tokio-1.50.0` (MIT), `h2-0.3.27` (MIT), `http-0.2.12` (MIT/Apache-2.0), `serde_json-1.0.149` (MIT/Apache-2.0), `want-0.3.1` (MIT), `rustc-demangle-0.1.26` (MIT/Apache-2.0) e libc estática `musl` (MIT).
  - Wrapper CLI `src/main.rs` (`Starlink dish gRPC CLI`, binário `starlink-dish`): aceita `-d`/`--addr` (default `http://192.168.100.1:9200`) e subcomandos `dish`, `reboot`, `set-heater-on`, `set-heater-off`, `set-heater-auto`.
  - Schema JSON real emitido por `dish` (constatado em `0xf3b30..0xf3ec0` + `0xe9ba0` + `0xf1fe6` + `0xf23fe`): `state`, `latency_ms`, `drop_rate`, `drop_rate_last_15s`, `downlink_bps`, `uplink_bps`, `fraction_obstructed`, `currently_obstructed`, `bore_azimuth_deg`, `desired_azimuth_deg`, `elevation_deg`, `bore_elevation_deg`, `desired_elevation_deg`, `gps_sats`, `uptime`, `eth_speed_mbps`, `snr_above_noise`, `snr_persistently_low`, `sw_reboot_ready`, `seconds_to_slot`, `avg_obstruction_dur`, `avg_obstruction_int`, `sw_update_state`, `al_heating`, `al_throttle`, `al_shutdown`, `al_psu_throttle`, `al_motors`, `al_mast`, `al_slow_eth`, `al_roaming`, `al_unexpected_location`, `al_install_pending`, `disablement`, `country_code`, `bootcount`, `rs_rf`, `rs_cady`, `rs_scp`, `rs_l1l2`, `rs_xphy`, `rs_aap`, `dl_restrict`, `ul_restrict`, `swupdate_reboot_hour`, `snow_melt_mode`, `obst_patches_valid`, `init_stable_s`, `init_first_ping_s`, `init_gps_s` (**não** emite `fraction_obstruction` — causa raiz de `L5B-P0-301`!).
- **Chamadores e empacotamento (`Makefile` / runtime):**
  - `Makefile:L88` (`luci-app-ark-router` Lite): remove `starlink-dish`; baixado sob demanda para `/tmp/starlink-dish` com verificação ELF + SHA-256 por `root/usr/libexec/ark-starlink-telemetry:L96-L128`.
  - `Makefile:L47, L98` (`luci-app-ark-router-full` Full): instala diretamente em `/usr/bin/starlink-dish`.
- **Auditoria de engenharia e segurança — P1 (`L5B-P1-317`):**
  1. **Violação de `PKGARCH:=all` (`Makefile:L47, L98`):** `luci-app-ark-router-full` declara `PKGARCH:=all`, mas empacota um binário ELF exclusivo `aarch64` de 1,44 MB! Em roteadores `x86_64`, `mipsel_24kc`, `arm_cortex-a7` ou `riscv64`, consome 1,44 MB de flash com um executável incompatível (`Exec format error`).
  2. **Proveniência opaca / sem build reproduzível:** O código-fonte `src/main.rs`, `Cargo.toml` e `Cargo.lock` do wrapper não estão versionados no repositório nem há `THIRD_PARTY_LICENSES`/NOTICE atribuindo `starlink-grpc-client`, `tokio`, `tonic`, `musl` (exigido pelas cláusulas de aviso de copyright da licença MIT).
  3. **Comandos mutantes desnecessários:** O binário inclui `reboot` e `set-heater-*`, nunca invocados pelo ARK Router, ampliando impacto caso algum wrapper permita injeção de argumento.
- **Confronto com upstream:**
  - `andywwright/starlink-grpc-client` (`Cargo.toml`, MIT): https://raw.githubusercontent.com/andywwright/starlink-grpc-client/main/Cargo.toml
  - OpenWrt `include/package-pack.mk:L102, L196` (`Architecture: $(PKGARCH)`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk
- **Sugestão (`L5B-P1-317`):** Separar o binário `starlink-dish` em pacote próprio com arquitetura específica mantendo `luci-app-ark-router-full` verdadeiramente `PKGARCH:=all` e versionar `Cargo.lock` + `THIRD_PARTY_LICENSES`:
  ```makefile
  # Antes (Makefile:L47, L98)
  define Package/luci-app-ark-router-full
    PKGARCH:=all
    ...
  endef
  # instala root/usr/bin/starlink-dish (ELF aarch64) dentro de pacote PKGARCH:=all

  # Depois
  define Package/ark-starlink-dish
    SECTION:=net
    CATEGORY:=Network
    TITLE:=Starlink gRPC CLI (arch-specific Rust binary)
    DEPENDS:=@(aarch64||x86_64)
  endef
  # luci-app-ark-router-full permanece PKGARCH:=all e remove starlink-dish do pacote arch-independent
  ```
  Impacto: conformidade de licença/supply-chain e economia de 1,44 MB de flash em arquiteturas não-aarch64.

---

## 6. `root/www/cgi-bin/ark-mesh-export`

`Funções encontradas: 6 | Funções auditadas: 6/6` (+ bloco principal CGI `L6-L10, L169-L183, L198-L300`).

### `client_is_lan_subnet()` (`root/www/cgi-bin/ark-mesh-export:L13-L51`) — Nota: D
- **O que faz e papel arquitetural:** Fallback de verificação de origem LAN por comparação de sub-rede IPv4 (via `ubus`/`uci` + `awk`) ou prefixo IPv6 quando `ip route get` não identifica interface.
- **Contrato / forma correta de chamar:** Sem argumentos; lê global `remote`. Exit `0` se aceito, `1` se negado.
- **Chamadores reais e ordem:** `L104` (`is_authorized`).
- **Auditoria de engenharia:** **BYPASS DE ISOLAMENTO WAN/GUEST VIA IPv6 `fe80:*`/`fd*` (`L16`) — P0 (`L5B-P0-305`):** `case "$remote" in fe80:*|fd*) return 0 ;; esac` autoriza **qualquer** cliente IPv6 link-local (`fe80::`) ou ULA (`fd::`) sem verificar a interface de entrada! Como `uhttpd/proc.c:L166` exporta `REMOTE_ADDR` via `inet_ntop()` **sem** `%interface`, `ip -6 route get fe80::...` em `L59` falha (ou retorna rota errada da primeira interface), caindo em `L16` e autorizando clientes link-local da **WAN** ou **Guest**! A matemática IPv4 em `awk` (`L29-L50`) valida `split == 4` e converte máscara decimal/CIDR corretamente (melhor que `ark-starlink-telemetry`).
- **Confronto com upstream:**
  - `uhttpd` `proc.c:L166` (`inet_ntop` sem scope ID): https://raw.githubusercontent.com/openwrt/uhttpd/master/proc.c
  - Linux `v6.12` `net/ipv6/route.c:L6025-L6130` (`inet6_rtm_getroute` com `oif=0` para link-local ambíguo): https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/ipv6/route.c?h=v6.12
  - RFC 4007 §6 (Scoped Address Architecture — `fe80::/10` exige zone index): https://www.rfc-editor.org/rfc/rfc4007
- **Sugestão:** Rejeitar `fe80:*` no fallback (ou só aceitar IPv6 cujo prefixo pertença explicitamente a `network.interface.lan` `ipv6-prefix-assignment` / `ipv6-address`, jamais `fe80:*` ou `fd*` genérico).
  - Antes (`L16`): `case "$remote" in fe80:*|fd*) return 0 ;; esac`
  - Depois: retornar `1` para `fe80:*` e comparar `fd*` apenas contra o prefixo ULA efetivo de `network.interface.lan` via `ubus`.
  - Impacto: fecha bypass de origem WAN/Guest em IPv6.

### `is_authorized()` (`root/www/cgi-bin/ark-mesh-export:L53-L105`) — Nota: C
- **O que faz e papel arquitetural:** Bloqueia acesso WAN identificando a interface de roteamento de `$REMOTE_ADDR` e permitindo loopback, LAN e VPNs (`wg*`, `zt*`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê global `remote`. Exit `0` se autorizado, `1` se bloqueado.
- **Chamadores reais e ordem:** `L169` (gate principal do CGI).
- **Auditoria de engenharia:** (1) Herda o bypass IPv6 `fe80:*`/`fd*` via `L59` + `L104` (`L5B-P0-305`): para `fe80::...` sem `%dev`, `ip -6 route get` pode retornar `br-lan` (primeira rota `fe80::/64`) mesmo quando o pacote veio da WAN/Guest, ou falhar e cair no fallback permissivo! (2) `L87` aceita `wg*|wireguard*|zt*|zerotier*`, permitindo que clientes VPN remotos leiam `/tmp/dhcp.leases` sem autenticação (`L174-L178`) e tentem força bruta no token de pareamento (não há rate limit!). (3) `L59-L60` passa `"$remote"` direto para `ip route get "$remote"`: caso `REMOTE_ADDR` fosse manipulado por proxy mal configurado, não há validação de formato IP antes; sob `uhttpd`, `REMOTE_ADDR` vem direto de `inet_ntop(peer_addr)` (seguro).
- **Confronto com upstream:** `uhttpd/proc.c:L166` e Linux `net/ipv6/route.c:L6025-L6130`.
- **Sugestão:** Bloquear `fe80:*` explicitamente antes de `ip -6 route get` (pois CGI não recebe `ifindex` do socket em `uhttpd`) e restringir `ark-mesh-export` estritamente à bridge LAN (`lan_devs`), sem `wg*`/`zt*` salvo se exigido por arquitetura.

### `is_valid_host_header()` (`root/www/cgi-bin/ark-mesh-export:L107-L127`) — Nota: B
- **O que faz e papel arquitetural:** Mitiga DNS rebinding exigindo que o cabeçalho `HTTP_HOST` seja um endereço IP literal válido (IPv4 ou IPv6).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `HTTP_HOST`. Exit `0` se válido, `1` se rejeitado.
- **Chamadores reais e ordem:** `L169` (gate principal).
- **Auditoria de engenharia:** (1) `L109`: `[ -z "$h" ] && return 0` permite requisições HTTP/1.0 **sem cabeçalho `Host:`** (deveria falhar fechado em HTTP/1.1+). (2) `L125`: regex `^([0-9a-fA-F]{0,4}:){2,7}[0-9a-fA-F]{0,4}$` aceita strings inválidas como `:::::` (menor risco pois não é um domínio DNS). (3) Positivo: barra corretamente domínios atacantes em ataques de DNS rebinding para IP privado da LAN (onde `uhttpd` `rfc1918_filter` não atua, conforme `uhttpd/client.c:L302`).
- **Confronto com upstream:** `uhttpd/client.c:L297-L309` (`rfc1918_filter_check`) — https://raw.githubusercontent.com/openwrt/uhttpd/master/client.c.
- **Sugestão:** Exigir `HTTP_HOST` não-vazio (`[ -n "$h" ] || return 1`) e validar `HTTP_ORIGIN`/`HTTP_REFERER` ausente ou mesmo host.

### `extract_pair_token()` (`root/www/cgi-bin/ark-mesh-export:L129-L144`) — Nota: D
- **O que faz e papel arquitetural:** Extrai e sanitiza o token de pareamento Mesh de `X-Ark-Mesh-Token`, `Authorization: Bearer` ou `QUERY_STRING` (`token=...`).
- **Contrato / forma correta de chamar:** Sem argumentos; lê `HTTP_X_ARK_MESH_TOKEN`, `HTTP_AUTHORIZATION`, `QUERY_STRING`. Imprime token filtrado `[A-Za-z0-9_-]` em stdout.
- **Chamadores reais e ordem:** `L148` (`has_valid_pair_token`).
- **Auditoria de engenharia:**
  1. **INCOMPATIBILIDADE FATAL COM `uhttpd` (`L130`) — P0 (`L5B-P0-304`):** `uhttpd` (`proc.c:L25-L76`, `cgi.c:L51-L59`) limpa o ambiente (`clearenv()`) e exporta **apenas 16 cabeçalhos HTTP fixos** (`HTTP_AUTHORIZATION` está incluído; **`HTTP_X_ARK_MESH_TOKEN` NÃO EXISTE na whitelist e é descartado**!). Como o chamador `root/usr/lib/ark/modules/wifi.sh:L2048-L2062` envia o token **exclusivamente** no cabeçalho `X-Ark-Mesh-Token` (e ainda usa `-H` inválido em `uclient-fetch` — `uclient-fetch.c:L698` só aceita `--header`), o pareamento Mesh entre Master e Satélite **sempre retorna `403 Forbidden` sob `uhttpd`**!
  2. **Aceita token em `QUERY_STRING` com globbing (`L136-L142`) — P1 (`L5B-P1-315`):** Passar segredos em `?token=...` vaza o token em logs HTTP/syslog (`uwsgi-luci-cgi_io` loga `%(uri)`), além de `for kv in $(printf '%s' "$QUERY_STRING" | tr '&' ' ')` sofrer expansão de globs (`*`, `?`) e word-splitting!
- **Confronto com upstream:**
  - `uhttpd` whitelist de headers: `openwrt/uhttpd` (`master/proc.c:L25-L76, L170-L177` e `cgi.c:L51-L59`) — https://raw.githubusercontent.com/openwrt/uhttpd/master/proc.c e https://raw.githubusercontent.com/openwrt/uhttpd/master/cgi.c
  - `uclient-fetch` opções: `openwrt/uclient` (`master/uclient-fetch.c:L656-L698`) — https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c
- **Sugestão (`L5B-P0-304`, `L5B-P1-315`):** Padronizar `Authorization: Bearer <token>` como único transporte (suportado por `uhttpd` em `proc.c:L64`, `nginx`/`uwsgi` e `uclient-fetch --header` / `curl -H`) e remover `?token=` de `QUERY_STRING`:
  ```sh
  # Antes (ark-mesh-export:L129-L144)
  extract_pair_token() {
      raw="${HTTP_X_ARK_MESH_TOKEN:-}"
      if [ -z "$raw" ] && [ -n "${HTTP_AUTHORIZATION:-}" ]; then ... fi
      if [ -z "$raw" ] && [ -n "${QUERY_STRING:-}" ]; then
          for kv in $(printf '%s' "$QUERY_STRING" | tr '&' ' '); do ... done
      fi
  }

  # Depois (ark-mesh-export + chamador wifi.sh:L2048-L2060 com --header="Authorization: Bearer ...")
  extract_pair_token() {
      local raw=""
      case "${HTTP_AUTHORIZATION:-}" in
          Bearer\ *|bearer\ *) raw="${HTTP_AUTHORIZATION#* }" ;;
      esac
      printf '%s' "$raw" | tr -cd 'A-Za-z0-9_-'
  }
  ```
  Impacto: corrige 100% do pareamento Mesh sob `uhttpd`, elimina vazamento de token em query string/syslog e bloqueia globbing em `QUERY_STRING`.

### `has_valid_pair_token()` (`root/www/cgi-bin/ark-mesh-export:L146-L167`) — Nota: C
- **O que faz e papel arquitetural:** Valida o token extraído contra o token temporário (`/tmp/ark-mesh-pair.token`, TTL 180 s) ou contra `equipe_dashboard.mesh.cluster_token`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `ARK_MESH_PAIR_FILE`, UCI `equipe_dashboard.mesh.cluster_token`. Exit `0` se válido, `1` caso contrário.
- **Chamadores reais e ordem:** `L180` (gate de exportação de credenciais Wi-Fi/Mesh).
- **Auditoria de engenharia:** (1) `L155-L157`: se `date +%s` falhar (`now=0`) e `saved_exp=0`, `[ "$now" -le "$saved_exp" ]` avalia `0 -le 0` (**verdadeiro**!), aceitando token com expiração inválida! (2) Token temporário **não é consumido (replayable)** durante 180 s e não há rate limiting contra força bruta na LAN/VPN. (3) `cluster_token` (`L162`) é estático sem expiração/rotação em `/etc/config/equipe_dashboard` (tipicamente `0644`). (4) Positivo: checa `[ ! -L "$pair_file" ]` (proteção anti-symlink) e exige comprimento mínimo (`>= 8` / `>= 12`).
- **Confronto com upstream:** `openwrt/uci` mantém `0644` por padrão em `/etc/config/*`.
- **Sugestão:** Exigir `[ "$now" -gt 0 ] && [ "$saved_exp" -gt 0 ] && [ "$now" -le "$saved_exp" ]`, consumir (remover) `$pair_file` após pareamento bem-sucedido (ou manter contador de tentativas falhas com bloqueio após 5 erros) e garantir `0600` se `cluster_token` for armazenado.

### `json_escape()` (`root/www/cgi-bin/ark-mesh-export:L185-L196`) — Nota: A
- **O que faz e papel arquitetural:** Escapa `\`, `"`, `\r`, `\t` e `\n` para interpolação segura em strings JSON.
- **Contrato / forma correta de chamar:** `$1`: string arbitrária. Imprime string escapada sem newline final.
- **Chamadores reais e ordem:** `L264, L276, L283-L295`.
- **Auditoria de engenharia:** Não escapa caracteres de controle ASCII `< 0x20` além de `\r`, `\t`, `\n` (ex.: `\b`, `\f`, `\u0001`), mas evita `gsub` problemático na maioria dos casos; duplica `json_escape()` de `common.sh` (compreensível em CGI autocontido para menor latência).
- **Confronto com upstream:** RFC 8259 §7 exige escape de todos os caracteres de controle `U+0000..U+001F`.
- **Sugestão:** Tratar demais caracteres de controle `[[:cntrl:]]` (removendo ou escapando para `\u00XX`).

### Bloco principal CGI `root/www/cgi-bin/ark-mesh-export` (`L6-L10, L169-L183, L198-L300`) — Nota: D
- **O que faz e papel arquitetural:** Serve `/tmp/dhcp.leases` em texto puro (`?action=leases`) ou exporta JSON com SSIDs, senhas Wi-Fi (`key_2g`, `key_5g`), `mesh_key`, `mobility_domain`, leases e nomes de dispositivos para satélites Mesh.
- **Contrato / forma correta de chamar:** Invocado via HTTP CGI (`/cgi-bin/ark-mesh-export`) por `root/usr/lib/ark/modules/wifi.sh:L2048-L2062` e `root/usr/lib/ark/modules/devices.sh:L1623-L1625`.
- **Auditoria de engenharia:**
  1. **Exposição sem autenticação de `/tmp/dhcp.leases` (`L174-L178`) — P0 (`L5B-P0-305`):** Roda **antes** de `has_valid_pair_token` (`L180`). Qualquer cliente na LAN, WireGuard, ZeroTier (ou via bypass `fe80:*`/`fd*`) lê todos os MACs, IPs e hostnames da rede sem nenhuma credencial!
  2. **Credenciais Wi-Fi/Mesh trafegam em HTTP texto plano (`wifi.sh:L2048` `http://...`)** — qualquer sniffer na rede local captura `key_2g`, `key_5g` e `mesh_key` durante o pareamento.
  3. **Sem validação de `REQUEST_METHOD`**, sem `X-Content-Type-Options: nosniff` e sem `Referrer-Policy: no-referrer` nos cabeçalhos HTTP (`L8, L170, L175, L181, L281`).
  4. **Quebra de JSON em `leases_json` (`L264`) — P1 (`L5B-P1-315`):** `${l_ts:-0}` não é validado como inteiro antes da interpolação sem aspas.
  5. **15 expansões sem aspas em `uci get` (`L202-L273`, `SC2086`)** e `wireless.extra_mesh_r1` hardcoded (`L250-L251`).
  6. **Quebrado + vazamento de código-fonte sob `luci-nginx` — P0 (`L5B-P0-307`):** Sem bloco `location` em `/etc/nginx/conf.d/`.
- **Confronto com upstream:** `uhttpd` CGI/1.1 (`proc.c:L109-L129`) e OpenWrt `nginx` `uci.conf.template` (`root /www;`).
- **Sugestão (`L5B-P0-305`, `L5B-P1-315`, `L5B-P2-325`):** Exigir `REQUEST_METHOD = GET`, adicionar headers de segurança, exigir `has_valid_pair_token` antes de `?action=leases`, validar `l_ts` como inteiro e citar expansões UCI:
  ```sh
  # Antes (ark-mesh-export:L174-L183)
  if [ "$QUERY_STRING" = "action=leases" ] || printf '%s' "$QUERY_STRING" | grep -qE '(^|&)action=leases(&|$)'; then
      printf 'Content-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\n\r\n'
      cat /tmp/dhcp.leases 2>/dev/null || true
      exit 0
  fi
  if ! has_valid_pair_token; then

  # Depois
  [ "${REQUEST_METHOD:-GET}" = "GET" ] || { printf 'Status: 405 Method Not Allowed\r\nContent-Type: application/json\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n\r\n{"error":"Method not allowed"}\n'; exit 0; }
  if ! has_valid_pair_token; then
      printf 'Status: 403 Forbidden\r\nContent-Type: application/json\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n\r\n{"error":"Pair token required"}\n'
      exit 0
  fi
  if [ "$QUERY_STRING" = "action=leases" ] || printf '%s' "$QUERY_STRING" | grep -qE '(^|&)action=leases(&|$)'; then
      printf 'Content-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n\r\n'
      cat /tmp/dhcp.leases 2>/dev/null || true
      exit 0
  fi
  ```
  Impacto: fecha exposição não autenticada de `/tmp/dhcp.leases` e protege cabeçalhos de resposta CGI.

---

## 7. `root/www/cgi-bin/ark-starlink-telemetry`

`Funções encontradas: 7 | Funções auditadas: 7/7` (+ bloco principal CGI `L6, L140-L142, L152-L178`).

### `reply_error()` (`root/www/cgi-bin/ark-starlink-telemetry:L8-L13`) — Nota: A
- **O que faz e papel arquitetural:** Emite resposta HTTP CGI de erro em JSON e encerra o processo com exit `0`.
- **Contrato / forma correta de chamar:** `$1`: status HTTP (ex.: `'403 Forbidden'`), `$2`: mensagem.
- **Chamadores reais e ordem:** `L140, L141, L142`.
- **Auditoria de engenharia:** Escapa `\` e `"` via `sed`; falta `local status message` e falta `Referrer-Policy: no-referrer` (presente em `L153`).
- **Confronto com upstream:** `uhttpd/proc.c:L201-L212` interpreta cabeçalho `Status: NNN Msg` com exatamente 3 dígitos + espaço (formato correto aqui).
- **Sugestão:** Adicionar `local status message` e `Referrer-Policy: no-referrer\r\n`.

### `client_is_authorized()` (`root/www/cgi-bin/ark-starlink-telemetry:L15-L58`) — Nota: D
- **O que faz e papel arquitetural:** Verifica se `$REMOTE_ADDR` pertence à rede local (loopback, LAN, WireGuard ou ZeroTier) e bloqueia interfaces WAN.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `REMOTE_ADDR`. Exit `0` se autorizado, `1` caso contrário.
- **Chamadores reais e ordem:** `L142` (gate de acesso do CGI).
- **Auditoria de engenharia:**
  1. **Bypass IPv6 `fe80:*`/`fd*` (`L26, L57` -> `L66`) — P0 (`L5B-P0-305`):** Mesmo defeito de `ark-mesh-export`: `REMOTE_ADDR` sem `%dev` faz `ip -6 route get fe80::...` retornar a primeira interface ou falhar, caindo em `client_is_lan()` (`L66`), que autoriza incondicionalmente qualquer `fe80:*` ou `fd*` (inclusive WAN ou Guest!).
  2. **Não consulta `ubus` `l3_device` para WANs (`L34-L42`):** Só consulta UCI `.device`/`.ifname` (ao contrário de `ark-mesh-export:L69-L73`), perdendo dispositivos WAN dinâmicos (ex.: `eth1.10`, `wwan0` criado por protocolo QMI/MBIM).
  3. **Falta `local remote` (`L16`).**
- **Confronto com upstream:** `uhttpd/proc.c:L166` e Linux `v6.12` `net/ipv6/route.c:L6025-L6130`.
- **Sugestão:** Rejeitar `fe80:*`, incluir `ubus` `l3_device` na lista `wan_devs`, e rejeitar explicitamente `br-guest*`/interfaces não-LAN antes do fallback.

### `client_is_lan()` (`root/www/cgi-bin/ark-starlink-telemetry:L60-L81`) — Nota: D
- **O que faz e papel arquitetural:** Verifica por máscara de sub-rede se `$REMOTE_ADDR` pertence à interface `lan`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `REMOTE_ADDR`. Exit `0`/`1`.
- **Chamadores reais e ordem:** `L57` (`client_is_authorized`).
- **Auditoria de engenharia:** (1) `L66`: `case "$remote" in fe80:*|fd*) return 0 ;; esac` autoriza qualquer link-local/ULA sem validar prefixo/interface (`L5B-P0-305`). (2) `L75`: `ipnum()` **não valida `split(ip,p,".") == 4`** nem octetos `0..255`. (3) Sem `local` em `remote`, `lan_json`, `lan_ip`, `lan_mask`.
- **Confronto com upstream:** RFC 4007 §6 / RFC 4193 (ULA `fc00::/7` exige comparação contra o prefixo `/48` ou `/64` real da LAN, não `fd*` universal).
- **Sugestão:** Comparar IPv6 contra prefixos reais de `network.interface.lan`, validar `split == 4` + octetos `0..255` em `ipnum()` e declarar variáveis `local`.

### `client_is_wireguard()` (`root/www/cgi-bin/ark-starlink-telemetry:L83-L102`) — Nota: D
- **O que faz e papel arquitetural:** Verifica se `$REMOTE_ADDR` pertence à sub-rede IPv4 de alguma interface `wg*`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `REMOTE_ADDR`. Exit `0`/`1`.
- **Chamadores reais e ordem:** `L57` (`client_is_authorized`).
- **Auditoria de engenharia:**
  1. **Colisão de IPv6 com sub-rede IPv4 no `awk` (`L91-L97`) — P0 (`L5B-P0-305`):** Não rejeita `$remote` IPv6 (`case "$remote" in *:*) return 1 ;; esac`) e `ipnum()` não exige `split(ip,p,".") == 4`! Se `$remote` for um IPv6 começando por `10:` (ou qualquer decimal que coincida com o 1º octeto de uma sub-rede `/8`), `split("10::1", p, ".")` coloca `"10::1"` em `p[1]`, convertido numericamente pelo `awk` para `10`, computando `10.0.0.0` e **retornando `0` (AUTORIZADO)** contra uma interface WireGuard `10.x.x.x/8`!
  2. **Alargamento arbitrário de `/32` para `/24` (`L90`):** `[ "$wg_mask" = "32" ] && wg_mask=24` autoriza 254 IPs vizinhos que podem não pertencer ao túnel WireGuard!
  3. **Sem `local`** em `remote`, `wg_cidr`, `wg_ip`, `wg_mask`.
- **Confronto com upstream:** BusyBox `awk` converte prefixo numérico de string (ex.: `"10::1" * 256 == 2560`) segundo POSIX `awk` §Expressions.
- **Sugestão (`L5B-P0-305`):** Rejeitar `fe80:*`/IPv6 não validado em `client_is_lan()` e `client_is_wireguard()`, e validar 4 octetos IPv4 `0..255` em `ipnum()`:
  ```sh
  # Antes (ark-starlink-telemetry:L66, L74-L80, L89-L96)
  case "$remote" in fe80:*|fd*) return 0 ;; esac
  ...
  function ipnum(ip, p) { split(ip,p,"."); return (((p[1]*256+p[2])*256+p[3])*256+p[4]) }
  ...
  [ "$wg_mask" = "32" ] && wg_mask=24

  # Depois
  case "$remote" in
      *:*) return 1 ;; # IPv6 exige comparacao explicita contra prefixos GUA/ULA reais da LAN
  esac
  ...
  awk -v client="$remote" -v lan="$wg_ip" -v bits="$wg_mask" '
      function ipnum(ip, p, i) {
          if (split(ip, p, ".") != 4) return -1
          for (i = 1; i <= 4; i++) if (p[i] !~ /^[0-9]+$/ || p[i] < 0 || p[i] > 255) return -1
          return (((p[1]*256+p[2])*256+p[3])*256+p[4])
      }
      BEGIN {
          c = ipnum(client); l = ipnum(lan)
          if (c < 0 || l < 0 || bits < 0 || bits > 32) exit 1
          block = 2 ^ (32 - bits)
          exit (int(c / block) == int(l / block)) ? 0 : 1
      }'
  ```
  Impacto: elimina bypass `fe80:*`/`fd*` e colisão IPv6 `10::1` vs sub-rede WireGuard/ZeroTier IPv4.

### `client_is_zerotier()` (`root/www/cgi-bin/ark-starlink-telemetry:L104-L138`) — Nota: D
- **O que faz e papel arquitetural:** Verifica se `$REMOTE_ADDR` pertence a alguma sub-rede ZeroTier ativa via `zerotier-cli` e `ip -4 addr show`.
- **Contrato / forma correta de chamar:** Sem argumentos; lê `REMOTE_ADDR`. Exit `0`/`1`.
- **Chamadores reais e ordem:** `L57` (`client_is_authorized`).
- **Auditoria de engenharia:** (1) Mesma falha crítica de `ipnum()` sem validação de IPv4 (`L113, L128`) que `client_is_wireguard()` (`L5B-P0-305`), agravada pelo fato de `zerotier-cli -j listnetworks` retornar **também endereços IPv6** em `assignedAddresses[*]`! (2) Invocar `zerotier-cli` em CGI não-autenticado adiciona latência e superfície de DoS a cada requisição que chega ao fallback. (3) Sem `local` em `remote`, `zt_cidr`, `zt_ip`, `zt_mask`.
- **Confronto com upstream:** `zerotier-cli -j listnetworks` retorna JSON com `assignedAddresses` contendo CIDRs IPv4 e IPv6.
- **Sugestão:** Rejeitar `$remote` IPv6 antes do loop IPv4, filtrar apenas CIDRs IPv4, validar 4 octetos em `ipnum()` e remover a chamada redundante a `zerotier-cli` (os IPs atribuídos já constam em `ip -4 -o addr show`).

### `query_value()` (`root/www/cgi-bin/ark-starlink-telemetry:L144-L146`) — Nota: A
- **O que faz e papel arquitetural:** Extrai o primeiro valor correspondente à chave `$1` de `QUERY_STRING`.
- **Contrato / forma correta de chamar:** `$1`: nome literal de parâmetro (`action`, `wan`). Imprime valor bruto (não faz URL-decode).
- **Chamadores reais e ordem:** `L152` (`action`), `L160` (`wan`).
- **Auditoria de engenharia:** Como `$1` só recebe literais fixos (`action`, `wan`), não há injeção em `sed`. Ausência de URL-decode é benéfica aqui pois força nomes limpos validados por `valid_wan_name`.
- **Confronto com upstream:** `QUERY_STRING` padrão CGI/1.1 (`RFC 3875`).

### `valid_wan_name()` (`root/www/cgi-bin/ark-starlink-telemetry:L148-L150`) — Nota: S
- **O que faz e papel arquitetural:** Restringe o parâmetro `wan` estritamente ao padrão `^wan([0-9]+)?$`.
- **Contrato / forma correta de chamar:** `$1`: nome da WAN. Exit `0`/`1`.
- **Chamadores reais e ordem:** `L161`.
- **Auditoria de engenharia:** Bloqueia command injection, path traversal e metacaracteres. (Observação: ainda permite `wan08`, tratado em `L5B-P1-319` no `wan_to_port`.)
- **Confronto com upstream:** Convenção de seções UCI `network.wan*` no OpenWrt.

### Bloco principal CGI `root/www/cgi-bin/ark-starlink-telemetry` (`L6, L140-L142, L152-L178`) — Nota: C
- **O que faz e papel arquitetural:** Controla habilitação (`public_view=1`), método `GET`, autorização de rede e roteia `action=list|query|set_active`.
- **Contrato / forma correta de chamar:** Invocado via HTTP `GET /cgi-bin/ark-starlink-telemetry?action=list` ou `?action=query&wan=<wan>`.
- **Chamadores reais e ordem:** `root/www/starlink/index.html:L398, L618, L645, L667`.
- **Auditoria de engenharia:**
  1. **Vulnerável a DNS Rebinding na LAN (`L140-L142`) — P1 (`L5B-P1-314`):** Ao contrário de `ark-mesh-export`, **não valida `HTTP_HOST`**! Em `uhttpd/client.c:L297-L309`, `rfc1918_filter` **permite** requisições de cliente RFC1918 para IP RFC1918 do roteador (`192.168.73.1`) mesmo com `Host: evil.com`! Qualquer página externa visitada por um dispositivo na LAN pode fazer DNS rebinding para `192.168.73.1`, ler `?action=list` (IPs WAN/gateways) e `?action=query&wan=wan` (GPS/telemetria) e causar DoS!
  2. **Mutação de estado em `GET ?action=list` (`L156-L158`) — P1 (`L5B-P1-314`):** Delega para `starlink-public-list`, que executa `starlink_setup_policy_routing()` (`sysctl`/`nft`/`uci commit firewall`) se `/etc/ark/ark_starlink.nft` não existir!
  3. **Sem rate limiting / limite de concorrência (`L159-L173`) — P1 (`L5B-P1-314`):** Requisições paralelas em `?action=query` disparam múltiplas instâncias de `equipe-dashboard-control` + `starlink-dish` (binário Rust Tokio de 1,44 MB) + watchdog de 7 s.
  4. **Interpolação JSON bruta (`L167`) e vazamento de `/tmp/ark-starlink-public.$$.err` (`L164`) — P1 (`L5B-P1-314`):** `printf '{"ok":true,"wan":"%s","telemetry":%s}\n' "$wan" "$output"` gera JSON quebrado se `$output` vier vazio/não-JSON; sem `trap` para remover `$err_file` se cliente abortar conexão.
  5. **Positivo:** Desativado por padrão (`enabled=0`), bloqueia métodos != `GET` (`405`), rejeita `set_active` (`L174-L176`, garantindo somente leitura) e inclui `Cache-Control: no-store`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`.
- **Confronto com upstream:** `uhttpd/client.c:L297-L309` (`rfc1918_filter` só bloqueia RFC1918 -> IP público, nunca RFC1918 -> IP privado LAN).
- **Sugestão (`L5B-P1-314`):** Portar `is_valid_host_header()` (bloqueando DNS rebinding na LAN), adicionar `trap` para `$err_file` e validar `$output` antes de interpolar JSON:
  ```sh
  # Antes (ark-starlink-telemetry:L140-L142, L164-L167)
  [ "$enabled" = 1 ] || reply_error '403 Forbidden' 'Visualização pública Starlink desativada.'
  [ "${REQUEST_METHOD:-GET}" = GET ] || reply_error '405 Method Not Allowed' 'Somente leitura GET.'
  client_is_authorized || reply_error '403 Forbidden' '...'
  ...
  err_file="/tmp/ark-starlink-public.$$.err"
  ...
  printf '{"ok":true,"wan":"%s","telemetry":%s}\n' "$wan" "$output"

  # Depois
  is_valid_host_header || reply_error '403 Forbidden' 'Host HTTP inválido.'
  ...
  err_file="/tmp/ark-starlink-public.$$.err"
  trap 'rm -f "$err_file"' EXIT INT TERM
  ...
  if [ -n "$output" ] && printf '%s' "$output" | jsonfilter -q -e '@' >/dev/null 2>&1; then
      printf '{"ok":true,"wan":"%s","telemetry":%s}\n' "$wan" "$output"
  else
      reply_error '502 Bad Gateway' 'Resposta de telemetria inválida.'
  fi
  ```
  Impacto: bloqueia DNS rebinding na LAN, impede vazamento de arquivos `.err` em `/tmp` e garante JSON bem-formado.

---

## 8. `root/etc/nginx/conf.d/ark-starlink.locations`

`Unidades encontradas: 1 bloco Nginx location (sem funções) | Auditadas: 1/1`

### Bloco `location = /cgi-bin/ark-starlink-telemetry` (`root/etc/nginx/conf.d/ark-starlink.locations:L1-L6`) — Nota: D
- **O que faz e papel arquitetural:** Encaminha o endpoint CGI público Starlink no servidor Nginx (`luci-nginx`) para o socket uWSGI `luci-cgi_io.socket` em modo CGI (`uwsgi_modifier1 9`).
- **Contrato / forma correta de chamar:** Incluído automaticamente pelo Nginx do OpenWrt (`include conf.d/*.locations;` dentro de `_lan.conf`).
- **Chamadores reais e ordem:** Nginx (`luci-nginx` / `nginx-mod-luci`) ao receber `GET /cgi-bin/ark-starlink-telemetry` vindo de `root/www/starlink/index.html`.
- **Auditoria de engenharia:**
  1. **OMISSÃO CRÍTICA DE `/cgi-bin/ark-mesh-export` — P0 (`L5B-P0-307`):** O template padrão do Nginx no OpenWrt (`net/nginx-util/files/uci.conf.template:L31`) define `root /www;`, e `luci.locations` mapeia apenas `/cgi-bin/luci` e `/cgi-bin/cgi-(backup|download|upload|exec)`. Como **não existe nenhum bloco `location` para `/cgi-bin/ark-mesh-export`**, sob `luci-nginx` qualquer requisição a `/cgi-bin/ark-mesh-export` **NÃO executa o CGI — o Nginx baixa o script shell inteiro `/www/cgi-bin/ark-mesh-export` como arquivo estático**, quebrando 100% do pareamento/leases Mesh sob Nginx e expondo o código-fonte!
  2. **Sem endurecimento Nginx:** Não restringe método (`limit_except GET { deny all; }`), não protege `/starlink/` com headers `Content-Security-Policy` / `X-Frame-Options: DENY` / `Referrer-Policy: no-referrer`. Ademais, `luci-cgi_io.ini` grava `%(method) %(uri)` no syslog (`uwsgi-luci-cgi_io`) — qualquer token enviado em query string seria registrado em syslog.
  3. **Permissão no working tree (`P2`):** `ls -la` mostra `-rwx------` (`0700`) no disco local (no Git está `100644`); empacotadores locais que preservam modo (`cp -fpR` em `Makefile:L83`) podem herdar `0700` se não normalizarem arquivos não-executáveis.
  4. **Correto (verificado no upstream):** `uwsgi_modifier1 9`, `uwsgi_param SERVER_ADDR $server_addr;`, `unix:////var/run/luci-cgi_io.socket` (idêntico a `luci.locations` upstream), e `luci-cgi_io.ini` define `cgi = /www/`, permitindo a execução de `/www/cgi-bin/ark-starlink-telemetry` sob `cgi_plugin.c:L550-L565`.
- **Confronto com upstream:**
  - `openwrt/packages` (`openwrt-24.10`) `net/nginx/files-luci-support/luci.locations:L1-L13`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nginx/files-luci-support/luci.locations
  - `openwrt/packages` (`openwrt-24.10`) `net/uwsgi/files-luci-support/luci-cgi_io.ini:L1-L28`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/uwsgi/files-luci-support/luci-cgi_io.ini
  - `openwrt/packages` (`openwrt-24.10`) `net/nginx-util/files/uci.conf.template:L1-L32`: https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nginx-util/files/uci.conf.template
  - `unbit/uwsgi` (`master`) `plugins/cgi/cgi_plugin.c:L545-L566`: https://raw.githubusercontent.com/unbit/uwsgi/master/plugins/cgi/cgi_plugin.c
- **Sugestão (`L5B-P0-307`):** Adicionar bloco `location = /cgi-bin/ark-mesh-export` (e `limit_except GET { deny all; }` em ambos):
  - Antes (`root/etc/nginx/conf.d/ark-starlink.locations:L1-L6` — apenas `/cgi-bin/ark-starlink-telemetry`, omitindo `/cgi-bin/ark-mesh-export`):
    ```nginx
    location = /cgi-bin/ark-starlink-telemetry {
        include uwsgi_params;
        uwsgi_param SERVER_ADDR $server_addr;
        uwsgi_modifier1 9;
        uwsgi_pass unix:////var/run/luci-cgi_io.socket;
    }
    ```
  - Depois (adicionar bloco para `/cgi-bin/ark-mesh-export` e `limit_except GET`):
    ```nginx
    location = /cgi-bin/ark-starlink-telemetry {
        limit_except GET { deny all; }
        include uwsgi_params;
        uwsgi_param SERVER_ADDR $server_addr;
        uwsgi_modifier1 9;
        uwsgi_pass unix:////var/run/luci-cgi_io.socket;
    }
    location = /cgi-bin/ark-mesh-export {
        limit_except GET { deny all; }
        include uwsgi_params;
        uwsgi_param SERVER_ADDR $server_addr;
        uwsgi_modifier1 9;
        uwsgi_pass unix:////var/run/luci-cgi_io.socket;
    }
    ```
  - Impacto: corrige execução de `ark-mesh-export` sob `luci-nginx` e impede download estático do script CGI.

---

## 9. `root/www/starlink/index.html`

`Funções encontradas: 21 | Funções auditadas: 21/21` (JS inline `L395-L715`: IIFE, arrow functions atribuídas, funções nomeadas/`async`, métodos `window.*` e handlers inline).

**Observações do HTML/CSS (`L1-L394`):** Servido estaticamente em `/starlink/` mesmo quando `public_view=0` (expondo fingerprinting e portas `9201`/`9202` em `L362`). Não define `<meta http-equiv="Content-Security-Policy">`. No working tree local está com modo `0700` (`100644` no Git).

### IIFE `(()=>{ ... })()` (`root/www/starlink/index.html:L396-L714`) — Nota: B
- **O que faz e papel arquitetural:** Encapsula o estado e lógica da SPA pública de alinhamento multi-antena Starlink (`'use strict'`).
- **Contrato / forma correta de chamar:** Autoexecutada no carregamento da tag `<script>` após `<main>`. Expõe apenas `window.setActiveRoute` e `window.selectSingleWan` (desnecessariamente globais por causa de `onclick` inline).
- **Chamadores reais e ordem:** Browser ao carregar `/starlink/index.html` (linkado em `src/modules/starlink.js:L105`).
- **Auditoria de engenharia:** Bom uso de `'use strict'` e `credentials: 'omit'` no `fetch`; porém expõe funções em `window.*` exclusivamente para suportar atributos `onclick="..."` em HTML concatenado (anti-padrão incompatível com CSP estrita e fonte de XSS por atributo).
- **Confronto com upstream:** WHATWG HTML Standard / OWASP DOM XSS Prevention Cheat Sheet (evitar handlers inline e usar `addEventListener`).
- **Sugestão:** Eliminar `window.setActiveRoute` / `window.selectSingleWan` e usar delegação de evento `click` com `data-wan`.

### `q` (`root/www/starlink/index.html:L399`) — Nota: B
- **O que faz e papel arquitetural:** Atalho arrow function para `document.querySelector(s)`.
- **Contrato / forma correta de chamar:** `q(selector: string) -> Element | null`.
- **Chamadores reais e ordem:** `L431-L441, L496-L501, L543-L612, L621-L626, L650-L654, L675-L708`.
- **Auditoria de engenharia:** Em `L543-L626`, recebe `#azdial-${wanName}` sem `CSS.escape(wanName)`: se `wanName` contiver `.` ou `:`, `querySelector` lança `SyntaxError` (`DOMException`).
- **Confronto com upstream:** CSSOM `CSS.escape()` / DOM `document.getElementById()` (que não interpreta seletores CSS e é imune a caracteres especiais).
- **Sugestão:** Usar `document.getElementById('azdial-' + wanName)` para lookups por ID dinâmico.

### `esc` (`root/www/starlink/index.html:L408`) — Nota: B
- **O que faz e papel arquitetural:** Escapa `&`, `<`, `>`, `"` e `'` para entidades HTML (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&#39;`).
- **Contrato / forma correta de chamar:** `esc(s: any) -> string`.
- **Chamadores reais e ordem:** `L450, L454, L458, L461, L464, L469-L488, L503, L515-L516`.
- **Auditoria de engenharia:** Adequado para conteúdo de texto HTML e atributos simples, **porém INSUFICIENTE dentro de literais JS em atributos `onclick="fn('${esc(x)}')"` (`L461, L515`)** porque o parser HTML decodifica `&#39;` antes do motor JS e `esc` não escapa `\` (`L5B-P1-316`)!
- **Confronto com upstream:** HTML5 Parsing Specification (atributos são decodificados por entidades HTML antes da execução de event handlers JS).
- **Sugestão:** Manter `esc` apenas para texto/atributos de dados; nunca usá-lo dentro de código JS em `onclick`.

### `diff` (`root/www/starlink/index.html:L409`) — Nota: B
- **O que faz e papel arquitetural:** Calcula a menor distância angular (0..180°) entre dois ângulos em graus.
- **Contrato / forma correta de chamar:** `diff(a: number, b: number) -> number`.
- **Chamadores reais e ordem:** `L532` (`updateDishDials`).
- **Auditoria de engenharia:** `Math.abs(((a - b + 540) % 360) - 180)` falha em JS quando `a - b < -540` porque `%` preserva sinal negativo (ex.: `diff(-200, 350) === 190`).
- **Confronto com upstream:** ECMAScript `Remainder` (`%`) mantém o sinal do dividendo.
- **Sugestão:** `const diff = (a, b) => Math.abs(((((a - b) % 360) + 540) % 360) - 180);`.

### `polar` (`root/www/starlink/index.html:L410-L413`) — Nota: S
- **O que faz e papel arquitetural:** Converte coordenadas polares (0° = Norte/topo) em coordenadas cartesianas `[x, y]` para o SVG.
- **Contrato / forma correta de chamar:** `polar(cx, cy, r, d) -> [number, number]`.
- **Chamadores reais e ordem:** `L415` (`sector`), `L540` (`updateDishDials`).
- **Auditoria de engenharia:** Matemática limpa e pura, sem efeitos colaterais.
- **Confronto com upstream:** Sistema de coordenadas SVG (`+y` para baixo, `-90°` alinha 0° ao Norte).

### `sector` (`root/www/starlink/index.html:L414-L417`) — Nota: A
- **O que faz e papel arquitetural:** Gera o atributo SVG `d` de uma fatia circular representando a janela angular aceitável do alinhamento.
- **Contrato / forma correta de chamar:** `sector(cx, cy, r, c, span) -> string`.
- **Chamadores reais e ordem:** `L546, L571` (`updateDishDials`, com `span=20` e `span=16`).
- **Auditoria de engenharia:** Hardcode `large-arc-flag = 0` (`A${r},${r} 0 0 1`), correto para `span <= 180`, mas incorreto se um dia `span > 180`; retorna `NaN` no path se `c` não for finito.
- **Confronto com upstream:** SVG 2 Paths `A rx ry x-axis-rotation large-arc-flag sweep-flag x y`.
- **Sugestão:** Usar `${span > 180 ? 1 : 0}` e `Number.isFinite` no chamador.

### `fetchJson()` (`root/www/starlink/index.html:L419-L424`) — Nota: A
- **O que faz e papel arquitetural:** Executa `fetch` sem cache nem cookies (`credentials: 'omit'`), faz parse seguro de JSON e lança erro se `!r.ok || !d.ok`.
- **Contrato / forma correta de chamar:** `async fetchJson(url: string) -> Promise<object>`.
- **Chamadores reais e ordem:** `L618` (`querySingle`), `L645` (`setActiveRoute`), `L667` (`init`).
- **Auditoria de engenharia:** Positivo: `cache: 'no-store'` e `credentials: 'omit'` protegem contra envio acidental de cookies LuCI; callback `.catch(() => ({ ok: false, error: 'Resposta inválida' }))` evita rejeição por corpo não-JSON. Falta suporte a `AbortSignal` para cancelar requisições em voo ao clicar `stopLive()`.
- **Confronto com upstream:** Fetch Living Standard (`AbortController` / `credentials: 'omit'`).
- **Sugestão:** Aceitar `signal` opcional em `fetchJson(url, signal)` para abortar consultas pendentes ao parar o modo ao vivo.

### `stopLive()` (`root/www/starlink/index.html:L426-L434`) — Nota: B
- **O que faz e papel arquitetural:** Interrompe o loop de consulta contínua de 1 s e atualiza os botões `#btn-live` e `#btn-stop`.
- **Contrato / forma correta de chamar:** `stopLive() -> void`.
- **Chamadores reais e ordem:** `L437` (`startLive`), `L442` (`setTimeout` de 5 min), `L708` (`#btn-stop.onclick`), `L710` (`visibilitychange`), `L711` (`pagehide`).
- **Auditoria de engenharia:** Não cancela requisições `fetch` em voo nem incrementa contador de geração (`liveGen`), permitindo que um `queryAll(true)` anterior que termine após um novo `startLive()` agende um segundo timer paralelo (`L5B-P1-316`).
- **Confronto com upstream:** Web Timers / Fetch `AbortController`.
- **Sugestão:** Incrementar `liveGeneration++` e chamar `liveAbort?.abort()` dentro de `stopLive()`.

### `startLive()` (`root/www/starlink/index.html:L436-L444`) — Nota: B
- **O que faz e papel arquitetural:** Inicia o loop de alinhamento ao vivo (1 s) com limite automático de 5 minutos (`300000 ms`).
- **Contrato / forma correta de chamar:** `startLive() -> void`.
- **Chamadores reais e ordem:** `L707` (`#btn-live.onclick`).
- **Auditoria de engenharia:** Boa trava de segurança de 5 minutos (`liveStopTimer`), mas sujeita à duplicação de loops em `queryAll(true)` quando alternada rapidamente (`L5B-P1-316`).
- **Confronto com upstream:** Padrão de polling assíncrono em navegador.
- **Sugestão:** Passar `const gen = ++liveGeneration` para `queryAll(true, gen)`.

### `renderDishCardHtml()` (`root/www/starlink/index.html:L446-L493`) — Nota: C
- **O que faz e papel arquitetural:** Monta o HTML do card de telemetria e mostradores SVG de uma antena Starlink.
- **Contrato / forma correta de chamar:** `renderDishCardHtml(w: WanInfo) -> string`.
- **Chamadores reais e ordem:** `L509, L523` (`renderLayout`).
- **Auditoria de engenharia:**
  1. **`port` não sanitizado em `innerHTML` (`L448, L455`) — P1 (`L5B-P1-316`):** `const port = w.port || 9201;` é interpolado diretamente em `<span class="dish-port-tag">Porta ${port}</span>` sem `Number(w.port)` nem `esc()`.
  2. **Handler inline `onclick="window.setActiveRoute('${esc(w.name)}')"` (`L461`) — P1 (`L5B-P1-316`):** (a) Vulnerável a escape de string JS em atributo HTML se `w.name` contiver `'` ou `\`; (b) o botão `Usar no App Oficial (9200)` **sempre falha** porque o CGI bloqueia `action=set_active` (`ark-starlink-telemetry:L174-L176`)!
- **Confronto com upstream:** OWASP DOM XSS Prevention + contrato do próprio CGI `root/www/cgi-bin/ark-starlink-telemetry:L174-L176`.
- **Sugestão:** Coagir `const port = Number.isInteger(Number(w.port)) ? Number(w.port) : 9201;` e remover o botão de mutação `setActiveRoute` desta página somente leitura (exibindo apenas um badge informativo da rota ativa).

### `renderLayout()` (`root/www/starlink/index.html:L495-L525`) — Nota: C
- **O que faz e papel arquitetural:** Renderiza os links diretos de porta, abas de seleção (modo single) e grade de cards (`dual` ou `single`).
- **Contrato / forma correta de chamar:** `renderLayout() -> void`. Lê estado `wans`, `viewMode`, `singleSelectedWan`, `activeRouteWan`.
- **Chamadores reais e ordem:** `L647` (`setActiveRoute`), `L661` (`selectSingleWan`), `L683` (`init`), `L695` (`#mode-dual`), `L702` (`#mode-single`).
- **Auditoria de engenharia:**
  1. **DOM XSS sink em `#direct-links-list` (`L501-L504`) — P1 (`L5B-P1-316`):** `p = w.port || 9201` e `host` são interpolados em `<a href="http://${host}:${p}" ...>:${p}</a>` sem `Number()` nem `esc()`.
  2. **Links diretos quebrados por protocolo (`L503`) — P1 (`L5B-P1-316`):** Aponta `<a href="http://${host}:9201">` para a porta DNATada para **`192.168.100.1:9200` (gRPC HTTP/2 binário, não HTTP Web UI!)** — clicar no link sempre falha no navegador!
  3. **Handler inline `onclick="window.selectSingleWan('${esc(w.name)}')"` (`L515`) — P1 (`L5B-P1-316`):** Mesmo risco de entidade HTML decodificada dentro de JS em atributo; substituir por `data-wan` + `addEventListener`.
- **Confronto com upstream:** `starlink-grpc-tools` (`192.168.100.1:9200` é gRPC HTTP/2, não servidor HTTP HTML).
- **Sugestão:** Sanitizar `p` com `Number()`/`esc()`, usar DOM API (`createElement`/`textContent`) com `addEventListener`, e exibir as portas `host:9201` como texto informativo de endpoint gRPC (não como `<a href>`).

### `updateDishDials()` (`root/www/starlink/index.html:L527-L614`) — Nota: B
- **O que faz e papel arquitetural:** Atualiza os dois dials SVG (azimute e elevação), pill de alinhamento e as 6 métricas textuais de um card a partir do JSON retornado pela antena.
- **Contrato / forma correta de chamar:** `updateDishDials(wanName: string, d: TelemetryObj) -> void`.
- **Chamadores reais e ordem:** `L619` (`querySingle`).
- **Auditoria de engenharia:**
  1. **Análise XSS (Zero Falso Positivo):** Todas as 6 métricas (`obsEl`, `latEl`, `gpsEl`, `uptEl`, `lossEl`, `ethEl`), hints (`azHint`, `elHint`, `azVal`, `elVal`) e `pill` usam **`.textContent`** — **SEGURO contra XSS**! Nos dois `innerHTML` dos SVGs (`L545, L570`), todas as variáveis interpoladas (`az`, `azt`, `el`, `elt`) passam antes por `Number(...)` (`L528-L531`), restringindo a saída a números/`NaN`/`Infinity` (sem vetor XSS via dados da antena).
  2. **Falsificação de velocidade Ethernet (`L613`) — P1 (`L5B-P1-316`):** `d.eth_speed_mbps ? \`${d.eth_speed_mbps} Mbps\` : '1000 Mbps'` mostra **`1000 Mbps`** quando `eth_speed_mbps` é `0` (link caído) ou ausente! Deveria exibir `'—'`.
  3. **Sem guarda `Number.isFinite` (`L528-L531`) — P2 (`L5B-P2-326`):** Se o JSON contiver string não numérica, `NaN` quebra os SVGs (`rotate(NaN ...)`).
  4. **Módulo negativo em `turn` (`L534`)** e **`querySelector` sem `CSS.escape`** (`L543-L612`).
- **Confronto com upstream:** Campos `bore_azimuth_deg`, `desired_azimuth_deg`, `elevation_deg`, `desired_elevation_deg`, `fraction_obstructed`, `latency_ms`, `gps_sats`, `uptime`, `drop_rate`, `eth_speed_mbps` conferem com a `.rodata` de `root/usr/bin/starlink-dish` e `src/modules/starlink.js:L772-L782`.
- **Sugestão (`L5B-P1-316`, `L5B-P2-326`):** Trocar `'1000 Mbps'` por `'—'`, validar `Number.isFinite`, corrigir módulo negativo em `diff`/`turn` e usar `document.getElementById`:
  ```js
  // Antes (index.html:L409, L528-L534, L613)
  const diff = (a, b) => Math.abs(((a - b + 540) % 360) - 180);
  ...
  const az = Number(d.bore_azimuth_deg ?? 0);
  const turn = ((azt - az + 540) % 360) - 180;
  ...
  if (ethEl) ethEl.textContent = d.eth_speed_mbps ? `${d.eth_speed_mbps} Mbps` : '1000 Mbps';

  // Depois
  const mod = (n, m) => ((n % m) + m) % m;
  const diff = (a, b) => Math.abs(mod(a - b + 180, 360) - 180);
  const num = v => { const n = Number(v); return Number.isFinite(n) ? n : 0; };
  ...
  const az = num(d.bore_azimuth_deg), azt = num(d.desired_azimuth_deg);
  const turn = mod(azt - az + 180, 360) - 180;
  ...
  if (ethEl) ethEl.textContent = d.eth_speed_mbps > 0 ? `${num(d.eth_speed_mbps)} Mbps` : '—';
  ```
  Impacto: impede exibição falsa de `1000 Mbps` com link caído, elimina `NaN` em SVGs e corrige cálculo angular negativo.

### `querySingle()` (`root/www/starlink/index.html:L616-L629`) — Nota: A
- **O que faz e papel arquitetural:** Consulta `/cgi-bin/ark-starlink-telemetry?action=query&wan=<wan>` e atualiza os dials ou marca o card como `OFFLINE`.
- **Contrato / forma correta de chamar:** `async querySingle(wanName: string) -> Promise<void>`.
- **Chamadores reais e ordem:** `L636` (`queryAll`).
- **Auditoria de engenharia:** Usa `encodeURIComponent(wanName)` na URL e `.textContent` no tratamento de erro (`L624, L627`). Apenas herda o lookup `q(\`#pill-${wanName}\`)` sem `getElementById`.
- **Confronto com upstream:** `encodeURIComponent` conforme ECMAScript.

### `queryAll()` (`root/www/starlink/index.html:L631-L641`) — Nota: C
- **O que faz e papel arquitetural:** Dispara `querySingle()` em paralelo (`Promise.all`) para as WANs visíveis e agenda o próximo tick após 1 s se em modo live.
- **Contrato / forma correta de chamar:** `async queryAll(isLoop?: boolean) -> Promise<void>`.
- **Chamadores reais e ordem:** `L443` (`startLive`), `L639` (recursão `setTimeout`), `L648`, `L662`, `L684`, `L696`, `L703`, `L706`.
- **Auditoria de engenharia:** (1) **Corrida de timers duplicados (`L638-L640`) — P1 (`L5B-P1-316`):** Se `stopLive()` + `startLive()` ocorrer enquanto uma chamada `queryAll(true)` anterior está aguardando rede (até 7 s), ambas as chamadas veem `liveRunning === true` e agendam timers paralelos, multiplicando requisições ao roteador! (2) `L634`: se `wans` estiver vazio, `targets` vira `[undefined]`, disparando `?action=query&wan=undefined`. (3) Em modo `dual`, `Promise.all` dispara `ensure_client()` concorrente em Lite (`L5B-P0-303`).
- **Confronto com upstream:** Padrão de polling assíncrono com token de geração.
- **Sugestão:** Filtrar `targets = targets.filter(Boolean)` e verificar `gen === liveGeneration` antes de agendar `setTimeout`.

### `window.setActiveRoute` (`root/www/starlink/index.html:L643-L657`) — Nota: D
- **O que faz e papel arquitetural:** Tenta alterar a rota Starlink ativa via `?action=set_active&wan=...` e exibe banner de erro em caso de falha.
- **Contrato / forma correta de chamar:** `async window.setActiveRoute(wanName: string)`.
- **Chamadores reais e ordem:** `L461` (`onclick` em `renderDishCardHtml`).
- **Auditoria de engenharia:** **Funcionalidade permanentemente quebrada + bug de seletor DOM (`L645, L654`) — P1 (`L5B-P1-316`):** (1) O backend (`ark-starlink-telemetry:L174-L176`) **sempre rejeita** `action=set_active` pois o endpoint é somente leitura — o botão existe só para gerar erro na tela do usuário! (2) Em `L654`, `q('.container') || document.body` falha em encontrar `.container` (inexistente no HTML; a classe real é `.wrap`), inserindo o banner fora do layout principal. Positivo: usa `.textContent` (`L653`, sem XSS).
- **Confronto com upstream:** Contrato direto com `root/www/cgi-bin/ark-starlink-telemetry:L174-L176`.
- **Sugestão (`L5B-P1-316`):** Remover `window.setActiveRoute` (e o botão mutante `onclick` em `renderDishCardHtml`), exibindo apenas status da rota na página pública somente leitura:
  ```js
  // Antes (index.html:L643-L657)
  window.setActiveRoute = async function(wanName) {
    const res = await fetchJson(`${api}?action=set_active&wan=${encodeURIComponent(wanName)}`);
    ...
    const host = q('.container') || document.body;
  };

  // Depois
  // Remover o botao mutante da pagina publica somente leitura; troca de rota ocorre exclusivamente via RPC autenticado no LuCI.
  // Para erros globais em init()/querySingle(), ancorar em q('.wrap') || document.body.
  ```
  Impacto: elimina botão que sempre falha com HTTP 403 e corrige o seletor `.container` inexistente.

### `window.selectSingleWan` (`root/www/starlink/index.html:L659-L663`) — Nota: B
- **O que faz e papel arquitetural:** Seleciona a antena exibida no modo individual, re-renderiza e consulta telemetria.
- **Contrato / forma correta de chamar:** `window.selectSingleWan(wanName: string)`.
- **Chamadores reais e ordem:** `L515` (`onclick` em `renderLayout`).
- **Auditoria de engenharia:** Funcional, mas exposta no objeto global `window` apenas pelo `onclick` inline; deveria ser callback interno de `addEventListener`.
- **Confronto com upstream:** DOM Events Living Standard.

### `init()` (`root/www/starlink/index.html:L665-L689`) — Nota: A
- **O que faz e papel arquitetural:** Busca `?action=list`, escolhe modo `dual`/`single`, oculta mensagem de carregamento e inicia primeira consulta.
- **Contrato / forma correta de chamar:** `async init() -> Promise<void>`.
- **Chamadores reais e ordem:** `L713` (ao fim da IIFE).
- **Auditoria de engenharia:** Correto; trata erro com `.textContent` (`L686`, sem XSS) e esconde `#mode-selector` quando há `< 2` WANs (`L675`). Pequena inconsistência: se `wans.length < 2`, `viewMode='single'`, mas `#mode-dual` mantém classe `active` no HTML inicial (`L372`, irrelevante pois `#mode-selector` está oculto).
- **Confronto com upstream:** Fetch API + optional chaining (`?.`, suportado em navegadores modernos ≥2020).

### `q('#mode-dual').onclick` (`root/www/starlink/index.html:L691-L697`) — Nota: A
- **O que faz e papel arquitetural:** Alterna visualização para modo duplo simultâneo, re-renderiza e dispara `queryAll(false)`.
- **Contrato / forma correta de chamar:** Event handler de clique sem argumentos.
- **Chamadores reais e ordem:** Clique do usuário no botão `#mode-dual` (`L372`).
- **Auditoria de engenharia:** Correto; porém se o modo live estiver rodando, `queryAll(false)` dispara uma consulta extra em paralelo à do loop live.
- **Confronto com upstream:** DOM `GlobalEventHandlers.onclick`.

### `q('#mode-single').onclick` (`root/www/starlink/index.html:L698-L704`) — Nota: A
- **O que faz e papel arquitetural:** Alterna visualização para antena individual, re-renderiza e consulta a antena selecionada.
- **Contrato / forma correta de chamar:** Event handler de clique sem argumentos.
- **Chamadores reais e ordem:** Clique do usuário no botão `#mode-single` (`L373`).
- **Auditoria de engenharia:** Correto (mesma observação menor sobre consulta concorrente se `liveRunning === true`).
- **Confronto com upstream:** DOM `GlobalEventHandlers.onclick`.

### `q('#btn-refresh').onclick` (`root/www/starlink/index.html:L706`) — Nota: A
- **O que faz e papel arquitetural:** Dispara consulta manual pontual `queryAll(false)`.
- **Contrato / forma correta de chamar:** Event handler de clique.
- **Chamadores reais e ordem:** Clique em `#btn-refresh` (`L376`).
- **Auditoria de engenharia:** Não desabilita o botão durante a consulta em andamento (cliques repetidos empilham `fetch` simultâneos contra o CGI).
- **Confronto com upstream:** DOM Events.
- **Sugestão:** Desabilitar `#btn-refresh` até a Promise de `queryAll(false)` finalizar.

### `visibilitychange` listener (`root/www/starlink/index.html:L710`) — Nota: S
- **O que faz e papel arquitetural:** Interrompe automaticamente o polling ao vivo (`stopLive()`) quando a aba fica em segundo plano, poupando CPU/rede do roteador.
- **Contrato / forma correta de chamar:** Callback de `document.addEventListener('visibilitychange', ...)`.
- **Chamadores reais e ordem:** Browser ao ocultar/trocar aba (complementado por `window.addEventListener('pagehide', stopLive)` em `L711`).
- **Auditoria de engenharia:** Excelente prática para economizar recursos do roteador embarcado.
- **Confronto com upstream:** W3C Page Visibility API (`document.hidden`).

---

## 10. `root/etc/init.d/starlink-telemetry`

`Funções encontradas: 4 | Funções auditadas: 4/4`

**Cabeçalho (`L1-L8`):** `#!/bin/sh /etc/rc.common`, `USE_PROCD=1`, `START=96`, `STOP=04`, `CONF="starlink_telemetry"`. Correto para serviço de usuário pós-rede.

### `start_service()` (`root/etc/init.d/starlink-telemetry:L10-L28`) — Nota: B
- **O que faz e papel arquitetural:** Carrega UCI `starlink_telemetry` e registra a instância `starlink_telemetry` do daemon `/usr/sbin/starlink-telemetry-daemon run` no `procd` com respawn automático.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` (`rc_procd start_service`). Lê UCI `starlink_telemetry.global.enabled`.
- **Chamadores reais e ordem:** `/etc/init.d/starlink-telemetry start|restart|reload` (chamado em boot, `starlink.sh:L249, L375`, `procd` trigger).
- **Auditoria de engenharia:**
  - **Correto:** Checa `[ "$enabled" -eq 1 ] || return 0` **antes** de `procd_open_instance`, evitando respawn infinito quando desativado; `procd_set_param respawn 3600 5 5` usa sintaxe e valores canônicos (`threshold=3600s`, `timeout=5s`, `retry=5`).
  - **Defeitos (`L5B-P1-321`):** (1) Falta `procd_set_param term_timeout 15` — o timeout padrão de encerramento do `procd` é 5 s; como `on_exit()` executa `gzip` na flash (e eventualmente e-mail pré-purge), o `procd` pode matar o daemon com `SIGKILL` no meio da escrita em `/overlay`, deixando `.tmp` órfão e perdendo o buffer! (2) Falta `procd_set_param file /etc/config/starlink_telemetry` (permite ao `procd` detectar mudanças de config de forma nativa).
- **Confronto com upstream:**
  - OpenWrt `openwrt-24.10` `package/system/procd/files/procd.sh:L12-L26, L244-L263` (`respawn`, `file`, `term_timeout`): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh
  - OpenWrt Docs `procd-init-scripts`: https://openwrt.org/docs/guide-developer/procd-init-scripts
- **Sugestão (`L5B-P1-321`):** Adicionar `procd_set_param term_timeout 15` e `procd_set_param file /etc/config/starlink_telemetry` antes de `procd_close_instance`:
  ```sh
  # Antes (init.d/starlink-telemetry:L18-L23)
  procd_open_instance "starlink_telemetry"
  procd_set_param command /usr/sbin/starlink-telemetry-daemon run
  procd_set_param respawn 3600 5 5
  procd_set_param stdout 1
  procd_set_param stderr 1
  procd_close_instance

  # Depois
  procd_open_instance "starlink_telemetry"
  procd_set_param command /usr/sbin/starlink-telemetry-daemon run
  procd_set_param respawn 3600 5 5
  procd_set_param term_timeout 15
  procd_set_param file /etc/config/starlink_telemetry
  procd_set_param stdout 1
  procd_set_param stderr 1
  procd_close_instance
  ```
  Impacto: evita `SIGKILL` prematuro do `procd` (5 s) durante `gzip`/escrita em flash no `on_exit()` e permite reload gerenciado pelo `procd`.

### `stop_service()` (`root/etc/init.d/starlink-telemetry:L30-L35`) — Nota: D
- **O que faz e papel arquitetural:** Tenta forçar flush da RAM para a flash ao parar o serviço.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` dentro de `stop()`.
- **Chamadores reais e ordem:** `/etc/init.d/starlink-telemetry stop|restart|reload` (`starlink.sh:L249, L251, L375, L377`; `Makefile:L184` `prerm`; `common.sh:L1606`; shutdown `K04`).
- **Auditoria de engenharia:** **CORRIDA DESTRUTIVA DE PERDA DE DADOS — P0 (`L5B-P0-302`):** No OpenWrt (`rc.common:L156-L164`), `stop()` executa **`stop_service` ANTES de `procd_kill`**! Logo, `stop_service()` roda `/usr/sbin/starlink-telemetry-daemon flush` enquanto o daemon ainda está vivo e gravando em `$active_csv`. O flush compacta a hora corrente e apaga `$active_csv`; o daemon cria um novo `$active_csv` com 1–2 amostras no intervalo; imediatamente depois `procd_kill` envia `SIGTERM`, disparando `on_exit()` -> segundo `flush_ram_to_flash ""`, que **sobrescreve `${FLASH_DIR}/${YYYYMMDD_HH}.csv.gz` com 1 linha**, destruindo toda a hora de dados!
- **Confronto com upstream:** OpenWrt `openwrt-24.10` `package/base-files/files/etc/rc.common:L156-L164` (`stop_service` roda antes de `procd_kill`; o hook pós-término é **`service_stopped()`**): https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common
- **Sugestão:** Remover o `flush` de `stop_service()` (deixando o `SIGTERM` -> `on_exit()` do daemon executar o flush sob `term_timeout 15`), e opcionalmente usar `service_stopped()` apenas se ainda restarem arquivos em `/tmp/starlink_telemetry/active_*.csv`:
  - Antes (`L30-L35`):
    ```sh
    stop_service() {
    	logger -t "starlink-telemetry" "Parando serviço de telemetria e sincronizando buffer para flash..."
    	if [ -x /usr/sbin/starlink-telemetry-daemon ]; then
    		/usr/sbin/starlink-telemetry-daemon flush 2>/dev/null || true
    	fi
    }
    ```
  - Depois:
    ```sh
    service_stopped() {
    	# Executa somente APÓS procd_kill encerrar o daemon (rc.common:L160)
    	if [ -x /usr/sbin/starlink-telemetry-daemon ] && ls /tmp/starlink_telemetry/active_*.csv >/dev/null 2>&1; then
    		/usr/sbin/starlink-telemetry-daemon flush 2>/dev/null || true
    	fi
    }
    ```
  - Impacto: elimina sobrescrita destrutiva da hora atual e dupla escrita na flash em todo stop/restart/shutdown.

### `service_triggers()` (`root/etc/init.d/starlink-telemetry:L37-L39`) — Nota: A
- **O que faz e papel arquitetural:** Registra gatilho no `procd` para recarregar o serviço quando `/etc/config/starlink_telemetry` for commitado.
- **Contrato / forma correta de chamar:** Invocado por `_procd_close_service` (`procd.sh:L102`).
- **Chamadores reais e ordem:** `procd` no `start_service()` e em `uci commit starlink_telemetry`.
- **Auditoria de engenharia:** Sintaxe canônica (`procd_add_reload_trigger "$CONF"`). Contudo, `starlink.sh:L369-L375` chama `uci commit starlink_telemetry` **e** `/etc/init.d/starlink-telemetry restart` manualmente, causando dois restarts consecutivos em ~1 s (`PROCD_RELOAD_DELAY=1000`, `L5B-P1-321`).
- **Confronto com upstream:** `procd.sh:L45, L102` (`PROCD_RELOAD_DELAY=1000`).
- **Sugestão:** Em `starlink.sh:L374-L378`, confiar em `reload` (ou remover `reload_service` manual usando `procd_set_param file`) para evitar reinício duplicado.

### `reload_service()` (`root/etc/init.d/starlink-telemetry:L41-L44`) — Nota: B
- **O que faz e papel arquitetural:** Implementa `reload` executando `stop` seguido de `start`.
- **Contrato / forma correta de chamar:** Invocado por `/etc/rc.common` dentro de `reload()` (que já adquiriu `procd_lock`).
- **Chamadores reais e ordem:** `/etc/init.d/starlink-telemetry reload` e gatilho `procd_add_reload_trigger` (`L38`).
- **Auditoria de engenharia:** `stop; start` funciona (porque `procd_lock` em `procd.sh:L52` testa `flock -n 1000` sem travar o próprio processo), porém dispara `stop_service()` a cada `uci commit starlink_telemetry` (acionando `L5B-P0-302`!) mesmo quando só opções de e-mail mudaram.
- **Confronto com upstream:** `openwrt-24.10` `rc.common:L166-L173` e `procd.sh:L48-L60`.
- **Sugestão:** Se `procd_set_param file /etc/config/starlink_telemetry` for adicionado em `start_service()`, remover `reload_service()` para que `reload` chame apenas `start` (reinício atômico gerenciado pelo `procd`, sem flush concorrente).

---

## Achados

Resumo quantitativo: **10 P0 | 11 P1 | 5 P2** (**26 achados**).

| ID | Sev | Arquivo:linhas | Resumo | Referência |
|---|---|---|---|---|
| `L5B-P0-301` | **P0** | `root/usr/sbin/starlink-telemetry-daemon:L68-L76` | `probe_starlink_grpc()` consulta campos JSON inexistentes (`pop_ping_latency_ms`, `pop_ping_drop_rate`, `fraction_obstruction`) contra o schema real de `starlink-dish` (`latency_ms`, `drop_rate`, `fraction_obstructed`), gravando permanentemente valores falsos de fallback (`25.0 ms` / `0.00%` / `0.00%`). | `.rodata` de `root/usr/bin/starlink-dish` + `sparky8512/starlink-grpc-tools` (`starlink_grpc.py:L72,L965`) |
| `L5B-P0-302` | **P0** | `root/etc/init.d/starlink-telemetry:L30-L35`; `root/usr/sbin/starlink-telemetry-daemon:L158-L216,L441` | Corrida destrutiva com perda de dados: `rc.common` executa `stop_service()` (`flush`) **antes** de `procd_kill` (`SIGTERM` -> `on_exit()` -> 2º `flush`), e `flush_ram_to_flash()` sobrescreve `${hour}.csv.gz` sem merge nem lock, destruindo até 59 min de telemetria a cada `stop`/`restart`/flush manual. | `openwrt/openwrt` (`openwrt-24.10`) `package/base-files/files/etc/rc.common:L156-L164` |
| `L5B-P0-303` | **P0** | `root/usr/libexec/ark-starlink-telemetry:L41-L44,L56-L75,L110,L145-L146` | Quebra total de lock: `release_lock()` faz `rmdir` sem remover `pid` (`ENOTEMPTY` sempre); `acquire_lock()` limpa lock obsoleto e dá `break` **sem recriar o diretório**, rodando chamadas pares sem lock e corrompendo downloads paralelos em `/tmp/starlink-dish.new` no modo Dual-Starlink. | Linux/POSIX `rmdir(2)` (`ENOTEMPTY`): `https://man7.org/linux/man-pages/man2/rmdir.2.html` |
| `L5B-P0-304` | **P0** | `root/www/cgi-bin/ark-mesh-export:L129-L144` (chamador `root/usr/lib/ark/modules/wifi.sh:L2048-L2062`) | Pareamento Mesh quebrado sob `uhttpd`: `uhttpd` tem whitelist fixa de 16 headers e descarta `X-Ark-Mesh-Token` (`HTTP_X_ARK_MESH_TOKEN` nunca chega ao CGI); além disso `wifi.sh:L2048` usa `uclient-fetch -H` (flag inexistente). | `openwrt/uhttpd` (`master`) `proc.c:L25-L76,L170-L177`, `cgi.c:L51-L59`; `openwrt/uclient` (`master`) `uclient-fetch.c:L656-L698` |
| `L5B-P0-305` | **P0** | `root/www/cgi-bin/ark-mesh-export:L16,L59,L87,L174-L178`; `root/www/cgi-bin/ark-starlink-telemetry:L26,L66,L90-L136` | Bypass de isolamento WAN/Guest via IPv6 `fe80:*`/`fd*` (`uhttpd` `inet_ntop` sem scope ID + fallback `fe80:*\|fd*` sem validar interface/prefixo), colisão de IPv6 `10::1` com `/8` IPv4 em `ipnum()` de `ark-starlink-telemetry`, e exposição **sem autenticação** de `/tmp/dhcp.leases` (`ark-mesh-export?action=leases`). | `openwrt/uhttpd` `proc.c:L166`; Linux `v6.12` `net/ipv6/route.c:L6025-L6130`; RFC 4007 §6 |
| `L5B-P0-306` | **P0** | `root/usr/sbin/starlink-telemetry-mailer:L41-L44,L241-L246` | Desativação silenciosa de verificação TLS transmitindo credenciais: `send_via_resend()` cai para `uclient-fetch --no-check-certificate` enviando `Authorization: Bearer $api_key`, e `ensure_msmtprc()` cai para `tls_certcheck off` enviando `smtp_user`/`smtp_pass` se `ca-certificates.crt` não existir. | `marlam.de/msmtp/msmtp.html` (`tls_certcheck`); `msmtp/src/conf.c:L858-L866` |
| `L5B-P0-307` | **P0** | `root/etc/nginx/conf.d/ark-starlink.locations:L1-L6`; `root/www/cgi-bin/ark-mesh-export` | Falta bloco `location` Nginx para `/cgi-bin/ark-mesh-export`: com `root /www;` do template OpenWrt, sob `luci-nginx` o script não executa e é servido como arquivo estático (vazando o código-fonte e quebrando pareamento/leases Mesh). | `openwrt/packages` (`openwrt-24.10`) `net/nginx-util/files/uci.conf.template:L31`, `net/nginx/files-luci-support/luci.locations` |
| `L5B-P0-308` | **P0** | `root/usr/lib/ark/modules/starlink.sh:L242,L263,L278-L305` (e `root/usr/lib/ark/modules/ezsetup.sh:L2100-L2139`) | `resend_api_key` e `smtp_pass` devolvidos em texto plano via RPC (`starlink-telemetry-config-get` e `features`) e salvos em `/tmp/ark-features.cache` com modo `0644` (legível por todos usuários locais); `/etc/config/starlink_telemetry` também nasce `0644` no pacote/Makefile. | `openwrt/uci` (`master`) `file.c:L822` (preserva `0644` no commit) |
| `L5B-P0-309` | **P0** | `root/usr/lib/ark/modules/starlink.sh:L99-L103,L126-L144` | Colisão de `fwmark` (`0x13ed..0x13f0` sobrepõe `mwan3` `mmx_mask '0x3F00'`), exposição da API gRPC read-write (`192.168.100.1:9200`, aceita `reboot`/`stow`/`heater`) via `iifname "br-*"` (inclui `br-guest`), `br-lan.route_localnet=1` desnecessário, e ausência total de suporte `fw3` (OpenWrt 19.07–21.02). | `openwrt/packages` (`openwrt-24.10`) `net/mwan3/files/etc/config/mwan3:L5`; Linux `v6.12` `Documentation/networking/ip-sysctl.rst:L1738` |
| `L5B-P0-310` | **P0** | `root/usr/sbin/starlink-telemetry-mailer:L175-L204,L453-L465` | Anexo MIME base64 SMTP emitido em **linha única >1 MB** sem quebra a 76 caracteres (viola RFC 5322 §2.1.1 / RFC 2045 §6.8 -> rejeição por servidores SMTP) e dependência não verificada de `ucode` (quebra total de Resend e anexos SMTP em OpenWrt 19.07–21.02). | RFC 5322 §2.1.1; RFC 2045 §6.8; `jow-/ucode` (`master`) `lib.c:L5191` |
| `L5B-P1-311` | **P1** | `root/usr/sbin/starlink-telemetry-daemon:L25-L32,L265-L395` | Tempestade de forks (~25–55 forks/s com `poll_interval=1`, `ubus` duplicado, `uci`, `date`×3, `awk`×2–6, `ping` síncrono bloqueando até 4–5 s/tick e binário Rust `starlink-dish`) e ciclo `flush_ticks` de 15 min no-op que contradiz a UI. | OpenWrt `netifd` `ubus` / BusyBox `ash` |
| `L5B-P1-312` | **P1** | `root/usr/sbin/starlink-telemetry-mailer:L54-L74,L255,L476-L486` | Sobrescrita destrutiva e flash wear de `/etc/msmtprc` a cada envio SMTP (em vez de `-C /tmp/...` efêmero), `tls_starttls` errado para portas `25`/`2525`, `/tmp/msmtp_err` fixo sem limpeza em erro, falta `mkdir -p "$FLASH_DIR"` antes de `$LAST_EPOCH_FILE`, e `send-test` reseta timer do relatório diário. | `marlam.de/msmtp/msmtp.html`; `msmtp/src/conf.c:L1033-L1054`; RFC 8314 §3.3 |
| `L5B-P1-313` | **P1** | `root/usr/sbin/starlink-telemetry-mailer:L212,L236,L242` | Chave `Authorization: Bearer $api_key` exposta na linha de comando de `curl`/`uclient-fetch`, visível em `/proc/<pid>/cmdline` para processos locais e RPC `system-processes`. | `curl(1)` `-K`/`--config` |
| `L5B-P1-314` | **P1** | `root/www/cgi-bin/ark-starlink-telemetry:L140-L173` | Ausência de validação de `HTTP_HOST` (DNS rebinding via LAN para IP RFC1918 não bloqueado por `uhttpd` `rfc1918_filter`), ausência de rate limit em endpoint público que dispara `starlink-dish`, mutação de estado em `GET ?action=list`, interpolação JSON crua de `$output` (`L167`) e `/tmp/ark-starlink-public.$$.err` sem `trap`. | `openwrt/uhttpd` (`master`) `client.c:L297-L309` |
| `L5B-P1-315` | **P1** | `root/www/cgi-bin/ark-mesh-export:L109,L136-L166,L264` | Token aceito em `QUERY_STRING` (vaza no syslog `uwsgi-luci-cgi_io`, sofre globbing em `for kv in $(...)`), token temporário reutilizável com bug `0 -le 0` se `date` falhar, `cluster_token` estático em config `0644`, `HTTP_HOST` vazio permitido, falta `REQUEST_METHOD`/`nosniff`/`Referrer-Policy`, e `l_ts` não validado em `leases_json`. | `openwrt/packages` (`openwrt-24.10`) `net/uwsgi/files-luci-support/luci-cgi_io.ini:L23` |
| `L5B-P1-316` | **P1** | `root/www/starlink/index.html:L448-L463,L501-L518,L613,L631-L657` | `w.port` não sanitizado em `innerHTML`, `onclick="...('${esc(w.name)}')"` inseguro por decodificação HTML/barra invertida, botão `setActiveRoute` sempre quebrado (CGI bloqueia `set_active` + seletor `.container` inexistente), links `http://host:9201` apontando browser para porta gRPC HTTP/2, `eth_speed_mbps` falsificado como `1000 Mbps`, e corrida de timers duplicados em `queryAll(true)`. | `root/www/cgi-bin/ark-starlink-telemetry:L174-L176`; `sparky8512/starlink-grpc-tools` (`192.168.100.1:9200` gRPC) |
| `L5B-P1-317` | **P1** | `root/usr/bin/starlink-dish`; `Makefile:L47,L98` | Binário ELF `aarch64` de 1,44 MB instalado dentro de pacote `PKGARCH:=all` (`luci-app-ark-router-full`), sem código-fonte `src/main.rs`/`Cargo.lock` nem atribuição de licenças MIT de terceiros, e embutindo subcomandos mutantes (`reboot`, `set-heater-*`) não usados. | `openwrt/openwrt` (`openwrt-24.10`) `include/package-pack.mk:L102,L196`; `andywwright/starlink-grpc-client` (`Cargo.toml`, MIT) |
| `L5B-P1-318` | **P1** | `root/usr/lib/ark/modules/starlink.sh:L44-L58,L153-L165,L314-L409` | Falta `ark_mutation.lock`; flash wear em `/etc/ark/*` + `firewall.ark_starlink.reload='1'` UNSUPPORTED no `fw4`; delta UCI sujo em validação parcial; `send-test` com falso positivo via `grep -q "sucesso"` (casa com `email_to`!) + JSON injection em `$id` + escrita não-atômica em `.status`; rotas `192.168.100.1` e `table 5101+` perdidas no reboot/ifup. | `openwrt/firewall4` (`master`) `root/usr/share/ucode/fw4.uc:L3500-L3513` |
| `L5B-P1-319` | **P1** | `root/usr/libexec/ark-starlink-telemetry:L27-L39,L77-L128,L151`; `starlink.sh:L62-L90` | Prefere `/tmp/starlink-dish` sem reverificar SHA-256 antes de `/usr/bin/starlink-dish` (SquashFS); `ARK_TLS_STRICT=1` invertido pula gate pré-download; `grep -q "lookup 510"` ignora `wan2` (5102) se `wan` (5101) existir; `wan_to_port`/`starlink_wan_port`/`starlink_wan_table` quebram em aritmética octal (`wan08`) ou sufixo não-numérico. | POSIX Shell Arithmetic Expansion (IEEE Std 1003.1) |
| `L5B-P1-320` | **P1** | `root/usr/sbin/starlink-telemetry-daemon:L158-L216,L255,L377-L386,L400-L436` | Purge apaga histórico mesmo se `send-daily` falhar (e bloqueia loop de 1 s síncrono por 20 s), purge por `mtime` sensível a drift NTP, `df -k /overlay` ineficaz sem `/overlay` (x86/ext4), divisão por zero se `poll_sec=0`, escrita não-atômica de `/tmp/starlink_telemetry_live.json` sem `json_escape` quebrando `daemon_status()`, e dupla invocação de `on_exit()` no trap `EXIT`. | POSIX `df -Pk`, `trap` BusyBox `ash` |
| `L5B-P1-321` | **P1** | `root/etc/init.d/starlink-telemetry:L20-L44`; `starlink.sh:L369-L375` | Falta `procd_set_param term_timeout 15` (default 5 s pode dar `SIGKILL` durante `gzip`/flash write em `on_exit()`), falta `procd_set_param file`, e duplo restart consecutivo entre `procd_add_reload_trigger` e `/etc/init.d/starlink-telemetry restart`. | `openwrt/openwrt` (`openwrt-24.10`) `package/system/procd/files/procd.sh:L12-L45,L244-L263` |
| `L5B-P2-322` | **P2** | `root/usr/lib/ark/modules/starlink.sh:L8,L14-L16,L40-L41,L195,L199,L206-L426`; `root/etc/config/starlink_telemetry` | Falta `local` em `label` e em 26 variáveis de `handle_starlink()`, `exit` em função de biblioteca, `ARK_LIB_DIR` sem `:-`, `gateway=192.168.1.1 -> likely_starlink=true` (falso positivo genérico), `starlink_cgnat_ipv4` sem checar octetos 3–4, `config-get` sem validar numéricos JSON, e opções mortas `send_daily`/`send_hour`/`ram_dir`/`flash_dir`. | RFC 6598 §7; governança POSIX `10-spec-driven-governance.md` |
| `L5B-P2-323` | **P2** | `root/usr/sbin/starlink-telemetry-daemon:L44,L57,L117,L139,L192`; `ark-starlink-telemetry:L77-L94`; `mailer:L217-L233` | `probe_wan_ping` falha com `iputils-ping` (`1 received` vs `1 packets received`), `$port` não usado em `probe_starlink_grpc`, `last_send` sem sanitização numérica, `SC2012` (`ls`), e duplicação de `_ark_tls_verify_ready` em vez de reutilizar `common.sh`. | BusyBox `networking/ping.c:L492` |
| `L5B-P2-324` | **P2** | `root/usr/sbin/starlink-telemetry-mailer:L91-L92,L116,L149-L150,L327,L357,L418-L419,L499` | Relatório com 0 amostras exibe `1 amostras` e `100.00%`; anexo gzip vazio (20 B) enviado se sem dados; `$hostname`/`$model` sem escape HTML; `SC2086` (`$gz_files`/`$ram_files`); `SC2155`; sem `trap` de limpeza de temporários; `hours_float` assume 1 Hz; `check_and_send` sem lock nem sanitização de `last_epoch`. | POSIX `sh` / `shellcheck` |
| `L5B-P2-325` | **P2** | `root/usr/libexec/ark-starlink-telemetry:L10,L48,L174`; `root/www/cgi-bin/ark-mesh-export:L202-L273`; `root/www/cgi-bin/ark-starlink-telemetry:L8-L138`; `ark-starlink.locations`; `index.html` | `DISH_IP` não usado, falta `local` em funções auxiliares, `pkill -P` não portável em BusyBox antigo, 15 `SC2086` em `uci get` + `wireless.extra_mesh_r1` hardcoded no `ark-mesh-export`, `reply_error` sem `Referrer-Policy`, e permissões locais `0700` no working tree para `ark-starlink.locations` e `index.html` (`100644` no Git). | `shellcheck -s sh`; `git ls-files -s` |
| `L5B-P2-326` | **P2** | `root/www/starlink/index.html:L409,L534,L543-L612` | Módulo `%` negativo em JS (`diff`/`turn`), ausência de `Number.isFinite()` nos ângulos SVG, `querySelector` sem `CSS.escape`/`getElementById`, ausência de `<meta Content-Security-Policy>`, e falta de testes de integração contra `uhttpd` real e schema JSON real de `starlink-dish`. | ECMAScript `Remainder` / WHATWG DOM |

---

## Referências consultadas

Todas as URLs abaixo foram efetivamente abertas e verificadas durante esta auditoria:

1. **OpenWrt uHTTPd (documentação oficial):** `https://openwrt.org/docs/guide-user/services/webserver/uhttpd`
2. **OpenWrt uHTTPd — `client.c` (`rfc1918_filter_check`, `master`):** `https://raw.githubusercontent.com/openwrt/uhttpd/master/client.c`
3. **OpenWrt uHTTPd — `proc.c` (`hdr_policy`, `proc_header_env`, `uh_get_process_vars`, `inet_ntop`, `master`):** `https://raw.githubusercontent.com/openwrt/uhttpd/master/proc.c`
4. **OpenWrt uHTTPd — `cgi.c` (`clearenv`, `cgi_main`, `master`):** `https://raw.githubusercontent.com/openwrt/uhttpd/master/cgi.c`
5. **OpenWrt uHTTPd — `utils.c` (`uh_addr_rfc1918`, `master`):** `https://raw.githubusercontent.com/openwrt/uhttpd/master/utils.c`
6. **OpenWrt uHTTPd — `listen.c` (`IPV6_V6ONLY`, `master`):** `https://raw.githubusercontent.com/openwrt/uhttpd/master/listen.c`
7. **OpenWrt `uclient` — `uclient-fetch.c` (`longopts`, `getopt_long`, `master`):** `https://raw.githubusercontent.com/openwrt/uclient/master/uclient-fetch.c`
8. **OpenWrt `procd` (documentação oficial):** `https://openwrt.org/docs/guide-developer/procd-init-scripts`
9. **OpenWrt `procd.sh` (`openwrt-24.10`, `package/system/procd/files/procd.sh`):** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/system/procd/files/procd.sh`
10. **OpenWrt `rc.common` (`openwrt-24.10`, `package/base-files/files/etc/rc.common`):** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/package/base-files/files/etc/rc.common`
11. **OpenWrt `package-pack.mk` (`openwrt-24.10`, `include/package-pack.mk`, `PKGARCH`):** `https://raw.githubusercontent.com/openwrt/openwrt/openwrt-24.10/include/package-pack.mk`
12. **OpenWrt `uci` — `file.c` (`uci_commit` preservação de permissões, `master`):** `https://raw.githubusercontent.com/openwrt/uci/master/file.c`
13. **OpenWrt `firewall4` — `fw4.uc` (`parse_include`, `fw4_compatible`, `reload` UNSUPPORTED, `master`):** `https://raw.githubusercontent.com/openwrt/firewall4/master/root/usr/share/ucode/fw4.uc`
14. **OpenWrt `mwan3` (`openwrt-24.10`, `net/mwan3/files/etc/config/mwan3`, `mmx_mask '0x3F00'`):** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/mwan3/files/etc/config/mwan3`
15. **OpenWrt `nginx` / `luci-nginx` — `luci.locations` (`openwrt-24.10`, `net/nginx/files-luci-support/luci.locations`):** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nginx/files-luci-support/luci.locations`
16. **OpenWrt `nginx-util` — `uci.conf.template` (`openwrt-24.10`, `net/nginx-util/files/uci.conf.template`):** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/nginx-util/files/uci.conf.template`
17. **OpenWrt `uwsgi` — `luci-cgi_io.ini` (`openwrt-24.10`, `net/uwsgi/files-luci-support/luci-cgi_io.ini`):** `https://raw.githubusercontent.com/openwrt/packages/openwrt-24.10/net/uwsgi/files-luci-support/luci-cgi_io.ini`
18. **OpenWrt `luci-nginx` `Makefile` (`openwrt-24.10`, `collections/luci-nginx/Makefile`):** `https://raw.githubusercontent.com/openwrt/luci/openwrt-24.10/collections/luci-nginx/Makefile`
19. **uWSGI CGI plugin (`master`, `plugins/cgi/cgi_plugin.c`, `cgi-safe`):** `https://raw.githubusercontent.com/unbit/uwsgi/master/plugins/cgi/cgi_plugin.c`
20. **Linux Kernel `v6.12` — `Documentation/networking/ip-sysctl.rst` (`route_localnet`):** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/Documentation/networking/ip-sysctl.rst?h=v6.12`
21. **Linux Kernel `v6.12` — `net/ipv6/route.c` (`inet6_rtm_getroute`, link-local sem `oif`):** `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/net/ipv6/route.c?h=v6.12`
22. **BusyBox (`master`) — `networking/ping.c` (`"%lu packets received, "`):** `https://raw.githubusercontent.com/mirror/busybox/master/networking/ping.c`
23. **BusyBox (`master`) — `coreutils/date.c` (`OPT_RFC2822`, `OPT_ISO8601`):** `https://raw.githubusercontent.com/mirror/busybox/master/coreutils/date.c`
24. **ucode (`master`) — `lib.c` (`uc_b64enc`):** `https://raw.githubusercontent.com/jow-/ucode/master/lib.c`
25. **`msmtp` manual oficial (`tls_starttls`, `tls_certcheck`, `tls_trust_file`, `passwordeval`):** `https://marlam.de/msmtp/msmtp.html`
26. **`msmtp` código-fonte (`master`, `src/conf.c` e `src/msmtp.c`):** `https://raw.githubusercontent.com/marlam/msmtp-mirror/master/src/conf.c` e `https://raw.githubusercontent.com/marlam/msmtp-mirror/master/src/msmtp.c`
27. **Resend Send Email API (documentação oficial):** `https://resend.com/docs/api-reference/emails/send-email`
28. **`starlink-grpc-tools` (`main`, `starlink_grpc.py`):** `https://raw.githubusercontent.com/sparky8512/starlink-grpc-tools/main/starlink_grpc.py`
29. **`starlink-grpc-client` crate Rust (`main`, `Cargo.toml`, licença MIT):** `https://raw.githubusercontent.com/andywwright/starlink-grpc-client/main/Cargo.toml`
30. **RFCs citadas (IETF):** RFC 4007 (`https://www.rfc-editor.org/rfc/rfc4007`), RFC 4193 (`https://www.rfc-editor.org/rfc/rfc4193`), RFC 5322 (`https://www.rfc-editor.org/rfc/rfc5322`), RFC 2045 (`https://www.rfc-editor.org/rfc/rfc2045`), RFC 6598 (`https://www.rfc-editor.org/rfc/rfc6598`), RFC 8259 (`https://www.rfc-editor.org/rfc/rfc8259`), RFC 8314 (`https://www.rfc-editor.org/rfc/rfc8314`).
31. **Linux/POSIX `rmdir(2)` (`ENOTEMPTY`):** `https://man7.org/linux/man-pages/man2/rmdir.2.html`
